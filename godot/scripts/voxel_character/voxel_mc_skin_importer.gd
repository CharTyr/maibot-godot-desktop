extends RefCounted
class_name VoxelMcSkinImporter
## Mai Valley Minecraft Skin Importer -> Chibi Voxel Character + 16-Color IsleDesigns Clothing Patterns.
## Supports modern 64x64 (Classic 4px & Slim/Alex 3px + 2nd outer layers), legacy 64x32 (auto-mirrored limbs),
## and 128x128 / 128x64 HD skins (downsampled cleanly to 64x64 / 64x32).
## Includes ordered 2x2 Bayer perceptual dithering + within-cluster shade relief, outer+front sleeve unwrap,
## mask/beard-resilient skin tone extraction, 2nd-layer 3D eyewear/hats/headphones/bows/backpacks,
## multi-tone 3D hair highlights/ombre, natural closed-eyelid blink synthesis, and knee-sock silhouette matching.

const P = preload("res://scripts/voxel_character/voxel_patterns.gd")
const Atlas = preload("res://scripts/voxel_character/voxel_clover_atlas.gd")
const PaintBook = preload("res://scripts/voxel_character/voxel_paint_book.gd")
const Wardrobe = preload("res://scripts/valley_character_wardrobe.gd")
const IsleTownHallScript = preload("res://scripts/isle/facilities/isle_town_hall.gd")
const IsleDesignsScript = preload("res://scripts/isle/activities/isle_designs.gd")

const MAX_SKIN_FILE_BYTES: int = 524288
const MAX_SKIN_DIM: int = 256
const BAYER_2X2: Array[int] = [0, 2, 3, 1]

# Cached OKLab palette for IsleTownHall.FLAG_PALETTE_HEX (16 warm zero-black shades)
static var _pal_srgb: Array[Color] = []
static var _pal_oklab: Array[Vector3] = []
static var _pal_chroma: PackedFloat32Array = PackedFloat32Array()


static func _ensure_palette_cache() -> void:
	if _pal_srgb.size() == 16 and _pal_oklab.size() == 16:
		return
	_pal_srgb.clear()
	_pal_oklab.clear()
	_pal_chroma.resize(16)
	var hex_list: PackedStringArray = IsleTownHallScript.FLAG_PALETTE_HEX
	for i in range(16):
		var c := Color.html(String(hex_list[i]))
		_pal_srgb.append(c)
		var lab := _srgb_to_oklab(c)
		_pal_oklab.append(lab)
		_pal_chroma[i] = sqrt(lab.y * lab.y + lab.z * lab.z)


static func _srgb_chan_to_lin(v: float) -> float:
	if v <= 0.04045:
		return v / 12.92
	return pow((v + 0.055) / 1.055, 2.4)


static func _srgb_to_oklab(c: Color) -> Vector3:
	var r := _srgb_chan_to_lin(clampf(c.r, 0.0, 1.0))
	var g := _srgb_chan_to_lin(clampf(c.g, 0.0, 1.0))
	var b := _srgb_chan_to_lin(clampf(c.b, 0.0, 1.0))
	var l := 0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b
	var m := 0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b
	var s := 0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b
	var l_ := pow(maxf(0.0, l), 1.0 / 3.0)
	var m_ := pow(maxf(0.0, m), 1.0 / 3.0)
	var s_ := pow(maxf(0.0, s), 1.0 / 3.0)
	return Vector3(
		0.2104542553 * l_ + 0.7936177850 * m_ - 0.0040720468 * s_,
		1.9779984951 * l_ - 2.4285922050 * m_ + 0.4505937099 * s_,
		0.0259040371 * l_ + 0.7827717662 * m_ - 0.8086757660 * s_
	)


static func _oklab_dist(a: Vector3, b: Vector3) -> float:
	var dl := a.x - b.x
	var da := a.y - b.y
	var db := a.z - b.z
	return sqrt(dl * dl + 1.45 * (da * da + db * db))


static func _color_dist(a: Color, b: Color) -> float:
	return _oklab_dist(_srgb_to_oklab(a), _srgb_to_oklab(b))


static func _quantize_oklab_to_flag_idx(lab: Vector3, src_c: float, dom_idx: int = -1, dom_src_l: float = -1.0) -> int:
	_ensure_palette_cache()
	var best_i := 0
	var best_d := 1e9
	var second_i := -1
	var second_d := 1e9
	for i in range(16):
		var plab := _pal_oklab[i]
		var dl := lab.x - plab.x
		var da := lab.y - plab.y
		var db := lab.z - plab.z
		var pc := _pal_chroma[i]
		var d := dl * dl + 1.55 * (da * da + db * db)
		if src_c < 0.028 and pc > 0.042:
			var excess_c := pc - 0.042
			d += excess_c * excess_c * 1.35
		elif src_c > 0.055 and pc < 0.022:
			d += 0.012
		if d < best_d:
			second_d = best_d
			second_i = best_i
			best_d = d
			best_i = i
		elif d < second_d:
			second_d = d
			second_i = i
	if dom_idx >= 0 and best_i == dom_idx and dom_src_l >= 0.0:
		var delta_l := lab.x - dom_src_l
		if absf(delta_l) >= 0.095:
			var dom_pl := _pal_oklab[dom_idx].x
			var alt_best := -1
			var alt_d := 1e9
			for j in range(16):
				if j == dom_idx:
					continue
				var pj := _pal_oklab[j]
				var step_l := pj.x - dom_pl
				if step_l * delta_l <= 0.022:
					continue
				var dlj := lab.x - pj.x
				var daj := lab.y - pj.y
				var dbj := lab.z - pj.z
				var dj := dlj * dlj + 1.55 * (daj * daj + dbj * dbj)
				if src_c < 0.028 and _pal_chroma[j] > 0.050:
					dj += 0.025
				if dj < alt_d:
					alt_d = dj
					alt_best = j
			if alt_best >= 0 and alt_d < best_d + 0.088:
				return alt_best
			if second_i >= 0 and (_pal_oklab[second_i].x - dom_pl) * delta_l > 0.02 and second_d < best_d + 0.068:
				return second_i
	return best_i


static func quantize_color_to_flag_idx(c: Color, dom_idx: int = -1, dom_src_l: float = -1.0) -> int:
	var lab := _srgb_to_oklab(c)
	var src_c := sqrt(lab.y * lab.y + lab.z * lab.z)
	return _quantize_oklab_to_flag_idx(lab, src_c, dom_idx, dom_src_l)


static func decode_png_buffer_safe(buf: PackedByteArray) -> Image:
	## Safely inspects PNG IHDR before decoding, accepting MaiValley layers AND 64x32/64x64/128x64/128x128 MC skins.
	if buf.size() < 33 or buf.size() > MAX_SKIN_FILE_BYTES:
		return null
	if buf.slice(0, 8) != PackedByteArray([137, 80, 78, 71, 13, 10, 26, 10]):
		return null
	if buf[8] != 0 or buf[9] != 0 or buf[10] != 0 or buf[11] != 13:
		return null
	if buf[12] != 73 or buf[13] != 72 or buf[14] != 68 or buf[15] != 82:
		return null
	var w: int = (int(buf[16]) << 24) | (int(buf[17]) << 16) | (int(buf[18]) << 8) | int(buf[19])
	var h: int = (int(buf[20]) << 24) | (int(buf[21]) << 16) | (int(buf[22]) << 8) | int(buf[23])
	if w <= 0 or h <= 0 or w > MAX_SKIN_DIM or h > MAX_SKIN_DIM:
		return null
	var dims := Vector2i(w, h)
	var valid_mc_dims := [Vector2i(64, 64), Vector2i(64, 32), Vector2i(128, 128), Vector2i(128, 64)]
	if dims not in valid_mc_dims and dims not in [Vector2i(8, 8), Vector2i(16, 16)] and dims not in P.SIZES.values():
		return null
	var img := Image.new()
	if img.load_png_from_buffer(buf) != OK or img.get_size() != dims:
		return null
	img.convert(Image.FORMAT_RGBA8)
	return img


static func _downsample_hd_mc_skin(raw: Image) -> Image:
	var sz := raw.get_size()
	if sz == Vector2i(128, 128) or sz == Vector2i(128, 64):
		var target_h := 64 if sz.y == 128 else 32
		var out := Image.create_empty(64, target_h, false, Image.FORMAT_RGBA8)
		for y in range(target_h):
			for x in range(64):
				var acc_r := 0.0
				var acc_g := 0.0
				var acc_b := 0.0
				var acc_a := 0.0
				var opaque_n := 0
				for dy in range(2):
					for dx in range(2):
						var c := raw.get_pixel(x * 2 + dx, y * 2 + dy)
						acc_a += c.a
						if c.a >= 0.5:
							acc_r += c.r
							acc_g += c.g
							acc_b += c.b
							opaque_n += 1
				if opaque_n > 0 and acc_a >= 1.0:
					var inv := 1.0 / float(opaque_n)
					out.set_pixel(x, y, Color(acc_r * inv, acc_g * inv, acc_b * inv, 1.0))
				else:
					out.set_pixel(x, y, Color.TRANSPARENT)
		return out
	return raw


static func _count_opaque_in_rect(img: Image, r: Rect2i) -> int:
	var cnt := 0
	var xmax := mini(img.get_width(), r.end.x)
	var ymax := mini(img.get_height(), r.end.y)
	for y in range(maxi(0, r.position.y), ymax):
		for x in range(maxi(0, r.position.x), xmax):
			if img.get_pixel(x, y).a >= 0.5:
				cnt += 1
	return cnt


static func is_minecraft_skin(raw: Image) -> bool:
	if raw == null or raw.is_empty():
		return false
	var img := _downsample_hd_mc_skin(raw)
	var sz := img.get_size()
	if sz != Vector2i(64, 64) and sz != Vector2i(64, 32):
		return false
	var mark_pt := sz - Vector2i(4, 1)
	if img.get_pixelv(mark_pt).to_html(false) == PaintBook.MARK:
		return false
	if sz == Vector2i(64, 64) and img.get_pixel(Atlas.MAGIC_X, Atlas.MAGIC_Y).to_rgba32() == Atlas.MAGIC_COLOR.to_rgba32():
		return false
	if _count_opaque_in_rect(img, Rect2i(8, 8, 8, 8)) < 44:
		return false
	if _count_opaque_in_rect(img, Rect2i(8, 0, 8, 8)) + _count_opaque_in_rect(img, Rect2i(24, 8, 8, 8)) < 64:
		return false
	if _count_opaque_in_rect(img, Rect2i(20, 20, 8, 12)) < 64:
		return false
	if _count_opaque_in_rect(img, Rect2i(44, 20, 3, 12)) < 24:
		return false
	if _count_opaque_in_rect(img, Rect2i(4, 20, 4, 12)) < 32:
		return false
	var unused_gutter_opaque := (
		_count_opaque_in_rect(img, Rect2i(56, 20, 8, 12))
		+ _count_opaque_in_rect(img, Rect2i(12, 16, 8, 4))
		+ _count_opaque_in_rect(img, Rect2i(36, 16, 8, 4))
	)
	if sz == Vector2i(64, 64) and unused_gutter_opaque >= 140:
		var bg := img.get_pixel(0, 0)
		var uniform_bg := true
		for pt in [Vector2i(63, 0), Vector2i(60, 24), Vector2i(14, 17), Vector2i(38, 17)]:
			if img.get_pixelv(pt).to_rgba32() != bg.to_rgba32():
				uniform_bg = false
				break
		if not uniform_bg:
			return false
	return true


static func _mc_face_rect(ox: int, oy: int, w: int, h: int, d: int, side: int) -> Rect2i:
	## Matches VoxelPatterns.rect side convention:
	## 0=front(+Z), 1=back(-Z), 2=left(+X, char left), 3=right(-X, char right), 4=top(+Y), 5=bottom(-Y)
	match side:
		0: return Rect2i(ox + d, oy + d, w, h)
		1: return Rect2i(ox + 2 * d + w, oy + d, w, h)
		2: return Rect2i(ox + d + w, oy + d, d, h)
		3: return Rect2i(ox, oy + d, d, h)
		4: return Rect2i(ox + d, oy, w, d)
		_: return Rect2i(ox + d + w, oy, w, d)


static func _mirror_cuboid(img: Image, src_ox: int, src_oy: int, dst_ox: int, dst_oy: int, w: int, h: int, d: int) -> void:
	var pairs := [[0, 0], [1, 1], [4, 4], [5, 5], [3, 2], [2, 3]]
	for pr in pairs:
		var sr := _mc_face_rect(src_ox, src_oy, w, h, d, int(pr[0]))
		var dr := _mc_face_rect(dst_ox, dst_oy, w, h, d, int(pr[1]))
		for dy in range(sr.size.y):
			for dx in range(sr.size.x):
				var c := img.get_pixel(sr.position.x + (sr.size.x - 1 - dx), sr.position.y + dy)
				img.set_pixel(dr.position.x + dx, dr.position.y + dy, c)


