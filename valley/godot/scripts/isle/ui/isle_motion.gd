extends RefCounted
class_name IsleMotion
## Shared $animate Motion Primitives for MaiValley UI & World Feedback.
## Enforces Emil Kowalski's animation discipline:
## - NEVER scale(0): modals enter from scale(0.95) + opacity 0 + 6px settle
## - Strong ease-out (TRANS_QUINT / EASE_OUT ≈ cubic-bezier(0.23, 1, 0.32, 1)), NEVER ease-in
## - All UI transitions stay crisp under 220ms and retarget cleanly on interruption
## - Zero animation on 100+/day rapid keyboard actions; headless/zero-size safe.

const MODAL_OPEN_DUR_S: float = 0.185
const POPOVER_DUR_S: float = 0.16
const EXIT_DUR_S: float = 0.135
const PRESS_DUR_S: float = 0.11
const TERRAFORM_BAR_IN_DUR_S: float = 0.175
const TERRAFORM_BAR_OUT_DUR_S: float = 0.130
const SWATCH_POPOVER_DUR_S: float = 0.145
const CAFE_STAMP_POP_DUR_S: float = 0.210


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


static func animate_modal_open(ctrl: Control, duration_s: float = MODAL_OPEN_DUR_S) -> void:
	## Interruptible $animate modal entrance: scale(0.955 -> 1.0) + alpha(0 -> 1) + 6px upward settle.
	if ctrl == null or not is_instance_valid(ctrl) or not ctrl.is_inside_tree():
		return
	if DisplayServer.get_name() == "headless":
		ctrl.scale = Vector2.ONE
		ctrl.modulate.a = 1.0
		return
	if ctrl.has_meta("_isle_motion_tw"):
		var old_tw: Variant = ctrl.get_meta("_isle_motion_tw")
		if old_tw is Tween and (old_tw as Tween).is_valid():
			(old_tw as Tween).kill()
	var sz := ctrl.size
	if sz.x < 16.0 or sz.y < 16.0:
		ctrl.scale = Vector2.ONE
		ctrl.modulate.a = 1.0
		return
	ctrl.pivot_offset = sz * 0.5
	ctrl.scale = Vector2(0.955, 0.955)
	ctrl.modulate.a = 0.0
	var base_y := ctrl.position.y
	ctrl.position.y = base_y + 6.0
	var tw := ctrl.create_tween()
	tw.set_parallel(true)
	tw.set_trans(Tween.TRANS_QUINT)
	tw.set_ease(Tween.EASE_OUT)
	tw.tween_property(ctrl, "scale", Vector2.ONE, duration_s)
	tw.tween_property(ctrl, "modulate:a", 1.0, duration_s * 0.82)
	tw.tween_property(ctrl, "position:y", base_y, duration_s)
	ctrl.set_meta("_isle_motion_tw", tw)


static func animate_modal_close(ctrl: Control, on_done: Callable = Callable(), duration_s: float = EXIT_DUR_S) -> void:
	## Faster 135ms ease-out exit (never scale(0)); immediately completes in headless mode.
	if ctrl == null or not is_instance_valid(ctrl):
		if on_done.is_valid():
			on_done.call()
		return
	if DisplayServer.get_name() == "headless" or not ctrl.is_inside_tree() or ctrl.size.x < 16.0:
		ctrl.visible = false
		ctrl.scale = Vector2.ONE
		ctrl.modulate.a = 1.0
		if on_done.is_valid():
			on_done.call()
		return
	if ctrl.has_meta("_isle_motion_tw"):
		var old_tw: Variant = ctrl.get_meta("_isle_motion_tw")
		if old_tw is Tween and (old_tw as Tween).is_valid():
			(old_tw as Tween).kill()
	ctrl.pivot_offset = ctrl.size * 0.5
	var tw := ctrl.create_tween()
	tw.set_parallel(true)
	tw.set_trans(Tween.TRANS_QUINT)
	tw.set_ease(Tween.EASE_OUT)
	tw.tween_property(ctrl, "scale", Vector2(0.96, 0.96), duration_s)
	tw.tween_property(ctrl, "modulate:a", 0.0, duration_s)
	tw.finished.connect(func() -> void:
		if is_instance_valid(ctrl):
			ctrl.visible = false
			ctrl.scale = Vector2.ONE
			ctrl.modulate.a = 1.0
		if on_done.is_valid():
			on_done.call()
	)
	ctrl.set_meta("_isle_motion_tw", tw)
