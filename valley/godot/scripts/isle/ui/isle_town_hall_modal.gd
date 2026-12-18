extends Control
class_name IsleTownHallModal
## Carbon's Dual-Resolution (1320x828 & 540x360) Resident Services Hall Counter Modal (小葵柜台).
## <= 2 Layers (Chassis -> Recessed LCD + 1px hairlines), pure [close] icon, single Coral CTA, zero pure black!
## 4 Tabs (0ms instant switch):
##   1. 岛歌编曲 (16-beat dark oscilloscope sequencer + 3 presets + live playback cursor)
##   2. 岛旗绘制 (16x16 warm palette pixel canvas + Flood Fill / Undo / 4 Presets + live flagpole preview)
##   3. 岛屿条例 (2x2 symmetric cards w/ hardware LEDs + 20k Bell enact CTA)
##   4. 公共基建 (3x2 Bridges / Inclines / Housing Plots + inline donation progress & donate/cancel)

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleTownHallScript = preload("res://scripts/isle/facilities/isle_town_hall.gd")
const IsleConstructionScript = preload("res://scripts/isle/facilities/isle_construction.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")
const IsleVillagersScript = preload("res://scripts/isle/social/isle_villagers.gd")
const IsleIslandEvalScript = preload("res://scripts/isle/meta/isle_island_eval.gd")

signal save_tune_requested(notes: Array)
signal save_flag_requested(pixels: PackedInt32Array)
signal enact_ordinance_requested(ord_id: String)
signal start_bridge_requested(style_id: String)
signal start_incline_requested(style_id: String)
signal donate_project_requested(amount: int)
signal cancel_project_requested()
signal buy_plot_requested()
signal refresh_rating_requested()
signal claim_golden_can_requested()
signal closed()

const TABS := [
	{"id": "tune", "label": "岛歌编曲", "short": "岛歌", "icon": "music"},
	{"id": "flag", "label": "岛旗绘制", "short": "岛旗", "icon": "flag"},
	{"id": "ordinance", "label": "岛屿条例", "short": "条例", "icon": "star"},
	{"id": "infra", "label": "公共基建", "short": "基建", "icon": "bridge"},
	{"id": "rating", "label": "岛屿星级", "short": "星级", "icon": "star_rating"},
]

const STAR_STAMP_DUR_S: float = 0.180
const STAR_STAMP_STAGGER_S: float = 0.045
const STAR_STAMP_START_SCALE: float = 0.88

var db: IsleContentDBScript
var town_hall: IsleTownHallScript
var construction: IsleConstructionScript
var wallet: IsleWalletScript
var villagers: IsleVillagersScript
var island_eval: IsleIslandEvalScript = null
var concert: Variant = null
var diy: Variant = null
var thumb_baker: Variant = null
var tile_map: Variant = null
var _star_anim_t: float = 1.0

var is_open: bool = false
var active_tab: String = "tune"
var _is_compact: bool = false

# Editable working buffers
var _edit_tune: Array[int] = []
var _edit_flag: PackedInt32Array = PackedInt32Array()
var _flag_undo: Array[PackedInt32Array] = []
var _flag_color_idx: int = 2
var _flag_tool: String = "pen" # "pen" | "fill"
var _flag_preset_cursor: int = 0
var _flag_dragging: bool = false
var _tune_dragging: bool = false
var _tune_playing: bool = false
var _tune_play_step: int = -1
var _tune_play_acc: float = 0.0
var _sel_tune_col: int = 0
var _sel_ordinance: String = "beautiful"
var _infra_sub: String = "bridge" # "bridge" | "incline" | "plot"
var _sel_infra_id: String = "log_bridge"
var _status_msg: String = ""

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


func setup(p_db: IsleContentDBScript, p_th: IsleTownHallScript, p_con: IsleConstructionScript, p_wallet: IsleWalletScript, p_vil: IsleVillagersScript, p_baker: Variant = null) -> void:
	db = p_db
	town_hall = p_th
	construction = p_con
	wallet = p_wallet
	villagers = p_vil
	thumb_baker = p_baker


func setup_m6(p_eval: IsleIslandEvalScript, p_concert: Variant = null, p_diy: Variant = null) -> void:
	island_eval = p_eval
	concert = p_concert
	diy = p_diy


func trigger_star_stamp_anim() -> void:
	_star_anim_t = 1.0 if DisplayServer.get_name() == "headless" else 0.0
	queue_redraw()


func open_modal(initial_tab: String = "tune") -> void:
	is_open = true
	visible = true
	active_tab = initial_tab if initial_tab in ["tune", "flag", "ordinance", "infra", "rating"] else "tune"
	_status_msg = ""
	_tune_playing = false
	_tune_play_step = -1
	_flag_undo.clear()
	_kstate.reset(self)
	if active_tab == "rating":
		trigger_star_stamp_anim()
	if town_hall != null:
		_edit_tune = town_hall.tune.duplicate()
		_edit_flag = town_hall.flag_pixels.duplicate()
		if not town_hall.active_ordinance.is_empty():
			_sel_ordinance = town_hall.active_ordinance
	else:
		_edit_tune = IsleTownHallScript.DEFAULT_TUNE.duplicate()
		_edit_flag = IsleTownHallScript.build_preset_flag(0)
	_compute_layout()
	ValleyPocketUiTheme.play_sfx("open", self)
	queue_redraw()


func close_modal() -> void:
	if not is_open:
		return
	is_open = false
	visible = false
	_tune_playing = false
	_kstate.reset(self)
	closed.emit()


func set_status(msg: String) -> void:
	_status_msg = msg
	queue_redraw()


func get_panel_rect() -> Rect2:
	_compute_layout()
	return _panel_rect


