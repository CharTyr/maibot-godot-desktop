extends Control
class_name IsleNookStopModal
## MaiValley Rounded Millennium ABD Savings Terminal UI (储蓄终端):
## Single-page pure ABD Savings & Loan Console (7-day check-in streak and Life Marks redemption stripped;
## all Life Marks redemption lives exclusively in the Phone Passbook app):
##   - 3 crisp KPI tiles (随身 G · 账户储蓄 · 房屋尾款 / 移居费 / 账户总额)
##   - Calm transfer flow: [存入 | 取出] segmented toggle + Millennium pixel slider + synced numeric LineEdit + 1 confirm CTA
##   - House loan repayment progress bar & quick repayment actions (zero overlap at 1320x828, 800x500, 640x320, 540x360, 440x276).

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

var _transfer_mode: String = "deposit" # "deposit" | "withdraw"
var _transfer_amount: int = 0
var _slider_dragging: bool = false
var _slider_drag_origin: int = 0
var _syncing_edit: bool = false

var _panel_rect: Rect2 = Rect2()
var _close_rect: Rect2 = Rect2()
var _mode_track_rect: Rect2 = Rect2()
var _mode_dep_rect: Rect2 = Rect2()
var _mode_wd_rect: Rect2 = Rect2()
var _slider_rect: Rect2 = Rect2()
var _amount_edit: LineEdit = null
var _amount_edit_rect: Rect2 = Rect2()
var _hint_rect: Rect2 = Rect2()
var _confirm_rect: Rect2 = Rect2()
var _loan_btns: Array[Dictionary] = []
var _alt_reloc_rect: Rect2 = Rect2()
var _cta_rect: Rect2 = Rect2()
var _body_rect: Rect2 = Rect2()
var _kpi_y: float = 0.0
var _kpi_h: float = 48.0
var _hl_y: float = 0.0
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
	_amount_edit.placeholder_text = "0 G"
	_amount_edit.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_amount_edit.caret_blink = true
	_amount_edit.add_theme_font_override("font", M.get_body_font())
	_amount_edit.add_theme_font_size_override("font_size", 12)
	_amount_edit.add_theme_color_override("font_color", M.COL_INK_DEEP)
	_amount_edit.add_theme_color_override("font_placeholder_color", M.COL_SCREEN_DIM)
	_amount_edit.add_theme_color_override("caret_color", M.COL_INK_DEEP)
	_amount_edit.add_theme_stylebox_override("normal", M.make_pixel_input_style(false, Color("#F6F1E4"), 6, 2))
	_amount_edit.add_theme_stylebox_override("focus", M.make_pixel_input_style(true, Color("#FFFDF7"), 6, 2))
	_amount_edit.text_changed.connect(_on_amount_text_changed)
	_amount_edit.text_submitted.connect(func(_t: String) -> void: _submit_transfer())
	_amount_edit.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventKey and (ev as InputEventKey).pressed and not (ev as InputEventKey).echo:
			if (ev as InputEventKey).keycode == KEY_ESCAPE:
				_amount_edit.release_focus()
				close_modal()
				get_viewport().set_input_as_handled()
	)
	add_child(_amount_edit)


func _get_max_transfer() -> int:
	if wallet == null:
		return 0
	if _transfer_mode == "withdraw":
		return maxi(0, mini(wallet.abd_bells, IsleWalletScript.POCKET_BELLS_CAP - wallet.pocket_bells))
	return maxi(0, mini(wallet.pocket_bells, IsleWalletScript.ABD_CAP - wallet.abd_bells))


static func _snap_step(max_amt: int) -> int:
	if max_amt <= 20:
		return 1
	if max_amt <= 100:
		return 10
	if max_amt <= 500:
		return 50
	if max_amt <= 2000:
		return 100
	if max_amt <= 10000:
		return 500
	if max_amt <= 50000:
		return 1000
	return 5000


func _slider_rail_bounds() -> Vector2:
	return Vector2(roundf(_slider_rect.position.x + 7.0), roundf(_slider_rect.end.x - 7.0))


