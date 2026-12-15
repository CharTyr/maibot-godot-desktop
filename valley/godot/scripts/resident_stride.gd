extends RefCounted
## Pixel gait for 46-row residents (built-in & UGC custom OCs). All coordinates
## below are in source texels. The actor anchor, shadow and collision body stay grounded.
## (left boot x, right boot x, first movable row), front then back (optional 3rd/4th: side_right, side_left).
const DEFAULT_RIG := {
	"asya": [Vector3i(13, 20, 40), Vector3i(13, 20, 40)],
	"clover": [Vector3i(11, 18, 41), Vector3i(10, 17, 42)],
	"marina": [Vector3i(12, 19, 40), Vector3i(12, 19, 40)],
	"whale": [Vector3i(15, 22, 42), Vector3i(12, 18, 42)]
}
const STEP_M := 0.77
const POSES := 12
# Contact, weight transfer, passing leg, heel down. Half a cycle per side.
const LIFT := [0, 1, 2, 3, 2, 1]
const PRESS := [1, 1, 0, 0, 0, 1]
const REACH := [-5, -4, -2, 0, 2, 4, 5, 4, 2, 0, -2, -4]

static var _shared_rigs: Dictionary = DEFAULT_RIG.duplicate(true)

var RIG: Dictionary = _shared_rigs
var has_dedicated_side: bool = false
var has_dedicated_diag: bool = false

var _frames: Dictionary = {}
var _strip_frames: Dictionary = {}
var _sources: Dictionary = {}
var _auto_rigs: Dictionary = {}
var _distance := 0.0
var _side := 0
var _diag := 0
var _back := false
var _active := false


static func register_character_rig(
	id: String,
	front_rig: Vector3i,
	back_rig: Vector3i,
	side_right_rig: Vector3i = Vector3i(-1, -1, -1),
	side_left_rig: Vector3i = Vector3i(-1, -1, -1),
	diag_right_rig: Vector3i = Vector3i(-1, -1, -1),
	diag_left_rig: Vector3i = Vector3i(-1, -1, -1)
) -> void:
	var clean_id: String = id.strip_edges().to_lower()
	if clean_id.is_empty():
		return
	var sr: Vector3i = side_right_rig if side_right_rig.z > 0 else front_rig
	var sl: Vector3i = side_left_rig if side_left_rig.z > 0 else sr
	var dr: Vector3i = diag_right_rig if diag_right_rig.z > 0 else front_rig
	var dl: Vector3i = diag_left_rig if diag_left_rig.z > 0 else dr
	_shared_rigs[clean_id] = [front_rig, back_rig, sr, sl, dr, dl]


static func unregister_character_rig(id: String) -> void:
	var clean_id: String = id.strip_edges().to_lower()
	if DEFAULT_RIG.has(clean_id):
		_shared_rigs[clean_id] = (DEFAULT_RIG[clean_id] as Array).duplicate()
	else:
		_shared_rigs.erase(clean_id)


func clear_cache() -> void:
	_frames.clear()
	_strip_frames.clear()
	_sources.clear()
	_auto_rigs.clear()


func reset() -> void:
	_distance = 0.0
	_side = 0
	_diag = 0
	_back = false
	_active = false


func advance(delta_xz: Vector2, yaw: float) -> void:
	_active = delta_xz.length_squared() > 0.000001
	if not _active:
		return
	var view := delta_xz.normalized().rotated(yaw)
	_distance = fposmod(_distance + delta_xz.length(), 2.0 * STEP_M)
	# Hysteresis prevents front/back flicker close to diagonal directions.
	if view.y < -0.58:
		_back = true
	elif view.y > -0.35:
		_back = false
	var side_enter: float = 0.78 if has_dedicated_diag else 0.63
	var side_exit: float = 0.62 if has_dedicated_diag else 0.42
	# Horizontal direction reversal immediately clears opposite-sign hysteresis to eliminate moonwalking.
	if (view.x > 0.08 and _side < 0) or (view.x < -0.08 and _side > 0):
		_side = 0
	if (view.x > 0.08 and _diag < 0) or (view.x < -0.08 and _diag > 0):
		_diag = 0
	if absf(view.x) > side_enter:
		_side = 1 if view.x > 0.0 else -1
	elif absf(view.x) < side_exit:
		_side = 0
	if has_dedicated_diag and _side == 0 and not _back:
		if absf(view.x) > 0.30 and view.y >= -0.35:
			_diag = 1 if view.x > 0.0 else -1
		elif absf(view.x) < 0.18:
			_diag = 0
	else:
		_diag = 0


