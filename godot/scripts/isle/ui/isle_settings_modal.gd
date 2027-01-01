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
const IsleAgentHandoffScript = preload("res://scripts/isle/agents/isle_agent_handoff.gd")
const IsleMaiBotClientScript = preload("res://scripts/isle/agents/isle_maibot_client.gd")

signal quality_mode_changed(mode_id: String)
signal touch_size_changed(preset: int)

var touch_size := 1
var _touch_size_rect := Rect2()
const TOUCH_LABELS := ["紧凑", "标准", "放大"]
signal reduced_motion_changed(enabled: bool)
signal audio_settings_changed(ambience_level: String, sfx_level: String)
signal free_wardrobe_toggled(enabled: bool)
signal quick_wardrobe_requested()
signal gateway_token_issued(resident_id: String)
signal gateway_token_revoked(resident_id: String)
signal companion_chat_requested()
signal companion_desktop_pet_requested()
signal return_to_startup_requested()
signal closed()

const SETTINGS_FILE_PATH := "user://audio_settings.json"

# Slider order: the leftmost stop mutes.
const VOLUME_TIERS: Array[Dictionary] = [
	{"id": "off", "label": "静音"},
	{"id": "soft", "label": "轻柔"},
	{"id": "medium", "label": "适中"},
	{"id": "full", "label": "充盈"},
]
const VOLUME_VALUE_W := 40.0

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
var _has_explicit_reduced_motion: bool = false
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
var _return_rect: Rect2 = Rect2()
var _return_pending := false
var _return_error := ""
var _tab_general_rect: Rect2 = Rect2()
var _tab_maibot_rect: Rect2 = Rect2()
var _body_rect: Rect2 = Rect2()
var _amb_rects: Array[Dictionary] = []
var _sfx_rects: Array[Dictionary] = []
# Volume slider drag: "amb" | "sfx" | "". Levels preview live and persist on release.
var _vol_drag := ""
var _vol_drag_origin := ""
const SLIDER_GLIDE_DUR_S: float = 0.09
const SWITCH_GLIDE_DUR_S: float = 0.10
var _amb_knob_x: float = -1.0
var _amb_from_x: float = -1.0
var _amb_anim_t: float = 1.0
var _sfx_knob_x: float = -1.0
var _sfx_from_x: float = -1.0
var _sfx_anim_t: float = 1.0
var _wardrobe_knob_t: float = -1.0
var _wardrobe_from_t: float = -1.0
var _wardrobe_anim_t: float = 1.0
var _quality_rect := Rect2()
var _motion_rect := Rect2()
var _wardrobe_rect := Rect2()
var _quick_wardrobe_rect: Rect2 = Rect2()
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
var _startup_preview_mode: bool = false

# Tab 1: MaiBot Host login, Bot selector, resident binding & capability authorizations
var _host_edit: LineEdit = null
var _pass_edit: LineEdit = null
var _mb_disabled: Dictionary = {}
var _mb_host_rect: Rect2 = Rect2()
var _mb_perms_expanded: bool = false
var _mb_perms_toggle_rect: Rect2 = Rect2()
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
var _mb_info_rect: Rect2 = Rect2()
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
	set_process(false)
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
	_host_edit.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	if pf != null:
		_host_edit.add_theme_font_override("font", pf)
	_host_edit.add_theme_font_size_override("font_size", 12)
	_host_edit.add_theme_color_override("font_color", M.COL_SCREEN_INK)
	_host_edit.add_theme_color_override("font_placeholder_color", M.COL_SCREEN_DIM)
	_host_edit.add_theme_color_override("caret_color", M.COL_INK_DEEP)
	_host_edit.add_theme_stylebox_override("normal", M.make_pixel_input_style(false, Color("#FCF9F1"), 6, 3))
	_host_edit.add_theme_stylebox_override("focus", M.make_pixel_input_style(true, Color("#FCF9F1"), 6, 3))
	M.apply_read_only_input_style(_host_edit, 6, 3)
	add_child(_host_edit)
	_host_edit.placeholder_text = "本机服务（默认）"

	_pass_edit = LineEdit.new()
	_pass_edit.name = "MaiBotPassEdit"
	_pass_edit.visible = false
	_pass_edit.secret = true
	_pass_edit.max_length = 160
	_pass_edit.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	if pf != null:
		_pass_edit.add_theme_font_override("font", pf)
	_pass_edit.add_theme_font_size_override("font_size", 12)
	_pass_edit.add_theme_color_override("font_color", M.COL_SCREEN_INK)
	_pass_edit.add_theme_color_override("font_placeholder_color", M.COL_SCREEN_DIM)
	_pass_edit.add_theme_color_override("caret_color", M.COL_INK_DEEP)
	_pass_edit.add_theme_stylebox_override("normal", M.make_pixel_input_style(false, Color("#FCF9F1"), 6, 3))
	_pass_edit.add_theme_stylebox_override("focus", M.make_pixel_input_style(true, Color("#FCF9F1"), 6, 3))
	M.apply_read_only_input_style(_pass_edit, 6, 3)
	_pass_edit.text_submitted.connect(func(_t: String) -> void: _trigger_maibot_login())
	add_child(_pass_edit)
	_pass_edit.placeholder_text = "WebUI 密码"


func _target_volume_knob_x(options: Array[Dictionary], selected: String) -> float:
	if options.is_empty():
		return -1.0
	var stops := _volume_stops(options)
	var sel_i := 0
	for i in options.size():
		if String(options[i]["id"]) == selected:
			sel_i = i
			break
	return stops[sel_i] if sel_i < stops.size() else -1.0


func _snap_micro_controls() -> void:
	_amb_knob_x = _target_volume_knob_x(_amb_rects, ambience_level)
	_amb_from_x = _amb_knob_x
	_amb_anim_t = 1.0
	_sfx_knob_x = _target_volume_knob_x(_sfx_rects, sfx_level)
	_sfx_from_x = _sfx_knob_x
	_sfx_anim_t = 1.0
	_wardrobe_knob_t = 1.0 if dev_free_wardrobe else 0.0
	_wardrobe_from_t = _wardrobe_knob_t
	_wardrobe_anim_t = 1.0
	set_process(false)


func _start_slider_glide(which: String, prev_level: String) -> void:
	if not is_open or _active_tab != 0 or DisplayServer.get_name() == "headless" or IsleMotionScript.is_reduced_motion():
		_snap_micro_controls()
		return
	if which == "amb":
		var fallback_x := _target_volume_knob_x(_amb_rects, prev_level)
		_amb_from_x = _amb_knob_x if _amb_knob_x >= 0.0 else fallback_x
		_amb_anim_t = 0.0
	else:
		var fallback_sx := _target_volume_knob_x(_sfx_rects, prev_level)
		_sfx_from_x = _sfx_knob_x if _sfx_knob_x >= 0.0 else fallback_sx
		_sfx_anim_t = 0.0
	set_process(true)


func _start_wardrobe_switch_glide(prev_enabled: bool) -> void:
	if not is_open or _active_tab != 0 or DisplayServer.get_name() == "headless" or IsleMotionScript.is_reduced_motion():
		_snap_micro_controls()
		return
	var fallback_t := 1.0 if prev_enabled else 0.0
	_wardrobe_from_t = _wardrobe_knob_t if _wardrobe_knob_t >= 0.0 else fallback_t
	_wardrobe_anim_t = 0.0
	set_process(true)


func _process(delta: float) -> void:
	if not is_open or _active_tab != 0 or DisplayServer.get_name() == "headless" or IsleMotionScript.is_reduced_motion():
		_snap_micro_controls()
		queue_redraw()
		return
	var dt := maxf(delta, 0.0)
	if _amb_anim_t < 1.0:
		_amb_anim_t = minf(1.0, _amb_anim_t + dt / SLIDER_GLIDE_DUR_S)
	if _sfx_anim_t < 1.0:
		_sfx_anim_t = minf(1.0, _sfx_anim_t + dt / SLIDER_GLIDE_DUR_S)
	if _wardrobe_anim_t < 1.0:
		_wardrobe_anim_t = minf(1.0, _wardrobe_anim_t + dt / SWITCH_GLIDE_DUR_S)
	queue_redraw()
	if _amb_anim_t >= 1.0 and _sfx_anim_t >= 1.0 and _wardrobe_anim_t >= 1.0:
		set_process(false)


func _on_resized() -> void:
	if is_open:
		_compute_layout()
		_snap_micro_controls()
		queue_redraw()


var kernel: Variant = null


func setup(p_gateway: Variant = null, p_villagers: Variant = null, p_db: Variant = null, p_onboarding: Variant = null, p_companion: Variant = null, p_kernel: Variant = null) -> void:
	resident_gateway = p_gateway
	villagers = p_villagers
	db = p_db
	onboarding = p_onboarding
	if p_kernel != null:
		kernel = p_kernel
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


func open_modal(initial_tab: String = "", play_open_sound: bool = true) -> void:
	_ensure_maibot_inputs()
	_return_error = ""
	_load_saved_settings(false)
	_sync_from_live_theme()
	_feedback_text = ""
	_mb_perms_expanded = false
	_active_tab = 1 if initial_tab == "maibot" else 0
	is_open = true
	visible = true
	_kstate.reset(self)
	if _host_edit != null and maibot_companion != null:
		var h_cur := String(maibot_companion.get("host_address")).strip_edges()
		_host_edit.text = "" if (h_cur.is_empty() or h_cur == IsleMaiBotClientScript.DEFAULT_HOST_ADDRESS) else h_cur
	if _pass_edit != null:
		_pass_edit.clear()
	_compute_layout()
	_snap_micro_controls()
	_sync_maibot_input_visibility()
	IsleMotionScript.animate_modal_open(self)
	if play_open_sound:
		ValleyPocketUiTheme.play_sfx("open", self)
	queue_redraw()


