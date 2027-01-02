extends RefCounted
class_name IsleCritterPixelCanvas
## MaiValley Refined Procedural Pixel-Art Rasterizer (32x32 canonical space -> native target grid).
## Features:
##   - 6-stop hue-shifted color ramps (warm sunlit highlights, cool plum-shifted jewel shadows, zero muddy gray)
##   - Variable-width Catmull-Rom organic spines with countershading bellies & 2.5D form lighting
##   - Smooth Chaikin-subdivided sculpted polygons (fins, scalloped butterfly wings, shells, carapaces)
##   - Tapered articulated limbs / antennae / tentacles with optional joint accents
##   - Rotated ellipses with analytical 2.5D spherical normal lighting
##   - Part-ID masked pattern painters (stripes, spots, veins, ripples, iridescence, scales)
##   - Selective hue-shifted 1px outlines (lighter tinted ink on lit top-left, warm deep plum on shadow bottom-right)
##   - Strictly ZERO pure black pixels (every opaque pixel clamped >= #231918).

const CANONICAL_PX: float = 32.0
const INK_WARM_DARK: Color = Color("#3A2428")
const INK_EYE_DARK: Color = Color("#2B1D21")
const INK_EYE_SHINE: Color = Color("#FFFDF5")
const LIGHT_DIR_2D: Vector2 = Vector2(-0.52, -0.85)
const LIGHT_DIR_3D: Vector3 = Vector3(-0.46, -0.68, 0.57)

var px_w: int = 32
var px_h: int = 32
var px_size: int = 32
var _scale: float = 1.0
var _off_x: float = 0.0
var _off_y: float = 0.0
var _colors: PackedColorArray = PackedColorArray()
var _parts: PackedInt32Array = PackedInt32Array()
var _tones: PackedByteArray = PackedByteArray() # 0=shadow, 1=mid, 2=light, 3=hi, 4=detail/eye
var _delicate: PackedByteArray = PackedByteArray() # 1=delicate/translucent part (softer lit outline)
var _ramp_ids: PackedInt32Array = PackedInt32Array()
var _ramps: Array[Dictionary] = []

static var _ramp_hex_cache: Dictionary = {}
const MAX_RAMP_HEX_CACHE := 256


static func clear_cache() -> void:
	_ramp_hex_cache.clear()


func _init(p_px_w: int = 32, p_px_h: int = 0, p_design_w: float = 32.0, p_design_h: float = 32.0) -> void:
	px_w = clampi(p_px_w, 16, 64)
	px_h = clampi(p_px_h if p_px_h > 0 else p_px_w, 16, 64)
	px_size = maxi(px_w, px_h)
	var dw := maxf(16.0, p_design_w)
	var dh := maxf(16.0, p_design_h)
	_scale = minf(float(px_w) / dw, float(px_h) / dh)
	_off_x = (float(px_w) - dw * _scale) * 0.5
	_off_y = (float(px_h) - dh * _scale) * 0.5
	var n := px_w * px_h
	_colors.resize(n)
	_colors.fill(Color(0.0, 0.0, 0.0, 0.0))
	_parts.resize(n)
	_parts.fill(0)
	_tones.resize(n)
	_tones.fill(1)
	_delicate.resize(n)
	_delicate.fill(0)
	_ramp_ids.resize(n)
	_ramp_ids.fill(-1)


static func safe_col(c: Color) -> Color:
	return Color(maxf(c.r, 0.14), maxf(c.g, 0.10), maxf(c.b, 0.11), c.a)


static func _lerp_hue(h_from: float, h_target: float, weight: float) -> float:
	var diff := fposmod(h_target - h_from + 0.5, 1.0) - 0.5
	return fposmod(h_from + diff * weight, 1.0)


static func make_ramp(base_col: Color, delicate: bool = false) -> Dictionary:
	## Builds a rich 6-stop hue-shifted pixel-art ramp from a base Color.
	## Highlights shift gently warmer toward sunlight gold (~0.135);
	## Shadows shift gently cooler toward cozy plum-indigo (~0.78) with preserved chroma.
	var c := safe_col(base_col)
	var h := c.h
	var s := c.s
	var v := c.v

	var hi_h := _lerp_hue(h, 0.135, 0.18 if s > 0.12 else 0.06)
	var lt_h := _lerp_hue(h, 0.135, 0.09 if s > 0.12 else 0.03)
	var sh_h := _lerp_hue(h, 0.77, 0.16 if s > 0.12 else 0.08)
	var dp_h := _lerp_hue(h, 0.84, 0.24 if s > 0.10 else 0.12)

	var c_hi := safe_col(Color.from_hsv(hi_h, clampf(s * 0.68, 0.04, 0.82), clampf(v + 0.24, 0.45, 0.99), 1.0))
	var c_lt := safe_col(Color.from_hsv(lt_h, clampf(s * 0.86, 0.06, 0.88), clampf(v + 0.13, 0.34, 0.96), 1.0))
	var c_mid := safe_col(Color.from_hsv(h, clampf(s, 0.06, 0.92), clampf(v, 0.24, 0.92), 1.0))
	var c_sh := safe_col(Color.from_hsv(sh_h, clampf(s * 1.14 + 0.04, 0.12, 0.94), clampf(v * 0.72, 0.20, 0.80), 1.0))
	var c_deep := safe_col(Color.from_hsv(dp_h, clampf(s * 1.18 + 0.06, 0.16, 0.92), clampf(v * 0.50, 0.18, 0.62), 1.0))

	# Selective outlines: softer tinted outline on lit top-left, warm deep espresso-plum on bottom-right!
	var out_lit := safe_col(c_sh.lerp(INK_WARM_DARK, 0.28)) if delicate else safe_col(c_deep.lerp(INK_WARM_DARK, 0.32))
	var out_dark := safe_col(c_deep.lerp(INK_WARM_DARK, 0.44 if delicate else 0.64))

	return {
		"hi": c_hi,
		"lt": c_lt,
		"mid": c_mid,
		"sh": c_sh,
		"deep": c_deep,
		"out_lit": out_lit,
		"out_dark": out_dark,
		"delicate": delicate,
	}