static func _region_is_uniform_matte(img: Image, r: Rect2i, matte: Color) -> bool:
	var m32 := matte.to_rgba32()
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			if img.get_pixel(x, y).to_rgba32() != m32:
				return false
	return true


static func normalize_mc_skin(raw: Image) -> Dictionary:
	var src := _downsample_hd_mc_skin(raw)
	var was_legacy := (src.get_height() == 32)
	var img := Image.create_empty(64, 64, false, Image.FORMAT_RGBA8)
	img.fill(Color.TRANSPARENT)
	img.blit_rect(src, Rect2i(Vector2i.ZERO, src.get_size()), Vector2i.ZERO)

	var corner_op := _count_opaque_in_rect(img, Rect2i(0, 0, 8, 8))
	if corner_op == 64:
		var matte := img.get_pixel(0, 0)
		if _region_is_uniform_matte(img, Rect2i(0, 0, 8, 8), matte):
			if _region_is_uniform_matte(img, Rect2i(32, 0, 32, 16), matte):
				img.fill_rect(Rect2i(32, 0, 32, 16), Color.TRANSPARENT)
			else:
				for oy_outer in [0, 32, 48]:
					var x_start := 32 if oy_outer == 0 else 0
					var y_h := 16
					for y in range(oy_outer, mini(src.get_height(), oy_outer + y_h)):
						for x in range(x_start, 64):
							if oy_outer == 48 and x >= 16 and x < 48:
								continue
							if img.get_pixel(x, y).to_rgba32() == matte.to_rgba32():
								img.set_pixel(x, y, Color.TRANSPARENT)

	var is_slim := false
	if not was_legacy:
		var r_back_slim_op := _count_opaque_in_rect(img, Rect2i(54, 20, 2, 12))
		var r_top_slim_op := _count_opaque_in_rect(img, Rect2i(50, 16, 2, 4))
		var l_back_slim_op := _count_opaque_in_rect(img, Rect2i(46, 52, 2, 12))
		var main_arm_op := _count_opaque_in_rect(img, Rect2i(44, 20, 3, 12))
		is_slim = (main_arm_op >= 24 and r_back_slim_op <= 2 and r_top_slim_op <= 1 and l_back_slim_op <= 2)
	else:
		_mirror_cuboid(img, 0, 16, 16, 48, 4, 12, 4)
		_mirror_cuboid(img, 40, 16, 32, 48, 4, 12, 4)

	return {
		"img": img,
		"is_slim": is_slim,
		"was_legacy": was_legacy,
	}


static func _composite_face_grid(img: Image, base_ox: int, base_oy: int, outer_ox: int, outer_oy: int, w: int, h: int, d: int, side: int, skip_outer_rows: Vector2i = Vector2i(-1, -1)) -> Image:
	var br := _mc_face_rect(base_ox, base_oy, w, h, d, side)
	var or_rect := _mc_face_rect(outer_ox, outer_oy, w, h, d, side)
	var out := Image.create_empty(br.size.x, br.size.y, false, Image.FORMAT_RGBA8)
	for y in range(br.size.y):
		var ignore_outer := (skip_outer_rows.x >= 0 and y >= skip_outer_rows.x and y <= skip_outer_rows.y)
		for x in range(br.size.x):
			var bc := img.get_pixel(br.position.x + x, br.position.y + y)
			var oc := Color.TRANSPARENT if ignore_outer else img.get_pixel(or_rect.position.x + x, or_rect.position.y + y)
			var c := bc
			if oc.a >= 0.85:
				c = Color(oc.r, oc.g, oc.b, 1.0)
			elif oc.a >= 0.12:
				if bc.a >= 0.25:
					c = bc.lerp(Color(oc.r, oc.g, oc.b, 1.0), oc.a)
					c.a = 1.0
				else:
					c = Color(oc.r, oc.g, oc.b, 1.0)
			if c.a >= 0.35:
				out.set_pixel(x, y, Atlas.sanitize_non_black(c))
			else:
				out.set_pixel(x, y, Color.TRANSPARENT)
	return out


static func _dominant_color_from_samples(samples: Array[Color], fallback: Color) -> Color:
	if samples.is_empty():
		return Atlas.sanitize_non_black(fallback)
	var best_idx := 0
	var best_score := -1.0
	for i in range(samples.size()):
		var ci := samples[i]
		var score := 0.0
		for j in range(samples.size()):
			var d := _color_dist(ci, samples[j])
			if d < 0.065:
				score += 1.0 - (d / 0.065) * 0.35
		if score > best_score:
			best_score = score
			best_idx = i
	var ref := samples[best_idx]
	var sr := 0.0
	var sg := 0.0
	var sb := 0.0
	var wsum := 0.0
	for c in samples:
		var d := _color_dist(ref, c)
		if d < 0.055:
			sr += c.r
			sg += c.g
			sb += c.b
			wsum += 1.0
	if wsum > 0.0:
		return Atlas.sanitize_non_black(Color(sr / wsum, sg / wsum, sb / wsum, 1.0))
	return Atlas.sanitize_non_black(ref)


static func _is_bare_skin_pixel(c: Color, skin_tone: Color) -> bool:
	if c.a < 0.5:
		return false
	var d := _color_dist(c, skin_tone)
	if d >= 0.044:
		return false
	# Prevent pale peach/ivory skin from swallowing neutral white shirts, sleeve stripes, or white stockings!
	var s_lab := _srgb_to_oklab(skin_tone)
	var c_lab := _srgb_to_oklab(c)
	var s_chr := sqrt(s_lab.y * s_lab.y + s_lab.z * s_lab.z)
	var c_chr := sqrt(c_lab.y * c_lab.y + c_lab.z * c_lab.z)
	if s_chr >= 0.028 and c_chr < s_chr * 0.58 and c_lab.x > s_lab.x + 0.012:
		return false
	return true


static func _is_natural_human_skin_candidate(c: Color) -> bool:
	var lum := c.get_luminance()
	if lum < 0.16 or lum > 0.95:
		return false
	return c.r >= c.g * 0.97 and c.g >= c.b * 0.84 and (c.r - c.b) >= 0.035 and (c.r - c.g) <= 0.36


static func extract_skin_tone(img: Image, is_slim: bool) -> Color:
	## Extracts true bare skin tone while resisting surgical face masks, beards & 2nd-layer visors.
	var arm_w := 3 if is_slim else 4
	var samples: Array[Color] = []
	var human_samples: Array[Color] = []

	# 1. Eye-bridge & temple skin (fy=3..5, fx=0,3,4,7) which remain exposed even on masked/bearded skins
	for fy in range(3, 6):
		for fx in [0, 3, 4, 7]:
			var fc0 := img.get_pixel(8 + fx, 8 + fy)
			var foc0 := img.get_pixel(40 + fx, 8 + fy)
			if foc0.a < 0.5 and fc0.a >= 0.5:
				samples.append(fc0)
				if _is_natural_human_skin_candidate(fc0):
					human_samples.append(fc0)

	# 2. Lower-center face / nose / chin (fy=5..7, fx=1..6)
	for fy in range(5, 8):
		for fx in range(1, 7):
			var fc := img.get_pixel(8 + fx, 8 + fy)
			var foc := img.get_pixel(40 + fx, 8 + fy)
			if foc.a >= 0.5:
				continue
			if fc.a >= 0.5:
				samples.append(fc)
				if fx >= 2 and fx <= 5 and fy >= 6:
					samples.append(fc)
				if _is_natural_human_skin_candidate(fc):
					human_samples.append(fc)
					if fx >= 2 and fx <= 5 and fy >= 6:
						human_samples.append(fc)

	# 3. Head bottom (chin underside: 16..23, 0..7)
	for by in range(2, 6):
		for bx in range(2, 6):
			var bc := img.get_pixel(16 + bx, by)
			if bc.a >= 0.5:
				samples.append(bc)
				if _is_natural_human_skin_candidate(bc):
					human_samples.append(bc)

	# 4. Collar V neck pixel on torso front (y=0, x=3..4)
	for nx in [3, 4]:
		var nc := img.get_pixel(20 + nx, 20)
		var noc := img.get_pixel(20 + nx, 36)
		if noc.a < 0.35 and nc.a >= 0.5 and _is_natural_human_skin_candidate(nc):
			human_samples.append(nc)

	# 5. Hand bottom & lowest arm row (bare hands / fingers)
	for hand_pair in [[40, 16, 40, 32], [32, 48, 48, 48]]:
		var r_bot := _mc_face_rect(int(hand_pair[0]), int(hand_pair[1]), arm_w, 12, 4, 5)
		var r_out_bot := _mc_face_rect(int(hand_pair[2]), int(hand_pair[3]), arm_w, 12, 4, 5)
		for hy in range(r_bot.size.y):
			for hx in range(r_bot.size.x):
				var hc := img.get_pixel(r_bot.position.x + hx, r_bot.position.y + hy)
				var hoc := img.get_pixel(r_out_bot.position.x + hx, r_out_bot.position.y + hy)
				if hc.a >= 0.5 and hoc.a < 0.35:
					samples.append(hc)
					if _is_natural_human_skin_candidate(hc):
						human_samples.append(hc)
		var r_front := _mc_face_rect(int(hand_pair[0]), int(hand_pair[1]), arm_w, 12, 4, 0)
		var r_out_fr := _mc_face_rect(int(hand_pair[2]), int(hand_pair[3]), arm_w, 12, 4, 0)
		for ax in range(arm_w):
			var fc_h := img.get_pixel(r_front.position.x + ax, r_front.position.y + 11)
			var foc_h := img.get_pixel(r_out_fr.position.x + ax, r_out_fr.position.y + 11)
			if fc_h.a >= 0.5 and foc_h.a < 0.35:
				samples.append(fc_h)
				if _is_natural_human_skin_candidate(fc_h):
					human_samples.append(fc_h)

	if human_samples.size() >= 4:
		return _dominant_color_from_samples(human_samples, Color(P.TONES[0]))
	return _dominant_color_from_samples(samples, Color(P.TONES[0]))


