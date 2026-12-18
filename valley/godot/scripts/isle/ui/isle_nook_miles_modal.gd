extends Control
class_name IsleNookMilesModal
## MaiBot Millennium (千禧) Hardware Nook Miles & Miles+ Console:
## - Molded beige plastic chassis w/ 4-stripe retro emblem, engraved header & single Coral "全部领取" keycap
## - Dark oscilloscope Miles balance readout
## - 5 side-by-side tactile golden/mint mechanical Miles+ keycap-cards (strictly Mint when ready!)
## - Recessed dot-matrix LCD stamp milestone bay w/ 2-col (1320) / 1-col (540) zero-overflow scrolling.

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const MBtn = preload("res://scripts/isle/ui/isle_millennium_button.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleNookMilesScript = preload("res://scripts/isle/meta/isle_nook_miles.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")

signal claim_plus_requested(slot_idx: int)
signal claim_milestone_requested(mid: String, tier_idx: int)
signal claim_all_requested()
signal closed()

const STAMP_COLORS := [Color("#498A89"), Color("#D97A3E"), Color("#B1474F"), Color("#445D8E"), Color("#BC8D3B")]

var db: IsleContentDBScript
var nook_miles: IsleNookMilesScript
var wallet: IsleWalletScript

var is_open: bool = false
var _panel_rect: Rect2 = Rect2()
var _plus_rects: Array[Rect2] = []
var _list_rect: Rect2 = Rect2()
var _tier_hit_boxes: Array[Dictionary] = [] # {rect, mid, tier}
var _scroll_y: float = 0.0
var _max_scroll: float = 0.0
var _is_compact: bool = false
var _close_btn: MBtn
var _claim_all_btn: MBtn
var _kstate: M.KeycapState = M.KeycapState.new()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	theme = ValleyPocketUiTheme.get_root_theme()

	_close_btn = MBtn.new("close", "关闭", "normal", Vector2(32, 30), true, "")
	_close_btn.pressed.connect(func() -> void: close_modal())
	add_child(_close_btn)

	_claim_all_btn = MBtn.new("nook_stamp", "一键领取全部可领里数", "coral", Vector2(96, 32), false, "全部领取")
	_claim_all_btn.visible = false
	_claim_all_btn.pressed.connect(func() -> void:
		ValleyPocketUiTheme.play_sfx("success", self)
		claim_all_requested.emit()
	)
	add_child(_claim_all_btn)


func setup(p_db: IsleContentDBScript, p_miles: IsleNookMilesScript, p_wallet: IsleWalletScript) -> void:
	db = p_db
	nook_miles = p_miles
	wallet = p_wallet


func open_modal() -> void:
	is_open = true
	visible = true
	_scroll_y = 0.0
	_kstate.reset(self)
	_compute_layout()
	queue_redraw()


func close_modal() -> void:
	if not is_open:
		return
	is_open = false
	_kstate.reset(self)
	IsleMotionScript.animate_modal_close(self, func() -> void:
		closed.emit()
	)


func refresh() -> void:
	if is_open:
		_compute_layout()
		queue_redraw()


func _compute_layout() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	_is_compact = (vs.x <= 760.0 or vs.y <= 480.0)
	var pw := minf(vs.x - 16.0, 520.0 if _is_compact else 804.0)
	var ph := minf(vs.y - 16.0, 340.0 if _is_compact else 524.0)
	var px := roundf((vs.x - pw) * 0.5)
	var py := roundf((vs.y - ph) * 0.5)
	_panel_rect = Rect2(px, py, pw, ph)

	var pad := 10.0 if _is_compact else 16.0
	var top_h := 38.0 if _is_compact else 54.0
	var has_claimable := nook_miles != null and nook_miles.count_claimable_total() > 0
	_claim_all_btn.visible = has_claimable
	if _is_compact:
		_close_btn.icon_only = true
		_close_btn.set_key_size(Vector2(28.0, 26.0))
		_close_btn.position = Vector2(roundf(px + pw - pad - 28.0), roundf(py + 6.0))
		_claim_all_btn.display_label = "全领"
		_claim_all_btn.set_key_size(Vector2(62.0, 26.0))
		_claim_all_btn.position = Vector2(roundf(_close_btn.position.x - 68.0), roundf(py + 6.0))
	else:
		_close_btn.icon_only = true
		_close_btn.set_key_size(Vector2(32.0, 30.0))
		_close_btn.position = Vector2(roundf(px + pw - pad - 32.0), roundf(py + 10.0))
		_claim_all_btn.display_label = "全部领取"
		_claim_all_btn.set_key_size(Vector2(96.0, 30.0))
		_claim_all_btn.position = Vector2(roundf(_close_btn.position.x - 104.0), roundf(py + 10.0))

	_plus_rects.clear()
	var gap := 4.0 if _is_compact else 8.0
	var cw := minf(96.0 if _is_compact else 148.0, floorf((pw - pad * 2.0 - 4.0 * gap) / 5.0))
	var ch := 78.0 if _is_compact else 104.0
	var total_w := 5.0 * cw + 4.0 * gap
	var x0 := roundf(px + (pw - total_w) * 0.5)
	var y0 := roundf(py + top_h + 6.0)
	for i in range(5):
		_plus_rects.append(Rect2(x0 + float(i) * (cw + gap), y0, cw, ch))

	var list_y := y0 + ch + (8.0 if _is_compact else 12.0)
	_list_rect = Rect2(roundf(px + pad), roundf(list_y), roundf(pw - pad * 2.0), roundf(py + ph - pad - list_y))


func _collect_hit_rects() -> Dictionary:
	var hits: Dictionary = {}
	for i in range(_plus_rects.size()):
		if nook_miles != null and nook_miles.can_claim_plus_card(i):
			hits["plus_%d" % i] = _plus_rects[i]
	for hb in _tier_hit_boxes:
		hits["tier_%s_%d" % [String(hb["mid"]), int(hb["tier"])]] = hb["rect"] as Rect2
	return hits


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	_kstate.update(self, event, _collect_hit_rects())
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_scroll_y = maxf(0.0, _scroll_y - 36.0)
			queue_redraw()
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_scroll_y = minf(_max_scroll, _scroll_y + 36.0)
			queue_redraw()
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			close_modal()
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_LEFT:
			for i in range(_plus_rects.size()):
				if _plus_rects[i].has_point(mb.position):
					if nook_miles != null and nook_miles.can_claim_plus_card(i):
						ValleyPocketUiTheme.play_sfx("success", self)
						claim_plus_requested.emit(i)
					accept_event()
					return
			if _list_rect.has_point(mb.position):
				for hb in _tier_hit_boxes:
					if (hb["rect"] as Rect2).has_point(mb.position):
						ValleyPocketUiTheme.play_sfx("success", self)
						claim_milestone_requested.emit(String(hb["mid"]), int(hb["tier"]))
						accept_event()
						return
			if not _panel_rect.has_point(mb.position):
				close_modal()
				accept_event()


func _draw() -> void:
	if not is_open:
		return
	_compute_layout()
	var f := ValleyPocketUiTheme.get_pixel_font()
	if f == null:
		return

	draw_rect(Rect2(Vector2.ZERO, size), M.COL_BACKDROP, true)
	M.draw_chassis(self, _panel_rect, true, M.COL_PANEL)

	var miles_n := wallet.miles if wallet != null else 0
	var ms := "%s 里" % IsleWalletScript.format_number(miles_n)
	var mw := f.get_string_size(ms, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
	var right_anchor := _claim_all_btn.position.x if _claim_all_btn.visible else _close_btn.position.x
	var m_pill := Rect2(roundf(right_anchor - mw - 38.0), roundf(_panel_rect.position.y + (5.0 if _is_compact else 10.0)), mw + 30.0, 26.0 if _is_compact else 30.0)

	# Standard Millennium header w/ 4-stripe rainbow emblem, vents & engraved groove
	M.draw_module_header(self, _panel_rect, "晴风里程+", f, _is_compact, m_pill.position.x, true, true)

	# Dark Oscilloscope Miles Balance Readout
	M.draw_lcd_screen(self, m_pill, true, false)
	var ic_st := M.get_duotone_icon("nook_stamp", 12, false)
	if ic_st != null:
		draw_texture(ic_st, Vector2(roundf(m_pill.position.x + 7.0), roundf(m_pill.position.y + (m_pill.size.y - 12.0) * 0.5)))
	M.draw_text(self, f, Vector2(roundf(m_pill.position.x + 23.0), M.text_baseline_y(m_pill.position.y, m_pill.size.y, 12)), ms, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ON)

	# Upper: 5 daily Miles+ Mechanical Keycap Cards (Gold normally, Mint pressed when ready!)
	var cards := nook_miles.active_plus_cards if nook_miles != null else []
	for i in range(mini(5, _plus_rects.size())):
		var r := _plus_rects[i]
		var cd: Dictionary = cards[i] as Dictionary if i < cards.size() else {}
		var ready := nook_miles != null and nook_miles.can_claim_plus_card(i)
		var pk := "plus_%d" % i
		var face: Rect2 = M.draw_keycap(self, r, "mint" if ready else "gold", ready and _kstate.is_pressed(pk), ready and _kstate.is_hovered(pk))

		if not cd.is_empty():
			if ready:
				M.draw_led(self, Vector2(face.position.x + 4.0, face.position.y + 4.0), true)
			var mult := int(cd.get("mult", 1))
			if mult > 1:
				var m_tag := "×%d" % mult
				var tw := f.get_string_size(m_tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x + 6.0
				var tag_r := Rect2(roundf(face.end.x - tw - 3.0), roundf(face.position.y + 3.0), tw, 14.0)
				draw_rect(tag_r, Color("#A86B22"), true)
				M.draw_text(self, f, Vector2(roundf(tag_r.position.x + 3.0), roundf(tag_r.position.y + 11.0)), m_tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("#FFFDF8"))

			var ic_px := 12 if _is_compact else 24
			var ic := M.get_duotone_icon(String(cd.get("icon", "nook_stamp")), ic_px, false)
			if ic != null:
				draw_texture(ic, Vector2(roundf(face.position.x + (face.size.x - float(ic_px)) * 0.5), roundf(face.position.y + (6.0 if _is_compact else 10.0))))

			var title_s := String(cd.get("title", ""))
			var max_tw := face.size.x - 8.0
			while title_s.length() > 3 and f.get_string_size(title_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x > max_tw:
				title_s = title_s.substr(0, title_s.length() - 1)
			var lw := f.get_string_size(title_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
			M.draw_text(self, f, Vector2(roundf(face.position.x + maxf(4.0, (face.size.x - lw) * 0.5)), roundf(face.position.y + (34.0 if _is_compact else 52.0))), title_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ON_INK if ready else M.COL_INK_DEEP)

			var prog := nook_miles.get_plus_card_progress(i) if nook_miles != null else 0
			var tgt := int(cd.get("target", 1))
			var rew := int(cd.get("reward", 100)) * mult
			var sub_s := ("领取 +%d" % rew if _is_compact else "点此领 +%d" % rew) if ready else ("%d/%d +%d" % [mini(prog, tgt), tgt, rew] if _is_compact else "%d/%d · +%d" % [mini(prog, tgt), tgt, rew])
			var sw := f.get_string_size(sub_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
			M.draw_text(self, f, Vector2(roundf(face.position.x + maxf(4.0, (face.size.x - sw) * 0.5)), roundf(face.end.y - (7.0 if _is_compact else 10.0))), sub_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ON_INK if ready else M.COL_SCREEN_DIM)

	# Lower: Deeply Recessed Dot-Matrix LCD Bay holding Stamp Milestone Cards
	M.draw_lcd_screen(self, _list_rect, false, true)
	_tier_hit_boxes.clear()
	if db == null or nook_miles == null:
		return

	var cols := 1 if _is_compact else 2
	var card_gap := 6.0 if _is_compact else 10.0
	var inner_pad := 8.0
	var card_w := floorf((_list_rect.size.x - inner_pad * 2.0 - float(cols - 1) * card_gap) / float(cols))
	var card_h := 68.0 if _is_compact else 94.0
	var total_rows := int(ceil(float(db.milestones.size()) / float(cols)))
	var content_h := float(total_rows) * card_h + float(maxi(0, total_rows - 1)) * card_gap + inner_pad * 2.0
	_max_scroll = maxf(0.0, content_h - _list_rect.size.y)
	_scroll_y = clampf(_scroll_y, 0.0, _max_scroll)

	for idx_m in range(db.milestones.size()):
		var md: Dictionary = db.milestones[idx_m] as Dictionary
		var mid := String(md.get("id", ""))
		var row_i := idx_m / cols
		var col_i := idx_m % cols
		var cx := roundf(_list_rect.position.x + inner_pad + float(col_i) * (card_w + card_gap))
		var cy := roundf(_list_rect.position.y + inner_pad + float(row_i) * (card_h + card_gap) - _scroll_y)
		var cr := Rect2(cx, cy, card_w, card_h)
		if cr.position.y < _list_rect.position.y + 4.0 or cr.end.y > _list_rect.end.y - 4.0:
			continue
		# Cozy pillow card inside the LCD well (strictly <= 2 hardware container layers!)
		M.draw_cozy_card(self, cr, Color("#FAF5E8"), M.COL_RULE, Color("#DDD5C4"), 3.0)
		M.draw_text(self, f, Vector2(roundf(cr.position.x + 10.0), roundf(cr.position.y + 18.0)), String(md.get("name", "")), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
		var cur_stat := nook_miles.get_stat(String(md.get("stat", "")))
		var tiers: Array = md.get("tiers", []) as Array
		var stamp_sz := 36.0 if _is_compact else 56.0
		var st_gap := 6.0 if _is_compact else 8.0
		var st_y := roundf(cr.end.y - stamp_sz - 6.0)
		for ti in range(mini(5, tiers.size())):
			var td: Dictionary = tiers[ti] as Dictionary
			var sr := Rect2(roundf(cr.position.x + 10.0 + float(ti) * (stamp_sz + st_gap)), st_y, stamp_sz, stamp_sz)
			var claimed := nook_miles.is_tier_claimed(mid, ti)
			var can_cl := nook_miles.can_claim_tier(mid, ti)
			var stamp_c: Color = STAMP_COLORS[ti % STAMP_COLORS.size()] as Color
			if can_cl:
				var tk := "tier_%s_%d" % [mid, ti]
				var sf := M.draw_keycap(self, sr, "mint", _kstate.is_pressed(tk), _kstate.is_hovered(tk))
				var cl_s := "领取"
				var clw := f.get_string_size(cl_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
				M.draw_text(self, f, Vector2(roundf(sf.position.x + (sf.size.x - clw) * 0.5), M.text_baseline_y(sf.position.y, sf.size.y, 12)), cl_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ON_INK)
				_tier_hit_boxes.append({"rect": sr, "mid": mid, "tier": ti})
			elif claimed:
				M.draw_cozy_card(self, sr, Color("#FBF9F0"), Color("#C9C0AE"), Color(0, 0, 0, 0), 2.5)
				var st_ic := M.get_duotone_icon("nook_stamp", 12, false, stamp_c, stamp_c.lightened(0.32))
				if st_ic != null:
					draw_texture(st_ic, Vector2(roundf(sr.position.x + (stamp_sz - 12.0) * 0.5), roundf(sr.position.y + 7.0)))
				var d_s := nook_miles.get_tier_claim_date(mid, ti)
				if not _is_compact and not d_s.is_empty():
					var dw := f.get_string_size(d_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
					M.draw_text(self, f, Vector2(roundf(sr.position.x + (stamp_sz - dw) * 0.5), roundf(sr.end.y - 7.0)), d_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
			else:
				draw_rect(sr, M.COL_RULE, true)
				draw_rect(Rect2(sr.position.x + 1.0, sr.position.y + 1.0, sr.size.x - 2.0, sr.size.y - 2.0), Color("#E5DFD0"), true)
				var tgt := int(td.get("target", 1))
				var ps := "%d" % tgt if _is_compact else "%d/%d" % [mini(cur_stat, tgt), tgt]
				var pw2 := f.get_string_size(ps, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
				M.draw_text(self, f, Vector2(roundf(sr.position.x + maxf(2.0, (stamp_sz - pw2) * 0.5)), M.text_baseline_y(sr.position.y, stamp_sz, 12)), ps, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
