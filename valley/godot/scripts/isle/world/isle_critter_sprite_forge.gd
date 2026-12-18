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


static func _fish_profile_for_id(fish_id: String, fdef: Dictionary) -> Dictionary:
	var prof := String(fdef.get("body_profile", "")).strip_edges().to_lower()
	var fin := String(fdef.get("fin_style", "")).strip_edges().to_lower()
	var pat := String(fdef.get("pattern_type", "")).strip_edges().to_lower()
	if prof.is_empty():
		match fish_id:
			"fish_koi":
				prof = "koi"; fin = "flowing"; pat = "koi_calico"
			"fish_goldfish":
				prof = "goldfish"; fin = "veil"; pat = "shimmer"
			"fish_clownfish":
				prof = "plump"; fin = "rounded"; pat = "clown_bands"
			"fish_red_snapper", "fish_carp", "fish_crucian_carp":
				prof = "broad"; fin = "fan"; pat = "scales"
			"fish_killifish":
				prof = "tiny"; fin = "delicate"; pat = "shimmer"
			"fish_great_white_shark":
				prof = "shark"; fin = "shark"; pat = "countershade"
			"fish_blue_marlin":
				prof = "billfish"; fin = "sail"; pat = "striped"
			"fish_oarfish":
				prof = "oarfish"; fin = "ribbon"; pat = "crest"
			"fish_loach":
				prof = "eel"; fin = "rounded"; pat = "mottled"
			"fish_olive_flounder":
				prof = "flatfish"; fin = "fringe"; pat = "mottled"
			"fish_squid":
				prof = "squid"; fin = "mantle"; pat = "shimmer"
			"fish_sea_butterfly":
				prof = "sea_butterfly"; fin = "wings"; pat = "glow"
			"fish_frog":
				prof = "frog"; fin = "none"; pat = "spotted"
			"fish_crawfish":
				prof = "crawfish"; fin = "pincer"; pat = "banded"
			"fish_yellow_perch":
				prof = "sleek"; fin = "forked"; pat = "tiger_bars"
			"fish_golden_trout", "fish_char", "fish_cherry_salmon":
				prof = "streamlined"; fin = "forked"; pat = "trout_dots"
			"fish_sturgeon", "fish_coelacanth":
				prof = "sturgeon"; fin = "lobed"; pat = "scutes"
			"fish_tuna", "fish_dorado", "fish_arapaima", "fish_stringfish", "fish_salmon":
				prof = "torpedo"; fin = "forked"; pat = "lateral_stripe"
			_:
				prof = "sleek"; fin = "forked"; pat = "shimmer"
	return {"profile": prof, "fin": fin, "pattern": pat}


