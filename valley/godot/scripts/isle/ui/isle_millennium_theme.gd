extends RefCounted
class_name IsleMillenniumTheme
## MaiValley × MaiBot Millennium (千禧) Cozy Rounded Hardware UI Design System.
## Combines MaiBot WebUI's authentic 3-material Y2K hardware craft with cozy pixel-stepped rounded corners
## and curated 2-color duotone pixel UI icons tailored for MaiValley's warm HD-2D island tone:
##   1. Molded Beige Plastic Chassis (#DDD4BF / #EBE4D2) w/ cozy 4px pixel-rounded corners, 5px speckle grain,
##      2px #5A544A outline, 2px top-left highlight (#F6F1E3), 2px bottom-right bevel (#BDB39C),
##      soft stepped offset shadow, 4-stripe retro emblem, cooling louvers, green LEDs & engraved grooves.
##   2. Recessed Dot-Matrix LCD (#FBF9F0) & Dark Oscilloscope (#403C37) w/ cozy 2px chamfered corners
##      and 3px inner top-left drop shadow.
##   3. Chunky Rounded 3D Mechanical Keycaps (#F3EEE1 neutral / #8FD6A0 mint / #F08A5D coral CTA)
##      w/ 2px chamfered corners, 5px extruded skirt, glossy bevel & 2px physical press sink.
##   4. Curated 2-Color Duotone Pixel UI Icons (zero monochrome dullness, strictly pure_black_px == 0!).

const IconAtlas = preload("res://scripts/isle/ui/isle_pixel_icon_atlas.gd")

const COL_SHELL := Color("#DDD4BF")
const COL_PANEL := Color("#EBE4D2")
const COL_CHASSIS_CREAM := Color("#F5EFE0")
const COL_HI := Color("#F6F1E3")
const COL_LO := Color("#BDB39C")
const COL_DROP := Color("#9C927B")
const COL_LINE := Color("#5A544A")
const COL_INK := Color("#4A443A")
const COL_INK_DEEP := Color("#2F2B25")
const COL_PRINT := Color("#5F5849")
const COL_VENT := Color("#A89E87")

const COL_SCREEN := Color("#FBF9F0")
const COL_SCREEN_INK := Color("#3A3833")
const COL_SCREEN_DIM := Color("#66625A")
const COL_SCREEN_SHADE := Color(0.24, 0.22, 0.19, 0.17)
const COL_SCREEN_GRID := Color(0.24, 0.22, 0.19, 0.045)
const COL_RULE := Color("#D3CEC0")

const COL_SCOPE := Color("#403C37")
const COL_SCOPE_GRID := Color("#5A554D")
const COL_SCOPE_INK := Color("#DED7C4")

const COL_KEY := Color("#F3EEE1")
const COL_KEY_SIDE := Color("#C2B8A1")
const COL_KEY_HI := Color("#FFFAF0")
const COL_KEY_HOVER := Color("#FBF7EC")

const COL_ON := Color("#86D69D")
const COL_ON_INK := Color("#1E3526")
const COL_ON_SIDE := Color("#509C68")
const COL_ACCENT_TEXT := Color("#26754B")

const COL_HOT := Color("#F2885A")
const COL_HOT_INK := Color("#342018")
const COL_HOT_SIDE := Color("#BE5A34")
const COL_HOT_HI := Color("#FFD4BE")

const COL_DANGER := Color("#C2452F")
const COL_DANGER_SIDE := Color("#8F3020")
const COL_LED := Color("#4FD07A")
const COL_METER := Color("#3FAE72")
const COL_METER_TRACK := Color("#D6D0C0")
const COL_GOLD := Color("#DFB553")
const COL_FLOAT_SHADOW := Color(0.29, 0.27, 0.23, 0.28)
const COL_BACKDROP := Color(0.18, 0.16, 0.14, 0.44)
const COL_SPECK := Color(0.35, 0.33, 0.29, 0.085)

const RAINBOW_STRIPES := [Color("#E45B49"), Color("#E6B84C"), Color("#6BC484"), Color("#4A7BA8")]

## Canonical Semantic Status Pill Triples (`aesthetic-foundation.md` §2.3)
const STATUS_OK_BG := Color("#EAF6ED")
const STATUS_OK_BORDER := Color("#98C9A4")
const STATUS_OK_FG := Color("#246E44")

const STATUS_WARN_BG := Color("#FFF2DE")
const STATUS_WARN_BORDER := Color("#E2B678")
const STATUS_WARN_FG := Color("#8C4D16")

const STATUS_DANGER_BG := Color("#FCE8E4")
const STATUS_DANGER_BORDER := Color("#DF9E92")
const STATUS_DANGER_FG := Color("#9B2E1E")

const STATUS_INFO_BG := Color("#EAF2FA")
const STATUS_INFO_BORDER := Color("#ACC8E2")
const STATUS_INFO_FG := Color("#2E5C84")


static func get_status_pill_colors(kind: String) -> Dictionary:
	match kind:
		"ok", "mint", "ready":
			return {"bg": STATUS_OK_BG, "border": STATUS_OK_BORDER, "fg": STATUS_OK_FG}
		"warn", "amber":
			return {"bg": STATUS_WARN_BG, "border": STATUS_WARN_BORDER, "fg": STATUS_WARN_FG}
		"danger", "error":
			return {"bg": STATUS_DANGER_BG, "border": STATUS_DANGER_BORDER, "fg": STATUS_DANGER_FG}
		_:
			return {"bg": STATUS_INFO_BG, "border": STATUS_INFO_BORDER, "fg": STATUS_INFO_FG}


static func draw_status_pill(
	ci: CanvasItem,
	r: Rect2,
	icon_name: String,
	text: String,
	kind: String = "info",
	centered: bool = true
) -> void:
	var pal := get_status_pill_colors(kind)
	draw_badge_pill(ci, r, icon_name, text, pal["bg"] as Color, pal["border"] as Color, pal["fg"] as Color, centered)

## Unified 3-tier integer pixel viewport classification (replaces broken `vs.x <= 760` checks!):
##   - TIER_TINY (0): 540x360 (1x small window)
##   - TIER_WIDE_SHORT (1): 640x360 (1080p 3x, 1440p 4x, 720p 2x — wide 16:9, short 360px height)
##   - TIER_DESKTOP (2): 660x414+ (1320x828 2x and taller displays)
const TIER_TINY: int = 0
const TIER_WIDE_SHORT: int = 1
const TIER_DESKTOP: int = 2

## 4px Base Spacing System & Proximity Hierarchy (intra-group < inter-group < section < screen):
##   SP_4  (4px)  : Micro gap (icon-to-label, tightly bound pill pairs, 8-dir stepper)
##   SP_8  (8px)  : Intra-group gap (sibling buttons in one functional cluster, compact margin)
##   SP_12 (12px) : Inter-group gap / Compact panel padding / Destructive & exit quarantine detent
##   SP_16 (16px) : Desktop panel padding / Major functional group or split-pane gutter
##   SP_24 (24px) : Section separation (distinct settings / inspector sections)
##   SP_32 (32px) : Desktop macro section separation / dual-page spread margin
##   SP_48 (48px) : Standard desktop module header height & hero display rhythm
const SP_4: float = 4.0
const SP_8: float = 8.0
const SP_12: float = 12.0
const SP_16: float = 16.0
const SP_20: float = 20.0
const SP_24: float = 24.0
const SP_32: float = 32.0
const SP_48: float = 48.0

## Standardized 4px-aligned tactile keycap heights (eliminates mixed 21/22/26/30/34px rows):
const H_KEY_SM: float = 24.0
const H_KEY_MD: float = 28.0
const H_KEY_LG: float = 36.0


static func ui_tier(vs: Vector2) -> int:
	if vs.x <= 580.0:
		return TIER_TINY
	if vs.y <= 380.0:
		return TIER_WIDE_SHORT
	return TIER_DESKTOP


static func is_tiny_ui(vs: Vector2) -> bool:
	return ui_tier(vs) == TIER_TINY


static func is_short_ui(vs: Vector2) -> bool:
	return ui_tier(vs) != TIER_DESKTOP


const ICON_ALIASES := {
	"bells": "coin",
	"coffee": "coffee_cup",
	"flower": "sakura",
	"chair": "sofa",
	"soup": "cooking_pot",
	"seat": "sofa",
	"glasses_frame": "glasses",
	"time": "clock",
}

## Curated 2-color duotone palettes for pixel UI icons: [primary (#), accent (+)]
const ICON_DUOTONE := {
	"wear_back": [Color("#70452C"), Color("#EAB36B")],
	"hair_bow": [Color("#893C57"), Color("#F498AC")],
	"paint_mirror": [Color("#37536B"), Color("#4F91C1")],
	"phone": [Color("#4A443A"), Color("#6BC484")],
	"bag": [Color("#7A4F38"), Color("#E6B84C")],
	"tool_ring": [Color("#4A6478"), Color("#F08A5D")],
	"camera": [Color("#385A82"), Color("#78C4E4")],
	"nook_stamp": [Color("#2F6D4B"), Color("#7CD49B")],
	"butterfly": [Color("#6A4232"), Color("#EAB84C")],
	"diy_card": [Color("#7D4B3B"), Color("#F08A5D")],
	"shirt_pen": [Color("#7C3B54"), Color("#F4A4B4")],
	"map": [Color("#3E6E48"), Color("#70B8D4")],
	"passport": [Color("#3F6149"), Color("#E6B84C")],
	"users": [Color("#584972"), Color("#EE9B7A")],
	"hardhat": [Color("#7A5228"), Color("#F2C44E")],
	"shop": [Color("#7B4236"), Color("#F08A5D")],
	"book": [Color("#36645B"), Color("#E6B84C")],
	"flag": [Color("#3C658C"), Color("#F08A5D")],
	"sliders": [Color("#4E473E"), Color("#5FB87A")],
	"close": [Color("#4E473E"), Color("#D96852")],
	"sparkle": [Color("#C98A2E"), Color("#F4C858")],
	"apple": [Color("#DC5C4E"), Color("#72BC5C")],
	"bell_bag": [Color("#D69E2E"), Color("#E65C4E")],
	"sun": [Color("#D98C36"), Color("#F8D466")],
	"moon": [Color("#4C72A8"), Color("#A8D2F4")],
	"snow": [Color("#5488A8"), Color("#B4E2F4")],
	"snowflake": [Color("#4A80A4"), Color("#A6DAF2")],
	"leaf": [Color("#3F7C4B"), Color("#86CE7C")],
	"leaf_item": [Color("#48824E"), Color("#94D47A")],
	"tent": [Color("#7A5236"), Color("#F0B85A")],
	"heart": [Color("#D85858"), Color("#F8A8A8")],
	"music": [Color("#4E6E98"), Color("#F08A5D")],
	"fish": [Color("#3C7298"), Color("#78C4D8")],
	"fish_bait": [Color("#9E673B"), Color("#F5CA4B")],
	"coin": [Color("#C88E28"), Color("#F8D668")],
	"gift": [Color("#C8524C"), Color("#F4C458")],
	"chat": [Color("#4E5E72"), Color("#8FD6A0")],
	"fire": [Color("#D85C3A"), Color("#F8CA5A")],
	"star": [Color("#C88E28"), Color("#F8D668")],
	"mail": [Color("#5A4A3F"), Color("#F08A5D")],
	"envelope_open": [Color("#6E6559"), Color("#8FD6A0")],
	"deposit": [Color("#4A443A"), Color("#5FB87A")],
	"withdraw": [Color("#4A443A"), Color("#F08A5D")],
	"sort": [Color("#4A443A"), Color("#5FB87A")],
	"chart": [Color("#4A6478"), Color("#5FB87A")],
	"dawn": [Color("#C86D51"), Color("#F6C46A")],
	"dusk": [Color("#8C4E5E"), Color("#F0935B")],
	"undo": [Color("#4E473E"), Color("#78A8C8")],
	"redo": [Color("#4E473E"), Color("#78A8C8")],
	"rotate_90": [Color("#4A6478"), Color("#6BC484")],
	"rotate_45": [Color("#4A6478"), Color("#78C4E4")],
	"check": [Color("#2A6B46"), Color("#7CD49B")],
	"package": [Color("#7A5236"), Color("#E6B84C")],
	"folder": [Color("#7A5C3E"), Color("#E6B84C")],
	"roller": [Color("#6E4B3A"), Color("#F08A5D")],
	"hammer": [Color("#5A5047"), Color("#E6B84C")],
	"logout": [Color("#5A4A3F"), Color("#F08A5D")],
	"zoom_in": [Color("#385A82"), Color("#78C4E4")],
	"snorkel": [Color("#385A82"), Color("#78C4E4")],
	"scissors": [Color("#6E4B3A"), Color("#F08A5D")],
	"shirt": [Color("#7C3B54"), Color("#F4A4B4")],
	"pants": [Color("#3C587A"), Color("#8AB4D8")],
	"hat": [Color("#7A5236"), Color("#E6B84C")],
	"meteor": [Color("#4C568E"), Color("#F8D466")],
	"star_rating": [Color("#B58632"), Color("#FFE47A")],
	"guitar": [Color("#7D513B"), Color("#E6B84C")],
	"trophy": [Color("#946834"), Color("#F8D668")],
	"flower_bell": [Color("#3E7A4E"), Color("#E2A83B")],
	"vinyl": [Color("#3A3235"), Color("#F08A5D")],
	"palette": [Color("#6E4B3A"), Color("#F08A5D")],
	"sofa": [Color("#7A4F38"), Color("#8FD6A0")],
	"lamp": [Color("#6E583A"), Color("#F8D466")],
	"window": [Color("#4A6478"), Color("#A8D8F0")],
	"roof": [Color("#8C4A3C"), Color("#F08A5D")],
	"house_edit": [Color("#6A4B3A"), Color("#6BC484")],
	"home": [Color("#6A4B3A"), Color("#F08A5D")],
	"arch": [Color("#6A5848"), Color("#8FD6A0")],
	"cup": [Color("#6E4B3A"), Color("#E6B84C")],
	"fence_yard": [Color("#7A5A3E"), Color("#8FD6A0")],
	"cube_plus": [Color("#4A6478"), Color("#6BC484")],
	"overhead_view": [Color("#4A443A"), Color("#6BC484")],
	"roof_cutaway": [Color("#6E4B3A"), Color("#6BC484")],
	"pin": [Color("#4A443A"), Color("#F08A5D")],
	"hand": [Color("#7A5844"), Color("#F08A5D")],
	"chevron_left": [Color("#4A443A"), Color("#6E6559")],
	"chevron_right": [Color("#4A443A"), Color("#6E6559")],
	"search": [Color("#385A82"), Color("#78C4E4")],
	"terminal": [Color("#4A443A"), Color("#6BC484")],
	"sleep": [Color("#4C72A8"), Color("#F8D466")],
	"bridge": [Color("#6A5848"), Color("#F08A5D")],
	"plane": [Color("#385A82"), Color("#F08A5D")],
	"sakura": [Color("#C95C76"), Color("#F9BFD0")],
	"alert": [Color("#C8524C"), Color("#F8D466")],
	"question": [Color("#4A6478"), Color("#E6B84C")],
	"stamp": [Color("#6E4B3A"), Color("#6BC484")],
	"sweat": [Color("#4A80A4"), Color("#A6DAF2")],
	"tea": [Color("#6E4B3A"), Color("#8FD6A0")],
	"ticket": [Color("#36645B"), Color("#F2C44E")],
	"shovel_build": [Color("#6E4B3A"), Color("#F08A5D")],
	"waterfall": [Color("#386890"), Color("#A6E4F8")],
	"chamfer_corner": [Color("#3F764E"), Color("#94D89E")],
	"crop_wheat": [Color("#8C6232"), Color("#F8D464")],
	"cooking_pot": [Color("#4E4644"), Color("#F08A5D")],
	"coffee_cup": [Color("#6A4638"), Color("#C98B56")],
	"coffee_to_go": [Color("#5E4438"), Color("#8FD6A0")],
	"gyroid": [Color("#8E5A42"), Color("#F2C45A")],
	"gear": [Color("#4E473E"), Color("#78A8C8")],
	"rain": [Color("#4B7898"), Color("#9AD0EA")],
	"maple": [Color("#B85838"), Color("#EE9E4C")],
	"copy": [Color("#4A5C6E"), Color("#8FD6A0")],
	"newspaper": [Color("#5A4E42"), Color("#F08A5D")],
	"camera_album": [Color("#466482"), Color("#F2C45A")],
	"key_token": [Color("#8E642E"), Color("#F8D466")],
	"curtain": [Color("#7A4A58"), Color("#F4B8A8")],
	"owl": [Color("#6E4F3A"), Color("#F2C45A")],
	"wax_seal": [Color("#C84E44"), Color("#F8A894")],
	"lifebuoy": [Color("#C84E3B"), Color("#4C7396")],
	"shoes": [Color("#7A4F38"), Color("#F2C45A")],
	"water": [Color("#357BAE"), Color("#A6E2FA")],
	"crown": [Color("#B88022"), Color("#FFE57A")],
	"trash": [Color("#5A544A"), Color("#B8AE9A")],
	"clock": [Color("#385A82"), Color("#F2C45A")],
	"save_card": [Color("#35627A"), Color("#F2C45A")],
	"glasses": [Color("#4A443A"), Color("#86C8E8")],
	"bells": [Color("#C88E28"), Color("#F8D668")],
	"coffee": [Color("#6A4638"), Color("#C98B56")],
	"flower": [Color("#C95C76"), Color("#F9BFD0")],
	"chair": [Color("#7A4F38"), Color("#8FD6A0")],
	"soup": [Color("#4E4644"), Color("#F08A5D")],
	"seat": [Color("#7A4F38"), Color("#8FD6A0")],
	"lock": [Color("#7A5224"), Color("#F2C44E")],
	"unlock": [Color("#4E5B52"), Color("#8FD6A0")],
	"status_heart": [Color("#D8525C"), Color("#F4978E")],
	"desktop_pet": [Color("#35627A"), Color("#8FD6A0")],
	"compass": [Color("#385A82"), Color("#F2885A")],
	"piece": [Color("#6B4E35"), Color("#E69A58")],
	"focus_timer": [Color("#C84E3B"), Color("#6BC484")],
	"app_window": [Color("#385A82"), Color("#8FD6A0")],
	"nook_stop": [Color("#36645B"), Color("#8FD6A0")],
	"paint_brush": [Color("#6E4B3A"), Color("#F2885A")],
	"paint_line": [Color("#385A82"), Color("#78C4E4")],
	"paint_eraser": [Color("#7C3B54"), Color("#F4A4B4")],
	"paint_fill": [Color("#36645B"), Color("#86D69D")],
	"paint_pick": [Color("#4A5C6E"), Color("#F2C45A")],
	"save": [Color("#35627A"), Color("#F2C45A")],
	"cycle": [Color("#4A6478"), Color("#6BC484")],
	"dice": [Color("#6B4E35"), Color("#F2885A")],
}

