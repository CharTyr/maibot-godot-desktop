extends Node
class_name IsleCameraRig
## Native MaiValley RimWorld-Style Free-Roaming HD-2D Camera Rig (process_priority = +10).
## - Free camera by default (NOT glued to the player avatar!):
##     * WASD / Arrow keys / Middle-Mouse drag pan smoothly across the island (or room indoors)
##     * Q / E / , / . / Right-Mouse drag (>6px) preserve MaiValley's iconic ±18° horizontal oblique peek
##     * Mouse wheel zooms in strict integer pixel scales (1x..6x) locking 16.0 px/m with zero mixels
##     * Home / HUD recenter smoothly flies back to the player avatar (optional follow toggle; any manual pan detaches!)
## - Emits camera_moved_acre(acre) to stream terrain around the camera.

const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")

signal camera_moved_acre(acre: Vector2i)
signal camera_zoom_changed(pixel_scale_step: int, zoom_scale: float)
signal follow_actor_changed(following: bool)
signal overhead_view_changed(active: bool)

const TEXEL_STEP_M: float = 1.0 / 16.0
const BASE_PITCH_DEG: float = -28.5
const OVERHEAD_PITCH_DEG: float = -75.0
const MAX_PEEK_YAW_DEG: float = 18.0
const HARBOR_GROUP_PHOTO_MIN_W_M: float = 26.5
const HARBOR_GROUP_PHOTO_MIN_H_M: float = 17.2
const HARBOR_GROUP_PHOTO_TARGET: Vector3 = Vector3(
	IsleTileMapScript.ORIGIN_X + 113.0,
	1.15,
	IsleTileMapScript.ORIGIN_Z + 100.65
) # World (1.0, 1.15, 4.65): frames all 48 stage slots + Tidewater Cafe + Clock Tower + 7.6..9.0m fireworks crowns!
const HARBOR_GROUP_PHOTO_PITCH_DEG: float = -28.5
const HARBOR_GROUP_PHOTO_YAW_DEG: float = 0.0
const PAN_SPEED_MPS: float = 15.5
const PAN_FAST_MPS: float = 26.0
const AUTO_FOLLOW_IDLE_SEC: float = 12.0
const AUTO_RETURN_LERP_SPEED: float = 4.5
const NORMAL_LERP_SPEED: float = 12.0
const AUTO_RETURN_HANDOFF_DIST_M: float = 0.15

var game: Node = null
var target_actor: ValleyResidentActor = null
var world_props: Node = null
var follow_offset: Vector3 = Vector3(0.0, 1.15, 0.25)

# Free-camera state (RimWorld style: free roaming by default, optional recenter/follow)
var follow_actor: bool = false:
	set(v):
		var changed := (follow_actor != v)
		follow_actor = v
		if not v:
			_auto_returning = false
		else:
			idle_free_cam_sec = 0.0
		if changed:
			follow_actor_changed.emit(follow_actor)
var desktop_pet_paused: bool = false
var auto_follow_idle_sec: float = AUTO_FOLLOW_IDLE_SEC
var idle_free_cam_sec: float = 0.0
var _auto_returning: bool = false
var _recenter_gliding: bool = false
var auto_follow_suppressed_checker: Callable = Callable()
var stream_ground_ready: Callable
var desired_target_pos: Vector3 = Vector3.ZERO
var locked_target_pos: Vector3 = Vector3.ZERO
var current_cam_acre: Vector2i = Vector2i(-1, -1)

# Middle-mouse drag pan state
var is_mouse_panning: bool = false

# Native MaiValley left/right oblique yaw peek state (±18°)
var base_yaw_deg: float = 0.0
var latched_yaw_offset_deg: float = 0.0
var drag_yaw_offset_deg: float = 0.0
var current_yaw_offset_deg: float = 0.0
var is_mouse_peeking: bool = false
var mouse_peek_button: int = 0
var max_peek_limit_deg: float = MAX_PEEK_YAW_DEG
var follow_bounds_rect: Rect2 = Rect2()
var outdoor_bounds_rect: Rect2 = Rect2()
var pitch_override_deg: float = BASE_PITCH_DEG
var overhead_view_active: bool = false
var current_pitch_deg: float = BASE_PITCH_DEG
var indoor_mode: bool = false
var harbor_group_photo_framing: bool = false
var shop_framing := false
var shop_framing_min_w_px: float = 496.0
var indoor_fit_w_px: float = 0.0
var indoor_fit_h_px: float = 0.0
var indoor_target_y: float = 1.25

# Strict integer pixel-scale zoom (zero mixels, zero zoom boiling)
const DEFAULT_OUTDOOR_ZOOM_REF: float = 4.0 # Resolves to _min_pixel_scale() (farthest view distance) across all window sizes
var pixel_scale_step: int = 2
var zoom_scale: float = 2.0
var target_zoom_scale: float = 2.0
var _desired_zoom_ref: float = DEFAULT_OUTDOOR_ZOOM_REF
var _last_base_pixel_scale: int = -1
var _last_window_size: Vector2i = Vector2i(-1, -1)

var last_screen_drift_px: float = 0.0
var _last_synced_yaw_deg: float = -999.0
var _last_synced_pitch_deg: float = -999.0
var _last_pushed_pos: Vector3 = Vector3(99999.0, 99999.0, 99999.0)
var _last_pushed_yaw: float = -999.0
var _last_pushed_pitch: float = -999.0
var _last_pushed_zoom: float = -1.0
var _last_pushed_step: int = -1
var _magnify_accum: float = 0.0
var _last_magnify_ms: int = 0
var _pan_zoom_accum: float = 0.0
var _last_pan_zoom_ms: int = 0
var _last_pan_zoom_step_ms: int = 0
const MAGNIFY_STEP_LOG: float = 0.13
const MAGNIFY_RESET_MS: int = 360
const PAN_ZOOM_STEP: float = 0.95
const PAN_ZOOM_RESET_MS: int = 320
const PAN_ZOOM_COOLDOWN_MS: int = 85
const PAN_AFTER_MAGNIFY_GUARD_MS: int = 150


func _ready() -> void:
	process_priority = 10