static func render_fish_image(fish_id: String, fdef: Dictionary, variant_override: String = "", item_meta: Dictionary = {}) -> Image:
	var img := Image.create(SPRITE_PX, SPRITE_PX, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.0, 0.0, 0.0, 0.0))

	var base_c := _safe_col(Color.html(String(fdef.get("color", "#7CA4B4"))))
	var v_key := variant_override.strip_edges().to_lower()
	if v_key.is_empty() or v_key == "default":
		v_key = String(item_meta.get("pattern_variant", "normal")).strip_edges().to_lower()
	var color_shift := float(item_meta.get("color_shift", 0.0))
	if absf(color_shift) > 0.001:
		base_c = _safe_col(Color.from_hsv(fposmod(base_c.h + color_shift, 1.0), clampf(base_c.s, 0.16, 0.86), clampf(base_c.v, 0.28, 0.94)))

	# Authentic ValleyFishGenerator 5-variant palette remaps!
	match v_key:
		"albino":
			base_c = Color("#F4ECE0")
		"melanistic":
			base_c = Color("#42495A")
		"gold":
			base_c = Color("#F0C44A")

	var hi_c := _safe_col(base_c.lightened(0.24))
	var dark_c := _safe_col(base_c.darkened(0.24))
	var belly_c := Color("#FAF0E4") if v_key == "albino" else (Color("#6C768C") if v_key == "melanistic" else (Color("#FFF4CA") if v_key == "gold" else _safe_col(base_c.lightened(0.42))))
	var fin_c := Color("#F4B6BE") if v_key == "albino" else (Color("#586278") if v_key == "melanistic" else (Color("#E69C38") if v_key == "gold" else _safe_col(base_c.lerp(Color("#FAF0D4"), 0.25))))

	var spec := _fish_profile_for_id(fish_id, fdef)
	var prof := String(spec["profile"])
	var pat := String(spec["pattern"])
	var body_sc := clampf(float(item_meta.get("body_scale_ratio", 1.0)), 0.86, 1.14)
	var fin_sc := clampf(float(item_meta.get("fin_scale_ratio", 1.0)), 0.86, 1.18)

	# Fish face RIGHT (+x = nose, -x = tail) for crisp iconic game-atlas readability!
	match prof:
		"frog":
			_fill_ellipse(img, 16.0, 19.0, 8.5, 6.5, base_c, hi_c, Color("#EAE4B8"))
			_fill_ellipse(img, 12.0, 12.0, 3.0, 2.8, base_c, hi_c, base_c)
			_fill_ellipse(img, 20.0, 12.0, 3.0, 2.8, base_c, hi_c, base_c)
			_fill_rect_px(img, 8, 22, 4, 4, dark_c)
			_fill_rect_px(img, 20, 22, 4, 4, dark_c)
			_fill_rect_px(img, 11, 11, 2, 2, EYE_DARK); _put_px(img, 11, 11, EYE_SHINE)
			_fill_rect_px(img, 19, 11, 2, 2, EYE_DARK); _put_px(img, 19, 11, EYE_SHINE)
			_draw_line_px(img, 13, 18, 19, 18, dark_c)
		"crawfish":
			_fill_ellipse(img, 17.0, 16.5, 7.5, 4.2, base_c, hi_c, belly_c)
			_fill_rect_px(img, 7, 14, 5, 5, dark_c)
			_fill_rect_px(img, 4, 12, 4, 3, fin_c); _fill_rect_px(img, 4, 18, 4, 3, fin_c)
			# Twin raised pincers
			_draw_line_px(img, 22, 14, 27, 10, base_c); _fill_rect_px(img, 26, 8, 3, 3, hi_c)
			_draw_line_px(img, 22, 18, 27, 22, base_c); _fill_rect_px(img, 26, 21, 3, 3, hi_c)
			_draw_line_px(img, 23, 13, 28, 7, dark_c)
			_put_px(img, 22, 15, EYE_DARK); _put_px(img, 22, 14, EYE_SHINE)
		"squid":
			# Pointed mantle on left/top + trailing tentacles to bottom-right
			_fill_ellipse(img, 12.5, 13.5, 7.8, 5.2, base_c, hi_c, belly_c)
			for i_f in range(4):
				_draw_line_px(img, 5 + i_f, 10 - i_f / 2, 8 + i_f, 13, fin_c)
				_draw_line_px(img, 5 + i_f, 17 + i_f / 2, 8 + i_f, 14, fin_c)
			for ti in range(5):
				var ty := 11 + ti * 2
				_draw_line_px(img, 19, ty, 27 - (ti % 2) * 2, ty + (ti - 2), fin_c)
			_fill_rect_px(img, 17, 12, 2, 2, EYE_DARK); _put_px(img, 17, 12, EYE_SHINE)
		"sea_butterfly":
			_fill_ellipse(img, 16.0, 17.0, 4.2, 8.2, base_c, hi_c, belly_c)
			_fill_ellipse(img, 16.0, 15.0, 2.0, 3.0, Color("#F28894"), Color("#FFAAB4"), Color("#D86878"))
			_fill_ellipse(img, 9.0, 14.0, 5.2, 3.2, hi_c, Color("#E4F6FF"), base_c)
			_fill_ellipse(img, 23.0, 14.0, 5.2, 3.2, hi_c, Color("#E4F6FF"), base_c)
			_put_px(img, 14, 9, hi_c); _put_px(img, 18, 9, hi_c)
		"oarfish":
			# Sinuous silver ribbon + blazing vermilion dorsal crest!
			for x_o in range(4, 27):
				var wy := 16.5 + sin(float(x_o) * 0.42) * 3.4
				var yi := int(round(wy))
				_fill_rect_px(img, x_o, yi - 2, 1, 5, Color("#E4ECF2") if v_key == "normal" else base_c)
				_put_px(img, x_o, yi - 3, Color("#E65448") if v_key == "normal" else fin_c)
				if x_o % 4 == 0:
					_put_px(img, x_o, yi - 4, Color("#F06858") if v_key == "normal" else fin_c)
			# Crown plumes at head
			_draw_line_px(img, 24, 13, 27, 8, Color("#E65448"))
			_draw_line_px(img, 25, 14, 28, 10, Color("#F27864"))
			_fill_rect_px(img, 24, 15, 2, 2, EYE_DARK); _put_px(img, 24, 15, EYE_SHINE)
		"flatfish":
			_fill_ellipse(img, 16.5, 16.0, 10.0, 7.8, base_c, hi_c, dark_c)
			_fill_rect_px(img, 4, 13, 4, 6, fin_c)
			for sp in [[12, 13], [16, 12], [19, 17], [14, 19], [10, 17], [21, 14]]:
				_fill_rect_px(img, int(sp[0]), int(sp[1]), 2, 2, dark_c)
			_fill_rect_px(img, 22, 13, 2, 2, EYE_DARK); _put_px(img, 22, 13, EYE_SHINE)
			_put_px(img, 21, 16, EYE_DARK)
		"shark":
			# Iconic Great White Shark: tall dorsal fin, asymmetric crescent tail, gill slits, pale belly!
			_fill_ellipse(img, 17.5, 16.5, 9.5, 4.8, base_c, hi_c, Color("#EDF2F5"))
			# Tall triangular dorsal fin
			for dy_s in range(6):
				_fill_rect_px(img, 14 + dy_s / 2, 7 + dy_s, 5 - dy_s / 2, 1, dark_c if dy_s < 2 else base_c)
			# Asymmetric shark caudal tail
			_draw_line_px(img, 8, 16, 3, 9, dark_c); _draw_line_px(img, 9, 16, 4, 10, base_c)
			_draw_line_px(img, 8, 16, 4, 21, base_c); _draw_line_px(img, 9, 16, 5, 20, belly_c)
			# Pectoral fin + gills
			_draw_line_px(img, 17, 20, 13, 24, dark_c); _draw_line_px(img, 18, 20, 14, 24, base_c)
			for gx in [19, 20, 21]:
				_draw_line_px(img, gx, 15, gx, 18, dark_c)
			_fill_rect_px(img, 23, 14, 2, 2, EYE_DARK); _put_px(img, 23, 14, EYE_SHINE)
			_draw_line_px(img, 23, 19, 26, 18, dark_c)
		"billfish":
			# Blue Marlin: sleek torpedo + tall sweeping sail dorsal + long sharp sword bill!
			_fill_ellipse(img, 15.0, 17.5, 8.2, 3.6, base_c, hi_c, belly_c)
			_draw_line_px(img, 22, 16, 29, 15, dark_c); _draw_line_px(img, 22, 17, 28, 16, hi_c)
			# Tall sailfin
			for sx_b in range(9, 21):
				var sh_b := 6 if sx_b > 13 else (sx_b - 7)
				_draw_line_px(img, sx_b, 14, sx_b, maxi(7, 14 - sh_b), fin_c if sx_b % 2 == 0 else hi_c)
			# Forked crescent tail
			_draw_line_px(img, 7, 17, 3, 11, dark_c); _draw_line_px(img, 7, 17, 3, 23, dark_c)
			_draw_line_px(img, 8, 17, 4, 12, fin_c); _draw_line_px(img, 8, 17, 4, 22, fin_c)
			_fill_rect_px(img, 20, 15, 2, 2, EYE_DARK); _put_px(img, 20, 15, EYE_SHINE)
		"goldfish":
			# Chubby round goldfish + dramatic sweeping double veil tail!
			var tail_r := int(round(6.0 * fin_sc))
			_fill_ellipse(img, 7.5, 13.0, float(tail_r), 3.6, fin_c, Color("#FFF4E6"), base_c)
			_fill_ellipse(img, 7.5, 19.5, float(tail_r), 3.6, fin_c, base_c, Color("#FFF4E6"))
			_fill_ellipse(img, 18.0, 16.5, 7.5 * body_sc, 6.2 * body_sc, base_c, hi_c, belly_c)
			# High crown dorsal fin
			_fill_ellipse(img, 16.0, 9.5, 4.5, 2.5, fin_c, Color("#FFF4E6"), base_c)
			_fill_ellipse(img, 17.0, 22.5, 3.2, 2.0, fin_c, base_c, Color("#FFF4E6"))
			_fill_rect_px(img, 21, 14, 3, 3, EYE_DARK); _put_px(img, 21, 14, EYE_SHINE)
		"koi":
			# Regal Koi: creamy-white porcelain body with bold crimson-orange & warm ink calico patches!
			var k_body := Color("#FAF2E4") if v_key == "normal" else base_c
			var k_hi := Color("#FFFDF6") if v_key == "normal" else hi_c
			var k_belly := Color("#EFE4D0") if v_key == "normal" else belly_c
			var k_patch := Color("#EE623E") if v_key == "normal" else (Color("#E69C38") if v_key == "gold" else dark_c)
			var k_ink := Color("#4C403E") if v_key == "normal" else hi_c
			# Sweeping flowing tail & dorsal
			_fill_ellipse(img, 6.5, 16.0, 4.5 * fin_sc, 5.8 * fin_sc, k_body, k_hi, k_patch)
			_fill_ellipse(img, 15.5, 10.5, 5.5, 2.4, k_patch, k_hi, k_body)
			_fill_ellipse(img, 17.5, 16.5, 9.0 * body_sc, 5.6 * body_sc, k_body, k_hi, k_belly)
			# Calico koi markings
			_fill_ellipse(img, 21.0, 14.0, 3.0, 2.4, k_patch, k_patch, k_patch)
			_fill_ellipse(img, 14.5, 14.5, 3.4, 2.8, k_patch, k_patch, k_patch)
			_fill_rect_px(img, 17, 16, 3, 2, k_ink)
			_fill_rect_px(img, 12, 17, 2, 2, k_ink)
			# Pectoral fin + cute barbels
			_fill_ellipse(img, 18.0, 21.5, 3.2, 1.8, k_hi, k_hi, k_body)
			_put_px(img, 26, 19, dark_c); _put_px(img, 27, 20, dark_c)
			_fill_rect_px(img, 22, 14, 2, 2, EYE_DARK); _put_px(img, 22, 14, EYE_SHINE)
		"eel":
			for x_e in range(5, 26):
				var wy := 16.5 + sin(float(x_e) * 0.45) * 2.2
				_fill_rect_px(img, x_e, int(round(wy)) - 2, 2, 5, base_c)
				_put_px(img, x_e, int(round(wy)) - 2, hi_c)
				_put_px(img, x_e, int(round(wy)) + 2, belly_c)
				if x_e % 3 == 0:
					_put_px(img, x_e, int(round(wy)), dark_c)
			_fill_rect_px(img, 23, 15, 2, 2, EYE_DARK); _put_px(img, 23, 15, EYE_SHINE)
			_put_px(img, 26, 17, dark_c); _put_px(img, 26, 19, dark_c)
		_:
			# Broad / Plump / Sleek / Streamlined / Torpedo / Tiny / Sturgeon family!
			var rx := 8.8 * body_sc
			var ry := 5.6 * body_sc
			if prof == "broad":
				rx = 8.6 * body_sc; ry = 6.6 * body_sc
			elif prof == "plump":
				rx = 7.8 * body_sc; ry = 5.8 * body_sc
			elif prof == "tiny":
				rx = 6.2 * body_sc; ry = 3.8 * body_sc
			elif prof == "torpedo" or prof == "sturgeon":
				rx = 9.8 * body_sc; ry = 4.6 * body_sc
			elif prof == "sleek" or prof == "streamlined":
				rx = 9.2 * body_sc; ry = 4.8 * body_sc

			# Tail fin (-x)
			var tail_x := int(round(17.5 - rx))
			var th := int(round(ry * 1.05 * fin_sc))
			if String(spec["fin"]) == "forked":
				for dt in range(th + 1):
					_draw_line_px(img, tail_x + 1, 16, maxi(3, tail_x - 4), 16 - dt, fin_c if dt < th else dark_c)
					_draw_line_px(img, tail_x + 1, 16, maxi(3, tail_x - 4), 16 + dt, fin_c if dt < th else dark_c)
				# Carve crisp V notch in tail center
				img.set_pixel(maxi(2, tail_x - 4), 16, Color(0, 0, 0, 0))
				img.set_pixel(maxi(2, tail_x - 3), 16, Color(0, 0, 0, 0))
			else:
				_fill_ellipse(img, float(maxi(5, tail_x - 2)), 16.0, 3.6 * fin_sc, maxf(3.2, ry * 0.9), fin_c, hi_c, dark_c)

			# Dorsal & ventral fins
			var dor_y := int(round(16.0 - ry)) - 1
			_fill_ellipse(img, 16.0, float(maxi(5, dor_y)), rx * 0.56, 2.4 * fin_sc, fin_c, hi_c, dark_c)
			_fill_ellipse(img, 15.5, float(mini(26, int(round(16.0 + ry)) + 1)), rx * 0.34, 1.8 * fin_sc, fin_c, base_c, dark_c)

			# Main sculpted body
			_fill_ellipse(img, 17.5, 16.0, rx, ry, base_c, hi_c, belly_c)

			# Species patterns!
			if pat == "clown_bands":
				for bx in [11, 16, 21]:
					for by in range(int(16.0 - ry), int(16.0 + ry) + 1):
						if img.get_pixel(bx, by).a >= 0.5:
							_put_px(img, bx, by, Color("#FFF8EC"))
							if bx + 1 < SPRITE_PX - 1 and img.get_pixel(bx + 1, by).a >= 0.5:
								_put_px(img, bx + 1, by, Color("#FFF8EC"))
			elif pat == "tiger_bars":
				for bx in [11, 14, 17, 20]:
					for by in range(int(16.0 - ry) + 1, 17):
						if img.get_pixel(bx, by).a >= 0.5:
							_put_px(img, bx, by, dark_c)
			elif pat == "trout_dots":
				for dp in [[12, 14], [15, 13], [18, 14], [14, 16], [17, 16], [20, 15]]:
					_put_px(img, int(dp[0]), int(dp[1]), Color("#E85C54") if fish_id == "fish_char" else dark_c)
			elif pat == "scales":
				for sx_p in [13, 16, 19]:
					_put_px(img, sx_p, 15, hi_c)
					_put_px(img, sx_p - 1, 17, dark_c)
			elif pat == "lateral_stripe":
				_draw_line_px(img, 11, 16, 22, 16, hi_c)
			elif pat == "scutes":
				for sx_s in range(11, 22, 2):
					_put_px(img, sx_s, int(round(16.0 - ry)) + 2, Color("#E4DDD0"))
					_put_px(img, sx_s, 17, hi_c)

			# Spotted rare variant overlay (works on ANY species!)
			if v_key == "spotted":
				for sp_v in [[12, 15], [15, 14], [18, 16], [14, 18], [19, 14]]:
					_fill_rect_px(img, int(sp_v[0]), int(sp_v[1]), 2, 2, Color("#E86A54"))

			# Gill arc + pectoral fin + expressive glossy eye!
			var ex := mini(25, int(round(17.5 + rx * 0.54)))
			var ey := int(round(16.0 - ry * 0.22))
			_draw_line_px(img, ex - 3, ey, ex - 4, ey + 3, dark_c)
			_fill_rect_px(img, ex - 6, ey + 2, 3, 2, fin_c)
			_fill_rect_px(img, ex, ey, 2, 2, EYE_DARK)
			_put_px(img, ex, ey, EYE_SHINE)

	return _apply_warm_outline(img)


