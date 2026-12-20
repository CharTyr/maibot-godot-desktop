extends RefCounted
class_name IsleCharacterStudioThumbs
## Pure-CPU pixel-perfect VoxelActorRig thumbnail baker & face-style color helper for ValleyCharacterStudio.
## Directly rasterizes the exact sculpted 3D meshes built by VoxelActorRig (bangs, sides, rear waves,
## locks, garments, hats, wings, clips & glasses) at flattering 3/4 angles with dynamic zero-clip framing
## so every hairstyle and outfit card reads unmistakably in both live Metal Forward+ and --headless runs.

const P = preload("res://scripts/voxel_character/voxel_patterns.gd")
const Atlas = preload("res://scripts/voxel_character/voxel_clover_atlas.gd")
const Wardrobe = preload("res://scripts/voxel_character/voxel_wardrobe.gd")
const PaintBook = preload("res://scripts/voxel_character/voxel_paint_book.gd")
const ActorRig = preload("res://scripts/voxel_character/voxel_actor_rig.gd")

const MANNEQUIN_SKIN := Color("#EFE4D2")
const MAX_CACHE_ENTRIES := 320
const THUMB_PITCH_DEG := -18.0
const THUMB_Y_COMP := 1.0 / cos(deg_to_rad(18.0))
const LIGHT_DIR := Vector3(0.42, 0.72, 0.56)

# Curated Nintendo-cozy eye color presets (strictly zero pure-black)
const EYE_PRESETS: Array[Dictionary] = [
	{"name": "晴空蓝", "top": "2b58b6", "bot": "66c8ff"},
	{"name": "焦糖琥", "top": "945128", "bot": "f2b45c"},
	{"name": "森林翠", "top": "2d754a", "bot": "7ad896"},
	{"name": "樱花莓", "top": "b64268", "bot": "fa9cc0"},
	{"name": "星夜紫", "top": "54429e", "bot": "a89cf8"},
	{"name": "暖茶褐", "top": "5b3a32", "bot": "b47b62"},
	{"name": "珊瑚绯", "top": "b8443c", "bot": "f88d72"},
	{"name": "浅冰灰", "top": "5c7288", "bot": "b8d6ec"},
]

# Curated blush presets ("" clears cheek blush cleanly)
const BLUSH_PRESETS: Array[Dictionary] = [
	{"name": "蜜桃", "hex": "f9b5a0"},
	{"name": "樱桃", "hex": "f28d9b"},
	{"name": "暖杏", "hex": "f8b884"},
	{"name": "淡莓", "hex": "df9ec2"},
	{"name": "无", "hex": ""},
]

# Locks that primarily display from the back (high ponytail / back bow / half-up)
const REAR_LOCKS_INDICES: Array[int] = [4, 9, 10]
# Locks positioned on viewer-right side (side braid) that pop best at -26 deg
const RIGHT_SIDE_LOCKS_INDICES: Array[int] = [3]

static var _cache: Dictionary = {}


static func clear_cache() -> void:
	_cache.clear()


static func _put_cache(key: String, tex: ImageTexture) -> ImageTexture:
	if _cache.size() >= MAX_CACHE_ENTRIES:
		_cache.clear()
	_cache[key] = tex
	return tex


static func is_empty_style(slot: String, idx: int) -> bool:
	var opts: Array = P.OPTIONS.get(slot, []) as Array
	if opts.is_empty():
		return true
	if slot in ["locks", "hat", "back", "pin"]:
		return idx == 0
	if slot in ["bangs", "sides", "rear", "top", "bottom"]:
		return idx == opts.size() - 1
	return false


static func _build_partial_mannequin_skin(parts: Array[String], skin_col: Color) -> Image:
	var img := P.blank("skin")
	for part_name: String in parts:
		if not (P.BODY as Dictionary).has(part_name):
			continue
		for s in range(6):
			img.fill_rect(P.rect("skin", part_name, s), skin_col)
	return img


