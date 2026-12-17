extends RefCounted
class_name ValleyPocketUiTheme
## Pocket Mai v2 · 像素级 9-Slice 阶梯倒角材质、原生 12x12 像素图标图集与千禧掌机微音效系统
## 设计准则:
##   1. 全像素栅格统一: 外壳、下沉点阵屏、家具底座与实体键帽全部采用 2px 整数阶梯像素倒角 (零平滑矢量抗锯齿割裂感)。
##   2. 原生像素图标: 40+ 枚手工逐点绘制的 12x12 原生像素图标，按 1x / 2x 整数倍最近邻采样放大。
##   3. 程序化掌机微音效: 纯内存合成 16-bit PCM 木质/塑料键帽 tick/clack、页签滑音、抽屉滑入、双段机械快门与双音确认木琴音。
##   4. 严格 pure_black_px == 0: 最深暖墨色为 #231918 (RGB 35, 25, 24)，全链路绝不出现 #000000。

# --- 暖墨与公共色板 (严格 r8>=35, g8>=25, b8>=24) ---
const COL_INK: Color = Color("#422A2D")
const COL_INK_DEEP: Color = Color("#231918")
const COL_BACKDROP: Color = Color(0.14, 0.10, 0.10, 0.44)

# --- 日常 / 串门 浅色外壳 (Millennium Light Shell) ---
const COL_LIGHT_SHELL: Color = Color("#ECE5D5")
const COL_LIGHT_SHELL_HI: Color = Color("#F9F5EB")
const COL_LIGHT_SHELL_LO: Color = Color("#C2B8A1")
const COL_LIGHT_DROP: Color = Color(0.22, 0.15, 0.15, 0.28)
const COL_LIGHT_TEXT: Color = Color("#3D352E")
const COL_LIGHT_DIM: Color = Color("#6E6559")
const COL_LIGHT_RULE: Color = Color("#CFC8B6")

const COL_LIGHT_LCD: Color = Color("#FAF8F0")
const COL_LIGHT_LCD_SHADOW: Color = Color("#DCD5C4")
const COL_LIGHT_LCD_RULE: Color = Color("#D6D0C0")

const COL_LIGHT_KEY: Color = Color("#F5F0E4")
const COL_LIGHT_KEY_HOVER: Color = Color("#FFFDF8")
const COL_LIGHT_KEY_HI: Color = Color("#FFFFFF")
const COL_LIGHT_KEY_SIDE: Color = Color("#BFB59E")

# --- 装修工作台 深色外壳 (Millennium Dark Shell) ---
const COL_DARK_SHELL: Color = Color("#35312D")
const COL_DARK_SHELL_HI: Color = Color("#4D4741")
const COL_DARK_SHELL_LO: Color = Color("#262320")
const COL_DARK_DROP: Color = Color(0.14, 0.10, 0.10, 0.38)
const COL_DARK_TEXT: Color = Color("#EFE8D8")
const COL_DARK_DIM: Color = Color("#A8A090")
const COL_DARK_RULE: Color = Color("#49443D")

const COL_DARK_LCD: Color = Color("#282A25")
const COL_DARK_LCD_SHADOW: Color = Color("#242520")
const COL_DARK_LCD_RULE: Color = Color("#3E453E")

const COL_DARK_KEY: Color = Color("#4A453E")
const COL_DARK_KEY_HOVER: Color = Color("#59534A")
const COL_DARK_KEY_HI: Color = Color("#686056")
const COL_DARK_KEY_SIDE: Color = Color("#282521")

# --- 功能强调键帽色 (每屏至多 1 个 Coral 主行动点) ---
const COL_MINT: Color = Color("#94D6A4")
const COL_MINT_HOVER: Color = Color("#A5E2B4")
const COL_MINT_HI: Color = Color("#CAF4D3")
const COL_MINT_SIDE: Color = Color("#5DA571")
const COL_MINT_INK: Color = Color("#253426")

const COL_CORAL: Color = Color("#EE895C")
const COL_CORAL_HOVER: Color = Color("#F5996F")
const COL_CORAL_HI: Color = Color("#FAB99B")
const COL_CORAL_SIDE: Color = Color("#B65C36")
const COL_CORAL_INK: Color = Color("#2E1E1A")

const COL_TEAL: Color = Color("#7EC8C2")
const COL_TEAL_HOVER: Color = Color("#92D6D0")
const COL_TEAL_HI: Color = Color("#B8ECE7")
const COL_TEAL_SIDE: Color = Color("#4D918C")
const COL_TEAL_INK: Color = Color("#243433")

const COL_DANGER: Color = Color("#D96552")
const COL_DANGER_HOVER: Color = Color("#E47765")
const COL_DANGER_HI: Color = Color("#F3A092")
const COL_DANGER_SIDE: Color = Color("#983C2D")
const COL_DANGER_INK: Color = Color("#FFF9F2")

const COL_LED_ONLINE: Color = Color("#4FD07A")

