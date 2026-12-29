extends RefCounted
class_name VoxelMcSkinImporter
## Mai Valley Minecraft Skin Importer -> Chibi Voxel Character + 16-Color IsleDesigns Clothing Patterns.
## Supports modern 64x64 (Classic 4px & Slim/Alex 3px + 2nd outer layers), legacy 64x32 (auto-mirrored limbs),
## and 128x128 / 128x64 HD skins (downsampled cleanly to 64x64 / 64x32).

const P = preload("res://scripts/voxel_character/voxel_patterns.gd")
const Atlas = preload("res://scripts/voxel_character/voxel_clover_atlas.gd")
const PaintBook = preload("res://scripts/voxel_character/voxel_paint_book.gd")
const Wardrobe = preload("res://scripts/valley_character_wardrobe.gd")
const IsleTownHallScript = preload("res://scripts/isle/facilities/isle_town_hall.gd")
const IsleDesignsScript = preload("res://scripts/isle/activities/isle_designs.gd")

const MAX_SKIN_FILE_BYTES: int = 524288
const MAX_SKIN_DIM: int = 256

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


static func quantize_color_to_flag_idx(c: Color, dom_idx: int = -1, dom_src_l: float = -1.0) -> int:
	_ensure_palette_cache()
	var lab := _srgb_to_oklab(c)
	var src_c := sqrt(lab.y * lab.y + lab.z * lab.z)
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
		# Prevent neutral white/grey/black clothes from drifting into yellow/peach/brown shades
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
	# Local contrast preservation so buttons/lapels/stripes on dark or white clothes stay legible
	if dom_idx >= 0 and best_i == dom_idx and dom_src_l >= 0.0:
		var delta_l := lab.x - dom_src_l
		if absf(delta_l) >= 0.105:
			var dom_pl := _pal_oklab[dom_idx].x
			var alt_best := -1
			var alt_d := 1e9
			for j in range(16):
				if j == dom_idx:
					continue
				var pj := _pal_oklab[j]
				var step_l := pj.x - dom_pl
				if step_l * delta_l <= 0.025:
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
			if alt_best >= 0 and alt_d < best_d + 0.085:
				return alt_best
			if second_i >= 0 and (_pal_oklab[second_i].x - dom_pl) * delta_l > 0.02 and second_d < best_d + 0.065:
				return second_i
	return best_i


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
		var out := Image.create(64, target_h, false, Image.FORMAT_RGBA8)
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
	# Never hijack MaiValley's own exported layer PNGs or Clover reference atlas!
	var mark_pt := sz - Vector2i(4, 1)
	if img.get_pixelv(mark_pt).to_html(false) == PaintBook.MARK:
		return false
	if sz == Vector2i(64, 64) and img.get_pixel(Atlas.MAGIC_X, Atlas.MAGIC_Y).to_rgba32() == Atlas.MAGIC_COLOR.to_rgba32():
		return false
	# Distinguish from unwatermarked MaiValley "skin" (64x64) or "top" (64x32) layers:
	# 1. Minecraft skins populate Head Front (8..15, 8..15), Torso Front (20..27, 20..31),
	#    Right Arm Front (44..46, 20..31) down to y=31, and Right Leg Front (4..7, 20..31).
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
	# MaiValley's bare/painted "skin" sheet has 躯干 at (0, 32, 10, 10, 6) -> front at (6..15, 38..47) and blank at (44..46, 20..31)!
	# In MaiValley "skin" (64x64), y=16..31 has ZERO body rects (head ends at y=31 x=0..63 only for 16x16x16 head: y=0..31!).
	# Specifically, in MaiValley "skin", "头部"=[0,0,16,16,16]: top=(16..31,0..15), bottom=(32..47,0..15),
	# right=(0..15,16..31), front=(16..31,16..31), left=(32..47,16..31), back=(48..63,16..31)!
	# Notice in MaiValley "skin", (0..15, 0..15) is 100% transparent while (16..47, 0..15) is 32x16 opaque AND (0..63, 16..31) is 64x16 SOLID opaque!
	# Whereas in a Minecraft skin, (8..23, 0..7) is 16x8 head top/bottom, and (0..3, 16..19), (12..19, 16..19), (36..43, 16..19), (56..63, 16..31) are UNUSED UV gutters!
	var unused_gutter_opaque := (
		_count_opaque_in_rect(img, Rect2i(56, 20, 8, 12))
		+ _count_opaque_in_rect(img, Rect2i(12, 16, 8, 4))
		+ _count_opaque_in_rect(img, Rect2i(36, 16, 8, 4))
	)
	if sz == Vector2i(64, 64) and unused_gutter_opaque >= 140:
		# Check if it's an ancient opaque-matte MC skin (uniform solid background color in all unused corners)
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
	## Mirrors a right limb cuboid into a left limb cuboid across the character's X plane.
	# Front(0), Back(1), Top(4), Bottom(5) flip horizontally in-place; Right(3) <-> Left(2) swap & flip horizontally.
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
	## Normalizes 64x32 / 64x64 / 128x64 / 128x128 MC skins into a clean 64x64 RGBA8 sheet + slim arm flag.
	var src := _downsample_hd_mc_skin(raw)
	var was_legacy := (src.get_height() == 32)
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	img.fill(Color.TRANSPARENT)
	img.blit_rect(src, Rect2i(Vector2i.ZERO, src.get_size()), Vector2i.ZERO)

	# Handle legacy opaque-matte skins where unused corner (0..7, 0..7) was saved without alpha
	var corner_op := _count_opaque_in_rect(img, Rect2i(0, 0, 8, 8))
	if corner_op == 64:
		var matte := img.get_pixel(0, 0)
		if _region_is_uniform_matte(img, Rect2i(0, 0, 8, 8), matte):
			# If Hat Outer (32..63, 0..15) is completely filled with the exact same solid matte color, clear it!
			if _region_is_uniform_matte(img, Rect2i(32, 0, 32, 16), matte):
				img.fill_rect(Rect2i(32, 0, 32, 16), Color.TRANSPARENT)
			else:
				# Clear matte pixels in 2nd-layer outer boxes where artists left opaque background
				for oy_outer in [0, 32, 48]:
					var x_start := 32 if oy_outer == 0 else 0
					var y_h := 16
					for y in range(oy_outer, mini(src.get_height(), oy_outer + y_h)):
						for x in range(x_start, 64):
							if oy_outer == 48 and x >= 16 and x < 48:
								continue # Base left leg (16..31, 48..63) & base left arm (32..47, 48..63)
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


