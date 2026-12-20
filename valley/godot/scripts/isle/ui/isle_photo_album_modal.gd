extends Control
class_name IslePhotoAlbumModal
## Cozy Millennium Polaroid Corkboard Photo Album (`海岛相册`):
##   - Scans `user://isles/photos/` (`photo_*.png`), newest-first
##   - Paginated tilted/pinned Polaroid cards on a warm natural corkboard bed
##     (3x2 desktop 1320x828, 2x2 mid 800x500, 2x1 compact 540x360) with `IsleMillenniumTheme.draw_pagination_bar()`
##   - Click any Polaroid to open the Full-Frame Lightbox with Stage 8's circular postal date stamp,
##     Prev/Next navigation, and Delete Photo button
##   - Uses `IsleMotion.animate_modal_open` / `animate_modal_close`, interactive hover/press feedback,
##     native >=12px Zpix font, and zero pure-black pixels.

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")

signal closed()
signal photo_deleted(photo_path: String)
signal photo_exported(export_path: String, ok: bool)

const DEFAULT_PHOTOS_DIR := "user://isles/photos"
const CARD_TILTS_DEG: Array[float] = [-1.8, 1.5, -1.2, 1.7, -1.5, 1.3]
const PIN_COLORS: Array[Color] = [
	Color("#F08A5D"),
	Color("#8FD6A0"),
	Color("#E6B84C"),
	Color("#78C4E4"),
	Color("#F499B2"),
	Color("#D98258"),
]

var is_open: bool = false
var photos_dir_override: String = ""

var _photos: Array[Dictionary] = [] # [{path, filename, unix_ts, date_short, date_full, stamp_code}]
var _tex_cache: Dictionary = {} # path -> ImageTexture
var _img_cache: Dictionary = {} # path -> Image (native source for crisp integer / Lanczos resampling)
var _scaled_tex_cache: Dictionary = {} # "path@wxh" -> ImageTexture
var _page: int = 0
var _total_pages: int = 1
var _selected_idx: int = -1 # -1 = corkboard grid, >= 0 = full-frame lightbox viewer
var _confirm_delete: bool = false
var _tier: String = "desktop" # "desktop" | "mid" | "compact"
var _ui_tier: int = M.TIER_DESKTOP
var _hover_tag: String = ""
var _pressed_tag: String = ""

var _panel_rect: Rect2 = Rect2()
var _close_rect: Rect2 = Rect2()
var _count_pill_rect: Rect2 = Rect2()
var _cork_rect: Rect2 = Rect2()
var _card_entries: Array[Dictionary] = [] # [{rect, idx, tilt_deg, pin_col}]
var _pag_bar_rect: Rect2 = Rect2()
var _page_prev_rect: Rect2 = Rect2()
var _page_next_rect: Rect2 = Rect2()

# Lightbox hitboxes
var _lb_frame_rect: Rect2 = Rect2()
var _lb_prev_rect: Rect2 = Rect2()
var _lb_export_rect: Rect2 = Rect2()
var _lb_del_rect: Rect2 = Rect2()
var _lb_back_rect: Rect2 = Rect2()
var _lb_next_rect: Rect2 = Rect2()


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	resized.connect(_on_resized)


func _on_resized() -> void:
	if is_open:
		_compute_layout()
		queue_redraw()


func _resolve_photos_dir() -> String:
	if not photos_dir_override.strip_edges().is_empty():
		return ProjectSettings.globalize_path(photos_dir_override)
	return ProjectSettings.globalize_path(DEFAULT_PHOTOS_DIR)


func open_modal() -> void:
	_selected_idx = -1
	_confirm_delete = false
	_page = 0
	_hover_tag = ""
	_pressed_tag = ""
	refresh_photos()
	is_open = true
	visible = true
	_compute_layout()
	IsleMotionScript.animate_modal_open(self)
	ValleyPocketUiTheme.play_sfx("open", self)
	queue_redraw()


