extends Control
class_name IsleCompanionChatModal
## MaiValley Rounded Millennium Island Companion Chat Modal (岛内陪伴聊天).
## - Shares the EXACT same IsleMaiBotCompanion session as Desktop Pet Mode (seamlessly switches
##   between island and desktop while preserving full message history, thinking state, and bubbles).
## - Opening this modal blocks world clicks while NEVER stopping hero_life autonomous life!
## - Strictly zero-overflow at 1320x828, 800x500, and 540x360; 100% M6 consumer UI compliant.

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const ClientScript = preload("res://scripts/isle/agents/isle_maibot_client.gd")
const ChatLayout = preload("res://scripts/isle/ui/isle_companion_chat_layout.gd")
const IsleScrollbarDragScript = preload("res://scripts/isle/ui/isle_scrollbar_drag.gd")

signal open_settings_requested()
signal enter_desktop_pet_requested()
signal closed()

var companion: Variant = null
var is_open: bool = false

var _tier: int = M.TIER_DESKTOP
var _panel_rect: Rect2 = Rect2()
var _close_rect: Rect2 = Rect2()
var _settings_rect: Rect2 = Rect2()
var _pet_rect: Rect2 = Rect2()
var _status_rect: Rect2 = Rect2()
var _bind_rect: Rect2 = Rect2()
var _log_rect: Rect2 = Rect2()
var _footer_rect: Rect2 = Rect2()
var _pat_rect: Rect2 = Rect2()
var _screen_rect: Rect2 = Rect2()
var _apps_rect: Rect2 = Rect2()
var _send_rect: Rect2 = Rect2()
var _composer_rect: Rect2 = Rect2()

var _composer: LineEdit = null
var _log_layout := ChatLayout.new(false)
var _scroll_offset: float = 0.0
var _max_scroll: float = 0.0
var _stick_to_bottom: bool = true
var _scrollbar: IsleScrollbarDragScript = IsleScrollbarDragScript.new()
var _moment_cta_hits: Array[Dictionary] = []
var _feedback_text: String = ""
var _kstate: M.KeycapState = M.KeycapState.new()


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_ensure_composer()
	resized.connect(_on_resized)


func _ensure_composer() -> void:
	if _composer != null:
		return
	_composer = LineEdit.new()
	_composer.name = "CompanionComposer"
	_composer.visible = false
	_composer.max_length = 400
	_composer.placeholder_text = "和麦麦聊点什么"
	_composer.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var pf := M.get_body_font()
	if pf != null:
		_composer.add_theme_font_override("font", pf)
	_composer.add_theme_font_size_override("font_size", 12)
	_composer.add_theme_color_override("font_color", M.COL_SCREEN_INK)
	_composer.add_theme_color_override("font_placeholder_color", M.COL_SCREEN_DIM)
	_composer.add_theme_color_override("caret_color", M.COL_INK_DEEP)
	_composer.add_theme_stylebox_override("normal", M.make_pixel_input_style(false, Color("#FCF9F1"), 8, 4))
	_composer.add_theme_stylebox_override("focus", M.make_pixel_input_style(true, Color("#FCF9F1"), 8, 4))
	M.apply_read_only_input_style(_composer, 8, 4)
	_composer.text_submitted.connect(_on_composer_submitted)
	_composer.text_changed.connect(func(_t: String) -> void: queue_redraw())
	add_child(_composer)


func _on_resized() -> void:
	if is_open:
		_compute_layout()
		queue_redraw()


func setup(p_companion: Variant) -> void:
	if companion == p_companion:
		return
	_log_layout.invalidate()
	companion = p_companion
	if companion != null:
		if companion.has_signal("messages_changed") and not companion.messages_changed.is_connected(_on_companion_messages_changed):
			companion.messages_changed.connect(_on_companion_messages_changed)
		if companion.has_signal("status_changed") and not companion.status_changed.is_connected(_on_companion_ui_refresh):
			companion.status_changed.connect(_on_companion_ui_refresh)
		if companion.has_signal("activity_changed") and not companion.activity_changed.is_connected(_on_companion_activity_refresh):
			companion.activity_changed.connect(_on_companion_activity_refresh)
		if companion.has_signal("permissions_changed") and not companion.permissions_changed.is_connected(_on_companion_simple_refresh):
			companion.permissions_changed.connect(_on_companion_simple_refresh)
		if companion.has_signal("screen_state_changed") and not companion.screen_state_changed.is_connected(_on_companion_screen_refresh):
			companion.screen_state_changed.connect(_on_companion_screen_refresh)


