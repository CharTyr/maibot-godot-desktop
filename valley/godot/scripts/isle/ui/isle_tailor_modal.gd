extends Control
class_name IsleTailorModal
## Cozy Rounded MaiBot Millennium Fitting Room & Home Wardrobe Modal (Carbon M5 §4.1).
## Supports TWO modes:
##   - "shop": 云锦衣坊试衣间 (multi-slot try-on cart up to 6 items + batch checkout into closet!)
##   - "wardrobe": 我的家用衣柜 (zero-cost outfit change, optional slot unequip & owned dye switching!)
## Strictly <= 2 container layers, 1 Coral CTA, integer-scaled ValleyCharacterMaker live preview
## using the player's real base_recipe, unified Millennium pagination bar, studio shortcut pill,
## and zero-overflow across 1320x828, 800x500, and 540x360.

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleClosetScript = preload("res://scripts/isle/player/isle_closet.gd")
const IsleTailorScript = preload("res://scripts/isle/facilities/isle_tailor.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")
const IsleOnboardingScript = preload("res://scripts/isle/facilities/isle_onboarding.gd")
const Maker = preload("res://scripts/valley_character_maker.gd")
const Wardrobe = preload("res://scripts/valley_character_wardrobe.gd")
const Clothes = preload("res://scripts/valley_character_clothes.gd")

signal shop_checkout_requested(cart: Array)
signal wardrobe_apply_requested(equipped: Dictionary, equipped_variant: Dictionary)
signal open_studio_requested()
signal closed()

const CAT_TABS: Array[Dictionary] = [
	{"id": "outfit", "label": "上装", "short": "上", "icon": "shirt"},
	{"id": "bottom", "label": "下装", "short": "下", "icon": "pants"},
	{"id": "shoes", "label": "鞋履", "short": "鞋", "icon": "shoes"},
	{"id": "hat", "label": "帽饰", "short": "帽", "icon": "hat"},
	{"id": "glasses", "label": "镜饰", "short": "镜", "icon": "sparkle"},
	{"id": "clip", "label": "发饰", "short": "夹", "icon": "leaf"},
	{"id": "wetsuit", "label": "潜水", "short": "潜", "icon": "snorkel"},
]

const OPTIONAL_SLOTS: Array[String] = ["bottom", "hat", "glasses", "clip"]
const PREVIEW_POSES: Array[String] = ["front", "diag", "side", "back", "side_left", "diag_left"]

var db: IsleContentDBScript
var closet: IsleClosetScript
var tailor: IsleTailorScript
var wallet: IsleWalletScript
var town_hall: Variant = null
var base_recipe: Dictionary = {}

var is_open: bool = false
var mode: String = "shop" # "shop" or "wardrobe"
var _tab_id: String = "outfit"
var _page: int = 0
var _total_pages: int = 1
var _pose_idx: int = 0
var _active_dye: int = 0
var _status_msg: String = ""
var _is_compact: bool = false
var _is_mid: bool = false

# Live try-on draft state (never mutates persisted closet until Coral CTA!)
var _draft_eq: Dictionary = {}
var _draft_var: Dictionary = {}
var _cart_by_slot: Dictionary = {} # slot -> {id, slot, dye, price, name}
var _preview_tex: ImageTexture = null
var _thumb_cache: Dictionary = {} # "gid:dye" -> ImageTexture
var _maker: Maker = Maker.new()

# Interactive hover & press feedback
var _hover_tag: String = ""
var _pressed_tag: String = ""

var _panel_rect: Rect2 = Rect2()
var _close_rect: Rect2 = Rect2()
var _tab_rects: Array[Rect2] = []
var _body_rect: Rect2 = Rect2()
var _rot_l_rect: Rect2 = Rect2()
var _rot_r_rect: Rect2 = Rect2()
var _dye_rects: Array[Rect2] = []
var _studio_btn_rect: Rect2 = Rect2()
var _card_rects: Array[Dictionary] = []
var _pag_bar_rect: Rect2 = Rect2()
var _page_prev_rect: Rect2 = Rect2()
var _page_next_rect: Rect2 = Rect2()
var _undo_rect: Rect2 = Rect2()
var _cta_rect: Rect2 = Rect2()


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


func setup(p_db: IsleContentDBScript, p_closet: IsleClosetScript, p_tailor: IsleTailorScript, p_wallet: IsleWalletScript, p_town_hall: Variant = null) -> void:
	db = p_db
	closet = p_closet
	tailor = p_tailor
	wallet = p_wallet
	town_hall = p_town_hall


func set_player_base_recipe(r: Dictionary) -> void:
	base_recipe = r.duplicate(true) if not r.is_empty() else IsleOnboardingScript.get_preset_base_recipe("clover")
	if is_open:
		_rebuild_preview()
		queue_redraw()