static func _empty_book_shell() -> PaintBook:
	var b := PaintBook.new()
	b.tone = MANNEQUIN_SKIN
	b.images["skin"] = P.blank("skin")
	b.images["face"] = P.blank("face")
	var bangs_n: int = (P.OPTIONS["bangs"] as Array).size()
	var sides_n: int = (P.OPTIONS["sides"] as Array).size()
	var rear_n: int = (P.OPTIONS["rear"] as Array).size()
	b.settings["bangs"] = maxi(0, bangs_n - 1)
	b.settings["sides"] = maxi(0, sides_n - 1)
	b.settings["rear"] = maxi(0, rear_n - 1)
	b.settings["locks"] = 0
	b.settings["top"] = int(Wardrobe.EMPTY.get("top", maxi(0, (P.OPTIONS["top"] as Array).size() - 1)))
	b.settings["bottom"] = int(Wardrobe.EMPTY.get("bottom", maxi(0, (P.OPTIONS["bottom"] as Array).size() - 1)))
	b.settings["shoes"] = int(Wardrobe.EMPTY.get("shoes", maxi(0, (P.OPTIONS["shoes"] as Array).size() - 1)))
	b.settings["hat"] = 0
	b.settings["back"] = 0
	b.settings["pin"] = 0
	b.settings["ratio"] = 0
	return b


static func _crop_square_tex(raw: Image, pad_px: int = 2, min_side: int = 40) -> ImageTexture:
	if raw == null or raw.is_empty():
		return null
	var used := raw.get_used_rect()
	if not used.has_area():
		return null
	var side := maxi(min_side, maxi(used.size.x, used.size.y) + pad_px * 2)
	var out := Image.create(side, side, false, Image.FORMAT_RGBA8)
	out.fill(Color(0.0, 0.0, 0.0, 0.0))
	var ox := (side - used.size.x) / 2
	var oy := (side - used.size.y) / 2
	out.blit_rect(raw, used, Vector2i(ox, oy))
	return ImageTexture.create_from_image(out)


static func _rect_has_opaque_pixel(tex: Image, r: Rect2i) -> bool:
	if tex == null or not r.has_area():
		return false
	var x0 := clampi(r.position.x, 0, tex.get_width() - 1)
	var y0 := clampi(r.position.y, 0, tex.get_height() - 1)
	var x1 := clampi(r.end.x, x0 + 1, tex.get_width())
	var y1 := clampi(r.end.y, y0 + 1, tex.get_height())
	for y in range(y0, y1):
		for x in range(x0, x1):
			if tex.get_pixel(x, y).a >= 0.5:
				return true
	return false


static func _apply_chromatic_outline(img: Image) -> void:
	var w := img.get_width()
	var h := img.get_height()
	var src := img.duplicate() as Image
	var dirs: Array[Vector2i] = [Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, -1), Vector2i(0, 1)]
	for y in h:
		for x in w:
			if src.get_pixel(x, y).a >= 0.5:
				continue
			var hit_c := Color.TRANSPARENT
			for d in dirs:
				var nx := x + d.x
				var ny := y + d.y
				if nx >= 0 and nx < w and ny >= 0 and ny < h:
					var nc := src.get_pixel(nx, ny)
					if nc.a >= 0.5:
						hit_c = nc
						break
			if hit_c.a >= 0.5:
				var rim := hit_c.darkened(0.56).lerp(Color("3b2732"), 0.58)
				rim.a = 1.0
				img.set_pixel(x, y, Atlas.sanitize_non_black(rim))


