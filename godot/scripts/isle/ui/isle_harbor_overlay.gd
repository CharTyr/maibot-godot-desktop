extends Control
class_name IsleHarborOverlay
## Non-Modal Millennium Harbor Top Route Pill & Bottom Spatial Earshot Chat Bar.
## - Mounted directly inside IsleUiRoot.ui_sub_viewport (NEVER registered in MODAL_DEFS!).
## - Visible ONLY when on Harbor, outside Desktop Pet Mode, and not occluded by modals/dialogue/camera.
## - Strict M1/M6 compliance: warm espresso ink (#2A211B / #422A2D), zero pure black, zero bracket keycaps,
##   zero raw URLs/ports/engine jargon.
## - Guaranteed zero-overflow & zero-overlap against all HUD chrome across 1320x828, 1280x720, 800x500, 540x360.

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const ValleyPocketUiThemeScript = preload("res://scripts/valley_pocket_ui_theme.gd")

signal say_submitted(text: String, target_fp: String)
signal player_typing_started()
signal channel_switch_requested(channel_id: int)
signal passcode_switch_requested(passcode: String)
signal auto_route_requested()
signal channels_refresh_requested()
signal copy_passcode_requested(passcode: String)
signal photo_cue_requested()
signal tabletop_reopen_requested()
signal tabletop_invite_response_requested(table_id: String, accept: bool, role: String)

const COL_INK_WARM := Color("#2A211B")
const COL_INK_WINE := Color("#422A2D")
const COL_INK_MUTED := Color("#6D5B4E")
const COL_PILL_BG := Color("#F7F0DF")
const COL_PILL_BD := Color("#6E5D4F")
const COL_PILL_HI := Color("#FFFDF6")
const COL_LCD_FILL := Color("#FBF7EA")
const COL_CHIP_BG := Color("#E9F2E4")
const COL_CHIP_BD := Color("#5A8564")
const COL_CHIP_INK := Color("#2D5638")
const COL_ONLINE_DOT := Color("#59B36E")
const COL_RECONN_DOT := Color("#E2A43B")
const COL_OFFLINE_DOT := Color("#A89886")
const MAX_EARSHOT_LOG: int = 24
const PANEL_ENTER_DUR_S: float = 0.140
const PANEL_EXIT_DUR_S: float = 0.100

var harbor_active: bool = false
var suppressed_by_ui: bool = false
var hud_ref: Control = null

var status_mode: String = "offline" # "offline" | "matching" | "connecting" | "handshaking" | "connected" | "reconnecting"
var display_label: String = "单人漫步"
var is_private_room: bool = false
var current_channel_id: int = 0
var current_passcode: String = ""
var room_peer_count: int = 1
var room_cap: int = 24
var channels_list: Array[Dictionary] = []

var target_fp: String = ""
var target_name: String = ""
var on_photo_stage: bool = false
var polaroid_reveal_active: bool = false
var photo_cue_cooldown_sec: float = 0.0
var photo_cd_active: bool = false
var photo_cd_number: int = 3
var photo_cd_from_name: String = ""
var active_tabletop_label: String = ""
var pending_tabletop_invite: Dictionary = {}
var home_visit: Variant
var _route_panel_open: bool = false
var _earshot_expanded: bool = false
var _earshot_messages: Array[Dictionary] = [] # [{msg_id, from_fp, from_name, text, is_self, target_fp}]

var _chat_input: LineEdit = null
var _passcode_input: LineEdit = null
var _route_pill_rect: Rect2 = Rect2()
var _copy_code_rect: Rect2 = Rect2()
var _photo_cue_btn_rect: Rect2 = Rect2()
var _photo_cd_pill_rect: Rect2 = Rect2()
var _tabletop_reopen_rect: Rect2 = Rect2()
var _tabletop_invite_rect: Rect2 = Rect2()
var _tabletop_inv_join_rect: Rect2 = Rect2()
var _tabletop_inv_spec_rect: Rect2 = Rect2()
var _tabletop_inv_dismiss_rect: Rect2 = Rect2()
var _route_panel_rect: Rect2 = Rect2()
var _route_channel_rects: Array[Dictionary] = []
var _route_btn_join_code: Rect2 = Rect2()
var _route_btn_auto: Rect2 = Rect2()
var _route_btn_refresh: Rect2 = Rect2()
var _route_btn_copy_in_panel: Rect2 = Rect2()

var _chat_expanded: bool = false
var _chat_trigger_rect: Rect2 = Rect2()
var _log_toggle_visible: bool = false
var _chat_bar_rect: Rect2 = Rect2()
var _target_chip_rect: Rect2 = Rect2()
var _target_chip_label: String = ""
var _send_btn_rect: Rect2 = Rect2()
var _log_toggle_rect: Rect2 = Rect2()
var _earshot_panel_rect: Rect2 = Rect2()
var _earshot_row_rects: Array[Dictionary] = []

var _kstate: M.KeycapState = M.KeycapState.new()
var _layout_sig: String = ""
var _simulated_focus_for_test: bool = false
var _pending_focus_chat: bool = false
var _route_vis_t: float = 0.0
var _earshot_vis_t: float = 0.0
var _invite_vis_t: float = 0.0
var _photo_cd_vis_t: float = 0.0
const CAPSULE_SETTLE_DUR_S: float = 0.13
var _passcode_base_pos: Vector2 = Vector2.ZERO
var _route_panel_proxy: Control = null
var _earshot_panel_proxy: Control = null


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	theme = ValleyPocketUiThemeScript.get_root_theme()
	_build_panel_proxies()
	_build_line_edits()
	set_process(false)
	resized.connect(_on_resized)


func _build_panel_proxies() -> void:
	_earshot_panel_proxy = Control.new()
	_earshot_panel_proxy.name = "HarborEarshotPanelProxy"
	_earshot_panel_proxy.visible = false
	_earshot_panel_proxy.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_earshot_panel_proxy.set_anchors_preset(Control.PRESET_FULL_RECT)
	_earshot_panel_proxy.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_earshot_panel_proxy.draw.connect(_draw_earshot_panel_proxy)
	add_child(_earshot_panel_proxy)

	_route_panel_proxy = Control.new()
	_route_panel_proxy.name = "HarborRoutePanelProxy"
	_route_panel_proxy.visible = false
	_route_panel_proxy.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_route_panel_proxy.set_anchors_preset(Control.PRESET_FULL_RECT)
	_route_panel_proxy.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_route_panel_proxy.draw.connect(_draw_route_panel_proxy)
	add_child(_route_panel_proxy)


func _build_line_edits() -> void:
	var font := M.get_body_font()
	var sb_norm := M.make_pixel_input_style(false, COL_LCD_FILL, 6, 2)
	var sb_focus := M.make_pixel_input_style(true, COL_LCD_FILL, 6, 2)

	_chat_input = LineEdit.new()
	_chat_input.name = "HarborChatLineEdit"
	_chat_input.max_length = 100
	_chat_input.visible = false
	_chat_input.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_chat_input.add_theme_stylebox_override("normal", sb_norm)
	_chat_input.add_theme_stylebox_override("focus", sb_focus)
	M.apply_read_only_input_style(_chat_input, 6, 2)
	_chat_input.add_theme_color_override("font_color", COL_INK_WARM)
	_chat_input.add_theme_color_override("font_placeholder_color", COL_INK_MUTED)
	_chat_input.add_theme_color_override("caret_color", COL_INK_WINE)
	if font != null:
		_chat_input.add_theme_font_override("font", font)
		_chat_input.add_theme_font_size_override("font_size", 12)
	_chat_input.text_changed.connect(_on_chat_text_changed)
	_chat_input.text_submitted.connect(_on_chat_text_submitted)
	add_child(_chat_input)
	_chat_input.placeholder_text = "向身边旅人说点什么…"

	_passcode_input = LineEdit.new()
	_passcode_input.name = "HarborPasscodeLineEdit"
	_passcode_input.max_length = 12
	_passcode_input.visible = false
	_passcode_input.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_passcode_input.add_theme_stylebox_override("normal", sb_norm)
	_passcode_input.add_theme_stylebox_override("focus", sb_focus)
	M.apply_read_only_input_style(_passcode_input, 6, 2)
	_passcode_input.add_theme_color_override("font_color", COL_INK_WARM)
	_passcode_input.add_theme_color_override("font_placeholder_color", COL_INK_MUTED)
	_passcode_input.add_theme_color_override("caret_color", COL_INK_WINE)
	if font != null:
		_passcode_input.add_theme_font_override("font", font)
		_passcode_input.add_theme_font_size_override("font_size", 12)
	_passcode_input.text_submitted.connect(func(_t: String) -> void: _submit_passcode_input())
	add_child(_passcode_input)
	_passcode_input.placeholder_text = "输入航线暗号"


func _hide_panel_proxies() -> void:
	if _route_panel_proxy != null:
		_route_panel_proxy.visible = false
		_route_panel_proxy.modulate = Color(1.0, 1.0, 1.0, 0.0)
	if _earshot_panel_proxy != null:
		_earshot_panel_proxy.visible = false
		_earshot_panel_proxy.modulate = Color(1.0, 1.0, 1.0, 0.0)


func _queue_panel_proxies_redraw() -> void:
	if _route_panel_proxy != null and _route_panel_proxy.visible:
		_route_panel_proxy.queue_redraw()
	if _earshot_panel_proxy != null and _earshot_panel_proxy.visible:
		_earshot_panel_proxy.queue_redraw()


func _queue_all_redraw() -> void:
	queue_redraw()
	_queue_panel_proxies_redraw()


func _sync_panel_proxies() -> void:
	var reduced := IsleMotionScript.is_reduced_motion()
	var k_route := clampf(IsleMotionScript.ease_out_ui(_route_vis_t), 0.0, 1.0)
	var dy_route := 0.0 if reduced else roundf((1.0 - k_route) * -6.0)
	if _route_panel_proxy != null:
		var show_route := visible and _route_vis_t > 0.02 and _route_panel_rect.has_area()
		_route_panel_proxy.visible = show_route
		_route_panel_proxy.modulate = Color(1.0, 1.0, 1.0, k_route)
	if _passcode_input != null:
		var show_pc := visible and _route_panel_open
		_passcode_input.visible = show_pc
		if show_pc:
			_passcode_input.position = Vector2(_passcode_base_pos.x, roundf(_passcode_base_pos.y + dy_route))
			_passcode_input.modulate = Color(1.0, 1.0, 1.0, k_route)
		else:
			_passcode_input.modulate = Color(1.0, 1.0, 1.0, 1.0)

	var k_ear_a := clampf(IsleMotionScript.ease_out_ui(_earshot_vis_t), 0.0, 1.0)
	if _earshot_panel_proxy != null:
		var show_ear := visible and _earshot_vis_t > 0.02 and _earshot_panel_rect.has_area()
		_earshot_panel_proxy.visible = show_ear
		_earshot_panel_proxy.modulate = Color(1.0, 1.0, 1.0, k_ear_a)


