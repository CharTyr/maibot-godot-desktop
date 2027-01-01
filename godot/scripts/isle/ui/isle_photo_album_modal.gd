extends Control
class_name IslePhotoAlbumModal
## Cozy Millennium Polaroid Corkboard Photo Album (`海岛相册`):
##   - Scans `user://isles/photos/` (`photo_*.png`), newest-first
##   - Paginated tilted/pinned Polaroid cards on a warm natural corkboard bed
##     (3x2 desktop 1320x828, 2x2 mid 800x500, 2x1 compact 540x360) with `IsleMillenniumTheme.draw_pagination_bar()`
##   - Click any Polaroid to open the Full-Frame Lightbox with Stage 8's circular postal date stamp,
##     Prev/Next navigation, Export, and Delete Photo button
##   - GPU sharp-bilinear 2D shader aspect-crop/scale (zero CPU Image.resize in _draw),
##     bounded 16-entry ImageTexture LRU cleared on close (0 bytes retained when closed),
##     and WorkerThreadPool async PNG decoding off the main draw path.

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")

signal closed()
signal photo_deleted(photo_path: String)
signal photo_exported(export_path: String, ok: bool)
signal photo_frame_requested(frame_item: Dictionary)

const DEFAULT_PHOTOS_DIR := "user://isles/photos"
const FRAME_ITEM_TABLETOP := "furn_keepsake_photo_frame"
const FRAME_ITEM_WALL := "furn_keepsake_wall_frame"
const MAX_TEX_CACHE: int = 16
const CARD_TILTS_DEG: Array[float] = [-1.8, 1.5, -1.2, 1.7, -1.5, 1.3]
const PIN_COLORS: Array[Color] = [
	Color("#F08A5D"),
	Color("#8FD6A0"),
	Color("#E6B84C"),
	Color("#78C4E4"),
	Color("#F499B2"),
	Color("#D98258"),
]

const PHOTO_SHARP_BILINEAR_SHADER := """
shader_type canvas_item;
varying vec4 v_modulate;

void vertex() {
	v_modulate = COLOR;
}

void fragment() {
	vec2 tex_size = 1.0 / max(TEXTURE_PIXEL_SIZE, vec2(1e-6));
	vec2 texel = UV * tex_size;
	vec2 fw = max(fwidth(texel), vec2(1e-4));
	vec2 seam = floor(texel + vec2(0.5));
	vec2 offset = clamp((texel - seam) / fw, vec2(-0.5), vec2(0.5));
	vec2 sharp_uv = (seam + offset) * TEXTURE_PIXEL_SIZE;
	float down_mix = smoothstep(0.9, 1.25, max(fw.x, fw.y));
	vec2 final_uv = mix(sharp_uv, UV, down_mix);
	final_uv = clamp(final_uv, TEXTURE_PIXEL_SIZE * 0.5, vec2(1.0) - TEXTURE_PIXEL_SIZE * 0.5);
	COLOR = texture(TEXTURE, final_uv) * v_modulate;
}
"""

var _photo_shader_mat: ShaderMaterial = null


class _DecodeMailbox extends RefCounted:
	var mutex: Mutex = Mutex.new()
	var ready: Array[Dictionary] = []
	var cancelled: bool = false


var is_open: bool = false
var photos_dir_override: String = ""

var _photos: Array[Dictionary] = [] # [{path, filename, unix_ts, usec, date_short, date_full, stamp_code, pixel_w, pixel_h}]
var _tex_cache: Dictionary = {} # path -> ImageTexture (bounded MAX_TEX_CACHE LRU, cleared on close)
var _tex_lru: Array[String] = [] # oldest at 0, newest at end
var _aspect_cache: Dictionary = {} # path -> float (parsed from sidecar or 24-byte PNG IHDR)
var _failed_paths: Dictionary = {} # path -> true (prevent retrying unreadable files)
var _decode_inflight: Dictionary = {} # path -> true
var _web_decode_queue: Array[String] = [] # Single-threaded Web WASM 1-per-frame decode queue
var force_web_sliced_decode_for_test: bool = false
var _pending_task_ids: Array[int] = []
var _decode_mailbox: _DecodeMailbox = _DecodeMailbox.new()
var _decode_epoch: int = 0

var _page: int = 0
var _per_page: int = 6
var _total_pages: int = 1
var _selected_idx: int = -1 # -1 = corkboard grid, >= 0 = full-frame lightbox viewer
var _confirm_delete: bool = false
var _tier: String = "desktop" # "desktop" | "mid" | "compact"
var _ui_tier: int = M.TIER_DESKTOP
var _hover_tag: String = ""
var _pressed_tag: String = ""
var _kstate: M.KeycapState = M.KeycapState.new()
var _layout_dirty: bool = true
var _last_layout_size: Vector2 = Vector2.ZERO
var _layers_queued_frame: int = -1

var _photo_layer: Control = null
var _overlay_layer: Control = null

var _panel_rect: Rect2 = Rect2()
var _close_rect: Rect2 = Rect2()
var _count_pill_rect: Rect2 = Rect2()
var _cork_rect: Rect2 = Rect2()
var _card_entries: Array[Dictionary] = [] # [{rect, idx, tilt_deg, pin_col}]
var _pag_bar_rect: Rect2 = Rect2()
var _page_prev_rect: Rect2 = Rect2()
var _page_next_rect: Rect2 = Rect2()

# Lightbox hitboxes
var bird_photo: Callable
var _bird_image := Rect2()
var _lb_frame_rect: Rect2 = Rect2()
var _lb_prev_rect: Rect2 = Rect2()
var _lb_frame_btn_rect: Rect2 = Rect2()
var _lb_export_rect: Rect2 = Rect2()
var _lb_del_rect: Rect2 = Rect2()
var _lb_back_rect: Rect2 = Rect2()
var _lb_next_rect: Rect2 = Rect2()
var _frame_as_wall: bool = false


func _get_photo_shader_material() -> ShaderMaterial:
	if _photo_shader_mat == null:
		var sh := Shader.new()
		sh.code = PHOTO_SHARP_BILINEAR_SHADER
		_photo_shader_mat = ShaderMaterial.new()
		_photo_shader_mat.shader = sh
	return _photo_shader_mat


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	set_process(false)
	resized.connect(_on_resized)

	_photo_layer = Control.new()
	_photo_layer.name = "PhotoShaderLayer"
	_photo_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_photo_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_photo_layer.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_photo_layer.material = _get_photo_shader_material()
	_photo_layer.draw.connect(_draw_photo_layer)
	add_child(_photo_layer)

	_overlay_layer = Control.new()
	_overlay_layer.name = "PhotoOverlayLayer"
	_overlay_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay_layer.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_overlay_layer.draw.connect(_draw_overlay_layer)
	add_child(_overlay_layer)


func _exit_tree() -> void:
	_decode_mailbox.cancelled = true
	for tid in _pending_task_ids:
		WorkerThreadPool.wait_for_task_completion(tid)
	_pending_task_ids.clear()
	_clear_texture_caches()


func _request_redraw() -> void:
	_layers_queued_frame = Engine.get_process_frames()
	queue_redraw()
	if _photo_layer != null:
		_photo_layer.queue_redraw()
	if _overlay_layer != null:
		_overlay_layer.queue_redraw()


func _on_resized() -> void:
	_layout_dirty = true
	if is_open:
		_compute_layout()
		_request_redraw()


func _resolve_photos_dir() -> String:
	if not photos_dir_override.strip_edges().is_empty():
		return ProjectSettings.globalize_path(photos_dir_override)
	return ProjectSettings.globalize_path(DEFAULT_PHOTOS_DIR)


func _clear_texture_caches() -> void:
	_decode_epoch += 1
	_tex_cache.clear()
	_tex_lru.clear()
	_failed_paths.clear()
	_decode_inflight.clear()
	_web_decode_queue.clear()
	_decode_mailbox.mutex.lock()
	_decode_mailbox.ready.clear()
	_decode_mailbox.mutex.unlock()


func _sync_kstate() -> void:
	_kstate.hover_id = _hover_tag
	_kstate.pressed_id = _pressed_tag


func open_modal() -> void:
	_selected_idx = -1
	_confirm_delete = false
	_page = 0
	_hover_tag = ""
	_pressed_tag = ""
	_sync_kstate()
	_decode_mailbox.cancelled = false
	refresh_photos()
	is_open = true
	visible = true
	_layout_dirty = true
	_compute_layout()
	IsleMotionScript.animate_modal_open(self)
	ValleyPocketUiTheme.play_sfx("open", self)
	_request_redraw()


