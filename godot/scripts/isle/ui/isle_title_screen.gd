extends Control
class_name IsleTitleScreen
## MaiValley Scheme-B Retro Millennium Monitor Boot -> Live 3D Pixel Vista Main Title Screen.
##   - Stage 0 (0.00s - 1.30s): Molded beige Millennium monitor bezel + warm charcoal CRT terminal
##     diagnostics (strictly zero #000000 pure-black pixels, 100% M6 compliant).
##   - Stage 1 (1.30s - 2.20s): Phosphor glyph matrix -> top-to-bottom 4x4 Bayer raster scanline
##     reveal opening directly onto the live 3D pixel dock/ferry vista inside the monitor screen.
##   - Stage 2 (2.20s - 2.90s): Cubic ease-out monitor bezel push-through + right-side UI settle.
##   - Stage 3 (>= 2.90s): Settled Main Title Screen with set_process(false) when idle, unobstructed
##     left 3D dock vista, Top-Right Millennium Title Plaque, and Bottom-Right Tactile Keycap Menu
##     (strictly ONE Coral primary CTA per view).

const FrontendSfx = preload("res://scripts/isle/ui/isle_frontend_sfx.gd")
const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const IsleBootAudioScript = preload("res://scripts/isle/ui/isle_boot_audio.gd")
const IsleSaveManagerModalScript = preload("res://scripts/isle/ui/isle_save_manager_modal.gd")
const PerchRobinScript = preload("res://scripts/isle/ui/isle_title_perch_robin.gd")
const RevealShader = preload("res://shaders/title_crt_reveal.gdshader")
const TitleWordmarkTex = preload("res://assets/ui/maivalley_title_wordmark.png")

const WORDMARK_PERCH_DX: float = 72.0
const WORDMARK_PERCH_DY: float = 12.0

signal continue_slot_requested(slot_id: String)
signal recover_slot_requested(slot_id: String)
signal new_homestead_requested()
signal open_saves_requested(focus_slot_id: String, initial_sub_mode: String)
signal open_settings_requested()
signal quit_requested()
signal robin_clicked()
signal boot_settled()

const STAGE_TERMINAL: int = 0
const STAGE_REVEAL: int = 1
const STAGE_PUSH: int = 2
const STAGE_SETTLED: int = 3

const T_TERMINAL_END: float = 1.30
const T_REVEAL_END: float = 2.20
const T_PUSH_END: float = 2.90
const DIAG_REVEAL_TIMES: Array[float] = [0.08, 0.30, 0.54, 0.78]

const COL_BOOT_BACKDROP := Color("#26231F")
const COL_CRT_BG := Color("#2D2924")
const COL_CRT_SCAN := Color("#342F29")
const COL_CRT_RIM_DARK := Color("#24201C")
const COL_CRT_RIM_HI := Color("#453F37")
const COL_CRT_TEXT := Color("#E8E1CE")
const COL_CRT_DIM := Color("#A49C8C")
const COL_CRT_MINT := Color("#7CE8A2")
const COL_CRT_OK_BG := Color("#254434")
const COL_CRT_AMBER := Color("#F0C869")
const COL_CRT_WORK_BG := Color("#463822")
const COL_CRT_TRACK := Color("#3A352E")
const COL_BEZEL_DARK := Color("#4A443A")
const COL_BEZEL_INNER := Color("#2F2B25")

var is_open: bool = false
var stage: int = STAGE_SETTLED
var boot_elapsed_s: float = T_PUSH_END
var world_vista_ready: bool = true
var _staged_boot_progress: float = 0.0
var _staged_progress_active: bool = false
var _staged_boot_label: String = ""
var _staged_boot_stage: int = 0
var _terminal_wait_s: float = 0.0
var slots: Array[Dictionary] = []
var focused_slot_id: String = ""
var force_web_ui_for_test: bool = false
var force_reduced_motion_for_test: bool = false
var _web_rm_state_override_for_test: int = -1 # -1 unset, 0 false, 1 true (test hook for live Web matchMedia change)
var _web_rm_mql: Variant = null
var _web_rm_cb: Variant = null

var _overlay_covered: bool = false
var _overlay_cover_tw: Tween = null
const OVERLAY_COVER_FADE_DUR_S: float = 0.13
var _transition_pending: bool = false
var _transition_msg: String = ""
var _tier: int = M.TIER_DESKTOP
var _kstate: M.KeycapState = M.KeycapState.new()
var _layout_dirty: bool = true
var _layout_vp_size: Vector2 = Vector2(-1.0, -1.0)

var _reveal_rect: ColorRect = null
var _reveal_mat: ShaderMaterial = null
var _settled_layer: Control = null
var _perch_robin: PerchRobinScript = null
var _boot_audio: IsleBootAudioScript = null


class _SettledTitleLayer extends Control:
	var owner_screen: IsleTitleScreen = null

	func _draw() -> void:
		if owner_screen != null and is_instance_valid(owner_screen):
			owner_screen._draw_settled_on_canvas(self)

# Computed layout geometry (UI pixel space)
var _monitor_rect: Rect2 = Rect2()
var _screen_rect: Rect2 = Rect2()
var _plaque_rect: Rect2 = Rect2()
var _wordmark_rect: Rect2 = Rect2()
var _icon_well_rect: Rect2 = Rect2()
var _perch_anchor_px: Vector2 = Vector2.ZERO
var _menu_rect: Rect2 = Rect2()
var _btn_primary_rect: Rect2 = Rect2()
var _btn_saves_rect: Rect2 = Rect2()
var _btn_settings_rect: Rect2 = Rect2()
var _btn_quit_rect: Rect2 = Rect2()


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	set_process(false)
	_ensure_reveal_overlay()
	_ensure_boot_audio()
	resized.connect(_on_resized)


func _exit_tree() -> void:
	_kill_overlay_cover_tween()
	_detach_web_reduced_motion_listener()
	if _boot_audio != null:
		_boot_audio.stop_and_release_ambience()


func _kill_overlay_cover_tween() -> void:
	if _overlay_cover_tw != null and is_instance_valid(_overlay_cover_tw):
		_overlay_cover_tw.kill()
	_overlay_cover_tw = null


func _ensure_boot_audio() -> void:
	if _boot_audio == null:
		_boot_audio = IsleBootAudioScript.new()
	_boot_audio.attach_to_host(self)


func _ensure_reveal_overlay() -> void:
	if _reveal_rect == null or not is_instance_valid(_reveal_rect):
		_reveal_rect = ColorRect.new()
		_reveal_rect.name = "CrtRevealOverlay"
		_reveal_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_reveal_rect.visible = false
		_reveal_rect.color = COL_CRT_BG
		_reveal_mat = ShaderMaterial.new()
		_reveal_mat.shader = RevealShader
		_reveal_mat.set_shader_parameter("progress", 0.0)
		_reveal_mat.set_shader_parameter("time_s", 0.0)
		_reveal_mat.set_shader_parameter("screen_px", Vector2(460.0, 260.0))
		_reveal_rect.material = _reveal_mat
		add_child(_reveal_rect)
	if _settled_layer == null or not is_instance_valid(_settled_layer):
		var sl := _SettledTitleLayer.new()
		sl.name = "SettledTitleLayer"
		sl.owner_screen = self
		sl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		sl.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		sl.visible = false
		_settled_layer = sl
		add_child(_settled_layer)
	if _perch_robin == null or not is_instance_valid(_perch_robin):
		_perch_robin = PerchRobinScript.new()
		_perch_robin.name = "TitlePerchRobin"
		_settled_layer.add_child(_perch_robin)


func _on_resized() -> void:
	if is_open:
		_layout_dirty = true
		_compute_layout()
		_sync_reveal_overlay()
		queue_redraw()


func _is_web_ui() -> bool:
	return OS.has_feature("web") or force_web_ui_for_test


func _show_quit_button() -> bool:
	return not _is_web_ui()


func _detect_effective_system_reduced_motion() -> bool:
	if _web_rm_state_override_for_test >= 0:
		return _web_rm_state_override_for_test == 1
	return IsleMotionScript.detect_system_reduced_motion()


func _is_reduced_motion_preferred() -> bool:
	if force_reduced_motion_for_test:
		return true
	if IsleMotionScript.reduced_motion:
		return true
	if FileAccess.file_exists("user://audio_settings.json"):
		var raw := FileAccess.get_file_as_string("user://audio_settings.json")
		if not raw.is_empty():
			var parsed: Variant = JSON.parse_string(raw)
			if parsed is Dictionary and (parsed as Dictionary).has("reduced_motion"):
				var saved_rm := bool((parsed as Dictionary).get("reduced_motion", false))
				IsleMotionScript.reduced_motion = saved_rm
				if saved_rm:
					return true
	return _detect_effective_system_reduced_motion()


