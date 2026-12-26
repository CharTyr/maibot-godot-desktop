extends RefCounted
class_name IsleCritterSpriteForge
## Unified 2D Procedural Pixel-Art Critter Forge for MaiValley.
## Renders crisp 32x32 pixel-art sprites (warm #422A2D 1px outline, zero pure black RGB >= #201618):
##   1. IsleItemThumbBaker (crisp 2D pixel icons for fish, bugs, sea creatures & garments across UI), AND
##   2. Live 2D fish shadows/catches/trophies via resident_sprite3d.gdshader (live bugs, sea creatures,
##      and ambient fauna now render as procedural 3D via IsleCritterBug3D / IsleCritterSea3D).

const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const Px = preload("res://scripts/isle/world/isle_critter_pixel_canvas.gd")
const FishArtScript = preload("res://scripts/isle/world/isle_critter_fish_art.gd")
const BugArtScript = preload("res://scripts/isle/world/isle_critter_bug_art.gd")
const SeaArtScript = preload("res://scripts/isle/world/isle_critter_sea_art.gd")
const FaunaArtScript = preload("res://scripts/isle/world/isle_critter_fauna_art.gd")
const ToolAtlasScript = preload("res://scripts/isle/world/isle_tool_sprite_atlas.gd")
const RESIDENT_SPRITE_SHADER_PATH := "res://shaders/resident_sprite3d.gdshader"

const SPRITE_PX: int = 32
const OUTLINE_INK: Color = Color("#422A2D")
const EYE_DARK: Color = Color("#2C1E22")
const EYE_SHINE: Color = Color("#FFFDF6")
const PIXELS_PER_METER: float = 16.0
const MAX_MORPH_TEX_CACHE: int = 64

static var _tex_cache: Dictionary = {} # static base species / wearables / tools
static var _morph_tex_cache: Dictionary = {} # bounded 64-entry LRU for dynamic fish morphology
static var _morph_lru: Array[String] = []
static var _quad_cache: Dictionary = {} # "w|h" -> QuadMesh
static var _shader_cache: Shader = null


static func clear_caches() -> void:
	_tex_cache.clear()
	_morph_tex_cache.clear()
	_morph_lru.clear()
	_quad_cache.clear()
	Px.clear_cache()


static func _get_cached_tex(key: String, is_morph: bool) -> ImageTexture:
	if is_morph:
		if _morph_tex_cache.has(key):
			var idx := _morph_lru.find(key)
			if idx >= 0:
				_morph_lru.remove_at(idx)
			_morph_lru.append(key)
			return _morph_tex_cache[key] as ImageTexture
		return null
	return _tex_cache.get(key, null) as ImageTexture


static func _put_cached_tex(key: String, tex: ImageTexture, is_morph: bool) -> void:
	if is_morph:
		var idx := _morph_lru.find(key)
		if idx >= 0:
			_morph_lru.remove_at(idx)
		_morph_lru.append(key)
		_morph_tex_cache[key] = tex
		while _morph_lru.size() > MAX_MORPH_TEX_CACHE:
			var old_k: String = _morph_lru.pop_front()
			_morph_tex_cache.erase(old_k)
	else:
		_tex_cache[key] = tex


static func _get_shared_quad(tw: float, th: float) -> QuadMesh:
	var qk := "%d|%d" % [int(round(tw)), int(round(th))]
	if _quad_cache.has(qk):
		return _quad_cache[qk] as QuadMesh
	var qm := QuadMesh.new()
	qm.size = Vector2(tw / PIXELS_PER_METER, th / PIXELS_PER_METER)
	qm.center_offset = Vector3(0.0, th / (PIXELS_PER_METER * 2.0), 0.0)
	_quad_cache[qk] = qm
	return qm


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
	if item_id != "fish_bait" and (cat == "fish" or item_id.begins_with("fish_")):
		var fdef := db.get_fish(item_id) if db != null else {}
		var base_px: int = FishArtScript.preferred_canvas_px(item_id, fdef)
		if for_world and base_px == 32:
			var sh := int(fdef.get("shadow", 2))
			if sh <= 1:
				return 24
			if sh == 2:
				return 28
		return base_px
	if cat == "bug" or item_id.begins_with("bug_"):
		return BugArtScript.preferred_canvas_px(item_id, for_world)
	if cat == "sea" or item_id.begins_with("sea_"):
		var sdef := db.get_sea_creature(item_id) if db != null else {}
		return SeaArtScript.preferred_canvas_px(item_id, sdef)
	if item_id.begins_with("ambient_songbird"):
		return 22 if for_world else 32
	return SPRITE_PX


