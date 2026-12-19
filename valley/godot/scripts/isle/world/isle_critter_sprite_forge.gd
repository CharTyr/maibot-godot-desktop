extends RefCounted
class_name IsleCritterSpriteForge
## Unified 2D Procedural Pixel-Art Critter Forge for MaiValley ACNH.
## Renders crisp 32x32 pixel-art sprites for ALL fish (driven by ValleyFishGenerator morphology & 5 variants),
## bugs (with 2-frame pixel wing-flap animation), and sea creatures — with warm #422A2D 1px pixel outline
## and ZERO pure black pixels (RGB >= #201618).
## Used identically by BOTH:
##   1. IsleItemThumbBaker (crisp 2D pixel icons in Pockets, Derby Box, Critterpedia, Shop, Catch Card), AND
##   2. Live 3D world & interior critters rendered via resident_sprite3d.gdshader (always 2D, always camera-facing,
##      100% consistent with ValleyResidentActor!).

const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const Px = preload("res://scripts/isle/world/isle_critter_pixel_canvas.gd")
const FishArt = preload("res://scripts/isle/world/isle_critter_fish_art.gd")
const BugArt = preload("res://scripts/isle/world/isle_critter_bug_art.gd")
const SeaArt = preload("res://scripts/isle/world/isle_critter_sea_art.gd")
const FaunaArt = preload("res://scripts/isle/world/isle_critter_fauna_art.gd")
const RESIDENT_SPRITE_SHADER_PATH := "res://shaders/resident_sprite3d.gdshader"

const SPRITE_PX: int = 32
const OUTLINE_INK: Color = Color("#422A2D")
const EYE_DARK: Color = Color("#2C1E22")
const EYE_SHINE: Color = Color("#FFFDF6")
const PIXELS_PER_METER: float = 16.0

static var _tex_cache: Dictionary = {} # cache_key -> ImageTexture
static var _shader_cache: Shader = null


static func _safe_col(c: Color) -> Color:
	return Color(maxf(c.r, 0.13), maxf(c.g, 0.09), maxf(c.b, 0.10), c.a)


static func _get_sprite_shader() -> Shader:
	if _shader_cache == null:
		_shader_cache = load(RESIDENT_SPRITE_SHADER_PATH) as Shader
	return _shader_cache


static func _put_px(img: Image, x: int, y: int, col: Color) -> void:
	if x >= 1 and x < SPRITE_PX - 1 and y >= 1 and y < SPRITE_PX - 1:
		img.set_pixel(x, y, _safe_col(col))


static func _fill_ellipse(img: Image, cx: float, cy: float, rx: float, ry: float, col: Color, hi_col: Color, belly_col: Color) -> void:
	if rx <= 0.1 or ry <= 0.1:
		return
	var x0 := maxi(1, int(floor(cx - rx - 0.5)))
	var x1 := mini(SPRITE_PX - 2, int(ceil(cx + rx + 0.5)))
	var y0 := maxi(1, int(floor(cy - ry - 0.5)))
	var y1 := mini(SPRITE_PX - 2, int(ceil(cy + ry + 0.5)))
	for y in range(y0, y1 + 1):
		var dy := (float(y) - cy) / ry
		for x in range(x0, x1 + 1):
			var dx := (float(x) - cx) / rx
			var d2 := dx * dx + dy * dy
			if d2 <= 1.0:
				var c := col
				if dy < -0.42:
					c = hi_col
				elif dy > 0.32:
					c = belly_col
				_put_px(img, x, y, c)


static func _fill_rect_px(img: Image, x0: int, y0: int, w: int, h: int, col: Color) -> void:
	for y in range(y0, y0 + h):
		for x in range(x0, x0 + w):
			_put_px(img, x, y, col)


static func _draw_line_px(img: Image, x0: int, y0: int, x1: int, y1: int, col: Color) -> void:
	var dx := absi(x1 - x0)
	var dy := -absi(y1 - y0)
	var sx := 1 if x0 < x1 else -1
	var sy := 1 if y0 < y1 else -1
	var err := dx + dy
	var cx := x0
	var cy := y0
	while true:
		_put_px(img, cx, cy, col)
		if cx == x1 and cy == y1:
			break
		var e2 := 2 * err
		if e2 >= dy:
			err += dy
			cx += sx
		if e2 <= dx:
			err += dx
			cy += sy


static func _apply_warm_outline(img: Image) -> Image:
	var out := img.duplicate() as Image
	var w := img.get_width()
	var h := img.get_height()
	for y in range(h):
		for x in range(w):
			if img.get_pixel(x, y).a >= 0.5:
				continue
			var hit := false
			if x > 0 and img.get_pixel(x - 1, y).a >= 0.5: hit = true
			elif x + 1 < w and img.get_pixel(x + 1, y).a >= 0.5: hit = true
			elif y > 0 and img.get_pixel(x, y - 1).a >= 0.5: hit = true
			elif y + 1 < h and img.get_pixel(x, y + 1).a >= 0.5: hit = true
			if hit:
				out.set_pixel(x, y, OUTLINE_INK)
	return out


static func get_preferred_canvas_px(item_id: String, db: IsleContentDBScript = null, for_world: bool = false) -> int:
	## Dynamic species-tier pixel canvas sizing:
	##   - Giant fish (Oarfish 56px, Shark 52px, Marlin/Arapaima/Sturgeon 48px, Tuna/Coelacanth 44px, Large 40px)
	##   - Giant sea creatures (Spider Crab 46px, King Crab/Giant Clam 44px, Large 36..38px)
	##   - Giant bugs (Atlas Moth/Birdwing 42px, Banded Dragonfly 40px, Stags/Tarantula 36px)
	##   - Compact chibi world proportions for flying bugs (20..30px) & songbirds (22px), while keeping
	##     standard UI sprites crisp 32x32 and ambient fauna at 32x32 UI / natural world scale.
	var cat := db.get_item_category(item_id) if db != null else ""
	if cat == "fish" or item_id.begins_with("fish_"):
		var fdef := db.get_fish(item_id) if db != null else {}
		var base_px := FishArt.preferred_canvas_px(item_id, fdef)
		if for_world and base_px == 32:
			var sh := int(fdef.get("shadow", 2))
			if sh <= 1:
				return 24
			if sh == 2:
				return 28
		return base_px
	if cat == "bug" or item_id.begins_with("bug_"):
		return BugArt.preferred_canvas_px(item_id, for_world)
	if cat == "sea" or item_id.begins_with("sea_"):
		var sdef := db.get_sea_creature(item_id) if db != null else {}
		return SeaArt.preferred_canvas_px(item_id, sdef)
	if item_id.begins_with("ambient_songbird"):
		return 22 if for_world else 32
	return SPRITE_PX


