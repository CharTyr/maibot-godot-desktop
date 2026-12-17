extends Control
class_name IsleCameraMode
## Upgraded MaiValley Polaroid Viewfinder Camera Mode (rounded Millennium craft):
##   - Rule-of-thirds composition grid & crisp #FAF5E8 viewfinder corner brackets
##   - Smooth 3-step Focal Zoom (远 1.0x / 中 0.78x / 近 0.60x) + Mouse Wheel
##   - Native MaiValley ±18° Left/Right Oblique Peek buttons + live Q/E & Right-Drag composition
##   - Curated Film Tone Filters (实景 / 暖金 / 晨雾 / 怀旧胶片)
##   - Mechanical Shutter SFX, White Flash, Clean UI-free Capture & -2.4° Developing Polaroid Print Card!

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")

signal photo_saved(photo_path: String)
signal mode_closed()

const ZOOM_FACTORS: Array[float] = [1.0, 0.78, 0.60]
const ZOOM_LABELS: Array[String] = ["远", "中", "近"]
const FILTER_PRESETS: Array[Dictionary] = [
	{"id": "natural", "label": "实景", "tint": Color(0.2, 0.2, 0.2, 0.0)},
	{"id": "golden", "label": "暖金", "tint": Color(0.96, 0.78, 0.44, 0.14)},
	{"id": "mist", "label": "晨雾", "tint": Color(0.76, 0.88, 0.94, 0.14)},
	{"id": "vintage", "label": "胶片", "tint": Color(0.84, 0.68, 0.48, 0.18)},
]

var camera_rig: Variant = null
var onboarding: Variant = null
var clock: Variant = null
var hud_ref: Control = null
var force_fail_for_test: bool = false

var is_open: bool = false
var _is_compact: bool = false
var _is_capturing: bool = false
var _zoom_idx: int = 0
var _filter_idx: int = 0
var _flash_alpha: float = 0.0

# Developing Polaroid print card state (-2.4° tilt in bottom-left)
var _polaroid_visible: bool = false
var _polaroid_tex: Texture2D = null
var _polaroid_caption: String = ""
var _polaroid_veil_alpha: float = 0.0
var _polaroid_slide: float = 1.0
var _polaroid_timer: float = 0.0

# Hitboxes
var _bar_rect: Rect2 = Rect2()
var _btn_left_rect: Rect2 = Rect2()
var _btn_right_rect: Rect2 = Rect2()
var _btn_zoom_rect: Rect2 = Rect2()
var _btn_filter_rect: Rect2 = Rect2()
var _btn_shutter_rect: Rect2 = Rect2()
var _btn_close_rect: Rect2 = Rect2()


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_PASS
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


func setup(p_cam_rig: Variant, p_onboarding: Variant, p_clock: Variant, p_hud: Control) -> void:
	camera_rig = p_cam_rig
	onboarding = p_onboarding
	clock = p_clock
	hud_ref = p_hud


func open_mode() -> void:
	if is_open:
		return
	is_open = true
	visible = true
	_is_capturing = false
	_zoom_idx = 0
	_filter_idx = 0
	_flash_alpha = 0.0
	_polaroid_visible = false
	_polaroid_veil_alpha = 0.0
	ValleyPocketUiTheme.play_sfx("drawer", self)
	if camera_rig != null and camera_rig.has_method("set_zoom_target"):
		camera_rig.call("set_zoom_target", ZOOM_FACTORS[_zoom_idx], false)
	_compute_layout()
	queue_redraw()


func close_mode() -> void:
	if not is_open:
		return
	is_open = false
	visible = false
	_is_capturing = false
	_polaroid_visible = false
	_flash_alpha = 0.0
	if camera_rig != null and camera_rig.has_method("set_zoom_target"):
		camera_rig.call("set_zoom_target", 1.0, false)
	mode_closed.emit()


func get_panel_rect() -> Rect2:
	_compute_layout()
	return _bar_rect