func side_dir() -> int:
	return _side


func diag_dir() -> int:
	return _diag


func is_active() -> bool:
	return _active


# Lead sideways by one texel only when front/back art is substituting for side view.
# Dedicated side sprites already encode profile posture, so lateral offset turns off.
func weight_offset() -> float:
	if not _active:
		return 0.0
	if _side != 0:
		return 0.0 if has_dedicated_side else float(_side) / 16.0
	if _diag != 0 and has_dedicated_diag:
		return sin(_distance * PI / STEP_M) * 0.025
	return sin(_distance * PI / STEP_M) * 0.045


func pose_index() -> int:
	return roundi(_distance * POSES / (2.0 * STEP_M)) % POSES


func _extract_rgba_image(source: Texture2D) -> Image:
	if _sources.has(source):
		return _sources[source]
	var image := source.get_image()
	if image == null or (image.is_compressed() and image.decompress() != OK):
		return null
	image.convert(Image.FORMAT_RGBA8)
	_sources[source] = image
	return image


func _auto_rig_from_image(src: Image, profile_mode: bool) -> Vector3i:
	var key := Vector2i(src.get_instance_id() & 0x7fffffff, int(profile_mode))
	if _auto_rigs.has(key):
		return _auto_rigs[key]
	var w: int = src.get_width()
	var h: int = src.get_height()
	var max_x0: int = maxi(0, w - 5)
	var spans: Array[Vector2i] = []
	var in_span: bool = false
	var s0: int = 0
	for x in range(w):
		var op: bool = src.get_pixel(x, h - 1).a >= 0.5
		if op and not in_span:
			in_span = true
			s0 = x
		elif not op and in_span:
			in_span = false
			spans.append(Vector2i(s0, x - 1))
	if in_span:
		spans.append(Vector2i(s0, w - 1))
	var lx: int = clampi(w / 2 - 4, 0, max_x0)
	var rx: int = clampi(w / 2 + 1, 0, max_x0)
	if spans.size() >= 2:
		lx = clampi(int(floorf(float(spans[0].x + spans[0].y) * 0.5)) - 2, 0, max_x0)
		rx = clampi(int(ceilf(float(spans[1].x + spans[1].y) * 0.5)) - 2, 0, max_x0)
	elif spans.size() == 1:
		var sp: Vector2i = spans[0]
		var mid: int = roundi(float(sp.x + sp.y) * 0.5)
		if profile_mode and (sp.y - sp.x + 1) <= 5:
			lx = clampi(mid - 2, 0, max_x0)
			rx = lx
		elif profile_mode:
			lx = clampi(sp.x, 0, max_x0)
			rx = clampi(sp.y - 4, lx, max_x0)
		else:
			lx = clampi(mid - 4, 0, max_x0)
			rx = clampi(mid + 1, 0, max_x0)
	var detected := Vector3i(lx, rx, 41)
	_auto_rigs[key] = detected
	return detected


func frame_from_strip(strip_source: Texture2D, base_standing: Texture2D, frame_count: int) -> Texture2D:
	if not _active or strip_source == null or frame_count <= 0 or strip_source.get_height() != 46:
		return base_standing
	var idx: int = int(floorf(float(pose_index()) * float(frame_count) / float(POSES))) % frame_count
	var key := Vector2i(strip_source.get_instance_id() & 0x7fffffff, idx)
	if _strip_frames.has(key):
		return _strip_frames[key]
	var strip_img := _extract_rgba_image(strip_source)
	if strip_img == null:
		return base_standing
	var fw: int = strip_img.get_width() / frame_count
	if fw < 16:
		return base_standing
	var sub := Image.create(fw, 46, false, Image.FORMAT_RGBA8)
	sub.blit_rect(strip_img, Rect2i(idx * fw, 0, fw, 46), Vector2i.ZERO)
	var tex := ImageTexture.create_from_image(sub)
	_strip_frames[key] = tex
	return tex


