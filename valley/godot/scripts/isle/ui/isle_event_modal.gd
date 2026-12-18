extends Control
class_name IsleEventModal
## Cozy Rounded MaiValley Seasonal Festival Modal (M8).
## 3-tier responsive zero-overflow geometry:
##   - Tier L (1320x828): 784 x 496
##   - Tier M ( 800x500): 736 x 458
##   - Tier S ( 540x360): 512 x 334
## Warm rounded pillow cards, festive pennant bunting, content-driven proportional 3D thumbnails
## & pixel pattern swatches, paginated multi-row Derby gallery, full 10-villager responsive grids,
## cross-year effective state binding, and pairwise zero-overlap layout audit across all 9 events.

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const IsleSeasonalEventsScript = preload("res://scripts/isle/facilities/isle_seasonal_events.gd")

signal closed()
signal start_derby_requested(kind: String)
signal redeem_swag_requested(kind: String)
signal empty_derby_box_requested(kind: String, mode: String)
signal draw_raffle_requested()
signal set_firework_queue_requested(slots: Array)
signal trade_pumpkin_requested(target_id: String, give_item_id: String)
signal submit_harvest_course_requested(course_id: String)
signal barter_feast_requested(villager_id: String)
signal claim_winter_sack_requested()
signal deliver_winter_gift_requested(villager_id: String)
signal claim_dec25_stocking_requested()
signal claim_nye_pack_requested()
signal buy_nye_hat_requested()
signal claim_nye_toast_requested()
signal claim_spring_envelope_requested()
signal greet_spring_villager_requested(villager_id: String)
signal draw_spring_fair_requested()

var db: Variant = null
var seasonal_events: Variant = null
var clock: Variant = null
var wallet: Variant = null
var pockets: Variant = null
var designs: Variant = null
var villagers: Variant = null
var thumb_baker: Variant = null

var is_open: bool = false
var active_event_id: String = "fishing_tourney"
var active_subtab: int = 0 # Fireworks: 0=Raffle, 1=Custom Queue
var selected_course_idx: int = 0
var _draft_fw_queue: Array[int] = [0]

# Pager state (Derby catch gallery, Fireworks custom designs, 10-villager compact roster)
var _derby_page: int = 0
var _fw_design_page: int = 0
var _roster_page: int = 0

# In-modal visible result feedback strip (solves HUD modal_blocking hiding toast!)
var _fb_text: String = ""
var _fb_ok: bool = true
var _fb_item_id: String = ""
var _fb_ttl: float = 0.0
var _hover_pos: Vector2 = Vector2(-9999.0, -9999.0)

var _tier: int = 2 # 0=S (540x360), 1=M (800x500), 2=L (1320x828)
var _panel_rect: Rect2 = Rect2()
var _close_rect: Rect2 = Rect2()
var _strip_rect: Rect2 = Rect2()
var _feedback_rect: Rect2 = Rect2()
var _left_lcd_r: Rect2 = Rect2()
var _right_lcd_r: Rect2 = Rect2()
var _cta_rect: Rect2 = Rect2()
var _sec_btn1_rect: Rect2 = Rect2()
var _sec_btn2_rect: Rect2 = Rect2()
var _sec_btn3_rect: Rect2 = Rect2()
var _tab_rects: Array[Rect2] = []
var _queue_strip_rect: Rect2 = Rect2()
var _item_rects: Array[Dictionary] = []
var _derby_box_card_r: Rect2 = Rect2()
var _derby_per_page: int = 10
var _roster_per_page: int = 10
var _fw_per_page: int = 8
var _live_tick_accum: float = 0.0


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)


func setup(
	p_db: Variant,
	p_sev: Variant,
	p_clock: Variant,
	p_wallet: Variant,
	p_pockets: Variant,
	p_designs: Variant,
	p_villagers: Variant,
	p_baker: Variant = null
) -> void:
	db = p_db
	seasonal_events = p_sev
	clock = p_clock
	wallet = p_wallet
	pockets = p_pockets
	designs = p_designs
	villagers = p_villagers
	thumb_baker = p_baker


func set_feedback(ok: bool, text: String, item_id: String = "", _delivered_to: String = "") -> void:
	_fb_ok = ok
	_fb_text = text
	_fb_item_id = item_id
	_fb_ttl = 6.5
	queue_redraw()


func clear_feedback() -> void:
	_fb_text = ""
	_fb_item_id = ""
	_fb_ttl = 0.0


func open_modal(p_event_id: String = "", p_subtab: int = 0) -> void:
	if not p_event_id.is_empty():
		active_event_id = p_event_id
	elif seasonal_events != null and clock != null:
		var ev_now: Dictionary = seasonal_events.call("evaluate_active_event", clock, db) as Dictionary
		var eid := String(ev_now.get("id", ""))
		if not eid.is_empty():
			active_event_id = eid
		elif bool(ev_now.get("dec25_stocking_window", false)):
			active_event_id = "winter_gift_eve"
	active_subtab = clampi(p_subtab, 0, 1)
	selected_course_idx = 0
	_derby_page = 0
	_fw_design_page = 0
	_roster_page = 0
	clear_feedback()
	_draft_fw_queue.clear()
	if seasonal_events != null and seasonal_events.get("firework_queue") is Array:
		for si in (seasonal_events.get("firework_queue") as Array):
			_draft_fw_queue.append(int(si))
	if _draft_fw_queue.is_empty() and designs != null and designs.get("slots") is Array and not (designs.get("slots") as Array).is_empty():
		_draft_fw_queue = [0]
	is_open = true
	visible = true
	_compute_layout()
	IsleMotionScript.animate_modal_open(self)
	queue_redraw()


func close_modal() -> void:
	if not is_open:
		return
	is_open = false
	IsleMotionScript.animate_modal_close(self, func() -> void: closed.emit())


func _process(delta: float) -> void:
	if not is_open or not visible:
		return
	if _fb_ttl > 0.0:
		_fb_ttl = maxf(0.0, _fb_ttl - delta)
		if _fb_ttl <= 0.0:
			clear_feedback()
			queue_redraw()
	if active_event_id in ["nye_countdown", "fishing_tourney", "bug_off"]:
		_live_tick_accum += delta
		if _live_tick_accum >= 0.35:
			_live_tick_accum = 0.0
			queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	if event is InputEventMouseMotion:
		_hover_pos = (event as InputEventMouseMotion).position
		queue_redraw()
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			if handle_click(mb.position):
				accept_event()


func _input(event: InputEvent) -> void:
	if not is_open:
		return
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		if (event as InputEventKey).keycode == KEY_ESCAPE:
			close_modal()
			var vp := get_viewport()
			if vp != null:
				vp.set_input_as_handled()


func get_panel_rect() -> Rect2:
	_compute_layout()
	return _panel_rect


func get_item_rects() -> Array[Dictionary]:
	_compute_layout()
	return _item_rects.duplicate(true)


func get_page_index(which: String) -> int:
	match which:
		"derby": return _derby_page
		"fw_design": return _fw_design_page
		"roster": return _roster_page
	return 0


func get_button_rect(btn_id: String) -> Rect2:
	_compute_layout()
	match btn_id:
		"close": return _close_rect
		"cta": return _cta_rect
		"sec1": return _sec_btn1_rect
		"sec2": return _sec_btn2_rect
		"sec3": return _sec_btn3_rect
		"tab0": return _tab_rects[0] if _tab_rects.size() > 0 else Rect2()
		"tab1": return _tab_rects[1] if _tab_rects.size() > 1 else Rect2()
	for ir in _item_rects:
		var k := String(ir.get("kind", ""))
		var pid := String(ir.get("pager", ""))
		if btn_id == "%s_%s" % [pid, k]:
			return ir["rect"] as Rect2
	return Rect2()


func _ordered_roster_ids() -> Array[String]:
	var out: Array[String] = []
	if villagers == null or not (villagers.get("roster") is Dictionary):
		return out
	var ros_d: Dictionary = villagers.get("roster") as Dictionary
	var others: Array[String] = []
	for starter in ["starter_uchi", "starter_jock"]:
		if ros_d.has(starter):
			out.append(starter)
	for vk in ros_d.keys():
		var sv := String(vk)
		if not out.has(sv):
			others.append(sv)
	others.sort()
	for o in others:
		out.append(o)
	return out


func _current_ev_info() -> Dictionary:
	if seasonal_events != null and clock != null:
		return seasonal_events.call("evaluate_active_event", clock, db) as Dictionary
	return {}


func _effective_harvest_done(ev: Dictionary) -> Array:
	if seasonal_events == null:
		return []
	var gy := int(ev.get("year", 2026))
	if seasonal_events.has_method("get_effective_harvest_courses_done"):
		return seasonal_events.call("get_effective_harvest_courses_done", gy) as Array
	return (seasonal_events.get("harvest_courses_done") as Array) if (seasonal_events.get("harvest_courses_done") is Array) else []


func _effective_winter_delivered(ev: Dictionary) -> Array:
	if seasonal_events == null:
		return []
	var gy := int(ev.get("year", 2026))
	if seasonal_events.has_method("get_effective_winter_delivered_vids"):
		return seasonal_events.call("get_effective_winter_delivered_vids", gy) as Array
	return (seasonal_events.get("winter_delivered_vids") as Array) if (seasonal_events.get("winter_delivered_vids") is Array) else []


func _effective_spring_greeted(ev: Dictionary) -> Array:
	if seasonal_events == null:
		return []
	var ly := int(ev.get("lunar_year", int(ev.get("year", 2026))))
	if seasonal_events.has_method("get_effective_spring_greeted_vids"):
		return seasonal_events.call("get_effective_spring_greeted_vids", ly) as Array
	return (seasonal_events.get("spring_greeted_vids") as Array) if (seasonal_events.get("spring_greeted_vids") is Array) else []


func _add_pager_rects(pager_id: String, right_edge_x: float, top_y: float, page_idx: int, page_cnt: int) -> void:
	if page_cnt <= 1:
		return
	var bw := 22.0 if _tier >= 1 else 18.0
	var bh := 18.0 if _tier >= 1 else 16.0
	var lbl_w := 30.0 if _tier >= 1 else 26.0
	var next_r := Rect2(right_edge_x - bw, top_y, bw, bh)
	var prev_r := Rect2(next_r.position.x - lbl_w - bw, top_y, bw, bh)
	_item_rects.append({"kind": "page_prev", "pager": pager_id, "page_idx": page_idx, "page_cnt": page_cnt, "rect": prev_r})
	_item_rects.append({"kind": "page_next", "pager": pager_id, "page_idx": page_idx, "page_cnt": page_cnt, "rect": next_r})


func _draw_pager_for(f: Font, pager_id: String) -> void:
	var prev_r := Rect2()
	var next_r := Rect2()
	var page_idx := 0
	var page_cnt := 1
	for ir in _item_rects:
		if String(ir.get("pager", "")) != pager_id:
			continue
		if String(ir.get("kind", "")) == "page_prev":
			prev_r = ir["rect"] as Rect2
			page_idx = int(ir.get("page_idx", 0))
			page_cnt = int(ir.get("page_cnt", 1))
		elif String(ir.get("kind", "")) == "page_next":
			next_r = ir["rect"] as Rect2
	if prev_r.size.x <= 0.0 or next_r.size.x <= 0.0:
		return
	M.draw_icon_keycap(self, prev_r, "", "<", "normal", false, prev_r.has_point(_hover_pos))
	M.draw_icon_keycap(self, next_r, "", ">", "normal", false, next_r.has_point(_hover_pos))
	var mid_x := prev_r.end.x
	var mid_w := next_r.position.x - prev_r.end.x
	M.draw_text(self, f, Vector2(mid_x, prev_r.position.y + prev_r.size.y * 0.5 + 4.5), "%d/%d" % [page_idx + 1, page_cnt], HORIZONTAL_ALIGNMENT_CENTER, mid_w, 12, M.COL_ACCENT_TEXT)


func _rects_overlap(a: Rect2, b: Rect2) -> bool:
	if a.size.x <= 0.5 or a.size.y <= 0.5 or b.size.x <= 0.5 or b.size.y <= 0.5:
		return false
	return a.grow(-0.5).intersects(b.grow(-0.5))


func get_layout_audit() -> Dictionary:
	_compute_layout()
	var vp := Rect2(Vector2.ZERO, size)
	var rects: Array[Rect2] = [
		Rect2(_panel_rect.position, _panel_rect.size + Vector2(4.0, 4.0)),
		_close_rect,
		_strip_rect,
		_left_lcd_r,
		_right_lcd_r,
		_cta_rect,
	]
	var interactive_rects: Array[Rect2] = [_close_rect, _cta_rect]
	for sb in [_sec_btn1_rect, _sec_btn2_rect, _sec_btn3_rect]:
		if sb.size.x > 0.0:
			rects.append(sb)
			interactive_rects.append(sb)
	for tr in _tab_rects:
		rects.append(tr)
		interactive_rects.append(tr)
	if _queue_strip_rect.size.x > 0.0:
		rects.append(_queue_strip_rect)
		interactive_rects.append(_queue_strip_rect)
	for ir in _item_rects:
		var r_it := ir["rect"] as Rect2
		rects.append(r_it)
		interactive_rects.append(r_it)

	var overflow := 0
	for r in rects:
		if r.size.x <= 0.0 or r.size.y <= 0.0:
			continue
		if r.position.x < -0.5 or r.position.y < -0.5 or r.end.x > vp.end.x + 0.5 or r.end.y > vp.end.y + 0.5:
			overflow += 1
	var internal_overlaps := 0
	for i in range(interactive_rects.size()):
		for j in range(i + 1, interactive_rects.size()):
			if _rects_overlap(interactive_rects[i], interactive_rects[j]):
				internal_overlaps += 1
	return {
		"tier": _tier,
		"overflow": overflow,
		"internal_overlaps": internal_overlaps,
		"panel_rect": _panel_rect,
		"left_lcd": _left_lcd_r,
		"right_lcd": _right_lcd_r,
		"cta_rect": _cta_rect,
		"queue_strip": _queue_strip_rect,
		"item_count": _item_rects.size(),
	}