func setup(p_game: Node, p_actor: ValleyResidentActor, p_world_props: Node = null) -> void:
	game = p_game
	target_actor = p_actor
	world_props = p_world_props
	_auto_returning = false
	_recenter_gliding = false
	idle_free_cam_sec = 0.0
	follow_actor = false
	base_yaw_deg = 0.0
	latched_yaw_offset_deg = 0.0
	drag_yaw_offset_deg = 0.0
	current_yaw_offset_deg = 0.0
	overhead_view_active = false
	current_pitch_deg = BASE_PITCH_DEG
	_desired_zoom_ref = DEFAULT_OUTDOOR_ZOOM_REF
	pixel_scale_step = _resolve_step_for_zoom(_desired_zoom_ref)
	_sync_zoom_scale_from_step()
	if target_actor != null and is_instance_valid(target_actor):
		snap_immediate(target_actor.current_anchor_pos)


func _get_base_scale(win_size: Vector2 = Vector2.ZERO) -> int:
	if game != null and game.has_method("get_base_pixel_scale"):
		return int(game.call("get_base_pixel_scale", win_size))
	return 4


func _active_window_size() -> Vector2:
	if game != null and game.has_method("_get_active_window_size"):
		var ws: Vector2 = game.call("_get_active_window_size")
		if ws.x > 64.0 and ws.y > 64.0:
			return ws
	if get_viewport() != null:
		var vs := get_viewport().get_visible_rect().size
		if vs.x > 64.0 and vs.y > 64.0:
			return vs
	return Vector2(1320.0, 828.0)


func _min_pixel_scale() -> int:
	var min_s := 2
	if shop_framing:
		var win_sz_s := _active_window_size()
		var shop_s := int(floorf(win_sz_s.x / maxf(shop_framing_min_w_px, 240.0)))
		min_s = clampi(mini(shop_s, _get_base_scale()), 1, _max_pixel_scale())
	if indoor_mode and indoor_fit_w_px > 1.0 and indoor_fit_h_px > 1.0:
		# Allow zooming out to frame the entire room panoramically, while NEVER forcing small rooms
		# above _get_base_scale() (which previously cancelled out perceived room growth on screen!).
		var win_sz := _active_window_size()
		var fit_s := int(floorf(minf(win_sz.x / indoor_fit_w_px, win_sz.y / indoor_fit_h_px)))
		var fit_clamped := clampi(mini(fit_s, _get_base_scale()), 1, _max_pixel_scale())
		return mini(min_s, fit_clamped) if shop_framing else fit_clamped
	return min_s


func _max_pixel_scale() -> int:
	return 8


func _min_zoom_ref() -> float:
	return float(_get_base_scale()) / float(_max_pixel_scale())


func _max_zoom_ref() -> float:
	return maxf(DEFAULT_OUTDOOR_ZOOM_REF, float(_get_base_scale()) / float(maxi(1, _min_pixel_scale())))


func default_outdoor_zoom() -> float:
	return float(_get_base_scale()) / float(maxi(1, _min_pixel_scale()))


func _resolve_step_for_zoom(z: float) -> int:
	var base_s := _get_base_scale()
	var s := int(roundf(float(base_s) / maxf(z, maxf(0.05, _min_zoom_ref()))))
	if shop_framing and game != null and game.has_method("_get_active_window_size"):
		# Keep full Manager Cabin showroom (including overhanging side doorways & signs) framed with strict integer pixel_scale.
		var win_sz: Vector2 = game.call("_get_active_window_size")
		if win_sz.x > 64.0 and z >= 0.99:
			while s > 1 and (win_sz.x / float(s)) < shop_framing_min_w_px:
				s -= 1
	return clampi(s, _min_pixel_scale(), _max_pixel_scale())


func _sync_zoom_scale_from_step() -> void:
	var base_s := float(_get_base_scale())
	zoom_scale = base_s / float(maxi(1, pixel_scale_step))
	target_zoom_scale = zoom_scale


func set_move_direction_xz(_dir_xz: Vector2) -> void:
	# Free camera does NOT shift when the avatar walks!
	pass


func notify_user_activity() -> void:
	idle_free_cam_sec = 0.0


func is_auto_returning() -> bool:
	return _auto_returning


func _detach_follow_and_anchor_if_gliding(always_anchor: bool = false) -> void:
	var was_gliding := follow_actor or _auto_returning or _recenter_gliding
	_auto_returning = false
	_recenter_gliding = false
	idle_free_cam_sec = 0.0
	follow_actor = false
	if always_anchor or was_gliding:
		desired_target_pos = locked_target_pos


func set_follow_actor(enabled: bool) -> void:
	_auto_returning = false
	_recenter_gliding = enabled
	idle_free_cam_sec = 0.0
	follow_actor = enabled
	if enabled and target_actor != null and is_instance_valid(target_actor):
		desired_target_pos = _target_for_actor()
	elif not enabled:
		## Live-2: immediately anchor desired_target_pos when detaching follow so a mid-walk
		## free-camera switch has 0.000m residual lerp drift.
		desired_target_pos = locked_target_pos


func fly_to_player_and_follow() -> void:
	if target_actor == null or not is_instance_valid(target_actor):
		return
	_auto_returning = false
	_recenter_gliding = true
	idle_free_cam_sec = 0.0
	follow_actor = true
	desired_target_pos = _target_for_actor()


func recenter_on_player(toggle_follow: bool = false) -> void:
	if target_actor == null or not is_instance_valid(target_actor):
		return
	_auto_returning = false
	idle_free_cam_sec = 0.0
	if toggle_follow:
		if follow_actor:
			_recenter_gliding = false
			follow_actor = false
			desired_target_pos = locked_target_pos
			return
		follow_actor = true
	_recenter_gliding = true
	desired_target_pos = _target_for_actor()


func focus_world_pos(world_pos: Vector3, immediate: bool = false) -> void:
	## Smoothly pans (or snaps) the free camera to frame a world position (e.g. building placement preview).
	idle_free_cam_sec = 0.0
	follow_actor = false
	_recenter_gliding = not immediate
	var t := Vector3(world_pos.x, follow_offset.y, world_pos.z + follow_offset.z)
	desired_target_pos = _clamp_camera_target(t)
	if immediate:
		locked_target_pos = desired_target_pos
		_push_to_game(true, 0.016, true)
		_check_camera_acre_change()


