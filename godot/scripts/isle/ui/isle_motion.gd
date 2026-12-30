extends RefCounted
class_name IsleMotion
## Shared $animate Motion Primitives for MaiValley UI & World Feedback.
## Crisp Pixel-Locked Modals + Toybox Radial Pop:
## - Modals lock scale = Vector2.ONE throughout with integer roundf Y micro-settle so pixel fonts stay 100% razor sharp
## - Strong ease-out (TRANS_QUINT / EASE_OUT ≈ cubic-bezier(0.23, 1, 0.32, 1)), NEVER EASE_IN;
##   ease_out_toybox_pop provides lively spring overshoot for radial wheels (Tool Ring & Reactions)
## - Smooth mid-flight interruption & retargeting, synchronous headless fast-path, calm opacity-only reduced_motion fallback.

const MODAL_OPEN_DUR_S: float = 0.200
const MODAL_COMPACT_OPEN_DUR_S: float = 0.165
const POPOVER_DUR_S: float = 0.130
const EXIT_DUR_S: float = 0.120
const TAB_SWITCH_DUR_S: float = 0.145
const PRESS_DUR_S: float = 0.11
const TERRAFORM_BAR_IN_DUR_S: float = 0.175
const TERRAFORM_BAR_OUT_DUR_S: float = 0.130
const SWATCH_POPOVER_DUR_S: float = 0.145

static var force_immediate_open: bool = false
static var force_immediate_close: bool = false
static var reduced_motion: bool = false
static var _system_reduced_motion_override_for_test: int = -1 # -1=auto, 0=false, 1=true
static var _allow_tween_in_headless_for_test: bool = false


static func is_reduced_motion() -> bool:
	return reduced_motion or detect_system_reduced_motion()


static func detect_system_reduced_motion() -> bool:
	if _system_reduced_motion_override_for_test >= 0:
		return _system_reduced_motion_override_for_test == 1
	if OS.has_feature("web"):
		var res: Variant = JavaScriptBridge.eval("Boolean(window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches)", true)
		return bool(res)
	return false


static func ease_out_ui(t: float) -> float:
	## Strong custom ease-out matching cubic-bezier(0.23, 1, 0.32, 1)
	var u := clampf(t, 0.0, 1.0)
	var inv := 1.0 - u
	return 1.0 - inv * inv * inv * inv


static func ease_out_gentle_back(t: float) -> float:
	## Crisp hardware detent overshoot (~4.5%-5.5% peak) for clamshell hinges, pagers & tactile pops
	var u := clampf(t, 0.0, 1.0)
	var c1 := 1.25
	var c3 := c1 + 1.0
	var x := u - 1.0
	return 1.0 + c3 * x * x * x + c1 * x * x


static func ease_out_game_pop(t: float) -> float:
	## Vivid Nintendo spring overshoot (~10% peak) for world bubbles, app tile waves & celebrations
	var u := clampf(t, 0.0, 1.0)
	var c1 := 1.70
	var c3 := c1 + 1.0
	var x := u - 1.0
	return 1.0 + c3 * x * x * x + c1 * x * x


static func ease_out_toybox_pop(t: float) -> float:
	## Lively Nintendo toybox spring overshoot (~15% peak) for radial starbursts & playful bounces
	var u := clampf(t, 0.0, 1.0)
	var c1 := 2.05
	var c3 := 3.05
	var x := u - 1.0
	return 1.0 + c3 * x * x * x + c1 * x * x


static func calc_tab_switch_offset_y(elapsed_s: float, duration_s: float = TAB_SWITCH_DUR_S, max_px: float = 4.0) -> float:
	## Crisp tab/page content micro-settle (4px -> 0px); zero offset in headless or reduced-motion mode.
	if is_reduced_motion() or DisplayServer.get_name() == "headless" or duration_s <= 0.001 or elapsed_s >= duration_s:
		return 0.0
	var k := ease_out_ui(clampf(elapsed_s / duration_s, 0.0, 1.0))
	return roundf(max_px * (1.0 - k))


static func calc_tab_switch_alpha(elapsed_s: float, duration_s: float = TAB_SWITCH_DUR_S) -> float:
	## Smooth tab/page content fade-in (0.35 -> 1.0); instant 1.0 in headless or reduced-motion mode.
	if is_reduced_motion() or DisplayServer.get_name() == "headless" or duration_s <= 0.001 or elapsed_s >= duration_s:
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


