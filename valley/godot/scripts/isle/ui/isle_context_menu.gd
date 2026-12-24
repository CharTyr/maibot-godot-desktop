extends Control
class_name IsleContextMenu
## Bouncy Icon-Led Click-At-Spot World Action Popup, Hover Tag & S-Tier In-World Price/Fitting Ticket
## (Rounded Millennium Hardware UI):
## - Left-clicking interactable world objects fans compact duotone-icon pills right around the spot.
## - Clicking physical furniture or mannequins in the Management Cabin opens an S-tier floating
##   hardware price / 3-view fitting ticket with a high-contrast dark oscilloscope price readout
##   (>11:1 contrast), exact 2x integer 3-view try-on (front/side/back), recessed balance status pill,
##   and tactile 3D mechanical Coral buy keycap while keeping adjacent displays 1-click comparable.
## - Uses M.KeycapState + mouse_default_cursor_shape (zero cursor stomping by IsleUiRoot!).

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const Maker = preload("res://scripts/valley_character_maker.gd")

signal action_selected(action: Dictionary)
signal menu_closed()
signal ticket_outside_clicked(screen_pos: Vector2)

const POP_ITEM_DUR_S: float = 0.145
const POP_STAGGER_S: float = 0.028
const POSE_TAGS: Array[String] = ["正面", "侧面", "背面"]

var is_open: bool = false
var _actions: Array[Dictionary] = []
var _anchor_pos: Vector2 = Vector2.ZERO
var _flip_below: bool = false
var _panel_rect: Rect2 = Rect2() # Bounding box of ticket or all bouncy pills
var _row_rects: Array[Rect2] = [] # CTA rect for ticket, or per-pill rects for bouncy menu
var _ticket_close_rect: Rect2 = Rect2()
var _ticket_fit_rect: Rect2 = Rect2()
var _ticket_dye_rects: Array[Dictionary] = []
var _hover_row: int = -1
var _pop_elapsed: float = 0.0
var _pop_animating: bool = false
var _ui_tier: int = M.TIER_DESKTOP
var _kstate: M.KeycapState = M.KeycapState.new()

var _ticket: Dictionary = {}

var _hover_text: String = ""
var _hover_icon: String = ""
var _hover_pos: Vector2 = Vector2.ZERO
var _drawn_hover_pos: Vector2 = Vector2(-9999.0, -9999.0)
var _hover_text_w: float = 0.0
var _last_cursor_shape: int = -1


func _ui_to_screen(pt: Vector2) -> Vector2:
	var par := get_parent()
	while par != null:
		if par.has_method("ui_to_screen"):
			return par.call("ui_to_screen", pt) as Vector2
		par = par.get_parent()
	return pt


func _ready() -> void:
	visible = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	set_process(false)
	resized.connect(func() -> void:
		if not is_open:
			return
		_ui_tier = M.ui_tier(size)
		if not _ticket.is_empty():
			_layout_ticket(size)
		elif not _actions.is_empty():
			_layout_bouncy_pills(size)
		queue_redraw()
	)


func _apply_cursor_shape(shape: DisplayServer.CursorShape) -> void:
	var si := int(shape)
	if si == _last_cursor_shape:
		return
	_last_cursor_shape = si
	DisplayServer.cursor_set_shape(shape)


func set_hover_hint(screen_pos: Vector2, label: String, icon_name: String = "") -> void:
	if is_open:
		if not _hover_text.is_empty():
			_hover_text = ""
			_hover_icon = ""
			_hover_text_w = 0.0
			_drawn_hover_pos = Vector2(-9999.0, -9999.0)
			queue_redraw()
		return
	var next_pos := Vector2(roundf(screen_pos.x), roundf(screen_pos.y))
	var text_changed := (_hover_text != label)
	var icon_changed := (_hover_icon != icon_name)
	var pos_changed := (not label.is_empty() and _drawn_hover_pos != next_pos)
	if text_changed:
		_hover_text = label
		_hover_text_w = M.measure_text_px(label, 12) if not label.is_empty() else 0.0
	if icon_changed:
		_hover_icon = icon_name
	_hover_pos = next_pos
	_apply_cursor_shape(DisplayServer.CURSOR_POINTING_HAND if not label.is_empty() else DisplayServer.CURSOR_ARROW)
	if text_changed or icon_changed or pos_changed:
		_drawn_hover_pos = next_pos if not label.is_empty() else Vector2(-9999.0, -9999.0)
		queue_redraw()


