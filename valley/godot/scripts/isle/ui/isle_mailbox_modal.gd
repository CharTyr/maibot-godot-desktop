extends Control
class_name IsleMailboxModal
## MaiValley Rounded Millennium × Design-Taste-Frontend Editorial Mailbox UI (岛屿信箱).
## - Clean header ("岛屿信箱" + [mail]/[gift] status badges + pure [close] icon)
## - Icon-led letter list: gift / mail / envelope_open duotone icons (ZERO `[包裹]`/`[新]`/`寄件人：` text noise!)
## - Editorial stationery reader: 16px bold title, hairline divider, 20px (18px compact) golden line-height
## - Attachment footer renders ONLY when an attachment exists (ZERO fake `[纯文字信件]` button!)

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleMailboxScript = preload("res://scripts/isle/meta/isle_mailbox.gd")

signal mark_read_requested(mail_id: String)
signal claim_attachment_requested(mail_id: String)
signal closed()

var db: IsleContentDBScript
var mailbox: IsleMailboxScript
var thumb_baker: Variant = null

var is_open: bool = false
var _selected_id: String = ""
var _page: int = 0
var _is_compact: bool = false
var _panel_rect: Rect2 = Rect2()
var _close_rect: Rect2 = Rect2()
var _row_rects: Array[Dictionary] = []
var _pag_rects: Dictionary = {}
var _claim_rect: Rect2 = Rect2()
var _can_click_claim: bool = false


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)


func setup(p_db: IsleContentDBScript, p_mailbox: IsleMailboxScript, p_baker: Variant = null) -> void:
	db = p_db
	mailbox = p_mailbox
	thumb_baker = p_baker


func open_modal() -> void:
	is_open = true
	visible = true
	_page = 0
	if mailbox != null and not mailbox.letters.is_empty():
		_selected_id = String(mailbox.letters[0]["id"])
		if not bool(mailbox.letters[0].get("read", false)):
			mark_read_requested.emit(_selected_id)
	else:
		_selected_id = ""
	_compute_layout()
	ValleyPocketUiTheme.play_sfx("open", self)
	queue_redraw()


func close_modal() -> void:
	if not is_open:
		return
	is_open = false
	visible = false
	closed.emit()


func get_panel_rect() -> Rect2:
	_compute_layout()
	return _panel_rect


func _compute_layout() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	_is_compact = (vs.x <= 760.0 or vs.y <= 480.0)
	var pw := 512.0 if _is_compact else 772.0
	var ph := 336.0 if _is_compact else 476.0
	var px := roundf((vs.x - pw) * 0.5)
	var py := roundf((vs.y - ph) * 0.5)
	_panel_rect = Rect2(px, py, pw, ph)

	var pad := 10.0 if _is_compact else 16.0
	var hdr_h := 26.0 if _is_compact else 30.0
	var close_w := 26.0 if _is_compact else 32.0
	_close_rect = Rect2(px + pw - pad - close_w, py + pad, close_w, hdr_h - 2.0 if _is_compact else hdr_h)

	var body_y := py + pad + hdr_h + 8.0
	var body_h := py + ph - pad - body_y
	var left_w := 204.0 if _is_compact else 306.0
	var split_gap := 10.0 if _is_compact else 14.0
	var right_x := px + pad + left_w + split_gap
	var right_w := px + pw - pad - right_x
	var cl_w := 92.0 if _is_compact else 132.0
	var cl_h := 28.0 if _is_compact else 32.0
	_claim_rect = Rect2(right_x + right_w - cl_w - (10.0 if _is_compact else 16.0), body_y + body_h - cl_h - (10.0 if _is_compact else 14.0), cl_w, cl_h)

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


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_page = maxi(0, _page - 1); queue_redraw(); accept_event(); return
		if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_page += 1; queue_redraw(); accept_event(); return
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			close_modal(); accept_event(); return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		var mp := mb.position
		if _close_rect.has_point(mp) or not _panel_rect.has_point(mp):
			close_modal(); accept_event(); return
		var pr: Rect2 = _pag_rects.get("prev_rect", Rect2()) as Rect2
		var nr: Rect2 = _pag_rects.get("next_rect", Rect2()) as Rect2
		if pr.has_area() and pr.has_point(mp): _page = maxi(0, _page - 1); queue_redraw(); accept_event(); return
		if nr.has_area() and nr.has_point(mp): _page += 1; queue_redraw(); accept_event(); return
		for rr in _row_rects:
			if (rr["rect"] as Rect2).has_point(mp):
				_selected_id = String(rr["id"])
				if not bool((rr["letter"] as Dictionary).get("read", false)):
					mark_read_requested.emit(_selected_id)
				queue_redraw(); accept_event(); return
		if _can_click_claim and _claim_rect.has_point(mp) and not _selected_id.is_empty():
			claim_attachment_requested.emit(_selected_id)
			accept_event(); return


