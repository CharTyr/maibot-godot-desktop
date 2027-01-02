extends Control
class_name IsleTailorModal
## MaiValley 3D Voxel Wardrobe & Boutique Fitting Room Modal (我的衣柜 / 试衣间).
## - Full-height portrait 3D mirror stage on the left (head-to-toe + wooden pedestal clearly visible!)
## - Unified dye swatches + wardrobe decal bar above the garment grid on the right
## - Boutique Fitting Room leads with "今日全部" (All Today's Stock) tab + per-slot filters & live stock badges
## - Smart Dress <-> Top/Bottom memory & Nintendo slot micro-reactions.

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleClosetScript = preload("res://scripts/isle/player/isle_closet.gd")
const IsleTailorScript = preload("res://scripts/isle/facilities/isle_tailor.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")
const IsleOnboardingScript = preload("res://scripts/isle/facilities/isle_onboarding.gd")
const IsleDesignsScript = preload("res://scripts/isle/activities/isle_designs.gd")
const IsleTownHallScript = preload("res://scripts/isle/facilities/isle_town_hall.gd")
const FittingStage = preload("res://scripts/isle/ui/isle_voxel_fitting_stage.gd")
const Maker = preload("res://scripts/valley_character_maker.gd")
const Wardrobe = preload("res://scripts/valley_character_wardrobe.gd")
const VoxelBaker = preload("res://scripts/voxel_character/voxel_portrait_baker.gd")
const McSkinImporter = preload("res://scripts/voxel_character/voxel_mc_skin_importer.gd")

signal shop_checkout_requested(cart: Array)
signal boutique_checkout_requested(cart: Array, equipped: Dictionary, equipped_variant: Dictionary, wear_now: bool)
signal wardrobe_apply_requested(equipped: Dictionary, equipped_variant: Dictionary, worn_design: Dictionary)
signal wardrobe_lock_toggled(scope: String, slot: String)
signal open_studio_requested()
signal closed()

const WARDROBE_TABS: Array[Dictionary] = [
	{"id": "outfit", "label": "上装", "short": "上", "icon": "shirt"},
	{"id": "bottom", "label": "下装", "short": "下", "icon": "pants"},
	{"id": "shoes", "label": "鞋履", "short": "鞋", "icon": "shoes"},
	{"id": "hat", "label": "帽饰", "short": "帽", "icon": "hat"},
	{"id": "back", "label": "背饰", "short": "背", "icon": "wear_back"},
	{"id": "glasses", "label": "镜饰", "short": "镜", "icon": "glasses"},
	{"id": "clip", "label": "发饰", "short": "夹", "icon": "hair_bow"},
	{"id": "wetsuit", "label": "潜水", "short": "潜", "icon": "snorkel"},
]

const BOUTIQUE_TABS_BASE: Array[Dictionary] = [
	{"id": "all", "label": "全部", "short": "全", "icon": "bag"},
	{"id": "outfit", "label": "上装", "short": "上", "icon": "shirt"},
	{"id": "bottom", "label": "下装", "short": "下", "icon": "pants"},
	{"id": "shoes", "label": "鞋履", "short": "鞋", "icon": "shoes"},
	{"id": "hat", "label": "帽饰", "short": "帽", "icon": "hat"},
	{"id": "back", "label": "背饰", "short": "背", "icon": "wear_back"},
	{"id": "glasses", "label": "镜饰", "short": "镜", "icon": "glasses"},
	{"id": "clip", "label": "发饰", "short": "夹", "icon": "hair_bow"},
]

const SLOT_BADGE_ZH: Dictionary = {
	"outfit": "上装",
	"bottom": "下装",
	"shoes": "鞋履",
	"hat": "帽饰",
	"back": "背饰",
	"glasses": "镜饰",
	"clip": "发饰",
}

const OPTIONAL_SLOTS: Array[String] = ["bottom", "hat", "back", "glasses", "clip"]

var db: IsleContentDBScript
var closet: IsleClosetScript
var tailor: IsleTailorScript
var wallet: IsleWalletScript
var town_hall: Variant = null
var designs: IsleDesignsScript = null
var base_recipe: Dictionary = {}

var is_open: bool = false
var mode: String = "wardrobe" # "wardrobe" | "boutique_fitting"
var free_wardrobe_mode: bool = false
var _tab_id: String = "outfit"
var _focus_edit_slot: String = "outfit"
var _page: int = 0
var _total_pages: int = 1
var _active_dye: int = 0
var _status_msg: String = ""
var _ui_tier: int = M.TIER_DESKTOP
var _is_compact: bool = false
var _is_mid: bool = false

var _draft_eq: Dictionary = {}
var _draft_var: Dictionary = {}
var _draft_design: Dictionary = {}
var _stashed_bottom: Dictionary = {"id": "", "dye": 0, "design": ""}
var _bottom_explicitly_cleared: bool = false

# Boutique fitting room live stock: garment_id -> stock_uid
var _boutique_stock: Dictionary = {}
var _boutique_wallet_override: int = -1

# Decal picker popover state (wardrobe mode)
var _decal_popup_open: bool = false
var _decal_page: int = 0
var _decal_total_pages: int = 1
var _decal_popup_rect: Rect2 = Rect2()
var _decal_slot_rects: Array[Dictionary] = []
var _decal_prev_rect: Rect2 = Rect2()
var _decal_next_rect: Rect2 = Rect2()
var _decal_mc_import_rect: Rect2 = Rect2()
var _decal_tex_cache: Dictionary = {}
var mc_outfit_import_callback: Callable = Callable()
var _mc_file_dlg: Node = null
var _web_mc_cb: Variant = null

var _fitting_stage: FittingStage = null
var _preview_tex: ImageTexture = null
var _thumb_cache: Dictionary = {}
var _thumb_lru: Array[String] = []
var _thumb_bake_queue: Array[Dictionary] = []
var _thumb_queued_keys: Dictionary = {}
var _temp_closet: IsleClosetScript = null
var _tab_items_cache: Array[Dictionary] = []
var _tab_items_dirty: bool = true
var _tab_stock_counts: Dictionary = {}
var _tab_stock_dirty: bool = true
var _kstate: M.KeycapState = M.KeycapState.new()
const MAX_THUMB_CACHE: int = 64

var _panel_rect: Rect2 = Rect2()
var _close_rect: Rect2 = Rect2()
var _tab_defs: Array[Dictionary] = []
var _tab_rects: Array[Rect2] = []
var _body_rect: Rect2 = Rect2()
var _stage_rect: Rect2 = Rect2()
var _rot_l_rect: Rect2 = Rect2()
var _rot_mid_rect: Rect2 = Rect2()
var _zoom_btn_rect: Rect2 = Rect2()
var _rot_r_rect: Rect2 = Rect2()
var _toolbar_rect: Rect2 = Rect2()
var _dye_rects: Array[Rect2] = []
var _decal_btn_rect: Rect2 = Rect2()
var _decal_clear_rect: Rect2 = Rect2()
var _card_rects: Array[Dictionary] = []
var _pag_bar_rect: Rect2 = Rect2()
var _page_prev_rect: Rect2 = Rect2()
var _page_next_rect: Rect2 = Rect2()
var _undo_rect: Rect2 = Rect2()
var _lock_slot_rect: Rect2 = Rect2()
var _lock_outfit_rect: Rect2 = Rect2()
var _secondary_cta_rect: Rect2 = Rect2()
var _cta_rect: Rect2 = Rect2()


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	set_process(false)
	_fitting_stage = FittingStage.new(Color("#EDE5D5"))
	_fitting_stage.visible = false
	_fitting_stage.yaw_changed.connect(func(_deg: float) -> void:
		if is_open:
			queue_redraw()
	)
	_fitting_stage.zoom_changed.connect(func(_z: bool) -> void:
		if is_open:
			queue_redraw()
	)
	add_child(_fitting_stage)
	resized.connect(func() -> void:
		if is_open:
			_compute_layout()
			queue_redraw()
	)
	if get_window() != null and not get_window().files_dropped.is_connected(_on_window_files_dropped):
		get_window().files_dropped.connect(_on_window_files_dropped)


func _process(_delta: float) -> void:
	if not is_open or _thumb_bake_queue.is_empty():
		set_process(false)
		return
	# Time-slice cold garment icon baking to max 2/frame so tab/page switches stay 60fps!
	var baked := 0
	while not _thumb_bake_queue.is_empty() and baked < 2:
		var req: Dictionary = _thumb_bake_queue.pop_front() as Dictionary
		var key := String(req["key"])
		_thumb_queued_keys.erase(key)
		if _thumb_cache.has(key):
			continue
		_bake_garment_thumb_now(String(req["slot"]), String(req["gid"]), int(req["dye"]), key)
		baked += 1
	if baked > 0:
		queue_redraw()
	if _thumb_bake_queue.is_empty():
		set_process(false)


func setup(
	p_db: IsleContentDBScript,
	p_closet: IsleClosetScript,
	p_tailor: IsleTailorScript,
	p_wallet: IsleWalletScript,
	p_town_hall: Variant = null,
	p_designs: IsleDesignsScript = null
) -> void:
	db = p_db
	closet = p_closet
	tailor = p_tailor
	wallet = p_wallet
	town_hall = p_town_hall
	if p_designs != null:
		designs = p_designs


func set_designs(p_designs: IsleDesignsScript) -> void:
	designs = p_designs
	_decal_tex_cache.clear()
	if is_open:
		_rebuild_preview("")
		queue_redraw()


func set_player_base_recipe(r: Dictionary) -> void:
	base_recipe = r.duplicate(true) if not r.is_empty() else IsleOnboardingScript.get_preset_base_recipe("clover")
	if is_open:
		_rebuild_preview("")
		queue_redraw()


func clear_cart_after_checkout() -> void:
	_tab_items_dirty = true
	_tab_stock_dirty = true
	queue_redraw()


func set_free_wardrobe_mode(enabled: bool) -> void:
	if free_wardrobe_mode == enabled:
		return
	free_wardrobe_mode = enabled
	_tab_items_dirty = true
	_tab_stock_dirty = true
	if is_open:
		_page = 0
		_compute_layout()
		queue_redraw()


func _is_free_wardrobe_active() -> bool:
	return mode == "wardrobe" and free_wardrobe_mode


func _build_active_tab_defs() -> Array[Dictionary]:
	if mode != "boutique_fitting":
		if free_wardrobe_mode:
			var free_tabs: Array[Dictionary] = [{"id": "all", "label": "全部", "short": "全", "icon": "bag"}]
			free_tabs.append_array(WARDROBE_TABS.duplicate(true))
			return free_tabs
		return WARDROBE_TABS.duplicate(true)
	var tabs: Array[Dictionary] = BOUTIQUE_TABS_BASE.duplicate(true)
	for gid_k in _boutique_stock.keys():
		var gid := String(gid_k)
		if gid in IsleClosetScript.WETSUIT_IDS:
			tabs.append({"id": "wetsuit", "label": "潜水", "short": "潜", "icon": "snorkel"})
			break
	return tabs


