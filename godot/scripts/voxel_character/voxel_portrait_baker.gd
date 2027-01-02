extends RefCounted
## Mai Valley Voxel Character · Deterministic Software Orthographic Voxel Portrait & Multi-Angle Baker.
## Works identically in both live Metal Forward+ and --headless tests (zero SubViewport latency, zero #000000).
const P = preload("res://scripts/voxel_character/voxel_patterns.gd")
const Atlas = preload("res://scripts/voxel_character/voxel_clover_atlas.gd")
const Wardrobe = preload("res://scripts/voxel_character/voxel_wardrobe.gd")
const PaintBook = preload("res://scripts/voxel_character/voxel_paint_book.gd")
const Bridge = preload("res://scripts/voxel_character/voxel_recipe_bridge.gd")

const PORTRAIT_W := 48
const PORTRAIT_H := 46
const UNIT_M := 0.125
const PX_PER_M := 16.0
const PITCH_RAD := deg_to_rad(-28.5)
const Y_COMP := 1.0 / cos(deg_to_rad(28.5))

# Pose index (matching ValleyCharacterMaker.POSES): 0=front, 1=diag, 2=side, 3=back, 4=side_left, 5=diag_left, 6=sit
const POSE_YAW_DEG: Array[float] = [0.0, 34.0, 66.0, 180.0, -66.0, -34.0, 0.0]
const FRONT_HEAD_YAW_DEG := 12.0

static var _light_dir: Vector3 = Vector3(0.62, 0.42, 0.66).normalized()


static func render_recipe_pose(recipe: Dictionary, pose: int, blink: bool = false, char_id: String = "", walk_swing: float = 0.0) -> Image:
	var book := Bridge.book_from_recipe(recipe, char_id)
	return render_book_pose(book, pose, blink, Vector2i(PORTRAIT_W, PORTRAIT_H), walk_swing)


static func render_book_pose(book: PaintBook, pose: int, blink: bool = false, out_size := Vector2i(PORTRAIT_W, PORTRAIT_H), walk_swing: float = 0.0) -> Image:
	var w := out_size.x
	var h := out_size.y
	var img := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.0, 0.0, 0.0, 0.0))
	if book == null:
		return img

	var zbuf := PackedFloat32Array()
	zbuf.resize(w * h)
	zbuf.fill(-1e9)

	var p_idx := clampi(pose, 0, POSE_YAW_DEG.size() - 1)
	var seated := (p_idx == 6)
	var yaw_rad := deg_to_rad(POSE_YAW_DEG[p_idx])

	# Compose face onto a working skin sheet
	var skin_img: Image = (book.images["skin"] as Image).duplicate()
	var face_r := P.rect("face", "闭眼" if blink else "睁眼")
	skin_img.blend_rect(book.images["face"] as Image, face_r, P.rect("skin", "头部").position)
	var sheets: Dictionary = {
		"skin": skin_img,
		"hair": book.images["hair"],
		"top": book.images["top"],
		"bottom": book.images["bottom"],
		"shoes": book.images["shoes"],
		"hat": book.images["hat"],
		"back": book.images["back"],
	}

	var metrics := P.body_metrics(int(book.settings.get("ratio", 0)))
	var leg_h: float = float(metrics["leg_h"])
	var torso_h: float = float(metrics["torso_h"])
	var body_h: float = float(metrics["body_h"])
	var uh: float = float(metrics["upper_arm_h"])
	var lh: float = float(metrics["lower_arm_h"])
	var seat_drop: float = float(metrics["seat_drop"]) if seated else 0.0

	# Camera basis: looking along -Z rotated by PITCH_RAD around X; model rotated by yaw_rad around Y
	# Exact 1:1 pixel density (UNIT_M * PX_PER_M == 2.000 px/voxel == 1.000 px/texel) + Y_COMP removes -28.5 deg foreshortening!
	var cam_rot := Basis(Vector3.RIGHT, -PITCH_RAD)
	var model_rot := Basis(Vector3.UP, yaw_rad)
	var scale_px := UNIT_M * PX_PER_M * (float(h) / float(PORTRAIT_H))
	var origin_x := floorf(float(w) * 0.5)
	var z_shift_y := 4.0 * sin(absf(PITCH_RAD)) * scale_px
	var origin_y := roundf(float(h) - 2.0 + z_shift_y) - z_shift_y

	# Joint world transforms in voxel units (before UNIT_M)
	var walk_bounce := 0.0 if seated else (floorf(absf(walk_swing) * 1.45) * 0.5)
	var pelvis_xf := Transform3D(Basis.IDENTITY, Vector3(0.0, walk_bounce - seat_drop, 0.0))
	var torso_xf := pelvis_xf * Transform3D(Basis.IDENTITY, Vector3(0.0, leg_h, 0.0))
	var head_prof_yaw := FRONT_HEAD_YAW_DEG if (p_idx == 0 or p_idx == 6) else (-10.0 if p_idx == 2 else (10.0 if p_idx == 4 else 0.0))
	var head_xf := pelvis_xf * Transform3D(Basis(Vector3.UP, deg_to_rad(head_prof_yaw)), Vector3(0.0, body_h, 0.0))
	var hat_xf := head_xf * Transform3D(Basis.IDENTITY, Vector3(0.0, 8.0, 0.0))
	if int(book.settings.get("hat", 0)) == 1:
		hat_xf = hat_xf * Transform3D(Basis.from_euler(Vector3(deg_to_rad(-11.0), 0.0, deg_to_rad(-8.5))), Vector3(0.18, -0.45, -0.42))
	var j_xfs: Dictionary = {
		"头部": head_xf,
		"躯干": torso_xf,
		"body": torso_xf,
		"hat": hat_xf,
	}
	for k in 2:
		var side_n: String = ["右", "左"][k]
		var sgn := float(k * 2 - 1)
		var arm_pitch := deg_to_rad(-24.0) if seated else deg_to_rad(sgn * walk_swing * 22.0)
		var arm_rot := Basis.from_euler(Vector3(arm_pitch, 0.0, deg_to_rad(sgn * (16.5 if seated else 14.0))))
		var up_xf := torso_xf * Transform3D(arm_rot, Vector3(sgn * 2.95, float(metrics["shoulder_y"]), 0.08))
		var low_xf := up_xf * Transform3D(Basis.IDENTITY, Vector3(0.0, float(metrics["elbow_y"]), 0.0))
		var leg_pitch := deg_to_rad(-78.0) if seated else deg_to_rad(-sgn * walk_swing * 28.0)
		var leg_rot := Basis(Vector3.RIGHT, leg_pitch)
		var leg_xf := pelvis_xf * Transform3D(leg_rot, Vector3(1.4 * sgn, leg_h, 0.0))
		j_xfs[side_n + "臂"] = up_xf
		j_xfs[side_n + "手"] = low_xf
		j_xfs[side_n + "腿"] = leg_xf

	# 1. Body cuboids
	_raster_box(img, zbuf, sheets, "skin", "头部", head_xf, Vector3(0.0, 4.0, 0.0), Vector3(8.0, 8.0, 8.0), model_rot, cam_rot, scale_px, origin_x, origin_y)
	_raster_box(img, zbuf, sheets, "skin", "躯干", torso_xf, Vector3(0.0, (torso_h - 0.04) * 0.5, 0.0), Vector3(4.85, torso_h - 0.04, 2.95), model_rot, cam_rot, scale_px, origin_x, origin_y)
	for k in 2:
		var side_n: String = ["右", "左"][k]
		_raster_box(img, zbuf, sheets, "skin", side_n + "臂", j_xfs[side_n + "臂"], Vector3(0.0, -uh * 0.48, 0.0), Vector3(1.86, uh, 1.86), model_rot, cam_rot, scale_px, origin_x, origin_y)
		_raster_box(img, zbuf, sheets, "skin", side_n + "手", j_xfs[side_n + "手"], Vector3(0.0, -lh * 0.49, 0.0), Vector3(1.95, lh, 1.95), model_rot, cam_rot, scale_px, origin_x, origin_y)
		_raster_box(img, zbuf, sheets, "skin", side_n + "腿", j_xfs[side_n + "腿"], Vector3(0.0, -(leg_h - 0.02) * 0.5, 0.0), Vector3(2.09, leg_h - 0.02, 2.15), model_rot, cam_rot, scale_px, origin_x, origin_y)

	# 2. Wardrobe cuboids (top, bottom, shoes, hat, back)
	var is_full_dress := int(book.settings.get("top", 0)) in P.FULL_DRESS_TOPS
	for layer: String in Wardrobe.EMPTY:
		if layer == "bottom" and is_full_dress:
			continue
		for item: Array in Wardrobe.pieces(layer, int(book.settings.get(layer, 0)), metrics):
			var j_key := String(item[0])
			if not j_xfs.has(j_key):
				continue
			var rot_deg: Vector3 = item[4] if item.size() > 4 else Vector3.ZERO
			var piece_xf: Transform3D = (j_xfs[j_key] as Transform3D) * Transform3D(Basis.from_euler(Vector3(deg_to_rad(rot_deg.x), deg_to_rad(rot_deg.y), deg_to_rad(rot_deg.z))), item[3] as Vector3)
			_raster_box(img, zbuf, sheets, layer, String(item[1]), piece_xf, Vector3.ZERO, item[2] as Vector3, model_rot, cam_rot, scale_px, origin_x, origin_y)

	# 3. Hair base shell + key 3D hair silhouette cuboids (crown, bangs, sides, rear, locks)
	_raster_hair(img, zbuf, sheets, book, head_xf, model_rot, cam_rot, scale_px, origin_x, origin_y)

	# 4. Pin accessories (glasses & clover clip)
	var pin_i := int(book.settings.get("pin", 0))
	if pin_i >= 2:
		_raster_glasses(img, zbuf, sheets, head_xf, String(book.glasses_id), model_rot, cam_rot, scale_px, origin_x, origin_y)
	if (pin_i % 2) == 1:
		_raster_clip(img, zbuf, sheets, head_xf, String(book.clip_id), String(book.clip_dye), model_rot, cam_rot, scale_px, origin_x, origin_y)

	_apply_chromatic_outline(img)
	return img


