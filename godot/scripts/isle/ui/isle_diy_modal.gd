extends Control
class_name IsleDiyModal
## Cozy Rounded MaiBot Millennium DIY Workbench & Recipe Book UI.
## - Recipe Tabs: [全部][工具][家具][小物][栅栏][料理]
## - Dedicated Workbench Action Keycap: [自由木雕] launches the Full-Screen 3D Voxel Woodcraft Studio (IsleWoodcraftStudioModal)
## - Zero overflow across 540x360, 660x414, 800x450, and 1320x828.

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleDiyScript = preload("res://scripts/isle/activities/isle_diy.gd")
const IsleProceduralCookingScript = preload("res://scripts/isle/activities/isle_procedural_cooking.gd")
const IsleCulinaryStageScript = preload("res://scripts/isle/ui/isle_culinary_stage.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")
const Turntable = preload("res://scripts/isle/ui/isle_diy_turntable.gd")

signal craft_requested(recipe_id: String, batch_qty: int)
signal customize_requested(pocket_slot: int, variant_id: String)
signal custom_craft_requested(payload: Dictionary)
signal open_design_requested()
signal open_woodcraft_studio_requested(at_workbench: bool, station_mode: String)
signal open_tabletop_requested()
signal closed()

const CAT_TABS: Array[Dictionary] = [
	{"id": "all", "label": "全部", "icon": "folder"},
	{"id": "tools", "label": "工具", "icon": "hammer"},
	{"id": "housewares", "label": "家具", "icon": "sofa"},
	{"id": "misc", "label": "小物", "icon": "cup"},
	{"id": "fences", "label": "营造", "icon": "fence_yard"},
	{"id": "cooking", "label": "料理", "icon": "cooking_pot"},
]

const MAX_BATCH_QTY: int = 5

const COMPACT_NAME_OVERRIDES: Dictionary = {
	"三折镜面梳妆台": "梳妆台",
	"露天木构市集摊台": "市集摊台",
	"立式木框展示牌": "展示牌",
	"像素画板木路标": "木路标",
	"藤蔓花架木拱门": "木拱门",
	"面南庭院木敞亭": "庭院敞亭",
	"锻铁花园拱门扉": "锻铁拱门",
	"原木庭院柴门": "庭院柴门",
	"双层石砌涌泉": "石砌涌泉",
	"四季绿篱围栏": "绿篱围栏",
	"复古奶白冰箱": "复古冰箱",
	"雪松木种植箱": "种植箱",
	"红陶园艺花盆": "红陶花盆",
	"林间原木台阶": "原木台阶",
	"绿茵自然缓坡": "自然缓坡",
	"青石砌筑石阶": "青石石阶",
	"红砖扶手阶梯": "红砖阶梯",
	"溪谷绳索吊桥": "绳索吊桥",
	"海风木桩桥": "木桩桥",
	"红砖市政桥": "红砖桥",
	"青石拱廊桥": "青石桥",
	"野趣原木桥": "原木桥",
	"青石庭院拱门": "青石拱门",
	"海湾白木围栏": "白木围栏",
	"锻铁雕花围栏": "锻铁围栏",
	"青苔山石矮墙": "山石矮墙",
	"青苔石砌古井": "石砌古井",
	"交织柴扉篱": "柴扉篱",
	"紫藤花廊架": "紫藤花架",
	"山林柴火架": "柴火架",
	"菌菇小夜灯": "菌菇夜灯",
	"松果木提灯": "松果提灯",
	"星辰新星灯": "新星灯",
	"龟背竹盆栽": "龟背盆栽",
	"浮木湖畔长椅": "浮木长椅",
	"湖畔垂钓竹篓": "垂钓竹篓",
	"竹筒添水石钵": "添水石钵",
	"陶釉水壶茶具": "水壶茶具",
	"新月星光躺椅": "新月躺椅",
	"星屑彩灯花环": "星屑花环",
	"星辰换装魔杖": "星辰魔杖",
	"人鱼珍珠置物架": "珍珠货架",
	"珊瑚贝壳珍珠灯": "珊瑚夜灯",
	"海星贝壳圆床": "贝壳圆床",
	"海贝梳妆镜台": "海贝镜台",
	"潮音焙豆黄油酥饼": "黄油酥饼",
	"蒜香橄榄油蛤蜊锅": "蒜香蛤蜊",
	"金秋南瓜蔬菜咖喱": "蔬菜咖喱",
	"四色南瓜面疙瘩": "南瓜疙瘩",
	"奶油胡萝卜浓汤": "胡萝卜汤",
	"山谷海陆酥皮派": "海陆酥派",
	"海葡萄鲜蔬沙拉": "鲜蔬沙拉",
	"金菊舒心草本茶": "金菊花茶",
	"静湖莲香炖鱼锅": "莲香鱼锅",
	"风信子清露花茶": "风信花茶",
	"鸡油菌奶油烩饭": "菌菇烩饭",
	"昆布清鲜高汤": "昆布高汤",
	"松茸奶油浓汤": "松茸浓汤",
	"海味奶油浓汤": "海味浓汤",
	"海风椰香曲奇": "椰香曲奇",
	"炭烤湖红点鲑": "炭烤鲑鱼",
	"玫瑰花香暖茶": "玫瑰暖茶",
	"琥珀苹果果酱": "苹果果酱",
	"田园鲜蔬咸派": "鲜蔬咸派",
	"罗勒番茄意面": "番茄意面",
	"野莓椰乳芭菲": "野莓芭菲",
	"山林野莓派": "野莓派",
	"焦糖松饼叠": "焦糖松饼",
	"缤纷鲜果挞": "鲜果挞",
	"肉桂南瓜派": "南瓜派",
	"蜜桃晶冻杯": "蜜桃晶冻",
	"香煎鲜鱼排": "香煎鱼排",
	"黄油烤土豆": "烤土豆",
}

var db: IsleContentDBScript = null
var pockets: IslePocketsScript = null
var _default_pockets: IslePocketsScript = null
var diy: IsleDiyScript = null
var catalog: ValleyCatalog = null
var thumb_baker: Variant = null
var _turntable: Turntable
var _thumb_refresh_pending := false
var onboarding_ref: Variant = null
var ugc_registry_ref: Variant = null
var designs_ref: Variant = null

var is_open: bool = false
var bound_cid: String = "clover"
var bound_control_seq: int = -1
var resident_name: String = ""
var bound_home: Variant = null
var _has_explicit_bound_home: bool = false
var bound_helper_pockets: IslePocketsScript = null
var _has_explicit_bound_helper: bool = false
var at_workbench: bool = true
var station_mode: String = "workbench" # "workbench" | "stove" | "book"
var _cat_filter: String = "all"
var _only_craftable: bool = false
var _selected_recipe_id: String = ""
var _batch_qty: int = 1
var _page: int = 0
var _craft_anim_t: float = -1.0
var _pending_craft_id: String = ""
var _pending_craft_qty: int = 1
var _pending_craft_cid: String = ""
var _pending_craft_seq: int = -1
var _pending_freeform_payload: Dictionary = {}

# Freeform Procedural Cooking Composer state
var freeform_mode: bool = false
var _stove_prefer_freeform: bool = true
var _free_method: String = "stew"
var _free_glaze_idx: int = 0
var _free_seed: int = 0
var _free_pot: Array[Dictionary] = [] # [{id, qty}] up to 4 distinct
var _free_custom_name: String = ""
var _free_save_recipe: bool = true
var _whim_cycle_seed: int = 0
var _name_edit: LineEdit = null
var _culinary_stage: IsleCulinaryStageScript = null
var _fg_overlay: Control = null
var _syncing_name_edit: bool = false
var _cached_free_ingredients: Array[Dictionary] = [] # [{id, have, used, rem}]

# Interactive 3D Stage Spin, Drag-to-Toss & Parabolic Toss Arcs
var _stage_spinning: bool = false
var _stage_spin_last_x: float = 0.0
var _drag_cand_idx: int = -1
var _drag_press_pos: Vector2 = Vector2.ZERO
var _drag_active: bool = false
var _drag_item_id: String = ""
var _drag_have_qty: int = 0
var _drag_pos: Vector2 = Vector2.ZERO
var _flying_tosses: Array[Dictionary] = []
var _pot_puffs: Array[Dictionary] = []
var _fg_hover_rect: Rect2 = Rect2()
var _fg_hover_text: String = ""
var _craft_success: String = ""

var _panel_rect: Rect2 = Rect2()
var _close_rect: Rect2 = Rect2()
var _filter_rect: Rect2 = Rect2()
var _studio_btn_rect: Rect2 = Rect2()
var _tabletop_btn_rect: Rect2 = Rect2()
var _freeform_toggle_rect: Rect2 = Rect2()
var _free_whim_rect: Rect2 = Rect2()
var _custom_rec_edit_rect: Rect2 = Rect2()
var _custom_rec_del_rect: Rect2 = Rect2()
var _free_name_rect: Rect2 = Rect2()
var _free_stage_rect: Rect2 = Rect2()
var _free_glaze_rect: Rect2 = Rect2()
var _free_glaze_rects: Array[Rect2] = []
var _free_seed_rect: Rect2 = Rect2()
var _free_pot_rects: Array[Rect2] = []
var _free_stat_y: float = 0.0
var _free_save_rect: Rect2 = Rect2()
var _free_clear_rect: Rect2 = Rect2()
var _tab_rects: Array[Rect2] = []
var _card_rects: Array[Dictionary] = []
var _batch_rects: Array[Rect2] = []
var _batch_row_rect: Rect2 = Rect2()
var _batch_dec_rect: Rect2 = Rect2()
var _batch_val_rect: Rect2 = Rect2()
var _batch_inc_rect: Rect2 = Rect2()
var _craft_btn_rect: Rect2 = Rect2()
var _left_lcd_r: Rect2 = Rect2()
var _right_lcd_r: Rect2 = Rect2()
var _pag_rects: Dictionary = {}

var _is_compact: bool = false
var _tier: int = M.TIER_DESKTOP
var _kstate: M.KeycapState = M.KeycapState.new()
var _pockets_has_peek: int = -1
var _total_pages: int = 1
var _layout_dirty: bool = true
var _layout_vp_size: Vector2 = Vector2(-1.0, -1.0)
var _recipe_cache_dirty: bool = true
var _cached_filtered_recipes: Array[Dictionary] = []
var _cached_can_craft: Dictionary = {} # recipe_id -> bool
var _cached_pocket_counts: Dictionary = {} # item_id -> int (all slots: self + helper + storage, craft)
var _cached_unlocked_counts: Dictionary = {} # item_id -> int (unlocked slots: self + helper + storage, craft)
var _cached_cook_pocket_counts: Dictionary = {} # item_id -> int (all slots: self + helper + fridge + storage, cooking)
var _cached_cook_unlocked_counts: Dictionary = {} # item_id -> int (unlocked slots: self + helper + fridge + storage, cooking)
var _cached_helper_ref: IslePocketsScript = null
var _cached_helper_rev: int = -1
var _cached_pockets_rev: int = -1
var _cached_home_storage_rev: int = -1
var _cached_home_fridge_sig: int = -1


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	set_process(false)
	_build_culinary_stage()
	_build_name_edit()
	_build_fg_overlay()
	resized.connect(_on_resized)


func _build_culinary_stage() -> void:
	if _culinary_stage != null:
		return
	_culinary_stage = IsleCulinaryStageScript.new()
	_culinary_stage.name = "CulinaryStage3D"
	_culinary_stage.visible = false
	add_child(_culinary_stage)


func _build_fg_overlay() -> void:
	if _fg_overlay != null:
		return
	_fg_overlay = Control.new()
	_fg_overlay.name = "CulinaryFgOverlay"
	_fg_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fg_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fg_overlay.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_fg_overlay.z_index = 2
	_fg_overlay.draw.connect(_draw_fg_overlay)
	add_child(_fg_overlay)


func _request_fg_redraw() -> void:
	if _fg_overlay != null and is_instance_valid(_fg_overlay):
		_fg_overlay.queue_redraw()


func _build_name_edit() -> void:
	if _name_edit != null:
		return
	_name_edit = LineEdit.new()
	_name_edit.name = "DishNameEdit"
	_name_edit.max_length = IsleProceduralCookingScript.MAX_DISH_NAME_LEN
	_name_edit.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_name_edit.context_menu_enabled = false
	_name_edit.visible = false
	var f := M.get_body_font()
	if f != null:
		_name_edit.add_theme_font_override("font", f)
	_name_edit.add_theme_font_size_override("font_size", 12)
	_name_edit.add_theme_color_override("font_color", M.COL_INK_DEEP)
	_name_edit.add_theme_color_override("font_placeholder_color", M.COL_SCREEN_DIM)
	_name_edit.add_theme_color_override("caret_color", M.COL_HOT)
	_name_edit.add_theme_stylebox_override("normal", M.make_pixel_input_style(false, Color("#FAF6EB"), 5, 2))
	_name_edit.add_theme_stylebox_override("focus", M.make_pixel_input_style(true, Color("#FFFDF6"), 5, 2))
	M.apply_read_only_input_style(_name_edit, 5, 2)
	_name_edit.text_changed.connect(func(new_t: String) -> void:
		if _syncing_name_edit:
			return
		_free_custom_name = IsleProceduralCookingScript.sanitize_text(new_t, IsleProceduralCookingScript.MAX_DISH_NAME_LEN)
		queue_redraw()
	)
	add_child(_name_edit)
	_name_edit.placeholder_text = "自拟菜名"


func _sync_name_edit_visibility() -> void:
	var show_free := is_open and visible and freeform_mode
	var live_dna := _current_freeform_dna()
	if _name_edit != null:
		var show_le := show_free and _free_name_rect.has_area()
		_name_edit.visible = show_le
		if show_le:
			_name_edit.position = _free_name_rect.position
			_name_edit.size = _free_name_rect.size
			var def_nm := "自拟菜名"
			if not live_dna.is_empty():
				var ev := IsleProceduralCookingScript.evaluate_dna(live_dna, db)
				def_nm = String(ev.get("default_name_zh", "私房料理"))
			_name_edit.placeholder_text = def_nm
			if _name_edit.text != _free_custom_name and not _name_edit.has_focus():
				_syncing_name_edit = true
				_name_edit.text = _free_custom_name
				_syncing_name_edit = false
		elif _name_edit.has_focus():
			_name_edit.release_focus()
	if _culinary_stage != null and is_instance_valid(_culinary_stage):
		var show_st := show_free and _free_stage_rect.size.x >= 24.0 and _free_stage_rect.size.y >= 24.0
		_culinary_stage.visible = show_st
		if show_st:
			var inner_st := _free_stage_rect.grow(-2.0)
			_culinary_stage.position = inner_st.position
			_culinary_stage.size = inner_st.size
			if _culinary_stage.db != db or _culinary_stage.catalog != catalog:
				_culinary_stage.configure(db, catalog)
			_culinary_stage.set_culinary_state(live_dna, _free_method, _current_freeform_glaze_id())
	_request_fg_redraw()


func _current_freeform_glaze_id() -> String:
	var idx := posmod(_free_glaze_idx, IsleProceduralCookingScript.GLAZES.size())
	return String(IsleProceduralCookingScript.GLAZES[idx]["id"])


func _current_freeform_dna() -> String:
	if _free_pot.is_empty():
		return ""
	return IsleProceduralCookingScript.encode_dna(_free_method, _current_freeform_glaze_id(), _free_seed, _free_pot, db)


func _build_freeform_spec() -> Dictionary:
	return {
		"method": _free_method,
		"glaze": _current_freeform_glaze_id(),
		"seed": _free_seed,
		"ingredients": _free_pot.duplicate(true),
		"dish_name": _free_custom_name,
		"save_recipe": _free_save_recipe,
	}


func _pot_used_count(item_id: String) -> int:
	for entry in _free_pot:
		if String(entry.get("id", "")) == item_id:
			return int(entry.get("qty", 0))
	return 0


func _pot_total_units() -> int:
	var tot := 0
	for entry in _free_pot:
		tot += int(entry.get("qty", 0))
	return tot


func _add_ingredient_to_pot(item_id: String, max_have: int) -> bool:
	if item_id.is_empty() or not IsleProceduralCookingScript.is_culinary_ingredient(item_id, db):
		return false
	if _pot_total_units() >= IsleProceduralCookingScript.MAX_TOTAL_UNITS:
		return false
	for i in range(_free_pot.size()):
		if String(_free_pot[i].get("id", "")) == item_id:
			var cur_q := int(_free_pot[i].get("qty", 0))
			if cur_q >= IsleProceduralCookingScript.MAX_UNITS_PER_INGREDIENT or cur_q >= max_have:
				return false
			_free_pot[i]["qty"] = cur_q + 1
			return true
	if _free_pot.size() >= IsleProceduralCookingScript.MAX_DISTINCT_INGREDIENTS or max_have < 1:
		return false
	_free_pot.append({"id": item_id, "qty": 1})
	return true


