extends Control
class_name IsleSettingsModal
## MaiValley Rounded Millennium Handheld Settings & AI Resident Gateway Console (系统设置).
## - Audio Section: 4-tier Ambience (`轻柔 / 适中 / 充盈 / 静音`) & SFX (`轻柔 / 适中 / 充盈 / 静音`)
##   adjusting Godot AudioServer "Ambience" & "SFX" bus dB/mute + persisting to user://audio_settings.json.
## - Visual Section: `精致` / `轻快` render quality toggle emitting `quality_mode_changed(mode_id)`.
## - AI Resident Gateway Section: Live status indicator, resident selector, masked token badge,
##   and `"生成令牌"` (copies to clipboard without exposing raw plaintext) / `"吊销"` controls.
## - Strictly zero-overflow at 1320x828, 800x500, and 540x360; 100% M6 consumer UI compliant.

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")

signal quality_mode_changed(mode_id: String)
signal audio_settings_changed(ambience_level: String, sfx_level: String)
signal gateway_token_issued(resident_id: String)
signal gateway_token_revoked(resident_id: String)
signal closed()

const SETTINGS_FILE_PATH := "user://audio_settings.json"

const VOLUME_TIERS: Array[Dictionary] = [
	{"id": "soft", "label": "轻柔"},
	{"id": "medium", "label": "适中"},
	{"id": "full", "label": "充盈"},
	{"id": "off", "label": "静音"},
]

const QUALITY_MODES: Array[Dictionary] = [
	{"id": "quality", "label": "精致"},
	{"id": "turbo", "label": "轻快"},
]

var resident_gateway: Variant = null
var villagers: Variant = null
var db: Variant = null
var onboarding: Variant = null

var is_open: bool = false
var ambience_level: String = "medium"
var sfx_level: String = "medium"
var quality_mode: String = "quality"

var _selected_resident_idx: int = 0
var _feedback_text: String = ""
var _is_compact: bool = false
var _tier: int = M.TIER_DESKTOP
var _kstate: M.KeycapState = M.KeycapState.new()

var _panel_rect: Rect2 = Rect2()
var _close_rect: Rect2 = Rect2()
var _body_rect: Rect2 = Rect2()
var _amb_rects: Array[Dictionary] = []
var _sfx_rects: Array[Dictionary] = []
var _qual_rects: Array[Dictionary] = []
var _res_prev_rect: Rect2 = Rect2()
var _res_next_rect: Rect2 = Rect2()
var _issue_rect: Rect2 = Rect2()
var _revoke_rect: Rect2 = Rect2()
var _layout_dirty: bool = true
var _layout_vp_size: Vector2 = Vector2(-1.0, -1.0)


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_load_saved_settings(true)
	resized.connect(_on_resized)


func _on_resized() -> void:
	if is_open:
		_compute_layout()
		queue_redraw()


func setup(p_gateway: Variant = null, p_villagers: Variant = null, p_db: Variant = null, p_onboarding: Variant = null) -> void:
	resident_gateway = p_gateway
	villagers = p_villagers
	db = p_db
	onboarding = p_onboarding
	if is_open:
		_compute_layout()
		queue_redraw()


func open_modal() -> void:
	_load_saved_settings(false)
	_sync_from_live_theme()
	_feedback_text = ""
	is_open = true
	visible = true
	_kstate.reset(self)
	_compute_layout()
	IsleMotionScript.animate_modal_open(self)
	ValleyPocketUiTheme.play_sfx("open", self)
	queue_redraw()


func close_modal() -> void:
	if not is_open:
		return
	is_open = false
	_kstate.reset(self)
	ValleyPocketUiTheme.play_sfx("close", self)
	IsleMotionScript.animate_modal_close(self, func() -> void:
		closed.emit()
	)


func get_panel_rect() -> Rect2:
	_compute_layout()
	return _panel_rect