static func _detect_head_outer_accessories(img: Image, skin_tone: Color, base_hair_dye: Color, has_base_hair: bool) -> Dictionary:
	## Detects 2nd-layer 3D eyewear, headphones, caps/beanies/straw hats, and hair bows/headbands on Hat Outer (32..63, 0..15).
	var hat_top := img.get_region(_mc_face_rect(32, 0, 8, 8, 8, 4))
	var hat_front := img.get_region(_mc_face_rect(32, 0, 8, 8, 8, 0))
	var hat_back := img.get_region(_mc_face_rect(32, 0, 8, 8, 8, 1))
	var hat_right := img.get_region(_mc_face_rect(32, 0, 8, 8, 8, 3))
	var hat_left := img.get_region(_mc_face_rect(32, 0, 8, 8, 8, 2))

	var hat_top_inner_op := _count_opaque_in_rect(hat_top, Rect2i(1, 1, 6, 6))
	var eye_band_hits := 0
	var outside_band_hits := 0
	var has_bridge := false
	var left_lens_hits := 0
	var right_lens_hits := 0
	var dark_lens_hits := 0
	var min_ey_y := 8
	var max_ey_y := -1
	var row_counts := [0, 0, 0, 0, 0, 0, 0, 0]

	for y in range(8):
		for x in range(8):
			var c := hat_front.get_pixel(x, y)
			if c.a < 0.5:
				continue
			if _color_dist(c, skin_tone) < 0.085:
				continue
			if has_base_hair and _color_dist(c, base_hair_dye) < 0.105:
				continue
			if y >= 2 and y <= 5:
				eye_band_hits += 1
				row_counts[y] += 1
				min_ey_y = mini(min_ey_y, y)
				max_ey_y = maxi(max_ey_y, y)
				if x in [3, 4]:
					has_bridge = true
				if x in [1, 2]:
					left_lens_hits += 1
					if y in [3, 4] and c.a >= 0.75 and c.get_luminance() < 0.34:
						dark_lens_hits += 1
				if x in [5, 6]:
					right_lens_hits += 1
					if y in [3, 4] and c.a >= 0.75 and c.get_luminance() < 0.34:
						dark_lens_hits += 1
			else:
				outside_band_hits += 1

	if hat_top_inner_op <= 4 and eye_band_hits >= 6 and outside_band_hits <= 3 and has_bridge and left_lens_hits >= 2 and right_lens_hits >= 2:
		var gl_id := "glasses_round"
		if dark_lens_hits >= 6:
			gl_id = "glasses_sunglasses"
		elif max_ey_y > min_ey_y and row_counts[min_ey_y] >= 5 and row_counts[max_ey_y] <= 2:
			gl_id = "glasses_half_rim"
		return {
			"glasses_id": gl_id,
			"hat_id": "",
			"clip_id": "",
			"use_hat_ugc": false,
			"strip_outer_eyewear": true,
		}

	if not has_base_hair:
		return {"glasses_id": "", "hat_id": "", "clip_id": "", "use_hat_ugc": false, "strip_outer_eyewear": false}

	# Check Headphones: symmetric earcup patches on hat_right & hat_left (x=1..6, y=3..6) distinct from hair/skin
	var r_cup := 0
	var l_cup := 0
	for y in range(3, 7):
		for x in range(1, 7):
			var rc := hat_right.get_pixel(x, y)
			if rc.a >= 0.5 and _color_dist(rc, base_hair_dye) >= 0.115 and _color_dist(rc, skin_tone) >= 0.095:
				r_cup += 1
			var lc := hat_left.get_pixel(x, y)
			if lc.a >= 0.5 and _color_dist(lc, base_hair_dye) >= 0.115 and _color_dist(lc, skin_tone) >= 0.095:
				l_cup += 1
	var forehead_nh := 0
	for y in range(3):
		for x in range(1, 7):
			var fc2 := hat_front.get_pixel(x, y)
			if fc2.a >= 0.5 and _color_dist(fc2, base_hair_dye) >= 0.115 and _color_dist(fc2, skin_tone) >= 0.095:
				forehead_nh += 1
	if r_cup >= 6 and l_cup >= 6 and forehead_nh <= 6:
		return {
			"glasses_id": "",
			"hat_id": "hat_headphones",
			"clip_id": "",
			"use_hat_ugc": true,
			"strip_outer_eyewear": false,
		}

	# Check Full Crown Hat / Cap / Beanie / Straw Hat (must be clearly distinct from base_hair_dye!)
	var top_nh_samples: Array[Color] = []
	for y in range(8):
		for x in range(8):
			var tc := hat_top.get_pixel(x, y)
			if tc.a >= 0.5 and _color_dist(tc, base_hair_dye) >= 0.125 and _color_dist(tc, skin_tone) >= 0.10:
				top_nh_samples.append(tc)
	var front_up_nh := 0
	var back_up_nh := 0
	var back_low_nh := 0
	var front_row3_nh := 0
	var back_row3_nh := 0
	for y in range(4):
		for x in range(8):
			var fc3 := hat_front.get_pixel(x, y)
			if fc3.a >= 0.5 and _color_dist(fc3, base_hair_dye) >= 0.125 and _color_dist(fc3, skin_tone) >= 0.10:
				front_up_nh += 1
				if y == 3:
					front_row3_nh += 1
			var bc3 := hat_back.get_pixel(x, y)
			if bc3.a >= 0.5 and _color_dist(bc3, base_hair_dye) >= 0.125 and _color_dist(bc3, skin_tone) >= 0.10:
				back_up_nh += 1
				if y == 3:
					back_row3_nh += 1
	for y in range(5, 8):
		for x in range(8):
			var bc_low := hat_back.get_pixel(x, y)
			if bc_low.a >= 0.5 and _color_dist(bc_low, base_hair_dye) >= 0.125 and _color_dist(bc_low, skin_tone) >= 0.10:
				back_low_nh += 1

	if top_nh_samples.size() >= 36 and front_up_nh >= 10 and back_up_nh >= 8 and back_low_nh <= 12:
		var hat_dom := _dominant_color_from_samples(top_nh_samples, Color.WHITE)
		var h_id := "hat_beanie"
		if hat_dom.r > 0.68 and hat_dom.g > 0.54 and (hat_dom.r - hat_dom.b) > 0.18:
			h_id = "hat_straw"
		elif front_row3_nh >= 4 and back_row3_nh <= 1:
			h_id = "cap_casual"
		return {
			"glasses_id": "",
			"hat_id": h_id,
			"clip_id": "",
			"use_hat_ugc": true,
			"strip_outer_eyewear": false,
		}

	# Check Hair Ribbon / Bow / Headband on forehead outer layer
	var acc_cnt := 0
	var min_ax := 8
	var max_ax := -1
	for y in range(4):
		for x in range(8):
			var ac := hat_front.get_pixel(x, y)
			if ac.a >= 0.5 and _color_dist(ac, base_hair_dye) >= 0.165 and _color_dist(ac, skin_tone) >= 0.12:
				acc_cnt += 1
				min_ax = mini(min_ax, x)
				max_ax = maxi(max_ax, x)
	if acc_cnt >= 4 and acc_cnt <= 16 and top_nh_samples.size() <= 24:
		if (max_ax - min_ax + 1) >= 5:
			return {"glasses_id": "", "hat_id": "band_lace", "clip_id": "", "use_hat_ugc": false, "strip_outer_eyewear": false}
		return {"glasses_id": "", "hat_id": "", "clip_id": "pin_bow", "use_hat_ugc": false, "strip_outer_eyewear": false}

	return {"glasses_id": "", "hat_id": "", "clip_id": "", "use_hat_ugc": false, "strip_outer_eyewear": false}


static func _analyze_head_and_hair(img: Image, skin_tone: Color) -> Dictionary:
	## Determines humanoid hair vs full-head creature/helmet, detects 2nd-layer eyewear/hats/bows,
	## separates eyebrows from blinking eye pixels, and selects matching 3D MaiValley hair silhouettes.
	# First probe Base Head (0..31, 0..15) so 2nd-layer hats/glasses never mask true base hair color!
	var base_top := img.get_region(_mc_face_rect(0, 0, 8, 8, 8, 4))
	var base_back := img.get_region(_mc_face_rect(0, 0, 8, 8, 8, 1))
	var base_hair_samples: Array[Color] = []
	for y in range(8):
		for x in range(8):
			var bct := base_top.get_pixel(x, y)
			if bct.a >= 0.5 and _color_dist(bct, skin_tone) >= 0.075:
				base_hair_samples.append(bct)
			if y < 6:
				var bcb := base_back.get_pixel(x, y)
				if bcb.a >= 0.5 and _color_dist(bcb, skin_tone) >= 0.075:
					base_hair_samples.append(bcb)
	var has_base_hair := (base_hair_samples.size() >= 24)
	var base_hair_dye := _dominant_color_from_samples(base_hair_samples, Color(P.DYES[0])) if has_base_hair else Color(P.DYES[0])
	if has_base_hair and _color_dist(base_hair_dye, skin_tone) < 0.072:
		has_base_hair = false

	var head_acc := _detect_head_outer_accessories(img, skin_tone, base_hair_dye, has_base_hair)
	var strip_eyewear := bool(head_acc.get("strip_outer_eyewear", false))
	var has_outer_hat := not String(head_acc.get("hat_id", "")).is_empty() and bool(head_acc.get("use_hat_ugc", false))
	var skip_eyewear_rows := Vector2i(2, 5) if strip_eyewear else Vector2i(-1, -1)

	var head_top := base_top if has_outer_hat else _composite_face_grid(img, 0, 0, 32, 0, 8, 8, 8, 4)
	var head_back := base_back if has_outer_hat else _composite_face_grid(img, 0, 0, 32, 0, 8, 8, 8, 1)
	var head_front := (img.get_region(_mc_face_rect(0, 0, 8, 8, 8, 0))) if has_outer_hat else _composite_face_grid(img, 0, 0, 32, 0, 8, 8, 8, 0, skip_eyewear_rows)
	var head_right := (img.get_region(_mc_face_rect(0, 0, 8, 8, 8, 3))) if has_outer_hat else _composite_face_grid(img, 0, 0, 32, 0, 8, 8, 8, 3, skip_eyewear_rows)
	var head_left := (img.get_region(_mc_face_rect(0, 0, 8, 8, 8, 2))) if has_outer_hat else _composite_face_grid(img, 0, 0, 32, 0, 8, 8, 8, 2, skip_eyewear_rows)

	var hair_samples: Array[Color] = []
	var all_crown_samples: Array[Color] = []
	for y in range(8):
		for x in range(8):
			var ct := head_top.get_pixel(x, y)
			if ct.a >= 0.5:
				all_crown_samples.append(ct)
				if _color_dist(ct, skin_tone) >= 0.075:
					hair_samples.append(ct)
			if y < 6:
				var cb := head_back.get_pixel(x, y)
				if cb.a >= 0.5:
					all_crown_samples.append(cb)
					if _color_dist(cb, skin_tone) >= 0.075:
						hair_samples.append(cb)
	for y in range(2):
		for x in range(8):
			var cf := head_front.get_pixel(x, y)
			if cf.a >= 0.5 and _color_dist(cf, skin_tone) >= 0.075:
				hair_samples.append(cf)

	var crown_dom := _dominant_color_from_samples(all_crown_samples, skin_tone)
	var is_full_head_skin := (hair_samples.size() < 52 or _color_dist(crown_dom, skin_tone) < 0.080)
	var hair_dye := Color(P.DYES[0])
	if not is_full_head_skin:
		hair_dye = _dominant_color_from_samples(hair_samples, Color(P.DYES[0]))
		if _color_dist(hair_dye, skin_tone) < 0.080:
			is_full_head_skin = true

	var fringe_rows_center := 0
	if not is_full_head_skin:
		for y in range(5):
			var hair_hits := 0
			for x in range(1, 7):
				var c := head_front.get_pixel(x, y)
				if c.a >= 0.5 and _color_dist(c, hair_dye) < 0.145 and _color_dist(c, skin_tone) >= 0.075:
					hair_hits += 1
			if hair_hits >= 2 and y <= fringe_rows_center:
				fringe_rows_center = y + 1

	var eye_min_y := 8
	var eye_max_y := -1
	var eye_mask: Array[bool] = []
	eye_mask.resize(64)
	eye_mask.fill(false)
	for y in range(2, 7):
		for x in range(1, 7):
			var c := head_front.get_pixel(x, y)
			if c.a < 0.5:
				continue
			var d_skin := _color_dist(c, skin_tone)
			var d_hair := _color_dist(c, hair_dye) if not is_full_head_skin else 9.0
			if d_skin < 0.080:
				continue
			if not is_full_head_skin and y < fringe_rows_center and d_hair < 0.135:
				continue
			var is_blush := (y >= 5 and (x <= 1 or x >= 6) and c.r > c.g + 0.08 and c.r > c.b + 0.06 and c.get_luminance() > 0.42)
			if is_blush:
				continue
			if y >= 6 and x >= 2 and x <= 5 and eye_max_y >= 0 and y > eye_max_y:
				continue
			eye_mask[y * 8 + x] = true
			eye_min_y = mini(eye_min_y, y)
			eye_max_y = maxi(eye_max_y, y)

	# Separate eyebrows from blinking eye pixels so brows never vanish when blinking!
	if not is_full_head_skin and eye_max_y >= 0:
		for x in range(1, 7):
			for y in range(2, 5):
				if eye_mask[y * 8 + x] and not eye_mask[(y + 1) * 8 + x]:
					var has_lower_eye := eye_mask[(y + 2) * 8 + x] or (y + 3 <= 6 and eye_mask[(y + 3) * 8 + x])
					if has_lower_eye:
						eye_mask[y * 8 + x] = false
			# Also check 3-row vertical stack where top row is a dark/hair-toned brow above bright sclera + iris
			var r0 := -1
			var r1 := -1
			for y in range(2, 7):
				if eye_mask[y * 8 + x]:
					if r0 < 0:
						r0 = y
					r1 = y
			if r0 >= 0 and (r1 - r0) >= 2:
				var top_c := head_front.get_pixel(x, r0)
				var has_sclera_below := false
				for sy in range(r0 + 1, r1 + 1):
					for sx in [maxi(1, x - 1), x, mini(6, x + 1)]:
						if eye_mask[sy * 8 + sx] and head_front.get_pixel(sx, sy).get_luminance() > 0.76:
							has_sclera_below = true
				if top_c.get_luminance() < 0.52 and has_sclera_below:
					eye_mask[r0 * 8 + x] = false
		eye_min_y = 8
		eye_max_y = -1
		for y in range(2, 7):
			for x in range(1, 7):
				if eye_mask[y * 8 + x]:
					eye_min_y = mini(eye_min_y, y)
					eye_max_y = maxi(eye_max_y, y)

	if is_full_head_skin:
		return {
			"is_full_head_skin": true,
			"hair_dye": hair_dye,
			"fringe_rows": 0,
			"back_hair_rows": 0,
			"front_shoulder_hair_rows": 0,
			"eye_min_y": eye_min_y,
			"eye_max_y": eye_max_y,
			"eye_mask": eye_mask,
			"bangs": (P.OPTIONS["bangs"] as Array).size() - 1,
			"sides": (P.OPTIONS["sides"] as Array).size() - 1,
			"rear": (P.OPTIONS["rear"] as Array).size() - 1,
			"locks": 0,
			"head_acc": {"glasses_id": "", "hat_id": "", "clip_id": "", "use_hat_ugc": false, "strip_outer_eyewear": false},
		}

	var torso_back := _composite_face_grid(img, 16, 16, 16, 32, 8, 12, 4, 1)
	var torso_front := _composite_face_grid(img, 16, 16, 16, 32, 8, 12, 4, 0)
	var back_hair_rows := 0
	var twintail_votes := 0
	var ponytail_votes := 0
	for ty in range(10):
		var row_hits := 0
		var edge_hits := 0
		var mid_hits := 0
		for tx in range(8):
			var tc := torso_back.get_pixel(tx, ty)
			if tc.a >= 0.5 and _color_dist(tc, hair_dye) < 0.135:
				row_hits += 1
				if tx <= 2 or tx >= 5:
					edge_hits += 1
				if tx >= 3 and tx <= 4:
					mid_hits += 1
		if row_hits >= 2 and ty <= back_hair_rows + 1:
			back_hair_rows = ty + 1
			if edge_hits >= 2 and mid_hits == 0:
				twintail_votes += 1
			elif mid_hits >= 2 and edge_hits == 0:
				ponytail_votes += 1

	var front_shoulder_rows := 0
	for ty in range(7):
		var sh_hits := 0
		for tx in [0, 1, 6, 7]:
			var fc := torso_front.get_pixel(tx, ty)
			if fc.a >= 0.5 and _color_dist(fc, hair_dye) < 0.125:
				sh_hits += 1
		if sh_hits >= 2 and ty <= front_shoulder_rows + 1:
			front_shoulder_rows = ty + 1

	var bangs_idx := 0
	if fringe_rows_center == 0:
		bangs_idx = 17
	elif eye_min_y <= 4:
		bangs_idx = 15 if fringe_rows_center <= 2 else 20
	else:
		var center_skin := 0
		for fx in [3, 4]:
			for fy in [1, 2, 3]:
				if _color_dist(head_front.get_pixel(fx, fy), skin_tone) < 0.095:
					center_skin += 1
		var left_hair := 0
		var right_hair := 0
		var cheek_locks := 0
		for fy in range(1, 4):
			for fx in range(0, 4):
				if _color_dist(head_front.get_pixel(fx, fy), hair_dye) < 0.14:
					right_hair += 1
			for fx in range(4, 8):
				if _color_dist(head_front.get_pixel(fx, fy), hair_dye) < 0.14:
					left_hair += 1
		for fy in range(4, 8):
			for fx in [0, 7]:
				if _color_dist(head_front.get_pixel(fx, fy), hair_dye) < 0.14:
					cheek_locks += 1
		if center_skin >= 2:
			bangs_idx = 5
		elif absi(left_hair - right_hair) >= 3:
			bangs_idx = 4
		elif cheek_locks >= 5:
			bangs_idx = 1
		else:
			bangs_idx = 0

	var side_low_hits := 0
	for sy in range(5, 8):
		for sx in range(8):
			if _color_dist(head_right.get_pixel(sx, sy), hair_dye) < 0.14:
				side_low_hits += 1
			if _color_dist(head_left.get_pixel(sx, sy), hair_dye) < 0.14:
				side_low_hits += 1

	var rear_idx := 4
	var sides_idx := 4
	var locks_idx := 0
	if back_hair_rows >= 5:
		rear_idx = 6
		sides_idx = 6 if front_shoulder_rows >= 2 else 8
	elif back_hair_rows >= 2:
		rear_idx = 5
		sides_idx = 5 if front_shoulder_rows >= 1 else 0
	else:
		if side_low_hits <= 8 and eye_min_y <= 4:
			rear_idx = 15
			sides_idx = 12
		else:
			rear_idx = 4
			sides_idx = 4

	if twintail_votes >= 2:
		locks_idx = 1
	elif ponytail_votes >= 2:
		locks_idx = 4

	return {
		"is_full_head_skin": false,
		"hair_dye": hair_dye,
		"fringe_rows": fringe_rows_center,
		"back_hair_rows": back_hair_rows,
		"front_shoulder_hair_rows": front_shoulder_rows,
		"eye_min_y": eye_min_y,
		"eye_max_y": eye_max_y,
		"eye_mask": eye_mask,
		"bangs": bangs_idx,
		"sides": sides_idx,
		"rear": rear_idx,
		"locks": locks_idx,
		"head_acc": head_acc,
	}


