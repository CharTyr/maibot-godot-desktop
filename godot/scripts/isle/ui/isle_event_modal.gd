extends Control
class_name IsleEventModal
## Cozy Rounded MaiValley Seasonal Festival Modal (M8).
## 3-Tier responsive zero-overflow geometry via M.ui_tier + dedicated bunting canopy,
## cached ImageTexture fireworks pattern swatches (zero per-frame 19k draw_rect storm),
## pixel pager chevrons, crisp 12px/24px integer typography, tactile M.KeycapState,
## and modular per-event views in IsleEventModalViews.

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const IsleSeasonalEventsScript = preload("res://scripts/isle/facilities/isle_seasonal_events.gd")
const Views = preload("res://scripts/isle/ui/isle_event_modal_views.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")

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

# In-modal visible result feedback strip
var _fb_text: String = ""
var _fb_ok: bool = true
var _fb_item_id: String = ""
var _fb_ttl: float = 0.0
var _kstate: M.KeycapState = M.KeycapState.new()
var _fw_tex_cache: Dictionary = {} # "%s|%s" -> ImageTexture

var _tier: int = 2 # 0=Compact (540x360), 1=Medium/2xDesktop (640x360 / 660x414 / 800x500), 2=Large (1320x828 native)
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
var _ev_info_cache_frame: int = -1
var _ev_info_cache: Dictionary = {}


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	set_process(false)
	if not resized.is_connected(_on_resized):
		resized.connect(_on_resized)


func _sync_process_state() -> void:
	var need := is_open and visible and (_fb_ttl > 0.0 or active_event_id in ["nye_countdown", "fishing_tourney", "bug_off"])
	set_process(need and DisplayServer.get_name() != "headless")


func _on_resized() -> void:
	if is_open:
		_compute_layout()
		queue_redraw()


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
	_sync_process_state()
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
	_fw_tex_cache.clear()
	_kstate.reset(self)
	clear_feedback()
	_draft_fw_queue.clear()
	if seasonal_events != null and seasonal_events.get("firework_queue") is Array:
		for si in (seasonal_events.get("firework_queue") as Array):
			_draft_fw_queue.append(int(si))
	if _draft_fw_queue.is_empty() and designs != null and designs.get("slots") is Array and not (designs.get("slots") as Array).is_empty():
		_draft_fw_queue = [0]
	is_open = true
	visible = true
	_ev_info_cache_frame = -1
	_compute_layout()
	_sync_process_state()
	ValleyPocketUiTheme.play_sfx("open", self)
	IsleMotionScript.animate_modal_open(self)
	queue_redraw()


func close_modal() -> void:
	if not is_open:
		return
	is_open = false
	set_process(false)
	_fw_tex_cache.clear()
	_item_rects.clear()
	_ev_info_cache_frame = -1
	_ev_info_cache.clear()
	_kstate.reset(self)
	IsleMotionScript.animate_modal_close(self, func() -> void: closed.emit())


func _process(delta: float) -> void:
	if not is_open or not visible:
		set_process(false)
		return
	if _fb_ttl > 0.0:
		_fb_ttl = maxf(0.0, _fb_ttl - delta)
		if _fb_ttl <= 0.0:
			clear_feedback()
			queue_redraw()
			_sync_process_state()
	if active_event_id in ["nye_countdown", "fishing_tourney", "bug_off"]:
		_live_tick_accum += delta
		if _live_tick_accum >= 0.35:
			_live_tick_accum = 0.0
			_ev_info_cache_frame = -1
			queue_redraw()


func _collect_hit_rects() -> Dictionary:
	var hits: Dictionary = {
		"close": _close_rect,
	}
	if _cta_rect.has_area() and _is_btn_enabled("cta"):
		hits["cta"] = _cta_rect
	if _sec_btn1_rect.has_area() and _is_btn_enabled("sec1"):
		hits["sec1"] = _sec_btn1_rect
	if _sec_btn2_rect.has_area() and _is_btn_enabled("sec2"):
		hits["sec2"] = _sec_btn2_rect
	if _sec_btn3_rect.has_area() and _is_btn_enabled("sec3"):
		hits["sec3"] = _sec_btn3_rect
	for ti in range(_tab_rects.size()):
		hits["tab_%d" % ti] = _tab_rects[ti]
	for ii in range(_item_rects.size()):
		hits["item_%d" % ii] = _item_rects[ii]["rect"] as Rect2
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
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if handle_click(mb.position):
				accept_event()


