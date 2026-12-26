extends Control
class_name IsleNookStopModal
## MaiValley Rounded Millennium ABD Savings Terminal UI (储蓄终端):
## Single-page pure ABD Savings & Loan Console (7-day check-in streak and Life Marks redemption stripped;
## all Life Marks redemption lives exclusively in the Phone Passbook app):
##   - 3 crisp KPI tiles (随身 G · 账户储蓄 · 房屋尾款 / 月度利率)
##   - Custom numeric deposit/withdraw entry + 4 one-click transfer presets
##   - House loan repayment progress bar & quick repayment actions (zero overlap at 1320x828, 800x500, 540x360).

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

var db: IsleContentDBScript
var wallet: IsleWalletScript
var nook_stop: IsleNookStopScript
var home: IsleHomeScript
var onboarding: IsleOnboardingScript
var clock: IsleClockScript
var island_eval: Variant = null
var thumb_baker: Variant = null
var residents: Variant = null

var is_open: bool = false
var _status_msg: String = ""
var _status_is_err: bool = false
var _status_rect: Rect2 = Rect2()
var _ui_tier: int = M.TIER_DESKTOP
var _is_compact: bool = false

var _panel_rect: Rect2 = Rect2()
var _close_rect: Rect2 = Rect2()
var _amount_edit: LineEdit = null
var _amount_edit_rect: Rect2 = Rect2()
var _custom_dep_rect: Rect2 = Rect2()
var _custom_wd_rect: Rect2 = Rect2()
var _action_btns: Array[Dictionary] = []
var _loan_btns: Array[Dictionary] = []
var _alt_reloc_rect: Rect2 = Rect2()
var _cta_rect: Rect2 = Rect2()
var _body_rect: Rect2 = Rect2()
var _kpi_y: float = 0.0
var _kpi_h: float = 48.0
var _loan_section_y: float = 0.0
var _has_footer_bar: bool = false
var _kstate: M.KeycapState = M.KeycapState.new()


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_build_amount_edit()
	resized.connect(func() -> void:
		if is_open:
			_compute_layout()
			queue_redraw()
	)


func _build_amount_edit() -> void:
	_amount_edit = LineEdit.new()
	_amount_edit.name = "AbdCustomAmountEdit"
	_amount_edit.visible = false
	_amount_edit.max_length = 9
	_amount_edit.placeholder_text = "输入存取金额 G"
	_amount_edit.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_amount_edit.caret_blink = true
	_amount_edit.add_theme_font_override("font", M.get_body_font())
	_amount_edit.add_theme_font_size_override("font_size", 12)
	_amount_edit.add_theme_color_override("font_color", M.COL_INK_DEEP)
	_amount_edit.add_theme_color_override("font_placeholder_color", M.COL_SCREEN_DIM)
	_amount_edit.add_theme_color_override("caret_color", M.COL_INK_DEEP)
	_amount_edit.add_theme_stylebox_override("normal", M.make_pixel_input_style(false, Color("#F6F1E4"), 6, 2))
	_amount_edit.add_theme_stylebox_override("focus", M.make_pixel_input_style(true, Color("#FFFDF7"), 6, 2))
	_amount_edit.text_changed.connect(_on_amount_text_changed)
	_amount_edit.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventKey and (ev as InputEventKey).pressed and not (ev as InputEventKey).echo:
			if (ev as InputEventKey).keycode == KEY_ESCAPE:
				_amount_edit.release_focus()
				close_modal()
				get_viewport().set_input_as_handled()
	)
	add_child(_amount_edit)


func _on_amount_text_changed(raw: String) -> void:
	var digits := ""
	for i in range(raw.length()):
		var ch := raw.substr(i, 1)
		if ch >= "0" and ch <= "9":
			digits += ch
	if digits != raw and _amount_edit != null:
		var prev_caret := _amount_edit.caret_column
		_amount_edit.text = digits
		_amount_edit.caret_column = mini(prev_caret, digits.length())
	queue_redraw()


func _get_custom_amount() -> int:
	if _amount_edit == null:
		return 0
	var s := _amount_edit.text.strip_edges()
	if s.is_empty() or not s.is_valid_int():
		return 0
	return maxi(0, int(s))


