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
const IsleHarborSharedItemsScript = preload("res://scripts/isle/social/isle_harbor_shared_items.gd")
const IsleShopScript = preload("res://scripts/isle/facilities/isle_shop.gd")

signal action_requested(action: String, slot_idx: int, extra: Dictionary)
signal closed()

var db: IsleContentDBScript
var pockets: IslePocketsScript
var wallet: IsleWalletScript
var onboarding: IsleOnboardingScript
var thumb_baker: Variant = null

var is_open: bool = false
var bound_cid: String = "clover"
var bound_control_seq: int = -1
var resident_name: String = ""
var allow_lock := false
var on_harbor_mode: bool = false
var in_harbor_interior: bool = false
var in_interior: bool = false
var is_swimming: bool = false
var _selected_slot: int = -1
var _hover_slot: int = -1
var _popover_open: bool = false
var _popover_item_snap: Dictionary = {}
var _popover_actions: Array = [] # [{id, label, primary}]
var _popover_rect: Rect2 = Rect2()
var _popover_btn_rects: Array[Rect2] = []
var _bells_pop_open: bool = false
var _bells_pop_rect: Rect2 = Rect2()
var _bells_btn_rects: Array[Dictionary] = []
var _split_pop_open: bool = false
var _split_slot: int = -1
var _split_item_snap: Dictionary = {}
var _split_qty: int = 1
var _split_max: int = 1
var _split_pop_rect: Rect2 = Rect2()
var _split_btn_rects: Dictionary = {} # minus, plus, slider, confirm
var _split_slider_dragging: bool = false

# Direct drag-and-drop reordering / stacking / swapping across pocket slots
var _drag_press_slot: int = -1
var _drag_press_pos: Vector2 = Vector2.ZERO
var _drag_press_sig: String = ""
var _drag_press_snap: Dictionary = {}
var _drag_active: bool = false
var _drag_pos: Vector2 = Vector2.ZERO
var _drag_target_slot: int = -1
var _drag_lift_t: float = 0.0
var _settle_ghosts: Array[Dictionary] = []
const DRAG_THRESHOLD_PX: float = 6.0
const DRAG_LIFT_DUR_S: float = 0.075
const DRAG_SETTLE_DUR_S: float = 0.11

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
var _pockets_has_peek: int = -1
var _layout_dirty: bool = true
var _layout_vp_size: Vector2 = Vector2(-1.0, -1.0)
var _layout_cap: int = -1
var _hit_rects_cache: Dictionary = {}
var _hit_rects_dirty: bool = true


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	theme = ValleyPocketUiTheme.get_root_theme()
	set_process(false)

	_sort_btn = MBtn.new("sort", "整理口袋", "normal", Vector2(32, 30), true, "")
	_sort_btn.pressed.connect(func() -> void:
		_close_popovers()
		action_requested.emit("sort", -1, {"bound_cid": bound_cid, "bound_control_seq": bound_control_seq})
	)
	add_child(_sort_btn)

	_close_btn = MBtn.new("close", "关闭", "normal", Vector2(32, 30), true, "")
	_close_btn.pressed.connect(func() -> void: close_modal())
	add_child(_close_btn)
	resized.connect(_on_resized)


func _on_resized() -> void:
	if is_open:
		_reset_drag()
		_close_popovers()
		_layout_dirty = true
		_compute_layout()
		queue_redraw()


func setup(p_db: IsleContentDBScript, p_pockets: IslePocketsScript, p_wallet: IsleWalletScript, p_onb: IsleOnboardingScript, p_baker: Variant = null) -> void:
	db = p_db
	pockets = p_pockets
	_pockets_has_peek = -1
	wallet = p_wallet
	onboarding = p_onb
	thumb_baker = p_baker


func _peek_slot(idx: int) -> Dictionary:
	if pockets == null:
		return {}
	if _pockets_has_peek < 0:
		_pockets_has_peek = 1 if pockets.has_method("peek_slot") else 0
	if _pockets_has_peek == 1:
		return pockets.call("peek_slot", idx) as Dictionary
	return pockets.get_slot(idx)


func open_modal_for(
	cid: String,
	p_pockets: IslePocketsScript,
	p_wallet: IsleWalletScript,
	p_name: String = "",
	p_control_seq: int = -1
) -> void:
	bound_cid = cid.strip_edges().to_lower() if not cid.strip_edges().is_empty() else "clover"
	bound_control_seq = p_control_seq
	resident_name = p_name.strip_edges()
	pockets = p_pockets
	_pockets_has_peek = -1
	wallet = p_wallet
	open_modal()


func get_header_title() -> String:
	if not resident_name.is_empty():
		return "%s的口袋" % resident_name
	if bound_cid == "starter_uchi":
		return "搭档的口袋"
	return "随身口袋"


func get_header_layout_audit() -> Dictionary:
	## Pure geometry audit for header title + buttons at any resolution (1320x828 / 540x360).
	_compute_layout()
	var is_large := (_tier == M.TIER_DESKTOP and size.x >= 840.0 and size.y >= 500.0)
	var hx := roundf(_panel_rect.position.x + _pad)
	var hy := roundf(_panel_rect.position.y + ((_top_h - 24.0) * 0.5 if not is_large else 11.0))
	var ew := 20.0 if not is_large else 26.0
	hx += ew + (6.0 if not is_large else 10.0)
	var bub_h := 24.0 if not is_large else 34.0
	var max_w := maxf(24.0, _sort_btn.position.x - hx - 8.0)
	var raw_title := get_header_title()
	var fit_title := M.fit_text_px(raw_title, max_w, 12)
	var title_w := M.measure_text_px(fit_title, 12)
	var title_r := Rect2(hx, hy, title_w, bub_h)
	var sort_r := Rect2(_sort_btn.position, _sort_btn.size)
	var close_r := Rect2(_close_btn.position, _close_btn.size)
	var overlaps := 0
	if title_r.intersects(sort_r) or title_r.intersects(close_r) or sort_r.intersects(close_r):
		overlaps += 1
	var overflow := 0
	if _panel_rect.position.x < 0.0 or _panel_rect.position.y < 0.0 or _panel_rect.end.x > size.x or _panel_rect.end.y > size.y:
		overflow += 1
	if title_r.end.x > sort_r.position.x - 4.0:
		overflow += 1
	return {
		"title": raw_title,
		"rendered_title": fit_title,
		"truncated": fit_title != raw_title,
		"overlaps": overlaps,
		"overflow": overflow,
		"title_rect": title_r,
		"sort_rect": sort_r,
		"close_rect": close_r,
		"panel_rect": _panel_rect,
	}


func open_modal() -> void:
	is_open = true
	visible = true
	_selected_slot = -1
	_hover_slot = -1
	_settle_ghosts.clear()
	_reset_drag()
	_close_popovers()
	_layout_dirty = true
	_compute_layout()
	IsleMotionScript.animate_modal_open(self)
	ValleyPocketUiTheme.play_sfx("pocket_open", self)
	queue_redraw()


func close_modal() -> void:
	if not is_open:
		return
	is_open = false
	_settle_ghosts.clear()
	_reset_drag()
	_close_popovers()
	IsleMotionScript.animate_modal_close(self, func() -> void:
		closed.emit()
	)


func refresh() -> void:
	if is_open:
		if _drag_press_slot >= 0 and _slot_drag_sig(_peek_slot(_drag_press_slot)) != _drag_press_sig:
			_reset_drag()
		if _selected_slot >= 0 and _peek_slot(_selected_slot).is_empty():
			_selected_slot = -1
		if _split_pop_open:
			var sp_sd := _peek_slot(_split_slot)
			var sp_q := int(sp_sd.get("qty", 1))
			if sp_sd.is_empty() or sp_q <= 1:
				_close_popovers()
			else:
				_split_max = sp_q - 1
				_split_qty = clampi(_split_qty, 1, _split_max)
		elif _popover_open:
			if _selected_slot < 0 or _peek_slot(_selected_slot).is_empty():
				_close_popovers()
		_layout_dirty = true
		_compute_layout()
		queue_redraw()


static func _slot_drag_sig(sd: Dictionary) -> String:
	if sd.is_empty():
		return ""
	return "%s|%d|%s" % [String(sd.get("id", "")), int(sd.get("qty", 1)), String(sd.get("variant", ""))]


func _sync_process_state() -> void:
	if not is_open or DisplayServer.get_name() == "headless":
		set_process(false)
		return
	var need := (
		_pop_animating
		or (_drag_active and _drag_lift_t < 1.0 and not IsleMotionScript.is_reduced_motion())
		or (not _settle_ghosts.is_empty())
	)
	set_process(need)


func _sync_drag_cursor() -> void:
	if not _drag_active or _drag_press_slot < 0:
		mouse_default_cursor_shape = Control.CURSOR_ARROW
		return
	if _drag_target_slot >= 0 and _drag_target_slot != _drag_press_slot:
		mouse_default_cursor_shape = Control.CURSOR_CAN_DROP
		return
	if _drag_target_slot < 0:
		var od := _resolve_outside_drop_state(_drag_press_slot, _drag_pos)
		var od_m := String(od.get("mode", ""))
		if od_m == "blocked":
			mouse_default_cursor_shape = Control.CURSOR_FORBIDDEN
			return
		if od_m in ["drop", "harbor_drop"]:
			mouse_default_cursor_shape = Control.CURSOR_CAN_DROP
			return
	mouse_default_cursor_shape = Control.CURSOR_DRAG