func _amount_at_slider_x(px: float) -> int:
	var max_amt := _get_max_transfer()
	if max_amt <= 0:
		return 0
	var bounds := _slider_rail_bounds()
	var span := maxf(1.0, bounds.y - bounds.x)
	var t := clampf((px - bounds.x) / span, 0.0, 1.0)
	if t <= 0.015:
		return 0
	if t >= 0.985:
		return max_amt
	var raw := roundi(t * float(max_amt))
	var step := _snap_step(max_amt)
	var snapped := int(roundf(float(raw) / float(step))) * step
	return clampi(snapped, 0, max_amt)


func _sync_edit_from_amount() -> void:
	if _amount_edit == null:
		return
	var want := "" if _transfer_amount <= 0 else str(_transfer_amount)
	if _amount_edit.text == want:
		return
	_syncing_edit = true
	_amount_edit.text = want
	_amount_edit.caret_column = want.length()
	_syncing_edit = false


func _set_transfer_amount(amt: int, sync_edit: bool = true) -> void:
	var max_amt := _get_max_transfer()
	_transfer_amount = clampi(amt, 0, max_amt)
	if sync_edit:
		_sync_edit_from_amount()


func set_transfer_mode(mode: String) -> void:
	var next_m := "withdraw" if mode == "withdraw" else "deposit"
	if _transfer_mode == next_m:
		return
	_transfer_mode = next_m
	_slider_dragging = false
	_set_transfer_amount(_transfer_amount, true)
	if _amount_edit != null and _amount_edit.has_focus():
		_amount_edit.release_focus()
	ValleyPocketUiTheme.play_sfx("tab", self)
	queue_redraw()


func _on_amount_text_changed(raw: String) -> void:
	if _syncing_edit:
		return
	var digits := ""
	for i in range(raw.length()):
		var ch := raw.substr(i, 1)
		if ch >= "0" and ch <= "9":
			digits += ch
	var max_amt := _get_max_transfer()
	var val := int(digits) if (not digits.is_empty() and digits.is_valid_int()) else 0
	var clamped := clampi(val, 0, max_amt)
	_transfer_amount = clamped
	var want_txt := "" if (digits.is_empty() or (clamped == 0 and max_amt == 0)) else (str(clamped) if val > max_amt else digits)
	if want_txt != raw and _amount_edit != null:
		var prev_caret := _amount_edit.caret_column
		_syncing_edit = true
		_amount_edit.text = want_txt
		_amount_edit.caret_column = mini(prev_caret, want_txt.length())
		_syncing_edit = false
	queue_redraw()


func _get_custom_amount() -> int:
	return clampi(_transfer_amount, 0, _get_max_transfer())


func _submit_transfer() -> void:
	var amt := _get_custom_amount()
	if amt <= 0:
		return
	if _amount_edit != null and _amount_edit.has_focus():
		_amount_edit.release_focus()
	if _transfer_mode == "withdraw":
		abd_withdraw_requested.emit(amt)
	else:
		abd_deposit_requested.emit(amt)


func _sync_amount_edit_visibility() -> void:
	if _amount_edit == null:
		return
	var show_ed := is_open and _amount_edit_rect.has_area()
	_amount_edit.visible = show_ed
	if show_ed:
		_amount_edit.position = _amount_edit_rect.position
		_amount_edit.size = _amount_edit_rect.size
		_amount_edit.editable = _get_max_transfer() > 0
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
	_transfer_mode = "deposit"
	_transfer_amount = 0
	_slider_dragging = false
	_slider_drag_origin = 0
	_sync_edit_from_amount()
	_kstate.reset(self)
	_compute_layout()
	ValleyPocketUiTheme.play_sfx("open", self)
	queue_redraw()


func refresh() -> void:
	if not is_open:
		return
	_set_transfer_amount(_transfer_amount, true)
	_compute_layout()
	queue_redraw()


func set_feedback(msg: String, is_err: bool = false) -> void:
	_status_msg = msg
	_status_is_err = is_err
	if not is_err:
		_slider_dragging = false
		_set_transfer_amount(0, true)
	else:
		_set_transfer_amount(_transfer_amount, true)
	if is_open:
		_compute_layout()
		queue_redraw()


