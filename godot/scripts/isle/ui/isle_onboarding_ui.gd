extends Control
class_name IsleOnboardingUi
## Tactile Warm-Cream Millennium Homestead Onboarding Panel (`新建家园`):
##   - Option 2 Live Pier Stage (`use_live_3d_backdrop == true`): docks on the right half of the viewport
##     with an unobstructed left live zoomed 3D Harbor/Lake pier stage showcasing live clothed Hero / Hero+Partner
##     actors and a compact bottom-left `↺ 转身` 8-way yaw keycap pill.
##   - Step 0 (`你的信息`): Character Name, Birthday Steppers (月/日) & `角色自定义` Studio shortcut
##   - Step 1 (`同行搭档`): Partner Name, 7 3D Voxel Partner Presets (4+3 grid) & `搭档自定义`
##   - Step 2 (`选择半球`): Hemisphere & Real-Calendar Dynamic Season Preview (`ValleyWeatherModel.season_for_month`)
##   - Step 3 (`选择地形`): Biome (海岛/湖区), 3 terrain tuning params, 6 live 112x96 minimaps & `家园名称`
##   - Step 4 (`确认信息`): Clean warm-cream confirmation summary -> `开始新生活`!
## Verified across 1320x828 (660x414), 1280x720 (640x360), 800x500, 540x360, and 440x276.

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const MBtn = preload("res://scripts/isle/ui/isle_millennium_button.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleIslandGenScript = preload("res://scripts/isle/world/isle_island_gen.gd")
const Raster = preload("res://scripts/isle/ui/isle_map_raster.gd")
const Budget = preload("res://scripts/isle/world/isle_generation_budget.gd")
const IsleOnboardingScript = preload("res://scripts/isle/facilities/isle_onboarding.gd")
const FittingStage = preload("res://scripts/isle/ui/isle_voxel_fitting_stage.gd")
const Maker = preload("res://scripts/valley_character_maker.gd")
const McSkinImporter = preload("res://scripts/voxel_character/voxel_mc_skin_importer.gd")
const IsleClosetScript = preload("res://scripts/isle/player/isle_closet.gd")
const WeatherModel = preload("res://scripts/valley_weather_model.gd")

signal checkin_completed(player_name: String, preset_id: String, hemisphere: String, layout_idx: int)
signal island_named(chosen_name: String)
signal open_studio_requested()
signal open_partner_studio_requested()
signal checkin_opened()
signal checkin_closed()
signal naming_opened()
signal hemisphere_preview_changed(hemisphere: String)
signal region_preview_changed(is_lake: bool, layout_idx: int)
signal return_to_saves_requested()
signal free_wardrobe_toggled(enabled: bool)
signal step_changed(new_step: int)
signal preview_appearance_changed()
signal preview_yaw_changed(yaw_deg: float)

const CHECKIN_STEP_COUNT: int = 5
const LAST_CHECKIN_STEP: int = 4
const PREVIEW_YAW_STEPS: Array[float] = [0.0, 45.0, 90.0, 135.0, 180.0, -135.0, -90.0, -45.0]
const PREVIEW_YAW_LABELS: Array[String] = ["正面", "右前", "右侧", "右后", "背面", "左后", "左侧", "左前"]

const SEASON_META: Dictionary = {
	"spring": {"tag": "春季", "icon": "sakura"},
	"summer": {"tag": "夏季", "icon": "leaf"},
	"autumn": {"tag": "秋季", "icon": "maple"},
	"winter": {"tag": "冬季", "icon": "snowflake"},
}

var db: IsleContentDBScript
var world_seed: int = 20261217

var mode: String = "none" # "none" | "checkin" | "naming"
var step: int = 0
var chosen_name: String = "麦麦"
var chosen_preset: String = "clover"
var chosen_partner_preset: String = IsleOnboardingScript.DEFAULT_PARTNER_PRESET_ID
var chosen_partner_name: String = IsleOnboardingScript.DEFAULT_PARTNER_NAME
var chosen_hemisphere: String = "north"
var chosen_lake := false
const PARAM_KEYS := ["land_scale", "relief", "water_density"]
const OPTIONS := [["mini", "small", "medium", "large"], ["flat", "balanced", "alpine"], ["sparse", "balanced", "abundant"]]
const LABELS := [["陆地:迷你", "陆地:小", "陆地:中", "陆地:大"], ["山势:平缓", "山势:均衡", "山势:层峦"], ["水系:清浅", "水系:均衡", "水系:纵横"]]
const LABELS_MED := [["陆地:微", "陆地:小", "陆地:中", "陆地:大"], ["山势:平", "山势:均", "山势:峻"], ["水系:浅", "水系:均", "水系:丰"]]
const LABELS_TINY := [["陆:微", "陆:小", "陆:中", "陆:大"], ["山:平", "山:均", "山:峻"], ["水:浅", "水:均", "水:丰"]]
var gen_params := {"land_scale": "medium", "relief": "balanced", "water_density": "balanced"}
var _params: Array[MBtn] = []
var _region_btn: MBtn
var chosen_layout: int = 0
var chosen_island_name: String = ""
var _island_name_custom: bool = false
var _updating_island_name_edit: bool = false
var chosen_birth_month: int = 5
var chosen_birth_day: int = 1
var custom_player_preview_tex: Texture2D = null
var custom_player_recipe: Dictionary = {}
var custom_partner_preview_tex: Texture2D = null
var custom_partner_recipe: Dictionary = {}
var use_live_3d_backdrop: bool = false
var can_return_to_saves: bool = false:
	set(value):
		if can_return_to_saves == value:
			return
		can_return_to_saves = value
		_layout_dirty = true
		if visible and _back_btn != null:
			_sync_controls()
			queue_redraw()
var dev_free_wardrobe: bool = false
var feedback_text: String = ""
var feedback_is_error: bool = false
var preview_yaw_idx: int = 0

const CANDIDATE_SLICE_USEC := 3200
const CANDIDATE_SLICE_ACTIVE_USEC := 7500
const CANDIDATE_CACHE_SETS := 2
var _candidate_texs: Array[ImageTexture] = []
var _candidate_states: Dictionary = {}
var _candidate_jobs: Dictionary[int, Budget] = {}
var _minimap_cache_key := ""
var _candidate_cache: Dictionary = {}
var _region_preview_pending := false
var _maker: Maker = null
var _layout_dirty: bool = true
var _layout_vp_size: Vector2 = Vector2(-1.0, -1.0)
var _default_avatar_cache: Dictionary = {}
var _partner_preset_cache: Dictionary = {}
var _partner_presets: Array[Dictionary] = []
var _card_rect: Rect2 = Rect2()
var _lcd_rect: Rect2 = Rect2()
var _turn_btn_rect: Rect2 = Rect2()
var _item_rects: Array[Rect2] = []
var _bday_rects: Dictionary = {} # "m_minus", "m_plus", "d_minus", "d_plus"
var _studio_rect: Rect2 = Rect2()
var _reset_avatar_rect: Rect2 = Rect2()
var _step0_port_rect: Rect2 = Rect2()
var _partner_port_rect: Rect2 = Rect2()
var _partner_studio_rect: Rect2 = Rect2()
var _reset_partner_rect: Rect2 = Rect2()
var _dev_wardrobe_rect: Rect2 = Rect2()
var _feedback_rect: Rect2 = Rect2()
var _ui_tier: int = M.TIER_DESKTOP
var _is_compact: bool = false
var _anim_t: float = 0.0
var _kstate: M.KeycapState = M.KeycapState.new()

const STEP_SETTLE_DUR_S: float = 0.110
const STEP_SETTLE_TRAVEL_PX: float = 6.0
var _step_settle_elapsed: float = 0.110
var _step_settle_dir: float = 0.0
var _step_settle_px: int = 0
var _lcd_ctrl_base_x: Dictionary = {}

var _name_edit: LineEdit
var _partner_name_edit: LineEdit
var _island_name_edit: LineEdit
var _back_btn: MBtn
var _next_btn: MBtn
var _fitting_stage: FittingStage = null
var _stage_sync_sig: String = ""
var _stage_last_step: int = -1
var _pending_stage_reaction: String = ""


func _ready() -> void:
	_ensure_controls()
	if get_window() != null:
		get_window().files_dropped.connect(_on_window_files_dropped)


func _ensure_controls() -> void:
	if _name_edit != null:
		return
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	theme = ValleyPocketUiTheme.get_root_theme()
	set_process(false)

	_fitting_stage = FittingStage.new(Color("#EDE5D5"))
	_fitting_stage.show_bezel = false
	_fitting_stage.visible = false
	add_child(_fitting_stage)

	_name_edit = LineEdit.new()
	_name_edit.max_length = 10
	_name_edit.add_theme_font_override("font", ValleyPocketUiTheme.get_pixel_font())
	_name_edit.add_theme_font_size_override("font_size", 12)
	_name_edit.add_theme_color_override("font_color", M.COL_SCREEN_INK)
	_name_edit.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_name_edit.add_theme_stylebox_override("normal", M.make_pixel_input_style(false, M.COL_SCREEN, 10, 4))
	_name_edit.add_theme_stylebox_override("focus", M.make_pixel_input_style(true, M.COL_SCREEN, 10, 4))
	M.apply_read_only_input_style(_name_edit, 10, 4)
	_name_edit.text_changed.connect(func(t: String) -> void:
		chosen_name = t
	)
	add_child(_name_edit)
	_name_edit.placeholder_text = "称呼"

	_partner_name_edit = LineEdit.new()
	_partner_name_edit.max_length = 12
	_partner_name_edit.add_theme_font_override("font", ValleyPocketUiTheme.get_pixel_font())
	_partner_name_edit.add_theme_font_size_override("font_size", 12)
	_partner_name_edit.add_theme_color_override("font_color", M.COL_SCREEN_INK)
	_partner_name_edit.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_partner_name_edit.add_theme_stylebox_override("normal", M.make_pixel_input_style(false, M.COL_SCREEN, 10, 4))
	_partner_name_edit.add_theme_stylebox_override("focus", M.make_pixel_input_style(true, M.COL_SCREEN, 10, 4))
	M.apply_read_only_input_style(_partner_name_edit, 10, 4)
	_partner_name_edit.text_changed.connect(func(t: String) -> void:
		chosen_partner_name = t
	)
	_partner_name_edit.visible = false
	add_child(_partner_name_edit)
	_partner_name_edit.placeholder_text = IsleOnboardingScript.DEFAULT_PARTNER_NAME

	_island_name_edit = LineEdit.new()
	_island_name_edit.max_length = 12
	_island_name_edit.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_island_name_edit.add_theme_font_override("font", ValleyPocketUiTheme.get_pixel_font())
	_island_name_edit.add_theme_font_size_override("font_size", 12)
	_island_name_edit.add_theme_color_override("font_color", M.COL_SCREEN_INK)
	_island_name_edit.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_island_name_edit.add_theme_stylebox_override("normal", M.make_pixel_input_style(false, M.COL_SCREEN, 12, 4))
	_island_name_edit.add_theme_stylebox_override("focus", M.make_pixel_input_style(true, M.COL_SCREEN, 12, 4))
	M.apply_read_only_input_style(_island_name_edit, 12, 4)
	_island_name_edit.text_changed.connect(func(t: String) -> void:
		if _updating_island_name_edit:
			return
		chosen_island_name = t
		_island_name_custom = not t.strip_edges().is_empty()
		queue_redraw()
	)
	_island_name_edit.visible = false
	add_child(_island_name_edit)
	_island_name_edit.placeholder_text = "家园名称"

	_region_btn = MBtn.new("map", "切换海岛或湖区地貌", "mint", Vector2(118, 30), false, "切至湖区")
	_region_btn.pressed.connect(func() -> void:
		chosen_lake = not chosen_lake
		_sync_region_button_label()
		_sync_island_name_edit()
		_request_region_preview()
		ValleyPocketUiTheme.play_sfx("tab", self)
		queue_redraw()
	)
	add_child(_region_btn)
	for i in range(3):
		var btn := MBtn.new("", "切换" + String(LABELS[i][0]).left(2), "normal", Vector2(90, 24), false, "")
		btn.pressed.connect(_cycle_param.bind(i))
		_params.append(btn)
		add_child(btn)

	_back_btn = MBtn.new("chevron_left", "上一步", "normal", Vector2(92, 30), false, "上一步")
	_back_btn.pressed.connect(_on_back)
	add_child(_back_btn)

	_next_btn = MBtn.new("chevron_right", "下一步", "coral", Vector2(106, 30), false, "下一步")
	_next_btn.pressed.connect(_on_next)
	add_child(_next_btn)

	resized.connect(func() -> void:
		_layout_dirty = true
		if visible:
			_sync_controls()
			queue_redraw()
	)
	visibility_changed.connect(func() -> void:
		if not visible:
			_hide_fitting_stage()
		elif mode == "checkin":
			_sync_controls()
		_sync_process_state()
	)


func _is_step_settling() -> bool:
	return _step_settle_elapsed < STEP_SETTLE_DUR_S


func _begin_step_settle(dir: float) -> void:
	if DisplayServer.get_name() == "headless" or IsleMotionScript.is_reduced_motion():
		_step_settle_elapsed = STEP_SETTLE_DUR_S
		_step_settle_dir = 0.0
		_step_settle_px = 0
		return
	_step_settle_elapsed = 0.0
	_step_settle_dir = dir
	_step_settle_px = int(roundf(dir * STEP_SETTLE_TRAVEL_PX))


func _record_and_apply_lcd_settle_controls() -> void:
	_lcd_ctrl_base_x.clear()
	var ctrls: Array = [_name_edit, _partner_name_edit, _island_name_edit, _region_btn, _fitting_stage]
	for p in _params:
		ctrls.append(p)
	for cv in ctrls:
		if cv is Control and is_instance_valid(cv):
			var c := cv as Control
			_lcd_ctrl_base_x[c.get_instance_id()] = c.position.x
			if _step_settle_px != 0:
				c.position.x = roundf(c.position.x + float(_step_settle_px))


func _apply_lcd_settle_controls() -> void:
	var ctrls: Array = [_name_edit, _partner_name_edit, _island_name_edit, _region_btn, _fitting_stage]
	for p in _params:
		ctrls.append(p)
	for cv in ctrls:
		if cv is Control and is_instance_valid(cv):
			var c := cv as Control
			var cid := c.get_instance_id()
			if _lcd_ctrl_base_x.has(cid):
				c.position.x = roundf(float(_lcd_ctrl_base_x[cid]) + float(_step_settle_px))


func _sync_process_state() -> void:
	var animate := not use_live_3d_backdrop and DisplayServer.get_name() != "headless"
	set_process(visible and mode == "checkin" and (animate or _has_candidate_work() or _is_step_settling()))


func _get_maker() -> Maker:
	if _maker == null:
		_maker = Maker.new()
	return _maker


func _cycle_param(i: int) -> void:
	var options: Array = OPTIONS[i]
	var key: String = PARAM_KEYS[i]
	gen_params[key] = options[(options.find(gen_params[key]) + 1) % options.size()]
	_sync_region_button_label()
	_request_region_preview()
	queue_redraw()


func _sync_region_button_label() -> void:
	if _region_btn == null:
		return
	for i in range(_params.size()):
		_params[i].visible = _region_btn.visible
		var opt_i := maxi(0, OPTIONS[i].find(gen_params[PARAM_KEYS[i]]))
		var pw := _params[i].size.x
		if pw < 54.0:
			_params[i].display_label = String(LABELS_TINY[i][opt_i])
		elif pw < 76.0:
			_params[i].display_label = String(LABELS_MED[i][opt_i])
		else:
			_params[i].display_label = String(LABELS[i][opt_i])
		_params[i].queue_redraw()
	var rw := _region_btn.size.x
	if rw < 68.0:
		_region_btn.icon_name = ""
		_region_btn.display_label = "湖区" if chosen_lake else "海岛"
	elif rw < 90.0:
		_region_btn.icon_name = ""
		_region_btn.display_label = "地貌:湖区" if chosen_lake else "地貌:海岛"
	else:
		_region_btn.icon_name = "sun" if chosen_lake else "water"
		_region_btn.display_label = "地貌:湖区" if chosen_lake else "地貌:海岛"
	_region_btn.queue_redraw()


func set_free_wardrobe_enabled(enabled: bool) -> void:
	if dev_free_wardrobe == enabled:
		return
	dev_free_wardrobe = enabled
	if visible:
		queue_redraw()


func setup(p_db: IsleContentDBScript, p_seed: int) -> void:
	db = p_db
	if world_seed != p_seed:
		_release_candidates()
		world_seed = p_seed
		if mode == "checkin" and step >= 1:
			_ensure_candidate_minimaps()
	_sync_island_name_edit()


func default_island_name_for(is_lake: bool, layout_idx: int) -> String:
	var idx := clampi(layout_idx, 0, 5)
	if is_lake:
		if idx < IsleIslandGenScript.LAKE_NAMES.size():
			return String(IsleIslandGenScript.LAKE_NAMES[idx])
		return "翠杉湖"
	if idx >= 4:
		return IsleIslandGenScript.LAYOUT_NAMES[idx].left(4)
	var layouts := db.get_island_layouts() if db != null else []
	if idx < layouts.size():
		var lnm: String = String((layouts[idx] as Dictionary).get("name", "")).strip_edges()
		if not lnm.is_empty():
			return lnm
	return "MaiValley"


func get_chosen_island_name(lake_override: Variant = null, layout_override: int = -1) -> String:
	var use_lake: bool = bool(lake_override) if lake_override != null else chosen_lake
	var use_layout: int = clampi(layout_override if layout_override >= 0 else chosen_layout, 0, 5)
	var raw := chosen_island_name.strip_edges()
	if not raw.is_empty():
		return raw.left(12)
	return default_island_name_for(use_lake, use_layout)


func _sync_island_name_edit() -> void:
	if _island_name_edit == null:
		return
	var def_nm := default_island_name_for(chosen_lake, chosen_layout)
	_island_name_edit.placeholder_text = def_nm
	if _island_name_custom:
		return
	_updating_island_name_edit = true
	_island_name_edit.text = def_nm
	_island_name_edit.caret_column = 0
	_updating_island_name_edit = false


func _candidate_key() -> String:
	# Hemisphere and name only affect metadata. Layout indexes the six records in a set.
	return "%d|%s|%s|%s|%s" % [world_seed, chosen_lake, gen_params.land_scale, gen_params.relief, gen_params.water_density]


func _cancel_candidate_jobs() -> void:
	for budget: Budget in _candidate_jobs.values():
		budget.cancel()
	_candidate_jobs.clear()


func _release_candidates() -> void:
	_cancel_candidate_jobs()
	_candidate_cache.clear()
	_candidate_states = {}
	_candidate_texs = []
	_minimap_cache_key = ""
	_region_preview_pending = false


func _exit_tree() -> void:
	_release_candidates()


func _ensure_candidate_minimaps() -> void:
	var key := _candidate_key()
	if key != _minimap_cache_key:
		_cancel_candidate_jobs()
		if not _candidate_cache.has(key):
			if _candidate_cache.size() >= CANDIDATE_CACHE_SETS:
				_candidate_cache.erase(_candidate_cache.keys()[0])
			var textures: Array[ImageTexture] = []
			textures.resize(6)
			_candidate_cache[key] = {"textures": textures, "states": {}}
		_candidate_texs = _candidate_cache[key].textures
		_candidate_states = _candidate_cache[key].states
		_minimap_cache_key = key
	_sync_process_state()


func _request_region_preview() -> void:
	_region_preview_pending = true
	_ensure_candidate_minimaps()


func _has_candidate_work() -> bool:
	if step < 1 or _minimap_cache_key.is_empty():
		return false
	if _region_preview_pending and step >= 3:
		return true
	return not _candidate_states.has(chosen_layout) if step == LAST_CHECKIN_STEP else _candidate_states.size() < 6


func _step_candidates() -> void:
	# Keep a partially generated card suspended while a newly selected one takes priority.
	# Apply the live vista on a separate frame, outside both input and the generation slice.
	var idx := chosen_layout
	if _candidate_states.has(idx):
		if _region_preview_pending and step >= 3:
			_region_preview_pending = false
			region_preview_changed.emit(chosen_lake, idx)
			return
		idx = _candidate_texs.find(null)
	var slice_usec := CANDIDATE_SLICE_ACTIVE_USEC if step == 3 else CANDIDATE_SLICE_USEC
	if _candidate_jobs.has(idx):
		_candidate_jobs[idx].advance(slice_usec)
	else:
		var budget := Budget.new()
		_candidate_jobs[idx] = budget
		budget.advance(slice_usec)
		_generate_candidate(idx, budget)


func _generate_candidate(idx: int, budget: Budget) -> void:
	var tm := IsleTileMapScript.new()
	await IsleIslandGenScript.generate_into(tm, world_seed, idx, chosen_hemisphere, "MaiValley", chosen_lake, gen_params, budget)
	if not await budget.checkpoint():
		return
	var texture := await Raster.render_candidate(tm, budget)
	if not await budget.checkpoint():
		return
	_candidate_states[idx] = tm.export_state()
	_candidate_texs[idx] = texture
	_candidate_jobs.erase(idx)
	if step == 3:
		queue_redraw()
	elif step == LAST_CHECKIN_STEP and idx == chosen_layout:
		_sync_departure_button()


func is_current_candidate(tm: IsleTileMapScript, seed_value: int) -> bool:
	if _region_preview_pending or seed_value != world_seed or not _candidate_states.has(chosen_layout):
		return false
	return tm.landmarks.gen_params == _candidate_states[chosen_layout].landmarks.gen_params


func apply_candidate(tm: IsleTileMapScript, seed_value: int, lake: bool, layout: int, hemisphere: String, island_name: String) -> bool:
	if seed_value != world_seed or lake != chosen_lake or _minimap_cache_key != _candidate_key() or not _candidate_states.has(layout):
		return false
	# import_state deep-copies the mutable data and rebuilds spatial indices on the live map.
	tm.import_state(_candidate_states[layout])
	tm.hemisphere = hemisphere
	tm.island_name = island_name
	return true


func _sync_departure_button() -> void:
	var waiting := mode == "checkin" and step == LAST_CHECKIN_STEP and not _candidate_states.has(chosen_layout)
	_next_btn.disabled = waiting
	if mode == "naming":
		_next_btn.display_label = "定下名称"
	elif step == LAST_CHECKIN_STEP:
		if waiting:
			_next_btn.display_label = "准备中"
		else:
			_next_btn.display_label = "开始新生活" if _next_btn.size.x >= 96.0 else "开始"
	else:
		_next_btn.display_label = "下一步"
	_next_btn.queue_redraw()


func _get_starter_avatar_tex(preset_id: String) -> Texture2D:
	if custom_player_preview_tex != null:
		return custom_player_preview_tex
	var key := preset_id if not preset_id.is_empty() else "clover"
	if _default_avatar_cache.has(key):
		return _default_avatar_cache[key] as Texture2D
	var rec: Dictionary = IsleOnboardingScript.get_preset_base_recipe(key)
	var im: Image = _get_maker().render(rec, 0)
	if im != null and not im.is_empty():
		var tex := ImageTexture.create_from_image(im)
		_default_avatar_cache[key] = tex
		return tex
	return ValleyPocketUiTheme.get_character_face_icon(ValleyCharacterRegistry.get_shared(null), key)


func _get_partner_presets() -> Array[Dictionary]:
	if _partner_presets.is_empty():
		_partner_presets = IsleOnboardingScript.get_partner_presets()
	return _partner_presets


func _get_partner_preset_tex(preset_id: String) -> Texture2D:
	var key := IsleOnboardingScript.normalize_partner_preset_id(preset_id)
	if _partner_preset_cache.has(key):
		return _partner_preset_cache[key] as Texture2D
	var rec: Dictionary = IsleOnboardingScript.get_partner_preset_recipe(key)
	var im: Image = _get_maker().render(rec, 0)
	if im != null and not im.is_empty():
		var tex := ImageTexture.create_from_image(im)
		_partner_preset_cache[key] = tex
		return tex
	return null


func _get_active_partner_tex() -> Texture2D:
	if custom_partner_preview_tex != null:
		return custom_partner_preview_tex
	return _get_partner_preset_tex(chosen_partner_preset)


func get_chosen_player_recipe() -> Dictionary:
	if not custom_player_recipe.is_empty():
		var clean_r := Maker.read_recipe(custom_player_recipe)
		if not clean_r.is_empty():
			return clean_r
	return IsleOnboardingScript.get_preset_base_recipe(chosen_preset)


func get_chosen_partner_recipe() -> Dictionary:
	if not custom_partner_recipe.is_empty():
		var clean_r := Maker.read_recipe(custom_partner_recipe)
		if not clean_r.is_empty():
			return clean_r
	return IsleOnboardingScript.get_partner_preset_recipe(chosen_partner_preset)


func select_partner_preset(preset_id: String) -> void:
	chosen_partner_preset = IsleOnboardingScript.normalize_partner_preset_id(preset_id)
	custom_partner_preview_tex = null
	custom_partner_recipe = {}
	_pending_stage_reaction = "outfit"
	preview_appearance_changed.emit()
	if visible:
		_sync_controls()
		queue_redraw()


func set_custom_player_preview(tex: Texture2D, recipe: Dictionary = {}) -> void:
	custom_player_preview_tex = tex
	if not recipe.is_empty():
		custom_player_recipe = recipe.duplicate(true)
	_pending_stage_reaction = "outfit"
	preview_appearance_changed.emit()
	if visible:
		_sync_controls()
		queue_redraw()


func set_custom_partner_preview(tex: Texture2D, recipe: Dictionary = {}, partner_name: String = "") -> void:
	custom_partner_preview_tex = tex
	if not recipe.is_empty():
		custom_partner_recipe = recipe.duplicate(true)
	var clean_nm := partner_name.strip_edges()
	if not clean_nm.is_empty():
		chosen_partner_name = clean_nm.left(12)
		if _partner_name_edit != null:
			_partner_name_edit.text = chosen_partner_name
	_pending_stage_reaction = "outfit"
	preview_appearance_changed.emit()
	if visible:
		_sync_controls()
		queue_redraw()


func _is_covered_by_overlay_modal() -> bool:
	var par := get_parent()
	if par == null:
		return false
	var my_idx := get_index()
	for i in range(my_idx + 1, par.get_child_count()):
		var sib := par.get_child(i) as Control
		if sib != null and sib.visible and sib.mouse_filter == Control.MOUSE_FILTER_STOP:
			return true
	return false


func import_mc_skin_for_checkin_step(raw: Image, for_partner: bool = false) -> bool:
	if not McSkinImporter.is_minecraft_skin(raw):
		return false
	var book := Maker.VoxelBridge.PaintBook.new()
	var mc_res := McSkinImporter.apply_mc_skin_to_book_and_styles(book, raw, true)
	if not bool(mc_res.get("ok", false)):
		return false
	var rec := Maker.VoxelBridge.recipe_from_book(book)
	McSkinImporter.inject_mc_ugc_into_recipe_styles(rec, mc_res.get("ugc_by_slot", {}) as Dictionary)
	var clean_rec := Maker.read_recipe(rec)
	if clean_rec.is_empty():
		return false
	if not for_partner and not dev_free_wardrobe:
		if not IsleClosetScript.permits_studio_outfit(clean_rec, IsleClosetScript.starter_access()):
			return false
	var port_im := Maker.VoxelBaker.render_recipe_pose(clean_rec, 0)
	var tex := ImageTexture.create_from_image(port_im)
	if for_partner:
		set_custom_partner_preview(tex, clean_rec)
	else:
		set_custom_player_preview(tex, clean_rec)
	ValleyPocketUiTheme.play_sfx("confirm", self)
	return true


func _on_window_files_dropped(paths: PackedStringArray) -> void:
	if not visible or mode != "checkin" or step not in [0, 1] or _is_covered_by_overlay_modal():
		return
	for p in paths:
		var f := FileAccess.open(p, FileAccess.READ)
		if f == null or f.get_length() > McSkinImporter.MAX_SKIN_FILE_BYTES:
			continue
		var decoded := McSkinImporter.decode_png_buffer_safe(f.get_buffer(f.get_length()))
		if decoded != null and import_mc_skin_for_checkin_step(decoded, step == 1):
			return


func cycle_preview_yaw(dir: int = 1) -> float:
	preview_yaw_idx = posmod(preview_yaw_idx + dir, PREVIEW_YAW_STEPS.size())
	var deg: float = PREVIEW_YAW_STEPS[preview_yaw_idx]
	preview_yaw_changed.emit(deg)
	if visible:
		queue_redraw()
	return deg


func get_preview_yaw_deg() -> float:
	return PREVIEW_YAW_STEPS[clampi(preview_yaw_idx, 0, PREVIEW_YAW_STEPS.size() - 1)]


func _hide_fitting_stage() -> void:
	if _fitting_stage != null:
		_fitting_stage.visible = false
	_stage_sync_sig = ""
	_stage_last_step = -1
	_pending_stage_reaction = ""


func _use_live_fitting_stage() -> bool:
	return DisplayServer.get_name() != "headless" and _fitting_stage != null and _fitting_stage.visible


func _sync_fitting_stage() -> void:
	if _fitting_stage == null:
		return
	if use_live_3d_backdrop and mode == "checkin":
		_hide_fitting_stage()
		return
	var target_rect := Rect2()
	if visible and mode == "checkin":
		if step == 0 or step == 4:
			target_rect = _step0_port_rect
		elif step == 1:
			target_rect = _partner_port_rect
	if not target_rect.has_area():
		_hide_fitting_stage()
		return
	var stage_rect := target_rect.grow(-2.0)
	var stage_pos := Vector2(roundf(stage_rect.position.x), roundf(stage_rect.position.y))
	var stage_sz := Vector2(maxf(24.0, roundf(stage_rect.size.x)), maxf(24.0, roundf(stage_rect.size.y)))
	if _fitting_stage.position != stage_pos:
		_fitting_stage.position = stage_pos
	if _fitting_stage.size != stage_sz:
		_fitting_stage.size = stage_sz
	var was_visible := _fitting_stage.visible
	var step_changed := (_stage_last_step != step) or (not was_visible)
	if step_changed:
		_fitting_stage.zoom_in = false
		_fitting_stage.set_focus_slot("outfit", false)
		_fitting_stage.set_yaw_immediate(6.0 if step == 4 else 14.0)
		_stage_last_step = step
	var react := _pending_stage_reaction
	_pending_stage_reaction = ""
	var applied_before_show := false
	if step == 0:
		var hero_rec := get_chosen_player_recipe()
		var sig := "s0:%d" % JSON.stringify(hero_rec).hash()
		if sig != _stage_sync_sig or _fitting_stage.is_duo_mode() or not was_visible:
			_stage_sync_sig = sig
			_fitting_stage.apply_preview_recipe(hero_rec, react)
			applied_before_show = not was_visible
		elif not react.is_empty():
			_fitting_stage.trigger_reaction(react)
	elif step == 1:
		var partner_rec := get_chosen_partner_recipe()
		var sig1 := "s1:%d" % JSON.stringify(partner_rec).hash()
		if sig1 != _stage_sync_sig or _fitting_stage.is_duo_mode() or not was_visible:
			_stage_sync_sig = sig1
			_fitting_stage.apply_preview_recipe(partner_rec, react)
			applied_before_show = not was_visible
		elif not react.is_empty():
			_fitting_stage.trigger_reaction(react)
	elif step == 4:
		var hero_rec4 := get_chosen_player_recipe()
		var partner_rec4 := get_chosen_partner_recipe()
		var sig4 := "s4:%d:%d" % [JSON.stringify(hero_rec4).hash(), JSON.stringify(partner_rec4).hash()]
		if sig4 != _stage_sync_sig or not _fitting_stage.is_duo_mode() or not was_visible:
			_stage_sync_sig = sig4
			_fitting_stage.apply_duo_recipes(hero_rec4, partner_rec4, react)
			applied_before_show = not was_visible
		elif not react.is_empty():
			_fitting_stage.trigger_reaction(react)
	if not was_visible:
		_fitting_stage.visible = true
		if applied_before_show and not react.is_empty():
			_fitting_stage.trigger_reaction(react)


func set_feedback(msg: String, is_err: bool = false) -> void:
	feedback_text = msg.strip_edges()
	feedback_is_error = is_err
	_layout_dirty = true
	_sync_controls()
	queue_redraw()


func open_checkin() -> void:
	_release_candidates()
	_ensure_controls()
	feedback_text = ""
	feedback_is_error = false
	preview_yaw_idx = 0
	mode = "checkin"
	step = 0
	chosen_name = "麦麦"
	chosen_preset = "clover"
	chosen_partner_preset = IsleOnboardingScript.DEFAULT_PARTNER_PRESET_ID
	chosen_partner_name = IsleOnboardingScript.DEFAULT_PARTNER_NAME
	custom_player_preview_tex = null
	custom_player_recipe = {}
	custom_partner_preview_tex = null
	custom_partner_recipe = {}
	chosen_hemisphere = "north"
	chosen_lake = false
	gen_params = {"land_scale": "medium", "relief": "balanced", "water_density": "balanced"}
	chosen_layout = 0
	chosen_island_name = ""
	_island_name_custom = false
	var dt := Time.get_datetime_dict_from_system()
	chosen_birth_month = clampi(int(dt.get("month", 5)), 1, 12)
	chosen_birth_day = clampi(int(dt.get("day", 1)), 1, _days_in_month(chosen_birth_month))
	_kstate.reset(self)
	if _name_edit != null:
		_name_edit.placeholder_text = "称呼"
		_name_edit.text = chosen_name
	if _partner_name_edit != null:
		_partner_name_edit.placeholder_text = IsleOnboardingScript.DEFAULT_PARTNER_NAME
		_partner_name_edit.text = chosen_partner_name
	_sync_island_name_edit()
	_stage_sync_sig = ""
	_stage_last_step = -1
	_pending_stage_reaction = ""
	_step_settle_elapsed = STEP_SETTLE_DUR_S
	_step_settle_dir = 0.0
	_step_settle_px = 0
	visible = true
	_layout_dirty = true
	_sync_controls()
	IsleMotionScript.animate_modal_open(self)
	_sync_process_state()
	checkin_opened.emit()
	step_changed.emit(step)
	preview_yaw_changed.emit(get_preview_yaw_deg())
	hemisphere_preview_changed.emit(chosen_hemisphere)
	queue_redraw()


func open_naming(default_island: String = "MaiValley") -> void:
	_release_candidates()
	_ensure_controls()
	mode = "naming"
	chosen_name = default_island
	_kstate.reset(self)
	if _name_edit != null:
		_name_edit.placeholder_text = "家园名称"
		_name_edit.text = default_island
	visible = true
	_layout_dirty = true
	_sync_controls()
	_sync_process_state()
	naming_opened.emit()
	queue_redraw()


func close_ui() -> void:
	IsleMotionScript.cancel_motion(self, true, false)
	_release_candidates()
	custom_player_preview_tex = null
	custom_partner_preview_tex = null
	var was_checkin := (mode == "checkin")
	mode = "none"
	feedback_text = ""
	feedback_is_error = false
	_step_settle_elapsed = STEP_SETTLE_DUR_S
	_step_settle_dir = 0.0
	_step_settle_px = 0
	visible = false
	_hide_fitting_stage()
	set_process(false)
	_kstate.reset(self)
	if was_checkin:
		checkin_closed.emit()


static func _days_in_month(m: int) -> int:
	if m == 2:
		return 29
	if m in [4, 6, 9, 11]:
		return 30
	return 31


static func _current_real_month() -> int:
	var dt: Dictionary = Time.get_datetime_dict_from_system()
	return clampi(int(dt.get("month", 6)), 1, 12)


static func _season_info_for(month: int, hemi: String) -> Dictionary:
	var sid: String = WeatherModel.season_for_month(month, hemi)
	var meta: Dictionary = SEASON_META.get(sid, SEASON_META["summer"]) as Dictionary
	return {
		"id": sid,
		"tag": String(meta.get("tag", "夏季")),
		"icon": String(meta.get("icon", "leaf")),
	}


func _on_back() -> void:
	if mode == "checkin":
		if step > 0:
			step -= 1
			feedback_text = ""
			feedback_is_error = false
			_begin_step_settle(-1.0)
			_kstate.reset(self)
			ValleyPocketUiTheme.play_sfx("tab", self)
			_layout_dirty = true
			_sync_controls()
			_sync_process_state()
			step_changed.emit(step)
			queue_redraw()
		elif can_return_to_saves:
			ValleyPocketUiTheme.play_sfx("cancel", self)
			return_to_saves_requested.emit()


func _on_next() -> void:
	if mode == "naming":
		var clean := _name_edit.text.strip_edges()
		if clean.is_empty():
			clean = "MaiValley"
		ValleyPocketUiTheme.play_sfx("success", self)
		island_named.emit(clean)
		return
	if mode == "checkin":
		if step < LAST_CHECKIN_STEP:
			if step == 0:
				var cn := _name_edit.text.strip_edges()
				chosen_name = cn if not cn.is_empty() else "麦麦"
			elif step == 1:
				var pnm := _partner_name_edit.text.strip_edges() if _partner_name_edit != null else chosen_partner_name.strip_edges()
				chosen_partner_name = pnm if not pnm.is_empty() else IsleOnboardingScript.DEFAULT_PARTNER_NAME
				if _partner_name_edit != null:
					_partner_name_edit.text = chosen_partner_name
			elif step == 3 and _island_name_edit != null:
				var inm := _island_name_edit.text.strip_edges()
				if _island_name_custom and not inm.is_empty():
					chosen_island_name = inm.left(12)
					_updating_island_name_edit = true
					_island_name_edit.text = chosen_island_name
					_updating_island_name_edit = false
				elif inm.is_empty():
					chosen_island_name = ""
					_island_name_custom = false
					_sync_island_name_edit()
			step += 1
			feedback_text = ""
			feedback_is_error = false
			_begin_step_settle(1.0)
			_kstate.reset(self)
			if step == 3:
				_sync_island_name_edit()
			_ensure_candidate_minimaps()
			ValleyPocketUiTheme.play_sfx("confirm", self)
			_layout_dirty = true
			_sync_controls()
			_sync_process_state()
			step_changed.emit(step)
			queue_redraw()
		elif not _next_btn.disabled:
			ValleyPocketUiTheme.play_sfx("success", self)
			checkin_completed.emit(chosen_name, chosen_preset, chosen_hemisphere, chosen_layout)


static func _rects_overlap(a: Rect2, b: Rect2) -> bool:
	if a.size.x <= 0.5 or a.size.y <= 0.5 or b.size.x <= 0.5 or b.size.y <= 0.5:
		return false
	return a.grow(-0.5).intersects(b.grow(-0.5))


func get_layout_audit() -> Dictionary:
	var saved_px := _step_settle_px
	_step_settle_px = 0
	_sync_controls()
	var vp := Rect2(Vector2.ZERO, size)
	var rects: Array[Rect2] = [_card_rect, Rect2(_next_btn.position, _next_btn.size)]
	var interactive: Array[Rect2] = [Rect2(_next_btn.position, _next_btn.size)]
	if _region_btn.visible:
		var region_rect := Rect2(_region_btn.position, _region_btn.size)
		rects.append(region_rect)
		interactive.append(region_rect)
		for key in _params:
			var rect := Rect2(key.position, key.size)
			rects.append(rect)
			interactive.append(rect)
	if _back_btn.visible:
		var br := Rect2(_back_btn.position, _back_btn.size)
		rects.append(br)
		interactive.append(br)
	if _name_edit.visible:
		var nr := Rect2(_name_edit.position, _name_edit.size)
		rects.append(nr)
		interactive.append(nr)
	if _partner_name_edit != null and _partner_name_edit.visible:
		var pnr := Rect2(_partner_name_edit.position, _partner_name_edit.size)
		rects.append(pnr)
		interactive.append(pnr)
	if _island_name_edit != null and _island_name_edit.visible:
		var inr := Rect2(_island_name_edit.position, _island_name_edit.size)
		rects.append(inr)
		interactive.append(inr)
	if _fitting_stage != null and _fitting_stage.visible:
		var fsr := Rect2(_fitting_stage.position, _fitting_stage.size)
		rects.append(fsr)
		interactive.append(fsr)
	if _studio_rect.size.x > 0.0:
		rects.append(_studio_rect)
		interactive.append(_studio_rect)
	if _reset_avatar_rect.size.x > 0.0:
		rects.append(_reset_avatar_rect)
		interactive.append(_reset_avatar_rect)
	if _partner_studio_rect.size.x > 0.0:
		rects.append(_partner_studio_rect)
		interactive.append(_partner_studio_rect)
	if _reset_partner_rect.size.x > 0.0:
		rects.append(_reset_partner_rect)
		interactive.append(_reset_partner_rect)
	if _dev_wardrobe_rect.size.x > 0.0:
		rects.append(_dev_wardrobe_rect)
		interactive.append(_dev_wardrobe_rect)
	if _turn_btn_rect.size.x > 0.0:
		rects.append(_turn_btn_rect)
		interactive.append(_turn_btn_rect)
	if _feedback_rect.size.x > 0.0:
		rects.append(_feedback_rect)
		interactive.append(_feedback_rect)
	for bk in _bday_rects.keys():
		var bkr := _bday_rects[bk] as Rect2
		rects.append(bkr)
		interactive.append(bkr)
	for ir in _item_rects:
		rects.append(ir)
		interactive.append(ir)
	var overflow := 0
	for r in rects:
		if r.size.x <= 0.0 or r.size.y <= 0.0:
			continue
		if r.position.x < -0.5 or r.position.y < -0.5 or r.end.x > vp.end.x + 0.5 or r.end.y > vp.end.y + 0.5:
			overflow += 1
	var internal_overlaps := 0
	if _turn_btn_rect.has_area() and _rects_overlap(_turn_btn_rect, _card_rect):
		internal_overlaps += 1
	for i in range(interactive.size()):
		for j in range(i + 1, interactive.size()):
			if _rects_overlap(interactive[i], interactive[j]):
				internal_overlaps += 1
	var out_audit := {
		"compact": _is_compact,
		"mode": mode,
		"step": step,
		"overflow": overflow,
		"internal_overlaps": internal_overlaps,
		"card_rect": _card_rect,
		"lcd_rect": _lcd_rect,
		"turn_btn_rect": _turn_btn_rect,
		"feedback_rect": _feedback_rect,
	}
	if saved_px != 0:
		_step_settle_px = saved_px
		_apply_lcd_settle_controls()
	return out_audit


func _sync_controls_right_docked(vs: Vector2, is_tiny: bool, is_ultra: bool, is_wide_short: bool, is_wide_raw: bool) -> void:
	# Option 2: Right-Docked Warm-Cream Millennium Panel leaving left ~45-52% unobstructed for live 3D pier!
	var mx := 8.0 if is_ultra else (10.0 if is_tiny else (14.0 if is_wide_short else (18.0 if is_wide_raw else 16.0)))
	var my := 8.0 if is_ultra else (10.0 if (is_tiny or is_wide_short) else (16.0 if is_wide_raw else 14.0))
	var cw := 236.0 if is_ultra else (276.0 if is_tiny else (300.0 if is_wide_short else (roundf(clampf(vs.x * 0.46, 320.0, 388.0)) if is_wide_raw else 308.0)))
	cw = minf(cw, vs.x - mx * 2.0)
	var ch := minf(vs.y - my * 2.0, 260.0 if is_ultra else (340.0 if (is_tiny or is_wide_short) else (440.0 if is_wide_raw else 386.0)))
	var cx := roundf(vs.x - mx - cw)
	var cy := roundf((vs.y - ch) * 0.5)
	_card_rect = Rect2(cx, cy, roundf(cw), roundf(ch))

	var pad := 8.0 if is_ultra else (10.0 if (is_tiny or is_wide_short) else 12.0)
	var hdr_h := 30.0 if is_ultra else (34.0 if (is_tiny or is_wide_short) else 38.0)
	var btn_h := 24.0 if is_ultra else (28.0 if (is_tiny or is_wide_short) else 30.0)
	var btn_y := roundf(_card_rect.end.y - pad - btn_h)

	var fb_reserve := 0.0
	if step == 0 and not feedback_text.is_empty():
		var fb_h := 18.0 if is_ultra else 20.0
		var fb_gap := 4.0 if is_ultra else 5.0
		_feedback_rect = Rect2(roundf(cx + pad), roundf(btn_y - fb_gap - fb_h), roundf(_card_rect.size.x - pad * 2.0), fb_h)
		fb_reserve = fb_h + fb_gap

	var lcd_gap := 6.0 if is_ultra else 8.0
	var lcd_top := roundf(cy + hdr_h + lcd_gap)
	var lcd_bot := roundf(btn_y - fb_reserve - lcd_gap)
	_lcd_rect = Rect2(roundf(cx + pad), lcd_top, roundf(_card_rect.size.x - pad * 2.0), maxf(96.0, lcd_bot - lcd_top))

	# Compact warm-cream `↺ 转身` keycap pill at bottom-left of pier vista (Steps 0, 1, 4)
	if step in [0, 1, 4]:
		var tw_turn := 76.0 if is_ultra else 118.0
		var turn_x := 10.0 if is_ultra else 14.0
		if turn_x + tw_turn + 8.0 <= _card_rect.position.x:
			_turn_btn_rect = Rect2(turn_x, roundf(vs.y - my - btn_h), tw_turn, btn_h)

	var lp := 8.0 if is_ultra else (10.0 if (is_tiny or is_wide_short) else 12.0)
	var rx := roundf(_lcd_rect.position.x + lp)
	var ry := roundf(_lcd_rect.position.y + lp)
	var rw := roundf(_lcd_rect.size.x - lp * 2.0)
	var rbot := roundf(_lcd_rect.end.y - lp)

	if step == 0:
		var row_h := 24.0 if is_ultra else (26.0 if _is_compact else 28.0)
		var lbl_h := 14.0 if is_ultra else 16.0
		var sec_gap := 6.0 if is_ultra else (10.0 if _is_compact else 14.0)
		var name_y := roundf(ry + lbl_h)
		_name_edit.position = Vector2(rx, name_y)
		_name_edit.size = Vector2(rw, row_h)

		var bday_y := roundf(name_y + row_h + sec_gap + lbl_h)
		var step_w := 22.0 if is_ultra else (24.0 if _is_compact else 26.0)
		var lbl_w := 34.0 if is_ultra else (40.0 if _is_compact else 46.0)
		var grp_gap := 8.0 if is_ultra else (10.0 if _is_compact else 12.0)
		var total_bd := step_w * 4.0 + lbl_w * 2.0 + grp_gap
		if total_bd > rw:
			lbl_w = maxf(28.0, floorf((rw - step_w * 4.0 - grp_gap) * 0.5))
		_bday_rects["m_minus"] = Rect2(rx, bday_y, step_w, row_h)
		_bday_rects["m_plus"] = Rect2(rx + step_w + lbl_w, bday_y, step_w, row_h)
		var dx := rx + step_w * 2.0 + lbl_w + grp_gap
		_bday_rects["d_minus"] = Rect2(dx, bday_y, step_w, row_h)
		_bday_rects["d_plus"] = Rect2(dx + step_w + lbl_w, bday_y, step_w, row_h)

		var st_h := 24.0 if is_ultra else (28.0 if _is_compact else 30.0)
		var st_y := roundf(minf(rbot - st_h, bday_y + row_h + (30.0 if is_ultra else 38.0)))
		var chip_h0 := 20.0 if is_ultra else 22.0
		var chip_y0 := roundf(maxf(bday_y + row_h + 4.0, st_y - chip_h0 - (4.0 if is_ultra else 6.0)))
		var dw_w0 := minf(rw - 58.0, 96.0 if is_ultra else 108.0)
		if dev_free_wardrobe and chip_y0 + chip_h0 <= st_y - 2.0 and dw_w0 >= 56.0:
			_dev_wardrobe_rect = Rect2(roundf(rx + rw - dw_w0), chip_y0, roundf(dw_w0), chip_h0)
		var has_custom0 := (not custom_player_recipe.is_empty()) or (custom_player_preview_tex != null)
		if has_custom0:
			var rst_w := 74.0 if is_ultra else 92.0
			var st_w := maxf(88.0, rw - rst_w - 6.0)
			_studio_rect = Rect2(rx, st_y, st_w, st_h)
			_reset_avatar_rect = Rect2(roundf(rx + st_w + 6.0), st_y, rw - st_w - 6.0, st_h)
		else:
			_studio_rect = Rect2(rx, st_y, minf(rw, 148.0 if not is_ultra else rw), st_h)

	elif step == 1:
		var edit_h1 := 24.0 if is_ultra else 26.0
		var lbl_h1 := 14.0 if is_ultra else 16.0
		var p_edit_y := roundf(ry + lbl_h1)
		if _partner_name_edit != null:
			_partner_name_edit.position = Vector2(rx, p_edit_y)
			_partner_name_edit.size = Vector2(rw, edit_h1)

		var st_h1 := 24.0 if is_ultra else 28.0
		var p_btn_y := roundf(rbot - st_h1)
		var has_custom_p := (not custom_partner_recipe.is_empty()) or (custom_partner_preview_tex != null)
		if has_custom_p:
			var rst_w1 := 56.0 if is_ultra else 64.0
			var st_w1 := maxf(88.0, rw - rst_w1 - 6.0)
			_partner_studio_rect = Rect2(rx, p_btn_y, st_w1, st_h1)
			_reset_partner_rect = Rect2(roundf(rx + st_w1 + 6.0), p_btn_y, rw - st_w1 - 6.0, st_h1)
		else:
			_partner_studio_rect = Rect2(rx, p_btn_y, minf(rw, 148.0 if not is_ultra else rw), st_h1)

		var chip_h1 := 20.0 if is_ultra else 22.0
		var chip_y1 := roundf(p_edit_y + edit_h1 + (4.0 if is_ultra else 6.0))
		var dw_w1 := minf(rw - 58.0, 96.0 if is_ultra else 108.0)
		if dev_free_wardrobe:
			_dev_wardrobe_rect = Rect2(roundf(rx + rw - dw_w1), chip_y1, roundf(dw_w1), chip_h1)

		var grid_top1 := roundf((chip_y1 + chip_h1 + (4.0 if is_ultra else 6.0)) if dev_free_wardrobe else (chip_y1 + 16.0))
		var grid_bot1 := roundf(p_btn_y - (6.0 if is_ultra else 8.0))
		var g_gap := 4.0 if is_ultra else 6.0
		var tw := floorf((rw - g_gap * 3.0) / 4.0)
		var th := clampf(floorf((maxf(60.0, grid_bot1 - grid_top1) - g_gap) * 0.5), 28.0, 72.0)
		var total_gh := th * 2.0 + g_gap
		var gy0 := roundf(grid_top1 + maxf(0.0, (grid_bot1 - grid_top1 - total_gh) * 0.5))
		var presets_n := _get_partner_presets().size()
		var top_row_n := mini(4, presets_n)
		var bot_row_n := maxi(0, presets_n - top_row_n)
		var row0_w := float(top_row_n) * tw + float(maxi(0, top_row_n - 1)) * g_gap
		var row1_w := float(bot_row_n) * tw + float(maxi(0, bot_row_n - 1)) * g_gap
		var row0_x0 := roundf(rx + maxf(0.0, (rw - row0_w) * 0.5))
		var row1_x0 := roundf(rx + maxf(0.0, (rw - row1_w) * 0.5))
		for i in range(presets_n):
			if i < top_row_n:
				_item_rects.append(Rect2(roundf(row0_x0 + float(i) * (tw + g_gap)), gy0, tw, th))
			else:
				var bi := i - top_row_n
				_item_rects.append(Rect2(roundf(row1_x0 + float(bi) * (tw + g_gap)), roundf(gy0 + th + g_gap), tw, th))

	elif step == 2:
		var gap2 := 6.0 if is_ultra else 10.0
		var avail_h2 := maxf(80.0, rbot - ry)
		var card_h2 := floorf((avail_h2 - gap2) * 0.5)
		for i in range(2):
			_item_rects.append(Rect2(rx, roundf(ry + float(i) * (card_h2 + gap2)), rw, card_h2))

	elif step == 3:
		var top_h3 := 22.0 if is_ultra else 24.0
		var pgap := 3.0 if is_ultra else 4.0
		var reg_w3 := roundf(clampf(rw * 0.29, 54.0, 80.0))
		var p_each := floorf((rw - reg_w3 - pgap * 3.0) / 3.0)
		_region_btn.position = Vector2(rx, ry)
		_region_btn.set_key_size(Vector2(reg_w3, top_h3))
		for i in range(3):
			_params[i].position = Vector2(roundf(rx + reg_w3 + pgap + float(i) * (p_each + pgap)), ry)
			_params[i].set_key_size(Vector2(p_each, top_h3))

		var edit_h3 := 22.0 if is_ultra else 26.0
		var lbl_w3 := 52.0 if is_ultra else 58.0
		var name_y3 := roundf(rbot - edit_h3)
		if _island_name_edit != null:
			_island_name_edit.position = Vector2(roundf(rx + lbl_w3), name_y3)
			_island_name_edit.size = Vector2(maxf(80.0, rw - lbl_w3), edit_h3)

		var grid_top3 := roundf(ry + top_h3 + (5.0 if is_ultra else 8.0))
		var grid_bot3 := roundf(name_y3 - (5.0 if is_ultra else 8.0))
		var gap3 := 4.0 if is_ultra else 6.0
		var bw3 := floorf((rw - gap3 * 2.0) / 3.0)
		var bh3 := maxf(32.0, floorf((maxf(68.0, grid_bot3 - grid_top3) - gap3) * 0.5))
		var tot_gh3 := bh3 * 2.0 + gap3
		var gy3 := roundf(grid_top3 + maxf(0.0, (grid_bot3 - grid_top3 - tot_gh3) * 0.5))
		for i in range(6):
			var col_i := i % 3
			var row_i := i / 3
			_item_rects.append(Rect2(roundf(rx + float(col_i) * (bw3 + gap3)), roundf(gy3 + float(row_i) * (bh3 + gap3)), bw3, bh3))

	elif step == 4:
		var st_h4 := 24.0 if is_ultra else 28.0
		_studio_rect = Rect2(rx, roundf(rbot - st_h4), minf(rw, 136.0 if not is_ultra else rw), st_h4)

	# Footer inside right-docked card: pure [上一步] [下一步/开始新生活] without dev toggle clutter!
	_region_btn.visible = (step == 3)
	_sync_region_button_label()
	var has_back := (step > 0 or can_return_to_saves)
	var back_w := (64.0 if is_ultra else 78.0) if has_back else 0.0
	var next_w := 76.0 if is_ultra else (96.0 if is_tiny else 108.0)
	_back_btn.visible = has_back
	if step == 0 and can_return_to_saves:
		_back_btn.display_label = "返回" if back_w < 62.0 else "返回存档"
	else:
		_back_btn.display_label = "上一步"
	_back_btn.icon_name = "" if back_w < 74.0 else "chevron_left"
	_back_btn.set_key_size(Vector2(maxf(48.0, back_w), btn_h))
	_back_btn.position = Vector2(roundf(cx + pad), btn_y)
	_back_btn.queue_redraw()

	_next_btn.set_key_size(Vector2(next_w, btn_h))
	_next_btn.icon_name = "" if next_w < 88.0 else ("check" if step == LAST_CHECKIN_STEP else "chevron_right")
	_next_btn.position = Vector2(roundf(_card_rect.end.x - pad - next_w), btn_y)
	_sync_departure_button()
	_sync_fitting_stage()
	_record_and_apply_lcd_settle_controls()
	_layout_dirty = false
	_layout_vp_size = vs


func _sync_controls() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	_ui_tier = M.ui_tier(vs)
	_is_compact = (_ui_tier != M.TIER_DESKTOP)
	var is_desk := (_ui_tier == M.TIER_DESKTOP)
	var is_tiny := (_ui_tier == M.TIER_TINY)
	var is_ultra := (vs.x <= 460.0 or vs.y <= 290.0)
	var is_wide_short := (_ui_tier == M.TIER_WIDE_SHORT)
	var is_wide_raw := (vs.x >= 600.0 and vs.y >= 380.0)
	var is_right_docked := (mode == "checkin" and use_live_3d_backdrop)

	_bday_rects.clear()
	_studio_rect = Rect2()
	_reset_avatar_rect = Rect2()
	_step0_port_rect = Rect2()
	_partner_port_rect = Rect2()
	_partner_studio_rect = Rect2()
	_reset_partner_rect = Rect2()
	_dev_wardrobe_rect = Rect2()
	_feedback_rect = Rect2()
	_turn_btn_rect = Rect2()
	_lcd_rect = Rect2()
	_item_rects.clear()

	_name_edit.visible = (mode == "naming") or (mode == "checkin" and step == 0)
	if _partner_name_edit != null:
		_partner_name_edit.visible = (mode == "checkin" and step == 1)
	if _island_name_edit != null:
		var show_isl_edit := (mode == "checkin" and step == 3)
		var was_hidden := not _island_name_edit.visible
		_island_name_edit.visible = show_isl_edit
		if show_isl_edit and was_hidden and not _island_name_edit.has_focus():
			_island_name_edit.caret_column = 0

	if is_right_docked:
		_sync_controls_right_docked(vs, is_tiny, is_ultra, is_wide_short, is_wide_raw)
		return

	# Centered fallback layout (naming mode or standalone non-3D unit tests)
	var cw := 604.0 if is_wide_raw else (564.0 if is_desk else (548.0 if not is_tiny else 508.0))
	var ch := 412.0 if is_wide_raw else (374.0 if is_desk else 336.0)
	if mode == "naming":
		cw = 456.0 if is_desk else 412.0
		ch = 204.0 if is_desk else 188.0
	cw = minf(cw, vs.x - 16.0)
	ch = minf(ch, vs.y - 16.0)
	var cx := roundf((vs.x - cw) * 0.5)
	var cy := roundf((vs.y - ch) * 0.5)
	_card_rect = Rect2(cx, cy, cw, ch)

	var pad := 18.0 if is_wide_raw else (14.0 if is_desk else 12.0)
	var hdr_h := 46.0 if is_wide_raw else (42.0 if is_desk else 38.0)
	var stub_y := cy + hdr_h
	var btn_h := 32.0 if is_wide_raw else (30.0 if is_desk else 28.0)
	var btn_y := roundf(cy + ch - pad - btn_h)
	var fb_reserve := 0.0
	if mode == "checkin" and step == 0 and not feedback_text.is_empty():
		var fb_h := 20.0 if is_tiny else 22.0
		var fb_gap := 5.0 if is_tiny else 6.0
		_feedback_rect = Rect2(roundf(cx + pad), roundf(btn_y - fb_gap - fb_h), roundf(cw - pad * 2.0), fb_h)
		fb_reserve = fb_h + fb_gap
	_lcd_rect = Rect2(roundf(cx + pad), roundf(stub_y + 8.0), roundf(cw - pad * 2.0), maxf(64.0, roundf(btn_y - fb_reserve - stub_y - 16.0)))

	if mode == "naming":
		var edit_h := 32.0
		var edit_y := roundf(stub_y + (btn_y - stub_y - edit_h) * 0.5 + 4.0)
		_name_edit.position = Vector2(roundf(cx + pad), edit_y)
		_name_edit.size = Vector2(roundf(cw - pad * 2.0), edit_h)
	elif mode == "checkin":
		if step == 0:
			var body_top := roundf(stub_y + (14.0 if is_desk else 10.0))
			var body_bot := roundf(btn_y - fb_reserve - (12.0 if is_desk else 8.0))
			var port_sz := 142.0 if is_wide_raw else (124.0 if is_desk else 112.0)
			var st_h := 30.0 if is_desk else 28.0
			var st_gap := 10.0 if is_desk else 8.0
			var max_port_sz := maxf(72.0, body_bot - body_top - st_gap - st_h)
			port_sz = roundf(minf(port_sz, max_port_sz))
			var left_total_h := port_sz + st_gap + st_h
			var left_y0 := roundf(body_top + maxf(0.0, (body_bot - body_top - left_total_h) * 0.5))
			_step0_port_rect = Rect2(roundf(cx + pad), left_y0, port_sz, port_sz)
			_studio_rect = Rect2(roundf(cx + pad), roundf(left_y0 + port_sz + st_gap), port_sz, st_h)

			var rx := roundf(_step0_port_rect.end.x + (18.0 if is_desk else 14.0))
			var rw := roundf(cx + cw - pad - rx)
			var row_h := 30.0 if is_desk else 28.0
			var lbl_gap := 18.0
			var sec_gap := 16.0 if is_desk else 12.0
			var form_h := lbl_gap + row_h + sec_gap + lbl_gap + row_h
			var form_y0 := clampf(roundf(_step0_port_rect.position.y + (_step0_port_rect.size.y - form_h) * 0.5), body_top, maxf(body_top, body_bot - form_h))

			var name_y := roundf(form_y0 + lbl_gap)
			_name_edit.position = Vector2(rx, name_y)
			_name_edit.size = Vector2(rw, row_h)

			var bday_y := roundf(name_y + row_h + sec_gap + lbl_gap)
			var step_w := 28.0 if is_desk else 26.0
			var lbl_w := 48.0 if is_desk else 44.0
			var grp_gap := 14.0 if is_desk else 10.0
			_bday_rects["m_minus"] = Rect2(rx, bday_y, step_w, row_h)
			_bday_rects["m_plus"] = Rect2(rx + step_w + lbl_w, bday_y, step_w, row_h)
			var dx := rx + step_w * 2.0 + lbl_w + grp_gap
			_bday_rects["d_minus"] = Rect2(dx, bday_y, step_w, row_h)
			_bday_rects["d_plus"] = Rect2(dx + step_w + lbl_w, bday_y, step_w, row_h)

			if not custom_player_recipe.is_empty() or custom_player_preview_tex != null:
				var rst_w := 108.0 if is_desk else 100.0
				_reset_avatar_rect = Rect2(rx, _studio_rect.position.y, rst_w, st_h)
			if dev_free_wardrobe:
				var dw_wc0 := 108.0
				_dev_wardrobe_rect = Rect2(roundf(cx + cw - pad - dw_wc0), _studio_rect.position.y, dw_wc0, st_h)
		elif step == 1:
			var body_top1 := roundf(stub_y + (12.0 if is_desk else 8.0))
			var body_bot1 := roundf(btn_y - (10.0 if is_desk else 8.0))
			var left_w := 148.0 if is_wide_raw else (136.0 if is_desk else 122.0)
			var port_h := 134.0 if is_wide_raw else (120.0 if is_desk else 104.0)
			var lbl_h := 22.0 if is_desk else 20.0
			var edit_h1 := 28.0 if is_wide_raw else (26.0 if is_desk else 25.0)
			var st_h1 := 28.0 if is_wide_raw else (26.0 if is_desk else 25.0)
			var gap_sm := 8.0 if is_desk else 6.0
			var avail_left_h := maxf(108.0, body_bot1 - body_top1)
			if avail_left_h < 176.0:
				lbl_h = 16.0
				edit_h1 = 22.0
				st_h1 = 22.0
				gap_sm = 4.0
			var max_port_h := maxf(48.0, avail_left_h - lbl_h - edit_h1 - gap_sm - st_h1)
			port_h = roundf(minf(port_h, max_port_h))
			var left_total := port_h + lbl_h + edit_h1 + gap_sm + st_h1
			var ly0 := roundf(body_top1 + maxf(0.0, (body_bot1 - body_top1 - left_total) * 0.5))
			var lx := roundf(cx + pad)
			_partner_port_rect = Rect2(lx, ly0, left_w, port_h)
			var p_edit_y := roundf(ly0 + port_h + lbl_h)
			if _partner_name_edit != null:
				_partner_name_edit.position = Vector2(lx, p_edit_y)
				_partner_name_edit.size = Vector2(left_w, edit_h1)
			var p_btn_y := roundf(p_edit_y + edit_h1 + gap_sm)
			var has_custom_partner := (not custom_partner_recipe.is_empty()) or (custom_partner_preview_tex != null)
			if has_custom_partner:
				var rst_w := 46.0 if is_desk else 42.0
				_partner_studio_rect = Rect2(lx, p_btn_y, left_w - rst_w - 4.0, st_h1)
				_reset_partner_rect = Rect2(lx + left_w - rst_w, p_btn_y, rst_w, st_h1)
			else:
				_partner_studio_rect = Rect2(lx, p_btn_y, left_w, st_h1)

			var col_gap := 14.0 if is_wide_raw else (12.0 if is_desk else 10.0)
			var rx1 := roundf(lx + left_w + col_gap)
			var rw1 := roundf(cx + cw - pad - rx1)
			var chip_hc1 := 20.0
			var dw_wc1 := minf(rw1 * 0.5, 108.0 if is_desk else 96.0)
			if dev_free_wardrobe:
				_dev_wardrobe_rect = Rect2(roundf(rx1 + rw1 - dw_wc1), body_top1, roundf(dw_wc1), chip_hc1)
			var grid_top := roundf(body_top1 + (chip_hc1 + 4.0 if dev_free_wardrobe else 18.0))
			var grid_avail_h := maxf(80.0, body_bot1 - grid_top)
			var g_gap := 8.0 if is_desk else 6.0
			var tw := floorf((rw1 - g_gap * 3.0) / 4.0)
			var th := minf(114.0 if is_wide_raw else (104.0 if is_desk else 94.0), floorf((grid_avail_h - g_gap) * 0.5))
			var total_gh := th * 2.0 + g_gap
			var gy0 := roundf(grid_top + maxf(0.0, (grid_avail_h - total_gh) * 0.5))
			var presets_n := _get_partner_presets().size()
			var top_row_n := mini(4, presets_n)
			var bot_row_n := maxi(0, presets_n - top_row_n)
			var row0_w := float(top_row_n) * tw + float(maxi(0, top_row_n - 1)) * g_gap
			var row1_w := float(bot_row_n) * tw + float(maxi(0, bot_row_n - 1)) * g_gap
			var row0_x0 := roundf(rx1 + maxf(0.0, (rw1 - row0_w) * 0.5))
			var row1_x0 := roundf(rx1 + maxf(0.0, (rw1 - row1_w) * 0.5))
			for i in range(presets_n):
				if i < top_row_n:
					_item_rects.append(Rect2(roundf(row0_x0 + float(i) * (tw + g_gap)), gy0, tw, th))
				else:
					var bi := i - top_row_n
					_item_rects.append(Rect2(roundf(row1_x0 + float(bi) * (tw + g_gap)), roundf(gy0 + th + g_gap), tw, th))
		elif step == 2:
			var avail_h := btn_y - stub_y
			var bh := minf(204.0 if is_wide_raw else (186.0 if is_desk else 168.0), avail_h - 24.0)
			var cards_y := roundf(stub_y + (avail_h - bh) * 0.5)
			var gap := 14.0 if is_desk else 12.0
			var bw := floorf((cw - pad * 2.0 - gap) * 0.5)
			for i in range(2):
				_item_rects.append(Rect2(roundf(cx + pad + float(i) * (bw + gap)), cards_y, bw, bh))
		elif step == 3:
			var top_pad := 8.0 if is_wide_raw else (7.0 if is_desk else 6.0)
			var edit_h3 := 28.0 if is_wide_raw else (26.0 if is_desk else 24.0)
			var lbl_w3 := 60.0 if is_desk else 56.0
			var name_y3 := roundf(stub_y + top_pad)
			if _island_name_edit != null:
				_island_name_edit.position = Vector2(roundf(cx + pad + lbl_w3), name_y3)
				_island_name_edit.size = Vector2(roundf(cw - pad * 2.0 - lbl_w3), edit_h3)
			var grid_top3 := name_y3 + edit_h3 + (8.0 if is_wide_raw else (7.0 if is_desk else 6.0))
			var v_bot := 10.0 if is_desk else 8.0
			var gap := 10.0 if is_desk else 8.0
			var kw := floorf((cw - pad * 2.0 - 12.0) / 4.0)
			for i in range(3):
				_params[i].position = Vector2(cx + pad + (i + 1) * (kw + 4.0), grid_top3)
				_params[i].set_key_size(Vector2(kw, 24))
			grid_top3 += 28.0
			var avail_h := btn_y - grid_top3 - v_bot
			var bh := floorf((avail_h - gap) * 0.5)
			var total_grid_h := bh * 2.0 + gap
			var cards_y := roundf(grid_top3 + maxf(0.0, (avail_h - total_grid_h) * 0.5))
			var bw := floorf((cw - pad * 2.0 - gap * 2.0) / 3.0)
			for i in range(6):
				var col_i := i % 3
				var row_i := i / 3
				_item_rects.append(Rect2(roundf(cx + pad + float(col_i) * (bw + gap)), roundf(cards_y + float(row_i) * (bh + gap)), bw, bh))
		elif step == 4:
			var body_top4 := roundf(stub_y + (14.0 if is_desk else 10.0))
			var body_bot4 := roundf(btn_y - (12.0 if is_desk else 10.0))
			var port_w4 := 152.0 if is_wide_raw else (136.0 if is_desk else 122.0)
			var port_h4 := 140.0 if is_wide_raw else (122.0 if is_desk else 110.0)
			var st_h := 30.0 if is_desk else 26.0
			var st_gap := 10.0 if is_desk else 6.0
			var max_port_h4 := maxf(64.0, body_bot4 - body_top4 - st_gap - st_h)
			port_h4 = roundf(minf(port_h4, max_port_h4))
			var total_h4 := port_h4 + st_gap + st_h
			var py0 := roundf(body_top4 + maxf(0.0, (body_bot4 - body_top4 - total_h4) * 0.5))
			_step0_port_rect = Rect2(roundf(cx + pad), py0, port_w4, port_h4)
			_studio_rect = Rect2(roundf(cx + pad), roundf(py0 + port_h4 + st_gap), port_w4, st_h)

	var is_tight_footer := (cw < 480.0)
	var f_gap := 6.0 if is_tight_footer else 8.0
	var back_w := 92.0 if is_desk else (76.0 if is_tight_footer else 86.0)
	var next_w := 106.0 if is_desk else (84.0 if is_tight_footer else 96.0)
	var reg_w := 118.0 if is_desk else (92.0 if is_tight_footer else 112.0)
	_region_btn.visible = mode == "checkin" and step == 3
	if mode == "checkin" and step == 3:
		reg_w = _params[0].size.x
		_region_btn.position = Vector2(cx + pad, _params[0].position.y)
	else:
		_region_btn.position = Vector2(roundf(cx + (cw - reg_w) * 0.5), btn_y)
	if mode != "checkin" or step >= 2:
		_dev_wardrobe_rect = Rect2()
	_region_btn.set_key_size(Vector2(reg_w, 24))
	_sync_region_button_label()
	_back_btn.visible = (mode == "checkin" and (step > 0 or can_return_to_saves))
	_back_btn.display_label = "返回存档" if (mode == "checkin" and step == 0 and can_return_to_saves) else "上一步"
	_back_btn.icon_name = "chevron_left"
	_back_btn.set_key_size(Vector2(back_w, btn_h))
	_back_btn.position = Vector2(roundf(cx + pad), btn_y)
	_back_btn.queue_redraw()

	_next_btn.set_key_size(Vector2(next_w, btn_h))
	_next_btn.icon_name = "check" if (mode == "naming" or step == LAST_CHECKIN_STEP) else "chevron_right"
	_next_btn.position = Vector2(roundf(cx + cw - pad - next_w), btn_y)
	_sync_departure_button()
	_sync_fitting_stage()
	_record_and_apply_lcd_settle_controls()
	_layout_dirty = false
	_layout_vp_size = vs


func _process(delta: float) -> void:
	if not visible or mode != "checkin":
		set_process(false)
		return
	if _is_step_settling():
		_step_settle_elapsed = minf(STEP_SETTLE_DUR_S, _step_settle_elapsed + minf(delta, 0.05))
		var u_s := IsleMotionScript.ease_out_ui(_step_settle_elapsed / STEP_SETTLE_DUR_S)
		var next_px := 0 if _step_settle_elapsed >= STEP_SETTLE_DUR_S else int(roundf(_step_settle_dir * STEP_SETTLE_TRAVEL_PX * (1.0 - u_s)))
		if next_px != _step_settle_px:
			_step_settle_px = next_px
			_apply_lcd_settle_controls()
			queue_redraw()
		if not _is_step_settling():
			_sync_process_state()
	if _has_candidate_work():
		_step_candidates()
		_sync_process_state()
	if not use_live_3d_backdrop and DisplayServer.get_name() != "headless":
		_anim_t = fmod(_anim_t + minf(delta, 0.1), 1024.0)
		queue_redraw()


func _collect_hit_rects() -> Dictionary:
	var hits: Dictionary = {}
	if _studio_rect.size.x > 0.0:
		hits["studio"] = _studio_rect
	if _reset_avatar_rect.size.x > 0.0:
		hits["reset_avatar"] = _reset_avatar_rect
	if _partner_studio_rect.size.x > 0.0:
		hits["partner_studio"] = _partner_studio_rect
	if _reset_partner_rect.size.x > 0.0:
		hits["reset_partner"] = _reset_partner_rect
	if _dev_wardrobe_rect.size.x > 0.0:
		hits["dev_wardrobe"] = _dev_wardrobe_rect
	if _turn_btn_rect.size.x > 0.0:
		hits["turn_yaw"] = _turn_btn_rect
	for bk in _bday_rects.keys():
		hits["bday_" + String(bk)] = _bday_rects[bk]
	for i in range(_item_rects.size()):
		hits["item_%d" % i] = _item_rects[i]
	return hits


func _gui_input(event: InputEvent) -> void:
	if not visible:
		return
	_kstate.update(self, event, _collect_hit_rects())
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			var pos := mb.position
			if _turn_btn_rect.has_area() and _turn_btn_rect.has_point(pos):
				ValleyPocketUiTheme.play_sfx("cursor", self)
				cycle_preview_yaw(1)
				accept_event()
				return
			if mode == "checkin" and use_live_3d_backdrop and step in [0, 1, 4] and pos.x < _card_rect.position.x:
				ValleyPocketUiTheme.play_sfx("cursor", self)
				cycle_preview_yaw(1)
				accept_event()
				return
			if _studio_rect.size.x > 0.0 and _studio_rect.has_point(pos):
				ValleyPocketUiTheme.play_sfx("open", self)
				open_studio_requested.emit()
				queue_redraw()
				accept_event()
				return
			if _reset_avatar_rect.size.x > 0.0 and _reset_avatar_rect.has_point(pos):
				ValleyPocketUiTheme.play_sfx("tab", self)
				custom_player_preview_tex = null
				custom_player_recipe = {}
				chosen_preset = "clover"
				_pending_stage_reaction = "outfit"
				preview_appearance_changed.emit()
				_sync_controls()
				queue_redraw()
				accept_event()
				return
			if _partner_studio_rect.size.x > 0.0 and _partner_studio_rect.has_point(pos):
				ValleyPocketUiTheme.play_sfx("open", self)
				open_partner_studio_requested.emit()
				queue_redraw()
				accept_event()
				return
			if _reset_partner_rect.size.x > 0.0 and _reset_partner_rect.has_point(pos):
				ValleyPocketUiTheme.play_sfx("tab", self)
				select_partner_preset(chosen_partner_preset)
				accept_event()
				return
			if _dev_wardrobe_rect.size.x > 0.0 and _dev_wardrobe_rect.has_point(pos):
				dev_free_wardrobe = not dev_free_wardrobe
				ValleyPocketUiTheme.play_sfx("tab", self)
				free_wardrobe_toggled.emit(dev_free_wardrobe)
				queue_redraw()
				accept_event()
				return
			for bk in _bday_rects.keys():
				if (_bday_rects[bk] as Rect2).has_point(pos):
					ValleyPocketUiTheme.play_sfx("tab", self)
					match String(bk):
						"m_minus":
							chosen_birth_month = 12 if chosen_birth_month <= 1 else (chosen_birth_month - 1)
						"m_plus":
							chosen_birth_month = 1 if chosen_birth_month >= 12 else (chosen_birth_month + 1)
						"d_minus":
							var md1 := _days_in_month(chosen_birth_month)
							chosen_birth_day = md1 if chosen_birth_day <= 1 else (chosen_birth_day - 1)
						"d_plus":
							var md2 := _days_in_month(chosen_birth_month)
							chosen_birth_day = 1 if chosen_birth_day >= md2 else (chosen_birth_day + 1)
					chosen_birth_day = clampi(chosen_birth_day, 1, _days_in_month(chosen_birth_month))
					queue_redraw()
					accept_event()
					return
			for i in range(_item_rects.size()):
				if _item_rects[i].has_point(pos):
					ValleyPocketUiTheme.play_sfx("press", self)
					if mode == "checkin" and step == 0:
						var presets := db.get_player_presets() if db != null else []
						if i < presets.size():
							chosen_preset = String((presets[i] as Dictionary).get("id", "clover"))
					elif mode == "checkin" and step == 1:
						var p_list := _get_partner_presets()
						if i < p_list.size():
							select_partner_preset(String(p_list[i].get("id", IsleOnboardingScript.DEFAULT_PARTNER_PRESET_ID)))
					elif mode == "checkin" and step == 2:
						var next_hemi := "north" if i == 0 else "south"
						if next_hemi != chosen_hemisphere:
							chosen_hemisphere = next_hemi
							hemisphere_preview_changed.emit(chosen_hemisphere)
					elif mode == "checkin" and step == 3:
						if chosen_layout != i:
							chosen_layout = i
							_sync_island_name_edit()
							_request_region_preview()
					queue_redraw()
					accept_event()
					return


func _draw_step_leds(right_x: float, mid_y: float) -> float:
	var led_step := 10.0 if _card_rect.size.x < 260.0 else 12.0
	var tot_w := float(CHECKIN_STEP_COUNT - 1) * led_step + 7.0
	var x0 := roundf(right_x - tot_w)
	var ly := roundf(mid_y - 3.5)
	for pi in range(CHECKIN_STEP_COUNT):
		var lx := roundf(x0 + float(pi) * led_step)
		draw_rect(Rect2(lx, ly, 7.0, 7.0), Color("#5A544A"), true)
		var lit_col := M.COL_HOT if pi == step else (M.COL_LED if pi < step else Color("#C8BFA9"))
		draw_rect(Rect2(lx + 1.0, ly + 1.0, 5.0, 5.0), lit_col, true)
		if pi <= step:
			draw_rect(Rect2(lx + 1.0, ly + 1.0, 2.0, 2.0), Color("#FFF3E0") if pi == step else Color("#E2FCE9"), true)
	return x0 - 6.0


func _draw() -> void:
	if not visible:
		return
	if _layout_dirty or _layout_vp_size != size:
		_sync_controls()
	var f := M.get_body_font()
	if f == null:
		return

	if mode == "checkin":
		if use_live_3d_backdrop:
			_draw_live_harbor_framing_veil()
		else:
			_draw_sea_crossing_backdrop()
	else:
		draw_rect(Rect2(Vector2.ZERO, size), M.COL_BACKDROP, true)

	# Bottom-left pixel `rotate_90` keycap pill over live pier vista
	if mode == "checkin" and _turn_btn_rect.has_area():
		var ang_lbl: String = PREVIEW_YAW_LABELS[clampi(preview_yaw_idx, 0, PREVIEW_YAW_LABELS.size() - 1)]
		var turn_txt := "转身" if _turn_btn_rect.size.x < 96.0 else ("转身 · %s" % ang_lbl)
		M.draw_icon_keycap(self, _turn_btn_rect, "rotate_90", turn_txt, "normal", _kstate.is_pressed("turn_yaw"), _kstate.is_hovered("turn_yaw"))

	# Warm-Cream Millennium Hardware Chassis (same warm family as Title Menu & Save Deck)
	M.draw_chassis(self, _card_rect, true, M.COL_PANEL)
	var is_desk := (_ui_tier == M.TIER_DESKTOP)
	var is_ultra := (size.x <= 460.0 or size.y <= 290.0)
	var is_wide_raw := (size.x >= 600.0 and size.y >= 380.0)
	var is_right_docked := (mode == "checkin" and use_live_3d_backdrop)
	var pad := (8.0 if is_ultra else (10.0 if _is_compact else 12.0)) if is_right_docked else (18.0 if is_wide_raw else (14.0 if is_desk else 12.0))
	var cx := _card_rect.position.x
	var cy := _card_rect.position.y
	var cw := _card_rect.size.x
	var hdr_band_h := (30.0 if is_ultra else (34.0 if _is_compact else 38.0)) if is_right_docked else (46.0 if is_wide_raw else (42.0 if is_desk else 38.0))
	var groove_y := roundf(cy + hdr_band_h)

	# Header: 4-stripe retro rainbow emblem + clean title + 5 step LEDs + engraved Millennium groove
	var hx := roundf(cx + pad)
	var emb_h := 10.0 if is_ultra else 12.0
	var emb_w := M.draw_rainbow_emblem(self, Vector2(hx, roundf(cy + (hdr_band_h - (emb_h + 2.0)) * 0.5)), emb_h)
	hx += emb_w + 7.0
	var right_lim := roundf(cx + cw - pad)
	if mode == "checkin":
		right_lim = _draw_step_leds(right_lim, cy + hdr_band_h * 0.5)
	var step_names: PackedStringArray = PackedStringArray(["你的信息", "同行搭档", "选择半球", "选择地形", "确认信息"])
	var title := String(step_names[clampi(step, 0, LAST_CHECKIN_STEP)]) if mode == "checkin" else "家园名称"
	var title_avail := maxf(48.0, right_lim - hx)
	M.draw_text(self, f, Vector2(hx, M.text_baseline_y(cy, hdr_band_h, 12)), M.fit_text_px(title, title_avail, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, is_desk)

	# Engraved 2px Millennium chassis groove (NO dashed boarding-pass tear line!)
	draw_rect(Rect2(cx + pad, groove_y, cw - pad * 2.0, 1.0), Color("#CFC5AE"), true)
	draw_rect(Rect2(cx + pad, groove_y + 1.0, cw - pad * 2.0, 1.0), Color("#F6F1E3"), true)

	# Bright Sunlit Dot-Matrix LCD Screen inside Panel
	if _lcd_rect.has_area():
		M.draw_lcd_screen(self, _lcd_rect, false, true)

	if mode == "checkin" and _step_settle_px != 0:
		draw_set_transform(Vector2(float(_step_settle_px), 0.0), 0.0, Vector2.ONE)

	if mode == "checkin" and step in [0, 1] and _dev_wardrobe_rect.has_area():
		var dw_lbl := ("全服饰：开启" if dev_free_wardrobe else "全服饰：关闭") if _dev_wardrobe_rect.size.x >= 88.0 else ("全服饰·开" if dev_free_wardrobe else "全服饰·关")
		M.draw_icon_keycap(
			self,
			_dev_wardrobe_rect,
			"" if _dev_wardrobe_rect.size.x < 104.0 else "shirt",
			dw_lbl,
			"mint" if dev_free_wardrobe else "normal",
			_kstate.is_pressed("dev_wardrobe"),
			_kstate.is_hovered("dev_wardrobe")
		)

	if mode == "naming":
		return

	if step == 0:
		var has_custom := (custom_player_preview_tex != null) or (not custom_player_recipe.is_empty())
		if _step0_port_rect.has_area():
			M.draw_lcd_screen(self, _step0_port_rect, false, true)
			if not _use_live_fitting_stage():
				var port_tex0 := _get_starter_avatar_tex(chosen_preset)
				if port_tex0 != null:
					var ped_w := roundf(_step0_port_rect.size.x * 0.56)
					M._draw_round_box(self, Rect2(roundf(_step0_port_rect.position.x + (_step0_port_rect.size.x - ped_w) * 0.5), _step0_port_rect.end.y - 16.0, ped_w, 8.0), Color("#E6DFCE"), Color(0, 0, 0, 0), 0, 4)
					M.draw_pixel_thumb(self, port_tex0, Rect2(_step0_port_rect.position + Vector2(6.0, 6.0), _step0_port_rect.size - Vector2(12.0, 12.0)))

		var rx := _name_edit.position.x
		M.draw_text(self, f, Vector2(rx, roundf(_name_edit.position.y - 5.0)), "角色称呼", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)

		if _bday_rects.has("m_minus"):
			var m_min: Rect2 = _bday_rects["m_minus"] as Rect2
			var m_pls: Rect2 = _bday_rects["m_plus"] as Rect2
			var d_min: Rect2 = _bday_rects["d_minus"] as Rect2
			var d_pls: Rect2 = _bday_rects["d_plus"] as Rect2
			M.draw_text(self, f, Vector2(rx, roundf(m_min.position.y - 5.0)), "出生日期", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
			var bday_base_y := M.text_baseline_y(m_min.position.y, m_min.size.y, 12)
			_draw_stepper_key(f, m_min, "-", "bday_m_minus")
			M.draw_text(self, f, Vector2(m_min.end.x, bday_base_y), "%d月" % chosen_birth_month, HORIZONTAL_ALIGNMENT_CENTER, m_pls.position.x - m_min.end.x, 12, M.COL_INK_DEEP)
			_draw_stepper_key(f, m_pls, "+", "bday_m_plus")
			_draw_stepper_key(f, d_min, "-", "bday_d_minus")
			M.draw_text(self, f, Vector2(d_min.end.x, bday_base_y), "%d日" % chosen_birth_day, HORIZONTAL_ALIGNMENT_CENTER, d_pls.position.x - d_min.end.x, 12, M.COL_INK_DEEP)
			_draw_stepper_key(f, d_pls, "+", "bday_d_plus")

			if is_right_docked and _studio_rect.position.y - m_min.end.y >= 20.0:
				var lbl_band_y := _dev_wardrobe_rect.position.y if _dev_wardrobe_rect.has_area() else roundf(_studio_rect.position.y - 18.0)
				var lbl_band_h := _dev_wardrobe_rect.size.y if _dev_wardrobe_rect.has_area() else 16.0
				var lbl_max_w := maxf(48.0, (_dev_wardrobe_rect.position.x - rx - 6.0) if _dev_wardrobe_rect.has_area() else _name_edit.size.x)
				M.draw_text(self, f, Vector2(rx, M.text_baseline_y(lbl_band_y, lbl_band_h, 12)), M.fit_text_px("外观装扮", lbl_max_w, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)

		M.draw_icon_keycap(
			self,
			_studio_rect,
			"" if _studio_rect.size.x < 96.0 else "palette",
			"角色自定义",
			"mint" if has_custom else "normal",
			_kstate.is_pressed("studio"),
			_kstate.is_hovered("studio")
		)
		if _reset_avatar_rect.size.x > 0.0:
			M.draw_icon_keycap(self, _reset_avatar_rect, "" if _reset_avatar_rect.size.x < 84.0 else "undo", "恢复默认", "normal", _kstate.is_pressed("reset_avatar"), _kstate.is_hovered("reset_avatar"))

	elif step == 1:
		var has_custom_p := (custom_partner_preview_tex != null) or (not custom_partner_recipe.is_empty())
		if _partner_port_rect.has_area():
			M.draw_lcd_screen(self, _partner_port_rect, false, true)
			if not _use_live_fitting_stage():
				var partner_tex := _get_active_partner_tex()
				if partner_tex != null:
					var ped_wp := roundf(_partner_port_rect.size.x * 0.56)
					M._draw_round_box(self, Rect2(roundf(_partner_port_rect.position.x + (_partner_port_rect.size.x - ped_wp) * 0.5), _partner_port_rect.end.y - 12.0, ped_wp, 7.0), Color("#E6DFCE"), Color(0, 0, 0, 0), 0, 4)
					M.draw_pixel_thumb(self, partner_tex, Rect2(_partner_port_rect.position + Vector2(4.0, 4.0), _partner_port_rect.size - Vector2(8.0, 8.0)))
		if _partner_name_edit != null:
			M.draw_text(self, f, Vector2(_partner_name_edit.position.x, roundf(_partner_name_edit.position.y - 5.0)), "搭档称呼", HORIZONTAL_ALIGNMENT_LEFT, _partner_name_edit.size.x, 12, M.COL_SCREEN_DIM)
		M.draw_icon_keycap(
			self,
			_partner_studio_rect,
			"" if _partner_studio_rect.size.x < 92.0 else "palette",
			"自定义" if (has_custom_p and _partner_studio_rect.size.x < 100.0) else "搭档自定义",
			"mint" if has_custom_p else "normal",
			_kstate.is_pressed("partner_studio"),
			_kstate.is_hovered("partner_studio")
		)
		if _reset_partner_rect.size.x > 0.0:
			var r_face := M.draw_keycap(self, _reset_partner_rect, "normal", _kstate.is_pressed("reset_partner"), _kstate.is_hovered("reset_partner"))
			M.draw_text(self, f, Vector2(r_face.position.x, M.text_baseline_y(r_face.position.y, r_face.size.y, 12)), "重置", HORIZONTAL_ALIGNMENT_CENTER, r_face.size.x, 12, M.COL_INK_DEEP)

		var p_list := _get_partner_presets()
		if not _item_rects.is_empty():
			var pl_x := _item_rects[0].position.x
			var pl_band_y := _dev_wardrobe_rect.position.y if _dev_wardrobe_rect.has_area() else roundf(_item_rects[0].position.y - 18.0)
			var pl_band_h := _dev_wardrobe_rect.size.y if _dev_wardrobe_rect.has_area() else 16.0
			var pl_avail := maxf(48.0, (_dev_wardrobe_rect.position.x - pl_x - 6.0) if _dev_wardrobe_rect.has_area() else (_lcd_rect.size.x - 24.0))
			M.draw_text(self, f, Vector2(pl_x, M.text_baseline_y(pl_band_y, pl_band_h, 12)), M.fit_text_px("搭档外形", pl_avail, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
		for i in range(mini(p_list.size(), _item_rects.size())):
			var pd := p_list[i]
			var pid := String(pd.get("id", ""))
			var r := _item_rects[i]
			var sel := (pid == chosen_partner_preset) and not has_custom_p
			var tag_i := "item_%d" % i
			var face := M.draw_keycap(self, r, "mint" if sel else "normal", _kstate.is_pressed(tag_i), _kstate.is_hovered(tag_i))
			if sel:
				M.draw_focus_brackets(self, r, 0.0, M.COL_HOT)
				M.draw_led(self, Vector2(face.end.x - 10.0, face.position.y + 5.0), true)
			var ptex := _get_partner_preset_tex(pid)
			var thumb_area := Rect2(face.position.x + 3.0, face.position.y + 3.0, face.size.x - 6.0, maxf(18.0, face.size.y - 6.0))
			if ptex != null:
				M.draw_pixel_thumb(self, ptex, thumb_area)

	elif step == 2:
		var cur_m := _current_real_month()
		var hemi_ids := ["north", "south"]
		for i in range(mini(2, _item_rects.size())):
			var hid: String = hemi_ids[i]
			var sinfo := _season_info_for(cur_m, hid)
			var r := _item_rects[i]
			var sel := (hid == chosen_hemisphere)
			var tag_i := "item_%d" % i
			var face := M.draw_keycap(self, r, "mint" if sel else "normal", _kstate.is_pressed(tag_i), _kstate.is_hovered(tag_i))
			if sel:
				M.draw_focus_brackets(self, r, 0.0, M.COL_HOT)
			var nm := "北半球" if hid == "north" else "南半球"
			var desc := "与现实月份季节同步" if hid == "north" else "与北半球季节相反"
			var tag_str := "%d月 · %s" % [cur_m, String(sinfo["tag"])]
			if is_right_docked:
				M.draw_led(self, Vector2(face.position.x + 10.0, face.position.y + 12.0), sel)
				M.draw_text(self, f, Vector2(face.position.x + 22.0, M.text_baseline_y(face.position.y + 6.0, 18.0, 12)), nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_ON_INK if sel else M.COL_INK_DEEP)
				var pill_w := roundf(M.measure_text_px(tag_str, 12) + 16.0)
				var pill_r := Rect2(roundf(face.end.x - 10.0 - pill_w), roundf(face.position.y + 6.0), pill_w, 18.0)
				M._draw_round_box(self, pill_r, Color("#EDF6EE") if sel else Color("#F3EFE2"), Color("#5EA574") if sel else Color("#CFC6B2"), 1, 7)
				M.draw_text(self, f, Vector2(pill_r.position.x, M.text_baseline_y(pill_r.position.y, 18.0, 12)), tag_str, HORIZONTAL_ALIGNMENT_CENTER, pill_w, 12, M.COL_ACCENT_TEXT if sel else M.COL_INK_DEEP)
				var desc_y := roundf(face.position.y + face.size.y * 0.56)
				var ic2 := M.get_duotone_icon(String(sinfo["icon"]), 12, false)
				var dx2 := face.position.x + 10.0
				if ic2 != null:
					draw_texture(ic2, Vector2(dx2, roundf(desc_y + 2.0)))
					dx2 += 17.0
				var desc_avail := maxf(40.0, face.end.x - dx2 - 10.0)
				var desc_use := desc
				if M.measure_text_px(desc_use, 12) > desc_avail:
					desc_use = "与当前历法同步" if hid == "north" else "与北半球季节相反"
				M.draw_text(self, f, Vector2(dx2, M.text_baseline_y(desc_y, 16.0, 12)), M.fit_text_px(desc_use, desc_avail, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("#245234") if sel else M.COL_SCREEN_DIM)
			else:
				if sel:
					M.draw_led(self, Vector2(face.position.x + 10.0, face.position.y + 10.0), true)
				var stack_h := 24.0 + 14.0 + 16.0 + 8.0 + 18.0 + 8.0 + 14.0
				var y0 := roundf(face.position.y + (face.size.y - stack_h) * 0.5)
				var ic := M.get_duotone_icon(String(sinfo["icon"]), 24, false)
				if ic != null:
					draw_texture(ic, Vector2(roundf(face.position.x + (face.size.x - 24.0) * 0.5), y0))
				var nm_y := y0 + 38.0
				M.draw_text(self, f, Vector2(face.position.x, M.text_baseline_y(nm_y, 16.0, 12)), nm, HORIZONTAL_ALIGNMENT_CENTER, face.size.x, 12, M.COL_ON_INK if sel else M.COL_INK_DEEP)
				var tag_y := nm_y + 24.0
				var pill_w := roundf(M.measure_text_px(tag_str, 12) + 20.0)
				var pill_r := Rect2(roundf(face.position.x + (face.size.x - pill_w) * 0.5), tag_y, pill_w, 18.0)
				M._draw_round_box(self, pill_r, Color("#EDF6EE") if sel else Color("#F3EFE2"), Color("#5EA574") if sel else Color("#CFC6B2"), 1, 8)
				M.draw_text(self, f, Vector2(pill_r.position.x, M.text_baseline_y(pill_r.position.y, 18.0, 12)), tag_str, HORIZONTAL_ALIGNMENT_CENTER, pill_w, 12, M.COL_ACCENT_TEXT if sel else M.COL_INK_DEEP)
				M.draw_text(self, f, Vector2(face.position.x, M.text_baseline_y(tag_y + 24.0, 14.0, 12)), M.fit_text_px(desc, face.size.x - 16.0, 12), HORIZONTAL_ALIGNMENT_CENTER, face.size.x, 12, Color("#245234") if sel else M.COL_SCREEN_DIM)

	elif step == 3:
		if _island_name_edit != null and _island_name_edit.visible:
			var nm_lx := (_lcd_rect.position.x + (8.0 if is_ultra else (10.0 if _is_compact else 12.0))) if is_right_docked else roundf(cx + pad)
			M.draw_text(
				self,
				f,
				Vector2(roundf(nm_lx), M.text_baseline_y(_island_name_edit.position.y, _island_name_edit.size.y, 12)),
				"家园名称",
				HORIZONTAL_ALIGNMENT_LEFT,
				-1,
				12,
				M.COL_SCREEN_DIM
			)
		var layouts := db.get_island_layouts() if db != null else []
		for i in range(mini(6, _item_rects.size())):
			var r := _item_rects[i]
			var sel := (i == chosen_layout)
			var tag_i := "item_%d" % i
			var face := M.draw_keycap(self, r, "mint" if sel else "normal", _kstate.is_pressed(tag_i), _kstate.is_hovered(tag_i))
			if sel:
				M.draw_focus_brackets(self, r, 0.0, M.COL_HOT)
			var lnm: String = String((layouts[i] as Dictionary).get("name", "地形 %d" % (i + 1))) if i < layouts.size() else IsleIslandGenScript.LAYOUT_NAMES[i].left(4)
			if chosen_lake:
				lnm = IsleIslandGenScript.LAKE_NAMES[i]
			if is_right_docked:
				var show_lbl := (face.size.y >= 62.0)
				var lbl_band := 15.0 if show_lbl else 0.0
				var map_avail_h := maxf(20.0, face.size.y - 6.0 - lbl_band)
				var map_avail_w := maxf(24.0, face.size.x - 6.0)
				var msz_h := minf(map_avail_h, floorf(map_avail_w * 96.0 / 112.0))
				var msz_w := roundf(msz_h * 112.0 / 96.0)
				var map_r := Rect2(roundf(face.position.x + (face.size.x - msz_w) * 0.5), roundf(face.position.y + 3.0 + (map_avail_h - msz_h) * 0.5), msz_w, msz_h)
				draw_rect(map_r.grow(1.0), M.COL_HOT if sel else Color("#9E9580"), true)
				if i < _candidate_texs.size() and _candidate_texs[i] != null:
					draw_texture_rect(_candidate_texs[i], map_r, false)
				else:
					_draw_candidate_map_placeholder(map_r, i, f)
				if sel:
					M.draw_led(self, Vector2(face.end.x - 10.0, face.position.y + 4.0), true)
				if show_lbl:
					M.draw_text(self, f, Vector2(face.position.x + 2.0, M.text_baseline_y(face.end.y - lbl_band, lbl_band, 12)), M.fit_text_px(lnm, face.size.x - 4.0, 12), HORIZONTAL_ALIGNMENT_CENTER, face.size.x - 4.0, 12, M.COL_ON_INK if sel else M.COL_INK_DEEP)
			else:
				if sel:
					M.draw_led(self, Vector2(face.end.x - 14.0, face.position.y + 8.0), true)
				var msz_h := maxf(10.0, face.size.y - 8.0)
				var msz_w := minf(roundf(msz_h * 112.0 / 96.0), minf(face.size.x - 68.0, floorf(face.size.x * 0.52)))
				msz_h = roundf(msz_w * 96.0 / 112.0)
				var map_frame := Rect2(roundf(face.position.x + 7.0), roundf(face.position.y + (face.size.y - msz_h) * 0.5), msz_w, msz_h)
				M.draw_lcd_screen(self, map_frame, true, false)
				if i < _candidate_texs.size() and _candidate_texs[i] != null:
					draw_texture_rect(_candidate_texs[i], Rect2(map_frame.position + Vector2(3.0, 3.0), map_frame.size - Vector2(6.0, 6.0)), false)
				else:
					_draw_candidate_map_placeholder(Rect2(map_frame.position + Vector2(3.0, 3.0), map_frame.size - Vector2(6.0, 6.0)), i, f)
				var tx := roundf(map_frame.end.x + 10.0)
				var tw_avail := maxf(32.0, face.end.x - tx - 8.0)
				if face.size.y < 62.0 or tw_avail < 64.0:
					M.draw_text(self, f, Vector2(tx - 4.0, M.text_baseline_y(face.position.y, face.size.y, 12)), lnm.left(4), HORIZONTAL_ALIGNMENT_LEFT, tw_avail + 8.0, 12, M.COL_INK_DEEP)
					continue
				var bio_tag := "林间湖区" if chosen_lake else "海岸群岛"
				var sy0 := roundf(face.position.y + (face.size.y - 52.0) * 0.5)
				M.draw_text(self, f, Vector2(tx, M.text_baseline_y(sy0, 14.0, 12)), "方案 %d" % (i + 1), HORIZONTAL_ALIGNMENT_LEFT, tw_avail, 12, Color("#245234") if sel else M.COL_SCREEN_DIM)
				M.draw_text(self, f, Vector2(tx, M.text_baseline_y(sy0 + 18.0, 16.0, 12)), M.fit_text_px(lnm, tw_avail, 12), HORIZONTAL_ALIGNMENT_LEFT, tw_avail, 12, M.COL_ON_INK if sel else M.COL_INK_DEEP)
				M.draw_text(self, f, Vector2(tx, M.text_baseline_y(sy0 + 38.0, 14.0, 12)), M.fit_text_px(bio_tag, tw_avail, 12), HORIZONTAL_ALIGNMENT_LEFT, tw_avail, 12, Color("#245234") if sel else M.COL_ACCENT_TEXT)

	elif step == 4:
		var cur_m := _current_real_month()
		var sinfo := _season_info_for(cur_m, chosen_hemisphere)
		var hemi_zh := "南半球" if chosen_hemisphere == "south" else "北半球"
		var isl_disp := get_chosen_island_name()
		var dest_s := "%s · %s" % [isl_disp, "湖区" if chosen_lake else "海岛"]
		var partner_disp := chosen_partner_name.strip_edges()
		if partner_disp.is_empty():
			partner_disp = IsleOnboardingScript.DEFAULT_PARTNER_NAME
		var summary_rows: Array[Dictionary] = [
			{"icon": "water" if chosen_lake else "map", "label": "家园名称", "val": dest_s},
			{"icon": "passport", "label": "常驻居民", "val": "%s（%d月%d日）" % [chosen_name, chosen_birth_month, chosen_birth_day]},
			{"icon": "users", "label": "同行搭档", "val": partner_disp},
			{"icon": String(sinfo["icon"]), "label": "半球季节", "val": "%s · %d月%s" % [hemi_zh, cur_m, String(sinfo["tag"])]},
			{"icon": "compass", "label": "地形布局", "val": "方案 %d · %s" % [chosen_layout + 1, "湖区水系" if chosen_lake else "海湾地貌"]},
		]
		var stub_box: Rect2
		if is_right_docked:
			var lp4 := 8.0 if is_ultra else (10.0 if _is_compact else 12.0)
			stub_box = Rect2(roundf(_lcd_rect.position.x + lp4), roundf(_lcd_rect.position.y + lp4), roundf(_lcd_rect.size.x - lp4 * 2.0), maxf(80.0, roundf(_studio_rect.position.y - _lcd_rect.position.y - lp4 - 6.0)))
		else:
			var port_r := _step0_port_rect
			var py0 := port_r.position.y
			M.draw_lcd_screen(self, port_r, false, true)
			if not _use_live_fitting_stage():
				var port_tex := _get_starter_avatar_tex(chosen_preset)
				var partner_tex4 := _get_active_partner_tex()
				var ped_w := roundf(port_r.size.x * 0.78)
				M._draw_round_box(self, Rect2(roundf(port_r.position.x + (port_r.size.x - ped_w) * 0.5), port_r.end.y - 18.0, ped_w, 9.0), Color("#E6DFCE"), Color(0, 0, 0, 0), 0, 4)
				var half_w := floorf((port_r.size.x - 10.0) * 0.5)
				if port_tex != null:
					M.draw_pixel_thumb(self, port_tex, Rect2(port_r.position.x + 5.0, port_r.position.y + 8.0, half_w, port_r.size.y - 20.0))
				if partner_tex4 != null:
					M.draw_pixel_thumb(self, partner_tex4, Rect2(port_r.position.x + 5.0 + half_w, port_r.position.y + 8.0, half_w, port_r.size.y - 20.0))
			var sx := roundf(port_r.end.x + (14.0 if is_desk else 10.0))
			var sw := roundf(cx + cw - pad - sx)
			var sh := roundf(_studio_rect.end.y - py0)
			stub_box = Rect2(sx, roundf(py0), sw, sh)
			M.draw_cozy_card(self, stub_box, Color("#FBF9F0"), Color("#D2C7B0"), Color("#E2D9C6"), 4.0)

		M.draw_icon_keycap(
			self,
			_studio_rect,
			"" if _studio_rect.size.x < 96.0 else "palette",
			"角色自定义",
			"normal",
			_kstate.is_pressed("studio"),
			_kstate.is_hovered("studio")
		)

		var row_gap4 := 4.0 if (is_right_docked and not is_ultra) else 2.0
		var rh := floorf((stub_box.size.y - float(summary_rows.size() - 1) * row_gap4) / float(summary_rows.size()))
		for i in range(summary_rows.size()):
			var rd := summary_rows[i]
			var ry := roundf(stub_box.position.y + float(i) * (rh + row_gap4))
			if is_right_docked:
				draw_rect(Rect2(stub_box.position.x, ry, stub_box.size.x, rh), Color("#F2ECE0"), true)
				draw_rect(Rect2(stub_box.position.x, ry + rh - 1.0, stub_box.size.x, 1.0), Color("#DED6C3"), true)
			var ic := M.get_duotone_icon(String(rd["icon"]), 12, false)
			var tx := stub_box.position.x + (6.0 if is_ultra else 10.0)
			if ic != null and stub_box.size.x >= 210.0:
				draw_texture(ic, Vector2(tx, roundf(ry + (rh - 12.0) * 0.5)))
				tx += 16.0
			var ty := M.text_baseline_y(ry, rh, 12)
			var lbl_s := String(rd["label"])
			M.draw_text(self, f, Vector2(tx, ty), lbl_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
			var vx := tx + 56.0
			M.draw_text(self, f, Vector2(vx, ty), M.fit_text_px(String(rd["val"]), maxf(40.0, stub_box.end.x - vx - 6.0), 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
			if not is_right_docked and i < summary_rows.size() - 1:
				M.draw_hairline(self, stub_box.position.x + 10.0, ry + rh, stub_box.size.x - 20.0, false, Color("#E3DCC9"))

	if mode == "checkin" and _step_settle_px != 0:
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	if not feedback_text.is_empty() and _feedback_rect.has_area():
		var fb_bg := Color("#FBE8E2") if feedback_is_error else Color("#EAF5EA")
		var fb_bd := Color("#D46A4E") if feedback_is_error else Color("#6FA87A")
		var fb_fg := Color("#8C2F1C") if feedback_is_error else M.COL_INK_DEEP
		M._draw_round_box(self, _feedback_rect, fb_bg, fb_bd, 1, 5)
		var fitted_fb := M.fit_text_px(feedback_text, maxf(40.0, _feedback_rect.size.x - 14.0), 12)
		M.draw_text(self, f, Vector2(_feedback_rect.position.x + 7.0, M.text_baseline_y(_feedback_rect.position.y, _feedback_rect.size.y, 12)), fitted_fb, HORIZONTAL_ALIGNMENT_CENTER, _feedback_rect.size.x - 14.0, 12, fb_fg)


func _draw_stepper_key(f: Font, r: Rect2, glyph: String, tag: String) -> void:
	var face := M.draw_keycap(self, r, "normal", _kstate.is_pressed(tag), _kstate.is_hovered(tag))
	var ty := M.text_baseline_y(face.position.y, face.size.y, 12)
	M.draw_text(self, f, Vector2(face.position.x, ty), glyph, HORIZONTAL_ALIGNMENT_CENTER, face.size.x, 12, M.COL_INK_DEEP)


func _draw_candidate_map_placeholder(r: Rect2, layout_idx: int, _f: Font) -> void:
	## Instant stylized terrain silhouette shown for the few frames while background minimap
	## thumbnails bake, avoiding empty "···" beige boxes on step 3.
	if r.size.x <= 2.0 or r.size.y <= 2.0:
		return
	var sea_col := Color("#83C5C6") if not chosen_lake else Color("#8BC4A6")
	var land_col := Color("#B8D79C") if not chosen_lake else Color("#C8DC9E")
	var sand_col := Color("#EFE0B7") if not chosen_lake else Color("#95CFE0")
	var water_col := Color("#6EB3C4")
	draw_rect(r, sea_col, true)
	var px := r.position.x
	var py := r.position.y
	var pw := r.size.x
	var ph := r.size.y
	var pad_x := maxf(3.0, roundf(pw * 0.10))
	var pad_y := maxf(3.0, roundf(ph * 0.11))
	var core := Rect2(px + pad_x, py + pad_y, maxf(4.0, pw - pad_x * 2.0), maxf(4.0, ph - pad_y * 2.0))
	if chosen_lake:
		# Meadow basin + distinct stylized lake contour per layout index (0..5)
		draw_rect(core.grow(1.0), land_col, true)
		var l_w := roundf(core.size.x * (0.52 + float(layout_idx % 3) * 0.08))
		var l_h := roundf(core.size.y * (0.42 + float((layout_idx + 1) % 3) * 0.07))
		var l_ox := roundf(core.position.x + (core.size.x - l_w) * (0.32 + float(layout_idx % 2) * 0.34))
		var l_oy := roundf(core.position.y + (core.size.y - l_h) * (0.28 + float((layout_idx / 2) % 2) * 0.24))
		M._draw_round_box(self, Rect2(l_ox, l_oy, l_w, l_h), water_col, sand_col, 1, 6)
		if layout_idx >= 3:
			var isl_w := maxf(4.0, roundf(l_w * 0.34))
			var isl_h := maxf(4.0, roundf(l_h * 0.36))
			M._draw_round_box(self, Rect2(roundf(l_ox + (l_w - isl_w) * 0.5), roundf(l_oy + (l_h - isl_h) * 0.5), isl_w, isl_h), land_col, Color("#DFD4AE"), 1, 3)
	else:
		# Sand rim + green island body + distinct river cut per layout index (0..5)
		M._draw_round_box(self, core, sand_col, Color("#73B4B8"), 1, 6)
		var green_r := core.grow(-maxf(2.0, roundf(minf(pw, ph) * 0.06)))
		if green_r.size.x > 2.0 and green_r.size.y > 2.0:
			M._draw_round_box(self, green_r, land_col, Color("#99BF80"), 1, 4)
			var rv_x := roundf(green_r.position.x + green_r.size.x * (0.30 + float(layout_idx % 3) * 0.20))
			var rv_y := roundf(green_r.position.y + green_r.size.y * (0.28 + float((layout_idx / 2) % 2) * 0.24))
			var rw := maxf(2.0, roundf(pw * 0.06))
			draw_rect(Rect2(rv_x, green_r.position.y, rw, green_r.size.y), water_col, true)
			if layout_idx % 2 == 1:
				draw_rect(Rect2(green_r.position.x, rv_y, rv_x - green_r.position.x + rw, rw), water_col, true)
			else:
				draw_rect(Rect2(rv_x, rv_y, green_r.end.x - rv_x, rw), water_col, true)
	# Subtle warm shimmer band indicating background map bake is actively running
	var pulse := 0.5 + 0.5 * sin(_anim_t * 4.2 + float(layout_idx) * 0.7)
	var shim_w := maxf(6.0, roundf(pw * 0.28))
	var shim_x := roundf(px + (pw - shim_w) * pulse)
	draw_rect(Rect2(shim_x, py + ph - 3.0, shim_w, 2.0), Color(0.99, 0.96, 0.87, 0.55), true)


func _q3(v: float) -> float:
	return floorf(v / 3.0) * 3.0


func _draw_pixel_cloud(x: float, y: float, w: float, h: float) -> void:
	var g := 3.0
	draw_rect(Rect2(x, y + g, w, h - g), Color("#FFF9EE"), true)
	draw_rect(Rect2(x + g * 3.0, y - g, w - g * 6.0, g * 3.0), Color("#FFF9EE"), true)
	draw_rect(Rect2(x + g, y + h - g, w - g * 2.0, g), Color("#E6D3BC"), true)


func _draw_live_harbor_framing_veil() -> void:
	var vs := size
	var top_band_h := roundf(clampf(vs.y * 0.11, 36.0, 84.0))
	var bot_band_h := roundf(clampf(vs.y * 0.10, 32.0, 72.0))
	var steps := 6
	for i in range(steps):
		var t0 := float(i) / float(steps)
		var t1 := float(i + 1) / float(steps)
		var fade := pow(1.0 - t0, 1.65)
		var y0 := roundf(top_band_h * t0)
		var y1 := roundf(top_band_h * t1)
		if y1 > y0:
			draw_rect(Rect2(0.0, y0, vs.x, y1 - y0), Color(0.99, 0.94, 0.83, 0.14 * fade), true)
		var by0 := roundf(vs.y - bot_band_h * t1)
		var by1 := roundf(vs.y - bot_band_h * t0)
		if by1 > by0:
			draw_rect(Rect2(0.0, by0, vs.x, by1 - by0), Color(0.14, 0.24, 0.30, 0.16 * fade), true)

	M._draw_round_box(self, _card_rect.grow(10.0), Color(0.16, 0.20, 0.22, 0.055), Color(0.16, 0.20, 0.22, 0.0), 0, 26)
	M._draw_round_box(self, _card_rect.grow(6.0), Color(0.17, 0.19, 0.20, 0.085), Color(0.17, 0.19, 0.20, 0.0), 0, 20)
	M._draw_round_box(self, _card_rect.grow(3.0), Color(0.18, 0.17, 0.16, 0.12), Color(0.18, 0.17, 0.16, 0.0), 0, 15)


func _draw_sea_crossing_backdrop() -> void:
	var vs := size
	var g := 3.0
	var hy := _q3(vs.y * 0.40)
	var sand_y := _q3(vs.y * 0.88)

	var sky_cols := [Color("#CFE6EC"), Color("#DFECE4"), Color("#F3E6CC"), Color("#F7DAB6"), Color("#FAD0A6")]
	var band_h := _q3(hy / float(sky_cols.size()))
	for si in range(sky_cols.size()):
		var y0 := float(si) * band_h
		var y1 := hy if si == sky_cols.size() - 1 else float(si + 1) * band_h
		draw_rect(Rect2(0.0, y0, vs.x, maxf(g, y1 - y0)), sky_cols[si], true)

	var sun_x := _q3(vs.x * 0.17)
	var sun_y := _q3(hy * 0.48)
	draw_rect(Rect2(sun_x - g * 9.0, sun_y - g * 6.0, g * 18.0, g * 12.0), Color(1.0, 0.95, 0.82, 0.45), true)
	draw_rect(Rect2(sun_x - g * 6.0, sun_y - g * 4.0, g * 12.0, g * 8.0), Color("#FDECC8"), true)
	draw_rect(Rect2(sun_x - g * 4.0, sun_y - g * 3.0, g * 8.0, g * 6.0), Color("#FFF8E6"), true)

	var c1x := _q3(fposmod(vs.x * 0.12 + _anim_t * 4.2, vs.x + 150.0) - 75.0)
	_draw_pixel_cloud(c1x, _q3(hy * 0.20), g * 26.0, g * 7.0)
	var c2x := _q3(fposmod(vs.x * 0.72 + _anim_t * 2.6, vs.x + 180.0) - 90.0)
	_draw_pixel_cloud(c2x, _q3(hy * 0.42), g * 32.0, g * 8.0)
	for bi in range(3):
		var bx := _q3(vs.x * (0.24 + float(bi) * 0.045) + sin(_anim_t * 0.9 + float(bi)) * g * 3.0)
		var by := _q3(hy * (0.28 + float(bi % 2) * 0.07))
		var flap := g if int(floor(_anim_t * 3.2 + float(bi))) % 2 == 0 else 0.0
		draw_rect(Rect2(bx - g * 2.0, by + flap, g * 2.0, g), Color("#6C7D84"), true)
		draw_rect(Rect2(bx, by, g, g), Color("#55666E"), true)
		draw_rect(Rect2(bx + g, by + flap, g * 2.0, g), Color("#6C7D84"), true)

	var lx := _q3(vs.x * 0.06)
	draw_rect(Rect2(lx, hy - g * 4.0, g * 34.0, g * 4.0), Color("#6E948C"), true)
	draw_rect(Rect2(lx + g * 4.0, hy - g * 7.0, g * 22.0, g * 3.0), Color("#7FA398"), true)
	var tw_x := lx + g * 12.0
	draw_rect(Rect2(tw_x, hy - g * 17.0, g * 4.0, g * 10.0), Color("#FAF3E3"), true)
	draw_rect(Rect2(tw_x, hy - g * 14.0, g * 4.0, g * 3.0), Color("#DE6E4B"), true)
	draw_rect(Rect2(tw_x - g, hy - g * 19.0, g * 6.0, g * 2.0), Color("#4A5D66"), true)
	draw_rect(Rect2(tw_x + g, hy - g * 18.0, g * 2.0, g * 2.0), Color("#FFE89E"), true)

	var rx0 := _q3(vs.x * 0.74)
	draw_rect(Rect2(rx0, hy - g * 5.0, g * 38.0, g * 5.0), Color("#6A9088"), true)
	draw_rect(Rect2(rx0 + g * 6.0, hy - g * 9.0, g * 24.0, g * 4.0), Color("#7CA296"), true)
	draw_rect(Rect2(rx0 + g * 11.0, hy - g * 12.0, g * 13.0, g * 3.0), Color("#8EB1A2"), true)

	var sea_h := maxf(g * 6.0, sand_y - hy)
	var sea_cols := [Color("#9AD4CE"), Color("#7EC2C8"), Color("#63ACC0"), Color("#4E96B2"), Color("#3F81A0")]
	var sb_h := _q3(sea_h / float(sea_cols.size()))
	for wi in range(sea_cols.size()):
		var wy0 := hy + float(wi) * sb_h
		var wy1 := sand_y if wi == sea_cols.size() - 1 else (hy + float(wi + 1) * sb_h)
		draw_rect(Rect2(0.0, wy0, vs.x, maxf(g, wy1 - wy0)), sea_cols[wi], true)

	var boat_x := _q3(vs.x * 0.83 + sin(_anim_t * 0.55) * g * 4.0)
	var boat_y := _q3(hy + sea_h * 0.24 + sin(_anim_t * 1.7) * g)
	draw_rect(Rect2(boat_x, boat_y, g * 9.0, g * 2.0), Color("#8C5A3C"), true)
	draw_rect(Rect2(boat_x + g * 4.0, boat_y - g * 8.0, g, g * 8.0), Color("#6A4530"), true)
	draw_rect(Rect2(boat_x + g * 5.0, boat_y - g * 7.0, g * 4.0, g * 6.0), Color("#FAF5E8"), true)
	draw_rect(Rect2(boat_x + g * 2.0, boat_y - g * 5.0, g * 2.0, g * 4.0), Color("#F08A62"), true)

	var row_step := g * 4.0
	var row_i := 0
	var ry := hy + g * 2.0
	while ry < sand_y - g * 2.0:
		var count_bars := 6 if (row_i % 2 == 0) else 5
		for bi in range(count_bars):
			var frac := (float(bi) + 0.35 + 0.16 * sin(float(row_i) * 2.1 + float(bi) * 1.7)) / float(count_bars)
			var drift := sin(_anim_t * 1.5 + float(row_i) * 1.9 + float(bi) * 2.3) * g * 4.0
			var bx := _q3(frac * vs.x + drift)
			var bw := g * (5.0 + float((row_i + bi) % 4) * 3.0)
			var gc := Color("#FFF6DF") if ((row_i + bi) % 3 == 0) else Color("#B4E5E6")
			draw_rect(Rect2(bx, _q3(ry), bw, g), gc, true)
		ry += row_step
		row_i += 1

	draw_rect(Rect2(0.0, sand_y, vs.x, vs.y - sand_y), Color("#E8D6B5"), true)
	var wave_shift := _q3(sin(_anim_t * 1.8) * g)
	draw_rect(Rect2(0.0, sand_y - g * 2.0 + wave_shift, vs.x, g), Color("#B8E6E6"), true)
	draw_rect(Rect2(0.0, sand_y - g + wave_shift, vs.x, g * 2.0), Color("#FAF5E8"), true)
	var sx := g * 4.0
	var idx := 0
	while sx < vs.x - g * 4.0:
		var sy := sand_y + g * (3.0 + float((idx * 5) % 4))
		if sy < vs.y - g:
			draw_rect(Rect2(_q3(sx), _q3(sy), g * 2.0, g), Color("#D4C09F"), true)
		sx += g * 14.0
		idx += 1