func _kick_panel_transition() -> void:
	var route_tgt := 1.0 if _route_panel_open else 0.0
	var ear_tgt := 1.0 if _earshot_expanded else 0.0
	var inv_tgt := 1.0 if not pending_tabletop_invite.is_empty() else 0.0
	var cd_tgt := 1.0 if photo_cd_active else 0.0
	if DisplayServer.get_name() == "headless":
		_route_vis_t = route_tgt
		_earshot_vis_t = ear_tgt
		_invite_vis_t = inv_tgt
		_photo_cd_vis_t = cd_tgt
		set_process(false)
		return
	if not visible:
		_route_vis_t = 0.0
		_earshot_vis_t = 0.0
		_invite_vis_t = inv_tgt
		_photo_cd_vis_t = cd_tgt
		set_process(false)
		_hide_panel_proxies()
		return
	var need_proc := (
		absf(_route_vis_t - route_tgt) > 0.001
		or absf(_earshot_vis_t - ear_tgt) > 0.001
		or absf(_invite_vis_t - inv_tgt) > 0.001
		or absf(_photo_cd_vis_t - cd_tgt) > 0.001
	)
	set_process(need_proc)


func _process(delta: float) -> void:
	if not visible:
		_route_vis_t = 0.0
		_earshot_vis_t = 0.0
		_hide_panel_proxies()
		set_process(false)
		return
	var dt := maxf(delta, 0.0)
	var route_tgt := 1.0 if _route_panel_open else 0.0
	var ear_tgt := 1.0 if _earshot_expanded else 0.0
	var inv_tgt := 1.0 if not pending_tabletop_invite.is_empty() else 0.0
	var cd_tgt := 1.0 if photo_cd_active else 0.0
	var prev_route := _route_vis_t
	var prev_ear := _earshot_vis_t
	var prev_inv := _invite_vis_t
	var prev_cd := _photo_cd_vis_t

	if absf(_route_vis_t - route_tgt) > 0.001:
		var r_dur := PANEL_ENTER_DUR_S if route_tgt > _route_vis_t else PANEL_EXIT_DUR_S
		_route_vis_t = move_toward(_route_vis_t, route_tgt, dt / r_dur)
	else:
		_route_vis_t = route_tgt

	if absf(_earshot_vis_t - ear_tgt) > 0.001:
		var e_dur := PANEL_ENTER_DUR_S if ear_tgt > _earshot_vis_t else PANEL_EXIT_DUR_S
		_earshot_vis_t = move_toward(_earshot_vis_t, ear_tgt, dt / e_dur)
	else:
		_earshot_vis_t = ear_tgt

	if absf(_invite_vis_t - inv_tgt) > 0.001:
		_invite_vis_t = move_toward(_invite_vis_t, inv_tgt, dt / CAPSULE_SETTLE_DUR_S)
	else:
		_invite_vis_t = inv_tgt

	if absf(_photo_cd_vis_t - cd_tgt) > 0.001:
		_photo_cd_vis_t = move_toward(_photo_cd_vis_t, cd_tgt, dt / CAPSULE_SETTLE_DUR_S)
	else:
		_photo_cd_vis_t = cd_tgt

	if not _route_panel_open and _route_vis_t <= 0.01:
		_route_panel_rect = Rect2()
		_route_channel_rects.clear()
		_route_btn_copy_in_panel = Rect2()
	if not _earshot_expanded and _earshot_vis_t <= 0.01:
		_earshot_panel_rect = Rect2()
		_earshot_row_rects.clear()

	_sync_panel_proxies()

	if not is_equal_approx(prev_route, _route_vis_t) and _route_panel_proxy != null and _route_panel_proxy.visible:
		_route_panel_proxy.queue_redraw()
	if not is_equal_approx(prev_ear, _earshot_vis_t) and _earshot_panel_proxy != null and _earshot_panel_proxy.visible:
		_earshot_panel_proxy.queue_redraw()
	if not is_equal_approx(prev_inv, _invite_vis_t) or not is_equal_approx(prev_cd, _photo_cd_vis_t):
		queue_redraw()

	if (
		absf(_route_vis_t - route_tgt) <= 0.001
		and absf(_earshot_vis_t - ear_tgt) <= 0.001
		and absf(_invite_vis_t - inv_tgt) <= 0.001
		and absf(_photo_cd_vis_t - cd_tgt) <= 0.001
	):
		_route_vis_t = route_tgt
		_earshot_vis_t = ear_tgt
		_invite_vis_t = inv_tgt
		_photo_cd_vis_t = cd_tgt
		if not _route_panel_open:
			_route_panel_rect = Rect2()
			_route_channel_rects.clear()
			_route_btn_copy_in_panel = Rect2()
		if not _earshot_expanded:
			_earshot_panel_rect = Rect2()
			_earshot_row_rects.clear()
		_sync_panel_proxies()
		_queue_panel_proxies_redraw()
		queue_redraw()
		set_process(false)


func _on_resized() -> void:
	_layout_sig = ""
	if visible:
		_compute_layout()
		_sync_panel_proxies()
		_queue_all_redraw()


func set_harbor_active(active: bool) -> void:
	harbor_active = active
	if not active:
		_route_panel_open = false
		_earshot_expanded = false
		_route_vis_t = 0.0
		_earshot_vis_t = 0.0
		_invite_vis_t = 0.0
		_photo_cd_vis_t = 0.0
		_route_panel_rect = Rect2()
		_route_channel_rects.clear()
		_route_btn_copy_in_panel = Rect2()
		_earshot_panel_rect = Rect2()
		_earshot_row_rects.clear()
		set_process(false)
		_hide_panel_proxies()
		_pending_focus_chat = false
		_chat_expanded = false
		on_photo_stage = false
		polaroid_reveal_active = false
		photo_cue_cooldown_sec = 0.0
		photo_cd_active = false
		active_tabletop_label = ""
		pending_tabletop_invite.clear()
		_earshot_messages.clear()
		clear_chat_target()
		release_chat_focus()
	_sync_visibility()


func set_suppressed_by_ui(suppressed: bool) -> void:
	suppressed_by_ui = suppressed
	if suppressed:
		_route_vis_t = 0.0
		_earshot_vis_t = 0.0
		if not _pending_focus_chat:
			_chat_expanded = false
		set_process(false)
		_hide_panel_proxies()
		if not _pending_focus_chat:
			release_chat_focus()
	_sync_visibility()


func _sync_visibility() -> void:
	var want_vis := harbor_active and not suppressed_by_ui
	visible = want_vis
	if not want_vis:
		set_process(false)
		_hide_panel_proxies()
		if _chat_input != null:
			_chat_input.visible = false
		if _passcode_input != null:
			_passcode_input.visible = false
		return
	if _pending_focus_chat:
		_chat_expanded = true
	_kick_panel_transition()
	_layout_sig = ""
	_compute_layout()
	_sync_panel_proxies()
	_queue_all_redraw()
	if _pending_focus_chat:
		_pending_focus_chat = false
		if _chat_input != null and _chat_input.visible:
			_chat_input.grab_focus()


func update_route_status(p_state: String, p_label: String, p_is_private: bool, p_channel_id: int, p_passcode: String, p_total_count: int, p_room_cap: int = -1) -> void:
	status_mode = p_state
	display_label = p_label if not p_label.strip_edges().is_empty() else "单人漫步"
	is_private_room = p_is_private
	current_channel_id = p_channel_id
	current_passcode = p_passcode.strip_edges().to_upper()
	room_peer_count = maxi(1, p_total_count)
	if p_room_cap >= 2:
		room_cap = p_room_cap
	if get_route_pill_text().is_empty() and _route_panel_open:
		_route_panel_open = false
		if _passcode_input != null and _passcode_input.has_focus():
			_passcode_input.release_focus()
		_kick_panel_transition()
	_layout_sig = ""
	if visible:
		_compute_layout()
		_sync_panel_proxies()
		_queue_all_redraw()


func update_channels_list(channels: Array) -> void:
	channels_list.clear()
	for cv in channels:
		if cv is Dictionary:
			channels_list.append((cv as Dictionary).duplicate(true))
	_layout_sig = ""
	if visible and _route_panel_open:
		_compute_layout()
		_sync_panel_proxies()
		_queue_all_redraw()


func update_photo_stage_state(p_on_stage: bool, p_cooldown_sec: float = 0.0) -> void:
	var prev_cd_i := int(ceilf(photo_cue_cooldown_sec))
	var next_cd_i := int(ceilf(maxf(0.0, p_cooldown_sec)))
	var changed := (on_photo_stage != p_on_stage) or (prev_cd_i != next_cd_i)
	on_photo_stage = p_on_stage
	photo_cue_cooldown_sec = maxf(0.0, p_cooldown_sec)
	if changed and visible:
		_layout_sig = ""
		_compute_layout()
		_sync_panel_proxies()
		_queue_all_redraw()


func set_active_tabletop_label(label: String) -> void:
	var clean := label.strip_edges()
	if active_tabletop_label == clean:
		return
	active_tabletop_label = clean
	_layout_sig = ""
	if visible:
		_compute_layout()
		_sync_panel_proxies()
		_queue_all_redraw()


func set_pending_tabletop_invite(invite: Dictionary) -> void:
	var was_empty := pending_tabletop_invite.is_empty()
	pending_tabletop_invite = invite.duplicate(true)
	if pending_tabletop_invite.is_empty():
		_invite_vis_t = 0.0
	elif was_empty:
		_invite_vis_t = 1.0 if DisplayServer.get_name() == "headless" else 0.0
	_layout_sig = ""
	if visible:
		_compute_layout()
		_kick_panel_transition()
		_sync_panel_proxies()
		_queue_all_redraw()


func set_polaroid_reveal_active(active: bool) -> void:
	if polaroid_reveal_active == active:
		return
	polaroid_reveal_active = active
	_layout_sig = ""
	if visible:
		_compute_layout()
		_sync_panel_proxies()
		_queue_all_redraw()


func update_photo_countdown(p_active: bool, p_count_num: int = 3, p_from_name: String = "") -> void:
	var next_n := clampi(p_count_num, 1, 3)
	var clean_fn := p_from_name.strip_edges()
	var was_active := photo_cd_active
	var changed := (photo_cd_active != p_active) or (photo_cd_number != next_n) or (photo_cd_from_name != clean_fn)
	photo_cd_active = p_active
	photo_cd_number = next_n
	photo_cd_from_name = clean_fn
	if not p_active:
		_photo_cd_vis_t = 0.0
	elif not was_active:
		_photo_cd_vis_t = 1.0 if DisplayServer.get_name() == "headless" else 0.0
	if changed and visible:
		_layout_sig = ""
		_compute_layout()
		_kick_panel_transition()
		_sync_panel_proxies()
		_queue_all_redraw()


