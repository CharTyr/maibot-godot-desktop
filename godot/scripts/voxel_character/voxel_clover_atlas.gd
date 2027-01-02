extends RefCounted
## Mai Valley Voxel Character · Original Maimai (Clover) 64x64 Reference Texture Atlas.

const ATLAS_SIZE: int = 64
const MAGIC_X: int = 63
const MAGIC_Y: int = 63
const MAGIC_COLOR := Color(77.0 / 255.0, 86.0 / 255.0, 55.0 / 255.0, 1.0)
const WARM_INK_FLOOR := Color(35.0 / 255.0, 25.0 / 255.0, 24.0 / 255.0, 1.0)

const LAYOUT: Dictionary = {
	"head_base":   {"ox": 0,  "oy": 0,  "w": 8, "h": 8, "d": 8},
	"head_outer":  {"ox": 32, "oy": 0,  "w": 8, "h": 8, "d": 8},
	"torso_base":  {"ox": 0,  "oy": 16, "w": 6, "h": 5, "d": 4},
	"torso_outer": {"ox": 0,  "oy": 25, "w": 6, "h": 5, "d": 4},
	"arm_r_base":  {"ox": 20, "oy": 16, "w": 3, "h": 5, "d": 3},
	"arm_r_outer": {"ox": 20, "oy": 24, "w": 4, "h": 4, "d": 4},
	"arm_l_base":  {"ox": 36, "oy": 16, "w": 3, "h": 5, "d": 3},
	"arm_l_outer": {"ox": 36, "oy": 24, "w": 4, "h": 4, "d": 4},
	"leg_r_base":  {"ox": 0,  "oy": 34, "w": 3, "h": 4, "d": 3},
	"leg_l_base":  {"ox": 12, "oy": 34, "w": 3, "h": 4, "d": 3},
	"skirt_panel": {"ox": 24, "oy": 34, "w": 6, "h": 3, "d": 2},
	"hair_prism":  {"ox": 0,  "oy": 42, "w": 4, "h": 8, "d": 3},
	"acc_prism":   {"ox": 16, "oy": 42, "w": 8, "h": 4, "d": 8},
}

const BLINK_RECT := Rect2i(52, 16, 8, 8)


static func sanitize_non_black(c: Color) -> Color:
	if c.a <= 0.001:
		return Color(0.0, 0.0, 0.0, 0.0)
	if c.r8 == 0 and c.g8 == 0 and c.b8 == 0:
		return Color(WARM_INK_FLOOR.r, WARM_INK_FLOOR.g, WARM_INK_FLOOR.b, 1.0 if c.a >= 0.5 else 0.0)
	var r: float = maxf(c.r, 14.0 / 255.0)
	var g: float = maxf(c.g, 11.0 / 255.0)
	var b: float = maxf(c.b, 11.0 / 255.0)
	return Color(r, g, b, 1.0 if c.a >= 0.5 else 0.0)