func open_modal(p_mode: String = "wardrobe", p_base_recipe: Dictionary = {}) -> void:
	mode = "boutique_fitting" if p_mode in ["boutique_fitting", "shop"] else "wardrobe"
	if mode == "wardrobe":
		_boutique_stock.clear()
		_boutique_wallet_override = -1
	if not p_base_recipe.is_empty():
		base_recipe = p_base_recipe.duplicate(true)
	elif base_recipe.is_empty():
		base_recipe = IsleOnboardingScript.get_preset_base_recipe("clover")
	_tab_id = "all" if mode == "boutique_fitting" else "outfit"
	_focus_edit_slot = "outfit"
	_page = 0
	_status_msg = ""
	_decal_popup_open = false
	_decal_page = 0
	_decal_tex_cache.clear()
	_tab_items_dirty = true
	_tab_stock_dirty = true
	_kstate.reset(self)
	_reset_draft()
	is_open = true
	visible = true
	if _fitting_stage != null:
		_fitting_stage.set_bg_color(Color("#E8DAD2") if mode == "boutique_fitting" else Color("#EDE5D5"))
		_fitting_stage.visible = true
		_fitting_stage.zoom_in = false
		_fitting_stage.set_yaw_immediate(14.0)
		_fitting_stage.set_focus_slot("outfit", false)
	_compute_layout()
	_rebuild_preview("")
	IsleMotionScript.animate_modal_open(self)
	ValleyPocketUiTheme.play_sfx("open", self)
	queue_redraw()


func open_boutique_fitting(p_base_recipe: Dictionary, p_stock_map: Dictionary, p_wallet_total: int = -1, p_initial_garment: String = "", p_initial_dye: int = -1) -> void:
	_boutique_stock = p_stock_map.duplicate(true)
	_boutique_wallet_override = p_wallet_total
	open_modal("boutique_fitting", p_base_recipe)
	_tab_id = "all"
	_tab_items_dirty = true
	_tab_stock_dirty = true
	if not p_initial_garment.is_empty() and _boutique_stock.has(p_initial_garment):
		var init_sl := IsleClosetScript.slot_for_garment(p_initial_garment)
		if not init_sl.is_empty():
			select_garment_in_draft(init_sl, p_initial_garment, p_initial_dye)
	_active_dye = clampi(int(_draft_var.get(_active_slot(), 0)), 0, Maker.DYES.size() - 1)
	if _fitting_stage != null:
		_fitting_stage.set_focus_slot(_active_slot(), true)
	_compute_layout()
	queue_redraw()


func close_modal() -> void:
	if not is_open:
		return
	is_open = false
	_decal_popup_open = false
	set_process(false)
	_thumb_bake_queue.clear()
	_thumb_queued_keys.clear()
	_thumb_cache.clear()
	_thumb_lru.clear()
	_decal_tex_cache.clear()
	_card_rects.clear()
	_decal_slot_rects.clear()
	_kstate.reset(self)
	if _fitting_stage != null:
		_fitting_stage.visible = false
	IsleMotionScript.animate_modal_close(self, func() -> void:
		closed.emit()
	)


func set_status(msg: String) -> void:
	_status_msg = msg
	queue_redraw()


func get_panel_rect() -> Rect2:
	_compute_layout()
	return _panel_rect


func _wallet_available() -> int:
	if _boutique_wallet_override >= 0:
		return _boutique_wallet_override
	if wallet == null:
		return 0
	return wallet.pocket_bells + wallet.abd_bells


func _garment_price(gid: String) -> int:
	if db == null or gid.is_empty():
		return 0
	var p := int(db.get_item(gid).get("buy_price", 0))
	if p <= 0:
		p = int(db.get_garment_def(gid).get("price", 0))
	# Bell Boom applies strictly in Boutique Fitting purchasing mode (NOT free wardrobe preview)!
	if mode == "boutique_fitting" and tailor != null:
		return tailor.effective_price(p, town_hall)
	return maxi(0, p)


func _valid_dyes_for_garment(gid: String) -> Array[int]:
	var out: Array[int] = []
	if gid.is_empty():
		return [0]
	if _is_free_wardrobe_active():
		return IsleClosetScript.all_dye_indices()
	if db == null:
		return [0]
	var gdef := db.get_garment_def(gid)
	var raw_arr: Variant = gdef.get("dyes", [0])
	if raw_arr is Array and not (raw_arr as Array).is_empty():
		for dv in (raw_arr as Array):
			var di := clampi(int(dv), 0, Maker.DYES.size() - 1)
			if not out.has(di):
				out.append(di)
	if out.is_empty():
		out.append(0)
	return out


func _can_use_dye_in_current_mode(gid: String, di: int) -> bool:
	if gid.is_empty():
		return di == 0
	if _is_free_wardrobe_active():
		return di >= 0 and di < Maker.DYES.size() and not IsleClosetScript.slot_for_garment(gid).is_empty()
	if mode == "boutique_fitting" and _boutique_stock.has(gid):
		return di in _valid_dyes_for_garment(gid)
	return _owns_garment_dye(gid, di)


func get_fitting_cart() -> Array[Dictionary]:
	var cart: Array[Dictionary] = []
	if mode != "boutique_fitting":
		return cart
	var seen_gid: Dictionary = {}
	for slot in IsleClosetScript.VALID_SLOTS:
		var gid := String(_draft_eq.get(slot, ""))
		if gid.is_empty() or not _boutique_stock.has(gid) or seen_gid.has(gid):
			continue
		var di := clampi(int(_draft_var.get(slot, 0)), 0, Maker.DYES.size() - 1)
		if _owns_garment_dye(gid, di):
			continue
		seen_gid[gid] = true
		cart.append({
			"id": gid,
			"uid": String(_boutique_stock.get(gid, "")),
			"slot": slot,
			"dye": di,
			"price": _garment_price(gid),
		})
	return cart


func get_fitting_cart_total() -> int:
	var tot := 0
	for it in get_fitting_cart():
		tot += int(it.get("price", 0))
	return tot


static func _rects_overlap(a: Rect2, b: Rect2) -> bool:
	if a.size.x <= 0.5 or a.size.y <= 0.5 or b.size.x <= 0.5 or b.size.y <= 0.5:
		return false
	return a.grow(-0.5).intersects(b.grow(-0.5))


func get_layout_audit() -> Dictionary:
	_compute_layout()
	var vp := Rect2(Vector2.ZERO, size)
	var rects: Array[Rect2] = [_panel_rect, _close_rect, _body_rect, _stage_rect, _rot_l_rect, _rot_mid_rect, _zoom_btn_rect, _rot_r_rect, _toolbar_rect, _undo_rect, _cta_rect]
	var interactive: Array[Rect2] = [_close_rect, _stage_rect, _rot_l_rect, _rot_mid_rect, _zoom_btn_rect, _rot_r_rect, _undo_rect, _cta_rect]
	if _decal_btn_rect.has_area():
		rects.append(_decal_btn_rect)
		interactive.append(_decal_btn_rect)
	if _decal_clear_rect.has_area():
		rects.append(_decal_clear_rect)
		interactive.append(_decal_clear_rect)
	if _lock_slot_rect.has_area():
		rects.append(_lock_slot_rect)
		interactive.append(_lock_slot_rect)
	if _lock_outfit_rect.has_area():
		rects.append(_lock_outfit_rect)
		interactive.append(_lock_outfit_rect)
	if _secondary_cta_rect.has_area():
		rects.append(_secondary_cta_rect)
		interactive.append(_secondary_cta_rect)
	for tr in _tab_rects:
		rects.append(tr)
		interactive.append(tr)
	for dr in _dye_rects:
		rects.append(dr)
		interactive.append(dr)
	if _decal_popup_open:
		rects.append(_decal_popup_rect)
		if _decal_mc_import_rect.has_area():
			rects.append(_decal_mc_import_rect)
			interactive.append(_decal_mc_import_rect)
		for ds in _decal_slot_rects:
			var dsr := ds["rect"] as Rect2
			rects.append(dsr)
			interactive.append(dsr)
		if _decal_prev_rect.has_area():
			rects.append(_decal_prev_rect)
			interactive.append(_decal_prev_rect)
		if _decal_next_rect.has_area():
			rects.append(_decal_next_rect)
			interactive.append(_decal_next_rect)
	else:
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
		"mode": mode,
		"compact": _is_compact,
		"mid": _is_mid,
		"overflow": overflow,
		"internal_overlaps": internal_overlaps,
		"panel_rect": _panel_rect,
		"stage_rect": _stage_rect,
		"decal_btn_rect": _decal_btn_rect,
		"card_count": _card_rects.size(),
	}


func _reset_draft() -> void:
	_draft_eq = closet.equipped.duplicate(true) if closet != null else {"outfit": "base_daily", "bottom": "", "shoes": "shoes_boots", "hat": "", "glasses": "", "clip": "", "back": ""}
	_draft_var = closet.equipped_variant.duplicate(true) if closet != null else {"outfit": 0, "bottom": 0, "shoes": 0, "hat": 0, "glasses": 0, "clip": 0, "back": 0}
	_draft_design = closet.worn_design.duplicate(true) if closet != null else {}
	_bottom_explicitly_cleared = false
	var cur_bot := String(_draft_eq.get("bottom", ""))
	if not cur_bot.is_empty():
		_stashed_bottom = {
			"id": cur_bot,
			"dye": int(_draft_var.get("bottom", 0)),
			"design": String(_draft_design.get("bottom", "")),
		}
	elif closet != null:
		_stashed_bottom = closet.default_fallback_bottom()
	else:
		_stashed_bottom = {"id": "skirt_pleated", "dye": 0, "design": ""}
	_active_dye = clampi(int(_draft_var.get(_active_slot(), 0)), 0, Maker.DYES.size() - 1)


func _active_slot() -> String:
	if _tab_id == "all":
		return _focus_edit_slot if IsleClosetScript.VALID_SLOTS.has(_focus_edit_slot) else "outfit"
	return "outfit" if _tab_id == "wetsuit" else _tab_id


func _owns_garment_any(gid: String) -> bool:
	if _is_free_wardrobe_active():
		return gid.is_empty() or not IsleClosetScript.slot_for_garment(gid).is_empty()
	if closet == null:
		return false
	if closet.owns_any_variant(gid):
		return true
	var mid := IsleClosetScript.maker_id_for_garment(gid)
	return mid != gid and closet.owns_any_variant(mid)


func _owns_garment_dye(gid: String, di: int) -> bool:
	if _is_free_wardrobe_active():
		if di < 0 or di >= Maker.DYES.size():
			return false
		return gid.is_empty() or not IsleClosetScript.slot_for_garment(gid).is_empty()
	if closet == null or gid.is_empty():
		return true
	if di == 0 and (gid == "base_daily" or gid == "shoes_boots"):
		return true
	if closet.owns(gid, di):
		return true
	var mid := IsleClosetScript.maker_id_for_garment(gid)
	return mid != gid and closet.owns(mid, di)


func _count_stock_for_tab(check_tab: String) -> int:
	if mode != "boutique_fitting" or db == null:
		return 0
	if _tab_stock_dirty:
		_tab_stock_dirty = false
		_tab_stock_counts.clear()
		_tab_stock_counts["all"] = _boutique_stock.size()
		for gid_k in _boutique_stock.keys():
			var gid := String(gid_k)
			var gdef := db.get_garment_def(gid)
			var is_ws := bool(gdef.get("wetsuit", false))
			var k := "wetsuit" if is_ws else String(gdef.get("slot", IsleClosetScript.slot_for_garment(gid)))
			_tab_stock_counts[k] = int(_tab_stock_counts.get(k, 0)) + 1
	return int(_tab_stock_counts.get(check_tab, 0))