static func render_fish_image(fish_id: String, fdef: Dictionary, variant_override: String = "", item_meta: Dictionary = {}, px_size: int = 0) -> Image:
	return FishArt.render(fish_id, fdef, variant_override, item_meta, px_size)


static func render_bug_image(bug_id: String, bdef: Dictionary, flap_frame: int = 0, px_size: int = 0) -> Image:
	return BugArt.render(bug_id, bdef, flap_frame, px_size)


static func render_sea_image(sea_id: String, sdef: Dictionary, px_size: int = 0) -> Image:
	return SeaArt.render(sea_id, sdef, px_size)


static func render_ambient_fauna_image(ambient_id: String, flap_frame: int = 0, px_size: int = 32) -> Image:
	var aid := ambient_id.strip_edges().to_lower()
	if aid == "ambient_calico_cat":
		var img := Image.create(SPRITE_PX, SPRITE_PX, false, Image.FORMAT_RGBA8)
		img.fill(Color(0.0, 0.0, 0.0, 0.0))
		var frame1 := (flap_frame % 2 == 1)
		var by := -1 if frame1 else 0
		var cream := Color("#FAF4E6")
		var cream_hi := Color("#FFFDF8")
		var cream_sh := Color("#E6DCC6")
		var ginger := Color("#DF8648")
		var ginger_hi := Color("#F0A468")
		var ink_fur := Color("#544244")
		var ink_hi := Color("#6E595C")
		var ear_pink := Color("#F0A4AA")
		var nose_pink := Color("#E68E96")
		_fill_ellipse(img, 14.5, 19.0 + float(by), 8.2, 5.4, cream, cream_hi, cream_sh)
		_fill_ellipse(img, 11.5, 16.5 + float(by), 4.0, 3.0, ginger, ginger_hi, ginger)
		_fill_ellipse(img, 16.5, 16.0 + float(by), 3.2, 2.5, ink_fur, ink_hi, ink_fur)
		_fill_ellipse(img, 13.0, 23.5, 6.2, 2.0, cream, cream_hi, cream_sh)
		_fill_ellipse(img, 8.5 - (1.0 if frame1 else 0.0), 22.8, 2.6, 1.8, ginger, ginger_hi, ink_fur)
		_fill_ellipse(img, 20.8, 18.2, 4.6, 4.0, cream, cream_hi, cream_sh)
		_fill_rect_px(img, 17, 13, 3, 3, ginger); _put_px(img, 18, 14, ear_pink)
		_fill_rect_px(img, 22, 13, 3, 3, ink_fur); _put_px(img, 23, 14, ear_pink)
		_fill_rect_px(img, 21, 15, 3, 2, ink_fur)
		_fill_ellipse(img, 19.2, 22.2, 2.2, 1.4, cream_hi, cream_hi, cream_sh)
		_fill_ellipse(img, 23.2, 22.2, 2.0, 1.4, cream_hi, cream_hi, cream_sh)
		_draw_line_px(img, 19, 18, 20, 19, EYE_DARK)
		_draw_line_px(img, 22, 18, 23, 19, EYE_DARK)
		_put_px(img, 21, 20, nose_pink)
		return _apply_warm_outline(img)
	return FaunaArt.render(ambient_id, flap_frame, px_size)


static func is_critter_item(item_id: String, db: IsleContentDBScript) -> bool:
	if db == null or item_id.is_empty():
		return false
	return db.get_item_category(item_id) in ["fish", "bug", "sea"]


const HANDHELD_2D_PROPS: PackedStringArray = [
	"fishing_rod_flimsy", "fishing_rod", "fishing_rod_golden",
	"bug_net_flimsy", "bug_net", "bug_net_golden",
	"camp_axe_flimsy", "camp_axe_stone", "camp_axe_iron", "camp_axe_golden",
	"shovel_flimsy", "shovel", "shovel_golden",
	"watering_can_flimsy", "watering_can", "watering_can_golden",
	"slingshot", "slingshot_golden",
	"vault_pole", "ladder", "star_wand",
	"spring_lantern_hand", "glow_lightstick", "pinwheel", "uchiwa_fan", "gift_sack",
	"caught_fish_gold", "caught_fish_coral", "caught_fish_teal",
]


static func is_2d_handheld_prop(prop_id: String) -> bool:
	return HANDHELD_2D_PROPS.has(prop_id.strip_edges().to_lower())


static func is_2d_character_asset(item_id: String, db: IsleContentDBScript) -> bool:
	## True for 2D pixel-art character-adjacent assets always facing the camera:
	##   - Fish (all 32 species + 5 ValleyFishGenerator variants)
	##   - Handheld tools & festival hand props (rods, nets, axes, shovels, cans, lanterns, lightsticks...)
	##   - Character clothing, hats, wetsuits & wearable accessories!
	## Non-fish creatures (bugs, sea creatures, songbirds) are procedural 3D models via IsleCritterBug3D / IsleCritterSea3D.
	if item_id.is_empty():
		return false
	if item_id.begins_with("bug_") or item_id.begins_with("sea_") or item_id.begins_with("ambient_songbird"):
		return false
	if item_id.begins_with("fish_"):
		return true
	if item_id.begins_with("tool_") or item_id.begins_with("hat_") or item_id.begins_with("wetsuit_"):
		return true
	if item_id in ["item_spring_lantern_hand", "item_glow_lightstick", "toy_pinwheel", "toy_uchiwa_fan", "item_magic_gift_sack"]:
		return true
	if db != null and db.has_item(item_id):
		var cat := db.get_item_category(item_id)
		if cat in ["fish", "tool", "clothing"]:
			return true
		var pid := String(db.get_item(item_id).get("prop_id", "")).strip_edges().to_lower()
		if is_2d_handheld_prop(pid):
			return true
	return false