static func render_fish_image(fish_id: String, fdef: Dictionary, variant_override: String = "", item_meta: Dictionary = {}, px_size: int = 0) -> Image:
	return FishArtScript.render(fish_id, fdef, variant_override, item_meta, px_size)


static func render_bug_image(bug_id: String, bdef: Dictionary, flap_frame: int = 0, px_size: int = 0) -> Image:
	return BugArtScript.render(bug_id, bdef, flap_frame, px_size)


static func render_sea_image(sea_id: String, sdef: Dictionary, px_size: int = 0) -> Image:
	return SeaArtScript.render(sea_id, sdef, px_size)


static func render_ambient_fauna_image(ambient_id: String, flap_frame: int = 0, px_size: int = 32) -> Image:
	return FaunaArtScript.render(ambient_id, flap_frame, px_size)


static func is_critter_item(item_id: String, db: IsleContentDBScript) -> bool:
	if db == null or item_id.is_empty():
		return false
	return db.get_item_category(item_id) in ["fish", "bug", "sea"]


const HANDHELD_2D_PROPS: PackedStringArray = [
	"caught_fish_gold", "caught_fish_coral", "caught_fish_teal",
]


static func is_2d_handheld_prop(prop_id: String) -> bool:
	return HANDHELD_2D_PROPS.has(prop_id.strip_edges().to_lower())


static func is_2d_character_asset(item_id: String, db: IsleContentDBScript) -> bool:
	## True for 2D pixel-art character-adjacent assets always facing the camera:
	##   - Fish (all 32 species + 5 ValleyFishGenerator variants)
	##   - Character clothing, hats, wetsuits & wearable accessories!
	## Handheld tools & festival hand props are true 3D voxel models (IsleVoxelToolForge) matching VoxelActorRig!
	## Non-fish creatures (bugs, sea creatures, songbirds) are procedural 3D models via IsleCritterBug3D / IsleCritterSea3D.
	if item_id.is_empty() or item_id == "fish_bait":
		return false
	if item_id.begins_with("bug_") or item_id.begins_with("sea_") or item_id.begins_with("ambient_songbird"):
		return false
	if item_id.begins_with("tool_") or item_id in ["item_spring_lantern_hand", "item_glow_lightstick", "toy_pinwheel", "toy_uchiwa_fan", "item_magic_gift_sack"]:
		return false
	if item_id.begins_with("fish_"):
		return true
	if item_id.begins_with("hat_") or item_id.begins_with("wetsuit_"):
		return true
	if db != null and db.has_item(item_id):
		var cat := db.get_item_category(item_id)
		if cat in ["fish", "clothing"]:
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
	var pid := prop_id.strip_edges().to_lower()
	if pid == "caught_fish_gold":
		return render_fish_image("fish_koi", {"color": "#F2B644", "accent": "#E5563E"}, "gold", {}, 32)
	if pid == "caught_fish_coral":
		return render_fish_image("fish_red_snapper", {"color": "#E56B58", "accent": "#FAF0DC"}, "normal", {}, 32)
	if pid == "caught_fish_teal":
		return render_fish_image("fish_bluegill", {"color": "#5EA6B6", "accent": "#9ED4DC"}, "normal", {}, 32)
	if ToolAtlasScript.has_tool(pid):
		return ToolAtlasScript.render_tool_32(pid, paint_ramp)
	var img := Image.create(SPRITE_PX, SPRITE_PX, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.2, 0.2, 0.2, 0.0))
	return img