func clear_cart_after_checkout() -> void:
	_cart_by_slot.clear()
	queue_redraw()


func _display_price(base_price: int) -> int:
	if tailor != null:
		return tailor.effective_price(base_price, town_hall)
	return base_price


func open_modal(p_mode: String = "shop", p_base_recipe: Dictionary = {}) -> void:
	mode = "wardrobe" if p_mode == "wardrobe" else "shop"
	if not p_base_recipe.is_empty():
		base_recipe = p_base_recipe.duplicate(true)
	elif base_recipe.is_empty():
		base_recipe = IsleOnboardingScript.get_preset_base_recipe("clover")
	_tab_id = "outfit"
	_page = 0
	_pose_idx = 0
	_status_msg = ""
	_hover_tag = ""
	_pressed_tag = ""
	_reset_draft()
	is_open = true
	visible = true
	_compute_layout()
	_rebuild_preview()
	IsleMotionScript.animate_modal_open(self)
	ValleyPocketUiTheme.play_sfx("open", self)
	queue_redraw()


func close_modal() -> void:
	if not is_open:
		return
	is_open = false
	visible = false
	_hover_tag = ""
	_pressed_tag = ""
	closed.emit()


func set_status(msg: String) -> void:
	_status_msg = msg
	queue_redraw()


func get_panel_rect() -> Rect2:
	_compute_layout()
	return _panel_rect


static func _rects_overlap(a: Rect2, b: Rect2) -> bool:
	if a.size.x <= 0.5 or a.size.y <= 0.5 or b.size.x <= 0.5 or b.size.y <= 0.5:
		return false
	return a.grow(-0.5).intersects(b.grow(-0.5))


func get_layout_audit() -> Dictionary:
	_compute_layout()
	var vp := Rect2(Vector2.ZERO, size)
	var rects: Array[Rect2] = [_panel_rect, _close_rect, _body_rect, _rot_l_rect, _rot_r_rect, _studio_btn_rect, _undo_rect, _cta_rect]
	var interactive: Array[Rect2] = [_close_rect, _rot_l_rect, _rot_r_rect, _studio_btn_rect, _undo_rect, _cta_rect]
	for tr in _tab_rects:
		rects.append(tr)
		interactive.append(tr)
	for dr in _dye_rects:
		rects.append(dr)
		interactive.append(dr)
	for c in _card_rects:
		var cr := c["rect"] as Rect2
		rects.append(cr)
		interactive.append(cr)
	if _total_pages > 1:
		rects.append(_pag_bar_rect)
		interactive.append(_pag_bar_rect)
	var overflow := 0
	for r in rects:
		if r.size.x <= 0.0 or r.size.y <= 0.0:
			continue
		if r.position.x < -0.5 or r.position.y < -0.5 or r.end.x > vp.end.x + 0.5 or r.end.y > vp.end.y + 0.5:
			overflow += 1
	var internal_overlaps := 0
	for i in range(interactive.size()):
		for j in range(i + 1, interactive.size()):
			if _rects_overlap(interactive[i], interactive[j]):
				internal_overlaps += 1
	return {
		"compact": _is_compact,
		"mid": _is_mid,
		"overflow": overflow,
		"internal_overlaps": internal_overlaps,
		"panel_rect": _panel_rect,
		"studio_btn_rect": _studio_btn_rect,
		"card_count": _card_rects.size(),
	}


func _reset_draft() -> void:
	_draft_eq = closet.equipped.duplicate(true) if closet != null else {"outfit": "base_daily", "bottom": "", "shoes": "shoes_boots", "hat": "", "glasses": "", "clip": ""}
	_draft_var = closet.equipped_variant.duplicate(true) if closet != null else {"outfit": 0, "bottom": 0, "shoes": 0, "hat": 0, "glasses": 0, "clip": 0}
	_cart_by_slot.clear()
	_active_dye = clampi(int(_draft_var.get(_active_slot(), 0)), 0, Maker.DYES.size() - 1)


func _active_slot() -> String:
	return "outfit" if _tab_id == "wetsuit" else _tab_id


func _owns_garment_any(gid: String) -> bool:
	if closet == null:
		return false
	if closet.owns_any_variant(gid):
		return true
	var mid := IsleClosetScript.maker_id_for_garment(gid)
	return mid != gid and closet.owns_any_variant(mid)


func _items_for_tab() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if mode == "wardrobe" and OPTIONAL_SLOTS.has(_tab_id):
		out.append({"id": "", "slot": _tab_id, "name": "摘下", "short": "摘下", "unequip": true})
	if db == null:
		return out
	var garments: Array = db.clothing_m5.get("garments", []) as Array
	for gv in garments:
		if not (gv is Dictionary):
			continue
		var gd := gv as Dictionary
		var gid := String(gd.get("id", ""))
		var slot := String(gd.get("slot", ""))
		var is_ws := bool(gd.get("wetsuit", false))
		if _tab_id == "wetsuit":
			if not is_ws:
				continue
		else:
			if is_ws or slot != _tab_id:
				continue
		if mode == "shop" and bool(gd.get("unbuyable_shop", false)):
			continue
		if mode == "wardrobe":
			if closet != null and not _owns_garment_any(gid):
				continue
		out.append(gd)
	return out