func _on_companion_messages_changed() -> void:
	_log_layout.invalidate()
	if is_open:
		queue_redraw()


func _on_companion_ui_refresh(_a: Variant = null, _b: Variant = null) -> void:
	if is_open:
		_sync_composer_state()
		queue_redraw()


func _on_companion_activity_refresh(_a: Variant = null, _b: Variant = null) -> void:
	if is_open:
		queue_redraw()


func _on_companion_simple_refresh() -> void:
	if is_open:
		_sync_composer_state()
		queue_redraw()


func _on_companion_screen_refresh(_a: Variant = null, _b: Variant = null, _c: Variant = null) -> void:
	if is_open:
		queue_redraw()


func open_modal() -> void:
	_ensure_composer()
	is_open = true
	visible = true
	_feedback_text = ""
	_stick_to_bottom = true
	_scroll_offset = 1e9
	_scrollbar.reset()
	_kstate.reset(self)
	if companion != null and companion.has_method("set_chat_view_open"):
		companion.call("set_chat_view_open", true)
	_compute_layout()
	_compute_log_layout(companion != null and bool(companion.call("is_ready")))
	_sync_composer_state()
	IsleMotionScript.animate_modal_open(self, IsleMotionScript.MODAL_COMPACT_OPEN_DUR_S)
	ValleyPocketUiTheme.play_sfx("open", self)
	if _composer != null and _composer.editable:
		_composer.grab_focus()
	queue_redraw()


func close_modal() -> void:
	if not is_open:
		return
	is_open = false
	_scrollbar.reset()
	_kstate.reset(self)
	if _composer != null:
		_composer.release_focus()
		_composer.visible = false
	if companion != null and companion.has_method("set_chat_view_open"):
		companion.call("set_chat_view_open", false)
	ValleyPocketUiTheme.play_sfx("close", self)
	IsleMotionScript.animate_modal_close(self, func() -> void:
		closed.emit()
	)


func _sync_composer_state() -> void:
	if _composer == null:
		return
	var ready := companion != null and bool(companion.call("is_ready"))
	var rname := String(companion.call("get_bound_resident_name")) if (companion != null and companion.has_method("get_bound_resident_name")) else "麦麦"
	_composer.visible = is_open
	_composer.editable = ready
	_composer.placeholder_text = ("给%s发消息" % rname) if ready else "先在伙伴接入连接后再聊"


func _on_composer_submitted(_txt: String) -> void:
	_send_current_text()


func _send_current_text() -> void:
	if companion == null or _composer == null:
		return
	var txt := _composer.text.strip_edges()
	if txt.is_empty():
		return
	var res: Dictionary = companion.call("send_user_message", txt) as Dictionary
	if bool(res.get("ok", false)):
		_composer.clear()
		_feedback_text = ""
		_stick_to_bottom = true
		_scroll_offset = 1e9
		ValleyPocketUiTheme.play_sfx("confirm", self)
	else:
		_feedback_text = String(res.get("error", "发送失败"))
		ValleyPocketUiTheme.play_sfx("deny", self)
	queue_redraw()


func _playable_resident_ids() -> Array[String]:
	var out: Array[String] = []
	if companion != null:
		var k: Variant = companion.get("kernel")
		if k != null and is_instance_valid(k):
			var raw: Variant = null
			if k.has_method("list_playable_residents"):
				raw = k.call("list_playable_residents")
			elif k.has_method("list_resident_ids"):
				raw = k.call("list_resident_ids")
			if raw is Array:
				for rv in (raw as Array):
					var s := String(rv).strip_edges().to_lower()
					if not s.is_empty() and not out.has(s):
						out.append(s)
	return out