# =============================================================================
# 手工逐点绘制 12x12 原生像素图标图集 ('#' 主墨色, '+' 半透层次点, '.' 透明)
# 渲染时按 1x (12x12) 或 2x (24x24) 严格整数倍放大，与 3x 像素 3D 场景严丝合缝
# =============================================================================
const PIXEL_ICONS_12: Dictionary = {
	"home": [
		".....##.....",
		"....####....",
		"...######...",
		"..########..",
		".##########.",
		"..##++++##..",
		"..##....##..",
		"..##.##.##..",
		"..##.##.##..",
		"..##.##.##..",
		"..########..",
		"............"
	],
	"dawn": [
		".....##.....",
		".#...##...#.",
		"..#......#..",
		"............",
		"....####....",
		"..##++++##..",
		".##++++++##.",
		".##++++++##.",
		"############",
		"............",
		"............",
		"............"
	],
	"sun": [
		".....##.....",
		".#...##...#.",
		"..#.####.#..",
		"...##++##...",
		"..##++++##..",
		"####++++####",
		"####++++####",
		"..##++++##..",
		"...##++##...",
		"..#.####.#..",
		".#...##...#.",
		".....##....."
	],
	"dusk": [
		"............",
		"....####....",
		"..##++++##..",
		".##++++++##.",
		".##++++++##.",
		"############",
		"............",
		".##########.",
		"............",
		"...######...",
		"............",
		"............"
	],
	"moon": [
		"....####....",
		"..###..#....",
		".###......#.",
		".##+........",
		"###+.....#..",
		"###+....###.",
		"###+.....#..",
		".##+........",
		".###.....#..",
		"..####.###..",
		"....#####...",
		"............"
	],
	"map": [
		".###.##.###.",
		"##+#.##.#+##",
		"##.#.##.#.##",
		"##.#.##.#.##",
		"##.#.##.#.##",
		"##.#.##.#.##",
		"##.#.##.#.##",
		"##.#.##.#.##",
		"##.#.##.#.##",
		"##+#.##.#+##",
		".###.##.###.",
		"............"
	],
	"train": [
		"..########..",
		".##########.",
		".##++++++##.",
		".##++++++##.",
		".##########.",
		".##.####.##.",
		".##########.",
		"..########..",
		"...##..##...",
		"..##....##..",
		".##########.",
		"............"
	],
	"camera": [
		"...####.....",
		".##########.",
		"############",
		"###..####.##",
		"##...##++###",
		"###..##++###",
		"####.####.##",
		"#####..#####",
		"############",
		".##########.",
		"............",
		"............"
	],
	"hammer": [
		"..#####.....",
		".#######.##.",
		".#######.##.",
		"...####.....",
		"....###.....",
		".....###....",
		"......###...",
		".......###..",
		"........###.",
		".........##.",
		"............",
		"............"
	],
	"logout": [
		".######.....",
		".##.........",
		".##....##...",
		".##.....##..",
		".##..######.",
		".##..######.",
		".##.....##..",
		".##....##...",
		".##.........",
		".######.....",
		"............",
		"............"
	],
	"book": [
		".##########.",
		"###++++++###",
		"##.######.##",
		"##++++++++##",
		"##.######.##",
		"##++++++++##",
		"##.####...##",
		"##++++++++##",
		"###++++++###",
		".##########.",
		"............",
		"............"
	],
	"users": [
		"..###..###..",
		".#####.####.",
		".#####.####.",
		"..###..###..",
		"............",
		".#####.####.",
		"#######.####",
		"#######..###",
		"#######..###",
		"............",
		"............",
		"............"
	],
	"hanger": [
		"....####....",
		"...##..##...",
		"......##....",
		".....##.....",
		"....####....",
		"..###++###..",
		".###++++###.",
		"###++++++###",
		"############",
		"............",
		"............",
		"............"
	],
	"chat": [
		".##########.",
		"############",
		"##++++++++##",
		"##.##.##.+##",
		"##++++++++##",
		"##++++++++##",
		"############",
		".####.###...",
		"..###.......",
		"..##........",
		"............",
		"............"
	],
	"heart": [
		"............",
		".###....###.",
		"#####..#####",
		"#####++#####",
		"############",
		".##########.",
		"..########..",
		"...######...",
		"....####....",
		".....##.....",
		"............",
		"............"
	],
	"music": [
		".....######.",
		"....#######.",
		"....##...##.",
		"....##...##.",
		"....##...##.",
		"....##.####.",
		"..####.####.",
		".#####..###.",
		".#####......",
		"..###.......",
		"............",
		"............"
	],
	"seat": [
		"..###.......",
		"..###.......",
		"..###.......",
		"..###.......",
		"..########..",
		"..#########.",
		"..###...###.",
		"..###...###.",
		"..###...###.",
		"..##.....##.",
		"............",
		"............"
	],
	"close": [
		"............",
		".##......##.",
		".###....###.",
		"..###..###..",
		"...######...",
		"....####....",
		"...######...",
		"..###..###..",
		".###....###.",
		".##......##.",
		"............",
		"............"
	],
	"check": [
		"............",
		".........##.",
		"........###.",
		".......###..",
		".##...###...",
		".###.###....",
		"..#####.....",
		"...###......",
		"....#.......",
		"............",
		"............",
		"............"
	],
	"folder": [
		".#####......",
		"#######.....",
		"###########.",
		"##+++++++##.",
		"##+++++++##.",
		"##+++++++##.",
		"##+++++++##.",
		"##+++++++##.",
		"###########.",
		".#########..",
		"............",
		"............"
	],
	"share": [
		".....##.....",
		"....####....",
		"...######...",
		"..##.##.##..",
		".....##.....",
		".....##.....",
		".##..##..##.",
		".##..##..##.",
		".##########.",
		"..########..",
		"............",
		"............"
	],
	"tree": [
		"....####....",
		"..########..",
		".###++++###.",
		".##########.",
		"..########..",
		".##########.",
		"..########..",
		"....####....",
		"....####....",
		"...######...",
		"............",
		"............"
	],
	"leaf": [
		"......#####.",
		"....#######.",
		"...###++###.",
		"..###++####.",
		".###++####..",
		".###+####...",
		".#######....",
		"..#####.....",
		".###........",
		"##..........",
		"............",
		"............"
	],
	"cube": [
		"....####....",
		"..########..",
		".###++++###.",
		"####++++####",
		"##.######.##",
		"##..####..##",
		"##...##...##",
		"###..##..###",
		".####..####.",
		"...######...",
		"....####....",
		"............"
	],
	"cube_plus": [
		"...####..##.",
		".#######.##.",
		"###+++######",
		"##.#####.##.",
		"##..###..##.",
		"##..###..##.",
		"###..#..###.",
		".#########..",
		"...#####....",
		"............",
		"............",
		"............"
	],
	"hand": [
		"...##.##....",
		".#.##.##.##.",
		"##.##.##.##.",
		"##.##.##.##.",
		"###########.",
		"###########.",
		".##########.",
		".#########..",
		"..#######...",
		"...#####....",
		"............",
		"............"
	],
	"roller": [
		".#########..",
		"##########..",
		".#########.#",
		"..........##",
		".....#######",
		".....##.....",
		"....####....",
		"....####....",
		"....####....",
		".....##.....",
		"............",
		"............"
	],
	"house_edit": [
		"....####....",
		"..########..",
		".##########.",
		"..##....##..",
		"..##.##.##..",
		"..##.##.##..",
		"..########..",
		"............",
		".##########.",
		"............",
		"............",
		"............"
	],
	"arch": [
		"...######...",
		"..########..",
		".###....###.",
		".##......##.",
		".##......##.",
		".##......##.",
		".##......##.",
		".##......##.",
		".###....###.",
		"####....####",
		"............",
		"............"
	],
	"xray": [
		".##..##..##.",
		"##........##",
		"....####....",
		"..###++###..",
		".###.##.###.",
		".##..##..##.",
		".###.##.###.",
		"..###++###..",
		"....####....",
		"##........##",
		".##..##..##.",
		"............"
	],
	"marquee": [
		".###....###.",
		".##......##.",
		"............",
		"............",
		".##..##..##.",
		".##..##..##.",
		"............",
		"............",
		".##......##.",
		".###....###.",
		"............",
		"............"
	],
	"stamp": [
		"....####....",
		"...######...",
		"....####....",
		".....##.....",
		"....####....",
		".##########.",
		".##########.",
		"............",
		".##########.",
		"............",
		"............",
		"............"
	],
	"undo": [
		"....##......",
		"...###......",
		"..########..",
		".##########.",
		"..###....###",
		"...##.....##",
		"..........##",
		".........###",
		"....#######.",
		"....######..",
		"............",
		"............"
	],
	"redo": [
		"......##....",
		"......###...",
		"..########..",
		".##########.",
		"###....###..",
		"##.....##...",
		"##..........",
		"###.........",
		".#######....",
		"..######....",
		"............",
		"............"
	],
	"save": [
		".#########..",
		"###########.",
		"##.#####.##.",
		"##.#####.##.",
		"###########.",
		"##+++++++##.",
		"##.#####.##.",
		"##+++++++##.",
		"###########.",
		".#########..",
		"............",
		"............"
	],
	"terminal": [
		"............",
		".##.........",
		"..###.......",
		"...###......",
		"....###.....",
		"...###......",
		"..###.......",
		".##...#####.",
		"......#####.",
		"............",
		"............",
		"............"
	],
	"roof": [
		".....##.....",
		"....####....",
		"...######...",
		"..###..###..",
		".###....###.",
		"###..##..###",
		"##..####..##",
		"............",
		"..########..",
		"............",
		"............",
		"............"
	],
	"window": [
		".##########.",
		"############",
		"##+++##+++##",
		"##+++##+++##",
		"############",
		"############",
		"##+++##+++##",
		"##+++##+++##",
		"############",
		"############",
		"............",
		"............"
	],
	"sofa": [
		"..########..",
		".##########.",
		".##++++++##.",
		"###++++++###",
		"############",
		"############",
		"############",
		".##......##.",
		".##......##.",
		"............",
		"............",
		"............"
	],
	"cup": [
		"...#..#.....",
		"....#..#....",
		".########...",
		".########.##",
		".##++++#####",
		".##++++##.##",
		".########.##",
		"..######.##.",
		"...######...",
		".##########.",
		"............",
		"............"
	],
	"lamp": [
		"...######...",
		"..########..",
		".###++++###.",
		".##########.",
		".....##.....",
		".....##.....",
		".....##.....",
		".....##.....",
		"...######...",
		"..########..",
		"............",
		"............"
	],
	"bench": [
		"............",
		".##########.",
		".##########.",
		"..##....##..",
		".##########.",
		".##########.",
		"..##....##..",
		"..##....##..",
		".###....###.",
		"............",
		"............",
		"............"
	],
	"package": [
		".##########.",
		"############",
		"####.##.####",
		"####.##.####",
		"##++++++++##",
		"##++++++++##",
		"##++++++++##",
		"############",
		".##########.",
		"............",
		"............",
		"............"
	],
	"rotate_45": [
		"...######...",
		"..########..",
		".###....###.",
		"###....#####",
		"##.....#####",
		"##.......##.",
		"###.........",
		".###....###.",
		"..########..",
		"...######...",
		"............",
		"............"
	],
	"rotate_90": [
		".......##...",
		"..#######...",
		".#########..",
		".##....##...",
		".##.........",
		".##.........",
		".##.........",
		".##.........",
		".##.........",
		"............",
		"............",
		"............"
	],
	"mirror": [
		".....##.....",
		"...#.##.#...",
		"..##.##.##..",
		".###.##.###.",
		"####.##.####",
		"####.##.####",
		".###.##.###.",
		"..##.##.##..",
		"...#.##.#...",
		".....##.....",
		"............",
		"............"
	],
	"palette": [
		"...######...",
		".####++####.",
		"###..##..###",
		"##...##..+##",
		"##.##....###",
		"###.....####",
		"####...##...",
		".####..####.",
		"..########..",
		"....#####...",
		"............",
		"............"
	],
	"copy": [
		".#######....",
		".##++++##...",
		".##...######",
		".##...##++##",
		".##...##++##",
		".####.##++##",
		"......##++##",
		"......##++##",
		"......######",
		"............",
		"............",
		"............"
	],
	"bolt": [
		".....#####..",
		"....#####...",
		"...#####....",
		"..#########.",
		"..########..",
		".....####...",
		"....####....",
		"...###......",
		"..##........",
		".#..........",
		"............",
		"............"
	],
	"dice": [
		".##########.",
		"############",
		"##.##..##.##",
		"##.##..##.##",
		"##...##...##",
		"##...##...##",
		"##.##..##.##",
		"##.##..##.##",
		"############",
		".##########.",
		"............",
		"............"
	],
	"shrink": [
		"............",
		"...#....#...",
		"....#..#....",
		".#####.#####",
		".#####.#####",
		"....#..#....",
		"...#....#...",
		"............",
		"............",
		"............",
		"............",
		"............"
	],
	"expand": [
		"............",
		"..#......#..",
		".#........#.",
		"#####..#####",
		"#####..#####",
		".#........#.",
		"..#......#..",
		"............",
		"............",
		"............",
		"............",
		"............"
	],
	"trash": [
		"...######...",
		".##########.",
		".##########.",
		"..##.##.##..",
		"..##.##.##..",
		"..##.##.##..",
		"..##.##.##..",
		"..##.##.##..",
		"..########..",
		"...######...",
		"............",
		"............"
	],
	"sliders": [
		"....###.....",
		"############",
		"....###.....",
		"............",
		".......###..",
		"############",
		".......###..",
		"............",
		"..###.......",
		"############",
		"..###.......",
		"............"
	],
	"search": [
		"..######....",
		".###++###...",
		"###++++###..",
		"###++++###..",
		"###++++###..",
		".###++###...",
		"..######.##.",
		"........###.",
		".........###",
		"..........##",
		"............",
		"............"
	],
	"chevron_left": [
		"............",
		"......###...",
		".....###....",
		"....###.....",
		"...###......",
		"..###.......",
		"...###......",
		"....###.....",
		".....###....",
		"......###...",
		"............",
		"............"
	],
	"chevron_right": [
		"............",
		"...###......",
		"....###.....",
		".....###....",
		"......###...",
		".......###..",
		"......###...",
		".....###....",
		"....###.....",
		"...###......",
		"............",
		"............"
	],
	"pavilion": [
		"........##..",
		"....##..##..",
		"...####.##..",
		"..########..",
		".##########.",
		"############",
		".##++++++##.",
		".##..##..##.",
		".##..##..##.",
		".##########.",
		"............",
		"............"
	],
	"fence_yard": [
		"..##..##..##",
		".###.###.###",
		".###.###.###",
		"############",
		".###.###.###",
		".###.###.###",
		"############",
		".###.###.###",
		".###.###.###",
		".##...##..##",
		"............",
		"............"
	],
	"compass_box": [
		".....##.....",
		".....##.....",
		"...######...",
		"....####....",
		".....##.....",
		".##......##.",
		".##++++++##.",
		".##++++++##.",
		".##########.",
		"..########..",
		"............",
		"............"
	],
	"link_gear": [
		"....####....",
		".##.####.##.",
		".##########.",
		"...##..##...",
		"####....####",
		"####....####",
		"...##..##...",
		".##########.",
		".##.####.##.",
		"....####....",
		"............",
		"............"
	],
	"zoom_in": [
		"..######....",
		".##++++##...",
		"##++##++##..",
		"##+####+##..",
		"##++##++##..",
		".##++++##...",
		"..######.##.",
		"........###.",
		".........###",
		"..........##",
		"............",
		"............"
	],
	"pin": [
		"...######...",
		"..########..",
		".###....###.",
		".###.##.###.",
		".###....###.",
		"..########..",
		"...######...",
		"....####....",
		".....##.....",
		".....##.....",
		"............",
		"............"
	],
	"sparkle": [
		".....##.....",
		".....##.....",
		"....####....",
		"..########..",
		".####++####.",
		"..########..",
		"....####....",
		".....##.....",
		".....##....#",
		"..........##",
		"............",
		"............"
	],
	"tea": [
		"...#..#.....",
		"..#..#......",
		".########...",
		".########.##",
		".##++++##.##",
		".##++++#####",
		"..######....",
		"...####.....",
		".#########..",
		"............",
		"............",
		"............"
	],
	"ticket": [
		".##########.",
		"###++++++###",
		"##.######.##",
		"..++++++++..",
		"..##.##.##..",
		"..++++++++..",
		"##.######.##",
		"###++++++###",
		".##########.",
		"............",
		"............",
		"............"
	],
	"question": [
		"...######...",
		"..########..",
		"..##....###.",
		"........###.",
		"......####..",
		".....###....",
		".....##.....",
		"............",
		".....##.....",
		".....##.....",
		"............",
		"............"
	],
	"alert": [
		".....##.....",
		"....####....",
		"....####....",
		"....####....",
		".....##.....",
		".....##.....",
		".....##.....",
		"............",
		".....##.....",
		".....##.....",
		"............",
		"............"
	],
	"sweat": [
		".....##.....",
		"....####....",
		"....####....",
		"...##++##...",
		"..###++###..",
		"..###++###..",
		"..########..",
		"...######...",
		"....####....",
		"............",
		"............",
		"............"
	],
	"gear": [
		".....##.....",
		"..#..##..#..",
		"..########..",
		"...##++##...",
		"####....####",
		"####.##.####",
		"####.##.####",
		"####....####",
		"...##++##...",
		"..########..",
		"..#..##..#..",
		".....##....."
	],
	"fish": [
		"............",
		"............",
		"....#####...",
		"..########.#",
		".###.##++++#",
		"###########.",
		".##########.",
		"..########.#",
		"....#####...",
		"............",
		"............",
		"............"
	],
	"coin": [
		"....####....",
		"..########..",
		".###++++###.",
		".##++##++##.",
		".##++##++##.",
		".##+####+##.",
		".##++##++##.",
		".##++##++##.",
		".###++++###.",
		"..########..",
		"....####....",
		"............"
	],
	"rain": [
		"...#####....",
		"..#######...",
		".#########..",
		".#########..",
		"............",
		"..#...#...#.",
		".##..##..##.",
		".#...#...#..",
		"............",
		"...#...#....",
		"..##..##....",
		"..#...#....."
	],
	"snow": [
		".....##.....",
		"..#..##..#..",
		"...######...",
		"....####....",
		"############",
		"....####....",
		"...######...",
		"..#..##..#..",
		".....##.....",
		"............",
		"............",
		"............"
	],
	"star": [
		".....##.....",
		".....##.....",
		"....####....",
		".##########.",
		"..########..",
		"...######...",
		"...######...",
		"..###..###..",
		"..##....##..",
		".##......##.",
		"............",
		"............"
	],
	"gift": [
		"..###..###..",
		"...##..##...",
		".##########.",
		".####++####.",
		".##########.",
		"..###++###..",
		"..###++###..",
		"..###++###..",
		"..###++###..",
		"..########..",
		"............",
		"............"
	],
	"shop": [
		".##########.",
		"############",
		"##++##++##++",
		"############",
		".##......##.",
		".##.####.##.",
		".##.#++#.##.",
		".##.####.##.",
		".##......##.",
		".##########.",
		"............",
		"............"
	],
	"water": [
		".....##.....",
		"....####....",
		"...##++##...",
		"..##++++##..",
		"..###++###..",
		"..########..",
		"...######...",
		"....####....",
		"............",
		".###.##.###.",
		"............",
		"............"
	],
	"hunger": [
		"............",
		"..########..",
		".##########.",
		".##++++++##.",
		"############",
		".##########.",
		"..########..",
		"...######...",
		"............",
		"............",
		"............",
		"............"
	],
	"sleep": [
		"............",
		".#####......",
		"....##......",
		"...##.......",
		"..##........",
		".#####..####",
		"..........##",
		".........##.",
		"........##..",
		".......####.",
		"............",
		"............"
	],
	"cold": [
		"....####....",
		"...##..##...",
		"...##..##...",
		"...##..##...",
		"...##++##...",
		"..###++###..",
		"..###++###..",
		"..########..",
		"...######...",
		"....####....",
		"............",
		"............"
	],
	"flag": [
		"..##........",
		"..########..",
		"..##++++###.",
		"..##++++++##",
		"..##++++###.",
		"..########..",
		"..##........",
		"..##........",
		"..##........",
		".####.......",
		"............",
		"............"
	],
	"sakura": [
		"....#..#....",
		"...######...",
		".##++##++##.",
		"###++++++###",
		".##++##++##.",
		"..##+##+##..",
		".###++++###.",
		".##++##++##.",
		"..###..###..",
		".....##.....",
		"....#..#....",
		"............"
	],
	"maple": [
		".....##.....",
		"....####....",
		".#..####..#.",
		"###+####+###",
		".##########.",
		"..##++++##..",
		".####++####.",
		"..########..",
		"....####....",
		".....##.....",
		".....##.....",
		"............"
	],
	"snowflake": [
		".....##.....",
		"..#..##..#..",
		"...#.++.#...",
		".#...##...#.",
		"..##....##..",
		"####+##+####",
		"..##....##..",
		".#...##...#.",
		"...#.++.#...",
		"..#..##..#..",
		".....##.....",
		"............"
	],
	"soup": [
		"...#...#....",
		"..#...#.....",
		"....#...#...",
		"............",
		".##########.",
		"############",
		".##++++++##.",
		"..########..",
		"...######...",
		"..########..",
		"............",
		"............"
	],
	"fire": [
		".....##.....",
		"....###.....",
		"...####.#...",
		"..#####.##..",
		"..###++###..",
		".###++++###.",
		".###++++###.",
		"..##++++##..",
		"..########..",
		"...######...",
		"............",
		"............"
	]
}

