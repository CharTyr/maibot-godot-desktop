extends Control
class_name IsleShopModal
## MaiValley Rounded Millennium × Design-Taste-Frontend General Store UI (晴风杂货铺 · 栗子 & 松果).
## - Icon-first tabs ([shop 购买] / [coin 收购] / [chart 大头菜]), pure [close] icon, warm [fire] 2x pill
## - Page-synced buy selection (footer ALWAYS matches visible page!), resize-safe sell totals
## - Turnip Oscilloscope: 3 bold top KPI stat tiles + full-height scope w/ inline color-swatch legend
##   + Sunday schedule pill cleanly in footer (ZERO nested chassis!).

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")
const IsleShopScript = preload("res://scripts/isle/facilities/isle_shop.gd")
const IsleTurnipMarketScript = preload("res://scripts/isle/facilities/isle_turnip_market.gd")
const IsleClockScript = preload("res://scripts/isle/world/isle_clock.gd")

signal buy_limited_requested(idx: int)
signal buy_cabinet_requested(item_id: String, qty: int)
signal sell_slots_requested(slot_indices: Array, use_dropoff: bool)
signal sell_turnips_requested()
signal buy_turnips_requested(qty: int)
signal closed()

const TURNIPS_ENABLED: bool = false # Deferred per user scope ("大头菜和博物馆可以先不做")
const TABS: Array[Dictionary] = [
	{"id": "buy", "label": "购买", "short": "购买", "icon": "shop"},
	{"id": "sell", "label": "收购", "short": "收购", "icon": "coin"},
]

var db: IsleContentDBScript
var pockets: IslePocketsScript
var wallet: IsleWalletScript
var shop: IsleShopScript
var turnips: IsleTurnipMarketScript
var clock: IsleClockScript
var seasonal_events: Variant = null
var thumb_baker: Variant = null
var world_seed: int = 20260501
var native_flower: String = "rose"
var native_fruit: String = "fruit_apple"

var cabinet: Dictionary = {}
var is_open: bool = false
var use_dropoff_mode: bool = false
var _tab: String = "buy"
var _buy_page: int = 0
var _sell_page: int = 0
var _selected_buy_kind: String = "limited"
var _selected_buy_idx: int = 0
var _selected_cabinet_id: String = "tool_flimsy_rod"
var _selected_sell_slots: Dictionary = {}
var _is_compact: bool = false

var _panel_rect: Rect2 = Rect2()
var _close_rect: Rect2 = Rect2()
var _tab_rects: Array[Rect2] = []
var _item_cards: Array[Dictionary] = []
var _pag_rects: Dictionary = {}
var _cta_rect: Rect2 = Rect2()
var _turnip_buy_rects: Array[Dictionary] = []
var _kstate: M.KeycapState = M.KeycapState.new()


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)


func setup(p_db: IsleContentDBScript, p_pockets: IslePocketsScript, p_wallet: IsleWalletScript, p_shop: IsleShopScript, p_turnips: IsleTurnipMarketScript, p_clock: IsleClockScript, p_baker: Variant = null) -> void:
	db = p_db
	pockets = p_pockets
	wallet = p_wallet
	shop = p_shop
	turnips = p_turnips
	clock = p_clock
	thumb_baker = p_baker


func open_modal(initial_tab: String = "buy", dropoff: bool = false, nat_fruit: String = "fruit_apple", display: Dictionary = {}) -> void:
	cabinet = display
	use_dropoff_mode = dropoff
	if use_dropoff_mode:
		_tab = "sell"
	else:
		_tab = initial_tab if initial_tab in ["buy", "sell", "turnip"] else "buy"
	native_fruit = nat_fruit
	_selected_sell_slots.clear()
	_buy_page = 0
	_sell_page = 0
	is_open = true
	visible = true
	_kstate.reset(self)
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