func clear_hover_hint() -> void:
	if not _hover_text.is_empty():
		_hover_text = ""
		_hover_icon = ""
		_hover_text_w = 0.0
		_drawn_hover_pos = Vector2(-9999.0, -9999.0)
		_apply_cursor_shape(DisplayServer.CURSOR_ARROW)
		queue_redraw()


func finish_animation_immediately() -> void:
	_pop_elapsed = 2.0
	_pop_animating = false
	set_process(false)
	queue_redraw()


func get_popup_bounds() -> Rect2:
	return _panel_rect


func open_at(screen_pos: Vector2, actions: Array[Dictionary], ticket: Dictionary = {}) -> void:
	if actions.is_empty():
		close_menu()
		return
	clear_hover_hint()
	_actions = actions.duplicate(true)
	_hover_row = -1
	_kstate.reset(self)
	var vs := size
	if vs.x < 64.0:
		vs = Vector2(660.0, 414.0)
	_ui_tier = M.ui_tier(vs)
	_anchor_pos = Vector2(clampf(roundf(screen_pos.x), 14.0, vs.x - 14.0), clampf(roundf(screen_pos.y), 14.0, vs.y - 14.0))
	_ticket = ticket
	if _ticket.is_empty():
		_ticket_close_rect = Rect2()
		_layout_bouncy_pills(vs)
	else:
		_layout_ticket(vs)
	_pop_elapsed = 0.0
	_pop_animating = true
	is_open = true
	mouse_filter = Control.MOUSE_FILTER_PASS
	set_process(true)
	ValleyPocketUiTheme.play_sfx("tab", self)
	queue_redraw()


func ticket_action() -> Dictionary:
	return _actions[0] if not _ticket.is_empty() and not _actions.is_empty() else {}


func update_quote(quote: Dictionary) -> void:
	_ticket.merge(quote, true)
	if quote.has("selected_dye"):
		var nd := int(quote["selected_dye"])
		for i in range(_actions.size()):
			_actions[i]["dye"] = nd
	if not _ticket.is_empty():
		_layout_ticket(size if size.x >= 64.0 else Vector2(660.0, 414.0))
	queue_redraw()


func _ticket_enabled() -> bool:
	return (not _ticket.is_empty()) and String(_ticket.get("status", "")).is_empty()


func _layout_ticket(vs: Vector2) -> void:
	var tier := M.ui_tier(vs)
	var is_tiny := (tier == M.TIER_TINY)
	var fitting := _ticket.has("views")
	var dyes_arr: Array = _ticket.get("dyes", []) as Array
	var has_dyes := fitting and dyes_arr.size() > 0
	var width := (308.0 if is_tiny else 320.0) if fitting else (270.0 if is_tiny else 286.0)
	var height := ((216.0 if is_tiny else 220.0) if has_dyes else (196.0 if is_tiny else 200.0)) if fitting else (136.0 if is_tiny else 142.0)
	width = minf(width, vs.x - 12.0)
	height = minf(height, vs.y - 12.0)
	# Keep neighboring displays clickable when comparing items along a showroom row.
	var gap := 34.0 if vs.y <= 430.0 else 64.0
	var above := _anchor_pos.y - gap - height
	var below := _anchor_pos.y + gap
	var x := _anchor_pos.x - width * 0.5
	var y := above
	if below + height < vs.y - 10.0 and (_anchor_pos.y > vs.y * 0.55 or above < 10.0):
		y = below
	elif above < 10.0:
		x = _anchor_pos.x + gap if _anchor_pos.x < vs.x * 0.5 else _anchor_pos.x - gap - width
		y = _anchor_pos.y - height * 0.5
	var rx := roundf(clampf(x, 6.0, maxf(6.0, vs.x - width - 6.0)))
	var ry := roundf(clampf(y, 6.0, maxf(6.0, vs.y - height - 6.0)))
	_panel_rect = Rect2(rx, ry, width, height)
	_ticket_close_rect = Rect2(_panel_rect.end.x - 10.0 - 22.0, _panel_rect.position.y + 8.0, 22.0, 22.0)
	var cta_h := 28.0 if fitting else 30.0
	var cta_y := _panel_rect.end.y - 9.0 - cta_h
	var has_fit_jump := fitting and (_ticket.get("on_open_fitting", Callable()) is Callable) and (_ticket.get("on_open_fitting", Callable()) as Callable).is_valid()
	if fitting and _actions.size() >= 2:
		var prim_w := 82.0 if is_tiny else 88.0
		var sec_w := 48.0 if is_tiny else 56.0
		var fit_w := 44.0 if is_tiny else 48.0
		var prim_r := Rect2(_panel_rect.end.x - 10.0 - prim_w, cta_y, prim_w, cta_h)
		var sec_r := Rect2(prim_r.position.x - 4.0 - sec_w, cta_y, sec_w, cta_h)
		_row_rects = [prim_r, sec_r]
		_ticket_fit_rect = Rect2(sec_r.position.x - 4.0 - fit_w, cta_y, fit_w, cta_h) if has_fit_jump else Rect2()
	else:
		var cta_w := 92.0 if is_tiny else 98.0
		_row_rects = [Rect2(_panel_rect.end.x - 10.0 - cta_w, cta_y, cta_w, cta_h)]
		_ticket_fit_rect = Rect2()
	_ticket_dye_rects.clear()
	if has_dyes:
		var sw_sz := 16.0
		var sw_gap := 5.0
		var sw_y := cta_y - 6.0 - sw_sz
		var tot_sw := float(dyes_arr.size()) * sw_sz + float(maxi(0, dyes_arr.size() - 1)) * sw_gap
		var sx0 := roundf(_panel_rect.position.x + (_panel_rect.size.x - tot_sw) * 0.5)
		for di in range(dyes_arr.size()):
			_ticket_dye_rects.append({"dye": int(dyes_arr[di]), "rect": Rect2(sx0 + float(di) * (sw_sz + sw_gap), sw_y, sw_sz, sw_sz)})