static func _composite_face_grid(img: Image, base_ox: int, base_oy: int, outer_ox: int, outer_oy: int, w: int, h: int, d: int, side: int) -> Image:
	var br := _mc_face_rect(base_ox, base_oy, w, h, d, side)
	var or_rect := _mc_face_rect(outer_ox, outer_oy, w, h, d, side)
	var out := Image.create(br.size.x, br.size.y, false, Image.FORMAT_RGBA8)
	for y in range(br.size.y):
		for x in range(br.size.x):
			var bc := img.get_pixel(br.position.x + x, br.position.y + y)
			var oc := img.get_pixel(or_rect.position.x + x, or_rect.position.y + y)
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
	# Average close neighbors in cluster for smooth representative tone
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


static func extract_skin_tone(img: Image, is_slim: bool) -> Color:
	var arm_w := 3 if is_slim else 4
	var samples: Array[Color] = []
	# 1. Lower-center face / nose / chin bridge (x=10..13, y=13..15 in 64x64 => front x=2..5, y=5..7)
	for fy in range(5, 8):
		for fx in range(1, 7):
			var fc := img.get_pixel(8 + fx, 8 + fy)
			var foc := img.get_pixel(40 + fx, 8 + fy)
			if foc.a >= 0.5:
				continue # Covered by beard/mask/bangs on outer layer
			if fc.a >= 0.5:
				# Weight lower-center chin/cheek pixels higher
				samples.append(fc)
				if fx >= 2 and fx <= 5 and fy >= 6:
					samples.append(fc)
	# 2. Head bottom (chin underside: ox=0, oy=0, side=5 => 16..23, 0..7, inner center 2..5, 2..5)
	for by in range(2, 6):
		for bx in range(2, 6):
			var bc := img.get_pixel(16 + bx, by)
			if bc.a >= 0.5:
				samples.append(bc)
	# 3. Hand bottom / lowest palm row if similar to face candidates
	var r_hand_bot := _mc_face_rect(40, 16, arm_w, 12, 4, 5)
	for hy in range(r_hand_bot.position.y, r_hand_bot.end.y):
		for hx in range(r_hand_bot.position.x, r_hand_bot.end.x):
			var hc := img.get_pixel(hx, hy)
			var hoc := img.get_pixel(hx, hy + 16)
			if hc.a >= 0.5 and hoc.a < 0.35:
				samples.append(hc)
	return _dominant_color_from_samples(samples, Color(P.TONES[0]))