static func render_bug_image(bug_id: String, bdef: Dictionary, flap_frame: int = 0) -> Image:
	var img := Image.create(SPRITE_PX, SPRITE_PX, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.0, 0.0, 0.0, 0.0))
	var default_col := "#EED264"
	var default_acc := "#422A2D"
	var default_kind := "butterfly"
	if bdef.is_empty():
		var lid := bug_id.strip_edges().to_lower()
		if "skimmer" in lid or "dragonfly" in lid:
			default_kind = "dragonfly"
			default_col = "#46A8B8" if not lid.ends_with("_1") else "#58B89A"
			default_acc = "#2C5E74"
		elif "butterfly" in lid:
			default_kind = "butterfly"
			if lid.ends_with("_1"):
				default_col = "#FCE89C"; default_acc = "#E29848"
			elif lid.ends_with("_2"):
				default_col = "#F4967E"; default_acc = "#D65872"
			else:
				default_col = "#F4BC42"; default_acc = "#D86434"
	var main_c := _safe_col(Color.html(String(bdef.get("color", default_col))))
	var acc_c := _safe_col(Color.html(String(bdef.get("accent", default_acc))))
	var hi_c := _safe_col(main_c.lightened(0.24))
	var kind := String(bdef.get("mesh_kind", default_kind))
	var raised := (flap_frame % 2 == 1)

	match kind:
		"butterfly":
			var wy_off := -3 if raised else 0
			var wx_in := 3 if raised else 0
			# Spread upper & lower pixel wings!
			_fill_ellipse(img, 9.5 + float(wx_in), 13.0 + float(wy_off), 6.2 - float(wx_in) * 0.4, 5.6, main_c, hi_c, acc_c)
			_fill_ellipse(img, 22.5 - float(wx_in), 13.0 + float(wy_off), 6.2 - float(wx_in) * 0.4, 5.6, main_c, hi_c, acc_c)
			_fill_ellipse(img, 11.0 + float(wx_in), 20.5, 4.4 - float(wx_in) * 0.3, 4.0, main_c, main_c, acc_c)
			_fill_ellipse(img, 21.0 - float(wx_in), 20.5, 4.4 - float(wx_in) * 0.3, 4.0, main_c, main_c, acc_c)
			# Accent wing spots
			_fill_rect_px(img, 8 + wx_in, 11 + wy_off, 2, 2, acc_c)
			_fill_rect_px(img, 22 - wx_in, 11 + wy_off, 2, 2, acc_c)
			# Central body & antennae
			_fill_rect_px(img, 15, 10, 2, 13, acc_c)
			_draw_line_px(img, 15, 10, 12, 6, acc_c); _draw_line_px(img, 16, 10, 19, 6, acc_c)
		"bee":
			var wing_y := 8 if raised else 10
			_fill_ellipse(img, 12.0, float(wing_y), 4.0, 2.8, Color("#EFF4F2"), Color("#FFFFFF"), Color("#D0DCE0"))
			_fill_ellipse(img, 20.0, float(wing_y), 4.0, 2.8, Color("#EFF4F2"), Color("#FFFFFF"), Color("#D0DCE0"))
			_fill_ellipse(img, 16.0, 17.5, 7.6, 5.6, main_c, hi_c, main_c)
			for sx in [12, 16, 20]:
				for sy in range(13, 23):
					if img.get_pixel(sx, sy).a >= 0.5:
						_put_px(img, sx, sy, acc_c)
						_put_px(img, sx + 1, sy, acc_c)
			_fill_rect_px(img, 21, 15, 2, 2, EYE_DARK); _put_px(img, 21, 15, EYE_SHINE)
		"dragonfly":
			var wy_d := -2 if raised else 0
			_fill_ellipse(img, 10.0, 11.0 + float(wy_d), 6.5, 2.2, Color("#E4F2F6"), Color("#FFFFFF"), acc_c)
			_fill_ellipse(img, 22.0, 11.0 + float(wy_d), 6.5, 2.2, Color("#E4F2F6"), Color("#FFFFFF"), acc_c)
			_fill_ellipse(img, 11.0, 16.0 + float(wy_d), 5.5, 2.0, Color("#DCECF0"), Color("#FFFFFF"), acc_c)
			_fill_ellipse(img, 21.0, 16.0 + float(wy_d), 5.5, 2.0, Color("#DCECF0"), Color("#FFFFFF"), acc_c)
			_fill_rect_px(img, 15, 7, 2, 20, main_c)
			_fill_rect_px(img, 14, 9, 4, 4, acc_c)
			_put_px(img, 14, 7, EYE_DARK); _put_px(img, 17, 7, EYE_DARK)
		"firefly":
			var wy_f := -2 if raised else 0
			_fill_ellipse(img, 11.0, 13.0 + float(wy_f), 4.8, 2.4, Color("#6C7664"), Color("#8E9A84"), acc_c)
			_fill_ellipse(img, 21.0, 13.0 + float(wy_f), 4.8, 2.4, Color("#6C7664"), Color("#8E9A84"), acc_c)
			_fill_ellipse(img, 16.0, 13.0, 3.6, 4.6, acc_c, Color("#565E52"), acc_c)
			_fill_ellipse(img, 16.0, 21.0, 4.6, 4.4, Color("#F2FA78"), Color("#FFFFC0"), main_c)
		"mantis":
			_fill_ellipse(img, 14.0, 20.0, 7.2, 3.8, main_c, hi_c, acc_c)
			_draw_line_px(img, 19, 17, 22, 10, main_c); _draw_line_px(img, 20, 17, 23, 10, hi_c)
			_fill_rect_px(img, 21, 8, 4, 3, hi_c)
			_put_px(img, 24, 9, EYE_DARK)
			_draw_line_px(img, 21, 13, 26, 15, acc_c); _draw_line_px(img, 26, 15, 24, 19, acc_c)
			_draw_line_px(img, 12, 22, 8, 26, acc_c); _draw_line_px(img, 16, 22, 15, 26, acc_c)
		"cicada":
			_fill_ellipse(img, 16.0, 17.0, 6.2, 8.6, main_c, hi_c, acc_c)
			_fill_ellipse(img, 12.0, 18.0, 3.4, 7.0, Color("#E4DEC8"), Color("#F8F4E6"), acc_c)
			_fill_ellipse(img, 20.0, 18.0, 3.4, 7.0, Color("#E4DEC8"), Color("#F8F4E6"), acc_c)
			_fill_rect_px(img, 12, 9, 2, 2, EYE_DARK); _fill_rect_px(img, 18, 9, 2, 2, EYE_DARK)
		"spider":
			_fill_ellipse(img, 16.0, 18.5, 5.8, 5.2, main_c, acc_c, main_c)
			_fill_ellipse(img, 16.0, 12.5, 3.8, 3.2, main_c, acc_c, main_c)
			for li in range(4):
				var ly := 11 + li * 3
				_draw_line_px(img, 12, ly, 5, ly - 2 + li, acc_c)
				_draw_line_px(img, 20, ly, 27, ly - 2 + li, acc_c)
			_put_px(img, 14, 11, Color("#E86854")); _put_px(img, 17, 11, Color("#E86854"))
		_:
			# Beetle / Ladybug / Stag / Snail / Cricket
			if bug_id == "bug_snail":
				_fill_ellipse(img, 14.0, 15.0, 6.6, 6.6, main_c, hi_c, acc_c)
				_fill_ellipse(img, 14.0, 15.0, 3.2, 3.2, acc_c, main_c, acc_c)
				_fill_ellipse(img, 18.0, 22.0, 8.8, 2.8, Color("#DFCEAE"), Color("#F2E6CC"), Color("#B8A482"))
				_draw_line_px(img, 24, 19, 26, 14, Color("#B8A482"))
				_draw_line_px(img, 22, 19, 24, 15, Color("#B8A482"))
			else:
				_fill_ellipse(img, 16.0, 18.0, 6.6, 7.8, main_c, hi_c, acc_c)
				_draw_line_px(img, 16, 12, 16, 25, acc_c)
				if bug_id == "bug_ladybug":
					for sp in [[12, 15], [19, 15], [13, 20], [18, 20]]:
						_fill_rect_px(img, int(sp[0]), int(sp[1]), 2, 2, acc_c)
				if "stag" in bug_id or "dynastid" in bug_id:
					_draw_line_px(img, 13, 11, 10, 5, acc_c); _draw_line_px(img, 10, 5, 13, 4, acc_c)
					_draw_line_px(img, 19, 11, 22, 5, acc_c); _draw_line_px(img, 22, 5, 19, 4, acc_c)
				for li in range(3):
					var ly := 14 + li * 4
					_draw_line_px(img, 10, ly, 6, ly + 1, acc_c)
					_draw_line_px(img, 22, ly, 26, ly + 1, acc_c)
	return _apply_warm_outline(img)