func _all_buy_entries() -> Array[Dictionary]:
	if not cabinet.is_empty():
		return cabinet.entries
	var entries: Array[Dictionary] = []
	if shop == null:
		return entries
	for i in range(shop.daily_limited.size()):
		var dl := shop.daily_limited[i]
		var base_p := int(dl["price"])
		entries.append({"kind": "limited", "idx": i, "id": String(dl["id"]), "price": shop.effective_buy_price(base_p), "sold": bool(dl.get("sold", false)), "badge": "今日限定"})
	var seen_cab: Dictionary = {}
	for cid in shop.get_cabinet_items():
		seen_cab[cid] = true
		var pr := int(db.get_item(cid).get("buy_price", 0)) if db != null else 0
		entries.append({"kind": "cabinet", "idx": -1, "id": cid, "price": shop.effective_buy_price(pr), "sold": false, "badge": ""})
	var cur_dk := clock.get_current_day_key() if clock != null else 0
	# M8 October Daily Seasonal Candy (120 Bells adjusted, strictly 1/day during October!)
	if seasonal_events != null and clock != null and not clock.is_clock_rolled_back() and cur_dk >= clock.high_water_day_key:
		var gdt_c := IsleClockScript.get_game_day_datetime(cur_dk)
		if int(gdt_c["month"]) == 10:
			var can_candy: bool = bool(seasonal_events.call("can_buy_october_candy_today", clock))
			seen_cab["item_candy"] = true
			entries.append({"kind": "cabinet", "idx": -1, "id": "item_candy", "price": shop.effective_buy_price(120), "sold": not can_candy, "badge": "十月限定"})
	for gcid in shop.get_m7_garden_cabinet(world_seed, cur_dk, native_flower, db):
		if seen_cab.has(gcid):
			continue
		seen_cab[gcid] = true
		var gpr := int(db.get_item(gcid).get("buy_price", 0)) if db != null else 0
		entries.append({"kind": "cabinet", "idx": -1, "id": gcid, "price": shop.effective_buy_price(gpr), "sold": false, "badge": ""})
	return entries


func _all_sellable_entries() -> Array[Dictionary]:
	var sellables: Array[Dictionary] = []
	if pockets == null or shop == null:
		return sellables
	for si in range(pockets.slots.size()):
		var sd := pockets.get_slot(si)
		var val := shop.quote_slot_sell(sd, db, native_fruit, use_dropoff_mode)
		if val > 0:
			sellables.append({
				"slot_idx": si,
				"id": String(sd["id"]),
				"qty": int(sd.get("qty", 1)),
				"variant": String(sd.get("variant", "")),
				"value": val,
				"is_hot": String(sd["id"]) == shop.hot_item_id,
			})
	return sellables


func _active_tabs() -> Array[Dictionary]:
	if not cabinet.is_empty():
		return []
	if use_dropoff_mode:
		return [{"id": "sell", "label": "收购箱", "short": "收购箱", "icon": "package"}]
	return TABS