static func _analyze_head_and_hair(img: Image, skin_tone: Color) -> Dictionary:
	## Determines whether the MC head has distinct humanoid hair vs a creature/helmet/mascot head,
	## extracts dominant hair dye, detects eye rows, and picks matching 3D MaiValley hair silhouettes.
	var head_top := _composite_face_grid(img, 0, 0, 32, 0, 8, 8, 8, 4)
	var head_back := _composite_face_grid(img, 0, 0, 32, 0, 8, 8, 8, 1)
	var head_front := _composite_face_grid(img, 0, 0, 32, 0, 8, 8, 8, 0)
	var head_right := _composite_face_grid(img, 0, 0, 32, 0, 8, 8, 8, 3)
	var head_left := _composite_face_grid(img, 0, 0, 32, 0, 8, 8, 8, 2)

	var hair_samples: Array[Color] = []
	for y in range(8):
		for x in range(8):
			var ct := head_top.get_pixel(x, y)
			if ct.a >= 0.5 and _color_dist(ct, skin_tone) >= 0.075:
				hair_samples.append(ct)
			if y < 6:
				var cb := head_back.get_pixel(x, y)
				if cb.a >= 0.5 and _color_dist(cb, skin_tone) >= 0.075:
					hair_samples.append(cb)
	# Also include top 2 rows of head front if non-skin
	for y in range(2):
		for x in range(8):
			var cf := head_front.get_pixel(x, y)
			if cf.a >= 0.5 and _color_dist(cf, skin_tone) >= 0.075:
				hair_samples.append(cf)

	# If top/back of head matches skin_tone (e.g. Creeper, slime, robot, bald character), preserve 6-face full head!
	var is_full_head_skin := (hair_samples.size() < 26)
	var hair_dye := Color(P.DYES[0])
	if not is_full_head_skin:
		hair_dye = _dominant_color_from_samples(hair_samples, Color(P.DYES[0]))
		if _color_dist(hair_dye, skin_tone) < 0.072:
			is_full_head_skin = true

	# Measure fringe depth in center columns x=1..6 of head_front and locate eye rows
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

	# Detect eye pixels in rows y=2..6 (exclude skin_tone and hair_dye in upper fringe)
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
			# Blush at outer cheeks (x=0,1 or 6,7 at y>=5 with warm pink/coral tint) is not an eye
			var is_blush := (y >= 5 and (x <= 1 or x >= 6) and c.r > c.g + 0.08 and c.r > c.b + 0.06 and c.get_luminance() > 0.42)
			if is_blush:
				continue
			# Mouth in center x=3..4 at y>=6 is not an eye
			if y >= 6 and x >= 2 and x <= 5 and eye_max_y >= 0 and y > eye_max_y:
				continue
			eye_mask[y * 8 + x] = true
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
		}

	# Measure long hair draping down onto Torso+Jacket Back (side=1) and Front Shoulders (side=0)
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

	# Pick bangs silhouette without ever occluding detected eye_min_y!
	var bangs_idx := 0
	if fringe_rows_center == 0:
		bangs_idx = 17 # 清爽大背头
	elif eye_min_y <= 4:
		# Classic MC eyes at y=3..4 (16x16 y=6..9): pick high micro-bangs or choppy short bangs so eyes stay 100% visible!
		bangs_idx = 15 if fringe_rows_center <= 2 else 20
	else:
		# Anime/chibi eyes at y>=5: inspect part symmetry & hime cheek locks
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
			bangs_idx = 5 # 中分八字
		elif absi(left_hair - right_hair) >= 3:
			bangs_idx = 4 # 斜分刘海
		elif cheek_locks >= 5:
			bangs_idx = 1 # 公主切
		else:
			bangs_idx = 0 # 麦麦前发

	# Pick sides & rear hair length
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
		rear_idx = 6 # 顺滑及腰直
		sides_idx = 6 if front_shoulder_rows >= 2 else 8
	elif back_hair_rows >= 2:
		rear_idx = 5 # 齐肩波波
		sides_idx = 5 if front_shoulder_rows >= 1 else 0
	else:
		if side_low_hits <= 8 and eye_min_y <= 4:
			rear_idx = 15 # 精灵超短发
			sides_idx = 12 # 露耳超短鬓
		else:
			rear_idx = 4 # 利落短发
			sides_idx = 4 # 利落侧发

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
	}