static func render_sea_image(sea_id: String, sdef: Dictionary) -> Image:
	var img := Image.create(SPRITE_PX, SPRITE_PX, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.0, 0.0, 0.0, 0.0))
	var main_c := _safe_col(Color.html(String(sdef.get("color", "#6CA6CD"))))
	var acc_c := _safe_col(Color.html(String(sdef.get("accent", "#FAF0E4"))))
	var hi_c := _safe_col(main_c.lightened(0.24))
	var kind := String(sdef.get("mesh_kind", "bivalve_fan"))

	match kind:
		"cephalopod":
			_fill_ellipse(img, 16.0, 12.5, 7.2, 6.4, main_c, hi_c, acc_c)
			for ti in range(5):
				var tx := 9 + ti * 3
				_draw_line_px(img, tx, 18, tx + (ti - 2), 26, main_c)
				_put_px(img, tx, 23, acc_c)
			_fill_rect_px(img, 12, 13, 2, 2, EYE_DARK); _put_px(img, 12, 13, EYE_SHINE)
			_fill_rect_px(img, 18, 13, 2, 2, EYE_DARK); _put_px(img, 18, 13, EYE_SHINE)
		"crustacean_crab":
			_fill_ellipse(img, 16.0, 17.5, 7.8, 5.6, main_c, hi_c, acc_c)
			for li in range(3):
				var ly := 15 + li * 3
				_draw_line_px(img, 9, ly, 4, ly + 3, main_c)
				_draw_line_px(img, 23, ly, 28, ly + 3, main_c)
			_draw_line_px(img, 11, 13, 7, 7, main_c); _fill_rect_px(img, 5, 6, 4, 3, hi_c)
			_draw_line_px(img, 21, 13, 25, 7, main_c); _fill_rect_px(img, 23, 6, 4, 3, hi_c)
			_put_px(img, 13, 14, EYE_DARK); _put_px(img, 18, 14, EYE_DARK)
		"star_echino":
			if "starfish" in sea_id:
				for arm in range(5):
					var ang := -PI * 0.5 + float(arm) * TAU / 5.0
					for r_i in range(1, 10):
						var px := int(round(16.0 + cos(ang) * float(r_i)))
						var py := int(round(16.0 + sin(ang) * float(r_i)))
						_fill_rect_px(img, px - 1, py - 1, 3 if r_i < 6 else 2, 3 if r_i < 6 else 2, main_c if r_i < 8 else hi_c)
				_fill_rect_px(img, 15, 15, 2, 2, acc_c)
			else:
				_fill_ellipse(img, 16.0, 16.0, 7.6, 7.6, main_c, hi_c, acc_c)
				for sp_a in range(12):
					var ang := float(sp_a) * TAU / 12.0
					_draw_line_px(img, 16, 16, int(round(16.0 + cos(ang) * 11.0)), int(round(16.0 + sin(ang) * 11.0)), acc_c)
		"nautilus_spiral":
			_fill_ellipse(img, 16.0, 16.0, 8.8, 8.2, main_c, hi_c, acc_c)
			_fill_ellipse(img, 15.0, 16.5, 4.6, 4.4, acc_c, main_c, acc_c)
			_fill_ellipse(img, 15.5, 16.5, 2.0, 2.0, main_c, hi_c, main_c)
		"shrimp_isopod":
			_fill_ellipse(img, 16.5, 16.5, 9.2, 4.8, main_c, hi_c, acc_c)
			for bx in [11, 15, 19]:
				_draw_line_px(img, bx, 13, bx, 20, acc_c)
			_draw_line_px(img, 24, 14, 28, 9, hi_c); _draw_line_px(img, 24, 16, 28, 13, hi_c)
			_fill_rect_px(img, 22, 14, 2, 2, EYE_DARK); _put_px(img, 22, 14, EYE_SHINE)
		"gelatinous_eel":
			if "eel" in sea_id:
				for yi in range(10, 27):
					var xi := 16 + int(round(sin(float(yi) * 0.45) * 2.0))
					_fill_rect_px(img, xi - 2, yi, 4, 1, main_c)
					if yi % 3 == 0:
						_put_px(img, xi, yi, acc_c)
				_put_px(img, 18, 11, EYE_DARK)
			else:
				_fill_ellipse(img, 16.0, 12.0, 8.0, 5.6, main_c, hi_c, acc_c)
				for ti in range(5):
					_draw_line_px(img, 10 + ti * 3, 17, 10 + ti * 3 + (ti % 2), 26, acc_c)
		"flora_grape_kelp":
			for fi in range(3):
				var bx := 10 + fi * 6
				_draw_line_px(img, bx, 26, bx + (fi - 1) * 2, 8, main_c)
				_fill_ellipse(img, float(bx), 13.0 + float(fi) * 2.0, 3.0, 3.0, acc_c, hi_c, main_c)
				_fill_ellipse(img, float(bx + 1), 19.0, 2.8, 2.8, main_c, acc_c, main_c)
		_:
			# Bivalve fan (Scallop, Pearl Oyster, Clam)
			_fill_ellipse(img, 16.0, 17.5, 9.2, 7.6, main_c, hi_c, acc_c)
			for rx_b in [10, 13, 16, 19, 22]:
				_draw_line_px(img, 16, 24, rx_b, 11, acc_c)
			_fill_rect_px(img, 13, 23, 6, 3, acc_c)
	return _apply_warm_outline(img)