static func _raster_tri(
	img: Image, zbuf: PackedFloat32Array, tex: Image, r: Rect2i,
	a: Vector3, b: Vector3, c: Vector3,
	ua: Vector2, ub: Vector2, uc: Vector2, mult: Color
) -> void:
	var w := img.get_width()
	var h := img.get_height()
	var min_x := clampi(int(floorf(minf(a.x, minf(b.x, c.x)))), 0, w - 1)
	var max_x := clampi(int(ceilf(maxf(a.x, maxf(b.x, c.x)))), 0, w - 1)
	var min_y := clampi(int(floorf(minf(a.y, minf(b.y, c.y)))), 0, h - 1)
	var max_y := clampi(int(ceilf(maxf(a.y, maxf(b.y, c.y)))), 0, h - 1)
	var denom := (b.y - c.y) * (a.x - c.x) + (c.x - b.x) * (a.y - c.y)
	if absf(denom) < 1e-5:
		return
	var inv_d := 1.0 / denom
	var tex_w := tex.get_width() if tex != null else 0
	var tex_h := tex.get_height() if tex != null else 0
	var solid_c := Atlas.sanitize_non_black(mult.linear_to_srgb())
	for py in range(min_y, max_y + 1):
		var fy := float(py) + 0.5
		for px in range(min_x, max_x + 1):
			var fx := float(px) + 0.5
			var l1 := ((b.y - c.y) * (fx - c.x) + (c.x - b.x) * (fy - c.y)) * inv_d
			var l2 := ((c.y - a.y) * (fx - c.x) + (a.x - c.x) * (fy - c.y)) * inv_d
			var l3 := 1.0 - l1 - l2
			if l1 < -0.022 or l2 < -0.022 or l3 < -0.022:
				continue
			var z := l1 * a.z + l2 * b.z + l3 * c.z
			var idx := py * w + px
			if z <= zbuf[idx]:
				continue
			var out_c := solid_c
			if tex != null:
				var u := clampf(l1 * ua.x + l2 * ub.x + l3 * uc.x, 0.0, 0.999)
				var v := clampf(l1 * ua.y + l2 * ub.y + l3 * uc.y, 0.0, 0.999)
				var tx := clampi(r.position.x + int(u * float(r.size.x)), 0, tex_w - 1)
				var ty := clampi(r.position.y + int(v * float(r.size.y)), 0, tex_h - 1)
				var sc := tex.get_pixel(tx, ty)
				if sc.a < 0.5:
					continue
				var sc_lin := sc.srgb_to_linear()
				var lit := Color(sc_lin.r * mult.r, sc_lin.g * mult.g, sc_lin.b * mult.b, 1.0).linear_to_srgb()
				out_c = Atlas.sanitize_non_black(lit)
			zbuf[idx] = z
			img.set_pixel(px, py, out_c)


