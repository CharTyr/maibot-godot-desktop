extends Control
class_name IsleAirportModal
## Cozy Rounded Millennium Water Terminal Boarding Modal (水上航站 · 每日三航线).
## 3-Tier responsive (Desktop 660x414+, Wide-Short 640x360, Compact 540x360), <= 2 Layers,
## crisp 12px integer typography, tactile KeycapState, biome-neutral for Island & Lake District.
## Displays the 3 daily charted expedition routes inside the existing modal (0 new modals!).

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const MBtn = preload("res://scripts/isle/ui/isle_millennium_button.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")
const IsleMysteryTourScript = preload("res://scripts/isle/facilities/isle_mystery_tour.gd")
const IsleVillagersScript = preload("res://scripts/isle/social/isle_villagers.gd")
const IsleHarborExcursionScript = preload("res://scripts/isle/facilities/isle_harbor_excursion.gd")

signal depart_tour_requested()
signal depart_route_requested(route: Dictionary)
signal depart_harbor_requested()
signal redeem_ticket_requested()
signal return_home_requested()
signal closed()

var pockets: IslePocketsScript
var wallet: Variant = null
var mystery_tour: IsleMysteryTourScript
var villagers: IsleVillagersScript
var nook_stop: Variant = null
var home_ref: Variant = null
var harbor_excursion: Variant = null
var tile_map: Variant = null
var clock: Variant = null
var world_seed: int = 20260501

var is_open: bool = false
var selected_route_idx: int = 0
var harbor_selected: bool = false
var _daily_routes: Array[Dictionary] = []
var _routes_cache_key: String = ""

var _tier: int = M.TIER_DESKTOP
var _is_compact: bool = false
var _kstate: M.KeycapState = M.KeycapState.new()
var _layout_dirty: bool = true
var _layout_vp_size: Vector2 = Vector2(-1.0, -1.0)

var _panel_rect: Rect2 = Rect2()
var _close_rect: Rect2 = Rect2()
var _lcd_rect: Rect2 = Rect2()
var _cta_rect: Rect2 = Rect2()
var _harbor_rect: Rect2 = Rect2()
var _harbor_btn_rect: Rect2 = Rect2()
var _route_rects: Array[Rect2] = []
var home_visit: Variant
var _visits := HBoxContainer.new()
var _invite := LineEdit.new()
var _desc_rect: Rect2 = Rect2()
var _foot_pill_rect: Rect2 = Rect2()
var _hover_info_id: String = ""
var _hover_hint_entries: Dictionary = {}


func _ready() -> void:
	_visits.visible = false
	add_child(_visits)
	var open := MBtn.new("home", "", "normal", Vector2(90, 24), false, "开门迎客")
	open.pressed.connect(_travel.bind(true))
	open.mouse_entered.connect(_clear_info_hover)
	_visits.add_child(open)
	_invite.placeholder_text = "输入家园暗号"
	M.style_compact_input(_invite)
	_invite.max_length = 8
	_invite.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_invite.mouse_entered.connect(_clear_info_hover)
	_visits.add_child(_invite)
	var visit := MBtn.new("plane", "", "normal", Vector2(112, 24), false, "前往他人家园")
	visit.pressed.connect(_travel.bind(false))
	visit.mouse_entered.connect(_clear_info_hover)
	_visits.add_child(visit)
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	set_process(false)
	if not resized.is_connected(_on_resized):
		resized.connect(_on_resized)


func _travel(host: bool) -> void:
	if not is_open or home_visit == null or not is_harbor_unlocked():
		return
	var result: Dictionary = home_visit.start(host,_invite.text,true)
	if not result.ok:
		home_visit.toast("请检查家园暗号、通行证和网络连接")


func _on_resized() -> void:
	if is_open:
		_layout_dirty = true
		_compute_layout()
		queue_redraw()


func setup(
	p_pockets: IslePocketsScript,
	p_tour: IsleMysteryTourScript,
	p_vil: IsleVillagersScript,
	p_tile_map: Variant = null,
	p_clock: Variant = null,
	p_world_seed: int = 0
) -> void:
	pockets = p_pockets
	mystery_tour = p_tour
	villagers = p_vil
	if p_tile_map != null:
		tile_map = p_tile_map
	if p_clock != null:
		clock = p_clock
	if p_world_seed != 0:
		world_seed = p_world_seed
	_routes_cache_key = ""


func set_harbor_context(p_nook_stop: Variant, p_harbor_excursion: Variant = null, p_home: Variant = null, p_wallet: Variant = null) -> void:
	nook_stop = p_nook_stop
	harbor_excursion = p_harbor_excursion
	if p_home != null:
		home_ref = p_home
	if p_wallet != null:
		wallet = p_wallet
	if is_open:
		_layout_dirty = true
		_compute_layout()
		queue_redraw()


func _ticket_cost_miles() -> int:
	return 1200


func _can_redeem_ticket() -> bool:
	if wallet == null or pockets == null:
		return false
	return int(wallet.get("miles")) >= _ticket_cost_miles() and pockets.can_add("nook_miles_ticket", 1)


func is_harbor_unlocked() -> bool:
	return IsleHarborExcursionScript.is_harbor_pass_unlocked(nook_stop, pockets, home_ref)


func _is_on_harbor() -> bool:
	return harbor_excursion != null and bool(harbor_excursion.get("is_active"))


func _is_away_excursion() -> bool:
	return (mystery_tour != null and mystery_tour.is_active) or _is_on_harbor()


func select_harbor_route() -> void:
	harbor_selected = true
	queue_redraw()


