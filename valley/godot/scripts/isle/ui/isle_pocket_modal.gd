extends Control
class_name IslePocketModal
## MaiBot Millennium (千禧) Hardware 10x2 / 10x3 / 10x4 Stackable Pocket Modal.
## - Molded beige plastic chassis w/ 4-stripe retro emblem, cooling vents & engraved header groove
## - Recessed dot-matrix LCD tray containing tactile mechanical keycap item slots
## - EVERY occupied slot renders its REAL 32x32 3D isometric model thumbnail from IsleItemThumbBaker!
## - Dark oscilloscope Bells purse bar w/ click-to-split mechanical popover + capacity segmented meter
## - 1320x828 & 540x360 zero-overflow layout (fits all 40 slots at 540x360 with zero scrollbars!).

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const MBtn = preload("res://scripts/isle/ui/isle_millennium_button.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")
const IsleOnboardingScript = preload("res://scripts/isle/facilities/isle_onboarding.gd")
const IsleFoodEcologyScript = preload("res://scripts/isle/activities/isle_food_ecology.gd")

signal action_requested(action: String, slot_idx: int, extra: Dictionary)
signal closed()

var db: IsleContentDBScript
var pockets: IslePocketsScript
var wallet: IsleWalletScript
var onboarding: IsleOnboardingScript
var thumb_baker: Variant = null

var is_open: bool = false
var allow_lock := false
var _selected_slot: int = -1
var _hover_slot: int = -1
var _popover_open: bool = false
var _popover_actions: Array = [] # [{id, label, primary}]
var _popover_rect: Rect2 = Rect2()
var _popover_btn_rects: Array[Rect2] = []
var _bells_pop_open: bool = false
var _bells_pop_rect: Rect2 = Rect2()
var _bells_btn_rects: Array[Dictionary] = []

var _panel_rect: Rect2 = Rect2()
var _slot_rects: Array[Rect2] = []
var _bells_bar_rect: Rect2 = Rect2()
var _sort_btn: MBtn
var _close_btn: MBtn
var _is_compact: bool = false
var _tier: int = M.TIER_DESKTOP
var _pad: float = 12.0
var _top_h: float = 40.0
var _kstate: M.KeycapState = M.KeycapState.new()
var _pop_elapsed: float = 1.0
var _pop_animating: bool = false
var _pop_anchor: Vector2 = Vector2.ZERO


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	theme = ValleyPocketUiTheme.get_root_theme()
	set_process(false)

	_sort_btn = MBtn.new("sort", "整理", "normal", Vector2(64, 30), false, "整理")
	_sort_btn.pressed.connect(func() -> void:
		_close_popovers()
		action_requested.emit("sort", -1, {})
	)
	add_child(_sort_btn)

	_close_btn = MBtn.new("close", "关闭", "normal", Vector2(32, 30), true, "")
	_close_btn.pressed.connect(func() -> void: close_modal())
	add_child(_close_btn)
	resized.connect(_on_resized)


func _on_resized() -> void:
	if is_open:
		_compute_layout()
		queue_redraw()


func setup(p_db: IsleContentDBScript, p_pockets: IslePocketsScript, p_wallet: IsleWalletScript, p_onb: IsleOnboardingScript, p_baker: Variant = null) -> void:
	db = p_db
	pockets = p_pockets
	wallet = p_wallet
	onboarding = p_onb
	thumb_baker = p_baker


func open_modal() -> void:
	is_open = true
	visible = true
	_selected_slot = -1
	_kstate.reset(self)
	_close_popovers()
	_compute_layout()
	IsleMotionScript.animate_modal_open(self)
	ValleyPocketUiTheme.play_sfx("open", self)
	queue_redraw()


func close_modal() -> void:
	if not is_open:
		return
	is_open = false
	_close_popovers()
	_kstate.reset(self)
	IsleMotionScript.animate_modal_close(self, func() -> void:
		closed.emit()
	)


func refresh() -> void:
	if is_open:
		_compute_layout()
		queue_redraw()


func _close_popovers() -> void:
	_popover_open = false
	_popover_actions.clear()
	_bells_pop_open = false
	_pop_animating = false
	set_process(false)