## Additional 12x12 duotone pixel UI icons ('#' primary, '+' accent, '.' transparent)
const EXTRA_PIXEL_ICONS_12 := {
	"overhead_view": [
		".....##.....",
		".....++.....",
		"...#.++.#...",
		"....####....",
		".....##.....",
		".##########.",
		".#+++##+++#.",
		".#+++##+++#.",
		".##########.",
		".#+++##+++#.",
		".##########.",
		"............",
	],
	"roof_cutaway": [
		".....##.....",
		"...##++##...",
		".##++++++##.",
		"##........##",
		"............",
		"..#......#..",
		"..#..++..#..",
		"..#.#++#.#..",
		"..#.#++#.#..",
		"..########..",
		"............",
		"............",
	],
	"cycle": [
		"............",
		"........#...",
		".........#..",
		".##########.",
		".........#..",
		"........#...",
		"...+........",
		"..+.........",
		".++++++++++.",
		"..+.........",
		"...+........",
		"............",
	],
	"wear_back": [
		"....####....",
		"...#....#...",
		"..########..",
		".#++++++++#.",
		"##++####++##",
		"#.+#++++#+.#",
		"#.+######+.#",
		"#.+#++++#+.#",
		"#.+#++++#+.#",
		"##+######+##",
		".#++++++++#.",
		"..########..",
	],
	"hair_bow": [
		"............",
		".##......##.",
		"#++##..##++#",
		"#++++##++++#",
		"#++######++#",
		"#+++#+##+++#",
		"#++######++#",
		"#++##..##++#",
		".##+#..#+##.",
		"..#+#..#+#..",
		"..##....##..",
		"............",
	],
	"paint_brush": [
		".........##.",
		"........#+##",
		".......#+++#",
		"......#+++#.",
		".....#+++#..",
		"....#+++#...",
		"...#####....",
		"..#++++#....",
		".#++++#.....",
		".#+++#......",
		"#++##.......",
		"###.........",
	],
	"paint_line": [
		"........####",
		"........#++#",
		"........#++#",
		".......#####",
		"......##....",
		".....##.....",
		"....##......",
		"...##.......",
		"#####.......",
		"#++#........",
		"#++#........",
		"####........",
	],
	"paint_fill": [
		"...##.......",
		"..#..#......",
		"..#.#.#.....",
		"..##...#....",
		".#..#...#...",
		"#....#...#..",
		".#++++++#...",
		"..#++++#..+.",
		"...#++#..+++",
		"....##...+++",
		"..........+.",
		"............",
	],
	"paint_pick": [
		"........###.",
		".......####.",
		"....#..####.",
		".....#####..",
		"....#..##...",
		"...#..#.##..",
		"..#..#...#..",
		".#++#.......",
		".#+#........",
		"##.....++...",
		".......++...",
		"............",
	],
	"paint_mirror": [
		".....##.....",
		".#...##...+.",
		".##......++.",
		".###.##.+++.",
		".###.##.+++.",
		".###....+++.",
		".###.##.+++.",
		".###.##.+++.",
		".##......++.",
		".#...##...+.",
		".....##.....",
		"............",
	],
	"paint_eraser": [
		"............",
		"......###...",
		".....#+++#..",
		"....#+++++#.",
		"...#+++++++#",
		"..###+++++#.",
		".#...##++#..",
		"#......##...",
		".#....#.....",
		"..#..#......",
		"...########.",
		"............",
	],
	"newspaper": [
		".##########.",
		"##++++++++##",
		"##+##+####+#",
		"##++++++++##",
		"##+##+###+##",
		"##+##+####+#",
		"##++++++++##",
		"##+#######+#",
		"##++++++++##",
		".##########.",
		"..########..",
		"............",
	],
	"camera_album": [
		".#########..",
		"##+++++++##.",
		"##+##+##+##.",
		"##+++++++##.",
		"##+#####+##.",
		"##+++++++##.",
		"###########.",
		"..##++++++##",
		"..##++++++##",
		"..##########",
		"............",
		"............",
	],
	"key_token": [
		"....####....",
		"...##++##...",
		"..##+..+##..",
		"...##++##...",
		"....####....",
		".....##.....",
		".....####...",
		".....##.....",
		".....#####..",
		".....##.....",
		".....##.....",
		"............",
	],
	"lock": [
		"............",
		"....####....",
		"...##..##...",
		"...#....#...",
		"...#....#...",
		"..########..",
		"..#++++++#..",
		"..#++##++#..",
		"..#++##++#..",
		"..#++++++#..",
		"..########..",
		"............",
	],
	"unlock": [
		".....####...",
		"....##..##..",
		"........##..",
		"........#...",
		"........#...",
		"..########..",
		"..#++++++#..",
		"..#++##++#..",
		"..#++##++#..",
		"..#++++++#..",
		"..########..",
		"............",
	],
	"status_heart": [
		"............",
		"..###..###..",
		".##+####+##.",
		"##++########",
		"##++########",
		"############",
		".##########.",
		"..########..",
		"...######...",
		"....####....",
		".....##.....",
		"............",
	],
	"curtain": [
		"############",
		".##+####+##.",
		".##++##++##.",
		".###++++###.",
		".###++++###.",
		".##++++++##.",
		".##++..++##.",
		".##+....+##.",
		".##......##.",
		".##......##.",
		"............",
		"............",
	],
	"owl": [
		"..##....##..",
		".##########.",
		"##+######+##",
		"##++#++#++##",
		"############",
		".###++++###.",
		".##++++++##.",
		".##+#++#+##.",
		"..########..",
		"...##..##...",
		"............",
		"............",
	],
	"wax_seal": [
		"....####....",
		"..########..",
		".###++++###.",
		".##++##++##.",
		".##+####+##.",
		".##++##++##.",
		".###++++###.",
		"..########..",
		"...##..##...",
		"..###..###..",
		"............",
		"............",
	],
	"shoes": [
		"..#####.....",
		".##+++##....",
		".##+++##....",
		".##++###....",
		".##++++###..",
		".##++++++##.",
		".##+++++++##",
		".###########",
		".##+++++++##",
		"..#########.",
		"............",
		"............",
	],
	"clock": [
		"...######...",
		".##++++++##.",
		".#++####++#.",
		"#+###++###+#",
		"#+###++###+#",
		"#+###++++#+#",
		"#+###++++#+#",
		"#+########+#",
		".#++####++#.",
		".##++++++##.",
		"...######...",
		"............",
	],
	"glasses": [
		"............",
		"..###..###..",
		".#++####++#.",
		"##++####++##",
		"#+++#..#+++#",
		"#+++#..#+++#",
		".###....###.",
		"............",
		"............",
		"............",
		"............",
		"............",
	],
	"crown": [
		"............",
		".#...##...#.",
		"##..####..##",
		"###+####+###",
		"##++++++++##",
		"##+#++++#+##",
		"##++++++++##",
		".##########.",
		".##++++++##.",
		"..########..",
		"............",
		"............",
	],
	"trash": [
		"....####....",
		".##########.",
		".##########.",
		"..#++++++#..",
		"..#+#++#+#..",
		"..#+#++#+#..",
		"..#+#++#+#..",
		"..#+#++#+#..",
		"..#++++++#..",
		"...######...",
		"............",
		"............",
	],
	"water": [
		".....##.....",
		"....####....",
		"...##++##...",
		"..##++++##..",
		".##++##++##.",
		".##+####+##.",
		".##++++++##.",
		".##++++++##.",
		"..##++++##..",
		"...######...",
		"............",
		"............",
	],
}


class KeycapState extends RefCounted:
	var hover_id: String = ""
	var pressed_id: String = ""
	var _click_origin: String = ""

	func reset(ctrl: Control = null) -> void:
		hover_id = ""
		pressed_id = ""
		_click_origin = ""
		if ctrl != null and is_instance_valid(ctrl):
			ctrl.mouse_default_cursor_shape = Control.CURSOR_ARROW

	func is_hovered(id: String) -> bool:
		return (not id.is_empty()) and hover_id == id

	func is_pressed(id: String) -> bool:
		return (not id.is_empty()) and pressed_id == id

	func set_hover(id: String, ctrl: Control = null) -> bool:
		var changed := hover_id != id
		hover_id = id
		if ctrl != null and is_instance_valid(ctrl):
			var want_cursor := Control.CURSOR_POINTING_HAND if not id.is_empty() else Control.CURSOR_ARROW
			if ctrl.mouse_default_cursor_shape != want_cursor:
				ctrl.mouse_default_cursor_shape = want_cursor
		return changed

	func set_pressed(id: String) -> bool:
		var changed := pressed_id != id
		pressed_id = id
		return changed

	func update(ctrl: Control, event: InputEvent, hit_rects: Dictionary) -> bool:
		return IsleMillenniumTheme.update_pointer_state(ctrl, event, hit_rects, self)

	## Opt in to release-to-activate. Dragging off lifts the key, returning depresses it again.
	func update_click(ctrl: Control, event: InputEvent, hit_rects: Dictionary) -> bool:
		update(ctrl, event, hit_rects)
		if event is InputEventMouseMotion and not _click_origin.is_empty():
			if not (event.button_mask & MOUSE_BUTTON_MASK_LEFT):
				_click_origin = ""
			if set_pressed(_click_origin if hover_id == _click_origin else ""):
				ctrl.queue_redraw()
		elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			if event.canceled:
				reset(ctrl)
				ctrl.queue_redraw()
			elif event.pressed:
				_click_origin = pressed_id
			else:
				var target := _click_origin
				_click_origin = ""
				# Emulated touches deliberately clear hover_id on release.
				return hit_rects.has(target) and (hit_rects[target] as Rect2).has_point(event.position)
		return false


static func get_keycap_state(ctrl: Control) -> KeycapState:
	if ctrl == null:
		return KeycapState.new()
	if ctrl.has_meta("_isle_keycap_state"):
		var existing: Variant = ctrl.get_meta("_isle_keycap_state")
		if existing is KeycapState:
			return existing as KeycapState
	var ks := KeycapState.new()
	ctrl.set_meta("_isle_keycap_state", ks)
	return ks


static func _hit_test_rects(pos: Vector2, hit_rects: Dictionary) -> String:
	for k in hit_rects.keys():
		var rv: Variant = hit_rects[k]
		if rv is Rect2:
			var r := rv as Rect2
			if r.has_area() and r.has_point(pos):
				return String(k)
	return ""


static func update_pointer_state(ctrl: Control, event: InputEvent, hit_rects: Dictionary, state: KeycapState = null) -> bool:
	## Reusable interactive 3D keycap pointer tracker: updates hover_id / pressed_id,
	## sets CURSOR_POINTING_HAND over any interactive rect, and calls ctrl.queue_redraw() on change.
	if ctrl == null or event == null:
		return false
	var st := state if state != null else get_keycap_state(ctrl)
	var prev_h := st.hover_id
	var prev_p := st.pressed_id
	var is_touch_emu := (event.device == InputEvent.DEVICE_ID_EMULATION)
	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if is_touch_emu and (mm.button_mask & MOUSE_BUTTON_MASK_LEFT) == 0:
			st.hover_id = ""
		else:
			st.hover_id = _hit_test_rects(mm.position, hit_rects)
		if not st.pressed_id.is_empty() and (mm.button_mask & MOUSE_BUTTON_MASK_LEFT) == 0:
			st.pressed_id = ""
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			var hid := _hit_test_rects(mb.position, hit_rects)
			if mb.pressed:
				st.pressed_id = hid
				st.hover_id = "" if is_touch_emu else hid
			else:
				st.pressed_id = ""
				st.hover_id = "" if is_touch_emu else hid
	var want_cursor := Control.CURSOR_POINTING_HAND if not st.hover_id.is_empty() else Control.CURSOR_ARROW
	if ctrl.mouse_default_cursor_shape != want_cursor:
		ctrl.mouse_default_cursor_shape = want_cursor
	var changed := (st.hover_id != prev_h or st.pressed_id != prev_p)
	if changed:
		ctrl.queue_redraw()
	return changed