func frame(id: String, source: Texture2D, using_dedicated_side: bool = false, using_dedicated_diag: bool = false) -> Texture2D:
	if not _active or source == null or source.get_height() != 46:
		return source
	var pose := pose_index()
	var mode_tag: int = (_diag * 3) if using_dedicated_diag else ((_side * 2) if using_dedicated_side else _side)
	var key := Vector3i(source.get_instance_id() & 0x7fffffff, mode_tag, pose)
	if _frames.has(key):
		return _frames[key]
	var src: Image = _extract_rgba_image(source)
	if src == null:
		return source
	var rig: Vector3i
	if RIG.has(id):
		var arr: Array = RIG[id]
		if using_dedicated_diag and _diag != 0 and arr.size() >= 6:
			rig = arr[4] if _diag > 0 else arr[5]
		elif using_dedicated_side and _side != 0 and arr.size() >= 4:
			rig = arr[2] if _side > 0 else arr[3]
		else:
			rig = arr[int(_back)]
	else:
		rig = _auto_rig_from_image(src, using_dedicated_side and _side != 0)
		RIG[id] = [rig, rig, rig, rig, rig, rig]
	if maxi(rig.x, rig.y) + 5 > src.get_width():
		rig = _auto_rig_from_image(src, using_dedicated_side and _side != 0)
		if maxi(rig.x, rig.y) + 5 > src.get_width():
			return source
	var result: Image
	if using_dedicated_diag and _diag != 0:
		result = _compose(src, rig, pose, 0)
	elif using_dedicated_side and _side != 0:
		result = _compose_profile(src, rig, pose, _side)
	else:
		result = _compose(src, rig, pose, _side)
	var texture := ImageTexture.create_from_image(result)
	_frames[key] = texture
	return texture


static func _erase_boot_overhangs(src: Image, out: Image, rig: Vector3i, hip: int) -> void:
	## Clear 1px heel/toe overhang on 6px-wide boots without touching detached coat tails.
	var w: int = src.get_width()
	var lx_ext: int = rig.x - 1
	if lx_ext >= 0 and (src.get_pixel(lx_ext, 45).a >= 0.5 or src.get_pixel(lx_ext, 44).a >= 0.5):
		if lx_ext == 0 or src.get_pixel(lx_ext - 1, 44).a < 0.5:
			out.fill_rect(Rect2i(lx_ext, hip, 1, 46 - hip), Color.TRANSPARENT)
	var mid_ext: int = rig.x + 5
	if mid_ext < rig.y and mid_ext < w and (src.get_pixel(mid_ext, 45).a >= 0.5 or src.get_pixel(mid_ext, 44).a >= 0.5):
		out.fill_rect(Rect2i(mid_ext, hip, 1, 46 - hip), Color.TRANSPARENT)
	var rx_ext: int = rig.y + 5
	if rx_ext < w and (src.get_pixel(rx_ext, 45).a >= 0.5 or src.get_pixel(rx_ext, 44).a >= 0.5):
		if rx_ext + 1 >= w or src.get_pixel(rx_ext + 1, 44).a < 0.5:
			out.fill_rect(Rect2i(rx_ext, hip, 1, 46 - hip), Color.TRANSPARENT)


