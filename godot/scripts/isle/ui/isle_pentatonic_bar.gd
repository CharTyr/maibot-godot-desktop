extends Control
class_name IslePentatonicBar
## Lightweight NON-MODAL 8-Key Pentatonic Floating Instrument Bar.
## - Mounted directly by Wave 2 in IsleUiRoot (NOT registered in MODAL_DEFS).
## - Quantizes clicks & number key presses (1..8) to the active ValleyMidiSequencer
##   `step_16_pulsed` `root_hz` across major-pentatonic intervals [0, 2, 4, 7, 9, 12, 14, 16].
## - Triggers ValleyToyboxSfx.play_pentatonic_voice() and emits `note_played(hz, actor_pos)`
##   so nearby off-duty companions (<= 8m) can react with `hum_sway`.
## - Warm cream & cedar wood Millennium hardware styling (zero pure black).

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const ValleyToyboxSfxScript = preload("res://scripts/valley_toybox_sfx.gd")
const ValleyPocketUiThemeScript = preload("res://scripts/valley_pocket_ui_theme.gd")

signal note_played(hz: float, actor_pos: Vector3)
signal closed()

const PENTATONIC_INTERVALS: Array[int] = [0, 2, 4, 7, 9, 12, 14, 16]
const KEY_DEGREE_LABELS: Array[String] = ["1", "2", "3", "4", "5", "6", "7", "8"]
const SOLFEGE_LABELS: Array[String] = ["Do", "Re", "Mi", "So", "La", "Do'", "Re'", "Mi'"]
const KEY_SCANCODES: Array[int] = [
	KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7, KEY_8,
]
const KP_SCANCODES: Array[int] = [
	KEY_KP_1, KEY_KP_2, KEY_KP_3, KEY_KP_4, KEY_KP_5, KEY_KP_6, KEY_KP_7, KEY_KP_8,
]

# Warm cream & wooden palette (strictly pure_black_px == 0)
const COL_BAR_SHELL := Color("#F4ECDA")
const COL_WOOD_RAIL := Color("#A87449")
const COL_WOOD_RAIL_HI := Color("#CFA174")
const COL_WOOD_RAIL_LO := Color("#7E5332")
const COL_WOOD_TITLE := Color("#FFF8EA")
const COL_KEY_CREAM := Color("#FCF7EA")
const COL_KEY_TONIC := Color("#F4E4C4")
const COL_KEY_FLASH := Color("#F6C96E")
const COL_KEY_INK := Color("#3B2D22")
const COL_KEY_SUB := Color("#7A6754")
const COL_BEAT_ON := Color("#7ED496")
const COL_BEAT_HI := Color("#E2FCE8")
const COL_TRANSPARENT_WARM := Color(0.24, 0.19, 0.14, 0.0)

var is_active: bool = false
var instrument_id: String = "piano"
var instrument_label: String = "五声琴键"
var actor_world_pos: Vector3 = Vector3.INF
var current_root_hz: float = 261.63
var quantize_timing: bool = false

var _sequencer: Node = null
var _last_step_16: int = -1
var _beat_flash: float = 0.0
var _key_flash: PackedFloat32Array = PackedFloat32Array([0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0])
var _queued_keys: Array[int] = []
var _ui_tier: int = M.TIER_DESKTOP
var _is_compact: bool = false
var _bar_rect: Rect2 = Rect2()
var _header_rect: Rect2 = Rect2()
var _btn_close: Rect2 = Rect2()
var _key_rects: Array[Rect2] = []
var _kstate: M.KeycapState = M.KeycapState.new()
var _layout_sig: String = ""


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	set_process(false)
	resized.connect(_compute_layout)


func _exit_tree() -> void:
	unbind_sequencer()


func bind_sequencer(seq: Node) -> void:
	if _sequencer == seq:
		_sync_root_from_sequencer()
		return
	unbind_sequencer()
	if seq == null or not is_instance_valid(seq):
		return
	_sequencer = seq
	if _sequencer.has_signal("step_16_pulsed"):
		var cb := Callable(self, "_on_sequencer_step_16_pulsed")
		if not _sequencer.is_connected("step_16_pulsed", cb):
			_sequencer.connect("step_16_pulsed", cb)
	_sync_root_from_sequencer()


