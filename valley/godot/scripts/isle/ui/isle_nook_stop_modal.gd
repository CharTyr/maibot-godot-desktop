extends Control
class_name IsleNookStopModal
## MaiValley Rounded Millennium Service Terminal UI (服务终端).
## Pure 2-tab Terminal (legacy pure-UI "网购" shopping tab removed; physical & catalog purchasing lives in Management Cabin):
##   - Tab 1 "abd" (储蓄): Single-line check-in streak + 7 LEDs + 3 KPI tiles + deposit/withdraw keys + loan progress (zero overlap!).
##   - Tab 2 "miles" (兑换): Miles privilege/DIY/ticket redemption cards w/ duotone icon medallions & guarded CTA.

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
]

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
var _tab: String = "abd"
var _miles_page: int = 0
var _selected_offer_id: String = "pocket_30"
var _status_msg: String = ""
var _status_is_err: bool = false
var _status_rect: Rect2 = Rect2()
var _ui_tier: int = M.TIER_DESKTOP
var _is_compact: bool = false

var _panel_rect: Rect2 = Rect2()
var _close_rect: Rect2 = Rect2()
var _tab_rects: Array[Rect2] = []
var _checkin_rect: Rect2 = Rect2()
var _amount_edit: LineEdit = null
var _amount_edit_rect: Rect2 = Rect2()
var _custom_dep_rect: Rect2 = Rect2()
var _custom_wd_rect: Rect2 = Rect2()
var _action_btns: Array[Dictionary] = []
var _loan_btns: Array[Dictionary] = []
var _card_rects: Array[Dictionary] = []
var _pag_rects: Dictionary = {}
var _alt_reloc_rect: Rect2 = Rect2()
var _cta_rect: Rect2 = Rect2()
var _body_rect: Rect2 = Rect2()
var _loan_section_y: float = 0.0
var _has_footer_bar: bool = true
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
	_amount_edit.placeholder_text = "自定义金额 G"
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
	var show_ed := is_open and _tab == "abd" and _amount_edit_rect.has_area()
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


func open_modal(initial_tab: String = "abd") -> void:
	_tab = "miles" if initial_tab == "miles" else "abd"
	is_open = true
	visible = true
	_miles_page = 0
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


func _visible_miles_offers() -> Array[Dictionary]:
	var designer_ok := (island_eval != null and bool(island_eval.get("island_designer_unlocked")))
	var is_lake := (residents != null and residents.get("cabin") != null and bool(residents.cabin.get("is_lake")))
	var out: Array[Dictionary] = []
	for o in IsleNookStopScript.MILES_CATALOG:
		if bool(o.get("requires_designer", false)) and not designer_ok:
			continue
		if is_lake and String(o.get("id", "")) == "wetsuit_leaf":
			continue
		out.append(o)
	return out


func _offer_icon(offer: Dictionary) -> String:
	var oid := String(offer.get("id", ""))
	if "pocket" in oid:
		return "bag"
	if "tool" in oid:
		return "tool_ring"
	if "ticket" in oid or "tour" in oid:
		return "ticket"
	if "path" in oid or "cliff" in oid or "water" in oid or "permit" in oid:
		return "hardhat"
	if "diy" in oid or "recipe" in oid:
		return "diy_card"
	return "nook_stamp"


