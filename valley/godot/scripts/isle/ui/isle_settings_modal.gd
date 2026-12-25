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
const IsleSaveScript = preload("res://scripts/isle/core/isle_save.gd")

signal quality_mode_changed(mode_id: String)
signal reduced_motion_changed(enabled: bool)
signal audio_settings_changed(ambience_level: String, sfx_level: String)
signal free_wardrobe_toggled(enabled: bool)
signal quick_wardrobe_requested()
signal gateway_token_issued(resident_id: String)
signal gateway_token_revoked(resident_id: String)
signal companion_chat_requested()
signal companion_desktop_pet_requested()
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

const MOTION_MODES: Array[Dictionary] = [
	{"id": "standard", "label": "标准"},
	{"id": "reduced", "label": "减弱"},
]

const FREE_WARDROBE_MODES: Array[Dictionary] = [
	{"id": "off", "label": "关闭"},
	{"id": "on", "label": "开启"},
]

var resident_gateway: Variant = null
var villagers: Variant = null
var db: Variant = null
var onboarding: Variant = null
var maibot_companion: Variant = null

var is_open: bool = false
var _active_tab: int = 0 # 0 = 常规设置 & 网关令牌, 1 = 麦麦接入 & 陪伴授权
var ambience_level: String = "medium"
var sfx_level: String = "medium"
var quality_mode: String = "quality"
var reduced_motion: bool = false
var dev_free_wardrobe: bool = false
var _persisted_dev_free_wardrobe: bool = false
var _free_wardrobe_synced_externally: bool = false

var _selected_resident_idx: int = 0
var _feedback_text: String = ""
var _is_compact: bool = false
var _tier: int = M.TIER_DESKTOP
var _kstate: M.KeycapState = M.KeycapState.new()

var _panel_rect: Rect2 = Rect2()
var _close_rect: Rect2 = Rect2()
var _tab_general_rect: Rect2 = Rect2()
var _tab_maibot_rect: Rect2 = Rect2()
var _body_rect: Rect2 = Rect2()
var _amb_rects: Array[Dictionary] = []
var _sfx_rects: Array[Dictionary] = []
var _qual_rects: Array[Dictionary] = []
var _motion_rects: Array[Dictionary] = []
var _free_ward_rects: Array[Dictionary] = []
var _qual_lbl_x: float = 0.0
var _motion_lbl_x: float = 0.0
var _quick_wardrobe_rect: Rect2 = Rect2()
var _sec1_y: float = 0.0
var _sec1_h: float = 16.0
var _hl1_y: float = 0.0
var _hl2_y: float = 0.0
var _sec3_y: float = 0.0
var _sec3_h: float = 20.0
var _res_prev_rect: Rect2 = Rect2()
var _res_next_rect: Rect2 = Rect2()
var _issue_rect: Rect2 = Rect2()
var _revoke_rect: Rect2 = Rect2()
var _layout_dirty: bool = true
var _layout_vp_size: Vector2 = Vector2(-1.0, -1.0)

# Tab 1: MaiBot Host login, Bot selector, resident binding & capability authorizations
var _host_edit: LineEdit = null
var _pass_edit: LineEdit = null
var _mb_host_rect: Rect2 = Rect2()
var _mb_pass_rect: Rect2 = Rect2()
var _mb_login_rect: Rect2 = Rect2()
var _mb_status_rect: Rect2 = Rect2()
var _mb_bot_prev_rect: Rect2 = Rect2()
var _mb_bot_mid_rect: Rect2 = Rect2()
var _mb_bot_next_rect: Rect2 = Rect2()
var _mb_bind_rect: Rect2 = Rect2()
var _mb_connect_rect: Rect2 = Rect2()
var _mb_logout_rect: Rect2 = Rect2()
var _mb_perm_facts_rect: Rect2 = Rect2()
var _mb_perm_actions_rect: Rect2 = Rect2()
var _mb_perm_proactive_rect: Rect2 = Rect2()
var _mb_perm_screen_rect: Rect2 = Rect2()
var _mb_perm_apps_rect: Rect2 = Rect2()
var _mb_revoke_desktop_rect: Rect2 = Rect2()
var _mb_screen_pick_rect: Rect2 = Rect2()
var _mb_confirm_toggle_rect: Rect2 = Rect2()
var _mb_perm_helper_rect: Rect2 = Rect2()
var _mb_open_chat_rect: Rect2 = Rect2()
var _mb_open_pet_rect: Rect2 = Rect2()
var _mb_read_screen_rect: Rect2 = Rect2()
var _mb_token_rect: Rect2 = Rect2()
var _mb_token_revoke_rect: Rect2 = Rect2()


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_ensure_maibot_inputs()
	_load_saved_settings(true)
	resized.connect(_on_resized)


func _ensure_maibot_inputs() -> void:
	if _host_edit != null:
		return
	var pf := M.get_body_font()
	_host_edit = LineEdit.new()
	_host_edit.name = "MaiBotHostEdit"
	_host_edit.visible = false
	_host_edit.max_length = 160
	_host_edit.placeholder_text = "输入 WebUI 地址"
	_host_edit.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	if pf != null:
		_host_edit.add_theme_font_override("font", pf)
	_host_edit.add_theme_font_size_override("font_size", 12)
	_host_edit.add_theme_color_override("font_color", M.COL_SCREEN_INK)
	_host_edit.add_theme_color_override("font_placeholder_color", M.COL_SCREEN_DIM)
	_host_edit.add_theme_color_override("caret_color", M.COL_INK_DEEP)
	_host_edit.add_theme_stylebox_override("normal", M.make_pixel_input_style(false, Color("#FCF9F1"), 6, 3))
	_host_edit.add_theme_stylebox_override("focus", M.make_pixel_input_style(true, Color("#FCF9F1"), 6, 3))
	add_child(_host_edit)

	_pass_edit = LineEdit.new()
	_pass_edit.name = "MaiBotPassEdit"
	_pass_edit.visible = false
	_pass_edit.secret = true
	_pass_edit.max_length = 160
	_pass_edit.placeholder_text = "WebUI 密码"
	_pass_edit.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	if pf != null:
		_pass_edit.add_theme_font_override("font", pf)
	_pass_edit.add_theme_font_size_override("font_size", 12)
	_pass_edit.add_theme_color_override("font_color", M.COL_SCREEN_INK)
	_pass_edit.add_theme_color_override("font_placeholder_color", M.COL_SCREEN_DIM)
	_pass_edit.add_theme_color_override("caret_color", M.COL_INK_DEEP)
	_pass_edit.add_theme_stylebox_override("normal", M.make_pixel_input_style(false, Color("#FCF9F1"), 6, 3))
	_pass_edit.add_theme_stylebox_override("focus", M.make_pixel_input_style(true, Color("#FCF9F1"), 6, 3))
	_pass_edit.text_submitted.connect(func(_t: String) -> void: _trigger_maibot_login())
	add_child(_pass_edit)


func _on_resized() -> void:
	if is_open:
		_compute_layout()
		queue_redraw()


func setup(p_gateway: Variant = null, p_villagers: Variant = null, p_db: Variant = null, p_onboarding: Variant = null, p_companion: Variant = null) -> void:
	resident_gateway = p_gateway
	villagers = p_villagers
	db = p_db
	onboarding = p_onboarding
	if p_companion != null:
		set_maibot_companion(p_companion)
	if is_open:
		_compute_layout()
		queue_redraw()


func set_maibot_companion(p_companion: Variant) -> void:
	if maibot_companion == p_companion:
		return
	maibot_companion = p_companion
	if maibot_companion != null:
		if maibot_companion.has_signal("status_changed") and not maibot_companion.status_changed.is_connected(_on_maibot_changed):
			maibot_companion.status_changed.connect(_on_maibot_changed)
		if maibot_companion.has_signal("bots_changed") and not maibot_companion.bots_changed.is_connected(_on_maibot_bots_changed):
			maibot_companion.bots_changed.connect(_on_maibot_bots_changed)
		if maibot_companion.has_signal("permissions_changed") and not maibot_companion.permissions_changed.is_connected(_on_maibot_simple_changed):
			maibot_companion.permissions_changed.connect(_on_maibot_simple_changed)
		if maibot_companion.has_signal("login_finished") and not maibot_companion.login_finished.is_connected(_on_maibot_login_finished):
			maibot_companion.login_finished.connect(_on_maibot_login_finished)
		if maibot_companion.has_signal("screen_state_changed") and not maibot_companion.screen_state_changed.is_connected(_on_maibot_screen_changed):
			maibot_companion.screen_state_changed.connect(_on_maibot_screen_changed)


func _on_maibot_changed(_s: Variant = null, _d: Variant = null) -> void:
	if is_open:
		_sync_maibot_input_visibility()
		queue_redraw()