func unbind_sequencer() -> void:
	if _sequencer != null and is_instance_valid(_sequencer):
		if _sequencer.has_signal("step_16_pulsed"):
			var cb := Callable(self, "_on_sequencer_step_16_pulsed")
			if _sequencer.is_connected("step_16_pulsed", cb):
				_sequencer.disconnect("step_16_pulsed", cb)
	_sequencer = null


func _sync_root_from_sequencer() -> void:
	if _sequencer == null or not is_instance_valid(_sequencer):
		return
	if _sequencer.has_method("get_current_root_hz"):
		var hz := float(_sequencer.call("get_current_root_hz"))
		if is_finite(hz) and hz > 20.0:
			current_root_hz = clampf(hz, 82.0, 1046.5)
	elif _sequencer.get("loaded_song") is Dictionary:
		var ls := _sequencer.get("loaded_song") as Dictionary
		var hz2 := float(ls.get("root_hz", current_root_hz))
		if is_finite(hz2) and hz2 > 20.0:
			current_root_hz = clampf(hz2, 82.0, 1046.5)


func _has_active_flash() -> bool:
	if _beat_flash > 0.0:
		return true
	for i in range(_key_flash.size()):
		if _key_flash[i] > 0.0:
			return true
	return false


func _wake_flash_process() -> void:
	if is_active and visible and DisplayServer.get_name() != "headless" and _has_active_flash():
		set_process(true)


func _on_sequencer_step_16_pulsed(step_idx: int, root_hz: float) -> void:
	_last_step_16 = step_idx
	if is_finite(root_hz) and root_hz > 20.0:
		current_root_hz = clampf(root_hz, 82.0, 1046.5)
	if posmod(step_idx, 4) == 0:
		_beat_flash = 1.0
		_wake_flash_process()
	if is_active and quantize_timing and not _queued_keys.is_empty():
		var pending := _queued_keys.duplicate()
		_queued_keys.clear()
		for k_idx in pending:
			_trigger_key_now(k_idx)
	if is_active and visible:
		queue_redraw()


static func _default_label_for_instrument(inst_id: String) -> String:
	var low := inst_id.strip_edges().to_lower()
	if "piano" in low:
		return "木质立式钢琴"
	if "guitar" in low or "ukulele" in low or "lute" in low or "harp" in low or "banjo" in low:
		return "云杉木吉他"
	if "marimba" in low or "xylophone" in low or "kalimba" in low or "noteblock" in low:
		return "暖木马林巴"
	if "ocarina" in low or "flute" in low or "panpipe" in low:
		return "陶笛音阶"
	if "music_box" in low or "celesta" in low or "bell" in low or "chime" in low:
		return "星铃八音盒"
	if "drum" in low or "bongo" in low or "taiko" in low:
		return "手作木鼓"
	return "五声琴键"


func open_for_instrument(
	p_instrument_id: String,
	p_actor_pos: Vector3 = Vector3.INF,
	p_label: String = "",
	p_root_hz: float = -1.0,
	p_sequencer: Node = null
) -> void:
	instrument_id = p_instrument_id.strip_edges() if not p_instrument_id.strip_edges().is_empty() else "piano"
	instrument_label = p_label.strip_edges() if not p_label.strip_edges().is_empty() else _default_label_for_instrument(instrument_id)
	actor_world_pos = p_actor_pos
	if p_sequencer != null:
		bind_sequencer(p_sequencer)
	else:
		_sync_root_from_sequencer()
	if is_finite(p_root_hz) and p_root_hz > 20.0:
		current_root_hz = clampf(p_root_hz, 82.0, 1046.5)
	_queued_keys.clear()
	_kstate.reset(self)
	_layout_sig = ""
	var was_active := is_active
	is_active = true
	visible = true
	set_process(_has_active_flash() and DisplayServer.get_name() != "headless")
	_compute_layout()
	if not was_active:
		IsleMotionScript.animate_modal_open(self, IsleMotionScript.TERRAFORM_BAR_IN_DUR_S)
	queue_redraw()


func close_bar() -> void:
	if not is_active and not visible:
		return
	is_active = false
	_queued_keys.clear()
	_beat_flash = 0.0
	for i in range(_key_flash.size()):
		_key_flash[i] = 0.0
	_kstate.reset(self)
	set_process(false)
	IsleMotionScript.animate_modal_close(self, Callable(), IsleMotionScript.TERRAFORM_BAR_OUT_DUR_S)
	closed.emit()


func set_actor_world_pos(p_pos: Vector3) -> void:
	actor_world_pos = p_pos