static var _cached_base_font: FontFile = null
static var _cached_font: Font = null
static var _icon_cache: Dictionary = {}
static var _face_cache: Dictionary = {}
static var _nine_slice_cache: Dictionary = {}
static var _sfx_streams: Dictionary = {}
static var _sfx_players: Array[AudioStreamPlayer] = []
static var _sfx_ring_idx: int = 0
static var _sfx_audio_allowed: int = -1 # -1 unknown, 0 muted/headless, 1 active
static var _last_hover_sfx_ms: int = 0
static var _last_ui_sfx_ms: int = 0
static var _last_ui_sfx_kind: String = ""
static var _last_ui_sfx_player: AudioStreamPlayer = null
static var sfx_muted: bool = false
static var sfx_volume_level: String = "soft" # "off" | "soft" | "medium" | "full"
static var ambience_volume_level: String = "soft" # "off" | "soft" | "medium" | "full"
static var _audio_buses_ready: bool = false
static var _ambience_lpf_fx: AudioEffectLowPassFilter = null


static func ensure_audio_buses() -> void:
	if _audio_buses_ready:
		return
	_audio_buses_ready = true
	var amb_idx: int = AudioServer.get_bus_index("Ambience")
	if amb_idx < 0:
		AudioServer.add_bus()
		amb_idx = AudioServer.bus_count - 1
		AudioServer.set_bus_name(amb_idx, "Ambience")
		AudioServer.set_bus_send(amb_idx, "Master")
		var lpf := AudioEffectLowPassFilter.new()
		lpf.cutoff_hz = 7200.0
		lpf.resonance = 0.28
		lpf.db = AudioEffectFilter.FILTER_12DB
		AudioServer.add_bus_effect(amb_idx, lpf)
		_ambience_lpf_fx = lpf
		var rev := AudioEffectReverb.new()
		rev.room_size = 0.42
		rev.damping = 0.82
		rev.spread = 0.76
		rev.dry = 0.88
		rev.wet = 0.14
		AudioServer.add_bus_effect(amb_idx, rev)
	var sfx_idx: int = AudioServer.get_bus_index("SFX")
	if sfx_idx < 0:
		AudioServer.add_bus()
		sfx_idx = AudioServer.bus_count - 1
		AudioServer.set_bus_name(sfx_idx, "SFX")
		AudioServer.set_bus_send(sfx_idx, "Master")
		var s_lpf := AudioEffectLowPassFilter.new()
		s_lpf.cutoff_hz = 5800.0
		s_lpf.resonance = 0.25
		s_lpf.db = AudioEffectFilter.FILTER_12DB
		AudioServer.add_bus_effect(sfx_idx, s_lpf)
	apply_bus_volume_levels(ambience_volume_level, sfx_volume_level)