static func render_wearable_image(item_id: String, idef: Dictionary, variant_override: String = "") -> Image:
	var img := Image.create(SPRITE_PX, SPRITE_PX, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.0, 0.0, 0.0, 0.0))
	var col_s := String(idef.get("color", "#E5816E"))
	var main_c := _safe_col(Color.html(col_s) if Color.html_is_valid(col_s) else Color("#E5816E"))
	var v_col := _paint_color_for_variant(variant_override, main_c)
	var hi_c := _safe_col(v_col.lightened(0.24))
	var dark_c := _safe_col(v_col.darkened(0.22))
	var wslot := String(idef.get("wearable_slot", idef.get("slot", ""))).strip_edges().to_lower()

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
	elif wslot == "glasses" or item_id.begins_with("glasses_"):
		# Sculpted round spectacles with warm brass frames & luminous sky-glass lenses
		var frame_c := Color("#D8A648") if v_col == main_c else v_col
		_fill_ellipse(img, 10.5, 16.5, 4.8, 4.4, frame_c, Color("#F6DC84"), Color("#8E6428"))
		_fill_ellipse(img, 21.5, 16.5, 4.8, 4.4, frame_c, Color("#F6DC84"), Color("#8E6428"))
		_fill_ellipse(img, 10.5, 16.5, 3.2, 2.8, Color("#B8E6FA"), Color("#EFFBFF"), Color("#82C2E4"))
		_fill_ellipse(img, 21.5, 16.5, 3.2, 2.8, Color("#B8E6FA"), Color("#EFFBFF"), Color("#82C2E4"))
		_fill_rect_px(img, 14, 15, 4, 2, frame_c)
		_fill_rect_px(img, 5, 15, 2, 2, frame_c)
		_fill_rect_px(img, 25, 15, 2, 2, frame_c)
		_put_px(img, 9, 15, EYE_SHINE); _put_px(img, 20, 15, EYE_SHINE)
	elif wslot == "clip" or item_id.begins_with("pin_"):
		# Cute sculpted hair clip / pin badge (daisy, bow, leaf, star, clover) on a golden hairpin bar
		_fill_rect_px(img, 7, 17, 18, 2, Color("#E8BC52"))
		if "daisy" in item_id:
			for po in [Vector2(0, -4), Vector2(0, 4), Vector2(-4, 0), Vector2(4, 0), Vector2(-3, -3), Vector2(3, -3), Vector2(-3, 3), Vector2(3, 3)]:
				_fill_ellipse(img, 16.0 + po.x, 14.5 + po.y, 2.4, 2.4, Color("#FAF4E6"), EYE_SHINE, Color("#DFD6C4"))
			_fill_ellipse(img, 16.0, 14.5, 2.6, 2.6, Color("#F4C444"), Color("#FFF094"), Color("#C88E28"))
		elif "bow" in item_id:
			_fill_ellipse(img, 11.5, 14.5, 4.2, 3.2, Color("#EA6C7A"), Color("#FAA0AA"), Color("#B64250"))
			_fill_ellipse(img, 20.5, 14.5, 4.2, 3.2, Color("#EA6C7A"), Color("#FAA0AA"), Color("#B64250"))
			_fill_ellipse(img, 16.0, 14.5, 2.4, 2.4, Color("#F8B4BC"), EYE_SHINE, Color("#C65260"))
		elif "leaf" in item_id or "clover" in item_id:
			var lc := Color("#62B45E")
			var lhi := Color("#9AE288")
			var lsh := Color("#3E8040")
			if "clover" in item_id:
				for co in [Vector2(-2.6, -2.4), Vector2(2.6, -2.4), Vector2(-2.6, 2.2), Vector2(2.6, 2.2)]:
					_fill_ellipse(img, 16.0 + co.x, 14.5 + co.y, 2.8, 2.6, lc, lhi, lsh)
			else:
				_fill_ellipse(img, 16.0, 14.2, 6.2, 3.6, lc, lhi, lsh)
				_draw_line_px(img, 11, 14, 21, 14, lhi)
		else:
			# Star clip
			_fill_ellipse(img, 16.0, 14.5, 5.2, 5.2, Color("#F6CC4E"), Color("#FFF6B4"), Color("#C89028"))
			_fill_rect_px(img, 15, 8, 2, 13, Color("#FFF4A8"))
			_fill_rect_px(img, 10, 13, 12, 2, Color("#FFF4A8"))
	elif wslot == "back" or item_id.begins_with("back_"):
		# Distinct silhouettes for backpacks, capes, bows, dragon wings & animal tails
		if "backpack" in item_id:
			_fill_rect_px(img, 9, 9, 14, 16, Color("#B87E4E"))
			_fill_rect_px(img, 10, 9, 12, 5, Color("#D49E68"))
			_fill_rect_px(img, 11, 17, 10, 6, Color("#9C643C"))
			_fill_rect_px(img, 14, 13, 4, 3, Color("#EAC465"))
			_fill_rect_px(img, 12, 7, 8, 2, Color("#7A4C2C"))
		elif "cape" in item_id:
			_fill_rect_px(img, 11, 8, 10, 3, Color("#EAC465"))
			_fill_rect_px(img, 9, 11, 14, 7, Color("#C64E54"))
			_fill_rect_px(img, 7, 18, 18, 7, Color("#A83E46"))
			_fill_rect_px(img, 12, 11, 8, 14, Color("#DC646A"))
		elif "bow" in item_id:
			_fill_ellipse(img, 10.5, 13.0, 4.8, 3.8, Color("#EC7C8E"), Color("#FAB4C0"), Color("#B84C60"))
			_fill_ellipse(img, 21.5, 13.0, 4.8, 3.8, Color("#EC7C8E"), Color("#FAB4C0"), Color("#B84C60"))
			_fill_rect_px(img, 11, 16, 4, 8, Color("#D66478"))
			_fill_rect_px(img, 17, 16, 4, 8, Color("#D66478"))
			_fill_ellipse(img, 16.0, 13.0, 2.8, 2.8, Color("#FAF0DC"), EYE_SHINE, Color("#D8C2B2"))
		elif "dragon" in item_id:
			var wc := Color("#54A28A")
			var whi := Color("#88D4B8")
			var wsh := Color("#366E60")
			_fill_ellipse(img, 9.5, 14.5, 5.2, 6.4, wc, whi, wsh)
			_fill_ellipse(img, 22.5, 14.5, 5.2, 6.4, wc, whi, wsh)
			_fill_rect_px(img, 14, 13, 4, 6, Color("#EAC465"))
			if "set" in item_id:
				_fill_rect_px(img, 14, 19, 4, 6, wc)
		else:
			# Animal tails (cat / wolf / whale)
			var tc := Color("#E2985A") if "cat" in item_id else (Color("#5288B8") if "whale" in item_id else Color("#9C9690"))
			var thi := tc.lightened(0.24)
			var tsh := tc.darkened(0.22)
			if "whale" in item_id:
				_fill_rect_px(img, 14, 14, 4, 10, tc)
				_fill_ellipse(img, 10.5, 12.5, 5.0, 3.2, tc, thi, tsh)
				_fill_ellipse(img, 21.5, 12.5, 5.0, 3.2, tc, thi, tsh)
			else:
				_fill_ellipse(img, 16.0, 19.5, 5.8, 3.6, tc, thi, tsh)
				_fill_ellipse(img, 18.5, 13.5, 3.6, 5.4, tc, thi, tsh)
				_fill_ellipse(img, 20.0, 10.2, 2.8, 2.4, Color("#FAF4E6"), EYE_SHINE, Color("#DFD4BE"))
	elif item_id.begins_with("shoes_") or wslot == "shoes":
		# 32x32 暖调双只鞋靴立绘（左后右前微错位陈列）
		var sole_c := Color("#FAF4E6") if item_id == "shoes_canvas" else dark_c
		_fill_rect_px(img, 6, 13, 8, 8, dark_c)
		_fill_rect_px(img, 6, 18, 11, 4, v_col)
		_fill_rect_px(img, 6, 22, 11, 2, sole_c)
		_fill_rect_px(img, 14, 14, 8, 8, v_col)
		_fill_rect_px(img, 15, 13, 6, 2, Color("#FAF4E6"))
		_fill_rect_px(img, 14, 19, 12, 4, hi_c)
		_fill_rect_px(img, 14, 23, 12, 2, sole_c)
	elif wslot == "bottom" or item_id.begins_with("skirt_") or item_id.begins_with("pants_"):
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
	elif item_id.begins_with("hat_") or wslot == "hat":
		_fill_ellipse(img, 16.0, 15.0, 7.5, 6.2, v_col, hi_c, dark_c)
		_fill_rect_px(img, 6, 19, 20, 3, dark_c)
		_fill_rect_px(img, 9, 17, 14, 2, Color("#FAF0DC"))
	else:
		# Cozy 2D pixel top / dress / jacket!
		var is_dress := (wslot == "dress" or "dress" in item_id or "robe" in item_id)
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
	flap_frame: int = 0,
	cache_result: bool = true
) -> ImageTexture:
	var v_norm := variant_override.strip_edges().to_lower()
	if v_norm.is_empty() or v_norm == "default":
		v_norm = String(item_meta.get("pattern_variant", "normal")).strip_edges().to_lower()
	var cs_i := int(round(float(item_meta.get("color_shift", 0.0)) * 10000.0))
	var bs_i := int(round(clampf(float(item_meta.get("body_scale_ratio", 1.0)), 0.84, 1.18) * 10000.0))
	var fs_i := int(round(clampf(float(item_meta.get("fin_scale_ratio", 1.0)), 0.84, 1.24) * 10000.0))
	var is_morph := (cs_i != 0 or bs_i != 10000 or fs_i != 10000)
	var key := "%s|%s|%d|%d|%d|%d" % [item_id, v_norm, cs_i, bs_i, fs_i, flap_frame]
	var hit := _get_cached_tex(key, is_morph)
	if hit != null:
		return hit
	var cat := db.get_item_category(item_id) if db != null else ""
	var idef := db.get_item(item_id) if (db != null and db.has_item(item_id)) else {}
	var img: Image
	if cat == "fish" or item_id.begins_with("fish_"):
		img = render_fish_image(item_id, db.get_fish(item_id) if db != null else {}, v_norm, item_meta)
	elif cat == "bug" or item_id.begins_with("bug_"):
		img = render_bug_image(item_id, db.get_bug(item_id) if db != null else {}, flap_frame)
	elif cat == "sea" or item_id.begins_with("sea_"):
		img = render_sea_image(item_id, db.get_sea_creature(item_id) if db != null else {})
	elif item_id.begins_with("ambient_songbird") or item_id == "ambient_calico_cat":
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
	if cache_result:
		_put_cached_tex(key, tex, is_morph)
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
	# Exact 2.0m x 2.0m shared QuadMesh (32px / 16px_per_m) at 1:1 scale so resident_sprite3d.gdshader integer pixel snap has ZERO mixels!
	var qm := _get_shared_quad(float(SPRITE_PX), float(SPRITE_PX))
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
	var bs_i := int(round(clampf(float(item_meta.get("body_scale_ratio", 1.0)), 0.84, 1.18) * 10000.0))
	var fs_i := int(round(clampf(float(item_meta.get("fin_scale_ratio", 1.0)), 0.84, 1.24) * 10000.0))
	var is_morph := (cs_i != 0 or bs_i != 10000 or fs_i != 10000)
	var wkey0 := "wbb0|%s|%s|%d|%d|%d" % [item_id, v_norm, cs_i, bs_i, fs_i]
	var wkey1 := "wbb1|%s|%s|%d|%d|%d" % [item_id, v_norm, cs_i, bs_i, fs_i]

	var tex0: ImageTexture = _get_cached_tex(wkey0, is_morph)
	var tex1: ImageTexture = _get_cached_tex(wkey1, is_morph) if is_anim else null
	if tex0 == null or (is_anim and tex1 == null):
		var imgs := _build_world_critter_images(item_id, db, variant_override, item_meta, is_anim)
		tex0 = ImageTexture.create_from_image(imgs[0])
		_put_cached_tex(wkey0, tex0, is_morph)
		if is_anim and imgs.size() >= 2:
			tex1 = ImageTexture.create_from_image(imgs[1])
			_put_cached_tex(wkey1, tex1, is_morph)

	var sh := _get_sprite_shader()
	var mat := ShaderMaterial.new()
	if sh != null:
		mat.shader = sh
		mat.set_shader_parameter("sprite_tex", tex0)
		mat.set_shader_parameter("night_ambient_floor", Color(0.96, 0.96, 0.98))
	var tw := float(tex0.get_width())
	var th := float(tex0.get_height())
	var qm := _get_shared_quad(tw, th)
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


