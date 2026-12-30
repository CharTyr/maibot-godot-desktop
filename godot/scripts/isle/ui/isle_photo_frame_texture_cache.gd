extends RefCounted
class_name IslePhotoFrameTextureCache
## Bounded Polaroid 3D Photo Frame Texture & StandardMaterial3D Cache (G4):
##   - Loads local Polaroid PNG (`photo_file`) and downscales to 128x80 RGBA8
##   - Clamps every RGB channel floor >= (35, 25, 24) (0.137, 0.098, 0.094) so pure_black_px == 0
##   - Strict LRU cache capped at 12 ImageTextures (< 0.5 MB VRAM)
##   - Builds/updates StandardMaterial3D (ZERO SubViewport, ZERO instance uniform, gl_compatibility safe)
##   - Provides a warm creamy fallback ImageTexture when the PNG is missing (Web, guest://, deleted file)

const DEFAULT_PHOTOS_DIR := "user://isles/photos"
const USER_SCHEME_PATH := "user://"
const GUEST_SCHEME_PATH := "guest://"

const FRAME_W: int = 128
const FRAME_H: int = 80
const MAX_CACHE_ENTRIES: int = 12

# M1 pure_black_floor channel clamps: (35, 25, 24) == (0.137, 0.098, 0.094)
const MIN_R8: int = 35
const MIN_G8: int = 25
const MIN_B8: int = 24

static var _shared_instance: IslePhotoFrameTextureCache = null

var photos_dir_override: String = ""

var _tex_cache: Dictionary = {} # cache_key -> ImageTexture
var _mat_cache: Dictionary = {} # cache_key -> StandardMaterial3D
var _lru: Array[String] = [] # oldest at index 0, newest at end
var _fallback_tex: ImageTexture = null
var _fallback_mat: StandardMaterial3D = null


static func get_shared() -> IslePhotoFrameTextureCache:
	if _shared_instance == null:
		_shared_instance = IslePhotoFrameTextureCache.new()
	return _shared_instance


static func clear_shared() -> void:
	if _shared_instance != null:
		_shared_instance.clear()
		_shared_instance = null


func clear() -> void:
	_tex_cache.clear()
	_mat_cache.clear()
	_lru.clear()
	_fallback_tex = null
	_fallback_mat = null


func get_cache_size() -> int:
	return _tex_cache.size()


func get_vram_estimate_bytes() -> int:
	var count: int = _tex_cache.size() + (1 if _fallback_tex != null else 0)
	return count * FRAME_W * FRAME_H * 4


func evict(photo_file: String) -> void:
	var key := _normalize_cache_key(photo_file)
	if key.is_empty():
		return
	_tex_cache.erase(key)
	_mat_cache.erase(key)
	_lru.erase(key)


func _resolve_photos_dir() -> String:
	var ov := photos_dir_override.strip_edges()
	if not ov.is_empty():
		return ProjectSettings.globalize_path(ov)
	return ProjectSettings.globalize_path(DEFAULT_PHOTOS_DIR)


func _normalize_cache_key(photo_file: String) -> String:
	var clean := photo_file.strip_edges()
	if clean.is_empty():
		return ""
	if clean.begins_with(GUEST_SCHEME_PATH) or clean.contains(".."):
		return ""
	return clean


func resolve_photo_path(photo_file: String) -> String:
	var clean := _normalize_cache_key(photo_file)
	if clean.is_empty():
		return ""
	var abs_p := ""
	if clean.begins_with(USER_SCHEME_PATH):
		abs_p = ProjectSettings.globalize_path(clean)
	elif clean.is_absolute_path():
		abs_p = clean
	else:
		abs_p = _resolve_photos_dir().path_join(clean.get_file())
	if abs_p.is_empty() or not abs_p.to_lower().ends_with(".png"):
		return ""
	if FileAccess.file_exists(abs_p):
		return abs_p
	# Fallback lookup by basename inside the active photos dir (handles moved profiles or override dirs)
	var by_name := _resolve_photos_dir().path_join(clean.get_file())
	if not by_name.is_empty() and FileAccess.file_exists(by_name):
		return by_name
	return ""