func _remove_ingredient_from_pot(pot_slot: int) -> bool:
	if pot_slot < 0 or pot_slot >= _free_pot.size():
		return false
	var cur_q := int(_free_pot[pot_slot].get("qty", 1))
	if cur_q > 1:
		_free_pot[pot_slot]["qty"] = cur_q - 1
	else:
		_free_pot.remove_at(pot_slot)
	return true


func _load_recipe_into_freeform(rec: Dictionary) -> void:
	if rec.is_empty():
		return
	freeform_mode = true
	_stove_prefer_freeform = true
	_free_method = String(rec.get("method", "stew"))
	var g_id := String(rec.get("glaze", "cream"))
	_free_glaze_idx = 0
	for gi in range(IsleProceduralCookingScript.GLAZES.size()):
		if String(IsleProceduralCookingScript.GLAZES[gi]["id"]) == g_id:
			_free_glaze_idx = gi
			break
	_free_seed = posmod(int(rec.get("seed", 0)), IsleProceduralCookingScript.MAX_PLATING_SEEDS)
	_free_pot.clear()
	var ing_d: Dictionary = rec.get("ingredients", {}) as Dictionary
	for k in ing_d.keys():
		var q := int(ing_d[k])
		if q > 0 and _free_pot.size() < IsleProceduralCookingScript.MAX_DISTINCT_INGREDIENTS:
			_free_pot.append({"id": String(k), "qty": clampi(q, 1, IsleProceduralCookingScript.MAX_UNITS_PER_INGREDIENT)})
	_free_custom_name = String(rec.get("name", "")) if bool(rec.get("custom", false)) else ""
	if _name_edit != null:
		_syncing_name_edit = true
		_name_edit.text = _free_custom_name
		_syncing_name_edit = false
	_page = 0
	_invalidate_recipe_cache()
	_compute_layout()
	if _culinary_stage != null and is_instance_valid(_culinary_stage):
		_culinary_stage.trigger_spin_step(72.0)
	_request_visible_thumbs()
	queue_redraw()


func _pot_stage_target_pos() -> Vector2:
	if _free_stage_rect.has_area():
		return Vector2(_free_stage_rect.get_center().x, _free_stage_rect.position.y + _free_stage_rect.size.y * 0.56)
	return _right_lcd_r.get_center()


func _spawn_pot_puffs(at_pos: Vector2, count: int = 5) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var cols: Array[Color] = [Color("#FFF8EA"), Color("#F8D466"), Color("#8FD6A0"), Color("#F29A68")]
	for i in range(count):
		var spread: float = (float(i) - float(count - 1) * 0.5) * 11.0
		_pot_puffs.append({
			"pos": at_pos + Vector2(spread * 0.45, -4.0),
			"vel": Vector2(spread * 1.15, -36.0 - float(i % 3) * 12.0),
			"t": 0.0,
			"dur": 0.30 + float(i % 2) * 0.06,
			"col": cols[i % cols.size()],
			"sz": 4.0 if (i % 2 == 0) else 3.0,
		})
	set_process(true)
	_request_fg_redraw()


func _spawn_ingredient_toss(item_id: String, from_pos: Vector2, to_pos: Vector2, into_pot: bool = true, delay_s: float = 0.0) -> void:
	if DisplayServer.get_name() == "headless":
		return
	_flying_tosses.append({
		"item_id": item_id,
		"from": from_pos,
		"to": to_pos,
		"t": -delay_s,
		"dur": 0.19,
		"into_pot": into_pot,
	})
	set_process(true)
	_request_fg_redraw()


func _try_toss_into_pot(item_id: String, max_have: int, from_pos: Vector2, immediate_drop: bool) -> bool:
	if not _add_ingredient_to_pot(item_id, max_have):
		return false
	_sync_name_edit_visibility()
	var target_p := _pot_stage_target_pos()
	if immediate_drop:
		if _culinary_stage != null and is_instance_valid(_culinary_stage):
			_culinary_stage.trigger_toss_bounce()
		_spawn_pot_puffs(target_p, 6)
	else:
		_spawn_ingredient_toss(item_id, from_pos, target_p, true, 0.0)
	ValleyPocketUiTheme.play_sfx("press", self)
	_request_visible_thumbs()
	queue_redraw()
	return true


func _apply_chef_whim() -> void:
	_sync_live_stock_cache_if_needed()
	if _recipe_cache_dirty:
		_rebuild_recipe_cache()
	if _cached_free_ingredients.is_empty():
		ValleyPocketUiTheme.play_sfx("deny", self)
		return
	_whim_cycle_seed += 1
	var n_avail: int = _cached_free_ingredients.size()
	var anchor_idx: int = posmod(_whim_cycle_seed * 3 - 2, n_avail)
	var anchor_id := String(_cached_free_ingredients[anchor_idx]["id"])
	var anchor_role := String(IsleProceduralCookingScript.classify_ingredient(anchor_id, db).get("role", "veggie"))
	var savory_anchor: bool = anchor_role in ["fish", "seafood", "mushroom", "veggie"]

	# Pick a fitting culinary method & glaze for fun variety
	if anchor_role in ["fish", "seafood"]:
		_free_method = "sear" if (_whim_cycle_seed % 2 == 0) else "stew"
	elif anchor_role == "fruit":
		var fruit_methods: Array[String] = ["chill", "bake", "brew"]
		_free_method = fruit_methods[posmod(_whim_cycle_seed, fruit_methods.size())]
	elif anchor_role == "floral":
		_free_method = "brew"
	else:
		var all_m: Array[String] = ["stew", "sear", "bake", "chill"]
		_free_method = all_m[posmod(_whim_cycle_seed, all_m.size())]

	_free_glaze_idx = posmod(_free_glaze_idx + 1, IsleProceduralCookingScript.GLAZES.size())
	_free_seed = posmod(_whim_cycle_seed, IsleProceduralCookingScript.MAX_PLATING_SEEDS)
	_free_pot.clear()
	_free_custom_name = ""
	if _name_edit != null:
		_syncing_name_edit = true
		_name_edit.text = ""
		_syncing_name_edit = false

	var want_types: int = mini(n_avail, 2 + (_whim_cycle_seed % 2))
	var chosen: Array[Dictionary] = [{"id": anchor_id, "have": int(_cached_free_ingredients[anchor_idx]["have"])}]
	for step_i in range(1, n_avail):
		if chosen.size() >= want_types:
			break
		var c_idx: int = posmod(anchor_idx + step_i * 2 - 1, n_avail)
		var cid_i := String(_cached_free_ingredients[c_idx]["id"])
		var dup := false
		for ex in chosen:
			if String(ex["id"]) == cid_i:
				dup = true
				break
		if dup:
			continue
		var c_role := String(IsleProceduralCookingScript.classify_ingredient(cid_i, db).get("role", "veggie"))
		if savory_anchor and c_role == "sweetener" and n_avail > 3:
			continue
		if not savory_anchor and c_role in ["fish", "seafood"] and n_avail > 3:
			continue
		chosen.append({"id": cid_i, "have": int(_cached_free_ingredients[c_idx]["have"])})

	var target_p := _pot_stage_target_pos()
	for ci_w in range(chosen.size()):
		var wid := String(chosen[ci_w]["id"])
		var whave := int(chosen[ci_w]["have"])
		_add_ingredient_to_pot(wid, whave)
		var src_p := _left_lcd_r.get_center()
		for cd_r in _card_rects:
			if String(cd_r.get("item_id", "")) == wid:
				src_p = (cd_r["rect"] as Rect2).get_center()
				break
		_spawn_ingredient_toss(wid, src_p, target_p, true, float(ci_w) * 0.055)
	if DisplayServer.get_name() == "headless" or _flying_tosses.is_empty():
		if _culinary_stage != null and is_instance_valid(_culinary_stage):
			_culinary_stage.trigger_toss_bounce()
	_sync_name_edit_visibility()
	ValleyPocketUiTheme.play_sfx("confirm", self)
	_request_visible_thumbs()
	queue_redraw()


func _exit_tree() -> void:
	if thumb_baker != null and is_instance_valid(thumb_baker) and thumb_baker.has_signal("thumbnails_ready"):
		if thumb_baker.is_connected("thumbnails_ready", _on_thumbnails_ready):
			thumb_baker.disconnect("thumbnails_ready", _on_thumbnails_ready)


func _bind_thumb_signal() -> void:
	if thumb_baker == null or not is_instance_valid(thumb_baker) or not thumb_baker.has_signal("thumbnails_ready"):
		return
	if not thumb_baker.is_connected("thumbnails_ready", _on_thumbnails_ready):
		thumb_baker.connect("thumbnails_ready", _on_thumbnails_ready)


func _on_thumbnails_ready(_stats: Variant = null) -> void:
	## MV-20: a queued thumbnail just finished baking asynchronously -> repaint the visible page
	## immediately so tiles pop in WITHOUT hover/click.
	if is_open and visible:
		queue_redraw()


func _request_thumb(item_id: String, variant: String = "") -> void:
	if item_id.is_empty() or thumb_baker == null or not is_instance_valid(thumb_baker):
		return
	if thumb_baker.has_method("prewarm_thumb"):
		thumb_baker.call("prewarm_thumb", item_id, variant)
	elif thumb_baker.has_method("queue_bake_item"):
		thumb_baker.call("queue_bake_item", item_id, variant)


func _request_visible_thumbs() -> void:
	if _thumb_refresh_pending:
		return
	_thumb_refresh_pending = true
	_prewarm_visible_thumbs.call_deferred()


func _prewarm_visible_thumbs() -> void:
	_thumb_refresh_pending = false
	if not is_open or not visible or db == null:
		return
	_bind_thumb_signal()
	if freeform_mode:
		for cd_f in _card_rects:
			_request_thumb(String(cd_f.get("item_id", "")))
		for pe in _free_pot:
			_request_thumb(String(pe.get("id", "")))
		var dna_live := _current_freeform_dna()
		if not dna_live.is_empty():
			_request_thumb(IsleProceduralCookingScript.CUSTOM_DISH_ITEM_ID, dna_live)
		return
	var ids: Array[String] = []
	for cd in _card_rects:
		var rec := diy.get_any_recipe(String(cd.get("recipe_id", "")))
		var id := String(rec.get("output", ""))
		if not String(rec.get("variant", "")).is_empty():
			_request_thumb(id, String(rec.variant))
		if not id.is_empty() and not ids.has(id):
			ids.append(id)
	if not _selected_recipe_id.is_empty():
		var srec := diy.get_any_recipe(_selected_recipe_id)
		for id in [srec.get("output", "")] + srec.get("ingredients", {}).keys():
			if not id.is_empty() and not ids.has(id):
				ids.append(id)
	if DisplayServer.get_name() != "headless" and not IsleMotionScript.is_reduced_motion():
		if _turntable == null:
			_turntable = Turntable.new()
			add_child(_turntable)
		_turntable.show_items(ids, db, catalog)
	else:
		_release_turntable()
		_bind_thumb_signal()
		for id in ids:
			_request_thumb(id)
	queue_redraw()


func _release_turntable() -> void:
	if _turntable != null:
		_turntable.set_process(false)
		_turntable.queue_free()
		_turntable = null


func _thumbnail(id: String) -> Texture2D:
	if _turntable != null:
		return _turntable.thumbnail(id)
	return thumb_baker.get_thumb(id) if thumb_baker != null and thumb_baker.has_method("get_thumb") else null


func _draw_thumb_placeholder(r: Rect2) -> void:
	## MV-20: soft recessed Millennium loading badge instead of a blank empty square while baking.
	if r.size.x < 8.0 or r.size.y < 8.0:
		return
	var s := floorf(minf(r.size.x, r.size.y))
	var box := Rect2(roundf(r.position.x + (r.size.x - s) * 0.5), roundf(r.position.y + (r.size.y - s) * 0.5), s, s)
	M._draw_round_box(self, box, Color("#EAE3D3"), Color("#D3CEC0"), 1, 5)
	var c := box.get_center()
	if s >= 20.0:
		M.draw_pixel_ring(self, c, maxf(4.0, floorf(s * 0.2)), 2.0, Color("#DDD5C4"), Color("#BDB39C"))
	var d := maxf(2.0, floorf(s * 0.12))
	draw_rect(Rect2(roundf(c.x - d * 0.5), roundf(c.y - d * 0.5), d, d), Color("#A89E87"), true)


func _on_resized() -> void:
	if is_open:
		_layout_dirty = true
		_compute_layout()
		_request_visible_thumbs()
		queue_redraw()


func setup(p_db: IsleContentDBScript, p_pockets: IslePocketsScript, p_diy: IsleDiyScript, p_baker: Variant = null, p_catalog: ValleyCatalog = null) -> void:
	db = p_db
	pockets = p_pockets
	_default_pockets = p_pockets
	_pockets_has_peek = -1
	diy = p_diy
	thumb_baker = p_baker
	_recipe_cache_dirty = true
	if p_catalog != null:
		catalog = p_catalog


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


func _invalidate_recipe_cache() -> void:
	_recipe_cache_dirty = true
	_layout_dirty = true


func _effective_home() -> Variant:
	if _has_explicit_bound_home:
		return bound_home
	return diy.workbench_home if diy != null else null


func set_helper_pockets(p_helper: IslePocketsScript = null) -> void:
	bound_helper_pockets = p_helper
	_has_explicit_bound_helper = true
	_invalidate_recipe_cache()
	if is_open:
		_ensure_valid_selection()
		_clamp_batch_qty()
		_compute_layout()
		queue_redraw()


func clear_helper_pockets_override() -> void:
	bound_helper_pockets = null
	_has_explicit_bound_helper = false
	_invalidate_recipe_cache()


func _resolve_kernel_ref() -> Node:
	var cur: Node = get_parent()
	while cur != null:
		if cur.has_method("get_craft_helper_pockets") or cur.has_method("resident_helper_cid"):
			return cur
		var ctx_v: Variant = cur.get("_ctx")
		if ctx_v is Dictionary:
			var k_v: Variant = (ctx_v as Dictionary).get("kernel", null)
			if k_v is Node and is_instance_valid(k_v):
				return k_v as Node
		cur = cur.get_parent()
	return null


func _effective_helper_pockets() -> IslePocketsScript:
	if _has_explicit_bound_helper:
		return bound_helper_pockets if (bound_helper_pockets != null and bound_helper_pockets != pockets) else null
	var k_ref := _resolve_kernel_ref()
	if k_ref == null:
		return null
	var h_pk: IslePocketsScript = null
	if k_ref.has_method("get_craft_helper_pockets"):
		var res_v: Variant = k_ref.call("get_craft_helper_pockets", bound_cid)
		if res_v is IslePocketsScript:
			h_pk = res_v as IslePocketsScript
	if h_pk == null or h_pk == pockets:
		return null
	return h_pk


static func _compute_storage_sig(home_obj: Variant) -> int:
	if home_obj == null:
		return -1
	var homes_arr: Array = (home_obj as Array) if (home_obj is Array) else [home_obj]
	if homes_arr.is_empty():
		return -1
	var sig: int = (homes_arr.size() * 97 + 13) & 0x7FFFFFFF
	for h_v in homes_arr:
		if h_v == null:
			continue
		var rev_v: Variant = h_v.get("storage_revision")
		var rev_i: int = int(rev_v) if rev_v != null else 0
		var st_v: Variant = h_v.get("storage_items")
		var st_sz: int = (st_v as Array).size() if (st_v is Array) else 0
		sig = ((sig * 31) + rev_i) & 0x7FFFFFFF
		sig = ((sig * 31) + st_sz) & 0x7FFFFFFF
	return sig