func _unhandled_input(event: InputEvent) -> void:
	if not is_open or not visible:
		return
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		var vp := get_viewport()
		if vp != null:
			var fo := vp.gui_get_focus_owner()
			if fo is LineEdit or fo is TextEdit:
				return
		if (event as InputEventKey).keycode == KEY_ESCAPE:
			ValleyPocketUiTheme.play_sfx("close", self)
			close_modal()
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
	if seasonal_events == null or clock == null:
		return {}
	var pf := int(Engine.get_process_frames())
	if pf != _ev_info_cache_frame or _ev_info_cache.is_empty():
		_ev_info_cache_frame = pf
		_ev_info_cache = seasonal_events.call("evaluate_active_event", clock, db) as Dictionary
	return _ev_info_cache


func _effective_pumpkin_tier(ev: Dictionary) -> int:
	if seasonal_events == null:
		return 0
	var gy := int(ev.get("year", 2026))
	if int(seasonal_events.get("pumpkin_host_tier_year")) == gy:
		return int(seasonal_events.get("pumpkin_host_tier_claimed"))
	return 0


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
	var prev_i := -1
	var next_i := -1
	var page_idx := 0
	var page_cnt := 1
	for idx_ir in range(_item_rects.size()):
		var ir := _item_rects[idx_ir]
		if String(ir.get("pager", "")) != pager_id:
			continue
		if String(ir.get("kind", "")) == "page_prev":
			prev_r = ir["rect"] as Rect2
			prev_i = idx_ir
			page_idx = int(ir.get("page_idx", 0))
			page_cnt = int(ir.get("page_cnt", 1))
		elif String(ir.get("kind", "")) == "page_next":
			next_r = ir["rect"] as Rect2
			next_i = idx_ir
	if prev_r.size.x <= 0.0 or next_r.size.x <= 0.0:
		return
	var pk := "item_%d" % prev_i
	var nk := "item_%d" % next_i
	M.draw_icon_keycap(self, prev_r, "chevron_left", "", "normal", _kstate.is_pressed(pk), _kstate.is_hovered(pk))
	M.draw_icon_keycap(self, next_r, "chevron_right", "", "normal", _kstate.is_pressed(nk), _kstate.is_hovered(nk))
	var mid_x := prev_r.end.x
	var mid_w := next_r.position.x - prev_r.end.x
	M.draw_text(self, f, Vector2(mid_x, M.text_baseline_y(prev_r.position.y, prev_r.size.y, 12)), "%d/%d" % [page_idx + 1, page_cnt], HORIZONTAL_ALIGNMENT_CENTER, mid_w, 12, M.COL_ACCENT_TEXT)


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
	var ui_t := M.ui_tier(vs)
	var pw := 512.0
	var ph := 334.0
	if vs.x >= 860.0 and vs.y >= 540.0:
		_tier = 2
		pw = 784.0
		ph = 496.0
	elif vs.x >= 700.0 and vs.y >= 440.0:
		_tier = 1
		pw = 736.0
		ph = 458.0
	elif ui_t == M.TIER_DESKTOP:
		_tier = 1
		pw = 636.0
		ph = 396.0
	elif ui_t == M.TIER_WIDE_SHORT:
		_tier = 1
		pw = 616.0
		ph = 344.0
	else:
		_tier = 0
		pw = 512.0
		ph = 334.0

	pw = minf(pw, vs.x - 14.0)
	ph = minf(ph, vs.y - 14.0)
	var px := roundf((vs.x - pw) * 0.5)
	var py := roundf((vs.y - ph) * 0.5)
	_panel_rect = Rect2(px, py, pw, ph)

	var is_tall := (ph >= 420.0)
	var pad := 16.0 if _tier == 2 else (14.0 if is_tall else 10.0)
	var canopy_h := 10.0 if is_tall else 8.0
	var hdr_h := 30.0 if _tier == 2 else (28.0 if is_tall else 24.0)
	var gap := 12.0 if _tier == 2 else (10.0 if is_tall else 8.0)

	var hy := py + pad + canopy_h
	_close_rect = Rect2(px + pw - pad - hdr_h, hy, hdr_h, hdr_h)
	_strip_rect = Rect2()

	var fb_h := (26.0 if is_tall else 22.0) if not _fb_text.is_empty() else 0.0
	var body_y := hy + hdr_h + (8.0 if is_tall else 6.0)
	var body_h := py + ph - pad - body_y - (fb_h + 6.0 if fb_h > 0.0 else 0.0)
	if fb_h > 0.0:
		_feedback_rect = Rect2(px + pad, py + ph - pad - fb_h, pw - pad * 2.0, fb_h)
	else:
		_feedback_rect = Rect2()

	var left_w := roundf((pw - pad * 2.0 - gap) * (0.585 if _tier >= 1 else 0.555))
	var right_w := pw - pad * 2.0 - gap - left_w
	_left_lcd_r = Rect2(px + pad, body_y, left_w, body_h)
	_right_lcd_r = Rect2(_left_lcd_r.end.x + gap, body_y, right_w, body_h)

	var short_b := (_left_lcd_r.size.y < 330.0)
	var r_pad := 12.0 if _tier == 2 else (10.0 if is_tall else 8.0)
	var cta_h := 34.0 if _tier == 2 else (32.0 if is_tall else 26.0)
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
		var btn_h := 28.0 if not short_b else 24.0
		var b_gap := 6.0 if _tier >= 1 else 4.0
		var w1 := floorf((lw - b_gap * 2.0) * 0.29)
		var w2 := floorf((lw - b_gap * 2.0) * 0.31)
		var w3 := lw - w1 - w2 - b_gap * 2.0
		var by := _left_lcd_r.end.y - r_pad - btn_h
		_sec_btn1_rect = Rect2(lx, by, w1, btn_h)
		_sec_btn2_rect = Rect2(_sec_btn1_rect.end.x + b_gap, by, w2, btn_h)
		_sec_btn3_rect = Rect2(_sec_btn2_rect.end.x + b_gap, by, w3, btn_h)
		var tile_h := 48.0 if not short_b else 36.0
		var box_y := ly + (20.0 if not short_b else 16.0) + tile_h + (8.0 if not short_b else 6.0)
		var card_h := _sec_btn1_rect.position.y - box_y - (8.0 if not short_b else 6.0)
		_derby_box_card_r = Rect2(lx, box_y, lw, maxf(0.0, card_h))
		var is_fish_l := (active_event_id == "fishing_tourney")
		var box_arr_l: Array = (seasonal_events.get("fish_derby_box" if is_fish_l else "bug_derby_box") as Array) if seasonal_events != null else []
		_derby_per_page = 10 if (card_h >= 118.0) else 5
		if not box_arr_l.is_empty():
			var d_pages := maxi(1, int(ceil(float(box_arr_l.size()) / float(_derby_per_page))))
			_derby_page = clampi(_derby_page, 0, d_pages - 1)
			_add_pager_rects("derby", _derby_box_card_r.end.x - 8.0, _derby_box_card_r.position.y + 4.0, _derby_page, d_pages)
	elif active_event_id == "fireworks_show":
		var th := 26.0 if not short_b else 22.0
		var tw := 98.0
		_tab_rects.append(Rect2(lx, ly, tw, th))
		_tab_rects.append(Rect2(lx + tw + 6.0, ly, tw, th))
		if active_subtab == 1:
			var content_y := _tab_rects[0].end.y + (8.0 if not short_b else 5.0)
			var slots_arr: Array = (designs.get("slots") as Array) if (designs != null and designs.get("slots") is Array) else []
			_fw_per_page = 8
			var fw_pages := maxi(1, int(ceil(float(maxi(1, slots_arr.size())) / float(_fw_per_page))))
			_fw_design_page = clampi(_fw_design_page, 0, fw_pages - 1)
			_add_pager_rects("fw_design", _left_lcd_r.end.x - r_pad, content_y - 2.0, _fw_design_page, fw_pages)
			var q_y := content_y + (20.0 if not short_b else 16.0)
			var q_sz := 32.0 if _tier == 2 else (28.0 if not short_b else (22.0 if _tier >= 1 else 20.0))
			_queue_strip_rect = Rect2(lx, q_y, lw, q_sz)
			var grid_y := _queue_strip_rect.end.y + (10.0 if not short_b else 6.0)
			var cols := 4
			var cell_g := 8.0 if _tier == 2 else (6.0 if not short_b else 4.0)
			var cw := floorf((lw - cell_g * float(cols - 1)) / float(cols))
			var avail_gh := _left_lcd_r.end.y - r_pad - grid_y
			var ch := clampf(floorf((avail_gh - cell_g) * 0.5), 26.0, 114.0 if _tier == 2 else (98.0 if not short_b else 72.0))
			var start_si := _fw_design_page * _fw_per_page
			var end_si := mini(slots_arr.size(), start_si + _fw_per_page)
			for idx_f in range(start_si, end_si):
				var local_i := idx_f - start_si
				var cx_i := local_i % cols
				var cy_i := local_i / cols
				var r := Rect2(lx + float(cx_i) * (cw + cell_g), grid_y + float(cy_i) * (ch + cell_g), cw, ch)
				if r.end.y <= _left_lcd_r.end.y - r_pad + 0.5:
					_item_rects.append({"kind": "fw_design", "slot_idx": idx_f, "rect": r})
			var clr_h := 26.0 if not short_b else 22.0
			_sec_btn1_rect = Rect2(_right_lcd_r.position.x + r_pad, _cta_rect.position.y - clr_h - 6.0, _right_lcd_r.size.x - r_pad * 2.0, clr_h)
	elif active_event_id == "harvest_feast":
		var cols_h := 2
		var cg_h := 8.0 if not short_b else 5.0
		var cw_h := floorf((lw - cg_h) * 0.5)
		var top_h := ly + (20.0 if not short_b else 16.0)
		var avail_h := _left_lcd_r.end.y - r_pad - top_h
		var bonus_reserve := 84.0 if _tier == 2 else (76.0 if not short_b else 50.0)
		var ch_h := clampf(floorf((avail_h - bonus_reserve - cg_h) * 0.5), 50.0, 112.0 if _tier == 2 else (102.0 if not short_b else 84.0))
		for i in range(4):
			var r_h := Rect2(lx + float(i % cols_h) * (cw_h + cg_h), top_h + float(i / cols_h) * (ch_h + cg_h), cw_h, ch_h)
			_item_rects.append({"kind": "harvest_course", "idx": i, "rect": r_h})
		var bh_h := 26.0 if not short_b else 22.0
		_sec_btn1_rect = Rect2(_right_lcd_r.position.x + r_pad, _cta_rect.position.y - bh_h - 6.0, _right_lcd_r.size.x - r_pad * 2.0, bh_h)
	elif active_event_id == "pumpkin_night":
		var bh_p := 28.0 if not short_b else 24.0
		_sec_btn1_rect = Rect2(_right_lcd_r.position.x + r_pad, _cta_rect.position.y - bh_p - 6.0, _right_lcd_r.size.x - r_pad * 2.0, bh_p)
		var vids_p := _ordered_roster_ids()
		_roster_per_page = 6 if not short_b else 4
		var p_pages := maxi(1, int(ceil(float(maxi(1, vids_p.size())) / float(_roster_per_page))))
		_roster_page = clampi(_roster_page, 0, p_pages - 1)
		var row_y := ly + (168.0 if _tier == 2 else (148.0 if not short_b else 112.0))
		_add_pager_rects("roster", _left_lcd_r.end.x - r_pad, row_y - 20.0, _roster_page, p_pages)
		var v_h := 28.0 if _tier == 2 else (26.0 if not short_b else 22.0)
		var v_gap := 6.0 if not short_b else 4.0
		var v_w := floorf((lw - v_gap) * 0.5)
		var st_p := _roster_page * _roster_per_page
		var ed_p := mini(vids_p.size(), st_p + _roster_per_page)
		for vi in range(st_p, ed_p):
			var loc_p := vi - st_p
			var vr := Rect2(lx + float(loc_p % 2) * (v_w + v_gap), row_y + float(loc_p / 2) * (v_h + v_gap), v_w, v_h)
			if vr.end.y <= _left_lcd_r.end.y - r_pad + 0.5:
				_item_rects.append({"kind": "pumpkin_villager", "vid": vids_p[vi], "rect": vr})
	elif active_event_id == "winter_gift_eve":
		var vids_w := _ordered_roster_ids()
		_roster_per_page = 10 if not short_b else 6
		var w_pages := maxi(1, int(ceil(float(maxi(1, vids_w.size())) / float(_roster_per_page))))
		_roster_page = clampi(_roster_page, 0, w_pages - 1)
		_add_pager_rects("roster", _left_lcd_r.end.x - r_pad, ly - 1.0, _roster_page, w_pages)
		var wy := ly + (24.0 if not short_b else 20.0)
		var st_w := _roster_page * _roster_per_page
		var ed_w := mini(vids_w.size(), st_w + _roster_per_page)
		var cnt_w := maxi(1, ed_w - st_w)
		var rows_w := int(ceil(float(cnt_w) * 0.5))
		var rh_w := (32.0 if rows_w <= 3 else 27.0) if _tier == 2 else ((28.0 if rows_w <= 3 else 25.0) if not short_b else 22.0)
		var rg_w := (6.0 if rows_w <= 3 else 5.0) if not short_b else 4.0
		var col_g := 8.0 if not short_b else 5.0
		var rw_w := floorf((lw - col_g) * 0.5)
		for wi in range(st_w, ed_w):
			var loc_w := wi - st_w
			var wr := Rect2(lx + float(loc_w % 2) * (rw_w + col_g), wy + float(loc_w / 2) * (rh_w + rg_w), rw_w, rh_w)
			if wr.end.y <= _left_lcd_r.end.y - r_pad + 0.5:
				_item_rects.append({"kind": "winter_villager", "vid": vids_w[wi], "rect": wr})
	elif active_event_id == "nye_countdown":
		var bh_n := 28.0 if not short_b else 24.0
		_sec_btn1_rect = Rect2(_right_lcd_r.position.x + r_pad, _cta_rect.position.y - bh_n - 6.0, _right_lcd_r.size.x - r_pad * 2.0, bh_n)
	elif active_event_id == "spring_festival":
		var bh_sp := 28.0 if not short_b else 24.0
		_sec_btn1_rect = Rect2(_right_lcd_r.position.x + r_pad, _cta_rect.position.y - bh_sp - 6.0, _right_lcd_r.size.x - r_pad * 2.0, bh_sp)
		var vids_s := _ordered_roster_ids()
		_roster_per_page = 10 if not short_b else 6
		var s_pages := maxi(1, int(ceil(float(maxi(1, vids_s.size())) / float(_roster_per_page))))
		_roster_page = clampi(_roster_page, 0, s_pages - 1)
		_add_pager_rects("roster", _left_lcd_r.end.x - r_pad, ly - 1.0, _roster_page, s_pages)
		var sy_v := ly + (24.0 if not short_b else 20.0)
		var st_s := _roster_page * _roster_per_page
		var ed_s := mini(vids_s.size(), st_s + _roster_per_page)
		var cnt_s := maxi(1, ed_s - st_s)
		var rows_s := int(ceil(float(cnt_s) * 0.5))
		var rh_s := (32.0 if rows_s <= 3 else 27.0) if _tier == 2 else ((28.0 if rows_s <= 3 else 25.0) if not short_b else 22.0)
		var rg_s := (6.0 if rows_s <= 3 else 5.0) if not short_b else 4.0
		var col_gs := 8.0 if not short_b else 5.0
		var rw_s := floorf((lw - col_gs) * 0.5)
		for si_v in range(st_s, ed_s):
			var loc_s := si_v - st_s
			var sr := Rect2(lx + float(loc_s % 2) * (rw_s + col_gs), sy_v + float(loc_s / 2) * (rh_s + rg_s), rw_s, rh_s)
			if sr.end.y <= _left_lcd_r.end.y - r_pad - (44.0 if not short_b else 32.0):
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
			var has_sack_now := pockets != null and int(pockets.call("count_item", "item_magic_gift_sack")) > 0
			return (not rb) and ev_id == "winter_gift_eve" and seasonal_events != null and (not has_sack_now) and int(seasonal_events.get("winter_sack_claimed_year")) < gy and int(seasonal_events.get("winter_completed_max_year")) < gy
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
		ValleyPocketUiTheme.play_sfx("close", self)
		close_modal()
		return true
	if _close_rect.has_point(mp):
		ValleyPocketUiTheme.play_sfx("close", self)
		close_modal()
		return true
	for ti in range(_tab_rects.size()):
		if _tab_rects[ti].has_point(mp):
			active_subtab = ti
			ValleyPocketUiTheme.play_sfx("press", self)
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
				ValleyPocketUiTheme.play_sfx("press", self)
				queue_redraw()
				return true
			if k == "fw_design":
				var si := int(ir.get("slot_idx", 0))
				if _draft_fw_queue.size() < 10:
					_draft_fw_queue.append(si)
					ValleyPocketUiTheme.play_sfx("press", self)
				else:
					set_feedback(false, "队列已满 10/10")
					ValleyPocketUiTheme.play_sfx("cancel", self)
				queue_redraw()
				return true
			elif k == "harvest_course":
				selected_course_idx = clampi(int(ir.get("idx", 0)), 0, 3)
				ValleyPocketUiTheme.play_sfx("press", self)
				queue_redraw()
				return true
			elif k == "pumpkin_villager":
				var vid_p := String(ir.get("vid", ""))
				if _is_btn_enabled("cta"):
					ValleyPocketUiTheme.play_sfx("confirm", self)
					trade_pumpkin_requested.emit(vid_p, "item_candy")
				else:
					var ev_p := _current_ev_info()
					var p_closed := (String(ev_p.get("id", "")) != "pumpkin_night") or bool(ev_p.get("rolled_back", false))
					set_feedback(false, "活动未开放" if p_closed else "水果糖不足")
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
					set_feedback(false, "活动未开放" if (String(ev_w_row.get("id", "")) != "winter_gift_eve" or bool(ev_w_row.get("rolled_back", false))) else ("已送达" if deliv_arr.has(vid_w) else "需先领礼物袋"))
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
					set_feedback(false, "已拜年" if gr_arr.has(vid_s) else "活动未开放")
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
			ValleyPocketUiTheme.play_sfx("press", self)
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
					set_feedback(false, "赛会箱已满 40/40")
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
	match active_event_id:
		"cherry_blossom":
			return {"title": "樱花祭", "icon": "leaf", "bunting": [Color("#F49BB8"), Color("#FCE4EC"), Color("#8FD6A0"), Color("#F8D466")]}
		"fishing_tourney":
			return {"title": "季候钓鱼大会", "icon": "fish", "bunting": [Color("#6CA6CD"), Color("#FAF4E6"), Color("#F8D466"), Color("#8FD6A0")]}
		"bug_off":
			return {"title": "盛夏捕虫大会", "icon": "butterfly", "bunting": [Color("#E2AE54"), Color("#8FD6A0"), Color("#F08A5D"), Color("#FAF4E6")]}
		"fireworks_show":
			return {"title": "仲夏花火大会", "icon": "sparkle", "bunting": [Color("#F08A5D"), Color("#F8D466"), Color("#8FD6A0"), Color("#9CCEE8")]}
		"pumpkin_night":
			return {"title": "秋夜南瓜节", "icon": "gift", "bunting": [Color("#E88A3E"), Color("#8E65AB"), Color("#F8D466"), Color("#6B4A3A")]}
		"harvest_feast":
			return {"title": "丰收感恩宴", "icon": "cup", "bunting": [Color("#E88A3E"), Color("#8FD6A0"), Color("#D85858"), Color("#F8D466")]}
		"winter_gift_eve":
			return {"title": "冬夜赠礼节", "icon": "gift", "bunting": [Color("#D85858"), Color("#8FD6A0"), Color("#F8D466"), Color("#FAF4E6")]}
		"nye_countdown":
			return {"title": "跨年倒计时", "icon": "star", "bunting": [Color("#F8D466"), Color("#9CCEE8"), Color("#F08A5D"), Color("#8FD6A0")]}
		"spring_festival":
			var ev_sp := _current_ev_info()
			var ll := String(ev_sp.get("lunar_label", ""))
			var sp_title := ("迎春灯会 · %s" % ll) if not ll.is_empty() else "迎春灯会"
			return {"title": sp_title, "icon": "gift", "bunting": [Color("#D9473E"), Color("#F8D466"), Color("#F08A5D"), Color("#8FD6A0")]}
	return {"title": "季节庆典", "icon": "star", "bunting": [Color("#8FD6A0"), Color("#F8D466"), Color("#F08A5D")]}