static func _raster_glasses(
	img: Image, zbuf: PackedFloat32Array, sheets: Dictionary, head_xf: Transform3D,
	glasses_id: String, model_rot: Basis, cam_rot: Basis, scale_px: float, origin_x: float, origin_y: float
) -> void:
	var gl_xf := head_xf * Transform3D(Basis.IDENTITY, Vector3(0.0, 2.41, 4.28))
	var gl_id := glasses_id if not glasses_id.is_empty() else "glasses_round"
	match gl_id:
		"glasses_sunglasses":
			_raster_box(img, zbuf, sheets, "", "SunBridge", gl_xf, Vector3(0.0, 0.44, 0.04), Vector3(1.55, 0.50, 0.42), model_rot, cam_rot, scale_px, origin_x, origin_y, Color("2c2634"))
			for sxg: float in [-2.12, 2.12]:
				_raster_box(img, zbuf, sheets, "", "SunFrame", gl_xf, Vector3(sxg, 0.04, 0.02), Vector3(2.85, 2.25, 0.44), model_rot, cam_rot, scale_px, origin_x, origin_y, Color("2c2634"))
				_raster_box(img, zbuf, sheets, "", "SunLens", gl_xf, Vector3(sxg, 0.02, 0.06), Vector3(2.25, 1.58, 0.48), model_rot, cam_rot, scale_px, origin_x, origin_y, Color("3a3e5e"))
				var g_xf := gl_xf * Transform3D(Basis(Vector3.BACK, deg_to_rad(26.0)), Vector3(sxg - 0.38, 0.38, 0.08))
				_raster_box(img, zbuf, sheets, "", "SunGlint", g_xf, Vector3.ZERO, Vector3(0.95, 0.34, 0.52), model_rot, cam_rot, scale_px, origin_x, origin_y, Color("8ca8d4"))
				_raster_box(img, zbuf, sheets, "", "SunTemple", gl_xf, Vector3(sxg + (1.32 if sxg > 0.0 else -1.32), 0.58, -1.04), Vector3(0.36, 0.44, 2.25), model_rot, cam_rot, scale_px, origin_x, origin_y, Color("2c2634"))
		"glasses_half_rim":
			_raster_box(img, zbuf, sheets, "", "HalfBridge", gl_xf, Vector3(0.0, 0.48, 0.04), Vector3(1.48, 0.36, 0.36), model_rot, cam_rot, scale_px, origin_x, origin_y, Color("d8b464"))
			for sxg: float in [-2.08, 2.08]:
				_raster_box(img, zbuf, sheets, "", "HalfBrow", gl_xf, Vector3(sxg, 1.02, 0.04), Vector3(2.68, 0.62, 0.44), model_rot, cam_rot, scale_px, origin_x, origin_y, Color("6e3e2c"))
				_raster_box(img, zbuf, sheets, "", "HalfSide", gl_xf, Vector3(sxg + (1.18 if sxg > 0.0 else -1.18), 0.54, 0.02), Vector3(0.40, 0.82, 0.38), model_rot, cam_rot, scale_px, origin_x, origin_y, Color("d8b464"))
				_raster_box(img, zbuf, sheets, "", "HalfTemple", gl_xf, Vector3(sxg + (1.26 if sxg > 0.0 else -1.26), 0.88, -0.98), Vector3(0.32, 0.34, 2.15), model_rot, cam_rot, scale_px, origin_x, origin_y, Color("6e3e2c"))
		"glasses_monocle":
			_raster_box(img, zbuf, sheets, "", "MonoTop", gl_xf, Vector3(2.08, 0.96, 0.04), Vector3(2.38, 0.36, 0.38), model_rot, cam_rot, scale_px, origin_x, origin_y, Color("e4be62"))
			_raster_box(img, zbuf, sheets, "", "MonoBot", gl_xf, Vector3(2.08, -0.96, 0.04), Vector3(2.38, 0.36, 0.38), model_rot, cam_rot, scale_px, origin_x, origin_y, Color("e4be62"))
			_raster_box(img, zbuf, sheets, "", "MonoIn", gl_xf, Vector3(1.04, 0.0, 0.04), Vector3(0.36, 1.98, 0.38), model_rot, cam_rot, scale_px, origin_x, origin_y, Color("e4be62"))
			_raster_box(img, zbuf, sheets, "", "MonoOut", gl_xf, Vector3(3.12, 0.0, 0.04), Vector3(0.36, 1.98, 0.38), model_rot, cam_rot, scale_px, origin_x, origin_y, Color("e4be62"))
			var ca_xf := gl_xf * Transform3D(Basis(Vector3.BACK, deg_to_rad(-14.0)), Vector3(3.38, -0.82, -0.02))
			var cb_xf := gl_xf * Transform3D(Basis(Vector3.BACK, deg_to_rad(-6.0)), Vector3(3.62, -1.96, -0.10))
			_raster_box(img, zbuf, sheets, "", "MonoChainA", ca_xf, Vector3.ZERO, Vector3(0.34, 1.15, 0.32), model_rot, cam_rot, scale_px, origin_x, origin_y, Color("cfa248"))
			_raster_box(img, zbuf, sheets, "", "MonoChainB", cb_xf, Vector3.ZERO, Vector3(0.34, 1.25, 0.32), model_rot, cam_rot, scale_px, origin_x, origin_y, Color("e4be62"))
		_:
			_raster_box(img, zbuf, sheets, "", "Bridge", gl_xf, Vector3(0.0, 0.25, 0.0), Vector3(1.35, 0.35, 0.32), model_rot, cam_rot, scale_px, origin_x, origin_y, Color("413647"))
			for sxg: float in [-2.05, 2.05]:
				_raster_box(img, zbuf, sheets, "", "RimT", gl_xf, Vector3(sxg, 0.95, 0.0), Vector3(2.35, 0.34, 0.34), model_rot, cam_rot, scale_px, origin_x, origin_y, Color("413647"))
				_raster_box(img, zbuf, sheets, "", "RimB", gl_xf, Vector3(sxg, -0.95, 0.0), Vector3(2.35, 0.34, 0.34), model_rot, cam_rot, scale_px, origin_x, origin_y, Color("413647"))
				_raster_box(img, zbuf, sheets, "", "RimTemple", gl_xf, Vector3(sxg + (1.16 if sxg > 0.0 else -1.16), 0.72, -0.95), Vector3(0.30, 0.32, 2.05), model_rot, cam_rot, scale_px, origin_x, origin_y, Color("413647"))