static func _build_face_and_skin_sheets(img: Image, is_slim: bool, skin_tone: Color, head_info: Dictionary) -> Dictionary:
	var skin_img := P.bare(skin_tone)
	var face_img := P.blank("face")
	var is_full_head := bool(head_info.get("is_full_head_skin", false))
	var hair_dye: Color = head_info.get("hair_dye", Color(P.DYES[0])) as Color
	var fringe_rows := int(head_info.get("fringe_rows", 0))
	var eye_mask: Array = head_info.get("eye_mask", []) as Array
	var eye_max_y := int(head_info.get("eye_max_y", -1))
	var head_acc: Dictionary = head_info.get("head_acc", {}) as Dictionary
	var strip_eyewear := bool(head_acc.get("strip_outer_eyewear", false))
	var has_outer_hat := not String(head_acc.get("hat_id", "")).is_empty() and bool(head_acc.get("use_hat_ugc", false))
	var skip_eyewear_rows := Vector2i(2, 5) if strip_eyewear else Vector2i(-1, -1)

	if is_full_head:
		for s in range(6):
			var comp := _composite_face_grid(img, 0, 0, 32, 0, 8, 8, 8, s)
			var dst_r := P.rect("skin", "头部", s)
			for my in range(8):
				var sy := (7 - my) if s == 5 else my
				for mx in range(8):
					var c := comp.get_pixel(mx, sy)
					var out_c := Atlas.sanitize_non_black(c) if c.a >= 0.5 else skin_tone
					skin_img.fill_rect(Rect2i(dst_r.position.x + mx * 2, dst_r.position.y + my * 2, 2, 2), out_c)
	else:
		# Preserve lower-cheek / mask / beard / whisker wraparound on 3D head left & right sides (y=4..7)!
		for side_s in [2, 3]:
			var side_comp := (img.get_region(_mc_face_rect(0, 0, 8, 8, 8, side_s))) if has_outer_hat else _composite_face_grid(img, 0, 0, 32, 0, 8, 8, 8, side_s, skip_eyewear_rows)
			var dst_side_r := P.rect("skin", "头部", side_s)
			for my_s in range(4, 8):
				var hair_thr := 0.095 if my_s >= 5 else 0.145
				for mx_s in range(8):
					var cs := side_comp.get_pixel(mx_s, my_s)
					if cs.a >= 0.5 and not _is_bare_skin_pixel(cs, skin_tone) and _color_dist(cs, skin_tone) >= 0.075 and _color_dist(cs, hair_dye) >= hair_thr:
						skin_img.fill_rect(Rect2i(dst_side_r.position.x + mx_s * 2, dst_side_r.position.y + my_s * 2, 2, 2), Atlas.sanitize_non_black(cs))

		# Check if hands (bottom row of arms) wear non-skin gloves
		var arm_w := 3 if is_slim else 4
		for side_i in range(2):
			var part_name := "右手" if side_i == 0 else "左手"
			var b_ox := 40 if side_i == 0 else 32
			var b_oy := 16 if side_i == 0 else 48
			var o_ox := 40 if side_i == 0 else 48
			var o_oy := 32 if side_i == 0 else 48
			var arm_front := _composite_face_grid(img, b_ox, b_oy, o_ox, o_oy, arm_w, 12, 4, 0)
			var glove_samples: Array[Color] = []
			for gx in range(arm_w):
				var gc := arm_front.get_pixel(gx, 11)
				if gc.a >= 0.5 and _color_dist(gc, skin_tone) >= 0.11:
					glove_samples.append(gc)
			if glove_samples.size() >= arm_w - 1 and not glove_samples.is_empty():
				var glove_c := _dominant_color_from_samples(glove_samples, skin_tone)
				for s in range(6):
					skin_img.fill_rect(P.rect("skin", part_name, s), glove_c)

	var head_front := (img.get_region(_mc_face_rect(0, 0, 8, 8, 8, 0))) if has_outer_hat else _composite_face_grid(img, 0, 0, 32, 0, 8, 8, 8, 0, skip_eyewear_rows)
	var lash_col := Atlas.sanitize_non_black(skin_tone.darkened(0.46).lerp(hair_dye.darkened(0.36), 0.35))
	var darkest_lash_lum := 9.0
	for my in range(8):
		for mx in range(8):
			var c := head_front.get_pixel(mx, my)
			if c.a < 0.5:
				continue
			var is_eye := (my * 8 + mx < eye_mask.size()) and bool(eye_mask[my * 8 + mx])
			if is_eye:
				var elab := _srgb_to_oklab(c)
				var e_chroma := sqrt(elab.y * elab.y + elab.z * elab.z)
				# Only adopt an eye pixel as closed lash tone if it is a genuinely dark, low-chroma pupil/lash!
				if c.get_luminance() < 0.25 and e_chroma < 0.085 and c.get_luminance() < darkest_lash_lum:
					darkest_lash_lum = c.get_luminance()
					lash_col = Atlas.sanitize_non_black(c.darkened(0.12))
			if is_full_head:
				if is_eye:
					face_img.fill_rect(Rect2i(mx * 2, my * 2, 2, 2), Atlas.sanitize_non_black(c))
				continue
			var d_skin := _color_dist(c, skin_tone)
			if d_skin < 0.055:
				continue
			var d_hair := _color_dist(c, hair_dye)
			var in_hair_zone := (my < maxi(2, fringe_rows)) or ((mx == 0 or mx == 7) and my < 6)
			if in_hair_zone and d_hair < 0.145 and not is_eye:
				continue
			face_img.fill_rect(Rect2i(mx * 2, my * 2, 2, 2), Atlas.sanitize_non_black(c))

	face_img.blit_rect(face_img, Rect2i(0, 0, 16, 16), Vector2i(16, 0))
	if eye_max_y >= 0:
		var col_max_y: Array[int] = [-1, -1, -1, -1, -1, -1, -1, -1]
		var col_rows: Array[int] = [0, 0, 0, 0, 0, 0, 0, 0]
		for mx in range(8):
			for my in range(8):
				if bool(eye_mask[my * 8 + mx]):
					col_max_y[mx] = maxi(col_max_y[mx], my)
					col_rows[mx] += 1
					var clear_c := skin_tone if is_full_head else Color.TRANSPARENT
					face_img.fill_rect(Rect2i(16 + mx * 2, my * 2, 2, 2), clear_c)
		var soft_lash_tip := Atlas.sanitize_non_black(lash_col.lerp(skin_tone, 0.28))
		for mx in range(8):
			if col_max_y[mx] >= 0:
				var ly := col_max_y[mx] * 2
				face_img.fill_rect(Rect2i(16 + mx * 2, ly, 2, 2), lash_col)
				# Widen 1-MC-column vertical anime eyes by +1 outer texel so closed eyes read as horizontal lashes!
				var has_l := (mx > 0 and col_max_y[mx - 1] >= 0)
				var has_r := (mx < 7 and col_max_y[mx + 1] >= 0)
				if not has_l and not has_r and col_rows[mx] >= 2 and not is_full_head:
					var ext_x := (mx * 2 - 1) if mx <= 3 else (mx * 2 + 2)
					if ext_x >= 1 and ext_x <= 14 and face_img.get_pixel(16 + ext_x, ly + 1).a < 0.5:
						face_img.fill_rect(Rect2i(16 + ext_x, ly, 1, 2), soft_lash_tip)

	return {
		"skin": skin_img,
		"face": face_img,
	}