func _sync_amount_edit_visibility() -> void:
	if _amount_edit == null:
		return
	var show_ed := is_open and _amount_edit_rect.has_area()
	_amount_edit.visible = show_ed
	if show_ed:
		_amount_edit.position = _amount_edit_rect.position
		_amount_edit.size = _amount_edit_rect.size
	elif _amount_edit.has_focus():
		_amount_edit.release_focus()


func setup(p_db: IsleContentDBScript, p_wallet: IsleWalletScript, p_stop: IsleNookStopScript, p_home: IsleHomeScript, p_onb: IsleOnboardingScript, p_clock: IsleClockScript, p_baker: Variant = null) -> void:
	db = p_db
	wallet = p_wallet
	nook_stop = p_stop
	home = p_home
	onboarding = p_onb
	clock = p_clock
	thumb_baker = p_baker


func open_modal(_initial_tab: String = "abd") -> void:
	is_open = true
	visible = true
	_status_msg = ""
	_status_is_err = false
	if _amount_edit != null:
		_amount_edit.text = ""
	_kstate.reset(self)
	_compute_layout()
	ValleyPocketUiTheme.play_sfx("open", self)
	queue_redraw()


func set_feedback(msg: String, is_err: bool = false) -> void:
	_status_msg = msg
	_status_is_err = is_err
	if not is_err and _amount_edit != null:
		_amount_edit.text = ""
	if is_open:
		_compute_layout()
		queue_redraw()


func close_modal() -> void:
	if not is_open:
		return
	is_open = false
	_sync_amount_edit_visibility()
	_kstate.reset(self)
	IsleMotionScript.animate_modal_close(self, func() -> void:
		closed.emit()
	)


func get_panel_rect() -> Rect2:
	_compute_layout()
	return _panel_rect


func _is_manager_mode() -> bool:
	return residents != null and bool(residents.get("manager_only"))


func _needs_relocation_fee() -> bool:
	if _is_manager_mode():
		return false
	return onboarding != null and not onboarding.relocation_paid


func get_layout_audit() -> Dictionary:
	_compute_layout()
	var vp := Rect2(Vector2.ZERO, size)
	var rects: Array[Rect2] = [_close_rect, _amount_edit_rect, _custom_dep_rect, _custom_wd_rect]
	for ab in _action_btns:
		rects.append(ab["rect"] as Rect2)
	for lb in _loan_btns:
		rects.append(lb["rect"] as Rect2)
	if _alt_reloc_rect.has_area():
		rects.append(_alt_reloc_rect)
	if _cta_rect.has_area():
		rects.append(_cta_rect)
	var overlaps := 0
	var overflows := 0
	if _panel_rect.position.x < -0.5 or _panel_rect.position.y < -0.5 or _panel_rect.end.x > vp.end.x + 0.5 or _panel_rect.end.y > vp.end.y + 0.5:
		overflows += 1
	for i in range(rects.size()):
		var r := rects[i]
		if not r.has_area():
			continue
		if r.position.x < _panel_rect.position.x - 0.5 or r.position.y < _panel_rect.position.y - 0.5 or r.end.x > _panel_rect.end.x + 0.5 or r.end.y > _panel_rect.end.y + 0.5:
			overflows += 1
		for j in range(i + 1, rects.size()):
			if rects[j].has_area() and r.grow(-0.5).intersects(rects[j].grow(-0.5)):
				overlaps += 1
	return {"overlaps": overlaps, "overflows": overflows, "panel_rect": _panel_rect, "body_rect": _body_rect}