func _attach_web_reduced_motion_listener() -> void:
	if not OS.has_feature("web") or DisplayServer.get_name() == "headless":
		return
	if _web_rm_cb != null:
		return
	var win := JavaScriptBridge.get_interface("window")
	if win == null or not bool(JavaScriptBridge.eval("Boolean(window.matchMedia)", true)):
		return
	var mql: Variant = win.matchMedia("(prefers-reduced-motion: reduce)")
	if mql == null:
		return
	_web_rm_mql = mql
	_web_rm_cb = JavaScriptBridge.create_callback(func(_args: Array) -> void:
		refresh_effective_reduced_motion()
	)
	if bool(JavaScriptBridge.eval("Boolean(window.matchMedia && typeof window.matchMedia('(prefers-reduced-motion: reduce)').addEventListener === 'function')", true)):
		mql.addEventListener("change", _web_rm_cb)


func _detach_web_reduced_motion_listener() -> void:
	if _web_rm_mql != null and _web_rm_cb != null and OS.has_feature("web"):
		if bool(JavaScriptBridge.eval("Boolean(window.matchMedia && typeof window.matchMedia('(prefers-reduced-motion: reduce)').removeEventListener === 'function')", true)):
			_web_rm_mql.removeEventListener("change", _web_rm_cb)
	_web_rm_mql = null
	_web_rm_cb = null


func refresh_effective_reduced_motion() -> void:
	if _perch_robin == null or not is_instance_valid(_perch_robin):
		return
	_perch_robin.set_reduced_motion(_is_reduced_motion_preferred())
	_perch_robin.set_tracking_active(is_open and stage == STAGE_SETTLED and not _overlay_covered and not _transition_pending)


func _should_skip_boot_automatically() -> bool:
	if DisplayServer.get_name() == "headless":
		return true
	return _is_reduced_motion_preferred()


func set_reduced_motion(enabled: bool) -> void:
	IsleMotionScript.reduced_motion = enabled
	refresh_effective_reduced_motion()


func open_title(p_slots: Array, p_focus_slot_id: String = "", skip_boot: bool = false, p_world_ready: bool = true, force_run_boot_for_test: bool = false) -> void:
	_kill_overlay_cover_tween()
	_ensure_reveal_overlay()
	_ensure_boot_audio()
	is_open = true
	visible = true
	_overlay_covered = false
	_transition_pending = false
	_transition_msg = ""
	world_vista_ready = p_world_ready
	_staged_boot_progress = 0.0
	_staged_progress_active = not p_world_ready
	_staged_boot_label = "正在准备海湾" if not p_world_ready else ""
	_staged_boot_stage = 0
	_terminal_wait_s = 0.0
	_kstate.reset(self)
	_attach_web_reduced_motion_listener()
	var settle_now := skip_boot or (not force_run_boot_for_test and _should_skip_boot_automatically())
	stage = STAGE_SETTLED if settle_now else STAGE_TERMINAL
	boot_elapsed_s = T_PUSH_END if settle_now else 0.0
	if _perch_robin != null and is_instance_valid(_perch_robin):
		if settle_now:
			_perch_robin.ensure_scene()
		_perch_robin.set_reduced_motion(_is_reduced_motion_preferred())
	sync_slots(p_slots, p_focus_slot_id)
	_layout_dirty = true
	_compute_layout()

	if settle_now:
		_boot_audio.reset_sequence(false)
		set_process(false)
		_sync_reveal_overlay()
		queue_redraw()
		boot_settled.emit()
	else:
		_boot_audio.reset_sequence(true)
		_boot_audio.tick_boot_choreography(0.0, stage, DIAG_REVEAL_TIMES, T_TERMINAL_END, T_REVEAL_END, T_PUSH_END, world_vista_ready)
		set_process(true)
		_sync_reveal_overlay()
		queue_redraw()


func close_title() -> void:
	_kill_overlay_cover_tween()
	_detach_web_reduced_motion_listener()
	if _boot_audio != null:
		_boot_audio.stop_and_release_ambience()
	if _perch_robin != null and is_instance_valid(_perch_robin):
		_perch_robin.teardown_scene()
	if not is_open:
		return
	is_open = false
	visible = false
	_overlay_covered = false
	_transition_pending = false
	_transition_msg = ""
	set_process(false)
	_kstate.reset(self)
	if _reveal_rect != null and is_instance_valid(_reveal_rect):
		_reveal_rect.visible = false
	if _settled_layer != null and is_instance_valid(_settled_layer):
		_settled_layer.visible = false


func sync_slots(p_slots: Array, p_focus_slot_id: String = "") -> void:
	var next_slots: Array[Dictionary] = []
	for s_v in p_slots:
		if s_v is Dictionary:
			next_slots.append((s_v as Dictionary).duplicate(true))
	slots = next_slots
	var chosen_id := p_focus_slot_id.strip_edges().to_lower()
	if not chosen_id.is_empty():
		var found := false
		for s in slots:
			if String(s.get("slot_id", "")) == chosen_id and bool(s.get("exists", false)) and not bool(s.get("web_unconfirmed", false)) and String(s.get("status", "ok")) != "web_unconfirmed":
				found = true
				break
		if not found:
			chosen_id = ""
	if chosen_id.is_empty():
		var pref := IsleSaveManagerModalScript.pick_preview_slot(slots)
		if not pref.is_empty():
			chosen_id = String(pref.get("slot_id", ""))
	focused_slot_id = chosen_id
	if is_open:
		_layout_dirty = true
		_compute_layout()
		_sync_reveal_overlay()
		queue_redraw()


func get_saved_count() -> int:
	var n := 0
	for s in slots:
		if bool(s.get("exists", false)):
			n += 1
	return n


func get_preferred_slot() -> Dictionary:
	if not focused_slot_id.is_empty():
		for s in slots:
			if String(s.get("slot_id", "")) == focused_slot_id and bool(s.get("exists", false)):
				return s
	return IsleSaveManagerModalScript.pick_preview_slot(slots)


func set_staged_boot_progress(p_frac: float, p_label: String = "", p_stage: int = -1) -> void:
	if world_vista_ready or not is_open:
		return
	_staged_progress_active = true
	var next_p := clampf(p_frac, 0.0, 0.98)
	var changed := false
	if next_p > _staged_boot_progress + 0.004:
		_staged_boot_progress = next_p
		changed = true
	if not p_label.is_empty() and p_label != _staged_boot_label:
		_staged_boot_label = p_label
		changed = true
	if p_stage >= 0 and p_stage > _staged_boot_stage:
		_staged_boot_stage = mini(p_stage, 4)
		changed = true
	if not changed:
		return
	if stage == STAGE_TERMINAL:
		queue_redraw()
	elif stage == STAGE_SETTLED and _settled_layer != null and is_instance_valid(_settled_layer):
		_settled_layer.queue_redraw()


func mark_world_vista_ready() -> void:
	world_vista_ready = true
	_staged_boot_progress = 1.0
	_staged_boot_stage = 4
	_staged_progress_active = false
	_terminal_wait_s = 0.0
	if is_open and stage < STAGE_SETTLED:
		set_process(true)
		queue_redraw()
	elif is_open and stage == STAGE_SETTLED and _settled_layer != null and is_instance_valid(_settled_layer):
		_settled_layer.queue_redraw()


func set_overlay_covered(covered: bool) -> void:
	var changed := (_overlay_covered != covered)
	_overlay_covered = covered
	if covered:
		_kstate.reset(self)
	var can_crossfade := (
		changed
		and is_open
		and stage == STAGE_SETTLED
		and is_inside_tree()
		and DisplayServer.get_name() != "headless"
		and not _is_reduced_motion_preferred()
		and _settled_layer != null
		and is_instance_valid(_settled_layer)
	)
	_kill_overlay_cover_tween()
	if not can_crossfade:
		_sync_reveal_overlay()
		if is_open:
			queue_redraw()
		return
	_settled_layer.size = size
	_settled_layer.position = Vector2.ZERO
	if not covered:
		if not _settled_layer.visible:
			_settled_layer.modulate = Color(1.0, 1.0, 1.0, 0.0)
		_settled_layer.visible = true
		_settled_layer.queue_redraw()
	if _perch_robin != null and is_instance_valid(_perch_robin):
		if is_open and stage >= STAGE_PUSH:
			_perch_robin.ensure_scene()
		var robin_box := Vector2(52.0, 52.0) if (size.x <= 460.0 or size.y <= 290.0) else Vector2(64.0, 64.0)
		_perch_robin.set_perch_anchor_in_parent(_perch_anchor_px, robin_box)
		_perch_robin.set_reduced_motion(_is_reduced_motion_preferred())
		_perch_robin.set_tracking_active(is_open and stage == STAGE_SETTLED and not _overlay_covered and not _transition_pending)
	var target_a := 0.0 if covered else 1.0
	_overlay_cover_tw = create_tween()
	_overlay_cover_tw.tween_property(_settled_layer, "modulate:a", target_a, OVERLAY_COVER_FADE_DUR_S).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_overlay_cover_tw.tween_callback(func() -> void:
		_overlay_cover_tw = null
		_sync_reveal_overlay()
	)
	if is_open:
		queue_redraw()