func _cycle_bound_resident() -> void:
	if companion == null or not companion.has_method("set_bound_resident"):
		return
	var ids := _playable_resident_ids()
	if ids.size() <= 1:
		return
	var cur := String(companion.get("bound_resident_id")).strip_edges().to_lower()
	var idx := ids.find(cur)
	var next_cid := ids[posmod((idx if idx >= 0 else 0) + 1, ids.size())]
	companion.call("set_bound_resident", next_cid)
	_feedback_text = ""
	_log_layout.invalidate()
	_stick_to_bottom = true
	_scroll_offset = 1e9
	_sync_composer_state()
	ValleyPocketUiTheme.play_sfx("tab", self)
	queue_redraw()


func get_panel_rect() -> Rect2:
	_compute_layout()
	return _panel_rect


func get_layout_audit() -> Dictionary:
	_compute_layout()
	var issues: Array[String] = []
	var vp := size
	if _panel_rect.position.x < -0.5 or _panel_rect.position.y < -0.5 or _panel_rect.end.x > vp.x + 0.5 or _panel_rect.end.y > vp.y + 0.5:
		issues.append("panel_overflow")
	var rects: Array[Rect2] = [_close_rect, _settings_rect, _pet_rect, _status_rect, _log_rect, _pat_rect, _composer_rect, _send_rect]
	if _bind_rect.has_area():
		rects.append(_bind_rect)
	if _screen_rect.has_area():
		rects.append(_screen_rect)
	if _apps_rect.has_area():
		rects.append(_apps_rect)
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
	_tier = M.ui_tier(vs)
	var is_desk := (_tier == M.TIER_DESKTOP and vs.x >= 600.0 and vs.y >= 380.0)
	var pw := minf(vs.x - M.SP_16, 512.0 if _tier == M.TIER_TINY else (568.0 if not is_desk else 640.0))
	var ph := minf(vs.y - M.SP_16, 344.0 if _tier != M.TIER_DESKTOP else (396.0 if vs.y < 476.0 else 464.0))
	var px := roundf((vs.x - pw) * 0.5)
	var py := roundf((vs.y - ph) * 0.5)
	_panel_rect = Rect2(px, py, pw, ph)

	var pad := M.SP_12 if not is_desk else M.SP_16
	var hdr_y := py + pad
	var hdr_h := M.H_KEY_SM if not is_desk else M.H_KEY_MD
	var close_w := 26.0 if not is_desk else 28.0
	_close_rect = Rect2(px + pw - pad - close_w, hdr_y, close_w, hdr_h)

	var set_w := close_w
	_settings_rect = Rect2(_close_rect.position.x - M.SP_4 - set_w, hdr_y, set_w, hdr_h)

	var pet_w := close_w
	_pet_rect = Rect2(_settings_rect.position.x - M.SP_4 - pet_w, hdr_y, pet_w, hdr_h)

	var ready_l := companion != null and bool(companion.call("is_ready"))
	var st_lbl_l := String(companion.call("get_status_label")) if (companion != null and companion.has_method("get_status_label")) else "未连接"
	var show_status := ready_l or (not st_lbl_l.is_empty() and st_lbl_l != "未连接")
	if show_status:
		var st_w := 68.0 if not is_desk else 76.0
		_status_rect = Rect2(_pet_rect.position.x - M.SP_8 - st_w, hdr_y + 2.0, st_w, hdr_h - 4.0)
	else:
		_status_rect = Rect2()

	var bind_anchor_x := _status_rect.position.x if _status_rect.has_area() else _pet_rect.position.x
	if _playable_resident_ids().size() > 1:
		var bind_w := 44.0 if not is_desk else 52.0
		_bind_rect = Rect2(bind_anchor_x - M.SP_4 - bind_w, hdr_y, bind_w, hdr_h)
	else:
		_bind_rect = Rect2()

	var foot_h := M.H_KEY_MD
	var foot_y := py + ph - pad - foot_h
	_footer_rect = Rect2(px + pad, foot_y, pw - pad * 2.0, foot_h)

	var icon_btn_w := foot_h
	_pat_rect = Rect2(_footer_rect.position.x, foot_y, icon_btn_w, foot_h)

	var cur_x := _pat_rect.end.x
	var show_scr := companion != null and bool(companion.call("is_screen_read_authorized_for_active_target"))
	if show_scr:
		_screen_rect = Rect2(cur_x + M.SP_4, foot_y, icon_btn_w, foot_h)
		cur_x = _screen_rect.end.x
	else:
		_screen_rect = Rect2()

	var show_apps := companion != null and bool(companion.call("is_app_read_authorized_for_active_target"))
	if show_apps:
		_apps_rect = Rect2(cur_x + M.SP_4, foot_y, icon_btn_w, foot_h)
		cur_x = _apps_rect.end.x
	else:
		_apps_rect = Rect2()

	var send_w := 56.0 if not is_desk else 66.0
	_send_rect = Rect2(_footer_rect.end.x - send_w, foot_y, send_w, foot_h)

	var comp_x := cur_x + M.SP_4
	var comp_w := maxf(80.0, _send_rect.position.x - M.SP_4 - comp_x)
	_composer_rect = Rect2(comp_x, foot_y, comp_w, foot_h)

	var log_y := hdr_y + hdr_h + M.SP_8
	var log_h := maxf(80.0, foot_y - M.SP_8 - log_y)
	_log_rect = Rect2(px + pad, log_y, pw - pad * 2.0, log_h)

	if _composer != null:
		_composer.position = _composer_rect.position
		_composer.size = _composer_rect.size
		_composer.visible = is_open