static func _compute_fridge_sig(home_obj: Variant) -> int:
	if home_obj == null:
		return -1
	var homes_arr: Array = (home_obj as Array) if (home_obj is Array) else [home_obj]
	if homes_arr.is_empty():
		return -1
	var sig: int = 17
	var any_items := false
	for h_v in homes_arr:
		if h_v == null:
			continue
		var fr_v: Variant = h_v.get("fridge_items")
		if not (fr_v is Array):
			continue
		var fr := fr_v as Array
		if fr.is_empty():
			continue
		any_items = true
		sig = ((sig * 131) + fr.size()) & 0x7FFFFFFF
		for entry in fr:
			if entry is Dictionary and not (entry as Dictionary).is_empty():
				var fd := entry as Dictionary
				var iid_h: int = String(fd.get("id", "")).hash() & 0x7FFFFFFF
				var qty_i: int = int(fd.get("qty", 0))
				var var_h: int = String(fd.get("variant", "")).hash() & 0x7FFFFFFF
				var locked_i: int = 1 if (IslePocketsScript.is_slot_dict_locked(fd) or bool(fd.get("locked", false))) else 0
				sig = ((sig * 31) + iid_h) & 0x7FFFFFFF
				sig = ((sig * 31) + qty_i) & 0x7FFFFFFF
				sig = ((sig * 31) + var_h) & 0x7FFFFFFF
				sig = ((sig * 31) + locked_i) & 0x7FFFFFFF
			else:
				sig = ((sig * 31) + 7) & 0x7FFFFFFF
	return sig if any_items else -1


func _sync_live_stock_cache_if_needed() -> void:
	var cur_h := _effective_helper_pockets()
	var cur_h_rev := cur_h.stock_revision if cur_h != null else -1
	var cur_p_rev := pockets.stock_revision if pockets != null else -1
	var eff_h: Variant = _effective_home()
	var cur_st_rev := _compute_storage_sig(eff_h)
	var cur_fr_sig := _compute_fridge_sig(eff_h)
	if cur_h != _cached_helper_ref or cur_h_rev != _cached_helper_rev or cur_p_rev != _cached_pockets_rev or cur_st_rev != _cached_home_storage_rev or cur_fr_sig != _cached_home_fridge_sig:
		_invalidate_recipe_cache()


func get_preview_unlocked_count(item_id: String, for_cooking: Variant = null) -> int:
	_sync_live_stock_cache_if_needed()
	if _recipe_cache_dirty:
		_rebuild_recipe_cache()
	var use_cook: bool = bool(for_cooking) if (for_cooking is bool) else (station_mode == "stove" or _cat_filter == "cooking" or freeform_mode)
	var src: Dictionary = _cached_cook_unlocked_counts if use_cook else _cached_unlocked_counts
	return int(src.get(item_id, 0))


func open_modal_for(
	cid: String,
	p_pockets: IslePocketsScript,
	p_name: String = "",
	p_control_seq: int = -1,
	p_home: Variant = null,
	p_at_workbench: bool = true,
	initial_tab: String = "",
	p_station_mode: String = ""
) -> void:
	bound_cid = cid.strip_edges().to_lower() if not cid.strip_edges().is_empty() else "clover"
	bound_control_seq = p_control_seq
	_pending_craft_cid = ""
	_pending_craft_seq = -1
	resident_name = p_name.strip_edges()
	bound_home = p_home
	_has_explicit_bound_home = true
	if p_pockets != null:
		pockets = p_pockets
		_pockets_has_peek = -1
	open_modal(p_at_workbench, initial_tab, p_station_mode)


func get_bound_context() -> Dictionary:
	return {
		"bound_cid": _pending_craft_cid if not _pending_craft_cid.is_empty() else bound_cid,
		"bound_control_seq": _pending_craft_seq if _pending_craft_seq >= 0 else bound_control_seq,
		"resident_name": resident_name,
	}


func _rebuild_recipe_cache() -> void:
	_recipe_cache_dirty = false
	_cached_filtered_recipes.clear()
	_cached_can_craft.clear()
	_cached_pocket_counts.clear()
	_cached_unlocked_counts.clear()
	_cached_cook_pocket_counts.clear()
	_cached_cook_unlocked_counts.clear()
	if pockets != null:
		for si in range(pockets.capacity):
			var sd := _peek_slot(si)
			if sd.is_empty():
				continue
			var iid := String(sd.get("id", ""))
			if not iid.is_empty():
				var q := maxi(1, int(sd.get("qty", 1)))
				_cached_pocket_counts[iid] = int(_cached_pocket_counts.get(iid, 0)) + q
				if not pockets.is_slot_protected(si, true):
					_cached_unlocked_counts[iid] = int(_cached_unlocked_counts.get(iid, 0)) + q
	if db == null or diy == null:
		_cached_cook_pocket_counts = _cached_pocket_counts.duplicate()
		_cached_cook_unlocked_counts = _cached_unlocked_counts.duplicate()
		return
	var eff_home: Variant = _effective_home()
	var eff_helper: IslePocketsScript = _effective_helper_pockets()
	_cached_helper_ref = eff_helper
	_cached_helper_rev = eff_helper.stock_revision if eff_helper != null else -1
	_cached_pockets_rev = pockets.stock_revision if pockets != null else -1
	_cached_home_storage_rev = _compute_storage_sig(eff_home)
	_cached_home_fridge_sig = _compute_fridge_sig(eff_home)
	if eff_helper != null:
		diy.add_helper_pocket_counts(eff_helper, _cached_unlocked_counts, _cached_pocket_counts, db, pockets)
	_cached_cook_unlocked_counts = _cached_unlocked_counts.duplicate()
	_cached_cook_pocket_counts = _cached_pocket_counts.duplicate()
	diy.add_storage_counts(eff_home, _cached_unlocked_counts, _cached_pocket_counts)
	diy.add_cooking_home_counts(eff_home, _cached_cook_unlocked_counts, _cached_cook_pocket_counts)

	_cached_free_ingredients.clear()
	for iid_k in _cached_cook_unlocked_counts.keys():
		var iid_s := String(iid_k)
		var have_q := int(_cached_cook_unlocked_counts.get(iid_s, 0))
		if have_q > 0 and IsleProceduralCookingScript.is_culinary_ingredient(iid_s, db):
			_cached_free_ingredients.append({"id": iid_s, "have": have_q})
	_cached_free_ingredients.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var pa := int(IsleProceduralCookingScript.classify_ingredient(String(a["id"]), db).get("priority", 50))
		var pb := int(IsleProceduralCookingScript.classify_ingredient(String(b["id"]), db).get("priority", 50))
		if pa != pb:
			return pa > pb
		return String(a["id"]) < String(b["id"])
	)

	var cur_st := "cooking" if station_mode == "stove" else "craft"
	var all_recs: Array[Dictionary] = []
	for rid in diy.learned_recipes:
		var r := db.get_recipe(rid)
		if not r.is_empty():
			all_recs.append(r)
	for crec in diy.get_custom_recipes():
		all_recs.append(crec)

	for r in all_recs:
		var rid := String(r.get("id", ""))
		var rec_st := String(r.get("workbench_kind", "craft"))
		var is_cook := (rec_st == "cooking")
		if _cat_filter == "cooking":
			if not is_cook:
				continue
		elif _cat_filter != "all":
			if is_cook or String(r.get("category", "")) != _cat_filter:
				continue
		# Consistent station rule across both [可制] filter and card LED / craft CTA:
		var check_st := cur_st if at_workbench else rec_st
		var ok_mk := false
		if pockets != null:
			ok_mk = bool(diy.can_craft_on(rid, pockets, check_st, 1, {}, {}, eff_home, eff_helper).get("ok", false))
		_cached_can_craft[rid] = ok_mk
		if _only_craftable and not ok_mk:
			continue
		_cached_filtered_recipes.append(r)


func setup_custom_studio(p_onboarding: Variant, p_ugc_registry: Variant, p_catalog: ValleyCatalog = null, p_designs: Variant = null) -> void:
	onboarding_ref = p_onboarding
	ugc_registry_ref = p_ugc_registry
	if p_catalog != null:
		catalog = p_catalog
	if p_designs != null:
		designs_ref = p_designs


func open_modal(p_at_workbench: bool = true, initial_tab: String = "", p_station_mode: String = "") -> void:
	if bound_cid.strip_edges().is_empty():
		bound_cid = "clover"
	_craft_success = ""
	at_workbench = p_at_workbench
	if not p_station_mode.is_empty():
		station_mode = p_station_mode
	else:
		station_mode = "workbench" if p_at_workbench else "book"

	var want_tab := initial_tab.strip_edges()
	if want_tab in ["custom", "customize", "woodcraft"] and station_mode != "stove":
		open_woodcraft_studio_requested.emit(at_workbench, station_mode)
		return

	if want_tab == "freeform_cook":
		freeform_mode = true
	elif want_tab == "cooking_book":
		freeform_mode = false
	elif station_mode == "stove" and at_workbench and diy != null and want_tab in ["", "cooking"]:
		freeform_mode = _stove_prefer_freeform
	else:
		freeform_mode = false

	if freeform_mode:
		_cat_filter = "cooking"
	elif not want_tab.is_empty() and not (want_tab in ["custom", "customize", "woodcraft", "cooking_book"]):
		_cat_filter = want_tab
	elif station_mode == "stove" or want_tab == "cooking_book":
		_cat_filter = "cooking"
	elif _cat_filter == "cooking" and station_mode != "stove":
		_cat_filter = "all"

	is_open = true
	visible = true
	_batch_qty = 1
	_page = 0
	_craft_anim_t = -1.0
	_stage_spinning = false
	_drag_cand_idx = -1
	_drag_active = false
	_flying_tosses.clear()
	_pot_puffs.clear()
	if _culinary_stage != null and is_instance_valid(_culinary_stage):
		_culinary_stage.set_sizzle_progress(-1.0)
	set_process(false)
	_kstate.reset(self)
	_invalidate_recipe_cache()
	_ensure_valid_selection()
	_clamp_batch_qty()
	_compute_layout()
	IsleMotionScript.animate_modal_open(self)
	ValleyPocketUiTheme.play_sfx("open", self)
	_request_visible_thumbs()
	queue_redraw()


func close_modal() -> void:
	if not is_open:
		return
	is_open = false
	freeform_mode = false
	if _turntable != null:
		_turntable.set_process(false)
	_craft_anim_t = -1.0
	_stage_spinning = false
	_drag_cand_idx = -1
	_drag_active = false
	_flying_tosses.clear()
	_pot_puffs.clear()
	if _culinary_stage != null and is_instance_valid(_culinary_stage):
		_culinary_stage.set_sizzle_progress(-1.0)
	_pending_craft_id = ""
	_pending_freeform_payload.clear()
	_pending_craft_cid = ""
	_pending_craft_seq = -1
	_sync_name_edit_visibility()
	_has_explicit_bound_home = false
	bound_cid = "clover"
	resident_name = ""
	bound_home = null
	bound_helper_pockets = null
	_has_explicit_bound_helper = false
	_cached_helper_ref = null
	_cached_helper_rev = -1
	_cached_pockets_rev = -1
	_cached_home_storage_rev = -1
	_cached_home_fridge_sig = -1
	_cached_pocket_counts.clear()
	_cached_unlocked_counts.clear()
	_cached_cook_pocket_counts.clear()
	_cached_cook_unlocked_counts.clear()
	_cached_free_ingredients.clear()
	_recipe_cache_dirty = true
	bound_control_seq = -1
	if _default_pockets != null:
		pockets = _default_pockets
		_pockets_has_peek = -1
	set_process(false)
	_card_rects.clear()
	_batch_rects.clear()
	_batch_row_rect = Rect2()
	_batch_dec_rect = Rect2()
	_batch_val_rect = Rect2()
	_batch_inc_rect = Rect2()
	_pag_rects.clear()
	_kstate.reset(self)
	IsleMotionScript.animate_modal_close(self, func() -> void:
		_release_turntable()
		closed.emit()
	)


func export_view_state() -> Dictionary:
	return {
		"at_workbench": at_workbench,
		"station_mode": station_mode,
		"cat_filter": _cat_filter,
		"only_craftable": _only_craftable,
		"selected_recipe_id": _selected_recipe_id,
		"page": _page,
	}


func restore_view_state(st: Dictionary) -> void:
	_craft_success = ""
	at_workbench = bool(st.get("at_workbench", true))
	station_mode = String(st.get("station_mode", "workbench" if at_workbench else "book"))
	_cat_filter = String(st.get("cat_filter", "all"))
	_only_craftable = bool(st.get("only_craftable", false))
	_selected_recipe_id = String(st.get("selected_recipe_id", ""))
	_page = maxi(0, int(st.get("page", 0)))
	_batch_qty = 1
	_craft_anim_t = -1.0
	is_open = true
	visible = true
	_kstate.reset(self)
	_invalidate_recipe_cache()
	_ensure_valid_selection()
	_clamp_batch_qty()
	_compute_layout()
	IsleMotionScript.animate_modal_open(self)
	ValleyPocketUiTheme.play_sfx("open", self)
	_request_visible_thumbs()
	queue_redraw()


func refresh() -> void:
	if is_open:
		_invalidate_recipe_cache()
		_ensure_valid_selection()
		_clamp_batch_qty()
		_compute_layout()
		_request_visible_thumbs()
		queue_redraw()


func get_max_craftable(recipe_id: String = "") -> int:
	_sync_live_stock_cache_if_needed()
	var rid := recipe_id if not recipe_id.is_empty() else _selected_recipe_id
	if rid.is_empty() or db == null or diy == null or pockets == null:
		return 0
	var srec := diy.get_any_recipe(rid)
	if srec.is_empty():
		return 0
	var rec_st := String(srec.get("workbench_kind", "craft"))
	var check_st := ("cooking" if station_mode == "stove" else "craft") if at_workbench else rec_st
	var eff_home_mc: Variant = _effective_home()
	var eff_helper_mc: IslePocketsScript = _effective_helper_pockets()
	var best := 0
	for q in range(1, MAX_BATCH_QTY + 1):
		if bool(diy.can_craft_on(rid, pockets, check_st, q, {}, {}, eff_home_mc, eff_helper_mc).get("ok", false)):
			best = q
		else:
			break
	return best


func _clamp_batch_qty() -> void:
	var max_c := maxi(1, get_max_craftable(_selected_recipe_id))
	_batch_qty = clampi(_batch_qty, 1, max_c)


static func _compact_card_name(full_nm: String, max_px: float) -> String:
	if full_nm.is_empty() or M.measure_text_px(full_nm, 12) <= max_px:
		return full_nm
	if COMPACT_NAME_OVERRIDES.has(full_nm):
		var ov := String(COMPACT_NAME_OVERRIDES[full_nm])
		if M.measure_text_px(ov, 12) <= max_px:
			return ov
		return M.fit_text_px(ov, max_px, 12)
	var candidate := full_nm
	if candidate.begins_with("简陋") and candidate.length() > 2:
		candidate = candidate.substr(2)
	elif candidate.begins_with("金色") and candidate.length() > 2:
		candidate = "金" + candidate.substr(2)
	elif candidate.begins_with("木制") and candidate.length() > 2:
		candidate = candidate.substr(2)
	elif candidate.begins_with("朴素") and candidate.length() > 2:
		candidate = candidate.substr(2)
	if M.measure_text_px(candidate, 12) <= max_px:
		return candidate
	return M.fit_text_px(candidate, max_px, 12)


func get_panel_rect() -> Rect2:
	_compute_layout()
	return _panel_rect