func _draw() -> void:
	if not is_open or mailbox == null:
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
	var ph := _panel_rect.size.y

	# Clean Header: Rainbow mark + "岛屿信箱" + [mail] / [gift] pills + pure [close] icon!
	M.draw_rainbow_emblem(self, Vector2(px + pad, py + pad + 4.0), 10.0)
	M.draw_text(self, f, Vector2(px + pad + 30.0, py + pad + (16.0 if _is_compact else 19.0)), "岛屿信箱", HORIZONTAL_ALIGNMENT_LEFT, -1, 12 if _is_compact else 16, M.COL_INK_DEEP, true)

	var rx_hdr := _close_rect.position.x - 8.0
	var uncl := mailbox.unclaimed_count()
	if uncl > 0:
		var uw := 78.0 if _is_compact else 80.0
		rx_hdr -= uw
		M.draw_badge_pill(self, Rect2(rx_hdr, py + pad + 1.0, uw, _close_rect.size.y - 2.0), "gift", "%d 待领" % uncl, Color("#FDF3E7"), Color("#E6B08E"), M.COL_HOT_SIDE)
		rx_hdr -= 6.0
	var unrd := mailbox.unread_count()
	if unrd > 0:
		var rw_u := 78.0 if _is_compact else 80.0
		rx_hdr -= rw_u
		M.draw_badge_pill(self, Rect2(rx_hdr, py + pad + 1.0, rw_u, _close_rect.size.y - 2.0), "mail", "%d 未读" % unrd)
	M.draw_icon_keycap(self, _close_rect, "close", "", "normal")

	var body_y := py + pad + (26.0 if _is_compact else 30.0) + 8.0
	var body_h := py + ph - pad - body_y
	var left_w := 204.0 if _is_compact else 306.0
	var split_gap := 10.0 if _is_compact else 14.0
	var lr := Rect2(px + pad, body_y, left_w, body_h)
	var rr := Rect2(px + pad + left_w + split_gap, body_y, pw - pad * 2.0 - left_w - split_gap, body_h)
	M.draw_lcd_screen(self, lr, false, true)
	M.draw_lcd_screen(self, rr, false, true)

	var sel_letter: Dictionary = {}
	for l_all in mailbox.letters:
		if String(l_all.get("id", "")) == _selected_id:
			sel_letter = l_all
			break

	# Left Letter List: Icon-First Status (ZERO [包裹]/[新]/寄件人： text clutter!)
	for row in _row_rects:
		var r := row["rect"] as Rect2
		var l := row["letter"] as Dictionary
		var is_sel := (String(row["id"]) == _selected_id)
		var cf := M.draw_keycap(self, r, "mint" if is_sel else "normal", false, false)
		var att_d := l.get("attachment", {}) as Dictionary
		var has_unclaimed := (not bool(l.get("claimed", true))) and (not att_d.is_empty())
		var is_unread := not bool(l.get("read", false))
		var st_icon := "gift" if has_unclaimed else ("mail" if is_unread else "envelope_open")
		var ic := M.get_duotone_icon(st_icon, 12, (not has_unclaimed) and (not is_unread))
		if ic != null:
			draw_texture(ic, Vector2(cf.position.x + 7.0, roundf(cf.position.y + (cf.size.y - 12.0) * 0.5)))
		var tx_l := cf.position.x + 25.0
		var tw_l := cf.size.x - 31.0
		var title_s := M.fit_text_px(String(l.get("title", "")), tw_l, 12)
		var snd_s := M.fit_text_px(String(l.get("sender", "")), tw_l, 12)
		M.draw_text(self, f, Vector2(tx_l, cf.position.y + (13.0 if _is_compact else 15.0)), title_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ON_INK if is_sel else M.COL_INK_DEEP)
		M.draw_text(self, f, Vector2(tx_l, cf.position.y + (27.0 if _is_compact else 31.0)), snd_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ON_INK if is_sel else M.COL_SCREEN_DIM)

	var rh := 42.0 if _is_compact else 48.0
	var pag_h := 20.0 if _is_compact else 24.0
	var max_r := maxi(1, int(floor((body_h - 14.0 - (pag_h + 6.0)) / (rh + 4.0))))
	_pag_rects = M.draw_pagination_bar(self, Rect2(lr.position.x + 6.0, lr.end.y - pag_h - 4.0, lr.size.x - 12.0, pag_h), _page, maxi(1, int(ceil(float(mailbox.letters.size()) / float(max_r)))), _is_compact)

	_can_click_claim = false
	if sel_letter.is_empty():
		M.draw_text(self, f, Vector2(rr.position.x + 12.0, roundf(rr.position.y + rr.size.y * 0.5)), "信箱暂时空空如也", HORIZONTAL_ALIGNMENT_CENTER, rr.size.x - 24.0, 12, M.COL_SCREEN_DIM)
		return

	# Right Editorial Stationery Reader (18px/12px side air + 16px bold headline + hairline + 20px/18px leading!)
	var rpad := 12.0 if _is_compact else 18.0
	var rx := rr.position.x + rpad
	var text_w := rr.size.x - rpad * 2.0
	var title_y := rr.position.y + (22.0 if _is_compact else 30.0)
	M.draw_text(self, f, Vector2(rx, title_y), M.fit_text_px(String(sel_letter.get("title", "")), text_w, 12 if _is_compact else 16), HORIZONTAL_ALIGNMENT_LEFT, -1, 12 if _is_compact else 16, M.COL_INK_DEEP)
	var snd_y := title_y + (16.0 if _is_compact else 22.0)
	M.draw_text(self, f, Vector2(rx, snd_y), M.fit_text_px("来自  %s" % String(sel_letter.get("sender", "")), text_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
	var hl_top := snd_y + 10.0
	M.draw_hairline(self, rx, hl_top, text_w)

	var att := sel_letter.get("attachment", {}) as Dictionary
	var has_att := not att.is_empty()
	var can_claim := has_att and not bool(sel_letter.get("claimed", true))
	_can_click_claim = can_claim

	var footer_top := rr.end.y - (52.0 if _is_compact else 62.0) if has_att else (rr.end.y - rpad)
	var wrapped := M.wrap_text_px(String(sel_letter.get("body", "")), text_w, 12)
	var ly := hl_top + (18.0 if _is_compact else 22.0)
	var line_h := 18.0 if _is_compact else 20.0
	for ln in wrapped:
		if ly > footer_top - 8.0:
			break
		M.draw_text(self, f, Vector2(rx, ly), ln, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, M.COL_SCREEN_INK)
		ly += line_h

	# On-Demand Attachment Footer (COMPLETELY OMITTED on plain text letters -> ZERO fake button!)
	if has_att:
		M.draw_hairline(self, rx, footer_top, text_w)
		var iid := String(att.get("item_id", ""))
		var bells_a := int(att.get("bells", 0))
		var tsz := 30.0 if _is_compact else 36.0
		var ay := roundf(footer_top + (rr.end.y - footer_top - tsz) * 0.5)
		var max_att_w := _claim_rect.position.x - rx - tsz - 14.0
		if not iid.is_empty():
			var th: Texture2D = thumb_baker.get_thumb(iid, String(att.get("variant", ""))) if (thumb_baker != null and thumb_baker.has_method("get_thumb")) else null
			if th != null:
				draw_texture_rect(th, Rect2(rx, ay, tsz, tsz), false)
			var nm := db.get_item_name(iid) if db != null else iid
			var q_a := maxi(1, int(att.get("qty", 1)))
			var lbl_a := "%s ×%d" % [nm, q_a] if q_a > 1 else nm
			M.draw_text(self, f, Vector2(rx + tsz + 8.0, ay + roundf(tsz * 0.5 + 4.0)), M.fit_text_px(lbl_a, maxf(48.0, max_att_w), 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ACCENT_TEXT)
		elif bells_a > 0:
			var b_ic := M.get_duotone_icon("bell_bag", 24)
			if b_ic != null:
				draw_texture_rect(b_ic, Rect2(rx + 2.0, ay + roundf((tsz - 24.0) * 0.5), 24.0, 24.0), false)
			M.draw_text(self, f, Vector2(rx + 32.0, ay + roundf(tsz * 0.5 + 4.0)), "%d 铃钱" % bells_a, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ACCENT_TEXT)

		if can_claim:
			M.draw_icon_keycap(self, _claim_rect, "gift", "收下" if _is_compact else "收下附件", "coral")
		else:
			M.draw_badge_pill(self, Rect2(_claim_rect.position.x, _claim_rect.position.y + 3.0, _claim_rect.size.x, _claim_rect.size.y - 6.0), "check", "已收妥" if _is_compact else "附件已收妥", Color("#EDF6EE"), Color("#A9D2B2"), M.COL_ACCENT_TEXT)
