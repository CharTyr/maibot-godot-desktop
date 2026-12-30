extends Control
class_name IsleCabinShelfTray
## Management Cabin Lightweight Single-Row Physical Cabinet Shelf Tray (Option B).
## Anchors right near the clicked small-item cabinet (tools / flower seeds / crop seeds /
## clothes / accessories) with ZERO dark full-screen backdrop so the 3D cabin stays alive:
## - Single horizontal shelf row (5-6 cubbies per page) with baked 32x32 item thumbs or 1x wearable
##   try-on previews, high-contrast dark oscilloscope price readouts, "新到" & "已售" stamps.
## - When inspecting wearables (clothes/accessories), displays a compact floating 3-view fitting
##   strip (正面 / 侧面 / 背面) docked cleanly right above the tray!
## - Strict <= 2 container layers, M.KeycapState hover/press, mouse wheel & keyboard support.

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")
const Maker = preload("res://scripts/valley_character_maker.gd")

signal buy_entry_requested(entry: Dictionary)
signal closed()

const POSE_TAGS: Array[String] = ["正面", "侧面", "背面"]

var db: IsleContentDBScript = null
var thumb_baker: Variant = null

var is_open: bool = false
var bound_cid: String = "clover"
var bound_control_seq: int = -1
var title: String = ""
var department: String = ""
var entries: Array[Dictionary] = []
var selected_index: int = 0
var wallet_total: int = 0

var _page: int = 0
var _total_pages: int = 1
var _anchor_ui: Vector2 = Vector2.ZERO
var _on_buy_cb: Callable = Callable()
var _kstate: M.KeycapState = M.KeycapState.new()
var _ui_tier: int = M.TIER_DESKTOP
var _feedback_text: String = ""
var _feedback_ok: bool = true
var _feedback_until_ms: int = 0

var _panel_rect: Rect2 = Rect2()
var _fitting_rect: Rect2 = Rect2()
var _close_rect: Rect2 = Rect2()
var _prev_rect: Rect2 = Rect2()
var _next_rect: Rect2 = Rect2()
var _shelf_rect: Rect2 = Rect2()
var _cubby_rects: Array[Dictionary] = [] # [{idx, rect, entry}]
var _dye_rects: Array[Dictionary] = [] # [{dye, rect}]
var _store_cta_rect: Rect2 = Rect2()
var _cta_rect: Rect2 = Rect2()
var _layout_dirty: bool = true
var _layout_vp_size: Vector2 = Vector2(-1.0, -1.0)


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	resized.connect(func() -> void:
		if is_open:
			_compute_layout()
			_request_visible_thumbs()
			queue_redraw()
	)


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
	## MV-20: a queued thumbnail finished baking -> repaint immediately (no hover/click needed).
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
	## MV-20: front-queue every cubby thumbnail of the visible shelf page so the very first open bakes first.
	if not is_open or not visible or thumb_baker == null or not is_instance_valid(thumb_baker):
		return
	_bind_thumb_signal()
	for cd in _cubby_rects:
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


func open_tray(
	p_title: String,
	p_department: String,
	p_entries: Array,
	p_anchor_ui: Vector2,
	p_wallet_total: int,
	p_on_buy: Callable = Callable(),
	p_bound_cid: String = "clover",
	p_bound_control_seq: int = -1
) -> void:
	bound_cid = p_bound_cid.strip_edges().to_lower() if not p_bound_cid.strip_edges().is_empty() else "clover"
	bound_control_seq = p_bound_control_seq
	title = p_title
	department = p_department
	entries.clear()
	for raw_e in p_entries:
		if raw_e is Dictionary:
			entries.append(raw_e as Dictionary)
	wallet_total = p_wallet_total
	_on_buy_cb = p_on_buy
	_page = 0
	selected_index = _first_available_index()
	_feedback_text = ""
	_feedback_ok = true
	_feedback_until_ms = 0
	_kstate.reset(self)
	var vs := size
	if vs.x < 64.0:
		vs = Vector2(660.0, 414.0)
	_anchor_ui = p_anchor_ui if (p_anchor_ui.x > 1.0 or p_anchor_ui.y > 1.0) else Vector2(vs.x * 0.5, vs.y * 0.56)
	is_open = true
	visible = true
	_compute_layout()
	IsleMotionScript.animate_anchored_open(self, _panel_rect.get_center().y >= _anchor_ui.y, IsleMotionScript.MODAL_COMPACT_OPEN_DUR_S)
	ValleyPocketUiTheme.play_sfx("open", self)
	_request_visible_thumbs()
	queue_redraw()


