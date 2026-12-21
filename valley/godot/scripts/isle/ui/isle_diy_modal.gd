extends Control
class_name IsleDiyModal
## Cozy Rounded MaiBot Millennium DIY Workbench, Recipe Book & 3-Station Tactile 3D Craft Studio UI.
## - Tabs: [全部][工具][家具][小物][栅栏][料理][造物]
## - "造物" Tactile Craft Studio:
##     1. 木雕 (8x8x8 Voxel Chamfer Woodcraft w/ onion-skin layers, X-symmetry, lamp/leaf brushes & seat/table/wall roles)
##     2. 陶轮 (Direct mouse-pulled 10-ring hollow lathe pottery wheel, handles/teapot/lamp attachments, glazes & pocket flowers)
##     3. 立牌 ('我的设计' 2D pixel art -> 3D wooden standee, glowing neon lightbox, framed wall relief, or patchwork cushion)
## - Zero overflow at 1320x828, 800x450, and 540x360.

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleDiyScript = preload("res://scripts/isle/activities/isle_diy.gd")
const IsleCustomWoodcraftScript = preload("res://scripts/isle/activities/isle_custom_woodcraft.gd")
const IsleTownHallScript = preload("res://scripts/isle/facilities/isle_town_hall.gd")
const UgcBuilder = preload("res://scripts/ugc_procedural_asset_builder.gd")

signal craft_requested(recipe_id: String, batch_qty: int)
signal customize_requested(pocket_slot: int, variant_id: String)
signal custom_craft_requested(payload: Dictionary)
signal open_design_requested()
signal closed()

const CAT_TABS: Array[Dictionary] = [
	{"id": "all", "label": "全部", "icon": "folder"},
	{"id": "tools", "label": "工具", "icon": "hammer"},
	{"id": "housewares", "label": "家具", "icon": "sofa"},
	{"id": "misc", "label": "小物", "icon": "cup"},
	{"id": "fences", "label": "栅栏", "icon": "fence_yard"},
	{"id": "cooking", "label": "料理", "icon": "cooking_pot"},
	{"id": "custom", "label": "造物", "icon": "cube_plus"},
]

var db: IsleContentDBScript
var pockets: IslePocketsScript
var diy: IsleDiyScript
var catalog: ValleyCatalog = null
var thumb_baker: Variant = null
var onboarding_ref: Variant = null
var ugc_registry_ref: Variant = null
var designs_ref: Variant = null

var is_open: bool = false
var at_workbench: bool = true
var station_mode: String = "workbench" # "workbench" | "stove" | "book"
var _cat_filter: String = "all"
var _only_craftable: bool = false
var _selected_recipe_id: String = ""
var _batch_qty: int = 1
var _page: int = 0
var _craft_anim_t: float = -1.0
var _pending_mode: String = "craft" # "craft" | "custom"
var _pending_craft_id: String = ""
var _pending_craft_qty: int = 1
var _pending_custom_payload: Dictionary = {}

# 3-Station Tactile Studio State
var _craft_station: String = "voxel" # "voxel" | "pottery" | "design"

# Station 1: Voxel Woodcraft (8x8x8)
var _voxel_grid: PackedByteArray = PackedByteArray()
var _voxel_layer: int = 3
var _voxel_brush: int = 1
var _voxel_eraser: bool = false
var _voxel_symmetry: bool = true
var _voxel_role: String = "seat"
var _voxel_preset_idx: int = 0
var _painting_voxel: bool = false
var _paint_voxel_val: int = 1

# Station 2: Pottery Wheel (10 rings)
var _pottery_radii: Array[float] = []
var _pottery_glaze: String = "wall_sage"
var _pottery_attach: String = "plain"
var _pottery_size_idx: int = 1
var _pottery_flower_id: String = ""
var _sculpting_pottery: bool = false

# Station 3: My Design 2D->3D Extruder
var _design_selected_id: String = ""
var _design_form: String = "standee"
var _design_frame_ramp: String = "wood_oak"
var _design_cutout_bg: bool = true
var _design_page: int = 0
var _design_tex_cache: Dictionary = {} # "id|rev" -> ImageTexture

# Shared Custom Output State
var _custom_name_text: String = "手作木雕椅"
var _custom_name_edit: LineEdit = null
var _syncing_name_edit: bool = false
var _preview_yaw_deg: float = -30.0
var _dragging_preview: bool = false
var _drag_last_x: float = 0.0
var _active_custom_payload: Dictionary = {}

# Live 3D Studio SubViewport
var _custom_vp: SubViewport = null
var _custom_world_root: Node3D = null
var _custom_model_holder: Node3D = null
var _custom_floor_plinth: MeshInstance3D = null
var _custom_wall_backdrop: MeshInstance3D = null
var _custom_cam: Camera3D = null
var _custom_outline_mat: ShaderMaterial = null
var _custom_mat_pool: Dictionary = {}
var _last_preview_sig: String = ""
var _cpu_preview_tex: ImageTexture = null

# Shared Layout Rectangles
var _panel_rect: Rect2 = Rect2()
var _close_rect: Rect2 = Rect2()
var _filter_rect: Rect2 = Rect2()
var _tab_rects: Array[Rect2] = []
var _card_rects: Array[Dictionary] = []
var _batch_rects: Array[Rect2] = []
var _craft_btn_rect: Rect2 = Rect2()
var _pag_rects: Dictionary = {}

# Studio Layout Rectangles
var _station_tab_rects: Array[Dictionary] = []
var _voxel_grid_rect: Rect2 = Rect2()
var _voxel_layer_rects: Array[Rect2] = []
var _pottery_wheel_rect: Rect2 = Rect2()
var _left_tool_rects: Array[Dictionary] = []
var _design_card_rects: Array[Dictionary] = []
var _custom_preview_rect: Rect2 = Rect2()
var _custom_rot_btn_rect: Rect2 = Rect2()
var _custom_opt_rects: Array[Dictionary] = []
var _custom_swatch_rects: Array[Dictionary] = []
var _custom_flower_rect: Rect2 = Rect2()
var _custom_name_rect: Rect2 = Rect2()
var _custom_author_rect: Rect2 = Rect2()

var _is_compact: bool = false
var _tier: int = M.TIER_DESKTOP
var _kstate: M.KeycapState = M.KeycapState.new()


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	resized.connect(_on_resized)
	_init_studio_defaults()
	_build_custom_name_edit()


func _exit_tree() -> void:
	_teardown_custom_preview_viewport()


func _init_studio_defaults() -> void:
	if _voxel_grid.size() != 512:
		_voxel_grid = IsleCustomWoodcraftScript.make_voxel_preset("chair")
		_voxel_role = "seat"
		_voxel_layer = 3
	if _pottery_radii.is_empty():
		var pr0: Array = IsleCustomWoodcraftScript.POTTERY_PRESETS[0]["radii"] as Array
		for rv in pr0:
			_pottery_radii.append(float(rv))


func _build_custom_name_edit() -> void:
	if _custom_name_edit != null:
		return
	_custom_name_edit = LineEdit.new()
	_custom_name_edit.name = "CustomItemNameEdit"
	_custom_name_edit.max_length = 16
	_custom_name_edit.placeholder_text = "输入造物名称"
	_custom_name_edit.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_custom_name_edit.context_menu_enabled = false
	_custom_name_edit.visible = false
	var f := M.get_body_font()
	if f != null:
		_custom_name_edit.add_theme_font_override("font", f)
	_custom_name_edit.add_theme_font_size_override("font_size", 12)
	_custom_name_edit.add_theme_color_override("font_color", M.COL_INK_DEEP)
	_custom_name_edit.add_theme_color_override("font_placeholder_color", M.COL_SCREEN_DIM)
	_custom_name_edit.add_theme_color_override("caret_color", M.COL_HOT)
	_custom_name_edit.add_theme_stylebox_override("normal", M.make_pixel_input_style(false, Color("#FAF6EB"), 6, 2))
	_custom_name_edit.add_theme_stylebox_override("focus", M.make_pixel_input_style(true, Color("#FFFDF6"), 6, 2))
	_custom_name_edit.text = _custom_name_text
	_custom_name_edit.text_changed.connect(func(new_t: String) -> void:
		if _syncing_name_edit:
			return
		_custom_name_text = new_t
		_refresh_custom_payload(false)
		queue_redraw()
	)
	_custom_name_edit.text_submitted.connect(func(_t: String) -> void:
		if _custom_name_edit != null and _custom_name_edit.has_focus():
			_custom_name_edit.release_focus()
	)
	add_child(_custom_name_edit)


func _set_custom_name_programmatic(nm: String) -> void:
	_custom_name_text = nm.substr(0, 16)
	if _custom_name_edit != null:
		_syncing_name_edit = true
		_custom_name_edit.text = _custom_name_text
		_syncing_name_edit = false


func _sync_name_edit_visibility() -> void:
	if _custom_name_edit == null:
		return
	var show_edit := is_open and _cat_filter == "custom"
	if not show_edit and _custom_name_edit.has_focus():
		_custom_name_edit.release_focus()
	_custom_name_edit.visible = show_edit
	if show_edit and _custom_name_rect.has_area():
		_custom_name_edit.position = _custom_name_rect.position
		_custom_name_edit.size = _custom_name_rect.size


func _on_resized() -> void:
	if is_open:
		_compute_layout()
		queue_redraw()


func setup(p_db: IsleContentDBScript, p_pockets: IslePocketsScript, p_diy: IsleDiyScript, p_baker: Variant = null, p_catalog: ValleyCatalog = null) -> void:
	db = p_db
	pockets = p_pockets
	diy = p_diy
	thumb_baker = p_baker
	if p_catalog != null:
		catalog = p_catalog


func setup_custom_studio(p_onboarding: Variant, p_ugc_registry: Variant, p_catalog: ValleyCatalog = null, p_designs: Variant = null) -> void:
	onboarding_ref = p_onboarding
	ugc_registry_ref = p_ugc_registry
	if p_catalog != null:
		catalog = p_catalog
	if p_designs != null:
		designs_ref = p_designs


func _resolve_author_name() -> String:
	if onboarding_ref != null:
		var nm := String(onboarding_ref.get("player_name")).strip_edges()
		if not nm.is_empty():
			return nm.substr(0, 12)
	return "麦麦"


func _ensure_custom_catalog() -> void:
	if catalog != null:
		return
	if ugc_registry_ref != null and ugc_registry_ref.get("catalog") is ValleyCatalog:
		catalog = ugc_registry_ref.get("catalog") as ValleyCatalog
	if catalog == null:
		catalog = ValleyCatalog.new()
		catalog.load_all()


func _get_design_slots() -> Array:
	if designs_ref != null:
		if designs_ref.has_method("ensure_presets"):
			designs_ref.call("ensure_presets")
		var sl: Variant = designs_ref.get("slots")
		if sl is Array:
			return sl as Array
	var fallback := preload("res://scripts/isle/activities/isle_designs.gd").new()
	fallback.ensure_presets()
	return fallback.slots


func _get_active_design_slot() -> Dictionary:
	var sl := _get_design_slots()
	if sl.is_empty():
		return {}
	for s_v in sl:
		if s_v is Dictionary and String((s_v as Dictionary).get("id", "")) == _design_selected_id:
			return s_v as Dictionary
	var first_d := sl[0] as Dictionary
	_design_selected_id = String(first_d.get("id", ""))
	return first_d


func _switch_craft_station(next_st: String, play_sound: bool = true) -> void:
	if not (next_st in ["voxel", "pottery", "design"]):
		return
	_craft_station = next_st
	_painting_voxel = false
	_sculpting_pottery = false
	if next_st == "voxel":
		var vp_def := IsleCustomWoodcraftScript.VOXEL_PRESETS[_voxel_preset_idx % IsleCustomWoodcraftScript.VOXEL_PRESETS.size()]
		_set_custom_name_programmatic(String(vp_def["default_name"]))
		_preview_yaw_deg = 0.0 if _voxel_role == "wall" else -30.0
	elif next_st == "pottery":
		_validate_selected_flower()
		_set_custom_name_programmatic("手拉坯青瓷瓶")
		_preview_yaw_deg = -26.0
	elif next_st == "design":
		var dslot := _get_active_design_slot()
		var base_nm := String(dslot.get("name", "像素图案"))
		_set_custom_name_programmatic(_default_design_item_name(base_nm))
		_preview_yaw_deg = 0.0 if _design_form == "wall_frame" else -24.0
	_refresh_custom_payload(true)
	if play_sound:
		ValleyPocketUiTheme.play_sfx("tab", self)


