extends RefCounted
## Mai Valley Voxel Character · Layered Mutable Paint Book (Skin, Face, Hair, Garments, Overlays & Recipe Serialization).
const P = preload("res://scripts/voxel_character/voxel_patterns.gd")
const Atlas = preload("res://scripts/voxel_character/voxel_clover_atlas.gd")
static func _mc_importer(): return load("res://scripts/voxel_character/voxel_mc_skin_importer.gd")

const MAX_HISTORY := 90
const MAX_INACTIVE := 16
const MAX_INACTIVE_ENTRY_LEN := 65536
const MAX_VOXEL_TOTAL_BYTES := 524288
const LAYERS := ["face", "skin", "hair", "top", "bottom", "shoes", "hat", "back"]
const V2_LAYERS := ["face", "skin", "hair", "top", "bottom", "shoes", "hat"]
const OLD_LAYERS := ["skin", "hair", "top", "bottom", "shoes"]
const VERSION := 9
const MARK := "4d5633"
const CACHED := ["bangs", "sides", "rear", "locks", "top", "bottom", "shoes", "hat", "back"]
const V2_EMPTY := {"bangs": 7, "sides": 5, "rear": 5, "top": 5, "bottom": 3, "shoes": 3}
const V3_EMPTY := {"bangs": 13, "sides": 10, "rear": 11, "top": 18, "bottom": 12, "shoes": 9}
const V4_EMPTY := {"bangs": 14, "sides": 11, "rear": 12, "top": 19, "bottom": 13, "shoes": 10}
const V5_EMPTY := {"bangs": 14, "sides": 11, "rear": 12, "top": 21, "bottom": 13, "shoes": 11}
const V6_EMPTY := {"bangs": 15, "sides": 12, "rear": 13, "top": 22, "bottom": 14, "shoes": 12}
const V7_EMPTY := {"bangs": 15, "sides": 12, "rear": 13, "top": 30, "bottom": 20, "shoes": 16}
const V8_EMPTY := {"bangs": 21, "sides": 17, "rear": 18, "top": 30, "bottom": 20, "shoes": 16}
const V8_SHARED_TOP_UPGRADE := {
	"canvas_tee": [19, 30],
	"canvas_coat": [2, 31],
	"canvas_dress": [4, 32],
	"coat_clover": [0, 33],
	"coat_asya": [3, 34],
	"coat_marina": [9, 35],
	"dress_whale": [18, 36],
}
const V8_SHARED_HAT_UPGRADE := {
	"canvas_cap": [2, 25],
}

var images: Dictionary = {}
var bases: Dictionary = {}
var overlays: Dictionary = {}
var inactive: Dictionary = {}
var settings: Dictionary = {}
var dyes: Dictionary = {}
var garment_ids: Dictionary = {}
var ugc_styles: Dictionary = {} # slot ("outfit"|"bottom"|"shoes"|"hat"|"back") -> {garment_id, ugc, name}
var clip_id := "pin_clover"
var clip_dye := ""
var glasses_id := "glasses_round"
var tone := Color(P.TONES[0])
var dye := Color(P.DYES[0])
var past: Array = []
var future: Array = []
var before: Dictionary = {}
var edited := false
var both_faces := false
var origin := Vector2i(-1, -1)
var home := ""


func _init(rebuild_now: bool = true) -> void:
	settings = P.DEFAULT.duplicate()
	dyes = {}
	garment_ids = {}
	ugc_styles = {}
	clip_id = "pin_clover"
	clip_dye = ""
	glasses_id = "glasses_round"
	images["skin"] = P.bare(tone)
	images["face"] = P.faces()
	for k: String in P.MATERIALS:
		overlays[k] = P.blank(k)
	if rebuild_now:
		rebuild()


func template(k: String, legacy := false) -> Image:
	if k != "hair":
		return P.garment(k, int(settings.get(k, 0)), String(dyes.get(k, "")))
	var base := P.blank(k)
	for part: String in P.PARTS:
		if legacy and part == "发束":
			continue
		P.hair_area(base, part, int(settings.get(P.hair_slot(part), 0)), dye, legacy)
	return base


func rebuild(only := "") -> void:
	for k: String in P.MATERIALS:
		if not only.is_empty() and only != k:
			continue
		bases[k] = template(k)
		var base_im: Image = bases[k]
		var im: Image = base_im.duplicate()
		var ov: Image = overlays.get(k) as Image
		if ov != null and ov.get_size() == im.get_size():
			im.blend_rect(ov, Rect2i(Vector2i.ZERO, im.get_size()), Vector2i.ZERO)
		images[k] = im


func snapshot() -> Dictionary:
	var ov_copy: Dictionary = {}
	for k: String in overlays:
		ov_copy[k] = (overlays[k] as Image).duplicate()
	return {
		"inactive": inactive.duplicate(),
		"settings": settings.duplicate(),
		"dyes": dyes.duplicate(),
		"garment_ids": garment_ids.duplicate(),
		"ugc_styles": ugc_styles.duplicate(true),
		"clip_id": clip_id,
		"clip_dye": clip_dye,
		"glasses_id": glasses_id,
		"tone": tone,
		"dye": dye,
		"face": (images["face"] as Image).duplicate(),
		"skin": (images["skin"] as Image).duplicate(),
		"overlays": ov_copy,
	}


func restore(d: Dictionary) -> void:
	inactive = (d["inactive"] as Dictionary).duplicate()
	settings = (d["settings"] as Dictionary).duplicate()
	dyes = (d.get("dyes", {}) as Dictionary).duplicate()
	garment_ids = (d.get("garment_ids", {}) as Dictionary).duplicate()
	ugc_styles = (d.get("ugc_styles", {}) as Dictionary).duplicate(true) if d.get("ugc_styles") is Dictionary else {}
	clip_id = String(d.get("clip_id", "pin_clover"))
	clip_dye = String(d.get("clip_dye", ""))
	glasses_id = String(d.get("glasses_id", "glasses_round"))
	tone = d["tone"]
	dye = d["dye"]
	images["face"] = (d["face"] as Image).duplicate()
	images["skin"] = (d["skin"] as Image).duplicate()
	overlays = {}
	var ov_src: Dictionary = d["overlays"]
	for k: String in ov_src:
		overlays[k] = (ov_src[k] as Image).duplicate()
	rebuild()