func _on_maibot_bots_changed(_b: Variant = null) -> void:
	if is_open:
		queue_redraw()


func _on_maibot_simple_changed() -> void:
	if is_open:
		queue_redraw()


func _on_maibot_login_finished(ok: bool, err_text: String) -> void:
	_feedback_text = "登录成功" if ok else err_text
	if is_open:
		_sync_maibot_input_visibility()
		queue_redraw()


func _on_maibot_screen_changed(_en: Variant = null, _rd: Variant = null, err_text: String = "") -> void:
	if not err_text.is_empty():
		_feedback_text = err_text
	if is_open:
		queue_redraw()


func open_modal(initial_tab: String = "") -> void:
	_ensure_maibot_inputs()
	_load_saved_settings(false)
	_sync_from_live_theme()
	_feedback_text = ""
	_active_tab = 1 if initial_tab == "maibot" else 0
	is_open = true
	visible = true
	_kstate.reset(self)
	if _host_edit != null and maibot_companion != null:
		_host_edit.text = String(maibot_companion.get("host_address"))
	if _pass_edit != null:
		_pass_edit.clear()
	_compute_layout()
	_sync_maibot_input_visibility()
	IsleMotionScript.animate_modal_open(self)
	ValleyPocketUiTheme.play_sfx("open", self)
	queue_redraw()


func set_active_tab(tab_idx: int) -> void:
	var next_t := 1 if tab_idx == 1 else 0
	if _active_tab == next_t:
		return
	_active_tab = next_t
	_feedback_text = ""
	if _active_tab == 1 and _host_edit != null and maibot_companion != null and _host_edit.text.strip_edges().is_empty():
		_host_edit.text = String(maibot_companion.get("host_address"))
	_compute_layout()
	_sync_maibot_input_visibility()
	ValleyPocketUiTheme.play_sfx("tab", self)
	queue_redraw()


func _sync_maibot_input_visibility() -> void:
	var show_inputs := is_open and _active_tab == 1
	var can_edit := true
	if maibot_companion != null:
		var logging := bool(maibot_companion.get("logging_in"))
		var cli: Variant = maibot_companion.get("client")
		var active_conn := cli != null and bool(cli.call("is_connecting_or_active"))
		can_edit = (not logging) and (not active_conn)
	if _host_edit != null:
		_host_edit.visible = show_inputs
		_host_edit.editable = can_edit
	if _pass_edit != null:
		_pass_edit.visible = show_inputs
		_pass_edit.editable = can_edit


func close_modal() -> void:
	if not is_open:
		return
	is_open = false
	_kstate.reset(self)
	if _host_edit != null:
		_host_edit.release_focus()
		_host_edit.visible = false
	if _pass_edit != null:
		_pass_edit.clear()
		_pass_edit.release_focus()
		_pass_edit.visible = false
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
	var check_rects: Array[Rect2] = [_close_rect, _tab_general_rect, _tab_maibot_rect, _body_rect]
	var overlap_rects: Array[Rect2] = [_close_rect, _tab_general_rect, _tab_maibot_rect]
	if _active_tab == 0:
		check_rects.append_array([_res_prev_rect, _res_next_rect, _issue_rect, _revoke_rect])
		overlap_rects.append_array([_res_prev_rect, _res_next_rect, _issue_rect, _revoke_rect])
		for a in _amb_rects:
			check_rects.append(a["rect"] as Rect2)
			overlap_rects.append(a["rect"] as Rect2)
		for s in _sfx_rects:
			check_rects.append(s["rect"] as Rect2)
			overlap_rects.append(s["rect"] as Rect2)
		for q in _qual_rects:
			check_rects.append(q["rect"] as Rect2)
			overlap_rects.append(q["rect"] as Rect2)
		for mr in _motion_rects:
			check_rects.append(mr["rect"] as Rect2)
			overlap_rects.append(mr["rect"] as Rect2)
		for fw in _free_ward_rects:
			check_rects.append(fw["rect"] as Rect2)
			overlap_rects.append(fw["rect"] as Rect2)
		if _quick_wardrobe_rect.has_area():
			check_rects.append(_quick_wardrobe_rect)
			overlap_rects.append(_quick_wardrobe_rect)
	else:
		var mb_rects: Array[Rect2] = [
			_mb_host_rect, _mb_pass_rect, _mb_login_rect, _mb_status_rect,
			_mb_bot_prev_rect, _mb_bot_mid_rect, _mb_bot_next_rect, _mb_bind_rect, _mb_connect_rect, _mb_logout_rect,
			_mb_perm_facts_rect, _mb_perm_actions_rect, _mb_perm_proactive_rect,
			_mb_perm_screen_rect, _mb_perm_apps_rect, _mb_revoke_desktop_rect,
			_mb_screen_pick_rect, _mb_confirm_toggle_rect, _mb_perm_helper_rect,
			_mb_open_chat_rect, _mb_open_pet_rect, _mb_read_screen_rect, _mb_token_rect, _mb_token_revoke_rect,
		]
		check_rects.append_array(mb_rects)
		overlap_rects.append_array(mb_rects)
	for r in check_rects:
		if r.has_area():
			if r.position.x < _panel_rect.position.x - 0.5 or r.position.y < _panel_rect.position.y - 0.5 or r.end.x > _panel_rect.end.x + 0.5 or r.end.y > _panel_rect.end.y + 0.5:
				issues.append("child_overflow:%s" % str(r))
	var overlaps := 0
	for i in range(overlap_rects.size()):
		if not overlap_rects[i].has_area():
			continue
		for j in range(i + 1, overlap_rects.size()):
			if overlap_rects[j].has_area() and overlap_rects[i].grow(-0.5).intersects(overlap_rects[j].grow(-0.5)):
				overlaps += 1
				issues.append("overlap:%d_%d" % [i, j])
	return {
		"ok": issues.is_empty() and overlaps == 0,
		"overflow_count": issues.size(),
		"internal_overlaps": overlaps,
		"active_tab": _active_tab,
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


static func has_free_wardrobe_launch_flag(extra_args: PackedStringArray = PackedStringArray()) -> bool:
	var sources: Array[PackedStringArray] = [
		extra_args,
		OS.get_cmdline_user_args(),
		OS.get_cmdline_args(),
	]
	for src in sources:
		for raw_a in src:
			var a := String(raw_a).strip_edges()
			if a == "--free-wardrobe" or a == "--dev-mode":
				return true
	var env_v := OS.get_environment("MAIVALLEY_FREE_WARDROBE").strip_edges().to_lower()
	if env_v in ["1", "true"]:
		return true
	if OS.has_feature("web"):
		var raw_web: Variant = JavaScriptBridge.eval("""
			(function(){
				try {
					var sp = new URLSearchParams((window.location && window.location.search) ? window.location.search : '');
					if (sp.has('free_wardrobe')) {
						var q = String(sp.get('free_wardrobe') || '').trim().toLowerCase();
						if (q === '1' || q === 'true' || q === 'yes' || q === 'on') return '1';
						if (q === '0' || q === 'false' || q === 'no' || q === 'off') return '0';
					}
					var cfg = (window.MAIVALLEY_CONFIG && typeof window.MAIVALLEY_CONFIG === 'object') ? window.MAIVALLEY_CONFIG : {};
					var c = cfg.freeWardrobe !== undefined ? cfg.freeWardrobe : cfg.free_wardrobe;
					if (c === true || c === 1 || String(c || '').trim().toLowerCase() === 'true' || String(c || '').trim().toLowerCase() === '1') return '1';
					return '0';
				} catch (_e) {
					return '0';
				}
			})();
		""", true)
		if String(raw_web).strip_edges().to_lower() in ["1", "true"]:
			return true
	return false


static func read_persisted_free_wardrobe() -> bool:
	if not FileAccess.file_exists(SETTINGS_FILE_PATH):
		return false
	var txt := FileAccess.get_file_as_string(SETTINGS_FILE_PATH)
	if txt.is_empty():
		return false
	var parsed: Variant = JSON.parse_string(txt)
	if parsed is Dictionary:
		return bool((parsed as Dictionary).get("dev_free_wardrobe", false))
	return false


static func persist_free_wardrobe_setting(enabled: bool) -> void:
	var payload: Dictionary = {}
	if FileAccess.file_exists(SETTINGS_FILE_PATH):
		var existing_raw := FileAccess.get_file_as_string(SETTINGS_FILE_PATH)
		if not existing_raw.is_empty():
			var existing_parsed: Variant = JSON.parse_string(existing_raw)
			if existing_parsed is Dictionary:
				payload = (existing_parsed as Dictionary).duplicate(true)
	payload["dev_free_wardrobe"] = enabled
	var fa := FileAccess.open(SETTINGS_FILE_PATH, FileAccess.WRITE)
	if fa != null:
		fa.store_string(JSON.stringify(payload, "\t"))
		fa.close()
		IsleSaveScript.sync_web_idbfs("audio_settings")


func sync_free_wardrobe_state(enabled: bool, persisted_sync: bool = false) -> void:
	dev_free_wardrobe = enabled
	_free_wardrobe_synced_externally = true
	if persisted_sync:
		_persisted_dev_free_wardrobe = enabled
	if is_open:
		_compute_layout()
		queue_redraw()


func _can_show_quick_wardrobe() -> bool:
	return dev_free_wardrobe and onboarding != null and String(onboarding.phase) == "active"


func _load_saved_settings(apply_buses: bool = true) -> void:
	var has_saved_fw := false
	var has_saved_rm := false
	if FileAccess.file_exists(SETTINGS_FILE_PATH):
		var txt := FileAccess.get_file_as_string(SETTINGS_FILE_PATH)
		if not txt.is_empty():
			var parsed: Variant = JSON.parse_string(txt)
			if parsed is Dictionary:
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
				if d.has("reduced_motion"):
					has_saved_rm = true
					reduced_motion = bool(d.get("reduced_motion", false))
				if d.has("dev_free_wardrobe"):
					has_saved_fw = true
					_persisted_dev_free_wardrobe = bool(d.get("dev_free_wardrobe", false))
					if not _free_wardrobe_synced_externally:
						dev_free_wardrobe = _persisted_dev_free_wardrobe
	if has_saved_rm:
		IsleMotionScript.reduced_motion = reduced_motion
	elif apply_buses:
		reduced_motion = IsleMotionScript.reduced_motion or IsleMotionScript.detect_system_reduced_motion()
		IsleMotionScript.reduced_motion = reduced_motion
	else:
		reduced_motion = IsleMotionScript.reduced_motion
	if not has_saved_fw:
		_persisted_dev_free_wardrobe = false
		if apply_buses and not _free_wardrobe_synced_externally:
			dev_free_wardrobe = false
	if apply_buses:
		if not _free_wardrobe_synced_externally and has_free_wardrobe_launch_flag():
			dev_free_wardrobe = true
		_apply_audio_buses()


func _save_settings(write_free_wardrobe: bool = false) -> void:
	# Read-merge-write so unrelated keys (e.g. resident_ws_url) in audio_settings.json are never wiped.
	# Session-only CLI/env free-wardrobe overrides never pollute persisted dev_free_wardrobe unless explicitly toggled.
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
	payload["reduced_motion"] = reduced_motion
	if write_free_wardrobe:
		payload["dev_free_wardrobe"] = _persisted_dev_free_wardrobe
	else:
		payload["dev_free_wardrobe"] = bool(payload.get("dev_free_wardrobe", _persisted_dev_free_wardrobe))
	var fa := FileAccess.open(SETTINGS_FILE_PATH, FileAccess.WRITE)
	if fa != null:
		fa.store_string(JSON.stringify(payload, "\t"))
		fa.close()
		IsleSaveScript.sync_web_idbfs("audio_settings")


func set_free_wardrobe_enabled(enabled: bool, emit_change: bool = true) -> void:
	dev_free_wardrobe = enabled
	_persisted_dev_free_wardrobe = enabled
	_free_wardrobe_synced_externally = false
	_save_settings(true)
	if is_open:
		_compute_layout()
		queue_redraw()
	if emit_change:
		ValleyPocketUiTheme.play_sfx("tab", self)
		free_wardrobe_toggled.emit(dev_free_wardrobe)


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


func _set_reduced_motion(enabled: bool) -> void:
	reduced_motion = enabled
	IsleMotionScript.reduced_motion = reduced_motion
	_save_settings()
	ValleyPocketUiTheme.play_sfx("tab", self)
	reduced_motion_changed.emit(reduced_motion)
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


func _ensure_gateway_listening_for_token() -> void:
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
		_ensure_gateway_listening_for_token()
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


func _bound_companion_resident_id() -> String:
	var rid := String(maibot_companion.get("bound_resident_id")) if maibot_companion != null else _selected_resident_id()
	if rid.strip_edges().is_empty():
		rid = _selected_resident_id()
	return rid


func _resident_has_companion_cred(rid: String) -> bool:
	if resident_gateway != null and resident_gateway.has_method("has_companion_credential"):
		return bool(resident_gateway.call("has_companion_credential", rid))
	return false


func _issue_companion_token_for_bound() -> void:
	if resident_gateway == null or not resident_gateway.has_method("issue_companion_credential"):
		_feedback_text = "未连接"
		queue_redraw()
		return
	if _is_session_read_only():
		_feedback_text = "只读保护"
		ValleyPocketUiTheme.play_sfx("tab", self)
		queue_redraw()
		return
	var rid := _bound_companion_resident_id()
	var res: Dictionary = resident_gateway.call("issue_companion_credential", rid) as Dictionary
	if bool(res.get("ok", false)):
		_ensure_gateway_listening_for_token()
		var tok := String(res.get("token", ""))
		var copied := false
		var is_web := OS.has_feature("web")
		if not tok.is_empty() and DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD):
			DisplayServer.clipboard_set(tok)
			copied = is_web or DisplayServer.get_name() != "headless"
		if copied:
			_feedback_text = "伴侣令牌已请求复制" if is_web else "伴侣令牌已复制"
		elif not tok.is_empty() and resident_gateway.has_method("save_local_companion_token_fallback") and bool(resident_gateway.call("save_local_companion_token_fallback", rid, tok)):
			_feedback_text = "伴侣令牌已存本地目录"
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