static var _speck_tex: ImageTexture = null
static var _lcd_grid_tex: ImageTexture = null
static var _duotone_cache: Dictionary = {}
static var _input_style_cache: Dictionary = {}
static var _nineslice_fill_masks: Dictionary = {}
static var _nineslice_ring_masks: Dictionary = {}
static var _ring_mask_cache: Dictionary = {}
static var _ring_mask_order: Array[int] = []
static var _glyph_w_cache: Dictionary = {}
static var truncation_audit_enabled: bool = false
static var truncation_audit_tag: String = ""
static var truncation_audit_hits: Array[Dictionary] = []

static var _INSETS_0: PackedInt32Array = PackedInt32Array()
static var _INSETS_1: PackedInt32Array = PackedInt32Array([1])
static var _INSETS_2: PackedInt32Array = PackedInt32Array([2, 1])
static var _INSETS_3: PackedInt32Array = PackedInt32Array([3, 2, 1])
static var _INSETS_4: PackedInt32Array = PackedInt32Array([4, 2, 1, 1])
const _MAX_DUOTONE_CACHE := 512
const _MAX_INPUT_STYLE_CACHE := 64
const _MAX_RING_MASK_CACHE := 24
const _MAX_GLYPH_W_CACHE := 4096


static func _pixel_corner_insets(radius: int, w: int, h: int) -> PackedInt32Array:
	## Deterministic stepped pixel-art rounded corner profiles (zero heap alloc, zero AA).
	var max_r := mini(4, int(floorf(float(mini(w, h)) * 0.36)))
	var r := clampi(radius, 0, max_r)
	if r <= 0:
		return _INSETS_0
	if r == 1:
		return _INSETS_1
	if r == 2:
		return _INSETS_2
	if r == 3:
		return _INSETS_3
	return _INSETS_4


static func _get_nineslice_fill_mask(p_rad: int) -> ImageTexture:
	if _nineslice_fill_masks.has(p_rad):
		return _nineslice_fill_masks[p_rad] as ImageTexture
	var insets: PackedInt32Array = _INSETS_1 if p_rad == 1 else (_INSETS_2 if p_rad == 2 else (_INSETS_3 if p_rad == 3 else _INSETS_4))
	var k := insets.size()
	var dim := k * 2 + 2
	var img := Image.create(dim, dim, false, Image.FORMAT_RGBA8)
	img.fill(Color(1.0, 1.0, 1.0, 0.0))
	for py in range(dim):
		var dy := mini(py, dim - 1 - py)
		var ins := insets[dy] if dy < k else 0
		for px in range(ins, dim - ins):
			img.set_pixel(px, py, Color.WHITE)
	var tex := ImageTexture.create_from_image(img)
	_nineslice_fill_masks[p_rad] = tex
	return tex


static func _get_nineslice_ring_mask(p_rad: int, bw: int) -> ImageTexture:
	var key := p_rad * 10 + bw
	if _nineslice_ring_masks.has(key):
		return _nineslice_ring_masks[key] as ImageTexture
	var insets: PackedInt32Array = _INSETS_1 if p_rad == 1 else (_INSETS_2 if p_rad == 2 else (_INSETS_3 if p_rad == 3 else _INSETS_4))
	var k := insets.size()
	var m := k + bw
	var dim := m * 2 + 2
	var img := Image.create(dim, dim, false, Image.FORMAT_RGBA8)
	img.fill(Color(1.0, 1.0, 1.0, 0.0))
	for row in range(m):
		var out_ins := insets[row] if row < k else 0
		var y_top := row
		var y_bot := dim - 1 - row
		if row < bw:
			for px in range(out_ins, dim - out_ins):
				img.set_pixel(px, y_top, Color.WHITE)
				img.set_pixel(px, y_bot, Color.WHITE)
		else:
			var prev_ins := insets[row - 1] if (row - 1) < k else 0
			var in_ins := maxi(out_ins + bw, prev_ins + bw - 1)
			var seg_w := mini(in_ins - out_ins, (dim - out_ins * 2) / 2)
			for s_i in range(seg_w):
				var lx := out_ins + s_i
				var rx := dim - 1 - out_ins - s_i
				img.set_pixel(lx, y_top, Color.WHITE)
				img.set_pixel(rx, y_top, Color.WHITE)
				img.set_pixel(lx, y_bot, Color.WHITE)
				img.set_pixel(rx, y_bot, Color.WHITE)
	for py in range(m, dim - m):
		for bi in range(bw):
			img.set_pixel(bi, py, Color.WHITE)
			img.set_pixel(dim - 1 - bi, py, Color.WHITE)
	var tex := ImageTexture.create_from_image(img)
	_nineslice_ring_masks[key] = tex
	return tex


static func _pixel_radius_from_legacy(radius: int, w: int, h: int) -> int:
	## Maps legacy high-res StyleBoxFlat corner radii (0..26px) onto cozy 1..4 uipx pixel-stepped curves.
	if radius <= 0:
		return 0
	var p_rad := 1
	if radius >= 14:
		p_rad = 4
	elif radius >= 9:
		p_rad = 3
	elif radius >= 5:
		p_rad = 2
	else:
		p_rad = 1
	return mini(p_rad, int(floorf(float(mini(w, h)) * 0.36)))


static func _draw_stepped_silhouette(ci: CanvasItem, x: int, y: int, w: int, h: int, insets: PackedInt32Array, col: Color) -> void:
	if col.a <= 0.001 or w <= 0 or h <= 0:
		return
	var k := insets.size()
	if k == 0 or h <= k * 2:
		ci.draw_rect(Rect2(float(x), float(y), float(w), float(h)), col, true)
		return
	var dim := k * 2 + 2
	if w >= dim and h >= dim:
		var tex := _get_nineslice_fill_mask(k)
		var mg := Vector2(float(k), float(k))
		RenderingServer.canvas_item_add_nine_patch(
			ci.get_canvas_item(),
			Rect2(float(x), float(y), float(w), float(h)),
			Rect2(0.0, 0.0, float(dim), float(dim)),
			tex.get_rid(),
			mg,
			mg,
			RenderingServer.NINE_PATCH_STRETCH,
			RenderingServer.NINE_PATCH_STRETCH,
			true,
			col
		)
		return
	for i in range(k):
		var ins := insets[i]
		var rw := w - ins * 2
		if rw > 0:
			ci.draw_rect(Rect2(float(x + ins), float(y + i), float(rw), 1.0), col, true)
			ci.draw_rect(Rect2(float(x + ins), float(y + h - 1 - i), float(rw), 1.0), col, true)
	var mid_h := h - k * 2
	if mid_h > 0:
		ci.draw_rect(Rect2(float(x), float(y + k), float(w), float(mid_h)), col, true)


static func _draw_stepped_ring(ci: CanvasItem, x: int, y: int, w: int, h: int, insets: PackedInt32Array, bw: int, col: Color) -> void:
	## Draws a 100% crisp 8-connected pixel-stepped outline without double-corner jaggies or interior overdraw.
	if col.a <= 0.001 or bw <= 0 or w <= 0 or h <= 0:
		return
	var b := mini(bw, mini(w / 2, h / 2))
	var k := insets.size()
	if k == 0 or h <= (k + b) * 2:
		ci.draw_rect(Rect2(float(x), float(y), float(w), float(b)), col, true)
		ci.draw_rect(Rect2(float(x), float(y + h - b), float(w), float(b)), col, true)
		var mh0 := h - b * 2
		if mh0 > 0:
			ci.draw_rect(Rect2(float(x), float(y + b), float(b), float(mh0)), col, true)
			ci.draw_rect(Rect2(float(x + w - b), float(y + b), float(b), float(mh0)), col, true)
		return
	var m := k + b
	var dim := m * 2 + 2
	if b <= 2 and w >= dim and h >= dim:
		var tex := _get_nineslice_ring_mask(k, b)
		var mg := Vector2(float(m), float(m))
		RenderingServer.canvas_item_add_nine_patch(
			ci.get_canvas_item(),
			Rect2(float(x), float(y), float(w), float(h)),
			Rect2(0.0, 0.0, float(dim), float(dim)),
			tex.get_rid(),
			mg,
			mg,
			RenderingServer.NINE_PATCH_STRETCH,
			RenderingServer.NINE_PATCH_STRETCH,
			false,
			col
		)
		return
	for row in range(k + b):
		var out_ins := insets[row] if row < k else 0
		var y_top := y + row
		var y_bot := y + h - 1 - row
		if row < b:
			var rw := w - out_ins * 2
			if rw > 0:
				ci.draw_rect(Rect2(float(x + out_ins), float(y_top), float(rw), 1.0), col, true)
				if y_bot != y_top:
					ci.draw_rect(Rect2(float(x + out_ins), float(y_bot), float(rw), 1.0), col, true)
		else:
			var prev_ins := insets[row - 1] if (row - 1) < k else 0
			var in_ins := maxi(out_ins + b, prev_ins + b - 1)
			var seg_w := mini(in_ins - out_ins, (w - out_ins * 2) / 2)
			if seg_w > 0:
				ci.draw_rect(Rect2(float(x + out_ins), float(y_top), float(seg_w), 1.0), col, true)
				ci.draw_rect(Rect2(float(x + w - out_ins - seg_w), float(y_top), float(seg_w), 1.0), col, true)
				if y_bot != y_top:
					ci.draw_rect(Rect2(float(x + out_ins), float(y_bot), float(seg_w), 1.0), col, true)
					ci.draw_rect(Rect2(float(x + w - out_ins - seg_w), float(y_bot), float(seg_w), 1.0), col, true)
	var mid_y := y + k + b
	var mid_h := h - (k + b) * 2
	if mid_h > 0:
		ci.draw_rect(Rect2(float(x), float(mid_y), float(b), float(mid_h)), col, true)
		ci.draw_rect(Rect2(float(x + w - b), float(mid_y), float(b), float(mid_h)), col, true)


static func _draw_round_box(
	ci: CanvasItem,
	r: Rect2,
	bg_col: Color,
	border_col: Color = Color(0, 0, 0, 0),
	border_w: int = 0,
	radius: int = 10,
	shadow_col: Color = Color(0, 0, 0, 0),
	shadow_off: Vector2 = Vector2.ZERO,
	shadow_sz: int = 0
) -> void:
	## Crisp integer pixel-stepped rounded box (ZERO StyleBoxFlat anti-aliasing, ZERO blurry shadows).
	if ci == null or r.size.x < 2.0 or r.size.y < 2.0:
		return
	var x := int(roundf(r.position.x))
	var y := int(roundf(r.position.y))
	var w := int(roundf(r.size.x))
	var h := int(roundf(r.size.y))
	var p_rad := _pixel_radius_from_legacy(radius, w, h)
	var insets := _pixel_corner_insets(p_rad, w, h)
	var bw := clampi(border_w, 0, 2)
	if border_col.a <= 0.001:
		bw = 0

	if shadow_col.a > 0.01 and (shadow_sz > 0 or shadow_off != Vector2.ZERO):
		var sx := clampi(int(roundf(shadow_off.x)), -3, 3)
		var sy := clampi(int(roundf(shadow_off.y)), -3, 3)
		if sx == 0 and sy == 0:
			sy = 2
		else:
			sy = clampi(int(roundf(float(sy) * 0.5)) if absi(sy) >= 4 else sy, -3, 3)
		_draw_stepped_silhouette(ci, x + sx, y + sy, w, h, insets, shadow_col)

	if bg_col.a > 0.001:
		if bw > 0:
			# Fill interior safely inside stepped outline, then stamp crisp 8-connected stepped border on top
			_draw_stepped_silhouette(ci, x, y, w, h, insets, bg_col)
			_draw_stepped_ring(ci, x, y, w, h, insets, bw, border_col)
		else:
			_draw_stepped_silhouette(ci, x, y, w, h, insets, bg_col)
	elif bw > 0:
		_draw_stepped_ring(ci, x, y, w, h, insets, bw, border_col)


static func style_compact_input(edit: LineEdit) -> void:
	edit.add_theme_font_override("font", get_body_font())
	edit.add_theme_font_size_override("font_size", 12)
	edit.add_theme_color_override("font_color", COL_INK_DEEP)
	edit.add_theme_color_override("font_placeholder_color", COL_SCREEN_DIM)
	edit.add_theme_color_override("caret_color", COL_HOT)
	edit.add_theme_stylebox_override("normal", make_pixel_input_style(false, COL_SCREEN, 6, 2))
	edit.add_theme_stylebox_override("focus", make_pixel_input_style(true, COL_SCREEN, 6, 2))


static func make_pixel_input_style(focused: bool = false, bg_col: Color = COL_SCREEN, pad_h: int = 8, pad_v: int = 4) -> StyleBoxTexture:
	## Crisp 9-slice NEAREST pixel-stepped rounded frame for LineEdit / TextEdit (zero smooth StyleBoxFlat AA!).
	var bd_col := COL_HOT if focused else Color("#8E8371")
	var sh_col := COL_SCREEN_SHADE
	var key := "%s|%s|%d|%d" % [bg_col.to_html(true), bd_col.to_html(true), pad_h, pad_v]
	if _input_style_cache.has(key):
		return _input_style_cache[key] as StyleBoxTexture
	var dim := 12
	var img := Image.create(dim, dim, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.2, 0.2, 0.2, 0.0))
	var insets := PackedInt32Array([2, 1])
	for py in range(dim):
		var dy := mini(py, dim - 1 - py)
		var ins := insets[dy] if dy < insets.size() else 0
		for px in range(ins, dim - ins):
			var is_bd := (dy == 0) or (px == ins) or (px == dim - 1 - ins)
			if not is_bd and dy == 1:
				var prev_ins := insets[0]
				if px < prev_ins or px >= dim - prev_ins:
					is_bd = true
			if is_bd:
				img.set_pixel(px, py, bd_col)
			elif py == 1 or (py == 2 and (px == 1 or px == dim - 2)):
				img.set_pixel(px, py, bg_col.lerp(sh_col, sh_col.a))
			else:
				img.set_pixel(px, py, bg_col)
	var tex := ImageTexture.create_from_image(img)
	var sb := StyleBoxTexture.new()
	sb.texture = tex
	sb.texture_margin_left = 4.0
	sb.texture_margin_right = 4.0
	sb.texture_margin_top = 4.0
	sb.texture_margin_bottom = 4.0
	sb.content_margin_left = float(pad_h)
	sb.content_margin_right = float(pad_h)
	sb.content_margin_top = float(pad_v)
	sb.content_margin_bottom = float(pad_v)
	sb.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_STRETCH
	sb.axis_stretch_vertical = StyleBoxTexture.AXIS_STRETCH_MODE_STRETCH
	if _input_style_cache.size() >= _MAX_INPUT_STYLE_CACHE:
		_input_style_cache.clear()
	_input_style_cache[key] = sb
	return sb