static func _apply_mc_hair_shading_overlay(book: PaintBook, img: Image, skin_tone: Color, head_info: Dictionary) -> void:
	## Transfers multi-tone MC hair highlights / ombre tip gradients onto book.overlays["hair"] while preserving
	## MaiValley's sculpted 3D hair voxel shading (stays blank when MC hair is uniform single-tone).
	if bool(head_info.get("is_full_head_skin", false)):
		return
	var hair_dye: Color = head_info.get("hair_dye", Color(P.DYES[0])) as Color
	var head_acc: Dictionary = head_info.get("head_acc", {}) as Dictionary
	var has_outer_hat := not String(head_acc.get("hat_id", "")).is_empty() and bool(head_acc.get("use_hat_ugc", false))
	var h_top := (img.get_region(_mc_face_rect(0, 0, 8, 8, 8, 4))) if has_outer_hat else _composite_face_grid(img, 0, 0, 32, 0, 8, 8, 8, 4)
	var h_back := (img.get_region(_mc_face_rect(0, 0, 8, 8, 8, 1))) if has_outer_hat else _composite_face_grid(img, 0, 0, 32, 0, 8, 8, 8, 1)
	var t_back := _composite_face_grid(img, 16, 16, 16, 32, 8, 12, 4, 1)

	var crown_samples: Array[Color] = []
	var hi_samples: Array[Color] = []
	var tip_samples: Array[Color] = []
	var t_front := _composite_face_grid(img, 16, 16, 16, 32, 8, 12, 4, 0)
	var body_dom := _dominant_garment_color(t_front, 4, 12, skin_tone, hair_dye, false)
	for y in range(8):
		for x in range(8):
			var ct := h_top.get_pixel(x, y)
			if ct.a >= 0.5 and not _is_bare_skin_pixel(ct, skin_tone) and _color_dist(ct, skin_tone) >= 0.08:
				crown_samples.append(ct)
	for y in range(1, 4):
		for x in range(8):
			var cb := h_back.get_pixel(x, y)
			if cb.a >= 0.5 and not _is_bare_skin_pixel(cb, skin_tone) and _color_dist(cb, skin_tone) >= 0.08:
				if cb.get_luminance() > hair_dye.get_luminance() + 0.045:
					hi_samples.append(cb)
	# Sample lower head_back (y=5..7) + torso_back ombre hair tips (excluding torso fabric color)
	for y in range(5, 8):
		for x in range(8):
			var cb2 := h_back.get_pixel(x, y)
			if cb2.a >= 0.5 and not _is_bare_skin_pixel(cb2, skin_tone) and _color_dist(cb2, skin_tone) >= 0.08:
				tip_samples.append(cb2)
	for ty in range(0, 6):
		for tx in range(8):
			var tc := t_back.get_pixel(tx, ty)
			if tc.a >= 0.5 and not _is_bare_skin_pixel(tc, skin_tone) and _color_dist(tc, body_dom) >= 0.12:
				tip_samples.append(tc)

	var crown_c := _dominant_color_from_samples(crown_samples, hair_dye)
	var hi_c := _dominant_color_from_samples(hi_samples, hair_dye) if hi_samples.size() >= 3 else hair_dye
	var tip_c := _dominant_color_from_samples(tip_samples, hair_dye) if tip_samples.size() >= 3 else hair_dye
	if _color_dist(hi_c, hair_dye) < 0.048 and _color_dist(tip_c, hair_dye) < 0.055 and _color_dist(crown_c, hair_dye) < 0.048:
		return

	book.rebuild("hair")
	var base_hair: Image = book.bases.get("hair") as Image
	if base_hair == null or base_hair.is_invisible():
		return
	var ov_hair := P.blank("hair")
	var dye_lum := maxf(0.14, hair_dye.get_luminance())
	var bw := base_hair.get_width()
	var bh := base_hair.get_height()
	for y in range(bh):
		var v := float(y) / float(maxi(1, bh - 1))
		var grad_c := crown_c.lerp(hi_c, clampf(v / 0.32, 0.0, 1.0)) if v <= 0.32 else hi_c.lerp(tip_c, clampf((v - 0.32) / 0.68, 0.0, 1.0))
		for x in range(bw):
			var bc := base_hair.get_pixel(x, y)
			if bc.a < 0.5:
				continue
			# Head crown tile sits at x=48..63, y=0..15
			var target_c := crown_c if (x >= 48 and y < 16) else grad_c
			var shade := clampf(bc.get_luminance() / dye_lum, 0.72, 1.24)
			var out_c := Atlas.sanitize_non_black(Color(
				clampf(target_c.r * shade, 0.0, 1.0),
				clampf(target_c.g * shade, 0.0, 1.0),
				clampf(target_c.b * shade, 0.0, 1.0),
				1.0
			))
			if out_c.to_rgba32() != bc.to_rgba32():
				ov_hair.set_pixel(x, y, out_c)
	book.overlays["hair"] = ov_hair
	book.rebuild("hair")


static func _quantize_grid_to_design(grid: Image, target_dim: int) -> PackedInt32Array:
	## Resamples an arbitrary RGBA Image onto target_dim x target_dim and quantizes to FLAG_PALETTE_HEX (0..15)
	## using adaptive within-cluster shade relief + clean 2x2 ordered Bayer dithering for intermediate hues & pixel shading.
	_ensure_palette_cache()
	var gw := maxi(1, grid.get_width())
	var gh := maxi(1, grid.get_height())
	var total_px := target_dim * target_dim
	var raw_cols: Array[Color] = []
	var raw_labs: Array[Vector3] = []
	var init_q := PackedInt32Array()
	raw_cols.resize(total_px)
	raw_labs.resize(total_px)
	init_q.resize(total_px)

	var hist := PackedInt32Array()
	hist.resize(16)
	hist.fill(0)
	var lum_sums := PackedFloat32Array()
	var lum_mins := PackedFloat32Array()
	var lum_maxs := PackedFloat32Array()
	lum_sums.resize(16)
	lum_mins.resize(16)
	lum_maxs.resize(16)
	lum_sums.fill(0.0)
	lum_mins.fill(9.0)
	lum_maxs.fill(-9.0)

	for y in range(target_dim):
		var sy := clampi(int(floorf((float(y) + 0.5) / float(target_dim) * float(gh))), 0, gh - 1)
		for x in range(target_dim):
			var sx := clampi(int(floorf((float(x) + 0.5) / float(target_dim) * float(gw))), 0, gw - 1)
			var idx := y * target_dim + x
			var c := grid.get_pixel(sx, sy)
			var lab := _srgb_to_oklab(c)
			raw_cols[idx] = c
			raw_labs[idx] = lab
			var qi := _quantize_oklab_to_flag_idx(lab, sqrt(lab.y * lab.y + lab.z * lab.z))
			init_q[idx] = qi
			hist[qi] += 1
			lum_sums[qi] += lab.x
			lum_mins[qi] = minf(lum_mins[qi], lab.x)
			lum_maxs[qi] = maxf(lum_maxs[qi], lab.x)

	var dom_idx := 0
	var dom_cnt := -1
	for i in range(16):
		if hist[i] > dom_cnt:
			dom_cnt = hist[i]
			dom_idx = i
	var dom_src_l := (lum_sums[dom_idx] / float(maxi(1, dom_cnt))) if dom_cnt > 0 else -1.0
	var min_cluster_px := maxi(16, int(float(total_px) * 0.18))

	var out := PackedInt32Array()
	out.resize(total_px)
	for y in range(target_dim):
		for x in range(target_dim):
			var idx := y * target_dim + x
			var lab := raw_labs[idx]
			var src_c := sqrt(lab.y * lab.y + lab.z * lab.z)
			var b_qi := init_q[idx]
			var t_lab := lab
			# Within-cluster shade relief: expand subtle source pixel-art shading (e.g. mottled Creeper, denim folds, hoodie pockets)
			if hist[b_qi] >= min_cluster_px and (lum_maxs[b_qi] - lum_mins[b_qi]) >= 0.048:
				var mean_l := lum_sums[b_qi] / float(hist[b_qi])
				var adj_l := clampf(_pal_oklab[b_qi].x + (lab.x - mean_l) * 1.70, 0.14, 0.98)
				t_lab = Vector3(adj_l, lab.y, lab.z)

			var i1 := _quantize_oklab_to_flag_idx(t_lab, src_c, dom_idx, dom_src_l)
			var p1 := _pal_oklab[i1]
			var d1 := _oklab_dist(t_lab, p1)
			if d1 <= 0.036:
				out[idx] = i1
				continue

			# Evaluate clean 2x2 ordered Bayer mix with a close harmonic palette neighbor
			var best_i2 := -1
			var best_q4 := 0
			var best_dmix := d1
			for i2 in range(16):
				if i2 == i1:
					continue
				if src_c < 0.028 and _pal_chroma[i2] > 0.062:
					continue
				var p2 := _pal_oklab[i2]
				if absf(p1.x - p2.x) > 0.28 or _oklab_dist(p1, p2) > 0.30:
					continue
				# Forbid opponent-hue checkerboard dithering (e.g. brown + blue cancelling out to fake grey!):
				# require harmonious chroma proximity and non-opposing hue vectors.
				var d_ab := sqrt((p1.y - p2.y) * (p1.y - p2.y) + (p1.z - p2.z) * (p1.z - p2.z))
				if d_ab > 0.088:
					continue
				if _pal_chroma[i1] > 0.032 and _pal_chroma[i2] > 0.032 and (p1.y * p2.y + p1.z * p2.z) < 0.0:
					continue
				var vx := p2.x - p1.x
				var vy := p2.y - p1.y
				var vz := p2.z - p1.z
				var denom := vx * vx + 1.45 * (vy * vy + vz * vz)
				if denom <= 1e-5:
					continue
				var num := (t_lab.x - p1.x) * vx + 1.45 * ((t_lab.y - p1.y) * vy + (t_lab.z - p1.z) * vz)
				var q4 := clampi(int(roundf(clampf(num / denom, 0.0, 1.0) * 4.0)), 0, 4)
				if q4 <= 0 or q4 >= 4:
					continue
				var mix_lab := p1.lerp(p2, float(q4) * 0.25)
				var dmix := _oklab_dist(t_lab, mix_lab)
				if dmix < best_dmix:
					best_dmix = dmix
					best_i2 = i2
					best_q4 = q4

			if best_i2 >= 0 and best_dmix < d1 * 0.80:
				var lo_i := i1
				var hi_i := best_i2
				var hi_q4 := best_q4
				if _pal_oklab[lo_i].x > _pal_oklab[hi_i].x or (absf(_pal_oklab[lo_i].x - _pal_oklab[hi_i].x) < 1e-4 and lo_i > hi_i):
					lo_i = best_i2
					hi_i = i1
					hi_q4 = 4 - best_q4
				var b_thresh := BAYER_2X2[((y & 1) << 1) | (x & 1)]
				out[idx] = hi_i if b_thresh < hi_q4 else lo_i
			else:
				out[idx] = i1
	return out


static func _clean_torso_pixel(c: Color, tx: int, ty: int, fallback: Color, skin_tone: Color, hair_dye: Color, strip_hair_rows: int) -> Color:
	if c.a < 0.5:
		return fallback
	if ty <= 1 and tx >= 2 and tx <= 5 and _is_bare_skin_pixel(c, skin_tone):
		return fallback
	if strip_hair_rows > 0 and ty < strip_hair_rows and _color_dist(c, hair_dye) < 0.125:
		return fallback
	return c


static func _dominant_garment_color(grid: Image, y0: int, y1: int, skin_tone: Color, hair_dye: Color, skip_hair: bool) -> Color:
	var samples: Array[Color] = []
	var ymax := mini(grid.get_height(), y1)
	for y in range(maxi(0, y0), ymax):
		for x in range(grid.get_width()):
			var c := grid.get_pixel(x, y)
			if c.a < 0.5:
				continue
			if _is_bare_skin_pixel(c, skin_tone):
				continue
			if skip_hair and _color_dist(c, hair_dye) < 0.120:
				continue
			samples.append(c)
	if samples.is_empty():
		for y in range(maxi(0, y0), ymax):
			for x in range(grid.get_width()):
				var c2 := grid.get_pixel(x, y)
				if c2.a >= 0.5:
					samples.append(c2)
	return _dominant_color_from_samples(samples, Color("faf4e6"))


