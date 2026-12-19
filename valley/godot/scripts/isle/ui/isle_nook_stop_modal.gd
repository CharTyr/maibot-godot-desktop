extends Control
class_name IsleNookStopModal
## MaiValley Rounded Millennium × Design-Taste-Frontend Nook Stop Terminal UI (服务终端机).
## - Max 2 container layers (Chassis > LCD > 1px hairlines & flat KPI stat tiles)
## - Tab 1 ABD: Single-line streak w/ inline 7 LEDs + 3-col bold 20px KPI tiles (Pocket / ABD / Loan)
##              + 4 icon deposit/withdraw keys + hairline + loan progress & single Coral [结清余款] CTA (zero duplicate!)
## - Tab 2 Miles & Tab 3 Shopping: Icon-led tabs, pure [close] icon, crisp pagination!

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")
const IsleNookStopScript = preload("res://scripts/isle/facilities/isle_nook_stop.gd")
const IsleHomeScript = preload("res://scripts/isle/facilities/isle_home.gd")
const IsleOnboardingScript = preload("res://scripts/isle/facilities/isle_onboarding.gd")
const IsleClockScript = preload("res://scripts/isle/world/isle_clock.gd")

signal daily_checkin_requested()
signal abd_deposit_requested(amount: int)
signal abd_withdraw_requested(amount: int)
signal pay_loan_requested(amount: int)
signal pay_relocation_requested(use_miles: bool)
signal redeem_miles_requested(offer_id: String)
signal order_shopping_requested(item_id: String)
signal closed()

const TABS: Array[Dictionary] = [
	{"id": "abd", "label": "储蓄", "short": "储蓄", "icon": "bell_bag"},
	{"id": "miles", "label": "兑换", "short": "兑换", "icon": "nook_stamp"},
	{"id": "shopping", "label": "网购", "short": "网购", "icon": "package"},
]

var db: IsleContentDBScript
var wallet: IsleWalletScript
var nook_stop: IsleNookStopScript
var home: IsleHomeScript
var onboarding: IsleOnboardingScript
var clock: IsleClockScript
var island_eval: Variant = null
var thumb_baker: Variant = null

var is_open: bool = false
var _tab: String = "abd"
var _miles_page: int = 0
var _shop_page: int = 0
var _selected_offer_id: String = "pocket_30"
var _selected_shop_id: String = ""
var _is_compact: bool = false

var _panel_rect: Rect2 = Rect2()
var _close_rect: Rect2 = Rect2()
var _tab_rects: Array[Rect2] = []
var _checkin_rect: Rect2 = Rect2()
var _action_btns: Array[Dictionary] = []
var _loan_btns: Array[Dictionary] = []
var _card_rects: Array[Dictionary] = []
var _pag_rects: Dictionary = {}
var _alt_reloc_rect: Rect2 = Rect2()
var _cta_rect: Rect2 = Rect2()
var _body_rect: Rect2 = Rect2()
var _has_footer_bar: bool = true
var _kstate: M.KeycapState = M.KeycapState.new()


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)


func setup(p_db: IsleContentDBScript, p_wallet: IsleWalletScript, p_stop: IsleNookStopScript, p_home: IsleHomeScript, p_onb: IsleOnboardingScript, p_clock: IsleClockScript, p_baker: Variant = null) -> void:
	db = p_db
	wallet = p_wallet
	nook_stop = p_stop
	home = p_home
	onboarding = p_onb
	clock = p_clock
	thumb_baker = p_baker


func open_modal(initial_tab: String = "abd") -> void:
	_tab = initial_tab if initial_tab in ["abd", "miles", "shopping"] else "abd"
	is_open = true
	visible = true
	_miles_page = 0
	_shop_page = 0
	_kstate.reset(self)
	if residents != null and residents.manager_only:
		_selected_shop_id = "" if residents.cabin.known.is_empty() else residents.cabin.known.front()
	elif nook_stop != null and not nook_stop.daily_specials.is_empty() and _selected_shop_id.is_empty():
		_selected_shop_id = nook_stop.daily_specials[0]
	_compute_layout()
	ValleyPocketUiTheme.play_sfx("open", self)
	queue_redraw()


func close_modal() -> void:
	if not is_open:
		return
	is_open = false
	_kstate.reset(self)
	IsleMotionScript.animate_modal_close(self, func() -> void:
		closed.emit()
	)