func _revoke_companion_token_for_bound() -> void:
	if resident_gateway == null or not resident_gateway.has_method("revoke_companion_credential"):
		return
	if _is_session_read_only():
		_feedback_text = "只读保护"
		ValleyPocketUiTheme.play_sfx("tab", self)
		queue_redraw()
		return
	var rid := _bound_companion_resident_id()
	if not _resident_has_companion_cred(rid):
		return
	resident_gateway.call("revoke_companion_credential", rid, "user_revoked")
	_feedback_text = "伴侣令牌已吊销"
	ValleyPocketUiTheme.play_sfx("tab", self)
	gateway_token_revoked.emit(rid)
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


func _trigger_maibot_login() -> void:
	if maibot_companion == null or _host_edit == null or _pass_edit == null:
		return
	var addr := _host_edit.text.strip_edges()
	var pwd := _pass_edit.text
	_pass_edit.clear()
	_feedback_text = "正在登录"
	var res: Dictionary = maibot_companion.call("login", addr, pwd) as Dictionary
	if not bool(res.get("ok", false)):
		_feedback_text = String(res.get("error", "登录失败"))
		ValleyPocketUiTheme.play_sfx("deny", self)
	else:
		ValleyPocketUiTheme.play_sfx("confirm", self)
	_sync_maibot_input_visibility()
	queue_redraw()


func _cycle_maibot_bot(step: int) -> void:
	if maibot_companion == null:
		return
	var blist: Array = maibot_companion.get("bots") as Array
	if blist.is_empty():
		return
	var cur_id := String(maibot_companion.get("selected_bot_id"))
	var idx := 0
	for i in range(blist.size()):
		if String((blist[i] as Dictionary).get("id", "")) == cur_id:
			idx = i
			break
	var next_idx := posmod(idx + step, blist.size())
	var next_id := String((blist[next_idx] as Dictionary).get("id", ""))
	maibot_companion.call("select_bot", next_id)
	ValleyPocketUiTheme.play_sfx("tab", self)
	queue_redraw()


func _toggle_maibot_bind_resident() -> void:
	if maibot_companion == null:
		return
	var cur_r := String(maibot_companion.get("bound_resident_id"))
	var next_r := "starter_uchi" if cur_r == "clover" else "clover"
	maibot_companion.call("set_bound_resident", next_r)
	if _host_edit != null:
		_host_edit.text = String(maibot_companion.get("host_address"))
	_feedback_text = "已切换绑定角色"
	ValleyPocketUiTheme.play_sfx("tab", self)
	_sync_maibot_input_visibility()
	queue_redraw()


func _toggle_maibot_connection() -> void:
	if maibot_companion == null:
		return
	var cli: Variant = maibot_companion.get("client")
	var active := cli != null and bool(cli.call("is_connecting_or_active"))
	if active:
		maibot_companion.call("disconnect_companion")
		_feedback_text = "已断开连接"
		ValleyPocketUiTheme.play_sfx("tab", self)
	else:
		var res: Dictionary = maibot_companion.call("connect_companion") as Dictionary
		if bool(res.get("ok", false)):
			_feedback_text = "正在连接"
			ValleyPocketUiTheme.play_sfx("confirm", self)
		else:
			_feedback_text = String(res.get("error", "连接失败"))
			ValleyPocketUiTheme.play_sfx("deny", self)
	_sync_maibot_input_visibility()
	queue_redraw()