func _has_text_input_focus() -> bool:
	var vp := get_viewport()
	if vp != null:
		var fc := vp.gui_get_focus_owner()
		if fc is LineEdit or fc is TextEdit:
			return true
	var ik: Variant = game.get("isle_kernel") if game != null else null
	if ik == null:
		ik = get_parent()
	var uir: Variant = ik.get("ui_root") if ik != null else null
	if uir != null:
		if uir.has_method("is_harbor_chat_focused") and bool(uir.call("is_harbor_chat_focused")):
			return true
		if uir.has_method("get_ui_viewport"):
			var uvp: Viewport = uir.call("get_ui_viewport") as Viewport
			if uvp != null:
				var ufc := uvp.gui_get_focus_owner()
				if ufc is LineEdit or ufc is TextEdit:
					return true
	return false


func pan_by_input(dir_xz: Vector2, fast: bool, delta: float) -> void:
	if dir_xz.length_squared() < 0.0001 or delta <= 0.0:
		return
	if _has_text_input_focus():
		return
	_detach_follow_and_anchor_if_gliding(false)
	var yaw_rad := deg_to_rad(base_yaw_deg + current_yaw_offset_deg)
	var right_v := Vector2(cos(yaw_rad), -sin(yaw_rad))
	var fwd_v := Vector2(sin(yaw_rad), cos(yaw_rad))
	var n := dir_xz.normalized()
	var world_d := (right_v * n.x + fwd_v * n.y).normalized()
	var spd := (PAN_FAST_MPS if fast else PAN_SPEED_MPS) * clampf(zoom_scale, 0.55, 1.35)
	if indoor_mode:
		spd *= 0.55
	desired_target_pos.x += world_d.x * spd * delta
	desired_target_pos.z += world_d.y * spd * delta
	desired_target_pos = _clamp_camera_target(desired_target_pos)


func begin_mouse_pan() -> void:
	is_mouse_panning = true
	_detach_follow_and_anchor_if_gliding(true)


func update_mouse_pan(rel_px: Vector2) -> void:
	if not is_mouse_panning:
		return
	if follow_actor or _auto_returning or _recenter_gliding:
		_detach_follow_and_anchor_if_gliding(true)
	else:
		idle_free_cam_sec = 0.0
	var yaw_rad := deg_to_rad(base_yaw_deg + current_yaw_offset_deg)
	var right_v := Vector2(cos(yaw_rad), -sin(yaw_rad))
	var fwd_v := Vector2(sin(yaw_rad), cos(yaw_rad))
	var scale_m := 0.024 * clampf(zoom_scale, 0.45, 1.38)
	if indoor_mode:
		scale_m *= 0.72
	var z_comp := clampf(0.70 / maxf(sin(absf(deg_to_rad(current_pitch_deg))), 0.35), 1.0, 1.50)
	var delta_xz := right_v * (-rel_px.x * scale_m) + fwd_v * (-rel_px.y * scale_m * z_comp)
	desired_target_pos.x += delta_xz.x
	desired_target_pos.z += delta_xz.y
	desired_target_pos = _clamp_camera_target(desired_target_pos)


func end_mouse_pan() -> void:
	is_mouse_panning = false
	idle_free_cam_sec = 0.0


func set_indoor_constraints(bounds_rect: Rect2, peek_limit: float = 14.0, zoom_target: float = 1.0, pitch_deg: float = BASE_PITCH_DEG, target_y: float = 1.25, p_shop_framing: bool = false, p_shop_min_w_px: float = 496.0, p_fit_w_px: float = 0.0, p_fit_h_px: float = 0.0) -> void:
	harbor_group_photo_framing = false
	if overhead_view_active:
		overhead_view_active = false
		overhead_view_changed.emit(false)
	shop_framing = p_shop_framing
	shop_framing_min_w_px = maxf(240.0, p_shop_min_w_px)
	indoor_fit_w_px = maxf(0.0, p_fit_w_px)
	indoor_fit_h_px = maxf(0.0, p_fit_h_px)
	indoor_mode = true
	idle_free_cam_sec = 0.0
	follow_actor = false
	follow_bounds_rect = bounds_rect
	max_peek_limit_deg = clampf(peek_limit, 6.0, MAX_PEEK_YAW_DEG)
	pitch_override_deg = pitch_deg
	current_pitch_deg = pitch_deg
	indoor_target_y = target_y
	latched_yaw_offset_deg = clampf(latched_yaw_offset_deg, -max_peek_limit_deg, max_peek_limit_deg)
	drag_yaw_offset_deg = 0.0
	_desired_zoom_ref = clampf(zoom_target, _min_zoom_ref(), _max_zoom_ref())
	pixel_scale_step = _resolve_step_for_zoom(_desired_zoom_ref)
	_sync_zoom_scale_from_step()
	_last_base_pixel_scale = _get_base_scale()
	var win_now := _active_window_size()
	_last_window_size = Vector2i(int(roundf(win_now.x)), int(roundf(win_now.y)))


func clear_indoor_constraints(restore_zoom: float = DEFAULT_OUTDOOR_ZOOM_REF, restore_peek: float = 0.0) -> void:
	harbor_group_photo_framing = false
	if overhead_view_active:
		overhead_view_active = false
		overhead_view_changed.emit(false)
	shop_framing = false
	indoor_fit_w_px = 0.0
	indoor_fit_h_px = 0.0
	indoor_mode = false
	idle_free_cam_sec = 0.0
	follow_actor = false
	follow_bounds_rect = Rect2()
	max_peek_limit_deg = MAX_PEEK_YAW_DEG
	pitch_override_deg = BASE_PITCH_DEG
	current_pitch_deg = BASE_PITCH_DEG
	latched_yaw_offset_deg = clampf(restore_peek, -MAX_PEEK_YAW_DEG, MAX_PEEK_YAW_DEG)
	drag_yaw_offset_deg = 0.0
	_desired_zoom_ref = clampf(restore_zoom, _min_zoom_ref(), _max_zoom_ref())
	pixel_scale_step = _resolve_step_for_zoom(_desired_zoom_ref)
	_sync_zoom_scale_from_step()
	_last_base_pixel_scale = _get_base_scale()
	_last_window_size = Vector2i(-1, -1)