func _current_drag_ghost_pos(src_slot: int) -> Vector2:
	if src_slot < 0 or src_slot >= _slot_rects.size():
		return _drag_pos.round()
	var lift_dy := 0.0 if IsleMotionScript.is_reduced_motion() else roundf(-3.0 * IsleMotionScript.ease_out_ui(_drag_lift_t))
	return (_slot_rects[src_slot].position + _drag_pos - _drag_press_pos + Vector2(0.0, lift_dy)).round()


func _spawn_settle_ghost(sd: Dictionary, from_pos: Vector2, to_slot: int) -> void:
	if sd.is_empty() or DisplayServer.get_name() == "headless" or IsleMotionScript.is_reduced_motion():
		return
	if to_slot < 0 or to_slot >= _slot_rects.size():
		return
	var dst_pos := _slot_rects[to_slot].position.round()
	if from_pos.distance_squared_to(dst_pos) < 4.0:
		return
	if _settle_ghosts.size() >= 4:
		_settle_ghosts.pop_front()
	_settle_ghosts.append({
		"id": String(sd.get("id", "")),
		"variant": String(sd.get("variant", "")),
		"qty": int(sd.get("qty", 1)),
		"from_pos": from_pos.round(),
		"to_pos": dst_pos,
		"size": _slot_rects[to_slot].size,
		"elapsed": 0.0,
	})
	_sync_process_state()


func _reset_drag() -> void:
	_drag_press_slot = -1
	_drag_press_sig = ""
	_drag_press_snap = {}
	_drag_active = false
	_drag_target_slot = -1
	_drag_lift_t = 0.0
	_split_slider_dragging = false
	mouse_default_cursor_shape = Control.CURSOR_ARROW
	_sync_process_state()


func _close_popovers() -> void:
	_kstate.reset(self)
	_popover_open = false
	_popover_item_snap = {}
	_popover_actions.clear()
	_popover_btn_rects.clear()
	_bells_pop_open = false
	_bells_btn_rects.clear()
	_split_pop_open = false
	_split_slot = -1
	_split_item_snap = {}
	_split_btn_rects.clear()
	_split_slider_dragging = false
	_hit_rects_dirty = true
	_pop_animating = false
	_sync_process_state()


func _start_popover_pop(anchor: Vector2) -> void:
	_pop_anchor = anchor
	if DisplayServer.get_name() == "headless" or IsleMotionScript.is_reduced_motion():
		_pop_elapsed = 1.0
		_pop_animating = false
		_sync_process_state()
	else:
		_pop_elapsed = 0.0
		_pop_animating = true
		_sync_process_state()


func _process(delta: float) -> void:
	if not is_open:
		_settle_ghosts.clear()
		set_process(false)
		return
	var dt := maxf(delta, 0.0)
	if _pop_animating:
		_pop_elapsed += dt
		if _pop_elapsed >= IsleMotionScript.POPOVER_DUR_S:
			_pop_animating = false
	if _drag_active and _drag_lift_t < 1.0:
		if IsleMotionScript.is_reduced_motion():
			_drag_lift_t = 1.0
		else:
			_drag_lift_t = minf(1.0, _drag_lift_t + dt / DRAG_LIFT_DUR_S)
	if not _settle_ghosts.is_empty():
		var kept: Array[Dictionary] = []
		for sg in _settle_ghosts:
			var next_e := float(sg.get("elapsed", 0.0)) + dt
			if not IsleMotionScript.is_reduced_motion() and next_e < DRAG_SETTLE_DUR_S:
				var upd := sg.duplicate()
				upd["elapsed"] = next_e
				kept.append(upd)
		_settle_ghosts = kept
	_sync_process_state()
	queue_redraw()


static func _action_icon_for(aid: String) -> String:
	match aid:
		"pitch_tent": return "tent"
		"place_partner_cabin": return "home"
		"place_tailor_kit": return "shirt_pen"
		"wear_wetsuit": return "snorkel"
		"wear_garment": return "shirt"
		"learn_recipe": return "diy_card"
		"register_record": return "music"
		"open_present": return "gift"
		"scatter_bait": return "fish_bait"
		"prep_fresh": return "cooking_pot"
		"spoiled_to_compost": return "leaf"
		"spoiled_to_bait": return "fish_bait"
		"discard_spoiled": return "close"
		"apply_compost": return "leaf"
		"use_medicine": return "heart"
		"plant": return "leaf"
		"equip", "unequip": return "tool_ring"
		"open_bag", "bury_bells", "redeem_voucher": return "bell_bag"
		"open_airport": return "plane"
		"eat": return "apple"
		"place", "place_3d", "harbor_place": return "sofa"
		"harbor_drop": return "gift"
		"tabletop_play": return "book"
		"tabletop_inspect": return "diy_card"
		"split_one", "split_pick": return "sort"
		"toggle_lock": return "lock"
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
	var cell := 44.0 if _is_compact else (56.0 if is_large else 48.0)
	var gap := M.SP_4 if not is_large else M.SP_8
	var top_h := 36.0 if not is_large else 48.0
	var bot_h := 32.0 if not is_large else 40.0
	var pad := M.SP_12 if not is_large else M.SP_16
	var tray_pad := M.SP_4 if (_is_compact and rows >= 4) else M.SP_8
	if rows >= 4 and not is_large:
		cell = 44.0
		gap = M.SP_4
		top_h = 32.0 if _is_compact else 36.0
		bot_h = 28.0 if _is_compact else 32.0
		pad = M.SP_8 if _is_compact else M.SP_12
	_pad = pad
	_top_h = top_h
	# Fit whole cells first so the tray, header buttons and purse share the same rails.
	var sec_gap := M.SP_8 if (rows >= 4 and not is_large) else M.SP_12
	var frame_w := 2 * (tray_pad + pad) + 9 * gap
	var frame_h := top_h + bot_h + pad + 2 * (sec_gap + tray_pad) + (rows - 1) * gap
	cell = minf(cell, floorf((vs.x - M.SP_8 - frame_w) / 10.0))
	cell = minf(cell, floorf((vs.y - M.SP_8 - frame_h) / rows))
	var grid_w := 10.0 * cell + 9.0 * gap
	var pw := grid_w + 2 * (pad + tray_pad)
	var ph := rows * cell + frame_h
	var px := roundf((vs.x - pw) * 0.5)
	var py := roundf((vs.y - ph) * 0.5)
	_panel_rect = Rect2(px, py, pw, ph)

	var btn_h := M.H_KEY_SM if not is_large else M.H_KEY_MD
	var btn_y := roundf(py + (top_h - btn_h) * 0.5)
	var gx0 := roundf(px + (pw - grid_w) * 0.5)
	var tray_left := roundf(gx0 - tray_pad)
	var tray_right := roundf(gx0 + grid_w + tray_pad)
	var close_w := 32.0 if is_large else 28.0
	var sort_w := close_w
	_close_btn.set_key_size(Vector2(close_w, btn_h))
	_sort_btn.set_key_size(Vector2(sort_w, btn_h))
	_close_btn.position = Vector2(tray_right - close_w, btn_y)
	_sort_btn.position = Vector2(_close_btn.position.x - sort_w - M.SP_8, btn_y)

	_slot_rects.clear()
	var gy0 := roundf(py + top_h + sec_gap + tray_pad)
	var cap := pockets.capacity if pockets != null else 20
	for i in range(cap):
		var col_i := i % 10
		var row_i := i / 10
		_slot_rects.append(Rect2(gx0 + float(col_i) * (cell + gap), gy0 + float(row_i) * (cell + gap), cell, cell))

	# Align Bells purse module strictly to the exact left edge of the recessed LCD tray!
	var footer_h := bot_h - M.SP_4
	_bells_bar_rect = Rect2(tray_left, roundf(py + ph - pad - footer_h), 172.0 if _is_compact else (204.0 if not is_large else 236.0), footer_h)
	_layout_dirty = false
	_layout_vp_size = vs
	_layout_cap = cap
	_hit_rects_dirty = true