func step_zoom(dir_step: int, wrap: bool = true) -> void:
	var nxt := _zoom_idx + dir_step
	if wrap:
		nxt = posmod(nxt, ZOOM_FACTORS.size())
	else:
		nxt = clampi(nxt, 0, ZOOM_FACTORS.size() - 1)
	if nxt != _zoom_idx:
		_zoom_idx = nxt
		ValleyPocketUiTheme.play_sfx("tab", self)
		if camera_rig != null and camera_rig.has_method("set_zoom_target"):
			camera_rig.call("set_zoom_target", ZOOM_FACTORS[_zoom_idx], false)
		queue_redraw()


func cycle_filter() -> void:
	_filter_idx = (_filter_idx + 1) % FILTER_PRESETS.size()
	ValleyPocketUiTheme.play_sfx("tab", self)
	queue_redraw()


func trigger_shutter() -> void:
	if not is_open or _is_capturing:
		return
	call_deferred("_capture_polaroid_async")


func _capture_polaroid_async() -> void:
	if not is_open or _is_capturing:
		return
	_is_capturing = true
	ValleyPocketUiTheme.play_sfx("shutter", self)
	var prev_hud_vis := hud_ref.visible if hud_ref != null else true
	if hud_ref != null:
		hud_ref.visible = false
	visible = false

	# Strict headless / forced-fail guard: NEVER fake photo capture or increment stats!
	if force_fail_for_test or DisplayServer.get_name() == "headless" or get_viewport() == null or get_viewport().get_texture() == null:
		visible = true
		if hud_ref != null:
			hud_ref.visible = prev_hud_vis
		_is_capturing = false
		queue_redraw()
		return

	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	if not is_open:
		if hud_ref != null:
			hud_ref.visible = prev_hud_vis
		_is_capturing = false
		return

	var img := get_viewport().get_texture().get_image()
	var saved_ok := false
	var photo_path := ""
	if img != null and not img.is_empty():
		# ACTUALLY bake film tone filter into saved postcard pixels (keeping pure_black_px == 0!)
		var f_tint: Color = FILTER_PRESETS[_filter_idx]["tint"] as Color
		if f_tint.a > 0.01:
			var tinted := img.duplicate() as Image
			tinted.convert(Image.FORMAT_RGBA8)
			var iw := tinted.get_width()
			var ih := tinted.get_height()
			var ta := clampf(f_tint.a * 1.15, 0.0, 0.35)
			var raw := tinted.get_data()
			var tr_f := f_tint.r * ta
			var tg_f := f_tint.g * ta
			var tb_f := f_tint.b * ta
			var inv := 1.0 - ta
			var total_bytes := iw * ih * 4
			var bi := 0
			while bi < total_bytes:
				var r := clampi(int(float(raw[bi]) * inv + tr_f * 255.0), 35, 255)
				var g := clampi(int(float(raw[bi + 1]) * inv + tg_f * 255.0), 25, 255)
				var b := clampi(int(float(raw[bi + 2]) * inv + tb_f * 255.0), 24, 255)
				raw[bi] = r
				raw[bi + 1] = g
				raw[bi + 2] = b
				bi += 4
			tinted = Image.create_from_data(iw, ih, false, Image.FORMAT_RGBA8, raw)
			img = tinted
		var pdir := ProjectSettings.globalize_path("user://isles/photos")
		if DirAccess.make_dir_recursive_absolute(pdir) == OK:
			photo_path = "%s/photo_%d_%d.png" % [pdir, int(Time.get_unix_time_from_system()), Time.get_ticks_usec()]
			if img.save_png(photo_path) == OK:
				saved_ok = true

	visible = true
	if hud_ref != null:
		hud_ref.visible = prev_hud_vis
	_is_capturing = false

	if not saved_ok:
		queue_redraw()
		return

	# Prepare developing Polaroid card preview!
	var thumb := img.duplicate() as Image
	thumb.resize(280, 176, Image.INTERPOLATE_NEAREST)
	_polaroid_tex = ImageTexture.create_from_image(thumb)
	var isl_nm := String(onboarding.island_name) if (onboarding != null and not String(onboarding.island_name).is_empty()) else "晴风岛"
	var hm := String(clock.get_time_hm_string()) if (clock != null and clock.has_method("get_time_hm_string")) else "10:30"
	_polaroid_caption = "%s · %s" % [isl_nm, hm]
	_polaroid_visible = true
	_polaroid_veil_alpha = 0.42
	_polaroid_slide = 0.0
	_polaroid_timer = 5.5
	_flash_alpha = 0.55
	photo_saved.emit(photo_path)
	queue_redraw()