func close_modal() -> void:
	if not is_open:
		return
	is_open = false
	_selected_idx = -1
	_confirm_delete = false
	_hover_tag = ""
	_pressed_tag = ""
	IsleMotionScript.animate_modal_close(self, func() -> void:
		closed.emit()
	)


func refresh_photos() -> void:
	_photos.clear()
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
		var ta := int(a.get("sort_key", 0))
		var tb := int(b.get("sort_key", 0))
		if ta != tb:
			return ta > tb
		return String(a.get("filename", "")) > String(b.get("filename", ""))
	)
	# Evict textures for files that no longer exist
	var live_paths: Dictionary = {}
	for p in _photos:
		live_paths[String(p["path"])] = true
	for k in _tex_cache.keys():
		if not live_paths.has(String(k)):
			_tex_cache.erase(k)
	for k2 in _img_cache.keys():
		if not live_paths.has(String(k2)):
			_img_cache.erase(k2)
	for k3 in _scaled_tex_cache.keys():
		var ks := String(k3)
		var base_p := ks.split("@")[0]
		if not live_paths.has(base_p):
			_scaled_tex_cache.erase(k3)
	if _selected_idx >= _photos.size():
		_selected_idx = _photos.size() - 1
	_compute_layout()
	queue_redraw()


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

	var sidecar_path := full_path.get_basename() + ".json"
	if FileAccess.file_exists(sidecar_path):
		var sf := FileAccess.open(sidecar_path, FileAccess.READ)
		if sf != null:
			var parsed: Variant = JSON.parse_string(sf.get_as_text())
			sf.close()
			if parsed is Dictionary:
				var sd := parsed as Dictionary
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

	return {
		"path": full_path,
		"filename": use_fn,
		"unix_ts": unix_ts,
		"sort_key": unix_ts * 1000000 + (usec % 1000000),
		"island_name": island_name,
		"local_date": local_date,
		"local_hm": local_hm,
		"date_short": "%02d/%02d %s" % [mo, dy, local_hm],
		"date_full": "%s · %s" % [local_date, local_hm],
		"stamp_code": "%02d.%02d" % [mo, dy],
	}


func _get_photo_image(photo_path: String) -> Image:
	if _img_cache.has(photo_path):
		return _img_cache[photo_path] as Image
	if not FileAccess.file_exists(photo_path):
		return null
	var img := Image.new()
	if img.load(photo_path) != OK or img.is_empty():
		return null
	if img.get_format() != Image.FORMAT_RGBA8:
		img.convert(Image.FORMAT_RGBA8)
	_img_cache[photo_path] = img
	return img


func _get_photo_texture(photo_path: String) -> ImageTexture:
	if _tex_cache.has(photo_path):
		return _tex_cache[photo_path] as ImageTexture
	var img := _get_photo_image(photo_path)
	if img == null:
		return null
	var tex := ImageTexture.create_from_image(img)
	_tex_cache[photo_path] = tex
	return tex


func _get_ui_pixel_scale() -> float:
	var par := get_parent()
	while par != null:
		if par.get("ui_pixel_scale") != null:
			return float(maxi(1, int(par.get("ui_pixel_scale"))))
		par = par.get_parent()
	return 1.0


func _build_export_image(photo_path: String) -> Image:
	var src := _get_photo_image(photo_path)
	if src == null or src.is_empty():
		return null
	var out := src.duplicate() as Image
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


func export_photo_to_path(photo_idx: int, dest_path: String) -> Dictionary:
	if photo_idx < 0 or photo_idx >= _photos.size():
		return {"ok": false, "reason": "invalid_index"}
	var target_p := dest_path.strip_edges()
	if target_p.is_empty():
		return {"ok": false, "reason": "empty_path"}
	if not target_p.to_lower().ends_with(".png"):
		target_p += ".png"
	var p_meta := _photos[photo_idx]
	var exp_img := _build_export_image(String(p_meta.get("path", "")))
	if exp_img == null:
		return {"ok": false, "reason": "load_failed"}
	var parent_dir := target_p.get_base_dir()
	if not parent_dir.is_empty():
		DirAccess.make_dir_recursive_absolute(parent_dir)
	var err := exp_img.save_png(target_p)
	if err != OK:
		return {"ok": false, "reason": "save_failed", "err": err}
	return {"ok": true, "path": target_p, "width": exp_img.get_width(), "height": exp_img.get_height()}


