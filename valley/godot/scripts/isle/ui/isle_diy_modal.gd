extends Control
class_name IsleDiyModal
## Cozy Rounded MaiBot Millennium DIY Workbench, Recipe Book & Custom 3D Woodcraft Studio UI.
## - Tabs: [全部][工具][家具][小物][栅栏][料理][定制]
## - "定制" Studio (Plan A): 22 curated lifestyle parametric 3D blueprints, live SubViewport 3D turntable
##   preview, lossless SUMMERHOUSE dimension/feature steppers, primary/accent palette swatches, clutter
##   seed reshuffle, custom item naming + creator attribution, and dynamic material-cost crafting.
## - Zero overflow at 1320x828, 800x450, and 540x360.

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleDiyScript = preload("res://scripts/isle/activities/isle_diy.gd")
const IsleCustomWoodcraftScript = preload("res://scripts/isle/activities/isle_custom_woodcraft.gd")
const UgcBuilder = preload("res://scripts/ugc_procedural_asset_builder.gd")

signal craft_requested(recipe_id: String, batch_qty: int)
signal customize_requested(pocket_slot: int, variant_id: String)
signal custom_craft_requested(payload: Dictionary)
signal closed()

const CAT_TABS: Array[Dictionary] = [
	{"id": "all", "label": "全部", "icon": "folder"},
	{"id": "tools", "label": "工具", "icon": "hammer"},
	{"id": "housewares", "label": "家具", "icon": "sofa"},
	{"id": "misc", "label": "小物", "icon": "cup"},
	{"id": "fences", "label": "栅栏", "icon": "fence_yard"},
	{"id": "cooking", "label": "料理", "icon": "cooking_pot"},
	{"id": "custom", "label": "定制", "icon": "sliders"},
]

var db: IsleContentDBScript
var pockets: IslePocketsScript
var diy: IsleDiyScript
var catalog: ValleyCatalog = null
var thumb_baker: Variant = null
var onboarding_ref: Variant = null
var ugc_registry_ref: Variant = null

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

# Custom 3D Woodcraft Studio state
var _templates: Array[Dictionary] = []
var _selected_template_id: String = ""
var _custom_params: Dictionary = {}
var _custom_primary_ramp: String = "wood_oak"
var _custom_accent_ramp: String = "fabric_teal"
var _custom_seed: int = 503
var _custom_seed_step: int = 1
var _custom_name_text: String = ""
var _custom_name_edit: LineEdit = null
var _syncing_name_edit: bool = false
var _preview_yaw_deg: float = -32.0
var _dragging_preview: bool = false
var _drag_last_x: float = 0.0
var _active_custom_payload: Dictionary = {}
var _template_thumb_cache: Dictionary = {} # template_id -> ImageTexture

# Live 3D Studio SubViewport (isolated World3D + daylight toon_palette + 1px ink outline)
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

# Layout rectangles
var _panel_rect: Rect2 = Rect2()
var _close_rect: Rect2 = Rect2()
var _filter_rect: Rect2 = Rect2()
var _tab_rects: Array[Rect2] = []
var _card_rects: Array[Dictionary] = []
var _batch_rects: Array[Rect2] = []
var _craft_btn_rect: Rect2 = Rect2()
var _pag_rects: Dictionary = {}

# Custom Studio layout rectangles
var _custom_preview_rect: Rect2 = Rect2()
var _custom_rot_btn_rect: Rect2 = Rect2()
var _custom_seed_btn_rect: Rect2 = Rect2()
var _custom_name_rect: Rect2 = Rect2()
var _custom_author_rect: Rect2 = Rect2()
var _custom_param_rects: Array[Dictionary] = []
var _custom_primary_swatches: Array[Dictionary] = []
var _custom_accent_swatches: Array[Dictionary] = []

var _is_compact: bool = false
var _tier: int = M.TIER_DESKTOP
var _kstate: M.KeycapState = M.KeycapState.new()


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	resized.connect(_on_resized)
	_build_custom_name_edit()


func _exit_tree() -> void:
	_teardown_custom_preview_viewport()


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


func setup_custom_studio(p_onboarding: Variant, p_ugc_registry: Variant, p_catalog: ValleyCatalog = null) -> void:
	onboarding_ref = p_onboarding
	ugc_registry_ref = p_ugc_registry
	if p_catalog != null:
		catalog = p_catalog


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


func _ensure_templates_loaded() -> void:
	if _templates.is_empty():
		_templates = IsleCustomWoodcraftScript.get_curated_templates()
	if _selected_template_id.is_empty() and not _templates.is_empty():
		_select_template(String(_templates[0]["id"]), false)