func step_peek_yaw(dir_step: int, fine: bool = true) -> void:
	## Step MaiValley left/right oblique peek angle: -1 (left), +1 (right), 0 (re-center).
	idle_free_cam_sec = 0.0
	var limit_deg := minf(15.0 if fine else MAX_PEEK_YAW_DEG, max_peek_limit_deg)
	var step_deg := 5.0 if fine else minf(15.0, max_peek_limit_deg)
	if dir_step == 0:
		latched_yaw_offset_deg = 0.0
		drag_yaw_offset_deg = 0.0
	else:
		latched_yaw_offset_deg = clampf(
			snappedf(latched_yaw_offset_deg + float(dir_step) * step_deg, step_deg),
			-limit_deg,
			limit_deg
		)


func set_peek_yaw_immediate(offset_deg: float) -> void:
	idle_free_cam_sec = 0.0
	var c := clampf(offset_deg, -max_peek_limit_deg, max_peek_limit_deg)
	latched_yaw_offset_deg = c
	drag_yaw_offset_deg = 0.0
	current_yaw_offset_deg = c
	_push_to_game(true, 0.016)


func begin_mouse_peek(btn: int) -> void:
	idle_free_cam_sec = 0.0
	is_mouse_peeking = true
	mouse_peek_button = btn


func update_mouse_peek_dx(rel_x: float) -> void:
	if not is_mouse_peeking:
		return
	idle_free_cam_sec = 0.0
	var edge_ratio := absf(latched_yaw_offset_deg + drag_yaw_offset_deg) / maxf(max_peek_limit_deg, 1.0)
	var soft_gain := lerpf(0.11, 0.035, clampf(edge_ratio, 0.0, 1.0))
	drag_yaw_offset_deg = clampf(
		drag_yaw_offset_deg - rel_x * soft_gain,
		-max_peek_limit_deg - latched_yaw_offset_deg,
		max_peek_limit_deg - latched_yaw_offset_deg
	)


func end_mouse_peek(latch_shift: bool = false) -> void:
	if not is_mouse_peeking:
		return
	idle_free_cam_sec = 0.0
	is_mouse_peeking = false
	mouse_peek_button = 0
	if latch_shift:
		var raw_latch := clampf(latched_yaw_offset_deg + drag_yaw_offset_deg, -max_peek_limit_deg, max_peek_limit_deg)
		latched_yaw_offset_deg = 0.0 if absf(raw_latch) < 2.5 else clampf(snappedf(raw_latch, 5.0), -max_peek_limit_deg, max_peek_limit_deg)
		drag_yaw_offset_deg = 0.0


func step_zoom(dir_step: int) -> void:
	# dir_step = -1 (wheel up / zoom in) increments integer pixel_scale_step; +1 (wheel down / zoom out) decrements it.
	harbor_group_photo_framing = false
	idle_free_cam_sec = 0.0
	var next_step := clampi(pixel_scale_step - dir_step, _min_pixel_scale(), _max_pixel_scale())
	if next_step == pixel_scale_step:
		return
	pixel_scale_step = next_step
	_sync_zoom_scale_from_step()
	_desired_zoom_ref = zoom_scale
	desired_target_pos = _clamp_camera_target(desired_target_pos)
	_push_to_game(true, 0.016)
	camera_zoom_changed.emit(pixel_scale_step, zoom_scale)


func apply_magnify_gesture(factor: float) -> int:
	## Smooth macOS trackpad pinch-to-zoom across discrete integer pixel scales:
	## factor > 1.0 (pinch out) zooms IN; factor < 1.0 (pinch in) zooms OUT.
	## Coalesces multi-step pinches into a single SubViewport resize!
	if factor <= 0.001 or is_equal_approx(factor, 1.0):
		return 0
	idle_free_cam_sec = 0.0
	var now_ms := Time.get_ticks_msec()
	if _last_magnify_ms > 0 and now_ms - _last_magnify_ms > MAGNIFY_RESET_MS:
		_magnify_accum = 0.0
	_last_magnify_ms = now_ms
	_pan_zoom_accum = 0.0
	_magnify_accum += log(factor)
	var raw_steps := int(_magnify_accum / MAGNIFY_STEP_LOG)
	if raw_steps == 0:
		return 0
	var prev_step := pixel_scale_step
	step_zoom(-raw_steps)
	var actual_steps := pixel_scale_step - prev_step
	if actual_steps == 0:
		_magnify_accum = 0.0
		return 0
	_magnify_accum -= float(actual_steps) * MAGNIFY_STEP_LOG
	if actual_steps != raw_steps:
		_magnify_accum = 0.0
	return actual_steps


func apply_pan_zoom_gesture(delta_y: float) -> int:
	## Smooth macOS trackpad two-finger vertical scroll across discrete integer pixel scales:
	## delta_y < 0 (WHEEL_UP) zooms IN; delta_y > 0 (WHEEL_DOWN) zooms OUT.
	## Returns net integer zoom steps taken (+1 zoom in, -1 zoom out, 0 if accumulating/cooldown/clamped).
	if absf(delta_y) <= 0.0005:
		return 0
	idle_free_cam_sec = 0.0
	var now_ms := Time.get_ticks_msec()
	if _last_magnify_ms > 0 and now_ms - _last_magnify_ms < PAN_AFTER_MAGNIFY_GUARD_MS:
		_pan_zoom_accum = 0.0
		return 0
	if _last_pan_zoom_ms > 0 and now_ms - _last_pan_zoom_ms > PAN_ZOOM_RESET_MS:
		_pan_zoom_accum = 0.0
	elif (_pan_zoom_accum > 0.0 and delta_y < 0.0) or (_pan_zoom_accum < 0.0 and delta_y > 0.0):
		_pan_zoom_accum = 0.0
	_last_pan_zoom_ms = now_ms
	_pan_zoom_accum += delta_y
	if absf(_pan_zoom_accum) < PAN_ZOOM_STEP:
		return 0
	if _last_pan_zoom_step_ms > 0 and now_ms - _last_pan_zoom_step_ms < PAN_ZOOM_COOLDOWN_MS:
		_pan_zoom_accum = clampf(_pan_zoom_accum, -PAN_ZOOM_STEP * 0.55, PAN_ZOOM_STEP * 0.55)
		return 0
	var zoom_in := (_pan_zoom_accum < 0.0)
	var prev_step := pixel_scale_step
	step_zoom(-1 if zoom_in else 1)
	_last_pan_zoom_step_ms = now_ms
	if pixel_scale_step == prev_step:
		_pan_zoom_accum = 0.0
		return 0
	if zoom_in:
		_pan_zoom_accum = clampf(_pan_zoom_accum + PAN_ZOOM_STEP, -PAN_ZOOM_STEP * 0.45, PAN_ZOOM_STEP * 0.45)
		return 1
	_pan_zoom_accum = clampf(_pan_zoom_accum - PAN_ZOOM_STEP, -PAN_ZOOM_STEP * 0.45, PAN_ZOOM_STEP * 0.45)
	return -1