func begin() -> void:
	if not before.is_empty():
		return
	before = snapshot()
	edited = false
	origin = Vector2i(-1, -1)


func commit() -> bool:
	if before.is_empty():
		return false
	var done := edited
	if done:
		past.append(before)
		if past.size() > MAX_HISTORY:
			past.pop_front()
		future.clear()
	before = {}
	edited = false
	return done


func undo(redo := false) -> bool:
	commit()
	var src: Array = future if redo else past
	if src.is_empty():
		return false
	var dest: Array = past if redo else future
	dest.append(snapshot())
	restore(src.pop_back())
	return true


static func is_valid_inactive_key(key: String) -> bool:
	var sep := key.find(":")
	if sep <= 0 or key.find(":", sep + 1) != -1:
		return false
	var slot := key.substr(0, sep)
	if slot not in CACHED or not P.OPTIONS.has(slot):
		return false
	var idx_s := key.substr(sep + 1)
	if not idx_s.is_valid_int():
		return false
	var idx := int(idx_s)
	if str(idx) != idx_s or idx < 0 or idx >= (P.OPTIONS[slot] as Array).size():
		return false
	return true


static func inactive_key_layer(key: String) -> String:
	var sep := key.find(":")
	if sep <= 0:
		return ""
	var slot := key.substr(0, sep)
	return "hair" if slot in P.HAIR_SLOTS else slot


static func is_valid_png_b64(b64: String, expected_size: Vector2i = Vector2i.ZERO) -> bool:
	if b64.is_empty() or b64.length() > MAX_INACTIVE_ENTRY_LEN:
		return false
	var raw := Marshalls.base64_to_raw(b64)
	if raw.size() < 33 or raw.size() > MAX_VOXEL_TOTAL_BYTES:
		return false
	if (
		raw[0] != 137 or raw[1] != 80 or raw[2] != 78 or raw[3] != 71
		or raw[4] != 13 or raw[5] != 10 or raw[6] != 26 or raw[7] != 10
	):
		return false
	if raw[8] != 0 or raw[9] != 0 or raw[10] != 0 or raw[11] != 13:
		return false
	if raw[12] != 73 or raw[13] != 72 or raw[14] != 68 or raw[15] != 82:
		return false
	var w: int = (int(raw[16]) << 24) | (int(raw[17]) << 16) | (int(raw[18]) << 8) | int(raw[19])
	var h: int = (int(raw[20]) << 24) | (int(raw[21]) << 16) | (int(raw[22]) << 8) | int(raw[23])
	if w <= 0 or h <= 0 or w > 512 or h > 512:
		return false
	if expected_size != Vector2i.ZERO and Vector2i(w, h) != expected_size:
		return false
	return decode(raw) != null


func stash(key: String) -> void:
	if key not in CACHED:
		return
	var layer: String = "hair" if key in P.HAIR_SLOTS else key
	var idx_i := int(settings.get(key, 0))
	var slot_name := "%s:%d" % [key, idx_i]
	var legacy_name := key + str(idx_i)
	var ov_img: Image = overlays.get(layer) as Image
	if ov_img == null or ov_img.is_invisible():
		inactive.erase(slot_name)
		inactive.erase(legacy_name)
		return
	var b64 := Marshalls.raw_to_base64(ov_img.save_png_to_buffer())
	if b64.length() > MAX_INACTIVE_ENTRY_LEN:
		return
	inactive.erase(legacy_name)
	inactive[slot_name] = b64
	while inactive.size() > MAX_INACTIVE:
		inactive.erase(inactive.keys()[0])


func style(key: String, idx: int) -> void:
	if int(settings.get(key, -1)) == idx:
		return
	begin()
	stash(key)
	settings[key] = idx
	if dyes.has(key):
		dyes.erase(key)
	var gid_slot := "outfit" if key == "top" else key
	garment_ids.erase(gid_slot)
	ugc_styles.erase(gid_slot)
	var slot_name := "%s:%d" % [key, idx]
	var legacy_name := key + str(idx)
	var stored: Image = null
	var hit_key := slot_name if inactive.has(slot_name) else (legacy_name if inactive.has(legacy_name) else "")
	if not hit_key.is_empty():
		var b64_s := String(inactive[hit_key])
		if b64_s.length() <= MAX_INACTIVE_ENTRY_LEN:
			stored = decode(Marshalls.base64_to_raw(b64_s))
		inactive.erase(hit_key)
	if key in CACHED:
		var k: String = "hair" if key in P.HAIR_SLOTS else key
		var restored := P.blank(k)
		if stored != null and stored.get_size() == P.SIZES[k]:
			restored = masked(k, stored)
		if k == "hair":
			var ov_hair: Image = overlays[k]
			for part: String in P.HAIR_SLOTS[key]:
				var r := P.rect(k, part)
				ov_hair.blit_rect(restored, r, r.position)
		else:
			overlays[k] = restored
		rebuild(k)
	edited = true
	commit()


func set_slot_dye(layer: String, hex_str: String) -> void:
	var clean := hex_str.strip_edges().trim_prefix("#").to_lower()
	if clean == String(dyes.get(layer, "")):
		return
	begin()
	if clean.is_empty():
		dyes.erase(layer)
	else:
		dyes[layer] = clean
	rebuild(layer)
	edited = true
	commit()