static func _compose(src: Image, rig: Vector3i, pose: int, side: int) -> Image:
	var out := Image.create(src.get_width(), 46, false, Image.FORMAT_RGBA8)
	var press: int = PRESS[pose % 6]
	# Translate the body as a single rigid pixel layer, preserving eyes and hair.
	out.blit_rect(src, Rect2i(0, 0, src.get_width(), 46 - press), Vector2i(0, press))
	var hip := rig.z + press
	var swing := 0 if pose < 6 else 1
	for x0 in [rig.x, rig.y]:
		out.fill_rect(Rect2i(x0, hip, 5, 46 - hip), Color.TRANSPARENT)
	_erase_boot_overhangs(src, out, rig, hip)
	# Render the raised boot first so the supporting foot always owns the ground.
	for leg in [swing, 1 - swing]:
		var x0: int = rig[leg]
		var lift: int = LIFT[pose % 6] if leg == swing else 0
		lift = mini(lift, 46 - hip - 2)
		var sign_x := -1 if leg == 0 else 1
		var dx := sign_x if lift >= 2 else 0
		var origin := x0
		if side != 0:
			# A shared track avoids collapsing both boots at alternate contacts.
			origin = roundi((rig.x + rig.y) * 0.5 + sign_x * 0.5) - side
			dx = REACH[(pose + 6 * leg) % POSES] * side
		var bottom := 45 - lift
		for y in range(hip, bottom + 1):
			var t := float(y - hip + 1) / float(bottom - hip + 1)
			var sx := origin + roundi(dx * (1.0 - (1.0 - t) * (1.0 - t)))
			var sy := 45 - mini(bottom - y, 45 - rig.z)
			if side != 0 and leg == swing:
				for bx in range(5):
					var dst_x: int = sx + bx
					if dst_x < 0 or dst_x >= out.get_width():
						continue
					var sc: Color = src.get_pixel(x0 + bx, sy)
					if sc.a >= 0.5:
						var dc: Color = sc.darkened(0.22)
						if dc.r8 == 0 and dc.g8 == 0 and dc.b8 == 0:
							dc = Color(30.0 / 255.0, 20.0 / 255.0, 23.0 / 255.0, sc.a)
						out.set_pixel(dst_x, y, dc)
			else:
				out.blend_rect(src, Rect2i(x0, sy, 5, 1), Vector2i(sx, y))
	return out


static func _compose_profile(src: Image, rig: Vector3i, pose: int, side: int) -> Image:
	## Dedicated lateral sprite gait: clears both single-boot and 3/4 staggered two-boot spans,
	## and darkens only opaque swing-boot texels without tinting coat hems or tails behind the leg.
	var w: int = src.get_width()
	var out := Image.create(w, 46, false, Image.FORMAT_RGBA8)
	var press: int = PRESS[pose % 6]
	out.blit_rect(src, Rect2i(0, 0, w, 46 - press), Vector2i(0, press))
	var hip: int = clampi(rig.z + press, 38, 44)
	for x0 in [rig.x, rig.y]:
		var cx0: int = clampi(x0, 0, maxi(0, w - 1))
		var cw: int = mini(5, w - cx0)
		if cw > 0:
			out.fill_rect(Rect2i(cx0, hip, cw, 46 - hip), Color.TRANSPARENT)
	_erase_boot_overhangs(src, out, rig, hip)

	var swing: int = 0 if pose < 6 else 1
	var track_center: int = clampi(roundi(float(rig.x + rig.y) * 0.5), 2, maxi(2, w - 7))
	for leg in [swing, 1 - swing]:
		var src_x0: int = rig.x if leg == 0 else rig.y
		var lift: int = LIFT[pose % 6] if leg == swing else 0
		lift = mini(lift, 46 - hip - 2)
		var dx: int = REACH[(pose + 6 * leg) % POSES] * side
		var bottom: int = 45 - lift
		for y in range(hip, bottom + 1):
			var t: float = float(y - hip + 1) / float(bottom - hip + 1)
			var sx: int = clampi(track_center + roundi(dx * (1.0 - (1.0 - t) * (1.0 - t))), 0, maxi(0, w - 5))
			var sy: int = 45 - mini(bottom - y, 45 - rig.z)
			if leg == swing:
				for bx in range(5):
					var dst_x: int = sx + bx
					if dst_x < 0 or dst_x >= w:
						continue
					var sc: Color = src.get_pixel(src_x0 + bx, sy)
					if sc.a >= 0.5:
						var dc: Color = sc.darkened(0.20)
						if dc.r8 == 0 and dc.g8 == 0 and dc.b8 == 0:
							dc = Color(30.0 / 255.0, 20.0 / 255.0, 23.0 / 255.0, sc.a)
						out.set_pixel(dst_x, y, dc)
			else:
				out.blend_rect(src, Rect2i(src_x0, sy, 5, 1), Vector2i(sx, y))
	return out