func get_layout_audit() -> Dictionary:
	_compute_layout()
	var issues: Array[String] = []
	var vp := size
	if _panel_rect.position.x < 0.0 or _panel_rect.position.y < 0.0 or _panel_rect.end.x > vp.x + 0.5 or _panel_rect.end.y > vp.y + 0.5:
		issues.append("panel_overflow:%s_in_%s" % [str(_panel_rect), str(vp)])
	var check_rects: Array[Rect2] = [_close_rect, _body_rect, _res_prev_rect, _res_next_rect, _issue_rect, _revoke_rect]
	for a in _amb_rects:
		check_rects.append(a["rect"] as Rect2)
	for s in _sfx_rects:
		check_rects.append(s["rect"] as Rect2)
	for q in _qual_rects:
		check_rects.append(q["rect"] as Rect2)
	for r in check_rects:
		if r.has_area():
			if r.position.x < _panel_rect.position.x - 0.5 or r.position.y < _panel_rect.position.y - 0.5 or r.end.x > _panel_rect.end.x + 0.5 or r.end.y > _panel_rect.end.y + 0.5:
				issues.append("child_overflow:%s" % str(r))
	return {
		"ok": issues.is_empty(),
		"overflow_count": issues.size(),
		"panel_rect": _panel_rect,
		"viewport_size": vp,
		"is_compact": _is_compact,
		"issues": issues,
	}


func _sync_from_live_theme() -> void:
	var a_lv := ValleyPocketUiTheme.ambience_volume_level
	if a_lv in ["soft", "medium", "full", "off"]:
		ambience_level = a_lv
	var s_lv := "off" if ValleyPocketUiTheme.sfx_muted else ValleyPocketUiTheme.sfx_volume_level
	if s_lv in ["soft", "medium", "full", "off"]:
		sfx_level = s_lv


func _load_saved_settings(apply_buses: bool = true) -> void:
	if not FileAccess.file_exists(SETTINGS_FILE_PATH):
		return
	var txt := FileAccess.get_file_as_string(SETTINGS_FILE_PATH)
	if txt.is_empty():
		return
	var parsed: Variant = JSON.parse_string(txt)
	if not (parsed is Dictionary):
		return
	var d := parsed as Dictionary
	var a_lv := String(d.get("ambience_volume", "medium")).strip_edges().to_lower()
	if bool(d.get("ambience_muted", false)):
		a_lv = "off"
	if a_lv in ["soft", "medium", "full", "off"]:
		ambience_level = a_lv
	var s_lv := String(d.get("sfx_volume", "medium")).strip_edges().to_lower()
	if bool(d.get("sfx_muted", false)):
		s_lv = "off"
	if s_lv in ["soft", "medium", "full", "off"]:
		sfx_level = s_lv
	var q_md := String(d.get("quality_mode", "quality")).strip_edges().to_lower()
	if q_md in ["quality", "turbo"]:
		quality_mode = q_md
	if apply_buses:
		_apply_audio_buses()


func _save_settings() -> void:
	# Read-merge-write so unrelated keys (e.g. resident_ws_url) in audio_settings.json are never wiped.
	var payload: Dictionary = {}
	if FileAccess.file_exists(SETTINGS_FILE_PATH):
		var existing_raw := FileAccess.get_file_as_string(SETTINGS_FILE_PATH)
		if not existing_raw.is_empty():
			var existing_parsed: Variant = JSON.parse_string(existing_raw)
			if existing_parsed is Dictionary:
				payload = (existing_parsed as Dictionary).duplicate(true)
	payload["ambience_volume"] = ambience_level
	payload["sfx_volume"] = sfx_level
	payload["ambience_muted"] = ambience_level == "off"
	payload["sfx_muted"] = sfx_level == "off"
	payload["quality_mode"] = quality_mode
	var fa := FileAccess.open(SETTINGS_FILE_PATH, FileAccess.WRITE)
	if fa != null:
		fa.store_string(JSON.stringify(payload, "\t"))
		fa.close()


func _apply_audio_buses() -> void:
	ValleyPocketUiTheme.ensure_audio_buses()
	ValleyPocketUiTheme.sfx_muted = (sfx_level == "off")
	ValleyPocketUiTheme.apply_bus_volume_levels(ambience_level, sfx_level)