func apply_preset(idx: int) -> void:
	if idx < 0 or idx >= P.PRESETS.size():
		return
	var preset: Dictionary = P.PRESETS[idx]
	begin()
	for slot: String in CACHED:
		stash(slot)
	var p_settings: Dictionary = preset["settings"]
	for k: String in p_settings:
		settings[k] = int(p_settings[k])
	dye = Color(String(preset["dye"]))
	dyes.clear()
	garment_ids.clear()
	ugc_styles.clear()
	for k: String in P.MATERIALS:
		overlays[k] = P.blank(k)
	rebuild()
	edited = true
	commit()


func recolor(skin: bool, c: Color) -> void:
	c = Atlas.sanitize_non_black(Color.from_rgba8(c.r8, c.g8, c.b8))
	if c == (tone if skin else dye):
		return
	begin()
	if skin:
		var img: Image = images["skin"]
		for y in img.get_height():
			for x in img.get_width():
				if img.get_pixel(x, y).to_rgba32() == tone.to_rgba32():
					img.set_pixel(x, y, c)
		tone = c
	else:
		dye = c
		rebuild("hair")
	edited = true
	commit()


func editable(layer: String, p: Vector2i) -> bool:
	if not bases.has(layer):
		return true
	var b_im: Image = bases[layer]
	if p.x < 0 or p.y < 0 or p.x >= b_im.get_width() or p.y >= b_im.get_height():
		return false
	return b_im.get_pixelv(p).a >= 0.5


func put(layer: String, pos: Vector2i, color: Color) -> void:
	if not editable(layer, pos):
		return
	if color.a >= 0.5:
		color = Atlas.sanitize_non_black(color)
	var src: Image = images[layer]
	if layer == "face" and both_faces:
		var other := Vector2i((pos.x + 16) % 32, pos.y)
		if src.get_pixelv(other).to_rgba32() != color.to_rgba32():
			src.set_pixelv(other, color)
			edited = true
	if overlays.has(layer):
		var b_im: Image = bases[layer]
		var ov_im: Image = overlays[layer]
		var base_c: Color = b_im.get_pixelv(pos)
		if color.a < 0.5 or color.to_rgba32() == base_c.to_rgba32():
			color = base_c
			if ov_im.get_pixelv(pos).a > 0.0:
				edited = true
			ov_im.set_pixelv(pos, Color.TRANSPARENT)
		else:
			ov_im.set_pixelv(pos, color)
	if src.get_pixelv(pos).to_rgba32() == color.to_rgba32():
		return
	src.set_pixelv(pos, color)
	edited = true


func clear_region(k: String, r: Rect2i) -> void:
	begin()
	if overlays.has(k):
		(overlays[k] as Image).fill_rect(r, Color.TRANSPARENT)
		(images[k] as Image).blit_rect(bases[k] as Image, r, r.position)
	else:
		(images[k] as Image).fill_rect(r, tone if k == "skin" else Color.TRANSPARENT)
	edited = true
	commit()


func flood(layer: String, box_r: Rect2i, seed_pt: Vector2i, dest: Color) -> void:
	if not editable(layer, seed_pt) or not box_r.has_point(seed_pt):
		return
	var img: Image = images[layer]
	if dest.a >= 0.5:
		dest = Atlas.sanitize_non_black(dest)
	dest = Color.hex(dest.to_rgba32())
	var target_c := img.get_pixelv(seed_pt)
	var target := target_c.to_rgba32()
	if target == dest.to_rgba32():
		return
	if dest.a < 0.5 and target_c.a < 0.5:
		return
	var bw := box_r.size.x
	var bh := box_r.size.y
	if bw <= 0 or bh <= 0:
		return
	var visited := PackedByteArray()
	visited.resize(bw * bh)
	visited[(seed_pt.y - box_r.position.y) * bw + (seed_pt.x - box_r.position.x)] = 1
	var stack: Array[Vector2i] = [seed_pt]
	while not stack.is_empty():
		var p: Vector2i = stack.pop_back()
		if img.get_pixelv(p).to_rgba32() != target:
			continue
		put(layer, p, dest)
		for dir_v: Vector2i in [Vector2i.LEFT, Vector2i.UP, Vector2i.RIGHT, Vector2i.DOWN]:
			var np: Vector2i = p + dir_v
			if not box_r.has_point(np):
				continue
			var vi: int = (np.y - box_r.position.y) * bw + (np.x - box_r.position.x)
			if visited[vi] != 0:
				continue
			visited[vi] = 1
			if img.get_pixelv(np).to_rgba32() == target:
				stack.append(np)


func stroke(layer: String, box_r: Rect2i, pt: Vector2i, tool: String, color: Color, mirror: bool, radius: int) -> void:
	if not box_r.has_point(pt):
		origin = Vector2i(-1, -1)
		return
	var dest := color
	if tool == "erase":
		dest = tone if layer == "skin" else Color.TRANSPARENT
	if tool == "fill":
		flood(layer, box_r, pt, dest)
		if mirror:
			flood(layer, box_r, Vector2i(box_r.position.x + box_r.end.x - 1 - pt.x, pt.y), dest)
		return
	if pt == origin:
		return
	if not box_r.has_point(origin):
		origin = pt
	var diff: Vector2i = (origin - pt).abs()
	var count := maxi(1, maxi(diff.x, diff.y))
	for i in range(1, count + 1):
		var cursor := Vector2i(Vector2(origin).lerp(Vector2(pt), float(i) / float(count)).round())
		for x in range(-radius, radius + 1):
			for y in range(-radius, radius + 1):
				var p := cursor + Vector2i(x, y)
				if box_r.has_point(p):
					put(layer, p, dest)
					if mirror:
						put(layer, Vector2i(box_r.position.x + box_r.end.x - 1 - p.x, p.y), dest)
	origin = pt