func _default_design_item_name(design_nm: String) -> String:
	var suffix := "立牌"
	match _design_form:
		"lightbox": suffix = "灯牌"
		"wall_frame": suffix = "挂画"
		"cushion": suffix = "抱枕"
	return (design_nm.substr(0, 12) + suffix).substr(0, 16)


func _validate_selected_flower() -> void:
	if _pottery_flower_id.is_empty():
		return
	if pockets == null or pockets.count_item(_pottery_flower_id) <= 0:
		_pottery_flower_id = ""


func _refresh_custom_payload(rebuild_3d: bool = true) -> void:
	_init_studio_defaults()
	_ensure_custom_catalog()
	var auth := _resolve_author_name()
	if _craft_station == "voxel":
		_active_custom_payload = IsleCustomWoodcraftScript.compile_voxel_woodcraft(
			catalog, _voxel_grid, _voxel_role, _custom_name_text, auth
		)
	elif _craft_station == "pottery":
		_validate_selected_flower()
		var sz_id := String(IsleCustomWoodcraftScript.POTTERY_SIZES[_pottery_size_idx % IsleCustomWoodcraftScript.POTTERY_SIZES.size()]["id"])
		_active_custom_payload = IsleCustomWoodcraftScript.compile_pottery_wheel(
			catalog, _pottery_radii, sz_id, _pottery_glaze, _pottery_attach, _pottery_flower_id, db, _custom_name_text, auth
		)
	else:
		var dslot := _get_active_design_slot()
		_active_custom_payload = IsleCustomWoodcraftScript.compile_design_extrusion(
			catalog, dslot, _design_form, _design_frame_ramp, _design_cutout_bg, _custom_name_text, auth
		)
	if rebuild_3d and is_open and _cat_filter == "custom":
		_rebuild_custom_3d_preview(false)


func open_modal(p_at_workbench: bool = true, initial_tab: String = "", p_station_mode: String = "") -> void:
	_init_studio_defaults()
	at_workbench = p_at_workbench
	if not p_station_mode.is_empty():
		station_mode = p_station_mode
	else:
		station_mode = "workbench" if p_at_workbench else "book"
	var want_tab := "custom" if initial_tab == "customize" else initial_tab
	if not want_tab.is_empty():
		if want_tab == "custom" and station_mode == "stove":
			_cat_filter = "cooking"
		else:
			_cat_filter = want_tab
	elif station_mode == "stove":
		_cat_filter = "cooking"
	elif _cat_filter == "custom" and station_mode == "stove":
		_cat_filter = "all"
	is_open = true
	visible = true
	_batch_qty = 1
	_page = 0
	_craft_anim_t = -1.0
	_dragging_preview = false
	_painting_voxel = false
	_sculpting_pottery = false
	_kstate.reset(self)
	_ensure_valid_selection()
	if _cat_filter == "custom":
		_refresh_custom_payload(false)
	_compute_layout()
	_sync_name_edit_visibility()
	if _cat_filter == "custom":
		_rebuild_custom_3d_preview(true)
	IsleMotionScript.animate_modal_open(self)
	ValleyPocketUiTheme.play_sfx("open", self)
	queue_redraw()


func close_modal() -> void:
	if not is_open:
		return
	is_open = false
	_craft_anim_t = -1.0
	_dragging_preview = false
	_painting_voxel = false
	_sculpting_pottery = false
	_kstate.reset(self)
	_sync_name_edit_visibility()
	if _custom_vp != null:
		_custom_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	IsleMotionScript.animate_modal_close(self, func() -> void:
		closed.emit()
	)


func refresh() -> void:
	if is_open:
		_ensure_valid_selection()
		if _cat_filter == "custom":
			_refresh_custom_payload(true)
		_compute_layout()
		_sync_name_edit_visibility()
		queue_redraw()


func get_panel_rect() -> Rect2:
	_compute_layout()
	return _panel_rect


func _process(delta: float) -> void:
	if not is_open or _craft_anim_t < 0.0:
		return
	_craft_anim_t += delta
	queue_redraw()
	if _craft_anim_t >= 0.55:
		_craft_anim_t = -1.0
		if _pending_mode == "custom":
			var pl := _pending_custom_payload.duplicate(true)
			_pending_custom_payload.clear()
			custom_craft_requested.emit(pl)
		else:
			var rid := _pending_craft_id
			var bq := _pending_craft_qty
			_pending_craft_id = ""
			craft_requested.emit(rid, bq)
		queue_redraw()


# ==============================================================================
# Live 3D Studio SubViewport Preview
# ==============================================================================
func _ensure_custom_preview_viewport() -> void:
	if _custom_vp != null:
		return
	_custom_vp = SubViewport.new()
	_custom_vp.name = "CustomWoodcraftPreviewViewport"
	_custom_vp.size = Vector2i(320, 160)
	_custom_vp.own_world_3d = true
	_custom_vp.transparent_bg = false
	_custom_vp.msaa_3d = Viewport.MSAA_DISABLED
	_custom_vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	_custom_vp.use_taa = false
	_custom_vp.use_debanding = false
	_custom_vp.positional_shadow_atlas_size = 0
	_custom_vp.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	_custom_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_custom_vp)

	_custom_world_root = Node3D.new()
	_custom_world_root.name = "StudioWorld"
	_custom_vp.add_child(_custom_world_root)

	var env_node := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#DDEBF3")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_sky_contribution = 0.0
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.ambient_light_color = Color("#748296")
	env.ambient_light_energy = 0.56
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.glow_enabled = false
	env_node.environment = env
	_custom_world_root.add_child(env_node)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-46.0, -34.0, 0.0)
	sun.light_color = Color("#FFF5EA")
	sun.light_energy = 1.05
	sun.shadow_enabled = true
	sun.shadow_bias = 0.022
	sun.shadow_normal_bias = 0.88
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 20.0
	_custom_world_root.add_child(sun)

	_custom_floor_plinth = MeshInstance3D.new()
	var plinth_mesh := CylinderMesh.new()
	plinth_mesh.top_radius = 1.6
	plinth_mesh.bottom_radius = 1.7
	plinth_mesh.height = 0.12
	plinth_mesh.radial_segments = 20
	_custom_floor_plinth.mesh = plinth_mesh
	var plinth_mat := StandardMaterial3D.new()
	plinth_mat.albedo_color = Color("#D9CEB8")
	plinth_mat.roughness = 1.0
	plinth_mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	_custom_floor_plinth.material_override = plinth_mat
	_custom_floor_plinth.position = Vector3(0.0, -0.065, 0.0)
	_custom_world_root.add_child(_custom_floor_plinth)

	_custom_wall_backdrop = MeshInstance3D.new()
	var wall_mesh := BoxMesh.new()
	wall_mesh.size = Vector3(2.4, 2.0, 0.10)
	_custom_wall_backdrop.mesh = wall_mesh
	var wall_mat := StandardMaterial3D.new()
	wall_mat.albedo_color = Color("#EFE7D6")
	wall_mat.roughness = 1.0
	wall_mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	_custom_wall_backdrop.material_override = wall_mat
	_custom_wall_backdrop.position = Vector3(0.0, 0.0, -0.06)
	_custom_wall_backdrop.visible = false
	_custom_world_root.add_child(_custom_wall_backdrop)

	_custom_model_holder = Node3D.new()
	_custom_model_holder.name = "ModelHolder"
	_custom_world_root.add_child(_custom_model_holder)

	_custom_cam = Camera3D.new()
	_custom_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	_custom_cam.size = 2.2
	_custom_cam.near = 0.2
	_custom_cam.far = 100.0
	_custom_world_root.add_child(_custom_cam)

	if DisplayServer.get_name() != "headless" and RenderingServer.get_current_rendering_method() in ["forward_plus", "gl_compatibility", "mobile"]:
		var oq := MeshInstance3D.new()
		var qm := QuadMesh.new()
		qm.size = Vector2(2.0, 2.0)
		oq.mesh = qm
		oq.extra_cull_margin = 16384.0
		oq.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_custom_outline_mat = ShaderMaterial.new()
		_custom_outline_mat.shader = load("res://shaders/outline_post.gdshader")
		_custom_outline_mat.render_priority = 0
		_custom_outline_mat.set_shader_parameter("xray_active", false)
		_custom_outline_mat.set_shader_parameter("xray_front_cutaway", false)
		_custom_outline_mat.set_shader_parameter("indoor_mix", 0.0)
		_custom_outline_mat.set_shader_parameter("rain_mix", 0.0)
		_custom_outline_mat.set_shader_parameter("mist_far_strength", 0.0)
		_custom_outline_mat.set_shader_parameter("mist_basin_strength", 0.0)
		_custom_outline_mat.set_shader_parameter("dusk_mix", 0.0)
		_custom_outline_mat.set_shader_parameter("night_mix", 0.0)
		_custom_outline_mat.set_shader_parameter("hd2d_enabled", true)
		_custom_outline_mat.set_shader_parameter("turbo_mode", false)
		oq.material_override = _custom_outline_mat
		_custom_cam.add_child(oq)


func _teardown_custom_preview_viewport() -> void:
	_custom_mat_pool.clear()
	if _custom_vp != null:
		_custom_vp.queue_free()
		_custom_vp = null
	_custom_world_root = null
	_custom_model_holder = null
	_custom_floor_plinth = null
	_custom_wall_backdrop = null
	_custom_cam = null
	_custom_outline_mat = null


func _isolate_preview_materials(root_node: Node) -> void:
	var slot_lookup: Dictionary = {}
	if catalog != null and catalog.get("_mat_entries") is Array:
		for inf_v in (catalog.get("_mat_entries") as Array):
			if inf_v is Dictionary:
				var inf := inf_v as Dictionary
				var m_ref: Variant = inf.get("mat", null)
				if m_ref != null:
					slot_lookup[m_ref] = inf
	var _clone_mat := func(src_m: Material) -> Material:
		if not (src_m is ShaderMaterial):
			return src_m
		var pk := str(src_m.get_instance_id())
		var sm: ShaderMaterial
		if _custom_mat_pool.has(pk):
			sm = _custom_mat_pool[pk] as ShaderMaterial
		else:
			sm = (src_m as ShaderMaterial).duplicate() as ShaderMaterial
			_custom_mat_pool[pk] = sm
		var inf: Dictionary = slot_lookup.get(src_m, {}) as Dictionary
		var slot_k := String(inf.get("slot_kind", "palette"))
		sm.set_shader_parameter("xray_active", false)
		sm.set_shader_parameter("xray_front_cutaway", false)
		sm.set_shader_parameter("indoor_gi_active", false)
		sm.set_shader_parameter("indoor_win_count", 0)
		sm.set_shader_parameter("wind_sway", false)
		sm.set_shader_parameter("shadow_floor", 0.35)
		sm.set_shader_parameter("time_of_day_shade_bias", 0.0)
		sm.set_shader_parameter("night_tint", Color.WHITE)
		sm.set_shader_parameter("emissive_strength", 0.42 if slot_k == "glass" else 0.0)
		return sm

	var stack: Array[Node] = [root_node]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is MeshInstance3D:
			var mi := cur as MeshInstance3D
			if mi.material_override is ShaderMaterial:
				mi.material_override = _clone_mat.call(mi.material_override) as Material
			if mi.mesh != null:
				for si in range(mi.mesh.get_surface_count()):
					var ov: Material = mi.get_surface_override_material(si)
					if ov is ShaderMaterial:
						mi.set_surface_override_material(si, _clone_mat.call(ov) as Material)
		for ch in cur.get_children():
			stack.append(ch)


