extends Control
class_name IsleTailorModal
## Cozy Rounded MaiBot Millennium Fitting Room & Home Wardrobe Modal (Carbon M5 §4.1).
## Supports TWO modes:
##   - "shop": 云锦衣坊试衣间 (multi-slot try-on cart up to 6 items + batch checkout into closet!)
##   - "wardrobe": 我的家用衣柜 (zero-cost outfit change & owned dye switching!)
## Strictly <= 2 container layers, 1 Coral CTA, integer-scaled ValleyCharacterMaker live preview,
## and zero-overflow at both 1320x828 (848x528) and 540x360 (516x342).

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleClosetScript = preload("res://scripts/isle/player/isle_closet.gd")
const IsleTailorScript = preload("res://scripts/isle/facilities/isle_tailor.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")
const Maker = preload("res://scripts/valley_character_maker.gd")
const Wardrobe = preload("res://scripts/valley_character_wardrobe.gd")

signal shop_checkout_requested(cart: Array)
signal wardrobe_apply_requested(equipped: Dictionary, equipped_variant: Dictionary)
signal closed()

const CAT_TABS: Array[Dictionary] = [
	{"id": "outfit", "label": "上装", "short": "上衣", "icon": "shirt"},
	{"id": "bottom", "label": "下装", "short": "下装", "icon": "pants"},
	{"id": "hat", "label": "帽饰", "short": "帽", "icon": "hat"},
	{"id": "glasses", "label": "镜饰", "short": "镜", "icon": "sparkle"},
	{"id": "clip", "label": "发饰", "short": "夹", "icon": "leaf"},
	{"id": "wetsuit", "label": "潜水装", "short": "潜", "icon": "snorkel"},
]

const PREVIEW_POSES: Array[String] = ["front", "diag", "side", "back"]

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
var _pose_idx: int = 0
var _active_dye: int = 0
var _status_msg: String = ""
var _is_compact: bool = false

# Live try-on draft state (never mutates persisted closet until Coral CTA!)
var _draft_eq: Dictionary = {}
var _draft_var: Dictionary = {}
var _cart_by_slot: Dictionary = {} # slot -> {id, slot, dye, price, name}
var _preview_tex: ImageTexture = null
var _thumb_cache: Dictionary = {} # "gid:dye" -> ImageTexture
var _maker: Maker = Maker.new()

var _panel_rect: Rect2 = Rect2()
var _close_rect: Rect2 = Rect2()
var _tab_rects: Array[Rect2] = []
var _body_rect: Rect2 = Rect2()
var _rot_l_rect: Rect2 = Rect2()
var _rot_r_rect: Rect2 = Rect2()
var _dye_rects: Array[Rect2] = []
var _card_rects: Array[Dictionary] = []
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
	_tab_id = "outfit"
	_page = 0
	_pose_idx = 0
	_status_msg = ""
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
	closed.emit()


func set_status(msg: String) -> void:
	_status_msg = msg
	queue_redraw()


func get_panel_rect() -> Rect2:
	_compute_layout()
	return _panel_rect


func _reset_draft() -> void:
	_draft_eq = closet.equipped.duplicate(true) if closet != null else {"outfit": "base_daily", "bottom": "", "hat": "", "glasses": "", "clip": ""}
	_draft_var = closet.equipped_variant.duplicate(true) if closet != null else {"outfit": 0, "bottom": 0, "hat": 0, "glasses": 0, "clip": 0}
	_cart_by_slot.clear()
	_active_dye = clampi(int(_draft_var.get(_active_slot(), 0)), 0, Maker.DYES.size() - 1)


func _active_slot() -> String:
	return "outfit" if _tab_id == "wetsuit" else _tab_id


func _items_for_tab() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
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
			if not is_ws: continue
		else:
			if is_ws or slot != _tab_id: continue
		if mode == "wardrobe":
			if closet != null and not closet.owns_any_variant(gid):
				continue
		out.append(gd)
	return out


func _rebuild_preview() -> void:
	var r := base_recipe.duplicate(true) if not base_recipe.is_empty() else Maker.new_recipe()
	for slot in IsleClosetScript.VALID_SLOTS:
		var gid := String(_draft_eq.get(slot, ""))
		var dv := clampi(int(_draft_var.get(slot, 0)), 0, Maker.DYES.size() - 1)
		var arr: Array = Wardrobe.SLOTS.get(slot, []) as Array
		var lookup := "" if (slot == "outfit" and gid == "base_daily") else gid
		var idx := arr.find(lookup)
		if idx >= 0:
			r[slot] = idx
		var dk := IsleClosetScript._primary_dye_key(slot)
		if not dk.is_empty():
			r[dk] = dv
	var im: Image = _maker.render(r, clampi(_pose_idx, 0, 3))
	if im != null and not im.is_empty():
		_preview_tex = ImageTexture.create_from_image(im)


