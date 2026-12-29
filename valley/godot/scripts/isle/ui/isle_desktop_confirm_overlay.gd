extends Control
class_name IsleDesktopConfirmOverlay
## Lightweight Millennium-styled pre-send preview & confirmation overlay for MaiBot desktop perception.
## - Displays a real aspect-fit thumbnail before sending a screen capture, OR the exact filtered list
##   of running applications before sharing active apps.
## - Mounted directly in IsleUiRoot (not a MODAL_DEFS entry) so it blocks world click-through when open
##   while NEVER pausing hero_life autonomous life.
## - Zero-overflow & zero-overlap across 1320x828, 1280x720, 800x500, and 540x360.

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")

var companion: Variant = null
var is_open: bool = false

var _pending: Dictionary = {}
var _preview_tex: ImageTexture = null
var _preview_sig: String = ""
var _countdown_acc: float = 0.0

var _panel_rect: Rect2 = Rect2()
var _close_rect: Rect2 = Rect2()
var _preview_rect: Rect2 = Rect2()
var _cancel_rect: Rect2 = Rect2()
var _confirm_rect: Rect2 = Rect2()
var _kstate: M.KeycapState = M.KeycapState.new()


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	z_index = 40
	resized.connect(_on_resized)


func _on_resized() -> void:
	if is_open or (visible and not _pending.is_empty()):
		_compute_layout()
		queue_redraw()


func setup(p_companion: Variant) -> void:
	if companion == p_companion:
		return
	if companion != null and is_instance_valid(companion):
		if companion.has_signal("desktop_confirm_changed") and companion.desktop_confirm_changed.is_connected(_on_desktop_confirm_changed):
			companion.desktop_confirm_changed.disconnect(_on_desktop_confirm_changed)
	companion = p_companion
	if companion != null and is_instance_valid(companion):
		if companion.has_signal("desktop_confirm_changed") and not companion.desktop_confirm_changed.is_connected(_on_desktop_confirm_changed):
			companion.desktop_confirm_changed.connect(_on_desktop_confirm_changed)
		if companion.has_method("get_pending_desktop_confirm"):
			_apply_pending(companion.call("get_pending_desktop_confirm") as Dictionary)
	else:
		_apply_pending({})


func _on_desktop_confirm_changed(pending: Dictionary) -> void:
	_apply_pending(pending)


func _apply_pending(pending: Dictionary) -> void:
	var was_open := is_open
	if pending.is_empty():
		is_open = false
		_kstate.reset(self)
		set_process(false)
		if not visible:
			IsleMotionScript.cancel_motion(self, true, false)
			_pending = {}
			_preview_tex = null
			_preview_sig = ""
			return
		if not IsleMotionScript.force_immediate_close and String(get_meta("_isle_motion_dir", "")) == "close":
			return
		IsleMotionScript.animate_modal_close(self, func() -> void:
			if not is_open:
				_pending = {}
				_preview_tex = null
				_preview_sig = ""
		)
		return
	_pending = pending.duplicate(true)
	if String(_pending.get("kind", "")) == "screen":
		var sig := "%s|%d|%s" % [String(_pending.get("cmd_id", "")), int(_pending.get("screen_index", 0)), String(_pending.get("captured_at", ""))]
		if sig != _preview_sig or _preview_tex == null:
			_preview_sig = sig
			_preview_tex = _decode_png_texture(_pending.get("png", PackedByteArray()))
	else:
		_preview_tex = null
		_preview_sig = ""
	is_open = true
	visible = true
	_countdown_acc = 0.0
	_kstate.reset(self)
	if (size.x < 10.0 or size.y < 10.0) and get_viewport() != null:
		var vrect := get_viewport_rect()
		if vrect.size.x >= 10.0 and vrect.size.y >= 10.0:
			position = Vector2.ZERO
			size = vrect.size
	set_process(float(_pending.get("timeout_sec", 0.0)) > 0.0)
	_compute_layout()
	queue_redraw()
	if not was_open:
		IsleMotionScript.animate_modal_open(self, IsleMotionScript.MODAL_COMPACT_OPEN_DUR_S)
	else:
		IsleMotionScript.cancel_motion(self, true, false)


static func _decode_png_texture(raw_v: Variant) -> ImageTexture:
	if not (raw_v is PackedByteArray):
		return null
	var bytes := raw_v as PackedByteArray
	if bytes.is_empty():
		return null
	var img := Image.new()
	if img.load_png_from_buffer(bytes) != OK or img.is_empty():
		return null
	return ImageTexture.create_from_image(img)