func _compute_layout() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	_ui_tier = M.ui_tier(vs)
	_is_compact = (_ui_tier != M.TIER_DESKTOP)
	var is_tiny := (_ui_tier == M.TIER_TINY)
	var pw := minf(vs.x - 16.0, 504.0 if is_tiny else (564.0 if _is_compact else 588.0))
	var ph := minf(vs.y - 16.0, 316.0 if _is_compact else 364.0)
	var px := roundf((vs.x - pw) * 0.5)
	var py := roundf((vs.y - ph) * 0.5)
	_panel_rect = Rect2(px, py, pw, ph)

	var pad := 10.0 if is_tiny else 12.0
	var hdr_h := 24.0
	_close_rect = Rect2(px + pw - pad - 24.0, py + pad, 24.0, hdr_h)

	var needs_reloc := _needs_relocation_fee()
	_has_footer_bar = needs_reloc
	var foot_h := 30.0
	var foot_y := py + ph - pad - foot_h
	_cta_rect = Rect2(px + pw - pad - (154.0 if is_tiny else 174.0), foot_y, 154.0 if is_tiny else 174.0, foot_h) if _has_footer_bar else Rect2()
	_alt_reloc_rect = Rect2(_cta_rect.position.x - (130.0 if is_tiny else 150.0) - 8.0, foot_y, 130.0 if is_tiny else 150.0, foot_h) if needs_reloc else Rect2()

	var body_y := py + pad + hdr_h + 8.0
	if not _status_msg.is_empty():
		_status_rect = Rect2(px + pad, body_y, pw - pad * 2.0, 22.0)
		body_y = _status_rect.end.y + 6.0
	else:
		_status_rect = Rect2()
	var body_end := (foot_y - 6.0) if _has_footer_bar else (py + ph - pad)
	var body_h := maxf(80.0, body_end - body_y)
	_body_rect = Rect2(px + pad, body_y, pw - pad * 2.0, body_h)

	_action_btns.clear()
	_loan_btns.clear()
	_amount_edit_rect = Rect2()
	_custom_dep_rect = Rect2()
	_custom_wd_rect = Rect2()

	var lpad := 10.0 if is_tiny else 14.0
	var ix := _body_rect.position.x + lpad
	var iw := _body_rect.size.x - lpad * 2.0
	_kpi_y = _body_rect.position.y + (8.0 if _is_compact else 12.0)
	_kpi_h = 44.0 if _is_compact else 52.0
	var gap_b := 6.0 if is_tiny else 8.0

	# Row 2: Custom amount input + Deposit / Withdraw buttons
	var cust_y := _kpi_y + _kpi_h + (8.0 if _is_compact else 12.0)
	var cust_h := 26.0 if _is_compact else 30.0
	var cbtn_w := 76.0 if is_tiny else 92.0
	var ed_w := maxf(100.0, iw - cbtn_w * 2.0 - gap_b * 2.0)
	_amount_edit_rect = Rect2(ix, cust_y, ed_w, cust_h)
	_custom_dep_rect = Rect2(ix + ed_w + gap_b, cust_y, cbtn_w, cust_h)
	_custom_wd_rect = Rect2(_custom_dep_rect.end.x + gap_b, cust_y, iw - ed_w - cbtn_w - gap_b * 2.0, cust_h)

	# Row 3: Quick presets (存 1万 / 全存 / 取 1万 / 全取)
	var by := cust_y + cust_h + (6.0 if _is_compact else 10.0)
	var bw := floorf((iw - gap_b * 3.0) / 4.0)
	var bh := 26.0 if _is_compact else 30.0
	var ops := [
		{"id": "dep_10k", "icon": "deposit", "label": "存1万" if is_tiny else "存 1万"},
		{"id": "dep_all", "icon": "deposit", "label": "全存"},
		{"id": "wd_10k", "icon": "withdraw", "label": "取1万" if is_tiny else "取 1万"},
		{"id": "wd_all", "icon": "withdraw", "label": "全取"},
	]
	for i in range(ops.size()):
		var cur_bw := bw if i < ops.size() - 1 else (ix + iw - (ix + float(i) * (bw + gap_b)))
		_action_btns.append({"id": ops[i]["id"], "icon": ops[i]["icon"], "label": ops[i]["label"], "rect": Rect2(ix + float(i) * (bw + gap_b), by, cur_bw, bh)})

	var hl2_y := by + bh + (8.0 if _is_compact else 12.0)
	_loan_section_y = hl2_y + (6.0 if _is_compact else 10.0)
	if not needs_reloc and home != null and home.loan_balance > 0:
		var meter_h := 7.0 if _is_compact else 9.0
		var meter_bot := _loan_section_y + 15.0 + meter_h
		var lby := meter_bot + (6.0 if _is_compact else 10.0)
		var lbh := clampf(_body_rect.end.y - lby - 8.0, 22.0, 28.0)
		var lbw := floorf((iw - gap_b * 2.0) / 3.0)
		var lops := [
			{"id": "pay_10k", "icon": "coin", "label": "还 1万", "amount": 10000},
			{"id": "pay_50k", "icon": "coin", "label": "还 5万", "amount": 50000},
			{"id": "pay_all", "icon": "check", "label": "结清余款", "amount": -1},
		]
		for i in range(lops.size()):
			_loan_btns.append({"id": lops[i]["id"], "icon": lops[i]["icon"], "label": lops[i]["label"], "amount": lops[i]["amount"], "rect": Rect2(ix + float(i) * (lbw + gap_b), lby, lbw, lbh)})
	_sync_amount_edit_visibility()


