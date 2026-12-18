extends Control
class_name IsleMailboxModal
## MaiValley Rounded Millennium Editorial Mailbox & 「晴风晨报」 Morning Almanac Modal.
## - Tab 0 (`收件箱`, default): Warm parchment stationery reader w/ coral wax seal, mouse-wheel
##   long-letter scrolling, icon-led letter list, pagination bar, and `"一键全收"` batch claim
##   when >= 2 unclaimed attachments exist.
## - Tab 1 (`晴风晨报`): Today's date & season emblem, today & tomorrow deterministic weather
##   forecast via IsleWeather, active island visitor / festival spotlight, and today's featured
##   shop item with real thumbnail, separated by Stage 8's dashed newspaper tear rule.
## - Strictly zero-overflow at 1320x828, 800x500, and 540x360.

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleMailboxScript = preload("res://scripts/isle/meta/isle_mailbox.gd")
const IsleClockScript = preload("res://scripts/isle/world/isle_clock.gd")
const IsleWeatherScript = preload("res://scripts/isle/world/isle_weather.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")

signal mark_read_requested(mail_id: String)
signal claim_attachment_requested(mail_id: String)
signal claim_all_requested()
signal closed()

const TABS: Array[Dictionary] = [
	{"id": "inbox", "label": "收件箱", "icon": "mail"},
	{"id": "almanac", "label": "晴风晨报", "icon": "newspaper"},
]

const WEEKDAY_ZH: Array[String] = ["日", "一", "二", "三", "四", "五", "六"]

var db: IsleContentDBScript
var mailbox: IsleMailboxScript
var thumb_baker: Variant = null

# Optional Morning Almanac context (graceful fallback when unset)
var clock: Variant = null
var shop: Variant = null
var visitors: Variant = null
var seasonal_events: Variant = null
var onboarding: Variant = null
var world_seed: int = 20260501

var is_open: bool = false
var _active_tab: int = 0 # 0 = inbox (default for M3 compatibility), 1 = almanac
var _selected_id: String = ""
var _page: int = 0
var _body_scroll_line: int = 0
var _body_max_scroll: int = 0
var _is_compact: bool = false
var _tab_anim_elapsed: float = 1.0
var _kstate: M.KeycapState = M.KeycapState.new()

var _panel_rect: Rect2 = Rect2()
var _close_rect: Rect2 = Rect2()
var _tab_rects: Array[Rect2] = []
var _left_rect: Rect2 = Rect2()
var _right_rect: Rect2 = Rect2()
var _row_rects: Array[Dictionary] = []
var _pag_rects: Dictionary = {}
var _claim_rect: Rect2 = Rect2()
var _claim_all_rect: Rect2 = Rect2()
var _goto_inbox_rect: Rect2 = Rect2()
var _can_click_claim: bool = false
var _can_click_claim_all: bool = false


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	set_process(false)


func setup(p_db: IsleContentDBScript, p_mailbox: IsleMailboxScript, p_baker: Variant = null) -> void:
	db = p_db
	mailbox = p_mailbox
	thumb_baker = p_baker


func set_almanac_context(ctx: Dictionary) -> void:
	if ctx.has("clock"):
		clock = ctx["clock"]
	if ctx.has("shop"):
		shop = ctx["shop"]
	if ctx.has("visitors"):
		visitors = ctx["visitors"]
	if ctx.has("seasonal_events"):
		seasonal_events = ctx["seasonal_events"]
	if ctx.has("onboarding"):
		onboarding = ctx["onboarding"]
	if ctx.has("world_seed"):
		world_seed = int(ctx["world_seed"])
	if ctx.has("thumb_baker") and ctx["thumb_baker"] != null:
		thumb_baker = ctx["thumb_baker"]
	if is_open:
		queue_redraw()


func open_almanac() -> void:
	open_modal(1)


func open_modal(initial_tab: int = 0) -> void:
	_active_tab = clampi(initial_tab, 0, 1)
	is_open = true
	visible = true
	_page = 0
	_body_scroll_line = 0
	_tab_anim_elapsed = 0.0
	_kstate.reset(self)
	if mailbox != null and not mailbox.letters.is_empty():
		_selected_id = String(mailbox.letters[0]["id"])
		if _active_tab == 0 and not bool(mailbox.letters[0].get("read", false)):
			mark_read_requested.emit(_selected_id)
	else:
		_selected_id = ""
	_compute_layout()
	set_process(DisplayServer.get_name() != "headless")
	ValleyPocketUiTheme.play_sfx("open", self)
	queue_redraw()


func close_modal() -> void:
	if not is_open:
		return
	is_open = false
	set_process(false)
	_kstate.reset(self)
	IsleMotionScript.animate_modal_close(self, func() -> void:
		closed.emit()
	)


func get_panel_rect() -> Rect2:
	_compute_layout()
	return _panel_rect


func _process(delta: float) -> void:
	if not is_open:
		set_process(false)
		return
	if _tab_anim_elapsed < IsleMotionScript.TAB_SWITCH_DUR_S:
		_tab_anim_elapsed += delta
		queue_redraw()
	else:
		set_process(false)


func _switch_tab(tab_idx: int) -> void:
	var next_t := clampi(tab_idx, 0, 1)
	if next_t == _active_tab:
		return
	_active_tab = next_t
	_tab_anim_elapsed = 0.0
	_kstate.reset(self)
	if _active_tab == 0 and mailbox != null and not _selected_id.is_empty():
		for l in mailbox.letters:
			if String(l.get("id", "")) == _selected_id and not bool(l.get("read", false)):
				mark_read_requested.emit(_selected_id)
				break
	if DisplayServer.get_name() != "headless":
		set_process(true)
	ValleyPocketUiTheme.play_sfx("tab", self)
	_compute_layout()
	queue_redraw()