func _request_export_selected_photo() -> void:
	if _selected_idx < 0 or _selected_idx >= _photos.size():
		return
	var idx_snap := _selected_idx
	var meta := _photos[idx_snap]
	var def_name := _suggest_export_filename(meta)
	if OS.has_feature("web"):
		var exp_img := _build_export_image(String(meta.get("path", "")))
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
				if not status or selected_paths.is_empty():
					return
				var res := export_photo_to_path(idx_snap, String(selected_paths[0]))
				var ok := bool(res.get("ok", false))
				ValleyPocketUiTheme.play_sfx("confirm" if ok else "deny", self)
				photo_exported.emit(String(res.get("path", selected_paths[0])), ok)
		)
		if err == OK:
			return
	var fallback_dir := def_dir.path_join("MaiValley")
	var res_fb := export_photo_to_path(idx_snap, fallback_dir.path_join(def_name))
	var ok_fb := bool(res_fb.get("ok", false))
	ValleyPocketUiTheme.play_sfx("confirm" if ok_fb else "deny", self)
	photo_exported.emit(String(res_fb.get("path", "")), ok_fb)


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
	_img_cache.erase(p)
	for k3 in _scaled_tex_cache.keys():
		if String(k3).begins_with(p + "@"):
			_scaled_tex_cache.erase(k3)
	_photos.remove_at(_selected_idx)
	_confirm_delete = false
	ValleyPocketUiTheme.play_sfx("tab", self)
	photo_deleted.emit(p)
	if _photos.is_empty():
		_selected_idx = -1
	elif _selected_idx >= _photos.size():
		_selected_idx = _photos.size() - 1
	_compute_layout()
	queue_redraw()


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
		for lr in [_lb_frame_rect, _lb_prev_rect, _lb_export_rect, _lb_del_rect, _lb_back_rect, _lb_next_rect]:
			rects.append(lr)
		for lbi in [_lb_prev_rect, _lb_export_rect, _lb_del_rect, _lb_back_rect, _lb_next_rect]:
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