static func sanitize_and_downscale(src_img: Image, out_w: int = FRAME_W, out_h: int = FRAME_H) -> Image:
	## Aspect-crops, resizes to 128x80 RGBA8, and enforces M1 RGB channel floor >= (35, 25, 24).
	if src_img == null or src_img.is_empty():
		return build_fallback_image(out_w, out_h)
	var tw := maxi(1, out_w)
	var th := maxi(1, out_h)
	var work := src_img.duplicate() as Image
	if work.get_format() != Image.FORMAT_RGBA8:
		work.convert(Image.FORMAT_RGBA8)
	var sw := work.get_width()
	var sh := work.get_height()
	if sw > 1 and sh > 1:
		var src_aspect := float(sw) / float(sh)
		var dst_aspect := float(tw) / float(th)
		if absf(src_aspect - dst_aspect) > 0.02:
			if src_aspect > dst_aspect:
				var cw := clampi(int(roundf(float(sh) * dst_aspect)), 1, sw)
				var cx := maxi(0, (sw - cw) / 2)
				work = work.get_region(Rect2i(cx, 0, cw, sh))
			else:
				var ch := clampi(int(roundf(float(sw) / dst_aspect)), 1, sh)
				var cy := maxi(0, (sh - ch) / 2)
				work = work.get_region(Rect2i(0, cy, sw, ch))
	var interp := Image.INTERPOLATE_LANCZOS if (work.get_width() > tw or work.get_height() > th) else Image.INTERPOLATE_NEAREST
	if work.get_width() != tw or work.get_height() != th:
		work.resize(tw, th, interp)
	if work.get_format() != Image.FORMAT_RGBA8:
		work.convert(Image.FORMAT_RGBA8)

	var raw: PackedByteArray = work.get_data()
	var total := tw * th * 4
	var bi := 0
	while bi < total:
		if raw[bi] < MIN_R8:
			raw[bi] = MIN_R8
		if raw[bi + 1] < MIN_G8:
			raw[bi + 1] = MIN_G8
		if raw[bi + 2] < MIN_B8:
			raw[bi + 2] = MIN_B8
		raw[bi + 3] = 255
		bi += 4
	return Image.create_from_data(tw, th, false, Image.FORMAT_RGBA8, raw)


static func build_fallback_image(out_w: int = FRAME_W, out_h: int = FRAME_H) -> Image:
	## Warm creamy Polaroid illustration fallback when local PNG is absent (Web / guest:// / missing).
	var tw := maxi(8, out_w)
	var th := maxi(8, out_h)
	var raw := PackedByteArray()
	raw.resize(tw * th * 4)

	# Warm cream sky (#F5EDDC), soft meadow horizon (#C4D6B8), linen frame mat (#E4D8C0), warm sun (#EBC372)
	var sun_cx := float(tw) * 0.72
	var sun_cy := float(th) * 0.32
	var sun_r2 := pow(float(mini(tw, th)) * 0.14, 2.0)
	var horizon_y := int(roundf(float(th) * 0.64))

	for y in range(th):
		var row_off := y * tw * 4
		for x in range(tw):
			var r8 := 245
			var g8 := 237
			var b8 := 220
			var is_border := x < 3 or y < 3 or x >= tw - 3 or y >= th - 3
			if is_border:
				r8 = 228
				g8 = 216
				b8 = 192
			elif y >= horizon_y:
				# Rolling gentle meadow hills
				var wave := sin(float(x) * 0.085) * 3.2
				if float(y) >= float(horizon_y) + wave:
					r8 = 196
					g8 = 214
					b8 = 184
				else:
					r8 = 232
					g8 = 225
					b8 = 204
			else:
				var dx := float(x) - sun_cx
				var dy := float(y) - sun_cy
				if dx * dx + dy * dy <= sun_r2:
					r8 = 235
					g8 = 195
					b8 = 114
				elif y > horizon_y - 12:
					# Warm peach mist near horizon
					r8 = 244
					g8 = 226
					b8 = 202
			var bi := row_off + x * 4
			raw[bi] = maxi(r8, MIN_R8)
			raw[bi + 1] = maxi(g8, MIN_G8)
			raw[bi + 2] = maxi(b8, MIN_B8)
			raw[bi + 3] = 255
	return Image.create_from_data(tw, th, false, Image.FORMAT_RGBA8, raw)