func set_zoom_target(z: float, _immediate: bool = false) -> void:
	harbor_group_photo_framing = false
	idle_free_cam_sec = 0.0
	var prev_step := pixel_scale_step
	var prev_zoom := zoom_scale
	_desired_zoom_ref = clampf(z, _min_zoom_ref(), _max_zoom_ref())
	pixel_scale_step = _resolve_step_for_zoom(_desired_zoom_ref)
	_sync_zoom_scale_from_step()
	desired_target_pos = _clamp_camera_target(desired_target_pos)
	_push_to_game(true, 0.016)
	if pixel_scale_step != prev_step or not is_equal_approx(zoom_scale, prev_zoom):
		camera_zoom_changed.emit(pixel_scale_step, zoom_scale)


func get_current_yaw_deg() -> float:
	return base_yaw_deg + current_yaw_offset_deg


func get_target_pitch_deg() -> float:
	if harbor_group_photo_framing and not indoor_mode:
		return HARBOR_GROUP_PHOTO_PITCH_DEG
	if indoor_mode:
		if shop_framing:
			return pitch_override_deg
		return OVERHEAD_PITCH_DEG if overhead_view_active else pitch_override_deg
	return OVERHEAD_PITCH_DEG if overhead_view_active else BASE_PITCH_DEG


func set_overhead_view(enabled: bool, immediate: bool = false) -> void:
	if enabled and harbor_group_photo_framing:
		harbor_group_photo_framing = false
	idle_free_cam_sec = 0.0
	var changed := (overhead_view_active != enabled)
	overhead_view_active = enabled
	var eff_immediate := immediate or IsleMotionScript.is_reduced_motion() or DisplayServer.get_name() == "headless"
	if eff_immediate:
		current_pitch_deg = get_target_pitch_deg()
		_push_to_game(true, 0.016, true)
	if changed:
		overhead_view_changed.emit(overhead_view_active)


func toggle_overhead_view(immediate: bool = false) -> bool:
	set_overhead_view(not overhead_view_active, immediate)
	return overhead_view_active


func compute_harbor_group_photo_pixel_scale(win_sz_override: Vector2 = Vector2.ZERO) -> int:
	## Picks the tightest integer pixel_scale_step strictly fitting >= 26.5m x 17.2m:
	##   - 1320x828 -> 3 (covers 27.5m x 17.25m active)
	##   - 800x500  -> 1 (scale=2 only covers 15.625m vertical < 17.2m, so gracefully steps down to 1!)
	var ws := win_sz_override if (win_sz_override.x > 64.0 and win_sz_override.y > 64.0) else _active_window_size()
	var s_w := ws.x / (HARBOR_GROUP_PHOTO_MIN_W_M * 16.0)
	var s_h := ws.y / (HARBOR_GROUP_PHOTO_MIN_H_M * 16.0)
	return clampi(int(floorf(minf(s_w, s_h))), 1, _max_pixel_scale())


func capture_camera_state_snapshot() -> Dictionary:
	return {
		"follow_actor": follow_actor,
		"harbor_group_photo_framing": harbor_group_photo_framing,
		"desired_target_pos": desired_target_pos,
		"locked_target_pos": locked_target_pos,
		"base_yaw_deg": base_yaw_deg,
		"pitch_override_deg": pitch_override_deg,
		"overhead_view_active": overhead_view_active,
		"current_pitch_deg": current_pitch_deg,
		"latched_yaw_offset_deg": latched_yaw_offset_deg,
		"drag_yaw_offset_deg": drag_yaw_offset_deg,
		"current_yaw_offset_deg": current_yaw_offset_deg,
		"pixel_scale_step": pixel_scale_step,
		"desired_zoom_ref": _desired_zoom_ref,
		"zoom_scale": zoom_scale,
	}


func restore_camera_state_snapshot(snap: Dictionary, immediate: bool = false) -> void:
	if snap.is_empty():
		return
	idle_free_cam_sec = 0.0
	_auto_returning = false
	harbor_group_photo_framing = bool(snap.get("harbor_group_photo_framing", false))
	var was_follow := bool(snap.get("follow_actor", false))
	follow_actor = was_follow
	_recenter_gliding = not immediate
	if snap.has("base_yaw_deg"):
		base_yaw_deg = float(snap["base_yaw_deg"])
	if snap.has("pitch_override_deg"):
		pitch_override_deg = float(snap["pitch_override_deg"])
	if snap.has("overhead_view_active"):
		var next_ov := bool(snap["overhead_view_active"])
		var ov_changed := (overhead_view_active != next_ov)
		overhead_view_active = next_ov
		if ov_changed:
			overhead_view_changed.emit(overhead_view_active)
	if snap.has("current_pitch_deg"):
		current_pitch_deg = float(snap["current_pitch_deg"])
	latched_yaw_offset_deg = clampf(float(snap.get("latched_yaw_offset_deg", 0.0)), -max_peek_limit_deg, max_peek_limit_deg)
	drag_yaw_offset_deg = 0.0
	if snap.get("desired_target_pos") is Vector3:
		desired_target_pos = _clamp_camera_target(snap["desired_target_pos"] as Vector3)
	if snap.has("pixel_scale_step"):
		var prev_s := pixel_scale_step
		var min_s := 1 if harbor_group_photo_framing else _min_pixel_scale()
		pixel_scale_step = clampi(int(snap["pixel_scale_step"]), min_s, _max_pixel_scale())
		_sync_zoom_scale_from_step()
		_desired_zoom_ref = float(snap.get("desired_zoom_ref", zoom_scale))
		if pixel_scale_step != prev_s:
			camera_zoom_changed.emit(pixel_scale_step, zoom_scale)
	_last_base_pixel_scale = _get_base_scale()
	if immediate:
		current_yaw_offset_deg = latched_yaw_offset_deg
		locked_target_pos = desired_target_pos
		_recenter_gliding = false
		_push_to_game(true, 0.016, true)
		_check_camera_acre_change()