func _process(delta: float) -> void:
	if not is_open:
		set_process(false)
		return
	_countdown_acc += maxf(delta, 0.0)
	if _countdown_acc >= 0.25:
		_countdown_acc = 0.0
		if companion != null and is_instance_valid(companion) and companion.has_method("get_pending_desktop_confirm"):
			var fresh: Dictionary = companion.call("get_pending_desktop_confirm") as Dictionary
			if fresh.is_empty():
				_apply_pending({})
				return
			_pending["remaining_sec"] = fresh.get("remaining_sec", -1.0)
		queue_redraw()


func approve() -> Dictionary:
	if companion == null or not is_instance_valid(companion) or not companion.has_method("approve_pending_desktop_confirm"):
		_apply_pending({})
		return {"ok": false, "error": "陪伴模块未就绪"}
	ValleyPocketUiTheme.play_sfx("confirm", self)
	return companion.call("approve_pending_desktop_confirm") as Dictionary


func reject(reason: String = "用户取消了本次发送") -> Dictionary:
	if companion == null or not is_instance_valid(companion) or not companion.has_method("reject_pending_desktop_confirm"):
		_apply_pending({})
		return {"ok": true}
	ValleyPocketUiTheme.play_sfx("close", self)
	return companion.call("reject_pending_desktop_confirm", reason) as Dictionary


func get_layout_audit() -> Dictionary:
	_compute_layout()
	var issues: Array[String] = []
	var vp := size
	if _panel_rect.position.x < -0.5 or _panel_rect.position.y < -0.5 or _panel_rect.end.x > vp.x + 0.5 or _panel_rect.end.y > vp.y + 0.5:
		issues.append("panel_overflow")
	var rects: Array[Rect2] = [_close_rect, _preview_rect, _cancel_rect, _confirm_rect]
	var ov := 0
	for i in range(rects.size()):
		var r := rects[i]
		if not r.has_area():
			continue
		if r.position.x < _panel_rect.position.x - 0.5 or r.position.y < _panel_rect.position.y - 0.5 or r.end.x > _panel_rect.end.x + 0.5 or r.end.y > _panel_rect.end.y + 0.5:
			issues.append("child_overflow_%d" % i)
		for j in range(i + 1, rects.size()):
			if rects[j].has_area() and r.grow(-0.5).intersects(rects[j].grow(-0.5)):
				ov += 1
	return {
		"ok": issues.is_empty() and ov == 0,
		"overflow": issues.size(),
		"internal_overlaps": ov,
		"panel_rect": _panel_rect,
		"issues": issues,
	}


func _compute_layout() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	var tier := M.ui_tier(vs)
	var is_desk := (tier == M.TIER_DESKTOP and vs.x >= 720.0 and vs.y >= 460.0)
	var pw := minf(vs.x - M.SP_16, 420.0 if not is_desk else 480.0)
	var ph := minf(vs.y - M.SP_16, 296.0 if not is_desk else 356.0)
	var px := roundf((vs.x - pw) * 0.5)
	var py := roundf((vs.y - ph) * 0.5)
	_panel_rect = Rect2(px, py, pw, ph)

	var pad := M.SP_12 if not is_desk else M.SP_16
	var hdr_h := M.H_KEY_SM if not is_desk else M.H_KEY_MD
	var close_w := 26.0 if not is_desk else 28.0
	_close_rect = Rect2(px + pw - pad - close_w, py + pad, close_w, hdr_h)

	var foot_h := M.H_KEY_SM if not is_desk else M.H_KEY_MD
	var foot_y := py + ph - pad - foot_h
	var btn_w := 92.0 if not is_desk else 108.0
	_confirm_rect = Rect2(px + pw - pad - btn_w, foot_y, btn_w, foot_h)
	_cancel_rect = Rect2(_confirm_rect.position.x - M.SP_8 - btn_w, foot_y, btn_w, foot_h)

	var prev_y := py + pad + hdr_h + M.SP_8
	var hint_h := 18.0
	var prev_h := maxf(88.0, foot_y - M.SP_8 - hint_h - prev_y)
	_preview_rect = Rect2(px + pad, prev_y, pw - pad * 2.0, prev_h)


func _collect_hit_rects() -> Dictionary:
	return {
		"close": _close_rect,
		"cancel": _cancel_rect,
		"confirm": _confirm_rect,
	}


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		var kc := (event as InputEventKey).keycode
		if kc == KEY_ESCAPE:
			reject()
			accept_event()
			return
		if kc == KEY_ENTER or kc == KEY_KP_ENTER:
			approve()
			accept_event()
			return
	_kstate.update(self, event, _collect_hit_rects())
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			reject()
			accept_event()
			return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		var mp := mb.position
		if _confirm_rect.has_point(mp):
			approve()
			accept_event()
			return
		if _cancel_rect.has_point(mp) or _close_rect.has_point(mp) or not _panel_rect.has_point(mp):
			reject()
			accept_event()
			return
		accept_event()


