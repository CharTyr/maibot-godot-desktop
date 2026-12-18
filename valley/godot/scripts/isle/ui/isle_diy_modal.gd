extends Control
class_name IsleDiyModal
## Cozy Rounded MaiBot Millennium DIY Workbench, Recipe Book & Customization Studio UI.
## - Tabs: [全部][工具][家具][小物][栅栏] + 6th Tab [改造配色] (at workbench!)
## - Clean hardware pagination bar (zero cramped 16px scrollbar touching cards!), M.fit_text_px everywhere
## - Customization Tab: customizable pocket items w/ real variant 3D thumb + dual-tone palette swatch keycaps
##   + standard tool full-durability reset badge + kit counter + single Coral [开始刷漆改造] CTA!
## Zero overflow at 1320x828 and 540x360.

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleDiyScript = preload("res://scripts/isle/activities/isle_diy.gd")
const IsleCustomizationScript = preload("res://scripts/isle/activities/isle_customization.gd")

signal craft_requested(recipe_id: String, batch_qty: int)
signal customize_requested(pocket_slot: int, variant_id: String)
signal closed()

const CAT_TABS: Array[Dictionary] = [
	{"id": "all", "label": "全部", "icon": "folder"},
	{"id": "tools", "label": "工具", "icon": "hammer"},
	{"id": "housewares", "label": "家具", "icon": "sofa"},
	{"id": "misc", "label": "小物", "icon": "cup"},
	{"id": "fences", "label": "栅栏", "icon": "fence_yard"},
	{"id": "cooking", "label": "料理", "icon": "cooking_pot"},
	{"id": "customize", "label": "改色", "icon": "roller"},
]

var db: IsleContentDBScript
var pockets: IslePocketsScript
var diy: IsleDiyScript
var catalog: ValleyCatalog = null
var thumb_baker: Variant = null

var is_open: bool = false
var at_workbench: bool = true
var station_mode: String = "workbench" # "workbench" | "stove" | "book"
var _cat_filter: String = "all"
var _only_craftable: bool = false
var _selected_recipe_id: String = ""
var _selected_cust_slot: int = -1
var _selected_variant_id: String = ""
var _batch_qty: int = 1
var _page: int = 0
var _craft_anim_t: float = -1.0
var _pending_mode: String = "craft" # "craft" | "customize"
var _pending_craft_id: String = ""
var _pending_craft_qty: int = 1
var _pending_cust_slot: int = -1
var _pending_cust_variant: String = ""

var _panel_rect: Rect2 = Rect2()
var _close_rect: Rect2 = Rect2()
var _filter_rect: Rect2 = Rect2()
var _tab_rects: Array[Rect2] = []
var _card_rects: Array[Dictionary] = []
var _batch_rects: Array[Rect2] = []
var _swatch_rects: Array[Dictionary] = []
var _craft_btn_rect: Rect2 = Rect2()
var _pag_rects: Dictionary = {}
var _is_compact: bool = false
var _kstate: M.KeycapState = M.KeycapState.new()


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)


func setup(p_db: IsleContentDBScript, p_pockets: IslePocketsScript, p_diy: IsleDiyScript, p_baker: Variant = null, p_catalog: ValleyCatalog = null) -> void:
	db = p_db
	pockets = p_pockets
	diy = p_diy
	thumb_baker = p_baker
	catalog = p_catalog


func open_modal(p_at_workbench: bool = true, initial_tab: String = "", p_station_mode: String = "") -> void:
	at_workbench = p_at_workbench
	if not p_station_mode.is_empty():
		station_mode = p_station_mode
	else:
		station_mode = "workbench" if p_at_workbench else "book"
	if not initial_tab.is_empty():
		_cat_filter = initial_tab
	elif station_mode == "stove":
		_cat_filter = "cooking"
	elif not at_workbench and _cat_filter == "customize":
		_cat_filter = "all"
	is_open = true
	visible = true
	_batch_qty = 1
	_page = 0
	_craft_anim_t = -1.0
	_kstate.reset(self)
	_ensure_valid_selection()
	_compute_layout()
	ValleyPocketUiTheme.play_sfx("open", self)
	queue_redraw()


func close_modal() -> void:
	if not is_open:
		return
	is_open = false
	_craft_anim_t = -1.0
	_kstate.reset(self)
	IsleMotionScript.animate_modal_close(self, func() -> void:
		closed.emit()
	)


func refresh() -> void:
	if is_open:
		_ensure_valid_selection()
		queue_redraw()


func get_panel_rect() -> Rect2:
	_compute_layout()
	return _panel_rect