func _real_garments_for_tab() -> Array[Dictionary]:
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
		if _tab_id == "all":
			if mode == "boutique_fitting":
				if not _boutique_stock.has(gid):
					continue
			elif not _is_free_wardrobe_active():
				continue
			out.append(gd)
			continue
		if _tab_id == "wetsuit":
			if not is_ws:
				continue
		else:
			if is_ws or slot != _tab_id:
				continue
		if mode == "boutique_fitting":
			if not _boutique_stock.has(gid):
				continue
		else:
			if closet != null and not _owns_garment_any(gid):
				continue
		out.append(gd)
	return out


func _items_for_tab() -> Array[Dictionary]:
	if not _tab_items_dirty:
		return _tab_items_cache
	_tab_items_dirty = false
	var real := _real_garments_for_tab()
	_tab_items_cache.clear()
	if _tab_id != "all" and OPTIONAL_SLOTS.has(_tab_id) and (mode == "wardrobe" or not real.is_empty()):
		_tab_items_cache.append({"id": "", "slot": _tab_id, "name": "摘下", "short": "摘下", "unequip": true})
	_tab_items_cache.append_array(real)
	return _tab_items_cache


func _apply_smart_slot_draft(sl: String, gid: String, use_dye: int) -> void:
	_focus_edit_slot = sl
	var prev_gid := String(_draft_eq.get(sl, ""))
	if gid.is_empty():
		if sl == "outfit":
			gid = "base_daily"
			use_dye = 0
		elif sl == "shoes":
			gid = "shoes_barefoot" if _owns_garment_dye("shoes_barefoot", 0) else "shoes_boots"
			use_dye = 0
		else:
			if sl == "bottom":
				_bottom_explicitly_cleared = true
			_draft_eq[sl] = ""
			_draft_var[sl] = 0
			_draft_design.erase(sl)
			_active_dye = 0
			return
	var was_full_dress := (sl == "outfit") and IsleClosetScript.is_full_dress(prev_gid)
	var now_full_dress := (sl == "outfit") and IsleClosetScript.is_full_dress(gid)
	if now_full_dress:
		var cur_b := String(_draft_eq.get("bottom", ""))
		if not cur_b.is_empty():
			_stashed_bottom = {
				"id": cur_b,
				"dye": int(_draft_var.get("bottom", 0)),
				"design": String(_draft_design.get("bottom", "")),
			}
		_draft_eq["bottom"] = ""
		_draft_var["bottom"] = 0
		_draft_design.erase("bottom")
	# Picking a bottom while wearing a full dress swaps the full dress to a separate top so the bottom is visible & valid!
	if sl == "bottom" and IsleClosetScript.is_full_dress(String(_draft_eq.get("outfit", ""))):
		_draft_eq["outfit"] = "base_daily"
		_draft_var["outfit"] = 0
		_draft_design.erase("outfit")
	_draft_eq[sl] = gid
	_draft_var[sl] = use_dye
	if gid != prev_gid:
		_draft_design.erase(sl)
	if sl == "bottom":
		_bottom_explicitly_cleared = false
		_stashed_bottom = {
			"id": gid,
			"dye": use_dye,
			"design": String(_draft_design.get("bottom", "")),
		}
	elif sl == "outfit" and was_full_dress and not now_full_dress:
		if String(_draft_eq.get("bottom", "")).is_empty() and not _bottom_explicitly_cleared:
			var sb_id := String(_stashed_bottom.get("id", ""))
			if not sb_id.is_empty():
				_draft_eq["bottom"] = sb_id
				_draft_var["bottom"] = int(_stashed_bottom.get("dye", 0))
				var sb_des := String(_stashed_bottom.get("design", ""))
				if not sb_des.is_empty() and designs != null and not designs.get_slot_by_id(sb_des).is_empty():
					_draft_design["bottom"] = sb_des
	_active_dye = use_dye


func select_garment_in_draft(sl: String, gid: String, preferred_dye: int = -1) -> void:
	## Programmatic & UI helper for selecting a garment with full smart top/bottom memory & 3D reaction.
	_focus_edit_slot = sl
	if gid.is_empty():
		_apply_smart_slot_draft(sl, "", 0)
		if _fitting_stage != null:
			_fitting_stage.set_focus_slot(sl, true)
		_rebuild_preview(sl)
		queue_redraw()
		return
	var use_dye := preferred_dye if preferred_dye >= 0 else _active_dye
	var resolved_gid := gid
	if _is_free_wardrobe_active():
		use_dye = clampi(use_dye, 0, Maker.DYES.size() - 1)
	elif mode == "boutique_fitting" and _boutique_stock.has(gid):
		var v_dyes := _valid_dyes_for_garment(gid)
		if not (use_dye in v_dyes):
			use_dye = v_dyes[0]
			for cand_d in v_dyes:
				if not _owns_garment_dye(gid, cand_d):
					use_dye = cand_d
					break
	elif closet != null:
		if not closet.owns(resolved_gid, use_dye):
			var alt_mid := IsleClosetScript.maker_id_for_garment(gid)
			if alt_mid != gid and closet.owns_any_variant(alt_mid) and not closet.owns_any_variant(gid):
				resolved_gid = alt_mid
			if not closet.owns(resolved_gid, use_dye):
				var owned_arr: Array = closet.owned.get(resolved_gid, [0]) as Array
				use_dye = int(owned_arr[0]) if not owned_arr.is_empty() else 0
	_apply_smart_slot_draft(sl, resolved_gid, use_dye)
	if _fitting_stage != null:
		_fitting_stage.set_focus_slot(sl, true)
	_rebuild_preview(sl)
	queue_redraw()


func apply_decal_in_draft(sl: String, design_id: String) -> bool:
	if sl not in IsleClosetScript.DESIGNABLE_SLOTS:
		return false
	var cur_g := String(_draft_eq.get(sl, ""))
	if cur_g.is_empty() or cur_g in IsleClosetScript.WETSUIT_IDS:
		return false
	_focus_edit_slot = sl
	if design_id.is_empty():
		_draft_design.erase(sl)
	else:
		if designs == null or designs.get_slot_by_id(design_id).is_empty():
			return false
		_draft_design[sl] = design_id
	if sl == "bottom":
		_stashed_bottom["design"] = String(_draft_design.get("bottom", ""))
	_rebuild_preview(sl)
	queue_redraw()
	return true


func _compose_draft_recipe() -> Dictionary:
	var r0 := base_recipe if not base_recipe.is_empty() else IsleOnboardingScript.get_preset_base_recipe("clover")
	if _temp_closet == null:
		_temp_closet = IsleClosetScript.new()
	_temp_closet.equipped = _draft_eq
	_temp_closet.equipped_variant = _draft_var
	_temp_closet.worn_design = _draft_design
	return _temp_closet.apply_to_recipe(r0, designs)


func _rebuild_preview(reaction_slot: String = "") -> void:
	var composed := _compose_draft_recipe()
	if _fitting_stage != null:
		_fitting_stage.apply_preview_recipe(composed, reaction_slot)
	if DisplayServer.get_name() == "headless":
		var im := VoxelBaker.render_recipe_pose(composed, 0, false)
		if im != null and not im.is_empty():
			_preview_tex = ImageTexture.create_from_image(im)


func _bake_garment_thumb_now(slot: String, gid: String, dye: int, key: String) -> ImageTexture:
	var vox_im := VoxelBaker.render_garment_icon(gid, slot, dye)
	if vox_im != null and not vox_im.is_empty():
		var used := vox_im.get_used_rect()
		if used.has_area():
			var side := maxi(24, maxi(used.size.x, used.size.y) + 2)
			var sq := Image.create_empty(side, side, false, Image.FORMAT_RGBA8)
			sq.fill(Color(0.0, 0.0, 0.0, 0.0))
			var ox := (side - used.size.x) / 2
			var oy := (side - used.size.y) / 2
			sq.blit_rect(vox_im, used, Vector2i(ox, oy))
			var tex_sq := ImageTexture.create_from_image(sq)
			_thumb_cache[key] = tex_sq
			_thumb_lru.append(key)
			while _thumb_lru.size() > MAX_THUMB_CACHE:
				var evict_k: String = _thumb_lru.pop_front()
				_thumb_cache.erase(evict_k)
			return tex_sq
	return null


func _get_garment_thumb(slot: String, gid: String, dye: int) -> ImageTexture:
	if gid.is_empty():
		return null
	var key := "%s:%d" % [gid, dye]
	if _thumb_cache.has(key):
		return _thumb_cache[key] as ImageTexture
	if DisplayServer.get_name() == "headless":
		return _bake_garment_thumb_now(slot, gid, dye, key)
	if not _thumb_queued_keys.has(key):
		_thumb_queued_keys[key] = true
		_thumb_bake_queue.append({"slot": slot, "gid": gid, "dye": dye, "key": key})
		set_process(true)
	return null


func _show_decal_controls() -> bool:
	if mode != "wardrobe":
		return false
	var sl := _active_slot()
	if sl not in IsleClosetScript.DESIGNABLE_SLOTS:
		return false
	var gid := String(_draft_eq.get(sl, ""))
	return not gid.is_empty() and not (gid in IsleClosetScript.WETSUIT_IDS)


func _get_decal_slot_thumb(dslot: Dictionary) -> ImageTexture:
	var did := String(dslot.get("id", ""))
	var px_s := String(dslot.get("px", ""))
	if did.is_empty() or px_s.is_empty():
		return null
	var key := "%s:%d" % [did, px_s.hash()]
	if _decal_tex_cache.has(key):
		return _decal_tex_cache[key] as ImageTexture
	var kind_s := String(dslot.get("kind", "s16"))
	var dim := 32 if kind_s == "p32" else 16
	if px_s.length() < dim * dim:
		return null
	var pal := IsleTownHallScript.FLAG_PALETTE_HEX
	var im := Image.create_empty(dim, dim, false, Image.FORMAT_RGBA8)
	for y in range(dim):
		for x in range(dim):
			var ch := px_s.substr(y * dim + x, 1)
			var ci := clampi(("0x" + ch).hex_to_int(), 0, pal.size() - 1)
			im.set_pixel(x, y, Color(String(pal[ci])))
	var tex := ImageTexture.create_from_image(im)
	_decal_tex_cache[key] = tex
	return tex


func _available_design_entries() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if designs == null:
		return out
	for sv in designs.slots:
		if sv is Dictionary:
			var sd := sv as Dictionary
			if not String(sd.get("px", "")).is_empty():
				out.append(sd)
	return out