func activate_harbor_departure() -> bool:
	if _is_away_excursion() or not is_harbor_unlocked():
		return false
	_launch_harbor()
	return true


func set_expedition_context(p_tile_map: Variant, p_clock: Variant = null, p_world_seed: int = 0) -> void:
	if p_tile_map != null:
		tile_map = p_tile_map
	if p_clock != null:
		clock = p_clock
	if p_world_seed != 0:
		world_seed = p_world_seed
	_routes_cache_key = ""
	if is_open:
		_refresh_daily_routes()
		_layout_dirty = true
		_compute_layout()
		queue_redraw()


func _resolve_home_is_lake() -> bool:
	var tm_lake: bool = (tile_map != null and tile_map.has_method("is_lake") and bool(tile_map.call("is_lake")))
	var cab_lake: bool = (villagers != null and villagers.cabin != null and bool(villagers.cabin.is_lake))
	return tm_lake or cab_lake


func _resolve_day_key() -> int:
	if clock != null and clock.has_method("get_current_day_key"):
		return int(clock.call("get_current_day_key"))
	if mystery_tour != null and mystery_tour.last_tour_day >= 0:
		return mystery_tour.last_tour_day
	var dt: Dictionary = Time.get_date_dict_from_system()
	return int(dt.get("year", 2026)) * 10000 + int(dt.get("month", 1)) * 100 + int(dt.get("day", 1))


func _resolve_world_seed() -> int:
	if world_seed != 0:
		return world_seed
	if tile_map != null and tile_map is Object:
		var lid_v: Variant = (tile_map as Object).get("layout_id")
		if lid_v is int or lid_v is float:
			return 20260501 + int(lid_v) * 97
	return 20260501


func _refresh_daily_routes() -> void:
	var dk: int = _resolve_day_key()
	var ws: int = _resolve_world_seed()
	var is_lake: bool = _resolve_home_is_lake()
	var key: String = "%d|%d|%d" % [dk, ws, 1 if is_lake else 0]
	if key == _routes_cache_key and _daily_routes.size() == 3:
		return
	_routes_cache_key = key
	_daily_routes = IsleMysteryTourScript.build_daily_charted_routes(dk, ws, is_lake)
	selected_route_idx = clampi(selected_route_idx, 0, maxi(0, _daily_routes.size() - 1))


func get_daily_routes() -> Array[Dictionary]:
	_refresh_daily_routes()
	var out: Array[Dictionary] = []
	for rt in _daily_routes:
		out.append(rt.duplicate(true))
	return out


func get_selected_route() -> Dictionary:
	_refresh_daily_routes()
	if _daily_routes.is_empty():
		return {}
	return _daily_routes[clampi(selected_route_idx, 0, _daily_routes.size() - 1)].duplicate(true)


func select_route(index: int) -> Dictionary:
	_refresh_daily_routes()
	if _daily_routes.is_empty():
		return {}
	harbor_selected = false
	selected_route_idx = clampi(index, 0, _daily_routes.size() - 1)
	queue_redraw()
	return get_selected_route()


func open_modal() -> void:
	_invite.clear()
	is_open = true
	visible = true
	harbor_selected = false
	_refresh_daily_routes()
	_kstate.reset(self)
	_layout_dirty = true
	_compute_layout()
	ValleyPocketUiTheme.play_sfx("open", self)
	IsleMotionScript.animate_modal_open(self)
	queue_redraw()


func close_modal() -> void:
	if not is_open:
		return
	is_open = false
	_hover_info_id = ""
	_hover_hint_entries.clear()
	_kstate.reset(self)
	IsleMotionScript.animate_modal_close(self, func() -> void:
		closed.emit()
	)


func _clear_info_hover() -> void:
	if not _hover_info_id.is_empty():
		_hover_info_id = ""
		queue_redraw()


static func _pick_fit(candidates: Array[String], max_px: float) -> String:
	for c in candidates:
		if c.is_empty() or M.measure_text_px(c, 12) <= max_px:
			return c
	return candidates[candidates.size() - 1] if not candidates.is_empty() else ""


func _fit_hint_label(raw: String) -> String:
	var max_w := maxf(60.0, size.x - 26.0)
	if M.measure_text_px(raw, 12) <= max_w:
		return raw
	var trimmed := raw.trim_suffix("。")
	if M.measure_text_px(trimmed, 12) <= max_w:
		return trimmed
	return M.fit_text_px(trimmed, max_w, 12)


func _desc_candidates_for_route(route: Dictionary, is_harbor: bool, harbor_ok: bool) -> Array[String]:
	if is_harbor:
		if harbor_ok:
			return [
				"两面松林溪潭与两面潮汐海岸，永久通行证免券往返。",
				"松林溪潭与潮汐海岸，通行证免券往返。",
			]
		return [
			"需在印记目录兑换海港航线通行证（1,500 印记）。",
			"印记目录兑换海港通行证（1,500 印记）。",
		]
	var full_d := String(route.get("desc_zh", "选择航线并消耗 1 张远行券启程。"))
	var kind := String(route.get("route_kind", ""))
	if kind == "opposite_biome":
		if bool(route.get("is_lake", false)):
			return [
				full_d,
				"群松环抱的淡水高山湖洲，可寻菌菇野莓与湖区鱼虫。",
				"淡水高山湖洲，可寻菌菇野莓与湖区鱼虫。",
			]
		return [
			full_d,
			"碧海珊瑚礁浅滩，码头免费借潜水服，可下海寻贝。",
			"珊瑚礁浅滩，免费借潜水服下海寻贝。",
		]
	if kind == "uncharted":
		return [
			full_d,
			"驶向未测绘秘境，可能邂逅姊妹果林、金矿或星夜洲。",
			"未测绘秘境，随机邂逅果林、金矿或星夜洲。",
		]
	var biome_lbl := String(route.get("biome_label_zh", "秘境"))
	var phen_lbl := String(route.get("phenomenon_label_zh", "特殊天象"))
	return [full_d, "%s · %s，探索收获更丰富。" % [biome_lbl, phen_lbl]]