static func _build_face_and_skin_sheets(img: Image, is_slim: bool, skin_tone: Color, head_info: Dictionary) -> Dictionary:
	var skin_img := P.bare(skin_tone)
	var face_img := P.blank("face")
	var is_full_head := bool(head_info.get("is_full_head_skin", false))
	var hair_dye: Color = head_info.get("hair_dye", Color(P.DYES[0])) as Color
	var fringe_rows := int(head_info.get("fringe_rows", 0))
	var eye_mask: Array = head_info.get("eye_mask", []) as Array
	var eye_max_y := int(head_info.get("eye_max_y", -1))

	if is_full_head:
		# Creature / helmet / bald head: blit all 6 composited 8x8 faces scaled 2x nearest onto 16x16 "头部"!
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
		# Check if hands (bottom 2 rows of arms) wear non-skin gloves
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

	# Build 16x16 open-eye face ("睁眼" at 0..15, 0..15) + closed-eye blink face ("闭眼" at 16..31, 0..15)
	var head_front := _composite_face_grid(img, 0, 0, 32, 0, 8, 8, 8, 0)
	var lash_col := Atlas.sanitize_non_black(Color("422932"))
	var darkest_eye_lum := 9.0
	for my in range(8):
		for mx in range(8):
			var c := head_front.get_pixel(mx, my)
			if c.a < 0.5:
				continue
			var is_eye := (my * 8 + mx < eye_mask.size()) and bool(eye_mask[my * 8 + mx])
			if is_eye and c.get_luminance() < darkest_eye_lum:
				darkest_eye_lum = c.get_luminance()
				lash_col = Atlas.sanitize_non_black(c.darkened(0.18))
			if is_full_head:
				# Base pixels already live on skin["头部"]; only copy eye pixels so blink swap works!
				if is_eye:
					var ec := Atlas.sanitize_non_black(c)
					face_img.fill_rect(Rect2i(mx * 2, my * 2, 2, 2), ec)
				continue
			# On humanoid heads, skip hair pixels in top fringe & outer sideburn columns so 3D hair owns hair cleanly!
			var d_skin := _color_dist(c, skin_tone)
			if d_skin < 0.055:
				continue
			var d_hair := _color_dist(c, hair_dye)
			var in_hair_zone := (my < maxi(2, fringe_rows)) or ((mx == 0 or mx == 7) and my < 6)
			if in_hair_zone and d_hair < 0.145 and not is_eye:
				continue
			var out_fc := Atlas.sanitize_non_black(c)
			face_img.fill_rect(Rect2i(mx * 2, my * 2, 2, 2), out_fc)

	# Copy non-eye features to "闭眼" (x + 16), and collapse eye columns into a cute closed lash line!
	face_img.blit_rect(face_img, Rect2i(0, 0, 16, 16), Vector2i(16, 0))
	if eye_max_y >= 0:
		for mx in range(8):
			var col_max_eye_y := -1
			for my in range(8):
				if bool(eye_mask[my * 8 + mx]):
					col_max_eye_y = maxi(col_max_eye_y, my)
					var clear_c := skin_tone if is_full_head else Color.TRANSPARENT
					face_img.fill_rect(Rect2i(16 + mx * 2, my * 2, 2, 2), clear_c)
			if col_max_eye_y >= 0:
				# Crisp 2-texel (1-voxel) closed eyelash at the bottom of the eye column
				face_img.fill_rect(Rect2i(16 + mx * 2, col_max_eye_y * 2, 2, 2), lash_col)

	return {
		"skin": skin_img,
		"face": face_img,
	}


static func _quantize_grid_to_design(grid: Image, target_dim: int) -> PackedInt32Array:
	## Resamples an arbitrary RGBA Image onto target_dim x target_dim and quantizes to FLAG_PALETTE_HEX (0..15)
	## with dominant-color contrast preservation so details/buttons/stripes never vanish!
	_ensure_palette_cache()
	var gw := maxi(1, grid.get_width())
	var gh := maxi(1, grid.get_height())
	var raw_cols: Array[Color] = []
	raw_cols.resize(target_dim * target_dim)

	# Compute dominant color & lightness first
	var hist: PackedInt32Array = PackedInt32Array()
	hist.resize(16)
	hist.fill(0)
	var lum_sums: PackedFloat32Array = PackedFloat32Array()
	lum_sums.resize(16)
	lum_sums.fill(0.0)

	for y in range(target_dim):
		var sy := clampi(int(floorf((float(y) + 0.5) / float(target_dim) * float(gh))), 0, gh - 1)
		for x in range(target_dim):
			var sx := clampi(int(floorf((float(x) + 0.5) / float(target_dim) * float(gw))), 0, gw - 1)
			var c := grid.get_pixel(sx, sy)
			raw_cols[y * target_dim + x] = c
			var qi := quantize_color_to_flag_idx(c)
			hist[qi] += 1
			lum_sums[qi] += _srgb_to_oklab(c).x

	var dom_idx := 0
	var dom_cnt := -1
	for i in range(16):
		if hist[i] > dom_cnt:
			dom_cnt = hist[i]
			dom_idx = i
	var dom_src_l := (lum_sums[dom_idx] / float(maxi(1, dom_cnt))) if dom_cnt > 0 else -1.0

	var out := PackedInt32Array()
	out.resize(target_dim * target_dim)
	for idx in range(target_dim * target_dim):
		out[idx] = quantize_color_to_flag_idx(raw_cols[idx], dom_idx, dom_src_l)
	return out