static func _raster_clip(
	img: Image, zbuf: PackedFloat32Array, sheets: Dictionary, head_xf: Transform3D,
	clip_id: String, clip_dye: String, model_rot: Basis, cam_rot: Basis, scale_px: float, origin_x: float, origin_y: float
) -> void:
	var cl_xf := head_xf * Transform3D(Basis.from_euler(Vector3(deg_to_rad(-6.0), deg_to_rad(-14.0), deg_to_rad(12.0))), Vector3(-3.45, 6.17, 4.94))
	var has_dye := clip_dye.length() == 6 and clip_dye.is_valid_hex_number(false)
	var dc := Color(clip_dye) if has_dye else Color.WHITE
	match clip_id:
		"pin_daisy":
			var pet_c := dc.lightened(0.18) if has_dye else Color("faf6ec")
			var bud_c := dc.darkened(0.18) if has_dye else Color("f4c244")
			_raster_box(img, zbuf, sheets, "", "DaisyH", cl_xf, Vector3.ZERO, Vector3(2.45, 0.92, 0.44), model_rot, cam_rot, scale_px, origin_x, origin_y, pet_c)
			_raster_box(img, zbuf, sheets, "", "DaisyV", cl_xf, Vector3.ZERO, Vector3(0.92, 2.45, 0.44), model_rot, cam_rot, scale_px, origin_x, origin_y, pet_c)
			_raster_box(img, zbuf, sheets, "", "DaisyCore", cl_xf, Vector3(0.0, 0.0, 0.14), Vector3(0.95, 0.95, 0.62), model_rot, cam_rot, scale_px, origin_x, origin_y, bud_c)
		"pin_bow":
			var bow_c := dc if has_dye else Color("e26d84")
			var bow_d := dc.darkened(0.22) if has_dye else Color("b84962")
			var l_xf := cl_xf * Transform3D(Basis(Vector3.BACK, deg_to_rad(14.0)), Vector3(-0.98, 0.15, 0.0))
			var r_xf := cl_xf * Transform3D(Basis(Vector3.BACK, deg_to_rad(-14.0)), Vector3(0.98, 0.15, 0.0))
			_raster_box(img, zbuf, sheets, "", "BowL", l_xf, Vector3.ZERO, Vector3(1.38, 1.25, 0.50), model_rot, cam_rot, scale_px, origin_x, origin_y, bow_c)
			_raster_box(img, zbuf, sheets, "", "BowR", r_xf, Vector3.ZERO, Vector3(1.38, 1.25, 0.50), model_rot, cam_rot, scale_px, origin_x, origin_y, bow_c)
			_raster_box(img, zbuf, sheets, "", "BowKnot", cl_xf, Vector3(0.0, 0.10, 0.12), Vector3(0.85, 0.85, 0.65), model_rot, cam_rot, scale_px, origin_x, origin_y, bow_d)
			_raster_box(img, zbuf, sheets, "", "BowTailL", cl_xf, Vector3(-0.45, -0.78, -0.04), Vector3(0.55, 1.20, 0.38), model_rot, cam_rot, scale_px, origin_x, origin_y, bow_d)
			_raster_box(img, zbuf, sheets, "", "BowTailR", cl_xf, Vector3(0.45, -0.78, -0.04), Vector3(0.55, 1.20, 0.38), model_rot, cam_rot, scale_px, origin_x, origin_y, bow_d)
		"pin_leaf":
			var lf_a := dc if has_dye else Color("67bf58")
			var lf_b := dc.lightened(0.20) if has_dye else Color("9ce072")
			var m_xf := cl_xf * Transform3D(Basis(Vector3.BACK, deg_to_rad(-24.0)), Vector3(0.15, 0.15, 0.0))
			var b_xf := cl_xf * Transform3D(Basis(Vector3.BACK, deg_to_rad(26.0)), Vector3(-0.65, -0.35, 0.08))
			_raster_box(img, zbuf, sheets, "", "LeafMain", m_xf, Vector3.ZERO, Vector3(2.35, 0.95, 0.48), model_rot, cam_rot, scale_px, origin_x, origin_y, lf_a)
			_raster_box(img, zbuf, sheets, "", "LeafBud", b_xf, Vector3.ZERO, Vector3(1.25, 0.72, 0.50), model_rot, cam_rot, scale_px, origin_x, origin_y, lf_b)
		"pin_star":
			var st_a := dc if has_dye else Color("fad45e")
			var st_b := dc.lightened(0.24) if has_dye else Color("fff1a8")
			var d_xf := cl_xf * Transform3D(Basis(Vector3.BACK, deg_to_rad(45.0)), Vector3.ZERO)
			_raster_box(img, zbuf, sheets, "", "StarSqA", cl_xf, Vector3.ZERO, Vector3(1.68, 1.68, 0.48), model_rot, cam_rot, scale_px, origin_x, origin_y, st_a)
			_raster_box(img, zbuf, sheets, "", "StarSqB", d_xf, Vector3.ZERO, Vector3(1.68, 1.68, 0.50), model_rot, cam_rot, scale_px, origin_x, origin_y, st_a)
			_raster_box(img, zbuf, sheets, "", "StarCore", cl_xf, Vector3(0.0, 0.0, 0.12), Vector3(0.88, 0.88, 0.64), model_rot, cam_rot, scale_px, origin_x, origin_y, st_b)
		_:
			var cl_hi := dc.lightened(0.10) if has_dye else Color("62d648")
			var cl_dk := dc.darkened(0.18) if has_dye else Color("46a339")
			_raster_box(img, zbuf, sheets, "", "LeafTL", cl_xf, Vector3(-0.58, 0.58, 0.0), Vector3(1.02, 1.02, 0.48), model_rot, cam_rot, scale_px, origin_x, origin_y, cl_hi)
			_raster_box(img, zbuf, sheets, "", "LeafTR", cl_xf, Vector3(0.58, 0.58, 0.0), Vector3(1.02, 1.02, 0.48), model_rot, cam_rot, scale_px, origin_x, origin_y, cl_dk)
			_raster_box(img, zbuf, sheets, "", "LeafBL", cl_xf, Vector3(-0.58, -0.58, 0.0), Vector3(1.02, 1.02, 0.48), model_rot, cam_rot, scale_px, origin_x, origin_y, cl_dk)
			_raster_box(img, zbuf, sheets, "", "LeafBR", cl_xf, Vector3(0.58, -0.58, 0.0), Vector3(1.02, 1.02, 0.48), model_rot, cam_rot, scale_px, origin_x, origin_y, cl_hi)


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
				# Chromatic warm dark outline (never pure black, matches game's outline_post feel)
				var rim := hit_c.darkened(0.56).lerp(Color("3b2732"), 0.58)
				rim.a = 1.0
				img.set_pixel(x, y, Atlas.sanitize_non_black(rim))