func set_purchase_feedback(ok: bool, text: String, duration_ms: int = 3200) -> void:
	_feedback_ok = ok
	_feedback_text = text
	_feedback_until_ms = Time.get_ticks_msec() + maxi(900, duration_ms)
	queue_redraw()


func _clear_feedback() -> void:
	_feedback_text = ""
	_feedback_until_ms = 0


func refresh_entries(p_entries: Array[Dictionary], p_wallet_total: int) -> void:
	entries = p_entries
	wallet_total = p_wallet_total
	if entries.is_empty():
		selected_index = -1
	elif selected_index < 0 or selected_index >= entries.size():
		selected_index = maxi(0, mini(selected_index, entries.size() - 1))
	if selected_index >= 0 and selected_index < entries.size() and bool(entries[selected_index].get("sold", false)):
		var alt := _first_available_index()
		if alt >= 0:
			selected_index = alt
	if selected_index >= 0:
		_page = selected_index / _per_page()
	else:
		_page = 0
	_layout_dirty = true
	_compute_layout()
	_request_visible_thumbs()
	queue_redraw()


func close_tray() -> void:
	if not is_open:
		return
	is_open = false
	_kstate.reset(self)
	IsleMotionScript.animate_modal_close(self, func() -> void:
		if not is_open:
			_cubby_rects.clear()
			_dye_rects.clear()
			_fitting_rect = Rect2()
			_prev_rect = Rect2()
			_next_rect = Rect2()
			_store_cta_rect = Rect2()
			_cta_rect = Rect2()
		closed.emit()
	)


func _first_available_index() -> int:
	for i in range(entries.size()):
		if not bool(entries[i].get("sold", false)):
			return i
	return 0 if not entries.is_empty() else -1


func _selected_entry() -> Dictionary:
	if selected_index >= 0 and selected_index < entries.size():
		return entries[selected_index]
	return {}


func _selected_has_views() -> bool:
	var sel := _selected_entry()
	var views_v: Variant = sel.get("views", [])
	return views_v is Array and (views_v as Array).size() >= 3


func _per_page() -> int:
	return 5 if _ui_tier == M.TIER_TINY else 6