func get_panel_rect() -> Rect2:
	_compute_layout()
	return _panel_rect


func _visible_miles_offers() -> Array[Dictionary]:
	var designer_ok := (island_eval != null and bool(island_eval.get("island_designer_unlocked")))
	var out: Array[Dictionary] = []
	for o in IsleNookStopScript.MILES_CATALOG:
		if bool(o.get("requires_designer", false)) and not designer_ok:
			continue
		out.append(o)
	return out


var residents: Variant


func _shopping_pool() -> Array[String]:
	var pool: Array[String] = []
	if residents != null and residents.manager_only:
		pool.assign(residents.cabin.known)
		return pool
	if nook_stop == null:
		return pool
	for sid in nook_stop.daily_specials:
		if not pool.has(sid): pool.append(sid)
	for cid in nook_stop.catalog_items:
		if not pool.has(cid) and db != null and int(db.get_item(cid).get("buy_price", 0)) > 0:
			pool.append(cid)
	return pool


func _compute_layout() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	_is_compact = (vs.x <= 760.0 or vs.y <= 480.0)
	var pw := minf(vs.x - 16.0, 516.0 if _is_compact else 820.0)
	var ph := minf(vs.y - 16.0, 340.0 if _is_compact else 504.0)
	var px := roundf((vs.x - pw) * 0.5)
	var py := roundf((vs.y - ph) * 0.5)
	_panel_rect = Rect2(px, py, pw, ph)

	var pad := 10.0 if _is_compact else 16.0
	var hdr_h := 26.0 if _is_compact else 30.0
	var close_w := 26.0 if _is_compact else 32.0
	_close_rect = Rect2(px + pw - pad - close_w, py + pad, close_w, hdr_h - 2.0 if _is_compact else hdr_h)

	_tab_rects.clear()
	var tx := px + pad
	var ty := py + pad + hdr_h + 6.0
	var tw := 72.0 if _is_compact else 92.0
	var th := 22.0 if _is_compact else 26.0
	for _i in range(TABS.size()):
		_tab_rects.append(Rect2(tx, ty, tw, th))
		tx += tw + (6.0 if _is_compact else 8.0)

	var needs_reloc := (onboarding != null and not onboarding.relocation_paid)
	_has_footer_bar = (_tab != "abd") or needs_reloc
	var foot_h := 30.0 if _is_compact else 36.0
	var foot_y := py + ph - pad - foot_h
	_cta_rect = Rect2(px + pw - pad - (164.0 if _is_compact else 212.0), foot_y, 164.0 if _is_compact else 212.0, foot_h) if _has_footer_bar else Rect2()
	_alt_reloc_rect = Rect2(_cta_rect.position.x - (142.0 if _is_compact else 180.0) - 8.0, foot_y, 142.0 if _is_compact else 180.0, foot_h) if (_tab == "abd" and needs_reloc) else Rect2()

	var body_y := ty + th + 8.0
	var body_end := (foot_y - 8.0) if _has_footer_bar else (py + ph - pad)
	var body_h := body_end - body_y
	_body_rect = Rect2(px + pad, body_y, pw - pad * 2.0, body_h)

	_action_btns.clear()
	_loan_btns.clear()
	_card_rects.clear()
	_checkin_rect = Rect2()

	var pag_reserve := 24.0 if _is_compact else 30.0
	if _tab == "abd":
		var lpad := 10.0 if _is_compact else 16.0
		var ix := _body_rect.position.x + lpad
		var iw := _body_rect.size.x - lpad * 2.0
		var z1_y := _body_rect.position.y + (10.0 if _is_compact else 14.0)
		var chk_w := 76.0 if _is_compact else 108.0
		var chk_h := 24.0 if _is_compact else 28.0
		_checkin_rect = Rect2(ix + iw - chk_w, z1_y, chk_w, chk_h)

		var kpi_y := z1_y + chk_h + (16.0 if _is_compact else 24.0)
		var kpi_h := 44.0 if _is_compact else 64.0
		var by := kpi_y + kpi_h + (8.0 if _is_compact else 16.0)
		var gap_b := 6.0 if _is_compact else 8.0
		var bw := floorf((iw - gap_b * 3.0) / 4.0)
		var bh := 26.0 if _is_compact else 34.0
		var ops := [
			{"id": "dep_10k", "icon": "deposit", "label": "存1万" if _is_compact else "存 1万"},
			{"id": "dep_all", "icon": "deposit", "label": "全存"},
			{"id": "wd_10k", "icon": "withdraw", "label": "取1万" if _is_compact else "取 1万"},
			{"id": "wd_50k", "icon": "withdraw", "label": "取5万" if _is_compact else "取 5万"},
		]
		for i in range(ops.size()):
			_action_btns.append({"id": ops[i]["id"], "icon": ops[i]["icon"], "label": ops[i]["label"], "rect": Rect2(ix + float(i) * (bw + gap_b), by, bw, bh)})

		if not needs_reloc:
			var lby := by + bh + (38.0 if _is_compact else 74.0)
			var lbw := floorf((iw - gap_b * 2.0) / 3.0)
			var lbh := 26.0 if _is_compact else 36.0
			var lops := [
				{"id": "pay_10k", "icon": "coin", "label": "还 1万", "amount": 10000},
				{"id": "pay_50k", "icon": "coin", "label": "还 5万", "amount": 50000},
				{"id": "pay_all", "icon": "check", "label": "结清余款", "amount": -1},
			]
			for i in range(lops.size()):
				_loan_btns.append({"id": lops[i]["id"], "icon": lops[i]["icon"], "label": lops[i]["label"], "amount": lops[i]["amount"], "rect": Rect2(ix + float(i) * (lbw + gap_b), lby, lbw, lbh)})
	elif _tab == "miles":
		var vis_offers := _visible_miles_offers()
		var cols := 2
		var rows_n := 3 if _is_compact else 4
		var per_p := cols * rows_n
		var total_p := maxi(1, int(ceil(float(vis_offers.size()) / float(per_p))))
		_miles_page = clampi(_miles_page, 0, total_p - 1)
		var lpad := 10.0 if _is_compact else 14.0
		var gap := 6.0 if _is_compact else 10.0
		var cw := floorf((_body_rect.size.x - lpad * 2.0 - gap) / float(cols))
		var ch := floorf((body_h - lpad * 2.0 - (pag_reserve if total_p > 1 else 0.0) - gap * float(rows_n - 1)) / float(rows_n))
		var s0 := _miles_page * per_p
		for k in range(mini(per_p, vis_offers.size() - s0)):
			var r_i := k / cols; var c_i := k % cols
			var o := vis_offers[s0 + k]
			_card_rects.append({"id": String(o["id"]), "offer": o, "rect": Rect2(_body_rect.position.x + lpad + float(c_i) * (cw + gap), body_y + lpad + float(r_i) * (ch + gap), cw, ch)})
	elif _tab == "shopping" and nook_stop != null:
		var pool := _shopping_pool()
		var cols := 4 if _is_compact else 5
		var rows_n := 2 if _is_compact else 3
		var per_p := cols * rows_n
		var total_p := maxi(1, int(ceil(float(pool.size()) / float(per_p))))
		_shop_page = clampi(_shop_page, 0, total_p - 1)
		var lpad := 10.0 if _is_compact else 14.0
		var gap := 6.0 if _is_compact else 10.0
		var cw := floorf((_body_rect.size.x - lpad * 2.0 - gap * float(cols - 1)) / float(cols))
		var ch := floorf((body_h - lpad * 2.0 - (pag_reserve if total_p > 1 else 0.0) - gap * float(rows_n - 1)) / float(rows_n))
		var s0 := _shop_page * per_p
		for k in range(mini(per_p, pool.size() - s0)):
			var r_i := k / cols; var c_i := k % cols
			_card_rects.append({"id": pool[s0 + k], "rect": Rect2(_body_rect.position.x + lpad + float(c_i) * (cw + gap), body_y + lpad + float(r_i) * (ch + gap), cw, ch)})
	_sync_visible_selection()