static func render_garment_icon(garment_id: String, slot: String, dye_idx: int = 0) -> Image:
	var book := PaintBook.new()
	book.tone = Color("efe4d2")
	book.images["skin"] = P.bare(book.tone)
	book.images["face"] = P.blank("face")
	book.settings["bangs"] = (P.OPTIONS["bangs"] as Array).size() - 1
	book.settings["sides"] = (P.OPTIONS["sides"] as Array).size() - 1
	book.settings["rear"] = (P.OPTIONS["rear"] as Array).size() - 1
	book.settings["locks"] = 0
	book.settings["top"] = Wardrobe.EMPTY["top"]
	book.settings["bottom"] = Wardrobe.EMPTY["bottom"]
	book.settings["shoes"] = Wardrobe.EMPTY["shoes"]
	book.settings["hat"] = 0
	book.settings["pin"] = 0
	book.settings["back"] = 0
	var dye_hex := Bridge._color_hex_from_maker(dye_idx, false)
	match slot:
		"outfit":
			book.settings["top"] = int(Bridge.OUTFIT_ID_TO_TOP.get(garment_id, 1))
			if not dye_hex.is_empty():
				book.dyes["top"] = dye_hex
		"bottom":
			book.settings["bottom"] = int(Bridge.BOTTOM_ID_TO_VOXEL.get(garment_id, 0))
			if not dye_hex.is_empty():
				book.dyes["bottom"] = dye_hex
		"shoes":
			book.settings["shoes"] = int(Bridge.SHOES_ID_TO_VOXEL.get(garment_id, 0))
			if not dye_hex.is_empty():
				book.dyes["shoes"] = dye_hex
		"hat":
			book.settings["hat"] = int(Bridge.HAT_ID_TO_VOXEL.get(garment_id, 0))
			if not dye_hex.is_empty():
				book.dyes["hat"] = dye_hex
		"back":
			book.settings["back"] = int(Bridge.BACK_ID_TO_VOXEL.get(garment_id, 0))
		"glasses":
			book.settings["pin"] = 2 if not garment_id.is_empty() else 0
			if not garment_id.is_empty():
				book.glasses_id = garment_id
		"clip":
			book.settings["pin"] = 1 if not garment_id.is_empty() else 0
			if not garment_id.is_empty():
				book.clip_id = garment_id
				book.clip_dye = dye_hex
	book.rebuild()
	return _render_focused_garment(book, slot)