func _process(delta: float) -> void:
	if not is_open:
		set_process(false)
		return
	var keep_running := false

	if not _flying_tosses.is_empty():
		var fi: int = _flying_tosses.size() - 1
		while fi >= 0:
			var ft: Dictionary = _flying_tosses[fi]
			var nt: float = float(ft.get("t", 0.0)) + delta
			var dur: float = maxf(0.08, float(ft.get("dur", 0.19)))
			ft["t"] = nt
			if nt >= dur:
				var landed_into_pot: bool = bool(ft.get("into_pot", true))
				var landed_to: Vector2 = ft.get("to", Vector2.ZERO) as Vector2
				_flying_tosses.remove_at(fi)
				if landed_into_pot:
					if _culinary_stage != null and is_instance_valid(_culinary_stage):
						_culinary_stage.trigger_toss_bounce()
					_spawn_pot_puffs(landed_to, 5)
			else:
				_flying_tosses[fi] = ft
				keep_running = true
			fi -= 1
		_request_fg_redraw()

	if not _pot_puffs.is_empty():
		var pi_p: int = _pot_puffs.size() - 1
		while pi_p >= 0:
			var pf: Dictionary = _pot_puffs[pi_p]
			var pt: float = float(pf.get("t", 0.0)) + delta
			var pdur: float = maxf(0.10, float(pf.get("dur", 0.30)))
			if pt >= pdur:
				_pot_puffs.remove_at(pi_p)
			else:
				pf["t"] = pt
				var ppos: Vector2 = pf.get("pos", Vector2.ZERO) as Vector2
				var pvel: Vector2 = pf.get("vel", Vector2.ZERO) as Vector2
				pf["pos"] = ppos + pvel * delta
				pf["vel"] = pvel * maxf(0.0, 1.0 - delta * 4.5)
				_pot_puffs[pi_p] = pf
				keep_running = true
			pi_p -= 1
		_request_fg_redraw()

	if _craft_anim_t >= 0.0:
		_craft_anim_t += delta
		var sizzle_frac: float = clampf(_craft_anim_t / 0.55, 0.0, 1.0)
		if freeform_mode and _culinary_stage != null and is_instance_valid(_culinary_stage):
			_culinary_stage.set_sizzle_progress(sizzle_frac)
		queue_redraw()
		if _craft_anim_t >= 0.55:
			_craft_anim_t = -1.0
			if _culinary_stage != null and is_instance_valid(_culinary_stage):
				_culinary_stage.set_sizzle_progress(-1.0)
			if not _pending_freeform_payload.is_empty():
				var fpl := _pending_freeform_payload.duplicate(true)
				_pending_freeform_payload.clear()
				custom_craft_requested.emit(fpl)
				_invalidate_recipe_cache()
				_compute_layout()
				_spawn_pot_puffs(_pot_stage_target_pos(), 7)
				_request_visible_thumbs()
				queue_redraw()
				if _flying_tosses.is_empty() and _pot_puffs.is_empty():
					set_process(false)
				return
			var rid := _pending_craft_id
			var bq := _pending_craft_qty
			_pending_craft_id = ""
			craft_requested.emit(rid, bq)
			_invalidate_recipe_cache()
			_clamp_batch_qty()
			queue_redraw()
		else:
			keep_running = true

	if not keep_running:
		set_process(false)


func show_craft_success(recipe_id: String, output_qty: int) -> void:
	# Refresh can select a different recipe when the craftable-only filter is active.
	if not is_open or (not _selected_recipe_id.is_empty() and _selected_recipe_id != recipe_id):
		return
	var verb := "已烹饪" if station_mode == "stove" else "已制作"
	_craft_success = "%s ×%d" % [verb, output_qty]
	queue_redraw()


func _craft_button_state() -> Dictionary:
	var cooking := String(diy.get_any_recipe(_selected_recipe_id).get("workbench_kind", "craft")) == "cooking"
	var station := "cooking" if station_mode == "stove" else "craft"
	var check := diy.can_craft_on(_selected_recipe_id, pockets, station, _batch_qty, {}, {}, _effective_home(), _effective_helper_pockets())
	var reason := String(check.get("reason", ""))
	if not at_workbench or reason == "wrong_station":
		return {"label": "需在灶台" if cooking else "需在工作台", "enabled": false}
	if check.get("ok", false):
		var action := "烹饪" if cooking else "制作"
		return {"label": action if _craft_success.is_empty() else "再次" + action, "enabled": true}
	if reason == "insufficient_materials" and not _craft_success.is_empty():
		return {"label": _craft_success, "enabled": false, "completed": true}
	match reason:
		"cooking_locked": return {"label": "未解锁", "enabled": false}
		"pocket_full": return {"label": "口袋已满", "enabled": false}
		"materials_locked": return {"label": "锁定/装备中", "enabled": false}
	return {"label": "材料不足", "enabled": false}


func _category_recipes() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if db == null or diy == null:
		return out
	for rid in diy.learned_recipes:
		var r := db.get_recipe(rid)
		if r.is_empty():
			continue
		var is_cook := (String(r.get("workbench_kind", "craft")) == "cooking")
		if _cat_filter == "cooking":
			if not is_cook:
				continue
		elif _cat_filter != "all":
			if is_cook or String(r.get("category", "")) != _cat_filter:
				continue
		out.append(r)
	if _cat_filter in ["all", "cooking"]:
		for crec in diy.get_custom_recipes():
			out.append(crec)
	return out


func _filtered_recipes() -> Array[Dictionary]:
	_sync_live_stock_cache_if_needed()
	if _recipe_cache_dirty:
		_rebuild_recipe_cache()
	return _cached_filtered_recipes


func _empty_state_copy() -> Dictionary:
	if _only_craftable and not _craft_success.is_empty():
		return {"title": _craft_success, "sub": "关闭「可制」查看其他配方"}
	if db == null or diy == null:
		return {"title": "暂无配方", "sub": ""}
	var cat_list := _category_recipes()
	if cat_list.is_empty():
		if _cat_filter == "cooking" and not diy.cooking_unlocked:
			return {"title": "尚未解锁经典食谱", "sub": "可在掌机「生活印记」兑换料理入门，或切回「自由创菜」"}
		if diy.learned_recipes.is_empty():
			return {"title": "暂无配方", "sub": ""}
		return {"title": "此分类暂无配方", "sub": ""}
	if _only_craftable:
		var cur_st := "cooking" if station_mode == "stove" else "craft"
		var n_wrong_station := 0
		var n_locked := 0
		var n_full := 0
		var n_missing := 0
		var eff_helper_es := _effective_helper_pockets()
		for r in cat_list:
			var rid := String(r.get("id", ""))
			var is_cook := (String(r.get("workbench_kind", "craft")) == "cooking")
			var check_st := cur_st if at_workbench else ("cooking" if is_cook else "craft")
			var rsn := String(diy.can_craft_on(rid, pockets, check_st, 1, {}, {}, _effective_home(), eff_helper_es).get("reason", ""))
			match rsn:
				"wrong_station": n_wrong_station += 1
				"materials_locked": n_locked += 1
				"pocket_full": n_full += 1
				_: n_missing += 1
		if n_wrong_station == cat_list.size():
			if station_mode == "stove":
				return {"title": "灶台仅支持料理", "sub": ""}
			return {"title": "料理需在灶台制作", "sub": ""}
		if n_locked > 0:
			return {"title": "材料锁定或装备中", "sub": "%d 项配方材料已锁定" % n_locked}
		if n_full > 0 and n_missing == 0:
			return {"title": "口袋空间不足", "sub": ""}
		return {"title": "当前材料不足", "sub": "已学会 %d 项配方" % cat_list.size()}
	return {"title": "暂无配方", "sub": ""}


func _ensure_valid_selection() -> void:
	var list := _filtered_recipes()
	for r in list:
		if String(r.get("id", "")) == _selected_recipe_id:
			_clamp_batch_qty()
			return
	if not list.is_empty():
		_craft_success = ""
	_selected_recipe_id = String(list[0].get("id", "")) if not list.is_empty() else ""
	_batch_qty = 1
	_clamp_batch_qty()


func _compute_layout() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	_tier = M.ui_tier(vs)
	_is_compact = (_tier != M.TIER_DESKTOP or vs.y < 520.0)
	var is_tiny := (_tier == M.TIER_TINY)
	var pw: float = minf(vs.x - 16.0, 520.0 if is_tiny else (616.0 if _tier == M.TIER_WIDE_SHORT else (636.0 if vs.x < 850.0 else 832.0)))
	var ph: float = minf(vs.y - 16.0, 344.0 if is_tiny else (344.0 if _tier == M.TIER_WIDE_SHORT else (396.0 if vs.y < 520.0 else 522.0)))
	var px := roundf((vs.x - pw) * 0.5)
	var py := roundf((vs.y - ph) * 0.5)
	_panel_rect = Rect2(px, py, pw, ph)

	var pad := M.SP_12 if (_tier != M.TIER_DESKTOP or vs.x < 850.0) else M.SP_16
	var hdr_h := M.H_KEY_SM if _tier != M.TIER_DESKTOP else M.H_KEY_MD
	var close_w := 24.0 if is_tiny else 28.0
	_close_rect = Rect2(px + pw - pad - close_w, py + pad, close_w, hdr_h)
	var filt_w := 0.0 if freeform_mode else (28.0 if is_tiny else 60.0)
	_filter_rect = Rect2() if freeform_mode else Rect2(_close_rect.position.x - filt_w - M.SP_8, py + pad, filt_w, hdr_h)

	var can_show_cook_toggle := (station_mode == "stove" or _cat_filter == "cooking" or freeform_mode) and diy != null and (station_mode == "stove" or freeform_mode or diy.cooking_unlocked)
	if freeform_mode:
		_studio_btn_rect = Rect2()
		_tabletop_btn_rect = Rect2()
		var ft_w := 60.0 if is_tiny else 80.0
		_freeform_toggle_rect = Rect2(_close_rect.position.x - ft_w - 6.0, py + pad, ft_w, hdr_h)
		var wh_w := 60.0 if is_tiny else 80.0
		_free_whim_rect = Rect2(_freeform_toggle_rect.position.x - wh_w - M.SP_4, py + pad, wh_w, hdr_h)
	elif station_mode != "stove":
		_free_whim_rect = Rect2()
		var st_w := 68.0 if is_tiny else 92.0
		_studio_btn_rect = Rect2(_filter_rect.position.x - st_w - M.SP_8, py + pad, st_w, hdr_h)
		var tt_w := 56.0 if is_tiny else 66.0
		_tabletop_btn_rect = Rect2(_studio_btn_rect.position.x - tt_w - M.SP_4, py + pad, tt_w, hdr_h)
		if can_show_cook_toggle:
			var ck_w := 68.0 if is_tiny else 92.0
			_freeform_toggle_rect = Rect2(_tabletop_btn_rect.position.x - ck_w - M.SP_4, py + pad, ck_w, hdr_h)
		else:
			_freeform_toggle_rect = Rect2()
	else:
		_free_whim_rect = Rect2()
		_studio_btn_rect = Rect2()
		_tabletop_btn_rect = Rect2()
		if can_show_cook_toggle:
			var ck_w2 := 68.0 if is_tiny else 92.0
			_freeform_toggle_rect = Rect2(_filter_rect.position.x - ck_w2 - M.SP_8, py + pad, ck_w2, hdr_h)
		else:
			_freeform_toggle_rect = Rect2()

	_tab_rects.clear()
	var inner_w := pw - pad * 2.0
	var body_y := 0.0
	if freeform_mode:
		# Single-row unified top toolbar (no redundant "自由创菜" title row!):
		# [emblem] [炖煮][煎烤][烘焙][凉拌][冲泡]  ...  [随手配][食谱簿][×]
		var show_emb := (vs.x >= 480.0)
		var tx0 := px + pad + (20.0 if (show_emb and is_tiny) else (24.0 if show_emb else 0.0))
		var tx_end := _free_whim_rect.position.x - (8.0 if is_tiny else 12.0)
		var avail_tabs_w := maxf(140.0, tx_end - tx0)
		var n_mtabs := IsleProceduralCookingScript.METHODS.size()
		var m_gap := M.SP_4
		var m_tw := floorf((avail_tabs_w - m_gap * float(n_mtabs - 1)) / float(n_mtabs))
		var mtx := tx0
		for ti_f in range(n_mtabs):
			var cur_mtw := m_tw if ti_f < n_mtabs - 1 else (tx_end - mtx)
			_tab_rects.append(Rect2(mtx, py + pad, cur_mtw, hdr_h))
			mtx += cur_mtw + m_gap
		body_y = py + pad + hdr_h + M.SP_8
	else:
		var ty := py + pad + hdr_h + M.SP_8
		var th := M.H_KEY_SM
		var tab_gap := M.SP_4
		var n_tabs := CAT_TABS.size()
		var tw := floorf((inner_w - tab_gap * float(n_tabs - 1)) / float(n_tabs))
		var tx := px + pad
		for ti in range(n_tabs):
			var cur_tw := tw if ti < n_tabs - 1 else (px + pw - pad - tx)
			_tab_rects.append(Rect2(tx, ty, cur_tw, th))
			tx += cur_tw + tab_gap
		body_y = ty + th + M.SP_8

	var body_h := py + ph - pad - body_y
	var split_gap := M.SP_12 if (_tier != M.TIER_DESKTOP or vs.x < 740.0) else M.SP_16

	_card_rects.clear()
	_batch_rects.clear()
	_free_pot_rects.clear()
	_free_glaze_rects.clear()
	_custom_rec_edit_rect = Rect2()
	_custom_rec_del_rect = Rect2()
	_free_name_rect = Rect2()
	_free_stage_rect = Rect2()
	_free_glaze_rect = Rect2()
	_free_seed_rect = Rect2()
	_free_save_rect = Rect2()
	_free_clear_rect = Rect2()

	var left_ratio: float = 0.50 if freeform_mode else 0.56
	var left_w: float = floorf((inner_w - split_gap) * left_ratio) if freeform_mode else (minf(276.0, floorf((inner_w - split_gap) * 0.56)) if is_tiny else (334.0 if _tier == M.TIER_WIDE_SHORT else floorf((inner_w - split_gap) * 0.58)))
	var right_x := px + pad + left_w + split_gap
	var right_w := px + pw - pad - right_x
	_left_lcd_r = Rect2(px + pad, body_y, left_w, body_h)
	_right_lcd_r = Rect2(right_x, body_y, right_w, body_h)

	var cols := 3 if (freeform_mode or is_tiny or left_w < 380.0) else 4
	var rows_vis := 3
	var per_page := cols * rows_vis
	var gap := M.SP_4 if (_tier != M.TIER_DESKTOP or vs.x < 740.0) else M.SP_8
	var pag_h := 20.0 if _tier != M.TIER_DESKTOP else M.H_KEY_SM
	var inner_pad := 6.0 if vs.x < 740.0 else M.SP_8
	var inner_x := px + pad + inner_pad
	var inner_y := body_y + inner_pad
	var grid_w := left_w - inner_pad * 2.0
	var cw := floorf((grid_w - gap * float(cols - 1)) / float(cols))
	var ch := floorf((body_h - inner_pad * 2.0 - pag_h - M.SP_8 - gap * float(rows_vis - 1)) / float(rows_vis))

	if _recipe_cache_dirty:
		_rebuild_recipe_cache()

	if freeform_mode:
		_total_pages = maxi(1, int(ceil(float(_cached_free_ingredients.size()) / float(per_page))))
		_page = clampi(_page, 0, _total_pages - 1)
		var fs0 := _page * per_page
		for fk in range(mini(per_page, _cached_free_ingredients.size() - fs0)):
			var fr_i := fk / cols
			var fc_i := fk % cols
			var fentry := _cached_free_ingredients[fs0 + fk]
			_card_rects.append({
				"rect": Rect2(inner_x + float(fc_i) * (cw + gap), inner_y + float(fr_i) * (ch + gap), cw, ch),
				"item_id": String(fentry["id"]),
				"have": int(fentry["have"]),
			})
	else:
		var list := _filtered_recipes()
		_total_pages = maxi(1, int(ceil(float(list.size()) / float(per_page))))
		_page = clampi(_page, 0, _total_pages - 1)
		var s0 := _page * per_page
		for k in range(mini(per_page, list.size() - s0)):
			var r_i := k / cols
			var c_i := k % cols
			var rec := list[s0 + k]
			_card_rects.append({
				"rect": Rect2(inner_x + float(c_i) * (cw + gap), inner_y + float(r_i) * (ch + gap), cw, ch),
				"recipe_id": String(rec["id"]),
			})
	var pag_r := Rect2(px + pad + M.SP_8, body_y + body_h - pag_h - M.SP_4, left_w - M.SP_16, pag_h)
	_pag_rects = _calc_pag_rects(pag_r, _total_pages, is_tiny)

	var ultra_short := (vs.y < 310.0)
	var r_in_pad := 6.0 if ultra_short else (M.SP_8 if is_tiny else 10.0)
	var cta_h := 22.0 if ultra_short else (M.H_KEY_SM if _tier != M.TIER_DESKTOP else M.H_KEY_MD)
	_craft_btn_rect = Rect2(right_x + r_in_pad, body_y + body_h - cta_h - (4.0 if ultra_short else M.SP_8), right_w - r_in_pad * 2.0, cta_h)

	var bh := 20.0 if ultra_short else M.H_KEY_SM
	var by := _craft_btn_rect.position.y - bh - M.SP_4
	var row_w := right_w - r_in_pad * 2.0
	_batch_row_rect = Rect2(right_x + r_in_pad, by, row_w, bh)

	if freeform_mode:
		_batch_dec_rect = Rect2()
		_batch_inc_rect = Rect2()
		_batch_val_rect = Rect2()
		var clr_w := 44.0 if is_tiny else 54.0
		_free_clear_rect = Rect2(roundf(_batch_row_rect.end.x - clr_w), by, clr_w, bh)
		_free_save_rect = Rect2(_batch_row_rect.position.x, by, maxf(64.0, _free_clear_rect.position.x - _batch_row_rect.position.x - M.SP_4), bh)

		var rx0 := right_x + r_in_pad
		var ry0 := body_y + r_in_pad
		var nm_h := 20.0 if ultra_short else (22.0 if _tier != M.TIER_DESKTOP else 24.0)
		var seed_w := 48.0 if is_tiny else 66.0
		_free_seed_rect = Rect2(roundf(rx0 + row_w - seed_w), ry0, seed_w, nm_h)
		_free_name_rect = Rect2(rx0, ry0, maxf(64.0, _free_seed_rect.position.x - rx0 - M.SP_4), nm_h)

		var stat_band_h := 14.0 if ultra_short else 16.0
		_free_stat_y = by - 5.0
		var tok_h := 20.0 if ultra_short else (26.0 if is_tiny else 30.0)
		var tok_y := by - stat_band_h - tok_h - 3.0
		var tok_gap := 4.0
		var tok_w := floorf((row_w - tok_gap * 3.0) / 4.0)
		for pi in range(4):
			var cur_tw_p := tok_w if pi < 3 else (rx0 + row_w - (rx0 + float(pi) * (tok_w + tok_gap)))
			_free_pot_rects.append(Rect2(rx0 + float(pi) * (tok_w + tok_gap), tok_y, cur_tw_p, tok_h))

		var stg_top := ry0 + nm_h + (3.0 if ultra_short else 5.0)
		var stg_bot := tok_y - (3.0 if ultra_short else 5.0)
		var stg_h := maxf(28.0, stg_bot - stg_top)
		_free_stage_rect = Rect2(rx0, stg_top, row_w, stg_h)

		var sw_sz := 12.0 if stg_h < 68.0 else (15.0 if is_tiny else 17.0)
		var sw_gap := 3.0
		# Offset by 8.0 so the selected swatch's +2px outer ring aligns to exact (6, 6) uipx stage inset!
		var sx0 := _free_stage_rect.position.x + 8.0
		var sy0 := _free_stage_rect.position.y + 8.0
		if stg_h >= sw_sz * 4.0 + sw_gap * 3.0 + 16.0:
			for gi in range(IsleProceduralCookingScript.GLAZES.size()):
				_free_glaze_rects.append(Rect2(sx0, sy0 + float(gi) * (sw_sz + sw_gap), sw_sz, sw_sz))
		else:
			for gi2 in range(IsleProceduralCookingScript.GLAZES.size()):
				var gc := gi2 % 2
				var gr := gi2 / 2
				_free_glaze_rects.append(Rect2(sx0 + float(gc) * (sw_sz + sw_gap), sy0 + float(gr) * (sw_sz + sw_gap), sw_sz, sw_sz))
		if not _free_glaze_rects.is_empty():
			var u_r := _free_glaze_rects[0]
			for gr_i in _free_glaze_rects:
				u_r = u_r.merge(gr_i)
			_free_glaze_rect = u_r
	else:
		var lbl_w := 30.0 if is_tiny else 36.0
		var step_w := minf(row_w - lbl_w - M.SP_4, 152.0 if not is_tiny else 124.0)
		var btn_w := 24.0 if is_tiny else (26.0 if _tier != M.TIER_DESKTOP else 28.0)
		var step_x := roundf(_batch_row_rect.end.x - step_w)
		_batch_dec_rect = Rect2(step_x, by, btn_w, bh)
		_batch_inc_rect = Rect2(roundf(_batch_row_rect.end.x - btn_w), by, btn_w, bh)
		var val_x := _batch_dec_rect.end.x + M.SP_4
		var val_w := maxf(32.0, _batch_inc_rect.position.x - M.SP_4 - val_x)
		_batch_val_rect = Rect2(val_x, by, val_w, bh - 2.0)
		if diy != null and diy.has_custom_recipe(_selected_recipe_id):
			var act_y := body_y + (10.0 if is_tiny else 12.0) + (21.0 if not is_tiny else 18.0)
			var act_w := 36.0 if is_tiny else 44.0
			var rx_end := right_x + right_w - r_in_pad
			_custom_rec_del_rect = Rect2(rx_end - act_w, act_y, act_w, 20.0)
			_custom_rec_edit_rect = Rect2(_custom_rec_del_rect.position.x - act_w - 4.0, act_y, act_w, 20.0)
	_layout_dirty = false
	_layout_vp_size = vs
	_sync_name_edit_visibility()


