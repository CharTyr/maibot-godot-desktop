extends RefCounted
class_name IsleMotion
## Shared $animate Motion Primitives for MaiValley UI & World Feedback.
## Enforces Emil Kowalski's animation discipline:
## - NEVER scale(0): modals enter from scale(0.95) + opacity 0 + 6px settle
## - Strong ease-out (TRANS_QUINT / EASE_OUT ≈ cubic-bezier(0.23, 1, 0.32, 1)), NEVER ease-in
## - All UI transitions stay crisp under 220ms and retarget cleanly on interruption
## - Zero animation on 100+/day rapid keyboard actions; headless/zero-size safe.

const MODAL_OPEN_DUR_S: float = 0.185
const POPOVER_DUR_S: float = 0.130
const EXIT_DUR_S: float = 0.115
const TAB_SWITCH_DUR_S: float = 0.120
const PRESS_DUR_S: float = 0.11
const TERRAFORM_BAR_IN_DUR_S: float = 0.175
const TERRAFORM_BAR_OUT_DUR_S: float = 0.130
const SWATCH_POPOVER_DUR_S: float = 0.145
const CAFE_STAMP_POP_DUR_S: float = 0.210

static var force_immediate_close: bool = false


static func ease_out_ui(t: float) -> float:
	## Strong custom ease-out matching cubic-bezier(0.23, 1, 0.32, 1)
	var u := clampf(t, 0.0, 1.0)
	var inv := 1.0 - u
	return 1.0 - inv * inv * inv * inv


static func ease_out_gentle_back(t: float) -> float:
	## Playful yet restrained overshoot (~1.035 peak) strictly for world bouncy popups & celebrations
	var u := clampf(t, 0.0, 1.0)
	var c1 := 1.15
	var c3 := c1 + 1.0
	var x := u - 1.0
	return 1.0 + c3 * x * x * x + c1 * x * x


static func calc_tab_switch_offset_y(elapsed_s: float, duration_s: float = TAB_SWITCH_DUR_S, max_px: float = 4.0) -> float:
	## Smooth 120ms tab/page content micro-settle (4px -> 0px); zero offset in headless mode.
	if DisplayServer.get_name() == "headless" or duration_s <= 0.001 or elapsed_s >= duration_s:
		return 0.0
	var k := ease_out_ui(clampf(elapsed_s / duration_s, 0.0, 1.0))
	return roundf(max_px * (1.0 - k))


static func calc_tab_switch_alpha(elapsed_s: float, duration_s: float = TAB_SWITCH_DUR_S) -> float:
	## Smooth 120ms tab/page content fade-in (0.35 -> 1.0); instant 1.0 in headless mode.
	if DisplayServer.get_name() == "headless" or duration_s <= 0.001 or elapsed_s >= duration_s:
		return 1.0
	var k := ease_out_ui(clampf(elapsed_s / duration_s, 0.0, 1.0))
	return lerpf(0.35, 1.0, k)


static func _flush_pending_close_cb(ctrl: Control) -> void:
	if ctrl == null or not is_instance_valid(ctrl) or not ctrl.has_meta("_isle_motion_close_cb"):
		return
	var pending_v: Variant = ctrl.get_meta("_isle_motion_close_cb")
	ctrl.remove_meta("_isle_motion_close_cb")
	if pending_v is Callable and (pending_v as Callable).is_valid():
		(pending_v as Callable).call()


static func cancel_motion(ctrl: Control, reset_visuals: bool = true) -> void:
	## Cleanly cancels any active open/close motion tween, flushes pending close callbacks,
	## restores mouse_filter, and cleans up transient motion metadata.
	if ctrl == null or not is_instance_valid(ctrl):
		return
	if ctrl.has_meta("_isle_motion_tw"):
		var old_tw: Variant = ctrl.get_meta("_isle_motion_tw")
		ctrl.remove_meta("_isle_motion_tw")
		if old_tw is Tween and (old_tw as Tween).is_valid():
			(old_tw as Tween).kill()
	if ctrl.has_meta("_isle_motion_prev_mf"):
		ctrl.mouse_filter = int(ctrl.get_meta("_isle_motion_prev_mf")) as Control.MouseFilter
		ctrl.remove_meta("_isle_motion_prev_mf")
	var has_base := ctrl.has_meta("_isle_motion_base_y")
	var base_y: float = float(ctrl.get_meta("_isle_motion_base_y")) if has_base else ctrl.position.y
	if has_base:
		ctrl.remove_meta("_isle_motion_base_y")
	if reset_visuals:
		ctrl.scale = Vector2.ONE
		ctrl.modulate.a = 1.0
		if has_base:
			ctrl.position.y = base_y
	_flush_pending_close_cb(ctrl)