func _compute_log_layout(ready: bool) -> Dictionary:
	var inner := Rect2(_log_rect.position + Vector2(8.0, 6.0), _log_rect.size - Vector2(16.0, 12.0))
	_log_layout.ensure(companion, M.get_body_font(), inner.size.x, ready)
	var thinking := companion != null and bool(companion.get("is_thinking"))
	var caption := String(companion.get("activity_caption")) if companion != null else ""
	var err_s := _feedback_text if not _feedback_text.is_empty() else (String(companion.get("last_error")) if companion != null else "")
	var footer_banner_h := 18.0 if (thinking or not err_s.is_empty()) else 0.0
	var view_h := maxf(24.0, inner.size.y - footer_banner_h)
	var total_h := _log_layout.total_height
	_max_scroll = maxf(0.0, total_h - view_h)
	if _stick_to_bottom and not _scrollbar.is_dragging:
		_scroll_offset = _max_scroll
	else:
		_scroll_offset = clampf(_scroll_offset, 0.0, _max_scroll)
	if _max_scroll > 0.5:
		var track_r := Rect2(roundf(_log_rect.end.x - 6.0), inner.position.y, 3.0, view_h)
		_scrollbar.configure(track_r, total_h, view_h, _scroll_offset, _max_scroll, 18.0, 6.0)
	else:
		_scrollbar.clear_geometry()
	return {
		"inner": inner,
		"thinking": thinking,
		"caption": caption,
		"err_s": err_s,
		"footer_banner_h": footer_banner_h,
		"view_h": view_h,
		"blocks": _log_layout.visible_blocks(_scroll_offset, view_h),
		"total_h": total_h,
	}


func _collect_hit_rects() -> Dictionary:
	var hits: Dictionary = {
		"close": _close_rect,
		"settings": _settings_rect,
		"pet": _pet_rect,
		"pat": _pat_rect,
		"send": _send_rect,
	}
	if _bind_rect.has_area():
		hits["bind"] = _bind_rect
	if _screen_rect.has_area():
		hits["screen"] = _screen_rect
	if _apps_rect.has_area():
		hits["apps"] = _apps_rect
	for i in range(_moment_cta_hits.size()):
		hits["moment_%d" % i] = _moment_cta_hits[i]["rect"] as Rect2
	return hits


func _handle_scrollbar_event(event: InputEvent) -> bool:
	var sres := _scrollbar.handle_event(event, Vector2.ZERO, _scroll_offset, _max_scroll)
	if bool(sres.get("changed", false)):
		_scroll_offset = clampf(float(sres["scroll"]), 0.0, _max_scroll)
		_stick_to_bottom = (_scroll_offset >= _max_scroll - 4.0)
	if bool(sres.get("changed", false)) or bool(sres.get("redraw", false)):
		queue_redraw()
	if bool(sres.get("consumed", false)):
		IsleScrollbarDragScript.apply_cursor(self, [_scrollbar])
		return true
	return false