static func make_ramp_hex(hex_s: String, delicate: bool = false) -> Dictionary:
	var ck := "%s|%d" % [hex_s, 1 if delicate else 0]
	if _ramp_hex_cache.has(ck):
		return _ramp_hex_cache[ck] as Dictionary
	var col := Color.html(hex_s) if Color.html_is_valid(hex_s) else Color("#7CA4B4")
	var r := make_ramp(col, delicate)
	if _ramp_hex_cache.size() >= MAX_RAMP_HEX_CACHE:
		_ramp_hex_cache.erase(_ramp_hex_cache.keys()[0])
	_ramp_hex_cache[ck] = r
	return r


func _register_ramp(ramp: Dictionary) -> int:
	_ramps.append(ramp)
	return _ramps.size() - 1


func _sx(x: float) -> float:
	return _off_x + x * _scale


func _sy(y: float) -> float:
	return _off_y + y * _scale


func _in_inner(x: int, y: int) -> bool:
	return x >= 1 and x < px_w - 1 and y >= 1 and y < px_h - 1


func _tone_color(ramp: Dictionary, shade_val: float) -> Array:
	## Maps continuous shade_val [0..1] into discrete crisp 4-tone pixel-art color & tone index.
	if shade_val >= 0.78:
		return [ramp["hi"] as Color, 3]
	if shade_val >= 0.54:
		return [ramp["lt"] as Color, 2]
	if shade_val >= 0.28:
		return [ramp["mid"] as Color, 1]
	return [ramp["sh"] as Color, 0]


func _write_px_raw(x: int, y: int, col: Color, part_id: int, ramp_id: int, tone: int, delicate: bool) -> void:
	if not _in_inner(x, y):
		return
	var idx := y * px_w + x
	_colors[idx] = safe_col(col)
	_parts[idx] = part_id
	_ramp_ids[idx] = ramp_id
	_tones[idx] = tone
	_delicate[idx] = 1 if delicate else 0


func put_px(cx: float, cy: float, col: Color, part_id: int, ramp: Dictionary = {}) -> void:
	var x := int(round(_sx(cx)))
	var y := int(round(_sy(cy)))
	var rid := _register_ramp(ramp) if not ramp.is_empty() else _register_ramp(make_ramp(col))
	var del := bool(ramp.get("delicate", false)) if not ramp.is_empty() else false
	_write_px_raw(x, y, col, part_id, rid, 4, del)


func put_px_if_part(cx: float, cy: float, col: Color, target_part: int) -> void:
	var x := int(round(_sx(cx)))
	var y := int(round(_sy(cy)))
	if not _in_inner(x, y):
		return
	var idx := y * px_w + x
	if _colors[idx].a >= 0.5 and (target_part < 0 or _parts[idx] == target_part):
		_colors[idx] = safe_col(col)


func has_pixel_at(cx: float, cy: float, target_part: int = -1) -> bool:
	var x := int(round(_sx(cx)))
	var y := int(round(_sy(cy)))
	if not _in_inner(x, y):
		return false
	var idx := y * px_w + x
	if _colors[idx].a < 0.5:
		return false
	return target_part < 0 or _parts[idx] == target_part


func fill_ellipse_rot(
	cx: float,
	cy: float,
	rx: float,
	ry: float,
	angle_rad: float,
	part_id: int,
	ramp: Dictionary,
	opts: Dictionary = {}
) -> void:
	## Rotated ellipse with analytical 2.5D spherical normal lighting + optional belly countershading!
	var srx := rx * _scale
	var sry := ry * _scale
	if srx < 0.35 or sry < 0.35:
		return
	var scx := _sx(cx)
	var scy := _sy(cy)
	var ca := cos(-angle_rad)
	var sa := sin(-angle_rad)
	var cos_a := cos(angle_rad)
	var sin_a := sin(angle_rad)
	var bound := ceilf(maxf(srx, sry)) + 1.0
	var x0 := maxi(1, int(floor(scx - bound)))
	var x1 := mini(px_w - 2, int(ceil(scx + bound)))
	var y0 := maxi(1, int(floor(scy - bound)))
	var y1 := mini(px_h - 2, int(ceil(scy + bound)))
	var rid := _register_ramp(ramp)
	var del := bool(opts.get("delicate", ramp.get("delicate", false)))
	var belly_ramp: Dictionary = opts.get("belly_ramp", {}) as Dictionary
	var has_belly := not belly_ramp.is_empty()
	var belly_rid := _register_ramp(belly_ramp) if has_belly else rid
	var belly_y := float(opts.get("belly_y", 0.34))
	var gloss := bool(opts.get("gloss", false))
	var flat_tone := int(opts.get("flat_tone", -1))

	var r_sh: Color = ramp["sh"] as Color
	var r_mid: Color = ramp["mid"] as Color
	var r_lt: Color = ramp["lt"] as Color
	var r_hi: Color = ramp["hi"] as Color
	var b_sh: Color = (belly_ramp["sh"] as Color) if has_belly else r_sh
	var b_mid: Color = (belly_ramp["mid"] as Color) if has_belly else r_mid
	var b_lt: Color = (belly_ramp["lt"] as Color) if has_belly else r_lt
	var b_hi: Color = (belly_ramp["hi"] as Color) if has_belly else r_hi
	var inv_srx := 1.0 / srx
	var inv_sry := 1.0 / sry
	var lx_l := LIGHT_DIR_3D.x
	var ly_l := LIGHT_DIR_3D.y
	var lz_l := LIGHT_DIR_3D.z

	for y in range(y0, y1 + 1):
		var py := float(y) - scy
		for x in range(x0, x1 + 1):
			var px := float(x) - scx
			var lx := (px * ca - py * sa) * inv_srx
			var ly := (px * sa + py * ca) * inv_sry
			var d2 := lx * lx + ly * ly
			if d2 > 1.0:
				continue
			var nz := sqrt(maxf(0.0, 1.0 - d2))
			var wx := lx * cos_a - ly * sin_a
			var wy := lx * sin_a + ly * cos_a
			var nx := wx * 0.85
			var ny := wy * 0.85
			var inv_nlen := 1.0 / sqrt(maxf(1e-6, nx * nx + ny * ny + nz * nz))
			var ndl := clampf((nx * lx_l + ny * ly_l + nz * lz_l) * inv_nlen * 0.62 + 0.44, 0.0, 1.0)
			if gloss and wx < -0.10 and wy < -0.15 and nz > 0.68:
				ndl = 0.92
			var use_belly := has_belly and ly > belly_y
			var use_rid := belly_rid if use_belly else rid
			if use_belly:
				ndl = clampf(ndl + 0.16, 0.0, 1.0)
			var tone := flat_tone if flat_tone >= 0 else (3 if ndl >= 0.78 else (2 if ndl >= 0.54 else (1 if ndl >= 0.28 else 0)))
			var col_out: Color
			if use_belly:
				col_out = b_hi if tone >= 3 else (b_lt if tone == 2 else (b_mid if tone == 1 else b_sh))
			else:
				col_out = r_hi if tone >= 3 else (r_lt if tone == 2 else (r_mid if tone == 1 else r_sh))
			_write_px_raw(x, y, col_out, part_id, use_rid, tone, del)


