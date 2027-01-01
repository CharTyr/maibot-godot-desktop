extends Control
class_name IsleCabinLedgerModal
## Management Cabin Counter Ledger Drawer (Rounded Millennium Hardware UI).
## Replaces both legacy IsleShopModal hijacking and the old 4-choice plain-text dialogue soft-trap:
##   1. "sell" (出售物品): Visual pocket grid w/ multi-select batch selling, dark oscilloscope payout readout & cancel!
##   2. "catalog" (订购目录): Visual grid of acquired items showing "现货" vs "明早送达" & biome-neutral supply slots.
##   3. "ledger" (进货簿): Strictly READ-ONLY visual warehouse & incoming logistics sheet (never deducts bells!).

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")

signal sell_entries_requested(entries: Array)
signal catalog_buy_requested(entry: Dictionary)
signal closed()

const TABS: Array[Dictionary] = [
	{"id": "sell", "label": "出售物品", "short": "出售", "icon": "coin"},
	{"id": "catalog", "label": "订购目录", "short": "目录", "icon": "package"},
	{"id": "ledger", "label": "进货簿", "short": "进货簿", "icon": "book"},
]

var db: IsleContentDBScript = null
var thumb_baker: Variant = null

var is_open: bool = false
var bound_cid: String = "clover"
var bound_control_seq: int = -1
var active_tab: String = "sell"
var _visitor_only: bool = false
var _visible_tabs: Array[Dictionary] = []
var wallet_total: int = 0
var sell_entries: Array[Dictionary] = []
var catalog_entries: Array[Dictionary] = []
var ledger_entries: Array[Dictionary] = []
var ledger_stored_count: int = 0
var ledger_capacity: int = 24
var ledger_incoming_count: int = 0
var ledger_free_slots: int = 0

var _selected_sell_slots: Dictionary = {} # pocket slot -> units to sell
var _editing: Dictionary = {}
var _qty_input := LineEdit.new()
var _qty_row := Rect2()
var _qty_buttons: Dictionary = {}
var _selected_catalog_idx: int = 0
var _page: int = 0
var _total_pages: int = 1
var _ui_tier: int = M.TIER_DESKTOP
var _kstate: M.KeycapState = M.KeycapState.new()
var _callbacks: Dictionary = {}
var _feedback_text: String = ""
var _feedback_ok: bool = true
var _feedback_until_ms: int = 0

var _panel_rect: Rect2 = Rect2()
var _close_rect: Rect2 = Rect2()
var _tab_rects: Array[Rect2] = []
var _body_rect: Rect2 = Rect2()
var _card_rects: Array[Dictionary] = []
var _pag_rects: Dictionary = {}
var _aux_btn_rect: Rect2 = Rect2()
var _cta_rect: Rect2 = Rect2()
var _layout_dirty: bool = true
var _layout_vp_size: Vector2 = Vector2(-1.0, -1.0)


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_qty_input.name = "SellQuantity"
	_qty_input.visible = false
	_qty_input.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_qty_input.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
	_qty_input.context_menu_enabled = false
	M.style_compact_input(_qty_input)
	add_child(_qty_input)
	_qty_input.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
			_focus_quantity()
			_qty_input.accept_event()
	)
	_qty_input.text_changed.connect(_on_quantity_changed)
	_qty_input.text_submitted.connect(func(_value: String) -> void: _qty_input.release_focus())
	_qty_input.focus_exited.connect(func() -> void:
		# Commit before a same-frame checkout, even if text_changed is still queued.
		_on_quantity_changed(_qty_input.text)
		_sync_quantity_text()
	)
	set_process(false)
	resized.connect(func() -> void:
		if is_open:
			_layout_dirty = true
			_compute_layout()
			_request_visible_thumbs()
			queue_redraw()
	)


func _process(_delta: float) -> void:
	if not is_open or _feedback_until_ms <= 0:
		set_process(false)
		return
	if Time.get_ticks_msec() > _feedback_until_ms:
		_feedback_text = ""
		_feedback_until_ms = 0
		set_process(false)
		queue_redraw()


static func _calc_pag_rects(r: Rect2, total_pages: int, compact: bool) -> Dictionary:
	if total_pages <= 1:
		return {"prev_rect": Rect2(), "mid_rect": Rect2(), "next_rect": Rect2()}
	var btn_w := 22.0 if compact else 28.0
	var mid_w := 48.0 if compact else 58.0
	var total_w := btn_w * 2.0 + mid_w + 8.0
	var x0 := roundf(r.position.x + (r.size.x - total_w) * 0.5)
	var y0 := roundf(r.position.y)
	var h := roundf(r.size.y)
	return {
		"prev_rect": Rect2(x0, y0, btn_w, h),
		"mid_rect": Rect2(x0 + btn_w + 4.0, y0, mid_w, h),
		"next_rect": Rect2(x0 + btn_w + 4.0 + mid_w + 4.0, y0, btn_w, h),
	}


func _exit_tree() -> void:
	if thumb_baker != null and is_instance_valid(thumb_baker) and thumb_baker.has_signal("thumbnails_ready"):
		if thumb_baker.is_connected("thumbnails_ready", _on_thumbnails_ready):
			thumb_baker.disconnect("thumbnails_ready", _on_thumbnails_ready)


func _bind_thumb_signal() -> void:
	if thumb_baker == null or not is_instance_valid(thumb_baker) or not thumb_baker.has_signal("thumbnails_ready"):
		return
	if not thumb_baker.is_connected("thumbnails_ready", _on_thumbnails_ready):
		thumb_baker.connect("thumbnails_ready", _on_thumbnails_ready)


func _on_thumbnails_ready(_stats: Variant = null) -> void:
	## MV-20: a queued thumbnail finished baking -> repaint the open ledger page immediately.
	if is_open and visible:
		queue_redraw()