func _select_template(tid: String, play_sound: bool = true) -> void:
	var spec := IsleCustomWoodcraftScript.get_template_spec(tid)
	if spec.is_empty():
		return
	_ensure_custom_catalog()
	_selected_template_id = tid
	var bp := IsleCustomWoodcraftScript.get_base_template_blueprint(tid)
	_custom_params.clear()
	for sp in IsleCustomWoodcraftScript.extract_studio_param_specs(tid):
		var pname := String(sp.get("name", ""))
		if not pname.is_empty() and sp.has("default"):
			_custom_params[pname] = sp["default"]
	_custom_primary_ramp = String(spec.get("primary_default", "wood_oak"))
	_custom_accent_ramp = String(spec.get("accent_default", "fabric_teal"))
	_custom_seed = int(bp.get("default_seed", 101))
	_custom_seed_step = 1
	_custom_name_text = String(spec.get("name", "手作家具"))
	if _custom_name_edit != null:
		_syncing_name_edit = true
		_custom_name_edit.text = _custom_name_text
		_syncing_name_edit = false
	_preview_yaw_deg = 0.0 if String(bp.get("mount", "ground")) == "wall" else -32.0
	_refresh_custom_payload(true)
	if play_sound:
		ValleyPocketUiTheme.play_sfx("press", self)


func _refresh_custom_payload(rebuild_3d: bool = true) -> void:
	if _selected_template_id.is_empty():
		_active_custom_payload = {}
		return
	_ensure_custom_catalog()
	_active_custom_payload = IsleCustomWoodcraftScript.build_crafted_ugc_payload(
		catalog,
		_selected_template_id,
		_custom_params,
		_custom_primary_ramp,
		_custom_accent_ramp,
		_custom_seed,
		_custom_name_text,
		_resolve_author_name()
	)
	if rebuild_3d and is_open and _cat_filter == "custom":
		_rebuild_custom_3d_preview(false)