static func _render_rig_thumb(
	b: PaintBook, yaw_deg: float, pitch_deg: float,
	visible_skin_parts: Array[String], canvas_side: int = 58
) -> ImageTexture:
	## Builds a transient off-tree VoxelActorRig, rasterizes every visible sculpted quad at exact 3/4 yaw/pitch
	## with automatic projected bounding-box framing (zero cropping!) and immediately frees the rig (zero leaks).
	var rig := ActorRig.new()
	rig.setup(b)
	rig.painting_mode = true
	rig.pose(0.0)

	# Compose face onto working skin texture
	var skin_img: Image = (b.images["skin"] as Image).duplicate()
	var face_im: Image = b.images.get("face") as Image
	if face_im != null:
		var face_r := P.rect("face", "睁眼")
		skin_img.blend_rect(face_im, face_r, P.rect("skin", "头部").position)
	var sheets: Dictionary = {
		"skin": skin_img,
		"hair": b.images["hair"],
		"top": b.images["top"],
		"bottom": b.images["bottom"],
		"shoes": b.images["shoes"],
		"hat": b.images["hat"],
		"back": b.images["back"],
	}

	var model_rot := Basis(Vector3.UP, deg_to_rad(yaw_deg))
	var cam_rot := Basis(Vector3.RIGHT, -deg_to_rad(pitch_deg))
	var y_comp := 1.0 / maxf(cos(deg_to_rad(absf(pitch_deg))), 0.72)
	var light_n := LIGHT_DIR.normalized()

	# Pass 1: Collect all visible, non-empty camera-facing quads & exact projected 2D bounds
	var quads: Array = []
	var min_x := INF
	var max_x := -INF
	var min_y := INF
	var max_y := -INF
	for item_v in rig.surfaces:
		var mi := item_v as MeshInstance3D
		if mi == null or not is_instance_valid(mi) or not mi.visible or mi.mesh == null or not mi.has_meta("faces"):
			continue
		var sheet := String(mi.get_meta("sheet", ""))
		var f_list: Array = mi.get_meta("faces")
		if f_list.is_empty():
			continue
		if sheet == "skin":
			var p_nm := String((f_list[0] as Array)[4])
			if not (p_nm in visible_skin_parts):
				continue
		# Accumulate transform from MeshInstance3D up to rig root
		var rel_xf := Transform3D.IDENTITY
		var cur: Node3D = mi
		while cur != null and cur != rig:
			rel_xf = cur.transform * rel_xf
			cur = cur.get_parent() as Node3D
		var tex: Image = null if sheet.is_empty() else (sheets.get(sheet) as Image)
		var v_colors: PackedColorArray = PackedColorArray()
		if sheet.is_empty() and mi.mesh.get_surface_count() > 0:
			var arrs := mi.mesh.surface_get_arrays(0)
			if arrs.size() > Mesh.ARRAY_COLOR and arrs[Mesh.ARRAY_COLOR] is PackedColorArray:
				v_colors = arrs[Mesh.ARRAY_COLOR] as PackedColorArray

		for fi in range(f_list.size()):
			var f: Array = f_list[fi]
			var n_local: Vector3 = f[3]
			var n_world := (model_rot * (rel_xf.basis * n_local)).normalized()
			var n_cam := cam_rot * n_world
			if n_cam.z <= 0.02:
				continue
			var r: Rect2i = f[6]
			if tex != null and not _rect_has_opaque_pixel(tex, r):
				continue
			var tint := Color.WHITE
			if sheet.is_empty() and fi * 6 < v_colors.size():
				tint = v_colors[fi * 6]
			var p_l: Vector3 = f[0]
			var h_l: Vector3 = f[1]
			var v_l: Vector3 = f[2]
			var q0 := _project_pt(rel_xf * p_l, model_rot, cam_rot, y_comp)
			var q1 := _project_pt(rel_xf * (p_l + h_l), model_rot, cam_rot, y_comp)
			var q2 := _project_pt(rel_xf * (p_l + v_l), model_rot, cam_rot, y_comp)
			var q3 := _project_pt(rel_xf * (p_l + h_l + v_l), model_rot, cam_rot, y_comp)
			for qp: Vector3 in [q0, q1, q2, q3]:
				min_x = minf(min_x, qp.x)
				max_x = maxf(max_x, qp.x)
				min_y = minf(min_y, qp.y)
				max_y = maxf(max_y, qp.y)
			# Crisp stepped cel-shading matching voxel_character.gdshader
			var ndotl := n_world.dot(light_n) * 0.5 + 0.5
			var stepped := (0.68 if ndotl >= 0.42 else 0.0) + (0.32 if ndotl >= 0.74 else 0.0)
			var shade_lin := Color(0.76, 0.78, 0.89).srgb_to_linear().lerp(Color(1.0, 0.99, 0.97).srgb_to_linear(), stepped)
			var tint_lin := tint.srgb_to_linear()
			var mult := Color(tint_lin.r * shade_lin.r, tint_lin.g * shade_lin.g, tint_lin.b * shade_lin.b, 1.0)
			quads.append([tex, r, q0, q1, q2, q3, mult])

	rig.free()

	if quads.is_empty() or not is_finite(min_x):
		return null

	# Pass 2: Map projected bounds cleanly into working square with guaranteed safe margin (zero clipping!)
	var pad := 4.0
	var span_x := maxf(0.05, max_x - min_x)
	var span_y := maxf(0.05, max_y - min_y)
	var avail := float(canvas_side) - pad * 2.0
	var scale_px := minf(avail / span_x, avail / span_y)
	var cx := (min_x + max_x) * 0.5
	var cy := (min_y + max_y) * 0.5
	var half_c := float(canvas_side) * 0.5

	var img := Image.create(canvas_side, canvas_side, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.0, 0.0, 0.0, 0.0))
	var zbuf := PackedFloat32Array()
	zbuf.resize(canvas_side * canvas_side)
	zbuf.fill(-1e9)

	for qd_v in quads:
		var qd: Array = qd_v
		var tex: Image = qd[0] as Image
		var r: Rect2i = qd[1]
		var q0: Vector3 = qd[2]
		var q1: Vector3 = qd[3]
		var q2: Vector3 = qd[4]
		var q3: Vector3 = qd[5]
		var mult: Color = qd[6]
		var s0 := Vector3(half_c + (q0.x - cx) * scale_px, half_c - (q0.y - cy) * scale_px, q0.z)
		var s1 := Vector3(half_c + (q1.x - cx) * scale_px, half_c - (q1.y - cy) * scale_px, q1.z)
		var s2 := Vector3(half_c + (q2.x - cx) * scale_px, half_c - (q2.y - cy) * scale_px, q2.z)
		var s3 := Vector3(half_c + (q3.x - cx) * scale_px, half_c - (q3.y - cy) * scale_px, q3.z)
		_raster_tri(img, zbuf, tex, r, s0, s1, s3, Vector2(0.0, 0.0), Vector2(1.0, 0.0), Vector2(1.0, 1.0), mult)
		_raster_tri(img, zbuf, tex, r, s0, s3, s2, Vector2(0.0, 0.0), Vector2(1.0, 1.0), Vector2(0.0, 1.0), mult)

	_apply_chromatic_outline(img)
	return _crop_square_tex(img, 2, 42)


