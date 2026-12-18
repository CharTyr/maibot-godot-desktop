extends Control
class_name IsleCafeModal
## Cozy Rounded MaiBot Millennium Seaside Cafe Counter UI ("潮音咖啡角 · 现萃吧台").
## Exact Carbon §3.5A dual-resolution geometry (1320x828 & 540x360), max 2 layers,
## dine-in vs 3-sip takeout toggle, 7-tier patron milestone stamp progress bar w/ $animate pop,
## 2x2 brew cards w/ 48x48 baked 3D thumbs, single Coral CTA, pure [close] icon keycap.

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")
const IsleCafeScript = preload("res://scripts/isle/facilities/isle_cafe.gd")

signal order_dine_in_requested(brew_id: String, cool_choice: String)
signal order_takeout_requested(brew_id: String)
signal closed()

var db: Variant = null
var cafe: Variant = null
var wallet: Variant = null
var pockets: Variant = null
var thumb_baker: Variant = null

var is_open: bool = false
var _mode: String = "dine_in" # "dine_in" | "takeout"
var _selected_brew_id: String = "cafe_blend_tide"
var _stamp_pop_t: float = -1.0
var _stamp_pop_idx: int = -1
var _status_msg: String = ""
var _is_compact: bool = false

var _panel_rect: Rect2 = Rect2()
var _close_rect: Rect2 = Rect2()
var _wallet_pill: Rect2 = Rect2()
var _tab_dine_in: Rect2 = Rect2()
var _tab_takeout: Rect2 = Rect2()
var _stamp_bar_r: Rect2 = Rect2()
var _left_lcd_r: Rect2 = Rect2()
var _right_lcd_r: Rect2 = Rect2()
var _order_btn_r: Rect2 = Rect2()
var _brew_cards: Array[Dictionary] = []
var _kstate: M.KeycapState = M.KeycapState.new()


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)


func setup(p_db: Variant, p_cafe: Variant, p_wallet: Variant, p_pockets: Variant, p_baker: Variant = null) -> void:
	db = p_db
	cafe = p_cafe
	wallet = p_wallet
	pockets = p_pockets
	thumb_baker = p_baker


func open_modal(initial_mode: String = "dine_in") -> void:
	_mode = "takeout" if (initial_mode == "takeout" and _is_takeout_unlocked()) else "dine_in"
	is_open = true
	visible = true
	_stamp_pop_t = -1.0
	_kstate.reset(self)
	_compute_layout()
	ValleyPocketUiTheme.play_sfx("open", self)
	queue_redraw()


func close_modal() -> void:
	if not is_open:
		return
	is_open = false
	visible = false
	_kstate.reset(self)
	closed.emit()


func trigger_stamp_pop(days_or_idx: int) -> void:
	var idx := -1
	for i in range(IsleCafeScript.MILESTONES.size()):
		if int(IsleCafeScript.MILESTONES[i]["days"]) == days_or_idx:
			idx = i
			break
	if idx < 0:
		idx = clampi(days_or_idx, 0, 6)
	_stamp_pop_idx = idx
	_stamp_pop_t = 0.0
	queue_redraw()


func set_status(msg: String) -> void:
	_status_msg = msg
	queue_redraw()


func get_panel_rect() -> Rect2:
	_compute_layout()
	return _panel_rect


func get_layout_audit() -> Dictionary:
	_compute_layout()
	var vp := Rect2(Vector2.ZERO, size)
	var rects := [_panel_rect, _close_rect, _wallet_pill, _tab_dine_in, _tab_takeout, _stamp_bar_r, _left_lcd_r, _right_lcd_r, _order_btn_r]
	for bc in _brew_cards:
		rects.append(bc["rect"] as Rect2)
	var overflow := 0
	for r in rects:
		if r.position.x < 0.0 or r.position.y < 0.0 or r.end.x > vp.end.x + 0.5 or r.end.y > vp.end.y + 0.5:
			overflow += 1
	return {"compact": _is_compact, "overflow": overflow, "panel_rect": _panel_rect}