static func _paint_color_for_variant(paint_ramp: String, fallback: Color) -> Color:
	match paint_ramp.strip_edges().to_lower():
		"wood_oak", "natural": return Color("#C89B62")
		"wood_dark", "walnut": return Color("#6E4B38")
		"fabric_cream", "cream": return Color("#F4EBD8")
		"fabric_teal", "mint": return Color("#6CC09A")
		"fabric_coral", "coral": return Color("#E8765E")
		"fabric_navy", "navy": return Color("#4A5C88")
	return fallback


static func render_handheld_tool_image(prop_id: String, paint_ramp: String = "") -> Image:
	var img := Image.create(SPRITE_PX, SPRITE_PX, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.0, 0.0, 0.0, 0.0))
	var pid := prop_id.strip_edges().to_lower()
	var is_gold := pid.ends_with("_golden")
	var is_flimsy := pid.ends_with("_flimsy")
	var wood_c := Color("#DFB553") if is_gold else (Color("#B88E60") if is_flimsy else _paint_color_for_variant(paint_ramp, Color("#8E5E3E")))
	var wood_hi := _safe_col(wood_c.lightened(0.22))
	var metal_c := Color("#F4C84E") if is_gold else (Color("#A49E94") if is_flimsy or pid.ends_with("_stone") else Color("#B8C6D4"))
	var metal_hi := _safe_col(metal_c.lightened(0.24))
	var acc_c := _paint_color_for_variant(paint_ramp, Color("#E56B58") if not is_gold else Color("#FFF0A6"))

	if pid.begins_with("fishing_rod"):
		# Arched rod from bottom-left (5,26) up to top-right (24,5) + reel + fishing line + red-white bobber!
		for t_i in range(22):
			var u := float(t_i) / 21.0
			var rx := int(round(lerpf(5.0, 23.0, u)))
			var ry := int(round(lerpf(26.0, 5.0, pow(u, 0.82))))
			_fill_rect_px(img, rx, ry, 2 if u < 0.4 else 1, 2 if u < 0.4 else 1, wood_hi if t_i % 3 == 0 else wood_c)
		# Reel at lower shaft
		_fill_ellipse(img, 10.5, 22.5, 2.4, 2.4, metal_c, metal_hi, Color("#5E6670"))
		# Hanging line + iconic red/cream bobber
		_draw_line_px(img, 23, 6, 25, 17, Color("#DCE6EE"))
		_fill_rect_px(img, 23, 17, 4, 2, Color("#E85848"))
		_fill_rect_px(img, 23, 19, 4, 2, Color("#FAF4E6"))
	elif pid.begins_with("bug_net"):
		# Diagonal handle + crisp woven cream bug net bag!
		_draw_line_px(img, 6, 26, 17, 15, wood_c); _draw_line_px(img, 7, 26, 18, 15, wood_hi)
		_fill_ellipse(img, 21.0, 11.0, 6.4, 6.2, Color("#F6EFE0"), Color("#FFFDF8"), Color("#DDD2BC"))
		# Net cross-mesh texture inside hoop
		for gx in [17, 20, 23]:
			_draw_line_px(img, gx, 7, gx, 15, Color("#CEC2AA"))
		for gy in [9, 12, 14]:
			_draw_line_px(img, 16, gy, 25, gy, Color("#CEC2AA"))
		# Colored rim collar
		_draw_line_px(img, 15, 13, 19, 17, acc_c); _draw_line_px(img, 16, 12, 20, 16, acc_c)
	elif pid.begins_with("camp_axe"):
		# Diagonal handle + unmistakable curved axe blade!
		_draw_line_px(img, 7, 26, 20, 11, wood_c); _draw_line_px(img, 8, 26, 21, 11, wood_hi)
		_draw_line_px(img, 9, 26, 22, 11, wood_c)
		# Axe blade on upper-left/right head
		_fill_ellipse(img, 18.0, 10.0, 4.8, 3.8, metal_c, metal_hi, Color("#6C7480"))
		_fill_rect_px(img, 20, 6, 5, 8, metal_c)
		_draw_line_px(img, 25, 6, 26, 13, metal_hi)
		_fill_rect_px(img, 17, 12, 4, 2, acc_c)
	elif pid.begins_with("shovel"):
		# D-grip top-left -> diagonal shaft -> pointed spade blade bottom-right!
		_fill_rect_px(img, 6, 6, 5, 2, acc_c); _fill_rect_px(img, 6, 6, 2, 5, acc_c); _fill_rect_px(img, 9, 6, 2, 5, acc_c)
		_draw_line_px(img, 9, 10, 19, 20, wood_c); _draw_line_px(img, 10, 10, 20, 20, wood_hi)
		# Pointed metallic spade scoop
		_fill_ellipse(img, 22.5, 23.0, 4.6, 4.2, metal_c, metal_hi, Color("#6A7482"))
		_draw_line_px(img, 25, 25, 27, 27, metal_hi)
	elif pid.begins_with("watering_can"):
		var body_c := Color("#F4C84E") if is_gold else _paint_color_for_variant(paint_ramp, Color("#68B4D6") if not is_flimsy else Color("#C89B62"))
		var body_hi := _safe_col(body_c.lightened(0.24))
		# Curved rear handle
		_draw_line_px(img, 6, 15, 6, 22, body_c); _draw_line_px(img, 6, 15, 11, 14, body_hi); _draw_line_px(img, 6, 22, 11, 22, body_c)
		# Canister body
		_fill_rect_px(img, 10, 14, 11, 11, body_c)
		_fill_rect_px(img, 11, 14, 9, 3, body_hi)
		_fill_rect_px(img, 11, 11, 8, 3, _safe_col(body_c.darkened(0.18)))
		# Long spout + sprinkler rose head!
		_draw_line_px(img, 20, 21, 27, 13, body_c); _draw_line_px(img, 20, 20, 26, 12, body_hi)
		_fill_ellipse(img, 27.0, 11.5, 2.5, 2.5, metal_c, metal_hi, body_c)
	elif pid.begins_with("slingshot"):
		# Classic Y-fork wooden/golden slingshot + elastic band!
		_fill_rect_px(img, 14, 17, 4, 10, wood_c); _fill_rect_px(img, 15, 17, 2, 10, wood_hi)
		_draw_line_px(img, 14, 17, 9, 9, wood_c); _draw_line_px(img, 15, 17, 10, 9, wood_hi)
		_draw_line_px(img, 17, 17, 22, 9, wood_c); _draw_line_px(img, 16, 17, 21, 9, wood_hi)
		_draw_line_px(img, 9, 10, 15, 14, acc_c); _draw_line_px(img, 22, 10, 16, 14, acc_c)
		_fill_rect_px(img, 14, 13, 4, 3, Color("#5E3E2E"))
	elif pid == "vault_pole":
		_draw_line_px(img, 6, 26, 25, 5, Color("#8EC474")); _draw_line_px(img, 7, 26, 26, 5, Color("#B4DC94"))
		for ni in [9, 14, 19, 23]:
			_fill_rect_px(img, ni, 30 - ni, 3, 2, Color("#6A9A56"))
	elif pid == "ladder":
		_draw_line_px(img, 10, 5, 10, 26, wood_c); _draw_line_px(img, 11, 5, 11, 26, wood_hi)
		_draw_line_px(img, 20, 5, 20, 26, wood_c); _draw_line_px(img, 21, 5, 21, 26, wood_hi)
		for ry in [8, 13, 18, 23]:
			_fill_rect_px(img, 11, ry, 10, 2, wood_hi)
	elif pid == "star_wand":
		_draw_line_px(img, 7, 25, 19, 13, Color("#B87A46")); _draw_line_px(img, 8, 25, 20, 13, Color("#DFAA66"))
		_fill_ellipse(img, 21.5, 10.5, 4.5, 4.5, Color("#F8D466"), Color("#FFF8C8"), Color("#E0A838"))
		_fill_rect_px(img, 20, 4, 3, 13, Color("#F8D466"))
		_fill_rect_px(img, 15, 9, 13, 3, Color("#F8D466"))
		_fill_rect_px(img, 20, 9, 3, 3, Color("#FFFDF4"))
	elif pid == "spring_lantern_hand":
		# Iconic Chinese Red-Gold Palace Lantern hanging from angled walnut handle w/ glowing warm core & tassel!
		_draw_line_px(img, 5, 23, 19, 6, Color("#7A4E32")); _draw_line_px(img, 6, 23, 20, 6, Color("#9C6846"))
		_draw_line_px(img, 19, 7, 19, 10, Color("#F4C84E"))
		# Gold top cap
		_fill_rect_px(img, 15, 10, 9, 2, Color("#F8D466"))
		# Crimson glowing palace lantern body w/ bright warm gold lantern core!
		_fill_ellipse(img, 19.5, 16.5, 6.2, 5.2, Color("#E5483E"), Color("#FF7456"), Color("#C43630"))
		_fill_ellipse(img, 19.5, 16.5, 3.0, 3.4, Color("#FFD468"), Color("#FFF6C4"), Color("#FFA448"))
		# Gold ribs & bottom cap + silk tassel
		_draw_line_px(img, 16, 12, 16, 21, Color("#F4C84E"))
		_draw_line_px(img, 23, 12, 23, 21, Color("#F4C84E"))
		_fill_rect_px(img, 15, 21, 9, 2, Color("#F8D466"))
		_fill_rect_px(img, 18, 23, 3, 5, Color("#F2C44E"))
		_put_px(img, 17, 27, Color("#E5483E")); _put_px(img, 21, 27, Color("#E5483E"))
	elif pid == "glow_lightstick":
		# Sleek glowing NYE/concert neon baton!
		_draw_line_px(img, 9, 26, 14, 20, Color("#5A443C")); _draw_line_px(img, 10, 26, 15, 20, Color("#7A5E52"))
		_fill_rect_px(img, 13, 18, 4, 3, Color("#F8D466"))
		for li in range(12):
			var bx := 15 + int(round(float(li) * 0.72))
			var by := 18 - li
			_fill_rect_px(img, bx, by, 4, 3, Color("#88E8A8"))
			_fill_rect_px(img, bx + 1, by, 2, 2, Color("#EEFFE8"))
		_fill_rect_px(img, 22, 6, 3, 2, Color("#FFFDF6"))
	elif pid == "pinwheel":
		_draw_line_px(img, 15, 15, 15, 27, wood_c); _draw_line_px(img, 16, 15, 16, 27, wood_hi)
		_fill_ellipse(img, 11.0, 10.0, 4.2, 3.2, Color("#E8745E"), Color("#FFA48E"), Color("#C85644"))
		_fill_ellipse(img, 20.0, 10.0, 3.2, 4.2, Color("#88D49A"), Color("#B4F0C2"), Color("#60AE74"))
		_fill_ellipse(img, 20.0, 18.0, 4.2, 3.2, Color("#F8D466"), Color("#FFF0A6"), Color("#D8AE42"))
		_fill_ellipse(img, 11.0, 18.0, 3.2, 4.2, Color("#8AC4E8"), Color("#B6E2FA"), Color("#6098C4"))
		_fill_rect_px(img, 14, 13, 4, 4, Color("#FAF4E6"))
	elif pid == "uchiwa_fan":
		_fill_rect_px(img, 15, 20, 2, 7, wood_c)
		_fill_ellipse(img, 16.0, 13.0, 8.6, 7.4, Color("#86D298"), Color("#B4ECC0"), Color("#62AC76"))
		_fill_ellipse(img, 16.0, 13.5, 4.5, 3.8, Color("#FAF4E6"), Color("#FFFFFF"), Color("#E6DEC8"))
		_fill_rect_px(img, 15, 12, 2, 3, Color("#E8745E"))
	elif pid == "gift_sack":
		_fill_ellipse(img, 16.0, 19.0, 8.2, 7.6, Color("#D8524A"), Color("#F0766C"), Color("#B03C36"))
		_fill_rect_px(img, 11, 11, 10, 3, Color("#F8D466"))
		_fill_ellipse(img, 16.0, 9.0, 6.2, 3.2, Color("#FAF4E6"), Color("#FFFFFF"), Color("#E4DAC6"))
	elif pid == "caught_fish_gold":
		return render_fish_image("fish_koi", {"color": "#F2B644", "accent": "#E5563E"}, "gold", {}, 32)
	elif pid == "caught_fish_coral":
		return render_fish_image("fish_red_snapper", {"color": "#E56B58", "accent": "#FAF0DC"}, "normal", {}, 32)
	elif pid == "caught_fish_teal":
		return render_fish_image("fish_bluegill", {"color": "#5EA6B6", "accent": "#9ED4DC"}, "normal", {}, 32)
	return _apply_warm_outline(img)