func _compute_layout() -> void:
	var vs := size
	if vs.x < 64.0 or vs.y < 64.0:
		return
	_ui_tier = M.ui_tier(vs)
	var is_tiny := (_ui_tier == M.TIER_TINY)
	var per_p := _per_page()
	var vis_slots := mini(per_p, maxi(1, entries.size()))
	_total_pages = maxi(1, int(ceil(float(maxi(1, entries.size())) / float(per_p))))
	_page = clampi(_page, 0, _total_pages - 1)

	var cubby_w := 68.0 if is_tiny else 74.0
	var cubby_gap := 6.0
	var tray_pad := 10.0
	var min_tray_w := 340.0 if is_tiny else 390.0
	var content_w := float(vis_slots) * cubby_w + float(maxi(0, vis_slots - 1)) * cubby_gap + 16.0
	var pw := clampf(maxf(min_tray_w, content_w + tray_pad * 2.0), min_tray_w, vs.x - 16.0)
	var ph := 172.0 if is_tiny else 182.0

	var show_fit := _selected_has_views()
	var fit_h := 76.0 if show_fit else 0.0
	var fit_gap := 6.0 if show_fit else 0.0
	var block_h := ph + fit_h + fit_gap

	# Anchor right beside/below the clicked physical cabinet while keeping it visible!
	var px := roundf(clampf(_anchor_ui.x - pw * 0.5, 8.0, maxf(8.0, vs.x - pw - 8.0)))
	var py := roundf(_anchor_ui.y + 28.0)
	if py + ph > vs.y - 10.0:
		py = roundf(_anchor_ui.y - ph - 28.0)
	py = roundf(clampf(py, 8.0 + fit_h + fit_gap, maxf(8.0 + fit_h + fit_gap, vs.y - ph - 10.0)))
	if block_h > vs.y - 16.0:
		py = roundf(vs.y - ph - 8.0)
	_panel_rect = Rect2(px, py, pw, ph)

	_dye_rects.clear()
	if show_fit:
		var sel_dyes: Array = _selected_entry().get("dyes", []) as Array
		var extra_dw := 124.0 if sel_dyes.size() > 1 else 0.0
		var fw := minf(pw, 196.0 + extra_dw)
		var fy := maxf(6.0, py - fit_h - fit_gap)
		_fitting_rect = Rect2(px, fy, fw, fit_h)
		if sel_dyes.size() > 1:
			var sw_x0 := _fitting_rect.position.x + 196.0
			var sw_avail_w := _fitting_rect.end.x - sw_x0 - 8.0
			var cols := mini(5, sel_dyes.size())
			var sw_sz := 16.0
			var sw_gap := 4.0
			var rows := int(ceil(float(sel_dyes.size()) / float(maxi(1, cols))))
			var grid_w := float(cols) * sw_sz + float(maxi(0, cols - 1)) * sw_gap
			var grid_h := float(rows) * sw_sz + float(maxi(0, rows - 1)) * sw_gap
			var gx0 := roundf(sw_x0 + maxf(0.0, (sw_avail_w - grid_w) * 0.5))
			var gy0 := roundf(fy + (fit_h - grid_h) * 0.5)
			for di in range(sel_dyes.size()):
				var rc := di % cols
				var rr := di / cols
				_dye_rects.append({"dye": int(sel_dyes[di]), "rect": Rect2(gx0 + float(rc) * (sw_sz + sw_gap), gy0 + float(rr) * (sw_sz + sw_gap), sw_sz, sw_sz)})
	else:
		_fitting_rect = Rect2()

	var hdr_h := 22.0
	_close_rect = Rect2(_panel_rect.end.x - tray_pad - 22.0, py + 8.0, 22.0, hdr_h)

	if _total_pages > 1:
		var nav_w := 20.0
		var mid_w := 36.0
		var nav_x0 := _close_rect.position.x - 8.0 - (nav_w * 2.0 + mid_w + 6.0)
		_prev_rect = Rect2(nav_x0, py + 8.0, nav_w, hdr_h)
		_next_rect = Rect2(nav_x0 + nav_w + 3.0 + mid_w + 3.0, py + 8.0, nav_w, hdr_h)
	else:
		_prev_rect = Rect2()
		_next_rect = Rect2()

	var shelf_y := py + 35.0
	var shelf_h := ph - 35.0 - 44.0
	_shelf_rect = Rect2(px + tray_pad, shelf_y, pw - tray_pad * 2.0, shelf_h)

	_cubby_rects.clear()
	var s0 := _page * per_p
	var cnt := mini(per_p, maxi(0, entries.size() - s0))
	var div_cnt := maxi(1, cnt)
	var actual_cw := floorf((_shelf_rect.size.x - 12.0 - cubby_gap * float(maxi(0, div_cnt - 1))) / float(div_cnt))
	actual_cw = minf(cubby_w, actual_cw)
	var row_w := float(cnt) * actual_cw + float(maxi(0, cnt - 1)) * cubby_gap
	var cx0 := roundf(_shelf_rect.position.x + (_shelf_rect.size.x - row_w) * 0.5)
	var cy := _shelf_rect.position.y + 5.0
	var ch := _shelf_rect.size.y - 10.0
	for k in range(cnt):
		var idx := s0 + k
		_cubby_rects.append({
			"idx": idx,
			"rect": Rect2(cx0 + float(k) * (actual_cw + cubby_gap), cy, actual_cw, ch),
			"entry": entries[idx],
		})

	var is_wearable_tray := department in ["clothes", "accessories"]
	var cta_w := (84.0 if is_tiny else 92.0) if is_wearable_tray else (88.0 if is_tiny else 98.0)
	var cta_h := 28.0
	_cta_rect = Rect2(_panel_rect.end.x - tray_pad - cta_w, _panel_rect.end.y - 8.0 - cta_h, cta_w, cta_h)
	if is_wearable_tray:
		var st_w := 58.0 if is_tiny else 68.0
		_store_cta_rect = Rect2(_cta_rect.position.x - 5.0 - st_w, _cta_rect.position.y, st_w, cta_h)
	else:
		_store_cta_rect = Rect2()
	_layout_dirty = false
	_layout_vp_size = vs