func set_root_hz(p_root_hz: float) -> void:
	if is_finite(p_root_hz) and p_root_hz > 20.0:
		current_root_hz = clampf(p_root_hz, 82.0, 1046.5)
		if is_active and visible:
			queue_redraw()


func get_key_hz(key_idx: int) -> float:
	var idx := clampi(key_idx, 0, PENTATONIC_INTERVALS.size() - 1)
	return ValleyToyboxSfxScript.compute_pentatonic_hz(current_root_hz, PENTATONIC_INTERVALS[idx])


func get_last_step_16() -> int:
	return _last_step_16


func play_key(key_idx: int) -> float:
	var idx := clampi(key_idx, 0, PENTATONIC_INTERVALS.size() - 1)
	_sync_root_from_sequencer()
	if quantize_timing and _sequencer != null and is_instance_valid(_sequencer) and bool(_sequencer.get("is_playing")):
		if not _queued_keys.has(idx):
			_queued_keys.append(idx)
		_key_flash[idx] = maxf(_key_flash[idx], 0.55)
		_wake_flash_process()
		queue_redraw()
		return get_key_hz(idx)
	return _trigger_key_now(idx)


func _trigger_key_now(idx: int) -> float:
	var semi := PENTATONIC_INTERVALS[idx]
	var hz := ValleyToyboxSfxScript.compute_pentatonic_hz(current_root_hz, semi)
	ValleyToyboxSfxScript.play_pentatonic_voice(
		instrument_id,
		current_root_hz,
		semi,
		self,
		actor_world_pos,
		0.0,
		"Music",
		true
	)
	_key_flash[idx] = 1.0
	_wake_flash_process()
	if is_active and visible:
		queue_redraw()
	note_played.emit(hz, actor_world_pos)
	return hz


func _process(delta: float) -> void:
	if not is_active or not visible:
		set_process(false)
		return
	var dirty := false
	if _beat_flash > 0.0:
		_beat_flash = maxf(0.0, _beat_flash - delta * 4.5)
		dirty = true
	for i in range(_key_flash.size()):
		if _key_flash[i] > 0.0:
			_key_flash[i] = maxf(0.0, _key_flash[i] - delta * 4.2)
			dirty = true
	if dirty:
		queue_redraw()
	if not _has_active_flash():
		set_process(false)


func _resolve_ui_root() -> Node:
	var par := get_parent()
	while par != null:
		if par.has_method("is_any_modal_open"):
			return par
		par = par.get_parent()
	return null


func _is_blocked_by_modal() -> bool:
	var par := _resolve_ui_root()
	if par != null:
		if par.has_method("is_any_modal_open") and bool(par.call("is_any_modal_open")):
			return true
		var dlg: Variant = par.get("dialogue")
		if dlg != null and bool(dlg.get("is_open")):
			return true
	return false


func _collect_hit_rects() -> Dictionary:
	var hits: Dictionary = {"close": _btn_close}
	for i in range(_key_rects.size()):
		hits["k_%d" % i] = _key_rects[i]
	return hits


func _input(event: InputEvent) -> void:
	if not is_active or not visible or _is_blocked_by_modal():
		return
	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		_kstate.update(self, mm, _collect_hit_rects())
		return
	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed and hit_test_point(st.position):
			if handle_click(st.position):
				var vp_t := get_viewport()
				if vp_t != null:
					vp_t.set_input_as_handled()
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		var mp := mb.position
		_kstate.update(self, mb, _collect_hit_rects())
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			if hit_test_point(mp):
				if handle_click(mp):
					var vp := get_viewport()
					if vp != null:
						vp.set_input_as_handled()
		return
	if event is InputEventKey:
		var ke := event as InputEventKey
		if not ke.pressed or ke.echo:
			return
		if ke.keycode == KEY_ESCAPE:
			ValleyPocketUiThemeScript.play_sfx("close", self)
			close_bar()
			var vp_e := get_viewport()
			if vp_e != null:
				vp_e.set_input_as_handled()
			return
		for ki in range(KEY_SCANCODES.size()):
			if ke.keycode == KEY_SCANCODES[ki] or ke.keycode == KP_SCANCODES[ki]:
				play_key(ki)
				var vp_k := get_viewport()
				if vp_k != null:
					vp_k.set_input_as_handled()
				return


func get_panel_rect() -> Rect2:
	_compute_layout()
	return _bar_rect