static func set_ambience_indoor_filter(is_indoor: bool) -> void:
	ensure_audio_buses()
	if _ambience_lpf_fx != null:
		_ambience_lpf_fx.cutoff_hz = 2400.0 if is_indoor else 7200.0


static func apply_bus_volume_levels(amb_level: String, sfx_level: String) -> void:
	ambience_volume_level = amb_level if amb_level in ["off", "soft", "medium", "full"] else "soft"
	sfx_volume_level = sfx_level if sfx_level in ["off", "soft", "medium", "full"] else "soft"
	var amb_idx: int = AudioServer.get_bus_index("Ambience")
	if amb_idx >= 0:
		var amb_off: bool = (ambience_volume_level == "off")
		AudioServer.set_bus_mute(amb_idx, amb_off)
		var amb_db: float = -11.0 if ambience_volume_level == "soft" else (-6.5 if ambience_volume_level == "medium" else -2.5)
		AudioServer.set_bus_volume_db(amb_idx, amb_db)
	var sfx_idx: int = AudioServer.get_bus_index("SFX")
	if sfx_idx >= 0:
		var s_off: bool = (sfx_volume_level == "off") or sfx_muted
		AudioServer.set_bus_mute(sfx_idx, s_off)
		var sfx_db: float = -2.5 if sfx_volume_level == "soft" else (1.5 if sfx_volume_level == "medium" else 4.5)
		AudioServer.set_bus_volume_db(sfx_idx, sfx_db)


static func get_pixel_font() -> Font:
	if _cached_font == null:
		_cached_base_font = load("res://assets/fonts/fusion-pixel-12px-zh_hans.ttf") as FontFile
		if _cached_base_font != null:
			_cached_base_font.antialiasing = TextServer.FONT_ANTIALIASING_NONE
			_cached_base_font.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_DISABLED
			_cached_base_font.hinting = TextServer.HINTING_NONE
			_cached_base_font.oversampling = 1.0
			var crisp_var := FontVariation.new()
			crisp_var.base_font = _cached_base_font
			crisp_var.variation_embolden = 0.0
			crisp_var.spacing_glyph = 1
			_cached_font = crisp_var
	return _cached_font


static func make_label(txt: String, col: Color = COL_LIGHT_TEXT, fsize: int = 12) -> Label:
	var lb := Label.new()
	lb.text = txt
	lb.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var f := get_pixel_font()
	if f != null:
		lb.add_theme_font_override("font", f)
	var snapped_sz := 24 if fsize >= 20 else 12
	lb.add_theme_font_size_override("font_size", snapped_sz)
	lb.add_theme_color_override("font_color", col)
	return lb


# =============================================================================
# 程序化掌机微音效合成器 (16-bit 22050Hz Mono WAV, 零外部音频文件依赖)
# =============================================================================
static func _is_audio_enabled(ctx: Node = null) -> bool:
	if _sfx_audio_allowed == -1:
		var silent := DisplayServer.get_name() == "headless"
		if AudioServer.has_method("get_driver_name"):
			silent = silent or str(AudioServer.call("get_driver_name")) == "Dummy"
		for a in OS.get_cmdline_args():
			if a == "Dummy":
				silent = true
		_sfx_audio_allowed = 0 if silent else 1
	if _sfx_audio_allowed == 0 or sfx_muted:
		return false
	if ctx != null and ctx.is_inside_tree():
		var root_vp := ctx.get_tree().root
		for ch in root_vp.get_children():
			var ws: Variant = ch.get("world_session")
			if ws != null and ws.get("settings") is Dictionary and bool((ws.get("settings") as Dictionary).get("sfx_muted", false)):
				return false
	return true