static func render_ambient_fauna_image(ambient_id: String, flap_frame: int = 0) -> Image:
	## Procedural 2-frame 32x32 pixel sprites for ambient songbirds (robin/bluebird/sparrow)
	## and sleeping/breathing calico porch cat. Warm #422A2D outline, strictly zero pure black!
	var img := Image.create(SPRITE_PX, SPRITE_PX, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.0, 0.0, 0.0, 0.0))
	var aid := ambient_id.strip_edges().to_lower()
	var frame1 := (flap_frame % 2 == 1)

	if aid == "ambient_calico_cat":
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

		# Curled plump sleeping body
		_fill_ellipse(img, 14.5, 19.0 + float(by), 8.2, 5.4, cream, cream_hi, cream_sh)
		# Calico ginger saddle & warm charcoal flank patch
		_fill_ellipse(img, 11.5, 16.5 + float(by), 4.0, 3.0, ginger, ginger_hi, ginger)
		_fill_ellipse(img, 16.5, 16.0 + float(by), 3.2, 2.5, ink_fur, ink_hi, ink_fur)
		# Curled cozy tail hugging front edge
		_fill_ellipse(img, 13.0, 23.5, 6.2, 2.0, cream, cream_hi, cream_sh)
		_fill_ellipse(img, 8.5 - (1.0 if frame1 else 0.0), 22.8, 2.6, 1.8, ginger, ginger_hi, ink_fur)
		# Tucked round sleeping head resting toward right
		_fill_ellipse(img, 20.8, 18.2, 4.6, 4.0, cream, cream_hi, cream_sh)
		# Ginger & warm charcoal ear patches
		_fill_rect_px(img, 17, 13, 3, 3, ginger); _put_px(img, 18, 14, ear_pink)
		_fill_rect_px(img, 22, 13, 3, 3, ink_fur); _put_px(img, 23, 14, ear_pink)
		_fill_rect_px(img, 21, 15, 3, 2, ink_fur)
		# Front tucked paws
		_fill_ellipse(img, 19.2, 22.2, 2.2, 1.4, cream_hi, cream_hi, cream_sh)
		_fill_ellipse(img, 23.2, 22.2, 2.0, 1.4, cream_hi, cream_hi, cream_sh)
		# Happy closed sleeping eyes & tiny rose nose
		_draw_line_px(img, 19, 18, 20, 19, EYE_DARK)
		_draw_line_px(img, 22, 18, 23, 19, EYE_DARK)
		_put_px(img, 21, 20, nose_pink)
		return _apply_warm_outline(img)

	# Ambient Songbirds: robin / bluebird / sparrow
	var back_c := Color("#7C4E38")
	var wing_c := Color("#623E2E")
	var breast_c := Color("#DE6E42")
	var belly_c := Color("#F6E9CE")
	var head_c := Color("#6E4432")
	var beak_c := Color("#F4B648")
	var foot_c := Color("#C68E48")

	if aid == "ambient_songbird_bluebird":
		back_c = Color("#5892C6")
		wing_c = Color("#4272A4")
		breast_c = Color("#E6966C")
		belly_c = Color("#F6EFE0")
		head_c = Color("#4C84BA")
		beak_c = Color("#EAB44C")
	elif aid == "ambient_songbird_sparrow":
		back_c = Color("#8E6242")
		wing_c = Color("#B88C5C")
		breast_c = Color("#ECE0CA")
		belly_c = Color("#F8F1E2")
		head_c = Color("#7C5238")
		beak_c = Color("#E6AC4A")

	var back_hi := _safe_col(back_c.lightened(0.22))
	var wing_hi := _safe_col(wing_c.lightened(0.22))
	var breast_hi := _safe_col(breast_c.lightened(0.18))

	if not frame1:
		# Frame 0: Perched / closed-wing cozy songbird
		_draw_line_px(img, 5, 22, 11, 18, wing_c)
		_draw_line_px(img, 5, 23, 11, 19, back_c)
		_draw_line_px(img, 6, 23, 12, 20, wing_c)
		# Plump torso & warm breast
		_fill_ellipse(img, 15.5, 17.5, 6.2, 4.8, back_c, back_hi, belly_c)
		_fill_ellipse(img, 18.2, 18.2, 3.8, 3.6, breast_c, breast_hi, belly_c)
		# Folded side wing with subtle feather highlight
		_fill_ellipse(img, 13.5, 17.2, 4.2, 2.4, wing_c, wing_hi, wing_c)
		_draw_line_px(img, 11, 17, 15, 17, wing_hi)
		# Head, beak & glossy eye
		_fill_ellipse(img, 20.5, 12.2, 4.0, 3.8, head_c, back_hi, breast_c)
		_fill_rect_px(img, 24, 11, 3, 2, beak_c)
		_put_px(img, 27, 12, beak_c)
		_fill_rect_px(img, 21, 11, 2, 2, EYE_DARK)
		_put_px(img, 21, 11, EYE_SHINE)
		if aid == "ambient_songbird_sparrow":
			_fill_rect_px(img, 19, 13, 2, 2, Color("#563E36"))
		# Tiny perched twig legs
		_draw_line_px(img, 14, 22, 14, 25, foot_c)
		_draw_line_px(img, 17, 22, 17, 25, foot_c)
		_draw_line_px(img, 13, 25, 16, 25, foot_c)
		_draw_line_px(img, 16, 25, 19, 25, foot_c)
	else:
		# Frame 1: Spread-wing dynamic flight swoop
		# Fanned tail feathers
		_draw_line_px(img, 4, 17, 10, 17, wing_c)
		_draw_line_px(img, 4, 19, 10, 18, back_c)
		_draw_line_px(img, 5, 21, 10, 19, wing_c)
		# Far wing arching behind
		_fill_ellipse(img, 18.0, 11.2, 4.4, 2.6, wing_c, wing_hi, back_c)
		# Streamlined swooping body
		_fill_ellipse(img, 15.5, 17.5, 6.6, 3.8, back_c, back_hi, belly_c)
		_fill_ellipse(img, 18.6, 18.2, 3.6, 2.8, breast_c, breast_hi, belly_c)
		# Bold near spread wing sweeping upward
		_fill_ellipse(img, 13.0, 10.0, 5.4, 3.2, back_c, wing_hi, wing_c)
		_draw_line_px(img, 9, 8, 15, 10, wing_hi)
		_draw_line_px(img, 10, 11, 16, 13, wing_c)
		# Forward head, beak & bright eye
		_fill_ellipse(img, 21.8, 14.0, 3.8, 3.4, head_c, back_hi, breast_c)
		_fill_rect_px(img, 25, 13, 3, 2, beak_c)
		_fill_rect_px(img, 22, 13, 2, 2, EYE_DARK)
		_put_px(img, 22, 13, EYE_SHINE)
		# Tucked legs in flight
		_put_px(img, 13, 21, foot_c); _put_px(img, 15, 21, foot_c)

	return _apply_warm_outline(img)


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
	## True for ALL character-adjacent assets that render as crisp 2D pixel art always facing the camera:
	##   - Living critters (fish, bugs, sea creatures)
	##   - Handheld tools & festival hand props (rods, nets, axes, shovels, cans, lanterns, lightsticks...)
	##   - Character clothing, hats, wetsuits & wearable accessories!
	if item_id.is_empty():
		return false
	if item_id.begins_with("fish_") or item_id.begins_with("bug_") or item_id.begins_with("sea_") or item_id.begins_with("ambient_"):
		return true
	if item_id.begins_with("tool_") or item_id.begins_with("hat_") or item_id.begins_with("wetsuit_"):
		return true
	if item_id in ["item_spring_lantern_hand", "item_glow_lightstick", "toy_pinwheel", "toy_uchiwa_fan", "item_magic_gift_sack"]:
		return true
	if db != null and db.has_item(item_id):
		var cat := db.get_item_category(item_id)
		if cat in ["fish", "bug", "sea", "tool", "clothing"]:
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
		return render_fish_image("fish_koi", {"color": "#F2B644", "accent": "#E5563E"}, "gold")
	elif pid == "caught_fish_coral":
		return render_fish_image("fish_red_snapper", {"color": "#E56B58", "accent": "#FAF0DC"}, "normal")
	elif pid == "caught_fish_teal":
		return render_fish_image("fish_bluegill", {"color": "#5EA6B6", "accent": "#9ED4DC"}, "normal")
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
	elif item_id.begins_with("hat_") or String(idef.get("slot", "")) == "hat":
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
	elif item_id.begins_with("ambient_songbird") or item_id == "ambient_calico_cat":
		img = render_ambient_fauna_image(item_id, flap_frame)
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
	var sc_m := 0.78 if (clean_id.begins_with("fishing_rod") or clean_id in ["vault_pole", "ladder"]) else (0.72 if clean_id in ["spring_lantern_hand", "glow_lightstick", "bug_net", "bug_net_flimsy", "bug_net_golden"] else 0.64)
	# Exact 2.0m x 2.0m QuadMesh (32px / 16px_per_m) so resident_sprite3d.gdshader integer pixel snap has ZERO distortion!
	var qm := QuadMesh.new()
	qm.size = Vector2(float(SPRITE_PX) / PIXELS_PER_METER, float(SPRITE_PX) / PIXELS_PER_METER)
	qm.center_offset = Vector3(0.0, float(SPRITE_PX) / (PIXELS_PER_METER * 2.0), 0.0)
	var mi := MeshInstance3D.new()
	mi.name = "PropSpriteMesh"
	mi.mesh = qm
	mi.scale = Vector3(sc_m, sc_m, 1.0)
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	root.add_child(mi)
	root.set_meta("sprite_mi", mi)
	root.set_meta("sprite_mat", mat)

	if clean_id.begins_with("fishing_rod"):
		var rod_tip := Node3D.new()
		rod_tip.name = "RodTipAnchor"
		rod_tip.position = Vector3(0.42 * sc_m, 1.56 * sc_m, 0.04)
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
	var root := Node3D.new()
	root.name = "Critter2D_%s" % item_id
	root.set_meta("critter_2d_billboard", true)
	root.set_meta("critter_id", item_id)
	var tex0 := build_critter_texture(item_id, db, variant_override, item_meta, 0)
	var sh := _get_sprite_shader()
	var mat := ShaderMaterial.new()
	if sh != null:
		mat.shader = sh
		mat.set_shader_parameter("sprite_tex", tex0)
		mat.set_shader_parameter("night_ambient_floor", Color(0.96, 0.96, 0.98))
	var sc_b := clampf(height_m / (float(SPRITE_PX) / PIXELS_PER_METER), 0.28, 1.25)
	var qm := QuadMesh.new()
	qm.size = Vector2(float(SPRITE_PX) / PIXELS_PER_METER, float(SPRITE_PX) / PIXELS_PER_METER)
	qm.center_offset = Vector3(0.0, float(SPRITE_PX) / (PIXELS_PER_METER * 2.0), 0.0)
	var mi := MeshInstance3D.new()
	mi.name = "CritterSpriteMesh"
	mi.mesh = qm
	mi.scale = Vector3(sc_b, sc_b, 1.0)
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	mi.rotation_degrees = Vector3(cam_pitch_deg, cam_yaw_deg, 0.0)
	root.add_child(mi)
	root.set_meta("sprite_mi", mi)
	root.set_meta("sprite_mat", mat)
	var is_anim_bug := (db != null and db.get_item_category(item_id) == "bug") or item_id.begins_with("bug_")
	var is_songbird := item_id.begins_with("ambient_songbird")
	var is_cat := (item_id == "ambient_calico_cat")
	if is_anim_bug or is_songbird or is_cat:
		var tex1 := build_critter_texture(item_id, db, variant_override, item_meta, 1)
		root.set_meta("tex_frame_0", tex0)
		root.set_meta("tex_frame_1", tex1)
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