func _compute_layout() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	_ui_tier = M.ui_tier(vs)
	_is_compact = (_ui_tier == M.TIER_TINY)
	_is_mid = (_ui_tier == M.TIER_WIDE_SHORT)
	var pw := 528.0 if _is_compact else (620.0 if _is_mid else 652.0)
	var ph := 348.0 if (_is_compact or _is_mid) else 404.0
	pw = minf(pw, vs.x - 10.0)
	ph = minf(ph, vs.y - 10.0)
	var px := roundf((vs.x - pw) * 0.5)
	var py := roundf((vs.y - ph) * 0.5)
	_panel_rect = Rect2(px, py, pw, ph)

	var pad := 10.0 if _is_compact else 12.0
	var hdr_h := 24.0
	_close_rect = Rect2(px + pw - pad - 24.0, py + pad, 24.0, hdr_h)

	_tab_defs = _build_active_tab_defs()
	var valid_tab := false
	for td in _tab_defs:
		if String(td["id"]) == _tab_id:
			valid_tab = true
			break
	if not valid_tab and not _tab_defs.is_empty():
		_tab_id = String(_tab_defs[0]["id"])

	_tab_rects.clear()
	var ty := py + pad + hdr_h + 5.0
	var th := 24.0
	var tgap := 3.0 if _tab_defs.size() >= 9 else 4.0
	var tw := floorf((pw - pad * 2.0 - tgap * float(maxi(0, _tab_defs.size() - 1))) / float(maxi(1, _tab_defs.size())))
	for i in range(_tab_defs.size()):
		_tab_rects.append(Rect2(px + pad + float(i) * (tw + tgap), ty, tw, th))

	var foot_h := 30.0
	var body_y := ty + th + 5.0
	var body_h := (py + ph - pad - foot_h - 5.0) - body_y
	_body_rect = Rect2(px + pad, body_y, pw - pad * 2.0, body_h)

	# LEFT COLUMN: Full-Height Boutique Mirror Stage (head-to-toe + pedestal!) + Turntable Row
	var left_w := 156.0 if _is_compact else 184.0
	var turn_h := 22.0
	var stage_top := body_y + 6.0
	var stage_h := body_h - turn_h - 16.0
	var stage_w := left_w - 12.0
	_stage_rect = Rect2(roundf(_body_rect.position.x + (left_w - stage_w) * 0.5), roundf(stage_top), roundf(stage_w), roundf(stage_h))
	if _fitting_stage != null:
		_fitting_stage.position = _stage_rect.position
		_fitting_stage.size = _stage_rect.size

	var turn_y := _stage_rect.end.y + 4.0
	var rot_btn_w := 22.0 if _is_compact else 24.0
	var zoom_w := 36.0 if _is_compact else 40.0
	var mid_gap := 3.0
	_rot_l_rect = Rect2(_stage_rect.position.x, turn_y, rot_btn_w, turn_h)
	_rot_r_rect = Rect2(_stage_rect.end.x - rot_btn_w, turn_y, rot_btn_w, turn_h)
	_zoom_btn_rect = Rect2(_rot_r_rect.position.x - mid_gap - zoom_w, turn_y, zoom_w, turn_h)
	_rot_mid_rect = Rect2(_rot_l_rect.end.x + mid_gap, turn_y, maxf(28.0, _zoom_btn_rect.position.x - _rot_l_rect.end.x - mid_gap * 2.0), turn_h)

	# RIGHT COLUMN: Unified Dye Swatches & Decal Strip at Top + Garment Grid Below!
	var right_x := _body_rect.position.x + left_w + 8.0
	var right_w := _body_rect.end.x - right_x - 8.0
	var bar_h := 24.0
	var bar_y := body_y + 6.0
	_toolbar_rect = Rect2(right_x, bar_y, right_w, bar_h)

	var has_decal := _show_decal_controls()
	var d_sz := 13.0 if _is_compact else 15.0
	var d_gap := 3.0 if _is_compact else 4.0
	var lbl_reserve := 34.0 if _is_compact else 42.0
	_dye_rects.clear()
	var dx0 := right_x + lbl_reserve
	var dy0 := roundf(bar_y + (bar_h - d_sz) * 0.5)
	for di in range(Maker.DYES.size()):
		_dye_rects.append(Rect2(dx0 + float(di) * (d_sz + d_gap), dy0, d_sz, d_sz))

	if has_decal:
		var sl := _active_slot()
		var cur_did := String(_draft_design.get(sl, ""))
		var dyes_end_x := (_dye_rects[_dye_rects.size() - 1].end.x + 6.0) if not _dye_rects.is_empty() else (right_x + 180.0)
		var avail_dec_w := maxf(54.0, _toolbar_rect.end.x - dyes_end_x)
		var use_dec_w := minf(116.0, avail_dec_w)
		var dec_x := _toolbar_rect.end.x - use_dec_w
		if cur_did.is_empty():
			_decal_btn_rect = Rect2(roundf(dec_x), bar_y, roundf(use_dec_w), bar_h)
			_decal_clear_rect = Rect2()
		else:
			var clr_w := 22.0
			_decal_btn_rect = Rect2(roundf(dec_x), bar_y, maxf(30.0, roundf(use_dec_w) - clr_w - 3.0), bar_h)
			_decal_clear_rect = Rect2(_decal_btn_rect.end.x + 3.0, bar_y, clr_w, bar_h)
	else:
		_decal_btn_rect = Rect2()
		_decal_clear_rect = Rect2()
		_decal_popup_open = false

	var grid_top := _toolbar_rect.end.y + 5.0
	var cols := 4
	var rows := 3 if _ui_tier == M.TIER_DESKTOP else 2
	var gap := 6.0
	var pg_h := 22.0
	var list := _items_for_tab()
	var per_page := cols * rows
	_total_pages = maxi(1, int(ceil(float(maxi(1, list.size())) / float(per_page))))
	_page = clampi(_page, 0, _total_pages - 1)
	var pg_y := _body_rect.end.y - pg_h - 4.0
	var grid_bottom := (pg_y - 5.0) if _total_pages > 1 else (_body_rect.end.y - 6.0)
	var grid_h := maxf(64.0, grid_bottom - grid_top)
	var cw := floorf((right_w - gap * float(cols - 1)) / float(cols))
	var ch := floorf((grid_h - gap * float(rows - 1)) / float(rows))

	_card_rects.clear()
	for i in range(per_page):
		var idx := _page * per_page + i
		if idx >= list.size():
			break
		var r_i := i / cols
		var c_i := i % cols
		_card_rects.append({
			"rect": Rect2(right_x + float(c_i) * (cw + gap), grid_top + float(r_i) * (ch + gap), cw, ch),
			"item": list[idx],
		})
	_pag_bar_rect = Rect2(right_x, pg_y, right_w, pg_h)
	if _total_pages > 1:
		# Exact width match to M.draw_pagination_bar(_pag_bar_rect, _page, _total_pages, _is_compact)!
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
	if mode == "boutique_fitting":
		var cta_w := 98.0 if _is_compact else 112.0
		var sec_w := 88.0 if _is_compact else 102.0
		var undo_w := foot_h + M.SP_4
		_cta_rect = Rect2(px + pw - pad - cta_w, foot_y, cta_w, foot_h)
		_secondary_cta_rect = Rect2(_cta_rect.position.x - sec_w - 6.0, foot_y, sec_w, foot_h)
		_undo_rect = Rect2(_secondary_cta_rect.position.x - undo_w - 6.0, foot_y, undo_w, foot_h)
		_lock_slot_rect = Rect2()
		_lock_outfit_rect = Rect2()
	else:
		var cta_w := 116.0 if _is_compact else 132.0
		var undo_w := foot_h + M.SP_4
		_cta_rect = Rect2(px + pw - pad - cta_w, foot_y, cta_w, foot_h)
		_secondary_cta_rect = Rect2()
		_undo_rect = Rect2(_cta_rect.position.x - undo_w - 6.0, foot_y, undo_w, foot_h)
		var lk_w := 56.0 if _is_compact else 68.0
		var lk_gap := 4.0 if _is_compact else 6.0
		_lock_slot_rect = Rect2(roundf(px + pad), foot_y, lk_w, foot_h)
		_lock_outfit_rect = Rect2(roundf(_lock_slot_rect.end.x + lk_gap), foot_y, lk_w, foot_h)

	if _decal_popup_open:
		_layout_decal_popup(right_x, grid_top, right_w, _body_rect.end.y - grid_top - 6.0)
	else:
		_decal_popup_rect = Rect2()
		_decal_slot_rects.clear()
		_decal_prev_rect = Rect2()
		_decal_next_rect = Rect2()
		_decal_mc_import_rect = Rect2()


func _layout_decal_popup(rx: float, ry: float, rw: float, rh: float) -> void:
	_decal_popup_rect = Rect2(rx, ry, rw, rh)
	_decal_slot_rects.clear()
	var list := _available_design_entries()
	var cols := 4
	var rows := 2
	var per_p := cols * rows
	_decal_total_pages = maxi(1, int(ceil(float(maxi(1, list.size())) / float(per_p))))
	_decal_page = clampi(_decal_page, 0, _decal_total_pages - 1)
	var pad_p := 8.0
	var hdr_p := 22.0
	var mc_w := 52.0 if _is_compact else 74.0
	_decal_mc_import_rect = Rect2(roundf(rx + rw - pad_p - mc_w), roundf(ry + pad_p - 1.0), mc_w, hdr_p)
	var pg_p := 22.0 if _decal_total_pages > 1 else 0.0
	var gx := rx + pad_p
	var gy := ry + pad_p + hdr_p + 4.0
	var gw := rw - pad_p * 2.0
	var gh := maxf(48.0, rh - pad_p * 2.0 - hdr_p - 4.0 - (pg_p + 6.0 if pg_p > 0.0 else 0.0))
	var gap := 6.0
	var cw := floorf((gw - gap * float(cols - 1)) / float(cols))
	var ch := floorf((gh - gap * float(rows - 1)) / float(rows))
	for i in range(per_p):
		var idx := _decal_page * per_p + i
		if idx >= list.size():
			break
		var r_i := i / cols
		var c_i := i % cols
		var dslot := list[idx]
		_decal_slot_rects.append({
			"id": String(dslot.get("id", "")),
			"name": String(dslot.get("name", "图案")),
			"slot_data": dslot,
			"rect": Rect2(gx + float(c_i) * (cw + gap), gy + float(r_i) * (ch + gap), cw, ch),
		})
	if _decal_total_pages > 1:
		var py_b := ry + rh - pad_p - pg_p
		var bw := 22.0
		var mw := 46.0
		var x0 := roundf(rx + (rw - (bw * 2.0 + mw + 8.0)) * 0.5)
		_decal_prev_rect = Rect2(x0, py_b, bw, pg_p)
		_decal_next_rect = Rect2(x0 + bw + 4.0 + mw + 4.0, py_b, bw, pg_p)
	else:
		_decal_prev_rect = Rect2()
		_decal_next_rect = Rect2()