func begin_transition(msg: String = "正在进入家园") -> bool:
	if _transition_pending or not is_open:
		return false
	_transition_pending = true
	_transition_msg = msg
	_kstate.reset(self)
	if OS.has_feature("web") and DisplayServer.get_name() != "headless":
		JavaScriptBridge.eval("typeof window._mvSetBusyStatus === 'function' && window._mvSetBusyStatus(true, %s, -1)" % JSON.stringify(msg), true)
	if _perch_robin != null and is_instance_valid(_perch_robin):
		_perch_robin.set_tracking_active(false)
	if _settled_layer != null and is_instance_valid(_settled_layer):
		_settled_layer.queue_redraw()
	queue_redraw()
	return true


func finish_transition(result: Dictionary) -> void:
	if not is_instance_valid(self):
		return
	_transition_pending = false
	if not bool(result.get("ok", false)):
		if OS.has_feature("web") and DisplayServer.get_name() != "headless":
			JavaScriptBridge.eval("typeof window._mvSetBusyStatus === 'function' && window._mvSetBusyStatus(false)", true)
		_transition_msg = ""
		ValleyPocketUiTheme.play_sfx("cancel", self)
		if _perch_robin != null and is_instance_valid(_perch_robin):
			_perch_robin.set_reduced_motion(_is_reduced_motion_preferred())
			_perch_robin.set_tracking_active(is_open and stage == STAGE_SETTLED and not _overlay_covered)
		if _settled_layer != null and is_instance_valid(_settled_layer):
			_settled_layer.queue_redraw()
		queue_redraw()


func skip_boot_to_settled() -> void:
	if stage == STAGE_SETTLED:
		if _boot_audio != null:
			_boot_audio.stop_and_release_ambience()
		return
	if _boot_audio != null:
		_boot_audio.stop_and_release_ambience()
	stage = STAGE_SETTLED
	boot_elapsed_s = T_PUSH_END
	_terminal_wait_s = 0.0
	set_process(false)
	_kstate.reset(self)
	if _perch_robin != null and is_instance_valid(_perch_robin):
		_perch_robin.ensure_scene()
	_sync_reveal_overlay()
	queue_redraw()
	boot_settled.emit()


func set_boot_time_for_preview(t_sec: float) -> void:
	## Deterministic visual scrubber for QA inspection across Stages 0..3.
	_ensure_reveal_overlay()
	if _boot_audio != null:
		_boot_audio.stop_and_release_ambience()
	_terminal_wait_s = 0.0
	_staged_progress_active = false
	boot_elapsed_s = clampf(t_sec, 0.0, T_PUSH_END + 0.05)
	if boot_elapsed_s < T_TERMINAL_END:
		stage = STAGE_TERMINAL
	elif boot_elapsed_s < T_REVEAL_END:
		stage = STAGE_REVEAL
	elif boot_elapsed_s < T_PUSH_END:
		stage = STAGE_PUSH
	else:
		stage = STAGE_SETTLED
	if stage >= STAGE_PUSH and _perch_robin != null and is_instance_valid(_perch_robin):
		_perch_robin.ensure_scene()
	_layout_dirty = true
	_compute_layout()
	_sync_reveal_overlay()
	set_process(stage != STAGE_SETTLED and DisplayServer.get_name() != "headless")
	queue_redraw()


func step_boot_timeline(delta: float) -> void:
	if not is_open or stage == STAGE_SETTLED:
		set_process(false)
		return
	var max_dt := 0.25 if (stage == STAGE_TERMINAL and not world_vista_ready) else 0.06
	var dt := clampf(delta, 0.0, max_dt)
	boot_elapsed_s += dt
	if not world_vista_ready and boot_elapsed_s >= T_TERMINAL_END - 0.06:
		boot_elapsed_s = T_TERMINAL_END - 0.06
		_terminal_wait_s += clampf(delta, 0.0, 0.25)
		stage = STAGE_TERMINAL
		if _boot_audio != null:
			_boot_audio.tick_boot_choreography(boot_elapsed_s, stage, DIAG_REVEAL_TIMES, T_TERMINAL_END, T_REVEAL_END, T_PUSH_END, world_vista_ready)
		_sync_reveal_overlay()
		queue_redraw()
		return
	if boot_elapsed_s < T_TERMINAL_END:
		stage = STAGE_TERMINAL
	elif boot_elapsed_s < T_REVEAL_END:
		stage = STAGE_REVEAL
	elif boot_elapsed_s < T_PUSH_END:
		stage = STAGE_PUSH
	else:
		stage = STAGE_SETTLED
		boot_elapsed_s = T_PUSH_END
		set_process(false)
		if _boot_audio != null:
			_boot_audio.tick_boot_choreography(boot_elapsed_s, stage, DIAG_REVEAL_TIMES, T_TERMINAL_END, T_REVEAL_END, T_PUSH_END, world_vista_ready)
			_boot_audio.release_ambience_duck()
		_sync_reveal_overlay()
		queue_redraw()
		boot_settled.emit()
		return
	if _boot_audio != null:
		_boot_audio.tick_boot_choreography(boot_elapsed_s, stage, DIAG_REVEAL_TIMES, T_TERMINAL_END, T_REVEAL_END, T_PUSH_END, world_vista_ready)
	_sync_reveal_overlay()
	queue_redraw()


func _process(delta: float) -> void:
	step_boot_timeline(delta)


func _sync_reveal_overlay() -> void:
	if _settled_layer != null and is_instance_valid(_settled_layer):
		_settled_layer.size = size
		var cover_tween_live := _overlay_cover_tw != null and is_instance_valid(_overlay_cover_tw)
		if cover_tween_live and is_open and stage == STAGE_SETTLED:
			_settled_layer.position = Vector2.ZERO
			_settled_layer.queue_redraw()
		elif not is_open or _overlay_covered:
			_settled_layer.visible = false
			_settled_layer.modulate = Color(1.0, 1.0, 1.0, 0.0)
		elif stage == STAGE_SETTLED:
			_settled_layer.visible = true
			_settled_layer.position = Vector2.ZERO
			_settled_layer.modulate = Color(1.0, 1.0, 1.0, 1.0)
			_settled_layer.queue_redraw()
		elif stage == STAGE_PUSH:
			var p := clampf((boot_elapsed_s - T_REVEAL_END) / maxf(0.01, T_PUSH_END - T_REVEAL_END), 0.0, 1.0)
			if p > 0.42:
				var ui_p := clampf((p - 0.42) / 0.58, 0.0, 1.0)
				var ui_k := IsleMotionScript.ease_out_ui(ui_p)
				_settled_layer.visible = true
				_settled_layer.position = Vector2(0.0, roundf(10.0 * (1.0 - ui_k)))
				_settled_layer.modulate = Color(1.0, 1.0, 1.0, ui_k)
				_settled_layer.queue_redraw()
			else:
				_settled_layer.visible = false
		else:
			_settled_layer.visible = false
	if _perch_robin != null and is_instance_valid(_perch_robin):
		if is_open and stage >= STAGE_PUSH:
			_perch_robin.ensure_scene()
		var robin_box := Vector2(52.0, 52.0) if (size.x <= 460.0 or size.y <= 290.0) else Vector2(64.0, 64.0)
		_perch_robin.set_perch_anchor_in_parent(_perch_anchor_px, robin_box)
		_perch_robin.set_reduced_motion(_is_reduced_motion_preferred())
		_perch_robin.set_tracking_active(is_open and stage == STAGE_SETTLED and not _overlay_covered and not _transition_pending)
	if _reveal_rect == null or not is_instance_valid(_reveal_rect):
		return
	if not is_open or stage != STAGE_REVEAL:
		_reveal_rect.visible = false
		return
	_reveal_rect.visible = true
	_reveal_rect.position = _screen_rect.position
	_reveal_rect.size = _screen_rect.size
	if _reveal_mat != null:
		var u := clampf((boot_elapsed_s - T_TERMINAL_END) / maxf(0.01, T_REVEAL_END - T_TERMINAL_END), 0.0, 1.0)
		_reveal_mat.set_shader_parameter("progress", u)
		_reveal_mat.set_shader_parameter("time_s", boot_elapsed_s)
		_reveal_mat.set_shader_parameter("screen_px", _screen_rect.size)


static func _ease_out_cubic(t: float) -> float:
	var u := clampf(t, 0.0, 1.0)
	var inv := 1.0 - u
	return 1.0 - inv * inv * inv


