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
var _tray_mode: String = "shop" # "shop" | "pricing" | "stall"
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

# Phase 5: Commerce Pricing sub-mode ("pricing")
var _pricing_item_id: String = ""
var _pricing_variant: String = ""
var _pricing_display_name: String = ""
var _pricing_mode: String = "consumable" # "consumable" | "sample" | "replica"
var _pricing_price: int = 100
var _pricing_suggested: int = 100
var _pricing_pinned: bool = true
var _pricing_is_listed: bool = false
var _pricing_on_confirm: Callable = Callable()
var _pricing_on_unlist: Callable = Callable()
var _pricing_info_rect: Rect2 = Rect2()
var _pricing_adj_rects: Array[Dictionary] = [] # [{id, label, delta, is_suggest, rect}]
var _pricing_pin_rect: Rect2 = Rect2()
var _pricing_unlist_rect: Rect2 = Rect2()
var _pricing_confirm_rect: Rect2 = Rect2()

# Phase 5: Outdoor Stall Config sub-mode ("stall")
var _stall_pid: String = ""
var _stall_item_id: String = ""
var _stall_name: String = ""
var _stall_design_id: String = ""
var _stall_manager_cid: String = ""
var _stall_designs_ref: Variant = null
var _stall_residents: Array[Dictionary] = [] # [{cid, label}]
var _stall_on_save: Callable = Callable()
var _stall_name_edit: LineEdit = null
var _syncing_stall_edit: bool = false
var _stall_name_rect: Rect2 = Rect2()
var _stall_design_prev_rect: Rect2 = Rect2()
var _stall_design_box_rect: Rect2 = Rect2()
var _stall_design_next_rect: Rect2 = Rect2()
var _stall_mgr_rect: Rect2 = Rect2()
var _stall_clear_rect: Rect2 = Rect2()
var _stall_save_rect: Rect2 = Rect2()
var _stall_design_tex_cache: Dictionary = {}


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
	if _tray_mode == "pricing":
		_request_thumb(_pricing_item_id, _pricing_variant)
		return
	if _tray_mode != "shop":
		return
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


func get_tray_mode() -> String:
	return _tray_mode


func get_active_hit_rects() -> Dictionary:
	_compute_layout()
	return _collect_hit_rects()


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
	_tray_mode = "shop"
	_hide_stall_name_edit()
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


func open_commerce_pricing_tray(ctx: Dictionary) -> void:
	_tray_mode = "pricing"
	_hide_stall_name_edit()
	var bc := String(ctx.get("bound_cid", "clover")).strip_edges().to_lower()
	bound_cid = bc if not bc.is_empty() else "clover"
	bound_control_seq = int(ctx.get("bound_control_seq", -1))
	_pricing_item_id = String(ctx.get("item_id", "")).strip_edges()
	_pricing_variant = String(ctx.get("variant", "")).strip_edges()
	var dnm := String(ctx.get("display_name", "")).strip_edges()
	if dnm.is_empty():
		dnm = db.get_item_name(_pricing_item_id) if (db != null and not _pricing_item_id.is_empty()) else _pricing_item_id
	_pricing_display_name = dnm
	var pm := String(ctx.get("mode", "consumable")).strip_edges().to_lower()
	_pricing_mode = pm if (pm in ["consumable", "sample", "replica"]) else "consumable"
	_pricing_is_listed = bool(ctx.get("is_listed", false))
	_pricing_suggested = clampi(int(ctx.get("suggested_price", ctx.get("price", 100))), 10, 99999)
	_pricing_price = clampi(int(ctx.get("price", _pricing_suggested)), 10, 99999)
	_pricing_pinned = bool(ctx.get("pinned", _pricing_mode == "consumable"))
	title = String(ctx.get("title", "修改标价" if _pricing_is_listed else "商品标价")).strip_edges()
	if title.is_empty():
		title = "修改标价" if _pricing_is_listed else "商品标价"
	var cf_cb: Variant = ctx.get("on_confirm", Callable())
	_pricing_on_confirm = cf_cb as Callable if (cf_cb is Callable) else Callable()
	var ul_cb: Variant = ctx.get("on_unlist", Callable())
	_pricing_on_unlist = ul_cb as Callable if (ul_cb is Callable) else Callable()
	_feedback_text = ""
	_feedback_ok = true
	_feedback_until_ms = 0
	_kstate.reset(self)
	var vs := size
	if vs.x < 64.0:
		vs = Vector2(660.0, 414.0)
	var anc_v: Variant = ctx.get("anchor_ui", Vector2.ZERO)
	var anc := anc_v as Vector2 if (anc_v is Vector2) else Vector2.ZERO
	_anchor_ui = anc if (anc.x > 1.0 or anc.y > 1.0) else Vector2(vs.x * 0.5, vs.y * 0.52)
	is_open = true
	visible = true
	_layout_dirty = true
	_compute_layout()
	IsleMotionScript.animate_anchored_open(self, _panel_rect.get_center().y >= _anchor_ui.y, IsleMotionScript.MODAL_COMPACT_OPEN_DUR_S)
	ValleyPocketUiTheme.play_sfx("open", self)
	_request_visible_thumbs()
	queue_redraw()