func set_active_tab(tab_idx: int) -> void:
	var next_t := 1 if tab_idx == 1 else 0
	if _active_tab == next_t:
		return
	_active_tab = next_t
	_feedback_text = ""
	if _active_tab == 1 and _host_edit != null and maibot_companion != null and _host_edit.text.strip_edges().is_empty():
		var h_tab := String(maibot_companion.get("host_address")).strip_edges()
		_host_edit.text = "" if (h_tab.is_empty() or h_tab == IsleMaiBotClientScript.DEFAULT_HOST_ADDRESS) else h_tab
	_compute_layout()
	_snap_micro_controls()
	_sync_maibot_input_visibility()
	ValleyPocketUiTheme.play_sfx("tab", self)
	queue_redraw()


func set_startup_preview_mode(enabled: bool) -> void:
	_startup_preview_mode = enabled
	if is_open:
		_sync_maibot_input_visibility()
		queue_redraw()


func _is_startup_preview_mode() -> bool:
	return _startup_preview_mode or (kernel != null and is_instance_valid(kernel) and bool(kernel.get("_startup_select_mode")))


func _sync_maibot_input_visibility() -> void:
	var is_web := OS.has_feature("web")
	var show_inputs := is_open and _active_tab == 1 and not is_web
	var can_edit := (not is_web) and (not _is_startup_preview_mode()) and (maibot_companion != null)
	if can_edit and maibot_companion != null:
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
	set_process(false)
	if not _vol_drag.is_empty():
		_preview_volume(_vol_drag, _vol_drag_origin)
		_vol_drag = ""
	_return_pending = false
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


func queue_return_to_startup(request: Callable) -> void:
	if not is_open or _return_pending:
		return
	_return_pending = true
	_return_error = ""
	_kstate.reset(self)
	queue_redraw()
	_dispatch_return.call_deferred(request)


func _dispatch_return(request: Callable) -> void:
	# Switching kernels removes the SubViewport that dispatched the click.
	if OS.has_feature("web"):
		await RenderingServer.frame_post_draw
		if not is_inside_tree():
			return
		await get_tree().process_frame
	if not is_inside_tree() or not _return_pending:
		return
	var result: Dictionary = request.call()
	if not is_inside_tree():
		return
	_return_pending = false
	if not result.get("ok", false):
		_return_error = "返回失败" if result.get("reason") == "host_startup_unavailable" else "进度未保存"
	queue_redraw()


func get_panel_rect() -> Rect2:
	_compute_layout()
	return _panel_rect


func get_layout_audit() -> Dictionary:
	_compute_layout()
	var issues: Array[String] = []
	var vp := size
	if _panel_rect.position.x < 0.0 or _panel_rect.position.y < 0.0 or _panel_rect.end.x > vp.x + 0.5 or _panel_rect.end.y > vp.y + 0.5:
		issues.append("panel_overflow:%s_in_%s" % [str(_panel_rect), str(vp)])
	var check_rects: Array[Rect2] = [_close_rect, _return_rect, _tab_general_rect, _tab_maibot_rect, _body_rect]
	var overlap_rects: Array[Rect2] = [_close_rect, _return_rect, _tab_general_rect, _tab_maibot_rect]
	if _touch_size_rect.has_area():
		check_rects.append(_touch_size_rect)
		overlap_rects.append(_touch_size_rect)
	var header_count := overlap_rects.size()
	if _active_tab == 0:
		for a in _amb_rects:
			check_rects.append(a["rect"] as Rect2)
			overlap_rects.append(a["rect"] as Rect2)
		for s in _sfx_rects:
			check_rects.append(s["rect"] as Rect2)
			overlap_rects.append(s["rect"] as Rect2)
		check_rects.append_array([_quality_rect, _motion_rect, _wardrobe_rect])
		overlap_rects.append_array([_quality_rect, _motion_rect, _wardrobe_rect])
		if _quick_wardrobe_rect.has_area():
			check_rects.append(_quick_wardrobe_rect)
			overlap_rects.append(_quick_wardrobe_rect)
	else:
		var mb_rects: Array[Rect2] = [
			_mb_host_rect, _mb_pass_rect, _mb_login_rect, _mb_status_rect,
			_mb_bot_prev_rect, _mb_bot_mid_rect, _mb_bot_next_rect, _mb_bind_rect, _mb_connect_rect, _mb_logout_rect, _mb_perms_toggle_rect,
			_res_prev_rect, _res_next_rect, _issue_rect, _revoke_rect,
			_mb_perm_facts_rect, _mb_perm_actions_rect, _mb_perm_proactive_rect,
			_mb_perm_screen_rect, _mb_perm_apps_rect, _mb_revoke_desktop_rect,
			_mb_screen_pick_rect, _mb_confirm_toggle_rect, _mb_perm_helper_rect,
			_mb_info_rect, _mb_open_chat_rect, _mb_open_pet_rect, _mb_read_screen_rect, _mb_token_rect, _mb_token_revoke_rect,
		]
		check_rects.append_array(mb_rects)
		overlap_rects.append_array(mb_rects)
	for r in check_rects:
		if r.has_area():
			if r.position.x < _panel_rect.position.x - 0.5 or r.position.y < _panel_rect.position.y - 0.5 or r.end.x > _panel_rect.end.x + 0.5 or r.end.y > _panel_rect.end.y + 0.5:
				issues.append("child_overflow:%s" % str(r))
	for r in overlap_rects.slice(header_count):
		if r.has_area() and not _body_rect.encloses(r):
			issues.append("body_overflow:%s" % str(r))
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
		_has_explicit_reduced_motion = true
		IsleMotionScript.reduced_motion = reduced_motion
	else:
		_has_explicit_reduced_motion = false
		reduced_motion = IsleMotionScript.reduced_motion or IsleMotionScript.detect_system_reduced_motion()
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
	if _has_explicit_reduced_motion:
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
	var prev_en := dev_free_wardrobe
	dev_free_wardrobe = enabled
	_persisted_dev_free_wardrobe = enabled
	_free_wardrobe_synced_externally = false
	_save_settings(true)
	if is_open:
		_compute_layout()
		if prev_en != enabled and emit_change:
			_start_wardrobe_switch_glide(prev_en)
		else:
			_snap_micro_controls()
		queue_redraw()
	if emit_change:
		ValleyPocketUiTheme.play_sfx("tab", self)
		free_wardrobe_toggled.emit(dev_free_wardrobe)


func _apply_audio_buses() -> void:
	ValleyPocketUiTheme.ensure_audio_buses()
	ValleyPocketUiTheme.sfx_muted = (sfx_level == "off")
	ValleyPocketUiTheme.apply_bus_volume_levels(ambience_level, sfx_level)


func _set_ambience_level(level_id: String, play_sound: bool = true) -> void:
	if not (level_id in ["soft", "medium", "full", "off"]):
		return
	var prev_lvl := ambience_level
	ambience_level = level_id
	_apply_audio_buses()
	_save_settings()
	if prev_lvl != level_id:
		_start_slider_glide("amb", prev_lvl)
	if play_sound:
		var idx := _volume_stop_index(level_id)
		var norm := float(idx) / float(maxi(1, VOLUME_TIERS.size() - 1))
		ValleyPocketUiTheme.play_slider_tick(norm, self, idx == 0 or idx == VOLUME_TIERS.size() - 1)
	audio_settings_changed.emit(ambience_level, sfx_level)
	queue_redraw()


func _set_sfx_level(level_id: String, play_sound: bool = true) -> void:
	if not (level_id in ["soft", "medium", "full", "off"]):
		return
	var prev_lvl := sfx_level
	sfx_level = level_id
	_apply_audio_buses()
	_save_settings()
	if prev_lvl != level_id:
		_start_slider_glide("sfx", prev_lvl)
	if play_sound and sfx_level != "off":
		var idx := _volume_stop_index(level_id)
		var norm := float(idx) / float(maxi(1, VOLUME_TIERS.size() - 1))
		ValleyPocketUiTheme.play_slider_tick(norm, self, idx == 0 or idx == VOLUME_TIERS.size() - 1)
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
	_has_explicit_reduced_motion = true
	reduced_motion = enabled
	IsleMotionScript.reduced_motion = reduced_motion
	if reduced_motion:
		_snap_micro_controls()
	_save_settings()
	ValleyPocketUiTheme.play_sfx("tab", self)
	reduced_motion_changed.emit(reduced_motion)
	queue_redraw()