static func _render_focused_garment(book: PaintBook, slot: String) -> Image:
	var w := 56
	var h := 56
	var img := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.0, 0.0, 0.0, 0.0))
	var zbuf := PackedFloat32Array()
	zbuf.resize(w * h)
	zbuf.fill(-1e9)

	var sheets: Dictionary = {
		"skin": book.images["skin"],
		"hair": book.images["hair"],
		"top": book.images["top"],
		"bottom": book.images["bottom"],
		"shoes": book.images["shoes"],
		"hat": book.images["hat"],
		"back": book.images["back"],
	}
	var metrics := P.body_metrics(0)
	var leg_h: float = float(metrics["leg_h"])
	var torso_h: float = float(metrics["torso_h"])
	var body_h: float = float(metrics["body_h"])
	var uh: float = float(metrics["upper_arm_h"])
	var lh: float = float(metrics["lower_arm_h"])

	var is_onepiece_top := int(book.settings.get("top", 0)) in P.FULL_DRESS_TOPS
	var yaw_deg := 16.0
	var zoom := 1.38 if is_onepiece_top else 1.56
	var focus_y := 5.0 if is_onepiece_top else 5.95
	match slot:
		"bottom":
			yaw_deg = 16.0
			zoom = 1.65
			focus_y = 2.6
		"shoes":
			yaw_deg = 22.0
			zoom = 1.88
			focus_y = 1.7
		"hat":
			yaw_deg = 16.0
			zoom = 1.12
			focus_y = 12.6
		"glasses", "clip":
			yaw_deg = FRONT_HEAD_YAW_DEG
			zoom = 1.42
			focus_y = 12.0
		"back":
			yaw_deg = 148.0
			zoom = 0.86
			focus_y = 4.6

	var cam_rot := Basis(Vector3.RIGHT, -deg_to_rad(-22.0))
	var model_rot := Basis(Vector3.UP, deg_to_rad(yaw_deg))
	var scale_px := UNIT_M * PX_PER_M * zoom * 1.15
	var origin_x := float(w) * 0.5
	var origin_y := float(h) * 0.5 + focus_y * scale_px

	var torso_xf := Transform3D(Basis.IDENTITY, Vector3(0.0, leg_h, 0.0))
	var head_xf := Transform3D(Basis.IDENTITY, Vector3(0.0, body_h, 0.0))
	var hat_xf := head_xf * Transform3D(Basis.IDENTITY, Vector3(0.0, 8.0, 0.0))
	if int(book.settings.get("hat", 0)) == 1:
		hat_xf = hat_xf * Transform3D(Basis.from_euler(Vector3(deg_to_rad(-11.0), 0.0, deg_to_rad(-8.5))), Vector3(0.18, -0.45, -0.42))
	var j_xfs: Dictionary = {
		"头部": head_xf,
		"躯干": torso_xf,
		"body": torso_xf,
		"hat": hat_xf,
	}
	for k in 2:
		var side_n: String = ["右", "左"][k]
		var sgn := float(k * 2 - 1)
		var arm_rot := Basis.from_euler(Vector3(0.0, 0.0, deg_to_rad(sgn * 14.0)))
		var up_xf := torso_xf * Transform3D(arm_rot, Vector3(sgn * 2.95, float(metrics["shoulder_y"]), 0.08))
		var low_xf := up_xf * Transform3D(Basis.IDENTITY, Vector3(0.0, float(metrics["elbow_y"]), 0.0))
		var leg_xf := Transform3D(Basis.IDENTITY, Vector3(1.4 * sgn, leg_h, 0.0))
		j_xfs[side_n + "臂"] = up_xf
		j_xfs[side_n + "手"] = low_xf
		j_xfs[side_n + "腿"] = leg_xf

	# Render only the clean mannequin region relevant to this slot so the garment fills the card!
	if slot in ["hat", "glasses", "clip"]:
		_raster_box(img, zbuf, sheets, "skin", "头部", head_xf, Vector3(0.0, 4.0, 0.0), Vector3(8.0, 8.0, 8.0), model_rot, cam_rot, scale_px, origin_x, origin_y)
	elif slot == "shoes":
		for k in 2:
			var side_n: String = ["右", "左"][k]
			_raster_box(img, zbuf, sheets, "skin", side_n + "腿", j_xfs[side_n + "腿"], Vector3(0.0, -(leg_h - 0.02) * 0.5, 0.0), Vector3(2.09, leg_h - 0.02, 2.15), model_rot, cam_rot, scale_px, origin_x, origin_y)
	elif slot == "bottom":
		_raster_box(img, zbuf, sheets, "skin", "躯干", torso_xf, Vector3(0.0, 0.85, 0.0), Vector3(4.65, 1.7, 2.8), model_rot, cam_rot, scale_px, origin_x, origin_y)
		for k in 2:
			var side_n: String = ["右", "左"][k]
			_raster_box(img, zbuf, sheets, "skin", side_n + "腿", j_xfs[side_n + "腿"], Vector3(0.0, -(leg_h - 0.02) * 0.5, 0.0), Vector3(2.09, leg_h - 0.02, 2.15), model_rot, cam_rot, scale_px, origin_x, origin_y)
	else:
		# outfit & back: full torso dress form + arms + legs (no head/hair clutter)
		_raster_box(img, zbuf, sheets, "skin", "躯干", torso_xf, Vector3(0.0, (torso_h - 0.04) * 0.5, 0.0), Vector3(4.85, torso_h - 0.04, 2.95), model_rot, cam_rot, scale_px, origin_x, origin_y)
		for k in 2:
			var side_n: String = ["右", "左"][k]
			_raster_box(img, zbuf, sheets, "skin", side_n + "臂", j_xfs[side_n + "臂"], Vector3(0.0, -uh * 0.48, 0.0), Vector3(1.86, uh, 1.86), model_rot, cam_rot, scale_px, origin_x, origin_y)
			_raster_box(img, zbuf, sheets, "skin", side_n + "手", j_xfs[side_n + "手"], Vector3(0.0, -lh * 0.49, 0.0), Vector3(1.95, lh, 1.95), model_rot, cam_rot, scale_px, origin_x, origin_y)
			if slot == "back" or int(book.settings.get("top", Wardrobe.EMPTY["top"])) in P.FULL_DRESS_TOPS or int(book.settings.get("bottom", Wardrobe.EMPTY["bottom"])) != Wardrobe.EMPTY["bottom"]:
				_raster_box(img, zbuf, sheets, "skin", side_n + "腿", j_xfs[side_n + "腿"], Vector3(0.0, -(leg_h - 0.02) * 0.5, 0.0), Vector3(2.09, leg_h - 0.02, 2.15), model_rot, cam_rot, scale_px, origin_x, origin_y)

	# Wardrobe pieces
	var is_full_dress := int(book.settings.get("top", Wardrobe.EMPTY["top"])) in P.FULL_DRESS_TOPS
	for layer: String in Wardrobe.EMPTY:
		if layer == "bottom" and is_full_dress:
			continue
		for item: Array in Wardrobe.pieces(layer, int(book.settings.get(layer, 0)), metrics):
			var j_key := String(item[0])
			if not j_xfs.has(j_key):
				continue
			var rot_deg: Vector3 = item[4] if item.size() > 4 else Vector3.ZERO
			var piece_xf: Transform3D = (j_xfs[j_key] as Transform3D) * Transform3D(Basis.from_euler(Vector3(deg_to_rad(rot_deg.x), deg_to_rad(rot_deg.y), deg_to_rad(rot_deg.z))), item[3] as Vector3)
			_raster_box(img, zbuf, sheets, layer, String(item[1]), piece_xf, Vector3.ZERO, item[2] as Vector3, model_rot, cam_rot, scale_px, origin_x, origin_y)

	# Pins (glasses / clip)
	var pin_i := int(book.settings.get("pin", 0))
	if pin_i >= 2:
		_raster_glasses(img, zbuf, sheets, head_xf, String(book.glasses_id), model_rot, cam_rot, scale_px, origin_x, origin_y)
	if (pin_i % 2) == 1:
		_raster_clip(img, zbuf, sheets, head_xf, String(book.clip_id), String(book.clip_dye), model_rot, cam_rot, scale_px, origin_x, origin_y)

	_apply_chromatic_outline(img)
	var used := img.get_used_rect()
	if not used.has_area():
		return img
	var side := maxi(24, maxi(used.size.x, used.size.y) + 2)
	var out := Image.create_empty(side, side, false, Image.FORMAT_RGBA8)
	out.fill(Color(0.0, 0.0, 0.0, 0.0))
	out.blit_rect(img, used, Vector2i((side - used.size.x) / 2, (side - used.size.y) / 2))
	return out


static func render_three_angle_strip(recipe: Dictionary, char_id: String = "") -> Image:
	# 672x240 three-angle preview strip (front / side / back) for IsleAgentLiving.preview
	var strip := Image.create_empty(672, 240, false, Image.FORMAT_RGBA8)
	strip.fill(Color("f4efe4"))
	var book := Bridge.book_from_recipe(recipe, char_id)
	var poses: Array[int] = [0, 2, 3]
	for idx in 3:
		var frame := render_book_pose(book, poses[idx], false, Vector2i(PORTRAIT_W, PORTRAIT_H))
		frame.resize(PORTRAIT_W * 4, PORTRAIT_H * 4, Image.INTERPOLATE_NEAREST)
		var ox := idx * 224 + (224 - frame.get_width()) / 2
		var oy := (240 - frame.get_height()) / 2
		strip.blend_rect(frame, Rect2i(Vector2i.ZERO, frame.get_size()), Vector2i(ox, oy))
	return strip