func _collect_hit_rects() -> Dictionary:
	var hits: Dictionary = {"close": _close_rect}
	for ti in range(_tab_rects.size()):
		hits["tab_%d" % ti] = _tab_rects[ti]
	if _active_tab == 0:
		for i in range(_row_rects.size()):
			hits["row_%d" % i] = _row_rects[i]["rect"] as Rect2
		var pr: Rect2 = _pag_rects.get("prev_rect", Rect2()) as Rect2
		var nr: Rect2 = _pag_rects.get("next_rect", Rect2()) as Rect2
		if pr.has_area():
			hits["pag_prev"] = pr
		if nr.has_area():
			hits["pag_next"] = nr
		if _can_click_claim and _claim_rect.has_area():
			hits["claim"] = _claim_rect
		if _can_click_claim_all and _claim_all_rect.has_area():
			hits["claim_all"] = _claim_all_rect
	else:
		if _goto_inbox_rect.has_area():
			hits["goto_inbox"] = _goto_inbox_rect
	return hits


func _compute_layout() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	_is_compact = (vs.x <= 760.0 or vs.y <= 480.0)
	var pw := minf(vs.x - 16.0, 516.0 if _is_compact else 772.0)
	var ph := minf(vs.y - 16.0, 340.0 if _is_compact else 476.0)
	var px := roundf((vs.x - pw) * 0.5)
	var py := roundf((vs.y - ph) * 0.5)
	_panel_rect = Rect2(px, py, pw, ph)

	var pad := 10.0 if _is_compact else 16.0
	var hdr_y := py + pad
	var hdr_h := 24.0 if _is_compact else 30.0
	var close_w := 26.0 if _is_compact else 32.0
	_close_rect = Rect2(px + pw - pad - close_w, hdr_y, close_w, hdr_h)

	# 2-Tab Header aligned on one exact centerline with rainbow emblem, status pills & close keycap
	_tab_rects.clear()
	var tx := px + pad + (26.0 if _is_compact else 28.0)
	var tab_ws := [82.0, 96.0] if _is_compact else [88.0, 104.0]
	for ti in range(TABS.size()):
		var tw: float = float(tab_ws[ti])
		_tab_rects.append(Rect2(tx, hdr_y, tw, hdr_h))
		tx += tw + (6.0 if _is_compact else 8.0)

	var body_y := hdr_y + hdr_h + (8.0 if _is_compact else 10.0)
	var body_h := py + ph - pad - body_y
	var left_w := 200.0 if _is_compact else 296.0
	var split_gap := 10.0 if _is_compact else 14.0
	_left_rect = Rect2(px + pad, body_y, left_w, body_h)
	var right_x := px + pad + left_w + split_gap
	var right_w := px + pw - pad - right_x
	_right_rect = Rect2(right_x, body_y, right_w, body_h)

	var sheet_pad := 6.0 if _is_compact else 10.0
	var rpad := 12.0 if _is_compact else 16.0
	var footer_h := 42.0 if _is_compact else 50.0
	var cl_w := 80.0 if _is_compact else 112.0
	var cl_h := 26.0 if _is_compact else 30.0
	var sheet_end_x := right_x + right_w - sheet_pad
	var sheet_end_y := body_y + body_h - sheet_pad
	var btn_y := roundf(sheet_end_y - footer_h + (footer_h - cl_h) * 0.5)
	_claim_rect = Rect2(sheet_end_x - rpad - cl_w, btn_y, cl_w, cl_h)
	var all_w := 70.0 if _is_compact else 96.0
	_claim_all_rect = Rect2(_claim_rect.position.x - all_w - 6.0, btn_y, all_w, cl_h)
	_goto_inbox_rect = Rect2()

	_row_rects.clear()
	if mailbox != null:
		var rh := 42.0 if _is_compact else 48.0
		var pag_reserve := 26.0 if _is_compact else 30.0
		var max_r := maxi(1, int(floor((body_h - 14.0 - pag_reserve) / (rh + 4.0))))
		var total_p := maxi(1, int(ceil(float(mailbox.letters.size()) / float(max_r))))
		_page = clampi(_page, 0, total_p - 1)
		var s0 := _page * max_r
		for k in range(mini(max_r, mailbox.letters.size() - s0)):
			var l := mailbox.letters[s0 + k]
			_row_rects.append({
				"id": String(l["id"]),
				"letter": l,
				"rect": Rect2(px + pad + 7.0, body_y + 7.0 + float(k) * (rh + 4.0), left_w - 14.0, rh),
			})


func _trigger_claim_all() -> void:
	if mailbox == null:
		return
	ValleyPocketUiTheme.play_sfx("confirm", self)
	if claim_all_requested.get_connections().size() > 0:
		claim_all_requested.emit()
		return
	# Graceful fallback so batch claim works immediately via single-claim handler too!
	var target_ids: Array[String] = []
	for l in mailbox.letters:
		var att_d := l.get("attachment", {}) as Dictionary
		if not att_d.is_empty() and not bool(l.get("claimed", true)):
			target_ids.append(String(l.get("id", "")))
	for lid in target_ids:
		claim_attachment_requested.emit(lid)
		# Stop cleanly if pocket or wallet filled up and letter remained unclaimed
		var still_unclaimed := false
		for lc in mailbox.letters:
			if String(lc.get("id", "")) == lid and not bool(lc.get("claimed", true)):
				still_unclaimed = true
				break
		if still_unclaimed:
			break
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	_kstate.update(self, event, _collect_hit_rects())
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		var mp := mb.position
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			if _active_tab == 0:
				if _right_rect.has_point(mp) and _body_max_scroll > 0:
					_body_scroll_line = maxi(0, _body_scroll_line - 1)
				else:
					if _page > 0:
						_page -= 1
						ValleyPocketUiTheme.play_sfx("tab", self)
				queue_redraw()
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			if _active_tab == 0:
				if _right_rect.has_point(mp) and _body_max_scroll > 0:
					_body_scroll_line = mini(_body_max_scroll, _body_scroll_line + 1)
				else:
					_page += 1
					ValleyPocketUiTheme.play_sfx("tab", self)
				queue_redraw()
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			close_modal()
			accept_event()
			return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		if _close_rect.has_point(mp) or not _panel_rect.has_point(mp):
			close_modal()
			accept_event()
			return
		for ti in range(_tab_rects.size()):
			if _tab_rects[ti].has_point(mp):
				_switch_tab(ti)
				accept_event()
				return
		if _active_tab == 1:
			if _goto_inbox_rect.has_area() and _goto_inbox_rect.has_point(mp):
				_switch_tab(0)
				accept_event()
				return
			accept_event()
			return
		var pr: Rect2 = _pag_rects.get("prev_rect", Rect2()) as Rect2
		var nr: Rect2 = _pag_rects.get("next_rect", Rect2()) as Rect2
		if pr.has_area() and pr.has_point(mp):
			if _page > 0:
				_page -= 1
				ValleyPocketUiTheme.play_sfx("tab", self)
			queue_redraw()
			accept_event()
			return
		if nr.has_area() and nr.has_point(mp):
			_page += 1
			ValleyPocketUiTheme.play_sfx("tab", self)
			queue_redraw()
			accept_event()
			return
		for rr in _row_rects:
			if (rr["rect"] as Rect2).has_point(mp):
				var next_id := String(rr["id"])
				if next_id != _selected_id:
					_selected_id = next_id
					_body_scroll_line = 0
					ValleyPocketUiTheme.play_sfx("tab", self)
				if not bool((rr["letter"] as Dictionary).get("read", false)):
					mark_read_requested.emit(_selected_id)
				queue_redraw()
				accept_event()
				return
		if _can_click_claim_all and _claim_all_rect.has_point(mp):
			_trigger_claim_all()
			accept_event()
			return
		if _can_click_claim and _claim_rect.has_point(mp) and not _selected_id.is_empty():
			ValleyPocketUiTheme.play_sfx("confirm", self)
			claim_attachment_requested.emit(_selected_id)
			accept_event()
			return