func _set_ambience_level(level_id: String) -> void:
	if not (level_id in ["soft", "medium", "full", "off"]):
		return
	ambience_level = level_id
	_apply_audio_buses()
	_save_settings()
	ValleyPocketUiTheme.play_sfx("tab", self)
	audio_settings_changed.emit(ambience_level, sfx_level)
	queue_redraw()


func _set_sfx_level(level_id: String) -> void:
	if not (level_id in ["soft", "medium", "full", "off"]):
		return
	sfx_level = level_id
	_apply_audio_buses()
	_save_settings()
	if sfx_level != "off":
		ValleyPocketUiTheme.play_sfx("tab", self)
	audio_settings_changed.emit(ambience_level, sfx_level)
	queue_redraw()


func _set_quality_mode(mode_id: String) -> void:
	if not (mode_id in ["quality", "turbo"]):
		return
	quality_mode = mode_id
	_save_settings()
	ValleyPocketUiTheme.play_sfx("tab", self)
	quality_mode_changed.emit(quality_mode)
	queue_redraw()


func _resident_ids() -> Array[String]:
	var out: Array[String] = []
	if villagers != null:
		if bool(villagers.get("manager_only")):
			out = ["clover", "starter_uchi"]
			var ros_m: Variant = villagers.get("roster")
			if ros_m is Dictionary:
				for k in (ros_m as Dictionary).keys():
					var ks := String(k)
					if not ks.is_empty() and not out.has(ks):
						out.append(ks)
			return out
		var ros: Variant = villagers.get("roster")
		if ros is Dictionary:
			for k in (ros as Dictionary).keys():
				var ks := String(k)
				if not ks.is_empty():
					out.append(ks)
			out.sort()
	if out.is_empty():
		out = ["clover", "starter_uchi"]
	return out


func _selected_resident_id() -> String:
	var ids := _resident_ids()
	if ids.is_empty():
		return "starter_uchi"
	_selected_resident_idx = posmod(_selected_resident_idx, ids.size())
	return ids[_selected_resident_idx]


func _resident_display_name(rid: String) -> String:
	if rid == "clover":
		var pn := String(onboarding.player_name).strip_edges() if onboarding != null else ""
		return pn if not pn.is_empty() else "主角"
	if db != null and db.has_method("get_npc_name"):
		var nm := String(db.call("get_npc_name", rid))
		if not nm.is_empty():
			return nm
	match rid:
		"starter_uchi": return "朝霞"
		"starter_jock": return "阿奔"
		"clover": return "麦麦"
		_: return rid


func _gateway_port() -> int:
	if resident_gateway == null:
		return 0
	for prop in ["active_port", "configured_port", "bound_port", "listen_port"]:
		var pv: Variant = resident_gateway.get(prop)
		if pv != null and int(pv) > 0:
			return int(pv)
	var scr: Variant = resident_gateway.get_script()
	while scr is GDScript:
		var cmap: Dictionary = (scr as GDScript).get_script_constant_map()
		if cmap.has("DEFAULT_PORT") and int(cmap["DEFAULT_PORT"]) > 0:
			return int(cmap["DEFAULT_PORT"])
		scr = (scr as GDScript).get_base_script()
	return 0


func _gateway_listening() -> bool:
	return resident_gateway != null and bool(resident_gateway.get("is_listening"))


func _gateway_ws_connected() -> bool:
	return resident_gateway != null and bool(resident_gateway.get("ws_connected"))


func _gateway_tcp_disabled() -> bool:
	return resident_gateway != null and bool(resident_gateway.get("tcp_disabled_by_flag"))


func _is_session_read_only() -> bool:
	if resident_gateway == null:
		return false
	var ws: Variant = resident_gateway.get("world_session")
	if ws == null:
		return false
	return bool(ws.get("read_only")) or bool(ws.get("commit_unknown_locked"))


func _resident_has_cred(rid: String) -> bool:
	if resident_gateway != null and resident_gateway.has_method("has_credential"):
		return bool(resident_gateway.call("has_credential", rid))
	return false