func _collect_hit_rects() -> Dictionary:
	var hits: Dictionary = {
		"close": _close_rect,
		"rot_l": _rot_l_rect,
		"rot_mid": _rot_mid_rect,
		"zoom_btn": _zoom_btn_rect,
		"rot_r": _rot_r_rect,
		"undo": _undo_rect,
		"cta": _cta_rect,
	}
	if _decal_btn_rect.has_area():
		hits["decal_btn"] = _decal_btn_rect
	if _decal_clear_rect.has_area():
		hits["decal_clear"] = _decal_clear_rect
	if _lock_slot_rect.has_area():
		hits["lock_slot"] = _lock_slot_rect
	if _lock_outfit_rect.has_area():
		hits["lock_outfit"] = _lock_outfit_rect
	if _secondary_cta_rect.has_area():
		hits["sec_cta"] = _secondary_cta_rect
	for ti in range(_tab_rects.size()):
		hits["tab_%d" % ti] = _tab_rects[ti]
	for di in range(_dye_rects.size()):
		hits["dye_%d" % di] = _dye_rects[di]
	if _decal_popup_open:
		if _decal_mc_import_rect.has_area():
			hits["decal_mc_import"] = _decal_mc_import_rect
		for si in range(_decal_slot_rects.size()):
			hits["decal_slot_%d" % si] = _decal_slot_rects[si]["rect"] as Rect2
		if _decal_prev_rect.has_area():
			hits["decal_prev"] = _decal_prev_rect
		if _decal_next_rect.has_area():
			hits["decal_next"] = _decal_next_rect
		return hits
	if _total_pages > 1:
		if _page_prev_rect.has_area():
			hits["pag_prev"] = _page_prev_rect
		if _page_next_rect.has_area():
			hits["pag_next"] = _page_next_rect
	for ci in range(_card_rects.size()):
		hits["card_%d" % ci] = _card_rects[ci]["rect"] as Rect2
	return hits


func _trigger_boutique_checkout(wear_now: bool) -> void:
	var cart := get_fitting_cart()
	if cart.is_empty():
		_status_msg = "请先挑选未拥有的服饰"
		ValleyPocketUiTheme.play_sfx("deny", self)
		queue_redraw()
		return
	var total := get_fitting_cart_total()
	if _wallet_available() < total:
		_status_msg = "余额不足"
		ValleyPocketUiTheme.play_sfx("deny", self)
		queue_redraw()
		return
	ValleyPocketUiTheme.play_sfx("confirm", self)
	if _fitting_stage != null:
		_fitting_stage.trigger_reaction("confirm")
	boutique_checkout_requested.emit(cart, _draft_eq.duplicate(true), _draft_var.duplicate(true), wear_now)


func _unhandled_input(event: InputEvent) -> void:
	if not is_open or not _decal_popup_open:
		return
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		if (event as InputEventKey).keycode == KEY_ESCAPE:
			_decal_popup_open = false
			ValleyPocketUiTheme.play_sfx("close", self)
			_compute_layout()
			queue_redraw()
			get_viewport().set_input_as_handled()


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	_kstate.update(self, event, _collect_hit_rects())
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		var mp := mb.position
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			if _decal_popup_open:
				if _decal_page > 0:
					_decal_page -= 1
					ValleyPocketUiTheme.play_sfx("tab", self)
					_compute_layout()
					queue_redraw()
			elif _page > 0:
				_page -= 1
				ValleyPocketUiTheme.play_sfx("tab", self)
				_compute_layout()
				queue_redraw()
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			if _decal_popup_open:
				if _decal_page + 1 < _decal_total_pages:
					_decal_page += 1
					ValleyPocketUiTheme.play_sfx("tab", self)
					_compute_layout()
					queue_redraw()
			elif _page + 1 < _total_pages:
				_page += 1
				ValleyPocketUiTheme.play_sfx("tab", self)
				_compute_layout()
				queue_redraw()
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			if _decal_popup_open:
				_decal_popup_open = false
				ValleyPocketUiTheme.play_sfx("close", self)
				_compute_layout()
				queue_redraw()
			else:
				ValleyPocketUiTheme.play_sfx("close", self)
				close_modal()
			accept_event()
			return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		if _close_rect.has_point(mp) or not _panel_rect.has_point(mp):
			ValleyPocketUiTheme.play_sfx("close", self)
			close_modal()
			accept_event()
			return
		if _decal_popup_open:
			if _decal_mc_import_rect.has_area() and _decal_mc_import_rect.has_point(mp):
				ValleyPocketUiTheme.play_sfx("press", self)
				_open_mc_outfit_file_picker()
				accept_event()
				return
			if _decal_prev_rect.has_area() and _decal_prev_rect.has_point(mp):
				if _decal_page > 0:
					_decal_page -= 1
					ValleyPocketUiTheme.play_sfx("tab", self)
					_compute_layout()
					queue_redraw()
				accept_event()
				return
			if _decal_next_rect.has_area() and _decal_next_rect.has_point(mp):
				if _decal_page + 1 < _decal_total_pages:
					_decal_page += 1
					ValleyPocketUiTheme.play_sfx("tab", self)
					_compute_layout()
					queue_redraw()
				accept_event()
				return
			for ds in _decal_slot_rects:
				if (ds["rect"] as Rect2).has_point(mp):
					var did := String(ds["id"])
					apply_decal_in_draft(_active_slot(), did)
					_decal_popup_open = false
					_status_msg = ""
					ValleyPocketUiTheme.play_sfx("confirm", self)
					_compute_layout()
					queue_redraw()
					accept_event()
					return
			if not _decal_popup_rect.has_point(mp) and not (_decal_btn_rect.has_area() and _decal_btn_rect.has_point(mp)):
				_decal_popup_open = false
				ValleyPocketUiTheme.play_sfx("close", self)
				_compute_layout()
				queue_redraw()
				accept_event()
				return
		for ti in range(_tab_rects.size()):
			if _tab_rects[ti].has_point(mp):
				_tab_id = String(_tab_defs[ti]["id"])
				if _tab_id != "all":
					_focus_edit_slot = "outfit" if _tab_id == "wetsuit" else _tab_id
				_page = 0
				_tab_items_dirty = true
				_decal_popup_open = false
				_card_rects.clear()
				_active_dye = clampi(int(_draft_var.get(_active_slot(), 0)), 0, Maker.DYES.size() - 1)
				if _fitting_stage != null:
					_fitting_stage.set_focus_slot(_active_slot(), true)
				ValleyPocketUiTheme.play_sfx("tab", self)
				_compute_layout()
				queue_redraw()
				accept_event()
				return
		if _rot_l_rect.has_point(mp):
			if _fitting_stage != null:
				_fitting_stage.step_yaw(-1)
			ValleyPocketUiTheme.play_sfx("tab", self)
			queue_redraw()
			accept_event()
			return
		if _rot_mid_rect.has_point(mp):
			if _fitting_stage != null:
				_fitting_stage.reset_front()
			ValleyPocketUiTheme.play_sfx("tab", self)
			queue_redraw()
			accept_event()
			return
		if _zoom_btn_rect.has_point(mp):
			if _fitting_stage != null:
				_fitting_stage.toggle_zoom()
			ValleyPocketUiTheme.play_sfx("tab", self)
			queue_redraw()
			accept_event()
			return
		if _rot_r_rect.has_point(mp):
			if _fitting_stage != null:
				_fitting_stage.step_yaw(1)
			ValleyPocketUiTheme.play_sfx("tab", self)
			queue_redraw()
			accept_event()
			return
		if _decal_clear_rect.has_area() and _decal_clear_rect.has_point(mp):
			apply_decal_in_draft(_active_slot(), "")
			_decal_popup_open = false
			_status_msg = "已取下印花"
			ValleyPocketUiTheme.play_sfx("tab", self)
			_compute_layout()
			queue_redraw()
			accept_event()
			return
		if _decal_btn_rect.has_area() and _decal_btn_rect.has_point(mp):
			_decal_popup_open = not _decal_popup_open
			_decal_page = 0
			ValleyPocketUiTheme.play_sfx("tab", self)
			_compute_layout()
			queue_redraw()
			accept_event()
			return
		for di in range(_dye_rects.size()):
			if _dye_rects[di].has_point(mp):
				var sl := _active_slot()
				var cur_g := String(_draft_eq.get(sl, ""))
				if cur_g.is_empty():
					accept_event()
					return
				if not _can_use_dye_in_current_mode(cur_g, di):
					_status_msg = "此款式无该配色" if mode == "boutique_fitting" else "未拥有此配色"
					ValleyPocketUiTheme.play_sfx("deny", self)
					queue_redraw()
					accept_event()
					return
				_active_dye = di
				_draft_var[sl] = di
				if sl == "bottom":
					_stashed_bottom["dye"] = di
				_status_msg = ""
				_rebuild_preview(sl)
				ValleyPocketUiTheme.play_sfx("press", self)
				queue_redraw()
				accept_event()
				return
		if _total_pages > 1 and _page_prev_rect.has_point(mp):
			if _page > 0:
				_page -= 1
				ValleyPocketUiTheme.play_sfx("tab", self)
				_compute_layout()
				queue_redraw()
			accept_event()
			return
		if _total_pages > 1 and _page_next_rect.has_point(mp):
			if _page + 1 < _total_pages:
				_page += 1
				ValleyPocketUiTheme.play_sfx("tab", self)
				_compute_layout()
				queue_redraw()
			accept_event()
			return
		if _undo_rect.has_point(mp):
			_reset_draft()
			_rebuild_preview("")
			_status_msg = "已还原穿搭"
			ValleyPocketUiTheme.play_sfx("tab", self)
			_compute_layout()
			queue_redraw()
			accept_event()
			return
		if mode == "wardrobe" and _lock_slot_rect.has_area() and _lock_slot_rect.has_point(mp):
			var lock_sl := _active_slot()
			_focus_edit_slot = lock_sl
			ValleyPocketUiTheme.play_sfx("tab", self)
			wardrobe_lock_toggled.emit("slot", lock_sl)
			queue_redraw()
			accept_event()
			return
		if mode == "wardrobe" and _lock_outfit_rect.has_area() and _lock_outfit_rect.has_point(mp):
			ValleyPocketUiTheme.play_sfx("tab", self)
			wardrobe_lock_toggled.emit("outfit", "")
			queue_redraw()
			accept_event()
			return
		for c in _card_rects:
			if (c["rect"] as Rect2).has_point(mp):
				var it := c["item"] as Dictionary
				var gid := String(it.get("id", ""))
				var sl := String(it.get("slot", "outfit"))
				if bool(it.get("unequip", false)) or gid.is_empty():
					select_garment_in_draft(sl, "", 0)
					_status_msg = "已摘下"
					ValleyPocketUiTheme.play_sfx("tab", self)
					_compute_layout()
					queue_redraw()
					accept_event()
					return
				# In boutique fitting mode, clicking the currently tried-on store item reverts that slot (including worn_design) to pre-fitting!
				if mode == "boutique_fitting" and String(_draft_eq.get(sl, "")) == gid and closet != null and String(closet.equipped.get(sl, "")) != gid:
					var orig_g := String(closet.equipped.get(sl, ""))
					var orig_d := int(closet.equipped_variant.get(sl, 0))
					var orig_des := String(closet.worn_design.get(sl, ""))
					_apply_smart_slot_draft(sl, orig_g, orig_d)
					if not orig_des.is_empty():
						_draft_design[sl] = orig_des
					else:
						_draft_design.erase(sl)
					_status_msg = ""
					_rebuild_preview(sl)
					ValleyPocketUiTheme.play_sfx("tab", self)
					_compute_layout()
					queue_redraw()
					accept_event()
					return
				var pref_dye := _active_dye if (_tab_id != "all" or sl == _focus_edit_slot) else -1
				select_garment_in_draft(sl, gid, pref_dye)
				_status_msg = ""
				ValleyPocketUiTheme.play_sfx("confirm", self)
				_compute_layout()
				queue_redraw()
				accept_event()
				return
		if mode == "boutique_fitting" and _secondary_cta_rect.has_area() and _secondary_cta_rect.has_point(mp):
			_trigger_boutique_checkout(false)
			accept_event()
			return
		if _cta_rect.has_point(mp):
			if mode == "boutique_fitting":
				_trigger_boutique_checkout(true)
			else:
				ValleyPocketUiTheme.play_sfx("confirm", self)
				if _fitting_stage != null:
					_fitting_stage.trigger_reaction("confirm")
				var wd_out: Dictionary = {}
				for dsk in IsleClosetScript.DESIGNABLE_SLOTS:
					wd_out[dsk] = String(_draft_design.get(dsk, ""))
				wardrobe_apply_requested.emit(_draft_eq.duplicate(true), _draft_var.duplicate(true), wd_out)
			accept_event()
			return