static func create_blank_atlas() -> Image:
	var img: Image = Image.create_empty(ATLAS_SIZE, ATLAS_SIZE, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	img.set_pixel(MAGIC_X, MAGIC_Y, MAGIC_COLOR)
	return img


static func face_rect(part_id: String, face_name: String) -> Rect2i:
	var b: Dictionary = LAYOUT[part_id]
	var ox: int = int(b["ox"])
	var oy: int = int(b["oy"])
	var w: int = int(b["w"])
	var h: int = int(b["h"])
	var d: int = int(b["d"])
	match face_name:
		"top":    return Rect2i(ox + d, oy, w, d)
		"bottom": return Rect2i(ox + d + w, oy, w, d)
		"right":  return Rect2i(ox, oy + d, d, h)
		"front":  return Rect2i(ox + d, oy + d, w, h)
		"left":   return Rect2i(ox + d + w, oy + d, d, h)
		"back":   return Rect2i(ox + 2 * d + w, oy + d, w, h)
		_:        return Rect2i(ox + d, oy + d, w, h)


static func fill_box_faces(img: Image, part_id: String, base_hex: String, shade_hex: String = "", hi_hex: String = "") -> void:
	var c_mid: Color = sanitize_non_black(Color.html(base_hex))
	var c_sh: Color = sanitize_non_black(Color.html(shade_hex)) if not shade_hex.is_empty() else sanitize_non_black(c_mid.darkened(0.14))
	var c_hi: Color = sanitize_non_black(Color.html(hi_hex)) if not hi_hex.is_empty() else sanitize_non_black(c_mid.lightened(0.08))
	var face_cols: Dictionary = {
		"top": c_hi,
		"bottom": c_sh,
		"front": c_mid,
		"back": c_sh,
		"right": sanitize_non_black(c_mid.darkened(0.06)),
		"left": sanitize_non_black(c_mid.darkened(0.06)),
	}
	for fn: String in face_cols.keys():
		var r: Rect2i = face_rect(part_id, fn)
		img.fill_rect(r, face_cols[fn] as Color)


static func build_clover_preset_skin() -> Image:
	var img: Image = create_blank_atlas()
	var skin_main := Color.html("#FFDBC0")
	var skin_sh := Color.html("#F3CBB2")
	var hair_hi := Color.html("#FFE3AA")
	var hair_mid := Color.html("#F9A263")
	var hair_dark := Color.html("#DB724B")
	var lash := Color.html("#422932")

	fill_box_faces(img, "head_base", "#FFDBC0", "#F3CBB2", "#FFF0E3")
	img.fill_rect(face_rect("head_base", "top"), hair_hi)
	img.fill_rect(face_rect("head_base", "back"), hair_dark)
	for sfn: String in ["left", "right"]:
		var sr: Rect2i = face_rect("head_base", sfn)
		img.fill_rect(Rect2i(sr.position.x, sr.position.y, 8, 3), hair_mid)
		img.fill_rect(Rect2i(sr.position.x + 3, sr.position.y + 3, 5, 5), hair_dark)

	var hf: Rect2i = face_rect("head_base", "front")
	img.fill_rect(Rect2i(hf.position.x, hf.position.y, 8, 3), hair_mid)
	img.fill_rect(Rect2i(hf.position.x, hf.position.y + 3, 8, 1), skin_sh)
	img.set_pixel(hf.position.x + 1, hf.position.y + 4, lash)
	img.set_pixel(hf.position.x + 2, hf.position.y + 4, lash)
	img.set_pixel(hf.position.x + 5, hf.position.y + 4, lash)
	img.set_pixel(hf.position.x + 6, hf.position.y + 4, lash)
	img.set_pixel(hf.position.x + 1, hf.position.y + 5, Color.html("#FFFFFF"))
	img.set_pixel(hf.position.x + 2, hf.position.y + 5, Color.html("#2B58B6"))
	img.set_pixel(hf.position.x + 1, hf.position.y + 6, Color.html("#F4F2F8"))
	img.set_pixel(hf.position.x + 2, hf.position.y + 6, Color.html("#66C8FF"))
	img.set_pixel(hf.position.x + 5, hf.position.y + 5, Color.html("#2B58B6"))
	img.set_pixel(hf.position.x + 6, hf.position.y + 5, Color.html("#FFFFFF"))
	img.set_pixel(hf.position.x + 5, hf.position.y + 6, Color.html("#66C8FF"))
	img.set_pixel(hf.position.x + 6, hf.position.y + 6, Color.html("#F4F2F8"))
	img.set_pixel(hf.position.x + 0, hf.position.y + 6, Color.html("#F9B5A0"))
	img.set_pixel(hf.position.x + 7, hf.position.y + 6, Color.html("#F9B5A0"))

	for by: int in range(8):
		for bx: int in range(8):
			img.set_pixel(BLINK_RECT.position.x + bx, BLINK_RECT.position.y + by, img.get_pixel(hf.position.x + bx, hf.position.y + by))
	for ex: int in [1, 2, 5, 6]:
		img.set_pixel(BLINK_RECT.position.x + ex, BLINK_RECT.position.y + 4, skin_main)
		img.set_pixel(BLINK_RECT.position.x + ex, BLINK_RECT.position.y + 5, skin_main)
		img.set_pixel(BLINK_RECT.position.x + ex, BLINK_RECT.position.y + 6, lash)

	var hof: Rect2i = face_rect("head_outer", "front")
	for bx: int in range(8):
		var bh: int = 3 if (bx in [0, 3, 4, 7]) else 2
		for by: int in range(bh):
			img.set_pixel(hof.position.x + bx, hof.position.y + by, hair_hi if by == 0 else hair_mid)

	fill_box_faces(img, "torso_base", "#F7F6F2", "#E4DFD4", "#FFFFFF")
	var tof: Rect2i = face_rect("torso_outer", "front")
	var tob: Rect2i = face_rect("torso_outer", "back")
	for ty: int in range(5):
		for tx: int in range(6):
			var cp: Color = Color.html("#D6B488") if ((tx + ty) % 2 == 0) else Color.html("#AD865C")
			img.set_pixel(tob.position.x + tx, tob.position.y + ty, cp)
			if tx <= 1 or tx >= 4:
				img.set_pixel(tof.position.x + tx, tof.position.y + ty, cp)
	for sfn2: String in ["left", "right"]:
		var tsr: Rect2i = face_rect("torso_outer", sfn2)
		for ty2: int in range(tsr.size.y):
			for tx2: int in range(tsr.size.x):
				var cp2: Color = Color.html("#D6B488") if ((tx2 + ty2) % 2 == 0) else Color.html("#AD865C")
				img.set_pixel(tsr.position.x + tx2, tsr.position.y + ty2, cp2)

	for ap: String in ["arm_r_base", "arm_l_base"]:
		fill_box_faces(img, ap, "#FFDBC0", "#F3CBB2", "#FFF0E3")
	for aop: String in ["arm_r_outer", "arm_l_outer"]:
		for fn3: String in ["front", "back", "left", "right", "top"]:
			var ar: Rect2i = face_rect(aop, fn3)
			for ay: int in range(ar.size.y):
				for ax: int in range(ar.size.x):
					var c_cuff: Color = Color.html("#D6B488") if ((ax + ay) % 2 == 0) else Color.html("#AD865C")
					img.set_pixel(ar.position.x + ax, ar.position.y + ay, c_cuff)

	for lp: String in ["leg_r_base", "leg_l_base"]:
		fill_box_faces(img, lp, "#6F423C", "#4E2D2A", "#F7F6F2")
		for fn4: String in ["front", "back", "left", "right"]:
			var lr: Rect2i = face_rect(lp, fn4)
			img.fill_rect(Rect2i(lr.position.x, lr.position.y, lr.size.x, 1), Color.html("#F7F6F2"))
	for fn5: String in ["front", "back", "left", "right", "top", "bottom"]:
		var skr: Rect2i = face_rect("skirt_panel", fn5)
		for sy: int in range(skr.size.y):
			for sx: int in range(skr.size.x):
				var c_pleat: Color = Color.html("#A43A42") if (sx % 2 == 0) else Color.html("#76232B")
				img.set_pixel(skr.position.x + sx, skr.position.y + sy, c_pleat)

	fill_box_faces(img, "hair_prism", "#F9A263", "#DB724B", "#FFE3AA")
	fill_box_faces(img, "acc_prism", "#87574B", "#6F423C", "#9E6A5C")

	img.set_pixel(MAGIC_X, MAGIC_Y, MAGIC_COLOR)
	return img