func _compute_layout() -> void:
	var vp := size
	if vp.x < 32.0 or vp.y < 32.0:
		return
	_tier = M.ui_tier(vp)
	var is_ultra := (vp.x <= 460.0 or vp.y <= 290.0)
	var is_tiny := (_tier == M.TIER_TINY)
	var is_wide_short := (_tier == M.TIER_WIDE_SHORT)

	# Monitor bezel base geometry (at zoom 1.0)
	var mw := roundf(clampf(vp.x * 0.84, 340.0, 556.0))
	var mh := roundf(clampf(vp.y * 0.86, 224.0, 356.0))
	mw = minf(mw, vp.x - 16.0)
	mh = minf(mh, vp.y - 16.0)
	_monitor_rect = Rect2(roundf((vp.x - mw) * 0.5), roundf((vp.y - mh) * 0.5), mw, mh)
	var bz_side := 12.0 if is_ultra else (15.0 if is_tiny else 18.0)
	var bz_top := 12.0 if is_ultra else (15.0 if is_tiny else 18.0)
	var bz_chin := 24.0 if is_ultra else (28.0 if is_tiny else 34.0)
	_screen_rect = Rect2(
		roundf(_monitor_rect.position.x + bz_side),
		roundf(_monitor_rect.position.y + bz_top),
		maxf(120.0, roundf(_monitor_rect.size.x - bz_side * 2.0)),
		maxf(90.0, roundf(_monitor_rect.size.y - bz_top - bz_chin))
	)

	# Settled right-hand column geometry (leaving unobstructed left 50-60% for the live 3D dock vista!)
	var margin_x := 8.0 if is_ultra else (10.0 if is_tiny else (16.0 if is_wide_short else 18.0))
	var margin_y := 8.0 if is_ultra else (10.0 if is_tiny else (12.0 if is_wide_short else 16.0))
	var col_w := 214.0 if is_ultra else (228.0 if is_tiny else (240.0 if is_wide_short else 248.0))
	col_w = minf(col_w, vp.x - margin_x * 2.0)
	var col_x := roundf(vp.x - margin_x - col_w)

	# Top-Right Frameless Floating Monumental Wordmark B + Headroom for Perched 3D Robin on `i`
	var wm_nat := Vector2(222.0, 51.0)
	if TitleWordmarkTex != null:
		wm_nat = Vector2(TitleWordmarkTex.get_width(), TitleWordmarkTex.get_height())
	var wm_scale := minf(1.0, col_w / maxf(1.0, wm_nat.x))
	var wm_w := roundf(wm_nat.x * wm_scale)
	var wm_h := roundf(wm_nat.y * wm_scale)
	var robin_headroom := 20.0 if is_ultra else (24.0 if (is_tiny or is_wide_short) else 26.0)
	var wm_x := roundf(col_x + (col_w - wm_w) * 0.5)
	var wm_y := roundf(margin_y + robin_headroom)
	_wordmark_rect = Rect2(wm_x, wm_y, wm_w, wm_h)
	_perch_anchor_px = Vector2(
		roundf(wm_x + WORDMARK_PERCH_DX * wm_scale),
		roundf(wm_y + WORDMARK_PERCH_DY * wm_scale)
	)
	var hit_w := 34.0 if is_ultra else 42.0
	var hit_h := 32.0 if is_ultra else 38.0
	_icon_well_rect = Rect2(
		roundf(clampf(_perch_anchor_px.x - hit_w * 0.5, 4.0, vp.x - hit_w - 4.0)),
		roundf(clampf(_perch_anchor_px.y - hit_h + 4.0, 4.0, vp.y - hit_h - 4.0)),
		hit_w,
		hit_h
	)
	var top_y := minf(_wordmark_rect.position.y, _icon_well_rect.position.y)
	_plaque_rect = Rect2(
		roundf(minf(_wordmark_rect.position.x, _icon_well_rect.position.x)),
		roundf(top_y),
		roundf(maxf(_wordmark_rect.end.x, _icon_well_rect.end.x) - minf(_wordmark_rect.position.x, _icon_well_rect.position.x)),
		roundf(_wordmark_rect.end.y - top_y)
	)
	if _perch_robin != null and is_instance_valid(_perch_robin):
		var robin_box2 := Vector2(52.0, 52.0) if is_ultra else Vector2(64.0, 64.0)
		_perch_robin.set_perch_anchor_in_parent(_perch_anchor_px, robin_box2)

	# Bottom-Right Tactile Keycap Menu Panel
	var m_pad := 8.0 if is_ultra else (10.0 if (is_tiny or is_wide_short) else 12.0)
	var pri_h := 28.0 if is_ultra else (30.0 if is_tiny else (32.0 if is_wide_short else M.H_KEY_LG))
	var sec_h := M.H_KEY_SM if is_ultra else (26.0 if (is_tiny or is_wide_short) else M.H_KEY_MD)
	var row_gap := 5.0 if is_ultra else (6.0 if (is_tiny or is_wide_short) else M.SP_8)
	var menu_h := roundf(m_pad + pri_h + row_gap + sec_h + m_pad)
	var menu_y := roundf(vp.y - margin_y - menu_h)
	if menu_y < _plaque_rect.end.y + 6.0:
		menu_y = roundf(_plaque_rect.end.y + 6.0)
	_menu_rect = Rect2(col_x, menu_y, col_w, menu_h)

	var ix := roundf(_menu_rect.position.x + m_pad)
	var iw := roundf(_menu_rect.size.x - m_pad * 2.0)
	_btn_primary_rect = Rect2(ix, roundf(_menu_rect.position.y + m_pad), iw, pri_h)
	var sec_y := roundf(_btn_primary_rect.end.y + row_gap)
	var btn_gap := 4.0 if (is_ultra or is_tiny) else 6.0

	if _show_quit_button():
		var saves_w := roundf(clampf(iw * 0.39, 74.0, 92.0))
		var rem_w := iw - saves_w - btn_gap * 2.0
		var set_w := floorf(rem_w * 0.5)
		var quit_w := rem_w - set_w
		_btn_saves_rect = Rect2(ix, sec_y, saves_w, sec_h)
		_btn_settings_rect = Rect2(roundf(_btn_saves_rect.end.x + btn_gap), sec_y, set_w, sec_h)
		_btn_quit_rect = Rect2(roundf(_btn_settings_rect.end.x + btn_gap), sec_y, quit_w, sec_h)
	else:
		var saves_w_w := floorf((iw - btn_gap) * 0.54)
		var set_w_w := iw - btn_gap - saves_w_w
		_btn_saves_rect = Rect2(ix, sec_y, saves_w_w, sec_h)
		_btn_settings_rect = Rect2(roundf(_btn_saves_rect.end.x + btn_gap), sec_y, set_w_w, sec_h)
		_btn_quit_rect = Rect2()

	_layout_dirty = false
	_layout_vp_size = vp


func _primary_cta_spec() -> Dictionary:
	var pref := get_preferred_slot()
	if pref.is_empty():
		return {"label": "开启新家园", "icon": "sparkle", "action": "new", "slot_id": ""}
	var sid := String(pref.get("slot_id", ""))
	var st := String(pref.get("status", "ok"))
	var ph := String(pref.get("phase", "active"))
	var pname := String(pref.get("player_name", "麦麦")).strip_edges()
	if pname.is_empty():
		pname = "麦麦"
	if st == "corrupt" or st == "web_unconfirmed" or bool(pref.get("web_unconfirmed", false)):
		return {"label": "查看存档管理", "icon": "save_card", "action": "saves", "slot_id": sid}
	if st == "backup_recoverable":
		return {"label": "恢复家园 · %s" % pname, "icon": "lifebuoy", "action": "recover", "slot_id": sid}
	if ph == "checkin":
		return {"label": "继续登记 · %s" % pname, "icon": "plane", "action": "continue", "slot_id": sid}
	return {"label": "继续家园 · %s" % pname, "icon": "home", "action": "continue", "slot_id": sid}


func _saves_btn_label() -> String:
	var n := get_saved_count()
	if n <= 0:
		return "导入存档"
	return "存档 %d/3" % n


func _collect_hit_rects() -> Dictionary:
	if stage != STAGE_SETTLED or _overlay_covered or _transition_pending:
		return {}
	var out: Dictionary = {
		"robin": _icon_well_rect if _icon_well_rect.has_area() else _plaque_rect,
		"primary": _btn_primary_rect,
		"saves": _btn_saves_rect,
		"settings": _btn_settings_rect,
	}
	if _btn_quit_rect.has_area():
		out["quit"] = _btn_quit_rect
	return out


func _activate_hit(hit_id: String) -> void:
	if _transition_pending or _overlay_covered or stage != STAGE_SETTLED:
		return
	match hit_id:
		"robin":
			if _perch_robin != null and is_instance_valid(_perch_robin):
				_perch_robin.trigger_click_hop()
			FrontendSfx.play_frontend_sfx("title_robin_chirp", self)
			robin_clicked.emit()
		"primary":
			var spec := _primary_cta_spec()
			var act := String(spec.get("action", "new"))
			var sid := String(spec.get("slot_id", ""))
			if act in ["saves", "recover"]:
				FrontendSfx.play_frontend_sfx("title_panel_open", self)
				if act == "recover":
					recover_slot_requested.emit(sid)
				else:
					open_saves_requested.emit(sid, "slots")
				return
			match act:
				"new":
					new_homestead_requested.emit()
				_:
					continue_slot_requested.emit(sid)
			# Standalone widget (no host called begin_transition): play departure immediately.
			# Hosted transitions play title_depart strictly after host validation succeeds.
			if not _transition_pending:
				FrontendSfx.play_frontend_sfx("title_depart", self)
		"saves":
			FrontendSfx.play_frontend_sfx("title_panel_open", self)
			if get_saved_count() <= 0:
				open_saves_requested.emit("", "import")
			else:
				var pref := get_preferred_slot()
				open_saves_requested.emit(String(pref.get("slot_id", "")), "slots")
		"settings":
			FrontendSfx.play_frontend_sfx("title_panel_open", self)
			open_settings_requested.emit()
		"quit":
			ValleyPocketUiTheme.play_sfx("close", self)
			quit_requested.emit()