func _collect_hit_rects() -> Dictionary:
	var hits: Dictionary = {"close": _close_rect}
	if _custom_dep_rect.has_area():
		hits["custom_dep"] = _custom_dep_rect
	if _custom_wd_rect.has_area():
		hits["custom_wd"] = _custom_wd_rect
	for ai in range(_action_btns.size()):
		hits["act_%d" % ai] = _action_btns[ai]["rect"] as Rect2
	for li in range(_loan_btns.size()):
		hits["loan_%d" % li] = _loan_btns[li]["rect"] as Rect2
	if _alt_reloc_rect.has_area():
		hits["alt_reloc"] = _alt_reloc_rect
	if _cta_rect.has_area():
		hits["cta"] = _cta_rect
	return hits


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	_kstate.update(self, event, _collect_hit_rects())
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT:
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
		if _custom_dep_rect.has_area() and _custom_dep_rect.has_point(mp):
			var camt_d := _get_custom_amount()
			if camt_d > 0:
				abd_deposit_requested.emit(camt_d)
			else:
				ValleyPocketUiTheme.play_sfx("deny", self)
				set_feedback("请输入要存入的金额", true)
			accept_event()
			return
		if _custom_wd_rect.has_area() and _custom_wd_rect.has_point(mp):
			var camt_w := _get_custom_amount()
			if camt_w > 0:
				abd_withdraw_requested.emit(camt_w)
			else:
				ValleyPocketUiTheme.play_sfx("deny", self)
				set_feedback("请输入要取出的金额", true)
			accept_event()
			return
		for ab in _action_btns:
			if (ab["rect"] as Rect2).has_point(mp):
				var aid := String(ab["id"])
				if aid == "dep_10k":
					abd_deposit_requested.emit(10000)
				elif aid == "dep_all":
					var max_dep := mini(wallet.pocket_bells, IsleWalletScript.ABD_CAP - wallet.abd_bells) if wallet != null else 0
					if max_dep > 0:
						abd_deposit_requested.emit(max_dep)
					else:
						ValleyPocketUiTheme.play_sfx("deny", self)
						set_feedback("暂无可存入的 G", true)
				elif aid == "wd_10k":
					abd_withdraw_requested.emit(10000)
				elif aid == "wd_all":
					var max_wd := mini(wallet.abd_bells, IsleWalletScript.POCKET_BELLS_CAP - wallet.pocket_bells) if wallet != null else 0
					if max_wd > 0:
						abd_withdraw_requested.emit(max_wd)
					else:
						ValleyPocketUiTheme.play_sfx("deny", self)
						set_feedback("暂无可取出的 G", true)
				accept_event()
				return
		var needs_reloc := _needs_relocation_fee()
		if home != null and home.loan_balance > 0 and not needs_reloc:
			for lb in _loan_btns:
				if (lb["rect"] as Rect2).has_point(mp):
					var amt := int(lb["amount"])
					var is_all := (amt < 0)
					var abd_b := wallet.abd_bells if wallet != null else 0
					var can_l := abd_b > 0 and (is_all or abd_b >= mini(amt, home.loan_balance))
					if not can_l:
						ValleyPocketUiTheme.play_sfx("deny", self)
						accept_event()
						return
					var pay_v := mini(home.loan_balance, abd_b) if is_all else mini(amt, mini(home.loan_balance, abd_b))
					if pay_v > 0:
						pay_loan_requested.emit(pay_v)
					else:
						ValleyPocketUiTheme.play_sfx("deny", self)
					accept_event()
					return
		if needs_reloc and _alt_reloc_rect.has_area() and _alt_reloc_rect.has_point(mp):
			pay_relocation_requested.emit(false)
			accept_event()
			return
		if _cta_rect.has_area() and _cta_rect.has_point(mp):
			if needs_reloc:
				pay_relocation_requested.emit(true)
			accept_event()
			return