func close_modal() -> void:
	if not is_open:
		return
	is_open = false
	if _slider_dragging:
		_slider_dragging = false
		_set_transfer_amount(_slider_drag_origin, true)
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
	var rects: Array[Rect2] = [_close_rect, _mode_dep_rect, _mode_wd_rect, _slider_rect, _amount_edit_rect, _confirm_rect]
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

	_loan_btns.clear()
	_mode_track_rect = Rect2()
	_mode_dep_rect = Rect2()
	_mode_wd_rect = Rect2()
	_slider_rect = Rect2()
	_amount_edit_rect = Rect2()
	_hint_rect = Rect2()
	_confirm_rect = Rect2()

	var tight_v := (body_h < 168.0)
	var lpad := 10.0 if is_tiny else 14.0
	var ix := _body_rect.position.x + lpad
	var iw := _body_rect.size.x - lpad * 2.0
	_kpi_y = _body_rect.position.y + (6.0 if tight_v else (8.0 if _is_compact else 12.0))
	_kpi_h = 40.0 if tight_v else (44.0 if _is_compact else 52.0)
	var gap_b := 6.0 if is_tiny else 8.0
	var v_gap := 6.0 if tight_v else (8.0 if _is_compact else 12.0)

	# Row 2: [存入 | 取出] segmented toggle + pixel amount slider + synced numeric LineEdit
	var row2_y := _kpi_y + _kpi_h + v_gap
	var row2_h := 24.0 if tight_v else (26.0 if _is_compact else 30.0)
	var seg_w := 120.0 if is_tiny else 136.0
	var ed_w := 82.0 if is_tiny else (96.0 if _is_compact else 108.0)
	_mode_track_rect = Rect2(ix, row2_y, seg_w, row2_h)
	var half_w := floorf((seg_w - 4.0) * 0.5)
	_mode_dep_rect = Rect2(ix + 2.0, row2_y + 1.0, half_w, row2_h - 2.0)
	_mode_wd_rect = Rect2(ix + 2.0 + half_w, row2_y + 1.0, seg_w - 4.0 - half_w, row2_h - 2.0)
	_amount_edit_rect = Rect2(ix + iw - ed_w, row2_y, ed_w, row2_h)
	var sl_x := _mode_track_rect.end.x + gap_b
	var sl_w := maxf(48.0, _amount_edit_rect.position.x - gap_b - sl_x)
	_slider_rect = Rect2(sl_x, row2_y, sl_w, row2_h)

	# Row 3: Live range/balance preview on left + Single clear Confirm CTA on right
	var row3_y := row2_y + row2_h + (5.0 if tight_v else (6.0 if _is_compact else 10.0))
	var row3_h := 24.0 if tight_v else (26.0 if _is_compact else 30.0)
	var cta_w := 156.0 if is_tiny else (184.0 if _is_compact else 204.0)
	_confirm_rect = Rect2(ix + iw - cta_w, row3_y, cta_w, row3_h)
	_hint_rect = Rect2(ix, row3_y, maxf(40.0, _confirm_rect.position.x - gap_b - ix), row3_h)

	_hl_y = row3_y + row3_h + (5.0 if tight_v else (8.0 if _is_compact else 12.0))
	_loan_section_y = _hl_y + (4.0 if tight_v else (6.0 if _is_compact else 10.0))
	if not needs_reloc and home != null and home.loan_balance > 0:
		var meter_h := 7.0 if _is_compact else 9.0
		var meter_bot := _loan_section_y + 15.0 + meter_h
		var lby := meter_bot + (5.0 if tight_v else (6.0 if _is_compact else 10.0))
		var lbh := clampf(_body_rect.end.y - lby - 6.0, 22.0, 28.0)
		var lbw := floorf((iw - gap_b * 2.0) / 3.0)
		var lops := [
			{"id": "pay_10k", "icon": "coin", "label": "还 1万", "amount": 10000},
			{"id": "pay_50k", "icon": "coin", "label": "还 5万", "amount": 50000},
			{"id": "pay_all", "icon": "check", "label": "结清余款", "amount": -1},
		]
		for i in range(lops.size()):
			var cur_lbw := lbw if i < lops.size() - 1 else (ix + iw - (ix + float(i) * (lbw + gap_b)))
			_loan_btns.append({"id": lops[i]["id"], "icon": lops[i]["icon"], "label": lops[i]["label"], "amount": lops[i]["amount"], "rect": Rect2(ix + float(i) * (lbw + gap_b), lby, cur_lbw, lbh)})
	_sync_amount_edit_visibility()