func _update_info_hover(event: InputEvent) -> void:
	var next_id := ""
	var is_touch_emu := (event.device == InputEvent.DEVICE_ID_EMULATION)
	var pos := Vector2(-1.0, -1.0)
	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if not (is_touch_emu and (mm.button_mask & MOUSE_BUTTON_MASK_LEFT) == 0):
			pos = mm.position
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		if not is_touch_emu:
			pos = mb.position
	else:
		return
	if pos.x >= 0.0 and not _is_away_excursion():
		if not _visits.visible and _desc_rect.has_area() and _desc_rect.has_point(pos):
			next_id = "desc_bar"
		elif _foot_pill_rect.has_area() and _foot_pill_rect.has_point(pos):
			next_id = "foot_pill"
	if next_id != _hover_info_id:
		_hover_info_id = next_id
		queue_redraw()


func get_panel_rect() -> Rect2:
	_compute_layout()
	return _panel_rect


func _collect_hit_rects() -> Dictionary:
	var hits: Dictionary = {
		"close": _close_rect,
		"cta": _cta_rect,
	}
	if not _is_away_excursion():
		if _harbor_rect.has_area():
			hits["harbor_card"] = _harbor_rect
		if _harbor_btn_rect.has_area():
			hits["harbor_go"] = _harbor_btn_rect
		for i in range(_route_rects.size()):
			hits["route_%d" % i] = _route_rects[i]
	return hits


func _compute_layout() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	_tier = M.ui_tier(vs)
	_is_compact = (_tier == M.TIER_TINY)
	var is_large: bool = (_tier == M.TIER_DESKTOP and vs.x >= 860.0 and vs.y >= 520.0)
	var pw := minf(vs.x - 16.0, 516.0 if _is_compact else (584.0 if _tier == M.TIER_WIDE_SHORT else (680.0 if is_large else 618.0)))
	var ph := minf(vs.y - 16.0, 344.0 if _is_compact else (350.0 if _tier == M.TIER_WIDE_SHORT else (448.0 if is_large else 402.0)))
	var px := roundf((vs.x - pw) * 0.5)
	var py := roundf((vs.y - ph) * 0.5)
	_panel_rect = Rect2(px, py, pw, ph)

	var pad := 10.0 if _is_compact else (14.0 if not is_large else 16.0)
	var mod_hdr_h := 36.0 if not is_large else M.SP_48
	var cw := 26.0 if not is_large else 32.0
	var ch := 24.0 if not is_large else 30.0
	_close_rect = Rect2(px + pw - pad - cw, roundf(py + (mod_hdr_h - ch) * 0.5), cw, ch)

	var groove_clear := 6.0 if _tier != M.TIER_DESKTOP else 8.0
	var top_y := py + mod_hdr_h + 2.0 + groove_clear
	var foot_h := 28.0 if not is_large else 34.0
	var foot_y := py + ph - pad - foot_h
	_lcd_rect = Rect2(px + pad, top_y, pw - pad * 2.0, foot_y - top_y - (8.0 if not is_large else 12.0))
	var cta_w := 136.0 if _is_compact else (154.0 if not is_large else 176.0)
	_cta_rect = Rect2(px + pw - pad - cta_w, foot_y, cta_w, foot_h)

	# Compute Harbor Route Banner + 3 side-by-side daily route cards + bottom summary strip inside LCD
	var pad_x := 10.0 if _is_compact else (12.0 if not is_large else 16.0)
	var top_in := 8.0 if not is_large else 10.0
	var gap_y := 6.0 if not is_large else 8.0
	var harbor_h := 36.0 if _is_compact else (38.0 if not is_large else 44.0)
	var desc_h := 24.0 if _is_compact else (26.0 if not is_large else 30.0)
	var rw := _lcd_rect.size.x - pad_x * 2.0
	var px0 := _lcd_rect.position.x + pad_x
	var harbor_y := _lcd_rect.position.y + top_in
	_harbor_rect = Rect2(roundf(px0), roundf(harbor_y), roundf(rw), roundf(harbor_h))
	var hb_w := 92.0 if _is_compact else (104.0 if not is_large else 112.0)
	var hb_h := harbor_h - 10.0
	_harbor_btn_rect = Rect2(roundf(_harbor_rect.end.x - 6.0 - hb_w), roundf(_harbor_rect.position.y + 5.0), roundf(hb_w), roundf(hb_h))

	var cards_y := _harbor_rect.end.y + gap_y
	var desc_y := _lcd_rect.end.y - top_in - desc_h
	var card_h := desc_y - gap_y - cards_y
	var card_gap := 7.0 if _is_compact else 10.0
	var card_w := floorf((rw - card_gap * 2.0) / 3.0)
	_route_rects.clear()
	for i in range(3):
		var cx := px0 + float(i) * (card_w + card_gap)
		var w_i := (px0 + rw - cx) if i == 2 else card_w
		_route_rects.append(Rect2(roundf(cx), roundf(cards_y), roundf(w_i), roundf(card_h)))
	_desc_rect = Rect2(roundf(px0), roundf(desc_y), roundf(rw), roundf(desc_h))
	_foot_pill_rect = Rect2(_lcd_rect.position.x, _cta_rect.position.y, _cta_rect.position.x - _lcd_rect.position.x - 10.0, _cta_rect.size.y)
	_visits.visible = home_visit != null and is_harbor_unlocked() and not _is_away_excursion() and home_visit.mode == ""
	_visits.position = _desc_rect.position
	_visits.size = _desc_rect.size

	_layout_dirty = false
	_layout_vp_size = vs


