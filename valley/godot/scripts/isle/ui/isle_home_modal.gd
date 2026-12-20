extends Control
class_name IsleHomeModal
## MaiValley Rounded Millennium × Nintendo Player Home Hub (我的家).
## 3-Tier responsive (Desktop 660x414+, Wide-Short 640x360, Compact 540x360),
## tactile M.KeycapState, crisp integer 12px/24px pixel typography, zero tofu glyphs.
## - Tab 1: 居家仓库 (5 labeled category filters on desktop/wide, dual storage/pocket grids, [sofa 3D 布置])
## - Tab 2: 冰箱 (perishable freshness jewel indicators, quick deposit/withdraw)
## - Tab 3: 改建 (mini pixel room blueprint, renovation studio CTA, independent storage expansion)
## - Tab 4: 评鉴 (HHA rank badge, 3-wall feng shui compass, 6-room score cards, 7-trophy ladder)

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")
const IsleHomeScript = preload("res://scripts/isle/facilities/isle_home.gd")
const IsleOnboardingScript = preload("res://scripts/isle/facilities/isle_onboarding.gd")
const IsleHomeEvalScript = preload("res://scripts/isle/meta/isle_home_eval.gd")
const IsleFoodEcologyScript = preload("res://scripts/isle/activities/isle_food_ecology.gd")
const IsleHouseBlueprintScript = preload("res://scripts/isle/facilities/isle_house_blueprint.gd")

signal upgrade_home_requested()
signal upgrade_storage_requested()
signal deposit_slot_requested(pocket_slot: int)
signal withdraw_storage_requested(storage_idx: int)
signal deposit_fridge_requested(pocket_slot: int)
signal withdraw_fridge_requested(fridge_idx: int)
signal enter_interior_decor_requested()
signal set_roof_color_requested(roof_color: String)
signal simulate_hha_requested()
signal open_renovation_requested(initial_tab: String)
signal closed()

const TABS: Array[Dictionary] = [
	{"id": "storage", "label": "仓库", "short": "仓库", "icon": "package"},
	{"id": "fridge", "label": "冰箱", "short": "冰箱", "icon": "cooking_pot"},
	{"id": "upgrade", "label": "改建", "short": "改建", "icon": "house_edit"},
	{"id": "hha", "label": "评鉴", "short": "评鉴", "icon": "trophy"},
]

const LED_IGNITE_DUR_S: float = 0.160
const LED_IGNITE_STAGGER_S: float = 0.055
const ROOM_ORDER: Array[Dictionary] = [
	{"id": "main", "label": "主厅"},
	{"id": "back", "label": "后室"},
	{"id": "left", "label": "左室"},
	{"id": "right", "label": "右室"},
	{"id": "upstairs", "label": "二楼"},
	{"id": "basement", "label": "地下室"},
]

const STORAGE_FILTERS: Array[Dictionary] = [
	{"id": "all", "label": "全部", "icon": "folder"},
	{"id": "furniture", "label": "家具", "icon": "sofa"},
	{"id": "material", "label": "材料", "icon": "leaf"},
	{"id": "tool", "label": "工具", "icon": "hammer"},
	{"id": "critter", "label": "生物", "icon": "butterfly"},
]

const ROOF_SWATCHES: Array[Dictionary] = [
	{"id": "terracotta", "label": "红陶", "col": Color("#D16D4A")},
	{"id": "moss_green", "label": "苔绿", "col": Color("#639463")},
	{"id": "slate_blue", "label": "石青", "col": Color("#5B7894")},
	{"id": "berry_red", "label": "浆红", "col": Color("#B85058")},
	{"id": "honey_ochre", "label": "蜜黄", "col": Color("#D9A84E")},
	{"id": "lavender", "label": "梅紫", "col": Color("#9A6E86")},
]

var db: IsleContentDBScript
var pockets: IslePocketsScript
var wallet: IsleWalletScript
var home: IsleHomeScript
var onboarding: IsleOnboardingScript
var home_eval: IsleHomeEvalScript = null
var thumb_baker: Variant = null

var is_open: bool = false
var _tab: String = "storage"
var _fs_anim_t: float = 1.0
var _storage_filter: String = "all"
var _storage_page: int = 0
var _pocket_page: int = 0
var _selected_storage_idx: int = -1
var _selected_pocket_idx: int = -1
var _tier: int = M.TIER_DESKTOP
var _is_compact: bool = false
var _kstate: M.KeycapState = M.KeycapState.new()

var _panel_rect: Rect2 = Rect2()
var _close_rect: Rect2 = Rect2()
var _tab_rects: Array[Rect2] = []
var _filter_rects: Array[Rect2] = []
var _storage_cards: Array[Dictionary] = []
var _pocket_cards: Array[Dictionary] = []
var _storage_pag: Dictionary = {}
var _pocket_pag: Dictionary = {}
var _roof_rects: Array[Dictionary] = []
var _storage_upg_rect: Rect2 = Rect2()
var _enter_3d_rect: Rect2 = Rect2()
var _cta_rect: Rect2 = Rect2()


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	if not resized.is_connected(_on_resized):
		resized.connect(_on_resized)


func _on_resized() -> void:
	if is_open:
		_compute_layout()
		queue_redraw()


func setup(p_db: IsleContentDBScript, p_pockets: IslePocketsScript, p_wallet: IsleWalletScript, p_home: IsleHomeScript, p_onb: IsleOnboardingScript, p_baker: Variant = null) -> void:
	db = p_db
	pockets = p_pockets
	wallet = p_wallet
	home = p_home
	onboarding = p_onb
	thumb_baker = p_baker


func setup_m6(p_home_eval: IsleHomeEvalScript) -> void:
	home_eval = p_home_eval


func trigger_feng_shui_ignite() -> void:
	_fs_anim_t = 1.0 if DisplayServer.get_name() == "headless" else 0.0
	queue_redraw()


func _process(delta: float) -> void:
	if is_open and _tab == "hha" and _fs_anim_t < 1.0:
		_fs_anim_t = minf(1.0, _fs_anim_t + delta / 0.34)
		queue_redraw()


func open_modal(initial_tab: String = "storage") -> void:
	_tab = initial_tab if initial_tab in ["storage", "fridge", "upgrade", "hha"] else "storage"
	is_open = true
	visible = true
	_kstate.reset(self)
	_selected_storage_idx = -1
	_selected_pocket_idx = -1
	_storage_page = 0
	_pocket_page = 0
	if _tab == "hha":
		trigger_feng_shui_ignite()
	_compute_layout()
	ValleyPocketUiTheme.play_sfx("open", self)
	IsleMotionScript.animate_modal_open(self)
	queue_redraw()


func close_modal() -> void:
	if not is_open:
		return
	is_open = false
	visible = false
	_kstate.reset(self)
	closed.emit()


func get_panel_rect() -> Rect2:
	_compute_layout()
	return _panel_rect


func _item_matches_filter(iid: String) -> bool:
	if _storage_filter == "all" or db == null:
		return true
	var cat := db.get_item_category(iid)
	if _storage_filter == "critter":
		return cat in ["fish", "bug", "fossil"]
	if _storage_filter == "material":
		return cat in ["material", "fruit", "seed", "turnip", "consumable"]
	return cat == _storage_filter