func _resident_is_online(rid: String) -> bool:
	if resident_gateway != null and resident_gateway.has_method("is_agent_online"):
		return bool(resident_gateway.call("is_agent_online", rid))
	return false


func _issue_token_for_selected() -> void:
	if resident_gateway == null or not resident_gateway.has_method("issue_credential"):
		_feedback_text = "未连接"
		queue_redraw()
		return
	if _is_session_read_only():
		_feedback_text = "只读保护"
		ValleyPocketUiTheme.play_sfx("tab", self)
		queue_redraw()
		return
	var rid := _selected_resident_id()
	var res: Dictionary = resident_gateway.call("issue_credential", rid) as Dictionary
	if bool(res.get("ok", false)):
		if not OS.has_feature("web") and not _gateway_tcp_disabled() and not _gateway_listening():
			var pref_p := _gateway_port()
			if resident_gateway.has_method("start_listening_from_kernel"):
				if pref_p > 0:
					resident_gateway.call("start_listening_from_kernel", pref_p)
				else:
					resident_gateway.call("start_listening_from_kernel")
			elif resident_gateway.has_method("start_listening"):
				if pref_p > 0:
					resident_gateway.call("start_listening", pref_p)
				else:
					resident_gateway.call("start_listening")
		var tok := String(res.get("token", ""))
		var copied := false
		var is_web := OS.has_feature("web")
		if not tok.is_empty() and DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD):
			DisplayServer.clipboard_set(tok)
			copied = is_web or DisplayServer.get_name() != "headless"
		if copied:
			_feedback_text = "已请求复制" if is_web else "已复制"
		elif not tok.is_empty() and resident_gateway.has_method("save_local_token_fallback") and bool(resident_gateway.call("save_local_token_fallback", rid, tok)):
			_feedback_text = "已存本地目录"
		elif not tok.is_empty():
			_feedback_text = "剪贴板受限"
		else:
			_feedback_text = "签发失败"
		ValleyPocketUiTheme.play_sfx("confirm", self)
		gateway_token_issued.emit(rid)
	else:
		_feedback_text = "签发失败"
		ValleyPocketUiTheme.play_sfx("tab", self)
	queue_redraw()


func _revoke_token_for_selected() -> void:
	if resident_gateway == null or not resident_gateway.has_method("revoke_resident"):
		return
	if _is_session_read_only():
		_feedback_text = "只读保护"
		ValleyPocketUiTheme.play_sfx("tab", self)
		queue_redraw()
		return
	var rid := _selected_resident_id()
	if not _resident_has_cred(rid):
		return
	resident_gateway.call("revoke_resident", rid, "user_revoked")
	_feedback_text = "已吊销"
	ValleyPocketUiTheme.play_sfx("tab", self)
	gateway_token_revoked.emit(rid)
	queue_redraw()


func _collect_hit_rects() -> Dictionary:
	var hits: Dictionary = {
		"close": _close_rect,
		"res_prev": _res_prev_rect,
		"res_next": _res_next_rect,
	}
	for a in _amb_rects:
		hits["amb_%s" % String(a["id"])] = a["rect"] as Rect2
	for s in _sfx_rects:
		hits["sfx_%s" % String(s["id"])] = s["rect"] as Rect2
	for q in _qual_rects:
		hits["qual_%s" % String(q["id"])] = q["rect"] as Rect2
	if resident_gateway != null:
		hits["issue"] = _issue_rect
		if _resident_has_cred(_selected_resident_id()):
			hits["revoke"] = _revoke_rect
	return hits