func close_modal() -> void:
	if not is_open:
		return
	is_open = false
	_selected_idx = -1
	_confirm_delete = false
	_hover_tag = ""
	_pressed_tag = ""
	_sync_kstate()
	_clear_texture_caches()
	_aspect_cache.clear()
	if _pending_task_ids.is_empty():
		set_process(false)
	IsleMotionScript.animate_modal_close(self, func() -> void:
		closed.emit()
	)


func _set_selected_idx(next_idx: int) -> void:
	if next_idx < 0 and _selected_idx >= 0 and _per_page > 0:
		_page = clampi(_selected_idx / _per_page, 0, maxi(0, _total_pages - 1))
	_selected_idx = next_idx
	_confirm_delete = false
	_layout_dirty = true
	_compute_layout()
	_request_redraw()


func _set_page(next_page: int) -> void:
	var clamped := clampi(next_page, 0, maxi(0, _total_pages - 1))
	_page = clamped
	_confirm_delete = false
	_layout_dirty = true
	_compute_layout()
	_request_redraw()


func refresh_photos() -> void:
	_photos.clear()
	_failed_paths.clear()
	var dir_path := _resolve_photos_dir()
	var da := DirAccess.open(dir_path)
	if da != null:
		da.list_dir_begin()
		var fn := da.get_next()
		while not fn.is_empty():
			if not da.current_is_dir() and fn.begins_with("photo_") and fn.ends_with(".png"):
				var full_p := dir_path.path_join(fn)
				var meta := _parse_photo_meta(full_p, fn)
				_photos.append(meta)
			fn = da.get_next()
		da.list_dir_end()
	_photos.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ta := int(a.get("unix_ts", 0))
		var tb := int(b.get("unix_ts", 0))
		if ta != tb:
			return ta > tb
		var ua := int(a.get("usec", 0))
		var ub := int(b.get("usec", 0))
		if ua != ub:
			return ua > ub
		return String(a.get("filename", "")) > String(b.get("filename", ""))
	)
	# Evict textures & aspects for files that no longer exist (exact path match, safe with '@' in paths!)
	var live_paths: Dictionary = {}
	for p in _photos:
		live_paths[String(p["path"])] = true
	for k in _tex_cache.keys():
		var ks := String(k)
		if not live_paths.has(ks):
			_tex_cache.erase(ks)
			_tex_lru.erase(ks)
	for ka in _aspect_cache.keys():
		if not live_paths.has(String(ka)):
			_aspect_cache.erase(ka)
	if _selected_idx >= _photos.size():
		_selected_idx = _photos.size() - 1
	_confirm_delete = false
	_layout_dirty = true
	_compute_layout()
	_request_redraw()


static func _parse_photo_meta(full_path: String, fn: String = "") -> Dictionary:
	var use_fn := fn if not fn.is_empty() else full_path.get_file()
	var stem := use_fn.trim_prefix("photo_").trim_suffix(".png")
	var parts := stem.split("_")
	var unix_ts := 0
	var usec := 0
	if parts.size() >= 1 and parts[0].is_valid_int():
		unix_ts = int(parts[0])
	if parts.size() >= 2 and parts[1].is_valid_int():
		usec = int(parts[1])
	if unix_ts <= 0:
		unix_ts = int(FileAccess.get_modified_time(full_path))

	var tz_bias_sec := int(Time.get_time_zone_from_system().get("bias", 0)) * 60
	var dt := Time.get_datetime_dict_from_unix_time(maxi(0, unix_ts + tz_bias_sec))
	var yr := int(dt.get("year", 2026))
	var mo := int(dt.get("month", 1))
	var dy := int(dt.get("day", 1))
	var hr := int(dt.get("hour", 10))
	var mn := int(dt.get("minute", 0))
	var local_date := "%04d/%02d/%02d" % [yr, mo, dy]
	var local_hm := "%02d:%02d" % [hr, mn]
	var island_name := ""
	var pixel_w := 0
	var pixel_h := 0
	var schema_ver := "mai_valley_photo_v1"
	var subjects: Array[String] = []
	var is_duo_shot := false
	var site := ""
	var room := ""
	var weather := ""
	var filter_id := "natural"
	var caption := ""

	var sidecar_path := full_path.get_basename() + ".json"
	if FileAccess.file_exists(sidecar_path):
		var sf := FileAccess.open(sidecar_path, FileAccess.READ)
		if sf != null:
			var parsed: Variant = JSON.parse_string(sf.get_as_text())
			sf.close()
			if parsed is Dictionary:
				var sd := parsed as Dictionary
				var side_schema := String(sd.get("schema", "")).strip_edges()
				if not side_schema.is_empty():
					schema_ver = side_schema
				var side_unix := int(sd.get("unix_utc", 0))
				if unix_ts <= 0 and side_unix > 0:
					unix_ts = side_unix
				var side_date := String(sd.get("local_date", "")).strip_edges()
				if not side_date.is_empty():
					local_date = side_date
					var dparts := side_date.split("/")
					if dparts.size() >= 3:
						if dparts[0].is_valid_int():
							yr = int(dparts[0])
						if dparts[1].is_valid_int():
							mo = int(dparts[1])
						if dparts[2].is_valid_int():
							dy = int(dparts[2])
				var side_hm := String(sd.get("local_hm", "")).strip_edges()
				if not side_hm.is_empty():
					local_hm = side_hm
				island_name = String(sd.get("island_name", "")).strip_edges()
				pixel_w = int(sd.get("pixel_w", 0))
				pixel_h = int(sd.get("pixel_h", 0))
				var raw_subj: Variant = sd.get("subjects", [])
				if raw_subj is Array:
					for sv in (raw_subj as Array):
						var s_id := String(sv).strip_edges()
						if not s_id.is_empty() and not subjects.has(s_id):
							subjects.append(s_id)
				is_duo_shot = bool(sd.get("is_duo_shot", false))
				site = String(sd.get("site", "")).strip_edges()
				room = String(sd.get("room", "")).strip_edges()
				weather = String(sd.get("weather", "")).strip_edges()
				var flt := String(sd.get("filter_id", "")).strip_edges()
				if not flt.is_empty():
					filter_id = flt
				caption = String(sd.get("caption", "")).strip_edges()

	return {
		"path": full_path,
		"filename": use_fn,
		"photo_file": "%s/%s" % [DEFAULT_PHOTOS_DIR, use_fn],
		"schema": schema_ver,
		"unix_ts": unix_ts,
		"usec": usec,
		"pixel_w": pixel_w,
		"pixel_h": pixel_h,
		"island_name": island_name,
		"caption": caption,
		"local_date": local_date,
		"local_hm": local_hm,
		"date_short": "%02d/%02d %s" % [mo, dy, local_hm],
		"date_full": "%s · %s" % [local_date, local_hm],
		"stamp_code": "%02d.%02d" % [mo, dy],
		"subjects": subjects,
		"is_duo_shot": is_duo_shot,
		"site": site,
		"room": room,
		"weather": weather,
		"filter_id": filter_id,
	}


static func _read_png_dimensions(photo_path: String) -> Vector2i:
	## Reads only the 24-byte PNG IHDR header (zero full PNG decompression!).
	if photo_path.is_empty() or not FileAccess.file_exists(photo_path):
		return Vector2i.ZERO
	var f := FileAccess.open(photo_path, FileAccess.READ)
	if f == null:
		return Vector2i.ZERO
	var hdr := f.get_buffer(24)
	f.close()
	if hdr.size() < 24:
		return Vector2i.ZERO
	# Verify PNG magic + IHDR chunk tag
	if hdr[0] != 0x89 or hdr[1] != 0x50 or hdr[2] != 0x4E or hdr[3] != 0x47:
		return Vector2i.ZERO
	if hdr[12] != 0x49 or hdr[13] != 0x48 or hdr[14] != 0x44 or hdr[15] != 0x52:
		return Vector2i.ZERO
	var pw := (int(hdr[16]) << 24) | (int(hdr[17]) << 16) | (int(hdr[18]) << 8) | int(hdr[19])
	var ph := (int(hdr[20]) << 24) | (int(hdr[21]) << 16) | (int(hdr[22]) << 8) | int(hdr[23])
	if pw <= 0 or ph <= 0:
		return Vector2i.ZERO
	return Vector2i(pw, ph)