func _is_selected_dye_owned() -> bool:
	var sel := _selected_entry()
	if sel.is_empty() or not bool(sel.get("wearable", false)):
		return false
	var cur_d := int(sel.get("dye", 0))
	return (sel.get("owned_dyes", []) as Array).has(cur_d)


func _can_buy_selected() -> bool:
	var sel := _selected_entry()
	if sel.is_empty():
		return false
	if bool(sel.get("sold", false)) or _is_selected_dye_owned():
		return false
	return wallet_total >= int(sel.get("price", 0))


func _trigger_buy_selected(wear_now: bool = true) -> void:
	var sel := _selected_entry()
	if sel.is_empty() or bool(sel.get("sold", false)) or _is_selected_dye_owned():
		ValleyPocketUiTheme.play_sfx("deny", self)
		return
	if wallet_total < int(sel.get("price", 0)):
		ValleyPocketUiTheme.play_sfx("deny", self)
		return
	var payload := sel.duplicate(true)
	payload["wear_now"] = wear_now
	if _on_buy_cb.is_valid():
		_on_buy_cb.call(payload)
	buy_entry_requested.emit(payload)


func _collect_hit_rects() -> Dictionary:
	var hits: Dictionary = {"close": _close_rect}
	if _prev_rect.has_area() and _page > 0:
		hits["prev"] = _prev_rect
	if _next_rect.has_area() and _page + 1 < _total_pages:
		hits["next"] = _next_rect
	for ci in range(_cubby_rects.size()):
		hits["cubby_%d" % ci] = _cubby_rects[ci]["rect"] as Rect2
	for di in range(_dye_rects.size()):
		hits["sdye_%d" % di] = _dye_rects[di]["rect"] as Rect2
	if _can_buy_selected():
		if _store_cta_rect.has_area():
			hits["store_cta"] = _store_cta_rect
		if _cta_rect.has_area():
			hits["cta"] = _cta_rect
	return hits