func _rebuild_custom_3d_preview(force: bool = false) -> void:
	_ensure_custom_catalog()
	if catalog == null or not bool(_active_custom_payload.get("ok", false)):
		_cpu_preview_tex = null
		if _custom_model_holder != null:
			for ch in _custom_model_holder.get_children():
				_custom_model_holder.remove_child(ch)
				ch.queue_free()
		return
	var bp: Dictionary = _active_custom_payload.get("bp", {}) as Dictionary
	var vp_w := maxi(160, int(round(_custom_preview_rect.size.x))) if _custom_preview_rect.has_area() else 320
	var vp_h := maxi(80, int(round(_custom_preview_rect.size.y))) if _custom_preview_rect.has_area() else 156
	var sig := "%s|%.1f|%dx%d" % [String(_active_custom_payload.get("bp_hash", "")), _preview_yaw_deg, vp_w, vp_h]
	if not force and sig == _last_preview_sig:
		return
	_last_preview_sig = sig

	if DisplayServer.get_name() == "headless":
		var prev_d: Dictionary = UgcBuilder.rasterize_32x32_preview(catalog, bp, 101, {}, {}, _preview_yaw_deg)
		var b64 := String(prev_d.get("png_base64", ""))
		if not b64.is_empty():
			var img := Image.new()
			if img.load_png_from_buffer(Marshalls.base64_to_raw(b64)) == OK:
				_cpu_preview_tex = ImageTexture.create_from_image(img)
		return

	_ensure_custom_preview_viewport()
	if _custom_vp == null or _custom_model_holder == null or _custom_cam == null:
		return
	if _custom_vp.size != Vector2i(vp_w, vp_h):
		_custom_vp.size = Vector2i(vp_w, vp_h)

	for ch in _custom_model_holder.get_children():
		_custom_model_holder.remove_child(ch)
		ch.queue_free()

	var pkg: Dictionary = UgcBuilder.instantiate_ugc_node(catalog, bp, 101, {}, {}, false)
	var inst: Node3D = pkg.get("node", null) as Node3D
	var aabb_d: Dictionary = pkg.get("aabb", {}) as Dictionary
	var mn_a: Array = aabb_d.get("min", [-0.5, 0.0, -0.5]) as Array
	var mx_a: Array = aabb_d.get("max", [0.5, 0.8, 0.5]) as Array
	var min_v := Vector3(float(mn_a[0]), float(mn_a[1]), float(mn_a[2]))
	var max_v := Vector3(float(mx_a[0]), float(mx_a[1]), float(mx_a[2]))
	var ctr := (min_v + max_v) * 0.5
	var sz := max_v - min_v
	var is_wall := (String(bp.get("mount", "ground")) == "wall")

	if inst != null:
		_isolate_preview_materials(inst)
		inst.position = -ctr if is_wall else -Vector3(ctr.x, 0.0, ctr.z)
		_custom_model_holder.add_child(inst)

	if _custom_floor_plinth != null:
		_custom_floor_plinth.visible = not is_wall
		var rad := clampf(maxf(sz.x, sz.z) * 0.68 + 0.24, 0.48, 2.4)
		_custom_floor_plinth.scale = Vector3(rad / 1.6, 1.0, rad / 1.6)
		_custom_floor_plinth.position = Vector3(0.0, min_v.y - 0.065, 0.0)
	if _custom_wall_backdrop != null:
		_custom_wall_backdrop.visible = is_wall
		_custom_wall_backdrop.scale = Vector3(clampf((sz.x + 0.5) / 2.4, 0.45, 1.3), clampf((sz.y + 0.5) / 2.0, 0.45, 1.3), 1.0)
		_custom_wall_backdrop.position = Vector3(0.0, 0.0, -sz.z * 0.5 - 0.055)

	var focus_y := 0.0 if is_wall else ctr.y
	var aspect := maxf(1.1, float(vp_w) / float(maxi(1, vp_h)))
	var horiz_span := maxf(0.45, sqrt(sz.x * sz.x + sz.z * sz.z))
	var fit_h := maxf(sz.y * 1.40, horiz_span / aspect * 1.32)
	_custom_cam.size = clampf(fit_h, 0.68, 4.8)
	var dist := 14.0
	var yaw_r := deg_to_rad(_preview_yaw_deg)
	var pitch_r := deg_to_rad(14.0 if is_wall else 24.0)
	var cam_pos := Vector3(
		sin(yaw_r) * cos(pitch_r) * dist,
		focus_y + sin(pitch_r) * dist,
		cos(yaw_r) * cos(pitch_r) * dist
	)
	_custom_cam.look_at_from_position(cam_pos, Vector3(0.0, focus_y, 0.0), Vector3.UP)
	_custom_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_custom_vp.render_target_update_mode = SubViewport.UPDATE_ONCE


func _get_design_slot_tex(slot_d: Dictionary) -> Texture2D:
	var did := String(slot_d.get("id", ""))
	var rev := int(slot_d.get("rev", 1))
	var key := "%s|%d" % [did, rev]
	if _design_tex_cache.has(key):
		return _design_tex_cache[key] as Texture2D
	var px16 := IsleCustomWoodcraftScript.extract_design_16x16(slot_d)
	var img := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	var pal := IsleTownHallScript.FLAG_PALETTE_HEX
	for y in range(16):
		for x in range(16):
			var cidx := clampi(int(px16[y * 16 + x]), 0, pal.size() - 1)
			img.set_pixel(x, y, Color.html(pal[cidx]))
	var tex := ImageTexture.create_from_image(img)
	_design_tex_cache[key] = tex
	return tex


# ==============================================================================
# Filtering & Responsive Multi-Tier Layout
# ==============================================================================
func _filtered_recipes() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if db == null or diy == null:
		return out
	var st_filter := "cooking" if station_mode == "stove" else "craft"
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
		if _only_craftable and not bool(diy.can_craft_on(rid, pockets, "cooking" if is_cook else st_filter, 1).get("ok", false)):
			continue
		out.append(r)
	return out


func _ensure_valid_selection() -> void:
	if _cat_filter == "custom":
		_init_studio_defaults()
		if _active_custom_payload.is_empty():
			_refresh_custom_payload(false)
		return
	var list := _filtered_recipes()
	for r in list:
		if String(r.get("id", "")) == _selected_recipe_id:
			return
	_selected_recipe_id = String(list[0].get("id", "")) if not list.is_empty() else ""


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
	var filt_w := 28.0 if is_tiny else 60.0
	_filter_rect = Rect2(_close_rect.position.x - filt_w - M.SP_8, py + pad, filt_w, hdr_h)

	_tab_rects.clear()
	var ty := py + pad + hdr_h + M.SP_8
	var th := M.H_KEY_SM
	var tab_gap := M.SP_4
	var inner_w := pw - pad * 2.0
	var n_tabs := CAT_TABS.size()
	var tw := floorf((inner_w - tab_gap * float(n_tabs - 1)) / float(n_tabs))
	var tx := px + pad
	for ti in range(n_tabs):
		var cur_tw := tw if ti < n_tabs - 1 else (px + pw - pad - tx)
		_tab_rects.append(Rect2(tx, ty, cur_tw, th))
		tx += cur_tw + tab_gap

	var body_y := ty + th + M.SP_8
	var body_h := py + ph - pad - body_y
	var split_gap := M.SP_12 if _tier != M.TIER_DESKTOP else M.SP_16

	_card_rects.clear()
	_batch_rects.clear()
	_station_tab_rects.clear()
	_voxel_grid_rect = Rect2()
	_voxel_layer_rects.clear()
	_pottery_wheel_rect = Rect2()
	_left_tool_rects.clear()
	_design_card_rects.clear()
	_custom_preview_rect = Rect2()
	_custom_rot_btn_rect = Rect2()
	_custom_opt_rects.clear()
	_custom_swatch_rects.clear()
	_custom_flower_rect = Rect2()
	_custom_name_rect = Rect2()
	_custom_author_rect = Rect2()

	if _cat_filter == "custom":
		_compute_custom_studio_layout(px, pad, inner_w, body_y, body_h, split_gap, is_tiny)
		_sync_name_edit_visibility()
		return

	_sync_name_edit_visibility()
	var left_w := 260.0 if is_tiny else (324.0 if _tier == M.TIER_WIDE_SHORT else floorf((inner_w - split_gap) * 0.54))
	var right_x := px + pad + left_w + split_gap
	var right_w := px + pw - pad - right_x

	var cols := 3 if is_tiny else 4
	var rows_vis := 3
	var per_page := cols * rows_vis
	var gap := M.SP_4 if _tier != M.TIER_DESKTOP else M.SP_8
	var pag_h := 20.0 if _tier != M.TIER_DESKTOP else M.H_KEY_SM
	var inner_pad := M.SP_8
	var inner_x := px + pad + inner_pad
	var inner_y := body_y + inner_pad
	var grid_w := left_w - inner_pad * 2.0
	var cw := floorf((grid_w - gap * float(cols - 1)) / float(cols))
	var ch := floorf((body_h - inner_pad * 2.0 - pag_h - M.SP_8 - gap * float(rows_vis - 1)) / float(rows_vis))

	var list := _filtered_recipes()
	var total_p := maxi(1, int(ceil(float(list.size()) / float(per_page))))
	_page = clampi(_page, 0, total_p - 1)
	var s0 := _page * per_page
	for k in range(mini(per_page, list.size() - s0)):
		var r_i := k / cols
		var c_i := k % cols
		var rec := list[s0 + k]
		_card_rects.append({
			"rect": Rect2(inner_x + float(c_i) * (cw + gap), inner_y + float(r_i) * (ch + gap), cw, ch),
			"recipe_id": String(rec["id"]),
		})

	var r_in_pad := M.SP_8 if is_tiny else M.SP_12
	var cta_h := M.H_KEY_SM if _tier != M.TIER_DESKTOP else M.H_KEY_MD
	_craft_btn_rect = Rect2(right_x + r_in_pad, body_y + body_h - cta_h - M.SP_8, right_w - r_in_pad * 2.0, cta_h)

	var bw := floorf((right_w - r_in_pad * 2.0 - M.SP_4 * 4.0) / 5.0)
	var bh := M.H_KEY_SM
	var by := _craft_btn_rect.position.y - bh - M.SP_4
	for bi in range(5):
		_batch_rects.append(Rect2(right_x + r_in_pad + float(bi) * (bw + M.SP_4), by, bw, bh))


