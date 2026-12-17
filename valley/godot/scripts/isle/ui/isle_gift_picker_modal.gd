extends Control
class_name IsleGiftPickerModal
## Carbon's Dual-Res (1320x828: 612x392; 540x360: 496x324) Gift Picker & Ribbon Wrapping Modal.
## 10x4 all-in-one pocket grid (zero scrollbar!), 3D baked item thumbnails, Coral-Gold 14x14 pixel ribbon bow
## on wrapped items, one-click auto-wrap toggle if wrapping_paper is in pockets, single Coral CTA!

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")

signal gift_confirmed(vid: String, pocket_slot: int, auto_wrap: bool)
signal closed()

var db: IsleContentDBScript
var pockets: IslePocketsScript
var thumb_baker: Variant = null

var is_open: bool = false
var target_vid: String = ""
var target_name: String = ""
var _is_compact: bool = false
var _selected_slot: int = -1
var _auto_wrap: bool = false

var _panel_rect: Rect2 = Rect2()
var _close_rect: Rect2 = Rect2()
var _lcd_rect: Rect2 = Rect2()
var _wrap_rect: Rect2 = Rect2()
var _cta_rect: Rect2 = Rect2()
var _slot_rects: Array[Rect2] = []


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


func setup(p_db: IsleContentDBScript, p_pockets: IslePocketsScript, p_baker: Variant = null) -> void:
	db = p_db
	pockets = p_pockets
	thumb_baker = p_baker


func open_for_villager(vid: String, disp_name: String) -> void:
	target_vid = vid
	target_name = disp_name
	is_open = true
	visible = true
	_selected_slot = -1
	_auto_wrap = false
	if pockets != null:
		for i in range(pockets.capacity):
			if _is_slot_giftable(i):
				_selected_slot = i
				break
	_compute_layout()
	ValleyPocketUiTheme.play_sfx("open", self)
	queue_redraw()


func close_modal() -> void:
	if not is_open:
		return
	is_open = false
	visible = false
	closed.emit()


func get_panel_rect() -> Rect2:
	_compute_layout()
	return _panel_rect


func _is_slot_giftable(idx: int) -> bool:
	if pockets == null or idx < 0 or idx >= pockets.capacity:
		return false
	var st := pockets.get_slot(idx)
	if st.is_empty():
		return false
	var iid := String(st.get("id", ""))
	if iid.is_empty() or iid == "camp_tent_kit" or iid == "wrapping_paper":
		return false
	return true


func _compute_layout() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	_is_compact = (vs.x <= 760.0 or vs.y <= 480.0)
	var pw := 496.0 if _is_compact else 612.0
	var ph := 324.0 if _is_compact else 392.0
	var px := roundf((vs.x - pw) * 0.5)
	var py := roundf((vs.y - ph) * 0.5) if _is_compact else roundf(vs.y * 0.5 - ph * 0.5 + 24.0)
	_panel_rect = Rect2(px, py, pw, ph)
	var pad := 10.0 if _is_compact else 16.0
	var cw := 26.0 if _is_compact else 32.0
	var ch := 24.0 if _is_compact else 30.0
	_close_rect = Rect2(px + pw - pad - cw, py + (6.0 if _is_compact else 10.0), cw, ch)

	var top_y := py + (40.0 if _is_compact else 56.0)
	var foot_h := 28.0 if _is_compact else 36.0
	var foot_y := py + ph - pad - foot_h
	_lcd_rect = Rect2(px + pad, top_y, pw - pad * 2.0, foot_y - top_y - (8.0 if _is_compact else 12.0))

	var cta_w := 112.0 if _is_compact else 148.0
	_cta_rect = Rect2(px + pw - pad - cta_w, foot_y, cta_w, foot_h)
	var wrap_w := 118.0 if _is_compact else 184.0
	_wrap_rect = Rect2(_cta_rect.position.x - wrap_w - 8.0, foot_y, wrap_w, foot_h)

	# 10x4 pocket grid cleanly centered inside _lcd_rect
	_slot_rects.clear()
	var sw := 42.0 if _is_compact else 48.0
	var sh := 39.0 if _is_compact else 48.0
	var gap := 3.0 if _is_compact else 5.0
	var gw := 10.0 * sw + 9.0 * gap
	var gh := 4.0 * sh + 3.0 * gap
	var gx0 := roundf(_lcd_rect.position.x + (_lcd_rect.size.x - gw) * 0.5)
	var gy0 := roundf(_lcd_rect.position.y + (_lcd_rect.size.y - gh) * 0.5)
	for i in range(40):
		var c := i % 10
		var r := i / 10
		_slot_rects.append(Rect2(gx0 + float(c) * (sw + gap), gy0 + float(r) * (sh + gap), sw, sh))


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			close_modal()
			accept_event()
			return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		var mp := mb.position
		if _close_rect.has_point(mp) or not _panel_rect.has_point(mp):
			ValleyPocketUiTheme.play_sfx("close", self)
			close_modal()
			accept_event()
			return
		for i in range(_slot_rects.size()):
			if _slot_rects[i].has_point(mp) and _is_slot_giftable(i):
				_selected_slot = i
				ValleyPocketUiTheme.play_sfx("tab", self)
				queue_redraw()
				accept_event()
				return
		if _wrap_rect.has_point(mp) and _can_auto_wrap_selected():
			_auto_wrap = not _auto_wrap
			ValleyPocketUiTheme.play_sfx("tab", self)
			queue_redraw()
			accept_event()
			return
		if _cta_rect.has_point(mp) and _is_slot_giftable(_selected_slot):
			ValleyPocketUiTheme.play_sfx("confirm", self)
			var vid := target_vid
			var sl := _selected_slot
			var aw := _auto_wrap and _can_auto_wrap_selected()
			close_modal()
			gift_confirmed.emit(vid, sl, aw)
			accept_event()
			return