func _get_photo_aspect(meta: Dictionary) -> float:
	var p := String(meta.get("path", ""))
	if p.is_empty():
		return 16.0 / 10.0
	if _aspect_cache.has(p):
		return float(_aspect_cache[p])
	if _tex_cache.has(p):
		var tx := _tex_cache[p] as ImageTexture
		if tx != null and tx.get_height() > 0:
			var a_tx := clampf(float(tx.get_width()) / float(tx.get_height()), 1.0, 2.2)
			_aspect_cache[p] = a_tx
			return a_tx
	var pw := int(meta.get("pixel_w", 0))
	var ph := int(meta.get("pixel_h", 0))
	if pw <= 0 or ph <= 0:
		var dims := _read_png_dimensions(p)
		pw = dims.x
		ph = dims.y
	if pw > 0 and ph > 0:
		var asp := clampf(float(pw) / float(ph), 1.0, 2.2)
		_aspect_cache[p] = asp
		return asp
	return 16.0 / 10.0


func _touch_lru(photo_path: String) -> void:
	var idx := _tex_lru.find(photo_path)
	if idx >= 0 and idx != _tex_lru.size() - 1:
		_tex_lru.remove_at(idx)
		_tex_lru.append(photo_path)


func _put_tex_lru(photo_path: String, tex: ImageTexture) -> ImageTexture:
	if tex == null:
		return null
	if _tex_cache.has(photo_path):
		_tex_cache[photo_path] = tex
		_touch_lru(photo_path)
		return tex
	while _tex_lru.size() >= MAX_TEX_CACHE:
		var evict_p: String = _tex_lru[0]
		_tex_lru.remove_at(0)
		_tex_cache.erase(evict_p)
	_tex_cache[photo_path] = tex
	_tex_lru.append(photo_path)
	return tex


func _decode_and_upload_sync(photo_path: String) -> ImageTexture:
	if _failed_paths.has(photo_path) or not FileAccess.file_exists(photo_path):
		return null
	var img := Image.new()
	if img.load(photo_path) != OK or img.is_empty():
		_failed_paths[photo_path] = true
		return null
	if img.get_format() != Image.FORMAT_RGBA8:
		img.convert(Image.FORMAT_RGBA8)
	if img.get_height() > 0:
		_aspect_cache[photo_path] = clampf(float(img.get_width()) / float(img.get_height()), 1.0, 2.2)
	var tex := ImageTexture.create_from_image(img)
	# CPU Image drops immediately when leaving scope — 0 retained CPU bytes!
	return _put_tex_lru(photo_path, tex)


func _get_or_request_photo_texture(photo_path: String) -> ImageTexture:
	if photo_path.is_empty():
		return null
	if _tex_cache.has(photo_path):
		_touch_lru(photo_path)
		return _tex_cache[photo_path] as ImageTexture
	if _failed_paths.has(photo_path):
		return null
	if OS.has_feature("web") or force_web_sliced_decode_for_test:
		# Single-threaded Web WASM (threads=false): decode 1 thumbnail per frame on main thread, never WorkerThreadPool!
		if not _decode_inflight.has(photo_path):
			_decode_inflight[photo_path] = true
			_web_decode_queue.append(photo_path)
			set_process(true)
		return null
	if DisplayServer.get_name() == "headless":
		return _decode_and_upload_sync(photo_path)
	if not _decode_inflight.has(photo_path):
		_decode_inflight[photo_path] = true
		var mb := _decode_mailbox
		var ep := _decode_epoch
		var p := photo_path
		var tid := WorkerThreadPool.add_task(func() -> void:
			if mb.cancelled:
				return
			var img := Image.new()
			var ok := FileAccess.file_exists(p) and img.load(p) == OK and not img.is_empty()
			if ok and img.get_format() != Image.FORMAT_RGBA8:
				img.convert(Image.FORMAT_RGBA8)
			mb.mutex.lock()
			if not mb.cancelled:
				mb.ready.append({"path": p, "epoch": ep, "img": img if ok else null})
			mb.mutex.unlock()
		, false, "PhotoAlbumDecode")
		_pending_task_ids.append(tid)
		set_process(true)
	return null


func _process(_delta: float) -> void:
	var any_loaded := false
	if not _web_decode_queue.is_empty():
		var wp: String = String(_web_decode_queue.pop_front())
		_decode_inflight.erase(wp)
		if is_open and not _tex_cache.has(wp) and not _failed_paths.has(wp):
			if _decode_and_upload_sync(wp) != null:
				any_loaded = true

	# Reap finished WorkerThreadPool task handles
	var remaining: Array[int] = []
	for tid in _pending_task_ids:
		if WorkerThreadPool.is_task_completed(tid):
			WorkerThreadPool.wait_for_task_completion(tid)
		else:
			remaining.append(tid)
	_pending_task_ids = remaining

	var batch: Array[Dictionary] = []
	_decode_mailbox.mutex.lock()
	if not _decode_mailbox.ready.is_empty():
		batch = _decode_mailbox.ready.duplicate()
		_decode_mailbox.ready.clear()
	_decode_mailbox.mutex.unlock()

	for item in batch:
		var p := String(item.get("path", ""))
		_decode_inflight.erase(p)
		if not is_open or int(item.get("epoch", -1)) != _decode_epoch:
			continue
		var img := item.get("img", null) as Image
		if img == null or img.is_empty():
			_failed_paths[p] = true
			continue
		if img.get_height() > 0:
			_aspect_cache[p] = clampf(float(img.get_width()) / float(img.get_height()), 1.0, 2.2)
		var tex := ImageTexture.create_from_image(img)
		_put_tex_lru(p, tex)
		any_loaded = true

	if any_loaded and is_open:
		_request_redraw()
	if _pending_task_ids.is_empty() and _decode_inflight.is_empty() and _web_decode_queue.is_empty():
		set_process(false)


func _build_export_image(photo_path: String) -> Image:
	if photo_path.is_empty() or not FileAccess.file_exists(photo_path):
		return null
	var out := Image.new()
	if out.load(photo_path) != OK or out.is_empty():
		return null
	if out.get_format() != Image.FORMAT_RGBA8:
		out.convert(Image.FORMAT_RGBA8)
	var sw := out.get_width()
	var sh := out.get_height()
	# Upscale native pixel-art captures by an exact integer factor (2x..4x NEAREST) so exported PNGs
	# stay razor-sharp & shareable at desktop resolution instead of tiny thumbnails!
	if sw > 0 and sh > 0 and sw < 1080:
		var k_up := clampi(int(ceil(1280.0 / float(sw))), 2, 4)
		out.resize(sw * k_up, sh * k_up, Image.INTERPOLATE_NEAREST)
	return out


func _suggest_export_filename(meta: Dictionary) -> String:
	var d_s := String(meta.get("local_date", "")).replace("/", "").replace("-", "")
	var hm_s := String(meta.get("local_hm", "")).replace(":", "")
	if not d_s.is_empty() and not hm_s.is_empty():
		return "MaiValley_%s_%s.png" % [d_s, hm_s]
	var fn := String(meta.get("filename", "photo.png")).get_basename()
	return "MaiValley_%s.png" % fn


func _default_export_dir() -> String:
	var pics := OS.get_system_dir(OS.SYSTEM_DIR_PICTURES)
	if not pics.is_empty() and DirAccess.dir_exists_absolute(pics):
		return pics
	var desk := OS.get_system_dir(OS.SYSTEM_DIR_DESKTOP)
	if not desk.is_empty() and DirAccess.dir_exists_absolute(desk):
		return desk
	return OS.get_user_data_dir()


func export_photo_file_to_path(src_path: String, dest_path: String) -> Dictionary:
	var target_p := dest_path.strip_edges()
	if target_p.is_empty():
		return {"ok": false, "reason": "empty_path"}
	if not target_p.to_lower().ends_with(".png"):
		target_p += ".png"
	var exp_img := _build_export_image(src_path)
	if exp_img == null:
		return {"ok": false, "reason": "load_failed"}
	var parent_dir := target_p.get_base_dir()
	if not parent_dir.is_empty():
		DirAccess.make_dir_recursive_absolute(parent_dir)
	var err := exp_img.save_png(target_p)
	if err != OK:
		return {"ok": false, "reason": "save_failed", "err": err}
	return {"ok": true, "path": target_p, "width": exp_img.get_width(), "height": exp_img.get_height()}