static func animate_modal_open(ctrl: Control, duration_s: float = MODAL_OPEN_DUR_S) -> void:
	## Pixel-locked Nintendo modal entrance: zero fractional scale blur!
	## Crisp 8px upward spring-settle (+8 -> -1 -> 0px) + snappy fade-in (100% pixel-grid aligned on every frame).
	if ctrl == null or not is_instance_valid(ctrl) or not ctrl.is_inside_tree():
		return
	var has_base := ctrl.has_meta("_isle_motion_base_y")
	var base_y: float = float(ctrl.get_meta("_isle_motion_base_y")) if has_base else ctrl.position.y
	cancel_motion(ctrl, false)
	if DisplayServer.get_name() == "headless":
		ctrl.scale = Vector2.ONE
		ctrl.modulate.a = 1.0
		ctrl.position.y = base_y
		return
	var sz := ctrl.size
	if sz.x < 16.0 or sz.y < 16.0:
		ctrl.scale = Vector2.ONE
		ctrl.modulate.a = 1.0
		ctrl.position.y = base_y
		return
	ctrl.set_meta("_isle_motion_base_y", base_y)
	ctrl.scale = Vector2.ONE
	ctrl.modulate.a = 0.0
	ctrl.position.y = roundf(base_y + 8.0)
	var t_rise := maxf(0.08, duration_s * 0.68)
	var t_settle := maxf(0.04, duration_s * 0.32)
	var tw := ctrl.create_tween()
	tw.set_parallel(true)
	tw.set_trans(Tween.TRANS_QUINT)
	tw.set_ease(Tween.EASE_OUT)
	tw.tween_property(ctrl, "modulate:a", 1.0, duration_s * 0.72)
	tw.tween_method(func(v: float) -> void:
		if is_instance_valid(ctrl):
			ctrl.position.y = roundf(v)
	, base_y + 8.0, base_y - 1.0, t_rise)
	tw.chain().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT).tween_method(func(v: float) -> void:
		if is_instance_valid(ctrl):
			ctrl.position.y = roundf(v)
	, base_y - 1.0, base_y, t_settle)
	tw.finished.connect(func() -> void:
		if is_instance_valid(ctrl):
			if ctrl.has_meta("_isle_motion_tw") and ctrl.get_meta("_isle_motion_tw") == tw:
				ctrl.remove_meta("_isle_motion_tw")
			if ctrl.has_meta("_isle_motion_base_y"):
				ctrl.remove_meta("_isle_motion_base_y")
			ctrl.position.y = base_y
			ctrl.scale = Vector2.ONE
			ctrl.modulate.a = 1.0
	)
	ctrl.set_meta("_isle_motion_tw", tw)


static func animate_modal_close(ctrl: Control, on_done: Callable = Callable(), duration_s: float = EXIT_DUR_S) -> void:
	## Snappy pixel-locked exit (+6px soft drop + fade-out, zero scale blur);
	## ALWAYS completes immediately/synchronously in headless mode or when outside scene tree!
	if ctrl == null or not is_instance_valid(ctrl):
		if on_done.is_valid():
			on_done.call()
		return
	var has_base := ctrl.has_meta("_isle_motion_base_y")
	var base_y: float = float(ctrl.get_meta("_isle_motion_base_y")) if has_base else ctrl.position.y
	cancel_motion(ctrl, false)
	if force_immediate_close or DisplayServer.get_name() == "headless" or not ctrl.is_inside_tree() or ctrl.size.x < 16.0:
		ctrl.visible = false
		ctrl.scale = Vector2.ONE
		ctrl.modulate.a = 1.0
		ctrl.position.y = base_y
		if on_done.is_valid():
			on_done.call()
		return
	ctrl.set_meta("_isle_motion_base_y", base_y)
	ctrl.set_meta("_isle_motion_prev_mf", int(ctrl.mouse_filter))
	if on_done.is_valid():
		ctrl.set_meta("_isle_motion_close_cb", on_done)
	ctrl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ctrl.scale = Vector2.ONE
	var tw := ctrl.create_tween()
	tw.set_parallel(true)
	tw.set_trans(Tween.TRANS_QUINT)
	tw.set_ease(Tween.EASE_OUT)
	tw.tween_method(func(v: float) -> void:
		if is_instance_valid(ctrl):
			ctrl.position.y = roundf(v)
	, ctrl.position.y, base_y + 6.0, duration_s)
	tw.tween_property(ctrl, "modulate:a", 0.0, duration_s)
	tw.finished.connect(func() -> void:
		if is_instance_valid(ctrl):
			if ctrl.has_meta("_isle_motion_tw") and ctrl.get_meta("_isle_motion_tw") == tw:
				ctrl.remove_meta("_isle_motion_tw")
			if ctrl.has_meta("_isle_motion_base_y"):
				ctrl.remove_meta("_isle_motion_base_y")
			if ctrl.has_meta("_isle_motion_prev_mf"):
				ctrl.mouse_filter = int(ctrl.get_meta("_isle_motion_prev_mf")) as Control.MouseFilter
				ctrl.remove_meta("_isle_motion_prev_mf")
			ctrl.visible = false
			ctrl.scale = Vector2.ONE
			ctrl.modulate.a = 1.0
			ctrl.position.y = base_y
			_flush_pending_close_cb(ctrl)
		elif on_done.is_valid():
			on_done.call()
	)
	ctrl.set_meta("_isle_motion_tw", tw)