func _compute_layout() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	if vs.x >= 860.0 and vs.y >= 540.0:
		_tier = 2
	elif vs.x >= 700.0 and vs.y >= 440.0:
		_tier = 1
	else:
		_tier = 0

	var pw := 784.0 if _tier == 2 else (736.0 if _tier == 1 else 512.0)
	var ph := 496.0 if _tier == 2 else (458.0 if _tier == 1 else 334.0)
	pw = minf(pw, vs.x - 14.0)
	ph = minf(ph, vs.y - 14.0)
	var px := roundf((vs.x - pw) * 0.5)
	var py := roundf((vs.y - ph) * 0.5)
	_panel_rect = Rect2(px, py, pw, ph)

	var pad := 16.0 if _tier == 2 else (14.0 if _tier == 1 else 10.0)
	var hdr_h := 30.0 if _tier == 2 else (28.0 if _tier == 1 else 24.0)
	var strip_h := 28.0 if _tier == 2 else (24.0 if _tier == 1 else 22.0)
	var gap := 12.0 if _tier == 2 else (10.0 if _tier == 1 else 8.0)

	_close_rect = Rect2(px + pw - pad - hdr_h, py + pad, hdr_h, hdr_h)
	_strip_rect = Rect2(px + pad, py + pad + hdr_h + 6.0, pw - pad * 2.0, strip_h)

	var fb_h := (28.0 if _tier >= 1 else 24.0) if not _fb_text.is_empty() else 0.0
	var body_y := _strip_rect.end.y + 8.0
	var body_h := py + ph - pad - body_y - (fb_h + 6.0 if fb_h > 0.0 else 0.0)
	if fb_h > 0.0:
		_feedback_rect = Rect2(px + pad, py + ph - pad - fb_h, pw - pad * 2.0, fb_h)
	else:
		_feedback_rect = Rect2()

	var left_w := roundf((pw - pad * 2.0 - gap) * (0.585 if _tier >= 1 else 0.555))
	var right_w := pw - pad * 2.0 - gap - left_w
	_left_lcd_r = Rect2(px + pad, body_y, left_w, body_h)
	_right_lcd_r = Rect2(_left_lcd_r.end.x + gap, body_y, right_w, body_h)

	var r_pad := 12.0 if _tier == 2 else (10.0 if _tier == 1 else 8.0)
	var cta_h := 34.0 if _tier == 2 else (32.0 if _tier == 1 else 28.0)
	_cta_rect = Rect2(_right_lcd_r.position.x + r_pad, _right_lcd_r.end.y - r_pad - cta_h, _right_lcd_r.size.x - r_pad * 2.0, cta_h)

	_sec_btn1_rect = Rect2()
	_sec_btn2_rect = Rect2()
	_sec_btn3_rect = Rect2()
	_tab_rects.clear()
	_queue_strip_rect = Rect2()
	_item_rects.clear()
	_derby_box_card_r = Rect2()

	var lx := _left_lcd_r.position.x + r_pad
	var ly := _left_lcd_r.position.y + r_pad
	var lw := _left_lcd_r.size.x - r_pad * 2.0

	if active_event_id in ["fishing_tourney", "bug_off"]:
		var btn_h := 28.0 if _tier >= 1 else 24.0
		var b_gap := 6.0 if _tier >= 1 else 4.0
		var w1 := floorf((lw - b_gap * 2.0) * 0.30)
		var w2 := floorf((lw - b_gap * 2.0) * 0.35)
		var w3 := lw - w1 - w2 - b_gap * 2.0
		var by := _left_lcd_r.end.y - r_pad - btn_h
		_sec_btn1_rect = Rect2(lx, by, w1, btn_h)
		_sec_btn2_rect = Rect2(_sec_btn1_rect.end.x + b_gap, by, w2, btn_h)
		_sec_btn3_rect = Rect2(_sec_btn2_rect.end.x + b_gap, by, w3, btn_h)
		var tile_h := 48.0 if _tier >= 1 else 36.0
		var box_y := ly + (22.0 if _tier >= 1 else 18.0) + tile_h + (8.0 if _tier >= 1 else 6.0)
		var card_h := _sec_btn1_rect.position.y - box_y - (8.0 if _tier >= 1 else 6.0)
		_derby_box_card_r = Rect2(lx, box_y, lw, maxf(0.0, card_h))
		var is_fish_l := (active_event_id == "fishing_tourney")
		var box_arr_l: Array = (seasonal_events.get("fish_derby_box" if is_fish_l else "bug_derby_box") as Array) if seasonal_events != null else []
		_derby_per_page = 10 if (card_h >= 124.0) else 5
		if not box_arr_l.is_empty():
			var d_pages := maxi(1, int(ceil(float(box_arr_l.size()) / float(_derby_per_page))))
			_derby_page = clampi(_derby_page, 0, d_pages - 1)
			_add_pager_rects("derby", _derby_box_card_r.end.x - 8.0, _derby_box_card_r.position.y + 4.0, _derby_page, d_pages)
	elif active_event_id == "fireworks_show":
		var th := 26.0 if _tier >= 1 else 22.0
		var tw := 98.0 if _tier >= 1 else 78.0
		_tab_rects.append(Rect2(lx, ly, tw, th))
		_tab_rects.append(Rect2(lx + tw + 6.0, ly, tw, th))
		if active_subtab == 1:
			var content_y := _tab_rects[0].end.y + (8.0 if _tier >= 1 else 5.0)
			var slots_arr: Array = (designs.get("slots") as Array) if (designs != null and designs.get("slots") is Array) else []
			_fw_per_page = 8
			var fw_pages := maxi(1, int(ceil(float(maxi(1, slots_arr.size())) / float(_fw_per_page))))
			_fw_design_page = clampi(_fw_design_page, 0, fw_pages - 1)
			_add_pager_rects("fw_design", _left_lcd_r.end.x - r_pad, content_y - 2.0, _fw_design_page, fw_pages)
			var q_y := content_y + (20.0 if _tier >= 1 else 16.0)
			var q_sz := 32.0 if _tier == 2 else (28.0 if _tier == 1 else 20.0)
			_queue_strip_rect = Rect2(lx, q_y, lw, q_sz)
			var grid_y := _queue_strip_rect.end.y + (10.0 if _tier >= 1 else 6.0)
			var cols := 4
			var cell_g := 8.0 if _tier == 2 else (6.0 if _tier == 1 else 4.0)
			var cw := floorf((lw - cell_g * float(cols - 1)) / float(cols))
			var avail_gh := _left_lcd_r.end.y - r_pad - grid_y
			var ch := clampf(floorf((avail_gh - cell_g) * 0.5), 28.0, 114.0 if _tier == 2 else (98.0 if _tier == 1 else 62.0))
			var start_si := _fw_design_page * _fw_per_page
			var end_si := mini(slots_arr.size(), start_si + _fw_per_page)
			for idx_f in range(start_si, end_si):
				var local_i := idx_f - start_si
				var cx_i := local_i % cols
				var cy_i := local_i / cols
				var r := Rect2(lx + float(cx_i) * (cw + cell_g), grid_y + float(cy_i) * (ch + cell_g), cw, ch)
				if r.end.y <= _left_lcd_r.end.y - r_pad + 0.5:
					_item_rects.append({"kind": "fw_design", "slot_idx": idx_f, "rect": r})
			var clr_h := 26.0 if _tier >= 1 else 22.0
			_sec_btn1_rect = Rect2(_right_lcd_r.position.x + r_pad, _cta_rect.position.y - clr_h - 6.0, _right_lcd_r.size.x - r_pad * 2.0, clr_h)
	elif active_event_id == "harvest_feast":
		# Snug content-driven 2x2 horizontal cards + dedicated Grand Feast Showcase strip at bottom!
		var cols_h := 2
		var cg_h := 8.0 if _tier >= 1 else 5.0
		var cw_h := floorf((lw - cg_h) * 0.5)
		var top_h := ly + (20.0 if _tier >= 1 else 16.0)
		var avail_h := _left_lcd_r.end.y - r_pad - top_h
		var bonus_reserve := (84.0 if _tier == 2 else (76.0 if _tier == 1 else 50.0))
		var ch_h := clampf(floorf((avail_h - bonus_reserve - cg_h) * 0.5), 54.0, 112.0 if _tier == 2 else (102.0 if _tier == 1 else 78.0))
		for i in range(4):
			var r_h := Rect2(lx + float(i % cols_h) * (cw_h + cg_h), top_h + float(i / cols_h) * (ch_h + cg_h), cw_h, ch_h)
			_item_rects.append({"kind": "harvest_course", "idx": i, "rect": r_h})
		var bh_h := 26.0 if _tier >= 1 else 22.0
		_sec_btn1_rect = Rect2(_right_lcd_r.position.x + r_pad, _cta_rect.position.y - bh_h - 6.0, _right_lcd_r.size.x - r_pad * 2.0, bh_h)
	elif active_event_id == "pumpkin_night":
		var bh_p := 28.0 if _tier >= 1 else 24.0
		_sec_btn1_rect = Rect2(_right_lcd_r.position.x + r_pad, _cta_rect.position.y - bh_p - 6.0, _right_lcd_r.size.x - r_pad * 2.0, bh_p)
		var vids_p := _ordered_roster_ids()
		_roster_per_page = 6 if _tier >= 1 else 4
		var p_pages := maxi(1, int(ceil(float(maxi(1, vids_p.size())) / float(_roster_per_page))))
		_roster_page = clampi(_roster_page, 0, p_pages - 1)
		var row_y := ly + (170.0 if _tier == 2 else (152.0 if _tier == 1 else 112.0))
		_add_pager_rects("roster", _left_lcd_r.end.x - r_pad, row_y - 20.0, _roster_page, p_pages)
		var v_h := 28.0 if _tier == 2 else (26.0 if _tier == 1 else 22.0)
		var v_gap := 6.0 if _tier >= 1 else 4.0
		var v_w := floorf((lw - v_gap) * 0.5)
		var st_p := _roster_page * _roster_per_page
		var ed_p := mini(vids_p.size(), st_p + _roster_per_page)
		for vi in range(st_p, ed_p):
			var loc_p := vi - st_p
			var vr := Rect2(lx + float(loc_p % 2) * (v_w + v_gap), row_y + float(loc_p / 2) * (v_h + v_gap), v_w, v_h)
			if vr.end.y <= _left_lcd_r.end.y - r_pad + 0.5:
				_item_rects.append({"kind": "pumpkin_villager", "vid": vids_p[vi], "rect": vr})
	elif active_event_id == "winter_gift_eve":
		# Adaptive 2-column roster grid supporting ALL 10 villagers (1..5 rows on L/M, paginated 6/page on S)!
		var vids_w := _ordered_roster_ids()
		_roster_per_page = 10 if _tier >= 1 else 6
		var w_pages := maxi(1, int(ceil(float(maxi(1, vids_w.size())) / float(_roster_per_page))))
		_roster_page = clampi(_roster_page, 0, w_pages - 1)
		_add_pager_rects("roster", _left_lcd_r.end.x - r_pad, ly - 1.0, _roster_page, w_pages)
		var wy := ly + (24.0 if _tier >= 1 else 20.0)
		var st_w := _roster_page * _roster_per_page
		var ed_w := mini(vids_w.size(), st_w + _roster_per_page)
		var cnt_w := maxi(1, ed_w - st_w)
		var rows_w := int(ceil(float(cnt_w) * 0.5))
		var rh_w := (32.0 if rows_w <= 3 else 27.0) if _tier == 2 else ((28.0 if rows_w <= 3 else 25.0) if _tier == 1 else 22.0)
		var rg_w := (6.0 if rows_w <= 3 else 5.0) if _tier >= 1 else 4.0
		var col_g := 8.0 if _tier >= 1 else 5.0
		var rw_w := floorf((lw - col_g) * 0.5)
		for wi in range(st_w, ed_w):
			var loc_w := wi - st_w
			var wr := Rect2(lx + float(loc_w % 2) * (rw_w + col_g), wy + float(loc_w / 2) * (rh_w + rg_w), rw_w, rh_w)
			if wr.end.y <= _left_lcd_r.end.y - r_pad + 0.5:
				_item_rects.append({"kind": "winter_villager", "vid": vids_w[wi], "rect": wr})
	elif active_event_id == "nye_countdown":
		var bh_n := 28.0 if _tier >= 1 else 24.0
		_sec_btn1_rect = Rect2(_right_lcd_r.position.x + r_pad, _cta_rect.position.y - bh_n - 6.0, _right_lcd_r.size.x - r_pad * 2.0, bh_n)
	elif active_event_id == "spring_festival":
		var bh_sp := 28.0 if _tier >= 1 else 24.0
		_sec_btn1_rect = Rect2(_right_lcd_r.position.x + r_pad, _cta_rect.position.y - bh_sp - 6.0, _right_lcd_r.size.x - r_pad * 2.0, bh_sp)
		# Adaptive 2-column roster grid supporting ALL 10 villagers (zero dead space for 2 villagers, zero overflow for 10)!
		var vids_s := _ordered_roster_ids()
		_roster_per_page = 10 if _tier >= 1 else 6
		var s_pages := maxi(1, int(ceil(float(maxi(1, vids_s.size())) / float(_roster_per_page))))
		_roster_page = clampi(_roster_page, 0, s_pages - 1)
		_add_pager_rects("roster", _left_lcd_r.end.x - r_pad, ly - 1.0, _roster_page, s_pages)
		var sy_v := ly + (24.0 if _tier >= 1 else 20.0)
		var st_s := _roster_page * _roster_per_page
		var ed_s := mini(vids_s.size(), st_s + _roster_per_page)
		var cnt_s := maxi(1, ed_s - st_s)
		var rows_s := int(ceil(float(cnt_s) * 0.5))
		var rh_s := (32.0 if rows_s <= 3 else 27.0) if _tier == 2 else ((28.0 if rows_s <= 3 else 25.0) if _tier == 1 else 22.0)
		var rg_s := (6.0 if rows_s <= 3 else 5.0) if _tier >= 1 else 4.0
		var col_gs := 8.0 if _tier >= 1 else 5.0
		var rw_s := floorf((lw - col_gs) * 0.5)
		for si_v in range(st_s, ed_s):
			var loc_s := si_v - st_s
			var sr := Rect2(lx + float(loc_s % 2) * (rw_s + col_gs), sy_v + float(loc_s / 2) * (rh_s + rg_s), rw_s, rh_s)
			if sr.end.y <= _left_lcd_r.end.y - r_pad - (44.0 if _tier >= 1 else 32.0):
				_item_rects.append({"kind": "spring_villager", "vid": vids_s[si_v], "rect": sr})


