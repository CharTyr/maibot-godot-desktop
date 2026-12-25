extends Control
class_name IsleNookMilesModal
## MaiValley Life Marks & Pomodoro Focus Passbook (生活印记 · 游园集章与静心专注手帐):
## - Open spiral-bound passbook chassis w/ 3 cartridge tabs (初到/随记 · 印章册 · 兑换)
## - 3 daily seasonal excursion notes (200 印记 each, claim-in-place wax seal, +100 full-clear tail bonus, 1/day free swap)
## - Integrated zero-interaction Pomodoro Focus Companion (15 / 25 / 45 min presets + live MM:SS & 12-segment progress meter)
## - Circular recessed rubber-stamp ink wells w/ angled multi-color seals & right-page tier inspector
## - Toy-shop pegboard blister cards for unified Life Marks redemption (exclusive redemption hub!).

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const MBtn = preload("res://scripts/isle/ui/isle_millennium_button.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleNookMilesScript = preload("res://scripts/isle/meta/isle_nook_miles.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")
const IsleNookStopScript = preload("res://scripts/isle/facilities/isle_nook_stop.gd")
const IsleScrollbarDragScript = preload("res://scripts/isle/ui/isle_scrollbar_drag.gd")

signal claim_plus_requested(slot_idx: int)
signal claim_arrival_requested(step_id: String)
signal reroll_plus_requested(slot_idx: int)
signal claim_milestone_requested(mid: String, tier_idx: int)
signal claim_all_requested()
signal redeem_miles_requested(offer_id: String)
signal pin_offer_requested(offer_id: String)
signal focus_start_requested(minutes: int)
signal focus_cancel_requested()
signal focus_preset_selected(minutes: int)
signal closed()

const STAMP_COLORS: Array[Color] = [
	Color("#3B827E"),
	Color("#C68628"),
	Color("#C84B3E"),
	Color("#466094"),
	Color("#8A569C"),
]
const STAMP_BG_COLORS: Array[Color] = [
	Color("#E6F4F2"),
	Color("#FDF3DF"),
	Color("#FCECE9"),
	Color("#EBF0FA"),
	Color("#F5ECF8"),
]

var db: IsleContentDBScript
var nook_miles: IsleNookMilesScript
var wallet: IsleWalletScript
var nook_stop: Variant = null
var pockets: Variant = null
var diy: Variant = null
var terraforming: Variant = null
var island_eval: Variant = null
var tile_map: Variant = null
var clock: Variant = null
var onboarding: Variant = null
var thumb_baker: Variant = null
var villagers: Variant = null
var live_portrait_tex: Texture2D = null

var is_open: bool = false
var active_tab: String = "today" # "today" | "stamps" | "redeem"
var selected_stamp_id: String = "ms_arrival"
var selected_offer_id: String = "be_a_chef_recipes"

var _panel_rect: Rect2 = Rect2()
var _spread_rect: Rect2 = Rect2()
var _left_page_rect: Rect2 = Rect2()
var _spine_rect: Rect2 = Rect2()
var _right_page_rect: Rect2 = Rect2()
var _compact_footer_rect: Rect2 = Rect2()
var _odometer_rect: Rect2 = Rect2()

var _tab_rects: Array[Rect2] = []
var _left_clip: Control
var _left_hit_items: Array[Dictionary] = [] # {id, kind, rect_local, ...}
var _right_hit_items: Array[Dictionary] = [] # {id, kind, rect_global, ...}

var _scroll_y: float = 0.0
var _max_scroll: float = 0.0
var _scrollbar: IsleScrollbarDragScript = IsleScrollbarDragScript.new()
var _is_compact: bool = false
var _is_short_vp: bool = false
var _split_two_pages: bool = true

var _close_btn: MBtn
var _claim_all_btn: MBtn
var _kstate: M.KeycapState = M.KeycapState.new()

# Game-feel animation state
var _display_miles: float = 0.0
var _odo_pop_t: float = 0.0
var _bump_t: float = 0.0
var _fx_stars: Array[Dictionary] = [] # {from, to, t}
var _last_click_pos: Vector2 = Vector2.ZERO
var _last_focus_rem_drawn: int = -1
var _last_bob_y: float = 0.0
var _pending_claim_pos: Vector2 = Vector2.ZERO
var _pending_claim_miles_before: int = -1
var _cached_claimable_today: int = 0
var _cached_claimable_stamps: int = 0
var _cached_claimable_total: int = 0
var _cached_total_claimed_stamps: int = 0
var _cached_visible_milestones: Array = []


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	theme = ValleyPocketUiTheme.get_root_theme()
	set_process(false)

	_left_clip = Control.new()
	_left_clip.name = "PassbookLeftClip"
	_left_clip.clip_contents = true
	_left_clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_left_clip.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_left_clip.draw.connect(_draw_left_page_clipped)
	add_child(_left_clip)

	_close_btn = MBtn.new("close", "关闭", "normal", Vector2(30, 28), true, "")
	_close_btn.pressed.connect(func() -> void: close_modal())
	add_child(_close_btn)

	_claim_all_btn = MBtn.new("wax_seal", "顺手全盖", "mint", Vector2(92, 28), false, "顺手全盖")
	_claim_all_btn.visible = false
	_claim_all_btn.pressed.connect(func() -> void:
		_last_click_pos = _claim_all_btn.position + _claim_all_btn.size * 0.5
		_arm_pending_claim(_last_click_pos)
		claim_all_requested.emit()
	)
	add_child(_claim_all_btn)

	resized.connect(func() -> void:
		if is_open:
			_compute_layout()
			_redraw_all()
	)


func setup(p_db: IsleContentDBScript, p_miles: IsleNookMilesScript, p_wallet: IsleWalletScript) -> void:
	db = p_db
	nook_miles = p_miles
	wallet = p_wallet
	if wallet != null:
		_display_miles = float(wallet.miles)


func setup_extended(
	p_nook_stop: Variant,
	p_pockets: Variant,
	p_diy: Variant,
	p_terraforming: Variant,
	p_island_eval: Variant,
	p_tile_map: Variant,
	p_clock: Variant,
	p_onboarding: Variant,
	p_thumb_baker: Variant,
	p_villagers: Variant = null
) -> void:
	nook_stop = p_nook_stop
	pockets = p_pockets
	diy = p_diy
	terraforming = p_terraforming
	island_eval = p_island_eval
	tile_map = p_tile_map
	clock = p_clock
	onboarding = p_onboarding
	thumb_baker = p_thumb_baker
	if p_villagers != null:
		villagers = p_villagers
	if is_open:
		_compute_layout()
		_redraw_all()


func set_live_portrait_texture(tex: Texture2D) -> void:
	live_portrait_tex = tex


func open_modal(initial_tab: String = "") -> void:
	is_open = true
	visible = true
	if initial_tab in ["today", "stamps", "redeem"]:
		active_tab = initial_tab
	_scroll_y = 0.0
	_scrollbar.reset()
	_fx_stars.clear()
	_bump_t = 0.0
	_pending_claim_miles_before = -1
	_left_hit_items.clear()
	_right_hit_items.clear()
	_last_focus_rem_drawn = nook_miles.get_focus_remaining_sec() if nook_miles != null else 0
	if wallet != null:
		_display_miles = float(wallet.miles)
	_refresh_milestone_cache()
	_ensure_valid_selections()
	_kstate.reset(self)
	_compute_layout()
	_sync_process_state()
	_redraw_all()


func close_modal() -> void:
	if not is_open:
		return
	is_open = false
	set_process(false)
	_pending_claim_miles_before = -1
	_left_hit_items.clear()
	_right_hit_items.clear()
	_scrollbar.reset()
	_kstate.reset(self)
	IsleMotionScript.animate_modal_close(self, func() -> void:
		closed.emit()
	)


func _arm_pending_claim(click_pt: Vector2) -> void:
	_pending_claim_pos = click_pt
	_pending_claim_miles_before = wallet.miles if wallet != null else 0


func notify_claim_succeeded(_kind: String = "") -> void:
	var pt := _pending_claim_pos if _pending_claim_pos != Vector2.ZERO else (_last_click_pos if _last_click_pos != Vector2.ZERO else (_odometer_rect.position + _odometer_rect.size * 0.5))
	_pending_claim_miles_before = -1
	_trigger_celebration("收好啦", pt)
	ValleyPocketUiTheme.play_sfx("fanfare", self)
	if is_open:
		_refresh_milestone_cache()
		_sync_process_state()
		_redraw_all()


func _refresh_milestone_cache() -> void:
	_cached_claimable_today = 0
	_cached_claimable_stamps = 0
	_cached_claimable_total = 0
	_cached_total_claimed_stamps = 0
	_cached_visible_milestones.clear()
	if nook_miles == null:
		return
	_cached_claimable_today = nook_miles.count_claimable_today()
	var vis := nook_miles.get_sorted_visible_milestones()
	_cached_visible_milestones = vis
	for md in vis:
		var mid := String(md.get("id", ""))
		var tiers: Array = md.get("tiers", []) as Array
		for ti in range(tiers.size()):
			if nook_miles.is_tier_claimed(mid, ti):
				_cached_total_claimed_stamps += 1
			elif nook_miles.can_claim_tier(mid, ti):
				_cached_claimable_stamps += 1
	_cached_claimable_total = _cached_claimable_today + _cached_claimable_stamps


func _needs_active_process() -> bool:
	if not is_open or DisplayServer.get_name() == "headless":
		return false
	var target_m := float(wallet.miles if wallet != null else 0)
	if not is_equal_approx(_display_miles, target_m):
		return true
	if _odo_pop_t > 0.0 or _bump_t > 0.0 or not _fx_stars.is_empty():
		return true
	if active_tab == "stamps" and _cached_claimable_stamps > 0:
		return true
	if active_tab == "today" and nook_miles != null and nook_miles.focus_active:
		return true
	return false


func _sync_process_state() -> void:
	set_process(_needs_active_process())


func _switch_tab(next_tab: String) -> void:
	if active_tab == next_tab:
		return
	active_tab = next_tab
	_scroll_y = 0.0
	_scrollbar.reset()
	_left_hit_items.clear()
	_right_hit_items.clear()
	_kstate.reset(self)
	ValleyPocketUiTheme.play_sfx("tab", self)
	_refresh_milestone_cache()
	_compute_layout()
	_sync_process_state()
	_redraw_all()


func refresh() -> void:
	if is_open:
		if _pending_claim_miles_before >= 0 and wallet != null and wallet.miles > _pending_claim_miles_before:
			notify_claim_succeeded("commit")
		else:
			_pending_claim_miles_before = -1
		_refresh_milestone_cache()
		_ensure_valid_selections()
		_compute_layout()
		_sync_process_state()
		_redraw_all()


func _redraw_all() -> void:
	queue_redraw()
	if _left_clip != null:
		_left_clip.queue_redraw()


func _process(delta: float) -> void:
	if not is_open:
		set_process(false)
		return
	var dirty := false
	var target_m := float(wallet.miles if wallet != null else 0)
	if not is_equal_approx(_display_miles, target_m):
		var step := maxf(18.0, absf(target_m - _display_miles) * 11.0) * delta
		_display_miles = move_toward(_display_miles, target_m, step)
		_odo_pop_t = 1.0
		dirty = true
	elif _odo_pop_t > 0.0:
		_odo_pop_t = maxf(0.0, _odo_pop_t - delta * 4.5)
		dirty = true

	if _bump_t > 0.0:
		_bump_t = maxf(0.0, _bump_t - delta * 6.0)
		dirty = true

	if not _fx_stars.is_empty():
		var idx := _fx_stars.size() - 1
		while idx >= 0:
			var st: Dictionary = _fx_stars[idx]
			var nt := float(st.get("t", 0.0)) + delta / 0.48
			if nt >= 1.0:
				_fx_stars.remove_at(idx)
			else:
				st["t"] = nt
				_fx_stars[idx] = st
			idx -= 1
		dirty = true

	if active_tab == "stamps" and _cached_claimable_stamps > 0:
		var bob_y := roundf(sin(float(Time.get_ticks_msec()) * 0.006) * 1.5)
		if bob_y != _last_bob_y:
			_last_bob_y = bob_y
			dirty = true

	if active_tab == "today" and nook_miles != null and nook_miles.focus_active:
		var cur_rem := nook_miles.get_focus_remaining_sec()
		if cur_rem != _last_focus_rem_drawn:
			_last_focus_rem_drawn = cur_rem
			dirty = true

	if dirty:
		_redraw_all()
	if not _needs_active_process():
		set_process(false)


func _trigger_celebration(_msg: String, from_global_pt: Vector2) -> void:
	if IsleMotionScript.is_reduced_motion():
		_bump_t = 0.0
		_odo_pop_t = 1.0
		return
	_bump_t = 1.0
	_odo_pop_t = 1.0
	if DisplayServer.get_name() == "headless" or _odometer_rect.size.x <= 1.0:
		return
	var dst := _odometer_rect.position + _odometer_rect.size * 0.5
	for i in range(5):
		var angle := float(i) * (TAU / 5.0) + 0.3
		var jitter := Vector2(cos(angle) * 14.0, sin(angle) * 10.0)
		_fx_stars.append({
			"from": from_global_pt + jitter,
			"to": dst,
			"t": 0.0,
		})


func _is_lake_biome() -> bool:
	return tile_map != null and tile_map.has_method("is_lake") and bool(tile_map.call("is_lake"))


func _get_visible_offers() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var is_lk := _is_lake_biome()
	var designer_ok := true
	if island_eval != null:
		designer_ok = bool(island_eval.get("island_designer_unlocked"))
	var red_list: Array = nook_stop.redeemed_once as Array if nook_stop != null else []
	for raw_o in IsleNookStopScript.MILES_CATALOG:
		var o: Dictionary = raw_o as Dictionary
		var oid := String(o.get("id", ""))
		if is_lk and oid == "wetsuit_leaf":
			continue
		if bool(o.get("requires_designer", false)) and not designer_ok:
			continue
		var req := String(o.get("requires", ""))
		if not req.is_empty():
			var req_ok := red_list.has(req) or (req == "pocket_30" and pockets != null and int(pockets.capacity) >= 30)
			if not req_ok:
				continue
		out.append(o)
	return out


func _is_offer_redeemed(offer: Dictionary) -> bool:
	var red_list: Array = nook_stop.redeemed_once as Array if nook_stop != null else []
	return IsleNookStopScript.is_offer_satisfied(offer, red_list, pockets, diy, terraforming, villagers)


func _offer_icon_and_thumb(offer: Dictionary) -> Dictionary:
	var kind := String(offer.get("kind", ""))
	var oid := String(offer.get("id", ""))
	var preview_iid := ""
	var ic_name := "bag"
	if kind == "item":
		preview_iid = String(offer.get("item_id", ""))
		ic_name = "snorkel" if oid == "wetsuit_leaf" else "passport"
	elif kind == "harbor_pass":
		preview_iid = String(offer.get("item_id", "harbor_pass"))
		ic_name = "passport"
	elif kind == "pocket_upgrade":
		ic_name = "bag"
	elif kind == "cooking_unlock":
		ic_name = "cooking_pot"
	elif kind == "reaction_pack":
		ic_name = "heart"
	elif kind == "recipe_pack":
		ic_name = "diy_card"
	elif kind == "recipe":
		var rid := String(offer.get("recipe_id", ""))
		ic_name = "diy_card"
		if db != null:
			var rdef := db.get_recipe(rid)
			preview_iid = String(rdef.get("output", ""))
	elif kind in ["terraform_permit", "terraform_permit_pack"]:
		ic_name = "waterfall" if oid == "permit_waterscaping" else "hardhat"
	var th: Texture2D = null
	if not preview_iid.is_empty() and thumb_baker != null and thumb_baker.has_method("get_thumb"):
		th = thumb_baker.call("get_thumb", preview_iid, "") as Texture2D
	return {"icon": ic_name, "thumb": th}


func _short_offer_name(raw_name: String) -> String:
	var idx := raw_name.find("（")
	if idx > 0:
		return raw_name.substr(0, idx)
	return raw_name


func _offer_spec_line(offer: Dictionary) -> String:
	var raw_name := String(offer.get("name", ""))
	var idx1 := raw_name.find("（")
	var idx2 := raw_name.find("）")
	if idx1 >= 0 and idx2 > idx1:
		return raw_name.substr(idx1 + 1, idx2 - idx1 - 1)
	var kind := String(offer.get("kind", ""))
	if kind in ["terraform_permit", "terraform_permit_pack"]:
		return "地形规划施工许可"
	if kind == "reaction_pack":
		return "表情轮盘新动作"
	if kind == "recipe":
		return "工作台手作配方"
	if String(offer.get("id", "")) == "nook_miles_ticket":
		return "前往外围无人秘境"
	if String(offer.get("id", "")) == "wetsuit_leaf":
		return "海滩下海潜游捕捞"
	return "常备生活补给"


func _resolve_default_offer(offers: Array[Dictionary]) -> Dictionary:
	if offers.is_empty():
		return {}
	for o2 in offers:
		if not _is_offer_redeemed(o2):
			return o2
	return offers[0]


func _ensure_valid_selections() -> void:
	if nook_miles != null:
		var vis_ms := _cached_visible_milestones if not _cached_visible_milestones.is_empty() else nook_miles.get_sorted_visible_milestones()
		if not vis_ms.is_empty():
			var found_ms := false
			for md in vis_ms:
				if String(md.get("id", "")) == selected_stamp_id:
					found_ms = true
					break
			if not found_ms:
				selected_stamp_id = String(vis_ms[0].get("id", ""))
	var vis_of := _get_visible_offers()
	if not vis_of.is_empty():
		var found_sel := false
		for o in vis_of:
			if String(o.get("id", "")) == selected_offer_id:
				found_sel = true
				break
		if not found_sel:
			var def_o := _resolve_default_offer(vis_of)
			selected_offer_id = String(def_o.get("id", String(vis_of[0].get("id", ""))))


func _compute_layout() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	_is_compact = (vs.x < 600.0)
	_is_short_vp = (vs.y <= 390.0)
	var tight_head := (_is_compact or _is_short_vp)
	var pw := minf(vs.x - 10.0, 524.0 if _is_compact else 824.0)
	var ph := minf(vs.y - 10.0, 348.0 if _is_compact else 540.0)
	var px := roundf((vs.x - pw) * 0.5)
	var bump_y := 0.0 if IsleMotionScript.is_reduced_motion() else (roundf(sin(_bump_t * PI) * 2.0) if _bump_t > 0.01 else 0.0)
	var py := clampf(roundf((vs.y - ph) * 0.5) + bump_y, 2.0, maxf(2.0, vs.y - ph - 2.0))
	_panel_rect = Rect2(px, py, pw, ph)
	_split_two_pages = (pw >= 590.0 and ph >= 330.0)

	var pad := M.SP_8 if tight_head else M.SP_12
	var top_h := 36.0 if tight_head else 40.0
	var total_ready := _cached_claimable_total
	var show_claim_all := total_ready > 0 and active_tab != "redeem"
	_claim_all_btn.visible = show_claim_all

	var btn_h := M.H_KEY_SM if tight_head else M.H_KEY_MD
	var btn_y := roundf(py + (top_h - btn_h) * 0.5)
	var use_narrow_head := (_is_compact or pw < 640.0)
	var close_gap := M.SP_8 if use_narrow_head else M.SP_12
	if tight_head:
		_close_btn.icon_only = true
		_close_btn.set_key_size(Vector2(24.0, btn_h))
		_close_btn.position = Vector2(roundf(px + pw - pad - 24.0), btn_y)
		var ca_lbl_s := "全盖" if use_narrow_head else "顺手全盖"
		_claim_all_btn.display_label = ca_lbl_s
		var ca_ws := 54.0 if use_narrow_head else 84.0
		_claim_all_btn.set_key_size(Vector2(ca_ws, btn_h))
		_claim_all_btn.position = Vector2(roundf(_close_btn.position.x - ca_ws - close_gap), btn_y)
	else:
		_close_btn.icon_only = true
		_close_btn.set_key_size(Vector2(28.0, btn_h))
		_close_btn.position = Vector2(roundf(px + pw - pad - 28.0), btn_y)
		var ca_lbl := "全盖" if use_narrow_head else "顺手全盖"
		_claim_all_btn.display_label = ca_lbl
		var ca_w := 58.0 if use_narrow_head else 84.0
		_claim_all_btn.set_key_size(Vector2(ca_w, btn_h))
		_claim_all_btn.position = Vector2(roundf(_close_btn.position.x - ca_w - close_gap), btn_y)

	var miles_disp := roundi(_display_miles)
	var ms := "%s 印记" % IsleWalletScript.format_number(miles_disp)
	var mw := M.measure_text_px(ms, 12)
	var odo_w := roundf(mw + 28.0)
	var odo_gap := M.SP_8 if _claim_all_btn.visible else close_gap
	var right_anchor := _claim_all_btn.position.x if _claim_all_btn.visible else _close_btn.position.x
	var odo_h := btn_h
	_odometer_rect = Rect2(roundf(right_anchor - odo_w - odo_gap), btn_y, odo_w, odo_h)

	# 3 Cartridge Bookmark Tabs (4px intra-group tab spacing)
	_tab_rects.clear()
	var tab_x := roundf(px + pad + (62.0 if _is_compact else 88.0))
	var tab_h := btn_h
	var is_arr := nook_miles != null and nook_miles.is_arrival_guide_active()
	var tab_defs: Array[Dictionary] = [
		{"id": "today", "label": "初到" if is_arr else "随记", "led": _cached_claimable_today > 0},
		{"id": "stamps", "label": "印章" if use_narrow_head else "印章册", "led": _cached_claimable_stamps > 0},
		{"id": "redeem", "label": "兑换", "led": false},
	]
	for td in tab_defs:
		var lbl_s := String(td["label"])
		var has_l := bool(td["led"])
		var tw := M.measure_text_px(lbl_s, 12) + (22.0 if has_l else 14.0) + (0.0 if use_narrow_head else 12.0)
		var tr := Rect2(tab_x, btn_y, roundf(tw), tab_h)
		_tab_rects.append(tr)
		tab_x += tr.size.x + M.SP_4

	var body_y := roundf(py + top_h + M.SP_8)
	_spread_rect = Rect2(roundf(px + pad), body_y, roundf(pw - pad * 2.0), roundf(py + ph - pad - body_y))

	if _split_two_pages:
		var spine_w := 14.0
		var lw := floorf((_spread_rect.size.x - spine_w) * 0.56)
		_left_page_rect = Rect2(_spread_rect.position.x, _spread_rect.position.y, lw, _spread_rect.size.y)
		_spine_rect = Rect2(_left_page_rect.end.x, _spread_rect.position.y, spine_w, _spread_rect.size.y)
		_right_page_rect = Rect2(_spine_rect.end.x, _spread_rect.position.y, _spread_rect.end.x - _spine_rect.end.x, _spread_rect.size.y)
		_compact_footer_rect = Rect2()
		if _left_clip != null:
			var head_band := 25.0
			_left_clip.position = Vector2(_left_page_rect.position.x + 6.0, _left_page_rect.position.y + head_band + 4.0)
			_left_clip.size = Vector2(maxf(40.0, _left_page_rect.size.x - 12.0), maxf(40.0, _left_page_rect.size.y - head_band - 10.0))
	else:
		var foot_h := 38.0
		_left_page_rect = Rect2(_spread_rect.position.x, _spread_rect.position.y, _spread_rect.size.x, _spread_rect.size.y - foot_h - 4.0)
		_spine_rect = Rect2()
		_right_page_rect = Rect2()
		_compact_footer_rect = Rect2(_spread_rect.position.x, _left_page_rect.end.y + 4.0, _spread_rect.size.x, foot_h)
		if _left_clip != null:
			_left_clip.position = Vector2(_left_page_rect.position.x + 6.0, _left_page_rect.position.y + 6.0)
			_left_clip.size = Vector2(maxf(40.0, _left_page_rect.size.x - 12.0), maxf(40.0, _left_page_rect.size.y - 12.0))
	_sync_left_scroll_metrics()


func _sync_left_scroll_metrics() -> void:
	if _left_clip == null or nook_miles == null or db == null:
		_max_scroll = 0.0
		_scroll_y = 0.0
		_scrollbar.clear_geometry()
		return
	var view_h := _left_clip.size.y
	var w := _left_clip.size.x - 7.0
	var content_h := 0.0
	if active_tab == "today":
		var is_arr := nook_miles.is_arrival_guide_active()
		var cnt := nook_miles.get_visible_arrival_steps(4).size() if is_arr else nook_miles.active_plus_cards.size()
		var card_h := 62.0 if _is_compact else 76.0
		var gap := 6.0 if _is_compact else 8.0
		var bonus_strip_h := 0.0 if is_arr else (30.0 if _is_compact else 36.0)
		content_h = float(cnt) * card_h + float(maxi(0, cnt - 1)) * gap + (gap + bonus_strip_h if bonus_strip_h > 0.0 else 0.0) + 4.0
	elif active_tab == "stamps":
		var stamps := _cached_visible_milestones if not _cached_visible_milestones.is_empty() else nook_miles.get_sorted_visible_milestones()
		var cols := 2 if w >= 320.0 else 1
		var gap := 6.0
		var ch := 66.0 if _is_compact else 72.0
		var rows := int(ceil(float(stamps.size()) / float(cols)))
		content_h = float(rows) * ch + float(maxi(0, rows - 1)) * gap + 4.0
	else:
		var offers := _get_visible_offers()
		var cols := 2
		var gap := 7.0
		var ch := 90.0 if _is_compact else 100.0
		var rows := int(ceil(float(offers.size()) / float(cols)))
		content_h = float(rows) * ch + float(maxi(0, rows - 1)) * gap + 4.0
	_max_scroll = maxf(0.0, content_h - view_h)
	_scroll_y = clampf(_scroll_y, 0.0, _max_scroll)
	if _max_scroll > 0.5:
		var track_r := Rect2(
			roundf(_left_clip.position.x + _left_clip.size.x - 4.0),
			_left_clip.position.y + 2.0,
			4.0,
			maxf(4.0, view_h - 4.0)
		)
		_scrollbar.configure(track_r, content_h, view_h, _scroll_y, _max_scroll, 18.0, 6.0)
	else:
		_scrollbar.clear_geometry()


func _collect_hit_rects() -> Dictionary:
	var hits: Dictionary = {}
	var tab_ids: Array[String] = ["today", "stamps", "redeem"]
	for i in range(mini(3, _tab_rects.size())):
		hits["tab_%s" % tab_ids[i]] = _tab_rects[i]
	if _left_clip != null:
		var clip_global := Rect2(_left_clip.position, _left_clip.size)
		var li := _left_hit_items.size() - 1
		while li >= 0:
			var item: Dictionary = _left_hit_items[li]
			var lr: Rect2 = item["rect_local"] as Rect2
			var gr := Rect2(lr.position + _left_clip.position, lr.size)
			var clipped := gr.intersection(clip_global)
			if clipped.size.x >= 4.0 and clipped.size.y >= 4.0:
				hits[String(item["id"])] = clipped
			li -= 1
	for ritem in _right_hit_items:
		hits[String(ritem["id"])] = ritem["rect_global"] as Rect2
	return hits


func _input(event: InputEvent) -> void:
	if not is_open or not _scrollbar.is_dragging:
		return
	if event is InputEventMouseMotion or event is InputEventMouseButton or event is InputEventScreenTouch or event is InputEventScreenDrag:
		var local_ev := make_input_local(event)
		var sres := _scrollbar.handle_event(local_ev, Vector2.ZERO, _scroll_y, _max_scroll)
		if bool(sres.get("changed", false)):
			_scroll_y = clampf(float(sres["scroll"]), 0.0, _max_scroll)
		if bool(sres.get("redraw", false)) or bool(sres.get("changed", false)):
			_redraw_all()
		if bool(sres.get("consumed", false)):
			IsleScrollbarDragScript.apply_cursor(self, [_scrollbar])
			var vp := get_viewport()
			if vp != null:
				vp.set_input_as_handled()


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	var sres := _scrollbar.handle_event(event, Vector2.ZERO, _scroll_y, _max_scroll)
	if bool(sres.get("changed", false)):
		_scroll_y = clampf(float(sres["scroll"]), 0.0, _max_scroll)
	if bool(sres.get("consumed", false)):
		IsleScrollbarDragScript.apply_cursor(self, [_scrollbar])
		_redraw_all()
		accept_event()
		return
	if bool(sres.get("redraw", false)):
		_redraw_all()
	_kstate.update(self, event, _collect_hit_rects())
	IsleScrollbarDragScript.apply_cursor(self, [_scrollbar])
	if event is InputEventPanGesture:
		var pg := event as InputEventPanGesture
		if absf(pg.delta.y) > 0.0005 and absf(pg.delta.y) >= absf(pg.delta.x) * 0.35 and _max_scroll > 0.0:
			var next_y := clampf(_scroll_y + pg.delta.y * 34.0, 0.0, _max_scroll)
			if not is_equal_approx(next_y, _scroll_y):
				_scroll_y = next_y
				_sync_left_scroll_metrics()
				_redraw_all()
		accept_event()
		return
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_scroll_y = maxf(0.0, _scroll_y - 34.0)
			_sync_left_scroll_metrics()
			_redraw_all()
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_scroll_y = minf(_max_scroll, _scroll_y + 34.0)
			_sync_left_scroll_metrics()
			_redraw_all()
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			close_modal()
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_last_click_pos = mb.position
			var tab_ids: Array[String] = ["today", "stamps", "redeem"]
			for ti in range(mini(3, _tab_rects.size())):
				if _tab_rects[ti].has_point(mb.position):
					_switch_tab(tab_ids[ti])
					accept_event()
					return

			for ritem in _right_hit_items:
				if (ritem["rect_global"] as Rect2).has_point(mb.position):
					_dispatch_hit_action(ritem, mb.position)
					accept_event()
					return

			if _left_clip != null:
				var clip_global := Rect2(_left_clip.position, _left_clip.size)
				if clip_global.has_point(mb.position):
					var local_pt := mb.position - _left_clip.position
					var idx := _left_hit_items.size() - 1
					while idx >= 0:
						var litem: Dictionary = _left_hit_items[idx]
						if (litem["rect_local"] as Rect2).has_point(local_pt):
							_dispatch_hit_action(litem, mb.position)
							accept_event()
							return
						idx -= 1

			if not _panel_rect.has_point(mb.position):
				close_modal()
				accept_event()


func _dispatch_hit_action(item: Dictionary, click_pt: Vector2) -> void:
	var kind := String(item.get("kind", ""))
	if kind == "claim_arrival":
		var sid := String(item.get("step_id", ""))
		if nook_miles != null and nook_miles.can_claim_arrival_step(sid):
			_arm_pending_claim(click_pt)
			claim_arrival_requested.emit(sid)
	elif kind == "claim_plus":
		var slot_i := int(item.get("slot", -1))
		if nook_miles != null and nook_miles.can_claim_plus_card(slot_i):
			_arm_pending_claim(click_pt)
			claim_plus_requested.emit(slot_i)
	elif kind == "reroll_plus":
		var rslot := int(item.get("slot", -1))
		ValleyPocketUiTheme.play_sfx("tab", self)
		reroll_plus_requested.emit(rslot)
	elif kind == "select_stamp":
		selected_stamp_id = String(item.get("mid", ""))
		ValleyPocketUiTheme.play_sfx("select", self)
		_redraw_all()
	elif kind == "claim_stamp":
		var mid := String(item.get("mid", ""))
		var ti := int(item.get("tier", 0))
		selected_stamp_id = mid
		if nook_miles != null and nook_miles.can_claim_tier(mid, ti):
			_arm_pending_claim(click_pt)
			claim_milestone_requested.emit(mid, ti)
	elif kind == "select_offer":
		var oid := String(item.get("offer_id", ""))
		selected_offer_id = oid
		ValleyPocketUiTheme.play_sfx("select", self)
		_redraw_all()
	elif kind == "goto_tab":
		_switch_tab(String(item.get("tab", "redeem")))
	elif kind == "redeem_offer":
		var roid := String(item.get("offer_id", ""))
		_bump_t = 0.0 if IsleMotionScript.is_reduced_motion() else 1.0
		_sync_process_state()
		redeem_miles_requested.emit(roid)
	elif kind == "focus_preset":
		var mins := int(item.get("minutes", 25))
		ValleyPocketUiTheme.play_sfx("tab", self)
		focus_preset_selected.emit(mins)
		_redraw_all()
	elif kind == "focus_cycle_preset":
		if nook_miles != null and not nook_miles.focus_active:
			var order := IsleNookMilesScript.FOCUS_PRESET_ORDER
			var cur_i := order.find(nook_miles.preferred_focus_minutes)
			var next_m := order[(cur_i + 1) % order.size()]
			ValleyPocketUiTheme.play_sfx("tab", self)
			focus_preset_selected.emit(next_m)
			_redraw_all()
	elif kind == "focus_start":
		var s_mins := int(item.get("minutes", nook_miles.preferred_focus_minutes if nook_miles != null else 25))
		_bump_t = 0.0 if IsleMotionScript.is_reduced_motion() else 1.0
		_sync_process_state()
		focus_start_requested.emit(s_mins)
	elif kind == "focus_cancel":
		focus_cancel_requested.emit()


func _draw() -> void:
	if not is_open:
		return
	_compute_layout()
	var f := ValleyPocketUiTheme.get_pixel_font()
	if f == null:
		return
	_right_hit_items.clear()

	draw_rect(Rect2(Vector2.ZERO, size), M.COL_BACKDROP, true)
	M.draw_chassis(self, _panel_rect, true, M.COL_PANEL)

	var tight_head := (_is_compact or _is_short_vp)
	var use_narrow_head := (_is_compact or _panel_rect.size.x < 640.0)
	var pad := M.SP_8 if tight_head else M.SP_12
	var top_h := 34.0 if tight_head else 38.0
	var hx := roundf(_panel_rect.position.x + pad)
	var hy_mid := roundf(_panel_rect.position.y + top_h * 0.5)
	var eh := 10.0 if tight_head else 11.0
	var ew := M.draw_rainbow_emblem(self, Vector2(hx, roundf(hy_mid - (eh + 2.0) * 0.5)), eh)
	M.draw_text(self, f, Vector2(roundf(hx + ew + 6.0), M.text_baseline_y(_panel_rect.position.y, top_h, 12)), "印记" if _is_compact else "生活印记", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)
	M.draw_engraved_groove(self, _panel_rect.position.x + 10.0, roundf(_panel_rect.position.y + top_h), _panel_rect.size.x - 20.0)

	# 3 Cartridge Bookmark Tabs
	var is_arr := nook_miles != null and nook_miles.is_arrival_guide_active()
	var tab_meta: Array[Dictionary] = [
		{"id": "today", "label": "初到" if is_arr else "随记", "icon": "tent" if is_arr else "sun", "led": _cached_claimable_today > 0},
		{"id": "stamps", "label": "印章" if use_narrow_head else "印章册", "icon": "wax_seal", "led": _cached_claimable_stamps > 0},
		{"id": "redeem", "label": "兑换", "icon": "bag", "led": false},
	]
	for ti in range(mini(3, _tab_rects.size())):
		var tr := _tab_rects[ti]
		var tm := tab_meta[ti]
		var tid := String(tm["id"])
		var is_act := (active_tab == tid)
		var tk := "tab_%s" % tid
		var draw_r := Rect2(tr.position.x, tr.position.y - (1.0 if is_act else 0.0), tr.size.x, tr.size.y)
		var bg_c := Color("#FFFDF7") if is_act else (Color("#F2ECE0") if _kstate.is_hovered(tk) else Color("#E1D9C5"))
		var bd_c := M.COL_LINE if is_act else Color("#9C927E")
		M._draw_round_box(self, draw_r, bg_c, bd_c, 1, 6)
		if is_act:
			draw_rect(Rect2(draw_r.position.x + 4.0, draw_r.end.y - 2.0, draw_r.size.x - 8.0, 2.0), Color("#6BC484"), true)
		var cx_t := draw_r.position.x + (6.0 if use_narrow_head else 8.0)
		if not use_narrow_head:
			var tic := M.get_duotone_icon(String(tm["icon"]), 12, not is_act)
			if tic != null:
				draw_texture(tic, Vector2(cx_t, roundf(draw_r.position.y + (draw_r.size.y - 12.0) * 0.5)))
				cx_t += 15.0
		var lbl_t := String(tm["label"])
		M.draw_text(self, f, Vector2(cx_t, M.text_baseline_y(draw_r.position.y, draw_r.size.y, 12)), lbl_t, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP if is_act else M.COL_PRINT)
		if bool(tm["led"]):
			M.draw_led(self, Vector2(roundf(draw_r.end.x - 10.0), roundf(draw_r.position.y + (draw_r.size.y - 6.0) * 0.5)), true)

	# Dark Oscilloscope Rolling Odometer
	M.draw_lcd_screen(self, _odometer_rect, true, false)
	var ic_st := M.get_duotone_icon("nook_stamp", 12, false)
	if ic_st != null:
		draw_texture(ic_st, Vector2(roundf(_odometer_rect.position.x + 7.0), roundf(_odometer_rect.position.y + (_odometer_rect.size.y - 12.0) * 0.5)))
	var ms := "%s 印记" % IsleWalletScript.format_number(roundi(_display_miles))
	var odo_col := M.COL_ON.lerp(Color("#FFE47A"), clampf(_odo_pop_t, 0.0, 1.0))
	M.draw_text(self, f, Vector2(roundf(_odometer_rect.position.x + 22.0), M.text_baseline_y(_odometer_rect.position.y, _odometer_rect.size.y, 12)), ms, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, odo_col)

	if _split_two_pages:
		M._draw_round_box(self, _spread_rect, Color("#FBF8EE"), Color("#7C7261"), 1, 9)
		var rp_inner := Rect2(_right_page_rect.position.x, _right_page_rect.position.y + 1.0, _right_page_rect.size.x - 1.0, _right_page_rect.size.y - 2.0)
		M._draw_round_box(self, rp_inner, Color("#F5EFE0"), Color(0.25, 0.22, 0.18, 0.0), 0, 8)
		var line_y := rp_inner.position.y + 22.0
		while line_y < rp_inner.end.y - 12.0:
			draw_rect(Rect2(rp_inner.position.x + 8.0, line_y, rp_inner.size.x - 16.0, 1.0), Color(0.45, 0.40, 0.32, 0.07), true)
			line_y += 20.0

		draw_rect(_spine_rect, Color("#E3DAC5"), true)
		draw_rect(Rect2(_spine_rect.position.x, _spine_rect.position.y + 2.0, 2.0, _spine_rect.size.y - 4.0), Color("#CFC4AC"), true)
		draw_rect(Rect2(_spine_rect.end.x - 2.0, _spine_rect.position.y + 2.0, 2.0, _spine_rect.size.y - 4.0), Color("#CFC4AC"), true)
		var ring_cnt := 6 if _spread_rect.size.y < 360.0 else 7
		var ring_step := _spine_rect.size.y / float(ring_cnt + 1)
		for ri in range(ring_cnt):
			var ry := roundf(_spine_rect.position.y + float(ri + 1) * ring_step - 3.0)
			var rx := roundf(_spine_rect.position.x + 2.0)
			draw_rect(Rect2(rx - 1.0, ry + 1.0, 3.0, 5.0), Color("#5A5246"), true)
			draw_rect(Rect2(_spine_rect.end.x - 2.0, ry + 1.0, 3.0, 5.0), Color("#5A5246"), true)
			M._draw_round_box(self, Rect2(rx, ry, _spine_rect.size.x - 4.0, 6.0), Color("#F2EEE4"), Color("#5A5246"), 1, 3)

		_draw_left_page_header(f)
		_draw_right_page(f)
	else:
		M._draw_round_box(self, _left_page_rect, Color("#FBF8EE"), Color("#7C7261"), 1, 8)
		_draw_compact_footer(f)

	if _max_scroll > 0.5 and _left_clip != null:
		_scrollbar.draw(self, Color("#E6DFCE"), Color("#B5AA92"), Color("#8F826A"), Color("#549668"))

	for st in _fx_stars:
		var t := IsleMotionScript.ease_out_ui(float(st.get("t", 0.0)))
		var p0: Vector2 = st["from"] as Vector2
		var p1: Vector2 = _odometer_rect.position + _odometer_rect.size * 0.5 if _odometer_rect.size.x > 1.0 else (st["to"] as Vector2)
		var pos := p0.lerp(p1, t) + Vector2(0.0, -sin(t * PI) * 26.0)
		var alpha := 1.0 - maxf(0.0, (t - 0.72) / 0.28)
		var sr := Rect2(roundf(pos.x - 4.0), roundf(pos.y - 4.0), 8.0, 8.0)
		M._draw_round_box(self, sr, Color(1.0, 0.85, 0.35, alpha), Color(0.43, 0.28, 0.08, alpha), 1, 2)


func _draw_left_page_header(f: Font) -> void:
	var hx := roundf(_left_page_rect.position.x + 8.0)
	var hy := roundf(_left_page_rect.position.y + 5.0)
	var title_s := "今日风物笺"
	var ic_name := "sun"
	var right_note := ""
	if active_tab == "today":
		if nook_miles != null and nook_miles.is_arrival_guide_active():
			title_s = "初到山谷 · 安家随记"
			ic_name = "map"
			right_note = ("已完成 %d/%d" % [nook_miles.claimed_arrival_steps.size(), db.arrival_guide_steps.size()]) if db != null else ""
		else:
			var is_rain := nook_miles != null and bool(nook_miles.runtime_context.get("is_raining", false))
			ic_name = "rain" if is_rain else "sun"
			title_s = "湖畔风物笺" if _is_lake_biome() else "海风风物笺"
			var cl_n := nook_miles.count_claimed_plus_cards() if nook_miles != null else 0
			right_note = "今日 %d/3 已记" % cl_n
	elif active_tab == "stamps":
		title_s = "生活印章册"
		ic_name = "passport"
		var cl_st := _count_total_claimed_stamps()
		right_note = ("已盖 %d 枚印章" % cl_st) if cl_st > 0 else ""
	else:
		title_s = "印记兑换"
		ic_name = "shop"
		right_note = ""

	var tag_w := M.measure_text_px(title_s, 12) + 26.0
	var tag_r := Rect2(hx, hy, tag_w, 20.0)
	M._draw_round_box(self, tag_r, Color("#ECE4D0"), Color("#C6BBA2"), 1, 5)
	var ic := M.get_duotone_icon(ic_name, 12, false)
	if ic != null:
		draw_texture(ic, Vector2(hx + 6.0, hy + 4.0))
	M.draw_text(self, f, Vector2(hx + 20.0, M.text_baseline_y(hy, 20.0, 12)), title_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)

	if not right_note.is_empty():
		var nw := M.measure_text_px(right_note, 12)
		var note_x := roundf(_left_page_rect.end.x - nw - 10.0)
		if note_x >= tag_r.end.x + 8.0:
			M.draw_text(self, f, Vector2(note_x, M.text_baseline_y(hy, 20.0, 12)), right_note, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)


func _count_total_claimed_stamps() -> int:
	return _cached_total_claimed_stamps


func _short_claim_date(raw_date: String) -> String:
	var s := raw_date.strip_edges()
	if s.length() >= 10 and s[4] == "-" and s[7] == "-":
		return "%s/%s" % [s.substr(5, 2), s.substr(8, 2)]
	return s


func _draw_wrapped_lines(
	ci: CanvasItem,
	f: Font,
	x: float,
	y: float,
	max_w: float,
	text: String,
	max_lines: int,
	line_h: float,
	col: Color,
	align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT
) -> float:
	if text.is_empty() or max_w <= 12.0 or max_lines <= 0:
		return y
	var wrapped := M.wrap_text_px(text, max_w, 12)
	var cnt := mini(max_lines, wrapped.size())
	var cur_y := y
	for li in range(cnt):
		var line_s := String(wrapped[li])
		if li == cnt - 1 and wrapped.size() > max_lines:
			line_s = M.fit_text_px(line_s + String(wrapped[li + 1]), max_w, 12)
		var w_arg := max_w if align != HORIZONTAL_ALIGNMENT_LEFT else -1.0
		M.draw_text(ci, f, Vector2(x, M.text_baseline_y(cur_y, line_h, 12)), line_s, align, w_arg, 12, col)
		cur_y += line_h
	return cur_y


# =============================================================================
# Smooth Hardware-Clipped Left Page Renderer
# =============================================================================
func _draw_left_page_clipped() -> void:
	if not is_open or _left_clip == null or db == null or nook_miles == null:
		return
	var f := ValleyPocketUiTheme.get_pixel_font()
	if f == null:
		return
	_left_hit_items.clear()
	var w := _left_clip.size.x - 7.0
	var h := _left_clip.size.y

	if active_tab == "today":
		_draw_today_tickets_clipped(f, w, h)
	elif active_tab == "stamps":
		_draw_stamp_rally_clipped(f, w, h)
	else:
		_draw_pegboard_clipped(f, w, h)


func _draw_today_tickets_clipped(f: Font, w: float, h: float) -> void:
	var is_arr := nook_miles.is_arrival_guide_active()
	var items: Array = nook_miles.get_visible_arrival_steps(4) if is_arr else nook_miles.active_plus_cards
	var card_h := 62.0 if _is_compact else 76.0
	var gap := 6.0 if _is_compact else 8.0
	var bonus_strip_h := 0.0 if is_arr else (30.0 if _is_compact else 36.0)
	var content_h := float(items.size()) * card_h + float(maxi(0, items.size() - 1)) * gap + (gap + bonus_strip_h if bonus_strip_h > 0.0 else 0.0) + 4.0
	_max_scroll = maxf(0.0, content_h - h)
	_scroll_y = clampf(_scroll_y, 0.0, _max_scroll)

	var cur_dk: int = int(clock.call("get_current_day_key")) if (clock != null and clock.has_method("get_current_day_key")) else 0
	var hw_dk: int = int(clock.get("high_water_day_key")) if clock != null else 0
	var can_reroll := (not is_arr) and nook_miles.get_rerolls_remaining(cur_dk, hw_dk) > 0

	for i in range(items.size()):
		var d: Dictionary = items[i] as Dictionary
		var cy := roundf(float(i) * (card_h + gap) - _scroll_y)
		var cr := Rect2(0.0, cy, w, card_h)
		if cr.end.y < -2.0 or cr.position.y > h + 2.0:
			continue

		var step_id := String(d.get("id", ""))
		var claimed := false if is_arr else nook_miles.is_plus_card_claimed(i)
		var ready := nook_miles.can_claim_arrival_step(step_id) if is_arr else nook_miles.can_claim_plus_card(i)
		var prog := nook_miles.get_arrival_step_progress(step_id) if is_arr else nook_miles.get_plus_card_progress(i)
		var tgt := maxi(1, int(d.get("target", 1)))
		var rew := int(d.get("reward", 200))

		var stub_w := 72.0 if _is_compact else 84.0
		var tear_x := roundf(cr.end.x - stub_w)
		var bd_c := Color("#B8B09E") if claimed else (Color("#549668") if ready else Color("#C9BEA7"))
		var bg_c := Color("#F4EFE3") if claimed else (Color("#FAFDF9") if ready else Color("#FFFDF7"))
		M.draw_cozy_card(_left_clip, cr, bg_c, bd_c, Color("#D8CEB8") if claimed else (Color("#8CC49B") if ready else Color("#DFD5BF")), 2.5)

		var stub_r := Rect2(tear_x + 1.0, cr.position.y + 2.0, stub_w - 3.0, cr.size.y - 5.0)
		var hit_id := ("arr_%s" % step_id) if is_arr else ("plus_%d" % i)
		var stub_bg := Color("#ECE5D4") if claimed else ((Color("#DCF3E2") if _kstate.is_hovered(hit_id) else Color("#EAF8EE")) if ready else Color("#F6F1E3"))
		M._draw_round_box(_left_clip, stub_r, stub_bg, Color(0.25, 0.22, 0.18, 0.0), 0, 6)

		var dy := cr.position.y + 7.0
		while dy < cr.end.y - 7.0:
			_left_clip.draw_rect(Rect2(tear_x, dy, 2.0, 3.0), Color("#6DB382") if ready else Color("#CFC5B0"), true)
			dy += 6.0
		M._draw_round_box(_left_clip, Rect2(tear_x - 3.0, cr.position.y - 2.0, 8.0, 5.0), Color("#FBF8EE"), bd_c, 1, 3)
		M._draw_round_box(_left_clip, Rect2(tear_x - 3.0, cr.end.y - 3.0, 8.0, 5.0), Color("#FBF8EE"), bd_c, 1, 3)

		var med_sz := 28.0 if _is_compact else 34.0
		var med_r := Rect2(cr.position.x + 8.0, roundf(cr.position.y + (card_h - med_sz) * 0.5), med_sz, med_sz)
		M._draw_round_box(_left_clip, med_r, Color("#EAE2D1") if claimed else Color("#F3ECE0"), Color("#CFC4AC"), 1, 7)
		var ic_px := 12 if _is_compact else 24
		var ic_tex := M.get_duotone_icon(String(d.get("icon", "nook_stamp")), ic_px, claimed)
		if ic_tex != null:
			_left_clip.draw_texture(ic_tex, Vector2(roundf(med_r.position.x + (med_sz - float(ic_px)) * 0.5), roundf(med_r.position.y + (med_sz - float(ic_px)) * 0.5)))

		var tx := roundf(med_r.end.x + 8.0)
		var max_main_x := tear_x - 6.0
		var title_avail := maxf(64.0, max_main_x - tx)
		var title_y := cr.position.y + (8.0 if _is_compact else 11.0)
		var raw_title := String(d.get("title", ""))
		var title_col := M.COL_PRINT if claimed else M.COL_INK_DEEP
		var title_lines := M.wrap_text_px(raw_title, title_avail, 12)
		if title_lines.size() <= 1:
			M.draw_text(_left_clip, f, Vector2(tx, M.text_baseline_y(title_y, 16.0, 12)), raw_title, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, title_col)
		else:
			_draw_wrapped_lines(_left_clip, f, tx, cr.position.y + 6.0, title_avail, raw_title, 2, 14.0, title_col)

		var pips_max := clampi(int(d.get("pips_max", mini(5, tgt))), 1, 5)
		var pips_lit := pips_max if claimed else clampi(int(floor(float(mini(prog, tgt)) / float(tgt) * float(pips_max))), 0, pips_max)
		if prog > 0 and pips_lit == 0:
			pips_lit = 1
		var pip_sz := 16.0 if _is_compact else 18.0
		var pip_y := roundf(cr.end.y - pip_sz - (6.0 if _is_compact else 9.0))
		var pip_ic := M.get_duotone_icon(String(d.get("pip_icon", d.get("icon", "nook_stamp"))), 12, false)
		for pi in range(pips_max):
			var is_lit := (pi < pips_lit)
			var slot_r := Rect2(tx + float(pi) * (pip_sz + 3.0), pip_y, pip_sz, pip_sz)
			M._draw_round_box(_left_clip, slot_r, Color("#EAF4EC") if claimed else (Color("#FFF6DA") if is_lit else Color("#EDE6D7")), Color("#88B894") if claimed else (Color("#D4A84E") if is_lit else Color("#CFC5B0")), 1, 5)
			if pip_ic != null:
				_left_clip.draw_texture(pip_ic, Vector2(roundf(slot_r.position.x + (pip_sz - 12.0) * 0.5), roundf(slot_r.position.y + (pip_sz - 12.0) * 0.5)), Color(1, 1, 1, 0.85 if claimed else (1.0 if is_lit else 0.24)))
		var pips_end_x := tx + float(pips_max) * (pip_sz + 3.0)
		var meta_left_x := pips_end_x
		if not claimed:
			var stat_k_card := String(d.get("stat", ""))
			var prog_disp := mini(prog, tgt)
			var prog_s := ("%d/%d G" % [prog_disp, tgt]) if stat_k_card == "bells_earned" else ("%d/%d" % [prog_disp, tgt])
			var prog_x := roundf(pips_end_x + 4.0)
			var prog_w := M.measure_text_px(prog_s, 12)
			if prog_x + prog_w <= max_main_x - 2.0:
				M.draw_text(_left_clip, f, Vector2(prog_x, M.text_baseline_y(pip_y, pip_sz, 12)), prog_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("#246E44") if ready else M.COL_PRINT)
				meta_left_x = prog_x + prog_w + 4.0
		var place_s := String(d.get("place", ""))
		if not _is_compact and not place_s.is_empty():
			var place_w := M.measure_text_px(place_s, 12) + 10.0
			if max_main_x - place_w >= meta_left_x + 4.0:
				var pr := Rect2(roundf(max_main_x - place_w), roundf(pip_y + (pip_sz - 16.0) * 0.5), place_w, 16.0)
				M._draw_round_box(_left_clip, pr, Color("#EDE5D4"), Color("#D6CCB7"), 1, 4)
				M.draw_text(_left_clip, f, Vector2(pr.position.x, M.text_baseline_y(pr.position.y, 16.0, 12)), place_s, HORIZONTAL_ALIGNMENT_CENTER, place_w, 12, M.COL_PRINT)

		if claimed:
			var seal_done := M.get_duotone_icon("wax_seal", 12, false)
			if seal_done != null:
				_left_clip.draw_texture(seal_done, Vector2(roundf(stub_r.position.x + (stub_r.size.x - 12.0) * 0.5), roundf(stub_r.position.y + (7.0 if _is_compact else 12.0))))
			M.draw_text(_left_clip, f, Vector2(stub_r.position.x, roundf(stub_r.end.y - (8.0 if _is_compact else 13.0))), "已记", HORIZONTAL_ALIGNMENT_CENTER, stub_r.size.x, 12, Color("#3B827E"))
		elif ready:
			var seal_ic := M.get_duotone_icon("wax_seal", 12, false)
			if seal_ic != null:
				_left_clip.draw_texture(seal_ic, Vector2(roundf(stub_r.position.x + (stub_r.size.x - 12.0) * 0.5), roundf(stub_r.position.y + (6.0 if _is_compact else 11.0))))
			var claim_s := "+%d" % rew if _is_compact else "盖章 +%d" % rew
			M.draw_text(_left_clip, f, Vector2(stub_r.position.x, roundf(stub_r.end.y - (8.0 if _is_compact else 13.0))), claim_s, HORIZONTAL_ALIGNMENT_CENTER, stub_r.size.x, 12, Color("#1D5232"))
			_left_hit_items.append({
				"id": hit_id,
				"kind": "claim_arrival" if is_arr else "claim_plus",
				"step_id": step_id,
				"slot": i,
				"rect_local": cr,
			})
		else:
			M.draw_text(_left_clip, f, Vector2(stub_r.position.x, M.text_baseline_y(stub_r.position.y, stub_r.size.y, 12)), "+%d 印记" % rew if not _is_compact else "+%d" % rew, HORIZONTAL_ALIGNMENT_CENTER, stub_r.size.x, 12, M.COL_PRINT)
			if can_reroll:
				var rr_id := "reroll_%d" % i
				var rr_r := Rect2(roundf(stub_r.end.x - 19.0), roundf(stub_r.position.y + 3.0), 16.0, 15.0)
				M._draw_round_box(_left_clip, rr_r, Color("#FFFDF8") if _kstate.is_hovered(rr_id) else Color("#EFE9DA"), Color("#B8AE98"), 1, 4)
				var r_ic := M.get_duotone_icon("rotate_90", 12, false)
				if r_ic != null:
					_left_clip.draw_texture(r_ic, Vector2(rr_r.position.x + 2.0, rr_r.position.y + 1.0))
				_left_hit_items.append({
					"id": rr_id,
					"kind": "reroll_plus",
					"slot": i,
					"rect_local": rr_r.grow(2.0),
				})

	# Full-Clear +100 Tail Bonus Strip below the 3 daily excursion notes
	if not is_arr and items.size() > 0:
		var by := roundf(float(items.size()) * (card_h + gap) - _scroll_y)
		var br := Rect2(0.0, by, w, bonus_strip_h)
		if br.end.y >= -2.0 and br.position.y <= h + 2.0:
			var bonus_done := nook_miles.plus_bonus_claimed
			var cl_cnt := nook_miles.count_claimed_plus_cards()
			var b_bg := Color("#EAF6ED") if bonus_done else Color("#F5EFE1")
			var b_bd := Color("#88C097") if bonus_done else Color("#CFC4AE")
			M._draw_round_box(_left_clip, br, b_bg, b_bd, 1, 7)
			var dx0 := br.position.x + 10.0
			var dcy := roundf(br.position.y + br.size.y * 0.5)
			for di in range(IsleNookMilesScript.DAILY_PLUS_CARD_COUNT):
				var lit := di < cl_cnt
				_left_clip.draw_circle(Vector2(dx0 + float(di) * 11.0, dcy), 3.5, Color("#3B827E") if lit else Color("#CFC4AE"))
			var lbl_x := dx0 + 36.0
			var b_left := "今日三笺集齐礼"
			var b_right := "已附赠 +100 印记" if bonus_done else "+100 印记"
			M.draw_text(_left_clip, f, Vector2(lbl_x, M.text_baseline_y(br.position.y, br.size.y, 12)), b_left, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("#1D5232") if bonus_done else M.COL_INK_DEEP)
			M.draw_text(_left_clip, f, Vector2(br.position.x + 8.0, M.text_baseline_y(br.position.y, br.size.y, 12)), b_right, HORIZONTAL_ALIGNMENT_RIGHT, br.size.x - 18.0, 12, Color("#246E44") if bonus_done else M.COL_ACCENT_TEXT)


func _draw_stamp_rally_clipped(f: Font, w: float, h: float) -> void:
	var stamps := _cached_visible_milestones if not _cached_visible_milestones.is_empty() else nook_miles.get_sorted_visible_milestones()
	var cols := 2 if w >= 320.0 else 1
	var gap := 6.0
	var cw := floorf((w - float(cols - 1) * gap) / float(cols))
	var ch := 66.0 if _is_compact else 72.0
	var rows := int(ceil(float(stamps.size()) / float(cols)))
	var content_h := float(rows) * ch + float(maxi(0, rows - 1)) * gap + 4.0
	_max_scroll = maxf(0.0, content_h - h)
	_scroll_y = clampf(_scroll_y, 0.0, _max_scroll)
	var bob_y := roundf(sin(float(Time.get_ticks_msec()) * 0.006) * 1.5) if _cached_claimable_stamps > 0 else 0.0
	_last_bob_y = bob_y

	for idx in range(stamps.size()):
		var md: Dictionary = stamps[idx]
		var mid := String(md.get("id", ""))
		var r_i := idx / cols
		var c_i := idx % cols
		var cr := Rect2(roundf(float(c_i) * (cw + gap)), roundf(float(r_i) * (ch + gap) - _scroll_y), cw, ch)
		if cr.end.y < -2.0 or cr.position.y > h + 2.0:
			continue

		var is_sel := (mid == selected_stamp_id)
		var has_rdy := nook_miles.has_claimable_tier(mid)
		var bd_c := M.COL_LINE if is_sel else (Color("#549668") if has_rdy else Color("#C9BEA7"))
		var bg_c := Color("#FFFDF9") if is_sel else (Color("#F8FDF9") if has_rdy else Color("#FFFDF7"))
		M.draw_cozy_card(_left_clip, cr, bg_c, bd_c, Color("#BFB49C") if is_sel else Color("#DFD5BF"), 2.0)

		var sel_id := "sel_ms_%s" % mid
		_left_hit_items.append({"id": sel_id, "kind": "select_stamp", "mid": mid, "rect_local": cr})

		var ic := M.get_duotone_icon(String(md.get("icon", "nook_stamp")), 12, false)
		var tx := cr.position.x + 7.0
		if ic != null:
			_left_clip.draw_texture(ic, Vector2(tx, cr.position.y + 7.0))
			tx += 15.0
		var tiers: Array = md.get("tiers", []) as Array
		var claimed_cnt := 0
		for ti_c in range(tiers.size()):
			if nook_miles.is_tier_claimed(mid, ti_c):
				claimed_cnt += 1
		var tag_s := "可盖" if has_rdy else ("已满" if claimed_cnt >= tiers.size() else ("" if claimed_cnt <= 0 else "%d印" % claimed_cnt))
		var tag_w := (M.measure_text_px(tag_s, 12) + 4.0) if not tag_s.is_empty() else 0.0
		M.draw_text(_left_clip, f, Vector2(tx, cr.position.y + 17.0), M.fit_text_px(String(md.get("name", "")), cr.end.x - tx - tag_w - 6.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
		if not tag_s.is_empty():
			M.draw_text(_left_clip, f, Vector2(cr.end.x - tag_w - 5.0, cr.position.y + 17.0), tag_s, HORIZONTAL_ALIGNMENT_RIGHT, tag_w, 12, Color("#246E44") if has_rdy else M.COL_SCREEN_DIM)

		var well_sz := 26.0 if cw < 190.0 else 30.0
		var well_gap := 4.0 if cw < 190.0 else 6.0
		var n_wells := mini(5, tiers.size())
		var row_total_w := float(n_wells) * well_sz + float(maxi(0, n_wells - 1)) * well_gap
		var well_x0 := roundf(cr.position.x + maxf(7.0, (cw - row_total_w) * 0.5)) if n_wells >= 5 else roundf(cr.position.x + 8.0)
		var wy := roundf(cr.end.y - well_sz - 6.0)
		const SEAL_NUMS: Array[String] = ["一", "二", "三", "四", "五"]
		for ti in range(n_wells):
			var wx := roundf(well_x0 + float(ti) * (well_sz + well_gap))
			var wr := Rect2(wx, wy, well_sz, well_sz)
			var center := wr.position + wr.size * 0.5
			var rad := well_sz * 0.5 - 1.0
			var claimed := nook_miles.is_tier_claimed(mid, ti)
			var can_cl := nook_miles.can_claim_tier(mid, ti)
			if can_cl:
				var c_center := center + Vector2(0.0, bob_y)
				_left_clip.draw_circle(c_center, rad, M.COL_ON)
				_left_clip.draw_arc(c_center, rad, 0.0, TAU, 20, Color("#2D6E45"), 1.5)
				M.draw_text(_left_clip, f, Vector2(wr.position.x, M.text_baseline_y(wr.position.y + bob_y, well_sz, 12)), "盖", HORIZONTAL_ALIGNMENT_CENTER, well_sz, 12, M.COL_ON_INK)
				_left_hit_items.append({
					"id": "cl_ms_%s_%d" % [mid, ti],
					"kind": "claim_stamp",
					"mid": mid,
					"tier": ti,
					"rect_local": wr.grow(2.0),
				})
			elif claimed:
				var sc: Color = STAMP_COLORS[ti % STAMP_COLORS.size()]
				var sbg: Color = STAMP_BG_COLORS[ti % STAMP_BG_COLORS.size()]
				_left_clip.draw_circle(center, rad, sbg)
				_left_clip.draw_arc(center, rad, 0.0, TAU, 20, sc, 1.6)
				_left_clip.draw_arc(center, maxf(3.0, rad - 3.0), 0.2, TAU - 0.3, 16, Color(sc.r, sc.g, sc.b, 0.45), 1.0)
				M.draw_text(_left_clip, f, Vector2(wr.position.x, M.text_baseline_y(wr.position.y, well_sz, 12)), "印", HORIZONTAL_ALIGNMENT_CENTER, well_sz, 12, sc)
			else:
				_left_clip.draw_circle(center, rad, Color("#F2ECE0"))
				_left_clip.draw_arc(center, rad, 0.0, TAU, 16, Color("#C7BDA7"), 1.2)
				_left_clip.draw_arc(center, maxf(3.0, rad - 3.0), 0.0, TAU, 12, Color(0.55, 0.49, 0.40, 0.24), 1.0)
				var seal_ch := SEAL_NUMS[ti] if ti < SEAL_NUMS.size() else "·"
				M.draw_text(_left_clip, f, Vector2(wr.position.x, M.text_baseline_y(wr.position.y, well_sz, 12)), seal_ch, HORIZONTAL_ALIGNMENT_CENTER, well_sz, 12, Color(0.52, 0.46, 0.38, 0.55))


func _draw_pegboard_clipped(f: Font, w: float, h: float) -> void:
	var offers := _get_visible_offers()
	var cols := 2
	var gap := 7.0
	var cw := floorf((w - float(cols - 1) * gap) / float(cols))
	var ch := 90.0 if _is_compact else 100.0
	var rows := int(ceil(float(offers.size()) / float(cols)))
	var content_h := float(rows) * ch + float(maxi(0, rows - 1)) * gap + 4.0
	_max_scroll = maxf(0.0, content_h - h)
	_scroll_y = clampf(_scroll_y, 0.0, _max_scroll)
	var cur_miles := wallet.miles if wallet != null else 0

	for idx in range(offers.size()):
		var o: Dictionary = offers[idx]
		var oid := String(o.get("id", ""))
		var r_i := idx / cols
		var c_i := idx % cols
		var cr := Rect2(roundf(float(c_i) * (cw + gap)), roundf(float(r_i) * (ch + gap) - _scroll_y), cw, ch)
		if cr.end.y < -2.0 or cr.position.y > h + 2.0:
			continue

		var is_sel := (oid == selected_offer_id)
		var done := _is_offer_redeemed(o)
		var bd_c := M.COL_LINE if is_sel else Color("#C9BEA7")
		var bg_c := Color("#FFFBF0") if is_sel else Color("#FFFDF7")
		M.draw_cozy_card(_left_clip, cr, bg_c, bd_c, Color("#BFB49C") if is_sel else Color("#DFD5BF"), 2.5)

		M._draw_round_box(_left_clip, Rect2(roundf(cr.position.x + (cw - 20.0) * 0.5), cr.position.y + 4.0, 20.0, 4.0), Color("#E2D9C5"), Color("#BFB49D"), 1, 2)

		var bub_sz := 32.0 if _is_compact else 38.0
		var bub_r := Rect2(roundf(cr.position.x + (cw - bub_sz) * 0.5), cr.position.y + 11.0, bub_sz, bub_sz)
		M._draw_round_box(_left_clip, bub_r, Color("#F6F0E2"), Color("#D5CAB4"), 1, 8)
		var vis := _offer_icon_and_thumb(o)
		var th: Texture2D = vis["thumb"] as Texture2D
		if th != null:
			M.draw_pixel_thumb(_left_clip, th, Rect2(bub_r.position.x + 3.0, bub_r.position.y + 3.0, bub_sz - 6.0, bub_sz - 6.0))
		else:
			var ic := M.get_duotone_icon(String(vis["icon"]), 24, false)
			if ic != null:
				_left_clip.draw_texture(ic, Vector2(roundf(bub_r.position.x + (bub_sz - 24.0) * 0.5), roundf(bub_r.position.y + (bub_sz - 24.0) * 0.5)))

		var short_nm := _short_offer_name(String(o.get("name", "")))
		var nm_w := cw - 8.0
		if M.measure_text_px(short_nm, 12) <= nm_w:
			M.draw_text(_left_clip, f, Vector2(cr.position.x + 4.0, bub_r.end.y + 14.0), short_nm, HORIZONTAL_ALIGNMENT_CENTER, nm_w, 12, M.COL_INK_DEEP)
		else:
			_draw_wrapped_lines(_left_clip, f, cr.position.x + 4.0, bub_r.end.y + 2.0, nm_w, short_nm, 2, 13.0, M.COL_INK_DEEP, HORIZONTAL_ALIGNMENT_CENTER)

		var cost := int(o.get("cost", 0))
		var pill_w := minf(cw - 12.0, 92.0)
		var pill_r := Rect2(roundf(cr.position.x + (cw - pill_w) * 0.5), roundf(cr.end.y - 20.0), pill_w, 16.0)
		if done:
			M._draw_round_box(_left_clip, pill_r, Color("#EDF6EE"), Color("#A9D2B2"), 1, 4)
			M.draw_text(_left_clip, f, Vector2(pill_r.position.x, M.text_baseline_y(pill_r.position.y, 16.0, 12)), "已收入", HORIZONTAL_ALIGNMENT_CENTER, pill_w, 12, M.COL_ACCENT_TEXT)
		else:
			M._draw_round_box(_left_clip, pill_r, Color("#3A3631"), Color("#26231F"), 1, 4)
			var p_col := M.COL_ON if cur_miles >= cost else Color("#CFC7B8")
			M.draw_text(_left_clip, f, Vector2(pill_r.position.x, M.text_baseline_y(pill_r.position.y, 16.0, 12)), "%s 印记" % IsleWalletScript.format_number(cost), HORIZONTAL_ALIGNMENT_CENTER, pill_w, 12, p_col)

		_left_hit_items.append({
			"id": "of_%s" % oid,
			"kind": "select_offer",
			"offer_id": oid,
			"rect_local": cr,
		})


# =============================================================================
# Right Page Renderer (Title Plaque + Pomodoro Focus Companion / Stamp / Redeem)
# =============================================================================
func _draw_right_page(f: Font) -> void:
	var pad := 10.0
	var inner := Rect2(_right_page_rect.position.x + pad, _right_page_rect.position.y + pad, _right_page_rect.size.x - pad * 2.0, _right_page_rect.size.y - pad * 2.0)
	if active_tab == "today":
		_draw_right_today(f, inner)
	elif active_tab == "stamps":
		_draw_right_stamp_inspector(f, inner)
	else:
		_draw_right_redeem_counter(f, inner)


func _draw_right_today(f: Font, inner: Rect2) -> void:
	var tight_rp := (inner.size.y < 360.0)
	# 1. Compact Stationery Title Plaque
	var title_h := 44.0 if tight_rp else 52.0
	var title_r := Rect2(inner.position.x, inner.position.y, inner.size.x, title_h)
	M.draw_cozy_card(self, title_r, Color("#FFFDF7"), Color("#C9BEA7"), Color("#DFD5BF"), 2.0)

	var pname := String(onboarding.get("player_name")) if onboarding != null else "麦麦"
	var full_title := nook_miles.get_full_title() if nook_miles != null else "初来乍到的住客"
	var total_stamps := _count_total_claimed_stamps()
	var meta_s := ("已集 %d 印" % total_stamps) if total_stamps > 0 else ""
	var meta_w := M.measure_text_px(meta_s, 12) if not meta_s.is_empty() else 0.0

	var tx0 := title_r.position.x + 10.0
	var tw0 := title_r.size.x - 20.0
	var p_ic := M.get_duotone_icon("passport", 12, false)
	var name_x := tx0
	if p_ic != null:
		draw_texture(p_ic, Vector2(tx0, title_r.position.y + (6.0 if tight_rp else 9.0)))
		name_x += 16.0
	var name_avail := maxf(48.0, tw0 - (name_x - tx0) - ((meta_w + 8.0) if meta_w > 0.0 else 0.0))
	M.draw_text(self, f, Vector2(name_x, title_r.position.y + (16.0 if tight_rp else 19.0)), M.fit_text_px("%s的称号" % pname, name_avail, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
	if not meta_s.is_empty():
		M.draw_text(self, f, Vector2(tx0, title_r.position.y + (16.0 if tight_rp else 19.0)), meta_s, HORIZONTAL_ALIGNMENT_RIGHT, tw0, 12, Color("#3B827E"))
	M.draw_text(self, f, Vector2(tx0, title_r.position.y + (34.0 if tight_rp else 40.0)), M.fit_text_px(full_title, tw0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)

	# 2. 1-Click Pomodoro Focus Companion Module (番茄专注)
	var gap_sec := 8.0 if tight_rp else 10.0
	var foc_y := roundf(title_r.end.y + gap_sec)
	var foc_h := minf(inner.end.y - foc_y, 118.0 if tight_rp else 136.0)
	var foc_r := Rect2(inner.position.x, foc_y, inner.size.x, foc_h)
	M.draw_cozy_card(self, foc_r, Color("#FFFDF7"), Color("#549668") if (nook_miles != null and nook_miles.focus_active) else Color("#C9BEA7"), Color("#8CC49B") if (nook_miles != null and nook_miles.focus_active) else Color("#DFD5BF"), 2.0)

	var fx := foc_r.position.x + 10.0
	var fw := foc_r.size.x - 20.0
	var fy := foc_r.position.y + (8.0 if tight_rp else 10.0)
	var clk_ic := M.get_duotone_icon("clock", 12, false)
	if clk_ic != null:
		draw_texture(clk_ic, Vector2(fx, fy + 2.0))
	M.draw_text(self, f, Vector2(fx + 16.0, fy + 12.0), "番茄专注", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)

	var cur_dk_f: int = int(clock.call("get_current_day_key")) if (clock != null and clock.has_method("get_current_day_key")) else -1
	var f_active := nook_miles != null and nook_miles.focus_active
	var pref_m := nook_miles.preferred_focus_minutes if nook_miles != null else 25
	var sess_td := nook_miles.get_focus_sessions_today(cur_dk_f) if nook_miles != null else 0
	var f_head_r := "进行中" if f_active else ("今日 %d 次" % sess_td if sess_td > 0 else "后台静默计时")
	M.draw_text(self, f, Vector2(fx, fy + 12.0), f_head_r, HORIZONTAL_ALIGNMENT_RIGHT, fw, 12, Color("#246E44") if f_active else M.COL_SCREEN_DIM)

	if f_active:
		var lcd_y := fy + (22.0 if tight_rp else 26.0)
		var lcd_h := 38.0 if tight_rp else 44.0
		var lcd_r := Rect2(fx, lcd_y, fw, lcd_h)
		M.draw_lcd_screen(self, lcd_r, true, false)
		var mm_ss := nook_miles.format_focus_mm_ss()
		M.draw_text(self, f, Vector2(lcd_r.position.x + 10.0, M.text_baseline_y(lcd_r.position.y, lcd_h, 12)), mm_ss, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ON, true)
		var bar_x := lcd_r.position.x + 68.0
		var bar_w := maxf(40.0, lcd_r.end.x - bar_x - 10.0)
		M.draw_segmented_meter(self, Rect2(bar_x, roundf(lcd_r.position.y + (lcd_h - 10.0) * 0.5), bar_w, 10.0), nook_miles.get_focus_progress_ratio(), 12, M.COL_ON)

		var act_y := foc_r.end.y - (32.0 if tight_rp else 34.0)
		var stop_w := 68.0
		var stop_r := Rect2(fx + fw - stop_w, act_y, stop_w, 24.0 if tight_rp else 26.0)
		var f_rew_act := nook_miles.get_focus_reward_for_minutes(nook_miles.focus_minutes)
		M.draw_text(self, f, Vector2(fx, M.text_baseline_y(act_y, stop_r.size.y, 12)), M.fit_text_px("%d分 · 完成 +%d 印记" % [nook_miles.focus_minutes, f_rew_act], fw - stop_w - 8.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ACCENT_TEXT)
		var sf := M.draw_keycap(self, stop_r, "normal", _kstate.is_pressed("foc_stop"), _kstate.is_hovered("foc_stop"))
		M.draw_text(self, f, Vector2(sf.position.x, M.text_baseline_y(sf.position.y, sf.size.y, 12)), "结束", HORIZONTAL_ALIGNMENT_CENTER, sf.size.x, 12, M.COL_INK_DEEP)
		_right_hit_items.append({"id": "foc_stop", "kind": "focus_cancel", "rect_global": stop_r})
	else:
		var pill_y := fy + (22.0 if tight_rp else 26.0)
		var pill_h := 26.0 if tight_rp else 28.0
		var p_gap := 6.0
		var presets := IsleNookMilesScript.FOCUS_PRESET_ORDER
		var pw_p := floorf((fw - float(presets.size() - 1) * p_gap) / float(presets.size()))
		for pi in range(presets.size()):
			var pm := presets[pi]
			var cur_pw := pw_p if pi < presets.size() - 1 else (fx + fw - (fx + float(pi) * (pw_p + p_gap)))
			var pr_f := Rect2(fx + float(pi) * (pw_p + p_gap), pill_y, cur_pw, pill_h)
			var is_p_sel := (pm == pref_m)
			var pid_h := "foc_p_%d" % pm
			M._draw_round_box(self, pr_f, Color("#EAF6ED") if is_p_sel else (Color("#FFFBF0") if _kstate.is_hovered(pid_h) else Color("#F5EFE1")), Color("#549668") if is_p_sel else Color("#CFC4AE"), 1, 6)
			M.draw_text(self, f, Vector2(pr_f.position.x, M.text_baseline_y(pr_f.position.y, pill_h, 12)), "%d分" % pm, HORIZONTAL_ALIGNMENT_CENTER, cur_pw, 12, Color("#1D5232") if is_p_sel else M.COL_INK_DEEP)
			_right_hit_items.append({"id": pid_h, "kind": "focus_preset", "minutes": pm, "rect_global": pr_f})

		var start_h := 26.0 if tight_rp else 28.0
		var start_r := Rect2(fx, foc_r.end.y - start_h - (8.0 if tight_rp else 10.0), fw, start_h)
		var f_rew := nook_miles.get_focus_reward_for_minutes(pref_m) if nook_miles != null else 300
		var st_f := M.draw_keycap(self, start_r, "mint", _kstate.is_pressed("foc_start"), _kstate.is_hovered("foc_start"))
		M.draw_text(self, f, Vector2(st_f.position.x, M.text_baseline_y(st_f.position.y, st_f.size.y, 12)), "开启专注 · +%d 印记" % f_rew, HORIZONTAL_ALIGNMENT_CENTER, st_f.size.x, 12, M.COL_ON_INK)
		_right_hit_items.append({"id": "foc_start", "kind": "focus_start", "minutes": pref_m, "rect_global": start_r})

	# 3. Factual Passbook Overview Card (reclaims lower right-page space cleanly with live stats + direct tab jumps)
	var sum_y := roundf(foc_r.end.y + gap_sec)
	var sum_h := inner.end.y - sum_y
	if sum_h >= 84.0:
		var sum_r := Rect2(inner.position.x, sum_y, inner.size.x, sum_h)
		M.draw_cozy_card(self, sum_r, Color("#FFFDF7"), Color("#C9BEA7"), Color("#DFD5BF"), 2.0)
		var sx := sum_r.position.x + 10.0
		var sw := sum_r.size.x - 20.0
		var sy := sum_r.position.y + (8.0 if tight_rp else 10.0)
		var st_ic := M.get_duotone_icon("nook_stamp", 12, false)
		if st_ic != null:
			draw_texture(st_ic, Vector2(sx, sy + 2.0))
		M.draw_text(self, f, Vector2(sx + 16.0, sy + 12.0), "印记一览", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)

		var cur_miles_ov := wallet.miles if wallet != null else 0
		M.draw_text(self, f, Vector2(sx, sy + 12.0), "%s 印记" % IsleWalletScript.format_number(cur_miles_ov), HORIZONTAL_ALIGNMENT_RIGHT, sw, 12, Color("#246E44"))

		# Gather concrete factual counters
		var is_arr_ov := nook_miles != null and nook_miles.is_arrival_guide_active()
		var done_today_n := 0
		var total_today_n := 0
		if nook_miles != null:
			if is_arr_ov:
				total_today_n = db.arrival_guide_steps.size() if db != null else 6
				for ag_v in (db.arrival_guide_steps if db != null else []):
					if nook_miles.is_arrival_step_claimed(String((ag_v as Dictionary).get("id", ""))):
						done_today_n += 1
			else:
				total_today_n = nook_miles.active_plus_cards.size()
				for ci_ov in range(total_today_n):
					if nook_miles.is_plus_card_claimed(ci_ov):
						done_today_n += 1

		var vis_ms_ov := _cached_visible_milestones if not _cached_visible_milestones.is_empty() else (nook_miles.get_sorted_visible_milestones() if nook_miles != null else [])
		var total_tiers_ov := 0
		for ms_ov in vis_ms_ov:
			total_tiers_ov += ((ms_ov as Dictionary).get("tiers", []) as Array).size()

		var offers_ov := _get_visible_offers()
		var affordable_cnt := 0
		var unredeemed_cnt := 0
		for of_v in offers_ov:
			if not _is_offer_redeemed(of_v):
				unredeemed_cnt += 1
				if cur_miles_ov >= int(of_v.get("cost", 0)):
					affordable_cnt += 1

		var rows_ov: Array[Dictionary] = [
			{
				"k": "初到清单" if is_arr_ov else "今日随记",
				"v": ("%d / %d（可盖 %d）" % [done_today_n, total_today_n, _cached_claimable_today]) if _cached_claimable_today > 0 else ("%d / %d 已记" % [done_today_n, total_today_n]),
				"col": Color("#246E44") if _cached_claimable_today > 0 else M.COL_INK_DEEP,
			},
			{
				"k": "印章收藏",
				"v": ("%d / %d（可盖 %d）" % [total_stamps, total_tiers_ov, _cached_claimable_stamps]) if _cached_claimable_stamps > 0 else ("%d / %d 枚" % [total_stamps, total_tiers_ov]),
				"col": Color("#246E44") if _cached_claimable_stamps > 0 else M.COL_INK_DEEP,
			},
			{
				"k": "兑换柜台",
				"v": ("%d 项可立即兑换" % affordable_cnt) if affordable_cnt > 0 else ("%d 项待解锁" % unredeemed_cnt if unredeemed_cnt > 0 else "已全部解锁"),
				"col": Color("#C84B3E") if affordable_cnt > 0 else M.COL_SCREEN_DIM,
			},
		]

		var btn_h_ov := 24.0 if tight_rp else 26.0
		var btn_y_ov := sum_r.end.y - btn_h_ov - (8.0 if tight_rp else 10.0)
		var list_y0 := sy + (20.0 if tight_rp else 24.0)
		var list_h := btn_y_ov - 6.0 - list_y0
		var max_rows_fit := mini(rows_ov.size(), int(floorf(list_h / 20.0)))
		if max_rows_fit > 0 and list_h >= 24.0:
			var box_h := minf(list_h, float(max_rows_fit) * (22.0 if not tight_rp else 20.0) + 8.0)
			var box_r := Rect2(sx, list_y0, sw, box_h)
			M._draw_round_box(self, box_r, Color("#F5EFE0"), Color("#DDD3BE"), 1, 7)
			var r_step := (box_h - 6.0) / float(max_rows_fit)
			for ri_ov in range(max_rows_fit):
				var rd_ov := rows_ov[ri_ov]
				var ry_ov := box_r.position.y + 3.0 + float(ri_ov) * r_step
				var r_base := M.text_baseline_y(ry_ov, r_step, 12)
				var k_str := String(rd_ov["k"])
				var k_w := M.measure_text_px(k_str, 12)
				M.draw_text(self, f, Vector2(box_r.position.x + 8.0, r_base), k_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
				var v_str := M.fit_text_px(String(rd_ov["v"]), maxf(40.0, sw - k_w - 24.0), 12)
				M.draw_text(self, f, Vector2(box_r.position.x + 8.0, r_base), v_str, HORIZONTAL_ALIGNMENT_RIGHT, sw - 16.0, 12, rd_ov["col"] as Color)

		var gap_b := 6.0
		var half_w := floorf((sw - gap_b) * 0.5)
		var stamps_btn_r := Rect2(sx, btn_y_ov, half_w, btn_h_ov)
		var redeem_btn_r := Rect2(sx + half_w + gap_b, btn_y_ov, sw - half_w - gap_b, btn_h_ov)
		var st_tone := "mint" if _cached_claimable_stamps > 0 else "normal"
		var st_bf := M.draw_keycap(self, stamps_btn_r, st_tone, _kstate.is_pressed("ov_goto_stamps"), _kstate.is_hovered("ov_goto_stamps"))
		M.draw_text(self, f, Vector2(st_bf.position.x, M.text_baseline_y(st_bf.position.y, st_bf.size.y, 12)), "印章册", HORIZONTAL_ALIGNMENT_CENTER, st_bf.size.x, 12, M.COL_ON_INK if st_tone == "mint" else M.COL_INK_DEEP)
		_right_hit_items.append({"id": "ov_goto_stamps", "kind": "goto_tab", "tab": "stamps", "rect_global": stamps_btn_r})
		var rd_tone := "coral" if affordable_cnt > 0 else "normal"
		var rd_bf := M.draw_keycap(self, redeem_btn_r, rd_tone, _kstate.is_pressed("ov_goto_redeem"), _kstate.is_hovered("ov_goto_redeem"))
		M.draw_text(self, f, Vector2(rd_bf.position.x, M.text_baseline_y(rd_bf.position.y, rd_bf.size.y, 12)), "前往兑换", HORIZONTAL_ALIGNMENT_CENTER, rd_bf.size.x, 12, M.COL_HOT_INK if rd_tone == "coral" else M.COL_INK_DEEP)
		_right_hit_items.append({"id": "ov_goto_redeem", "kind": "goto_tab", "tab": "redeem", "rect_global": redeem_btn_r})


func _draw_right_stamp_inspector(f: Font, inner: Rect2) -> void:
	M.draw_cozy_card(self, inner, Color("#FFFDF7"), Color("#C9BEA7"), Color("#DFD5BF"), 2.5)
	if db == null or nook_miles == null:
		return
	var md := db.get_milestone(selected_stamp_id)
	if md.is_empty():
		var vis := _cached_visible_milestones if not _cached_visible_milestones.is_empty() else nook_miles.get_sorted_visible_milestones()
		if vis.is_empty():
			return
		md = vis[0]
	var mid := String(md.get("id", ""))
	var stat_k := String(md.get("stat", ""))
	var cur := nook_miles.get_stat(stat_k)
	var tiers: Array = md.get("tiers", []) as Array

	var cx := inner.position.x + 10.0
	var cy := inner.position.y + 8.0
	var cw := inner.size.x - 20.0

	var fr_r := Rect2(cx, cy, 34.0, 34.0)
	M._draw_round_box(self, fr_r, Color("#F6F0E2"), Color("#CFC3AC"), 1, 8)
	var ic := M.get_duotone_icon(String(md.get("icon", "nook_stamp")), 24, false)
	if ic != null:
		draw_texture(ic, Vector2(fr_r.position.x + 5.0, fr_r.position.y + 5.0))

	M.draw_text(self, f, Vector2(fr_r.end.x + 8.0, cy + 13.0), M.fit_text_px(String(md.get("name", "")), cw - 42.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
	var foot_s := ("当前累计：%s G" % IsleWalletScript.format_number(cur)) if stat_k == "bells_earned" else ("当前累计：%s" % IsleWalletScript.format_number(cur))
	M.draw_text(self, f, Vector2(fr_r.end.x + 8.0, cy + 29.0), M.fit_text_px(foot_s, cw - 42.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("#246E44") if cur > 0 else M.COL_SCREEN_DIM)

	var desc_end_y := _draw_wrapped_lines(self, f, cx, fr_r.end.y + 6.0, cw, String(md.get("desc", "")), 3, 15.0, M.COL_SCREEN_DIM)

	var tier_n := mini(5, tiers.size())
	var claim_ti := -1
	for ti_chk in range(tier_n):
		if nook_miles.can_claim_tier(mid, ti_chk):
			claim_ti = ti_chk
			break
	var all_claimed := nook_miles.is_all_tiers_claimed(mid)
	var has_bottom_bar := (claim_ti >= 0) or all_claimed

	var bot_r := Rect2(cx, inner.end.y - 34.0, cw, 26.0)
	var row_y := desc_end_y + 8.0
	var row_gap := 5.0
	var rows_limit_y := (bot_r.position.y - 6.0) if has_bottom_bar else (inner.end.y - 10.0)
	var avail_rows_h := maxf(24.0, rows_limit_y - row_y)
	var row_h := clampf(floorf((avail_rows_h - float(maxi(0, tier_n - 1)) * row_gap) / float(maxi(1, tier_n))), 20.0, 30.0)
	const ROW_NUMS: Array[String] = ["一", "二", "三", "四", "五"]
	for ti in range(tier_n):
		var td: Dictionary = tiers[ti] as Dictionary
		var tgt_v := maxi(1, int(td.get("target", 1)))
		var rew := int(td.get("reward", 300))
		var claimed := nook_miles.is_tier_claimed(mid, ti)
		var rdy := nook_miles.can_claim_tier(mid, ti)
		var rr := Rect2(cx, row_y + float(ti) * (row_h + row_gap), cw, row_h)
		if rr.end.y > rows_limit_y + 1.0:
			break
		M._draw_round_box(self, rr, Color("#EAF8EE") if rdy else Color("#F6F0E2"), Color("#549668") if rdy else Color("#DCD3BF"), 1, 5)
		var badge_r := Rect2(rr.position.x + 5.0, roundf(rr.position.y + (row_h - 16.0) * 0.5), 18.0, 16.0)
		var badge_bg := Color("#D6F0DD") if rdy else (STAMP_BG_COLORS[ti % STAMP_BG_COLORS.size()] if claimed else Color("#EAE2D1"))
		var badge_bd := Color("#549668") if rdy else (STAMP_COLORS[ti % STAMP_COLORS.size()] if claimed else Color("#C9BEA7"))
		M._draw_round_box(self, badge_r, badge_bg, badge_bd, 1, 4)
		var r_num := ROW_NUMS[ti] if ti < ROW_NUMS.size() else str(ti + 1)
		M.draw_text(self, f, Vector2(badge_r.position.x, M.text_baseline_y(badge_r.position.y, 16.0, 12)), r_num, HORIZONTAL_ALIGNMENT_CENTER, 18.0, 12, badge_bd if claimed else M.COL_INK_DEEP)

		var tgt_s := ("达 %s G" % IsleWalletScript.format_number(tgt_v)) if stat_k == "bells_earned" else ("达 %s" % IsleWalletScript.format_number(tgt_v))
		var tgt_x := badge_r.end.x + 5.0
		var tgt_w := M.measure_text_px(tgt_s, 12)
		var tgt_col := Color("#246E44") if (claimed or rdy or cur >= tgt_v) else M.COL_PRINT
		M.draw_text(self, f, Vector2(tgt_x, M.text_baseline_y(rr.position.y, row_h, 12)), tgt_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, tgt_col)

		var title_pair := "%s%s" % [String(td.get("prefix", "")), String(td.get("suffix", ""))]
		var right_s := ("印 %s" % _short_claim_date(nook_miles.get_tier_claim_date(mid, ti))) if claimed else "+%s" % IsleWalletScript.format_number(rew)
		var rw_t := M.measure_text_px(right_s, 12) + 6.0
		var title_x := tgt_x + tgt_w + 6.0
		var title_w := maxf(32.0, rr.end.x - rw_t - 6.0 - title_x)
		M.draw_text(self, f, Vector2(title_x, M.text_baseline_y(rr.position.y, row_h, 12)), M.fit_text_px(title_pair, title_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
		M.draw_text(self, f, Vector2(rr.end.x - rw_t - 4.0, M.text_baseline_y(rr.position.y, row_h, 12)), right_s, HORIZONTAL_ALIGNMENT_RIGHT, rw_t, 12, Color("#3B827E") if claimed else M.COL_INK_DEEP)

	if claim_ti >= 0:
		var c_rew := int((tiers[claim_ti] as Dictionary).get("reward", 300))
		var bid := "insp_claim_%s" % mid
		var bf := M.draw_keycap(self, bot_r, "mint", _kstate.is_pressed(bid), _kstate.is_hovered(bid))
		M.draw_text(self, f, Vector2(bf.position.x, M.text_baseline_y(bf.position.y, bf.size.y, 12)), "盖章 +%d 印记" % c_rew, HORIZONTAL_ALIGNMENT_CENTER, bf.size.x, 12, M.COL_ON_INK)
		_right_hit_items.append({"id": bid, "kind": "claim_stamp", "mid": mid, "tier": claim_ti, "rect_global": bot_r})
	elif all_claimed:
		M.draw_badge_pill(self, bot_r, "check", "已全部集齐", Color("#EDF6EE"), Color("#A9D2B2"), M.COL_ACCENT_TEXT)


func _offer_unlocked_next_step(o: Dictionary) -> String:
	var kind := String(o.get("kind", ""))
	match kind:
		"harbor_pass":
			return "在码头水上航站出发"
		"cooking_unlock":
			return "在料理灶台制作"
		"pocket_upgrade":
			return "口袋已扩容"
		"reaction_pack":
			return "在动作轮盘使用"
		"recipe", "recipe_pack":
			return "在工作台查看制作"
		"terraform_permit", "terraform_permit_pack":
			return "在岛屿改造中使用"
	var oid := String(o.get("id", ""))
	if oid.find("chef") >= 0 or oid.find("cook") >= 0:
		return "在料理灶台制作"
	if oid.find("pocket") >= 0:
		return "口袋已扩容"
	if oid.find("diy") >= 0 or oid.find("recipe") >= 0:
		return "在工作台查看制作"
	return "已永久解锁生效"


func _draw_right_redeem_counter(f: Font, inner: Rect2) -> void:
	M.draw_cozy_card(self, inner, Color("#FFFDF7"), Color("#C9BEA7"), Color("#DFD5BF"), 2.5)
	var offers := _get_visible_offers()
	if offers.is_empty():
		return
	var sel: Dictionary = offers[0]
	for o in offers:
		if String(o.get("id", "")) == selected_offer_id:
			sel = o
			break
	var oid := String(sel.get("id", ""))
	var done := _is_offer_redeemed(sel)
	var cost := int(sel.get("cost", 0))
	var cur_m := wallet.miles if wallet != null else 0
	var can_afford := (cur_m >= cost and not done)

	var cx := inner.position.x + 12.0
	var cw := inner.size.x - 24.0
	var cy := inner.position.y + 10.0

	var tag_s := "永久解锁" if bool(sel.get("once", false)) else "常备补给"
	var tw := M.measure_text_px(tag_s, 12) + 14.0
	var tr := Rect2(roundf(cx + (cw - tw) * 0.5), cy, tw, 18.0)
	M._draw_round_box(self, tr, Color("#EDE5D4"), Color("#D6CCB7"), 1, 5)
	M.draw_text(self, f, Vector2(tr.position.x, M.text_baseline_y(tr.position.y, 18.0, 12)), tag_s, HORIZONTAL_ALIGNMENT_CENTER, tw, 12, M.COL_PRINT)

	var bub_sz := 48.0 if inner.size.y < 290.0 else 56.0
	var bub_r := Rect2(roundf(cx + (cw - bub_sz) * 0.5), tr.end.y + 8.0, bub_sz, bub_sz)
	M._draw_round_box(self, bub_r, Color("#F6F0E2"), Color("#D5CAB4"), 1, 10)
	var vis := _offer_icon_and_thumb(sel)
	var th: Texture2D = vis["thumb"] as Texture2D
	if th != null:
		M.draw_pixel_thumb(self, th, Rect2(bub_r.position.x + 4.0, bub_r.position.y + 4.0, bub_sz - 8.0, bub_sz - 8.0))
	else:
		var ic := M.get_duotone_icon(String(vis["icon"]), 24, false)
		if ic != null:
			draw_texture(ic, Vector2(roundf(bub_r.position.x + (bub_sz - 24.0) * 0.5), roundf(bub_r.position.y + (bub_sz - 24.0) * 0.5)))

	var name_end_y := _draw_wrapped_lines(self, f, cx, bub_r.end.y + 6.0, cw, _short_offer_name(String(sel.get("name", ""))), 2, 15.0, M.COL_INK_DEEP, HORIZONTAL_ALIGNMENT_CENTER)
	var spec_end_y := _draw_wrapped_lines(self, f, cx, name_end_y + 2.0, cw, _offer_spec_line(sel), 2, 14.0, M.COL_SCREEN_DIM, HORIZONTAL_ALIGNMENT_CENTER)

	var info_y := spec_end_y + 8.0
	var info_r := Rect2(cx, info_y, cw, 44.0)
	if info_r.end.y < inner.end.y - 40.0:
		M._draw_round_box(self, info_r, Color("#F5EFE0"), Color("#DDD3BE"), 1, 7)
		if done:
			M.draw_text(self, f, Vector2(info_r.position.x + 8.0, info_r.position.y + 16.0), "当前状态", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
			M.draw_text(self, f, Vector2(info_r.position.x + 8.0, info_r.position.y + 16.0), "已永久解锁", HORIZONTAL_ALIGNMENT_RIGHT, cw - 16.0, 12, Color("#246E44"))
			M.draw_text(self, f, Vector2(info_r.position.x + 8.0, info_r.position.y + 34.0), "下一步", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
			M.draw_text(self, f, Vector2(info_r.position.x + 8.0, info_r.position.y + 34.0), M.fit_text_px(_offer_unlocked_next_step(sel), cw - 68.0, 12), HORIZONTAL_ALIGNMENT_RIGHT, cw - 16.0, 12, M.COL_INK_DEEP)
		else:
			M.draw_text(self, f, Vector2(info_r.position.x + 8.0, info_r.position.y + 16.0), "所需印记", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
			M.draw_text(self, f, Vector2(info_r.position.x + 8.0, info_r.position.y + 16.0), "%s 印记" % IsleWalletScript.format_number(cost), HORIZONTAL_ALIGNMENT_RIGHT, cw - 16.0, 12, M.COL_INK_DEEP)
			var rem_lbl := "兑后剩余" if cur_m >= cost else "目前还差"
			var rem_col := Color("#246E44") if cur_m >= cost else Color("#C84B3E")
			M.draw_text(self, f, Vector2(info_r.position.x + 8.0, info_r.position.y + 34.0), rem_lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
			M.draw_text(self, f, Vector2(info_r.position.x + 8.0, info_r.position.y + 34.0), "%s 印记" % IsleWalletScript.format_number(absi(cur_m - cost)), HORIZONTAL_ALIGNMENT_RIGHT, cw - 16.0, 12, rem_col)

	var buy_r := Rect2(cx, inner.end.y - 34.0, cw, 26.0)
	if done:
		M.draw_badge_pill(self, buy_r, "check", "已收入囊中", Color("#EDF6EE"), Color("#A9D2B2"), M.COL_ACCENT_TEXT)
	elif can_afford:
		var bid := "buy_of_%s" % oid
		var bf := M.draw_keycap(self, buy_r, "coral", _kstate.is_pressed(bid), _kstate.is_hovered(bid))
		M.draw_text(self, f, Vector2(bf.position.x, M.text_baseline_y(bf.position.y, bf.size.y, 12)), "立即兑换 · %s 印记" % IsleWalletScript.format_number(cost), HORIZONTAL_ALIGNMENT_CENTER, bf.size.x, 12, M.COL_HOT_INK)
		_right_hit_items.append({"id": bid, "kind": "redeem_offer", "offer_id": oid, "rect_global": buy_r})
	else:
		M.draw_badge_pill(self, buy_r, "nook_stamp", "还差 %s 印记" % IsleWalletScript.format_number(maxi(0, cost - cur_m)), Color("#EFE9DC"), Color("#D6CCB7"), M.COL_SCREEN_DIM)


func _draw_compact_footer(f: Font) -> void:
	M._draw_round_box(self, _compact_footer_rect, Color("#F5EFE0"), Color("#7C7261"), 1, 7)
	var pad_x := _compact_footer_rect.position.x + 8.0
	var cy := _compact_footer_rect.position.y
	var ch := _compact_footer_rect.size.y
	var avail_w := _compact_footer_rect.size.x - 16.0

	if active_tab == "today" and nook_miles != null:
		var f_act := nook_miles.focus_active
		var pm := nook_miles.preferred_focus_minutes
		var rew := nook_miles.get_focus_reward_for_minutes(nook_miles.focus_minutes if f_act else pm)
		var btn_r := Rect2(_compact_footer_rect.end.x - 84.0, cy + 6.0, 76.0, ch - 12.0)
		var clk_ic := M.get_duotone_icon("clock", 12, false)
		var tx_f := pad_x
		if clk_ic != null:
			draw_texture(clk_ic, Vector2(tx_f, roundf(cy + (ch - 12.0) * 0.5)))
			tx_f += 16.0
		var txt := ("专注中 %s · +%d 印记" % [nook_miles.format_focus_mm_ss(), rew]) if f_act else ("番茄专注 %d分 · +%d 印记" % [pm, rew])
		M.draw_text(self, f, Vector2(tx_f, M.text_baseline_y(cy, ch, 12)), M.fit_text_px(txt, btn_r.position.x - tx_f - 8.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("#246E44") if f_act else M.COL_INK_DEEP)
		if not f_act:
			_right_hit_items.append({"id": "c_foc_cycle", "kind": "focus_cycle_preset", "rect_global": Rect2(pad_x, cy, btn_r.position.x - pad_x - 4.0, ch)})
		var bf := M.draw_keycap(self, btn_r, "normal" if f_act else "mint", false, _kstate.is_hovered("c_foc_act"))
		M.draw_text(self, f, Vector2(bf.position.x, M.text_baseline_y(bf.position.y, bf.size.y, 12)), "结束" if f_act else "开启专注", HORIZONTAL_ALIGNMENT_CENTER, bf.size.x, 12, M.COL_INK_DEEP if f_act else M.COL_ON_INK)
		_right_hit_items.append({"id": "c_foc_act", "kind": "focus_cancel" if f_act else "focus_start", "minutes": pm, "rect_global": btn_r})
	elif active_tab == "stamps" and db != null and nook_miles != null:
		var md := db.get_milestone(selected_stamp_id)
		if md.is_empty():
			return
		var mid := String(md.get("id", ""))
		var tiers: Array = md.get("tiers", []) as Array
		var claim_ti := -1
		for ti in range(tiers.size()):
			if nook_miles.can_claim_tier(mid, ti):
				claim_ti = ti
				break
		if claim_ti >= 0:
			var rew := int((tiers[claim_ti] as Dictionary).get("reward", 300))
			var btn_r := Rect2(_compact_footer_rect.end.x - 84.0, cy + 6.0, 76.0, ch - 12.0)
			M.draw_text(self, f, Vector2(pad_x, M.text_baseline_y(cy, ch, 12)), M.fit_text_px("%s · %s" % [String(md.get("name", "")), String(md.get("desc", ""))], btn_r.position.x - pad_x - 8.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
			var bf := M.draw_keycap(self, btn_r, "mint", false, _kstate.is_hovered("c_stamp"))
			M.draw_text(self, f, Vector2(bf.position.x, M.text_baseline_y(bf.position.y, bf.size.y, 12)), "盖 +%d" % rew, HORIZONTAL_ALIGNMENT_CENTER, bf.size.x, 12, M.COL_ON_INK)
			_right_hit_items.append({"id": "c_stamp", "kind": "claim_stamp", "mid": mid, "tier": claim_ti, "rect_global": btn_r})
		else:
			M.draw_text(self, f, Vector2(pad_x, M.text_baseline_y(cy, ch, 12)), M.fit_text_px("%s：%s" % [String(md.get("name", "")), String(md.get("desc", ""))], avail_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
	elif active_tab == "redeem":
		var offers := _get_visible_offers()
		if offers.is_empty():
			return
		var sel: Dictionary = offers[0]
		for o in offers:
			if String(o.get("id", "")) == selected_offer_id:
				sel = o
				break
		var oid := String(sel.get("id", ""))
		var done := _is_offer_redeemed(sel)
		var cost := int(sel.get("cost", 0))
		var cur_m := wallet.miles if wallet != null else 0
		var btn_r := Rect2(_compact_footer_rect.end.x - 82.0, cy + 6.0, 74.0, ch - 12.0)
		M.draw_text(self, f, Vector2(pad_x, M.text_baseline_y(cy, ch, 12)), M.fit_text_px("%s · %s" % [_short_offer_name(String(sel.get("name", ""))), _offer_spec_line(sel)], btn_r.position.x - pad_x - 8.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
		if not done and cur_m >= cost:
			var bf := M.draw_keycap(self, btn_r, "coral", false, _kstate.is_hovered("c_buy"))
			M.draw_text(self, f, Vector2(bf.position.x, M.text_baseline_y(bf.position.y, bf.size.y, 12)), "兑换", HORIZONTAL_ALIGNMENT_CENTER, bf.size.x, 12, M.COL_HOT_INK)
			_right_hit_items.append({"id": "c_buy", "kind": "redeem_offer", "offer_id": oid, "rect_global": btn_r})
		else:
			M.draw_text(self, f, Vector2(btn_r.position.x, M.text_baseline_y(cy, ch, 12)), "已收入" if done else "%s 印记" % IsleWalletScript.format_number(cost), HORIZONTAL_ALIGNMENT_RIGHT, btn_r.size.x, 12, M.COL_SCREEN_DIM)