func _resident_ids() -> Array[String]:
	var out: Array[String] = []
	if villagers != null and bool(villagers.get("manager_only")):
		if kernel != null and is_instance_valid(kernel) and kernel.has_method("list_playable_residents"):
			for k_v in kernel.call("list_playable_residents"):
				var ks := String(k_v).strip_edges().to_lower()
				if not ks.is_empty() and not out.has(ks):
					out.append(ks)
		elif kernel != null and is_instance_valid(kernel) and kernel.has_method("list_resident_ids"):
			for k_v in kernel.call("list_resident_ids"):
				var ks := String(k_v).strip_edges().to_lower()
				if not ks.is_empty() and not out.has(ks):
					out.append(ks)
		elif villagers.get("_residents_store") != null and villagers.get("_residents_store").has_method("list_resident_ids"):
			for k_v in villagers.get("_residents_store").call("list_resident_ids"):
				var ks := String(k_v).strip_edges().to_lower()
				if not ks.is_empty() and not out.has(ks):
					out.append(ks)
		if out.is_empty():
			out = ["clover", "starter_uchi"]
		var ros_m: Variant = villagers.get("roster")
		if ros_m is Dictionary:
			for k in (ros_m as Dictionary).keys():
				var ks := String(k)
				if not ks.is_empty() and not out.has(ks):
					out.append(ks)
		return out
	if villagers != null:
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
	if kernel != null and is_instance_valid(kernel) and kernel.has_method("get_resident_display_name"):
		var knm := String(kernel.call("get_resident_display_name", rid)).strip_edges()
		if not knm.is_empty():
			return knm
	if rid == "clover":
		var pn := String(onboarding.player_name).strip_edges() if onboarding != null else ""
		return pn if not pn.is_empty() else "主角"
	if villagers != null and villagers.get("_residents_store") != null:
		var st: Variant = villagers.get("_residents_store").call("get_resident", rid)
		if st != null and String(st.get("role")) == "resident":
			var rnm := String(st.get("display_name")).strip_edges()
			if not rnm.is_empty():
				return rnm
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
	if _is_startup_preview_mode() or resident_gateway == null or not resident_gateway.has_method("issue_credential"):
		_feedback_text = "进入家园存档后可管理居民令牌" if _is_startup_preview_mode() else "未连接"
		ValleyPocketUiTheme.play_sfx("tab", self)
		queue_redraw()
		return
	if _is_session_read_only():
		_feedback_text = "只读保护"
		ValleyPocketUiTheme.play_sfx("tab", self)
		queue_redraw()
		return
	var rid: String = _selected_resident_id()
	var rname: String = _resident_display_name(rid)
	var iname: String = String(onboarding.get("island_name")) if onboarding != null else "MaiValley"
	var hres: Dictionary = IsleAgentHandoffScript.issue_and_copy_for_resident(resident_gateway, rid, rname, iname)
	if bool(hres.get("ok", false)):
		if bool(hres.get("copied", false)):
			_feedback_text = "已请求复制接入说明" if bool(hres.get("is_web", false)) else "已复制接入说明"
		elif bool(hres.get("saved_local", false)):
			_feedback_text = "已存本地目录"
		elif not String(hres.get("token", "")).is_empty():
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
	if _is_startup_preview_mode() or resident_gateway == null or not resident_gateway.has_method("issue_companion_credential"):
		_feedback_text = "请先进入家园存档后连接麦麦" if _is_startup_preview_mode() else "未连接"
		ValleyPocketUiTheme.play_sfx("tab", self)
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
			_feedback_text = "伴随令牌已请求复制" if is_web else "伴随令牌已复制"
		elif not tok.is_empty() and resident_gateway.has_method("save_local_companion_token_fallback") and bool(resident_gateway.call("save_local_companion_token_fallback", rid, tok)):
			_feedback_text = "伴随令牌已存本地目录"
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
	if _is_startup_preview_mode() or resident_gateway == null or not resident_gateway.has_method("revoke_companion_credential"):
		if _is_startup_preview_mode():
			_feedback_text = "请先进入家园存档后连接麦麦"
			ValleyPocketUiTheme.play_sfx("tab", self)
			queue_redraw()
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
	_feedback_text = "伴随令牌已吊销"
	ValleyPocketUiTheme.play_sfx("tab", self)
	gateway_token_revoked.emit(rid)
	queue_redraw()


func _revoke_token_for_selected() -> void:
	if _is_startup_preview_mode() or resident_gateway == null or not resident_gateway.has_method("revoke_resident"):
		if _is_startup_preview_mode():
			_feedback_text = "进入家园存档后可管理居民令牌"
			ValleyPocketUiTheme.play_sfx("tab", self)
			queue_redraw()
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
	if OS.has_feature("web"):
		_feedback_text = "仅桌面端支持连接"
		ValleyPocketUiTheme.play_sfx("tab", self)
		queue_redraw()
		return
	if _is_startup_preview_mode() or maibot_companion == null or _host_edit == null or _pass_edit == null:
		if _is_startup_preview_mode():
			_feedback_text = "请先进入家园存档后连接麦麦"
			ValleyPocketUiTheme.play_sfx("tab", self)
			queue_redraw()
		return
	var addr := _host_edit.text.strip_edges()
	if addr.is_empty():
		var fallback_h := String(maibot_companion.get("host_address")).strip_edges()
		addr = fallback_h if not fallback_h.is_empty() else IsleMaiBotClientScript.DEFAULT_HOST_ADDRESS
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
	var ids := _resident_ids()
	if ids.is_empty():
		return
	var cur_r := String(maibot_companion.get("bound_resident_id")).strip_edges().to_lower()
	var cur_i := ids.find(cur_r)
	var next_r := ids[posmod(cur_i + 1, ids.size())]
	maibot_companion.call("set_bound_resident", next_r)
	if _host_edit != null:
		_host_edit.text = String(maibot_companion.get("host_address"))
	_feedback_text = "已切换绑定角色"
	ValleyPocketUiTheme.play_sfx("tab", self)
	_sync_maibot_input_visibility()
	queue_redraw()


func _toggle_maibot_connection() -> void:
	if OS.has_feature("web"):
		_feedback_text = "仅桌面端支持连接"
		ValleyPocketUiTheme.play_sfx("tab", self)
		queue_redraw()
		return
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
		"return_to_startup": _return_rect,
		"tab_general": _tab_general_rect,
		"tab_maibot": _tab_maibot_rect,
	}
	if _touch_size_rect.has_area() and _return_error.is_empty():
		hits["touch_size"] = _touch_size_rect
	if _active_tab == 0:
		for a in _amb_rects:
			hits["amb_%s" % String(a["id"])] = a["rect"] as Rect2
		for s in _sfx_rects:
			hits["sfx_%s" % String(s["id"])] = s["rect"] as Rect2
		hits["quality"] = _quality_rect
		hits["motion"] = _motion_rect
		hits["wardrobe"] = _wardrobe_rect
		if _quick_wardrobe_rect.has_area():
			hits["quick_wardrobe"] = _quick_wardrobe_rect
	else:
		for pair in [
			["mb_login", _mb_login_rect],
			["mb_bot_prev", _mb_bot_prev_rect],
			["mb_bot_next", _mb_bot_next_rect],
			["mb_bind", _mb_bind_rect],
			["mb_connect", _mb_connect_rect],
			["mb_logout", _mb_logout_rect],
			["mb_perms_toggle", _mb_perms_toggle_rect],
			["mb_perm_facts", _mb_perm_facts_rect],
			["mb_perm_actions", _mb_perm_actions_rect],
			["mb_perm_proactive", _mb_perm_proactive_rect],
			["mb_perm_screen", _mb_perm_screen_rect],
			["mb_perm_apps", _mb_perm_apps_rect],
			["mb_revoke_desktop", _mb_revoke_desktop_rect],
			["mb_screen_pick", _mb_screen_pick_rect],
			["mb_confirm_toggle", _mb_confirm_toggle_rect],
			["mb_perm_helper", _mb_perm_helper_rect],
			["mb_open_chat", _mb_open_chat_rect],
			["mb_open_pet", _mb_open_pet_rect],
			["mb_read_screen", _mb_read_screen_rect],
			["mb_token", _mb_token_rect],
		]:
			var r_mb := pair[1] as Rect2
			if r_mb.has_area():
				hits[String(pair[0])] = r_mb
		if _mb_token_revoke_rect.has_area() and _resident_has_companion_cred(_bound_companion_resident_id()):
			hits["mb_token_revoke"] = _mb_token_revoke_rect
		if _res_prev_rect.has_area():
			hits["res_prev"] = _res_prev_rect
			hits["res_next"] = _res_next_rect
		if _issue_rect.has_area():
			if resident_gateway != null and not _is_startup_preview_mode():
				hits["issue"] = _issue_rect
				if _revoke_rect.has_area() and _resident_has_cred(_selected_resident_id()):
					hits["revoke"] = _revoke_rect
			elif _is_startup_preview_mode():
				hits["issue"] = _issue_rect
				if _revoke_rect.has_area():
					hits["revoke"] = _revoke_rect
		for key in _mb_disabled:
			hits.erase(key)
	return hits


# Round shared edges once: all pixels on the track belong to exactly one option.
func _layout_choices(dest: Array[Dictionary], options: Array[Dictionary], track: Rect2) -> void:
	dest.clear()
	var left := track.position.x
	for i in range(options.size()):
		var right := roundf(track.position.x + track.size.x * (i + 1) / options.size())
		dest.append({
			"id": options[i]["id"],
			"label": options[i]["label"],
			"rect": Rect2(left, track.position.y, right - left, track.size.y),
		})
		left = right