func apply_harbor_group_photo_preset(immediate: bool = false, win_sz_override: Vector2 = Vector2.ZERO) -> Dictionary:
	## Locks the unified Harbor Group Photo camera preset ("合影机位"):
	## yaw = 0.0 deg, pitch = -28.5 deg, anchor = HARBOR_GROUP_PHOTO_TARGET, best integer pixel scale for 26.5m x 17.2m.
	idle_free_cam_sec = 0.0
	_auto_returning = false
	follow_actor = false
	harbor_group_photo_framing = true
	_recenter_gliding = not immediate
	base_yaw_deg = HARBOR_GROUP_PHOTO_YAW_DEG
	latched_yaw_offset_deg = 0.0
	drag_yaw_offset_deg = 0.0
	pitch_override_deg = HARBOR_GROUP_PHOTO_PITCH_DEG
	var prev_s := pixel_scale_step
	pixel_scale_step = compute_harbor_group_photo_pixel_scale(win_sz_override)
	_sync_zoom_scale_from_step()
	_desired_zoom_ref = zoom_scale
	_last_base_pixel_scale = _get_base_scale()
	var win_eff := win_sz_override if (win_sz_override.x > 64.0 and win_sz_override.y > 64.0) else _active_window_size()
	_last_window_size = Vector2i(int(roundf(win_eff.x)), int(roundf(win_eff.y)))
	desired_target_pos = _clamp_camera_target(HARBOR_GROUP_PHOTO_TARGET)
	if immediate:
		current_yaw_offset_deg = 0.0
		locked_target_pos = desired_target_pos
		_push_to_game(true, 0.016, true)
		_check_camera_acre_change()
	if pixel_scale_step != prev_s:
		camera_zoom_changed.emit(pixel_scale_step, zoom_scale)
	return {
		"pixel_scale_step": pixel_scale_step,
		"zoom_scale": zoom_scale,
		"target_pos": desired_target_pos,
		"yaw_deg": HARBOR_GROUP_PHOTO_YAW_DEG,
		"pitch_deg": HARBOR_GROUP_PHOTO_PITCH_DEG,
	}


func snap_immediate(anchor_pos: Vector3) -> void:
	_auto_returning = false
	_recenter_gliding = false
	idle_free_cam_sec = 0.0
	if indoor_mode:
		desired_target_pos = _clamp_camera_target(Vector3(anchor_pos.x, indoor_target_y, anchor_pos.z + 0.15))
	else:
		desired_target_pos = _clamp_camera_target(anchor_pos + follow_offset)
	locked_target_pos = desired_target_pos
	_push_to_game(true, 0.016, true)
	_check_camera_acre_change()


func _target_for_actor() -> Vector3:
	if target_actor == null or not is_instance_valid(target_actor):
		return desired_target_pos
	if indoor_mode:
		var anchor := Vector3(target_actor.current_anchor_pos.x, indoor_target_y, target_actor.current_anchor_pos.z + 0.15)
		if shop_framing:
			# Keep both side doors in view at the default integer scale, track closely when zoomed in.
			var default_s := _resolve_step_for_zoom(1.0)
			var weight := clampf(float(pixel_scale_step - default_s), 0.0, 1.0)
			anchor.x *= lerpf(0.05, 1.0, weight)
			anchor.z *= lerpf(0.09, 1.0, weight)
			return _clamp_camera_target(anchor)
		# Nintendo soft-framed indoor camera: calm subtle breathing when the room fits inside the viewport,
		# and smooth proportional travel across the overflow span in spacious grand rooms or zoomed-in closeups!
		if indoor_fit_w_px > 1.0 and indoor_fit_h_px > 1.0 and follow_bounds_rect.has_area():
			var win_sz := _active_window_size()
			var eff_px_per_m := float(maxi(1, pixel_scale_step)) * 16.0
			var vis_w_m := win_sz.x / eff_px_per_m
			var vis_h_m := win_sz.y / eff_px_per_m
			var span_w_m := indoor_fit_w_px / 16.0
			var span_h_m := indoor_fit_h_px / 16.0
			var pitch_sin := maxf(0.38, sin(absf(deg_to_rad(pitch_override_deg))))
			var need_x := maxf(0.0, (span_w_m - vis_w_m) * 0.5)
			var need_z := maxf(0.0, ((span_h_m - vis_h_m) / pitch_sin) * 0.5)
			var half_bw := maxf(1.0, follow_bounds_rect.size.x * 0.5)
			var half_bz := maxf(1.0, follow_bounds_rect.size.y * 0.5)
			var room_c := follow_bounds_rect.get_center()
			var wx := lerpf(0.12, clampf((need_x + 0.55) / half_bw, 0.42, 1.0), smoothstep(0.0, 0.25, need_x))
			var wz := lerpf(0.12, clampf((need_z + 0.45) / half_bz, 0.38, 1.0), smoothstep(0.0, 0.25, need_z))
			anchor.x = room_c.x + (target_actor.current_anchor_pos.x - room_c.x) * wx
			anchor.z = room_c.y + (target_actor.current_anchor_pos.z - room_c.y) * wz + 0.15
		return _clamp_camera_target(anchor)
	return _clamp_camera_target(target_actor.current_anchor_pos + follow_offset)


func set_outdoor_bounds(bounds_rect: Rect2) -> void:
	## Optional compact outdoor framing rect (e.g. Mystery Tour islet) keeping the camera naturally
	## framed around the scenic island while the seamless horizon skirt covers everything beyond!
	outdoor_bounds_rect = bounds_rect
	if not indoor_mode:
		desired_target_pos = _clamp_camera_target(desired_target_pos)