func open_modal(p_at_workbench: bool = true, initial_tab: String = "", p_station_mode: String = "") -> void:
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
	_kstate.reset(self)
	_ensure_valid_selection()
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
			_refresh_custom_payload(false)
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
	_custom_vp.size = Vector2i(320, 180)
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
	sun.directional_shadow_max_distance = 24.0
	_custom_world_root.add_child(sun)

	_custom_floor_plinth = MeshInstance3D.new()
	var plinth_mesh := CylinderMesh.new()
	plinth_mesh.top_radius = 2.1
	plinth_mesh.bottom_radius = 2.2
	plinth_mesh.height = 0.14
	plinth_mesh.radial_segments = 20
	_custom_floor_plinth.mesh = plinth_mesh
	var plinth_mat := StandardMaterial3D.new()
	plinth_mat.albedo_color = Color("#D9CEB8")
	plinth_mat.roughness = 1.0
	plinth_mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	_custom_floor_plinth.material_override = plinth_mat
	_custom_floor_plinth.position = Vector3(0.0, -0.075, 0.0)
	_custom_world_root.add_child(_custom_floor_plinth)

	_custom_wall_backdrop = MeshInstance3D.new()
	var wall_mesh := BoxMesh.new()
	wall_mesh.size = Vector3(4.8, 3.2, 0.12)
	_custom_wall_backdrop.mesh = wall_mesh
	var wall_mat := StandardMaterial3D.new()
	wall_mat.albedo_color = Color("#EFE7D6")
	wall_mat.roughness = 1.0
	wall_mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	_custom_wall_backdrop.material_override = wall_mat
	_custom_wall_backdrop.position = Vector3(0.0, 0.0, -0.07)
	_custom_wall_backdrop.visible = false
	_custom_world_root.add_child(_custom_wall_backdrop)

	_custom_model_holder = Node3D.new()
	_custom_model_holder.name = "ModelHolder"
	_custom_world_root.add_child(_custom_model_holder)

	_custom_cam = Camera3D.new()
	_custom_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	_custom_cam.size = 3.6
	_custom_cam.near = 0.2
	_custom_cam.far = 120.0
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
		var g_mode := String(inf.get("glass_mode", "warm"))
		sm.set_shader_parameter("xray_active", false)
		sm.set_shader_parameter("xray_front_cutaway", false)
		sm.set_shader_parameter("indoor_gi_active", false)
		sm.set_shader_parameter("indoor_win_count", 0)
		sm.set_shader_parameter("wind_sway", false)
		sm.set_shader_parameter("shadow_floor", 0.35)
		sm.set_shader_parameter("time_of_day_shade_bias", 0.0)
		sm.set_shader_parameter("night_tint", Color.WHITE)
		sm.set_shader_parameter("emissive_strength", 0.18 if (slot_k == "glass" and g_mode != "greenhouse") else 0.0)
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
	if _selected_template_id.is_empty():
		return
	_ensure_custom_catalog()
	if catalog == null:
		return
	var cfg := IsleCustomWoodcraftScript.build_configured_blueprint(
		_selected_template_id,
		_custom_params,
		_custom_primary_ramp,
		_custom_accent_ramp,
		_custom_seed
	)
	var bp: Dictionary = cfg["bp"] as Dictionary
	var remap: Dictionary = cfg["remap"] as Dictionary
	if bp.is_empty():
		return
	var vp_w := maxi(160, int(round(_custom_preview_rect.size.x))) if _custom_preview_rect.has_area() else 320
	var vp_h := maxi(96, int(round(_custom_preview_rect.size.y))) if _custom_preview_rect.has_area() else 160
	var sig := "%s|%s|%s|%s|%d|%.1f|%dx%d" % [
		_selected_template_id,
		JSON.stringify(_custom_params),
		_custom_primary_ramp,
		_custom_accent_ramp,
		_custom_seed,
		_preview_yaw_deg,
		vp_w,
		vp_h,
	]
	if not force and sig == _last_preview_sig:
		return
	_last_preview_sig = sig

	if DisplayServer.get_name() == "headless":
		var prev_d: Dictionary = UgcBuilder.rasterize_32x32_preview(catalog, bp, _custom_seed, {}, remap, _preview_yaw_deg)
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

	var pkg: Dictionary = UgcBuilder.instantiate_ugc_node(catalog, bp, _custom_seed, {}, remap, false)
	var inst: Node3D = pkg.get("node", null) as Node3D
	var aabb_d: Dictionary = pkg.get("aabb", {}) as Dictionary
	var mn_a: Array = aabb_d.get("min", [-0.8, 0.0, -0.5]) as Array
	var mx_a: Array = aabb_d.get("max", [0.8, 1.2, 0.5]) as Array
	var min_v := Vector3(float(mn_a[0]), float(mn_a[1]), float(mn_a[2]))
	var max_v := Vector3(float(mx_a[0]), float(mx_a[1]), float(mx_a[2]))
	var ctr := (min_v + max_v) * 0.5
	var sz := max_v - min_v

	if inst != null:
		_isolate_preview_materials(inst)
		inst.position = -Vector3(ctr.x, 0.0, ctr.z) if String(bp.get("mount", "ground")) != "wall" else -ctr
		_custom_model_holder.add_child(inst)

	var is_wall := (String(bp.get("mount", "ground")) == "wall")
	if _custom_floor_plinth != null:
		_custom_floor_plinth.visible = not is_wall
		var rad := clampf(maxf(sz.x, sz.z) * 0.64 + 0.35, 0.72, 3.4)
		_custom_floor_plinth.scale = Vector3(rad / 2.1, 1.0, rad / 2.1)
		_custom_floor_plinth.position = Vector3(0.0, min_v.y - 0.075, 0.0)
	if _custom_wall_backdrop != null:
		_custom_wall_backdrop.visible = is_wall
		_custom_wall_backdrop.scale = Vector3(clampf((sz.x + 0.9) / 4.8, 0.45, 1.35), clampf((sz.y + 0.8) / 3.2, 0.45, 1.35), 1.0)
		_custom_wall_backdrop.position = Vector3(0.0, 0.0, -sz.z * 0.5 - 0.07)

	var focus_y := 0.0 if is_wall else ctr.y
	var aspect := maxf(1.1, float(vp_w) / float(maxi(1, vp_h)))
	var horiz_span := maxf(0.85, sqrt(sz.x * sz.x + sz.z * sz.z))
	var fit_h := maxf(sz.y * 1.34, horiz_span / aspect * 1.28)
	_custom_cam.size = clampf(fit_h, 1.05, 7.6)
	var dist := 16.0
	var yaw_r := deg_to_rad(_preview_yaw_deg)
	var pitch_r := deg_to_rad(14.0 if is_wall else 23.0)
	var cam_pos := Vector3(
		sin(yaw_r) * cos(pitch_r) * dist,
		focus_y + sin(pitch_r) * dist,
		cos(yaw_r) * cos(pitch_r) * dist
	)
	_custom_cam.look_at_from_position(cam_pos, Vector3(0.0, focus_y, 0.0), Vector3.UP)
	_custom_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_custom_vp.render_target_update_mode = SubViewport.UPDATE_ONCE


func _get_template_card_thumb(tid: String) -> Texture2D:
	if _template_thumb_cache.has(tid):
		return _template_thumb_cache[tid] as Texture2D
	_ensure_custom_catalog()
	if catalog == null:
		return null
	var bp := IsleCustomWoodcraftScript.get_base_template_blueprint(tid)
	if bp.is_empty():
		return null
	var prev_d: Dictionary = UgcBuilder.rasterize_32x32_preview(catalog, bp, int(bp.get("default_seed", 101)))
	var b64 := String(prev_d.get("png_base64", ""))
	if b64.is_empty():
		return null
	var img := Image.new()
	if img.load_png_from_buffer(Marshalls.base64_to_raw(b64)) != OK:
		return null
	var tex := ImageTexture.create_from_image(img)
	_template_thumb_cache[tid] = tex
	return tex