func _compute_layout() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	_ui_tier = M.ui_tier(vs)
	var is_large := (_ui_tier == M.TIER_DESKTOP and vs.x >= 960.0 and vs.y >= 620.0)
	var cols := 3
	var rows := 2
	var pw := 832.0
	var ph := 536.0
	if _ui_tier == M.TIER_TINY:
		_tier = "compact"
		cols = 2
		rows = 1
		pw = 516.0
		ph = 342.0
	elif _ui_tier == M.TIER_WIDE_SHORT:
		_tier = "mid"
		cols = 3
		rows = 2
		pw = 616.0
		ph = 344.0
	elif not is_large:
		_tier = "mid"
		cols = 3
		rows = 2
		pw = 636.0
		ph = 396.0
	else:
		_tier = "desktop"
		cols = 3
		rows = 2
		pw = 832.0
		ph = 536.0
	pw = minf(pw, vs.x - 16.0)
	ph = minf(ph, vs.y - 16.0)
	var px := roundf((vs.x - pw) * 0.5)
	var py := roundf((vs.y - ph) * 0.5)
	_panel_rect = Rect2(px, py, pw, ph)

	var is_c := (_ui_tier == M.TIER_TINY)
	var pad := 10.0 if not is_large else 18.0
	var hdr_h := 36.0 if not is_large else 50.0
	var hdr_mid_y := roundf(py + hdr_h * 0.5)
	var close_w := 28.0 if not is_large else 32.0
	var close_h := 24.0 if not is_large else 30.0
	_close_rect = Rect2(roundf(px + pw - pad - close_w), roundf(hdr_mid_y - close_h * 0.5), close_w, close_h)

	var cnt_txt := "%d 张" % _photos.size()
	var cnt_w := maxf(80.0, M.measure_text_px(cnt_txt, 12) + 46.0)
	var cnt_h := 22.0 if not is_large else 26.0
	_count_pill_rect = Rect2(roundf(_close_rect.position.x - cnt_w - 8.0), roundf(hdr_mid_y - cnt_h * 0.5), cnt_w, cnt_h)

	var cork_y := roundf(py + hdr_h + (6.0 if not is_large else 10.0))
	var cork_h := roundf(py + ph - pad - cork_y)
	_cork_rect = Rect2(roundf(px + pad), cork_y, roundf(pw - pad * 2.0), cork_h)

	var per_page := cols * rows
	_total_pages = maxi(1, int(ceil(float(_photos.size()) / float(per_page))))
	_page = clampi(_page, 0, _total_pages - 1)

	# Paginated Polaroid card grid inside the corkboard
	var pg_h := 22.0 if not is_large else 26.0
	var pg_bot_margin := 6.0 if not is_large else 10.0
	var pg_top_gap := 6.0 if not is_large else 10.0
	var inner_pad := 10.0 if not is_large else 16.0
	_pag_bar_rect = Rect2(_cork_rect.position.x + inner_pad, roundf(_cork_rect.end.y - pg_bot_margin - pg_h), _cork_rect.size.x - inner_pad * 2.0, pg_h)
	var grid_w := _cork_rect.size.x - inner_pad * 2.0
	var grid_h := (_pag_bar_rect.position.y - pg_top_gap - (_cork_rect.position.y + inner_pad)) if _total_pages > 1 else (_cork_rect.size.y - inner_pad * 2.0)
	var gap_x := 10.0 if not is_large else 18.0
	var gap_y := 8.0 if not is_large else 16.0
	var cw := floorf((grid_w - gap_x * float(cols - 1)) / float(cols))
	var ch := floorf((grid_h - gap_y * float(rows - 1)) / float(rows))
	var card_w := minf(cw, floorf(ch * 1.38))
	var card_h := minf(ch, floorf(card_w / 1.12))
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

	if _total_pages > 1:
		var p_btn_w := 24.0 if not is_large else 28.0
		var p_mid_w := 48.0 if not is_large else 58.0
		var p_tot := p_btn_w * 2.0 + p_mid_w + 8.0
		var p_x0 := roundf(_pag_bar_rect.position.x + (_pag_bar_rect.size.x - p_tot) * 0.5)
		_page_prev_rect = Rect2(p_x0, roundf(_pag_bar_rect.position.y), p_btn_w, roundf(pg_h))
		_page_next_rect = Rect2(p_x0 + p_btn_w + 4.0 + p_mid_w + 4.0, roundf(_pag_bar_rect.position.y), p_btn_w, roundf(pg_h))
	else:
		_page_prev_rect = Rect2()
		_page_next_rect = Rect2()

	# Full-Frame Lightbox Layout
	var lb_btn_h := 26.0 if not is_large else 34.0
	var lb_btn_y := roundf(_cork_rect.end.y - lb_btn_h - (8.0 if not is_large else 12.0))
	var lb_gap := 6.0 if not is_large else 10.0
	var w_nav := 30.0 if not is_large else 42.0
	var w_exp := 68.0 if not is_large else 88.0
	var w_del := (86.0 if _confirm_delete else 68.0) if not is_large else (112.0 if _confirm_delete else 88.0)
	var w_back := 64.0 if not is_large else 88.0
	var tot_lb_w := w_nav * 2.0 + w_exp + w_del + w_back + lb_gap * 4.0
	var lx := roundf(_cork_rect.position.x + (_cork_rect.size.x - tot_lb_w) * 0.5)
	_lb_prev_rect = Rect2(lx, lb_btn_y, w_nav, lb_btn_h); lx += w_nav + lb_gap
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
		var sel_img := _get_photo_image(String(_photos[_selected_idx].get("path", "")))
		if sel_img != null and sel_img.get_height() > 0:
			target_photo_aspect = clampf(float(sel_img.get_width()) / float(sel_img.get_height()), 1.0, 2.2)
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
		if _lb_export_rect.has_point(mp): return "lb_export"
		if _lb_del_rect.has_point(mp): return "lb_del"
		if _lb_back_rect.has_point(mp): return "lb_back"
		if _lb_next_rect.has_point(mp): return "lb_next"
		return ""
	if _total_pages > 1:
		if _page_prev_rect.has_point(mp): return "pg_prev"
		if _page_next_rect.has_point(mp): return "pg_next"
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
			queue_redraw()
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if not mb.pressed:
			if not _pressed_tag.is_empty():
				_pressed_tag = ""
				queue_redraw()
			return
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			var step := -1 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 1
			if _selected_idx >= 0 and _selected_idx < _photos.size():
				var next_idx := clampi(_selected_idx + step, 0, _photos.size() - 1)
				if next_idx != _selected_idx:
					_selected_idx = next_idx
					_confirm_delete = false
					ValleyPocketUiTheme.play_sfx("tab", self)
					queue_redraw()
			elif _total_pages > 1:
				var next_pg := clampi(_page + step, 0, _total_pages - 1)
				if next_pg != _page:
					_page = next_pg
					ValleyPocketUiTheme.play_sfx("tab", self)
					queue_redraw()
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			if _selected_idx >= 0:
				_selected_idx = -1
				ValleyPocketUiTheme.play_sfx("tab", self)
				queue_redraw()
			else:
				close_modal()
			accept_event()
			return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		var mp := mb.position
		_pressed_tag = _hit_test_tag(mp)
		if _close_rect.has_point(mp) or not _panel_rect.has_point(mp):
			close_modal(); accept_event(); return

		if _selected_idx >= 0 and _selected_idx < _photos.size():
			if _lb_prev_rect.has_point(mp):
				if _selected_idx > 0:
					_selected_idx -= 1
					_confirm_delete = false
					ValleyPocketUiTheme.play_sfx("tab", self)
					queue_redraw()
				accept_event(); return
			if _lb_next_rect.has_point(mp):
				if _selected_idx + 1 < _photos.size():
					_selected_idx += 1
					_confirm_delete = false
					ValleyPocketUiTheme.play_sfx("tab", self)
					queue_redraw()
				accept_event(); return
			if _lb_export_rect.has_point(mp):
				_confirm_delete = false
				_request_export_selected_photo()
				queue_redraw()
				accept_event(); return
			if _lb_del_rect.has_point(mp):
				if _confirm_delete:
					_delete_selected_photo()
				else:
					_confirm_delete = true
					ValleyPocketUiTheme.play_sfx("tab", self)
					queue_redraw()
				accept_event(); return
			if _lb_back_rect.has_point(mp):
				_selected_idx = -1
				_confirm_delete = false
				ValleyPocketUiTheme.play_sfx("tab", self)
				queue_redraw()
				accept_event(); return
			if _confirm_delete:
				_confirm_delete = false
				queue_redraw()
			accept_event(); return

		if _total_pages > 1 and _page_prev_rect.has_point(mp):
			if _page > 0:
				_page -= 1
				ValleyPocketUiTheme.play_sfx("tab", self)
				queue_redraw()
			accept_event(); return
		if _total_pages > 1 and _page_next_rect.has_point(mp):
			if _page + 1 < _total_pages:
				_page += 1
				ValleyPocketUiTheme.play_sfx("tab", self)
				queue_redraw()
			accept_event(); return
		for ce in _card_entries:
			if (ce["rect"] as Rect2).has_point(mp):
				_selected_idx = int(ce["idx"])
				ValleyPocketUiTheme.play_sfx("confirm", self)
				queue_redraw()
				accept_event()
				return


