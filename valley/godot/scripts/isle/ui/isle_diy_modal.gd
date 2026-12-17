extends Control
class_name IsleDiyModal
## Cozy Rounded MaiBot Millennium DIY Workbench & Recipe Book UI.
## Dual-pane layout: left real 3D model recipe grid w/ category tabs & craftable filter,
## right recipe detail + 3D material breakdown + batch x1..x5 selector + single Coral Craft CTA
## with 0.65s wooden-hammer progress meter! Zero overflow at 1320x828 and 540x360.

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleDiyScript = preload("res://scripts/isle/activities/isle_diy.gd")

signal craft_requested(recipe_id: String, batch_qty: int)
signal closed()

const CAT_TABS: Array[Dictionary] = [
	{"id": "all", "label": "全部"},
	{"id": "tools", "label": "工具"},
	{"id": "housewares", "label": "家具"},
	{"id": "misc", "label": "小物"},
	{"id": "fences", "label": "栅栏"},
]

var db: IsleContentDBScript
var pockets: IslePocketsScript
var diy: IsleDiyScript
var thumb_baker: Variant = null

var is_open: bool = false
var at_workbench: bool = true
var _cat_filter: String = "all"
var _only_craftable: bool = false
var _selected_recipe_id: String = ""
var _batch_qty: int = 1
var _scroll_row: int = 0
var _craft_anim_t: float = -1.0
var _pending_craft_id: String = ""
var _pending_craft_qty: int = 1

var _panel_rect: Rect2 = Rect2()
var _close_rect: Rect2 = Rect2()
var _filter_rect: Rect2 = Rect2()
var _tab_rects: Array[Rect2] = []
var _card_rects: Array[Dictionary] = [] # [{rect, recipe_id}]
var _batch_rects: Array[Rect2] = []
var _craft_btn_rect: Rect2 = Rect2()
var _scroll_up_rect: Rect2 = Rect2()
var _scroll_dn_rect: Rect2 = Rect2()
var _is_compact: bool = false


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)


func setup(p_db: IsleContentDBScript, p_pockets: IslePocketsScript, p_diy: IsleDiyScript, p_baker: Variant = null) -> void:
	db = p_db
	pockets = p_pockets
	diy = p_diy
	thumb_baker = p_baker


func open_modal(p_at_workbench: bool = true) -> void:
	at_workbench = p_at_workbench
	is_open = true
	visible = true
	_batch_qty = 1
	_scroll_row = 0
	_craft_anim_t = -1.0
	_ensure_valid_selection()
	_compute_layout()
	ValleyPocketUiTheme.play_sfx("open", self)
	queue_redraw()


func close_modal() -> void:
	if not is_open:
		return
	is_open = false
	visible = false
	_craft_anim_t = -1.0
	closed.emit()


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
		var rid := _pending_craft_id
		var bq := _pending_craft_qty
		_craft_anim_t = -1.0
		_pending_craft_id = ""
		craft_requested.emit(rid, bq)
		queue_redraw()


func _filtered_recipes() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if db == null or diy == null:
		return out
	for rid in diy.learned_recipes:
		var r := db.get_recipe(rid)
		if r.is_empty():
			continue
		if _cat_filter != "all" and String(r.get("category", "")) != _cat_filter:
			continue
		if _only_craftable and not bool(diy.can_craft(rid, pockets, 1).get("ok", false)):
			continue
		out.append(r)
	return out