func _compute_custom_studio_layout(px: float, pad: float, inner_w: float, body_y: float, body_h: float, split_gap: float, is_tiny: bool) -> void:
	var left_w := 236.0 if is_tiny else (284.0 if _tier == M.TIER_WIDE_SHORT else floorf((inner_w - split_gap) * 0.49))
	var left_x := px + pad
	var right_x := left_x + left_w + split_gap
	var right_w := px + _panel_rect.size.x - pad - right_x

	# --- LEFT BAY: Top 3-Station Switcher + Tactile Sculpt Canvas + Bottom Quick Bar ---
	var l_pad := 6.0 if _is_compact else 10.0
	var lx := left_x + l_pad
	var lw := left_w - l_pad * 2.0
	var st_h := 22.0 if _is_compact else 26.0
	var st_y := body_y + l_pad
	var st_gap := M.SP_4
	var st_w := floorf((lw - st_gap * 2.0) / 3.0)
	for si in range(IsleCustomWoodcraftScript.STATION_MODES.size()):
		var sm := IsleCustomWoodcraftScript.STATION_MODES[si]
		var cw_s := st_w if si < 2 else (lx + lw - (lx + float(si) * (st_w + st_gap)))
		_station_tab_rects.append({
			"id": String(sm["id"]),
			"label": String(sm["label"]),
			"icon": String(sm["icon"]),
			"rect": Rect2(lx + float(si) * (st_w + st_gap), st_y, cw_s, st_h),
		})

	var bot_h := 22.0 if _is_compact else 26.0
	var bot_y := body_y + body_h - l_pad - bot_h
	var work_top := st_y + st_h + (5.0 if _is_compact else 8.0)
	var work_h := maxf(80.0, bot_y - (5.0 if _is_compact else 8.0) - work_top)

	if _craft_station == "voxel":
		var lbar_w := 28.0 if _is_compact else 36.0
		var g_side := floorf(minf(work_h, lw - lbar_w - 6.0) / 8.0) * 8.0
		var total_vx_w := g_side + 6.0 + lbar_w
		var gx := roundf(lx + (lw - total_vx_w) * 0.5)
		var gy := roundf(work_top + (work_h - g_side) * 0.5)
		_voxel_grid_rect = Rect2(gx, gy, g_side, g_side)
		var lbx := gx + g_side + 6.0
		var lh := floorf((g_side - 3.0 * 7.0) / 8.0)
		for ly_i in range(8):
			# Draw layer 7 at top .. layer 0 at bottom so vertical bar matches physical Y height!
			var vis_row := 7 - ly_i
			_voxel_layer_rects.append(Rect2(lbx, gy + float(vis_row) * (lh + 3.0), lbar_w, lh))

		var vtools := [
			{"id": "sym", "label": "对称", "active": _voxel_symmetry},
			{"id": "dup_up", "label": "叠层", "active": false},
			{"id": "preset", "label": "换胚", "active": false},
			{"id": "erase", "label": "削块", "active": _voxel_eraser},
			{"id": "clear", "label": "清空", "active": false},
		]
		var tw_b := floorf((lw - 4.0 * 4.0) / 5.0)
		for ti in range(vtools.size()):
			var vt: Dictionary = vtools[ti]
			var cur_w := tw_b if ti < 4 else (lx + lw - (lx + float(ti) * (tw_b + 4.0)))
			_left_tool_rects.append({
				"id": String(vt["id"]),
				"label": String(vt["label"]),
				"active": bool(vt["active"]),
				"rect": Rect2(lx + float(ti) * (tw_b + 4.0), bot_y, cur_w, bot_h),
			})

	elif _craft_station == "pottery":
		_pottery_wheel_rect = Rect2(lx, work_top, lw, work_h)
		var p_presets := IsleCustomWoodcraftScript.POTTERY_PRESETS
		var pw_b := floorf((lw - 4.0 * 3.0) / 4.0)
		for pi in range(p_presets.size()):
			var pp := p_presets[pi]
			var cur_pw := pw_b if pi < 3 else (lx + lw - (lx + float(pi) * (pw_b + 4.0)))
			_left_tool_rects.append({
				"id": "pot_preset_%d" % pi,
				"label": String(pp["label"]),
				"active": false,
				"rect": Rect2(lx + float(pi) * (pw_b + 4.0), bot_y, cur_pw, bot_h),
			})

	else:
		var dslots := _get_design_slots()
		var d_cols := 2
		var d_rows := 2 if _is_compact else 3
		var d_per := d_cols * d_rows
		var tot_dp := maxi(1, int(ceil(float(dslots.size()) / float(d_per))))
		_design_page = clampi(_design_page, 0, tot_dp - 1)
		var d_gap := 4.0 if _is_compact else 6.0
		var dcw := floorf((lw - d_gap) * 0.5)
		var dch := floorf((work_h - d_gap * float(d_rows - 1)) / float(d_rows))
		var ds0 := _design_page * d_per
		for dk in range(mini(d_per, dslots.size() - ds0)):
			var dr_i := dk / d_cols
			var dc_i := dk % d_cols
			var ds_d := dslots[ds0 + dk] as Dictionary
			_design_card_rects.append({
				"id": String(ds_d.get("id", "")),
				"slot": ds_d,
				"rect": Rect2(lx + float(dc_i) * (dcw + d_gap), work_top + float(dr_i) * (dch + d_gap), dcw, dch),
			})
		var nav_w := 28.0 if _is_compact else 34.0
		_left_tool_rects.append({"id": "des_prev", "label": "‹", "active": false, "rect": Rect2(lx, bot_y, nav_w, bot_h)})
		_left_tool_rects.append({"id": "des_next", "label": "›", "active": false, "rect": Rect2(lx + nav_w + 4.0, bot_y, nav_w, bot_h)})
		var paint_x := lx + nav_w * 2.0 + 10.0
		_left_tool_rects.append({"id": "open_design", "label": "去画新图案", "active": false, "rect": Rect2(paint_x, bot_y, lx + lw - paint_x, bot_h)})

	# --- RIGHT BAY: Live 3D Turntable + Role/Form Options + Swatches/Flowers + Name + Cost + CTA ---
	var r_pad := 6.0 if _is_compact else 12.0
	var rx := right_x + r_pad
	var rw := right_w - r_pad * 2.0
	var ry := body_y + r_pad
	var cta_h := M.H_KEY_SM if _is_compact else M.H_KEY_MD
	_craft_btn_rect = Rect2(rx, body_y + body_h - cta_h - (6.0 if _is_compact else 8.0), rw, cta_h)

	var prev_h := clampf(floorf(body_h * (0.315 if _is_compact else 0.37)), 80.0, 158.0)
	_custom_preview_rect = Rect2(rx, ry, rw, prev_h)
	var rbtn_s := 20.0 if _is_compact else 24.0
	_custom_rot_btn_rect = Rect2(_custom_preview_rect.end.x - rbtn_s - 4.0, _custom_preview_rect.end.y - rbtn_s - 4.0, rbtn_s, rbtn_s)

	var row_gap := 4.0 if _is_compact else 7.0
	var opt_h := 22.0 if _is_compact else 26.0
	var opt_y := _custom_preview_rect.end.y + row_gap

	if _craft_station == "voxel":
		var roles := IsleCustomWoodcraftScript.VOXEL_ROLES
		var ow := floorf((rw - 4.0 * 3.0) / 4.0)
		for ri in range(roles.size()):
			var rd := roles[ri]
			var cur_ow := ow if ri < 3 else (rx + rw - (rx + float(ri) * (ow + 4.0)))
			_custom_opt_rects.append({"id": String(rd["id"]), "label": String(rd["label"]), "active": _voxel_role == String(rd["id"]), "rect": Rect2(rx + float(ri) * (ow + 4.0), opt_y, cur_ow, opt_h)})
	elif _craft_station == "pottery":
		var atts := IsleCustomWoodcraftScript.POTTERY_ATTACHMENTS
		var ow_p := floorf((rw - 3.0 * 4.0) / 5.0)
		for ai in range(atts.size()):
			var ad := atts[ai]
			_custom_opt_rects.append({"id": String(ad["id"]), "label": String(ad["label"]), "active": _pottery_attach == String(ad["id"]), "rect": Rect2(rx + float(ai) * (ow_p + 3.0), opt_y, ow_p, opt_h)})
		var sz_lbl := String(IsleCustomWoodcraftScript.POTTERY_SIZES[_pottery_size_idx % IsleCustomWoodcraftScript.POTTERY_SIZES.size()]["label"])
		var sx_p := rx + 4.0 * (ow_p + 3.0)
		_custom_opt_rects.append({"id": "__pot_size", "label": sz_lbl, "active": true, "rect": Rect2(sx_p, opt_y, rx + rw - sx_p, opt_h)})
	else:
		var forms := IsleCustomWoodcraftScript.DESIGN_FORMS
		var ow_d := floorf((rw - 3.0 * 4.0) / 5.0)
		for fi in range(forms.size()):
			var fd := forms[fi]
			_custom_opt_rects.append({"id": String(fd["id"]), "label": String(fd["label"]), "active": _design_form == String(fd["id"]), "rect": Rect2(rx + float(fi) * (ow_d + 3.0), opt_y, ow_d, opt_h)})
		var cx_d := rx + 4.0 * (ow_d + 3.0)
		_custom_opt_rects.append({"id": "__cutout", "label": "镂空" if _design_cutout_bg else "满幅", "active": _design_cutout_bg, "rect": Rect2(cx_d, opt_y, rx + rw - cx_d, opt_h)})

	var sw_y := opt_y + opt_h + row_gap
	var sw_h := 22.0 if _is_compact else 26.0
	if _craft_station == "voxel":
		var brushes := IsleCustomWoodcraftScript.VOXEL_BRUSHES
		var bw_s := floorf((rw - 3.0 * 7.0) / 8.0)
		for bi in range(brushes.size()):
			var bd := brushes[bi]
			_custom_swatch_rects.append({
				"brush_id": int(bd["id"]),
				"label": String(bd["label"]),
				"hex": String(bd["hex"]),
				"active": (not _voxel_eraser) and _voxel_brush == int(bd["id"]),
				"rect": Rect2(rx + float(bi) * (bw_s + 3.0), sw_y, bw_s, sw_h),
			})
	elif _craft_station == "pottery":
		var flw_w := minf(rw * 0.38, 88.0 if _is_compact else 118.0)
		var glz_avail := rw - flw_w - 5.0
		var n_glz := 6 if is_tiny else 8
		var gw_s := floorf((glz_avail - 3.0 * float(n_glz - 1)) / float(n_glz))
		for gi in range(mini(n_glz, IsleCustomWoodcraftScript.POTTERY_GLAZES.size())):
			var gd := IsleCustomWoodcraftScript.POTTERY_GLAZES[gi]
			_custom_swatch_rects.append({
				"ramp": String(gd["id"]),
				"label": String(gd["label"]),
				"hex": String(gd["hex"]),
				"active": _pottery_glaze == String(gd["id"]),
				"rect": Rect2(rx + float(gi) * (gw_s + 3.0), sw_y, gw_s, sw_h),
			})
		_custom_flower_rect = Rect2(rx + rw - flw_w, sw_y, flw_w, sw_h)
	else:
		var frames := IsleCustomWoodcraftScript.DESIGN_FRAMES
		var fw_s := floorf((rw - 4.0 * float(frames.size() - 1)) / float(frames.size()))
		for fi2 in range(frames.size()):
			var frd := frames[fi2]
			_custom_swatch_rects.append({
				"ramp": String(frd["ramp"]),
				"label": String(frd["label"]),
				"hex": String(frd["hex"]),
				"active": _design_frame_ramp == String(frd["ramp"]),
				"rect": Rect2(rx + float(fi2) * (fw_s + 4.0), sw_y, fw_s, sw_h),
			})

	var nm_y := sw_y + sw_h + row_gap
	var nm_h := 24.0 if _is_compact else 26.0
	var auth_w := minf(rw * 0.38, 88.0 if _is_compact else 116.0)
	_custom_name_rect = Rect2(rx, nm_y, rw - auth_w - 5.0, nm_h)
	_custom_author_rect = Rect2(_custom_name_rect.end.x + 5.0, nm_y, auth_w, nm_h)


func _collect_hit_rects() -> Dictionary:
	var hits: Dictionary = {"close": _close_rect, "cta": _craft_btn_rect}
	if _cat_filter != "custom":
		hits["filter"] = _filter_rect
	for ti in range(_tab_rects.size()):
		hits["tab_%d" % ti] = _tab_rects[ti]
	for ci in range(_card_rects.size()):
		hits["card_%d" % ci] = _card_rects[ci]["rect"] as Rect2
	for bi in range(_batch_rects.size()):
		hits["batch_%d" % bi] = _batch_rects[bi]
	if _cat_filter == "custom":
		for si in range(_station_tab_rects.size()):
			hits["st_%d" % si] = _station_tab_rects[si]["rect"] as Rect2
		for li in range(_left_tool_rects.size()):
			hits["ltool_%d" % li] = _left_tool_rects[li]["rect"] as Rect2
		for yi in range(_voxel_layer_rects.size()):
			hits["vlay_%d" % yi] = _voxel_layer_rects[yi]
		for di in range(_design_card_rects.size()):
			hits["dcard_%d" % di] = _design_card_rects[di]["rect"] as Rect2
		if _custom_rot_btn_rect.has_area():
			hits["c_rot"] = _custom_rot_btn_rect
		for oi in range(_custom_opt_rects.size()):
			hits["c_opt_%d" % oi] = _custom_opt_rects[oi]["rect"] as Rect2
		for wi in range(_custom_swatch_rects.size()):
			hits["c_sw_%d" % wi] = _custom_swatch_rects[wi]["rect"] as Rect2
		if _custom_flower_rect.has_area():
			hits["c_flw"] = _custom_flower_rect
	var pr: Rect2 = _pag_rects.get("prev_rect", Rect2()) as Rect2
	var nr: Rect2 = _pag_rects.get("next_rect", Rect2()) as Rect2
	if pr.has_area():
		hits["pag_prev"] = pr
	if nr.has_area():
		hits["pag_next"] = nr
	return hits