func _compute_layout() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	_layout_dirty = false
	_layout_vp_size = vs
	_tier = M.ui_tier(vs)
	_is_compact = (_tier != M.TIER_DESKTOP)
	var is_large := (_tier == M.TIER_DESKTOP and vs.x >= 600.0 and vs.y >= 380.0)
	var is_ultra_compact := (vs.y < 320.0 or vs.x < 480.0)
	var pw: float = minf(vs.x - (M.SP_8 if is_ultra_compact else M.SP_16), 504.0 if _tier == M.TIER_TINY else (548.0 if not is_large else 596.0))
	var ph: float = minf(vs.y - (M.SP_8 if is_ultra_compact else M.SP_16), 312.0 if _tier != M.TIER_DESKTOP else (380.0 if is_large else 348.0))
	var px := roundf((vs.x - pw) * 0.5)
	var py := roundf((vs.y - ph) * 0.5)
	_panel_rect = Rect2(px, py, pw, ph)

	var pad := M.SP_8 if is_ultra_compact else (M.SP_12 if not is_large else M.SP_16)
	var hdr_y := py + pad
	var hdr_h := 20.0 if is_ultra_compact else (M.H_KEY_SM if not is_large else M.SP_32)
	var close_w := 22.0 if is_ultra_compact else (24.0 if _tier == M.TIER_TINY else (28.0 if is_large else 26.0))
	_close_rect = Rect2(px + pw - pad - close_w, hdr_y, close_w, hdr_h)
	var tab_mb_w := 88.0 if is_ultra_compact else (94.0 if not is_large else 104.0)
	var tab_gen_w := 48.0 if is_ultra_compact else (54.0 if not is_large else 60.0)
	_tab_maibot_rect = Rect2(_close_rect.position.x - (M.SP_4 if is_ultra_compact else M.SP_8) - tab_mb_w, hdr_y, tab_mb_w, hdr_h)
	_tab_general_rect = Rect2(_tab_maibot_rect.position.x - M.SP_4 - tab_gen_w, hdr_y, tab_gen_w, hdr_h)
	var return_w := 96.0 if not is_large else 108.0
	_return_rect = Rect2(_tab_general_rect.position.x - M.SP_12 - return_w, hdr_y, return_w, hdr_h)
	if OS.has_feature("android"):
		var left := px + pad + 20.0
		_touch_size_rect = Rect2(left, hdr_y, minf(118.0, _return_rect.position.x - left - 6.0), hdr_h)

	var body_y := hdr_y + hdr_h + (M.SP_4 if is_ultra_compact else (M.SP_8 if not is_large else M.SP_12))
	_body_rect = Rect2(px + pad, body_y, pw - pad * 2.0, py + ph - pad - body_y)

	var ix := _body_rect.position.x + pad
	var iw := _body_rect.size.x - pad * 2.0
	var lbl_w := 72.0 if not is_large else 84.0
	var pill_x0 := ix + lbl_w
	var pill_area_w := iw - lbl_w

	# === Tab 0: Clean Consumer Preferences Only (Ambience, SFX, Quality, Motion, Full Wardrobe) ===
	var tier_h := M.H_KEY_MD if _tier == M.TIER_DESKTOP else M.H_KEY_SM
	var row_gap := 12.0 if is_large else (6.0 if _body_rect.size.y < 220.0 else 10.0)
	var sec_gap := 24.0 if is_large else (12.0 if _body_rect.size.y < 220.0 else 18.0)
	var content_h := 4.0 * tier_h + 2.0 * row_gap + sec_gap
	var y_cur := _body_rect.position.y + maxf(8.0, floorf((_body_rect.size.y - content_h) * 0.5))
	var slider_w := pill_area_w - VOLUME_VALUE_W - M.SP_8
	_layout_choices(_amb_rects, VOLUME_TIERS, Rect2(pill_x0, y_cur, slider_w, tier_h))
	y_cur += tier_h + row_gap
	_layout_choices(_sfx_rects, VOLUME_TIERS, Rect2(pill_x0, y_cur, slider_w, tier_h))
	_hl1_y = roundf(y_cur + tier_h + sec_gap * 0.5)
	y_cur += tier_h + sec_gap

	var half_w := floorf((iw - M.SP_8) * 0.5)
	_quality_rect = Rect2(ix, y_cur, half_w, tier_h)
	_motion_rect = Rect2(ix + iw - half_w, y_cur, half_w, tier_h)
	var dev_h := M.H_KEY_SM
	var dev_y := _body_rect.end.y - (10.0 if is_large else 6.0) - dev_h
	var min_dev_y := y_cur + tier_h + row_gap + 6.0
	if dev_y < min_dev_y:
		dev_y = min_dev_y
	_hl2_y = roundf(dev_y - (8.0 if is_large else 5.0))
	_quick_wardrobe_rect = Rect2()
	if _can_show_quick_wardrobe():
		var qw_w := dev_h + 4.0
		_wardrobe_rect = Rect2(ix, dev_y, iw - qw_w - M.SP_8, dev_h)
		_quick_wardrobe_rect = Rect2(ix + iw - qw_w, dev_y, qw_w, dev_h)
	else:
		_wardrobe_rect = Rect2(ix, dev_y, iw, dev_h)

	# === Tab 1: MaiBot Host, Bot Binding, Folded Permissions Disclosure & Resident Token Bridge ===
	_res_prev_rect = Rect2()
	_res_next_rect = Rect2()
	_issue_rect = Rect2()
	_revoke_rect = Rect2()
	_mb_host_rect = Rect2()
	_mb_pass_rect = Rect2()
	_mb_login_rect = Rect2()
	_mb_status_rect = Rect2()
	_mb_bot_prev_rect = Rect2()
	_mb_bot_mid_rect = Rect2()
	_mb_bot_next_rect = Rect2()
	_mb_bind_rect = Rect2()
	_mb_connect_rect = Rect2()
	_mb_logout_rect = Rect2()
	_mb_perms_toggle_rect = Rect2()
	_mb_perm_facts_rect = Rect2()
	_mb_perm_actions_rect = Rect2()
	_mb_perm_proactive_rect = Rect2()
	_mb_perm_screen_rect = Rect2()
	_mb_perm_apps_rect = Rect2()
	_mb_revoke_desktop_rect = Rect2()
	_mb_screen_pick_rect = Rect2()
	_mb_confirm_toggle_rect = Rect2()
	_mb_perm_helper_rect = Rect2()
	_mb_info_rect = Rect2()
	_mb_open_chat_rect = Rect2()
	_mb_open_pet_rect = Rect2()
	_mb_read_screen_rect = Rect2()
	_mb_token_rect = Rect2()
	_mb_token_revoke_rect = Rect2()

	var is_web := OS.has_feature("web")
	var mb_row_h := M.H_KEY_SM if (_tier != M.TIER_DESKTOP or _body_rect.size.y < 276.0) else M.H_KEY_MD
	var mb_gap := 4.0 if _body_rect.size.y < 256.0 else (6.0 if not is_large else 8.0)
	var mb_y := _body_rect.position.y + (6.0 if not is_large else 10.0)
	var gap_x := 6.0

	if is_web:
		# Web: clean single desktop-only notice + Resident Gateway token bridge below
		_sec3_h = 20.0
		_sec3_y = mb_y + 30.0
		var w_y := _sec3_y + _sec3_h + 6.0
		var arr_w_web := 24.0 if not is_large else 28.0
		_res_prev_rect = Rect2(ix, w_y, arr_w_web, mb_row_h)
		_res_next_rect = Rect2(ix + iw - arr_w_web, w_y, arr_w_web, mb_row_h)
		w_y += mb_row_h + mb_gap
		var rev_w_web := 56.0 if not is_large else 64.0
		var iss_w_web := 92.0 if not is_large else 104.0
		_revoke_rect = Rect2(ix + iw - rev_w_web, w_y, rev_w_web, mb_row_h)
		_issue_rect = Rect2(_revoke_rect.position.x - iss_w_web - gap_x, w_y, iss_w_web, mb_row_h)
		return

	var mc_l: Variant = null if _is_startup_preview_mode() else maibot_companion
	var signed_l := mc_l != null and bool(mc_l.get("signed_in"))
	var logging_l := mc_l != null and bool(mc_l.get("logging_in"))
	var cli_l: Variant = mc_l.get("client") if mc_l != null else null
	var active_conn_l := cli_l != null and bool(cli_l.call("is_connecting_or_active"))
	var ready_l := mc_l != null and bool(mc_l.call("is_ready"))
	var show_status_pill := logging_l or active_conn_l or ready_l

	# Row 1: [WebUI Address] [Password] [登录] (+ Status Pill ONLY when connecting/logging-in/ready)
	var st_w := (84.0 if not is_large else 96.0) if show_status_pill else 0.0
	var log_w := 56.0 if not is_large else 64.0
	var rem_r1 := iw - log_w - gap_x * (3.0 if show_status_pill else 2.0) - st_w
	var host_w := floorf(rem_r1 * 0.60)
	var pass_w := rem_r1 - host_w
	_mb_host_rect = Rect2(ix, mb_y, host_w, mb_row_h)
	_mb_pass_rect = Rect2(_mb_host_rect.end.x + gap_x, mb_y, pass_w, mb_row_h)
	_mb_login_rect = Rect2(_mb_pass_rect.end.x + gap_x, mb_y, log_w, mb_row_h)
	if show_status_pill:
		_mb_status_rect = Rect2(_mb_login_rect.end.x + gap_x, mb_y + 1.0, st_w, mb_row_h - 2.0)
	mb_y += mb_row_h + mb_gap

	# Row 2: [◀ Bot ▶] [绑定:角色] [连接/断开] (+ [登出] when signed/active) + [权限] disclosure toggle
	var show_logout := signed_l or active_conn_l
	var perm_tog_w := 54.0 if not is_large else 64.0
	var lo_w := (48.0 if not is_large else 54.0) if show_logout else 0.0
	var conn_w := 56.0 if not is_large else 64.0
	var bind_w := 92.0 if not is_large else 112.0
	var extra_gaps := 4.0 if show_logout else 3.0
	var bot_area_w := maxf(88.0, iw - perm_tog_w - lo_w - conn_w - bind_w - gap_x * extra_gaps)
	var b_arr := 22.0 if not is_large else 26.0
	_mb_bot_prev_rect = Rect2(ix, mb_y, b_arr, mb_row_h)
	_mb_bot_mid_rect = Rect2(_mb_bot_prev_rect.end.x + 2.0, mb_y, maxf(44.0, bot_area_w - b_arr * 2.0 - 4.0), mb_row_h - 3.0)
	_mb_bot_next_rect = Rect2(ix + bot_area_w - b_arr, mb_y, b_arr, mb_row_h)
	_mb_bind_rect = Rect2(ix + bot_area_w + gap_x, mb_y, bind_w, mb_row_h)
	_mb_connect_rect = Rect2(_mb_bind_rect.end.x + gap_x, mb_y, conn_w, mb_row_h)
	var cur_r2_x := _mb_connect_rect.end.x + gap_x
	if show_logout:
		_mb_logout_rect = Rect2(cur_r2_x, mb_y, lo_w, mb_row_h)
		cur_r2_x = _mb_logout_rect.end.x + gap_x
	_mb_perms_toggle_rect = Rect2(cur_r2_x, mb_y, maxf(44.0, ix + iw - cur_r2_x), mb_row_h)
	mb_y += mb_row_h + mb_gap

	var bot_row_y := _body_rect.end.y - (6.0 if not is_large else 10.0) - mb_row_h
	var info_top := mb_y

	if _mb_perms_expanded:
		var p3_w := floorf((iw - gap_x * 2.0) / 3.0)
		_mb_perm_facts_rect = Rect2(ix, mb_y, p3_w, mb_row_h)
		_mb_perm_actions_rect = Rect2(_mb_perm_facts_rect.end.x + gap_x, mb_y, p3_w, mb_row_h)
		_mb_perm_proactive_rect = Rect2(_mb_perm_actions_rect.end.x + gap_x, mb_y, iw - p3_w * 2.0 - gap_x * 2.0, mb_row_h)
		mb_y += mb_row_h + mb_gap

		_mb_perm_screen_rect = Rect2(ix, mb_y, p3_w, mb_row_h)
		_mb_perm_apps_rect = Rect2(_mb_perm_screen_rect.end.x + gap_x, mb_y, p3_w, mb_row_h)
		_mb_revoke_desktop_rect = Rect2(_mb_perm_apps_rect.end.x + gap_x, mb_y, iw - p3_w * 2.0 - gap_x * 2.0, mb_row_h)
		mb_y += mb_row_h + mb_gap

		_mb_screen_pick_rect = Rect2(ix, mb_y, p3_w, mb_row_h)
		_mb_confirm_toggle_rect = Rect2(_mb_screen_pick_rect.end.x + gap_x, mb_y, p3_w, mb_row_h)
		_mb_perm_helper_rect = Rect2(_mb_confirm_toggle_rect.end.x + gap_x, mb_y, iw - p3_w * 2.0 - gap_x * 2.0, mb_row_h)
		info_top = _mb_screen_pick_rect.end.y + 4.0
	else:
		# Folded default: clean Resident Gateway token bridge (伙伴接入)
		_sec3_h = 18.0 if not is_large else 20.0
		_sec3_y = mb_y + (2.0 if _body_rect.size.y < 248.0 else 6.0)
		var rg_y := _sec3_y + _sec3_h + 4.0
		var arr_w := 24.0 if not is_large else 28.0
		_res_prev_rect = Rect2(ix, rg_y, arr_w, mb_row_h)
		_res_next_rect = Rect2(ix + iw - arr_w, rg_y, arr_w, mb_row_h)
		rg_y += mb_row_h + mb_gap
		var has_sel_cred := _resident_has_cred(_selected_resident_id())
		var rev_w := (52.0 if not is_large else 60.0) if (has_sel_cred or _is_startup_preview_mode()) else 0.0
		var iss_w := 88.0 if not is_large else 100.0
		if rev_w > 0.0:
			_revoke_rect = Rect2(ix + iw - rev_w, rg_y, rev_w, mb_row_h)
			_issue_rect = Rect2(_revoke_rect.position.x - iss_w - gap_x, rg_y, iss_w, mb_row_h)
		else:
			_issue_rect = Rect2(ix + iw - iss_w, rg_y, iss_w, mb_row_h)
		info_top = _issue_rect.end.y + 4.0

	if bot_row_y - info_top >= 14.0:
		_mb_info_rect = Rect2(ix, info_top, iw, bot_row_y - info_top - 2.0)

	# Row 5: [岛内聊天] [进入桌宠] (+ [查看屏幕] when screen read active) [伴随令牌] (+ [吊销] when cred exists)
	var show_rd_scr := ready_l and mc_l != null and bool(mc_l.get("desktop_screen_read"))
	var show_comp_rev := _resident_has_companion_cred(_bound_companion_resident_id())
	var rev_tok_w := (52.0 if not is_large else 60.0) if show_comp_rev else 0.0
	var main_cnt := 4 if show_rd_scr else 3
	var total_gaps_r5 := float(main_cnt - 1 + (1 if show_comp_rev else 0)) * gap_x
	var q_w := floorf((iw - rev_tok_w - total_gaps_r5) / float(main_cnt))
	_mb_open_chat_rect = Rect2(ix, bot_row_y, q_w, mb_row_h)
	_mb_open_pet_rect = Rect2(_mb_open_chat_rect.end.x + gap_x, bot_row_y, q_w, mb_row_h)
	var cur_r5_x := _mb_open_pet_rect.end.x + gap_x
	if show_rd_scr:
		_mb_read_screen_rect = Rect2(cur_r5_x, bot_row_y, q_w, mb_row_h)
		cur_r5_x = _mb_read_screen_rect.end.x + gap_x
	var tok_end := (ix + iw - rev_tok_w - gap_x) if show_comp_rev else (ix + iw)
	_mb_token_rect = Rect2(cur_r5_x, bot_row_y, maxf(64.0, tok_end - cur_r5_x), mb_row_h)
	if show_comp_rev:
		_mb_token_revoke_rect = Rect2(_mb_token_rect.end.x + gap_x, bot_row_y, rev_tok_w, mb_row_h)

	if _host_edit != null:
		_host_edit.position = _mb_host_rect.position
		_host_edit.size = _mb_host_rect.size
	if _pass_edit != null:
		_pass_edit.position = _mb_pass_rect.position
		_pass_edit.size = _mb_pass_rect.size