func _unhandled_input(event: InputEvent) -> void:
	if not is_open:
		return
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		var kc := (event as InputEventKey).keycode
		if kc == KEY_ESCAPE:
			if _selected_idx >= 0:
				_selected_idx = -1
				ValleyPocketUiTheme.play_sfx("tab", self)
				queue_redraw()
			else:
				close_modal()
			get_viewport().set_input_as_handled()
		elif _selected_idx >= 0:
			if kc == KEY_LEFT and _selected_idx > 0:
				_selected_idx -= 1
				ValleyPocketUiTheme.play_sfx("tab", self)
				queue_redraw()
				get_viewport().set_input_as_handled()
			elif kc == KEY_RIGHT and _selected_idx + 1 < _photos.size():
				_selected_idx += 1
				ValleyPocketUiTheme.play_sfx("tab", self)
				queue_redraw()
				get_viewport().set_input_as_handled()


func _draw_photo_aspect_fit(photo_path: String, box: Rect2, _allow_integer_pixel_lock: bool = false) -> void:
	if photo_path.is_empty() or box.size.x <= 2.0 or box.size.y <= 2.0:
		return
	var src_img := _get_photo_image(photo_path)
	if src_img == null:
		return
	var sw := src_img.get_width()
	var sh := src_img.get_height()
	if sw <= 1 or sh <= 1:
		return
	var ui_sc := _get_ui_pixel_scale()
	var dev_w := maxi(4, int(roundf(box.size.x * ui_sc)))
	var dev_h := maxi(4, int(roundf(box.size.y * ui_sc)))

	# Always fill the entire Polaroid frame edge-to-edge (zero floating margins!).
	# For pixel-art upscaling, use sharp-bilinear (integer NEAREST upscale first, then BILINEAR to exact device
	# dimensions) so every pixel stays crisp without mixel wobble; for downscaling, use LANCZOS!
	var cache_k := "%s@%dx%d" % [photo_path, dev_w, dev_h]
	var fit_tex: ImageTexture = _scaled_tex_cache.get(cache_k, null) as ImageTexture
	if fit_tex == null:
		var src_aspect := float(sw) / float(sh)
		var dst_aspect := float(dev_w) / float(dev_h)
		var crop_r := Rect2i(0, 0, sw, sh)
		if absf(src_aspect - dst_aspect) > 0.015:
			if src_aspect > dst_aspect:
				var cw := clampi(int(roundf(float(sh) * dst_aspect)), 1, sw)
				crop_r = Rect2i((sw - cw) / 2, 0, cw, sh)
			else:
				var ch := clampi(int(roundf(float(sw) / dst_aspect)), 1, sh)
				crop_r = Rect2i(0, (sh - ch) / 2, sw, ch)
		var sub := src_img.get_region(crop_r)
		var sub_w := sub.get_width()
		var sub_h := sub.get_height()
		if sub_w < dev_w or sub_h < dev_h:
			var up_k := clampi(int(ceil(maxf(float(dev_w) / float(maxi(1, sub_w)), float(dev_h) / float(maxi(1, sub_h))))), 2, 6)
			sub.resize(sub_w * up_k, sub_h * up_k, Image.INTERPOLATE_NEAREST)
			if sub.get_width() != dev_w or sub.get_height() != dev_h:
				sub.resize(dev_w, dev_h, Image.INTERPOLATE_BILINEAR)
		elif sub_w > dev_w or sub_h > dev_h:
			sub.resize(dev_w, dev_h, Image.INTERPOLATE_LANCZOS)
		fit_tex = ImageTexture.create_from_image(sub)
		if _scaled_tex_cache.size() > 64:
			_scaled_tex_cache.clear()
		_scaled_tex_cache[cache_k] = fit_tex
	draw_texture_rect(fit_tex, box, false)