func _start_popover_pop(anchor: Vector2) -> void:
	_pop_anchor = anchor
	if DisplayServer.get_name() == "headless":
		_pop_elapsed = 1.0
		_pop_animating = false
		set_process(false)
	else:
		_pop_elapsed = 0.0
		_pop_animating = true
		set_process(true)


func _process(delta: float) -> void:
	if not is_open or not _pop_animating:
		set_process(false)
		return
	_pop_elapsed += delta
	if _pop_elapsed >= IsleMotionScript.POPOVER_DUR_S + 0.06:
		_pop_animating = false
		set_process(false)
	queue_redraw()


static func _action_icon_for(aid: String) -> String:
	match aid:
		"pitch_tent": return "tent"
		"place_tailor_kit": return "shirt_pen"
		"wear_wetsuit": return "snorkel"
		"wear_garment": return "shirt"
		"learn_recipe": return "diy_card"
		"open_present": return "gift"
		"scatter_bait": return "fish"
		"prep_fresh": return "cooking_pot"
		"spoiled_to_compost": return "leaf"
		"spoiled_to_bait": return "fish"
		"discard_spoiled": return "close"
		"apply_compost": return "leaf"
		"use_medicine": return "heart"
		"plant": return "leaf"
		"equip", "unequip": return "tool_ring"
		"open_bag", "bury_bells": return "bell_bag"
		"eat": return "apple"
		"place": return "sofa"
		"split_one": return "sort"
		"drop": return "package"
		_: return "close"


func _compute_layout() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	_tier = M.ui_tier(vs)
	_is_compact = (_tier == M.TIER_TINY)
	var is_large := (_tier == M.TIER_DESKTOP and vs.x >= 840.0 and vs.y >= 500.0)
	var rows := maxi(2, (pockets.capacity if pockets != null else 20) / 10)
	var cell := 44.0 if _is_compact else (46.0 if _tier == M.TIER_WIDE_SHORT else (56.0 if is_large else 50.0))
	var gap := 4.0 if _tier != M.TIER_DESKTOP else (6.0 if is_large else 5.0)
	var top_h := 36.0 if not is_large else 54.0
	var bot_h := 32.0 if not is_large else 42.0
	var pad := 10.0 if not is_large else 18.0
	if rows >= 4 and not is_large:
		cell = 42.0 if _is_compact else (44.0 if _tier == M.TIER_WIDE_SHORT else 48.0)
		gap = 3.0 if _tier != M.TIER_DESKTOP else 4.0
		top_h = 34.0
		bot_h = 30.0
		pad = 8.0 if _is_compact else 10.0
	_pad = pad
	_top_h = top_h
	var grid_w := 10.0 * cell + 9.0 * gap
	var grid_h := float(rows) * cell + float(rows - 1) * gap
	var pw := minf(vs.x - 12.0, grid_w + pad * 2.0 + (16.0 if _is_compact else 20.0))
	var ph := minf(vs.y - 10.0, top_h + bot_h + grid_h + pad * 2.0 + (14.0 if rows >= 4 and _is_compact else 18.0))
	var px := roundf((vs.x - pw) * 0.5)
	var py := roundf((vs.y - ph) * 0.5)
	_panel_rect = Rect2(px, py, pw, ph)

	var btn_h := 24.0 if not is_large else 30.0
	var btn_y := roundf(py + (top_h - btn_h) * 0.5 + 1.0)
	if _is_compact:
		_close_btn.icon_only = true
		_sort_btn.icon_only = true
		_close_btn.set_key_size(Vector2(26.0, btn_h))
		_sort_btn.set_key_size(Vector2(26.0, btn_h))
		_close_btn.position = Vector2(roundf(px + pw - pad - 26.0), btn_y)
		_sort_btn.position = Vector2(roundf(_close_btn.position.x - 32.0), btn_y)
	else:
		_close_btn.icon_only = true
		_sort_btn.icon_only = false
		var cw_b := 32.0 if is_large else 28.0
		var sw_b := 64.0 if is_large else 58.0
		_close_btn.set_key_size(Vector2(cw_b, btn_h))
		_sort_btn.set_key_size(Vector2(sw_b, btn_h))
		_close_btn.position = Vector2(roundf(px + pw - pad - cw_b), btn_y)
		_sort_btn.position = Vector2(roundf(_close_btn.position.x - sw_b - 6.0), btn_y)

	_slot_rects.clear()
	var gx0 := roundf(px + (pw - grid_w) * 0.5)
	var gy0 := roundf(py + top_h + (10.0 if not is_large else 14.0))
	var cap := pockets.capacity if pockets != null else 20
	for i in range(cap):
		var col_i := i % 10
		var row_i := i / 10
		_slot_rects.append(Rect2(gx0 + float(col_i) * (cell + gap), gy0 + float(row_i) * (cell + gap), cell, cell))

	_bells_bar_rect = Rect2(roundf(px + pad), roundf(py + ph - bot_h - (4.0 if not is_large else 8.0)), 170.0 if _is_compact else (204.0 if not is_large else 234.0), bot_h - 4.0)