func _select_index(idx: int) -> void:
	if entries.is_empty():
		return
	selected_index = clampi(idx, 0, entries.size() - 1)
	_page = selected_index / _per_page()
	_clear_feedback()
	_compute_layout()
	ValleyPocketUiTheme.play_sfx("tab", self)
	_request_visible_thumbs()
	queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if not is_open or not visible:
		return
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		var vp := get_viewport()
		if vp != null:
			var fo := vp.gui_get_focus_owner()
			if fo is LineEdit or fo is TextEdit:
				return
		var kc := (event as InputEventKey).keycode
		if kc == KEY_ESCAPE:
			ValleyPocketUiTheme.play_sfx("close", self)
			close_tray()
			if vp != null:
				vp.set_input_as_handled()
			return
		if kc == KEY_LEFT or kc == KEY_A:
			_select_index(posmod(selected_index - 1, maxi(1, entries.size())))
			if vp != null:
				vp.set_input_as_handled()
			return
		if kc == KEY_RIGHT or kc == KEY_D:
			_select_index(posmod(selected_index + 1, maxi(1, entries.size())))
			if vp != null:
				vp.set_input_as_handled()
			return
		if kc == KEY_ENTER or kc == KEY_KP_ENTER:
			_trigger_buy_selected()
			if vp != null:
				vp.set_input_as_handled()
			return


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	_kstate.update(self, event, _collect_hit_rects())
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			if _page > 0:
				_page -= 1
				selected_index = _page * _per_page()
				_clear_feedback()
				ValleyPocketUiTheme.play_sfx("tab", self)
				_compute_layout()
				_request_visible_thumbs()
				queue_redraw()
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			if _page + 1 < _total_pages:
				_page += 1
				selected_index = _page * _per_page()
				_clear_feedback()
				ValleyPocketUiTheme.play_sfx("tab", self)
				_compute_layout()
				_request_visible_thumbs()
				queue_redraw()
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			ValleyPocketUiTheme.play_sfx("close", self)
			close_tray()
			accept_event()
			return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		var mp := mb.position
		var inside_fit := _fitting_rect.has_area() and _fitting_rect.has_point(mp)
		if _close_rect.has_point(mp) or (not _panel_rect.has_point(mp) and not inside_fit):
			ValleyPocketUiTheme.play_sfx("close", self)
			close_tray()
			accept_event()
			return
		if _prev_rect.has_area() and _prev_rect.has_point(mp):
			if _page > 0:
				_page -= 1
				selected_index = _page * _per_page()
				_clear_feedback()
				ValleyPocketUiTheme.play_sfx("tab", self)
				_compute_layout()
				_request_visible_thumbs()
				queue_redraw()
			accept_event()
			return
		if _next_rect.has_area() and _next_rect.has_point(mp):
			if _page + 1 < _total_pages:
				_page += 1
				selected_index = _page * _per_page()
				_clear_feedback()
				ValleyPocketUiTheme.play_sfx("tab", self)
				_compute_layout()
				_request_visible_thumbs()
				queue_redraw()
			accept_event()
			return
		for ci in range(_cubby_rects.size()):
			var cr := _cubby_rects[ci]["rect"] as Rect2
			if cr.has_point(mp):
				var idx := int(_cubby_rects[ci]["idx"])
				if idx == selected_index and mb.double_click:
					_trigger_buy_selected()
				else:
					selected_index = idx
					_clear_feedback()
					ValleyPocketUiTheme.play_sfx("tab", self)
					_compute_layout()
					_request_visible_thumbs()
					queue_redraw()
				accept_event()
				return
		for di in range(_dye_rects.size()):
			if (_dye_rects[di]["rect"] as Rect2).has_point(mp):
				var nd := int(_dye_rects[di]["dye"])
				var sel := _selected_entry()
				if not sel.is_empty():
					sel["dye"] = nd
					var rc_cb: Variant = sel.get("on_recolor", Callable())
					if rc_cb is Callable and (rc_cb as Callable).is_valid():
						(rc_cb as Callable).call(sel, nd)
				ValleyPocketUiTheme.play_sfx("press", self)
				queue_redraw()
				accept_event()
				return
		if _store_cta_rect.has_area() and _store_cta_rect.has_point(mp):
			_trigger_buy_selected(false)
			accept_event()
			return
		if _cta_rect.has_point(mp):
			_trigger_buy_selected(true)
			accept_event()
			return
		accept_event()


static func _dye_swatch_color(dv: int) -> Color:
	var idx := clampi(dv, 0, Maker.RAMPS.size() - 1)
	var ramp: Array = Maker.RAMPS[idx]
	if ramp.size() >= 3:
		return Color.hex((int(ramp[2]) << 8) | 0xFF)
	return Color("#EAE2CF")


