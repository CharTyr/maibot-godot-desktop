extends Control
class_name IsleHomeModal
## MaiValley Rounded Millennium × Nintendo Player Home Hub (我的家).
## 3-Tier responsive (Desktop 660x414+, Wide-Short 640x360, Compact 540x360),
## tactile M.KeycapState, crisp integer 12px/24px pixel typography, zero tofu glyphs.
## - Tab 1: 居家仓库 (5 labeled category filters on desktop/wide, dual storage/pocket grids, [sofa 3D 布置])
## - Tab 2: 冰箱 (perishable freshness jewel indicators, quick deposit/withdraw)
## - Tab 3: 改建 (proportional room blueprint, live area readout, renovation studio CTA, independent storage expansion)

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")
const IsleHomeScript = preload("res://scripts/isle/facilities/isle_home.gd")
const IsleOnboardingScript = preload("res://scripts/isle/facilities/isle_onboarding.gd")
const IsleFoodEcologyScript = preload("res://scripts/isle/activities/isle_food_ecology.gd")
const IsleHouseBlueprintScript = preload("res://scripts/isle/facilities/isle_house_blueprint.gd")
const IsleHomesteadStorageScript = preload("res://scripts/isle/facilities/isle_homestead_storage.gd")

signal upgrade_home_requested()
signal upgrade_storage_requested()
signal deposit_slot_requested(pocket_slot: int)
signal withdraw_storage_requested(storage_idx: int)
signal deposit_fridge_requested(pocket_slot: int)
signal withdraw_fridge_requested(fridge_idx: int)
signal enter_interior_decor_requested()
signal set_roof_color_requested(roof_color: String)
signal open_renovation_requested(initial_tab: String)
signal closed()