func draw_spine(
	ctrl_pts: Array,
	part_id: int,
	ramp: Dictionary,
	opts: Dictionary = {}
) -> void:
	## Draws an organic variable-width body along a smooth Catmull-Rom spine using
	## sample-driven local-radius stamping (14x-25x faster than full bbox x samples scan, zero sqrt in inner loop).
	if ctrl_pts.size() < 2:
		return
	var rid := _register_ramp(ramp)
	var del := bool(opts.get("delicate", ramp.get("delicate", false)))
	var belly_ramp: Dictionary = opts.get("belly_ramp", {}) as Dictionary
	var has_belly := not belly_ramp.is_empty()
	var belly_rid := _register_ramp(belly_ramp) if has_belly else rid
	var belly_cut := float(opts.get("belly_cut", 0.30))
	var dorsal_ridge := bool(opts.get("dorsal_ridge", false))
	var lateral_line := bool(opts.get("lateral_line", false))
	var tex_mode := String(opts.get("texture", "none"))
	var samples := int(opts.get("samples", 56))
	var n_ctrl := ctrl_pts.size()

	# Pre-sample Catmull-Rom spline in target pixel space
	var pts := PackedVector2Array()
	var r_tops := PackedFloat32Array()
	var r_bots := PackedFloat32Array()
	pts.resize(samples + 1)
	r_tops.resize(samples + 1)
	r_bots.resize(samples + 1)

	for s_i in range(samples + 1):
		var u := float(s_i) / float(samples) * float(n_ctrl - 1)
		var seg := mini(int(floor(u)), n_ctrl - 2)
		var t := u - float(seg)
		var p0: Vector4 = ctrl_pts[maxi(0, seg - 1)] as Vector4
		var p1: Vector4 = ctrl_pts[seg] as Vector4
		var p2: Vector4 = ctrl_pts[seg + 1] as Vector4
		var p3: Vector4 = ctrl_pts[mini(n_ctrl - 1, seg + 2)] as Vector4
		var t2 := t * t
		var t3 := t2 * t
		var q := 0.5 * (
			(2.0 * p1)
			+ (-p0 + p2) * t
			+ (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2
			+ (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3
		)
		pts[s_i] = Vector2(_sx(q.x), _sy(q.y))
		r_tops[s_i] = maxf(0.15, q.z * _scale)
		r_bots[s_i] = maxf(0.15, q.w * _scale)

	# Compute bounding box
	var min_x := float(px_w)
	var max_x := 0.0
	var min_y := float(px_h)
	var max_y := 0.0
	for s_i in range(samples + 1):
		var rr := maxf(r_tops[s_i], r_bots[s_i]) + 1.0
		min_x = minf(min_x, pts[s_i].x - rr)
		max_x = maxf(max_x, pts[s_i].x + rr)
		min_y = minf(min_y, pts[s_i].y - rr)
		max_y = maxf(max_y, pts[s_i].y + rr)

	var ix0 := maxi(1, int(floor(min_x)))
	var ix1 := mini(px_w - 2, int(ceil(max_x)))
	var iy0 := maxi(1, int(floor(min_y)))
	var iy1 := mini(px_h - 2, int(ceil(max_y)))
	if ix1 < ix0 or iy1 < iy0:
		return

	# Precompute continuous unit normals along spine (fixes 180-deg flip on vertical inflection curves)
	var normals := PackedVector2Array()
	normals.resize(samples + 1)
	for s_i in range(samples + 1):
		var a := pts[maxi(0, s_i - 1)]
		var b := pts[mini(samples, s_i + 1)]
		var tang := b - a
		if tang.length_squared() < 0.0001:
			tang = Vector2(1.0, 0.0)
		else:
			tang = tang.normalized()
		var nrm := Vector2(-tang.y, tang.x)
		if s_i == 0:
			if tang.x < 0.0 and absf(tang.x) >= absf(tang.y):
				nrm = -nrm
		elif nrm.dot(normals[s_i - 1]) < 0.0:
			nrm = -nrm
		normals[s_i] = nrm

	# Sample-driven local-radius stamping into tight bbox buffers (0 sqrt in inner loop!)
	var bw := ix1 - ix0 + 1
	var bh := iy1 - iy0 + 1
	var bn := bw * bh
	var best_d2 := PackedFloat32Array()
	best_d2.resize(bn)
	best_d2.fill(1e9)
	var best_s := PackedInt32Array()
	best_s.resize(bn)
	var best_v := PackedFloat32Array()
	best_v.resize(bn)

	for s_i in range(samples + 1):
		var sp_p := pts[s_i]
		var nrm := normals[s_i]
		var rt := r_tops[s_i]
		var rb := r_bots[s_i]
		var rmax := maxf(rt, rb) + 0.45
		var sx0 := maxi(ix0, int(floor(sp_p.x - rmax)))
		var sx1 := mini(ix1, int(ceil(sp_p.x + rmax)))
		var sy0 := maxi(iy0, int(floor(sp_p.y - rmax)))
		var sy1 := mini(iy1, int(ceil(sp_p.y + rmax)))
		for y in range(sy0, sy1 + 1):
			var dy := float(y) - sp_p.y
			var row_b := (y - iy0) * bw
			for x in range(sx0, sx1 + 1):
				var dx := float(x) - sp_p.x
				var proj := dx * nrm.x + dy * nrm.y
				var r_use := rb if proj >= 0.0 else rt
				var inv_r := 1.0 / maxf(0.2, r_use)
				var v_norm := proj * inv_r
				if absf(v_norm) > 1.05:
					continue
				var diff_len2 := dx * dx + dy * dy
				var cap_r := r_use + 0.35
				if diff_len2 > cap_r * cap_r:
					continue
				var tang_d2 := maxf(0.0, diff_len2 - proj * proj)
				var v2 := v_norm * v_norm
				var d2 := tang_d2 + v2 * 0.22
				var bi := row_b + (x - ix0)
				if d2 < best_d2[bi]:
					var along_den := maxf(0.45, r_use)
					if tang_d2 / (along_den * along_den) + v2 <= 1.02:
						best_d2[bi] = d2
						best_s[bi] = s_i
						best_v[bi] = clampf(v_norm, -1.0, 1.0)

	var r_sh: Color = ramp["sh"] as Color
	var r_mid: Color = ramp["mid"] as Color
	var r_lt: Color = ramp["lt"] as Color
	var r_hi: Color = ramp["hi"] as Color
	var b_sh: Color = (belly_ramp["sh"] as Color) if has_belly else r_sh
	var b_mid: Color = (belly_ramp["mid"] as Color) if has_belly else r_mid
	var b_lt: Color = (belly_ramp["lt"] as Color) if has_belly else r_lt
	var b_hi: Color = (belly_ramp["hi"] as Color) if has_belly else r_hi
	var inv_samples := 1.0 / float(maxi(1, samples))
	var lx_l := LIGHT_DIR_3D.x
	var ly_l := LIGHT_DIR_3D.y
	var lz_l := LIGHT_DIR_3D.z

	for y in range(iy0, iy1 + 1):
		var row_b := (y - iy0) * bw
		for x in range(ix0, ix1 + 1):
			var bi := row_b + (x - ix0)
			if best_d2[bi] > 1e8:
				continue
			var s_idx := best_s[bi]
			var bv := best_v[bi]
			var bu := float(s_idx) * inv_samples
			var nrm := normals[s_idx]
			var nz := sqrt(maxf(0.0, 1.0 - bv * bv))
			var nx := nrm.x * bv * 0.9
			var ny := nrm.y * bv * 0.9
			var inv_nlen := 1.0 / sqrt(maxf(1e-6, nx * nx + ny * ny + nz * nz))
			var ndl := clampf((nx * lx_l + ny * ly_l + nz * lz_l) * inv_nlen * 0.62 + 0.44, 0.0, 1.0)
			if dorsal_ridge and bv < -0.68:
				ndl = clampf(ndl + 0.14, 0.0, 1.0)

			var use_belly := has_belly and bv > belly_cut
			var use_rid := belly_rid if use_belly else rid
			if use_belly:
				ndl = clampf(ndl + 0.14, 0.0, 1.0)

			if lateral_line and absf(bv - 0.06) < 0.16 and bu > 0.18 and bu < 0.80:
				ndl = clampf(ndl + 0.24, 0.0, 0.96)
			elif tex_mode == "scales" and bv > -0.55 and bv < belly_cut:
				if ((x + y) % 3 == 0) and (x % 2 == 0):
					ndl = clampf(ndl + 0.18, 0.0, 0.95)
				elif ((x + y * 2) % 4 == 0):
					ndl = clampf(ndl - 0.12, 0.05, 1.0)
			elif tex_mode == "shimmer" and bv > -0.45 and bv < 0.25:
				if (x + y) % 4 == 0:
					ndl = clampf(ndl + 0.20, 0.0, 0.98)

			var tone := 3 if ndl >= 0.78 else (2 if ndl >= 0.54 else (1 if ndl >= 0.28 else 0))
			var col_out: Color
			if use_belly:
				col_out = b_hi if tone >= 3 else (b_lt if tone == 2 else (b_mid if tone == 1 else b_sh))
			else:
				col_out = r_hi if tone >= 3 else (r_lt if tone == 2 else (r_mid if tone == 1 else r_sh))
			_write_px_raw(x, y, col_out, part_id, use_rid, tone, del)


static func _chaikin_smooth(pts: Array, closed: bool, iters: int = 2) -> Array:
	var cur := pts.duplicate()
	for _it in range(iters):
		if cur.size() < 3:
			break
		var nxt: Array = []
		var n := cur.size()
		var lim := n if closed else (n - 1)
		if not closed:
			nxt.append(cur[0])
		for i in range(lim):
			var a: Vector2 = cur[i] as Vector2
			var b: Vector2 = cur[(i + 1) % n] as Vector2
			nxt.append(a.lerp(b, 0.25))
			nxt.append(a.lerp(b, 0.75))
		if not closed:
			nxt.append(cur[n - 1])
		cur = nxt
	return cur


func fill_poly(
	raw_pts: Array,
	part_id: int,
	ramp: Dictionary,
	opts: Dictionary = {}
) -> void:
	## Scanline-fills an arbitrary polygon (optionally Chaikin-smoothed) with directional 2.5D shading!
	if raw_pts.size() < 3:
		return
	var smooth_iters := int(opts.get("smooth", 0))
	var pts_src := _chaikin_smooth(raw_pts, true, smooth_iters) if smooth_iters > 0 else raw_pts
	var n := pts_src.size()
	var pts := PackedVector2Array()
	pts.resize(n)
	var min_x := float(px_w)
	var max_x := 0.0
	var min_y := float(px_h)
	var max_y := 0.0
	for i in range(n):
		var v: Vector2 = pts_src[i] as Vector2
		var p := Vector2(_sx(v.x), _sy(v.y))
		pts[i] = p
		min_x = minf(min_x, p.x)
		max_x = maxf(max_x, p.x)
		min_y = minf(min_y, p.y)
		max_y = maxf(max_y, p.y)

	var ix0 := maxi(1, int(floor(min_x)))
	var ix1 := mini(px_w - 2, int(ceil(max_x)))
	var iy0 := maxi(1, int(floor(min_y)))
	var iy1 := mini(px_h - 2, int(ceil(max_y)))
	var span_x := maxf(1.0, max_x - min_x)
	var span_y := maxf(1.0, max_y - min_y)
	var rid := _register_ramp(ramp)
	var del := bool(opts.get("delicate", ramp.get("delicate", false)))
	var gloss := bool(opts.get("gloss", false))
	var shade_bias := float(opts.get("shade_bias", 0.0))
	var flat_tone := int(opts.get("flat_tone", -1))
	var rib_dir := String(opts.get("ribs", "")) # "radial" | "h" | "v" | ""
	var center := Vector2((min_x + max_x) * 0.5, (min_y + max_y) * 0.5)
	var grad_axis: Vector2 = opts.get("grad_axis", LIGHT_DIR_2D) as Vector2
	if grad_axis.length_squared() < 0.001:
		grad_axis = LIGHT_DIR_2D
	else:
		grad_axis = grad_axis.normalized()
	var r_sh: Color = ramp["sh"] as Color
	var r_mid: Color = ramp["mid"] as Color
	var r_lt: Color = ramp["lt"] as Color
	var r_hi: Color = ramp["hi"] as Color
	var inv_half_x := 2.0 / span_x
	var inv_half_y := 2.0 / span_y

	for y in range(iy0, iy1 + 1):
		var fy := float(y) + 0.05
		var xs: Array[float] = []
		for i in range(n):
			var a := pts[i]
			var b := pts[(i + 1) % n]
			if (a.y <= fy and b.y > fy) or (b.y <= fy and a.y > fy):
				var t := (fy - a.y) / (b.y - a.y)
				xs.append(a.x + t * (b.x - a.x))
		if xs.size() < 2:
			continue
		xs.sort()
		var pair_i := 0
		var v := (float(y) - center.y) * inv_half_y
		while pair_i + 1 < xs.size():
			var lx0 := maxi(ix0, int(ceil(xs[pair_i] - 0.35)))
			var lx1 := mini(ix1, int(floor(xs[pair_i + 1] + 0.35)))
			for x in range(lx0, lx1 + 1):
				var u := (float(x) - center.x) * inv_half_x
				var ndl := clampf((u * grad_axis.x + v * grad_axis.y) * 0.36 + 0.52 + shade_bias, 0.0, 1.0)
				if gloss and ndl > 0.70 and u < 0.05 and v < 0.05:
					ndl = 0.90
				if rib_dir == "v" and (x % 2 == 0):
					ndl = clampf(ndl + 0.14, 0.0, 0.96)
				elif rib_dir == "h" and (y % 2 == 0):
					ndl = clampf(ndl + 0.14, 0.0, 0.96)
				elif rib_dir == "radial":
					var ang := atan2(float(y) - center.y, float(x) - center.x)
					if sin(ang * 10.0) > 0.2:
						ndl = clampf(ndl + 0.16, 0.0, 0.96)
				var tone := flat_tone if flat_tone >= 0 else (3 if ndl >= 0.78 else (2 if ndl >= 0.54 else (1 if ndl >= 0.28 else 0)))
				var col_out := r_hi if tone >= 3 else (r_lt if tone == 2 else (r_mid if tone == 1 else r_sh))
				_write_px_raw(x, y, col_out, part_id, rid, tone, del)
			pair_i += 2


func draw_limb(
	p0_c: Vector2,
	p1_c: Vector2,
	r0_c: float,
	r1_c: float,
	part_id: int,
	ramp: Dictionary,
	opts: Dictionary = {}
) -> void:
	## Tapered smooth pixel capsule from p0 to p1 with radii r0..r1.
	## When radii <= 0.65, draws a crisp 1px Bresenham-clean line (ideal for antennae/legs/barbels).
	var p0 := Vector2(_sx(p0_c.x), _sy(p0_c.y))
	var p1 := Vector2(_sx(p1_c.x), _sy(p1_c.y))
	var r0 := r0_c * _scale
	var r1 := r1_c * _scale
	var rid := _register_ramp(ramp)
	var del := bool(opts.get("delicate", ramp.get("delicate", false)))
	var gloss := bool(opts.get("gloss", false))
	var flat_tone := int(opts.get("flat_tone", -1))
	var r_sh: Color = ramp["sh"] as Color
	var r_mid: Color = ramp["mid"] as Color
	var r_lt: Color = ramp["lt"] as Color
	var r_hi: Color = ramp["hi"] as Color

	if maxf(r0, r1) <= 0.68:
		var steps := maxi(1, int(ceil(p0.distance_to(p1) * 1.4)))
		for i in range(steps + 1):
			var t := float(i) / float(steps)
			var p := p0.lerp(p1, t)
			var tone := flat_tone if flat_tone >= 0 else (2 if t < 0.35 else (1 if t < 0.75 else 0))
			var col_out := r_hi if tone >= 3 else (r_lt if tone == 2 else (r_mid if tone == 1 else r_sh))
			_write_px_raw(int(round(p.x)), int(round(p.y)), col_out, part_id, rid, tone, del)
		return

	var seg := p1 - p0
	var len2 := maxf(0.0001, seg.length_squared())
	var rmax := maxf(r0, r1) + 1.0
	var ix0 := maxi(1, int(floor(minf(p0.x, p1.x) - rmax)))
	var ix1 := mini(px_w - 2, int(ceil(maxf(p0.x, p1.x) + rmax)))
	var iy0 := maxi(1, int(floor(minf(p0.y, p1.y) - rmax)))
	var iy1 := mini(px_h - 2, int(ceil(maxf(p0.y, p1.y) + rmax)))
	var lx_l := LIGHT_DIR_3D.x
	var ly_l := LIGHT_DIR_3D.y
	var lz_l := LIGHT_DIR_3D.z
	for y in range(iy0, iy1 + 1):
		for x in range(ix0, ix1 + 1):
			var p := Vector2(float(x), float(y))
			var t := clampf((p - p0).dot(seg) / len2, 0.0, 1.0)
			var closest := p0 + seg * t
			var r := lerpf(r0, r1, t)
			var d := p - closest
			var dlen2 := d.length_squared()
			var r_lim := r + 0.15
			if dlen2 > r_lim * r_lim:
				continue
			var inv_r := 1.0 / maxf(0.2, r)
			var n2x := d.x * inv_r
			var n2y := d.y * inv_r
			var nz := sqrt(maxf(0.0, 1.0 - minf(1.0, n2x * n2x + n2y * n2y)))
			var nx := n2x * 0.85
			var ny := n2y * 0.85
			var inv_nlen := 1.0 / sqrt(maxf(1e-6, nx * nx + ny * ny + nz * nz))
			var ndl := clampf((nx * lx_l + ny * ly_l + nz * lz_l) * inv_nlen * 0.62 + 0.44, 0.0, 1.0)
			if gloss and ndl > 0.70 and nz > 0.65:
				ndl = 0.90
			var tone := flat_tone if flat_tone >= 0 else (3 if ndl >= 0.78 else (2 if ndl >= 0.54 else (1 if ndl >= 0.28 else 0)))
			var col_out := r_hi if tone >= 3 else (r_lt if tone == 2 else (r_mid if tone == 1 else r_sh))
			_write_px_raw(x, y, col_out, part_id, rid, tone, del)


func draw_polyline(pts: Array, r_start: float, r_end: float, part_id: int, ramp: Dictionary, opts: Dictionary = {}) -> void:
	var n := pts.size()
	if n < 2:
		return
	for i in range(n - 1):
		var t0 := float(i) / float(n - 1)
		var t1 := float(i + 1) / float(n - 1)
		draw_limb(pts[i] as Vector2, pts[i + 1] as Vector2, lerpf(r_start, r_end, t0), lerpf(r_start, r_end, t1), part_id, ramp, opts)


func paint_spot_masked(cx: float, cy: float, rx: float, ry: float, col: Color, target_part: int = -1, angle_rad: float = 0.0) -> void:
	## Paints an organic elliptical patch/spot ONLY over existing pixels matching target_part.
	var scx := _sx(cx)
	var scy := _sy(cy)
	var srx := maxf(0.45, rx * _scale)
	var sry := maxf(0.45, ry * _scale)
	var ca := cos(-angle_rad)
	var sa := sin(-angle_rad)
	var bound := ceilf(maxf(srx, sry)) + 1.0
	var x0 := maxi(1, int(floor(scx - bound)))
	var x1 := mini(px_w - 2, int(ceil(scx + bound)))
	var y0 := maxi(1, int(floor(scy - bound)))
	var y1 := mini(px_h - 2, int(ceil(scy + bound)))
	var sc := safe_col(col)
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			var idx := y * px_w + x
			if _colors[idx].a < 0.5:
				continue
			if target_part >= 0 and _parts[idx] != target_part:
				continue
			var px := float(x) - scx
			var py := float(y) - scy
			var lx := (px * ca - py * sa) / srx
			var ly := (px * sa + py * ca) / sry
			if lx * lx + ly * ly <= 1.0:
				_colors[idx] = sc


func paint_spot_ramp_masked(cx: float, cy: float, rx: float, ry: float, spot_ramp: Dictionary, target_part: int = -1, angle_rad: float = 0.0) -> void:
	## Paints a shaded patch preserving the underlying pixel's tone (shadow/mid/light/hi) — ideal for koi/calico/clownfish!
	var scx := _sx(cx)
	var scy := _sy(cy)
	var srx := maxf(0.45, rx * _scale)
	var sry := maxf(0.45, ry * _scale)
	var ca := cos(-angle_rad)
	var sa := sin(-angle_rad)
	var bound := ceilf(maxf(srx, sry)) + 1.0
	var x0 := maxi(1, int(floor(scx - bound)))
	var x1 := mini(px_w - 2, int(ceil(scx + bound)))
	var y0 := maxi(1, int(floor(scy - bound)))
	var y1 := mini(px_h - 2, int(ceil(scy + bound)))
	var cols := [spot_ramp["sh"], spot_ramp["mid"], spot_ramp["lt"], spot_ramp["hi"]]
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			var idx := y * px_w + x
			if _colors[idx].a < 0.5:
				continue
			if target_part >= 0 and _parts[idx] != target_part:
				continue
			var px := float(x) - scx
			var py := float(y) - scy
			var lx := (px * ca - py * sa) / srx
			var ly := (px * sa + py * ca) / sry
			if lx * lx + ly * ly <= 1.0:
				var tn := clampi(int(_tones[idx]), 0, 3)
				_colors[idx] = safe_col(cols[tn] as Color)


func paint_line_masked(p0_c: Vector2, p1_c: Vector2, col: Color, target_part: int = -1, thickness: float = 0.5) -> void:
	var p0 := Vector2(_sx(p0_c.x), _sy(p0_c.y))
	var p1 := Vector2(_sx(p1_c.x), _sy(p1_c.y))
	var steps := maxi(1, int(ceil(p0.distance_to(p1) * 1.5)))
	var sc := safe_col(col)
	var rad := int(floor(thickness * _scale))
	for i in range(steps + 1):
		var p := p0.lerp(p1, float(i) / float(steps))
		var bx := int(round(p.x))
		var by := int(round(p.y))
		for dy in range(-rad, rad + 1):
			for dx in range(-rad, rad + 1):
				var x := bx + dx
				var y := by + dy
				if not _in_inner(x, y):
					continue
				var idx := y * px_w + x
				if _colors[idx].a >= 0.5 and (target_part < 0 or _parts[idx] == target_part):
					_colors[idx] = sc


func paint_vertical_band_masked(x_center: float, half_w: float, band_ramp: Dictionary, target_part: int = -1, y_min: float = 0.0, y_max: float = 32.0, curve_amp: float = 0.0) -> void:
	## Paints a curved vertical band (clownfish stripes, perch tiger bars, bee stripes!) honoring existing 3D shading!
	var cols := [band_ramp["sh"], band_ramp["mid"], band_ramp["lt"], band_ramp["hi"]]
	var iy0 := maxi(1, int(floor(_sy(y_min))))
	var iy1 := mini(px_h - 2, int(ceil(_sy(y_max))))
	var sy_mid := _sy((y_min + y_max) * 0.5)
	var sy_half := maxf(1.0, (y_max - y_min) * 0.5 * _scale)
	for y in range(iy0, iy1 + 1):
		var v := (float(y) - sy_mid) / sy_half
		var cx := _sx(x_center + curve_amp * (1.0 - v * v))
		var hw := half_w * _scale
		var ix0 := maxi(1, int(round(cx - hw + 0.05)))
		var ix1 := mini(px_w - 2, int(round(cx + hw - 0.05)))
		if ix1 < ix0:
			ix0 = clampi(int(round(cx)), 1, px_w - 2)
			ix1 = ix0
		for x in range(ix0, ix1 + 1):
			var idx := y * px_w + x
			if _colors[idx].a < 0.5:
				continue
			if target_part >= 0 and _parts[idx] != target_part:
				continue
			var tn := clampi(int(_tones[idx]), 0, 3)
			_colors[idx] = safe_col(cols[tn] as Color)


func draw_eye(cx: float, cy: float, style: String = "cute_2x2", ring_col: Color = Color("#F8F2E4")) -> void:
	var x := int(round(_sx(cx)))
	var y := int(round(_sy(cy)))
	var eye_r := _register_ramp(make_ramp(INK_EYE_DARK))
	match style:
		"dot":
			_write_px_raw(x, y, INK_EYE_DARK, 90, eye_r, 4, false)
		"dot_shine":
			_write_px_raw(x, y, INK_EYE_DARK, 90, eye_r, 4, false)
			if px_size >= 28:
				_write_px_raw(x - 1, y, safe_col(ring_col), 90, eye_r, 4, false)
		"cute_2x2":
			if px_size >= 26:
				_write_px_raw(x, y, INK_EYE_SHINE, 90, eye_r, 4, false)
				_write_px_raw(x + 1, y, INK_EYE_DARK, 90, eye_r, 4, false)
				_write_px_raw(x, y + 1, INK_EYE_DARK, 90, eye_r, 4, false)
				_write_px_raw(x + 1, y + 1, INK_EYE_DARK, 90, eye_r, 4, false)
			else:
				_write_px_raw(x, y, INK_EYE_DARK, 90, eye_r, 4, false)
		"ringed":
			if px_size >= 28:
				for dy in range(-1, 2):
					for dx in range(-1, 2):
						if absi(dx) + absi(dy) <= 1:
							_write_px_raw(x + dx, y + dy, safe_col(ring_col), 90, eye_r, 4, false)
				_write_px_raw(x, y, INK_EYE_DARK, 90, eye_r, 4, false)
				_write_px_raw(x + 1, y, INK_EYE_DARK, 90, eye_r, 4, false)
				_write_px_raw(x, y - 1, INK_EYE_SHINE, 90, eye_r, 4, false)
			else:
				_write_px_raw(x, y, INK_EYE_DARK, 90, eye_r, 4, false)
		"big_3x3":
			if px_size >= 28:
				for dy in range(-1, 2):
					for dx in range(-1, 2):
						if absi(dx) == 1 and absi(dy) == 1:
							continue
						_write_px_raw(x + dx, y + dy, safe_col(ring_col), 90, eye_r, 4, false)
				_write_px_raw(x, y, INK_EYE_DARK, 90, eye_r, 4, false)
				_write_px_raw(x + 1, y, INK_EYE_DARK, 90, eye_r, 4, false)
				_write_px_raw(x, y + 1, INK_EYE_DARK, 90, eye_r, 4, false)
				_write_px_raw(x, y - 1, INK_EYE_SHINE, 90, eye_r, 4, false)
			else:
				_write_px_raw(x, y, INK_EYE_DARK, 90, eye_r, 4, false)
		"fierce":
			_write_px_raw(x, y, INK_EYE_DARK, 90, eye_r, 4, false)
			_write_px_raw(x + 1, y, INK_EYE_DARK, 90, eye_r, 4, false)
			_write_px_raw(x, y + 1, safe_col(ring_col), 90, eye_r, 4, false)
			_write_px_raw(x + 1, y + 1, INK_EYE_DARK, 90, eye_r, 4, false)
			_write_px_raw(x - 1, y - 1, INK_WARM_DARK, 90, eye_r, 4, false)
		"sleep":
			_write_px_raw(x - 1, y, INK_EYE_DARK, 90, eye_r, 4, false)
			_write_px_raw(x, y + 1, INK_EYE_DARK, 90, eye_r, 4, false)
			_write_px_raw(x + 1, y, INK_EYE_DARK, 90, eye_r, 4, false)


func finalize(opts: Dictionary = {}) -> Image:
	## Composites internal part-separation creases (optional) and selective hue-shifted 1px pixel outline
	## directly into a PackedByteArray (zero per-pixel set_pixel FFI overhead).
	var crease_parts: bool = bool(opts.get("crease_parts", true))
	var bytes := PackedByteArray()
	bytes.resize(px_w * px_h * 4)
	bytes.fill(0)

	# 1. Copy pixels & optionally apply subtle 1px shadow separation where a foreground part overlaps a lower part
	for y in range(px_h):
		var row_i := y * px_w
		for x in range(px_w):
			var idx := row_i + x
			var c := _colors[idx]
			if c.a < 0.5:
				continue
			if crease_parts and _tones[idx] < 4 and _parts[idx] > 0:
				var p_self := _parts[idx]
				var below_diff := false
				if y + 1 < px_h:
					var bi := idx + px_w
					if _colors[bi].a >= 0.5 and _parts[bi] > 0 and _parts[bi] < p_self:
						below_diff = true
				if not below_diff and x + 1 < px_w:
					var ri := idx + 1
					if _colors[ri].a >= 0.5 and _parts[ri] > 0 and _parts[ri] < p_self:
						below_diff = true
				if below_diff and _ramp_ids[idx] >= 0 and _ramp_ids[idx] < _ramps.size():
					if _delicate[idx] == 0:
						var rm := _ramps[_ramp_ids[idx]]
						c = c.lerp(rm["deep"] as Color, 0.42)
			var sc := safe_col(c)
			var bo := idx * 4
			bytes[bo] = clampi(int(roundf(sc.r * 255.0)), 0, 255)
			bytes[bo + 1] = clampi(int(roundf(sc.g * 255.0)), 0, 255)
			bytes[bo + 2] = clampi(int(roundf(sc.b * 255.0)), 0, 255)
			bytes[bo + 3] = 255

	# 2. Selective hue-shifted 1px pixel outline (4-connected)
	for y in range(px_h):
		var row_i := y * px_w
		for x in range(px_w):
			var idx := row_i + x
			if _colors[idx].a >= 0.5:
				continue
			var src_idx := -1
			var is_shadow_edge := false
			if y > 0 and _colors[idx - px_w].a >= 0.5:
				src_idx = idx - px_w
				is_shadow_edge = true
			elif x > 0 and _colors[idx - 1].a >= 0.5:
				src_idx = idx - 1
				is_shadow_edge = true
			elif y + 1 < px_h and _colors[idx + px_w].a >= 0.5:
				src_idx = idx + px_w
				is_shadow_edge = false
			elif x + 1 < px_w and _colors[idx + 1].a >= 0.5:
				src_idx = idx + 1
				is_shadow_edge = false
			if src_idx < 0:
				continue
			var out_c := INK_WARM_DARK
			var rid := _ramp_ids[src_idx]
			if rid >= 0 and rid < _ramps.size():
				var rm := _ramps[rid]
				out_c = (rm["out_dark"] if is_shadow_edge else rm["out_lit"]) as Color
			var sc := safe_col(out_c)
			var bo := idx * 4
			bytes[bo] = clampi(int(roundf(sc.r * 255.0)), 0, 255)
			bytes[bo + 1] = clampi(int(roundf(sc.g * 255.0)), 0, 255)
			bytes[bo + 2] = clampi(int(roundf(sc.b * 255.0)), 0, 255)
			bytes[bo + 3] = 255

	return Image.create_from_data(px_w, px_h, false, Image.FORMAT_RGBA8, bytes)


static func crop_bottom_anchored(src: Image, pad_x: int = 1, pad_top: int = 1, pad_bot: int = 0) -> Image:
	## Tight-crops a sprite to its actual non-transparent pixel bounds (anchored cleanly at bottom)
	## with even dimensions using C++ Image.get_used_rect() (zero GDScript pixel loops).
	var used := src.get_used_rect()
	if not used.has_area():
		return src
	var cw := used.size.x
	var ch := used.size.y
	var out_w := cw + pad_x * 2
	var out_h := ch + pad_top + pad_bot
	if out_w % 2 == 1:
		out_w += 1
	if out_h % 2 == 1:
		out_h += 1
	var out := Image.create_empty(out_w, out_h, false, Image.FORMAT_RGBA8)
	out.fill(Color(0.0, 0.0, 0.0, 0.0))
	var dst_x := (out_w - cw) / 2
	var dst_y := out_h - ch - pad_bot
	out.blit_rect(src, used, Vector2i(dst_x, dst_y))
	return out


static func crop_pair_bottom_anchored(img0: Image, img1: Image, pad_x: int = 1, pad_top: int = 1, pad_bot: int = 0) -> Array[Image]:
	## Tight-crops a 2-frame animated sprite pair to their shared union bounding box using C++ Image.get_used_rect().
	var r0 := img0.get_used_rect()
	var r1 := img1.get_used_rect()
	var used := r0.merge(r1) if (r0.has_area() and r1.has_area()) else (r0 if r0.has_area() else r1)
	if not used.has_area():
		return [img0, img1]
	var cw := used.size.x
	var ch := used.size.y
	var out_w := cw + pad_x * 2
	var out_h := ch + pad_top + pad_bot
	if out_w % 2 == 1:
		out_w += 1
	if out_h % 2 == 1:
		out_h += 1
	var dst_x := (out_w - cw) / 2
	var dst_y := out_h - ch - pad_bot
	var res: Array[Image] = []
	for src in [img0, img1]:
		var o := Image.create_empty(out_w, out_h, false, Image.FORMAT_RGBA8)
		o.fill(Color(0.0, 0.0, 0.0, 0.0))
		o.blit_rect(src as Image, used, Vector2i(dst_x, dst_y))
		res.append(o)
	return res