func _can_cook_freeform_now() -> bool:
	if not at_workbench or station_mode != "stove" or diy == null or pockets == null or _free_pot.is_empty():
		return false
	return bool(diy.can_cook_freeform(_build_freeform_spec(), pockets, 1, {}, {}, _effective_home(), _effective_helper_pockets()).get("ok", false))


func _can_craft_selected_now() -> bool:
	if freeform_mode:
		return _can_cook_freeform_now()
	if not at_workbench or _selected_recipe_id.is_empty() or diy == null or pockets == null:
		return false
	var st_k := "cooking" if station_mode == "stove" else "craft"
	return bool(diy.can_craft_on(_selected_recipe_id, pockets, st_k, _batch_qty, {}, {}, _effective_home(), _effective_helper_pockets()).get("ok", false))


func _collect_hit_rects() -> Dictionary:
	var hits: Dictionary = {
		"close": _close_rect,
	}
	if _filter_rect.has_area():
		hits["filter"] = _filter_rect
	if _freeform_toggle_rect.has_area():
		hits["toggle_freeform"] = _freeform_toggle_rect
	if _studio_btn_rect.has_area():
		hits["open_woodcraft"] = _studio_btn_rect
	if _tabletop_btn_rect.has_area():
		hits["open_tabletop"] = _tabletop_btn_rect
	for ti in range(_tab_rects.size()):
		hits["tab_%d" % ti] = _tab_rects[ti]
	for ci in range(_card_rects.size()):
		hits["card_%d" % ci] = _card_rects[ci]["rect"] as Rect2
	var pr: Rect2 = _pag_rects.get("prev_rect", Rect2()) as Rect2
	var nr: Rect2 = _pag_rects.get("next_rect", Rect2()) as Rect2
	if pr.has_area() and _page > 0:
		hits["pag_prev"] = pr
	if nr.has_area() and _page + 1 < _total_pages:
		hits["pag_next"] = nr
	if freeform_mode:
		if _free_whim_rect.has_area() and not _cached_free_ingredients.is_empty():
			hits["free_whim"] = _free_whim_rect
		for gi_h in range(_free_glaze_rects.size()):
			if _free_glaze_rects[gi_h].has_area():
				hits["glaze_%d" % gi_h] = _free_glaze_rects[gi_h]
		if _free_seed_rect.has_area():
			hits["free_seed"] = _free_seed_rect
		for pi in range(_free_pot_rects.size()):
			if pi < _free_pot.size() and _free_pot_rects[pi].has_area():
				hits["pot_%d" % pi] = _free_pot_rects[pi]
		if _free_save_rect.has_area():
			hits["free_save"] = _free_save_rect
		if _free_clear_rect.has_area() and not _free_pot.is_empty():
			hits["free_clear"] = _free_clear_rect
		if _craft_btn_rect.has_area() and _can_cook_freeform_now():
			hits["cta"] = _craft_btn_rect
	elif not _selected_recipe_id.is_empty():
		if _custom_rec_edit_rect.has_area():
			hits["crec_edit"] = _custom_rec_edit_rect
		if _custom_rec_del_rect.has_area():
			hits["crec_del"] = _custom_rec_del_rect
		var max_c := get_max_craftable(_selected_recipe_id)
		if _batch_dec_rect.has_area() and _batch_qty > 1:
			hits["batch_dec"] = _batch_dec_rect
		if _batch_inc_rect.has_area() and max_c > 1 and _batch_qty < max_c:
			hits["batch_inc"] = _batch_inc_rect
		if _craft_btn_rect.has_area() and _can_craft_selected_now():
			hits["cta"] = _craft_btn_rect
	return hits


func _unhandled_input(event: InputEvent) -> void:
	if not is_open or not visible:
		return
	if event is InputEventKey:
		var vp := get_viewport()
		if vp != null:
			var fo := vp.gui_get_focus_owner()
			if fo is LineEdit or fo is TextEdit:
				return
		var ke := event as InputEventKey
		if ke.pressed and not ke.echo and ke.keycode == KEY_ESCAPE:
			close_modal()
			if vp != null:
				vp.set_input_as_handled()


func _gui_input(event: InputEvent) -> void:
	if not is_open or _craft_anim_t >= 0.0:
		return
	if event is InputEventMouseButton:
		var mb_pre := event as InputEventMouseButton
		if mb_pre.pressed and mb_pre.button_index == MOUSE_BUTTON_WHEEL_UP:
			if _page > 0:
				_page -= 1
				_compute_layout()
				ValleyPocketUiTheme.play_sfx("tab", self)
				_request_visible_thumbs()
				queue_redraw()
			accept_event()
			return
		if mb_pre.pressed and mb_pre.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			if _page + 1 < _total_pages:
				_page += 1
				_compute_layout()
				_request_visible_thumbs()
				ValleyPocketUiTheme.play_sfx("tab", self)
				queue_redraw()
			accept_event()
			return
		if mb_pre.pressed and mb_pre.button_index == MOUSE_BUTTON_RIGHT:
			close_modal()
			accept_event()
			return

	# Freeform 3D Stage Drag-to-Spin & Pantry Drag-and-Toss
	if freeform_mode:
		if event is InputEventMouseMotion:
			var mm := event as InputEventMouseMotion
			if _stage_spinning:
				var dx_s: float = mm.position.x - _stage_spin_last_x
				_stage_spin_last_x = mm.position.x
				if _culinary_stage != null and is_instance_valid(_culinary_stage):
					_culinary_stage.add_yaw(dx_s * 0.95)
				accept_event()
				return
			if _drag_cand_idx >= 0:
				_drag_pos = mm.position
				if not _drag_active and _drag_pos.distance_to(_drag_press_pos) >= 6.0:
					_drag_active = true
					_kstate.reset(self)
					queue_redraw()
				if _drag_active:
					_request_fg_redraw()
					accept_event()
					return
		elif event is InputEventMouseButton and not (event as InputEventMouseButton).canceled:
			var mb_f := event as InputEventMouseButton
			if mb_f.button_index == MOUSE_BUTTON_LEFT:
				var mp_f := mb_f.position
				if mb_f.pressed:
					var on_glaze := false
					for gr_c in _free_glaze_rects:
						if gr_c.has_point(mp_f):
							on_glaze = true
							break
					if not on_glaze and _free_stage_rect.has_area() and _free_stage_rect.has_point(mp_f):
						_stage_spinning = true
						_stage_spin_last_x = mp_f.x
						accept_event()
						return
					for ci_d in range(_card_rects.size()):
						var cd_d := _card_rects[ci_d]
						if (cd_d["rect"] as Rect2).has_point(mp_f):
							var iid_d := String(cd_d.get("item_id", ""))
							var have_d := int(cd_d.get("have", 0))
							if have_d - _pot_used_count(iid_d) > 0:
								_drag_cand_idx = ci_d
								_drag_press_pos = mp_f
								_drag_pos = mp_f
								_drag_item_id = iid_d
								_drag_have_qty = have_d
							break
				else:
					if _stage_spinning:
						_stage_spinning = false
						accept_event()
						return
					if _drag_active:
						var drop_ok := _free_stage_rect.grow(10.0).has_point(mp_f) or _right_lcd_r.has_point(mp_f)
						var d_iid := _drag_item_id
						var d_have := _drag_have_qty
						_drag_active = false
						_drag_cand_idx = -1
						if drop_ok:
							if not _try_toss_into_pot(d_iid, d_have, mp_f, true):
								ValleyPocketUiTheme.play_sfx("deny", self)
						else:
							ValleyPocketUiTheme.play_sfx("cancel", self)
						_request_fg_redraw()
						queue_redraw()
						accept_event()
						return
					_drag_cand_idx = -1

	var hits := _collect_hit_rects()
	var prev_hover: String = _kstate.hover_id
	var clicked := _kstate.update_click(self, event, hits)
	if freeform_mode and _kstate.hover_id != prev_hover:
		_request_fg_redraw()
	if event is InputEventMouseButton and not (event as InputEventMouseButton).canceled:
		var mb := event as InputEventMouseButton
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		var mp := mb.position
		if mb.pressed and not _panel_rect.has_point(mp):
			close_modal()
			accept_event()
			return
		if not clicked:
			accept_event()
			return

		if _close_rect.has_point(mp):
			close_modal()
			accept_event()
			return
		if _freeform_toggle_rect.has_area() and _freeform_toggle_rect.has_point(mp):
			freeform_mode = not freeform_mode
			if station_mode == "stove":
				_stove_prefer_freeform = freeform_mode
			if freeform_mode:
				_cat_filter = "cooking"
			_page = 0
			_card_rects.clear()
			_pag_rects.clear()
			_invalidate_recipe_cache()
			if not freeform_mode:
				_ensure_valid_selection()
			_compute_layout()
			ValleyPocketUiTheme.play_sfx("tab", self)
			_request_visible_thumbs()
			queue_redraw()
			accept_event()
			return
		if freeform_mode and _free_whim_rect.has_area() and _free_whim_rect.has_point(mp):
			_apply_chef_whim()
			accept_event()
			return
		if _studio_btn_rect.has_area() and _studio_btn_rect.has_point(mp):
			open_woodcraft_studio_requested.emit(at_workbench, station_mode)
			accept_event()
			return
		if _tabletop_btn_rect.has_area() and _tabletop_btn_rect.has_point(mp):
			open_tabletop_requested.emit()
			accept_event()
			return

		if _filter_rect.has_area() and _filter_rect.has_point(mp):
			_craft_success = ""
			_only_craftable = not _only_craftable
			_page = 0
			_card_rects.clear()
			_pag_rects.clear()
			_invalidate_recipe_cache()
			_ensure_valid_selection()
			_compute_layout()
			ValleyPocketUiTheme.play_sfx("tab", self)
			_request_visible_thumbs()
			queue_redraw()
			accept_event()
			return

		for ti in range(_tab_rects.size()):
			if _tab_rects[ti].has_point(mp):
				_craft_success = ""
				if freeform_mode:
					var next_m := String(IsleProceduralCookingScript.METHODS[ti]["id"])
					if next_m != _free_method:
						_free_method = next_m
						_sync_name_edit_visibility()
						ValleyPocketUiTheme.play_sfx("tab", self)
						_request_visible_thumbs()
						queue_redraw()
				else:
					var next_tab := String(CAT_TABS[ti]["id"])
					if next_tab != _cat_filter:
						_cat_filter = next_tab
						_page = 0
						_card_rects.clear()
						_pag_rects.clear()
						_invalidate_recipe_cache()
						_ensure_valid_selection()
						_compute_layout()
						ValleyPocketUiTheme.play_sfx("tab", self)
						_request_visible_thumbs()
						queue_redraw()
				accept_event()
				return

		var pr: Rect2 = _pag_rects.get("prev_rect", Rect2()) as Rect2
		var nr: Rect2 = _pag_rects.get("next_rect", Rect2()) as Rect2
		if pr.has_area() and pr.has_point(mp):
			if _page > 0:
				_page -= 1
				_compute_layout()
				_request_visible_thumbs()
				ValleyPocketUiTheme.play_sfx("tab", self)
				queue_redraw()
			accept_event()
			return
		if nr.has_area() and nr.has_point(mp):
			if _page + 1 < _total_pages:
				_page += 1
				_compute_layout()
				_request_visible_thumbs()
				ValleyPocketUiTheme.play_sfx("tab", self)
				queue_redraw()
			accept_event()
			return

		if freeform_mode:
			for cd_f in _card_rects:
				var cr_f := cd_f["rect"] as Rect2
				if cr_f.has_point(mp):
					var f_iid := String(cd_f.get("item_id", ""))
					var f_have := int(cd_f.get("have", 0))
					if not _try_toss_into_pot(f_iid, f_have, cr_f.get_center(), false):
						ValleyPocketUiTheme.play_sfx("deny", self)
					accept_event()
					return
			for gi_c in range(_free_glaze_rects.size()):
				if _free_glaze_rects[gi_c].has_point(mp):
					if _free_glaze_idx != gi_c:
						_free_glaze_idx = gi_c
						_sync_name_edit_visibility()
						if _culinary_stage != null and is_instance_valid(_culinary_stage):
							_culinary_stage.trigger_spin_step(28.0)
						ValleyPocketUiTheme.play_sfx("tab", self)
						_request_visible_thumbs()
						queue_redraw()
					accept_event()
					return
			if _free_seed_rect.has_area() and _free_seed_rect.has_point(mp):
				_free_seed = posmod(_free_seed + 1, IsleProceduralCookingScript.MAX_PLATING_SEEDS)
				_sync_name_edit_visibility()
				if _culinary_stage != null and is_instance_valid(_culinary_stage):
					_culinary_stage.trigger_spin_step(90.0)
				ValleyPocketUiTheme.play_sfx("tab", self)
				_request_visible_thumbs()
				queue_redraw()
				accept_event()
				return
			for pi in range(_free_pot_rects.size()):
				if pi < _free_pot.size() and _free_pot_rects[pi].has_point(mp):
					var rem_id := String(_free_pot[pi].get("id", ""))
					if _remove_ingredient_from_pot(pi):
						_spawn_ingredient_toss(rem_id, _free_pot_rects[pi].get_center(), _left_lcd_r.get_center(), false, 0.0)
						_sync_name_edit_visibility()
						if _culinary_stage != null and is_instance_valid(_culinary_stage):
							_culinary_stage.trigger_spin_step(-24.0)
						ValleyPocketUiTheme.play_sfx("cancel", self)
						_request_visible_thumbs()
						queue_redraw()
					accept_event()
					return
			if _free_save_rect.has_area() and _free_save_rect.has_point(mp):
				_free_save_recipe = not _free_save_recipe
				ValleyPocketUiTheme.play_sfx("press", self)
				queue_redraw()
				accept_event()
				return
			if _free_clear_rect.has_area() and _free_clear_rect.has_point(mp) and not _free_pot.is_empty():
				_free_pot.clear()
				_sync_name_edit_visibility()
				if _culinary_stage != null and is_instance_valid(_culinary_stage):
					_culinary_stage.trigger_spin_step(-45.0)
				ValleyPocketUiTheme.play_sfx("cancel", self)
				queue_redraw()
				accept_event()
				return
			if _craft_btn_rect.has_point(mp) and _craft_anim_t < 0.0 and _can_cook_freeform_now():
				var pl := _build_freeform_spec()
				pl["kind"] = "freeform_cook"
				pl["bound_cid"] = bound_cid
				pl["bound_control_seq"] = bound_control_seq
				_pending_freeform_payload = pl
				_pending_craft_cid = bound_cid
				_pending_craft_seq = bound_control_seq
				_craft_anim_t = 0.0
				if _culinary_stage != null and is_instance_valid(_culinary_stage):
					_culinary_stage.set_sizzle_progress(0.01)
				set_process(true)
				ValleyPocketUiTheme.play_sfx("confirm", self)
				queue_redraw()
			accept_event()
			return

		for cd in _card_rects:
			if (cd["rect"] as Rect2).has_point(mp):
				_craft_success = ""
				_selected_recipe_id = String(cd["recipe_id"])
				_batch_qty = 1
				_clamp_batch_qty()
				_compute_layout()
				ValleyPocketUiTheme.play_sfx("press", self)
				_request_visible_thumbs()
				queue_redraw()
				accept_event()
				return

		if _custom_rec_edit_rect.has_area() and _custom_rec_edit_rect.has_point(mp) and diy != null:
			var crec_e := diy.get_any_recipe(_selected_recipe_id)
			if not crec_e.is_empty():
				ValleyPocketUiTheme.play_sfx("tab", self)
				_load_recipe_into_freeform(crec_e)
			accept_event()
			return
		if _custom_rec_del_rect.has_area() and _custom_rec_del_rect.has_point(mp) and diy != null and diy.has_custom_recipe(_selected_recipe_id):
			ValleyPocketUiTheme.play_sfx("cancel", self)
			custom_craft_requested.emit({
				"kind": "delete_custom_recipe",
				"recipe_id": _selected_recipe_id,
				"bound_cid": bound_cid,
				"bound_control_seq": bound_control_seq,
			})
			_invalidate_recipe_cache()
			_ensure_valid_selection()
			_compute_layout()
			queue_redraw()
			accept_event()
			return

		var max_c := get_max_craftable(_selected_recipe_id)
		if _batch_dec_rect.has_area() and _batch_dec_rect.has_point(mp):
			if _batch_qty > 1:
				_craft_success = ""
				_batch_qty -= 1
				var n_d := float(_batch_qty - 1) / float(maxi(1, max_c - 1))
				ValleyPocketUiTheme.play_slider_tick(n_d, self, _batch_qty <= 1)
				queue_redraw()
			accept_event()
			return
		if _batch_inc_rect.has_area() and _batch_inc_rect.has_point(mp):
			if max_c > 1 and _batch_qty < max_c:
				_craft_success = ""
				_batch_qty += 1
				var n_u := float(_batch_qty - 1) / float(maxi(1, max_c - 1))
				ValleyPocketUiTheme.play_slider_tick(n_u, self, _batch_qty >= max_c)
				queue_redraw()
			accept_event()
			return
		if at_workbench and _craft_btn_rect.has_point(mp) and _craft_anim_t < 0.0 and not _selected_recipe_id.is_empty():
			if _craft_button_state().enabled:
				_craft_success = ""
				_pending_craft_id = _selected_recipe_id
				_pending_craft_qty = _batch_qty
				_pending_craft_cid = bound_cid
				_pending_craft_seq = bound_control_seq
				_craft_anim_t = 0.0
				set_process(true)
				ValleyPocketUiTheme.play_sfx("confirm", self)
				queue_redraw()
			accept_event()