func _compute_layout() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	_layout_dirty = false
	_layout_vp_size = vs
	_tier = M.ui_tier(vs)
	_is_compact = (_tier != M.TIER_DESKTOP)
	var is_large := (_tier == M.TIER_DESKTOP and vs.x >= 760.0 and vs.y >= 480.0)
	var pw: float = minf(vs.x - M.SP_16, 504.0 if _tier == M.TIER_TINY else (548.0 if not is_large else 624.0))
	var ph: float = minf(vs.y - M.SP_16, 344.0 if _tier != M.TIER_DESKTOP else (448.0 if is_large else 384.0))
	var px := roundf((vs.x - pw) * 0.5)
	var py := roundf((vs.y - ph) * 0.5)
	_panel_rect = Rect2(px, py, pw, ph)

	var pad := M.SP_12 if not is_large else M.SP_16
	var hdr_y := py + pad
	var hdr_h := M.H_KEY_SM if not is_large else M.SP_32
	var close_w := 24.0 if _tier == M.TIER_TINY else (32.0 if is_large else 28.0)
	_close_rect = Rect2(px + pw - pad - close_w, hdr_y, close_w, hdr_h)

	var body_y := hdr_y + hdr_h + (M.SP_8 if not is_large else M.SP_12)
	_body_rect = Rect2(px + pad, body_y, pw - pad * 2.0, py + ph - pad - body_y)

	var lpad := M.SP_12 if not is_large else M.SP_16
	var ix := _body_rect.position.x + lpad
	var iw := _body_rect.size.x - lpad * 2.0
	var lbl_w := 48.0 if not is_large else 56.0
	var pill_x0 := ix + lbl_w
	var pill_area_w := iw - lbl_w

	# Section 1: Audio (Ambience & SFX 4-tier pills) — strict t_gap (4/8) < row_gap (8/12) < sec_gap (20/24/32)!
	var y_cur := _body_rect.position.y + (M.SP_12 if _tier != M.TIER_DESKTOP else (M.SP_20 if is_large else M.SP_16))
	y_cur += 20.0 if _tier != M.TIER_DESKTOP else (28.0 if is_large else 24.0)
	var tier_h := M.H_KEY_SM if _tier != M.TIER_DESKTOP else (M.SP_32 if is_large else M.H_KEY_MD)
	var row_gap := M.SP_8 if not is_large else M.SP_12
	var sec_gap := M.SP_20 if _tier != M.TIER_DESKTOP else (M.SP_32 if is_large else M.SP_24)
	var t_gap := M.SP_4 if not is_large else M.SP_8
	var tw := floorf((pill_area_w - t_gap * 3.0) / 4.0)

	_amb_rects.clear()
	for i in range(VOLUME_TIERS.size()):
		_amb_rects.append({
			"id": String(VOLUME_TIERS[i]["id"]),
			"label": String(VOLUME_TIERS[i]["label"]),
			"rect": Rect2(pill_x0 + float(i) * (tw + t_gap), y_cur, tw, tier_h),
		})
	y_cur += tier_h + row_gap

	_sfx_rects.clear()
	for i in range(VOLUME_TIERS.size()):
		_sfx_rects.append({
			"id": String(VOLUME_TIERS[i]["id"]),
			"label": String(VOLUME_TIERS[i]["label"]),
			"rect": Rect2(pill_x0 + float(i) * (tw + t_gap), y_cur, tw, tier_h),
		})
	y_cur += tier_h + sec_gap

	# Section 2: Visual quality mode (2 pills)
	var qh := tier_h
	var qw := floorf((pill_area_w - t_gap) * 0.5)
	_qual_rects.clear()
	for i in range(QUALITY_MODES.size()):
		_qual_rects.append({
			"id": String(QUALITY_MODES[i]["id"]),
			"label": String(QUALITY_MODES[i]["label"]),
			"rect": Rect2(pill_x0 + float(i) * (qw + t_gap), y_cur, qw, qh),
		})
	y_cur += qh + sec_gap

	# Section 3: AI Resident Gateway (header + resident selector + token controls)
	y_cur += 24.0 if _tier != M.TIER_DESKTOP else (32.0 if is_large else 28.0)
	var sel_h := tier_h
	var arr_w := 24.0 if _tier != M.TIER_DESKTOP else (32.0 if is_large else 28.0)
	_res_prev_rect = Rect2(ix, y_cur, arr_w, sel_h)
	_res_next_rect = Rect2(ix + iw - arr_w, y_cur, arr_w, sel_h)
	y_cur += sel_h + row_gap

	var act_h := tier_h
	var rev_w := 64.0 if not is_large else 72.0
	var iss_w := 96.0 if not is_large else 104.0
	_revoke_rect = Rect2(ix + iw - rev_w, y_cur, rev_w, act_h)
	_issue_rect = Rect2(_revoke_rect.position.x - iss_w - M.SP_8, y_cur, iss_w, act_h)


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	_kstate.update(self, event, _collect_hit_rects())
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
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
		for a in _amb_rects:
			if (a["rect"] as Rect2).has_point(mp):
				_set_ambience_level(String(a["id"]))
				accept_event()
				return
		for s in _sfx_rects:
			if (s["rect"] as Rect2).has_point(mp):
				_set_sfx_level(String(s["id"]))
				accept_event()
				return
		for q in _qual_rects:
			if (q["rect"] as Rect2).has_point(mp):
				_set_quality_mode(String(q["id"]))
				accept_event()
				return
		if _res_prev_rect.has_point(mp):
			_selected_resident_idx -= 1
			_feedback_text = ""
			ValleyPocketUiTheme.play_sfx("tab", self)
			queue_redraw()
			accept_event()
			return
		if _res_next_rect.has_point(mp):
			_selected_resident_idx += 1
			_feedback_text = ""
			ValleyPocketUiTheme.play_sfx("tab", self)
			queue_redraw()
			accept_event()
			return
		if _issue_rect.has_point(mp):
			_issue_token_for_selected()
			accept_event()
			return
		if _revoke_rect.has_point(mp):
			_revoke_token_for_selected()
			accept_event()
			return