static func sync_billboard_to_camera(node: Node3D, pitch_deg: float, yaw_deg: float, extra_roll_deg: float = 0.0) -> void:
	if node == null or not is_instance_valid(node):
		return
	if node.has_meta("sprite_mi"):
		var mi := node.get_meta("sprite_mi") as MeshInstance3D
		if mi != null and is_instance_valid(mi):
			var orig_sc := mi.scale
			if mi.is_inside_tree():
				mi.global_rotation_degrees = Vector3(pitch_deg, yaw_deg, extra_roll_deg)
			else:
				mi.rotation_degrees = Vector3(pitch_deg, yaw_deg, extra_roll_deg)
			mi.scale = orig_sc
	for ch in node.get_children():
		if ch is Node3D and (ch.has_meta("critter_2d_billboard") or ch.has_meta("prop_2d_billboard") or ch.has_meta("sprite_mi")):
			sync_billboard_to_camera(ch as Node3D, pitch_deg, yaw_deg, extra_roll_deg)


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
	var rate := 6.0 if kind == "butterfly" else (12.0 if kind in ["bee", "dragonfly", "firefly"] else (8.5 if kind == "songbird" else (0.75 if kind == "calico_cat" else 2.5)))
	var frame := int(floor((t + phase) * rate)) % 2
	var mat := node.get_meta("sprite_mat") as ShaderMaterial if node.has_meta("sprite_mat") else null
	if mat != null:
		var t_key := "tex_frame_1" if frame == 1 else "tex_frame_0"
		if node.has_meta(t_key):
			mat.set_shader_parameter("sprite_tex", node.get_meta(t_key))
	var roll := 0.0 if kind == "calico_cat" else (sin((t + phase) * 5.0) * (6.0 if kind in ["butterfly", "bee", "dragonfly", "firefly", "songbird"] else 2.5))
	sync_billboard_to_camera(node, pitch_deg, yaw_deg, roll)
