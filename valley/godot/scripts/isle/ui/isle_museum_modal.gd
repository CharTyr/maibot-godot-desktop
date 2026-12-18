extends Control
class_name IsleMuseumModal
## Cozy Rounded MaiBot Millennium Curator Moyu (墨羽) Counter Modal.
## Supports one-click batch fossil assessment (with Moyu's science blurbs!)
## and multi-select batch donation of Fish, Bugs, and Assessed Fossils with real 3D thumbnails.
## Zero overflow at 1320x828 and 540x360, single Coral primary CTA.

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleMuseumScript = preload("res://scripts/isle/facilities/isle_museum.gd")

signal assess_requested()
signal batch_donate_requested(slot_indices: Array)
signal closed()

var db: IsleContentDBScript
var pockets: IslePocketsScript
var museum: IsleMuseumScript
var thumb_baker: Variant = null

var is_open: bool = false
var _selected_slots: Dictionary = {} # pocket_slot_idx -> true
var _status_blurb: String = ""
var _is_compact: bool = false
var _kstate: M.KeycapState = M.KeycapState.new()

var _panel_rect: Rect2 = Rect2()
var _close_rect: Rect2 = Rect2()
var _strip_rect: Rect2 = Rect2()
var _assess_rect: Rect2 = Rect2()
var _donate_rect: Rect2 = Rect2()
var _item_cards: Array[Dictionary] = [] # [{rect, slot_idx, item_id}]


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)


func setup(p_db: IsleContentDBScript, p_pockets: IslePocketsScript, p_museum: IsleMuseumScript, p_baker: Variant = null) -> void:
	db = p_db
	pockets = p_pockets
	museum = p_museum
	thumb_baker = p_baker


func open_modal(custom_blurb: String = "") -> void:
	is_open = true
	visible = true
	_status_blurb = custom_blurb
	_kstate.reset(self)
	_auto_select_donatables()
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


func set_status_blurb(txt: String) -> void:
	_status_blurb = txt
	_auto_select_donatables()
	queue_redraw()


func get_panel_rect() -> Rect2:
	_compute_layout()
	return _panel_rect


func _donatable_slots() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if pockets == null or db == null or museum == null:
		return out
	var seen_ids: Dictionary = {}
	for i in range(pockets.slots.size()):
		var sd := pockets.slots[i] as Dictionary
		if sd.is_empty():
			continue
		var iid := String(sd.get("id", ""))
		if seen_ids.has(iid):
			continue
		if museum.can_donate_item(iid, db):
			seen_ids[iid] = true
			out.append({"slot_idx": i, "item_id": iid})
	return out


func _unassessed_count() -> int:
	if pockets == null:
		return 0
	return pockets.count_item("fossil_unassessed")


func _auto_select_donatables() -> void:
	_selected_slots.clear()
	for d in _donatable_slots():
		_selected_slots[int(d["slot_idx"])] = true


func _compute_layout() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	_is_compact = (vs.x <= 760.0 or vs.y <= 480.0)
	var pw := minf(vs.x - 16.0, 508.0 if _is_compact else 760.0)
	var ph := minf(vs.y - 16.0, 332.0 if _is_compact else 486.0)
	var px := roundf((vs.x - pw) * 0.5)
	var py := roundf((vs.y - ph) * 0.5)
	_panel_rect = Rect2(px, py, pw, ph)

	var pad := 10.0 if _is_compact else 16.0
	var hdr_h := 26.0 if _is_compact else 32.0
	var close_w := 26.0 if _is_compact else 32.0
	_close_rect = Rect2(px + pw - pad - close_w, py + pad, close_w, hdr_h - 2.0)

	var foot_h := 30.0 if _is_compact else 36.0
	var foot_y := py + ph - pad - foot_h
	var btn_w := (pw - pad * 2.0 - 12.0) * 0.5
	_assess_rect = Rect2(px + pad, foot_y, btn_w, foot_h)
	_donate_rect = Rect2(px + pad + btn_w + 12.0, foot_y, btn_w, foot_h)

	var strip_y := py + pad + (28.0 if _is_compact else 34.0)
	var has_blurb := not _status_blurb.is_empty()
	var strip_h := ((44.0 if _is_compact else 56.0) if has_blurb else (26.0 if _is_compact else 34.0))
	_strip_rect = Rect2(px + pad, strip_y, pw - pad * 2.0, strip_h)

	var grid_y := _strip_rect.end.y + 8.0
	var grid_h := foot_y - grid_y - 8.0
	_item_cards.clear()
	var list := _donatable_slots()
	var cols := 5 if _is_compact else 6
	var gap := 6.0 if _is_compact else 8.0
	var cw := floorf((pw - pad * 2.0 - 16.0 - gap * float(cols - 1)) / float(cols))
	var ch := 54.0 if _is_compact else 68.0
	var max_rows := maxi(1, int(floor((grid_h - 8.0) / (ch + gap))))
	for idx in range(mini(list.size(), cols * max_rows)):
		var r_i := idx / cols
		var c_i := idx % cols
		_item_cards.append({
			"rect": Rect2(px + pad + 8.0 + float(c_i) * (cw + gap), grid_y + 6.0 + float(r_i) * (ch + gap), cw, ch),
			"slot_idx": int(list[idx]["slot_idx"]),
			"item_id": String(list[idx]["item_id"]),
		})