func _draw() -> void:
	if not is_open:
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
	var pw := _panel_rect.size.x

	# 2-Tab Header: Rainbow mark + [收件箱] / [晴风晨报] + status badges + pure [close] icon on ONE centerline
	var hdr_y := py + pad
	var hdr_h := 24.0 if _is_compact else 30.0
	var emb_h := 10.0 if _is_compact else 14.0
	M.draw_rainbow_emblem(self, Vector2(px + pad, roundf(hdr_y + (hdr_h - (emb_h + 4.0)) * 0.5)), emb_h)
	for ti in range(TABS.size()):
		var active := (ti == _active_tab)
		var tk := "tab_%d" % ti
		M.draw_icon_keycap(
			self,
			_tab_rects[ti],
			String(TABS[ti]["icon"]),
			String(TABS[ti]["label"]),
			"mint" if active else "normal",
			_kstate.is_pressed(tk),
			_kstate.is_hovered(tk)
		)

	var rx_hdr := _close_rect.position.x - 8.0
	var pill_h := hdr_h - 4.0
	var pill_y := roundf(hdr_y + (hdr_h - pill_h) * 0.5)
	var uncl := mailbox.unclaimed_count() if mailbox != null else 0
	if uncl > 0:
		var u_lbl := "%d" % uncl if _is_compact else "%d 待领" % uncl
		var uw := maxf(46.0 if _is_compact else 82.0, M.measure_text_px(u_lbl, 12) + 40.0)
		if rx_hdr - uw > _tab_rects[1].end.x + 6.0:
			rx_hdr -= uw
			M.draw_badge_pill(self, Rect2(rx_hdr, pill_y, uw, pill_h), "gift", u_lbl, Color("#FDF3E7"), Color("#E6B08E"), M.COL_HOT_SIDE)
			rx_hdr -= 6.0
	var unrd := mailbox.unread_count() if mailbox != null else 0
	if unrd > 0:
		var r_lbl := "%d" % unrd if _is_compact else "%d 未读" % unrd
		var rw_u := maxf(46.0 if _is_compact else 82.0, M.measure_text_px(r_lbl, 12) + 40.0)
		if rx_hdr - rw_u > _tab_rects[1].end.x + 6.0:
			rx_hdr -= rw_u
			M.draw_badge_pill(self, Rect2(rx_hdr, pill_y, rw_u, pill_h), "mail", r_lbl)
	M.draw_icon_keycap(self, _close_rect, "close", "", "normal", _kstate.is_pressed("close"), _kstate.is_hovered("close"))

	var tab_dy := IsleMotionScript.calc_tab_switch_offset_y(_tab_anim_elapsed)
	if _active_tab == 1:
		_can_click_claim = false
		_can_click_claim_all = false
		var body_y := hdr_y + hdr_h + (8.0 if _is_compact else 10.0)
		var body_h := _panel_rect.end.y - pad - body_y
		_draw_almanac_tab(f, Rect2(px + pad, body_y + tab_dy, pw - pad * 2.0, body_h))
	else:
		_draw_inbox_tab(f, tab_dy)