func get_key_rect(key_idx: int) -> Rect2:
	_compute_layout()
	if key_idx >= 0 and key_idx < _key_rects.size():
		return _key_rects[key_idx]
	return Rect2()


func get_layout_audit() -> Dictionary:
	_compute_layout()
	var vp := Rect2(Vector2.ZERO, size)
	var rects: Array[Rect2] = [_bar_rect, _btn_close]
	for kr in _key_rects:
		rects.append(kr)
	var overflow := 0
	for r in rects:
		if r.position.x < -0.5 or r.position.y < -0.5 or r.end.x > vp.end.x + 0.5 or r.end.y > vp.end.y + 0.5:
			overflow += 1
	return {
		"compact": _is_compact,
		"overflow": overflow,
		"bar_rect": _bar_rect,
		"key_count": _key_rects.size(),
	}


func hit_test_point(pt: Vector2) -> bool:
	if not is_active or not visible:
		return false
	_compute_layout()
	return _bar_rect.has_point(pt)


func handle_click(mp: Vector2) -> bool:
	if not is_active or not visible:
		return false
	_compute_layout()
	if not _bar_rect.has_point(mp):
		return false
	if _btn_close.has_point(mp):
		ValleyPocketUiThemeScript.play_sfx("close", self)
		close_bar()
		return true
	for i in range(_key_rects.size()):
		if _key_rects[i].has_point(mp):
			play_key(i)
			return true
	return true


func _compute_layout() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	var next_sig := "%d|%d" % [int(vs.x), int(vs.y)]
	if next_sig == _layout_sig and _bar_rect.has_area():
		return
	_layout_sig = next_sig
	_ui_tier = M.ui_tier(vs)
	var is_hi_raw := (vs.x >= 960.0 and vs.y >= 600.0)
	var is_tiny := (_ui_tier == M.TIER_TINY)
	_is_compact = is_tiny

	_key_rects.clear()
	if is_tiny:
		var kw := 26.0
		var gap := 2.0
		var pad_x := 6.0
		var bw := pad_x * 2.0 + kw * 8.0 + gap * 7.0
		var bh := 56.0
		var bx := roundf(158.0 + ((vs.x - 74.0) - 158.0 - bw) * 0.5)
		bx = clampf(bx, 158.0, maxf(8.0, vs.x - bw - 8.0))
		var by := roundf(vs.y - bh - 8.0)
		_bar_rect = Rect2(bx, by, bw, bh)
		_header_rect = Rect2(bx + 4.0, by + 3.0, bw - 8.0, 18.0)
		_btn_close = Rect2(_header_rect.end.x - 18.0, _header_rect.position.y + 1.0, 16.0, 16.0)
		var ky := by + 23.0
		for i in range(8):
			_key_rects.append(Rect2(roundf(bx + pad_x + float(i) * (kw + gap)), ky, kw, 28.0))
	elif not is_hi_raw:
		var kw := 34.0
		var gap := 3.0
		var pad_x := 8.0
		var bw := pad_x * 2.0 + kw * 8.0 + gap * 7.0
		var bh := 64.0
		var safe_l := 140.0
		var safe_r := vs.x - 126.0
		var bx := roundf(safe_l + maxf(0.0, (safe_r - safe_l - bw) * 0.5))
		bx = clampf(bx, 8.0, maxf(8.0, vs.x - bw - 8.0))
		var by := roundf(vs.y - bh - 8.0)
		_bar_rect = Rect2(bx, by, bw, bh)
		_header_rect = Rect2(bx + 5.0, by + 4.0, bw - 10.0, 20.0)
		_btn_close = Rect2(_header_rect.end.x - 20.0, _header_rect.position.y + 1.0, 18.0, 18.0)
		var ky := by + 26.0
		for i in range(8):
			_key_rects.append(Rect2(roundf(bx + pad_x + float(i) * (kw + gap)), ky, kw, 32.0))
	else:
		var kw := 46.0
		var gap := 4.0
		var pad_x := 10.0
		var bw := pad_x * 2.0 + kw * 8.0 + gap * 7.0
		var bh := 80.0
		var bx := roundf((vs.x - bw) * 0.5)
		var by := roundf(vs.y - bh - 16.0)
		_bar_rect = Rect2(bx, by, bw, bh)
		_header_rect = Rect2(bx + 6.0, by + 5.0, bw - 12.0, 24.0)
		_btn_close = Rect2(_header_rect.end.x - 24.0, _header_rect.position.y + 2.0, 20.0, 20.0)
		var ky := by + 32.0
		for i in range(8):
			_key_rects.append(Rect2(roundf(bx + pad_x + float(i) * (kw + gap)), ky, kw, 40.0))