static func _detect_back_accessory(img: Image, skin_tone: Color, head_info: Dictionary) -> Dictionary:
	## Detects 2nd-layer backpacks, capes, or waist bows painted on Jacket Back (32..39, 36..47) when Jacket Front is sparse.
	var jacket_front_op := _count_opaque_in_rect(img, _mc_face_rect(16, 32, 8, 12, 4, 0))
	if jacket_front_op > 10:
		return {"back_gid": "", "back_pixels": PackedInt32Array()}
	var is_full_head := bool(head_info.get("is_full_head_skin", false))
	var hair_dye: Color = head_info.get("hair_dye", Color(P.DYES[0])) as Color
	var jb := img.get_region(_mc_face_rect(16, 32, 8, 12, 4, 1))
	var tb_base := img.get_region(_mc_face_rect(16, 16, 8, 12, 4, 1))
	var base_dom := _dominant_garment_color(tb_base, 2, 11, skin_tone, hair_dye, not is_full_head)

	var valid_pts: Array[Vector2i] = []
	var samples: Array[Color] = []
	var min_x := 8
	var max_x := -1
	var min_y := 12
	var max_y := -1
	for y in range(12):
		for x in range(8):
			var c := jb.get_pixel(x, y)
			if c.a < 0.5:
				continue
			if not is_full_head and (_color_dist(c, hair_dye) < 0.135 or _color_dist(c, skin_tone) < 0.085):
				continue
			if _color_dist(c, base_dom) < 0.065:
				continue
			valid_pts.append(Vector2i(x, y))
			samples.append(c)
			min_x = mini(min_x, x)
			max_x = maxi(max_x, x)
			min_y = mini(min_y, y)
			max_y = maxi(max_y, y)

	if valid_pts.size() < 14:
		return {"back_gid": "", "back_pixels": PackedInt32Array()}

	var back_gid := "back_backpack"
	var span_w := max_x - min_x + 1
	var span_h := max_y - min_y + 1
	if max_y >= 9 and span_w >= 6 and span_h >= 8:
		back_gid = "back_cape"
	elif span_h <= 5 and min_y >= 4:
		back_gid = "back_bow"

	var fb := _dominant_color_from_samples(samples, Color("876652"))
	var sub_im := Image.create_empty(maxi(1, span_w), maxi(1, span_h), false, Image.FORMAT_RGBA8)
	sub_im.fill(fb)
	for pt in valid_pts:
		sub_im.set_pixel(pt.x - min_x, pt.y - min_y, jb.get_pixel(pt.x, pt.y))
	return {
		"back_gid": back_gid,
		"back_kind": "s16",
		"back_pixels": _quantize_grid_to_design(sub_im, 16),
	}


static func _build_outfit_canvas_32(img: Image, is_slim: bool, skin_tone: Color, head_info: Dictionary) -> Dictionary:
	var arm_w := 3 if is_slim else 4
	var is_full_head := bool(head_info.get("is_full_head_skin", false))
	var hair_dye: Color = head_info.get("hair_dye", Color(P.DYES[0])) as Color
	var sh_hair_rows := 0 if is_full_head else int(head_info.get("front_shoulder_hair_rows", 0))

	var torso_front := _composite_face_grid(img, 16, 16, 16, 32, 8, 12, 4, 0)
	var jacket_front_op := _count_opaque_in_rect(img, _mc_face_rect(16, 32, 8, 12, 4, 0))
	var r_arm_front := _composite_face_grid(img, 40, 16, 40, 32, arm_w, 12, 4, 0)
	var r_arm_outer := _composite_face_grid(img, 40, 16, 40, 32, arm_w, 12, 4, 3) # width = d = 4
	var l_arm_front := _composite_face_grid(img, 32, 48, 48, 48, arm_w, 12, 4, 0)
	var l_arm_outer := _composite_face_grid(img, 32, 48, 48, 48, arm_w, 12, 4, 2) # width = d = 4

	var forearm_skin_hits := 0
	var forearm_total := 0
	if not is_full_head:
		for ay in range(5, 10):
			for ax in range(arm_w):
				var rc := r_arm_front.get_pixel(ax, ay)
				var lc := l_arm_front.get_pixel(ax, ay)
				if rc.a >= 0.5:
					forearm_total += 1
					if _is_bare_skin_pixel(rc, skin_tone):
						forearm_skin_hits += 1
				if lc.a >= 0.5:
					forearm_total += 1
					if _is_bare_skin_pixel(lc, skin_tone):
						forearm_skin_hits += 1
	var is_short_sleeve := (not is_full_head) and forearm_total > 0 and (float(forearm_skin_hits) / float(forearm_total) >= 0.55)
	var body_fb := _dominant_garment_color(torso_front, maxi(3, sh_hair_rows), 12, skin_tone, hair_dye, false)
	var r_slv_fb := _dominant_garment_color(r_arm_front, 0, 4 if is_short_sleeve else 6, skin_tone, hair_dye, false)

	# Detect richer starter silhouettes: cropped jacket, open coat, hoodie (folded back hood), sweater vest, or tee!
	var garment_id := "base_daily"
	if not is_short_sleeve:
		var midriff_skin := 0
		var upper_inner_samples: Array[Color] = []
		for uy in range(3, 7):
			for ux in [3, 4]:
				var uc := torso_front.get_pixel(ux, uy)
				if uc.a >= 0.5:
					upper_inner_samples.append(uc)
		var upper_inner_c := _dominant_color_from_samples(upper_inner_samples, body_fb)
		if not is_full_head:
			for my in [10, 11]:
				for mx in range(2, 6):
					var mc_px := torso_front.get_pixel(mx, my)
					if _is_bare_skin_pixel(mc_px, skin_tone) and _color_dist(mc_px, upper_inner_c) >= 0.065:
						midriff_skin += 1
		var flank_cols: Array[Color] = []
		var center_cols: Array[Color] = []
		for ty_chk in range(3, 10):
			for fx_chk in [0, 1, 6, 7]:
				var fc_k := torso_front.get_pixel(fx_chk, ty_chk)
				if fc_k.a >= 0.5:
					flank_cols.append(fc_k)
			for cx_chk in [3, 4]:
				var cc_k := torso_front.get_pixel(cx_chk, ty_chk)
				if cc_k.a >= 0.5:
					center_cols.append(cc_k)
		var is_open_front := jacket_front_op >= 28 or (
			not flank_cols.is_empty() and not center_cols.is_empty()
			and _color_dist(_dominant_color_from_samples(flank_cols, body_fb), _dominant_color_from_samples(center_cols, body_fb)) >= 0.165
		)
		# Check for folded hood on upper Jacket Back (2nd layer y=0..4, x=1..6) while lower Jacket Back (y=7..11) is open
		var jb_hood_op := 0
		var jb_lower_op := 0
		var jb_r := _mc_face_rect(16, 32, 8, 12, 4, 1)
		for hy in range(5):
			for hx in range(1, 7):
				var hc := img.get_pixel(jb_r.position.x + hx, jb_r.position.y + hy)
				if hc.a >= 0.5 and (is_full_head or _color_dist(hc, body_fb) < 0.18 or _color_dist(hc, hair_dye) >= 0.135):
					jb_hood_op += 1
		for ly in range(7, 12):
			for lx in range(8):
				if img.get_pixel(jb_r.position.x + lx, jb_r.position.y + ly).a >= 0.5:
					jb_lower_op += 1
		var has_back_hood := (jb_hood_op >= 10 and jb_lower_op <= 10)

		if is_open_front:
			garment_id = "top_cropped_jacket" if midriff_skin >= 4 else "coat_post"
		elif has_back_hood:
			garment_id = "hoodie_casual"
		elif not is_full_head and _color_dist(r_slv_fb, body_fb) >= 0.165:
			garment_id = "vest_shirt"
		else:
			garment_id = "top_long_tee"

	var canvas := Image.create_empty(32, 32, false, Image.FORMAT_RGBA8)
	canvas.fill(body_fb)

	# Center 16x32 (x=8..23): MC Torso+Jacket Front (8x12 -> 16x32, exact 2x width!)
	for y in range(32):
		var ty := clampi(int(floorf((float(y) + 0.5) / 32.0 * 12.0)), 0, 11)
		for x in range(16):
			var tx := clampi(x / 2, 0, 7)
			var raw_c := torso_front.get_pixel(tx, ty)
			var c := raw_c if is_full_head else _clean_torso_pixel(raw_c, tx, ty, body_fb, skin_tone, hair_dye, sh_hair_rows)
			canvas.set_pixel(8 + x, y, c)

	# Sleeves unwrap BOTH Outer face (4px) and Front face (4px) across 8px sleeve strips:
	# Right Sleeve: x=0..3 Outer (side=3), x=4..7 Front (side=0)
	# Left Sleeve:  x=24..27 Front (side=0), x=28..31 Outer (side=2)
	var up_end := 4 if is_short_sleeve else 6
	var lo_start := 0 if is_short_sleeve else 5
	var lo_end := 4 if is_short_sleeve else 10
	for side_i in range(2):
		var arm_fr := r_arm_front if side_i == 0 else l_arm_front
		var arm_ou := r_arm_outer if side_i == 0 else l_arm_outer
		var slv_fb := _dominant_garment_color(arm_fr, 0, up_end, skin_tone, hair_dye, false)
		var x_ou := 0 if side_i == 0 else 28
		var x_fr := 4 if side_i == 0 else 24
		for y in range(16):
			var ay := clampi(int(floorf((float(y) + 0.5) / 16.0 * float(up_end))), 0, up_end - 1)
			for x in range(4):
				var ax_ou := clampi(int(floorf((float(x) + 0.5) / 4.0 * float(arm_ou.get_width()))), 0, arm_ou.get_width() - 1)
				var ax_fr := clampi(int(floorf((float(x) + 0.5) / 4.0 * float(arm_fr.get_width()))), 0, arm_fr.get_width() - 1)
				var co := arm_ou.get_pixel(ax_ou, ay)
				var cf := arm_fr.get_pixel(ax_fr, ay)
				if co.a < 0.5 or (not is_full_head and _is_bare_skin_pixel(co, skin_tone)):
					co = slv_fb
				if cf.a < 0.5 or (not is_full_head and _is_bare_skin_pixel(cf, skin_tone)):
					cf = slv_fb
				canvas.set_pixel(x_ou + x, y, co)
				canvas.set_pixel(x_fr + x, y, cf)
		for y in range(16):
			var ay2 := clampi(lo_start + int(floorf((float(y) + 0.5) / 16.0 * float(maxi(1, lo_end - lo_start)))), 0, 11)
			for x in range(4):
				var ax_ou2 := clampi(int(floorf((float(x) + 0.5) / 4.0 * float(arm_ou.get_width()))), 0, arm_ou.get_width() - 1)
				var ax_fr2 := clampi(int(floorf((float(x) + 0.5) / 4.0 * float(arm_fr.get_width()))), 0, arm_fr.get_width() - 1)
				var co2 := arm_ou.get_pixel(ax_ou2, ay2)
				var cf2 := arm_fr.get_pixel(ax_fr2, ay2)
				if co2.a < 0.5 or (not is_full_head and _is_bare_skin_pixel(co2, skin_tone)):
					co2 = slv_fb
				if cf2.a < 0.5 or (not is_full_head and _is_bare_skin_pixel(cf2, skin_tone)):
					cf2 = slv_fb
				canvas.set_pixel(x_ou + x, 16 + y, co2)
				canvas.set_pixel(x_fr + x, 16 + y, cf2)

	return {
		"garment_id": garment_id,
		"kind": "p32",
		"pixels": _quantize_grid_to_design(canvas, 32),
		"canvas": canvas,
	}


static func _detect_shoe_split_y(r_leg: Image, l_leg: Image, skin_tone: Color, is_full_head: bool) -> int:
	var bot_samples: Array[Color] = []
	for lx in range(4):
		var rc := r_leg.get_pixel(lx, 11)
		var lc := l_leg.get_pixel(lx, 11)
		if rc.a >= 0.5:
			bot_samples.append(rc)
		if lc.a >= 0.5:
			bot_samples.append(lc)
	var shoe_c := _dominant_color_from_samples(bot_samples, Color("422a2d"))
	if not is_full_head and _is_bare_skin_pixel(shoe_c, skin_tone):
		return 12

	# Compare against nearest non-shoe upper/calf reference (handling stockings cleanly!)
	var ref_samples: Array[Color] = []
	for ly in range(6, 10):
		for lx in range(4):
			var rc_s := r_leg.get_pixel(lx, ly)
			var lc_s := l_leg.get_pixel(lx, ly)
			if rc_s.a >= 0.5 and _color_dist(rc_s, shoe_c) >= 0.075:
				ref_samples.append(rc_s)
			if lc_s.a >= 0.5 and _color_dist(lc_s, shoe_c) >= 0.075:
				ref_samples.append(lc_s)
	if ref_samples.is_empty():
		for ly in range(2, 6):
			for lx in range(4):
				var rc2 := r_leg.get_pixel(lx, ly)
				var lc2 := l_leg.get_pixel(lx, ly)
				if rc2.a >= 0.5:
					ref_samples.append(rc2)
				if lc2.a >= 0.5:
					ref_samples.append(lc2)
	var pants_c := _dominant_color_from_samples(ref_samples, shoe_c)
	if _color_dist(shoe_c, pants_c) < 0.055:
		return 10

	var split_y := 10
	for y in range(10, 5, -1):
		var match_shoe := 0
		for lx in range(4):
			if _color_dist(r_leg.get_pixel(lx, y), shoe_c) < _color_dist(r_leg.get_pixel(lx, y), pants_c):
				match_shoe += 1
			if _color_dist(l_leg.get_pixel(lx, y), shoe_c) < _color_dist(l_leg.get_pixel(lx, y), pants_c):
				match_shoe += 1
		if match_shoe >= 5:
			split_y = y
		else:
			break
	return clampi(split_y, 6, 11)