func _is_btn_enabled(btn_id: String) -> bool:
	var ev := _current_ev_info()
	var rb := bool(ev.get("rolled_back", false))
	var ev_id := String(ev.get("id", ""))
	var ev_ph := String(ev.get("phase", ""))
	var bells := int(wallet.get("pocket_bells")) if wallet != null else 0
	var abd := int(wallet.get("abd_bells")) if wallet != null else 0
	var total_b := bells + abd

	if active_event_id in ["fishing_tourney", "bug_off"]:
		var is_fish := (active_event_id == "fishing_tourney")
		var box_arr: Array = (seasonal_events.get("fish_derby_box" if is_fish else "bug_derby_box") as Array) if seasonal_events != null else []
		var bal: int = int(seasonal_events.get("fish_pts_balance" if is_fish else "bug_pts_balance")) if seasonal_events != null else 0
		var d_act: bool = bool(seasonal_events.get("derby_active")) if seasonal_events != null else false
		var cur_dk := int(clock.call("get_current_day_key")) if clock != null else 0
		var free_hw := int(seasonal_events.get("fish_free_entry_hw_dk" if is_fish else "bug_free_entry_hw_dk")) if seasonal_events != null else -1
		match btn_id:
			"sec1": return not box_arr.is_empty()
			"sec2": return (not box_arr.is_empty()) and (not rb)
			"sec3": return bal >= 10 and (not rb) and ev_id == active_event_id
			"cta":
				if d_act or rb or ev_id != active_event_id or ev_ph != "derby" or box_arr.size() >= 40:
					return false
				return (free_hw < cur_dk) or total_b >= 500
	elif active_event_id == "fireworks_show":
		match btn_id:
			"sec1": return active_subtab == 1 and not _draft_fw_queue.is_empty()
			"cta":
				if active_subtab == 1:
					return not _draft_fw_queue.is_empty()
				return (not rb) and ev_id == "fireworks_show" and total_b >= 500
	elif active_event_id == "pumpkin_night":
		var c_cnt := int(pockets.call("count_item", "item_candy")) if pockets != null else 0
		var l_cnt := int(pockets.call("count_item", "item_lollipop")) if pockets != null else 0
		match btn_id:
			"sec1": return (not rb) and ev_id == "pumpkin_night" and l_cnt > 0
			"cta": return (not rb) and ev_id == "pumpkin_night" and c_cnt > 0
	elif active_event_id == "harvest_feast":
		var done_arr: Array = _effective_harvest_done(ev)
		var cid := IsleSeasonalEventsScript.VALID_HARVEST_COURSES[clampi(selected_course_idx, 0, 3)]
		match btn_id:
			"sec1": return (not rb) and ev_id == "harvest_feast"
			"cta": return (not rb) and ev_id == "harvest_feast" and not done_arr.has(cid)
	elif active_event_id == "winter_gift_eve":
		var is_d25 := bool(ev.get("dec25_stocking_window", false))
		var gy := int(ev.get("year", 2026))
		if btn_id == "cta":
			if is_d25:
				return (not rb) and seasonal_events != null and int(seasonal_events.get("winter_completed_max_year")) >= gy and int(seasonal_events.get("winter_stocking_claimed_max_year")) < gy
			return (not rb) and ev_id == "winter_gift_eve" and seasonal_events != null and int(seasonal_events.get("winter_sack_claimed_year")) < gy and int(seasonal_events.get("winter_completed_max_year")) < gy
	elif active_event_id == "nye_countdown":
		var is_celeb := (ev_id == "nye_countdown" and ev_ph == "celebration")
		var gy := int(ev.get("year", 2026))
		var cy := int(ev.get("celebration_year", gy + 1))
		match btn_id:
			"sec1": return (not rb) and ev_id == "nye_countdown" and total_b >= 500
			"cta":
				if is_celeb:
					return (not rb) and seasonal_events != null and int(seasonal_events.get("nye_toast_max_year")) < cy
				return (not rb) and ev_id == "nye_countdown" and seasonal_events != null and int(seasonal_events.get("nye_lightstick_max_year")) < gy
	elif active_event_id == "spring_festival":
		var ly := int(ev.get("lunar_year", int(ev.get("year", 2026))))
		match btn_id:
			"sec1": return (not rb) and ev_id == "spring_festival" and total_b >= 500
			"cta": return (not rb) and ev_id == "spring_festival" and seasonal_events != null and int(seasonal_events.get("spring_envelope_max_year")) < ly
	elif active_event_id == "cherry_blossom":
		return btn_id == "cta"
	return false


func handle_click(mp: Vector2) -> bool:
	_compute_layout()
	if not _panel_rect.has_point(mp):
		close_modal()
		return true
	if _close_rect.has_point(mp):
		close_modal()
		return true
	for ti in range(_tab_rects.size()):
		if _tab_rects[ti].has_point(mp):
			active_subtab = ti
			ValleyPocketUiTheme.play_sfx("hover", self)
			queue_redraw()
			return true
	for ir in _item_rects:
		if (ir["rect"] as Rect2).has_point(mp):
			var k := String(ir.get("kind", ""))
			if k == "page_prev" or k == "page_next":
				var pid := String(ir.get("pager", ""))
				var pcnt := maxi(1, int(ir.get("page_cnt", 1)))
				var delta_p := -1 if k == "page_prev" else 1
				if pid == "derby":
					_derby_page = posmod(_derby_page + delta_p, pcnt)
				elif pid == "fw_design":
					_fw_design_page = posmod(_fw_design_page + delta_p, pcnt)
				elif pid == "roster":
					_roster_page = posmod(_roster_page + delta_p, pcnt)
				ValleyPocketUiTheme.play_sfx("hover", self)
				queue_redraw()
				return true
			if k == "fw_design":
				var si := int(ir.get("slot_idx", 0))
				if _draft_fw_queue.size() < 10:
					_draft_fw_queue.append(si)
					ValleyPocketUiTheme.play_sfx("hover", self)
				else:
					set_feedback(false, "夜空队列已满 10 发，点「清空待排队列」可重新编排")
					ValleyPocketUiTheme.play_sfx("cancel", self)
				queue_redraw()
				return true
			elif k == "harvest_course":
				selected_course_idx = clampi(int(ir.get("idx", 0)), 0, 3)
				ValleyPocketUiTheme.play_sfx("hover", self)
				queue_redraw()
				return true
			elif k == "pumpkin_villager":
				var vid_p := String(ir.get("vid", ""))
				if _is_btn_enabled("cta"):
					ValleyPocketUiTheme.play_sfx("confirm", self)
					trade_pumpkin_requested.emit(vid_p, "item_candy")
				else:
					set_feedback(false, "请先在十月商店备好水果糖，于 10/31 17:00 后与伙伴交换哦")
					ValleyPocketUiTheme.play_sfx("cancel", self)
				return true
			elif k == "winter_villager":
				var vid_w := String(ir.get("vid", ""))
				var ev_w_row := _current_ev_info()
				var deliv_arr: Array = _effective_winter_delivered(ev_w_row)
				var has_sack := pockets != null and int(pockets.call("count_item", "item_magic_gift_sack")) > 0
				if String(ev_w_row.get("id", "")) == "winter_gift_eve" and not bool(ev_w_row.get("rolled_back", false)) and not deliv_arr.has(vid_w) and has_sack:
					ValleyPocketUiTheme.play_sfx("confirm", self)
					deliver_winter_gift_requested.emit(vid_w)
				else:
					set_feedback(false, "冬夜赠礼节已结束或时钟异常" if (String(ev_w_row.get("id", "")) != "winter_gift_eve" or bool(ev_w_row.get("rolled_back", false))) else ("这位伙伴已经收到礼物啦！" if deliv_arr.has(vid_w) else "请先点击右侧按钮领取「雪铃星夜礼物袋」再派礼"))
					ValleyPocketUiTheme.play_sfx("cancel", self)
				return true
			elif k == "spring_villager":
				var vid_s := String(ir.get("vid", ""))
				var ev_s_row := _current_ev_info()
				var gr_arr: Array = _effective_spring_greeted(ev_s_row)
				if String(ev_s_row.get("id", "")) == "spring_festival" and not bool(ev_s_row.get("rolled_back", false)) and not gr_arr.has(vid_s):
					ValleyPocketUiTheme.play_sfx("confirm", self)
					greet_spring_villager_requested.emit(vid_s)
				else:
					set_feedback(false, "今年已向这位伙伴拜过年啦！" if gr_arr.has(vid_s) else "请于农历除夕至正月初三来晴风迎春灯会拜年")
					ValleyPocketUiTheme.play_sfx("cancel", self)
				return true

	if _sec_btn1_rect.size.x > 0.0 and _sec_btn1_rect.has_point(mp):
		if not _is_btn_enabled("sec1"):
			ValleyPocketUiTheme.play_sfx("cancel", self)
			return true
		if active_event_id in ["fishing_tourney", "bug_off"]:
			ValleyPocketUiTheme.play_sfx("confirm", self)
			empty_derby_box_requested.emit("fish" if active_event_id == "fishing_tourney" else "bug", "claim")
		elif active_event_id == "fireworks_show" and active_subtab == 1:
			_draft_fw_queue.clear()
			ValleyPocketUiTheme.play_sfx("hover", self)
			queue_redraw()
		elif active_event_id == "pumpkin_night":
			ValleyPocketUiTheme.play_sfx("confirm", self)
			trade_pumpkin_requested.emit("host_nanguajue", "item_lollipop")
		elif active_event_id == "harvest_feast":
			ValleyPocketUiTheme.play_sfx("confirm", self)
			barter_feast_requested.emit("")
		elif active_event_id == "nye_countdown":
			ValleyPocketUiTheme.play_sfx("confirm", self)
			buy_nye_hat_requested.emit()
		elif active_event_id == "spring_festival":
			ValleyPocketUiTheme.play_sfx("confirm", self)
			draw_spring_fair_requested.emit()
		return true

	if _sec_btn2_rect.size.x > 0.0 and _sec_btn2_rect.has_point(mp):
		if not _is_btn_enabled("sec2"):
			ValleyPocketUiTheme.play_sfx("cancel", self)
			return true
		if active_event_id in ["fishing_tourney", "bug_off"]:
			ValleyPocketUiTheme.play_sfx("confirm", self)
			empty_derby_box_requested.emit("fish" if active_event_id == "fishing_tourney" else "bug", "sell_premium")
		return true

	if _sec_btn3_rect.size.x > 0.0 and _sec_btn3_rect.has_point(mp):
		if not _is_btn_enabled("sec3"):
			ValleyPocketUiTheme.play_sfx("cancel", self)
			return true
		if active_event_id in ["fishing_tourney", "bug_off"]:
			ValleyPocketUiTheme.play_sfx("confirm", self)
			redeem_swag_requested.emit("fish" if active_event_id == "fishing_tourney" else "bug")
		return true

	if _cta_rect.has_point(mp):
		if not _is_btn_enabled("cta"):
			if active_event_id in ["fishing_tourney", "bug_off"] and seasonal_events != null:
				var is_f_lk := (active_event_id == "fishing_tourney")
				var box_lk: Array = seasonal_events.get("fish_derby_box" if is_f_lk else "bug_derby_box") as Array
				if box_lk.size() >= 40:
					set_feedback(false, "赛会箱已满 40/40 件，请先 1.5× 售出或取回口袋再开赛")
			ValleyPocketUiTheme.play_sfx("cancel", self)
			return true
		ValleyPocketUiTheme.play_sfx("confirm", self)
		match active_event_id:
			"fishing_tourney":
				start_derby_requested.emit("fish")
			"bug_off":
				start_derby_requested.emit("bug")
			"fireworks_show":
				if active_subtab == 0:
					draw_raffle_requested.emit()
				else:
					set_firework_queue_requested.emit(_draft_fw_queue.duplicate())
			"pumpkin_night":
				trade_pumpkin_requested.emit("host_nanguajue", "item_candy")
			"harvest_feast":
				var cid := IsleSeasonalEventsScript.VALID_HARVEST_COURSES[clampi(selected_course_idx, 0, 3)]
				submit_harvest_course_requested.emit(cid)
			"winter_gift_eve":
				var ev_w := _current_ev_info()
				if bool(ev_w.get("dec25_stocking_window", false)):
					claim_dec25_stocking_requested.emit()
				else:
					claim_winter_sack_requested.emit()
			"nye_countdown":
				var ev_n := _current_ev_info()
				if String(ev_n.get("phase", "")) == "celebration":
					claim_nye_toast_requested.emit()
				else:
					claim_nye_pack_requested.emit()
			"spring_festival":
				claim_spring_envelope_requested.emit()
			_:
				close_modal()
		return true
	return false