func set_chat_target(p_fp: String, p_name: String, focus_input: bool = true) -> void:
	target_fp = p_fp.strip_edges().to_lower()
	target_name = p_name.strip_edges()
	if focus_input:
		_chat_expanded = true
	_layout_sig = ""
	if visible:
		_compute_layout()
		_sync_panel_proxies()
		_queue_all_redraw()
		if focus_input and _chat_input != null and _chat_input.visible:
			_pending_focus_chat = false
			_chat_input.grab_focus()
		elif focus_input:
			_pending_focus_chat = true
	elif focus_input:
		# P2-2: Passport modal emits peer_say_to_requested BEFORE closing; defer grab_focus until overlay becomes visible!
		_pending_focus_chat = true


func clear_chat_target() -> void:
	target_fp = ""
	target_name = ""
	_layout_sig = ""
	if visible:
		_compute_layout()
		_sync_panel_proxies()
		_queue_all_redraw()


func append_earshot_message(msg: Dictionary, is_self: bool = false) -> void:
	var txt := String(msg.get("text", "")).strip_edges()
	if txt.is_empty():
		return
	var from_fp := String(msg.get("from_fp", "")).strip_edges().to_lower()
	var from_nm := String(msg.get("from_name", "我" if is_self else "旅人")).strip_edges()
	var mid := String(msg.get("msg_id", ""))
	if not mid.is_empty():
		for existing in _earshot_messages:
			if String(existing.get("msg_id", "")) == mid:
				return
	_earshot_messages.append({
		"msg_id": mid,
		"from_fp": from_fp,
		"from_name": from_nm,
		"text": txt,
		"is_self": is_self,
		"target_fp": String(msg.get("target_fp", "")),
	})
	while _earshot_messages.size() > MAX_EARSHOT_LOG:
		_earshot_messages.pop_front()
	if visible:
		_layout_sig = ""
		_compute_layout()
		_sync_panel_proxies()
		_queue_all_redraw()


func purge_blocked_fp(fp_id: String) -> void:
	var key := fp_id.strip_edges().to_lower()
	if key.is_empty():
		return
	var kept: Array[Dictionary] = []
	for m in _earshot_messages:
		if String(m.get("from_fp", "")).to_lower() != key:
			kept.append(m)
	_earshot_messages = kept
	if target_fp == key:
		clear_chat_target()
	if visible:
		_layout_sig = ""
		_compute_layout()
		_sync_panel_proxies()
		_queue_all_redraw()


func get_earshot_messages_copy() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for m in _earshot_messages:
		out.append(m.duplicate(true))
	return out


func is_chat_expanded() -> bool:
	return _chat_expanded


func set_chat_expanded(expanded: bool, grab_focus_now: bool = false) -> void:
	if not expanded:
		_simulated_focus_for_test = false
		if _chat_input != null and _chat_input.has_focus():
			_chat_input.release_focus()
	_chat_expanded = expanded
	_layout_sig = ""
	if visible:
		_compute_layout()
		_sync_panel_proxies()
		_queue_all_redraw()
		if expanded and grab_focus_now and _chat_input != null and _chat_input.visible:
			_pending_focus_chat = false
			_chat_input.grab_focus()
	elif expanded and grab_focus_now:
		_pending_focus_chat = true


func is_chat_input_focused() -> bool:
	if _simulated_focus_for_test:
		return true
	if not visible:
		return false
	if _chat_expanded and _chat_input != null and _chat_input.visible and _chat_input.has_focus():
		return true
	if _passcode_input != null and _passcode_input.visible and _passcode_input.has_focus():
		return true
	return false


func set_simulated_chat_focus_for_test(focused: bool) -> void:
	_simulated_focus_for_test = focused
	if focused:
		set_chat_expanded(true, true)
	else:
		release_chat_focus()


func release_chat_focus() -> void:
	_simulated_focus_for_test = false
	if _chat_input != null and _chat_input.has_focus():
		_chat_input.release_focus()
	if _passcode_input != null and _passcode_input.has_focus():
		_passcode_input.release_focus()
	if _chat_expanded:
		_chat_expanded = false
		_layout_sig = ""
		if visible:
			_compute_layout()
			_sync_panel_proxies()
			_queue_all_redraw()


func set_route_panel_open(open_now: bool) -> void:
	if open_now and get_route_pill_text().is_empty():
		open_now = false
	_route_panel_open = open_now
	if open_now:
		channels_refresh_requested.emit()
	elif _passcode_input != null and _passcode_input.has_focus():
		_passcode_input.release_focus()
	_kick_panel_transition()
	_layout_sig = ""
	if visible:
		_compute_layout()
		_sync_panel_proxies()
		_queue_all_redraw()


func set_earshot_expanded(expanded: bool) -> void:
	_earshot_expanded = expanded
	_kick_panel_transition()
	_layout_sig = ""
	if visible:
		_compute_layout()
		_sync_panel_proxies()
		_queue_all_redraw()


func _on_chat_text_changed(new_text: String) -> void:
	if not new_text.strip_edges().is_empty():
		player_typing_started.emit()


func _on_chat_text_submitted(_raw_text: String) -> void:
	submit_current_chat()


func submit_current_chat() -> void:
	if _chat_input == null:
		set_chat_expanded(false)
		return
	var txt := _chat_input.text.strip_edges()
	_chat_input.text = ""
	if not txt.is_empty():
		var tgt := target_fp
		say_submitted.emit(txt, tgt)
		ValleyPocketUiThemeScript.play_sfx("confirm", self)
	set_chat_expanded(false)


func _submit_passcode_input() -> void:
	if _passcode_input == null:
		return
	var clean := _sanitize_passcode(_passcode_input.text)
	if clean.length() < 3:
		ValleyPocketUiThemeScript.play_sfx("deny", self)
		return
	_passcode_input.text = clean
	_route_panel_open = false
	_passcode_input.release_focus()
	_kick_panel_transition()
	_layout_sig = ""
	_compute_layout()
	_sync_panel_proxies()
	_queue_all_redraw()
	passcode_switch_requested.emit(clean)


static func _sanitize_passcode(raw: String) -> String:
	var up := raw.strip_edges().to_upper()
	var out := ""
	for i in range(up.length()):
		var c := up.unicode_at(i)
		var ok_ch := (c >= 65 and c <= 90) or (c >= 48 and c <= 57) or c == 95 or c == 45
		if ok_ch:
			out += up.substr(i, 1)
			if out.length() >= 12:
				break
	return out


func _trigger_copy_passcode() -> void:
	if current_passcode.is_empty():
		return
	DisplayServer.clipboard_set(current_passcode)
	if OS.has_feature("web"):
		var code_js := JSON.stringify(current_passcode)
		JavaScriptBridge.eval("""
			(function(txt){
				try {
					if (navigator.clipboard && typeof navigator.clipboard.writeText === 'function') {
						navigator.clipboard.writeText(txt).catch(function(){});
					}
				} catch (_e) {}
			})(%s);
		""" % code_js, true)
	copy_passcode_requested.emit(current_passcode)
	ValleyPocketUiThemeScript.play_sfx("confirm", self)


func get_route_pill_text() -> String:
	if home_visit != null and home_visit.mode != "":
		if home_visit.mode == "HOST_HOME" and not home_visit.upload_label.is_empty():
			var action := "关岛" if home_visit.ready else "取消"
			return "%s · %s" % [action, home_visit.upload_label]
		var verb := "关岛" if home_visit.mode == "HOST_HOME" else "返航"
		return "%s · %d人 · %s" % [current_passcode if status_mode == "connected" else "连接中", room_peer_count, verb]
	if status_mode == "connected":
		return "海港 · %s · %d人" % [display_label, room_peer_count]
	if status_mode == "reconnecting":
		return "海港 · 重连中"
	if status_mode in ["matching", "connecting", "handshaking"]:
		return "海港 · 连接中"
	return ""


func hit_test_point(pt: Vector2) -> bool:
	if not visible:
		return false
	_compute_layout()
	if _route_pill_rect.has_area() and _route_pill_rect.has_point(pt):
		return true
	if _chat_expanded and _chat_bar_rect.has_area() and _chat_bar_rect.has_point(pt):
		return true
	if not _chat_expanded and _chat_trigger_rect.has_area() and _chat_trigger_rect.has_point(pt):
		return true
	if not _chat_expanded and _log_toggle_visible and _log_toggle_rect.has_area() and _log_toggle_rect.has_point(pt):
		return true
	if _copy_code_rect.has_area() and _copy_code_rect.has_point(pt):
		return true
	if _photo_cue_btn_rect.has_area() and _photo_cue_btn_rect.has_point(pt):
		return true
	if _photo_cd_pill_rect.has_area() and _photo_cd_pill_rect.has_point(pt):
		return true
	if _tabletop_reopen_rect.has_area() and _tabletop_reopen_rect.has_point(pt):
		return true
	if _tabletop_invite_rect.has_area() and _tabletop_invite_rect.has_point(pt):
		return true
	if _route_panel_open and _route_panel_rect.has_point(pt):
		return true
	if _earshot_expanded and _earshot_panel_rect.has_point(pt):
		return true
	return false


func get_obstacle_rects() -> Array[Rect2]:
	var out: Array[Rect2] = []
	if not visible:
		return out
	_compute_layout()
	if _route_pill_rect.has_area():
		out.append(_route_pill_rect)
	if _copy_code_rect.has_area():
		out.append(_copy_code_rect)
	if _photo_cue_btn_rect.has_area():
		out.append(_photo_cue_btn_rect)
	if _photo_cd_pill_rect.has_area():
		out.append(_photo_cd_pill_rect)
	if _tabletop_reopen_rect.has_area():
		out.append(_tabletop_reopen_rect)
	if _tabletop_invite_rect.has_area():
		out.append(_tabletop_invite_rect)
	if _route_panel_open and _route_panel_rect.has_area():
		out.append(_route_panel_rect)
	if _chat_expanded and _chat_bar_rect.has_area():
		out.append(_chat_bar_rect)
	elif not _chat_expanded:
		if _chat_trigger_rect.has_area():
			out.append(_chat_trigger_rect)
		if _log_toggle_visible and _log_toggle_rect.has_area():
			out.append(_log_toggle_rect)
	if _earshot_expanded and _earshot_panel_rect.has_area():
		out.append(_earshot_panel_rect)
	return out


func _collect_hud_obstacles() -> Array[Rect2]:
	var out: Array[Rect2] = []
	if hud_ref != null and is_instance_valid(hud_ref) and hud_ref.visible and hud_ref.has_method("get_obstacle_rects"):
		var raw: Array = hud_ref.call("get_obstacle_rects") as Array
		for rv in raw:
			if rv is Rect2 and (rv as Rect2).has_area():
				out.append(rv as Rect2)
	return out


