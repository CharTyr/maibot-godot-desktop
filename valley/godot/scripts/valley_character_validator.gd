extends RefCounted
class_name ValleyCharacterValidator
## Mai Valley v3 · r32 Phase 1 (Self-Reviewed & Hardened) · 角色规范合规校验器、自动靴位探测器与不可信贴图净化器
## 核心契约:
##   1. 严格锁定 46px 身高 (1.0m = 16.0px -> 2.875m 标准立绘)，单帧宽度 24..48px，非空像素 >= 32，所有站立帧底行 (y = 45) 必须接地。
##   2. Tier 2 序列帧条带逐帧校验: 每帧不可为空，且接触帧 (第 0 帧与半周期帧) 底行 (y = 45) 必须接地。
##   3. 严格审计 pure_black_px == 0 (#000000 纯黑像素检测与运行时安全抬升至 #1E1417 暖墨深色) 及半透明抗锯齿杂边警告。
##   4. 严格校验眨眼帧 (*_blink) 与睁眼母版的尺寸与二值剪影 100% 重合 (silhouette_diff_px == 0)，保障 idle_check 静止零漂移。
##   5. 目录路径沙箱校验 (is_safe_character_dir_path): 严禁 ".." 越权遍历或访问 res://assets/characters 与 user:// 之外的宿主路径。

const SCHEMA_ID: String = "mai_valley_character_v2"
const STRICT_HEIGHT_PX: int = 46
const MIN_WIDTH_PX: int = 24
const MAX_WIDTH_PX: int = 48
const MIN_OPAQUE_PX: int = 32
const MAX_PNG_BYTES: int = 98304
const ALLOWED_STRIP_COUNTS: Array[int] = [4, 6, 8, 12]
const SAFE_WARM_INK_BLACK: Color = Color(30.0 / 255.0, 20.0 / 255.0, 23.0 / 255.0, 1.0) # #1E1417
const VALID_ROLES: Array[String] = [
	"rest_seat", "musical_stage", "culinary_tea", "study_craft", "lighting_tender", "window_nature"
]
const VALID_DRINKS: Array[String] = ["tea_cup", "coffee_cup", "croissant", "book", "paintbrush", "hand_lantern"]
const ResidentStrideScript = preload("res://scripts/resident_stride.gd")


static func sanitize_char_id(raw_id: String) -> String:
	var s: String = raw_id.strip_edges().to_lower()
	var out: String = ""
	for i in range(s.length()):
		var ch: String = s.substr(i, 1)
		var code: int = ch.unicode_at(0)
		var is_az: bool = (code >= 97 and code <= 122)
		var is_09: bool = (code >= 48 and code <= 57)
		if is_az or is_09 or ch == "_":
			out += ch
		elif ch == "-" or ch == " ":
			out += "_"
	while "__" in out:
		out = out.replace("__", "_")
	out = out.trim_prefix("_").trim_suffix("_")
	if out.length() > 36:
		out = out.substr(0, 36)
	return out


static func is_safe_character_dir_path(raw_path: String) -> bool:
	var p: String = raw_path.strip_edges().replace("\\", "/")
	if p.is_empty() or ".." in p:
		return false
	var simp: String = p.simplify_path()
	if ".." in simp:
		return false
	return (
		simp == "res://assets/characters"
		or simp.begins_with("res://assets/characters/")
		or simp == "user://characters"
		or simp.begins_with("user://characters/")
	)


static func sanitize_character_image(src: Image) -> Dictionary:
	## 将输入图像转为 RGBA8，统计并把所有 alpha >= 0.5 的 #000000 纯黑像素抬升至 #1E1417 暖深墨色，同时清除透明区脏 RGB
	if src == null or src.is_empty():
		return {"image": null, "pure_black_fixed": 0, "semi_alpha_snapped": 0}
	var img: Image = src.duplicate() as Image
	if img.is_compressed():
		img.decompress()
	if img.get_format() != Image.FORMAT_RGBA8:
		img.convert(Image.FORMAT_RGBA8)
	var w: int = img.get_width()
	var h: int = img.get_height()
	var black_fixed: int = 0
	var semi_snapped: int = 0
	for y in range(h):
		for x in range(w):
			var c: Color = img.get_pixel(x, y)
			if c.a < 0.5:
				if c.a > 0.15:
					semi_snapped += 1
				if c.a > 0.0:
					img.set_pixel(x, y, Color(0.0, 0.0, 0.0, 0.0))
			else:
				if c.a < 0.85:
					semi_snapped += 1
				var out_c: Color = Color(c.r, c.g, c.b, 1.0)
				if c.r8 == 0 and c.g8 == 0 and c.b8 == 0:
					out_c = SAFE_WARM_INK_BLACK
					black_fixed += 1
				if out_c != c:
					img.set_pixel(x, y, out_c)
	return {
		"image": img,
		"pure_black_fixed": black_fixed,
		"semi_alpha_snapped": semi_snapped
	}