func _draw() -> void:
	if not is_open or db == null or diy == null or pockets == null:
		return
	_sync_live_stock_cache_if_needed()
	if _recipe_cache_dirty or _layout_dirty or _layout_vp_size != size:
		_compute_layout()
	var f := M.get_body_font()
	if f == null:
		return

	draw_rect(Rect2(Vector2.ZERO, size), M.COL_BACKDROP, true)
	M.draw_chassis(self, _panel_rect, true, M.COL_PANEL)

	var is_tiny := (_tier == M.TIER_TINY)
	var pad := M.SP_12 if (_tier != M.TIER_DESKTOP or size.x < 850.0) else M.SP_16
	var px := _panel_rect.position.x
	var py := _panel_rect.position.y
	var pw := _panel_rect.size.x
	var ph := _panel_rect.size.y

	if not freeform_mode:
		M.draw_rainbow_emblem(self, Vector2(px + pad, roundf(py + pad + (_close_rect.size.y - 14.0) * 0.5)), 10.0)
		var title: String = "料理灶台" if station_mode == "stove" else ("工作台工坊" if at_workbench else "配方手帐")
		M.draw_text(self, f, Vector2(px + pad + 24.0, M.text_baseline_y(py + pad, _close_rect.size.y, 12)), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)
	elif size.x >= 480.0:
		M.draw_rainbow_emblem(self, Vector2(px + pad, roundf(py + pad + (_close_rect.size.y - 14.0) * 0.5)), 10.0)

	if _free_whim_rect.has_area():
		var can_whim := not _cached_free_ingredients.is_empty()
		M.draw_icon_keycap(self, _free_whim_rect, "sparkle", "随配" if is_tiny else "随手配", "gold" if can_whim else "locked", can_whim and _kstate.is_pressed("free_whim"), can_whim and _kstate.is_hovered("free_whim"))
	if _freeform_toggle_rect.has_area():
		var ft_lbl := ("食谱" if is_tiny else "食谱簿") if freeform_mode else ("创菜" if is_tiny else "自由创菜")
		var ft_tone := "mint" if freeform_mode else "gold"
		M.draw_icon_keycap(self, _freeform_toggle_rect, "diy_card" if freeform_mode else "cooking_pot", ft_lbl, ft_tone, _kstate.is_pressed("toggle_freeform"), _kstate.is_hovered("toggle_freeform"))
	if _studio_btn_rect.has_area():
		M.draw_icon_keycap(self, _studio_btn_rect, "cube_plus", "木雕" if is_tiny else "自由木雕", "gold", _kstate.is_pressed("open_woodcraft"), _kstate.is_hovered("open_woodcraft"))
	if _tabletop_btn_rect.has_area():
		M.draw_icon_keycap(self, _tabletop_btn_rect, "book", "桌游", "normal", _kstate.is_pressed("open_tabletop"), _kstate.is_hovered("open_tabletop"))

	if not freeform_mode:
		var cnt_s := "%d/%d" % [diy.learned_recipes.size() + diy.custom_recipes.size(), db.recipes.size() + diy.custom_recipes.size()]
		var cnt_w := clampf(M.measure_text_px(cnt_s, 12) + 44.0, 70.0, 112.0)
		var anchor_left := _close_rect.position.x
		for cand_r in [_filter_rect, _studio_btn_rect, _tabletop_btn_rect, _freeform_toggle_rect]:
			if cand_r.has_area():
				anchor_left = minf(anchor_left, cand_r.position.x)
		var cnt_right := anchor_left - M.SP_8
		if cnt_right - cnt_w >= px + pad + 108.0:
			M.draw_badge_pill(self, Rect2(cnt_right - cnt_w, py + pad + 1.0, cnt_w, _close_rect.size.y - 2.0), "diy_card", cnt_s)
		M.draw_icon_keycap(self, _filter_rect, "check", "" if is_tiny else "可制", "mint" if _only_craftable else "normal", _kstate.is_pressed("filter"), _kstate.is_hovered("filter"))
	M.draw_icon_keycap(self, _close_rect, "close", "", "normal", _kstate.is_pressed("close"), _kstate.is_hovered("close"))

	if freeform_mode:
		for ti_m in range(IsleProceduralCookingScript.METHODS.size()):
			var md_m := IsleProceduralCookingScript.METHODS[ti_m]
			var mid_m := String(md_m["id"])
			var tk_m := "tab_%d" % ti_m
			var tr_m := _tab_rects[ti_m]
			var ic_m := String(md_m["icon"]) if tr_m.size.x >= 54.0 else ""
			M.draw_icon_keycap(self, tr_m, ic_m, String(md_m["label"]), "mint" if mid_m == _free_method else "normal", _kstate.is_pressed(tk_m), _kstate.is_hovered(tk_m))
	else:
		for ti in range(CAT_TABS.size()):
			var tid := String(CAT_TABS[ti]["id"])
			var active := (tid == _cat_filter)
			var tone := "mint" if active else ("gold" if (tid == "cooking" and station_mode == "stove") else "normal")
			var tlbl := String(CAT_TABS[ti]["label"])
			var tk := "tab_%d" % ti
			M.draw_icon_keycap(self, _tab_rects[ti], String(CAT_TABS[ti]["icon"]), tlbl, tone, _kstate.is_pressed(tk), _kstate.is_hovered(tk))

	var left_r := _left_lcd_r
	M.draw_lcd_screen(self, left_r, false, true)
	var right_r := _right_lcd_r
	M.draw_lcd_screen(self, right_r, false, true)

	var pag_h := 20.0 if _tier != M.TIER_DESKTOP else M.H_KEY_SM
	var pag_r := Rect2(left_r.position.x + M.SP_8, left_r.end.y - pag_h - M.SP_4, left_r.size.x - M.SP_16, pag_h)

	if freeform_mode:
		_draw_freeform_composer(f, left_r, right_r, pag_r, pag_h, is_tiny)
		return

	var hovered_hint_rect := Rect2()
	var hovered_hint_text := ""
	for ci in range(_card_rects.size()):
		var cd := _card_rects[ci]
		var cr := cd["rect"] as Rect2
		var rid := String(cd["recipe_id"])
		var rec := diy.get_any_recipe(rid)
		var out_id := String(rec.get("output", ""))
		var out_var := String(rec.get("variant", ""))
		var is_custom_rec := bool(rec.get("custom", false))
		var is_sel := (rid == _selected_recipe_id)
		var can_mk := bool(_cached_can_craft.get(rid, false))
		var ck := "card_%d" % ci
		var cf := M.draw_keycap(self, cr, "mint" if is_sel else "normal", _kstate.is_pressed(ck), _kstate.is_hovered(ck))
		if is_sel:
			M.draw_focus_brackets(self, cr, 0.0, M.COL_HOT)
		var thumb: Texture2D = _thumbnail(out_id) if out_var.is_empty() else (thumb_baker.get_thumb(out_id, out_var) if thumb_baker != null else null)
		var full_nm := String(rec.get("name", "")) if is_custom_rec else db.get_item_name(out_id)
		var lbl_w := cf.size.x - 2.0
		var wrap_two := cf.size.y >= 54.0 and M.measure_text_px(full_nm, 12) > lbl_w
		var avail_h := maxf(20.0, cf.size.y - (28.0 if wrap_two else 16.0))
		var th_rect := Rect2(cf.position.x + 2.0, cf.position.y + 1.0, cf.size.x - 4.0, avail_h)
		if thumb != null:
			M.draw_pixel_thumb(self, thumb, th_rect)
		else:
			_draw_thumb_placeholder(th_rect)
		if can_mk:
			M.draw_led(self, Vector2(cf.end.x - 9.0, cf.position.y + 3.0), true)
		var nm_col := M.COL_ON_INK if is_sel else (M.COL_INK_DEEP if can_mk else M.COL_SCREEN_DIM)
		var card_shortened := false
		if wrap_two:
			var n_ch := full_nm.length()
			var split_i := clampi((n_ch + 1) / 2, 1, maxi(1, n_ch - 1))
			var l1 := full_nm.substr(0, split_i)
			var l2 := full_nm.substr(split_i)
			if M.measure_text_px(l1, 12) > lbl_w or M.measure_text_px(l2, 12) > lbl_w:
				var wlines := M.wrap_text_px(full_nm, lbl_w, 12)
				l1 = String(wlines[0]) if wlines.size() > 0 else full_nm
				l2 = String(wlines[1]) if wlines.size() > 1 else ""
				if wlines.size() > 2:
					l2 = M.fit_text_px(l2 + String(wlines[2]), lbl_w, 12)
					card_shortened = true
			M.draw_text(self, f, Vector2(cf.position.x + 1.0, cf.end.y - 15.0), l1, HORIZONTAL_ALIGNMENT_CENTER, lbl_w, 12, nm_col)
			if not l2.is_empty():
				M.draw_text(self, f, Vector2(cf.position.x + 1.0, cf.end.y - 3.0), l2, HORIZONTAL_ALIGNMENT_CENTER, lbl_w, 12, nm_col)
		else:
			var short_nm := _compact_card_name(full_nm, lbl_w)
			card_shortened = (short_nm != full_nm)
			M.draw_text(self, f, Vector2(cf.position.x + 1.0, cf.end.y - 3.0), short_nm, HORIZONTAL_ALIGNMENT_CENTER, lbl_w, 12, nm_col)
		if card_shortened and _kstate.is_hovered(ck):
			hovered_hint_rect = cr
			hovered_hint_text = full_nm

	M.draw_pagination_bar(self, pag_r, _page, _total_pages, is_tiny, _kstate)

	if _selected_recipe_id.is_empty():
		var es := _empty_state_copy()
		M.draw_text(self, f, Vector2(left_r.position.x + 8.0, roundf(left_r.position.y + (left_r.size.y - pag_h) * 0.5)), String(es.get("title", "暂无匹配配方")), HORIZONTAL_ALIGNMENT_CENTER, left_r.size.x - 16.0, 12, M.COL_SCREEN_DIM)
		M.draw_empty_state(self, right_r, "diy_card", String(es.get("title", "暂无配方")), String(es.get("sub", "")))
		if is_tiny and _kstate.is_hovered("filter"):
			M.draw_key_hint(self, _filter_rect, "显示全部配方" if _only_craftable else "仅看可制作")
		return

	var max_c := get_max_craftable(_selected_recipe_id)
	_batch_qty = clampi(_batch_qty, 1, maxi(1, max_c))
	var srec := diy.get_any_recipe(_selected_recipe_id)
	var sout := String(srec.get("output", ""))
	var svar := String(srec.get("variant", ""))
	var s_is_custom := bool(srec.get("custom", false))
	var s_disp_name := String(srec.get("name", "")) if s_is_custom else db.get_item_name(sout)
	var out_qty := maxi(1, int(srec.get("qty", 1)))
	var lpad := 10.0
	var rx := right_r.position.x + lpad
	var ry := right_r.position.y + lpad
	var rw := right_r.size.x - lpad * 2.0
	var pbox := 48.0 if _tier != M.TIER_DESKTOP else 56.0
	M._draw_chamfer_rect(self, rx, ry, pbox, pbox, 2.0, M.COL_RULE)
	draw_rect(Rect2(rx + 1.0, ry + 1.0, pbox - 2.0, pbox - 2.0), Color("#F3EFE2"), true)
	var thumb_big: Texture2D = _thumbnail(sout) if svar.is_empty() else (thumb_baker.get_thumb(sout, svar) if thumb_baker != null else null)
	if thumb_big != null:
		M.draw_pixel_thumb(self, thumb_big, Rect2(rx + 2.0, ry + 2.0, pbox - 4.0, pbox - 4.0))
	else:
		_draw_thumb_placeholder(Rect2(rx + 2.0, ry + 2.0, pbox - 4.0, pbox - 4.0))
	var ix0 := rx + pbox + 10.0
	var tw_info := rx + rw - ix0
	M.draw_text(self, f, Vector2(ix0, ry + 14.0), M.fit_text_px(s_disp_name, tw_info, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)
	var qty_s := "×%d" % (out_qty * _batch_qty)
	var qty_w := minf(tw_info, maxf(62.0, M.measure_text_px(qty_s, 12) + 42.0))
	M.draw_status_pill(self, Rect2(ix0, ry + 21.0, qty_w, 19.0), "cube_plus", qty_s, "ok")
	var ed_pts := int(srec.get("edible_stamina", db.get_edible_stamina(sout))) if s_is_custom else db.get_edible_stamina(sout)
	if s_is_custom and _custom_rec_edit_rect.has_area() and _custom_rec_del_rect.has_area():
		M.draw_icon_keycap(self, _custom_rec_edit_rect, "", "改版", "gold", _kstate.is_pressed("crec_edit"), _kstate.is_hovered("crec_edit"))
		M.draw_icon_keycap(self, _custom_rec_del_rect, "", "删谱", "normal", _kstate.is_pressed("crec_del"), _kstate.is_hovered("crec_del"))
	elif ed_pts > 0 and String(srec.get("workbench_kind", "craft")) == "cooking":
		var ed_s := "体力+%d" % ed_pts
		var ed_w := maxf(76.0, M.measure_text_px(ed_s, 12) + 42.0)
		if ix0 + qty_w + 5.0 + ed_w <= rx + rw + 2.0:
			M.draw_status_pill(self, Rect2(ix0 + qty_w + 5.0, ry + 21.0, ed_w, 19.0), "apple", ed_s, "warn")
		elif pbox >= 54.0:
			M.draw_status_pill(self, Rect2(ix0, ry + 42.0, minf(tw_info, ed_w), 19.0), "apple", ed_s, "warn")
	else:
		var sp_v := db.get_sell_price(sout)
		if sp_v > 0:
			var sp_s := "售 %s G" % IsleWalletScript.format_number(sp_v)
			var sp_w := maxf(70.0, M.measure_text_px(sp_s, 12) + 42.0)
			if ix0 + qty_w + 5.0 + sp_w <= rx + rw + 2.0:
				M.draw_badge_pill(self, Rect2(ix0 + qty_w + 5.0, ry + 21.0, sp_w, 19.0), "coin", sp_s)
			elif pbox >= 54.0:
				M.draw_badge_pill(self, Rect2(ix0, ry + 42.0, minf(tw_info, sp_w), 19.0), "coin", sp_s)

	var hl_y := ry + pbox + 8.0
	M.draw_hairline(self, rx, hl_y, rw)
	var ing_lbl_y := hl_y + 15.0
	M.draw_text(self, f, Vector2(rx, ing_lbl_y), "所需材料", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
	var ing_top := ing_lbl_y + 5.0
	var ing_bottom := (_batch_row_rect.position.y - 5.0) if _batch_row_rect.has_area() else (_craft_btn_rect.position.y - 6.0)
	var avail_ing_h := maxf(20.0, ing_bottom - ing_top)
	var ingr := srec.get("ingredients", {}) as Dictionary
	var is_cook_rec := (String(srec.get("workbench_kind", "craft")) == "cooking")
	_draw_ingredients_block(f, rx, rw, ing_top, ing_bottom, avail_ing_h, ingr, _batch_qty, false, is_cook_rec)

	# Batch Stepper: "数量"  [ - ]  N / max  [ + ]
	var can_dec := _batch_qty > 1
	var can_inc := max_c > 1 and _batch_qty < max_c
	M.draw_text(self, f, Vector2(_batch_row_rect.position.x, M.text_baseline_y(_batch_row_rect.position.y, _batch_row_rect.size.y, 12)), "数量", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
	M.draw_icon_keycap(self, _batch_dec_rect, "", "-", "normal" if can_dec else "locked", can_dec and _kstate.is_pressed("batch_dec"), can_dec and _kstate.is_hovered("batch_dec"))
	M.draw_cozy_card(self, _batch_val_rect, Color("#FAF6EA"), M.COL_RULE, Color(0, 0, 0, 0), 2.5)
	var val_txt := ("%d / %d" % [_batch_qty, max_c]) if max_c >= 1 else "×1"
	var val_col := (M.COL_ACCENT_TEXT if _batch_qty > 1 else M.COL_INK_DEEP) if max_c >= 1 else M.COL_SCREEN_DIM
	M.draw_text(self, f, Vector2(_batch_val_rect.position.x, M.text_baseline_y(_batch_val_rect.position.y, _batch_val_rect.size.y, 12)), val_txt, HORIZONTAL_ALIGNMENT_CENTER, _batch_val_rect.size.x, 12, val_col)
	M.draw_icon_keycap(self, _batch_inc_rect, "", "+", "normal" if can_inc else "locked", can_inc and _kstate.is_pressed("batch_inc"), can_inc and _kstate.is_hovered("batch_inc"))

	if _craft_anim_t >= 0.0:
		var frac := clampf(_craft_anim_t / 0.55, 0.0, 1.0)
		M.draw_segmented_meter(self, _craft_btn_rect, frac, 10)
		var prog_lbl := "烹饪中" if is_cook_rec else "制作中"
		var prog_w := M.measure_text_px(prog_lbl, 12) + 12.0
		var prog_r := Rect2(roundf(_craft_btn_rect.get_center().x - prog_w * 0.5), roundf(_craft_btn_rect.get_center().y - 8.0), prog_w, 16.0)
		M._draw_round_box(self, prog_r, Color("#FCF9F1", 0.92), M.COL_RULE, 1, 4)
		M.draw_text(self, f, Vector2(prog_r.position.x, M.text_baseline_y(prog_r.position.y, prog_r.size.y, 12)), prog_lbl, HORIZONTAL_ALIGNMENT_CENTER, prog_r.size.x, 12, M.COL_ACCENT_TEXT)
	else:
		var state := _craft_button_state()
		if state.get("completed", false):
			M.draw_badge_pill(self, _craft_btn_rect, "check", state.label, Color("#EDF6EE"), Color("#A9D2B2"), M.COL_ACCENT_TEXT)
		else:
			var can_now := bool(state.enabled)
			M.draw_icon_keycap(self, _craft_btn_rect, "cooking_pot" if is_cook_rec else "hammer", state.label, "coral" if can_now else "locked", can_now and _kstate.is_pressed("cta"), can_now and _kstate.is_hovered("cta"))

	if not hovered_hint_text.is_empty() and hovered_hint_rect.has_area():
		M.draw_key_hint(self, hovered_hint_rect, hovered_hint_text)
	elif is_tiny and _kstate.is_hovered("filter"):
		M.draw_key_hint(self, _filter_rect, "显示全部配方" if _only_craftable else "仅看可制作")


func _draw_ingredients_block(f: Font, rx: float, rw: float, ing_top: float, ing_bottom: float, avail_ing_h: float, ingr: Dictionary, mult_qty: int, force_two_col: bool = false, use_cook_stock: bool = false) -> void:
	var ing_keys := ingr.keys()
	var n_ing := ing_keys.size()
	if n_ing <= 0:
		return
	var unlocked_map: Dictionary = _cached_cook_unlocked_counts if use_cook_stock else _cached_unlocked_counts
	var total_map: Dictionary = _cached_cook_pocket_counts if use_cook_stock else _cached_pocket_counts
	var use_two_col := force_two_col or (n_ing >= 3 and avail_ing_h < float(n_ing) * 21.0)
	if use_two_col:
		var n_rows := int(ceil(float(n_ing) * 0.5))
		var rh2 := clampf(floorf((avail_ing_h - float(maxi(0, n_rows - 1)) * 3.0) / float(maxi(1, n_rows))), 16.0, 26.0)
		var cw2 := floorf((rw - 6.0) * 0.5)
		for idx_i in range(n_ing):
			var iid := String(ing_keys[idx_i])
			var need := int(ingr[iid]) * mult_qty
			var have := int(unlocked_map.get(iid, 0))
			var locked_n := maxi(0, int(total_map.get(iid, 0)) - have)
			var ok_i := have >= need
			var col_i := idx_i % 2
			var row_i := idx_i / 2
			var cx_i := rx + float(col_i) * (cw2 + 6.0)
			var cy_i := ing_top + float(row_i) * (rh2 + 3.0)
			if cy_i + rh2 > ing_bottom + 2.0:
				break
			var ith := _thumbnail(iid)
			var ic_s2 := 16.0
			var ic_r2 := Rect2(cx_i, roundf(cy_i + (rh2 - ic_s2) * 0.5), ic_s2, ic_s2)
			if ith != null:
				M.draw_pixel_thumb(self, ith, ic_r2)
			else:
				_draw_thumb_placeholder(ic_r2)
			var ty_r2 := M.text_baseline_y(cy_i, rh2, 12)
			var cnt_t := "%d/%d" % [have, need]
			var cnt_tw := M.measure_text_px(cnt_t, 12) + 4.0
			var lock_pad2 := 14.0 if locked_n > 0 else 0.0
			var nm_w2 := maxf(24.0, cw2 - ic_s2 - cnt_tw - lock_pad2 - 6.0)
			M.draw_text(self, f, Vector2(cx_i + ic_s2 + 4.0, ty_r2), M.fit_text_px(db.get_item_name(iid), nm_w2, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_INK)
			if locked_n > 0:
				var l_ic2 := M.get_duotone_icon("lock", 12, false)
				if l_ic2 != null:
					draw_texture(l_ic2, Vector2(roundf(cx_i + cw2 - cnt_tw - 13.0), roundf(cy_i + (rh2 - 12.0) * 0.5)))
			M.draw_text(self, f, Vector2(cx_i + cw2 - cnt_tw, ty_r2), cnt_t, HORIZONTAL_ALIGNMENT_RIGHT, cnt_tw, 12, M.COL_ACCENT_TEXT if ok_i else M.STATUS_WARN_FG)
			M.draw_hairline(self, cx_i, cy_i + rh2, cw2)
	else:
		var row_h := clampf(floorf((avail_ing_h - float(maxi(0, n_ing - 1)) * 2.0) / float(n_ing)), 18.0, 28.0)
		var ic_sz := 16.0 if row_h < 25.0 else 20.0
		var iy := ing_top
		for idx_i in range(n_ing):
			var iid := String(ing_keys[idx_i])
			var need := int(ingr[iid]) * mult_qty
			var have := int(unlocked_map.get(iid, 0))
			var locked_n := maxi(0, int(total_map.get(iid, 0)) - have)
			var ok_i := have >= need
			var ith := _thumbnail(iid)
			var ic_r := Rect2(rx, roundf(iy + (row_h - ic_sz) * 0.5), ic_sz, ic_sz)
			if ith != null:
				M.draw_pixel_thumb(self, ith, ic_r)
			else:
				_draw_thumb_placeholder(ic_r)
			var ty_r := M.text_baseline_y(iy, row_h, 12)
			var lock_pad := 16.0 if locked_n > 0 else 0.0
			M.draw_text(self, f, Vector2(rx + ic_sz + 8.0, ty_r), M.fit_text_px(db.get_item_name(iid), rw - ic_sz - 70.0 - lock_pad, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_INK)
			if locked_n > 0:
				var l_ic := M.get_duotone_icon("lock", 12, false)
				if l_ic != null:
					draw_texture(l_ic, Vector2(roundf(rx + rw - 74.0), roundf(iy + (row_h - 12.0) * 0.5)))
			M.draw_text(self, f, Vector2(rx + rw - 60.0, ty_r), "%d / %d" % [have, need], HORIZONTAL_ALIGNMENT_RIGHT, 60.0, 12, M.COL_ACCENT_TEXT if ok_i else M.STATUS_WARN_FG)
			M.draw_hairline(self, rx, iy + row_h, rw)
			iy += row_h + 2.0


func _draw_freeform_composer(f: Font, left_r: Rect2, _right_r: Rect2, pag_r: Rect2, pag_h: float, is_tiny: bool) -> void:
	_fg_hover_rect = Rect2()
	_fg_hover_text = ""

	if _cached_free_ingredients.is_empty():
		M.draw_empty_state(self, Rect2(left_r.position.x, left_r.position.y, left_r.size.x, left_r.size.y - pag_h), "cooking_pot", "暂无可入锅食材", "")
	else:
		for ci in range(_card_rects.size()):
			var cd := _card_rects[ci]
			var cr := cd["rect"] as Rect2
			var iid := String(cd.get("item_id", ""))
			var have_q := int(cd.get("have", 0))
			var used_q := _pot_used_count(iid)
			var rem_q := maxi(0, have_q - used_q)
			var ck := "card_%d" % ci
			var is_dragging_this := _drag_active and _drag_cand_idx == ci
			var tone := "mint" if used_q > 0 else ("normal" if rem_q > 0 else "locked")
			var cf := M.draw_keycap(self, cr, tone, (not is_dragging_this) and _kstate.is_pressed(ck), (not is_dragging_this) and _kstate.is_hovered(ck))
			var role_col := _role_dot_color(String(IsleProceduralCookingScript.classify_ingredient(iid, db).get("role", "veggie")))
			draw_rect(Rect2(cf.position.x + 3.0, cf.position.y + 3.0, 4.0, 4.0), role_col, true)
			var ith: Texture2D = thumb_baker.get_thumb(iid) if (thumb_baker != null and thumb_baker.has_method("get_thumb")) else null
			var lbl_w := cf.size.x - 4.0
			var avail_h := maxf(18.0, cf.size.y - 16.0)
			var th_r := Rect2(cf.position.x + 2.0, cf.position.y + 1.0, cf.size.x - 4.0, avail_h)
			if ith != null:
				M.draw_pixel_thumb(self, ith, th_r)
			else:
				_draw_thumb_placeholder(th_r)
			if used_q > 0:
				var pot_s := "锅%d" % used_q
				var pot_w := ceilf(M.measure_text_px(pot_s, 12)) + 6.0
				var pot_r := Rect2(cf.position.x + 8.0, cf.position.y + 1.0, pot_w, 13.0)
				M._draw_round_box(self, pot_r, Color("#FAF4E4"), M.COL_ACCENT_TEXT, 1, 3)
				M.draw_text(self, f, Vector2(pot_r.position.x, M.text_baseline_y(pot_r.position.y, pot_r.size.y, 12)), pot_s, HORIZONTAL_ALIGNMENT_CENTER, pot_r.size.x, 12, M.COL_HOT_SIDE)
			var badge_s := "×%d" % have_q
			var badge_col := M.COL_ON_INK if used_q > 0 else (M.COL_ACCENT_TEXT if rem_q > 0 else M.COL_SCREEN_DIM)
			M.draw_text(self, f, Vector2(cf.end.x - M.measure_text_px(badge_s, 12) - 3.0, cf.position.y + 12.0), badge_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, badge_col)
			var full_card_nm := db.get_item_name(iid)
			var short_nm := _compact_card_name(full_card_nm, lbl_w)
			M.draw_text(self, f, Vector2(cf.position.x + 2.0, cf.end.y - 3.0), short_nm, HORIZONTAL_ALIGNMENT_CENTER, lbl_w, 12, M.COL_ON_INK if used_q > 0 else M.COL_INK_DEEP)
			if _kstate.is_hovered(ck) and (used_q > 0 or short_nm != full_card_nm):
				_fg_hover_rect = cr
				if used_q > 0:
					_fg_hover_text = "%s · 库存 %d · 锅中 %d" % [full_card_nm, have_q, used_q]
				else:
					_fg_hover_text = full_card_nm
		M.draw_pagination_bar(self, pag_r, _page, _total_pages, is_tiny, _kstate)

	# Top-right Plating Spin Keycap (beside DishNameEdit)
	var sd_lbl := ("盘%d" if is_tiny else "摆盘%d") % (_free_seed + 1)
	M.draw_icon_keycap(self, _free_seed_rect, "", sd_lbl, "normal", _kstate.is_pressed("free_seed"), _kstate.is_hovered("free_seed"))

	# Center Hero: Recessed 3D Culinary Hearth & Dish Turntable Stage Bezel
	if _free_stage_rect.has_area():
		M._draw_round_box(self, _free_stage_rect, Color("#F2ECE0"), M.COL_LO, 2, 5)
		if _culinary_stage == null or not _culinary_stage.visible or DisplayServer.get_name() == "headless":
			var live_dna_fb := _current_freeform_dna()
			if not live_dna_fb.is_empty():
				var d_th: Texture2D = thumb_baker.get_thumb(IsleProceduralCookingScript.CUSTOM_DISH_ITEM_ID, live_dna_fb) if (thumb_baker != null and thumb_baker.has_method("get_thumb")) else null
				var fb_sz := minf(_free_stage_rect.size.x, _free_stage_rect.size.y) - 8.0
				var fb_r := Rect2(roundf(_free_stage_rect.get_center().x - fb_sz * 0.5), roundf(_free_stage_rect.get_center().y - fb_sz * 0.5), fb_sz, fb_sz)
				if d_th != null:
					M.draw_pixel_thumb(self, d_th, fb_r)

	# 4 Tactile Pot Ingredient Tokens Strip (single cozy iconic row below the 3D Stage)
	for pi in range(_free_pot_rects.size()):
		var sr := _free_pot_rects[pi]
		if pi < _free_pot.size():
			var pe := _free_pot[pi]
			var piid := String(pe["id"])
			var pq := int(pe["qty"])
			var pk := "pot_%d" % pi
			var scf := M.draw_keycap(self, sr, "normal", _kstate.is_pressed(pk), _kstate.is_hovered(pk))
			var ic_s := clampf(minf(scf.size.y - 4.0, scf.size.x * 0.42), 12.0, 20.0)
			var pth: Texture2D = thumb_baker.get_thumb(piid) if (thumb_baker != null and thumb_baker.has_method("get_thumb")) else null
			var q_str := "×%d" % pq
			var qw := M.measure_text_px(q_str, 12)
			var content_w := ic_s + 2.0 + qw
			var sx_tok := roundf(scf.position.x + maxf(2.0, (scf.size.x - content_w) * 0.5))
			var ic_r := Rect2(sx_tok, roundf(scf.position.y + (scf.size.y - ic_s) * 0.5), ic_s, ic_s)
			if pth != null:
				M.draw_pixel_thumb(self, pth, ic_r)
			else:
				_draw_thumb_placeholder(ic_r)
			var ty_p := M.text_baseline_y(scf.position.y, scf.size.y, 12)
			M.draw_text(self, f, Vector2(ic_r.end.x + 2.0, ty_p), q_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_HOT_SIDE, true)
			if _kstate.is_hovered(pk):
				_fg_hover_rect = sr
				_fg_hover_text = "%s ×%d" % [db.get_item_name(piid), pq]
		else:
			var hi_drop := _drag_active
			M._draw_round_box(self, sr, Color("#F3EFE2") if not hi_drop else Color("#EDF7EE"), M.COL_RULE if not hi_drop else M.COL_ON_SIDE, 1, 4)
			M.draw_text(self, f, Vector2(sr.position.x, M.text_baseline_y(sr.position.y, sr.size.y, 12)), "+", HORIZONTAL_ALIGNMENT_CENTER, sr.size.x, 12, M.COL_VENT if not hi_drop else M.COL_ACCENT_TEXT)

	# Emergent Stats Summary Line
	var live_dna := _current_freeform_dna()
	var ev := IsleProceduralCookingScript.evaluate_dna(live_dna, db) if not live_dna.is_empty() else {}
	var rx := _free_stage_rect.position.x
	var rw := _free_stage_rect.size.x
	var stat_txt := _format_freeform_stat_line(ev, rw)
	M.draw_text(self, f, Vector2(rx, _free_stat_y), stat_txt, HORIZONTAL_ALIGNMENT_CENTER, rw, 12, M.COL_ACCENT_TEXT if bool(ev.get("ok", false)) else M.COL_SCREEN_DIM)

	M.draw_icon_keycap(self, _free_save_rect, "check" if _free_save_recipe else "diy_card", "存私房谱" if is_tiny else "记入私房食谱", "mint" if _free_save_recipe else "normal", _kstate.is_pressed("free_save"), _kstate.is_hovered("free_save"))
	var has_pot := not _free_pot.is_empty()
	M.draw_icon_keycap(self, _free_clear_rect, "", "清空", "normal" if has_pot else "locked", has_pot and _kstate.is_pressed("free_clear"), has_pot and _kstate.is_hovered("free_clear"))

	if _craft_anim_t >= 0.0:
		var frac := clampf(_craft_anim_t / 0.55, 0.0, 1.0)
		M.draw_segmented_meter(self, _craft_btn_rect, frac, 10)
	else:
		var can_go := _can_cook_freeform_now()
		var cta_lbl := "开火烹饪"
		if not at_workbench or station_mode != "stove":
			cta_lbl = "需在灶台"
		elif _free_pot.is_empty():
			cta_lbl = "请先投料"
		elif not can_go:
			var chk_f := diy.can_cook_freeform(_build_freeform_spec(), pockets, 1, {}, {}, _effective_home(), _effective_helper_pockets())
			var rsn_f := String(chk_f.get("reason", ""))
			cta_lbl = "口袋已满" if rsn_f == "pocket_full" else ("未解锁" if rsn_f == "cooking_locked" else "材料不足")
		M.draw_icon_keycap(self, _craft_btn_rect, "cooking_pot", cta_lbl, "coral" if can_go else "locked", can_go and _kstate.is_pressed("cta"), can_go and _kstate.is_hovered("cta"))

	if _kstate.is_hovered("free_whim") and _free_whim_rect.has_area():
		_fg_hover_rect = _free_whim_rect
		_fg_hover_text = "从现有食材随手搭配一锅"
	_request_fg_redraw()


func _draw_fg_overlay() -> void:
	if _fg_overlay == null or not is_open or not visible or not freeform_mode or db == null:
		return
	var f := M.get_body_font()
	if f == null:
		return

	var cur_glaze_i := posmod(_free_glaze_idx, IsleProceduralCookingScript.GLAZES.size())
	var hover_r := _fg_hover_rect
	var hover_t := _fg_hover_text

	if _free_stage_rect.has_area():
		# Crisp inner bevel + active drag drop-zone highlight on top of the 3D SubViewport
		var drop_hot := _drag_active
		var border_c := M.COL_ON_SIDE if drop_hot else M.COL_LO
		M._draw_round_box(_fg_overlay, _free_stage_rect, Color(0.0, 0.0, 0.0, 0.0), border_c, 2, 5)
		if drop_hot:
			var inner_glow := _free_stage_rect.grow(-2.0)
			M._draw_round_box(_fg_overlay, inner_glow, Color(0.54, 0.84, 0.62, 0.14), M.COL_ON, 1, 4)

		# 4 Tactile Ceramic Glaze Swatches nestled along the top-left stage margin
		for gi in range(mini(_free_glaze_rects.size(), IsleProceduralCookingScript.GLAZES.size())):
			var gr := _free_glaze_rects[gi]
			var gd := IsleProceduralCookingScript.GLAZES[gi]
			var vc := Color.html(String(gd.get("vessel_hex", "#FAF6EE")))
			var rc := Color.html(String(gd.get("rim_hex", "#E8C058")))
			var is_sel_g := (gi == cur_glaze_i)
			var gk := "glaze_%d" % gi
			if is_sel_g:
				M._draw_round_box(_fg_overlay, gr.grow(2.0), Color("#FFFDF6"), M.COL_HOT, 2, 3)
			M._draw_round_box(_fg_overlay, gr, vc, M.COL_LINE, 1, 2)
			_fg_overlay.draw_rect(Rect2(gr.position.x + 2.0, gr.position.y + 2.0, maxf(2.0, gr.size.x - 6.0), 2.0), vc.lightened(0.22), true)
			_fg_overlay.draw_rect(Rect2(gr.position.x + 2.0, gr.end.y - 4.0, maxf(2.0, gr.size.x - 4.0), 2.0), rc, true)
			if _kstate.is_hovered(gk):
				hover_r = gr
				hover_t = "器皿釉色 · %s" % String(gd.get("label", ""))

		# Top-right Emergent Chemistry Badge & Bottom-right Turntable Hint inside 3D Stage
		var live_dna := _current_freeform_dna()
		if _free_stage_rect.size.x >= 148.0 and _free_stage_rect.size.y >= 62.0:
			var badge_lbl := ""
			var badge_bg := Color(0.98, 0.96, 0.91, 0.88)
			var badge_bd := Color("#D3C8B2")
			var badge_fg := M.COL_SCREEN_DIM
			if drop_hot:
				badge_lbl = "松手投入锅中"
				badge_bg = Color(0.91, 0.97, 0.92, 0.94)
				badge_bd = M.COL_ON_SIDE
				badge_fg = M.COL_ACCENT_TEXT
			elif _craft_anim_t >= 0.0:
				badge_lbl = "灶火收汁中"
				badge_bg = Color(0.99, 0.94, 0.88, 0.94)
				badge_bd = M.COL_HOT
				badge_fg = M.COL_HOT_SIDE
			elif not live_dna.is_empty():
				var ev_b := IsleProceduralCookingScript.evaluate_dna(live_dna, db)
				badge_lbl = _emergent_stage_badge(ev_b)
				if bool(ev_b.get("shelf_stable", false)):
					badge_bg = Color(0.99, 0.95, 0.86, 0.92)
					badge_bd = Color("#DFB553")
					badge_fg = Color("#7A5420")
				else:
					badge_bg = Color(0.94, 0.98, 0.94, 0.90)
					badge_bd = Color("#9CCAA8")
					badge_fg = M.COL_ACCENT_TEXT
			else:
				badge_lbl = ""
			if not badge_lbl.is_empty():
				var bw := M.measure_text_px(badge_lbl, 12) + 12.0
				var br := Rect2(roundf(_free_stage_rect.end.x - bw - 6.0), _free_stage_rect.position.y + 6.0, bw, 18.0)
				if br.position.x > _free_stage_rect.position.x + 30.0:
					M._draw_round_box(_fg_overlay, br, badge_bg, badge_bd, 1, 4)
					M.draw_text(_fg_overlay, f, Vector2(br.position.x, M.text_baseline_y(br.position.y, br.size.y, 12)), badge_lbl, HORIZONTAL_ALIGNMENT_CENTER, br.size.x, 12, badge_fg)

	# Pot Splash / Aroma Puffs
	for pf_v in _pot_puffs:
		var pf := pf_v as Dictionary
		var pt := clampf(float(pf.get("t", 0.0)) / maxf(0.1, float(pf.get("dur", 0.3))), 0.0, 1.0)
		var pcol: Color = pf.get("col", Color("#FFF8EA")) as Color
		pcol.a = (1.0 - pt) * 0.92
		var psz: float = float(pf.get("sz", 4.0))
		var ppos: Vector2 = pf.get("pos", Vector2.ZERO) as Vector2
		_fg_overlay.draw_rect(Rect2(roundf(ppos.x - psz * 0.5), roundf(ppos.y - psz * 0.5), psz, psz), pcol, true)

	# Flying Parabolic Tossed Ingredients
	for ft_v in _flying_tosses:
		var ft := ft_v as Dictionary
		var raw_t: float = float(ft.get("t", 0.0))
		if raw_t < 0.0:
			continue
		var u: float = clampf(raw_t / maxf(0.08, float(ft.get("dur", 0.19))), 0.0, 1.0)
		var ease_u: float = 1.0 - pow(1.0 - u, 2.2)
		var fp0: Vector2 = ft.get("from", Vector2.ZERO) as Vector2
		var fp1: Vector2 = ft.get("to", Vector2.ZERO) as Vector2
		var arc_y: float = sin(u * PI) * 38.0
		var cur_p: Vector2 = fp0.lerp(fp1, ease_u) - Vector2(0.0, arc_y)
		var ic_sz: float = 22.0 if _tier == M.TIER_DESKTOP else 18.0
		var sh_p: Vector2 = fp0.lerp(fp1, ease_u) + Vector2(0.0, 4.0)
		_fg_overlay.draw_rect(Rect2(roundf(sh_p.x - ic_sz * 0.32), roundf(sh_p.y - 2.0), roundf(ic_sz * 0.64), 4.0), M.COL_FLOAT_SHADOW, true)
		var f_iid := String(ft.get("item_id", ""))
		var f_th: Texture2D = thumb_baker.get_thumb(f_iid) if (thumb_baker != null and thumb_baker.has_method("get_thumb")) else null
		var f_r := Rect2(roundf(cur_p.x - ic_sz * 0.5), roundf(cur_p.y - ic_sz * 0.5), ic_sz, ic_sz)
		if f_th != null:
			M.draw_pixel_thumb(_fg_overlay, f_th, f_r)

	# Live Floating Drag-to-Toss Ghost
	if _drag_active and not _drag_item_id.is_empty():
		var d_sz: float = 26.0 if _tier == M.TIER_DESKTOP else 22.0
		_fg_overlay.draw_rect(Rect2(roundf(_drag_pos.x - d_sz * 0.35 + 2.0), roundf(_drag_pos.y + d_sz * 0.38), roundf(d_sz * 0.7), 5.0), M.COL_FLOAT_SHADOW, true)
		var d_th_g: Texture2D = thumb_baker.get_thumb(_drag_item_id) if (thumb_baker != null and thumb_baker.has_method("get_thumb")) else null
		var d_r := Rect2(roundf(_drag_pos.x - d_sz * 0.5), roundf(_drag_pos.y - d_sz * 0.5 - 3.0), d_sz, d_sz)
		M._draw_round_box(_fg_overlay, d_r.grow(3.0), Color(0.99, 0.98, 0.94, 0.92), M.COL_ON_SIDE, 1, 4)
		if d_th_g != null:
			M.draw_pixel_thumb(_fg_overlay, d_th_g, d_r)

	if not _drag_active and not hover_t.is_empty() and hover_r.has_area():
		M.draw_key_hint(_fg_overlay, hover_r, hover_t)


static func _role_dot_color(role: String) -> Color:
	match role:
		"fish", "seafood":
			return Color("#4F9AC8")
		"fruit":
			return Color("#E66A5A")
		"mushroom":
			return Color("#D6923A")
		"starch", "sweetener":
			return Color("#DFB24C")
		"floral":
			return Color("#E27E9A")
		_:
			return Color("#62AA5C")


static func _emergent_stage_badge(ev: Dictionary) -> String:
	var fk := String(ev.get("form_kind", ""))
	if bool(ev.get("shelf_stable", false)):
		return "✦ 果酱耐储" if fk == "jam_jar" else "✦ 酥饼耐储"
	var aff := String(ev.get("resonance_affinity", ""))
	if aff == "rainy_cozy":
		return "✦ 雨夜暖胃"
	if aff == "breezy_pace":
		return "✦ 晴风轻快"
	return "✦ 家常浓香"


static func _format_freeform_stat_line(ev: Dictionary, max_px: float) -> String:
	var cands: Array[String] = []
	if bool(ev.get("ok", false)):
		var stam := int(ev.get("edible_stamina", 5))
		var port := int(ev.get("served_portions", 2))
		var price := int(ev.get("sell_price", 800))
		var tags_arr: Array = ev.get("flavor_tags_zh", []) as Array
		var t2 := "·".join(PackedStringArray(tags_arr.slice(0, 2)))
		var t1 := String(tags_arr[0]) if not tags_arr.is_empty() else ""
		if not t2.is_empty():
			cands.append("体力+%d · 摆桌%d人份 · %s · %d G" % [stam, port, t2, price])
			cands.append("体力+%d·摆桌%d人份·%s·%dG" % [stam, port, t2, price])
		if not t1.is_empty():
			cands.append("体力+%d · 摆桌%d人份 · %s · %d G" % [stam, port, t1, price])
			cands.append("体力+%d·摆桌%d人份·%s·%dG" % [stam, port, t1, price])
		cands.append("体力+%d · 摆桌%d人份 · %d G" % [stam, port, price])
		cands.append("体力+%d·摆桌%d人份·%dG" % [stam, port, price])
		cands.append("体力+%d · %d人份 · %d G" % [stam, port, price])
		cands.append("体力+%d·%d人份·%dG" % [stam, port, price])
	else:
		cands.append("可选 1～4 种食材入锅")
		cands.append("可选 1-4 种食材")
		cands.append("可选 1-4 种")
	for c in cands:
		if M.measure_text_px(c, 12) <= max_px:
			return c
	return M.fit_text_px(cands[cands.size() - 1], max_px, 12)