# ==============================================================================
# G5 Multi-Critter Aquariums & Outdoor Koi Basins: 2D Sprite3D Billboards +
# Bounded Lissajous Swimming Paths (Forward+ & gl_compatibility parity!)
# ==============================================================================

const _TANK_FREQ_X: Array[float] = [0.47, 0.39, 0.53, 0.43, 0.59, 0.36]
const _TANK_FREQ_Y: Array[float] = [0.61, 0.73, 0.51, 0.67, 0.44, 0.57]
const _TANK_FREQ_Z: Array[float] = [0.71, 0.58, 0.83, 0.63, 0.76, 0.49]
const _TANK_PHASE_X: Array[float] = [0.00, 1.35, 2.72, 4.08, 5.14, 0.74]
const _TANK_PHASE_Y: Array[float] = [0.62, 2.18, 3.84, 5.02, 1.46, 3.12]
const _TANK_PHASE_Z: Array[float] = [1.57, 3.04, 4.61, 0.88, 2.42, 5.38]


static func _tank_lissajous_params(idx: int) -> Dictionary:
	var n := _TANK_FREQ_X.size()
	var slot := posmod(idx, n)
	var extra_cycle := float(maxi(0, idx) / n)
	return {
		"fx": _TANK_FREQ_X[slot] * (1.0 + extra_cycle * 0.07),
		"fy": _TANK_FREQ_Y[slot] * (1.0 + extra_cycle * 0.05),
		"fz": _TANK_FREQ_Z[slot] * (1.0 + extra_cycle * 0.09),
		"px": _TANK_PHASE_X[slot] + extra_cycle * 1.13,
		"py": _TANK_PHASE_Y[slot] + extra_cycle * 0.89,
		"pz": _TANK_PHASE_Z[slot] + extra_cycle * 1.41,
	}