func _launch_harbor() -> void:
	ValleyPocketUiTheme.play_sfx("confirm", self)
	close_modal()
	depart_harbor_requested.emit()


func _launch_selected_route() -> void:
	if harbor_selected:
		if is_harbor_unlocked():
			_launch_harbor()
		else:
			ValleyPocketUiTheme.play_sfx("deny", self)
		return
	var chosen: Dictionary = get_selected_route()
	if mystery_tour != null:
		mystery_tour.pending_charted_route = chosen.duplicate(true)
	ValleyPocketUiTheme.play_sfx("confirm", self)
	close_modal()
	if depart_route_requested.get_connections().size() > 0:
		depart_route_requested.emit(chosen)
	else:
		depart_tour_requested.emit()


func _gui_input(event: InputEvent) -> void:
	if _invite.has_focus() and event is InputEventKey:
		return
	if not is_open:
		return
	_kstate.update(self, event, _collect_hit_rects())
	_update_info_hover(event)
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		var kc := (event as InputEventKey).keycode
		if kc == KEY_ESCAPE:
			ValleyPocketUiTheme.play_sfx("close", self)
			close_modal()
			accept_event()
			return
		var away_k: bool = _is_away_excursion()
		if not away_k:
			if kc == KEY_UP:
				harbor_selected = true
				ValleyPocketUiTheme.play_sfx("tab", self)
				queue_redraw()
				accept_event()
				return
			if kc == KEY_DOWN and harbor_selected:
				harbor_selected = false
				ValleyPocketUiTheme.play_sfx("tab", self)
				queue_redraw()
				accept_event()
				return
			if kc == KEY_LEFT:
				harbor_selected = false
				selected_route_idx = posmod(selected_route_idx - 1, 3)
				ValleyPocketUiTheme.play_sfx("tab", self)
				queue_redraw()
				accept_event()
				return
			if kc == KEY_RIGHT:
				harbor_selected = false
				selected_route_idx = posmod(selected_route_idx + 1, 3)
				ValleyPocketUiTheme.play_sfx("tab", self)
				queue_redraw()
				accept_event()
				return
		if kc == KEY_ENTER or kc == KEY_KP_ENTER:
			if away_k:
				ValleyPocketUiTheme.play_sfx("confirm", self)
				close_modal()
				return_home_requested.emit()
			elif harbor_selected:
				if is_harbor_unlocked():
					_launch_harbor()
				else:
					ValleyPocketUiTheme.play_sfx("deny", self)
			elif pockets != null and pockets.count_item("nook_miles_ticket") >= 1:
				_launch_selected_route()
			elif _can_redeem_ticket():
				redeem_ticket_requested.emit()
				queue_redraw()
			else:
				ValleyPocketUiTheme.play_sfx("deny", self)
			accept_event()
			return
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			ValleyPocketUiTheme.play_sfx("close", self)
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
		var away: bool = _is_away_excursion()
		if not away:
			if _harbor_btn_rect.has_point(mp):
				if is_harbor_unlocked():
					_launch_harbor()
				else:
					harbor_selected = true
					ValleyPocketUiTheme.play_sfx("deny", self)
					queue_redraw()
				accept_event()
				return
			if _harbor_rect.has_point(mp):
				if not harbor_selected:
					harbor_selected = true
					ValleyPocketUiTheme.play_sfx("tab", self)
					queue_redraw()
				elif is_harbor_unlocked():
					_launch_harbor()
				else:
					ValleyPocketUiTheme.play_sfx("deny", self)
				accept_event()
				return
			for i in range(_route_rects.size()):
				if _route_rects[i].has_point(mp):
					if harbor_selected or selected_route_idx != i:
						harbor_selected = false
						selected_route_idx = i
						ValleyPocketUiTheme.play_sfx("tab", self)
						queue_redraw()
					else:
						ValleyPocketUiTheme.play_sfx("hover", self)
					accept_event()
					return
		if _cta_rect.has_point(mp):
			if away:
				ValleyPocketUiTheme.play_sfx("confirm", self)
				close_modal()
				return_home_requested.emit()
			elif harbor_selected:
				if is_harbor_unlocked():
					_launch_harbor()
				else:
					ValleyPocketUiTheme.play_sfx("deny", self)
			elif pockets != null and pockets.count_item("nook_miles_ticket") >= 1:
				_launch_selected_route()
			elif _can_redeem_ticket():
				redeem_ticket_requested.emit()
				queue_redraw()
			else:
				ValleyPocketUiTheme.play_sfx("deny", self)
			accept_event()