static func snap_font_size(font_size: int) -> int:
	## fusion-pixel-12px-zh_hans.ttf is a strict 12px pixel font: enforce exact integer multiples
	## (12 / 24 / 36) so every CJK stroke stays uniform and crisp without 1.25x/1.33x distortion.
	if font_size >= 30:
		return 36
	if font_size >= 20:
		return 24
	return 12


static func get_body_font() -> Font:
	## Single shared CJK FontVariation reused across body/bold/ValleyPocketUiTheme (1x FreeType atlas VRAM).
	return ValleyPocketUiTheme.get_pixel_font()


static func get_bold_font() -> Font:
	## Reuses the exact same shared pixel FontVariation (embolden=0.0, spacing_glyph=1) at 24/36px integer scale.
	return ValleyPocketUiTheme.get_pixel_font()


static func draw_text(ci: CanvasItem, _font: Font, pos: Vector2, text: String, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT, width: float = -1.0, font_size: int = 12, color: Color = COL_INK_DEEP, bevel: bool = false) -> void:
	## Crisp single-pass integer pixel typography renderer (strict 12/24/36px multiples, zero horizontal ghosting).
	if ci == null or text.is_empty():
		return
	var sz := snap_font_size(font_size)
	var f := get_bold_font() if sz >= 24 else get_body_font()
	if f == null:
		return
	var p := Vector2(roundf(pos.x), roundf(pos.y))
	if truncation_audit_enabled and width > 0.0:
		var tw_clip := measure_text_px(text, sz)
		if tw_clip > width + 0.5:
			truncation_audit_hits.append({
				"tag": truncation_audit_tag + ":clip",
				"orig": text,
				"fitted": "<clipped>",
				"text_w": tw_clip,
				"max_px": width,
				"font_size": sz,
			})
	if bevel:
		ci.draw_string(f, p + Vector2(0.0, 1.0), text, align, width, sz, Color(0.96, 0.94, 0.89, 0.65))
	ci.draw_string(f, p, text, align, width, sz, color)


static func get_speck_texture() -> ImageTexture:
	if _speck_tex != null:
		return _speck_tex
	var img := Image.create(10, 10, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.2, 0.2, 0.2, 0.0))
	img.set_pixel(1, 1, COL_SPECK)
	img.set_pixel(6, 6, COL_SPECK)
	img.set_pixel(6, 1, Color(0.96, 0.94, 0.89, 0.14))
	img.set_pixel(1, 6, Color(0.96, 0.94, 0.89, 0.14))
	_speck_tex = ImageTexture.create_from_image(img)
	return _speck_tex


static func get_lcd_grid_texture() -> ImageTexture:
	if _lcd_grid_tex != null:
		return _lcd_grid_tex
	var img := Image.create(6, 6, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.2, 0.2, 0.2, 0.0))
	for i in range(6):
		img.set_pixel(i, 0, COL_SCREEN_GRID)
		img.set_pixel(0, i, COL_SCREEN_GRID)
	_lcd_grid_tex = ImageTexture.create_from_image(img)
	return _lcd_grid_tex


static func get_duotone_icon(icon_name: String, size_px: int = 12, muted: bool = false, custom_primary: Color = Color(0, 0, 0, 0), custom_accent: Color = Color(0, 0, 0, 0)) -> ImageTexture:
	## Renders a crisp pixel UI icon:
	## - At size_px >= 20 (w/ default palette), renders MaiValley's native 20x20 multi-color pixel art
	##   centered inside 24x24 (exact 1:1 UI pixel grain, zero chunky 2x upscaling!).
	## - At 12x12 (or custom-tinted/fallback icons), renders optically ink-box-centered duotone pixel art.
	var resolved_name := String(ICON_ALIASES.get(icon_name, icon_name))
	if size_px >= 20 and custom_primary.a < 0.01 and IconAtlas.has_icon_20(resolved_name):
		var native_tex := IconAtlas.render_native_24(resolved_name, muted)
		if native_tex != null:
			return native_tex

	var p_col := custom_primary
	var a_col := custom_accent
	if p_col.a < 0.01:
		if ICON_DUOTONE.has(resolved_name):
			var pal: Array = ICON_DUOTONE[resolved_name] as Array
			p_col = pal[0] as Color
			a_col = pal[1] as Color
		elif ICON_DUOTONE.has(icon_name):
			var pal0: Array = ICON_DUOTONE[icon_name] as Array
			p_col = pal0[0] as Color
			a_col = pal0[1] as Color
		else:
			p_col = COL_INK_DEEP
			a_col = COL_HOT
	if a_col.a < 0.01:
		a_col = p_col.lightened(0.28)
	if muted:
		p_col = Color("#8E877B")
		a_col = Color("#ACA598")

	var scale_i := 2 if size_px >= 20 else 1
	var key := "%s_%d_%s_%s" % [resolved_name, scale_i, p_col.to_html(false), a_col.to_html(false)]
	if _duotone_cache.has(key):
		return _duotone_cache[key] as ImageTexture

	var rows: Variant = IconAtlas.ICONS_12.get(resolved_name, null)
	if not (rows is Array):
		rows = EXTRA_PIXEL_ICONS_12.get(resolved_name, null)
	if not (rows is Array):
		rows = ValleyPocketUiTheme.PIXEL_ICONS_12.get(resolved_name, null)
	if not (rows is Array):
		return ValleyPocketUiTheme.get_icon(resolved_name, p_col, size_px)
	var grid := rows as Array
	var dim := 12 * scale_i
	var img := Image.create(dim, dim, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.2, 0.2, 0.2, 0.0))
	var safe_p := Color(maxf(p_col.r, 0.16), maxf(p_col.g, 0.12), maxf(p_col.b, 0.12), 1.0)
	var safe_a := Color(maxf(a_col.r, 0.18), maxf(a_col.g, 0.14), maxf(a_col.b, 0.14), 1.0)
	var min_x := 999
	var min_y := 999
	var max_x := -1
	var max_y := -1
	for gy in range(mini(12, grid.size())):
		var r_s := String(grid[gy])
		for gx in range(mini(12, r_s.length())):
			if r_s.substr(gx, 1) != ".":
				min_x = mini(min_x, gx)
				min_y = mini(min_y, gy)
				max_x = maxi(max_x, gx)
				max_y = maxi(max_y, gy)

	var ox := 0
	var oy := 0
	if max_x >= min_x:
		var bw := (max_x - min_x + 1) * scale_i
		var bh := (max_y - min_y + 1) * scale_i
		ox = int(floorf(float(dim - bw) * 0.5)) - min_x * scale_i
		oy = int(floorf(float(dim - bh) * 0.5)) - min_y * scale_i

	for y in range(mini(12, grid.size())):
		var row_str := String(grid[y])
		for x in range(mini(12, row_str.length())):
			var ch := row_str.substr(x, 1)
			if ch == ".":
				continue
			var col := safe_a if ch == "+" else safe_p
			for dy in range(scale_i):
				for dx in range(scale_i):
					var tx := x * scale_i + dx + ox
					var ty := y * scale_i + dy + oy
					if tx >= 0 and tx < dim and ty >= 0 and ty < dim:
						img.set_pixel(tx, ty, col)
	var tex := ImageTexture.create_from_image(img)
	if _duotone_cache.size() >= _MAX_DUOTONE_CACHE:
		_duotone_cache.clear()
	_duotone_cache[key] = tex
	return tex


static func draw_icon(
	ci: CanvasItem,
	pos: Vector2,
	icon_name: String,
	size_px: int = 12,
	muted: bool = false,
	custom_primary: Color = Color(0, 0, 0, 0),
	custom_accent: Color = Color(0, 0, 0, 0)
) -> void:
	if ci == null or icon_name.is_empty():
		return
	var tex := get_duotone_icon(icon_name, size_px, muted, custom_primary, custom_accent)
	if tex != null:
		ci.draw_texture(tex, Vector2(roundf(pos.x), roundf(pos.y)))


static func _draw_chamfer_rect(ci: CanvasItem, x: float, y: float, w: float, h: float, c: float, col: Color) -> void:
	## Draws a pixel-perfect stepped rounded rectangle (c = 2.0 for subtle chamfer, 4.0 for cozy rounded chassis).
	if w <= c * 2.0 or h <= c * 2.0:
		ci.draw_rect(Rect2(x, y, w, h), col, true)
		return
	if c >= 4.0:
		ci.draw_rect(Rect2(x + 4.0, y, w - 8.0, h), col, true)
		ci.draw_rect(Rect2(x + 2.0, y + 2.0, w - 4.0, h - 4.0), col, true)
		ci.draw_rect(Rect2(x, y + 4.0, w, h - 8.0), col, true)
	else:
		ci.draw_rect(Rect2(x + 2.0, y, w - 4.0, h), col, true)
		ci.draw_rect(Rect2(x, y + 2.0, w, h - 4.0), col, true)


static func draw_chassis(ci: CanvasItem, r: Rect2, floating: bool = true, bg_col: Color = COL_PANEL) -> void:
	## Material 1: Tactile Nintendo-craft molded beige hardware shell w/ 3-step pillow corners,
	## warm 2-tone floating shadow, molded plastic speck warmth, top-left specular bevel & lower lip.
	var x := roundf(r.position.x)
	var y := roundf(r.position.y)
	var w := roundf(r.size.x)
	var h := roundf(r.size.y)
	if w < 10.0 or h < 10.0:
		return
	var shell_col := COL_CHASSIS_CREAM if bg_col == COL_PANEL else bg_col
	var rim_col := Color("#5E5448")
	var rad := 14 if minf(w, h) >= 64.0 else 9
	var lip_h := 2.0
	if floating:
		# Soft 2-step warm pixel contact shadow (grounded toy feel, zero muddy black)
		_draw_round_box(ci, Rect2(x + 2.0, y + lip_h + 3.0, w, h), Color(0.24, 0.19, 0.14, 0.14), Color(0, 0, 0, 0), 0, rad)
		_draw_round_box(ci, Rect2(x + 1.0, y + lip_h + 2.0, w, h), Color(0.24, 0.19, 0.14, 0.24), Color(0, 0, 0, 0), 0, rad)
	# Molded lower plastic lip skirt
	_draw_round_box(ci, Rect2(x, y + lip_h, w, h), Color("#C6BAA2"), rim_col, 1, rad)
	# Main molded shell face with crisp 1px pixel-stepped warm umber outline
	_draw_round_box(ci, Rect2(x, y, w, h), shell_col, rim_col, 1, rad)
	# Subtle molded resin micro-grain across large shells (quiet tactile warmth)
	if w >= 140.0 and h >= 90.0:
		var sp := get_speck_texture()
		if sp != null:
			ci.draw_texture_rect(sp, Rect2(x + 6.0, y + 6.0, w - 12.0, h - 12.0), true, Color(1.0, 1.0, 1.0, 0.45))
	# Crisp 1px top & bottom pixel bevels inside stepped contour
	var p_rad := _pixel_radius_from_legacy(rad, int(w), int(h))
	var top_ins := 4.0 if p_rad >= 4 else (3.0 if p_rad == 3 else 2.0)
	if w > top_ins * 2.0 + 2.0:
		ci.draw_rect(Rect2(x + top_ins, y + 1.0, w - top_ins * 2.0, 1.0), Color("#FFFDF7", 0.92), true)
		ci.draw_rect(Rect2(x + top_ins, y + h - 2.0, w - top_ins * 2.0, 1.0), Color("#DDD3BE", 0.85), true)
	if h > top_ins * 2.0 + 4.0:
		ci.draw_rect(Rect2(x + 1.0, y + top_ins, 1.0, h - top_ins * 2.0), Color("#FFFDF7", 0.62), true)
		ci.draw_rect(Rect2(x + w - 2.0, y + top_ins, 1.0, h - top_ins * 2.0), Color("#DDD3BE", 0.48), true)


static func draw_lcd_screen(ci: CanvasItem, r: Rect2, dark_scope: bool = false, show_grid: bool = true) -> void:
	## Material 2: Recessed pixel-stepped dot-matrix LCD / dark oscilloscope w/ crisp inner top-left depth shadow
	## and Nintendo-signature 1px warm bottom-right catch-light rim.
	var x := roundf(r.position.x)
	var y := roundf(r.position.y)
	var w := roundf(r.size.x)
	var h := roundf(r.size.y)
	if w < 8.0 or h < 8.0:
		return
	var rad := 9 if minf(w, h) >= 36.0 else 5
	var fill := COL_SCOPE if dark_scope else Color("#FCF9F1")
	var bd := Color("#5D574F") if dark_scope else Color("#AEA38F")
	_draw_round_box(ci, Rect2(x, y, w, h), fill, bd, 1, rad)
	# Crisp 1px recessed inner top-left depth shadow + bottom-right rim catch-light
	var p_rad := _pixel_radius_from_legacy(rad, int(w), int(h))
	var ins := 3.0 if p_rad >= 3 else 2.0
	var shade_c := Color(0.18, 0.16, 0.14, 0.34) if dark_scope else Color(0.32, 0.27, 0.20, 0.15)
	if w > ins * 2.0 + 2.0:
		ci.draw_rect(Rect2(x + ins, y + 1.0, w - ins * 2.0, 1.0), shade_c, true)
		if not dark_scope:
			ci.draw_rect(Rect2(x + ins, y + h - 2.0, w - ins * 2.0, 1.0), Color(1.0, 0.99, 0.96, 0.72), true)
	if h > ins * 2.0 + 2.0:
		ci.draw_rect(Rect2(x + 1.0, y + ins, 1.0, h - ins * 2.0), shade_c, true)
	if dark_scope and show_grid:
		var gx := x + 12.0
		while gx < x + w - 4.0:
			ci.draw_rect(Rect2(gx, y + 4.0, 1.0, h - 8.0), Color(COL_SCOPE_GRID.r, COL_SCOPE_GRID.g, COL_SCOPE_GRID.b, 0.42), true)
			gx += 12.0
		var gy := y + 12.0
		while gy < y + h - 4.0:
			ci.draw_rect(Rect2(x + 4.0, gy, w - 8.0, 1.0), Color(COL_SCOPE_GRID.r, COL_SCOPE_GRID.g, COL_SCOPE_GRID.b, 0.42), true)
			gy += 12.0
	elif not dark_scope and show_grid and w >= 80.0 and h >= 48.0:
		var lg := get_lcd_grid_texture()
		if lg != null:
			ci.draw_texture_rect(lg, Rect2(x + 4.0, y + 4.0, w - 8.0, h - 8.0), true, Color(1.0, 1.0, 1.0, 0.38))