func _collect_hit_rects() -> Dictionary:
	var hits: Dictionary = {
		"close": _close_rect,
		"tab_general": _tab_general_rect,
		"tab_maibot": _tab_maibot_rect,
	}
	if _active_tab == 0:
		hits["res_prev"] = _res_prev_rect
		hits["res_next"] = _res_next_rect
		for a in _amb_rects:
			hits["amb_%s" % String(a["id"])] = a["rect"] as Rect2
		for s in _sfx_rects:
			hits["sfx_%s" % String(s["id"])] = s["rect"] as Rect2
		for q in _qual_rects:
			hits["qual_%s" % String(q["id"])] = q["rect"] as Rect2
		for mr in _motion_rects:
			hits["mot_%s" % String(mr["id"])] = mr["rect"] as Rect2
		for fw in _free_ward_rects:
			hits["fw_%s" % String(fw["id"])] = fw["rect"] as Rect2
		if _quick_wardrobe_rect.has_area():
			hits["quick_wardrobe"] = _quick_wardrobe_rect
		if resident_gateway != null:
			hits["issue"] = _issue_rect
			if _resident_has_cred(_selected_resident_id()):
				hits["revoke"] = _revoke_rect
	else:
		hits["mb_login"] = _mb_login_rect
		hits["mb_bot_prev"] = _mb_bot_prev_rect
		hits["mb_bot_next"] = _mb_bot_next_rect
		hits["mb_bind"] = _mb_bind_rect
		hits["mb_connect"] = _mb_connect_rect
		hits["mb_logout"] = _mb_logout_rect
		hits["mb_perm_facts"] = _mb_perm_facts_rect
		hits["mb_perm_actions"] = _mb_perm_actions_rect
		hits["mb_perm_proactive"] = _mb_perm_proactive_rect
		hits["mb_perm_screen"] = _mb_perm_screen_rect
		hits["mb_perm_apps"] = _mb_perm_apps_rect
		hits["mb_revoke_desktop"] = _mb_revoke_desktop_rect
		hits["mb_screen_pick"] = _mb_screen_pick_rect
		hits["mb_confirm_toggle"] = _mb_confirm_toggle_rect
		hits["mb_perm_helper"] = _mb_perm_helper_rect
		hits["mb_open_chat"] = _mb_open_chat_rect
		hits["mb_open_pet"] = _mb_open_pet_rect
		hits["mb_read_screen"] = _mb_read_screen_rect
		hits["mb_token"] = _mb_token_rect
		if _resident_has_companion_cred(_bound_companion_resident_id()):
			hits["mb_token_revoke"] = _mb_token_revoke_rect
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
	var is_ultra_compact := (vs.y < 320.0)
	var pw: float = minf(vs.x - (M.SP_8 if is_ultra_compact else M.SP_16), 504.0 if _tier == M.TIER_TINY else (548.0 if not is_large else 624.0))
	var ph: float = minf(vs.y - (M.SP_8 if is_ultra_compact else M.SP_16), 344.0 if _tier != M.TIER_DESKTOP else (448.0 if is_large else 384.0))
	var px := roundf((vs.x - pw) * 0.5)
	var py := roundf((vs.y - ph) * 0.5)
	_panel_rect = Rect2(px, py, pw, ph)

	var pad := M.SP_8 if is_ultra_compact else (M.SP_12 if not is_large else M.SP_16)
	var hdr_y := py + pad
	var hdr_h := 20.0 if is_ultra_compact else (M.H_KEY_SM if not is_large else M.SP_32)
	var close_w := 22.0 if is_ultra_compact else (24.0 if _tier == M.TIER_TINY else (32.0 if is_large else 28.0))
	_close_rect = Rect2(px + pw - pad - close_w, hdr_y, close_w, hdr_h)
	var tab_mb_w := 88.0 if is_ultra_compact else (94.0 if not is_large else 106.0)
	var tab_gen_w := 48.0 if is_ultra_compact else (54.0 if not is_large else 62.0)
	_tab_maibot_rect = Rect2(_close_rect.position.x - (M.SP_4 if is_ultra_compact else M.SP_8) - tab_mb_w, hdr_y, tab_mb_w, hdr_h)
	_tab_general_rect = Rect2(_tab_maibot_rect.position.x - M.SP_4 - tab_gen_w, hdr_y, tab_gen_w, hdr_h)

	var body_y := hdr_y + hdr_h + (M.SP_4 if is_ultra_compact else (M.SP_8 if not is_large else M.SP_12))
	_body_rect = Rect2(px + pad, body_y, pw - pad * 2.0, py + ph - pad - body_y)

	var lpad := M.SP_8 if is_ultra_compact else (M.SP_12 if not is_large else M.SP_16)
	var ix := _body_rect.position.x + lpad
	var iw := _body_rect.size.x - lpad * 2.0
	var lbl_w := 56.0 if not is_large else 64.0
	var pill_x0 := ix + lbl_w
	var pill_area_w := iw - lbl_w

	# Section 1: Audio (Ambience & SFX 4-tier pills) — strict t_gap < row_gap < sec_gap, zero overflow across 1320x828..440x276!
	var top_pad := 4.0 if is_ultra_compact else (8.0 if _tier != M.TIER_DESKTOP else (16.0 if is_large else 10.0))
	_sec1_y = _body_rect.position.y + top_pad
	_sec1_h = 14.0 if is_ultra_compact else (16.0 if not is_large else 20.0)
	var y_cur := _sec1_y + _sec1_h + (2.0 if is_ultra_compact else (4.0 if not is_large else 6.0))
	var tier_h := 22.0 if is_ultra_compact else (M.H_KEY_SM if _tier != M.TIER_DESKTOP else M.H_KEY_MD)
	var row_gap := 4.0 if is_ultra_compact else (6.0 if not is_large else 10.0)
	var sec_gap := 8.0 if is_ultra_compact else (14.0 if _tier != M.TIER_DESKTOP else (22.0 if is_large else 16.0))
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
	_hl1_y = roundf(y_cur + tier_h + sec_gap * 0.5)
	y_cur += tier_h + sec_gap

	# Section 2: Visual quality mode (2 pills), Motion preference (2 pills) & Developer Free Wardrobe row
	var qh := tier_h
	_qual_rects.clear()
	_motion_rects.clear()
	if is_ultra_compact:
		var mid_split_gap := 10.0
		var half_w := floorf((iw - mid_split_gap) * 0.5)
		var sub_lbl_w := 44.0
		var sub_pw := floorf((half_w - sub_lbl_w - t_gap) * 0.5)
		_qual_lbl_x = ix
		var q_px0 := _qual_lbl_x + sub_lbl_w
		for i in range(QUALITY_MODES.size()):
			_qual_rects.append({
				"id": String(QUALITY_MODES[i]["id"]),
				"label": String(QUALITY_MODES[i]["label"]),
				"rect": Rect2(q_px0 + float(i) * (sub_pw + t_gap), y_cur, sub_pw, qh),
			})
		_motion_lbl_x = ix + half_w + mid_split_gap
		var m_px0 := _motion_lbl_x + sub_lbl_w
		for i in range(MOTION_MODES.size()):
			_motion_rects.append({
				"id": String(MOTION_MODES[i]["id"]),
				"label": String(MOTION_MODES[i]["label"]),
				"rect": Rect2(m_px0 + float(i) * (sub_pw + t_gap), y_cur, sub_pw, qh),
			})
		y_cur += qh + row_gap
	else:
		var qw := floorf((pill_area_w - t_gap) * 0.5)
		_qual_lbl_x = ix
		for i in range(QUALITY_MODES.size()):
			_qual_rects.append({
				"id": String(QUALITY_MODES[i]["id"]),
				"label": String(QUALITY_MODES[i]["label"]),
				"rect": Rect2(pill_x0 + float(i) * (qw + t_gap), y_cur, qw, qh),
			})
		y_cur += qh + row_gap
		_motion_lbl_x = ix
		for i in range(MOTION_MODES.size()):
			_motion_rects.append({
				"id": String(MOTION_MODES[i]["id"]),
				"label": String(MOTION_MODES[i]["label"]),
				"rect": Rect2(pill_x0 + float(i) * (qw + t_gap), y_cur, qw, qh),
			})
		y_cur += qh + row_gap

	_free_ward_rects.clear()
	var show_quick := _can_show_quick_wardrobe()
	if show_quick:
		var quick_w := 86.0 if is_ultra_compact else (92.0 if not is_large else 108.0)
		var fw_w := floorf((pill_area_w - quick_w - t_gap * 2.0) * 0.5)
		for i in range(FREE_WARDROBE_MODES.size()):
			_free_ward_rects.append({
				"id": String(FREE_WARDROBE_MODES[i]["id"]),
				"label": String(FREE_WARDROBE_MODES[i]["label"]),
				"rect": Rect2(pill_x0 + float(i) * (fw_w + t_gap), y_cur, fw_w, qh),
			})
		_quick_wardrobe_rect = Rect2(pill_x0 + (fw_w + t_gap) * 2.0, y_cur, pill_area_w - (fw_w + t_gap) * 2.0, qh)
	else:
		var fw_w2 := floorf((pill_area_w - t_gap) * 0.5)
		for i in range(FREE_WARDROBE_MODES.size()):
			_free_ward_rects.append({
				"id": String(FREE_WARDROBE_MODES[i]["id"]),
				"label": String(FREE_WARDROBE_MODES[i]["label"]),
				"rect": Rect2(pill_x0 + float(i) * (fw_w2 + t_gap), y_cur, fw_w2, qh),
			})
		_quick_wardrobe_rect = Rect2()
	_hl2_y = roundf(y_cur + qh + sec_gap * 0.5)
	y_cur += qh + sec_gap

	# Section 3: AI Resident Gateway (header + resident selector + token controls)
	_sec3_y = y_cur
	_sec3_h = 16.0 if is_ultra_compact else (18.0 if not is_large else 22.0)
	y_cur = _sec3_y + _sec3_h + (2.0 if is_ultra_compact else (4.0 if not is_large else 6.0))
	var sel_h := tier_h
	var arr_w := 22.0 if is_ultra_compact else (24.0 if _tier != M.TIER_DESKTOP else (32.0 if is_large else 28.0))
	_res_prev_rect = Rect2(ix, y_cur, arr_w, sel_h)
	_res_next_rect = Rect2(ix + iw - arr_w, y_cur, arr_w, sel_h)
	y_cur += sel_h + row_gap

	var act_h := tier_h
	var rev_w := 56.0 if is_ultra_compact else (64.0 if not is_large else 72.0)
	var iss_w := 88.0 if is_ultra_compact else (96.0 if not is_large else 104.0)
	_revoke_rect = Rect2(ix + iw - rev_w, y_cur, rev_w, act_h)
	_issue_rect = Rect2(_revoke_rect.position.x - iss_w - (M.SP_4 if is_ultra_compact else M.SP_8), y_cur, iss_w, act_h)

	# === Tab 1: MaiBot Host Login, Bot Binding, Capability Authorizations & Quick Actions ===
	var mb_row_h := M.H_KEY_SM if _tier != M.TIER_DESKTOP else M.H_KEY_MD
	var mb_gap := 6.0 if not is_large else 10.0
	var mb_y := _body_rect.position.y + (8.0 if not is_large else 14.0)
	var gap_x := 6.0

	# Row 1: [WebUI Address LineEdit] [Password LineEdit] [登录] [Status Pill]
	var st_w := 88.0 if not is_large else 104.0
	var log_w := 56.0 if not is_large else 64.0
	var rem_r1 := iw - st_w - log_w - gap_x * 3.0
	var host_w := floorf(rem_r1 * 0.60)
	var pass_w := rem_r1 - host_w
	_mb_host_rect = Rect2(ix, mb_y, host_w, mb_row_h)
	_mb_pass_rect = Rect2(_mb_host_rect.end.x + gap_x, mb_y, pass_w, mb_row_h)
	_mb_login_rect = Rect2(_mb_pass_rect.end.x + gap_x, mb_y, log_w, mb_row_h)
	_mb_status_rect = Rect2(_mb_login_rect.end.x + gap_x, mb_y + 1.0, st_w, mb_row_h - 2.0)
	mb_y += mb_row_h + mb_gap

	# Row 2: [◀ Bot ▶] [绑定角色] [连接/断开] [登出]
	var lo_w := 50.0 if not is_large else 56.0
	var conn_w := 64.0 if not is_large else 72.0
	var bind_w := 102.0 if not is_large else 120.0
	var bot_area_w := iw - lo_w - conn_w - bind_w - gap_x * 3.0
	var b_arr := 22.0 if not is_large else 26.0
	_mb_bot_prev_rect = Rect2(ix, mb_y, b_arr, mb_row_h)
	_mb_bot_mid_rect = Rect2(_mb_bot_prev_rect.end.x + 2.0, mb_y, maxf(48.0, bot_area_w - b_arr * 2.0 - 4.0), mb_row_h - 3.0)
	_mb_bot_next_rect = Rect2(ix + bot_area_w - b_arr, mb_y, b_arr, mb_row_h)
	_mb_bind_rect = Rect2(ix + bot_area_w + gap_x, mb_y, bind_w, mb_row_h)
	_mb_connect_rect = Rect2(_mb_bind_rect.end.x + gap_x, mb_y, conn_w, mb_row_h)
	_mb_logout_rect = Rect2(_mb_connect_rect.end.x + gap_x, mb_y, lo_w, mb_row_h)
	mb_y += mb_row_h + (22.0 if not is_large else 30.0)

	# Row 3: Island capabilities [岛上实况] [行动授权] [主动分享]
	var p3_w := floorf((iw - gap_x * 2.0) / 3.0)
	_mb_perm_facts_rect = Rect2(ix, mb_y, p3_w, mb_row_h)
	_mb_perm_actions_rect = Rect2(_mb_perm_facts_rect.end.x + gap_x, mb_y, p3_w, mb_row_h)
	_mb_perm_proactive_rect = Rect2(_mb_perm_actions_rect.end.x + gap_x, mb_y, iw - p3_w * 2.0 - gap_x * 2.0, mb_row_h)
	mb_y += mb_row_h + mb_gap

	# Row 4: Desktop perception [屏幕感知] [应用感知] [撤回桌面权限]
	_mb_perm_screen_rect = Rect2(ix, mb_y, p3_w, mb_row_h)
	_mb_perm_apps_rect = Rect2(_mb_perm_screen_rect.end.x + gap_x, mb_y, p3_w, mb_row_h)
	_mb_revoke_desktop_rect = Rect2(_mb_perm_apps_rect.end.x + gap_x, mb_y, iw - p3_w * 2.0 - gap_x * 2.0, mb_row_h)
	mb_y += mb_row_h + mb_gap

	# Row 4b: Desktop options [截屏:主屏/屏N] [发前确认:开/关] [录屏权限(macOS) / 分享应用]
	_mb_screen_pick_rect = Rect2(ix, mb_y, p3_w, mb_row_h)
	_mb_confirm_toggle_rect = Rect2(_mb_screen_pick_rect.end.x + gap_x, mb_y, p3_w, mb_row_h)
	_mb_perm_helper_rect = Rect2(_mb_confirm_toggle_rect.end.x + gap_x, mb_y, iw - p3_w * 2.0 - gap_x * 2.0, mb_row_h)

	# Row 5 (anchored neatly at bottom of body LCD): [岛内聊天] [进入桌宠] [看一眼屏] [伴侣令牌] [吊销]
	var bot_row_y := _body_rect.end.y - (10.0 if not is_large else 14.0) - mb_row_h
	var rev_tok_w := 54.0 if not is_large else 64.0
	var q4_w := floorf((iw - rev_tok_w - gap_x * 4.0) / 4.0)
	_mb_open_chat_rect = Rect2(ix, bot_row_y, q4_w, mb_row_h)
	_mb_open_pet_rect = Rect2(_mb_open_chat_rect.end.x + gap_x, bot_row_y, q4_w, mb_row_h)
	_mb_read_screen_rect = Rect2(_mb_open_pet_rect.end.x + gap_x, bot_row_y, q4_w, mb_row_h)
	var tok_w := iw - q4_w * 3.0 - rev_tok_w - gap_x * 4.0
	_mb_token_rect = Rect2(_mb_read_screen_rect.end.x + gap_x, bot_row_y, tok_w, mb_row_h)
	_mb_token_revoke_rect = Rect2(_mb_token_rect.end.x + gap_x, bot_row_y, rev_tok_w, mb_row_h)

	if _host_edit != null:
		_host_edit.position = _mb_host_rect.position
		_host_edit.size = _mb_host_rect.size
	if _pass_edit != null:
		_pass_edit.position = _mb_pass_rect.position
		_pass_edit.size = _mb_pass_rect.size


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
		if _tab_general_rect.has_point(mp):
			set_active_tab(0)
			accept_event()
			return
		if _tab_maibot_rect.has_point(mp):
			set_active_tab(1)
			accept_event()
			return
		if _active_tab == 1:
			_handle_maibot_tab_click(mp)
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
		for mr in _motion_rects:
			if (mr["rect"] as Rect2).has_point(mp):
				_set_reduced_motion(String(mr["id"]) == "reduced")
				accept_event()
				return
		for fw in _free_ward_rects:
			if (fw["rect"] as Rect2).has_point(mp):
				set_free_wardrobe_enabled(String(fw["id"]) == "on", true)
				accept_event()
				return
		if _quick_wardrobe_rect.has_area() and _quick_wardrobe_rect.has_point(mp):
			ValleyPocketUiTheme.play_sfx("confirm", self)
			close_modal()
			quick_wardrobe_requested.emit()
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