static func render_wearable_image(item_id: String, idef: Dictionary, variant_override: String = "") -> Image:
	var img := Image.create(SPRITE_PX, SPRITE_PX, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.0, 0.0, 0.0, 0.0))
	var main_c := _safe_col(Color.html(String(idef.get("color", "#E5816E"))))
	var v_col := _paint_color_for_variant(variant_override, main_c)
	var hi_c := _safe_col(v_col.lightened(0.24))
	var dark_c := _safe_col(v_col.darkened(0.22))

	if item_id == "hat_lion_dance_hood":
		_fill_ellipse(img, 16.0, 16.5, 9.2, 7.8, Color("#DE483E"), Color("#F46E62"), Color("#FAF0DC"))
		_fill_rect_px(img, 8, 20, 16, 4, Color("#FAF2E2"))
		_fill_rect_px(img, 13, 8, 6, 4, Color("#F8D466"))
		_fill_rect_px(img, 9, 13, 4, 4, Color("#FFFDF6")); _fill_rect_px(img, 10, 14, 2, 2, EYE_DARK)
		_fill_rect_px(img, 19, 13, 4, 4, Color("#FFFDF6")); _fill_rect_px(img, 20, 14, 2, 2, EYE_DARK)
		_fill_rect_px(img, 14, 17, 4, 3, Color("#60B276"))
	elif item_id == "hat_nye_silk_top":
		_fill_rect_px(img, 9, 8, 14, 13, Color("#48548C"))
		_fill_rect_px(img, 11, 8, 4, 12, Color("#6270B0"))
		_fill_rect_px(img, 9, 18, 14, 3, Color("#F8D466"))
		_fill_rect_px(img, 5, 21, 22, 3, Color("#3A4474"))
		_fill_rect_px(img, 15, 11, 2, 2, Color("#FFF4B8"))
	elif item_id == "hat_bopper_star" or item_id == "hat_bopper_heart":
		var glow_c := Color("#F8D466") if item_id == "hat_bopper_star" else Color("#F48AA8")
		# Curved headband arc
		for bx in range(8, 25):
			var by := 19 + int(round(pow(float(bx - 16) / 8.0, 2.0) * 5.0))
			_fill_rect_px(img, bx, by, 1, 2, Color("#5E4438"))
		_draw_line_px(img, 12, 19, 10, 12, Color("#B4A898"))
		_draw_line_px(img, 20, 19, 22, 12, Color("#B4A898"))
		_fill_ellipse(img, 10.0, 10.0, 3.6, 3.6, glow_c, Color("#FFF8D4"), glow_c)
		_fill_ellipse(img, 22.0, 10.0, 3.6, 3.6, glow_c, Color("#FFF8D4"), glow_c)
	elif item_id.begins_with("wetsuit_"):
		var is_leaf := (item_id == "wetsuit_leaf")
		var base_w := Color("#469676") if is_leaf else Color("#4C82B8")
		_fill_rect_px(img, 10, 8, 12, 15, base_w)
		_fill_rect_px(img, 6, 9, 4, 6, base_w); _fill_rect_px(img, 22, 9, 4, 6, base_w)
		_fill_rect_px(img, 10, 22, 5, 5, base_w); _fill_rect_px(img, 17, 22, 5, 5, base_w)
		if is_leaf:
			_fill_ellipse(img, 15.0, 15.0, 3.4, 2.4, Color("#8FD6A0"), Color("#C0F4CA"), Color("#5EA876"))
		else:
			for sy in [10, 14, 18]:
				_fill_rect_px(img, 10, sy, 12, 2, Color("#FAF4E6"))
	elif item_id.begins_with("shoes_") or String(idef.get("wearable_slot", idef.get("slot", ""))) == "shoes":
		# 32x32 暖调双只鞋靴立绘（左后右前微错位陈列）
		var sole_c := Color("#FAF4E6") if item_id == "shoes_canvas" else dark_c
		_fill_rect_px(img, 6, 13, 8, 8, dark_c)
		_fill_rect_px(img, 6, 18, 11, 4, v_col)
		_fill_rect_px(img, 6, 22, 11, 2, sole_c)
		_fill_rect_px(img, 14, 14, 8, 8, v_col)
		_fill_rect_px(img, 15, 13, 6, 2, Color("#FAF4E6"))
		_fill_rect_px(img, 14, 19, 12, 4, hi_c)
		_fill_rect_px(img, 14, 23, 12, 2, sole_c)
	elif String(idef.get("wearable_slot", idef.get("slot", ""))) == "bottom" or item_id.begins_with("skirt_") or item_id.begins_with("pants_"):
		if item_id.begins_with("skirt_"):
			_fill_rect_px(img, 10, 10, 12, 3, dark_c)
			_fill_rect_px(img, 8, 13, 16, 8, v_col)
			for px_s in [11, 15, 19]:
				_fill_rect_px(img, px_s, 13, 2, 8, hi_c)
		else:
			var leg_h := 12 if "long" in item_id else 7
			_fill_rect_px(img, 9, 10, 14, 4, dark_c)
			_fill_rect_px(img, 9, 14, 6, leg_h, v_col)
			_fill_rect_px(img, 17, 14, 6, leg_h, v_col)
	elif item_id.begins_with("hat_") or String(idef.get("wearable_slot", idef.get("slot", ""))) == "hat":
		_fill_ellipse(img, 16.0, 15.0, 7.5, 6.2, v_col, hi_c, dark_c)
		_fill_rect_px(img, 6, 19, 20, 3, dark_c)
		_fill_rect_px(img, 9, 17, 14, 2, Color("#FAF0DC"))
	else:
		# Cozy 2D pixel top / dress / jacket!
		var is_dress := (String(idef.get("slot", "")) == "dress" or "dress" in item_id or "robe" in item_id)
		var h_body := 17 if is_dress else 13
		_fill_rect_px(img, 9, 8, 14, h_body, v_col)
		_fill_rect_px(img, 5, 9, 5, 6, v_col); _fill_rect_px(img, 22, 9, 5, 6, v_col)
		_fill_rect_px(img, 13, 8, 6, 3, Color("#FAF4E6"))
		_fill_rect_px(img, 10, 8 + h_body - 2, 12, 2, dark_c)
		if is_dress:
			_fill_rect_px(img, 7, 19, 18, 6, v_col)
			_fill_rect_px(img, 7, 23, 18, 2, hi_c)
	return _apply_warm_outline(img)