static func _raster_hair(
	img: Image, zbuf: PackedFloat32Array, sheets: Dictionary, book: PaintBook,
	head_xf: Transform3D, model_rot: Basis, cam_rot: Basis, scale_px: float, origin_x: float, origin_y: float
) -> void:
	var bangs_s := int(book.settings.get("bangs", 0))
	var sides_s := int(book.settings.get("sides", 0))
	var rear_s := int(book.settings.get("rear", 0))
	var locks_s := int(book.settings.get("locks", 0))
	var hide_crown := int(book.settings.get("hat", 0)) in P.FULL_CROWN_HATS

	# Scalp planes (slightly inflated off head cube so hair draws cleanly above face/skin)
	if P.enabled("头顶", 0):
		var rt := P.rect("hair", "头顶")
		rt.size.y = 16
		_raster_quad(img, zbuf, sheets["hair"], head_xf, Vector3(0.0, 8.05, 0.0), Vector3.RIGHT * 8.1, Vector3.BACK * 8.1, Vector3.UP, rt, model_rot, cam_rot, scale_px, origin_x, origin_y)
		if not hide_crown:
			_raster_box(img, zbuf, sheets, "hair", "头顶", head_xf, Vector3(0.0, 8.18, 0.0), Vector3(7.65, 0.42, 7.65), model_rot, cam_rot, scale_px, origin_x, origin_y, Color.WHITE, Rect2i(49, 1, 14, 14))
	if P.enabled("前发", bangs_s):
		var rf := P.rect("hair", "前发")
		rf.size.y = 16
		_raster_quad(img, zbuf, sheets["hair"], head_xf, Vector3(0.0, 4.0, 4.08), Vector3.RIGHT * 8.0, Vector3.DOWN * 8.0, Vector3.BACK, rf, model_rot, cam_rot, scale_px, origin_x, origin_y)
		if bangs_s == 17:
			_raster_box(img, zbuf, sheets, "hair", "前发", head_xf, Vector3(0.0, 7.62, 3.85), Vector3(6.2, 1.65, 1.55), model_rot, cam_rot, scale_px, origin_x, origin_y, Color.WHITE, Rect2i(0, 0, 16, 4))
		elif bangs_s == 15:
			_raster_box(img, zbuf, sheets, "hair", "前发", head_xf, Vector3(0.0, 6.72, 4.24), Vector3(7.4, 2.40, 0.95), model_rot, cam_rot, scale_px, origin_x, origin_y, Color.WHITE, Rect2i(0, 0, 16, 5))
		else:
			_raster_box(img, zbuf, sheets, "hair", "前发", head_xf, Vector3(0.0, 6.18, 4.24), Vector3(7.5, 3.55, 0.95), model_rot, cam_rot, scale_px, origin_x, origin_y, Color.WHITE, Rect2i(0, 0, 16, 8))
		if bangs_s in [0, 1, 4, 5, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 18, 19, 20]:
			for sx: float in [-1.0, 1.0]:
				var ch_h := 5.2 if bangs_s in [0, 1, 8, 9, 12, 13, 14] else (3.6 if bangs_s in [15, 16, 20] else 4.2)
				_raster_box(img, zbuf, sheets, "hair", "前发", head_xf, Vector3(sx * 3.72, 3.65 if ch_h < 4.0 else 3.45, 4.14), Vector3(1.35, ch_h, 0.98), model_rot, cam_rot, scale_px, origin_x, origin_y, Color.WHITE, Rect2i(0 if sx < 0.0 else 13, 6, 3, 10))
	if P.enabled("侧发", sides_s):
		var rs := P.rect("hair", "侧发")
		rs.size.y = 16
		var side_h := 3.8 if sides_s == 12 else (9.2 if sides_s in [6, 7, 8, 9, 10, 15, 16] else (7.4 if sides_s in [11, 13] else (7.6 if sides_s in [1, 3] else 6.4)))
		var side_clip := Rect2i(20, 0, 8, 24) if sides_s == 10 else (Rect2i(20, 0, 8, 20) if sides_s in [11, 15, 16] else (Rect2i(20, 0, 8, 12) if sides_s == 12 else Rect2i(20, 0, 8, 16)))
		for sx: float in [-1.0, 1.0]:
			_raster_quad(img, zbuf, sheets["hair"], head_xf, Vector3(sx * 4.08, 4.0, 0.0), Vector3.BACK * 8.0, Vector3.DOWN * 8.0, Vector3.RIGHT * sx, rs, model_rot, cam_rot, scale_px, origin_x, origin_y)
			_raster_box(img, zbuf, sheets, "hair", "侧发", head_xf, Vector3(sx * 4.45, 7.6 - side_h * 0.5, 0.65), Vector3(1.55, side_h, 2.85), model_rot, cam_rot, scale_px, origin_x, origin_y, Color.WHITE, side_clip)
			if sides_s in [0, 13, 14]:
				_raster_box(img, zbuf, sheets, "hair", "侧发", head_xf, Vector3(sx * (5.05 if sides_s == 14 else 4.85), 1.95, 0.55), Vector3(1.85, 2.8, 2.8), model_rot, cam_rot, scale_px, origin_x, origin_y, Color.WHITE, Rect2i(24, 8, 6, 8))
			elif sides_s == 10:
				_raster_box(img, zbuf, sheets, "hair", "侧发", head_xf, Vector3(sx * 5.25, -0.85, -0.35), Vector3(1.75, 4.2, 2.6), model_rot, cam_rot, scale_px, origin_x, origin_y, Color.WHITE, Rect2i(20, 14, 8, 10))
	if P.enabled("后发", rear_s):
		var rr := P.rect("hair", "后发")
		rr.size.y = 16
		_raster_quad(img, zbuf, sheets["hair"], head_xf, Vector3(0.0, 4.0, -4.08), Vector3.LEFT * 8.0, Vector3.DOWN * 8.0, Vector3.FORWARD, rr, model_rot, cam_rot, scale_px, origin_x, origin_y)
		var rear_h := 5.2 if rear_s == 15 else (9.8 if rear_s in [11, 17] else (8.4 if rear_s in [12, 13, 14] else (11.4 if rear_s in [1, 6, 7, 8, 9, 10] else (9.0 if rear_s in [2, 3] else 7.4))))
		var rear_w := 10.6 if rear_s in [7, 8, 9, 11, 14] else (9.4 if rear_s in [12, 13, 16, 17] else (9.6 if rear_s == 0 else 8.8))
		var rear_clip := Rect2i(32, 0, 16, 24) if rear_s == 11 else (Rect2i(32, 0, 16, 19) if rear_s in [12, 14, 17] else (Rect2i(32, 0, 16, 11) if rear_s == 15 else Rect2i(32, 0, 16, 16)))
		_raster_box(img, zbuf, sheets, "hair", "后发", head_xf, Vector3(0.0, 7.9 - rear_h * 0.5, -4.85), Vector3(rear_w, rear_h, 2.05), model_rot, cam_rot, scale_px, origin_x, origin_y, Color.WHITE, rear_clip)
		if rear_s == 11:
			for sx: float in [-1.0, 1.0]:
				_raster_box(img, zbuf, sheets, "hair", "后发", head_xf, Vector3(sx * 5.55, -0.65, -3.75), Vector3(2.15, 4.0, 1.85), model_rot, cam_rot, scale_px, origin_x, origin_y, Color.WHITE, Rect2i(32, 13, 16, 11))

	# Signature extra locks silhouettes
	var lock_r := P.rect("hair", "发束")
	match locks_s:
		1:
			for sx: float in [-1.0, 1.0]:
				_raster_box(img, zbuf, sheets, "hair", "发束", head_xf, Vector3(sx * 5.8, 2.2, -0.8), Vector3(2.1, 8.2, 2.0), model_rot, cam_rot, scale_px, origin_x, origin_y, Color.WHITE, lock_r)
		2:
			for sx: float in [-1.0, 1.0]:
				_raster_box(img, zbuf, sheets, "hair", "发束", head_xf, Vector3(sx * 4.2, 8.35, -0.35), Vector3(2.8, 2.6, 2.6), model_rot, cam_rot, scale_px, origin_x, origin_y, Color.WHITE, lock_r)
		3:
			_raster_box(img, zbuf, sheets, "hair", "发束", head_xf, Vector3(2.9, 0.8, 2.9), Vector3(1.45, 7.2, 1.35), model_rot, cam_rot, scale_px, origin_x, origin_y, Color.WHITE, lock_r)
		4:
			_raster_box(img, zbuf, sheets, "hair", "发束", head_xf, Vector3(0.0, 5.2, -6.1), Vector3(2.6, 8.2, 2.1), model_rot, cam_rot, scale_px, origin_x, origin_y, Color.WHITE, lock_r)
		5:
			for sx: float in [-1.0, 1.0]:
				_raster_box(img, zbuf, sheets, "hair", "发束", head_xf, Vector3(sx * 4.9, 1.5, 0.65), Vector3(2.0, 6.8, 2.0), model_rot, cam_rot, scale_px, origin_x, origin_y, Color.WHITE, lock_r)
		6:
			if not hide_crown:
				_raster_box(img, zbuf, sheets, "hair", "发束", head_xf, Vector3(0.55, 9.4, 0.8), Vector3(1.2, 2.0, 0.7), model_rot, cam_rot, scale_px, origin_x, origin_y, Color.WHITE, lock_r)
		7:
			for sx: float in [-1.0, 1.0]:
				_raster_box(img, zbuf, sheets, "hair", "发束", head_xf, Vector3(sx * 4.4, 7.3, -0.55), Vector3(2.2, 2.1, 2.1), model_rot, cam_rot, scale_px, origin_x, origin_y, Color.WHITE, lock_r)
			if not hide_crown:
				_raster_box(img, zbuf, sheets, "hair", "发束", head_xf, Vector3(0.55, 9.4, 0.8), Vector3(1.2, 2.0, 0.7), model_rot, cam_rot, scale_px, origin_x, origin_y, Color.WHITE, lock_r)
		8:
			for sx: float in [-1.0, 1.0]:
				_raster_box(img, zbuf, sheets, "hair", "发束", head_xf, Vector3(sx * 5.0, -1.2, -2.6), Vector3(1.9, 6.8, 1.8), model_rot, cam_rot, scale_px, origin_x, origin_y, Color.WHITE, lock_r)
		9:
			_raster_box(img, zbuf, sheets, "", "Bow", head_xf, Vector3(0.0, 5.85, -6.2), Vector3(5.2, 1.8, 1.0), model_rot, cam_rot, scale_px, origin_x, origin_y, Color("f0eef8"))
		10:
			_raster_box(img, zbuf, sheets, "hair", "发束", head_xf, Vector3(0.0, 3.0, -5.8), Vector3(2.5, 6.2, 1.6), model_rot, cam_rot, scale_px, origin_x, origin_y, Color.WHITE, lock_r)
		11:
			for sx: float in [-1.0, 1.0]:
				_raster_box(img, zbuf, sheets, "hair", "发束", head_xf, Vector3(sx * 3.1, 1.2, 2.7), Vector3(1.35, 6.4, 1.25), model_rot, cam_rot, scale_px, origin_x, origin_y, Color.WHITE, lock_r)
		12:
			if not hide_crown:
				_raster_box(img, zbuf, sheets, "hair", "发束", head_xf, Vector3(-0.35, 9.85, 0.32), Vector3(1.18, 2.45, 1.12), model_rot, cam_rot, scale_px, origin_x, origin_y, Color.WHITE, lock_r)
				_raster_box(img, zbuf, sheets, "hair", "发束", head_xf, Vector3(-1.55, 11.35, 0.40), Vector3(2.05, 1.25, 1.08), model_rot, cam_rot, scale_px, origin_x, origin_y, Color.WHITE, lock_r)
				_raster_box(img, zbuf, sheets, "hair", "发束", head_xf, Vector3(-2.85, 10.75, 0.45), Vector3(1.22, 1.75, 1.04), model_rot, cam_rot, scale_px, origin_x, origin_y, Color.WHITE, lock_r)
		13:
			if not hide_crown:
				_raster_box(img, zbuf, sheets, "hair", "发束", head_xf, Vector3(-0.08, 9.15, 0.25), Vector3(0.86, 1.95, 0.86), model_rot, cam_rot, scale_px, origin_x, origin_y, Color.WHITE, lock_r)
				_raster_box(img, zbuf, sheets, "hair", "发束", head_xf, Vector3(0.76, 10.22, 0.28), Vector3(1.42, 0.88, 0.84), model_rot, cam_rot, scale_px, origin_x, origin_y, Color.WHITE, lock_r)
				_raster_box(img, zbuf, sheets, "hair", "发束", head_xf, Vector3(1.58, 9.95, 0.30), Vector3(0.88, 1.05, 0.82), model_rot, cam_rot, scale_px, origin_x, origin_y, Color.WHITE, lock_r)
			for sx: float in [-1.0, 1.0]:
				_raster_box(img, zbuf, sheets, "hair", "发束", head_xf, Vector3(sx * 5.26, 4.92, -0.18), Vector3(1.68, 2.85, 1.65), model_rot, cam_rot, scale_px, origin_x, origin_y, Color.WHITE, lock_r)
				_raster_box(img, zbuf, sheets, "hair", "发束", head_xf, Vector3(sx * 5.90, 2.58, -0.32), Vector3(1.36, 2.72, 1.34), model_rot, cam_rot, scale_px, origin_x, origin_y, Color.WHITE, lock_r)
				_raster_box(img, zbuf, sheets, "hair", "发束", head_xf, Vector3(sx * 6.20, 1.05, -0.40), Vector3(1.04, 1.58, 1.04), model_rot, cam_rot, scale_px, origin_x, origin_y, Color.WHITE, lock_r)
		14:
			if not hide_crown:
				_raster_box(img, zbuf, sheets, "", "TopBunTie", head_xf, Vector3(0.0, 8.36, -0.52), Vector3(2.96, 0.72, 2.96), model_rot, cam_rot, scale_px, origin_x, origin_y, Color("d66374"))
				_raster_box(img, zbuf, sheets, "hair", "发束", head_xf, Vector3(0.0, 9.66, -0.52), Vector3(3.75, 2.85, 3.65), model_rot, cam_rot, scale_px, origin_x, origin_y, Color.WHITE, lock_r)
		15:
			_raster_box(img, zbuf, sheets, "hair", "发束", head_xf, Vector3(0.0, 2.25, -6.00), Vector3(3.56, 2.68, 2.38), model_rot, cam_rot, scale_px, origin_x, origin_y, Color.WHITE, lock_r)
			_raster_box(img, zbuf, sheets, "", "LowBunPin", head_xf, Vector3(0.0, 2.45, -6.30), Vector3(5.20, 0.62, 0.62), model_rot, cam_rot, scale_px, origin_x, origin_y, Color("b67a48"))
			_raster_box(img, zbuf, sheets, "", "LowBunPearl", head_xf, Vector3(2.48, 3.26, -6.30), Vector3(1.10, 1.10, 1.10), model_rot, cam_rot, scale_px, origin_x, origin_y, Color("fff6e0"))
		16:
			_raster_box(img, zbuf, sheets, "", "SidePonyTie", head_xf, Vector3(4.46, 6.28, -0.45), Vector3(1.52, 1.28, 1.48), model_rot, cam_rot, scale_px, origin_x, origin_y, Color("d86274"))
			_raster_box(img, zbuf, sheets, "hair", "发束", head_xf, Vector3(5.85, 2.25, -0.92), Vector3(2.12, 7.85, 2.02), model_rot, cam_rot, scale_px, origin_x, origin_y, Color.WHITE, lock_r)
		17:
			_raster_box(img, zbuf, sheets, "", "LowPonyTie", head_xf, Vector3(0.0, 2.48, -5.28), Vector3(2.05, 1.05, 1.28), model_rot, cam_rot, scale_px, origin_x, origin_y, Color("586e9a"))
			_raster_box(img, zbuf, sheets, "", "LowPonyBow", head_xf, Vector3(0.0, 2.52, -5.68), Vector3(2.85, 0.92, 0.56), model_rot, cam_rot, scale_px, origin_x, origin_y, Color("7894c4"))
			_raster_box(img, zbuf, sheets, "hair", "发束", head_xf, Vector3(0.0, -1.05, -6.22), Vector3(2.55, 6.95, 1.98), model_rot, cam_rot, scale_px, origin_x, origin_y, Color.WHITE, lock_r)
		18:
			for sx: float in [-1.0, 1.0]:
				_raster_box(img, zbuf, sheets, "", "LoopTie", head_xf, Vector3(sx * 4.52, 3.15, -0.58), Vector3(1.32, 0.92, 1.18), model_rot, cam_rot, scale_px, origin_x, origin_y, Color("e6b866"))
				_raster_box(img, zbuf, sheets, "hair", "发束", head_xf, Vector3(sx * 4.82, 1.46, -0.65), Vector3(2.48, 3.45, 1.24), model_rot, cam_rot, scale_px, origin_x, origin_y, Color.WHITE, lock_r)
		19:
			if not hide_crown:
				for sx: float in [-1.0, 1.0]:
					var lift := 0.24 if sx < 0.0 else 0.0
					_raster_box(img, zbuf, sheets, "hair", "发束", head_xf, Vector3(sx * 0.96, 9.70 + lift, 0.50), Vector3(1.48, 1.92, 0.82), model_rot, cam_rot, scale_px, origin_x, origin_y, Color.WHITE, lock_r)
		20:
			if not hide_crown:
				_raster_box(img, zbuf, sheets, "", "SproutTie", head_xf, Vector3(0.0, 8.46, 0.62), Vector3(1.66, 0.78, 1.66), model_rot, cam_rot, scale_px, origin_x, origin_y, Color("f08090"))
				_raster_box(img, zbuf, sheets, "hair", "发束", head_xf, Vector3(0.0, 9.92, 0.64), Vector3(2.45, 2.25, 1.34), model_rot, cam_rot, scale_px, origin_x, origin_y, Color.WHITE, lock_r)