func _draw() -> void:
	if not is_open:
		return
	_compute_layout()
	var f := M.get_body_font()
	if f == null:
		return
	draw_rect(Rect2(Vector2.ZERO, size), M.COL_BACKDROP, true)
	M.draw_chassis(self, _panel_rect, true, M.COL_PANEL)

	var pad := 10.0 if _is_compact else 12.0
	var hdr_h := 24.0
	var px := _panel_rect.position.x
	var py := _panel_rect.position.y
	M.draw_rainbow_emblem(self, Vector2(px + pad, roundf(py + pad + (hdr_h - 14.0) * 0.5)), 10.0)
	var hdr_title := "试衣间" if mode == "boutique_fitting" else "我的衣柜"
	var icon_tabs := _tab_rects[0].size.x < 64.0
	if icon_tabs:
		for tab in _tab_defs:
			if tab.id == _tab_id:
				hdr_title += " · " + String(tab.label)
				break
	M.draw_text(self, f, Vector2(px + pad + 30.0, M.text_baseline_y(py + pad, hdr_h, 12)), hdr_title, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, M.COL_INK_DEEP, true)
	if mode == "boutique_fitting":
		var w_txt := "余 %s G" % IsleWalletScript.format_number(_wallet_available())
		var w_w := clampf(M.measure_text_px(w_txt, 12) + 38.0, 86.0, 168.0)
		M.draw_status_pill(self, Rect2(_close_rect.position.x - w_w - 8.0, py + pad + 2.0, w_w, hdr_h - 4.0), "coin", w_txt, "ok")
	M.draw_icon_keycap(self, _close_rect, "close", "", "normal", _kstate.is_pressed("close"), _kstate.is_hovered("close"))

	for ti in range(_tab_rects.size()):
		var t_def := _tab_defs[ti]
		var tid := String(t_def["id"])
		var active := (tid == _tab_id)
		var t_tag := "tab_%d" % ti
		var lbl := "" if icon_tabs else String(t_def["label"])
		var tr := _tab_rects[ti]
		M.draw_icon_keycap(self, tr, String(t_def["icon"]), lbl, "mint" if active else "normal", _kstate.is_pressed(t_tag), _kstate.is_hovered(t_tag))
		if mode == "boutique_fitting" and tid != "all" and _count_stock_for_tab(tid) > 0 and not active:
			draw_rect(Rect2(tr.end.x - 6.0, tr.position.y + 3.0, 3.0, 3.0), Color("#469E6A"), true)

	M.draw_lcd_screen(self, _body_rect, false, true)
	var left_w := 156.0 if _is_compact else 184.0
	var div_x := _body_rect.position.x + left_w
	M.draw_hairline(self, div_x, _body_rect.position.y + 8.0, _body_rect.size.y - 16.0, true, M.COL_RULE)

	# Left Column: Full-Height 3D Mirror Stage + Turntable & Zoom Row
	if DisplayServer.get_name() == "headless" and _preview_tex != null:
		M._draw_round_box(self, _stage_rect, Color("#EDE5D5"), M.COL_RULE, 1, 8)
		var dims := _preview_tex.get_size() * 2.0
		draw_texture_rect(_preview_tex, Rect2(Vector2(roundf(_stage_rect.position.x + (_stage_rect.size.x - dims.x) * 0.5), roundf(_stage_rect.position.y + (_stage_rect.size.y - dims.y) * 0.5)), dims), false)

	var heading_lbl := _fitting_stage.get_heading_label() if _fitting_stage != null else "正面"
	var is_zoomed := _fitting_stage.zoom_in if _fitting_stage != null else false
	M.draw_icon_keycap(self, _rot_l_rect, "chevron_left", "", "normal", _kstate.is_pressed("rot_l"), _kstate.is_hovered("rot_l"))
	M.draw_icon_keycap(self, _rot_mid_rect, "", heading_lbl, "normal", _kstate.is_pressed("rot_mid"), _kstate.is_hovered("rot_mid"))
	M.draw_icon_keycap(self, _zoom_btn_rect, "", "全身" if is_zoomed else "近景", "mint" if is_zoomed else "normal", _kstate.is_pressed("zoom_btn"), _kstate.is_hovered("zoom_btn"))
	M.draw_icon_keycap(self, _rot_r_rect, "chevron_right", "", "normal", _kstate.is_pressed("rot_r"), _kstate.is_hovered("rot_r"))

	# Right Column Top Toolbar: Dye Swatch Beans + Inline Decal Picker
	M._draw_round_box(self, _toolbar_rect, Color("#F4EFE3"), M.COL_RULE, 1, 6)
	var dye_lbl := String(Maker.DYES[_active_dye])
	var lbl_w := 32.0 if _is_compact else 40.0
	M.draw_text(self, f, Vector2(_toolbar_rect.position.x + 4.0, M.text_baseline_y(_toolbar_rect.position.y, _toolbar_rect.size.y, 12)), dye_lbl, HORIZONTAL_ALIGNMENT_CENTER, lbl_w - 4.0, 12, M.COL_SCREEN_DIM)
	var cur_g := String(_draft_eq.get(_active_slot(), ""))
	for di in range(_dye_rects.size()):
		var dr := _dye_rects[di]
		var sw_col := Color("#D8CEBE")
		if di > 0 and di < Maker.RAMPS.size() and not (Maker.RAMPS[di] as Array).is_empty():
			var hex_i := int((Maker.RAMPS[di] as Array)[2])
			sw_col = Color.hex((hex_i << 8) | 255)
		var avail_d := cur_g.is_empty() or _can_use_dye_in_current_mode(cur_g, di)
		var owned_d := (not cur_g.is_empty()) and _owns_garment_dye(cur_g, di)
		if not avail_d:
			sw_col = sw_col.lerp(Color("#D4CEC0"), 0.68)
		var is_sel_d := (di == _active_dye)
		var is_hov_d := _kstate.is_hovered("dye_%d" % di)
		var bd_c := M.COL_HOT if is_sel_d else (M.COL_INK if (is_hov_d and avail_d) else (M.COL_LINE if avail_d else Color("#B5AC9A")))
		M._draw_round_box(self, dr, sw_col, bd_c, 2 if (is_sel_d or (is_hov_d and avail_d)) else 1, int(roundf(dr.size.x * 0.45)))
		if not avail_d:
			var cx := roundf(dr.get_center().x)
			var cy := roundf(dr.get_center().y)
			draw_rect(Rect2(cx - 2.0, cy - 1.0, 5.0, 1.0), Color("#8B8376"), true)
		elif mode == "boutique_fitting" and owned_d:
			draw_rect(Rect2(dr.end.x - 4.0, dr.position.y + 1.0, 3.0, 3.0), Color("#3E9A64"), true)

	if _decal_btn_rect.has_area():
		var sl_d := _active_slot()
		var cur_did := String(_draft_design.get(sl_d, ""))
		var dec_lbl := "贴花"
		if not cur_did.is_empty() and designs != null:
			var dslot := designs.get_slot_by_id(cur_did)
			dec_lbl = String(dslot.get("name", "已贴花"))
		var dec_tone := "mint" if (_decal_popup_open or not cur_did.is_empty()) else "normal"
		M.draw_icon_keycap(self, _decal_btn_rect, "shirt_pen", M.fit_text_px(dec_lbl, maxf(18.0, _decal_btn_rect.size.x - 24.0), 12), dec_tone, _kstate.is_pressed("decal_btn"), _kstate.is_hovered("decal_btn"))
	if _decal_clear_rect.has_area():
		M.draw_icon_keycap(self, _decal_clear_rect, "close", "", "normal", _kstate.is_pressed("decal_clear"), _kstate.is_hovered("decal_clear"))

	# Right Column Body: Decal Picker Overlay OR Garment Grid
	if _decal_popup_open and _decal_popup_rect.has_area():
		_draw_decal_popup(f)
	else:
		_draw_garment_grid(f, div_x)

	# Footer
	if mode == "boutique_fitting":
		var cart := get_fitting_cart()
		var cart_tot := get_fitting_cart_total()
		var w_avail := _wallet_available()
		var can_pay := (not cart.is_empty()) and (w_avail >= cart_tot)
		var st_x := px + pad
		var st_max_w := maxf(48.0, _undo_rect.position.x - st_x - 8.0)
		var pill_r := Rect2(st_x, _cta_rect.position.y + 3.0, st_max_w, _cta_rect.size.y - 6.0)
		if not _status_msg.is_empty():
			M.draw_status_pill(self, pill_r, "alert", _status_msg, "danger", false)
		elif not cart.is_empty() and w_avail < cart_tot:
			var diff_s := "%d 件 · 差 %s G" % [cart.size(), IsleWalletScript.format_number(cart_tot - w_avail)]
			M.draw_status_pill(self, pill_r, "alert", diff_s, "danger", false)
		elif not cart.is_empty():
			var tot_s := "已选 %d 件 · %s G" % [cart.size(), IsleWalletScript.format_number(cart_tot)]
			if M.measure_text_px(tot_s, 12) + 28.0 > st_max_w:
				tot_s = "%d 件 · %s G" % [cart.size(), IsleWalletScript.format_number(cart_tot)]
			M.draw_status_pill(self, pill_r, "bag", tot_s, "ok", false)
		M.draw_icon_keycap(self, _undo_rect, "undo", "", "normal", _kstate.is_pressed("undo"), _kstate.is_hovered("undo"))
		M.draw_icon_keycap(self, _secondary_cta_rect, "package" if can_pay else "", "收入衣柜", "normal" if can_pay else "locked", can_pay and _kstate.is_pressed("sec_cta"), can_pay and _kstate.is_hovered("sec_cta"))
		M.draw_icon_keycap(self, _cta_rect, "check" if can_pay else "", "换上买下", "coral" if can_pay else "locked", can_pay and _kstate.is_pressed("cta"), can_pay and _kstate.is_hovered("cta"))
	else:
		var act_lock_sl := _active_slot()
		var is_sl_locked := closet != null and bool(closet.locked_slots.get(act_lock_sl, false))
		var is_all_locked := closet != null and bool(closet.outfit_locked)
		if _lock_slot_rect.has_area():
			var sl_lbl := "锁部" if _is_compact else ("锁" + String(SLOT_BADGE_ZH.get(act_lock_sl, "部位")))
			M.draw_icon_keycap(self, _lock_slot_rect, "lock", sl_lbl, "mint" if is_sl_locked else "normal", _kstate.is_pressed("lock_slot"), _kstate.is_hovered("lock_slot") or is_sl_locked)
		if _lock_outfit_rect.has_area():
			var all_lbl := "整套" if _is_compact else "锁整套"
			M.draw_icon_keycap(self, _lock_outfit_rect, "lock", all_lbl, "mint" if is_all_locked else "normal", _kstate.is_pressed("lock_outfit"), _kstate.is_hovered("lock_outfit") or is_all_locked)
		var st_x0 := (_lock_outfit_rect.end.x + 6.0) if _lock_outfit_rect.has_area() else (px + pad)
		if not _status_msg.is_empty():
			var st_w := _undo_rect.position.x - st_x0 - 6.0
			if st_w >= 48.0:
				M.draw_status_pill(self, Rect2(st_x0, _cta_rect.position.y + 3.0, st_w, _cta_rect.size.y - 6.0), "sparkle", _status_msg, "ok", false)
		M.draw_icon_keycap(self, _undo_rect, "undo", "", "normal", _kstate.is_pressed("undo"), _kstate.is_hovered("undo"))
		M.draw_icon_keycap(self, _cta_rect, "check", "换上穿搭", "coral", _kstate.is_pressed("cta"), _kstate.is_hovered("cta"))

	if not _decal_popup_open:
		if _kstate.hover_id.begins_with("card_"):
			var idx := _kstate.hover_id.trim_prefix("card_").to_int()
			if idx < _card_rects.size():
				var card := _card_rects[idx]
				M.draw_key_hint(self, card.rect, card.item.get("name", "摘下"))
		elif _kstate.is_hovered("undo"):
			M.draw_key_hint(self, _undo_rect, "还原穿搭")
		elif _kstate.is_hovered("lock_slot") and _lock_slot_rect.has_area():
			var sl_h := _active_slot()
			var sl_lk := closet != null and bool(closet.locked_slots.get(sl_h, false))
			M.draw_key_hint(self, _lock_slot_rect, ("解锁" if sl_lk else "锁定") + String(SLOT_BADGE_ZH.get(sl_h, "部位")))
		elif _kstate.is_hovered("lock_outfit") and _lock_outfit_rect.has_area():
			var all_lk := closet != null and bool(closet.outfit_locked)
			M.draw_key_hint(self, _lock_outfit_rect, "解锁整套" if all_lk else "锁定整套")
		elif icon_tabs:
			for i in _tab_rects.size():
				if _kstate.is_hovered("tab_%d" % i):
					M.draw_key_hint(self, _tab_rects[i], _tab_defs[i].label)
					break