static func _build_sfx_wav(kind: String) -> AudioStreamWAV:
	var sr := 44100
	var dur := 0.042
	match kind:
		"hover":
			dur = 0.018
		"press":
			dur = 0.036
		"tab":
			dur = 0.056
		"drawer":
			dur = 0.078
		"shutter":
			dur = 0.092
		"success":
			dur = 0.145
		"bite":
			dur = 0.175
		"coin":
			dur = 0.130
		"close":
			dur = 0.062
	var n_samples := int(float(sr) * dur)
	var pcm := PackedByteArray()
	pcm.resize(n_samples * 2)
	var inv_sr := 1.0 / float(sr)
	var ph1 := 0.0
	var ph2 := 0.0

	for i in range(n_samples):
		var t := float(i) * inv_sr
		var atk := minf(1.0, t / 0.0035)
		var rel := clampf((dur - t) / 0.006, 0.0, 1.0)
		var s := 0.0
		match kind:
			"hover":
				var f_h := lerpf(380.0, 310.0, t / dur)
				ph1 += TAU * f_h * inv_sr
				s = sin(ph1) * exp(-t * 170.0) * 0.14
			"press":
				var f_p := lerpf(320.0, 210.0, clampf(t / dur, 0.0, 1.0))
				ph1 += TAU * f_p * inv_sr
				s = sin(ph1) * exp(-t * 115.0) * 0.28
			"tab":
				var f_tab := 392.00 if t < 0.026 else 493.88
				var lt_t := t if t < 0.026 else (t - 0.026)
				var env_t := minf(1.0, lt_t / 0.003) * exp(-lt_t * 78.0)
				s = sin(TAU * f_tab * lt_t) * env_t * 0.26
			"drawer":
				var f_dr := lerpf(210.0, 310.0, clampf(t / dur, 0.0, 1.0))
				ph1 += TAU * f_dr * inv_sr
				var env_d := sin(clampf(t / dur, 0.0, 1.0) * PI) * exp(-t * 22.0)
				s = sin(ph1) * env_d * 0.24
			"shutter":
				if t < 0.028:
					var e1 := minf(1.0, t / 0.0025) * exp(-t * 125.0)
					s = (sin(TAU * 680.0 * t) * 0.55 + sin(TAU * 360.0 * t) * 0.45) * e1 * 0.28
				elif t >= 0.042:
					var t2 := t - 0.042
					var e2 := minf(1.0, t2 / 0.0025) * exp(-t2 * 115.0)
					s = (sin(TAU * 520.0 * t2) * 0.55 + sin(TAU * 290.0 * t2) * 0.45) * e2 * 0.26
			"success":
				var f_ok := 523.25 if t < 0.062 else 659.25
				var lt := t if t < 0.062 else (t - 0.062)
				var e_ok := minf(1.0, lt / 0.0035) * exp(-lt * 34.0)
				s = (sin(TAU * f_ok * lt) * 0.80 + sin(TAU * f_ok * 2.0 * lt) * 0.14) * e_ok * 0.28
			"bite":
				var f_bi := 659.25 if t < 0.072 else 880.00
				var lt_b := t if t < 0.072 else (t - 0.072)
				var e_bi := minf(1.0, lt_b / 0.003) * exp(-lt_b * 28.0)
				s = (sin(TAU * f_bi * lt_b) * 0.78 + sin(TAU * f_bi * 1.5 * lt_b) * 0.16) * e_bi * 0.34
			"coin":
				var f_co := 587.33 if t < 0.052 else 880.00
				var lt_c := t if t < 0.052 else (t - 0.052)
				var e_co := minf(1.0, lt_c / 0.003) * exp(-lt_c * 38.0)
				s = (sin(TAU * f_co * lt_c) * 0.82 + sin(TAU * f_co * 2.0 * lt_c) * 0.12) * e_co * 0.26
			"close":
				var f_cl := 392.00 if t < 0.028 else 293.66
				var lt_cl := t if t < 0.028 else (t - 0.028)
				var e_cl := minf(1.0, lt_cl / 0.003) * exp(-lt_cl * 74.0)
				s = sin(TAU * f_cl * lt_cl) * e_cl * 0.24
		s *= atk * rel

		var q := clampi(int(roundf(s * 32767.0)), -32767, 32767)
		var u := q & 0xFFFF
		pcm[i * 2] = u & 0xFF
		pcm[i * 2 + 1] = (u >> 8) & 0xFF

	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = sr
	wav.stereo = false
	wav.data = pcm
	return wav


static func play_sfx(kind: String, ctx: Node) -> void:
	if ctx == null or not ctx.is_inside_tree() or not _is_audio_enabled(ctx):
		return
	if kind == "hover":
		return
	ensure_audio_buses()
	var now_ms := Time.get_ticks_msec()
	# Deduplicate overlapping button-down "press" + immediate semantic callback sound ("tab"/"drawer"/"coin"/"success"/"close")
	if _last_ui_sfx_ms > 0 and (now_ms - _last_ui_sfx_ms) < 55:
		if kind == "press":
			return
		if _last_ui_sfx_kind == "press" and _last_ui_sfx_player != null and is_instance_valid(_last_ui_sfx_player):
			_last_ui_sfx_player.stop()
		elif kind == _last_ui_sfx_kind:
			return

	if not _sfx_streams.has(kind):
		_sfx_streams[kind] = _build_sfx_wav(kind)

	var root_vp := ctx.get_tree().root
	var valid_players: Array[AudioStreamPlayer] = []
	for p in _sfx_players:
		if is_instance_valid(p) and p.is_inside_tree():
			valid_players.append(p)
	_sfx_players = valid_players

	if _sfx_players.is_empty():
		for idx in range(4):
			var pl := AudioStreamPlayer.new()
			pl.name = "PocketUiSfx_%d" % idx
			pl.bus = "SFX"
			pl.volume_db = -22.5
			root_vp.add_child(pl)
			_sfx_players.append(pl)

	var player := _sfx_players[_sfx_ring_idx % _sfx_players.size()]
	_sfx_ring_idx += 1
	player.bus = "SFX"
	player.stream = _sfx_streams[kind]
	var target_db := -23.0
	match kind:
		"bite":
			target_db = -19.0
		"shutter":
			target_db = -20.5
		"success", "coin":
			target_db = -21.5
		"close", "drawer":
			target_db = -24.0
		_:
			target_db = -23.0
	player.volume_db = target_db
	player.play()
	_last_ui_sfx_ms = now_ms
	_last_ui_sfx_kind = kind
	_last_ui_sfx_player = player


# =============================================================================
# 像素级 9-Slice 阶梯倒角面板生成器 (2px 像素块阶梯转角, 100% 匹配 3D 像素颗粒度)
# =============================================================================
static func _fill_block_2px(img: Image, bx: int, by: int, col: Color) -> void:
	var px := bx * 2
	var py := by * 2
	if px < 0 or py < 0 or px + 1 >= img.get_width() or py + 1 >= img.get_height():
		return
	img.set_pixel(px, py, col)
	img.set_pixel(px + 1, py, col)
	img.set_pixel(px, py + 1, col)
	img.set_pixel(px + 1, py + 1, col)


static func _corner_cut_dist(bx: int, by: int, bw: int, bh: int) -> int:
	var dx := mini(bx, bw - 1 - bx)
	var dy := mini(by, bh - 1 - by)
	return dx + dy


static func make_shell_style(is_dark: bool = false, _radius: int = 12, pad_h: int = 10, pad_v: int = 8) -> StyleBoxTexture:
	var key := "shell_%d_%d_%d" % [1 if is_dark else 0, pad_h, pad_v]
	if _nine_slice_cache.has(key):
		return (_nine_slice_cache[key] as StyleBoxTexture).duplicate() as StyleBoxTexture

	# 24x24 blocks of 2x2 px = 48x48 px crisp pixel-art 9-slice
	var bw := 24
	var bh := 25 # +1 bottom shadow block row
	var img := Image.create(bw * 2, bh * 2, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))

	var bg := COL_DARK_SHELL if is_dark else COL_LIGHT_SHELL
	var hi := COL_DARK_SHELL_HI if is_dark else COL_LIGHT_SHELL_HI
	var side_c := COL_DARK_SHELL_LO if is_dark else COL_LIGHT_SHELL_LO
	var drop := COL_DARK_DROP if is_dark else COL_LIGHT_DROP
	var speck_a := Color(1, 1, 1, 0.035) if is_dark else Color(0.38, 0.30, 0.25, 0.055)

	var body_h := bh - 1
	for by in range(body_h):
		for bx in range(bw):
			var manh := _corner_cut_dist(bx, by, bw, body_h)
			if manh < 2:
				continue
			var on_outer := (
				bx == 0 or bx == bw - 1
				or by == 0 or by == body_h - 1
				or manh == 2
			)
			if on_outer:
				_fill_block_2px(img, bx, by, COL_INK)
			elif by == body_h - 2 or (manh == 3 and by >= body_h - 4):
				_fill_block_2px(img, bx, by, side_c)
			elif by == 1 and bx >= 3 and bx <= bw - 4:
				_fill_block_2px(img, bx, by, hi)
			else:
				var c := bg
				if ((bx * 7 + by * 13) % 11) == 0:
					c = c.blend(speck_a)
				_fill_block_2px(img, bx, by, c)

	# Stepped warm pixel drop shadow under bottom shell border
	for bx in range(2, bw - 2):
		_fill_block_2px(img, bx, bh - 1, drop)

	var tex := ImageTexture.create_from_image(img)
	var sb := StyleBoxTexture.new()
	sb.texture = tex
	sb.texture_margin_left = 12
	sb.texture_margin_right = 12
	sb.texture_margin_top = 12
	sb.texture_margin_bottom = 14
	sb.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_TILE
	sb.axis_stretch_vertical = StyleBoxTexture.AXIS_STRETCH_MODE_TILE
	sb.content_margin_left = pad_h
	sb.content_margin_right = pad_h
	sb.content_margin_top = pad_v
	sb.content_margin_bottom = pad_v + 2
	_nine_slice_cache[key] = sb
	return sb.duplicate() as StyleBoxTexture