func _process(delta: float) -> void:
	if not is_open:
		return
	if active_tab == "rating" and _star_anim_t < 1.0:
		_star_anim_t = minf(1.0, _star_anim_t + delta / 0.42)
		queue_redraw()
	if not _tune_playing:
		return
	_tune_play_acc += delta
	if _tune_play_acc >= 0.18:
		_tune_play_acc -= 0.18
		_tune_play_step += 1
		if _tune_play_step >= 16:
			_tune_playing = false
			_tune_play_step = -1
		else:
			var nv := _edit_tune[_tune_play_step] if _tune_play_step < _edit_tune.size() else 14
			if nv != 13 and nv != 14:
				var hold_beats := 1
				var k := _tune_play_step + 1
				while k < _edit_tune.size() and int(_edit_tune[k]) == 13:
					hold_beats += 1
					k += 1
				IsleTownHallScript.play_pitched_note(self, nv, 0.18 * float(hold_beats) + 0.06)
		queue_redraw()


func _compute_layout() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	_is_compact = (vs.x <= 760.0 or vs.y <= 480.0)
	var pw := 516.0 if _is_compact else 840.0
	var ph := 342.0 if _is_compact else 512.0
	var px := roundf((vs.x - pw) * 0.5)
	var py := roundf((vs.y - ph) * 0.5)
	_panel_rect = Rect2(px, py, pw, ph)
	var pad := 10.0 if _is_compact else 16.0
	var cw := 26.0 if _is_compact else 32.0
	var ch := 24.0 if _is_compact else 30.0
	_close_rect = Rect2(px + pw - pad - cw, py + (6.0 if _is_compact else 10.0), cw, ch)

	_tab_rects.clear()
	var tab_y := py + (39.0 if _is_compact else 52.0)
	var tab_h := 22.0 if _is_compact else 28.0
	var tab_w := 88.0 if _is_compact else 124.0
	var tab_gap := 6.0 if _is_compact else 8.0
	for i in range(TABS.size()):
		_tab_rects.append(Rect2(px + pad + float(i) * (tab_w + tab_gap), tab_y, tab_w, tab_h))

	if _is_compact:
		_body_rect = Rect2(px + 10.0, py + 67.0, 496.0, 231.0)
		_cta_rect = Rect2(px + pw - 10.0 - 118.0, py + 304.0, 118.0, 28.0)
	else:
		_body_rect = Rect2(px + 16.0, py + 88.0, 808.0, 364.0)
		_cta_rect = Rect2(px + pw - 16.0 - 156.0, py + 460.0, 156.0, 36.0)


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
					_status_msg = ""
					if active_tab == "rating":
						trigger_star_stamp_anim()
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
		var mp2 := (event as InputEventMouseMotion).position
		if _flag_dragging and active_tab == "flag" and _flag_canvas_rect.has_point(mp2):
			_apply_flag_at(mp2)
		elif _tune_dragging and active_tab == "tune":
			for ci in range(_tune_col_rects.size()):
				if _tune_col_rects[ci].has_point(mp2):
					_set_tune_at(ci, mp2.y)
					break


func _is_golden_can_claimable_live() -> bool:
	if island_eval == null or island_eval.golden_can_diy_granted:
		return false
	var rep := island_eval.compute_report(tile_map, db, villagers, town_hall, construction)
	return int(rep.get("stars", island_eval.cached_stars)) >= 5


func _trigger_primary_cta() -> void:
	ValleyPocketUiTheme.play_sfx("confirm", self)
	match active_tab:
		"tune":
			save_tune_requested.emit(_edit_tune.duplicate())
		"flag":
			save_flag_requested.emit(_edit_flag.duplicate())
		"ordinance":
			enact_ordinance_requested.emit(_sel_ordinance)
		"infra":
			if construction != null and not construction.active_project.is_empty():
				donate_project_requested.emit(10000)
			elif _infra_sub == "bridge":
				start_bridge_requested.emit(_sel_infra_id)
			elif _infra_sub == "incline":
				start_incline_requested.emit(_sel_infra_id)
			elif _infra_sub == "plot":
				buy_plot_requested.emit()
		"rating":
			if _is_golden_can_claimable_live():
				claim_golden_can_requested.emit()
			else:
				trigger_star_stamp_anim()
				refresh_rating_requested.emit()


func _handle_hit(kind: String, val: Variant) -> void:
	ValleyPocketUiTheme.play_sfx("tab", self)
	match kind:
		"tune_play":
			_tune_playing = not _tune_playing
			_tune_play_step = -1
			_tune_play_acc = 0.18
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
			elif t == "undo" and not _flag_undo.is_empty():
				_edit_flag = _flag_undo.pop_back() as PackedInt32Array
			elif t == "preset":
				_flag_push_undo()
				_flag_preset_cursor = (_flag_preset_cursor + 1) % 4
				_edit_flag = IsleTownHallScript.build_preset_flag(_flag_preset_cursor)
			queue_redraw()
		"ord_pick":
			_sel_ordinance = String(val)
			queue_redraw()
		"infra_sub":
			_infra_sub = String(val)
			if _infra_sub == "bridge" and db != null and not db.bridges.is_empty():
				_sel_infra_id = String((db.bridges[0] as Dictionary).get("id", "log_bridge"))
			elif _infra_sub == "incline" and db != null and not db.inclines.is_empty():
				_sel_infra_id = String((db.inclines[0] as Dictionary).get("id", "natural_ramp"))
			queue_redraw()
		"infra_pick":
			_sel_infra_id = String(val)
			queue_redraw()
		"infra_cancel":
			cancel_project_requested.emit()


func _flag_push_undo() -> void:
	_flag_undo.append(_edit_flag.duplicate())
	if _flag_undo.size() > 16:
		_flag_undo.remove_at(0)


