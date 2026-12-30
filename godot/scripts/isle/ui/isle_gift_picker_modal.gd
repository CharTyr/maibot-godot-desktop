extends Control
class_name IsleGiftPickerModal
## Carbon's Dual-Res (1320x828: 612x392; 540x360: 496x324) Gift Picker & Ribbon Wrapping Modal.
## 10x4 all-in-one pocket grid (zero scrollbar!), 3D baked item thumbnails, Coral-Gold 14x14 pixel ribbon bow
## on wrapped items, one-click auto-wrap toggle if wrapping_paper is in pockets, single Coral CTA!

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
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
var _tier: int = M.TIER_DESKTOP
var _selected_slot: int = -1
var _auto_wrap: bool = false
var _hint_msg: String = ""
var _hint_until_ms: int = 0
var _kstate: M.KeycapState = M.KeycapState.new()

var _panel_rect: Rect2 = Rect2()
var _close_rect: Rect2 = Rect2()
var _lcd_rect: Rect2 = Rect2()
var _wrap_rect: Rect2 = Rect2()
var _cta_rect: Rect2 = Rect2()
var _slot_rects: Array[Rect2] = []
var _pockets_has_peek: int = -1
var _giftable_mask: PackedByteArray = PackedByteArray()
var _any_giftable: bool = false
var _has_wrapping_paper: bool = false
var _hit_rects_cache: Dictionary = {}
var _hit_rects_dirty: bool = true
var _layout_dirty: bool = true
var _layout_vp_size: Vector2 = Vector2(-1.0, -1.0)


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	set_process(false)
	resized.connect(_on_resized)


func _on_resized() -> void:
	if is_open:
		_layout_dirty = true
		_compute_layout()
		queue_redraw()


func setup(p_db: IsleContentDBScript, p_pockets: IslePocketsScript, p_baker: Variant = null) -> void:
	db = p_db
	pockets = p_pockets
	_pockets_has_peek = -1
	thumb_baker = p_baker


func _peek_slot(idx: int) -> Dictionary:
	if pockets == null:
		return {}
	if _pockets_has_peek < 0:
		_pockets_has_peek = 1 if pockets.has_method("peek_slot") else 0
	if _pockets_has_peek == 1:
		return pockets.call("peek_slot", idx) as Dictionary
	return pockets.get_slot(idx)


func _rebuild_giftable_cache() -> void:
	_any_giftable = false
	_has_wrapping_paper = false
	var cap := pockets.capacity if pockets != null else 0
	_giftable_mask.resize(cap)
	for i in range(cap):
		var st := _peek_slot(i)
		var g := 0
		if not st.is_empty():
			var iid := String(st.get("id", ""))
			if iid == "wrapping_paper":
				if not pockets.is_slot_locked(i):
					_has_wrapping_paper = true
			elif not pockets.is_slot_protected(i, true) and not iid.is_empty() and iid not in ["camp_tent_kit", "partner_cabin_kit", "harbor_pass"] and not iid.begins_with("bells_bag") and (db == null or db.get_item_category(iid) != "bells_bag"):
				g = 1
				_any_giftable = true
		_giftable_mask[i] = g
	_hit_rects_dirty = true


func open_for_villager(vid: String, disp_name: String) -> void:
	target_vid = vid
	target_name = disp_name
	is_open = true
	visible = true
	_selected_slot = -1
	_auto_wrap = false
	_hint_msg = ""
	_hint_until_ms = 0
	_kstate.reset(self)
	_rebuild_giftable_cache()
	if pockets != null:
		for i in range(pockets.capacity):
			if _is_slot_giftable(i):
				_selected_slot = i
				break
	_layout_dirty = true
	_compute_layout()
	IsleMotionScript.animate_modal_open(self)
	ValleyPocketUiTheme.play_sfx("open", self)
	queue_redraw()


func close_modal() -> void:
	if not is_open:
		return
	is_open = false
	_slot_rects.clear()
	_hit_rects_cache.clear()
	_hit_rects_dirty = true
	_kstate.reset(self)
	IsleMotionScript.animate_modal_close(self, func() -> void:
		closed.emit()
	)


func get_panel_rect() -> Rect2:
	_compute_layout()
	return _panel_rect