func _process(delta: float) -> void:
	if not is_open or _craft_anim_t < 0.0:
		return
	_craft_anim_t += delta
	queue_redraw()
	if _craft_anim_t >= 0.55:
		_craft_anim_t = -1.0
		if _pending_mode == "customize":
			var cs := _pending_cust_slot
			var cv := _pending_cust_variant
			_pending_cust_slot = -1
			_pending_cust_variant = ""
			customize_requested.emit(cs, cv)
		else:
			var rid := _pending_craft_id
			var bq := _pending_craft_qty
			_pending_craft_id = ""
			craft_requested.emit(rid, bq)
		queue_redraw()


func _filtered_recipes() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if db == null or diy == null:
		return out
	var st_filter := "cooking" if station_mode == "stove" else "craft"
	for rid in diy.learned_recipes:
		var r := db.get_recipe(rid)
		if r.is_empty():
			continue
		var is_cook := (String(r.get("workbench_kind", "craft")) == "cooking")
		if _cat_filter == "cooking":
			if not is_cook:
				continue
		elif _cat_filter != "all":
			if is_cook or String(r.get("category", "")) != _cat_filter:
				continue
		if _only_craftable and not bool(diy.can_craft_on(rid, pockets, "cooking" if is_cook else st_filter, 1).get("ok", false)):
			continue
		out.append(r)
	return out


func _customizable_pocket_slots() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if pockets == null or db == null:
		return out
	for si in range(pockets.slots.size()):
		var sd := pockets.get_slot(si)
		if sd.is_empty():
			continue
		var iid := String(sd.get("id", ""))
		if IsleCustomizationScript.can_customize_item(iid, db):
			out.append({"slot_idx": si, "slot": sd, "id": iid, "variant": String(sd.get("variant", ""))})
	return out


func _ensure_valid_selection() -> void:
	if _cat_filter == "customize":
		var clist := _customizable_pocket_slots()
		var ok_s := false
		for c in clist:
			if int(c["slot_idx"]) == _selected_cust_slot:
				ok_s = true; break
		if not ok_s:
			_selected_cust_slot = int(clist[0]["slot_idx"]) if not clist.is_empty() else -1
		if _selected_cust_slot >= 0 and pockets != null:
			var sd := pockets.get_slot(_selected_cust_slot)
			var vars := IsleCustomizationScript.get_variants_for_item(String(sd.get("id", "")), db, catalog)
			var ok_v := false
			for v in vars:
				if String(v["id"]) == _selected_variant_id:
					ok_v = true; break
			if not ok_v and not vars.is_empty():
				_selected_variant_id = String(vars[0]["id"])
		return
	var list := _filtered_recipes()
	for r in list:
		if String(r.get("id", "")) == _selected_recipe_id:
			return
	_selected_recipe_id = String(list[0].get("id", "")) if not list.is_empty() else ""