func _can_auto_wrap_selected() -> bool:
	if pockets == null or not _is_slot_giftable(_selected_slot):
		return false
	var st := pockets.get_slot(_selected_slot)
	var meta := st.get("meta", {}) as Dictionary
	if bool(meta.get("wrapped", false)):
		return false
	return pockets.count_item("wrapping_paper") >= 1


func _draw_ribbon_badge(top_right: Vector2) -> void:
	## Carbon's crisp 14x14 pixel Coral-Gold ribbon bow badge (#E45B49 + #F4C458 + #5A544A outline)
	var x := roundf(top_right.x - 15.0)
	var y := roundf(top_right.y + 1.0)
	draw_rect(Rect2(x, y, 14.0, 14.0), M.COL_LINE, true)
	draw_rect(Rect2(x + 1.0, y + 1.0, 12.0, 12.0), Color("#E45B49"), true)
	draw_rect(Rect2(x + 5.0, y + 1.0, 4.0, 12.0), Color("#F4C458"), true)
	draw_rect(Rect2(x + 1.0, y + 5.0, 12.0, 4.0), Color("#F4C458"), true)


func _draw() -> void:
	if not is_open:
		return
	_compute_layout()
	var f := M.get_body_font()
	if f == null:
		return

	draw_rect(Rect2(Vector2.ZERO, size), M.COL_BACKDROP, true)
	M.draw_chassis(self, _panel_rect, true, M.COL_PANEL)
	var title_s := "赠送给 %s" % target_name if _is_compact else "挑选一份心意送给「%s」" % target_name
	M.draw_module_header(self, _panel_rect, title_s, f, _is_compact, _close_rect.position.x - 10.0, true, not _is_compact)
	M.draw_icon_keycap(self, _close_rect, "close", "", "normal")

	M.draw_lcd_screen(self, _lcd_rect, false, true)
	var cap := pockets.capacity if pockets != null else 20
	for i in range(40):
		var sr := _slot_rects[i]
		var locked := (i >= cap)
		var st := pockets.get_slot(i) if (pockets != null and not locked) else {}
		var occ := not st.is_empty()
		var giftable := _is_slot_giftable(i)
		var is_sel := (i == _selected_slot)
		var wrapped := occ and bool((st.get("meta", {}) as Dictionary).get("wrapped", false))

		var face := M.draw_slot_keytile(self, sr, is_sel, false, false, occ and giftable)
		if wrapped and not is_sel:
			draw_rect(face, Color("#FFF6DF"), true)
		if occ:
			var iid := String(st.get("id", ""))
			var var_s := String(st.get("variant", ""))
			var tex: Texture2D = thumb_baker.call("get_thumb", iid, var_s) as Texture2D if (thumb_baker != null and thumb_baker.has_method("get_thumb")) else null
			var tsz := 28.0 if _is_compact else 34.0
			var tr := Rect2(roundf(face.position.x + (face.size.x - tsz) * 0.5), roundf(face.position.y + (face.size.y - tsz) * 0.5), tsz, tsz)
			if tex != null:
				draw_texture_rect(tex, tr, false, Color(1, 1, 1, 1.0 if giftable else 0.40))
			else:
				var ic := M.get_duotone_icon(String(db.get_item(iid).get("icon", "leaf_item")) if db != null else "leaf_item", 12, not giftable)
				if ic != null:
					draw_texture(ic, Vector2(roundf(face.position.x + (face.size.x - 12.0) * 0.5), roundf(face.position.y + (face.size.y - 12.0) * 0.5)))
			var qty := int(st.get("qty", 1))
			if qty > 1:
				M.draw_text(self, f, Vector2(face.end.x - 20.0, face.end.y - 2.0), str(qty), HORIZONTAL_ALIGNMENT_RIGHT, 18.0, 12, M.COL_INK_DEEP)
			if wrapped or (is_sel and _auto_wrap):
				_draw_ribbon_badge(Vector2(sr.end.x, sr.position.y))

	# Footer: Selected item label + Auto-wrap toggle + Single Coral CTA
	var sel_st := pockets.get_slot(_selected_slot) if (pockets != null and _selected_slot >= 0) else {}
	var sel_name := db.get_item_name(String(sel_st.get("id", ""))) if (not sel_st.is_empty() and db != null) else "请选择礼物"
	var already_wrapped := not sel_st.is_empty() and bool((sel_st.get("meta", {}) as Dictionary).get("wrapped", false))
	var info_w := _wrap_rect.position.x - _lcd_rect.position.x - 8.0
	M.draw_badge_pill(self, Rect2(_lcd_rect.position.x, _cta_rect.position.y, info_w, _cta_rect.size.y), "gift", sel_name, Color("#F3EFE2"), M.COL_RULE, M.COL_INK_DEEP)

	if already_wrapped:
		M.draw_badge_pill(self, _wrap_rect, "sparkle", "已系丝带 · 心意加倍" if not _is_compact else "已系丝带", Color("#FFF6DF"), M.COL_GOLD, Color("#5F4820"))
	elif _can_auto_wrap_selected():
		var w_lbl := "丝带包装" if _is_compact else "系上包装纸 (+1好感)"
		M.draw_icon_keycap(self, _wrap_rect, "gift", w_lbl, "mint" if _auto_wrap else "normal", _auto_wrap)
	else:
		M.draw_badge_pill(self, _wrap_rect, "gift", "无包装纸" if _is_compact else "商店可购包装纸", Color("#F0ECE0"), M.COL_RULE, M.COL_SCREEN_DIM)

	M.draw_icon_keycap(self, _cta_rect, "heart", "双手递出", "coral" if _is_slot_giftable(_selected_slot) else "locked")