func _sync_visible_selection() -> void:
	if _tab == "miles" and not _card_rects.is_empty():
		var vis := false
		for cd in _card_rects:
			if String(cd["id"]) == _selected_offer_id:
				vis = true; break
		if not vis:
			_selected_offer_id = String(_card_rects[0]["id"])
	elif _tab == "shopping" and not _card_rects.is_empty():
		var vis := false
		for cd in _card_rects:
			if String(cd["id"]) == _selected_shop_id:
				vis = true; break
		if not vis:
			_selected_shop_id = String(_card_rects[0]["id"])


func _collect_hit_rects() -> Dictionary:
	var hits: Dictionary = {"close": _close_rect}
	for ti in range(_tab_rects.size()):
		hits["tab_%d" % ti] = _tab_rects[ti]
	if _tab == "abd":
		if _checkin_rect.has_area():
			hits["checkin"] = _checkin_rect
		for ai in range(_action_btns.size()):
			hits["act_%d" % ai] = _action_btns[ai]["rect"] as Rect2
		for li in range(_loan_btns.size()):
			hits["loan_%d" % li] = _loan_btns[li]["rect"] as Rect2
		if _alt_reloc_rect.has_area():
			hits["alt_reloc"] = _alt_reloc_rect
	else:
		for ci in range(_card_rects.size()):
			hits["card_%d" % ci] = _card_rects[ci]["rect"] as Rect2
		var pr: Rect2 = _pag_rects.get("prev_rect", Rect2()) as Rect2
		var nr: Rect2 = _pag_rects.get("next_rect", Rect2()) as Rect2
		if pr.has_area():
			hits["pag_prev"] = pr
		if nr.has_area():
			hits["pag_next"] = nr
	if _cta_rect.has_area():
		hits["cta"] = _cta_rect
	return hits


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	_kstate.update(self, event, _collect_hit_rects())
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			if _tab == "miles" and _miles_page > 0:
				_miles_page -= 1; ValleyPocketUiTheme.play_sfx("tab", self)
			elif _tab == "shopping" and _shop_page > 0:
				_shop_page -= 1; ValleyPocketUiTheme.play_sfx("tab", self)
			_compute_layout(); queue_redraw(); accept_event(); return
		if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			if _tab == "miles":
				_miles_page += 1; ValleyPocketUiTheme.play_sfx("tab", self)
			elif _tab == "shopping":
				_shop_page += 1; ValleyPocketUiTheme.play_sfx("tab", self)
			_compute_layout(); queue_redraw(); accept_event(); return
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			close_modal(); accept_event(); return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		var mp := mb.position
		if _close_rect.has_point(mp) or not _panel_rect.has_point(mp):
			close_modal(); accept_event(); return
		for ti in range(_tab_rects.size()):
			if _tab_rects[ti].has_point(mp):
				var next_t := String(TABS[ti]["id"])
				if next_t != _tab:
					_tab = next_t
					ValleyPocketUiTheme.play_sfx("tab", self)
					_compute_layout(); queue_redraw()
				accept_event(); return
		var pr: Rect2 = _pag_rects.get("prev_rect", Rect2()) as Rect2
		var nr: Rect2 = _pag_rects.get("next_rect", Rect2()) as Rect2
		if pr.has_area() and pr.has_point(mp):
			if _tab == "miles" and _miles_page > 0:
				_miles_page -= 1; ValleyPocketUiTheme.play_sfx("tab", self)
			elif _tab == "shopping" and _shop_page > 0:
				_shop_page -= 1; ValleyPocketUiTheme.play_sfx("tab", self)
			_compute_layout(); queue_redraw(); accept_event(); return
		if nr.has_area() and nr.has_point(mp):
			if _tab == "miles":
				_miles_page += 1; ValleyPocketUiTheme.play_sfx("tab", self)
			elif _tab == "shopping":
				_shop_page += 1; ValleyPocketUiTheme.play_sfx("tab", self)
			_compute_layout(); queue_redraw(); accept_event(); return
		if _tab == "abd":
			if _checkin_rect.has_point(mp):
				daily_checkin_requested.emit(); accept_event(); return
			for ab in _action_btns:
				if (ab["rect"] as Rect2).has_point(mp):
					var aid := String(ab["id"])
					if aid == "dep_10k": abd_deposit_requested.emit(10000)
					elif aid == "dep_all": abd_deposit_requested.emit(wallet.pocket_bells if wallet != null else 0)
					elif aid == "wd_10k": abd_withdraw_requested.emit(10000)
					elif aid == "wd_50k": abd_withdraw_requested.emit(50000)
					accept_event(); return
			if home != null and home.loan_balance > 0 and (onboarding == null or onboarding.relocation_paid):
				for lb in _loan_btns:
					if (lb["rect"] as Rect2).has_point(mp):
						var amt := int(lb["amount"])
						var pay_v := mini(home.loan_balance, wallet.abd_bells if wallet != null else 0) if amt < 0 else mini(amt, mini(home.loan_balance, wallet.abd_bells if wallet != null else 0))
						if pay_v > 0:
							pay_loan_requested.emit(pay_v)
						accept_event(); return
			if onboarding != null and not onboarding.relocation_paid and _alt_reloc_rect.has_area() and _alt_reloc_rect.has_point(mp):
				pay_relocation_requested.emit(false)
				accept_event(); return
			if _cta_rect.has_area() and _cta_rect.has_point(mp):
				if onboarding != null and not onboarding.relocation_paid:
					pay_relocation_requested.emit(true)
				accept_event(); return
		elif _tab == "miles":
			for cd in _card_rects:
				if (cd["rect"] as Rect2).has_point(mp):
					_selected_offer_id = String(cd["id"])
					ValleyPocketUiTheme.play_sfx("tab", self)
					queue_redraw(); accept_event(); return
			if _cta_rect.has_area() and _cta_rect.has_point(mp) and not _selected_offer_id.is_empty():
				_sync_visible_selection()
				ValleyPocketUiTheme.play_sfx("confirm", self)
				redeem_miles_requested.emit(_selected_offer_id); accept_event(); return
		elif _tab == "shopping":
			for cd in _card_rects:
				if (cd["rect"] as Rect2).has_point(mp):
					_selected_shop_id = String(cd["id"])
					ValleyPocketUiTheme.play_sfx("tab", self)
					queue_redraw(); accept_event(); return
			if _cta_rect.has_area() and _cta_rect.has_point(mp) and not _selected_shop_id.is_empty():
				_sync_visible_selection()
				ValleyPocketUiTheme.play_sfx("confirm", self)
				order_shopping_requested.emit(_selected_shop_id); accept_event(); return