static func _clean_torso_pixel(c: Color, tx: int, ty: int, fallback: Color, skin_tone: Color, hair_dye: Color, strip_hair_rows: int) -> Color:
	if c.a < 0.5:
		return fallback
	# Strip exposed neck V-skin at top center y=0..1 so shirt collar stays clean fabric
	if ty <= 1 and tx >= 2 and tx <= 5 and _color_dist(c, skin_tone) < 0.068:
		return fallback
	# Strip long draped hair painted onto shoulders/upper back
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
			if _color_dist(c, skin_tone) < 0.065:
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


static func _build_outfit_canvas_32(img: Image, is_slim: bool, skin_tone: Color, head_info: Dictionary) -> Dictionary:
	var arm_w := 3 if is_slim else 4
	var is_full_head := bool(head_info.get("is_full_head_skin", false))
	var hair_dye: Color = head_info.get("hair_dye", Color(P.DYES[0])) as Color
	var sh_hair_rows := 0 if is_full_head else int(head_info.get("front_shoulder_hair_rows", 0))

	var torso_front := _composite_face_grid(img, 16, 16, 16, 32, 8, 12, 4, 0)
	var jacket_front_op := _count_opaque_in_rect(img, _mc_face_rect(16, 32, 8, 12, 4, 0))
	var r_arm := _composite_face_grid(img, 40, 16, 40, 32, arm_w, 12, 4, 0)
	var l_arm := _composite_face_grid(img, 32, 48, 48, 48, arm_w, 12, 4, 0)

	# Detect sleeve length by checking forearm rows y=5..9 against skin_tone (only for humanoid skins)
	var forearm_skin_hits := 0
	var forearm_total := 0
	if not is_full_head:
		for ay in range(5, 10):
			for ax in range(arm_w):
				var rc := r_arm.get_pixel(ax, ay)
				var lc := l_arm.get_pixel(ax, ay)
				if rc.a >= 0.5:
					forearm_total += 1
					if _color_dist(rc, skin_tone) < 0.072:
						forearm_skin_hits += 1
				if lc.a >= 0.5:
					forearm_total += 1
					if _color_dist(lc, skin_tone) < 0.072:
						forearm_skin_hits += 1
	var is_short_sleeve := (not is_full_head) and forearm_total > 0 and (float(forearm_skin_hits) / float(forearm_total) >= 0.55)
	var garment_id := "base_daily"
	if not is_short_sleeve:
		garment_id = "coat_post" if jacket_front_op >= 28 else "top_long_tee"

	var body_fb := _dominant_garment_color(torso_front, 3, 12, skin_tone, hair_dye, not is_full_head)
	var canvas := Image.create(32, 32, false, Image.FORMAT_RGBA8)
	canvas.fill(body_fb)

	# Center 16x32 (x=8..23): MC Torso+Jacket Front (8x12 -> 16x32, exact 2x width!)
	for y in range(32):
		var ty := clampi(int(floorf((float(y) + 0.5) / 32.0 * 12.0)), 0, 11)
		for x in range(16):
			var tx := clampi(x / 2, 0, 7)
			var raw_c := torso_front.get_pixel(tx, ty)
			var c := raw_c if is_full_head else _clean_torso_pixel(raw_c, tx, ty, body_fb, skin_tone, hair_dye, sh_hair_rows)
			canvas.set_pixel(8 + x, y, c)

	# Upper sleeve rows: y=0..4 for short sleeve, y=0..5 for long sleeve; forearm rows: y=5..9 (excluding bare hands y=10..11)
	var up_end := 4 if is_short_sleeve else 6
	var lo_start := 0 if is_short_sleeve else 5
	var lo_end := 4 if is_short_sleeve else 10
	for side_i in range(2):
		var arm_im := r_arm if side_i == 0 else l_arm
		var x0 := 0 if side_i == 0 else 24
		var slv_fb := _dominant_garment_color(arm_im, 0, up_end, skin_tone, hair_dye, not is_full_head)
		# Upper sleeve (y=0..15)
		for y in range(16):
			var ay := clampi(int(floorf((float(y) + 0.5) / 16.0 * float(up_end))), 0, up_end - 1)
			for x in range(8):
				var ax := clampi(int(floorf((float(x) + 0.5) / 8.0 * float(arm_w))), 0, arm_w - 1)
				var ac := arm_im.get_pixel(ax, ay)
				if ac.a < 0.5 or (not is_full_head and _color_dist(ac, skin_tone) < 0.062):
					ac = slv_fb
				canvas.set_pixel(x0 + x, y, ac)
		# Lower forearm cuff (y=16..31)
		for y in range(16):
			var ay2 := clampi(lo_start + int(floorf((float(y) + 0.5) / 16.0 * float(maxi(1, lo_end - lo_start)))), 0, 11)
			for x in range(8):
				var ax2 := clampi(int(floorf((float(x) + 0.5) / 8.0 * float(arm_w))), 0, arm_w - 1)
				var ac2 := arm_im.get_pixel(ax2, ay2)
				if ac2.a < 0.5 or (not is_full_head and _color_dist(ac2, skin_tone) < 0.062):
					ac2 = slv_fb
				canvas.set_pixel(x0 + x, 16 + y, ac2)

	return {
		"garment_id": garment_id,
		"kind": "p32",
		"pixels": _quantize_grid_to_design(canvas, 32),
		"canvas": canvas,
	}