static func is_opening(ctrl: Control) -> bool:
	if ctrl == null or not is_instance_valid(ctrl):
		return false
	if not ctrl.has_meta("_isle_motion_tw"):
		return false
	var tw_v: Variant = ctrl.get_meta("_isle_motion_tw")
	return (tw_v is Tween and (tw_v as Tween).is_valid() and (tw_v as Tween).is_running() and String(ctrl.get_meta("_isle_motion_dir", "")) == "open")


static func is_closing(ctrl: Control) -> bool:
	if ctrl == null or not is_instance_valid(ctrl):
		return false
	if not ctrl.has_meta("_isle_motion_tw"):
		return false
	var tw_v: Variant = ctrl.get_meta("_isle_motion_tw")
	return (tw_v is Tween and (tw_v as Tween).is_valid() and (tw_v as Tween).is_running() and String(ctrl.get_meta("_isle_motion_dir", "")) == "close")


static func cancel_motion(ctrl: Control, reset_visuals: bool = true, flush_close_cb: bool = true) -> void:
	## Cleanly cancels any active open/close motion tween, optionally flushes pending close callbacks,
	## restores mouse_filter, and cleans up transient motion metadata.
	if ctrl == null or not is_instance_valid(ctrl):
		return
	if ctrl.has_meta("_isle_motion_tw"):
		var old_tw: Variant = ctrl.get_meta("_isle_motion_tw")
		ctrl.remove_meta("_isle_motion_tw")
		if old_tw is Tween and (old_tw as Tween).is_valid():
			(old_tw as Tween).kill()
	if ctrl.has_meta("_isle_motion_dir"):
		ctrl.remove_meta("_isle_motion_dir")
	if ctrl.has_meta("_isle_motion_dur"):
		ctrl.remove_meta("_isle_motion_dur")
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
	if flush_close_cb:
		_flush_pending_close_cb(ctrl)
	elif ctrl.has_meta("_isle_motion_close_cb"):
		ctrl.remove_meta("_isle_motion_close_cb")


static func animate_modal_open(ctrl: Control, duration_s: float = MODAL_OPEN_DUR_S) -> void:
	## Crisp 2-beat pixel-locked modal entrance with scale locked to Vector2.ONE throughout:
	## Beat 1 (parallel): fade-in + integer Y rise (+12px -> -2px); Beat 2: settle (-2px -> base_y).
	## Degrades to calm opacity-only fade (scale = Vector2.ONE, 0px displacement) when reduced_motion is active.
	## Retargets smoothly from current opacity/position if interrupting an in-flight close tween.
	if ctrl == null or not is_instance_valid(ctrl) or not ctrl.is_inside_tree():
		return
	var has_base := ctrl.has_meta("_isle_motion_base_y")
	var base_y: float = float(ctrl.get_meta("_isle_motion_base_y")) if has_base else ctrl.position.y
	var was_closing := String(ctrl.get_meta("_isle_motion_dir", "")) == "close"
	var cur_a := ctrl.modulate.a
	var cur_y := ctrl.position.y
	cancel_motion(ctrl, false, not was_closing)
	if force_immediate_open or (DisplayServer.get_name() == "headless" and not _allow_tween_in_headless_for_test):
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
	var retargeting := was_closing and cur_a > 0.02
	var start_a: float = 0.0
	var eff_dur: float = duration_s
	if retargeting:
		start_a = clampf(cur_a, 0.0, 0.99)
		eff_dur = clampf(duration_s * (1.0 - start_a * 0.5), 0.085, duration_s)
	ctrl.set_meta("_isle_motion_base_y", base_y)
	ctrl.set_meta("_isle_motion_dir", "open")
	ctrl.set_meta("_isle_motion_dur", duration_s)
	ctrl.scale = Vector2.ONE
	ctrl.modulate.a = start_a
	var tw := ctrl.create_tween()
	if is_reduced_motion():
		ctrl.position.y = base_y
		var rm_dur := minf(eff_dur, 0.14)
		tw.set_trans(Tween.TRANS_SINE)
		tw.set_ease(Tween.EASE_OUT)
		tw.tween_property(ctrl, "modulate:a", 1.0, rm_dur)
	else:
		var start_y: float = roundf(cur_y) if retargeting else roundf(base_y + 12.0)
		ctrl.position.y = start_y
		var t_alpha := maxf(0.065, eff_dur * 0.50)
		var t_rise := maxf(0.08, eff_dur * 0.58)
		var t_settle := maxf(0.045, eff_dur * 0.42)
		# Beat 1 (parallel): crisp fade-in + pixel-locked integer rise to base_y - 2px
		tw.tween_property(ctrl, "modulate:a", 1.0, t_alpha).set_trans(Tween.TRANS_QUINT).set_ease(Tween.EASE_OUT)
		tw.parallel().tween_method(func(v: float) -> void:
			if is_instance_valid(ctrl):
				ctrl.position.y = roundf(v)
		, start_y, base_y - 2.0, t_rise).set_trans(Tween.TRANS_QUINT).set_ease(Tween.EASE_OUT)
		# Beat 2 (chained): crisp pixel-locked settle to integer base_y
		tw.tween_method(func(v: float) -> void:
			if is_instance_valid(ctrl):
				ctrl.position.y = roundf(v)
		, base_y - 2.0, base_y, t_settle).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	var motion_id := tw.get_instance_id()
	tw.finished.connect(func() -> void:
		if is_instance_valid(ctrl):
			if ctrl.has_meta("_isle_motion_tw") and ctrl.get_meta("_isle_motion_tw").get_instance_id() == motion_id:
				ctrl.remove_meta("_isle_motion_tw")
				if ctrl.has_meta("_isle_motion_dir"):
					ctrl.remove_meta("_isle_motion_dir")
				if ctrl.has_meta("_isle_motion_dur"):
					ctrl.remove_meta("_isle_motion_dur")
			if ctrl.has_meta("_isle_motion_base_y"):
				ctrl.remove_meta("_isle_motion_base_y")
			ctrl.position.y = base_y
			ctrl.scale = Vector2.ONE
			ctrl.modulate.a = 1.0
	)
	ctrl.set_meta("_isle_motion_tw", tw)