func _volume_track(options: Array[Dictionary]) -> Rect2:
	if options.is_empty():
		return Rect2()
	return (options[0]["rect"] as Rect2).merge(options.back()["rect"] as Rect2)


## Stops span the whole track (inset by half a knob) so the value reads right after the rail.
func _volume_stops(options: Array[Dictionary]) -> Array[float]:
	var track := _volume_track(options)
	var out: Array[float] = []
	for i in options.size():
		out.append(roundf(track.position.x + 7.0 + (track.size.x - 14.0) * float(i) / float(options.size() - 1)))
	return out


func _volume_level_at(options: Array[Dictionary], x: float) -> String:
	var stops := _volume_stops(options)
	var best := 0
	for i in stops.size():
		if absf(x - stops[i]) < absf(x - stops[best]):
			best = i
	return String(options[best]["id"])


func _volume_stop_index(level_id: String) -> int:
	for i in VOLUME_TIERS.size():
		if String(VOLUME_TIERS[i]["id"]) == level_id:
			return i
	return 0


func _play_volume_tick(which: String, level_id: String, volume_offset_db: float = 0.0) -> void:
	if which == "sfx" and level_id == "off":
		return
	var idx := _volume_stop_index(level_id)
	var norm := float(idx) / float(maxi(1, VOLUME_TIERS.size() - 1))
	ValleyPocketUiTheme.play_slider_tick(norm, self, idx == 0 or idx == VOLUME_TIERS.size() - 1, volume_offset_db)


func _preview_volume(which: String, level_id: String) -> void:
	var cur := ambience_level if which == "amb" else sfx_level
	if cur == level_id:
		return
	if which == "amb":
		ambience_level = level_id
	else:
		sfx_level = level_id
	_start_slider_glide(which, cur)
	_apply_audio_buses()
	_play_volume_tick(which, level_id)
	queue_redraw()


## Returns true when the event belonged to a volume slider.
func _handle_volume_drag(event: InputEvent) -> bool:
	if _active_tab != 0:
		return false
	if event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		var mb := event as InputEventMouseButton
		if mb.pressed and not mb.canceled and _vol_drag.is_empty():
			for w: String in ["amb", "sfx"]:
				var opts: Array[Dictionary] = _amb_rects if w == "amb" else _sfx_rects
				if _volume_track(opts).has_point(mb.position):
					_vol_drag = w
					_vol_drag_origin = ambience_level if w == "amb" else sfx_level
					var target := _volume_level_at(opts, mb.position.x)
					if target != _vol_drag_origin:
						_preview_volume(w, target)
					else:
						_play_volume_tick(w, target, -2.5)
					queue_redraw()
					return true
			return false
		if _vol_drag.is_empty():
			return false
		var which := _vol_drag
		_vol_drag = ""
		if mb.canceled:
			_preview_volume(which, _vol_drag_origin)
		else:
			var final := ambience_level if which == "amb" else sfx_level
			if which == "amb":
				_set_ambience_level(final, false)
			else:
				_set_sfx_level(final, false)
		queue_redraw()
		return true
	if event is InputEventMouseMotion and not _vol_drag.is_empty():
		var opts: Array[Dictionary] = _amb_rects if _vol_drag == "amb" else _sfx_rects
		_preview_volume(_vol_drag, _volume_level_at(opts, (event as InputEventMouseMotion).position.x))
		return true
	return false


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	if _handle_volume_drag(event):
		_kstate.update(self, event, _collect_hit_rects())
		accept_event()
		return
	var clicked := _kstate.update_click(self, event, _collect_hit_rects())
	if event is InputEventMouseButton and (event.pressed or clicked) and not event.canceled:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			close_modal()
			accept_event()
			return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		var mp := mb.position
		if (clicked and _close_rect.has_point(mp)) or not _panel_rect.has_point(mp):
			close_modal()
			accept_event()
			return
		if not clicked:
			accept_event()
			return
		if _touch_size_rect.has_point(mp) and _return_error.is_empty():
			touch_size = (touch_size + 1) % TOUCH_LABELS.size()
			touch_size_changed.emit(touch_size)
			ValleyPocketUiTheme.play_sfx("tab", self)
			queue_redraw()
			accept_event()
			return
		if _return_rect.has_point(mp):
			accept_event()
			return_to_startup_requested.emit()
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
		if _quality_rect.has_point(mp):
			_set_quality_mode("turbo" if quality_mode == "quality" else "quality")
			accept_event()
			return
		if _motion_rect.has_point(mp):
			_set_reduced_motion(not reduced_motion)
			accept_event()
			return
		if _wardrobe_rect.has_point(mp):
			set_free_wardrobe_enabled(not dev_free_wardrobe, true)
			accept_event()
			return
		if _quick_wardrobe_rect.has_area() and _quick_wardrobe_rect.has_point(mp):
			ValleyPocketUiTheme.play_sfx("confirm", self)
			close_modal()
			quick_wardrobe_requested.emit()
			accept_event()
			return