func export_photo_to_path(photo_idx: int, dest_path: String) -> Dictionary:
	if photo_idx < 0 or photo_idx >= _photos.size():
		return {"ok": false, "reason": "invalid_index"}
	var p_meta := _photos[photo_idx]
	return export_photo_file_to_path(String(p_meta.get("path", "")), dest_path)


func _request_export_selected_photo() -> void:
	if _selected_idx < 0 or _selected_idx >= _photos.size():
		return
	var meta := _photos[_selected_idx]
	var src_path := String(meta.get("path", ""))
	var def_name := _suggest_export_filename(meta)
	if OS.has_feature("web"):
		var exp_img := _build_export_image(src_path)
		var png_bytes := exp_img.save_png_to_buffer() if exp_img != null else PackedByteArray()
		var ok_web := not png_bytes.is_empty()
		if ok_web:
			JavaScriptBridge.download_buffer(png_bytes, def_name, "image/png")
		ValleyPocketUiTheme.play_sfx("confirm" if ok_web else "deny", self)
		photo_exported.emit(def_name, ok_web)
		return
	var def_dir := _default_export_dir()
	if DisplayServer.has_feature(DisplayServer.FEATURE_NATIVE_DIALOG_FILE):
		var err := DisplayServer.file_dialog_show(
			"导出照片",
			def_dir,
			def_name,
			false,
			DisplayServer.FILE_DIALOG_MODE_SAVE_FILE,
			PackedStringArray(["*.png ; PNG 图像"]),
			func(status: bool, selected_paths: PackedStringArray, _filter_idx: int) -> void:
				if not is_instance_valid(self):
					return
				if not status or selected_paths.is_empty():
					return
				var res := export_photo_file_to_path(src_path, String(selected_paths[0]))
				var ok := bool(res.get("ok", false))
				ValleyPocketUiTheme.play_sfx("confirm" if ok else "deny", self)
				photo_exported.emit(String(res.get("path", selected_paths[0])), ok)
		)
		if err == OK:
			return
	var fallback_dir := def_dir.path_join("MaiValley")
	var res_fb := export_photo_file_to_path(src_path, fallback_dir.path_join(def_name))
	var ok_fb := bool(res_fb.get("ok", false))
	ValleyPocketUiTheme.play_sfx("confirm" if ok_fb else "deny", self)
	photo_exported.emit(String(res_fb.get("path", "")), ok_fb)


func set_frame_style_wall(wall_mount: bool) -> void:
	_frame_as_wall = wall_mount


static func build_keepsake_frame_item(photo_meta: Dictionary, wall_mount: bool = false) -> Dictionary:
	## Creates a 0G keepsake frame item descriptor (furn_keepsake_photo_frame or furn_keepsake_wall_frame, NO "unsellable").
	var fn := String(photo_meta.get("filename", "")).strip_edges()
	var pfile := String(photo_meta.get("photo_file", "")).strip_edges()
	if pfile.is_empty() and not fn.is_empty():
		pfile = "%s/%s" % [DEFAULT_PHOTOS_DIR, fn]
	var compact_meta := {
		"schema": String(photo_meta.get("schema", "mai_valley_photo_v2")),
		"local_date": String(photo_meta.get("local_date", "")),
		"local_hm": String(photo_meta.get("local_hm", "")),
		"island_name": String(photo_meta.get("island_name", "")),
		"subjects": (photo_meta.get("subjects", []) as Array).duplicate(true) if (photo_meta.get("subjects") is Array) else [],
		"is_duo_shot": bool(photo_meta.get("is_duo_shot", false)),
		"site": String(photo_meta.get("site", "")),
		"room": String(photo_meta.get("room", "")),
		"weather": String(photo_meta.get("weather", "")),
	}
	return {
		"item_id": FRAME_ITEM_WALL if wall_mount else FRAME_ITEM_TABLETOP,
		"qty": 1,
		"price_g": 0,
		"variant": "",
		"meta": {
			"photo_file": pfile,
			"photo_meta": compact_meta,
			"keepsake": true,
		},
	}


func request_frame_selected_photo(wall_mount: Variant = null) -> Dictionary:
	## Lightbox "装裱" action: creates furn_keepsake_photo_frame (tabletop) or furn_keepsake_wall_frame (wall) at 0G.
	if _selected_idx < 0 or _selected_idx >= _photos.size():
		return {"ok": false, "reason": "no_photo_selected"}
	var use_wall: bool = bool(wall_mount) if (wall_mount is bool) else _frame_as_wall
	var frame_item := build_keepsake_frame_item(_photos[_selected_idx], use_wall)
	if not photos_dir_override.strip_edges().is_empty():
		var p_override := String(_photos[_selected_idx].get("path", ""))
		if not p_override.is_empty():
			(frame_item["meta"] as Dictionary)["photo_file"] = p_override
	ValleyPocketUiTheme.play_sfx("confirm", self)
	photo_frame_requested.emit(frame_item)
	return {"ok": true, "frame_item": frame_item}


func _delete_selected_photo() -> void:
	if _selected_idx < 0 or _selected_idx >= _photos.size():
		return
	var target := _photos[_selected_idx]
	var p := String(target.get("path", ""))
	if not p.is_empty():
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)
		var sidecar_p := p.get_basename() + ".json"
		if FileAccess.file_exists(sidecar_p):
			DirAccess.remove_absolute(sidecar_p)
	_tex_cache.erase(p)
	_tex_lru.erase(p)
	_aspect_cache.erase(p)
	_failed_paths.erase(p)
	_photos.remove_at(_selected_idx)
	_confirm_delete = false
	ValleyPocketUiTheme.play_sfx("tab", self)
	photo_deleted.emit(p)
	if _photos.is_empty():
		_selected_idx = -1
	elif _selected_idx >= _photos.size():
		_selected_idx = _photos.size() - 1
	_layout_dirty = true
	_compute_layout()
	_request_redraw()


func get_panel_rect() -> Rect2:
	_compute_layout()
	return _panel_rect


static func _rects_overlap(a: Rect2, b: Rect2) -> bool:
	if a.size.x <= 0.5 or a.size.y <= 0.5 or b.size.x <= 0.5 or b.size.y <= 0.5:
		return false
	return a.grow(-0.5).intersects(b.grow(-0.5))


func get_layout_audit() -> Dictionary:
	_compute_layout()
	var vp := Rect2(Vector2.ZERO, size)
	var rects: Array[Rect2] = [_panel_rect, _close_rect, _count_pill_rect, _cork_rect]
	var interactive: Array[Rect2] = [_close_rect]
	if _selected_idx >= 0 and _selected_idx < _photos.size():
		for lr in [_lb_frame_rect, _lb_prev_rect, _lb_frame_btn_rect, _lb_export_rect, _lb_del_rect, _lb_back_rect, _lb_next_rect]:
			rects.append(lr)
		for lbi in [_lb_prev_rect, _lb_frame_btn_rect, _lb_export_rect, _lb_del_rect, _lb_back_rect, _lb_next_rect]:
			interactive.append(lbi)
	else:
		for ce in _card_entries:
			var cr := ce["rect"] as Rect2
			rects.append(cr)
			interactive.append(cr)
		if _total_pages > 1:
			rects.append(_pag_bar_rect)
			interactive.append(_pag_bar_rect)
	var overflow := 0
	for r in rects:
		if r.size.x <= 0.0 or r.size.y <= 0.0:
			continue
		if r.position.x < -0.5 or r.position.y < -0.5 or r.end.x > vp.end.x + 0.5 or r.end.y > vp.end.y + 0.5:
			overflow += 1
	var internal_overlaps := 0
	for i in range(interactive.size()):
		for j in range(i + 1, interactive.size()):
			if _rects_overlap(interactive[i], interactive[j]):
				internal_overlaps += 1
	return {
		"tier": _tier,
		"overflow": overflow,
		"internal_overlaps": internal_overlaps,
		"panel_rect": _panel_rect,
		"card_count": _card_entries.size(),
		"photo_count": _photos.size(),
		"lightbox": _selected_idx >= 0,
	}


static func _grid_card_chrome(is_large: bool, is_compact: bool) -> Dictionary:
	if is_large:
		return {"img_pad": 6.0, "cap_h": 22.0}
	if is_compact:
		return {"img_pad": 4.0, "cap_h": 16.0}
	return {"img_pad": 4.0, "cap_h": 18.0}