func _gui_input(event: InputEvent) -> void:
	if not is_open or _overlay_covered:
		return
	if stage < STAGE_SETTLED:
		if event is InputEventMouseButton:
			var mb_s := event as InputEventMouseButton
			if mb_s.button_index == MOUSE_BUTTON_LEFT and mb_s.pressed:
				skip_boot_to_settled()
				accept_event()
				return
		elif event is InputEventScreenTouch:
			var st_e := event as InputEventScreenTouch
			if st_e.pressed:
				skip_boot_to_settled()
				accept_event()
				return
		accept_event()
		return

	if _transition_pending:
		accept_event()
		return

	if event is InputEventMouseMotion and _perch_robin != null and is_instance_valid(_perch_robin):
		var eff_rm := _is_reduced_motion_preferred()
		if bool(_perch_robin.get_pose_state().get("reduced_motion", false)) != eff_rm:
			refresh_effective_reduced_motion()
		_perch_robin.set_pointer_screen_pos((event as InputEventMouseMotion).position)

	var hits := _collect_hit_rects()
	var prev_h := _kstate.hover_id
	var prev_p := _kstate.pressed_id
	var clicked := _kstate.update_click(self, event, hits)
	if event is InputEventMouseMotion and prev_h != _kstate.hover_id and _kstate.hover_id in ["primary", "saves", "settings", "quit"]:
		FrontendSfx.play_frontend_sfx("title_hover", self)
	if (_kstate.hover_id != prev_h or _kstate.pressed_id != prev_p) and _settled_layer != null and is_instance_valid(_settled_layer):
		_settled_layer.queue_redraw()
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if clicked:
				for k in hits.keys():
					if (hits[k] as Rect2).has_point(mb.position):
						_activate_hit(String(k))
						break
			accept_event()


func _unhandled_input(event: InputEvent) -> void:
	if not is_open or not visible or _overlay_covered:
		return
	if not (event is InputEventKey):
		return
	var ke := event as InputEventKey
	if not ke.pressed or ke.echo:
		return
	if ke.keycode in [KEY_SHIFT, KEY_CTRL, KEY_ALT, KEY_META, KEY_CAPSLOCK]:
		return
	var vp := get_viewport()
	if stage < STAGE_SETTLED:
		skip_boot_to_settled()
		if vp != null:
			vp.set_input_as_handled()
		return
	if _transition_pending:
		if vp != null:
			vp.set_input_as_handled()
		return
	if ke.keycode == KEY_ENTER or ke.keycode == KEY_KP_ENTER:
		if vp != null:
			vp.set_input_as_handled()
		_activate_hit("primary")


static func _rects_overlap(a: Rect2, b: Rect2) -> bool:
	if not a.has_area() or not b.has_area():
		return false
	return a.grow(-0.5).intersects(b.grow(-0.5))


func _compute_terminal_layout(scr_r: Rect2) -> Dictionary:
	var is_compact := scr_r.size.y < 230.0
	var is_tight := scr_r.size.y < 210.0
	var pad := 8.0 if is_tight else (10.0 if is_compact else 14.0)
	var ix := roundf(scr_r.position.x + pad)
	var iw := maxf(80.0, roundf(scr_r.size.x - pad * 2.0))

	var hdr_h := 16.0 if is_tight else 18.0
	var hdr_y := roundf(scr_r.position.y + pad)
	var hdr_r := Rect2(ix, hdr_y, iw, hdr_h)
	var sep_y := roundf(hdr_r.end.y + (4.0 if is_tight else 6.0))
	var diag_top_y := roundf(sep_y + 1.0 + (6.0 if is_tight else 10.0))

	# Reserve footer (progress bar + prompt) from bottom first so diagnostic rows never collide!
	var bar_h := 14.0 if is_compact else 16.0
	var bar_y := roundf(scr_r.end.y - pad - bar_h)
	var skip_txt := "点击跳过"
	var skip_w := M.measure_text_px(skip_txt, 12)
	var bar_w := clampf(iw - skip_w - 16.0, 100.0, 240.0)
	var bar_r := Rect2(ix, bar_y, bar_w, bar_h)
	var skip_r := Rect2(roundf(ix + iw - skip_w), bar_y, skip_w, bar_h)

	var prompt_h := 16.0
	var prompt_gap := 3.0 if is_tight else 4.0
	var prompt_y := roundf(bar_y - prompt_gap - prompt_h)
	var prompt_r := Rect2(ix, prompt_y, iw, prompt_h)

	var diag_bottom_limit := prompt_r.position.y - (5.0 if is_tight else 8.0)
	var avail_h := maxf(64.0, diag_bottom_limit - diag_top_y)
	var row_gap := 2.0 if avail_h < 92.0 else (4.0 if avail_h < 120.0 else 7.0)
	var row_h := clampf(floorf((avail_h - 3.0 * row_gap) / 4.0), 15.0, 24.0)
	var pill_w := 26.0
	var pill_h := minf(16.0, row_h)

	var diag_rects: Array[Rect2] = []
	var cur_y := diag_top_y
	for _i in range(4):
		diag_rects.append(Rect2(ix, cur_y, iw, row_h))
		cur_y += row_h + row_gap

	return {
		"pad": pad,
		"ix": ix,
		"iw": iw,
		"hdr_r": hdr_r,
		"sep_y": sep_y,
		"diag_rects": diag_rects,
		"row_h": row_h,
		"pill_w": pill_w,
		"pill_h": pill_h,
		"prompt_r": prompt_r,
		"bar_r": bar_r,
		"skip_r": skip_r,
		"skip_txt": skip_txt,
	}


func get_layout_audit() -> Dictionary:
	_compute_layout()
	var vp := Rect2(Vector2.ZERO, size)
	var all_r: Array[Rect2] = [_monitor_rect, _screen_rect, _plaque_rect, _wordmark_rect, _icon_well_rect, _menu_rect, _btn_primary_rect, _btn_saves_rect, _btn_settings_rect]
	var interactive: Array[Rect2] = [_btn_primary_rect, _btn_saves_rect, _btn_settings_rect]
	if _btn_quit_rect.has_area():
		all_r.append(_btn_quit_rect)
		interactive.append(_btn_quit_rect)
	if _icon_well_rect.has_area():
		interactive.append(_icon_well_rect)
	var overflow := 0
	for r in all_r:
		if r.position.x < -0.5 or r.position.y < -0.5 or r.end.x > vp.end.x + 0.5 or r.end.y > vp.end.y + 0.5:
			overflow += 1
	var overlaps := 0
	if _rects_overlap(_plaque_rect, _menu_rect):
		overlaps += 1
	for i in range(interactive.size()):
		for j in range(i + 1, interactive.size()):
			if _rects_overlap(interactive[i], interactive[j]):
				overlaps += 1

	# Audit Stage 0 CRT terminal vertical rows for zero overflow & zero overlap against footer prompt/bar
	var tl := _compute_terminal_layout(_screen_rect)
	var term_rows: Array[Rect2] = [tl["hdr_r"] as Rect2]
	for dr in (tl["diag_rects"] as Array):
		term_rows.append(dr as Rect2)
	term_rows.append(tl["prompt_r"] as Rect2)
	term_rows.append(tl["bar_r"] as Rect2)
	var term_overflow := 0
	for tr in term_rows:
		if not _screen_rect.grow(0.5).encloses(tr):
			term_overflow += 1
	var term_overlaps := 0
	for i in range(term_rows.size()):
		for j in range(i + 1, term_rows.size()):
			if _rects_overlap(term_rows[i], term_rows[j]):
				term_overlaps += 1
	if _rects_overlap(tl["bar_r"] as Rect2, tl["skip_r"] as Rect2):
		term_overlaps += 1

	return {
		"tier": _tier,
		"stage": stage,
		"overflow": overflow + term_overflow,
		"internal_overlaps": overlaps + term_overlaps,
		"terminal_overflow": term_overflow,
		"terminal_overlaps": term_overlaps,
		"terminal_diag_rects": tl["diag_rects"],
		"terminal_prompt_rect": tl["prompt_r"],
		"terminal_bar_rect": tl["bar_r"],
		"is_processing": is_processing(),
		"show_quit": _show_quit_button(),
		"primary_label": String(_primary_cta_spec().get("label", "")),
		"plaque_rect": _plaque_rect,
		"wordmark_rect": _wordmark_rect,
		"robin_hit_rect": _icon_well_rect,
		"perch_anchor_px": _perch_anchor_px,
		"menu_rect": _menu_rect,
	}


