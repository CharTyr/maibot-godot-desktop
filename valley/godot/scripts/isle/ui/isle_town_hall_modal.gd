extends Control
class_name IsleTownHallModal
## Carbon's Dual-Resolution (1320x828 & 540x360) Resident Services Hall Counter Modal (小葵柜台).
## <= 2 Layers (Chassis -> Recessed LCD + 1px hairlines), pure [close] icon, single Coral CTA, zero pure black!
## 4 Tabs (0ms instant switch):
##   1. 岛歌编曲 (16-beat dark oscilloscope sequencer + 3 presets + live playback cursor)
##   2. 岛旗绘制 (16x16 warm palette pixel canvas + Flood Fill / Undo / 4 Presets + live flagpole preview)
##   3. 岛屿条例 (2x2 symmetric cards w/ hardware LEDs + 20k Bell enact CTA)
##   4. 宅地 / 营造指南

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleTownHallScript = preload("res://scripts/isle/facilities/isle_town_hall.gd")
const IsleConstructionScript = preload("res://scripts/isle/facilities/isle_construction.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")
const IsleVillagersScript = preload("res://scripts/isle/social/isle_villagers.gd")

signal save_tune_requested(notes: Array)
signal save_flag_requested(pixels: PackedInt32Array)
signal enact_ordinance_requested(ord_id: String)
signal buy_plot_requested()
signal closed()

const TABS := [
	{"id": "tune", "label": "旋律", "short": "旋律", "icon": "music"},
	{"id": "flag", "label": "旗帜", "short": "旗帜", "icon": "flag"},
	{"id": "ordinance", "label": "条例", "short": "条例", "icon": "star"},
	{"id": "infra", "label": "基建", "short": "基建", "icon": "bridge"},
]
const ORDINANCE_EFFECT_ZH: Dictionary = {
	"beautiful": "花木繁茂 · 减少杂草与垃圾",
	"early_bird": "晨间更早活跃 · 居民早起",
	"night_owl": "夜间延长活动 · 居民晚睡",
	"bell_boom": "买卖与收购价格提升 20%",
}

const STAR_STAMP_DUR_S: float = 0.180
const STAR_STAMP_STAGGER_S: float = 0.045
const STAR_STAMP_START_SCALE: float = 0.88

var db: IsleContentDBScript
var town_hall: IsleTownHallScript
var construction: IsleConstructionScript
var wallet: IsleWalletScript
var villagers: IsleVillagersScript
var concert: Variant = null
var diy: Variant = null
var thumb_baker: Variant = null
var tile_map: Variant = null
var _star_anim_t: float = 1.0

var is_open: bool = false
var active_tab: String = "tune"
var _is_compact: bool = false
var _tier: int = M.TIER_DESKTOP

# Editable working buffers
var _edit_tune: Array[int] = []
var _edit_flag: PackedInt32Array = PackedInt32Array()
var _flag_undo: Array[PackedInt32Array] = []
var _flag_color_idx: int = 2
var _flag_tool: String = "pen" # "pen" | "fill"
var _flag_mirror_x: bool = false
var _flag_tex_dirty: bool = true
var _flag_img: Image = null
var _flag_tex: ImageTexture = null
var _flag_preset_cursor: int = 0
var _tune_preset_cursor: int = -1
var _flag_dragging: bool = false
var _tune_dragging: bool = false
var _tune_playing: bool = false
var _tune_play_step: int = -1
var _tune_play_acc: float = 0.0
var _tune_player: AudioStreamPlayer = null
var _tune_base_wav: AudioStreamWAV = null
var _sel_tune_col: int = 0
var _sel_ordinance: String = "beautiful"
var _infra_sub := "plot"
var _status_msg := ""

# Cached layout rects
var _panel_rect: Rect2 = Rect2()
var _close_rect: Rect2 = Rect2()
var _body_rect: Rect2 = Rect2()
var _cta_rect: Rect2 = Rect2()
var _tab_rects: Array[Rect2] = []
var _hit_boxes: Array[Dictionary] = [] # [{rect, kind, val}]
var _flag_canvas_rect: Rect2 = Rect2()
var _flag_cell_px: float = 18.0
var _tune_col_rects: Array[Rect2] = []
var _kstate: M.KeycapState = M.KeycapState.new()


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	set_process(false)
	resized.connect(_on_resized)


func _on_resized() -> void:
	if is_open:
		_compute_layout()
		queue_redraw()


func setup(p_db: IsleContentDBScript, p_th: IsleTownHallScript, p_con: IsleConstructionScript, p_wallet: IsleWalletScript, p_vil: IsleVillagersScript, p_baker: Variant = null) -> void:
	db = p_db
	town_hall = p_th
	construction = p_con
	wallet = p_wallet
	villagers = p_vil
	thumb_baker = p_baker


func setup_m6(_p_eval: Variant = null, p_concert: Variant = null, p_diy: Variant = null) -> void:
	concert = p_concert
	diy = p_diy


func open_modal(initial_tab: String = "tune") -> void:
	is_open = true
	visible = true
	active_tab = initial_tab if initial_tab in ["tune", "flag", "ordinance", "infra"] else ("ordinance" if initial_tab == "rating" else "tune")
	_status_msg = ""
	_tune_playing = false
	_tune_play_step = -1
	_stop_tune_audio()
	set_process(false)
	_flag_undo.clear()
	_flag_tex_dirty = true
	_hit_boxes.clear()
	_tune_col_rects.clear()
	_kstate.reset(self)
	_infra_sub = "guide" if villagers != null and villagers.manager_only else "plot"
	if town_hall != null:
		_edit_tune = town_hall.tune.duplicate()
		_edit_flag = town_hall.flag_pixels.duplicate()
		if not town_hall.active_ordinance.is_empty():
			_sel_ordinance = town_hall.active_ordinance
	else:
		_edit_tune = IsleTownHallScript.DEFAULT_TUNE.duplicate()
		_edit_flag = IsleTownHallScript.build_preset_flag(0)
	_compute_layout()
	IsleMotionScript.animate_modal_open(self)
	ValleyPocketUiTheme.play_sfx("open", self)
	queue_redraw()