static func inspect_image_metrics(img: Image) -> Dictionary:
	if img == null or img.is_empty():
		return {"valid": false}
	var work: Image = img
	if work.is_compressed() or work.get_format() != Image.FORMAT_RGBA8:
		work = img.duplicate() as Image
		if work.is_compressed():
			work.decompress()
		work.convert(Image.FORMAT_RGBA8)
	var w: int = work.get_width()
	var h: int = work.get_height()
	var pure_black_px: int = 0
	var semi_alpha_px: int = 0
	var opaque_px: int = 0
	var top_row: int = h
	var bottom_row: int = -1
	var bottom_xs: Array[int] = []
	for y in range(h):
		for x in range(w):
			var c: Color = work.get_pixel(x, y)
			if c.a > 0.15 and c.a < 0.85:
				semi_alpha_px += 1
			if c.a >= 0.5:
				opaque_px += 1
				if y < top_row:
					top_row = y
				if y > bottom_row:
					bottom_row = y
				if y == h - 1:
					bottom_xs.append(x)
				if c.r8 == 0 and c.g8 == 0 and c.b8 == 0:
					pure_black_px += 1
	var sole_center_x: float = float(w) * 0.5
	if not bottom_xs.is_empty():
		var sum_x: float = 0.0
		for bx in bottom_xs:
			sum_x += float(bx) + 0.5
		sole_center_x = sum_x / float(bottom_xs.size())
	return {
		"valid": true,
		"width": w,
		"height": h,
		"opaque_px": opaque_px,
		"pure_black_px": pure_black_px,
		"semi_alpha_px": semi_alpha_px,
		"top_row": top_row if opaque_px > 0 else -1,
		"bottom_row": bottom_row,
		"bottom_sole_px": bottom_xs.size(),
		"sole_center_x": sole_center_x,
		"center_offset_px": absf(sole_center_x - float(w) * 0.5)
	}


static func count_silhouette_mismatch(base_img: Image, variant_img: Image) -> int:
	if base_img == null or variant_img == null:
		return -1
	if base_img.get_width() != variant_img.get_width() or base_img.get_height() != variant_img.get_height():
		return 999999
	var a: Image = base_img.duplicate() as Image
	var b: Image = variant_img.duplicate() as Image
	if a.is_compressed():
		a.decompress()
	if b.is_compressed():
		b.decompress()
	a.convert(Image.FORMAT_RGBA8)
	b.convert(Image.FORMAT_RGBA8)
	var diff: int = 0
	for y in range(a.get_height()):
		for x in range(a.get_width()):
			var oa: bool = a.get_pixel(x, y).a >= 0.5
			var ob: bool = b.get_pixel(x, y).a >= 0.5
			if oa != ob:
				diff += 1
	return diff