static func animate_anchored_open(ctrl: Control, opened_below: bool, duration_s: float = MODAL_COMPACT_OPEN_DUR_S, travel_px: float = 8.0) -> void:
	## Flip-aware pixel-locked entrance for anchored trays (e.g. IsleCabinShelfTray):
	## emerges away from its anchor (-travel_px -> 0 when below anchor, +travel_px -> 0 when flipped above)
	## with scale locked to Vector2.ONE throughout.
	if ctrl == null or not is_instance_valid(ctrl) or not ctrl.is_inside_tree():
		return
	var has_base := ctrl.has_meta("_isle_motion_base_y")
	var base_y: float = float(ctrl.get_meta("_isle_motion_base_y")) if has_base else ctrl.position.y
	var was_closing := String(ctrl.get_meta("_isle_motion_dir", "")) == "close"
	var cur_a := ctrl.modulate.a
	var cur_y := ctrl.position.y
	cancel_motion(ctrl, false, not was_closing)
	if force_immediate_open or (DisplayServer.get_name() == "headless" and not _allow_tween_in_headless_for_test):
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
	var retargeting := was_closing and cur_a > 0.02
	var start_a: float = clampf(cur_a, 0.0, 0.99) if retargeting else 0.0
	var eff_dur: float = clampf(duration_s * (1.0 - start_a * 0.5), 0.075, duration_s) if retargeting else duration_s
	ctrl.set_meta("_isle_motion_base_y", base_y)
	ctrl.set_meta("_isle_motion_dir", "open")
	ctrl.set_meta("_isle_motion_dur", duration_s)
	ctrl.scale = Vector2.ONE
	ctrl.modulate.a = start_a
	var tw := ctrl.create_tween()
	if is_reduced_motion():
		ctrl.position.y = base_y
		tw.set_trans(Tween.TRANS_SINE)
		tw.set_ease(Tween.EASE_OUT)
		tw.tween_property(ctrl, "modulate:a", 1.0, minf(eff_dur, 0.12))
	else:
		var dir_y := -1.0 if opened_below else 1.0
		var start_y: float = roundf(cur_y) if retargeting else roundf(base_y + dir_y * absf(travel_px))
		ctrl.position.y = start_y
		tw.set_parallel(true)
		tw.set_trans(Tween.TRANS_QUINT)
		tw.set_ease(Tween.EASE_OUT)
		tw.tween_property(ctrl, "modulate:a", 1.0, maxf(0.06, eff_dur * 0.55))
		tw.tween_method(func(v: float) -> void:
			if is_instance_valid(ctrl):
				ctrl.position.y = roundf(v)
		, start_y, base_y, eff_dur)
	var motion_id := tw.get_instance_id()
	tw.finished.connect(func() -> void:
		if is_instance_valid(ctrl):
			if ctrl.has_meta("_isle_motion_tw") and ctrl.get_meta("_isle_motion_tw").get_instance_id() == motion_id:
				ctrl.remove_meta("_isle_motion_tw")
				if ctrl.has_meta("_isle_motion_dir"):
					ctrl.remove_meta("_isle_motion_dir")
				if ctrl.has_meta("_isle_motion_dur"):
					ctrl.remove_meta("_isle_motion_dur")
			if ctrl.has_meta("_isle_motion_base_y"):
				ctrl.remove_meta("_isle_motion_base_y")
			ctrl.position.y = base_y
			ctrl.scale = Vector2.ONE
			ctrl.modulate.a = 1.0
	)
	ctrl.set_meta("_isle_motion_tw", tw)