func _open_slot_popover(slot_idx: int) -> void:
	if pockets == null or db == null:
		return
	if _slot_rects.size() <= slot_idx:
		_compute_layout()
	if _slot_rects.size() <= slot_idx:
		return
	var sd := _peek_slot(slot_idx)
	if sd.is_empty():
		_close_popovers()
		return
	_bells_pop_open = false
	_selected_slot = slot_idx
	# Capture item snapshot at popover OPEN time (never at submit time!) for strict TOCTOU rejection.
	_popover_item_snap = sd.duplicate(true)
	var iid := String(sd.get("id", ""))
	var cat := db.get_item_category(iid)
	var qty := int(sd.get("qty", 1))
	_popover_actions.clear()
	if bound_cid != "clover":
		if iid == "wetsuit_stripe" or iid == "wetsuit_leaf":
			_popover_actions.append({"id": "wear_wetsuit", "label": "穿上", "primary": true})
		elif not String(db.get_item(iid).get("wearable_slot", "")).is_empty():
			var w_slot_r := String(db.get_item(iid).get("wearable_slot", ""))
			_popover_actions.append({"id": "wear_garment", "label": "背上" if w_slot_r == "back" else ("穿上" if w_slot_r in ["outfit", "bottom", "shoes"] else "戴上"), "primary": true})
		elif cat == "tool":
			if pockets.equipped_slot == slot_idx:
				_popover_actions.append({"id": "unequip", "label": "收起"})
			else:
				_popover_actions.append({"id": "equip", "label": "装备", "primary": true})
		elif cat == "bells_bag":
			_popover_actions.append({"id": "open_bag", "label": "收入钱包", "primary": true})
		elif iid == "cafe_takeout_coffee":
			var sips_r := int((sd.get("meta", {}) as Dictionary).get("sips_left", 3)) if (sd.get("meta") is Dictionary) else 3
			_popover_actions.append({"id": "eat", "label": "喝一口 (%d)" % clampi(sips_r, 1, 3), "primary": true})
			if pockets.equipped_slot == slot_idx:
				_popover_actions.append({"id": "unequip", "label": "收起"})
			else:
				_popover_actions.append({"id": "equip", "label": "拿在手上"})
		elif db.get_edible_stamina(iid) > 0:
			_popover_actions.append({"id": "eat", "label": "享用", "primary": true})
		if qty == 2:
			_popover_actions.append({"id": "split_one", "label": "分出 1"})
		elif qty > 2:
			_popover_actions.append({"id": "split_pick", "label": "拆分"})
		if allow_lock:
			var is_p_locked := bool((sd.get("meta", {}) as Dictionary).get("locked", false)) if (sd.get("meta") is Dictionary) else false
			_popover_actions.append({"id": "toggle_lock", "label": "解除锁定" if is_p_locked else "锁定", "icon": "unlock" if is_p_locked else "lock"})
		if not on_harbor_mode and iid not in ["camp_tent_kit", "partner_cabin_kit", "harbor_pass"]:
			_popover_actions.append({"id": "drop", "label": "放下"})
	elif iid == "camp_tent_kit":
		if not on_harbor_mode:
			_popover_actions.append({"id": "pitch_tent", "label": "搭帐篷", "primary": true})
	elif iid == "partner_cabin_kit":
		if not on_harbor_mode:
			_popover_actions.append({"id": "place_partner_cabin", "label": "安放搭档小屋", "primary": true})
	elif iid == "tailor_kit":
		if not on_harbor_mode:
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
		if not on_harbor_mode:
			_popover_actions.append({"id": "apply_compost", "label": "撒到花菜地", "primary": true})
	elif iid == "spoiled_food":
		_popover_actions.append({"id": "spoiled_to_compost", "label": "制成堆肥", "primary": true})
		_popover_actions.append({"id": "spoiled_to_bait", "label": "做成鱼饵"})
		_popover_actions.append({"id": "discard_spoiled", "label": "丢弃"})
	elif iid == "medicine":
		_popover_actions.append({"id": "use_medicine", "label": "服药", "primary": true})
	elif iid == "gyroid_fragment":
		if not on_harbor_mode:
			_popover_actions.append({"id": "plant", "label": "埋入", "primary": true})
	elif iid == "potted_tree" or cat == "seed" or cat == "flower":
		if not on_harbor_mode:
			_popover_actions.append({"id": "plant", "label": "栽种", "primary": true})
	elif cat == "tool":
		if pockets.equipped_slot == slot_idx:
			_popover_actions.append({"id": "unequip", "label": "收起"})
		else:
			_popover_actions.append({"id": "equip", "label": "装备", "primary": true})
	elif iid == "bell_voucher":
		_popover_actions.append({"id": "redeem_voucher", "label": "兑换 3,000 G", "primary": true})
	elif iid == "nook_miles_ticket":
		_popover_actions.append({"id": "open_airport", "label": "使用远行券", "primary": true})
	elif iid == "harbor_pass":
		if not on_harbor_mode:
			_popover_actions.append({"id": "open_airport", "label": "前往海港", "primary": true})
	elif cat == "bells_bag":
		_popover_actions.append({"id": "open_bag", "label": "收入钱包", "primary": true})
		if not on_harbor_mode:
			_popover_actions.append({"id": "bury_bells", "label": "埋入"})
	elif iid == "cafe_takeout_coffee":
		var sips := int((sd.get("meta", {}) as Dictionary).get("sips_left", 3)) if (sd.get("meta") is Dictionary) else 3
		_popover_actions.append({"id": "eat", "label": "喝一口 (%d)" % clampi(sips, 1, 3), "primary": true})
		if pockets.equipped_slot == slot_idx:
			_popover_actions.append({"id": "unequip", "label": "收起"})
		else:
			_popover_actions.append({"id": "equip", "label": "拿在手上"})
	elif db.get_edible_stamina(iid) > 0:
		_popover_actions.append({"id": "eat", "label": "享用", "primary": true})
		if not on_harbor_mode and (cat == "fruit" or iid.begins_with("crop_pumpkin_")):
			_popover_actions.append({"id": "plant", "label": "栽种"})
	if bound_cid == "clover":
		var is_music_rec := db.item_has_tag(iid, "music_record")
		var raw_m_tt: Dictionary = sd.get("meta", {}) as Dictionary if (sd.get("meta") is Dictionary) else {}
		var is_tabletop_box := (not String(raw_m_tt.get("tabletop_box_id", "")).strip_edges().is_empty()) or db.item_has_tag(iid, "tabletop_box")
		if is_tabletop_box:
			_popover_actions.append({"id": "tabletop_play", "label": "开桌游玩", "icon": "book", "primary": true})
			_popover_actions.append({"id": "tabletop_inspect", "label": "查看与编辑", "icon": "diy_card"})
		if is_music_rec:
			_popover_actions.append({"id": "register_record", "label": "收录曲目", "icon": "music", "primary": true})
		if cat == "furniture" or cat == "fence":
			if not on_harbor_mode:
				_popover_actions.append({"id": "place_3d", "label": "摆放", "icon": "sofa", "primary": (not is_music_rec) and (not is_tabletop_box)})
		elif bool(IsleFoodEcologyScript.can_prep_live_critter(iid, db).get("ok", false)):
			_popover_actions.append({"id": "prep_fresh", "label": "处理成生鲜"})
		if on_harbor_mode and not in_harbor_interior:
			if bool(IsleHarborSharedItemsScript.can_place_in_harbor(sd, db).get("ok", false)):
				_popover_actions.append({"id": "harbor_place", "label": "在海港摆放", "icon": "sofa", "primary": (not is_music_rec) and (not is_tabletop_box)})
			if bool(IsleHarborSharedItemsScript.can_drop_in_harbor(sd, slot_idx, pockets, db).get("ok", false)):
				_popover_actions.append({"id": "harbor_drop", "label": "赠送桌游盒" if is_tabletop_box else "放在地上", "icon": "gift"})
		if qty == 2:
			_popover_actions.append({"id": "split_one", "label": "分出 1"})
		elif qty > 2:
			_popover_actions.append({"id": "split_pick", "label": "拆分"})
		if iid not in ["camp_tent_kit", "partner_cabin_kit", "harbor_pass"]:
			if allow_lock:
				var is_item_locked := bool((sd.get("meta", {}) as Dictionary).get("locked", false)) if (sd.get("meta") is Dictionary) else false
				_popover_actions.append({"id": "toggle_lock", "label": "解除锁定" if is_item_locked else "锁定", "icon": "unlock" if is_item_locked else "lock"})
			if not on_harbor_mode:
				_popover_actions.append({"id": "drop", "label": "放下"})
		elif iid == "harbor_pass" and allow_lock:
			var is_hp_locked := bool((sd.get("meta", {}) as Dictionary).get("locked", false)) if (sd.get("meta") is Dictionary) else false
			_popover_actions.append({"id": "toggle_lock", "label": "解除锁定" if is_hp_locked else "锁定", "icon": "unlock" if is_hp_locked else "lock"})

	var sr: Rect2 = _slot_rects[slot_idx]
	var pop_w := 128.0 if _is_compact else 144.0
	var pill_h := M.H_KEY_SM if _is_compact else M.H_KEY_MD
	var pill_gap := M.SP_4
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
	_hit_rects_dirty = true
	_start_popover_pop(sr.get_center())
	queue_redraw()