func _request_thumb(item_id: String, variant: String = "") -> void:
	if item_id.is_empty() or thumb_baker == null or not is_instance_valid(thumb_baker):
		return
	if thumb_baker.has_method("prewarm_thumb"):
		thumb_baker.call("prewarm_thumb", item_id, variant)
	elif thumb_baker.has_method("queue_bake_item"):
		thumb_baker.call("queue_bake_item", item_id, variant)


func _request_visible_thumbs() -> void:
	_bind_thumb_signal()
	_prewarm_visible_thumbs.call_deferred()


func _prewarm_visible_thumbs() -> void:
	## MV-20: front-queue the thumbnails of the currently visible tab page (sell / catalog / ledger).
	if not is_open or not visible or thumb_baker == null or not is_instance_valid(thumb_baker):
		return
	_bind_thumb_signal()
	for cd in _card_rects:
		var en := cd["entry"] as Dictionary
		_request_thumb(String(en.get("id", "")))


func _draw_thumb_placeholder(r: Rect2) -> void:
	## MV-20: soft recessed Millennium loading badge instead of a blank empty square while baking.
	if r.size.x < 8.0 or r.size.y < 8.0:
		return
	var s := floorf(minf(r.size.x, r.size.y))
	var box := Rect2(roundf(r.position.x + (r.size.x - s) * 0.5), roundf(r.position.y + (r.size.y - s) * 0.5), s, s)
	M._draw_round_box(self, box, Color("#EAE3D3"), Color("#D3CEC0"), 1, 5)
	var c := box.get_center()
	if s >= 20.0:
		M.draw_pixel_ring(self, c, maxf(4.0, floorf(s * 0.2)), 2.0, Color("#DDD5C4"), Color("#BDB39C"))
	var d := maxf(2.0, floorf(s * 0.12))
	draw_rect(Rect2(roundf(c.x - d * 0.5), roundf(c.y - d * 0.5), d, d), Color("#A89E87"), true)


func setup(p_db: IsleContentDBScript, p_baker: Variant = null) -> void:
	db = p_db
	thumb_baker = p_baker


func get_panel_rect() -> Rect2:
	_compute_layout()
	return _panel_rect


func _sync_visible_tabs() -> void:
	_visible_tabs.clear()
	for td in TABS:
		if _visitor_only and String(td["id"]) != "sell":
			continue
		_visible_tabs.append(td)
	if _visible_tabs.is_empty():
		_visible_tabs.append(TABS[0])


func get_visible_tab_ids() -> Array[String]:
	var out: Array[String] = []
	for td in _visible_tabs:
		out.append(String(td["id"]))
	return out


func open_modal(initial_tab: String, data: Dictionary, callbacks: Dictionary = {}) -> void:
	_visitor_only = bool(data.get("visitor_only", false))
	_sync_visible_tabs()
	active_tab = "sell" if _visitor_only else (initial_tab if initial_tab in ["sell", "catalog", "ledger"] else "sell")
	_callbacks = callbacks
	_selected_sell_slots.clear()
	_selected_catalog_idx = 0
	_page = 0
	_feedback_text = ""
	_feedback_until_ms = 0
	set_process(false)
	_apply_data(data)
	_kstate.reset(self)
	is_open = true
	visible = true
	_layout_dirty = true
	_compute_layout()
	IsleMotionScript.animate_modal_open(self)
	ValleyPocketUiTheme.play_sfx("open", self)
	_request_visible_thumbs()
	queue_redraw()


func set_feedback(ok: bool, text: String, duration_ms: int = 2800) -> void:
	_feedback_ok = ok
	_feedback_text = text
	_feedback_until_ms = Time.get_ticks_msec() + maxi(800, duration_ms)
	if is_open and DisplayServer.get_name() != "headless":
		set_process(true)
	queue_redraw()


func refresh_data(data: Dictionary) -> void:
	_apply_data(data)
	_layout_dirty = true
	_compute_layout()
	_request_visible_thumbs()
	queue_redraw()


func _apply_data(data: Dictionary) -> void:
	bound_cid = String(data.get("bound_cid", bound_cid)).strip_edges().to_lower()
	if bound_cid.is_empty():
		bound_cid = "clover"
	if data.has("bound_control_seq"):
		bound_control_seq = int(data["bound_control_seq"])
	_visitor_only = bool(data.get("visitor_only", false))
	_sync_visible_tabs()
	if _visitor_only:
		active_tab = "sell"
	_stop_editing()
	var previous := {}
	for entry in sell_entries:
		if _selected_sell_slots.has(entry.slot):
			previous[entry.slot] = entry.item
	wallet_total = int(data.get("wallet_total", wallet_total))
	var se_v: Variant = data.get("sell_entries", [])
	sell_entries = []
	if se_v is Array:
		for x in se_v as Array:
			if x is Dictionary:
				sell_entries.append(x as Dictionary)
	var valid_slots: Dictionary = {}
	for en in sell_entries:
		# A partial sale leaves the stack in its slot. Never reselect the remainder or a replacement.
		if not bool(en.get("locked", false)) and previous.get(en.slot) == en.item:
			valid_slots[int(en.get("slot", -1))] = true
	for k_sl in _selected_sell_slots.keys():
		if not valid_slots.has(k_sl):
			_selected_sell_slots.erase(k_sl)

	catalog_entries = []
	ledger_entries = []
	if _visitor_only:
		_selected_catalog_idx = 0
		ledger_stored_count = 0
		ledger_capacity = maxi(1, int(data.get("storage_capacity", 24)))
		ledger_incoming_count = 0
		ledger_free_slots = 0
		return

	var ce_v: Variant = data.get("catalog_entries", [])
	if ce_v is Array:
		for x in ce_v as Array:
			if x is Dictionary:
				catalog_entries.append(x as Dictionary)
	_selected_catalog_idx = clampi(_selected_catalog_idx, 0, maxi(0, catalog_entries.size() - 1))

	var le_v: Variant = data.get("ledger_entries", [])
	if le_v is Array:
		for x in le_v as Array:
			if x is Dictionary:
				ledger_entries.append(x as Dictionary)
	ledger_stored_count = int(data.get("stored_count", 0))
	ledger_capacity = maxi(1, int(data.get("storage_capacity", 24)))
	ledger_incoming_count = int(data.get("incoming_count", 0))
	ledger_free_slots = int(data.get("free_slots", 0))