func _collect_hit_rects() -> Dictionary:
	var h: Dictionary = {}
	if _route_pill_rect.has_area():
		h["route_pill"] = _route_pill_rect
	if _chat_expanded:
		if _send_btn_rect.has_area():
			h["send_btn"] = _send_btn_rect
		if _log_toggle_rect.has_area():
			h["log_toggle"] = _log_toggle_rect
		if _target_chip_rect.has_area():
			h["target_chip"] = _target_chip_rect
	else:
		if _chat_trigger_rect.has_area():
			h["chat_trigger"] = _chat_trigger_rect
		if _log_toggle_visible and _log_toggle_rect.has_area():
			h["log_toggle"] = _log_toggle_rect
	if _copy_code_rect.has_area():
		h["copy_top"] = _copy_code_rect
	if _photo_cue_btn_rect.has_area():
		h["photo_cue"] = _photo_cue_btn_rect
	if _tabletop_reopen_rect.has_area():
		h["tabletop_reopen"] = _tabletop_reopen_rect
	if _tabletop_inv_join_rect.has_area():
		h["tt_inv_join"] = _tabletop_inv_join_rect
	if _tabletop_inv_spec_rect.has_area():
		h["tt_inv_spec"] = _tabletop_inv_spec_rect
	if _tabletop_inv_dismiss_rect.has_area():
		h["tt_inv_dismiss"] = _tabletop_inv_dismiss_rect
	if _route_panel_open:
		h["join_code"] = _route_btn_join_code
		h["auto_route"] = _route_btn_auto
		h["refresh_ch"] = _route_btn_refresh
		if _route_btn_copy_in_panel.has_area():
			h["copy_panel"] = _route_btn_copy_in_panel
		for i in range(_route_channel_rects.size()):
			h["ch_%d" % i] = _route_channel_rects[i]["rect"] as Rect2
	return h


func _can_hotkey_open_chat() -> bool:
	if not visible or _chat_expanded or _route_panel_open:
		return false
	if hud_ref != null and is_instance_valid(hud_ref):
		if hud_ref.get("modal_blocking") == true or hud_ref.get("dialogue_open") == true:
			return false
	var par := get_parent()
	if par != null:
		for child in par.get_children():
			if child != self and child is Control and (child as Control).visible and child.get("is_open") == true:
				return false
	var vp := get_viewport()
	var fc := vp.gui_get_focus_owner() if vp != null else null
	if fc is LineEdit or fc is TextEdit:
		return false
	var tree_v := get_tree()
	if tree_v != null and tree_v.root != null and tree_v.root != vp:
		var rfc := tree_v.root.gui_get_focus_owner()
		if rfc is LineEdit or rfc is TextEdit:
			return false
	return true


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _kstate.update(self, mm, _collect_hit_rects()):
			_queue_panel_proxies_redraw()
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		var mp := mb.position
		if _kstate.update(self, mb, _collect_hit_rects()):
			_queue_panel_proxies_redraw()
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			if _handle_left_click(mp):
				var vp := get_viewport()
				if vp != null:
					vp.set_input_as_handled()
		elif mb.button_index in [MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_WHEEL_LEFT, MOUSE_BUTTON_WHEEL_RIGHT]:
			if hit_test_point(mp):
				var vp_w := get_viewport()
				if vp_w != null:
					vp_w.set_input_as_handled()
		return
	if event is InputEventKey:
		var ke := event as InputEventKey
		if ke.pressed and not ke.echo and ke.keycode == KEY_ESCAPE:
			if _chat_expanded or is_chat_input_focused():
				release_chat_focus()
				var vp_e := get_viewport()
				if vp_e != null:
					vp_e.set_input_as_handled()
			elif _route_panel_open:
				set_route_panel_open(false)
				var vp_r := get_viewport()
				if vp_r != null:
					vp_r.set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if not visible or not (event is InputEventKey):
		return
	var ke := event as InputEventKey
	if not ke.pressed or ke.echo or not (ke.keycode in [KEY_ENTER, KEY_KP_ENTER]):
		return
	if _can_hotkey_open_chat():
		ValleyPocketUiThemeScript.play_sfx("select", self)
		set_chat_expanded(true, true)
		var vp := get_viewport()
		if vp != null:
			vp.set_input_as_handled()
	elif _chat_expanded and not _route_panel_open:
		submit_current_chat()
		var vp2 := get_viewport()
		if vp2 != null:
			vp2.set_input_as_handled()


func _handle_left_click(mp: Vector2) -> bool:
	_compute_layout()
	if home_visit != null and home_visit.mode != "" and _route_pill_rect.has_area() and _route_pill_rect.has_point(mp):
		if home_visit.mode == "HOST_HOME" and not home_visit.ready:
			home_visit.finish("已取消开门")
		else:
			home_visit.finish()
		return true
	# Clicking outside inputs releases focus cleanly
	var in_chat_le := _chat_expanded and _chat_input != null and _chat_input.visible and Rect2(_chat_input.position, _chat_input.size).has_point(mp)
	var in_code_le := _passcode_input != null and _passcode_input.visible and Rect2(_passcode_input.position, _passcode_input.size).has_point(mp)
	if in_chat_le or in_code_le:
		return false # Let LineEdit receive focus & caret click natively!

	if _copy_code_rect.has_area() and _copy_code_rect.has_point(mp):
		_trigger_copy_passcode()
		return true
	if _photo_cue_btn_rect.has_area() and _photo_cue_btn_rect.has_point(mp):
		if photo_cue_cooldown_sec <= 0.05 and not photo_cd_active:
			ValleyPocketUiThemeScript.play_sfx("confirm", self)
			photo_cue_requested.emit()
		else:
			ValleyPocketUiThemeScript.play_sfx("deny", self)
		return true
	if _tabletop_reopen_rect.has_area() and _tabletop_reopen_rect.has_point(mp):
		ValleyPocketUiThemeScript.play_sfx("confirm", self)
		tabletop_reopen_requested.emit()
		return true
	if _tabletop_invite_rect.has_area() and _tabletop_invite_rect.has_point(mp):
		var inv_tid := String(pending_tabletop_invite.get("table_id", ""))
		if _tabletop_inv_join_rect.has_point(mp):
			pending_tabletop_invite.clear()
			_layout_sig = ""
			_compute_layout()
			_queue_all_redraw()
			tabletop_invite_response_requested.emit(inv_tid, true, "player")
		elif _tabletop_inv_spec_rect.has_point(mp):
			pending_tabletop_invite.clear()
			_layout_sig = ""
			_compute_layout()
			_queue_all_redraw()
			tabletop_invite_response_requested.emit(inv_tid, true, "spectator")
		elif _tabletop_inv_dismiss_rect.has_point(mp):
			pending_tabletop_invite.clear()
			_layout_sig = ""
			_compute_layout()
			_queue_all_redraw()
			tabletop_invite_response_requested.emit(inv_tid, false, "")
		return true
	if _route_pill_rect.has_area() and _route_pill_rect.has_point(mp):
		ValleyPocketUiThemeScript.play_sfx("tab", self)
		set_route_panel_open(not _route_panel_open)
		return true
	if _route_panel_open and _route_panel_rect.has_point(mp):
		if _route_btn_refresh.has_point(mp):
			ValleyPocketUiThemeScript.play_sfx("press", self)
			channels_refresh_requested.emit()
			return true
		if _route_btn_copy_in_panel.has_area() and _route_btn_copy_in_panel.has_point(mp):
			_trigger_copy_passcode()
			return true
		if _route_btn_join_code.has_point(mp):
			_submit_passcode_input()
			return true
		if _route_btn_auto.has_point(mp):
			ValleyPocketUiThemeScript.play_sfx("confirm", self)
			set_route_panel_open(false)
			auto_route_requested.emit()
			return true
		for ch_entry in _route_channel_rects:
			var r: Rect2 = ch_entry["rect"] as Rect2
			if r.has_point(mp):
				var ch_id := int(ch_entry.get("channel_id", 1))
				ValleyPocketUiThemeScript.play_sfx("confirm", self)
				set_route_panel_open(false)
				channel_switch_requested.emit(ch_id)
				return true
		return true
	if not _chat_expanded and _chat_trigger_rect.has_area() and _chat_trigger_rect.has_point(mp):
		ValleyPocketUiThemeScript.play_sfx("select", self)
		set_chat_expanded(true, true)
		return true
	if _chat_expanded and _target_chip_rect.has_area() and _target_chip_rect.has_point(mp):
		ValleyPocketUiThemeScript.play_sfx("close", self)
		clear_chat_target()
		return true
	if _chat_expanded and _send_btn_rect.has_area() and _send_btn_rect.has_point(mp):
		submit_current_chat()
		return true
	if _log_toggle_visible and _log_toggle_rect.has_area() and _log_toggle_rect.has_point(mp):
		ValleyPocketUiThemeScript.play_sfx("tab", self)
		set_earshot_expanded(not _earshot_expanded)
		return true
	if _earshot_expanded and _earshot_panel_rect.has_point(mp):
		for row_d in _earshot_row_rects:
			var rr: Rect2 = row_d["rect"] as Rect2
			if rr.has_point(mp):
				var fp := String(row_d.get("from_fp", ""))
				var nm := String(row_d.get("from_name", ""))
				if not fp.is_empty() and not bool(row_d.get("is_self", false)):
					set_chat_target(fp, nm, true)
					ValleyPocketUiThemeScript.play_sfx("select", self)
				return true
		return true
	if _chat_expanded and _chat_bar_rect.has_area() and _chat_bar_rect.has_point(mp):
		return true
	if _route_panel_open:
		set_route_panel_open(false)
	if _chat_expanded or is_chat_input_focused():
		release_chat_focus()
	return false