static func _build_bottom_and_shoes_designs(img: Image, skin_tone: Color, head_info: Dictionary) -> Dictionary:
	var is_full_head := bool(head_info.get("is_full_head_skin", false))
	var hair_dye: Color = head_info.get("hair_dye", Color(P.DYES[0])) as Color
	var r_leg := _composite_face_grid(img, 0, 16, 0, 32, 4, 12, 4, 0)
	var l_leg := _composite_face_grid(img, 16, 48, 0, 48, 4, 12, 4, 0)
	var torso_front := _composite_face_grid(img, 16, 16, 16, 32, 8, 12, 4, 0)

	var shoe_y := _detect_shoe_split_y(r_leg, l_leg, skin_tone, is_full_head)

	# Detect bare thigh gap (zettai ryouiki: skirt/shorts at y=0..gap_start-1, bare thigh skin at gap_start..gap_end-1,
	# followed by either stockings + shoes when gap_end < shoe_y, or boots when gap_end == shoe_y!)
	var gap_start := -1
	var gap_end := -1
	if not is_full_head:
		for ly in range(2, mini(10, shoe_y)):
			var row_skin := 0
			for lx in range(4):
				if _is_bare_skin_pixel(r_leg.get_pixel(lx, ly), skin_tone):
					row_skin += 1
				if _is_bare_skin_pixel(l_leg.get_pixel(lx, ly), skin_tone):
					row_skin += 1
			if row_skin >= 5:
				if gap_start < 0:
					gap_start = ly
				gap_end = ly + 1
			elif gap_start >= 0:
				break

	var mid_skin_hits := 0
	var mid_total := 0
	if not is_full_head:
		for ly in range(4, maxi(5, shoe_y)):
			for lx in range(4):
				mid_total += 2
				if _is_bare_skin_pixel(r_leg.get_pixel(lx, ly), skin_tone):
					mid_skin_hits += 1
				if _is_bare_skin_pixel(l_leg.get_pixel(lx, ly), skin_tone):
					mid_skin_hits += 1

	var has_knee_socks := (gap_start >= 2 and gap_end > gap_start and gap_end < shoe_y and shoe_y < 12)
	var is_shorts := has_knee_socks or ((not is_full_head) and mid_total > 0 and (float(mid_skin_hits) / float(mid_total) >= 0.50))
	var pants_outer_top := _count_opaque_in_rect(img, Rect2i(4, 36, 4, 5)) + _count_opaque_in_rect(img, Rect2i(4, 52, 4, 5))
	var bottom_gid := "pants_long"
	if is_shorts:
		bottom_gid = "skirt_pleated" if (pants_outer_top >= 16 or has_knee_socks) else "pants_short"

	var leg_end_y := (maxi(2, gap_start) if gap_start >= 2 else 4) if is_shorts else maxi(4, shoe_y)
	var pants_fb := _dominant_garment_color(r_leg, 0, leg_end_y, skin_tone, hair_dye, false)
	var bot_canvas := Image.create_empty(32, 32, false, Image.FORMAT_RGBA8)
	bot_canvas.fill(pants_fb)

	for y in range(11):
		var use_torso_belt := (y < 4)
		var ly := clampi(y / 4, 0, maxi(0, mini(2, leg_end_y - 1)))
		for x in range(32):
			var c := pants_fb
			if use_torso_belt:
				var tx := clampi(x / 4, 0, 7)
				var tc := torso_front.get_pixel(tx, 11)
				var leg0 := r_leg.get_pixel(clampi(tx, 0, 3), 0) if tx < 4 else l_leg.get_pixel(clampi(tx - 4, 0, 3), 0)
				c = tc if (tc.a >= 0.5 and not _is_bare_skin_pixel(tc, skin_tone)) else leg0
			else:
				c = r_leg.get_pixel(clampi(x / 4, 0, 3), ly) if x < 16 else l_leg.get_pixel(clampi((x - 16) / 4, 0, 3), ly)
			if c.a < 0.5 or (not is_full_head and _is_bare_skin_pixel(c, skin_tone)):
				c = pants_fb
			bot_canvas.set_pixel(x, y, c)

	var shaft_y0 := 0 if is_shorts else 1
	var shaft_span := maxi(1, leg_end_y - shaft_y0)
	for y in range(11, 32):
		var ly2 := clampi(shaft_y0 + int(floorf((float(y - 11) + 0.5) / 21.0 * float(shaft_span))), 0, leg_end_y - 1)
		for x in range(32):
			var c2 := r_leg.get_pixel(clampi(x / 4, 0, 3), ly2) if x < 16 else l_leg.get_pixel(clampi((x - 16) / 4, 0, 3), ly2)
			if c2.a < 0.5 or (not is_full_head and _is_bare_skin_pixel(c2, skin_tone)):
				c2 = pants_fb
			bot_canvas.set_pixel(x, y, c2)

	var shoes_gid := "shoes_barefoot"
	var shoes_px := PackedInt32Array()
	if shoe_y < 12:
		if has_knee_socks:
			shoes_gid = "shoes_knee_socks"
		elif shoe_y <= 7:
			shoes_gid = "shoes_mid_boots"
		elif shoe_y <= 9:
			shoes_gid = "shoes_boots"
		else:
			var toe_skin := 0
			if not is_full_head:
				for lx_t in range(4):
					if _is_bare_skin_pixel(r_leg.get_pixel(lx_t, 10), skin_tone):
						toe_skin += 1
					if _is_bare_skin_pixel(l_leg.get_pixel(lx_t, 10), skin_tone):
						toe_skin += 1
			shoes_gid = "shoes_sandals" if toe_skin >= 3 else "shoes_canvas"

		var shoe_canvas := Image.create_empty(16, 16, false, Image.FORMAT_RGBA8)
		var shoe_fb := _dominant_garment_color(r_leg, shoe_y, 12, skin_tone, hair_dye, false)
		var sock_y0 := gap_end if has_knee_socks else maxi(0, shoe_y - 1)
		var sock_y1 := maxi(sock_y0 + 1, shoe_y)
		var sock_samples: Array[Color] = []
		for sy_chk in range(sock_y0, sock_y1):
			for sx_chk in range(4):
				var rc_k := r_leg.get_pixel(sx_chk, sy_chk)
				if rc_k.a >= 0.5 and (is_full_head or not _is_bare_skin_pixel(rc_k, skin_tone)):
					sock_samples.append(rc_k)
		# When bare knees sit directly above boots (no sock pixels), keep boot shaft in boot leather color (shoe_fb)!
		var sock_fb := _dominant_color_from_samples(sock_samples, shoe_fb) if not sock_samples.is_empty() else shoe_fb
		shoe_canvas.fill(shoe_fb)
		# Upper half (y=0..7): stocking / sock / boot cuff
		var sock_span := maxi(1, sock_y1 - sock_y0)
		for y in range(8):
			var sy := clampi(sock_y0 + int(floorf((float(y) + 0.5) / 8.0 * float(sock_span))), 0, 11)
			for x in range(16):
				var sc := r_leg.get_pixel(clampi(x / 4, 0, 3), sy) if x < 8 else l_leg.get_pixel(clampi((x - 8) / 2, 0, 3), sy)
				if sc.a < 0.5 or (not is_full_head and _is_bare_skin_pixel(sc, skin_tone)):
					sc = sock_fb
				shoe_canvas.set_pixel(x, y, sc)
		# Lower half (y=8..15): shoe vamp & sole
		var shoe_span := maxi(1, 12 - shoe_y)
		for y in range(8, 16):
			var sy2 := clampi(shoe_y + int(floorf((float(y - 8) + 0.5) / 8.0 * float(shoe_span))), 0, 11)
			for x in range(16):
				var sc2 := r_leg.get_pixel(clampi(x / 4, 0, 3), sy2)
				if sc2.a < 0.5 or (not is_full_head and shoes_gid != "shoes_sandals" and _is_bare_skin_pixel(sc2, skin_tone)):
					sc2 = shoe_fb
				shoe_canvas.set_pixel(x, y, sc2)
		shoes_px = _quantize_grid_to_design(shoe_canvas, 16)

	return {
		"bottom_gid": bottom_gid,
		"bottom_kind": "p32",
		"bottom_pixels": _quantize_grid_to_design(bot_canvas, 32),
		"shoes_gid": shoes_gid,
		"shoes_kind": "s16",
		"shoes_pixels": shoes_px,
	}


static func _build_hat_design_pixels(img: Image, dim: int) -> PackedInt32Array:
	var hat_front_op := _count_opaque_in_rect(img, Rect2i(40, 8, 8, 8)) + _count_opaque_in_rect(img, Rect2i(40, 0, 8, 8)) + _count_opaque_in_rect(img, Rect2i(32, 8, 8, 8))
	var ox := 32 if hat_front_op >= 12 else 0
	var h_top := img.get_region(_mc_face_rect(ox, 0, 8, 8, 8, 4))
	var h_front := img.get_region(_mc_face_rect(ox, 0, 8, 8, 8, 0))
	var h_right := img.get_region(_mc_face_rect(ox, 0, 8, 8, 8, 3))
	var samples: Array[Color] = []
	for src_im in [h_top, h_front, h_right]:
		for y in range(8):
			for x in range(8):
				var c := (src_im as Image).get_pixel(x, y)
				if c.a >= 0.5:
					samples.append(c)
	var fb := _dominant_color_from_samples(samples, Color("5e7eb2"))
	if ox == 32:
		for y in range(8):
			for x in range(8):
				if h_top.get_pixel(x, y).a < 0.5:
					h_top.set_pixel(x, y, fb)
				if h_front.get_pixel(x, y).a < 0.5:
					var side_c := h_right.get_pixel(x, y)
					h_front.set_pixel(x, y, side_c if side_c.a >= 0.5 else fb)
	var hat_canvas := Image.create_empty(dim, dim, false, Image.FORMAT_RGBA8)
	var crown_lim := int(roundf(float(dim) * 0.25))
	for y in range(dim):
		for x in range(dim):
			var hx := clampi(int(floorf((float(x) + 0.5) / float(dim) * 8.0)), 0, 7)
			if y < crown_lim:
				var hy_t := clampi(int(floorf((float(y) + 0.5) / float(maxi(1, crown_lim)) * 8.0)), 0, 7)
				hat_canvas.set_pixel(x, y, h_top.get_pixel(hx, hy_t))
			else:
				var hy_f := clampi(int(floorf((float(y - crown_lim) + 0.5) / float(maxi(1, dim - crown_lim)) * 8.0)), 0, 7)
				hat_canvas.set_pixel(x, y, h_front.get_pixel(hx, hy_f))
	return _quantize_grid_to_design(hat_canvas, dim)


static func extract_slot_design_from_mc_skin(raw: Image, slot_id: String, prefer_kind: String = "p32") -> Dictionary:
	## Extracts a single wearable slot's pattern (outfit / bottom / hat / shoes / back) directly for IsleDesignModal.
	if not is_minecraft_skin(raw):
		return {"ok": false, "reason": "not_mc_skin"}
	var norm := normalize_mc_skin(raw)
	var img: Image = norm["img"] as Image
	var is_slim := bool(norm["is_slim"])
	var skin_tone := extract_skin_tone(img, is_slim)
	var head_info := _analyze_head_and_hair(img, skin_tone)
	var dim := 16 if prefer_kind == "s16" else 32
	var use_kind := "s16" if dim == 16 else "p32"

	match slot_id:
		"outfit":
			var out_d := _build_outfit_canvas_32(img, is_slim, skin_tone, head_info)
			var px: PackedInt32Array = out_d["pixels"] as PackedInt32Array
			if dim == 16:
				px = IsleDesignsScript.downsample_32_to_16(px)
			return {"ok": true, "kind": use_kind, "pixels": px, "garment_id": String(out_d["garment_id"]), "label": "MC上装"}
		"bottom":
			var bot_d := _build_bottom_and_shoes_designs(img, skin_tone, head_info)
			var px_b: PackedInt32Array = bot_d["bottom_pixels"] as PackedInt32Array
			if dim == 16:
				px_b = IsleDesignsScript.downsample_32_to_16(px_b)
			return {"ok": true, "kind": use_kind, "pixels": px_b, "garment_id": String(bot_d["bottom_gid"]), "label": "MC下装"}
		"shoes":
			var sh_d := _build_bottom_and_shoes_designs(img, skin_tone, head_info)
			var px_s: PackedInt32Array = sh_d["shoes_pixels"] as PackedInt32Array
			if px_s.is_empty():
				var bare_im := Image.create_empty(16, 16, false, Image.FORMAT_RGBA8)
				bare_im.fill(skin_tone)
				px_s = _quantize_grid_to_design(bare_im, 16)
			if dim == 32:
				px_s = IsleDesignsScript.upscale_16_to_32(px_s)
			var sh_gid := String(sh_d["shoes_gid"])
			if sh_gid == "shoes_barefoot":
				sh_gid = "shoes_canvas"
			return {"ok": true, "kind": use_kind, "pixels": px_s, "garment_id": sh_gid, "label": "MC鞋袜"}
		"hat":
			var head_acc: Dictionary = head_info.get("head_acc", {}) as Dictionary
			var h_gid := String(head_acc.get("hat_id", ""))
			if h_gid.is_empty():
				h_gid = "cap_casual"
			return {"ok": true, "kind": use_kind, "pixels": _build_hat_design_pixels(img, dim), "garment_id": h_gid, "label": "MC帽饰"}
		"back":
			var back_d := _detect_back_accessory(img, skin_tone, head_info)
			if not String(back_d.get("back_gid", "")).is_empty():
				var px_bk := back_d["back_pixels"] as PackedInt32Array
				if dim == 32:
					px_bk = IsleDesignsScript.upscale_16_to_32(px_bk)
				return {"ok": true, "kind": use_kind, "pixels": px_bk, "garment_id": String(back_d["back_gid"]), "label": "MC背饰"}
			var torso_back := _composite_face_grid(img, 16, 16, 16, 32, 8, 12, 4, 1)
			return {"ok": true, "kind": use_kind, "pixels": _quantize_grid_to_design(torso_back, dim), "garment_id": "back_cape", "label": "MC背饰"}
	return {"ok": false, "reason": "unsupported_slot"}