func _collect_hit_rects() -> Dictionary:
	var hits: Dictionary = {"close": _close_rect}
	if _unassessed_count() > 0:
		hits["assess"] = _assess_rect
	var sel_n := 0
	for k in _selected_slots.keys():
		if bool(_selected_slots[k]):
			sel_n += 1
	if sel_n > 0:
		hits["donate"] = _donate_rect
	for ci in range(_item_cards.size()):
		hits["card_%d" % ci] = _item_cards[ci]["rect"] as Rect2
	return hits


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	_kstate.update(self, event, _collect_hit_rects())
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			close_modal(); accept_event(); return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		var mp := mb.position
		if _close_rect.has_point(mp) or not _panel_rect.has_point(mp):
			close_modal(); accept_event(); return
		if _assess_rect.has_point(mp):
			if _unassessed_count() > 0:
				ValleyPocketUiTheme.play_sfx("confirm", self)
				assess_requested.emit()
			accept_event()
			return
		if _donate_rect.has_point(mp):
			var chosen: Array = []
			for k in _selected_slots.keys():
				if bool(_selected_slots[k]):
					chosen.append(int(k))
			if not chosen.is_empty():
				ValleyPocketUiTheme.play_sfx("confirm", self)
				batch_donate_requested.emit(chosen)
			accept_event()
			return
		for cd in _item_cards:
			if (cd["rect"] as Rect2).has_point(mp):
				var si := int(cd["slot_idx"])
				_selected_slots[si] = not bool(_selected_slots.get(si, false))
				ValleyPocketUiTheme.play_sfx("tab", self)
				queue_redraw()
				accept_event()
				return