func _compute_layout() -> void:
	var vs := size
	if vs.x < 64.0 or vs.y < 64.0:
		return
	var hud_obs := _collect_hud_obstacles()
	var is_compact := (vs.x <= 760.0 or vs.y <= 480.0)
	var m := M.SP_8 if is_compact else M.SP_16

	# --- 1. Top Route / Passcode Pill (hidden in offline solo Harbor stroll; shown when online/connecting or during home_visit) ---
	var pill_h := 24.0 if is_compact else 28.0
	var pill_txt := get_route_pill_text()
	var top_strip_y1 := m + pill_h + 10.0
	var left_block_end := m
	var right_block_start := vs.x - m
	for ob in hud_obs:
		if ob.position.y < top_strip_y1 and ob.end.y > 0.0:
			if ob.get_center().x < vs.x * 0.62:
				left_block_end = maxf(left_block_end, ob.end.x + 8.0)
			else:
				right_block_start = minf(right_block_start, ob.position.x - 8.0)

	if pill_txt.is_empty():
		_route_pill_rect = Rect2()
		_copy_code_rect = Rect2()
		if _route_panel_open:
			_route_panel_open = false
			_route_vis_t = 0.0
	else:
		var txt_w := M.measure_text_px(pill_txt, 12)
		var show_top_copy := is_private_room and not current_passcode.is_empty() and status_mode == "connected"
		var copy_w := (62.0 if is_compact else 66.0) if show_top_copy else 0.0
		var copy_gap := 4.0 if show_top_copy else 0.0
		var pill_w := clampf(txt_w + 30.0, 124.0, minf(260.0, vs.x - m * 2.0 - copy_w - copy_gap))
		var total_top_w := pill_w + copy_gap + copy_w

		var top_y := m
		var avail_top_w := right_block_start - left_block_end
		var top_x := roundf((vs.x - total_top_w) * 0.5)
		if avail_top_w >= total_top_w:
			top_x = roundf(clampf(top_x, left_block_end, right_block_start - total_top_w))
		else:
			# Extreme narrow fallback with stamina visible: shrink pill slightly or step cleanly below top bar!
			var shrunk_pill_w := avail_top_w - copy_gap - copy_w
			if shrunk_pill_w >= 112.0:
				pill_w = floorf(shrunk_pill_w)
				total_top_w = pill_w + copy_gap + copy_w
				top_x = roundf(left_block_end)
			else:
				var max_top_bot := m + pill_h
				for ob2 in hud_obs:
					if ob2.position.y < top_strip_y1 + 20.0:
						max_top_bot = maxf(max_top_bot, ob2.end.y)
				top_y = roundf(max_top_bot + 6.0)
				top_x = roundf(clampf((vs.x - total_top_w) * 0.5, m, maxf(m, vs.x - m - total_top_w)))

		_route_pill_rect = Rect2(top_x, top_y, pill_w, pill_h)
		if show_top_copy:
			_copy_code_rect = Rect2(_route_pill_rect.end.x + copy_gap, top_y, copy_w, pill_h)
		else:
			_copy_code_rect = Rect2()

	# --- 1b. Harbor Group Photo "3-2-1 合影" Button & Top-Center 3-2-1 Countdown Capsule ---
	# Always anchored to the screen top-center axis (directly beneath a top-center HUD status pill if active),
	# NEVER following a right-shifted route pill over the east Harbor Clock Tower, and tucked away during
	# developing Polaroid reveal or active countdown!
	var top_blockers: Array[Rect2] = []
	if _route_pill_rect.has_area():
		top_blockers.append(_route_pill_rect)
	if _copy_code_rect.has_area():
		top_blockers.append(_copy_code_rect)
	for ob_top in hud_obs:
		if ob_top.position.y < vs.y * 0.45:
			top_blockers.append(ob_top)
	if photo_cd_active:
		var cd_w := minf(vs.x - m * 2.0, 174.0 if is_compact else 212.0)
		var cd_h := 28.0 if is_compact else 32.0
		var cd_x := roundf(clampf((vs.x - cd_w) * 0.5, m, maxf(m, vs.x - m - cd_w)))
		var cd_y := roundf(m)
		for _cd_pass in range(4):
			var cd_cand := Rect2(cd_x, cd_y, cd_w, cd_h)
			var cd_pushed := false
			for blk_cd in top_blockers:
				if blk_cd.has_area() and cd_cand.intersects(blk_cd.grow(2.0)):
					cd_y = maxf(cd_y, roundf(blk_cd.end.y + 6.0))
					cd_pushed = true
			if not cd_pushed:
				break
		_photo_cd_pill_rect = Rect2(cd_x, cd_y, cd_w, cd_h)
		_photo_cue_btn_rect = Rect2()
	elif on_photo_stage and not _route_panel_open and not polaroid_reveal_active:
		var pc_w := 96.0 if is_compact else 110.0
		var pc_h := 24.0 if is_compact else 26.0
		var pc_x := roundf(clampf((vs.x - pc_w) * 0.5, m, maxf(m, vs.x - m - pc_w)))
		var pc_y := roundf(m)
		for _pc_pass in range(4):
			var pc_cand := Rect2(pc_x, pc_y, pc_w, pc_h)
			var pc_pushed := false
			for blk_pc in top_blockers:
				if blk_pc.has_area() and pc_cand.intersects(blk_pc.grow(2.0)):
					pc_y = maxf(pc_y, roundf(blk_pc.end.y + 6.0))
					pc_pushed = true
			if not pc_pushed:
				break
		_photo_cue_btn_rect = Rect2(pc_x, pc_y, pc_w, pc_h)
		_photo_cd_pill_rect = Rect2()
	else:
		_photo_cue_btn_rect = Rect2()
		_photo_cd_pill_rect = Rect2()

	# --- 1c. Active Tabletop Return Capsule & Incoming Tabletop Invite Quick Bar ---
	if _photo_cue_btn_rect.has_area():
		top_blockers.append(_photo_cue_btn_rect)
	if _photo_cd_pill_rect.has_area():
		top_blockers.append(_photo_cd_pill_rect)
	if not active_tabletop_label.is_empty() and not _route_panel_open and not polaroid_reveal_active:
		var t_lbl := "回桌 · " + active_tabletop_label
		var tw_r := clampf(M.measure_text_px(t_lbl, 12) + 22.0, 96.0, minf(200.0, vs.x - m * 2.0))
		var th_r := 24.0
		var tx_r := roundf(clampf((vs.x - tw_r) * 0.5, m, maxf(m, vs.x - m - tw_r)))
		var ty_r := roundf(m)
		for _tp_i in range(4):
			var cand_t := Rect2(tx_r, ty_r, tw_r, th_r)
			var pushed_t := false
			for blk_t in top_blockers:
				if blk_t.has_area() and cand_t.intersects(blk_t.grow(2.0)):
					ty_r = maxf(ty_r, roundf(blk_t.end.y + 6.0))
					pushed_t = true
			if not pushed_t:
				break
		_tabletop_reopen_rect = Rect2(tx_r, ty_r, tw_r, th_r)
		top_blockers.append(_tabletop_reopen_rect)
	else:
		_tabletop_reopen_rect = Rect2()

	if not pending_tabletop_invite.is_empty() and not _route_panel_open and not polaroid_reveal_active:
		var iw := minf(vs.x - m * 2.0, 290.0 if is_compact else 348.0)
		var ih := 26.0
		var ix := roundf(clampf((vs.x - iw) * 0.5, m, maxf(m, vs.x - m - iw)))
		var iy := roundf(m)
		for _ip_i in range(4):
			var cand_i := Rect2(ix, iy, iw, ih)
			var pushed_i := false
			for blk_i in top_blockers:
				if blk_i.has_area() and cand_i.intersects(blk_i.grow(2.0)):
					iy = maxf(iy, roundf(blk_i.end.y + 6.0))
					pushed_i = true
			if not pushed_i:
				break
		_tabletop_invite_rect = Rect2(ix, iy, iw, ih)
		var bx_end := _tabletop_invite_rect.end.x - 4.0
		_tabletop_inv_dismiss_rect = Rect2(bx_end - 36.0, iy + 3.0, 36.0, ih - 6.0)
		_tabletop_inv_spec_rect = Rect2(_tabletop_inv_dismiss_rect.position.x - 40.0, iy + 3.0, 36.0, ih - 6.0)
		_tabletop_inv_join_rect = Rect2(_tabletop_inv_spec_rect.position.x - 40.0, iy + 3.0, 36.0, ih - 6.0)
	else:
		_tabletop_invite_rect = Rect2()
		_tabletop_inv_join_rect = Rect2()
		_tabletop_inv_spec_rect = Rect2()
		_tabletop_inv_dismiss_rect = Rect2()

	# --- 2. Bottom Spatial Chat Control (collapsed compact [发言] button by default; expands on click/Enter) ---
	var bar_h := (26.0 if is_compact else 28.0) if not _chat_expanded else (28.0 if is_compact else 32.0)
	var bar_y := roundf(vs.y - m - bar_h)
	var bot_safe_l := m
	var bot_safe_r := vs.x - m
	if hud_obs.is_empty():
		var est_clk_w := 148.0 if is_compact else 222.0
		var est_r_w := 124.0 if is_compact else 176.0
		bot_safe_l = m + est_clk_w + 8.0
		bot_safe_r = vs.x - m - est_r_w - 8.0
	else:
		for ob3 in hud_obs:
			if ob3.end.y > bar_y - 12.0 and ob3.position.y < vs.y:
				if ob3.get_center().x < vs.x * 0.48:
					bot_safe_l = maxf(bot_safe_l, ob3.end.x + 8.0)
				else:
					bot_safe_r = minf(bot_safe_r, ob3.position.x - 8.0)

	var raw_corridor_w := bot_safe_r - bot_safe_l
	var top_ceil_y := (_route_pill_rect.end.y + 8.0) if _route_pill_rect.has_area() else m
	var toggle_w := 60.0 if is_compact else 68.0
	var bottom_anchor_top := bar_y
	var ear_corridor_l := bot_safe_l
	var ear_corridor_r := bot_safe_r

	if _chat_expanded:
		_chat_trigger_rect = Rect2()
		_log_toggle_visible = true
		var desired_bar_w := 0.0
		var bar_x := 0.0
		if raw_corridor_w < 164.0:
			var lift_bot := bar_y - 6.0
			for ob3b in hud_obs:
				if ob3b.end.y > bar_y - 12.0 and ob3b.position.y < vs.y:
					lift_bot = minf(lift_bot, ob3b.position.y - 6.0)
			if hud_obs.is_empty():
				lift_bot = vs.y - m - 38.0
			bar_y = roundf(maxf(top_ceil_y, lift_bot - bar_h))
			desired_bar_w = minf(vs.x - m * 2.0, 336.0 if is_compact else 460.0)
			bar_x = roundf((vs.x - desired_bar_w) * 0.5)
		else:
			desired_bar_w = minf(raw_corridor_w, 336.0 if is_compact else 460.0)
			bar_x = roundf(bot_safe_l + maxf(0.0, (raw_corridor_w - desired_bar_w) * 0.42))
			bar_x = clampf(bar_x, bot_safe_l, maxf(bot_safe_l, bot_safe_r - desired_bar_w))
		_chat_bar_rect = Rect2(bar_x, bar_y, desired_bar_w, bar_h)
		bottom_anchor_top = _chat_bar_rect.position.y
		ear_corridor_l = _chat_bar_rect.position.x
		ear_corridor_r = _chat_bar_rect.end.x

		var pad_in := 4.0
		var inner_y := _chat_bar_rect.position.y + pad_in
		var inner_h := _chat_bar_rect.size.y - pad_in * 2.0
		var send_w := 40.0 if is_compact else 48.0
		_log_toggle_rect = Rect2(_chat_bar_rect.end.x - pad_in - toggle_w, inner_y, toggle_w, inner_h)
		_send_btn_rect = Rect2(_log_toggle_rect.position.x - 4.0 - send_w, inner_y, send_w, inner_h)

		var cur_lx := _chat_bar_rect.position.x + pad_in
		if not target_fp.is_empty():
			var raw_tn := target_name if not target_name.is_empty() else "旅人"
			var affix_w := M.measure_text_px("对  ×", 12)
			var max_name_w := maxf(16.0, 96.0 - 10.0 - affix_w)
			_target_chip_label = "对 %s ×" % M.fit_text_px(raw_tn, max_name_w, 12)
			var chip_w := roundf(clampf(M.measure_text_px(_target_chip_label, 12) + 10.0, 48.0, 96.0))
			if M.measure_text_px(_target_chip_label, 12) > chip_w - 6.0:
				_target_chip_label = "对 %s ×" % M.fit_text_px(raw_tn, maxf(10.0, chip_w - 8.0 - affix_w), 12)
			_target_chip_rect = Rect2(cur_lx, inner_y, chip_w, inner_h)
			cur_lx = _target_chip_rect.end.x + 4.0
		else:
			_target_chip_label = ""
			_target_chip_rect = Rect2()

		var input_w := maxf(64.0, _send_btn_rect.position.x - 4.0 - cur_lx)
		if _chat_input != null:
			_chat_input.visible = visible
			_chat_input.position = Vector2(roundf(cur_lx), roundf(inner_y))
			_chat_input.size = Vector2(roundf(input_w), roundf(inner_h))
	else:
		_chat_bar_rect = Rect2()
		_send_btn_rect = Rect2()
		_target_chip_rect = Rect2()
		_target_chip_label = ""
		if _chat_input != null:
			_chat_input.visible = false
		_log_toggle_visible = (not _earshot_messages.is_empty()) or _earshot_expanded
		var trig_w := 64.0 if is_compact else 68.0
		var cluster_w := trig_w + (4.0 + toggle_w if _log_toggle_visible else 0.0)
		var trig_x := 0.0
		if raw_corridor_w < cluster_w + 8.0:
			var lift_bot_c := bar_y - 6.0
			for ob3c in hud_obs:
				if ob3c.end.y > bar_y - 12.0 and ob3c.position.y < vs.y:
					lift_bot_c = minf(lift_bot_c, ob3c.position.y - 6.0)
			if hud_obs.is_empty():
				lift_bot_c = vs.y - m - 38.0
			bar_y = roundf(maxf(top_ceil_y, lift_bot_c - bar_h))
			trig_x = roundf(clampf((vs.x - cluster_w) * 0.5, m, maxf(m, vs.x - m - cluster_w)))
			var ear_w_lifted := minf(vs.x - m * 2.0, 336.0 if is_compact else 460.0)
			ear_corridor_l = roundf((vs.x - ear_w_lifted) * 0.5)
			ear_corridor_r = ear_corridor_l + ear_w_lifted
		else:
			trig_x = roundf(bot_safe_l + maxf(0.0, (raw_corridor_w - cluster_w) * 0.42))
			trig_x = clampf(trig_x, bot_safe_l, maxf(bot_safe_l, bot_safe_r - cluster_w))
			var ear_w_corr := minf(raw_corridor_w, 336.0 if is_compact else 460.0)
			ear_corridor_l = roundf(clampf(bot_safe_l + maxf(0.0, (raw_corridor_w - ear_w_corr) * 0.42), bot_safe_l, maxf(bot_safe_l, bot_safe_r - ear_w_corr)))
			ear_corridor_r = ear_corridor_l + ear_w_corr
		_chat_trigger_rect = Rect2(trig_x, bar_y, trig_w, bar_h)
		_log_toggle_rect = Rect2(_chat_trigger_rect.end.x + 4.0, bar_y, toggle_w, bar_h)
		bottom_anchor_top = _chat_trigger_rect.position.y

	# --- 3. Collapsible Earshot Log Drawer (strictly within bottom safe horizontal corridor, lifting clear of any bottom-center HUD pills!) ---
	if _earshot_expanded:
		_earshot_row_rects.clear()
		var ear_l := ear_corridor_l
		var ear_r := ear_corridor_r
		var ear_top_lim := top_ceil_y
		if _photo_cue_btn_rect.has_area():
			ear_top_lim = maxf(ear_top_lim, _photo_cue_btn_rect.end.y + 6.0)
		if _photo_cd_pill_rect.has_area():
			ear_top_lim = maxf(ear_top_lim, _photo_cd_pill_rect.end.y + 6.0)
		var ear_bot_lim := bottom_anchor_top - 6.0
		for ob4 in hud_obs:
			if ob4.end.x > ear_l - 2.0 and ob4.position.x < ear_r + 2.0 and ob4.position.y < bottom_anchor_top:
				if ob4.get_center().y >= vs.y * 0.5:
					ear_bot_lim = minf(ear_bot_lim, ob4.position.y - 6.0)
				else:
					ear_top_lim = maxf(ear_top_lim, ob4.end.y + 6.0)
		var avail_ear_h := maxf(24.0, ear_bot_lim - ear_top_lim)
		var max_ear_h := minf(118.0 if is_compact else 148.0, avail_ear_h)
		var row_h := 18.0
		var show_rows := clampi(maxi(1, _earshot_messages.size()), 1, maxi(1, int(floorf((max_ear_h - 24.0) / row_h))))
		var ear_h := minf(max_ear_h, 24.0 + float(show_rows) * row_h)
		_earshot_panel_rect = Rect2(ear_l, roundf(ear_bot_lim - ear_h), ear_r - ear_l, ear_h)
		var start_idx := maxi(0, _earshot_messages.size() - show_rows)
		var ry := _earshot_panel_rect.position.y + 20.0
		for i in range(start_idx, _earshot_messages.size()):
			var em := _earshot_messages[i]
			_earshot_row_rects.append({
				"rect": Rect2(_earshot_panel_rect.position.x + 6.0, ry, _earshot_panel_rect.size.x - 12.0, row_h),
				"from_fp": String(em.get("from_fp", "")),
				"from_name": String(em.get("from_name", "")),
				"text": String(em.get("text", "")),
				"is_self": bool(em.get("is_self", false)),
			})
			ry += row_h
	elif _earshot_vis_t <= 0.01:
		_earshot_row_rects.clear()
		_earshot_panel_rect = Rect2()

	# --- 4. Inline Route Switcher Dropdown Card (below top pill or countdown capsule, safely bounded above chat bar & clear of HUD) ---
	if _route_panel_open:
		_route_channel_rects.clear()
		var rp_w := clampf(228.0 if is_compact else 264.0, 196.0, vs.x - m * 2.0)
		var rp_x := roundf(clampf(_route_pill_rect.get_center().x - rp_w * 0.5, m, maxf(m, vs.x - m - rp_w)))
		if right_block_start - left_block_end >= rp_w:
			rp_x = roundf(clampf(rp_x, left_block_end, right_block_start - rp_w))
		var rp_anchor_bot := maxf(_route_pill_rect.end.y, _photo_cd_pill_rect.end.y) if _photo_cd_pill_rect.has_area() else _route_pill_rect.end.y
		var rp_y := roundf(rp_anchor_bot + 6.0)
		for ob_rp in hud_obs:
			if ob_rp.position.y < vs.y * 0.45 and Rect2(rp_x, rp_y, rp_w, 40.0).intersects(ob_rp.grow(2.0)):
				rp_y = maxf(rp_y, roundf(ob_rp.end.y + 6.0))
		var ch_rows := _build_display_channels()
		var row_btn_h := 20.0 if (vs.y < 320.0) else 22.0
		var header_h := 20.0 if (vs.y < 320.0) else 22.0
		var code_row_h := 22.0 if (vs.y < 320.0) else 24.0
		var foot_row_h := 22.0 if (vs.y < 320.0) else 24.0
		var bot_lim := (_earshot_panel_rect.position.y - 6.0) if _earshot_expanded else (bottom_anchor_top - 6.0)
		var avail_rp_h := maxf(88.0, bot_lim - rp_y)
		var base_chrome_h := 8.0 + header_h + 6.0 + code_row_h + 6.0 + foot_row_h + 8.0
		var fit_rows := clampi(int(floorf((avail_rp_h - base_chrome_h) / (row_btn_h + 4.0))), 1, 3)
		var max_show_ch := mini(fit_rows, ch_rows.size())
		var rp_h := minf(avail_rp_h, base_chrome_h + float(max_show_ch) * (row_btn_h + 4.0))
		_route_panel_rect = Rect2(rp_x, rp_y, rp_w, rp_h)

		var rx := rp_x + 8.0
		var rw := rp_w - 16.0
		_route_btn_refresh = Rect2(rp_x + rp_w - 8.0 - 40.0, rp_y + 6.0, 40.0, 18.0)

		var cy := rp_y + 6.0 + header_h + 2.0
		for ci in range(max_show_ch):
			var ch_d := ch_rows[ci]
			_route_channel_rects.append({
				"rect": Rect2(rx, cy, rw, row_btn_h),
				"channel_id": int(ch_d.get("channel_id", ci + 1)),
				"display_label": String(ch_d.get("display_label", "公共 %d 线" % (ci + 1))),
				"count": int(ch_d.get("count", 0)),
				"cap": int(ch_d.get("cap", room_cap)),
			})
			cy += row_btn_h + 4.0

		cy += 4.0
		var join_w := 76.0 if is_compact else 86.0
		_route_btn_join_code = Rect2(rx + rw - join_w, cy, join_w, code_row_h)
		if _passcode_input != null:
			_passcode_base_pos = Vector2(roundf(rx), roundf(cy))
			var k_r := clampf(IsleMotionScript.ease_out_ui(_route_vis_t), 0.0, 1.0)
			var dy_r := 0.0 if IsleMotionScript.is_reduced_motion() else roundf((1.0 - k_r) * -6.0)
			_passcode_input.visible = visible
			_passcode_input.position = Vector2(_passcode_base_pos.x, roundf(_passcode_base_pos.y + dy_r))
			_passcode_input.size = Vector2(roundf(maxf(60.0, rw - join_w - 4.0)), roundf(code_row_h))
			_passcode_input.modulate = Color(1.0, 1.0, 1.0, k_r)

		cy += code_row_h + 6.0
		if is_private_room and not current_passcode.is_empty():
			var half_w := floorf((rw - 6.0) * 0.5)
			_route_btn_auto = Rect2(rx, cy, half_w, foot_row_h)
			_route_btn_copy_in_panel = Rect2(rx + half_w + 6.0, cy, rw - half_w - 6.0, foot_row_h)
		else:
			_route_btn_auto = Rect2(rx, cy, rw, foot_row_h)
			_route_btn_copy_in_panel = Rect2()
	else:
		if _route_vis_t <= 0.01:
			_route_channel_rects.clear()
			_route_panel_rect = Rect2()
			_route_btn_copy_in_panel = Rect2()
		if _passcode_input != null:
			_passcode_input.visible = false
			_passcode_input.modulate = Color(1.0, 1.0, 1.0, 1.0)