func _get_garment_thumb(slot: String, gid: String, dye: int) -> ImageTexture:
	var key := "%s:%d" % [gid, dye]
	if _thumb_cache.has(key):
		return _thumb_cache[key] as ImageTexture
	var r := Maker.new_recipe()
	var arr: Array = Wardrobe.SLOTS.get(slot, []) as Array
	var lookup := "" if (slot == "outfit" and gid == "base_daily") else gid
	var idx := arr.find(lookup)
	if idx >= 0:
		r[slot] = idx
	var dk := IsleClosetScript._primary_dye_key(slot)
	if not dk.is_empty():
		r[dk] = clampi(dye, 0, Maker.DYES.size() - 1)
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
	var pw := 516.0 if _is_compact else 848.0
	var ph := 342.0 if _is_compact else 528.0
	var px := roundf((vs.x - pw) * 0.5)
	var py := roundf((vs.y - ph) * 0.5)
	_panel_rect = Rect2(px, py, pw, ph)

	var pad := 10.0 if _is_compact else 16.0
	var hdr_h := 24.0 if _is_compact else 30.0
	var close_w := 26.0 if _is_compact else 32.0
	_close_rect = Rect2(px + pw - pad - close_w, py + pad, close_w, hdr_h)

	_tab_rects.clear()
	var ty := py + pad + hdr_h + (6.0 if _is_compact else 10.0)
	var th := 22.0 if _is_compact else 28.0
	var tw := 64.0 if _is_compact else 98.0
	var tgap := 4.0 if _is_compact else 6.0
	for i in range(CAT_TABS.size()):
		_tab_rects.append(Rect2(px + pad + float(i) * (tw + tgap), ty, tw, th))

	var foot_h := 28.0 if _is_compact else 36.0
	var body_y := ty + th + (6.0 if _is_compact else 8.0)
	var body_h := (py + ph - pad - foot_h - (6.0 if _is_compact else 8.0)) - body_y
	_body_rect = Rect2(px + pad, body_y, pw - pad * 2.0, body_h)

	var left_w := 156.0 if _is_compact else 256.0
	var rot_sz := 20.0 if _is_compact else 24.0
	var prev_y := body_y + (8.0 if _is_compact else 16.0)
	var prev_h := 92.0 if _is_compact else 138.0
	_rot_l_rect = Rect2(_body_rect.position.x + 6.0, prev_y + (prev_h - rot_sz) * 0.5, rot_sz, rot_sz)
	_rot_r_rect = Rect2(_body_rect.position.x + left_w - 6.0 - rot_sz, prev_y + (prev_h - rot_sz) * 0.5, rot_sz, rot_sz)

	_dye_rects.clear()
	var d_sz := 12.0 if _is_compact else 18.0
	var d_gap := 4.0 if _is_compact else 6.0
	var d_tot := float(Maker.DYES.size()) * d_sz + float(Maker.DYES.size() - 1) * d_gap
	var dx0 := _body_rect.position.x + floorf((left_w - d_tot) * 0.5)
	var dy0 := prev_y + prev_h + (16.0 if _is_compact else 30.0)
	for di in range(Maker.DYES.size()):
		_dye_rects.append(Rect2(dx0 + float(di) * (d_sz + d_gap), dy0, d_sz, d_sz))

	# Right Grid (4x3 Desktop / 4x2 Compact)
	var right_x := _body_rect.position.x + left_w + (8.0 if _is_compact else 12.0)
	var right_w := _body_rect.end.x - right_x - (6.0 if _is_compact else 10.0)
	var cols := 4
	var rows := 2 if _is_compact else 3
	var gap := 6.0 if _is_compact else 8.0
	var pg_h := 20.0 if _is_compact else 24.0
	var grid_h := body_h - pg_h - (14.0 if _is_compact else 20.0)
	var cw := floorf((right_w - gap * float(cols - 1)) / float(cols))
	var ch := floorf((grid_h - gap * float(rows - 1)) / float(rows))
	var list := _items_for_tab()
	var per_page := cols * rows
	var max_p := maxi(0, int(ceil(float(list.size()) / float(per_page))) - 1)
	_page = clampi(_page, 0, max_p)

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
	var pg_y := _body_rect.end.y - pg_h - 4.0
	var pg_bw := 52.0 if _is_compact else 72.0
	_page_prev_rect = Rect2(right_x, pg_y, pg_bw, pg_h)
	_page_next_rect = Rect2(right_x + right_w - pg_bw, pg_y, pg_bw, pg_h)

	var foot_y := py + ph - pad - foot_h
	var cta_w := 122.0 if _is_compact else 168.0
	var undo_w := 48.0 if _is_compact else 84.0
	_cta_rect = Rect2(px + pw - pad - cta_w, foot_y, cta_w, foot_h)
	_undo_rect = Rect2(_cta_rect.position.x - undo_w - (6.0 if _is_compact else 8.0), foot_y, undo_w, foot_h)