func _is_slot_giftable(idx: int) -> bool:
	if pockets == null or idx < 0 or idx >= pockets.capacity:
		return false
	if idx < _giftable_mask.size():
		return _giftable_mask[idx] != 0
	if pockets.is_slot_protected(idx, true):
		return false
	var st := _peek_slot(idx)
	if st.is_empty():
		return false
	var iid := String(st.get("id", ""))
	if iid.is_empty() or iid in ["camp_tent_kit", "partner_cabin_kit", "wrapping_paper", "harbor_pass"] or iid.begins_with("bells_bag"):
		return false
	if db != null and db.get_item_category(iid) == "bells_bag":
		return false
	return true


func _compute_layout() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	_tier = M.ui_tier(vs)
	_is_compact = (_tier == M.TIER_TINY)
	var is_large := (_tier == M.TIER_DESKTOP and vs.x >= 760.0 and vs.y >= 460.0)
	var cap := pockets.capacity if pockets != null else 20
	var rows := clampi(int(ceil(float(cap) / 10.0)), 2, 4)
	var pw: float = minf(vs.x - 16.0, 504.0 if _is_compact else (556.0 if not is_large else 612.0))
	var pad := 10.0 if not is_large else 16.0
	var mod_hdr_h := 36.0 if not is_large else M.SP_48
	var groove_clear := 6.0 if _tier != M.TIER_DESKTOP else 8.0
	var top_h := mod_hdr_h + 2.0 + groove_clear
	var foot_h := 26.0 if not is_large else 34.0
	var sw := 42.0 if _is_compact else (46.0 if not is_large else 48.0)
	var sh := 39.0 if _is_compact else (44.0 if not is_large else 48.0)
	var gap := 3.0 if _is_compact else (4.0 if not is_large else 5.0)
	var gh := float(rows) * sh + float(rows - 1) * gap
	var ph: float = minf(vs.y - 16.0, top_h + foot_h + gh + pad * 2.0 + 28.0)
	var px := roundf((vs.x - pw) * 0.5)
	var py := roundf((vs.y - ph) * 0.5)
	_panel_rect = Rect2(px, py, pw, ph)
	var cw := 26.0 if _is_compact else (28.0 if not is_large else 32.0)
	var ch := 24.0 if not is_large else 30.0
	_close_rect = Rect2(px + pw - pad - cw, roundf(py + (mod_hdr_h - ch) * 0.5), cw, ch)

	var top_y := py + top_h
	var foot_y := py + ph - pad - foot_h
	_lcd_rect = Rect2(px + pad, top_y, pw - pad * 2.0, foot_y - top_y - (8.0 if not is_large else 12.0))

	var cta_w := 88.0 if _is_compact else (96.0 if not is_large else 112.0)
	_cta_rect = Rect2(px + pw - pad - cta_w, foot_y, cta_w, foot_h)
	var wrap_w := 88.0 if _is_compact else (96.0 if not is_large else 108.0)
	_wrap_rect = Rect2(_cta_rect.position.x - wrap_w - 6.0, foot_y, wrap_w, foot_h)

	# Show unlocked pocket rows cleanly centered inside _lcd_rect
	_slot_rects.clear()
	sw = minf(sw, floorf((_lcd_rect.size.x - M.SP_8 - 9.0 * gap) / 10.0))
	sh = minf(sh, floorf((_lcd_rect.size.y - M.SP_8 - float(rows - 1) * gap) / float(rows)))
	gh = float(rows) * sh + float(rows - 1) * gap
	var gw := 10.0 * sw + 9.0 * gap
	var gx0 := roundf(_lcd_rect.position.x + (_lcd_rect.size.x - gw) * 0.5)
	var gy0 := roundf(_lcd_rect.position.y + (_lcd_rect.size.y - gh) * 0.5)
	for i in range(rows * 10):
		var c := i % 10
		var r := i / 10
		_slot_rects.append(Rect2(gx0 + float(c) * (sw + gap), gy0 + float(r) * (sh + gap), sw, sh))
	_layout_dirty = false
	_layout_vp_size = vs
	_hit_rects_dirty = true