static func build_critter_texture(
	item_id: String,
	db: IsleContentDBScript,
	variant_override: String = "",
	item_meta: Dictionary = {},
	flap_frame: int = 0
) -> ImageTexture:
	var v_norm := variant_override.strip_edges().to_lower()
	if v_norm.is_empty() or v_norm == "default":
		v_norm = String(item_meta.get("pattern_variant", "normal")).strip_edges().to_lower()
	var cs_i := int(round(float(item_meta.get("color_shift", 0.0)) * 10000.0))
	var bs_i := int(round(clampf(float(item_meta.get("body_scale_ratio", 1.0)), 0.86, 1.14) * 10000.0))
	var fs_i := int(round(clampf(float(item_meta.get("fin_scale_ratio", 1.0)), 0.86, 1.18) * 10000.0))
	var key := "%s|%s|%d|%d|%d|%d" % [item_id, v_norm, cs_i, bs_i, fs_i, flap_frame]
	if _tex_cache.has(key):
		return _tex_cache[key] as ImageTexture
	var cat := db.get_item_category(item_id) if db != null else ""
	var idef := db.get_item(item_id) if (db != null and db.has_item(item_id)) else {}
	var img: Image
	if cat == "fish" or item_id.begins_with("fish_"):
		img = render_fish_image(item_id, db.get_fish(item_id) if db != null else {}, v_norm, item_meta)
	elif cat == "bug" or item_id.begins_with("bug_"):
		img = render_bug_image(item_id, db.get_bug(item_id) if db != null else {}, flap_frame)
	elif cat == "sea" or item_id.begins_with("sea_"):
		img = render_sea_image(item_id, db.get_sea_creature(item_id) if db != null else {})
	elif item_id.begins_with("ambient_songbird") or item_id == "ambient_calico_cat" or item_id == "ambient_sea_otter":
		img = render_ambient_fauna_image(item_id, flap_frame, 32)
	elif cat == "tool" or item_id.begins_with("tool_") or item_id in ["item_spring_lantern_hand", "item_glow_lightstick", "toy_pinwheel", "toy_uchiwa_fan", "item_magic_gift_sack"]:
		var pid := String(idef.get("prop_id", "")).strip_edges().to_lower()
		if pid.is_empty():
			match item_id:
				"tool_flimsy_rod": pid = "fishing_rod_flimsy"
				"tool_rod", "tool_fishing_rod": pid = "fishing_rod"
				"tool_golden_rod": pid = "fishing_rod_golden"
				"tool_flimsy_net": pid = "bug_net_flimsy"
				"tool_net": pid = "bug_net"
				"tool_golden_net": pid = "bug_net_golden"
				"tool_flimsy_axe": pid = "camp_axe_flimsy"
				"tool_stone_axe": pid = "camp_axe_stone"
				"tool_iron_axe": pid = "camp_axe_iron"
				"tool_golden_axe": pid = "camp_axe_golden"
				"tool_flimsy_shovel": pid = "shovel_flimsy"
				"tool_shovel": pid = "shovel"
				"tool_golden_shovel": pid = "shovel_golden"
				"tool_flimsy_watering_can": pid = "watering_can_flimsy"
				"tool_watering_can": pid = "watering_can"
				"tool_golden_watering_can": pid = "watering_can_golden"
				"tool_slingshot": pid = "slingshot"
				"tool_golden_slingshot": pid = "slingshot_golden"
				"tool_vault_pole": pid = "vault_pole"
				"tool_ladder": pid = "ladder"
				"tool_star_wand": pid = "star_wand"
				"item_spring_lantern_hand": pid = "spring_lantern_hand"
				"item_glow_lightstick": pid = "glow_lightstick"
				"toy_pinwheel": pid = "pinwheel"
				"toy_uchiwa_fan": pid = "uchiwa_fan"
				"item_magic_gift_sack": pid = "gift_sack"
		img = render_handheld_tool_image(pid, variant_override)
	else:
		img = render_wearable_image(item_id, idef, variant_override)
	var tex := ImageTexture.create_from_image(img)
	_tex_cache[key] = tex
	return tex