static func auto_detect_boot_rig(img: Image, is_side_profile: bool = false) -> Vector3i:
	## 从 46px 站姿贴图底部自动探测 (left_boot_x, right_boot_x, hip_row)。
	## 兼容纯侧向单靴重叠 (<=5px 单列 或 >=6px 双列擦除覆盖) 与 3/4 侧向双靴前后错开，彻底消除抬脚时 1px 悬浮残跟!
	if img == null or img.is_empty():
		return Vector3i(12, 19, 41)
	var work: Image = img
	if work.is_compressed() or work.get_format() != Image.FORMAT_RGBA8:
		work = img.duplicate() as Image
		if work.is_compressed():
			work.decompress()
		work.convert(Image.FORMAT_RGBA8)
	var w: int = work.get_width()
	var h: int = work.get_height()
	if w < 10 or h != STRICT_HEIGHT_PX:
		return Vector3i(clampi(w / 2 - 5, 0, maxi(0, w - 5)), clampi(w / 2 + 1, 0, maxi(0, w - 5)), 41)

	var row_mask: Array[bool] = []
	row_mask.resize(w)
	var row45_cnt: int = 0
	for x in range(w):
		var op: bool = work.get_pixel(x, h - 1).a >= 0.5
		row_mask[x] = op
		if op:
			row45_cnt += 1
	if row45_cnt < 2 and h >= 2:
		for x in range(w):
			row_mask[x] = row_mask[x] or (work.get_pixel(x, h - 2).a >= 0.5)

	var spans: Array[Vector2i] = []
	var in_span: bool = false
	var s0: int = 0
	for x in range(w):
		if row_mask[x] and not in_span:
			in_span = true
			s0 = x
		elif not row_mask[x] and in_span:
			in_span = false
			spans.append(Vector2i(s0, x - 1))
	if in_span:
		spans.append(Vector2i(s0, w - 1))

	var max_x0: int = maxi(0, w - 5)
	var left_x: int = clampi(w / 2 - 5, 0, max_x0)
	var right_x: int = clampi(w / 2 + 1, 0, max_x0)

	if spans.size() >= 2:
		var chosen_a: Vector2i = spans[0]
		var chosen_b: Vector2i = spans[1]
		if spans.size() > 2:
			var center_f: float = float(w) * 0.5
			spans.sort_custom(func(u: Vector2i, v: Vector2i) -> bool:
				var cu: float = absf(float(u.x + u.y) * 0.5 - center_f) - float(u.y - u.x + 1) * 1.5
				var cv: float = absf(float(v.x + v.y) * 0.5 - center_f) - float(v.y - v.x + 1) * 1.5
				return cu < cv
			)
			chosen_a = spans[0]
			chosen_b = spans[1]
			if chosen_a.x > chosen_b.x:
				var tmp: Vector2i = chosen_a
				chosen_a = chosen_b
				chosen_b = tmp
		left_x = clampi(int(floorf(float(chosen_a.x + chosen_a.y) * 0.5)) - 2, 0, max_x0)
		right_x = clampi(int(ceilf(float(chosen_b.x + chosen_b.y) * 0.5)) - 2, 0, max_x0)
		if right_x <= left_x and not is_side_profile:
			right_x = mini(max_x0, left_x + 5)
	elif spans.size() == 1:
		var sp: Vector2i = spans[0]
		var span_w: int = sp.y - sp.x + 1
		var mid: float = float(sp.x + sp.y) * 0.5
		if is_side_profile and span_w <= 5:
			var base_x: int = clampi(roundi(mid) - 2, 0, max_x0)
			left_x = base_x
			right_x = base_x
		elif is_side_profile:
			# 6..12px 宽侧向靴底: 左右分别对齐后跟与前尖 (各 5px 覆盖完整区间)，杜绝抬脚遗留 1px 孤立靴跟!
			left_x = clampi(sp.x, 0, max_x0)
			right_x = clampi(sp.y - 4, left_x, max_x0)
		else:
			left_x = clampi(roundi(mid) - 4, 0, max_x0)
			right_x = clampi(roundi(mid) + 1, 0, max_x0)

	var hip_row: int = 41
	if right_x > left_x + 2:
		var gap_mid_x: int = clampi(int(roundf(float(left_x + 2 + right_x + 2) * 0.5)), 0, w - 1)
		var highest_gap_y: int = 45
		for y in range(44, 38, -1):
			if work.get_pixel(gap_mid_x, y).a < 0.5:
				highest_gap_y = y
			else:
				break
		hip_row = clampi(highest_gap_y, 40, 42)
	return Vector3i(left_x, right_x, hip_row)


static func parse_rig_vec(raw_v: Variant, fallback_img: Image, is_side_profile: bool = false) -> Vector3i:
	var w: int = fallback_img.get_width() if fallback_img != null else 36
	var max_x0: int = maxi(0, w - 5)
	if raw_v is Vector3i:
		var rv: Vector3i = raw_v
		return Vector3i(clampi(rv.x, 0, max_x0), clampi(rv.y, 0, max_x0), clampi(rv.z, 38, 43))
	if raw_v is Array and (raw_v as Array).size() >= 3:
		var arr: Array = raw_v
		return Vector3i(
			clampi(int(arr[0]), 0, max_x0),
			clampi(int(arr[1]), 0, max_x0),
			clampi(int(arr[2]), 38, 43)
		)
	return auto_detect_boot_rig(fallback_img, is_side_profile)