static func draw_keycap(ci: CanvasItem, r: Rect2, tone: String = "normal", pressed: bool = false, hovered: bool = false) -> Rect2:
	## Material 3: Tactile pixel-stepped 3D mechanical keycap with crisp 2px lower skirt,
	## lively warm hover catch-light, glossy top specular bar & genuine depressed press sink.
	var x := roundf(r.position.x)
	var y := roundf(r.position.y)
	var w := roundf(r.size.x)
	var h := roundf(r.size.y)
	if w < 8.0 or h < 8.0:
		return r
	var face := Color("#FFFDF7") if hovered else Color("#F9F4E8")
	var side := Color("#D3C3A3") if hovered else Color("#C6BAA2")
	var rim := Color("#8D6D44") if hovered else Color("#685D4E")
	var hi := Color("#FFF8DC", 0.96) if hovered else Color(1.0, 0.99, 0.96, 0.92)
	match tone:
		"mint", "on":
			face = Color("#99E3AF") if hovered else COL_ON
			side = COL_ON_SIDE
			rim = Color("#376E48")
			hi = Color("#DDFCE4", 0.88)
		"coral", "hot":
			face = Color("#FA9B70") if hovered else COL_HOT
			side = COL_HOT_SIDE
			rim = Color("#8D3E20")
			hi = Color(COL_HOT_HI.r, COL_HOT_HI.g, COL_HOT_HI.b, 0.84)
		"danger":
			face = Color("#D65943") if hovered else COL_DANGER
			side = COL_DANGER_SIDE
			rim = Color("#7E2B1E")
			hi = Color(0.95, 0.66, 0.58, 0.68)
		"gold":
			face = Color("#FFF8E0") if hovered else Color("#FCF2D2")
			side = Color("#CEA74B")
			rim = Color("#8B6A26")
			hi = Color("#FFFDF0", 0.92)
		"locked":
			face = Color("#E7E1D3")
			side = Color("#C9C1B0")
			rim = Color("#A19886")
			hi = Color(0.96, 0.94, 0.90, 0.55)

	var depth := 1.0 if pressed else 2.0
	var y_off := 1.0 if pressed else 0.0
	var bh := maxf(8.0, h - y_off - depth)
	var rad := 6
	# Pixel-stepped 3D extruded lower skirt (2 uipx concentric keycap corner inside 3 uipx LCD / 4 uipx chassis)
	_draw_round_box(ci, Rect2(x, y + y_off + depth, w, bh), side, rim, 1, rad)
	# Main tactile pixel-stepped button face
	_draw_round_box(ci, Rect2(x, y + y_off, w, bh), face, rim, 1, rad)
	var p_rad := _pixel_radius_from_legacy(rad, int(w), int(bh))
	var ins := 3.0 if p_rad >= 3 else 2.0
	if w > ins * 2.0 + 2.0:
		if pressed:
			ci.draw_rect(Rect2(x + ins, y + y_off + 1.0, w - ins * 2.0, 1.0), Color(0.22, 0.18, 0.14, 0.16), true)
		else:
			ci.draw_rect(Rect2(x + ins, y + y_off + 1.0, w - ins * 2.0, 1.0), hi, true)
	return Rect2(x + 1.0, y + y_off + 2.0, w - 2.0, maxf(6.0, bh - 3.0))


static func draw_tinted_keycap(ci: CanvasItem, r: Rect2, base_face: Color, pressed: bool = false, hovered: bool = false) -> Rect2:
	## Pixel-stepped 3D keycap tinted natively in pastel/custom surface color.
	var x := roundf(r.position.x)
	var y := roundf(r.position.y)
	var w := roundf(r.size.x)
	var h := roundf(r.size.y)
	if w < 8.0 or h < 8.0:
		return r
	var face := base_face.lightened(0.22) if hovered else base_face
	var side := base_face.darkened(0.18).lerp(Color("#C9BEA8"), 0.30)
	var rim := base_face.darkened(0.45).lerp(Color("#6E6252"), 0.52)
	var hi := Color(1.0, 0.99, 0.97, 0.82)
	var depth := 1.0 if pressed else 2.0
	var y_off := 1.0 if pressed else 0.0
	var bh := maxf(8.0, h - y_off - depth)
	var rad := 6
	_draw_round_box(ci, Rect2(x, y + y_off + depth, w, bh), side, rim, 1, rad)
	_draw_round_box(ci, Rect2(x, y + y_off, w, bh), face, rim, 1, rad)
	var p_rad := _pixel_radius_from_legacy(rad, int(w), int(bh))
	var ins := 3.0 if p_rad >= 3 else 2.0
	if not pressed and w > ins * 2.0 + 2.0:
		ci.draw_rect(Rect2(x + ins, y + y_off + 1.0, w - ins * 2.0, 1.0), hi, true)
	return Rect2(x + 1.0, y + y_off + 2.0, w - 2.0, maxf(6.0, bh - 3.0))


static func draw_engraved_groove(ci: CanvasItem, x0: float, y: float, width: float) -> void:
	var rx := roundf(x0)
	var ry := roundf(y)
	var rw := roundf(width)
	ci.draw_rect(Rect2(rx, ry, rw, 1.0), COL_LO, true)
	ci.draw_rect(Rect2(rx, ry + 1.0, rw, 1.0), COL_HI, true)


static func draw_vent_louvers(ci: CanvasItem, right_x: float, y: float, count: int = 6, h: float = 12.0) -> void:
	var start_x := roundf(right_x - float(count) * 3.0)
	var ry := roundf(y)
	var rh := roundf(h)
	for i in range(count):
		var vx := start_x + float(i) * 3.0
		ci.draw_rect(Rect2(vx, ry, 1.0, rh), COL_VENT, true)
		ci.draw_rect(Rect2(vx + 1.0, ry, 1.0, rh), COL_HI, true)


static func draw_speaker_dots(ci: CanvasItem, pos: Vector2, cols: int = 3, rows: int = 2) -> void:
	## Dual-screen clamshell molded speaker dot-matrix grille on upper lid.
	var x0 := roundf(pos.x)
	var y0 := roundf(pos.y)
	for r in range(rows):
		for c in range(cols):
			var px := x0 + float(c) * 4.0
			var py := y0 + float(r) * 4.0
			ci.draw_rect(Rect2(px, py, 2.0, 2.0), COL_LINE, true)
			ci.draw_rect(Rect2(px, py + 2.0, 2.0, 1.0), COL_HI, true)


static func draw_rainbow_emblem(ci: CanvasItem, pos: Vector2, h: float = 14.0) -> float:
	var x := roundf(pos.x)
	var y := roundf(pos.y)
	var sh := roundf(h)
	var total_w := 12.0
	_draw_round_box(ci, Rect2(x, y, total_w + 2.0, sh + 2.0), COL_LINE, Color(0, 0, 0, 0), 0, 2)
	for i in range(RAINBOW_STRIPES.size()):
		ci.draw_rect(Rect2(x + 1.0 + float(i) * 3.0, y + 1.0, 3.0, sh), RAINBOW_STRIPES[i], true)
	return total_w + 2.0


static func draw_led(ci: CanvasItem, pos: Vector2, active: bool = true) -> void:
	draw_colored_led(ci, pos, active, COL_LED, Color("#D8FFE4"))


static func draw_colored_led(ci: CanvasItem, pos: Vector2, active: bool, lit_col: Color, hi_col: Color) -> void:
	var x := roundf(pos.x)
	var y := roundf(pos.y)
	_draw_round_box(ci, Rect2(x, y, 6.0, 6.0), lit_col if active else Color("#8A8578"), COL_LINE, 1, 2)
	if active:
		ci.draw_rect(Rect2(x + 1.0, y + 1.0, 1.0, 1.0), hi_col, true)


static func draw_segmented_meter(ci: CanvasItem, r: Rect2, frac: float, segments: int = 10, fill_c: Color = COL_METER) -> void:
	var x := roundf(r.position.x)
	var y := roundf(r.position.y)
	var w := roundf(r.size.x)
	var h := roundf(r.size.y)
	_draw_round_box(ci, Rect2(x, y, w, h), COL_SCREEN, COL_LINE, 1, 2)
	var inner_w := w - 4.0
	var gap := 1.0
	var seg_w := maxf(2.0, floorf((inner_w - float(segments - 1) * gap) / float(segments)))
	var lit := int(roundf(clampf(frac, 0.0, 1.0) * float(segments)))
	for i in range(segments):
		var sx := x + 2.0 + float(i) * (seg_w + gap)
		if sx + seg_w > x + w - 1.0:
			break
		ci.draw_rect(Rect2(sx, y + 2.0, seg_w, maxf(2.0, h - 4.0)), fill_c if i < lit else COL_METER_TRACK, true)


static func draw_module_header(ci: CanvasItem, panel_r: Rect2, title: String, font: Font, is_compact: bool, right_limit_x: float, show_rainbow: bool = true, show_vents: bool = true) -> float:
	var pad := SP_12 if is_compact else SP_16
	var header_h := 36.0 if is_compact else SP_48
	var x := roundf(panel_r.position.x + pad)
	var y_mid := roundf(panel_r.position.y + header_h * 0.5)
	if show_rainbow:
		var eh := 10.0 if is_compact else 14.0
		var ew := draw_rainbow_emblem(ci, Vector2(x, roundf(y_mid - (eh + 4.0) * 0.5)), eh)
		x += ew + SP_8
	if font != null and not title.is_empty():
		var avail_w := maxf(40.0, right_limit_x - x - SP_12)
		var fsz := 24 if (not is_compact and measure_text_px(title, 24) <= avail_w) else 12
		var use_f := get_bold_font() if fsz >= 24 else get_body_font()
		var disp_title := fit_text_px(title, avail_w, fsz)
		var ty := text_baseline_y(panel_r.position.y, header_h, fsz)
		draw_text(ci, use_f, Vector2(x, ty), disp_title, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz, COL_INK_DEEP, true)
		x += measure_text_px(disp_title, fsz) + SP_12
	if show_vents and not is_compact and right_limit_x - x >= 44.0:
		draw_vent_louvers(ci, right_limit_x - SP_12, roundf(y_mid - 6.0), 6, 12.0)
	var groove_y := roundf(panel_r.position.y + header_h)
	draw_engraved_groove(ci, panel_r.position.x + pad, groove_y, panel_r.size.x - pad * 2.0)
	return groove_y + SP_8


static func draw_slot_keytile(ci: CanvasItem, r: Rect2, selected: bool = false, equipped: bool = false, hovered: bool = false, occupied: bool = false) -> Rect2:
	var x := roundf(r.position.x)
	var y := roundf(r.position.y)
	var w := roundf(r.size.x)
	var h := roundf(r.size.y)
	if not occupied and not selected and not hovered:
		var empty_rad := clampi(int(roundf(minf(w, h) * 0.30)), 6, 10)
		_draw_round_box(ci, Rect2(x, y, w, h), Color("#EFE9DC"), Color("#D4CBB6"), 1, empty_rad)
		var p_rad := _pixel_radius_from_legacy(empty_rad, int(w), int(h))
		var ins := 3.0 if p_rad >= 3 else 2.0
		if w > ins * 2.0 + 2.0:
			ci.draw_rect(Rect2(x + ins, y + 1.0, w - ins * 2.0, 1.0), Color("#E2DAC8"), true)
		if w >= 24.0 and h >= 24.0:
			ci.draw_rect(Rect2(roundf(x + w * 0.5 - 1.0), roundf(y + h * 0.5 - 1.0), 2.0, 2.0), Color("#DDD4C0"), true)
		return Rect2(x + 2.0, y + 2.0, w - 4.0, h - 4.0)
	var tone := "normal"
	if selected:
		tone = "coral"
	elif equipped:
		tone = "mint"
	var face := draw_keycap(ci, r, tone, false, hovered)
	if selected or equipped:
		var well := Rect2(face.position.x + 2.0, face.position.y + 2.0, face.size.x - 4.0, face.size.y - 4.0)
		var well_rad := maxi(4, clampi(int(roundf(minf(w, h) * 0.42)), 6, 12) - 3)
		_draw_round_box(ci, well, Color("#FFFBF0") if selected else Color("#EAF8ED"), Color(0, 0, 0, 0), 0, well_rad)
		if selected:
			draw_focus_brackets(ci, r, 0.0, COL_HOT)
		return well
	return face


static func text_baseline_y(rect_y: float, rect_h: float, font_size: int = 12) -> float:
	## Exact optical pixel-ink vertical centering for fusion-pixel-12px-zh_hans.ttf (11px CJK ink at 12px sits at baseline-10..baseline).
	var sz := snap_font_size(font_size)
	return roundf(rect_y + rect_h * 0.5 + float(sz) * 0.34)


static func _char_width_px(f: Font, ch: String, sz: int) -> float:
	var cp := ch.unicode_at(0)
	var k := (sz << 24) | cp
	if _glyph_w_cache.has(k):
		return float(_glyph_w_cache[k])
	var w := f.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x
	if _glyph_w_cache.size() >= _MAX_GLYPH_W_CACHE:
		_glyph_w_cache.clear()
	_glyph_w_cache[k] = w
	return w