func _draw() -> void:
	if not is_open and not IsleMotionScript.is_closing(self):
		return
	if _layout_dirty or _layout_vp_size != size:
		_compute_layout()
	var f := M.get_body_font()
	if f == null:
		return

	# Optional Compact Floating 3-View Fitting Strip + Dye Swatches for Wearable Cabinets
	if _fitting_rect.has_area():
		M.draw_chassis(self, _fitting_rect, false, M.COL_PANEL)
		var lcd_w := 184.0 if not _dye_rects.is_empty() else (_fitting_rect.size.x - 12.0)
		var flcd := Rect2(_fitting_rect.position.x + 6.0, _fitting_rect.position.y + 6.0, lcd_w, _fitting_rect.size.y - 12.0)
		M.draw_lcd_screen(self, flcd, false, true)
		var sel_e := _selected_entry()
		var sel_v: Array = sel_e.get("views", []) as Array
		var col_w := floorf((flcd.size.x - 4.0) / 3.0)
		for i in range(mini(3, sel_v.size())):
			var cx := flcd.position.x + 2.0 + float(i) * col_w
			if i > 0:
				M.draw_hairline(self, cx, flcd.position.y + 4.0, flcd.size.y - 8.0, true, M.COL_RULE)
			var tex := sel_v[i] as Texture2D
			if tex != null:
				var dims := tex.get_size()
				draw_texture_rect(tex, Rect2(Vector2(roundf(cx + (col_w - dims.x) * 0.5), roundf(flcd.position.y + 2.0)), dims), false)
			if i < POSE_TAGS.size():
				M.draw_text(self, f, Vector2(cx, flcd.end.y - 3.0), POSE_TAGS[i], HORIZONTAL_ALIGNMENT_CENTER, col_w, 12, M.COL_SCREEN_DIM)
		if not _dye_rects.is_empty():
			var cur_d := int(sel_e.get("dye", 0))
			var own_d: Array = sel_e.get("owned_dyes", []) as Array
			for di in range(_dye_rects.size()):
				var dd := _dye_rects[di]
				var dv := int(dd["dye"])
				var dr := dd["rect"] as Rect2
				var dcol := _dye_swatch_color(dv)
				var is_ds := (dv == cur_d)
				var is_dh := _kstate.is_hovered("sdye_%d" % di)
				M._draw_round_box(self, dr, dcol, M.COL_HOT if is_ds else (M.COL_INK_DEEP if is_dh else M.COL_LINE), 2 if is_ds else 1, 5)
				if own_d.has(dv):
					draw_rect(Rect2(dr.end.x - 5.0, dr.position.y + 2.0, 3.0, 3.0), Color("#FFFDF5"), true)

	# Main Lightweight Single-Row Shelf Hardware Chassis
	M.draw_chassis(self, _panel_rect, true, M.COL_PANEL)
	var px := _panel_rect.position.x
	var py := _panel_rect.position.y
	var pad := 10.0

	# Header: Cabinet Icon + Title + Wallet Pill + Mini Pager + Close
	var hdr_ic := "shirt" if department in ["clothes", "accessories"] else "shop"
	var ic_t := M.get_duotone_icon(hdr_ic, 12, false)
	var tx := px + pad
	if ic_t != null:
		draw_texture(ic_t, Vector2(tx, py + 13.0))
		tx += 16.0
	var w_txt := "余 %s G" % IsleWalletScript.format_number(wallet_total)
	var w_pill_w := clampf(M.measure_text_px(w_txt, 12) + 42.0, 86.0, 152.0)
	var right_lim := _prev_rect.position.x - 6.0 if _prev_rect.has_area() else _close_rect.position.x - 8.0
	var w_pill_r := Rect2(right_lim - w_pill_w, py + 9.0, w_pill_w, 20.0)
	var title_max := maxf(36.0, w_pill_r.position.x - tx - 6.0)
	M.draw_text(self, f, Vector2(tx, M.text_baseline_y(py + 8.0, 22.0, 12)), M.fit_text_px(title, title_max, 12), HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, M.COL_INK_DEEP)
	M.draw_badge_pill(self, w_pill_r, "coin", w_txt, Color("#EDF6EE"), Color("#A9D2B2"), M.COL_ACCENT_TEXT)

	if _total_pages > 1:
		M.draw_icon_keycap(self, _prev_rect, "chevron_left", "", "normal" if _page > 0 else "locked", _kstate.is_pressed("prev"), _kstate.is_hovered("prev"))
		var mid_r := Rect2(_prev_rect.end.x + 3.0, py + 9.0, _next_rect.position.x - _prev_rect.end.x - 6.0, 20.0)
		M.draw_lcd_screen(self, mid_r, false, false)
		M.draw_text(self, f, Vector2(mid_r.position.x, M.text_baseline_y(mid_r.position.y, mid_r.size.y, 12)), "%d/%d" % [_page + 1, _total_pages], HORIZONTAL_ALIGNMENT_CENTER, mid_r.size.x, 12, M.COL_SCREEN_INK)
		M.draw_icon_keycap(self, _next_rect, "chevron_right", "", "normal" if _page + 1 < _total_pages else "locked", _kstate.is_pressed("next"), _kstate.is_hovered("next"))
	M.draw_icon_keycap(self, _close_rect, "close", "", "normal", _kstate.is_pressed("close"), _kstate.is_hovered("close"))

	# Single-Row Recessed Shelf LCD
	M.draw_lcd_screen(self, _shelf_rect, false, true)
	for ci in range(_cubby_rects.size()):
		var cd := _cubby_rects[ci]
		var r := cd["rect"] as Rect2
		var idx := int(cd["idx"])
		var en := cd["entry"] as Dictionary
		var iid := String(en.get("id", ""))
		var sold := bool(en.get("sold", false))
		var is_sel := (idx == selected_index)
		var ck := "cubby_%d" % ci
		var tone := "locked" if sold else ("mint" if is_sel else "normal")
		var cf := M.draw_keycap(self, r, tone, _kstate.is_pressed(ck), _kstate.is_hovered(ck))
		if is_sel:
			M.draw_focus_brackets(self, r, 0.0, M.COL_HOT)

		# Thumbnail / Wearable Preview (strict integer scaling, strictly above name & price strip!)
		var thumb_h := maxf(32.0, cf.size.y - 34.0)
		var thumb_r := Rect2(cf.position.x + 2.0, cf.position.y + 1.0, cf.size.x - 4.0, thumb_h)
		var prev_tex: Texture2D = en.get("preview", null) as Texture2D
		if prev_tex != null:
			var pv_sz := prev_tex.get_size()
			var dst_y := roundf(thumb_r.position.y + maxf(0.0, (thumb_r.size.y - pv_sz.y) * 0.5))
			var dst_r := Rect2(roundf(thumb_r.position.x + (thumb_r.size.x - pv_sz.x) * 0.5), dst_y, pv_sz.x, pv_sz.y)
			draw_texture_rect(prev_tex, dst_r, false, Color(0.75, 0.72, 0.68, 0.55) if sold else Color.WHITE)
		else:
			var th: Texture2D = thumb_baker.get_thumb(iid) if (thumb_baker != null and thumb_baker.has_method("get_thumb")) else null
			if th != null:
				M.draw_pixel_thumb(self, th, thumb_r, Color(0.75, 0.72, 0.68, 0.55) if sold else Color.WHITE)
			else:
				_draw_thumb_placeholder(thumb_r)

		# Corner "新到" dot if new today & unsold
		if not sold and String(en.get("badge", "")) == "新到":
			M._draw_round_box(self, Rect2(cf.position.x + 2.0, cf.position.y + 2.0, 14.0, 12.0), M.COL_HOT, M.COL_HOT_SIDE, 1, 3)
			M.draw_text(self, f, Vector2(cf.position.x + 2.0, cf.position.y + 12.0), "新", HORIZONTAL_ALIGNMENT_CENTER, 14.0, 12, Color("#FFFDF5"))

		var nm := db.get_item_name(iid) if db != null else iid
		var nm_budget := cf.size.x - 2.0
		if M.measure_text_px(nm, 12) > nm_budget and db != null and db.items is Dictionary and db.items.has(iid):
			var short_v := String((db.items[iid] as Dictionary).get("short", ""))
			if not short_v.is_empty():
				nm = short_v
		M.draw_text(self, f, Vector2(cf.position.x + 1.0, cf.end.y - 19.0), M.fit_text_px(nm, nm_budget, 12), HORIZONTAL_ALIGNMENT_CENTER, nm_budget, 12, M.COL_SCREEN_DIM if sold else (M.COL_ON_INK if is_sel else M.COL_INK_DEEP))

		# High-Contrast Mini Price Strip right inside each cubby
		var p_box := Rect2(cf.position.x + 2.0, cf.end.y - 16.0, cf.size.x - 4.0, 14.0)
		if sold:
			M._draw_round_box(self, p_box, Color("#D6CFC0"), M.COL_RULE, 1, 3)
			M.draw_text(self, f, Vector2(p_box.position.x, M.text_baseline_y(p_box.position.y, p_box.size.y, 12)), "已售", HORIZONTAL_ALIGNMENT_CENTER, p_box.size.x, 12, M.COL_SCREEN_DIM)
		else:
			var pr_v := int(en.get("price", 0))
			var aff := wallet_total >= pr_v
			M.draw_price_tag(self, p_box, "%sG" % IsleWalletScript.format_number(pr_v), aff, true, false)

	# Bottom Footer: Selected Item Name + High-Contrast Dark Price Readout + Coral Buy Keycap
	var sel := _selected_entry()
	if not sel.is_empty():
		var s_id := String(sel.get("id", ""))
		var s_name := db.get_item_name(s_id) if db != null else s_id
		var s_price := int(sel.get("price", 0))
		var s_sold := bool(sel.get("sold", false))
		var s_owned := _is_selected_dye_owned()
		var s_aff := wallet_total >= s_price
		var can_buy := (not s_sold) and (not s_owned) and s_aff
		var is_wear_t := _store_cta_rect.has_area()

		var foot_y := _cta_rect.position.y
		var foot_h := _cta_rect.size.y
		var left_cta_x := _store_cta_rect.position.x if is_wear_t else _cta_rect.position.x
		var price_s := "%s G" % IsleWalletScript.format_number(s_price)
		var price_w := clampf(M.measure_text_px(price_s, 12) + 30.0, 72.0, 118.0)
		var price_r := Rect2(left_cta_x - price_w - 6.0, foot_y + 3.0, price_w, foot_h - 6.0)
		var nm_w := maxf(36.0, price_r.position.x - (px + pad) - 6.0)
		var has_fb := (not _feedback_text.is_empty()) and Time.get_ticks_msec() <= _feedback_until_ms
		if has_fb:
			var fb_r := Rect2(px + pad, foot_y + 2.0, maxf(72.0, left_cta_x - (px + pad) - 6.0), foot_h - 4.0)
			M.draw_badge_pill(
				self,
				fb_r,
				"check" if _feedback_ok else "alert",
				_feedback_text,
				Color("#EDF6EE") if _feedback_ok else Color("#FCECE8"),
				Color("#A9D2B2") if _feedback_ok else Color("#DDA092"),
				M.COL_ACCENT_TEXT if _feedback_ok else M.COL_DANGER,
				false
			)
		else:
			M.draw_price_tag(self, price_r, price_s, s_aff and not s_sold, true, true)
			var sub_tag := "已售罄" if s_sold else ("已拥有" if s_owned else ("余额不足" if not s_aff else ""))
			var full_lbl := ("%s · %s" % [s_name, sub_tag]) if not sub_tag.is_empty() else s_name
			if M.measure_text_px(full_lbl, 12) > nm_w and db != null and db.items is Dictionary and db.items.has(s_id):
				var s_short := String((db.items[s_id] as Dictionary).get("short", ""))
				if not s_short.is_empty():
					full_lbl = ("%s · %s" % [s_short, sub_tag]) if not sub_tag.is_empty() else s_short
			var lbl_col := M.COL_SCREEN_DIM if (s_sold or s_owned) else (M.COL_DANGER if not s_aff else M.COL_INK_DEEP)
			M.draw_text(self, f, Vector2(px + pad, M.text_baseline_y(foot_y, foot_h, 12)), M.fit_text_px(full_lbl, nm_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, lbl_col)

		if is_wear_t:
			var st_lbl := "入柜" if _store_cta_rect.size.x < 64.0 else "收入衣柜"
			M.draw_icon_keycap(self, _store_cta_rect, "", st_lbl, "normal" if can_buy else "locked", can_buy and _kstate.is_pressed("store_cta"), can_buy and _kstate.is_hovered("store_cta"))
		var cta_lbl := ("已购入" if (has_fb and _feedback_ok) else "已售罄") if s_sold else ("已拥有" if s_owned else ("余额不足" if not s_aff else ("穿上买下" if is_wear_t else "买下")))
		M.draw_icon_keycap(self, _cta_rect, ("shirt" if is_wear_t else "bag") if can_buy else ("check" if (s_sold and has_fb and _feedback_ok) else ""), cta_lbl, "coral" if can_buy else ("mint" if (s_sold and has_fb and _feedback_ok) else "locked"), can_buy and _kstate.is_pressed("cta"), can_buy and _kstate.is_hovered("cta"))