func _compute_layout() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	_last_layout_size = vs
	_layout_dirty = false
	_ui_tier = M.ui_tier(vs)
	var is_large := (_ui_tier == M.TIER_DESKTOP and vs.x >= 960.0 and vs.y >= 620.0)
	var cols := 4
	var rows := 3
	var pw := 900.0
	var ph := 568.0
	if _ui_tier == M.TIER_TINY:
		_tier = "compact"
		cols = 3
		rows = 2
		pw = 516.0
		ph = 342.0
	elif _ui_tier == M.TIER_WIDE_SHORT:
		_tier = "mid"
		cols = 4
		rows = 2
		pw = 624.0
		ph = 344.0
	elif not is_large:
		_tier = "mid"
		cols = 4
		rows = 3
		pw = 740.0 if vs.x >= 760.0 else 636.0
		ph = 468.0 if vs.y >= 460.0 else 396.0
	else:
		_tier = "desktop"
		cols = 4
		rows = 3
		pw = 900.0
		ph = 568.0
	pw = minf(pw, vs.x - 16.0)
	ph = minf(ph, vs.y - 16.0)
	var px := roundf((vs.x - pw) * 0.5)
	var py := roundf((vs.y - ph) * 0.5)
	_panel_rect = Rect2(px, py, pw, ph)

	var is_c := (_ui_tier == M.TIER_TINY)
	var pad := 8.0 if is_c else (10.0 if not is_large else 16.0)
	var hdr_h := 36.0 if not is_large else 48.0
	var hdr_mid_y := roundf(py + hdr_h * 0.5)
	var close_w := 28.0 if not is_large else 32.0
	var close_h := 24.0 if not is_large else 30.0
	_close_rect = Rect2(roundf(px + pw - pad - close_w), roundf(hdr_mid_y - close_h * 0.5), close_w, close_h)

	var cnt_txt := "%d 张" % _photos.size()
	var cnt_w := maxf(80.0, M.measure_text_px(cnt_txt, 12) + 46.0)
	var cnt_h := 22.0 if not is_large else 26.0
	_count_pill_rect = Rect2(roundf(_close_rect.position.x - cnt_w - 8.0), roundf(hdr_mid_y - cnt_h * 0.5), cnt_w, cnt_h)

	var groove_clear := 6.0 if _ui_tier != M.TIER_DESKTOP else 8.0
	var cork_y := roundf(py + hdr_h + 2.0 + groove_clear)
	var cork_h := roundf(py + ph - pad - cork_y)
	_cork_rect = Rect2(roundf(px + pad), cork_y, roundf(pw - pad * 2.0), cork_h)

	var per_page := cols * rows
	_per_page = per_page
	_total_pages = maxi(1, int(ceil(float(_photos.size()) / float(per_page))))
	_page = clampi(_page, 0, _total_pages - 1)

	# Responsive Polaroid thumbnail grid inside the corkboard
	var pg_h := 20.0 if is_c else (22.0 if not is_large else 26.0)
	var pg_bot_margin := 5.0 if is_c else (6.0 if not is_large else 10.0)
	var pg_top_gap := 5.0 if is_c else (6.0 if not is_large else 10.0)
	var inner_pad := 7.0 if is_c else (8.0 if not is_large else 14.0)
	_pag_bar_rect = Rect2(_cork_rect.position.x + inner_pad, roundf(_cork_rect.end.y - pg_bot_margin - pg_h), _cork_rect.size.x - inner_pad * 2.0, pg_h)
	var grid_w := _cork_rect.size.x - inner_pad * 2.0
	var grid_h := (_pag_bar_rect.position.y - pg_top_gap - (_cork_rect.position.y + inner_pad)) if _total_pages > 1 else (_cork_rect.size.y - inner_pad * 2.0)
	var gap_x := 7.0 if is_c else (8.0 if not is_large else 12.0)
	var gap_y := 6.0 if is_c else (8.0 if not is_large else 12.0)
	var cw := floorf((grid_w - gap_x * float(cols - 1)) / float(cols))
	var ch := floorf((grid_h - gap_y * float(rows - 1)) / float(rows))
	var card_w := minf(cw, floorf(ch * 1.56))
	var card_h := minf(ch, floorf(card_w / 1.15))
	var tot_gw := card_w * float(cols) + gap_x * float(cols - 1)
	var tot_gh := card_h * float(rows) + gap_y * float(rows - 1)
	var gx0 := roundf(_cork_rect.position.x + (_cork_rect.size.x - tot_gw) * 0.5)
	var gy0 := roundf(_cork_rect.position.y + inner_pad + maxf(0.0, (grid_h - tot_gh) * 0.5))

	_card_entries.clear()
	for i in range(per_page):
		var idx := _page * per_page + i
		if idx >= _photos.size():
			break
		var r_i := i / cols
		var c_i := i % cols
		_card_entries.append({
			"rect": Rect2(roundf(gx0 + float(c_i) * (card_w + gap_x)), roundf(gy0 + float(r_i) * (card_h + gap_y)), roundf(card_w), roundf(card_h)),
			"idx": idx,
			"tilt_deg": 0.0,
			"pin_col": PIN_COLORS[idx % PIN_COLORS.size()],
		})

	# Unified pagination hitboxes matching M.draw_pagination_bar()!
	if _total_pages > 1:
		var pg_r := M.calc_pagination_rects(_pag_bar_rect, _total_pages, is_c)
		_page_prev_rect = pg_r.get("prev_rect", Rect2()) as Rect2
		_page_next_rect = pg_r.get("next_rect", Rect2()) as Rect2
	else:
		_page_prev_rect = Rect2()
		_page_next_rect = Rect2()

	# Full-Frame Lightbox Layout
	var lb_btn_h := 26.0 if not is_large else 34.0
	var lb_btn_y := roundf(_cork_rect.end.y - lb_btn_h - (8.0 if not is_large else 12.0))
	var lb_gap := 6.0 if not is_large else 10.0
	var w_nav := 28.0 if not is_large else 42.0
	var w_frame := 64.0 if not is_large else 86.0
	var w_exp := 64.0 if not is_large else 86.0
	var w_del := (84.0 if _confirm_delete else 64.0) if not is_large else (112.0 if _confirm_delete else 86.0)
	var w_back := w_nav
	var tot_lb_w := w_nav * 2.0 + w_frame + w_exp + w_del + w_back + lb_gap * 5.0
	var lx := roundf(_cork_rect.position.x + (_cork_rect.size.x - tot_lb_w) * 0.5)
	_lb_prev_rect = Rect2(lx, lb_btn_y, w_nav, lb_btn_h); lx += w_nav + lb_gap
	_lb_frame_btn_rect = Rect2(lx, lb_btn_y, w_frame, lb_btn_h); lx += w_frame + lb_gap
	_lb_export_rect = Rect2(lx, lb_btn_y, w_exp, lb_btn_h); lx += w_exp + lb_gap
	_lb_del_rect = Rect2(lx, lb_btn_y, w_del, lb_btn_h); lx += w_del + lb_gap
	_lb_back_rect = Rect2(lx, lb_btn_y, w_back, lb_btn_h); lx += w_back + lb_gap
	_lb_next_rect = Rect2(lx, lb_btn_y, w_nav, lb_btn_h)

	var lb_pad := 10.0 if not is_large else 16.0
	var lb_avail_h := maxf(80.0, lb_btn_y - _cork_rect.position.y - lb_pad * 2.0)
	var lb_avail_w := _cork_rect.size.x - lb_pad * 2.0
	var border_p := 8.0 if not is_large else 12.0
	var cap_h := 22.0 if not is_large else 30.0
	var target_photo_aspect := 16.0 / 10.0
	if _selected_idx >= 0 and _selected_idx < _photos.size():
		target_photo_aspect = _get_photo_aspect(_photos[_selected_idx])
	var max_photo_w := maxf(40.0, lb_avail_w - border_p * 2.0)
	var max_photo_h := maxf(40.0, lb_avail_h - border_p - cap_h)
	var photo_w := max_photo_w
	var photo_h := photo_w / target_photo_aspect
	if photo_h > max_photo_h:
		photo_h = max_photo_h
		photo_w = photo_h * target_photo_aspect
	var lb_w := roundf(photo_w + border_p * 2.0)
	var lb_h := roundf(photo_h + border_p + cap_h)
	_lb_frame_rect = Rect2(
		roundf(_cork_rect.position.x + (_cork_rect.size.x - lb_w) * 0.5),
		roundf(_cork_rect.position.y + lb_pad + (lb_avail_h - lb_h) * 0.5),
		lb_w,
		lb_h
	)