func _handle_maibot_tab_click(mp: Vector2) -> void:
	if _res_prev_rect.has_area() and _res_prev_rect.has_point(mp):
		_selected_resident_idx -= 1
		_feedback_text = ""
		ValleyPocketUiTheme.play_sfx("tab", self)
		_compute_layout()
		queue_redraw()
		return
	if _res_next_rect.has_area() and _res_next_rect.has_point(mp):
		_selected_resident_idx += 1
		_feedback_text = ""
		ValleyPocketUiTheme.play_sfx("tab", self)
		_compute_layout()
		queue_redraw()
		return
	if _issue_rect.has_area() and _issue_rect.has_point(mp):
		_issue_token_for_selected()
		_compute_layout()
		return
	if _revoke_rect.has_area() and _revoke_rect.has_point(mp):
		_revoke_token_for_selected()
		_compute_layout()
		return
	if _mb_perms_toggle_rect.has_area() and _mb_perms_toggle_rect.has_point(mp):
		_mb_perms_expanded = not _mb_perms_expanded
		ValleyPocketUiTheme.play_sfx("tab", self)
		_compute_layout()
		queue_redraw()
		return
	if _is_startup_preview_mode():
		_feedback_text = "请先进入家园存档后连接麦麦"
		ValleyPocketUiTheme.play_sfx("tab", self)
		queue_redraw()
		return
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

	var is_large := (_tier == M.TIER_DESKTOP and size.x >= 600.0 and size.y >= 380.0)
	var pad := _body_rect.position.x - _panel_rect.position.x
	var px := _panel_rect.position.x
	var py := _panel_rect.position.y

	# Keep the return action accessible from both settings tabs.
	var hdr_y := py + pad
	var hdr_h := _close_rect.size.y
	var emb_h := 10.0 if not is_large else 14.0
	var ew := M.draw_rainbow_emblem(self, Vector2(px + pad, roundf(hdr_y + (hdr_h - (emb_h + 4.0)) * 0.5)), emb_h)
	var title := "系统设置" if _return_error.is_empty() else _return_error
	var title_color := M.COL_INK_DEEP if _return_error.is_empty() else M.COL_DANGER
	if _touch_size_rect.has_area() and _return_error.is_empty():
		var label := ("界面大小 · " if _touch_size_rect.size.x >= 100.0 else "界面 · ") + String(TOUCH_LABELS[touch_size])
		M.draw_icon_keycap(self, _touch_size_rect, "", label, "mint", _kstate.is_pressed("touch_size"), _kstate.is_hovered("touch_size"))
	else:
		M.draw_text(self, f, Vector2(px + pad + ew + M.SP_8, M.text_baseline_y(hdr_y, hdr_h, 12)), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, title_color, true)
	M.draw_icon_keycap(self, _return_rect, "logout", "正在返回" if _return_pending else "返回主界面", "locked" if _return_pending else "normal", _kstate.is_pressed("return_to_startup"), _kstate.is_hovered("return_to_startup"))
	M.draw_icon_keycap(self, _tab_general_rect, "", "常规", "mint" if _active_tab == 0 else "normal", _kstate.is_pressed("tab_general"), _kstate.is_hovered("tab_general"))
	var mb_ready := maibot_companion != null and bool(maibot_companion.call("is_ready"))
	M.draw_icon_keycap(self, _tab_maibot_rect, "chat", "麦麦接入", "mint" if _active_tab == 1 else "normal", _kstate.is_pressed("tab_maibot"), _kstate.is_hovered("tab_maibot"))
	if mb_ready:
		M.draw_led(self, Vector2(_tab_maibot_rect.end.x - 8.0, _tab_maibot_rect.position.y + 3.0), true)
	M.draw_icon_keycap(self, _close_rect, "close", "", "normal", _kstate.is_pressed("close"), _kstate.is_hovered("close"))

	M.draw_lcd_screen(self, _body_rect, false, true)
	var ix := _body_rect.position.x + pad
	var iw := _body_rect.size.x - pad * 2.0
	if _active_tab == 1:
		_draw_maibot_tab(f, ix, iw, is_large)
		return

	_draw_volume_slider(f, ix, "leaf", "环境音", _amb_rects, "amb", ambience_level)
	_draw_volume_slider(f, ix, "music", "音效", _sfx_rects, "sfx", sfx_level)
	M.draw_hairline(self, ix, _hl1_y, iw)
	_draw_preference(f, "quality", _quality_rect, "sparkle", "画质", "精致" if quality_mode == "quality" else "轻快")
	_draw_preference(f, "motion", _motion_rect, "sliders", "动效", "减弱" if reduced_motion else "标准")
	if _hl2_y > 0.0:
		M.draw_hairline(self, ix, _hl2_y, iw)
	_draw_preference(f, "wardrobe", _wardrobe_rect, "shirt", "开发 · 全服饰" if _wardrobe_rect.size.x >= 220.0 else "全服饰", "开启" if dev_free_wardrobe else "关闭")
	if _quick_wardrobe_rect.has_area():
		M.draw_icon_keycap(self, _quick_wardrobe_rect, "shirt", "", "normal", _kstate.is_pressed("quick_wardrobe"), _kstate.is_hovered("quick_wardrobe"))

	if _kstate.is_hovered("quality"):
		M.draw_key_hint(self, _quality_rect, "切换到轻快" if quality_mode == "quality" else "切换到精致")
	elif _kstate.is_hovered("motion"):
		M.draw_key_hint(self, _motion_rect, "恢复标准动效" if reduced_motion else "减弱动效")
	elif _kstate.is_hovered("wardrobe"):
		M.draw_key_hint(self, _wardrobe_rect, "关闭全服饰选搭" if dev_free_wardrobe else "开启全服饰选搭")
	elif _quick_wardrobe_rect.has_area() and _kstate.is_hovered("quick_wardrobe"):
		M.draw_key_hint(self, _quick_wardrobe_rect, "打开衣柜")