func _draw() -> void:
	if not is_open:
		return
	if _layout_dirty or _layout_vp_size != size:
		_compute_layout()
	var f := M.get_body_font()
	if f == null:
		return

	draw_rect(Rect2(Vector2.ZERO, size), M.COL_BACKDROP, true)
	M.draw_chassis(self, _panel_rect, true, M.COL_PANEL)

	var is_large := (_tier == M.TIER_DESKTOP and size.x >= 760.0 and size.y >= 480.0)
	var pad := M.SP_12 if not is_large else M.SP_16
	var px := _panel_rect.position.x
	var py := _panel_rect.position.y

	# Clean Header: Rainbow emblem + 8px gap + title + close button on ONE centerline
	var hdr_y := py + pad
	var hdr_h := M.H_KEY_SM if not is_large else M.SP_32
	var emb_h := 10.0 if not is_large else 14.0
	var ew := M.draw_rainbow_emblem(self, Vector2(px + pad, roundf(hdr_y + (hdr_h - (emb_h + 4.0)) * 0.5)), emb_h)
	M.draw_text(self, f, Vector2(px + pad + ew + M.SP_8, M.text_baseline_y(hdr_y, hdr_h, 12)), "系统设置", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)
	M.draw_icon_keycap(self, _close_rect, "close", "", "normal", _kstate.is_pressed("close"), _kstate.is_hovered("close"))

	M.draw_lcd_screen(self, _body_rect, false, true)
	var lpad := M.SP_12 if not is_large else M.SP_16
	var ix := _body_rect.position.x + lpad
	var iw := _body_rect.size.x - lpad * 2.0
	var sec_gap := M.SP_20 if _tier != M.TIER_DESKTOP else (M.SP_32 if is_large else M.SP_24)

	# === Section 1: Audio ===
	var sec1_y := _body_rect.position.y + (12.0 if _tier != M.TIER_DESKTOP else (20.0 if is_large else 16.0))
	var sec1_h := 14.0 if not is_large else 18.0
	M.draw_icon(self, Vector2(ix, roundf(sec1_y + (sec1_h - 12.0) * 0.5)), "music", 12)
	M.draw_text(self, f, Vector2(ix + 18.0, M.text_baseline_y(sec1_y, sec1_h, 12)), "声音", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)

	if not _amb_rects.is_empty():
		var ar0 := _amb_rects[0]["rect"] as Rect2
		M.draw_text(self, f, Vector2(ix, M.text_baseline_y(ar0.position.y, ar0.size.y - 3.0, 12)), "环境", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
		for a in _amb_rects:
			var aid := String(a["id"])
			var active := (aid == ambience_level)
			var ak := "amb_%s" % aid
			M.draw_icon_keycap(self, a["rect"] as Rect2, "", String(a["label"]), "mint" if active else "normal", _kstate.is_pressed(ak), _kstate.is_hovered(ak))

	if not _sfx_rects.is_empty():
		var sr0 := _sfx_rects[0]["rect"] as Rect2
		M.draw_text(self, f, Vector2(ix, M.text_baseline_y(sr0.position.y, sr0.size.y - 3.0, 12)), "音效", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
		for s in _sfx_rects:
			var sid := String(s["id"])
			var active := (sid == sfx_level)
			var sk := "sfx_%s" % sid
			M.draw_icon_keycap(self, s["rect"] as Rect2, "", String(s["label"]), "mint" if active else "normal", _kstate.is_pressed(sk), _kstate.is_hovered(sk))
		var hl1_y := roundf(sr0.end.y + sec_gap * 0.5)
		M.draw_hairline(self, ix, hl1_y, iw)

	# === Section 2: Visual Quality ===
	if not _qual_rects.is_empty():
		var qr0 := _qual_rects[0]["rect"] as Rect2
		var q_face_h := qr0.size.y - 3.0
		M.draw_icon(self, Vector2(ix, roundf(qr0.position.y + (q_face_h - 12.0) * 0.5)), "sparkle", 12)
		M.draw_text(self, f, Vector2(ix + 18.0, M.text_baseline_y(qr0.position.y, q_face_h, 12)), "画质", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
		for q in _qual_rects:
			var qid := String(q["id"])
			var active := (qid == quality_mode)
			var qk := "qual_%s" % qid
			M.draw_icon_keycap(self, q["rect"] as Rect2, "", String(q["label"]), "mint" if active else "normal", _kstate.is_pressed(qk), _kstate.is_hovered(qk))
		var hl2_y := roundf(qr0.end.y + sec_gap * 0.5)
		M.draw_hairline(self, ix, hl2_y, iw)

	# === Section 3: AI Resident Gateway ===
	var sec3_y := _res_prev_rect.position.y - (24.0 if _tier != M.TIER_DESKTOP else (32.0 if is_large else 28.0))
	var sec3_h := 20.0 if not is_large else 24.0
	M.draw_icon(self, Vector2(ix, roundf(sec3_y + (sec3_h - 12.0) * 0.5)), "key_token", 12)
	M.draw_text(self, f, Vector2(ix + 18.0, M.text_baseline_y(sec3_y, sec3_h, 12)), "伙伴接入", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)

	var tcp_on := _gateway_listening()
	var ws_on := _gateway_ws_connected()
	var gw_on := tcp_on or ws_on
	var gw_port := _gateway_port()
	var gw_lbl := "待机"
	if OS.has_feature("web"):
		gw_lbl = "网页桥接 · 在线" if ws_on else "网页桥接 · 待机"
	elif tcp_on and gw_port > 0:
		gw_lbl = ("端口 %d · 双模在线" % gw_port) if ws_on else ("端口 %d · 在线" % gw_port)
	elif ws_on:
		gw_lbl = "远程桥接 · 在线"
	elif _gateway_tcp_disabled():
		gw_lbl = "本地连接已关闭"
	elif gw_port > 0:
		gw_lbl = "端口 %d · 待机" % gw_port
	var gw_min_w := 120.0 if not is_large else 136.0
	var gw_w := clampf(maxf(gw_min_w, M.measure_text_px(gw_lbl, 12) + 6.0 + 6.0 + 22.0), gw_min_w, iw * 0.62)
	var gw_r := Rect2(ix + iw - gw_w, sec3_y, gw_w, sec3_h)
	M._draw_round_box(self, gw_r, Color("#EDF6EE") if gw_on else Color("#F2EDE0"), Color("#A9D2B2") if gw_on else M.COL_RULE, 1, int(roundf(sec3_h * 0.48)))
	var gw_txt := M.fit_text_px(gw_lbl, gw_r.size.x - 28.0, 12)
	var gw_unit_w := 6.0 + 6.0 + M.measure_text_px(gw_txt, 12)
	var gw_ux := roundf(gw_r.position.x + maxf(8.0, (gw_r.size.x - gw_unit_w) * 0.5))
	M.draw_led(self, Vector2(gw_ux, roundf(gw_r.position.y + (gw_r.size.y - 6.0) * 0.5)), gw_on)
	M.draw_text(self, f, Vector2(gw_ux + 12.0, M.text_baseline_y(gw_r.position.y, gw_r.size.y, 12)), gw_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ACCENT_TEXT if gw_on else M.COL_SCREEN_DIM)

	# Resident Selector Row
	var sel_rid := _selected_resident_id()
	var sel_nm := _resident_display_name(sel_rid)
	var is_online := _resident_is_online(sel_rid)
	var has_cred := _resident_has_cred(sel_rid)
	var st_zh := "在线" if is_online else ("待机" if has_cred else "未接入")
	var sel_face_h := _res_prev_rect.size.y - 3.0
	M.draw_icon_keycap(self, _res_prev_rect, "chevron_left", "", "normal", _kstate.is_pressed("res_prev"), _kstate.is_hovered("res_prev"))
	M.draw_icon_keycap(self, _res_next_rect, "chevron_right", "", "normal", _kstate.is_pressed("res_next"), _kstate.is_hovered("res_next"))
	var mid_r := Rect2(_res_prev_rect.end.x + 6.0, _res_prev_rect.position.y, _res_next_rect.position.x - _res_prev_rect.end.x - 12.0, sel_face_h)
	M.draw_cozy_card(self, mid_r, Color("#FAF6EA"), M.COL_RULE, Color(0, 0, 0, 0), 2.5)
	M.draw_icon(self, Vector2(mid_r.position.x + 10.0, roundf(mid_r.position.y + (mid_r.size.y - 12.0) * 0.5)), "users", 12)
	M.draw_led(self, Vector2(mid_r.position.x + 26.0, roundf(mid_r.position.y + (mid_r.size.y - 6.0) * 0.5)), is_online)
	M.draw_text(self, f, Vector2(mid_r.position.x + 38.0, M.text_baseline_y(mid_r.position.y, mid_r.size.y, 12)), M.fit_text_px("%s · %s" % [sel_nm, st_zh], mid_r.size.x - 46.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)

	# Token Status (STRICTLY masked — never reveals raw token plaintext on screen!) + Issue / Revoke Keycaps
	var mask_w := _issue_rect.position.x - ix - 8.0
	var mask_r := Rect2(ix, _issue_rect.position.y, maxf(64.0, mask_w), _issue_rect.size.y - 3.0)
	var status_s := _feedback_text if not _feedback_text.is_empty() else ("••••••••" if has_cred else "未签发")
	M.draw_badge_pill(self, mask_r, "key_token" if has_cred else "terminal", status_s, Color("#EDF6EE") if (not _feedback_text.is_empty() or has_cred) else Color("#F3EFE2"), Color("#A9D2B2") if has_cred else M.COL_RULE, M.COL_ACCENT_TEXT if (not _feedback_text.is_empty() or has_cred) else M.COL_SCREEN_DIM, false)

	var can_issue := resident_gateway != null
	M.draw_icon_keycap(self, _issue_rect, "copy", "签发令牌", "coral" if can_issue else "locked", can_issue and _kstate.is_pressed("issue"), can_issue and _kstate.is_hovered("issue"))
	var can_rev := resident_gateway != null and has_cred
	M.draw_icon_keycap(self, _revoke_rect, "close", "吊销", "normal" if can_rev else "locked", can_rev and _kstate.is_pressed("revoke"), can_rev and _kstate.is_hovered("revoke"))