func _slot_tag_for_garment(gid: String, sl: String) -> String:
	if gid in IsleClosetScript.WETSUIT_IDS:
		return "潜水"
	if gid in IsleClosetScript.FULL_DRESS_IDS:
		return "连衣"
	return String(SLOT_BADGE_ZH.get(sl, "服饰"))


static func _pixel_thumb_rect(tex: Texture2D, avail_rect: Rect2) -> Rect2:
	## Mirrors M.draw_pixel_thumb's integer-magnification placement so callers can lay out
	## overlays (corner tags) around the exact pixels the thumb will occupy.
	if tex == null or avail_rect.size.x < 4.0 or avail_rect.size.y < 4.0:
		return Rect2()
	var tsz_v: Vector2 = tex.get_size()
	var base_w := maxf(1.0, tsz_v.x)
	var base_h := maxf(1.0, tsz_v.y)
	var avail_w := floorf(avail_rect.size.x)
	var avail_h := floorf(avail_rect.size.y)
	var draw_w: float
	var draw_h: float
	if avail_w >= base_w and avail_h >= base_h:
		var mult := maxf(1.0, floorf(minf(avail_w / base_w, avail_h / base_h)))
		draw_w = base_w * mult
		draw_h = base_h * mult
	elif avail_w >= base_w - 2.0 and avail_h >= base_h - 2.0 and base_w >= 24.0:
		draw_w = base_w
		draw_h = base_h
	else:
		var sc := minf(avail_w / base_w, avail_h / base_h)
		draw_w = maxf(8.0, floorf(base_w * sc))
		draw_h = maxf(8.0, floorf(base_h * sc))
	return Rect2(floorf(avail_rect.position.x + (avail_rect.size.x - draw_w) * 0.5), floorf(avail_rect.position.y + (avail_rect.size.y - draw_h) * 0.5), draw_w, draw_h)


func _draw_garment_grid(f: Font, div_x: float) -> void:
	var card_pad_x := 4.0
	if _card_rects.is_empty():
		var empty_t := "今日暂无此部位现货" if mode == "boutique_fitting" else "暂无此部位服饰"
		var empty_sub := "可切回「全部」查看今日在售款式" if mode == "boutique_fitting" else "可前往搭档小屋服装区选购"
		var gy0 := _toolbar_rect.end.y + 4.0
		M.draw_empty_state(self, Rect2(div_x + 4.0, gy0, _body_rect.end.x - div_x - 8.0, _body_rect.end.y - gy0 - 6.0), "shirt", empty_t, empty_sub)
	for ci in range(_card_rects.size()):
		var c := _card_rects[ci]
		var cr := c["rect"] as Rect2
		var it := c["item"] as Dictionary
		var gid := String(it.get("id", ""))
		var sl := String(it.get("slot", "outfit"))
		var is_unequip := bool(it.get("unequip", false))
		var cur_worn_id := String(_draft_eq.get(sl, ""))
		var is_worn := cur_worn_id.is_empty() if is_unequip else (cur_worn_id == gid or IsleClosetScript.maker_id_for_garment(cur_worn_id) == IsleClosetScript.maker_id_for_garment(gid))
		var c_tag := "card_%d" % ci
		var cf := M.draw_keycap(self, cr, "mint" if is_worn else "normal", _kstate.is_pressed(c_tag), _kstate.is_hovered(c_tag))
		if is_worn:
			M.draw_focus_brackets(self, cr, 0.0, M.COL_HOT)
			M.draw_led(self, Vector2(cf.end.x - 10.0, cf.position.y + 5.0), true)
		var txt_x := cf.position.x + card_pad_x
		var txt_w := maxf(16.0, cf.size.x - card_pad_x * 2.0)
		var has_price_row := (mode == "boutique_fitting" and not is_unequip)
		var icon_card := cr.size.x < 68.0 and not is_unequip
		var name_y := (cf.end.y - 18.0) if has_price_row else (cf.end.y - 5.0)
		var thumb_bottom := name_y + 2.0 if icon_card else name_y - 13.0
		if is_unequip:
			var ic_u := M.get_duotone_icon("close", 12, false)
			if ic_u != null:
				draw_texture(ic_u, Vector2(roundf(cf.position.x + (cf.size.x - 12.0) * 0.5), roundf(cf.position.y + (name_y - 14.0 - cf.position.y - 12.0) * 0.5)))
			M.draw_text(self, f, Vector2(txt_x, name_y), "摘下", HORIZONTAL_ALIGNMENT_CENTER, txt_w, 12, M.COL_ON_INK if is_worn else M.COL_INK)
			continue
		if icon_card and cur_worn_id == gid and mode == "wardrobe" and _status_msg.is_empty() and _tab_id != "all":
			var label_y := M.text_baseline_y(_cta_rect.position.y, _cta_rect.size.y, 12)
			var label_x0 := (_lock_outfit_rect.end.x + 6.0) if _lock_outfit_rect.has_area() else _body_rect.position.x
			var label_w := _undo_rect.position.x - label_x0 - M.SP_8
			if label_w >= 40.0:
				M.draw_text(self, f, Vector2(label_x0, label_y), M.fit_text_px(String(it.name), label_w, 12), HORIZONTAL_ALIGNMENT_LEFT, label_w, 12, M.COL_INK_DEEP)
		var slot_dye := int(_draft_var.get(sl, _active_dye)) if is_worn else _active_dye
		var thumb_dye := slot_dye if _can_use_dye_in_current_mode(gid, slot_dye) else _valid_dyes_for_garment(gid)[0]
		var gtex := _get_garment_thumb(sl, gid, thumb_dye)
		var avail_r := Rect2(cf.position.x + 2.0, cf.position.y + 2.0, cf.size.x - 4.0, maxf(8.0, thumb_bottom - (cf.position.y + 2.0)))
		var thumb_r := _pixel_thumb_rect(gtex, avail_r)
		# Corner slot tag (连衣 / 潜水 / 上装…): must never cover the garment icon or the name row.
		# Nudge the icon right when the card has slack; otherwise (tiny tier cards) drop the tag.
		var sb_r := Rect2()
		if (_tab_id == "all" or gid in IsleClosetScript.FULL_DRESS_IDS) and not _is_compact:
			sb_r = Rect2(cf.position.x + 3.0, cf.position.y + 3.0, 28.0, 13.0)
			if sb_r.end.y + 1.0 > name_y - 12.0:
				sb_r = Rect2()
			elif thumb_r.has_area() and sb_r.grow(1.0).intersects(thumb_r):
				var shift := (sb_r.end.x + 2.0) - thumb_r.position.x
				if thumb_r.end.x + shift <= cf.end.x - 2.0:
					thumb_r.position.x += shift
				else:
					sb_r = Rect2()
		if gtex != null and thumb_r.has_area():
			draw_texture_rect(gtex, thumb_r, false)
		if sb_r.has_area():
			var stag := _slot_tag_for_garment(gid, sl)
			M._draw_round_box(self, sb_r, Color("#EFE9DA"), Color("#C9BFA9"), 1, 3)
			M.draw_text(self, f, Vector2(sb_r.position.x, M.text_baseline_y(sb_r.position.y, sb_r.size.y, 12)), stag, HORIZONTAL_ALIGNMENT_CENTER, sb_r.size.x, 12, M.COL_SCREEN_DIM)
		var full_nm := String(it.get("name", gid))
		var short_nm := String(it.get("short", full_nm))
		var raw_nm := short_nm if (_is_compact or has_price_row or M.measure_text_px(full_nm, 12) > txt_w) else full_nm
		if not icon_card:
			M.draw_text(self, f, Vector2(txt_x, name_y), M.fit_text_px(raw_nm, txt_w, 12), HORIZONTAL_ALIGNMENT_CENTER, txt_w, 12, M.COL_ON_INK if is_worn else M.COL_INK)
		if has_price_row:
			var p_box := Rect2(cf.position.x + 4.0, cf.end.y - 15.0, cf.size.x - 8.0, 13.0)
			if _owns_garment_dye(gid, thumb_dye):
				M._draw_round_box(self, p_box, Color("#DDEEE2"), Color("#9DC7AA"), 1, 3)
				M.draw_text(self, f, Vector2(p_box.position.x, M.text_baseline_y(p_box.position.y, p_box.size.y, 12)), "已拥有", HORIZONTAL_ALIGNMENT_CENTER, p_box.size.x, 12, M.COL_ACCENT_TEXT)
			else:
				var pr := _garment_price(gid)
				M.draw_price_tag(self, p_box, "%s G" % IsleWalletScript.format_number(pr), _wallet_available() >= pr, true, false)

	M.draw_pagination_bar(self, _pag_bar_rect, _page, _total_pages, _is_compact, _kstate)