func _hit_test_tag(mp: Vector2) -> String:
	if _close_rect.has_point(mp):
		return "close"
	if _selected_idx >= 0 and _selected_idx < _photos.size():
		if _lb_prev_rect.has_point(mp): return "lb_prev"
		if _lb_frame_btn_rect.has_point(mp): return "lb_frame"
		if _lb_export_rect.has_point(mp): return "lb_export"
		if _lb_del_rect.has_point(mp): return "lb_del"
		if _lb_back_rect.has_point(mp): return "lb_back"
		if _lb_next_rect.has_point(mp): return "lb_next"
		return ""
	if _total_pages > 1:
		if _page_prev_rect.has_point(mp): return "pag_prev"
		if _page_next_rect.has_point(mp): return "pag_next"
	for ci in range(_card_entries.size()):
		if (_card_entries[ci]["rect"] as Rect2).has_point(mp):
			return "card_%d" % ci
	return ""


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		var nt := _hit_test_tag(mm.position)
		var dirty_m := false
		if not _pressed_tag.is_empty() and (mm.button_mask & MOUSE_BUTTON_MASK_LEFT) == 0:
			_pressed_tag = ""
			dirty_m = true
		if nt != _hover_tag:
			_hover_tag = nt
			mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if not nt.is_empty() else Control.CURSOR_ARROW
			dirty_m = true
		if dirty_m:
			_sync_kstate()
			_request_redraw()
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if not mb.pressed:
			if not _pressed_tag.is_empty():
				_pressed_tag = ""
				_sync_kstate()
				_request_redraw()
			return
		if _selected_idx>=0 and _selected_idx<_photos.size() and not _confirm_delete and _bird_image.has_point(mb.position) and mb.button_index in [MOUSE_BUTTON_LEFT,MOUSE_BUTTON_WHEEL_UP]:
			var path: String = _photos[_selected_idx].path
			var tex := _get_or_request_photo_texture(path)
			var uv: Vector2 = (mb.position - _bird_image.position) / _bird_image.size
			if tex != null:
				var crop := _compute_aspect_crop_src(tex, _bird_image)
				uv = (crop.position + uv * crop.size) / tex.get_size()
			if bird_photo.is_valid() and bird_photo.call(path, uv, mb.button_index == MOUSE_BUTTON_WHEEL_UP):
				accept_event()
				return
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			var step := -1 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 1
			if _selected_idx >= 0 and _selected_idx < _photos.size():
				var next_idx := clampi(_selected_idx + step, 0, _photos.size() - 1)
				if next_idx != _selected_idx:
					ValleyPocketUiTheme.play_sfx("tab", self)
					_set_selected_idx(next_idx)
			elif _total_pages > 1:
				var next_pg := clampi(_page + step, 0, _total_pages - 1)
				if next_pg != _page:
					ValleyPocketUiTheme.play_sfx("tab", self)
					_set_page(next_pg)
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			if _selected_idx >= 0 and _selected_idx < _photos.size() and _lb_frame_btn_rect.has_point(mb.position):
				if _confirm_delete:
					_confirm_delete = false
					_layout_dirty = true
					_compute_layout()
				request_frame_selected_photo(true)
				_request_redraw()
				accept_event()
				return
			if _selected_idx >= 0:
				ValleyPocketUiTheme.play_sfx("tab", self)
				_set_selected_idx(-1)
			else:
				close_modal()
			accept_event()
			return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		var mp := mb.position
		_pressed_tag = _hit_test_tag(mp)
		_sync_kstate()
		if _close_rect.has_point(mp) or not _panel_rect.has_point(mp):
			close_modal(); accept_event(); return

		if _selected_idx >= 0 and _selected_idx < _photos.size():
			if _lb_prev_rect.has_point(mp):
				if _selected_idx > 0:
					ValleyPocketUiTheme.play_sfx("tab", self)
					_set_selected_idx(_selected_idx - 1)
				accept_event(); return
			if _lb_next_rect.has_point(mp):
				if _selected_idx + 1 < _photos.size():
					ValleyPocketUiTheme.play_sfx("tab", self)
					_set_selected_idx(_selected_idx + 1)
				accept_event(); return
			if _lb_frame_btn_rect.has_point(mp):
				if _confirm_delete:
					_confirm_delete = false
					_layout_dirty = true
					_compute_layout()
				request_frame_selected_photo()
				_request_redraw()
				accept_event(); return
			if _lb_export_rect.has_point(mp):
				if _confirm_delete:
					_confirm_delete = false
					_layout_dirty = true
					_compute_layout()
				_request_export_selected_photo()
				_request_redraw()
				accept_event(); return
			if _lb_del_rect.has_point(mp):
				if _confirm_delete:
					_delete_selected_photo()
				else:
					_confirm_delete = true
					_layout_dirty = true
					_compute_layout()
					ValleyPocketUiTheme.play_sfx("tab", self)
					_request_redraw()
				accept_event(); return
			if _lb_back_rect.has_point(mp):
				ValleyPocketUiTheme.play_sfx("tab", self)
				_set_selected_idx(-1)
				accept_event(); return
			if _confirm_delete:
				_confirm_delete = false
				_layout_dirty = true
				_compute_layout()
				_request_redraw()
			accept_event(); return

		if _total_pages > 1 and _page_prev_rect.has_point(mp):
			if _page > 0:
				ValleyPocketUiTheme.play_sfx("tab", self)
				_set_page(_page - 1)
			accept_event(); return
		if _total_pages > 1 and _page_next_rect.has_point(mp):
			if _page + 1 < _total_pages:
				ValleyPocketUiTheme.play_sfx("tab", self)
				_set_page(_page + 1)
			accept_event(); return
		for ce in _card_entries:
			if (ce["rect"] as Rect2).has_point(mp):
				ValleyPocketUiTheme.play_sfx("confirm", self)
				_set_selected_idx(int(ce["idx"]))
				accept_event()
				return


func _unhandled_input(event: InputEvent) -> void:
	if not is_open:
		return
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		var kc := (event as InputEventKey).keycode
		if kc == KEY_ESCAPE:
			if _selected_idx >= 0:
				ValleyPocketUiTheme.play_sfx("tab", self)
				_set_selected_idx(-1)
			else:
				close_modal()
			get_viewport().set_input_as_handled()
		elif _selected_idx >= 0:
			if kc == KEY_LEFT and _selected_idx > 0:
				ValleyPocketUiTheme.play_sfx("tab", self)
				_set_selected_idx(_selected_idx - 1)
				get_viewport().set_input_as_handled()
			elif kc == KEY_RIGHT and _selected_idx + 1 < _photos.size():
				ValleyPocketUiTheme.play_sfx("tab", self)
				_set_selected_idx(_selected_idx + 1)
				get_viewport().set_input_as_handled()
		elif _total_pages > 1:
			if kc == KEY_LEFT and _page > 0:
				ValleyPocketUiTheme.play_sfx("tab", self)
				_set_page(_page - 1)
				get_viewport().set_input_as_handled()
			elif kc == KEY_RIGHT and _page + 1 < _total_pages:
				ValleyPocketUiTheme.play_sfx("tab", self)
				_set_page(_page + 1)
				get_viewport().set_input_as_handled()


static func _compute_aspect_crop_src(tex: Texture2D, box: Rect2) -> Rect2:
	var sw := float(tex.get_width())
	var sh := float(tex.get_height())
	if sw <= 1.0 or sh <= 1.0 or box.size.x <= 1.0 or box.size.y <= 1.0:
		return Rect2(0.0, 0.0, sw, sh)
	var src_aspect := sw / sh
	var dst_aspect := box.size.x / box.size.y
	if absf(src_aspect - dst_aspect) <= 0.015:
		return Rect2(0.0, 0.0, sw, sh)
	if src_aspect > dst_aspect:
		var cw := clampf(sh * dst_aspect, 1.0, sw)
		return Rect2((sw - cw) * 0.5, 0.0, cw, sh)
	var ch := clampf(sw / dst_aspect, 1.0, sh)
	return Rect2(0.0, (sh - ch) * 0.5, sw, ch)