static func _tank_inner_extents(bounds: AABB) -> Dictionary:
	var center := bounds.get_center()
	var half := bounds.size * 0.5
	var pad_x := minf(0.055, half.x * 0.24)
	var pad_y := minf(0.032, half.y * 0.28)
	var pad_z := minf(0.055, half.z * 0.24)
	var amp := Vector3(
		maxf(0.0, half.x - pad_x),
		maxf(0.0, half.y - pad_y),
		maxf(0.0, half.z - pad_z)
	)
	return {
		"center": center,
		"amp": amp,
		"min_p": center - amp,
		"max_p": center + amp,
	}


static func get_tank_swim_position(t: float, idx: int, bounds: AABB, speed_scale: float = 1.0) -> Vector3:
	## Deterministic bounded 3D Lissajous swimming trajectory inside an aquarium or koi basin.
	if bounds.size.length_squared() < 1e-6:
		return bounds.position
	var p := _tank_lissajous_params(idx)
	var ext := _tank_inner_extents(bounds)
	var center: Vector3 = ext["center"] as Vector3
	var amp: Vector3 = ext["amp"] as Vector3
	var min_p: Vector3 = ext["min_p"] as Vector3
	var max_p: Vector3 = ext["max_p"] as Vector3
	var sp := clampf(speed_scale, 0.15, 2.5)
	var tu := t * sp
	var raw := Vector3(
		center.x + sin(tu * float(p["fx"]) + float(p["px"])) * amp.x,
		center.y + sin(tu * float(p["fy"]) + float(p["py"])) * amp.y,
		center.z + cos(tu * float(p["fz"]) + float(p["pz"])) * amp.z
	)
	return raw.clamp(min_p, max_p)