func _rebuild_preview() -> void:
	var r := base_recipe.duplicate(true) if not base_recipe.is_empty() else IsleOnboardingScript.get_preset_base_recipe("clover")
	for slot in IsleClosetScript.VALID_SLOTS:
		var gid := String(_draft_eq.get(slot, ""))
		var dv := clampi(int(_draft_var.get(slot, 0)), 0, Maker.DYES.size() - 1)
		var arr: Array = Wardrobe.SLOTS.get(slot, []) as Array
		var lookup := "" if ((slot == "outfit" and gid == "base_daily") or (slot == "shoes" and gid == "shoes_boots")) else IsleClosetScript.maker_id_for_garment(gid)
		var idx := arr.find(lookup)
		if idx >= 0:
			r[slot] = idx
		var dk := IsleClosetScript._primary_dye_key(slot)
		if not dk.is_empty():
			r[dk] = dv
	var im: Image = _maker.render(r, clampi(_pose_idx, 0, PREVIEW_POSES.size() - 1))
	if im != null and not im.is_empty():
		_preview_tex = ImageTexture.create_from_image(im)


func _get_garment_thumb(slot: String, gid: String, dye: int) -> ImageTexture:
	if gid.is_empty():
		return null
	var key := "%s:%d" % [gid, dye]
	if _thumb_cache.has(key):
		return _thumb_cache[key] as ImageTexture
	var r := Maker.new_recipe()
	var arr: Array = Wardrobe.SLOTS.get(slot, []) as Array
	var lookup := "" if ((slot == "outfit" and gid == "base_daily") or (slot == "shoes" and gid == "shoes_boots")) else IsleClosetScript.maker_id_for_garment(gid)
	var idx := arr.find(lookup)
	if idx >= 0:
		r[slot] = idx
	var dk := IsleClosetScript._primary_dye_key(slot)
	if not dk.is_empty():
		r[dk] = clampi(dye, 0, Maker.DYES.size() - 1)
	var part_im: Image = Clothes.render(slot, r, 0, Maker._palette(r))
	if part_im != null:
		var used := part_im.get_used_rect()
		if used.has_area():
			var side := maxi(16, maxi(used.size.x, used.size.y) + 4)
			var sq := Image.create(side, side, false, Image.FORMAT_RGBA8)
			var ox := (side - used.size.x) / 2
			var oy := (side - used.size.y) / 2
			sq.blit_rect(part_im, used, Vector2i(ox, oy))
			var tex_sq := ImageTexture.create_from_image(sq)
			_thumb_cache[key] = tex_sq
			return tex_sq
	var im: Image = _maker.render(r, 0)
	if im != null and not im.is_empty():
		var tex := ImageTexture.create_from_image(im)
		_thumb_cache[key] = tex
		return tex
	return null