# ==============================================================================
# Tactile Sculpting & GUI Input
# ==============================================================================
func _apply_voxel_cell_at_pos(mp: Vector2, val: int) -> bool:
	if not _voxel_grid_rect.has_point(mp):
		return false
	var cell_w := _voxel_grid_rect.size.x / 8.0
	var cx := clampi(int(floor((mp.x - _voxel_grid_rect.position.x) / maxf(1.0, cell_w))), 0, 7)
	var cz := clampi(int(floor((mp.y - _voxel_grid_rect.position.y) / maxf(1.0, cell_w))), 0, 7)
	var idx := IsleCustomWoodcraftScript.vox_idx(cx, _voxel_layer, cz)
	var changed := false
	if int(_voxel_grid[idx]) != val:
		_voxel_grid[idx] = val
		changed = true
	if _voxel_symmetry:
		var mx := 7 - cx
		var midx := IsleCustomWoodcraftScript.vox_idx(mx, _voxel_layer, cz)
		if int(_voxel_grid[midx]) != val:
			_voxel_grid[midx] = val
			changed = true
	if changed:
		_refresh_custom_payload(true)
		queue_redraw()
	return true


func _apply_pottery_pull_at_pos(mp: Vector2) -> bool:
	if not _pottery_wheel_rect.has_point(mp):
		return false
	var pad_v := 10.0
	var usable_h := maxf(24.0, _pottery_wheel_rect.size.y - pad_v * 2.0)
	var t_norm := clampf((_pottery_wheel_rect.end.y - pad_v - mp.y) / usable_h, 0.0, 1.0)
	var ri := clampi(int(round(t_norm * float(IsleCustomWoodcraftScript.POTTERY_RINGS - 1))), 0, IsleCustomWoodcraftScript.POTTERY_RINGS - 1)
	var cx := _pottery_wheel_rect.position.x + _pottery_wheel_rect.size.x * 0.5
	var max_px_r := maxf(24.0, _pottery_wheel_rect.size.x * 0.43)
	var target_r := clampf(absf(mp.x - cx) / max_px_r * 0.38, 0.075, 0.39)
	_pottery_radii[ri] = snappedf(target_r, 0.005)
	if ri > 0:
		_pottery_radii[ri - 1] = snappedf(lerpf(_pottery_radii[ri - 1], target_r, 0.28), 0.005)
	if ri + 1 < IsleCustomWoodcraftScript.POTTERY_RINGS:
		_pottery_radii[ri + 1] = snappedf(lerpf(_pottery_radii[ri + 1], target_r, 0.28), 0.005)
	_refresh_custom_payload(true)
	queue_redraw()
	return true


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		if (event as InputEventKey).keycode == KEY_ESCAPE:
			if _custom_name_edit != null and _custom_name_edit.has_focus():
				_custom_name_edit.release_focus()
				accept_event()
				return
			close_modal()
			accept_event()
			return

	if _cat_filter == "custom" and event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _dragging_preview:
			var dx := mm.position.x - _drag_last_x
			_drag_last_x = mm.position.x
			_preview_yaw_deg = wrapf(_preview_yaw_deg + dx * 0.85, -180.0, 180.0)
			_rebuild_custom_3d_preview(false)
			queue_redraw()
			accept_event()
			return
		if _painting_voxel:
			_apply_voxel_cell_at_pos(mm.position, _paint_voxel_val)
			accept_event()
			return
		if _sculpting_pottery:
			_apply_pottery_pull_at_pos(mm.position)
			accept_event()
			return

	if event is InputEventMouseButton and not (event as InputEventMouseButton).pressed:
		if _dragging_preview or _painting_voxel or _sculpting_pottery:
			_dragging_preview = false
			_painting_voxel = false
			_sculpting_pottery = false
			accept_event()
			return

	_kstate.update(self, event, _collect_hit_rects())
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		var mp := mb.position
		if _custom_name_edit != null and _custom_name_edit.has_focus() and not _custom_name_rect.has_point(mp):
			_custom_name_edit.release_focus()

		if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			if _cat_filter == "custom" and _craft_station == "voxel" and _voxel_grid_rect.has_point(mp):
				_voxel_layer = clampi(_voxel_layer + 1, 0, 7)
				ValleyPocketUiTheme.play_sfx("tab", self)
				queue_redraw()
				accept_event()
				return
			if _page > 0:
				_page -= 1
				ValleyPocketUiTheme.play_sfx("tab", self)
			queue_redraw()
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			if _cat_filter == "custom" and _craft_station == "voxel" and _voxel_grid_rect.has_point(mp):
				_voxel_layer = clampi(_voxel_layer - 1, 0, 7)
				ValleyPocketUiTheme.play_sfx("tab", self)
				queue_redraw()
				accept_event()
				return
			_page += 1
			ValleyPocketUiTheme.play_sfx("tab", self)
			queue_redraw()
			accept_event()
			return

		if mb.button_index == MOUSE_BUTTON_RIGHT:
			if _cat_filter == "custom" and _craft_station == "voxel" and _voxel_grid_rect.has_point(mp):
				_painting_voxel = true
				_paint_voxel_val = 0
				_apply_voxel_cell_at_pos(mp, 0)
				ValleyPocketUiTheme.play_sfx("tab", self)
				accept_event()
				return
			close_modal()
			accept_event()
			return

		if mb.button_index != MOUSE_BUTTON_LEFT:
			return

		if _close_rect.has_point(mp) or not _panel_rect.has_point(mp):
			close_modal()
			accept_event()
			return
		if _cat_filter != "custom" and _filter_rect.has_point(mp):
			_only_craftable = not _only_craftable
			_page = 0
			_ensure_valid_selection()
			ValleyPocketUiTheme.play_sfx("tab", self)
			queue_redraw()
			accept_event()
			return
		for ti in range(_tab_rects.size()):
			if _tab_rects[ti].has_point(mp):
				var next_tab := String(CAT_TABS[ti]["id"])
				if next_tab == "custom" and station_mode == "stove":
					ValleyPocketUiTheme.play_sfx("cancel", self)
					accept_event()
					return
				if next_tab != _cat_filter:
					_cat_filter = next_tab
					_page = 0
					_ensure_valid_selection()
					if _cat_filter == "custom":
						_refresh_custom_payload(false)
					_compute_layout()
					_sync_name_edit_visibility()
					if _cat_filter == "custom":
						_rebuild_custom_3d_preview(true)
					ValleyPocketUiTheme.play_sfx("tab", self)
					queue_redraw()
				accept_event()
				return

		if _cat_filter == "custom":
			_handle_custom_studio_click(mp)
			return

		var pr: Rect2 = _pag_rects.get("prev_rect", Rect2()) as Rect2
		var nr: Rect2 = _pag_rects.get("next_rect", Rect2()) as Rect2
		if pr.has_area() and pr.has_point(mp):
			if _page > 0:
				_page -= 1
				ValleyPocketUiTheme.play_sfx("tab", self)
			queue_redraw()
			accept_event()
			return
		if nr.has_area() and nr.has_point(mp):
			_page += 1
			ValleyPocketUiTheme.play_sfx("tab", self)
			queue_redraw()
			accept_event()
			return

		for cd in _card_rects:
			if (cd["rect"] as Rect2).has_point(mp):
				_selected_recipe_id = String(cd["recipe_id"])
				_batch_qty = 1
				ValleyPocketUiTheme.play_sfx("press", self)
				queue_redraw()
				accept_event()
				return
		for bi in range(_batch_rects.size()):
			if _batch_rects[bi].has_point(mp):
				_batch_qty = bi + 1
				ValleyPocketUiTheme.play_sfx("tab", self)
				queue_redraw()
				accept_event()
				return
		if at_workbench and _craft_btn_rect.has_point(mp) and _craft_anim_t < 0.0 and not _selected_recipe_id.is_empty():
			var st_k := "cooking" if station_mode == "stove" else "craft"
			if bool(diy.can_craft_on(_selected_recipe_id, pockets, st_k, _batch_qty).get("ok", false)):
				_pending_mode = "craft"
				_pending_craft_id = _selected_recipe_id
				_pending_craft_qty = _batch_qty
				_craft_anim_t = 0.0
				ValleyPocketUiTheme.play_sfx("confirm", self)
				queue_redraw()
			accept_event()


func _handle_custom_studio_click(mp: Vector2) -> void:
	for st_d in _station_tab_rects:
		if (st_d["rect"] as Rect2).has_point(mp):
			var nst := String(st_d["id"])
			if nst != _craft_station:
				_switch_craft_station(nst, true)
				_compute_layout()
				queue_redraw()
			accept_event()
			return

	if _custom_rot_btn_rect.has_point(mp):
		_preview_yaw_deg = wrapf(_preview_yaw_deg + 45.0, -180.0, 180.0)
		_rebuild_custom_3d_preview(false)
		ValleyPocketUiTheme.play_sfx("tab", self)
		queue_redraw()
		accept_event()
		return
	if _custom_preview_rect.has_point(mp):
		_dragging_preview = true
		_drag_last_x = mp.x
		accept_event()
		return

	# Left Interactive Sculpting Pads
	if _craft_station == "voxel":
		if _voxel_grid_rect.has_point(mp):
			_painting_voxel = true
			_paint_voxel_val = 0 if _voxel_eraser else _voxel_brush
			_apply_voxel_cell_at_pos(mp, _paint_voxel_val)
			ValleyPocketUiTheme.play_sfx("press", self)
			accept_event()
			return
		for ly_i in range(_voxel_layer_rects.size()):
			if _voxel_layer_rects[ly_i].has_point(mp):
				_voxel_layer = ly_i
				ValleyPocketUiTheme.play_sfx("tab", self)
				queue_redraw()
				accept_event()
				return
	elif _craft_station == "pottery":
		if _pottery_wheel_rect.has_point(mp):
			_sculpting_pottery = true
			_apply_pottery_pull_at_pos(mp)
			ValleyPocketUiTheme.play_sfx("press", self)
			accept_event()
			return
	else:
		for dc in _design_card_rects:
			if (dc["rect"] as Rect2).has_point(mp):
				var did := String(dc["id"])
				if did != _design_selected_id:
					_design_selected_id = did
					var ds := dc["slot"] as Dictionary
					_set_custom_name_programmatic(_default_design_item_name(String(ds.get("name", "像素"))))
					_refresh_custom_payload(true)
					ValleyPocketUiTheme.play_sfx("press", self)
					queue_redraw()
				accept_event()
				return

	# Left Bottom Tool Buttons
	for lt in _left_tool_rects:
		if (lt["rect"] as Rect2).has_point(mp):
			_activate_left_tool(String(lt["id"]))
			accept_event()
			return

	# Right Options & Swatches
	for op in _custom_opt_rects:
		if (op["rect"] as Rect2).has_point(mp):
			_activate_right_option(String(op["id"]))
			accept_event()
			return

	for sw in _custom_swatch_rects:
		if (sw["rect"] as Rect2).has_point(mp):
			if _craft_station == "voxel":
				_voxel_eraser = false
				_voxel_brush = int(sw["brush_id"])
			elif _craft_station == "pottery":
				_pottery_glaze = String(sw["ramp"])
				_refresh_custom_payload(true)
			else:
				_design_frame_ramp = String(sw["ramp"])
				_refresh_custom_payload(true)
			_compute_layout()
			ValleyPocketUiTheme.play_sfx("press", self)
			queue_redraw()
			accept_event()
			return

	if _craft_station == "pottery" and _custom_flower_rect.has_area() and _custom_flower_rect.has_point(mp):
		var flws := IsleCustomWoodcraftScript.scan_pocket_flowers(pockets, db)
		var cur_fi := 0
		for fi in range(flws.size()):
			if String(flws[fi]["id"]) == _pottery_flower_id:
				cur_fi = fi
				break
		var nxt_fi := (cur_fi + 1) % flws.size()
		_pottery_flower_id = String(flws[nxt_fi]["id"])
		_refresh_custom_payload(true)
		ValleyPocketUiTheme.play_sfx("tab", self)
		queue_redraw()
		accept_event()
		return

	if _craft_btn_rect.has_point(mp) and _craft_anim_t < 0.0:
		_refresh_custom_payload(false)
		var chk := IsleCustomWoodcraftScript.can_craft_custom(_active_custom_payload, pockets, ugc_registry_ref, at_workbench, station_mode)
		if bool(chk.get("ok", false)):
			_pending_mode = "custom"
			_pending_custom_payload = _active_custom_payload.duplicate(true)
			_craft_anim_t = 0.0
			ValleyPocketUiTheme.play_sfx("confirm", self)
			queue_redraw()
		else:
			ValleyPocketUiTheme.play_sfx("cancel", self)
		accept_event()