static func extract_full_outfit_from_mc_skin(raw: Image) -> Dictionary:
	## Extracts ONLY clothing & accessory silhouettes + IsleDesigns decals from a Minecraft skin
	## (used both by full character import and by Home Wardrobe outfit-only import).
	if not is_minecraft_skin(raw):
		return {"ok": false, "reason": "not_mc_skin"}
	var norm := normalize_mc_skin(raw)
	var img: Image = norm["img"] as Image
	var is_slim := bool(norm["is_slim"])
	var skin_tone := extract_skin_tone(img, is_slim)
	var head_info := _analyze_head_and_hair(img, skin_tone)
	return _assemble_outfit_and_accessories(img, is_slim, skin_tone, head_info, norm)


static func _assemble_outfit_and_accessories(img: Image, is_slim: bool, skin_tone: Color, head_info: Dictionary, norm: Dictionary) -> Dictionary:
	var out_d := _build_outfit_canvas_32(img, is_slim, skin_tone, head_info)
	var bot_d := _build_bottom_and_shoes_designs(img, skin_tone, head_info)
	var back_d := _detect_back_accessory(img, skin_tone, head_info)
	var head_acc: Dictionary = head_info.get("head_acc", {}) as Dictionary

	var out_gid := String(out_d["garment_id"])
	var bot_gid := String(bot_d["bottom_gid"])
	var sh_gid := String(bot_d["shoes_gid"])
	var hat_gid := String(head_acc.get("hat_id", ""))
	var gl_gid := String(head_acc.get("glasses_id", ""))
	var cl_gid := String(head_acc.get("clip_id", ""))
	var back_gid := String(back_d.get("back_gid", ""))

	var ugc_by_slot: Dictionary = {}
	var garment_by_slot: Dictionary = {
		"outfit": out_gid,
		"bottom": bot_gid,
		"shoes": sh_gid,
	}

	var out_hex := IsleDesignsScript._px_arr_to_hex(out_d["pixels"] as PackedInt32Array, 32)
	ugc_by_slot["outfit"] = {"garment_id": out_gid, "ugc": {"kind": "p32", "px": out_hex}, "name": "MC上装"}

	var bot_hex := IsleDesignsScript._px_arr_to_hex(bot_d["bottom_pixels"] as PackedInt32Array, 32)
	ugc_by_slot["bottom"] = {"garment_id": bot_gid, "ugc": {"kind": "p32", "px": bot_hex}, "name": "MC下装"}

	var sh_px: PackedInt32Array = bot_d["shoes_pixels"] as PackedInt32Array
	if sh_gid != "shoes_barefoot" and not sh_px.is_empty():
		var sh_hex := IsleDesignsScript._px_arr_to_hex(sh_px, 16)
		ugc_by_slot["shoes"] = {"garment_id": sh_gid, "ugc": {"kind": "s16", "px": sh_hex}, "name": "MC鞋袜"}

	if not hat_gid.is_empty():
		garment_by_slot["hat"] = hat_gid
		if bool(head_acc.get("use_hat_ugc", false)):
			var hat_px := _build_hat_design_pixels(img, 16)
			var hat_hex := IsleDesignsScript._px_arr_to_hex(hat_px, 16)
			ugc_by_slot["hat"] = {"garment_id": hat_gid, "ugc": {"kind": "s16", "px": hat_hex}, "name": "MC帽饰"}

	if not gl_gid.is_empty():
		garment_by_slot["glasses"] = gl_gid
	if not cl_gid.is_empty():
		garment_by_slot["clip"] = cl_gid
	if not back_gid.is_empty():
		garment_by_slot["back"] = back_gid
		var bk_px: PackedInt32Array = back_d.get("back_pixels", PackedInt32Array()) as PackedInt32Array
		if not bk_px.is_empty():
			var bk_hex := IsleDesignsScript._px_arr_to_hex(bk_px, 16)
			ugc_by_slot["back"] = {"garment_id": back_gid, "ugc": {"kind": "s16", "px": bk_hex}, "name": "MC背饰"}

	return {
		"ok": true,
		"is_slim": is_slim,
		"was_legacy": bool(norm.get("was_legacy", false)),
		"is_full_head_skin": bool(head_info.get("is_full_head_skin", false)),
		"ugc_by_slot": ugc_by_slot,
		"garment_by_slot": garment_by_slot,
		"skin_tone": skin_tone,
		"head_info": head_info,
	}


static func apply_mc_skin_to_book_and_styles(book: PaintBook, raw: Image, include_clothes: bool = true) -> Dictionary:
	## Applies a Minecraft skin onto a VoxelPaintBook (skin tone, 1:1 voxel face + blink, 3D hair + highlights)
	## and returns the matching starter garment IDs + `styles[gid]["ugc"]` 16-color pattern payloads!
	if book == null or not is_minecraft_skin(raw):
		return {"ok": false, "reason": "not_mc_skin"}

	var norm := normalize_mc_skin(raw)
	var img: Image = norm["img"] as Image
	var is_slim := bool(norm["is_slim"])
	var skin_tone := extract_skin_tone(img, is_slim)
	var head_info := _analyze_head_and_hair(img, skin_tone)
	var sheets := _build_face_and_skin_sheets(img, is_slim, skin_tone, head_info)

	book.tone = skin_tone
	book.images["skin"] = sheets["skin"] as Image
	book.images["face"] = sheets["face"] as Image
	book.dye = head_info["hair_dye"] as Color
	book.settings["bangs"] = int(head_info["bangs"])
	book.settings["sides"] = int(head_info["sides"])
	book.settings["rear"] = int(head_info["rear"])
	book.settings["locks"] = int(head_info["locks"])
	book.overlays["hair"] = P.blank("hair")

	var ugc_by_slot: Dictionary = {}
	var garment_by_slot: Dictionary = {}

	if include_clothes:
		var outfit_res := _assemble_outfit_and_accessories(img, is_slim, skin_tone, head_info, norm)
		ugc_by_slot = outfit_res["ugc_by_slot"] as Dictionary
		garment_by_slot = outfit_res["garment_by_slot"] as Dictionary

		var out_gid := String(garment_by_slot.get("outfit", "base_daily"))
		var bot_gid := String(garment_by_slot.get("bottom", "pants_long"))
		var sh_gid := String(garment_by_slot.get("shoes", "shoes_canvas"))
		var hat_gid := String(garment_by_slot.get("hat", ""))
		var back_gid := String(garment_by_slot.get("back", ""))
		var gl_gid := String(garment_by_slot.get("glasses", ""))
		var cl_gid := String(garment_by_slot.get("clip", ""))

		var top_map := {
			"canvas_tee": 30, "base_daily": 19, "top_long_tee": 6, "coat_post": 3,
			"hoodie_casual": 2, "canvas_coat": 31, "canvas_dress": 32, "vest_shirt": 5, "top_cropped_jacket": 27,
			"dress_sundress": 4, "dress_overalls": 23,
			"coat_clover": 33, "coat_asya": 34, "coat_marina": 35, "dress_whale": 36,
		}
		var bot_map := {"skirt_pleated": 0, "pants_short": 1, "pants_long": 2}
		var sh_map := {
			"shoes_boots": 0, "shoes_canvas": 1, "shoes_sandals": 2,
			"shoes_mid_boots": 4, "shoes_knee_socks": 5, "shoes_barefoot": 16,
		}
		var hat_map := {
			"": 0, "beret_clover": 1, "cap_casual": 2, "canvas_cap": 25, "hat_straw": 3,
			"band_lace": 5, "hat_beanie": 6, "hat_bucket": 19, "hat_headphones": 20,
		}
		var back_map := {
			"": 0, "back_bow": 5, "back_cape": 6, "back_backpack": 7, "back_satchel": 9, "back_bunny_tail": 12,
		}

		book.settings["top"] = int(top_map.get(out_gid, 19))
		book.settings["bottom"] = int(bot_map.get(bot_gid, 2))
		book.settings["shoes"] = int(sh_map.get(sh_gid, 1))
		book.settings["hat"] = int(hat_map.get(hat_gid, 0))
		book.settings["back"] = int(back_map.get(back_gid, 0))
		var pin_val := 0
		if not cl_gid.is_empty():
			book.clip_id = cl_gid
			pin_val |= 1
		if not gl_gid.is_empty():
			book.glasses_id = gl_gid
			pin_val |= 2
		book.settings["pin"] = pin_val

		book.dyes.clear()
		book.garment_ids.clear()
		if out_gid != "base_daily":
			book.garment_ids["outfit"] = out_gid
		book.garment_ids["bottom"] = bot_gid
		if sh_gid != "shoes_boots":
			book.garment_ids["shoes"] = sh_gid
		if not hat_gid.is_empty():
			book.garment_ids["hat"] = hat_gid
		if not back_gid.is_empty():
			book.garment_ids["back"] = back_gid
		for k: String in ["top", "bottom", "shoes", "hat", "back"]:
			book.overlays[k] = P.blank(k)
		book.rebuild()
		_apply_mc_hair_shading_overlay(book, img, skin_tone, head_info)

		for slot_pair in [["outfit", "top"], ["bottom", "bottom"], ["shoes", "shoes"], ["hat", "hat"], ["back", "back"]]:
			var sl_k: String = slot_pair[0]
			var lay_k: String = slot_pair[1]
			if ugc_by_slot.has(sl_k):
				var u_entry := ugc_by_slot[sl_k] as Dictionary
				book.apply_ugc_design(lay_k, u_entry["ugc"] as Dictionary, IsleTownHallScript.FLAG_PALETTE_HEX)
	else:
		book.rebuild("hair")
		_apply_mc_hair_shading_overlay(book, img, skin_tone, head_info)

	return {
		"ok": true,
		"is_slim": is_slim,
		"was_legacy": bool(norm["was_legacy"]),
		"is_full_head_skin": bool(head_info["is_full_head_skin"]),
		"ugc_by_slot": ugc_by_slot,
		"garment_by_slot": garment_by_slot,
	}


static func inject_mc_ugc_into_recipe_styles(recipe: Dictionary, ugc_by_slot: Dictionary) -> void:
	var styles: Dictionary = (recipe.get("styles", {}) as Dictionary).duplicate(true) if recipe.get("styles") is Dictionary else {}
	for gid_k in styles.keys():
		if styles[gid_k] is Dictionary:
			var st_old := (styles[gid_k] as Dictionary).duplicate(true)
			st_old.erase("ugc")
			st_old.erase("pixels")
			if st_old.is_empty():
				styles.erase(gid_k)
			else:
				styles[gid_k] = st_old
	for slot_k_v in ugc_by_slot.keys():
		var slot_k := String(slot_k_v)
		var entry := ugc_by_slot[slot_k_v] as Dictionary
		var gid := Wardrobe.item(recipe, slot_k)
		if gid.is_empty():
			gid = String(entry.get("garment_id", ""))
		if gid.is_empty():
			continue
		var st: Dictionary = (styles.get(gid, {}) as Dictionary).duplicate(true) if styles.get(gid) is Dictionary else {}
		st["ugc"] = (entry["ugc"] as Dictionary).duplicate(true)
		st.erase("pixels")
		styles[gid] = st
	recipe["styles"] = styles