func _compute_layout() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	_is_compact = (vs.x <= 760.0 or vs.y <= 480.0)
	_is_mid = (not _is_compact) and (vs.x < 900.0 or vs.y < 560.0)
	var pw := 516.0 if _is_compact else (764.0 if _is_mid else 848.0)
	var ph := 342.0 if _is_compact else (468.0 if _is_mid else 528.0)
	pw = minf(pw, vs.x - 12.0)
	ph = minf(ph, vs.y - 12.0)
	var px := roundf((vs.x - pw) * 0.5)
	var py := roundf((vs.y - ph) * 0.5)
	_panel_rect = Rect2(px, py, pw, ph)

	var pad := 10.0 if _is_compact else (14.0 if _is_mid else 16.0)
	var hdr_h := 24.0 if _is_compact else (28.0 if _is_mid else 30.0)
	var close_w := 26.0 if _is_compact else 32.0
	_close_rect = Rect2(px + pw - pad - close_w, py + pad, close_w, hdr_h)

	_tab_rects.clear()
	var ty := py + pad + hdr_h + 8.0
	var th := 24.0 if _is_compact else (26.0 if _is_mid else 28.0)
	var tgap := 4.0 if _is_compact else 6.0
	var tw := minf(68.0 if _is_compact else (96.0 if _is_mid else 104.0), floorf((pw - pad * 2.0 - tgap * float(CAT_TABS.size() - 1)) / float(CAT_TABS.size())))
	for i in range(CAT_TABS.size()):
		_tab_rects.append(Rect2(px + pad + float(i) * (tw + tgap), ty, tw, th))

	var foot_h := 28.0 if _is_compact else (34.0 if _is_mid else 36.0)
	var body_y := ty + th + 8.0
	var body_h := (py + ph - pad - foot_h - (6.0 if _is_compact else 8.0)) - body_y
	_body_rect = Rect2(px + pad, body_y, pw - pad * 2.0, body_h)

	var left_w := 152.0 if _is_compact else (200.0 if _is_mid else 232.0)
	var rot_sz := 20.0 if _is_compact else 24.0
	var prev_y := body_y + (6.0 if _is_compact else (10.0 if _is_mid else 14.0))
	var prev_h := 84.0 if _is_compact else (120.0 if _is_mid else 138.0)
	_rot_l_rect = Rect2(_body_rect.position.x + 6.0, roundf(prev_y + (prev_h - rot_sz) * 0.5), rot_sz, rot_sz)
	_rot_r_rect = Rect2(_body_rect.position.x + left_w - 6.0 - rot_sz, roundf(prev_y + (prev_h - rot_sz) * 0.5), rot_sz, rot_sz)

	_dye_rects.clear()
	var d_sz := 12.0 if _is_compact else (16.0 if _is_mid else 18.0)
	var d_gap := 4.0 if _is_compact else (5.0 if _is_mid else 6.0)
	var d_tot := float(Maker.DYES.size()) * d_sz + float(Maker.DYES.size() - 1) * d_gap
	var dx0 := _body_rect.position.x + floorf((left_w - d_tot) * 0.5)
	var dy0 := prev_y + prev_h + (20.0 if _is_compact else (26.0 if _is_mid else 30.0))
	for di in range(Maker.DYES.size()):
		_dye_rects.append(Rect2(dx0 + float(di) * (d_sz + d_gap), dy0, d_sz, d_sz))

	# Compact "角色自定义" pill button cleanly seated below dye swatches
	var st_w := 112.0 if _is_compact else (136.0 if _is_mid else 148.0)
	var st_h := 26.0 if _is_compact else (30.0 if _is_mid else 32.0)
	var st_y := dy0 + d_sz + (10.0 if _is_compact else (14.0 if _is_mid else 16.0))
	_studio_btn_rect = Rect2(roundf(_body_rect.position.x + (left_w - st_w) * 0.5), roundf(st_y), st_w, st_h)

	# Right Grid (4x3 Desktop/Mid / 4x2 Compact)
	var right_x := _body_rect.position.x + left_w + (8.0 if _is_compact else 10.0)
	var right_w := _body_rect.end.x - right_x - (6.0 if _is_compact else 8.0)
	var cols := 4
	var rows := 2 if _is_compact else 3
	var gap := 6.0 if _is_compact else 8.0
	var pg_h := 22.0 if _is_compact else 24.0
	var grid_h := body_h - pg_h - (14.0 if _is_compact else 22.0)
	var cw := floorf((right_w - gap * float(cols - 1)) / float(cols))
	var ch := floorf((grid_h - gap * float(rows - 1)) / float(rows))
	var list := _items_for_tab()
	var per_page := cols * rows
	_total_pages = maxi(1, int(ceil(float(list.size()) / float(per_page))))
	_page = clampi(_page, 0, _total_pages - 1)

	_card_rects.clear()
	for i in range(per_page):
		var idx := _page * per_page + i
		if idx >= list.size():
			break
		var r_i := i / cols
		var c_i := i % cols
		_card_rects.append({
			"rect": Rect2(right_x + float(c_i) * (cw + gap), body_y + (6.0 if _is_compact else 10.0) + float(r_i) * (ch + gap), cw, ch),
			"item": list[idx],
		})
	var pg_y := _body_rect.end.y - pg_h - (4.0 if _is_compact else 6.0)
	_pag_bar_rect = Rect2(right_x, pg_y, right_w, pg_h)
	if _total_pages > 1:
		var p_btn_w := 22.0 if _is_compact else 28.0
		var p_mid_w := 48.0 if _is_compact else 58.0
		var p_tot := p_btn_w * 2.0 + p_mid_w + 8.0
		var p_x0 := roundf(right_x + (right_w - p_tot) * 0.5)
		_page_prev_rect = Rect2(p_x0, roundf(pg_y), p_btn_w, roundf(pg_h))
		_page_next_rect = Rect2(p_x0 + p_btn_w + 4.0 + p_mid_w + 4.0, roundf(pg_y), p_btn_w, roundf(pg_h))
	else:
		_page_prev_rect = Rect2()
		_page_next_rect = Rect2()

	var foot_y := py + ph - pad - foot_h
	var cta_w := 122.0 if _is_compact else 156.0
	var undo_w := 48.0 if _is_compact else 92.0
	_cta_rect = Rect2(px + pw - pad - cta_w, foot_y, cta_w, foot_h)
	_undo_rect = Rect2(_cta_rect.position.x - undo_w - (6.0 if _is_compact else 8.0), foot_y, undo_w, foot_h)