func close_modal() -> void:
	if not is_open:
		return
	is_open = false
	_stop_editing()
	set_process(false)
	_card_rects.clear()
	_pag_rects.clear()
	_aux_btn_rect = Rect2()
	_cta_rect = Rect2()
	_kstate.reset(self)
	IsleMotionScript.animate_modal_close(self, func() -> void:
		closed.emit()
	)


func _stop_editing() -> void:
	_editing = {}
	_qty_input.release_focus()
	_qty_input.hide()


func _sync_quantity_text() -> void:
	if not _editing.is_empty():
		_qty_input.text = str(_selected_sell_slots[_editing.slot])
		_qty_input.caret_column = _qty_input.text.length()


func _focus_quantity() -> void:
	_qty_input.grab_focus()
	_qty_input.edit()
	_qty_input.select_all()


func _on_quantity_changed(value: String) -> void:
	if _editing.is_empty() or not _qty_input.visible or value.is_empty():
		return
	if not value.is_valid_int() or value.length() > 9:
		_sync_quantity_text()
		return
	var qty := clampi(value.to_int(), 1, _editing.qty)
	_selected_sell_slots[_editing.slot] = qty
	if str(qty) != value:
		_sync_quantity_text()
	queue_redraw()


func _select_stack(entry: Dictionary) -> void:
	var slot := int(entry.slot)
	var remove: bool = _selected_sell_slots.has(slot) and (entry.qty == 1 or _editing.get("slot") == slot)
	_stop_editing()
	if remove:
		_selected_sell_slots.erase(slot)
	else:
		if not _selected_sell_slots.has(slot):
			_selected_sell_slots[slot] = 1
		_editing = entry
		if entry.qty > 1:
			_sync_quantity_text()
			_qty_input.show()
			_focus_quantity()
	queue_redraw()


func _count_unlocked_sell_entries() -> int:
	var n := 0
	for en in sell_entries:
		if not bool(en.get("locked", false)):
			n += 1
	return n


func _selected_sell_payout() -> Dictionary:
	var total := 0
	var units := 0
	var picked: Array[Dictionary] = []
	for en in sell_entries:
		if bool(en.get("locked", false)):
			continue
		if _selected_sell_slots.has(en.slot):
			var qty := clampi(int(_selected_sell_slots[en.slot]), 1, en.qty)
			# Preserve item.qty for the transaction's inventory snapshot check.
			var sale := en.duplicate()
			sale.qty = qty
			sale.price = qty * int(en.unit_price)
			picked.append(sale)
			total += int(sale.price)
			units += qty
	return {"entries": picked, "total": total, "units": units}