func close_modal() -> void:
	if not is_open:
		return
	is_open = false
	_tune_playing = false
	_flag_dragging = false
	_tune_dragging = false
	_stop_tune_audio()
	set_process(false)
	_hit_boxes.clear()
	_tune_col_rects.clear()
	_kstate.reset(self)
	IsleMotionScript.animate_modal_close(self, func() -> void:
		closed.emit()
	)


func _ensure_tune_audio() -> void:
	if DisplayServer.get_name() == "headless":
		return
	if _tune_base_wav == null:
		var sr := 22050
		var dur := 0.55
		var samples := int(float(sr) * dur)
		var pcm := PackedByteArray()
		pcm.resize(samples * 2)
		var base_hz := 440.0
		for s in range(samples):
			var t := float(s) / float(sr)
			var env := minf(1.0, t / 0.012) * exp(-t * 6.5)
			var wave := (sin(TAU * base_hz * t) * 0.72 + sin(TAU * base_hz * 2.0 * t) * 0.20 + sin(TAU * base_hz * 3.0 * t) * 0.06) * env * 0.32
			var iv := clampi(int(round(wave * 32767.0)), -32768, 32767)
			pcm[s * 2] = iv & 0xFF
			pcm[s * 2 + 1] = (iv >> 8) & 0xFF
		_tune_base_wav = AudioStreamWAV.new()
		_tune_base_wav.format = AudioStreamWAV.FORMAT_16_BITS
		_tune_base_wav.mix_rate = sr
		_tune_base_wav.stereo = false
		_tune_base_wav.data = pcm
	if _tune_player == null:
		_tune_player = AudioStreamPlayer.new()
		_tune_player.bus = "SFX"
		_tune_player.stream = _tune_base_wav
		_tune_player.volume_db = -9.5
		add_child(_tune_player)


func _play_preview_note(note_idx: int) -> void:
	if not is_inside_tree() or DisplayServer.get_name() == "headless":
		return
	var hz := IsleTownHallScript.get_note_freq_hz(note_idx)
	if hz <= 0.0:
		return
	_ensure_tune_audio()
	if _tune_player == null:
		return
	_tune_player.stop()
	_tune_player.pitch_scale = clampf(hz / 440.0, 0.25, 4.0)
	_tune_player.play()


func _stop_tune_audio() -> void:
	if is_instance_valid(_tune_player):
		_tune_player.stop()


func _rebuild_flag_tex_if_needed() -> void:
	if not _flag_tex_dirty and _flag_tex != null:
		return
	_flag_tex_dirty = false
	if _flag_img == null:
		_flag_img = Image.create(16, 16, false, Image.FORMAT_RGBA8)
	for y in range(16):
		for x in range(16):
			var cidx := clampi(_edit_flag[y * 16 + x] if y * 16 + x < _edit_flag.size() else 0, 0, 15)
			_flag_img.set_pixel(x, y, Color.html(IsleTownHallScript.FLAG_PALETTE_HEX[cidx]))
	if _flag_tex == null:
		_flag_tex = ImageTexture.create_from_image(_flag_img)
	else:
		_flag_tex.update(_flag_img)


func set_status(msg: String) -> void:
	_status_msg = msg
	queue_redraw()


func get_panel_rect() -> Rect2:
	_compute_layout()
	return _panel_rect


func _process(delta: float) -> void:
	if not is_open or not _tune_playing:
		set_process(false)
		return
	_tune_play_acc += delta
	if _tune_play_acc >= 0.18:
		_tune_play_acc -= 0.18
		_tune_play_step += 1
		if _tune_play_step >= 16:
			_tune_playing = false
			_tune_play_step = -1
			_stop_tune_audio()
			set_process(false)
		else:
			var nv := _edit_tune[_tune_play_step] if _tune_play_step < _edit_tune.size() else 14
			if nv != 13 and nv != 14:
				_play_preview_note(nv)
		queue_redraw()


func _compute_layout() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	_tier = M.ui_tier(vs)
	_is_compact = (_tier != M.TIER_DESKTOP)
	var is_tiny := (_tier == M.TIER_TINY)
	var is_large := (_tier == M.TIER_DESKTOP and vs.x >= 860.0 and vs.y >= 540.0)
	var pw: float = minf(vs.x - 16.0, 520.0 if is_tiny else (616.0 if _tier == M.TIER_WIDE_SHORT else (840.0 if is_large else 636.0)))
	var ph: float = minf(vs.y - 16.0, 346.0 if is_tiny else (346.0 if _tier == M.TIER_WIDE_SHORT else (524.0 if is_large else 398.0)))
	var px := roundf((vs.x - pw) * 0.5)
	var py := roundf((vs.y - ph) * 0.5)
	_panel_rect = Rect2(px, py, pw, ph)
	var pad := 10.0 if not is_large else 16.0
	var hdr_h := 36.0 if not is_large else M.SP_48
	var cw := 26.0 if is_tiny else (32.0 if is_large else 28.0)
	var ch := 24.0 if not is_large else 30.0
	_close_rect = Rect2(px + pw - pad - cw, roundf(py + (hdr_h - ch) * 0.5), cw, ch)

	_tab_rects.clear()
	var groove_clear := 6.0 if _is_compact else 8.0
	var tab_y := py + hdr_h + 2.0 + groove_clear
	var tab_h := 22.0 if _tier != M.TIER_DESKTOP else (28.0 if is_large else 24.0)
	var tab_gap := 5.0 if is_tiny else (8.0 if is_large else 6.0)
	var inner_w := pw - pad * 2.0
	var tab_w := floorf((inner_w - tab_gap * float(TABS.size() - 1)) / float(TABS.size()))
	for i in range(TABS.size()):
		var tx := px + pad + float(i) * (tab_w + tab_gap)
		var cur_tw := tab_w if i < TABS.size() - 1 else (px + pw - pad - tx)
		_tab_rects.append(Rect2(tx, tab_y, cur_tw, tab_h))

	var cta_h := 26.0 if _tier != M.TIER_DESKTOP else (34.0 if is_large else 28.0)
	var base_cta_w := 116.0 if is_tiny else (156.0 if is_large else 132.0)
	var cta_info := _compute_cta_info()
	var need_cta_w := ceilf(M.measure_text_px(String(cta_info["label"]), 12) + 36.0)
	var cta_w := clampf(maxf(base_cta_w, need_cta_w), base_cta_w, floorf(inner_w * 0.56))
	var cta_y := py + ph - pad - cta_h
	var body_y := tab_y + tab_h + (6.0 if not is_large else 10.0)
	_body_rect = Rect2(px + pad, body_y, inner_w, cta_y - body_y - (6.0 if not is_large else 10.0))
	_cta_rect = Rect2(px + pw - pad - cta_w, cta_y, cta_w, cta_h)
	var max_cell := 18.0 if is_large else (13.0 if _tier == M.TIER_DESKTOP else 11.0)
	_flag_cell_px = clampf(floorf((_body_rect.size.y - M.SP_8) / 16.0), 1.0, max_cell)
	var side := _flag_cell_px * 16.0
	_flag_canvas_rect = Rect2(_body_rect.position.x + (18.0 if is_large else 14.0), roundf(_body_rect.get_center().y - side * 0.5), side, side)