static func _detect_shoe_split_y(r_leg: Image, l_leg: Image, skin_tone: Color, is_full_head: bool) -> int:
	## Detects the top row (7..11, or 12 if barefoot) where shoes/boots start on MC 12-row legs.
	var bot_samples: Array[Color] = []
	for lx in range(4):
		var rc := r_leg.get_pixel(lx, 11)
		var lc := l_leg.get_pixel(lx, 11)
		if rc.a >= 0.5:
			bot_samples.append(rc)
		if lc.a >= 0.5:
			bot_samples.append(lc)
	var shoe_c := _dominant_color_from_samples(bot_samples, Color("422a2d"))
	if not is_full_head and _color_dist(shoe_c, skin_tone) < 0.062:
		return 12 # Barefoot!

	var mid_samples: Array[Color] = []
	for ly in range(2, 6):
		for lx in range(4):
			var rc2 := r_leg.get_pixel(lx, ly)
			var lc2 := l_leg.get_pixel(lx, ly)
			if rc2.a >= 0.5:
				mid_samples.append(rc2)
			if lc2.a >= 0.5:
				mid_samples.append(lc2)
	var pants_c := _dominant_color_from_samples(mid_samples, shoe_c)
	if _color_dist(shoe_c, pants_c) < 0.055:
		return 10 # Uniform leg+shoe tone: treat bottom 2 rows as matching shoes

	var split_y := 10
	for y in range(10, 6, -1):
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
	return clampi(split_y, 7, 11)