func _handle_maibot_tab_click(mp: Vector2) -> void:
	if _mb_login_rect.has_point(mp):
		_trigger_maibot_login()
		return
	if _mb_bot_prev_rect.has_point(mp):
		_cycle_maibot_bot(-1)
		return
	if _mb_bot_next_rect.has_point(mp):
		_cycle_maibot_bot(1)
		return
	if _mb_bind_rect.has_point(mp):
		_toggle_maibot_bind_resident()
		return
	if _mb_connect_rect.has_point(mp):
		_toggle_maibot_connection()
		return
	if _mb_logout_rect.has_point(mp):
		if maibot_companion != null:
			maibot_companion.call("logout")
			_feedback_text = "已登出并清除会话"
			ValleyPocketUiTheme.play_sfx("tab", self)
			_sync_maibot_input_visibility()
			queue_redraw()
		return
	if _mb_perm_facts_rect.has_point(mp) and maibot_companion != null:
		maibot_companion.call("set_share_game_facts", not bool(maibot_companion.get("share_game_facts")))
		ValleyPocketUiTheme.play_sfx("tab", self)
		queue_redraw()
		return
	if _mb_perm_actions_rect.has_point(mp) and maibot_companion != null:
		var next_a := not bool(maibot_companion.get("allow_game_actions"))
		maibot_companion.call("set_allow_game_actions", next_a)
		_feedback_text = "已授权岛上行动" if next_a else "已撤回岛上行动授权"
		ValleyPocketUiTheme.play_sfx("tab", self)
		queue_redraw()
		return
	if _mb_perm_proactive_rect.has_point(mp) and maibot_companion != null:
		maibot_companion.call("set_proactive_enabled", not bool(maibot_companion.get("proactive_enabled")))
		ValleyPocketUiTheme.play_sfx("tab", self)
		queue_redraw()
		return
	if _mb_perm_screen_rect.has_point(mp) and maibot_companion != null:
		var next_s := not bool(maibot_companion.get("desktop_screen_read"))
		var sr: Dictionary = maibot_companion.call("set_desktop_screen_read", next_s) as Dictionary
		if not bool(sr.get("ok", false)):
			_feedback_text = String(sr.get("error", "不支持屏幕感知"))
			ValleyPocketUiTheme.play_sfx("deny", self)
		else:
			_feedback_text = "已允许主屏感知" if next_s else "已关闭主屏感知"
			ValleyPocketUiTheme.play_sfx("tab", self)
		queue_redraw()
		return
	if _mb_perm_apps_rect.has_point(mp) and maibot_companion != null:
		var next_ap := not bool(maibot_companion.get("desktop_app_read"))
		var ar: Dictionary = maibot_companion.call("set_desktop_app_read", next_ap) as Dictionary
		if not bool(ar.get("ok", false)):
			_feedback_text = String(ar.get("error", "不支持应用感知"))
			ValleyPocketUiTheme.play_sfx("deny", self)
		else:
			_feedback_text = "已允许运行应用感知" if next_ap else "已关闭运行应用感知"
			ValleyPocketUiTheme.play_sfx("tab", self)
		queue_redraw()
		return
	if _mb_revoke_desktop_rect.has_point(mp) and maibot_companion != null:
		maibot_companion.call("revoke_all_desktop_permissions")
		_feedback_text = "已撤回全部桌面感知授权"
		ValleyPocketUiTheme.play_sfx("tab", self)
		queue_redraw()
		return
	if _mb_screen_pick_rect.has_point(mp) and maibot_companion != null:
		var cyc: Dictionary = maibot_companion.call("cycle_selected_screen") as Dictionary
		if bool(cyc.get("ok", false)):
			_feedback_text = "已切换截屏目标：%s" % String(cyc.get("detail", cyc.get("label", "主屏")))
			ValleyPocketUiTheme.play_sfx("tab", self)
		else:
			_feedback_text = String(cyc.get("error", "当前仅检测到 1 块屏幕"))
			ValleyPocketUiTheme.play_sfx("deny", self)
		queue_redraw()
		return
	if _mb_confirm_toggle_rect.has_point(mp) and maibot_companion != null:
		var next_cf := not bool(maibot_companion.get("confirm_before_desktop_send"))
		maibot_companion.call("set_confirm_before_desktop_send", next_cf)
		_feedback_text = "已开启发前预览确认" if next_cf else "已关闭发前预览确认"
		ValleyPocketUiTheme.play_sfx("tab", self)
		queue_redraw()
		return
	if _mb_perm_helper_rect.has_point(mp) and maibot_companion != null:
		var caps_h: Dictionary = maibot_companion.call("get_platform_capabilities") as Dictionary if maibot_companion.has_method("get_platform_capabilities") else {}
		if bool(caps_h.get("permission_settings_supported", false)):
			var ops: Dictionary = maibot_companion.call("open_screen_permission_settings") as Dictionary
			_feedback_text = "已打开系统录屏权限设置" if bool(ops.get("ok", false)) else String(ops.get("error", "无法打开系统设置"))
			ValleyPocketUiTheme.play_sfx("confirm" if bool(ops.get("ok", false)) else "deny", self)
		else:
			var asr: Dictionary = maibot_companion.call("trigger_apps_share") as Dictionary
			_feedback_text = "正在读取运行中的应用…" if bool(asr.get("pending_async", false)) else ("请确认要分享的应用列表" if bool(asr.get("pending_confirm", false)) else ("已分享当前运行应用" if bool(asr.get("ok", false)) else String(asr.get("error", "无法分享运行应用"))))
			ValleyPocketUiTheme.play_sfx("confirm" if bool(asr.get("ok", false)) else "deny", self)
		queue_redraw()
		return
	if _mb_open_chat_rect.has_point(mp):
		ValleyPocketUiTheme.play_sfx("confirm", self)
		close_modal()
		companion_chat_requested.emit()
		return
	if _mb_open_pet_rect.has_point(mp):
		ValleyPocketUiTheme.play_sfx("confirm", self)
		close_modal()
		companion_desktop_pet_requested.emit()
		return
	if _mb_read_screen_rect.has_point(mp) and maibot_companion != null:
		var rsr: Dictionary = maibot_companion.call("trigger_screen_read") as Dictionary
		if bool(rsr.get("pending_async", false)):
			_feedback_text = "正在准备截图预览…"
		elif bool(rsr.get("pending_confirm", false)):
			_feedback_text = "请预览截图并确认发送"
		elif bool(rsr.get("ok", false)):
			_feedback_text = "已发送读屏请求"
		elif bool(rsr.get("needs_macos_permission", false)):
			_feedback_text = "缺少录屏权限，请点上方「录屏权限」前往授权"
		else:
			_feedback_text = String(rsr.get("error", "当前不可读屏"))
		ValleyPocketUiTheme.play_sfx("confirm" if bool(rsr.get("ok", false)) else "deny", self)
		queue_redraw()
		return
	if _mb_token_rect.has_point(mp):
		# Issue companion-scoped token (mvc_...) for the bound resident WITHOUT rotating Tab 0's standalone Agent mvr_ token!
		_issue_companion_token_for_bound()
		return
	if _mb_token_revoke_rect.has_point(mp):
		_revoke_companion_token_for_bound()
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
	var is_ultra_compact := (size.y < 320.0)
	var pad := M.SP_8 if is_ultra_compact else (M.SP_12 if not is_large else M.SP_16)
	var px := _panel_rect.position.x
	var py := _panel_rect.position.y

	# Clean Header: Rainbow emblem + 8px gap + title + [常规][麦麦接入] tabs + close button on ONE centerline
	var hdr_y := py + pad
	var hdr_h := 20.0 if is_ultra_compact else (M.H_KEY_SM if not is_large else M.SP_32)
	var emb_h := 10.0 if not is_large else 14.0
	var ew := M.draw_rainbow_emblem(self, Vector2(px + pad, roundf(hdr_y + (hdr_h - (emb_h + 4.0)) * 0.5)), emb_h)
	M.draw_text(self, f, Vector2(px + pad + ew + M.SP_8, M.text_baseline_y(hdr_y, hdr_h, 12)), "系统设置", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)
	M.draw_icon_keycap(self, _tab_general_rect, "", "常规", "mint" if _active_tab == 0 else "normal", _kstate.is_pressed("tab_general"), _kstate.is_hovered("tab_general"))
	var mb_ready := maibot_companion != null and bool(maibot_companion.call("is_ready"))
	M.draw_icon_keycap(self, _tab_maibot_rect, "chat", "麦麦接入", "mint" if _active_tab == 1 else "normal", _kstate.is_pressed("tab_maibot"), _kstate.is_hovered("tab_maibot"))
	if mb_ready:
		M.draw_led(self, Vector2(_tab_maibot_rect.end.x - 8.0, _tab_maibot_rect.position.y + 3.0), true)
	M.draw_icon_keycap(self, _close_rect, "close", "", "normal", _kstate.is_pressed("close"), _kstate.is_hovered("close"))

	M.draw_lcd_screen(self, _body_rect, false, true)
	var lpad := M.SP_8 if is_ultra_compact else (M.SP_12 if not is_large else M.SP_16)
	var ix := _body_rect.position.x + lpad
	var iw := _body_rect.size.x - lpad * 2.0
	if _active_tab == 1:
		_draw_maibot_tab(f, ix, iw, is_large)
		return

	# === Section 1: Audio ===
	M.draw_icon(self, Vector2(ix, roundf(_sec1_y + (_sec1_h - 12.0) * 0.5)), "music", 12)
	M.draw_text(self, f, Vector2(ix + 18.0, M.text_baseline_y(_sec1_y, _sec1_h, 12)), "声音", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)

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
		M.draw_hairline(self, ix, _hl1_y, iw)

	# === Section 2: Visual Quality, Motion Preference & Dev Free Wardrobe ===
	if not _qual_rects.is_empty():
		var qr0 := _qual_rects[0]["rect"] as Rect2
		var q_face_h := qr0.size.y - 3.0
		var q_lbl_gap := 15.0 if is_ultra_compact else 18.0
		M.draw_icon(self, Vector2(_qual_lbl_x, roundf(qr0.position.y + (q_face_h - 12.0) * 0.5)), "sparkle", 12)
		M.draw_text(self, f, Vector2(_qual_lbl_x + q_lbl_gap, M.text_baseline_y(qr0.position.y, q_face_h, 12)), "画质", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
		for q in _qual_rects:
			var qid := String(q["id"])
			var active := (qid == quality_mode)
			var qk := "qual_%s" % qid
			M.draw_icon_keycap(self, q["rect"] as Rect2, "", String(q["label"]), "mint" if active else "normal", _kstate.is_pressed(qk), _kstate.is_hovered(qk))

	if not _motion_rects.is_empty():
		var mr0 := _motion_rects[0]["rect"] as Rect2
		var m_face_h := mr0.size.y - 3.0
		var m_lbl_gap := 15.0 if is_ultra_compact else 18.0
		M.draw_icon(self, Vector2(_motion_lbl_x, roundf(mr0.position.y + (m_face_h - 12.0) * 0.5)), "sliders", 12)
		M.draw_text(self, f, Vector2(_motion_lbl_x + m_lbl_gap, M.text_baseline_y(mr0.position.y, m_face_h, 12)), "动态", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
		for mr in _motion_rects:
			var mid := String(mr["id"])
			var active := (reduced_motion if mid == "reduced" else not reduced_motion)
			var mk := "mot_%s" % mid
			M.draw_icon_keycap(self, mr["rect"] as Rect2, "", String(mr["label"]), "mint" if active else "normal", _kstate.is_pressed(mk), _kstate.is_hovered(mk))

	if not _free_ward_rects.is_empty():
		var fr0 := _free_ward_rects[0]["rect"] as Rect2
		var fw_face_h := fr0.size.y - 3.0
		var fw_lbl := "开发服饰" if is_large else "全服饰"
		M.draw_icon(self, Vector2(ix, roundf(fr0.position.y + (fw_face_h - 12.0) * 0.5)), "shirt", 12)
		M.draw_text(self, f, Vector2(ix + 16.0, M.text_baseline_y(fr0.position.y, fw_face_h, 12)), fw_lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
		for fw in _free_ward_rects:
			var fid := String(fw["id"])
			var active := (dev_free_wardrobe if fid == "on" else not dev_free_wardrobe)
			var fk := "fw_%s" % fid
			M.draw_icon_keycap(self, fw["rect"] as Rect2, "", String(fw["label"]), "mint" if active else "normal", _kstate.is_pressed(fk), _kstate.is_hovered(fk))
		if _quick_wardrobe_rect.has_area():
			M.draw_icon_keycap(self, _quick_wardrobe_rect, "shirt", "立即换装", "coral", _kstate.is_pressed("quick_wardrobe"), _kstate.is_hovered("quick_wardrobe"))
		M.draw_hairline(self, ix, _hl2_y, iw)

	# === Section 3: AI Resident Gateway ===
	var sec3_y := _sec3_y
	var sec3_h := _sec3_h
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


func _draw_maibot_tab(f: Font, ix: float, iw: float, is_large: bool) -> void:
	var mc: Variant = maibot_companion
	var signed := mc != null and bool(mc.get("signed_in"))
	var logging := mc != null and bool(mc.get("logging_in"))
	var cli: Variant = mc.get("client") if mc != null else null
	var active_conn := cli != null and bool(cli.call("is_connecting_or_active"))
	var ready := mc != null and bool(mc.call("is_ready"))
	var can_conn := mc != null and bool(mc.call("can_connect"))
	var st_lbl := String(mc.call("get_status_label")) if (mc != null and mc.has_method("get_status_label")) else "未连接"

	# Row 1: Login button + Status Pill (LineEdits sit over _mb_host_rect & _mb_pass_rect)
	var can_login := mc != null and not logging and not active_conn
	M.draw_icon_keycap(self, _mb_login_rect, "", "登录中" if logging else "登录", "coral" if can_login else "locked", can_login and _kstate.is_pressed("mb_login"), can_login and _kstate.is_hovered("mb_login"))
	M._draw_round_box(self, _mb_status_rect, Color("#EDF6EE") if ready else Color("#F3EFE2"), Color("#A9D2B2") if ready else M.COL_RULE, 1, 8)
	M.draw_led(self, Vector2(_mb_status_rect.position.x + 7.0, roundf(_mb_status_rect.position.y + (_mb_status_rect.size.y - 6.0) * 0.5)), ready)
	M.draw_text(self, f, Vector2(_mb_status_rect.position.x + 17.0, M.text_baseline_y(_mb_status_rect.position.y, _mb_status_rect.size.y, 12)), M.fit_text_px(st_lbl, _mb_status_rect.size.x - 22.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ACCENT_TEXT if ready else M.COL_SCREEN_DIM)

	# Row 2: Bot Picker + Bound Resident + Connect/Disconnect + Logout
	var blist: Array = mc.get("bots") as Array if mc != null else []
	var sel_bot: Dictionary = mc.call("get_selected_bot") as Dictionary if (mc != null and mc.has_method("get_selected_bot")) else {}
	var bot_lbl := "请先登录选 Bot"
	if not sel_bot.is_empty():
		var b_run := String(sel_bot.get("status", "")) == "running"
		bot_lbl = String(sel_bot.get("name", "")) + ("" if b_run else "（未运行）")
	elif not blist.is_empty():
		bot_lbl = String((blist[0] as Dictionary).get("name", "Bot"))
	var can_pick := blist.size() > 1 and not active_conn
	M.draw_icon_keycap(self, _mb_bot_prev_rect, "chevron_left", "", "normal" if can_pick else "locked", can_pick and _kstate.is_pressed("mb_bot_prev"), can_pick and _kstate.is_hovered("mb_bot_prev"))
	M.draw_cozy_card(self, _mb_bot_mid_rect, Color("#FAF6EA"), M.COL_RULE, Color(0, 0, 0, 0), 2.0)
	M.draw_text(self, f, Vector2(_mb_bot_mid_rect.position.x + 6.0, M.text_baseline_y(_mb_bot_mid_rect.position.y, _mb_bot_mid_rect.size.y, 12)), M.fit_text_px(bot_lbl, _mb_bot_mid_rect.size.x - 12.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP if not sel_bot.is_empty() else M.COL_SCREEN_DIM)
	M.draw_icon_keycap(self, _mb_bot_next_rect, "chevron_right", "", "normal" if can_pick else "locked", can_pick and _kstate.is_pressed("mb_bot_next"), can_pick and _kstate.is_hovered("mb_bot_next"))

	var bind_rid := String(mc.get("bound_resident_id")) if mc != null else "clover"
	var bind_nm := _resident_display_name(bind_rid)
	M.draw_icon_keycap(self, _mb_bind_rect, "users", "绑定:%s" % bind_nm, "normal", _kstate.is_pressed("mb_bind"), _kstate.is_hovered("mb_bind"))

	var conn_en := active_conn or can_conn
	M.draw_icon_keycap(self, _mb_connect_rect, "", "断开" if active_conn else "连接", "coral" if (not active_conn and can_conn) else ("normal" if active_conn else "locked"), conn_en and _kstate.is_pressed("mb_connect"), conn_en and _kstate.is_hovered("mb_connect"))
	var lo_en := signed or active_conn
	M.draw_icon_keycap(self, _mb_logout_rect, "", "登出", "normal" if lo_en else "locked", lo_en and _kstate.is_pressed("mb_logout"), lo_en and _kstate.is_hovered("mb_logout"))

	# Hairline + Permissions header
	var hl_y := roundf(_mb_bot_prev_rect.end.y + (6.0 if not is_large else 9.0))
	M.draw_hairline(self, ix, hl_y, iw)
	var ph_y := hl_y + 2.0
	M.draw_text(self, f, Vector2(ix, M.text_baseline_y(ph_y, 14.0, 12)), "能力与桌面感知授权（桌面项默认关闭）", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)

	# Row 3: Island permissions
	var p_facts := mc != null and bool(mc.get("share_game_facts"))
	var p_acts := mc != null and bool(mc.get("allow_game_actions"))
	var p_pro := mc != null and bool(mc.get("proactive_enabled"))
	M.draw_icon_keycap(self, _mb_perm_facts_rect, "", "岛上实况:" + ("开" if p_facts else "关"), "mint" if p_facts else "normal", _kstate.is_pressed("mb_perm_facts"), _kstate.is_hovered("mb_perm_facts"))
	M.draw_icon_keycap(self, _mb_perm_actions_rect, "", "行动授权:" + ("开" if p_acts else "关"), "mint" if p_acts else "normal", _kstate.is_pressed("mb_perm_actions"), _kstate.is_hovered("mb_perm_actions"))
	M.draw_icon_keycap(self, _mb_perm_proactive_rect, "", "主动分享:" + ("开" if p_pro else "关"), "mint" if p_pro else "normal", _kstate.is_pressed("mb_perm_proactive"), _kstate.is_hovered("mb_perm_proactive"))

	# Row 4: Desktop perception (default OFF, explicit opt-in & instant revoke)
	var p_scr := mc != null and bool(mc.get("desktop_screen_read"))
	var p_app := mc != null and bool(mc.get("desktop_app_read"))
	var scr_sup := mc != null and bool(mc.call("is_screen_capture_supported"))
	var app_sup := mc != null and bool(mc.call("is_applications_supported"))
	M.draw_icon_keycap(self, _mb_perm_screen_rect, "", "屏幕感知:" + ("开" if p_scr else ("关" if scr_sup else "不支持")), "mint" if p_scr else ("normal" if scr_sup else "locked"), scr_sup and _kstate.is_pressed("mb_perm_screen"), scr_sup and _kstate.is_hovered("mb_perm_screen"))
	M.draw_icon_keycap(self, _mb_perm_apps_rect, "", "应用感知:" + ("开" if p_app else ("关" if app_sup else "不支持")), "mint" if p_app else ("normal" if app_sup else "locked"), app_sup and _kstate.is_pressed("mb_perm_apps"), app_sup and _kstate.is_hovered("mb_perm_apps"))
	var has_desk := p_scr or p_app
	M.draw_icon_keycap(self, _mb_revoke_desktop_rect, "close", "撤回桌面", "normal" if has_desk else "locked", has_desk and _kstate.is_pressed("mb_revoke_desktop"), has_desk and _kstate.is_hovered("mb_revoke_desktop"))

	# Row 4b: Desktop options [截屏:主屏/屏幕N] [发前确认:开/关] [录屏权限 / 分享应用]
	var caps: Dictionary = mc.call("get_platform_capabilities") as Dictionary if (mc != null and mc.has_method("get_platform_capabilities")) else {}
	var scr_lbl := String(mc.call("get_selected_screen_label")) if (mc != null and mc.has_method("get_selected_screen_label")) else "主屏"
	var multi_scr := mc != null and (mc.call("get_available_screens") as Array).size() > 1
	M.draw_icon_keycap(self, _mb_screen_pick_rect, "", "截屏:%s" % scr_lbl, "normal" if (scr_sup and multi_scr) else "locked", scr_sup and multi_scr and _kstate.is_pressed("mb_screen_pick"), scr_sup and multi_scr and _kstate.is_hovered("mb_screen_pick"))
	var cf_on := mc != null and bool(mc.get("confirm_before_desktop_send"))
	M.draw_icon_keycap(self, _mb_confirm_toggle_rect, "", "发前确认:" + ("开" if cf_on else "关"), "mint" if cf_on else "normal", _kstate.is_pressed("mb_confirm_toggle"), _kstate.is_hovered("mb_confirm_toggle"))
	var has_perm_jump := bool(caps.get("permission_settings_supported", false))
	if has_perm_jump:
		M.draw_icon_keycap(self, _mb_perm_helper_rect, "gear", "录屏权限", "normal", _kstate.is_pressed("mb_perm_helper"), _kstate.is_hovered("mb_perm_helper"))
	else:
		var can_share_apps := ready and p_app and mc != null and not bool(mc.get("sending"))
		M.draw_icon_keycap(self, _mb_perm_helper_rect, "terminal", "分享应用", "normal" if can_share_apps else "locked", can_share_apps and _kstate.is_pressed("mb_perm_helper"), can_share_apps and _kstate.is_hovered("mb_perm_helper"))

	# Platform capability note & feedback line
	var info_y := _mb_screen_pick_rect.end.y + (6.0 if not is_large else 10.0)
	var cap_txt := "平台：%s · %s" % [String(caps.get("screen_capture_note", "不支持截屏")), String(caps.get("applications_note", "不支持应用读取"))]
	M.draw_text(self, f, Vector2(ix, M.text_baseline_y(info_y, 16.0, 12)), M.fit_text_px(cap_txt, iw, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
	var fb_txt := _feedback_text if not _feedback_text.is_empty() else (String(mc.get("last_error")) if mc != null else "")
	if not fb_txt.is_empty() and info_y + 18.0 < _mb_open_chat_rect.position.y - 4.0:
		M.draw_text(self, f, Vector2(ix, M.text_baseline_y(info_y + 18.0, 16.0, 12)), M.fit_text_px(fb_txt, iw, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ACCENT_TEXT if ("成功" in fb_txt or "已复制" in fb_txt or "已请求复制" in fb_txt or "已存本地" in fb_txt or "已吊销" in fb_txt or "已撤回" in fb_txt or "已授权" in fb_txt or "已允许" in fb_txt or "已发送" in fb_txt or "已切换" in fb_txt or "已开启" in fb_txt or "已关闭" in fb_txt or "已打开" in fb_txt or "已分享" in fb_txt or "请预览" in fb_txt or "请确认" in fb_txt or "正在准备" in fb_txt or "正在读取" in fb_txt) else M.COL_DANGER)

	# Row 5: Quick actions
	M.draw_icon_keycap(self, _mb_open_chat_rect, "chat", "岛内聊天", "mint", _kstate.is_pressed("mb_open_chat"), _kstate.is_hovered("mb_open_chat"))
	M.draw_icon_keycap(self, _mb_open_pet_rect, "desktop_pet", "进入桌宠", "normal", _kstate.is_pressed("mb_open_pet"), _kstate.is_hovered("mb_open_pet"))
	var can_rd_scr := ready and p_scr and mc != null and bool(mc.get("remote_screen_enabled")) and not bool(mc.get("reading_screen"))
	M.draw_icon_keycap(self, _mb_read_screen_rect, "camera", "看一眼屏", "normal" if can_rd_scr else "locked", can_rd_scr and _kstate.is_pressed("mb_read_screen"), can_rd_scr and _kstate.is_hovered("mb_read_screen"))
	M.draw_icon_keycap(self, _mb_token_rect, "copy", "伴侣令牌", "normal" if resident_gateway != null else "locked", resident_gateway != null and _kstate.is_pressed("mb_token"), resident_gateway != null and _kstate.is_hovered("mb_token"))
	var can_rev_comp := resident_gateway != null and _resident_has_companion_cred(_bound_companion_resident_id())
	M.draw_icon_keycap(self, _mb_token_revoke_rect, "close", "吊销", "normal" if can_rev_comp else "locked", can_rev_comp and _kstate.is_pressed("mb_token_revoke"), can_rev_comp and _kstate.is_hovered("mb_token_revoke"))