func _cart_total_bells() -> int:
	var t := 0
	for cv in _cart_by_slot.values():
		var cd := cv as Dictionary
		var bp := int(cd.get("base_price", cd.get("price", 0)))
		t += _display_price(bp)
	return t


func _hit_test_tag(mp: Vector2) -> String:
	if _close_rect.has_point(mp):
		return "close"
	for ti in range(_tab_rects.size()):
		if _tab_rects[ti].has_point(mp):
			return "tab_%d" % ti
	if _rot_l_rect.has_point(mp):
		return "rot_l"
	if _rot_r_rect.has_point(mp):
		return "rot_r"
	if _studio_btn_rect.has_point(mp):
		return "studio"
	for di in range(_dye_rects.size()):
		if _dye_rects[di].has_point(mp):
			return "dye_%d" % di
	if _total_pages > 1:
		if _page_prev_rect.has_point(mp):
			return "pg_prev"
		if _page_next_rect.has_point(mp):
			return "pg_next"
	if _undo_rect.has_point(mp):
		return "undo"
	if _cta_rect.has_point(mp):
		return "cta"
	for ci in range(_card_rects.size()):
		if (_card_rects[ci]["rect"] as Rect2).has_point(mp):
			return "card_%d" % ci
	return ""


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		var nt := _hit_test_tag(mm.position)
		var dirty_m := false
		if not _pressed_tag.is_empty() and (mm.button_mask & MOUSE_BUTTON_MASK_LEFT) == 0:
			_pressed_tag = ""
			dirty_m = true
		if nt != _hover_tag:
			_hover_tag = nt
			mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if not nt.is_empty() else Control.CURSOR_ARROW
			dirty_m = true
		if dirty_m:
			queue_redraw()
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if not mb.pressed:
			if not _pressed_tag.is_empty():
				_pressed_tag = ""
				queue_redraw()
			return
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			close_modal(); accept_event(); return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		var mp := mb.position
		_pressed_tag = _hit_test_tag(mp)
		if _close_rect.has_point(mp) or not _panel_rect.has_point(mp):
			close_modal(); accept_event(); return
		for ti in range(_tab_rects.size()):
			if _tab_rects[ti].has_point(mp):
				_tab_id = String(CAT_TABS[ti]["id"])
				_page = 0
				_active_dye = clampi(int(_draft_var.get(_active_slot(), 0)), 0, Maker.DYES.size() - 1)
				ValleyPocketUiTheme.play_sfx("tab", self)
				queue_redraw(); accept_event(); return
		if _rot_l_rect.has_point(mp):
			_pose_idx = posmod(_pose_idx - 1, PREVIEW_POSES.size())
			ValleyPocketUiTheme.play_sfx("tab", self)
			_rebuild_preview(); queue_redraw(); accept_event(); return
		if _rot_r_rect.has_point(mp):
			_pose_idx = posmod(_pose_idx + 1, PREVIEW_POSES.size())
			ValleyPocketUiTheme.play_sfx("tab", self)
			_rebuild_preview(); queue_redraw(); accept_event(); return
		if _studio_btn_rect.has_point(mp):
			ValleyPocketUiTheme.play_sfx("open", self)
			open_studio_requested.emit()
			queue_redraw(); accept_event(); return
		for di in range(_dye_rects.size()):
			if _dye_rects[di].has_point(mp):
				var sl := _active_slot()
				var cur_g := String(_draft_eq.get(sl, ""))
				if mode == "wardrobe" and closet != null and not cur_g.is_empty() and not closet.owns(cur_g, di):
					_status_msg = "未拥有"
					ValleyPocketUiTheme.play_sfx("deny", self)
					queue_redraw(); accept_event(); return
				_active_dye = di
				_draft_var[sl] = di
				if mode == "shop" and not cur_g.is_empty():
					if closet != null and closet.owns(cur_g, di):
						_cart_by_slot.erase(sl)
						_status_msg = "已拥有"
					else:
						var gdef_d := db.get_garment_def(cur_g) if db != null else {}
						if not gdef_d.is_empty():
							var bp_d := maxi(100, int(gdef_d.get("price", 1000)))
							_cart_by_slot[sl] = {"id": cur_g, "slot": sl, "dye": di, "base_price": bp_d, "price": _display_price(bp_d), "name": String(gdef_d.get("name", cur_g))}
							_status_msg = ""
				_rebuild_preview()
				ValleyPocketUiTheme.play_sfx("press", self)
				queue_redraw(); accept_event(); return
		if _total_pages > 1 and _page_prev_rect.has_point(mp):
			if _page > 0:
				_page -= 1
				ValleyPocketUiTheme.play_sfx("tab", self)
				queue_redraw()
			accept_event(); return
		if _total_pages > 1 and _page_next_rect.has_point(mp):
			if _page + 1 < _total_pages:
				_page += 1
				ValleyPocketUiTheme.play_sfx("tab", self)
				queue_redraw()
			accept_event(); return
		if _undo_rect.has_point(mp):
			_reset_draft(); _rebuild_preview(); _status_msg = "已还原"
			ValleyPocketUiTheme.play_sfx("tab", self)
			queue_redraw(); accept_event(); return
		for c in _card_rects:
			if (c["rect"] as Rect2).has_point(mp):
				var it := c["item"] as Dictionary
				var gid := String(it.get("id", ""))
				var sl := String(it.get("slot", "outfit"))
				if bool(it.get("unequip", false)) or gid.is_empty():
					_draft_eq[sl] = ""
					_draft_var[sl] = 0
					_active_dye = 0
					_status_msg = "已摘下"
					_rebuild_preview()
					ValleyPocketUiTheme.play_sfx("tab", self)
					queue_redraw(); accept_event(); return
				var use_dye := _active_dye
				var resolved_gid := gid
				if mode == "wardrobe" and closet != null:
					if not closet.owns(resolved_gid, use_dye):
						var alt_mid := IsleClosetScript.maker_id_for_garment(gid)
						if alt_mid != gid and closet.owns_any_variant(alt_mid) and not closet.owns_any_variant(gid):
							resolved_gid = alt_mid
						if not closet.owns(resolved_gid, use_dye):
							var owned_arr: Array = closet.owned.get(resolved_gid, [0]) as Array
							use_dye = int(owned_arr[0]) if not owned_arr.is_empty() else 0
				_active_dye = use_dye
				_draft_eq[sl] = resolved_gid
				_draft_var[sl] = use_dye
				if mode == "shop":
					if closet != null and closet.owns(resolved_gid, use_dye):
						_cart_by_slot.erase(sl)
						_status_msg = "已拥有"
					else:
						var bp_c := maxi(100, int(it.get("price", 1000)))
						_cart_by_slot[sl] = {"id": resolved_gid, "slot": sl, "dye": use_dye, "base_price": bp_c, "price": _display_price(bp_c), "name": String(it.get("name", resolved_gid))}
						_status_msg = ""
				_rebuild_preview()
				ValleyPocketUiTheme.play_sfx("confirm", self)
				queue_redraw(); accept_event(); return
		if _cta_rect.has_point(mp):
			if mode == "shop":
				if _cart_by_slot.is_empty():
					_status_msg = "未选单品"
					ValleyPocketUiTheme.play_sfx("deny", self)
					queue_redraw(); accept_event(); return
				var cart_arr: Array = []
				for cv in _cart_by_slot.values():
					cart_arr.append((cv as Dictionary).duplicate(true))
				shop_checkout_requested.emit(cart_arr)
			else:
				wardrobe_apply_requested.emit(_draft_eq.duplicate(true), _draft_var.duplicate(true))
			accept_event(); return