func _compute_layout() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	_is_compact = (vs.x <= 760.0 or vs.y <= 480.0)
	var pw := minf(vs.x - 16.0, 516.0 if _is_compact else 828.0)
	var ph := minf(vs.y - 16.0, 340.0 if _is_compact else 520.0)
	if not cabinet.is_empty() and cabinet.entries.size() <= 4:
		ph = minf(ph, 270.0 if _is_compact else 374.0)
	var px := roundf((vs.x - pw) * 0.5)
	var py := roundf((vs.y - ph) * 0.5)
	_panel_rect = Rect2(px, py, pw, ph)

	var pad := 10.0 if _is_compact else 16.0
	var hdr_h := 26.0 if _is_compact else 30.0
	var close_w := 26.0 if _is_compact else 32.0
	_close_rect = Rect2(px + pw - pad - close_w, py + pad, close_w, hdr_h - 2.0 if _is_compact else hdr_h)

	_tab_rects.clear()
	var atabs := _active_tabs()
	var tx := px + pad
	var ty := py + pad + hdr_h + 6.0
	var tw := (96.0 if use_dropoff_mode else (72.0 if _is_compact else 96.0))
	var th := 22.0 if _is_compact else 26.0
	for _i in range(atabs.size()):
		_tab_rects.append(Rect2(tx, ty, tw, th))
		tx += tw + (6.0 if _is_compact else 8.0)

	var foot_h := 30.0 if _is_compact else 36.0
	var foot_y := py + ph - pad - foot_h
	_cta_rect = Rect2(px + pw - pad - (152.0 if _is_compact else 198.0), foot_y, 152.0 if _is_compact else 198.0, foot_h)

	var body_y := ty + th + 8.0 if cabinet.is_empty() else ty + 4.0
	var body_h := foot_y - body_y - 8.0
	_item_cards.clear()
	_turnip_buy_rects.clear()

	var pag_reserve := 26.0 if _is_compact else 32.0
	if _tab == "buy" and shop != null:
		var entries := _all_buy_entries()
		var cols := 5 if cabinet.is_empty() else 4
		var rows_max := 2 if _is_compact else 3
		if not cabinet.is_empty():
			rows_max = 2 if entries.size() > cols else 1
		var per_page := cols * rows_max
		var total_p := maxi(1, int(ceil(float(entries.size()) / float(per_page))))
		_buy_page = clampi(_buy_page, 0, total_p - 1)
		var lpad := 8.0 if _is_compact else 12.0
		var gap := 6.0 if _is_compact else 8.0
		var cw := floorf((pw - pad * 2.0 - lpad * 2.0 - gap * float(cols - 1)) / float(cols))
		var ch := floorf((body_h - lpad * 2.0 - (pag_reserve if total_p > 1 else 0.0) - gap * float(rows_max - 1)) / float(rows_max))
		var s0 := _buy_page * per_page
		for k in range(mini(per_page, entries.size() - s0)):
			var r_i := k / cols; var c_i := k % cols
			var e := entries[s0 + k]
			e["rect"] = Rect2(px + pad + lpad + float(c_i) * (cw + gap), body_y + lpad + float(r_i) * (ch + gap), cw, ch)
			_item_cards.append(e)
		# Keep selected item synced to currently visible page!
		var vis_match := false
		for cd in _item_cards:
			if _selected_buy_kind == String(cd["kind"]) and ((_selected_buy_kind == "limited" and _selected_buy_idx == int(cd["idx"])) or (_selected_buy_kind == "cabinet" and _selected_cabinet_id == String(cd["id"]))):
				vis_match = true; break
		if not vis_match and not _item_cards.is_empty():
			var first_c := _item_cards[0]
			_selected_buy_kind = String(first_c["kind"])
			_selected_buy_idx = int(first_c["idx"])
			_selected_cabinet_id = String(first_c["id"])
	elif _tab == "sell" and pockets != null and shop != null:
		var sellables := _all_sellable_entries()
		var cols := 5 if _is_compact else 6
		var rows_max := 2 if _is_compact else 3
		var per_page := cols * rows_max
		var total_p := maxi(1, int(ceil(float(sellables.size()) / float(per_page))))
		_sell_page = clampi(_sell_page, 0, total_p - 1)
		var lpad := 8.0 if _is_compact else 12.0
		var gap := 6.0 if _is_compact else 8.0
		var cw := floorf((pw - pad * 2.0 - lpad * 2.0 - gap * float(cols - 1)) / float(cols))
		var ch := floorf((body_h - lpad * 2.0 - (pag_reserve if total_p > 1 else 0.0) - gap * float(rows_max - 1)) / float(rows_max))
		var s0 := _sell_page * per_page
		for k in range(mini(per_page, sellables.size() - s0)):
			var r_i := k / cols; var c_i := k % cols
			var e := sellables[s0 + k]
			e["rect"] = Rect2(px + pad + lpad + float(c_i) * (cw + gap), body_y + lpad + float(r_i) * (ch + gap), cw, ch)
			_item_cards.append(e)
	elif _tab == "turnip":
		# Sunday morning buy buttons live cleanly in bottom-left footer (aligned w/ right Sell CTA!)
		var bx := px + pad
		var bw := 78.0 if _is_compact else 108.0
		for q in [10, 50, 100]:
			_turnip_buy_rects.append({"qty": q, "rect": Rect2(bx, foot_y, bw, foot_h)})
			bx += bw + 6.0