static func _project_pt(p_rig: Vector3, model_rot: Basis, cam_rot: Basis, y_comp: float) -> Vector3:
	var pw := model_rot * p_rig
	pw.y *= y_comp
	return cam_rot * pw


static func get_hair_thumb(slot: String, idx: int, dye: Color) -> ImageTexture:
	if is_empty_style(slot, idx):
		return null
	var dye_hex := dye.to_html(false)
	var key := "rig_hair34:%s:%d:%s" % [slot, idx, dye_hex]
	if _cache.has(key):
		return _cache[key] as ImageTexture
	var b := _empty_book_shell()
	b.dye = dye
	var body_parts: Array[String] = ["头部"]
	if slot != "bangs":
		body_parts.append("躯干")
	b.images["skin"] = _build_partial_mannequin_skin(body_parts, MANNEQUIN_SKIN)
	b.images["face"] = P.faces("5c7288", "9eb8d2", "f2c4b4")
	var yaw_deg := 26.0
	var short_rear := mini(4, (P.OPTIONS["rear"] as Array).size() - 2)
	var short_sides := mini(4, (P.OPTIONS["sides"] as Array).size() - 2)
	match slot:
		"bangs":
			# Pair bangs with clean short sides & rear cap so silhouette looks lush while keeping every bang cut unmistakable!
			b.settings["bangs"] = idx
			b.settings["sides"] = short_sides
			b.settings["rear"] = short_rear
			yaw_deg = 24.0
		"sides":
			# 46-deg 3/4 side view spotlights cheek curls, jellyfish tails, ear braids & side drape!
			b.settings["sides"] = idx
			b.settings["rear"] = short_rear
			yaw_deg = 46.0
		"rear":
			# 140-deg back-3/4 view spotlights ALL 12 sculpted rear hair waves, layers & shoulder-to-waist length!
			b.settings["rear"] = idx
			yaw_deg = 140.0
		"locks":
			b.settings["locks"] = idx
			b.settings["bangs"] = 0
			b.settings["sides"] = short_sides
			b.settings["rear"] = short_rear
			if idx in REAR_LOCKS_INDICES:
				yaw_deg = 142.0
			elif idx in RIGHT_SIDE_LOCKS_INDICES:
				yaw_deg = -28.0
			else:
				yaw_deg = 26.0
	b.rebuild("hair")
	var tex := _render_rig_thumb(b, yaw_deg, THUMB_PITCH_DEG, body_parts, 58)
	if tex != null:
		return _put_cache(key, tex)
	return null