func _compute_layout() -> void:
	var vs := size
	if vs.x < 64.0 or vs.y < 64.0:
		return
	_ui_tier = M.ui_tier(vs)
	var is_tiny := (_ui_tier == M.TIER_TINY)
	var is_ultra := (vs.x <= 460.0)
	var is_short := (_ui_tier != M.TIER_DESKTOP)
	var pw := minf(vs.x - (8.0 if is_ultra else 16.0), 516.0 if is_tiny else (608.0 if is_short else 624.0))
	var ph := minf(vs.y - 16.0, 342.0 if is_short else 388.0)
	var px := roundf((vs.x - pw) * 0.5)
	var py := roundf((vs.y - ph) * 0.5)
	_panel_rect = Rect2(px, py, pw, ph)

	var pad := 8.0 if is_ultra else (10.0 if is_tiny else 12.0)
	var hdr_h := 24.0
	_close_rect = Rect2(px + pw - pad - 24.0, py + pad, 24.0, hdr_h)

	if _visible_tabs.is_empty():
		_sync_visible_tabs()
	_tab_rects.clear()
	var ty := py + pad + hdr_h + 6.0
	var th := 24.0
	var tw := 76.0 if is_tiny else 94.0
	var tx := px + pad
	for _i in range(_visible_tabs.size()):
		_tab_rects.append(Rect2(tx, ty, tw, th))
		tx += tw + 6.0

	var has_foot := (active_tab != "ledger")
	var foot_h := 30.0
	var body_y := ty + th + 6.0
	var body_end := (py + ph - pad - foot_h - 6.0) if has_foot else (py + ph - pad)
	_qty_buttons.clear()
	_qty_row = Rect2()
	if active_tab == "sell" and not sell_entries.is_empty():
		var h := M.H_KEY_SM if is_short else M.H_KEY_MD
		_qty_row = Rect2(px + pad, body_end - h, pw - pad * 2.0, h)
		body_end = _qty_row.position.y - 6.0
		var right := _qty_row.end.x
		var y := _qty_row.position.y
		var all_w := 52.0 if is_tiny else 64.0
		_qty_buttons["all"] = Rect2(right - all_w, y, all_w, h)
		right -= all_w + M.SP_4
		_qty_buttons["plus"] = Rect2(right - h, y, h, h)
		right -= h + M.SP_4
		_qty_input.size = Vector2(52.0, h)
		_qty_input.position = Vector2(right - _qty_input.size.x, y)
		_qty_buttons["minus"] = Rect2(_qty_input.position.x - M.SP_4 - h, y, h, h)
	_body_rect = Rect2(px + pad, body_y, pw - pad * 2.0, maxf(80.0, body_end - body_y))

	_card_rects.clear()
	var lpad := 6.0 if is_ultra else 8.0
	var pag_h := 22.0
	var top_inset := (34.0 if active_tab == "ledger" else 0.0)
	var grid_y := _body_rect.position.y + lpad + top_inset
	var grid_w := _body_rect.size.x - lpad * 2.0

	if active_tab == "ledger":
		var cols := 2 if is_tiny else 3
		var avail_h := _body_rect.end.y - grid_y - lpad
		var rows_n := 3 if (is_short and avail_h < 160.0) else (4 if is_short else 5)
		var per_p := cols * rows_n
		_total_pages = maxi(1, int(ceil(float(maxi(1, ledger_entries.size())) / float(per_p))))
		_page = clampi(_page, 0, _total_pages - 1)
		var grid_h := _body_rect.end.y - grid_y - lpad - (pag_h + 4.0 if _total_pages > 1 else 0.0)
		var gap := 4.0 if is_ultra else 6.0
		var cw := floorf((grid_w - gap * float(cols - 1)) / float(cols))
		var ch := floorf((grid_h - gap * float(rows_n - 1)) / float(rows_n))
		var s0 := _page * per_p
		for k in range(mini(per_p, maxi(0, ledger_entries.size() - s0))):
			var r_i := k / cols
			var c_i := k % cols
			_card_rects.append({
				"idx": s0 + k,
				"rect": Rect2(_body_rect.position.x + lpad + float(c_i) * (cw + gap), grid_y + float(r_i) * (ch + gap), cw, ch),
				"entry": ledger_entries[s0 + k],
			})
	else:
		var list: Array[Dictionary] = sell_entries if active_tab == "sell" else catalog_entries
		var cols := 4 if is_tiny else 5
		var rows_n := 2 if is_short else 3
		if active_tab == "sell":
			var available := _body_rect.end.y - grid_y - lpad
			if list.size() > cols * rows_n:
				available -= pag_h + 4.0
			rows_n = clampi(floori((available + 6.0) / 62.0), 1, rows_n)
		var per_p := cols * rows_n
		_total_pages = maxi(1, int(ceil(float(maxi(1, list.size())) / float(per_p))))
		_page = clampi(_page, 0, _total_pages - 1)
		var grid_h := _body_rect.end.y - grid_y - lpad - (pag_h + 4.0 if _total_pages > 1 else 0.0)
		var gap := 4.0 if is_ultra else 6.0
		var cw := floorf((grid_w - gap * float(cols - 1)) / float(cols))
		var ch := floorf((grid_h - gap * float(rows_n - 1)) / float(rows_n))
		var s0 := _page * per_p
		for k in range(mini(per_p, maxi(0, list.size() - s0))):
			var r_i := k / cols
			var c_i := k % cols
			_card_rects.append({
				"idx": s0 + k,
				"rect": Rect2(_body_rect.position.x + lpad + float(c_i) * (cw + gap), grid_y + float(r_i) * (ch + gap), cw, ch),
				"entry": list[s0 + k],
			})

	if has_foot:
		var fy := py + ph - pad - foot_h
		var cta_w := 134.0 if is_tiny else 156.0
		_cta_rect = Rect2(px + pw - pad - cta_w, fy, cta_w, foot_h)
		if active_tab == "sell" and not sell_entries.is_empty():
			var aux_w := 68.0 if is_tiny else 76.0
			_aux_btn_rect = Rect2(_cta_rect.position.x - aux_w - 6.0, fy, aux_w, foot_h)
		else:
			_aux_btn_rect = Rect2()
	else:
		_cta_rect = Rect2()
		_aux_btn_rect = Rect2()
	var pag_r := Rect2(_body_rect.position.x + 8.0, _body_rect.end.y - 26.0, _body_rect.size.x - 16.0, 22.0)
	_pag_rects = _calc_pag_rects(pag_r, _total_pages, is_tiny)
	if not _editing.is_empty() and (active_tab != "sell" or not _card_rects.any(func(card: Dictionary) -> bool: return card.entry.slot == _editing.slot)):
		_stop_editing()
	_layout_dirty = false
	_layout_vp_size = vs


