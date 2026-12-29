extends Control
class_name IsleOnboardingUi
## Tactile Warm-Cream Boarding Pass (`出发船票`) over the Live 3D HD-2D Arrival Diorama:
##   Step 0: Player Name, Birthday Steppers (月/日), Live 3D Voxel Starter Portrait & "角色自定义" Studio shortcut
##   Step 1: Partner Preset Picker (7 3D Voxel Presets in centered 4+3 grid + editable Partner Name + "搭档自定义")
##   Step 2: Hemisphere & Real-Calendar Dynamic Season Preview (`ValleyWeatherModel.season_for_month` + live 3D season shift)
##   Step 3: Choose Biome (海岛 / 湖区) & 1 of 6 live-generated 112x96 Home Maps (recessed LCD minimap cards)
##   Step 4: Boarding Pass Confirmation Stub (live 3D duo portrait + route manifest) -> Depart!
## Verified across 1320x828 (660x414), 1280x720 (640x360), 800x500, and 540x360.

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const MBtn = preload("res://scripts/isle/ui/isle_millennium_button.gd")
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

const CHECKIN_STEP_COUNT: int = 5
const LAST_CHECKIN_STEP: int = 4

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
var can_return_to_saves: bool = false
var dev_free_wardrobe: bool = false

const CANDIDATE_SLICE_USEC := 3200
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
var _item_rects: Array[Rect2] = []
var _bday_rects: Dictionary = {} # "m_minus", "m_plus", "d_minus", "d_plus"
var _studio_rect: Rect2 = Rect2()
var _reset_avatar_rect: Rect2 = Rect2()
var _step0_port_rect: Rect2 = Rect2()
var _partner_port_rect: Rect2 = Rect2()
var _partner_studio_rect: Rect2 = Rect2()
var _reset_partner_rect: Rect2 = Rect2()
var _dev_wardrobe_rect: Rect2 = Rect2()
var _ui_tier: int = M.TIER_DESKTOP
var _is_compact: bool = false
var _anim_t: float = 0.0
var _kstate: M.KeycapState = M.KeycapState.new()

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
	_name_edit.placeholder_text = "称呼"
	_name_edit.add_theme_font_override("font", ValleyPocketUiTheme.get_pixel_font())
	_name_edit.add_theme_font_size_override("font_size", 12)
	_name_edit.add_theme_color_override("font_color", M.COL_SCREEN_INK)
	_name_edit.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_name_edit.add_theme_stylebox_override("normal", M.make_pixel_input_style(false, M.COL_SCREEN, 10, 4))
	_name_edit.add_theme_stylebox_override("focus", M.make_pixel_input_style(true, M.COL_SCREEN, 10, 4))
	_name_edit.text_changed.connect(func(t: String) -> void:
		chosen_name = t
	)
	add_child(_name_edit)

	_partner_name_edit = LineEdit.new()
	_partner_name_edit.max_length = 12
	_partner_name_edit.placeholder_text = IsleOnboardingScript.DEFAULT_PARTNER_NAME
	_partner_name_edit.add_theme_font_override("font", ValleyPocketUiTheme.get_pixel_font())
	_partner_name_edit.add_theme_font_size_override("font_size", 12)
	_partner_name_edit.add_theme_color_override("font_color", M.COL_SCREEN_INK)
	_partner_name_edit.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_partner_name_edit.add_theme_stylebox_override("normal", M.make_pixel_input_style(false, M.COL_SCREEN, 10, 4))
	_partner_name_edit.add_theme_stylebox_override("focus", M.make_pixel_input_style(true, M.COL_SCREEN, 10, 4))
	_partner_name_edit.text_changed.connect(func(t: String) -> void:
		chosen_partner_name = t
	)
	_partner_name_edit.visible = false
	add_child(_partner_name_edit)

	_island_name_edit = LineEdit.new()
	_island_name_edit.max_length = 12
	_island_name_edit.placeholder_text = "输入家园名称"
	_island_name_edit.add_theme_font_override("font", ValleyPocketUiTheme.get_pixel_font())
	_island_name_edit.add_theme_font_size_override("font_size", 12)
	_island_name_edit.add_theme_color_override("font_color", M.COL_SCREEN_INK)
	_island_name_edit.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_island_name_edit.add_theme_stylebox_override("normal", M.make_pixel_input_style(false, M.COL_SCREEN, 10, 4))
	_island_name_edit.add_theme_stylebox_override("focus", M.make_pixel_input_style(true, M.COL_SCREEN, 10, 4))
	_island_name_edit.text_changed.connect(func(t: String) -> void:
		if _updating_island_name_edit:
			return
		chosen_island_name = t
		_island_name_custom = not t.strip_edges().is_empty()
		queue_redraw()
	)
	_island_name_edit.visible = false
	add_child(_island_name_edit)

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