static func build_2d_handheld_node(prop_id: String, paint_ramp: String = "", hand_side: int = 1) -> Node3D:
	## Always-2D, always-camera-facing pixel-art handheld tool / festival lantern / lightstick!
	## Uses exact ValleyResidentActor resident_sprite3d.gdshader & attaches live OmniLight3D on glowing props!
	var clean_id := prop_id.strip_edges().to_lower()
	var key := "prop2d|%s|%s" % [clean_id, paint_ramp.strip_edges().to_lower()]
	var tex: ImageTexture
	if _tex_cache.has(key):
		tex = _tex_cache[key] as ImageTexture
	else:
		tex = ImageTexture.create_from_image(render_handheld_tool_image(clean_id, paint_ramp))
		_tex_cache[key] = tex

	var root := Node3D.new()
	root.name = "Handheld2D_" + clean_id
	root.set_meta("prop_id", clean_id)
	root.set_meta("hand_side", -1 if hand_side < 0 else 1)
	root.set_meta("prop_2d_billboard", true)
	root.set_meta("critter_2d_billboard", true)

	var sh := _get_sprite_shader()
	var mat := ShaderMaterial.new()
	if sh != null:
		mat.shader = sh
		mat.set_shader_parameter("sprite_tex", tex)
		var is_glow := clean_id in ["spring_lantern_hand", "glow_lightstick", "star_wand"]
		mat.set_shader_parameter("night_ambient_floor", Color(1.25, 1.15, 1.0) if is_glow else Color(0.96, 0.96, 0.98))
	# Exact 2.0m x 2.0m QuadMesh (32px / 16px_per_m) at 1:1 scale so resident_sprite3d.gdshader integer pixel snap has ZERO mixels!
	var qm := QuadMesh.new()
	qm.size = Vector2(float(SPRITE_PX) / PIXELS_PER_METER, float(SPRITE_PX) / PIXELS_PER_METER)
	qm.center_offset = Vector3(0.0, float(SPRITE_PX) / (PIXELS_PER_METER * 2.0), 0.0)
	var mi := MeshInstance3D.new()
	mi.name = "PropSpriteMesh"
	mi.mesh = qm
	mi.scale = Vector3.ONE
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	root.add_child(mi)
	root.set_meta("sprite_mi", mi)
	root.set_meta("sprite_mat", mat)

	if clean_id.begins_with("fishing_rod"):
		var rod_tip := Node3D.new()
		rod_tip.name = "RodTipAnchor"
		rod_tip.position = Vector3(0.42, 1.56, 0.04)
		root.add_child(rod_tip)
	if clean_id == "spring_lantern_hand":
		var omni := OmniLight3D.new()
		omni.name = "LanternGlowLight"
		omni.light_color = Color("#FF9458")
		omni.light_energy = 1.60
		omni.omni_range = 6.2
		omni.omni_attenuation = 1.40
		omni.position = Vector3(0.18, 0.68, 0.24)
		root.add_child(omni)
		root.set_meta("emissive_glow", true)
	elif clean_id == "glow_lightstick":
		var omni2 := OmniLight3D.new()
		omni2.name = "LightstickGlowLight"
		omni2.light_color = Color("#9CF2C4")
		omni2.light_energy = 1.30
		omni2.omni_range = 5.0
		omni2.omni_attenuation = 1.42
		omni2.position = Vector3(0.14, 0.78, 0.20)
		root.add_child(omni2)
		root.set_meta("emissive_glow", true)
	return root