static func get_tank_swim_velocity(t: float, idx: int, bounds: AABB, speed_scale: float = 1.0) -> Vector3:
	## Analytic velocity tangent for get_tank_swim_position() to drive clean horizontal sprite facing.
	if bounds.size.length_squared() < 1e-6:
		return Vector3.RIGHT
	var p := _tank_lissajous_params(idx)
	var ext := _tank_inner_extents(bounds)
	var amp: Vector3 = ext["amp"] as Vector3
	var sp := clampf(speed_scale, 0.15, 2.5)
	var tu := t * sp
	var fx := float(p["fx"])
	var fy := float(p["fy"])
	var fz := float(p["fz"])
	return Vector3(
		cos(tu * fx + float(p["px"])) * fx * sp * amp.x,
		cos(tu * fy + float(p["py"])) * fy * sp * amp.y,
		-sin(tu * fz + float(p["pz"])) * fz * sp * amp.z
	)


static func get_tank_swim_state(t: float, idx: int, bounds: AABB, speed_scale: float = 1.0) -> Dictionary:
	var pos := get_tank_swim_position(t, idx, bounds, speed_scale)
	var vel := get_tank_swim_velocity(t, idx, bounds, speed_scale)
	var roll := clampf(vel.y * 0.45, -0.14, 0.14)
	return {
		"position": pos,
		"velocity": vel,
		"facing_right": vel.x >= 0.0,
		"bob_roll_rad": roll,
	}