func _input(event: InputEvent) -> void:
	if not is_open or not _scrollbar.is_dragging:
		return
	if event is InputEventMouseMotion or event is InputEventMouseButton or event is InputEventScreenTouch or event is InputEventScreenDrag:
		var local_ev := make_input_local(event)
		if _handle_scrollbar_event(local_ev):
			var vp := get_viewport()
			if vp != null:
				vp.set_input_as_handled()


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		if (event as InputEventKey).keycode == KEY_ESCAPE:
			close_modal()
			accept_event()
			return
	if _handle_scrollbar_event(event):
		accept_event()
		return
	_kstate.update(self, event, _collect_hit_rects())
	IsleScrollbarDragScript.apply_cursor(self, [_scrollbar])
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_stick_to_bottom = false
			_scroll_offset = maxf(0.0, _scroll_offset - 28.0)
			queue_redraw()
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_scroll_offset = minf(_max_scroll, _scroll_offset + 28.0)
			_stick_to_bottom = (_scroll_offset >= _max_scroll - 4.0)
			queue_redraw()
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			close_modal()
			accept_event()
			return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		var mp := mb.position
		if _close_rect.has_point(mp) or not _panel_rect.has_point(mp):
			close_modal()
			accept_event()
			return
		if _settings_rect.has_point(mp):
			ValleyPocketUiTheme.play_sfx("tab", self)
			close_modal()
			open_settings_requested.emit()
			accept_event()
			return
		if _pet_rect.has_point(mp):
			ValleyPocketUiTheme.play_sfx("confirm", self)
			close_modal()
			enter_desktop_pet_requested.emit()
			accept_event()
			return
		if _bind_rect.has_area() and _bind_rect.has_point(mp):
			_cycle_bound_resident()
			accept_event()
			return
		if _pat_rect.has_point(mp):
			if companion != null and companion.has_method("notify_pet_clicked"):
				companion.call("notify_pet_clicked", false)
				_feedback_text = "轻拍了一下"
				ValleyPocketUiTheme.play_sfx("select", self)
				queue_redraw()
			accept_event()
			return
		if _screen_rect.has_area() and _screen_rect.has_point(mp):
			if companion != null and companion.has_method("trigger_screen_read"):
				var sr: Dictionary = companion.call("trigger_screen_read") as Dictionary
				_feedback_text = "正在准备截图预览…" if bool(sr.get("pending_async", false)) else ("请预览截图并确认发送" if bool(sr.get("pending_confirm", false)) else ("已请求看屏" if bool(sr.get("ok", false)) else String(sr.get("error", "无法读屏"))))
				ValleyPocketUiTheme.play_sfx("confirm" if bool(sr.get("ok", false)) else "deny", self)
				queue_redraw()
			accept_event()
			return
		if _apps_rect.has_area() and _apps_rect.has_point(mp):
			if companion != null and companion.has_method("trigger_apps_share"):
				var ar: Dictionary = companion.call("trigger_apps_share") as Dictionary
				_feedback_text = "正在读取运行中的应用…" if bool(ar.get("pending_async", false)) else ("请确认要分享的应用列表" if bool(ar.get("pending_confirm", false)) else ("已分享当前应用" if bool(ar.get("ok", false)) else String(ar.get("error", "无法分享应用"))))
				ValleyPocketUiTheme.play_sfx("confirm" if bool(ar.get("ok", false)) else "deny", self)
				queue_redraw()
			accept_event()
			return
		if _send_rect.has_point(mp):
			_send_current_text()
			accept_event()
			return
		for mh in _moment_cta_hits:
			if (mh["rect"] as Rect2).has_point(mp):
				if companion != null and companion.has_method("send_moment_chat"):
					var mr: Dictionary = companion.call("send_moment_chat", String(mh.get("summary", ""))) as Dictionary
					if not bool(mr.get("ok", false)):
						_feedback_text = String(mr.get("error", "请先连接"))
					else:
						_feedback_text = ""
						_stick_to_bottom = true
						_scroll_offset = 1e9
					queue_redraw()
				accept_event()
				return