func _draw_inbox_tab(f: Font, tab_dy: float) -> void:
	_can_click_claim = false
	_can_click_claim_all = false
	if mailbox == null:
		return
	var lr := Rect2(_left_rect.position + Vector2(0.0, tab_dy), _left_rect.size)
	var rr := Rect2(_right_rect.position + Vector2(0.0, tab_dy), _right_rect.size)
	M.draw_lcd_screen(self, lr, false, true)
	M.draw_lcd_screen(self, rr, false, false)

	var sel_letter: Dictionary = {}
	for l_all in mailbox.letters:
		if String(l_all.get("id", "")) == _selected_id:
			sel_letter = l_all
			break

	# Left Letter List: Icon-First Status + interactive hover/press
	for idx_r in range(_row_rects.size()):
		var row := _row_rects[idx_r]
		var r := Rect2((row["rect"] as Rect2).position + Vector2(0.0, tab_dy), (row["rect"] as Rect2).size)
		var l := row["letter"] as Dictionary
		var is_sel := (String(row["id"]) == _selected_id)
		var rk := "row_%d" % idx_r
		var cf := M.draw_keycap(self, r, "mint" if is_sel else "normal", _kstate.is_pressed(rk), _kstate.is_hovered(rk))
		var att_d := l.get("attachment", {}) as Dictionary
		var has_unclaimed := (not bool(l.get("claimed", true))) and (not att_d.is_empty())
		var is_unread := not bool(l.get("read", false))
		var st_icon := "gift" if has_unclaimed else ("mail" if is_unread else "envelope_open")
		var ic := M.get_duotone_icon(st_icon, 12, (not has_unclaimed) and (not is_unread))
		if ic != null:
			draw_texture(ic, Vector2(cf.position.x + 8.0, roundf(cf.position.y + (cf.size.y - 12.0) * 0.5)))
		var tx_l := cf.position.x + 26.0
		var tw_l := cf.size.x - 34.0
		var title_s := M.fit_text_px(String(l.get("title", "")), tw_l, 12)
		var snd_s := M.fit_text_px(String(l.get("sender", "")), tw_l, 12)
		var half_h := cf.size.y * 0.5
		M.draw_text(self, f, Vector2(tx_l, M.text_baseline_y(cf.position.y + 1.0, half_h, 12)), title_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ON_INK if is_sel else M.COL_INK_DEEP)
		M.draw_text(self, f, Vector2(tx_l, M.text_baseline_y(cf.position.y + half_h - 1.0, half_h, 12)), snd_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ON_INK if is_sel else M.COL_SCREEN_DIM)

	var rh := 42.0 if _is_compact else 48.0
	var pag_h := 20.0 if _is_compact else 24.0
	var max_r := maxi(1, int(floor((_left_rect.size.y - 14.0 - (pag_h + 6.0)) / (rh + 4.0))))
	_pag_rects = M.draw_pagination_bar(
		self,
		Rect2(lr.position.x + 6.0, lr.end.y - pag_h - 4.0, lr.size.x - 12.0, pag_h),
		_page,
		maxi(1, int(ceil(float(mailbox.letters.size()) / float(max_r)))),
		_is_compact,
		_kstate
	)

	var uncl_total := mailbox.unclaimed_count()
	if sel_letter.is_empty():
		M.draw_text(self, f, Vector2(rr.position.x + 12.0, M.text_baseline_y(rr.position.y, rr.size.y, 12)), "暂无信件", HORIZONTAL_ALIGNMENT_CENTER, rr.size.x - 24.0, 12, M.COL_SCREEN_DIM)
		return

	# Right Warm Parchment Stationery Sheet w/ Coral Wax Seal Emblem!
	var sheet_pad := 6.0 if _is_compact else 10.0
	var sheet_r := Rect2(rr.position.x + sheet_pad, rr.position.y + sheet_pad, rr.size.x - sheet_pad * 2.0, rr.size.y - sheet_pad * 2.0)
	M.draw_cozy_card(self, sheet_r, Color("#FCF6E6"), Color("#DDD0B4"), Color("#E6DCC6"), 3.5)

	var rpad := 12.0 if _is_compact else 16.0
	var rx := sheet_r.position.x + rpad
	var title_band_y := sheet_r.position.y + (10.0 if _is_compact else 14.0)
	var title_band_h := 16.0 if _is_compact else 22.0
	var snd_band_y := title_band_y + title_band_h + (2.0 if _is_compact else 4.0)
	var snd_band_h := 16.0 if _is_compact else 18.0
	var seal_sz := 20.0 if _is_compact else 28.0
	var seal_r := Rect2(sheet_r.end.x - rpad - seal_sz, roundf(title_band_y + ((snd_band_y + snd_band_h) - title_band_y - seal_sz) * 0.5), seal_sz, seal_sz)
	M._draw_round_box(self, seal_r, Color("#F8DFD6"), Color("#D97A66"), 1, int(seal_sz * 0.5))
	var seal_ic_px := 12 if _is_compact else 24
	M.draw_icon(self, Vector2(seal_r.position.x + (seal_sz - float(seal_ic_px)) * 0.5, seal_r.position.y + (seal_sz - float(seal_ic_px)) * 0.5), "wax_seal", seal_ic_px)

	var head_w := seal_r.position.x - rx - 8.0
	var text_w := sheet_r.size.x - rpad * 2.0
	var title_sz := 12 if _is_compact else 16
	M.draw_text(self, f, Vector2(rx, M.text_baseline_y(title_band_y, title_band_h, title_sz)), M.fit_text_px(String(sel_letter.get("title", "")), head_w, title_sz), HORIZONTAL_ALIGNMENT_LEFT, -1, title_sz, M.COL_INK_DEEP)
	M.draw_text(self, f, Vector2(rx, M.text_baseline_y(snd_band_y, snd_band_h, 12)), M.fit_text_px("来自  %s" % String(sel_letter.get("sender", "")), head_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
	var hl_top := snd_band_y + snd_band_h + (8.0 if _is_compact else 10.0)
	M.draw_dashed_rule(self, rx, hl_top, text_w, Color("#D2C4A8"), Color("#FFFDF6"))

	var att := sel_letter.get("attachment", {}) as Dictionary
	var has_att := not att.is_empty()
	var can_claim := has_att and not bool(sel_letter.get("claimed", true))
	var show_claim_all := (uncl_total >= 2)
	var show_footer := has_att or show_claim_all
	_can_click_claim = can_claim
	_can_click_claim_all = show_claim_all

	var footer_h := (42.0 if _is_compact else 50.0) if show_footer else 0.0
	var footer_top := sheet_r.end.y - footer_h if show_footer else (sheet_r.end.y - rpad)

	# Scrollable Stationery Body with warm horizontal paper rules!
	var body_top_y := hl_top + 3.0 + (9.0 if _is_compact else 12.0)
	var line_h := 18.0 if _is_compact else 22.0
	var avail_h := maxf(line_h, footer_top - body_top_y - (4.0 if _is_compact else 6.0))
	var vis_lines := maxi(1, int(floor(avail_h / line_h)))
	var wrapped := M.wrap_text_px(String(sel_letter.get("body", "")), text_w - 10.0, 12)
	_body_max_scroll = maxi(0, wrapped.size() - vis_lines)
	_body_scroll_line = clampi(_body_scroll_line, 0, _body_max_scroll)

	for li in range(vis_lines):
		var row_top := body_top_y + float(li) * line_h
		var rule_y := row_top + line_h - 2.0
		if rule_y < footer_top - 4.0:
			M.draw_hairline(self, rx, rule_y, text_w - 10.0, false, Color(0.76, 0.70, 0.56, 0.28))
		var src_i := _body_scroll_line + li
		if src_i < wrapped.size():
			M.draw_text(self, f, Vector2(rx, M.text_baseline_y(row_top, line_h, 12)), wrapped[src_i], HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, M.COL_SCREEN_INK)

	# Crisp Scrollbar Indicator whenever letter exceeds visible height
	if _body_max_scroll > 0:
		var track_x := sheet_r.end.x - rpad + 2.0
		var track_y := body_top_y
		var track_h := maxf(20.0, footer_top - track_y - 6.0)
		draw_rect(Rect2(track_x, track_y, 3.0, track_h), Color("#E3D9C3"), true)
		var frac_vis := clampf(float(vis_lines) / float(maxi(1, wrapped.size())), 0.22, 1.0)
		var thumb_h := maxf(14.0, roundf(track_h * frac_vis))
		var scroll_u := float(_body_scroll_line) / float(_body_max_scroll)
		var thumb_y := roundf(track_y + (track_h - thumb_h) * scroll_u)
		draw_rect(Rect2(track_x, thumb_y, 3.0, thumb_h), M.COL_HOT, true)

	# On-Demand Footer (Attachment Claim and/or Batch "一键全收")
	if show_footer:
		M.draw_hairline(self, rx, footer_top, text_w)
		var foot_band_h := sheet_r.end.y - footer_top
		var btn_h := 26.0 if _is_compact else 30.0
		var btn_y := roundf(footer_top + (foot_band_h - btn_h) * 0.5)
		var cl_w := 80.0 if _is_compact else 112.0
		var all_w := 70.0 if _is_compact else 96.0
		_claim_rect = Rect2(sheet_r.end.x - rpad - cl_w, btn_y, cl_w, btn_h)
		if can_claim:
			_claim_all_rect = Rect2(_claim_rect.position.x - all_w - 6.0, btn_y, all_w, btn_h)
		else:
			_claim_all_rect = Rect2(sheet_r.end.x - rpad - all_w, btn_y, all_w, btn_h)

		var buttons_left := (_claim_all_rect.position.x if (show_claim_all and can_claim) else (_claim_rect.position.x if has_att else _claim_all_rect.position.x))
		var foot_ty := M.text_baseline_y(footer_top, foot_band_h, 12)
		if has_att:
			var iid := String(att.get("item_id", ""))
			var bells_a := int(att.get("bells", 0))
			var tsz := 26.0 if _is_compact else 32.0
			var ay := roundf(footer_top + (foot_band_h - tsz) * 0.5)
			var max_att_w := maxf(36.0, buttons_left - rx - tsz - 10.0)
			if not iid.is_empty():
				var th: Texture2D = thumb_baker.get_thumb(iid, String(att.get("variant", ""))) if (thumb_baker != null and thumb_baker.has_method("get_thumb")) else null
				if th != null:
					draw_texture_rect(th, Rect2(rx, ay, tsz, tsz), false)
				var nm := db.get_item_name(iid) if db != null else iid
				var q_a := maxi(1, int(att.get("qty", 1)))
				var lbl_a := "%s ×%d" % [nm, q_a] if q_a > 1 else nm
				M.draw_text(self, f, Vector2(rx + tsz + 6.0, foot_ty), M.fit_text_px(lbl_a, max_att_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ACCENT_TEXT)
			elif bells_a > 0:
				var b_ic := M.get_duotone_icon("bell_bag", 24)
				if b_ic != null:
					draw_texture_rect(b_ic, Rect2(rx + 2.0, roundf(footer_top + (foot_band_h - 24.0) * 0.5), 24.0, 24.0), false)
				M.draw_text(self, f, Vector2(rx + 32.0, foot_ty), M.fit_text_px("%d G" % bells_a, max_att_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ACCENT_TEXT)

			if can_claim:
				M.draw_icon_keycap(self, _claim_rect, "gift", "收下", "coral", _kstate.is_pressed("claim"), _kstate.is_hovered("claim"))
			elif not show_claim_all:
				M.draw_badge_pill(self, Rect2(_claim_rect.position.x, _claim_rect.position.y + 2.0, _claim_rect.size.x, _claim_rect.size.y - 4.0), "check", "已收", Color("#EDF6EE"), Color("#A9D2B2"), M.COL_ACCENT_TEXT)

		if show_claim_all:
			# Strictly ONE Coral primary CTA per view: neutral secondary when single claim is Coral, Coral when solo!
			var all_tone := "normal" if can_claim else "coral"
			M.draw_icon_keycap(self, _claim_all_rect, "package", "全收", all_tone, _kstate.is_pressed("claim_all"), _kstate.is_hovered("claim_all"))


func _season_meta(season_id: String) -> Dictionary:
	match season_id:
		"summer":
			return {"icon": "leaf", "label": "仲夏"}
		"autumn":
			return {"icon": "maple", "label": "金秋"}
		"winter":
			return {"icon": "snowflake", "label": "冬雪"}
		_:
			return {"icon": "sakura", "label": "暖春"}


func _weather_meta(w_info: Dictionary) -> Dictionary:
	var precip := String(w_info.get("precipitation", ""))
	var sky := String(w_info.get("sky", "clear"))
	if precip == "snow" or sky == "snow":
		return {"icon": "snow", "label": "飘雪", "wet": true}
	if precip == "rain" or sky == "rain":
		return {"icon": "rain", "label": "细雨", "wet": true}
	if sky == "cloudy":
		return {"icon": "dawn", "label": "多云", "wet": false}
	if sky == "partly":
		return {"icon": "sun", "label": "晴间多云", "wet": false}
	return {"icon": "sun", "label": "晴朗", "wet": false}


func _draw_almanac_tab(f: Font, area_r: Rect2) -> void:
	M.draw_lcd_screen(self, area_r, false, false)
	var sp := 6.0 if _is_compact else 10.0
	var sheet := Rect2(area_r.position.x + sp, area_r.position.y + sp, area_r.size.x - sp * 2.0, area_r.size.y - sp * 2.0)
	M.draw_cozy_card(self, sheet, Color("#FCF8EC"), Color("#DDD2B8"), Color("#E6DCC6"), 3.5)

	var in_pad := 10.0 if _is_compact else 16.0
	var ix := sheet.position.x + in_pad
	var iy := sheet.position.y + (8.0 if _is_compact else 12.0)
	var iw := sheet.size.x - in_pad * 2.0

	# Gather live clock, weather, visitor, festival & shop data gracefully
	var cur_dk := 0
	var hw_dk := 0
	var hour := 10
	var hemi := "north"
	var season_id := "spring"
	var dt := {"year": 2026, "month": 6, "day": 15, "weekday": 1}
	if clock != null:
		cur_dk = int(clock.call("get_current_day_key")) if clock.has_method("get_current_day_key") else 0
		hw_dk = int(clock.get("high_water_day_key")) if clock.get("high_water_day_key") != null else cur_dk
		hemi = String(clock.get("hemisphere")) if clock.get("hemisphere") != null else "north"
		season_id = String(clock.call("get_season_id")) if clock.has_method("get_season_id") else "spring"
		if clock.has_method("get_datetime"):
			dt = clock.call("get_datetime") as Dictionary
			hour = int(dt.get("hour", 10))
		if cur_dk > 0:
			var gdt := IsleClockScript.get_game_day_datetime(cur_dk)
			dt["month"] = int(gdt.get("month", dt.get("month", 6)))
			dt["day"] = int(gdt.get("day", dt.get("day", 15)))
			dt["weekday"] = IsleClockScript.get_game_day_weekday(cur_dk)

	var w_today := IsleWeatherScript.day(world_seed, cur_dk, hemi)
	var w_tomorrow := IsleWeatherScript.day(world_seed, cur_dk + 1, hemi)
	var wt_meta := _weather_meta(w_today)
	var wtm_meta := _weather_meta(w_tomorrow)
	var sea_meta := _season_meta(season_id)

	var iname := String(onboarding.get("island_name")) if (onboarding != null and onboarding.get("island_name") != null and not String(onboarding.get("island_name")).is_empty()) else "晴风岛"
	var wd_s := WEEKDAY_ZH[clampi(int(dt.get("weekday", 1)), 0, 6)]
	var date_s := "%d月%d日 · 周%s · %s" % [int(dt.get("month", 6)), int(dt.get("day", 15)), wd_s, String(sea_meta["label"])]

	# 1. Newspaper Masthead (leaf icon, title, date string & weather pill on one shared vertical centerline)
	var mast_h := 24.0 if _is_compact else 30.0
	var sea_ic_px := 12 if _is_compact else 24
	M.draw_icon(self, Vector2(ix, roundf(iy + (mast_h - float(sea_ic_px)) * 0.5)), String(sea_meta["icon"]), sea_ic_px)
	var tx_m := ix + float(sea_ic_px) + (6.0 if _is_compact else 8.0)
	var wt_lbl := String(wt_meta["label"])
	var wp_w := maxf(68.0 if _is_compact else 78.0, M.measure_text_px(wt_lbl, 12) + 40.0)
	var wp_h := 20.0 if _is_compact else 26.0
	var wp_r := Rect2(ix + iw - wp_w, roundf(iy + (mast_h - wp_h) * 0.5), wp_w, wp_h)
	M.draw_badge_pill(self, wp_r, String(wt_meta["icon"]), wt_lbl, Color("#F4EFE0"), Color("#D6CBB4"), M.COL_INK_DEEP)

	var title_sz := 12 if _is_compact else 16
	var head_title := "%s晨报" % (iname.substr(0, 4) if iname.length() > 4 else iname)
	var title_w := M.measure_text_px(head_title, title_sz)
	M.draw_text(self, f, Vector2(tx_m, M.text_baseline_y(iy, mast_h, title_sz)), head_title, HORIZONTAL_ALIGNMENT_LEFT, -1, title_sz, M.COL_INK_DEEP, true)
	var date_x := tx_m + title_w + 10.0
	var date_max_w := wp_r.position.x - date_x - 8.0
	if date_max_w >= 44.0:
		M.draw_text(self, f, Vector2(date_x, M.text_baseline_y(iy, mast_h, 12)), M.fit_text_px(date_s, date_max_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)

	# 2. Stage 8 Dashed Newspaper Tear Rule (10-12px above, 12-14px below)
	var rule_y := iy + mast_h + (10.0 if _is_compact else 11.0)
	M.draw_dashed_rule(self, ix, rule_y, iw)

	# 3. Two-Column Editorial Broadsheet Body
	var col_y := rule_y + 3.0 + (11.0 if _is_compact else 13.0)
	var col_h := sheet.end.y - (8.0 if _is_compact else 12.0) - col_y
	var col_gap := 8.0 if _is_compact else 14.0
	var card_gap := 8.0 if _is_compact else 12.0
	var left_w := roundf((iw - col_gap) * 0.54)
	var right_x := ix + left_w + col_gap
	var right_w := iw - left_w - col_gap
	var cp := 10.0 if _is_compact else 14.0
	var chdr_h := 14.0 if _is_compact else 16.0
	var div_above := 6.0 if _is_compact else 8.0
	var div_below := 9.0 if _is_compact else 13.0
	var row_stride := 19.0 if _is_compact else 24.0
	var row_h := 16.0 if _is_compact else 20.0

	# Left Card A: Today & Tomorrow Weather Forecast
	var c1_h := roundf((col_h - card_gap) * 0.52)
	var c1_r := Rect2(ix, col_y, left_w, c1_h)
	M.draw_cozy_card(self, c1_r, Color("#F6EFE0"), Color("#DFD4BC"), Color(0, 0, 0, 0), 3.0)
	var c1_hdr_y := c1_r.position.y + cp
	M.draw_icon(self, Vector2(c1_r.position.x + cp, roundf(c1_hdr_y + (chdr_h - 12.0) * 0.5)), String(wt_meta["icon"]), 12)
	M.draw_text(self, f, Vector2(c1_r.position.x + cp + 18.0, M.text_baseline_y(c1_hdr_y, chdr_h, 12)), "天气", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
	var c1_div_y := c1_hdr_y + chdr_h + div_above
	M.draw_hairline(self, c1_r.position.x + cp, c1_div_y, c1_r.size.x - cp * 2.0)

	var meteor_tier := int(w_today.get("meteor", 0))
	var c1_avail := c1_r.end.y - cp - (c1_div_y + 1.0)
	var r1_top := roundf(c1_div_y + 1.0 + maxf(div_below * 0.5, (c1_avail - (row_stride + row_h)) * 0.5))
	var today_txt := "今日 · %s" % String(wt_meta["label"])
	M.draw_icon(self, Vector2(c1_r.position.x + cp, roundf(r1_top + (row_h - 12.0) * 0.5)), String(wt_meta["icon"]), 12)
	var r1_max_w := c1_r.size.x - cp * 2.0 - 18.0
	if meteor_tier > 0:
		var m_lbl := "流星雨"
		var m_pw := maxf(76.0, M.measure_text_px(m_lbl, 12) + 40.0)
		var m_ph := 18.0 if _is_compact else 20.0
		M.draw_badge_pill(self, Rect2(c1_r.end.x - cp - m_pw, roundf(r1_top + (row_h - m_ph) * 0.5), m_pw, m_ph), "meteor", m_lbl, Color("#ECE7F7"), Color("#B6A9DA"), Color("#46396E"))
		r1_max_w = maxf(40.0, r1_max_w - m_pw - 6.0)
	M.draw_text(self, f, Vector2(c1_r.position.x + cp + 18.0, M.text_baseline_y(r1_top, row_h, 12)), M.fit_text_px(today_txt, r1_max_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_INK)

	var r2_top := r1_top + row_stride
	var tm_wet := bool(wtm_meta.get("wet", false))
	var tm_txt := "明日 · %s" % String(wtm_meta["label"])
	M.draw_icon(self, Vector2(c1_r.position.x + cp, roundf(r2_top + (row_h - 12.0) * 0.5)), String(wtm_meta["icon"]), 12)
	M.draw_text(self, f, Vector2(c1_r.position.x + cp + 18.0, M.text_baseline_y(r2_top, row_h, 12)), M.fit_text_px(tm_txt, c1_r.size.x - cp * 2.0 - 18.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ACCENT_TEXT if tm_wet else M.COL_SCREEN_DIM)

	# Left Card B: Active Visitor & Seasonal Festival Spotlight
	var c2_y := c1_r.end.y + card_gap
	var c2_r := Rect2(ix, c2_y, left_w, col_y + col_h - c2_y)
	M.draw_cozy_card(self, c2_r, Color("#F6EFE0"), Color("#DFD4BC"), Color(0, 0, 0, 0), 3.0)
	var c2_hdr_y := c2_r.position.y + cp
	M.draw_icon(self, Vector2(c2_r.position.x + cp, roundf(c2_hdr_y + (chdr_h - 12.0) * 0.5)), "flag", 12)
	M.draw_text(self, f, Vector2(c2_r.position.x + cp + 18.0, M.text_baseline_y(c2_hdr_y, chdr_h, 12)), "访客", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
	var c2_div_y := c2_hdr_y + chdr_h + div_above
	M.draw_hairline(self, c2_r.position.x + cp, c2_div_y, c2_r.size.x - cp * 2.0)

	var ev_name := ""
	if seasonal_events != null and clock != null and seasonal_events.has_method("build_public_observation"):
		var ev_obs: Dictionary = seasonal_events.call("build_public_observation", clock, db) as Dictionary
		if bool(ev_obs.get("active", false)):
			ev_name = String(ev_obs.get("name", ""))

	var vis_names: Array[String] = []
	if visitors != null and visitors.has_method("get_visitors_today"):
		var vids: Array = visitors.call("get_visitors_today", cur_dk, hw_dk, hour) as Array
		for v_id in vids:
			var vs_id := String(v_id)
			if not vs_id.is_empty():
				vis_names.append(db.get_npc_name(vs_id) if db != null else vs_id)

	var v_row_top := c2_div_y + 1.0 + div_below
	if not ev_name.is_empty():
		var ev_h := 20.0 if _is_compact else 24.0
		M.draw_badge_pill(self, Rect2(c2_r.position.x + cp, v_row_top, c2_r.size.x - cp * 2.0, ev_h), "sparkle", "节庆 · %s" % ev_name, Color("#FDF3E7"), Color("#E6B08E"), M.COL_HOT_SIDE, false)
		v_row_top += ev_h + (6.0 if _is_compact else 8.0)
	if not vis_names.is_empty():
		var v_txt := "来访 · %s" % "、".join(vis_names)
		M.draw_icon(self, Vector2(c2_r.position.x + cp, roundf(v_row_top + (row_h - 12.0) * 0.5)), "users", 12)
		M.draw_text(self, f, Vector2(c2_r.position.x + cp + 18.0, M.text_baseline_y(v_row_top, row_h, 12)), M.fit_text_px(v_txt, c2_r.size.x - cp * 2.0 - 18.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ACCENT_TEXT)
	elif ev_name.is_empty():
		M.draw_icon(self, Vector2(c2_r.position.x + cp, roundf(v_row_top + (row_h - 12.0) * 0.5)), "users", 12)
		M.draw_text(self, f, Vector2(c2_r.position.x + cp + 18.0, M.text_baseline_y(v_row_top, row_h, 12)), "无访客", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)

	# Right Card C: Today's Featured Shop Item w/ Real Thumbnail
	var foot_strip_h := 36.0 if _is_compact else 46.0
	var c3_h := col_h - foot_strip_h - card_gap
	var c3_r := Rect2(right_x, col_y, right_w, c3_h)
	M.draw_cozy_card(self, c3_r, Color("#F6EFE0"), Color("#DFD4BC"), Color(0, 0, 0, 0), 3.0)
	var c3_hdr_y := c3_r.position.y + cp
	M.draw_icon(self, Vector2(c3_r.position.x + cp, roundf(c3_hdr_y + (chdr_h - 12.0) * 0.5)), "shop", 12)
	M.draw_text(self, f, Vector2(c3_r.position.x + cp + 18.0, M.text_baseline_y(c3_hdr_y, chdr_h, 12)), "今日小铺", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
	var c3_div_y := c3_hdr_y + chdr_h + div_above
	M.draw_hairline(self, c3_r.position.x + cp, c3_div_y, c3_r.size.x - cp * 2.0)

	var feat_id := ""
	var feat_price := 0
	var hot_id := ""
	if shop != null:
		var dl_arr: Variant = shop.get("daily_limited")
		if dl_arr is Array and not (dl_arr as Array).is_empty():
			var d0 := (dl_arr as Array)[0] as Dictionary
			feat_id = String(d0.get("id", ""))
			feat_price = int(d0.get("price", 0))
		hot_id = String(shop.get("hot_item_id")) if shop.get("hot_item_id") != null else ""
	if feat_id.is_empty():
		feat_id = hot_id if not hot_id.is_empty() else "camp_lantern"
	if feat_price <= 0 and db != null:
		feat_price = int(db.get_item(feat_id).get("buy_price", 0))

	var box_y := c3_div_y + 1.0 + (8.0 if _is_compact else 12.0)
	var tsz := 38.0 if _is_compact else 48.0
	var tbox := Rect2(c3_r.position.x + cp, box_y, tsz, tsz)
	M.draw_cozy_card(self, tbox, Color("#FBF8EE"), Color("#D6CBB4"), Color(0, 0, 0, 0), 2.5)
	var th_f: Texture2D = thumb_baker.get_thumb(feat_id) if (thumb_baker != null and thumb_baker.has_method("get_thumb")) else null
	if th_f != null:
		draw_texture_rect(th_f, Rect2(tbox.position + Vector2(3.0, 3.0), tbox.size - Vector2(6.0, 6.0)), false)
	else:
		M.draw_icon(self, Vector2(tbox.position.x + (tsz - 24.0) * 0.5, tbox.position.y + (tsz - 24.0) * 0.5), "shop", 24)

	var fx := tbox.end.x + (10.0 if _is_compact else 12.0)
	var fw := c3_r.end.x - cp - fx
	var feat_nm := db.get_item_name(feat_id) if db != null else "海岛小物"
	var price_txt := "%s G" % IsleWalletScript.format_number(feat_price) if feat_price > 0 else ""
	var f_line_sp := 18.0 if _is_compact else 20.0
	if price_txt.is_empty():
		M.draw_text(self, f, Vector2(fx, M.text_baseline_y(box_y, tsz, 12)), M.fit_text_px(feat_nm, fw, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
	else:
		var f_top := roundf(box_y + (tsz - f_line_sp * 2.0) * 0.5)
		M.draw_text(self, f, Vector2(fx, M.text_baseline_y(f_top, f_line_sp, 12)), M.fit_text_px(feat_nm, fw, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
		M.draw_text(self, f, Vector2(fx, M.text_baseline_y(f_top + f_line_sp, f_line_sp, 12)), M.fit_text_px(price_txt, fw, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ACCENT_TEXT)

	if not hot_id.is_empty():
		var hot_h := 22.0 if _is_compact else 26.0
		var hot_y := tbox.end.y + (8.0 if _is_compact else 12.0)
		if hot_y + hot_h <= c3_r.end.y - (6.0 if _is_compact else 10.0):
			var hot_nm := db.get_item_name(hot_id) if db != null else hot_id
			M.draw_badge_pill(self, Rect2(c3_r.position.x + cp, hot_y, c3_r.size.x - cp * 2.0, hot_h), "fire", "高价 · %s" % hot_nm, Color("#FDF3E7"), Color("#E6B08E"), M.COL_HOT_SIDE, false)

	# Right Card D: Quick Inbox Summary + Switch Keycap
	var c4_y := c3_r.end.y + card_gap
	var c4_r := Rect2(right_x, c4_y, right_w, col_y + col_h - c4_y)
	M.draw_cozy_card(self, c4_r, Color("#F6EFE0"), Color("#DFD4BC"), Color(0, 0, 0, 0), 3.0)
	var uncl_n := mailbox.unclaimed_count() if mailbox != null else 0
	var unrd_n := mailbox.unread_count() if mailbox != null else 0
	var sum_txt := "%d 待领 · %d 未读" % [uncl_n, unrd_n] if (uncl_n > 0 and unrd_n > 0) else (("%d 待领" % uncl_n) if uncl_n > 0 else (("%d 未读" % unrd_n) if unrd_n > 0 else "0 未读"))
	var c4_pad_x := 8.0 if _is_compact else 12.0
	var go_w := 80.0 if _is_compact else 86.0
	var go_h := 24.0 if _is_compact else 28.0
	_goto_inbox_rect = Rect2(c4_r.end.x - c4_pad_x - go_w, roundf(c4_r.position.y + (c4_r.size.y - go_h) * 0.5), go_w, go_h)
	M.draw_text(self, f, Vector2(c4_r.position.x + c4_pad_x, M.text_baseline_y(c4_r.position.y, c4_r.size.y, 12)), M.fit_text_px(sum_txt, _goto_inbox_rect.position.x - c4_r.position.x - c4_pad_x - 6.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_INK)
	M.draw_icon_keycap(self, _goto_inbox_rect, "mail", "收件箱", "mint" if (uncl_n > 0 or unrd_n > 0) else "normal", _kstate.is_pressed("goto_inbox"), _kstate.is_hovered("goto_inbox"))