func _collect_hit_rects() -> Dictionary:
	if not _hit_rects_dirty:
		return _hit_rects_cache
	_hit_rects_cache.clear()
	_hit_rects_cache["close"] = _close_rect
	if _can_auto_wrap_selected():
		_hit_rects_cache["wrap"] = _wrap_rect
	if _is_slot_giftable(_selected_slot):
		_hit_rects_cache["cta"] = _cta_rect
	for i in range(_slot_rects.size()):
		if _is_slot_giftable(i):
			_hit_rects_cache["slot_%d" % i] = _slot_rects[i]
	_hit_rects_dirty = false
	return _hit_rects_cache


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	_kstate.update(self, event, _collect_hit_rects())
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
			if _slot_rects[i].has_point(mp):
				if _is_slot_giftable(i):
					_selected_slot = i
					_hit_rects_dirty = true
					_hint_msg = ""
					_hint_until_ms = 0
					ValleyPocketUiTheme.play_sfx("tab", self)
					queue_redraw()
					accept_event()
					return
				elif pockets != null and i < pockets.capacity and not _peek_slot(i).is_empty():
					ValleyPocketUiTheme.play_sfx("deny", self)
					if pockets.is_slot_locked(i):
						_hint_msg = "已锁定 · 不可赠礼"
					elif i == pockets.equipped_slot:
						_hint_msg = "装备中 · 不可赠礼"
					else:
						_hint_msg = "此物品不可赠礼"
					_hint_until_ms = Time.get_ticks_msec() + 2200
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
	if pockets == null or not _has_wrapping_paper or not _is_slot_giftable(_selected_slot):
		return false
	var st := _peek_slot(_selected_slot)
	var meta := st.get("meta", {}) as Dictionary
	if bool(meta.get("wrapped", false)):
		return false
	return pockets.count_unlocked_item("wrapping_paper") >= 1


func _draw_ribbon_badge(top_right: Vector2) -> void:
	## Crisp stepped rounded 14x14 pixel Coral-Gold ribbon bow badge
	var x := roundf(top_right.x - 15.0)
	var y := roundf(top_right.y + 1.0)
	M._draw_round_box(self, Rect2(x, y, 14.0, 14.0), Color("#E45B49"), M.COL_LINE, 1, 3)
	draw_rect(Rect2(x + 5.0, y + 1.0, 4.0, 12.0), Color("#F4C458"), true)
	draw_rect(Rect2(x + 1.0, y + 5.0, 12.0, 4.0), Color("#F4C458"), true)