func _process(delta: float) -> void:
	if not is_open or _stamp_pop_t < 0.0:
		return
	_stamp_pop_t += delta
	if _stamp_pop_t >= IsleMotionScript.CAFE_STAMP_POP_DUR_S:
		_stamp_pop_t = -1.0
	queue_redraw()


func _is_takeout_unlocked() -> bool:
	return cafe != null and bool(cafe.get("takeout_unlocked"))


func _get_brews() -> Array[Dictionary]:
	if db != null and (db.get("cafe_brews") is Array) and not (db.get("cafe_brews") as Array).is_empty():
		var out: Array[Dictionary] = []
		for b in (db.get("cafe_brews") as Array):
			if b is Dictionary:
				out.append(b as Dictionary)
		return out
	return [
		{"id": "cafe_blend_tide", "name": "潮音深烘拼配", "dine_price": 200, "takeout_price": 300, "stamina": 1, "note": "海风慢烘，焦糖与可可尾韵醇厚顺口。"},
		{"id": "cafe_oat_latte", "name": "海盐燕麦拿铁", "dine_price": 200, "takeout_price": 300, "stamina": 1, "note": "微咸海风奶泡包裹温润燕麦奶香。"},
		{"id": "cafe_citrus_brew", "name": "晴风蜜柑特调", "dine_price": 200, "takeout_price": 300, "stamina": 1, "note": "清爽蜜柑果酸与冷萃花香相得益彰。"},
		{"id": "cafe_cane_mocha", "name": "蔗香琥珀摩卡", "dine_price": 200, "takeout_price": 300, "stamina": 1, "note": "古法岛蔗黑糖融化于手冲浓萃之中。"},
	]


func _selected_brew() -> Dictionary:
	var brews := _get_brews()
	for b in brews:
		if String(b.get("id", "")) == _selected_brew_id:
			return b
	return brews[0] if not brews.is_empty() else {}


func _compute_layout() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	_is_compact = (vs.x <= 760.0 or vs.y <= 480.0)
	if _is_compact:
		var pw := 512.0; var ph := 332.0
		var px := roundf((vs.x - pw) * 0.5); var py := roundf((vs.y - ph) * 0.5)
		_panel_rect = Rect2(px, py, pw, ph)
		_close_rect = Rect2(px + pw - 36.0, py + 10.0, 26.0, 24.0)
		_wallet_pill = Rect2(_close_rect.position.x - 108.0, py + 10.0, 102.0, 24.0)
		_tab_dine_in = Rect2(px + 10.0, py + 40.0, 74.0, 24.0)
		_tab_takeout = Rect2(px + 88.0, py + 40.0, 82.0, 24.0)
		_stamp_bar_r = Rect2(px + 176.0, py + 39.0, 326.0, 26.0)
		_left_lcd_r = Rect2(px + 10.0, py + 70.0, 264.0, 252.0)
		_right_lcd_r = Rect2(px + 282.0, py + 70.0, 220.0, 252.0)
		_order_btn_r = Rect2(_right_lcd_r.position.x + 10.0, _right_lcd_r.end.y - 38.0, _right_lcd_r.size.x - 20.0, 28.0)
	else:
		var pw := minf(784.0, vs.x - 24.0); var ph := minf(504.0, vs.y - 24.0)
		var px := roundf((vs.x - pw) * 0.5); var py := roundf((vs.y - ph) * 0.5)
		_panel_rect = Rect2(px, py, pw, ph)
		_close_rect = Rect2(px + pw - 48.0, py + 16.0, 32.0, 30.0)
		_wallet_pill = Rect2(_close_rect.position.x - 128.0, py + 17.0, 120.0, 28.0)
		_tab_dine_in = Rect2(px + 16.0, py + 54.0, 148.0, 28.0)
		_tab_takeout = Rect2(px + 170.0, py + 54.0, 156.0, 28.0)
		_stamp_bar_r = Rect2(px + 338.0, py + 52.0, maxf(240.0, pw - 354.0), 32.0)
		var lcd_h := ph - 108.0
		var lw := floorf((pw - 46.0) * 0.58)
		_left_lcd_r = Rect2(px + 16.0, py + 92.0, lw, lcd_h)
		_right_lcd_r = Rect2(px + 30.0 + lw, py + 92.0, pw - 46.0 - lw, lcd_h)
		_order_btn_r = Rect2(_right_lcd_r.position.x + 14.0, _right_lcd_r.end.y - 46.0, _right_lcd_r.size.x - 28.0, 34.0)

	_brew_cards.clear()
	var brews := _get_brews()
	var pad_l := 8.0 if _is_compact else 10.0
	var gap := 6.0 if _is_compact else 12.0
	var cw := floorf((_left_lcd_r.size.x - pad_l * 2.0 - gap) * 0.5)
	var ch := floorf((_left_lcd_r.size.y - pad_l * 2.0 - gap) * 0.5)
	for i in range(mini(4, brews.size())):
		var col := i % 2
		var row := i / 2
		var r := Rect2(_left_lcd_r.position.x + pad_l + float(col) * (cw + gap), _left_lcd_r.position.y + pad_l + float(row) * (ch + gap), cw, ch)
		_brew_cards.append({"brew": brews[i], "rect": r})