static func _build_bottom_and_shoes_designs(img: Image, skin_tone: Color, head_info: Dictionary) -> Dictionary:
	var is_full_head := bool(head_info.get("is_full_head_skin", false))
	var hair_dye: Color = head_info.get("hair_dye", Color(P.DYES[0])) as Color
	var r_leg := _composite_face_grid(img, 0, 16, 0, 32, 4, 12, 4, 0)
	var l_leg := _composite_face_grid(img, 16, 48, 0, 48, 4, 12, 4, 0)
	var torso_front := _composite_face_grid(img, 16, 16, 16, 32, 8, 12, 4, 0)

	var shoe_y := _detect_shoe_split_y(r_leg, l_leg, skin_tone, is_full_head)

	# Check if mid-legs (y=4..shoe_y-1) are bare skin -> shorts / skirt!
	var mid_skin_hits := 0
	var mid_total := 0
	if not is_full_head:
		for ly in range(4, maxi(5, shoe_y)):
			for lx in range(4):
				mid_total += 2
				if _color_dist(r_leg.get_pixel(lx, ly), skin_tone) < 0.070:
					mid_skin_hits += 1
				if _color_dist(l_leg.get_pixel(lx, ly), skin_tone) < 0.070:
					mid_skin_hits += 1
	var is_shorts := (not is_full_head) and mid_total > 0 and (float(mid_skin_hits) / float(mid_total) >= 0.50)
	var pants_outer_top := _count_opaque_in_rect(img, Rect2i(4, 36, 4, 5)) + _count_opaque_in_rect(img, Rect2i(4, 52, 4, 5))
	var bottom_gid := "pants_long"
	if is_shorts:
		bottom_gid = "skirt_pleated" if pants_outer_top >= 20 else "pants_short"

	var leg_end_y := 4 if is_shorts else maxi(4, shoe_y)
	var pants_fb := _dominant_garment_color(r_leg, 0, leg_end_y, skin_tone, hair_dye, false)
	var bot_canvas := Image.create(32, 32, false, Image.FORMAT_RGBA8)
	bot_canvas.fill(pants_fb)

	# Waist / Hip band (y=0..10): row 0..3 from lowest row of torso/belt if dark/accented or leg row 0; row 4..10 from leg rows 0..2
	for y in range(11):
		var use_torso_belt := (y < 4)
		var ly := clampi(y / 4, 0, mini(2, leg_end_y - 1))
		for x in range(32):
			var c := pants_fb
			if use_torso_belt:
				var tx := clampi(x / 4, 0, 7)
				var tc := torso_front.get_pixel(tx, 11)
				var leg0 := r_leg.get_pixel(clampi(tx, 0, 3), 0) if tx < 4 else l_leg.get_pixel(clampi(tx - 4, 0, 3), 0)
				# Use torso row 11 as belt if it looks like a distinct waist belt, otherwise use top of pants
				c = tc if (tc.a >= 0.5 and _color_dist(tc, skin_tone) >= 0.07) else leg0
			else:
				if x < 16:
					c = r_leg.get_pixel(clampi(x / 4, 0, 3), ly)
				else:
					c = l_leg.get_pixel(clampi((x - 16) / 4, 0, 3), ly)
			if c.a < 0.5 or (not is_full_head and _color_dist(c, skin_tone) < 0.062):
				c = pants_fb
			bot_canvas.set_pixel(x, y, c)

	# Right & Left trouser legs (y=11..31, x=0..15 right, x=16..31 left)
	var shaft_y0 := 0 if is_shorts else 1
	var shaft_span := maxi(1, leg_end_y - shaft_y0)
	for y in range(11, 32):
		var ly2 := clampi(shaft_y0 + int(floorf((float(y - 11) + 0.5) / 21.0 * float(shaft_span))), 0, leg_end_y - 1)
		for x in range(32):
			var c2: Color
			if x < 16:
				c2 = r_leg.get_pixel(clampi(x / 4, 0, 3), ly2)
			else:
				c2 = l_leg.get_pixel(clampi((x - 16) / 4, 0, 3), ly2)
			if c2.a < 0.5 or (not is_full_head and _color_dist(c2, skin_tone) < 0.062):
				c2 = pants_fb
			bot_canvas.set_pixel(x, y, c2)

	# Shoes design (16x16 s16 to conserve p32 slots while oversampling 3x4x3 shoe UVs >4x!)
	var shoes_gid := "shoes_barefoot"
	var shoes_px := PackedInt32Array()
	if shoe_y < 12:
		shoes_gid = "shoes_boots" if shoe_y <= 9 else "shoes_canvas"
		var shoe_canvas := Image.create(16, 16, false, Image.FORMAT_RGBA8)
		var shoe_fb := _dominant_garment_color(r_leg, shoe_y, 12, skin_tone, hair_dye, false)
		var sock_y0 := maxi(0, shoe_y - 1)
		shoe_canvas.fill(shoe_fb)
		# Upper half (y=0..7): sock / boot cuff
		for y in range(8):
			var sy := clampi(sock_y0 + (y / 4), 0, 11)
			for x in range(16):
				var sc := r_leg.get_pixel(clampi(x / 4, 0, 3), sy) if x < 8 else l_leg.get_pixel(clampi((x - 8) / 2, 0, 3), sy)
				if sc.a < 0.5 or (not is_full_head and _color_dist(sc, skin_tone) < 0.060):
					sc = shoe_fb
				shoe_canvas.set_pixel(x, y, sc)
		# Lower half (y=8..15): shoe vamp & sole
		var shoe_span := maxi(1, 12 - shoe_y)
		for y in range(8, 16):
			var sy2 := clampi(shoe_y + int(floorf((float(y - 8) + 0.5) / 8.0 * float(shoe_span))), 0, 11)
			for x in range(16):
				var sc2 := r_leg.get_pixel(clampi(x / 4, 0, 3), sy2)
				if sc2.a < 0.5:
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
				var bare_im := Image.create(16, 16, false, Image.FORMAT_RGBA8)
				bare_im.fill(skin_tone)
				px_s = _quantize_grid_to_design(bare_im, 16)
			if dim == 32:
				px_s = IsleDesignsScript.upscale_16_to_32(px_s)
			var sh_gid := String(sh_d["shoes_gid"])
			if sh_gid == "shoes_barefoot":
				sh_gid = "shoes_canvas"
			return {"ok": true, "kind": use_kind, "pixels": px_s, "garment_id": sh_gid, "label": "MC鞋袜"}
		"hat":
			# Prefer Hat 2nd layer (32, 0) front+top if populated; otherwise Head Base top+front
			var hat_front_op := _count_opaque_in_rect(img, Rect2i(40, 8, 8, 8)) + _count_opaque_in_rect(img, Rect2i(40, 0, 8, 8))
			var ox := 32 if hat_front_op >= 16 else 0
			var h_top := img.get_region(_mc_face_rect(ox, 0, 8, 8, 8, 4))
			var h_front := img.get_region(_mc_face_rect(ox, 0, 8, 8, 8, 0))
			if ox == 32:
				# Fill transparent holes from head base so canvas has zero blank voids
				var b_top := img.get_region(_mc_face_rect(0, 0, 8, 8, 8, 4))
				var b_front := img.get_region(_mc_face_rect(0, 0, 8, 8, 8, 0))
				for y in range(8):
					for x in range(8):
						if h_top.get_pixel(x, y).a < 0.5:
							h_top.set_pixel(x, y, b_top.get_pixel(x, y))
						if h_front.get_pixel(x, y).a < 0.5:
							h_front.set_pixel(x, y, b_front.get_pixel(x, y))
			var hat_canvas := Image.create(dim, dim, false, Image.FORMAT_RGBA8)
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
			return {"ok": true, "kind": use_kind, "pixels": _quantize_grid_to_design(hat_canvas, dim), "garment_id": "cap_casual", "label": "MC帽饰"}
		"back":
			var torso_back := _composite_face_grid(img, 16, 16, 16, 32, 8, 12, 4, 1)
			return {"ok": true, "kind": use_kind, "pixels": _quantize_grid_to_design(torso_back, dim), "garment_id": "back_cape", "label": "MC背饰"}
	return {"ok": false, "reason": "unsupported_slot"}