static func animate_modal_close(ctrl: Control, on_done: Callable = Callable(), duration_s: float = EXIT_DUR_S) -> void:
	## Crisp pixel-locked exit (+10px integer tuck + fade-out over 120ms, scale locked to Vector2.ONE);
	## scales remaining exit duration proportionally if interrupting a mid-open entrance;
	## degrades to gentle opacity-only fade (scale = Vector2.ONE, 0px drop) when reduced_motion is active;
	## ALWAYS completes immediately/synchronously in headless mode or when outside scene tree!
	if ctrl == null or not is_instance_valid(ctrl):
		if on_done.is_valid():
			on_done.call()
		return
	var has_base := ctrl.has_meta("_isle_motion_base_y")
	var base_y: float = float(ctrl.get_meta("_isle_motion_base_y")) if has_base else ctrl.position.y
	var was_opening := String(ctrl.get_meta("_isle_motion_dir", "")) == "open"
	var cur_a := clampf(ctrl.modulate.a, 0.0, 1.0)
	var eff_dur := duration_s
	if was_opening and cur_a < 0.99:
		eff_dur = clampf(duration_s * maxf(0.35, cur_a), 0.055, duration_s)
	cancel_motion(ctrl, false)
	if force_immediate_close or (DisplayServer.get_name() == "headless" and not _allow_tween_in_headless_for_test) or not ctrl.is_inside_tree() or ctrl.size.x < 16.0:
		ctrl.visible = false
		ctrl.scale = Vector2.ONE
		ctrl.modulate.a = 1.0
		ctrl.position.y = base_y
		if on_done.is_valid():
			on_done.call()
		return
	ctrl.set_meta("_isle_motion_base_y", base_y)
	ctrl.set_meta("_isle_motion_dir", "close")
	ctrl.set_meta("_isle_motion_dur", eff_dur)
	ctrl.set_meta("_isle_motion_prev_mf", int(ctrl.mouse_filter))
	if on_done.is_valid():
		ctrl.set_meta("_isle_motion_close_cb", on_done)
	ctrl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ctrl.scale = Vector2.ONE
	var tw := ctrl.create_tween()
	if is_reduced_motion():
		ctrl.position.y = base_y
		tw.set_trans(Tween.TRANS_SINE)
		tw.set_ease(Tween.EASE_OUT)
		tw.tween_property(ctrl, "modulate:a", 0.0, minf(eff_dur, 0.10))
	else:
		tw.set_parallel(true)
		tw.set_trans(Tween.TRANS_QUINT)
		tw.set_ease(Tween.EASE_OUT)
		tw.tween_method(func(v: float) -> void:
			if is_instance_valid(ctrl):
				ctrl.position.y = roundf(v)
		, ctrl.position.y, base_y + 10.0, eff_dur)
		tw.tween_property(ctrl, "modulate:a", 0.0, eff_dur)
	var motion_id := tw.get_instance_id()
	tw.finished.connect(func() -> void:
		if is_instance_valid(ctrl):
			if ctrl.has_meta("_isle_motion_tw") and ctrl.get_meta("_isle_motion_tw").get_instance_id() == motion_id:
				ctrl.remove_meta("_isle_motion_tw")
				if ctrl.has_meta("_isle_motion_dir"):
					ctrl.remove_meta("_isle_motion_dir")
				if ctrl.has_meta("_isle_motion_dur"):
					ctrl.remove_meta("_isle_motion_dur")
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