func _collect_hit_rects() -> Dictionary:
	var hits: Dictionary = {"close": _close_rect}
	if _mode_dep_rect.has_area():
		hits["mode_dep"] = _mode_dep_rect
	if _mode_wd_rect.has_area():
		hits["mode_wd"] = _mode_wd_rect
	if _slider_rect.has_area() and _get_max_transfer() > 0:
		hits["slider"] = _slider_rect
	if _confirm_rect.has_area() and _get_custom_amount() > 0:
		hits["confirm"] = _confirm_rect
	var needs_reloc := _needs_relocation_fee()
	var abd_b := wallet.abd_bells if wallet != null else 0
	if home != null and home.loan_balance > 0 and not needs_reloc:
		for li in range(_loan_btns.size()):
			var lb := _loan_btns[li]
			var amt := int(lb["amount"])
			var is_all := (amt < 0)
			if abd_b > 0 and (is_all or abd_b >= mini(amt, home.loan_balance)):
				hits["loan_%d" % li] = lb["rect"] as Rect2
	if needs_reloc and wallet != null and onboarding != null:
		if _alt_reloc_rect.has_area() and (wallet.pocket_bells + wallet.abd_bells) >= onboarding.relocation_debt_bells:
			hits["alt_reloc"] = _alt_reloc_rect
		if _cta_rect.has_area() and wallet.miles >= onboarding.relocation_debt_miles:
			hits["cta"] = _cta_rect
	return hits


func _play_amount_tick(amt: int, volume_offset_db: float = 0.0) -> void:
	var max_v := _get_max_transfer()
	var norm := float(amt) / float(maxi(1, max_v))
	ValleyPocketUiTheme.play_slider_tick(norm, self, amt <= 0 or amt >= max_v, volume_offset_db)


func _handle_slider_drag(event: InputEvent) -> bool:
	if event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		var mb := event as InputEventMouseButton
		if mb.pressed and not mb.canceled and not _slider_dragging:
			if _get_max_transfer() <= 0 or not _slider_rect.has_point(mb.position):
				return false
			_slider_dragging = true
			_slider_drag_origin = _transfer_amount
			if _amount_edit != null and _amount_edit.has_focus():
				_amount_edit.release_focus()
			var next_p := _amount_at_slider_x(mb.position.x)
			if next_p != _transfer_amount:
				_set_transfer_amount(next_p, true)
				_play_amount_tick(next_p)
			else:
				_play_amount_tick(next_p, -3.5)
			queue_redraw()
			return true
		if not _slider_dragging:
			return false
		_slider_dragging = false
		if mb.canceled:
			_set_transfer_amount(_slider_drag_origin, true)
		else:
			var end_amt := _amount_at_slider_x(mb.position.x)
			if end_amt != _transfer_amount:
				_set_transfer_amount(end_amt, true)
				_play_amount_tick(end_amt)
		queue_redraw()
		return true
	if event is InputEventMouseMotion and _slider_dragging:
		var next_amt := _amount_at_slider_x((event as InputEventMouseMotion).position.x)
		if next_amt != _transfer_amount:
			_set_transfer_amount(next_amt, true)
			_play_amount_tick(next_amt)
			queue_redraw()
		return true
	return false


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	if _handle_slider_drag(event):
		_kstate.update(self, event, _collect_hit_rects())
		accept_event()
		return
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_RIGHT:
		ValleyPocketUiTheme.play_sfx("close", self)
		close_modal()
		accept_event()
		return
	var clicked := _kstate.update_click(self, event, _collect_hit_rects())
	if event is InputEventMouseButton and not (event as InputEventMouseButton).canceled:
		var mb := event as InputEventMouseButton
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		var mp := mb.position
		if mb.pressed and not _panel_rect.has_point(mp):
			ValleyPocketUiTheme.play_sfx("close", self)
			close_modal()
			accept_event()
			return
		if not clicked:
			accept_event()
			return
		if _close_rect.has_point(mp):
			ValleyPocketUiTheme.play_sfx("close", self)
			close_modal()
			accept_event()
			return
		if _mode_dep_rect.has_area() and _mode_dep_rect.has_point(mp):
			set_transfer_mode("deposit")
			accept_event()
			return
		if _mode_wd_rect.has_area() and _mode_wd_rect.has_point(mp):
			set_transfer_mode("withdraw")
			accept_event()
			return
		if _confirm_rect.has_area() and _confirm_rect.has_point(mp):
			if _get_custom_amount() > 0:
				_submit_transfer()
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