func _sync_process_state() -> void:
	var animate := not use_live_3d_backdrop and DisplayServer.get_name() != "headless"
	set_process(visible and mode == "checkin" and (animate or _has_candidate_work()))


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
		_params[i].display_label = LABELS[i][OPTIONS[i].find(gen_params[PARAM_KEYS[i]])]
		_params[i].queue_redraw()
	_region_btn.display_label = "地貌:湖区" if chosen_lake else "地貌:海岛"
	_region_btn.icon_name = "sun" if chosen_lake else "water"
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
	_island_name_edit.placeholder_text = "留空默认「%s」" % def_nm
	if _island_name_custom:
		return
	_updating_island_name_edit = true
	_island_name_edit.text = def_nm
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
	if _candidate_jobs.has(idx):
		_candidate_jobs[idx].advance(CANDIDATE_SLICE_USEC)
	else:
		var budget := Budget.new()
		_candidate_jobs[idx] = budget
		budget.advance(CANDIDATE_SLICE_USEC)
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
		_next_btn.display_label = "准备中" if waiting else "启程出发"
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
	if visible:
		_sync_controls()
		queue_redraw()


func set_custom_player_preview(tex: Texture2D, recipe: Dictionary = {}) -> void:
	custom_player_preview_tex = tex
	if not recipe.is_empty():
		custom_player_recipe = recipe.duplicate(true)
	_pending_stage_reaction = "outfit"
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


func open_checkin() -> void:
	_release_candidates()
	_ensure_controls()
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
	visible = true
	_layout_dirty = true
	_sync_controls()
	_sync_process_state()
	checkin_opened.emit()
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
	_release_candidates()
	var was_checkin := (mode == "checkin")
	mode = "none"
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
			_sync_process_state()
			_kstate.reset(self)
			ValleyPocketUiTheme.play_sfx("tab", self)
			_sync_controls()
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
			_kstate.reset(self)
			if step == 3:
				_sync_island_name_edit()
			_ensure_candidate_minimaps()
			ValleyPocketUiTheme.play_sfx("confirm", self)
			_layout_dirty = true
			_sync_controls()
			queue_redraw()
		elif not _next_btn.disabled:
			ValleyPocketUiTheme.play_sfx("success", self)
			checkin_completed.emit(chosen_name, chosen_preset, chosen_hemisphere, chosen_layout)


static func _rects_overlap(a: Rect2, b: Rect2) -> bool:
	if a.size.x <= 0.5 or a.size.y <= 0.5 or b.size.x <= 0.5 or b.size.y <= 0.5:
		return false
	return a.grow(-0.5).intersects(b.grow(-0.5))


func get_layout_audit() -> Dictionary:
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
	for i in range(interactive.size()):
		for j in range(i + 1, interactive.size()):
			if _rects_overlap(interactive[i], interactive[j]):
				internal_overlaps += 1
	return {
		"compact": _is_compact,
		"mode": mode,
		"step": step,
		"overflow": overflow,
		"internal_overlaps": internal_overlaps,
		"card_rect": _card_rect,
	}