static func get_wardrobe_thumb(slot: String, idx: int, dye_hex: String = "", clip_id: String = "pin_clover", clip_dye: String = "") -> ImageTexture:
	if is_empty_style(slot, idx):
		return null
	var clean_dye := dye_hex.strip_edges().trim_prefix("#").to_lower()
	var clean_cdye := clip_dye.strip_edges().trim_prefix("#").to_lower()
	var key := "rig_ward:%s:%d:%s:%s:%s" % [slot, idx, clean_dye, clip_id if slot == "pin" else "", clean_cdye if slot == "pin" else ""]
	if _cache.has(key):
		return _cache[key] as ImageTexture
	var b := _empty_book_shell()
	var body_parts: Array[String] = []
	var yaw_deg := 22.0
	var pitch_deg := THUMB_PITCH_DEG
	match slot:
		"top":
			body_parts = ["躯干", "右臂", "左臂", "右手", "左手", "右腿", "左腿"]
			b.images["skin"] = _build_partial_mannequin_skin(body_parts, MANNEQUIN_SKIN)
			b.settings["top"] = idx
			if not clean_dye.is_empty():
				b.dyes["top"] = clean_dye
			yaw_deg = 20.0
		"bottom":
			body_parts = ["躯干", "右腿", "左腿"]
			b.images["skin"] = _build_partial_mannequin_skin(["右腿", "左腿"], MANNEQUIN_SKIN)
			var sk_im: Image = b.images["skin"] as Image
			for s in range(6):
				var tr := P.rect("skin", "躯干", s)
				if s < 4 and tr.size.y >= 3:
					sk_im.fill_rect(Rect2i(tr.position.x, tr.end.y - 3, tr.size.x, 3), MANNEQUIN_SKIN)
			b.settings["bottom"] = idx
			if not clean_dye.is_empty():
				b.dyes["bottom"] = clean_dye
			yaw_deg = 20.0
		"shoes":
			body_parts = ["右腿", "左腿"]
			b.images["skin"] = _build_partial_mannequin_skin(body_parts, MANNEQUIN_SKIN)
			b.settings["shoes"] = idx
			if not clean_dye.is_empty():
				b.dyes["shoes"] = clean_dye
			yaw_deg = 32.0
		"hat":
			body_parts = ["头部"]
			b.images["skin"] = _build_partial_mannequin_skin(body_parts, MANNEQUIN_SKIN)
			b.settings["hat"] = idx
			if not clean_dye.is_empty():
				b.dyes["hat"] = clean_dye
			yaw_deg = 24.0
		"back":
			body_parts = ["躯干", "右臂", "左臂", "右手", "左手", "右腿", "左腿"]
			b.images["skin"] = _build_partial_mannequin_skin(body_parts, MANNEQUIN_SKIN)
			b.settings["back"] = idx
			if not clean_dye.is_empty():
				b.dyes["back"] = clean_dye
			yaw_deg = 142.0
		"pin":
			body_parts = ["头部"]
			b.images["skin"] = _build_partial_mannequin_skin(body_parts, MANNEQUIN_SKIN)
			b.images["face"] = P.faces("5c7288", "9eb8d2", "f2c4b4")
			b.settings["pin"] = idx
			b.clip_id = clip_id if not clip_id.is_empty() else "pin_clover"
			b.clip_dye = clean_cdye
			yaw_deg = 22.0
			pitch_deg = -12.0
	b.rebuild()
	var tex := _render_rig_thumb(b, yaw_deg, pitch_deg, body_parts, 58)
	if tex != null:
		return _put_cache(key, tex)
	return null


static func derive_eye_pair(base_col: Color) -> Array[Color]:
	## Derives a crisp jewel anime iris pair [upper_deep, lower_glow] from any custom color (strictly non-black).
	var safe := Atlas.sanitize_non_black(Color8(base_col.r8, base_col.g8, base_col.b8))
	var h := safe.h
	var s := safe.s
	var v := safe.v
	var c_top := Atlas.sanitize_non_black(Color.from_hsv(h, clampf(s * 1.12, 0.0, 1.0), clampf(v * 0.72, 0.16, 0.86)))
	var c_bot := Atlas.sanitize_non_black(Color.from_hsv(fposmod(h - 0.028, 1.0), clampf(s * 0.84, 0.0, 1.0), clampf(v * 1.24 + 0.14, 0.34, 0.99)))
	return [c_top, c_bot]


static func _write_eye_pair_pixels(f_im: Image, c_top: Color, c_bot: Color) -> void:
	if f_im.get_pixel(2, 8).a < 0.5 and f_im.get_pixel(10, 8).a < 0.5:
		var def_f := P.faces(c_top.to_html(false), c_bot.to_html(false))
		f_im.blit_rect(def_f, Rect2i(0, 0, 32, 16), Vector2i.ZERO)
	else:
		for bx in [4, 10]:
			for dy in range(2):
				for dx in range(2):
					f_im.set_pixel(bx + dx, 10 + dy, c_top)
					f_im.set_pixel(bx + dx, 12 + dy, c_bot)