func _open_slot_popover(slot_idx: int) -> void:
	if pockets == null or db == null:
		return
	if _slot_rects.size() <= slot_idx:
		_compute_layout()
	if _slot_rects.size() <= slot_idx:
		return
	var sd := pockets.get_slot(slot_idx)
	if sd.is_empty():
		_close_popovers()
		return
	_bells_pop_open = false
	_selected_slot = slot_idx
	var iid := String(sd.get("id", ""))
	var cat := db.get_item_category(iid)
	var qty := int(sd.get("qty", 1))
	_popover_actions.clear()
	if iid == "camp_tent_kit":
		_popover_actions.append({"id": "pitch_tent", "label": "搭帐篷", "primary": true})
	elif iid == "tailor_kit":
		_popover_actions.append({"id": "place_tailor_kit", "label": "建衣坊", "primary": true})
	elif iid == "wetsuit_stripe" or iid == "wetsuit_leaf":
		_popover_actions.append({"id": "wear_wetsuit", "label": "穿上", "primary": true})
	elif not String(db.get_item(iid).get("wearable_slot", "")).is_empty():
		var w_slot := String(db.get_item(iid).get("wearable_slot", ""))
		_popover_actions.append({"id": "wear_garment", "label": "背上" if w_slot == "back" else ("穿上" if w_slot in ["outfit", "bottom", "shoes"] else "戴上"), "primary": true})
	elif iid == "diy_recipe_card":
		_popover_actions.append({"id": "learn_recipe", "label": "学习配方", "primary": true})
	elif iid == "balloon_present":
		_popover_actions.append({"id": "open_present", "label": "拆开", "primary": true})
	elif iid == "fish_bait":
		_popover_actions.append({"id": "scatter_bait", "label": "撒鱼饵", "primary": true})
	elif iid == "compost_mulch":
		_popover_actions.append({"id": "apply_compost", "label": "撒到花菜地", "primary": true})
	elif iid == "spoiled_food":
		_popover_actions.append({"id": "spoiled_to_compost", "label": "制成堆肥", "primary": true})
		_popover_actions.append({"id": "spoiled_to_bait", "label": "做成鱼饵"})
		_popover_actions.append({"id": "discard_spoiled", "label": "丢弃"})
	elif iid == "medicine":
		_popover_actions.append({"id": "use_medicine", "label": "服药", "primary": true})
	elif iid == "gyroid_fragment":
		_popover_actions.append({"id": "plant", "label": "埋入", "primary": true})
	elif iid == "potted_tree" or cat == "seed" or cat == "flower":
		_popover_actions.append({"id": "plant", "label": "栽种", "primary": true})
	elif cat == "tool":
		if pockets.equipped_slot == slot_idx:
			_popover_actions.append({"id": "unequip", "label": "收起"})
		else:
			_popover_actions.append({"id": "equip", "label": "装备", "primary": true})
	elif cat == "bells_bag":
		_popover_actions.append({"id": "open_bag", "label": "收入钱包", "primary": true})
		_popover_actions.append({"id": "bury_bells", "label": "埋入"})
	elif iid == "cafe_takeout_coffee":
		var sips := int((sd.get("meta", {}) as Dictionary).get("sips_left", 3)) if (sd.get("meta") is Dictionary) else 3
		_popover_actions.append({"id": "eat", "label": "喝一口 (%d)" % clampi(sips, 1, 3), "primary": true})
	elif db.get_edible_stamina(iid) > 0:
		_popover_actions.append({"id": "eat", "label": "享用", "primary": true})
		if iid in ["crop_pumpkin_orange", "crop_pumpkin_yellow", "crop_pumpkin_white", "crop_pumpkin_green"]:
			_popover_actions.append({"id": "plant", "label": "栽种"})
	if cat == "furniture" or cat == "fence":
		_popover_actions.append({"id": "place_3d", "label": "选位摆放", "primary": true})
		_popover_actions.append({"id": "place", "label": "摆放"})
	elif bool(IsleFoodEcologyScript.can_prep_live_critter(iid, db).get("ok", false)):
		_popover_actions.append({"id": "prep_fresh", "label": "处理成生鲜"})
	if qty > 1:
		_popover_actions.append({"id": "split_one", "label": "分出 1"})
	if iid != "camp_tent_kit":
		if allow_lock:
			_popover_actions.append({"id": "toggle_lock", "label": "解除锁定" if sd.get("meta", {}).get("locked", false) else "锁定"})
		_popover_actions.append({"id": "drop", "label": "放下"})
	_popover_actions.append({"id": "cancel", "label": "取消"})

	var sr: Rect2 = _slot_rects[slot_idx]
	var pop_w := 124.0 if _is_compact else 142.0
	var pill_h := 26.0 if _is_compact else 30.0
	var pill_gap := 5.0 if _is_compact else 6.0
	var pop_h := float(_popover_actions.size()) * pill_h + float(maxi(0, _popover_actions.size() - 1)) * pill_gap
	var px := sr.end.x + 8.0
	if px + pop_w > size.x - 8.0:
		px = sr.position.x - pop_w - 8.0
	var py := clampf(sr.position.y, 8.0, size.y - pop_h - 8.0)
	_popover_rect = Rect2(roundf(px), roundf(py), pop_w, pop_h)
	_popover_btn_rects.clear()
	for i in range(_popover_actions.size()):
		_popover_btn_rects.append(Rect2(_popover_rect.position.x, _popover_rect.position.y + float(i) * (pill_h + pill_gap), pop_w, pill_h))
	_popover_open = true
	_start_popover_pop(sr.get_center())
	queue_redraw()