func _draw() -> void:
	if not is_active or not visible:
		return
	_compute_layout()
	var f := M.get_body_font()
	if f == null:
		return

	# Layer 1: Warm cream Millennium floating instrument chassis
	M.draw_chassis(self, _bar_rect, true, COL_BAR_SHELL)

	# Layer 2: Warm cedar wood top header strip with music glyph, title, beat LED & close keycap
	M._draw_round_box(self, _header_rect, COL_WOOD_RAIL, COL_WOOD_RAIL_LO, 1, 5)
	if _header_rect.size.x > 12.0:
		draw_rect(Rect2(_header_rect.position.x + 3.0, _header_rect.position.y + 1.0, _header_rect.size.x - 6.0, 1.0), COL_WOOD_RAIL_HI, true)
	var icon_y := roundf(_header_rect.position.y + (_header_rect.size.y - 12.0) * 0.5)
	M.draw_icon(self, Vector2(_header_rect.position.x + 5.0, icon_y), "music", 12, false, COL_WOOD_TITLE, COL_KEY_FLASH)
	var led_x := _btn_close.position.x - 12.0
	var led_y := roundf(_header_rect.position.y + (_header_rect.size.y - 6.0) * 0.5)
	M.draw_colored_led(self, Vector2(led_x, led_y), _beat_flash > 0.08, COL_BEAT_ON, COL_BEAT_HI)

	var title_x := _header_rect.position.x + 21.0
	var title_w := maxf(24.0, led_x - title_x - 6.0)
	var title_txt := M.fit_text_px(instrument_label, title_w, 12)
	M.draw_text(
		self,
		f,
		Vector2(title_x, M.text_baseline_y(_header_rect.position.y, _header_rect.size.y, 12)),
		title_txt,
		HORIZONTAL_ALIGNMENT_LEFT,
		-1.0,
		12,
		COL_WOOD_TITLE
	)

	M.draw_icon_keycap(
		self,
		_btn_close,
		"close",
		"",
		"normal",
		_kstate.is_pressed("close"),
		_kstate.is_hovered("close")
	)

	# Layer 3: 8 tactile pentatonic cream/wood keycaps
	for i in range(_key_rects.size()):
		var kr := _key_rects[i]
		var kid := "k_%d" % i
		var flash := _key_flash[i]
		var is_tonic := (i == 0 or i == 5)
		var base_face := COL_KEY_TONIC if is_tonic else COL_KEY_CREAM
		if flash > 0.02:
			base_face = base_face.lerp(COL_KEY_FLASH, clampf(flash, 0.0, 1.0))
		var pressed := _kstate.is_pressed(kid) or flash > 0.35
		var hovered := _kstate.is_hovered(kid)
		var face := M.draw_tinted_keycap(self, kr, base_face, pressed, hovered)
		if flash > 0.12:
			M._draw_round_box(self, Rect2(face.position.x + 1.0, face.position.y + 1.0, face.size.x - 2.0, face.size.y - 2.0), COL_TRANSPARENT_WARM, M.COL_HOT, 1, 3)

		var deg_lbl := KEY_DEGREE_LABELS[i]
		var sol_lbl := SOLFEGE_LABELS[i]
		if _is_compact:
			M.draw_text(
				self,
				f,
				Vector2(face.position.x, M.text_baseline_y(face.position.y, face.size.y, 12)),
				deg_lbl,
				HORIZONTAL_ALIGNMENT_CENTER,
				face.size.x,
				12,
				COL_KEY_INK
			)
		else:
			var top_h := floorf(face.size.y * 0.52)
			M.draw_text(
				self,
				f,
				Vector2(face.position.x, M.text_baseline_y(face.position.y, top_h, 12)),
				sol_lbl,
				HORIZONTAL_ALIGNMENT_CENTER,
				face.size.x,
				12,
				COL_KEY_INK
			)
			M.draw_text(
				self,
				f,
				Vector2(face.position.x, M.text_baseline_y(face.position.y + top_h - 1.0, face.size.y - top_h, 12)),
				deg_lbl,
				HORIZONTAL_ALIGNMENT_CENTER,
				face.size.x,
				12,
				COL_KEY_SUB
			)