const TABS: Array[Dictionary] = [
	{"id": "storage", "label": "仓库", "short": "仓库", "icon": "package"},
	{"id": "fridge", "label": "冰箱", "short": "冰箱", "icon": "cooking_pot"},
	{"id": "upgrade", "label": "改建", "short": "改建", "icon": "house_edit"},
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
var thumb_baker: Variant = null
var tile_map: Variant = null
var clock: Variant = null
var kernel: Variant = null
var homes_store: Variant = null
var residents_store: Variant = null
var bound_actor_cid: String = "clover"

var is_open: bool = false
var _tab: String = "storage"
var _fs_anim_t: float = 1.0
var _storage_filter: String = "all"
var _depositor_filter: String = "all"
var _storage_page: int = 0
var _pocket_page: int = 0
var _storage_total_pages: int = 1
var _pocket_total_pages: int = 1
var _selected_storage_idx: int = -1
var _selected_group_key: String = ""
var _selected_snapshot: Dictionary = {}
var _selected_pocket_idx: int = -1
var _selected_pocket_fp: String = ""
var _tier: int = M.TIER_DESKTOP
var _is_compact: bool = false
var _kstate: M.KeycapState = M.KeycapState.new()
var _pockets_has_peek: int = -1
var _layout_dirty: bool = true
var _layout_vp_size: Vector2 = Vector2(-1.0, -1.0)
var _cached_sig: String = ""
var _cached_bp: Dictionary = {}
var _cached_bp_area: int = 0

var _panel_rect: Rect2 = Rect2()
var _close_rect: Rect2 = Rect2()
var _tab_rects: Array[Rect2] = []
var _filter_rects: Array[Rect2] = []
var _depositor_filter_rect: Rect2 = Rect2()
var _all_storage_entries: Array[Dictionary] = []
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
	set_process(false)
	if not resized.is_connected(_on_resized):
		resized.connect(_on_resized)


func _on_resized() -> void:
	if is_open:
		_layout_dirty = true
		_compute_layout()
		queue_redraw()


func setup(p_db: IsleContentDBScript, p_pockets: IslePocketsScript, p_wallet: IsleWalletScript, p_home: IsleHomeScript, p_onb: IsleOnboardingScript, p_baker: Variant = null, p_tile_map: Variant = null, p_clock: Variant = null) -> void:
	db = p_db
	pockets = p_pockets
	_pockets_has_peek = -1
	wallet = p_wallet
	home = p_home
	onboarding = p_onb
	thumb_baker = p_baker
	if p_tile_map != null:
		tile_map = p_tile_map
	if p_clock != null:
		clock = p_clock


func set_world_context(p_tile_map: Variant = null, p_clock: Variant = null) -> void:
	if p_tile_map != null:
		tile_map = p_tile_map
	if p_clock != null:
		clock = p_clock


func set_shared_context(p_kernel: Variant, p_homes_store: Variant = null, p_residents_store: Variant = null, p_actor_cid: String = "") -> void:
	kernel = p_kernel
	if p_homes_store != null:
		homes_store = p_homes_store
	elif p_kernel != null and p_kernel.get("homes") != null:
		homes_store = p_kernel.get("homes")
	if p_residents_store != null:
		residents_store = p_residents_store
	elif p_kernel != null and p_kernel.get("residents") != null:
		residents_store = p_kernel.get("residents")
	var clean_cid := p_actor_cid.strip_edges().to_lower()
	bound_actor_cid = clean_cid if not clean_cid.is_empty() else "clover"
	_layout_dirty = true


func _resolve_shared_homes() -> Array:
	var store_ref: Variant = homes_store
	if store_ref == null and kernel != null and kernel.get("homes") != null:
		store_ref = kernel.get("homes")
	return IsleHomesteadStorageScript.collect_player_homes(store_ref, home)


func _can_manage_bound_home() -> bool:
	if kernel != null and kernel.has_method("can_actor_manage_home"):
		var thid := home.bound_home_id if (home != null and not home.bound_home_id.is_empty()) else "home_clover"
		return bool(kernel.call("can_actor_manage_home", bound_actor_cid, thid))
	return true


func _show_toast(msg: String) -> void:
	if kernel != null and kernel.get("ui_root") != null and kernel.ui_root.has_method("show_toast"):
		kernel.ui_root.call("show_toast", msg)


func _resident_label_for_cid(cid: String) -> String:
	var key := cid.strip_edges().to_lower()
	if kernel != null and kernel.has_method("get_resident_display_name"):
		var knm := String(kernel.call("get_resident_display_name", key)).strip_edges()
		if not knm.is_empty():
			return knm
	if key == "clover":
		if onboarding != null and not String(onboarding.player_name).strip_edges().is_empty():
			return String(onboarding.player_name).strip_edges()
		return "麦麦"
	if key == "starter_uchi":
		if db != null and db.has_method("get_npc_name"):
			var pnm := String(db.call("get_npc_name", key)).strip_edges()
			if not pnm.is_empty():
				return pnm
		return "搭档"
	var rs_ref: Variant = residents_store
	if rs_ref == null and kernel != null and kernel.get("residents") != null:
		rs_ref = kernel.get("residents")
	if rs_ref != null and rs_ref.has_method("get_resident"):
		var st_r: Variant = rs_ref.call("get_resident", key)
		if st_r != null:
			var rnm := String(st_r.get("display_name")).strip_edges()
			if not rnm.is_empty():
				return rnm
	return key


func _get_depositor_filter_options() -> Array[Dictionary]:
	var opts: Array[Dictionary] = [{"id": "all", "label": "全部"}]
	var seen: Dictionary = {"all": true, "untagged": true}
	var rs_ref: Variant = residents_store
	if rs_ref == null and kernel != null and kernel.get("residents") != null:
		rs_ref = kernel.get("residents")
	if rs_ref != null and rs_ref.has_method("list_resident_ids"):
		for cid_v in (rs_ref.call("list_resident_ids") as Array):
			var cid := String(cid_v).strip_edges().to_lower()
			if not cid.is_empty() and not seen.has(cid):
				seen[cid] = true
				opts.append({"id": cid, "label": _resident_label_for_cid(cid)})
	else:
		for dep_cid in IsleHomesteadStorageScript.collect_present_depositors(_resolve_shared_homes()):
			if not dep_cid.is_empty() and not seen.has(dep_cid):
				seen[dep_cid] = true
				opts.append({"id": dep_cid, "label": _resident_label_for_cid(dep_cid)})
	opts.append({"id": "untagged", "label": "未标记"})
	return opts


func _depositor_filter_label() -> String:
	var opts := _get_depositor_filter_options()
	for opt in opts:
		if String(opt["id"]) == _depositor_filter:
			if _depositor_filter == "all":
				return "来源:全部"
			return String(opt["label"])
	return "来源:全部"


func set_depositor_filter(filter_id: String) -> void:
	var clean := filter_id.strip_edges().to_lower()
	if clean.is_empty():
		clean = "all"
	_depositor_filter = clean
	_storage_page = 0
	_set_selected_storage(-1)
	_layout_dirty = true
	if is_open:
		_compute_layout()
		queue_redraw()


func cycle_depositor_filter() -> String:
	var opts := _get_depositor_filter_options()
	var cur_i := 0
	for i in range(opts.size()):
		if String(opts[i]["id"]) == _depositor_filter:
			cur_i = i
			break
	var next_i := (cur_i + 1) % maxi(1, opts.size())
	var next_id := String(opts[next_i]["id"])
	set_depositor_filter(next_id)
	return next_id


func get_depositor_filter() -> String:
	return _depositor_filter


func _build_entry_expected_snapshot(entry: Dictionary) -> Dictionary:
	var slot_d: Dictionary = entry.get("slot", {}) as Dictionary if (entry.get("slot") is Dictionary) else {}
	var iid := String(entry.get("id", slot_d.get("id", "")))
	var var_s := String(entry.get("variant", slot_d.get("variant", "")))
	var is_locked := bool(entry.get("locked", IsleHomesteadStorageScript._is_entry_locked(slot_d)))
	var is_gift := bool(entry.get("harbor_gift", IslePocketsScript.is_harbor_gift_slot(slot_d)))
	var dna_s := String(entry.get("dish_dna", IsleHomesteadStorageScript.extract_slot_dish_dna(slot_d)))
	var deps: Array = entry.get("depositors", []) as Array if (entry.get("depositors") is Array) else []
	var dep_single := String(deps[0]) if (deps.size() == 1 and not bool(entry.get("has_untagged", false))) else ""
	var fp := String(entry.get("fingerprint", IsleHomesteadStorageScript.slot_identity_fingerprint(slot_d, db)))
	return {
		"id": iid,
		"variant": var_s,
		"locked": is_locked,
		"harbor_gift": is_gift,
		"dish_dna": dna_s,
		"deposited_by": dep_single,
		"filter_depositor": _depositor_filter,
		"fingerprint": fp,
	}


func _set_selected_storage(idx: int) -> void:
	if idx < 0 or idx >= _all_storage_entries.size():
		_selected_storage_idx = -1
		_selected_group_key = ""
		_selected_snapshot = {}
		return
	_selected_storage_idx = idx
	var ent := _all_storage_entries[idx]
	_selected_group_key = String(ent.get("key", ""))
	_selected_snapshot = _build_entry_expected_snapshot(ent)


func _set_selected_storage_from_entry(idx: int, entry: Dictionary) -> void:
	if entry.is_empty():
		_set_selected_storage(idx)
		return
	_selected_storage_idx = idx
	_selected_group_key = String(entry.get("key", ""))
	_selected_snapshot = _build_entry_expected_snapshot(entry)


func _entry_matches_selection(ent: Dictionary, gkey: String, snap: Dictionary) -> bool:
	if ent.is_empty():
		return false
	if not gkey.is_empty() and String(ent.get("key", "")) == gkey:
		return true
	if snap.is_empty():
		return false
	var slot_d: Dictionary = ent.get("slot", {}) as Dictionary if (ent.get("slot") is Dictionary) else {}
	if String(ent.get("id", slot_d.get("id", ""))) != String(snap.get("id", "")):
		return false
	if String(ent.get("variant", slot_d.get("variant", ""))) != String(snap.get("variant", "")):
		return false
	if bool(ent.get("locked", IsleHomesteadStorageScript._is_entry_locked(slot_d))) != bool(snap.get("locked", false)):
		return false
	if bool(ent.get("harbor_gift", IslePocketsScript.is_harbor_gift_slot(slot_d))) != bool(snap.get("harbor_gift", false)):
		return false
	if String(ent.get("dish_dna", IsleHomesteadStorageScript.extract_slot_dish_dna(slot_d))) != String(snap.get("dish_dna", "")):
		return false
	var snap_fp := String(snap.get("fingerprint", ""))
	if not snap_fp.is_empty():
		var ent_fp := String(ent.get("fingerprint", IsleHomesteadStorageScript.slot_identity_fingerprint(slot_d, db)))
		if ent_fp != snap_fp:
			return false
	return true


func _entry_click_fingerprint(entry: Dictionary) -> String:
	if entry.is_empty():
		return ""
	var slot_d: Dictionary = entry.get("slot", {}) as Dictionary if (entry.get("slot") is Dictionary) else {}
	return String(entry.get("fingerprint", IsleHomesteadStorageScript.slot_identity_fingerprint(slot_d, db)))


func _second_click_hits_same_storage(idx: int, entry: Dictionary) -> bool:
	## A follow-up click only confirms the withdrawal when it lands on the same item identity the
	## first click selected; if stock re-flowed into that card in between, it only re-selects.
	if _selected_storage_idx != idx or _selected_snapshot.is_empty():
		return false
	var want := String(_selected_snapshot.get("fingerprint", ""))
	return not want.is_empty() and _entry_click_fingerprint(entry) == want


func _pocket_card_fingerprint(pc: Dictionary) -> String:
	var sd: Dictionary = pc.get("slot", {}) as Dictionary if (pc.get("slot") is Dictionary) else {}
	return IsleHomesteadStorageScript.slot_identity_fingerprint(sd, db)


func _find_matching_entry_idx(gkey: String, snap: Dictionary) -> int:
	if gkey.is_empty() and snap.is_empty():
		return -1
	if not gkey.is_empty():
		for i in range(_all_storage_entries.size()):
			if String(_all_storage_entries[i].get("key", "")) == gkey:
				return i
	for i in range(_all_storage_entries.size()):
		if _entry_matches_selection(_all_storage_entries[i], gkey, snap):
			return i
	return -1


func _enrich_shared_entry(raw_entry: Dictionary, shared_homes: Array, expected_override: Dictionary = {}) -> Dictionary:
	var out := raw_entry.duplicate(false)
	out["homes"] = shared_homes
	var exp := expected_override.duplicate(true) if not expected_override.is_empty() else _build_entry_expected_snapshot(raw_entry)
	exp["filter_depositor"] = _depositor_filter
	out["expected"] = exp
	return out


func _try_emit_withdraw(is_fr: bool, target_idx: int) -> bool:
	var prev_key := _selected_group_key
	var prev_snap := _selected_snapshot.duplicate(true)
	if _cached_sig != _data_signature():
		_compute_layout()
	if not prev_key.is_empty() or not prev_snap.is_empty():
		var matched_idx := -1
		if _selected_storage_idx >= 0 and _selected_storage_idx < _all_storage_entries.size() and _entry_matches_selection(_all_storage_entries[_selected_storage_idx], prev_key, prev_snap):
			matched_idx = _selected_storage_idx
		else:
			matched_idx = _find_matching_entry_idx(prev_key, prev_snap)
		if matched_idx < 0:
			_set_selected_storage(-1)
			_layout_dirty = true
			_compute_layout()
			queue_redraw()
			_show_toast("库存已变动")
			return false
		_set_selected_storage(matched_idx)
		target_idx = matched_idx
	var ent := get_shared_storage_entry(target_idx)
	if ent.is_empty():
		return false
	if is_fr:
		withdraw_fridge_requested.emit(target_idx)
	else:
		withdraw_storage_requested.emit(target_idx)
	_set_selected_storage(-1)
	return true


func get_shared_storage_entry(entry_idx: int) -> Dictionary:
	var shared_homes := _resolve_shared_homes()
	var has_sel := (not _selected_group_key.is_empty()) or (not _selected_snapshot.is_empty())
	if has_sel:
		if entry_idx >= 0 and entry_idx < _all_storage_entries.size() and _entry_matches_selection(_all_storage_entries[entry_idx], _selected_group_key, _selected_snapshot):
			return _enrich_shared_entry(_all_storage_entries[entry_idx], shared_homes, _selected_snapshot)
		var matched_idx := _find_matching_entry_idx(_selected_group_key, _selected_snapshot)
		if matched_idx >= 0:
			return _enrich_shared_entry(_all_storage_entries[matched_idx], shared_homes, _selected_snapshot)
		_set_selected_storage(-1)
		_layout_dirty = true
		_compute_layout()
		queue_redraw()
		_show_toast("库存已变动")
		return {}
	if entry_idx < 0 or entry_idx >= _all_storage_entries.size():
		return {}
	return _enrich_shared_entry(_all_storage_entries[entry_idx], shared_homes)


func get_visible_storage_entries() -> Array[Dictionary]:
	return _all_storage_entries.duplicate()


func _peek_slot(idx: int) -> Dictionary:
	if pockets == null:
		return {}
	if _pockets_has_peek < 0:
		_pockets_has_peek = 1 if pockets.has_method("peek_slot") else 0
	if _pockets_has_peek == 1:
		return pockets.call("peek_slot", idx) as Dictionary
	return pockets.get_slot(idx)


static func _calc_pag_rects(r: Rect2, total_pages: int, compact: bool) -> Dictionary:
	if total_pages <= 1:
		return {"prev_rect": Rect2(), "mid_rect": Rect2(), "next_rect": Rect2()}
	var btn_w := 22.0 if compact else 28.0
	var mid_w := 48.0 if compact else 58.0
	var total_w := btn_w * 2.0 + mid_w + 8.0
	var x0 := roundf(r.position.x + (r.size.x - total_w) * 0.5)
	var y0 := roundf(r.position.y)
	var h := roundf(r.size.y)
	return {
		"prev_rect": Rect2(x0, y0, btn_w, h),
		"mid_rect": Rect2(x0 + btn_w + 4.0, y0, mid_w, h),
		"next_rect": Rect2(x0 + btn_w + 4.0 + mid_w + 4.0, y0, btn_w, h),
	}


func _data_signature() -> String:
	var shared_homes := _resolve_shared_homes()
	var s_sz := IsleHomesteadStorageScript.get_total_storage_used(shared_homes)
	var s_cap := IsleHomesteadStorageScript.get_total_storage_capacity(shared_homes)
	var f_sz := IsleHomesteadStorageScript.get_total_fridge_used(shared_homes)
	var f_cap := IsleHomesteadStorageScript.get_total_fridge_capacity(shared_homes)
	var s_rev := 0
	var f_qty := 0
	for h_v in shared_homes:
		var h := h_v as IsleHomeScript
		if h != null:
			s_rev += h.storage_revision
			for st in h.storage_items:
				s_rev += int(st.get("qty", 0)) + (String(st.get("id", "")).hash() & 0xFFFF)
			for ft in h.fridge_items:
				f_qty += int(ft.get("qty", 0)) + (String(ft.get("id", "")).hash() & 0xFFFF)
	var st_n := home.stage if home != null else 0
	var p_used := pockets.count_used_slots() if pockets != null else 0
	var p_rev := pockets.stock_revision if pockets != null else 0
	var rev_n := home.renovation.blueprint_rev if (home != null and home.renovation != null) else 0
	return "%s|%s|%s|%d|%d|%d|%d|%d|%d|%d|%d|%d|%d|%d|%d" % [
		_tab, _storage_filter, _depositor_filter, _storage_page, _pocket_page,
		s_sz, s_cap, f_sz, f_cap, s_rev, f_qty, p_used, p_rev, st_n, rev_n
	]


func setup_m6(_p_home_eval: Variant = null) -> void:
	pass


func open_modal(initial_tab: String = "storage") -> void:
	_tab = initial_tab if initial_tab in ["storage", "fridge", "upgrade"] else "storage"
	is_open = true
	visible = true
	_depositor_filter = "all"
	_kstate.reset(self)
	_set_selected_storage(-1)
	_selected_pocket_idx = -1
	_storage_page = 0
	_pocket_page = 0
	_layout_dirty = true
	_compute_layout()
	ValleyPocketUiTheme.play_sfx("open", self)
	IsleMotionScript.animate_modal_open(self)
	queue_redraw()


func close_modal() -> void:
	if not is_open:
		return
	is_open = false
	_set_selected_storage(-1)
	_all_storage_entries.clear()
	_storage_cards.clear()
	_pocket_cards.clear()
	_storage_pag.clear()
	_pocket_pag.clear()
	_depositor_filter_rect = Rect2()
	_kstate.reset(self)
	IsleMotionScript.animate_modal_close(self, func() -> void:
		closed.emit()
	)


func get_panel_rect() -> Rect2:
	_compute_layout()
	return _panel_rect


func _item_matches_filter(iid: String) -> bool:
	if _storage_filter == "all" or db == null:
		return true
	var cat := db.get_item_category(iid)
	if _storage_filter == "critter":
		return cat in ["fish", "bug"]
	if _storage_filter == "material":
		return cat in ["material", "fruit", "seed", "consumable"]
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
		if _depositor_filter_rect.has_area():
			hits["dep_filter"] = _depositor_filter_rect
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
	var mod_hdr_h := 36.0 if not is_large else M.SP_48
	var hdr_h := 24.0 if not is_large else 30.0
	var close_w := 26.0 if _is_compact else (32.0 if is_large else 28.0)
	_close_rect = Rect2(px + pw - pad - close_w, roundf(py + (mod_hdr_h - hdr_h) * 0.5), close_w, hdr_h)

	_tab_rects.clear()
	var tx := px + pad
	var groove_clear := 6.0 if _tier != M.TIER_DESKTOP else 8.0
	var ty := py + mod_hdr_h + 2.0 + groove_clear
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
	_all_storage_entries.clear()
	_storage_cards.clear()
	_pocket_cards.clear()
	_storage_pag.clear()
	_pocket_pag.clear()
	_depositor_filter_rect = Rect2()
	_storage_total_pages = 1
	_pocket_total_pages = 1
	_roof_rects.clear()
	_cached_bp = home.get_effective_blueprint() if home != null else {}
	_cached_bp_area = int(roundf(IsleHouseBlueprintScript.compute_total_indoor_area_m2(_cached_bp))) if not _cached_bp.is_empty() else 0

	if (_tab == "storage" or _tab == "fridge") and pockets != null:
		var is_fridge_tab := (_tab == "fridge")
		var shared_homes := _resolve_shared_homes()
		var split_gap := 8.0 if not is_large else 14.0
		var half_w := floorf((pw - pad * 2.0 - split_gap) * 0.5)
		var hdr_strip := 26.0 if not is_large else 28.0
		var dep_lbl := _depositor_filter_label()
		var dep_h := 20.0 if not is_large else 22.0
		var left_title_reserve := 58.0 if _is_compact else 68.0
		var max_dep_w := maxf(60.0, half_w - left_title_reserve - 6.0)
		var dep_w := clampf(M.measure_text_px(dep_lbl, 12) + 30.0, 60.0, max_dep_w)
		_depositor_filter_rect = Rect2(roundf(px + pad + half_w - 6.0 - dep_w), roundf(body_y + 3.0), dep_w, dep_h)

		var cols := 4 if _is_compact else 5
		var gap := 4.0 if not is_large else 6.0
		var cw := floorf((half_w - 16.0 - gap * float(cols - 1)) / float(cols))
		var ch := 44.0 if not is_large else 54.0
		var pag_h := 20.0 if not is_large else 24.0
		var pag_reserve := pag_h + 6.0
		var max_r := maxi(1, int(floor((body_h - hdr_strip - pag_reserve) / (ch + gap))))
		var per_page := cols * max_r

		if is_fridge_tab:
			_all_storage_entries = IsleHomesteadStorageScript.build_fridge_entries(shared_homes, db, _depositor_filter)
		else:
			_all_storage_entries = IsleHomesteadStorageScript.build_storage_entries(shared_homes, db, _storage_filter, _depositor_filter)
		for ei_e in range(_all_storage_entries.size()):
			_all_storage_entries[ei_e] = _enrich_shared_entry(_all_storage_entries[ei_e], shared_homes)
		if _selected_storage_idx >= 0 or not _selected_group_key.is_empty() or not _selected_snapshot.is_empty():
			if _selected_storage_idx >= 0 and _selected_storage_idx < _all_storage_entries.size() and _entry_matches_selection(_all_storage_entries[_selected_storage_idx], _selected_group_key, _selected_snapshot):
				_set_selected_storage(_selected_storage_idx)
			else:
				var rematched_i := _find_matching_entry_idx(_selected_group_key, _selected_snapshot)
				_set_selected_storage(rematched_i)

		_storage_total_pages = maxi(1, int(ceil(float(_all_storage_entries.size()) / float(per_page))))
		_storage_page = clampi(_storage_page, 0, _storage_total_pages - 1)
		var s0 := _storage_page * per_page
		var grid_w := float(cols) * cw + float(cols - 1) * gap
		var sx0 := roundf(px + pad + (half_w - grid_w) * 0.5)
		for k in range(mini(per_page, _all_storage_entries.size() - s0)):
			var r_i := k / cols; var c_i := k % cols
			var ent_i := s0 + k
			var entry := _all_storage_entries[ent_i]
			_storage_cards.append({
				"idx": ent_i,
				"id": String(entry.get("id", "")),
				"qty": int(entry.get("qty", 1)),
				"variant": String(entry.get("variant", "")),
				"slot": entry.get("slot", {}) as Dictionary,
				"entry": entry,
				"rect": Rect2(sx0 + float(c_i) * (cw + gap), body_y + hdr_strip + float(r_i) * (ch + gap), cw, ch),
			})

		var right_w := pw - pad * 2.0 - half_w - split_gap
		var rx0 := roundf(px + pad + half_w + split_gap + (right_w - grid_w) * 0.5)
		var p_list: Array[Dictionary] = []
		for si in range(pockets.slots.size()):
			var sd := _peek_slot(si)
			if sd.is_empty():
				continue
			var p_iid := String(sd.get("id", ""))
			if is_fridge_tab:
				if p_iid != "spoiled_food" and IsleHomeScript.is_fridge_eligible_item(p_iid, db):
					p_list.append({"slot_idx": si, "id": p_iid, "qty": int(sd.get("qty", 1)), "variant": String(sd.get("variant", "")), "slot": sd})
			elif _item_matches_filter(p_iid):
				p_list.append({"slot_idx": si, "id": p_iid, "qty": int(sd.get("qty", 1)), "variant": String(sd.get("variant", "")), "slot": sd})
		_pocket_total_pages = maxi(1, int(ceil(float(p_list.size()) / float(per_page))))
		_pocket_page = clampi(_pocket_page, 0, _pocket_total_pages - 1)
		var p0 := _pocket_page * per_page
		for k in range(mini(per_page, p_list.size() - p0)):
			var r_i := k / cols; var c_i := k % cols
			var item := p_list[p0 + k]
			item["rect"] = Rect2(rx0 + float(c_i) * (cw + gap), body_y + hdr_strip + float(r_i) * (ch + gap), cw, ch)
			_pocket_cards.append(item)
		var lr_pag := Rect2(px + pad + 8.0, body_y + body_h - pag_h - 4.0, half_w - 16.0, pag_h)
		var rr_pag := Rect2(px + pad + half_w + split_gap + 8.0, body_y + body_h - pag_h - 4.0, right_w - 16.0, pag_h)
		_storage_pag = _calc_pag_rects(lr_pag, _storage_total_pages, _is_compact)
		_pocket_pag = _calc_pag_rects(rr_pag, _pocket_total_pages, _is_compact)
	elif _tab == "upgrade":
		var lpad := 10.0 if not is_large else 18.0
		var rx := px + pad + lpad
		var btn_h := 26.0 if not is_large else 32.0
		var btn_y := body_y + body_h - btn_h - (8.0 if not is_large else 12.0)
		_storage_upg_rect = Rect2(rx, btn_y, pw - pad * 2.0 - lpad * 2.0, btn_h)
	_layout_dirty = false
	_layout_vp_size = vs
	_cached_sig = _data_signature()


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	_kstate.update(self, event, _collect_hit_rects())
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			ValleyPocketUiTheme.play_sfx("close", self)
			close_modal(); accept_event(); return
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and (_tab == "storage" or _tab == "fridge"):
			if mb.position.x < _panel_rect.position.x + _panel_rect.size.x * 0.5:
				if _storage_page > 0:
					_storage_page -= 1
					_compute_layout()
					queue_redraw()
			else:
				if _pocket_page > 0:
					_pocket_page -= 1
					_compute_layout()
					queue_redraw()
			accept_event(); return
		if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and (_tab == "storage" or _tab == "fridge"):
			if mb.position.x < _panel_rect.position.x + _panel_rect.size.x * 0.5:
				if _storage_page + 1 < _storage_total_pages:
					_storage_page += 1
					_compute_layout()
					queue_redraw()
			else:
				if _pocket_page + 1 < _pocket_total_pages:
					_pocket_page += 1
					_compute_layout()
					queue_redraw()
			accept_event(); return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		var mp := mb.position
		if _close_rect.has_point(mp) or not _panel_rect.has_point(mp):
			ValleyPocketUiTheme.play_sfx("close", self)
			close_modal(); accept_event(); return
		for ti in range(_tab_rects.size()):
			if _tab_rects[ti].has_point(mp):
				var next_tab := String(TABS[ti]["id"])
				if next_tab == "upgrade" and not _can_manage_bound_home():
					ValleyPocketUiTheme.play_sfx("deny", self)
					_show_toast("非本屋居民，无法改建他人住宅")
					accept_event(); return
				if next_tab != _tab:
					_tab = next_tab
					_set_selected_storage(-1)
					_selected_pocket_idx = -1
					_storage_page = 0
					_pocket_page = 0
					_storage_cards.clear()
					_pocket_cards.clear()
					_storage_pag.clear()
					_pocket_pag.clear()
					_kstate.reset(self)
					_layout_dirty = true
					_compute_layout()
					ValleyPocketUiTheme.play_sfx("tab", self)
					queue_redraw()
				accept_event(); return
		if _enter_3d_rect.has_point(mp):
			if not _can_manage_bound_home():
				ValleyPocketUiTheme.play_sfx("deny", self)
				_show_toast("非本屋居民，无法布置他人住宅")
				accept_event(); return
			ValleyPocketUiTheme.play_sfx("confirm", self)
			close_modal()
			enter_interior_decor_requested.emit()
			accept_event(); return
		if _tab == "storage" or _tab == "fridge":
			var is_fr := (_tab == "fridge")
			if _depositor_filter_rect.has_area() and _depositor_filter_rect.has_point(mp):
				cycle_depositor_filter()
				ValleyPocketUiTheme.play_sfx("tab", self)
				accept_event(); return
			if not is_fr:
				for fi in range(_filter_rects.size()):
					if _filter_rects[fi].has_point(mp):
						_storage_filter = String(STORAGE_FILTERS[fi]["id"])
						_storage_page = 0; _pocket_page = 0
						_set_selected_storage(-1); _selected_pocket_idx = -1
						_layout_dirty = true
						_compute_layout()
						ValleyPocketUiTheme.play_sfx("tab", self)
						queue_redraw(); accept_event(); return
			var spr: Rect2 = _storage_pag.get("prev_rect", Rect2()) as Rect2
			var snr: Rect2 = _storage_pag.get("next_rect", Rect2()) as Rect2
			if spr.has_area() and spr.has_point(mp):
				if _storage_page > 0:
					_storage_page -= 1
					_compute_layout()
					ValleyPocketUiTheme.play_sfx("tab", self)
					queue_redraw()
				accept_event(); return
			if snr.has_area() and snr.has_point(mp):
				if _storage_page + 1 < _storage_total_pages:
					_storage_page += 1
					_compute_layout()
					ValleyPocketUiTheme.play_sfx("tab", self)
					queue_redraw()
				accept_event(); return
			var ppr: Rect2 = _pocket_pag.get("prev_rect", Rect2()) as Rect2
			var pnr: Rect2 = _pocket_pag.get("next_rect", Rect2()) as Rect2
			if ppr.has_area() and ppr.has_point(mp):
				if _pocket_page > 0:
					_pocket_page -= 1
					_compute_layout()
					ValleyPocketUiTheme.play_sfx("tab", self)
					queue_redraw()
				accept_event(); return
			if pnr.has_area() and pnr.has_point(mp):
				if _pocket_page + 1 < _pocket_total_pages:
					_pocket_page += 1
					_compute_layout()
					ValleyPocketUiTheme.play_sfx("tab", self)
					queue_redraw()
				accept_event(); return
			for sc in _storage_cards:
				if (sc["rect"] as Rect2).has_point(mp):
					var idx := int(sc["idx"])
					var sc_entry: Dictionary = sc.get("entry", {}) as Dictionary if (sc.get("entry") is Dictionary) else {}
					if (mb.double_click or _selected_storage_idx == idx) and _second_click_hits_same_storage(idx, sc_entry):
						var ok_wd := _try_emit_withdraw(is_fr, idx)
						ValleyPocketUiTheme.play_sfx("press" if ok_wd else "deny", self)
					else:
						_set_selected_storage_from_entry(idx, sc_entry)
						_selected_pocket_idx = -1
						ValleyPocketUiTheme.play_sfx("press", self)
					queue_redraw(); accept_event(); return
			for pc in _pocket_cards:
				if (pc["rect"] as Rect2).has_point(mp):
					var sidx := int(pc["slot_idx"])
					var pc_fp := _pocket_card_fingerprint(pc)
					if (mb.double_click or _selected_pocket_idx == sidx) and _selected_pocket_idx == sidx and pc_fp == _selected_pocket_fp:
						if is_fr:
							deposit_fridge_requested.emit(sidx)
						else:
							deposit_slot_requested.emit(sidx)
						_selected_pocket_idx = -1
						_selected_pocket_fp = ""
					else:
						_selected_pocket_idx = sidx
						_selected_pocket_fp = pc_fp
						_set_selected_storage(-1)
					ValleyPocketUiTheme.play_sfx("press", self)
					queue_redraw(); accept_event(); return
			if _cta_rect.has_point(mp):
				if _selected_storage_idx >= 0:
					var ok_cta := _try_emit_withdraw(is_fr, _selected_storage_idx)
					ValleyPocketUiTheme.play_sfx("confirm" if ok_cta else "deny", self)
					queue_redraw()
				elif _selected_pocket_idx >= 0:
					if is_fr:
						deposit_fridge_requested.emit(_selected_pocket_idx)
					else:
						deposit_slot_requested.emit(_selected_pocket_idx)
					_selected_pocket_idx = -1
					ValleyPocketUiTheme.play_sfx("confirm", self)
				accept_event(); return
		elif _tab == "upgrade":
			if _storage_upg_rect.has_area() and _storage_upg_rect.has_point(mp) and home != null:
				var next_st_c := IsleHouseBlueprintScript.get_next_storage_tier(home.get_storage_capacity())
				if home.stage >= 1 and not next_st_c.is_empty():
					ValleyPocketUiTheme.play_sfx("confirm", self)
					upgrade_storage_requested.emit()
					queue_redraw()
				else:
					ValleyPocketUiTheme.play_sfx("deny", self)
				accept_event(); return
			if _cta_rect.has_point(mp):
				ValleyPocketUiTheme.play_sfx("confirm", self)
				open_renovation_requested.emit("structure")
				accept_event(); return



func _draw() -> void:
	if not is_open or db == null or home == null:
		return
	if _layout_dirty or _layout_vp_size != size or _cached_sig != _data_signature():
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

	# Clean Header: Rainbow emblem + dynamic blueprint title + shared capacity pill + pure [close] icon!
	var shared_homes_draw := _resolve_shared_homes()
	var can_manage_h := _can_manage_bound_home()
	var cur_bp := _cached_bp
	var st_name := "露营帐篷" if bool(cur_bp.get("is_tent", home.stage <= 0)) else ("%d×%d · %d层住宅" % [int(cur_bp.get("footprint_w", 3)), int(cur_bp.get("footprint_h", 3)), int(cur_bp.get("floors", 1))])
	var tot_fr_used := IsleHomesteadStorageScript.get_total_fridge_used(shared_homes_draw)
	var tot_fr_cap := IsleHomesteadStorageScript.get_total_fridge_capacity(shared_homes_draw)
	var tot_st_used := IsleHomesteadStorageScript.get_total_storage_used(shared_homes_draw)
	var tot_st_cap := IsleHomesteadStorageScript.get_total_storage_capacity(shared_homes_draw)
	var cap_s := ("%d/%d" % [tot_fr_used, tot_fr_cap]) if _tab == "fridge" else ("%d/%d" % [tot_st_used, tot_st_cap])
	var cap_w := clampf(M.measure_text_px(cap_s, 12) + 46.0, 82.0, 140.0)
	var cap_r := Rect2(close_r.position.x - cap_w - 8.0, close_r.position.y + 1.0, cap_w, close_r.size.y - 2.0)
	var hdr_title := ("家园共享 · 冰箱" if _tab == "fridge" else "家园共享 · 仓库") if (shared_homes_draw.size() > 1 or not can_manage_h) else ("我的家 · %s" % st_name)
	M.draw_module_header(self, pr, hdr_title, f, not is_large, cap_r.position.x - 8.0, true, is_large)
	M.draw_badge_pill(self, cap_r, "cooking_pot" if _tab == "fridge" else "package", cap_s, Color("#F6F1E2"), M.COL_RULE, M.COL_INK_DEEP)
	M.draw_icon_keycap(self, close_r, "close", "", "normal", _kstate.is_pressed("close"), _kstate.is_hovered("close"))

	for ti in range(TABS.size()):
		var tid := String(TABS[ti]["id"])
		var act := (tid == _tab)
		var locked_tab := (tid == "upgrade" and not can_manage_h)
		var tk := "tab_%d" % ti
		var tlbl := String(TABS[ti]["short"]) if _is_compact else String(TABS[ti]["label"])
		var t_tone := "locked" if locked_tab else ("mint" if act else "normal")
		M.draw_icon_keycap(self, _tab_rects[ti], String(TABS[ti]["icon"]), tlbl, t_tone, (not locked_tab) and _kstate.is_pressed(tk), (not locked_tab) and _kstate.is_hovered(tk))

	if _tab == "storage":
		for fi in range(_filter_rects.size()):
			var fact := (String(STORAGE_FILTERS[fi]["id"]) == _storage_filter)
			var fk := "filt_%d" % fi
			var flbl := "" if _is_compact else String(STORAGE_FILTERS[fi]["label"])
			M.draw_icon_keycap(self, _filter_rects[fi], String(STORAGE_FILTERS[fi]["icon"]), flbl, "mint" if fact else "normal", _kstate.is_pressed(fk), _kstate.is_hovered(fk))

	# Bottom-Left Direct 3D Decorate Mode Entry (locked for non-residents of another house)
	M.draw_icon_keycap(self, enter_3d_r, "sofa", "布置" if _is_compact else "布置房间", "mint" if can_manage_h else "locked", can_manage_h and _kstate.is_pressed("enter_3d"), can_manage_h and _kstate.is_hovered("enter_3d"))

	var body_y := _tab_rects[0].end.y + (6.0 if not is_large else 8.0)
	var body_h := cta_r.position.y - body_y - (6.0 if not is_large else 8.0)

	if _tab == "storage" or _tab == "fridge":
		var is_fr_draw := (_tab == "fridge")
		var split_gap := 8.0 if not is_large else 14.0
		var half_w := floorf((pw - pad * 2.0 - split_gap) * 0.5)
		var lr := Rect2(px + pad, body_y, half_w, body_h)
		var rr := Rect2(px + pad + half_w + split_gap, body_y, pw - pad * 2.0 - half_w - split_gap, body_h)
		M.draw_lcd_screen(self, lr, false, true)
		M.draw_lcd_screen(self, rr, false, true)
		var fridge_on := is_fr_draw and IsleHomesteadStorageScript.has_any_placed_fridge(shared_homes_draw, db, tile_map)
		var left_hdr := ("共享保鲜" if fridge_on else "共享常温") if is_fr_draw else ("共享仓" if _is_compact else "共享仓库")
		var hdr_row_h := 20.0 if not is_large else 22.0
		var hdr_base_y := M.text_baseline_y(lr.position.y + 3.0, hdr_row_h, 12)
		var left_hdr_max_w := maxf(32.0, (_depositor_filter_rect.position.x - lr.position.x - 12.0) if _depositor_filter_rect.has_area() else (lr.size.x - 20.0))
		M.draw_text(self, f, Vector2(lr.position.x + 8.0, hdr_base_y), M.fit_text_px(left_hdr, left_hdr_max_w, 12), HORIZONTAL_ALIGNMENT_LEFT, left_hdr_max_w, 12, M.COL_ACCENT_TEXT if fridge_on else M.COL_SCREEN_DIM)
		if _depositor_filter_rect.has_area():
			var dep_active := (_depositor_filter != "all")
			M.draw_icon_keycap(self, _depositor_filter_rect, "users", _depositor_filter_label(), "mint" if dep_active else "normal", _kstate.is_pressed("dep_filter"), _kstate.is_hovered("dep_filter"))
		M.draw_text(self, f, Vector2(rr.position.x + 8.0, hdr_base_y), "随身食材" if is_fr_draw else "随身口袋", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)

		if _storage_cards.is_empty():
			var empty_ttl := ("此筛选暂无" if _depositor_filter != "all" else ("冰箱空空的" if is_fr_draw else "仓库空空的"))
			M.draw_empty_state(self, Rect2(lr.position.x, lr.position.y + 24.0, lr.size.x, lr.size.y - 28.0), "cooking_pot" if is_fr_draw else "package", empty_ttl, "")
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
			M.draw_empty_state(self, Rect2(rr.position.x, rr.position.y + 24.0, rr.size.x, rr.size.y - 28.0), "bag", "口袋空空的")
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

		var pag_h := 20.0 if not is_large else 24.0
		M.draw_pagination_bar(self, Rect2(lr.position.x + 8.0, lr.end.y - pag_h - 4.0, lr.size.x - 16.0, pag_h), _storage_page, _storage_total_pages, _is_compact)
		M.draw_pagination_bar(self, Rect2(rr.position.x + 8.0, rr.end.y - pag_h - 4.0, rr.size.x - 16.0, pag_h), _pocket_page, _pocket_total_pages, _is_compact)

		var sel_desc := ""
		var sel_slot_d: Dictionary = {}
		var sel_entry_d: Dictionary = {}
		if _selected_storage_idx >= 0 and _selected_storage_idx < _all_storage_entries.size():
			sel_entry_d = _all_storage_entries[_selected_storage_idx]
			sel_slot_d = sel_entry_d.get("slot", {}) as Dictionary
		elif _selected_pocket_idx >= 0 and pockets != null:
			sel_slot_d = _peek_slot(_selected_pocket_idx)
		if not sel_slot_d.is_empty():
			sel_desc = db.get_slot_display_name(sel_slot_d) if db.has_method("get_slot_display_name") else db.get_item_name(String(sel_slot_d.get("id", "")))
			var fi := IsleFoodEcologyScript.get_slot_freshness_info(sel_slot_d, db)
			if bool(fi.get("perishable", false)):
				sel_desc += " · %s %d%%" % [String(fi.get("state_zh", "新鲜")), int(fi.get("min_pct", 100))]
			if not sel_entry_d.is_empty():
				var deps_e: Array = sel_entry_d.get("depositors", []) as Array
				var has_ut_e := bool(sel_entry_d.get("has_untagged", false))
				if deps_e.size() == 1 and not has_ut_e:
					sel_desc += " · %s存" % _resident_label_for_cid(String(deps_e[0]))
				elif deps_e.is_empty() and has_ut_e:
					sel_desc += " · 未标记"
		if not sel_desc.is_empty():
			var mid_w := cta_r.position.x - enter_3d_r.end.x - 12.0
			if mid_w >= 68.0:
				M.draw_text(self, f, Vector2(enter_3d_r.end.x + 6.0, M.text_baseline_y(cta_r.position.y, cta_r.size.y, 12)), M.fit_text_px(sel_desc, mid_w, 12), HORIZONTAL_ALIGNMENT_CENTER, mid_w, 12, M.COL_INK_DEEP)

		var can_act := _selected_storage_idx >= 0 or (_selected_pocket_idx >= 0 and (is_fr_draw or tot_st_cap > 0))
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
		var bp_now := _cached_bp
		var is_t_now := bool(bp_now.get("is_tent", home.stage <= 0))
		var ext_now: Dictionary = bp_now.get("exterior", {}) as Dictionary if bp_now.get("exterior") is Dictionary else {}
		var roof_c := Color("#D16D4A")
		for rsw in ROOF_SWATCHES:
			if String(rsw["id"]) == String(ext_now.get("roof_color", home.roof_color)):
				roof_c = rsw["col"] as Color
				break
		M._draw_round_box(self, Rect2(ix, top_y + 1.0, 12.0, 12.0), roof_c, M.COL_LINE, 1, 3)
		var tot_area_now := _cached_bp_area
		var fp_tag := ("露营帐篷 · %dm²" % tot_area_now) if is_t_now else ("%d×%d · %d层 · %dm²" % [int(bp_now.get("footprint_w", 3)), int(bp_now.get("footprint_h", 3)), int(bp_now.get("floors", 1)), tot_area_now])
		M.draw_text(self, f, Vector2(ix + 17.0, top_y + 12.0), M.fit_text_px(fp_tag, left_w - 18.0, 12), HORIZONTAL_ALIGNMENT_LEFT, left_w - 18.0, 12, M.COL_INK_DEEP, true)

		var has_loan_h := home.loan_balance > 0
		var debt_h := 22.0 if not is_large else 26.0
		var debt_y := top_y + split_h - debt_h
		var map_y := top_y + 20.0
		var map_h := maxf(44.0, (debt_y - map_y - 8.0) if has_loan_h else (top_y + split_h - map_y))
		var map_r := Rect2(ix, map_y, left_w, map_h)
		M.draw_cozy_card(self, map_r, Color("#F6F1E4"), Color("#D8CEB9"), Color("#E2DAC8"), 4.0)
		var unl := home.get_unlocked_rooms()
		var bp_rms_now: Dictionary = bp_now.get("rooms", {}) as Dictionary if bp_now.get("rooms") is Dictionary else {}
		var main_r_now: Dictionary = bp_rms_now.get("main", {}) as Dictionary if bp_rms_now.get("main") is Dictionary else {}
		var mw_t := clampf((float(main_r_now.get("width_m", 10.4 if is_t_now else 13.2)) - 10.4) / 11.6, 0.0, 1.0)
		var md_t := clampf((float(main_r_now.get("depth_m", 8.0 if is_t_now else 9.8)) - 8.0) / 7.6, 0.0, 1.0)
		var mw_px := roundf(lerpf(32.0, 48.0, mw_t))
		var mh_px := roundf(lerpf(18.0, 26.0, md_t))
		var compact_map := map_r.size.y < 54.0
		var back_h := 14.0 if compact_map else 16.0
		var back_gap := 2.0 if compact_map else 3.0
		mh_px = minf(mh_px, maxf(14.0, floorf(map_r.size.y - back_h - back_gap - 8.0)))
		var mcx := roundf(map_r.position.x + map_r.size.x * 0.5)
		var stack_h := back_h + back_gap + mh_px
		var back_y := roundf(map_r.position.y + maxf(3.0, (map_r.size.y - stack_h) * 0.5))
		var main_y := back_y + back_h + back_gap
		var mcy := roundf(main_y + mh_px * 0.5)
		var mr_box := Rect2(roundf(mcx - mw_px * 0.5), main_y, mw_px, mh_px)
		var side_h := minf(18.0, mh_px)
		var side_y := roundf(mcy - side_h * 0.5)
		var up_y := map_r.position.y + (4.0 if compact_map else 7.0)
		var up_w := 28.0
		var m_rects := {
			"main": mr_box,
			"back": Rect2(mcx - 16.0, back_y, 32.0, back_h),
			"left": Rect2(mr_box.position.x - 31.0, side_y, 28.0, side_h),
			"right": Rect2(mr_box.end.x + 3.0, side_y, 28.0, side_h),
			"upstairs": Rect2(map_r.end.x - up_w - 8.0, up_y, up_w, back_h),
			"basement": Rect2(map_r.position.x + 8.0, up_y, 28.0, back_h),
		}
		var room_keys_draw: Array[String] = ["main", "back", "left", "right", "upstairs", "basement"]
		var room_labels_map := {"main": "主厅", "back": "后室", "left": "左室", "right": "右室", "upstairs": "二楼", "basement": "地下", "upstairs_left": "二左", "upstairs_right": "二右"}
		if unl.has("upstairs_left") or unl.has("upstairs_right"):
			var uw2 := 24.0
			var ux_c := map_r.end.x - uw2 - 6.0
			if unl.has("upstairs_right"):
				m_rects["upstairs_right"] = Rect2(ux_c, map_r.position.y + 25.0, uw2, 14.0)
				room_keys_draw.append("upstairs_right")
			if unl.has("upstairs_left"):
				m_rects["upstairs_left"] = Rect2(ux_c - (uw2 + 3.0 if unl.has("upstairs_right") else 0.0), map_r.position.y + 25.0, uw2, 14.0)
				room_keys_draw.append("upstairs_left")
		# Orthogonal crisp pixel corridors (zero slanted smooth lines!)
		var main_c := (m_rects["main"] as Rect2).get_center().round()
		for rk in room_keys_draw:
			if rk == "main":
				continue
			if unl.has(rk):
				var rc := (m_rects[rk] as Rect2).get_center().round()
				draw_rect(Rect2(minf(main_c.x, rc.x), main_c.y - 1.0, absf(rc.x - main_c.x) + 2.0, 2.0), Color("#7AA884"), true)
				draw_rect(Rect2(rc.x - 1.0, minf(main_c.y, rc.y), 2.0, absf(rc.y - main_c.y) + 2.0), Color("#7AA884"), true)
		for rk in room_keys_draw:
			var rr_m: Rect2 = m_rects[rk] as Rect2
			var is_on := unl.has(rk)
			M._draw_round_box(self, rr_m, Color("#BBE5C5") if is_on else Color("#EFEAD9"), M.COL_METER if is_on else M.COL_RULE, 1, 4)
			var rlbl_m := String(room_labels_map.get(rk, rk))
			M.draw_text(self, f, Vector2(rr_m.position.x, M.text_baseline_y(rr_m.position.y, rr_m.size.y, 12)), rlbl_m, HORIZONTAL_ALIGNMENT_CENTER, rr_m.size.x, 12, M.COL_ON_INK if is_on else Color("#9C9486"))

		if has_loan_h:
			M.draw_badge_pill(self, Rect2(ix, debt_y, left_w, debt_h), "coin", "无息贷 %sG" % IsleWalletScript.format_number(home.loan_balance), Color("#FDF1EA"), Color("#E6B094"), M.COL_DANGER)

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
			var dur_s := maxi(1, int(ren.active_project.get("duration_sec", 0)))
			var rem_s := 0
			if ren.has_method("get_remaining_construction_sec"):
				rem_s = int(ren.call("get_remaining_construction_sec", clock))
			else:
				var fin_u := int(ren.active_project.get("finish_utc", 0))
				rem_s = maxi(0, fin_u - int(Time.get_unix_time_from_system()))
			var prog_u := clampf(1.0 - float(rem_s) / float(dur_s), 0.0, 1.0)
			M.draw_segmented_meter(self, Rect2(bx, by0 + 38.0, bw, 12.0), prog_u, 10, M.COL_METER)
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
		if tile_y < by0 + 54.0:
			var summary := "草案 %d 份 · 暂存 %d 件" % [d_cnt, esc_cnt]
			M.draw_text(self, f, Vector2(bx, bp_r.end.y - 8.0), M.fit_text_px(summary, bw, 12), HORIZONTAL_ALIGNMENT_LEFT, bw, 12, M.COL_SCREEN_INK)
		else:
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

	if _tab == "storage" and _is_compact:
		for fi in _filter_rects.size():
			if _kstate.is_hovered("filt_%d" % fi):
				M.draw_key_hint(self, _filter_rects[fi], STORAGE_FILTERS[fi].label)
				break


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