static func _resolve_tank_fish_texture(
	item_id: String,
	db: IsleContentDBScript,
	variant_override: String = "",
	item_meta: Dictionary = {}
) -> ImageTexture:
	var v_norm := variant_override.strip_edges().to_lower()
	if v_norm.is_empty() or v_norm == "default":
		v_norm = String(item_meta.get("pattern_variant", "normal")).strip_edges().to_lower()
	var cs_i := int(round(float(item_meta.get("color_shift", 0.0)) * 10000.0))
	var bs_i := int(round(clampf(float(item_meta.get("body_scale_ratio", 1.0)), 0.84, 1.18) * 10000.0))
	var fs_i := int(round(clampf(float(item_meta.get("fin_scale_ratio", 1.0)), 0.84, 1.24) * 10000.0))
	var is_morph := (cs_i != 0 or bs_i != 10000 or fs_i != 10000)
	var tkey := "tankfish|%s|%s|%d|%d|%d" % [item_id, v_norm, cs_i, bs_i, fs_i]
	var hit := _get_cached_tex(tkey, is_morph)
	if hit != null:
		return hit
	var imgs := _build_world_critter_images(item_id, db, v_norm, item_meta, false)
	var tex := ImageTexture.create_from_image(imgs[0])
	_put_cached_tex(tkey, tex, is_morph)
	return tex