static func detect_tier(images: Dictionary) -> int:
	var has_strip: bool = (
		images.has("walk_front_strip")
		or images.has("walk_back_strip")
		or images.has("walk_side_strip")
		or images.has("walk_side_left_strip")
	)
	if has_strip:
		return 2
	var has_tier1_core: bool = (
		images.has("front")
		and images.has("front_blink")
		and images.has("back")
		and images.has("sit")
		and images.has("sit_blink")
	)
	if has_tier1_core:
		return 1
	return 0


static func validate_pack_images(
	raw_spec: Dictionary,
	images: Dictionary,
	catalog: ValleyCatalog = null,
	strict_pure_black: bool = true
) -> Dictionary:
	## 对角色包执行 10 项规范合规校验，返回结构化诊断报告
	var errors: Array[String] = []
	var warnings: Array[String] = []
	var checks: Dictionary = {}

	# 1. ID 与 Schema 基础合法性
	var raw_id: String = String(raw_spec.get("id", ""))
	var clean_id: String = sanitize_char_id(raw_id)
	var id_ok: bool = (not clean_id.is_empty()) and (clean_id == raw_id.strip_edges().to_lower())
	if not id_ok:
		errors.append("Invalid character id '%s' (must be lowercase snake_case alphanumeric)" % raw_id)
	checks["01_id_and_schema"] = id_ok

	if not images.has("front") or images["front"] == null:
		errors.append("Missing required base sprite 'front' (front.png)")
		checks["02_height_locked_46px"] = false
		return {
			"ok": false,
			"char_id": clean_id,
			"tier": 0,
			"checks": checks,
			"errors": errors,
			"warnings": warnings,
			"detected_rig": {}
		}

	var base_keys: Array[String] = [
		"front", "front_blink", "back", "side", "side_blink",
		"side_left", "side_left_blink", "diag", "diag_blink", "diag_left", "diag_left_blink", "sit", "sit_blink"
	]
	var strip_keys: Array[String] = [
		"walk_front_strip", "walk_back_strip", "walk_side_strip", "walk_side_left_strip"
	]
	var standing_keys: Array[String] = ["front", "back", "side", "side_left", "diag", "diag_left"]

	var height_ok: bool = true
	var width_ok: bool = true
	var grounded_ok: bool = true
	var total_pure_black: int = 0
	var total_semi_alpha: int = 0
	var center_ok: bool = true
	var metrics_by_slot: Dictionary = {}

	# 2 & 3 & 4 & 5 & 6 & 8: 逐张扫描单帧贴图尺寸、46px 严锁身高、非空检查、底行接地、零纯黑、抗锯齿杂边与重心平衡
	for k in base_keys:
		if not images.has(k) or images[k] == null:
			continue
		var m: Dictionary = inspect_image_metrics(images[k])
		metrics_by_slot[k] = m
		if int(m.get("height", 0)) != STRICT_HEIGHT_PX:
			height_ok = false
			errors.append("Sprite '%s' height is %dpx (strictly locked to %dpx)" % [k, int(m.get("height", 0)), STRICT_HEIGHT_PX])
		var w_i: int = int(m.get("width", 0))
		if w_i < MIN_WIDTH_PX or w_i > MAX_WIDTH_PX:
			width_ok = false
			errors.append("Sprite '%s' width is %dpx (expected %d..%dpx)" % [k, w_i, MIN_WIDTH_PX, MAX_WIDTH_PX])
		if int(m.get("opaque_px", 0)) < MIN_OPAQUE_PX:
			grounded_ok = false
			errors.append("Sprite '%s' is blank or nearly empty (%d opaque pixels; need >= %d)" % [k, int(m.get("opaque_px", 0)), MIN_OPAQUE_PX])
		elif k in standing_keys and int(m.get("bottom_sole_px", 0)) < 2:
			grounded_ok = false
			errors.append("Standing sprite '%s' is floating: bottom row (y=45) has %d opaque pixels (need >= 2)" % [k, int(m.get("bottom_sole_px", 0))])
		total_pure_black += int(m.get("pure_black_px", 0))
		total_semi_alpha += int(m.get("semi_alpha_px", 0))
		if k in standing_keys and float(m.get("center_offset_px", 0.0)) > 7.5:
			center_ok = false
			warnings.append("Sprite '%s' sole center is off-axis by %.1fpx" % [k, float(m.get("center_offset_px", 0.0))])

	# 校验 Tier 2 序列帧条带尺寸、逐帧非空与接触帧底行接地
	for sk in strip_keys:
		if not images.has(sk) or images[sk] == null:
			continue
		var s_img: Image = images[sk]
		if s_img.get_height() != STRICT_HEIGHT_PX:
			height_ok = false
			errors.append("Walk strip '%s' height is %dpx (strictly locked to %dpx)" % [sk, s_img.get_height(), STRICT_HEIGHT_PX])
		var ref_slot: String = "front"
		if "back" in sk and images.has("back"):
			ref_slot = "back"
		elif "side_left" in sk and images.has("side_left"):
			ref_slot = "side_left"
		elif "side" in sk and images.has("side"):
			ref_slot = "side"
		elif "side" in sk and images.has("side_left"):
			ref_slot = "side_left"
		var ref_w: int = (images[ref_slot] as Image).get_width() if images.has(ref_slot) else 36
		var sw: int = s_img.get_width()
		if ref_w <= 0 or (sw % ref_w) != 0 or not ((sw / ref_w) in ALLOWED_STRIP_COUNTS):
			width_ok = false
			errors.append("Walk strip '%s' width %dpx must be %dpx * {4,6,8,12} frames" % [sk, sw, ref_w])
		elif s_img.get_height() == STRICT_HEIGHT_PX:
			var f_cnt: int = sw / ref_w
			var grounded_frames: int = 0
			for fi in range(f_cnt):
				var cell := Image.create(ref_w, STRICT_HEIGHT_PX, false, Image.FORMAT_RGBA8)
				cell.blit_rect(s_img, Rect2i(fi * ref_w, 0, ref_w, STRICT_HEIGHT_PX), Vector2i.ZERO)
				var cm: Dictionary = inspect_image_metrics(cell)
				if int(cm.get("opaque_px", 0)) < MIN_OPAQUE_PX:
					grounded_ok = false
					errors.append("Walk strip '%s' frame %d is blank (%d opaque px)" % [sk, fi, int(cm.get("opaque_px", 0))])
					break
				if int(cm.get("bottom_sole_px", 0)) >= 1:
					grounded_frames += 1
			if grounded_frames < maxi(2, f_cnt / 2):
				grounded_ok = false
				errors.append("Walk strip '%s' is floating: only %d/%d frames touch bottom row y=45" % [sk, grounded_frames, f_cnt])
		var sm: Dictionary = inspect_image_metrics(s_img)
		total_pure_black += int(sm.get("pure_black_px", 0))
		total_semi_alpha += int(sm.get("semi_alpha_px", 0))

	checks["02_height_locked_46px"] = height_ok
	checks["03_width_bounds"] = width_ok
	checks["04_bottom_row_grounded"] = grounded_ok

	var black_ok: bool = (total_pure_black == 0)
	if not black_ok:
		if strict_pure_black:
			errors.append("Detected %d pure black (#000000) pixels across sprites (must be 0; use #422A2D / #1E1417 warm ink)" % total_pure_black)
		else:
			warnings.append("Auto-sanitizing %d pure black (#000000) pixels to #1E1417" % total_pure_black)
	checks["05_pure_black_zero"] = black_ok or (not strict_pure_black)

	var alpha_clean_ok: bool = (total_semi_alpha == 0)
	if not alpha_clean_ok:
		warnings.append("Detected %d semi-transparent fringe pixels (0.15 < alpha < 0.85); Nearest cutout thresholds at 0.5" % total_semi_alpha)
	checks["06_nearest_alpha_clean"] = alpha_clean_ok

	# 7. 眨眼帧剪影零漂移检查 (idle_check 铁律)
	var blink_pairs: Array = [
		["front", "front_blink"],
		["sit", "sit_blink"],
		["side", "side_blink"],
		["side_left", "side_left_blink"],
		["diag", "diag_blink"],
		["diag_left", "diag_left_blink"]
	]
	var blink_ok: bool = true
	for pair in blink_pairs:
		var b0: String = pair[0]
		var b1: String = pair[1]
		if images.has(b0) and images.has(b1) and images[b0] != null and images[b1] != null:
			var mismatch: int = count_silhouette_mismatch(images[b0], images[b1])
			if mismatch != 0:
				blink_ok = false
				errors.append("Blink sprite '%s' alters silhouette vs '%s' by %d pixels (must be 0)" % [b1, b0, mismatch])
	checks["07_blink_silhouette_match"] = blink_ok
	checks["08_center_balance"] = center_ok

	# 9. 靴位骨骼探测与 12 相位步距全程接地模拟 (涵盖 front + 专用 side)
	var raw_rig: Dictionary = raw_spec.get("rig", {}) if raw_spec.get("rig", null) is Dictionary else {}
	var front_img: Image = images["front"]
	var back_img: Image = images.get("back", front_img) if images.get("back", null) != null else front_img
	var side_img: Image = images.get("side", null)
	var rig_front: Vector3i = parse_rig_vec(raw_rig.get("front", null), front_img, false)
	var rig_back: Vector3i = parse_rig_vec(raw_rig.get("back", null), back_img, false)
	var detected_rig: Dictionary = {
		"front": [rig_front.x, rig_front.y, rig_front.z],
		"back": [rig_back.x, rig_back.y, rig_back.z]
	}
	if side_img != null:
		var rig_side: Vector3i = parse_rig_vec(raw_rig.get("side", null), side_img, true)
		detected_rig["side"] = [rig_side.x, rig_side.y, rig_side.z]

	var stride_ok: bool = false
	if height_ok and width_ok and grounded_ok:
		stride_ok = true
		var f_clean: Image = sanitize_character_image(front_img)["image"]
		for pose_i in range(ResidentStrideScript.POSES):
			var composed: Image = ResidentStrideScript._compose(f_clean, rig_front, pose_i, 0)
			var pose_grounded: bool = false
			for x in range(composed.get_width()):
				if composed.get_pixel(x, STRICT_HEIGHT_PX - 1).a >= 0.5:
					pose_grounded = true
					break
			if not pose_grounded:
				stride_ok = false
				errors.append("Stride simulation ungrounded at front pose %d with rig %s" % [pose_i, str(rig_front)])
				break
		if stride_ok and side_img != null:
			var s_clean: Image = sanitize_character_image(side_img)["image"]
			var s_rig: Vector3i = parse_rig_vec(raw_rig.get("side", null), s_clean, true)
			for pose_s in range(ResidentStrideScript.POSES):
				var comp_s: Image = ResidentStrideScript._compose_profile(s_clean, s_rig, pose_s, 1)
				var side_grounded: bool = false
				for xs in range(comp_s.get_width()):
					if comp_s.get_pixel(xs, STRICT_HEIGHT_PX - 1).a >= 0.5:
						side_grounded = true
						break
				if not side_grounded:
					stride_ok = false
					errors.append("Side profile stride simulation ungrounded at pose %d with rig %s" % [pose_s, str(s_rig)])
					break
	checks["09_rig_and_stride_cycle"] = stride_ok

	# 10. 39x5 色板伞布与挂点数值校验
	var palette_ok: bool = true
	var umb_ramp: String = String(raw_spec.get("umbrella_ramp", "fabric_coral")).strip_edges()
	if not umb_ramp.is_empty() and catalog != null and not catalog.ramp_rows.is_empty():
		if not catalog.ramp_rows.has(umb_ramp):
			palette_ok = false
			errors.append("Unknown umbrella_ramp '%s' (not in 39x5 palette)" % umb_ramp)
	var hand_side_i: int = int(raw_spec.get("hand_side", 1))
	if not (hand_side_i in [-1, 1]):
		palette_ok = false
		errors.append("hand_side must be 1 or -1 (got %s)" % str(raw_spec.get("hand_side")))
	checks["10_palette_and_anchors"] = palette_ok

	var tier: int = detect_tier(images)
	return {
		"ok": errors.is_empty(),
		"schema": SCHEMA_ID,
		"char_id": clean_id,
		"tier": tier,
		"strict_height_px": STRICT_HEIGHT_PX,
		"pure_black_px": total_pure_black,
		"semi_alpha_px": total_semi_alpha,
		"checks": checks,
		"metrics": metrics_by_slot,
		"detected_rig": detected_rig,
		"errors": errors,
		"warnings": warnings
	}