func _collect_hit_rects() -> Dictionary:
	var hits: Dictionary = {"close": _close_rect}
	for ti in range(_tab_rects.size()):
		hits["tab_%d" % ti] = _tab_rects[ti]
	if active_tab != "ledger":
		for ci in range(_card_rects.size()):
			hits["card_%d" % ci] = _card_rects[ci]["rect"] as Rect2
	var pr: Rect2 = _pag_rects.get("prev_rect", Rect2()) as Rect2
	var nr: Rect2 = _pag_rects.get("next_rect", Rect2()) as Rect2
	if pr.has_area():
		hits["pag_prev"] = pr
	if nr.has_area():
		hits["pag_next"] = nr
	if _aux_btn_rect.has_area():
		hits["aux"] = _aux_btn_rect
	if _cta_rect.has_area():
		hits["cta"] = _cta_rect
	if _qty_input.visible:
		hits.merge(_qty_buttons)
	return hits


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	_kstate.update(self, event, _collect_hit_rects())
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			if _page > 0:
				_page -= 1
				ValleyPocketUiTheme.play_sfx("tab", self)
				_compute_layout()
				_request_visible_thumbs()
				queue_redraw()
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			if _page + 1 < _total_pages:
				_page += 1
				ValleyPocketUiTheme.play_sfx("tab", self)
				_compute_layout()
				_request_visible_thumbs()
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
		if _qty_input.visible and _qty_input.text.is_empty() and _cta_rect.has_point(mp):
			_focus_quantity()
			accept_event()
			return
		_qty_input.release_focus()
		if _close_rect.has_point(mp) or not _panel_rect.has_point(mp):
			ValleyPocketUiTheme.play_sfx("close", self)
			close_modal()
			accept_event()
			return
		for ti in range(_tab_rects.size()):
			if _tab_rects[ti].has_point(mp) and ti < _visible_tabs.size():
				var next_t := String(_visible_tabs[ti]["id"])
				if next_t != active_tab:
					active_tab = next_t
					_page = 0
					_card_rects.clear()
					_pag_rects.clear()
					_kstate.reset(self)
					ValleyPocketUiTheme.play_sfx("tab", self)
					_layout_dirty = true
					_compute_layout()
					_request_visible_thumbs()
					queue_redraw()
				accept_event()
				return
		var pr: Rect2 = _pag_rects.get("prev_rect", Rect2()) as Rect2
		var nr: Rect2 = _pag_rects.get("next_rect", Rect2()) as Rect2
		if pr.has_area() and pr.has_point(mp) and _page > 0:
			_page -= 1
			ValleyPocketUiTheme.play_sfx("tab", self)
			_compute_layout()
			_request_visible_thumbs()
			queue_redraw()
			accept_event()
			return
		if nr.has_area() and nr.has_point(mp) and _page + 1 < _total_pages:
			_page += 1
			ValleyPocketUiTheme.play_sfx("tab", self)
			_compute_layout()
			_request_visible_thumbs()
			queue_redraw()
			accept_event()
			return
		if active_tab == "sell":
			if _qty_input.visible:
				for key in _qty_buttons:
					if not _qty_buttons[key].has_point(mp):
						continue
					var qty := int(_selected_sell_slots[_editing.slot])
					var next := int(_editing.qty) if key == "all" else qty + (1 if key == "plus" else -1)
					_selected_sell_slots[_editing.slot] = clampi(next, 1, _editing.qty)
					_sync_quantity_text()
					queue_redraw()
					accept_event()
					return
			for cd in _card_rects:
				if (cd["rect"] as Rect2).has_point(mp):
					var en := cd["entry"] as Dictionary
					if bool(en.get("locked", false)):
						ValleyPocketUiTheme.play_sfx("deny", self)
						set_feedback(false, "已锁定，请先在口袋解锁")
						accept_event()
						return
					_select_stack(en)
					ValleyPocketUiTheme.play_sfx("tab", self)
					queue_redraw()
					accept_event()
					return
			if _aux_btn_rect.has_area() and _aux_btn_rect.has_point(mp):
				var unlocked_n := _count_unlocked_sell_entries()
				if unlocked_n <= 0:
					ValleyPocketUiTheme.play_sfx("deny", self)
					set_feedback(false, "可售物品均已锁定")
					accept_event()
					return
				_stop_editing()
				if _selected_sell_slots.size() >= unlocked_n:
					_selected_sell_slots.clear()
				else:
					for en in sell_entries:
						if not bool(en.get("locked", false)) and not _selected_sell_slots.has(en.slot):
							_selected_sell_slots[en.slot] = int(en.qty)
				ValleyPocketUiTheme.play_sfx("tab", self)
				queue_redraw()
				accept_event()
				return
			if _cta_rect.has_area() and _cta_rect.has_point(mp):
				var pay := _selected_sell_payout()
				var picked: Array = pay["entries"] as Array
				if picked.is_empty():
					ValleyPocketUiTheme.play_sfx("deny", self)
				else:
					var cb: Variant = _callbacks.get("on_sell", Callable())
					if cb is Callable and (cb as Callable).is_valid():
						(cb as Callable).call(picked)
					sell_entries_requested.emit(picked)
				accept_event()
				return
		elif active_tab == "catalog":
			for cd in _card_rects:
				if (cd["rect"] as Rect2).has_point(mp):
					_selected_catalog_idx = int(cd["idx"])
					ValleyPocketUiTheme.play_sfx("tab", self)
					queue_redraw()
					accept_event()
					return
			if _cta_rect.has_area() and _cta_rect.has_point(mp):
				if catalog_entries.is_empty():
					ValleyPocketUiTheme.play_sfx("deny", self)
				else:
					var en := catalog_entries[clampi(_selected_catalog_idx, 0, catalog_entries.size() - 1)]
					var price_v := int(en.get("price", 0))
					var in_stock := not String(en.get("uid", "")).is_empty()
					var can_ord := (in_stock or ledger_free_slots > 0) and wallet_total >= price_v
					if not can_ord:
						ValleyPocketUiTheme.play_sfx("deny", self)
					else:
						var cb2: Variant = _callbacks.get("on_catalog_buy", Callable())
						if cb2 is Callable and (cb2 as Callable).is_valid():
							(cb2 as Callable).call(en.duplicate(true))
						catalog_buy_requested.emit(en.duplicate(true))
				accept_event()
				return
		accept_event()