func _apply_flag_at(mp: Vector2) -> void:
	var fx := clampi(int(floor((mp.x - _flag_canvas_rect.position.x) / _flag_cell_px)), 0, 15)
	var fy := clampi(int(floor((mp.y - _flag_canvas_rect.position.y) / _flag_cell_px)), 0, 15)
	var idx := fy * 16 + fx
	if idx < 0 or idx >= _edit_flag.size():
		return
	if _flag_tool == "pen":
		if _edit_flag[idx] != _flag_color_idx:
			_edit_flag[idx] = _flag_color_idx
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
		ValleyPocketUiTheme.play_sfx("hover", self)
		queue_redraw()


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

	var title_s := "服务处柜台" if _is_compact else "岛屿服务处 · 小葵柜台"
	var bal_w := 104.0 if _is_compact else 138.0
	var bal_r := Rect2(_close_rect.position.x - bal_w - 8.0, _close_rect.position.y + 1.0, bal_w, _close_rect.size.y - 2.0)
	M.draw_module_header(self, _panel_rect, title_s, f, _is_compact, bal_r.position.x - 8.0, true, not _is_compact)

	var total_b := (wallet.pocket_bells + wallet.abd_bells) if wallet != null else 0
	M.draw_badge_pill(self, bal_r, "bell_bag", "%s" % IsleWalletScript.format_number(total_b), Color("#FAF3DF"), M.COL_GOLD, M.COL_INK_DEEP)
	M.draw_icon_keycap(self, _close_rect, "close", "", "normal", _kstate.is_pressed("close"), _kstate.is_hovered("close"))

	# 5 Tabs (pressed ONLY on live mouse-down!)
	for i in range(TABS.size()):
		var td := TABS[i] as Dictionary
		var is_act := (String(td["id"]) == active_tab)
		var lbl := String(td["short"] if _is_compact else td["label"])
		var tk := "tab_%d" % i
		M.draw_icon_keycap(self, _tab_rects[i], String(td["icon"]), lbl, "mint" if is_act else "normal", _kstate.is_pressed(tk), _kstate.is_hovered(tk))

	# Main LCD body
	if active_tab == "tune":
		_draw_tune_tab(f)
	elif active_tab == "flag":
		_draw_flag_tab(f)
	elif active_tab == "ordinance":
		_draw_ordinance_tab(f)
	elif active_tab == "rating":
		_draw_rating_tab(f)
	else:
		_draw_infra_tab(f)

	# Footer status pill + single Coral CTA
	var foot_y := _cta_rect.position.y
	var foot_h := _cta_rect.size.y
	var pill_x := _body_rect.position.x
	var pill_w := _cta_rect.position.x - pill_x - 10.0
	var foot_icon := "music"
	var foot_txt := _status_msg
	var cta_icon := "check"
	var cta_lbl := "保存岛歌"
	match active_tab:
		"tune":
			if foot_txt.is_empty(): foot_txt = "整点岛歌"
			cta_lbl = "保存岛歌"
		"flag":
			foot_icon = "flag"
			if foot_txt.is_empty(): foot_txt = "广场旗帜"
			cta_lbl = "升起岛旗"
		"ordinance":
			foot_icon = "coin"
			if foot_txt.is_empty(): foot_txt = "20,000 铃钱 · 次日生效"
			cta_lbl = "颁布条例"
		"infra":
			foot_icon = "hardhat"
			if construction != null and not construction.active_project.is_empty():
				var rem := maxi(0, int(construction.active_project.get("cost", 0)) - int(construction.active_project.get("donated", 0)))
				if foot_txt.is_empty(): foot_txt = "还差 %s 铃钱" % IsleWalletScript.format_number(rem)
				cta_icon = "coin"
				cta_lbl = "捐助 10,000" if rem > 0 else "已满额"
			elif _infra_sub == "plot":
				if foot_txt.is_empty(): foot_txt = "10,000 铃钱"
				cta_lbl = "购买宅地"
			else:
				if foot_txt.is_empty(): foot_txt = "立起募捐桩"
				cta_lbl = "启动工程"
		"rating":
			foot_icon = "star_rating"
			var live_rep := island_eval.compute_report(tile_map, db, villagers, town_hall, construction) if island_eval != null else {}
			var live_stars := int(live_rep.get("stars", island_eval.cached_stars if island_eval != null else 1))
			var can_claim_gold := _is_golden_can_claimable_live()
			if foot_txt.is_empty():
				if can_claim_gold:
					foot_txt = "五星 · 金水壶配方"
				elif live_stars >= 3:
					foot_txt = "周六音乐会已开启"
				else:
					foot_txt = "当前 %d 星" % live_stars
			cta_icon = "gift" if can_claim_gold else "sparkle"
			cta_lbl = ("领金水壶" if _is_compact else "领取金水壶配方") if can_claim_gold else "刷新评级"
	M.draw_badge_pill(self, Rect2(pill_x, foot_y, pill_w, foot_h), foot_icon, foot_txt, Color("#F3EFE2"), M.COL_RULE, M.COL_SCREEN_INK)
	M.draw_icon_keycap(self, _cta_rect, cta_icon, cta_lbl, "coral", _kstate.is_pressed("cta"), _kstate.is_hovered("cta"))