func _draw() -> void:
	if not is_open:
		return
	_compute_layout()
	_moment_cta_hits.clear()
	var f := M.get_body_font()
	if f == null:
		return

	draw_rect(Rect2(Vector2.ZERO, size), M.COL_BACKDROP, true)
	M.draw_chassis(self, _panel_rect, true, M.COL_PANEL)

	var is_desk := (_tier == M.TIER_DESKTOP and size.x >= 600.0 and size.y >= 380.0)
	var pad := M.SP_12 if not is_desk else M.SP_16
	var hdr_y := _panel_rect.position.y + pad
	var hdr_h := M.H_KEY_SM if not is_desk else M.H_KEY_MD
	var hx := _panel_rect.position.x + pad
	var ew := M.draw_rainbow_emblem(self, Vector2(hx, roundf(hdr_y + (hdr_h - 12.0) * 0.5)), 10.0)
	hx += ew + M.SP_8
	var rname := String(companion.call("get_bound_resident_name")) if (companion != null and companion.has_method("get_bound_resident_name")) else "麦麦"
	var title_right := _bind_rect.position.x if _bind_rect.has_area() else (_status_rect.position.x if _status_rect.has_area() else _pet_rect.position.x)
	var title_w := maxf(48.0, title_right - hx - M.SP_8)
	M.draw_text(self, f, Vector2(hx, M.text_baseline_y(hdr_y, hdr_h, 12)), M.fit_text_px(rname, title_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)

	if _bind_rect.has_area():
		M.draw_icon_keycap(self, _bind_rect, "", "切换", "normal", _kstate.is_pressed("bind"), _kstate.is_hovered("bind"))

	# Status badge pill (only shown when ready or actively connecting — hidden when offline)
	var ready := companion != null and bool(companion.call("is_ready"))
	if _status_rect.has_area():
		var st_lbl := String(companion.call("get_status_label")) if (companion != null and companion.has_method("get_status_label")) else ""
		M._draw_round_box(self, _status_rect, Color("#EDF6EE") if ready else Color("#F3EFE2"), Color("#A9D2B2") if ready else M.COL_RULE, 1, 8)
		M.draw_led(self, Vector2(_status_rect.position.x + 7.0, roundf(_status_rect.position.y + (_status_rect.size.y - 6.0) * 0.5)), ready)
		M.draw_text(self, f, Vector2(_status_rect.position.x + 17.0, M.text_baseline_y(_status_rect.position.y, _status_rect.size.y, 12)), M.fit_text_px(st_lbl, _status_rect.size.x - 22.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ACCENT_TEXT if ready else M.COL_SCREEN_DIM)

	M.draw_icon_keycap(self, _pet_rect, "desktop_pet", "", "normal", _kstate.is_pressed("pet"), _kstate.is_hovered("pet"))
	M.draw_icon_keycap(self, _settings_rect, "gear", "", "normal", _kstate.is_pressed("settings"), _kstate.is_hovered("settings"))
	M.draw_icon_keycap(self, _close_rect, "close", "", "normal", _kstate.is_pressed("close"), _kstate.is_hovered("close"))

	# Recessed LCD conversation viewport
	M.draw_lcd_screen(self, _log_rect, false, true)
	_draw_message_log(f, ready)

	# Footer controls (compact icon-only action keys + send CTA)
	M.draw_icon_keycap(self, _pat_rect, "heart", "", "normal", _kstate.is_pressed("pat"), _kstate.is_hovered("pat"))
	if _screen_rect.has_area():
		var can_scr := ready and companion != null and bool(companion.get("remote_screen_enabled")) and not bool(companion.get("reading_screen"))
		M.draw_icon_keycap(self, _screen_rect, "camera", "", "normal" if can_scr else "locked", can_scr and _kstate.is_pressed("screen"), can_scr and _kstate.is_hovered("screen"))
	if _apps_rect.has_area():
		var can_apps := ready and companion != null and not bool(companion.get("sending"))
		M.draw_icon_keycap(self, _apps_rect, "app_window", "", "normal" if can_apps else "locked", can_apps and _kstate.is_pressed("apps"), can_apps and _kstate.is_hovered("apps"))
	var can_send := ready and _composer != null and not _composer.text.strip_edges().is_empty() and not (companion != null and bool(companion.get("sending")))
	M.draw_icon_keycap(self, _send_rect, "", "发送", "coral" if can_send else "locked", can_send and _kstate.is_pressed("send"), can_send and _kstate.is_hovered("send"))

	if _kstate.is_hovered("settings"):
		M.draw_key_hint(self, _settings_rect, "接入设置")
	elif _kstate.is_hovered("pet"):
		M.draw_key_hint(self, _pet_rect, "桌宠")
	elif _kstate.is_hovered("pat"):
		M.draw_key_hint(self, _pat_rect, "轻拍")
	elif _screen_rect.has_area() and _kstate.is_hovered("screen"):
		M.draw_key_hint(self, _screen_rect, "发送截图")
	elif _apps_rect.has_area() and _kstate.is_hovered("apps"):
		M.draw_key_hint(self, _apps_rect, "分享应用")


func _draw_message_log(f: Font, ready: bool) -> void:
	var lay := _compute_log_layout(ready)
	var inner: Rect2 = lay["inner"] as Rect2
	var thinking := bool(lay["thinking"])
	var caption := String(lay["caption"])
	var err_s := String(lay["err_s"])
	var footer_banner_h := float(lay["footer_banner_h"])
	var view_h := float(lay["view_h"])
	var blocks: Array = lay["blocks"] as Array
	var view := Rect2(inner.position, Vector2(inner.size.x, view_h))
	var line_h := _log_layout.line_height

	if blocks.is_empty():
		var empty_sub := "" if ready else ("仅桌面端支持连接" if OS.has_feature("web") else "未连接麦麦")
		M.draw_empty_state(self, view, "chat", "还没有聊天记录", empty_sub)
	else:
		for blk_v in blocks:
			var blk := blk_v as Dictionary
			var by := inner.position.y + float(blk["y"]) - _scroll_offset
			var bh := float(blk["h"])
			var who := String(blk["who"])
			var bw := float(blk["w"])
			var bx := inner.position.x
			var fill := Color("#F7EFE0")
			var edge := Color("#D1C4AC")
			if who == "me":
				bx = inner.end.x - bw
				fill = Color("#F5DEC2")
				edge = Color("#CFAF8D")
			elif who == "moment":
				bx = roundf(inner.position.x + (inner.size.x - bw) * 0.5)
				fill = Color("#EAF6ED")
				edge = Color("#9ACAA6")
			var br := Rect2(roundf(bx), roundf(by), roundf(bw), roundf(bh))
			M._draw_round_box(self, br.intersection(view), fill, edge, 1, 6)
			var lines_arr := blk["lines"] as PackedStringArray
			var ty := br.position.y + 5.0
			var visible_lines := _log_layout.visible_lines(ty, lines_arr.size(), view)
			for li in range(visible_lines.x, visible_lines.y):
				var col := M.COL_SCREEN_DIM if bool(blk["pending"]) else M.COL_INK_DEEP
				M.draw_text(self, f, Vector2(br.position.x + 8.0, M.text_baseline_y(ty + float(li) * line_h, line_h, 12)), lines_arr[li], HORIZONTAL_ALIGNMENT_LEFT, -1, 12, col)
			if bool(blk["has_cta"]):
				var cta_r := Rect2(br.end.x - 54.0, roundf(br.position.y + (bh - 18.0) * 0.5), 48.0, 18.0)
				if not view.encloses(cta_r):
					continue
				M._draw_round_box(self, cta_r, Color("#FFFBF0"), Color("#78B388"), 1, 5)
				M.draw_text(self, f, Vector2(cta_r.position.x, M.text_baseline_y(cta_r.position.y, cta_r.size.y, 12)), "聊聊", HORIZONTAL_ALIGNMENT_CENTER, cta_r.size.x, 12, M.COL_ACCENT_TEXT)
				_moment_cta_hits.append({"rect": cta_r, "summary": String(blk["summary"])})

		if _max_scroll > 0.5:
			_scrollbar.draw(self, Color("#E2DAC7"), Color("#9A907C"), Color("#786D5B"), M.COL_ACCENT_TEXT)

	if footer_banner_h > 0.0:
		var ban_y := inner.position.y + view_h + 2.0
		var ban_txt := caption if (thinking and not caption.is_empty()) else ("正在思考…" if thinking else err_s)
		var ban_col := M.COL_ACCENT_TEXT if thinking else M.COL_DANGER
		M.draw_text(self, f, Vector2(inner.position.x, M.text_baseline_y(ban_y, 16.0, 12)), M.fit_text_px(ban_txt, inner.size.x, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, ban_col)