func _draw_postal_date_stamp(photo_r: Rect2, stamp_code: String, f: Font) -> void:
	## Crisp pixel-stepped circular postal date stamp in upper-right corner of full-frame Polaroid!
	var r_outer := 16.0 if _ui_tier != M.TIER_DESKTOP else 20.0
	var r_inner := 12.0 if _ui_tier != M.TIER_DESKTOP else 15.0
	var center := Vector2(roundf(photo_r.end.x - r_outer - 10.0), roundf(photo_r.position.y + r_outer + 8.0))
	var stamp_c := Color(0.98, 0.95, 0.88, 0.82)
	var shadow_c := Color(0.28, 0.19, 0.18, 0.45)
	M.draw_pixel_ring(self, center + Vector2(1.0, 1.0), r_outer, 2.0, shadow_c, Color(0, 0, 0, 0))
	M.draw_pixel_ring(self, center, r_outer, 2.0, stamp_c, Color(0, 0, 0, 0))
	M.draw_pixel_ring(self, center, r_inner, 2.0, Color(stamp_c.r, stamp_c.g, stamp_c.b, 0.52), Color(0, 0, 0, 0))
	for wi in range(3):
		var wy := roundf(center.y - 5.0 + float(wi) * 5.0)
		var wx0 := roundf(center.x - r_outer - 18.0)
		draw_rect(Rect2(wx0 + 1.0, wy + 1.0, 15.0, 1.0), shadow_c, true)
		draw_rect(Rect2(wx0, wy, 15.0, 1.0), stamp_c, true)
	if f != null:
		var tw := M.measure_text_px(stamp_code, 12)
		var ty := roundf(center.y + (f.get_ascent(12) - f.get_descent(12)) * 0.5)
		M.draw_text(self, f, Vector2(roundf(center.x - tw * 0.5) + 1.0, ty + 1.0), stamp_code, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, shadow_c)
		M.draw_text(self, f, Vector2(roundf(center.x - tw * 0.5), ty), stamp_code, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, stamp_c)