func _draw() -> void:
	if not is_open:
		return
	if _layout_dirty or _layout_vp_size != size:
		_compute_layout()
		_sync_reveal_overlay()
	var f := M.get_body_font()
	if f == null:
		return

	if stage == STAGE_TERMINAL:
		_draw_boot_backdrop(1.0)
		_draw_monitor_bezel(_monitor_rect, _screen_rect, 1.0, true)
		_draw_terminal_contents(f, _screen_rect)
		return

	if stage == STAGE_REVEAL:
		_draw_boot_backdrop_with_hole(_screen_rect, 1.0)
		_draw_monitor_bezel(_monitor_rect, _screen_rect, 1.0, false)
		return

	if stage == STAGE_PUSH:
		var p := clampf((boot_elapsed_s - T_REVEAL_END) / maxf(0.01, T_PUSH_END - T_REVEAL_END), 0.0, 1.0)
		var k := _ease_out_cubic(p)
		var zoom := lerpf(1.0, 1.48, k)
		var center := size * 0.5
		var zm_mon := _scale_rect_from(center, _monitor_rect, zoom)
		var zm_scr := _scale_rect_from(center, _screen_rect, zoom)
		var bd_alpha := 1.0 - clampf(k / 0.65, 0.0, 1.0)
		var bz_alpha := 1.0 - clampf((k - 0.50) / 0.50, 0.0, 1.0)
		if bd_alpha > 0.01:
			_draw_boot_backdrop_with_hole(zm_scr, bd_alpha)
		if bz_alpha > 0.01:
			_draw_monitor_bezel(zm_mon, zm_scr, bz_alpha, false)
		return

	# Stage 3 settled UI renders cleanly on _settled_layer child CanvasItem
	if _settled_layer != null and is_instance_valid(_settled_layer):
		_settled_layer.queue_redraw()


static func _scale_rect_from(center: Vector2, r: Rect2, zoom: float) -> Rect2:
	var tl := center + (r.position - center) * zoom
	var sz := r.size * zoom
	return Rect2(roundf(tl.x), roundf(tl.y), roundf(sz.x), roundf(sz.y))


func _draw_boot_backdrop(alpha: float) -> void:
	var c := Color(COL_BOOT_BACKDROP.r, COL_BOOT_BACKDROP.g, COL_BOOT_BACKDROP.b, alpha)
	draw_rect(Rect2(Vector2.ZERO, size), c, true)


func _draw_boot_backdrop_with_hole(hole: Rect2, alpha: float) -> void:
	## Draws surrounding dark studio backdrop as 4 crisp non-overlapping strips around the open CRT screen
	## so the live 3D SubViewport shines cleanly through `hole` with alpha == 0.
	var c := Color(COL_BOOT_BACKDROP.r, COL_BOOT_BACKDROP.g, COL_BOOT_BACKDROP.b, alpha)
	var hx0 := clampf(floorf(hole.position.x), 0.0, size.x)
	var hy0 := clampf(floorf(hole.position.y), 0.0, size.y)
	var hx1 := clampf(ceilf(hole.end.x), 0.0, size.x)
	var hy1 := clampf(ceilf(hole.end.y), 0.0, size.y)
	if hy0 > 0.0:
		draw_rect(Rect2(0.0, 0.0, size.x, hy0), c, true)
	if hy1 < size.y:
		draw_rect(Rect2(0.0, hy1, size.x, size.y - hy1), c, true)
	var mid_h := maxf(0.0, hy1 - hy0)
	if mid_h > 0.0:
		if hx0 > 0.0:
			draw_rect(Rect2(0.0, hy0, hx0, mid_h), c, true)
		if hx1 < size.x:
			draw_rect(Rect2(hx1, hy0, size.x - hx1, mid_h), c, true)