func _collect_hit_rects() -> Dictionary:
	var hits: Dictionary = {"close": _close_rect, "cta": _cta_rect}
	for ti in range(_tab_rects.size()):
		hits["tab_%d" % ti] = _tab_rects[ti]
	for ci in range(_item_cards.size()):
		hits["card_%d" % ci] = _item_cards[ci]["rect"] as Rect2
	var pr: Rect2 = _pag_rects.get("prev_rect", Rect2()) as Rect2
	var nr: Rect2 = _pag_rects.get("next_rect", Rect2()) as Rect2
	if pr.has_area():
		hits["pag_prev"] = pr
	if nr.has_area():
		hits["pag_next"] = nr
	for bi in range(_turnip_buy_rects.size()):
		hits["tbuy_%d" % bi] = _turnip_buy_rects[bi]["rect"] as Rect2
	return hits


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	_kstate.update(self, event, _collect_hit_rects())
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			if _tab == "buy" and _buy_page > 0:
				_buy_page -= 1; ValleyPocketUiTheme.play_sfx("tab", self)
			elif _tab == "sell" and _sell_page > 0:
				_sell_page -= 1; ValleyPocketUiTheme.play_sfx("tab", self)
			queue_redraw(); accept_event(); return
		if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			if _tab == "buy":
				_buy_page += 1; ValleyPocketUiTheme.play_sfx("tab", self)
			elif _tab == "sell":
				_sell_page += 1; ValleyPocketUiTheme.play_sfx("tab", self)
			queue_redraw(); accept_event(); return
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			close_modal(); accept_event(); return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		var mp := mb.position
		if _close_rect.has_point(mp) or not _panel_rect.has_point(mp):
			close_modal(); accept_event(); return
		var atabs := _active_tabs()
		for ti in range(_tab_rects.size()):
			if _tab_rects[ti].has_point(mp):
				var next_t := String(atabs[ti]["id"])
				if next_t != _tab:
					_tab = next_t
					ValleyPocketUiTheme.play_sfx("tab", self)
					queue_redraw()
				accept_event(); return
		var pr: Rect2 = _pag_rects.get("prev_rect", Rect2()) as Rect2
		var nr: Rect2 = _pag_rects.get("next_rect", Rect2()) as Rect2
		if pr.has_area() and pr.has_point(mp):
			if _tab == "buy" and _buy_page > 0:
				_buy_page -= 1; ValleyPocketUiTheme.play_sfx("tab", self)
			elif _tab == "sell" and _sell_page > 0:
				_sell_page -= 1; ValleyPocketUiTheme.play_sfx("tab", self)
			queue_redraw(); accept_event(); return
		if nr.has_area() and nr.has_point(mp):
			if _tab == "buy":
				_buy_page += 1; ValleyPocketUiTheme.play_sfx("tab", self)
			elif _tab == "sell":
				_sell_page += 1; ValleyPocketUiTheme.play_sfx("tab", self)
			queue_redraw(); accept_event(); return
		if _tab == "buy":
			for cd in _item_cards:
				if (cd["rect"] as Rect2).has_point(mp):
					_selected_buy_kind = String(cd["kind"])
					_selected_buy_idx = int(cd["idx"])
					_selected_cabinet_id = String(cd["id"])
					ValleyPocketUiTheme.play_sfx("press", self)
					queue_redraw(); accept_event(); return
			if _cta_rect.has_point(mp):
				if cabinet.get("ledger", false):
					close_modal()
					accept_event()
					return
				if not cabinet.is_empty():
					for entry in _item_cards:
						if entry.id == _selected_cabinet_id and not entry.sold:
							buy_cabinet_requested.emit(entry.id, 1)
							break
				elif _selected_buy_kind == "limited":
					buy_limited_requested.emit(_selected_buy_idx)
				else:
					buy_cabinet_requested.emit(_selected_cabinet_id, 1)
				accept_event(); return
		elif _tab == "sell":
			for cd in _item_cards:
				if (cd["rect"] as Rect2).has_point(mp):
					var si := int(cd["slot_idx"])
					_selected_sell_slots[si] = not bool(_selected_sell_slots.get(si, false))
					ValleyPocketUiTheme.play_sfx("press", self)
					queue_redraw(); accept_event(); return
			if _cta_rect.has_point(mp):
				var valid_map: Dictionary = {}
				for sv in _all_sellable_entries():
					valid_map[int(sv["slot_idx"])] = true
				var arr: Array = []
				for k in _selected_sell_slots.keys():
					if bool(_selected_sell_slots[k]) and valid_map.has(int(k)):
						arr.append(int(k))
				if not arr.is_empty():
					sell_slots_requested.emit(arr, use_dropoff_mode)
					_selected_sell_slots.clear()
				accept_event(); return
		elif _tab == "turnip":
			var dt := clock.get_datetime() if clock != null else {"weekday": 1, "hour": 10}
			var wd := clock.get_current_game_weekday() if clock != null else int(dt.get("weekday", 1))
			var hr := int(dt.get("hour", 10))
			if turnips != null and turnips.is_caiya_selling(wd, hr):
				for tb in _turnip_buy_rects:
					if (tb["rect"] as Rect2).has_point(mp):
						buy_turnips_requested.emit(int(tb["qty"]))
						accept_event(); return
			if _cta_rect.has_point(mp):
				sell_turnips_requested.emit()
				accept_event(); return