static func make_lcd_style(is_dark: bool = false, _radius: int = 10, pad_h: int = 10, pad_v: int = 8) -> StyleBoxTexture:
	var key := "lcd_%d_%d_%d" % [1 if is_dark else 0, pad_h, pad_v]
	if _nine_slice_cache.has(key):
		return (_nine_slice_cache[key] as StyleBoxTexture).duplicate() as StyleBoxTexture

	# 18x18 blocks of 2x2 px = 36x36 px (divisible by 3px LCD micro-grid in 24x24 center!)
	var bw := 18
	var bh := 18
	var img := Image.create(bw * 2, bh * 2, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))

	var bg := COL_DARK_LCD if is_dark else COL_LIGHT_LCD
	var rim := COL_DARK_LCD_RULE if is_dark else COL_LIGHT_LCD_RULE
	var inner_sh := COL_DARK_LCD_SHADOW if is_dark else COL_LIGHT_LCD_SHADOW
	var bot_hi := Color("#464D45") if is_dark else Color("#FFFDF8")
	var grid_dot := Color(1.0, 1.0, 1.0, 0.035) if is_dark else Color(0.35, 0.31, 0.25, 0.055)

	for by in range(bh):
		for bx in range(bw):
			var manh := _corner_cut_dist(bx, by, bw, bh)
			if manh < 1:
				continue
			var on_outer := (bx == 0 or bx == bw - 1 or by == 0 or by == bh - 1 or manh == 1)
			if on_outer:
				_fill_block_2px(img, bx, by, bot_hi if by == bh - 1 else rim)
			elif by == 1 or bx == 1:
				_fill_block_2px(img, bx, by, inner_sh)
			else:
				_fill_block_2px(img, bx, by, bg)

	# 3px micro-grid dots inside sunken center region (6..30)
	for py in range(4, bh * 2 - 4):
		for px in range(4, bw * 2 - 4):
			if (px % 3 == 0) and (py % 3 == 0):
				var cur := img.get_pixel(px, py)
				img.set_pixel(px, py, cur.blend(grid_dot))

	var tex := ImageTexture.create_from_image(img)
	var sb := StyleBoxTexture.new()
	sb.texture = tex
	sb.texture_margin_left = 6
	sb.texture_margin_right = 6
	sb.texture_margin_top = 6
	sb.texture_margin_bottom = 6
	sb.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_TILE
	sb.axis_stretch_vertical = StyleBoxTexture.AXIS_STRETCH_MODE_TILE
	sb.content_margin_left = pad_h
	sb.content_margin_right = pad_h
	sb.content_margin_top = pad_v
	sb.content_margin_bottom = pad_v
	_nine_slice_cache[key] = sb
	return sb.duplicate() as StyleBoxTexture