func _draw_photo_on_layer(canvas: CanvasItem, photo_path: String, box: Rect2) -> void:
	if photo_path.is_empty() or box.size.x <= 2.0 or box.size.y <= 2.0:
		return
	var tex := _get_or_request_photo_texture(photo_path)
	if tex == null:
		return
	var src_r := _compute_aspect_crop_src(tex, box)
	canvas.draw_texture_rect_region(tex, box, src_r)


func _draw_postal_date_stamp(canvas: CanvasItem, photo_r: Rect2, stamp_code: String, f: Font) -> void:
	## Crisp pixel-stepped circular postal date stamp in upper-right corner of full-frame Polaroid!
	var r_outer := 16.0 if _ui_tier != M.TIER_DESKTOP else 20.0
	var r_inner := 12.0 if _ui_tier != M.TIER_DESKTOP else 15.0
	var center := Vector2(roundf(photo_r.end.x - r_outer - 10.0), roundf(photo_r.position.y + r_outer + 8.0))
	var stamp_c := Color(0.98, 0.95, 0.88, 0.82)
	var shadow_c := Color(0.28, 0.19, 0.18, 0.45)
	M.draw_pixel_ring(canvas, center + Vector2(1.0, 1.0), r_outer, 2.0, shadow_c, Color(0, 0, 0, 0))
	M.draw_pixel_ring(canvas, center, r_outer, 2.0, stamp_c, Color(0, 0, 0, 0))
	M.draw_pixel_ring(canvas, center, r_inner, 2.0, Color(stamp_c.r, stamp_c.g, stamp_c.b, 0.52), Color(0, 0, 0, 0))
	for wi in range(3):
		var wy := roundf(center.y - 5.0 + float(wi) * 5.0)
		var wx0 := roundf(center.x - r_outer - 18.0)
		canvas.draw_rect(Rect2(wx0 + 1.0, wy + 1.0, 15.0, 1.0), shadow_c, true)
		canvas.draw_rect(Rect2(wx0, wy, 15.0, 1.0), stamp_c, true)
	if f != null:
		var tw := M.measure_text_px(stamp_code, 12)
		var ty := roundf(center.y + (f.get_ascent(12) - f.get_descent(12)) * 0.5)
		M.draw_text(canvas, f, Vector2(roundf(center.x - tw * 0.5) + 1.0, ty + 1.0), stamp_code, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, shadow_c)
		M.draw_text(canvas, f, Vector2(roundf(center.x - tw * 0.5), ty), stamp_code, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, stamp_c)


func _card_draw_rect(ci: int) -> Rect2:
	var cr := _card_entries[ci]["rect"] as Rect2
	var tag_c := "card_%d" % ci
	var is_hov := (_hover_tag == tag_c)
	var is_prs := (_pressed_tag == tag_c)
	var lift_y := 1.0 if is_prs else (-2.0 if is_hov else 0.0)
	return Rect2(cr.position.x, roundf(cr.position.y + lift_y), cr.size.x, cr.size.y)


func _draw_photo_layer() -> void:
	if not is_open or _photos.is_empty():
		return
	var is_large := (_ui_tier == M.TIER_DESKTOP and size.x >= 960.0 and size.y >= 620.0)
	var is_c := (_ui_tier == M.TIER_TINY)
	if _selected_idx >= 0 and _selected_idx < _photos.size():
		var p_meta := _photos[_selected_idx]
		var border_p := 8.0 if not is_large else 12.0
		var cap_h := 22.0 if not is_large else 30.0
		var photo_r := Rect2(_lb_frame_rect.position.x + border_p, _lb_frame_rect.position.y + border_p, _lb_frame_rect.size.x - border_p * 2.0, _lb_frame_rect.size.y - border_p - cap_h)
		_draw_photo_on_layer(_photo_layer, String(p_meta["path"]), photo_r)
		return
	var chm := _grid_card_chrome(is_large, is_c)
	var img_pad := float(chm["img_pad"])
	var cap_h_g := float(chm["cap_h"])
	for ci in range(_card_entries.size()):
		var ce := _card_entries[ci]
		var dr := _card_draw_rect(ci)
		var p_idx := int(ce["idx"])
		if p_idx < 0 or p_idx >= _photos.size():
			continue
		var photo_r := Rect2(dr.position.x + img_pad, dr.position.y + img_pad, dr.size.x - img_pad * 2.0, dr.size.y - img_pad - cap_h_g)
		_draw_photo_on_layer(_photo_layer, String(_photos[p_idx]["path"]), photo_r)


func _draw_overlay_layer() -> void:
	if not is_open or _photos.is_empty():
		return
	var f := M.get_body_font()
	var is_large := (_ui_tier == M.TIER_DESKTOP and size.x >= 960.0 and size.y >= 620.0)
	var is_c := (_ui_tier == M.TIER_TINY)
	if _selected_idx >= 0 and _selected_idx < _photos.size():
		var p_meta := _photos[_selected_idx]
		var border_p := 8.0 if not is_large else 12.0
		var cap_h := 22.0 if not is_large else 30.0
		var photo_r := Rect2(_lb_frame_rect.position.x + border_p, _lb_frame_rect.position.y + border_p, _lb_frame_rect.size.x - border_p * 2.0, _lb_frame_rect.size.y - border_p - cap_h)
		_overlay_layer.draw_rect(photo_r, M.COL_LINE, false, 1.0)
		_draw_postal_date_stamp(_overlay_layer, photo_r, String(p_meta["stamp_code"]), f)
		return
	var chm := _grid_card_chrome(is_large, is_c)
	var img_pad := float(chm["img_pad"])
	var cap_h_g := float(chm["cap_h"])
	for ci in range(_card_entries.size()):
		var ce := _card_entries[ci]
		var dr := _card_draw_rect(ci)
		var photo_r := Rect2(dr.position.x + img_pad, dr.position.y + img_pad, dr.size.x - img_pad * 2.0, dr.size.y - img_pad - cap_h_g)
		_overlay_layer.draw_rect(photo_r, M.COL_LINE, false, 1.0)
		# Cute pixel-stepped colored thumbtack pin at top center
		var pin_col: Color = ce["pin_col"] as Color
		var pin_c := Vector2(roundf(dr.position.x + dr.size.x * 0.5), roundf(dr.position.y + 2.0))
		M._draw_round_box(_overlay_layer, Rect2(pin_c.x - 3.0, pin_c.y - 2.0, 7.0, 7.0), Color(0.24, 0.18, 0.14, 0.32), Color(0, 0, 0, 0), 0, 3)
		M._draw_round_box(_overlay_layer, Rect2(pin_c.x - 3.0, pin_c.y - 3.0, 7.0, 7.0), pin_col, Color("#4A3E36"), 1, 3)
		_overlay_layer.draw_rect(Rect2(pin_c.x - 1.0, pin_c.y - 1.0, 1.0, 1.0), Color("#FFFBF0", 0.90), true)