func _sync_controls() -> void:
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	_ui_tier = M.ui_tier(vs)
	_is_compact = (_ui_tier != M.TIER_DESKTOP)
	var is_desk := (_ui_tier == M.TIER_DESKTOP)
	var is_tiny := (_ui_tier == M.TIER_TINY)
	var is_wide_raw := (vs.x >= 780.0 and vs.y >= 480.0)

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
	_name_edit.visible = (mode == "naming") or (mode == "checkin" and step == 0)
	if _partner_name_edit != null:
		_partner_name_edit.visible = (mode == "checkin" and step == 1)
	if _island_name_edit != null:
		_island_name_edit.visible = (mode == "checkin" and step == 3)
	_bday_rects.clear()
	_studio_rect = Rect2()
	_reset_avatar_rect = Rect2()
	_step0_port_rect = Rect2()
	_partner_port_rect = Rect2()
	_partner_studio_rect = Rect2()
	_reset_partner_rect = Rect2()
	_dev_wardrobe_rect = Rect2()
	_item_rects.clear()

	var hdr_h := 46.0 if is_wide_raw else (42.0 if is_desk else 38.0)
	var stub_y := cy + hdr_h
	var btn_h := 32.0 if is_wide_raw else (30.0 if is_desk else 28.0)
	var btn_y := roundf(cy + ch - pad - btn_h)

	if mode == "naming":
		var edit_h := 32.0
		var edit_y := roundf(stub_y + (btn_y - stub_y - edit_h) * 0.5 + 4.0)
		_name_edit.position = Vector2(roundf(cx + pad), edit_y)
		_name_edit.size = Vector2(roundf(cw - pad * 2.0), edit_h)
	elif mode == "checkin":
		if step == 0:
			var body_top := roundf(stub_y + (14.0 if is_desk else 10.0))
			var body_bot := roundf(btn_y - (12.0 if is_desk else 10.0))
			var port_sz := 142.0 if is_wide_raw else (124.0 if is_desk else 112.0)
			var st_h := 30.0 if is_desk else 28.0
			var st_gap := 10.0 if is_desk else 8.0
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
			var form_y0 := roundf(_step0_port_rect.position.y + (_step0_port_rect.size.y - form_h) * 0.5)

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
		elif step == 1:
			var body_top1 := roundf(stub_y + (12.0 if is_desk else 9.0))
			var body_bot1 := roundf(btn_y - (10.0 if is_desk else 8.0))
			var left_w := 148.0 if is_wide_raw else (136.0 if is_desk else 122.0)
			var port_h := 134.0 if is_wide_raw else (120.0 if is_desk else 104.0)
			var lbl_h := 22.0 if is_desk else 20.0
			var edit_h1 := 28.0 if is_wide_raw else (26.0 if is_desk else 25.0)
			var st_h1 := 28.0 if is_wide_raw else (26.0 if is_desk else 25.0)
			var gap_sm := 8.0 if is_desk else 6.0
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
			var grid_top := roundf(body_top1 + 17.0)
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
			var st_h := 30.0 if is_desk else 28.0
			var st_gap := 10.0 if is_desk else 8.0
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
	_sync_region_button_label()
	if mode == "checkin":
		var dev_w := 148.0 if is_desk else (112.0 if is_tight_footer else 130.0)
		if step == 3:
			reg_w = _params[0].size.x
			_region_btn.position = Vector2(cx + pad, _params[0].position.y)
			_dev_wardrobe_rect = Rect2(roundf(cx + (cw - dev_w) * 0.5), btn_y, dev_w, btn_h)
		else:
			var has_back := (step > 0 or can_return_to_saves)
			var mid_left_o := cx + pad + (back_w + f_gap if has_back else 0.0)
			var mid_right_o := cx + cw - pad - next_w - f_gap
			var mid_avail_o := maxf(0.0, mid_right_o - mid_left_o)
			dev_w = minf(dev_w, floorf(mid_avail_o))
			_region_btn.position = Vector2(roundf(cx + (cw - reg_w) * 0.5), btn_y)
			_dev_wardrobe_rect = Rect2(roundf(mid_left_o + maxf(0.0, (mid_avail_o - dev_w) * 0.5)), btn_y, dev_w, btn_h)
	else:
		_region_btn.position = Vector2(roundf(cx + (cw - reg_w) * 0.5), btn_y)
		_dev_wardrobe_rect = Rect2()
	_region_btn.set_key_size(Vector2(reg_w, 24))
	_back_btn.visible = (mode == "checkin" and (step > 0 or can_return_to_saves))
	_back_btn.display_label = "选档页" if (mode == "checkin" and step == 0 and can_return_to_saves) else "上一步"
	_back_btn.set_key_size(Vector2(back_w, btn_h))
	_back_btn.position = Vector2(roundf(cx + pad), btn_y)
	_back_btn.queue_redraw()

	_sync_departure_button()
	_next_btn.icon_name = "check" if (mode == "naming" or step == LAST_CHECKIN_STEP) else "chevron_right"
	_next_btn.set_key_size(Vector2(next_w, btn_h))
	_next_btn.position = Vector2(roundf(cx + cw - pad - next_w), btn_y)
	_sync_fitting_stage()
	_layout_dirty = false
	_layout_vp_size = vs