func _collect_hit_rects() -> Dictionary:
	var hits: Dictionary = {
		"close": _close_rect,
		"enter_3d": _enter_3d_rect,
		"cta": _cta_rect,
	}
	if _tab == "upgrade" and _storage_upg_rect.has_area():
		hits["storage_upg"] = _storage_upg_rect
	for ti in range(_tab_rects.size()):
		hits["tab_%d" % ti] = _tab_rects[ti]
	if _tab == "storage":
		for fi in range(_filter_rects.size()):
			hits["filt_%d" % fi] = _filter_rects[fi]
	if _tab == "storage" or _tab == "fridge":
		for si in range(_storage_cards.size()):
			hits["sc_%d" % si] = _storage_cards[si]["rect"] as Rect2
		for pi in range(_pocket_cards.size()):
			hits["pc_%d" % pi] = _pocket_cards[pi]["rect"] as Rect2
		var spr: Rect2 = _storage_pag.get("prev_rect", Rect2()) as Rect2
		var snr: Rect2 = _storage_pag.get("next_rect", Rect2()) as Rect2
		var ppr: Rect2 = _pocket_pag.get("prev_rect", Rect2()) as Rect2
		var pnr: Rect2 = _pocket_pag.get("next_rect", Rect2()) as Rect2
		if spr.has_area(): hits["sp_prev"] = spr
		if snr.has_area(): hits["sp_next"] = snr
		if ppr.has_area(): hits["pp_prev"] = ppr
		if pnr.has_area(): hits["pp_next"] = pnr
	return hits


func _compute_layout() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	_tier = M.ui_tier(vs)
	_is_compact = (_tier == M.TIER_TINY)
	var is_large := (_tier == M.TIER_DESKTOP and vs.x >= 860.0 and vs.y >= 530.0)
	var pw := minf(vs.x - 16.0, 516.0 if _is_compact else (616.0 if _tier == M.TIER_WIDE_SHORT else (828.0 if is_large else 636.0)))
	var ph := minf(vs.y - 16.0, 340.0 if _is_compact else (344.0 if _tier == M.TIER_WIDE_SHORT else (520.0 if is_large else 396.0)))
	var px := roundf((vs.x - pw) * 0.5)
	var py := roundf((vs.y - ph) * 0.5)
	_panel_rect = Rect2(px, py, pw, ph)

	var pad := 10.0 if not is_large else 16.0
	var hdr_h := 24.0 if not is_large else 30.0
	var close_w := 26.0 if _is_compact else (32.0 if is_large else 28.0)
	_close_rect = Rect2(px + pw - pad - close_w, py + (7.0 if not is_large else 10.0), close_w, hdr_h)

	_tab_rects.clear()
	var tx := px + pad
	var ty := py + pad + hdr_h + (5.0 if not is_large else 8.0)
	var tw := 58.0 if _is_compact else (62.0 if not is_large else 74.0)
	var th := 22.0 if not is_large else 26.0
	var t_gap := 4.0 if not is_large else 6.0
	for _i in range(TABS.size()):
		_tab_rects.append(Rect2(tx, ty, tw, th))
		tx += tw + t_gap

	_filter_rects.clear()
	if _tab == "storage" and not _tab_rects.is_empty():
		var f_gap := 3.0 if _is_compact else (4.0 if not is_large else 5.0)
		var avail_fx := _tab_rects[_tab_rects.size() - 1].end.x + (8.0 if not is_large else 12.0)
		var avail_fw := (px + pw - pad) - avail_fx
		var fw := 26.0 if _is_compact else minf(58.0, floorf((avail_fw - f_gap * float(STORAGE_FILTERS.size() - 1)) / float(STORAGE_FILTERS.size())))
		var tot_fw := fw * float(STORAGE_FILTERS.size()) + f_gap * float(STORAGE_FILTERS.size() - 1)
		var fx := roundf((px + pw - pad) - tot_fw)
		for _fi in range(STORAGE_FILTERS.size()):
			_filter_rects.append(Rect2(fx, ty, fw, th))
			fx += fw + f_gap

	var foot_h := 28.0 if not is_large else 36.0
	var foot_y := py + ph - pad - foot_h
	_enter_3d_rect = Rect2(px + pad, foot_y, 82.0 if _is_compact else (106.0 if not is_large else 132.0), foot_h)
	var cta_w := 148.0 if _is_compact else (164.0 if not is_large else 212.0)
	_cta_rect = Rect2(px + pw - pad - cta_w, foot_y, cta_w, foot_h)

	var body_y := ty + th + (6.0 if not is_large else 8.0)
	var body_h := foot_y - body_y - (6.0 if not is_large else 8.0)
	_storage_cards.clear()
	_pocket_cards.clear()
	_roof_rects.clear()

	if (_tab == "storage" or _tab == "fridge") and home != null and pockets != null:
		var is_fridge_tab := (_tab == "fridge")
		var split_gap := 8.0 if not is_large else 14.0
		var half_w := floorf((pw - pad * 2.0 - split_gap) * 0.5)
		var cols := 4 if _is_compact else 5
		var gap := 4.0 if not is_large else 6.0
		var cw := floorf((half_w - 16.0 - gap * float(cols - 1)) / float(cols))
		var ch := 44.0 if not is_large else 54.0
		var pag_reserve := 26.0 if not is_large else 32.0
		var max_r := maxi(1, int(floor((body_h - 24.0 - pag_reserve) / (ch + gap))))
		var per_page := cols * max_r

		var s_list: Array[Dictionary] = []
		var src_arr: Array[Dictionary] = home.fridge_items if is_fridge_tab else home.storage_items
		for i in range(src_arr.size()):
			var st := src_arr[i]
			var st_iid := String(st.get("id", ""))
			if is_fridge_tab or _item_matches_filter(st_iid):
				s_list.append({"idx": i, "id": st_iid, "qty": int(st.get("qty", 1)), "variant": String(st.get("variant", "")), "slot": st})
		var s_pages := maxi(1, int(ceil(float(s_list.size()) / float(per_page))))
		_storage_page = clampi(_storage_page, 0, s_pages - 1)
		var s0 := _storage_page * per_page
		var grid_w := float(cols) * cw + float(cols - 1) * gap
		var sx0 := roundf(px + pad + (half_w - grid_w) * 0.5)
		for k in range(mini(per_page, s_list.size() - s0)):
			var r_i := k / cols; var c_i := k % cols
			var item := s_list[s0 + k]
			item["rect"] = Rect2(sx0 + float(c_i) * (cw + gap), body_y + 22.0 + float(r_i) * (ch + gap), cw, ch)
			_storage_cards.append(item)

		var right_w := pw - pad * 2.0 - half_w - split_gap
		var rx0 := roundf(px + pad + half_w + split_gap + (right_w - grid_w) * 0.5)
		var p_list: Array[Dictionary] = []
		for si in range(pockets.slots.size()):
			var sd := pockets.get_slot(si)
			if sd.is_empty():
				continue
			var p_iid := String(sd.get("id", ""))
			if is_fridge_tab:
				if p_iid != "spoiled_food" and IsleHomeScript.is_fridge_eligible_item(p_iid, db):
					p_list.append({"slot_idx": si, "id": p_iid, "qty": int(sd.get("qty", 1)), "variant": String(sd.get("variant", "")), "slot": sd})
			elif _item_matches_filter(p_iid):
				p_list.append({"slot_idx": si, "id": p_iid, "qty": int(sd.get("qty", 1)), "variant": String(sd.get("variant", "")), "slot": sd})
		var p_pages := maxi(1, int(ceil(float(p_list.size()) / float(per_page))))
		_pocket_page = clampi(_pocket_page, 0, p_pages - 1)
		var p0 := _pocket_page * per_page
		for k in range(mini(per_page, p_list.size() - p0)):
			var r_i := k / cols; var c_i := k % cols
			var item := p_list[p0 + k]
			item["rect"] = Rect2(rx0 + float(c_i) * (cw + gap), body_y + 22.0 + float(r_i) * (ch + gap), cw, ch)
			_pocket_cards.append(item)
	elif _tab == "upgrade":
		var lpad := 10.0 if not is_large else 18.0
		var rx := px + pad + lpad
		var btn_h := 26.0 if not is_large else 32.0
		var btn_y := body_y + body_h - btn_h - (8.0 if not is_large else 12.0)
		_storage_upg_rect = Rect2(rx, btn_y, pw - pad * 2.0 - lpad * 2.0, btn_h)


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		if (event as InputEventKey).keycode == KEY_ESCAPE:
			ValleyPocketUiTheme.play_sfx("close", self)
			close_modal()
			accept_event()
			return
	_kstate.update(self, event, _collect_hit_rects())
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			ValleyPocketUiTheme.play_sfx("close", self)
			close_modal(); accept_event(); return
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and (_tab == "storage" or _tab == "fridge"):
			if mb.position.x < _panel_rect.position.x + _panel_rect.size.x * 0.5:
				_storage_page = maxi(0, _storage_page - 1)
			else:
				_pocket_page = maxi(0, _pocket_page - 1)
			queue_redraw(); accept_event(); return
		if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and (_tab == "storage" or _tab == "fridge"):
			if mb.position.x < _panel_rect.position.x + _panel_rect.size.x * 0.5:
				_storage_page += 1
			else:
				_pocket_page += 1
			queue_redraw(); accept_event(); return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		var mp := mb.position
		if _close_rect.has_point(mp) or not _panel_rect.has_point(mp):
			ValleyPocketUiTheme.play_sfx("close", self)
			close_modal(); accept_event(); return
		for ti in range(_tab_rects.size()):
			if _tab_rects[ti].has_point(mp):
				_tab = String(TABS[ti]["id"])
				_selected_storage_idx = -1
				_selected_pocket_idx = -1
				_storage_page = 0
				_pocket_page = 0
				if _tab == "hha":
					trigger_feng_shui_ignite()
				ValleyPocketUiTheme.play_sfx("tab", self)
				queue_redraw(); accept_event(); return
		if _enter_3d_rect.has_point(mp):
			ValleyPocketUiTheme.play_sfx("confirm", self)
			close_modal()
			enter_interior_decor_requested.emit()
			accept_event(); return
		if _tab == "storage" or _tab == "fridge":
			var is_fr := (_tab == "fridge")
			if not is_fr:
				for fi in range(_filter_rects.size()):
					if _filter_rects[fi].has_point(mp):
						_storage_filter = String(STORAGE_FILTERS[fi]["id"])
						_storage_page = 0; _pocket_page = 0
						_selected_storage_idx = -1; _selected_pocket_idx = -1
						ValleyPocketUiTheme.play_sfx("tab", self)
						queue_redraw(); accept_event(); return
			var spr: Rect2 = _storage_pag.get("prev_rect", Rect2()) as Rect2
			var snr: Rect2 = _storage_pag.get("next_rect", Rect2()) as Rect2
			if spr.has_area() and spr.has_point(mp): _storage_page = maxi(0, _storage_page - 1); ValleyPocketUiTheme.play_sfx("tab", self); queue_redraw(); accept_event(); return
			if snr.has_area() and snr.has_point(mp): _storage_page += 1; ValleyPocketUiTheme.play_sfx("tab", self); queue_redraw(); accept_event(); return
			var ppr: Rect2 = _pocket_pag.get("prev_rect", Rect2()) as Rect2
			var pnr: Rect2 = _pocket_pag.get("next_rect", Rect2()) as Rect2
			if ppr.has_area() and ppr.has_point(mp): _pocket_page = maxi(0, _pocket_page - 1); ValleyPocketUiTheme.play_sfx("tab", self); queue_redraw(); accept_event(); return
			if pnr.has_area() and pnr.has_point(mp): _pocket_page += 1; ValleyPocketUiTheme.play_sfx("tab", self); queue_redraw(); accept_event(); return
			for sc in _storage_cards:
				if (sc["rect"] as Rect2).has_point(mp):
					var idx := int(sc["idx"])
					if mb.double_click or _selected_storage_idx == idx:
						if is_fr:
							withdraw_fridge_requested.emit(idx)
						else:
							withdraw_storage_requested.emit(idx)
						_selected_storage_idx = -1
					else:
						_selected_storage_idx = idx
						_selected_pocket_idx = -1
					ValleyPocketUiTheme.play_sfx("press", self)
					queue_redraw(); accept_event(); return
			for pc in _pocket_cards:
				if (pc["rect"] as Rect2).has_point(mp):
					var sidx := int(pc["slot_idx"])
					if mb.double_click or _selected_pocket_idx == sidx:
						if is_fr:
							deposit_fridge_requested.emit(sidx)
						else:
							deposit_slot_requested.emit(sidx)
						_selected_pocket_idx = -1
					else:
						_selected_pocket_idx = sidx
						_selected_storage_idx = -1
					ValleyPocketUiTheme.play_sfx("press", self)
					queue_redraw(); accept_event(); return
			if _cta_rect.has_point(mp):
				if _selected_storage_idx >= 0:
					if is_fr:
						withdraw_fridge_requested.emit(_selected_storage_idx)
					else:
						withdraw_storage_requested.emit(_selected_storage_idx)
					_selected_storage_idx = -1
					ValleyPocketUiTheme.play_sfx("confirm", self)
				elif _selected_pocket_idx >= 0:
					if is_fr:
						deposit_fridge_requested.emit(_selected_pocket_idx)
					else:
						deposit_slot_requested.emit(_selected_pocket_idx)
					_selected_pocket_idx = -1
					ValleyPocketUiTheme.play_sfx("confirm", self)
				accept_event(); return
		elif _tab == "upgrade":
			if _storage_upg_rect.has_area() and _storage_upg_rect.has_point(mp) and home != null and home.stage >= 1:
				ValleyPocketUiTheme.play_sfx("confirm", self)
				upgrade_storage_requested.emit()
				queue_redraw(); accept_event(); return
			if _cta_rect.has_point(mp):
				ValleyPocketUiTheme.play_sfx("confirm", self)
				open_renovation_requested.emit("structure")
				accept_event(); return
		elif _tab == "hha":
			if _cta_rect.has_point(mp):
				ValleyPocketUiTheme.play_sfx("confirm", self)
				trigger_feng_shui_ignite()
				simulate_hha_requested.emit()
				accept_event(); return