func _draw() -> void:
	if not is_open:
		return
	_compute_layout()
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
		var fsz_e := 12 if is_c else 15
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
		var p_path := String(p_meta["path"])
		M._draw_round_box(self, Rect2(_lb_frame_rect.position + Vector2(0.0, 4.0), _lb_frame_rect.size), Color(0.24, 0.18, 0.14, 0.28), Color(0.2, 0.2, 0.2, 0.0), 0, 10)
		M._draw_round_box(self, _lb_frame_rect, Color("#FAF7EE"), Color("#6E6050"), 2, 10)
		var border_p := 8.0 if not is_large else 12.0
		var cap_h := 22.0 if not is_large else 30.0
		var photo_r := Rect2(_lb_frame_rect.position.x + border_p, _lb_frame_rect.position.y + border_p, _lb_frame_rect.size.x - border_p * 2.0, _lb_frame_rect.size.y - border_p - cap_h)
		M._draw_round_box(self, photo_r, Color("#E5DDD0"), Color("#C4B9A5"), 1, 4)
		_draw_photo_aspect_fit(p_path, photo_r, true)
		draw_rect(photo_r, M.COL_LINE, false, 1.0)
		_draw_postal_date_stamp(photo_r, String(p_meta["stamp_code"]), f)

		var cap_txt := "%s  (%d/%d)" % [String(p_meta["date_full"]), _selected_idx + 1, _photos.size()]
		var lb_chin_y := M.text_baseline_y(photo_r.end.y, _lb_frame_rect.end.y - photo_r.end.y, 12)
		M.draw_text(self, f, Vector2(_lb_frame_rect.position.x + 10.0, lb_chin_y), M.fit_text_px(cap_txt, _lb_frame_rect.size.x - 20.0, 12), HORIZONTAL_ALIGNMENT_CENTER, _lb_frame_rect.size.x - 20.0, 12, M.COL_INK_DEEP)

		M.draw_icon_keycap(self, _lb_prev_rect, "chevron_left", "", "normal" if _selected_idx > 0 else "locked", _pressed_tag == "lb_prev", _hover_tag == "lb_prev")
		M.draw_icon_keycap(self, _lb_export_rect, "save", "导出", "mint", _pressed_tag == "lb_export", _hover_tag == "lb_export")
		M.draw_icon_keycap(self, _lb_del_rect, "trash", "确认删除" if _confirm_delete else "删除", "coral" if _confirm_delete else "danger", _pressed_tag == "lb_del", _hover_tag == "lb_del")
		M.draw_icon_keycap(self, _lb_back_rect, "undo", "返回", "normal", _pressed_tag == "lb_back", _hover_tag == "lb_back")
		M.draw_icon_keycap(self, _lb_next_rect, "chevron_right", "", "normal" if _selected_idx + 1 < _photos.size() else "locked", _pressed_tag == "lb_next", _hover_tag == "lb_next")
		return

	# Paginated Crisp Horizontal Pinned Polaroid Cards Grid (razor-sharp pixel typography!)
	for ci in range(_card_entries.size()):
		var ce := _card_entries[ci]
		var cr := ce["rect"] as Rect2
		var p_idx := int(ce["idx"])
		var p_meta := _photos[p_idx]
		var p_path := String(p_meta["path"])
		var tag_c := "card_%d" % ci
		var is_hov := (_hover_tag == tag_c)
		var is_prs := (_pressed_tag == tag_c)
		var lift_y := 1.0 if is_prs else (-2.0 if is_hov else 0.0)
		var dr := Rect2(cr.position.x, roundf(cr.position.y + lift_y), cr.size.x, cr.size.y)
		M._draw_round_box(self, Rect2(dr.position + Vector2(1.0, 3.0), dr.size), Color(0.24, 0.17, 0.13, 0.30 if is_hov else 0.22), Color(0.2, 0.2, 0.2, 0.0), 0, 8)
		M._draw_round_box(self, dr, Color("#FFFDF6") if is_hov else Color("#FAF7EE"), M.COL_HOT if is_hov else Color("#7A6C5B"), 2, 8)

		var img_pad := 5.0 if not is_large else 8.0
		var cap_h := 20.0 if not is_large else 26.0
		var photo_r := Rect2(dr.position.x + img_pad, dr.position.y + img_pad, dr.size.x - img_pad * 2.0, dr.size.y - img_pad - cap_h)
		M._draw_round_box(self, photo_r, Color("#E8E0D2"), Color("#CFC5B0"), 1, 3)
		_draw_photo_aspect_fit(p_path, photo_r, false)
		draw_rect(photo_r, M.COL_LINE, false, 1.0)

		var card_chin_y := M.text_baseline_y(photo_r.end.y, dr.end.y - photo_r.end.y, 12)
		M.draw_text(self, f, Vector2(dr.position.x + 5.0, card_chin_y), M.fit_text_px(String(p_meta["date_short"]), dr.size.x - 10.0, 12), HORIZONTAL_ALIGNMENT_CENTER, dr.size.x - 10.0, 12, M.COL_INK_DEEP)

		# Cute pixel-stepped colored thumbtack pin at top center
		var pin_col: Color = ce["pin_col"] as Color
		var pin_c := Vector2(roundf(dr.position.x + dr.size.x * 0.5), roundf(dr.position.y + 2.0))
		M._draw_round_box(self, Rect2(pin_c.x - 3.0, pin_c.y - 2.0, 7.0, 7.0), Color(0.24, 0.18, 0.14, 0.32), Color(0, 0, 0, 0), 0, 3)
		M._draw_round_box(self, Rect2(pin_c.x - 3.0, pin_c.y - 3.0, 7.0, 7.0), pin_col, Color("#4A3E36"), 1, 3)
		draw_rect(Rect2(pin_c.x - 1.0, pin_c.y - 1.0, 1.0, 1.0), Color("#FFFBF0", 0.90), true)

	# Unified Millennium Pagination Bar
	var pg_res := M.draw_pagination_bar(self, _pag_bar_rect, _page, _total_pages, is_c)
	_page_prev_rect = pg_res.get("prev_rect", Rect2()) as Rect2
	_page_next_rect = pg_res.get("next_rect", Rect2()) as Rect2