func _draw_decal_popup(f: Font) -> void:
	M._draw_round_box(self, _decal_popup_rect, Color("#F6F1E5"), M.COL_LINE, 1, 8)
	var rx := _decal_popup_rect.position.x
	var ry := _decal_popup_rect.position.y
	var rw := _decal_popup_rect.size.x
	var hdr_txt_w := maxf(48.0, (_decal_mc_import_rect.position.x - (rx + 10.0) - 6.0) if _decal_mc_import_rect.has_area() else (rw - 20.0))
	M.draw_text(self, f, Vector2(rx + 10.0, M.text_baseline_y(ry + 6.0, 20.0, 12)), M.fit_text_px("选择自制印花", hdr_txt_w, 12), HORIZONTAL_ALIGNMENT_LEFT, hdr_txt_w, 12, M.COL_INK_DEEP, true)
	if _decal_mc_import_rect.has_area():
		M.draw_icon_keycap(self, _decal_mc_import_rect, "folder", "导入" if _is_compact else "导入MC", "normal", _kstate.is_pressed("decal_mc_import"), _kstate.is_hovered("decal_mc_import"))
	if _decal_slot_rects.is_empty():
		M.draw_empty_state(self, Rect2(rx + 8.0, ry + 28.0, rw - 16.0, _decal_popup_rect.size.y - 34.0), "shirt_pen", "尚无自制图案", "")
		return
	var cur_did := String(_draft_design.get(_active_slot(), ""))
	for si in range(_decal_slot_rects.size()):
		var ds := _decal_slot_rects[si]
		var sr := ds["rect"] as Rect2
		var did := String(ds["id"])
		var is_cur := (did == cur_did)
		var tag := "decal_slot_%d" % si
		var cf := M.draw_keycap(self, sr, "mint" if is_cur else "normal", _kstate.is_pressed(tag), _kstate.is_hovered(tag))
		if is_cur:
			M.draw_focus_brackets(self, sr, 0.0, M.COL_HOT)
		var dtex := _get_decal_slot_thumb(ds["slot_data"] as Dictionary)
		var name_y := cf.end.y - 5.0
		if dtex != null:
			var th_r := Rect2(cf.position.x + 4.0, cf.position.y + 4.0, cf.size.x - 8.0, maxf(16.0, (name_y - 13.0) - (cf.position.y + 4.0)))
			M.draw_pixel_thumb(self, dtex, th_r)
		var d_nm := String(ds["name"])
		M.draw_text(self, f, Vector2(cf.position.x + 4.0, name_y), M.fit_text_px(d_nm, cf.size.x - 8.0, 12), HORIZONTAL_ALIGNMENT_CENTER, cf.size.x - 8.0, 12, M.COL_ON_INK if is_cur else M.COL_INK)
	if _decal_total_pages > 1:
		M.draw_icon_keycap(self, _decal_prev_rect, "chevron_left", "", "normal" if _decal_page > 0 else "locked", _kstate.is_pressed("decal_prev"), _kstate.is_hovered("decal_prev"))
		var mid_r := Rect2(_decal_prev_rect.end.x + 4.0, _decal_prev_rect.position.y + 1.0, _decal_next_rect.position.x - _decal_prev_rect.end.x - 8.0, _decal_prev_rect.size.y - 2.0)
		M.draw_lcd_screen(self, mid_r, false, false)
		M.draw_text(self, f, Vector2(mid_r.position.x, M.text_baseline_y(mid_r.position.y, mid_r.size.y, 12)), "%d/%d" % [_decal_page + 1, _decal_total_pages], HORIZONTAL_ALIGNMENT_CENTER, mid_r.size.x, 12, M.COL_SCREEN_INK)
		M.draw_icon_keycap(self, _decal_next_rect, "chevron_right", "", "normal" if _decal_page + 1 < _decal_total_pages else "locked", _kstate.is_pressed("decal_next"), _kstate.is_hovered("decal_next"))


func _open_mc_outfit_file_picker() -> void:
	if OS.has_feature("web"):
		if ClassDB.class_exists("JavaScriptBridge"):
			if _web_mc_cb == null:
				_web_mc_cb = JavaScriptBridge.create_callback(_on_web_mc_png_uploaded)
			var win := JavaScriptBridge.get_interface("window")
			if win != null:
				win._mvWardrobeMcPngCb = _web_mc_cb
			JavaScriptBridge.eval("""
				(function(maxBytes){
					var id = '_mv_wardrobe_mc_png_input';
					var inp = document.getElementById(id);
					if (!inp) {
						inp = document.createElement('input');
						inp.id = id;
						inp.type = 'file';
						inp.accept = '.png,image/png';
						inp.style.display = 'none';
						inp.addEventListener('change', function(){
							var f = inp.files && inp.files[0];
							if (!f || f.size > maxBytes) {
								if (window._mvWardrobeMcPngCb) window._mvWardrobeMcPngCb('');
								return;
							}
							var r = new FileReader();
							r.onload = function(){
								var s = String(r.result || '');
								var comma = s.indexOf(',');
								if (window._mvWardrobeMcPngCb) window._mvWardrobeMcPngCb(comma >= 0 ? s.slice(comma + 1) : '');
							};
							r.onerror = function(){ if (window._mvWardrobeMcPngCb) window._mvWardrobeMcPngCb(''); };
							r.readAsDataURL(f);
						});
						document.body.appendChild(inp);
					}
					if (inp) { inp.value = ''; inp.click(); }
				})(%d);
			""" % McSkinImporter.MAX_SKIN_FILE_BYTES, true)
		return
	if _mc_file_dlg == null:
		if not ClassDB.class_exists(&"FileDialog"):
			return
		_mc_file_dlg = ClassDB.instantiate(&"FileDialog") as Node
		if _mc_file_dlg == null:
			return
		_mc_file_dlg.set(&"access", 2) # FileDialog.ACCESS_FILESYSTEM
		_mc_file_dlg.set(&"file_mode", 0) # FileDialog.FILE_MODE_OPEN_FILE
		_mc_file_dlg.set(&"use_native_dialog", true)
		_mc_file_dlg.set(&"filters", PackedStringArray(["*.png ; Minecraft Skin PNG"]))
		_mc_file_dlg.connect(&"file_selected", func(p: String) -> void: _on_window_files_dropped(PackedStringArray([p])))
		add_child(_mc_file_dlg)
	_mc_file_dlg.call(&"popup_centered_ratio", 0.65)


func _on_web_mc_png_uploaded(args: Array) -> void:
	if not is_open or not visible or mode != "wardrobe" or args.is_empty():
		return
	var b64 := String(args[0]).strip_edges()
	if b64.is_empty() or b64.length() > McSkinImporter.MAX_SKIN_FILE_BYTES * 2:
		set_status("非有效 MC 皮肤 PNG")
		ValleyPocketUiTheme.play_sfx("deny", self)
		return
	import_mc_outfit_buffer(Marshalls.base64_to_raw(b64))


func _on_window_files_dropped(paths: PackedStringArray) -> void:
	if not is_open or not visible or mode != "wardrobe":
		return
	for p in paths:
		var f := FileAccess.open(p, FileAccess.READ)
		if f == null or f.get_length() > McSkinImporter.MAX_SKIN_FILE_BYTES:
			continue
		if import_mc_outfit_buffer(f.get_buffer(f.get_length())):
			return
	set_status("请拖入 64×64 或 64×32 MC 皮肤")
	ValleyPocketUiTheme.play_sfx("deny", self)


func import_mc_outfit_buffer(buf: PackedByteArray) -> bool:
	var decoded := McSkinImporter.decode_png_buffer_safe(buf)
	if decoded == null:
		return false
	return import_mc_outfit_image(decoded)


func import_mc_outfit_image(raw: Image) -> bool:
	## Imports ONLY clothing & accessory silhouettes + decals from a Minecraft skin into the Wardrobe draft,
	## preserving the resident's current MaiValley face, skin tone, and 3D hair!
	if mode != "wardrobe" or not McSkinImporter.is_minecraft_skin(raw):
		return false
	var res: Dictionary = {}
	if mc_outfit_import_callback.is_valid():
		var cb_out: Variant = mc_outfit_import_callback.call(raw)
		if cb_out is Dictionary:
			res = cb_out as Dictionary
	elif designs != null:
		var ext := McSkinImporter.extract_full_outfit_from_mc_skin(raw)
		if bool(ext.get("ok", false)):
			designs.ensure_presets()
			var ugc_map: Dictionary = ext["ugc_by_slot"] as Dictionary
			var dids: Dictionary = {}
			var titles := {"outfit": "MC上装", "bottom": "MC下装", "shoes": "MC鞋袜", "hat": "MC帽饰", "back": "MC背饰"}
			for sk in IsleClosetScript.DESIGNABLE_SLOTS:
				if not ugc_map.has(sk):
					continue
				var ud := (ugc_map[sk] as Dictionary)["ugc"] as Dictionary
				var ks := String(ud.get("kind", "s16"))
				var pxs := String(ud.get("px", "")).to_lower()
				var found_id := ""
				for sl_d in designs.slots:
					if String(sl_d.get("kind", "s16")) == ks and String(sl_d.get("px", "")).to_lower() == pxs:
						found_id = String(sl_d.get("id", ""))
						break
				if found_id.is_empty():
					var dim := 32 if ks == "p32" else 16
					var sv := designs.save_slot("", ks, String(titles.get(sk, "MC图案")), IsleDesignsScript.hex_to_px_arr(pxs, dim))
					if not bool(sv.get("ok", false)) and ks == "p32":
						sv = designs.save_slot("", "s16", String(titles.get(sk, "MC图案")), IsleDesignsScript.downsample_32_to_16(IsleDesignsScript.hex_to_px_arr(pxs, 32)))
					if bool(sv.get("ok", false)):
						found_id = String(sv.get("id", ""))
				if not found_id.is_empty():
					dids[sk] = found_id
			res = {"ok": true, "garments": ext["garment_by_slot"], "design_ids": dids}
	if not bool(res.get("ok", false)):
		return false

	var garments: Dictionary = res.get("garments", {}) as Dictionary
	var design_ids: Dictionary = res.get("design_ids", {}) as Dictionary
	for slot_k in ["outfit", "bottom", "shoes", "hat", "back", "glasses", "clip"]:
		var gid := String(garments.get(slot_k, ""))
		if gid.is_empty():
			if slot_k in OPTIONAL_SLOTS and slot_k != "bottom":
				select_garment_in_draft(slot_k, "", 0)
			continue
		if _owns_garment_dye(gid, 0) or _is_free_wardrobe_active():
			select_garment_in_draft(slot_k, gid, 0)
	for dsk in IsleClosetScript.DESIGNABLE_SLOTS:
		var did_s := String(design_ids.get(dsk, ""))
		if not did_s.is_empty() and not String(_draft_eq.get(dsk, "")).is_empty():
			_draft_design[dsk] = did_s
		else:
			_draft_design.erase(dsk)

	_decal_popup_open = false
	_decal_tex_cache.clear()
	_tab_id = "outfit"
	_focus_edit_slot = "outfit"
	_page = 0
	_tab_items_dirty = true
	_status_msg = "已提取 MC 服饰与印花"
	_rebuild_preview("")
	if _fitting_stage != null:
		_fitting_stage.zoom_in = false
		_fitting_stage.reset_front()
		_fitting_stage.set_focus_slot("outfit", true)
		_fitting_stage.trigger_reaction("outfit")
	ValleyPocketUiTheme.play_sfx("confirm", self)
	_compute_layout()
	queue_redraw()
	return true