func _open_bells_popover() -> void:
	_popover_open = false
	_bells_pop_open = true
	var pop_w := 136.0
	var pill_h := 26.0 if _is_compact else 30.0
	var pill_gap := 5.0 if _is_compact else 6.0
	var opts := [
		{"amount": 1000, "label": "1,000 G"},
		{"amount": 10000, "label": "10,000 G"},
		{"amount": 99000, "label": "99,000 G"},
	]
	var pop_h := float(opts.size()) * pill_h + float(maxi(0, opts.size() - 1)) * pill_gap
	var px := _bells_bar_rect.position.x
	var py := maxf(8.0, _bells_bar_rect.position.y - pop_h - 8.0)
	_bells_pop_rect = Rect2(roundf(px), roundf(py), pop_w, pop_h)
	_bells_btn_rects.clear()
	for i in range(opts.size()):
		_bells_btn_rects.append({
			"amount": opts[i]["amount"],
			"label": opts[i]["label"],
			"rect": Rect2(_bells_pop_rect.position.x, _bells_pop_rect.position.y + float(i) * (pill_h + pill_gap), pop_w, pill_h),
		})
	_start_popover_pop(_bells_bar_rect.get_center())
	ValleyPocketUiTheme.play_sfx("tab", self)
	queue_redraw()