func _draw_mode_toggle(f: Font) -> void:
	M._draw_round_box(self, _mode_track_rect, Color("#E7E0CE"), M.COL_RULE, 1, 8)
	var modes := [
		{"id": "deposit", "key": "mode_dep", "icon": "deposit", "label": "存入", "rect": _mode_dep_rect},
		{"id": "withdraw", "key": "mode_wd", "icon": "withdraw", "label": "取出", "rect": _mode_wd_rect},
	]
	for md in modes:
		var mid := String(md["id"])
		var mkey := String(md["key"])
		var mr := md["rect"] as Rect2
		var active := (_transfer_mode == mid)
		if active:
			M.draw_icon_keycap(self, mr, String(md["icon"]), String(md["label"]), "mint", _kstate.is_pressed(mkey), _kstate.is_hovered(mkey))
		else:
			var hov := _kstate.is_hovered(mkey)
			var prs := _kstate.is_pressed(mkey)
			if hov or prs:
				M._draw_round_box(self, mr.grow(-1.0), Color("#F2ECE0") if hov else Color("#DDD5C3"), Color(0, 0, 0, 0), 0, 6)
			var ic := M.get_duotone_icon(String(md["icon"]), 12, not hov)
			var lbl := String(md["label"])
			var tw := M.measure_text_px(lbl, 12)
			var ic_gap := 16.0 if ic != null else 0.0
			var sx := roundf(mr.position.x + (mr.size.x - (ic_gap + tw)) * 0.5)
			var y_off := 1.0 if prs else 0.0
			if ic != null:
				draw_texture(ic, Vector2(sx, roundf(mr.position.y + (mr.size.y - 12.0) * 0.5 + y_off)))
				sx += ic_gap
			M.draw_text(self, f, Vector2(sx, M.text_baseline_y(mr.position.y + y_off, mr.size.y, 12)), lbl, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, M.COL_INK_DEEP if hov else M.COL_SCREEN_DIM)


func _draw_amount_slider() -> void:
	var max_amt := _get_max_transfer()
	var locked := (max_amt <= 0)
	var amt := _get_custom_amount()
	var frac := 0.0 if locked else clampf(float(amt) / float(max_amt), 0.0, 1.0)
	var mid := roundf(_slider_rect.get_center().y)
	var bounds := _slider_rail_bounds()
	var rail := Rect2(bounds.x, mid - 2.0, bounds.y - bounds.x, 4.0)
	M._draw_round_box(self, rail.grow(1.0), M.COL_METER_TRACK, M.COL_RULE, 1, 2)
	var knob_x := roundf(lerpf(bounds.x, bounds.y, frac))
	if not locked and knob_x > rail.position.x:
		draw_rect(Rect2(rail.position, Vector2(knob_x - rail.position.x, rail.size.y)), M.COL_METER)
	for ti in range(5):
		var tx := roundf(lerpf(bounds.x, bounds.y, float(ti) * 0.25))
		if absf(tx - knob_x) > 6.0:
			var filled := (not locked) and (tx < knob_x)
			draw_rect(Rect2(tx - 1.0, mid - 5.0, 2.0, 10.0), M.COL_METER if filled else M.COL_LO)
	var knob_h := minf(_slider_rect.size.y - 4.0, 20.0)
	var knob := Rect2(knob_x - 7.0, roundf(mid - knob_h * 0.5), 14.0, knob_h)
	var knob_tone := "locked" if locked else ("mint" if amt > 0 else "normal")
	var knob_hovered := (not locked) and (not _slider_dragging) and _kstate.is_hovered("slider")
	M.draw_keycap(self, knob, knob_tone, (not locked) and _slider_dragging, knob_hovered)