func _compute_layout() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	_is_compact = (vs.x <= 760.0 or vs.y <= 480.0)
	var pw := minf(vs.x - 16.0, 516.0 if _is_compact else 832.0)
	var ph := minf(vs.y - 16.0, 340.0 if _is_compact else 522.0)
	var px := roundf((vs.x - pw) * 0.5)
	var py := roundf((vs.y - ph) * 0.5)
	_panel_rect = Rect2(px, py, pw, ph)

	var pad := 10.0 if _is_compact else 16.0
	var hdr_h := 26.0 if _is_compact else 30.0
	var close_w := 26.0 if _is_compact else 32.0
	_close_rect = Rect2(px + pw - pad - close_w, py + pad, close_w, hdr_h - 2.0 if _is_compact else hdr_h)
	var filt_w := 28.0 if _is_compact else 68.0
	_filter_rect = Rect2(_close_rect.position.x - filt_w - 6.0, py + pad, filt_w, _close_rect.size.y)

	_tab_rects.clear()
	var ty := py + pad + hdr_h + 6.0
	var tx := px + pad
	var th := 22.0 if _is_compact else 26.0
	for ti in range(CAT_TABS.size()):
		var tid_l := String(CAT_TABS[ti]["id"])
		var is_feat := (tid_l == "customize" or tid_l == "cooking")
		var tw := (58.0 if is_feat else 32.0) if _is_compact else 72.0
		_tab_rects.append(Rect2(tx, ty, tw, th))
		tx += tw + (4.0 if _is_compact else 6.0)

	var body_y := ty + th + 6.0
	var body_h := py + ph - pad - body_y
	var split_gap := 8.0 if _is_compact else 14.0
	var left_w := 266.0 if _is_compact else minf(454.0, floorf((pw - pad * 2.0 - split_gap) * 0.57))
	var right_x := px + pad + left_w + split_gap
	var right_w := px + pw - pad - right_x

	# Left paginated grid (no cramped 16px scrollbar!)
	_card_rects.clear()
	var cols := 3 if _is_compact else 4
	var rows_vis := 3 if _is_compact else 3
	var per_page := cols * rows_vis
	var gap := 5.0 if _is_compact else 8.0
	var pag_h := 22.0 if _is_compact else 26.0
	var inner_x := px + pad + 8.0
	var inner_y := body_y + 8.0
	var grid_w := left_w - 16.0
	var cw := floorf((grid_w - gap * float(cols - 1)) / float(cols))
	var ch := floorf((body_h - 16.0 - pag_h - 6.0 - gap * float(rows_vis - 1)) / float(rows_vis))

	if _cat_filter == "customize":
		var clist := _customizable_pocket_slots()
		var total_p := maxi(1, int(ceil(float(clist.size()) / float(per_page))))
		_page = clampi(_page, 0, total_p - 1)
		var s0 := _page * per_page
		for k in range(mini(per_page, clist.size() - s0)):
			var r_i := k / cols; var c_i := k % cols
			var item := clist[s0 + k]
			item["rect"] = Rect2(inner_x + float(c_i) * (cw + gap), inner_y + float(r_i) * (ch + gap), cw, ch)
			_card_rects.append(item)
	else:
		var list := _filtered_recipes()
		var total_p := maxi(1, int(ceil(float(list.size()) / float(per_page))))
		_page = clampi(_page, 0, total_p - 1)
		var s0 := _page * per_page
		for k in range(mini(per_page, list.size() - s0)):
			var r_i := k / cols; var c_i := k % cols
			var rec := list[s0 + k]
			_card_rects.append({"rect": Rect2(inner_x + float(c_i) * (cw + gap), inner_y + float(r_i) * (ch + gap), cw, ch), "recipe_id": String(rec["id"])})

	var cta_h := 28.0 if _is_compact else 34.0
	_craft_btn_rect = Rect2(right_x + 10.0, body_y + body_h - cta_h - 10.0, right_w - 20.0, cta_h)

	_batch_rects.clear()
	_swatch_rects.clear()
	if _cat_filter == "customize":
		if _selected_cust_slot >= 0 and pockets != null and not pockets.get_slot(_selected_cust_slot).is_empty():
			var sd := pockets.get_slot(_selected_cust_slot)
			var vars := IsleCustomizationScript.get_variants_for_item(String(sd.get("id", "")), db, catalog)
			var sw_sz := 26.0 if _is_compact else 34.0
			var sw_gap := 6.0 if _is_compact else 8.0
			var sw_y := body_y + (94.0 if _is_compact else 156.0)
			var max_cols := maxi(1, int(floor((right_w - 20.0 + sw_gap) / (sw_sz + sw_gap))))
			for vi in range(vars.size()):
				var vr := vi / max_cols; var vc := vi % max_cols
				_swatch_rects.append({
					"variant": vars[vi],
					"rect": Rect2(right_x + 10.0 + float(vc) * (sw_sz + sw_gap), sw_y + float(vr) * (sw_sz + sw_gap), sw_sz, sw_sz),
				})
	else:
		var bw := floorf((right_w - 20.0 - 16.0) / 5.0)
		var by := _craft_btn_rect.position.y - (24.0 if _is_compact else 28.0) - 6.0
		for bi in range(5):
			_batch_rects.append(Rect2(right_x + 10.0 + float(bi) * (bw + 4.0), by, bw, 22.0 if _is_compact else 26.0))