func _activate_left_tool(tid: String) -> void:
	if tid == "sym":
		_voxel_symmetry = not _voxel_symmetry
	elif tid == "erase":
		_voxel_eraser = not _voxel_eraser
	elif tid == "dup_up":
		var dst_y := mini(7, _voxel_layer + 1)
		if dst_y != _voxel_layer:
			for z in range(8):
				for x in range(8):
					_voxel_grid[IsleCustomWoodcraftScript.vox_idx(x, dst_y, z)] = _voxel_grid[IsleCustomWoodcraftScript.vox_idx(x, _voxel_layer, z)]
			_voxel_layer = dst_y
			_refresh_custom_payload(true)
	elif tid == "preset":
		_voxel_preset_idx = (_voxel_preset_idx + 1) % IsleCustomWoodcraftScript.VOXEL_PRESETS.size()
		var vp := IsleCustomWoodcraftScript.VOXEL_PRESETS[_voxel_preset_idx]
		_voxel_grid = IsleCustomWoodcraftScript.make_voxel_preset(String(vp["id"]))
		_voxel_role = String(vp["role"])
		_set_custom_name_programmatic(String(vp["default_name"]))
		_refresh_custom_payload(true)
	elif tid == "clear":
		_voxel_grid = IsleCustomWoodcraftScript.make_empty_voxel_grid()
		_voxel_layer = 0
		_voxel_eraser = false
		_refresh_custom_payload(true)
	elif tid.begins_with("pot_preset_"):
		var pidx := clampi(int(tid.trim_prefix("pot_preset_")), 0, IsleCustomWoodcraftScript.POTTERY_PRESETS.size() - 1)
		var pp := IsleCustomWoodcraftScript.POTTERY_PRESETS[pidx]
		_pottery_radii.clear()
		for rv in (pp["radii"] as Array):
			_pottery_radii.append(float(rv))
		_set_custom_name_programmatic(String(pp["name"]))
		_refresh_custom_payload(true)
	elif tid == "des_prev":
		_design_page = maxi(0, _design_page - 1)
	elif tid == "des_next":
		_design_page += 1
	elif tid == "open_design":
		ValleyPocketUiTheme.play_sfx("confirm", self)
		open_design_requested.emit()
		return
	_compute_layout()
	ValleyPocketUiTheme.play_sfx("tab", self)
	queue_redraw()


func _activate_right_option(oid: String) -> void:
	if _craft_station == "voxel":
		_voxel_role = oid
		if oid == "wall":
			_preview_yaw_deg = 0.0
	elif _craft_station == "pottery":
		if oid == "__pot_size":
			_pottery_size_idx = (_pottery_size_idx + 1) % IsleCustomWoodcraftScript.POTTERY_SIZES.size()
		else:
			_pottery_attach = oid
	else:
		if oid == "__cutout":
			_design_cutout_bg = not _design_cutout_bg
		else:
			_design_form = oid
			if oid == "wall_frame":
				_preview_yaw_deg = 0.0
			var ds := _get_active_design_slot()
			_set_custom_name_programmatic(_default_design_item_name(String(ds.get("name", "像素"))))
	_refresh_custom_payload(true)
	_compute_layout()
	ValleyPocketUiTheme.play_sfx("tab", self)
	queue_redraw()