func _event_meta() -> Dictionary:
	var hemi := String(clock.get("hemisphere")) if clock != null else "north"
	var sakura_mo := "十月" if hemi == "south" else "四月"
	match active_event_id:
		"cherry_blossom":
			return {
				"title": "晴风樱花祭", "icon": "leaf", "host": "小葵",
				"hint": "%s樱瓣季" % sakura_mo,
				"strip_bg": Color("#F9E1E9"), "strip_bd": Color("#E4A8BE"), "strip_ink": Color("#7A3950"),
				"bunting": [Color("#F49BB8"), Color("#FCE4EC"), Color("#8FD6A0"), Color("#F8D466")],
			}
		"fishing_tourney":
			return {
				"title": "季候钓鱼大会", "icon": "fish", "host": "浪花",
				"hint": "3 分钟计时赛",
				"strip_bg": Color("#DEF0F9"), "strip_bd": Color("#8EBEDB"), "strip_ink": Color("#2A5876"),
				"bunting": [Color("#6CA6CD"), Color("#FAF4E6"), Color("#F8D466"), Color("#8FD6A0")],
			}
		"bug_off":
			return {
				"title": "盛夏捕虫大会", "icon": "butterfly", "host": "蝉鸣",
				"hint": "3 分钟计时赛",
				"strip_bg": Color("#F8ECD0"), "strip_bd": Color("#DEC074"), "strip_ink": Color("#6B4E18"),
				"bunting": [Color("#E2AE54"), Color("#8FD6A0"), Color("#F08A5D"), Color("#FAF4E6")],
			}
		"fireworks_show":
			return {
				"title": "仲夏花火大会", "icon": "sparkle", "host": "阿灿",
				"hint": "夏夜焰火",
				"strip_bg": Color("#ECE7F7"), "strip_bd": Color("#B6A9DA"), "strip_ink": Color("#46396E"),
				"bunting": [Color("#F08A5D"), Color("#F8D466"), Color("#8FD6A0"), Color("#9CCEE8")],
			}
		"pumpkin_night":
			return {
				"title": "秋夜南瓜节", "icon": "gift", "host": "南瓜爵",
				"hint": "糖果夜游",
				"strip_bg": Color("#FAE4CF"), "strip_bd": Color("#E4A46B"), "strip_ink": Color("#7A4218"),
				"bunting": [Color("#E88A3E"), Color("#8E65AB"), Color("#F8D466"), Color("#6B4A3A")],
			}
		"harvest_feast":
			return {
				"title": "丰收感恩宴", "icon": "cup", "host": "主厨麦香",
				"hint": "秋收佳肴",
				"strip_bg": Color("#F9E7CE"), "strip_bd": Color("#DEB076"), "strip_ink": Color("#6E441A"),
				"bunting": [Color("#E88A3E"), Color("#8FD6A0"), Color("#D85858"), Color("#F8D466")],
			}
		"winter_gift_eve":
			return {
				"title": "冬夜赠礼节", "icon": "gift", "host": "雪铃",
				"hint": "星夜派礼",
				"strip_bg": Color("#F8DFDD"), "strip_bd": Color("#DF9E99"), "strip_ink": Color("#7A3030"),
				"bunting": [Color("#D85858"), Color("#8FD6A0"), Color("#F8D466"), Color("#FAF4E6")],
			}
		"nye_countdown":
			return {
				"title": "晴风跨年倒计时", "icon": "star", "host": "麦叔与小葵",
				"hint": "迎新盛典",
				"strip_bg": Color("#E6EAF7"), "strip_bd": Color("#9BA8D6"), "strip_ink": Color("#354070"),
				"bunting": [Color("#F8D466"), Color("#9CCEE8"), Color("#F08A5D"), Color("#8FD6A0")],
			}
		"spring_festival":
			var ev_sp := _current_ev_info()
			var ll := String(ev_sp.get("lunar_label", "新春佳节"))
			return {
				"title": "晴风迎春灯会 · %s" % ll, "icon": "gift", "host": "福圆",
				"hint": "新春年货 · 拜年",
				"strip_bg": Color("#FDE4DF"), "strip_bd": Color("#E28E82"), "strip_ink": Color("#7A2622"),
				"bunting": [Color("#D9473E"), Color("#F8D466"), Color("#F08A5D"), Color("#8FD6A0")],
			}
	return {
		"title": "晴风季节庆典", "icon": "star", "host": "小葵", "hint": "海岛庆典",
		"strip_bg": Color("#F1EAD8"), "strip_bd": M.COL_RULE, "strip_ink": M.COL_ACCENT_TEXT,
		"bunting": [Color("#8FD6A0"), Color("#F8D466"), Color("#F08A5D")],
	}