func _draw() -> void:
	if not is_open:
		return
	_compute_layout()
	var f := ValleyPocketUiTheme.get_pixel_font()
	if f == null:
		return
	draw_rect(Rect2(Vector2.ZERO, size), M.COL_BACKDROP, true)
	M.draw_chassis(self, _panel_rect, true, M.COL_PANEL)

	var pad := 10.0 if _is_compact else (14.0 if _is_mid else 16.0)
	var hdr_h := 24.0 if _is_compact else (28.0 if _is_mid else 30.0)
	var px := _panel_rect.position.x
	var py := _panel_rect.position.y
	var hdr_fsz := 12 if _is_compact else 16
	M.draw_rainbow_emblem(self, Vector2(px + pad, roundf(py + pad + (hdr_h - 14.0) * 0.5)), 10.0)
	var title := "云锦衣坊" if mode == "shop" else "衣柜"
	M.draw_text(self, f, Vector2(px + pad + 32.0, M.text_baseline_y(py + pad, hdr_h, hdr_fsz)), title, HORIZONTAL_ALIGNMENT_LEFT, -1, hdr_fsz, M.COL_INK_DEEP, true)
	if wallet != null and mode == "shop":
		var b_txt := "%s G" % IsleWalletScript.format_number(wallet.pocket_bells)
		M.draw_text(self, f, Vector2(_close_rect.position.x - 140.0, M.text_baseline_y(py + pad, hdr_h, 12)), b_txt, HORIZONTAL_ALIGNMENT_RIGHT, 130.0, 12, M.COL_ACCENT_TEXT)
	M.draw_icon_keycap(self, _close_rect, "close", "", "normal", _pressed_tag == "close", _hover_tag == "close")

	# 6 Category Tabs (optically centered icon + label; pressed ONLY on live mouse-down!)
	for ti in range(_tab_rects.size()):
		var t_def := CAT_TABS[ti]
		var active := String(t_def["id"]) == _tab_id
		var t_tag := "tab_%d" % ti
		var lbl := String(t_def["short"]) if _is_compact else String(t_def["label"])
		M.draw_icon_keycap(self, _tab_rects[ti], String(t_def["icon"]), lbl, "mint" if active else "normal", _pressed_tag == t_tag, _hover_tag == t_tag)

	# Unified Single LCD Body + 1px Vertical Hairline (<=2 layers!)
	M.draw_lcd_screen(self, _body_rect, false, true)
	var left_w := 152.0 if _is_compact else (200.0 if _is_mid else 232.0)
	var div_x := _body_rect.position.x + left_w
	M.draw_hairline(self, div_x, _body_rect.position.y + 8.0, _body_rect.size.y - 16.0, true, M.COL_RULE)

	# Left Column: Integer-scaled Live Avatar + Rotate Buttons + 9 Rounded Dye Swatches + Studio Pill
	var prev_w := 88.0 if _is_compact else (126.0 if _is_mid else 144.0)
	var prev_h := 84.0 if _is_compact else (120.0 if _is_mid else 138.0)
	var prev_y := _body_rect.position.y + (6.0 if _is_compact else (10.0 if _is_mid else 14.0))
	var prev_r := Rect2(_body_rect.position.x + floorf((left_w - prev_w) * 0.5), prev_y, prev_w, prev_h)
	M._draw_round_box(self, prev_r, M.COL_SHELL, M.COL_RULE, 1, 10)
	if _preview_tex != null:
		draw_texture_rect(_preview_tex, Rect2(prev_r.position + Vector2(2.0, 2.0), prev_r.size - Vector2(4.0, 4.0)), false)
	M.draw_icon_keycap(self, _rot_l_rect, "chevron_left", "", "normal", _pressed_tag == "rot_l", _hover_tag == "rot_l")
	M.draw_icon_keycap(self, _rot_r_rect, "chevron_right", "", "normal", _pressed_tag == "rot_r", _hover_tag == "rot_r")

	var dye_lbl_y := prev_r.end.y + (15.0 if _is_compact else (19.0 if _is_mid else 22.0))
	M.draw_text(self, f, Vector2(_body_rect.position.x + 6.0, dye_lbl_y), String(Maker.DYES[_active_dye]), HORIZONTAL_ALIGNMENT_CENTER, left_w - 12.0, 12, M.COL_SCREEN_DIM)
	for di in range(_dye_rects.size()):
		var dr := _dye_rects[di]
		var sw_col := Color("#D8CEBE")
		if di > 0 and di < Maker.RAMPS.size() and not (Maker.RAMPS[di] as Array).is_empty():
			var hex_i := int((Maker.RAMPS[di] as Array)[2])
			sw_col = Color.hex((hex_i << 8) | 255)
		var is_sel_d := (di == _active_dye)
		var is_hov_d := (_hover_tag == "dye_%d" % di)
		var bd_c := M.COL_HOT if is_sel_d else (M.COL_INK if is_hov_d else M.COL_LINE)
		M._draw_round_box(self, dr, sw_col, bd_c, 2 if (is_sel_d or is_hov_d) else 1, int(roundf(dr.size.x * 0.45)))

	# Compact "角色自定义" studio shortcut pill
	M.draw_icon_keycap(
		self,
		_studio_btn_rect,
		"shirt_pen",
		"角色自定义",
		"normal",
		_pressed_tag == "studio",
		_hover_tag == "studio"
	)

	if not _status_msg.is_empty():
		M.draw_text(self, f, Vector2(_body_rect.position.x + 6.0, _body_rect.end.y - 10.0), M.fit_text_px(_status_msg, left_w - 12.0, 12), HORIZONTAL_ALIGNMENT_CENTER, left_w - 12.0, 12, M.COL_ACCENT_TEXT)

	# Right Column: Garment Cards (generous side padding & 8-10px bottom margin above rim)
	var card_pad_x := 7.0 if _is_compact else (9.0 if _is_mid else 12.0)
	for ci in range(_card_rects.size()):
		var c := _card_rects[ci]
		var cr := c["rect"] as Rect2
		var it := c["item"] as Dictionary
		var gid := String(it.get("id", ""))
		var sl := String(it.get("slot", "outfit"))
		var is_unequip := bool(it.get("unequip", false))
		var cur_worn_id := String(_draft_eq.get(sl, ""))
		var is_worn := cur_worn_id.is_empty() if is_unequip else (cur_worn_id == gid or IsleClosetScript.maker_id_for_garment(cur_worn_id) == IsleClosetScript.maker_id_for_garment(gid))
		var in_cart := (not is_unequip) and mode == "shop" and _cart_by_slot.has(sl) and String((_cart_by_slot[sl] as Dictionary).get("id", "")) == gid
		var c_tag := "card_%d" % ci
		var cf := M.draw_keycap(self, cr, "mint" if (is_worn or in_cart) else "normal", _pressed_tag == c_tag, _hover_tag == c_tag)
		var txt_x := cr.position.x + card_pad_x
		var txt_w := maxf(16.0, cr.size.x - card_pad_x * 2.0)
		if is_unequip:
			var ic_u := M.get_duotone_icon("close", 24 if not _is_compact else 12, false)
			var u_name_y := cf.end.y - (8.0 if _is_compact else 9.0)
			if ic_u != null:
				var usz := 24.0 if not _is_compact else 16.0
				var avail_u := maxf(usz, (u_name_y - 12.0) - (cf.position.y + 4.0))
				draw_texture_rect(ic_u, Rect2(roundf(cf.position.x + (cf.size.x - usz) * 0.5), roundf(cf.position.y + 4.0 + (avail_u - usz) * 0.5), usz, usz), false)
			if is_worn:
				M.draw_led(self, Vector2(cf.end.x - 10.0, cf.position.y + 6.0), true)
			M.draw_text(self, f, Vector2(txt_x, u_name_y), "摘下", HORIZONTAL_ALIGNMENT_CENTER, txt_w, 12, M.COL_ON_INK if is_worn else M.COL_INK)
			continue
		var price_y := cf.end.y - (7.0 if _is_compact else 8.0)
		var name_y := (price_y - (13.0 if _is_compact else 15.0)) if mode == "shop" else (cf.end.y - (8.0 if _is_compact else 9.0))
		var gtex := _get_garment_thumb(sl, gid, _active_dye)
		if gtex != null:
			var max_th := maxf(24.0, (name_y - 12.0) - (cf.position.y + 3.0))
			var tsz := minf(38.0 if _is_compact else (46.0 if _is_mid else 52.0), floorf(max_th))
			draw_texture_rect(gtex, Rect2(roundf(cf.position.x + (cf.size.x - tsz) * 0.5), roundf(cf.position.y + 3.0 + (max_th - tsz) * 0.5), tsz, tsz), false)
		if in_cart or (mode == "wardrobe" and is_worn):
			M.draw_led(self, Vector2(cf.end.x - 10.0, cf.position.y + 6.0), true)
		var raw_nm := String(it.get("short", it.get("name", gid))) if _is_compact else String(it.get("name", gid))
		var nm := M.fit_text_px(raw_nm, txt_w, 12)
		M.draw_text(self, f, Vector2(txt_x, name_y), nm, HORIZONTAL_ALIGNMENT_CENTER, txt_w, 12, M.COL_ON_INK if (is_worn or in_cart) else M.COL_INK)
		if mode == "shop":
			var eff_p := _display_price(maxi(100, int(it.get("price", 1000))))
			var owned_now := closet != null and closet.owns(gid, _active_dye)
			var p_str := "已拥有" if owned_now else "%d" % eff_p
			M.draw_text(self, f, Vector2(txt_x, price_y), p_str, HORIZONTAL_ALIGNMENT_CENTER, txt_w, 12, M.COL_SCREEN_DIM if owned_now else M.COL_ACCENT_TEXT)

	# Unified Millennium Pagination Bar (chevron icons + LCD counter)
	var pg_res := M.draw_pagination_bar(self, _pag_bar_rect, _page, _total_pages, _is_compact)
	_page_prev_rect = pg_res.get("prev_rect", Rect2()) as Rect2
	_page_next_rect = pg_res.get("next_rect", Rect2()) as Rect2

	# Bottom Footer: Concise Cart Summary (shop w/ items only) + Undo + Single Coral CTA
	var sum_x := px + pad
	var sum_w := _undo_rect.position.x - sum_x - 8.0
	var sum_txt := ""
	if mode == "shop" and not _cart_by_slot.is_empty():
		sum_txt = ("%d件 · %s G" if _is_compact else "%d 件 · %s G") % [_cart_by_slot.size(), IsleWalletScript.format_number(_cart_total_bells())]
	if not sum_txt.is_empty():
		M.draw_text(self, f, Vector2(sum_x, M.text_baseline_y(_cta_rect.position.y, _cta_rect.size.y, 12)), M.fit_text_px(sum_txt, sum_w, 12), HORIZONTAL_ALIGNMENT_LEFT, sum_w, 12, M.COL_INK)
	M.draw_icon_keycap(self, _undo_rect, "undo", "" if _is_compact else "还原", "normal", _pressed_tag == "undo", _hover_tag == "undo")
	M.draw_icon_keycap(self, _cta_rect, "bag" if mode == "shop" else "check", "购买" if mode == "shop" else "换上", "coral", _pressed_tag == "cta", _hover_tag == "cta")