static func _build_world_critter_images(
	item_id: String,
	db: IsleContentDBScript,
	variant_override: String,
	item_meta: Dictionary,
	is_animated: bool
) -> Array[Image]:
	var cat := db.get_item_category(item_id) if db != null else ""
	var px := get_preferred_canvas_px(item_id, db, true)
	var v_norm := variant_override.strip_edges().to_lower()
	if v_norm.is_empty() or v_norm == "default":
		v_norm = String(item_meta.get("pattern_variant", "normal")).strip_edges().to_lower()

	var gen_frame := func(fi: int) -> Image:
		if cat == "fish" or item_id.begins_with("fish_"):
			return render_fish_image(item_id, db.get_fish(item_id) if db != null else {}, v_norm, item_meta, px)
		if cat == "bug" or item_id.begins_with("bug_"):
			return render_bug_image(item_id, db.get_bug(item_id) if db != null else {}, fi, px)
		if cat == "sea" or item_id.begins_with("sea_"):
			return render_sea_image(item_id, db.get_sea_creature(item_id) if db != null else {}, px)
		if item_id.begins_with("ambient_"):
			return render_ambient_fauna_image(item_id, fi, px)
		return build_critter_texture(item_id, db, variant_override, item_meta, fi).get_image()

	var im0: Image = gen_frame.call(0) as Image
	if is_animated:
		var im1: Image = gen_frame.call(1) as Image
		return Px.crop_pair_bottom_anchored(im0, im1, 1, 1, 0)
	return [Px.crop_bottom_anchored(im0, 1, 1, 0)]