static func apply_eye_preset_to_book(book: PaintBook, preset_idx: int) -> bool:
	if book == null or preset_idx < 0 or preset_idx >= EYE_PRESETS.size():
		return false
	var ep: Dictionary = EYE_PRESETS[preset_idx]
	var c_top := Atlas.sanitize_non_black(Color(String(ep["top"])))
	var c_bot := Atlas.sanitize_non_black(Color(String(ep["bot"])))
	var f_im: Image = book.images.get("face") as Image
	if f_im == null:
		return false
	book.begin()
	_write_eye_pair_pixels(f_im, c_top, c_bot)
	book.edited = true
	return book.commit()


static func apply_custom_eye_color(book: PaintBook, base_col: Color, record_undo: bool = true) -> bool:
	if book == null:
		return false
	var f_im: Image = book.images.get("face") as Image
	if f_im == null:
		return false
	var pair := derive_eye_pair(base_col)
	if record_undo:
		book.begin()
	_write_eye_pair_pixels(f_im, pair[0], pair[1])
	if record_undo:
		book.edited = true
		return book.commit()
	return true


static func apply_blush_preset_to_book(book: PaintBook, preset_idx: int) -> bool:
	if book == null or preset_idx < 0 or preset_idx >= BLUSH_PRESETS.size():
		return false
	var hex_s := String(BLUSH_PRESETS[preset_idx]["hex"])
	return apply_custom_blush_color(book, Color(hex_s) if not hex_s.is_empty() else Color.TRANSPARENT, hex_s.is_empty(), true)


static func apply_custom_blush_color(book: PaintBook, col: Color, clear: bool = false, record_undo: bool = true) -> bool:
	if book == null:
		return false
	var f_im: Image = book.images.get("face") as Image
	if f_im == null:
		return false
	var use_col := Color.TRANSPARENT if clear else Atlas.sanitize_non_black(Color8(col.r8, col.g8, col.b8))
	if record_undo:
		book.begin()
	for bx in [0, 14, 16, 30]:
		for dy in range(2):
			for dx in range(2):
				f_im.set_pixel(bx + dx, 12 + dy, use_col)
	if record_undo:
		book.edited = true
		return book.commit()
	return true


static func get_current_eye_pair(book: PaintBook) -> Array[Color]:
	var fallback: Array[Color] = [Color("2b58b6"), Color("66c8ff")]
	if book == null:
		return fallback
	var f_im: Image = book.images.get("face") as Image
	if f_im == null:
		return fallback
	var px_top := f_im.get_pixel(4, 10)
	var px_bot := f_im.get_pixel(4, 12)
	if px_top.a < 0.5:
		return fallback
	return [px_top, px_bot if px_bot.a >= 0.5 else px_top.lightened(0.32)]


static func get_current_eye_color(book: PaintBook) -> Color:
	var pair := get_current_eye_pair(book)
	return pair[0].lerp(pair[1], 0.48)


static func get_current_blush_color(book: PaintBook) -> Color:
	if book == null:
		return Color("f9b5a0")
	var f_im: Image = book.images.get("face") as Image
	if f_im == null:
		return Color("f9b5a0")
	var px := f_im.get_pixel(0, 12)
	return px if px.a >= 0.5 else Color("f9b5a0")


static func detect_eye_preset_index(book: PaintBook) -> int:
	if book == null:
		return -1
	var f_im: Image = book.images.get("face") as Image
	if f_im == null:
		return -1
	var px_top := f_im.get_pixel(4, 10)
	if px_top.a < 0.5:
		return -1
	for i in range(EYE_PRESETS.size()):
		if Color(String(EYE_PRESETS[i]["top"])).to_rgba32() == px_top.to_rgba32():
			return i
	return -1


static func detect_blush_preset_index(book: PaintBook) -> int:
	if book == null:
		return -1
	var f_im: Image = book.images.get("face") as Image
	if f_im == null:
		return -1
	var px := f_im.get_pixel(0, 12)
	if px.a < 0.5:
		return BLUSH_PRESETS.size() - 1
	for i in range(BLUSH_PRESETS.size()):
		var h := String(BLUSH_PRESETS[i]["hex"])
		if not h.is_empty() and Color(h).to_rgba32() == px.to_rgba32():
			return i
	return -1