func _build_display_channels() -> Array[Dictionary]:
	if not channels_list.is_empty():
		return channels_list
	var cap_v := maxi(2, room_cap)
	return [
		{"channel_id": 1, "display_label": "公共 1 线", "count": room_peer_count if (current_channel_id == 1 and status_mode == "connected") else 0, "cap": cap_v},
		{"channel_id": 2, "display_label": "公共 2 线", "count": room_peer_count if (current_channel_id == 2 and status_mode == "connected") else 0, "cap": cap_v},
	]


func get_layout_audit() -> Array:
	## Self-audit across any viewport size: returns [] when 0 overflows & 0 overlaps with viewport or HUD chrome!
	_compute_layout()
	var violations: Array[String] = []
	var vp := Rect2(Vector2.ZERO, size)
	var my_rects: Array[Dictionary] = []
	if _route_pill_rect.has_area():
		my_rects.append({"name": "route_pill", "rect": _route_pill_rect})
	if _chat_expanded:
		my_rects.append({"name": "chat_bar", "rect": _chat_bar_rect})
	else:
		my_rects.append({"name": "chat_trigger", "rect": _chat_trigger_rect})
		if _log_toggle_visible and _log_toggle_rect.has_area():
			my_rects.append({"name": "log_toggle", "rect": _log_toggle_rect})
	if _copy_code_rect.has_area():
		my_rects.append({"name": "copy_code", "rect": _copy_code_rect})
	if _photo_cue_btn_rect.has_area():
		my_rects.append({"name": "photo_cue_btn", "rect": _photo_cue_btn_rect})
	if _photo_cd_pill_rect.has_area():
		my_rects.append({"name": "photo_cd_pill", "rect": _photo_cd_pill_rect})
	if _tabletop_reopen_rect.has_area():
		my_rects.append({"name": "tabletop_reopen", "rect": _tabletop_reopen_rect})
	if _tabletop_invite_rect.has_area():
		my_rects.append({"name": "tabletop_invite", "rect": _tabletop_invite_rect})
	if _route_panel_open and _route_panel_rect.has_area():
		my_rects.append({"name": "route_panel", "rect": _route_panel_rect})
	if _earshot_expanded and _earshot_panel_rect.has_area():
		my_rects.append({"name": "earshot_panel", "rect": _earshot_panel_rect})

	for entry in my_rects:
		var nm := String(entry["name"])
		var r: Rect2 = entry["rect"] as Rect2
		if not r.has_area():
			violations.append("empty_rect:%s" % nm)
			continue
		if r.position.x < -0.5 or r.position.y < -0.5 or r.end.x > vp.end.x + 0.5 or r.end.y > vp.end.y + 0.5:
			violations.append("overflow:%s:%s_vp_%s" % [nm, str(r), str(size)])

	for i in range(my_rects.size()):
		for j in range(i + 1, my_rects.size()):
			var ra: Rect2 = my_rects[i]["rect"] as Rect2
			var rb: Rect2 = my_rects[j]["rect"] as Rect2
			if ra.intersects(rb):
				violations.append("self_overlap:%s_vs_%s" % [String(my_rects[i]["name"]), String(my_rects[j]["name"])])

	var hud_obs := _collect_hud_obstacles()
	for entry in my_rects:
		var nm := String(entry["name"])
		var r: Rect2 = entry["rect"] as Rect2
		for hi in range(hud_obs.size()):
			if r.intersects(hud_obs[hi]):
				violations.append("hud_overlap:%s_vs_hud_%d_%s" % [nm, hi, str(hud_obs[hi])])
	return violations