func _compute_layout() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	_ui_tier = M.ui_tier(vs)
	_is_compact = (_ui_tier != M.TIER_DESKTOP)
	var is_tiny := (_ui_tier == M.TIER_TINY)
	var pw := minf(vs.x - 16.0, 516.0 if is_tiny else (588.0 if _is_compact else 612.0))
	var ph := minf(vs.y - 16.0, 344.0 if _is_compact else 418.0)
	var px := roundf((vs.x - pw) * 0.5)
	var py := roundf((vs.y - ph) * 0.5)
	_panel_rect = Rect2(px, py, pw, ph)

	var pad := 10.0 if is_tiny else 12.0
	var hdr_h := 24.0
	_close_rect = Rect2(px + pw - pad - 24.0, py + pad, 24.0, hdr_h)

	_tab_rects.clear()
	var tx := px + pad
	var ty := py + pad + hdr_h + 6.0
	var tw := 78.0 if is_tiny else 92.0
	var th := 24.0
	for _i in range(TABS.size()):
		_tab_rects.append(Rect2(tx, ty, tw, th))
		tx += tw + 6.0

	var needs_reloc := _needs_relocation_fee()
	_has_footer_bar = (_tab != "abd") or needs_reloc
	var foot_h := 30.0
	var foot_y := py + ph - pad - foot_h
	_cta_rect = Rect2(px + pw - pad - (154.0 if is_tiny else 174.0), foot_y, 154.0 if is_tiny else 174.0, foot_h) if _has_footer_bar else Rect2()
	_alt_reloc_rect = Rect2(_cta_rect.position.x - (130.0 if is_tiny else 150.0) - 8.0, foot_y, 130.0 if is_tiny else 150.0, foot_h) if (_tab == "abd" and needs_reloc) else Rect2()

	var body_y := ty + th + 6.0
	if not _status_msg.is_empty():
		_status_rect = Rect2(px + pad, body_y, pw - pad * 2.0, 22.0)
		body_y = _status_rect.end.y + 5.0
	else:
		_status_rect = Rect2()
	var body_end := (foot_y - 6.0) if _has_footer_bar else (py + ph - pad)
	var body_h := maxf(80.0, body_end - body_y)
	_body_rect = Rect2(px + pad, body_y, pw - pad * 2.0, body_h)

	_action_btns.clear()
	_loan_btns.clear()
	_card_rects.clear()
	_checkin_rect = Rect2()
	_amount_edit_rect = Rect2()
	_custom_dep_rect = Rect2()
	_custom_wd_rect = Rect2()

	var pag_reserve := 26.0
	if _tab == "abd":
		var lpad := 10.0 if is_tiny else 14.0
		var ix := _body_rect.position.x + lpad
		var iw := _body_rect.size.x - lpad * 2.0
		var z1_y := _body_rect.position.y + (6.0 if _is_compact else 10.0)
		var chk_w := 82.0 if is_tiny else 96.0
		var chk_h := 24.0
		_checkin_rect = Rect2(ix + iw - chk_w, z1_y, chk_w, chk_h)

		var hl1_y := _checkin_rect.end.y + (5.0 if _is_compact else 9.0)
		var kpi_y := hl1_y + (5.0 if _is_compact else 9.0)
		var kpi_h := 40.0 if _is_compact else 48.0
		var gap_b := 6.0 if is_tiny else 8.0

		# Row 3: Custom amount input + Deposit / Withdraw buttons
		var cust_y := kpi_y + kpi_h + (6.0 if _is_compact else 10.0)
		var cust_h := 24.0 if _is_compact else 28.0
		var cbtn_w := 76.0 if is_tiny else 92.0
		var ed_w := maxf(100.0, iw - cbtn_w * 2.0 - gap_b * 2.0)
		_amount_edit_rect = Rect2(ix, cust_y, ed_w, cust_h)
		_custom_dep_rect = Rect2(ix + ed_w + gap_b, cust_y, cbtn_w, cust_h)
		_custom_wd_rect = Rect2(_custom_dep_rect.end.x + gap_b, cust_y, iw - ed_w - cbtn_w - gap_b * 2.0, cust_h)

		# Row 4: Quick presets (1万 / 全存 / 取1万 / 全取)
		var by := cust_y + cust_h + (5.0 if _is_compact else 8.0)
		var bw := floorf((iw - gap_b * 3.0) / 4.0)
		var bh := 24.0 if _is_compact else 28.0
		var ops := [
			{"id": "dep_10k", "icon": "deposit", "label": "存1万" if is_tiny else "存 1万"},
			{"id": "dep_all", "icon": "deposit", "label": "全存"},
			{"id": "wd_10k", "icon": "withdraw", "label": "取1万" if is_tiny else "取 1万"},
			{"id": "wd_all", "icon": "withdraw", "label": "全取"},
		]
		for i in range(ops.size()):
			var cur_bw := bw if i < ops.size() - 1 else (ix + iw - (ix + float(i) * (bw + gap_b)))
			_action_btns.append({"id": ops[i]["id"], "icon": ops[i]["icon"], "label": ops[i]["label"], "rect": Rect2(ix + float(i) * (bw + gap_b), by, cur_bw, bh)})

		var hl2_y := by + bh + (6.0 if _is_compact else 10.0)
		_loan_section_y = hl2_y + (5.0 if _is_compact else 9.0)
		if not needs_reloc:
			# Derive loan button Y directly below the meter bottom — ZERO overlap at every resolution!
			var meter_h := 7.0 if _is_compact else 9.0
			var meter_bot := _loan_section_y + 15.0 + meter_h
			var lby := meter_bot + (6.0 if _is_compact else 9.0)
			var lbh := clampf(_body_rect.end.y - lby - 6.0, 22.0, 28.0)
			var lbw := floorf((iw - gap_b * 2.0) / 3.0)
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
		var total_p := maxi(1, int(ceil(float(maxi(1, vis_offers.size())) / float(per_p))))
		_miles_page = clampi(_miles_page, 0, total_p - 1)
		var lpad := 10.0
		var gap := 6.0 if _is_compact else 8.0
		var cw := floorf((_body_rect.size.x - lpad * 2.0 - gap) / float(cols))
		var ch := floorf((body_h - lpad * 2.0 - (pag_reserve if total_p > 1 else 0.0) - gap * float(rows_n - 1)) / float(rows_n))
		var s0 := _miles_page * per_p
		for k in range(mini(per_p, maxi(0, vis_offers.size() - s0))):
			var r_i := k / cols
			var c_i := k % cols
			var o := vis_offers[s0 + k]
			_card_rects.append({"id": String(o["id"]), "offer": o, "rect": Rect2(_body_rect.position.x + lpad + float(c_i) * (cw + gap), body_y + lpad + float(r_i) * (ch + gap), cw, ch)})
	_sync_visible_selection()
	_sync_amount_edit_visibility()