func _open_split_popover(slot_idx: int, initial_snap: Dictionary = {}) -> void:
	if pockets == null or slot_idx < 0 or slot_idx >= _slot_rects.size():
		return
	var sd := _peek_slot(slot_idx)
	var qty := int(sd.get("qty", 1))
	if sd.is_empty() or qty <= 1:
		_close_popovers()
		return
	var captured_snap := initial_snap.duplicate(true) if not initial_snap.is_empty() else sd.duplicate(true)
	_popover_open = false
	_popover_item_snap = {}
	_bells_pop_open = false
	_split_pop_open = true
	_split_slot = slot_idx
	_split_item_snap = captured_snap
	_selected_slot = slot_idx
	_split_max = qty - 1
	_split_qty = clampi(qty / 2, 1, _split_max)

	var sr: Rect2 = _slot_rects[slot_idx]
	var pop_w := 172.0 if _is_compact else 194.0
	var pad := 8.0 if _is_compact else 10.0
	var hdr_h := 20.0
	var step_h := 26.0 if _is_compact else 28.0
	var chip_h := 22.0 if _is_compact else 24.0
	var foot_h := 26.0 if _is_compact else 28.0
	var rgap := 6.0 if _is_compact else 7.0
	var pop_h := pad * 2.0 + hdr_h + rgap + step_h + rgap + chip_h + rgap + foot_h
	var px := sr.end.x + 8.0
	if px + pop_w > size.x - 8.0:
		px = sr.position.x - pop_w - 8.0
	px = clampf(px, 8.0, maxf(8.0, size.x - pop_w - 8.0))
	var py := clampf(sr.position.y - 8.0, 8.0, maxf(8.0, size.y - pop_h - 8.0))
	_split_pop_rect = Rect2(roundf(px), roundf(py), pop_w, pop_h)

	var ix := _split_pop_rect.position.x + pad
	var iw := pop_w - pad * 2.0
	var y1 := _split_pop_rect.position.y + pad + hdr_h + rgap
	var btn_sq := step_h
	_split_btn_rects = {
		"minus": Rect2(ix, y1, btn_sq, step_h),
		"plus": Rect2(ix + iw - btn_sq, y1, btn_sq, step_h),
	}
	var y2 := y1 + step_h + rgap
	_split_btn_rects["slider"] = Rect2(ix, y2, iw, chip_h)

	var y3 := y2 + chip_h + rgap
	_split_btn_rects["confirm"] = Rect2(ix, y3, iw, foot_h)

	_split_slider_dragging = false
	_hit_rects_dirty = true
	_start_popover_pop(sr.get_center())
	ValleyPocketUiTheme.play_sfx("tab", self)
	queue_redraw()


func _split_qty_at_x(mx: float) -> int:
	var sr := _split_btn_rects.get("slider", Rect2()) as Rect2
	if not sr.has_area() or _split_max <= 1:
		return 1
	var x0 := sr.position.x + 8.0
	var span := maxf(1.0, sr.size.x - 16.0)
	var u := clampf((mx - x0) / span, 0.0, 1.0)
	return clampi(1 + int(roundf(u * float(_split_max - 1))), 1, _split_max)


func _confirm_split_popover() -> void:
	if not _split_pop_open or _split_slot < 0:
		return
	var sidx := _split_slot
	var q := clampi(_split_qty, 1, maxi(1, _split_max))
	# Pass the snapshot captured when the split popover OPENED (NOT the live mutated slot!).
	var snap := _split_item_snap.duplicate(true)
	_close_popovers()
	ValleyPocketUiTheme.play_sfx("confirm", self)
	action_requested.emit("split_slot", sidx, {"qty": q, "bound_cid": bound_cid, "bound_control_seq": bound_control_seq, "expected": snap})
	queue_redraw()


func _slot_at_point(mp: Vector2) -> int:
	for i in range(_slot_rects.size()):
		if _slot_rects[i].has_point(mp):
			return i
	return -1


func _drag_badge_rect(gr: Rect2, width: float) -> Rect2:
	var x := clampf(gr.get_center().x - width * 0.5, M.SP_4, size.x - width - M.SP_4)
	var y := gr.position.y - 20.0 if gr.position.y >= 24.0 else gr.end.y + 3.0
	return Rect2(roundf(x), roundf(y), width, 17.0)


func _drag_drop_mode(from_idx: int, to_idx: int) -> String:
	if pockets == null or from_idx < 0 or to_idx < 0 or from_idx == to_idx:
		return ""
	var td := _peek_slot(to_idx)
	if td.is_empty():
		return "move"
	if pockets.can_merge_slots(from_idx, to_idx):
		return "merge"
	return "swap"


func _resolve_outside_drop_state(slot_idx: int, cursor_pos: Vector2) -> Dictionary:
	if not _drag_active or slot_idx < 0 or pockets == null:
		return {}
	if _slot_at_point(cursor_pos) >= 0:
		return {}
	if _panel_rect.grow(10.0).has_point(cursor_pos):
		return {}
	if (_popover_open and _popover_rect.has_point(cursor_pos)) \
		or (_bells_pop_open and _bells_pop_rect.has_point(cursor_pos)) \
		or (_split_pop_open and _split_pop_rect.has_point(cursor_pos)):
		return {}
	var sd := _peek_slot(slot_idx)
	if sd.is_empty():
		return {}
	var iid := String(sd.get("id", ""))
	var is_locked := pockets.is_slot_locked(slot_idx)
	if is_locked:
		return {"mode": "blocked", "badge": "已锁定", "toast": "已锁定的物品不可直接丢出"}
	if iid in ["camp_tent_kit", "partner_cabin_kit", "harbor_pass"]:
		return {"mode": "blocked", "badge": "不可丢出", "toast": "重要物品不可直接丢出"}
	if on_harbor_mode:
		if in_harbor_interior or in_interior:
			return {"mode": "blocked", "badge": "室内不可放", "toast": "室内公共空间不能放置或丢下物品"}
		var chk := IsleHarborSharedItemsScript.can_drop_in_harbor(sd, slot_idx, pockets, db)
		if bool(chk.get("ok", false)):
			return {"mode": "harbor_drop", "badge": "松开分享", "toast": ""}
		var chk_reason := String(chk.get("reason", ""))
		var fallback_toast := "该物品不可在海港放下"
		if chk_reason == "equipped_slot":
			fallback_toast = "正在手持的物品不可直接丢出"
		elif chk_reason == "habitat_not_empty":
			fallback_toast = "放有生物的容器不可在海港放下"
		return {"mode": "blocked", "badge": "不可丢出", "toast": String(chk.get("toast", fallback_toast))}
	if in_interior:
		return {"mode": "blocked", "badge": "室内不可丢", "toast": "室内请使用布置模式摆放物品"}
	if is_swimming:
		return {"mode": "blocked", "badge": "海面不可丢", "toast": "游泳时无法丢弃物品"}
	return {"mode": "drop", "badge": "松开放下", "toast": ""}


func _open_bells_popover() -> void:
	_popover_open = false
	_split_pop_open = false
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
	_hit_rects_dirty = true
	_start_popover_pop(_bells_bar_rect.get_center())
	ValleyPocketUiTheme.play_sfx("tab", self)
	queue_redraw()


func _collect_hit_rects() -> Dictionary:
	if not _hit_rects_dirty:
		return _hit_rects_cache
	_hit_rects_cache.clear()
	if _split_pop_open:
		for k in _split_btn_rects.keys():
			_hit_rects_cache["sp_%s" % String(k)] = _split_btn_rects[k] as Rect2
	elif _popover_open:
		for i in range(_popover_btn_rects.size()):
			_hit_rects_cache["pop_%d" % i] = _popover_btn_rects[i]
	elif _bells_pop_open:
		for i in range(_bells_btn_rects.size()):
			_hit_rects_cache["bell_%d" % i] = _bells_btn_rects[i]["rect"] as Rect2
	else:
		_hit_rects_cache["bells_bar"] = _bells_bar_rect
		for i in range(_slot_rects.size()):
			_hit_rects_cache["slot_%d" % i] = _slot_rects[i]
	_hit_rects_dirty = false
	return _hit_rects_cache