func _draw() -> void:
	if not is_open or not visible:
		return
	_compute_layout()
	var f := M.get_body_font()
	if f == null:
		return

	draw_rect(Rect2(Vector2.ZERO, size), Color(0.10, 0.08, 0.07, 0.44), true)
	var em := _event_meta()
	var compact := (_tier == 0)
	var pad := 16.0 if _tier == 2 else (14.0 if _tier == 1 else 10.0)
	var f_title := 16 if _tier >= 1 else 12
	var f_body := 12

	M.draw_chassis(self, _panel_rect, true, M.COL_PANEL)
	M.draw_festival_bunting(self, _panel_rect.position.x + 12.0, _panel_rect.position.y + 3.0, _panel_rect.size.x - 24.0, em["bunting"] as Array)

	var hx := _panel_rect.position.x + pad
	var hy := _panel_rect.position.y + pad
	M.draw_rainbow_emblem(self, Vector2(hx, hy + (7.0 if _tier >= 1 else 4.0)), 14.0)
	M.draw_text(self, f, Vector2(hx + 22.0, hy + (20.0 if _tier >= 1 else 16.0)), String(em["title"]), HORIZONTAL_ALIGNMENT_LEFT, -1, f_title, M.COL_INK_DEEP)

	if wallet != null:
		var b_str := "%d 铃钱" % int(wallet.get("pocket_bells"))
		var bw := maxf(104.0, M.measure_text_px(b_str, 12) + 40.0)
		M.draw_badge_pill(self, Rect2(_close_rect.position.x - bw - 8.0, hy + 2.0, bw, _close_rect.size.y - 4.0), "bells", b_str, Color("#FDF4DF"), Color("#DFB553"), Color("#785216"))
	M.draw_icon_keycap(self, _close_rect, "close", "", "normal", false, _close_rect.has_point(_hover_pos))

	M.draw_cozy_card(self, _strip_rect, em["strip_bg"] as Color, em["strip_bd"] as Color, Color(0, 0, 0, 0), 4.0)
	var ic_s := M.get_duotone_icon(String(em["icon"]), 12, false)
	if ic_s != null:
		draw_texture(ic_s, Vector2(_strip_rect.position.x + 9.0, roundf(_strip_rect.position.y + (_strip_rect.size.y - 12.0) * 0.5)))
	var strip_txt := "%s · %s" % [String(em["host"]), String(em["hint"])]
	M.draw_text(self, f, Vector2(_strip_rect.position.x + 26.0, roundf(_strip_rect.position.y + _strip_rect.size.y * 0.5 + 4.5)), M.fit_text_px(strip_txt, _strip_rect.size.x - 36.0, f_body), HORIZONTAL_ALIGNMENT_LEFT, -1, f_body, em["strip_ink"] as Color)

	var dark_left := (active_event_id == "nye_countdown")
	if dark_left:
		M.draw_cozy_card(self, _left_lcd_r, Color("#262840"), Color("#4D5378"), Color("#D2C9B7"), 4.0)
	else:
		M.draw_cozy_card(self, _left_lcd_r, Color("#FAF6EB"), Color("#D6CCB7"), Color("#DFD6C4"), 4.0)
	M.draw_cozy_card(self, _right_lcd_r, Color("#FAF6EB"), Color("#D6CCB7"), Color("#DFD6C4"), 4.0)

	match active_event_id:
		"fishing_tourney", "bug_off":
			_draw_derby_view(f, active_event_id == "fishing_tourney", compact)
		"fireworks_show":
			_draw_fireworks_view(f, compact)
		"pumpkin_night":
			_draw_pumpkin_view(f, compact)
		"harvest_feast":
			_draw_harvest_view(f, compact)
		"winter_gift_eve":
			_draw_winter_view(f, compact)
		"nye_countdown":
			_draw_nye_view(f, compact)
		"spring_festival":
			_draw_spring_view(f, compact)
		_:
			_draw_cherry_view(f, compact)

	if _feedback_rect.size.y > 0.0 and not _fb_text.is_empty():
		var fb_bg := Color("#E8F5EB") if _fb_ok else Color("#FCECE6")
		var fb_bd := Color("#74B286") if _fb_ok else Color("#DF8D73")
		var fb_ink := M.COL_ACCENT_TEXT if _fb_ok else Color("#9C3F28")
		M.draw_cozy_card(self, _feedback_rect, fb_bg, fb_bd, Color(0, 0, 0, 0), 4.0)
		var tx_f := _feedback_rect.position.x + 10.0
		if not _fb_item_id.is_empty():
			var t_sz := _feedback_rect.size.y - 6.0
			_draw_thumb_box(Rect2(tx_f, _feedback_rect.position.y + 3.0, t_sz, t_sz), _fb_item_id, Color("#FAF6EB"))
			tx_f += t_sz + 8.0
		else:
			M.draw_led(self, Vector2(tx_f, roundf(_feedback_rect.position.y + (_feedback_rect.size.y - 8.0) * 0.5)), _fb_ok)
			tx_f += 14.0
		M.draw_text(self, f, Vector2(tx_f, roundf(_feedback_rect.position.y + _feedback_rect.size.y * 0.5 + 4.5)), M.fit_text_px(_fb_text, _feedback_rect.end.x - tx_f - 10.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, fb_ink)


func _draw_thumb_box(rect: Rect2, item_id: String, tint_bg: Color = Color("#F5EFE0")) -> void:
	M.draw_cozy_card(self, rect, tint_bg, Color("#DDD3BE"), Color(0, 0, 0, 0), 2.0)
	if thumb_baker != null and thumb_baker.has_method("get_thumb"):
		var th: Texture2D = thumb_baker.call("get_thumb", item_id) as Texture2D
		if th != null:
			draw_texture_rect(th, Rect2(rect.position + Vector2(2.0, 2.0), rect.size - Vector2(4.0, 4.0)), false)
			return
	var col := Color("#8FD6A0")
	if db != null:
		var idef: Dictionary = db.call("get_item", item_id) as Dictionary
		var hex_c := String(idef.get("color", "#8FD6A0"))
		if Color.html_is_valid(hex_c):
			col = Color(hex_c)
	M._draw_chamfer_rect(self, rect.position.x + 5.0, rect.position.y + 5.0, rect.size.x - 10.0, rect.size.y - 10.0, 2.0, col)


func _draw_design_swatch(rect: Rect2, slot_idx: int, dark_sky: bool = false) -> void:
	M.draw_cozy_card(self, rect, Color("#24263D") if dark_sky else Color("#FAF6EB"), Color("#565B82") if dark_sky else Color("#D6CCB7"), Color(0, 0, 0, 0), 2.0)
	if designs == null or not (designs.get("slots") is Array) or not designs.has_method("build_texture_image"):
		return
	var slots_arr: Array = designs.get("slots") as Array
	if slot_idx < 0 or slot_idx >= slots_arr.size() or not (slots_arr[slot_idx] is Dictionary):
		return
	var did := String((slots_arr[slot_idx] as Dictionary).get("id", ""))
	var dimg: Image = designs.call("build_texture_image", did) as Image
	if dimg == null:
		return
	var dim_px := dimg.get_width()
	if dim_px <= 0:
		return
	var inner := Rect2(rect.position + Vector2(2.5, 2.5), rect.size - Vector2(5.0, 5.0))
	var px_sz := minf(inner.size.x, inner.size.y) / float(dim_px)
	var ox := roundf(inner.position.x + (inner.size.x - px_sz * float(dim_px)) * 0.5)
	var oy := roundf(inner.position.y + (inner.size.y - px_sz * float(dim_px)) * 0.5)
	var bg_c := dimg.get_pixel(1, 1) if dim_px > 2 else dimg.get_pixel(0, 0)
	for py_i in range(dim_px):
		for px_i in range(dim_px):
			var pc := dimg.get_pixel(px_i, py_i)
			if dark_sky and absf(pc.r - bg_c.r) + absf(pc.g - bg_c.g) + absf(pc.b - bg_c.b) <= 0.12:
				continue
			draw_rect(Rect2(ox + float(px_i) * px_sz, oy + float(py_i) * px_sz, ceilf(px_sz), ceilf(px_sz)), pc, true)


func _draw_derby_view(f: Font, is_fish: bool, compact: bool) -> void:
	var r_pad := 12.0 if _tier == 2 else (10.0 if _tier == 1 else 8.0)
	var lx := _left_lcd_r.position.x + r_pad
	var ly := _left_lcd_r.position.y + r_pad
	var lw := _left_lcd_r.size.x - r_pad * 2.0

	var bal: int = int(seasonal_events.get("fish_pts_balance" if is_fish else "bug_pts_balance")) if seasonal_events != null else 0
	var lt: int = int(seasonal_events.get("fish_pts_lifetime" if is_fish else "bug_pts_lifetime")) if seasonal_events != null else 0
	var box_arr: Array = (seasonal_events.get("fish_derby_box" if is_fish else "bug_derby_box") as Array) if seasonal_events != null else []
	var troph_arr: Array = (seasonal_events.get("fish_trophies_awarded" if is_fish else "bug_trophies_awarded") as Array) if seasonal_events != null else []
	var d_act: bool = bool(seasonal_events.get("derby_active")) if seasonal_events != null else false
	var d_tl: float = float(seasonal_events.get("derby_time_left_s")) if seasonal_events != null else 0.0
	var d_cat: int = int(seasonal_events.get("derby_catches_round")) if seasonal_events != null else 0
	var ev_now := _current_ev_info()
	var is_redeem_only := (String(ev_now.get("phase", "")) == "redeem_only")

	M.draw_text(self, f, Vector2(lx, ly + (13.0 if not compact else 11.0)), "赛会实时战报", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
	var tile_h := 48.0 if not compact else 36.0
	var tile_y := ly + (22.0 if not compact else 18.0)
	var tw2 := floorf((lw - 8.0) * 0.5)
	var t_str := "%02d:%02d" % [int(d_tl) / 60, int(d_tl) % 60] if d_act else ("兑奖时段" if is_redeem_only else "待开赛")
	M.draw_stat_tile(self, Rect2(lx, tile_y, tw2, tile_h), "clock", "计时状态", t_str, M.COL_ACCENT_TEXT if d_act else M.COL_INK_DEEP, compact)
	var catch_val := ("%d (%s)" % [d_cat, "+2加分" if d_cat >= 3 else "满3加分"]) if d_act else ("箱内 %d/40" % box_arr.size())
	M.draw_stat_tile(self, Rect2(lx + tw2 + 8.0, tile_y, lw - tw2 - 8.0, tile_h), "fish" if is_fish else "butterfly", "本轮收获" if d_act else "赛会保温箱", catch_val, M.COL_HOT_SIDE if (d_act and d_cat >= 3) else M.COL_INK_DEEP, compact)

	# Multi-Row Paginated 3D Catch Gallery (5x2 = 10/page when non-empty; 4x2 = 8 Swag items when empty!)
	var box_card := _derby_box_card_r
	if box_card.size.y >= 54.0:
		M.draw_cozy_card(self, box_card, Color("#F3EDE0"), Color("#DDD3BE"), Color(0, 0, 0, 0), 4.0)
		var hdr_s := ("%s (%d/40)" % ["保温箱" if is_fish else "捕虫笼", box_arr.size()]) if not box_arr.is_empty() else "限定礼单"
		M.draw_text(self, f, Vector2(box_card.position.x + 10.0, box_card.position.y + 17.0), hdr_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ACCENT_TEXT)
		_draw_pager_for(f, "derby")

		var show_ids: Array[String] = []
		var cols_d := 5
		var rows_d := 2
		if not box_arr.is_empty():
			var st_d := _derby_page * _derby_per_page
			var ed_d := mini(box_arr.size(), st_d + _derby_per_page)
			for bi in range(st_d, ed_d):
				show_ids.append(String((box_arr[bi] as Dictionary).get("id", "")))
			cols_d = 5
			rows_d = 2 if _derby_per_page >= 10 else 1
		elif db != null:
			var sp: Array = (db.call("get_seasonal_event", active_event_id) as Dictionary).get("swag_pool", []) as Array
			cols_d = 4
			rows_d = 2 if box_card.size.y >= 116.0 else 1
			for si in range(mini(cols_d * rows_d, sp.size())):
				show_ids.append(String(sp[si]))

		var g_top := box_card.position.y + (26.0 if not compact else 22.0)
		var foot_h := 6.0
		var grid_h := box_card.end.y - foot_h - g_top
		var g_x := 8.0 if not compact else 5.0
		var g_y := 6.0 if not compact else 5.0
		var cell_w := floorf((box_card.size.x - 20.0 - g_x * float(cols_d - 1)) / float(cols_d))
		var cell_h := floorf((grid_h - g_y * float(maxi(0, rows_d - 1))) / float(rows_d))
		var show_lbl := (not compact and cell_h >= 68.0)
		var th_max_h := cell_h - (18.0 if show_lbl else 4.0)
		var th_sz := clampf(minf(cell_w - 6.0, th_max_h), 24.0, 62.0 if not compact else 44.0)
		var total_grid_w := float(cols_d) * cell_w + float(cols_d - 1) * g_x
		var start_gx := roundf(box_card.position.x + (box_card.size.x - total_grid_w) * 0.5)
		var actual_rows := maxi(1, int(ceil(float(show_ids.size()) / float(cols_d))))
		var used_h := float(actual_rows) * cell_h + float(actual_rows - 1) * g_y
		var start_gy := roundf(g_top + maxf(0.0, (grid_h - used_h) * 0.5))

		for idx_s in range(show_ids.size()):
			var cx_d := idx_s % cols_d
			var cy_d := idx_s / cols_d
			var cr_d := Rect2(start_gx + float(cx_d) * (cell_w + g_x), start_gy + float(cy_d) * (cell_h + g_y), cell_w, cell_h)
			if cr_d.end.y <= box_card.end.y - 4.0:
				var th_r := Rect2(roundf(cr_d.position.x + (cell_w - th_sz) * 0.5), cr_d.position.y + 1.0, th_sz, th_sz)
				_draw_thumb_box(th_r, show_ids[idx_s], Color("#FAF6EB"))
				if show_lbl:
					var nm_d := String(db.call("get_item_name", show_ids[idx_s])) if db != null else show_ids[idx_s]
					M.draw_text(self, f, Vector2(cr_d.position.x, th_r.end.y + 14.0), M.fit_text_px(nm_d, cell_w, 12), HORIZONTAL_ALIGNMENT_CENTER, cell_w, 12, M.COL_INK_DEEP)

	M.draw_icon_keycap(self, _sec_btn1_rect, "bag", "取回" if compact else "取回口袋", "normal" if _is_btn_enabled("sec1") else "locked", false, _sec_btn1_rect.has_point(_hover_pos))
	M.draw_icon_keycap(self, _sec_btn2_rect, "bells", "1.5倍卖" if compact else "1.5倍售出", "normal" if _is_btn_enabled("sec2") else "locked", false, _sec_btn2_rect.has_point(_hover_pos))
	M.draw_icon_keycap(self, _sec_btn3_rect, "gift", "10分兑" if compact else "10分换礼", "mint" if _is_btn_enabled("sec3") else "locked", false, _sec_btn3_rect.has_point(_hover_pos))

	# Right Card: Points + Segmented Trophy Progress Bar + 3D Trophy Cards + Coral CTA
	var rx := _right_lcd_r.position.x + r_pad
	var ry := _right_lcd_r.position.y + r_pad
	var rw := _right_lcd_r.size.x - r_pad * 2.0
	M.draw_text(self, f, Vector2(rx, ry + 13.0), "荣誉奖杯进度", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
	M.draw_stat_tile(self, Rect2(rx, ry + 22.0, rw, 48.0 if not compact else 36.0), "star", "可用 / 累计积分", "%d / %d 分" % [bal, lt], M.COL_ACCENT_TEXT, compact)

	var bar_y := ry + (76.0 if not compact else 62.0)
	var bar_r := Rect2(rx, bar_y, rw, 8.0)
	M._draw_chamfer_rect(self, bar_r.position.x, bar_r.position.y, bar_r.size.x, bar_r.size.y, 2.0, Color("#E3DAC8"))
	var frac := clampf(float(lt) / 300.0, 0.0, 1.0)
	if frac > 0.01:
		M._draw_chamfer_rect(self, bar_r.position.x + 1.0, bar_r.position.y + 1.0, maxf(6.0, (bar_r.size.x - 2.0) * frac), bar_r.size.y - 2.0, 2.0, Color("#6BB784"))

	var tr_y := bar_y + (14.0 if not compact else 10.0)
	var pfx_t := "trophy_fish_" if is_fish else "trophy_bug_"
	var tiers := [["bronze", "青铜杯", 100], ["silver", "白银杯", 200], ["gold", "黄金杯", 300]]
	var avail_tr := _cta_rect.position.y - 8.0 - tr_y
	var row_h := clampf(floorf((avail_tr - 10.0) / 3.0), 22.0, 44.0 if _tier == 2 else 36.0)
	for ti in range(3):
		var td: Array = tiers[ti]
		var got := troph_arr.has(String(td[0]))
		var ty := tr_y + float(ti) * (row_h + 5.0)
		if ty + row_h <= _cta_rect.position.y - 4.0:
			M.draw_cozy_card(self, Rect2(rx, ty, rw, row_h), Color("#EBF6EE") if got else Color("#F4EFE3"), Color("#78B68A") if got else Color("#DCD2BD"), Color(0, 0, 0, 0), 4.0)
			var t_ic_sz := row_h - 6.0
			_draw_thumb_box(Rect2(rx + 4.0, ty + 3.0, t_ic_sz, t_ic_sz), pfx_t + String(td[0]), Color("#FAF6EB"))
			M.draw_text(self, f, Vector2(rx + t_ic_sz + 10.0, ty + row_h * 0.5 + 4.5), "%s (%d分)" % [String(td[1]), int(td[2])], HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP if got else M.COL_SCREEN_DIM)
			M.draw_text(self, f, Vector2(rx, ty + row_h * 0.5 + 4.5), "已获" if got else "未达", HORIZONTAL_ALIGNMENT_RIGHT, rw - 8.0, 12, M.COL_ACCENT_TEXT if got else M.COL_SCREEN_DIM)

	var cur_dk := int(clock.call("get_current_day_key")) if clock != null else 0
	var free_hw := int(seasonal_events.get("fish_free_entry_hw_dk" if is_fish else "bug_free_entry_hw_dk")) if seasonal_events != null else -1
	var cta_lbl := "赛会进行中" if d_act else ("已结束 · 仅兑奖" if is_redeem_only else ("免费开启计时赛" if free_hw < cur_dk else "再战一局 · 500"))
	var cta_ok := _is_btn_enabled("cta")
	M.draw_icon_keycap(self, _cta_rect, "fish" if is_fish else "butterfly", cta_lbl, "coral" if cta_ok else "locked", false, _cta_rect.has_point(_hover_pos))


func _draw_fireworks_view(f: Font, compact: bool) -> void:
	var r_pad := 12.0 if _tier == 2 else (10.0 if _tier == 1 else 8.0)
	var lx := _left_lcd_r.position.x + r_pad
	var ly := _left_lcd_r.position.y + r_pad
	var lw := _left_lcd_r.size.x - r_pad * 2.0

	if _tab_rects.size() >= 2:
		M.draw_icon_keycap(self, _tab_rects[0], "gift", "烟火抽签", "mint" if active_subtab == 0 else "normal", active_subtab == 0, _tab_rects[0].has_point(_hover_pos))
		M.draw_icon_keycap(self, _tab_rects[1], "sparkle", "自制礼花", "mint" if active_subtab == 1 else "normal", active_subtab == 1, _tab_rects[1].has_point(_hover_pos))

	var content_y := (_tab_rects[0].end.y + (8.0 if not compact else 5.0)) if not _tab_rects.is_empty() else (ly + 32.0)
	if active_subtab == 0:
		var ev_def: Dictionary = db.call("get_seasonal_event", "fireworks_show") as Dictionary if db != null else {}
		var pool: Array = ev_def.get("raffle_pool", []) as Array
		var cols := 4
		var cg := 8.0 if not compact else 5.0
		var cw := floorf((lw - cg * 3.0) / 4.0)
		var avail_h := _left_lcd_r.end.y - r_pad - content_y
		var ch := clampf(floorf((avail_h - cg) * 0.5), 48.0, 136.0 if _tier == 2 else (112.0 if _tier == 1 else 84.0))
		for i in range(mini(8, pool.size())):
			var iid := String(pool[i])
			var r := Rect2(lx + float(i % cols) * (cw + cg), content_y + float(i / cols) * (ch + cg), cw, ch)
			if r.end.y <= _left_lcd_r.end.y - r_pad + 0.5:
				M.draw_cozy_card(self, r, Color("#F4EFE3"), Color("#DCD2BD"), Color(0, 0, 0, 0), 4.0)
				var th_sz := minf(cw - 12.0, ch - (24.0 if not compact else 8.0))
				var th_y := roundf(r.position.y + (ch - (18.0 if not compact else 0.0) - th_sz) * 0.5)
				_draw_thumb_box(Rect2(roundf(r.position.x + (cw - th_sz) * 0.5), maxf(r.position.y + 4.0, th_y), th_sz, th_sz), iid, Color("#FAF6EB"))
				if not compact:
					var nm := String(db.call("get_item_name", iid)) if db != null else iid
					M.draw_text(self, f, Vector2(r.position.x + 2.0, r.end.y - 5.0), M.fit_text_px(nm, cw - 4.0, 12), HORIZONTAL_ALIGNMENT_CENTER, cw - 4.0, 12, M.COL_INK_DEEP)
	else:
		M.draw_text(self, f, Vector2(lx, content_y + 12.0), "夜空队列 %d/10" % _draft_fw_queue.size(), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ACCENT_TEXT)
		_draw_pager_for(f, "fw_design")
		var q_y := _queue_strip_rect.position.y
		var q_sz := _queue_strip_rect.size.y
		for qi in range(10):
			var qr := Rect2(lx + float(qi) * (q_sz + 4.0), q_y, q_sz, q_sz)
			if qr.end.x <= _left_lcd_r.end.x - r_pad:
				var filled := qi < _draft_fw_queue.size()
				if filled:
					_draw_design_swatch(qr, _draft_fw_queue[qi], true)
				else:
					M.draw_cozy_card(self, qr, Color("#EFE8D8"), Color("#D8CEBA"), Color(0, 0, 0, 0), 2.0)
		var slots_arr: Array = (designs.get("slots") as Array) if (designs != null and designs.get("slots") is Array) else []
		for ir in _item_rects:
			if String(ir.get("kind", "")) != "fw_design":
				continue
			var dr := ir["rect"] as Rect2
			var hov := dr.has_point(_hover_pos)
			var draw_r := Rect2(dr.position + Vector2(0.0, -1.0 if hov else 0.0), dr.size)
			var si := int(ir.get("slot_idx", 0))
			var snm := "图案%d" % (si + 1)
			if si < slots_arr.size() and slots_arr[si] is Dictionary:
				snm = String((slots_arr[si] as Dictionary).get("name", snm))
			var in_q := _draft_fw_queue.has(si)
			M.draw_cozy_card(self, draw_r, Color("#EBF6EE") if in_q else Color("#F4EFE3"), Color("#70B083") if (in_q or hov) else Color("#DCD2BD"), Color("#DFD6C4"), 4.0)
			var sw_sz := minf(draw_r.size.x - 14.0, draw_r.size.y - (22.0 if not compact else 8.0))
			var sw_y := roundf(draw_r.position.y + (draw_r.size.y - (18.0 if not compact else 0.0) - sw_sz) * 0.5)
			var sw_r := Rect2(roundf(draw_r.position.x + (draw_r.size.x - sw_sz) * 0.5), maxf(draw_r.position.y + 4.0, sw_y), sw_sz, sw_sz)
			_draw_design_swatch(sw_r, si, false)
			if in_q:
				M.draw_led(self, Vector2(draw_r.end.x - 11.0, draw_r.position.y + 4.0), true)
			if not compact:
				M.draw_text(self, f, Vector2(draw_r.position.x + 2.0, draw_r.end.y - 5.0), M.fit_text_px(snm, draw_r.size.x - 4.0, 12), HORIZONTAL_ALIGNMENT_CENTER, draw_r.size.x - 4.0, 12, M.COL_INK_DEEP)

	var rx := _right_lcd_r.position.x + r_pad
	var ry := _right_lcd_r.position.y + r_pad
	var rw := _right_lcd_r.size.x - r_pad * 2.0
	M.draw_text(self, f, Vector2(rx, ry + 13.0), "阿灿花火小摊", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
	var draws_n := int(seasonal_events.get("raffle_draws_total")) if seasonal_events != null else 0
	var q_cur := (seasonal_events.get("firework_queue") as Array).size() if (seasonal_events != null and seasonal_events.get("firework_queue") is Array) else 0
	M.draw_stat_tile(self, Rect2(rx, ry + 22.0, rw, 50.0 if not compact else 38.0), "sparkle", "已抽签 / 夜空队列", "%d 次 · %d 发" % [draws_n, q_cur], M.COL_HOT_SIDE, compact)
	if designs != null and designs.get("slots") is Array and not _draft_fw_queue.is_empty():
		var slots_r: Array = designs.get("slots") as Array
		var preview_si := clampi(_draft_fw_queue[0], 0, maxi(0, slots_r.size() - 1))
		if preview_si < slots_r.size() and slots_r[preview_si] is Dictionary:
			var pv_nm := String((slots_r[preview_si] as Dictionary).get("name", "自制礼花"))
			var sky_top := ry + (80.0 if not compact else 64.0)
			var bot_lim := (_sec_btn1_rect.position.y if active_subtab == 1 else _cta_rect.position.y) - (8.0 if not compact else 5.0)
			var sky_h := minf(152.0 if not compact else 72.0, bot_lim - sky_top)
			if sky_h >= (66.0 if not compact else 36.0):
				var sky_r := Rect2(rx, sky_top, rw, sky_h)
				M.draw_cozy_card(self, sky_r, Color("#24263D"), Color("#565B82"), Color("#DCD2BE"), 4.0)
				if compact:
					var sq_c := clampf(sky_h - 10.0, 24.0, 52.0)
					var sw_c := Rect2(sky_r.position.x + 8.0, roundf(sky_r.position.y + (sky_h - sq_c) * 0.5), sq_c, sq_c)
					_draw_design_swatch(sw_c, preview_si, true)
					var cap_x := sw_c.end.x + 8.0
					var cap_w := sky_r.end.x - cap_x - 6.0
					M.draw_text(self, f, Vector2(cap_x, sky_r.position.y + sky_h * 0.5 - 3.0), M.fit_text_px("首发夜空", cap_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("#9CCEE8"))
					M.draw_text(self, f, Vector2(cap_x, sky_r.position.y + sky_h * 0.5 + 13.0), M.fit_text_px(pv_nm, cap_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("#F8D466"))
				else:
					var sq := minf(sky_h - 30.0, 96.0)
					_draw_design_swatch(Rect2(roundf(sky_r.position.x + (rw - sq) * 0.5), sky_r.position.y + 8.0, sq, sq), preview_si, true)
					M.draw_text(self, f, Vector2(sky_r.position.x, sky_r.end.y - 7.0), M.fit_text_px("首发夜空：%s" % pv_nm, rw - 8.0, 12), HORIZONTAL_ALIGNMENT_CENTER, rw, 12, Color("#F8D466"))
	if active_subtab == 1 and _sec_btn1_rect.size.x > 0.0:
		M.draw_icon_keycap(self, _sec_btn1_rect, "close", "清空待排队列", "normal" if _is_btn_enabled("sec1") else "locked", false, _sec_btn1_rect.has_point(_hover_pos))
	M.draw_icon_keycap(self, _cta_rect, "sparkle", "抽签祈福 · 500" if active_subtab == 0 else "装填夜空礼花", "coral" if _is_btn_enabled("cta") else "locked", false, _cta_rect.has_point(_hover_pos))


func _draw_pumpkin_view(f: Font, compact: bool) -> void:
	var r_pad := 12.0 if _tier == 2 else (10.0 if _tier == 1 else 8.0)
	var lx := _left_lcd_r.position.x + r_pad
	var ly := _left_lcd_r.position.y + r_pad
	var lw := _left_lcd_r.size.x - r_pad * 2.0
	var c_cnt := int(pockets.call("count_item", "item_candy")) if pockets != null else 0
	var l_cnt := int(pockets.call("count_item", "item_lollipop")) if pockets != null else 0
	M.draw_text(self, f, Vector2(lx, ly + 13.0), "秋夜糖果袋与珍藏", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
	var tw2 := floorf((lw - 8.0) * 0.5)
	M.draw_stat_tile(self, Rect2(lx, ly + 22.0, tw2, 48.0 if not compact else 36.0), "gift", "水果硬糖", "%d 颗" % c_cnt, M.COL_HOT_SIDE, compact)
	M.draw_stat_tile(self, Rect2(lx + tw2 + 8.0, ly + 22.0, lw - tw2 - 8.0, 48.0 if not compact else 36.0), "star", "琥珀棒棒糖", "%d 支" % l_cnt, M.COL_ACCENT_TEXT, compact)
	var prev_ids := ["furn_spooky_carriage", "furn_pumpkin_throne", "furn_spooky_arch", "furn_spooky_lantern_set"]
	var psz := 60.0 if _tier == 2 else (52.0 if _tier == 1 else 32.0)
	var py_p := ly + (78.0 if not compact else 62.0)
	var pg := floorf((lw - psz * 4.0) / 3.0)
	for i in range(prev_ids.size()):
		var pr := Rect2(lx + float(i) * (psz + pg), py_p, psz, psz)
		if pr.end.x <= _left_lcd_r.end.x - r_pad + 1.0:
			_draw_thumb_box(pr, prev_ids[i])
	var first_pv_y := 0.0
	for ir in _item_rects:
		if String(ir.get("kind", "")) == "pumpkin_villager":
			first_pv_y = (ir["rect"] as Rect2).position.y
			break
	if first_pv_y > 0.0:
		M.draw_text(self, f, Vector2(lx, first_pv_y - 6.0), "赠糖伙伴", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ACCENT_TEXT)
		_draw_pager_for(f, "roster")
		for ir in _item_rects:
			if String(ir.get("kind", "")) != "pumpkin_villager":
				continue
			var vr := ir["rect"] as Rect2
			var vid := String(ir.get("vid", ""))
			var vnm := String(db.call("get_npc_name", vid)) if db != null else vid
			M.draw_icon_keycap(self, vr, "gift", "赠糖给 %s" % vnm, "mint" if _is_btn_enabled("cta") else "locked", false, vr.has_point(_hover_pos))

	var rx := _right_lcd_r.position.x + r_pad
	var ry := _right_lcd_r.position.y + r_pad
	var rw := _right_lcd_r.size.x - r_pad * 2.0
	var tier_c := int(seasonal_events.get("pumpkin_host_tier_claimed")) if seasonal_events != null else 0
	M.draw_text(self, f, Vector2(rx, ry + 13.0), "南瓜爵巡游回礼", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
	M.draw_stat_tile(self, Rect2(rx, ry + 22.0, rw, 48.0 if not compact else 36.0), "star", "马车 / 王座进度", "%d / 2 阶" % tier_c, M.COL_HOT_SIDE, compact)
	if _sec_btn1_rect.size.x > 0.0:
		M.draw_icon_keycap(self, _sec_btn1_rect, "star", "献上棒棒糖换大奖", "mint" if _is_btn_enabled("sec1") else "locked", false, _sec_btn1_rect.has_point(_hover_pos))
	M.draw_icon_keycap(self, _cta_rect, "gift", "献给南瓜爵水果糖", "coral" if _is_btn_enabled("cta") else "locked", false, _cta_rect.has_point(_hover_pos))


func _draw_harvest_view(f: Font, compact: bool) -> void:
	var r_pad := 12.0 if _tier == 2 else (10.0 if _tier == 1 else 8.0)
	var lx := _left_lcd_r.position.x + r_pad
	var ly := _left_lcd_r.position.y + r_pad
	var lw := _left_lcd_r.size.x - r_pad * 2.0
	var ev_h := _current_ev_info()
	var done_arr: Array = _effective_harvest_done(ev_h)
	M.draw_text(self, f, Vector2(lx, ly + 12.0), "四道丰收主菜 (%d/4)" % done_arr.size(), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)

	var ev_def: Dictionary = db.call("get_seasonal_event", "harvest_feast") as Dictionary if db != null else {}
	var courses: Array = ev_def.get("courses", []) as Array
	var grid_bot_y := ly + 24.0
	for ir in _item_rects:
		if String(ir.get("kind", "")) != "harvest_course":
			continue
		var idx := int(ir.get("idx", 0))
		var cr := ir["rect"] as Rect2
		grid_bot_y = maxf(grid_bot_y, cr.end.y)
		var hov := cr.has_point(_hover_pos)
		var draw_r := Rect2(cr.position + Vector2(0.0, -1.0 if hov else 0.0), cr.size)
		var cd: Dictionary = courses[idx] as Dictionary if idx < courses.size() else {}
		var cid := String(cd.get("id", ""))
		var done := done_arr.has(cid)
		var sel := (idx == selected_course_idx)
		var fill_c := Color("#EBF6EE") if done else (Color("#FDF4DF") if sel else Color("#F4EFE3"))
		var bd_c := M.COL_HOT if sel else (Color("#70B083") if done else Color("#DCD2BD"))
		M.draw_cozy_card(self, draw_r, fill_c, bd_c, Color("#DFD6C4"), 4.0)

		# Content-driven Horizontal Split: Large 3D Sculpted Thumbnail on Left + Crisp Title/Reward/Badge on Right!
		var rew_id := String(cd.get("reward_item", ""))
		var rew_nm := String(db.call("get_item_name", rew_id)) if (db != null and not rew_id.is_empty()) else ""
		var t_pad := 8.0 if not compact else 5.0
		var tsz := clampf(draw_r.size.y - t_pad * 2.0, 36.0, 64.0 if _tier == 2 else (54.0 if _tier == 1 else 44.0))
		var tr_c := Rect2(draw_r.position.x + t_pad, roundf(draw_r.position.y + (draw_r.size.y - tsz) * 0.5), tsz, tsz)
		if not rew_id.is_empty():
			_draw_thumb_box(tr_c, rew_id, Color("#FAF6EB"))
		var tx_c := tr_c.end.x + (8.0 if not compact else 5.0)
		var tw_c := draw_r.end.x - tx_c - 6.0
		M.draw_text(self, f, Vector2(tx_c, draw_r.position.y + (22.0 if not compact else 18.0)), M.fit_text_px(String(cd.get("name", cid)), tw_c, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
		if not compact and not rew_nm.is_empty():
			M.draw_text(self, f, Vector2(tx_c, draw_r.position.y + 42.0), M.fit_text_px(rew_nm, tw_c, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("#8A5A28"))
		var badge_h := 20.0 if not compact else 18.0
		var badge_y := draw_r.end.y - t_pad - badge_h
		var badge_r := Rect2(tx_c, badge_y, minf(tw_c, 74.0 if not compact else 56.0), badge_h)
		M.draw_cozy_card(self, badge_r, Color("#D8EEDF") if done else Color("#F8EBD0"), Color("#70B083") if done else Color("#DEB978"), Color(0, 0, 0, 0), 3.0)
		M.draw_text(self, f, Vector2(badge_r.position.x, badge_r.position.y + badge_h * 0.5 + 4.5), "已呈上" if done else "待备齐", HORIZONTAL_ALIGNMENT_CENTER, badge_r.size.x, 12, M.COL_ACCENT_TEXT if done else Color("#8A541C"))

	# Directly beneath 2x2 grid: Full-Course Grand Reward Showcase Card (fills remaining left card harmoniously!)
	var grand_y := grid_bot_y + (8.0 if not compact else 5.0)
	var grand_h := _left_lcd_r.end.y - r_pad - grand_y
	if grand_h >= 40.0:
		var gr_h := Rect2(lx, grand_y, lw, grand_h)
		M.draw_cozy_card(self, gr_h, Color("#FEF4E4"), Color("#DFB97E"), Color(0, 0, 0, 0), 4.0)
		M.draw_text(self, f, Vector2(gr_h.position.x + 10.0, gr_h.position.y + 16.0), "全席圆满礼", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("#7A4618"))
		var grand_ids := ["furn_harvest_feast_table", "furn_harvest_chair", "furn_harvest_table_setting", "furn_harvest_hearth", "furn_harvest_platter"]
		var g_sz := clampf(grand_h - 24.0, 22.0, 48.0 if _tier == 2 else (42.0 if _tier == 1 else 26.0))
		var g_gap := floorf((lw - 20.0 - g_sz * float(grand_ids.size())) / float(grand_ids.size() - 1))
		g_gap = clampf(g_gap, 4.0, 22.0)
		var g_y_th := roundf(gr_h.position.y + 19.0 + maxf(0.0, (grand_h - 22.0 - g_sz) * 0.5))
		for gi in range(grand_ids.size()):
			var gr_i := Rect2(gr_h.position.x + 10.0 + float(gi) * (g_sz + g_gap), g_y_th, g_sz, g_sz)
			if gr_i.end.x <= gr_h.end.x - 6.0 and gr_i.end.y <= gr_h.end.y - 3.0:
				_draw_thumb_box(gr_i, grand_ids[gi], Color("#FAF6EB"))

	# Right Card: Complete Recipe Requirements
	var rx := _right_lcd_r.position.x + r_pad
	var ry := _right_lcd_r.position.y + r_pad
	var rw := _right_lcd_r.size.x - r_pad * 2.0
	var sel_c: Dictionary = courses[selected_course_idx] as Dictionary if selected_course_idx < courses.size() else {}
	M.draw_text(self, f, Vector2(rx, ry + 13.0), M.fit_text_px(String(sel_c.get("name", "丰收佳肴")), rw, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
	var ing_d: Dictionary = sel_c.get("ingredients", {}) as Dictionary
	var iy := ry + 24.0
	var th_i := 28.0 if not compact else 20.0
	var bot_lim := (_sec_btn1_rect.position.y if _sec_btn1_rect.size.x > 0.0 else _cta_rect.position.y) - 6.0
	for ik in ing_d.keys():
		var need := int(ing_d[ik])
		var have := int(pockets.call("count_item", String(ik))) if pockets != null else 0
		var nm := String(db.call("get_item_name", String(ik))) if db != null else String(ik)
		if iy + th_i <= bot_lim:
			_draw_thumb_box(Rect2(rx, iy, th_i, th_i), String(ik))
			M.draw_text(self, f, Vector2(rx + th_i + 8.0, iy + th_i * 0.5 + 4.5), M.fit_text_px("%s %d/%d" % [nm, have, need], rw - th_i - 10.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ACCENT_TEXT if have >= need else M.COL_INK_DEEP)
			iy += th_i + (5.0 if not compact else 3.0)
	var extra_lines: Array[Array] = []
	if sel_c.has("any_of"):
		var opts: Array = sel_c["any_of"] as Array
		var first_o := String(opts[0]) if not opts.is_empty() else "crop_pumpkin_yellow"
		extra_lines.append([first_o, "另需 1 颗异色南瓜（黄/绿/白）", M.COL_INK_DEEP])
	if sel_c.has("any_category"):
		extra_lines.append(["fish_sea_bass", "另需 1 条任意海岛鱼类", M.COL_INK_DEEP])
	if sel_c.has("any_fish_min_price"):
		extra_lines.append(["fish_red_snapper", "另需 1 条 ≥%d 铃钱珍鱼" % int(sel_c["any_fish_min_price"]), M.COL_INK_DEEP])
	if sel_c.has("secret_item"):
		var s_iid := String(sel_c["secret_item"])
		var s_nm := String(db.call("get_item_name", s_iid)) if db != null else s_iid
		extra_lines.append([s_iid, "秘料升级：%s（可选）" % s_nm, M.COL_HOT_SIDE])
	for el in extra_lines:
		if iy + th_i <= bot_lim:
			_draw_thumb_box(Rect2(rx, iy, th_i, th_i), String(el[0]))
			M.draw_text(self, f, Vector2(rx + th_i + 8.0, iy + th_i * 0.5 + 4.5), M.fit_text_px(String(el[1]), rw - th_i - 10.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, el[2] as Color)
			iy += th_i + (4.0 if not compact else 3.0)

	if _sec_btn1_rect.size.x > 0.0:
		M.draw_icon_keycap(self, _sec_btn1_rect, "gift", "向伙伴换食材", "mint" if _is_btn_enabled("sec1") else "locked", false, _sec_btn1_rect.has_point(_hover_pos))
	var is_done := done_arr.has(String(sel_c.get("id", "")))
	M.draw_icon_keycap(self, _cta_rect, "cup", "这道已大功告成" if is_done else "呈交食材入锅", "coral" if _is_btn_enabled("cta") else "locked", false, _cta_rect.has_point(_hover_pos))


func _draw_winter_view(f: Font, compact: bool) -> void:
	var r_pad := 12.0 if _tier == 2 else (10.0 if _tier == 1 else 8.0)
	var lx := _left_lcd_r.position.x + r_pad
	var ly := _left_lcd_r.position.y + r_pad
	var lw := _left_lcd_r.size.x - r_pad * 2.0
	var ev_w := _current_ev_info()
	var deliv_arr: Array = _effective_winter_delivered(ev_w)
	var ros_ids := _ordered_roster_ids()
	M.draw_text(self, f, Vector2(lx, ly + 13.0), "点击伙伴派送星夜礼物 (%d/%d)" % [deliv_arr.size(), maxi(1, ros_ids.size())], HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
	_draw_pager_for(f, "roster")
	var has_sack := pockets != null and int(pockets.call("count_item", "item_magic_gift_sack")) > 0
	var last_row_y := ly + 24.0
	for ir in _item_rects:
		if String(ir.get("kind", "")) != "winter_villager":
			continue
		var wr := ir["rect"] as Rect2
		last_row_y = maxf(last_row_y, wr.end.y)
		var vid := String(ir.get("vid", ""))
		var vnm := String(db.call("get_npc_name", vid)) if db != null else vid
		var sent := deliv_arr.has(vid)
		var can_send := (not sent) and has_sack
		M.draw_cozy_card(self, wr, Color("#EBF6EE") if sent else (Color("#FDF5E4") if can_send else Color("#F4EFE3")), Color("#70B083") if sent else (M.COL_HOT if (can_send and wr.has_point(_hover_pos)) else Color("#DCD2BD")), Color(0, 0, 0, 0), 4.0)
		M.draw_led(self, Vector2(wr.position.x + 6.0, roundf(wr.position.y + (wr.size.y - 8.0) * 0.5)), sent)
		M.draw_text(self, f, Vector2(wr.position.x + 18.0, wr.position.y + wr.size.y * 0.5 + 4.5), M.fit_text_px(vnm, wr.size.x * 0.50, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
		var st_s := "已送" if sent else ("派礼" if has_sack else "需袋")
		M.draw_text(self, f, Vector2(wr.position.x, wr.position.y + wr.size.y * 0.5 + 4.5), st_s, HORIZONTAL_ALIGNMENT_RIGHT, wr.size.x - 7.0, 12, M.COL_ACCENT_TEXT if sent else (M.COL_HOT_SIDE if has_sack else M.COL_SCREEN_DIM))

	# Directly follow roster rows with Winter Milestone Keepsake Gallery (zero empty void for 2 or 10 villagers!)
	var gal_y := last_row_y + (10.0 if not compact else 6.0)
	var gal_h := _left_lcd_r.end.y - r_pad - gal_y
	if gal_h >= 46.0:
		var gr_w := Rect2(lx, gal_y, lw, gal_h)
		M.draw_cozy_card(self, gr_w, Color("#FDF2F0"), Color("#DFACA8"), Color(0, 0, 0, 0), 4.0)
		M.draw_text(self, f, Vector2(gr_w.position.x + 10.0, gr_w.position.y + 16.0), "星夜礼单", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("#7A3030"))
		var w_gal := ["furn_festive_wreath", "furn_festive_stocking", "furn_festive_sleigh", "photo_xueling", "toy_winter_music_box"]
		var w_caps := ["花环", "长袜", "雪橇", "相框", "音乐盒"]
		var show_cap := (not compact and gal_h >= 96.0)
		var w_sz := clampf(minf(floorf((lw - 20.0 - 32.0) / 5.0), gal_h - (42.0 if show_cap else 26.0)), 24.0, 62.0 if _tier == 2 else (52.0 if _tier == 1 else 32.0))
		var wg_x := floorf((lw - 20.0 - w_sz * 5.0) / 4.0)
		var wy_g := roundf(gr_w.position.y + 22.0 + maxf(0.0, (gal_h - 24.0 - w_sz - (16.0 if show_cap else 0.0)) * 0.5))
		for wi_g in range(w_gal.size()):
			var wr_g := Rect2(gr_w.position.x + 10.0 + float(wi_g) * (w_sz + wg_x), wy_g, w_sz, w_sz)
			if wr_g.end.x <= gr_w.end.x - 6.0 and wr_g.end.y <= gr_w.end.y - 4.0:
				_draw_thumb_box(wr_g, w_gal[wi_g], Color("#FAF6EB"))
				if show_cap:
					M.draw_text(self, f, Vector2(wr_g.position.x - 2.0, wr_g.end.y + 13.0), w_caps[wi_g], HORIZONTAL_ALIGNMENT_CENTER, w_sz + 4.0, 12, M.COL_INK_DEEP)

	var rx := _right_lcd_r.position.x + r_pad
	var ry := _right_lcd_r.position.y + r_pad
	var rw := _right_lcd_r.size.x - r_pad * 2.0
	M.draw_text(self, f, Vector2(rx, ry + 13.0), "雪铃星夜礼程", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
	var is_d25 := bool(ev_w.get("dec25_stocking_window", false))
	M.draw_stat_tile(self, Rect2(rx, ry + 22.0, rw, 48.0 if not compact else 36.0), "gift", "花环 / 长袜 / 雪橇", "1人 / 半数 / 全岛", M.COL_ACCENT_TEXT, compact)
	var w_items := ["photo_xueling", "toy_winter_music_box"] if is_d25 else ["furn_festive_wreath", "furn_festive_stocking", "furn_festive_sleigh"]
	var wsz := 56.0 if _tier == 2 else (46.0 if _tier == 1 else 30.0)
	var wy_i := ry + (80.0 if not compact else 64.0)
	if wy_i + wsz <= _cta_rect.position.y - 6.0:
		for i_w in range(w_items.size()):
			var r_wi := Rect2(rx + float(i_w) * (wsz + 8.0), wy_i, wsz, wsz)
			if r_wi.end.x <= _right_lcd_r.end.x - r_pad + 1.0:
				_draw_thumb_box(r_wi, w_items[i_w])
	var cta_w := "开启壁挂长袜领回礼" if is_d25 else ("已领星夜礼物袋" if not _is_btn_enabled("cta") else "领取星夜礼物袋")
	M.draw_icon_keycap(self, _cta_rect, "gift", cta_w, "coral" if _is_btn_enabled("cta") else "locked", false, _cta_rect.has_point(_hover_pos))


func _draw_nye_view(f: Font, compact: bool) -> void:
	var r_pad := 12.0 if _tier == 2 else (10.0 if _tier == 1 else 8.0)
	var lx := _left_lcd_r.position.x + r_pad
	var ly := _left_lcd_r.position.y + r_pad
	var lw := _left_lcd_r.size.x - r_pad * 2.0
	var ev_n := _current_ev_info()
	var is_celeb := (String(ev_n.get("phase", "")) == "celebration")
	var cd_txt := String(ev_n.get("countdown_text", "00:00:12"))
	var celeb_y := int(ev_n.get("celebration_year", 2027))

	var star_pts := [[0.14, 0.22], [0.84, 0.20], [0.22, 0.72], [0.78, 0.68], [0.50, 0.24], [0.34, 0.34], [0.68, 0.36]]
	for sp_i in range(star_pts.size()):
		var sp: Array = star_pts[sp_i]
		var sx := roundf(_left_lcd_r.position.x + _left_lcd_r.size.x * float(sp[0]))
		var sy := roundf(_left_lcd_r.position.y + _left_lcd_r.size.y * float(sp[1]))
		var sc := Color("#F8D466") if (sp_i % 2 == 0) else Color("#9CCEE8")
		draw_rect(Rect2(sx - 1.0, sy - 3.0, 2.0, 6.0), sc, true)
		draw_rect(Rect2(sx - 3.0, sy - 1.0, 6.0, 2.0), sc, true)

	M.draw_text(self, f, Vector2(lx, ly + 14.0), "跨年零点倒计时" if not is_celeb else "新年盛典已开启", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("#9CCEE8"))
	var big_y := roundf(_left_lcd_r.position.y + _left_lcd_r.size.y * 0.54)
	var big_col := Color("#F8D466") if is_celeb else Color("#8FD6A0")
	M.draw_text(self, f, Vector2(lx, big_y), cd_txt, HORIZONTAL_ALIGNMENT_CENTER, lw, 24, big_col)
	var sub_n := ("%d 新年快乐" % celeb_y if is_celeb else "零点启幕")
	M.draw_text(self, f, Vector2(lx, _left_lcd_r.end.y - r_pad - 6.0), M.fit_text_px(sub_n, lw, 12), HORIZONTAL_ALIGNMENT_CENTER, lw, 12, Color("#FAF4E6"))

	var rx := _right_lcd_r.position.x + r_pad
	var ry := _right_lcd_r.position.y + r_pad
	var rw := _right_lcd_r.size.x - r_pad * 2.0
	M.draw_text(self, f, Vector2(rx, ry + 13.0), "广场跨年补给", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
	M.draw_stat_tile(self, Rect2(rx, ry + 22.0, rw, 48.0 if not compact else 36.0), "sparkle", "迎新好礼", "荧光棒 + 气泡饮", M.COL_HOT_SIDE, compact)
	var nye_items := ["item_glow_lightstick", "item_sparkling_cider", "hat_nye_silk_top", "furn_new_year_arch"]
	var n_sz := floorf((rw - 18.0) / 4.0)
	n_sz = clampf(n_sz, 28.0, 58.0 if _tier == 2 else (50.0 if _tier == 1 else 32.0))
	var n_y := ry + (80.0 if not compact else 64.0)
	var nye_bot := (_sec_btn1_rect.position.y if _sec_btn1_rect.size.x > 0.0 else _cta_rect.position.y) - 8.0
	if n_y + n_sz <= nye_bot:
		var ng := floorf((rw - n_sz * 4.0) / 3.0)
		for ni in range(nye_items.size()):
			var nr := Rect2(rx + float(ni) * (n_sz + ng), n_y, n_sz, n_sz)
			if nr.end.x <= _right_lcd_r.end.x - r_pad + 1.0:
				_draw_thumb_box(nr, nye_items[ni])
	var guide_y := n_y + n_sz + (10.0 if not compact else 6.0)
	if nye_bot - guide_y >= (48.0 if not compact else 36.0):
		var gr := Rect2(rx, guide_y, rw, nye_bot - guide_y)
		M.draw_cozy_card(self, gr, Color("#F2F4FB"), Color("#C6CEE8"), Color(0, 0, 0, 0), 4.0)
		M.draw_text(self, f, Vector2(gr.position.x + 10.0, gr.position.y + (22.0 if not compact else 16.0)), "跨年迎新礼", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("#354070"))
		M.draw_text(self, f, Vector2(gr.position.x + 10.0, gr.position.y + (44.0 if not compact else 34.0)), M.fit_text_px("金色拱门 · +1,000 里", rw - 20.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ACCENT_TEXT)
	if _sec_btn1_rect.size.x > 0.0:
		M.draw_icon_keycap(self, _sec_btn1_rect, "star", "购丝绸礼帽 · 500", "normal" if _is_btn_enabled("sec1") else "locked", false, _sec_btn1_rect.has_point(_hover_pos))
	var cta_n := ("举杯迎新年 · +1000" if _is_btn_enabled("cta") else "已举杯迎 %d" % celeb_y) if is_celeb else ("领取免费应援包" if _is_btn_enabled("cta") else "今年应援包已领")
	M.draw_icon_keycap(self, _cta_rect, "sparkle", cta_n, "coral" if _is_btn_enabled("cta") else "locked", false, _cta_rect.has_point(_hover_pos))


func _draw_spring_view(f: Font, compact: bool) -> void:
	var r_pad := 12.0 if _tier == 2 else (10.0 if _tier == 1 else 8.0)
	var lx := _left_lcd_r.position.x + r_pad
	var ly := _left_lcd_r.position.y + r_pad
	var lw := _left_lcd_r.size.x - r_pad * 2.0
	var ev_s := _current_ev_info()
	var gr_arr: Array = _effective_spring_greeted(ev_s)
	var ros_ids := _ordered_roster_ids()
	var is_live := (String(ev_s.get("id", "")) == "spring_festival" and not bool(ev_s.get("rolled_back", false)))

	M.draw_text(self, f, Vector2(lx, ly + 13.0), "给全岛伙伴拜年送福 (%d/%d)" % [gr_arr.size(), maxi(1, ros_ids.size())], HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("#7A2622"))
	_draw_pager_for(f, "roster")
	var last_row_y := ly + 22.0
	for ir in _item_rects:
		if String(ir.get("kind", "")) != "spring_villager":
			continue
		var sr := ir["rect"] as Rect2
		last_row_y = maxf(last_row_y, sr.end.y)
		var vid := String(ir.get("vid", ""))
		var vnm := String(db.call("get_npc_name", vid)) if db != null else vid
		var done := gr_arr.has(vid)
		var can_g := is_live and not done
		var fill_s := Color("#EBF6EE") if done else (Color("#FDF1E8") if can_g else Color("#F4EFE3"))
		var bd_s := Color("#70B083") if done else (Color("#D9564E") if (can_g and sr.has_point(_hover_pos)) else Color("#DFB8AC"))
		M.draw_cozy_card(self, sr, fill_s, bd_s, Color(0, 0, 0, 0), 4.0)
		M.draw_led(self, Vector2(sr.position.x + 6.0, roundf(sr.position.y + (sr.size.y - 8.0) * 0.5)), done)
		M.draw_text(self, f, Vector2(sr.position.x + 18.0, sr.position.y + sr.size.y * 0.5 + 4.5), M.fit_text_px(vnm, sr.size.x * 0.52, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
		var st_s := "已拜年" if done else ("拜年" if is_live else "佳节开放")
		M.draw_text(self, f, Vector2(sr.position.x, sr.position.y + sr.size.y * 0.5 + 4.5), st_s, HORIZONTAL_ALIGNMENT_RIGHT, sr.size.x - 7.0, 12, M.COL_ACCENT_TEXT if done else (Color("#C2423A") if is_live else M.COL_SCREEN_DIM))

	# Directly below villager rows (ZERO dead gap for 2 villagers, snug fit even for all 10 villagers!)
	var cur_y := last_row_y + (8.0 if not compact else 5.0)
	var rem_h := _left_lcd_r.end.y - r_pad - cur_y
	if rem_h >= 40.0:
		var ban_h := (60.0 if rem_h >= 165.0 else (48.0 if rem_h >= 106.0 else 0.0)) if not compact else (44.0 if rem_h >= 96.0 else 0.0)
		if ban_h > 0.0:
			var br := Rect2(lx, cur_y, lw, ban_h)
			M.draw_cozy_card(self, br, Color("#FEF2EB"), Color("#E6B5A8"), Color(0, 0, 0, 0), 4.0)
			var b_th := ban_h - 10.0
			_draw_thumb_box(Rect2(br.position.x + 6.0, br.position.y + 5.0, b_th, b_th), "furn_spring_lion_arch", Color("#FAF6EB"))
			var bx_t := br.position.x + b_th + 14.0
			var bw_t := br.end.x - bx_t - 8.0
			M.draw_text(self, f, Vector2(bx_t, br.position.y + (22.0 if not compact else 18.0)), "全岛拜年圆满大礼" if not compact else "全岛拜年圆满礼", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("#8A2A24"))
			var ban_sub := "新春迎福大牌楼 + 1,000 里数 + 拱手作揖" if not compact else "牌楼 + 1000里数 + 作揖"
			M.draw_text(self, f, Vector2(bx_t, br.position.y + (43.0 if not compact else 35.0)), M.fit_text_px(ban_sub, bw_t, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
			cur_y = br.end.y + (8.0 if not compact else 5.0)
			rem_h = _left_lcd_r.end.y - r_pad - cur_y

		# Adaptive Spring Festival Keepsake Gallery: 2 rows x 4 (8 items w/ labels) when spacious, 1 row x 5 when 10 villagers!
		if rem_h >= 34.0:
			var gal_r := Rect2(lx, cur_y, lw, rem_h)
			M.draw_cozy_card(self, gal_r, Color("#F6EFE2"), Color("#E0CDB9"), Color(0, 0, 0, 0), 4.0)
			var use_2rows := (rem_h >= (138.0 if not compact else 88.0))
			var sp_ids := ["furn_spring_lion_arch", "furn_spring_kumquat_tree", "furn_spring_dumpling_platter", "furn_spring_couplet_screen", "hat_lion_dance_hood", "furn_spring_rice_cake_box", "item_spring_lantern_hand", "item_red_envelope"] if use_2rows else ["furn_spring_kumquat_tree", "furn_spring_dumpling_platter", "furn_spring_couplet_screen", "hat_lion_dance_hood", "furn_spring_rice_cake_box"]
			var cols_sp := 4 if use_2rows else 5
			var rows_sp := 2 if use_2rows else 1
			var top_off := 22.0 if (not compact and rem_h >= 72.0) else 5.0
			if top_off >= 18.0:
				M.draw_text(self, f, Vector2(gal_r.position.x + 10.0, gal_r.position.y + 16.0), "新春限定年货与拜年珍藏", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("#8A2A24"))
			var g_sp := 8.0 if not compact else 5.0
			var avail_g_h := rem_h - top_off - 6.0
			var cw_sp := floorf((lw - 16.0 - g_sp * float(cols_sp - 1)) / float(cols_sp))
			var ch_sp := floorf((avail_g_h - g_sp * float(rows_sp - 1)) / float(rows_sp))
			var lbl_sp := (not compact and ch_sp >= 62.0)
			var th_sp := clampf(minf(cw_sp - 6.0, ch_sp - (18.0 if lbl_sp else 2.0)), 22.0, 58.0 if _tier == 2 else (50.0 if _tier == 1 else 36.0))
			var tot_w := float(cols_sp) * cw_sp + float(cols_sp - 1) * g_sp
			var sx_0 := roundf(gal_r.position.x + (lw - tot_w) * 0.5)
			var tot_h := float(rows_sp) * ch_sp + float(rows_sp - 1) * g_sp
			var sy_0 := roundf(gal_r.position.y + top_off + maxf(0.0, (avail_g_h - tot_h) * 0.5))
			for idx_sp in range(sp_ids.size()):
				var cx_s := idx_sp % cols_sp
				var cy_s := idx_sp / cols_sp
				var cr_s := Rect2(sx_0 + float(cx_s) * (cw_sp + g_sp), sy_0 + float(cy_s) * (ch_sp + g_sp), cw_sp, ch_sp)
				var thr_s := Rect2(roundf(cr_s.position.x + (cw_sp - th_sp) * 0.5), cr_s.position.y + 1.0, th_sp, th_sp)
				if thr_s.end.y <= gal_r.end.y - 3.0:
					_draw_thumb_box(thr_s, sp_ids[idx_sp], Color("#FCEFE8"))
					if lbl_sp:
						var snm: String = String(db.call("get_item_name", sp_ids[idx_sp])) if db != null else String(sp_ids[idx_sp])
						M.draw_text(self, f, Vector2(cr_s.position.x, thr_s.end.y + 14.0), M.fit_text_px(snm, cw_sp, 12), HORIZONTAL_ALIGNMENT_CENTER, cw_sp, 12, M.COL_INK_DEEP)

	# Right Card: Lunar Year Banner, Red Envelope + Fair Draw 3D showcase & buttons
	var rx := _right_lcd_r.position.x + r_pad
	var ry := _right_lcd_r.position.y + r_pad
	var rw := _right_lcd_r.size.x - r_pad * 2.0
	var day_lbl := "除夕守岁夜" if String(ev_s.get("phase", "")) == "eve" else ("正月初%d · 迎春" % clampi(int(ev_s.get("spring_day_index", 1)), 1, 3))
	M.draw_text(self, f, Vector2(rx, ry + 13.0), "福圆新春年货亭", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("#7A2622"))
	M.draw_stat_tile(self, Rect2(rx, ry + 22.0, rw, 48.0 if not compact else 36.0), "gift", day_lbl, "红封 1,688 + 宫灯", Color("#C2423A"), compact)
	var r_items := ["item_red_envelope", "item_spring_lantern_hand", "furn_spring_rice_cake_box"]
	var r_sz := clampf(floorf((rw - 16.0) / 3.0), 30.0, 68.0 if _tier == 2 else (58.0 if _tier == 1 else 36.0))
	var r_y := ry + (78.0 if not compact else 64.0)
	var sp_bot := (_sec_btn1_rect.position.y if _sec_btn1_rect.size.x > 0.0 else _cta_rect.position.y) - 8.0
	if r_y + r_sz <= sp_bot:
		var rg_r := floorf((rw - r_sz * 3.0) / 2.0)
		for ri in range(r_items.size()):
			var rr := Rect2(rx + float(ri) * (r_sz + rg_r), r_y, r_sz, r_sz)
			if rr.end.x <= _right_lcd_r.end.x - r_pad + 1.0:
				_draw_thumb_box(rr, r_items[ri], Color("#FCEFE8"))
	var sp_note_y := r_y + r_sz + (10.0 if not compact else 6.0)
	if sp_bot - sp_note_y >= (48.0 if not compact else 36.0):
		var nr_s := Rect2(rx, sp_note_y, rw, sp_bot - sp_note_y)
		M.draw_cozy_card(self, nr_s, Color("#FEF5EA"), Color("#E6C49E"), Color(0, 0, 0, 0), 4.0)
		M.draw_text(self, f, Vector2(nr_s.position.x + 10.0, nr_s.position.y + (22.0 if not compact else 16.0)), "新春年货 · 6 款", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("#8A3A20"))
		M.draw_text(self, f, Vector2(nr_s.position.x + 10.0, nr_s.position.y + (44.0 if not compact else 34.0)), M.fit_text_px("除夕初一 · 新春焰火", rw - 20.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("#C2423A"))
	if _sec_btn1_rect.size.x > 0.0:
		M.draw_icon_keycap(self, _sec_btn1_rect, "sparkle", "新春年货抽签 · 500", "gold" if _is_btn_enabled("sec1") else "locked", false, _sec_btn1_rect.has_point(_hover_pos))
	var cta_s := "领压岁红封 · +1688" if _is_btn_enabled("cta") else "今年压岁红封已领"
	M.draw_icon_keycap(self, _cta_rect, "gift", cta_s, "coral" if _is_btn_enabled("cta") else "locked", false, _cta_rect.has_point(_hover_pos))


func _draw_cherry_view(f: Font, compact: bool) -> void:
	var r_pad := 12.0 if _tier == 2 else (10.0 if _tier == 1 else 8.0)
	var lx := _left_lcd_r.position.x + r_pad
	var ly := _left_lcd_r.position.y + r_pad
	var lw := _left_lcd_r.size.x - r_pad * 2.0
	var caught := int(seasonal_events.get("petals_caught_total")) if seasonal_events != null else 0
	var p_cnt := int(pockets.call("count_item", "cherry_blossom_petal")) if pockets != null else 0
	M.draw_text(self, f, Vector2(lx, ly + 13.0), "樱花风物手账", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
	M.draw_stat_tile(self, Rect2(lx, ly + 22.0, lw, 48.0 if not compact else 36.0), "leaf", "口袋花瓣 / 累计捕获", "%d / %d 片" % [p_cnt, caught], M.COL_HOT_SIDE, compact)
	var guide_r := Rect2(lx, ly + (80.0 if not compact else 64.0), lw, _left_lcd_r.end.y - r_pad - (ly + (80.0 if not compact else 64.0)))
	if guide_r.size.y >= 60.0:
		M.draw_cozy_card(self, guide_r, Color("#FDF2F6"), Color("#E6B8CA"), Color(0, 0, 0, 0), 4.0)
		var p_sz := clampf(minf(guide_r.size.y - 24.0, 82.0 if not compact else 44.0), 32.0, 82.0)
		_draw_thumb_box(Rect2(guide_r.position.x + 12.0, roundf(guide_r.position.y + (guide_r.size.y - p_sz) * 0.5), p_sz, p_sz), "cherry_blossom_petal", Color("#FAF6EB"))
		var gx := guide_r.position.x + p_sz + 22.0
		var gw := guide_r.end.x - gx - 10.0
		M.draw_text(self, f, Vector2(gx, guide_r.position.y + (32.0 if not compact else 24.0)), "樱花花瓣", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("#7A3950"))
		M.draw_text(self, f, Vector2(gx, guide_r.position.y + (54.0 if not compact else 42.0)), M.fit_text_px("捕虫网接瓣 · 6 款限定", gw, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
	var rx := _right_lcd_r.position.x + r_pad
	var ry := _right_lcd_r.position.y + r_pad
	var rw := _right_lcd_r.size.x - r_pad * 2.0
	M.draw_text(self, f, Vector2(rx, ry + 13.0), "6 款限定樱花手作", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
	var cb_items := ["furn_outdoor_picnic_set", "furn_blossom_viewing_lantern", "furn_cherry_blossom_bonsai", "furn_cherry_blossom_branches", "furn_cherry_blossom_pond_stone", "furn_sakura_petal_pile"]
	var avail_cb := _cta_rect.position.y - 8.0 - (ry + 24.0)
	var cb_g := 8.0 if not compact else 5.0
	var cb_w := floorf((rw - cb_g * 2.0) / 3.0)
	var cb_h := floorf((avail_cb - cb_g) * 0.5)
	var cb_sz := clampf(minf(cb_w, cb_h - (14.0 if not compact else 0.0)), 28.0, 74.0 if _tier == 2 else (62.0 if _tier == 1 else 36.0))
	for cbi in range(cb_items.size()):
		var cx_b := rx + float(cbi % 3) * (cb_w + cb_g)
		var cy_b := ry + 24.0 + float(cbi / 3) * (cb_h + cb_g)
		var cbr := Rect2(roundf(cx_b + (cb_w - cb_sz) * 0.5), cy_b, cb_sz, cb_sz)
		if cbr.end.x <= _right_lcd_r.end.x - r_pad + 1.0 and cbr.end.y <= _cta_rect.position.y - 4.0:
			_draw_thumb_box(cbr, cb_items[cbi])
			if not compact and cbr.end.y + 14.0 <= _cta_rect.position.y - 4.0:
				var cnm: String = String(db.call("get_item_name", cb_items[cbi])) if db != null else String(cb_items[cbi])
				M.draw_text(self, f, Vector2(cx_b, cbr.end.y + 13.0), M.fit_text_px(cnm, cb_w, 12), HORIZONTAL_ALIGNMENT_CENTER, cb_w, 12, M.COL_INK_DEEP)
	M.draw_icon_keycap(self, _cta_rect, "leaf", "出发捕捉樱花花瓣", "coral", false, _cta_rect.has_point(_hover_pos))