func _sync_visible_selection() -> void:
	if _tab == "miles" and not _card_rects.is_empty():
		var vis := false
		for cd in _card_rects:
			if String(cd["id"]) == _selected_offer_id:
				vis = true
				break
		if not vis:
			_selected_offer_id = String(_card_rects[0]["id"])


func _can_redeem_selected() -> bool:
	if nook_stop == null or wallet == null or _selected_offer_id.is_empty():
		return false
	if nook_stop.redeemed_once.has(_selected_offer_id):
		return false
	for o in _visible_miles_offers():
		if String(o["id"]) == _selected_offer_id:
			return int(o["cost"]) > 0 and wallet.miles >= int(o["cost"])
	return false


func _collect_hit_rects() -> Dictionary:
	var hits: Dictionary = {"close": _close_rect}
	for ti in range(_tab_rects.size()):
		hits["tab_%d" % ti] = _tab_rects[ti]
	if _tab == "abd":
		if _checkin_rect.has_area():
			hits["checkin"] = _checkin_rect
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
		if _tab != "miles" or _can_redeem_selected():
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
				_miles_page -= 1
				ValleyPocketUiTheme.play_sfx("tab", self)
				_compute_layout()
				queue_redraw()
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			if _tab == "miles":
				var prev_p := _miles_page
				_miles_page += 1
				_compute_layout()
				if _miles_page != prev_p:
					ValleyPocketUiTheme.play_sfx("tab", self)
				queue_redraw()
			accept_event()
			return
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
		for ti in range(_tab_rects.size()):
			if _tab_rects[ti].has_point(mp):
				var next_t := String(TABS[ti]["id"])
				if next_t != _tab:
					_tab = next_t
					_status_msg = ""
					_status_is_err = false
					ValleyPocketUiTheme.play_sfx("tab", self)
					_compute_layout()
					queue_redraw()
				accept_event()
				return
		var pr: Rect2 = _pag_rects.get("prev_rect", Rect2()) as Rect2
		var nr: Rect2 = _pag_rects.get("next_rect", Rect2()) as Rect2
		if pr.has_area() and pr.has_point(mp) and _tab == "miles" and _miles_page > 0:
			_miles_page -= 1
			ValleyPocketUiTheme.play_sfx("tab", self)
			_compute_layout()
			queue_redraw()
			accept_event()
			return
		if nr.has_area() and nr.has_point(mp) and _tab == "miles":
			var prev_p2 := _miles_page
			_miles_page += 1
			_compute_layout()
			if _miles_page != prev_p2:
				ValleyPocketUiTheme.play_sfx("tab", self)
			queue_redraw()
			accept_event()
			return
		if _tab == "abd":
			if _checkin_rect.has_point(mp):
				daily_checkin_requested.emit()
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
						abd_deposit_requested.emit(max_dep)
					elif aid == "wd_10k":
						abd_withdraw_requested.emit(10000)
					elif aid == "wd_all":
						var max_wd := mini(wallet.abd_bells, IsleWalletScript.POCKET_BELLS_CAP - wallet.pocket_bells) if wallet != null else 0
						abd_withdraw_requested.emit(max_wd)
					accept_event()
					return
			var needs_reloc := _needs_relocation_fee()
			if home != null and home.loan_balance > 0 and not needs_reloc:
				for lb in _loan_btns:
					if (lb["rect"] as Rect2).has_point(mp):
						var amt := int(lb["amount"])
						var pay_v := mini(home.loan_balance, wallet.abd_bells if wallet != null else 0) if amt < 0 else mini(amt, mini(home.loan_balance, wallet.abd_bells if wallet != null else 0))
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
		elif _tab == "miles":
			for cd in _card_rects:
				if (cd["rect"] as Rect2).has_point(mp):
					_selected_offer_id = String(cd["id"])
					ValleyPocketUiTheme.play_sfx("tab", self)
					queue_redraw()
					accept_event()
					return
			if _cta_rect.has_area() and _cta_rect.has_point(mp) and not _selected_offer_id.is_empty():
				_sync_visible_selection()
				if not _can_redeem_selected():
					ValleyPocketUiTheme.play_sfx("deny", self)
				else:
					ValleyPocketUiTheme.play_sfx("confirm", self)
					redeem_miles_requested.emit(_selected_offer_id)
				accept_event()
				return