func _collect_hit_rects() -> Dictionary:
	var hits: Dictionary = {"close": _close_rect, "cta": _cta_rect}
	for i in range(_tab_rects.size()):
		hits["tab_%d" % i] = _tab_rects[i]
	for hi in range(_hit_boxes.size()):
		var hb := _hit_boxes[hi]
		var hk := String(hb.get("hit_key", ""))
		if not hk.is_empty():
			hits[hk] = hb["rect"] as Rect2
	return hits


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	_kstate.update(self, event, _collect_hit_rects())
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if not mb.pressed:
			_flag_dragging = false
			_tune_dragging = false
			return
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			if active_tab == "flag" and _flag_canvas_rect.has_point(mb.position):
				_eyedrop_flag_at(mb.position)
				accept_event(); return
			ValleyPocketUiTheme.play_sfx("close", self)
			close_modal()
			accept_event()
			return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		var mp := mb.position
		if _close_rect.has_point(mp) or not _panel_rect.has_point(mp):
			ValleyPocketUiTheme.play_sfx("close", self)
			close_modal()
			accept_event()
			return
		for i in range(_tab_rects.size()):
			if _tab_rects[i].has_point(mp):
				var nid := String((TABS[i] as Dictionary)["id"])
				if nid != active_tab:
					active_tab = nid
					_tune_playing = false
					_tune_play_step = -1
					_stop_tune_audio()
					set_process(false)
					_status_msg = ""
					_hit_boxes.clear()
					_tune_col_rects.clear()
					_compute_layout()
					ValleyPocketUiTheme.play_sfx("tab", self)
					queue_redraw()
				accept_event()
				return
		if _cta_rect.has_point(mp):
			_trigger_primary_cta()
			accept_event()
			return
		# Tab-specific interactive hits
		if active_tab == "flag" and _flag_canvas_rect.has_point(mp):
			_flag_push_undo()
			_apply_flag_at(mp)
			_flag_dragging = (_flag_tool == "pen")
			accept_event()
			return
		if active_tab == "tune":
			for ci in range(_tune_col_rects.size()):
				if _tune_col_rects[ci].has_point(mp):
					_set_tune_at(ci, mp.y)
					_tune_dragging = true
					accept_event()
					return
		for hb in _hit_boxes:
			if (hb["rect"] as Rect2).has_point(mp):
				_handle_hit(String(hb["kind"]), hb["val"])
				accept_event()
				return
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if (_flag_dragging or _tune_dragging) and (mm.button_mask & MOUSE_BUTTON_MASK_LEFT) == 0:
			_flag_dragging = false
			_tune_dragging = false
			return
		var mp2 := mm.position
		if _flag_dragging and active_tab == "flag" and _flag_canvas_rect.has_point(mp2):
			_apply_flag_at(mp2)
		elif _tune_dragging and active_tab == "tune":
			for ci in range(_tune_col_rects.size()):
				if _tune_col_rects[ci].has_point(mp2):
					_set_tune_at(ci, mp2.y)
					break


func _trigger_primary_cta() -> void:
	match active_tab:
		"tune":
			ValleyPocketUiTheme.play_sfx("confirm", self)
			save_tune_requested.emit(_edit_tune.duplicate())
		"flag":
			ValleyPocketUiTheme.play_sfx("confirm", self)
			save_flag_requested.emit(_edit_flag.duplicate())
		"ordinance":
			ValleyPocketUiTheme.play_sfx("confirm", self)
			enact_ordinance_requested.emit(_sel_ordinance)
		"infra":
			if _infra_sub == "plot":
				ValleyPocketUiTheme.play_sfx("confirm", self)
				buy_plot_requested.emit()
			else:
				active_tab = "ordinance"
				queue_redraw()


func _handle_hit(kind: String, val: Variant) -> void:
	ValleyPocketUiTheme.play_sfx("tab", self)
	match kind:
		"tune_play":
			_tune_playing = not _tune_playing
			_tune_play_step = -1
			_tune_play_acc = 0.18
			if not _tune_playing:
				_stop_tune_audio()
			set_process(_tune_playing and is_open)
			queue_redraw()
		"tune_preset_cycle":
			var presets_c := db.town_hall_data.get("tune_presets", []) as Array if db != null else []
			if not presets_c.is_empty():
				_tune_preset_cursor = (_tune_preset_cursor + 1) % presets_c.size()
				var p_arr_c: Array = (presets_c[_tune_preset_cursor] as Dictionary).get("notes", []) as Array
				if p_arr_c.size() == 16:
					_edit_tune.clear()
					for n_vc in p_arr_c:
						_edit_tune.append(clampi(int(n_vc), 0, 15))
					queue_redraw()
		"tune_preset":
			var p_arr: Array = val as Array
			if p_arr.size() == 16:
				_edit_tune.clear()
				for n_v in p_arr:
					_edit_tune.append(clampi(int(n_v), 0, 15))
				queue_redraw()
		"flag_color":
			_flag_color_idx = clampi(int(val), 0, 15)
			queue_redraw()
		"flag_tool":
			var t := String(val)
			if t == "pen" or t == "fill":
				_flag_tool = t
			elif t == "mirror":
				_flag_mirror_x = not _flag_mirror_x
			elif t == "undo" and not _flag_undo.is_empty():
				_edit_flag = _flag_undo.pop_back() as PackedInt32Array
				_flag_tex_dirty = true
			elif t == "preset":
				_flag_push_undo()
				_flag_preset_cursor = (_flag_preset_cursor + 1) % 4
				_edit_flag = IsleTownHallScript.build_preset_flag(_flag_preset_cursor)
				_flag_tex_dirty = true
			queue_redraw()
		"ord_pick":
			_sel_ordinance = String(val)
			queue_redraw()


