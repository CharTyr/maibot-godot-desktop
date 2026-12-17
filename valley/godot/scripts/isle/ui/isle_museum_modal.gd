extends Control
class_name IsleMuseumModal
## Cozy Rounded MaiBot Millennium Curator Moyu (墨羽) Counter Modal.
## Supports one-click batch fossil assessment (with Moyu's science blurbs!)
## and multi-select batch donation of Fish, Bugs, and Assessed Fossils with real 3D thumbnails.
## Zero overflow at 1320x828 and 540x360, single Coral primary CTA.

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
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
var _status_blurb: String = "呼呼～请把未鉴定的化石或新发现的藏品交给我墨羽吧！"
var _is_compact: bool = false

var _panel_rect: Rect2 = Rect2()
var _close_rect: Rect2 = Rect2()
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
	if not custom_blurb.is_empty():
		_status_blurb = custom_blurb
	else:
		_status_blurb = "呼呼～欢迎来到晴风博物帐篷！请勾选要捐赠的新藏品，或先让我鉴定化石。"
	_auto_select_donatables()
	_compute_layout()
	ValleyPocketUiTheme.play_sfx("open", self)
	queue_redraw()


func close_modal() -> void:
	if not is_open:
		return
	is_open = false
	visible = false
	closed.emit()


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
	var pw := 508.0 if _is_compact else 760.0
	var ph := 332.0 if _is_compact else 486.0
	var px := roundf((vs.x - pw) * 0.5)
	var py := roundf((vs.y - ph) * 0.5)
	_panel_rect = Rect2(px, py, pw, ph)

	var pad := 10.0 if _is_compact else 16.0
	var hdr_h := 26.0 if _is_compact else 32.0
	_close_rect = Rect2(px + pw - pad - (52.0 if _is_compact else 64.0), py + pad, 52.0 if _is_compact else 64.0, hdr_h - 2.0)

	var foot_h := 30.0 if _is_compact else 36.0
	var foot_y := py + ph - pad - foot_h
	var btn_w := (pw - pad * 2.0 - 12.0) * 0.5
	_assess_rect = Rect2(px + pad, foot_y, btn_w, foot_h)
	_donate_rect = Rect2(px + pad + btn_w + 12.0, foot_y, btn_w, foot_h)

	var grid_y := py + pad + hdr_h + (54.0 if _is_compact else 72.0)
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


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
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
				assess_requested.emit()
			accept_event()
			return
		if _donate_rect.has_point(mp):
			var chosen: Array = []
			for k in _selected_slots.keys():
				if bool(_selected_slots[k]):
					chosen.append(int(k))
			if not chosen.is_empty():
				batch_donate_requested.emit(chosen)
			accept_event()
			return
		for cd in _item_cards:
			if (cd["rect"] as Rect2).has_point(mp):
				var si := int(cd["slot_idx"])
				_selected_slots[si] = not bool(_selected_slots.get(si, false))
				ValleyPocketUiTheme.play_sfx("hover", self)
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

	# Header
	M.draw_rainbow_emblem(self, Vector2(px + pad, py + pad + 4.0), 10.0)
	var icon_book := M.get_duotone_icon("book", 12)
	draw_texture_rect(icon_book, Rect2(px + pad + 32.0, py + pad + 6.0, 12.0, 12.0), false)
	var tot := museum.total_donations()
	var hdr_s := "馆长墨羽 · 馆藏 %d 件（鱼%d / 虫%d / 化石%d）" % [tot, museum.donated_fish.size(), museum.donated_bugs.size(), museum.donated_fossils.size()]
	draw_string(f, Vector2(px + pad + 48.0, py + pad + 16.0), hdr_s, HORIZONTAL_ALIGNMENT_LEFT, pw - pad * 2.0 - 116.0, 12, M.COL_INK_DEEP)

	var clf := M.draw_keycap(self, _close_rect, "neutral", false, false)
	draw_string(f, Vector2(clf.position.x, clf.position.y + 13.0), "关闭", HORIZONTAL_ALIGNMENT_CENTER, clf.size.x, 12, M.COL_INK)

	# Curator Blurb & Upgrade Meter LCD Strip
	var strip_y := py + pad + (28.0 if _is_compact else 34.0)
	var strip_h := 44.0 if _is_compact else 58.0
	var strip_r := Rect2(px + pad, strip_y, pw - pad * 2.0, strip_h)
	M.draw_lcd_screen(self, strip_r, false, true)
	draw_string(f, Vector2(strip_r.position.x + 8.0, strip_r.position.y + 16.0), _status_blurb, HORIZONTAL_ALIGNMENT_LEFT, strip_r.size.x - 16.0, 12, M.COL_SCREEN_INK)
	var prog := clampf(float(tot) / float(IsleMuseumScript.HALL_UPGRADE_TARGET), 0.0, 1.0)
	var meter_lbl := "主馆筹建进度：%d / %d" % [mini(tot, IsleMuseumScript.HALL_UPGRADE_TARGET), IsleMuseumScript.HALL_UPGRADE_TARGET]
	if tot >= IsleMuseumScript.HALL_UPGRADE_TARGET:
		meter_lbl = "已达成 15 件馆藏！随时准备兴建宏伟博物馆主馆"
	draw_string(f, Vector2(strip_r.position.x + 8.0, strip_r.end.y - 9.0), meter_lbl, HORIZONTAL_ALIGNMENT_LEFT, strip_r.size.x * 0.58, 12, M.COL_ACCENT_TEXT)
	M.draw_segmented_meter(self, Rect2(strip_r.end.x - (140.0 if _is_compact else 210.0), strip_r.end.y - 18.0, 132.0 if _is_compact else 200.0, 11.0), prog, 10)

	# Donatable Grid LCD
	var grid_y := strip_r.end.y + 8.0
	var grid_r := Rect2(px + pad, grid_y, pw - pad * 2.0, _assess_rect.position.y - grid_y - 8.0)
	M.draw_lcd_screen(self, grid_r, false, true)

	if _item_cards.is_empty():
		draw_string(f, Vector2(grid_r.position.x + 12.0, roundf(grid_r.position.y + grid_r.size.y * 0.52)), "口袋中暂无尚未捐赠的新生物或已鉴定化石", HORIZONTAL_ALIGNMENT_CENTER, grid_r.size.x - 24.0, 12, M.COL_SCREEN_DIM)
	else:
		for cd in _item_cards:
			var cr := cd["rect"] as Rect2
			var si := int(cd["slot_idx"])
			var iid := String(cd["item_id"])
			var is_sel := bool(_selected_slots.get(si, false))
			var cf := M.draw_keycap(self, cr, "mint" if is_sel else "neutral", false, false)
			var th: Texture2D = thumb_baker.get_thumb(iid) if (thumb_baker != null and thumb_baker.has_method("get_thumb")) else null
			if th != null:
				var tsz := minf(32.0, minf(cf.size.x - 6.0, cf.size.y - 16.0))
				draw_texture_rect(th, Rect2(roundf(cf.position.x + (cf.size.x - tsz) * 0.5), roundf(cf.position.y + 2.0), tsz, tsz), false)
			M.draw_led(self, Vector2(cf.end.x - 9.0, cf.position.y + 3.0), is_sel)
			var nm := db.get_item_name(iid)
			if nm.length() > 5:
				nm = nm.substr(0, 5)
			draw_string(f, Vector2(cf.position.x + 2.0, cf.end.y - 3.0), nm, HORIZONTAL_ALIGNMENT_CENTER, cf.size.x - 4.0, 12, M.COL_ON_INK if is_sel else M.COL_INK_DEEP)

	# Bottom buttons: Neutral/Mint Assess + Single Coral Batch Donate CTA
	var un_n := _unassessed_count()
	var af := M.draw_keycap(self, _assess_rect, "mint" if un_n > 0 else "neutral", false, false)
	var a_lbl := ("批量鉴定化石 (%d)" % un_n) if un_n > 0 else "暂无未鉴定化石"
	draw_string(f, Vector2(af.position.x, af.position.y + (15.0 if _is_compact else 18.0)), a_lbl, HORIZONTAL_ALIGNMENT_CENTER, af.size.x, 12, M.COL_ON_INK if un_n > 0 else M.COL_SCREEN_DIM)

	var sel_n := 0
	for k in _selected_slots.keys():
		if bool(_selected_slots[k]):
			sel_n += 1
	var df := M.draw_keycap(self, _donate_rect, "coral" if sel_n > 0 else "neutral", false, false)
	var d_lbl := ("批量捐赠 (%d 件)" % sel_n) if sel_n > 0 else "请勾选藏品"
	draw_string(f, Vector2(df.position.x, df.position.y + (15.0 if _is_compact else 18.0)), d_lbl, HORIZONTAL_ALIGNMENT_CENTER, df.size.x, 12, M.COL_HOT_INK if sel_n > 0 else M.COL_SCREEN_DIM)