func _draw_ticket(f: Font) -> void:
	var r := _panel_rect
	var x := r.position.x
	var y := r.position.y
	var t := clampf(_pop_elapsed / POP_ITEM_DUR_S, 0.0, 1.0)
	var dy_pop := roundf(6.0 * pow(1.0 - t, 3.0))
	draw_set_transform(Vector2(0.0, dy_pop), 0.0)

	# Layer 1: Molded Millennium Hardware Chassis
	M.draw_chassis(self, r, true, M.COL_PANEL)

	var status := String(_ticket.get("status", ""))
	var enabled := status.is_empty()
	var affordable := (status != "余额不足" and status != "已售罄")

	# Header Row: [New pill if new] [Item Name] --- [Dark Oscilloscope Price Readout] [x]
	var raw_name := String(_ticket.get("name", ""))
	var is_new := raw_name.begins_with("新到 · ")
	var clean_name := raw_name.substr(5) if is_new else raw_name

	var price_str := String(_ticket.get("price", ""))
	var price_w := clampf(M.measure_text_px(price_str, 12) + 34.0, 82.0, 136.0)
	var price_r := Rect2(_ticket_close_rect.position.x - price_w - 6.0, y + 8.0, price_w, 22.0)
	M.draw_price_tag(self, price_r, price_str, affordable, true, true)
	M.draw_icon_keycap(self, _ticket_close_rect, "close", "", "normal", _kstate.is_pressed("close"), _kstate.is_hovered("close"))

	var title_x := x + 10.0
	if is_new:
		var nb_r := Rect2(title_x, y + 10.0, 30.0, 18.0)
		M._draw_round_box(self, nb_r, M.COL_ON, M.COL_ON_SIDE, 1, 4)
		M.draw_text(self, f, Vector2(nb_r.position.x, M.text_baseline_y(nb_r.position.y, nb_r.size.y, 12)), "新到", HORIZONTAL_ALIGNMENT_CENTER, nb_r.size.x, 12, M.COL_ON_INK)
		title_x = nb_r.end.x + 4.0
	var slot_badge := String(_ticket.get("slot_badge", ""))
	if not slot_badge.is_empty():
		var sb_r := Rect2(title_x, y + 10.0, 32.0, 18.0)
		M._draw_round_box(self, sb_r, Color("#EFE9DA"), Color("#C6BBA4"), 1, 4)
		M.draw_text(self, f, Vector2(sb_r.position.x, M.text_baseline_y(sb_r.position.y, sb_r.size.y, 12)), slot_badge, HORIZONTAL_ALIGNMENT_CENTER, sb_r.size.x, 12, M.COL_SCREEN_DIM)
		title_x = sb_r.end.x + 4.0
	var title_max_w := maxf(32.0, price_r.position.x - title_x - 6.0)
	M.draw_text(self, f, Vector2(title_x, M.text_baseline_y(y + 8.0, 22.0, 12)), M.fit_text_px(clean_name, title_max_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, M.COL_INK_DEEP)

	# Layer 2: Recessed Dot-Matrix LCD Display Well
	var well_bot_pad := 105.0 if not _ticket_dye_rects.is_empty() else 83.0
	var well := Rect2(x + 8.0, y + 35.0, r.size.x - 16.0, r.size.y - well_bot_pad)
	M.draw_lcd_screen(self, well, false, true)
	if _ticket.has("views"):
		var views_arr: Array = _ticket.get("views", []) as Array
		var col_w := floorf((well.size.x - 4.0) / 3.0)
		for i in range(mini(3, views_arr.size())):
			var cell_x := well.position.x + 2.0 + float(i) * col_w
			if i > 0:
				M.draw_hairline(self, cell_x, well.position.y + 8.0, well.size.y - 16.0, true, M.COL_RULE)
			var tex := views_arr[i] as Texture2D
			if tex != null:
				# Strict 2x integer magnification for 48x46 character views -> 96x92 crisp pixels!
				var dims := tex.get_size() * 2.0
				var img_y := roundf(well.position.y + (well.size.y - 16.0 - dims.y) * 0.5)
				var img_x := roundf(cell_x + (col_w - dims.x) * 0.5)
				draw_texture_rect(tex, Rect2(Vector2(img_x, img_y), dims), false)
			if i < POSE_TAGS.size():
				M.draw_text(self, f, Vector2(cell_x, well.end.y - 4.0), POSE_TAGS[i], HORIZONTAL_ALIGNMENT_CENTER, col_w, 12, M.COL_SCREEN_DIM)
	else:
		var fp: Vector2i = _ticket.get("footprint", Vector2i(1, 1)) as Vector2i
		var grid_area := Rect2(well.position.x + 8.0, well.position.y + 6.0, 68.0, well.size.y - 12.0)
		M._draw_round_box(self, grid_area, Color("#F3EFE2"), M.COL_RULE, 1, 5)
		var step := minf(11.0, floorf(minf(grid_area.size.x - 10.0, grid_area.size.y - 10.0) / float(maxi(1, maxi(fp.x, fp.y)))))
		var gw := float(fp.x) * step
		var gh := float(fp.y) * step
		var top := Vector2(roundf(grid_area.position.x + (grid_area.size.x - gw) * 0.5), roundf(grid_area.position.y + (grid_area.size.y - gh) * 0.5))
		for col_i in range(fp.x):
			for row_i in range(fp.y):
				var tr := Rect2(top + Vector2(float(col_i) * step, float(row_i) * step), Vector2(step - 1.0, step - 1.0))
				draw_rect(tr, Color("#569B78"), true)
				draw_rect(Rect2(tr.position.x, tr.position.y, tr.size.x, 1.0), Color("#8BD4A8"), true)
		var info_x := grid_area.end.x + 12.0
		var info_w := maxf(40.0, well.end.x - info_x - 8.0)
		var dim_s := String(_ticket.get("dimensions", ""))
		M.draw_text(self, f, Vector2(info_x, well.position.y + 22.0), M.fit_text_px(dim_s, info_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, M.COL_INK_DEEP)
		var sub_s := "已售罄 · 明日补货" if status == "已售罄" else "实物现购 · 即刻收入口袋"
		M.draw_text(self, f, Vector2(info_x, well.position.y + 40.0), M.fit_text_px(sub_s, info_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, M.COL_DANGER if status == "已售罄" else M.COL_SCREEN_DIM)

	# Optional Dye Swatch Beans for Wearable Mannequins
	if not _ticket_dye_rects.is_empty():
		var sel_dye := int(_ticket.get("selected_dye", 0))
		var owned_dyes: Array = _ticket.get("owned_dyes", []) as Array
		for si in range(_ticket_dye_rects.size()):
			var sd := _ticket_dye_rects[si]
			var dv := clampi(int(sd["dye"]), 0, Maker.DYES.size() - 1)
			var sr := sd["rect"] as Rect2
			var dcol := Color("#D8CEBE")
			if dv > 0 and dv < Maker.RAMPS.size() and not (Maker.RAMPS[dv] as Array).is_empty():
				var hex_i := int((Maker.RAMPS[dv] as Array)[2])
				dcol = Color.hex((hex_i << 8) | 255)
			var is_sel := (dv == sel_dye)
			var is_hov := _kstate.is_hovered("tdye_%d" % si)
			var rim := M.COL_HOT if is_sel else (M.COL_INK_DEEP if is_hov else M.COL_LINE)
			M._draw_round_box(self, sr, dcol, rim, 2 if is_sel else 1, 5)
			if owned_dyes.has(dv):
				draw_rect(Rect2(sr.end.x - 5.0, sr.position.y + 2.0, 3.0, 3.0), Color("#3E9A64"), true)

	# Footer: High-Contrast Balance Pill + Optional Store-Only Keycap + Tactile Coral Buy Keycap
	var button := _row_rects[0]
	var left_btn := _ticket_fit_rect if _ticket_fit_rect.has_area() else (_row_rects[1] if _row_rects.size() >= 2 else button)
	if _ticket_fit_rect.has_area():
		M.draw_icon_keycap(self, _ticket_fit_rect, "", "混搭", "normal", _kstate.is_pressed("fit_jump"), _kstate.is_hovered("fit_jump"))
	var bal_raw := String(_ticket.get("balance", ""))
	var bal_text := "展品已被买走" if status == "已售罄" else ("已收入衣柜" if status == "已拥有" else bal_raw)
	var bal_w := maxf(40.0, left_btn.position.x - (x + 10.0) - 6.0)
	var bal_r := Rect2(x + 10.0, button.position.y + 2.0, bal_w, button.size.y - 4.0)
	if enabled:
		M.draw_badge_pill(self, bal_r, "coin", bal_text, Color("#EDF6EE"), Color("#A9D2B2"), M.COL_ACCENT_TEXT, false)
	else:
		M.draw_badge_pill(self, bal_r, "alert", bal_text, Color("#FCECE8"), Color("#DDA092"), M.COL_DANGER, false)
	if _row_rects.size() >= 2:
		var sec_r := _row_rects[1]
		var sec_prs := enabled and _kstate.is_pressed("row_1")
		var sec_hov := enabled and (_kstate.is_hovered("row_1") or _hover_row == 1)
		var sec_lbl := "入柜" if sec_r.size.x < 62.0 else "收入衣柜"
		M.draw_icon_keycap(self, sec_r, "", sec_lbl, "normal" if enabled else "locked", sec_prs, sec_hov)
	var cta_pressed := enabled and _kstate.is_pressed("row_0")
	var cta_hovered := enabled and (_kstate.is_hovered("row_0") or _hover_row == 0)
	var prim_lbl := ("穿上买下" if _row_rects.size() >= 2 else "买下") if enabled else status
	M.draw_icon_keycap(self, button, ("shirt" if _row_rects.size() >= 2 else "bag") if enabled else "", prim_lbl, "coral" if enabled else "locked", cta_pressed, cta_hovered)
	draw_set_transform(Vector2.ZERO, 0.0)


func _layout_bouncy_pills(vs: Vector2) -> void:
	_row_rects.clear()
	var n := _actions.size()
	var is_tiny := (_ui_tier == M.TIER_TINY)
	var pill_h := 26.0 if is_tiny else 28.0
	var gap_x := 6.0 if is_tiny else 7.0
	var gap_y := 6.0
	var pad_edge := 10.0
	var max_row_w := vs.x - pad_edge * 2.0

	var widths: Array[float] = []
	for act in _actions:
		var lbl := String(act.get("label", "前往"))
		var tw := M.measure_text_px(lbl, 12)
		var cap := 180.0 if is_tiny else 224.0
		var pw := roundf(clampf(tw + 32.0, 62.0 if is_tiny else 68.0, cap))
		widths.append(pw)

	var rows: Array[Array] = []
	var cur_row: Array[int] = []
	var cur_w := 0.0
	var max_per_row := 3 if is_tiny else 4
	for i in range(n):
		var add_w := widths[i] + (gap_x if not cur_row.is_empty() else 0.0)
		if not cur_row.is_empty() and (cur_row.size() >= max_per_row or cur_w + add_w > max_row_w):
			rows.append(cur_row)
			cur_row = [i]
			cur_w = widths[i]
		else:
			cur_row.append(i)
			cur_w += add_w
	if not cur_row.is_empty():
		rows.append(cur_row)

	var total_h := float(rows.size()) * pill_h + float(maxi(0, rows.size() - 1)) * gap_y
	var arch_px := 5.0 if (rows.size() == 1 and n >= 2 and n <= 4) else 0.0
	var clearance := 16.0 if is_tiny else 18.0
	var top_safe := 42.0 if is_tiny else 50.0
	_flip_below = (_anchor_pos.y - clearance - total_h - arch_px < top_safe)

	var base_y := 0.0
	if _flip_below:
		base_y = clampf(_anchor_pos.y + clearance, pad_edge, maxf(pad_edge, vs.y - total_h - arch_px - pad_edge))
	else:
		base_y = clampf(_anchor_pos.y - clearance - total_h, pad_edge + arch_px, maxf(pad_edge, vs.y - total_h - pad_edge))

	_row_rects.resize(n)
	var bounds := Rect2()
	var has_b := false
	for r_idx in range(rows.size()):
		var r_ids: Array = rows[r_idx]
		var rw := 0.0
		for k in range(r_ids.size()):
			rw += widths[int(r_ids[k])]
			if k > 0:
				rw += gap_x
		var start_x := roundf(clampf(_anchor_pos.x - rw * 0.5, pad_edge, maxf(pad_edge, vs.x - rw - pad_edge)))
		var ry := roundf(base_y + float(r_idx) * (pill_h + gap_y))
		var x_cur := start_x
		var r_cnt := r_ids.size()
		for k in range(r_cnt):
			var idx := int(r_ids[k])
			var arch_off := 0.0
			if arch_px > 0.0 and r_cnt >= 3:
				var norm := absf((float(k) - float(r_cnt - 1) * 0.5) / maxf(1.0, float(r_cnt - 1) * 0.5))
				var lift := roundf((1.0 - norm * norm) * arch_px)
				arch_off = lift if _flip_below else -lift
			var rect := Rect2(x_cur, ry + arch_off, widths[idx], pill_h)
			_row_rects[idx] = rect
			if not has_b:
				bounds = rect
				has_b = true
			else:
				bounds = bounds.merge(rect)
			x_cur += widths[idx] + gap_x
	_panel_rect = bounds.grow(2.0) if has_b else Rect2()


func close_menu(play_sfx: bool = false) -> void:
	if not is_open:
		return
	if play_sfx:
		ValleyPocketUiTheme.play_sfx("close", self)
	is_open = false
	_pop_animating = false
	set_process(false)
	_kstate.reset(self)
	if not _ticket.is_empty():
		_apply_cursor_shape(DisplayServer.CURSOR_ARROW)
	_ticket = {}
	_ticket_close_rect = Rect2()
	_ticket_fit_rect = Rect2()
	_ticket_dye_rects.clear()
	_actions.clear()
	_row_rects.clear()
	_hover_row = -1
	_panel_rect = Rect2()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	menu_closed.emit()
	queue_redraw()


func _process(delta: float) -> void:
	if not is_open or not _pop_animating:
		set_process(false)
		return
	_pop_elapsed += delta
	var total_dur := POP_ITEM_DUR_S + float(maxi(0, _actions.size() - 1)) * POP_STAGGER_S + 0.04
	if _pop_elapsed >= total_dur:
		_pop_animating = false
		set_process(false)
	queue_redraw()


func _collect_hit_rects() -> Dictionary:
	var hits: Dictionary = {}
	if not _ticket.is_empty():
		if _ticket_close_rect.has_area():
			hits["close"] = _ticket_close_rect
		if _ticket_fit_rect.has_area():
			hits["fit_jump"] = _ticket_fit_rect
		for di in range(_ticket_dye_rects.size()):
			hits["tdye_%d" % di] = _ticket_dye_rects[di]["rect"] as Rect2
		if _ticket_enabled():
			for ri in range(_row_rects.size()):
				hits["row_%d" % ri] = _row_rects[ri]
		return hits
	for i in range(_row_rects.size()):
		if i < _actions.size() and not bool(_actions[i].get("disabled", false)):
			hits["row_%d" % i] = _row_rects[i]
	return hits


func _consume_event() -> void:
	var vp := get_viewport()
	if vp != null:
		vp.set_input_as_handled()


func _input(event: InputEvent) -> void:
	if not is_open:
		return
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		var kc := (event as InputEventKey).keycode
		if kc == KEY_ESCAPE:
			close_menu(true)
			_consume_event()
			return
		if (kc == KEY_ENTER or kc == KEY_KP_ENTER) and not _ticket.is_empty():
			if not _ticket_enabled():
				ValleyPocketUiTheme.play_sfx("deny", self)
			elif not _actions.is_empty():
				var chosen_k := _actions[0].duplicate(true)
				close_menu(false)
				action_selected.emit(chosen_k)
			_consume_event()
			return
	_kstate.update(self, event, _collect_hit_rects())
	if event is InputEventMouseMotion:
		var mp := (event as InputEventMouseMotion).position
		var nh := -1
		for i in range(_row_rects.size()):
			if _row_rects[i].has_point(mp):
				nh = i
				break
		if not _ticket.is_empty() and not _ticket_enabled():
			nh = -1
		elif _ticket.is_empty() and nh >= 0 and nh < _actions.size() and bool(_actions[nh].get("disabled", false)):
			nh = -1
		if nh != _hover_row:
			_hover_row = nh
			if nh >= 0:
				ValleyPocketUiTheme.play_sfx("hover", self)
			queue_redraw()
	elif event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_WHEEL_LEFT, MOUSE_BUTTON_WHEEL_RIGHT]:
			_consume_event()
			return
		var mp := mb.position
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if not _ticket.is_empty():
				for di in range(_ticket_dye_rects.size()):
					if (_ticket_dye_rects[di]["rect"] as Rect2).has_point(mp):
						var picked_dye := int(_ticket_dye_rects[di]["dye"])
						var cb: Variant = _ticket.get("on_dye_select", Callable())
						if cb is Callable and (cb as Callable).is_valid():
							(cb as Callable).call(picked_dye)
						ValleyPocketUiTheme.play_sfx("press", self)
						_consume_event()
						return
			if not _ticket.is_empty() and _ticket_fit_rect.has_area() and _ticket_fit_rect.has_point(mp):
				var fit_cb: Variant = _ticket.get("on_open_fitting", Callable())
				var cur_d := int(_ticket.get("selected_dye", 0))
				close_menu(false)
				if fit_cb is Callable and (fit_cb as Callable).is_valid():
					(fit_cb as Callable).call(cur_d)
				_consume_event()
				return
			if not _ticket.is_empty() and _ticket_close_rect.has_area() and _ticket_close_rect.has_point(mp):
				close_menu(true)
				_consume_event()
				return
			for i in range(_row_rects.size()):
				if _row_rects[i].has_point(mp):
					if not _ticket.is_empty() and not _ticket_enabled():
						ValleyPocketUiTheme.play_sfx("deny", self)
						_consume_event()
						return
					if _ticket.is_empty() and i < _actions.size() and bool(_actions[i].get("disabled", false)):
						ValleyPocketUiTheme.play_sfx("deny", self)
						_consume_event()
						return
					var chosen := _actions[i].duplicate(true)
					if _ticket.is_empty():
						ValleyPocketUiTheme.play_sfx("confirm", self)
					close_menu(false)
					action_selected.emit(chosen)
					_consume_event()
					return
			if not _ticket.is_empty():
				_consume_event()
				if not _panel_rect.has_point(mp):
					close_menu(false)
					ticket_outside_clicked.emit(_ui_to_screen(mp))
				return
		close_menu(true)
		if mb.button_index == MOUSE_BUTTON_LEFT or mb.button_index == MOUSE_BUTTON_RIGHT:
			_consume_event()


static func _ease_out_back(t: float) -> float:
	var c1 := 1.85
	var c3 := c1 + 1.0
	var x := clampf(t, 0.0, 1.0) - 1.0
	return 1.0 + c3 * x * x * x + c1 * x * x


func _draw() -> void:
	var f := M.get_body_font()
	if f == null:
		return
	# 1. Unobtrusive floating hover tag above cursor when hovering an interactable world object
	if not is_open and not _hover_text.is_empty():
		var tw := _hover_text_w if _hover_text_w > 0.0 else M.measure_text_px(_hover_text, 12)
		var has_ic := not _hover_icon.is_empty()
		var pad_extra := 30.0 if has_ic else 16.0
		var vs := size
		var max_pw := maxf(80.0, vs.x - 16.0)
		var pw := roundf(minf(max_pw, tw + pad_extra))
		var ph := 22.0
		var hx := roundf(clampf(_hover_pos.x - pw * 0.5, 8.0, maxf(8.0, vs.x - pw - 8.0)))
		var hy := roundf(clampf(_hover_pos.y - 30.0, 8.0, maxf(8.0, vs.y - ph - 8.0)))
		var hr := Rect2(hx, hy, pw, ph)
		M._draw_round_box(self, Rect2(hx + 1.0, hy + 2.0, pw, ph), M.COL_FLOAT_SHADOW, Color(0, 0, 0, 0), 0, 5)
		M.draw_lcd_screen(self, hr, false, false)
		var tx := hx + 8.0
		if has_ic:
			var ic := M.get_duotone_icon(_hover_icon, 12, false)
			if ic != null:
				draw_texture_rect(ic, Rect2(hx + 6.0, hy + 5.0, 12.0, 12.0), false)
			tx = hx + 22.0
		var disp_hover := M.fit_text_px(_hover_text, maxf(24.0, pw - pad_extra + 2.0), 12)
		M.draw_text(self, f, Vector2(tx, M.text_baseline_y(hy, ph, 12)), disp_hover, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, M.COL_INK_DEEP)
		return

	if not is_open or _actions.is_empty():
		return

	if not _ticket.is_empty():
		_draw_ticket(f)
		return

	# 2. Crisp warm click-origin beacon dot right at the clicked object
	var dot_u := clampf(_pop_elapsed / 0.12, 0.0, 1.0)
	var dot_r := roundf(4.0 * _ease_out_back(dot_u))
	if dot_r >= 2.0:
		var a := _anchor_pos
		draw_rect(Rect2(a.x - dot_r + 1.0, a.y - dot_r + 1.0, dot_r * 2.0, dot_r * 2.0), M.COL_FLOAT_SHADOW, true)
		M._draw_chamfer_rect(self, a.x - dot_r, a.y - dot_r, dot_r * 2.0, dot_r * 2.0, 1.0, M.COL_HOT)
		draw_rect(Rect2(a.x - dot_r + 2.0, a.y - dot_r + 2.0, maxf(2.0, dot_r * 2.0 - 4.0), maxf(2.0, dot_r * 2.0 - 4.0)), M.COL_SCREEN, true)

	# 3. Staggered Pixel-Locked Spring-Bouncing Rounded Millennium Icon Pills (ZERO width squish!)
	for i in range(_actions.size()):
		var act := _actions[i]
		var target_r := _row_rects[i]
		var raw_u := clampf((_pop_elapsed - float(i) * POP_STAGGER_S) / POP_ITEM_DUR_S, 0.0, 1.0)
		if raw_u <= 0.001:
			continue
		var is_settled := (raw_u >= 1.0)
		var b_val := 1.0 if is_settled else _ease_out_back(raw_u)
		var is_dis := bool(act.get("disabled", false))
		var rk := "row_%d" % i
		var is_hov := (not is_dis) and (_kstate.is_hovered(rk) or i == _hover_row)
		var is_prs := (not is_dis) and _kstate.is_pressed(rk)
		var hov_lift := (-2.0 if not _flip_below else 2.0) if (is_hov and not is_prs and is_settled) else 0.0

		var tgt_c := target_r.get_center() + Vector2(0.0, hov_lift)
		var cur_c := tgt_c if is_settled else _anchor_pos.lerp(tgt_c, clampf(b_val, 0.0, 1.08))
		var r := Rect2(roundf(cur_c.x - target_r.size.x * 0.5), roundf(cur_c.y - target_r.size.y * 0.5), target_r.size.x, target_r.size.y)

		M._draw_round_box(self, Rect2(r.position.x + 1.0, r.position.y + 2.0, r.size.x, r.size.y), M.COL_FLOAT_SHADOW, Color(0, 0, 0, 0), 0, 6)
		var tone := "locked" if is_dis else ("coral" if (is_hov and i == 0) else ("mint" if is_hov else "normal"))
		var face := M.draw_keycap(self, r, tone, is_prs, is_hov)

		var ic_name := String(act.get("icon", "pin"))
		var ic := M.get_duotone_icon(ic_name, 12, is_dis)
		var ic_y := roundf(face.position.y + (face.size.y - 12.0) * 0.5)
		if ic != null:
			draw_texture_rect(ic, Rect2(face.position.x + 6.0, ic_y, 12.0, 12.0), false)
		var lbl := M.fit_text_px(String(act.get("label", "前往")), face.size.x - 24.0, 12)
		var ink := M.COL_SCREEN_DIM if is_dis else (M.COL_HOT_INK if (is_hov and i == 0) else (M.COL_ON_INK if is_hov else M.COL_INK_DEEP))
		M.draw_text(self, f, Vector2(face.position.x + 21.0, M.text_baseline_y(face.position.y, face.size.y, 12)), lbl, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, ink)