func _flag_push_undo() -> void:
	_flag_undo.append(_edit_flag.duplicate())
	if _flag_undo.size() > 16:
		_flag_undo.remove_at(0)


func _eyedrop_flag_at(mp: Vector2) -> void:
	var fx := clampi(int(floor((mp.x - _flag_canvas_rect.position.x) / _flag_cell_px)), 0, 15)
	var fy := clampi(int(floor((mp.y - _flag_canvas_rect.position.y) / _flag_cell_px)), 0, 15)
	var idx := fy * 16 + fx
	if idx >= 0 and idx < _edit_flag.size():
		_flag_color_idx = clampi(int(_edit_flag[idx]), 0, 15)
		ValleyPocketUiTheme.play_sfx("press", self)
		queue_redraw()


func _apply_flag_at(mp: Vector2) -> void:
	var fx := clampi(int(floor((mp.x - _flag_canvas_rect.position.x) / _flag_cell_px)), 0, 15)
	var fy := clampi(int(floor((mp.y - _flag_canvas_rect.position.y) / _flag_cell_px)), 0, 15)
	var idx := fy * 16 + fx
	if idx < 0 or idx >= _edit_flag.size():
		return
	if _flag_tool == "pen":
		var changed := false
		if _edit_flag[idx] != _flag_color_idx:
			_edit_flag[idx] = _flag_color_idx
			changed = true
		if _flag_mirror_x:
			var midx := fy * 16 + (15 - fx)
			if _edit_flag[midx] != _flag_color_idx:
				_edit_flag[midx] = _flag_color_idx
				changed = true
		if changed:
			_flag_tex_dirty = true
			queue_redraw()
	else:
		var old_c := _edit_flag[idx]
		if old_c == _flag_color_idx:
			return
		var q: Array[Vector2i] = [Vector2i(fx, fy)]
		while not q.is_empty():
			var c: Vector2i = q.pop_front() as Vector2i
			var ci := c.y * 16 + c.x
			if _edit_flag[ci] != old_c:
				continue
			_edit_flag[ci] = _flag_color_idx
			for d4: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var nx := c.x + d4.x; var ny := c.y + d4.y
				if nx >= 0 and nx < 16 and ny >= 0 and ny < 16 and _edit_flag[ny * 16 + nx] == old_c:
					q.append(Vector2i(nx, ny))
		_flag_tex_dirty = true
		queue_redraw()


func _set_tune_at(col: int, my: float) -> void:
	if col < 0 or col >= 16 or col >= _tune_col_rects.size():
		return
	var r := _tune_col_rects[col]
	var frac := clampf((r.end.y - my) / maxf(1.0, r.size.y), 0.0, 0.999)
	var nv := clampi(int(floor(frac * 16.0)), 0, 15)
	_sel_tune_col = col
	if _edit_tune.size() < 16:
		_edit_tune = IsleTownHallScript.DEFAULT_TUNE.duplicate()
	if _edit_tune[col] != nv:
		_edit_tune[col] = nv
		if nv != 13 and nv != 14:
			_play_preview_note(nv)
		else:
			ValleyPocketUiTheme.play_sfx("press", self)
		queue_redraw()


func _get_infra_state() -> Dictionary:
	var max_cap := IsleVillagersScript.MAX_VILLAGERS
	var plot_cost := IsleVillagersScript.PLOT_KIT_COST
	var v_now := villagers.get_villager_count() if villagers != null else 0
	var e_now := villagers.get_empty_plot_ids().size() if villagers != null else 0
	var total_plots := villagers.plots.size() if villagers != null else (v_now + e_now)
	var sold_now := maxi(0, total_plots - v_now - e_now)
	var total_b := (wallet.pocket_bells + wallet.abd_bells) if wallet != null else 0
	var plots_full := total_plots >= max_cap
	var can_afford := total_b >= plot_cost
	var short_by := maxi(0, plot_cost - total_b)
	var th_stage := town_hall.stage if town_hall != null else 0
	return {
		"max_cap": max_cap,
		"plot_cost": plot_cost,
		"v_now": v_now,
		"e_now": e_now,
		"sold_now": sold_now,
		"total_plots": total_plots,
		"total_b": total_b,
		"plots_full": plots_full,
		"can_afford": can_afford,
		"short_by": short_by,
		"th_stage": th_stage,
	}


func _compute_cta_info() -> Dictionary:
	var icon := "check"
	var label := "保存旋律"
	var style := "coral"
	match active_tab:
		"tune":
			label = "保存旋律"
		"flag":
			label = "升起旗帜"
		"ordinance":
			label = "颁布条例"
		"infra":
			if _infra_sub == "plot":
				var st := _get_infra_state()
				if bool(st["plots_full"]):
					icon = "check"
					label = "宅地已满"
					style = "locked"
				else:
					icon = "home"
					label = "购买宅地 · %s G" % IsleWalletScript.format_number(int(st["plot_cost"]))
					style = "coral" if bool(st["can_afford"]) else "locked"
			else:
				label = "返回条例"
	return {"icon": icon, "label": label, "style": style}