# ==============================================================================
# Filtering, Layout & Hit Rects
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
		_ensure_templates_loaded()
		if _active_custom_payload.is_empty() and not _selected_template_id.is_empty():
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
	_is_compact = (_tier != M.TIER_DESKTOP)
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
	_custom_param_rects.clear()
	_custom_primary_swatches.clear()
	_custom_accent_swatches.clear()
	_custom_preview_rect = Rect2()
	_custom_rot_btn_rect = Rect2()
	_custom_seed_btn_rect = Rect2()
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
	_ensure_templates_loaded()
	var left_w := 224.0 if is_tiny else (280.0 if _tier == M.TIER_WIDE_SHORT else floorf((inner_w - split_gap) * 0.47))
	var left_x := px + pad
	var right_x := left_x + left_w + split_gap
	var right_w := px + _panel_rect.size.x - pad - right_x

	# Left Bay: Top Live 3D Studio Viewport + Bottom 2-Column Template Cards + Pagination
	var l_pad := M.SP_8
	var pag_h := 20.0 if _is_compact else M.H_KEY_SM
	var prev_h := 102.0 if _is_compact else 184.0
	_custom_preview_rect = Rect2(left_x + l_pad, body_y + l_pad, left_w - l_pad * 2.0, prev_h)
	var btn_sz := 22.0 if _is_compact else 26.0
	_custom_rot_btn_rect = Rect2(_custom_preview_rect.end.x - btn_sz * 2.0 - 8.0, _custom_preview_rect.end.y - btn_sz - 4.0, btn_sz, btn_sz)
	_custom_seed_btn_rect = Rect2(_custom_preview_rect.end.x - btn_sz - 4.0, _custom_preview_rect.end.y - btn_sz - 4.0, btn_sz, btn_sz)

	var grid_top := _custom_preview_rect.end.y + (6.0 if _is_compact else 8.0)
	var pag_y := body_y + body_h - pag_h - M.SP_4
	var grid_avail_h := maxf(48.0, pag_y - (4.0 if _is_compact else 6.0) - grid_top)
	var cols := 2
	var rows_vis := 3 if _is_compact else 4
	var per_page := cols * rows_vis
	var gap := M.SP_4 if _is_compact else 6.0
	var grid_w := left_w - l_pad * 2.0
	var cw := floorf((grid_w - gap * float(cols - 1)) / float(cols))
	var ch := floorf((grid_avail_h - gap * float(rows_vis - 1)) / float(rows_vis))

	var total_p := maxi(1, int(ceil(float(_templates.size()) / float(per_page))))
	_page = clampi(_page, 0, total_p - 1)
	var s0 := _page * per_page
	for k in range(mini(per_page, _templates.size() - s0)):
		var r_i := k / cols
		var c_i := k % cols
		var tpl := _templates[s0 + k]
		_card_rects.append({
			"rect": Rect2(left_x + l_pad + float(c_i) * (cw + gap), grid_top + float(r_i) * (ch + gap), cw, ch),
			"template_id": String(tpl["id"]),
			"name": String(tpl["name"]),
			"icon": String(tpl.get("icon", "sofa")),
		})

	# Right Bay: Row 1 Name + Author | Row 2 2x2 Lossless Params | Row 3 Primary & Accent Swatches | Row 4 Material Cost | Row 5 CTA
	var r_pad := M.SP_8 if _is_compact else M.SP_12
	var rx := right_x + r_pad
	var rw := right_w - r_pad * 2.0
	var ry := body_y + (M.SP_8 if _is_compact else 10.0)
	var cta_h := M.H_KEY_SM if _is_compact else M.H_KEY_MD
	_craft_btn_rect = Rect2(rx, body_y + body_h - cta_h - M.SP_8, rw, cta_h)

	var name_h := 24.0 if _is_compact else 28.0
	var auth_w := minf(rw * 0.38, 92.0 if _is_compact else 118.0)
	_custom_name_rect = Rect2(rx, ry, rw - auth_w - 6.0, name_h)
	_custom_author_rect = Rect2(_custom_name_rect.end.x + 6.0, ry, auth_w, name_h)

	var param_top := _custom_name_rect.end.y + (6.0 if _is_compact else 10.0)
	var param_h := 24.0 if _is_compact else 28.0
	var param_gap := M.SP_4 if _is_compact else 6.0
	var param_cw := floorf((rw - param_gap) * 0.5)
	var specs := IsleCustomWoodcraftScript.extract_studio_param_specs(_selected_template_id)
	var slots_meta: Array[Dictionary] = []
	for sp in specs:
		slots_meta.append({"kind": "param", "spec": sp})
	if slots_meta.size() < 4:
		slots_meta.append({"kind": "seed"})
	for pi in range(mini(4, slots_meta.size())):
		var pr_i := pi / 2
		var pc_i := pi % 2
		var cell_r := Rect2(rx + float(pc_i) * (param_cw + param_gap), param_top + float(pr_i) * (param_h + param_gap), param_cw, param_h)
		var entry := (slots_meta[pi] as Dictionary).duplicate(true)
		entry["rect"] = cell_r
		var step_w := 20.0 if _is_compact else 24.0
		entry["minus_rect"] = Rect2(cell_r.position.x, cell_r.position.y, step_w, cell_r.size.y)
		entry["plus_rect"] = Rect2(cell_r.end.x - step_w, cell_r.position.y, step_w, cell_r.size.y)
		_custom_param_rects.append(entry)

	var sw_lbl_y := param_top + param_h * 2.0 + param_gap + (5.0 if _is_compact else 10.0)
	var sw_top := sw_lbl_y + (15.0 if _is_compact else 19.0)
	var n_sw := 7 if is_tiny else 8
	var sw_gap := 3.0 if _is_compact else 5.0
	var sw_h := 20.0 if _is_compact else 26.0
	var sw_w := floorf((rw - sw_gap * float(n_sw - 1)) / float(n_sw))
	for si in range(mini(n_sw, IsleCustomWoodcraftScript.PRIMARY_SWATCHES.size())):
		var sw_d := IsleCustomWoodcraftScript.PRIMARY_SWATCHES[si]
		_custom_primary_swatches.append({
			"ramp": String(sw_d["ramp"]),
			"label": String(sw_d["label"]),
			"hex": String(sw_d["hex"]),
			"rect": Rect2(rx + float(si) * (sw_w + sw_gap), sw_top, sw_w, sw_h),
		})
	var sw2_top := sw_top + sw_h + (3.0 if _is_compact else 5.0)
	for ai in range(mini(n_sw, IsleCustomWoodcraftScript.ACCENT_SWATCHES.size())):
		var aw_d := IsleCustomWoodcraftScript.ACCENT_SWATCHES[ai]
		_custom_accent_swatches.append({
			"ramp": String(aw_d["ramp"]),
			"label": String(aw_d["label"]),
			"hex": String(aw_d["hex"]),
			"rect": Rect2(rx + float(ai) * (sw_w + sw_gap), sw2_top, sw_w, sw_h),
		})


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
		if _custom_rot_btn_rect.has_area():
			hits["c_rot"] = _custom_rot_btn_rect
		if _custom_seed_btn_rect.has_area():
			hits["c_seed"] = _custom_seed_btn_rect
		for pi in range(_custom_param_rects.size()):
			hits["c_param_%d" % pi] = _custom_param_rects[pi]["rect"] as Rect2
		for si in range(_custom_primary_swatches.size()):
			hits["c_psw_%d" % si] = _custom_primary_swatches[si]["rect"] as Rect2
		for ai in range(_custom_accent_swatches.size()):
			hits["c_asw_%d" % ai] = _custom_accent_swatches[ai]["rect"] as Rect2
	var pr: Rect2 = _pag_rects.get("prev_rect", Rect2()) as Rect2
	var nr: Rect2 = _pag_rects.get("next_rect", Rect2()) as Rect2
	if pr.has_area():
		hits["pag_prev"] = pr
	if nr.has_area():
		hits["pag_next"] = nr
	return hits