func _draw() -> void:
	if not is_open:
		return
	if _layout_dirty or _last_layout_size != size:
		_compute_layout()
	var cur_fr := Engine.get_process_frames()
	if _layers_queued_frame != cur_fr:
		_layers_queued_frame = cur_fr
		if _photo_layer != null:
			_photo_layer.queue_redraw()
		if _overlay_layer != null:
			_overlay_layer.queue_redraw()

	var f := M.get_body_font()
	if f == null:
		return
	var is_c := (_ui_tier == M.TIER_TINY)
	var is_large := (_ui_tier == M.TIER_DESKTOP and size.x >= 960.0 and size.y >= 620.0)

	draw_rect(Rect2(Vector2.ZERO, size), M.COL_BACKDROP, true)
	M.draw_chassis(self, _panel_rect, true, M.COL_PANEL)
	M.draw_module_header(self, _panel_rect, "家园相册", f, not is_large, _count_pill_rect.position.x, true, is_large)
	M.draw_badge_pill(self, _count_pill_rect, "camera", "%d 张" % _photos.size(), Color("#F6F1E4"), Color("#CFC5B0"), M.COL_INK_DEEP, true)
	M.draw_icon_keycap(self, _close_rect, "close", "", "normal", _pressed_tag == "close", _hover_tag == "close")

	# Warm Natural Corkboard Surface (strictly zero pure black!)
	M._draw_round_box(self, _cork_rect, Color("#C9A478"), Color("#8F6B46"), 2, 12)
	M._draw_round_box(self, Rect2(_cork_rect.position + Vector2(3.0, 3.0), _cork_rect.size - Vector2(6.0, 6.0)), Color(0.79, 0.64, 0.47, 0.0), Color("#DFC096", 0.45), 1, 9)
	# Subtle corkboard texture grain
	var gy := _cork_rect.position.y + 12.0
	var row_n := 0
	while gy < _cork_rect.end.y - 10.0:
		var gx := _cork_rect.position.x + 12.0 + float((row_n % 2) * 14)
		while gx < _cork_rect.end.x - 12.0:
			draw_rect(Rect2(gx, gy, 2.0, 2.0), Color("#B38B5E", 0.48), true)
			draw_rect(Rect2(gx + 8.0, gy + 5.0, 2.0, 2.0), Color("#DFBF96", 0.35), true)
			gx += 28.0
		gy += 20.0
		row_n += 1

	# Empty State
	if _photos.is_empty():
		var ew := 180.0 if is_c else 220.0
		var eh := 92.0 if is_c else 112.0
		var er := Rect2(roundf(_cork_rect.position.x + (_cork_rect.size.x - ew) * 0.5), roundf(_cork_rect.position.y + (_cork_rect.size.y - eh) * 0.5), ew, eh)
		M.draw_cozy_card(self, er, Color("#FAF5E8", 0.92), Color("#A4845E"), Color("#9C7850", 0.35), 4.0)
		var fsz_e := 12
		var blk_h := 24.0 + (10.0 if is_c else 12.0) + 18.0
		var ic_y := roundf(er.position.y + (eh - blk_h) * 0.5)
		var ic_c := M.get_duotone_icon("camera", 24, false)
		if ic_c != null:
			draw_texture(ic_c, Vector2(roundf(er.position.x + (ew - 24.0) * 0.5), ic_y))
		var lbl_y := M.text_baseline_y(ic_y + 24.0 + (10.0 if is_c else 12.0), 18.0, fsz_e)
		M.draw_text(self, f, Vector2(er.position.x + 12.0, lbl_y), "暂无留影", HORIZONTAL_ALIGNMENT_CENTER, ew - 24.0, fsz_e, M.COL_INK_DEEP)
		return

	# Full-Frame Polaroid Lightbox View
	if _selected_idx >= 0 and _selected_idx < _photos.size():
		var p_meta := _photos[_selected_idx]
		M._draw_round_box(self, Rect2(_lb_frame_rect.position + Vector2(0.0, 4.0), _lb_frame_rect.size), Color(0.24, 0.18, 0.14, 0.28), Color(0.2, 0.2, 0.2, 0.0), 0, 10)
		M._draw_round_box(self, _lb_frame_rect, Color("#FAF7EE"), Color("#6E6050"), 2, 10)
		var border_p := 8.0 if not is_large else 12.0
		var cap_h := 22.0 if not is_large else 30.0
		var photo_r := Rect2(_lb_frame_rect.position.x + border_p, _lb_frame_rect.position.y + border_p, _lb_frame_rect.size.x - border_p * 2.0, _lb_frame_rect.size.y - border_p - cap_h)
		M._draw_round_box(self, photo_r, Color("#E5DDD0"), Color("#C4B9A5"), 1, 4)

		var caption_s := String(p_meta.get("caption", "")).strip_edges()
		var date_full_s := String(p_meta.get("date_full", ""))
		var date_short_s := String(p_meta.get("date_short", ""))
		var idx_tag := "(%d/%d)" % [_selected_idx + 1, _photos.size()]
		var cap_max_w := _lb_frame_rect.size.x - 16.0
		var cap_txt := "%s  %s" % [date_full_s, idx_tag]
		if not caption_s.is_empty():
			var full_c := "%s · %s  %s" % [caption_s, date_full_s, idx_tag]
			var med_c := "%s · %s  %s" % [caption_s, date_short_s, idx_tag]
			if M.measure_text_px(full_c, 12) <= cap_max_w:
				cap_txt = full_c
			elif M.measure_text_px(med_c, 12) <= cap_max_w:
				cap_txt = med_c
			else:
				var tail_s := " · %s %s" % [date_short_s, idx_tag]
				var tail_w := M.measure_text_px(tail_s, 12)
				if cap_max_w - tail_w >= 44.0:
					cap_txt = M.fit_text_px(caption_s, cap_max_w - tail_w, 12) + tail_s
				else:
					cap_txt = M.fit_text_px("%s  %s" % [date_short_s, idx_tag], cap_max_w, 12)
		_bird_image=photo_r
		var lb_chin_y := M.text_baseline_y(photo_r.end.y, _lb_frame_rect.end.y - photo_r.end.y, 12)
		M.draw_text(self, f, Vector2(_lb_frame_rect.position.x + 8.0, lb_chin_y), M.fit_text_px(cap_txt, cap_max_w, 12), HORIZONTAL_ALIGNMENT_CENTER, cap_max_w, 12, M.COL_INK_DEEP)

		M.draw_icon_keycap(self, _lb_prev_rect, "chevron_left", "", "normal" if _selected_idx > 0 else "locked", _pressed_tag == "lb_prev", _hover_tag == "lb_prev")
		M.draw_icon_keycap(self, _lb_frame_btn_rect, "camera_album", "装裱", "coral" if not _confirm_delete else "normal", _pressed_tag == "lb_frame", _hover_tag == "lb_frame")
		M.draw_icon_keycap(self, _lb_export_rect, "save", "导出", "mint", _pressed_tag == "lb_export", _hover_tag == "lb_export")
		M.draw_icon_keycap(self, _lb_del_rect, "trash", "确认删除" if _confirm_delete else "删除", "coral" if _confirm_delete else "danger", _pressed_tag == "lb_del", _hover_tag == "lb_del")
		M.draw_icon_keycap(self, _lb_back_rect, "chevron_left", "", "normal", _pressed_tag == "lb_back", _hover_tag == "lb_back")
		M.draw_icon_keycap(self, _lb_next_rect, "chevron_right", "", "normal" if _selected_idx + 1 < _photos.size() else "locked", _pressed_tag == "lb_next", _hover_tag == "lb_next")
		return

	# Responsive Crisp Horizontal Pinned Polaroid Thumbnail Grid
	var chm := _grid_card_chrome(is_large, is_c)
	var img_pad := float(chm["img_pad"])
	var cap_h_g := float(chm["cap_h"])
	for ci in range(_card_entries.size()):
		var ce := _card_entries[ci]
		var p_idx := int(ce["idx"])
		var p_meta := _photos[p_idx]
		var tag_c := "card_%d" % ci
		var is_hov := (_hover_tag == tag_c)
		var dr := _card_draw_rect(ci)
		M._draw_round_box(self, Rect2(dr.position + Vector2(1.0, 3.0), dr.size), Color(0.24, 0.17, 0.13, 0.30 if is_hov else 0.22), Color(0.2, 0.2, 0.2, 0.0), 0, 8)
		M._draw_round_box(self, dr, Color("#FFFDF6") if is_hov else Color("#FAF7EE"), M.COL_HOT if is_hov else Color("#7A6C5B"), 2, 8)
		if is_hov:
			M.draw_focus_brackets(self, dr, 0.0, M.COL_HOT)

		var photo_r := Rect2(dr.position.x + img_pad, dr.position.y + img_pad, dr.size.x - img_pad * 2.0, dr.size.y - img_pad - cap_h_g)
		M._draw_round_box(self, photo_r, Color("#E8E0D2"), Color("#CFC5B0"), 1, 3)

		var card_chin_y := M.text_baseline_y(photo_r.end.y, dr.end.y - photo_r.end.y, 12)
		var date_s := String(p_meta["date_short"])
		if M.measure_text_px(date_s, 12) > dr.size.x - 8.0:
			date_s = String(p_meta.get("stamp_code", date_s))
		M.draw_text(self, f, Vector2(dr.position.x + 4.0, card_chin_y), M.fit_text_px(date_s, dr.size.x - 8.0, 12), HORIZONTAL_ALIGNMENT_CENTER, dr.size.x - 8.0, 12, M.COL_INK_DEEP)

	# Unified Millennium Pagination Bar (synced via M.calc_pagination_rects + KeycapState)
	var pg_res := M.draw_pagination_bar(self, _pag_bar_rect, _page, _total_pages, is_c, _kstate)
	_page_prev_rect = pg_res.get("prev_rect", Rect2()) as Rect2
	_page_next_rect = pg_res.get("next_rect", Rect2()) as Rect2