static func _sample_ugc_uv(part: String, side: int, dx: int, dy: int, rw: int, rh: int, v_start: float, v_end: float, dim: int = 16) -> Vector2:
	var u_raw := (float(dx) + 0.5) / float(maxi(1, rw))
	var v_raw := (float(dy) + 0.5) / float(maxi(1, rh))
	var v_span := maxf(0.01, v_end - v_start)
	var v := v_start + v_raw * v_span
	if dim >= 32:
		match part:
			"衣身":
				if side == 0:
					return Vector2(lerpf(0.25, 0.75, u_raw), v)
				elif side == 1:
					return Vector2(lerpf(0.75, 0.25, u_raw), v)
				elif side == 2:
					return Vector2(lerpf(0.25, 0.35, u_raw), v)
				elif side == 3:
					return Vector2(lerpf(0.65, 0.75, u_raw), v)
				elif side == 4:
					return Vector2(lerpf(0.25, 0.75, u_raw), v_start + 0.06 * v_span)
				else:
					return Vector2(lerpf(0.25, 0.75, u_raw), v_end - 0.06 * v_span)
			"衣摆":
				var vh32 := lerpf(maxf(v_start, 0.78), v_end, v_raw)
				var u32_l := 0.25 if v_span > 0.70 else 0.0
				var u32_r := 0.75 if v_span > 0.70 else 1.0
				if side == 1:
					return Vector2(lerpf(u32_r, u32_l, u_raw), vh32)
				return Vector2(lerpf(u32_l, u32_r, u_raw), vh32)
			"右袖":
				var r_u0 := 0.00 if side == 3 else (0.125 if side == 0 else (0.125 if side == 1 else (0.25 if side == 2 else 0.00)))
				var r_u1 := 0.125 if side == 3 else (0.25 if side == 0 else (0.00 if side == 1 else (0.125 if side == 2 else 0.25)))
				return Vector2(lerpf(r_u0, r_u1, u_raw), lerpf(0.00, 0.50, v_raw))
			"左袖":
				var l_u0 := 0.75 if side == 0 else (0.875 if side == 2 else (1.00 if side == 1 else (0.875 if side == 3 else 0.75)))
				var l_u1 := 0.875 if side == 0 else (1.00 if side == 2 else (0.875 if side == 1 else (0.75 if side == 3 else 1.00)))
				return Vector2(lerpf(l_u0, l_u1, u_raw), lerpf(0.00, 0.50, v_raw))
			"右袖口":
				var rc_u0 := 0.00 if side == 3 else (0.125 if side == 0 else (0.125 if side == 1 else (0.25 if side == 2 else 0.00)))
				var rc_u1 := 0.125 if side == 3 else (0.25 if side == 0 else (0.00 if side == 1 else (0.125 if side == 2 else 0.25)))
				return Vector2(lerpf(rc_u0, rc_u1, u_raw), lerpf(0.50, 1.00, v_raw))
			"左袖口":
				var lc_u0 := 0.75 if side == 0 else (0.875 if side == 2 else (1.00 if side == 1 else (0.875 if side == 3 else 0.75)))
				var lc_u1 := 0.875 if side == 0 else (1.00 if side == 2 else (0.875 if side == 1 else (0.75 if side == 3 else 1.00)))
				return Vector2(lerpf(lc_u0, lc_u1, u_raw), lerpf(0.50, 1.00, v_raw))
			"领饰":
				return Vector2(lerpf(0.34, 0.66, u_raw), lerpf(0.02, 0.16, v_raw))
	match part:
		"衣身", "外裙", "下摆", "主体":
			if side == 0:
				return Vector2(u_raw, v)
			elif side == 1:
				return Vector2(1.0 - u_raw, v)
			elif side == 2:
				return Vector2(0.04 + u_raw * 0.20, v)
			elif side == 3:
				return Vector2(0.76 + u_raw * 0.20, v)
			elif side == 4:
				return Vector2(u_raw, v_start + 0.06 * v_span)
			else:
				return Vector2(u_raw, v_end - 0.06 * v_span)
		"衣摆":
			var vh := lerpf(maxf(v_start, 0.68), v_end, v_raw)
			if side == 1:
				return Vector2(1.0 - u_raw, vh)
			return Vector2(u_raw, vh)
		"右袖":
			var su_r := lerpf(0.04, 0.28, u_raw)
			var sv_r := lerpf(0.10, 0.56, v_raw)
			return Vector2(su_r, sv_r)
		"左袖":
			var su_l := lerpf(0.72, 0.96, u_raw)
			var sv_l := lerpf(0.10, 0.56, v_raw)
			return Vector2(su_l, sv_l)
		"右袖口":
			return Vector2(lerpf(0.04, 0.26, u_raw), lerpf(0.78, 0.96, v_raw))
		"左袖口":
			return Vector2(lerpf(0.74, 0.96, u_raw), lerpf(0.78, 0.96, v_raw))
		"领饰":
			return Vector2(lerpf(0.28, 0.72, u_raw), lerpf(0.02, 0.20, v_raw))
		"腰饰":
			return Vector2(u_raw, lerpf(v_start, v_start + 0.22 * v_span, v_raw))
		"右裤脚":
			return Vector2(lerpf(0.06, 0.46, u_raw), lerpf(v_start + 0.35 * v_span, v_end, v_raw))
		"左裤脚":
			return Vector2(lerpf(0.54, 0.94, u_raw), lerpf(v_start + 0.35 * v_span, v_end, v_raw))
		"帽顶":
			if side == 4 or side == 5:
				return Vector2(u_raw, v_raw)
			return Vector2(u_raw, lerpf(0.14, 0.58, v_raw))
		"帽身":
			if side == 1:
				return Vector2(1.0 - u_raw, lerpf(0.24, 0.80, v_raw))
			elif side == 2:
				return Vector2(0.06 + u_raw * 0.22, lerpf(0.24, 0.80, v_raw))
			elif side == 3:
				return Vector2(0.72 + u_raw * 0.22, lerpf(0.24, 0.80, v_raw))
			return Vector2(u_raw, lerpf(0.24, 0.80, v_raw))
		"帽檐", "帽带":
			return Vector2(u_raw, lerpf(0.78, 0.98, v_raw))
		"帽钮", "叶饰", "饰件", "猫耳", "角饰", "内耳", "眼罩":
			return Vector2(lerpf(0.32, 0.68, u_raw), lerpf(0.12, 0.48, v_raw))
		"右袜", "左袜":
			return Vector2(u_raw, lerpf(0.04, 0.48, v_raw))
		"右鞋", "左鞋":
			return Vector2(u_raw, lerpf(0.50, 0.96, v_raw))
		"尾身", "尾尖", "副翼", "饰结":
			return Vector2(lerpf(0.18, 0.82, u_raw), lerpf(0.18, 0.82, v_raw))
		_:
			return Vector2(u_raw, v)