func _draw_monitor_bezel(mon_r: Rect2, scr_r: Rect2, alpha: float, fill_screen: bool) -> void:
	## Draws molded beige Millennium CRT/LCD monitor frame with 2px border, specular bevel,
	## top-right cooling louvers, bottom-left 4-stripe emblem + label, and glowing green power LED.
	var shell_c := Color(M.COL_SHELL.r, M.COL_SHELL.g, M.COL_SHELL.b, alpha)
	var border_c := Color(M.COL_LINE.r, M.COL_LINE.g, M.COL_LINE.b, alpha)
	var hi_c := Color(M.COL_HI.r, M.COL_HI.g, M.COL_HI.b, alpha)
	var lo_c := Color(M.COL_LO.r, M.COL_LO.g, M.COL_LO.b, alpha)
	var bezel_dark := Color(COL_BEZEL_DARK.r, COL_BEZEL_DARK.g, COL_BEZEL_DARK.b, alpha)
	var bezel_inner := Color(COL_BEZEL_INNER.r, COL_BEZEL_INNER.g, COL_BEZEL_INNER.b, alpha)

	var x0 := roundf(mon_r.position.x)
	var y0 := roundf(mon_r.position.y)
	var w := roundf(mon_r.size.x)
	var h := roundf(mon_r.size.y)
	var sx0 := roundf(scr_r.position.x)
	var sy0 := roundf(scr_r.position.y)
	var sx1 := roundf(scr_r.end.x)
	var sy1 := roundf(scr_r.end.y)

	if fill_screen:
		M._draw_round_box(self, mon_r, shell_c, border_c, 2, 14)
	else:
		# Draw 4 molded bezel bands around the transparent screen opening so the live 3D world renders inside!
		var top_h := maxf(0.0, sy0 - y0)
		var bot_h := maxf(0.0, (y0 + h) - sy1)
		var left_w := maxf(0.0, sx0 - x0)
		var right_w := maxf(0.0, (x0 + w) - sx1)
		if top_h > 0.0:
			draw_rect(Rect2(x0, y0, w, top_h), shell_c, true)
		if bot_h > 0.0:
			draw_rect(Rect2(x0, sy1, w, bot_h), shell_c, true)
		var mid_h := maxf(0.0, sy1 - sy0)
		if mid_h > 0.0:
			if left_w > 0.0:
				draw_rect(Rect2(x0, sy0, left_w, mid_h), shell_c, true)
			if right_w > 0.0:
				draw_rect(Rect2(sx1, sy0, right_w, mid_h), shell_c, true)
		# Crisp 2px outer outline around monitor shell
		draw_rect(Rect2(x0, y0, w, 2.0), border_c, true)
		draw_rect(Rect2(x0, y0 + h - 2.0, w, 2.0), border_c, true)
		draw_rect(Rect2(x0, y0, 2.0, h), border_c, true)
		draw_rect(Rect2(x0 + w - 2.0, y0, 2.0, h), border_c, true)

	# 2px top-left highlight & 2px bottom-right molded plastic bevel
	if w > 12.0 and h > 12.0:
		draw_rect(Rect2(x0 + 4.0, y0 + 2.0, w - 8.0, 2.0), hi_c, true)
		draw_rect(Rect2(x0 + 2.0, y0 + 4.0, 2.0, h - 8.0), hi_c, true)
		draw_rect(Rect2(x0 + 4.0, y0 + h - 4.0, w - 8.0, 2.0), lo_c, true)
		draw_rect(Rect2(x0 + w - 4.0, y0 + 4.0, 2.0, h - 8.0), lo_c, true)

	# Recessed inner bezel frame bordering the CRT screen opening (3px dark molded well)
	var fr := Rect2(sx0 - 3.0, sy0 - 3.0, (sx1 - sx0) + 6.0, (sy1 - sy0) + 6.0)
	draw_rect(Rect2(fr.position.x, fr.position.y, fr.size.x, 2.0), bezel_dark, true)
	draw_rect(Rect2(fr.position.x, fr.position.y, 2.0, fr.size.y), bezel_dark, true)
	draw_rect(Rect2(fr.position.x, fr.end.y - 2.0, fr.size.x, 2.0), hi_c, true)
	draw_rect(Rect2(fr.end.x - 2.0, fr.position.y, 2.0, fr.size.y), hi_c, true)
	draw_rect(Rect2(sx0 - 1.0, sy0 - 1.0, (sx1 - sx0) + 2.0, 1.0), bezel_inner, true)
	draw_rect(Rect2(sx0 - 1.0, sy0 - 1.0, 1.0, (sy1 - sy0) + 2.0), bezel_inner, true)
	draw_rect(Rect2(sx0 - 1.0, sy1, (sx1 - sx0) + 2.0, 1.0), bezel_inner, true)
	draw_rect(Rect2(sx1, sy0 - 1.0, 1.0, (sy1 - sy0) + 2.0), bezel_inner, true)

	# Top-right cooling louvers along upper bezel shoulder
	var top_band := sy0 - y0
	if top_band >= 12.0 and alpha > 0.25:
		var lv_h := clampf(top_band - 6.0, 4.0, 8.0)
		var lv_y := roundf(y0 + (top_band - lv_h) * 0.5)
		var start_x := roundf(sx1 - 6.0 * 3.0)
		var vent_c := Color(M.COL_VENT.r, M.COL_VENT.g, M.COL_VENT.b, alpha)
		for i in range(6):
			var vx := start_x + float(i) * 3.0
			draw_rect(Rect2(vx, lv_y, 1.0, lv_h), vent_c, true)
			draw_rect(Rect2(vx + 1.0, lv_y, 1.0, lv_h), hi_c, true)

	# Bottom chin: 4-stripe rainbow emblem + hardware nameplate (left) & glowing green power LED (right)
	var chin_h := (y0 + h) - sy1
	if chin_h >= 18.0 and alpha > 0.20:
		var chin_mid := roundf(sy1 + chin_h * 0.5)
		var emb_h := 10.0 if chin_h < 28.0 else 12.0
		var ex := sx0
		var ey := roundf(chin_mid - (emb_h + 2.0) * 0.5)
		draw_rect(Rect2(ex, ey, 14.0, emb_h + 2.0), border_c, true)
		for si in range(M.RAINBOW_STRIPES.size()):
			var sc: Color = M.RAINBOW_STRIPES[si]
			draw_rect(Rect2(ex + 1.0 + float(si) * 3.0, ey + 1.0, 3.0, emb_h), Color(sc.r, sc.g, sc.b, alpha), true)

		var f := M.get_body_font()
		if f != null and alpha > 0.30:
			var label_full := "MAIVALLEY MILLENNIUM TERMINAL"
			var label_short := "MAIVALLEY TERMINAL"
			var max_lbl_w := maxf(60.0, (sx1 - 28.0) - (ex + 22.0))
			var use_lbl := label_full if M.measure_text_px(label_full, 12) <= max_lbl_w else label_short
			var ink_c := Color(M.COL_PRINT.r, M.COL_PRINT.g, M.COL_PRINT.b, alpha)
			M.draw_text(self, f, Vector2(ex + 20.0, M.text_baseline_y(sy1, chin_h, 12)), M.fit_text_px(use_lbl, max_lbl_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, ink_c)

		# Recessed power LED well + glowing #4FD07A LED
		var led_x := roundf(sx1 - 10.0)
		var led_y := roundf(chin_mid - 3.0)
		draw_rect(Rect2(led_x - 2.0, led_y - 2.0, 10.0, 10.0), Color(M.COL_LO.r, M.COL_LO.g, M.COL_LO.b, alpha), true)
		draw_rect(Rect2(led_x - 1.0, led_y - 1.0, 8.0, 8.0), Color(M.COL_LINE.r, M.COL_LINE.g, M.COL_LINE.b, alpha), true)
		draw_rect(Rect2(led_x, led_y, 6.0, 6.0), Color(M.COL_LED.r, M.COL_LED.g, M.COL_LED.b, alpha), true)
		draw_rect(Rect2(led_x + 1.0, led_y + 1.0, 2.0, 1.0), Color(0.847, 1.0, 0.894, alpha), true)


func _build_terminal_lines() -> Array[String]:
	var pref := get_preferred_slot()
	var has_valid := not pref.is_empty() and String(pref.get("status", "corrupt")) != "corrupt"
	var line3 := "本地存档 · 空闲槽位已就绪"
	var line4 := "海湾航站 · 实时潮汐已同步"
	if has_valid:
		var isl_nm := String(pref.get("island_name", "MaiValley")).strip_edges()
		if isl_nm.is_empty():
			isl_nm = "MaiValley"
		line3 = "本地存档 · %s" % isl_nm
		line4 = "%s航站 · 实时潮汐已同步" % ("湖区" if bool(pref.get("is_lake", false)) else "海岛")
	return [
		"像素视口与光影管线已就绪",
		"四季天象与环境音景已校准",
		line3,
		line4,
	]


static var _semver_rx: RegEx = null


static func _resolve_release_version_label(raw_override: String = "__PROJECT__") -> String:
	var raw := raw_override
	if raw == "__PROJECT__":
		raw = String(ProjectSettings.get_setting("application/config/version", ""))
	raw = raw.strip_edges()
	if raw.is_empty():
		return ""
	if _semver_rx == null:
		_semver_rx = RegEx.new()
		_semver_rx.compile("^v?\\d+\\.\\d+(?:\\.\\d+)?$")
	if _semver_rx.search(raw) == null:
		return ""
	return "v" + raw.trim_prefix("v")


func _draw_terminal_contents(f: Font, scr_r: Rect2) -> void:
	# Warm charcoal screen background + crisp 2px horizontal scanlines
	draw_rect(scr_r, COL_CRT_BG, true)
	var sy := scr_r.position.y + 2.0
	while sy < scr_r.end.y - 1.0:
		draw_rect(Rect2(scr_r.position.x, sy, scr_r.size.x, 2.0), COL_CRT_SCAN, true)
		sy += 4.0

	# Subtle inner CRT bezel shadow
	draw_rect(Rect2(scr_r.position.x, scr_r.position.y, scr_r.size.x, 2.0), COL_CRT_RIM_DARK, true)
	draw_rect(Rect2(scr_r.position.x, scr_r.position.y, 2.0, scr_r.size.y), COL_CRT_RIM_DARK, true)

	var tl := _compute_terminal_layout(scr_r)
	var ix: float = float(tl["ix"])
	var iw: float = float(tl["iw"])
	var hdr_r: Rect2 = tl["hdr_r"] as Rect2
	var sep_y: float = float(tl["sep_y"])

	# Header Bar: 4-stripe mini emblem + "MAIVALLEY" + optional semver release tag
	var ew := M.draw_rainbow_emblem(self, Vector2(ix, roundf(hdr_r.position.y + (hdr_r.size.y - 12.0) * 0.5)), 10.0)
	var ver_s := _resolve_release_version_label()
	var ver_w := M.measure_text_px(ver_s, 12) if not ver_s.is_empty() else 0.0
	var os_title := "MAIVALLEY"
	var os_avail := maxf(80.0, iw - ew - 10.0 - (ver_w + 8.0 if ver_w > 0.0 else 0.0))
	M.draw_text(self, f, Vector2(ix + ew + 8.0, M.text_baseline_y(hdr_r.position.y, hdr_r.size.y, 12)), M.fit_text_px(os_title, os_avail, 12), HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, COL_CRT_TEXT)
	if not ver_s.is_empty():
		M.draw_text(self, f, Vector2(roundf(ix + iw - ver_w), M.text_baseline_y(hdr_r.position.y, hdr_r.size.y, 12)), ver_s, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, COL_CRT_MINT)
	draw_rect(Rect2(ix, sep_y, iw, 1.0), COL_CRT_RIM_HI, true)

	# 4 diagnostic lines: live staged [..] -> [OK] check-off while Web builds, or timed choreography on Desktop
	var diag_lines := _build_terminal_lines()
	var diag_rects: Array = tl["diag_rects"] as Array
	var pill_w: float = float(tl["pill_w"])
	var pill_h: float = float(tl["pill_h"])
	var use_live_staged := (not world_vista_ready) and _staged_progress_active
	var dot_tick := int(floorf((boot_elapsed_s + _terminal_wait_s) * 4.0)) % 3
	var work_pill_txt := "." if dot_tick == 0 else (".." if dot_tick == 1 else "...")
	for i in range(mini(diag_lines.size(), diag_rects.size())):
		var dr: Rect2 = diag_rects[i] as Rect2
		var pr := Rect2(ix, roundf(dr.position.y + (dr.size.y - pill_h) * 0.5), pill_w, pill_h)
		var txt_x := roundf(pr.end.x + 8.0)
		var txt_w := maxf(40.0, (ix + iw) - txt_x)
		if use_live_staged:
			var is_done := i < _staged_boot_stage
			var is_curr := i == _staged_boot_stage
			var row_txt := diag_lines[i]
			if not is_done:
				row_txt = row_txt.trim_suffix("已就绪").trim_suffix("已校准").trim_suffix("已同步")
			if is_done:
				M._draw_round_box(self, pr, COL_CRT_OK_BG, M.COL_LED, 1, 4)
				M.draw_text(self, f, Vector2(pr.position.x, M.text_baseline_y(pr.position.y, pr.size.y, 12)), "OK", HORIZONTAL_ALIGNMENT_CENTER, pr.size.x, 12, COL_CRT_MINT)
				M.draw_text(self, f, Vector2(txt_x, M.text_baseline_y(dr.position.y, dr.size.y, 12)), M.fit_text_px(row_txt, txt_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, COL_CRT_TEXT)
			elif is_curr:
				M._draw_round_box(self, pr, COL_CRT_WORK_BG, COL_CRT_AMBER, 1, 4)
				M.draw_text(self, f, Vector2(pr.position.x, M.text_baseline_y(pr.position.y, pr.size.y, 12)), work_pill_txt, HORIZONTAL_ALIGNMENT_CENTER, pr.size.x, 12, COL_CRT_AMBER)
				M.draw_text(self, f, Vector2(txt_x, M.text_baseline_y(dr.position.y, dr.size.y, 12)), M.fit_text_px(row_txt, txt_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, COL_CRT_TEXT)
			else:
				M._draw_round_box(self, pr, COL_CRT_TRACK, COL_CRT_RIM_HI, 1, 4)
				M.draw_text(self, f, Vector2(pr.position.x, M.text_baseline_y(pr.position.y, pr.size.y, 12)), "--", HORIZONTAL_ALIGNMENT_CENTER, pr.size.x, 12, COL_CRT_DIM)
				M.draw_text(self, f, Vector2(txt_x, M.text_baseline_y(dr.position.y, dr.size.y, 12)), M.fit_text_px(row_txt, txt_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, COL_CRT_DIM)
		else:
			if boot_elapsed_s < DIAG_REVEAL_TIMES[i]:
				continue
			M._draw_round_box(self, pr, COL_CRT_OK_BG, M.COL_LED, 1, 4)
			M.draw_text(self, f, Vector2(pr.position.x, M.text_baseline_y(pr.position.y, pr.size.y, 12)), "OK", HORIZONTAL_ALIGNMENT_CENTER, pr.size.x, 12, COL_CRT_MINT)
			M.draw_text(self, f, Vector2(txt_x, M.text_baseline_y(dr.position.y, dr.size.y, 12)), M.fit_text_px(diag_lines[i], txt_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, COL_CRT_TEXT)

	# Bottom section: live stage status + percentage + 12-segment pixel progress bar + "点击跳过"
	var prompt_r: Rect2 = tl["prompt_r"] as Rect2
	var bar_r: Rect2 = tl["bar_r"] as Rect2
	var skip_r: Rect2 = tl["skip_r"] as Rect2
	var skip_txt: String = String(tl["skip_txt"])
	var frac := clampf(boot_elapsed_s / maxf(0.01, T_TERMINAL_END), 0.0, 1.0)
	if use_live_staged:
		frac = clampf(maxf(0.04, _staged_boot_progress), 0.04, 0.98)
	elif not world_vista_ready:
		frac = minf(frac, 0.92)
	var pct_i := clampi(int(roundf(frac * 100.0)), 1, 99 if not world_vista_ready else 100)
	var prompt_s := "正在显影像素场景"
	if use_live_staged:
		var lbl_now := _staged_boot_label if not _staged_boot_label.is_empty() else "正在准备海湾"
		prompt_s = "%s · %d%%" % [lbl_now, pct_i]
	var prompt_avail := maxf(80.0, iw - 14.0)
	var fitted_prompt := M.fit_text_px(prompt_s, prompt_avail, 12)
	M.draw_text(self, f, Vector2(ix, M.text_baseline_y(prompt_r.position.y, prompt_r.size.y, 12)), fitted_prompt, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, COL_CRT_MINT)
	var blink_on := int(floorf((boot_elapsed_s + _terminal_wait_s) * 5.0)) % 2 == 0
	if blink_on:
		var cx := roundf(ix + M.measure_text_px(fitted_prompt, 12) + 4.0)
		if cx + 6.0 <= ix + iw:
			draw_rect(Rect2(cx, prompt_r.position.y + 3.0, 6.0, 10.0), COL_CRT_MINT, true)

	# 12-segment green pixel progress bar (with pulsing active leading segment during staged load)
	M._draw_round_box(self, bar_r, COL_CRT_RIM_DARK, COL_CRT_RIM_HI, 1, 3)
	var seg_count := 12
	var lit_segs := int(floorf(frac * float(seg_count))) if use_live_staged else int(roundf(frac * float(seg_count)))
	if use_live_staged:
		lit_segs = clampi(lit_segs, 1, seg_count - 1)
	var seg_gap := 2.0
	var inner_w := bar_r.size.x - 6.0
	var seg_w := maxf(4.0, floorf((inner_w - float(seg_count - 1) * seg_gap) / float(seg_count)))
	for si in range(seg_count):
		var sx := roundf(bar_r.position.x + 3.0 + float(si) * (seg_w + seg_gap))
		if sx + seg_w > bar_r.end.x - 2.0:
			break
		var sr := Rect2(sx, bar_r.position.y + 3.0, seg_w, maxf(4.0, bar_r.size.y - 6.0))
		if si < lit_segs:
			draw_rect(sr, M.COL_METER, true)
			draw_rect(Rect2(sr.position.x, sr.position.y, sr.size.x, 1.0), COL_CRT_MINT, true)
		elif use_live_staged and si == lit_segs and blink_on:
			draw_rect(sr, COL_CRT_OK_BG, true)
			draw_rect(Rect2(sr.position.x, sr.position.y, sr.size.x, 1.0), COL_CRT_AMBER, true)
		else:
			draw_rect(sr, COL_CRT_TRACK, true)

	# Bottom-right skip prompt
	M.draw_text(self, f, Vector2(skip_r.position.x, M.text_baseline_y(skip_r.position.y, skip_r.size.y, 12)), skip_txt, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, COL_CRT_DIM)


func _draw_settled_on_canvas(ci: CanvasItem) -> void:
	if not is_open:
		return
	if _layout_dirty or _layout_vp_size != size:
		_compute_layout()
	var f := M.get_body_font()
	if f == null:
		return

	# 1. Top-Right Frameless Floating Monumental Wordmark B (zero chassis/plaque box; 3D Robin perches on `i`)
	if TitleWordmarkTex != null and _wordmark_rect.has_area():
		ci.draw_texture_rect(TitleWordmarkTex, _wordmark_rect, false)

	# 2. Bottom-Right Tactile Keycap Menu Panel (strictly ONE Coral primary CTA!)
	var mn := _menu_rect
	M.draw_chassis(ci, mn, true, M.COL_PANEL)

	var pri_spec := _primary_cta_spec()
	var pri_r := _btn_primary_rect
	var pri_lbl := _transition_msg if (_transition_pending and not _transition_msg.is_empty()) else String(pri_spec.get("label", "开启新家园"))
	var pri_ic := String(pri_spec.get("icon", "sparkle"))
	var can_act := not _transition_pending and not _overlay_covered
	M.draw_icon_keycap(
		ci,
		pri_r,
		pri_ic,
		pri_lbl,
		"locked" if _transition_pending else "coral",
		can_act and _kstate.is_pressed("primary"),
		can_act and _kstate.is_hovered("primary")
	)

	var saves_r := _btn_saves_rect
	var saves_lbl := _saves_btn_label()
	var saves_ic := "folder" if get_saved_count() <= 0 else "save_card"
	M.draw_icon_keycap(
		ci,
		saves_r,
		"" if saves_r.size.x < 82.0 else saves_ic,
		saves_lbl,
		"locked" if _transition_pending else "normal",
		can_act and _kstate.is_pressed("saves"),
		can_act and _kstate.is_hovered("saves")
	)

	var set_r := _btn_settings_rect
	M.draw_icon_keycap(
		ci,
		set_r,
		"" if set_r.size.x < 58.0 else "sliders",
		"设置",
		"locked" if _transition_pending else "normal",
		can_act and _kstate.is_pressed("settings"),
		can_act and _kstate.is_hovered("settings")
	)

	if _btn_quit_rect.has_area():
		var quit_r := _btn_quit_rect
		M.draw_icon_keycap(
			ci,
			quit_r,
			"" if quit_r.size.x < 58.0 else "logout",
			"退出",
			"locked" if _transition_pending else "normal",
			can_act and _kstate.is_pressed("quit"),
			can_act and _kstate.is_hovered("quit")
		)

	# Restrained bottom-left loading pill when user skipped early on non-Web builds (Web uses compositor #mv-busy-pill)
	if not world_vista_ready and _staged_progress_active and not _is_web_ui() and not _overlay_covered:
		var pct_s := clampi(int(roundf(clampf(_staged_boot_progress, 0.04, 0.98) * 100.0)), 1, 99)
		var pill_lbl := "%s · %d%%" % [_staged_boot_label if not _staged_boot_label.is_empty() else "准备海湾画面", pct_s]
		var pill_w_s := clampf(M.measure_text_px(pill_lbl, 12) + 26.0, 110.0, maxf(110.0, _menu_rect.position.x - 24.0))
		if pill_w_s < _menu_rect.position.x - 16.0:
			var pr_s := Rect2(14.0, roundf(size.y - 14.0 - 26.0), pill_w_s, 26.0)
			M.draw_chassis(ci, pr_s, false, M.COL_PANEL)
			ci.draw_rect(Rect2(pr_s.position.x + 8.0, roundf(pr_s.position.y + 10.0), 6.0, 6.0), M.COL_LED, true)
			M.draw_text(ci, f, Vector2(pr_s.position.x + 19.0, M.text_baseline_y(pr_s.position.y, pr_s.size.y, 12)), M.fit_text_px(pill_lbl, pill_w_s - 25.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, M.COL_INK)