func _draw_tune_tab(f: Font) -> void:
	M.draw_lcd_screen(self, _body_rect, true, true)
	var pad := 8.0 if _is_compact else 14.0
	var top_h := 24.0 if _is_compact else 30.0
	var y0 := _body_rect.position.y + 6.0
	var play_r := Rect2(_body_rect.position.x + pad, y0, 62.0 if _is_compact else 78.0, top_h)
	M.draw_icon_keycap(self, play_r, "music", "停止" if _tune_playing else "试听", "mint" if _tune_playing else "normal", _kstate.is_pressed("tune_play"), _kstate.is_hovered("tune_play"))
	_hit_boxes.append({"rect": play_r, "kind": "tune_play", "val": true, "hit_key": "tune_play"})

	var presets := db.town_hall_data.get("tune_presets", []) as Array if db != null else []
	var px_p := play_r.end.x + 8.0
	for pi in range(mini(3, presets.size())):
		var pd := presets[pi] as Dictionary
		var pw := 68.0 if _is_compact else 88.0
		var pr := Rect2(px_p, y0, pw, top_h)
		var pk := "tune_preset_%d" % pi
		M.draw_icon_keycap(self, pr, "", String(pd.get("name", "预设")), "normal", _kstate.is_pressed(pk), _kstate.is_hovered(pk))
		_hit_boxes.append({"rect": pr, "kind": "tune_preset", "val": pd.get("notes", []), "hit_key": pk})
		px_p += pw + 6.0

	var nv_cur := _edit_tune[_sel_tune_col] if _sel_tune_col < _edit_tune.size() else 7
	var note_lbl := IsleTownHallScript.NOTE_LABELS[clampi(nv_cur, 0, 15)]
	var read_s := "第%02d拍 · %s" % [_sel_tune_col + 1, note_lbl]
	M.draw_text(self, f, Vector2(_body_rect.end.x - pad - 104.0, y0 + (17.0 if _is_compact else 20.0)), read_s, HORIZONTAL_ALIGNMENT_RIGHT, 104.0, 12, M.COL_SCOPE_INK)

	# 16 vertical columns (16*45 + 15*4 = 780 desktop; 16*27 + 15*2 = 462 compact!)
	var col_w := 27.0 if _is_compact else 45.0
	var col_gap := 2.0 if _is_compact else 4.0
	var total_w := 16.0 * col_w + 15.0 * col_gap
	var gx0 := roundf(_body_rect.position.x + (_body_rect.size.x - total_w) * 0.5)
	var gy0 := y0 + top_h + (8.0 if _is_compact else 12.0)
	var col_h := _body_rect.end.y - gy0 - (18.0 if _is_compact else 24.0)

	for ci in range(16):
		var cx := gx0 + float(ci) * (col_w + col_gap)
		var cr := Rect2(cx, gy0, col_w, col_h)
		_tune_col_rects.append(cr)
		if ci > 0 and ci % 4 == 0:
			draw_rect(Rect2(cx - col_gap * 0.5 - 1.0, gy0, 1.0, col_h), Color("#6E685E"), true)
		draw_rect(cr, Color("#35322E") if ci % 2 == 0 else Color("#3A3732"), true)
		var nv := _edit_tune[ci] if ci < _edit_tune.size() else 7
		var frac := float(nv) / 15.0
		var knob_h := 16.0 if _is_compact else 22.0
		var ky := roundf(cr.end.y - knob_h - frac * (col_h - knob_h))
		var kcol := Color("#F08A5D") if nv <= 4 else (Color("#E6B84C") if nv <= 9 else (Color("#8FD6A0") if nv <= 12 else Color("#78C4E4")))
		draw_rect(Rect2(cx + 2.0, ky, col_w - 4.0, knob_h), kcol, true)
		var nl := IsleTownHallScript.NOTE_LABELS[clampi(nv, 0, 15)]
		M.draw_text(self, f, Vector2(cx, ky + (12.0 if _is_compact else 16.0)), nl, HORIZONTAL_ALIGNMENT_CENTER, col_w, 12, M.COL_INK_DEEP)
		M.draw_led(self, Vector2(roundf(cx + (col_w - 8.0) * 0.5), cr.end.y + 4.0), ci == _tune_play_step or ci == _sel_tune_col)