static func _raster_box(
	img: Image, zbuf: PackedFloat32Array, sheets: Dictionary, layer: String, part: String,
	xf: Transform3D, center: Vector3, sz: Vector3,
	model_rot: Basis, cam_rot: Basis, scale_px: float, origin_x: float, origin_y: float,
	tint := Color.WHITE, patch := Rect2i()
) -> void:
	var x_v := Vector3.RIGHT * sz.x
	var y_v := Vector3.DOWN * sz.y
	var z_v := Vector3.BACK * sz.z
	var rights: Array[Vector3] = [x_v, -x_v, -z_v, z_v, x_v, x_v]
	var downs: Array[Vector3] = [y_v, y_v, y_v, y_v, z_v, -z_v]
	var dirs: Array[Vector3] = [z_v, -z_v, x_v, -x_v, -y_v, y_v]
	var tex: Image = null if layer.is_empty() else (sheets.get(layer) as Image)
	for s in 6:
		var r := patch if patch.has_area() else (Rect2i(0, 0, 1, 1) if layer.is_empty() else P.rect(layer, part, s))
		var ink := tint
		if layer.is_empty():
			if s == 4:
				ink = tint.lightened(0.1)
			elif s == 5:
				ink = tint.darkened(0.16)
			elif s != 0:
				ink = tint.darkened(0.07)
		_raster_quad(img, zbuf, tex, xf, center + dirs[s] * 0.5, rights[s], downs[s], dirs[s].normalized(), r, model_rot, cam_rot, scale_px, origin_x, origin_y, ink)