func _draw() -> void:
	if not visible or _pending.is_empty():
		return
	_compute_layout()
	var f := M.get_body_font()
	if f == null:
		return

	draw_rect(Rect2(Vector2.ZERO, size), M.COL_BACKDROP, true)
	M.draw_chassis(self, _panel_rect, true, M.COL_PANEL)

	var tier := M.ui_tier(size)
	var is_desk := (tier == M.TIER_DESKTOP and size.x >= 720.0 and size.y >= 460.0)
	var pad := M.SP_12 if not is_desk else M.SP_16
	var hdr_y := _panel_rect.position.y + pad
	var hdr_h := M.H_KEY_SM if not is_desk else M.H_KEY_MD
	var hx := _panel_rect.position.x + pad
	var kind := String(_pending.get("kind", "screen"))

	var ew := M.draw_rainbow_emblem(self, Vector2(hx, roundf(hdr_y + (hdr_h - 12.0) * 0.5)), 10.0)
	hx += ew + M.SP_8
	var title_s := "发送屏幕截图确认" if kind == "screen" else "分享运行中应用确认"
	var rem_s := float(_pending.get("remaining_sec", -1.0))
	if rem_s >= 0.0:
		title_s += " · %d秒" % maxi(1, int(ceilf(rem_s)))
	var title_w := maxf(64.0, _close_rect.position.x - hx - M.SP_8)
	M.draw_text(self, f, Vector2(hx, M.text_baseline_y(hdr_y, hdr_h, 12)), M.fit_text_px(title_s, title_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)
	M.draw_icon_keycap(self, _close_rect, "close", "", "normal", _kstate.is_pressed("close"), _kstate.is_hovered("close"))

	M.draw_lcd_screen(self, _preview_rect, false, true)
	var inner := Rect2(_preview_rect.position + Vector2(8.0, 8.0), _preview_rect.size - Vector2(16.0, 16.0))
	if kind == "screen":
		if _preview_tex != null and _preview_tex.get_width() > 0 and _preview_tex.get_height() > 0:
			var tw := float(_preview_tex.get_width())
			var th := float(_preview_tex.get_height())
			var sc := minf(inner.size.x / tw, inner.size.y / th)
			var dw := maxf(16.0, roundf(tw * sc))
			var dh := maxf(16.0, roundf(th * sc))
			var dr := Rect2(roundf(inner.position.x + (inner.size.x - dw) * 0.5), roundf(inner.position.y + (inner.size.y - dh) * 0.5), dw, dh)
			draw_texture_rect(_preview_tex, dr, false)
			draw_rect(dr, M.COL_RULE, false, 1.0)
		else:
			M.draw_empty_state(self, inner, "camera", "预览图已就绪", "确认后将发送当前截图")
		var slbl := String(_pending.get("screen_label", "主屏"))
		var sw := int(_pending.get("width", 0))
		var sh := int(_pending.get("height", 0))
		var meta_s := "%s · %d×%d · 确认后仅发送此帧画面" % [slbl, sw, sh] if (sw > 0 and sh > 0) else ("%s · 确认后仅发送此帧画面" % slbl)
		var hint_y := _preview_rect.end.y + 3.0
		M.draw_text(self, f, Vector2(_panel_rect.position.x + pad, M.text_baseline_y(hint_y, 15.0, 12)), M.fit_text_px(meta_s, _panel_rect.size.x - pad * 2.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
	else:
		var entries: Array = _pending.get("entries", []) as Array
		var line_h := 17.0
		var y_cur := inner.position.y + 2.0
		var shown := 0
		for i in range(entries.size()):
			if y_cur + line_h > inner.end.y:
				break
			var line_txt := "%d. %s" % [i + 1, String(entries[i])]
			M.draw_text(self, f, Vector2(inner.position.x + 2.0, M.text_baseline_y(y_cur, line_h, 12)), M.fit_text_px(line_txt, inner.size.x - 4.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
			y_cur += line_h
			shown += 1
		if shown == 0:
			M.draw_empty_state(self, inner, "app_window", "暂无可展示的应用", "")
		var tot := int(_pending.get("total_count", entries.size()))
		var app_hint := "共检测到 %d 个进程，仅发送上方摘要列表" % tot
		var hint_y2 := _preview_rect.end.y + 3.0
		M.draw_text(self, f, Vector2(_panel_rect.position.x + pad, M.text_baseline_y(hint_y2, 15.0, 12)), M.fit_text_px(app_hint, _panel_rect.size.x - pad * 2.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)

	M.draw_icon_keycap(self, _cancel_rect, "close", "取消", "normal", _kstate.is_pressed("cancel"), _kstate.is_hovered("cancel"))
	M.draw_icon_keycap(self, _confirm_rect, "check", "确认发送", "coral", _kstate.is_pressed("confirm"), _kstate.is_hovered("confirm"))