func _collect_hit_rects() -> Dictionary:
	var hits: Dictionary = {
		"close": _close_rect,
		"tab_dine_in": _tab_dine_in,
		"tab_takeout": _tab_takeout,
		"cta": _order_btn_r,
	}
	for bi in range(_brew_cards.size()):
		hits["brew_%d" % bi] = _brew_cards[bi]["rect"] as Rect2
	return hits


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	_kstate.update(self, event, _collect_hit_rects())
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			close_modal(); accept_event(); return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		var mp := mb.position
		if _close_rect.has_point(mp) or not _panel_rect.has_point(mp):
			close_modal(); accept_event(); return
		if _tab_dine_in.has_point(mp):
			_mode = "dine_in"; ValleyPocketUiTheme.play_sfx("hover", self); queue_redraw(); accept_event(); return
		if _tab_takeout.has_point(mp):
			if _is_takeout_unlocked():
				_mode = "takeout"; ValleyPocketUiTheme.play_sfx("hover", self); queue_redraw()
			else:
				ValleyPocketUiTheme.play_sfx("cancel", self)
			accept_event(); return
		for bc in _brew_cards:
			if (bc["rect"] as Rect2).has_point(mp):
				_selected_brew_id = String((bc["brew"] as Dictionary).get("id", "cafe_blend_tide"))
				ValleyPocketUiTheme.play_sfx("hover", self)
				queue_redraw(); accept_event(); return
		if _order_btn_r.has_point(mp):
			if _can_order_selected():
				ValleyPocketUiTheme.play_sfx("confirm", self)
				if _mode == "takeout":
					order_takeout_requested.emit(_selected_brew_id)
				else:
					order_dine_in_requested.emit(_selected_brew_id, "hot")
			else:
				ValleyPocketUiTheme.play_sfx("cancel", self)
			accept_event()


func _available_bells() -> int:
	if wallet == null:
		return 0
	return int(wallet.get("pocket_bells")) + int(wallet.get("abd_bells"))


func _can_order_selected() -> bool:
	var b := _selected_brew()
	if b.is_empty():
		return false
	var cost := IsleCafeScript.TAKEOUT_PRICE if _mode == "takeout" else IsleCafeScript.DINE_IN_PRICE
	if _available_bells() < cost:
		return false
	if _mode == "takeout":
		if not _is_takeout_unlocked():
			return false
		if pockets == null or not bool(pockets.call("can_add", "cafe_takeout_coffee", 1, "", {"sips_left": 3})):
			return false
	return true