func _draw() -> void:
	if not is_open or not visible:
		return
	_compute_layout()
	var f := M.get_body_font()
	if f == null:
		return

	draw_rect(Rect2(Vector2.ZERO, size), M.COL_BACKDROP, true)
	var em := _event_meta()
	var compact := (_tier == 0)
	var is_tall := (_panel_rect.size.y >= 420.0)
	var pad := 16.0 if _tier == 2 else (14.0 if is_tall else 10.0)
	var canopy_h := 10.0 if is_tall else 8.0

	M.draw_chassis(self, _panel_rect, true, M.COL_PANEL)
	M.draw_festival_bunting(self, _panel_rect.position.x + 12.0, _panel_rect.position.y + 4.0, _panel_rect.size.x - 24.0, em["bunting"] as Array)

	var hx := _panel_rect.position.x + pad
	var hy := _panel_rect.position.y + pad + canopy_h
	M.draw_rainbow_emblem(self, Vector2(hx, roundf(hy + (_close_rect.size.y - 12.0) * 0.5)), 12.0)

	var title_max_x := _close_rect.position.x - 10.0
	if wallet != null:
		var b_str := "%s G" % IsleWalletScript.format_number(int(wallet.get("pocket_bells")))
		var bw := maxf(96.0, M.measure_text_px(b_str, 12) + 46.0)
		var b_rect := Rect2(_close_rect.position.x - bw - 8.0, hy + 1.0, bw, _close_rect.size.y - 2.0)
		title_max_x = b_rect.position.x - 10.0
		M.draw_badge_pill(self, b_rect, "coin", b_str, Color("#FDF4DF"), Color("#DFB553"), Color("#785216"))
	M.draw_text(self, f, Vector2(hx + 24.0, M.text_baseline_y(hy, _close_rect.size.y, 12)), M.fit_text_px(String(em["title"]), maxf(40.0, title_max_x - (hx + 24.0)), 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)
	M.draw_icon_keycap(self, _close_rect, "close", "", "normal", _kstate.is_pressed("close"), _kstate.is_hovered("close"))

	if active_event_id == "nye_countdown":
		M.draw_cozy_card(self, _left_lcd_r, Color("#FCF7EA"), Color("#DFC37E"), Color("#E6D9B8"), 4.0)
	else:
		M.draw_cozy_card(self, _left_lcd_r, Color("#FAF6EB"), Color("#D6CCB7"), Color("#DFD6C4"), 4.0)
	M.draw_cozy_card(self, _right_lcd_r, Color("#FAF6EB"), Color("#D6CCB7"), Color("#DFD6C4"), 4.0)

	match active_event_id:
		"fishing_tourney", "bug_off":
			Views.draw_derby_view(self, f, active_event_id == "fishing_tourney", compact)
		"fireworks_show":
			Views.draw_fireworks_view(self, f, compact)
		"pumpkin_night":
			Views.draw_pumpkin_view(self, f, compact)
		"harvest_feast":
			Views.draw_harvest_view(self, f, compact)
		"winter_gift_eve":
			Views.draw_winter_view(self, f, compact)
		"nye_countdown":
			Views.draw_nye_view(self, f, compact)
		"spring_festival":
			Views.draw_spring_view(self, f, compact)
		_:
			Views.draw_cherry_view(self, f, compact)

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
			M.draw_led(self, Vector2(tx_f, roundf(_feedback_rect.position.y + (_feedback_rect.size.y - 6.0) * 0.5)), _fb_ok)
			tx_f += 14.0
		M.draw_text(self, f, Vector2(tx_f, M.text_baseline_y(_feedback_rect.position.y, _feedback_rect.size.y, 12)), M.fit_text_px(_fb_text, _feedback_rect.end.x - tx_f - 10.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, fb_ink)


func _draw_thumb_box(rect: Rect2, item_id: String, tint_bg: Color = Color("#F5EFE0")) -> void:
	M.draw_cozy_card(self, rect, tint_bg, Color("#DDD3BE"), Color(0, 0, 0, 0), 2.0)
	if thumb_baker != null and thumb_baker.has_method("get_thumb"):
		var th: Texture2D = thumb_baker.call("get_thumb", item_id) as Texture2D
		if th != null:
			M.draw_pixel_thumb(self, th, rect.grow(-2.0))
			return
	var col := Color("#8FD6A0")
	if db != null:
		var idef: Dictionary = db.call("get_item", item_id) as Dictionary
		var hex_c := String(idef.get("color", "#8FD6A0"))
		if Color.html_is_valid(hex_c):
			col = Color(hex_c)
	M._draw_chamfer_rect(self, rect.position.x + 5.0, rect.position.y + 5.0, rect.size.x - 10.0, rect.size.y - 10.0, 2.0, col)


func _get_cached_design_tex(slot_idx: int, dark_sky: bool) -> Texture2D:
	if designs == null or not (designs.get("slots") is Array) or not designs.has_method("build_texture_image"):
		return null
	var slots_arr: Array = designs.get("slots") as Array
	if slot_idx < 0 or slot_idx >= slots_arr.size() or not (slots_arr[slot_idx] is Dictionary):
		return null
	var did := String((slots_arr[slot_idx] as Dictionary).get("id", ""))
	var ck := "%s|%s" % [did, "sky" if dark_sky else "day"]
	if _fw_tex_cache.has(ck):
		return _fw_tex_cache[ck] as Texture2D
	var dimg: Image = designs.call("build_texture_image", did) as Image
	if dimg == null or dimg.get_width() <= 0:
		return null
	var tex: ImageTexture
	if dark_sky:
		var out_img := dimg.duplicate() as Image
		var dim_px := out_img.get_width()
		var bg_c := out_img.get_pixel(1, 1) if dim_px > 2 else out_img.get_pixel(0, 0)
		for py_i in range(dim_px):
			for px_i in range(dim_px):
				var pc := out_img.get_pixel(px_i, py_i)
				if absf(pc.r - bg_c.r) + absf(pc.g - bg_c.g) + absf(pc.b - bg_c.b) <= 0.12:
					out_img.set_pixel(px_i, py_i, Color(0, 0, 0, 0))
		tex = ImageTexture.create_from_image(out_img)
	else:
		tex = ImageTexture.create_from_image(dimg)
	_fw_tex_cache[ck] = tex
	return tex


func _draw_design_swatch(rect: Rect2, slot_idx: int, dark_sky: bool = false) -> void:
	M.draw_cozy_card(self, rect, Color("#24263D") if dark_sky else Color("#FAF6EB"), Color("#565B82") if dark_sky else Color("#D6CCB7"), Color(0, 0, 0, 0), 2.0)
	var tex := _get_cached_design_tex(slot_idx, dark_sky)
	if tex != null:
		M.draw_pixel_thumb(self, tex, rect.grow(-2.0))