func _draw_resident_gateway_section(f: Font, ix: float, iw: float) -> void:
	if not _res_prev_rect.has_area():
		return
	var sec3_y := _sec3_y
	var sec3_h := _sec3_h
	M.draw_icon(self, Vector2(ix, roundf(sec3_y + (sec3_h - 12.0) * 0.5)), "key_token", 12)
	M.draw_text(self, f, Vector2(ix + 18.0, M.text_baseline_y(sec3_y, sec3_h, 12)), "伙伴接入", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)

	var gw_on := (not _is_startup_preview_mode()) and (_gateway_listening() or _gateway_ws_connected())
	if gw_on:
		var gw_lbl := "在线"
		var gw_w := roundf(M.measure_text_px(gw_lbl, 12) + 30.0)
		var gw_r := Rect2(ix + iw - gw_w, sec3_y, gw_w, sec3_h)
		M._draw_round_box(self, gw_r, Color("#EDF6EE"), Color("#A9D2B2"), 1, int(roundf(sec3_h * 0.48)))
		M.draw_led(self, Vector2(gw_r.position.x + 8.0, roundf(gw_r.position.y + (gw_r.size.y - 6.0) * 0.5)), true)
		M.draw_text(self, f, Vector2(gw_r.position.x + 18.0, M.text_baseline_y(gw_r.position.y, gw_r.size.y, 12)), gw_lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ACCENT_TEXT)

	var startup_guard := _is_startup_preview_mode()
	var sel_rid := _selected_resident_id()
	var sel_nm := _resident_display_name(sel_rid)
	var is_online := _resident_is_online(sel_rid)
	var has_cred := _resident_has_cred(sel_rid)
	var st_zh := " · 在线" if is_online else (" · 已签发" if has_cred else "")
	var sel_face_h := _res_prev_rect.size.y - 3.0
	M.draw_icon_keycap(self, _res_prev_rect, "chevron_left", "", "normal", _kstate.is_pressed("res_prev"), _kstate.is_hovered("res_prev"))
	M.draw_icon_keycap(self, _res_next_rect, "chevron_right", "", "normal", _kstate.is_pressed("res_next"), _kstate.is_hovered("res_next"))
	var mid_r := Rect2(_res_prev_rect.end.x + 6.0, _res_prev_rect.position.y, _res_next_rect.position.x - _res_prev_rect.end.x - 12.0, sel_face_h)
	M.draw_cozy_card(self, mid_r, Color("#FAF6EA"), M.COL_RULE, Color(0, 0, 0, 0), 2.5)
	M.draw_icon(self, Vector2(mid_r.position.x + 10.0, roundf(mid_r.position.y + (mid_r.size.y - 12.0) * 0.5)), "users", 12)
	if is_online:
		M.draw_led(self, Vector2(mid_r.position.x + 26.0, roundf(mid_r.position.y + (mid_r.size.y - 6.0) * 0.5)), true)
	var nm_x := mid_r.position.x + (38.0 if is_online else 26.0)
	M.draw_text(self, f, Vector2(nm_x, M.text_baseline_y(mid_r.position.y, mid_r.size.y, 12)), M.fit_text_px(sel_nm + st_zh, mid_r.end.x - nm_x - 8.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)

	var mask_w := _issue_rect.position.x - ix - 8.0
	var mask_r := Rect2(ix, _issue_rect.position.y, maxf(64.0, mask_w), _issue_rect.size.y - 3.0)
	var default_tok_s := "进入家园存档后可管理居民令牌" if startup_guard else ("••••••••" if has_cred else "未签发令牌")
	var status_s := _feedback_text if not _feedback_text.is_empty() else default_tok_s
	M.draw_badge_pill(self, mask_r, "key_token", status_s, Color("#EDF6EE") if (not startup_guard and (not _feedback_text.is_empty() or has_cred)) else Color("#F3EFE2"), Color("#A9D2B2") if (not startup_guard and has_cred) else M.COL_RULE, M.COL_ACCENT_TEXT if (not startup_guard and (not _feedback_text.is_empty() or has_cred)) else M.COL_SCREEN_DIM, false)

	var can_issue := (not startup_guard) and resident_gateway != null
	M.draw_icon_keycap(self, _issue_rect, "copy", "签发令牌", "normal" if can_issue else "locked", can_issue and _kstate.is_pressed("issue"), can_issue and _kstate.is_hovered("issue"))
	if _revoke_rect.has_area():
		var can_rev := (not startup_guard) and resident_gateway != null and has_cred
		M.draw_icon_keycap(self, _revoke_rect, "close", "吊销", "normal" if can_rev else "locked", can_rev and _kstate.is_pressed("revoke"), can_rev and _kstate.is_hovered("revoke"))


func _draw_preference(f: Font, key: String, rect: Rect2, icon: String, label: String, value: String) -> void:
	var is_switch := key == "wardrobe"
	var face: Rect2
	if is_switch:
		var hov := _kstate.is_hovered(key)
		M.draw_cozy_card(self, rect, Color("#F6F1E3") if hov else Color("#F3EDE0"), M.COL_HOT if hov else M.COL_RULE, Color(0, 0, 0, 0), 2.5)
		face = rect.grow(-1.0)
	else:
		face = M.draw_keycap(self, rect, "normal", _kstate.is_pressed(key), _kstate.is_hovered(key))
	var mid := roundf(face.get_center().y)
	var baseline := M.text_baseline_y(face.position.y, face.size.y, 12)
	M.draw_icon(self, Vector2(face.position.x + M.SP_8, mid - 6.0), icon, 12)
	M.draw_text(self, f, Vector2(face.position.x + M.SP_24, baseline), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM if (is_switch and not dev_free_wardrobe) else M.COL_INK_DEEP)
	var end_x := face.end.x - (40.0 if is_switch else 28.0)
	M.draw_text(self, f, Vector2(end_x - M.measure_text_px(value, 12), baseline), value, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM if (is_switch and not dev_free_wardrobe) else M.COL_INK_DEEP)
	if is_switch:
		var track := Rect2(face.end.x - 32.0, mid - 6.0, 24.0, 12.0)
		var tgt_t := 1.0 if dev_free_wardrobe else 0.0
		var draw_t := tgt_t
		if _wardrobe_anim_t < 1.0 and _wardrobe_from_t >= 0.0 and not IsleMotionScript.is_reduced_motion():
			draw_t = lerpf(_wardrobe_from_t, tgt_t, IsleMotionScript.ease_out_ui(_wardrobe_anim_t))
		_wardrobe_knob_t = draw_t
		M.draw_toggle_switch(self, track, draw_t)
	else:
		M.draw_icon(self, Vector2(face.end.x - 20.0, mid - 6.0), "cycle", 12)


func _draw_volume_slider(f: Font, x: float, icon: String, label: String, options: Array[Dictionary], which: String, selected: String) -> void:
	var track := _volume_track(options)
	var mid := roundf(track.get_center().y)
	M.draw_icon(self, Vector2(x, mid - 6.0), icon, 12)
	M.draw_text(self, f, Vector2(x + M.SP_16, M.text_baseline_y(track.position.y, track.size.y, 12)), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
	var stops := _volume_stops(options)
	var sel_i := 0
	var hovered := false
	for i in options.size():
		if String(options[i]["id"]) == selected:
			sel_i = i
		hovered = hovered or _kstate.is_hovered("%s_%s" % [which, String(options[i]["id"])])
	var tgt_x := stops[sel_i]
	var draw_x := tgt_x
	if which == "amb":
		if _amb_anim_t < 1.0 and _amb_from_x >= 0.0 and not IsleMotionScript.is_reduced_motion():
			draw_x = roundf(lerpf(_amb_from_x, tgt_x, IsleMotionScript.ease_out_ui(_amb_anim_t)))
		_amb_knob_x = draw_x
	else:
		if _sfx_anim_t < 1.0 and _sfx_from_x >= 0.0 and not IsleMotionScript.is_reduced_motion():
			draw_x = roundf(lerpf(_sfx_from_x, tgt_x, IsleMotionScript.ease_out_ui(_sfx_anim_t)))
		_sfx_knob_x = draw_x
	var rail := Rect2(stops[0], mid - 2.0, stops.back() - stops[0], 4.0)
	M._draw_round_box(self, rail.grow(1.0), M.COL_METER_TRACK, M.COL_RULE, 1, 2)
	if draw_x > rail.position.x + 0.5:
		draw_rect(Rect2(rail.position, Vector2(draw_x - rail.position.x, rail.size.y)), M.COL_METER)
	for i in stops.size():
		if absf(stops[i] - draw_x) > 4.0:
			draw_rect(Rect2(stops[i] - 1.0, mid - 5.0, 2.0, 10.0), M.COL_METER if stops[i] <= draw_x else M.COL_LO)
	var dragging := _vol_drag == which
	var knob_h := minf(track.size.y - 4.0, 20.0)
	var knob := Rect2(roundf(draw_x - 7.0), roundf(mid - knob_h * 0.5), 14.0, knob_h)
	M.draw_keycap(self, knob, "mint" if sel_i > 0 else "normal", dragging, hovered and not dragging)
	var caption := String(options[sel_i]["label"])
	var value_x := track.end.x + M.SP_8 + 2.0
	M.draw_text(self, f, Vector2(value_x, M.text_baseline_y(track.position.y, track.size.y, 12)), caption, HORIZONTAL_ALIGNMENT_LEFT, VOLUME_VALUE_W, 12, M.COL_SCREEN_DIM if sel_i == 0 else M.COL_ACCENT_TEXT)


func _draw_mb_key(key: String, r: Rect2, icon: String, caption: String, tone: String) -> void:
	# The visible state also determines which keys may receive clicks.
	if tone == "locked":
		_mb_disabled[key] = true
	var pressed := tone != "locked" and _kstate.is_pressed(key)
	var hovered := tone != "locked" and _kstate.is_hovered(key)
	M.draw_icon_keycap(self, r, icon, caption, tone, pressed, hovered)


func _draw_maibot_tab(f: Font, ix: float, iw: float, _is_large: bool) -> void:
	_mb_disabled.clear()
	var is_web := OS.has_feature("web")
	var startup_guard := _is_startup_preview_mode()
	if is_web:
		var notice_y := _body_rect.position.y + 12.0
		M.draw_text(self, f, Vector2(ix, M.text_baseline_y(notice_y, 20.0, 12)), M.fit_text_px("桌面端支持连接本地麦麦 WebUI", iw, 12), HORIZONTAL_ALIGNMENT_CENTER, iw, 12, M.COL_SCREEN_DIM)
		M.draw_hairline(self, ix, notice_y + 24.0, iw)
		_draw_resident_gateway_section(f, ix, iw)
		return

	var mc: Variant = null if startup_guard else maibot_companion
	var signed := mc != null and bool(mc.get("signed_in"))
	var logging := mc != null and bool(mc.get("logging_in"))
	var cli: Variant = mc.get("client") if mc != null else null
	var active_conn := cli != null and bool(cli.call("is_connecting_or_active"))
	var ready := mc != null and bool(mc.call("is_ready"))
	var can_conn := mc != null and bool(mc.call("can_connect"))

	# Subtle visual section divider between MaiBot WebUI controls and Resident Gateway / Permissions
	if not _mb_perms_expanded and _sec3_y > _mb_bind_rect.end.y + 1.0:
		M.draw_hairline(self, ix, roundf((_mb_bind_rect.end.y + _sec3_y) * 0.5), iw)
	if _mb_open_chat_rect.has_area():
		var bot_div_y := roundf(_mb_open_chat_rect.position.y - 5.0)
		if bot_div_y > _mb_bind_rect.end.y + 12.0:
			M.draw_hairline(self, ix, bot_div_y, iw)

	# Row 1: Login button (+ Status Pill ONLY when logging-in / connecting / ready)
	var can_login := mc != null and not logging and not active_conn
	_draw_mb_key("mb_login", _mb_login_rect, "", "登录中" if logging else "登录", ("normal" if (signed or can_conn) else "coral") if can_login else "locked")
	if _mb_status_rect.has_area():
		var st_lbl := String(mc.call("get_status_label")) if (mc != null and mc.has_method("get_status_label")) else ("在线" if ready else "连接中")
		M._draw_round_box(self, _mb_status_rect, Color("#EDF6EE") if ready else Color("#F3EFE2"), Color("#A9D2B2") if ready else M.COL_RULE, 1, 8)
		M.draw_led(self, Vector2(_mb_status_rect.position.x + 7.0, roundf(_mb_status_rect.position.y + (_mb_status_rect.size.y - 6.0) * 0.5)), ready)
		M.draw_text(self, f, Vector2(_mb_status_rect.position.x + 17.0, M.text_baseline_y(_mb_status_rect.position.y, _mb_status_rect.size.y, 12)), M.fit_text_px(st_lbl, _mb_status_rect.size.x - 22.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ACCENT_TEXT if ready else M.COL_SCREEN_DIM)

	# Row 2: Bot Picker + Bound Resident + Connect/Disconnect (+ Logout) + Permissions Disclosure Toggle
	var blist: Array = mc.get("bots") as Array if mc != null else []
	var sel_bot: Dictionary = mc.call("get_selected_bot") as Dictionary if (mc != null and mc.has_method("get_selected_bot")) else {}
	var bot_lbl := "选择 Bot" if not signed else "暂无 Bot"
	if not sel_bot.is_empty():
		var b_run := String(sel_bot.get("status", "")) == "running"
		bot_lbl = String(sel_bot.get("name", "")) + ("" if b_run else "（未运行）")
	elif not blist.is_empty():
		bot_lbl = String((blist[0] as Dictionary).get("name", "Bot"))
	var can_pick := blist.size() > 1 and not active_conn
	_draw_mb_key("mb_bot_prev", _mb_bot_prev_rect, "chevron_left", "", "normal" if can_pick else "locked")
	M.draw_cozy_card(self, _mb_bot_mid_rect, Color("#FAF6EA"), M.COL_RULE, Color(0, 0, 0, 0), 2.0)
	M.draw_text(self, f, Vector2(_mb_bot_mid_rect.position.x + 6.0, M.text_baseline_y(_mb_bot_mid_rect.position.y, _mb_bot_mid_rect.size.y, 12)), M.fit_text_px(bot_lbl, _mb_bot_mid_rect.size.x - 12.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP if not sel_bot.is_empty() else M.COL_SCREEN_DIM)
	_draw_mb_key("mb_bot_next", _mb_bot_next_rect, "chevron_right", "", "normal" if can_pick else "locked")

	var bind_rid := String(mc.get("bound_resident_id")) if mc != null else "clover"
	var bind_nm := _resident_display_name(bind_rid)
	var bind_cap := M.fit_text_px("绑定:%s" % bind_nm, maxf(36.0, _mb_bind_rect.size.x - 28.0), 12)
	_draw_mb_key("mb_bind", _mb_bind_rect, "users", bind_cap, "locked" if startup_guard else "normal")

	var conn_en := active_conn or can_conn
	_draw_mb_key("mb_connect", _mb_connect_rect, "", "断开" if active_conn else "连接", "coral" if (not active_conn and can_conn) else ("normal" if active_conn else "locked"))
	if _mb_logout_rect.has_area():
		_draw_mb_key("mb_logout", _mb_logout_rect, "", "登出", "normal")
	if _mb_perms_toggle_rect.has_area():
		var perm_ic := "sliders" if _mb_perms_toggle_rect.size.x >= 56.0 else ""
		_draw_mb_key("mb_perms_toggle", _mb_perms_toggle_rect, perm_ic, "权限", "mint" if _mb_perms_expanded else "normal")

	if _mb_perms_expanded:
		var p_facts := mc != null and bool(mc.get("share_game_facts"))
		var p_acts := mc != null and bool(mc.get("allow_game_actions"))
		var p_pro := mc != null and bool(mc.get("proactive_enabled"))
		_draw_mb_key("mb_perm_facts", _mb_perm_facts_rect, "", "岛上实况:" + ("开" if p_facts else "关"), "locked" if startup_guard else ("mint" if p_facts else "normal"))
		_draw_mb_key("mb_perm_actions", _mb_perm_actions_rect, "", "行动授权:" + ("开" if p_acts else "关"), "locked" if startup_guard else ("mint" if p_acts else "normal"))
		_draw_mb_key("mb_perm_proactive", _mb_perm_proactive_rect, "", "主动分享:" + ("开" if p_pro else "关"), "locked" if startup_guard else ("mint" if p_pro else "normal"))

		var p_scr := mc != null and bool(mc.get("desktop_screen_read"))
		var p_app := mc != null and bool(mc.get("desktop_app_read"))
		var scr_sup := mc != null and bool(mc.call("is_screen_capture_supported"))
		var app_sup := mc != null and bool(mc.call("is_applications_supported"))
		_draw_mb_key("mb_perm_screen", _mb_perm_screen_rect, "", "屏幕感知:" + ("开" if p_scr else ("关" if scr_sup else "无")), "mint" if p_scr else ("normal" if scr_sup else "locked"))
		_draw_mb_key("mb_perm_apps", _mb_perm_apps_rect, "", "应用感知:" + ("开" if p_app else ("关" if app_sup else "无")), "mint" if p_app else ("normal" if app_sup else "locked"))
		var has_desk := p_scr or p_app
		_draw_mb_key("mb_revoke_desktop", _mb_revoke_desktop_rect, "close", "撤回桌面", "normal" if has_desk else "locked")

		var caps: Dictionary = mc.call("get_platform_capabilities") as Dictionary if (mc != null and mc.has_method("get_platform_capabilities")) else {}
		var scr_lbl := String(mc.call("get_selected_screen_label")) if (mc != null and mc.has_method("get_selected_screen_label")) else "主屏"
		var multi_scr := mc != null and (mc.call("get_available_screens") as Array).size() > 1
		_draw_mb_key("mb_screen_pick", _mb_screen_pick_rect, "", "截屏:%s" % scr_lbl, "normal" if (scr_sup and multi_scr) else "locked")
		var cf_on := mc != null and bool(mc.get("confirm_before_desktop_send"))
		_draw_mb_key("mb_confirm_toggle", _mb_confirm_toggle_rect, "", "发前确认:" + ("开" if cf_on else "关"), "locked" if startup_guard else ("mint" if cf_on else "normal"))
		if bool(caps.get("permission_settings_supported", false)):
			_draw_mb_key("mb_perm_helper", _mb_perm_helper_rect, "gear", "录屏权限", "locked" if startup_guard else "normal")
		else:
			var can_share_apps := ready and p_app and mc != null and not bool(mc.get("sending"))
			_draw_mb_key("mb_perm_helper", _mb_perm_helper_rect, "app_window", "分享应用", "normal" if can_share_apps else "locked")
	else:
		_draw_resident_gateway_section(f, ix, iw)

	# Action feedback line ONLY (zero capability-dump prose)
	var fb_txt := _feedback_text if not _feedback_text.is_empty() else (String(mc.get("last_error")) if mc != null else "")
	if startup_guard and fb_txt.is_empty() and _mb_perms_expanded:
		fb_txt = "进入家园存档后可配置连接"
	if not fb_txt.is_empty() and _mb_info_rect.has_area():
		var ok_fb := ("成功" in fb_txt or "已复制" in fb_txt or "已请求复制" in fb_txt or "已存本地" in fb_txt or "已吊销" in fb_txt or "已撤回" in fb_txt or "已授权" in fb_txt or "已允许" in fb_txt or "已发送" in fb_txt or "已切换" in fb_txt or "已开启" in fb_txt or "已关闭" in fb_txt or "已打开" in fb_txt or "已分享" in fb_txt or "请预览" in fb_txt or "请确认" in fb_txt or "正在准备" in fb_txt or "正在读取" in fb_txt)
		M.draw_text(self, f, Vector2(ix, M.text_baseline_y(_mb_info_rect.position.y, 16.0, 12)), M.fit_text_px(fb_txt, iw, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ACCENT_TEXT if ok_fb else M.COL_DANGER)

	# Row 5: Quick actions (single primary CTA rule: action keys stay normal, not non-tab mint)
	_draw_mb_key("mb_open_chat", _mb_open_chat_rect, "chat", "岛内聊天", "locked" if startup_guard else "normal")
	_draw_mb_key("mb_open_pet", _mb_open_pet_rect, "desktop_pet", "进入桌宠", "locked" if startup_guard else "normal")
	if _mb_read_screen_rect.has_area():
		var p_scr_q := mc != null and bool(mc.get("desktop_screen_read"))
		var can_rd_scr := ready and p_scr_q and mc != null and bool(mc.get("remote_screen_enabled")) and not bool(mc.get("reading_screen"))
		_draw_mb_key("mb_read_screen", _mb_read_screen_rect, "camera", "查看屏幕", "normal" if can_rd_scr else "locked")
	_draw_mb_key("mb_token", _mb_token_rect, "copy", "伴随令牌", "normal" if (not startup_guard and resident_gateway != null) else "locked")
	if _mb_token_revoke_rect.has_area():
		var can_rev_comp := (not startup_guard) and resident_gateway != null and _resident_has_companion_cred(_bound_companion_resident_id())
		_draw_mb_key("mb_token_revoke", _mb_token_revoke_rect, "close", "吊销", "normal" if can_rev_comp else "locked")