func _process(delta: float) -> void:
	if not visible or mode != "checkin":
		set_process(false)
		return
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


func _draw_dashed_stub_rule(x0: float, y: float, w: float) -> void:
	var x := roundf(x0)
	var ry := roundf(y)
	var x_end := x + w
	while x < x_end:
		draw_rect(Rect2(x, ry, minf(6.0, x_end - x), 2.0), Color("#D6CEB8"), true)
		x += 10.0
	var notch_col := Color(0.24, 0.32, 0.35, 0.56) if (mode == "checkin" and use_live_3d_backdrop) else (Color("#7CB8BE") if mode == "checkin" else Color("#5A544A"))
	M._draw_round_box(self, Rect2(_card_rect.position.x - 4.0, ry - 4.0, 10.0, 10.0), notch_col, Color("#6E6050"), 1, 5)
	M._draw_round_box(self, Rect2(_card_rect.end.x - 6.0, ry - 4.0, 10.0, 10.0), notch_col, Color("#6E6050"), 1, 5)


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

	# Warm Cream Boarding Pass Card
	M.draw_chassis(self, _card_rect, true, Color("#FAF5E8"))
	var is_desk := (_ui_tier == M.TIER_DESKTOP)
	var is_wide_raw := (size.x >= 780.0 and size.y >= 480.0)
	var pad := 18.0 if is_wide_raw else (14.0 if is_desk else 12.0)
	var cx := _card_rect.position.x
	var cy := _card_rect.position.y
	var cw := _card_rect.size.x
	var hdr_band_h := 46.0 if is_wide_raw else (42.0 if is_desk else 38.0)
	var stub_y := cy + hdr_band_h

	# Top-left ticket icon + Title
	var hx := roundf(cx + pad)
	var t_ic := M.get_duotone_icon("ticket" if mode == "checkin" else "fire", 12, false)
	if t_ic != null:
		draw_texture(t_ic, Vector2(hx, roundf(cy + (hdr_band_h - 12.0) * 0.5)))
		hx += 18.0
	var step_titles: PackedStringArray = PackedStringArray(["出发船票 · 旅客登记", "出发船票 · 选择搭档", "出发船票 · 选择半球", "出发船票 · 地形与命名", "出发船票 · 启程确认"])
	var title: String = step_titles[clampi(step, 0, LAST_CHECKIN_STEP)] if mode == "checkin" else "家园命名"
	if cw < 460.0 and mode == "checkin":
		title = "出发船票"
	M.draw_text(self, f, Vector2(hx, M.text_baseline_y(cy, hdr_band_h, 12)), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, is_desk)

	# Top-right stamp + step progress pips (or biome tag on Step 3)
	var st_h := 22.0 if is_desk else 20.0
	var badge_y := roundf(cy + (hdr_band_h - st_h) * 0.5)
	var right_x := roundf(cx + cw - pad)
	if mode == "checkin":
		# 5-pip tactile Nintendo step indicator
		var pip_w := 68.0
		var pip_r := Rect2(right_x - pip_w, badge_y, pip_w, st_h)
		M._draw_round_box(self, pip_r, Color("#EFE8D6"), Color("#CFC5B0"), 1, 8)
		for pi in range(CHECKIN_STEP_COUNT):
			var px_i := pip_r.position.x + 8.0 + float(pi) * 11.0
			var py_i := roundf(pip_r.position.y + (st_h - 6.0) * 0.5)
			if pi == step:
				M._draw_round_box(self, Rect2(px_i - 1.0, py_i - 1.0, 8.0, 8.0), M.COL_HOT, Color("#8D3E20"), 1, 3)
			elif pi < step:
				M._draw_round_box(self, Rect2(px_i, py_i, 6.0, 6.0), M.COL_METER, Color("#376E48"), 1, 2)
			else:
				M._draw_round_box(self, Rect2(px_i, py_i, 6.0, 6.0), Color("#D8D0BE"), Color("#B4AA94"), 1, 2)
		right_x = pip_r.position.x - 6.0

		if step == 3:
			var bio_s := "湖区" if chosen_lake else "海岛"
			var bio_w := roundf(M.measure_text_px(bio_s, 12) + 46.0)
			var bio_r := Rect2(right_x - bio_w, badge_y, bio_w, st_h)
			M.draw_badge_pill(self, bio_r, "water" if chosen_lake else "sun", bio_s, Color("#EBF5F2") if chosen_lake else Color("#FDF5DF"), Color("#7DB5A8") if chosen_lake else Color("#DEC27A"), Color("#2E645A") if chosen_lake else Color("#7A591E"))
			right_x = bio_r.position.x - 6.0
		else:
			var stamp_txt := "NO.01"
			var st_w := roundf(M.measure_text_px(stamp_txt, 12) + 16.0)
			var st_r := Rect2(right_x - st_w, badge_y, st_w, st_h)
			M._draw_round_box(self, st_r, M.COL_HOT, Color("#A85432"), 1, 7)
			M.draw_text(self, f, Vector2(st_r.position.x, M.text_baseline_y(st_r.position.y, st_h, 12)), stamp_txt, HORIZONTAL_ALIGNMENT_CENTER, st_w, 12, M.COL_HOT_INK)
	else:
		var stamp_txt := "启程"
		var st_w := roundf(M.measure_text_px(stamp_txt, 12) + 16.0)
		var st_r := Rect2(right_x - st_w, badge_y, st_w, st_h)
		M._draw_round_box(self, st_r, M.COL_HOT, Color("#A85432"), 1, 7)
		M.draw_text(self, f, Vector2(st_r.position.x, M.text_baseline_y(st_r.position.y, st_h, 12)), stamp_txt, HORIZONTAL_ALIGNMENT_CENTER, st_w, 12, M.COL_HOT_INK)

	# Perforated Dashed Stub Rule
	_draw_dashed_stub_rule(cx + 12.0, stub_y, cw - 24.0)

	if mode == "checkin" and _dev_wardrobe_rect.has_area():
		var dw_lbl := ("开发：全服饰 开启" if dev_free_wardrobe else "开发：全服饰 关闭") if _dev_wardrobe_rect.size.x >= 144.0 else (("全服饰 开启" if dev_free_wardrobe else "全服饰 关闭") if _dev_wardrobe_rect.size.x >= 96.0 else ("全服饰开" if dev_free_wardrobe else "全服饰关"))
		M.draw_icon_keycap(
			self,
			_dev_wardrobe_rect,
			"shirt",
			dw_lbl,
			"mint" if dev_free_wardrobe else "normal",
			_kstate.is_pressed("dev_wardrobe"),
			_kstate.is_hovered("dev_wardrobe")
		)

	if mode == "naming":
		M.draw_text(self, f, Vector2(roundf(cx + pad), roundf(_name_edit.position.y - 8.0)), "为你的新家园取一个喜欢的名字", HORIZONTAL_ALIGNMENT_LEFT, cw - pad * 2.0, 12, M.COL_SCREEN_DIM)
		return

	if step == 0:
		# Left Column: Recessed Portrait Frame showing real 3D voxel starter avatar (exact 2x integer pixel scaling!)
		M.draw_lcd_screen(self, _step0_port_rect, false, true)
		var has_custom := (custom_player_preview_tex != null) or (not custom_player_recipe.is_empty())
		if not _use_live_fitting_stage():
			var port_tex0 := _get_starter_avatar_tex(chosen_preset)
			if port_tex0 != null:
				var ped_w := roundf(_step0_port_rect.size.x * 0.56)
				M._draw_round_box(self, Rect2(roundf(_step0_port_rect.position.x + (_step0_port_rect.size.x - ped_w) * 0.5), _step0_port_rect.end.y - 16.0, ped_w, 8.0), Color("#E6DFCE"), Color(0, 0, 0, 0), 0, 4)
				M.draw_pixel_thumb(self, port_tex0, Rect2(_step0_port_rect.position + Vector2(6.0, 6.0), _step0_port_rect.size - Vector2(12.0, 12.0)))
		M.draw_icon_keycap(
			self,
			_studio_rect,
			"palette",
			"角色自定义",
			"mint" if has_custom else "normal",
			_kstate.is_pressed("studio"),
			_kstate.is_hovered("studio")
		)

		# Right Column: Name + Birthday Steppers
		var rx := _name_edit.position.x
		M.draw_text(self, f, Vector2(rx, roundf(_name_edit.position.y - 7.0)), "旅客称呼", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)

		if _bday_rects.has("m_minus"):
			var m_min: Rect2 = _bday_rects["m_minus"] as Rect2
			var m_pls: Rect2 = _bday_rects["m_plus"] as Rect2
			var d_min: Rect2 = _bday_rects["d_minus"] as Rect2
			var d_pls: Rect2 = _bday_rects["d_plus"] as Rect2
			M.draw_text(self, f, Vector2(rx, roundf(m_min.position.y - 7.0)), "出生日期", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
			var bday_base_y := M.text_baseline_y(m_min.position.y, m_min.size.y, 12)
			_draw_stepper_key(f, m_min, "-", "bday_m_minus")
			M.draw_text(self, f, Vector2(m_min.end.x, bday_base_y), "%d月" % chosen_birth_month, HORIZONTAL_ALIGNMENT_CENTER, m_pls.position.x - m_min.end.x, 12, M.COL_INK_DEEP)
			_draw_stepper_key(f, m_pls, "+", "bday_m_plus")
			_draw_stepper_key(f, d_min, "-", "bday_d_minus")
			M.draw_text(self, f, Vector2(d_min.end.x, bday_base_y), "%d日" % chosen_birth_day, HORIZONTAL_ALIGNMENT_CENTER, d_pls.position.x - d_min.end.x, 12, M.COL_INK_DEEP)
			_draw_stepper_key(f, d_pls, "+", "bday_d_plus")

		if _reset_avatar_rect.size.x > 0.0:
			M.draw_icon_keycap(self, _reset_avatar_rect, "undo", "恢复默认", "normal", _kstate.is_pressed("reset_avatar"), _kstate.is_hovered("reset_avatar"))

	elif step == 1:
		# Left Column: Recessed 3D Voxel Partner Portrait + Editable Name + Studio Shortcut
		M.draw_lcd_screen(self, _partner_port_rect, false, true)
		var has_custom_p := (custom_partner_preview_tex != null) or (not custom_partner_recipe.is_empty())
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
			"palette",
			"自定义" if has_custom_p else "搭档自定义",
			"mint" if has_custom_p else "normal",
			_kstate.is_pressed("partner_studio"),
			_kstate.is_hovered("partner_studio")
		)
		if _reset_partner_rect.size.x > 0.0:
			var r_face := M.draw_keycap(self, _reset_partner_rect, "normal", _kstate.is_pressed("reset_partner"), _kstate.is_hovered("reset_partner"))
			M.draw_text(self, f, Vector2(r_face.position.x, M.text_baseline_y(r_face.position.y, r_face.size.y, 12)), "重置", HORIZONTAL_ALIGNMENT_CENTER, r_face.size.x, 12, M.COL_INK_DEEP)

		# Right Column: Centered 4+3 Grid of 7 3D Voxel Partner Presets (no dev preset names shown)
		var p_list := _get_partner_presets()
		if not _item_rects.is_empty():
			M.draw_text(self, f, Vector2(_item_rects[0].position.x, roundf(_item_rects[0].position.y - 6.0)), "选择搭档外形", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
		for i in range(mini(p_list.size(), _item_rects.size())):
			var pd := p_list[i]
			var pid := String(pd.get("id", ""))
			var r := _item_rects[i]
			var sel := (pid == chosen_partner_preset) and not has_custom_p
			var tag_i := "item_%d" % i
			var face := M.draw_keycap(self, r, "mint" if sel else "normal", _kstate.is_pressed(tag_i), _kstate.is_hovered(tag_i))
			if sel:
				M.draw_focus_brackets(self, r, 0.0, M.COL_HOT)
				M.draw_led(self, Vector2(face.end.x - 10.0, face.position.y + 6.0), true)
			var ptex := _get_partner_preset_tex(pid)
			var thumb_area := Rect2(face.position.x + 4.0, face.position.y + 5.0, face.size.x - 8.0, maxf(24.0, face.size.y - 10.0))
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
				M.draw_led(self, Vector2(face.position.x + 10.0, face.position.y + 10.0), true)
			var nm := "北半球" if hid == "north" else "南半球"
			var desc := "与当前历法同步" if hid == "north" else "与北半球季节相反"
			var stack_h := 24.0 + 14.0 + 16.0 + 8.0 + 18.0 + 8.0 + 14.0
			var y0 := roundf(face.position.y + (face.size.y - stack_h) * 0.5)
			var ic := M.get_duotone_icon(String(sinfo["icon"]), 24, false)
			if ic != null:
				draw_texture(ic, Vector2(roundf(face.position.x + (face.size.x - 24.0) * 0.5), y0))
			var nm_y := y0 + 38.0
			M.draw_text(self, f, Vector2(face.position.x, M.text_baseline_y(nm_y, 16.0, 12)), nm, HORIZONTAL_ALIGNMENT_CENTER, face.size.x, 12, M.COL_ON_INK if sel else M.COL_INK_DEEP)
			var tag_y := nm_y + 24.0
			var tag_str := "%d月 · %s" % [cur_m, String(sinfo["tag"])]
			var pill_w := roundf(M.measure_text_px(tag_str, 12) + 20.0)
			var pill_r := Rect2(roundf(face.position.x + (face.size.x - pill_w) * 0.5), tag_y, pill_w, 18.0)
			M._draw_round_box(self, pill_r, Color("#EDF6EE") if sel else Color("#F3EFE2"), Color("#5EA574") if sel else Color("#CFC6B2"), 1, 8)
			M.draw_text(self, f, Vector2(pill_r.position.x, M.text_baseline_y(pill_r.position.y, 18.0, 12)), tag_str, HORIZONTAL_ALIGNMENT_CENTER, pill_w, 12, M.COL_ACCENT_TEXT if sel else M.COL_INK_DEEP)
			M.draw_text(self, f, Vector2(face.position.x, M.text_baseline_y(tag_y + 24.0, 14.0, 12)), desc, HORIZONTAL_ALIGNMENT_CENTER, face.size.x, 12, Color("#245234") if sel else M.COL_SCREEN_DIM)

	elif step == 3:
		if _island_name_edit != null and _island_name_edit.visible:
			M.draw_text(
				self,
				f,
				Vector2(roundf(cx + pad), M.text_baseline_y(_island_name_edit.position.y, _island_name_edit.size.y, 12)),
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
				M.draw_led(self, Vector2(face.end.x - 14.0, face.position.y + 8.0), true)
			var msz_h := maxf(10, face.size.y - 8.0)
			var msz_w := minf(roundf(msz_h * 112.0 / 96.0), minf(face.size.x - 68, floorf(face.size.x * 0.52)))
			msz_h = roundf(msz_w * 96.0 / 112.0)
			var map_frame := Rect2(roundf(face.position.x + 7.0), roundf(face.position.y + (face.size.y - msz_h) * 0.5), msz_w, msz_h)
			M.draw_lcd_screen(self, map_frame, true, false)
			if i < _candidate_texs.size() and _candidate_texs[i] != null:
				draw_texture_rect(_candidate_texs[i], Rect2(map_frame.position + Vector2(3.0, 3.0), map_frame.size - Vector2(6.0, 6.0)), false)
			else:
				M.draw_text(self, f, Vector2(map_frame.position.x, M.text_baseline_y(map_frame.position.y, map_frame.size.y, 12)), "···", HORIZONTAL_ALIGNMENT_CENTER, map_frame.size.x, 12, M.COL_SCREEN_DIM)
			var tx := roundf(map_frame.end.x + 10.0)
			var tw_avail := maxf(32.0, face.end.x - tx - 8.0)
			var lnm: String = String((layouts[i] as Dictionary).get("name", "地形 %d" % (i + 1))) if i < layouts.size() else IsleIslandGenScript.LAYOUT_NAMES[i].left(4)
			if chosen_lake:
				lnm = IsleIslandGenScript.LAKE_NAMES[i]
			if face.size.y < 62 or tw_avail < 64:
				M.draw_text(self, f, Vector2(tx - 4, M.text_baseline_y(face.position.y, face.size.y, 12)), lnm.left(4), HORIZONTAL_ALIGNMENT_LEFT, tw_avail + 8, 12, M.COL_INK_DEEP)
				continue
			var bio_tag := "林间湖区" if chosen_lake else "海岸群岛"
			var sy0 := roundf(face.position.y + (face.size.y - 52.0) * 0.5)
			M.draw_text(self, f, Vector2(tx, M.text_baseline_y(sy0, 14.0, 12)), "方案 %d" % (i + 1), HORIZONTAL_ALIGNMENT_LEFT, tw_avail, 12, Color("#245234") if sel else M.COL_SCREEN_DIM)
			M.draw_text(self, f, Vector2(tx, M.text_baseline_y(sy0 + 18.0, 16.0, 12)), M.fit_text_px(lnm, tw_avail, 12), HORIZONTAL_ALIGNMENT_LEFT, tw_avail, 12, M.COL_ON_INK if sel else M.COL_INK_DEEP)
			M.draw_text(self, f, Vector2(tx, M.text_baseline_y(sy0 + 38.0, 14.0, 12)), M.fit_text_px(bio_tag, tw_avail, 12), HORIZONTAL_ALIGNMENT_LEFT, tw_avail, 12, Color("#245234") if sel else M.COL_ACCENT_TEXT)

	elif step == 4:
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
		M.draw_icon_keycap(
			self,
			_studio_rect,
			"palette",
			"角色自定义",
			"normal",
			_kstate.is_pressed("studio"),
			_kstate.is_hovered("studio")
		)

		var sx := roundf(port_r.end.x + (14.0 if is_desk else 10.0))
		var sw := roundf(cx + cw - pad - sx)
		var sh := roundf(_studio_rect.end.y - py0)
		var stub_box := Rect2(sx, roundf(py0), sw, sh)
		M.draw_cozy_card(self, stub_box, Color("#FBF9F0"), Color("#D2C7B0"), Color("#E2D9C6"), 4.0)

		var cur_m := _current_real_month()
		var sinfo := _season_info_for(cur_m, chosen_hemisphere)
		var hemi_zh := "南半球" if chosen_hemisphere == "south" else "北半球"
		var isl_disp := get_chosen_island_name()
		var dest_s := ("湖区 · %s" % isl_disp) if chosen_lake else ("海岛 · %s" % isl_disp)
		var partner_disp := chosen_partner_name.strip_edges()
		if partner_disp.is_empty():
			partner_disp = IsleOnboardingScript.DEFAULT_PARTNER_NAME
		var summary_rows: Array[Dictionary] = [
			{"icon": "passport", "label": "旅客", "val": chosen_name},
			{"icon": "users", "label": "搭档", "val": partner_disp},
			{"icon": "gift", "label": "生日", "val": "%d月%d日" % [chosen_birth_month, chosen_birth_day]},
			{"icon": String(sinfo["icon"]), "label": "季节", "val": "%s · %d月%s" % [hemi_zh, cur_m, String(sinfo["tag"])]},
			{"icon": "water" if chosen_lake else "map", "label": "家园", "val": dest_s},
			{"icon": "tent", "label": "行装", "val": "露营帐篷"},
		]
		var rh := floorf((sh - 12.0) / float(summary_rows.size()))
		for i in range(summary_rows.size()):
			var rd := summary_rows[i]
			var ry := roundf(stub_box.position.y + 6.0 + float(i) * rh)
			var ic := M.get_duotone_icon(String(rd["icon"]), 12, false)
			var tx := stub_box.position.x + 12.0
			if ic != null:
				draw_texture(ic, Vector2(tx, roundf(ry + (rh - 12.0) * 0.5)))
				tx += 17.0
			var ty := M.text_baseline_y(ry, rh, 12)
			M.draw_text(self, f, Vector2(tx, ty), String(rd["label"]), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
			var vx := tx + 38.0
			M.draw_text(self, f, Vector2(vx, ty), M.fit_text_px(String(rd["val"]), stub_box.end.x - vx - 10.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP if i < summary_rows.size() - 1 else M.COL_ACCENT_TEXT)
			if i < summary_rows.size() - 1:
				M.draw_hairline(self, stub_box.position.x + 10.0, ry + rh, stub_box.size.x - 20.0, false, Color("#E3DCC9"))


func _draw_stepper_key(f: Font, r: Rect2, glyph: String, tag: String) -> void:
	var face := M.draw_keycap(self, r, "normal", _kstate.is_pressed(tag), _kstate.is_hovered(tag))
	var ty := M.text_baseline_y(face.position.y, face.size.y, 12)
	M.draw_text(self, f, Vector2(face.position.x, ty), glyph, HORIZONTAL_ALIGNMENT_CENTER, face.size.x, 12, M.COL_INK_DEEP)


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