func _draw() -> void:
	if not is_open or db == null or wallet == null or nook_stop == null:
		return
	_compute_layout()
	var f := M.get_body_font()
	if f == null:
		return

	draw_rect(Rect2(Vector2.ZERO, size), M.COL_BACKDROP, true)
	M.draw_chassis(self, _panel_rect, true, M.COL_PANEL)

	var pad := 10.0 if _is_compact else 16.0
	var px := _panel_rect.position.x
	var py := _panel_rect.position.y

	# Header: Rainbow mark + clean title + Miles pill + pure [close] icon!
	var hdr_fsz := 12 if _is_compact else 16
	M.draw_rainbow_emblem(self, Vector2(px + pad, roundf(py + pad + (_close_rect.size.y - 14.0) * 0.5)), 10.0)
	M.draw_text(self, f, Vector2(px + pad + 30.0, M.text_baseline_y(py + pad, _close_rect.size.y, hdr_fsz)), "服务终端", HORIZONTAL_ALIGNMENT_LEFT, -1, hdr_fsz, M.COL_INK_DEEP, true)
	var m_str := "%s 里" % IsleWalletScript.format_number(wallet.miles)
	var mp_w := clampf(M.measure_text_px(m_str, 12) + 42.0, 80.0, 136.0)
	M.draw_badge_pill(self, Rect2(_close_rect.position.x - mp_w - 8.0, py + pad + 1.0, mp_w, _close_rect.size.y - 2.0), "nook_stamp", m_str, Color("#EDF6EE"), Color("#A9D2B2"), M.COL_ACCENT_TEXT)
	M.draw_icon_keycap(self, _close_rect, "close", "", "normal", _kstate.is_pressed("close"), _kstate.is_hovered("close"))

	# Icon-First Tabs
	for ti in range(TABS.size()):
		var active := (String(TABS[ti]["id"]) == _tab)
		var lbl := String(TABS[ti]["short"]) if _is_compact else String(TABS[ti]["label"])
		var tk := "tab_%d" % ti
		M.draw_icon_keycap(self, _tab_rects[ti], String(TABS[ti]["icon"]), lbl, "mint" if active else "normal", _kstate.is_pressed(tk), _kstate.is_hovered(tk))

	M.draw_lcd_screen(self, _body_rect, false, true)
	var pag_h := 20.0 if _is_compact else 24.0
	var pag_r := Rect2(_body_rect.position.x + 10.0, _body_rect.end.y - pag_h - 6.0, _body_rect.size.x - 20.0, pag_h)
	_pag_rects = {}

	if _tab == "abd":
		var lpad := 10.0 if _is_compact else 16.0
		var ix := _body_rect.position.x + lpad
		var iw := _body_rect.size.x - lpad * 2.0
		var z1_y := _body_rect.position.y + (10.0 if _is_compact else 14.0)
		var cur_dk := clock.get_current_day_key() if clock != null else 0
		var can_chk := cur_dk > nook_stop.last_login_day_key

		# Zone 1: Single-line Check-in Row w/ Inline 7 LEDs + Icon Button
		var ic_st := M.get_duotone_icon("nook_stamp", 12, false)
		if ic_st != null:
			draw_texture(ic_st, Vector2(ix, z1_y + (5.0 if _is_compact else 8.0)))
		var st_lbl := "%d 天" % nook_stop.login_streak
		M.draw_text(self, f, Vector2(ix + 16.0, z1_y + (15.0 if _is_compact else 18.0)), st_lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_INK)
		var led_x0 := ix + (64.0 if _is_compact else 76.0)
		for di in range(7):
			M.draw_led(self, Vector2(led_x0 + float(di) * (12.0 if _is_compact else 16.0), z1_y + (8.0 if _is_compact else 10.0)), di < mini(nook_stop.login_streak, 7))
		M.draw_icon_keycap(self, _checkin_rect, "check", "签到" if can_chk else "已签", "mint" if can_chk else "locked", can_chk and _kstate.is_pressed("checkin"), can_chk and _kstate.is_hovered("checkin"))

		var hl1_y := _checkin_rect.end.y + (8.0 if _is_compact else 12.0)
		M.draw_hairline(self, ix, hl1_y, iw)

		# Zone 2: 3-Column Bold Big-Number KPI Stat Tiles (replaces cramped 4-line text block!)
		var kpi_y := hl1_y + (8.0 if _is_compact else 12.0)
		var kpi_h := 44.0 if _is_compact else 64.0
		var kpi_gap := 6.0 if _is_compact else 12.0
		var kpi_w := floorf((iw - kpi_gap * 2.0) / 3.0)
		M.draw_stat_tile(self, Rect2(ix, kpi_y, kpi_w, kpi_h), "coin", "口袋", IsleWalletScript.format_number(wallet.pocket_bells), M.COL_INK_DEEP, _is_compact)
		M.draw_stat_tile(self, Rect2(ix + kpi_w + kpi_gap, kpi_y, kpi_w, kpi_h), "bell_bag", "储蓄", IsleWalletScript.format_number(wallet.abd_bells), M.COL_ACCENT_TEXT, _is_compact)
		var has_loan := home != null and home.loan_balance > 0
		var needs_reloc := onboarding != null and not onboarding.relocation_paid
		var c3_lbl := "移居费" if needs_reloc else ("房贷" if has_loan else "利率")
		var c3_val := ("%s 里" % IsleWalletScript.format_number(onboarding.relocation_debt_miles)) if needs_reloc else (IsleWalletScript.format_number(home.loan_balance) if has_loan else "0.05%")
		var c3_col := M.COL_HOT_SIDE if (needs_reloc or has_loan) else M.COL_ACCENT_TEXT
		M.draw_stat_tile(self, Rect2(ix + (kpi_w + kpi_gap) * 2.0, kpi_y, iw - (kpi_w + kpi_gap) * 2.0, kpi_h), "home", c3_lbl, c3_val, c3_col, _is_compact)

		# Zone 3: 4 Icon-First Deposit / Withdraw Keycaps
		for ai in range(_action_btns.size()):
			var ab := _action_btns[ai]
			var ak := "act_%d" % ai
			M.draw_icon_keycap(self, ab["rect"] as Rect2, String(ab["icon"]), String(ab["label"]), "normal", _kstate.is_pressed(ak), _kstate.is_hovered(ak))

		# Zone 4: Hairline + Loan Repayment Progress & Single Coral CTA (ZERO duplicate footer CTA!)
		var hl2_y := (_action_btns[0]["rect"] as Rect2).end.y + (10.0 if _is_compact else 18.0)
		M.draw_hairline(self, ix, hl2_y, iw)
		var sec_y := hl2_y + (8.0 if _is_compact else 14.0)
		if has_loan and not needs_reloc:
			var orig_loan := maxi(1, int(IsleHomeScript.HOUSE_STAGES[clampi(home.stage, 1, 7)]["loan"]))
			var paid_frac := clampf(1.0 - float(home.loan_balance) / float(orig_loan), 0.0, 1.0)
			var st_nm := String(IsleHomeScript.HOUSE_STAGES[clampi(home.stage, 0, 7)]["name"])
			M.draw_text(self, f, Vector2(ix, sec_y + 12.0), "房贷 · %s" % st_nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
			var pct_sz := 12 if _is_compact else 16
			M.draw_text(self, f, Vector2(ix + iw - 72.0, sec_y + 12.0), "%d%%" % int(roundf(paid_frac * 100.0)), HORIZONTAL_ALIGNMENT_RIGHT, 72.0, pct_sz, M.COL_ACCENT_TEXT)
			M.draw_segmented_meter(self, Rect2(ix, sec_y + (17.0 if _is_compact else 22.0), iw, 8.0 if _is_compact else 12.0), paid_frac, 14)
			for li in range(_loan_btns.size()):
				var lb := _loan_btns[li]
				var amt := int(lb["amount"])
				var is_all := (amt < 0)
				var can_l := wallet.abd_bells > 0 and (is_all or wallet.abd_bells >= mini(amt, home.loan_balance))
				var lbl_b := String(lb["label"])
				if is_all and wallet.abd_bells < home.loan_balance:
					lbl_b = "全部偿还"
				var tone_b := ("coral" if is_all else "normal") if can_l else "locked"
				var lk := "loan_%d" % li
				M.draw_icon_keycap(self, lb["rect"] as Rect2, String(lb["icon"]), lbl_b, tone_b, can_l and _kstate.is_pressed(lk), can_l and _kstate.is_hovered(lk))
		elif needs_reloc:
			var msg_r := Rect2(ix, sec_y + 2.0, iw, 28.0 if _is_compact else 34.0)
			M.draw_badge_pill(self, msg_r, "home", "5,000 里 / 49,800 G")
			var can_bells := (wallet.pocket_bells + wallet.abd_bells) >= onboarding.relocation_debt_bells
			M.draw_icon_keycap(self, _alt_reloc_rect, "coin", "%s G" % IsleWalletScript.format_number(onboarding.relocation_debt_bells), "mint" if can_bells else "locked", can_bells and _kstate.is_pressed("alt_reloc"), can_bells and _kstate.is_hovered("alt_reloc"))
			var can_mi := wallet.miles >= onboarding.relocation_debt_miles
			M.draw_icon_keycap(self, _cta_rect, "nook_stamp", "5,000 里", "coral" if can_mi else "locked", can_mi and _kstate.is_pressed("cta"), can_mi and _kstate.is_hovered("cta"))
		else:
			var ok_r := Rect2(ix, sec_y + 4.0, iw, 30.0 if _is_compact else 36.0)
			M.draw_badge_pill(self, ok_r, "check", "已结清", Color("#EDF6EE"), Color("#A9D2B2"), M.COL_ACCENT_TEXT)

	elif _tab == "miles":
		var vis_offers_d := _visible_miles_offers()
		var sel_cost := 0
		var sel_done := false
		for o in vis_offers_d:
			if String(o["id"]) == _selected_offer_id:
				sel_cost = int(o["cost"])
				sel_done = nook_stop.redeemed_once.has(_selected_offer_id)
				break
		for ci in range(_card_rects.size()):
			var cd := _card_rects[ci]
			var r := cd["rect"] as Rect2
			var o := cd["offer"] as Dictionary
			var oid := String(o["id"])
			var is_sel := (oid == _selected_offer_id)
			var done := nook_stop.redeemed_once.has(oid)
			var ck := "card_%d" % ci
			var cf := M.draw_keycap(self, r, "mint" if is_sel else "normal", _kstate.is_pressed(ck), _kstate.is_hovered(ck))
			if is_sel:
				M.draw_focus_brackets(self, r, 0.0, M.COL_HOT)
			var ty_c := M.text_baseline_y(cf.position.y, cf.size.y, 12)
			M.draw_text(self, f, Vector2(cf.position.x + 10.0, ty_c), M.fit_text_px(String(o["name"]), cf.size.x - 86.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM if done else (M.COL_ON_INK if is_sel else M.COL_INK_DEEP))
			var cost_s := "已兑换" if done else ("%s 里" % IsleWalletScript.format_number(int(o["cost"])))
			M.draw_text(self, f, Vector2(cf.end.x - 76.0, ty_c), cost_s, HORIZONTAL_ALIGNMENT_RIGHT, 68.0, 12, M.COL_SCREEN_DIM if done else (M.COL_ON_INK if is_sel else M.COL_ACCENT_TEXT))
		var per_m := 2 * (3 if _is_compact else 4)
		_pag_rects = M.draw_pagination_bar(self, pag_r, _miles_page, maxi(1, int(ceil(float(vis_offers_d.size()) / float(per_m)))), _is_compact, _kstate)
		var can_rd := not sel_done and sel_cost > 0 and wallet.miles >= sel_cost
		M.draw_icon_keycap(self, _cta_rect, "nook_stamp", "兑换" if not sel_done else "已兑换", "coral" if can_rd else "locked", can_rd and _kstate.is_pressed("cta"), can_rd and _kstate.is_hovered("cta"))

	elif _tab == "shopping":
		var cur_dk := clock.get_current_day_key() if clock != null else 0
		var hw_dk := clock.high_water_day_key if clock != null else -1
		var rem_ord := nook_stop.get_orders_remaining_today(cur_dk, hw_dk)
		var pool := _shopping_pool()
		for ci in range(_card_rects.size()):
			var cd := _card_rects[ci]
			var r := cd["rect"] as Rect2
			var iid := String(cd["id"])
			var is_sel := (iid == _selected_shop_id)
			var ck := "card_%d" % ci
			var cf := M.draw_keycap(self, r, "mint" if is_sel else "normal", _kstate.is_pressed(ck), _kstate.is_hovered(ck))
			if is_sel:
				M.draw_focus_brackets(self, r, 0.0, M.COL_HOT)
			var th: Texture2D = thumb_baker.get_thumb(iid) if (thumb_baker != null and thumb_baker.has_method("get_thumb")) else null
			var tsz := floorf(minf(cf.size.x - 6.0, cf.size.y - 26.0))
			if th != null and tsz >= 14.0:
				M.draw_pixel_thumb(self, th, Rect2(cf.position.x + 2.0, cf.position.y + 2.0, cf.size.x - 4.0, maxf(14.0, cf.size.y - 26.0)))
			M.draw_text(self, f, Vector2(cf.position.x + 2.0, cf.end.y - 14.0), M.fit_text_px(db.get_item_name(iid), cf.size.x - 6.0, 12), HORIZONTAL_ALIGNMENT_CENTER, cf.size.x - 4.0, 12, M.COL_ON_INK if is_sel else M.COL_INK_DEEP)
			M.draw_text(self, f, Vector2(cf.position.x + 2.0, cf.end.y - 2.0), "%d" % int(db.get_item(iid).get("buy_price", 0)), HORIZONTAL_ALIGNMENT_CENTER, cf.size.x - 4.0, 12, M.COL_ON_INK if is_sel else M.COL_ACCENT_TEXT)
		var per_s := (4 if _is_compact else 5) * (2 if _is_compact else 3)
		_pag_rects = M.draw_pagination_bar(self, pag_r, _shop_page, maxi(1, int(ceil(float(pool.size()) / float(per_s)))), _is_compact, _kstate)
		var pill_r := Rect2(px + pad, _cta_rect.position.y + 3.0, _cta_rect.position.x - px - pad - 12.0, _cta_rect.size.y - 6.0)
		var in_stock := false
		var available := wallet.pocket_bells
		if residents != null and residents.manager_only:
			var cabin: Variant = residents.cabin
			in_stock = not cabin.catalog_uid(_selected_shop_id).is_empty()
			rem_ord = cabin.boat_free()
			available += wallet.abd_bells
			M.draw_badge_pill(self, pill_r, "mail", "暂无记录" if pool.is_empty() else ("现货" if in_stock else "明早送达"))
		else:
			M.draw_badge_pill(self, pill_r, "mail", "%d / 5" % rem_ord)
		var sel_p := int(db.get_item(_selected_shop_id).get("buy_price", 0)) if not _selected_shop_id.is_empty() else 0
		var can_ord := (in_stock or rem_ord > 0) and sel_p > 0 and available >= sel_p
		M.draw_icon_keycap(self, _cta_rect, "package", "购买" if in_stock else ("订购" if rem_ord > 0 else "已满"), "coral" if can_ord else "locked", can_ord and _kstate.is_pressed("cta"), can_ord and _kstate.is_hovered("cta"))