func _draw_flag_tab(f: Font) -> void:
	M.draw_lcd_screen(self, _body_rect, false, true)
	_flag_cell_px = 11.0 if _is_compact else 18.0
	var canvas_sz := _flag_cell_px * 16.0
	var left_w := 214.0 if _is_compact else 356.0
	var cx0 := roundf(_body_rect.position.x + (left_w - canvas_sz) * 0.5)
	var cy0 := roundf(_body_rect.position.y + (_body_rect.size.y - canvas_sz) * 0.5)
	_flag_canvas_rect = Rect2(cx0, cy0, canvas_sz, canvas_sz)
	draw_rect(_flag_canvas_rect.grow(2.0), M.COL_LINE, true)
	for y in range(16):
		for x in range(16):
			var cidx := clampi(_edit_flag[y * 16 + x] if y * 16 + x < _edit_flag.size() else 0, 0, 15)
			var col := Color.html(IsleTownHallScript.FLAG_PALETTE_HEX[cidx])
			draw_rect(Rect2(cx0 + float(x) * _flag_cell_px, cy0 + float(y) * _flag_cell_px, _flag_cell_px, _flag_cell_px), col, true)
	# Subtle 1px grid lines
	for g in range(1, 16):
		draw_rect(Rect2(cx0 + float(g) * _flag_cell_px, cy0, 1.0, canvas_sz), Color(0.35, 0.33, 0.29, 0.16), true)
		draw_rect(Rect2(cx0, cy0 + float(g) * _flag_cell_px, canvas_sz, 1.0), Color(0.35, 0.33, 0.29, 0.16), true)

	var div_x := _body_rect.position.x + left_w
	M.draw_hairline(self, div_x, _body_rect.position.y + 10.0, _body_rect.size.y - 20.0, true)

	# Right panel: 8x2 Warm Palette + 4 Tool Keycaps + Live Mini Flagpole Preview
	var rx := div_x + (12.0 if _is_compact else 20.0)
	var ry := _body_rect.position.y + (10.0 if _is_compact else 18.0)
	M.draw_text(self, f, Vector2(rx, ry + 12.0), "暖色调色盘", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
	var sw := 22.0 if _is_compact else 34.0
	var sh := 20.0 if _is_compact else 30.0
	var sg := 4.0 if _is_compact else 6.0
	for ci in range(16):
		var sc := ci % 8
		var sr := ci / 8
		var r := Rect2(rx + float(sc) * (sw + sg), ry + 20.0 + float(sr) * (sh + sg), sw, sh)
		draw_rect(r, M.COL_HOT if ci == _flag_color_idx else M.COL_LINE, true)
		draw_rect(r.grow(-2.0), Color.html(IsleTownHallScript.FLAG_PALETTE_HEX[ci]), true)
		_hit_boxes.append({"rect": r, "kind": "flag_color", "val": ci})

	var ty := ry + 20.0 + 2.0 * (sh + sg) + (8.0 if _is_compact else 14.0)
	var tools := [
		["pen", "palette", "画笔"],
		["fill", "roller", "填充"],
		["undo", "undo", "撤销"],
		["preset", "stamp", "徽章"],
	]
	var tw := 58.0 if _is_compact else 82.0
	var th := 24.0 if _is_compact else 30.0
	for ti in range(tools.size()):
		var td: Array = tools[ti] as Array
		var tr := Rect2(rx + float(ti) * (tw + 6.0), ty, tw, th)
		var is_t := (String(td[0]) == _flag_tool)
		var fk := "flag_tool_%d" % ti
		M.draw_icon_keycap(self, tr, String(td[1]), String(td[2]), "mint" if is_t else "normal", _kstate.is_pressed(fk), _kstate.is_hovered(fk))
		_hit_boxes.append({"rect": tr, "kind": "flag_tool", "val": String(td[0]), "hit_key": fk})

	# Mini Flagpole Live Preview
	var prev_w := 76.0 if _is_compact else 112.0
	var prev_h := 48.0 if _is_compact else 74.0
	var prev_r := Rect2(rx, ty + th + (10.0 if _is_compact else 18.0), prev_w + 18.0, prev_h + 14.0)
	draw_rect(prev_r, M.COL_RULE, true)
	draw_rect(prev_r.grow(-1.0), Color("#E3F0F4"), true)
	draw_rect(Rect2(prev_r.position.x + 8.0, prev_r.position.y + 6.0, 4.0, prev_r.size.y - 10.0), Color("#876652"), true)
	var fx0 := prev_r.position.x + 13.0
	var fy0 := prev_r.position.y + 8.0
	var p_step_x := (prev_w - 4.0) / 16.0
	var p_step_y := (prev_h - 4.0) / 16.0
	for py_i in range(16):
		for px_i in range(16):
			var c_i := clampi(_edit_flag[py_i * 16 + px_i], 0, 15)
			draw_rect(Rect2(fx0 + float(px_i) * p_step_x, fy0 + float(py_i) * p_step_y, ceilf(p_step_x), ceilf(p_step_y)), Color.html(IsleTownHallScript.FLAG_PALETTE_HEX[c_i]), true)
	M.draw_text(self, f, Vector2(prev_r.end.x + 12.0, prev_r.position.y + 24.0), "实时旗面预览", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_INK)
	M.draw_text(self, f, Vector2(prev_r.end.x + 12.0, prev_r.position.y + 44.0), "广场 · 航空港同步", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)


func _draw_ordinance_tab(f: Font) -> void:
	M.draw_lcd_screen(self, _body_rect, false, true)
	var ords := db.town_hall_data.get("ordinances", []) as Array if db != null else []
	var gap := 8.0 if _is_compact else 12.0
	var pad := 8.0 if _is_compact else 14.0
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
		var bg := Color("#E8F6EB") if is_act else (Color("#FFF7E4") if is_sel else Color("#F3EFE2"))
		var bd := M.COL_HOT if is_sel else (M.COL_METER if is_act else M.COL_RULE)
		draw_rect(r, bd, true)
		draw_rect(r.grow(-2.0 if is_sel else -1.0), bg, true)

		var ic := M.get_duotone_icon(String(od.get("icon", "star")), 12 if _is_compact else 24)
		var ix := r.position.x + (8.0 if _is_compact else 14.0)
		var iy := r.position.y + (10.0 if _is_compact else 16.0)
		if ic != null:
			draw_texture(ic, Vector2(ix, iy))
		var tx := ix + (18.0 if _is_compact else 32.0)
		M.draw_text(self, f, Vector2(tx, iy + (11.0 if _is_compact else 18.0)), String(od.get("name", "")), HORIZONTAL_ALIGNMENT_LEFT, -1, 12 if _is_compact else 15, M.COL_INK_DEEP)
		M.draw_led(self, Vector2(r.end.x - 16.0, iy + 2.0), is_act)
		if is_act:
			M.draw_text(self, f, Vector2(r.end.x - 70.0, iy + 10.0), "生效中", HORIZONTAL_ALIGNMENT_RIGHT, 50.0, 12, M.COL_ACCENT_TEXT)
		elif is_pend:
			M.draw_text(self, f, Vector2(r.end.x - 96.0, iy + 10.0), "明日生效", HORIZONTAL_ALIGNMENT_RIGHT, 76.0, 12, M.COL_HOT_SIDE)

		var desc_s := String(od.get("short_desc", od.get("desc", ""))) if _is_compact else String(od.get("desc", ""))
		var lines := M.wrap_text_px(desc_s, cw - (18.0 if _is_compact else 28.0), 12)
		var dy := iy + (28.0 if _is_compact else 46.0)
		for li in range(mini(3, lines.size())):
			M.draw_text(self, f, Vector2(ix, dy + float(li) * 18.0), lines[li], HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
		_hit_boxes.append({"rect": r, "kind": "ord_pick", "val": oid})


func _draw_infra_tab(f: Font) -> void:
	M.draw_lcd_screen(self, _body_rect, false, true)
	var pad := 8.0 if _is_compact else 14.0
	var y0 := _body_rect.position.y + (6.0 if _is_compact else 10.0)
	var sub_h := 22.0 if _is_compact else 26.0
	var b_cnt := construction.get_total_bridge_count(tile_map) if construction != null else 0
	var i_cnt := construction.built_inclines.size() if construction != null else 0
	var p_cnt := villagers.plots.size() if villagers != null else 0
	var subs := [
		["bridge", "bridge", "桥梁 %d/10" % b_cnt],
		["incline", "hardhat", "坡道 %d/10" % i_cnt],
		["plot", "home", "宅地 %d/10" % p_cnt],
	]
	var sx := _body_rect.position.x + pad
	var sw := 88.0 if _is_compact else 118.0
	for sdi in range(subs.size()):
		var sd: Array = subs[sdi] as Array
		var sr := Rect2(sx, y0, sw, sub_h)
		var is_s := (String(sd[0]) == _infra_sub)
		var ik := "infra_sub_%d" % sdi
		M.draw_icon_keycap(self, sr, String(sd[1]), String(sd[2]), "mint" if is_s else "normal", _kstate.is_pressed(ik), _kstate.is_hovered(ik))
		_hit_boxes.append({"rect": sr, "kind": "infra_sub", "val": String(sd[0]), "hit_key": ik})
		sx += sw + 6.0

	# Active project inline progress bar + cancel keycap
	if construction != null and not construction.active_project.is_empty():
		var proj := construction.active_project
		var cost := maxi(1, int(proj.get("cost", 98000)))
		var don := int(proj.get("donated", 0))
		var cbtn_w := 52.0 if _is_compact else 68.0
		var cbtn := Rect2(_body_rect.end.x - pad - cbtn_w, y0, cbtn_w, sub_h)
		M.draw_icon_keycap(self, cbtn, "close", "撤回", "normal", _kstate.is_pressed("infra_cancel"), _kstate.is_hovered("infra_cancel"))
		_hit_boxes.append({"rect": cbtn, "kind": "infra_cancel", "val": true, "hit_key": "infra_cancel"})
		var pr_w := cbtn.position.x - sx - 8.0
		if pr_w >= 80.0:
			M.draw_badge_pill(self, Rect2(sx, y0, pr_w, sub_h), "coin", "募捐 %dk/%dk" % [don / 1000, cost / 1000], Color("#FAF3DF"), M.COL_GOLD, M.COL_INK_DEEP)

	var gy0 := y0 + sub_h + (8.0 if _is_compact else 12.0)
	if _infra_sub == "plot":
		var info_r := Rect2(_body_rect.position.x + pad, gy0, _body_rect.size.x - pad * 2.0, _body_rect.end.y - gy0 - pad)
		draw_rect(info_r, M.COL_RULE, true)
		draw_rect(info_r.grow(-1.0), Color("#F3EFE2"), true)
		var v_now := villagers.get_villager_count() if villagers != null else 0
		var e_now := villagers.get_empty_plot_ids().size() if villagers != null else 0
		M.draw_text(self, f, Vector2(info_r.position.x + 14.0, info_r.position.y + 28.0), "住宅规划", HORIZONTAL_ALIGNMENT_LEFT, -1, 12 if _is_compact else 15, M.COL_INK_DEEP)
		M.draw_text(self, f, Vector2(info_r.position.x + 14.0, info_r.position.y + 54.0), "居民 %d / 10  ·  空宅地 %d 处" % [v_now, e_now], HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ACCENT_TEXT)
		return

	# 3 columns x 2 rows (5 Bridges or 4 Inclines fit on 1 screen, ZERO scrollbars!)
	var list: Array = (db.construction_data.get("bridges", []) if _infra_sub == "bridge" else db.construction_data.get("inclines", [])) as Array if db != null else []
	var gap := 6.0 if _is_compact else 10.0
	var cw := floorf((_body_rect.size.x - pad * 2.0 - gap * 2.0) / 3.0)
	var ch := floorf((_body_rect.end.y - gy0 - pad - gap) * 0.5)
	for i in range(mini(6, list.size())):
		var item := list[i] as Dictionary
		var iid := String(item.get("id", ""))
		var col := i % 3
		var row := i / 3
		var r := Rect2(_body_rect.position.x + pad + float(col) * (cw + gap), gy0 + float(row) * (ch + gap), cw, ch)
		var is_sel := (iid == _sel_infra_id)
		draw_rect(r, M.COL_HOT if is_sel else M.COL_RULE, true)
		draw_rect(r.grow(-2.0 if is_sel else -1.0), Color("#FFF7E4") if is_sel else Color("#F3EFE2"), true)
		var ic_sz := 12 if _is_compact else 24
		var ic := M.get_duotone_icon("bridge" if _infra_sub == "bridge" else "hardhat", ic_sz)
		if ic != null:
			draw_texture(ic, Vector2(roundf(r.position.x + (cw - float(ic_sz)) * 0.5), r.position.y + (10.0 if _is_compact else 18.0)))
		var nm := String(item.get("name", iid))
		M.draw_text(self, f, Vector2(r.position.x + 4.0, r.position.y + (42.0 if _is_compact else 66.0)), M.fit_text_px(nm, cw - 8.0, 12), HORIZONTAL_ALIGNMENT_CENTER, cw - 8.0, 12, M.COL_INK_DEEP)
		var cost_s := "%s 铃钱" % IsleWalletScript.format_number(int(item.get("cost", 98000)))
		M.draw_text(self, f, Vector2(r.position.x + 4.0, r.position.y + (62.0 if _is_compact else 92.0)), cost_s, HORIZONTAL_ALIGNMENT_CENTER, cw - 8.0, 12, M.COL_ACCENT_TEXT)
		if not _is_compact:
			M.draw_text(self, f, Vector2(r.position.x + 8.0, r.position.y + 116.0), M.fit_text_px(String(item.get("desc", "")), cw - 16.0, 12), HORIZONTAL_ALIGNMENT_CENTER, cw - 16.0, 12, M.COL_SCREEN_DIM)
		_hit_boxes.append({"rect": r, "kind": "infra_pick", "val": iid})


func _draw_rating_tab(f: Font) -> void:
	M.draw_lcd_screen(self, _body_rect, false, true)
	var rep: Dictionary = {}
	if island_eval != null:
		# Pure read-only live report (ZERO state mutation inside _draw() & always up-to-date on tab switch!)
		rep = island_eval.compute_report(tile_map, db, villagers, town_hall, construction)
	var stars := int(rep.get("stars", island_eval.cached_stars if island_eval != null else 1))
	var dev_pts := int(rep.get("dev_pts", island_eval.cached_dev_pts if island_eval != null else 0))
	var scn_pts := int(rep.get("scenery_pts", island_eval.cached_scenery_pts if island_eval != null else 0))
	var vil_cnt := int(rep.get("villager_count", villagers.get_villager_count() if villagers != null else 0))
	var infra_cnt := int(rep.get("bridge_count", 0)) + int(rep.get("incline_count", 0))
	var furn_cnt := int(rep.get("furniture_count", 0))
	var flora_cnt := int(rep.get("adult_tree_count", 0)) + int(rep.get("flower_count", 0))
	var diy_cnt := int(rep.get("diy_outdoor_count", 0))
	var clutter_cnt := int(rep.get("clutter_count", 0))
	var tip_line := String(rep.get("advice", "多布置户外家具与花木，让晴风岛更加热闹温馨吧！"))
	var star_title := String(rep.get("star_title", IsleIslandEvalScript.get_star_title(stars)))

	var bx := _body_rect.position.x
	var by := _body_rect.position.y
	var bw := _body_rect.size.x
	var pad := 12.0 if _is_compact else 18.0

	# Region A: Top 5-Star Stamp Banner ($animate STAR_STAMP)
	var slot_sz := 34.0 if _is_compact else 52.0
	var slot_gap := 6.0 if _is_compact else 10.0
	var sx0 := bx + pad
	var sy0 := by + (9.0 if _is_compact else 16.0)
	var anim_sec := _star_anim_t * 0.42
	for si in range(5):
		var lit := (si < stars)
		var sr := Rect2(sx0 + float(si) * (slot_sz + slot_gap), sy0, slot_sz, slot_sz)
		if lit:
			var u := clampf((anim_sec - float(si) * STAR_STAMP_STAGGER_S) / STAR_STAMP_DUR_S, 0.0, 1.0)
			if DisplayServer.get_name() == "headless":
				u = 1.0
			var sc := lerpf(STAR_STAMP_START_SCALE, 1.0, IsleMotionScript.ease_out_gentle_back(u))
			var al := clampf(u / 0.62, 0.0, 1.0)
			var w_sc := roundf(slot_sz * sc)
			var off := roundf((slot_sz - w_sc) * 0.5)
			var ar := Rect2(sr.position.x + off, sr.position.y + off, w_sc, w_sc)
			M._draw_chamfer_rect(self, ar.position.x, ar.position.y, ar.size.x, ar.size.y, 2.0, Color(0.875, 0.710, 0.325, al))
			draw_rect(ar.grow(-2.0), Color(1.0, 0.957, 0.808, al), true)
			draw_rect(Rect2(ar.position.x + 2.0, ar.position.y + 2.0, ar.size.x - 4.0, 2.0), Color(1.0, 0.992, 0.957, al), true)
			var ic_s := M.get_duotone_icon("star_rating", 12 if _is_compact else 24)
			if ic_s != null:
				var isz := 16.0 if _is_compact else 24.0
				draw_texture_rect(ic_s, Rect2(roundf(ar.position.x + (ar.size.x - isz) * 0.5), roundf(ar.position.y + (ar.size.y - isz) * 0.5), isz, isz), false, Color(1.0, 1.0, 1.0, al))
			if stars >= 5 and si == 4:
				var fb := M.get_duotone_icon("flower_bell", 12)
				if fb != null:
					draw_texture_rect(fb, Rect2(ar.end.x - 13.0, ar.end.y - 13.0, 12.0, 12.0), false, Color(1.0, 1.0, 1.0, al))
		else:
			M._draw_chamfer_rect(self, sr.position.x, sr.position.y, sr.size.x, sr.size.y, 2.0, Color("#C8C0AE"))
			draw_rect(sr.grow(-1.0), Color("#EAE4D3"), true)
			var ic_dim := M.get_duotone_icon("star", 12 if _is_compact else 24, false)
			if ic_dim != null:
				var isz2 := 14.0 if _is_compact else 22.0
				draw_texture_rect(ic_dim, Rect2(roundf(sr.position.x + (sr.size.x - isz2) * 0.5), roundf(sr.position.y + (sr.size.y - isz2) * 0.5), isz2, isz2), false, Color("#ACA598"))

	var info_x := bx + (216.0 if _is_compact else 336.0)
	var info_w := bx + bw - pad - info_x
	var stars_glyph := "★".repeat(stars) + "☆".repeat(5 - stars)
	var title_line := "%s · %s" % [stars_glyph, star_title]
	M.draw_text(self, f, Vector2(info_x, by + (22.0 if _is_compact else 36.0)), M.fit_text_px(title_line, info_w, 12 if _is_compact else 16), HORIZONTAL_ALIGNMENT_LEFT, info_w, 12 if _is_compact else 16, M.COL_INK_DEEP, true)

	var ms_text := ""
	var ms_bg := Color("#F3EFE2")
	var ms_bd := M.COL_RULE
	var ms_ink := M.COL_SCREEN_DIM
	if stars >= 5:
		ms_text = "5星悬崖铃兰与金水壶配方已解锁" if not _is_compact else "悬崖铃兰与金水壶已解锁"
		ms_bg = Color("#FFF4CE"); ms_bd = M.COL_GOLD; ms_ink = Color("#7A531E")
	elif stars >= 3:
		ms_text = "3星弦音周六广场音乐会已开启" if not _is_compact else "弦音周六音乐会已开启"
		ms_bg = Color("#EDF6EE"); ms_bd = M.COL_METER; ms_ink = M.COL_ACCENT_TEXT
	else:
		ms_text = "达到 3 星即可邀请弦音举办海岛音乐会" if not _is_compact else "满 3 星开启弦音音乐会"
	M.draw_badge_pill(self, Rect2(info_x, by + (26.0 if _is_compact else 46.0), info_w, 19.0 if _is_compact else 26.0), "guitar" if stars >= 3 else "star_rating", ms_text, ms_bg, ms_bd, ms_ink)

	# Hairline 1 (>= 8px clearance above, >= 10px below before text baselines)
	var hl1_y := by + (54.0 if _is_compact else 84.0)
	var hl2_y := by + (155.0 if _is_compact else 248.0)
	M.draw_hairline(self, bx + pad, hl1_y, bw - pad * 2.0)

	# Region B: Dual-Axis Development (Left) & Scenery (Right)
	var mid_x := roundf(bx + bw * 0.5)
	M.draw_hairline(self, mid_x, hl1_y + 8.0, hl2_y - hl1_y - 16.0, true)

	var col_pad := 10.0 if _is_compact else 18.0
	var lx := bx + pad
	var lw := mid_x - lx - col_pad
	var rx := mid_x + col_pad
	var rw := bx + bw - pad - rx
	var by_m := hl1_y + (10.0 if _is_compact else 18.0)

	# Left: Development
	var ic_dev := M.get_duotone_icon("hardhat", 12)
	if ic_dev != null: draw_texture(ic_dev, Vector2(lx, by_m))
	M.draw_text(self, f, Vector2(lx + 16.0, by_m + 10.0), "建设度", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)
	M.draw_text(self, f, Vector2(lx + lw - 100.0, by_m + 10.0), "%d / 665" % dev_pts, HORIZONTAL_ALIGNMENT_RIGHT, 100.0, 12, M.COL_ACCENT_TEXT)
	M.draw_segmented_meter(self, Rect2(lx, by_m + (16.0 if _is_compact else 22.0), lw, 10.0 if _is_compact else 14.0), clampf(float(dev_pts) / 665.0, 0.0, 1.0), 12, Color("#3FAE72"))

	var p_h := 22.0 if _is_compact else 28.0
	var p1_y := by_m + (32.0 if _is_compact else 50.0)
	var p2_y := p1_y + p_h + (5.0 if _is_compact else 10.0)
	var vil_ok := vil_cnt >= 8
	M.draw_badge_pill(self, Rect2(lx, p1_y, lw, p_h), "users", "常驻岛民 %d / 10 位" % vil_cnt, Color("#EDF6EE") if vil_ok else Color("#F3EFE2"), M.COL_METER if vil_ok else M.COL_RULE, M.COL_ACCENT_TEXT if vil_ok else M.COL_SCREEN_INK)
	var infra_txt := ("桥坡 %d · 家具 %d" % [infra_cnt, furn_cnt]) if _is_compact else ("桥坡设施 %d 处 · 户外家具 %d 件" % [infra_cnt, furn_cnt])
	M.draw_badge_pill(self, Rect2(lx, p2_y, lw, p_h), "bridge", infra_txt, Color("#F3EFE2"), M.COL_RULE, M.COL_SCREEN_INK)

	# Right: Scenery
	var ic_scn := M.get_duotone_icon("flower_bell", 12)
	if ic_scn != null: draw_texture(ic_scn, Vector2(rx, by_m))
	M.draw_text(self, f, Vector2(rx + 16.0, by_m + 10.0), "自然度", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)
	M.draw_text(self, f, Vector2(rx + rw - 100.0, by_m + 10.0), "%d / 450" % scn_pts, HORIZONTAL_ALIGNMENT_RIGHT, 100.0, 12, M.COL_ACCENT_TEXT)
	M.draw_segmented_meter(self, Rect2(rx, by_m + (16.0 if _is_compact else 22.0), rw, 10.0 if _is_compact else 14.0), clampf(float(scn_pts) / 450.0, 0.0, 1.0), 12, Color("#6BC484"))

	var flora_txt := ("花木 %d · 手作 %d" % [flora_cnt, diy_cnt]) if _is_compact else ("繁茂花木 %d 株 · 手作景致 %d 件" % [flora_cnt, diy_cnt])
	M.draw_badge_pill(self, Rect2(rx, p1_y, rw, p_h), "leaf", flora_txt, Color("#F3EFE2"), M.COL_RULE, M.COL_SCREEN_INK)
	var clut_bad := clutter_cnt > IsleIslandEvalScript.CLUTTER_LIMIT
	var clut_txt := ("杂物 %d · 超标扣星" % clutter_cnt) if (clut_bad and _is_compact) else (("散落杂物 %d · 超标扣星" % clutter_cnt) if clut_bad else (("杂物 %d · 整洁" % clutter_cnt) if _is_compact else ("散落杂物 %d · 整洁" % clutter_cnt)))
	M.draw_badge_pill(self, Rect2(rx, p2_y, rw, p_h), "trash", clut_txt, Color("#FDF1EA") if clut_bad else Color("#EDF6EE"), Color("#E6B094") if clut_bad else Color("#A9D2B2"), M.COL_DANGER if clut_bad else M.COL_ACCENT_TEXT)

	# Hairline 2 + Region C: Secretary Kui's 1-Line Deterministic Tip
	M.draw_hairline(self, bx + pad, hl2_y, bw - pad * 2.0)
	var av_sz := 24.0 if _is_compact else 30.0
	var tip_y := hl2_y + (10.0 if _is_compact else 22.0)
	var av_r := Rect2(bx + pad, tip_y, av_sz, av_sz)
	M._draw_chamfer_rect(self, av_r.position.x, av_r.position.y, av_r.size.x, av_r.size.y, 2.0, M.COL_GOLD)
	draw_rect(av_r.grow(-1.0), Color("#FAF3DF"), true)
	var ic_kui := M.get_duotone_icon("star_rating", 12)
	if ic_kui != null:
		draw_texture(ic_kui, Vector2(roundf(av_r.position.x + (av_sz - 12.0) * 0.5), roundf(av_r.position.y + (av_sz - 12.0) * 0.5)))
	var tx_k := av_r.end.x + 10.0
	var tw_k := bx + bw - pad - tx_k
	M.draw_text(self, f, Vector2(tx_k, tip_y + (10.0 if _is_compact else 13.0)), "小葵简报", HORIZONTAL_ALIGNMENT_LEFT, 80.0, 12, M.COL_ACCENT_TEXT, true)
	var tlines := M.wrap_text_px(tip_line, tw_k, 12)
	if _is_compact:
		for tli in range(mini(2, tlines.size())):
			M.draw_text(self, f, Vector2(tx_k, tip_y + 24.0 + float(tli) * 14.0), tlines[tli], HORIZONTAL_ALIGNMENT_LEFT, tw_k, 12, M.COL_INK_DEEP)
	else:
		for tli in range(mini(2, tlines.size())):
			M.draw_text(self, f, Vector2(tx_k, tip_y + 34.0 + float(tli) * 18.0), tlines[tli], HORIZONTAL_ALIGNMENT_LEFT, tw_k, 12, M.COL_INK_DEEP)