func _unhandled_input(event: InputEvent) -> void:
	if not is_open or not visible:
		return
	if event is InputEventKey and (event as InputEventKey).pressed:
		var vp := get_viewport()
		if vp != null:
			var fo := vp.gui_get_focus_owner()
			if fo is LineEdit or fo is TextEdit:
				return
		var ek := event as InputEventKey
		if ek.keycode == KEY_ESCAPE and not ek.echo:
			if _drag_active or _drag_press_slot >= 0:
				_reset_drag()
				queue_redraw()
			elif _split_pop_open or _popover_open or _bells_pop_open:
				_close_popovers()
				queue_redraw()
			else:
				close_modal()
			if vp != null:
				vp.set_input_as_handled()
			return
		if _split_pop_open:
			if ek.keycode in [KEY_LEFT, KEY_MINUS, KEY_KP_SUBTRACT]:
				_split_qty = maxi(1, _split_qty - 1)
				ValleyPocketUiTheme.play_sfx("press", self)
				queue_redraw()
				if vp != null:
					vp.set_input_as_handled()
				return
			elif ek.keycode in [KEY_RIGHT, KEY_EQUAL, KEY_PLUS, KEY_KP_ADD]:
				_split_qty = mini(_split_max, _split_qty + 1)
				ValleyPocketUiTheme.play_sfx("press", self)
				queue_redraw()
				if vp != null:
					vp.set_input_as_handled()
				return
			elif ek.keycode in [KEY_ENTER, KEY_KP_ENTER] and not ek.echo:
				_confirm_split_popover()
				if vp != null:
					vp.set_input_as_handled()
				return


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	var clicked := _kstate.update_click(self, event, _collect_hit_rects())
	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		var mp: Vector2 = mm.position
		if _split_pop_open and _split_slider_dragging:
			if (mm.button_mask & MOUSE_BUTTON_MASK_LEFT) == 0:
				_split_slider_dragging = false
				queue_redraw()
				accept_event()
				return
			var next_sq := _split_qty_at_x(mp.x)
			if next_sq != _split_qty:
				_split_qty = next_sq
				ValleyPocketUiTheme.play_sfx("tab" if (_split_qty == 1 or _split_qty == _split_max) else "press", self)
				queue_redraw()
			accept_event()
			return
		if _drag_press_slot >= 0:
			if (mm.button_mask & MOUSE_BUTTON_MASK_LEFT) == 0:
				_reset_drag()
				queue_redraw()
				accept_event()
				return
			_drag_pos = mp
			if not _drag_active and _drag_pos.distance_to(_drag_press_pos) >= (10.0 if OS.has_feature("android") else DRAG_THRESHOLD_PX):
				_drag_active = true
				_drag_lift_t = 1.0 if (DisplayServer.get_name() == "headless" or IsleMotionScript.is_reduced_motion()) else 0.0
				_close_popovers()
				ValleyPocketUiTheme.play_sfx("tab", self)
			_drag_target_slot = _slot_at_point(mp)
			_hover_slot = _drag_target_slot
			_sync_drag_cursor()
			_sync_process_state()
			queue_redraw()
			accept_event()
			return
		var h := -1
		if not _popover_open and not _bells_pop_open and not _split_pop_open:
			h = _slot_at_point(mp)
		if h != _hover_slot:
			_hover_slot = h
			queue_redraw()
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and _split_pop_open and (mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN):
			var step := 5 if mb.shift_pressed else 1
			if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
				_split_qty = mini(_split_max, _split_qty + step)
			else:
				_split_qty = maxi(1, _split_qty - step)
			queue_redraw()
			accept_event()
			return
		if mb.canceled:
			_reset_drag()
			queue_redraw()
			accept_event()
			return
		if _split_pop_open and mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed and (_split_btn_rects.get("slider", Rect2()) as Rect2).grow(2.0).has_point(mb.position):
				_split_slider_dragging = true
				var next_sq := _split_qty_at_x(mb.position.x)
				if next_sq != _split_qty:
					_split_qty = next_sq
				ValleyPocketUiTheme.play_sfx("tab" if (_split_qty == 1 or _split_qty == _split_max) else "press", self)
				queue_redraw()
				accept_event()
				return
			if not mb.pressed and _split_slider_dragging:
				_split_slider_dragging = false
				queue_redraw()
				accept_event()
				return
		# Slots start a drag on press. Only matching releases activate menu and purse keys.
		var menu_key := _split_pop_open or _popover_open or _bells_pop_open or _bells_bar_rect.has_point(mb.position)
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT and menu_key and not _kstate.pressed_id.is_empty():
			accept_event()
			return
		if not mb.pressed and (_drag_press_slot >= 0 or not clicked or not menu_key):
			if mb.button_index == MOUSE_BUTTON_LEFT and _drag_press_slot >= 0:
				var src_s := _drag_press_slot
				var expected_sig := _drag_press_sig
				var drag_snap := _drag_press_snap.duplicate(true)
				var was_drag := _drag_active
				var cur_sig := _slot_drag_sig(_peek_slot(src_s))
				var sig_valid := (not expected_sig.is_empty()) and (cur_sig == expected_sig)
				var dst_s := _slot_at_point(mb.position)
				var outside_drop := _resolve_outside_drop_state(src_s, mb.position) if (was_drag and sig_valid and dst_s < 0) else {}
				var ghost_from := _current_drag_ghost_pos(src_s) if was_drag else Vector2.ZERO
				var dst_prev_sd := _peek_slot(dst_s).duplicate(true) if (was_drag and sig_valid and dst_s >= 0 and dst_s != src_s) else {}
				var pre_mode := _drag_drop_mode(src_s, dst_s) if (was_drag and sig_valid and dst_s >= 0 and dst_s != src_s) else ""
				_reset_drag()
				if was_drag:
					if sig_valid and dst_s >= 0 and dst_s != src_s:
						var mode := pre_mode
						_spawn_settle_ghost(drag_snap, ghost_from, dst_s)
						if mode == "swap" and not dst_prev_sd.is_empty() and src_s >= 0 and src_s < _slot_rects.size():
							_spawn_settle_ghost(dst_prev_sd, _slot_rects[dst_s].position, src_s)
						ValleyPocketUiTheme.play_sfx("confirm" if mode == "merge" else "tab", self)
						_selected_slot = dst_s
						action_requested.emit("move_slot", src_s, {"target_slot": dst_s, "bound_cid": bound_cid, "bound_control_seq": bound_control_seq, "expected": drag_snap})
					elif sig_valid and not outside_drop.is_empty():
						var od_mode := String(outside_drop.get("mode", ""))
						if od_mode == "drop":
							ValleyPocketUiTheme.play_sfx("confirm", self)
							action_requested.emit("drop", src_s, {"keep_open": true, "bound_cid": bound_cid, "bound_control_seq": bound_control_seq, "expected": drag_snap})
						elif od_mode == "harbor_drop":
							ValleyPocketUiTheme.play_sfx("confirm", self)
							action_requested.emit("harbor_drop", src_s, {"keep_open": true, "bound_cid": bound_cid, "bound_control_seq": bound_control_seq, "expected": drag_snap})
						elif od_mode == "blocked":
							_spawn_settle_ghost(drag_snap, ghost_from, src_s)
							ValleyPocketUiTheme.play_sfx("deny", self)
							var od_toast := String(outside_drop.get("toast", ""))
							if not od_toast.is_empty():
								action_requested.emit("drop_blocked_toast", src_s, {"toast": od_toast, "bound_cid": bound_cid, "bound_control_seq": bound_control_seq})
					elif sig_valid:
						_spawn_settle_ghost(drag_snap, ghost_from, src_s)
				elif sig_valid and dst_s == src_s:
					ValleyPocketUiTheme.play_sfx("press", self)
					_open_slot_popover(src_s)
				queue_redraw()
				accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			if _drag_active or _drag_press_slot >= 0:
				if _drag_active and _drag_press_slot >= 0:
					_spawn_settle_ghost(_drag_press_snap, _current_drag_ghost_pos(_drag_press_slot), _drag_press_slot)
				_reset_drag()
				queue_redraw()
			elif _split_pop_open or _popover_open or _bells_pop_open:
				_close_popovers()
				queue_redraw()
			else:
				close_modal()
			accept_event()
			return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		if _split_pop_open:
			if (_split_btn_rects.get("minus", Rect2()) as Rect2).has_point(mb.position):
				_split_qty = maxi(1, _split_qty - 1)
				ValleyPocketUiTheme.play_sfx("press", self); queue_redraw(); accept_event(); return
			if (_split_btn_rects.get("plus", Rect2()) as Rect2).has_point(mb.position):
				_split_qty = mini(_split_max, _split_qty + 1)
				ValleyPocketUiTheme.play_sfx("press", self); queue_redraw(); accept_event(); return
			if (_split_btn_rects.get("confirm", Rect2()) as Rect2).has_point(mb.position):
				_confirm_split_popover(); accept_event(); return
			if not _split_pop_rect.has_point(mb.position):
				_close_popovers(); queue_redraw(); accept_event(); return
			accept_event()
			return
		if _popover_open:
			for i in range(_popover_btn_rects.size()):
				if _popover_btn_rects[i].has_point(mb.position):
					var aid := String((_popover_actions[i] as Dictionary).get("id", "cancel"))
					var sidx := _selected_slot
					var snap_pop := _popover_item_snap.duplicate(true)
					if aid == "split_pick":
						_open_split_popover(sidx, snap_pop)
						accept_event()
						return
					_close_popovers()
					if aid != "cancel":
						action_requested.emit(aid, sidx, {"bound_cid": bound_cid, "bound_control_seq": bound_control_seq, "expected": snap_pop})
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
					if wallet == null or wallet.pocket_bells < amt:
						ValleyPocketUiTheme.play_sfx("deny", self)
						accept_event()
						return
					_close_popovers()
					action_requested.emit("split_bells", -1, {"amount": amt, "bound_cid": bound_cid, "bound_control_seq": bound_control_seq})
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
		var hit_i := _slot_at_point(mb.position)
		if hit_i >= 0:
			var sd := _peek_slot(hit_i)
			if not sd.is_empty():
				_drag_press_slot = hit_i
				_drag_press_pos = mb.position
				_drag_press_sig = _slot_drag_sig(sd)
				_drag_press_snap = sd.duplicate(true)
				_drag_pos = mb.position
				_drag_active = false
				_drag_target_slot = hit_i
				_selected_slot = hit_i
				queue_redraw()
			else:
				ValleyPocketUiTheme.play_sfx("press", self)
				_selected_slot = hit_i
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
	if not is_open and not IsleMotionScript.is_closing(self):
		return
	var cur_cap := pockets.capacity if pockets != null else 20
	if _layout_dirty or _layout_vp_size != size or _layout_cap != cur_cap:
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
	var focus_idx := _selected_slot
	if _hover_slot >= 0 and not (_popover_open or _split_pop_open or _drag_press_slot >= 0):
		focus_idx = _hover_slot
	var focus_iid := ""
	var focus_var := ""
	var item_banner := ""
	if pockets != null and focus_idx >= 0:
		var sd := _peek_slot(focus_idx)
		if not sd.is_empty():
			focus_iid = String(sd.get("id", ""))
			focus_var = String(sd.get("variant", ""))
			var nm := db.get_slot_display_name(sd) if (db != null and db.has_method("get_slot_display_name")) else (db.get_item_name(focus_iid) if db != null else focus_iid)
			var q := int(sd.get("qty", 1))
			var nat_f := onboarding.native_fruit if onboarding != null else "fruit_apple"
			var sd_meta: Dictionary = (sd.get("meta", {}) as Dictionary) if (sd.get("meta") is Dictionary) else {}
			var is_hb_gift := bool(sd_meta.get("harbor_gift", false)) or (sd_meta.has("sell_price_override") and int(sd_meta.get("sell_price_override", -1)) == 0)
			var sp := 0 if is_hb_gift else (IsleShopScript.quote_single_unit_sell(sd, db, nat_f) if db != null else 0)
			var fi_b := IsleFoodEcologyScript.get_slot_freshness_info(sd, db)
			var fresh_s := ""
			if bool(fi_b.get("perishable", false)):
				fresh_s = " · %s%d%%" % [String(fi_b.get("state_zh", "新鲜")), int(fi_b.get("min_pct", 100))]
			elif bool(fi_b.get("is_live", false)):
				fresh_s = " · 活体"
			var lock_s := " · 已锁定" if bool(sd_meta.get("locked", false)) else ""
			var gift_s := ""
			if is_hb_gift:
				var g_hm := String(sd_meta.get("gift_from_home", "")).strip_edges()
				var g_nm := String(sd_meta.get("gift_from_name", "")).strip_edges()
				if not g_hm.is_empty() and not g_nm.is_empty():
					gift_s = " · 来自 %s · %s 的海港赠礼" % [g_hm, g_nm]
				elif not g_nm.is_empty():
					gift_s = " · 来自 %s 的海港赠礼" % g_nm
				else:
					gift_s = " · 海港赠礼"
			var sign_s := ""
			if db != null and focus_iid.begins_with("ugc_"):
				var idef_u := db.get_item(focus_iid)
				var auth_u := String(idef_u.get("ugc_author_name", "")).strip_edges()
				if auth_u.is_empty():
					var cr_u := String(idef_u.get("ugc_creator", "")).strip_edges()
					if cr_u == "clover" or cr_u == "player":
						auth_u = onboarding.player_name if onboarding != null else "麦麦"
					elif not cr_u.is_empty():
						auth_u = db.get_npc_name(cr_u)
				if not auth_u.is_empty():
					sign_s = " · %s 造" % auth_u
			if _is_compact:
				item_banner = ("%s ×%d%s%s%s%s" % [nm, q, gift_s, sign_s, fresh_s, lock_s]) if q > 1 else ("%s%s%s%s%s" % [nm, gift_s, sign_s, fresh_s, lock_s])
			else:
				var price_s := " · 0 G" if is_hb_gift else ((" · %s G" % IsleWalletScript.format_number(sp)) if sp > 0 else "")
				item_banner = ("%s ×%d%s%s%s%s%s" % [nm, q, gift_s, sign_s, fresh_s, price_s, lock_s]) if q > 1 else ("%s%s%s%s%s%s" % [nm, gift_s, sign_s, fresh_s, price_s, lock_s])

	var bub_h := 24.0 if not is_large else 34.0
	var right_lim := _sort_btn.position.x - (8.0 if not is_large else 46.0)
	var hdr_title := get_header_title()
	if focus_iid.is_empty():
		var fsz := 12
		var ty_h := M.text_baseline_y(hy, bub_h, fsz)
		var max_title_w := maxf(24.0, _sort_btn.position.x - hx - 8.0)
		var fit_title := M.fit_text_px(hdr_title, max_title_w, fsz)
		var title_w := M.measure_text_px(fit_title, fsz)
		M.draw_text(self, f, Vector2(hx, ty_h), fit_title, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz, M.COL_INK_DEEP, true)
		if not _is_compact and _sort_btn.position.x - (hx + title_w + 16.0) >= 34.0:
			M.draw_vent_louvers(self, _sort_btn.position.x - 8.0, roundf(hy + (bub_h - 12.0) * 0.5), 6, 12.0)
	else:
		var inspect_x := hx
		if not resident_name.is_empty():
			var tag_max_w := 76.0 if _is_compact else 96.0
			var tag_fit := M.fit_text_px(resident_name, tag_max_w - 12.0, 12)
			var tag_w := clampf(M.measure_text_px(tag_fit, 12) + 12.0, 32.0, tag_max_w)
			if right_lim - (hx + tag_w + 6.0) >= 132.0:
				var tag_r := Rect2(hx, roundf(hy + (bub_h - 20.0) * 0.5), tag_w, 20.0)
				M._draw_round_box(self, tag_r, Color("#EDF6EE") if bound_cid != "clover" else Color("#F3EFE2"), Color("#A9D2B2") if bound_cid != "clover" else M.COL_RULE, 1, 5)
				M.draw_text(self, f, Vector2(tag_r.position.x, M.text_baseline_y(tag_r.position.y, tag_r.size.y, 12)), tag_fit, HORIZONTAL_ALIGNMENT_CENTER, tag_r.size.x, 12, M.COL_ACCENT_TEXT if bound_cid != "clover" else M.COL_INK_DEEP)
				inspect_x = roundf(tag_r.end.x + 6.0)
		var bub_w := minf(maxf(132.0, right_lim - inspect_x), 340.0 if is_large else (right_lim - inspect_x))
		var bub_r := Rect2(inspect_x, hy, bub_w, bub_h)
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
	M.draw_engraved_groove(self, _panel_rect.position.x + _pad, groove_y, _panel_rect.size.x - _pad * 2.0)

	# Deeply Recessed Dot-Matrix LCD Bay holding the 10-column Pocket Matrix
	if not _slot_rects.is_empty():
		var first_r := _slot_rects[0]
		var last_r := _slot_rects[_slot_rects.size() - 1]
		var rows_d := maxi(2, _slot_rects.size() / 10)
		var tray_pad := M.SP_4 if (_is_compact and rows_d >= 4) else M.SP_8
		var lcd_r := Rect2(first_r.position - Vector2(tray_pad, tray_pad), (last_r.end - first_r.position) + Vector2(tray_pad * 2.0, tray_pad * 2.0))
		M.draw_lcd_screen(self, lcd_r, false, true)

	# Slots with REAL 3D Model Thumbnails + Live Drag Origin/Target Feedback!
	var drag_mode := _drag_drop_mode(_drag_press_slot, _drag_target_slot) if _drag_active else ""
	for i in range(_slot_rects.size()):
		var sr := _slot_rects[i]
		var sd := _peek_slot(i)
		var occupied := not sd.is_empty()
		var is_eq := pockets != null and pockets.equipped_slot == i
		var is_sel := (i == _selected_slot and (_popover_open or _split_pop_open or (i == _drag_press_slot and not _drag_active)))
		var is_drag_src := (_drag_active and i == _drag_press_slot)
		var is_drag_dst := (_drag_active and i == _drag_target_slot and i != _drag_press_slot)
		var is_hov := (i == _hover_slot) or is_drag_dst
		var face: Rect2 = M.draw_slot_keytile(self, sr, is_sel, is_eq, is_hov, occupied and not is_drag_src)

		if occupied:
			var iid := String(sd.get("id", ""))
			var var_s := String(sd.get("variant", ""))
			var qty := int(sd.get("qty", 1))
			var is_locked := pockets != null and pockets.is_slot_locked(i)
			var thumb := _get_item_thumb(iid, var_s)
			var item_mod := Color(1.0, 1.0, 1.0, 0.34) if is_drag_src else Color.WHITE
			if is_locked and not is_drag_src:
				M._draw_round_box(self, face.grow(-0.5), Color(0.95, 0.77, 0.30, 0.14), Color("#C98E2B"), 1, 5)
			if thumb != null:
				# Strict integer 1:1 (32x32) or 2:1 (64x64) pixel thumb centered cleanly inside tile!
				var thumb_box := face.grow(-1.0)
				if qty > 1 and thumb_box.size.y >= 36.0:
					thumb_box.size.y -= 4.0
				M.draw_pixel_thumb(self, thumb, thumb_box, item_mod)
			else:
				var def := db.get_item(iid) if db != null else {}
				var ic := M.get_duotone_icon(String(def.get("icon", "leaf_item")), 24, false)
				if ic != null:
					draw_texture(ic, Vector2(roundf(face.position.x + (face.size.x - 24.0) * 0.5), roundf(face.position.y + (face.size.y - 24.0) * 0.5)), item_mod)

			# Stack count crisp pixel micro-capsule strictly below model zone!
			if qty > 1 and not is_drag_src:
				var qs := str(qty)
				var qw := M.measure_text_px(qs, 12)
				var qr := Rect2(roundf(face.end.x - qw - 6.0), roundf(face.end.y - 13.0), qw + 6.0, 13.0)
				M._draw_round_box(self, qr, M.COL_SCREEN, M.COL_LINE, 1, 4)
				M.draw_text(self, f, Vector2(roundf(qr.position.x + 3.0), M.text_baseline_y(qr.position.y, qr.size.y, 12)), qs, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)

			# Glowing green hardware LED on equipped tool slot
			if is_eq:
				M.draw_led(self, Vector2(roundf(face.position.x + 2.0), roundf(face.position.y + 2.0)), true)
			elif not is_drag_src:
				var fi_s := IsleFoodEcologyScript.get_slot_freshness_info(sd, db)
				if bool(fi_s.get("perishable", false)):
					var st_s := String(fi_s.get("state", "fresh"))
					var show_dot := (st_s != "fresh") or (sd.get("meta", {}) is Dictionary and (sd.get("meta", {}) as Dictionary).has("fresh_u")) or String(fi_s.get("tier", "")) == "raw"
					if show_dot:
						var dot_c := Color("#58A452") if st_s == "fresh" else (Color("#E0A43E") if st_s == "aging" else Color("#D95C50"))
						var dr := Rect2(roundf(face.end.x - 9.0), roundf(face.position.y + 2.0), 7.0, 7.0)
						M._draw_round_box(self, dr, dot_c, M.COL_LINE, 1, 2)
						draw_rect(Rect2(dr.position.x + 2.0, dr.position.y + 1.0, 1.0, 1.0), Color("#FFFBF0", 0.85), true)

			# Golden pixel padlock badge on locked items (top-left if unequipped, bottom-left if equipped LED occupies top-left)
			if is_locked and not is_drag_src:
				var lbx := roundf(face.position.x + 1.0)
				var lby := roundf(face.end.y - 15.0) if is_eq else roundf(face.position.y + 1.0)
				var lock_badge := Rect2(lbx, lby, 14.0, 14.0)
				M._draw_round_box(self, lock_badge, Color("#FDF2CF"), Color("#9E6E22"), 1, 4)
				var l_ic := M.get_duotone_icon("lock", 12, false)
				if l_ic != null:
					draw_texture(l_ic, Vector2(lbx + 1.0, lby + 1.0))

		if is_drag_dst and not drag_mode.is_empty():
			var ring_col: Color = Color("#42A868") if drag_mode == "merge" else (Color("#E67A45") if drag_mode == "swap" else M.COL_ON_SIDE)
			M._draw_round_box(self, sr.grow(1.0), Color(ring_col.r, ring_col.g, ring_col.b, 0.16), ring_col, 2, 7)
			M._draw_round_box(self, sr.grow(-2.0), Color(1.0, 0.99, 0.95, 0.18), Color(1.0, 0.99, 0.95, 0.85), 1, 5)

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
		var right_rail := _close_btn.position.x + _close_btn.size.x
		var cap_x := roundf(right_rail - cap_w)
		M.draw_text(self, f, Vector2(cap_x, bl_y), cap_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK)
		if cap_x - _bells_bar_rect.end.x >= 96.0 + 2 * M.SP_8:
			var meter_r := Rect2(roundf(cap_x - 96.0 - M.SP_8), roundf(_bells_bar_rect.position.y + (_bells_bar_rect.size.y - 12.0) * 0.5), 96.0, 12.0)
			M.draw_segmented_meter(self, meter_r, float(used) / float(cap), 10, M.COL_METER)

	# Move each menu as one surface, keeping the grid out of the gaps between keys.
	if _popover_open or _bells_pop_open:
		var menu := (_popover_rect if _popover_open else _bells_pop_rect).grow(M.SP_4)
		var progress := 1.0 if not _pop_animating else clampf(_pop_elapsed / IsleMotionScript.POPOVER_DUR_S, 0.0, 1.0)
		var ease_k := IsleMotionScript.ease_out_ui(progress)
		var pop_off := Vector2.ZERO
		if not IsleMotionScript.is_reduced_motion():
			if _popover_open:
				var dir_x := -1.0 if (_popover_rect.get_center().x >= _pop_anchor.x) else 1.0
				pop_off = Vector2(roundf(dir_x * 6.0 * (1.0 - ease_k)), 0.0)
			else:
				pop_off = Vector2(0.0, roundf(6.0 * (1.0 - ease_k)))
		draw_set_transform(pop_off, 0.0, Vector2.ONE)
		M._draw_round_box(self, Rect2(menu.position + Vector2(2, 3), menu.size), M.COL_FLOAT_SHADOW, Color.TRANSPARENT, 0, 6)
		M.draw_cozy_card(self, menu, M.COL_PANEL, M.COL_LINE, M.COL_LO, 4.0)
	if _popover_open:
		for i in range(_popover_actions.size()):
			var ad: Dictionary = _popover_actions[i] as Dictionary
			var rr := _popover_btn_rects[i]
			var pk := "pop_%d" % i
			var is_hov := _kstate.is_hovered(pk)
			var is_prs := _kstate.is_pressed(pk)
			var is_prim := bool(ad.get("primary", false))
			var tone := "coral" if is_prim else ("mint" if is_hov else "normal")
			var aid := String(ad.get("id", "cancel"))
			var act_ic := String(ad.get("icon", ""))
			if act_ic.is_empty():
				act_ic = _action_icon_for(aid)
			M.draw_icon_keycap(self, rr, act_ic, String(ad.get("label", "")), tone, is_prs, is_hov)

	if _bells_pop_open:
		for i in range(_bells_btn_rects.size()):
			var b := _bells_btn_rects[i]
			var rr := b["rect"] as Rect2
			var ok := wallet != null and wallet.pocket_bells >= int(b["amount"])
			var bk := "bell_%d" % i
			var is_hov := ok and _kstate.is_hovered(bk)
			var is_prs := ok and _kstate.is_pressed(bk)
			var tone := ("mint" if is_hov else "normal") if ok else "locked"
			M.draw_icon_keycap(self, rr, "bell_bag", String(b["label"]), tone, is_prs, is_hov)

	if _popover_open or _bells_pop_open:
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# Multi-quantity Split Popover Card
	if _split_pop_open and _split_slot >= 0 and pockets != null:
		var sp_u := 1.0 if not _pop_animating else clampf(_pop_elapsed / IsleMotionScript.POPOVER_DUR_S, 0.0, 1.0)
		var sp_k := IsleMotionScript.ease_out_ui(sp_u)
		var sp_dir := -1.0 if (_split_pop_rect.get_center().x >= _pop_anchor.x) else 1.0
		var sp_dx := 0.0 if IsleMotionScript.is_reduced_motion() else roundf(sp_dir * 6.0 * (1.0 - sp_k))
		draw_set_transform(Vector2(sp_dx, 0.0), 0.0, Vector2.ONE)
		var sp_sd := _peek_slot(_split_slot)
		var sp_tot := int(sp_sd.get("qty", 1))
		var sp_nm := db.get_slot_display_name(sp_sd) if (db != null and db.has_method("get_slot_display_name")) else (db.get_item_name(String(sp_sd.get("id", ""))) if db != null else "")
		M._draw_round_box(self, Rect2(_split_pop_rect.position + Vector2(2.0, 4.0), _split_pop_rect.size), M.COL_FLOAT_SHADOW, Color(0, 0, 0, 0), 0, 10)
		M.draw_cozy_card(self, _split_pop_rect, M.COL_PANEL, M.COL_LINE, M.COL_LO, 4.0)
		var sp_pad := 8.0 if _is_compact else 10.0
		var sp_hx := _split_pop_rect.position.x + sp_pad
		var sp_hy := _split_pop_rect.position.y + sp_pad
		var sp_iw := _split_pop_rect.size.x - sp_pad * 2.0
		var rem_txt := "留 %d" % maxi(1, sp_tot - _split_qty)
		var rem_w := M.measure_text_px(rem_txt, 12) + 4.0
		M.draw_text(self, f, Vector2(sp_hx, M.text_baseline_y(sp_hy, 20.0, 12)), M.fit_text_px("拆分 %s" % sp_nm, sp_iw - rem_w - 4.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)
		M.draw_text(self, f, Vector2(_split_pop_rect.end.x - sp_pad - rem_w, M.text_baseline_y(sp_hy, 20.0, 12)), rem_txt, HORIZONTAL_ALIGNMENT_RIGHT, rem_w, 12, M.COL_SCREEN_DIM)

		var r_minus := _split_btn_rects.get("minus", Rect2()) as Rect2
		var r_plus := _split_btn_rects.get("plus", Rect2()) as Rect2
		var can_dec := _split_qty > 1
		var can_inc := _split_qty < _split_max
		M.draw_keycap(self, r_minus, "normal" if can_dec else "locked", can_dec and _kstate.is_pressed("sp_minus"), can_dec and _kstate.is_hovered("sp_minus"))
		M.draw_text(self, f, Vector2(r_minus.position.x, M.text_baseline_y(r_minus.position.y, r_minus.size.y, 12)), "-", HORIZONTAL_ALIGNMENT_CENTER, r_minus.size.x, 12, M.COL_INK_DEEP if can_dec else M.COL_SCREEN_DIM, true)
		M.draw_keycap(self, r_plus, "normal" if can_inc else "locked", can_inc and _kstate.is_pressed("sp_plus"), can_inc and _kstate.is_hovered("sp_plus"))
		M.draw_text(self, f, Vector2(r_plus.position.x, M.text_baseline_y(r_plus.position.y, r_plus.size.y, 12)), "+", HORIZONTAL_ALIGNMENT_CENTER, r_plus.size.x, 12, M.COL_INK_DEEP if can_inc else M.COL_SCREEN_DIM, true)
		var lcd_q := Rect2(r_minus.end.x + 5.0, r_minus.position.y, maxf(24.0, r_plus.position.x - r_minus.end.x - 10.0), r_minus.size.y)
		M.draw_lcd_screen(self, lcd_q, false, false)
		M.draw_text(self, f, Vector2(lcd_q.position.x, M.text_baseline_y(lcd_q.position.y, lcd_q.size.y, 12)), "分出 %d" % _split_qty, HORIZONTAL_ALIGNMENT_CENTER, lcd_q.size.x, 12, M.COL_ACCENT_TEXT, true)

		var sl_r := _split_btn_rects.get("slider", Rect2()) as Rect2
		var sl_mid := roundf(sl_r.get_center().y)
		var rail_x0 := roundf(sl_r.position.x + 8.0)
		var rail_x1 := roundf(sl_r.end.x - 8.0)
		var rail_w := maxf(8.0, rail_x1 - rail_x0)
		var rail := Rect2(rail_x0, sl_mid - 2.0, rail_w, 4.0)
		M._draw_round_box(self, rail.grow(1.0), M.COL_METER_TRACK, M.COL_RULE, 1, 2)
		var frac_s := 0.0 if _split_max <= 1 else clampf(float(_split_qty - 1) / float(_split_max - 1), 0.0, 1.0)
		var knob_cx := roundf(lerpf(rail_x0, rail_x1, frac_s))
		if knob_cx > rail.position.x + 0.5:
			draw_rect(Rect2(rail.position, Vector2(knob_cx - rail.position.x, rail.size.y)), M.COL_METER)
		draw_rect(Rect2(rail_x0, sl_mid - 5.0, 1.0, 10.0), M.COL_RULE)
		draw_rect(Rect2(rail_x1 - 1.0, sl_mid - 5.0, 1.0, 10.0), M.COL_RULE)
		if _split_max >= 3:
			var mid_x := roundf((rail_x0 + rail_x1) * 0.5)
			draw_rect(Rect2(mid_x, sl_mid - 4.0, 1.0, 8.0), M.COL_RULE)
		var kh := minf(sl_r.size.y - 2.0, 20.0)
		var can_slide := _split_max > 1
		M.draw_keycap(
			self,
			Rect2(knob_cx - 7.0, roundf(sl_mid - kh * 0.5), 14.0, kh),
			"mint" if can_slide else "locked",
			can_slide and _split_slider_dragging,
			can_slide and (_kstate.is_hovered("sp_slider") and not _split_slider_dragging)
		)

		var r_ok := _split_btn_rects.get("confirm", Rect2()) as Rect2
		M.draw_icon_keycap(self, r_ok, "check", "确认拆分", "coral", _kstate.is_pressed("sp_confirm"), _kstate.is_hovered("sp_confirm"))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# Non-blocking Release / Swap / Cancel Settle Proxies (110ms ease-out integer landing)
	if not _settle_ghosts.is_empty():
		for sg in _settle_ghosts:
			var sg_u := IsleMotionScript.ease_out_ui(clampf(float(sg.get("elapsed", 0.0)) / DRAG_SETTLE_DUR_S, 0.0, 1.0))
			var sg_pos := (sg["from_pos"] as Vector2).lerp(sg["to_pos"] as Vector2, sg_u).round()
			var sg_rect := Rect2(sg_pos, sg["size"] as Vector2)
			var sg_sh := Vector2(roundf(lerpf(2.0, 0.0, sg_u)), roundf(lerpf(5.0, 1.0, sg_u)))
			M._draw_round_box(self, Rect2(sg_rect.position + sg_sh, sg_rect.size), Color(M.COL_FLOAT_SHADOW.r, M.COL_FLOAT_SHADOW.g, M.COL_FLOAT_SHADOW.b, M.COL_FLOAT_SHADOW.a * (1.0 - 0.55 * sg_u)), Color(0, 0, 0, 0), 0, 9)
			M._draw_round_box(self, sg_rect, Color("#FFFDF7"), M.COL_ON_SIDE, 2, 9)
			var sg_id := String(sg.get("id", ""))
			var sg_var := String(sg.get("variant", ""))
			var sg_qty := int(sg.get("qty", 1))
			var sg_thumb := _get_item_thumb(sg_id, sg_var)
			if sg_thumb != null:
				M.draw_pixel_thumb(self, sg_thumb, sg_rect.grow(-2.0))
			else:
				var sg_def := db.get_item(sg_id) if db != null else {}
				var sg_ic := M.get_duotone_icon(String(sg_def.get("icon", "leaf_item")), 24, false)
				if sg_ic != null:
					draw_texture(sg_ic, Vector2(roundf(sg_rect.position.x + (sg_rect.size.x - 24.0) * 0.5), roundf(sg_rect.position.y + (sg_rect.size.y - 24.0) * 0.5)))
			if sg_qty > 1:
				var sg_qs := str(sg_qty)
				var sg_qw := M.measure_text_px(sg_qs, 12)
				var sg_qr := Rect2(roundf(sg_rect.end.x - sg_qw - 6.0), roundf(sg_rect.end.y - 14.0), sg_qw + 6.0, 13.0)
				M._draw_round_box(self, sg_qr, M.COL_SCREEN, M.COL_LINE, 1, 4)
				M.draw_text(self, f, Vector2(roundf(sg_qr.position.x + 3.0), M.text_baseline_y(sg_qr.position.y, sg_qr.size.y, 12)), sg_qs, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)

	# Floating Lifted Item Ghost Following Cursor While Dragging!
	if _drag_active and _drag_press_slot >= 0 and pockets != null:
		var dsd := _peek_slot(_drag_press_slot)
		if not dsd.is_empty() and _slot_drag_sig(dsd) == _drag_press_sig:
			var d_iid := String(dsd.get("id", ""))
			var d_var := String(dsd.get("variant", ""))
			var d_qty := int(dsd.get("qty", 1))
			var gr := _slot_rects[_drag_press_slot]
			gr.position = _current_drag_ghost_pos(_drag_press_slot)
			var outside_drop := _resolve_outside_drop_state(_drag_press_slot, _drag_pos) if drag_mode.is_empty() else {}
			var od_mode_draw := String(outside_drop.get("mode", ""))
			var ghost_bd := Color("#42A868") if od_mode_draw in ["drop", "harbor_drop"] else (Color("#D9534F") if od_mode_draw == "blocked" else M.COL_ON_SIDE)
			var lift_k := 0.0 if IsleMotionScript.is_reduced_motion() else IsleMotionScript.ease_out_ui(_drag_lift_t)
			var sh_off := Vector2(roundf(lerpf(2.0, 3.0, lift_k)), roundf(lerpf(4.0, 7.0, lift_k)))
			M._draw_round_box(self, Rect2(gr.position + sh_off, gr.size), M.COL_FLOAT_SHADOW, Color(0, 0, 0, 0), 0, 9)
			M._draw_round_box(self, gr, Color("#FFFDF7"), ghost_bd, 2, 9)
			var d_thumb := _get_item_thumb(d_iid, d_var)
			if d_thumb != null:
				M.draw_pixel_thumb(self, d_thumb, gr.grow(-2.0))
			else:
				var d_def := db.get_item(d_iid) if db != null else {}
				var d_ic := M.get_duotone_icon(String(d_def.get("icon", "leaf_item")), 24, false)
				if d_ic != null:
					draw_texture(d_ic, Vector2(roundf(gr.position.x + (gr.size.x - 24.0) * 0.5), roundf(gr.position.y + (gr.size.y - 24.0) * 0.5)))
			if d_qty > 1:
				var dqs := str(d_qty)
				var dqw := M.measure_text_px(dqs, 12)
				var dqr := Rect2(roundf(gr.end.x - dqw - 6.0), roundf(gr.end.y - 14.0), dqw + 6.0, 13.0)
				M._draw_round_box(self, dqr, M.COL_SCREEN, M.COL_LINE, 1, 4)
				M.draw_text(self, f, Vector2(roundf(dqr.position.x + 3.0), M.text_baseline_y(dqr.position.y, dqr.size.y, 12)), dqs, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
			if not drag_mode.is_empty():
				var badge_txt := "+堆叠" if drag_mode == "merge" else ("互换" if drag_mode == "swap" else "移至")
				var badge_bg := Color("#E4F5E8") if drag_mode == "merge" else (Color("#FDECE2") if drag_mode == "swap" else Color("#F5F1E4"))
				var badge_bd := Color("#42A868") if drag_mode == "merge" else (Color("#E67A45") if drag_mode == "swap" else M.COL_LINE)
				var badge_fg := Color("#216E3F") if drag_mode == "merge" else (Color("#A6441E") if drag_mode == "swap" else M.COL_INK_DEEP)
				var bw := M.measure_text_px(badge_txt, 12) + 12.0
				var br := _drag_badge_rect(gr, bw)
				M._draw_round_box(self, br, badge_bg, badge_bd, 1, 5)
				M.draw_text(self, f, Vector2(br.position.x, M.text_baseline_y(br.position.y, br.size.y, 12)), badge_txt, HORIZONTAL_ALIGNMENT_CENTER, br.size.x, 12, badge_fg, true)
			elif not outside_drop.is_empty():
				var od_txt := String(outside_drop.get("badge", ""))
				var od_ok := od_mode_draw in ["drop", "harbor_drop"]
				var od_bg := Color("#E4F5E8") if od_ok else Color("#FCE8E6")
				var od_bd := Color("#42A868") if od_ok else Color("#D9534F")
				var od_fg := Color("#216E3F") if od_ok else Color("#9C2B27")
				var obw := M.measure_text_px(od_txt, 12) + 14.0
				var obr := _drag_badge_rect(gr, obw)
				M._draw_round_box(self, obr, od_bg, od_bd, 1, 5)
				M.draw_text(self, f, Vector2(obr.position.x, M.text_baseline_y(obr.position.y, obr.size.y, 12)), od_txt, HORIZONTAL_ALIGNMENT_CENTER, obr.size.x, 12, od_fg, true)