func _draw() -> void:
	if not is_open or db == null or shop == null or wallet == null:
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

	# Header: Rainbow emblem + title + Bells badge pill + pure [close] icon!
	var hdr_fsz := 12 if _is_compact else 16
	M.draw_rainbow_emblem(self, Vector2(px + pad, roundf(py + pad + (_close_rect.size.y - 14.0) * 0.5)), 10.0)
	var title := "收购箱" if use_dropoff_mode else "晴风杂货铺"
	if not cabinet.is_empty():
		title = cabinet.title
	M.draw_text(self, f, Vector2(px + pad + 30.0, M.text_baseline_y(py + pad, _close_rect.size.y, hdr_fsz)), M.fit_text_px(title, _close_rect.position.x - px - pad - 156.0, hdr_fsz), HORIZONTAL_ALIGNMENT_LEFT, -1, hdr_fsz, M.COL_INK_DEEP, true)
	var funds := wallet.pocket_bells + (wallet.abd_bells if not cabinet.is_empty() else 0)
	var ledger: bool = cabinet.get("ledger", false)
	var b_str: String = cabinet.summary if ledger else "%s G" % IsleWalletScript.format_number(funds)
	var bp_w := clampf(M.measure_text_px(b_str, 12) + 42.0, 80.0, 138.0)
	M.draw_badge_pill(self, Rect2(_close_rect.position.x - bp_w - 8.0, py + pad + 1.0, bp_w, _close_rect.size.y - 2.0), "package" if ledger else "coin", b_str, Color("#EDF6EE"), Color("#A9D2B2"), M.COL_ACCENT_TEXT)
	M.draw_icon_keycap(self, _close_rect, "close", "", "normal", _kstate.is_pressed("close"), _kstate.is_hovered("close"))

	# Icon-First Tabs + Warm [fire] 2x Hot Item Badge Pill
	var atabs := _active_tabs()
	for ti in range(_tab_rects.size()):
		var active := (String(atabs[ti]["id"]) == _tab)
		var tlbl := String(atabs[ti]["short"]) if _is_compact else String(atabs[ti]["label"])
		var tk := "tab_%d" % ti
		M.draw_icon_keycap(self, _tab_rects[ti], String(atabs[ti]["icon"]), tlbl, "mint" if active else "normal", _kstate.is_pressed(tk), _kstate.is_hovered(tk))
	if cabinet.is_empty() and not shop.hot_item_id.is_empty():
		var hot_x := _tab_rects[_tab_rects.size() - 1].end.x + 8.0
		var hot_w := px + pw - pad - hot_x
		if hot_w >= 88.0:
			var hr := Rect2(hot_x, _tab_rects[0].position.y + 1.0, hot_w, _tab_rects[0].size.y - 2.0)
			var h_lbl := ("2× %s" if _is_compact else "高价收购 · %s") % db.get_item_name(shop.hot_item_id)
			M.draw_badge_pill(self, hr, "fire", h_lbl, Color("#FDF3E7"), Color("#E6B08E"), M.COL_HOT_SIDE)

	var body_y := _tab_rects[0].end.y + 8.0 if cabinet.is_empty() else py + pad + (26.0 if _is_compact else 30.0) + 10.0
	var body_r := Rect2(px + pad, body_y, pw - pad * 2.0, _cta_rect.position.y - body_y - 8.0)
	M.draw_lcd_screen(self, body_r, false, true)
	var pag_h := 20.0 if _is_compact else 24.0
	var pag_r := Rect2(body_r.position.x + 10.0, body_r.end.y - pag_h - 5.0, body_r.size.x - 20.0, pag_h)
	_pag_rects = {}

	if _tab == "buy":
		var all_buy := _all_buy_entries()
		var sel_price := 0
		var sel_name := ""
		var sel_sold := false
		for e in all_buy:
			if _selected_buy_kind == String(e["kind"]) and ((_selected_buy_kind == "limited" and _selected_buy_idx == int(e["idx"])) or (_selected_buy_kind == "cabinet" and _selected_cabinet_id == String(e["id"]))):
				sel_price = int(e["price"])
				sel_name = db.get_item_name(String(e["id"]))
				sel_sold = bool(e.get("sold", false))
				break
		for ci in range(_item_cards.size()):
			var cd := _item_cards[ci]
			var cr := cd["rect"] as Rect2
			var iid := String(cd["id"])
			var is_sel := (_selected_buy_kind == String(cd["kind"]) and ((_selected_buy_kind == "limited" and _selected_buy_idx == int(cd["idx"])) or (_selected_buy_kind == "cabinet" and _selected_cabinet_id == iid)))
			var sold := bool(cd.get("sold", false))
			var ck := "card_%d" % ci
			var cf := M.draw_keycap(self, cr, "mint" if is_sel else "normal", _kstate.is_pressed(ck), _kstate.is_hovered(ck))
			if is_sel:
				M.draw_focus_brackets(self, cr, 0.0, M.COL_HOT)
			var th: Texture2D = cd.get("preview")
			if th == null and thumb_baker != null and thumb_baker.has_method("get_thumb"):
				th = thumb_baker.get_thumb(iid)
			var tsz := floorf(minf(cf.size.x - 6.0, cf.size.y - (32.0 if ledger else 26.0)))
			if cd.has("preview"):
				var scale_px := floorf(minf((cf.size.x - 6.0) / th.get_width(), (cf.size.y - 32.0) / th.get_height()))
				var dims := th.get_size() * maxf(1.0, scale_px)
				draw_texture_rect(th, Rect2((cf.get_center() - dims * 0.5 - Vector2(0, 12)).round(), dims), false)
			elif th != null and tsz >= 14.0:
				M.draw_pixel_thumb(self, th, Rect2(cf.position.x + 2.0, cf.position.y + 2.0, cf.size.x - 4.0, maxf(14.0, cf.size.y - (30.0 if ledger else 24.0))))
			if not String(cd.get("badge", "")).is_empty():
				M.draw_led(self, Vector2(cf.end.x - 9.0, cf.position.y + 3.0), not sold)
			var nm := M.fit_text_px(db.get_item_name(iid), cf.size.x - 6.0, 12)
			M.draw_text(self, f, Vector2(cf.position.x + 2.0, cf.end.y - (18.0 if ledger else 14.0)), nm, HORIZONTAL_ALIGNMENT_CENTER, cf.size.x - 4.0, 12, M.COL_SCREEN_DIM if sold else (M.COL_ON_INK if is_sel else M.COL_INK_DEEP))
			var ps := "已售罄" if sold else ("%d" % int(cd["price"]))
			if ledger:
				var counts := "库 %d · 途 %d" if _is_compact else "在库 %d · 在途 %d"
				ps = counts % [cd.stored, cd.incoming]
			M.draw_text(self, f, Vector2(cf.position.x + 2.0, cf.end.y - (4.0 if ledger else 2.0)), ps, HORIZONTAL_ALIGNMENT_CENTER, cf.size.x - 4.0, 12, M.COL_DANGER if sold else (M.COL_ON_INK if is_sel else M.COL_ACCENT_TEXT))

		var per_p := 8 if not cabinet.is_empty() else 5 * (2 if _is_compact else 3)
		_pag_rects = M.draw_pagination_bar(self, pag_r, _buy_page, maxi(1, int(ceil(float(all_buy.size()) / float(per_p)))), _is_compact, _kstate)
		if ledger:
			if all_buy.is_empty():
				M.draw_text(self, f, Vector2(body_r.position.x, body_r.get_center().y), "暂无存货", HORIZONTAL_ALIGNMENT_CENTER, body_r.size.x, 12, M.COL_SCREEN_DIM)
			M.draw_badge_pill(self, Rect2(px + pad, _cta_rect.position.y + 3.0, _cta_rect.position.x - px - pad - 12.0, _cta_rect.size.y - 6.0), "shop", cabinet.ship)
			M.draw_icon_keycap(self, _cta_rect, "close", "合上", "mint", _kstate.is_pressed("cta"), _kstate.is_hovered("cta"))
			return
		if not sel_name.is_empty():
			var foot_txt := "%s · %s G" % [sel_name, IsleWalletScript.format_number(sel_price)]
			M.draw_badge_pill(self, Rect2(px + pad, _cta_rect.position.y + 3.0, _cta_rect.position.x - px - pad - 12.0, _cta_rect.size.y - 6.0), "shop", foot_txt)
		var can_buy := not sel_name.is_empty() and not sel_sold and funds >= sel_price
		M.draw_icon_keycap(self, _cta_rect, "bag", "购买" if not sel_sold else "售罄", "coral" if can_buy else "locked", can_buy and _kstate.is_pressed("cta"), can_buy and _kstate.is_hovered("cta"))

	elif _tab == "sell":
		var all_sell := _all_sellable_entries()
		var sel_total := 0
		var sel_cnt := 0
		for sv in all_sell:
			if bool(_selected_sell_slots.get(int(sv["slot_idx"]), false)):
				sel_total += int(sv["value"])
				sel_cnt += 1
		for ci in range(_item_cards.size()):
			var cd := _item_cards[ci]
			var cr := cd["rect"] as Rect2
			var si := int(cd["slot_idx"])
			var iid := String(cd["id"])
			var is_sel := bool(_selected_sell_slots.get(si, false))
			var ck := "card_%d" % ci
			var cf := M.draw_keycap(self, cr, "mint" if is_sel else "normal", _kstate.is_pressed(ck), _kstate.is_hovered(ck))
			if is_sel:
				M.draw_focus_brackets(self, cr, 0.0, M.COL_HOT)
			var th: Texture2D = thumb_baker.get_thumb(iid, String(cd.get("variant", ""))) if (thumb_baker != null and thumb_baker.has_method("get_thumb")) else null
			var tsz := floorf(minf(cf.size.x - 6.0, cf.size.y - 24.0))
			if th != null and tsz >= 14.0:
				M.draw_pixel_thumb(self, th, Rect2(cf.position.x + 2.0, cf.position.y + 2.0, cf.size.x - 4.0, maxf(14.0, cf.size.y - 22.0)))
			if bool(cd.get("is_hot", false)):
				M.draw_text(self, f, Vector2(cf.position.x + 3.0, cf.position.y + 12.0), "2×", HORIZONTAL_ALIGNMENT_LEFT, 22.0, 12, M.COL_HOT_SIDE)
			M.draw_led(self, Vector2(cf.end.x - 9.0, cf.position.y + 3.0), is_sel)
			var nm := M.fit_text_px(db.get_item_name(iid), cf.size.x - 6.0, 12)
			M.draw_text(self, f, Vector2(cf.position.x + 2.0, cf.end.y - 13.0), nm, HORIZONTAL_ALIGNMENT_CENTER, cf.size.x - 4.0, 12, M.COL_ON_INK if is_sel else M.COL_INK_DEEP)
			M.draw_text(self, f, Vector2(cf.position.x + 2.0, cf.end.y - 2.0), "%d" % int(cd["value"]), HORIZONTAL_ALIGNMENT_CENTER, cf.size.x - 4.0, 12, M.COL_ON_INK if is_sel else M.COL_ACCENT_TEXT)
		if all_sell.is_empty():
			M.draw_empty_state(self, body_r, "bag", "暂无可售物品", "收集海岛特产或鱼虫后即可出售")

		var per_s := (5 if _is_compact else 6) * (2 if _is_compact else 3)
		_pag_rects = M.draw_pagination_bar(self, pag_r, _sell_page, maxi(1, int(ceil(float(all_sell.size()) / float(per_s)))), _is_compact, _kstate)
		var foot_s := "%d/%d · +%s" % [sel_cnt, all_sell.size(), IsleWalletScript.format_number(sel_total)]
		M.draw_badge_pill(self, Rect2(px + pad, _cta_rect.position.y + 3.0, _cta_rect.position.x - px - pad - 12.0, _cta_rect.size.y - 6.0), "coin", foot_s)
		var blbl := "投入" if use_dropoff_mode else "出售"
		M.draw_icon_keycap(self, _cta_rect, "coin", blbl, "coral" if sel_cnt > 0 else "locked", sel_cnt > 0 and _kstate.is_pressed("cta"), sel_cnt > 0 and _kstate.is_hovered("cta"))

	elif _tab == "turnip" and turnips != null:
		var dt := clock.get_datetime() if clock != null else {"weekday": 1, "hour": 10}
		var wd := clock.get_current_game_weekday() if clock != null else int(dt.get("weekday", 1))
		var hr := int(dt.get("hour", 10))
		var cur_p := turnips.get_current_sell_price(wd, hr)
		var owned := pockets.count_item("turnip") if pockets != null else 0
		var lpad := 10.0 if _is_compact else 16.0
		var ix := body_r.position.x + lpad
		var iw := body_r.size.x - lpad * 2.0
		var kpi_y := body_r.position.y + (10.0 if _is_compact else 14.0)
		var kpi_h := 38.0 if _is_compact else 54.0
		var kgap := 6.0 if _is_compact else 10.0
		var kw := floorf((iw - kgap * 2.0) / 3.0)

		# 3 Bold KPI Stat Tiles replacing 2 crowded text lines!
		var p_lbl := "周日休市" if wd == 0 else ("今日上午" if hr < 12 else "今日下午")
		var p_val := "—" if wd == 0 else ("%d G" % cur_p)
		var p_col := M.COL_SCREEN_DIM if wd == 0 else (M.COL_ACCENT_TEXT if cur_p >= turnips.sunday_buy_price else M.COL_HOT_SIDE)
		M.draw_stat_tile(self, Rect2(ix, kpi_y, kw, kpi_h), "turnip", p_lbl, p_val, p_col, _is_compact)
		M.draw_stat_tile(self, Rect2(ix + kw + kgap, kpi_y, kw, kpi_h), "coin", "周日进价", "%d G" % turnips.sunday_buy_price, M.COL_INK_DEEP, _is_compact)
		M.draw_stat_tile(self, Rect2(ix + (kw + kgap) * 2.0, kpi_y, iw - (kw + kgap) * 2.0, kpi_h), "bag", "口袋持有", "%d 颗" % owned, M.COL_ACCENT_TEXT if owned > 0 else M.COL_SCREEN_DIM, _is_compact)

		# Full-Height Dark Oscilloscope w/ Inline Pixel Swatch Legend (ZERO nested chassis below!)
		var ch_y := kpi_y + kpi_h + (8.0 if _is_compact else 12.0)
		var scope_r := Rect2(ix, ch_y, iw, body_r.end.y - lpad - ch_y)
		M.draw_lcd_screen(self, scope_r, true, true)

		# Inline Color-Swatch Legend inside top-right of scope
		var leg_x := scope_r.end.x - (140.0 if _is_compact else 172.0)
		var leg_y := scope_r.position.y + 8.0
		for leg in [[M.COL_LED, "已出"], [M.COL_HOT, "当前"], [Color("#5A554D"), "待开"]]:
			draw_rect(Rect2(leg_x, leg_y + 2.0, 6.0, 6.0), leg[0] as Color, true)
			M.draw_text(self, f, Vector2(leg_x + 9.0, leg_y + 10.0), String(leg[1]), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCOPE_INK)
			leg_x += 46.0 if _is_compact else 56.0

		var day_lbls: Array[String] = ["周一", "周二", "周三", "周四", "周五", "周六"]
		var axis_l := 34.0
		var axis_b := 20.0
		var plot_top := scope_r.position.y + 24.0
		var plot_bot := scope_r.end.y - axis_b
		var plot_h := maxf(24.0, plot_bot - plot_top)
		var bw_bar := (scope_r.size.x - axis_l - 12.0) / 12.0
		var max_p := maxf(180.0, float(turnips.sunday_buy_price) * 1.6)
		var cur_slot := (wd - 1) * 2 + (1 if hr >= 12 else 0) if wd > 0 else -1
		for bi in range(12):
			if bi <= cur_slot:
				max_p = maxf(max_p, float(turnips.halfday_prices[bi]) * 1.15)
		max_p = ceilf(max_p / 50.0) * 50.0

		for tick_v in [0, int(max_p * 0.5), int(max_p)]:
			var ty_p := plot_bot - (float(tick_v) / max_p) * plot_h
			draw_line(Vector2(scope_r.position.x + axis_l - 2.0, ty_p), Vector2(scope_r.end.x - 8.0, ty_p), Color(0.35, 0.33, 0.30, 0.45), 1.0)
			M.draw_text(self, f, Vector2(scope_r.position.x + 3.0, ty_p + 4.0), str(tick_v), HORIZONTAL_ALIGNMENT_RIGHT, axis_l - 6.0, 12, M.COL_SCOPE_INK)

		var base_y := plot_bot - clampf(float(turnips.sunday_buy_price) / max_p, 0.0, 1.0) * plot_h
		var dx_b := scope_r.position.x + axis_l
		while dx_b < scope_r.end.x - 10.0:
			draw_line(Vector2(dx_b, base_y), Vector2(minf(dx_b + 6.0, scope_r.end.x - 10.0), base_y), M.COL_GOLD, 1.0)
			dx_b += 10.0

		for bi in range(12):
			var observed := (bi <= cur_slot)
			var pval := turnips.halfday_prices[bi] if observed else int(turnips.sunday_buy_price * 0.45)
			var bar_h := clampf((float(pval) / max_p) * plot_h, 4.0, plot_h)
			var bx := scope_r.position.x + axis_l + float(bi) * bw_bar
			var by := plot_bot - bar_h
			var bcol := M.COL_HOT if bi == cur_slot else (M.COL_LED if observed else Color("#5A554D"))
			draw_rect(Rect2(bx + 2.0, by, maxf(4.0, bw_bar - 4.0), bar_h), bcol, true)
			if observed and (not _is_compact or bi == cur_slot):
				M.draw_text(self, f, Vector2(bx, by - 3.0), str(pval), HORIZONTAL_ALIGNMENT_CENTER, bw_bar, 12, M.COL_HOT if bi == cur_slot else M.COL_SCOPE_INK)
			if bi % 2 == 0:
				var dlbl := day_lbls[bi / 2] if not _is_compact else day_lbls[bi / 2].substr(1)
				M.draw_text(self, f, Vector2(bx, scope_r.end.y - 6.0), dlbl, HORIZONTAL_ALIGNMENT_CENTER, bw_bar * 2.0, 12, M.COL_SCOPE_INK)

		# Footer Left: Sunday Buy Keys
		var can_buy_sun := turnips.is_caiya_selling(wd, hr)
		if can_buy_sun:
			for bi in range(_turnip_buy_rects.size()):
				var tb := _turnip_buy_rects[bi]
				var tbk := "tbuy_%d" % bi
				M.draw_icon_keycap(self, tb["rect"] as Rect2, "turnip", "+%d 颗" % int(tb["qty"]), "mint", _kstate.is_pressed(tbk), _kstate.is_hovered(tbk))

		var can_sell_t := cur_p > 0 and owned > 0
		var slbl := ("卖出 +%s" % IsleWalletScript.format_number(owned * cur_p)) if can_sell_t else "出售"
		M.draw_icon_keycap(self, _cta_rect, "turnip", slbl, "coral" if can_sell_t else "locked", can_sell_t and _kstate.is_pressed("cta"), can_sell_t and _kstate.is_hovered("cta"))