static func _raster_quad(
	img: Image, zbuf: PackedFloat32Array, tex: Image, xf: Transform3D,
	center: Vector3, h_v: Vector3, v_v: Vector3, n_local: Vector3, r: Rect2i,
	model_rot: Basis, cam_rot: Basis, scale_px: float, origin_x: float, origin_y: float,
	tint := Color.WHITE
) -> void:
	var n_world := (model_rot * (xf.basis * n_local)).normalized()
	var n_cam := cam_rot * n_world
	if n_cam.z <= 0.02:
		return
	var p0_l := center - (h_v + v_v) * 0.5
	var p1_l := p0_l + h_v
	var p2_l := p0_l + v_v
	var p3_l := p0_l + h_v + v_v

	var p0_w := model_rot * (xf * p0_l)
	var p1_w := model_rot * (xf * p1_l)
	var p2_w := model_rot * (xf * p2_l)
	var p3_w := model_rot * (xf * p3_l)
	p0_w.y *= Y_COMP
	p1_w.y *= Y_COMP
	p2_w.y *= Y_COMP
	p3_w.y *= Y_COMP

	var q0 := cam_rot * p0_w
	var q1 := cam_rot * p1_w
	var q2 := cam_rot * p2_w
	var q3 := cam_rot * p3_w

	var s0 := Vector3(origin_x + q0.x * scale_px, origin_y - q0.y * scale_px, q0.z)
	var s1 := Vector3(origin_x + q1.x * scale_px, origin_y - q1.y * scale_px, q1.z)
	var s2 := Vector3(origin_x + q2.x * scale_px, origin_y - q2.y * scale_px, q2.z)
	var s3 := Vector3(origin_x + q3.x * scale_px, origin_y - q3.y * scale_px, q3.z)

	# Crisp directional cel shading separating Front, Top, Oblique, Side & Underside planes clearly
	var d := n_world.dot(_light_dir)
	var shade_srgb: Color
	if n_world.y > 0.68 and d > 0.12:
		shade_srgb = Color(1.03, 1.02, 0.99)
	elif d >= 0.36:
		shade_srgb = Color(0.99, 0.98, 0.97)
	elif d >= -0.06:
		shade_srgb = Color(0.82, 0.80, 0.86)
	elif d >= -0.52 and n_world.y >= -0.45:
		shade_srgb = Color(0.64, 0.61, 0.71)
	else:
		shade_srgb = Color(0.51, 0.48, 0.58)
	var shade_lin := shade_srgb.srgb_to_linear()
	var tint_lin := tint.srgb_to_linear()
	var mult := Color(tint_lin.r * shade_lin.r, tint_lin.g * shade_lin.g, tint_lin.b * shade_lin.b, 1.0)

	_raster_tri(img, zbuf, tex, r, s0, s1, s3, Vector2(0.0, 0.0), Vector2(1.0, 0.0), Vector2(1.0, 1.0), mult)
	_raster_tri(img, zbuf, tex, r, s0, s3, s2, Vector2(0.0, 0.0), Vector2(1.0, 1.0), Vector2(0.0, 1.0), mult)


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