func _draw() -> void:
	if not is_open:
		return
	_compute_layout()
	var f := M.get_body_font()
	if f == null:
		return

	draw_rect(Rect2(Vector2.ZERO, size), M.COL_BACKDROP, true)
	# Layer 1: Outer rounded Millennium chassis
	M.draw_chassis(self, _panel_rect, true, M.COL_PANEL)

	var px := _panel_rect.position.x
	var py := _panel_rect.position.y
	var pad := 10.0 if _is_compact else 16.0
	var hdr_fsz := 12 if _is_compact else 16
	M.draw_rainbow_emblem(self, Vector2(px + pad, roundf(py + pad + (_close_rect.size.y - (12.0 if _is_compact else 14.0)) * 0.5)), 8.0 if _is_compact else 10.0)
	var title := "潮音咖啡角" if _is_compact else "潮音咖啡角 · 现萃吧台"
	M.draw_text(self, f, Vector2(px + pad + (24.0 if _is_compact else 30.0), M.text_baseline_y(py + pad, _close_rect.size.y, hdr_fsz)), title, HORIZONTAL_ALIGNMENT_LEFT, -1, hdr_fsz, M.COL_INK_DEEP, true)

	var bells_v := int(wallet.get("pocket_bells")) if wallet != null else 0
	var b_str := ("%s 铃钱" % IsleWalletScript.format_number(bells_v)) if not _is_compact else IsleWalletScript.format_number(bells_v)
	M.draw_badge_pill(self, _wallet_pill, "coin", b_str)
	M.draw_icon_keycap(self, _close_rect, "close", "", "normal", _kstate.is_pressed("close"), _kstate.is_hovered("close"))

	# Mode toggles (pressed ONLY on live mouse-down!)
	M.draw_icon_keycap(self, _tab_dine_in, "coffee_cup", "堂食" if _is_compact else "堂食现饮", "mint" if _mode == "dine_in" else "normal", _kstate.is_pressed("tab_dine_in"), _kstate.is_hovered("tab_dine_in"))
	var to_ok := _is_takeout_unlocked()
	M.draw_icon_keycap(self, _tab_takeout, "coffee_to_go", "外带杯" if _is_compact else "外带随行杯", "mint" if _mode == "takeout" else ("normal" if to_ok else "locked"), to_ok and _kstate.is_pressed("tab_takeout"), to_ok and _kstate.is_hovered("tab_takeout"))

	# 7-Tier Patron Milestone Stamp Bar (flat 1px track, ZERO 3rd-layer chassis!)
	M._draw_chamfer_rect(self, _stamp_bar_r.position.x, _stamp_bar_r.position.y, _stamp_bar_r.size.x, _stamp_bar_r.size.y, 2.0, M.COL_RULE)
	draw_rect(Rect2(_stamp_bar_r.position + Vector2(1.0, 1.0), _stamp_bar_r.size - Vector2(2.0, 2.0)), Color("#F3EFE2"), true)
	var p_days := int(cafe.get("patron_days")) if cafe != null else 0
	var claimed_a: Array = cafe.get("claimed_milestones") as Array if (cafe != null and cafe.get("claimed_milestones") is Array) else []
	var ms_lbl := ("常客 %d天" % p_days) if _is_compact else ("常客进度 %d天 (%d/7)" % [p_days, claimed_a.size()])
	M.draw_text(self, f, Vector2(_stamp_bar_r.position.x + 8.0, M.text_baseline_y(_stamp_bar_r.position.y, _stamp_bar_r.size.y, 12)), ms_lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)

	var st_sz := 20.0 if _is_compact else 24.0
	var st_gap := 4.0 if _is_compact else 5.0
	var st_x0 := _stamp_bar_r.end.x - 8.0 - (7.0 * st_sz + 6.0 * st_gap)
	var st_y := _stamp_bar_r.position.y + roundf((_stamp_bar_r.size.y - st_sz) * 0.5)
	var tiers := IsleCafeScript.MILESTONES
	for ti in range(mini(7, tiers.size())):
		var td := tiers[ti]
		var done := p_days >= int(td["days"])
		var st_rx := st_x0 + float(ti) * (st_sz + st_gap)
		var sc := 1.0
		if _stamp_pop_t >= 0.0 and ti == _stamp_pop_idx:
			var u := clampf(_stamp_pop_t / IsleMotionScript.CAFE_STAMP_POP_DUR_S, 0.0, 1.0)
			sc = lerpf(1.22, 1.0, IsleMotionScript.ease_out_gentle_back(u))
		var sr := Rect2(st_rx + (st_sz * (1.0 - sc)) * 0.5, st_y + (st_sz * (1.0 - sc)) * 0.5, st_sz * sc, st_sz * sc)
		draw_rect(sr, Color("#FAF0CE") if done else Color("#E6E0D0"), true)
		draw_rect(sr, M.COL_GOLD if done else M.COL_RULE, false, 1.0)
		if done:
			var ic_c := M.get_duotone_icon("coffee_cup", 12, false)
			if ic_c != null:
				draw_texture(ic_c, sr.position + (sr.size - Vector2(12, 12)) * 0.5)
		else:
			M.draw_text(self, f, Vector2(sr.position.x, M.text_baseline_y(sr.position.y, sr.size.y, 12)), "%d" % int(td["days"]), HORIZONTAL_ALIGNMENT_CENTER, sr.size.x, 12, M.COL_SCREEN_DIM)

	# Layer 2: Left Brew Menu LCD & Right Tasting Notes LCD
	M.draw_lcd_screen(self, _left_lcd_r, false, true)
	M.draw_lcd_screen(self, _right_lcd_r, false, true)

	var cost_now := IsleCafeScript.TAKEOUT_PRICE if _mode == "takeout" else IsleCafeScript.DINE_IN_PRICE
	for bi in range(_brew_cards.size()):
		var bc := _brew_cards[bi]
		var r := bc["rect"] as Rect2
		var bd := bc["brew"] as Dictionary
		var bid := String(bd.get("id", "cafe_blend_tide"))
		var is_sel := (bid == _selected_brew_id)
		var bk := "brew_%d" % bi
		var cf := M.draw_keycap(self, r, "mint" if is_sel else "normal", _kstate.is_pressed(bk), _kstate.is_hovered(bk))
		var thumb_id := "cafe_takeout_coffee" if _mode == "takeout" else bid
		var th: Texture2D = thumb_baker.get_thumb(thumb_id) if (thumb_baker != null and thumb_baker.has_method("get_thumb")) else null
		if th == null and thumb_baker != null and thumb_baker.has_method("get_thumb"):
			th = thumb_baker.get_thumb("furn_bone_china_cup")
		var tsz := 42.0 if _is_compact else 56.0
		if th != null:
			draw_texture_rect(th, Rect2(roundf(cf.position.x + (cf.size.x - tsz) * 0.5), roundf(cf.position.y + (6.0 if _is_compact else 18.0)), tsz, tsz), false)
		var b_nm := M.fit_text_px(String(bd.get("name", bid)), cf.size.x - 8.0, 12)
		M.draw_text(self, f, Vector2(cf.position.x + 4.0, cf.end.y - (20.0 if _is_compact else 30.0)), b_nm, HORIZONTAL_ALIGNMENT_CENTER, cf.size.x - 8.0, 12, M.COL_INK_DEEP)
		M.draw_text(self, f, Vector2(cf.position.x + 4.0, cf.end.y - (5.0 if _is_compact else 10.0)), "%d 铃钱" % cost_now, HORIZONTAL_ALIGNMENT_CENTER, cf.size.x - 8.0, 12, M.COL_ACCENT_TEXT)

	# Right panel: Selected brew details + Beidou tasting note + next milestone preview
	var sel_b := _selected_brew()
	var lpad := 10.0 if _is_compact else 14.0
	var rx := _right_lcd_r.position.x + lpad
	var ry := _right_lcd_r.position.y + lpad
	var rw := _right_lcd_r.size.x - lpad * 2.0
	var pbox := 48.0 if _is_compact else 76.0
	M._draw_chamfer_rect(self, rx, ry, pbox, pbox, 2.0, M.COL_RULE)
	draw_rect(Rect2(rx + 1.0, ry + 1.0, pbox - 2.0, pbox - 2.0), Color("#F3EFE2"), true)
	var prev_id := "cafe_takeout_coffee" if _mode == "takeout" else String(sel_b.get("id", "cafe_blend_tide"))
	var p_th: Texture2D = thumb_baker.get_thumb(prev_id) if (thumb_baker != null and thumb_baker.has_method("get_thumb")) else null
	if p_th != null:
		draw_texture_rect(p_th, Rect2(rx + 4.0, ry + 4.0, pbox - 8.0, pbox - 8.0), false)

	var ix0 := rx + pbox + 10.0
	var tw_i := rx + rw - ix0
	M.draw_text(self, f, Vector2(ix0, ry + (15.0 if _is_compact else 20.0)), M.fit_text_px(String(sel_b.get("name", "手冲咖啡")), tw_i, 12 if _is_compact else 16), HORIZONTAL_ALIGNMENT_LEFT, -1, 12 if _is_compact else 16, M.COL_INK_DEEP)
	var stam_lbl := "三口体力 +3" if _mode == "takeout" else "体力 +1"
	M.draw_badge_pill(self, Rect2(ix0, ry + (22.0 if _is_compact else 30.0), minf(tw_i, 118.0), 20.0), "apple", stam_lbl, Color("#FDF3E7"), Color("#E6B08E"), M.COL_HOT_SIDE)
	if not _is_compact:
		M.draw_badge_pill(self, Rect2(ix0, ry + 54.0, minf(tw_i, 118.0), 20.0), "nook_stamp", "每日首杯盖章" if _mode == "dine_in" else "随行三口畅饮")

	var hl_y := ry + pbox + (8.0 if _is_compact else 14.0)
	M.draw_hairline(self, rx, hl_y, rw)
	var note_y := hl_y + (16.0 if _is_compact else 22.0)
	M.draw_text(self, f, Vector2(rx, note_y), "焙豆风味手札", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
	var note_lines := M.wrap_text_px(String(sel_b.get("note", "现磨手冲，暖胃提神。")), rw, 12)
	var max_nl := 2 if _is_compact else 3
	for ni in range(mini(max_nl, note_lines.size())):
		M.draw_text(self, f, Vector2(rx, note_y + 18.0 + float(ni) * 16.0), note_lines[ni], HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_INK)

	var next_m: Dictionary = cafe.call("get_next_milestone") as Dictionary if (cafe != null and cafe.has_method("get_next_milestone")) else {}
	var ms_y := _order_btn_r.position.y - (32.0 if _is_compact else 44.0)
	M.draw_hairline(self, rx, ms_y - 6.0, rw)
	var nxt_s := _status_msg if not _status_msg.is_empty() else ("常客谢礼已全部集齐" if next_m.is_empty() else ("第 %d 天礼 · %s" % [int(next_m.get("days", 3)), String(next_m.get("title", ""))]))
	M.draw_text(self, f, Vector2(rx, ms_y + (12.0 if _is_compact else 16.0)), M.fit_text_px(nxt_s, rw, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ACCENT_TEXT)

	# Single Coral Primary CTA!
	var can_go := _can_order_selected()
	var cta_lbl := ""
	if _mode == "takeout":
		cta_lbl = ("外带 · %d" % cost_now) if _is_compact else ("打包外带杯 · %d 铃钱" % cost_now)
	else:
		cta_lbl = ("堂食 · %d" % cost_now) if _is_compact else ("请焙豆现萃 · %d 铃钱" % cost_now)
	if not can_go:
		if _available_bells() < cost_now:
			cta_lbl = "铃钱不足"
		elif _mode == "takeout":
			cta_lbl = "口袋已满"
	M.draw_icon_keycap(self, _order_btn_r, "coffee_to_go" if _mode == "takeout" else "coffee_cup", cta_lbl, "coral" if can_go else "locked", can_go and _kstate.is_pressed("cta"), can_go and _kstate.is_hovered("cta"))