func _draw() -> void:
	if not visible:
		return
	_compute_layout()
	var f := M.get_body_font()
	if f == null:
		return

	# 1. Top Route / Passcode Pill (hidden in offline solo Harbor stroll)
	if _route_pill_rect.has_area():
		var pill_hov := _kstate.is_hovered("route_pill")
		var pill_prs := _kstate.is_pressed("route_pill")
		M._draw_round_box(self, Rect2(_route_pill_rect.position + Vector2(1.0, 2.0), _route_pill_rect.size), M.COL_FLOAT_SHADOW, Color(0, 0, 0, 0), 0, 9)
		M._draw_round_box(self, _route_pill_rect, COL_PILL_HI if pill_hov else COL_PILL_BG, COL_PILL_BD, 1, 9)
		var dot_col := COL_ONLINE_DOT if status_mode == "connected" else (COL_RECONN_DOT if status_mode in ["reconnecting", "matching", "connecting", "handshaking"] else COL_OFFLINE_DOT)
		var led_pos := Vector2(roundf(_route_pill_rect.position.x + 7.0), roundf(_route_pill_rect.get_center().y - 3.0))
		M.draw_colored_led(self, led_pos, status_mode != "offline", dot_col, Color("#FFFDF6"))
		var p_txt := M.fit_text_px(get_route_pill_text(), _route_pill_rect.size.x - 28.0, 12)
		M.draw_text(self, f, Vector2(roundf(_route_pill_rect.position.x + 18.0), M.text_baseline_y(_route_pill_rect.position.y, _route_pill_rect.size.y, 12)), p_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, COL_INK_WARM, pill_prs)

	if _copy_code_rect.has_area():
		M.draw_keycap(self, _copy_code_rect, "mint", _kstate.is_pressed("copy_top"), _kstate.is_hovered("copy_top"))
		M.draw_text(self, f, Vector2(_copy_code_rect.position.x, M.text_baseline_y(_copy_code_rect.position.y, _copy_code_rect.size.y, 12)), "复制暗号", HORIZONTAL_ALIGNMENT_CENTER, _copy_code_rect.size.x, 12, M.COL_ON_INK)

	# 1b. "3-2-1 合影" Button (when standing on Harbor photo stage) OR Synced 3-2-1 Countdown Capsule
	if _photo_cue_btn_rect.has_area():
		var cd_sec_i := int(ceilf(photo_cue_cooldown_sec))
		var is_cool := cd_sec_i > 0
		M.draw_keycap(self, _photo_cue_btn_rect, "normal" if is_cool else "coral", _kstate.is_pressed("photo_cue") and not is_cool, _kstate.is_hovered("photo_cue") and not is_cool)
		var cue_lbl := ("冷却 %ds" % cd_sec_i) if is_cool else "3-2-1 合影"
		M.draw_text(self, f, Vector2(_photo_cue_btn_rect.position.x, M.text_baseline_y(_photo_cue_btn_rect.position.y, _photo_cue_btn_rect.size.y, 12)), cue_lbl, HORIZONTAL_ALIGNMENT_CENTER, _photo_cue_btn_rect.size.x, 12, COL_INK_MUTED if is_cool else M.COL_ON_INK)
	if _photo_cd_pill_rect.has_area():
		var cd_k := 1.0 if DisplayServer.get_name() == "headless" else clampf(IsleMotionScript.ease_out_ui(_photo_cd_vis_t), 0.0, 1.0)
		var cd_dy := 0.0 if IsleMotionScript.is_reduced_motion() else roundf((1.0 - cd_k) * -4.0)
		if cd_k > 0.01:
			draw_set_transform(Vector2(0.0, cd_dy), 0.0, Vector2.ONE)
			M._draw_round_box(self, Rect2(_photo_cd_pill_rect.position + Vector2(1.0, 2.0), _photo_cd_pill_rect.size), Color(M.COL_FLOAT_SHADOW.r, M.COL_FLOAT_SHADOW.g, M.COL_FLOAT_SHADOW.b, M.COL_FLOAT_SHADOW.a * cd_k), Color(0, 0, 0, 0), 0, 10)
			M._draw_round_box(self, _photo_cd_pill_rect, Color(COL_PILL_HI.r, COL_PILL_HI.g, COL_PILL_HI.b, COL_PILL_HI.a * cd_k), Color(COL_PILL_BD.r, COL_PILL_BD.g, COL_PILL_BD.b, COL_PILL_BD.a * cd_k), 2, 10)
			var badge_r := Rect2(_photo_cd_pill_rect.position.x + 6.0, _photo_cd_pill_rect.position.y + 4.0, 22.0, _photo_cd_pill_rect.size.y - 8.0)
			var badge_fill := Color("#E5785B")
			M._draw_round_box(self, badge_r, Color(badge_fill.r, badge_fill.g, badge_fill.b, cd_k), Color(COL_INK_WINE.r, COL_INK_WINE.g, COL_INK_WINE.b, cd_k), 1, 7)
			M.draw_text(self, f, Vector2(badge_r.position.x, M.text_baseline_y(badge_r.position.y, badge_r.size.y, 12)), str(photo_cd_number), HORIZONTAL_ALIGNMENT_CENTER, badge_r.size.x, 12, Color(COL_PILL_HI.r, COL_PILL_HI.g, COL_PILL_HI.b, cd_k), true)
			var cd_title := "%s 发起合影" % (photo_cd_from_name if not photo_cd_from_name.is_empty() else "旅人")
			M.draw_text(self, f, Vector2(badge_r.end.x + 7.0, M.text_baseline_y(_photo_cd_pill_rect.position.y, _photo_cd_pill_rect.size.y, 12)), M.fit_text_px(cd_title, _photo_cd_pill_rect.size.x - 40.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(COL_INK_WINE.r, COL_INK_WINE.g, COL_INK_WINE.b, cd_k), true)
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	if _tabletop_reopen_rect.has_area():
		M.draw_keycap(self, _tabletop_reopen_rect, "mint", _kstate.is_pressed("tabletop_reopen"), _kstate.is_hovered("tabletop_reopen"))
		M.draw_text(self, f, Vector2(_tabletop_reopen_rect.position.x + 6.0, M.text_baseline_y(_tabletop_reopen_rect.position.y, _tabletop_reopen_rect.size.y, 12)), M.fit_text_px("回桌 · " + active_tabletop_label, _tabletop_reopen_rect.size.x - 12.0, 12), HORIZONTAL_ALIGNMENT_CENTER, _tabletop_reopen_rect.size.x - 12.0, 12, M.COL_ON_INK)

	if _tabletop_invite_rect.has_area():
		var inv_k := 1.0 if DisplayServer.get_name() == "headless" else clampf(IsleMotionScript.ease_out_ui(_invite_vis_t), 0.0, 1.0)
		var inv_dy := 0.0 if IsleMotionScript.is_reduced_motion() else roundf((1.0 - inv_k) * -4.0)
		if inv_k > 0.01:
			draw_set_transform(Vector2(0.0, inv_dy), 0.0, Vector2.ONE)
			M._draw_round_box(self, Rect2(_tabletop_invite_rect.position + Vector2(1.0, 2.0), _tabletop_invite_rect.size), Color(M.COL_FLOAT_SHADOW.r, M.COL_FLOAT_SHADOW.g, M.COL_FLOAT_SHADOW.b, M.COL_FLOAT_SHADOW.a * inv_k), Color(0, 0, 0, 0), 0, 8)
			M._draw_round_box(self, _tabletop_invite_rect, Color(COL_PILL_HI.r, COL_PILL_HI.g, COL_PILL_HI.b, COL_PILL_HI.a * inv_k), Color(COL_PILL_BD.r, COL_PILL_BD.g, COL_PILL_BD.b, COL_PILL_BD.a * inv_k), 1, 8)
			var inv_from := String(pending_tabletop_invite.get("from_name", "旅人"))
			var inv_title := String(pending_tabletop_invite.get("title", "桌游"))
			var inv_txt := "%s 邀玩《%s》" % [inv_from, inv_title]
			var txt_max_w := maxf(48.0, _tabletop_inv_join_rect.position.x - _tabletop_invite_rect.position.x - 12.0)
			M.draw_text(self, f, Vector2(_tabletop_invite_rect.position.x + 8.0, M.text_baseline_y(_tabletop_invite_rect.position.y, _tabletop_invite_rect.size.y, 12)), M.fit_text_px(inv_txt, txt_max_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(COL_INK_WINE.r, COL_INK_WINE.g, COL_INK_WINE.b, inv_k))
			M.draw_keycap(self, _tabletop_inv_join_rect, "mint", _kstate.is_pressed("tt_inv_join"), _kstate.is_hovered("tt_inv_join"))
			M.draw_text(self, f, Vector2(_tabletop_inv_join_rect.position.x, M.text_baseline_y(_tabletop_inv_join_rect.position.y, _tabletop_inv_join_rect.size.y, 12)), "入座", HORIZONTAL_ALIGNMENT_CENTER, _tabletop_inv_join_rect.size.x, 12, M.COL_ON_INK)
			M.draw_keycap(self, _tabletop_inv_spec_rect, "normal", _kstate.is_pressed("tt_inv_spec"), _kstate.is_hovered("tt_inv_spec"))
			M.draw_text(self, f, Vector2(_tabletop_inv_spec_rect.position.x, M.text_baseline_y(_tabletop_inv_spec_rect.position.y, _tabletop_inv_spec_rect.size.y, 12)), "围观", HORIZONTAL_ALIGNMENT_CENTER, _tabletop_inv_spec_rect.size.x, 12, COL_INK_WARM)
			M.draw_keycap(self, _tabletop_inv_dismiss_rect, "normal", _kstate.is_pressed("tt_inv_dismiss"), _kstate.is_hovered("tt_inv_dismiss"))
			M.draw_text(self, f, Vector2(_tabletop_inv_dismiss_rect.position.x, M.text_baseline_y(_tabletop_inv_dismiss_rect.position.y, _tabletop_inv_dismiss_rect.size.y, 12)), "忽略", HORIZONTAL_ALIGNMENT_CENTER, _tabletop_inv_dismiss_rect.size.x, 12, COL_INK_MUTED)
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# 2 & 3 are rendered via _route_panel_proxy and _earshot_panel_proxy for clean group opacity & origin-anchored transitions.

	# 4. Bottom Spatial Chat Control (collapsed compact [发言] button OR expanded full chat bar)
	if _chat_expanded:
		M._draw_round_box(self, Rect2(_chat_bar_rect.position + Vector2(1.0, 2.0), _chat_bar_rect.size), M.COL_FLOAT_SHADOW, Color(0, 0, 0, 0), 0, 8)
		M._draw_round_box(self, _chat_bar_rect, COL_PILL_BG, COL_PILL_BD, 1, 8)
		if _target_chip_rect.has_area():
			M._draw_round_box(self, _target_chip_rect, COL_CHIP_BG, COL_CHIP_BD, 1, 5)
			M.draw_text(self, f, Vector2(_target_chip_rect.position.x, M.text_baseline_y(_target_chip_rect.position.y, _target_chip_rect.size.y, 12)), _target_chip_label, HORIZONTAL_ALIGNMENT_CENTER, _target_chip_rect.size.x, 12, COL_CHIP_INK)
		M.draw_keycap(self, _send_btn_rect, "coral", _kstate.is_pressed("send_btn"), _kstate.is_hovered("send_btn"))
		M.draw_text(self, f, Vector2(_send_btn_rect.position.x, M.text_baseline_y(_send_btn_rect.position.y, _send_btn_rect.size.y, 12)), "发送", HORIZONTAL_ALIGNMENT_CENTER, _send_btn_rect.size.x, 12, M.COL_ON_INK)
		M.draw_keycap(self, _log_toggle_rect, "mint" if _earshot_expanded else "normal", _kstate.is_pressed("log_toggle"), _kstate.is_hovered("log_toggle"))
		var tog_lbl := "收起" if _earshot_expanded else ("身边 %d" % mini(99, _earshot_messages.size()) if not _earshot_messages.is_empty() else "身边对话")
		M.draw_text(self, f, Vector2(_log_toggle_rect.position.x, M.text_baseline_y(_log_toggle_rect.position.y, _log_toggle_rect.size.y, 12)), M.fit_text_px(tog_lbl, _log_toggle_rect.size.x - 4.0, 12), HORIZONTAL_ALIGNMENT_CENTER, _log_toggle_rect.size.x, 12, M.COL_ON_INK if _earshot_expanded else COL_INK_WARM)
	else:
		M.draw_icon_keycap(self, _chat_trigger_rect, "chat", "发言", "normal", _kstate.is_pressed("chat_trigger"), _kstate.is_hovered("chat_trigger"))
		if _log_toggle_visible and _log_toggle_rect.has_area():
			M.draw_keycap(self, _log_toggle_rect, "mint" if _earshot_expanded else "normal", _kstate.is_pressed("log_toggle"), _kstate.is_hovered("log_toggle"))
			var col_tog_lbl := "收起" if _earshot_expanded else ("身边 %d" % mini(99, _earshot_messages.size()))
			M.draw_text(self, f, Vector2(_log_toggle_rect.position.x, M.text_baseline_y(_log_toggle_rect.position.y, _log_toggle_rect.size.y, 12)), M.fit_text_px(col_tog_lbl, _log_toggle_rect.size.x - 4.0, 12), HORIZONTAL_ALIGNMENT_CENTER, _log_toggle_rect.size.x, 12, M.COL_ON_INK if _earshot_expanded else COL_INK_WARM)


func _draw_route_panel_proxy() -> void:
	if not visible or _route_panel_proxy == null or _route_vis_t <= 0.02 or not _route_panel_rect.has_area():
		return
	var f := M.get_body_font()
	if f == null:
		return
	var k_pos := IsleMotionScript.ease_out_ui(_route_vis_t)
	var dy := 0.0 if IsleMotionScript.is_reduced_motion() else roundf((1.0 - k_pos) * -6.0)
	var ci := _route_panel_proxy
	ci.draw_set_transform(Vector2(0.0, dy), 0.0, Vector2.ONE)

	M._draw_round_box(ci, Rect2(_route_panel_rect.position + Vector2(2.0, 4.0), _route_panel_rect.size), M.COL_FLOAT_SHADOW, Color(0, 0, 0, 0), 0, 10)
	M.draw_cozy_card(ci, _route_panel_rect, COL_PILL_BG, COL_PILL_BD, M.COL_LO, 4.0)
	M.draw_text(ci, f, Vector2(_route_panel_rect.position.x + 10.0, M.text_baseline_y(_route_panel_rect.position.y + 6.0, 18.0, 12)), "切换海港航线", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, COL_INK_WINE, true)
	M.draw_keycap(ci, _route_btn_refresh, "normal", _kstate.is_pressed("refresh_ch"), _kstate.is_hovered("refresh_ch"))
	M.draw_text(ci, f, Vector2(_route_btn_refresh.position.x, M.text_baseline_y(_route_btn_refresh.position.y, _route_btn_refresh.size.y, 12)), "刷新", HORIZONTAL_ALIGNMENT_CENTER, _route_btn_refresh.size.x, 12, COL_INK_WARM)

	for i in range(_route_channel_rects.size()):
		var ce := _route_channel_rects[i]
		var cr: Rect2 = ce["rect"] as Rect2
		var is_cur := (not is_private_room and status_mode == "connected" and int(ce["channel_id"]) == current_channel_id)
		var ck := "ch_%d" % i
		M.draw_keycap(ci, cr, "mint" if is_cur else "normal", _kstate.is_pressed(ck), _kstate.is_hovered(ck))
		var clbl := "%s  %d/%d" % [String(ce["display_label"]), int(ce["count"]), int(ce["cap"])]
		M.draw_text(ci, f, Vector2(cr.position.x + 8.0, M.text_baseline_y(cr.position.y, cr.size.y, 12)), M.fit_text_px(clbl, cr.size.x - 16.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ON_INK if is_cur else COL_INK_WARM)

	M.draw_keycap(ci, _route_btn_join_code, "coral", _kstate.is_pressed("join_code"), _kstate.is_hovered("join_code"))
	M.draw_text(ci, f, Vector2(_route_btn_join_code.position.x, M.text_baseline_y(_route_btn_join_code.position.y, _route_btn_join_code.size.y, 12)), "前往暗号", HORIZONTAL_ALIGNMENT_CENTER, _route_btn_join_code.size.x, 12, M.COL_ON_INK)

	M.draw_keycap(ci, _route_btn_auto, "normal", _kstate.is_pressed("auto_route"), _kstate.is_hovered("auto_route"))
	M.draw_text(ci, f, Vector2(_route_btn_auto.position.x, M.text_baseline_y(_route_btn_auto.position.y, _route_btn_auto.size.y, 12)), "回公共航线", HORIZONTAL_ALIGNMENT_CENTER, _route_btn_auto.size.x, 12, COL_INK_WARM)

	if _route_btn_copy_in_panel.has_area():
		M.draw_keycap(ci, _route_btn_copy_in_panel, "mint", _kstate.is_pressed("copy_panel"), _kstate.is_hovered("copy_panel"))
		M.draw_text(ci, f, Vector2(_route_btn_copy_in_panel.position.x, M.text_baseline_y(_route_btn_copy_in_panel.position.y, _route_btn_copy_in_panel.size.y, 12)), "复制暗号", HORIZONTAL_ALIGNMENT_CENTER, _route_btn_copy_in_panel.size.x, 12, M.COL_ON_INK)

	ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_earshot_panel_proxy() -> void:
	if not visible or _earshot_panel_proxy == null or _earshot_vis_t <= 0.02 or not _earshot_panel_rect.has_area():
		return
	var f := M.get_body_font()
	if f == null:
		return
	var k_pos := IsleMotionScript.ease_out_ui(_earshot_vis_t)
	var dy := 0.0 if IsleMotionScript.is_reduced_motion() else roundf((1.0 - k_pos) * 6.0)
	var ci := _earshot_panel_proxy
	ci.draw_set_transform(Vector2(0.0, dy), 0.0, Vector2.ONE)

	M._draw_round_box(ci, Rect2(_earshot_panel_rect.position + Vector2(1.0, 2.0), _earshot_panel_rect.size), M.COL_FLOAT_SHADOW, Color(0, 0, 0, 0), 0, 8)
	M._draw_round_box(ci, _earshot_panel_rect, COL_LCD_FILL, COL_PILL_BD, 1, 8)
	M.draw_text(ci, f, Vector2(_earshot_panel_rect.position.x + 8.0, M.text_baseline_y(_earshot_panel_rect.position.y + 2.0, 16.0, 12)), "身边对话", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, COL_INK_WINE, true)
	if _earshot_row_rects.is_empty():
		M.draw_text(ci, f, Vector2(_earshot_panel_rect.position.x + 8.0, M.text_baseline_y(_earshot_panel_rect.position.y + 20.0, 18.0, 12)), "耳畔很安静，走近旅人就能听到交谈", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, COL_INK_MUTED)
	else:
		for rd in _earshot_row_rects:
			var rr: Rect2 = rd["rect"] as Rect2
			var line_s := "%s：%s" % [String(rd.get("from_name", "旅人")), String(rd.get("text", ""))]
			var col_t := COL_CHIP_INK if bool(rd.get("is_self", false)) else COL_INK_WARM
			M.draw_text(ci, f, Vector2(rr.position.x, M.text_baseline_y(rr.position.y, rr.size.y, 12)), M.fit_text_px(line_s, rr.size.x, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, col_t)

	ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