func _process(delta: float) -> void:
	if not is_open:
		return
	var dirty := false
	if _flash_alpha > 0.005:
		_flash_alpha = maxf(0.0, _flash_alpha - delta * 7.5)
		dirty = true
	if _polaroid_visible:
		if _polaroid_slide < 1.0:
			_polaroid_slide = minf(1.0, _polaroid_slide + delta * 5.2)
			dirty = true
		if _polaroid_veil_alpha > 0.005:
			_polaroid_veil_alpha = maxf(0.0, _polaroid_veil_alpha - delta * 1.8)
			dirty = true
		_polaroid_timer -= delta
		if _polaroid_timer <= 0.0:
			_polaroid_visible = false
			dirty = true
	if dirty:
		queue_redraw()


func _compute_layout() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	_is_compact = (vs.x <= 760.0 or vs.y <= 480.0)
	var pad := 6.0 if _is_compact else 8.0
	var gap := 5.0 if _is_compact else 6.0
	var kh := 30.0 if _is_compact else 36.0
	var bh := kh + pad * 2.0

	var w_ang := 30.0 if _is_compact else 36.0
	var w_zm := 46.0 if _is_compact else 56.0
	var w_fl := 32.0 if _is_compact else 68.0
	var w_sh := 48.0 if _is_compact else 88.0
	var w_cl := 30.0 if _is_compact else 36.0
	var bw := pad * 2.0 + w_ang * 2.0 + w_zm + w_fl + w_sh + w_cl + gap * 5.0
	var bx := roundf((vs.x - bw) * 0.5)
	var by := roundf(vs.y - bh - (10.0 if _is_compact else 16.0))
	_bar_rect = Rect2(bx, by, bw, bh)

	var ky := by + pad
	var x := bx + pad
	_btn_left_rect = Rect2(x, ky, w_ang, kh); x += w_ang + gap
	_btn_right_rect = Rect2(x, ky, w_ang, kh); x += w_ang + gap
	_btn_zoom_rect = Rect2(x, ky, w_zm, kh); x += w_zm + gap
	_btn_filter_rect = Rect2(x, ky, w_fl, kh); x += w_fl + gap
	_btn_shutter_rect = Rect2(x, ky, w_sh, kh); x += w_sh + gap
	_btn_close_rect = Rect2(x, ky, w_cl, kh)


func _gui_input(event: InputEvent) -> void:
	if not is_open or _is_capturing:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			step_zoom(1, false)
			accept_event()
			return
		if mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			step_zoom(-1, false)
			accept_event()
			return
		if (mb.button_index == MOUSE_BUTTON_RIGHT or mb.button_index == MOUSE_BUTTON_MIDDLE) and camera_rig != null:
			if mb.pressed:
				camera_rig.call("begin_mouse_peek", mb.button_index)
			else:
				camera_rig.call("end_mouse_peek", mb.shift_pressed)
			accept_event()
			return
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			var p := mb.position
			if _btn_left_rect.has_point(p):
				if camera_rig != null: camera_rig.call("step_peek_yaw", -1, true)
				ValleyPocketUiTheme.play_sfx("tab", self)
				queue_redraw(); accept_event(); return
			if _btn_right_rect.has_point(p):
				if camera_rig != null: camera_rig.call("step_peek_yaw", 1, true)
				ValleyPocketUiTheme.play_sfx("tab", self)
				queue_redraw(); accept_event(); return
			if _btn_zoom_rect.has_point(p):
				step_zoom(1, true); accept_event(); return
			if _btn_filter_rect.has_point(p):
				cycle_filter(); accept_event(); return
			if _btn_shutter_rect.has_point(p):
				trigger_shutter(); accept_event(); return
			if _btn_close_rect.has_point(p):
				close_mode(); accept_event(); return
	elif event is InputEventMouseMotion and camera_rig != null and bool(camera_rig.get("is_mouse_peeking")):
		camera_rig.call("update_mouse_peek_dx", (event as InputEventMouseMotion).relative.x)
		queue_redraw()
		accept_event()