func _draw() -> void:
	if not is_open or db == null or wallet == null or nook_stop == null:
		return
	_compute_layout()
	var f := M.get_body_font()
	if f == null:
		return

	draw_rect(Rect2(Vector2.ZERO, size), M.COL_BACKDROP, true)
	M.draw_chassis(self, _panel_rect, true, M.COL_PANEL)

	var is_tiny := (_ui_tier == M.TIER_TINY)
	var pad := 10.0 if is_tiny else 12.0
	var px := _panel_rect.position.x
	var py := _panel_rect.position.y

	# Header
	M.draw_rainbow_emblem(self, Vector2(px + pad, roundf(py + pad + 5.0)), 10.0)
	M.draw_text(self, f, Vector2(px + pad + 30.0, M.text_baseline_y(py + pad, 24.0, 12)), "服务终端", HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, M.COL_INK_DEEP, true)
	var m_str := "%s 里" % IsleWalletScript.format_number(wallet.miles)
	var mp_w := clampf(M.measure_text_px(m_str, 12) + 46.0, 86.0, 148.0)
	M.draw_badge_pill(self, Rect2(_close_rect.position.x - mp_w - 8.0, py + pad + 1.0, mp_w, 22.0), "nook_stamp", m_str, Color("#EDF6EE"), Color("#A9D2B2"), M.COL_ACCENT_TEXT)
	M.draw_icon_keycap(self, _close_rect, "close", "", "normal", _kstate.is_pressed("close"), _kstate.is_hovered("close"))

	for ti in range(TABS.size()):
		var active := (String(TABS[ti]["id"]) == _tab)
		var lbl := String(TABS[ti]["short"]) if is_tiny else String(TABS[ti]["label"])
		var tk := "tab_%d" % ti
		M.draw_icon_keycap(self, _tab_rects[ti], String(TABS[ti]["icon"]), lbl, "mint" if active else "normal", _kstate.is_pressed(tk), _kstate.is_hovered(tk))

	if not _status_msg.is_empty() and _status_rect.has_area():
		var fb_bg := Color("#FBECE9") if _status_is_err else Color("#EDF6EE")
		var fb_bd := Color("#DF9E92") if _status_is_err else Color("#A9D2B2")
		var fb_fg := M.COL_DANGER if _status_is_err else M.COL_ACCENT_TEXT
		M.draw_badge_pill(self, _status_rect, "close" if _status_is_err else "check", M.fit_text_px(_status_msg, _status_rect.size.x - 32.0, 12), fb_bg, fb_bd, fb_fg, false)

	M.draw_lcd_screen(self, _body_rect, false, true)
	var pag_h := 22.0
	var pag_r := Rect2(_body_rect.position.x + 10.0, _body_rect.end.y - pag_h - 5.0, _body_rect.size.x - 20.0, pag_h)
	_pag_rects = {}

	if _tab == "abd":
		var lpad := 10.0 if is_tiny else 14.0
		var ix := _body_rect.position.x + lpad
		var iw := _body_rect.size.x - lpad * 2.0
		var z1_y := _checkin_rect.position.y
		var cur_dk := clock.get_current_day_key() if clock != null else 0
		var can_chk := cur_dk > nook_stop.last_login_day_key

		var ic_st := M.get_duotone_icon("nook_stamp", 12, false)
		if ic_st != null:
			draw_texture(ic_st, Vector2(ix, z1_y + 6.0))
		M.draw_text(self, f, Vector2(ix + 16.0, M.text_baseline_y(z1_y, _checkin_rect.size.y, 12)), "连签 %d 天" % nook_stop.login_streak, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, M.COL_SCREEN_INK)
		var led_x0 := ix + (84.0 if is_tiny else 92.0)
		for di in range(7):
			M.draw_led(self, Vector2(led_x0 + float(di) * (12.0 if is_tiny else 14.0), z1_y + 8.0), di < mini(nook_stop.login_streak, 7))
		M.draw_icon_keycap(self, _checkin_rect, "check", "签到" if can_chk else "已签", "mint" if can_chk else "locked", can_chk and _kstate.is_pressed("checkin"), can_chk and _kstate.is_hovered("checkin"))

		var hl1_y := _checkin_rect.end.y + (5.0 if _is_compact else 9.0)
		M.draw_hairline(self, ix, hl1_y, iw)

		var kpi_y := hl1_y + (5.0 if _is_compact else 9.0)
		var kpi_h := 40.0 if _is_compact else 48.0
		var kpi_gap := 6.0 if is_tiny else 10.0
		var kpi_w := floorf((iw - kpi_gap * 2.0) / 3.0)
		M.draw_stat_tile(self, Rect2(ix, kpi_y, kpi_w, kpi_h), "coin", "随身 G", IsleWalletScript.format_number(wallet.pocket_bells), M.COL_INK_DEEP, true)
		M.draw_stat_tile(self, Rect2(ix + kpi_w + kpi_gap, kpi_y, kpi_w, kpi_h), "bell_bag", "账户储蓄", IsleWalletScript.format_number(wallet.abd_bells), M.COL_ACCENT_TEXT, true)
		var has_loan := home != null and home.loan_balance > 0
		var needs_reloc := _needs_relocation_fee()
		var c3_lbl := "移居费" if needs_reloc else ("房屋尾款" if has_loan else "日利率")
		var c3_val := ("%s 里" % IsleWalletScript.format_number(onboarding.relocation_debt_miles)) if needs_reloc else (IsleWalletScript.format_number(home.loan_balance) if has_loan else "0.05%")
		var c3_col := M.COL_HOT_SIDE if (needs_reloc or has_loan) else M.COL_ACCENT_TEXT
		M.draw_stat_tile(self, Rect2(ix + (kpi_w + kpi_gap) * 2.0, kpi_y, iw - (kpi_w + kpi_gap) * 2.0, kpi_h), "home", c3_lbl, c3_val, c3_col, true)

		var cust_amt := _get_custom_amount()
		var can_c_dep := cust_amt > 0 and wallet.pocket_bells >= cust_amt
		var can_c_wd := cust_amt > 0 and wallet.abd_bells >= cust_amt
		M.draw_icon_keycap(self, _custom_dep_rect, "deposit", "存入", "mint" if can_c_dep else "normal", _kstate.is_pressed("custom_dep"), _kstate.is_hovered("custom_dep"))
		M.draw_icon_keycap(self, _custom_wd_rect, "withdraw", "取出", "mint" if can_c_wd else "normal", _kstate.is_pressed("custom_wd"), _kstate.is_hovered("custom_wd"))

		for ai in range(_action_btns.size()):
			var ab := _action_btns[ai]
			var ak := "act_%d" % ai
			M.draw_icon_keycap(self, ab["rect"] as Rect2, String(ab["icon"]), String(ab["label"]), "normal", _kstate.is_pressed(ak), _kstate.is_hovered(ak))

		var hl2_y := (_action_btns[0]["rect"] as Rect2).end.y + (6.0 if _is_compact else 10.0)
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
			M.draw_badge_pill(self, msg_r, "home", "5,000 里 / 49,800 G")
			var can_bells := (wallet.pocket_bells + wallet.abd_bells) >= onboarding.relocation_debt_bells
			M.draw_icon_keycap(self, _alt_reloc_rect, "coin", "%s G" % IsleWalletScript.format_number(onboarding.relocation_debt_bells), "mint" if can_bells else "locked", can_bells and _kstate.is_pressed("alt_reloc"), can_bells and _kstate.is_hovered("alt_reloc"))
			var can_mi := wallet.miles >= onboarding.relocation_debt_miles
			M.draw_icon_keycap(self, _cta_rect, "nook_stamp", "5,000 里", "coral" if can_mi else "locked", can_mi and _kstate.is_pressed("cta"), can_mi and _kstate.is_hovered("cta"))
		else:
			var ok_r := Rect2(ix, sec_y + 6.0, iw, 30.0)
			M.draw_badge_pill(self, ok_r, "check", "账户状态良好 · 每日登录领里程", Color("#EDF6EE"), Color("#A9D2B2"), M.COL_ACCENT_TEXT)

	elif _tab == "miles":
		var vis_offers_d := _visible_miles_offers()
		var sel_cost := 0
		var sel_done := false
		var sel_name := ""
		for o in vis_offers_d:
			if String(o["id"]) == _selected_offer_id:
				sel_cost = int(o["cost"])
				sel_done = nook_stop.redeemed_once.has(_selected_offer_id)
				sel_name = String(o["name"])
				break
		for ci in range(_card_rects.size()):
			var cd := _card_rects[ci]
			var r := cd["rect"] as Rect2
			var o := cd["offer"] as Dictionary
			var oid := String(o["id"])
			var is_sel := (oid == _selected_offer_id)
			var done := nook_stop.redeemed_once.has(oid)
			var ck := "card_%d" % ci
			var cf := M.draw_keycap(self, r, "mint" if is_sel else ("locked" if done else "normal"), _kstate.is_pressed(ck), _kstate.is_hovered(ck))
			if is_sel:
				M.draw_focus_brackets(self, r, 0.0, M.COL_HOT)
			var ic_m := M.get_duotone_icon(_offer_icon(o), 12, done)
			var tx_c := cf.position.x + 8.0
			if ic_m != null:
				draw_texture(ic_m, Vector2(tx_c, roundf(cf.position.y + (cf.size.y - 12.0) * 0.5)))
				tx_c += 16.0
			var ty_c := M.text_baseline_y(cf.position.y, cf.size.y, 12)
			var cost_s := "已兑换" if done else ("%s 里" % IsleWalletScript.format_number(int(o["cost"])))
			var cw_s := M.measure_text_px(cost_s, 12) + 8.0
			M.draw_text(self, f, Vector2(tx_c, ty_c), M.fit_text_px(String(o["name"]), maxf(32.0, cf.end.x - cw_s - tx_c - 6.0), 12), HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, M.COL_SCREEN_DIM if done else (M.COL_ON_INK if is_sel else M.COL_INK_DEEP))
			M.draw_text(self, f, Vector2(cf.end.x - cw_s - 6.0, ty_c), cost_s, HORIZONTAL_ALIGNMENT_RIGHT, cw_s, 12, M.COL_SCREEN_DIM if done else (M.COL_ON_INK if is_sel else M.COL_ACCENT_TEXT))
		var per_m := 2 * (3 if _is_compact else 4)
		_pag_rects = M.draw_pagination_bar(self, pag_r, _miles_page, maxi(1, int(ceil(float(maxi(1, vis_offers_d.size())) / float(per_m)))), is_tiny, _kstate)
		var can_rd := not sel_done and sel_cost > 0 and wallet.miles >= sel_cost
		var info_w := maxf(48.0, _cta_rect.position.x - (px + pad) - 8.0)
		var info_s := "已兑换" if sel_done else ("%s · %s 里" % [sel_name, IsleWalletScript.format_number(sel_cost)])
		if not sel_done and _selected_offer_id == "bell_voucher":
			info_s = "放入口袋 · 点券直接兑 3,000 G"
		elif not sel_done and _selected_offer_id == "nook_miles_ticket":
			info_s = "放入口袋 · 找搭档「出行」使用"
		M.draw_badge_pill(self, Rect2(px + pad, _cta_rect.position.y + 3.0, info_w, _cta_rect.size.y - 6.0), "nook_stamp", M.fit_text_px(info_s, info_w - 28.0, 12), Color("#EDF6EE") if can_rd else Color("#F3EFE2"), Color("#A9D2B2") if can_rd else M.COL_RULE, M.COL_ACCENT_TEXT if can_rd else M.COL_SCREEN_DIM, false)
		M.draw_icon_keycap(self, _cta_rect, "nook_stamp" if can_rd else "", "兑换" if not sel_done else "已兑换", "coral" if can_rd else "locked", can_rd and _kstate.is_pressed("cta"), can_rd and _kstate.is_hovered("cta"))