func _collect_hit_rects() -> Dictionary:
	var hits: Dictionary = {}
	if _popover_open:
		for i in range(_popover_btn_rects.size()):
			hits["pop_%d" % i] = _popover_btn_rects[i]
		return hits
	if _bells_pop_open:
		for i in range(_bells_btn_rects.size()):
			hits["bell_%d" % i] = _bells_btn_rects[i]["rect"] as Rect2
		return hits
	hits["bells_bar"] = _bells_bar_rect
	for i in range(_slot_rects.size()):
		hits["slot_%d" % i] = _slot_rects[i]
	return hits


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		if (event as InputEventKey).keycode == KEY_ESCAPE:
			if _popover_open or _bells_pop_open:
				_close_popovers(); queue_redraw()
			else:
				close_modal()
			accept_event(); return
	_kstate.update(self, event, _collect_hit_rects())
	if event is InputEventMouseMotion:
		var mp: Vector2 = (event as InputEventMouseMotion).position
		var h := -1
		if not _popover_open and not _bells_pop_open:
			for i in range(_slot_rects.size()):
				if _slot_rects[i].has_point(mp):
					h = i
					break
		if h != _hover_slot:
			_hover_slot = h
			queue_redraw()
	elif event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			if _popover_open or _bells_pop_open:
				_close_popovers()
				queue_redraw()
			else:
				close_modal()
			accept_event()
			return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		if _popover_open:
			for i in range(_popover_btn_rects.size()):
				if _popover_btn_rects[i].has_point(mb.position):
					var aid := String((_popover_actions[i] as Dictionary).get("id", "cancel"))
					var sidx := _selected_slot
					_close_popovers()
					if aid != "cancel":
						action_requested.emit(aid, sidx, {})
					queue_redraw()
					accept_event()
					return
			_close_popovers()
			queue_redraw()
			accept_event()
			return
		if _bells_pop_open:
			for b in _bells_btn_rects:
				if (b["rect"] as Rect2).has_point(mb.position):
					var amt := int(b["amount"])
					_close_popovers()
					action_requested.emit("split_bells", -1, {"amount": amt})
					queue_redraw()
					accept_event()
					return
			_close_popovers()
			queue_redraw()
			accept_event()
			return
		if _bells_bar_rect.has_point(mb.position):
			_open_bells_popover()
			accept_event()
			return
		for i in range(_slot_rects.size()):
			if _slot_rects[i].has_point(mb.position):
				ValleyPocketUiTheme.play_sfx("press", self)
				var sd := pockets.get_slot(i) if pockets != null else {}
				if not sd.is_empty():
					_open_slot_popover(i)
				else:
					_selected_slot = i
					queue_redraw()
				accept_event()
				return
		if not _panel_rect.has_point(mb.position):
			close_modal()
			accept_event()


func _get_item_thumb(iid: String, var_s: String = "") -> Texture2D:
	if thumb_baker != null and thumb_baker.has_method("get_thumb"):
		var t: Variant = thumb_baker.call("get_thumb", iid, var_s)
		if t is Texture2D:
			return t as Texture2D
	return null