func _unhandled_input(event: InputEvent) -> void:
	if not is_open or _is_capturing:
		return
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		var kc := (event as InputEventKey).keycode
		match kc:
			KEY_ESCAPE:
				close_mode(); get_viewport().set_input_as_handled()
			KEY_SPACE, KEY_ENTER, KEY_KP_ENTER:
				trigger_shutter(); get_viewport().set_input_as_handled()
			KEY_Q, KEY_COMMA:
				if camera_rig != null: camera_rig.call("step_peek_yaw", -1, true)
				queue_redraw(); get_viewport().set_input_as_handled()
			KEY_E, KEY_PERIOD:
				if camera_rig != null: camera_rig.call("step_peek_yaw", 1, true)
				queue_redraw(); get_viewport().set_input_as_handled()
			KEY_HOME:
				if camera_rig != null: camera_rig.call("step_peek_yaw", 0)
				queue_redraw(); get_viewport().set_input_as_handled()


func _draw() -> void:
	if not is_open:
		return
	_compute_layout()
	var f := ValleyPocketUiTheme.get_pixel_font()

	# 1. Optional subtle Film Tone Wash
	var f_tint: Color = FILTER_PRESETS[_filter_idx]["tint"] as Color
	if f_tint.a > 0.005:
		draw_rect(Rect2(Vector2.ZERO, size), f_tint, true)

	# 2. Rule-of-Thirds Viewfinder Grid & Crisp Corner Brackets (ported from Views.CameraViewfinderOverlay!)
	var m := 18.0 if _is_compact else 34.0
	var vf := Rect2(Vector2(m, m), size - Vector2(m * 2.0, m * 2.0 + (_bar_rect.size.y + 18.0)))
	if vf.size.x >= 80.0 and vf.size.y >= 80.0:
		var grid_c := Color(0.98, 0.96, 0.90, 0.22)
		draw_line(Vector2(roundf(vf.position.x + vf.size.x / 3.0), vf.position.y), Vector2(roundf(vf.position.x + vf.size.x / 3.0), vf.end.y), grid_c, 1.0)
		draw_line(Vector2(roundf(vf.position.x + vf.size.x * 2.0 / 3.0), vf.position.y), Vector2(roundf(vf.position.x + vf.size.x * 2.0 / 3.0), vf.end.y), grid_c, 1.0)
		draw_line(Vector2(vf.position.x, roundf(vf.position.y + vf.size.y / 3.0)), Vector2(vf.end.x, roundf(vf.position.y + vf.size.y / 3.0)), grid_c, 1.0)
		draw_line(Vector2(vf.position.x, roundf(vf.position.y + vf.size.y * 2.0 / 3.0)), Vector2(vf.end.x, roundf(vf.position.y + vf.size.y * 2.0 / 3.0)), grid_c, 1.0)

		var br_c := Color("#FAF5E8")
		var sh_c := Color(0.26, 0.19, 0.18, 0.55)
		var arm := 14.0 if _is_compact else 20.0
		var corners := [
			[vf.position, Vector2(1, 0), Vector2(0, 1), false],
			[Vector2(vf.end.x, vf.position.y), Vector2(-1, 0), Vector2(0, 1), false],
			[Vector2(vf.position.x, vf.end.y), Vector2(1, 0), Vector2(0, -1), _polaroid_visible],
			[vf.end, Vector2(-1, 0), Vector2(0, -1), false],
		]
		for cd in corners:
			if bool(cd[3]):
				continue
			var cp: Vector2 = cd[0] as Vector2
			var dx: Vector2 = cd[1] as Vector2
			var dy: Vector2 = cd[2] as Vector2
			draw_line(cp + Vector2(1, 1), cp + dx * arm + Vector2(1, 1), sh_c, 2.0)
			draw_line(cp + Vector2(1, 1), cp + dy * arm + Vector2(1, 1), sh_c, 2.0)
			draw_line(cp, cp + dx * arm, br_c, 2.0)
			draw_line(cp, cp + dy * arm, br_c, 2.0)

		# Clean live top-left camera telemetry pill (no redundant "景别" prefix!)
		var yaw_deg := float(camera_rig.call("get_current_yaw_deg")) if (camera_rig != null and camera_rig.has_method("get_current_yaw_deg")) else 0.0
		var yaw_s := "正中" if absf(yaw_deg) < 1.0 else ("左斜 %d°" % int(roundf(absf(yaw_deg))) if yaw_deg < 0.0 else "右斜 %d°" % int(roundf(yaw_deg)))
		var tel := "%s景 · %s · %s" % [ZOOM_LABELS[_zoom_idx], yaw_s, String(FILTER_PRESETS[_filter_idx]["label"])]
		var pill_w := clampf(M.measure_text_px(tel, 12) + 32.0, 140.0, 210.0)
		var pill_r := Rect2(vf.position.x + (14.0 if _is_compact else 18.0), vf.position.y + (12.0 if _is_compact else 14.0), pill_w, 22.0)
		M.draw_lcd_screen(self, pill_r, true, false)
		M.draw_led(self, Vector2(pill_r.position.x + 7.0, pill_r.position.y + 7.0), true)
		M.draw_text(self, f, Vector2(pill_r.position.x + 20.0, pill_r.position.y + 15.0), tel, HORIZONTAL_ALIGNMENT_LEFT, pill_w - 24.0, 12, M.COL_SCOPE_INK)

	# 3. Compact Icon-First Millennium Camera Control Deck (Single Coral Shutter CTA!)
	M.draw_chassis(self, _bar_rect, true, M.COL_PANEL)
	M.draw_icon_keycap(self, _btn_left_rect, "rotate_45", "", "normal")
	M.draw_icon_keycap(self, _btn_right_rect, "redo", "", "normal")
	M.draw_icon_keycap(self, _btn_zoom_rect, "zoom_in", ZOOM_LABELS[_zoom_idx], "mint" if _zoom_idx > 0 else "normal")
	M.draw_icon_keycap(self, _btn_filter_rect, "palette", "" if _is_compact else String(FILTER_PRESETS[_filter_idx]["label"]), "mint" if _filter_idx > 0 else "normal")
	M.draw_icon_keycap(self, _btn_shutter_rect, "camera", "" if _is_compact else "快门", "coral")
	M.draw_icon_keycap(self, _btn_close_rect, "close", "", "normal")

	# 4. Developing Polaroid Print Card (-2.4° tilt in bottom-left w/ warm #4B3B32 chemical veil!)
	if _polaroid_visible and _polaroid_tex != null:
		var cw := 148.0 if _is_compact else 206.0
		var ch := 116.0 if _is_compact else 156.0
		var slide_y := (1.0 - _polaroid_slide) * 26.0
		var cx := (12.0 if _is_compact else 24.0)
		var cy := _bar_rect.position.y - ch - (8.0 if _is_compact else 14.0) + slide_y
		draw_set_transform(Vector2(cx + cw * 0.5, cy + ch * 0.5), deg_to_rad(-2.4), Vector2.ONE)
		var local_r := Rect2(-cw * 0.5, -ch * 0.5, cw, ch)
		M.draw_chassis(self, local_r, true, Color("#FAF7EE"))
		var photo_r := Rect2(local_r.position.x + 8.0, local_r.position.y + 8.0, cw - 16.0, ch - 34.0)
		draw_texture_rect(_polaroid_tex, photo_r, false)
		if _polaroid_veil_alpha > 0.01:
			draw_rect(photo_r, Color(0.96, 0.94, 0.89, _polaroid_veil_alpha), true)
		draw_rect(photo_r, M.COL_LINE, false, 1.0)
		M.draw_text(self, f, Vector2(local_r.position.x + 6.0, local_r.end.y - 9.0), _polaroid_caption, HORIZONTAL_ALIGNMENT_CENTER, cw - 12.0, 12, M.COL_INK_DEEP)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# 5. Mechanical Shutter Flash Wash
	if _flash_alpha > 0.005:
		draw_rect(Rect2(Vector2.ZERO, size), Color(1.0, 0.992, 0.968, _flash_alpha), true)