func _collect_hit_rects() -> Dictionary:
	var hits: Dictionary = {"close": _close_rect, "cta": _craft_btn_rect}
	if _cat_filter != "customize":
		hits["filter"] = _filter_rect
	for ti in range(_tab_rects.size()):
		hits["tab_%d" % ti] = _tab_rects[ti]
	for ci in range(_card_rects.size()):
		hits["card_%d" % ci] = _card_rects[ci]["rect"] as Rect2
	for bi in range(_batch_rects.size()):
		hits["batch_%d" % bi] = _batch_rects[bi]
	for si in range(_swatch_rects.size()):
		hits["swatch_%d" % si] = _swatch_rects[si]["rect"] as Rect2
	var pr: Rect2 = _pag_rects.get("prev_rect", Rect2()) as Rect2
	var nr: Rect2 = _pag_rects.get("next_rect", Rect2()) as Rect2
	if pr.has_area():
		hits["pag_prev"] = pr
	if nr.has_area():
		hits["pag_next"] = nr
	return hits


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	_kstate.update(self, event, _collect_hit_rects())
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			if _page > 0:
				_page -= 1; ValleyPocketUiTheme.play_sfx("tab", self)
			queue_redraw(); accept_event(); return
		if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_page += 1; ValleyPocketUiTheme.play_sfx("tab", self); queue_redraw(); accept_event(); return
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			close_modal(); accept_event(); return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		var mp := mb.position
		if _close_rect.has_point(mp) or not _panel_rect.has_point(mp):
			close_modal(); accept_event(); return
		if _cat_filter != "customize" and _filter_rect.has_point(mp):
			_only_craftable = not _only_craftable
			_page = 0; _ensure_valid_selection()
			ValleyPocketUiTheme.play_sfx("tab", self)
			queue_redraw(); accept_event(); return
		for ti in range(_tab_rects.size()):
			if _tab_rects[ti].has_point(mp):
				var next_tab := String(CAT_TABS[ti]["id"])
				if next_tab == "customize" and station_mode == "stove":
					ValleyPocketUiTheme.play_sfx("cancel", self)
					accept_event(); return
				if next_tab != _cat_filter:
					_cat_filter = next_tab
					_page = 0; _ensure_valid_selection()
					ValleyPocketUiTheme.play_sfx("tab", self)
					queue_redraw()
				accept_event(); return
		var pr: Rect2 = _pag_rects.get("prev_rect", Rect2()) as Rect2
		var nr: Rect2 = _pag_rects.get("next_rect", Rect2()) as Rect2
		if pr.has_area() and pr.has_point(mp):
			if _page > 0:
				_page -= 1; ValleyPocketUiTheme.play_sfx("tab", self)
			queue_redraw(); accept_event(); return
		if nr.has_area() and nr.has_point(mp):
			_page += 1; ValleyPocketUiTheme.play_sfx("tab", self); queue_redraw(); accept_event(); return

		if _cat_filter == "customize":
			for cd in _card_rects:
				if (cd["rect"] as Rect2).has_point(mp):
					_selected_cust_slot = int(cd["slot_idx"])
					_ensure_valid_selection()
					ValleyPocketUiTheme.play_sfx("hover", self)
					queue_redraw(); accept_event(); return
			for sw in _swatch_rects:
				if (sw["rect"] as Rect2).has_point(mp):
					_selected_variant_id = String((sw["variant"] as Dictionary)["id"])
					if thumb_baker != null and _selected_cust_slot >= 0 and pockets != null and thumb_baker.has_method("bake_variant_async"):
						thumb_baker.call("bake_variant_async", String(pockets.get_slot(_selected_cust_slot).get("id", "")), _selected_variant_id)
					ValleyPocketUiTheme.play_sfx("hover", self)
					queue_redraw(); accept_event(); return
			if at_workbench and station_mode != "stove" and _craft_btn_rect.has_point(mp) and _craft_anim_t < 0.0 and _selected_cust_slot >= 0 and not _selected_variant_id.is_empty():
				if pockets != null and pockets.count_item("customization_kit") >= 1:
					_pending_mode = "customize"
					_pending_cust_slot = _selected_cust_slot
					_pending_cust_variant = _selected_variant_id
					_craft_anim_t = 0.0
					ValleyPocketUiTheme.play_sfx("confirm", self)
					queue_redraw()
				accept_event(); return
			return

		for cd in _card_rects:
			if (cd["rect"] as Rect2).has_point(mp):
				_selected_recipe_id = String(cd["recipe_id"])
				_batch_qty = 1
				ValleyPocketUiTheme.play_sfx("hover", self)
				queue_redraw(); accept_event(); return
		for bi in range(_batch_rects.size()):
			if _batch_rects[bi].has_point(mp):
				_batch_qty = bi + 1
				ValleyPocketUiTheme.play_sfx("tab", self)
				queue_redraw(); accept_event(); return
		if at_workbench and _craft_btn_rect.has_point(mp) and _craft_anim_t < 0.0 and not _selected_recipe_id.is_empty():
			var st_k := "cooking" if station_mode == "stove" else "craft"
			if bool(diy.can_craft_on(_selected_recipe_id, pockets, st_k, _batch_qty).get("ok", false)):
				_pending_mode = "craft"
				_pending_craft_id = _selected_recipe_id
				_pending_craft_qty = _batch_qty
				_craft_anim_t = 0.0
				ValleyPocketUiTheme.play_sfx("confirm", self)
				queue_redraw()
			accept_event()