func apply_ugc_design(layer: String, ugc_payload: Dictionary, palette_hex: Array, v_start: float = 0.0, v_end: float = 1.0) -> void:
	## Universally projects a 16x16 or 32x32 custom pattern onto EVERY sculpted part of ANY garment
	## (top, bottom, hat, shoes, back) while preserving the garment's native 3D folds, pleats, seams & shading!
	if not overlays.has(layer) or palette_hex.is_empty():
		return
	var px_str := String(ugc_payload.get("px", "")).to_lower()
	var kind_s := String(ugc_payload.get("kind", "s16"))
	var dim := 32 if kind_s == "p32" else 16
	if px_str.length() < dim * dim:
		return
	var base_im: Image = bases.get(layer) as Image
	if base_im == null:
		rebuild(layer)
		base_im = bases[layer]
	if base_im == null or not P.MAP.has(layer):
		return
	var layer_map := P.MAP[layer] as Dictionary
	var ov: Image = P.blank(layer)
	for part_v in layer_map.keys():
		var part := String(part_v)
		# Pass 1: compute part's mean base luminance so shading modulation stays faithful on both light & dark cuts
		var lum_sum := 0.0
		var lum_cnt := 0
		for side_a in 6:
			var ra := P.rect(layer, part, side_a)
			if ra.size.x <= 0 or ra.size.y <= 0:
				continue
			for dy_a in ra.size.y:
				for dx_a in ra.size.x:
					var bc_a := base_im.get_pixelv(ra.position + Vector2i(dx_a, dy_a))
					if bc_a.a >= 0.5:
						lum_sum += bc_a.get_luminance()
						lum_cnt += 1
		if lum_cnt == 0:
			continue
		var avg_lum := maxf(0.16, lum_sum / float(lum_cnt))
		# Pass 2: sample UV-mapped pattern color + preserve sculpted folds/shadows via clamped value transfer
		for side in 6:
			var r := P.rect(layer, part, side)
			if r.size.x <= 0 or r.size.y <= 0:
				continue
			for dy in r.size.y:
				for dx in r.size.x:
					var px_pt := r.position + Vector2i(dx, dy)
					var base_c := base_im.get_pixelv(px_pt)
					if base_c.a < 0.5:
						continue
					var uv := _sample_ugc_uv(part, side, dx, dy, r.size.x, r.size.y, v_start, v_end, dim)
					var sx := clampi(int(floorf(uv.x * float(dim))), 0, dim - 1)
					var sy := clampi(int(floorf(uv.y * float(dim))), 0, dim - 1)
					var ch := px_str.substr(sy * dim + sx, 1)
					var ci := clampi(("0x" + ch).hex_to_int(), 0, palette_hex.size() - 1)
					var raw_col := Color(String(palette_hex[ci]))
					var lum_ratio := clampf(base_c.get_luminance() / avg_lum, 0.78, 1.16)
					var shade := lerpf(1.0, lum_ratio, 0.52)
					var final_col := Color(
						clampf(raw_col.r * shade, 0.0, 1.0),
						clampf(raw_col.g * shade, 0.0, 1.0),
						clampf(raw_col.b * shade, 0.0, 1.0),
						base_c.a
					)
					ov.set_pixelv(px_pt, Atlas.sanitize_non_black(final_col))
	overlays[layer] = ov
	rebuild(layer)


func export_layer(layer: String, draft := false) -> Image:
	var strokes := draft and overlays.has(layer)
	var src_im: Image = overlays[layer] if strokes else images[layer]
	var im: Image = src_im.duplicate()
	var p := im.get_size() - Vector2i(4, 1)
	im.set_pixelv(p, Color(MARK))
	var data := Color(0.0, 0.0, 0.0, 0.0)
	if layer == "hair":
		data = Color.from_rgba8(int(settings["bangs"]), int(settings["rear"]), int(settings["locks"]), int(settings["sides"]) + 1)
		im.set_pixelv(p + Vector2i(2, 0), dye)
	elif layer == "skin":
		data = Color.from_rgba8(int(settings["ratio"]), 0, 0, 255)
		im.set_pixelv(p + Vector2i(2, 0), tone)
	elif layer != "face":
		data = Color.from_rgba8(int(settings[layer]), 0, 0, 255)
	im.set_pixelv(p + Vector2i.RIGHT, data)
	im.set_pixelv(p + Vector2i(3, 0), Color.from_rgba8(VERSION, LAYERS.find(layer), 128 if strokes else 127))
	return im


static func decode(buf: PackedByteArray) -> Image:
	if buf.size() < 33 or buf.size() > 524288:
		return null
	if buf.slice(0, 8) != PackedByteArray([137, 80, 78, 71, 13, 10, 26, 10]):
		return null
	for i in [16, 17, 18, 20, 21, 22]:
		if buf[i] != 0:
			return null
	var dims := Vector2i(buf[19], buf[23])
	if dims not in [Vector2i(8, 8), Vector2i(16, 16)] and dims not in P.SIZES.values():
		return null
	var img := Image.new()
	if img.load_png_from_buffer(buf) != OK or img.get_size() != dims:
		return null
	img.convert(Image.FORMAT_RGBA8)
	return img