func _draw() -> void:
	if not is_open or db == null or home == null:
		return
	_compute_layout()
	var f := M.get_body_font()
	if f == null:
		return
	var is_large := (_tier == M.TIER_DESKTOP and size.x >= 860.0 and size.y >= 530.0)
	var pr := _panel_rect
	var close_r := _close_rect
	var enter_3d_r := _enter_3d_rect
	var cta_r := _cta_rect

	draw_rect(Rect2(Vector2.ZERO, size), M.COL_BACKDROP, true)
	M.draw_chassis(self, pr, true, M.COL_PANEL)

	var pad := 10.0 if not is_large else 16.0
	var px := pr.position.x
	var py := pr.position.y
	var pw := pr.size.x

	# Clean Header: Rainbow emblem + dynamic blueprint title + storage capacity pill + pure [close] icon!
	var cur_bp := home.get_effective_blueprint()
	var st_name := "露营帐篷" if bool(cur_bp.get("is_tent", home.stage <= 0)) else ("%d×%d · %d层住宅" % [int(cur_bp.get("footprint_w", 3)), int(cur_bp.get("footprint_h", 3)), int(cur_bp.get("floors", 1))])
	var cap_s := ("%d/%d" % [home.get_fridge_used_count(), IsleHomeScript.FRIDGE_CAPACITY]) if _tab == "fridge" else ("%d/%d" % [home.get_storage_used_count(), home.get_storage_capacity()])
	var cap_w := clampf(M.measure_text_px(cap_s, 12) + 46.0, 82.0, 132.0)
	var cap_r := Rect2(close_r.position.x - cap_w - 8.0, close_r.position.y + 1.0, cap_w, close_r.size.y - 2.0)
	M.draw_module_header(self, pr, "我的家 · %s" % st_name, f, not is_large, cap_r.position.x - 8.0, true, is_large)
	M.draw_badge_pill(self, cap_r, "cooking_pot" if _tab == "fridge" else "package", cap_s, Color("#F6F1E2"), M.COL_RULE, M.COL_INK_DEEP)
	M.draw_icon_keycap(self, close_r, "close", "", "normal", _kstate.is_pressed("close"), _kstate.is_hovered("close"))

	for ti in range(TABS.size()):
		var act := (String(TABS[ti]["id"]) == _tab)
		var tk := "tab_%d" % ti
		var tlbl := String(TABS[ti]["short"]) if _is_compact else String(TABS[ti]["label"])
		M.draw_icon_keycap(self, _tab_rects[ti], String(TABS[ti]["icon"]), tlbl, "mint" if act else "normal", _kstate.is_pressed(tk), _kstate.is_hovered(tk))

	if _tab == "storage":
		for fi in range(_filter_rects.size()):
			var fact := (String(STORAGE_FILTERS[fi]["id"]) == _storage_filter)
			var fk := "filt_%d" % fi
			var flbl := "" if _is_compact else String(STORAGE_FILTERS[fi]["label"])
			M.draw_icon_keycap(self, _filter_rects[fi], String(STORAGE_FILTERS[fi]["icon"]), flbl, "mint" if fact else "normal", _kstate.is_pressed(fk), _kstate.is_hovered(fk))

	# Bottom-Left Direct 3D Decorate Mode Entry
	M.draw_icon_keycap(self, enter_3d_r, "sofa", "布置" if _is_compact else "布置房间", "mint", _kstate.is_pressed("enter_3d"), _kstate.is_hovered("enter_3d"))

	var body_y := _tab_rects[0].end.y + (6.0 if not is_large else 8.0)
	var body_h := cta_r.position.y - body_y - (6.0 if not is_large else 8.0)
	_storage_pag = {}
	_pocket_pag = {}

	if _tab == "storage" or _tab == "fridge":
		var is_fr_draw := (_tab == "fridge")
		var split_gap := 8.0 if not is_large else 14.0
		var half_w := floorf((pw - pad * 2.0 - split_gap) * 0.5)
		var lr := Rect2(px + pad, body_y, half_w, body_h)
		var rr := Rect2(px + pad + half_w + split_gap, body_y, pw - pad * 2.0 - half_w - split_gap, body_h)
		M.draw_lcd_screen(self, lr, false, true)
		M.draw_lcd_screen(self, rr, false, true)
		var fridge_on := is_fr_draw and home.has_placed_fridge(db)
		var left_hdr := ("冰箱 · 保鲜中" if fridge_on else "冰箱 · 常温(摆冰箱保鲜)") if is_fr_draw else "仓库"
		M.draw_text(self, f, Vector2(lr.position.x + 10.0, lr.position.y + 16.0), M.fit_text_px(left_hdr, lr.size.x - 20.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ACCENT_TEXT if fridge_on else M.COL_SCREEN_DIM)
		M.draw_text(self, f, Vector2(rr.position.x + 10.0, rr.position.y + 16.0), "口袋食材" if is_fr_draw else "口袋", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)

		if _storage_cards.is_empty():
			M.draw_empty_state(self, Rect2(lr.position.x, lr.position.y + 20.0, lr.size.x, lr.size.y - 24.0), "cooking_pot" if is_fr_draw else "package", "冰箱空空的" if is_fr_draw else "仓库空空的", "点击右侧口袋物品即可收纳")
		for si in range(_storage_cards.size()):
			var sc := _storage_cards[si]
			var r := sc["rect"] as Rect2
			var is_sel := (_selected_storage_idx == int(sc["idx"]))
			var sk := "sc_%d" % si
			var cf := M.draw_keycap(self, r, "mint" if is_sel else "normal", _kstate.is_pressed(sk), _kstate.is_hovered(sk))
			if is_sel:
				M.draw_focus_brackets(self, r, 0.0, M.COL_HOT)
			var th: Texture2D = thumb_baker.get_thumb(String(sc["id"]), String(sc.get("variant", ""))) if (thumb_baker != null and thumb_baker.has_method("get_thumb")) else null
			if th != null:
				M.draw_pixel_thumb(self, th, cf.grow(-2.0))
			_draw_freshness_dot(cf, sc.get("slot", {}) as Dictionary)
			if int(sc["qty"]) > 1:
				M.draw_text(self, f, Vector2(cf.position.x, cf.end.y - 2.0), "%d" % int(sc["qty"]), HORIZONTAL_ALIGNMENT_RIGHT, cf.size.x - 3.0, 12, M.COL_ON_INK if is_sel else M.COL_INK_DEEP)
		if _pocket_cards.is_empty():
			M.draw_empty_state(self, Rect2(rr.position.x, rr.position.y + 20.0, rr.size.x, rr.size.y - 24.0), "bag", "口袋空空的")
		for pi in range(_pocket_cards.size()):
			var pc := _pocket_cards[pi]
			var r := pc["rect"] as Rect2
			var is_sel := (_selected_pocket_idx == int(pc["slot_idx"]))
			var pk := "pc_%d" % pi
			var cf := M.draw_keycap(self, r, "mint" if is_sel else "normal", _kstate.is_pressed(pk), _kstate.is_hovered(pk))
			if is_sel:
				M.draw_focus_brackets(self, r, 0.0, M.COL_HOT)
			var th: Texture2D = thumb_baker.get_thumb(String(pc["id"]), String(pc.get("variant", ""))) if (thumb_baker != null and thumb_baker.has_method("get_thumb")) else null
			if th != null:
				M.draw_pixel_thumb(self, th, cf.grow(-2.0))
			_draw_freshness_dot(cf, pc.get("slot", {}) as Dictionary)
			if int(pc["qty"]) > 1:
				M.draw_text(self, f, Vector2(cf.position.x, cf.end.y - 2.0), "%d" % int(pc["qty"]), HORIZONTAL_ALIGNMENT_RIGHT, cf.size.x - 3.0, 12, M.COL_ON_INK if is_sel else M.COL_INK_DEEP)

		var cols := 4 if _is_compact else 5
		var ch := 44.0 if not is_large else 54.0
		var gap := 4.0 if not is_large else 6.0
		var pag_h := 20.0 if not is_large else 24.0
		var max_r := maxi(1, int(floor((body_h - 24.0 - (pag_h + 6.0)) / (ch + gap))))
		var per_page := cols * max_r
		var s_total := 0
		var src_cnt_arr: Array[Dictionary] = home.fridge_items if is_fr_draw else home.storage_items
		for st in src_cnt_arr:
			if is_fr_draw or _item_matches_filter(String(st.get("id", ""))): s_total += 1
		var p_total := 0
		if pockets != null:
			for si in range(pockets.slots.size()):
				var sd := pockets.get_slot(si)
				if sd.is_empty(): continue
				var p_id_c := String(sd.get("id", ""))
				if (is_fr_draw and p_id_c != "spoiled_food" and IsleHomeScript.is_fridge_eligible_item(p_id_c, db)) or ((not is_fr_draw) and _item_matches_filter(p_id_c)):
					p_total += 1
		_storage_pag = M.draw_pagination_bar(self, Rect2(lr.position.x + 8.0, lr.end.y - pag_h - 4.0, lr.size.x - 16.0, pag_h), _storage_page, maxi(1, int(ceil(float(s_total) / float(per_page)))), _is_compact)
		_pocket_pag = M.draw_pagination_bar(self, Rect2(rr.position.x + 8.0, rr.end.y - pag_h - 4.0, rr.size.x - 16.0, pag_h), _pocket_page, maxi(1, int(ceil(float(p_total) / float(per_page)))), _is_compact)

		var sel_desc := ""
		var sel_slot_d: Dictionary = {}
		if _selected_storage_idx >= 0 and _selected_storage_idx < src_cnt_arr.size():
			sel_slot_d = src_cnt_arr[_selected_storage_idx]
		elif _selected_pocket_idx >= 0 and pockets != null and not pockets.get_slot(_selected_pocket_idx).is_empty():
			sel_slot_d = pockets.get_slot(_selected_pocket_idx)
		if not sel_slot_d.is_empty():
			sel_desc = db.get_item_name(String(sel_slot_d.get("id", "")))
			var fi := IsleFoodEcologyScript.get_slot_freshness_info(sel_slot_d, db)
			if bool(fi.get("perishable", false)):
				sel_desc += " · %s %d%%" % [String(fi.get("state_zh", "新鲜")), int(fi.get("min_pct", 100))]
		if not sel_desc.is_empty():
			var mid_w := cta_r.position.x - enter_3d_r.end.x - 12.0
			if mid_w >= 68.0:
				M.draw_text(self, f, Vector2(enter_3d_r.end.x + 6.0, M.text_baseline_y(cta_r.position.y, cta_r.size.y, 12)), M.fit_text_px(sel_desc, mid_w, 12), HORIZONTAL_ALIGNMENT_CENTER, mid_w, 12, M.COL_INK_DEEP)

		var can_act := _selected_storage_idx >= 0 or (_selected_pocket_idx >= 0 and (is_fr_draw or home.get_storage_capacity() > 0))
		var b_ic := "withdraw" if _selected_storage_idx >= 0 else ("deposit" if _selected_pocket_idx >= 0 else "package")
		var blbl := ("取出" if _selected_storage_idx >= 0 else ("冷藏" if is_fr_draw else "存入")) if can_act else "存取"
		M.draw_icon_keycap(self, cta_r, b_ic, blbl, "coral" if can_act else "locked", can_act and _kstate.is_pressed("cta"), can_act and _kstate.is_hovered("cta"))

	elif _tab == "upgrade":
		var br := Rect2(px + pad, body_y, pw - pad * 2.0, body_h)
		var st_upg_r := _storage_upg_rect
		M.draw_lcd_screen(self, br, false, true)
		var lpad := 10.0 if not is_large else 16.0
		var ix := br.position.x + lpad
		var iw := br.size.x - lpad * 2.0
		var top_y := br.position.y + (10.0 if not is_large else 14.0)

		var hl_y := st_upg_r.position.y - (8.0 if not is_large else 12.0)
		var split_h := maxf(80.0, hl_y - top_y - (8.0 if not is_large else 10.0))
		var left_w := floorf(iw * 0.48)
		var mid_x := ix + left_w + (8.0 if not is_large else 12.0)
		var right_x := mid_x + (8.0 if not is_large else 12.0)
		var right_w := ix + iw - right_x

		# LEFT COLUMN: Miniature Pixel Architectural Map + Roof Swatch + Loan Pill
		var bp_now := home.get_effective_blueprint()
		var is_t_now := bool(bp_now.get("is_tent", home.stage <= 0))
		var ext_now: Dictionary = bp_now.get("exterior", {}) as Dictionary if bp_now.get("exterior") is Dictionary else {}
		var roof_c := Color("#D16D4A")
		for rsw in ROOF_SWATCHES:
			if String(rsw["id"]) == String(ext_now.get("roof_color", home.roof_color)):
				roof_c = rsw["col"] as Color
				break
		M._draw_round_box(self, Rect2(ix, top_y + 1.0, 12.0, 12.0), roof_c, M.COL_LINE, 1, 3)
		var fp_tag := "露营帐篷" if is_t_now else ("%d×%d · %d层 · %d室" % [int(bp_now.get("footprint_w", 3)), int(bp_now.get("footprint_h", 3)), int(bp_now.get("floors", 1)), home.get_unlocked_rooms().size()])
		M.draw_text(self, f, Vector2(ix + 17.0, top_y + 12.0), M.fit_text_px(fp_tag, left_w - 18.0, 12), HORIZONTAL_ALIGNMENT_LEFT, left_w - 18.0, 12, M.COL_INK_DEEP, true)

		var debt_h := 22.0 if not is_large else 26.0
		var debt_y := top_y + split_h - debt_h
		var map_y := top_y + 20.0
		var map_h := maxf(44.0, debt_y - map_y - 8.0)
		var map_r := Rect2(ix, map_y, left_w, map_h)
		M.draw_cozy_card(self, map_r, Color("#F6F1E4"), Color("#D8CEB9"), Color("#E2DAC8"), 4.0)
		var unl := home.get_unlocked_rooms()
		var mcx := roundf(map_r.position.x + map_r.size.x * 0.5)
		var mcy := roundf(map_r.position.y + map_r.size.y * 0.54)
		var m_rects := {
			"main": Rect2(mcx - 18.0, mcy - 9.0, 36.0, 20.0),
			"back": Rect2(mcx - 15.0, mcy - 28.0, 30.0, 16.0),
			"left": Rect2(mcx - 50.0, mcy - 8.0, 28.0, 18.0),
			"right": Rect2(mcx + 22.0, mcy - 8.0, 28.0, 18.0),
			"upstairs": Rect2(map_r.end.x - 36.0, map_r.position.y + 7.0, 28.0, 16.0),
			"basement": Rect2(map_r.position.x + 8.0, map_r.position.y + 7.0, 28.0, 16.0),
		}
		# Orthogonal crisp pixel corridors (zero slanted smooth lines!)
		var main_c := (m_rects["main"] as Rect2).get_center().round()
		for rk in ["back", "left", "right", "upstairs", "basement"]:
			if unl.has(rk):
				var rc := (m_rects[rk] as Rect2).get_center().round()
				draw_rect(Rect2(minf(main_c.x, rc.x), main_c.y - 1.0, absf(rc.x - main_c.x) + 2.0, 2.0), Color("#7AA884"), true)
				draw_rect(Rect2(rc.x - 1.0, minf(main_c.y, rc.y), 2.0, absf(rc.y - main_c.y) + 2.0), Color("#7AA884"), true)
		for rk in ["main", "back", "left", "right", "upstairs", "basement"]:
			var rr_m: Rect2 = m_rects[rk] as Rect2
			var is_on := unl.has(rk)
			M._draw_round_box(self, rr_m, Color("#BBE5C5") if is_on else Color("#EFEAD9"), M.COL_METER if is_on else M.COL_RULE, 1, 4)
			var rlbl_m := "主厅" if rk == "main" else ("后室" if rk == "back" else ("左室" if rk == "left" else ("右室" if rk == "right" else ("二楼" if rk == "upstairs" else "地下"))))
			M.draw_text(self, f, Vector2(rr_m.position.x, M.text_baseline_y(rr_m.position.y, rr_m.size.y, 12)), rlbl_m, HORIZONTAL_ALIGNMENT_CENTER, rr_m.size.x, 12, M.COL_ON_INK if is_on else Color("#9C9486"))

		if home.loan_balance > 0:
			M.draw_badge_pill(self, Rect2(ix, debt_y, left_w, debt_h), "coin", "无息贷 %sG" % IsleWalletScript.format_number(home.loan_balance), Color("#FDF1EA"), Color("#E6B094"), M.COL_DANGER)
		else:
			M.draw_badge_pill(self, Rect2(ix, debt_y, left_w, debt_h), "check", "无房贷", Color("#EDF6EE"), Color("#A9D2B2"), M.COL_ACCENT_TEXT)

		# CENTER VERTICAL HAIRLINE
		M.draw_hairline(self, mid_x, top_y, split_h, true)

		# RIGHT COLUMN: Project Progress + Draft & Escrow KPI Tiles
		var bp_r := Rect2(right_x, top_y, right_w, split_h)
		M.draw_cozy_card(self, bp_r, Color("#F6F1E4"), Color("#D8CEB9"), Color("#E2DAC8"), 4.0)
		var bx := bp_r.position.x + (10.0 if not is_large else 14.0)
		var bw := bp_r.size.x - (20.0 if not is_large else 28.0)
		var by0 := bp_r.position.y + (10.0 if not is_large else 14.0)
		var ren := home.renovation
		var d_cnt := ren.drafts.size() if ren != null else 0
		var esc_cnt := ren.temp_escrow_items.size() if ren != null else 0

		if ren != null and ren.is_under_construction():
			var ic_u := M.get_duotone_icon("hardhat", 12, false)
			if ic_u != null:
				draw_texture(ic_u, Vector2(bx, by0))
			M.draw_text(self, f, Vector2(bx + 16.0, by0 + 10.0), "施工中", HORIZONTAL_ALIGNMENT_LEFT, bw - 16.0, 12, M.COL_HOT_INK, true)
			M.draw_text(self, f, Vector2(bx, by0 + 28.0), M.fit_text_px(String(ren.active_project.get("title", "住宅改建")), bw, 12), HORIZONTAL_ALIGNMENT_LEFT, bw, 12, M.COL_INK_DEEP)
			M.draw_segmented_meter(self, Rect2(bx, by0 + 38.0, bw, 12.0), 0.55, 10, M.COL_METER)
		elif ren != null and ren.is_preparing():
			var rb := int(ren.active_project.get("reserve_bells", 0))
			var fb := int(ren.active_project.get("fee_bells", 0))
			var ic_p := M.get_duotone_icon("hardhat", 12, false)
			if ic_p != null:
				draw_texture(ic_p, Vector2(bx, by0))
			M.draw_text(self, f, Vector2(bx + 16.0, by0 + 10.0), "筹备中", HORIZONTAL_ALIGNMENT_LEFT, bw - 16.0, 12, M.COL_ACCENT_TEXT, true)
			M.draw_segmented_meter(self, Rect2(bx, by0 + 20.0, bw, 11.0), clampf(float(rb) / float(maxi(1, fb)), 0.0, 1.0), 10, M.COL_METER)
			M.draw_text(self, f, Vector2(bx, by0 + 45.0), "%s / %sG" % [IsleWalletScript.format_number(rb), IsleWalletScript.format_number(fb)], HORIZONTAL_ALIGNMENT_LEFT, bw, 12, M.COL_INK_DEEP, true)
		else:
			var ic_i := M.get_duotone_icon("house_edit", 12, false)
			if ic_i != null:
				draw_texture(ic_i, Vector2(bx, by0))
			M.draw_text(self, f, Vector2(bx + 16.0, by0 + 10.0), "改建工坊", HORIZONTAL_ALIGNMENT_LEFT, bw - 16.0, 12, M.COL_ACCENT_TEXT, true)
			M.draw_text(self, f, Vector2(bx, by0 + 28.0), "仓储 %d / %d格" % [home.get_storage_used_count(), home.get_storage_capacity()], HORIZONTAL_ALIGNMENT_LEFT, bw, 12, M.COL_INK_DEEP)
			M.draw_segmented_meter(self, Rect2(bx, by0 + 38.0, bw, 10.0), clampf(float(home.get_storage_used_count()) / float(maxi(1, home.get_storage_capacity())), 0.0, 1.0), 10, M.COL_METER)

		var tile_h := 38.0 if not is_large else 48.0
		var tile_y := bp_r.end.y - tile_h - (8.0 if not is_large else 12.0)
		var tw_r := floorf((bw - 8.0) * 0.5)
		M.draw_stat_tile(self, Rect2(bx, tile_y, tw_r, tile_h), "newspaper", "草案", "%d 份" % d_cnt, M.COL_INK_DEEP, true)
		M.draw_stat_tile(self, Rect2(bx + tw_r + 8.0, tile_y, bw - tw_r - 8.0, tile_h), "package", "暂存", "%d 件" % esc_cnt, Color("#946834") if esc_cnt > 0 else M.COL_SCREEN_DIM, true)

		# HORIZONTAL HAIRLINE + Independent Personal Storage Expansion Bar
		M.draw_hairline(self, ix, hl_y, iw)
		var next_st := IsleHouseBlueprintScript.get_next_storage_tier(home.get_storage_capacity())
		var st_btn_lbl := "建正式屋后可扩仓"
		var st_btn_sty := "locked"
		if home.stage >= 1:
			if next_st.is_empty():
				st_btn_lbl = "仓库已满额 · %d格" % home.get_storage_capacity()
			else:
				var st_cost := int(next_st["cost"])
				var can_buy_st := wallet != null and (wallet.pocket_bells + wallet.abd_bells >= st_cost)
				st_btn_lbl = "独立扩仓 %d→%d格 · %sG" % [home.get_storage_capacity(), int(next_st["capacity"]), IsleWalletScript.format_number(st_cost)]
				st_btn_sty = "mint" if can_buy_st else "normal"
		var can_upg_st := home.stage >= 1 and not next_st.is_empty()
		M.draw_icon_keycap(self, st_upg_r, "package", st_btn_lbl, st_btn_sty, can_upg_st and _kstate.is_pressed("storage_upg"), can_upg_st and _kstate.is_hovered("storage_upg"))
		M.draw_icon_keycap(self, cta_r, "house_edit", "打开改建工坊", "coral", _kstate.is_pressed("cta"), _kstate.is_hovered("cta"))

	elif _tab == "hha":
		var br_h := Rect2(px + pad, body_y, pw - pad * 2.0, body_h)
		_draw_hha_tab(f, br_h, cta_r, is_large)


func _draw_hha_tab(f: Font, br: Rect2, cta_r: Rect2, is_large: bool) -> void:
	M.draw_lcd_screen(self, br, false, true)
	var rep: Dictionary = {}
	if home_eval != null:
		rep = home_eval.evaluate_home(home, db)
	var eligible := bool(rep.get("eligible", false))
	var score := int(rep.get("total_score", 0))
	var rank := String(rep.get("rank", "B")) if eligible else "-"
	var fs_tot := int(rep.get("feng_shui_total", 0))
	var east_on := bool(rep.get("east_red_any", false))
	var west_on := bool(rep.get("west_yellow_any", false))
	var south_on := bool(rep.get("south_green_any", false))
	var dn_pts := int(rep.get("daily_necessities_pts", 0))
	var harm_pts := int(rep.get("harmony_bonus_total", 0))
	var rooms_map: Dictionary = rep.get("rooms", {}) as Dictionary
	var unlocked_rooms: Array = rep.get("unlocked_rooms", []) as Array

	var lpad := 10.0 if not is_large else 16.0
	var ix := br.position.x + lpad
	var iw := br.size.x - lpad * 2.0
	var top_y := br.position.y + (8.0 if not is_large else 14.0)
	var trophy_h := 48.0 if _is_compact else (54.0 if not is_large else 72.0)
	var hl_y := br.end.y - trophy_h - (16.0 if not is_large else 24.0)
	var upper_h := hl_y - top_y
	var left_w := floorf(iw * 0.44)
	var mid_x := ix + left_w + (8.0 if not is_large else 12.0)
	var right_x := mid_x + (8.0 if not is_large else 12.0)
	var right_w := ix + iw - right_x

	# Upper Left: Rank Badge (strict 24px 2x integer pixel font!) + Score + 3-Wall Feng Shui
	var rk_sz := 38.0 if not is_large else 52.0
	var rk_r := Rect2(ix, top_y, rk_sz, rk_sz)
	var rk_bg := Color("#FFF3CC") if rank == "S" else (Color("#E8F6EB") if rank == "A" else Color("#F3EFE2"))
	var rk_bd := M.COL_GOLD if rank == "S" else (M.COL_METER if rank == "A" else Color("#78A8C8"))
	var rk_ink := Color("#946834") if rank == "S" else (M.COL_ACCENT_TEXT if rank == "A" else M.COL_INK_DEEP)
	M.draw_cozy_card(self, rk_r, rk_bg, rk_bd, Color("#E4DDD0"), 4.0)
	M.draw_text(self, f, Vector2(rk_r.position.x, M.text_baseline_y(rk_r.position.y, rk_r.size.y, 24)), rank, HORIZONTAL_ALIGNMENT_CENTER, rk_sz, 24, rk_ink, true)

	var sc_x := rk_r.end.x + (8.0 if not is_large else 12.0)
	var sc_w := left_w - rk_sz - (8.0 if not is_large else 12.0)
	M.draw_text(self, f, Vector2(sc_x, M.text_baseline_y(top_y, rk_sz * 0.45, 12)), "美家评鉴", HORIZONTAL_ALIGNMENT_LEFT, sc_w, 12, M.COL_SCREEN_DIM)
	var sc_str := "%s 分" % IsleWalletScript.format_number(score) if eligible else "待建小屋"
	M.draw_text(self, f, Vector2(sc_x, M.text_baseline_y(top_y + rk_sz * 0.45, rk_sz * 0.55, 12)), M.fit_text_px(sc_str, sc_w, 12), HORIZONTAL_ALIGNMENT_LEFT, sc_w, 12, M.COL_INK_DEEP, true)

	# 3-Wall Feng Shui Indicator (West-Yellow, East-Red, South-Green)
	var fs_y := top_y + rk_sz + (8.0 if not is_large else 14.0)
	var anim_s := _fs_anim_t * 0.34
	var u_east := 1.0 if DisplayServer.get_name() == "headless" else IsleMotionScript.ease_out_ui((anim_s - 0.0) / LED_IGNITE_DUR_S)
	var u_west := 1.0 if DisplayServer.get_name() == "headless" else IsleMotionScript.ease_out_ui((anim_s - LED_IGNITE_STAGGER_S) / LED_IGNITE_DUR_S)
	var u_south := 1.0 if DisplayServer.get_name() == "headless" else IsleMotionScript.ease_out_ui((anim_s - LED_IGNITE_STAGGER_S * 2.0) / LED_IGNITE_DUR_S)
	var off_c := Color("#8A8578")
	var col_east := off_c.lerp(Color("#E45B49"), u_east) if east_on else off_c
	var col_west := off_c.lerp(Color("#F2C44E"), u_west) if west_on else off_c
	var col_south := off_c.lerp(Color("#4FD07A"), u_south) if south_on else off_c

	var fs_pill_h := 22.0 if not is_large else 26.0
	var fs_pill_y := hl_y - fs_pill_h - 6.0
	if not is_large:
		var cw_f := floorf((left_w - 10.0) / 3.0)
		var fcard_h := clampf(fs_pill_y - fs_y - 6.0, 44.0, 62.0)
		var fcards := [
			["西·黄", west_on, col_west, Color("#FFF8D8")],
			["东·红", east_on, col_east, Color("#FFDAD4")],
			["南·绿", south_on, col_south, Color("#D8FFE4")],
		]
		for fi in range(3):
			var fd: Array = fcards[fi] as Array
			var fr := Rect2(ix + float(fi) * (cw_f + 5.0), fs_y, cw_f, fcard_h)
			var is_lit := bool(fd[1])
			M.draw_cozy_card(self, fr, Color("#EDF6EE") if is_lit else Color("#F3EFE2"), M.COL_METER if is_lit else M.COL_RULE, Color("#E4DDD0"), 3.0)
			M.draw_colored_led(self, Vector2(roundf(fr.position.x + (cw_f - 8.0) * 0.5), fr.position.y + 6.0), is_lit, fd[2] as Color, fd[3] as Color)
			M.draw_text(self, f, Vector2(fr.position.x, M.text_baseline_y(fr.position.y + 15.0, 14.0, 12)), String(fd[0]), HORIZONTAL_ALIGNMENT_CENTER, cw_f, 12, M.COL_INK_DEEP)
			M.draw_text(self, f, Vector2(fr.position.x, M.text_baseline_y(fr.end.y - 16.0, 14.0, 12)), "+500" if is_lit else "-", HORIZONTAL_ALIGNMENT_CENTER, cw_f, 12, M.COL_ACCENT_TEXT if is_lit else M.COL_SCREEN_DIM)
		M.draw_badge_pill(self, Rect2(ix, fs_pill_y, left_w, fs_pill_h), "sparkle", "风水 +%d" % fs_tot, Color("#EDF6EE") if fs_tot > 0 else Color("#F3EFE2"), M.COL_METER if fs_tot > 0 else M.COL_RULE, M.COL_ACCENT_TEXT if fs_tot > 0 else M.COL_SCREEN_INK)
	else:
		M.draw_text(self, f, Vector2(ix, fs_y + 10.0), "风水方位", HORIZONTAL_ALIGNMENT_LEFT, left_w, 12, M.COL_INK_DEEP, true)
		var comp_r := Rect2(ix, fs_y + 20.0, 88.0, 68.0)
		M.draw_cozy_card(self, comp_r, Color("#F4EFE0"), M.COL_LINE, Color("#E4DDD0"), 3.0)
		draw_rect(Rect2(comp_r.position.x + 28.0, comp_r.position.y + 2.0, 32.0, 4.0), Color("#8AB8D0"), true)
		draw_rect(Rect2(comp_r.position.x + 2.0, comp_r.position.y + 8.0, 6.0, comp_r.size.y - 16.0), col_west if west_on else Color("#D8D0BE"), true)
		draw_rect(Rect2(comp_r.end.x - 8.0, comp_r.position.y + 8.0, 6.0, comp_r.size.y - 16.0), col_east if east_on else Color("#D8D0BE"), true)
		draw_rect(Rect2(comp_r.position.x + 10.0, comp_r.end.y - 8.0, comp_r.size.x - 20.0, 6.0), col_south if south_on else Color("#D8D0BE"), true)
		M.draw_text(self, f, Vector2(comp_r.position.x, M.text_baseline_y(comp_r.position.y, comp_r.size.y, 12)), "北窗", HORIZONTAL_ALIGNMENT_CENTER, comp_r.size.x, 12, M.COL_SCREEN_DIM)

		var row_x := comp_r.end.x + 12.0
		var row_w := ix + left_w - row_x
		var frows := [
			["西墙·黄", west_on, col_west, Color("#FFF8D8")],
			["东墙·红", east_on, col_east, Color("#FFDAD4")],
			["南墙·绿", south_on, col_south, Color("#D8FFE4")],
		]
		for ri in range(3):
			var rd_f: Array = frows[ri] as Array
			var ry_f := fs_y + 20.0 + float(ri) * 24.0
			var is_lit2 := bool(rd_f[1])
			M.draw_colored_led(self, Vector2(row_x, ry_f + 4.0), is_lit2, rd_f[2] as Color, rd_f[3] as Color)
			M.draw_text(self, f, Vector2(row_x + 14.0, ry_f + 13.0), String(rd_f[0]), HORIZONTAL_ALIGNMENT_LEFT, 86.0, 12, M.COL_INK_DEEP)
			M.draw_text(self, f, Vector2(row_x + row_w - 64.0, ry_f + 13.0), "+500" if is_lit2 else "-", HORIZONTAL_ALIGNMENT_RIGHT, 64.0, 12, M.COL_ACCENT_TEXT if is_lit2 else M.COL_SCREEN_DIM)
		M.draw_badge_pill(self, Rect2(ix, fs_pill_y, left_w, fs_pill_h), "sparkle", "风水 +%d" % fs_tot, Color("#EDF6EE") if fs_tot > 0 else Color("#F3EFE2"), M.COL_METER if fs_tot > 0 else M.COL_RULE, M.COL_ACCENT_TEXT if fs_tot > 0 else M.COL_SCREEN_DIM)

	# Vertical Hairline
	M.draw_hairline(self, mid_x, top_y, upper_h - 6.0, true)

	# Upper Right: 2x3 6-Room Score Cards + Bottom Harmony Bar
	var rgap := 5.0 if not is_large else 10.0
	var rcw := floorf((right_w - rgap) * 0.5)
	var avail_rh := (fs_pill_y - 6.0) - top_y
	var rch := clampf(floorf((avail_rh - rgap * 2.0) / 3.0), 28.0, 54.0)
	for ri in range(ROOM_ORDER.size()):
		var rm := ROOM_ORDER[ri] as Dictionary
		var rid := String(rm["id"])
		var rlbl := String(rm["label"])
		var col := ri % 2
		var row := ri / 2
		var rr := Rect2(right_x + float(col) * (rcw + rgap), top_y + float(row) * (rch + rgap), rcw, rch)
		var is_unl := unlocked_rooms.has(rid)
		var rdat: Dictionary = rooms_map.get(rid, {}) as Dictionary
		M.draw_cozy_card(self, rr, Color("#F3EFE2") if is_unl else Color("#EAE4D3"), M.COL_METER if is_unl else M.COL_RULE, Color("#E4DDD0"), 3.0)
		if rch < 46.0:
			var cy_r := M.text_baseline_y(rr.position.y, rr.size.y, 12)
			M.draw_text(self, f, Vector2(rr.position.x + 8.0, cy_r), rlbl, HORIZONTAL_ALIGNMENT_LEFT, 48.0, 12, M.COL_INK_DEEP if is_unl else M.COL_SCREEN_DIM, is_unl)
			var val_s := ("%s" % IsleWalletScript.format_number(int(rdat.get("score", 0)))) if is_unl else "未扩建"
			M.draw_text(self, f, Vector2(rr.end.x - 68.0, cy_r), val_s, HORIZONTAL_ALIGNMENT_RIGHT, 60.0, 12, M.COL_ACCENT_TEXT if is_unl else M.COL_SCREEN_DIM)
		else:
			if is_unl:
				M.draw_text(self, f, Vector2(rr.position.x + 10.0, rr.position.y + 20.0), rlbl, HORIZONTAL_ALIGNMENT_LEFT, 72.0, 12, M.COL_INK_DEEP, true)
				var val_s2 := "%s 分" % IsleWalletScript.format_number(int(rdat.get("score", 0)))
				M.draw_text(self, f, Vector2(rr.end.x - 90.0, rr.position.y + 20.0), val_s2, HORIZONTAL_ALIGNMENT_RIGHT, 80.0, 12, M.COL_ACCENT_TEXT)
				var sub_r := "摆设 %d · 风水 +%d" % [int(rdat.get("n_floor", 0)) + int(rdat.get("n_wall", 0)), int(rdat.get("feng_shui_pts", 0))]
				M.draw_text(self, f, Vector2(rr.position.x + 10.0, rr.position.y + 39.0), M.fit_text_px(sub_r, rcw - 20.0, 12), HORIZONTAL_ALIGNMENT_LEFT, rcw - 20.0, 12, M.COL_SCREEN_DIM)
			else:
				var cy_r2 := M.text_baseline_y(rr.position.y, rr.size.y, 12)
				M.draw_text(self, f, Vector2(rr.position.x + 10.0, cy_r2), rlbl, HORIZONTAL_ALIGNMENT_LEFT, 72.0, 12, M.COL_SCREEN_DIM, false)
				M.draw_text(self, f, Vector2(rr.end.x - 90.0, cy_r2), "未扩建", HORIZONTAL_ALIGNMENT_RIGHT, 80.0, 12, M.COL_SCREEN_DIM)

	var hbar_txt := ("四件套 +%d · 协调 +%d" % [dn_pts, harm_pts]) if _is_compact else ("四件套 +%d · 协调 +%d · 幸运 +%d" % [dn_pts, harm_pts, int(rep.get("lucky_pts", 0))])
	M.draw_badge_pill(self, Rect2(right_x, fs_pill_y, right_w, fs_pill_h), "sparkle", hbar_txt, Color("#EDF6EE") if dn_pts > 0 else Color("#F3EFE2"), M.COL_METER if dn_pts > 0 else M.COL_RULE, M.COL_ACCENT_TEXT if dn_pts > 0 else M.COL_SCREEN_INK)

	# Horizontal Hairline separating Upper Breakdown & 7-Trophy Milestone Ladder
	M.draw_hairline(self, ix, hl_y, iw)

	# Lower Half: 7-Trophy Milestone Ladder (zero tofu checkmarks — real pixel 'check' icon!)
	var t_y := hl_y + (8.0 if not is_large else 12.0)
	var t_gap := 4.0 if not is_large else 8.0
	var t_w := floorf((iw - 6.0 * t_gap) / 7.0)
	var awarded: Array = home_eval.awarded_tiers if home_eval != null else []
	var found_next := false
	for ti in range(IsleHomeEvalScript.TROPHY_TIERS.size()):
		var td: Dictionary = IsleHomeEvalScript.TROPHY_TIERS[ti]
		var tid := String(td["id"])
		var item_id := String(td["item_id"])
		var is_earned := awarded.has(tid) or (score >= int(td["min_score"]))
		var is_next := (not is_earned) and (not found_next)
		if is_next:
			found_next = true
		var tr := Rect2(ix + float(ti) * (t_w + t_gap), t_y, t_w, trophy_h)
		var tbg := Color("#E8F6EB") if is_earned else (Color("#FFF7E4") if is_next else Color("#F3EFE2"))
		var tbd := M.COL_METER if is_earned else (M.COL_GOLD if is_next else M.COL_RULE)
		M.draw_cozy_card(self, tr, tbg, tbd, Color("#E4DDD0"), 3.0)
		var th_tex: Texture2D = thumb_baker.get_thumb(item_id, "") if (thumb_baker != null and thumb_baker.has_method("get_thumb")) else null
		var isz := 24.0 if not is_large else 34.0
		var iy_t := tr.position.y + (4.0 if not is_large else 6.0)
		if th_tex != null:
			M.draw_pixel_thumb(self, th_tex, Rect2(tr.position.x + 2.0, iy_t, t_w - 4.0, isz), Color.WHITE if is_earned else Color(0.85, 0.82, 0.76, 0.72))
		else:
			var tic := M.get_duotone_icon("trophy", 12 if _is_compact else 24)
			if tic != null:
				var ix_t := roundf(tr.position.x + (t_w - float(tic.get_width())) * 0.5)
				draw_texture(tic, Vector2(ix_t, roundf(iy_t + (isz - float(tic.get_height())) * 0.5)), Color.WHITE if is_earned else Color("#A59E90"))
		if is_earned:
			var ck := M.get_duotone_icon("check", 12)
			if ck != null:
				draw_texture(ck, Vector2(tr.end.x - 13.0, tr.position.y + 2.0))
		if not is_large:
			M.draw_text(self, f, Vector2(tr.position.x + 2.0, tr.end.y - 5.0), M.fit_text_px(String(td["short"]), t_w - 4.0, 12), HORIZONTAL_ALIGNMENT_CENTER, t_w - 4.0, 12, M.COL_ACCENT_TEXT if is_earned else M.COL_SCREEN_DIM)
		else:
			M.draw_text(self, f, Vector2(tr.position.x + 2.0, tr.end.y - 18.0), M.fit_text_px(String(td["label"]), t_w - 4.0, 12), HORIZONTAL_ALIGNMENT_CENTER, t_w - 4.0, 12, M.COL_INK_DEEP if is_earned else M.COL_SCREEN_DIM)
			M.draw_text(self, f, Vector2(tr.position.x + 2.0, tr.end.y - 4.0), M.fit_text_px(String(td["short"]), t_w - 4.0, 12), HORIZONTAL_ALIGNMENT_CENTER, t_w - 4.0, 12, M.COL_ACCENT_TEXT if is_earned else M.COL_SCREEN_DIM)

	# Footer Single Coral CTA
	M.draw_icon_keycap(self, cta_r, "trophy", "模拟评鉴", "coral" if eligible else "locked", eligible and _kstate.is_pressed("cta"), eligible and _kstate.is_hovered("cta"))


func _draw_freshness_dot(cf: Rect2, slot_d: Dictionary) -> void:
	if slot_d.is_empty() or db == null:
		return
	var fi := IsleFoodEcologyScript.get_slot_freshness_info(slot_d, db)
	if not bool(fi.get("perishable", false)):
		return
	var st_s := String(fi.get("state", "fresh"))
	var dot_c := Color("#58A452") if st_s == "fresh" else (Color("#E0A43E") if st_s == "aging" else Color("#D95C50"))
	var dr := Rect2(roundf(cf.end.x - 9.0), roundf(cf.position.y + 2.0), 7.0, 7.0)
	M._draw_round_box(self, dr, dot_c, M.COL_LINE, 1, 2)