static func measure_text_px(text: String, font_size: int = 12) -> float:
	if text.is_empty():
		return 0.0
	var sz := snap_font_size(font_size)
	var f := get_bold_font() if sz >= 24 else get_body_font()
	if f == null:
		return float(text.length()) * float(sz)
	var n := text.length()
	var sp := float((f as FontVariation).spacing_glyph) if (f is FontVariation) else 0.0
	var total := 0.0
	for i in range(n):
		var cp := text.unicode_at(i)
		if cp < 32 or (cp >= 0x0300 and cp <= 0x036F) or cp == 0x200D:
			return f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x
		var k := (sz << 24) | cp
		var cw: float
		if _glyph_w_cache.has(k):
			cw = float(_glyph_w_cache[k])
		else:
			cw = f.get_string_size(text.substr(i, 1), HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x
			if _glyph_w_cache.size() >= _MAX_GLYPH_W_CACHE:
				_glyph_w_cache.clear()
			_glyph_w_cache[k] = cw
		total += cw
	if n > 1:
		total += sp * float(n - 1)
	return total


static func fit_text_px(text: String, max_px: float, font_size: int = 12) -> String:
	## Exact pixel-width text fitter replacing blind .substr() cuts. Adds ".." only when truly wider than max_px!
	if text.is_empty() or max_px <= 4.0:
		return ""
	if measure_text_px(text, font_size) <= max_px:
		return text
	var ell := ".."
	var lo := 0
	var hi := text.length()
	while lo < hi:
		var mid := (lo + hi + 1) / 2
		if measure_text_px(text.substr(0, mid) + ell, font_size) <= max_px:
			lo = mid
		else:
			hi = mid - 1
	var out_s := text.substr(0, 1) if lo <= 0 else (text.substr(0, lo) + ell)
	if truncation_audit_enabled:
		truncation_audit_hits.append({
			"tag": truncation_audit_tag,
			"orig": text,
			"fitted": out_s,
			"text_w": measure_text_px(text, font_size),
			"max_px": max_px,
			"font_size": font_size,
		})
	return out_s


static func wrap_text_px(text: String, max_px: float, font_size: int = 12) -> PackedStringArray:
	## O(L) exact pixel-measured CJK/Latin line wrapper w/ cached glyph widths & Kinsoku punctuation handling.
	var lines := PackedStringArray()
	if text.is_empty() or max_px <= 14.0:
		return lines
	var sz := snap_font_size(font_size)
	var f := get_bold_font() if sz >= 24 else get_body_font()
	var sp := float((f as FontVariation).spacing_glyph) if (f is FontVariation) else 0.0
	var kinsoku_tail := "。，！？、；：）》」』.,!?;:)"
	var ascii_word := "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz,."
	for raw_para in text.split("\n"):
		var para := String(raw_para)
		if para.is_empty():
			lines.append("")
			continue
		var n := para.length()
		var widths := PackedFloat32Array()
		widths.resize(n)
		for wi in range(n):
			widths[wi] = _char_width_px(f, para.substr(wi, 1), sz) if f != null else float(sz)
		var pos := 0
		while pos < n:
			var take := 1
			var cur_w := widths[pos]
			while pos + take < n:
				var next_w := cur_w + sp + widths[pos + take]
				if next_w > max_px:
					break
				cur_w = next_w
				take += 1
			# Keep ASCII numbers/words (e.g. "12,400", "ABD") atomic across line breaks without shattering long tokens!
			if pos + take < n and take > 1:
				var c_end := para.substr(pos + take - 1, 1)
				var c_next := para.substr(pos + take, 1)
				if ascii_word.contains(c_end) and ascii_word.contains(c_next):
					var back := take
					while back > 0 and ascii_word.contains(para.substr(pos + back - 1, 1)):
						back -= 1
					if back > 0 and back < take:
						take = back
						cur_w = 0.0
						for bi in range(take):
							cur_w += widths[pos + bi]
						if take > 1:
							cur_w += sp * float(take - 1)
			# Avoid stranding a closing punctuation mark at the start of the next line if it fits or pull one char down
			if pos + take < n and kinsoku_tail.contains(para.substr(pos + take, 1)):
				var with_k := cur_w + sp + widths[pos + take]
				if with_k <= max_px + 2.0:
					take += 1
				elif take > 2:
					take -= 1
			lines.append(para.substr(pos, take).strip_edges(false, true))
			pos += take
			while pos < n and para.substr(pos, 1) == " ":
				pos += 1
	return lines


const KEY_BADGE_TOKENS := ["左键", "右键", "滚轮", "WASD", "Tab", "B", "T", "N", "E", "Home"]


static func _draw_pixel_mouse_glyph(ci: CanvasItem, pos: Vector2, mode: String, px: float) -> void:
	## Draws a crisp 9x11 pixel-art mouse button icon with left/right/wheel lit in warm Coral.
	var x := roundf(pos.x)
	var y := roundf(pos.y)
	# Outer dark pixel silhouette (rounded top & bottom)
	ci.draw_rect(Rect2(x + 2.0 * px, y, 5.0 * px, 1.0 * px), COL_LINE, true)
	ci.draw_rect(Rect2(x + 1.0 * px, y + 1.0 * px, 7.0 * px, 1.0 * px), COL_LINE, true)
	ci.draw_rect(Rect2(x, y + 2.0 * px, 9.0 * px, 7.0 * px), COL_LINE, true)
	ci.draw_rect(Rect2(x + 1.0 * px, y + 9.0 * px, 7.0 * px, 1.0 * px), COL_LINE, true)
	ci.draw_rect(Rect2(x + 2.0 * px, y + 10.0 * px, 5.0 * px, 1.0 * px), COL_LINE, true)
	# Creamy shell body
	var shell := Color("#FAF6EA")
	var lit := COL_HOT
	var lit_hi := Color("#F7B398")
	ci.draw_rect(Rect2(x + 2.0 * px, y + 1.0 * px, 5.0 * px, 9.0 * px), shell, true)
	ci.draw_rect(Rect2(x + 1.0 * px, y + 2.0 * px, 7.0 * px, 7.0 * px), shell, true)
	# Active highlight zone
	if mode == "left":
		ci.draw_rect(Rect2(x + 1.0 * px, y + 2.0 * px, 3.0 * px, 3.0 * px), lit, true)
		ci.draw_rect(Rect2(x + 2.0 * px, y + 1.0 * px, 2.0 * px, 1.0 * px), lit, true)
		ci.draw_rect(Rect2(x + 2.0 * px, y + 2.0 * px, 1.0 * px, 1.0 * px), lit_hi, true)
	elif mode == "right":
		ci.draw_rect(Rect2(x + 5.0 * px, y + 2.0 * px, 3.0 * px, 3.0 * px), lit, true)
		ci.draw_rect(Rect2(x + 5.0 * px, y + 1.0 * px, 2.0 * px, 1.0 * px), lit, true)
		ci.draw_rect(Rect2(x + 6.0 * px, y + 2.0 * px, 1.0 * px, 1.0 * px), lit_hi, true)
	# Button divider cross + scroll wheel
	ci.draw_rect(Rect2(x + 4.0 * px, y + 1.0 * px, 1.0 * px, 4.0 * px), COL_LINE, true)
	ci.draw_rect(Rect2(x + 1.0 * px, y + 5.0 * px, 7.0 * px, 1.0 * px), Color("#9B917E"), true)
	if mode == "wheel":
		ci.draw_rect(Rect2(x + 4.0 * px, y + 2.0 * px, 1.0 * px, 3.0 * px), lit, true)
		ci.draw_rect(Rect2(x + 3.0 * px, y + 3.0 * px, 3.0 * px, 1.0 * px), lit_hi, true)
		ci.draw_rect(Rect2(x + 4.0 * px, y + 2.0 * px, 1.0 * px, 2.0 * px), lit, true)


static func measure_pixel_key_badge(token: String, font_size: int = 12) -> float:
	var sz := snap_font_size(font_size)
	var s := 2.0 if sz >= 24 else 1.0
	if token == "WASD":
		return roundf((13.0 * 4.0 + 1.0 * 3.0 + 4.0) * s)
	if token in ["左键", "右键", "滚轮"]:
		var tw := measure_text_px(token, sz)
		return roundf(tw + 9.0 * s + 12.0 * s + 4.0 * s)
	var kw := maxf(15.0 * s, measure_text_px(token, sz) + 9.0 * s)
	return roundf(kw + 4.0 * s)


static func draw_pixel_key_badge(ci: CanvasItem, token: String, pos_x: float, baseline_y: float, font_size: int = 12) -> float:
	## Draws a tactile raised 3D pixel keycap / pixel mouse button aligned inline with text.
	var sz := snap_font_size(font_size)
	var s := 2.0 if sz >= 24 else 1.0
	var f := get_bold_font() if sz >= 24 else get_body_font()
	var kh := 15.0 * s
	var ky := roundf(baseline_y - float(sz) * 0.86 - 1.5 * s)
	var x0 := roundf(pos_x + 2.0 * s)
	var rad := 3 if sz < 24 else 5

	if token == "WASD":
		var letters := ["W", "A", "S", "D"]
		var cw := 13.0 * s
		var gap := 1.0 * s
		for i in range(4):
			var kr_w := Rect2(roundf(x0 + float(i) * (cw + gap)), ky, cw, kh)
			_draw_round_box(ci, Rect2(kr_w.position.x, kr_w.position.y + 1.5 * s, kr_w.size.x, kr_w.size.y), Color("#CEC5AE"), COL_LINE, 1, rad)
			_draw_round_box(ci, kr_w, Color("#FCF9EE"), COL_LINE, 1, rad)
			ci.draw_rect(Rect2(kr_w.position.x + 2.0 * s, kr_w.position.y + 1.0 * s, kr_w.size.x - 4.0 * s, 1.0 * s), Color("#FFFFFF", 0.9), true)
			if f != null:
				var ly := text_baseline_y(kr_w.position.y, kr_w.size.y, sz)
				draw_text(ci, f, Vector2(kr_w.position.x, ly), letters[i], HORIZONTAL_ALIGNMENT_CENTER, kr_w.size.x, sz, COL_INK_DEEP)
		return measure_pixel_key_badge(token, sz)

	if token in ["左键", "右键", "滚轮"]:
		var tw := measure_text_px(token, sz)
		var bw := roundf(tw + 9.0 * s + 12.0 * s)
		var kr_m := Rect2(x0, ky, bw, kh)
		_draw_round_box(ci, Rect2(kr_m.position.x, kr_m.position.y + 1.5 * s, kr_m.size.x, kr_m.size.y), Color("#CEC5AE"), COL_LINE, 1, rad)
		_draw_round_box(ci, kr_m, Color("#FDF8EC"), COL_LINE, 1, rad)
		ci.draw_rect(Rect2(kr_m.position.x + 2.0 * s, kr_m.position.y + 1.0 * s, kr_m.size.x - 4.0 * s, 1.0 * s), Color("#FFFFFF", 0.9), true)
		var m_mode := "left" if token == "左键" else ("right" if token == "右键" else "wheel")
		_draw_pixel_mouse_glyph(ci, Vector2(kr_m.position.x + 4.0 * s, roundf(kr_m.position.y + (kh - 11.0 * s) * 0.5)), m_mode, s)
		if f != null:
			var ly := text_baseline_y(kr_m.position.y, kr_m.size.y, sz)
			draw_text(ci, f, Vector2(kr_m.position.x + 15.0 * s, ly), token, HORIZONTAL_ALIGNMENT_LEFT, -1.0, sz, COL_INK_DEEP)
		return measure_pixel_key_badge(token, sz)

	# Single mechanical keyboard keycap (Tab, B, N, E, Home)
	var kw := roundf(maxf(15.0 * s, measure_text_px(token, sz) + 9.0 * s))
	var kr_k := Rect2(x0, ky, kw, kh)
	var is_mint := token in ["Tab", "B", "T"]
	var face_c := Color("#EAF5EC") if is_mint else Color("#FCF9EE")
	var base_c := Color("#B9D8C0") if is_mint else Color("#CEC5AE")
	var ink_c := COL_ACCENT_TEXT if is_mint else COL_INK_DEEP
	_draw_round_box(ci, Rect2(kr_k.position.x, kr_k.position.y + 1.5 * s, kr_k.size.x, kr_k.size.y), base_c, COL_LINE, 1, rad)
	_draw_round_box(ci, kr_k, face_c, COL_LINE, 1, rad)
	ci.draw_rect(Rect2(kr_k.position.x + 2.0 * s, kr_k.position.y + 1.0 * s, kr_k.size.x - 4.0 * s, 1.0 * s), Color("#FFFFFF", 0.9), true)
	if f != null:
		var ly := text_baseline_y(kr_k.position.y, kr_k.size.y, sz)
		draw_text(ci, f, Vector2(kr_k.position.x, ly), token, HORIZONTAL_ALIGNMENT_CENTER, kr_k.size.x, sz, ink_c)
	return measure_pixel_key_badge(token, sz)


static func tokenize_rich_text(text: String) -> Array[Dictionary]:
	## Splits text into atomic character/newline/key-badge tokens ([左键], [WASD], [Tab], etc.).
	var out: Array[Dictionary] = []
	var i := 0
	var n := text.length()
	while i < n:
		var ch := text.substr(i, 1)
		if ch == "\n":
			out.append({"kind": "nl", "text": "\n"})
			i += 1
			continue
		if ch == "[":
			var close_i := text.find("]", i + 1)
			if close_i > i + 1:
				var inner := text.substr(i + 1, close_i - i - 1)
				if KEY_BADGE_TOKENS.has(inner):
					out.append({"kind": "key", "id": inner, "text": text.substr(i, close_i - i + 1)})
					i = close_i + 1
					continue
		out.append({"kind": "char", "text": ch})
		i += 1
	return out


static func measure_rich_tokens_px(tokens: Array, font_size: int = 12) -> float:
	var w := 0.0
	var run := ""
	for tv in tokens:
		var t := tv as Dictionary
		var k := String(t.get("kind", "char"))
		if k == "key":
			if not run.is_empty():
				w += measure_text_px(run, font_size)
				run = ""
			w += measure_pixel_key_badge(String(t.get("id", "")), font_size)
		elif k == "char":
			run += String(t.get("text", ""))
	if not run.is_empty():
		w += measure_text_px(run, font_size)
	return w


static func wrap_rich_tokens(tokens: Array, max_px: float, font_size: int = 12) -> Array:
	## Pixel-accurate line wrapper supporting inline pixel keycap badges & CJK Kinsoku punctuation.
	var lines: Array = []
	if tokens.is_empty() or max_px <= 14.0:
		return lines
	var kinsoku_tail := "。，！？、；：）》」』.,!?;:)"
	var cur_line: Array = []
	var cur_w := 0.0
	for tv in tokens:
		var t := tv as Dictionary
		var k := String(t.get("kind", "char"))
		if k == "nl":
			lines.append(cur_line)
			cur_line = []
			cur_w = 0.0
			continue
		var tw := measure_pixel_key_badge(String(t.get("id", "")), font_size) if k == "key" else measure_text_px(String(t.get("text", "")), font_size)
		if cur_line.is_empty() and k == "char" and String(t.get("text", "")) == " ":
			continue
		var is_kinsoku := (k == "char" and kinsoku_tail.contains(String(t.get("text", ""))))
		if not cur_line.is_empty() and (cur_w + tw) > max_px:
			if is_kinsoku and (cur_w + tw) <= max_px + 6.0:
				cur_line.append(t)
				lines.append(cur_line)
				cur_line = []
				cur_w = 0.0
				continue
			lines.append(cur_line)
			cur_line = []
			cur_w = 0.0
			if k == "char" and String(t.get("text", "")) == " ":
				continue
		cur_line.append(t)
		cur_w += tw
	if not cur_line.is_empty():
		lines.append(cur_line)
	return lines


static func draw_rich_text_line(ci: CanvasItem, f: Font, pos: Vector2, line_tokens: Array, font_size: int = 12, color: Color = COL_SCREEN_INK) -> void:
	## Draws a single line of mixed text and inline pixel keycap / mouse button icons.
	var cx := roundf(pos.x)
	var by := roundf(pos.y)
	var run := ""
	for tv in line_tokens:
		var t := tv as Dictionary
		var k := String(t.get("kind", "char"))
		if k == "key":
			if not run.is_empty():
				draw_text(ci, f, Vector2(cx, by), run, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size, color)
				cx += measure_text_px(run, font_size)
				run = ""
			cx += draw_pixel_key_badge(ci, String(t.get("id", "")), cx, by, font_size)
		elif k == "char":
			run += String(t.get("text", ""))
	if not run.is_empty():
		draw_text(ci, f, Vector2(cx, by), run, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size, color)


static func draw_hairline(ci: CanvasItem, x0: float, y0: float, length: float, vertical: bool = false, col: Color = COL_RULE) -> void:
	## 1px pixel-aligned editorial divider replacing illegal 3rd-layer nested chassis boxes!
	if length <= 1.0:
		return
	if vertical:
		ci.draw_rect(Rect2(roundf(x0), roundf(y0), 1.0, roundf(length)), col, true)
	else:
		ci.draw_rect(Rect2(roundf(x0), roundf(y0), roundf(length), 1.0), col, true)


static func key_hint_rect(vs: Vector2, btn_r: Rect2, lbl: String) -> Rect2:
	var tw := measure_text_px(lbl, 12)
	var chip_w := roundf(tw + 14.0)
	var chip_h := 20.0
	var cx := roundf(clampf(btn_r.get_center().x - chip_w * 0.5, 6.0, maxf(6.0, vs.x - chip_w - 6.0)))
	var place_above := (btn_r.get_center().y > vs.y * 0.5) or (btn_r.end.y + 4.0 + chip_h > vs.y - 6.0)
	var cy := roundf(maxf(6.0, btn_r.position.y - chip_h - 4.0)) if place_above else roundf(btn_r.end.y + 4.0)
	return Rect2(cx, cy, chip_w, chip_h)


static func draw_key_hint_box(ci: Control, hr: Rect2, lbl: String) -> void:
	var f := get_body_font()
	if f == null:
		return
	_draw_round_box(ci, Rect2(hr.position.x + 1.0, hr.position.y + 2.0, hr.size.x, hr.size.y), COL_FLOAT_SHADOW, Color(0, 0, 0, 0), 0, 5)
	draw_lcd_screen(ci, hr, false, false)
	draw_text(ci, f, Vector2(hr.position.x, text_baseline_y(hr.position.y, hr.size.y, 12)), lbl, HORIZONTAL_ALIGNMENT_CENTER, hr.size.x, 12, COL_INK_DEEP)


static func draw_key_hint(ci: Control, key: Rect2, label: String) -> void:
	draw_key_hint_box(ci, key_hint_rect(ci.size, key, label), label)


# Preview indices are shared by the indoor and outdoor stages. -1 follows the clock.
const LIGHT_NAMES := ["实时", "清晨", "白天", "黄昏", "夜晚"]
const LIGHT_ICONS := ["clock", "dawn", "sun", "dusk", "moon"]


static func next_light_preview(current: int) -> int:
	return (current + 2) % LIGHT_NAMES.size() - 1


static func draw_light_key(ci: Control, key: Rect2, current: int, state: KeycapState) -> void:
	var idx := current + 1
	var hover := state.is_hovered("light")
	var face := draw_keycap(ci, key, "mint" if current >= 0 else "normal", state.is_pressed("light"), hover)
	var mid := roundf(face.get_center().y)
	draw_icon(ci, Vector2(face.position.x + SP_8, mid - 6.0), LIGHT_ICONS[idx], 12)
	draw_icon(ci, Vector2(face.end.x - 20.0, mid - 6.0), "cycle", 12)
	draw_text(ci, get_body_font(), Vector2(face.position.x, text_baseline_y(face.position.y, face.size.y, 12)), LIGHT_NAMES[idx], HORIZONTAL_ALIGNMENT_CENTER, face.size.x, 12, COL_INK_DEEP)
	if hover:
		draw_key_hint(ci, key, "切换到" + LIGHT_NAMES[next_light_preview(current) + 1] + "光照")


static func draw_icon_keycap(
	ci: CanvasItem,
	r: Rect2,
	icon_name: String,
	label: String = "",
	tone: String = "normal",
	pressed: bool = false,
	hovered: bool = false,
	force_icon_px: int = 12
) -> Rect2:
	## Icon-first mechanical keycap (design-taste-frontend x Rounded Millennium):
	## - label == "" -> centered crisp duotone pixel icon
	## - label != "" -> centered [12x12 duotone icon + 4px gap + 12px pixel text]
	var norm_tone := "normal" if tone == "neutral" else tone
	var face := draw_keycap(ci, r, norm_tone, pressed, hovered)
	var muted := (norm_tone == "locked")
	var ink := COL_INK_DEEP
	match norm_tone:
		"mint", "on": ink = COL_ON_INK
		"coral", "hot": ink = COL_HOT_INK
		"danger": ink = Color("#FFF9F2")
		"locked": ink = COL_SCREEN_DIM
	var use_custom := (norm_tone in ["coral", "hot", "danger"])
	var p_ov := ink if use_custom else Color(0, 0, 0, 0)
	var a_ov := Color("#FFF3DC") if use_custom else Color(0, 0, 0, 0)

	if label.is_empty() and not icon_name.is_empty():
		var ic_sz := force_icon_px
		var tex := get_duotone_icon(icon_name, ic_sz, muted, p_ov, a_ov)
		if tex != null:
			ci.draw_texture(tex, Vector2(
				roundf(face.position.x + (face.size.x - float(ic_sz)) * 0.5),
				roundf(face.position.y + (face.size.y - float(ic_sz)) * 0.5)
			))
		return face

	var f := get_body_font()
	var tex_l: ImageTexture = get_duotone_icon(icon_name, 12, muted, p_ov, a_ov) if not icon_name.is_empty() else null
	var gap_px := SP_4
	var ic_gap := (12.0 + gap_px) if tex_l != null else 0.0
	var side_pad := SP_4
	if not label.is_empty() and measure_text_px(label, 12) > face.size.x - ic_gap - side_pad * 2.0:
		side_pad = 2.0
		if tex_l != null:
			gap_px = 2.0
			ic_gap = 12.0 + gap_px
	var clean_lbl := fit_text_px(label, maxf(12.0, face.size.x - ic_gap - side_pad * 2.0), 12)
	var tw := measure_text_px(clean_lbl, 12)
	var sx := roundf(face.position.x + maxf(side_pad, (face.size.x - (ic_gap + tw)) * 0.5))
	if tex_l != null:
		ci.draw_texture(tex_l, Vector2(sx, roundf(face.position.y + (face.size.y - 12.0) * 0.5)))
		sx += ic_gap
	var ty := text_baseline_y(face.position.y, face.size.y, 12)
	draw_text(ci, f, Vector2(sx, ty), clean_lbl, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, ink)
	return face


static func draw_stat_tile(
	ci: CanvasItem,
	r: Rect2,
	icon_name: String,
	label: String,
	value_text: String,
	value_col: Color = COL_INK_DEEP,
	compact: bool = false
) -> void:
	## Cozy rounded soft parchment KPI cushion card (concentric 3 uipx / 2 uipx corners, strict 12/24px integer font).
	var x := roundf(r.position.x)
	var y := roundf(r.position.y)
	var w := roundf(r.size.x)
	var h := roundf(r.size.y)
	var tight := compact or h < 48.0
	_draw_round_box(ci, Rect2(x, y, w, h), Color("#F6F1E4"), Color("#DFD5BE"), 1, 6 if tight else 9)
	var pad_x := 8.0 if compact else 12.0
	var lx := x + pad_x
	if not icon_name.is_empty():
		var ic := get_duotone_icon(icon_name, 12, false)
		if ic != null:
			ci.draw_texture(ic, Vector2(lx, y + (4.0 if tight else 8.0)))
			lx += 16.0
	var f := get_body_font()
	var lbl_sz := 12
	draw_text(ci, f, Vector2(lx, y + (14.0 if tight else 18.0)), fit_text_px(label, w - (lx - x) - 6.0, lbl_sz), HORIZONTAL_ALIGNMENT_LEFT, -1.0, lbl_sz, COL_SCREEN_DIM)
	var avail_val_w := maxf(16.0, w - pad_x * 2.0)
	var val_sz := 24 if ((not tight) and h >= 58.0 and measure_text_px(value_text, 24) <= avail_val_w) else 12
	var val_top := y + (18.0 if tight else 24.0)
	var val_h := maxf(14.0, h - (val_top - y) - (3.0 if tight else 6.0))
	var bf := get_bold_font() if val_sz >= 24 else f
	draw_text(ci, bf, Vector2(x + pad_x, text_baseline_y(val_top, val_h, val_sz)), fit_text_px(value_text, avail_val_w, val_sz), HORIZONTAL_ALIGNMENT_LEFT, -1.0, val_sz, value_col)


static func draw_cozy_card(
	ci: CanvasItem,
	r: Rect2,
	fill_col: Color = Color("#FAF5E8"),
	border_col: Color = COL_RULE,
	shadow_col: Color = Color("#DDD5C4"),
	corner: float = 4.0
) -> void:
	## Cozy pixel-stepped pillow card with crisp stepped corners, 1px top highlight & stepped lower lip.
	var x := roundf(r.position.x)
	var y := roundf(r.position.y)
	var w := roundf(r.size.x)
	var h := roundf(r.size.y)
	if w < 8.0 or h < 8.0:
		ci.draw_rect(Rect2(x, y, w, h), fill_col, true)
		return
	var rad := 9 if corner >= 3.5 else 5
	if minf(w, h) < 28.0:
		rad = mini(rad, 5)
	if shadow_col.a > 0.01:
		_draw_round_box(ci, Rect2(x, y + 2.0, w, h), shadow_col, Color(0, 0, 0, 0), 0, rad)
	_draw_round_box(ci, Rect2(x, y, w, h), fill_col, border_col, 1, rad)
	var p_rad := _pixel_radius_from_legacy(rad, int(w), int(h))
	var ins := 3.0 if p_rad >= 3 else 2.0
	if w > ins * 2.0 + 4.0:
		ci.draw_rect(Rect2(x + ins, y + 1.0, w - ins * 2.0, 1.0), Color(1.0, 0.99, 0.96, 0.72), true)


static func _get_ring_masks(ri: int, ti: int) -> Dictionary:
	var key := ri * 1024 + ti
	if _ring_mask_cache.has(key):
		var oi := _ring_mask_order.find(key)
		if oi >= 0 and oi < _ring_mask_order.size() - 1:
			_ring_mask_order.remove_at(oi)
			_ring_mask_order.append(key)
		return _ring_mask_cache[key] as Dictionary
	var r_out := float(ri) + float(ti) * 0.5
	var r_in := maxf(1.0, float(ri) - float(ti) * 0.5)
	var r_out_b := r_out + 1.0
	var r_in_b := maxf(0.0, r_in - 1.0)
	var span := int(ceilf(r_out_b))
	var dim := span * 2 + 1
	var r_out2 := r_out * r_out
	var r_in2 := r_in * r_in
	var r_out_b2 := r_out_b * r_out_b
	var r_in_b2 := r_in_b * r_in_b
	var fill_bytes := PackedByteArray()
	fill_bytes.resize(dim * dim * 4)
	var bd_bytes := PackedByteArray()
	bd_bytes.resize(dim * dim * 4)
	for dy in range(-span, span + 1):
		var dy2 := float(dy * dy)
		var outer_b_sq := r_out_b2 - dy2
		if outer_b_sq < 0.0:
			continue
		var ob_x := int(floorf(sqrt(outer_b_sq)))
		var ib_x := int(ceilf(sqrt(r_in_b2 - dy2))) if dy2 < r_in_b2 else 0
		var outer_f_sq := r_out2 - dy2
		var has_f := outer_f_sq >= 0.0
		var of_x := int(floorf(sqrt(outer_f_sq))) if has_f else -1
		var if_x := (int(ceilf(sqrt(r_in2 - dy2))) if dy2 < r_in2 else 0) if has_f else 0
		var row_off := (dy + span) * dim
		for dx in range(-ob_x, ob_x + 1):
			var ax := absi(dx)
			if ib_x > 0 and ax < ib_x:
				continue
			var bi := (row_off + (dx + span)) * 4
			var in_fill := has_f and ax <= of_x and (if_x <= 0 or ax >= if_x)
			if in_fill:
				fill_bytes[bi] = 255
				fill_bytes[bi + 1] = 255
				fill_bytes[bi + 2] = 255
				fill_bytes[bi + 3] = 255
			else:
				bd_bytes[bi] = 255
				bd_bytes[bi + 1] = 255
				bd_bytes[bi + 2] = 255
				bd_bytes[bi + 3] = 255
	var fill_img := Image.create_from_data(dim, dim, false, Image.FORMAT_RGBA8, fill_bytes)
	var bd_img := Image.create_from_data(dim, dim, false, Image.FORMAT_RGBA8, bd_bytes)
	var entry := {
		"fill": ImageTexture.create_from_image(fill_img),
		"border": ImageTexture.create_from_image(bd_img),
		"span": span,
	}
	if _ring_mask_order.size() >= _MAX_RING_MASK_CACHE:
		var evict_k: int = _ring_mask_order.pop_front()
		_ring_mask_cache.erase(evict_k)
	_ring_mask_cache[key] = entry
	_ring_mask_order.append(key)
	return entry


static func draw_pixel_ring(ci: CanvasItem, center: Vector2, radius: float, thickness: float, fill_col: Color, border_col: Color) -> void:
	## Crisp integer pixel-stepped ring rendered via cached disjoint fill/border alpha masks
	## (1-2 draw_texture calls instead of 1,136 draw_rect scanlines, zero alpha double-blending!).
	if ci == null or radius < 4.0 or thickness < 2.0:
		return
	var draw_fill := fill_col.a > 0.001
	var draw_border := border_col.a > 0.001
	if not draw_fill and not draw_border:
		return
	var cx := int(roundf(center.x))
	var cy := int(roundf(center.y))
	var ri := maxi(4, int(roundf(radius)))
	var ti := maxi(2, int(roundf(thickness)))
	var masks := _get_ring_masks(ri, ti)
	var span: int = int(masks["span"])
	var tl := Vector2(float(cx - span), float(cy - span))
	if draw_border:
		ci.draw_texture(masks["border"] as ImageTexture, tl, border_col)
	if draw_fill:
		ci.draw_texture(masks["fill"] as ImageTexture, tl, fill_col)


static func draw_pixel_pointer(ci: CanvasItem, center: Vector2, dir: Vector2, dist: float, fill_col: Color, border_col: Color) -> void:
	## Crisp pixel-stepped directional diamond beacon replacing smooth diagonal draw_colored_polygon/polyline.
	if ci == null:
		return
	var p := (center + dir.normalized() * dist).round()
	var px := p.x
	var py := p.y
	ci.draw_rect(Rect2(px - 3.0, py - 1.0, 7.0, 3.0), border_col, true)
	ci.draw_rect(Rect2(px - 1.0, py - 3.0, 3.0, 7.0), border_col, true)
	ci.draw_rect(Rect2(px - 2.0, py - 2.0, 5.0, 5.0), border_col, true)
	ci.draw_rect(Rect2(px - 2.0, py - 1.0, 5.0, 3.0), fill_col, true)
	ci.draw_rect(Rect2(px - 1.0, py - 2.0, 3.0, 5.0), fill_col, true)


static func draw_festival_bunting(ci: CanvasItem, x: float, y: float, w: float, colors: Array) -> void:
	## Crisp pixel-stepped festival pennant garland curving gently across festival cards!
	if colors.is_empty() or w < 32.0:
		return
	var step := 18.0
	var cnt := int(floorf((w - 12.0) / step))
	var start_x := roundf(x + (w - float(cnt) * step) * 0.5)
	var total_w := int(roundf(float(cnt) * step))
	for px in range(0, total_w, 2):
		var t := float(px) / float(maxi(1, total_w))
		var sag := roundf(sin(t * PI) * 3.0)
		ci.draw_rect(Rect2(start_x + float(px), roundf(y + sag), 2.0, 1.0), Color("#8C7D6A", 0.65), true)
	for i in range(cnt):
		var t_mid := (float(i) + 0.5) / float(maxi(1, cnt))
		var sag_m := roundf(sin(t_mid * PI) * 3.0)
		var fx := roundf(start_x + float(i) * step + 3.0)
		var fy := roundf(y + sag_m + 1.0)
		var col: Color = colors[i % colors.size()] as Color
		# Stepped pixel pennant triangle (12 -> 10 -> 8 -> 6 -> 4 -> 2)
		ci.draw_rect(Rect2(fx, fy, 12.0, 2.0), col, true)
		ci.draw_rect(Rect2(fx + 1.0, fy + 2.0, 10.0, 2.0), col, true)
		ci.draw_rect(Rect2(fx + 2.0, fy + 4.0, 8.0, 2.0), col, true)
		ci.draw_rect(Rect2(fx + 4.0, fy + 6.0, 4.0, 2.0), col, true)
		ci.draw_rect(Rect2(fx + 5.0, fy + 8.0, 2.0, 1.0), col, true)


static func draw_price_tag(
	ci: CanvasItem,
	r: Rect2,
	price_text: String,
	affordable: bool = true,
	dark_lcd: bool = true,
	show_coin: bool = true
) -> void:
	## Ultra-legible high-contrast Millennium Hardware Price Readout Tag (WCAG AAA+ > 10:1 contrast).
	## - dark_lcd=true: Dark warm espresso LCD readout (#3B3630) w/ gold rim + luminous cream-gold digits (#FFF5BF)
	## - dark_lcd=false: Warm butter-gold parchment tag (#FFF3C8) w/ deep ink digits (#2E251A)
	if ci == null or r.size.x < 24.0 or r.size.y < 12.0:
		return
	var x := roundf(r.position.x)
	var y := roundf(r.position.y)
	var w := roundf(r.size.x)
	var h := roundf(r.size.y)
	var bg := Color("#3A352F") if dark_lcd else Color("#FFF3C8")
	var bd := (Color("#DFB553") if affordable else Color("#E0745A")) if dark_lcd else (Color("#C29234") if affordable else Color("#C2452F"))
	var ink := (Color("#FFF4B8") if affordable else Color("#FFB9A8")) if dark_lcd else (Color("#2E2418") if affordable else Color("#9E2E1D"))
	_draw_round_box(ci, Rect2(x, y, w, h), bg, bd, 1, 4 if h < 16.0 else 5)
	if dark_lcd and w > 6.0 and h >= 16.0:
		ci.draw_rect(Rect2(x + 2.0, y + 1.0, w - 4.0, 1.0), Color("#26221E"), true)
	var f := get_body_font()
	var ic: ImageTexture = get_duotone_icon("coin", 12, false, Color("#D18D26"), Color("#FFF09A")) if (show_coin and h >= 16.0) else null
	var ic_span := 14.0 if ic != null else 0.0
	var pad_x := 4.0 if w < 64.0 else 6.0
	if measure_text_px(price_text, 12) > w - ic_span - pad_x * 2.0:
		pad_x = 2.0
	var clean_p := fit_text_px(price_text, maxf(12.0, w - ic_span - pad_x * 2.0), 12)
	var tw := measure_text_px(clean_p, 12)
	var sx := roundf(x + maxf(pad_x, (w - (ic_span + tw)) * 0.5))
	if ic != null:
		ci.draw_texture(ic, Vector2(sx, roundf(y + (h - 12.0) * 0.5)))
		sx += ic_span
	var ty := text_baseline_y(y, h, 12)
	draw_text(ci, f, Vector2(sx, ty), clean_p, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, ink)


static func draw_badge_pill(
	ci: CanvasItem,
	r: Rect2,
	icon_name: String,
	text: String,
	bg_col: Color = Color("#F3EFE2"),
	border_col: Color = COL_RULE,
	text_col: Color = COL_SCREEN_INK,
	centered: bool = true
) -> void:
	## Cozy full-capsule pill badge w/ optically centered duotone icon + text (or roomy 13px left-padded banner when centered=false).
	var x := roundf(r.position.x)
	var y := roundf(r.position.y)
	var w := roundf(r.size.x)
	var h := roundf(r.size.y)
	var pill_rad := 4 if h <= 20.0 else 6
	_draw_round_box(ci, Rect2(x, y, w, h), bg_col, border_col, 1, pill_rad)
	var ic: ImageTexture = get_duotone_icon(icon_name, 12, false) if not icon_name.is_empty() else null
	var gap_px := SP_4
	var ic_gap := (12.0 + gap_px) if ic != null else 0.0
	var side_pad := SP_8 if (w < 64.0 or centered) else SP_12
	var f := get_body_font()
	var clean_t := fit_text_px(text, maxf(8.0, w - ic_gap - side_pad * 2.0), 12)
	var tw := measure_text_px(clean_t, 12)
	var tx := roundf(x + maxf(side_pad, (w - (ic_gap + tw)) * 0.5)) if centered else roundf(x + side_pad)
	if ic != null:
		ci.draw_texture(ic, Vector2(tx, roundf(y + (h - 12.0) * 0.5)))
		tx += ic_gap
	var ty := text_baseline_y(y, h, 12)
	draw_text(ci, f, Vector2(tx, ty), clean_t, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, text_col)


static func draw_dashed_rule(
	ci: CanvasItem,
	x0: float,
	y: float,
	width: float,
	col: Color = Color("#C4B9A5"),
	hi_col: Color = Color("#FFFDF8")
) -> void:
	## Stage 8 Morning Almanac newspaper dashed tear rule (6px dash, 4px gap, 2px ink + 1px cream highlight).
	if ci == null or width <= 4.0:
		return
	var rx := int(roundf(x0))
	var ry := int(roundf(y))
	var rw := int(roundf(width))
	var cur := 0
	while cur < rw:
		var dw := mini(6, rw - cur)
		ci.draw_rect(Rect2(float(rx + cur), float(ry), float(dw), 2.0), col, true)
		ci.draw_rect(Rect2(float(rx + cur), float(ry + 2), float(dw), 1.0), hi_col, true)
		cur += 10


static func calc_pagination_rects(r: Rect2, total_pages: int = 2, compact: bool = false) -> Dictionary:
	## Locked cross-module layout contract for consistent pagination hitboxes and rendering across all modals.
	if total_pages <= 1:
		return {"prev_rect": Rect2(), "mid_rect": Rect2(), "next_rect": Rect2()}
	var h := roundf(r.size.y)
	var btn_w := 22.0 if compact else 28.0
	var mid_w := 48.0 if compact else 58.0
	var total_w := btn_w * 2.0 + mid_w + 8.0
	var x0 := roundf(r.position.x + (r.size.x - total_w) * 0.5)
	var y0 := roundf(r.position.y)
	var prev_r := Rect2(x0, y0, btn_w, h)
	var mid_r := Rect2(x0 + btn_w + 4.0, y0 + 1.0, mid_w, maxf(14.0, h - 2.0))
	var next_r := Rect2(mid_r.end.x + 4.0, y0, btn_w, h)
	return {"prev_rect": prev_r, "mid_rect": mid_r, "next_rect": next_r}


static func draw_pagination_bar(ci: CanvasItem, r: Rect2, page: int, total_pages: int, compact: bool = false, kstate: KeycapState = null) -> Dictionary:
	## Unified Millennium hardware pagination widget using crisp pixel chevron icons!
	if total_pages <= 1:
		return {"prev_rect": Rect2(), "next_rect": Rect2()}
	var rects := calc_pagination_rects(r, total_pages, compact)
	var prev_r: Rect2 = rects["prev_rect"] as Rect2
	var mid_r: Rect2 = rects["mid_rect"] as Rect2
	var next_r: Rect2 = rects["next_rect"] as Rect2
	var f := get_body_font()

	var can_prev := page > 0
	var prev_p := can_prev and kstate != null and kstate.is_pressed("pag_prev")
	var prev_h := can_prev and kstate != null and kstate.is_hovered("pag_prev")
	draw_icon_keycap(ci, prev_r, "chevron_left", "", "normal" if can_prev else "locked", prev_p, prev_h)

	draw_lcd_screen(ci, mid_r, false, false)
	var ty_m := text_baseline_y(mid_r.position.y, mid_r.size.y, 12)
	draw_text(ci, f, Vector2(mid_r.position.x, ty_m), "%d/%d" % [page + 1, total_pages], HORIZONTAL_ALIGNMENT_CENTER, mid_r.size.x, 12, COL_SCREEN_INK)

	var can_next := page + 1 < total_pages
	var next_p := can_next and kstate != null and kstate.is_pressed("pag_next")
	var next_h := can_next and kstate != null and kstate.is_hovered("pag_next")
	draw_icon_keycap(ci, next_r, "chevron_right", "", "normal" if can_next else "locked", next_p, next_h)
	return {"prev_rect": prev_r, "next_rect": next_r}


static func draw_focus_brackets(ci: CanvasItem, r: Rect2, phase_s: float = 0.0, col: Color = COL_HOT, halo_col: Color = Color("#FFFDF6")) -> void:
	## Iconic Nintendo 4-corner crisp pixel L-bracket selection cursor (integer-snapped gentle breathe).
	if ci == null or r.size.x < 12.0 or r.size.y < 12.0:
		return
	var pulse := 1.0 if (phase_s > 0.0 and sin(phase_s * TAU * 2.1) > 0.15) else 0.0
	var x0 := roundf(r.position.x - 1.0 - pulse)
	var y0 := roundf(r.position.y - 1.0 - pulse)
	var x1 := roundf(r.end.x + 1.0 + pulse)
	var y1 := roundf(r.end.y + 1.0 + pulse)
	var arm := 6.0 if minf(r.size.x, r.size.y) >= 34.0 else 4.0
	# Subtle 1px light contrast halo behind each L-bracket so it reads on both light & mint tiles
	var corners := [
		[Vector2(x0, y0), Vector2(1, 0), Vector2(0, 1)],
		[Vector2(x1 - 2.0, y0), Vector2(-1, 0), Vector2(0, 1)],
		[Vector2(x0, y1 - 2.0), Vector2(1, 0), Vector2(0, -1)],
		[Vector2(x1 - 2.0, y1 - 2.0), Vector2(-1, 0), Vector2(0, -1)],
	]
	for c in corners:
		var pt := c[0] as Vector2
		var dx := (c[1] as Vector2).x
		var dy := (c[2] as Vector2).y
		var hx := pt.x if dx > 0 else (pt.x - arm + 2.0)
		var vy := pt.y if dy > 0 else (pt.y - arm + 2.0)
		ci.draw_rect(Rect2(hx - 1.0, pt.y - 1.0, arm + 2.0, 4.0), halo_col, true)
		ci.draw_rect(Rect2(pt.x - 1.0, vy - 1.0, 4.0, arm + 2.0), halo_col, true)
	for c in corners:
		var pt := c[0] as Vector2
		var dx := (c[1] as Vector2).x
		var dy := (c[2] as Vector2).y
		var hx := pt.x if dx > 0 else (pt.x - arm + 2.0)
		var vy := pt.y if dy > 0 else (pt.y - arm + 2.0)
		ci.draw_rect(Rect2(hx, pt.y, arm, 2.0), col, true)
		ci.draw_rect(Rect2(pt.x, vy, 2.0, arm), col, true)


static func draw_empty_state(ci: CanvasItem, r: Rect2, icon_name: String, title: String, subtitle: String = "") -> void:
	## Warm Nintendo-grade empty state vignette (medallion + 24x24 duotone icon + gentle caption).
	if ci == null or r.size.x < 48.0 or r.size.y < 48.0:
		return
	var f := get_body_font()
	var has_sub := not subtitle.is_empty() and r.size.y >= 88.0
	var badge_sz := 38.0
	var block_h := badge_sz + 24.0 + (16.0 if has_sub else 0.0)
	var cx := roundf(r.position.x + r.size.x * 0.5)
	var y0 := roundf(r.position.y + (r.size.y - block_h) * 0.5)
	var med_r := Rect2(cx - badge_sz * 0.5, y0, badge_sz, badge_sz)
	_draw_round_box(ci, med_r, Color("#F3EDE0"), Color("#DDD4BF"), 1, 6)
	if not icon_name.is_empty():
		var ic := get_duotone_icon(icon_name, 24, true)
		if ic != null:
			ci.draw_texture(ic, Vector2(roundf(cx - 12.0), roundf(y0 + (badge_sz - 24.0) * 0.5)))
	if f != null and not title.is_empty():
		draw_text(ci, f, Vector2(r.position.x + 8.0, y0 + badge_sz + 18.0), fit_text_px(title, r.size.x - 16.0, 12), HORIZONTAL_ALIGNMENT_CENTER, r.size.x - 16.0, 12, COL_SCREEN_DIM)
	if f != null and has_sub:
		draw_text(ci, f, Vector2(r.position.x + 10.0, y0 + badge_sz + 34.0), fit_text_px(subtitle, r.size.x - 20.0, 12), HORIZONTAL_ALIGNMENT_CENTER, r.size.x - 20.0, 12, Color("#8E8677"))


static func draw_stamp_pip(ci: CanvasItem, pos: Vector2, earned: bool, lit_col: Color = COL_GOLD) -> void:
	## Crisp 8x8 pixel stamp pip for Nook Miles milestones, Cafe loyalty & daily streaks.
	var x := roundf(pos.x)
	var y := roundf(pos.y)
	if earned:
		_draw_round_box(ci, Rect2(x, y, 8.0, 8.0), lit_col, Color("#6D5324"), 1, 3)
		ci.draw_rect(Rect2(x + 2.0, y + 2.0, 2.0, 1.0), Color("#FFFDF4"), true)
	else:
		_draw_round_box(ci, Rect2(x, y, 8.0, 8.0), Color("#EAE3D3"), Color("#C9C0AC"), 1, 3)


static func draw_pixel_thumb(ci: CanvasItem, tex: Texture2D, avail_rect: Rect2, modulate: Color = Color.WHITE) -> void:
	## Draws a 32x32 baked 3D/2D pixel-art icon at strict integer magnification (1x=32, 2x=64, ...)
	## centered inside avail_rect so 1px pixel-art outlines and fine furniture strokes NEVER break!
	if ci == null or tex == null or avail_rect.size.x < 4.0 or avail_rect.size.y < 4.0:
		return
	var tsz_v: Vector2 = tex.get_size()
	var base_w := maxf(1.0, tsz_v.x)
	var base_h := maxf(1.0, tsz_v.y)
	var avail_w := floorf(avail_rect.size.x)
	var avail_h := floorf(avail_rect.size.y)
	var draw_w: float
	var draw_h: float
	if avail_w >= base_w and avail_h >= base_h:
		var mult := maxf(1.0, floorf(minf(avail_w / base_w, avail_h / base_h)))
		draw_w = base_w * mult
		draw_h = base_h * mult
	elif avail_w >= base_w - 2.0 and avail_h >= base_h - 2.0 and base_w >= 24.0:
		# 32x32 thumbs have a built-in 1px transparent outer margin; allow 1:1 inside 30..31px compact tiles cleanly!
		draw_w = base_w
		draw_h = base_h
	else:
		var sc := minf(avail_w / base_w, avail_h / base_h)
		draw_w = maxf(8.0, floorf(base_w * sc))
		draw_h = maxf(8.0, floorf(base_h * sc))
	var dx := floorf(avail_rect.position.x + (avail_rect.size.x - draw_w) * 0.5)
	var dy := floorf(avail_rect.position.y + (avail_rect.size.y - draw_h) * 0.5)
	ci.draw_texture_rect(tex, Rect2(dx, dy, draw_w, draw_h), false, modulate)