func _draw() -> void:
	if not is_open:
		return
	if _layout_dirty or _layout_vp_size != size:
		_compute_layout()
	var f := M.get_body_font()
	if f == null:
		return
	var is_large := (_tier == M.TIER_DESKTOP and size.x >= 760.0 and size.y >= 460.0)

	draw_rect(Rect2(Vector2.ZERO, size), M.COL_BACKDROP, true)
	M.draw_chassis(self, _panel_rect, true, M.COL_PANEL)
	var title_s := "送给 %s" % target_name
	M.draw_module_header(self, _panel_rect, title_s, f, not is_large, _close_rect.position.x - 10.0, true, is_large)
	M.draw_icon_keycap(self, _close_rect, "close", "", "normal", _kstate.is_pressed("close"), _kstate.is_hovered("close"))

	M.draw_lcd_screen(self, _lcd_rect, false, true)
	var cap := pockets.capacity if pockets != null else 20
	var any_occ := false
	for ci in range(cap):
		if pockets != null and not _peek_slot(ci).is_empty():
			any_occ = true
			break
	if not any_occ:
		M.draw_empty_state(self, _lcd_rect, "gift", "暂无可赠物品", "")
	else:
		for i in range(_slot_rects.size()):
			var sr := _slot_rects[i]
			var locked := (i >= cap)
			if locked:
				M._draw_round_box(self, sr, Color("#DDD6C4"), Color("#C4BCA8"), 1, 5)
				continue
			var st := _peek_slot(i)
			var occ := not st.is_empty()
			var giftable := _is_slot_giftable(i)
			var is_item_locked := occ and pockets != null and pockets.is_slot_locked(i)
			var is_eq := occ and pockets != null and i == pockets.equipped_slot
			var is_sel := (i == _selected_slot)
			var wrapped := occ and bool((st.get("meta", {}) as Dictionary).get("wrapped", false))
			var sk := "slot_%d" % i
			var is_hov := giftable and _kstate.is_hovered(sk)
			var is_prs := giftable and _kstate.is_pressed(sk)

			var face: Rect2
			if wrapped and not is_sel and giftable:
				face = M.draw_tinted_keycap(self, sr, Color("#FFF6DF"), is_prs, is_hov)
			else:
				face = M.draw_slot_keytile(self, sr, is_sel, is_eq, is_hov, occ and giftable)
			if is_item_locked:
				M._draw_round_box(self, face.grow(-0.5), Color(0.95, 0.77, 0.30, 0.14), Color("#C98E2B"), 1, 5)
			if is_sel:
				M.draw_focus_brackets(self, sr, 0.0, M.COL_HOT)
			if occ:
				var iid := String(st.get("id", ""))
				var var_s := String(st.get("variant", ""))
				var tex: Texture2D = thumb_baker.call("get_thumb", iid, var_s) as Texture2D if (thumb_baker != null and thumb_baker.has_method("get_thumb")) else null
				if tex != null:
					M.draw_pixel_thumb(self, tex, face.grow(-1.0), Color(1, 1, 1, 1.0 if giftable else 0.40))
				else:
					var ic := M.get_duotone_icon(String(db.get_item(iid).get("icon", "leaf_item")) if db != null else "leaf_item", 12, not giftable)
					if ic != null:
						draw_texture(ic, Vector2(roundf(face.position.x + (face.size.x - 12.0) * 0.5), roundf(face.position.y + (face.size.y - 12.0) * 0.5)))
				var qty := int(st.get("qty", 1))
				if qty > 1:
					M.draw_text(self, f, Vector2(face.end.x - 20.0, face.end.y - 2.0), str(qty), HORIZONTAL_ALIGNMENT_RIGHT, 18.0, 12, M.COL_INK_DEEP if giftable else M.COL_SCREEN_DIM)
				if is_eq:
					M.draw_led(self, Vector2(roundf(face.position.x + 2.0), roundf(face.position.y + 2.0)), true)
				if is_item_locked:
					var lbx := roundf(face.position.x + 1.0)
					var lby := roundf(face.end.y - 15.0) if is_eq else roundf(face.position.y + 1.0)
					M._draw_round_box(self, Rect2(lbx, lby, 14.0, 14.0), Color("#FDF2CF"), Color("#9E6E22"), 1, 4)
					var l_ic := M.get_duotone_icon("lock", 12, false)
					if l_ic != null:
						draw_texture(l_ic, Vector2(lbx + 1.0, lby + 1.0))
				if wrapped or (is_sel and _auto_wrap):
					_draw_ribbon_badge(Vector2(sr.end.x, sr.position.y))

	# Footer: Selected item label + Auto-wrap toggle + Single Coral CTA
	var sel_st := _peek_slot(_selected_slot) if _selected_slot >= 0 else {}
	var sel_name := db.get_item_name(String(sel_st.get("id", ""))) if (not sel_st.is_empty() and db != null) else ""
	var already_wrapped := not sel_st.is_empty() and bool((sel_st.get("meta", {}) as Dictionary).get("wrapped", false))
	var can_wrap := _can_auto_wrap_selected()
	var show_wrap_ctrl := already_wrapped or can_wrap
	var info_right := _wrap_rect.position.x if show_wrap_ctrl else _cta_rect.position.x
	var info_w := info_right - _lcd_rect.position.x - 8.0
	var show_hint := (not _hint_msg.is_empty()) and Time.get_ticks_msec() <= _hint_until_ms
	if show_hint and info_w >= 64.0:
		M.draw_badge_pill(self, Rect2(_lcd_rect.position.x, _cta_rect.position.y, info_w, _cta_rect.size.y), "lock", _hint_msg, Color("#FDF2CF"), Color("#C98E2B"), Color("#7A5314"))
	elif not sel_name.is_empty() and info_w >= 64.0:
		M.draw_badge_pill(self, Rect2(_lcd_rect.position.x, _cta_rect.position.y, info_w, _cta_rect.size.y), "gift", sel_name, Color("#F3EFE2"), M.COL_RULE, M.COL_INK_DEEP)
	elif any_occ and info_w >= 64.0:
		M.draw_badge_pill(self, Rect2(_lcd_rect.position.x, _cta_rect.position.y, info_w, _cta_rect.size.y), "lock", "口袋物品已锁定或装备中", Color("#F3EFE2"), M.COL_RULE, M.COL_SCREEN_DIM)

	if already_wrapped:
		M.draw_badge_pill(self, _wrap_rect, "sparkle", "已包装", Color("#FFF6DF"), M.COL_GOLD, Color("#5F4820"))
	elif can_wrap:
		M.draw_icon_keycap(self, _wrap_rect, "gift", "包装纸", "mint" if _auto_wrap else "normal", _kstate.is_pressed("wrap"), _kstate.is_hovered("wrap"))

	var can_give := _is_slot_giftable(_selected_slot)
	M.draw_icon_keycap(self, _cta_rect, "heart", "赠送", "coral" if can_give else "locked", can_give and _kstate.is_pressed("cta"), can_give and _kstate.is_hovered("cta"))