func _ensure_valid_selection() -> void:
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
	var pw := 512.0 if _is_compact else 820.0
	var ph := 336.0 if _is_compact else 516.0
	var px := roundf((vs.x - pw) * 0.5)
	var py := roundf((vs.y - ph) * 0.5)
	_panel_rect = Rect2(px, py, pw, ph)

	var pad := 10.0 if _is_compact else 16.0
	var hdr_h := 28.0 if _is_compact else 34.0
	_close_rect = Rect2(px + pw - pad - (52.0 if _is_compact else 64.0), py + pad, 52.0 if _is_compact else 64.0, hdr_h - 4.0)
	_filter_rect = Rect2(_close_rect.position.x - (76.0 if _is_compact else 92.0) - 6.0, py + pad, 76.0 if _is_compact else 92.0, hdr_h - 4.0)

	_tab_rects.clear()
	var ty := py + pad + hdr_h + 4.0
	var tx := px + pad
	var tw := 52.0 if _is_compact else 68.0
	var th := 22.0 if _is_compact else 26.0
	for _i in range(CAT_TABS.size()):
		_tab_rects.append(Rect2(tx, ty, tw, th))
		tx += tw + 5.0

	var body_y := ty + th + 6.0
	var body_h := py + ph - pad - body_y
	var left_w := 262.0 if _is_compact else 448.0
	var right_x := px + pad + left_w + (8.0 if _is_compact else 14.0)
	var right_w := px + pw - pad - right_x

	# Left grid cards
	_card_rects.clear()
	var list := _filtered_recipes()
	var cols := 3 if _is_compact else 4
	var rows_vis := 3 if _is_compact else 4
	var max_scroll := maxi(0, int(ceil(float(list.size()) / float(cols))) - rows_vis)
	_scroll_row = clampi(_scroll_row, 0, max_scroll)
	var gap := 5.0 if _is_compact else 8.0
	var inner_x := px + pad + 6.0
	var inner_y := body_y + 6.0
	var grid_w := left_w - 28.0
	var cw := floorf((grid_w - gap * float(cols - 1)) / float(cols))
	var ch := floorf((body_h - 12.0 - gap * float(rows_vis - 1)) / float(rows_vis))
	for r_i in range(rows_vis):
		for c_i in range(cols):
			var idx := (_scroll_row + r_i) * cols + c_i
			if idx >= list.size():
				break
			var rec := list[idx]
			var cr := Rect2(inner_x + float(c_i) * (cw + gap), inner_y + float(r_i) * (ch + gap), cw, ch)
			_card_rects.append({"rect": cr, "recipe_id": String(rec["id"])})

	var sx := px + pad + left_w - 20.0
	_scroll_up_rect = Rect2(sx, body_y + 6.0, 16.0, 24.0)
	_scroll_dn_rect = Rect2(sx, body_y + body_h - 30.0, 16.0, 24.0)

	# Right pane batch pills & Craft CTA
	_batch_rects.clear()
	var cta_h := 28.0 if _is_compact else 34.0
	_craft_btn_rect = Rect2(right_x + 8.0, body_y + body_h - cta_h - 8.0, right_w - 16.0, cta_h)
	var bw := floorf((right_w - 16.0 - 16.0) / 5.0)
	var by := _craft_btn_rect.position.y - (24.0 if _is_compact else 28.0) - 6.0
	for bi in range(5):
		_batch_rects.append(Rect2(right_x + 8.0 + float(bi) * (bw + 4.0), by, bw, 22.0 if _is_compact else 26.0))


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_scroll_row = maxi(0, _scroll_row - 1)
			queue_redraw()
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_scroll_row += 1
			queue_redraw()
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			close_modal()
			accept_event()
			return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		var mp := mb.position
		if _close_rect.has_point(mp) or not _panel_rect.has_point(mp):
			close_modal()
			accept_event()
			return
		if _filter_rect.has_point(mp):
			_only_craftable = not _only_craftable
			_scroll_row = 0
			_ensure_valid_selection()
			queue_redraw()
			accept_event()
			return
		for ti in range(_tab_rects.size()):
			if _tab_rects[ti].has_point(mp):
				_cat_filter = String(CAT_TABS[ti]["id"])
				_scroll_row = 0
				_ensure_valid_selection()
				queue_redraw()
				accept_event()
				return
		if _scroll_up_rect.has_point(mp):
			_scroll_row = maxi(0, _scroll_row - 1)
			queue_redraw()
			accept_event()
			return
		if _scroll_dn_rect.has_point(mp):
			_scroll_row += 1
			queue_redraw()
			accept_event()
			return
		for cd in _card_rects:
			if (cd["rect"] as Rect2).has_point(mp):
				_selected_recipe_id = String(cd["recipe_id"])
				_batch_qty = 1
				ValleyPocketUiTheme.play_sfx("hover", self)
				queue_redraw()
				accept_event()
				return
		for bi in range(_batch_rects.size()):
			if _batch_rects[bi].has_point(mp):
				_batch_qty = bi + 1
				queue_redraw()
				accept_event()
				return
		if at_workbench and _craft_btn_rect.has_point(mp) and _craft_anim_t < 0.0 and not _selected_recipe_id.is_empty():
			if bool(diy.can_craft(_selected_recipe_id, pockets, _batch_qty).get("ok", false)):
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
	var f := ValleyPocketUiTheme.get_pixel_font()
	if f == null:
		return

	draw_rect(Rect2(Vector2.ZERO, size), M.COL_BACKDROP, true)
	M.draw_chassis(self, _panel_rect, true, M.COL_PANEL)

	var pad := 10.0 if _is_compact else 16.0
	var px := _panel_rect.position.x
	var py := _panel_rect.position.y
	var pw := _panel_rect.size.x
	var ph := _panel_rect.size.y

	# Header bar
	M.draw_rainbow_emblem(self, Vector2(px + pad, py + pad + 4.0), 10.0)
	var icon_diy := M.get_duotone_icon("diy_card", 12)
	draw_texture_rect(icon_diy, Rect2(px + pad + 32.0, py + pad + 6.0, 12.0, 12.0), false)
	var title := ("DIY 手作台 · 已学 %d/%d" if at_workbench else "DIY 配方册 · 已学 %d/%d") % [diy.learned_recipes.size(), db.recipes.size()]
	draw_string(f, Vector2(px + pad + 48.0, py + pad + 17.0), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)

	var fl_face := M.draw_keycap(self, _filter_rect, "mint" if _only_craftable else "neutral", false, false)
	draw_string(f, Vector2(fl_face.position.x, fl_face.position.y + 13.0), "仅可制", HORIZONTAL_ALIGNMENT_CENTER, fl_face.size.x, 12, M.COL_ON_INK if _only_craftable else M.COL_INK)
	var cl_face := M.draw_keycap(self, _close_rect, "neutral", false, false)
	draw_string(f, Vector2(cl_face.position.x, cl_face.position.y + 13.0), "关闭", HORIZONTAL_ALIGNMENT_CENTER, cl_face.size.x, 12, M.COL_INK)

	# Category tabs
	for ti in range(CAT_TABS.size()):
		var active := (String(CAT_TABS[ti]["id"]) == _cat_filter)
		var tf := M.draw_keycap(self, _tab_rects[ti], "mint" if active else "neutral", false, false)
		draw_string(f, Vector2(tf.position.x, tf.position.y + 13.0), String(CAT_TABS[ti]["label"]), HORIZONTAL_ALIGNMENT_CENTER, tf.size.x, 12, M.COL_ON_INK if active else M.COL_INK)

	# Left & Right recessed LCD panes
	var body_y := _tab_rects[0].end.y + 6.0
	var body_h := py + ph - pad - body_y
	var left_w := 262.0 if _is_compact else 448.0
	var left_r := Rect2(px + pad, body_y, left_w, body_h)
	M.draw_lcd_screen(self, left_r, false, true)

	var right_x := left_r.end.x + (8.0 if _is_compact else 14.0)
	var right_r := Rect2(right_x, body_y, px + pw - pad - right_x, body_h)
	M.draw_lcd_screen(self, right_r, false, true)

	# Draw recipe cards w/ real 3D model thumbnails!
	for cd in _card_rects:
		var cr := cd["rect"] as Rect2
		var rid := String(cd["recipe_id"])
		var rec := db.get_recipe(rid)
		var out_id := String(rec.get("output", ""))
		var is_sel := (rid == _selected_recipe_id)
		var can_mk := bool(diy.can_craft(rid, pockets, 1).get("ok", false))
		var cf := M.draw_keycap(self, cr, "mint" if is_sel else "neutral", false, false)

		var thumb: Texture2D = thumb_baker.get_thumb(out_id) if (thumb_baker != null and thumb_baker.has_method("get_thumb")) else null
		var nm_h := 14.0
		var avail_h := maxf(18.0, cf.size.y - nm_h - 2.0)
		if thumb != null:
			var tsz := minf(32.0, minf(cf.size.x - 6.0, avail_h))
			draw_texture_rect(thumb, Rect2(roundf(cf.position.x + (cf.size.x - tsz) * 0.5), roundf(cf.position.y + (avail_h - tsz) * 0.5 + 1.0), tsz, tsz), false)
		# Green LED indicator for craftable recipes
		M.draw_led(self, Vector2(cf.end.x - 9.0, cf.position.y + 3.0), can_mk)
		var short_nm := db.get_item_name(out_id)
		if _is_compact and short_nm.length() > 4:
			short_nm = short_nm.substr(0, 4)
		elif not _is_compact and short_nm.length() > 6:
			short_nm = short_nm.substr(0, 6)
		draw_string(f, Vector2(cf.position.x + 2.0, cf.end.y - 3.0), short_nm, HORIZONTAL_ALIGNMENT_CENTER, cf.size.x - 4.0, 12, M.COL_INK_DEEP if can_mk else M.COL_SCREEN_DIM)

	# Scroll micro buttons
	var suf := M.draw_keycap(self, _scroll_up_rect, "neutral", false, false)
	draw_string(f, Vector2(suf.position.x, suf.position.y + 13.0), "▲", HORIZONTAL_ALIGNMENT_CENTER, suf.size.x, 12, M.COL_INK)
	var sdf := M.draw_keycap(self, _scroll_dn_rect, "neutral", false, false)
	draw_string(f, Vector2(sdf.position.x, sdf.position.y + 13.0), "▼", HORIZONTAL_ALIGNMENT_CENTER, sdf.size.x, 12, M.COL_INK)

	# Right pane: Selected Recipe Details
	if _selected_recipe_id.is_empty():
		draw_string(f, Vector2(right_r.position.x + 8.0, right_r.position.y + 40.0), "暂无符合条件的配方", HORIZONTAL_ALIGNMENT_CENTER, right_r.size.x - 16.0, 12, M.COL_SCREEN_DIM)
		return

	var srec := db.get_recipe(_selected_recipe_id)
	var sout := String(srec.get("output", ""))
	var out_qty := maxi(1, int(srec.get("qty", 1)))
	var rx := right_r.position.x + 8.0
	var ry := right_r.position.y + 8.0
	var thumb_big: Texture2D = thumb_baker.get_thumb(sout) if (thumb_baker != null and thumb_baker.has_method("get_thumb")) else null
	var pbox := 38.0 if _is_compact else 52.0
	draw_rect(Rect2(rx, ry, pbox, pbox), M.COL_SHELL, true)
	draw_rect(Rect2(rx, ry, pbox, pbox), M.COL_RULE, false, 1.0)
	if thumb_big != null:
		var tsz := pbox - 6.0
		draw_texture_rect(thumb_big, Rect2(rx + 3.0, ry + 3.0, tsz, tsz), false)
	draw_string(f, Vector2(rx + pbox + 8.0, ry + 16.0), db.get_item_name(sout), HORIZONTAL_ALIGNMENT_LEFT, right_r.size.x - pbox - 24.0, 12, M.COL_SCREEN_INK)
	var qty_lbl := "每次产出 ×%d" % (out_qty * _batch_qty)
	draw_string(f, Vector2(rx + pbox + 8.0, ry + 32.0), qty_lbl, HORIZONTAL_ALIGNMENT_LEFT, right_r.size.x - pbox - 24.0, 12, M.COL_SCREEN_DIM)

	# Ingredient breakdown rows
	var iy := ry + pbox + (8.0 if _is_compact else 14.0)
	var ingr := srec.get("ingredients", {}) as Dictionary
	var row_h := 20.0 if _is_compact else 26.0
	for ik in ingr.keys():
		var iid := String(ik)
		var need := int(ingr[ik]) * _batch_qty
		var have := pockets.count_item(iid)
		var ok_i := have >= need
		var ith: Texture2D = thumb_baker.get_thumb(iid) if (thumb_baker != null and thumb_baker.has_method("get_thumb")) else null
		if ith != null:
			draw_texture_rect(ith, Rect2(rx, iy, 18.0, 18.0), false)
		draw_string(f, Vector2(rx + 22.0, iy + 14.0), db.get_item_name(iid), HORIZONTAL_ALIGNMENT_LEFT, right_r.size.x - 94.0, 12, M.COL_SCREEN_INK)
		var cnt_s := "%d/%d" % [have, need]
		draw_string(f, Vector2(right_r.end.x - 68.0, iy + 14.0), cnt_s, HORIZONTAL_ALIGNMENT_RIGHT, 60.0, 12, M.COL_ACCENT_TEXT if ok_i else M.COL_DANGER)
		iy += row_h

	# Batch x1..x5 pills
	for bi in range(_batch_rects.size()):
		var active := (_batch_qty == bi + 1)
		var bf := M.draw_keycap(self, _batch_rects[bi], "mint" if active else "neutral", false, false)
		draw_string(f, Vector2(bf.position.x, bf.position.y + 13.0), "×%d" % (bi + 1), HORIZONTAL_ALIGNMENT_CENTER, bf.size.x, 12, M.COL_ON_INK if active else M.COL_INK)

	# Single Coral Craft CTA (or progress meter while crafting!)
	if _craft_anim_t >= 0.0:
		var frac := clampf(_craft_anim_t / 0.55, 0.0, 1.0)
		M.draw_segmented_meter(self, _craft_btn_rect, frac, 10)
		draw_string(f, Vector2(_craft_btn_rect.position.x, _craft_btn_rect.position.y - 4.0), "咚咚敲打制作中...", HORIZONTAL_ALIGNMENT_CENTER, _craft_btn_rect.size.x, 12, M.COL_ACCENT_TEXT)
	else:
		var chk := diy.can_craft(_selected_recipe_id, pockets, _batch_qty)
		var can_now := at_workbench and bool(chk.get("ok", false))
		var tone := "coral" if can_now else "neutral"
		var bf := M.draw_keycap(self, _craft_btn_rect, tone, false, false)
		var blbl := "开始制作"
		if not at_workbench:
			blbl = "需在工作台制作"
		elif not can_now:
			blbl = "口袋空间不足" if String(chk.get("reason", "")) == "pocket_full" else "材料不足"
		draw_string(f, Vector2(bf.position.x, bf.position.y + (15.0 if _is_compact else 18.0)), blbl, HORIZONTAL_ALIGNMENT_CENTER, bf.size.x, 12, M.COL_HOT_INK if can_now else M.COL_SCREEN_DIM)