func _draw_sell_quantity(f: Font) -> void:
	if not _qty_row.has_area():
		return
	var y := M.text_baseline_y(_qty_row.position.y, _qty_row.size.y, 12)
	var x := _qty_row.position.x + M.SP_4
	if _editing.is_empty():
		M.draw_text(self, f, Vector2(x, y), "点选物品可调整数量，支持多选", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
		return
	var nm := db.get_item_name(_editing.id) if db != null else String(_editing.id)
	var info := "持有 %d  ·  单价 %s G" % [_editing.qty, IsleWalletScript.format_number(_editing.unit_price)]
	var info_w := M.measure_text_px(info, 12)
	var label_end := _qty_row.end.x
	if _qty_input.visible:
		label_end = _qty_buttons.minus.position.x - M.SP_8
		M.draw_text(self, f, Vector2(label_end - 26.0, y), "数量", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
		label_end -= 36.0
		var current := int(_selected_sell_slots[_editing.slot])
		for key in _qty_buttons:
			var enabled := current > 1 if key == "minus" else current < int(_editing.qty)
			var label := "全部" if key == "all" else ("+" if key == "plus" else "-")
			M.draw_icon_keycap(self, _qty_buttons[key], "", label, "normal" if enabled else "locked", enabled and _kstate.is_pressed(key), enabled and _kstate.is_hovered(key))
	if M.measure_text_px(nm, 12) + info_w + M.SP_12 > label_end - x:
		info = "持有 %d" % _editing.qty
		info_w = M.measure_text_px(info, 12)
	var name_text := M.fit_text_px(nm, label_end - x - info_w - M.SP_12, 12)
	M.draw_text(self, f, Vector2(x, y), name_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
	M.draw_text(self, f, Vector2(x + M.measure_text_px(name_text, 12) + M.SP_12, y), info, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)


func _draw() -> void:
	if not is_open:
		return
	if _layout_dirty or _layout_vp_size != size:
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
	M.draw_text(self, f, Vector2(px + pad + 30.0, M.text_baseline_y(py + pad, 24.0, 12)), "搭档小屋", HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, M.COL_INK_DEEP, true)
	var w_str := "%s G" % IsleWalletScript.format_number(wallet_total)
	var wp_w := clampf(M.measure_text_px(w_str, 12) + 34.0, 82.0, 140.0)
	M.draw_price_tag(self, Rect2(_close_rect.position.x - wp_w - 8.0, py + pad + 1.0, wp_w, 22.0), w_str, true, true, true)
	M.draw_icon_keycap(self, _close_rect, "close", "", "normal", _kstate.is_pressed("close"), _kstate.is_hovered("close"))

	# Tabs
	for ti in range(_visible_tabs.size()):
		var td := _visible_tabs[ti]
		var active := String(td["id"]) == active_tab
		var tk := "tab_%d" % ti
		var lbl := String(td["short"]) if is_tiny else String(td["label"])
		M.draw_icon_keycap(self, _tab_rects[ti], String(td["icon"]), lbl, "mint" if active else "normal", _kstate.is_pressed(tk), _kstate.is_hovered(tk))

	# Body Recessed LCD
	M.draw_lcd_screen(self, _body_rect, false, true)
	var pag_r := Rect2(_body_rect.position.x + 8.0, _body_rect.end.y - 26.0, _body_rect.size.x - 16.0, 22.0)

	if active_tab == "ledger":
		# Top Summary Row: Visual Warehouse Progress + Biome-Neutral Inbound Slots
		var sx := _body_rect.position.x + 10.0
		var sy := _body_rect.position.y + 8.0
		var sw := _body_rect.size.x - 20.0
		var cap_frac := clampf(float(ledger_stored_count) / float(ledger_capacity), 0.0, 1.0)
		var left_w := floorf(sw * (0.38 if is_tiny else 0.44))
		M.draw_text(self, f, Vector2(sx, sy + 11.0), "仓库存货 %d / %d" % [ledger_stored_count, ledger_capacity], HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, M.COL_INK_DEEP)
		M.draw_segmented_meter(self, Rect2(sx, sy + 15.0, left_w, 8.0), cap_frac, 12)
		var ship_pill_w := sw - left_w - 10.0
		var ship_s := "明早到货 %d 件 · 余 %d 补给位" % [ledger_incoming_count, ledger_free_slots]
		if M.measure_text_px(ship_s, 12) + 32.0 > ship_pill_w:
			ship_s = "明早到货 %d · 空位 %d" % [ledger_incoming_count, ledger_free_slots]
		M.draw_badge_pill(self, Rect2(sx + left_w + 10.0, sy + 1.0, ship_pill_w, 22.0), "package", ship_s, M.COL_CHASSIS_CREAM, M.COL_RULE, M.COL_SCREEN_INK)
		M.draw_hairline(self, sx, sy + 28.0, sw)

		if ledger_entries.is_empty():
			M.draw_empty_state(self, Rect2(_body_rect.position.x, sy + 32.0, _body_rect.size.x, _body_rect.end.y - sy - 36.0), "book", "仓库暂无待补货记录", "")
		else:
			for cd in _card_rects:
				var r := cd["rect"] as Rect2
				var en := cd["entry"] as Dictionary
				var iid := String(en.get("id", ""))
				var stored := int(en.get("stored", 0))
				var incoming := int(en.get("incoming", 0))
				M.draw_cozy_card(self, r, Color("#FAF5E8"), M.COL_RULE, Color("#DDD5C4"), 3.0)
				var th: Texture2D = thumb_baker.get_thumb(iid) if (thumb_baker != null and thumb_baker.has_method("get_thumb")) else null
				var icon_box := Rect2(r.position.x + 4.0, r.position.y + 3.0, r.size.y - 6.0, r.size.y - 6.0)
				if th != null:
					M.draw_pixel_thumb(self, th, icon_box)
				else:
					_draw_thumb_placeholder(icon_box)
				var ix := icon_box.end.x + 5.0
				var iw := maxf(24.0, r.end.x - ix - 6.0)
				var nm := db.get_item_name(iid) if db != null else iid
				var stat_parts: PackedStringArray = []
				if stored > 0:
					stat_parts.append("在库×%d" % stored)
				if incoming > 0:
					stat_parts.append("在途×%d" % incoming)
				var stat_s := " · ".join(stat_parts)
				if r.size.y < 32.0:
					var base_y := M.text_baseline_y(r.position.y, r.size.y, 12)
					var stat_w := M.measure_text_px(stat_s, 12) if not stat_s.is_empty() else 0.0
					var nm_w := maxf(24.0, iw - (stat_w + 6.0 if stat_w > 0.0 else 0.0))
					M.draw_text(self, f, Vector2(ix, base_y), M.fit_text_px(nm, nm_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, M.COL_INK_DEEP)
					if not stat_s.is_empty():
						M.draw_text(self, f, Vector2(r.end.x - 6.0 - stat_w, base_y), stat_s, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, M.COL_ACCENT_TEXT if incoming > 0 else M.COL_SCREEN_DIM)
				else:
					M.draw_text(self, f, Vector2(ix, r.position.y + 14.0), M.fit_text_px(nm, iw, 12), HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, M.COL_INK_DEEP)
					M.draw_text(self, f, Vector2(ix, r.end.y - 5.0), M.fit_text_px(stat_s, iw, 12), HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, M.COL_ACCENT_TEXT if incoming > 0 else M.COL_SCREEN_DIM)
		if _total_pages > 1:
			M.draw_pagination_bar(self, pag_r, _page, _total_pages, is_tiny, _kstate)
		return

	if active_tab == "sell":
		if sell_entries.is_empty():
			M.draw_empty_state(self, _body_rect, "bag", "口袋里暂无可出售物品", "")
		else:
			for ci in range(_card_rects.size()):
				var cd := _card_rects[ci]
				var r := cd["rect"] as Rect2
				var en := cd["entry"] as Dictionary
				var iid := String(en.get("id", ""))
				var sl := int(en.get("slot", -1))
				var qty := int((en.get("item", {}) as Dictionary).get("qty", 1))
				var is_locked := bool(en.get("locked", false))
				var is_sel := (not is_locked) and _selected_sell_slots.has(sl)
				var selected_qty := int(_selected_sell_slots.get(sl, 0))
				var ck := "card_%d" % ci
				var cf := M.draw_keycap(self, r, "locked" if is_locked else ("mint" if is_sel else "normal"), (not is_locked) and _kstate.is_pressed(ck), (not is_locked) and _kstate.is_hovered(ck))
				if is_locked:
					M._draw_round_box(self, cf.grow(-0.5), Color(0.95, 0.77, 0.30, 0.14), Color("#C98E2B"), 1, 5)
				elif is_sel:
					if _editing.get("slot") == sl:
						M.draw_focus_brackets(self, r, 0.0, M.COL_HOT)
					M.draw_led(self, Vector2(cf.end.x - 10.0, cf.position.y + 4.0), true)
				var item_rec: Dictionary = en.get("item", {}) as Dictionary
				var th: Texture2D = thumb_baker.get_thumb(iid, String(item_rec.get("variant", ""))) if (thumb_baker != null and thumb_baker.has_method("get_thumb")) else null
				var count_text := "%d/%d" % [selected_qty, qty] if is_sel else "×%d" % qty
				var th_r := Rect2(cf.position.x + 2.0, cf.position.y + 2.0, cf.size.x - 4.0, cf.size.y - 31.0)
				if qty > 1:
					var left := th_r.position.x + M.measure_text_px(count_text, 12) + M.SP_4
					var thumb_size := minf(th_r.size.y, th_r.end.x - left - 14.0)
					var thumb_x := maxf(left, th_r.get_center().x - thumb_size * 0.5)
					th_r = Rect2(roundf(thumb_x), roundf(th_r.get_center().y - thumb_size * 0.5), thumb_size, thumb_size)
				if th != null:
					M.draw_pixel_thumb(self, th, th_r, Color(1.0, 1.0, 1.0, 0.45) if is_locked else Color.WHITE)
				else:
					_draw_thumb_placeholder(th_r)
				if is_locked:
					var lbx := roundf(cf.end.x - 15.0)
					var lby := roundf(cf.position.y + 2.0)
					M._draw_round_box(self, Rect2(lbx, lby, 14.0, 14.0), Color("#FDF2CF"), Color("#9E6E22"), 1, 4)
					var l_ic := M.get_duotone_icon("lock", 12, false)
					if l_ic != null:
						draw_texture(l_ic, Vector2(lbx + 1.0, lby + 1.0))
				if qty > 1:
					M.draw_text(self, f, Vector2(cf.position.x + 4.0, cf.position.y + 13.0), count_text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, M.COL_SCREEN_DIM if is_locked else M.COL_INK_DEEP)
				var nm := (db.get_slot_display_name(item_rec) if db.has_method("get_slot_display_name") else db.get_item_name(iid)) if db != null else iid
				M.draw_text(self, f, Vector2(cf.position.x + 2.0, cf.end.y - 16.0), M.fit_text_px(nm, cf.size.x - 4.0, 12), HORIZONTAL_ALIGNMENT_CENTER, cf.size.x - 4.0, 12, M.COL_SCREEN_DIM if is_locked else (M.COL_ON_INK if is_sel else M.COL_INK_DEEP))
				if is_locked:
					var lp_r := Rect2(cf.position.x + 3.0, cf.end.y - 14.0, cf.size.x - 6.0, 13.0)
					M._draw_round_box(self, lp_r, Color("#FDF2CF"), Color("#C98E2B"), 1, 3)
					M.draw_text(self, f, Vector2(lp_r.position.x, M.text_baseline_y(lp_r.position.y, lp_r.size.y, 12)), "已锁定", HORIZONTAL_ALIGNMENT_CENTER, lp_r.size.x, 12, Color("#7A5314"))
				else:
					var price := selected_qty * int(en.unit_price) if is_sel else int(en.price)
					M.draw_price_tag(self, Rect2(cf.position.x + 3.0, cf.end.y - 14.0, cf.size.x - 6.0, 13.0), "+%sG" % IsleWalletScript.format_number(price), true, false, false)
			if _total_pages > 1:
				M.draw_pagination_bar(self, pag_r, _page, _total_pages, is_tiny, _kstate)

		_draw_sell_quantity(f)
		var pay := _selected_sell_payout()
		var cnt_s := (pay["entries"] as Array).size()
		var units_s := int(pay.get("units", cnt_s))
		var tot_s := int(pay["total"])
		var fy := _cta_rect.position.y
		var fh := _cta_rect.size.y
		var left_end := _aux_btn_rect.position.x - 8.0 if _aux_btn_rect.has_area() else _cta_rect.position.x - 8.0
		var has_fb := (not _feedback_text.is_empty()) and Time.get_ticks_msec() <= _feedback_until_ms
		var max_pay_w := maxf(76.0, left_end - (px + pad))
		var pay_r := Rect2(px + pad, fy + 2.0, minf(224.0 if has_fb and cnt_s == 0 else 156.0, max_pay_w), fh - 4.0)
		if cnt_s > 0:
			M.draw_price_tag(self, pay_r, "+%s G" % IsleWalletScript.format_number(tot_s), true, true, true)
		elif has_fb:
			M.draw_status_pill(self, pay_r, "check" if _feedback_ok else "alert", _feedback_text, "ok" if _feedback_ok else "danger", false)
		if _aux_btn_rect.has_area():
			var unlocked_cnt := _count_unlocked_sell_entries()
			var all_sel := unlocked_cnt > 0 and _selected_sell_slots.size() >= unlocked_cnt
			M.draw_icon_keycap(self, _aux_btn_rect, "", "清空" if all_sel else "全选", "locked" if unlocked_cnt <= 0 else "normal", unlocked_cnt > 0 and _kstate.is_pressed("aux"), unlocked_cnt > 0 and _kstate.is_hovered("aux"))
		var can_sell := cnt_s > 0
		M.draw_icon_keycap(self, _cta_rect, "coin" if can_sell else "", ("卖出 %d 件" % units_s) if can_sell else "未选物品", "coral" if can_sell else "locked", can_sell and _kstate.is_pressed("cta"), can_sell and _kstate.is_hovered("cta"))
		return

	# Tab 2: Catalog (订购目录)
	if catalog_entries.is_empty():
		M.draw_empty_state(self, _body_rect, "package", "还没有购买过商品", "现货陈列在左右侧厅，买过的物品会收录于此")
		M.draw_icon_keycap(self, _cta_rect, "", "暂无目录", "locked", false, false)
		return

	for ci in range(_card_rects.size()):
		var cd := _card_rects[ci]
		var r := cd["rect"] as Rect2
		var idx := int(cd["idx"])
		var en := cd["entry"] as Dictionary
		var iid := String(en.get("id", ""))
		var in_stock := not String(en.get("uid", "")).is_empty()
		var is_sel := (idx == _selected_catalog_idx)
		var ck := "card_%d" % ci
		var cf := M.draw_keycap(self, r, "mint" if is_sel else "normal", _kstate.is_pressed(ck), _kstate.is_hovered(ck))
		if is_sel:
			M.draw_focus_brackets(self, r, 0.0, M.COL_HOT)
		var th: Texture2D = thumb_baker.get_thumb(iid) if (thumb_baker != null and thumb_baker.has_method("get_thumb")) else null
		var th_r := Rect2(cf.position.x + 2.0, cf.position.y + 2.0, cf.size.x - 4.0, maxf(24.0, cf.size.y - 30.0))
		if th != null:
			M.draw_pixel_thumb(self, th, th_r)
		else:
			_draw_thumb_placeholder(th_r)
		if in_stock:
			M._draw_round_box(self, Rect2(cf.position.x + 2.0, cf.position.y + 2.0, 26.0, 12.0), M.COL_ON, M.COL_ON_SIDE, 1, 3)
			M.draw_text(self, f, Vector2(cf.position.x + 2.0, cf.position.y + 11.0), "现货", HORIZONTAL_ALIGNMENT_CENTER, 26.0, 12, M.COL_ON_INK)
		var nm := db.get_item_name(iid) if db != null else iid
		M.draw_text(self, f, Vector2(cf.position.x + 2.0, cf.end.y - 16.0), M.fit_text_px(nm, cf.size.x - 4.0, 12), HORIZONTAL_ALIGNMENT_CENTER, cf.size.x - 4.0, 12, M.COL_ON_INK if is_sel else M.COL_INK_DEEP)
		var pv := int(en.get("price", 0))
		M.draw_price_tag(self, Rect2(cf.position.x + 3.0, cf.end.y - 14.0, cf.size.x - 6.0, 13.0), "%s G" % IsleWalletScript.format_number(pv), wallet_total >= pv, true, false)

	if _total_pages > 1:
		M.draw_pagination_bar(self, pag_r, _page, _total_pages, is_tiny, _kstate)

	var sel_c := catalog_entries[clampi(_selected_catalog_idx, 0, catalog_entries.size() - 1)]
	var sc_price := int(sel_c.get("price", 0))
	var sc_stock := not String(sel_c.get("uid", "")).is_empty()
	var sc_aff := wallet_total >= sc_price
	var can_buy := (sc_stock or ledger_free_slots > 0) and sc_aff
	var fy2 := _cta_rect.position.y
	var fh2 := _cta_rect.size.y
	var p_str := "%s G" % IsleWalletScript.format_number(sc_price)
	var p_w := clampf(M.measure_text_px(p_str, 12) + 34.0, 80.0, 126.0)
	var p_r := Rect2(_cta_rect.position.x - p_w - 8.0, fy2 + 2.0, p_w, fh2 - 4.0)
	M.draw_price_tag(self, p_r, p_str, sc_aff, true, true)
	var note_w := maxf(48.0, p_r.position.x - (px + pad) - 8.0)
	var note_r := Rect2(px + pad, fy2 + 2.0, note_w, fh2 - 4.0)
	var has_fb2 := (not _feedback_text.is_empty()) and Time.get_ticks_msec() <= _feedback_until_ms
	if has_fb2:
		M.draw_status_pill(self, note_r, "check" if _feedback_ok else "alert", _feedback_text, "ok" if _feedback_ok else "danger", false)
	elif not sc_stock:
		var note_s := ("明早送达 · 余 %d 补给位" % ledger_free_slots) if ledger_free_slots > 0 else "明早补给位已满"
		if ledger_free_slots > 0 and M.measure_text_px(note_s, 12) + 28.0 > note_w:
			note_s = "明早送达 · 余 %d" % ledger_free_slots
		M.draw_badge_pill(self, note_r, "package", note_s, M.COL_CHASSIS_CREAM, M.COL_RULE, M.COL_SCREEN_INK, false)
	var cta_s := "余额不足" if not sc_aff else ("立即买下" if sc_stock else ("订购 · 明早送达" if ledger_free_slots > 0 else "补给位已满"))
	M.draw_icon_keycap(self, _cta_rect, "package" if can_buy else "", cta_s, "coral" if can_buy else "locked", can_buy and _kstate.is_pressed("cta"), can_buy and _kstate.is_hovered("cta"))