func _draw() -> void:
	if not is_open:
		return
	_compute_layout()
	_hit_boxes.clear()
	_tune_col_rects.clear()
	var f := M.get_body_font()
	if f == null:
		return

	draw_rect(Rect2(Vector2.ZERO, size), M.COL_BACKDROP, true)
	M.draw_chassis(self, _panel_rect, true, M.COL_PANEL)

	var title_s := "居民服务处"
	var total_b := (wallet.pocket_bells + wallet.abd_bells) if wallet != null else 0
	var bal_txt := "%s G" % IsleWalletScript.format_number(total_b)
	var bal_w := maxf(104.0, M.measure_text_px(bal_txt, 12) + 46.0)
	var bal_r := Rect2(_close_rect.position.x - bal_w - 8.0, _close_rect.position.y + 1.0, bal_w, _close_rect.size.y - 2.0)
	var is_large_hdr := (_tier == M.TIER_DESKTOP and size.x >= 860.0 and size.y >= 540.0)
	M.draw_module_header(self, _panel_rect, title_s, f, not is_large_hdr, bal_r.position.x - 8.0, true, false)

	M.draw_badge_pill(self, bal_r, "bell_bag", bal_txt, Color("#FAF3DF"), M.COL_GOLD, M.COL_INK_DEEP)
	M.draw_icon_keycap(self, _close_rect, "close", "", "normal", _kstate.is_pressed("close"), _kstate.is_hovered("close"))

	# 5 Tabs (pressed ONLY on live mouse-down!)
	for i in range(TABS.size()):
		var td := TABS[i] as Dictionary
		var is_act := (String(td["id"]) == active_tab)
		var lbl := String(td["label"])
		var tk := "tab_%d" % i
		M.draw_icon_keycap(self, _tab_rects[i], String(td["icon"]), lbl, "mint" if is_act else "normal", _kstate.is_pressed(tk), _kstate.is_hovered(tk))

	# Main LCD body
	if active_tab == "tune":
		_draw_tune_tab(f)
	elif active_tab == "flag":
		_draw_flag_tab(f)
	elif active_tab == "ordinance":
		_draw_ordinance_tab(f)
	else:
		_draw_infra_tab(f)

	# Footer status readout + single CTA (zero duplicated cost on infra!)
	var foot_y := _cta_rect.position.y
	var foot_h := _cta_rect.size.y
	var pill_x := _body_rect.position.x
	var pill_w := _cta_rect.position.x - pill_x - 10.0
	var foot_icon := "music"
	var foot_txt := _status_msg
	var foot_plain_readout := false
	var foot_text_col := M.COL_SCREEN_INK
	var cta_info := _compute_cta_info()
	var cta_icon := String(cta_info["icon"])
	var cta_lbl := String(cta_info["label"])
	var cta_style := String(cta_info["style"])
	match active_tab:
		"flag":
			foot_icon = "flag"
		"ordinance":
			foot_icon = "coin"
		"infra":
			if _infra_sub == "plot":
				var st := _get_infra_state()
				if foot_txt.is_empty():
					foot_plain_readout = true
					if bool(st["plots_full"]):
						foot_icon = "check"
						foot_txt = "已达 %d 户宅地上限" % int(st["max_cap"])
						foot_text_col = M.COL_ACCENT_TEXT
					elif not bool(st["can_afford"]):
						foot_icon = "alert"
						foot_txt = "余额不足 · 还差 %s G" % IsleWalletScript.format_number(int(st["short_by"]))
						foot_text_col = M.COL_HOT_SIDE
				else:
					foot_icon = "home"
			else:
				foot_icon = "bridge"

	if not foot_txt.is_empty() and pill_w >= 48.0:
		if foot_plain_readout:
			var fx := roundf(pill_x + 2.0)
			if not foot_icon.is_empty():
				M.draw_icon(self, Vector2(fx, roundf(foot_y + (foot_h - 12.0) * 0.5)), foot_icon, 12)
				fx += 16.0
			var avail_fw := maxf(16.0, pill_x + pill_w - fx)
			M.draw_text(self, f, Vector2(fx, M.text_baseline_y(foot_y, foot_h, 12)), M.fit_text_px(foot_txt, avail_fw, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, foot_text_col)
		else:
			M.draw_badge_pill(self, Rect2(pill_x, foot_y, pill_w, foot_h), foot_icon, foot_txt, Color("#F3EFE2"), M.COL_RULE, M.COL_SCREEN_INK)
	M.draw_icon_keycap(self, _cta_rect, cta_icon, cta_lbl, cta_style, _kstate.is_pressed("cta") and cta_style != "locked", _kstate.is_hovered("cta") and cta_style != "locked")


func _draw_tune_tab(f: Font) -> void:
	M.draw_lcd_screen(self, _body_rect, true, true)
	var is_tiny := (_tier == M.TIER_TINY)
	var pad := 8.0 if _tier != M.TIER_DESKTOP else 12.0
	var top_h := 24.0 if _tier != M.TIER_DESKTOP else 26.0
	var y0 := _body_rect.position.y + 6.0
	var play_r := Rect2(_body_rect.position.x + pad, y0, 62.0 if is_tiny else 72.0, top_h)
	M.draw_icon_keycap(self, play_r, "music", "停止" if _tune_playing else "试听", "mint" if _tune_playing else "normal", _kstate.is_pressed("tune_play"), _kstate.is_hovered("tune_play"))
	_hit_boxes.append({"rect": play_r, "kind": "tune_play", "val": true, "hit_key": "tune_play"})

	var presets := db.town_hall_data.get("tune_presets", []) as Array if db != null else []
	if not presets.is_empty():
		var cur_p_lbl := "预设"
		if _tune_preset_cursor >= 0 and _tune_preset_cursor < presets.size():
			var p_nm := String((presets[_tune_preset_cursor] as Dictionary).get("name", "预设"))
			cur_p_lbl = p_nm if is_tiny else ("预设·%s" % p_nm)
		var max_pw := maxf(76.0, _body_rect.end.x - pad - 112.0 - (play_r.end.x + 8.0))
		var pw := clampf(roundf(M.measure_text_px(cur_p_lbl, 12) + 34.0), 76.0 if is_tiny else 88.0, minf(148.0, max_pw))
		var pr := Rect2(play_r.end.x + 8.0, y0, pw, top_h)
		M.draw_icon_keycap(self, pr, "cycle", cur_p_lbl, "normal", _kstate.is_pressed("tune_preset_cycle"), _kstate.is_hovered("tune_preset_cycle"))
		_hit_boxes.append({"rect": pr, "kind": "tune_preset_cycle", "val": true, "hit_key": "tune_preset_cycle"})

	var nv_cur := _edit_tune[_sel_tune_col] if _sel_tune_col < _edit_tune.size() else 7
	var note_lbl := IsleTownHallScript.NOTE_LABELS[clampi(nv_cur, 0, 15)]
	var read_s := "%02d · %s" % [_sel_tune_col + 1, note_lbl]
	M.draw_text(self, f, Vector2(_body_rect.end.x - pad - 104.0, M.text_baseline_y(y0, top_h, 12)), read_s, HORIZONTAL_ALIGNMENT_RIGHT, 104.0, 12, M.COL_SCOPE_INK)

	# 16 dynamic integer columns sized from _body_rect width
	var col_gap := 2.0 if is_tiny else 3.0
	var col_w := floorf((_body_rect.size.x - pad * 2.0 - 15.0 * col_gap) / 16.0)
	var total_w := 16.0 * col_w + 15.0 * col_gap
	var gx0 := roundf(_body_rect.position.x + (_body_rect.size.x - total_w) * 0.5)
	var gy0 := y0 + top_h + 8.0
	var col_h := _body_rect.end.y - gy0 - 18.0

	for ci in range(16):
		var cx := gx0 + float(ci) * (col_w + col_gap)
		var cr := Rect2(cx, gy0, col_w, col_h)
		_tune_col_rects.append(cr)
		if ci > 0 and ci % 4 == 0:
			draw_rect(Rect2(cx - col_gap * 0.5 - 1.0, gy0, 1.0, col_h), Color("#6E685E"), true)
		draw_rect(cr, Color("#35322E") if ci % 2 == 0 else Color("#3A3732"), true)
		var nv := _edit_tune[ci] if ci < _edit_tune.size() else 7
		var frac := float(nv) / 15.0
		var knob_h := 16.0 if _tier != M.TIER_DESKTOP else 18.0
		var ky := roundf(cr.end.y - knob_h - frac * (col_h - knob_h))
		var kcol := Color("#F08A5D") if nv <= 4 else (Color("#E6B84C") if nv <= 9 else (Color("#8FD6A0") if nv <= 12 else Color("#78C4E4")))
		var kr := Rect2(cx + 2.0, ky, col_w - 4.0, knob_h)
		var is_cur_col := (ci == _tune_play_step or ci == _sel_tune_col)
		M._draw_round_box(self, kr, kcol, Color("#FFFDF4") if is_cur_col else kcol.darkened(0.36), 1, 4)
		if kr.size.x > 6.0:
			draw_rect(Rect2(kr.position.x + 2.0, kr.position.y + 1.0, kr.size.x - 4.0, 1.0), kcol.lightened(0.28), true)
		var nl := IsleTownHallScript.NOTE_LABELS[clampi(nv, 0, 15)]
		M.draw_text(self, f, Vector2(cx, M.text_baseline_y(kr.position.y, kr.size.y, 12)), nl, HORIZONTAL_ALIGNMENT_CENTER, col_w, 12, M.COL_INK_DEEP)
		M.draw_led(self, Vector2(roundf(cx + (col_w - 6.0) * 0.5), cr.end.y + 4.0), is_cur_col)


func _draw_flag_tab(f: Font) -> void:
	M.draw_lcd_screen(self, _body_rect, false, true)
	_rebuild_flag_tex_if_needed()
	var is_large := (_tier == M.TIER_DESKTOP and size.x >= 860.0 and size.y >= 540.0)
	var canvas_sz := _flag_canvas_rect.size.x
	var left_w := canvas_sz + (36.0 if is_large else 28.0)
	var cx0 := _flag_canvas_rect.position.x
	var cy0 := _flag_canvas_rect.position.y
	draw_rect(_flag_canvas_rect.grow(2.0), M.COL_LINE, true)
	if _flag_tex != null:
		draw_texture_rect(_flag_tex, _flag_canvas_rect, false)
	# Subtle 1px grid lines (center symmetry axis slightly stronger)
	for g in range(1, 16):
		var gc := Color(0.35, 0.33, 0.29, 0.28 if g == 8 else 0.14)
		draw_rect(Rect2(cx0 + float(g) * _flag_cell_px, cy0, 1.0, canvas_sz), gc, true)
		draw_rect(Rect2(cx0, cy0 + float(g) * _flag_cell_px, canvas_sz, 1.0), gc, true)

	var div_x := _body_rect.position.x + left_w
	M.draw_hairline(self, div_x, _body_rect.position.y + 10.0, _body_rect.size.y - 20.0, true)

	# Right panel: 8x2 Warm Palette + 5 Tool Keycaps + Live Mini Flagpole Preview
	var rx := div_x + (10.0 if not is_large else 20.0)
	var rw := _body_rect.end.x - rx - (10.0 if not is_large else 20.0)
	var sg := 4.0 if not is_large else 6.0
	var sw := floorf((rw - 7.0 * sg) / 8.0)
	var sh := 20.0 if _tier != M.TIER_DESKTOP else (28.0 if is_large else 24.0)
	var pal_h := 2.0 * sh + sg
	var g1 := 6.0 if _body_rect.size.y < 160.0 else (10.0 if not is_large else 16.0)
	var th := 22.0 if _tier != M.TIER_DESKTOP else (28.0 if is_large else 24.0)
	var g2 := 6.0 if _body_rect.size.y < 160.0 else (10.0 if not is_large else 18.0)
	var prev_h := clampf(_body_rect.size.y - pal_h - g1 - th - g2 - 24.0, 40.0, 88.0)
	var prev_w := roundf(prev_h * 1.45)
	var prev_box_h := prev_h + 12.0
	var total_rh := pal_h + g1 + th + g2 + prev_box_h
	var ry := roundf(_body_rect.position.y + (_body_rect.size.y - total_rh) * 0.5)
	for ci in range(16):
		var sc := ci % 8
		var sr := ci / 8
		var r := Rect2(rx + float(sc) * (sw + sg), ry + float(sr) * (sh + sg), sw, sh)
		var fk_c := "flag_col_%d" % ci
		var is_sel_c := (ci == _flag_color_idx)
		draw_rect(r, M.COL_HOT if is_sel_c else (M.COL_INK if _kstate.is_hovered(fk_c) else M.COL_LINE), true)
		draw_rect(r.grow(-2.0 if is_sel_c else -1.0), Color.html(IsleTownHallScript.FLAG_PALETTE_HEX[ci]), true)
		_hit_boxes.append({"rect": r, "kind": "flag_color", "val": ci, "hit_key": fk_c})

	var ty := ry + pal_h + g1
	var tools := [
		["pen", "paint_brush", "画笔"],
		["fill", "paint_fill", "填充"],
		["mirror", "paint_mirror", "对称"],
		["undo", "undo", "撤销"],
		["preset", "stamp", "徽章"],
	]
	var tg := 4.0 if not is_large else 6.0
	var tw := floorf((rw - float(tools.size() - 1) * tg) / float(tools.size()))
	var icon_only := tw < 54.0
	var tip_index := -1
	for ti in range(tools.size()):
		var td: Array = tools[ti] as Array
		var tr := Rect2(rx + float(ti) * (tw + tg), ty, tw, th)
		var tid := String(td[0])
		var is_t := (tid == _flag_tool) or (tid == "mirror" and _flag_mirror_x)
		var fk := "flag_tool_%d" % ti
		var tlbl := "" if icon_only else String(td[2])
		if icon_only and _kstate.is_hovered(fk):
			tip_index = ti
		M.draw_icon_keycap(self, tr, String(td[1]), tlbl, "mint" if is_t else "normal", _kstate.is_pressed(fk), _kstate.is_hovered(fk))
		_hit_boxes.append({"rect": tr, "kind": "flag_tool", "val": tid, "hit_key": fk})

	# Mini Flagpole Live Preview (uses cached _flag_tex!)
	var prev_box_w := minf(rw, prev_w + 22.0)
	var prev_r := Rect2(rx, ty + th + g2, prev_box_w, prev_box_h)
	M.draw_cozy_card(self, prev_r, Color("#E3F0F4"), M.COL_RULE, Color(0, 0, 0, 0), 2.5)
	draw_rect(Rect2(prev_r.position.x + 8.0, prev_r.position.y + 6.0, 4.0, prev_r.size.y - 10.0), Color("#876652"), true)
	if _flag_tex != null:
		var flag_d_sz := floorf(minf(prev_r.size.x - 20.0, prev_r.size.y - 12.0))
		draw_texture_rect(_flag_tex, Rect2(prev_r.position.x + 13.0, prev_r.position.y + 6.0, flag_d_sz, flag_d_sz), false)

	if tip_index >= 0:
		M.draw_key_hint(self, Rect2(rx + float(tip_index) * (tw + tg), ty, tw, th), tools[tip_index][2])


func _draw_ordinance_tab(f: Font) -> void:
	M.draw_lcd_screen(self, _body_rect, false, true)
	var is_large := (_tier == M.TIER_DESKTOP and size.x >= 860.0 and size.y >= 540.0)
	var ords := db.town_hall_data.get("ordinances", []) as Array if db != null else []
	var gap := 8.0 if not is_large else 14.0
	var pad := 10.0 if not is_large else 18.0
	var cw := floorf((_body_rect.size.x - pad * 2.0 - gap) * 0.5)
	var ch := floorf((_body_rect.size.y - pad * 2.0 - gap) * 0.5)
	var act_o := town_hall.active_ordinance if town_hall != null else ""
	var pend_o := town_hall.pending_ordinance if town_hall != null else "__none__"

	for i in range(mini(4, ords.size())):
		var od := ords[i] as Dictionary
		var oid := String(od.get("id", ""))
		var col := i % 2
		var row := i / 2
		var r := Rect2(_body_rect.position.x + pad + float(col) * (cw + gap), _body_rect.position.y + pad + float(row) * (ch + gap), cw, ch)
		var is_sel := (oid == _sel_ordinance)
		var is_act := (oid == act_o)
		var is_pend := (oid == pend_o)
		var ok_key := "ord_%d" % i
		var is_hov := _kstate.is_hovered(ok_key)
		var bg := Color("#E8F6EB") if is_act else (Color("#FFF7E4") if is_sel else (Color("#FAF6EB") if is_hov else Color("#F3EFE2")))
		var bd := M.COL_HOT if is_sel else (M.COL_METER if is_act else (M.COL_LINE if is_hov else M.COL_RULE))
		M.draw_cozy_card(self, r, bg, bd, Color("#E4DDD0"), 3.0)
		if is_sel:
			M.draw_focus_brackets(self, r, 0.0, M.COL_HOT)
		M.draw_led(self, Vector2(r.end.x - 14.0, r.position.y + 9.0), is_act)

		var ic_sz := 24 if ch >= 110.0 else 12
		var ic := M.get_duotone_icon(String(od.get("icon", "star")), ic_sz)
		var ix := r.position.x + 12.0
		var name_y := r.position.y + 10.0
		var name_h := float(maxi(18, ic_sz))
		if ic != null:
			draw_texture(ic, Vector2(ix, roundf(name_y + (name_h - float(ic_sz)) * 0.5)))
		var tx := ix + float(ic_sz) + 8.0
		M.draw_text(self, f, Vector2(tx, M.text_baseline_y(name_y, name_h, 12)), M.fit_text_px(String(od.get("name", "")), r.end.x - tx - 22.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)

		var desc_s: String = String(ORDINANCE_EFFECT_ZH.get(oid, String(od.get("short", od.get("desc", "")))))
		var pill_h := 20.0 if not is_large else 24.0
		var pill_r := Rect2(ix, r.end.y - pill_h - 10.0, r.size.x - 24.0, pill_h)
		if not desc_s.is_empty():
			var desc_y := name_y + name_h + 2.0
			var desc_avail := pill_r.position.y - desc_y - 2.0
			if desc_avail >= 14.0:
				M.draw_text(self, f, Vector2(ix, M.text_baseline_y(desc_y, desc_avail, 12)), M.fit_text_px(desc_s, r.size.x - 24.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)

		if is_act:
			M.draw_badge_pill(self, pill_r, "check", "生效中", Color("#EDF6EE"), M.COL_METER, M.COL_ACCENT_TEXT)
		elif is_pend:
			M.draw_badge_pill(self, pill_r, "sparkle", "次日生效", Color("#FDF3E7"), Color("#E6B08E"), M.COL_HOT_SIDE)
		else:
			M.draw_badge_pill(self, pill_r, "coin", "20,000 G", Color("#FAF5E8"), M.COL_RULE, M.COL_SCREEN_INK)
		_hit_boxes.append({"rect": r, "kind": "ord_pick", "val": oid, "hit_key": ok_key})


func _draw_infra_tab(f: Font) -> void:
	M.draw_lcd_screen(self, _body_rect, false, true)
	if _infra_sub != "plot":
		M.draw_empty_state(self, _body_rect, "bridge", "桥坡营建指南", "桥坡请到 DIY 工作台的「营造」页制作")
		return

	var is_large := (_tier == M.TIER_DESKTOP and size.x >= 860.0 and size.y >= 540.0)
	var tight := _body_rect.size.y < 176.0
	var pad_x := 10.0 if _is_compact else (20.0 if is_large else 16.0)
	var info_x := _body_rect.position.x + pad_x
	var info_w := _body_rect.size.x - pad_x * 2.0

	var st := _get_infra_state()
	var max_cap := int(st["max_cap"])
	var v_now := int(st["v_now"])
	var e_now := int(st["e_now"])
	var sold_now := int(st["sold_now"])
	var plots_full := bool(st["plots_full"])
	var th_stage := int(st["th_stage"])

	# Vertical rhythm metrics tailored so zero dead band appears at 440x276, 640x320, 660x414, or 1320x828
	var hdr_h := 16.0 if tight else 18.0
	var meter_gap := 4.0 if tight else 6.0
	var meter_h := 12.0 if tight else (16.0 if not _is_compact else 14.0)
	var sec_gap := 10.0 if tight else (18.0 if is_large else 14.0)
	var tile_h := 52.0 if tight else (84.0 if is_large else (74.0 if not _is_compact else 62.0))
	var show_sub_tip := _body_rect.size.y >= 184.0
	var note_h := 26.0 if tight else (52.0 if show_sub_tip else 32.0)

	var block_h := hdr_h + meter_gap + meter_h + sec_gap + tile_h + sec_gap + note_h
	var y_cur := roundf(_body_rect.position.y + maxf(6.0, (_body_rect.size.y - block_h) * 0.5))

	# 1. Resident Capacity Meter Header + 10-Segment Meter
	M.draw_icon(self, Vector2(info_x, roundf(y_cur + (hdr_h - 12.0) * 0.5)), "users", 12)
	M.draw_text(self, f, Vector2(info_x + 16.0, M.text_baseline_y(y_cur, hdr_h, 12)), "居民容量", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)
	var cap_readout := "居民 %d / %d" % [v_now, max_cap]
	if sold_now > 0:
		cap_readout = "居民 %d / %d · 待迁入 %d" % [v_now, max_cap, sold_now]
	M.draw_text(self, f, Vector2(info_x + 88.0, M.text_baseline_y(y_cur, hdr_h, 12)), M.fit_text_px(cap_readout, info_w - 88.0, 12), HORIZONTAL_ALIGNMENT_RIGHT, info_w - 88.0, 12, M.COL_ACCENT_TEXT if plots_full else M.COL_INK_DEEP)
	y_cur += hdr_h + meter_gap

	var meter_r := Rect2(info_x, y_cur, info_w, meter_h)
	M.draw_segmented_meter(self, meter_r, float(v_now) / float(maxi(1, max_cap)), max_cap, M.COL_METER)
	y_cur += meter_h + sec_gap

	# 2. Two Balanced Stat Tiles (已有居民 / 空闲宅地) — zero duplicated cost!
	var t_gap := 10.0 if _is_compact else 16.0
	var t_w := floorf((info_w - t_gap) * 0.5)
	M.draw_stat_tile(self, Rect2(info_x, y_cur, t_w, tile_h), "users", "已有居民", "%d 位" % v_now, M.COL_INK_DEEP, tight)
	var empty_val := "%d 处" % e_now
	var empty_col := M.COL_ACCENT_TEXT if e_now > 0 else M.COL_SCREEN_DIM
	M.draw_stat_tile(self, Rect2(info_x + t_w + t_gap, y_cur, info_w - t_w - t_gap, tile_h), "home", "空闲宅地", empty_val, empty_col, tight)
	y_cur += tile_h + sec_gap

	# 3. Concise Contextual Guidance Strip (handles full / empty plot / tent / hall + bridge note)
	var note_r := Rect2(info_x, y_cur, info_w, note_h)
	M._draw_round_box(self, note_r, Color("#F6F1E4"), Color("#DFD5BE"), 1, 8)
	var note_icon := "home"
	var note_line1 := "购置空宅地后，可在航线旅途中邀请新伙伴定居"
	if plots_full and e_now > 0:
		note_icon = "sparkle"
		note_line1 = "宅地已达上限，尚有 %d 处空宅地可邀请新伙伴定居" % e_now
	elif plots_full:
		note_icon = "check"
		note_line1 = "岛上 10 处宅地已全部划定，居民已满员"
	elif e_now > 0:
		note_icon = "sparkle"
		note_line1 = "已有 %d 处空宅地，可在航线旅途或露营地邀请新伙伴" % e_now
	elif th_stage == 0 and v_now < 3 and not tight:
		note_icon = "home"
		note_line1 = "购置空宅地并在航线旅途中邀请伙伴，满 3 位居民可升级服务处"

	var nx := note_r.position.x + 10.0
	var nw := note_r.size.x - 20.0
	if show_sub_tip:
		var line1_y := note_r.position.y + 6.0
		var line_h := 18.0
		M.draw_icon(self, Vector2(nx, roundf(line1_y + (line_h - 12.0) * 0.5)), note_icon, 12)
		M.draw_text(self, f, Vector2(nx + 16.0, M.text_baseline_y(line1_y, line_h, 12)), M.fit_text_px(note_line1, nw - 16.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
		var line2_y := line1_y + line_h + 4.0
		M.draw_icon(self, Vector2(nx, roundf(line2_y + (line_h - 12.0) * 0.5)), "bridge", 12)
		M.draw_text(self, f, Vector2(nx + 16.0, M.text_baseline_y(line2_y, line_h, 12)), M.fit_text_px("桥坡设施请前往 DIY 工作台的「营造」页制作", nw - 16.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
	else:
		M.draw_icon(self, Vector2(nx, roundf(note_r.position.y + (note_r.size.y - 12.0) * 0.5)), note_icon, 12)
		M.draw_text(self, f, Vector2(nx + 16.0, M.text_baseline_y(note_r.position.y, note_r.size.y, 12)), M.fit_text_px(note_line1, nw - 16.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