func open_stall_config_tray(ctx: Dictionary) -> void:
	_tray_mode = "stall"
	var bc := String(ctx.get("bound_cid", "clover")).strip_edges().to_lower()
	bound_cid = bc if not bc.is_empty() else "clover"
	bound_control_seq = int(ctx.get("bound_control_seq", -1))
	_stall_pid = String(ctx.get("pid", "")).strip_edges()
	_stall_item_id = String(ctx.get("item_id", "")).strip_edges()
	_stall_name = String(ctx.get("name", "")).strip_edges().left(16)
	_stall_design_id = String(ctx.get("sign_design_id", "")).strip_edges()
	_stall_manager_cid = String(ctx.get("manager_cid", "")).strip_edges().to_lower()
	_stall_designs_ref = ctx.get("designs", null)
	_stall_residents.clear()
	var res_v: Variant = ctx.get("residents", [])
	if res_v is Array:
		for rv in (res_v as Array):
			if rv is Dictionary:
				_stall_residents.append({
					"cid": String((rv as Dictionary).get("cid", "")).strip_edges().to_lower(),
					"label": String((rv as Dictionary).get("label", "无")).strip_edges(),
				})
	if _stall_residents.is_empty():
		_stall_residents.append({"cid": "", "label": "无"})
	var sv_cb: Variant = ctx.get("on_save", Callable())
	_stall_on_save = sv_cb as Callable if (sv_cb is Callable) else Callable()
	title = String(ctx.get("title", "摊位挂牌")).strip_edges()
	if title.is_empty():
		title = "摊位挂牌"
	_feedback_text = ""
	_feedback_ok = true
	_feedback_until_ms = 0
	_kstate.reset(self)
	var vs := size
	if vs.x < 64.0:
		vs = Vector2(660.0, 414.0)
	var anc_v: Variant = ctx.get("anchor_ui", Vector2.ZERO)
	var anc := anc_v as Vector2 if (anc_v is Vector2) else Vector2.ZERO
	_anchor_ui = anc if (anc.x > 1.0 or anc.y > 1.0) else Vector2(vs.x * 0.5, vs.y * 0.52)
	is_open = true
	visible = true
	_layout_dirty = true
	_compute_layout()
	_sync_stall_name_edit()
	IsleMotionScript.animate_anchored_open(self, _panel_rect.get_center().y >= _anchor_ui.y, IsleMotionScript.MODAL_COMPACT_OPEN_DUR_S)
	ValleyPocketUiTheme.play_sfx("open", self)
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
	_hide_stall_name_edit()
	if not is_open:
		return
	is_open = false
	_kstate.reset(self)
	IsleMotionScript.animate_modal_close(self, func() -> void:
		if not is_open:
			_hide_stall_name_edit()
			_cubby_rects.clear()
			_dye_rects.clear()
			_pricing_adj_rects.clear()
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
	if _tray_mode == "pricing":
		_compute_pricing_layout(vs)
		return
	if _tray_mode == "stall":
		_compute_stall_layout(vs)
		return
	_hide_stall_name_edit()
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
	if _tray_mode == "pricing":
		var phits: Dictionary = {"close": _close_rect, "pricing_confirm": _pricing_confirm_rect}
		for ad in _pricing_adj_rects:
			phits[String(ad["id"])] = ad["rect"] as Rect2
		if _pricing_pin_rect.has_area():
			phits["pricing_pin"] = _pricing_pin_rect
		if _pricing_unlist_rect.has_area():
			phits["pricing_unlist"] = _pricing_unlist_rect
		return phits
	if _tray_mode == "stall":
		var shits: Dictionary = {
			"close": _close_rect,
			"stall_design_prev": _stall_design_prev_rect,
			"stall_design_next": _stall_design_next_rect,
			"stall_mgr": _stall_mgr_rect,
			"stall_clear": _stall_clear_rect,
			"stall_save": _stall_save_rect,
		}
		return shits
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
		var kc := (event as InputEventKey).keycode
		var vp := get_viewport()
		if _stall_name_edit != null and _stall_name_edit.visible and _stall_name_edit.has_focus():
			if kc == KEY_ESCAPE:
				_stall_name_edit.release_focus()
				if vp != null:
					vp.set_input_as_handled()
			return
		if vp != null:
			var fo := vp.gui_get_focus_owner()
			if fo is LineEdit or fo is TextEdit:
				return
		if kc == KEY_ESCAPE:
			ValleyPocketUiTheme.play_sfx("close", self)
			close_tray()
			if vp != null:
				vp.set_input_as_handled()
			return
		if _tray_mode == "pricing":
			if kc == KEY_ENTER or kc == KEY_KP_ENTER:
				_confirm_pricing()
				if vp != null:
					vp.set_input_as_handled()
				return
			return
		if _tray_mode == "stall":
			if kc == KEY_ENTER or kc == KEY_KP_ENTER:
				_save_stall_config()
				if vp != null:
					vp.set_input_as_handled()
				return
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


var _shelf_swipe := -1
var _swipe_start := Vector2.ZERO


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	_kstate.update(self, event, _collect_hit_rects())
	if OS.has_feature("android") and event is InputEventScreenTouch:
		if event.pressed and _shelf_rect.has_point(event.position):
			_shelf_swipe = event.index
			_swipe_start = event.position
		elif not event.pressed and event.index == _shelf_swipe:
			_shelf_swipe = -1
			var swipe: Vector2 = event.position - _swipe_start
			if not event.canceled and absf(swipe.x) >= 36.0 and absf(swipe.x) > absf(swipe.y):
				var page := _page + (1 if swipe.x < 0 else -1)
				if page >= 0 and page < _total_pages:
					_select_index(page * _per_page())
				accept_event()
		return
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		if _tray_mode == "pricing":
			_handle_pricing_mouse(mb)
			return
		if _tray_mode == "stall":
			_handle_stall_mouse(mb)
			return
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
				if idx == selected_index and mb.double_click and not OS.has_feature("android"):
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
	if _tray_mode == "pricing":
		_draw_pricing_mode(f)
		return
	if _tray_mode == "stall":
		_draw_stall_mode(f)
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


# =============================================================================
# Phase 5: Commerce Pricing Mode ("pricing")
# =============================================================================
static func _pricing_mode_label(mode: String) -> String:
	match mode:
		"sample":
			return "样品售库存"
		"replica":
			return "复制品"
		_:
			return "实物售出"


func _compute_pricing_layout(vs: Vector2) -> void:
	_hide_stall_name_edit()
	_fitting_rect = Rect2()
	_prev_rect = Rect2()
	_next_rect = Rect2()
	_cubby_rects.clear()
	_dye_rects.clear()
	_store_cta_rect = Rect2()
	_cta_rect = Rect2()

	var pad := 10.0
	var pw := clampf(minf(396.0, vs.x - 16.0), 316.0, 396.0)
	var ph := 166.0
	var px := roundf(clampf(_anchor_ui.x - pw * 0.5, 8.0, maxf(8.0, vs.x - pw - 8.0)))
	var py := roundf(clampf(_anchor_ui.y - ph * 0.5, 8.0, maxf(8.0, vs.y - ph - 8.0)))
	_panel_rect = Rect2(px, py, pw, ph)
	var ix := px + pad
	var iw := pw - pad * 2.0

	_close_rect = Rect2(_panel_rect.end.x - pad - 22.0, py + 8.0, 22.0, 22.0)
	_pricing_info_rect = Rect2(ix, py + 36.0, iw, 50.0)

	_pricing_adj_rects.clear()
	var adj_specs: Array[Dictionary] = [
		{"id": "adj_m100", "label": "-100", "delta": -100, "is_suggest": false},
		{"id": "adj_m10", "label": "-10", "delta": -10, "is_suggest": false},
		{"id": "adj_sug", "label": "建议价", "delta": 0, "is_suggest": true},
		{"id": "adj_p10", "label": "+10", "delta": 10, "is_suggest": false},
		{"id": "adj_p100", "label": "+100", "delta": 100, "is_suggest": false},
	]
	var gap := 4.0
	var n_adj := adj_specs.size()
	var adj_w := floorf((iw - gap * float(n_adj - 1)) / float(n_adj))
	var adj_row_w := adj_w * float(n_adj) + gap * float(n_adj - 1)
	var adj_x0 := roundf(ix + (iw - adj_row_w) * 0.5)
	var adj_y := py + 93.0
	for i in range(n_adj):
		var sp := adj_specs[i]
		_pricing_adj_rects.append({
			"id": sp["id"],
			"label": sp["label"],
			"delta": sp["delta"],
			"is_suggest": sp["is_suggest"],
			"rect": Rect2(adj_x0 + float(i) * (adj_w + gap), adj_y, adj_w, 24.0),
		})

	var foot_y := _panel_rect.end.y - 10.0 - 28.0
	var left_x := ix
	if _pricing_mode == "consumable":
		_pricing_pin_rect = Rect2(left_x, foot_y, 78.0, 28.0)
		left_x = _pricing_pin_rect.end.x + 6.0
	else:
		_pricing_pin_rect = Rect2()
	if _pricing_is_listed:
		_pricing_unlist_rect = Rect2(left_x, foot_y, 56.0, 28.0)
	else:
		_pricing_unlist_rect = Rect2()
	_pricing_confirm_rect = Rect2(_panel_rect.end.x - pad - 92.0, foot_y, 92.0, 28.0)
	_layout_dirty = false
	_layout_vp_size = vs


func _confirm_pricing() -> void:
	var payload := {
		"item_id": _pricing_item_id,
		"price": clampi(_pricing_price, 10, 99999),
		"pinned": _pricing_pinned if _pricing_mode == "consumable" else false,
		"mode": _pricing_mode,
	}
	if _pricing_on_confirm.is_valid():
		_pricing_on_confirm.call(payload)
	close_tray()


func _unlist_pricing() -> void:
	if _pricing_on_unlist.is_valid():
		_pricing_on_unlist.call()
	close_tray()


func _handle_pricing_mouse(mb: InputEventMouseButton) -> void:
	if mb.button_index == MOUSE_BUTTON_RIGHT:
		ValleyPocketUiTheme.play_sfx("close", self)
		close_tray()
		accept_event()
		return
	if mb.button_index != MOUSE_BUTTON_LEFT:
		return
	var mp := mb.position
	if _close_rect.has_point(mp) or not _panel_rect.has_point(mp):
		ValleyPocketUiTheme.play_sfx("close", self)
		close_tray()
		accept_event()
		return
	for ad in _pricing_adj_rects:
		if (ad["rect"] as Rect2).has_point(mp):
			if bool(ad.get("is_suggest", false)):
				_pricing_price = clampi(_pricing_suggested, 10, 99999)
			else:
				_pricing_price = clampi(_pricing_price + int(ad.get("delta", 0)), 10, 99999)
			ValleyPocketUiTheme.play_sfx("press", self)
			queue_redraw()
			accept_event()
			return
	if _pricing_pin_rect.has_area() and _pricing_pin_rect.has_point(mp):
		_pricing_pinned = not _pricing_pinned
		ValleyPocketUiTheme.play_sfx("tab", self)
		queue_redraw()
		accept_event()
		return
	if _pricing_unlist_rect.has_area() and _pricing_unlist_rect.has_point(mp):
		ValleyPocketUiTheme.play_sfx("tab", self)
		_unlist_pricing()
		accept_event()
		return
	if _pricing_confirm_rect.has_area() and _pricing_confirm_rect.has_point(mp):
		ValleyPocketUiTheme.play_sfx("confirm", self)
		_confirm_pricing()
		accept_event()
		return
	accept_event()


func _draw_pricing_mode(f: Font) -> void:
	M.draw_chassis(self, _panel_rect, true, M.COL_PANEL)
	var px := _panel_rect.position.x
	var py := _panel_rect.position.y
	var pad := 10.0

	var ic_t := M.get_duotone_icon("coin", 12, false)
	var tx := px + pad
	if ic_t != null:
		draw_texture(ic_t, Vector2(tx, py + 13.0))
		tx += 16.0
	var mode_lbl := _pricing_mode_label(_pricing_mode)
	var mode_w := clampf(M.measure_text_px(mode_lbl, 12) + 18.0, 52.0, 92.0)
	var mode_r := Rect2(_close_rect.position.x - 6.0 - mode_w, py + 9.0, mode_w, 20.0)
	var title_max := maxf(48.0, mode_r.position.x - tx - 6.0)
	M.draw_text(self, f, Vector2(tx, M.text_baseline_y(py + 8.0, 22.0, 12)), M.fit_text_px(title, title_max, 12), HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, M.COL_INK_DEEP)
	M._draw_round_box(self, mode_r, Color("#EDF6EE"), Color("#A9D2B2"), 1, 5)
	M.draw_text(self, f, Vector2(mode_r.position.x, M.text_baseline_y(mode_r.position.y, mode_r.size.y, 12)), mode_lbl, HORIZONTAL_ALIGNMENT_CENTER, mode_r.size.x, 12, M.COL_ACCENT_TEXT)
	M.draw_icon_keycap(self, _close_rect, "close", "", "normal", _kstate.is_pressed("close"), _kstate.is_hovered("close"))

	M.draw_lcd_screen(self, _pricing_info_rect, false, true)
	var thumb_r := Rect2(_pricing_info_rect.position.x + 5.0, _pricing_info_rect.position.y + 4.0, 42.0, 42.0)
	var th: Texture2D = null
	if thumb_baker != null and thumb_baker.has_method("get_thumb") and not _pricing_item_id.is_empty():
		th = thumb_baker.get_thumb(_pricing_item_id, _pricing_variant)
	if th != null:
		M.draw_pixel_thumb(self, th, thumb_r, Color.WHITE)
	else:
		_draw_thumb_placeholder(thumb_r)

	var p_str := "%s G" % IsleWalletScript.format_number(_pricing_price)
	var p_w := clampf(M.measure_text_px(p_str, 12) + 32.0, 76.0, 114.0)
	var p_r := Rect2(_pricing_info_rect.end.x - p_w - 6.0, _pricing_info_rect.position.y + 13.0, p_w, 24.0)
	M.draw_price_tag(self, p_r, p_str, true, false, true)

	var nm_x := thumb_r.end.x + 8.0
	var nm_w := maxf(48.0, p_r.position.x - nm_x - 6.0)
	var disp_nm := _pricing_display_name if not _pricing_display_name.is_empty() else _pricing_item_id
	M.draw_text(self, f, Vector2(nm_x, M.text_baseline_y(_pricing_info_rect.position.y + 5.0, 18.0, 12)), M.fit_text_px(disp_nm, nm_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, M.COL_INK_DEEP)
	var st_lbl := "已上架" if _pricing_is_listed else "未上架"
	M.draw_text(self, f, Vector2(nm_x, M.text_baseline_y(_pricing_info_rect.position.y + 26.0, 18.0, 12)), st_lbl, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, M.COL_ACCENT_TEXT if _pricing_is_listed else M.COL_SCREEN_DIM)

	for ad in _pricing_adj_rects:
		var aid := String(ad["id"])
		var ar := ad["rect"] as Rect2
		var atone := "mint" if bool(ad.get("is_suggest", false)) else "normal"
		M.draw_icon_keycap(self, ar, "", String(ad["label"]), atone, _kstate.is_pressed(aid), _kstate.is_hovered(aid))

	if _pricing_pin_rect.has_area():
		var pin_lbl := "留位:开" if _pricing_pinned else "留位:关"
		M.draw_icon_keycap(self, _pricing_pin_rect, "", pin_lbl, "mint" if _pricing_pinned else "normal", _kstate.is_pressed("pricing_pin"), _kstate.is_hovered("pricing_pin"))
	if _pricing_unlist_rect.has_area():
		M.draw_icon_keycap(self, _pricing_unlist_rect, "", "下架", "normal", _kstate.is_pressed("pricing_unlist"), _kstate.is_hovered("pricing_unlist"))
	var cf_lbl := "改价" if _pricing_is_listed else "上架"
	M.draw_icon_keycap(self, _pricing_confirm_rect, "check", cf_lbl, "coral", _kstate.is_pressed("pricing_confirm"), _kstate.is_hovered("pricing_confirm"))


# =============================================================================
# Phase 5: Outdoor Stall Signboard Config Mode ("stall")
# =============================================================================
func _ensure_stall_name_edit() -> void:
	if _stall_name_edit != null:
		return
	_stall_name_edit = LineEdit.new()
	_stall_name_edit.name = "StallNameEdit"
	_stall_name_edit.max_length = 16
	_stall_name_edit.placeholder_text = "露天小摊"
	_stall_name_edit.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_stall_name_edit.context_menu_enabled = false
	_stall_name_edit.visible = false
	var f := M.get_body_font()
	if f != null:
		_stall_name_edit.add_theme_font_override("font", f)
	_stall_name_edit.add_theme_font_size_override("font_size", 12)
	_stall_name_edit.add_theme_color_override("font_color", M.COL_INK_DEEP)
	_stall_name_edit.add_theme_color_override("font_placeholder_color", M.COL_SCREEN_DIM)
	_stall_name_edit.add_theme_color_override("caret_color", M.COL_HOT)
	_stall_name_edit.add_theme_stylebox_override("normal", M.make_pixel_input_style(false, Color("#FAF6EB"), 5, 2))
	_stall_name_edit.add_theme_stylebox_override("focus", M.make_pixel_input_style(true, Color("#FFFDF6"), 5, 2))
	M.apply_read_only_input_style(_stall_name_edit, 5, 2)
	_stall_name_edit.text_changed.connect(func(new_t: String) -> void:
		if _syncing_stall_edit:
			return
		_stall_name = new_t.left(16)
		queue_redraw()
	)
	add_child(_stall_name_edit)


func _hide_stall_name_edit() -> void:
	if _stall_name_edit != null:
		_stall_name_edit.visible = false
		if _stall_name_edit.has_focus():
			_stall_name_edit.release_focus()


func _sync_stall_name_edit() -> void:
	var show_le := is_open and visible and _tray_mode == "stall" and _stall_name_rect.has_area()
	if show_le:
		_ensure_stall_name_edit()
		_stall_name_edit.visible = true
		_stall_name_edit.position = _stall_name_rect.position
		_stall_name_edit.size = _stall_name_rect.size
		if _stall_name_edit.text != _stall_name and not _stall_name_edit.has_focus():
			_syncing_stall_edit = true
			_stall_name_edit.text = _stall_name
			_syncing_stall_edit = false
	else:
		_hide_stall_name_edit()


func _list_stall_design_ids() -> Array[String]:
	var out: Array[String] = [""]
	if _stall_designs_ref != null and _stall_designs_ref.get("slots") is Array:
		for sv in (_stall_designs_ref.get("slots") as Array):
			if sv is Dictionary:
				var sid := String((sv as Dictionary).get("id", "")).strip_edges()
				if not sid.is_empty() and not out.has(sid):
					out.append(sid)
	return out


func _get_stall_design_label() -> String:
	var clean_id := _stall_design_id.strip_edges()
	if clean_id.is_empty():
		return "无图案"
	if _stall_designs_ref != null and _stall_designs_ref.has_method("get_slot_by_id"):
		var sl: Dictionary = _stall_designs_ref.call("get_slot_by_id", clean_id) as Dictionary
		if not sl.is_empty():
			var nm := String(sl.get("name", "")).strip_edges()
			if not nm.is_empty():
				return nm
	return clean_id


func _resolve_stall_design_texture(design_id: String) -> ImageTexture:
	var clean_id := design_id.strip_edges()
	if clean_id.is_empty() or _stall_designs_ref == null:
		return null
	var rev := 1
	var px_h := 0
	if _stall_designs_ref.has_method("get_slot_by_id"):
		var sl: Dictionary = _stall_designs_ref.call("get_slot_by_id", clean_id) as Dictionary
		if sl.is_empty():
			return null
		rev = int(sl.get("rev", 1))
		px_h = String(sl.get("px", "")).hash()
	var ckey := "%s|%d|%d" % [clean_id, rev, px_h]
	if _stall_design_tex_cache.has(ckey):
		return _stall_design_tex_cache[ckey] as ImageTexture
	if not _stall_designs_ref.has_method("build_texture_image"):
		return null
	var img_v: Variant = _stall_designs_ref.call("build_texture_image", clean_id)
	if not (img_v is Image):
		return null
	var img := (img_v as Image).duplicate() as Image
	if img.is_empty():
		return null
	# Lift any opaque pure-black pixels to warm ink so M1 pure-black floor holds.
	var lift_c := Color("#18141C")
	for yy in range(img.get_height()):
		for xx in range(img.get_width()):
			var c := img.get_pixel(xx, yy)
			if c.a8 > 0 and c.r8 == 0 and c.g8 == 0 and c.b8 == 0:
				img.set_pixel(xx, yy, Color(lift_c.r, lift_c.g, lift_c.b, c.a))
	var tex := ImageTexture.create_from_image(img)
	_stall_design_tex_cache[ckey] = tex
	return tex


func _get_stall_manager_label() -> String:
	for r in _stall_residents:
		if String(r.get("cid", "")) == _stall_manager_cid:
			var lb := String(r.get("label", "")).strip_edges()
			return lb if not lb.is_empty() else "无"
	return "无"


func _compute_stall_layout(vs: Vector2) -> void:
	_fitting_rect = Rect2()
	_prev_rect = Rect2()
	_next_rect = Rect2()
	_cubby_rects.clear()
	_dye_rects.clear()
	_pricing_adj_rects.clear()
	_store_cta_rect = Rect2()
	_cta_rect = Rect2()

	var pad := 10.0
	var pw := clampf(minf(396.0, vs.x - 16.0), 316.0, 396.0)
	var ph := 174.0
	var px := roundf(clampf(_anchor_ui.x - pw * 0.5, 8.0, maxf(8.0, vs.x - pw - 8.0)))
	var py := roundf(clampf(_anchor_ui.y - ph * 0.5, 8.0, maxf(8.0, vs.y - ph - 8.0)))
	_panel_rect = Rect2(px, py, pw, ph)
	var ix := px + pad
	var iw := pw - pad * 2.0

	_close_rect = Rect2(_panel_rect.end.x - pad - 22.0, py + 8.0, 22.0, 22.0)
	_stall_name_rect = Rect2(ix + 38.0, py + 36.0, iw - 38.0, 24.0)

	var d_y := py + 66.0
	_stall_design_prev_rect = Rect2(ix + 38.0, d_y + 2.0, 24.0, 24.0)
	_stall_design_next_rect = Rect2(ix + iw - 24.0, d_y + 2.0, 24.0, 24.0)
	_stall_design_box_rect = Rect2(_stall_design_prev_rect.end.x + 4.0, d_y, maxf(64.0, _stall_design_next_rect.position.x - _stall_design_prev_rect.end.x - 8.0), 28.0)

	_stall_mgr_rect = Rect2(ix, py + 100.0, iw, 26.0)

	var foot_y := _panel_rect.end.y - 10.0 - 28.0
	_stall_clear_rect = Rect2(ix, foot_y, 64.0, 28.0)
	_stall_save_rect = Rect2(_panel_rect.end.x - pad - 104.0, foot_y, 104.0, 28.0)
	_layout_dirty = false
	_layout_vp_size = vs
	_sync_stall_name_edit()


func _save_stall_config() -> void:
	if _stall_name_edit != null and _stall_name_edit.visible:
		_stall_name = _stall_name_edit.text.strip_edges().left(16)
	var payload := {
		"pid": _stall_pid,
		"name": _stall_name.strip_edges().left(16),
		"sign_design_id": _stall_design_id.strip_edges(),
		"manager_cid": _stall_manager_cid.strip_edges().to_lower(),
	}
	if _stall_on_save.is_valid():
		_stall_on_save.call(payload)
	close_tray()


func _handle_stall_mouse(mb: InputEventMouseButton) -> void:
	if mb.button_index == MOUSE_BUTTON_RIGHT:
		ValleyPocketUiTheme.play_sfx("close", self)
		close_tray()
		accept_event()
		return
	if mb.button_index != MOUSE_BUTTON_LEFT:
		return
	var mp := mb.position
	if _stall_name_edit != null and _stall_name_edit.visible and _stall_name_edit.has_focus() and not _stall_name_rect.has_point(mp):
		_stall_name_edit.release_focus()
	if _close_rect.has_point(mp) or not _panel_rect.has_point(mp):
		ValleyPocketUiTheme.play_sfx("close", self)
		close_tray()
		accept_event()
		return
	if _stall_design_prev_rect.has_point(mp) or _stall_design_next_rect.has_point(mp):
		var dids := _list_stall_design_ids()
		var idx := dids.find(_stall_design_id)
		if idx < 0:
			idx = 0
		var step := -1 if _stall_design_prev_rect.has_point(mp) else 1
		_stall_design_id = dids[posmod(idx + step, dids.size())]
		ValleyPocketUiTheme.play_sfx("press", self)
		queue_redraw()
		accept_event()
		return
	if _stall_mgr_rect.has_point(mp):
		var cur_i := 0
		for i in range(_stall_residents.size()):
			if String(_stall_residents[i].get("cid", "")) == _stall_manager_cid:
				cur_i = i
				break
		_stall_manager_cid = String(_stall_residents[posmod(cur_i + 1, _stall_residents.size())].get("cid", ""))
		ValleyPocketUiTheme.play_sfx("press", self)
		queue_redraw()
		accept_event()
		return
	if _stall_clear_rect.has_point(mp):
		_stall_name = ""
		_stall_design_id = ""
		_stall_manager_cid = ""
		if _stall_name_edit != null:
			_syncing_stall_edit = true
			_stall_name_edit.text = ""
			_syncing_stall_edit = false
		ValleyPocketUiTheme.play_sfx("tab", self)
		queue_redraw()
		accept_event()
		return
	if _stall_save_rect.has_point(mp):
		ValleyPocketUiTheme.play_sfx("confirm", self)
		_save_stall_config()
		accept_event()
		return
	accept_event()


func _draw_stall_mode(f: Font) -> void:
	M.draw_chassis(self, _panel_rect, true, M.COL_PANEL)
	var px := _panel_rect.position.x
	var py := _panel_rect.position.y
	var pad := 10.0
	var ix := px + pad

	var ic_t := M.get_duotone_icon("shop", 12, false)
	var tx := ix
	if ic_t != null:
		draw_texture(ic_t, Vector2(tx, py + 13.0))
		tx += 16.0
	var title_max := maxf(48.0, _close_rect.position.x - tx - 6.0)
	M.draw_text(self, f, Vector2(tx, M.text_baseline_y(py + 8.0, 22.0, 12)), M.fit_text_px(title, title_max, 12), HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, M.COL_INK_DEEP)
	M.draw_icon_keycap(self, _close_rect, "close", "", "normal", _kstate.is_pressed("close"), _kstate.is_hovered("close"))

	M.draw_text(self, f, Vector2(ix, M.text_baseline_y(_stall_name_rect.position.y, _stall_name_rect.size.y, 12)), "摊名", HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, M.COL_INK_DEEP)
	M.draw_text(self, f, Vector2(ix, M.text_baseline_y(_stall_design_box_rect.position.y, _stall_design_box_rect.size.y, 12)), "图案", HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, M.COL_INK_DEEP)

	var has_designs := _list_stall_design_ids().size() > 1
	M.draw_icon_keycap(self, _stall_design_prev_rect, "chevron_left", "", "normal" if has_designs else "locked", has_designs and _kstate.is_pressed("stall_design_prev"), has_designs and _kstate.is_hovered("stall_design_prev"))
	M.draw_lcd_screen(self, _stall_design_box_rect, false, true)
	var sw_r := Rect2(_stall_design_box_rect.position.x + 5.0, _stall_design_box_rect.position.y + 4.0, 20.0, 20.0)
	var d_tex := _resolve_stall_design_texture(_stall_design_id)
	if d_tex != null:
		M._draw_round_box(self, sw_r.grow(1.0), Color("#FAF6EB"), M.COL_LINE, 1, 3)
		draw_texture_rect(d_tex, sw_r, false)
	else:
		M._draw_round_box(self, sw_r, Color("#EAE3D3"), Color("#D3CEC0"), 1, 3)
	var dn_x := sw_r.end.x + 7.0
	var dn_w := maxf(32.0, _stall_design_box_rect.end.x - dn_x - 6.0)
	var d_lbl := _get_stall_design_label()
	M.draw_text(self, f, Vector2(dn_x, M.text_baseline_y(_stall_design_box_rect.position.y, _stall_design_box_rect.size.y, 12)), M.fit_text_px(d_lbl, dn_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, M.COL_INK_DEEP if not _stall_design_id.is_empty() else M.COL_SCREEN_DIM)
	M.draw_icon_keycap(self, _stall_design_next_rect, "chevron_right", "", "normal" if has_designs else "locked", has_designs and _kstate.is_pressed("stall_design_next"), has_designs and _kstate.is_hovered("stall_design_next"))

	var mgr_lbl := "主理人：%s" % _get_stall_manager_label()
	var mgr_tone := "mint" if not _stall_manager_cid.is_empty() else "normal"
	M.draw_icon_keycap(self, _stall_mgr_rect, "users", mgr_lbl, mgr_tone, _kstate.is_pressed("stall_mgr"), _kstate.is_hovered("stall_mgr"))

	M.draw_icon_keycap(self, _stall_clear_rect, "", "清空", "normal", _kstate.is_pressed("stall_clear"), _kstate.is_hovered("stall_clear"))
	M.draw_icon_keycap(self, _stall_save_rect, "check", "保存摊位", "coral", _kstate.is_pressed("stall_save"), _kstate.is_hovered("stall_save"))