static func make_pixel_tile_style(bg_col: Color, border_col: Color, top_hi_col: Color, pad: int = 4) -> StyleBoxTexture:
	var key := "tile_%s_%s_%s_%d" % [bg_col.to_html(), border_col.to_html(), top_hi_col.to_html(), pad]
	if _nine_slice_cache.has(key):
		return (_nine_slice_cache[key] as StyleBoxTexture).duplicate() as StyleBoxTexture

	var bw := 12
	var bh := 12
	var img := Image.create(bw * 2, bh * 2, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for by in range(bh):
		for bx in range(bw):
			var manh := _corner_cut_dist(bx, by, bw, bh)
			if manh < 1:
				continue
			if bx == 0 or bx == bw - 1 or by == 0 or by == bh - 1 or manh == 1:
				_fill_block_2px(img, bx, by, border_col)
			elif by == 1 and bx >= 2 and bx <= bw - 3:
				_fill_block_2px(img, bx, by, top_hi_col)
			else:
				_fill_block_2px(img, bx, by, bg_col)

	var tex := ImageTexture.create_from_image(img)
	var sb := StyleBoxTexture.new()
	sb.texture = tex
	sb.texture_margin_left = 6
	sb.texture_margin_right = 6
	sb.texture_margin_top = 6
	sb.texture_margin_bottom = 6
	sb.content_margin_left = pad
	sb.content_margin_right = pad
	sb.content_margin_top = pad
	sb.content_margin_bottom = pad
	_nine_slice_cache[key] = sb
	return sb.duplicate() as StyleBoxTexture


static func get_character_face_icon(reg: ValleyCharacterRegistry, char_id: String) -> Texture2D:
	var clean_id := char_id.strip_edges().to_lower()
	if clean_id.is_empty():
		clean_id = "marina"
	if reg == null:
		return get_icon("users", COL_INK, 24)
	var rec: Dictionary = reg.get_character_record(clean_id, true)
	var texs: Dictionary = rec.get("textures", {}) if rec.get("textures", null) is Dictionary else {}
	var front_tex: Texture2D = texs.get("front", null)
	if front_tex == null:
		return get_icon("users", COL_INK, 24)
	var cache_key := "%s_%d" % [clean_id, front_tex.get_rid().get_id()]
	if _face_cache.has(cache_key):
		return _face_cache[cache_key]
	var src_img := front_tex.get_image()
	if src_img == null or src_img.is_empty():
		return get_icon("users", COL_INK, 24)

	var w := src_img.get_width()
	var h := src_img.get_height()
	# 只取角色完整头部正脸（含帽饰、耳朵、发丝、五官与下巴），隐藏颈肩以下身体部分且绝不裁切头部边界
	var head_h := mini(h, maxi(1, int(roundf(float(h) * 0.61))))
	var prev_span := 0
	var pinch_lo := maxi(1, int(roundf(float(h) * 0.52)))
	var pinch_hi := mini(head_h, int(roundf(float(h) * 0.61)))
	for ry in range(h):
		var rx0 := w
		var rx1 := -1
		for rx in range(w):
			if src_img.get_pixel(rx, ry).a > 0.05:
				if rx < rx0:
					rx0 = rx
				if rx > rx1:
					rx1 = rx
		var span := (rx1 - rx0 + 1) if rx1 >= rx0 else 0
		if ry >= pinch_lo and ry <= pinch_hi and prev_span >= 22 and span > 0 and span <= 16 and (prev_span - span) >= 8:
			head_h = ry
			break
		if span > 0:
			prev_span = span

	var min_x := w
	var min_y := head_h
	var max_x := -1
	var max_y := -1
	for py in range(head_h):
		for px in range(w):
			if src_img.get_pixel(px, py).a > 0.05:
				if px < min_x:
					min_x = px
				if px > max_x:
					max_x = px
				if py < min_y:
					min_y = py
				if py > max_y:
					max_y = py
	if max_x < min_x or max_y < min_y:
		min_x = 0
		min_y = 0
		max_x = w - 1
		max_y = head_h - 1

	var bw := max_x - min_x + 1
	var bh := max_y - min_y + 1
	var side := maxi(bw, bh) + 2
	var head := Image.create(side, side, false, Image.FORMAT_RGBA8)
	head.fill(Color(0, 0, 0, 0))
	var dst_x := int(floor(float(side - bw) * 0.5))
	var dst_y := int(floor(float(side - bh) * 0.5))
	head.blit_rect(src_img, Rect2i(min_x, min_y, bw, bh), Vector2i(dst_x, dst_y))
	for py in range(side):
		for px in range(side):
			var c := head.get_pixel(px, py)
			if c.a > 0.05 and c.r8 < 26 and c.g8 < 20 and c.b8 < 20:
				head.set_pixel(px, py, Color(0.16, 0.11, 0.11, c.a))
	var out_tex := ImageTexture.create_from_image(head)
	_face_cache[cache_key] = out_tex
	return out_tex


# =============================================================================
# 原生 12x12 像素图标渲染器 (严格 1x=12px 或 2x=24px 整数倍最近邻缩放)
# =============================================================================
static func get_icon(name: String, col: Color = COL_LIGHT_TEXT, px_size: int = 24) -> ImageTexture:
	var scale_i := 1 if px_size <= 15 else 2
	var out_sz := 12 * scale_i
	var key := "%s_%s_%d" % [name, col.to_html(true), out_sz]
	if _icon_cache.has(key):
		return _icon_cache[key]

	var rows: Array = PIXEL_ICONS_12.get(name, PIXEL_ICONS_12["cube"])
	var img := Image.create(out_sz, out_sz, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var soft_col := Color(col.r, col.g, col.b, col.a * 0.48)

	for ry in range(mini(12, rows.size())):
		var line_s := String(rows[ry])
		for rx in range(mini(12, line_s.length())):
			var ch := line_s.unicode_at(rx)
			var c_out := Color(0, 0, 0, 0)
			if ch == 35: # '#'
				c_out = col
			elif ch == 43: # '+'
				c_out = soft_col
			else:
				continue
			for sy in range(scale_i):
				for sx in range(scale_i):
					img.set_pixel(rx * scale_i + sx, ry * scale_i + sy, c_out)

	var tex := ImageTexture.create_from_image(img)
	_icon_cache[key] = tex
	return tex


static func category_icon_name(cat_id: String) -> String:
	return category_icon_id(cat_id)


static func category_icon_id(cat_id: String) -> String:
	match cat_id:
		"outdoor_arch", "architecture", "building", "outdoor_building":
			return "pavilion"
		"door_window_roof":
			return "roof"
		"wall_mount":
			return "window"
		"indoor_furniture":
			return "sofa"
		"kitchen_study":
			return "cup"
		"wall_surface_prop":
			return "lamp"
		"terrain_flora":
			return "tree"
		"nature_yard", "street_decor", "outdoor_prop":
			return "fence_yard"
		"external_import":
			return "compass_box"
		"ugc_procedural":
			return "cube_plus"
		"ugc_prefab":
			return "stamp"
	return "package"


static func category_short_tip(cat_id: String, fallback_label: String) -> String:
	match cat_id:
		"outdoor_arch", "architecture", "building", "outdoor_building":
			return "外景建筑"
		"door_window_roof":
			return "门廊屋檐"
		"wall_mount":
			return "墙挂窗饰"
		"indoor_furniture":
			return "起居家具"
		"kitchen_study":
			return "餐厨书房"
		"wall_surface_prop":
			return "台灯摆件"
		"terrain_flora":
			return "花草绿植"
		"nature_yard", "street_decor", "outdoor_prop":
			return "庭院设施"
		"external_import":
			return "外部导入"
		"ugc_procedural":
			return "手作家具"
		"ugc_prefab":
			return "组合印章"
	var clean := fallback_label
	var dot := clean.find("·")
	if dot >= 0 and dot + 1 < clean.length():
		clean = clean.substr(dot + 1)
	return clean.strip_edges()


# =============================================================================
# PocketShellPanel: 9-Slice 阶梯像素倒角外壳容器
# =============================================================================
class PocketShellPanel extends PanelContainer:
	var is_dark: bool = false
	var corner_radius: int = 12

	func _init(p_dark: bool = false, p_radius: int = 12, pad_h: int = 10, pad_v: int = 8) -> void:
		is_dark = p_dark
		corner_radius = p_radius
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		add_theme_stylebox_override("panel", ValleyPocketUiTheme.make_shell_style(is_dark, corner_radius, pad_h, pad_v))


# =============================================================================
# PocketLcdPanel: 9-Slice 阶梯像素倒角 + 3px 点阵下沉液晶屏容器
# =============================================================================
class PocketLcdPanel extends PanelContainer:
	var is_dark: bool = false
	var corner_radius: int = 10

	func _init(p_dark: bool = false, p_radius: int = 10, pad_h: int = 10, pad_v: int = 8) -> void:
		is_dark = p_dark
		corner_radius = p_radius
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		add_theme_stylebox_override("panel", ValleyPocketUiTheme.make_lcd_style(is_dark, corner_radius, pad_h, pad_v))


# =============================================================================
# PocketKeyButton: 2px 阶梯像素倒角千禧实体侧厚键帽 + 自动木质/塑料微音效
# =============================================================================
class PocketKeyButton extends Button:
	var icon_name: String = "cube"
	var display_label: String = ""
	var icon_only: bool = true
	var is_dark: bool = false
	var tone: String = "normal" # "normal" | "mint" | "coral" | "teal" | "danger"
	var corner_badge: String = ""
	var corner_radius: int = 8
	var custom_face_tex: Texture2D = null
	var bottom_accent_color: Color = Color(0, 0, 0, 0)
	var enable_sfx: bool = true

	var _hover_t: float = 0.0
	var _press_t: float = 0.0
	var _flash_icon: String = ""
	var _flash_tone: String = ""
	var _hover_tw: Tween = null
	var _press_tw: Tween = null
	var _flash_tw: Tween = null

	func _init(
		p_icon: String = "cube",
		p_tip: String = "",
		p_dark: bool = false,
		p_tone: String = "normal",
		p_size: Vector2 = Vector2(38, 38),
		p_icon_only: bool = true,
		p_display_label: String = ""
	) -> void:
		icon_name = p_icon
		tooltip_text = p_tip
		is_dark = p_dark
		tone = p_tone
		icon_only = p_icon_only
		display_label = p_display_label
		custom_minimum_size = p_size
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST if (p_icon_only or p_display_label.is_empty()) else CanvasItem.TEXTURE_FILTER_LINEAR
		focus_mode = Control.FOCUS_NONE
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		flat = true
		clip_text = true
		var empty_sb := StyleBoxEmpty.new()
		add_theme_stylebox_override("normal", empty_sb)
		add_theme_stylebox_override("hover", empty_sb)
		add_theme_stylebox_override("pressed", empty_sb)
		add_theme_stylebox_override("disabled", empty_sb)
		add_theme_stylebox_override("focus", empty_sb)
		var trans := Color(0, 0, 0, 0)
		add_theme_color_override("font_color", trans)
		add_theme_color_override("font_hover_color", trans)
		add_theme_color_override("font_pressed_color", trans)
		add_theme_color_override("font_hover_pressed_color", trans)
		add_theme_color_override("font_focus_color", trans)
		add_theme_color_override("font_disabled_color", trans)
		mouse_entered.connect(_on_mouse_entered)
		mouse_exited.connect(_on_mouse_exited)
		button_down.connect(_on_button_down)
		button_up.connect(_on_button_up)

	func _get_minimum_size() -> Vector2:
		if icon_only or display_label.is_empty():
			return custom_minimum_size
		var f := ValleyPocketUiTheme.get_pixel_font()
		if f == null:
			return custom_minimum_size
		var tw := f.get_string_size(display_label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
		var ic_w := 0.0 if icon_name.is_empty() else (16.0 if custom_minimum_size.y <= 33.0 else 28.0)
		return Vector2(maxf(custom_minimum_size.x, roundf(tw + ic_w + 18.0)), custom_minimum_size.y)

	func set_active_mint(active: bool, inactive_tone: String = "normal") -> void:
		var next_t := "mint" if active else inactive_tone
		if tone != next_t:
			tone = next_t
			queue_redraw()

	func set_icon_and_tip(new_icon: String, new_tip: String = "") -> void:
		icon_name = new_icon
		if not new_tip.is_empty():
			tooltip_text = new_tip
		queue_redraw()

	func flash_checkmark(duration_s: float = 1.25) -> void:
		if enable_sfx:
			ValleyPocketUiTheme.play_sfx("success", self)
		if is_instance_valid(_flash_tw):
			_flash_tw.kill()
		_flash_icon = "check"
		_flash_tone = "mint"
		queue_redraw()
		_flash_tw = create_tween()
		_flash_tw.tween_interval(duration_s)
		_flash_tw.tween_callback(func() -> void:
			_flash_icon = ""
			_flash_tone = ""
			queue_redraw()
		)

	func _set_hover_t(v: float) -> void:
		_hover_t = v
		queue_redraw()

	func _set_press_t(v: float) -> void:
		_press_t = v
		queue_redraw()

	func _on_mouse_entered() -> void:
		if disabled:
			return
		if is_instance_valid(_hover_tw):
			_hover_tw.kill()
		_hover_tw = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_hover_tw.tween_method(_set_hover_t, _hover_t, 1.0, 0.13)

	func _on_mouse_exited() -> void:
		if is_instance_valid(_hover_tw):
			_hover_tw.kill()
		_hover_tw = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_hover_tw.tween_method(_set_hover_t, _hover_t, 0.0, 0.11)

	func _on_button_down() -> void:
		if disabled:
			return
		if enable_sfx:
			ValleyPocketUiTheme.play_sfx("press", self)
		if is_instance_valid(_press_tw):
			_press_tw.kill()
		_press_tw = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_press_tw.tween_method(_set_press_t, _press_t, 1.0, 0.07)

	func _on_button_up() -> void:
		if is_instance_valid(_press_tw):
			_press_tw.kill()
		_press_tw = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_press_tw.tween_method(_set_press_t, _press_t, 0.0, 0.11)

	func _resolve_palette(eff_tone: String) -> Dictionary:
		match eff_tone:
			"mint":
				return {
					"top": ValleyPocketUiTheme.COL_MINT.lerp(ValleyPocketUiTheme.COL_MINT_HOVER, _hover_t),
					"hi": ValleyPocketUiTheme.COL_MINT_HI,
					"side": ValleyPocketUiTheme.COL_MINT_SIDE,
					"ink": ValleyPocketUiTheme.COL_MINT_INK
				}
			"coral":
				return {
					"top": ValleyPocketUiTheme.COL_CORAL.lerp(ValleyPocketUiTheme.COL_CORAL_HOVER, _hover_t),
					"hi": ValleyPocketUiTheme.COL_CORAL_HI,
					"side": ValleyPocketUiTheme.COL_CORAL_SIDE,
					"ink": ValleyPocketUiTheme.COL_CORAL_INK
				}
			"teal":
				return {
					"top": ValleyPocketUiTheme.COL_TEAL.lerp(ValleyPocketUiTheme.COL_TEAL_HOVER, _hover_t),
					"hi": ValleyPocketUiTheme.COL_TEAL_HI,
					"side": ValleyPocketUiTheme.COL_TEAL_SIDE,
					"ink": ValleyPocketUiTheme.COL_TEAL_INK
				}
			"danger":
				return {
					"top": ValleyPocketUiTheme.COL_DANGER.lerp(ValleyPocketUiTheme.COL_DANGER_HOVER, _hover_t),
					"hi": ValleyPocketUiTheme.COL_DANGER_HI,
					"side": ValleyPocketUiTheme.COL_DANGER_SIDE,
					"ink": ValleyPocketUiTheme.COL_DANGER_INK
				}
		if is_dark:
			return {
				"top": ValleyPocketUiTheme.COL_DARK_KEY.lerp(ValleyPocketUiTheme.COL_DARK_KEY_HOVER, _hover_t),
				"hi": ValleyPocketUiTheme.COL_DARK_KEY_HI,
				"side": ValleyPocketUiTheme.COL_DARK_KEY_SIDE,
				"ink": ValleyPocketUiTheme.COL_DARK_TEXT
			}
		return {
			"top": ValleyPocketUiTheme.COL_LIGHT_KEY.lerp(ValleyPocketUiTheme.COL_LIGHT_KEY_HOVER, _hover_t),
			"hi": ValleyPocketUiTheme.COL_LIGHT_KEY_HI,
			"side": ValleyPocketUiTheme.COL_LIGHT_KEY_SIDE,
			"ink": ValleyPocketUiTheme.COL_LIGHT_TEXT
		}

	func _draw_stepped_pixel_box(r: Rect2, fill_c: Color, border_c: Color, hi_c: Color, show_hi: bool) -> void:
		var x := roundf(r.position.x)
		var y := roundf(r.position.y)
		var w := roundf(r.size.x)
		var h := roundf(r.size.y)
		if w < 10.0 or h < 10.0:
			return
		# 2px staircase pixel corners (outer border_c, inner fill_c)
		draw_rect(Rect2(x + 4.0, y, w - 8.0, h), border_c, true)
		draw_rect(Rect2(x + 2.0, y + 2.0, w - 4.0, h - 4.0), border_c, true)
		draw_rect(Rect2(x, y + 4.0, w, h - 8.0), border_c, true)

		draw_rect(Rect2(x + 4.0, y + 2.0, w - 8.0, h - 4.0), fill_c, true)
		draw_rect(Rect2(x + 2.0, y + 4.0, w - 4.0, h - 8.0), fill_c, true)

		if show_hi and w > 12.0:
			draw_rect(Rect2(x + 4.0, y + 2.0, w - 8.0, 2.0), Color(hi_c.r, hi_c.g, hi_c.b, 0.82), true)

	func _draw() -> void:
		var eff_tone := _flash_tone if not _flash_tone.is_empty() else tone
		var eff_icon := _flash_icon if not _flash_icon.is_empty() else icon_name
		var pal := _resolve_palette(eff_tone)

		var side_h := 3.0
		var y_shift := roundf(lerpf(0.0, -2.0, _hover_t) + lerpf(0.0, 2.0, _press_t))
		var cap_h := maxf(16.0, roundf(size.y - side_h))
		var side_c: Color = pal["side"]
		var top_c: Color = pal["top"]
		var hi_c: Color = pal["hi"]

		# Lower side-thickness pixel block
		_draw_stepped_pixel_box(Rect2(Vector2(0.0, side_h), Vector2(size.x, cap_h)), side_c, ValleyPocketUiTheme.COL_INK, hi_c, false)
		# Top movable keycap face
		_draw_stepped_pixel_box(Rect2(Vector2(0.0, y_shift), Vector2(size.x, cap_h)), top_c, ValleyPocketUiTheme.COL_INK, hi_c, true)

		var ink_c: Color = pal["ink"]
		if disabled:
			ink_c.a = 0.94 if eff_tone == "mint" else 0.45

		var f := ValleyPocketUiTheme.get_pixel_font()
		var show_txt := (not icon_only) and (not display_label.is_empty())
		if custom_face_tex != null:
			var avail := maxf(18.0, floorf(minf(size.x - 6.0, cap_h - 5.0)))
			var tex_sz := custom_face_tex.get_size()
			var max_dim := maxf(1.0, maxf(tex_sz.x, tex_sz.y))
			var draw_dim := 24.0 if size.x <= 34.0 else avail
			if size.x > 34.0 and max_dim <= avail and max_dim >= avail - 4.0:
				draw_dim = max_dim
			var fsz := Vector2(roundf(tex_sz.x * draw_dim / max_dim), roundf(tex_sz.y * draw_dim / max_dim))
			var fp := Vector2(roundf((size.x - fsz.x) * 0.5), roundf(y_shift + (cap_h - fsz.y) * 0.5))
			draw_texture_rect(custom_face_tex, Rect2(fp, fsz), false)
			if bottom_accent_color.a > 0.01:
				draw_rect(Rect2(4.0, roundf(y_shift + cap_h - 4.0), maxf(4.0, size.x - 8.0), 2.0), bottom_accent_color, true)
		elif show_txt and f != null:
			# Use crisp 1x (12x12) or 2x (24x24) integer pixel icon beside label
			var ic_px := 12 if cap_h <= 30.0 else 24
			var ic_tex := ValleyPocketUiTheme.get_icon(eff_icon, ink_c, ic_px) if not eff_icon.is_empty() else null
			var txt_sz := f.get_string_size(display_label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12)
			var gap := float(ic_px + 4) if ic_tex != null else 0.0
			var total_w := txt_sz.x + gap
			var sx := roundf((size.x - total_w) * 0.5)
			if ic_tex != null:
				draw_texture(ic_tex, Vector2(sx, roundf(y_shift + (cap_h - float(ic_px)) * 0.5)))
				sx += gap
			var ty := roundf(y_shift + (cap_h + f.get_ascent(12) - f.get_descent(12)) * 0.5)
			draw_string(f, Vector2(sx, ty), display_label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, ink_c)
		else:
			var ic_sz := 12 if minf(size.x, cap_h) < 27.0 else 24
			var ic_only_tex := ValleyPocketUiTheme.get_icon(eff_icon, ink_c, ic_sz)
			if ic_only_tex != null:
				var ip := Vector2(roundf((size.x - float(ic_sz)) * 0.5), roundf(y_shift + (cap_h - float(ic_sz)) * 0.5))
				draw_texture(ic_only_tex, ip)

		if not corner_badge.is_empty() and f != null:
			var bw := maxf(16.0, roundf(f.get_string_size(corner_badge, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x + 6.0))
			var bx := roundf(size.x - bw + 2.0)
			var by := roundf(y_shift - 3.0)
			var b_fill := ValleyPocketUiTheme.COL_MINT if not is_dark else ValleyPocketUiTheme.COL_TEAL
			draw_rect(Rect2(bx + 2.0, by, bw - 4.0, 15.0), ValleyPocketUiTheme.COL_INK, true)
			draw_rect(Rect2(bx, by + 2.0, bw, 11.0), ValleyPocketUiTheme.COL_INK, true)
			draw_rect(Rect2(bx + 2.0, by + 2.0, bw - 4.0, 11.0), b_fill, true)
			draw_string(f, Vector2(bx + 3.0, by + 12.0), corner_badge, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, ValleyPocketUiTheme.COL_INK_DEEP)


static var _root_theme: Theme = null

static func get_root_theme() -> Theme:
	if _root_theme != null:
		return _root_theme
	var th := Theme.new()
	var f := get_pixel_font()
	if f != null:
		th.default_font = f
		th.default_font_size = 12
		th.set_font("font", "TooltipLabel", f)
	th.set_font_size("font_size", "TooltipLabel", 12)
	th.set_color("font_color", "TooltipLabel", Color("#FAF4E6"))
	var tip_sb := make_pixel_tile_style(Color("#2C2522"), COL_INK, Color("#49403B"), 6)
	th.set_stylebox("panel", "TooltipPanel", tip_sb)
	if f != null:
		th.set_font("font", "PopupMenu", f)
	th.set_font_size("font_size", "PopupMenu", 12)
	th.set_color("font_color", "PopupMenu", COL_DARK_TEXT)
	th.set_color("font_hover_color", "PopupMenu", Color("#FFFDF8"))
	th.set_color("font_disabled_color", "PopupMenu", COL_DARK_DIM)
	th.set_stylebox("panel", "PopupMenu", make_shell_style(true, 10, 8, 8))
	th.set_stylebox("hover", "PopupMenu", make_pixel_tile_style(COL_DARK_KEY_HOVER, COL_INK, COL_DARK_KEY_HI, 4))
	# Hide thick ugly default ScrollBars globally inside Pocket Mai UI roots
	var empty_scroll := StyleBoxEmpty.new()
	for cls_s in ["HScrollBar", "VScrollBar"]:
		for prop_s in ["scroll", "scroll_focus", "grabber", "grabber_highlight", "grabber_pressed"]:
			th.set_stylebox(prop_s, cls_s, empty_scroll)
	_root_theme = th
	return th