func get_fallback_texture() -> ImageTexture:
	if _fallback_tex == null:
		_fallback_tex = ImageTexture.create_from_image(build_fallback_image(FRAME_W, FRAME_H))
	return _fallback_tex


func get_fallback_material() -> StandardMaterial3D:
	if _fallback_mat == null:
		_fallback_mat = build_frame_material(get_fallback_texture())
	return _fallback_mat


static func build_frame_material(tex: Texture2D) -> StandardMaterial3D:
	## Dual-backend (Forward+ / gl_compatibility) StandardMaterial3D (0 SubViewports, 0 instance uniforms).
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = tex
	mat.albedo_color = Color("#FAF6EC")
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	mat.roughness = 0.88
	mat.metallic = 0.0
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	mat.cull_mode = BaseMaterial3D.CULL_BACK
	mat.emission_enabled = false
	return mat


func _touch_lru(key: String) -> void:
	var idx := _lru.find(key)
	if idx >= 0 and idx != _lru.size() - 1:
		_lru.remove_at(idx)
		_lru.append(key)


func _put_lru(key: String, tex: ImageTexture) -> ImageTexture:
	if _tex_cache.has(key):
		_tex_cache[key] = tex
		if _mat_cache.has(key):
			var ex_mat: StandardMaterial3D = _mat_cache[key] as StandardMaterial3D
			if ex_mat != null:
				ex_mat.albedo_texture = tex
		_touch_lru(key)
		return tex
	while _lru.size() >= MAX_CACHE_ENTRIES:
		var evict_k: String = _lru[0]
		_lru.remove_at(0)
		_tex_cache.erase(evict_k)
		_mat_cache.erase(evict_k)
	_tex_cache[key] = tex
	_lru.append(key)
	return tex


func get_texture(photo_file: String) -> ImageTexture:
	var key := _normalize_cache_key(photo_file)
	if key.is_empty():
		return get_fallback_texture()
	if _tex_cache.has(key):
		_touch_lru(key)
		return _tex_cache[key] as ImageTexture
	var abs_p := resolve_photo_path(key)
	if abs_p.is_empty():
		return get_fallback_texture()
	var img := Image.new()
	if img.load(abs_p) != OK or img.is_empty():
		return get_fallback_texture()
	var downscaled := sanitize_and_downscale(img, FRAME_W, FRAME_H)
	var tex := ImageTexture.create_from_image(downscaled)
	return _put_lru(key, tex)


func get_material(photo_file: String) -> StandardMaterial3D:
	var key := _normalize_cache_key(photo_file)
	if key.is_empty():
		return get_fallback_material()
	if _mat_cache.has(key):
		_touch_lru(key)
		return _mat_cache[key] as StandardMaterial3D
	var tex := get_texture(key)
	if tex == _fallback_tex or not _tex_cache.has(key):
		return get_fallback_material()
	var mat := build_frame_material(tex)
	_mat_cache[key] = mat
	return mat


func update_material(mat: StandardMaterial3D, photo_file: String) -> StandardMaterial3D:
	## Updates an existing StandardMaterial3D in-place with the cached 128x80 Polaroid texture.
	var target := mat if mat != null else build_frame_material(get_fallback_texture())
	target.albedo_texture = get_texture(photo_file)
	target.albedo_color = Color("#FAF6EC")
	target.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	return target


func apply_to_frame_node(frame_root: Node3D, meta: Dictionary) -> bool:
	## Applies cached Polaroid StandardMaterial3D onto the named "PhotoQuad" MeshInstance3D child.
	if frame_root == null or not is_instance_valid(frame_root):
		return false
	var quad_n: Node = frame_root.find_child("PhotoQuad", true, false)
	if not (quad_n is MeshInstance3D):
		return false
	var photo_file := String(meta.get("photo_file", ""))
	(quad_n as MeshInstance3D).material_override = get_material(photo_file)
	return true