func clear_outdoor_bounds() -> void:
	outdoor_bounds_rect = Rect2()
	if not indoor_mode:
		desired_target_pos = _clamp_camera_target(desired_target_pos)


func _clamp_camera_target(p: Vector3) -> Vector3:
	var out := p
	if indoor_mode and follow_bounds_rect.has_area():
		var margin_x := minf(follow_bounds_rect.size.x * 0.18, 1.8)
		var margin_z := minf(follow_bounds_rect.size.y * 0.18, 1.4)
		out.x = clampf(out.x, follow_bounds_rect.position.x + margin_x, follow_bounds_rect.end.x - margin_x)
		out.z = clampf(out.z, follow_bounds_rect.position.y + margin_z, follow_bounds_rect.end.y - margin_z)
		out.y = indoor_target_y
	elif outdoor_bounds_rect.has_area():
		out.x = clampf(out.x, outdoor_bounds_rect.position.x, outdoor_bounds_rect.end.x)
		out.z = clampf(out.z, outdoor_bounds_rect.position.y, outdoor_bounds_rect.end.y)
		out.y = follow_offset.y
	else:
		# Soft viewport-aware inset: keeps every playable beach, dock, secret cove & forest rim comfortably
		# inspectable while gently discouraging free-panning off into deep horizon margin.
		var zoom_pad := clampf((zoom_scale - 1.0) * 6.0, 0.0, 8.0)
		var pad_x := 11.0 + zoom_pad
		var pad_n := 11.0 + zoom_pad
		var pad_s := 9.0 + zoom_pad * 0.75
		var min_x := IsleTileMapScript.ORIGIN_X + pad_x
		var max_x := IsleTileMapScript.ORIGIN_X + float(IsleTileMapScript.WIDTH) * IsleTileMapScript.TILE_SIZE_M - pad_x
		var min_z := IsleTileMapScript.ORIGIN_Z + pad_n
		var max_z := IsleTileMapScript.ORIGIN_Z + float(IsleTileMapScript.HEIGHT) * IsleTileMapScript.TILE_SIZE_M - pad_s
		out.x = clampf(out.x, min_x, max_x)
		out.z = clampf(out.z, min_z, max_z)
		out.y = follow_offset.y
	return out


func resume_from_desktop_pet() -> void:
	desktop_pet_paused = false
	_last_base_pixel_scale = -1
	_last_window_size = Vector2i(-1, -1)
	_last_synced_yaw_deg = -999.0
	pixel_scale_step = _resolve_step_for_zoom(_desired_zoom_ref)
	_sync_zoom_scale_from_step()
	_push_to_game(true, 0.016)


func _is_external_auto_follow_suppressed() -> bool:
	if indoor_mode or desktop_pet_paused or is_mouse_panning or is_mouse_peeking:
		return true
	if target_actor == null or not is_instance_valid(target_actor):
		return true
	if auto_follow_suppressed_checker.is_valid():
		return bool(auto_follow_suppressed_checker.call())
	return false


func _is_auto_follow_suppressed() -> bool:
	return follow_actor or _is_external_auto_follow_suppressed()


func _begin_auto_follow_return() -> void:
	if target_actor == null or not is_instance_valid(target_actor):
		return
	idle_free_cam_sec = 0.0
	_auto_returning = true
	_recenter_gliding = true
	follow_actor = true
	desired_target_pos = _target_for_actor()


func _process(delta: float) -> void:
	if game == null or desktop_pet_paused:
		if desktop_pet_paused:
			idle_free_cam_sec = 0.0
			if _auto_returning:
				_auto_returning = false
				_recenter_gliding = false
				follow_actor = false
				desired_target_pos = locked_target_pos
		return
	delta = minf(maxf(0.0, delta), 0.1)
	if not is_mouse_peeking and absf(drag_yaw_offset_deg) > 0.005:
		drag_yaw_offset_deg = lerpf(drag_yaw_offset_deg, 0.0, 1.0 - exp(-10.0 * delta))
		if absf(drag_yaw_offset_deg) <= 0.02:
			drag_yaw_offset_deg = 0.0
	var want_yaw_off := clampf(latched_yaw_offset_deg + drag_yaw_offset_deg, -max_peek_limit_deg, max_peek_limit_deg)
	current_yaw_offset_deg = lerpf(current_yaw_offset_deg, want_yaw_off, 1.0 - exp(-12.0 * delta))
	if absf(current_yaw_offset_deg - want_yaw_off) <= 0.04:
		current_yaw_offset_deg = want_yaw_off
	var want_pitch := get_target_pitch_deg()
	if absf(current_pitch_deg - want_pitch) > 0.001:
		current_pitch_deg = lerpf(current_pitch_deg, want_pitch, 1.0 - exp(-11.0 * delta))
		if absf(current_pitch_deg - want_pitch) <= 0.03:
			current_pitch_deg = want_pitch
	var win_now := _active_window_size()
	var cur_base_s := _get_base_scale(win_now)
	var cur_win_sz := Vector2i(int(roundf(win_now.x)), int(roundf(win_now.y)))
	var resized := _last_window_size.x > 0 and cur_win_sz != _last_window_size
	var resize_zoom_changed := false
	if cur_base_s != _last_base_pixel_scale or cur_win_sz != _last_window_size:
		var prev_step := pixel_scale_step
		var prev_zoom := zoom_scale
		_last_base_pixel_scale = cur_base_s
		_last_window_size = cur_win_sz
		pixel_scale_step = compute_harbor_group_photo_pixel_scale() if (harbor_group_photo_framing and not indoor_mode) else _resolve_step_for_zoom(_desired_zoom_ref)
		_sync_zoom_scale_from_step()
		resize_zoom_changed = resized or (pixel_scale_step != prev_step) or not is_equal_approx(zoom_scale, prev_zoom)

	var ext_suppressed := _is_external_auto_follow_suppressed()
	if _auto_returning and ext_suppressed:
		_auto_returning = false
		_recenter_gliding = false
		idle_free_cam_sec = 0.0
		follow_actor = false
		desired_target_pos = locked_target_pos
	if follow_actor or ext_suppressed or auto_follow_idle_sec <= 0.0:
		idle_free_cam_sec = 0.0
	else:
		idle_free_cam_sec += delta
		if idle_free_cam_sec >= auto_follow_idle_sec:
			_begin_auto_follow_return()

	if follow_actor and target_actor != null and is_instance_valid(target_actor):
		desired_target_pos = _target_for_actor()
	desired_target_pos = _clamp_camera_target(desired_target_pos)

	var lerp_spd := AUTO_RETURN_LERP_SPEED if (_auto_returning and follow_actor) else NORMAL_LERP_SPEED
	var k := 1.0 - exp(-lerp_spd * delta)
	# Smooth continuous float so main_valley_v3._snap_camera_to_texel_grid() performs
	# exact camera-space texel locking + 3x subpixel compensation with ZERO shimmer/blur!
	locked_target_pos = locked_target_pos.lerp(desired_target_pos, k)
	var rem_dist := locked_target_pos.distance_to(desired_target_pos)
	if _auto_returning and rem_dist <= AUTO_RETURN_HANDOFF_DIST_M:
		_auto_returning = false
	if _recenter_gliding and rem_dist <= AUTO_RETURN_HANDOFF_DIST_M:
		_recenter_gliding = false
	if locked_target_pos.distance_squared_to(desired_target_pos) <= 0.000016:
		locked_target_pos = desired_target_pos
	_push_to_game(resize_zoom_changed, delta, resized)
	if resize_zoom_changed:
		camera_zoom_changed.emit(pixel_scale_step, zoom_scale)
	_check_camera_acre_change()