static func build_world_billboard_node(
	item_id: String,
	db: IsleContentDBScript,
	variant_override: String = "",
	item_meta: Dictionary = {},
	height_m: float = 1.10,
	cam_pitch_deg: float = -28.5,
	cam_yaw_deg: float = 0.0
) -> Node3D:
	## Always-2D, always-camera-facing pixel-art critter billboard using exact ValleyResidentActor shader!
	## Uses native species-proportioned resolution & bottom-anchored tight crop so:
	##   - Small bugs & birds stay dainty (~20-24px) rather than giant 2m monsters;
	##   - Giant fish (Shark 52px, Oarfish 56px) & Sea Otter (40px) showcase true physical scale;
	##   - QuadMesh size strictly matches texture_px / 16.0 for ZERO mixels in resident_sprite3d.gdshader!
	var _unused_h := height_m
	var root := Node3D.new()
	root.name = "Critter2D_%s" % item_id
	root.set_meta("critter_2d_billboard", true)
	root.set_meta("critter_id", item_id)

	var is_anim_bug := (db != null and db.get_item_category(item_id) == "bug") or item_id.begins_with("bug_")
	var is_songbird := item_id.begins_with("ambient_songbird")
	var is_cat := (item_id == "ambient_calico_cat")
	var is_anim := is_anim_bug or is_songbird or is_cat

	var v_norm := variant_override.strip_edges().to_lower()
	if v_norm.is_empty() or v_norm == "default":
		v_norm = String(item_meta.get("pattern_variant", "normal")).strip_edges().to_lower()
	var cs_i := int(round(float(item_meta.get("color_shift", 0.0)) * 10000.0))
	var bs_i := int(round(clampf(float(item_meta.get("body_scale_ratio", 1.0)), 0.86, 1.14) * 10000.0))
	var fs_i := int(round(clampf(float(item_meta.get("fin_scale_ratio", 1.0)), 0.86, 1.18) * 10000.0))
	var wkey0 := "wbb0|%s|%s|%d|%d|%d" % [item_id, v_norm, cs_i, bs_i, fs_i]
	var wkey1 := "wbb1|%s|%s|%d|%d|%d" % [item_id, v_norm, cs_i, bs_i, fs_i]

	var tex0: ImageTexture
	var tex1: ImageTexture = null
	if _tex_cache.has(wkey0) and (not is_anim or _tex_cache.has(wkey1)):
		tex0 = _tex_cache[wkey0] as ImageTexture
		if is_anim:
			tex1 = _tex_cache[wkey1] as ImageTexture
	else:
		var imgs := _build_world_critter_images(item_id, db, variant_override, item_meta, is_anim)
		tex0 = ImageTexture.create_from_image(imgs[0])
		_tex_cache[wkey0] = tex0
		if is_anim and imgs.size() >= 2:
			tex1 = ImageTexture.create_from_image(imgs[1])
			_tex_cache[wkey1] = tex1

	var sh := _get_sprite_shader()
	var mat := ShaderMaterial.new()
	if sh != null:
		mat.shader = sh
		mat.set_shader_parameter("sprite_tex", tex0)
		mat.set_shader_parameter("night_ambient_floor", Color(0.96, 0.96, 0.98))
	var tw := float(tex0.get_width())
	var th := float(tex0.get_height())
	var qm := QuadMesh.new()
	qm.size = Vector2(tw / PIXELS_PER_METER, th / PIXELS_PER_METER)
	qm.center_offset = Vector3(0.0, th / (PIXELS_PER_METER * 2.0), 0.0)
	var mi := MeshInstance3D.new()
	mi.name = "CritterSpriteMesh"
	mi.mesh = qm
	mi.scale = Vector3.ONE
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	mi.rotation_degrees = Vector3(cam_pitch_deg, cam_yaw_deg, 0.0)
	root.add_child(mi)
	root.set_meta("sprite_mi", mi)
	root.set_meta("sprite_mat", mat)
	if is_anim:
		root.set_meta("tex_frame_0", tex0)
		root.set_meta("tex_frame_1", tex1 if tex1 != null else tex0)
		var mkind := "butterfly"
		if is_songbird:
			mkind = "songbird"
		elif is_cat:
			mkind = "calico_cat"
		elif db != null and db.get_item_category(item_id) == "bug":
			mkind = String(db.get_bug(item_id).get("mesh_kind", "butterfly"))
		elif "skimmer" in item_id.to_lower() or "dragonfly" in item_id.to_lower():
			mkind = "dragonfly"
		root.set_meta("mesh_kind", mkind)
	return root


static func sync_billboard_to_camera(node: Node3D, pitch_deg: float, yaw_deg: float, _extra_roll_deg: float = 0.0) -> void:
	if node == null or not is_instance_valid(node):
		return
	if node.has_meta("sprite_mi"):
		var mi := node.get_meta("sprite_mi") as MeshInstance3D
		if mi != null and is_instance_valid(mi):
			var orig_sc := mi.scale
			# Always enforce 0° Z-roll so resident_sprite3d.gdshader's strict integer pixel snap never breaks!
			var target_b := Basis.from_euler(Vector3(deg_to_rad(pitch_deg), deg_to_rad(yaw_deg), 0.0))
			if mi.is_inside_tree():
				mi.global_basis = target_b
			else:
				# Cancel any detached ancestor rotation (e.g. 45°/90° furniture parent before add_child!)
				var anc_b := Basis.IDENTITY
				var par := mi.get_parent()
				while par is Node3D:
					anc_b = (par as Node3D).basis.orthonormalized() * anc_b
					par = par.get_parent()
				mi.basis = anc_b.inverse() * target_b
			mi.scale = orig_sc
	for ch in node.get_children():
		if ch is Node3D and (ch.has_meta("critter_2d_billboard") or ch.has_meta("prop_2d_billboard") or ch.has_meta("sprite_mi")):
			sync_billboard_to_camera(ch as Node3D, pitch_deg, yaw_deg, 0.0)


static func set_billboard_frame(node: Node3D, frame_idx: int, pitch_deg: float, yaw_deg: float, extra_roll_deg: float = 0.0) -> void:
	if node == null or not is_instance_valid(node):
		return
	var mat := node.get_meta("sprite_mat") as ShaderMaterial if node.has_meta("sprite_mat") else null
	if mat != null:
		var t_key := "tex_frame_1" if (frame_idx % 2 == 1) else "tex_frame_0"
		if node.has_meta(t_key):
			mat.set_shader_parameter("sprite_tex", node.get_meta(t_key))
	sync_billboard_to_camera(node, pitch_deg, yaw_deg, extra_roll_deg)


static func animate_world_bug_2d(node: Node3D, t: float, phase: float, pitch_deg: float, yaw_deg: float) -> void:
	if node == null or not is_instance_valid(node):
		return
	var kind := String(node.get_meta("mesh_kind", "butterfly"))
	var rate := 6.0 if kind == "butterfly" else (12.0 if kind in ["bee", "dragonfly", "firefly"] else (8.5 if kind == "songbird" else (0.85 if kind == "calico_cat" else 2.5)))
	var frame := int(floor((t + phase) * rate)) % 2
	var mat := node.get_meta("sprite_mat") as ShaderMaterial if node.has_meta("sprite_mat") else null
	if mat != null:
		var t_key := "tex_frame_1" if frame == 1 else "tex_frame_0"
		if node.has_meta(t_key):
			mat.set_shader_parameter("sprite_tex", node.get_meta(t_key))
	# Keep Z-roll at 0° so resident_sprite3d.gdshader's abs(quad_up_vs.x) < 0.001 integer pixel snap stays active!
	sync_billboard_to_camera(node, pitch_deg, yaw_deg, 0.0)