# ==============================================================================
# Input Handling
# ==============================================================================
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

	if _cat_filter == "custom" and event is InputEventMouseMotion and _dragging_preview:
		var mm := event as InputEventMouseMotion
		var dx := mm.position.x - _drag_last_x
		_drag_last_x = mm.position.x
		_preview_yaw_deg = wrapf(_preview_yaw_deg + dx * 0.85, -180.0, 180.0)
		_rebuild_custom_3d_preview(false)
		queue_redraw()
		accept_event()
		return

	if event is InputEventMouseButton and not (event as InputEventMouseButton).pressed:
		if (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT and _dragging_preview:
			_dragging_preview = false
			accept_event()
			return

	_kstate.update(self, event, _collect_hit_rects())
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		var mp := mb.position
		if _custom_name_edit != null and _custom_name_edit.has_focus() and not _custom_name_rect.has_point(mp):
			_custom_name_edit.release_focus()

		if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			if _page > 0:
				_page -= 1
				ValleyPocketUiTheme.play_sfx("tab", self)
			queue_redraw()
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_page += 1
			ValleyPocketUiTheme.play_sfx("tab", self)
			queue_redraw()
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			if _cat_filter == "custom":
				for pe in _custom_param_rects:
					if (pe["rect"] as Rect2).has_point(mp):
						_step_custom_param_entry(pe, -1)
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
					_compute_layout()
					_sync_name_edit_visibility()
					if _cat_filter == "custom":
						_rebuild_custom_3d_preview(true)
					ValleyPocketUiTheme.play_sfx("tab", self)
					queue_redraw()
				accept_event()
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

		if _cat_filter == "custom":
			_handle_custom_studio_click(mp)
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


func _step_custom_param_entry(pe: Dictionary, dir_sign: int) -> void:
	if String(pe.get("kind", "")) == "seed":
		_reroll_custom_seed(dir_sign)
		return
	var sp: Dictionary = pe.get("spec", {}) as Dictionary
	var pname := String(sp.get("name", ""))
	if pname.is_empty():
		return
	var cur_v: Variant = _custom_params.get(pname, sp.get("default", null))
	_custom_params[pname] = UgcBuilder.cycle_param_value(sp, cur_v, dir_sign)
	_refresh_custom_payload(true)
	ValleyPocketUiTheme.play_sfx("tab", self)
	queue_redraw()


func _reroll_custom_seed(dir_sign: int = 1) -> void:
	_custom_seed_step = posmod(_custom_seed_step - 1 + dir_sign, 12) + 1
	var base_bp := IsleCustomWoodcraftScript.get_base_template_blueprint(_selected_template_id)
	var base_s := int(base_bp.get("default_seed", 101))
	_custom_seed = base_s + (_custom_seed_step - 1) * 97
	_refresh_custom_payload(true)
	ValleyPocketUiTheme.play_sfx("tab", self)
	queue_redraw()


func _handle_custom_studio_click(mp: Vector2) -> void:
	if _custom_rot_btn_rect.has_point(mp):
		_preview_yaw_deg = wrapf(_preview_yaw_deg + 45.0, -180.0, 180.0)
		_rebuild_custom_3d_preview(false)
		ValleyPocketUiTheme.play_sfx("tab", self)
		queue_redraw()
		accept_event()
		return
	if _custom_seed_btn_rect.has_point(mp):
		_reroll_custom_seed(1)
		accept_event()
		return
	if _custom_preview_rect.has_point(mp):
		_dragging_preview = true
		_drag_last_x = mp.x
		accept_event()
		return
	for cd in _card_rects:
		if (cd["rect"] as Rect2).has_point(mp):
			var tid := String(cd.get("template_id", ""))
			if not tid.is_empty() and tid != _selected_template_id:
				_select_template(tid, true)
				_compute_layout()
			queue_redraw()
			accept_event()
			return
	for pe in _custom_param_rects:
		var cr := pe["rect"] as Rect2
		if cr.has_point(mp):
			var minus_r := pe["minus_rect"] as Rect2
			var dir_s := -1 if minus_r.has_point(mp) else 1
			if String(pe.get("kind", "")) == "param" and String((pe["spec"] as Dictionary).get("type", "")) == "bool":
				dir_s = 1
			_step_custom_param_entry(pe, dir_s)
			accept_event()
			return
	for sw in _custom_primary_swatches:
		if (sw["rect"] as Rect2).has_point(mp):
			var nramp := String(sw["ramp"])
			if nramp != _custom_primary_ramp:
				_custom_primary_ramp = nramp
				_refresh_custom_payload(true)
				ValleyPocketUiTheme.play_sfx("press", self)
				queue_redraw()
			accept_event()
			return
	for aw in _custom_accent_swatches:
		if (aw["rect"] as Rect2).has_point(mp):
			var aramp := String(aw["ramp"])
			if aramp != _custom_accent_ramp:
				_custom_accent_ramp = aramp
				_refresh_custom_payload(true)
				ValleyPocketUiTheme.play_sfx("press", self)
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
	var title: String = "料理灶台" if station_mode == "stove" else ("定制造物台" if _cat_filter == "custom" else ("工作台工坊" if at_workbench else "配方手帐"))
	M.draw_text(self, f, Vector2(px + pad + 24.0, M.text_baseline_y(py + pad, _close_rect.size.y, 12)), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP, true)

	if _cat_filter == "custom":
		var tpl_cnt := "%d 款母版" % _templates.size()
		var tpl_w := clampf(M.measure_text_px(tpl_cnt, 12) + 44.0, 82.0, 128.0)
		M.draw_badge_pill(self, Rect2(_close_rect.position.x - M.SP_8 - tpl_w, py + pad + 1.0, tpl_w, _close_rect.size.y - 2.0), "cube_plus", tpl_cnt)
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
		var left_cw := 224.0 if is_tiny else (280.0 if _tier == M.TIER_WIDE_SHORT else floorf((inner_w - split_gap) * 0.47))
		var left_cr := Rect2(px + pad, body_y, left_cw, body_h)
		var right_cx := left_cr.end.x + split_gap
		var right_cr := Rect2(right_cx, body_y, px + pw - pad - right_cx, body_h)
		M.draw_lcd_screen(self, left_cr, false, true)
		M.draw_lcd_screen(self, right_cr, false, true)
		_draw_custom_studio_mode(f, left_cr, right_cr, is_tiny)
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
		var rh2 := clampf(floorf((avail_ing_h - float(maxi(0, n_rows - 1)) * 3.0) / float(maxi(1, n_rows))), 17.0, 26.0)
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


func _draw_custom_studio_mode(f: Font, left_r: Rect2, right_r: Rect2, is_tiny: bool) -> void:
	# 1. Live 3D Turntable Studio Preview Frame
	draw_rect(_custom_preview_rect, Color("#DCEAF2"), true)
	var vp_tex: Texture2D = _custom_vp.get_texture() if (_custom_vp != null and DisplayServer.get_name() != "headless") else _cpu_preview_tex
	if vp_tex != null:
		draw_texture_rect(vp_tex, _custom_preview_rect, false)
	M._draw_round_box(self, _custom_preview_rect, Color(0, 0, 0, 0), M.COL_RULE, 1, 5)

	# Compact physical dimension & placement pill inside top-left of 3D stage
	var aabb_d: Dictionary = _active_custom_payload.get("aabb", {}) as Dictionary
	var sz_a: Array = aabb_d.get("size", [1.5, 1.2, 0.8]) as Array
	var sx := float(sz_a[0]) if sz_a.size() >= 1 else 1.5
	var sz := float(sz_a[2]) if sz_a.size() >= 3 else 0.8
	var pl_zh := IsleCustomWoodcraftScript.place_label_zh(String(_active_custom_payload.get("place", "floor")))
	var dim_txt := "%s×%sm · %s" % [String.num(sx, 1), String.num(sz, 1), pl_zh]
	var dim_w := minf(_custom_preview_rect.size.x - 10.0, M.measure_text_px(dim_txt, 12) + 14.0)
	var dim_r := Rect2(_custom_preview_rect.position.x + 5.0, _custom_preview_rect.position.y + 5.0, dim_w, 18.0)
	M._draw_round_box(self, dim_r, Color(0.98, 0.96, 0.91, 0.88), M.COL_RULE, 1, 4)
	M.draw_text(self, f, Vector2(dim_r.position.x + 7.0, M.text_baseline_y(dim_r.position.y, dim_r.size.y, 12)), M.fit_text_px(dim_txt, dim_w - 12.0, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_INK_DEEP)

	# Corner micro-keycaps: Rotate 45 & Reshuffle Clutter Seed
	M.draw_icon_keycap(self, _custom_rot_btn_rect, "lifebuoy", "", "normal", _kstate.is_pressed("c_rot"), _kstate.is_hovered("c_rot"))
	M.draw_icon_keycap(self, _custom_seed_btn_rect, "sparkle", "", "normal", _kstate.is_pressed("c_seed"), _kstate.is_hovered("c_seed"))

	# 2. 2-Column Paginated Template Cards
	for ci in range(_card_rects.size()):
		var cd := _card_rects[ci]
		var cr := cd["rect"] as Rect2
		var tid := String(cd.get("template_id", ""))
		var tnm := String(cd.get("name", ""))
		var is_sel := (tid == _selected_template_id)
		var ck := "card_%d" % ci
		var cf := M.draw_keycap(self, cr, "mint" if is_sel else "normal", _kstate.is_pressed(ck), _kstate.is_hovered(ck))
		if is_sel:
			M.draw_focus_brackets(self, cr, 0.0, M.COL_HOT)
		var tx_x := cf.position.x + 6.0
		if not _is_compact:
			var t_th := _get_template_card_thumb(tid)
			if t_th != null:
				var th_s := minf(26.0, cf.size.y - 4.0)
				M.draw_pixel_thumb(self, t_th, Rect2(cf.position.x + 4.0, roundf(cf.position.y + (cf.size.y - th_s) * 0.5), th_s, th_s))
				tx_x = cf.position.x + th_s + 8.0
		var avail_tw := maxf(24.0, cf.end.x - tx_x - 4.0)
		var ty_c := M.text_baseline_y(cf.position.y, cf.size.y, 12)
		M.draw_text(self, f, Vector2(tx_x, ty_c), M.fit_text_px(tnm, avail_tw, 12), HORIZONTAL_ALIGNMENT_LEFT if not _is_compact else HORIZONTAL_ALIGNMENT_CENTER, avail_tw if _is_compact else -1.0, 12, M.COL_ON_INK if is_sel else M.COL_INK_DEEP)

	var per_p := 6 if _is_compact else 8
	var pag_h := 20.0 if _is_compact else M.H_KEY_SM
	var pag_r := Rect2(left_r.position.x + M.SP_8, left_r.end.y - pag_h - M.SP_4, left_r.size.x - M.SP_16, pag_h)
	_pag_rects = M.draw_pagination_bar(self, pag_r, _page, maxi(1, int(ceil(float(_templates.size()) / float(per_p)))), is_tiny, _kstate)

	# 3. Right Inspector: Author Signature Badge next to LineEdit
	var auth_lbl := "%s 造" % _resolve_author_name()
	M.draw_badge_pill(self, _custom_author_rect, "shirt_pen", M.fit_text_px(auth_lbl, maxf(24.0, _custom_author_rect.size.x - 32.0), 12), Color("#EDF6EE"), Color("#A9D2B2"), M.COL_ACCENT_TEXT)

	# 4. 2x2 Lossless Parametric Steppers
	for pi in range(_custom_param_rects.size()):
		var pe := _custom_param_rects[pi]
		var pr := pe["rect"] as Rect2
		var pk := "c_param_%d" % pi
		var pf := M.draw_keycap(self, pr, "normal", _kstate.is_pressed(pk), _kstate.is_hovered(pk))
		var p_txt := ""
		var is_bool := false
		if String(pe.get("kind", "")) == "seed":
			p_txt = "陈设 %d" % _custom_seed_step
		else:
			var sp: Dictionary = pe["spec"] as Dictionary
			var pname := String(sp.get("name", ""))
			is_bool = (String(sp.get("type", "")) == "bool")
			var cur_v: Variant = _custom_params.get(pname, sp.get("default", 1.0))
			p_txt = IsleCustomWoodcraftScript.format_studio_param_text(sp, cur_v)
		var ty_p := M.text_baseline_y(pf.position.y, pf.size.y, 12)
		if not is_bool:
			M.draw_text(self, f, Vector2(pf.position.x + 5.0, ty_p), "‹", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
			M.draw_text(self, f, Vector2(pf.end.x - 12.0, ty_p), "›", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
		var mid_w := maxf(24.0, pf.size.x - (28.0 if not is_bool else 10.0))
		M.draw_text(self, f, Vector2(pf.position.x + (14.0 if not is_bool else 5.0), ty_p), M.fit_text_px(p_txt, mid_w, 12), HORIZONTAL_ALIGNMENT_CENTER, mid_w, 12, M.COL_INK_DEEP)

	# 5. Primary & Accent Palette Swatch Bars
	var r_pad := M.SP_8 if _is_compact else M.SP_12
	var rx := right_r.position.x + r_pad
	var rw := right_r.size.x - r_pad * 2.0
	if not _custom_primary_swatches.is_empty():
		var sw0_r := _custom_primary_swatches[0]["rect"] as Rect2
		var p_zh := IsleCustomWoodcraftScript.get_primary_swatch_label(_custom_primary_ramp)
		var a_zh := IsleCustomWoodcraftScript.get_accent_swatch_label(_custom_accent_ramp)
		var pal_hdr := "配色 · %s / %s" % [p_zh, a_zh]
		M.draw_text(self, f, Vector2(rx, sw0_r.position.y - 4.0), M.fit_text_px(pal_hdr, rw, 12), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)

	for si in range(_custom_primary_swatches.size()):
		var sw := _custom_primary_swatches[si]
		var sr := sw["rect"] as Rect2
		var is_p_sel := (String(sw["ramp"]) == _custom_primary_ramp)
		var sk := "c_psw_%d" % si
		var sf := M.draw_keycap(self, sr, "mint" if is_p_sel else "normal", _kstate.is_pressed(sk), _kstate.is_hovered(sk))
		var chip_r := Rect2(sf.position.x + 3.0, sf.position.y + 3.0, maxf(6.0, sf.size.x - 6.0), maxf(6.0, sf.size.y - 6.0))
		draw_rect(chip_r, Color(String(sw["hex"])), true)
		M._draw_round_box(self, chip_r, Color(0, 0, 0, 0), M.COL_LINE, 1, 3)

	for ai in range(_custom_accent_swatches.size()):
		var aw := _custom_accent_swatches[ai]
		var ar := aw["rect"] as Rect2
		var is_a_sel := (String(aw["ramp"]) == _custom_accent_ramp)
		var ak := "c_asw_%d" % ai
		var af := M.draw_keycap(self, ar, "mint" if is_a_sel else "normal", _kstate.is_pressed(ak), _kstate.is_hovered(ak))
		var achip_r := Rect2(af.position.x + 3.0, af.position.y + 3.0, maxf(6.0, af.size.x - 6.0), maxf(6.0, af.size.y - 6.0))
		draw_rect(achip_r, Color(String(aw["hex"])), true)
		M._draw_round_box(self, achip_r, Color(0, 0, 0, 0), M.COL_LINE, 1, 3)

	# 6. Dynamic Material Cost Rows
	var cost_top_base := (_custom_accent_swatches[0]["rect"] as Rect2).end.y if not _custom_accent_swatches.is_empty() else (_custom_name_rect.end.y + 80.0)
	var hl_y := cost_top_base + (5.0 if _is_compact else 10.0)
	M.draw_hairline(self, rx, hl_y, rw)
	var ing_top := hl_y + (4.0 if _is_compact else 20.0)
	if not _is_compact:
		M.draw_text(self, f, Vector2(rx, hl_y + 15.0), "所需材料", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, M.COL_SCREEN_DIM)
	var ing_bottom := _craft_btn_rect.position.y - (4.0 if _is_compact else 8.0)
	var avail_h := maxf(18.0, ing_bottom - ing_top)
	var cost_d: Dictionary = _active_custom_payload.get("cost", {}) as Dictionary
	_draw_ingredients_block(f, rx, rw, ing_top, ing_bottom, avail_h, cost_d, 1, _is_compact)

	# 7. Primary Craft CTA ("打造")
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
			if rsn == "wrong_station":
				cta_lbl = "需在工作台"
			elif rsn == "pocket_full":
				cta_lbl = "口袋已满"
			elif rsn == "island_ugc_cap_reached":
				cta_lbl = "款式已满"
			else:
				cta_lbl = "材料不足"
		M.draw_icon_keycap(self, _craft_btn_rect, "hammer", cta_lbl, "coral" if can_go else "locked", can_go and _kstate.is_pressed("cta"), can_go and _kstate.is_hovered("cta"))