# ==============================================================================
# Drawing
# ==============================================================================
func _draw() -> void:
	if not is_open or db == null or diy == null or pockets == null:
		return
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

	M.draw_rainbow_emblem(self, Vector2(px + pad, roundf(py + pad + (_close_rect.size.y - 14.0) * 0.5)), 10.0)
	var title: String = "料理灶台" if station_mode == "stove" else ("手作造物台" if _cat_filter == "custom" else ("工作台工坊" if at_workbench else "配方手帐"))
	M.draw_text(self, f, Vector2(px + pad + 24.0, M.text_baseline_y(py + pad, _close_rect.size.y, 12)), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)

	if _cat_filter == "custom":
		var st_badge := "立体木雕" if _craft_station == "voxel" else ("陶艺拉坯" if _craft_station == "pottery" else "像素立牌")
		var bw_hdr := clampf(M.measure_text_px(st_badge, 12) + 44.0, 84.0, 126.0)
		M.draw_badge_pill(self, Rect2(_close_rect.position.x - M.SP_8 - bw_hdr, py + pad + 1.0, bw_hdr, _close_rect.size.y - 2.0), "sparkle", st_badge)
	else:
		var cnt_s := "%d/%d" % [diy.learned_recipes.size(), db.recipes.size()]
		var cnt_w := clampf(M.measure_text_px(cnt_s, 12) + 44.0, 72.0, 116.0)
		var cnt_right := _filter_rect.position.x - M.SP_8
		M.draw_badge_pill(self, Rect2(cnt_right - cnt_w, py + pad + 1.0, cnt_w, _close_rect.size.y - 2.0), "diy_card", cnt_s)
		M.draw_icon_keycap(self, _filter_rect, "check", "" if is_tiny else "可制", "mint" if _only_craftable else "normal", _kstate.is_pressed("filter"), _kstate.is_hovered("filter"))
	M.draw_icon_keycap(self, _close_rect, "close", "", "normal", _kstate.is_pressed("close"), _kstate.is_hovered("close"))

	for ti in range(CAT_TABS.size()):
		var tid := String(CAT_TABS[ti]["id"])
		var active := (tid == _cat_filter)
		var locked_custom := (tid == "custom" and station_mode == "stove")
		var tone := "mint" if active else ("locked" if locked_custom else ("gold" if (tid == "custom" and at_workbench) or (tid == "cooking" and station_mode == "stove") else "normal"))
		var tlbl := String(CAT_TABS[ti]["label"])
		var tk := "tab_%d" % ti
		M.draw_icon_keycap(self, _tab_rects[ti], String(CAT_TABS[ti]["icon"]), tlbl, tone, _kstate.is_pressed(tk), _kstate.is_hovered(tk))

	var body_y := _tab_rects[0].end.y + M.SP_8
	var body_h := py + ph - pad - body_y
	var split_gap := M.SP_12 if _tier != M.TIER_DESKTOP else M.SP_16
	var inner_w := pw - pad * 2.0

	if _cat_filter == "custom":
		var left_cw := 236.0 if is_tiny else (284.0 if _tier == M.TIER_WIDE_SHORT else floorf((inner_w - split_gap) * 0.49))
		var left_cr := Rect2(px + pad, body_y, left_cw, body_h)
		var right_cx := left_cr.end.x + split_gap
		var right_cr := Rect2(right_cx, body_y, px + pw - pad - right_cx, body_h)
		M.draw_lcd_screen(self, left_cr, false, true)
		M.draw_lcd_screen(self, right_cr, false, true)
		_draw_custom_studio_mode(f, left_cr, right_cr)
		return

	var left_w := 260.0 if is_tiny else (324.0 if _tier == M.TIER_WIDE_SHORT else floorf((inner_w - split_gap) * 0.54))
	var left_r := Rect2(px + pad, body_y, left_w, body_h)
	M.draw_lcd_screen(self, left_r, false, true)
	var right_x := left_r.end.x + split_gap
	var right_r := Rect2(right_x, body_y, px + pw - pad - right_x, body_h)
	M.draw_lcd_screen(self, right_r, false, true)

	var cols := 3 if is_tiny else 4
	var per_page := cols * 3
	var pag_h := 20.0 if _tier != M.TIER_DESKTOP else M.H_KEY_SM
	var pag_r := Rect2(left_r.position.x + M.SP_8, left_r.end.y - pag_h - M.SP_4, left_r.size.x - M.SP_16, pag_h)

	for ci in range(_card_rects.size()):
		var cd := _card_rects[ci]
		var cr := cd["rect"] as Rect2
		var rid := String(cd["recipe_id"])
		var rec := db.get_recipe(rid)
		var out_id := String(rec.get("output", ""))
		var is_sel := (rid == _selected_recipe_id)
		var rec_st := String(rec.get("workbench_kind", "craft"))
		var cur_st := "cooking" if station_mode == "stove" else "craft"
		var can_mk := bool(diy.can_craft_on(rid, pockets, cur_st if at_workbench else rec_st, 1).get("ok", false))
		var ck := "card_%d" % ci
		var cf := M.draw_keycap(self, cr, "mint" if is_sel else "normal", _kstate.is_pressed(ck), _kstate.is_hovered(ck))
		if is_sel:
			M.draw_focus_brackets(self, cr, 0.0, M.COL_HOT)
		var thumb: Texture2D = thumb_baker.get_thumb(out_id) if (thumb_baker != null and thumb_baker.has_method("get_thumb")) else null
		var avail_h := maxf(24.0, cf.size.y - 16.0)
		if thumb != null:
			M.draw_pixel_thumb(self, thumb, Rect2(cf.position.x + 2.0, cf.position.y + 1.0, cf.size.x - 4.0, avail_h))
		M.draw_led(self, Vector2(cf.end.x - 9.0, cf.position.y + 3.0), can_mk)
		var short_nm := M.fit_text_px(db.get_item_name(out_id), cf.size.x - 6.0, 12)
		M.draw_text(self, f, Vector2(cf.position.x + 2.0, cf.end.y - 3.0), short_nm, HORIZONTAL_ALIGNMENT_CENTER, cf.size.x - 4.0, 12, M.COL_ON_INK if is_sel else (M.COL_INK_DEEP if can_mk else M.COL_SCREEN_DIM))

	var total_p := maxi(1, int(ceil(float(_filtered_recipes().size()) / float(per_page))))
	_pag_rects = M.draw_pagination_bar(self, pag_r, _page, total_p, is_tiny, _kstate)

	if _selected_recipe_id.is_empty():
		M.draw_empty_state(self, right_r, "diy_card", "暂无配方", "拾取漂流瓶或探索家园可学会新配方")
		return

	var srec := db.get_recipe(_selected_recipe_id)
	var sout := String(srec.get("output", ""))
	var out_qty := maxi(1, int(srec.get("qty", 1)))
	var lpad := 10.0
	var rx := right_r.position.x + lpad
	var ry := right_r.position.y + lpad
	var rw := right_r.size.x - lpad * 2.0
	var pbox := 48.0 if _tier != M.TIER_DESKTOP else 56.0
	M._draw_chamfer_rect(self, rx, ry, pbox, pbox, 2.0, M.COL_RULE)
	draw_rect(Rect2(rx + 1.0, ry + 1.0, pbox - 2.0, pbox - 2.0), Color("#F3EFE2"), true)
	var thumb_big: Texture2D = thumb_baker.get_thumb(sout) if (thumb_baker != null and thumb_baker.has_method("get_thumb")) else null
	if thumb_big != null:
		M.draw_pixel_thumb(self, thumb_big, Rect2(rx + 2.0, ry + 2.0, pbox - 4.0, pbox - 4.0))
	var ix0 := rx + pbox + 10.0
	var tw_info := rx + rw - ix0
	M.draw_text(self, f, Vector2(ix0, ry + 14.0), M.fit_text_px(db.get_item_name(sout), tw_info, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)
	var qty_s := "×%d" % (out_qty * _batch_qty)
	var qty_w := minf(tw_info, maxf(62.0, M.measure_text_px(qty_s, 12) + 42.0))
	M.draw_badge_pill(self, Rect2(ix0, ry + 21.0, qty_w, 19.0), "cube_plus", qty_s, Color("#EDF6EE"), Color("#A9D2B2"), M.COL_ACCENT_TEXT)
	var ed_pts := db.get_edible_stamina(sout)
	if ed_pts > 0 and String(srec.get("workbench_kind", "craft")) == "cooking":
		var ed_s := "体力+%d" % ed_pts
		var ed_w := maxf(76.0, M.measure_text_px(ed_s, 12) + 42.0)
		if ix0 + qty_w + 5.0 + ed_w <= rx + rw + 2.0:
			M.draw_badge_pill(self, Rect2(ix0 + qty_w + 5.0, ry + 21.0, ed_w, 19.0), "apple", ed_s, Color("#FDF3E7"), Color("#E6B08E"), M.COL_HOT_SIDE)
		elif pbox >= 54.0:
			M.draw_badge_pill(self, Rect2(ix0, ry + 42.0, minf(tw_info, ed_w), 19.0), "apple", ed_s, Color("#FDF3E7"), Color("#E6B08E"), M.COL_HOT_SIDE)
	else:
		var sp_v := db.get_sell_price(sout)
		if sp_v > 0:
			var sp_s := "%d G" % sp_v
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
	var ing_bottom := (_batch_rects[0].position.y - 5.0) if not _batch_rects.is_empty() else (_craft_btn_rect.position.y - 6.0)
	var avail_ing_h := maxf(20.0, ing_bottom - ing_top)
	var ingr := srec.get("ingredients", {}) as Dictionary
	_draw_ingredients_block(f, rx, rw, ing_top, ing_bottom, avail_ing_h, ingr, _batch_qty)

	for bi in range(_batch_rects.size()):
		var active := (_batch_qty == bi + 1)
		var bk := "batch_%d" % bi
		M.draw_icon_keycap(self, _batch_rects[bi], "", "×%d" % (bi + 1), "mint" if active else "normal", _kstate.is_pressed(bk), _kstate.is_hovered(bk))

	var is_cook_rec := (String(srec.get("workbench_kind", "craft")) == "cooking")
	if _craft_anim_t >= 0.0:
		var frac := clampf(_craft_anim_t / 0.55, 0.0, 1.0)
		M.draw_segmented_meter(self, _craft_btn_rect, frac, 10)
		M.draw_text(self, f, Vector2(_craft_btn_rect.position.x, _craft_btn_rect.position.y - 4.0), "烹饪中..." if is_cook_rec else "制作中...", HORIZONTAL_ALIGNMENT_CENTER, _craft_btn_rect.size.x, 12, M.COL_ACCENT_TEXT)
	else:
		var cur_st2 := "cooking" if station_mode == "stove" else "craft"
		var chk := diy.can_craft_on(_selected_recipe_id, pockets, cur_st2, _batch_qty)
		var can_now := at_workbench and bool(chk.get("ok", false))
		var blbl := "烹饪" if is_cook_rec else "制作"
		if not at_workbench:
			blbl = "需在灶台" if is_cook_rec else "需在工作台"
		elif not can_now:
			var rsn := String(chk.get("reason", ""))
			if rsn == "wrong_station":
				blbl = "需在灶台" if is_cook_rec else "需在工作台"
			elif rsn == "cooking_locked":
				blbl = "未解锁"
			elif rsn == "pocket_full":
				blbl = "口袋已满"
			else:
				blbl = "材料不足"
		M.draw_icon_keycap(self, _craft_btn_rect, "cooking_pot" if is_cook_rec else "hammer", blbl, "coral" if can_now else "locked", can_now and _kstate.is_pressed("cta"), can_now and _kstate.is_hovered("cta"))


func _draw_ingredients_block(f: Font, rx: float, rw: float, ing_top: float, ing_bottom: float, avail_ing_h: float, ingr: Dictionary, mult_qty: int, force_two_col: bool = false) -> void:
	var ing_keys := ingr.keys()
	var n_ing := ing_keys.size()
	if n_ing <= 0:
		return
	var use_two_col := force_two_col or (n_ing >= 3 and avail_ing_h < float(n_ing) * 21.0)
	if use_two_col:
		var n_rows := int(ceil(float(n_ing) * 0.5))
		var rh2 := clampf(floorf((avail_ing_h - float(maxi(0, n_rows - 1)) * 3.0) / float(maxi(1, n_rows))), 16.0, 26.0)
		var cw2 := floorf((rw - 6.0) * 0.5)
		for idx_i in range(n_ing):
			var iid := String(ing_keys[idx_i])
			var need := int(ingr[iid]) * mult_qty
			var have := pockets.count_item(iid)
			var ok_i := have >= need
			var col_i := idx_i % 2
			var row_i := idx_i / 2
			var cx_i := rx + float(col_i) * (cw2 + 6.0)
			var cy_i := ing_top + float(row_i) * (rh2 + 3.0)
			if cy_i + rh2 > ing_bottom + 2.0:
				break
			var ith: Texture2D = thumb_baker.get_thumb(iid) if (thumb_baker != null and thumb_baker.has_method("get_thumb")) else null
			var ic_s2 := 16.0
			if ith != null:
				M.draw_pixel_thumb(self, ith, Rect2(cx_i, roundf(cy_i + (rh2 - ic_s2) * 0.5), ic_s2, ic_s2))
			var ty_r2 := M.text_baseline_y(cy_i, rh2, 12)
			var cnt_t := "%d/%d" % [have, need]
			var cnt_tw := M.measure_text_px(cnt_t, 12) + 4.0
			var nm_w2 := maxf(24.0, cw2 - ic_s2 - cnt_tw - 6.0)
			M.draw_text(self, f, Vector2(cx_i + ic_s2 + 4.0, ty_r2), M.fit_text_px(db.get_item_name(iid), nm_w2, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_INK)
			M.draw_text(self, f, Vector2(cx_i + cw2 - cnt_tw, ty_r2), cnt_t, HORIZONTAL_ALIGNMENT_RIGHT, cnt_tw, 12, M.COL_ACCENT_TEXT if ok_i else M.COL_DANGER)
			M.draw_hairline(self, cx_i, cy_i + rh2, cw2)
	else:
		var row_h := clampf(floorf((avail_ing_h - float(maxi(0, n_ing - 1)) * 2.0) / float(n_ing)), 18.0, 28.0)
		var ic_sz := 16.0 if row_h < 25.0 else 20.0
		var iy := ing_top
		for idx_i in range(n_ing):
			var iid := String(ing_keys[idx_i])
			var need := int(ingr[iid]) * mult_qty
			var have := pockets.count_item(iid)
			var ok_i := have >= need
			var ith: Texture2D = thumb_baker.get_thumb(iid) if (thumb_baker != null and thumb_baker.has_method("get_thumb")) else null
			if ith != null:
				M.draw_pixel_thumb(self, ith, Rect2(rx, roundf(iy + (row_h - ic_sz) * 0.5), ic_sz, ic_sz))
			var ty_r := M.text_baseline_y(iy, row_h, 12)
			M.draw_text(self, f, Vector2(rx + ic_sz + 8.0, ty_r), M.fit_text_px(db.get_item_name(iid), rw - ic_sz - 70.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_INK)
			M.draw_text(self, f, Vector2(rx + rw - 60.0, ty_r), "%d / %d" % [have, need], HORIZONTAL_ALIGNMENT_RIGHT, 60.0, 12, M.COL_ACCENT_TEXT if ok_i else M.COL_DANGER)
			M.draw_hairline(self, rx, iy + row_h, rw)
			iy += row_h + 2.0


func _draw_custom_studio_mode(f: Font, _left_r: Rect2, right_r: Rect2) -> void:
	# 1. Left Top 3-Station Tabs: [木雕] [陶轮] [立牌]
	for si in range(_station_tab_rects.size()):
		var st_d := _station_tab_rects[si]
		var is_act := (String(st_d["id"]) == _craft_station)
		var sk := "st_%d" % si
		M.draw_icon_keycap(self, st_d["rect"] as Rect2, String(st_d["icon"]), String(st_d["label"]), "mint" if is_act else "normal", _kstate.is_pressed(sk), _kstate.is_hovered(sk))

	# 2. Left Interactive Tactile Workspace
	if _craft_station == "voxel":
		_draw_voxel_sculpt_canvas(f)
	elif _craft_station == "pottery":
		_draw_pottery_wheel_canvas(f)
	else:
		_draw_design_extruder_cards(f)

	for li in range(_left_tool_rects.size()):
		var lt := _left_tool_rects[li]
		var lr := lt["rect"] as Rect2
		var lk := "ltool_%d" % li
		var ic_l := "shirt_pen" if String(lt["id"]) == "open_design" else ""
		M.draw_icon_keycap(self, lr, ic_l, String(lt["label"]), "mint" if bool(lt["active"]) else "normal", _kstate.is_pressed(lk), _kstate.is_hovered(lk))

	# 3. Right Top: Live 3D Turntable Preview
	draw_rect(_custom_preview_rect, Color("#DCEAF2"), true)
	var vp_tex: Texture2D = _custom_vp.get_texture() if (_custom_vp != null and DisplayServer.get_name() != "headless") else _cpu_preview_tex
	if vp_tex != null:
		draw_texture_rect(vp_tex, _custom_preview_rect, false)
	M._draw_round_box(self, _custom_preview_rect, Color(0, 0, 0, 0), M.COL_RULE, 1, 5)

	if bool(_active_custom_payload.get("ok", false)):
		var aabb_d: Dictionary = _active_custom_payload.get("aabb", {}) as Dictionary
		var sz_a: Array = aabb_d.get("size", [1.0, 1.0, 1.0]) as Array
		var sx := float(sz_a[0]) if sz_a.size() >= 1 else 1.0
		var sz := float(sz_a[2]) if sz_a.size() >= 3 else 1.0
		var pl_zh := IsleCustomWoodcraftScript.place_label_zh(String(_active_custom_payload.get("place", "floor")))
		var dim_txt := "%s×%sm · %s" % [String.num(sx, 1), String.num(sz, 1), pl_zh]
		var dim_w := minf(_custom_preview_rect.size.x - 10.0, M.measure_text_px(dim_txt, 12) + 14.0)
		var dim_r := Rect2(_custom_preview_rect.position.x + 5.0, _custom_preview_rect.position.y + 5.0, dim_w, 18.0)
		M._draw_round_box(self, dim_r, Color(0.98, 0.96, 0.91, 0.88), M.COL_RULE, 1, 4)
		M.draw_text(self, f, Vector2(dim_r.position.x + 7.0, M.text_baseline_y(dim_r.position.y, dim_r.size.y, 12)), M.fit_text_px(dim_txt, dim_w - 12.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)
	else:
		M.draw_text(self, f, Vector2(_custom_preview_rect.position.x, M.text_baseline_y(_custom_preview_rect.position.y, _custom_preview_rect.size.y, 12)), "左键在左侧放置木块", HORIZONTAL_ALIGNMENT_CENTER, _custom_preview_rect.size.x, 12, M.COL_SCREEN_DIM)

	M.draw_icon_keycap(self, _custom_rot_btn_rect, "lifebuoy", "", "normal", _kstate.is_pressed("c_rot"), _kstate.is_hovered("c_rot"))

	# 4. Right Row 2: Role / Attachment / Form Options
	for oi in range(_custom_opt_rects.size()):
		var op := _custom_opt_rects[oi]
		var ok_k := "c_opt_%d" % oi
		M.draw_icon_keycap(self, op["rect"] as Rect2, "", String(op["label"]), "mint" if bool(op["active"]) else "normal", _kstate.is_pressed(ok_k), _kstate.is_hovered(ok_k))

	# 5. Right Row 3: Swatches & Pocket Flower Picker
	for wi in range(_custom_swatch_rects.size()):
		var sw := _custom_swatch_rects[wi]
		var wr := sw["rect"] as Rect2
		var wk := "c_sw_%d" % wi
		var wf := M.draw_keycap(self, wr, "mint" if bool(sw["active"]) else "normal", _kstate.is_pressed(wk), _kstate.is_hovered(wk))
		var chip_r := Rect2(wf.position.x + 3.0, wf.position.y + 3.0, maxf(6.0, wf.size.x - 6.0), maxf(6.0, wf.size.y - 6.0))
		draw_rect(chip_r, Color(String(sw["hex"])), true)
		M._draw_round_box(self, chip_r, Color(0, 0, 0, 0), M.COL_LINE, 1, 3)

	if _craft_station == "pottery" and _custom_flower_rect.has_area():
		var flw_lbl := "不插花"
		if not _pottery_flower_id.is_empty() and db != null:
			flw_lbl = db.get_item_name(_pottery_flower_id)
		M.draw_icon_keycap(self, _custom_flower_rect, "flower", M.fit_text_px(flw_lbl, maxf(20.0, _custom_flower_rect.size.x - 24.0), 12), "mint" if not _pottery_flower_id.is_empty() else "normal", _kstate.is_pressed("c_flw"), _kstate.is_hovered("c_flw"))

	# 6. Right Row 4: Creator Signature Badge next to Custom Name LineEdit
	var auth_lbl := "%s 造" % _resolve_author_name()
	M.draw_badge_pill(self, _custom_author_rect, "shirt_pen", M.fit_text_px(auth_lbl, maxf(24.0, _custom_author_rect.size.x - 30.0), 12), Color("#EDF6EE"), Color("#A9D2B2"), M.COL_ACCENT_TEXT)

	# 7. Right Row 5: Material Cost Strip + Primary CTA ("打造")
	var r_pad := 6.0 if _is_compact else 12.0
	var rx := right_r.position.x + r_pad
	var rw := right_r.size.x - r_pad * 2.0
	var hl_y := _custom_name_rect.end.y + (4.0 if _is_compact else 8.0)
	M.draw_hairline(self, rx, hl_y, rw)
	var ing_top := hl_y + (3.0 if _is_compact else 18.0)
	if not _is_compact:
		M.draw_text(self, f, Vector2(rx, hl_y + 14.0), "所需材料", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
	var ing_bottom := _craft_btn_rect.position.y - (3.0 if _is_compact else 6.0)
	var avail_h := maxf(16.0, ing_bottom - ing_top)
	var cost_d: Dictionary = _active_custom_payload.get("cost", {}) as Dictionary
	_draw_ingredients_block(f, rx, rw, ing_top, ing_bottom, avail_h, cost_d, 1, _is_compact)

	if _craft_anim_t >= 0.0:
		var frac := clampf(_craft_anim_t / 0.55, 0.0, 1.0)
		M.draw_segmented_meter(self, _craft_btn_rect, frac, 10)
		M.draw_text(self, f, Vector2(_craft_btn_rect.position.x, _craft_btn_rect.position.y - 4.0), "打造中...", HORIZONTAL_ALIGNMENT_CENTER, _craft_btn_rect.size.x, 12, M.COL_ACCENT_TEXT)
	else:
		var chk := IsleCustomWoodcraftScript.can_craft_custom(_active_custom_payload, pockets, ugc_registry_ref, at_workbench, station_mode)
		var can_go := bool(chk.get("ok", false))
		var cta_lbl := "打造"
		if not can_go:
			var rsn := String(chk.get("reason", ""))
			if rsn == "voxel_empty":
				cta_lbl = "画格为空"
			elif rsn == "wrong_station":
				cta_lbl = "需在工作台"
			elif rsn == "pocket_full":
				cta_lbl = "口袋已满"
			elif rsn == "island_ugc_cap_reached":
				cta_lbl = "款式已满"
			else:
				cta_lbl = "材料不足"
		M.draw_icon_keycap(self, _craft_btn_rect, "hammer", cta_lbl, "coral" if can_go else "locked", can_go and _kstate.is_pressed("cta"), can_go and _kstate.is_hovered("cta"))


func _draw_voxel_sculpt_canvas(f: Font) -> void:
	draw_rect(_voxel_grid_rect, Color("#F8F3E6"), true)
	var cw := _voxel_grid_rect.size.x / 8.0
	for cz in range(8):
		for cx in range(8):
			var cell_r := Rect2(_voxel_grid_rect.position.x + float(cx) * cw, _voxel_grid_rect.position.y + float(cz) * cw, cw, cw)
			var b := int(_voxel_grid[IsleCustomWoodcraftScript.vox_idx(cx, _voxel_layer, cz)])
			if b > 0:
				var bdef := IsleCustomWoodcraftScript.get_brush_def(b)
				draw_rect(cell_r.grow(-1.0), Color(String(bdef["hex"])), true)
			elif _voxel_layer > 0:
				# Onion-skin ghost of layer below so vertical stacking aligns effortlessly!
				var below_b := int(_voxel_grid[IsleCustomWoodcraftScript.vox_idx(cx, _voxel_layer - 1, cz)])
				if below_b > 0:
					var bdef_lo := IsleCustomWoodcraftScript.get_brush_def(below_b)
					var gcol := Color(String(bdef_lo["hex"]))
					gcol.a = 0.28
					draw_rect(cell_r.grow(-3.0), gcol, true)
			draw_rect(cell_r, Color(0.55, 0.50, 0.43, 0.24), false, 1.0)
	if _voxel_symmetry:
		var mid_x := _voxel_grid_rect.position.x + _voxel_grid_rect.size.x * 0.5
		draw_line(Vector2(mid_x, _voxel_grid_rect.position.y), Vector2(mid_x, _voxel_grid_rect.end.y), Color(0.86, 0.44, 0.36, 0.65), 1.0)
	M._draw_round_box(self, _voxel_grid_rect, Color(0, 0, 0, 0), M.COL_RULE, 1, 3)

	# Vertical 8-layer bar (shows layer index & filled indicator dot)
	for ly_i in range(_voxel_layer_rects.size()):
		var lr := _voxel_layer_rects[ly_i]
		var is_cur := (ly_i == _voxel_layer)
		var lk := "vlay_%d" % ly_i
		var lf := M.draw_keycap(self, lr, "mint" if is_cur else "normal", _kstate.is_pressed(lk), _kstate.is_hovered(lk))
		var has_any := false
		for z in range(8):
			for x in range(8):
				if int(_voxel_grid[IsleCustomWoodcraftScript.vox_idx(x, ly_i, z)]) > 0:
					has_any = true
					break
			if has_any:
				break
		if has_any and not is_cur:
			draw_rect(Rect2(lf.end.x - 5.0, lf.position.y + 3.0, 3.0, 3.0), M.COL_HOT, true)
		M.draw_text(self, f, Vector2(lf.position.x, M.text_baseline_y(lf.position.y, lf.size.y, 12)), "%d" % (ly_i + 1), HORIZONTAL_ALIGNMENT_CENTER, lf.size.x, 12, M.COL_ON_INK if is_cur else M.COL_INK_DEEP)


func _draw_pottery_wheel_canvas(f: Font) -> void:
	draw_rect(_pottery_wheel_rect, Color("#F6F1E3"), true)
	var cx := _pottery_wheel_rect.position.x + _pottery_wheel_rect.size.x * 0.5
	var pad_v := 10.0
	var top_y := _pottery_wheel_rect.position.y + pad_v
	var bot_y := _pottery_wheel_rect.end.y - pad_v - 6.0
	var usable_h := maxf(24.0, bot_y - top_y)
	var max_px_r := maxf(24.0, _pottery_wheel_rect.size.x * 0.43)

	# Turntable base plate & center axis guide
	draw_line(Vector2(cx, top_y), Vector2(cx, bot_y), Color(0.56, 0.50, 0.42, 0.35), 1.0)
	draw_rect(Rect2(cx - max_px_r * 0.65, bot_y + 1.0, max_px_r * 1.30, 5.0), Color("#B8A58B"), true)

	var glaze_col := Color("#9DB69B")
	for gd in IsleCustomWoodcraftScript.POTTERY_GLAZES:
		if String(gd["id"]) == _pottery_glaze:
			glaze_col = Color(String(gd["hex"]))
			break
	var shade_col := glaze_col.darkened(0.16)

	var n_r := IsleCustomWoodcraftScript.POTTERY_RINGS
	for i in range(n_r - 1):
		var y0 := bot_y - (float(i) / float(n_r - 1)) * usable_h
		var y1 := bot_y - (float(i + 1) / float(n_r - 1)) * usable_h
		var r0 := (_pottery_radii[i] / 0.38) * max_px_r
		var r1 := (_pottery_radii[i + 1] / 0.38) * max_px_r
		var quad := PackedVector2Array([
			Vector2(cx - r1, y1),
			Vector2(cx + r1, y1),
			Vector2(cx + r0, y0),
			Vector2(cx - r0, y0),
		])
		draw_colored_polygon(quad, glaze_col)
		draw_line(Vector2(cx - r0, y0), Vector2(cx - r1, y1), shade_col, 2.0)
		draw_line(Vector2(cx + r0, y0), Vector2(cx + r1, y1), shade_col, 2.0)

	for i in range(n_r):
		var yi := bot_y - (float(i) / float(n_r - 1)) * usable_h
		var ri_px := (_pottery_radii[i] / 0.38) * max_px_r
		draw_line(Vector2(cx - ri_px + 3.0, yi), Vector2(cx + ri_px - 3.0, yi), Color(1.0, 1.0, 1.0, 0.24), 1.0)
		draw_rect(Rect2(cx - ri_px - 2.0, yi - 2.0, 4.0, 4.0), M.COL_INK_DEEP, true)
		draw_rect(Rect2(cx + ri_px - 2.0, yi - 2.0, 4.0, 4.0), M.COL_INK_DEEP, true)

	M.draw_text(self, f, Vector2(_pottery_wheel_rect.position.x + 6.0, _pottery_wheel_rect.position.y + 13.0), "左右推拉塑形", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
	M._draw_round_box(self, _pottery_wheel_rect, Color(0, 0, 0, 0), M.COL_RULE, 1, 4)


func _draw_design_extruder_cards(f: Font) -> void:
	for di in range(_design_card_rects.size()):
		var dc := _design_card_rects[di]
		var dr := dc["rect"] as Rect2
		var did := String(dc["id"])
		var ds := dc["slot"] as Dictionary
		var is_sel := (did == _design_selected_id)
		var dk := "dcard_%d" % di
		var df := M.draw_keycap(self, dr, "mint" if is_sel else "normal", _kstate.is_pressed(dk), _kstate.is_hovered(dk))
		if is_sel:
			M.draw_focus_brackets(self, dr, 0.0, M.COL_HOT)
		var tex := _get_design_slot_tex(ds)
		var th_s := clampf(df.size.y - 16.0, 20.0, df.size.x - 8.0)
		if tex != null:
			draw_texture_rect(tex, Rect2(roundf(df.position.x + (df.size.x - th_s) * 0.5), df.position.y + 2.0, th_s, th_s), false)
		var dnm := M.fit_text_px(String(ds.get("name", "图案")), df.size.x - 6.0, 12)
		M.draw_text(self, f, Vector2(df.position.x + 3.0, df.end.y - 3.0), dnm, HORIZONTAL_ALIGNMENT_CENTER, df.size.x - 6.0, 12, M.COL_ON_INK if is_sel else M.COL_INK_DEEP)