static func build_tank_fish_sprite(
	item_id: String,
	db: IsleContentDBScript,
	bounds: AABB,
	variant_override: String = "",
	item_meta: Dictionary = {},
	idx: int = 0
) -> Sprite3D:
	## Builds a lightweight 2D Sprite3D billboard (direct texture, Forward+ & gl_compatibility parity)
	## scaled cleanly inside a multi-critter aquarium or outdoor koi basin's CritterBounds AABB!
	var tex := _resolve_tank_fish_texture(item_id, db, variant_override, item_meta)
	var sp := Sprite3D.new()
	sp.name = "TankFish_%d_%s" % [idx, item_id]
	sp.texture = tex
	sp.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	sp.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	sp.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	sp.alpha_scissor_threshold = 0.5
	sp.shaded = false
	sp.centered = true
	sp.double_sided = true
	sp.modulate = Color(0.96, 0.98, 1.0, 1.0)
	sp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var tw := maxf(8.0, float(tex.get_width()))
	var th := maxf(8.0, float(tex.get_height()))
	var px_size := 0.014
	if bounds.size.length_squared() > 1e-6:
		var max_w := maxf(0.10, bounds.size.x * 0.36)
		var max_h := maxf(0.08, bounds.size.y * 0.58)
		px_size = clampf(minf(max_w / tw, max_h / th), 0.0045, 0.018)
	sp.pixel_size = px_size

	var speed_scale := 0.82 if ("koi" in item_id or "carp" in item_id) else (1.08 if tw <= 26.0 else 0.94)
	var st := get_tank_swim_state(0.0, idx, bounds, speed_scale)
	sp.position = st["position"] as Vector3
	sp.flip_h = not bool(st["facing_right"])

	sp.set_meta("tank_fish_sprite", true)
	sp.set_meta("critter_id", item_id)
	sp.set_meta("swim_idx", idx)
	sp.set_meta("swim_bounds", bounds)
	sp.set_meta("swim_speed", speed_scale)
	return sp


static func update_tank_fish_sprite(
	sprite: Sprite3D,
	t: float,
	idx: int = -1,
	bounds: AABB = AABB(),
	speed_scale: float = -1.0
) -> void:
	## Smoothly advances a tank fish Sprite3D along its bounded Lissajous path with screen-aware flip_h!
	if sprite == null or not is_instance_valid(sprite):
		return
	var use_idx := idx if idx >= 0 else int(sprite.get_meta("swim_idx", 0))
	var use_bounds := bounds if bounds.size.length_squared() > 1e-6 else (sprite.get_meta("swim_bounds", AABB()) as AABB)
	if use_bounds.size.length_squared() < 1e-6:
		return
	var base_speed := float(sprite.get_meta("swim_speed", 0.95))
	var use_speed := speed_scale if speed_scale > 0.0 else base_speed
	var st := get_tank_swim_state(t, use_idx, use_bounds, use_speed)
	sprite.position = st["position"] as Vector3
	var vel := st["velocity"] as Vector3
	var horiz_dir := vel.x
	if sprite.is_inside_tree():
		var vp := sprite.get_viewport()
		var cam := vp.get_camera_3d() if vp != null else null
		var par := sprite.get_parent() as Node3D
		if cam != null and par != null:
			var world_vel := par.global_basis * vel
			horiz_dir = world_vel.dot(cam.global_basis.x)
	if absf(horiz_dir) > 0.012:
		# Default FishArtScript pixel art faces +X (right), so flip_h when swimming left!
		sprite.flip_h = horiz_dir < 0.0
	var wiggle := sin(t * (5.2 * clampf(use_speed, 0.35, 1.8)) + float(use_idx) * 1.9)
	sprite.scale = Vector3(1.0 + wiggle * 0.032, 1.0 - wiggle * 0.022, 1.0)


static func update_tank_fish_group(
	sprites: Array,
	t: float,
	bounds: AABB = AABB(),
	activity_pct: int = 100
) -> void:
	var act_mult := lerpf(0.45, 1.05, clampf(float(activity_pct) / 100.0, 0.0, 1.0))
	for i in range(sprites.size()):
		var sp := sprites[i] as Sprite3D
		if sp == null or not is_instance_valid(sp):
			continue
		var base_sp := float(sp.get_meta("swim_speed", 0.95))
		update_tank_fish_sprite(sp, t, int(sp.get_meta("swim_idx", i)), bounds, base_sp * act_mult)