func _draw() -> void:
	if not is_open or db == null or wallet == null or nook_stop == null:
		return
	_compute_layout()
	if not _confirm_rect.has_area():
		return
	var f := M.get_body_font()
	if f == null:
		return

	_set_transfer_amount(_transfer_amount, true)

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

	# Row 2: Segmented mode toggle + Amount slider (+ LineEdit child right next to slider)
	_draw_mode_toggle(f)
	_draw_amount_slider()

	# Row 3: Live preview hint on left + Confirm CTA on right
	var max_amt := _get_max_transfer()
	var amt := _get_custom_amount()
	var is_wd := (_transfer_mode == "withdraw")
	var hint_s := ""
	var hint_col := M.COL_SCREEN_DIM
	if max_amt <= 0:
		if is_wd:
			hint_s = "随身钱包已满" if wallet.abd_bells > 0 else "账户暂无可取 G"
		else:
			hint_s = "储蓄账户已满" if wallet.pocket_bells > 0 else "随身暂无可存 G"
	elif amt <= 0:
		hint_s = ("可取上限 %s G" if is_wd else "可存上限 %s G") % IsleWalletScript.format_number(max_amt)
	elif amt == max_amt:
		hint_s = ("全部取出 · %s G" if is_wd else "全部存入 · %s G") % IsleWalletScript.format_number(max_amt)
		hint_col = M.COL_ACCENT_TEXT
	else:
		hint_s = ("取出后随身 %s G" % IsleWalletScript.format_number(wallet.pocket_bells + amt)) if is_wd else ("存入后余额 %s G" % IsleWalletScript.format_number(wallet.abd_bells + amt))
	M.draw_text(self, f, Vector2(_hint_rect.position.x, M.text_baseline_y(_hint_rect.position.y, _hint_rect.size.y, 12)), M.fit_text_px(hint_s, _hint_rect.size.x, 12), HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, hint_col)

	var can_confirm := amt > 0
	var verb := "取出" if is_wd else "存入"
	var confirm_lbl := "%s %s G" % [verb, IsleWalletScript.format_number(amt)]
	var confirm_ic := "withdraw" if is_wd else "deposit"
	M.draw_icon_keycap(self, _confirm_rect, confirm_ic, confirm_lbl, "coral" if can_confirm else "locked", can_confirm and _kstate.is_pressed("confirm"), can_confirm and _kstate.is_hovered("confirm"))

	M.draw_hairline(self, ix, _hl_y, iw)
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
			var lamt := int(lb["amount"])
			var is_all := (lamt < 0)
			var can_l := wallet.abd_bells > 0 and (is_all or wallet.abd_bells >= mini(lamt, home.loan_balance))
			var lbl_b := String(lb["label"])
			if is_all and wallet.abd_bells < home.loan_balance:
				lbl_b = "全部偿还"
			var tone_b := ("coral" if is_all else "normal") if can_l else "locked"
			var lk := "loan_%d" % li
			M.draw_icon_keycap(self, lb["rect"] as Rect2, String(lb["icon"]), lbl_b, tone_b, can_l and _kstate.is_pressed(lk), can_l and _kstate.is_hovered(lk))
	elif needs_reloc:
		var msg_h := clampf(_body_rect.end.y - sec_y - 6.0, 22.0, 28.0)
		var msg_r := Rect2(ix, sec_y + 2.0, iw, msg_h)
		M.draw_badge_pill(self, msg_r, "home", "移居费 · 任选一种方式付清")
		var can_bells := (wallet.pocket_bells + wallet.abd_bells) >= onboarding.relocation_debt_bells
		M.draw_icon_keycap(self, _alt_reloc_rect, "coin", "付 %s G" % IsleWalletScript.format_number(onboarding.relocation_debt_bells), "mint" if can_bells else "locked", can_bells and _kstate.is_pressed("alt_reloc"), can_bells and _kstate.is_hovered("alt_reloc"))
		var can_mi := wallet.miles >= onboarding.relocation_debt_miles
		M.draw_icon_keycap(self, _cta_rect, "nook_stamp", "付 %s 印记" % IsleWalletScript.format_number(onboarding.relocation_debt_miles), "coral" if can_mi else "locked", can_mi and _kstate.is_pressed("cta"), can_mi and _kstate.is_hovered("cta"))
	else:
		var ok_r := Rect2(ix, sec_y + 4.0, iw, clampf(_body_rect.end.y - sec_y - 12.0, 24.0, 32.0))
		M.draw_badge_pill(self, ok_r, "check", "账户状态正常 · 月度利息自动寄达信箱", Color("#EDF6EE"), Color("#A9D2B2"), M.COL_ACCENT_TEXT)