func _draw() -> void:
	if not is_open or db == null or diy == null or pockets == null:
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

	var hdr_fsz := 12 if _is_compact else 16
	M.draw_rainbow_emblem(self, Vector2(px + pad, roundf(py + pad + (_close_rect.size.y - 14.0) * 0.5)), 10.0)
	var title := ("厨房灶台 · 料理烹饪" if station_mode == "stove" else ("DIY 手作与改造" if at_workbench else "DIY 配方册"))
	M.draw_text(self, f, Vector2(px + pad + 30.0, M.text_baseline_y(py + pad, _close_rect.size.y, hdr_fsz)), title, HORIZONTAL_ALIGNMENT_LEFT, -1, hdr_fsz, M.COL_INK_DEEP, true)
	var cnt_s := "%d/%d" % [diy.learned_recipes.size(), db.recipes.size()]
	var cnt_w := clampf(M.measure_text_px(cnt_s, 12) + 30.0, 58.0, 92.0)
	var cnt_right := (_filter_rect.position.x if _cat_filter != "customize" else _close_rect.position.x) - 8.0
	M.draw_badge_pill(self, Rect2(cnt_right - cnt_w, py + pad + 1.0, cnt_w, _close_rect.size.y - 2.0), "diy_card", cnt_s)

	if _cat_filter != "customize":
		M.draw_icon_keycap(self, _filter_rect, "check", "" if _is_compact else "可制", "mint" if _only_craftable else "normal", _kstate.is_pressed("filter"), _kstate.is_hovered("filter"))
	M.draw_icon_keycap(self, _close_rect, "close", "", "normal", _kstate.is_pressed("close"), _kstate.is_hovered("close"))

	for ti in range(CAT_TABS.size()):
		var tid := String(CAT_TABS[ti]["id"])
		var active := (tid == _cat_filter)
		var tone := "mint" if active else ("gold" if (tid == "customize" and at_workbench) or (tid == "cooking" and station_mode == "stove") else "normal")
		var tlbl := String(CAT_TABS[ti]["label"]) if (not _is_compact or tid == "customize" or tid == "cooking") else ""
		var tk := "tab_%d" % ti
		M.draw_icon_keycap(self, _tab_rects[ti], String(CAT_TABS[ti]["icon"]), tlbl, tone, _kstate.is_pressed(tk), _kstate.is_hovered(tk))

	var body_y := _tab_rects[0].end.y + 6.0
	var body_h := py + ph - pad - body_y
	var split_gap := 8.0 if _is_compact else 14.0
	var left_w := 266.0 if _is_compact else minf(454.0, floorf((pw - pad * 2.0 - split_gap) * 0.57))
	var left_r := Rect2(px + pad, body_y, left_w, body_h)
	M.draw_lcd_screen(self, left_r, false, true)
	var right_x := left_r.end.x + split_gap
	var right_r := Rect2(right_x, body_y, px + pw - pad - right_x, body_h)
	M.draw_lcd_screen(self, right_r, false, true)

	var cols := 3 if _is_compact else 4
	var per_page := cols * 3
	var pag_h := 20.0 if _is_compact else 24.0
	var pag_r := Rect2(left_r.position.x + 8.0, left_r.end.y - pag_h - 5.0, left_r.size.x - 16.0, pag_h)

	if _cat_filter == "customize":
		_draw_customize_mode(f, left_r, right_r, pag_r, per_page)
		return

	# Craft recipe cards
	for ci in range(_card_rects.size()):
		var cd := _card_rects[ci]
		var cr := cd["rect"] as Rect2
		var rid := String(cd["recipe_id"])
		var rec := db.get_recipe(rid)
		var out_id := String(rec.get("output", ""))
		var is_sel := (rid == _selected_recipe_id)
		var rec_st := String(rec.get("workbench_kind", "craft"))
		var cur_st := "cooking" if station_mode == "stove" else "craft"
		var can_mk := bool(diy.can_craft_on(rid, pockets, cur_st if at_workbench else rec_st, 1).get("ok", false))
		var ck := "card_%d" % ci
		var cf := M.draw_keycap(self, cr, "mint" if is_sel else "normal", _kstate.is_pressed(ck), _kstate.is_hovered(ck))
		var thumb: Texture2D = thumb_baker.get_thumb(out_id) if (thumb_baker != null and thumb_baker.has_method("get_thumb")) else null
		var avail_h := maxf(24.0, cf.size.y - 16.0)
		if thumb != null:
			var tsz := floorf(minf(cf.size.x - 6.0, avail_h))
			draw_texture_rect(thumb, Rect2(roundf(cf.position.x + (cf.size.x - tsz) * 0.5), roundf(cf.position.y + (avail_h - tsz) * 0.5 + 1.0), tsz, tsz), false)
		M.draw_led(self, Vector2(cf.end.x - 9.0, cf.position.y + 3.0), can_mk)
		var short_nm := M.fit_text_px(db.get_item_name(out_id), cf.size.x - 6.0, 12)
		M.draw_text(self, f, Vector2(cf.position.x + 2.0, cf.end.y - 3.0), short_nm, HORIZONTAL_ALIGNMENT_CENTER, cf.size.x - 4.0, 12, M.COL_INK_DEEP if can_mk else M.COL_SCREEN_DIM)

	var total_p := maxi(1, int(ceil(float(_filtered_recipes().size()) / float(per_page))))
	_pag_rects = M.draw_pagination_bar(self, pag_r, _page, total_p, _is_compact, _kstate)

	if _selected_recipe_id.is_empty():
		M.draw_text(self, f, Vector2(right_r.position.x + 8.0, right_r.position.y + 40.0), "暂无符合条件的配方", HORIZONTAL_ALIGNMENT_CENTER, right_r.size.x - 16.0, 12, M.COL_SCREEN_DIM)
		return

	var srec := db.get_recipe(_selected_recipe_id)
	var sout := String(srec.get("output", ""))
	var out_qty := maxi(1, int(srec.get("qty", 1)))
	var lpad := 10.0 if _is_compact else 14.0
	var rx := right_r.position.x + lpad
	var ry := right_r.position.y + lpad
	var rw := right_r.size.x - lpad * 2.0
	var pbox := 48.0 if _is_compact else 76.0
	# Flat 1px pedestal (ZERO 3rd-layer nested chassis!)
	M._draw_chamfer_rect(self, rx, ry, pbox, pbox, 2.0, M.COL_RULE)
	draw_rect(Rect2(rx + 1.0, ry + 1.0, pbox - 2.0, pbox - 2.0), Color("#F3EFE2"), true)
	var thumb_big: Texture2D = thumb_baker.get_thumb(sout) if (thumb_baker != null and thumb_baker.has_method("get_thumb")) else null
	if thumb_big != null:
		var tsz := pbox - 8.0
		draw_texture_rect(thumb_big, Rect2(roundf(rx + 4.0), roundf(ry + 4.0), tsz, tsz), false)
	var ix0 := rx + pbox + 12.0
	var tw_info := rx + rw - ix0
	M.draw_text(self, f, Vector2(ix0, ry + (15.0 if _is_compact else 20.0)), M.fit_text_px(db.get_item_name(sout), tw_info, 12 if _is_compact else 16), HORIZONTAL_ALIGNMENT_LEFT, -1, 12 if _is_compact else 16, M.COL_INK_DEEP)
	M.draw_badge_pill(self, Rect2(ix0, ry + (22.0 if _is_compact else 30.0), minf(tw_info, 92.0), 20.0), "cube_plus", "产出 ×%d" % (out_qty * _batch_qty), Color("#EDF6EE"), Color("#A9D2B2"), M.COL_ACCENT_TEXT)
	var ed_pts := db.get_edible_stamina(sout)
	if ed_pts > 0 and String(srec.get("workbench_kind", "craft")) == "cooking":
		if _is_compact:
			if ix0 + 96.0 + 70.0 <= rx + rw + 2.0:
				M.draw_badge_pill(self, Rect2(ix0 + 96.0, ry + 22.0, 70.0, 20.0), "apple", "体力 +%d" % ed_pts, Color("#FDF3E7"), Color("#E6B08E"), M.COL_HOT_SIDE)
		else:
			M.draw_badge_pill(self, Rect2(ix0, ry + 54.0, minf(tw_info, 96.0), 20.0), "apple", "体力 +%d" % ed_pts, Color("#FDF3E7"), Color("#E6B08E"), M.COL_HOT_SIDE)
	else:
		var sp_v := db.get_sell_price(sout)
		if sp_v > 0 and not _is_compact:
			M.draw_badge_pill(self, Rect2(ix0, ry + 54.0, minf(tw_info, 112.0), 20.0), "coin", "%d 铃钱" % sp_v)

	var hl_y := ry + pbox + (10.0 if _is_compact else 14.0)
	M.draw_hairline(self, rx, hl_y, rw)
	var iy := hl_y + (18.0 if _is_compact else 22.0)
	M.draw_text(self, f, Vector2(rx, iy), "所需材料", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
	iy += 10.0
	var ingr := srec.get("ingredients", {}) as Dictionary
	var row_h := 24.0 if _is_compact else 34.0
	var ic_sz := 18.0 if _is_compact else 24.0
	for ik in ingr.keys():
		var iid := String(ik)
		var need := int(ingr[ik]) * _batch_qty
		var have := pockets.count_item(iid)
		var ok_i := have >= need
		var ith: Texture2D = thumb_baker.get_thumb(iid) if (thumb_baker != null and thumb_baker.has_method("get_thumb")) else null
		if ith != null:
			draw_texture_rect(ith, Rect2(rx, iy + roundf((row_h - ic_sz) * 0.5), ic_sz, ic_sz), false)
		var ty_r := iy + roundf(row_h * 0.5 + 4.0)
		M.draw_text(self, f, Vector2(rx + ic_sz + 8.0, ty_r), M.fit_text_px(db.get_item_name(iid), rw - ic_sz - 74.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_INK)
		M.draw_text(self, f, Vector2(rx + rw - 64.0, ty_r), "%d / %d" % [have, need], HORIZONTAL_ALIGNMENT_RIGHT, 64.0, 12, M.COL_ACCENT_TEXT if ok_i else M.COL_DANGER)
		M.draw_hairline(self, rx, iy + row_h, rw)
		iy += row_h + 2.0

	for bi in range(_batch_rects.size()):
		var active := (_batch_qty == bi + 1)
		var bk := "batch_%d" % bi
		M.draw_icon_keycap(self, _batch_rects[bi], "", "×%d" % (bi + 1), "mint" if active else "normal", _kstate.is_pressed(bk), _kstate.is_hovered(bk))

	var is_cook_rec := (String(srec.get("workbench_kind", "craft")) == "cooking")
	if _craft_anim_t >= 0.0:
		var frac := clampf(_craft_anim_t / 0.55, 0.0, 1.0)
		M.draw_segmented_meter(self, _craft_btn_rect, frac, 10)
		M.draw_text(self, f, Vector2(_craft_btn_rect.position.x, _craft_btn_rect.position.y - 4.0), "慢火烹调中..." if is_cook_rec else "敲打制作中...", HORIZONTAL_ALIGNMENT_CENTER, _craft_btn_rect.size.x, 12, M.COL_ACCENT_TEXT)
	else:
		var cur_st2 := "cooking" if station_mode == "stove" else "craft"
		var chk := diy.can_craft_on(_selected_recipe_id, pockets, cur_st2, _batch_qty)
		var can_now := at_workbench and bool(chk.get("ok", false))
		var blbl := ("烹饪" if _is_compact else "开始烹饪") if is_cook_rec else ("制作" if _is_compact else "开始制作")
		if not at_workbench:
			blbl = "需在灶台" if is_cook_rec else "需在工作台"
		elif not can_now:
			var rsn := String(chk.get("reason", ""))
			if rsn == "wrong_station":
				blbl = "需在灶台烹饪" if is_cook_rec else "需在工作台制作"
			elif rsn == "cooking_locked":
				blbl = "需兑换料理配方"
			elif rsn == "pocket_full":
				blbl = "口袋已满"
			else:
				blbl = "材料不足"
		M.draw_icon_keycap(self, _craft_btn_rect, "cooking_pot" if is_cook_rec else "hammer", blbl, "coral" if can_now else "locked", can_now and _kstate.is_pressed("cta"), can_now and _kstate.is_hovered("cta"))


func _draw_customize_mode(f: Font, left_r: Rect2, right_r: Rect2, pag_r: Rect2, per_page: int) -> void:
	var clist := _customizable_pocket_slots()
	if _card_rects.is_empty():
		M.draw_text(self, f, Vector2(left_r.position.x + 12.0, left_r.position.y + left_r.size.y * 0.45), "口袋中没有可改色家具或标准工具", HORIZONTAL_ALIGNMENT_CENTER, left_r.size.x - 24.0, 12, M.COL_SCREEN_DIM)
	for ci in range(_card_rects.size()):
		var cd := _card_rects[ci]
		var cr := cd["rect"] as Rect2
		var si := int(cd["slot_idx"])
		var c_iid := String(cd["id"])
		var var_s := String(cd.get("variant", ""))
		var is_sel := (si == _selected_cust_slot)
		var ck := "card_%d" % ci
		var cf := M.draw_keycap(self, cr, "mint" if is_sel else "normal", _kstate.is_pressed(ck), _kstate.is_hovered(ck))
		var th: Texture2D = thumb_baker.get_thumb(c_iid, var_s) if (thumb_baker != null and thumb_baker.has_method("get_thumb")) else null
		var avail_h := maxf(24.0, cf.size.y - 16.0)
		if th != null:
			var tsz := floorf(minf(cf.size.x - 6.0, avail_h))
			draw_texture_rect(th, Rect2(roundf(cf.position.x + (cf.size.x - tsz) * 0.5), roundf(cf.position.y + (avail_h - tsz) * 0.5 + 1.0), tsz, tsz), false)
		M.draw_text(self, f, Vector2(cf.position.x + 2.0, cf.end.y - 3.0), M.fit_text_px(db.get_item_name(c_iid), cf.size.x - 6.0, 12), HORIZONTAL_ALIGNMENT_CENTER, cf.size.x - 4.0, 12, M.COL_INK_DEEP)

	_pag_rects = M.draw_pagination_bar(self, pag_r, _page, maxi(1, int(ceil(float(clist.size()) / float(per_page)))), _is_compact, _kstate)

	if _selected_cust_slot < 0 or pockets.get_slot(_selected_cust_slot).is_empty():
		M.draw_text(self, f, Vector2(right_r.position.x + 10.0, right_r.position.y + 44.0), "请在左侧选择要刷漆改色的物品", HORIZONTAL_ALIGNMENT_CENTER, right_r.size.x - 20.0, 12, M.COL_SCREEN_DIM)
		return

	var sd := pockets.get_slot(_selected_cust_slot)
	var iid := String(sd.get("id", ""))
	var lpad := 10.0 if _is_compact else 14.0
	var rx := right_r.position.x + lpad
	var ry := right_r.position.y + lpad
	var rw := right_r.size.x - lpad * 2.0
	var pbox := 48.0 if _is_compact else 76.0
	M._draw_chamfer_rect(self, rx, ry, pbox, pbox, 2.0, M.COL_RULE)
	draw_rect(Rect2(rx + 1.0, ry + 1.0, pbox - 2.0, pbox - 2.0), Color("#F3EFE2"), true)
	var prev_th: Texture2D = thumb_baker.get_thumb(iid, _selected_variant_id) if (thumb_baker != null and thumb_baker.has_method("get_thumb")) else null
	if prev_th != null:
		draw_texture_rect(prev_th, Rect2(rx + 4.0, ry + 4.0, pbox - 8.0, pbox - 8.0), false)
	var ix0 := rx + pbox + 12.0
	var tw_info := rx + rw - ix0
	M.draw_text(self, f, Vector2(ix0, ry + (15.0 if _is_compact else 20.0)), M.fit_text_px(db.get_item_name(iid), tw_info, 12 if _is_compact else 16), HORIZONTAL_ALIGNMENT_LEFT, -1, 12 if _is_compact else 16, M.COL_INK_DEEP)
	# Guaranteed 100% Chinese variant name (ZERO English snake_case IDs!)
	var sel_var_lbl := IsleCustomizationScript.get_variant_label_zh(_selected_variant_id)
	M.draw_badge_pill(self, Rect2(ix0, ry + (22.0 if _is_compact else 30.0), minf(tw_info, 118.0), 20.0), "palette", sel_var_lbl, Color("#EDF6EE"), Color("#A9D2B2"), M.COL_ACCENT_TEXT)

	var hl_y := ry + pbox + (10.0 if _is_compact else 14.0)
	M.draw_hairline(self, rx, hl_y, rw)
	M.draw_text(self, f, Vector2(rx, hl_y + (18.0 if _is_compact else 22.0)), "涂装方案", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
	for swi in range(_swatch_rects.size()):
		var sw := _swatch_rects[swi]
		var r := sw["rect"] as Rect2
		var vd := sw["variant"] as Dictionary
		var vid := String(vd["id"])
		var is_sel := (vid == _selected_variant_id)
		var swk := "swatch_%d" % swi
		var sf := M.draw_keycap(self, r, "mint" if is_sel else "normal", _kstate.is_pressed(swk), _kstate.is_hovered(swk))
		var c1 := Color(String(vd.get("c1", "#C99862")))
		var c2 := Color(String(vd.get("c2", "#8C5D47")))
		var half := floorf((sf.size.x - 4.0) * 0.5)
		draw_rect(Rect2(sf.position.x + 2.0, sf.position.y + 2.0, half, sf.size.y - 4.0), c1, true)
		draw_rect(Rect2(sf.position.x + 2.0 + half, sf.position.y + 2.0, sf.size.x - 4.0 - half, sf.size.y - 4.0), c2, true)
		draw_rect(Rect2(sf.position.x + 2.0, sf.position.y + 2.0, sf.size.x - 4.0, sf.size.y - 4.0), M.COL_LINE, false, 1.0)

	# Kit Cost Line separated cleanly by hairline above primary CTA
	var kits := pockets.count_item("customization_kit")
	var khl_y := _craft_btn_rect.position.y - (26.0 if _is_compact else 32.0)
	M.draw_hairline(self, rx, khl_y, rw)
	var kit_row_h := _craft_btn_rect.position.y - khl_y - 2.0
	var ic_rl := M.get_duotone_icon("roller", 12, false)
	if ic_rl != null:
		draw_texture(ic_rl, Vector2(rx, roundf(khl_y + 1.0 + (kit_row_h - 12.0) * 0.5)))
	var kit_ty := M.text_baseline_y(khl_y + 1.0, kit_row_h, 12)
	M.draw_text(self, f, Vector2(rx + 16.0, kit_ty), "改造工具组 ×1", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_INK)
	M.draw_text(self, f, Vector2(rx + rw - 72.0, kit_ty), "持有 %d" % kits, HORIZONTAL_ALIGNMENT_RIGHT, 72.0, 12, M.COL_ACCENT_TEXT if kits >= 1 else M.COL_DANGER)

	if _craft_anim_t >= 0.0:
		M.draw_segmented_meter(self, _craft_btn_rect, clampf(_craft_anim_t / 0.55, 0.0, 1.0), 10)
		M.draw_text(self, f, Vector2(_craft_btn_rect.position.x, _craft_btn_rect.position.y - 4.0), "上色翻新中...", HORIZONTAL_ALIGNMENT_CENTER, _craft_btn_rect.size.x, 12, M.COL_ACCENT_TEXT)
	else:
		var same_v := String(sd.get("variant", "")) == _selected_variant_id
		var can_go := at_workbench and kits >= 1 and not _selected_variant_id.is_empty() and not same_v
		var lbl := ("改色" if _is_compact else "刷漆改造") if can_go else ("需在工作台" if not at_workbench else ("已是此配色" if same_v else "缺少工具组"))
		M.draw_icon_keycap(self, _craft_btn_rect, "roller", lbl, "coral" if can_go else "locked", can_go and _kstate.is_pressed("cta"), can_go and _kstate.is_hovered("cta"))