static func apply_mc_skin_to_book_and_styles(book: PaintBook, raw: Image, include_clothes: bool = true) -> Dictionary:
	## Applies a Minecraft skin onto a VoxelPaintBook (skin tone, 1:1 voxel face + blink, 3D hair)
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
		var out_d := _build_outfit_canvas_32(img, is_slim, skin_tone, head_info)
		var bot_d := _build_bottom_and_shoes_designs(img, skin_tone, head_info)

		var out_gid := String(out_d["garment_id"])
		var bot_gid := String(bot_d["bottom_gid"])
		var sh_gid := String(bot_d["shoes_gid"])

		var top_map := {
			"canvas_tee": 19,
			"base_daily": 19,
			"top_long_tee": 6,
			"coat_post": 3,
			"hoodie_casual": 2,
			"canvas_coat": 2,
		}
		var bot_map := {
			"skirt_pleated": 0,
			"pants_short": 1,
			"pants_long": 2,
		}
		var sh_map := {
			"shoes_boots": 0,
			"shoes_canvas": 1,
			"shoes_barefoot": 16,
		}

		book.settings["top"] = int(top_map.get(out_gid, 19))
		book.settings["bottom"] = int(bot_map.get(bot_gid, 2))
		book.settings["shoes"] = int(sh_map.get(sh_gid, 1))
		book.settings["hat"] = 0
		book.settings["back"] = 0
		book.settings["pin"] = 0
		book.dyes.clear()
		book.garment_ids.clear()
		if out_gid != "base_daily":
			book.garment_ids["outfit"] = out_gid
		book.garment_ids["bottom"] = bot_gid
		if sh_gid != "shoes_boots":
			book.garment_ids["shoes"] = sh_gid
		for k: String in ["top", "bottom", "shoes", "hat", "back"]:
			book.overlays[k] = P.blank(k)
		book.rebuild()

		var out_hex := IsleDesignsScript._px_arr_to_hex(out_d["pixels"] as PackedInt32Array, 32)
		var out_ugc := {"kind": "p32", "px": out_hex}
		book.apply_ugc_design("top", out_ugc, IsleTownHallScript.FLAG_PALETTE_HEX)
		ugc_by_slot["outfit"] = {"garment_id": out_gid, "ugc": out_ugc, "name": "MC上装"}
		garment_by_slot["outfit"] = out_gid

		var bot_hex := IsleDesignsScript._px_arr_to_hex(bot_d["bottom_pixels"] as PackedInt32Array, 32)
		var bot_ugc := {"kind": "p32", "px": bot_hex}
		book.apply_ugc_design("bottom", bot_ugc, IsleTownHallScript.FLAG_PALETTE_HEX)
		ugc_by_slot["bottom"] = {"garment_id": bot_gid, "ugc": bot_ugc, "name": "MC下装"}
		garment_by_slot["bottom"] = bot_gid

		garment_by_slot["shoes"] = sh_gid
		var sh_px: PackedInt32Array = bot_d["shoes_pixels"] as PackedInt32Array
		if sh_gid != "shoes_barefoot" and not sh_px.is_empty():
			var sh_hex := IsleDesignsScript._px_arr_to_hex(sh_px, 16)
			var sh_ugc := {"kind": "s16", "px": sh_hex}
			book.apply_ugc_design("shoes", sh_ugc, IsleTownHallScript.FLAG_PALETTE_HEX)
			ugc_by_slot["shoes"] = {"garment_id": sh_gid, "ugc": sh_ugc, "name": "MC鞋袜"}
	else:
		book.rebuild("hair")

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
	# Clear all existing ugc decals across all garment entries so Undo or slot switches leave zero stale ugc behind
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