func masked(k: String, im: Image, compare: Image = null) -> Image:
	var base := template(k)
	var result := P.blank(k)
	for y in im.get_height():
		for x in im.get_width():
			var c := im.get_pixel(x, y)
			if base.get_pixel(x, y).a < 0.5 or c.a < 0.5:
				continue
			if compare != null and c.to_rgba32() == compare.get_pixel(x, y).to_rgba32():
				continue
			result.set_pixel(x, y, Atlas.sanitize_non_black(Color.from_rgba8(c.r8, c.g8, c.b8)))
	return result


static func _map_legacy_slot(slot: String, idx: int, ver: int) -> int:
	if ver < 3 and V2_EMPTY.has(slot) and idx == int(V2_EMPTY[slot]):
		return (P.OPTIONS[slot] as Array).size() - 1
	if ver == 3 and V3_EMPTY.has(slot) and idx == int(V3_EMPTY[slot]):
		return (P.OPTIONS[slot] as Array).size() - 1
	if ver == 4 and V4_EMPTY.has(slot) and idx == int(V4_EMPTY[slot]):
		return (P.OPTIONS[slot] as Array).size() - 1
	if ver == 5 and V5_EMPTY.has(slot) and idx == int(V5_EMPTY[slot]):
		return (P.OPTIONS[slot] as Array).size() - 1
	if ver == 6 and V6_EMPTY.has(slot) and idx == int(V6_EMPTY[slot]):
		return (P.OPTIONS[slot] as Array).size() - 1
	if ver == 7 and V7_EMPTY.has(slot) and idx == int(V7_EMPTY[slot]):
		return (P.OPTIONS[slot] as Array).size() - 1
	if ver == 8 and V8_EMPTY.has(slot) and idx == int(V8_EMPTY[slot]):
		return (P.OPTIONS[slot] as Array).size() - 1
	return idx


func load_layer(raw: Image, record := true) -> String:
	if raw == null:
		return ""
	var mc_imp = _mc_importer()
	if mc_imp != null and bool(mc_imp.is_minecraft_skin(raw)):
		if record:
			begin()
			for slot: String in CACHED:
				stash(slot)
		var mc_res: Dictionary = mc_imp.apply_mc_skin_to_book_and_styles(self, raw, true)
		if not bool(mc_res.get("ok", false)):
			return ""
		ugc_styles = (mc_res.get("ugc_by_slot", {}) as Dictionary).duplicate(true) if mc_res.get("ugc_by_slot") is Dictionary else {}
		if record:
			edited = true
			commit()
		return "mc_skin"
	if raw.get_size() in [Vector2i(8, 8), Vector2i(16, 16)]:
		if not record:
			return ""
		begin()
		var face: Image = raw.duplicate()
		face.resize(16, 16, Image.INTERPOLATE_NEAREST)
		var original := P.source.get_region(P.Atlas.face_rect("head_base", "front"))
		original.resize(16, 16, Image.INTERPOLATE_NEAREST)
		if face.get_data() == original.get_data():
			import_features(face)
		else:
			(images["face"] as Image).blit_rect(face, Rect2i(0, 0, 16, 16), Vector2i.ZERO)
		edited = true
		commit()
		return "face"
	var layer := ""
	for k: String in LAYERS:
		if raw.get_size() == P.SIZES[k]:
			layer = k
	if layer.is_empty():
		return ""
	var im: Image = raw.duplicate()
	var p := im.get_size() - Vector2i(4, 1)
	if im.get_pixelv(p).to_html(false) != MARK:
		if not record:
			return ""
		if layer == "hair":
			if (images["hair"] as Image).is_invisible():
				return ""
			begin()
			overlays["hair"] = masked("hair", im, bases["hair"])
			rebuild("hair")
			edited = true
			commit()
			return "hair"
		if layer not in ["skin", "top"] or not has_legacy_layout(im):
			return ""
		begin()
		var patch := im.get_region(P.Atlas.face_rect("head_base", "front"))
		patch.resize(16, 16, Image.INTERPOLATE_NEAREST)
		import_features(patch)
		edited = true
		commit()
		return "face"
	var meta := im.get_pixelv(p + Vector2i.RIGHT)
	var tag := im.get_pixelv(p + Vector2i(3, 0))
	var pigment := im.get_pixelv(p + Vector2i(2, 0))
	var ver: int = tag.r8
	var old := ver == 1
	var strokes := tag.b8 == 128
	if ver not in [1, 2, 3, 4, 5, 6, 7, 8, VERSION]:
		return ""
	var expected_layers: Array = OLD_LAYERS if ver == 1 else (V2_LAYERS if ver == 2 else LAYERS)
	if tag.g8 != expected_layers.find(layer):
		return ""
	if tag.b8 not in [127, 128] or (strokes and (old or layer not in P.MATERIALS)):
		return ""
	var bangs_i := _map_legacy_slot("bangs", meta.r8, ver)
	var rear_i := _map_legacy_slot("rear", meta.g8, ver)
	var sides_i := rear_i if old else _map_legacy_slot("sides", meta.a8 - 1, ver)
	var locks_i: int = meta.b8
	var slot_i := _map_legacy_slot(layer, meta.r8, ver)
	if layer == "hair":
		if bangs_i >= (P.OPTIONS["bangs"] as Array).size() or rear_i >= (P.OPTIONS["rear"] as Array).size() or locks_i >= (P.OPTIONS["locks"] as Array).size():
			return ""
		if not old and (meta.a8 < 1 or sides_i >= (P.OPTIONS["sides"] as Array).size()):
			return ""
	elif layer == "skin":
		if ver >= 3 and meta.r8 >= (P.OPTIONS["ratio"] as Array).size():
			return ""
	elif layer != "face" and slot_i >= (P.OPTIONS[layer] as Array).size():
		return ""
	im.fill_rect(Rect2i(p, Vector2i(4, 1)), Color.TRANSPARENT)
	if record:
		begin()
		if layer == "hair":
			for slot: String in P.HAIR_SLOTS:
				stash(slot)
		else:
			stash(layer)
	if layer == "face":
		images["face"] = im
	elif layer == "skin":
		tone = Atlas.sanitize_non_black(pigment) if pigment.a > 0.5 else Color(P.TONES[0])
		if ver >= 3:
			settings["ratio"] = meta.r8
		images["skin"] = P.bare(tone)
		for part: String in P.BODY:
			for s in 6:
				var r := P.rect("skin", part, s)
				if old and part == "头部":
					if s == 0:
						import_features(im.get_region(r))
					continue
				if old and (part.ends_with("手") or part.ends_with("臂")):
					var shade := P.source.get_pixelv(P.Atlas.face_rect("arm_r_base", P.FACES[s]).position)
					var expected := (tone + shade - Color("fff0e3")).clamp()
					for y in range(r.position.y, r.end.y):
						for x in range(r.position.x, r.end.x):
							if im.get_pixel(x, y).to_rgba32() == expected.to_rgba32():
								im.set_pixel(x, y, tone)
				(images["skin"] as Image).blend_rect(im, r, r.position)
	else:
		if layer == "hair":
			settings["bangs"] = bangs_i
			settings["rear"] = rear_i
			settings["sides"] = sides_i
			settings["locks"] = locks_i
			dye = Atlas.sanitize_non_black(pigment) if pigment.a > 0.5 else Color(P.DYES[0])
			if old:
				for part: String in ["前发", "侧发", "后发", "头顶"]:
					var slot := P.hair_slot(part)
					if not P.enabled(part, int(settings[slot])) and not im.get_region(P.rect("hair", part)).is_invisible():
						settings[slot] = 0
		else:
			settings[layer] = slot_i
			if not strokes:
				dyes.erase(layer)
			garment_ids.erase("outfit" if layer == "top" else layer)
		var original_im: Image = null if strokes else template(layer, old)
		overlays[layer] = masked(layer, im, original_im)
		rebuild(layer)
	if record:
		edited = true
		commit()
	return layer