func _draw() -> void:
	if not is_open or db == null or museum == null:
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

	# Ultra-Restrained Icon-Led Header (Title + compact fish/bug/fossil icon badges + close)
	M.draw_rainbow_emblem(self, Vector2(px + pad, py + pad + 4.0), 10.0)
	M.draw_icon(self, Vector2(px + pad + 28.0, py + pad + 6.0), "owl", 12)
	var tot := museum.total_donations()
	M.draw_text(self, f, Vector2(px + pad + 44.0, py + pad + (16.0 if _is_compact else 19.0)), "博物帐篷", HORIZONTAL_ALIGNMENT_LEFT, -1, 12 if _is_compact else 16, M.COL_INK_DEEP, true)

	var pill_h := _close_rect.size.y - 2.0
	var pill_w := 46.0 if _is_compact else 54.0
	var rx_p := _close_rect.position.x - 8.0
	for p_item in [
		{"icon": "sparkle", "val": museum.donated_fossils.size()},
		{"icon": "butterfly", "val": museum.donated_bugs.size()},
		{"icon": "fish", "val": museum.donated_fish.size()},
	]:
		rx_p -= pill_w
		M.draw_badge_pill(self, Rect2(rx_p, py + pad + 1.0, pill_w, pill_h), String(p_item["icon"]), "%d" % int(p_item["val"]))
		rx_p -= 5.0

	M.draw_icon_keycap(self, _close_rect, "close", "", "normal", _kstate.is_pressed("close"), _kstate.is_hovered("close"))

	# Upgrade Meter LCD Strip (single clean row; expands only for action result blurb)
	var strip_r := _strip_rect
	M.draw_lcd_screen(self, strip_r, false, true)
	var prog := clampf(float(tot) / float(IsleMuseumScript.HALL_UPGRADE_TARGET), 0.0, 1.0)
	var meter_lbl := "主馆 %d/%d" % [mini(tot, IsleMuseumScript.HALL_UPGRADE_TARGET), IsleMuseumScript.HALL_UPGRADE_TARGET]
	if tot >= IsleMuseumScript.HALL_UPGRADE_TARGET:
		meter_lbl = "主馆就绪"
	var meter_w := 132.0 if _is_compact else 200.0
	if not _status_blurb.is_empty():
		M.draw_text(self, f, Vector2(strip_r.position.x + 8.0, strip_r.position.y + 16.0), M.fit_text_px(_status_blurb, strip_r.size.x - 16.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_INK)
		M.draw_text(self, f, Vector2(strip_r.position.x + 8.0, strip_r.end.y - 9.0), M.fit_text_px(meter_lbl, strip_r.size.x * 0.56, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ACCENT_TEXT)
		M.draw_segmented_meter(self, Rect2(strip_r.end.x - meter_w - 8.0, strip_r.end.y - 18.0, meter_w, 11.0), prog, 10)
	else:
		M.draw_text(self, f, Vector2(strip_r.position.x + 8.0, M.text_baseline_y(strip_r.position.y, strip_r.size.y, 12)), M.fit_text_px(meter_lbl, strip_r.size.x - meter_w - 24.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ACCENT_TEXT)
		M.draw_segmented_meter(self, Rect2(strip_r.end.x - meter_w - 8.0, roundf(strip_r.position.y + (strip_r.size.y - 11.0) * 0.5), meter_w, 11.0), prog, 10)

	# Donatable Grid LCD
	var grid_y := strip_r.end.y + 8.0
	var grid_r := Rect2(px + pad, grid_y, pw - pad * 2.0, _assess_rect.position.y - grid_y - 8.0)
	M.draw_lcd_screen(self, grid_r, false, true)

	if _item_cards.is_empty():
		M.draw_text(self, f, Vector2(grid_r.position.x + 12.0, M.text_baseline_y(grid_r.position.y, grid_r.size.y, 12)), "暂无藏品", HORIZONTAL_ALIGNMENT_CENTER, grid_r.size.x - 24.0, 12, M.COL_SCREEN_DIM)
	else:
		for ci in range(_item_cards.size()):
			var cd := _item_cards[ci]
			var cr := cd["rect"] as Rect2
			var si := int(cd["slot_idx"])
			var iid := String(cd["item_id"])
			var is_sel := bool(_selected_slots.get(si, false))
			var ck := "card_%d" % ci
			var cf := M.draw_keycap(self, cr, "mint" if is_sel else "normal", _kstate.is_pressed(ck), _kstate.is_hovered(ck))
			var th: Texture2D = thumb_baker.get_thumb(iid) if (thumb_baker != null and thumb_baker.has_method("get_thumb")) else null
			if th != null:
				var tsz := floorf(minf(cf.size.x - 6.0, cf.size.y - 16.0))
				draw_texture_rect(th, Rect2(roundf(cf.position.x + (cf.size.x - tsz) * 0.5), roundf(cf.position.y + 2.0), tsz, tsz), false)
			M.draw_led(self, Vector2(cf.end.x - 9.0, cf.position.y + 3.0), is_sel)
			var nm := M.fit_text_px(db.get_item_name(iid), cf.size.x - 6.0, 12)
			M.draw_text(self, f, Vector2(cf.position.x + 2.0, cf.end.y - 3.0), nm, HORIZONTAL_ALIGNMENT_CENTER, cf.size.x - 4.0, 12, M.COL_ON_INK if is_sel else M.COL_INK_DEEP)

	# Bottom buttons: Icon-led Mint Assess + Single Coral Batch Donate CTA
	var un_n := _unassessed_count()
	var a_lbl := ("鉴定 (%d)" % un_n) if un_n > 0 else "无化石"
	M.draw_icon_keycap(self, _assess_rect, "sparkle", a_lbl, "mint" if un_n > 0 else "locked", un_n > 0 and _kstate.is_pressed("assess"), un_n > 0 and _kstate.is_hovered("assess"))

	var sel_n := 0
	for k in _selected_slots.keys():
		if bool(_selected_slots[k]):
			sel_n += 1
	var d_lbl := ("捐赠 (%d)" % sel_n) if sel_n > 0 else "捐赠"
	M.draw_icon_keycap(self, _donate_rect, "owl", d_lbl, "coral" if sel_n > 0 else "locked", sel_n > 0 and _kstate.is_pressed("donate"), sel_n > 0 and _kstate.is_hovered("donate"))