func _draw_route_card(r: Rect2, route: Dictionary, _idx: int, selected: bool, hovered: bool, f: Font, bf: Font, is_large: bool) -> void:
	var route_kind: String = String(route.get("route_kind", "uncharted"))
	var bg_col: Color = Color("#FFF9EB") if selected else (Color("#FBF7EC") if hovered else Color("#F5F0E2"))
	var bd_col: Color = M.COL_HOT if selected else (Color("#9A8B74") if hovered else M.COL_RULE)
	var sh_col: Color = Color("#E7C6B6") if selected else Color("#DDD5C4")
	M.draw_cozy_card(self, r, bg_col, bd_col, sh_col, 4.0)
	if selected:
		M._draw_round_box(self, r.grow(-1.0), Color(0, 0, 0, 0), M.COL_HOT, 1, 8)

	var pad := 7.0 if _is_compact else (8.0 if not is_large else 10.0)
	var inner_w := r.size.x - pad * 2.0
	var x0 := r.position.x + pad
	var y_cur := r.position.y + pad

	# Row 1: Route icon + Slot Kind Tag + Selected check mark
	var ic_name: String = String(route.get("icon", "plane"))
	var ic := M.get_duotone_icon(ic_name, 12, false)
	if ic != null:
		draw_texture(ic, Vector2(x0, roundf(y_cur + 2.0)))
	var slot_lbl: String = String(route.get("slot_label_zh", "今日航线"))
	var tag_max_w := inner_w - (30.0 if selected else 18.0)
	M.draw_text(self, f, Vector2(x0 + 16.0, M.text_baseline_y(y_cur, 16.0, 12)), M.fit_text_px(slot_lbl, tag_max_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, M.COL_HOT if selected else M.COL_SCREEN_DIM)
	if selected:
		var chk_ic := M.get_duotone_icon("check", 12, false)
		if chk_ic != null:
			draw_texture(chk_ic, Vector2(r.end.x - pad - 12.0, roundf(y_cur + 2.0)))

	# Row 2: Destination Title (Bold 12px)
	y_cur += 20.0 if _is_compact else 22.0
	var title_s: String = String(route.get("title_zh", "未知秘境"))
	M.draw_text(self, bf, Vector2(x0, M.text_baseline_y(y_cur, 18.0, 12)), M.fit_text_px(title_s, inner_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, M.COL_INK_DEEP, true)

	# Keep the destination and route selectable above the invite row on short screens.
	if r.size.y < 72.0:
		var biome_c: String = String(route.get("biome_label_zh", "随机地貌"))
		var phen_c: String = String(route.get("phenomenon_label_zh", "晴朗常规"))
		_hover_hint_entries["route_%d" % _idx] = {
			"rect": r,
			"text": _fit_hint_label("%s · %s · %s（1 张远行券）" % [title_s, biome_c, phen_c]),
		}
		return
	# Row 3 & 4: Biome & Phenomenon Preview Chips
	var chip_h := 18.0 if _is_compact else 20.0
	var chip_gap := 4.0 if _is_compact else 6.0
	y_cur += 22.0 if _is_compact else 24.0
	var biome_lbl: String = String(route.get("biome_label_zh", "随机地貌"))
	var is_lake_r: bool = bool(route.get("is_lake", false))
	var biome_bg := Color("#E5F3EA") if is_lake_r else (Color("#E7F3FA") if route_kind != "uncharted" else Color("#EFECE2"))
	var biome_bd := Color("#8CC3A0") if is_lake_r else (Color("#8FBDD8") if route_kind != "uncharted" else Color("#C8BFA8"))
	var biome_ic := "leaf" if is_lake_r else ("snorkel" if route_kind != "uncharted" else "map")
	M.draw_badge_pill(self, Rect2(x0, y_cur, inner_w, chip_h), biome_ic, biome_lbl, biome_bg, biome_bd, M.COL_INK_DEEP, false)

	y_cur += chip_h + chip_gap
	if y_cur + chip_h > r.end.y - 4.0:
		return
	var phen_lbl: String = String(route.get("phenomenon_label_zh", "晴朗常规"))
	var phen_id: String = String(route.get("phenomenon", "none"))
	var phen_bg := Color("#FFF3D8") if phen_id != "none" else (Color("#EDF6EE") if bool(route.get("has_snorkel_rack", false)) else Color("#F3EFE2"))
	var phen_bd := Color("#DFB868") if phen_id != "none" else (Color("#9ACBA8") if bool(route.get("has_snorkel_rack", false)) else Color("#CFC6B2"))
	var phen_ic := ic_name if phen_id != "none" else ("sparkle" if route_kind == "opposite_biome" else "question")
	M.draw_badge_pill(self, Rect2(x0, y_cur, inner_w, chip_h), phen_ic, phen_lbl, phen_bg, phen_bd, M.COL_INK_DEEP, false)


func _draw() -> void:
	if not is_open:
		return
	if _layout_dirty or _layout_vp_size != size:
		_compute_layout()
	_refresh_daily_routes()
	var f := M.get_body_font()
	var bf := M.get_bold_font()
	if f == null:
		return
	if bf == null:
		bf = f
	var is_large: bool = (_tier == M.TIER_DESKTOP and size.x >= 860.0 and size.y >= 520.0)
	var pr := _panel_rect
	var close_r := _close_rect
	var lcd_r := _lcd_rect
	var cta_r := _cta_rect
	_hover_hint_entries.clear()

	draw_rect(Rect2(Vector2.ZERO, size), M.COL_BACKDROP, true)
	M.draw_chassis(self, pr, true, M.COL_PANEL)
	var on_tour: bool = (mystery_tour != null and mystery_tour.is_active)
	var on_harbor: bool = _is_on_harbor()
	var is_lake: bool = _resolve_home_is_lake()
	var t_cnt: int = pockets.count_item("nook_miles_ticket") if pockets != null else 0
	var harbor_ok: bool = is_harbor_unlocked()
	var is_manager_only: bool = (villagers != null and villagers.manager_only)
	var has_plot: bool = (not is_manager_only) and villagers != null and villagers.has_empty_plot()

	var hdr_right_x := close_r.position.x - 10.0
	if not on_harbor and not on_tour:
		var tix_lbl := "远行券 %d 张" % t_cnt
		var tix_w := maxf(104.0 if _is_compact else 112.0, M.measure_text_px(tix_lbl, 12) + 42.0)
		var pill_h := close_r.size.y - 2.0
		var pill_y := close_r.position.y + 1.0
		var tix_r := Rect2(roundf(close_r.position.x - 8.0 - tix_w), pill_y, tix_w, pill_h)
		M.draw_badge_pill(
			self,
			tix_r,
			"ticket",
			tix_lbl,
			M.STATUS_OK_BG if t_cnt > 0 else M.STATUS_WARN_BG,
			M.STATUS_OK_BORDER if t_cnt > 0 else M.STATUS_WARN_BORDER,
			M.STATUS_OK_FG if t_cnt > 0 else M.STATUS_WARN_FG
		)
		hdr_right_x = tix_r.position.x - 8.0
		if has_plot and not _is_compact:
			var plot_w := 88.0
			var plot_r := Rect2(roundf(tix_r.position.x - 6.0 - plot_w), pill_y, plot_w, pill_h)
			M.draw_badge_pill(self, plot_r, "home", "有空宅地", Color("#F7F2E2"), M.COL_RULE, M.COL_ACCENT_TEXT)
			hdr_right_x = plot_r.position.x - 8.0

	M.draw_module_header(self, pr, "公共海港" if on_harbor else ("水上航站" if not is_lake else "湖畔航站"), f, not is_large, hdr_right_x, true, is_large)
	M.draw_icon_keycap(self, close_r, "close", "", "normal", _kstate.is_pressed("close"), _kstate.is_hovered("close"))

	M.draw_lcd_screen(self, lcd_r, false, true)
	var pad_x := 10.0 if _is_compact else (12.0 if not is_large else 16.0)
	var px0 := lcd_r.position.x + pad_x
	var rw := lcd_r.size.x - pad_x * 2.0

	if on_harbor:
		var med_sz_h := 42.0 if not is_large else 48.0
		var stack_h_h := med_sz_h + 10.0 + 18.0 + 6.0 + 16.0
		var sy0_h := roundf(lcd_r.position.y + (lcd_r.size.y - stack_h_h) * 0.5)
		var med_r_h := Rect2(roundf(lcd_r.position.x + (lcd_r.size.x - med_sz_h) * 0.5), sy0_h, med_sz_h, med_sz_h)
		M.draw_cozy_card(self, med_r_h, Color("#EAF4FA"), Color("#8FBDD8"), Color("#C5DFEE"), 4.0)
		var ic_h := M.get_duotone_icon("passport", 24, false)
		if ic_h != null:
			draw_texture(ic_h, Vector2(roundf(med_r_h.position.x + (med_sz_h - 24.0) * 0.5), roundf(med_r_h.position.y + (med_sz_h - 24.0) * 0.5)))
		M.draw_text(self, bf, Vector2(px0, M.text_baseline_y(med_r_h.end.y + 10.0, 18.0, 12)), "海港 · 公共海湾", HORIZONTAL_ALIGNMENT_CENTER, rw, 12, M.COL_INK_DEEP, true)
		M.draw_text(self, f, Vector2(px0, M.text_baseline_y(med_r_h.end.y + 32.0, 16.0, 12)), "通行证免费往返", HORIZONTAL_ALIGNMENT_CENTER, rw, 12, M.COL_SCREEN_DIM)
		M.draw_icon_keycap(self, cta_r, "home", "返航回家", "coral", _kstate.is_pressed("cta"), _kstate.is_hovered("cta"))
	elif on_tour:
		var iname: String = String(mystery_tour.tour_info.get("name", "素材秘境"))
		var crate_n: int = mystery_tour.get_tour_crate_count() if mystery_tour != null else 0
		var med_sz := 42.0 if not is_large else 48.0
		var stack_h := med_sz + 10.0 + 18.0 + 6.0 + 16.0 + (28.0 if crate_n > 0 else 0.0)
		var sy0 := roundf(lcd_r.position.y + (lcd_r.size.y - stack_h) * 0.5)
		var med_r := Rect2(roundf(lcd_r.position.x + (lcd_r.size.x - med_sz) * 0.5), sy0, med_sz, med_sz)
		M.draw_cozy_card(self, med_r, Color("#EAF4FA"), Color("#94BFD8"), Color("#C5DFEE"), 4.0)
		var ic_p := M.get_duotone_icon("plane", 24, false)
		if ic_p != null:
			draw_texture(ic_p, Vector2(roundf(med_r.position.x + (med_sz - 24.0) * 0.5), roundf(med_r.position.y + (med_sz - 24.0) * 0.5)))
		M.draw_text(self, bf, Vector2(px0, M.text_baseline_y(med_r.end.y + 10.0, 18.0, 12)), iname, HORIZONTAL_ALIGNMENT_CENTER, rw, 12, M.COL_INK_DEEP, true)
		M.draw_text(self, f, Vector2(px0, M.text_baseline_y(med_r.end.y + 32.0, 16.0, 12)), "随时可乘渡船返回家园" if is_lake else "随时可搭乘水上飞机返回家园", HORIZONTAL_ALIGNMENT_CENTER, rw, 12, M.COL_SCREEN_DIM)
		if crate_n > 0:
			var crate_w := minf(rw, 260.0)
			var crate_r := Rect2(roundf(lcd_r.position.x + (lcd_r.size.x - crate_w) * 0.5), med_r.end.y + 54.0, crate_w, 22.0)
			M.draw_badge_pill(self, crate_r, "package", "营地箱 %d/12 格 · 返航自动入仓" % crate_n, Color("#EDF6EE"), Color("#9ACBA8"), M.COL_ACCENT_TEXT)
		M.draw_icon_keycap(self, cta_r, "home", "返航", "coral", _kstate.is_pressed("cta"), _kstate.is_hovered("cta"))
	else:
		# Public Harbor Route Card (permanent free pass when unlocked, clear lock hint when locked)
		var hb_hov := _kstate.is_hovered("harbor_card") or _kstate.is_hovered("harbor_go")
		var hb_bg := Color("#FFF9EB") if harbor_selected else (Color("#EDF6FA") if (harbor_ok and hb_hov) else (Color("#F2F7F9") if harbor_ok else Color("#F3EFE4")))
		var hb_bd := M.COL_HOT if harbor_selected else (Color("#7AA8C4") if harbor_ok else Color("#C9BFA9"))
		var hb_sh := Color("#E7C6B6") if harbor_selected else (Color("#C5DCE8") if harbor_ok else Color("#DDD5C4"))
		M.draw_cozy_card(self, _harbor_rect, hb_bg, hb_bd, hb_sh, 3.0)
		if harbor_selected:
			M._draw_round_box(self, _harbor_rect.grow(-1.0), Color(0, 0, 0, 0), M.COL_HOT, 1, 7)
		var hb_ic := M.get_duotone_icon("passport", 12, not harbor_ok)
		var hx0 := _harbor_rect.position.x + 10.0
		if hb_ic != null:
			draw_texture(hb_ic, Vector2(hx0, roundf(_harbor_rect.position.y + (_harbor_rect.size.y - 12.0) * 0.5)))
		var hb_title := "前往海港" if harbor_ok else "公共海港"
		M.draw_text(self, bf, Vector2(hx0 + 18.0, M.text_baseline_y(_harbor_rect.position.y, _harbor_rect.size.y, 12)), hb_title, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, M.COL_INK_DEEP if harbor_ok else M.COL_SCREEN_DIM, true)
		var hb_title_w := M.measure_text_px(hb_title, 12) + 26.0
		var hb_note_x := hx0 + hb_title_w
		var hb_note_w := maxf(40.0, _harbor_btn_rect.position.x - hb_note_x - 8.0)
		var hb_note_full := "免费往返 · 双生态海湾" if harbor_ok else "需在印记目录兑换海港航线通行证"
		var hb_note_cands: Array[String] = [hb_note_full, "双生态海湾", "免费往返"]
		if not harbor_ok:
			hb_note_cands = [hb_note_full, "需在印记目录兑换通行证", "印记目录兑换通行证"]
		var hb_note := _pick_fit(hb_note_cands, hb_note_w)
		var hb_note_fit := M.fit_text_px(hb_note, hb_note_w, 12)
		M.draw_text(self, f, Vector2(hb_note_x, M.text_baseline_y(_harbor_rect.position.y, _harbor_rect.size.y, 12)), hb_note_fit, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, M.COL_ACCENT_TEXT if harbor_ok else M.COL_SCREEN_DIM)
		if hb_note_fit != hb_note_full:
			var hb_hint := ("%s：%s" % [hb_title, hb_note_full]) if harbor_ok else "公共海港：需在印记目录兑换海港航线通行证（1,500 印记）"
			_hover_hint_entries["harbor_card"] = {"rect": _harbor_rect, "text": _fit_hint_label(hb_hint)}
			_hover_hint_entries["harbor_go"] = {"rect": _harbor_btn_rect, "text": _fit_hint_label(hb_hint)}
		M.draw_icon_keycap(
			self,
			_harbor_btn_rect,
			"plane" if harbor_ok else "lock",
			"前往海港" if harbor_ok else "未解锁",
			"mint" if harbor_ok else "locked",
			_kstate.is_pressed("harbor_go"),
			_kstate.is_hovered("harbor_go")
		)

		# 3 Daily Charted Route Cards
		for i in range(mini(_route_rects.size(), _daily_routes.size())):
			var is_sel: bool = (not harbor_selected) and (i == selected_route_idx)
			var is_hov: bool = _kstate.is_hovered("route_%d" % i)
			_draw_route_card(_route_rects[i], _daily_routes[i], i, is_sel, is_hov, f, bf, is_large)

		# Selected Route Description Strip
		var sel_route: Dictionary = get_selected_route()
		var desc_cands := _desc_candidates_for_route(sel_route, harbor_selected, harbor_ok)
		var desc_full := desc_cands[0]
		var desc_avail := maxf(40.0, _desc_rect.size.x - 40.0)
		var sel_desc := _pick_fit(desc_cands, desc_avail)
		if not _visits.visible:
			var desc_hov := (_hover_info_id == "desc_bar" and sel_desc != desc_full)
			M.draw_badge_pill(self, _desc_rect, "passport" if harbor_selected else "package", sel_desc, Color("#F4EFE0"), Color("#9A8B74") if desc_hov else M.COL_RULE, M.COL_SCREEN_INK, false)
			if sel_desc != desc_full or M.measure_text_px(sel_desc, 12) > desc_avail:
				_hover_hint_entries["desc_bar"] = {"rect": _desc_rect, "text": _fit_hint_label(desc_full)}

		# Footer: Ticket / Pass Info + Single Accent Launch CTA
		var foot_pill := _foot_pill_rect
		var foot_avail := maxf(40.0, foot_pill.size.x - 40.0)
		if harbor_selected:
			if not harbor_ok:
				var hb_foot_full := "需在印记目录兑换海港航线通行证"
				var hb_foot_cands: Array[String] = [hb_foot_full, "需在印记目录兑换通行证", "印记目录兑换通行证"]
				var hb_foot := _pick_fit(hb_foot_cands, foot_avail)
				var foot_hov_h := (_hover_info_id == "foot_pill" and hb_foot != hb_foot_full)
				M.draw_badge_pill(self, foot_pill, "passport", hb_foot, Color("#F3EFE2"), Color("#9A8B74") if foot_hov_h else M.COL_RULE, M.COL_SCREEN_DIM, false)
				if hb_foot != hb_foot_full or M.measure_text_px(hb_foot, 12) > foot_avail:
					_hover_hint_entries["foot_pill"] = {"rect": foot_pill, "text": _fit_hint_label(hb_foot_full)}
			M.draw_icon_keycap(self, cta_r, "plane", "前往海港", "coral" if harbor_ok else "locked", _kstate.is_pressed("cta"), _kstate.is_hovered("cta"))
		else:
			var sel_title: String = String(sel_route.get("title_zh", "素材秘境"))
			var cost_m := _ticket_cost_miles()
			var cur_m := int(wallet.get("miles")) if wallet != null else 0
			var can_red := _can_redeem_ticket()
			var pocket_full_for_tix := (t_cnt <= 0 and wallet != null and cur_m >= cost_m and not can_red)
			var tip_full := ""
			var tip_cands: Array[String] = []
			if t_cnt > 0:
				tip_full = "消耗 1 张远行券 · 前往%s" % sel_title
				tip_cands = [tip_full, "1 张远行券 · 前往%s" % sel_title, "消耗 1 张远行券"]
			elif can_red:
				var m_str := IsleWalletScript.format_number(cur_m)
				tip_full = "可用 1,200 印记换券 · 当前 %s 印记" % m_str
				tip_cands = [tip_full, "可直换远行券 · %s 印记" % m_str, "印记 %s · 可直换券" % m_str]
			elif pocket_full_for_tix:
				tip_full = "口袋已满，腾出空位即可用 1,200 印记换券"
				tip_cands = [tip_full, "口袋已满，腾位后可换券", "口袋已满"]
			else:
				var m_str2 := IsleWalletScript.format_number(cur_m)
				tip_full = "需 1 张远行券 · 印记 %s / 1,200" % m_str2 if wallet != null else "需持有 1 张远行券（1,200 印记）"
				tip_cands = [tip_full, "印记 %s / 1,200" % m_str2 if wallet != null else "需 1 张远行券", "需 1 张远行券"]
			var tip_s := _pick_fit(tip_cands, foot_avail)
			var foot_hov_r := (_hover_info_id == "foot_pill" and tip_s != tip_full)
			var pill_bg := M.STATUS_WARN_BG if (t_cnt <= 0 and not can_red) else Color("#F3EFE2")
			var pill_bd := Color("#9A8B74") if foot_hov_r else (M.STATUS_WARN_BORDER if (t_cnt <= 0 and not can_red) else M.COL_RULE)
			var pill_fg := M.STATUS_WARN_FG if (t_cnt <= 0 and not can_red) else (M.COL_SCREEN_INK if t_cnt > 0 else M.COL_ACCENT_TEXT)
			M.draw_badge_pill(self, foot_pill, "ticket", tip_s, pill_bg, pill_bd, pill_fg, false)
			if tip_s != tip_full or M.measure_text_px(tip_s, 12) > foot_avail:
				_hover_hint_entries["foot_pill"] = {"rect": foot_pill, "text": _fit_hint_label(tip_full)}
			if t_cnt > 0:
				M.draw_icon_keycap(self, cta_r, "plane", "出发", "coral", _kstate.is_pressed("cta"), _kstate.is_hovered("cta"))
			elif can_red:
				var red_lbl := "换远行券" if _is_compact else "1,200 印记换券"
				M.draw_icon_keycap(self, cta_r, "ticket", red_lbl, "coral", _kstate.is_pressed("cta"), _kstate.is_hovered("cta"))
			else:
				M.draw_icon_keycap(self, cta_r, "plane", "出发", "locked", false, false)

		_draw_active_hover_hint()


func _draw_active_hover_hint() -> void:
	if not _hover_info_id.is_empty() and _hover_hint_entries.has(_hover_info_id):
		var entry: Dictionary = _hover_hint_entries[_hover_info_id] as Dictionary
		var lbl := String(entry.get("text", ""))
		var anchor: Rect2 = entry.get("rect", Rect2()) as Rect2
		if not lbl.is_empty() and anchor.has_area():
			M.draw_key_hint(self, anchor, lbl)
			return
	if not _kstate.hover_id.is_empty() and _hover_hint_entries.has(_kstate.hover_id):
		var entry2: Dictionary = _hover_hint_entries[_kstate.hover_id] as Dictionary
		var lbl2 := String(entry2.get("text", ""))
		var anchor2: Rect2 = entry2.get("rect", Rect2()) as Rect2
		if not lbl2.is_empty() and anchor2.has_area():
			M.draw_key_hint(self, anchor2, lbl2)