func import_features(front: Image) -> void:
	(images["face"] as Image).fill_rect(P.rect("face", "睁眼"), Color.TRANSPARENT)
	for y in range(8, 16):
		for x in 16:
			var c := front.get_pixel(x, y)
			if c.to_rgba32() != tone.to_rgba32() and c.to_html(false) not in ["fff0e3", "ffdbc0"]:
				(images["face"] as Image).set_pixel(x, y, Atlas.sanitize_non_black(c))


func has_legacy_layout(im: Image) -> bool:
	var n := 0
	for y in range(8, 16):
		for x in range(8, 16):
			if im.get_pixel(x, y).a > 0.5:
				n += 1
	return n >= 32


func import_file(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null or f.get_length() > 524288:
		return ""
	var buf := f.get_buffer(f.get_length())
	var mc_imp = _mc_importer()
	var decoded: Image = mc_imp.decode_png_buffer_safe(buf) if mc_imp != null else decode(buf)
	return load_layer(decoded)


func to_voxel_dict(include_inactive := false) -> Dictionary:
	var ov_b64: Dictionary = {}
	for k: String in P.MATERIALS:
		var ov_im: Image = overlays.get(k) as Image
		if ov_im != null and not ov_im.is_invisible():
			ov_b64[k] = Marshalls.raw_to_base64(ov_im.save_png_to_buffer())
	var out: Dictionary = {
		"v": VERSION,
		"settings": settings.duplicate(),
		"tone": tone.to_html(false),
		"dye": dye.to_html(false),
		"dyes": dyes.duplicate(),
		"clip_id": clip_id,
		"clip_dye": clip_dye,
		"glasses_id": glasses_id,
		"face": Marshalls.raw_to_base64((images["face"] as Image).save_png_to_buffer()),
		"skin": Marshalls.raw_to_base64((images["skin"] as Image).save_png_to_buffer()),
		"overlays": ov_b64,
	}
	if not garment_ids.is_empty():
		out["garment_ids"] = garment_ids.duplicate()
	if include_inactive and not inactive.is_empty():
		out["inactive"] = inactive.duplicate()
	return out


func from_voxel_dict(d: Dictionary, rebuild_now: bool = true) -> bool:
	if d.is_empty():
		return false
	var ver_raw: Variant = d.get("v", 0)
	if not (typeof(ver_raw) in [TYPE_INT, TYPE_FLOAT]) or not is_finite(float(ver_raw)) or float(ver_raw) != float(int(ver_raw)):
		return false
	var ver := int(ver_raw)
	if ver < 1 or ver > VERSION:
		return false
	var backup := snapshot()
	settings = P.DEFAULT.duplicate()
	var s_raw: Variant = d.get("settings", {})
	if s_raw is Dictionary:
		for k_v in (s_raw as Dictionary).keys():
			var k := String(k_v)
			if P.OPTIONS.has(k):
				var sv: Variant = (s_raw as Dictionary)[k_v]
				if typeof(sv) in [TYPE_INT, TYPE_FLOAT] and is_finite(float(sv)):
					var lim: int = (P.OPTIONS[k] as Array).size()
					settings[k] = clampi(_map_legacy_slot(k, int(sv), ver), 0, lim - 1)
	var t_hex := String(d.get("tone", P.TONES[0])).strip_edges().trim_prefix("#")
	if t_hex.length() == 6 and t_hex.is_valid_hex_number(false):
		tone = Atlas.sanitize_non_black(Color(t_hex))
	else:
		tone = Color(P.TONES[0])
	var d_hex := String(d.get("dye", P.DYES[0])).strip_edges().trim_prefix("#").to_lower()
	# Migrate old double-sRGB washed-out default apricot hex to true sRGB #F9A263
	if d_hex == "fcd1a7":
		d_hex = P.DYES[0]
	if d_hex.length() == 6 and d_hex.is_valid_hex_number(false):
		dye = Atlas.sanitize_non_black(Color(d_hex))
	else:
		dye = Color(P.DYES[0])
	dyes = {}
	var dyes_raw: Variant = d.get("dyes", {})
	if dyes_raw is Dictionary:
		for dk_v in (dyes_raw as Dictionary).keys():
			var dk := String(dk_v)
			var dv := String((dyes_raw as Dictionary)[dk_v]).strip_edges().trim_prefix("#").to_lower()
			if dk in P.MATERIALS and dv.length() == 6 and dv.is_valid_hex_number(false):
				dyes[dk] = dv
	garment_ids = {}
	var gids_raw: Variant = d.get("garment_ids", {})
	if gids_raw is Dictionary:
		for gk_v in (gids_raw as Dictionary).keys():
			var gk := String(gk_v)
			if gk in ["outfit", "bottom", "shoes", "hat", "back"]:
				var gv := String((gids_raw as Dictionary)[gk_v]).strip_edges()
				if not gv.is_empty() and gv.length() <= 48:
					garment_ids[gk] = gv
	if ver <= 8:
		var out_gid := String(garment_ids.get("outfit", ""))
		if V8_SHARED_TOP_UPGRADE.has(out_gid):
			var up_top: Array = V8_SHARED_TOP_UPGRADE[out_gid]
			if int(settings.get("top", -1)) == int(up_top[0]):
				settings["top"] = int(up_top[1])
		var hat_gid := String(garment_ids.get("hat", ""))
		if V8_SHARED_HAT_UPGRADE.has(hat_gid):
			var up_hat: Array = V8_SHARED_HAT_UPGRADE[hat_gid]
			if int(settings.get("hat", -1)) == int(up_hat[0]):
				settings["hat"] = int(up_hat[1])
	clip_id = String(d.get("clip_id", "pin_clover")).strip_edges()
	if clip_id.is_empty():
		clip_id = "pin_clover"
	var cd_hex := String(d.get("clip_dye", "")).strip_edges().trim_prefix("#").to_lower()
	clip_dye = cd_hex if (cd_hex.length() == 6 and cd_hex.is_valid_hex_number(false)) else ""
	glasses_id = String(d.get("glasses_id", "glasses_round")).strip_edges()
	if glasses_id.is_empty() or glasses_id.length() > 48:
		glasses_id = "glasses_round"
	images["skin"] = P.bare(tone)
	images["face"] = P.faces()
	var total_bytes := 0
	if d.get("face") is String and not String(d["face"]).is_empty():
		var f_b64 := String(d["face"])
		total_bytes += f_b64.length()
		if f_b64.length() > MAX_INACTIVE_ENTRY_LEN or total_bytes > MAX_VOXEL_TOTAL_BYTES:
			restore(backup)
			return false
		var f_im := decode(Marshalls.base64_to_raw(f_b64))
		if f_im != null and f_im.get_size() == P.SIZES["face"]:
			images["face"] = f_im
		else:
			restore(backup)
			return false
	if d.get("skin") is String and not String(d["skin"]).is_empty():
		var sk_b64 := String(d["skin"])
		total_bytes += sk_b64.length()
		if sk_b64.length() > MAX_INACTIVE_ENTRY_LEN or total_bytes > MAX_VOXEL_TOTAL_BYTES:
			restore(backup)
			return false
		var sk_im := decode(Marshalls.base64_to_raw(sk_b64))
		if sk_im != null and sk_im.get_size() == P.SIZES["skin"]:
			images["skin"] = sk_im
		else:
			restore(backup)
			return false
	for k: String in P.MATERIALS:
		overlays[k] = P.blank(k)
	var ov_raw: Variant = d.get("overlays", {})
	if ov_raw is Dictionary:
		for k: String in P.MATERIALS:
			var b64_v: Variant = (ov_raw as Dictionary).get(k, "")
			if b64_v is String and not String(b64_v).is_empty():
				var ov_b64 := String(b64_v)
				total_bytes += ov_b64.length()
				if ov_b64.length() > MAX_INACTIVE_ENTRY_LEN or total_bytes > MAX_VOXEL_TOTAL_BYTES:
					restore(backup)
					return false
				var o_im := decode(Marshalls.base64_to_raw(ov_b64))
				if o_im != null and o_im.get_size() == P.SIZES[k]:
					overlays[k] = masked(k, o_im)
				else:
					restore(backup)
					return false
	inactive = {}
	var inact_raw: Variant = d.get("inactive", {})
	if inact_raw is Dictionary:
		for ik_v in (inact_raw as Dictionary).keys():
			if inactive.size() >= MAX_INACTIVE:
				break
			var ik := String(ik_v)
			if not is_valid_inactive_key(ik):
				continue
			var iv: Variant = (inact_raw as Dictionary)[ik_v]
			if not (iv is String):
				continue
			var iv_s := String(iv)
			if iv_s.is_empty() or iv_s.length() > MAX_INACTIVE_ENTRY_LEN:
				continue
			if total_bytes + iv_s.length() > MAX_VOXEL_TOTAL_BYTES:
				break
			var exp_layer := inactive_key_layer(ik)
			if not P.SIZES.has(exp_layer) or not is_valid_png_b64(iv_s, P.SIZES[exp_layer]):
				continue
			total_bytes += iv_s.length()
			inactive[ik] = iv_s
	if rebuild_now:
		rebuild()
	return true