func _draw() -> void:
	if not is_open:
		return
	_compute_layout()
	var f := ValleyPocketUiTheme.get_pixel_font()
	if f == null:
		return

	# Backdrop & Molded Beige Plastic Hardware Chassis
	draw_rect(Rect2(Vector2.ZERO, size), M.COL_BACKDROP, true)
	M.draw_chassis(self, _panel_rect, true, M.COL_PANEL)

	var is_large := (_tier == M.TIER_DESKTOP and size.x >= 840.0 and size.y >= 500.0)
	var pad := _pad
	var hx := roundf(_panel_rect.position.x + pad)
	var hy := roundf(_panel_rect.position.y + ((_top_h - 24.0) * 0.5 if not is_large else 11.0))

	# 4-stripe Millennium retro emblem on top-left
	var ew: float = M.draw_rainbow_emblem(self, Vector2(hx, hy + (5.0 if not is_large else 8.0)), 10.0 if not is_large else 14.0)
	hx += ew + (6.0 if not is_large else 10.0)

	# Clean Millennium Header Title + Conditional Compact Item Inspector Pill (NO fake empty search-box!)
	var focus_idx := _selected_slot if (_popover_open and _selected_slot >= 0) else (_hover_slot if _hover_slot >= 0 else _selected_slot)
	var focus_iid := ""
	var focus_var := ""
	var item_banner := ""
	if pockets != null and focus_idx >= 0:
		var sd := pockets.get_slot(focus_idx)
		if not sd.is_empty():
			focus_iid = String(sd.get("id", ""))
			focus_var = String(sd.get("variant", ""))
			var nm := db.get_item_name(focus_iid) if db != null else focus_iid
			var q := int(sd.get("qty", 1))
			var nat_f := onboarding.native_fruit if onboarding != null else "fruit_apple"
			var sp := db.get_sell_price(focus_iid, nat_f) if db != null else 0
			var fi_b := IsleFoodEcologyScript.get_slot_freshness_info(sd, db)
			var fresh_s := ""
			if bool(fi_b.get("perishable", false)):
				fresh_s = " · %s%d%%" % [String(fi_b.get("state_zh", "新鲜")), int(fi_b.get("min_pct", 100))]
			elif bool(fi_b.get("is_live", false)):
				fresh_s = " · 活体"
			if _is_compact:
				item_banner = ("%s ×%d%s" % [nm, q, fresh_s]) if q > 1 else ("%s%s" % [nm, fresh_s])
			else:
				var price_s := (" · %s G" % IsleWalletScript.format_number(sp)) if sp > 0 else ""
				item_banner = ("%s ×%d%s%s" % [nm, q, fresh_s, price_s]) if q > 1 else ("%s%s%s" % [nm, fresh_s, price_s])

	var bub_h := 24.0 if not is_large else 34.0
	var right_lim := _sort_btn.position.x - (8.0 if not is_large else 46.0)
	if focus_iid.is_empty():
		var fsz := 12
		var ty_h := M.text_baseline_y(hy, bub_h, fsz)
		M.draw_text(self, f, Vector2(hx, ty_h), "随身口袋", HORIZONTAL_ALIGNMENT_LEFT, -1, fsz, M.COL_INK_DEEP, true)
		if not _is_compact and _sort_btn.position.x - (hx + 110.0) >= 34.0:
			M.draw_vent_louvers(self, _sort_btn.position.x - 8.0, roundf(hy + (bub_h - 12.0) * 0.5), 6, 12.0)
	else:
		var bub_w := minf(maxf(132.0, right_lim - hx), 340.0 if is_large else (right_lim - hx))
		var bub_r := Rect2(hx, hy, bub_w, bub_h)
		M.draw_lcd_screen(self, bub_r, false, false)
		var tx_start := bub_r.position.x + 8.0
		var ft := _get_item_thumb(focus_iid, focus_var)
		if ft != null:
			var tsz := 32.0 if bub_h >= 34.0 else 16.0
			M.draw_pixel_thumb(self, ft, Rect2(roundf(bub_r.position.x + 4.0), roundf(bub_r.position.y + (bub_h - tsz) * 0.5), tsz, tsz))
			tx_start = bub_r.position.x + tsz + 8.0
		var by_t := M.text_baseline_y(bub_r.position.y, bub_h, 12)
		M.draw_text(self, f, Vector2(roundf(tx_start), by_t), M.fit_text_px(item_banner, bub_r.end.x - tx_start - 6.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_INK)
		if is_large and _sort_btn.position.x - bub_r.end.x >= 34.0:
			M.draw_vent_louvers(self, _sort_btn.position.x - 8.0, roundf(hy + 11.0), 6, 12.0)

	# Engraved horizontal chassis groove under header
	var groove_y := roundf(_panel_rect.position.y + _top_h)
	M.draw_engraved_groove(self, _panel_rect.position.x + 10.0, groove_y, _panel_rect.size.x - 20.0)

	# Deeply Recessed Dot-Matrix LCD Bay holding the 10-column Pocket Matrix
	if not _slot_rects.is_empty():
		var first_r := _slot_rects[0]
		var last_r := _slot_rects[_slot_rects.size() - 1]
		var tray_pad := 6.0 if _is_compact else 8.0
		var lcd_r := Rect2(first_r.position - Vector2(tray_pad, tray_pad), (last_r.end - first_r.position) + Vector2(tray_pad * 2.0, tray_pad * 2.0))
		M.draw_lcd_screen(self, lcd_r, false, true)

	# Slots with REAL 3D Model Thumbnails!
	for i in range(_slot_rects.size()):
		var sr := _slot_rects[i]
		var sd := pockets.get_slot(i) if pockets != null else {}
		var occupied := not sd.is_empty()
		var is_eq := pockets != null and pockets.equipped_slot == i
		var is_sel := (i == _selected_slot and _popover_open)
		var is_hov := (i == _hover_slot)
		var face: Rect2 = M.draw_slot_keytile(self, sr, is_sel, is_eq, is_hov, occupied)

		if occupied:
			var iid := String(sd.get("id", ""))
			var var_s := String(sd.get("variant", ""))
			var qty := int(sd.get("qty", 1))
			var thumb := _get_item_thumb(iid, var_s)
			if thumb != null:
				# Strict integer 1:1 (32x32) or 2:1 (64x64) pixel thumb centered cleanly inside tile!
				var thumb_box := face.grow(-1.0)
				if qty > 1 and thumb_box.size.y >= 36.0:
					thumb_box.size.y -= 4.0
				M.draw_pixel_thumb(self, thumb, thumb_box)
			else:
				var def := db.get_item(iid) if db != null else {}
				var ic := M.get_duotone_icon(String(def.get("icon", "leaf_item")), 24, false)
				if ic != null:
					draw_texture(ic, Vector2(roundf(face.position.x + (face.size.x - 24.0) * 0.5), roundf(face.position.y + (face.size.y - 24.0) * 0.5)))

			# Stack count crisp pixel micro-capsule strictly below model zone!
			if qty > 1:
				var qs := str(qty)
				var qw := M.measure_text_px(qs, 12)
				var qr := Rect2(roundf(face.end.x - qw - 6.0), roundf(face.end.y - 13.0), qw + 6.0, 13.0)
				M._draw_round_box(self, qr, M.COL_SCREEN, M.COL_LINE, 1, 4)
				M.draw_text(self, f, Vector2(roundf(qr.position.x + 3.0), M.text_baseline_y(qr.position.y, qr.size.y, 12)), qs, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)

			# Glowing green hardware LED on equipped tool slot
			if is_eq:
				M.draw_led(self, Vector2(roundf(face.position.x + 2.0), roundf(face.position.y + 2.0)), true)
			else:
				var fi_s := IsleFoodEcologyScript.get_slot_freshness_info(sd, db)
				if bool(fi_s.get("perishable", false)):
					var st_s := String(fi_s.get("state", "fresh"))
					var show_dot := (st_s != "fresh") or (sd.get("meta", {}) is Dictionary and (sd.get("meta", {}) as Dictionary).has("fresh_u")) or String(fi_s.get("tier", "")) == "raw"
					if show_dot:
						var dot_c := Color("#58A452") if st_s == "fresh" else (Color("#E0A43E") if st_s == "aging" else Color("#D95C50"))
						var dr := Rect2(roundf(face.end.x - 9.0), roundf(face.position.y + 2.0), 7.0, 7.0)
						M._draw_round_box(self, dr, dot_c, M.COL_LINE, 1, 2)
						draw_rect(Rect2(dr.position.x + 2.0, dr.position.y + 1.0, 1.0, 1.0), Color("#FFFBF0", 0.85), true)

	# Bottom-Left Warm Recessed Bells Purse Module (balanced visual weight w/ right meter!)
	M.draw_lcd_screen(self, _bells_bar_rect, false, false)
	var b_ic := M.get_duotone_icon("bell_bag", 12, false)
	if b_ic != null:
		draw_texture(b_ic, Vector2(roundf(_bells_bar_rect.position.x + 9.0), roundf(_bells_bar_rect.position.y + (_bells_bar_rect.size.y - 12.0) * 0.5)))
	var bells_n := wallet.pocket_bells if wallet != null else 0
	var bells_s := "%s G" % IsleWalletScript.format_number(bells_n)
	var bl_y := M.text_baseline_y(_bells_bar_rect.position.y, _bells_bar_rect.size.y, 12)
	M.draw_text(self, f, Vector2(roundf(_bells_bar_rect.position.x + 26.0), bl_y), bells_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ACCENT_TEXT)

	# Bottom-Right Segmented Capacity Meter + Used/Cap Readout
	if pockets != null:
		var used := pockets.count_used_slots()
		var cap := maxi(1, pockets.capacity)
		var cap_s := "%d / %d" % [used, cap]
		var cap_w := M.measure_text_px(cap_s, 12)
		var cap_x := roundf(_panel_rect.end.x - pad - cap_w)
		M.draw_text(self, f, Vector2(cap_x, bl_y), cap_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK)
		if not _is_compact:
			var meter_r := Rect2(roundf(cap_x - 104.0), roundf(_bells_bar_rect.position.y + (_bells_bar_rect.size.y - 14.0) * 0.5), 94.0, 14.0)
			M.draw_segmented_meter(self, meter_r, float(used) / float(cap), 10, M.COL_METER)

	# Floating Rounded Bouncy Action Pills matching IsleContextMenu (130ms pop-in!)
	if _popover_open:
		for i in range(_popover_actions.size()):
			var ad: Dictionary = _popover_actions[i] as Dictionary
			var target_r := _popover_btn_rects[i]
			var raw_u := 1.0 if not _pop_animating else clampf((_pop_elapsed - float(i) * 0.018) / IsleMotionScript.POPOVER_DUR_S, 0.0, 1.0)
			if raw_u <= 0.001:
				continue
			var b_val := 1.0 if raw_u >= 1.0 else IsleMotionScript.ease_out_gentle_back(raw_u)
			var sc := 1.0 if raw_u >= 1.0 else clampf(0.84 + 0.16 * b_val, 0.80, 1.04)
			var pk := "pop_%d" % i
			var is_hov := _kstate.is_hovered(pk)
			var is_prs := _kstate.is_pressed(pk)
			var lift := -1.5 if (is_hov and not is_prs and raw_u >= 1.0) else 0.0
			var cur_c := target_r.get_center() + Vector2(0.0, lift)
			if raw_u < 1.0:
				cur_c = _pop_anchor.lerp(target_r.get_center(), clampf(0.70 + 0.30 * b_val, 0.0, 1.05))
			var dw := roundf(target_r.size.x * sc)
			var dh := roundf(target_r.size.y * sc)
			var rr := Rect2(roundf(cur_c.x - dw * 0.5), roundf(cur_c.y - dh * 0.5), dw, dh)
			M._draw_round_box(self, Rect2(rr.position + Vector2(1.0, 3.0), rr.size), M.COL_FLOAT_SHADOW, Color(0, 0, 0, 0), 0, 10)
			var is_prim := bool(ad.get("primary", false))
			var tone := "coral" if is_prim else ("mint" if is_hov else "normal")
			var aid := String(ad.get("id", "cancel"))
			M.draw_icon_keycap(self, rr, _action_icon_for(aid), String(ad.get("label", "")), tone, is_prs, is_hov)

	# Floating Rounded Bouncy Bells Split Pills matching IsleContextMenu (130ms pop-in!)
	if _bells_pop_open:
		for i in range(_bells_btn_rects.size()):
			var b := _bells_btn_rects[i]
			var target_r: Rect2 = b["rect"] as Rect2
			var raw_u := 1.0 if not _pop_animating else clampf((_pop_elapsed - float(i) * 0.020) / IsleMotionScript.POPOVER_DUR_S, 0.0, 1.0)
			if raw_u <= 0.001:
				continue
			var b_val := 1.0 if raw_u >= 1.0 else IsleMotionScript.ease_out_gentle_back(raw_u)
			var sc := 1.0 if raw_u >= 1.0 else clampf(0.84 + 0.16 * b_val, 0.80, 1.04)
			var ok := wallet != null and wallet.pocket_bells >= int(b["amount"])
			var bk := "bell_%d" % i
			var is_hov := ok and _kstate.is_hovered(bk)
			var is_prs := ok and _kstate.is_pressed(bk)
			var lift := -1.5 if (is_hov and not is_prs and raw_u >= 1.0) else 0.0
			var cur_c := target_r.get_center() + Vector2(0.0, lift)
			if raw_u < 1.0:
				cur_c = _pop_anchor.lerp(target_r.get_center(), clampf(0.70 + 0.30 * b_val, 0.0, 1.05))
			var dw := roundf(target_r.size.x * sc)
			var dh := roundf(target_r.size.y * sc)
			var rr := Rect2(roundf(cur_c.x - dw * 0.5), roundf(cur_c.y - dh * 0.5), dw, dh)
			M._draw_round_box(self, Rect2(rr.position + Vector2(1.0, 3.0), rr.size), M.COL_FLOAT_SHADOW, Color(0, 0, 0, 0), 0, 10)
			var tone := ("mint" if is_hov else "normal") if ok else "locked"
			M.draw_icon_keycap(self, rr, "bell_bag", String(b["label"]), tone, is_prs, is_hov)