func _draw() -> void:
	if not is_open or db == null or wallet == null or nook_stop == null:
		return
	_compute_layout()
	if _action_btns.is_empty():
		return
	var f := M.get_body_font()
	if f == null:
		return

	draw_rect(Rect2(Vector2.ZERO, size), M.COL_BACKDROP, true)
	M.draw_chassis(self, _panel_rect, true, M.COL_PANEL)

	var is_tiny := (_ui_tier == M.TIER_TINY)
	var pad := 10.0 if is_tiny else 12.0
	var px := _panel_rect.position.x
	var py := _panel_rect.position.y

	# Header: Rainbow emblem + "储蓄终端" + Monthly interest pill + Close button
	M.draw_rainbow_emblem(self, Vector2(px + pad, roundf(py + pad + 5.0)), 10.0)
	M.draw_text(self, f, Vector2(px + pad + 30.0, M.text_baseline_y(py + pad, 24.0, 12)), "储蓄终端", HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, M.COL_INK_DEEP, true)
	var rate_str := "月息 0.05%"
	var rp_w := clampf(M.measure_text_px(rate_str, 12) + 34.0, 88.0, 132.0)
	M.draw_badge_pill(self, Rect2(_close_rect.position.x - rp_w - 8.0, py + pad + 1.0, rp_w, 22.0), "bell_bag", rate_str, Color("#EDF6EE"), Color("#A9D2B2"), M.COL_ACCENT_TEXT)
	M.draw_icon_keycap(self, _close_rect, "close", "", "normal", _kstate.is_pressed("close"), _kstate.is_hovered("close"))

	if not _status_msg.is_empty() and _status_rect.has_area():
		var fb_bg := Color("#FBECE9") if _status_is_err else Color("#EDF6EE")
		var fb_bd := Color("#DF9E92") if _status_is_err else Color("#A9D2B2")
		var fb_fg := M.COL_DANGER if _status_is_err else M.COL_ACCENT_TEXT
		M.draw_badge_pill(self, _status_rect, "close" if _status_is_err else "check", M.fit_text_px(_status_msg, _status_rect.size.x - 32.0, 12), fb_bg, fb_bd, fb_fg, false)

	M.draw_lcd_screen(self, _body_rect, false, true)

	var lpad := 10.0 if is_tiny else 14.0
	var ix := _body_rect.position.x + lpad
	var iw := _body_rect.size.x - lpad * 2.0
	var kpi_gap := 6.0 if is_tiny else 10.0
	var kpi_w := floorf((iw - kpi_gap * 2.0) / 3.0)
	M.draw_stat_tile(self, Rect2(ix, _kpi_y, kpi_w, _kpi_h), "coin", "随身 G", IsleWalletScript.format_number(wallet.pocket_bells), M.COL_INK_DEEP, true)
	M.draw_stat_tile(self, Rect2(ix + kpi_w + kpi_gap, _kpi_y, kpi_w, _kpi_h), "bell_bag", "账户储蓄", IsleWalletScript.format_number(wallet.abd_bells), M.COL_ACCENT_TEXT, true)
	var has_loan := home != null and home.loan_balance > 0
	var needs_reloc := _needs_relocation_fee()
	var c3_lbl := "移居费" if needs_reloc else ("房屋尾款" if has_loan else "账户总额")
	var total_g := wallet.pocket_bells + wallet.abd_bells
	var c3_val := ("%s 印记" % IsleWalletScript.format_number(onboarding.relocation_debt_miles)) if needs_reloc else (IsleWalletScript.format_number(home.loan_balance) if has_loan else IsleWalletScript.format_number(total_g))
	var c3_col := M.COL_HOT_SIDE if (needs_reloc or has_loan) else M.COL_INK_DEEP
	M.draw_stat_tile(self, Rect2(ix + (kpi_w + kpi_gap) * 2.0, _kpi_y, iw - (kpi_w + kpi_gap) * 2.0, _kpi_h), "home" if (needs_reloc or has_loan) else "coin", c3_lbl, c3_val, c3_col, true)

	var cust_amt := _get_custom_amount()
	var can_c_dep := cust_amt > 0 and wallet.pocket_bells >= cust_amt
	var can_c_wd := cust_amt > 0 and wallet.abd_bells >= cust_amt
	M.draw_icon_keycap(self, _custom_dep_rect, "deposit", "存入", "mint" if can_c_dep else "normal", _kstate.is_pressed("custom_dep"), _kstate.is_hovered("custom_dep"))
	M.draw_icon_keycap(self, _custom_wd_rect, "withdraw", "取出", "mint" if can_c_wd else "normal", _kstate.is_pressed("custom_wd"), _kstate.is_hovered("custom_wd"))

	for ai in range(_action_btns.size()):
		var ab := _action_btns[ai]
		var ak := "act_%d" % ai
		M.draw_icon_keycap(self, ab["rect"] as Rect2, String(ab["icon"]), String(ab["label"]), "normal", _kstate.is_pressed(ak), _kstate.is_hovered(ak))

	var hl2_y := (_action_btns[0]["rect"] as Rect2).end.y + (8.0 if _is_compact else 12.0)
	M.draw_hairline(self, ix, hl2_y, iw)
	var sec_y := _loan_section_y
	if has_loan and not needs_reloc:
		var orig_loan := maxi(1, int(IsleHomeScript.HOUSE_STAGES[clampi(home.stage, 1, 7)]["loan"]))
		var paid_frac := clampf(1.0 - float(home.loan_balance) / float(orig_loan), 0.0, 1.0)
		var st_nm := String(IsleHomeScript.HOUSE_STAGES[clampi(home.stage, 0, 7)]["name"])
		M.draw_text(self, f, Vector2(ix, sec_y + 11.0), "房屋尾款 · %s" % st_nm, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, M.COL_SCREEN_DIM)
		M.draw_text(self, f, Vector2(ix + iw - 68.0, sec_y + 11.0), "%d%%" % int(roundf(paid_frac * 100.0)), HORIZONTAL_ALIGNMENT_RIGHT, 68.0, 12, M.COL_ACCENT_TEXT)
		M.draw_segmented_meter(self, Rect2(ix, sec_y + 15.0, iw, 7.0 if _is_compact else 9.0), paid_frac, 14)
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
		var msg_r := Rect2(ix, sec_y + 2.0, iw, 28.0)
		M.draw_badge_pill(self, msg_r, "home", "移居费 · 任选一种方式付清")
		var can_bells := (wallet.pocket_bells + wallet.abd_bells) >= onboarding.relocation_debt_bells
		M.draw_icon_keycap(self, _alt_reloc_rect, "coin", "付 %s G" % IsleWalletScript.format_number(onboarding.relocation_debt_bells), "mint" if can_bells else "locked", can_bells and _kstate.is_pressed("alt_reloc"), can_bells and _kstate.is_hovered("alt_reloc"))
		var can_mi := wallet.miles >= onboarding.relocation_debt_miles
		M.draw_icon_keycap(self, _cta_rect, "nook_stamp", "付 %s 印记" % IsleWalletScript.format_number(onboarding.relocation_debt_miles), "coral" if can_mi else "locked", can_mi and _kstate.is_pressed("cta"), can_mi and _kstate.is_hovered("cta"))
	else:
		var ok_r := Rect2(ix, sec_y + 4.0, iw, clampf(_body_rect.end.y - sec_y - 12.0, 24.0, 32.0))
		M.draw_badge_pill(self, ok_r, "check", "账户状态正常 · 月度利息自动寄达信箱", Color("#EDF6EE"), Color("#A9D2B2"), M.COL_ACCENT_TEXT)