func _check_camera_acre_change() -> void:
	if indoor_mode:
		return
	var c := IsleTileMapScript.world_to_cell(locked_target_pos.x, locked_target_pos.z)
	var a := IsleTileMapScript.cell_to_acre(c.x, c.y)
	if a != current_cam_acre:
		current_cam_acre = a
		camera_moved_acre.emit(a)


func ground_view_half_span() -> Vector2:
	# Orthographic ground projection including cliff relief and the subpixel viewport border.
	var half_size := _active_window_size() * (TEXEL_STEP_M * 0.5 / pixel_scale_step) + Vector2.ONE * TEXEL_STEP_M
	var pitch := maxf(0.35, absf(deg_to_rad(current_pitch_deg)))
	var depth := half_size.y / sin(pitch) + (IsleTileMapScript.LAYER_HEIGHT_M * 2.0 / tan(pitch))
	var yaw := deg_to_rad(get_current_yaw_deg())
	var x_axis := Vector2(cos(yaw), sin(yaw)).abs()
	return x_axis * half_size.x + Vector2(x_axis.y, x_axis.x) * depth


func _push_to_game(_immediate: bool, _delta: float = 0.016, snap: bool = false) -> void:
	if game == null:
		return
	if snap:
		current_pitch_deg = get_target_pitch_deg()
	var eff_yaw := base_yaw_deg + current_yaw_offset_deg
	var eff_pitch := current_pitch_deg
	if (
		not _immediate
		and locked_target_pos.distance_squared_to(_last_pushed_pos) <= 0.00000001
		and absf(eff_yaw - _last_pushed_yaw) <= 0.0001
		and absf(eff_pitch - _last_pushed_pitch) <= 0.0001
		and absf(zoom_scale - _last_pushed_zoom) <= 0.0001
		and pixel_scale_step == _last_pushed_step
	):
		return
	if not indoor_mode and stream_ground_ready.is_valid() and not stream_ground_ready.call(pixel_scale_step != _last_pushed_step, snap):
		return
	_last_pushed_pos = locked_target_pos
	_last_pushed_yaw = eff_yaw
	_last_pushed_pitch = eff_pitch
	_last_pushed_zoom = zoom_scale
	_last_pushed_step = pixel_scale_step

	# Never write legacy yaw damper fields (cam_latched/drag/current_yaw_offset_deg) onto `game`,
	# which previously woke main_valley_v3._process's legacy damper for double camera snaps per frame!
	game.set("cam_pitch_deg", eff_pitch)
	game.set("cam_base_yaw_deg", base_yaw_deg)
	game.set("cam_yaw_deg", eff_yaw)
	game.set("cam_zoom_scale", zoom_scale)
	game.set("cam_target_pos", locked_target_pos)
	game.set("cam_desired_target_pos", locked_target_pos)

	if game.has_method("set_pixel_scale"):
		game.call("set_pixel_scale", pixel_scale_step)

	var pcam: Camera3D = game.get("pixel_cam") as Camera3D
	if pcam != null:
		var eff_s: float = float(game.call("effective_ortho_size", zoom_scale)) if game.has_method("effective_ortho_size") else (17.375 * zoom_scale)
		if absf(pcam.size - eff_s) > 0.002:
			pcam.size = eff_s

	if absf(eff_yaw - _last_synced_yaw_deg) > 0.001 or absf(eff_pitch - _last_synced_pitch_deg) > 0.001 or _immediate:
		_last_synced_yaw_deg = eff_yaw
		_last_synced_pitch_deg = eff_pitch
		if target_actor != null and is_instance_valid(target_actor):
			target_actor.sync_to_camera(eff_pitch, eff_yaw)
		if world_props != null and world_props.has_method("sync_npcs_to_camera"):
			world_props.call("sync_npcs_to_camera", eff_pitch, eff_yaw)
		if indoor_mode:
			var ik: Variant = game.get("isle_kernel")
			var istage: Variant = ik.get("_interior_stage") if ik != null else null
			if istage != null and istage.has_method("_sync_indoor_2d_billboards"):
				istage.call("_sync_indoor_2d_billboards")
		var ws: Variant = game.get("weather_system")
		if ws != null and ws.has_method("set_camera_angles"):
			ws.call("set_camera_angles", eff_pitch, eff_yaw)
		var fn: Variant = game.get("fauna")
		if fn != null and fn.has_method("set_camera_angles"):
			fn.call("set_camera_angles", eff_pitch, eff_yaw)
		var ik_hp: Variant = game.get("isle_kernel")
		var hp_obj: Variant = ik_hp.get("_harbor_peers") if ik_hp != null else null
		if hp_obj != null and hp_obj.has_method("sync_camera_angles"):
			hp_obj.call("sync_camera_angles", eff_pitch, eff_yaw)

	if game.has_method("_snap_camera_to_texel_grid"):
		game.call("_snap_camera_to_texel_grid")