func _cart_total_bells() -> int:
	var t := 0
	for cv in _cart_by_slot.values():
		var cd := cv as Dictionary
		var bp := int(cd.get("base_price", cd.get("price", 0)))
		t += _display_price(bp)
	return t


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
		for ti in range(_tab_rects.size()):
			if _tab_rects[ti].has_point(mp):
				_tab_id = String(CAT_TABS[ti]["id"])
				_page = 0
				_active_dye = clampi(int(_draft_var.get(_active_slot(), 0)), 0, Maker.DYES.size() - 1)
				ValleyPocketUiTheme.play_sfx("tab", self)
				queue_redraw(); accept_event(); return
		if _rot_l_rect.has_point(mp):
			_pose_idx = posmod(_pose_idx - 1, PREVIEW_POSES.size())
			_rebuild_preview(); queue_redraw(); accept_event(); return
		if _rot_r_rect.has_point(mp):
			_pose_idx = posmod(_pose_idx + 1, PREVIEW_POSES.size())
			_rebuild_preview(); queue_redraw(); accept_event(); return
		for di in range(_dye_rects.size()):
			if _dye_rects[di].has_point(mp):
				var sl := _active_slot()
				var cur_g := String(_draft_eq.get(sl, ""))
				if mode == "wardrobe" and closet != null and not cur_g.is_empty() and not closet.owns(cur_g, di):
					_status_msg = "该配色尚未入手"
					ValleyPocketUiTheme.play_sfx("deny", self)
					queue_redraw(); accept_event(); return
				_active_dye = di
				_draft_var[sl] = di
				if mode == "shop" and not cur_g.is_empty():
					if closet != null and closet.owns(cur_g, di):
						_cart_by_slot.erase(sl)
						_status_msg = "衣橱已有该配色，可试穿搭配"
					else:
						var gdef_d := db.get_garment_def(cur_g) if db != null else {}
						if not gdef_d.is_empty():
							var bp_d := maxi(100, int(gdef_d.get("price", 1000)))
							_cart_by_slot[sl] = {"id": cur_g, "slot": sl, "dye": di, "base_price": bp_d, "price": _display_price(bp_d), "name": String(gdef_d.get("name", cur_g))}
							_status_msg = ""
				_rebuild_preview()
				ValleyPocketUiTheme.play_sfx("hover", self)
				queue_redraw(); accept_event(); return
		if _page_prev_rect.has_point(mp):
			_page = maxi(0, _page - 1); queue_redraw(); accept_event(); return
		if _page_next_rect.has_point(mp):
			_page += 1; queue_redraw(); accept_event(); return
		if _undo_rect.has_point(mp):
			_reset_draft(); _rebuild_preview(); _status_msg = "已还原搭配"
			ValleyPocketUiTheme.play_sfx("tab", self)
			queue_redraw(); accept_event(); return
		for c in _card_rects:
			if (c["rect"] as Rect2).has_point(mp):
				var it := c["item"] as Dictionary
				var gid := String(it.get("id", ""))
				var sl := String(it.get("slot", "outfit"))
				var use_dye := _active_dye
				if mode == "wardrobe" and closet != null and not closet.owns(gid, use_dye):
					var owned_arr: Array = closet.owned.get(gid, [0]) as Array
					use_dye = int(owned_arr[0]) if not owned_arr.is_empty() else 0
				_active_dye = use_dye
				_draft_eq[sl] = gid
				_draft_var[sl] = use_dye
				if mode == "shop":
					if closet != null and closet.owns(gid, use_dye):
						_cart_by_slot.erase(sl)
						_status_msg = "衣橱已有该配色，可切换配色购买"
					else:
						var bp_c := maxi(100, int(it.get("price", 1000)))
						_cart_by_slot[sl] = {"id": gid, "slot": sl, "dye": use_dye, "base_price": bp_c, "price": _display_price(bp_c), "name": String(it.get("name", gid))}
						_status_msg = ""
				_rebuild_preview()
				ValleyPocketUiTheme.play_sfx("confirm", self)
				queue_redraw(); accept_event(); return
		if _cta_rect.has_point(mp):
			if mode == "shop":
				if _cart_by_slot.is_empty():
					_status_msg = "请先点击右侧单品试穿加入清单"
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

	var pad := 10.0 if _is_compact else 16.0
	var px := _panel_rect.position.x
	var py := _panel_rect.position.y
	M.draw_rainbow_emblem(self, Vector2(px + pad, py + pad + 4.0), 10.0)
	var title := ("云锦试衣间" if _is_compact else "云锦衣坊 · 试衣间") if mode == "shop" else "我的衣柜"
	M.draw_text(self, f, Vector2(px + pad + 32.0, py + pad + (15.0 if _is_compact else 19.0)), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 12 if _is_compact else 16, M.COL_INK_DEEP, true)
	if wallet != null and mode == "shop":
		var b_txt := "%s 铃钱" % IsleWalletScript.format_number(wallet.pocket_bells)
		M.draw_text(self, f, Vector2(_close_rect.position.x - 140.0, py + pad + (15.0 if _is_compact else 19.0)), b_txt, HORIZONTAL_ALIGNMENT_RIGHT, 130.0, 12, M.COL_ACCENT_TEXT)
	M.draw_icon_keycap(self, _close_rect, "close", "", "neutral")

	# 6 Category Tabs
	for ti in range(_tab_rects.size()):
		var t_def := CAT_TABS[ti]
		var active := String(t_def["id"]) == _tab_id
		var tf := M.draw_keycap(self, _tab_rects[ti], "mint" if active else "neutral", false, false)
		var itex := M.get_duotone_icon(String(t_def["icon"]), 12)
		draw_texture_rect(itex, Rect2(tf.position.x + 4.0, tf.position.y + (tf.size.y - 12.0) * 0.5, 12.0, 12.0), false)
		var lbl := String(t_def["short"]) if _is_compact else String(t_def["label"])
		M.draw_text(self, f, Vector2(tf.position.x + 18.0, tf.position.y + tf.size.y * 0.68), lbl, HORIZONTAL_ALIGNMENT_LEFT, tf.size.x - 20.0, 12, M.COL_ON_INK if active else M.COL_INK)

	# Unified Single LCD Body + 1px Vertical Hairline (<=2 layers!)
	M.draw_lcd_screen(self, _body_rect, false, true)
	var left_w := 156.0 if _is_compact else 256.0
	var div_x := _body_rect.position.x + left_w
	draw_line(Vector2(div_x, _body_rect.position.y + 8.0), Vector2(div_x, _body_rect.end.y - 8.0), M.COL_RULE, 1.0)

	# Left Column: Integer-scaled Live Avatar + Rotate Buttons + 9 Dye Swatch Dots
	var prev_w := 96.0 if _is_compact else 144.0
	var prev_h := 92.0 if _is_compact else 138.0
	var prev_r := Rect2(_body_rect.position.x + floorf((left_w - prev_w) * 0.5), _body_rect.position.y + (8.0 if _is_compact else 16.0), prev_w, prev_h)
	draw_rect(prev_r, M.COL_SHELL, true)
	draw_rect(prev_r, M.COL_RULE, false, 1.0)
	if _preview_tex != null:
		draw_texture_rect(_preview_tex, prev_r, false)
	var rl_f := M.draw_keycap(self, _rot_l_rect, "neutral", false, false)
	M.draw_text(self, f, Vector2(rl_f.position.x, rl_f.position.y + rl_f.size.y * 0.72), "◀", HORIZONTAL_ALIGNMENT_CENTER, rl_f.size.x, 12, M.COL_INK)
	var rr_f := M.draw_keycap(self, _rot_r_rect, "neutral", false, false)
	M.draw_text(self, f, Vector2(rr_f.position.x, rr_f.position.y + rr_f.size.y * 0.72), "▶", HORIZONTAL_ALIGNMENT_CENTER, rr_f.size.x, 12, M.COL_INK)

	var dye_lbl_y := prev_r.end.y + (12.0 if _is_compact else 22.0)
	M.draw_text(self, f, Vector2(_body_rect.position.x + 6.0, dye_lbl_y), "配色 · %s" % String(Maker.DYES[_active_dye]), HORIZONTAL_ALIGNMENT_CENTER, left_w - 12.0, 12, M.COL_SCREEN_DIM)
	for di in range(_dye_rects.size()):
		var dr := _dye_rects[di]
		var sw_col := Color("#D8CEBE")
		if di > 0 and di < Maker.RAMPS.size() and not (Maker.RAMPS[di] as Array).is_empty():
			var hex_i := int((Maker.RAMPS[di] as Array)[2])
			sw_col = Color.hex((hex_i << 8) | 255)
		draw_rect(dr, sw_col, true)
		draw_rect(dr, M.COL_HOT if di == _active_dye else M.COL_LINE, false, 2.0 if di == _active_dye else 1.0)

	if not _status_msg.is_empty():
		M.draw_text(self, f, Vector2(_body_rect.position.x + 6.0, _body_rect.end.y - 10.0), M.fit_text_px(_status_msg, left_w - 12.0, 12), HORIZONTAL_ALIGNMENT_CENTER, left_w - 12.0, 12, M.COL_ACCENT_TEXT)

	# Right Column: Garment Cards
	for c in _card_rects:
		var cr := c["rect"] as Rect2
		var it := c["item"] as Dictionary
		var gid := String(it.get("id", ""))
		var sl := String(it.get("slot", "outfit"))
		var is_worn := String(_draft_eq.get(sl, "")) == gid
		var in_cart := mode == "shop" and _cart_by_slot.has(sl) and String((_cart_by_slot[sl] as Dictionary).get("id", "")) == gid
		var cf := M.draw_keycap(self, cr, "mint" if (is_worn or in_cart) else "neutral", false, false)
		var gtex := _get_garment_thumb(sl, gid, _active_dye)
		if gtex != null:
			var tsz := 38.0 if _is_compact else 52.0
			draw_texture_rect(gtex, Rect2(roundf(cf.position.x + (cf.size.x - tsz) * 0.5), cf.position.y + 2.0, tsz, tsz), false)
		if in_cart or (mode == "wardrobe" and is_worn):
			M.draw_led(self, Vector2(cf.end.x - 8.0, cf.position.y + 8.0), true)
		var raw_nm := String(it.get("short", it.get("name", gid))) if _is_compact else String(it.get("name", gid))
		var nm := M.fit_text_px(raw_nm, cf.size.x - 6.0, 12)
		M.draw_text(self, f, Vector2(cf.position.x + 3.0, cf.end.y - (16.0 if mode == "shop" else 6.0)), nm, HORIZONTAL_ALIGNMENT_CENTER, cf.size.x - 6.0, 12, M.COL_ON_INK if (is_worn or in_cart) else M.COL_INK)
		if mode == "shop":
			var eff_p := _display_price(maxi(100, int(it.get("price", 1000))))
			var owned_now := closet != null and closet.owns(gid, _active_dye)
			var p_str := "已拥有" if owned_now else "%d" % eff_p
			M.draw_text(self, f, Vector2(cf.position.x + 3.0, cf.end.y - 4.0), p_str, HORIZONTAL_ALIGNMENT_CENTER, cf.size.x - 6.0, 12, M.COL_SCREEN_DIM if owned_now else M.COL_ACCENT_TEXT)

	var pf1 := M.draw_keycap(self, _page_prev_rect, "neutral", false, false)
	M.draw_text(self, f, Vector2(pf1.position.x, pf1.position.y + pf1.size.y * 0.72), "上一页", HORIZONTAL_ALIGNMENT_CENTER, pf1.size.x, 12, M.COL_INK)
	var pf2 := M.draw_keycap(self, _page_next_rect, "neutral", false, false)
	M.draw_text(self, f, Vector2(pf2.position.x, pf2.position.y + pf2.size.y * 0.72), "下一页", HORIZONTAL_ALIGNMENT_CENTER, pf2.size.x, 12, M.COL_INK)

	# Bottom Footer: Cart Summary + Undo + Single Coral CTA
	var sum_x := px + pad
	var sum_w := _undo_rect.position.x - sum_x - 8.0
	var sum_txt := ""
	if mode == "shop":
		sum_txt = ("清单 %d件 · %s" if _is_compact else "试穿清单 %d 件 · 共 %s 铃钱") % [_cart_by_slot.size(), IsleWalletScript.format_number(_cart_total_bells())]
	else:
		sum_txt = "实时试穿 · 点右侧确认换上"
	M.draw_text(self, f, Vector2(sum_x, _cta_rect.position.y + _cta_rect.size.y * 0.68), M.fit_text_px(sum_txt, sum_w, 12), HORIZONTAL_ALIGNMENT_LEFT, sum_w, 12, M.COL_INK)
	M.draw_icon_keycap(self, _undo_rect, "undo", "" if _is_compact else "还原", "neutral")
	M.draw_icon_keycap(self, _cta_rect, "bag" if mode == "shop" else "check", "选购穿走" if mode == "shop" else "换上这身", "coral")
