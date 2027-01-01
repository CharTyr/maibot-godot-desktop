extends Control
class_name IsleHouseRenovationModal
## MaiValley Cozy Architectural Diorama Atelier (住宅改建工坊).
## Visual-first Rounded Millennium redesign:
##   - Left column: Interactive 3D Diorama Turntable (drag-to-orbit + Day/Dusk toggle)
##     paired with a directly clickable 2D Architectural Blueprint Floorplan (zero duplicate room wall!).
##   - Right column: 4 clean icon-led tabs [结构 / 外观 / 草案 / 工程]:
##     * 结构: Visual grid-silhouette footprint cards, focused single-room card, real 3D material thumb strip.
##     * 外观: Dual-tone style mood cards, direct 6-color roof swatches, 镶边色 (eave edge + ridge cap)
##       swatches with 主题 default, 10 dual-tone wall swatches, icon-led part pills with crisp lock pins
##       (zero raw key:value text table!).
##     * 草案: Color-badged draft cards with pagination (4/page) & live 3D/quote parity.
##     * 工程: Focused 2-subtab split [当前工程 / 房贷与仓] with segmented meters, real 3D material thumbs,
##       2-step procurement confirmation, and clear pre-start payment/loan settlement preview.

const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const Blueprint = preload("res://scripts/isle/facilities/isle_house_blueprint.gd")
const IsleVenueSemanticsScript = preload("res://scripts/isle/facilities/isle_venue_semantics.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")

signal closed()

const TABS: Array[Dictionary] = [
	{"id": "structure", "label": "结构", "icon": "arch"},
	{"id": "exterior", "label": "外观", "icon": "palette"},
	{"id": "venue", "label": "场所", "icon": "shop"},
	{"id": "drafts", "label": "草案", "icon": "newspaper"},
	{"id": "project", "label": "工程", "icon": "hardhat"},
]

const VENUE_MOUNT_OPTIONS: Array[Dictionary] = [
	{"id": "none", "label": "无"},
	{"id": "wall", "label": "墙挂"},
	{"id": "side", "label": "侧悬"},
	{"id": "stand", "label": "立牌"},
]

const VENUE_CAP_ZH := {
	"dining": "餐饮",
	"reading": "阅读",
	"crafting": "手作",
	"cooking": "烹饪",
	"tabletop": "桌游",
	"music": "音乐",
	"boutique": "服饰",
	"commerce": "售卖",
}

const ROOM_SHORT_ZH := {
	"main": "主厅",
	"back": "后室",
	"left": "左室",
	"right": "右室",
	"upstairs": "二楼",
	"upstairs_left": "二左",
	"upstairs_right": "二右",
	"basement": "地下",
}

const DRAFT_STATUS_ZH := {
	"draft": "待审",
	"revision_requested": "需改",
	"parked": "搁置",
	"rejected": "已拒",
	"approved": "已立",
}

const ROOF_TYPE_ZH := {
	"gable": "山墙顶",
	"gable_wide": "宽檐顶",
	"mansard": "法式顶",
	"hip_pavilion": "庑殿顶",
	"gambrel": "谷仓顶",
	"shed": "单坡顶",
	"flat_parapet": "平顶",
}

const ROOF_SWATCH_COLORS := {
	"terracotta": Color("#D16D4A"),
	"moss_green": Color("#639463"),
	"slate_blue": Color("#5B7894"),
	"berry_red": Color("#B85058"),
	"honey_ochre": Color("#D9A84E"),
	"lavender": Color("#9A6E86"),
}

const ROOF_ORDER: Array[String] = ["terracotta", "moss_green", "slate_blue", "berry_red", "honey_ochre", "lavender"]

const EXT_THEME_SWATCH := {
	"timber_cream": {"label": "奶油木", "wall": Color("#F4EBD7"), "trim": Color("#6E503B")},
	"butter_bakery": {"label": "黄油砖", "wall": Color("#F5DF9E"), "trim": Color("#A46745")},
	"sage_clapboard": {"label": "鼠尾木", "wall": Color("#BDD1B4"), "trim": Color("#536E52")},
	"blush_townhouse": {"label": "粉砖墙", "wall": Color("#F2CFCB"), "trim": Color("#754E48")},
	"harbor_navy_inn": {"label": "海港蓝", "wall": Color("#C2D9EA"), "trim": Color("#3C5675")},
	"lavender_patisserie": {"label": "紫藤屋", "wall": Color("#DFD1E6"), "trim": Color("#6B5373")},
	"stone_cottage": {"label": "石墙屋", "wall": Color("#D9D1C1"), "trim": Color("#6D6962")},
	"red_brick_guild": {"label": "红砖坊", "wall": Color("#C87259"), "trim": Color("#5D3C34")},
	"slate_wing": {"label": "青石阁", "wall": Color("#AEB8C2"), "trim": Color("#4C5866")},
	"sandstone_kasbah": {"label": "暖砂岩", "wall": Color("#E6C694"), "trim": Color("#B26B46")},
}

const STYLE_SWATCH := {
	"cottage": [Color("#D16D4A"), Color("#F4EBD7")],
	"bakery": [Color("#D9A84E"), Color("#F5DF9E")],
	"harbor": [Color("#5B7894"), Color("#C2D9EA")],
	"botanical": [Color("#639463"), Color("#BDD1B4")],
	"townhouse": [Color("#9A6E86"), Color("#F2CFCB")],
	"guild": [Color("#B85058"), Color("#C87259")],
}


static func has_all_style_swatches() -> bool:
	## W0-9 parity check: every Blueprint.STYLE_FAMILIES id MUST have a matching STYLE_SWATCH entry.
	for fam in Blueprint.STYLE_FAMILIES:
		if not STYLE_SWATCH.has(String(fam["id"])):
			return false
	return true

const WING_ZH := {
	"none": "无侧翼",
	"left_l": "左L翼",
	"right_l": "右L翼",
	"rear_t": "后T翼",
}

const MAT_SHORT_ZH := {
	"wood_soft": "软木",
	"wood_normal": "木材",
	"wood_hard": "硬木",
	"stone": "石头",
	"clay": "黏土",
	"iron_nugget": "铁矿",
}

const STREET_KIND_ZH := {
	"villager_house": "村民小屋",
	"shop_t1": "杂货铺",
	"shop_t2": "双层杂货铺",
	"tailor_shop": "云锦衣坊",
	"cafe_cabin": "潮音咖啡馆",
}

var kernel: Node = null
var catalog: ValleyCatalog = null

var is_open: bool = false
var _target_home_id: String = ""
var _street_pid: String = ""
var _street_pd: Dictionary = {}
var _street_cfg: Dictionary = {}
var _street_default_cfg: Dictionary = {}
var _tab: String = "structure"
var _project_subtab: String = "build" # "build" | "assets"
var _is_compact: bool = false

var _working_bp: Dictionary = {}
var _move_yard := true
var _preferred_origin: Vector2i = Vector2i(-999, -999)
var _selected_room: String = "main"
var _selected_draft_id: String = ""
var _draft_page: int = 0
var _pending_procure: Dictionary = {} # {item_id, qty, max_qty, unit_price}
var _locks: Dictionary = {}
var _style_seed: int = 101
var _use_loan: bool = false
var _loan_project_id: String = ""
var _quote_cache: Dictionary = {}
var _orbit_yaw_deg: float = -24.0
var _preview_dusk: bool = false
var _reconfirm_hash: String = ""
var _reconfirm_quote: Dictionary = {}
var _status_banner: String = ""
var _status_banner_t: float = 0.0

var _venue_name_draft: String = ""
var _venue_sign_mount: String = "none"
var _venue_sign_design_id: String = ""
var _venue_manager_cid: String = ""
var _venue_name_edit: LineEdit = null
var _syncing_venue_name_edit: bool = false
var _venue_name_rect: Rect2 = Rect2()
var _venue_thumb_rect: Rect2 = Rect2()
var _venue_design_name_rect: Rect2 = Rect2()
var _venue_summary_rect: Rect2 = Rect2()
var _venue_design_tex_cache: Dictionary = {}

var _dragging_orbit: bool = false
var _drag_last_x: float = 0.0
var _kstate: M.KeycapState = M.KeycapState.new()
var _layout_dirty: bool = true
var _orbit_cam_dirty: bool = false
var _cached_preview_bp: Dictionary = {}
var _cached_deliver_pre: Dictionary = {}

var _panel_rect: Rect2 = Rect2()
var _move_home_rect := Rect2()
var _close_rect: Rect2 = Rect2()
var _preview_rect: Rect2 = Rect2()
var _floorplan_rect: Rect2 = Rect2()
var _tab_rects: Array[Rect2] = []
var _buttons: Array[Dictionary] = [] # [{id, rect, action, payload, style, active, icon, label, kind, ...}]

# Live 3D Exterior Diorama SubViewport (1:1 main-world toon_palette + single sun shadow + outline_post!)
var _preview_vp: SubViewport = null
var _preview_world_root: Node3D = null
var _preview_model_holder: Node3D = null
var _preview_cam: Camera3D = null
var _preview_env: Environment = null
var _preview_sun: DirectionalLight3D = null
var _preview_porch_light: OmniLight3D = null
var _preview_outline_mat: ShaderMaterial = null
var _preview_turf_mat: StandardMaterial3D = null
var _preview_rim_mat: StandardMaterial3D = null
var _preview_stone_mat: StandardMaterial3D = null
var _preview_mat_pool: Dictionary = {} # key: "%d|%d" -> isolated ShaderMaterial
var _last_preview_bp_sig: String = ""
var _last_preview_light_dusk: int = -1
var _timer_acc: float = 0.0


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	set_process(false)
	resized.connect(_on_resized)


func _on_resized() -> void:
	_layout_dirty = true
	if is_open:
		_compute_layout_and_buttons()
		_sync_preview_vp_size()
		queue_redraw()


func _exit_tree() -> void:
	_teardown_preview_viewport()


func setup(p_kernel: Node, p_catalog: ValleyCatalog = null) -> void:
	kernel = p_kernel
	catalog = p_catalog


func _ensure_preview_viewport() -> void:
	if _preview_vp != null:
		return
	_preview_vp = SubViewport.new()
	_preview_vp.name = "HousePreviewViewport"
	_preview_vp.size = Vector2i(232, 182)
	_preview_vp.own_world_3d = true
	_preview_vp.transparent_bg = false
	_preview_vp.msaa_3d = Viewport.MSAA_DISABLED
	_preview_vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	_preview_vp.use_taa = false
	_preview_vp.use_debanding = false
	_preview_vp.positional_shadow_atlas_size = 0
	_preview_vp.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	_preview_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_preview_vp)

	_preview_world_root = Node3D.new()
	_preview_world_root.name = "PreviewWorld"
	_preview_vp.add_child(_preview_world_root)

	# Match main_valley_v3.gd exact Environment & single-sun rig so toon_palette.gdshader
	# NEVER double-sums directional diffuse ramps or clips walls to white!
	var env_node := WorldEnvironment.new()
	_preview_env = Environment.new()
	_preview_env.background_mode = Environment.BG_COLOR
	_preview_env.background_color = Color("#CBE5F4")
	_preview_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_preview_env.ambient_light_sky_contribution = 0.0
	_preview_env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	_preview_env.ambient_light_color = Color("#6E7B90")
	var init_amb_mul: float = 0.05 if RenderingServer.get_current_rendering_method() == "gl_compatibility" else 1.0
	_preview_env.ambient_light_energy = 0.52 * init_amb_mul
	_preview_env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	_preview_env.glow_enabled = false
	env_node.environment = _preview_env
	_preview_world_root.add_child(env_node)

	_preview_sun = DirectionalLight3D.new()
	_preview_sun.rotation_degrees = Vector3(-48.0, -32.0, 0.0)
	_preview_sun.light_color = Color("#FFF4EA")
	_preview_sun.light_energy = 1.04
	_preview_sun.shadow_enabled = true
	_preview_sun.shadow_bias = 0.024
	_preview_sun.shadow_normal_bias = 0.92
	_preview_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	_preview_sun.directional_shadow_max_distance = 36.0
	_preview_world_root.add_child(_preview_sun)

	# Dusk-only warm lantern OmniLight3D casting quantized cozy glow on porch & stepping stones
	_preview_porch_light = OmniLight3D.new()
	_preview_porch_light.position = Vector3(0.0, 2.35, 3.85)
	_preview_porch_light.light_color = Color("#FFC672")
	_preview_porch_light.light_energy = 1.25
	_preview_porch_light.omni_range = 7.8
	_preview_porch_light.omni_attenuation = 1.4
	_preview_porch_light.shadow_enabled = false
	_preview_porch_light.visible = false
	_preview_world_root.add_child(_preview_porch_light)

	# Grounded diorama miniature island base (meadow turf + warm earth skirt + stepping stones!)
	var diorama_base := Node3D.new()
	diorama_base.name = "DioramaPlinth"
	_preview_world_root.add_child(diorama_base)

	var turf := MeshInstance3D.new()
	var bm_top := BoxMesh.new()
	bm_top.size = Vector3(13.2, 0.30, 11.4)
	turf.mesh = bm_top
	_preview_turf_mat = StandardMaterial3D.new()
	_preview_turf_mat.albedo_color = Color("#6D9D50")
	_preview_turf_mat.roughness = 1.0
	_preview_turf_mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	turf.material_override = _preview_turf_mat
	turf.position = Vector3(0.0, -0.15, 0.35)
	diorama_base.add_child(turf)

	var rim := MeshInstance3D.new()
	var bm_rim := BoxMesh.new()
	bm_rim.size = Vector3(13.0, 0.52, 11.2)
	rim.mesh = bm_rim
	_preview_rim_mat = StandardMaterial3D.new()
	_preview_rim_mat.albedo_color = Color("#8C6D4E")
	_preview_rim_mat.roughness = 1.0
	_preview_rim_mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	rim.material_override = _preview_rim_mat
	rim.position = Vector3(0.0, -0.56, 0.35)
	diorama_base.add_child(rim)

	# Subtle warm stepping stones leading up to front doorway
	_preview_stone_mat = StandardMaterial3D.new()
	_preview_stone_mat.albedo_color = Color("#D8CBB2")
	_preview_stone_mat.roughness = 1.0
	_preview_stone_mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	for st_z in [3.65, 4.55, 5.35]:
		var st_m := MeshInstance3D.new()
		var st_b := BoxMesh.new()
		st_b.size = Vector3(1.55 if st_z < 4.0 else 1.25, 0.08, 0.56)
		st_m.mesh = st_b
		st_m.material_override = _preview_stone_mat
		st_m.position = Vector3(0.0, 0.02, st_z)
		diorama_base.add_child(st_m)

	_preview_model_holder = Node3D.new()
	_preview_model_holder.name = "ModelHolder"
	_preview_world_root.add_child(_preview_model_holder)

	_preview_cam = Camera3D.new()
	_preview_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	_preview_cam.size = 10.2
	_preview_cam.near = 0.5
	_preview_cam.far = 210.0
	_preview_world_root.add_child(_preview_cam)

	# Dedicated Eastward 1px ink outline + cavity AO + dusk window halation post-quad (isolated from live world!)
	if DisplayServer.get_name() != "headless" and RenderingServer.get_current_rendering_method() in ["forward_plus", "gl_compatibility", "mobile"]:
		var oq := MeshInstance3D.new()
		var qm := QuadMesh.new()
		qm.size = Vector2(2.0, 2.0)
		oq.mesh = qm
		oq.extra_cull_margin = 16384.0
		oq.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_preview_outline_mat = ShaderMaterial.new()
		_preview_outline_mat.shader = load("res://shaders/outline_post.gdshader")
		_preview_outline_mat.render_priority = 0
		_preview_outline_mat.set_shader_parameter("xray_active", false)
		_preview_outline_mat.set_shader_parameter("xray_front_cutaway", false)
		_preview_outline_mat.set_shader_parameter("indoor_mix", 0.0)
		_preview_outline_mat.set_shader_parameter("rain_mix", 0.0)
		_preview_outline_mat.set_shader_parameter("mist_far_strength", 0.0)
		_preview_outline_mat.set_shader_parameter("mist_basin_strength", 0.0)
		_preview_outline_mat.set_shader_parameter("hd2d_enabled", true)
		_preview_outline_mat.set_shader_parameter("turbo_mode", false)
		oq.material_override = _preview_outline_mat
		_preview_cam.add_child(oq)


func _apply_preview_lighting() -> void:
	if _preview_env == null or _preview_sun == null:
		return
	var amb_mul: float = 0.05 if RenderingServer.get_current_rendering_method() == "gl_compatibility" else 1.0
	if _preview_dusk:
		_preview_env.background_color = Color("#3D466E")
		_preview_env.ambient_light_color = Color("#586796")
		_preview_env.ambient_light_energy = 0.56 * amb_mul
		_preview_sun.rotation_degrees = Vector3(-30.0, -48.0, 0.0)
		_preview_sun.light_color = Color("#FFB078")
		_preview_sun.light_energy = 0.84
		if _preview_porch_light != null:
			_preview_porch_light.visible = true
		if _preview_turf_mat != null:
			_preview_turf_mat.albedo_color = Color("#5F7E66")
		if _preview_rim_mat != null:
			_preview_rim_mat.albedo_color = Color("#6B5A58")
		if _preview_stone_mat != null:
			_preview_stone_mat.albedo_color = Color("#A89EAE")
		if _preview_outline_mat != null:
			_preview_outline_mat.set_shader_parameter("dusk_mix", 0.65)
			_preview_outline_mat.set_shader_parameter("night_mix", 0.35)
	else:
		_preview_env.background_color = Color("#CBE5F4")
		_preview_env.ambient_light_color = Color("#6E7B90")
		_preview_env.ambient_light_energy = 0.52 * amb_mul
		_preview_sun.rotation_degrees = Vector3(-48.0, -32.0, 0.0)
		_preview_sun.light_color = Color("#FFF4EA")
		_preview_sun.light_energy = 1.04
		if _preview_porch_light != null:
			_preview_porch_light.visible = false
		if _preview_turf_mat != null:
			_preview_turf_mat.albedo_color = Color("#6D9D50")
		if _preview_rim_mat != null:
			_preview_rim_mat.albedo_color = Color("#8C6D4E")
		if _preview_stone_mat != null:
			_preview_stone_mat.albedo_color = Color("#D8CBB2")
		if _preview_outline_mat != null:
			_preview_outline_mat.set_shader_parameter("dusk_mix", 0.0)
			_preview_outline_mat.set_shader_parameter("night_mix", 0.0)


func _isolate_and_light_preview_node(root_node: Node) -> void:
	## Clones shared ValleyCatalog toon_palette materials onto the preview house so:
	## 1. Opening the studio at midnight or indoors NEVER corrupts the preview with night/X-ray/indoor GI.
	## 2. Toggling Day / Dusk applies exact main-world toon ramp bias, night_tint & glowing dusk windows
	##    without mutating any shared live-world material!
	var slot_lookup: Dictionary = {}
	if catalog != null and catalog.get("_mat_entries") is Array:
		for inf_v in (catalog.get("_mat_entries") as Array):
			if inf_v is Dictionary:
				var inf: Dictionary = inf_v as Dictionary
				var m_ref: Variant = inf.get("mat", null)
				if m_ref != null:
					slot_lookup[m_ref] = inf
	var dusk_w: float = 0.65 if _preview_dusk else 0.0
	var night_w: float = 0.35 if _preview_dusk else 0.0
	var wall_tint: Color = Color(1.0, 1.0, 1.0).lerp(Color(1.04, 0.89, 0.80), dusk_w).lerp(Color(0.58, 0.66, 0.88), night_w)
	var wall_bias: float = lerpf(lerpf(0.0, 0.40, dusk_w), 1.05, night_w)
	var glass_tint: Color = Color(1.0, 1.0, 1.0).lerp(Color(1.0, 0.95, 0.88), dusk_w).lerp(Color(1.0, 0.96, 0.90), night_w)
	var glass_bias: float = lerpf(lerpf(0.0, 0.15, dusk_w), 0.15, night_w)
	var glass_emissive: float = lerpf(lerpf(0.16, 1.45, dusk_w), 1.38, night_w)
	var mode_tag: int = 1 if _preview_dusk else 0

	var _clone_mat := func(src_m: Material) -> Material:
		if not (src_m is ShaderMaterial):
			return src_m
		var pk: String = "%d|%d" % [src_m.get_instance_id(), mode_tag]
		var sm: ShaderMaterial
		if _preview_mat_pool.has(pk):
			sm = _preview_mat_pool[pk] as ShaderMaterial
		else:
			sm = (src_m as ShaderMaterial).duplicate() as ShaderMaterial
			_preview_mat_pool[pk] = sm
		var inf: Dictionary = slot_lookup.get(src_m, {}) as Dictionary
		var slot_k: String = String(inf.get("slot_kind", "palette"))
		var g_mode: String = String(inf.get("glass_mode", "warm"))
		sm.set_shader_parameter("xray_active", false)
		sm.set_shader_parameter("xray_front_cutaway", false)
		sm.set_shader_parameter("indoor_gi_active", false)
		sm.set_shader_parameter("indoor_win_count", 0)
		sm.set_shader_parameter("wind_sway", false)
		sm.set_shader_parameter("shadow_floor", 0.35)
		if slot_k == "glass" and g_mode != "greenhouse":
			sm.set_shader_parameter("time_of_day_shade_bias", glass_bias)
			sm.set_shader_parameter("night_tint", glass_tint)
			sm.set_shader_parameter("emissive_strength", glass_emissive)
		else:
			sm.set_shader_parameter("time_of_day_shade_bias", wall_bias)
			sm.set_shader_parameter("night_tint", wall_tint)
			sm.set_shader_parameter("emissive_strength", 0.0)
		return sm

	var stack: Array[Node] = [root_node]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is MeshInstance3D:
			if cur.name in ["VenueSignArtFront", "VenueSignArtBack", "LampBulb"]:
				for ch_skip in cur.get_children():
					stack.append(ch_skip)
				continue
			var mi: MeshInstance3D = cur as MeshInstance3D
			var src_ov: Variant = mi.get_meta("_preview_src_mat_override") if mi.has_meta("_preview_src_mat_override") else null
			if src_ov == null and mi.material_override is ShaderMaterial:
				src_ov = mi.material_override
				mi.set_meta("_preview_src_mat_override", src_ov)
			if src_ov is ShaderMaterial:
				mi.material_override = _clone_mat.call(src_ov as Material) as Material
			if mi.mesh != null:
				var src_surfs: Dictionary = mi.get_meta("_preview_src_surf_mats", {}) as Dictionary
				var recorded_surfs := not src_surfs.is_empty()
				for si in range(mi.mesh.get_surface_count()):
					var src_sm: Variant = src_surfs.get(si, null) if recorded_surfs else mi.get_surface_override_material(si)
					if not recorded_surfs and src_sm is ShaderMaterial:
						src_surfs[si] = src_sm
					if src_sm is ShaderMaterial:
						mi.set_surface_override_material(si, _clone_mat.call(src_sm as Material) as Material)
				if not recorded_surfs and not src_surfs.is_empty():
					mi.set_meta("_preview_src_surf_mats", src_surfs)
		for ch in cur.get_children():
			stack.append(ch)


func _resolve_bound_home_id() -> String:
	if not _target_home_id.is_empty():
		return _target_home_id
	if kernel != null:
		if kernel.has_method("is_interior_active") and bool(kernel.call("is_interior_active")) and kernel.has_method("get_active_stage_home_id"):
			var shid := String(kernel.call("get_active_stage_home_id")).strip_edges()
			if not shid.is_empty():
				return shid
		if kernel.has_method("get_resident_home_id"):
			var eff_cid := String(kernel.get("controlled_cid")).strip_edges().to_lower()
			if eff_cid.is_empty():
				eff_cid = "clover"
			var rhid := String(kernel.call("get_resident_home_id", eff_cid)).strip_edges()
			if not rhid.is_empty():
				return rhid
	return "home_clover"


func _resolve_bound_home() -> Variant:
	if kernel == null or is_street_mode():
		return null
	var hid := _resolve_bound_home_id()
	if kernel.has_method("get_home_by_id"):
		var h_obj: Variant = kernel.call("get_home_by_id", hid)
		if h_obj != null:
			return h_obj
	return kernel.get("home")


func is_street_mode() -> bool:
	return not _street_pid.is_empty()


func open_for_street_building(p_kernel: Node, placement_id: String) -> void:
	if p_kernel != null:
		kernel = p_kernel
	if kernel == null or kernel.get("tile_map") == null:
		return
	if catalog == null and kernel.get("world_props") != null:
		catalog = kernel.world_props.catalog
	var tm: Variant = kernel.get("tile_map")
	if not (tm.placements is Dictionary) or not (tm.placements as Dictionary).has(placement_id):
		return
	var pd: Dictionary = (tm.placements as Dictionary)[placement_id] as Dictionary
	var pk := String(pd.get("kind", ""))
	if not Blueprint.STREET_FACADE_KINDS.has(pk) or bool(pd.get("on_plaza", false)):
		return
	_target_home_id = ""
	_street_pid = placement_id
	_street_pd = pd.duplicate(true)
	_street_default_cfg = Blueprint.default_street_facade_config(_street_pd)
	_street_cfg = Blueprint.get_street_facade_config(tm, _street_pd)
	_tab = "exterior"
	_pending_procure = {}
	_status_banner = ""
	_status_banner_t = 0.0
	_dragging_orbit = false
	_orbit_cam_dirty = false
	_layout_dirty = true
	_kstate.reset(self)
	is_open = true
	visible = true
	set_process(true)
	if DisplayServer.get_name() != "headless":
		_ensure_preview_viewport()
	_compute_layout_and_buttons()
	_sync_venue_name_edit()
	_sync_preview_vp_size()
	_rebuild_preview_geometry(true)
	ValleyPocketUiTheme.play_sfx("open", self)
	queue_redraw()


func open_modal(initial_tab: String = "structure", target_home_id: String = "") -> void:
	if kernel == null:
		return
	_street_pid = ""
	_street_pd = {}
	_street_cfg = {}
	_street_default_cfg = {}
	_target_home_id = target_home_id.strip_edges()
	_tab = initial_tab if initial_tab in ["structure", "exterior", "venue", "drafts", "project"] else "structure"
	var home: Variant = _resolve_bound_home()
	if home == null:
		return
	if _target_home_id.is_empty() and home.get("bound_home_id") != null:
		_target_home_id = String(home.get("bound_home_id")).strip_edges()
	_load_venue_draft_from_home()
	var ren: Variant = home.get("renovation")
	_move_yard = true
	if ren != null and bool(ren.call("is_preparing")):
		var ap: Dictionary = ren.get("active_project") as Dictionary
		_move_yard = ap.get("move_yard", true)
		_working_bp = Blueprint.normalize_blueprint(ap.get("blueprint", {}) as Dictionary)
		var to_arr: Array = ap.get("target_origin", []) as Array if ap.get("target_origin") is Array else []
		_preferred_origin = Vector2i(int(to_arr[0]), int(to_arr[1])) if to_arr.size() >= 2 else Vector2i(-999, -999)
	else:
		_working_bp = (home.call("get_effective_blueprint") as Dictionary).duplicate(true)
		_preferred_origin = Vector2i(-999, -999)
	if bool(_working_bp.get("is_tent", false)) and _tab == "exterior":
		_working_bp["is_tent"] = false
	_project_subtab = "build" if (ren != null and ren.has_active_project()) else "assets"
	_selected_room = "main"
	_draft_page = 0
	_pending_procure = {}
	_status_banner = ""
	_status_banner_t = 0.0
	_reconfirm_hash = ""
	_reconfirm_quote = {}
	_use_loan = false
	_loan_project_id = String((ren.active_project as Dictionary).get("id", "")) if (ren != null and bool(ren.call("is_preparing"))) else ""
	_dragging_orbit = false
	_orbit_cam_dirty = false
	_layout_dirty = true
	_kstate.reset(self)
	if _tab == "drafts" and ren != null and not (ren.drafts as Array).is_empty():
		_selected_draft_id = String(((ren.drafts as Array)[0] as Dictionary).get("id", ""))
	else:
		_selected_draft_id = ""
	is_open = true
	visible = true
	set_process(true)
	if DisplayServer.get_name() != "headless":
		_ensure_preview_viewport()
	_compute_layout_and_buttons()
	_sync_venue_name_edit()
	_sync_preview_vp_size()
	_refresh_quote_and_preview(true)
	ValleyPocketUiTheme.play_sfx("open", self)
	queue_redraw()


func close_modal() -> void:
	if not is_open:
		return
	is_open = false
	_dragging_orbit = false
	_orbit_cam_dirty = false
	set_process(false)
	_kstate.reset(self)
	_sync_venue_name_edit()
	if _preview_vp != null:
		_preview_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	IsleMotionScript.animate_modal_close(self, func() -> void:
		if not is_open:
			_teardown_preview_viewport()
		closed.emit()
	)


func _teardown_preview_viewport() -> void:
	if is_instance_valid(_preview_vp):
		if _preview_vp.get_parent() == self:
			remove_child(_preview_vp)
		_preview_vp.queue_free()
	_preview_vp = null
	_preview_world_root = null
	_preview_model_holder = null
	_preview_cam = null
	_preview_env = null
	_preview_sun = null
	_preview_porch_light = null
	_preview_outline_mat = null
	_preview_turf_mat = null
	_preview_rim_mat = null
	_preview_stone_mat = null
	_preview_mat_pool.clear()
	_last_preview_bp_sig = ""
	_last_preview_light_dusk = -1


func refresh() -> void:
	if not is_open:
		return
	_layout_dirty = true
	_refresh_quote_and_preview(false)
	queue_redraw()


func _process(delta: float) -> void:
	if not is_open or kernel == null:
		set_process(false)
		return
	var need_draw := false
	if _orbit_cam_dirty:
		_orbit_cam_dirty = false
		_update_preview_camera()
		need_draw = true
	if _status_banner_t > 0.0:
		_status_banner_t -= delta
		if _status_banner_t <= 0.0:
			_status_banner = ""
			need_draw = true
	var home: Variant = _resolve_bound_home()
	if home != null and home.renovation != null and home.renovation.is_under_construction():
		_timer_acc += delta
		if _timer_acc >= 1.0:
			_timer_acc = 0.0
			_refresh_deliver_pre_cache()
			_layout_dirty = true
			need_draw = true
	if need_draw:
		queue_redraw()


func _set_banner(msg: String) -> void:
	_status_banner = msg
	_status_banner_t = 3.2 if not msg.is_empty() else 0.0


func _get_selected_draft() -> Dictionary:
	var h_ref: Variant = _resolve_bound_home()
	if h_ref == null or h_ref.get("renovation") == null or _selected_draft_id.is_empty():
		return {}
	var ren: Variant = h_ref.renovation
	for d in (ren.drafts as Array):
		if String((d as Dictionary).get("id", "")) == _selected_draft_id:
			return d as Dictionary
	return {}


func get_selected_draft_critique_pins() -> Array[Dictionary]:
	var dd := _get_selected_draft()
	if dd.is_empty():
		return []
	var raw_pins: Variant = dd.get("critique_pins", [])
	var out: Array[Dictionary] = []
	if raw_pins is Array:
		for pv in (raw_pins as Array):
			if pv is Dictionary:
				out.append((pv as Dictionary).duplicate(true))
	return out


func _compute_preview_blueprint() -> Dictionary:
	if _tab == "drafts":
		var dd := _get_selected_draft()
		if not dd.is_empty():
			return Blueprint.normalize_blueprint(dd.get("blueprint", {}) as Dictionary)
	var h_pb: Variant = _resolve_bound_home()
	if _tab == "project" and h_pb != null and h_pb.renovation != null and h_pb.renovation.has_active_project():
		var ap: Dictionary = h_pb.renovation.active_project as Dictionary
		return Blueprint.normalize_blueprint(ap.get("blueprint", {}) as Dictionary)
	return Blueprint.normalize_blueprint(_working_bp)


func _get_preview_blueprint() -> Dictionary:
	if _cached_preview_bp.is_empty():
		_cached_preview_bp = _compute_preview_blueprint()
	return _cached_preview_bp


func _refresh_deliver_pre_cache() -> void:
	_cached_deliver_pre = {}
	var h_dp: Variant = _resolve_bound_home()
	if kernel == null or h_dp == null or h_dp.renovation == null:
		return
	var ren: Variant = h_dp.renovation
	if ren.is_under_construction():
		_cached_deliver_pre = ren.can_deliver_construction_now(h_dp, kernel.tile_map, kernel.onboarding, kernel.clock, kernel.get("homes"))


func _sync_preview_vp_size() -> void:
	if _preview_vp == null or not _preview_rect.has_area():
		return
	var inner_sz := _preview_rect.grow(-3.0).size
	var target_sz := Vector2i(clampi(int(roundf(inner_sz.x)), 120, 480), clampi(int(roundf(inner_sz.y)), 96, 360))
	if _preview_vp.size != target_sz:
		_preview_vp.size = target_sz
		if DisplayServer.get_name() != "headless":
			_preview_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
			_preview_vp.render_target_update_mode = SubViewport.UPDATE_ONCE


func _get_bound_home_origin() -> Vector2i:
	if kernel == null:
		return Vector2i(-1, -1)
	var hid := _resolve_bound_home_id()
	if kernel.get("homes") != null and kernel.get("tile_map") != null:
		var pl: Dictionary = kernel.homes.get_home_placement(hid, kernel.tile_map)
		if not pl.is_empty():
			return Vector2i(int(pl.get("cx", -1)), int(pl.get("cz", -1)))
	if hid == "home_clover" and kernel.get("onboarding") != null:
		return kernel.onboarding.player_tent_cell
	return Vector2i(-1, -1)


func _get_preview_origin() -> Vector2i:
	if _tab == "drafts":
		var dd := _get_selected_draft()
		if not dd.is_empty():
			var po_a: Array = dd.get("preferred_origin", []) as Array if dd.get("preferred_origin") is Array else []
			if po_a.size() >= 2:
				return Vector2i(int(po_a[0]), int(po_a[1]))
			var qd: Dictionary = dd.get("quote", {}) as Dictionary if dd.get("quote") is Dictionary else {}
			var ta: Array = qd.get("target_origin", []) as Array if qd.get("target_origin") is Array else []
			if ta.size() >= 2:
				return Vector2i(int(ta[0]), int(ta[1]))
		return Vector2i(-999, -999)
	var h_po: Variant = _resolve_bound_home()
	if _tab == "project" and h_po != null and h_po.renovation != null and h_po.renovation.has_active_project():
		var ap: Dictionary = h_po.renovation.active_project as Dictionary
		var ta2: Array = ap.get("target_origin", []) as Array if ap.get("target_origin") is Array else []
		if ta2.size() >= 2:
			return Vector2i(int(ta2[0]), int(ta2[1]))
	return _preferred_origin


func _refresh_quote_and_preview(force_3d: bool = false) -> void:
	if kernel == null:
		return
	_working_bp = Blueprint.normalize_blueprint(_working_bp)
	var rms: Dictionary = _working_bp.get("rooms", {}) as Dictionary
	if not rms.has(_selected_room):
		_selected_room = "main"
	_cached_preview_bp = _compute_preview_blueprint()
	_refresh_deliver_pre_cache()
	var pbp := _cached_preview_bp
	var porigin := _get_preview_origin()
	_quote_cache = kernel.call("renovation_quote", pbp, porigin, _resolve_bound_home_id()) as Dictionary
	_sync_loan_toggle_for_active_project()
	_layout_dirty = true
	_rebuild_preview_geometry(force_3d)


func _sync_loan_toggle_for_active_project() -> void:
	## Ensures a newly created or switched project NEVER inherits a previous project's loan toggle.
	var h_sl: Variant = _resolve_bound_home()
	if kernel == null or h_sl == null or h_sl.renovation == null:
		_use_loan = false
		_loan_project_id = ""
		_reconfirm_hash = ""
		_reconfirm_quote = {}
		return
	var ren: Variant = h_sl.renovation
	if not ren.is_preparing():
		_use_loan = false
		_loan_project_id = ""
		_reconfirm_hash = ""
		_reconfirm_quote = {}
		return
	var cur_pid := String((ren.active_project as Dictionary).get("id", ""))
	if cur_pid != _loan_project_id:
		_use_loan = false
		_loan_project_id = cur_pid
		_reconfirm_hash = ""
		_reconfirm_quote = {}
		_project_subtab = "build"
	if int(h_sl.loan_balance) > 0:
		_use_loan = false


func get_start_settlement_preview() -> Dictionary:
	## Exact pre-start payment & loan preview matching IsleHouseRenovation.start_construction().
	var h_sp: Variant = _resolve_bound_home()
	if kernel == null or h_sp == null or h_sp.renovation == null:
		return {}
	_sync_loan_toggle_for_active_project()
	var ren: Variant = h_sp.renovation
	if not ren.is_preparing():
		return {}
	var ap: Dictionary = ren.active_project as Dictionary
	var q_src: Dictionary = _reconfirm_quote if not _reconfirm_quote.is_empty() else ap
	var fee := int(q_src.get("fee_bells", ap.get("fee_bells", 0)))
	var min_down := int(q_src.get("min_loan_down_payment", ap.get("min_loan_down_payment", 0)))
	var res_b := int(ap.get("reserve_bells", 0))
	var can_loan := (int(h_sp.loan_balance) == 0)
	var use_l := _use_loan and can_loan
	var pay_now := 0
	var borrow_amt := 0
	var refund_excess := maxi(0, res_b - fee)
	if use_l:
		var down_paid := mini(res_b, fee)
		if down_paid < min_down:
			pay_now = min_down - down_paid
			down_paid = min_down
		borrow_amt = maxi(0, fee - down_paid)
	else:
		pay_now = maxi(0, fee - res_b)
	return {
		"fee_bells": fee,
		"reserve_bells": res_b,
		"min_down_payment": min_down,
		"can_loan": can_loan,
		"use_loan": use_l,
		"pay_now": pay_now,
		"borrow_amount": borrow_amt,
		"refund_excess": refund_excess,
	}


func _compute_preview_adjacency(pbp: Dictionary) -> Dictionary:
	if bool(pbp.get("is_tent", false)):
		return {}
	var ext_p: Dictionary = pbp.get("exterior", {}) as Dictionary if pbp.get("exterior") is Dictionary else {}
	var want_join := bool(ext_p.get("rowhouse_join", false))
	var wing_m := String(ext_p.get("wing_mode", "none"))
	var adj := {}
	if kernel != null and kernel.get("tile_map") != null:
		var tm = kernel.tile_map
		var orig := _get_preview_origin()
		var pid := ""
		if tm.get("placements") is Dictionary:
			for pk in (tm.placements as Dictionary).keys():
				var pd := (tm.placements as Dictionary)[pk] as Dictionary
				if String(pd.get("kind", "")) in ["player_house", "player_tent"]:
					pid = String(pk)
					if orig.x < 0:
						orig = Vector2i(int(pd.get("cx", -1)), int(pd.get("cz", -1)))
					break
		if orig.x >= 0:
			adj = Blueprint.compute_building_adjacency(tm, pid, orig.x, orig.y, int(pbp.get("footprint_w", 3)), int(pbp.get("footprint_h", 3)), pbp, kernel.get("homes"))
	if want_join and not bool(adj.get("touch_left", false)) and not bool(adj.get("touch_right", false)):
		adj["connect_left"] = (wing_m != "left_l")
		adj["connect_right"] = (wing_m != "right_l")
		adj["sig"] = "preview_join|%d%d" % [1 if bool(adj["connect_left"]) else 0, 1 if bool(adj["connect_right"]) else 0]
	return adj


func _compute_street_preview_adjacency() -> Dictionary:
	if kernel == null or kernel.get("tile_map") == null or _street_pd.is_empty():
		return {}
	var tm = kernel.tile_map
	var cx := int(_street_pd.get("cx", 0))
	var cz := int(_street_pd.get("cz", 0))
	var fw := maxi(1, int(_street_pd.get("w", 3)))
	var fh := maxi(1, int(_street_pd.get("h", 3)))
	var want_join := bool(_street_cfg.get("rowhouse_join", false))
	var adj := Blueprint.compute_building_adjacency(tm, _street_pid, cx, cz, fw, fh, {"exterior": {"rowhouse_join": want_join}}, kernel.get("homes"))
	if want_join and not bool(adj.get("touch_left", false)) and not bool(adj.get("touch_right", false)):
		adj["connect_left"] = true
		adj["connect_right"] = true
		adj["sig"] = "street_preview_join|11"
	return adj


func _rebuild_preview_geometry(force: bool = false) -> void:
	if _preview_vp == null or _preview_model_holder == null or _preview_cam == null:
		return
	if is_street_mode():
		var sadj := _compute_street_preview_adjacency()
		var s_sig := "street|%s|%s|%s" % [_street_pid, JSON.stringify(_street_cfg), String(sadj.get("sig", ""))]
		var s_changed := (s_sig != _last_preview_bp_sig) or (force and _preview_model_holder.get_child_count() == 0)
		if s_changed:
			_last_preview_bp_sig = s_sig
			for c in _preview_model_holder.get_children():
				_preview_model_holder.remove_child(c)
				c.queue_free()
			if DisplayServer.get_name() != "headless" and kernel != null and kernel.get("world_props") != null and kernel.world_props.has_method("build_street_building_preview_node"):
				var sm: Node3D = kernel.world_props.call("build_street_building_preview_node", _street_pd, _street_cfg, sadj) as Node3D
				if sm != null:
					_preview_model_holder.add_child(sm)
			_last_preview_light_dusk = -1
		_apply_preview_lighting_and_materials(s_changed)
		_update_preview_camera()
		return
	var pbp := _get_preview_blueprint()
	var padj := _compute_preview_adjacency(pbp)
	var venue_ctx := _build_preview_venue_ctx()
	var bp_sig := JSON.stringify(pbp) + "|" + String(padj.get("sig", "")) + "|" + _build_preview_venue_sig()
	var geom_changed := (bp_sig != _last_preview_bp_sig) or (force and _preview_model_holder.get_child_count() == 0)
	if geom_changed:
		_last_preview_bp_sig = bp_sig
		for c in _preview_model_holder.get_children():
			_preview_model_holder.remove_child(c)
			c.queue_free()
		if catalog != null and DisplayServer.get_name() != "headless":
			var m := Blueprint.build_exterior_preview_node(pbp, catalog, padj, venue_ctx)
			_preview_model_holder.add_child(m)
		_last_preview_light_dusk = -1
	_apply_preview_lighting_and_materials(geom_changed)
	_update_preview_camera(pbp)


func _apply_preview_lighting_and_materials(force_mats: bool = false) -> void:
	if _preview_vp == null or _preview_model_holder == null:
		return
	var dusk_tag := 1 if _preview_dusk else 0
	if not force_mats and dusk_tag == _last_preview_light_dusk:
		return
	_last_preview_light_dusk = dusk_tag
	_apply_preview_lighting()
	if DisplayServer.get_name() != "headless":
		for ch in _preview_model_holder.get_children():
			_isolate_and_light_preview_node(ch)
		_preview_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
		_preview_vp.render_target_update_mode = SubViewport.UPDATE_ONCE


func _update_preview_camera(pbp_in: Dictionary = {}) -> void:
	if _preview_vp == null or _preview_cam == null:
		return
	var fw := 3
	var floors := 1
	var is_t := false
	if is_street_mode():
		fw = maxi(3, int(_street_pd.get("w", 4)))
		floors = 2 if String(_street_pd.get("kind", "")) == "shop_t2" else 1
	else:
		var pbp := pbp_in if not pbp_in.is_empty() else _get_preview_blueprint()
		fw = int(pbp.get("footprint_w", 3))
		floors = int(pbp.get("floors", 1))
		is_t = bool(pbp.get("is_tent", false))
	var focus_y := 1.9 if is_t else (3.1 if floors == 1 else 4.55)
	var cam_ortho := 7.4 if is_t else (9.1 + float(fw - 3) * 1.15 + float(floors - 1) * 1.85)
	_preview_cam.size = cam_ortho
	var dist := 22.0
	var yaw_r := deg_to_rad(_orbit_yaw_deg)
	var pitch_r := deg_to_rad(25.0)
	var cam_pos := Vector3(
		sin(yaw_r) * cos(pitch_r) * dist,
		focus_y + sin(pitch_r) * dist,
		cos(yaw_r) * cos(pitch_r) * dist
	)
	_preview_cam.look_at_from_position(cam_pos, Vector3(0.0, focus_y * 0.78, 0.0), Vector3.UP)
	if DisplayServer.get_name() != "headless":
		_preview_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
		_preview_vp.render_target_update_mode = SubViewport.UPDATE_ONCE


func _rebuild_3d_preview(force: bool = false) -> void:
	_rebuild_preview_geometry(force)


func _get_item_thumb(item_id: String) -> Texture2D:
	if kernel == null:
		return null
	var tb: Variant = kernel.get("thumb_baker")
	if tb != null and tb.has_method("get_thumb"):
		return tb.call("get_thumb", item_id) as Texture2D
	return null


func _format_dur_zh(sec: int) -> String:
	if sec <= 0:
		return "即时"
	var h := sec / 3600
	var m := (sec % 3600) / 60
	var s := sec % 60
	if h > 0:
		return "%d时%d分" % [h, m] if m > 0 else "%d小时" % h
	if m > 0:
		return "%d分" % m if s == 0 else "%d分%d秒" % [m, s]
	return "%d秒" % s


func _opt_label(arr: Array[Dictionary], id: String) -> String:
	for o in arr:
		if String(o["id"]) == id:
			return String(o["label"])
	return id


func _cycle_opt(arr: Array[Dictionary], cur_id: String, dir: int = 1) -> String:
	var idx := 0
	for i in range(arr.size()):
		if String(arr[i]["id"]) == cur_id:
			idx = i
			break
	return String(arr[posmod(idx + dir, arr.size())]["id"])


func _cycle_str(arr: Array, cur_s: String, dir: int = 1) -> String:
	var idx := arr.find(cur_s)
	if idx < 0:
		idx = 0
	return String(arr[posmod(idx + dir, arr.size())])


func _compute_floorplan_room_rects(fr: Rect2, bp_override: Dictionary = {}) -> Dictionary:
	var pbp := bp_override if not bp_override.is_empty() else _get_preview_blueprint()
	var rms: Dictionary = pbp.get("rooms", {}) as Dictionary if pbp.get("rooms") is Dictionary else {}
	var is_t := bool(pbp.get("is_tent", false))
	var mr: Dictionary = rms.get("main", {}) as Dictionary if rms.get("main") is Dictionary else {}
	var mw_m := 10.4 if is_t else float(mr.get("width_m", 13.2))
	var md_m := 8.0 if is_t else float(mr.get("depth_m", 9.8))
	var tw := clampf((mw_m - 10.4) / 11.6, 0.0, 1.0)
	var td := clampf((md_m - 8.0) / 7.6, 0.0, 1.0)

	var compact_fp := fr.size.x < 210.0
	var c1 := roundf(fr.position.x + fr.size.x * (0.43 if compact_fp else 0.44))
	var cy1 := roundf(fr.position.y + fr.size.y * 0.50)
	if compact_fp:
		var m_w := roundf(lerpf(31.0, 44.0, tw))
		var m_h := roundf(lerpf(18.0, 25.0, td))
		var main_r := Rect2(roundf(c1 - m_w * 0.5), roundf(cy1 - m_h * 0.5), m_w, m_h)
		var b_w := roundf(lerpf(28.0, 35.0, tw))
		var s_w := roundf(lerpf(25.0, 29.0, tw))
		var s_h := roundf(lerpf(17.0, 20.0, td))
		return {
			"main": main_r,
			"back": Rect2(roundf(c1 - b_w * 0.5), main_r.position.y - 20.0, b_w, 17.0),
			"left": Rect2(main_r.position.x - s_w - 3.0, roundf(cy1 - s_h * 0.5), s_w, s_h),
			"right": Rect2(main_r.end.x + 3.0, roundf(cy1 - s_h * 0.5), s_w, s_h),
			"upstairs": Rect2(fr.end.x - 35.0, fr.position.y + 8.0, 29.0, 16.0),
			"upstairs_left": Rect2(fr.end.x - 35.0, fr.position.y + 27.0, 29.0, 15.0),
			"upstairs_right": Rect2(fr.end.x - 35.0, fr.position.y + 45.0, 29.0, 15.0),
			"basement": Rect2(fr.position.x + 6.0, fr.position.y + 8.0, 29.0, 16.0),
		}
	var m_w2 := roundf(lerpf(38.0, 56.0, tw))
	var m_h2 := roundf(lerpf(20.0, 30.0, td))
	var main_r2 := Rect2(roundf(c1 - m_w2 * 0.5), roundf(cy1 - m_h2 * 0.5), m_w2, m_h2)
	var b_w2 := roundf(lerpf(34.0, 44.0, tw))
	var s_w2 := roundf(lerpf(31.0, 36.0, tw))
	var s_h2 := roundf(lerpf(19.0, 23.0, td))
	return {
		"main": main_r2,
		"back": Rect2(roundf(c1 - b_w2 * 0.5), main_r2.position.y - 23.0, b_w2, 19.0),
		"left": Rect2(main_r2.position.x - s_w2 - 4.0, roundf(cy1 - s_h2 * 0.5), s_w2, s_h2),
		"right": Rect2(main_r2.end.x + 4.0, roundf(cy1 - s_h2 * 0.5), s_w2, s_h2),
		"upstairs": Rect2(fr.end.x - 41.0, fr.position.y + 10.0, 33.0, 18.0),
		"upstairs_left": Rect2(fr.end.x - 41.0, fr.position.y + 32.0, 33.0, 16.0),
		"upstairs_right": Rect2(fr.end.x - 41.0, fr.position.y + 52.0, 33.0, 16.0),
		"basement": Rect2(fr.position.x + 8.0, fr.position.y + 10.0, 33.0, 18.0),
	}


func _add_btn(rect: Rect2, action: String, payload: Variant, style: String = "normal", active: bool = false, icon: String = "", label: String = "", extra: Dictionary = {}) -> void:
	var bid := "b_%d" % _buttons.size()
	var d := {
		"id": bid,
		"rect": rect,
		"action": action,
		"payload": payload,
		"style": style,
		"active": active,
		"icon": icon,
		"label": label,
	}
	for ek in extra.keys():
		d[ek] = extra[ek]
	_buttons.append(d)


func _compute_layout_and_buttons() -> void:
	_layout_dirty = false
	var vs := size
	if vs.x < 10.0 or vs.y < 10.0:
		return
	_is_compact = (vs.x <= 590.0 or vs.y <= 385.0)
	var pw := minf(vs.x - 12.0, 524.0 if _is_compact else 638.0)
	var ph := minf(vs.y - 12.0, 346.0 if _is_compact else 396.0)
	var px := roundf((vs.x - pw) * 0.5)
	var py := roundf((vs.y - ph) * 0.5)
	_panel_rect = Rect2(px, py, pw, ph)

	var pad := 8.0 if _is_compact else 10.0
	var hdr_h := 24.0 if _is_compact else 26.0
	_move_home_rect = Rect2(px + pad + 120.0, py + pad, 94.0, hdr_h) if (not is_street_mode() and _can_mutate_bound_home()) else Rect2()
	_close_rect = Rect2(px + pw - pad - 24.0, py + pad, 24.0, hdr_h)

	var content_y := py + pad + hdr_h + (11.0 if _is_compact else 14.0)
	var content_h := py + ph - pad - content_y
	var left_w := 196.0 if _is_compact else 238.0
	var gap := 8.0 if _is_compact else 10.0
	var right_x := px + pad + left_w + gap
	var right_w := px + pw - pad - right_x

	if is_street_mode():
		_move_home_rect = Rect2()
		_venue_name_rect = Rect2()
		_sync_venue_name_edit()
		_preview_rect = Rect2(px + pad, content_y, left_w, content_h)
		_floorplan_rect = Rect2()
		_tab_rects.clear()
		_buttons.clear()
		_add_btn(Rect2(_preview_rect.position.x + 5.0, _preview_rect.end.y - 24.0, 22.0, 19.0), "orbit", -30.0, "normal", false, "chevron_left", "")
		_add_btn(Rect2(_preview_rect.end.x - 27.0, _preview_rect.end.y - 24.0, 22.0, 19.0), "orbit", 30.0, "normal", false, "chevron_right", "")
		_add_btn(Rect2(_preview_rect.end.x - 27.0, _preview_rect.position.y + 5.0, 22.0, 19.0), "toggle_dusk", null, "gold" if _preview_dusk else "normal", _preview_dusk, "moon" if _preview_dusk else "sun", "")
		var s_foot_h := 24.0
		var s_body_r := Rect2(right_x, content_y, right_w, content_h - s_foot_h - 6.0)
		_layout_street_exterior_tab(s_body_r)
		var sfy := s_body_r.end.y + 6.0
		var street_modified := (_street_cfg != Blueprint.normalize_street_facade_config(_street_default_cfg, _street_default_cfg))
		if street_modified:
			var s_rst_w := floorf((right_w - 6.0) * 0.40)
			var s_app_w := right_w - s_rst_w - 6.0
			_add_btn(Rect2(right_x, sfy, s_rst_w, s_foot_h), "street_reset", null, "normal", false, "undo", "恢复默认")
			_add_btn(Rect2(right_x + s_rst_w + 6.0, sfy, s_app_w, s_foot_h), "street_apply", null, "coral", false, "palette", "应用风貌")
		else:
			_add_btn(Rect2(right_x, sfy, right_w, s_foot_h), "street_apply", null, "coral", false, "palette", "应用风貌")
		return

	# Left Column: 58% Scenic 3D Diorama + 42% Interactive 2D Blueprint
	var prev_h := roundf(content_h * 0.58)
	_preview_rect = Rect2(px + pad, content_y, left_w, prev_h)
	_floorplan_rect = Rect2(px + pad, _preview_rect.end.y + 6.0, left_w, content_h - prev_h - 6.0)

	# Right Column Top Tabs
	_tab_rects.clear()
	var tab_h := 22.0 if _is_compact else 24.0
	var tab_gap := 3.0 if _is_compact else 4.0
	var tab_w := floorf((right_w - tab_gap * float(TABS.size() - 1)) / float(TABS.size()))
	for ti in range(TABS.size()):
		_tab_rects.append(Rect2(right_x + float(ti) * (tab_w + tab_gap), content_y, tab_w, tab_h))

	var body_y := content_y + tab_h + 6.0
	var foot_h := 24.0 if _tab in ["structure", "exterior", "venue"] else 0.0
	var body_h := py + ph - pad - body_y - (foot_h + 6.0 if foot_h > 0.0 else 0.0)
	var body_r := Rect2(right_x, body_y, right_w, body_h)
	_venue_name_rect = Rect2()
	_venue_thumb_rect = Rect2()
	_venue_design_name_rect = Rect2()
	_venue_summary_rect = Rect2()

	_buttons.clear()

	# Diorama Controls: Orbit < / > + Day/Dusk Lighting Toggle
	_add_btn(Rect2(_preview_rect.position.x + 5.0, _preview_rect.end.y - 24.0, 22.0, 19.0), "orbit", -30.0, "normal", false, "chevron_left", "")
	_add_btn(Rect2(_preview_rect.end.x - 27.0, _preview_rect.end.y - 24.0, 22.0, 19.0), "orbit", 30.0, "normal", false, "chevron_right", "")
	_add_btn(Rect2(_preview_rect.end.x - 27.0, _preview_rect.position.y + 5.0, 22.0, 19.0), "toggle_dusk", null, "gold" if _preview_dusk else "normal", _preview_dusk, "moon" if _preview_dusk else "sun", "")

	var origin := _get_preview_origin()
	var cur_origin := _get_bound_home_origin()
	if _tab != "project" and origin.x >= 0 and cur_origin.x >= 0 and origin != cur_origin:
		_add_btn(Rect2(_preview_rect.get_center().x - 62, _preview_rect.end.y - 24, 124, 19), "move_yard", null, "mint" if _move_yard else "normal", _move_yard, "", "✓ 连同庭院移走" if _move_yard else "□ 连同庭院移走")

	# Interactive 2D Blueprint Room Tiles (directly clickable when editing Structure/Exterior!)
	var fp_rects := _compute_floorplan_room_rects(_floorplan_rect)
	var pbp := _get_preview_blueprint()
	var p_rms: Dictionary = pbp.get("rooms", {}) as Dictionary
	var can_click_rooms := (_tab in ["structure", "exterior"])
	if can_click_rooms:
		for rid in Blueprint.ROOM_SLOTS:
			var r_tile: Rect2 = fp_rects[rid] as Rect2
			var on_r := p_rms.has(rid)
			var sel_r := (rid == _selected_room and _tab == "structure")
			_add_btn(r_tile, "room_pill", rid, "coral" if sel_r else ("mint" if on_r else "normal"), on_r, "", String(ROOM_SHORT_ZH.get(rid, rid)), {"kind": "fp_room", "rid": rid})

	# Auto-shift button inside floorplan bottom bar if site conflict has suggested origin
	var sug_a: Variant = _quote_cache.get("suggested_origin", [])
	if _tab in ["structure", "exterior"] and sug_a is Array and (sug_a as Array).size() == 2:
		_add_btn(Rect2(_floorplan_rect.end.x - 54.0, _floorplan_rect.end.y - 21.0, 49.0, 17.0), "apply_suggested_origin", sug_a, "coral", false, "", "避让")

	if kernel == null:
		return

	match _tab:
		"structure": _layout_structure_tab(body_r)
		"exterior": _layout_exterior_tab(body_r)
		"venue": _layout_venue_tab(body_r)
		"drafts": _layout_drafts_tab(body_r)
		"project": _layout_project_tab(body_r)

	# Shared Footer for Structure, Exterior & Venue tabs
	if _tab == "venue" and foot_h > 0.0:
		var fy_v := body_r.end.y + 6.0
		var can_mut_v := _can_mutate_bound_home()
		var dirty_v := _is_venue_draft_dirty()
		var is_def_v := _is_venue_draft_default()
		var rst_w := floorf((right_w - 6.0) * 0.42)
		var save_w := right_w - rst_w - 6.0
		var rst_ic := "undo" if rst_w >= 88.0 else ""
		_add_btn(Rect2(right_x, fy_v, rst_w, foot_h), "venue_reset", null, "normal" if (can_mut_v and not is_def_v) else "locked", false, rst_ic, "恢复默认")
		var save_lbl := "保存挂牌" if (can_mut_v and dirty_v) else ("已保存" if can_mut_v else "只读")
		var save_sty := "coral" if (can_mut_v and dirty_v) else "locked"
		_add_btn(Rect2(right_x + rst_w + 6.0, fy_v, save_w, foot_h), "venue_save", null, save_sty, false, "check", save_lbl)
	elif foot_h > 0.0:
		var fy := body_r.end.y + 6.0
		var reset_w := 28.0
		var draft_w := 80.0 if _is_compact else 88.0
		var cta_w := right_w - reset_w - draft_w - 8.0
		_add_btn(Rect2(right_x, fy, reset_w, foot_h), "reset_bp", null, "normal", false, "undo", "")
		_add_btn(Rect2(right_x + reset_w + 4.0, fy, draft_w, foot_h), "save_draft", null, "mint", false, "copy", "存草案")
		var cta := _primary_cta_info()
		_add_btn(Rect2(right_x + reset_w + draft_w + 8.0, fy, cta_w, foot_h), String(cta["action"]), cta.get("payload", null), String(cta["style"]), false, String(cta["icon"]), String(cta["label"]))
	_sync_venue_name_edit()


func _primary_cta_info() -> Dictionary:
	var h_cta: Variant = _resolve_bound_home()
	if h_cta == null or h_cta.renovation == null:
		return {"action": "noop", "style": "locked", "icon": "check", "label": "确认"}
	var ren: Variant = h_cta.renovation
	if ren.is_under_construction():
		return {"action": "noop", "style": "locked", "icon": "hardhat", "label": "施工中"}
	var ch := String(_quote_cache.get("change_kind", "none"))
	var ok_q := bool(_quote_cache.get("ok", false))
	var fee := int(_quote_cache.get("fee_bells", 0))
	if ch == "none":
		if h_cta.stage <= 0 and bool(_working_bp.get("is_tent", false)):
			return {"action": "set_footprint", "payload": [3, 3], "style": "coral", "icon": "home", "label": "建正式屋"}
		return {"action": "noop", "style": "locked", "icon": "check", "label": "无变更"}
	if ch == "cosmetic":
		if h_cta.stage <= 0:
			return {"action": "set_footprint", "payload": [3, 3], "style": "coral", "icon": "home", "label": "建正式屋"}
		if not ok_q:
			return {"action": "noop", "style": "locked", "icon": "alert", "label": "有冲突"}
		return {"action": "apply_cosmetic", "style": "coral", "icon": "palette", "label": "焕新 %sG" % IsleWalletScript.format_number(fee)}
	if not ok_q:
		return {"action": "noop", "style": "locked", "icon": "alert", "label": "有冲突"}
	if ren.is_preparing():
		return {"action": "revise_project", "style": "coral", "icon": "house_edit", "label": "改定方案"}
	return {"action": "create_project", "style": "coral", "icon": "hardhat", "label": "立项筹备"}


func _struct_metrics(br: Rect2) -> Dictionary:
	## Shared by layout and draw. Short windows tighten every band so the quote line keeps its own row.
	var tight := br.size.y < 216.0
	var y := br.position.y + (6.0 if tight else 8.0)
	var fp_h := 26.0 if tight else (32.0 if _is_compact else 36.0)
	var card_y := y + fp_h + (4.0 if tight else (8.0 if _is_compact else 10.0))
	var st_y := card_y + (21.0 if tight else (28.0 if _is_compact else 32.0))
	var st_h := 20.0 if (tight or _is_compact) else 22.0
	var tg_y := st_y + st_h + (4.0 if tight else (8.0 if _is_compact else 12.0))
	var tg_h := 20.0 if (tight or _is_compact) else 22.0
	var card_h := (tg_y + tg_h + 5.0 - card_y) if tight else (88.0 if _is_compact else 104.0)
	return {
		"tight": tight, "y": y, "fp_h": fp_h, "card_y": card_y, "card_h": card_h,
		"title_y": card_y + (15.0 if tight else 19.0), "icon_y": card_y + (5.0 if tight else 9.0),
		"st_y": st_y, "st_h": st_h, "tg_y": tg_y, "tg_h": tg_h,
		"row_y": card_y + card_h + (4.0 if tight else (6.0 if _is_compact else 8.0)),
		"qy": br.end.y - (18.0 if tight else (50.0 if _is_compact else 56.0)),
		"sb_w": 18.0 if tight else 22.0, "lbl_w": 14.0 if tight else 20.0,
	}


func _layout_structure_tab(br: Rect2) -> void:
	var ix := br.position.x + 8.0
	var iw := br.size.x - 16.0
	var sm := _struct_metrics(br)
	var y := float(sm["y"])
	var gap := 4.0

	# Band 1: 4 Visual Grid-Silhouette Footprint Cards + 1F/2F Floor Selector
	var fp_h := float(sm["fp_h"])
	var fl_w := 34.0 if _is_compact else 40.0
	var fp_w := floorf((iw - fl_w * 2.0 - gap * 5.0 - 4.0) / 4.0)
	var is_tent_w := bool(_working_bp.get("is_tent", false))
	for i in range(Blueprint.FOOTPRINT_TIERS.size()):
		var td := Blueprint.FOOTPRINT_TIERS[i]
		var tw := int(td["w"]); var th := int(td["h"])
		var is_cur := (not is_tent_w) and int(_working_bp["footprint_w"]) == tw and int(_working_bp["footprint_h"]) == th
		_add_btn(
			Rect2(ix + float(i) * (fp_w + gap), y, fp_w, fp_h),
			"set_footprint", [tw, th],
			"mint" if is_cur else "normal", is_cur, "", "%d×%d" % [tw, th],
			{"kind": "fp_card", "fw": tw, "fh": th}
		)
	var fl_x := ix + iw - fl_w * 2.0 - gap
	var cur_fl := int(_working_bp.get("floors", 1))
	for fl_i in [1, 2]:
		var fl_num := int(fl_i)
		var act_f := (not is_tent_w) and (cur_fl == fl_num)
		_add_btn(
			Rect2(fl_x + float(fl_num - 1) * (fl_w + gap), y, fl_w, fp_h),
			"set_floors", fl_num,
			"mint" if act_f else "normal", act_f, "", "%d层" % fl_num,
			{"kind": "floor_card", "floors": fl_num}
		)

	# Band 2: Focused Single-Room Card (click rooms directly on left 2D Blueprint!)
	var card_y := float(sm["card_y"])
	var cx := ix + 8.0
	var cw := iw - 16.0
	var r_rooms: Dictionary = _working_bp.get("rooms", {}) as Dictionary
	var rd: Dictionary = r_rooms.get(_selected_room, {}) as Dictionary

	# Remove non-main room pill in top-right of room card
	if _selected_room != "main" and r_rooms.has(_selected_room):
		_add_btn(Rect2(cx + cw - 42.0, card_y + (3.0 if sm["tight"] else 6.0), 42.0, 17.0 if sm["tight"] else 18.0), "remove_selected_room", _selected_room, "normal", false, "", "拆除")

	# Width & Depth steppers inside room card
	var st_y := float(sm["st_y"])
	var st_h := float(sm["st_h"])
	var sb_w := float(sm["sb_w"])
	var lbl_w := float(sm["lbl_w"])
	var half_c := floorf((cw - 8.0) * 0.5)
	_add_btn(Rect2(cx + lbl_w, st_y, sb_w, st_h), "resize_room", ["w", -1.0], "normal", false, "", "-")
	_add_btn(Rect2(cx + half_c - sb_w, st_y, sb_w, st_h), "resize_room", ["w", 1.0], "normal", false, "", "+")
	var rx2 := cx + half_c + 8.0
	_add_btn(Rect2(rx2 + lbl_w, st_y, sb_w, st_h), "resize_room", ["d", -1.0], "normal", false, "", "-")
	_add_btn(Rect2(rx2 + half_c - sb_w, st_y, sb_w, st_h), "resize_room", ["d", 1.0], "normal", false, "", "+")

	# Contextual room toggles row inside card (隔断 / 院门 / 楼梯方向)
	var tg_y := float(sm["tg_y"])
	var tg_h := float(sm["tg_h"])
	var part_on := (rd.get("partition") is Dictionary) and bool((rd["partition"] as Dictionary).get("enabled", false))
	var gdoor_on := bool(rd.get("garden_door", false))
	var st_side := String(_working_bp.get("stair_side", "right"))
	var tw3 := floorf((cw - 8.0) / 3.0)
	var part_sty := "locked" if is_tent_w else ("mint" if part_on else "normal")
	_add_btn(Rect2(cx, tg_y, tw3, tg_h), "toggle_partition", null, part_sty, part_on and not is_tent_w, "", "隔断")
	_add_btn(Rect2(cx + tw3 + 4.0, tg_y, tw3, tg_h), "toggle_garden_door", null, "mint" if gdoor_on else ("normal" if (not is_tent_w and _selected_room in ["left", "right"]) else "locked"), gdoor_on, "", "院门")
	_add_btn(Rect2(cx + (tw3 + 4.0) * 2.0, tg_y, tw3, tg_h), "toggle_stairs", null, "locked" if is_tent_w else "normal", false, "", "梯·右" if st_side == "right" else "梯·左")

	# Band 2b: Exterior Massing Pills (侧翼 / 门廊 / 联排) cleanly below room card
	var tier := Blueprint.get_footprint_tier(int(_working_bp.get("footprint_w", 3)), int(_working_bp.get("footprint_h", 3)))
	var allow_wings: Array = tier.get("allow_wings", ["none"]) as Array
	var can_wing := (not is_tent_w) and allow_wings.size() > 1
	var can_porch := (not is_tent_w) and bool(tier.get("allow_porch", false))
	var ext_d: Dictionary = _working_bp.get("exterior", {}) as Dictionary
	var wing_m := String(ext_d.get("wing_mode", "none"))
	var porch_on := bool(ext_d.get("recessed_porch", false))
	var rowhouse_on := (not is_tent_w) and bool(ext_d.get("rowhouse_join", false))
	var my_row := float(sm["row_y"])
	var mw3 := floorf((iw - 8.0) / 3.0)
	var show_mass_ic := mw3 >= 84.0
	var wing_sty := "locked" if not can_wing else ("mint" if wing_m != "none" else "normal")
	var porch_sty := "locked" if not can_porch else ("mint" if porch_on else "normal")
	var row_sty := "locked" if is_tent_w else ("mint" if rowhouse_on else "normal")
	var row_lbl := ("联排·共墙" if rowhouse_on else "独立·挑檐") if show_mass_ic else ("联排" if rowhouse_on else "独立")
	_add_btn(Rect2(ix, my_row, mw3, tg_h), "cycle_wing", null, wing_sty, can_wing and wing_m != "none", "home" if show_mass_ic else "", String(WING_ZH.get(wing_m, "无侧翼")))
	_add_btn(Rect2(ix + mw3 + 4.0, my_row, mw3, tg_h), "toggle_porch", null, porch_sty, can_porch and porch_on, "arch" if show_mass_ic else "", "凹门廊" if porch_on else "无门廊")
	_add_btn(Rect2(ix + (mw3 + 4.0) * 2.0, my_row, mw3, tg_h), "toggle_rowhouse_join", null, row_sty, rowhouse_on, "home" if show_mass_ic else "", row_lbl)


func _ext_sf_h() -> float:
	return 19.0 if size.y <= 310.0 else (24.0 if _is_compact else 27.0)


func _ext_sw_h() -> float:
	return 16.0 if size.y <= 310.0 else (20.0 if _is_compact else 22.0)


func _ext_row_gap() -> float:
	return 3.0 if size.y <= 310.0 else (6.0 if _is_compact else 8.0)


func _ext_lbl_w() -> float:
	## Shared label column width for the 屋瓦 / 镶边 / 外墙 rows (buttons and labels must agree).
	return 34.0


func _layout_street_exterior_tab(br: Rect2) -> void:
	var ix := br.position.x + 8.0
	var iw := br.size.x - 16.0
	var y := br.position.y + 6.0
	var gap := 3.0
	var sf_h := 22.0 if _is_compact else 27.0
	var sw_h := 19.0 if _is_compact else 22.0
	var rg := 5.0 if _is_compact else 8.0
	var lbl_w := _ext_lbl_w()

	# Row 1: 6 Dual-Tone Style Mood Cards
	var sf_w := floorf((iw - gap * 5.0) / 6.0)
	for i in range(Blueprint.STYLE_FAMILIES.size()):
		var fam := Blueprint.STYLE_FAMILIES[i]
		var fid := String(fam["id"])
		var act := (String(_street_cfg.get("theme", "")) == String((fam["themes"] as Array)[0]) and String(_street_cfg.get("roof_color", "")) == String((fam["roof_colors"] as Array)[0]))
		_add_btn(
			Rect2(ix + float(i) * (sf_w + gap), y, sf_w, sf_h),
			"street_mood", fid,
			"mint" if act else "normal", act, "", String(fam["label"]).left(2),
			{"kind": "style_swatch", "fid": fid}
		)

	# Row 2: Direct 6-Color Roof Tile Swatches
	var ry2 := y + sf_h + rg
	var cur_rc := String(_street_cfg.get("roof_color", "terracotta"))
	var r_sw_w := floorf((iw - lbl_w - 5.0 * 3.0) / 6.0)
	for ri in range(ROOF_ORDER.size()):
		var rcid := ROOF_ORDER[ri]
		_add_btn(
			Rect2(ix + lbl_w + float(ri) * (r_sw_w + 3.0), ry2, r_sw_w, sw_h),
			"street_roof_color", rcid,
			"normal", rcid == cur_rc, "", "",
			{"kind": "roof_swatch", "col": ROOF_SWATCH_COLORS[rcid]}
		)

	# Row 3: Direct 10 Dual-Tone Wall Theme Swatches
	var ry3 := ry2 + sw_h + rg
	var cur_th := String(_street_cfg.get("theme", "timber_cream"))
	var n_th := Blueprint.EXTERIOR_THEME_OPTIONS.size()
	var t_sw_w := floorf((iw - lbl_w - float(n_th - 1) * 2.0) / float(n_th))
	for ti in range(n_th):
		var th_id := String(Blueprint.EXTERIOR_THEME_OPTIONS[ti])
		var swd: Dictionary = EXT_THEME_SWATCH.get(th_id, {"wall": Color("#F4EBD7"), "trim": Color("#6E503B")})
		_add_btn(
			Rect2(ix + lbl_w + float(ti) * (t_sw_w + 2.0), ry3, t_sw_w, sw_h),
			"street_theme", th_id,
			"normal", th_id == cur_th, "", "",
			{"kind": "wall_swatch", "wall": swd["wall"], "trim": swd["trim"]}
		)

	# Rows 4..5: 2x2 Clean Architectural Detail Pills (联排 / 屋顶 / 屋顶饰 / 雨棚)
	var ry4 := ry3 + sw_h + (7.0 if _is_compact else 11.0)
	var pr_h := 20.0 if _is_compact else 24.0
	var pr_gap := 4.0 if _is_compact else 6.0
	var col_w := floorf((iw - 6.0) * 0.5)
	var show_ic := col_w >= 108.0
	var rj_on := bool(_street_cfg.get("rowhouse_join", false))
	var cur_rt := String(_street_cfg.get("roof_type", "gable"))
	var cur_crn := String(_street_cfg.get("crown_style", "none"))
	var cur_awn := String(_street_cfg.get("awning_style", "none"))
	var s_slots := [
		{"act": "street_toggle_join", "p": null, "sty": "mint" if rj_on else "normal", "on": rj_on, "ic": "home", "lbl": "联排·共墙" if rj_on else "独立·挑檐"},
		{"act": "street_cycle_slot", "p": "roof_type", "sty": "normal", "on": false, "ic": "roof", "lbl": String(ROOF_TYPE_ZH.get(cur_rt, "山墙顶"))},
		{"act": "street_cycle_slot", "p": "crown_style", "sty": "normal", "on": false, "ic": "fire", "lbl": _opt_label(Blueprint.CROWN_OPTIONS, cur_crn)},
		{"act": "street_cycle_slot", "p": "awning_style", "sty": "normal", "on": false, "ic": "curtain", "lbl": _opt_label(Blueprint.AWNING_OPTIONS, cur_awn)},
	]
	for si in range(s_slots.size()):
		var sd: Dictionary = s_slots[si]
		var col := si % 2
		var row := si / 2
		var sx := ix + float(col) * (col_w + 6.0)
		var sy := ry4 + float(row) * (pr_h + pr_gap)
		_add_btn(Rect2(sx, sy, col_w, pr_h), String(sd["act"]), sd["p"], String(sd["sty"]), bool(sd["on"]), String(sd["ic"]) if show_ic else "", String(sd["lbl"]))


func _layout_exterior_tab(br: Rect2) -> void:
	var ix := br.position.x + 8.0
	var iw := br.size.x - 16.0
	var ultra_short := size.y <= 310.0
	var y := br.position.y + (4.0 if ultra_short else 7.0)
	var gap := 3.0

	# Row 1: 6 Dual-Tone Style Mood Cards + Sparkle Shuffle Button
	var shuf_w := 44.0 if _is_compact else 52.0
	var sf_w := floorf((iw - shuf_w - gap * 6.0) / 6.0)
	var sf_h := _ext_sf_h()
	var ext_d: Dictionary = _working_bp.get("exterior", {}) as Dictionary
	var cur_sf := String(ext_d.get("style_family", "cottage"))
	for i in range(Blueprint.STYLE_FAMILIES.size()):
		var fam := Blueprint.STYLE_FAMILIES[i]
		var fid := String(fam["id"])
		var act := (fid == cur_sf)
		_add_btn(
			Rect2(ix + float(i) * (sf_w + gap), y, sf_w, sf_h),
			"apply_style_family", fid,
			"mint" if act else "normal", act, "", String(fam["label"]).left(2),
			{"kind": "style_swatch", "fid": fid}
		)
	_add_btn(Rect2(ix + iw - shuf_w, y, shuf_w, sf_h), "shuffle_style", null, "coral", false, "sparkle", "" if _is_compact else "换")

	# Row 2: Direct 6-Color Roof Tile Swatches + Lock Pin
	var ry2 := y + sf_h + (4.0 if ultra_short else (7.0 if _is_compact else 9.0))
	var sw_h := _ext_sw_h()
	var lbl_w := _ext_lbl_w()
	var lock_w := 20.0
	var cur_rc := String(ext_d.get("roof_color", "terracotta"))
	var r_sw_w := floorf((iw - lbl_w - lock_w - 6.0 - 5.0 * 3.0) / 6.0)
	for ri in range(ROOF_ORDER.size()):
		var rcid := ROOF_ORDER[ri]
		_add_btn(
			Rect2(ix + lbl_w + float(ri) * (r_sw_w + 3.0), ry2, r_sw_w, sw_h),
			"set_roof_color", rcid,
			"normal", rcid == cur_rc, "", "",
			{"kind": "roof_swatch", "col": ROOF_SWATCH_COLORS[rcid]}
		)
	var r_locked := bool(_locks.get("roof_color", false))
	_add_btn(Rect2(ix + iw - lock_w, ry2, lock_w, sw_h), "toggle_lock", "roof_color", "gold" if r_locked else "normal", r_locked, "pin", "", {"kind": "lock_pin"})

	# Row 3: Roof Edge Accent (镶边色 = 最外一条檐边 + 屋脊盖) — 主题 default + 6 independent colors
	var ry2b := ry2 + sw_h + _ext_row_gap()
	var cur_rac := String(ext_d.get("roof_alt_color", ""))
	# No lock pin on this row (an explicit 镶边色 is kept by 换/风格 cards), so swatches span the full width.
	var a_sw_w := floorf((iw - lbl_w - 6.0 * 3.0) / 7.0)
	_add_btn(Rect2(ix + lbl_w, ry2b, a_sw_w, sw_h), "set_roof_alt_color", "", "mint" if cur_rac.is_empty() else "normal", cur_rac.is_empty(), "", "主题", {"kind": "ext_default_swatch"})
	for ai in range(ROOF_ORDER.size()):
		var acid := ROOF_ORDER[ai]
		_add_btn(
			Rect2(ix + lbl_w + float(ai + 1) * (a_sw_w + 3.0), ry2b, a_sw_w, sw_h),
			"set_roof_alt_color", acid,
			"normal", acid == cur_rac, "", "",
			{"kind": "roof_swatch", "col": ROOF_SWATCH_COLORS[acid]}
		)

	# Row 4: Direct 10 Dual-Tone Wall Theme Swatches + Lock Pin
	var ry3 := ry2b + sw_h + _ext_row_gap()
	var cur_th := String(ext_d.get("theme", "timber_cream"))
	var n_th := Blueprint.EXTERIOR_THEME_OPTIONS.size()
	var t_sw_w := floorf((iw - lbl_w - lock_w - 6.0 - float(n_th - 1) * 2.0) / float(n_th))
	for ti in range(n_th):
		var th_id := String(Blueprint.EXTERIOR_THEME_OPTIONS[ti])
		var swd: Dictionary = EXT_THEME_SWATCH.get(th_id, {"wall": Color("#F4EBD7"), "trim": Color("#6E503B")})
		_add_btn(
			Rect2(ix + lbl_w + float(ti) * (t_sw_w + 2.0), ry3, t_sw_w, sw_h),
			"set_ext_theme", th_id,
			"normal", th_id == cur_th, "", "",
			{"kind": "wall_swatch", "wall": swd["wall"], "trim": swd["trim"]}
		)
	var th_locked := bool(_locks.get("theme", false))
	_add_btn(Rect2(ix + iw - lock_w, ry3, lock_w, sw_h), "toggle_lock", "theme", "gold" if th_locked else "normal", th_locked, "pin", "", {"kind": "lock_pin"})

	# Rows 5..8: 8 Clean Icon-Led Architectural Detail Pills (2x4 Grid + Mini Lock Pin!)
	var ry4 := ry3 + sw_h + (4.0 if ultra_short else (8.0 if _is_compact else 11.0))
	var pr_h := 17.0 if ultra_short else (20.0 if _is_compact else 23.0)
	var pr_gap := 2.0 if ultra_short else (4.0 if _is_compact else 5.0)
	var detail_slots := [
		{"k": "roof_type", "ic": "roof", "lbl": String(ROOF_TYPE_ZH.get(String(ext_d.get("roof_type", "gable")), "山墙顶"))},
		{"k": "door_style", "ic": "arch", "lbl": _opt_label(Blueprint.DOOR_OPTIONS, String(ext_d.get("door_style", "oak_classic")))},
		{"k": "window_style", "ic": "window", "lbl": _opt_label(Blueprint.WINDOW_OPTIONS, String(ext_d.get("window_style", "shutter_blue")))},
		{"k": "awning_style", "ic": "curtain", "lbl": _opt_label(Blueprint.AWNING_OPTIONS, String(ext_d.get("awning_style", "porch_default")))},
		{"k": "crown_style", "ic": "fire", "lbl": _opt_label(Blueprint.CROWN_OPTIONS, "spire_teal" if (String(ext_d.get("roof_type", "gable")) in ["shed", "flat_parapet", "hip_pavilion"] and String(ext_d.get("crown_style", "")).begins_with("dormer_")) else String(ext_d.get("crown_style", "chimney_brick")))},
		{"k": "lantern_style", "ic": "lamp", "lbl": _opt_label(Blueprint.LANTERN_OPTIONS, String(ext_d.get("lantern_style", "wall_iron")))},
		{"k": "yard_decor", "ic": "flower_bell", "lbl": _opt_label(Blueprint.YARD_DECOR_OPTIONS, String(ext_d.get("yard_decor", "flowerpots")))},
		{"k": "flowerboxes", "ic": "sakura", "lbl": "花箱·开" if bool(ext_d.get("flowerboxes", true)) else "花箱·关"},
	]
	var col_w := floorf((iw - 6.0) * 0.5)
	var pill_w := col_w - lock_w - 2.0
	var show_det_ic := pill_w >= 84.0
	for si in range(detail_slots.size()):
		var sd: Dictionary = detail_slots[si]
		var col := si % 2
		var row := si / 2
		var sx := ix + float(col) * (col_w + 6.0)
		var sy := ry4 + float(row) * (pr_h + pr_gap)
		var k_s := String(sd["k"])
		var locked := bool(_locks.get(k_s, false))
		var det_lbl := String(sd["lbl"])
		if not show_det_ic:
			det_lbl = _compact_ext_pill_label(det_lbl, pill_w - 6.0)
		_add_btn(Rect2(sx, sy, pill_w, pr_h), "cycle_ext_slot", k_s, "normal", false, String(sd["ic"]) if show_det_ic else "", det_lbl)
		_add_btn(Rect2(sx + col_w - lock_w, sy, lock_w, pr_h), "toggle_lock", k_s, "gold" if locked else "normal", locked, "pin", "", {"kind": "lock_pin"})


static func _compact_ext_pill_label(lbl: String, max_px: float) -> String:
	if M.measure_text_px(lbl, 12) <= max_px:
		return lbl
	var s := lbl.replace("百叶", "").replace("玻璃", "").replace("门廊", "").replace("条纹", "").replace("庭院", "")
	if M.measure_text_px(s, 12) <= max_px:
		return s
	return s.left(4)


func _layout_drafts_tab(br: Rect2) -> void:
	var h_dt: Variant = _resolve_bound_home()
	var ren: Variant = h_dt.renovation
	var d_arr: Array = ren.drafts as Array
	var ix := br.position.x + 8.0
	var iw := br.size.x - 16.0
	var y := br.position.y + 8.0
	var rh := 23.0 if _is_compact else 26.0
	var per_page := 4
	var total_pages := maxi(1, int(ceil(float(d_arr.size()) / float(per_page))))
	_draft_page = clampi(_draft_page, 0, total_pages - 1)
	var start_i := _draft_page * per_page
	var end_i := mini(d_arr.size(), start_i + per_page)
	for i in range(start_i, end_i):
		var dd := d_arr[i] as Dictionary
		var did := String(dd.get("id", ""))
		var sel := (did == _selected_draft_id)
		_add_btn(
			Rect2(ix, y + float(i - start_i) * (rh + 4.0), iw, rh),
			"select_draft", did,
			"mint" if sel else "normal", sel, "", "",
			{"kind": "draft_row", "draft": dd}
		)
	if total_pages > 1:
		var py_nav := y + float(per_page) * (rh + 4.0) + 2.0
		_add_btn(Rect2(ix, py_nav, 30.0, 20.0), "draft_page", -1, "normal" if _draft_page > 0 else "locked", false, "chevron_left", "")
		_add_btn(Rect2(ix + iw - 30.0, py_nav, 30.0, 20.0), "draft_page", 1, "normal" if _draft_page < total_pages - 1 else "locked", false, "chevron_right", "")

	var sel_d := _get_selected_draft()
	if sel_d.is_empty():
		return
	var by := br.end.y - 52.0
	var bw3 := floorf((iw - 8.0) / 3.0)
	var did_s := String(sel_d.get("id", ""))
	_add_btn(Rect2(ix, by, bw3, 21.0), "draft_load", did_s, "normal", false, "house_edit", "编辑")
	_add_btn(Rect2(ix + bw3 + 4.0, by, bw3, 21.0), "draft_approve", did_s, "coral", false, "hardhat", "立项")
	_add_btn(Rect2(ix + (bw3 + 4.0) * 2.0, by, bw3, 21.0), "draft_review", [did_s, "request_revision"], "normal", false, "undo", "重做")
	by += 25.0
	_add_btn(Rect2(ix, by, bw3, 21.0), "draft_review", [did_s, "park"], "normal", false, "", "搁置")
	_add_btn(Rect2(ix + bw3 + 4.0, by, bw3, 21.0), "draft_review", [did_s, "reject"], "normal", false, "", "拒绝")
	_add_btn(Rect2(ix + (bw3 + 4.0) * 2.0, by, bw3, 21.0), "draft_delete", did_s, "normal", false, "", "删除")


func _layout_project_tab(br: Rect2) -> void:
	var h_pt: Variant = _resolve_bound_home()
	var ren: Variant = h_pt.renovation
	var ix := br.position.x + 8.0
	var iw := br.size.x - 16.0
	var y := br.position.y + 7.0
	var sub_h := 20.0 if _is_compact else 22.0
	var sw2 := floorf((iw - 4.0) * 0.5)

	# Clean 2-pill subtab switch separating Current Build vs Loan & Storage Assets!
	var esc_n := (ren.temp_escrow_items as Array).size()
	var loan_n := int(h_pt.loan_balance)
	var assets_lbl := "房贷与仓"
	if esc_n > 0:
		assets_lbl = "房贷·收纳%d" % esc_n
	elif loan_n > 0:
		assets_lbl = "房贷·扩仓"
	_add_btn(Rect2(ix, y, sw2, sub_h), "project_subtab", "build", "mint" if _project_subtab == "build" else "normal", _project_subtab == "build", "hardhat", "当前工程")
	_add_btn(Rect2(ix + sw2 + 4.0, y, sw2, sub_h), "project_subtab", "assets", "mint" if _project_subtab == "assets" else "normal", _project_subtab == "assets", "package", assets_lbl)

	var body_top := y + sub_h + (5.0 if _is_compact else 7.0)
	if _project_subtab == "assets":
		_layout_project_assets(br, ix, iw, body_top)
		return

	if ren.is_preparing():
		_sync_loan_toggle_for_active_project()
		var ap: Dictionary = ren.active_project as Dictionary
		# Funds quick deposit row below segmented meter
		var dep_y := body_top + (18.0 if _is_compact else 20.0)
		var rh := 19.0 if _is_compact else 21.0
		var dw3 := floorf((iw - 8.0) / 3.0)
		_add_btn(Rect2(ix, dep_y, dw3, rh), "deposit_g", 2000, "normal", false, "", "+2千G")
		_add_btn(Rect2(ix + dw3 + 4.0, dep_y, dw3, rh), "deposit_g", 10000, "normal", false, "", "+1万G")
		_add_btn(Rect2(ix + (dw3 + 4.0) * 2.0, dep_y, dw3, rh), "deposit_g_all", null, "mint", false, "", "存足专款")

		# Materials area (either 2-step procurement confirmation card OR all 6 3D-thumb material rows)
		var mat_top := dep_y + rh + (5.0 if _is_compact else 6.0)
		if not _pending_procure.is_empty():
			var py_c := mat_top + 36.0
			_add_btn(Rect2(ix + 8.0, py_c, 24.0, 22.0), "procure_qty", -1, "normal", false, "", "-")
			_add_btn(Rect2(ix + 76.0, py_c, 24.0, 22.0), "procure_qty", 1, "normal", false, "", "+")
			var cc_w := 24.0
			var cf_w := maxf(48.0, iw - 106.0 - cc_w - 4.0)
			_add_btn(Rect2(ix + 106.0, py_c, cf_w, 22.0), "procure_confirm", null, "coral", false, "check", "确认代购")
			_add_btn(Rect2(ix + 106.0 + cf_w + 4.0, py_c, cc_w, 22.0), "procure_cancel", null, "normal", false, "close", "")
		else:
			var req_m: Dictionary = ap.get("required_materials", {}) as Dictionary
			var res_m: Dictionary = ap.get("reserve_materials", {}) as Dictionary
			var ordered_mk := _sorted_material_keys(req_m, res_m)
			var row_h := 22.0 if _is_compact else 25.0
			var my := mat_top
			var shown_m := 0
			for mid in ordered_mk:
				if shown_m >= 6:
					break
				var req_q := int(req_m[mid])
				var have_q := int(res_m.get(mid, 0))
				var pend_q := int(ren.call("get_pending_procurement_qty", mid))
				var need := maxi(0, req_q - have_q)
				var max_ord := maxi(0, req_q - have_q - pend_q)
				var btn_w := 44.0
				_add_btn(Rect2(ix + iw - btn_w * 2.0 - 4.0, my + 2.0, btn_w, row_h - 4.0), "supply_mat", [mid, maxi(1, need)], "mint" if need > 0 else "locked", false, "", "自备")
				_add_btn(Rect2(ix + iw - btn_w, my + 2.0, btn_w, row_h - 4.0), "procure_begin", [mid, max_ord], "normal" if max_ord > 0 else "locked", false, "", "代购")
				my += row_h
				shown_m += 1

		# Bottom Pre-Start Action Row (right below settlement preview pill)
		var ay := br.end.y - 28.0
		var can_loan := (int(h_pt.loan_balance) == 0)
		var lw := 76.0
		var cw := 48.0
		var sw := iw - lw - cw - 8.0
		var loan_lbl := ("已选补贷" if _use_loan else "无息补贷") if can_loan else "已有贷"
		_add_btn(Rect2(ix, ay, lw, 23.0), "toggle_loan", null, "mint" if (_use_loan and can_loan) else ("normal" if can_loan else "locked"), _use_loan and can_loan, "", loan_lbl)
		_add_btn(Rect2(ix + lw + 4.0, ay, cw, 23.0), "cancel_project", null, "normal", false, "", "撤案")
		var start_lbl := "再次确认开工" if not _reconfirm_hash.is_empty() else "确认开工"
		_add_btn(Rect2(ix + lw + cw + 8.0, ay, sw, 23.0), "start_construction", null, "coral", false, "hardhat", start_lbl)

	elif ren.is_under_construction():
		if _cached_deliver_pre.is_empty():
			_refresh_deliver_pre_cache()
		if String(_cached_deliver_pre.get("reason", "")) == "delivery_site_blocked":
			_add_btn(Rect2(ix, body_top + 78.0, iw, 26.0), "retry_delivery", null, "coral", false, "hardhat", "障碍已清 · 重验交付")
	else:
		# Idle state quick action to go design
		_add_btn(Rect2(ix + floorf((iw - 128.0) * 0.5), br.end.y - 38.0, 128.0, 24.0), "goto_structure", null, "mint", false, "arch", "规划新改建")


func _layout_project_assets(br: Rect2, ix: float, iw: float, top_y: float) -> void:
	var h_pa: Variant = _resolve_bound_home()
	var ren: Variant = h_pa.renovation
	var has_loan := (int(h_pa.loan_balance) > 0)
	# Card 1: No-Interest Loan Repayment
	var ultra_short := size.y <= 310.0
	var c_gap := 4.0 if ultra_short else 8.0
	var loan_y := top_y
	var loan_h := 44.0 if ultra_short else (54.0 if _is_compact else 62.0)
	var bw2 := 60.0 if _is_compact else 68.0
	_add_btn(Rect2(ix + iw - bw2 * 2.0 - 12.0, loan_y + floorf((loan_h - 22.0) * 0.5), bw2, 22.0), "pay_loan", 10000, "normal" if has_loan else "locked", false, "", "还1万")
	_add_btn(Rect2(ix + iw - bw2 - 8.0, loan_y + floorf((loan_h - 22.0) * 0.5), bw2, 22.0), "pay_loan_all", null, "mint" if has_loan else "locked", false, "", "结清")

	# Card 2: Independent Personal Storage Expansion
	var st_y := loan_y + loan_h + c_gap
	var st_h := 54.0 if ultra_short else (62.0 if _is_compact else 70.0)
	var next_st := Blueprint.get_next_storage_tier(h_pa.get_storage_capacity())
	var st_lbl := "扩至 %d格 · %s G" % [int(next_st.get("capacity", 0)), IsleWalletScript.format_number(int(next_st.get("cost", 0)))] if not next_st.is_empty() else "已达最大容量"
	_add_btn(Rect2(ix + 8.0, st_y + st_h - (25.0 if ultra_short else 28.0), iw - 16.0, 22.0), "upgrade_storage", null, "mint" if (not next_st.is_empty() and h_pa.stage >= 1) else "locked", false, "package", st_lbl)

	# Card 3: Free Temporary Furniture Escrow
	var esc_y := st_y + st_h + c_gap
	var esc_h := maxf(36.0 if ultra_short else 46.0, br.end.y - c_gap - esc_y)
	var esc_n := (ren.temp_escrow_items as Array).size()
	_add_btn(Rect2(ix + iw - 74.0, esc_y + floorf((esc_h - 22.0) * 0.5), 66.0, 22.0), "withdraw_escrow", null, "coral" if esc_n > 0 else "locked", false, "withdraw", "取回")


func _collect_hit_rects() -> Dictionary:
	var h := {}
	if _move_home_rect.has_area():
		h["move_home"] = _move_home_rect
	h["close"] = _close_rect
	for ti in range(_tab_rects.size()):
		h["tab_%d" % ti] = _tab_rects[ti]
	for b in _buttons:
		var act := String(b.get("action", ""))
		if act != "noop" and String(b.get("style", "")) != "locked":
			h[String(b["id"])] = b["rect"] as Rect2
	return h


func _input(event: InputEvent) -> void:
	if not is_open or not visible:
		return
	if _venue_name_edit != null and _venue_name_edit.visible and _venue_name_edit.has_focus():
		if event is InputEventKey:
			var ke_v := event as InputEventKey
			if ke_v.pressed and not ke_v.echo and ke_v.keycode == KEY_ESCAPE:
				_venue_name_edit.release_focus()
				get_viewport().set_input_as_handled()
		return
	if _pending_procure.is_empty():
		return
	if event is InputEventKey:
		var ke := event as InputEventKey
		if ke.pressed and not ke.echo and ke.keycode == KEY_ESCAPE:
			_pending_procure = {}
			_layout_dirty = true
			ValleyPocketUiTheme.play_sfx("cancel", self)
			queue_redraw()
			get_viewport().set_input_as_handled()


func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return

	# Live drag-to-orbit on 3D Diorama Preview (0 geometry rebuilds, frame-coalesced camera update!)
	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _dragging_orbit:
			if (mm.button_mask & MOUSE_BUTTON_MASK_LEFT) == 0:
				_dragging_orbit = false
				return
			var dx := mm.position.x - _drag_last_x
			_drag_last_x = mm.position.x
			if absf(dx) > 0.2:
				_orbit_yaw_deg = wrapf(_orbit_yaw_deg + dx * 0.65, -180.0, 180.0)
				_orbit_cam_dirty = true
			accept_event()
			return
		if _layout_dirty:
			_compute_layout_and_buttons()
		_kstate.update(self, event, _collect_hit_rects())
		if _preview_rect.has_point(mm.position) and _kstate.hover_id.is_empty():
			mouse_default_cursor_shape = Control.CURSOR_DRAG
		return

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed:
			if _dragging_orbit:
				_dragging_orbit = false
				accept_event()
				return
			_kstate.update(self, event, _collect_hit_rects())
			return
		if mb.pressed and (mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN):
			if _tab == "drafts":
				_handle_button("draft_page", -1 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 1)
				queue_redraw()
			accept_event()
			return
		if mb.pressed and mb.button_index == MOUSE_BUTTON_RIGHT:
			close_modal()
			accept_event()
			return
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			var mp := mb.position
			if _venue_name_edit != null and _venue_name_edit.visible and _venue_name_edit.has_focus() and not _venue_name_rect.has_point(mp):
				_venue_name_edit.release_focus()
			if _layout_dirty:
				_compute_layout_and_buttons()
			_kstate.update(self, event, _collect_hit_rects())
			if _move_home_rect.has_area() and _move_home_rect.has_point(mp):
				if not _can_mutate_bound_home():
					var ctl_mv := _active_actor_cid()
					_set_banner("非本屋居民，无法迁移他人住宅" if not ctl_mv.is_empty() else "请先切回操控主角")
					ValleyPocketUiTheme.play_sfx("deny", kernel if kernel != null else self)
					queue_redraw()
					accept_event()
					return
				kernel.begin_home_relocation(_resolve_bound_home_id())
				accept_event()
				return
			if _close_rect.has_point(mp) or not _panel_rect.has_point(mp):
				if not _pending_procure.is_empty() and not _close_rect.has_point(mp):
					_pending_procure = {}
					_layout_dirty = true
					ValleyPocketUiTheme.play_sfx("cancel", self)
					queue_redraw()
				else:
					close_modal()
				accept_event()
				return
			for ti in range(_tab_rects.size()):
				if _tab_rects[ti].has_point(mp):
					var next_t := String(TABS[ti]["id"])
					if next_t != _tab:
						_tab = next_t
					_pending_procure = {}
					_set_banner("")
					var h_tab: Variant = _resolve_bound_home()
					if _tab == "drafts" and h_tab != null and _get_selected_draft().is_empty() and not (h_tab.renovation.drafts as Array).is_empty():
						_selected_draft_id = String(((h_tab.renovation.drafts as Array)[0] as Dictionary).get("id", ""))
					if _tab == "project" and h_tab != null:
						_project_subtab = "build" if h_tab.renovation.has_active_project() else "assets"
					_refresh_quote_and_preview(false)
					_compute_layout_and_buttons()
					ValleyPocketUiTheme.play_sfx("tab", self)
					queue_redraw()
					accept_event()
					return
			# Check buttons BEFORE diorama drag so corner orbit/sun buttons always click cleanly!
			for b in _buttons:
				if (b["rect"] as Rect2).has_point(mp):
					if String(b.get("style", "")) != "locked":
						_handle_button(String(b["action"]), b["payload"])
					accept_event()
					return
			if not _pending_procure.is_empty():
				_pending_procure = {}
				_layout_dirty = true
				ValleyPocketUiTheme.play_sfx("cancel", self)
				queue_redraw()
				accept_event()
				return
			if _preview_rect.has_point(mp):
				_dragging_orbit = true
				_drag_last_x = mp.x
				accept_event()
				return


func _active_actor_cid() -> String:
	if kernel == null or not is_instance_valid(kernel):
		return ""
	var ctl_v: Variant = kernel.get("controlled_cid")
	return String(ctl_v).strip_edges().to_lower() if ctl_v != null else ""


func _can_mutate_bound_home() -> bool:
	## R2-P2-2 / R2-P1-1: renovation mutations require an actively controlled resident who is
	## authorized to manage `bound_home_id` (`can_actor_manage_home(controlled_cid, bound_home_id)`).
	if kernel == null or not is_instance_valid(kernel):
		return false
	var ctl := _active_actor_cid()
	if ctl.is_empty():
		return false
	if is_street_mode():
		return true
	var hid_b := _resolve_bound_home_id()
	if kernel.has_method("can_actor_manage_home"):
		return bool(kernel.call("can_actor_manage_home", ctl, hid_b))
	return ctl == "clover"


func _hero_control_ok() -> bool:
	return _can_mutate_bound_home()


const MUTATING_ACTIONS: Array[String] = [
	"save_draft", "apply_cosmetic", "create_project", "revise_project", "draft_approve", "draft_review", "draft_delete",
	"deposit_g", "deposit_g_all", "supply_mat", "procure_confirm", "retry_delivery", "cancel_project",
	"start_construction", "pay_loan", "pay_loan_all", "upgrade_storage", "withdraw_escrow",
	"street_apply", "street_reset", "venue_save",
]


func _handle_button(action: String, payload: Variant) -> void:
	if kernel == null or action == "noop":
		return
	if action in MUTATING_ACTIONS and not _can_mutate_bound_home():
		var ctl_blk := _active_actor_cid()
		_set_banner("非本屋居民，无法改建" if not ctl_blk.is_empty() else "请先切回操控主角")
		return
	var home: Variant = _resolve_bound_home()
	var hid_b := _resolve_bound_home_id()
	var act_cid := _active_actor_cid()
	var pass_cid := "" if act_cid == "clover" else act_cid
	var ren: Variant = null
	if not is_street_mode():
		if home == null or home.renovation == null:
			return
		ren = home.renovation
	_set_banner("")

	match action:
		"orbit":
			_orbit_yaw_deg = wrapf(_orbit_yaw_deg + float(payload), -180.0, 180.0)
			_update_preview_camera()
			ValleyPocketUiTheme.play_sfx("tab", self)
		"toggle_dusk":
			_preview_dusk = not _preview_dusk
			_apply_preview_lighting_and_materials(true)
			_layout_dirty = true
			ValleyPocketUiTheme.play_sfx("tab", self)
		"street_mood":
			var fid_s := String(payload)
			for fam in Blueprint.STYLE_FAMILIES:
				if String(fam["id"]) == fid_s:
					_street_cfg["theme"] = String((fam["themes"] as Array)[0])
					_street_cfg["roof_type"] = String((fam["roof_types"] as Array)[0])
					_street_cfg["roof_color"] = String((fam["roof_colors"] as Array)[0])
					_street_cfg["crown_style"] = String((fam["crowns"] as Array)[0])
					_street_cfg["awning_style"] = String((fam["awnings"] as Array)[0])
					_street_cfg = Blueprint.normalize_street_facade_config(_street_cfg, _street_default_cfg)
					break
			_layout_dirty = true
			_rebuild_preview_geometry(true)
			ValleyPocketUiTheme.play_sfx("press", self)
		"street_roof_color":
			_street_cfg["roof_color"] = String(payload)
			_street_cfg = Blueprint.normalize_street_facade_config(_street_cfg, _street_default_cfg)
			_layout_dirty = true
			_rebuild_preview_geometry(true)
			ValleyPocketUiTheme.play_sfx("press", self)
		"street_theme":
			_street_cfg["theme"] = String(payload)
			_street_cfg = Blueprint.normalize_street_facade_config(_street_cfg, _street_default_cfg)
			_layout_dirty = true
			_rebuild_preview_geometry(true)
			ValleyPocketUiTheme.play_sfx("press", self)
		"street_toggle_join":
			_street_cfg["rowhouse_join"] = not bool(_street_cfg.get("rowhouse_join", false))
			_layout_dirty = true
			_rebuild_preview_geometry(true)
			ValleyPocketUiTheme.play_sfx("press", self)
		"street_cycle_slot":
			var s_sk := String(payload)
			match s_sk:
				"roof_type":
					_street_cfg["roof_type"] = _cycle_str(Blueprint.ROOF_TYPE_OPTIONS, String(_street_cfg.get("roof_type", "gable")))
				"crown_style":
					var nxt_c := _cycle_opt(Blueprint.CROWN_OPTIONS, String(_street_cfg.get("crown_style", "none")))
					if String(_street_cfg.get("roof_type", "gable")) in ["shed", "flat_parapet", "hip_pavilion"]:
						for _ci in range(Blueprint.CROWN_OPTIONS.size()):
							if not nxt_c.begins_with("dormer_"):
								break
							nxt_c = _cycle_opt(Blueprint.CROWN_OPTIONS, nxt_c)
					_street_cfg["crown_style"] = nxt_c
				"awning_style":
					_street_cfg["awning_style"] = _cycle_opt(Blueprint.AWNING_OPTIONS, String(_street_cfg.get("awning_style", "none")))
			_street_cfg = Blueprint.normalize_street_facade_config(_street_cfg, _street_default_cfg)
			_layout_dirty = true
			_rebuild_preview_geometry(true)
			ValleyPocketUiTheme.play_sfx("press", self)
		"street_reset":
			_street_cfg = _street_default_cfg.duplicate(true)
			var res_rst: Dictionary = kernel.call("reset_street_facade_op", _street_pid) as Dictionary
			_set_banner("已恢复默认风貌" if bool(res_rst.get("ok", false)) else _reason_zh(String(res_rst.get("reason", ""))))
			_layout_dirty = true
			_rebuild_preview_geometry(true)
			ValleyPocketUiTheme.play_sfx("tab", self)
		"street_apply":
			var res_app: Dictionary = kernel.call("remodel_street_facade_op", _street_pid, _street_cfg) as Dictionary
			_set_banner("风貌已应用" if bool(res_app.get("ok", false)) else _reason_zh(String(res_app.get("reason", ""))))
			if bool(res_app.get("ok", false)):
				_layout_dirty = true
				_rebuild_preview_geometry(true)
				ValleyPocketUiTheme.play_sfx("confirm", self)
		"project_subtab":
			_project_subtab = String(payload)
			_pending_procure = {}
			_layout_dirty = true
			ValleyPocketUiTheme.play_sfx("tab", self)
		"goto_structure":
			_tab = "structure"
			_refresh_quote_and_preview(false)
			ValleyPocketUiTheme.play_sfx("tab", self)
		"move_yard":
			_move_yard = not _move_yard
			_layout_dirty = true
			queue_redraw()
		"apply_suggested_origin":
			if not (payload is Array) or (payload as Array).size() < 2:
				return
			var arr := payload as Array
			_preferred_origin = Vector2i(int(arr[0]), int(arr[1]))
			_set_banner("已避开障碍")
			_refresh_quote_and_preview(false)
			ValleyPocketUiTheme.play_sfx("confirm", self)
		"reset_bp":
			_working_bp = (home.call("get_effective_blueprint") as Dictionary).duplicate(true)
			_preferred_origin = Vector2i(-999, -999)
			_selected_room = "main"
			_refresh_quote_and_preview(false)
			ValleyPocketUiTheme.play_sfx("tab", self)
		"set_footprint":
			if not (payload is Array) or (payload as Array).size() < 2:
				return
			var p_arr := payload as Array
			_working_bp = Blueprint.apply_interactive_footprint_selection(_working_bp, int(p_arr[0]), int(p_arr[1]))
			_refresh_quote_and_preview(false)
			ValleyPocketUiTheme.play_sfx("press", self)
		"set_floors":
			var fl := int(payload)
			if bool(_working_bp.get("is_tent", false)):
				_working_bp = Blueprint.apply_interactive_footprint_selection(_working_bp, int(_working_bp.get("footprint_w", 3)), int(_working_bp.get("footprint_h", 3)))
			_working_bp["floors"] = fl
			var rms: Dictionary = (_working_bp["rooms"] as Dictionary).duplicate(true)
			if fl >= 2 and not rms.has("upstairs"):
				rms["upstairs"] = {}
			elif fl < 2:
				rms.erase("upstairs"); rms.erase("upstairs_left"); rms.erase("upstairs_right")
			_working_bp["rooms"] = rms
			_working_bp["connections"] = Blueprint.build_default_connections(rms.keys())
			_working_bp = Blueprint.normalize_blueprint(_working_bp)
			_refresh_quote_and_preview(true)
			ValleyPocketUiTheme.play_sfx("press", self)
		"room_pill":
			var rid := String(payload)
			if bool(_working_bp.get("is_tent", false)):
				_working_bp = Blueprint.apply_interactive_footprint_selection(_working_bp, int(_working_bp.get("footprint_w", 3)), int(_working_bp.get("footprint_h", 3)))
			var rms: Dictionary = (_working_bp["rooms"] as Dictionary).duplicate(true)
			if not rms.has(rid):
				rms[rid] = {}
				if rid in ["upstairs", "upstairs_left", "upstairs_right"]:
					_working_bp["floors"] = 2
					if not rms.has("upstairs"):
						rms["upstairs"] = {}
				_selected_room = rid
			elif rid == _selected_room and rid != "main" and _tab == "structure":
				rms.erase(rid)
				if rid == "upstairs":
					rms.erase("upstairs_left"); rms.erase("upstairs_right")
					_working_bp["floors"] = 1
				_selected_room = "main"
			else:
				_selected_room = rid
			_working_bp["rooms"] = rms
			_working_bp["connections"] = Blueprint.build_default_connections(rms.keys())
			_working_bp = Blueprint.normalize_blueprint(_working_bp)
			_refresh_quote_and_preview(true)
			ValleyPocketUiTheme.play_sfx("press", self)
		"remove_selected_room":
			var rid_r := String(payload)
			if rid_r != "main":
				var rms_r: Dictionary = (_working_bp["rooms"] as Dictionary).duplicate(true)
				rms_r.erase(rid_r)
				if rid_r == "upstairs":
					rms_r.erase("upstairs_left"); rms_r.erase("upstairs_right")
					_working_bp["floors"] = 1
				_selected_room = "main"
				_working_bp["rooms"] = rms_r
				_working_bp["connections"] = Blueprint.build_default_connections(rms_r.keys())
				_refresh_quote_and_preview(true)
				ValleyPocketUiTheme.play_sfx("cancel", self)
		"resize_room":
			if not (payload is Array) or (payload as Array).size() < 2:
				return
			var pa := payload as Array
			var axis := String(pa[0]); var delta_m := float(pa[1])
			if bool(_working_bp.get("is_tent", false)):
				_working_bp = Blueprint.apply_interactive_footprint_selection(_working_bp, int(_working_bp.get("footprint_w", 3)), int(_working_bp.get("footprint_h", 3)))
			var rms: Dictionary = (_working_bp["rooms"] as Dictionary).duplicate(true)
			if rms.has(_selected_room):
				var rd: Dictionary = (rms[_selected_room] as Dictionary).duplicate(true)
				if axis == "w":
					rd["width_m"] = float(rd.get("width_m", 13.2)) + delta_m
				else:
					rd["depth_m"] = float(rd.get("depth_m", 9.8)) + delta_m
				rd["custom_size"] = true
				if not bool(rd.get("windows_customized", false)):
					rd["windows"] = Blueprint.default_windows_for_room(_selected_room, float(rd.get("width_m", 13.2)), false)
				rms[_selected_room] = rd
				_working_bp["rooms"] = rms
				_working_bp = Blueprint.normalize_blueprint(_working_bp)
				_refresh_quote_and_preview(false)
				ValleyPocketUiTheme.play_sfx("tab", self)
		"toggle_partition":
			if bool(_working_bp.get("is_tent", false)):
				return
			var rms: Dictionary = (_working_bp["rooms"] as Dictionary).duplicate(true)
			if rms.has(_selected_room):
				var rd: Dictionary = (rms[_selected_room] as Dictionary).duplicate(true)
				var p_on := (rd.get("partition") is Dictionary) and bool((rd["partition"] as Dictionary).get("enabled", false))
				rd["partition"] = {} if p_on else {"enabled": true, "x": 0.0, "end_z": -1.0, "return_m": 1.5}
				rms[_selected_room] = rd
				_working_bp["rooms"] = rms
				_refresh_quote_and_preview(false)
				ValleyPocketUiTheme.play_sfx("press", self)
		"toggle_garden_door":
			if not bool(_working_bp.get("is_tent", false)) and _selected_room in ["left", "right"]:
				var rms: Dictionary = (_working_bp["rooms"] as Dictionary).duplicate(true)
				if rms.has(_selected_room):
					var rd: Dictionary = (rms[_selected_room] as Dictionary).duplicate(true)
					rd["garden_door"] = not bool(rd.get("garden_door", false))
					rms[_selected_room] = rd
					_working_bp["rooms"] = rms
					_refresh_quote_and_preview(false)
					ValleyPocketUiTheme.play_sfx("press", self)
		"toggle_stairs":
			if bool(_working_bp.get("is_tent", false)):
				return
			_working_bp["stair_side"] = "left" if String(_working_bp.get("stair_side", "right")) == "right" else "right"
			_refresh_quote_and_preview(false)
			ValleyPocketUiTheme.play_sfx("press", self)
		"cycle_wing":
			if bool(_working_bp.get("is_tent", false)):
				return
			var tier_w := Blueprint.get_footprint_tier(int(_working_bp.get("footprint_w", 3)), int(_working_bp.get("footprint_h", 3)))
			var allow_w: Array = tier_w.get("allow_wings", ["none"]) as Array
			if allow_w.size() <= 1:
				return
			var ext := (_working_bp["exterior"] as Dictionary).duplicate(true)
			ext["wing_mode"] = _cycle_str(allow_w, String(ext.get("wing_mode", "none")))
			_working_bp["exterior"] = ext
			_refresh_quote_and_preview(false)
			ValleyPocketUiTheme.play_sfx("press", self)
		"toggle_porch":
			if bool(_working_bp.get("is_tent", false)):
				return
			var tier_p := Blueprint.get_footprint_tier(int(_working_bp.get("footprint_w", 3)), int(_working_bp.get("footprint_h", 3)))
			if not bool(tier_p.get("allow_porch", false)):
				return
			var ext := (_working_bp["exterior"] as Dictionary).duplicate(true)
			ext["recessed_porch"] = not bool(ext.get("recessed_porch", false))
			_working_bp["exterior"] = ext
			_refresh_quote_and_preview(false)
			ValleyPocketUiTheme.play_sfx("press", self)
		"toggle_rowhouse_join":
			if bool(_working_bp.get("is_tent", false)):
				return
			var ext_r := (_working_bp["exterior"] as Dictionary).duplicate(true)
			ext_r["rowhouse_join"] = not bool(ext_r.get("rowhouse_join", false))
			_working_bp["exterior"] = ext_r
			_refresh_quote_and_preview(true)
			ValleyPocketUiTheme.play_sfx("press", self)
		"apply_style_family":
			var fid := String(payload)
			_working_bp = Blueprint.generate_style_proposal(_working_bp, fid, _style_seed, _locks)
			_refresh_quote_and_preview(true)
			ValleyPocketUiTheme.play_sfx("press", self)
		"shuffle_style":
			_style_seed += 37
			var cur_sf := String((_working_bp["exterior"] as Dictionary).get("style_family", "cottage"))
			_working_bp = Blueprint.generate_style_proposal(_working_bp, cur_sf, _style_seed, _locks)
			_refresh_quote_and_preview(true)
			ValleyPocketUiTheme.play_sfx("confirm", self)
		"set_roof_color":
			var ext := (_working_bp["exterior"] as Dictionary).duplicate(true)
			ext["roof_color"] = String(payload)
			_working_bp["exterior"] = ext
			_refresh_quote_and_preview(true)
			ValleyPocketUiTheme.play_sfx("press", self)
		"set_roof_alt_color":
			# "" = 主题自带镶边色 (default, keeps existing looks); otherwise an independent roof color id.
			var ext_a := (_working_bp["exterior"] as Dictionary).duplicate(true)
			ext_a["roof_alt_color"] = String(payload) if payload is String else ""
			_working_bp["exterior"] = ext_a
			_refresh_quote_and_preview(true)
			ValleyPocketUiTheme.play_sfx("press", self)
		"set_ext_theme":
			var ext := (_working_bp["exterior"] as Dictionary).duplicate(true)
			ext["theme"] = String(payload)
			ext["wall_ramp"] = ""; ext["trim_ramp"] = ""
			_working_bp["exterior"] = ext
			_refresh_quote_and_preview(true)
			ValleyPocketUiTheme.play_sfx("press", self)
		"toggle_lock":
			var lk := String(payload)
			_locks[lk] = not bool(_locks.get(lk, false))
			_layout_dirty = true
			ValleyPocketUiTheme.play_sfx("tab", self)
		"cycle_ext_slot":
			var sk := String(payload)
			var ext := (_working_bp["exterior"] as Dictionary).duplicate(true)
			match sk:
				"roof_type": ext["roof_type"] = _cycle_str(Blueprint.ROOF_TYPE_OPTIONS, String(ext["roof_type"]))
				"roof_color": ext["roof_color"] = _cycle_str(ROOF_ORDER, String(ext["roof_color"]))
				"theme":
					ext["theme"] = _cycle_str(Blueprint.EXTERIOR_THEME_OPTIONS, String(ext["theme"]))
					ext["wall_ramp"] = ""; ext["trim_ramp"] = ""
				"door_style": ext["door_style"] = _cycle_opt(Blueprint.DOOR_OPTIONS, String(ext["door_style"]))
				"window_style": ext["window_style"] = _cycle_opt(Blueprint.WINDOW_OPTIONS, String(ext["window_style"]))
				"awning_style": ext["awning_style"] = _cycle_opt(Blueprint.AWNING_OPTIONS, String(ext["awning_style"]))
				"crown_style":
					var next_crn := _cycle_opt(Blueprint.CROWN_OPTIONS, String(ext["crown_style"]))
					if String(ext.get("roof_type", "gable")) in ["shed", "flat_parapet", "hip_pavilion"]:
						for _ci in range(Blueprint.CROWN_OPTIONS.size()):
							if not next_crn.begins_with("dormer_"):
								break
							next_crn = _cycle_opt(Blueprint.CROWN_OPTIONS, next_crn)
					ext["crown_style"] = next_crn
				"lantern_style": ext["lantern_style"] = _cycle_opt(Blueprint.LANTERN_OPTIONS, String(ext["lantern_style"]))
				"yard_decor": ext["yard_decor"] = _cycle_opt(Blueprint.YARD_DECOR_OPTIONS, String(ext["yard_decor"]))
				"flowerboxes": ext["flowerboxes"] = not bool(ext.get("flowerboxes", true))
			_working_bp["exterior"] = ext
			_refresh_quote_and_preview(false)
			ValleyPocketUiTheme.play_sfx("press", self)
		"save_draft":
			var res: Dictionary = kernel.call("renovation_save_draft_op", "", "玩家改建草案", "", _working_bp, _preferred_origin, hid_b, pass_cid)
			_set_banner("已存草案" if bool(res.get("ok", false)) else _reason_zh(String(res.get("reason", ""))))
			if bool(res.get("ok", false)):
				_selected_draft_id = String((res.get("draft", {}) as Dictionary).get("id", ""))
				_layout_dirty = true
				ValleyPocketUiTheme.play_sfx("confirm", self)
		"apply_cosmetic":
			var res: Dictionary = kernel.call("renovation_apply_cosmetic_op", _working_bp, hid_b, pass_cid)
			_set_banner("外观已焕新" if bool(res.get("ok", false)) else _reason_zh(String(res.get("reason", ""))))
			if bool(res.get("ok", false)):
				ValleyPocketUiTheme.play_sfx("confirm", self)
			_refresh_quote_and_preview(false)
		"create_project":
			var res: Dictionary = kernel.call("renovation_create_project_op", "住宅改建工程", _working_bp, _preferred_origin, _move_yard, hid_b)
			if bool(res.get("ok", false)):
				_use_loan = false
				_reconfirm_hash = ""
				_reconfirm_quote = {}
				_loan_project_id = String((res.get("project", {}) as Dictionary).get("id", ""))
				_tab = "project"
				_project_subtab = "build"
				_set_banner("已立项筹备")
				ValleyPocketUiTheme.play_sfx("confirm", self)
			else:
				_set_banner(_reason_zh(String(res.get("reason", ""))))
			_refresh_quote_and_preview(false)
		"revise_project":
			var res: Dictionary = kernel.call("renovation_revise_project_op", _working_bp, _preferred_origin, _move_yard, hid_b)
			if bool(res.get("ok", false)):
				_reconfirm_hash = ""
				_reconfirm_quote = {}
				_tab = "project"
				_project_subtab = "build"
				_set_banner("方案已改定")
				ValleyPocketUiTheme.play_sfx("confirm", self)
			else:
				_set_banner(_reason_zh(String(res.get("reason", ""))))
			_refresh_quote_and_preview(false)
		"select_draft":
			_selected_draft_id = String(payload)
			_refresh_quote_and_preview(false)
			ValleyPocketUiTheme.play_sfx("press", self)
		"draft_page":
			var d_arr_p: Array = ren.drafts as Array
			var pages_p := maxi(1, int(ceil(float(d_arr_p.size()) / 4.0)))
			_draft_page = clampi(_draft_page + int(payload), 0, pages_p - 1)
			if _draft_page * 4 < d_arr_p.size():
				_selected_draft_id = String((d_arr_p[_draft_page * 4] as Dictionary).get("id", ""))
			_refresh_quote_and_preview(false)
			ValleyPocketUiTheme.play_sfx("tab", self)
		"draft_load":
			var did := String(payload)
			for d in (ren.drafts as Array):
				if String((d as Dictionary).get("id", "")) == did:
					_working_bp = Blueprint.normalize_blueprint((d as Dictionary).get("blueprint", {}) as Dictionary)
					var po_a: Array = (d as Dictionary).get("preferred_origin", []) as Array if (d as Dictionary).get("preferred_origin") is Array else []
					_preferred_origin = Vector2i(int(po_a[0]), int(po_a[1])) if po_a.size() >= 2 else Vector2i(-999, -999)
					_tab = "structure"
					_refresh_quote_and_preview(false)
					ValleyPocketUiTheme.play_sfx("tab", self)
					break
		"draft_approve":
			var res: Dictionary = kernel.call("renovation_approve_draft_op", String(payload), _move_yard, hid_b)
			if bool(res.get("ok", false)):
				_use_loan = false
				_reconfirm_hash = ""
				_reconfirm_quote = {}
				_loan_project_id = String((res.get("project", {}) as Dictionary).get("id", ""))
				_tab = "project"
				_project_subtab = "build"
				_set_banner("草案已立项")
				ValleyPocketUiTheme.play_sfx("confirm", self)
			else:
				_set_banner(_reason_zh(String(res.get("reason", ""))))
			_refresh_quote_and_preview(false)
		"draft_review":
			if not (payload is Array) or (payload as Array).size() < 2:
				return
			var pa := payload as Array
			var dec := String(pa[1])
			var rev_comment := ""
			if dec == "request_revision" and not _locks.is_empty():
				var locked_keys: Array[String] = []
				for lk in _locks.keys():
					if bool(_locks[lk]):
						locked_keys.append(String(lk))
				locked_keys.sort()
				if not locked_keys.is_empty():
					rev_comment = ("保留:" + ",".join(locked_keys)).left(120)
			var res: Dictionary = kernel.call("renovation_review_draft_op", String(pa[0]), dec, rev_comment, hid_b)
			_set_banner("已更新状态" if bool(res.get("ok", false)) else _reason_zh(String(res.get("reason", ""))))
			_layout_dirty = true
			ValleyPocketUiTheme.play_sfx("press", self)
		"draft_delete":
			var res: Dictionary = kernel.call("renovation_delete_draft_op", String(payload), hid_b)
			if bool(res.get("ok", false)):
				_selected_draft_id = ""
				_set_banner("已删除草案")
				ValleyPocketUiTheme.play_sfx("cancel", self)
				_refresh_quote_and_preview(false)
		"deposit_g":
			var res: Dictionary = kernel.call("renovation_deposit_funds_op", int(payload), hid_b, pass_cid)
			_set_banner("已存专款" if bool(res.get("ok", false)) else _reason_zh(String(res.get("reason", ""))))
			if bool(res.get("ok", false)):
				_layout_dirty = true
				ValleyPocketUiTheme.play_sfx("confirm", self)
		"deposit_g_all":
			if ren.is_preparing():
				var rem_b := maxi(0, int(ren.active_project["fee_bells"]) - int(ren.active_project["reserve_bells"]))
				if rem_b > 0:
					var res: Dictionary = kernel.call("renovation_deposit_funds_op", rem_b, hid_b, pass_cid)
					_set_banner("专款已存足" if bool(res.get("ok", false)) else _reason_zh(String(res.get("reason", ""))))
					if bool(res.get("ok", false)):
						_layout_dirty = true
						ValleyPocketUiTheme.play_sfx("confirm", self)
		"supply_mat":
			if not (payload is Array) or (payload as Array).size() < 2:
				return
			var pa := payload as Array
			var res: Dictionary = kernel.call("renovation_deposit_materials_op", String(pa[0]), int(pa[1]), hid_b, pass_cid)
			_set_banner("已自备 %d 份" % int(res.get("deposited", 0)) if bool(res.get("ok", false)) else _reason_zh(String(res.get("reason", ""))))
			if bool(res.get("ok", false)):
				_layout_dirty = true
				ValleyPocketUiTheme.play_sfx("confirm", self)
		"procure_begin":
			if not (payload is Array) or (payload as Array).size() < 2:
				return
			var pa := payload as Array
			var mid_p := String(pa[0])
			var max_q := int(pa[1])
			if max_q > 0 and Blueprint.MATERIAL_UNIT_PRICE_G.has(mid_p):
				_pending_procure = {
					"item_id": mid_p,
					"qty": mini(4, max_q),
					"max_qty": max_q,
					"unit_price": int(Blueprint.MATERIAL_UNIT_PRICE_G[mid_p]),
				}
				_layout_dirty = true
				ValleyPocketUiTheme.play_sfx("press", self)
		"procure_qty":
			if not _pending_procure.is_empty():
				_pending_procure["qty"] = clampi(int(_pending_procure["qty"]) + int(payload), 1, int(_pending_procure["max_qty"]))
				ValleyPocketUiTheme.play_sfx("tab", self)
		"procure_cancel":
			_pending_procure = {}
			_layout_dirty = true
			ValleyPocketUiTheme.play_sfx("cancel", self)
		"procure_confirm":
			if not _pending_procure.is_empty():
				var mid_c := String(_pending_procure["item_id"])
				var qty_c := int(_pending_procure["qty"])
				var res: Dictionary = kernel.call("renovation_commission_procurement_op", mid_c, qty_c, hid_b, pass_cid)
				_pending_procure = {}
				_layout_dirty = true
				_set_banner("已代购 %s×%d · %sG" % [String(MAT_SHORT_ZH.get(mid_c, mid_c)), qty_c, IsleWalletScript.format_number(int(res.get("cost", 0)))] if bool(res.get("ok", false)) else _reason_zh(String(res.get("reason", ""))))
				if bool(res.get("ok", false)):
					ValleyPocketUiTheme.play_sfx("confirm", self)
		"retry_delivery":
			var rd_res: Dictionary = kernel.call("check_and_deliver_house_renovation", hid_b)
			if bool(rd_res.get("delivered", false)):
				_set_banner("改建已完工交付")
				ValleyPocketUiTheme.play_sfx("confirm", self)
			elif String(rd_res.get("reason", "")) == "delivery_site_blocked":
				_set_banner("占地仍有障碍")
			else:
				_set_banner(_reason_zh(String(rd_res.get("reason", ""))))
			_refresh_quote_and_preview(false)
		"toggle_loan":
			_sync_loan_toggle_for_active_project()
			if int(home.loan_balance) == 0:
				_use_loan = not _use_loan
				_layout_dirty = true
				ValleyPocketUiTheme.play_sfx("press", self)
		"cancel_project":
			var res: Dictionary = kernel.call("renovation_cancel_project_op", hid_b)
			if bool(res.get("ok", false)):
				_use_loan = false
				_loan_project_id = ""
				_reconfirm_hash = ""
				_reconfirm_quote = {}
				ValleyPocketUiTheme.play_sfx("cancel", self)
			_set_banner("已撤案 · 退 %sG" % IsleWalletScript.format_number(int(res.get("refunded_total_bells", 0))) if bool(res.get("ok", false)) else _reason_zh(String(res.get("reason", ""))))
			_refresh_quote_and_preview(false)
		"start_construction":
			_sync_loan_toggle_for_active_project()
			var use_hash := _reconfirm_hash if not _reconfirm_hash.is_empty() else String(ren.active_project.get("quote_hash", ""))
			var res: Dictionary = kernel.call("renovation_start_construction_op", use_hash, _use_loan, hid_b, pass_cid)
			if bool(res.get("ok", false)):
				_use_loan = false
				_loan_project_id = ""
				_reconfirm_hash = ""
				_reconfirm_quote = {}
				_set_banner("已开工")
				ValleyPocketUiTheme.play_sfx("confirm", self)
			elif String(res.get("reason", "")) == "reconfirmation_required":
				var lq: Dictionary = res.get("latest_quote", {}) as Dictionary
				_reconfirm_hash = String(lq.get("quote_hash", ""))
				_reconfirm_quote = lq.duplicate(true)
				_set_banner("报价更新 · 请再次确认")
			else:
				_set_banner(_reason_zh(String(res.get("reason", ""))))
			_refresh_quote_and_preview(false)
		"pay_loan":
			var res_p := _execute_pay_loan(int(payload), "pay_loan_renovation")
			_set_banner("已还 %sG" % IsleWalletScript.format_number(int(res_p.get("paid", 0))) if bool(res_p.get("ok", false)) else _reason_zh(String(res_p.get("reason", ""))))
			if bool(res_p.get("ok", false)):
				_layout_dirty = true
				ValleyPocketUiTheme.play_sfx("confirm", self)
		"pay_loan_all":
			var bal := int(home.loan_balance)
			if bal > 0:
				var res_a := _execute_pay_loan(bal, "pay_loan_all_renovation")
				_set_banner("房贷已结清" if bool(res_a.get("ok", false)) else _reason_zh(String(res_a.get("reason", ""))))
				if bool(res_a.get("ok", false)):
					_layout_dirty = true
					ValleyPocketUiTheme.play_sfx("confirm", self)
		"upgrade_storage":
			var res_s: Dictionary = kernel.call("renovation_upgrade_storage_op", hid_b, pass_cid)
			_set_banner("扩至 %d 格" % home.get_storage_capacity() if bool(res_s.get("ok", false)) else _reason_zh(String(res_s.get("reason", ""))))
			if bool(res_s.get("ok", false)):
				_layout_dirty = true
				var ur_s: Variant = kernel.get("ui_root")
				if ur_s != null and ur_s.has_method("refresh_all_views"):
					ur_s.call("refresh_all_views")
				ValleyPocketUiTheme.play_sfx("confirm", self)
		"withdraw_escrow":
			var res_e: Dictionary = kernel.call("renovation_withdraw_escrow_op", 0, true, hid_b, pass_cid)
			_set_banner("已取回 1 件" if bool(res_e.get("ok", false)) else _reason_zh(String(res_e.get("reason", ""))))
			if bool(res_e.get("ok", false)):
				_layout_dirty = true
				ValleyPocketUiTheme.play_sfx("confirm", self)
		"venue_clear_name":
			if not _can_mutate_bound_home():
				return
			_venue_name_draft = ""
			if _venue_name_edit != null:
				_syncing_venue_name_edit = true
				_venue_name_edit.text = ""
				_syncing_venue_name_edit = false
			_layout_dirty = true
			ValleyPocketUiTheme.play_sfx("tab", self)
		"venue_set_mount":
			if not _can_mutate_bound_home():
				return
			var nm_m := String(payload).strip_edges()
			if nm_m in ["none", "wall", "side", "stand"]:
				_venue_sign_mount = nm_m
				_layout_dirty = true
				_rebuild_preview_geometry(true)
				ValleyPocketUiTheme.play_sfx("press", self)
		"venue_cycle_design":
			if not _can_mutate_bound_home():
				return
			var d_ids := _list_venue_design_ids()
			var cur_idx := d_ids.find(_venue_sign_design_id)
			if cur_idx < 0:
				cur_idx = 0
			_venue_sign_design_id = d_ids[posmod(cur_idx + int(payload), d_ids.size())]
			_layout_dirty = true
			_rebuild_preview_geometry(true)
			ValleyPocketUiTheme.play_sfx("press", self)
		"venue_cycle_manager":
			if not _can_mutate_bound_home():
				return
			var m_ids := _list_venue_manager_ids()
			var cur_mi := m_ids.find(_venue_manager_cid)
			if cur_mi < 0:
				cur_mi = 0
			_venue_manager_cid = m_ids[posmod(cur_mi + 1, m_ids.size())]
			_layout_dirty = true
			_rebuild_preview_geometry(true)
			ValleyPocketUiTheme.play_sfx("press", self)
		"venue_reset":
			if not _can_mutate_bound_home():
				return
			_venue_name_draft = ""
			_venue_sign_mount = "none"
			_venue_sign_design_id = ""
			_venue_manager_cid = ""
			if _venue_name_edit != null:
				_syncing_venue_name_edit = true
				_venue_name_edit.text = ""
				_syncing_venue_name_edit = false
			_layout_dirty = true
			_rebuild_preview_geometry(true)
			ValleyPocketUiTheme.play_sfx("tab", self)
		"venue_save":
			if kernel.get("homes") == null or kernel.get("session") == null:
				return
			var actor_tag_v := act_cid if not act_cid.is_empty() else "player"
			var clean_nm_v := _venue_name_draft.strip_edges().left(16)
			var venue_cfg_v := {
				"sign_mount": _venue_sign_mount,
				"sign_design_id": _venue_sign_design_id,
				"manager_cid": _venue_manager_cid,
			}
			var commit_fn := func() -> Dictionary:
				var r_nm: Dictionary = kernel.homes.set_home_display_name(hid_b, clean_nm_v)
				if not bool(r_nm.get("ok", false)):
					return r_nm
				var r_vn: Dictionary = kernel.homes.set_home_venue(hid_b, venue_cfg_v)
				if not bool(r_vn.get("ok", false)):
					return r_vn
				return {"ok": true, "home_id": hid_b, "display_name": clean_nm_v, "venue": r_vn.get("venue", {})}
			var res_v: Dictionary = kernel.session.commit_op(
				actor_tag_v,
				"renovation_update_venue",
				commit_fn,
				"",
				{},
				false,
				PackedStringArray(["homes"])
			)
			if bool(res_v.get("ok", false)):
				_load_venue_draft_from_home()
				var wp_v: Variant = kernel.get("world_props")
				if wp_v != null and is_instance_valid(wp_v):
					if kernel.get("tile_map") != null:
						var pl_v: Dictionary = kernel.homes.get_home_placement(hid_b, kernel.tile_map)
						if not pl_v.is_empty() and wp_v.has_method("sync_active_props"):
							wp_v.call("sync_active_props", IsleTileMapScript.cell_to_acre(int(pl_v.get("cx", 0)), int(pl_v.get("cz", 0))), 1, true)
					if wp_v.has_method("sync_venue_and_stall_lamps_now"):
						wp_v.call("sync_venue_and_stall_lamps_now")
				var ur_v: Variant = kernel.get("ui_root")
				if ur_v != null and ur_v.has_method("refresh_all_views"):
					ur_v.call("refresh_all_views")
				_set_banner("已更新挂牌")
				_layout_dirty = true
				_rebuild_preview_geometry(true)
				ValleyPocketUiTheme.play_sfx("confirm", self)
			else:
				_set_banner(_reason_zh(String(res_v.get("reason", ""))))
	queue_redraw()


func _execute_pay_loan(amount: int, op_name: String) -> Dictionary:
	var home: Variant = _resolve_bound_home()
	if kernel == null or home == null:
		return {"ok": false, "reason": "invalid_state"}
	var act_cid := _active_actor_cid()
	var pass_cid := "" if act_cid == "clover" else act_cid
	if kernel.has_method("renovation_pay_loan_op"):
		return kernel.call("renovation_pay_loan_op", amount, _resolve_bound_home_id(), pass_cid) as Dictionary
	if kernel.has_method("_guard_clock_before_economic_op"):
		var cg: Dictionary = kernel.call("_guard_clock_before_economic_op") as Dictionary
		if not bool(cg.get("ok", true)):
			return cg
	var res: Dictionary = kernel.session.commit_op("player", op_name, func() -> Dictionary:
		if home.has_method("pay_loan_any"):
			return home.call("pay_loan_any", amount, kernel.wallet, kernel.nook_miles) as Dictionary
		var pay := mini(amount, int(home.loan_balance))
		if pay <= 0:
			return {"ok": false, "reason": "no_loan"}
		if int(kernel.wallet.pocket_bells) + int(kernel.wallet.abd_bells) < pay:
			return {"ok": false, "reason": "insufficient_bells"}
		var p_part := mini(pay, int(kernel.wallet.pocket_bells))
		var a_part := pay - p_part
		if p_part > 0:
			var r1: Dictionary = home.pay_loan(p_part, kernel.wallet, false, kernel.nook_miles)
			if not bool(r1.get("ok", false)):
				return r1
		if a_part > 0:
			var r2: Dictionary = home.pay_loan(a_part, kernel.wallet, true, kernel.nook_miles)
			if not bool(r2.get("ok", false)):
				return r2
		return {"ok": true, "paid": pay, "remaining": int(home.loan_balance), "paid_off": int(home.loan_balance) == 0}
	)
	if bool(res.get("ok", false)):
		var ur: Variant = kernel.get("ui_root")
		if ur != null and ur.has_method("refresh_all_views"):
			ur.call("refresh_all_views")
	return res


static func _reason_zh(r: String) -> String:
	match r:
		"insufficient_bells", "not_enough_bells", "insufficient_abd", "insufficient_pocket": return "余额不足"
		"insufficient_down_payment": return "首付不足三成"
		"existing_loan_unpaid": return "已有未还房贷"
		"no_loan", "loan_already_paid": return "当前无房贷"
		"materials_incomplete": return "建材未齐"
		"project_already_active", "already_under_construction": return "已有工程"
		"no_active_project", "not_preparing": return "无筹备中工程"
		"insufficient_unprotected_materials": return "无可用未锁材料"
		"storage_and_pocket_full": return "仓库与口袋已满"
		"storage_max_tier", "max_storage": return "仓储已达上限"
		"requires_house": return "需先建正式屋"
		"escrow_empty": return "暂存区为空"
		"site_conflict", "blueprint_invalid": return "方案或占地有冲突"
		"draft_not_found": return "草案不存在"
		"reconfirmation_required": return "报价已变 · 请确认"
		"wallet_and_abd_full": return "钱包与存款已满"
		"delivery_site_blocked": return "占地有障碍"
		"clock_rolled_back": return "时间异常"
		"read_only", "commit_unknown_locked": return "存档只读受限"
		_: return "暂不可用"


func _draw() -> void:
	if not is_open or kernel == null:
		return
	if _orbit_cam_dirty:
		_orbit_cam_dirty = false
		_update_preview_camera()
	if _layout_dirty:
		_compute_layout_and_buttons()
	var f := M.get_body_font()
	if f == null:
		return

	draw_rect(Rect2(Vector2.ZERO, size), M.COL_BACKDROP, true)
	M.draw_chassis(self, _panel_rect, true, M.COL_PANEL)

	var px := _panel_rect.position.x
	var py := _panel_rect.position.y
	var pad := 8.0 if _is_compact else 10.0

	# Hardware Header with Rainbow Emblem, Cooling Louvers, Wallet Pill & Engraved Groove
	var hdr_h := 24.0 if _is_compact else 26.0
	var emb_w := M.draw_rainbow_emblem(self, Vector2(px + pad, roundf(py + pad + (hdr_h - 12.0) * 0.5)), 10.0)
	if is_street_mode():
		var sk_lbl := String(STREET_KIND_ZH.get(String(_street_pd.get("kind", "")), "街坊建筑"))
		var s_ttl := "街坊风貌 · %s" % sk_lbl
		var ttl_x := px + pad + emb_w + 8.0
		var ttl_w := maxf(80.0, _close_rect.position.x - ttl_x - 8.0)
		M.draw_text(self, f, Vector2(ttl_x, M.text_baseline_y(py + pad, hdr_h, 12)), M.fit_text_px(s_ttl, ttl_w, 12), HORIZONTAL_ALIGNMENT_LEFT, ttl_w, 12, M.COL_INK_DEEP, true)
		M.draw_icon_keycap(self, _close_rect, "close", "", "normal", _kstate.is_pressed("close"), _kstate.is_hovered("close"))
		M.draw_engraved_groove(self, px + pad, py + pad + hdr_h + 4.0, _panel_rect.size.x - pad * 2.0)

		M.draw_lcd_screen(self, _preview_rect, false, false)
		if _preview_vp != null and DisplayServer.get_name() != "headless":
			var s_tex := _preview_vp.get_texture()
			if s_tex != null:
				draw_texture_rect(s_tex, _preview_rect.grow(-3.0), false)
		var s_badge := "%s · %s" % [sk_lbl, "联排" if bool(_street_cfg.get("rowhouse_join", false)) else "独立"]
		var s_bw := clampf(M.measure_text_px(s_badge, 12) + 46.0, 74.0, _preview_rect.size.x - 38.0)
		M.draw_badge_pill(self, Rect2(_preview_rect.position.x + 5.0, _preview_rect.position.y + 5.0, s_bw, 19.0), "home", s_badge)

		var s_content_y := py + pad + hdr_h + (11.0 if _is_compact else 14.0)
		var s_content_h := py + _panel_rect.size.y - pad - s_content_y
		var s_right_x := _preview_rect.end.x + (8.0 if _is_compact else 10.0)
		var s_right_w := _panel_rect.end.x - pad - s_right_x
		var s_body_r := Rect2(s_right_x, s_content_y, s_right_w, s_content_h - 24.0 - 6.0)
		M.draw_lcd_screen(self, s_body_r, false, true)
		_draw_street_exterior_info(f, s_body_r)

		for b in _buttons:
			_draw_button_item(f, b)
		if not _status_banner.is_empty():
			var sw_s := clampf(M.measure_text_px(_status_banner, 12) + 46.0, 118.0, _panel_rect.size.x - 160.0)
			var sr_s := Rect2(roundf(_panel_rect.position.x + (_panel_rect.size.x - sw_s) * 0.5), _panel_rect.position.y + 8.0, sw_s, 20.0)
			M.draw_status_pill(self, sr_s, "sparkle", _status_banner, "warn")
		return

	M.draw_text(self, f, Vector2(px + pad + emb_w + 8.0, M.text_baseline_y(py + pad, hdr_h, 12)), "住宅改建", HORIZONTAL_ALIGNMENT_LEFT, 100.0, 12, M.COL_INK_DEEP, true)

	var hdr_cid := _active_actor_cid()
	var w_hdr: Variant = kernel.call("get_resident_wallet", hdr_cid) if (not hdr_cid.is_empty() and kernel.has_method("get_resident_wallet")) else kernel.wallet
	if w_hdr == null:
		w_hdr = kernel.wallet
	var total_g: int = int(w_hdr.pocket_bells) + int(w_hdr.abd_bells)
	var g_str := "%s G" % IsleWalletScript.format_number(total_g)
	var g_w := clampf(M.measure_text_px(g_str, 12) + 46.0, 86.0, 158.0)
	var wallet_r := Rect2(_close_rect.position.x - g_w - 6.0, py + pad + 1.0, g_w, hdr_h - 2.0)
	if not _is_compact:
		M.draw_vent_louvers(self, wallet_r.position.x - 10.0, roundf(py + pad + (hdr_h - 10.0) * 0.5), 5, 10.0)
	M.draw_badge_pill(self, wallet_r, "coin", g_str)
	if _move_home_rect.has_area():
		M.draw_icon_keycap(self, _move_home_rect, "home", "住宅迁移", "normal", _kstate.is_pressed("move_home"), _kstate.is_hovered("move_home"))
	M.draw_icon_keycap(self, _close_rect, "close", "", "normal", _kstate.is_pressed("close"), _kstate.is_hovered("close"))
	M.draw_engraved_groove(self, px + pad, py + pad + hdr_h + 4.0, _panel_rect.size.x - pad * 2.0)

	# Left Column Top: Live 3D Diorama Preview
	M.draw_lcd_screen(self, _preview_rect, false, false)
	if _preview_vp != null and DisplayServer.get_name() != "headless":
		var tex := _preview_vp.get_texture()
		if tex != null:
			draw_texture_rect(tex, _preview_rect.grow(-3.0), false)
	var pbp := _get_preview_blueprint()
	var pv_area := int(roundf(Blueprint.compute_total_indoor_area_m2(pbp)))
	var pv_badge := (("帐篷·%dm²" if _is_compact else "帐篷 · %dm²") % pv_area) if bool(pbp.get("is_tent", false)) else (("%d×%d·%d层·%dm²" if _is_compact else "%d×%d · %d层 · %dm²") % [int(pbp["footprint_w"]), int(pbp["footprint_h"]), int(pbp["floors"]), pv_area])
	var pv_bw := clampf(M.measure_text_px(pv_badge, 12) + (36.0 if _is_compact else 46.0), 74.0, _preview_rect.size.x - 38.0)
	M.draw_badge_pill(self, Rect2(_preview_rect.position.x + 5.0, _preview_rect.position.y + 5.0, pv_bw, 19.0), "home", pv_badge)

	# Left Column Bottom: Interactive 2D Blueprint Map
	M.draw_lcd_screen(self, _floorplan_rect, false, true)
	_draw_floorplan_schematic(f, _floorplan_rect, pbp)

	# Right Column Tabs
	var h_dr: Variant = _resolve_bound_home()
	var ren: Variant = h_dr.renovation
	for ti in range(TABS.size()):
		var td := TABS[ti]
		var tid := String(td["id"])
		var act := (tid == _tab)
		var lbl := String(td["label"])
		if _tab_rects[ti].size.x >= 46.0:
			if tid == "drafts" and not (ren.drafts as Array).is_empty():
				lbl += "%d" % (ren.drafts as Array).size()
			elif tid == "project" and ren.has_active_project():
				lbl += "·"
		var tk := "tab_%d" % ti
		var icon := String(td["icon"]) if _tab_rects[ti].size.x >= 64.0 else ""
		M.draw_icon_keycap(self, _tab_rects[ti], icon, lbl, "mint" if act else "normal", _kstate.is_pressed(tk), _kstate.is_hovered(tk))

	# Right Column Body LCD
	var body_y := _tab_rects[0].end.y + 6.0
	var foot_h := 24.0 if _tab in ["structure", "exterior", "venue"] else 0.0
	var body_h := _panel_rect.end.y - pad - body_y - (foot_h + 6.0 if foot_h > 0.0 else 0.0)
	var body_r := Rect2(_tab_rects[0].position.x, body_y, _panel_rect.end.x - pad - _tab_rects[0].position.x, body_h)
	M.draw_lcd_screen(self, body_r, false, true)

	match _tab:
		"structure": _draw_structure_info(f, body_r)
		"exterior": _draw_exterior_info(f, body_r)
		"venue": _draw_venue_info(f, body_r)
		"drafts": _draw_drafts_info(f, body_r)
		"project": _draw_project_info(f, body_r)

	# Draw all interactive tactile buttons & visual swatch chips
	for b in _buttons:
		_draw_button_item(f, b)
	for b_h in _buttons:
		var k_h := String(b_h.get("kind", ""))
		if k_h in ["style_swatch", "ext_default_swatch"] and (b_h["rect"] as Rect2).size.x < 28.0 and _kstate.is_hovered(String(b_h["id"])):
			M.draw_key_hint(self, b_h["rect"] as Rect2, String(b_h.get("label", "")))
			break

	# Transient feedback toast pill (top-center of modal, never covers bottom CTAs)
	if not _status_banner.is_empty():
		var sw := clampf(M.measure_text_px(_status_banner, 12) + 46.0, 118.0, _panel_rect.size.x - 24.0)
		var sr := Rect2(roundf(_panel_rect.position.x + (_panel_rect.size.x - sw) * 0.5), _panel_rect.position.y + 8.0, sw, 20.0)
		M.draw_status_pill(self, sr, "sparkle", _status_banner, "warn")


func _draw_button_item(f: Font, b: Dictionary) -> void:
	var r := b["rect"] as Rect2
	var bid := String(b["id"])
	var kind := String(b.get("kind", "std"))
	var sty := String(b.get("style", "normal"))
	var act_b := bool(b.get("active", false))
	var prs := _kstate.is_pressed(bid)
	var hov := _kstate.is_hovered(bid)

	match kind:
		"fp_room":
			# Interactive floorplan room tile drawn on top of blueprint corridors!
			var rid := String(b.get("rid", ""))
			var on_r := act_b
			var sel := (rid == _selected_room and _tab == "structure")
			if on_r or sel:
				var tone := "coral" if sel else "mint"
				var rf := M.draw_keycap(self, r, tone, prs, hov)
				var ink := M.COL_HOT_INK if sel else M.COL_ON_INK
				M.draw_text(self, f, Vector2(rf.position.x, M.text_baseline_y(rf.position.y, rf.size.y, 12)), String(ROOM_SHORT_ZH.get(rid, rid)).left(2), HORIZONTAL_ALIGNMENT_CENTER, rf.size.x, 12, ink)
			else:
				var fill_u := Color("#F7F3E7") if hov else Color("#EFEAD9")
				var bd_u := M.COL_LINE if hov else Color("#C4BCA9")
				M._draw_round_box(self, r, fill_u, bd_u, 1, 4)
				var glbl := String(ROOM_SHORT_ZH.get(rid, rid)).left(2)
				M.draw_text(self, f, Vector2(r.position.x, M.text_baseline_y(r.position.y, r.size.y, 12)), glbl, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 12, M.COL_INK if hov else Color("#958D7E"))
		"fp_card":
			# Visual grid-silhouette footprint card (clamped strictly above bottom 14px label band!)
			var rf := M.draw_keycap(self, r, sty, prs, hov)
			var fw := int(b.get("fw", 3)); var fh := int(b.get("fh", 3))
			var label_band := 14.0
			var grid_avail_h := maxf(8.0, rf.size.y - label_band - 3.0)
			var grid_avail_w := maxf(8.0, rf.size.x - 6.0)
			var cell_s := 4.0 if not _is_compact else 3.0
			while cell_s > 2.0 and (float(fh) * (cell_s + 1.0) - 1.0 > grid_avail_h or float(fw) * (cell_s + 1.0) - 1.0 > grid_avail_w):
				cell_s -= 1.0
			var ink_fp := M.COL_ON_INK if act_b else M.COL_INK_DEEP
			if r.size.y < 30.0 or float(fh) * (cell_s + 1.0) - 1.0 > grid_avail_h:
				# Short keys: the silhouette would sit on the label, so the size text carries it alone.
				M.draw_text(self, f, Vector2(rf.position.x, M.text_baseline_y(rf.position.y, rf.size.y, 12)), String(b["label"]), HORIZONTAL_ALIGNMENT_CENTER, rf.size.x, 12, ink_fp)
				return
			var gw := float(fw) * (cell_s + 1.0) - 1.0
			var gh := float(fh) * (cell_s + 1.0) - 1.0
			var gx0 := roundf(rf.position.x + (rf.size.x - gw) * 0.5)
			var gy0 := roundf(rf.position.y + 2.0 + maxf(0.0, (grid_avail_h - gh) * 0.5))
			var cell_col := Color("#2B5C3F") if act_b else Color("#8C8270")
			for dz in range(fh):
				for dx in range(fw):
					draw_rect(Rect2(gx0 + float(dx) * (cell_s + 1.0), gy0 + float(dz) * (cell_s + 1.0), cell_s, cell_s), cell_col, true)
			M.draw_text(self, f, Vector2(rf.position.x, rf.end.y - 2.0), String(b["label"]), HORIZONTAL_ALIGNMENT_CENTER, rf.size.x, 12, M.COL_ON_INK if act_b else M.COL_INK_DEEP)
		"floor_card":
			var rf := M.draw_keycap(self, r, sty, prs, hov)
			var fl_n := int(b.get("floors", 1))
			if rf.size.y < 26.0:
				M.draw_text(self, f, Vector2(rf.position.x, M.text_baseline_y(rf.position.y, rf.size.y, 12)), String(b["label"]), HORIZONTAL_ALIGNMENT_CENTER, rf.size.x, 12, M.COL_ON_INK if act_b else M.COL_INK_DEEP)
				return
			var bar_col := Color("#2B5C3F") if act_b else Color("#8C8270")
			var bx0 := roundf(rf.position.x + (rf.size.x - 14.0) * 0.5)
			draw_rect(Rect2(bx0, rf.position.y + 8.0, 14.0, 3.0), bar_col, true)
			if fl_n >= 2:
				draw_rect(Rect2(bx0 + 2.0, rf.position.y + 3.0, 10.0, 3.0), bar_col, true)
			M.draw_text(self, f, Vector2(rf.position.x, rf.end.y - 2.0), String(b["label"]), HORIZONTAL_ALIGNMENT_CENTER, rf.size.x, 12, M.COL_ON_INK if act_b else M.COL_INK_DEEP)
		"style_swatch":
			var rf := M.draw_keycap(self, r, sty, prs, hov)
			var cols: Array = STYLE_SWATCH.get(String(b.get("fid", "cottage")), [Color("#D16D4A"), Color("#F4EBD7")]) as Array
			if rf.size.x < 26.0:
				var sw_c_w := maxf(8.0, rf.size.x - 4.0)
				var sx_c := roundf(rf.position.x + (rf.size.x - sw_c_w) * 0.5)
				var sy_c := roundf(rf.position.y + (rf.size.y - 10.0) * 0.5)
				draw_rect(Rect2(sx_c, sy_c, floorf(sw_c_w * 0.5), 10.0), cols[0] as Color, true)
				draw_rect(Rect2(sx_c + floorf(sw_c_w * 0.5), sy_c, ceilf(sw_c_w * 0.5), 10.0), cols[1] as Color, true)
			else:
				var sw_w := maxf(8.0, rf.size.x - 8.0)
				var sx := roundf(rf.position.x + 4.0)
				var sy := roundf(rf.position.y + 2.0)
				draw_rect(Rect2(sx, sy, floorf(sw_w * 0.5), 4.0), cols[0] as Color, true)
				draw_rect(Rect2(sx + floorf(sw_w * 0.5), sy, ceilf(sw_w * 0.5), 4.0), cols[1] as Color, true)
				M.draw_text(self, f, Vector2(rf.position.x, rf.end.y - 2.0), M.fit_text_px(String(b["label"]), rf.size.x, 12), HORIZONTAL_ALIGNMENT_CENTER, rf.size.x, 12, M.COL_ON_INK if act_b else M.COL_INK_DEEP)
		"roof_swatch":
			var base_c: Color = b["col"] as Color
			var rf := M.draw_tinted_keycap(self, r, base_c, prs or act_b, hov)
			if act_b:
				var cx := roundf(rf.position.x + rf.size.x * 0.5)
				var cy := roundf(rf.position.y + rf.size.y * 0.5)
				draw_rect(Rect2(cx - 3.0, cy - 3.0, 6.0, 6.0), Color("#FFFBF0"), true)
				draw_rect(Rect2(cx - 2.0, cy - 2.0, 4.0, 4.0), base_c.darkened(0.28), true)
		"ext_default_swatch":
			var rf := M.draw_keycap(self, r, sty, prs or act_b, hov)
			var def_lbl := String(b["label"])
			if M.measure_text_px(def_lbl, 12) > rf.size.x:
				def_lbl = "默"
			M.draw_text(self, f, Vector2(rf.position.x, M.text_baseline_y(rf.position.y, rf.size.y, 12)), def_lbl, HORIZONTAL_ALIGNMENT_CENTER, rf.size.x, 12, M.COL_ON_INK if act_b else M.COL_INK_DEEP)
		"wall_swatch":
			var w_c: Color = b["wall"] as Color
			var t_c: Color = b["trim"] as Color
			var rf := M.draw_tinted_keycap(self, r, w_c, prs or act_b, hov)
			draw_rect(Rect2(rf.position.x + 1.0, rf.end.y - 5.0, rf.size.x - 2.0, 4.0), t_c, true)
			if act_b:
				M._draw_round_box(self, r.grow(1.0), Color(0, 0, 0, 0), M.COL_HOT, 2, 5)
		"lock_pin":
			var rf := M.draw_keycap(self, r, "gold" if act_b else "normal", prs, hov)
			var tex_p := M.get_duotone_icon("pin", 12, not act_b)
			if tex_p != null:
				draw_texture(tex_p, Vector2(roundf(rf.position.x + (rf.size.x - 12.0) * 0.5), roundf(rf.position.y + (rf.size.y - 12.0) * 0.5)), Color.WHITE if act_b else Color(1, 1, 1, 0.42))
		"draft_row":
			var dd := b["draft"] as Dictionary
			var rf := M.draw_keycap(self, r, sty, prs, hov)
			var bp_d: Dictionary = dd.get("blueprint", {}) as Dictionary
			var ext_dd: Dictionary = bp_d.get("exterior", {}) as Dictionary if bp_d.get("exterior") is Dictionary else {}
			var rc_c: Color = ROOF_SWATCH_COLORS.get(String(ext_dd.get("roof_color", "terracotta")), Color("#D16D4A"))
			var th_d: Dictionary = EXT_THEME_SWATCH.get(String(ext_dd.get("theme", "timber_cream")), {"wall": Color("#F4EBD7")})
			# Mini house roof+wall dual dot
			var dx := rf.position.x + 6.0
			var dy := roundf(rf.position.y + (rf.size.y - 10.0) * 0.5)
			draw_rect(Rect2(dx, dy, 10.0, 5.0), rc_c, true)
			draw_rect(Rect2(dx, dy + 5.0, 10.0, 5.0), th_d["wall"] as Color, true)
			draw_rect(Rect2(dx, dy, 10.0, 10.0), M.COL_LINE, false, 1.0)
			# Author chip
			var is_hero := String(dd.get("author", "player")) != "player"
			var a_lbl := "主角" if is_hero else "自拟"
			var a_bg := Color("#D8F1DE") if is_hero else Color("#EFEADF")
			M._draw_round_box(self, Rect2(dx + 14.0, dy - 1.0, 28.0, 12.0), a_bg, M.COL_RULE, 1, 3)
			M.draw_text(self, f, Vector2(dx + 14.0, M.text_baseline_y(dy - 1.0, 12.0, 12)), a_lbl, HORIZONTAL_ALIGNMENT_CENTER, 28.0, 12, M.COL_ACCENT_TEXT if is_hero else M.COL_SCREEN_DIM)
			# Status badge + Price on right
			var st_s := String(DRAFT_STATUS_ZH.get(String(dd.get("status", "draft")), "待审"))
			var q_d: Dictionary = dd.get("quote", {}) as Dictionary if dd.get("quote") is Dictionary else {}
			var fee_s := "%s G" % IsleWalletScript.format_number(int(q_d.get("fee_bells", 0)))
			var right_w_s := M.measure_text_px(fee_s, 12) + 34.0
			var ttl_x := dx + 46.0
			var ttl_w := maxf(32.0, rf.end.x - ttl_x - right_w_s - 6.0)
			M.draw_text(self, f, Vector2(ttl_x, M.text_baseline_y(rf.position.y, rf.size.y, 12)), M.fit_text_px(String(dd.get("title", "草案")), ttl_w, 12), HORIZONTAL_ALIGNMENT_LEFT, ttl_w, 12, M.COL_ON_INK if act_b else M.COL_INK_DEEP)
			M.draw_text(self, f, Vector2(rf.end.x - right_w_s - 4.0, M.text_baseline_y(rf.position.y, rf.size.y, 12)), "%s %s" % [fee_s, st_s], HORIZONTAL_ALIGNMENT_RIGHT, right_w_s, 12, M.COL_ON_INK if act_b else M.COL_SCREEN_DIM)
		_:
			var ic := String(b.get("icon", ""))
			var lbl := String(b.get("label", ""))
			if not ic.is_empty():
				M.draw_icon_keycap(self, r, ic, lbl, sty, prs, hov)
			else:
				var rf := M.draw_keycap(self, r, sty, prs, hov)
				var ink := M.COL_ON_INK if sty == "mint" else (M.COL_HOT_INK if sty == "coral" else (M.COL_SCREEN_DIM if sty == "locked" else M.COL_INK_DEEP))
				M.draw_text(self, f, Vector2(rf.position.x + 2.0, M.text_baseline_y(rf.position.y, rf.size.y, 12)), M.fit_text_px(lbl, rf.size.x - 4.0, 12), HORIZONTAL_ALIGNMENT_CENTER, rf.size.x - 4.0, 12, ink)


func _draw_floorplan_schematic(f: Font, fr: Rect2, bp: Dictionary) -> void:
	var rms: Dictionary = bp.get("rooms", {}) as Dictionary
	var fp_rects := _compute_floorplan_room_rects(fr, bp)

	# Draw blueprint corridor connection strokes between linked rooms!
	var conns: Array = bp.get("connections", []) as Array if bp.get("connections") is Array else []
	for cv in conns:
		if not (cv is Dictionary):
			continue
		var ca := String((cv as Dictionary).get("a", ""))
		var cb := String((cv as Dictionary).get("b", ""))
		if fp_rects.has(ca) and fp_rects.has(cb):
			var pa := (fp_rects[ca] as Rect2).get_center()
			var pb := (fp_rects[cb] as Rect2).get_center()
			draw_line(pa, pb, Color("#7AA884"), 2.0)

	# If not editable (drafts/project tab), draw static room tiles directly here
	if not (_tab in ["structure", "exterior"]):
		for rid in Blueprint.ROOM_SLOTS:
			var r: Rect2 = fp_rects[rid] as Rect2
			var on_r := rms.has(rid)
			var bg := Color("#DFF2E4") if on_r else Color("#EFEAD9")
			var bd := M.COL_METER if on_r else M.COL_RULE
			M._draw_round_box(self, r, bg, bd, 1, 4)
			M.draw_text(self, f, Vector2(r.position.x, M.text_baseline_y(r.position.y, r.size.y, 12)), String(ROOM_SHORT_ZH.get(rid, rid)).left(2), HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 12, M.COL_INK_DEEP if on_r else M.COL_SCREEN_DIM)

	# Bottom Status LED + Terse Badge
	var site_confs: Array = _quote_cache.get("site_conflicts", []) as Array if _quote_cache.get("site_conflicts") is Array else []
	var disp: Array = _quote_cache.get("displaced_furniture", []) as Array if _quote_cache.get("displaced_furniture") is Array else []
	var errs: Array = _quote_cache.get("errors", []) as Array if _quote_cache.get("errors") is Array else []
	var led_c := M.COL_LED
	var led_hi := Color("#D8FFE4")
	var summary := "布局合规"
	var col_s := M.COL_ACCENT_TEXT
	if not site_confs.is_empty():
		led_c = M.COL_DANGER; led_hi = Color("#FFD4CC")
		summary = String((site_confs[0] as Dictionary).get("label", "场地冲突"))
		col_s = M.COL_DANGER
	elif not errs.is_empty():
		led_c = M.COL_DANGER; led_hi = Color("#FFD4CC")
		summary = "超面积上限"
		col_s = M.COL_DANGER
	elif not disp.is_empty():
		led_c = M.COL_GOLD; led_hi = Color("#FFF4C4")
		summary = "暂存 %d 件" % disp.size()
		col_s = Color("#946834")
	M.draw_colored_led(self, Vector2(fr.position.x + 7.0, fr.end.y - 14.0), true, led_c, led_hi)
	var has_shift_btn := _tab in ["structure", "exterior"] and (_quote_cache.get("suggested_origin", []) is Array) and (_quote_cache.get("suggested_origin", []) as Array).size() == 2
	var sum_w := fr.size.x - (72.0 if has_shift_btn else 22.0)
	M.draw_text(self, f, Vector2(fr.position.x + 17.0, fr.end.y - 7.0), M.fit_text_px(summary, sum_w, 12), HORIZONTAL_ALIGNMENT_LEFT, sum_w, 12, col_s)


func _draw_structure_info(f: Font, br: Rect2) -> void:
	var ix := br.position.x + 8.0
	var iw := br.size.x - 16.0
	var sm := _struct_metrics(br)
	var tight := bool(sm["tight"])

	# Band 2: Focused Single-Room Cozy Card
	var card_y := float(sm["card_y"])
	var card_h := float(sm["card_h"])
	M.draw_cozy_card(self, Rect2(ix, card_y, iw, card_h), Color("#F6F1E4"), Color("#D8CEB9"), Color("#E2DAC8"), 4.0)

	var rms: Dictionary = _working_bp.get("rooms", {}) as Dictionary
	var rd: Dictionary = rms.get(_selected_room, {}) as Dictionary
	var rmeta: Dictionary = Blueprint.ROOM_META.get(_selected_room, {"floor": 1}) as Dictionary
	var fl_tag := "地下" if int(rmeta["floor"]) < 0 else ("%d层" % int(rmeta["floor"]))
	var rw_val := float(rd.get("width_m", 10.4 if bool(_working_bp.get("is_tent", false)) else 13.2))
	var rd_val := float(rd.get("depth_m", 8.0 if bool(_working_bp.get("is_tent", false)) else 9.8))
	var rm_area := int(roundf(rw_val * rd_val))
	var r_title := "%s · %s · %dm²" % [String(ROOM_SHORT_ZH.get(_selected_room, "主厅")), fl_tag, rm_area]
	var cx := ix + 8.0
	var cw := iw - 16.0
	var ic_r := M.get_duotone_icon("arch", 12, false)
	if ic_r != null:
		draw_texture(ic_r, Vector2(cx, float(sm["icon_y"])))
	var cap_reserve := 94.0 if _selected_room != "main" else 50.0
	var title_w := cw - 16.0 - cap_reserve
	if M.measure_text_px(r_title, 12) > title_w:
		# The floor is already visible on the blueprint; keep name and area readable instead.
		r_title = "%s · %dm²" % [String(ROOM_SHORT_ZH.get(_selected_room, "主厅")), rm_area]
	M.draw_text(self, f, Vector2(cx + 16.0, float(sm["title_y"])), M.fit_text_px(r_title, title_w, 12), HORIZONTAL_ALIGNMENT_LEFT, title_w, 12, M.COL_INK_DEEP, true)

	# Room count chip (only when not overlapped by Remove button)
	var tier := Blueprint.get_footprint_tier(int(_working_bp["footprint_w"]), int(_working_bp["footprint_h"]))
	var max_rms := 1 + int(tier.get("max_ground_annexes", 0)) + (1 + int(tier.get("max_2f_annexes", 0)) if int(tier.get("max_floors", 1)) >= 2 else 0) + (1 if bool(tier.get("allow_basement", false)) else 0)
	var cap_txt := "%d/%d室" % [rms.size(), max_rms]
	var cap_x := cx + cw - (94.0 if _selected_room != "main" else 48.0)
	M.draw_text(self, f, Vector2(cap_x, float(sm["title_y"])), cap_txt, HORIZONTAL_ALIGNMENT_RIGHT, 44.0, 12, M.COL_SCREEN_DIM)

	# Width & Depth numeric readouts centered between [-] and [+] (1-decimal precision so tier upgrades are crisp!)
	var st_y := float(sm["st_y"])
	var st_h := float(sm["st_h"])
	var sb_w := float(sm["sb_w"])
	var lbl_w := float(sm["lbl_w"])
	var half_c := floorf((cw - 8.0) * 0.5)
	var val_x := lbl_w + sb_w
	var val_w := half_c - lbl_w - sb_w * 2.0
	# Drop the unit before the digits get clipped ("10." looked like a typo).
	var unit := "m" if val_w >= f.get_string_size("10.4m", HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x + 2.0 else ""
	M.draw_text(self, f, Vector2(cx, M.text_baseline_y(st_y, st_h, 12)), "宽", HORIZONTAL_ALIGNMENT_LEFT, lbl_w, 12, M.COL_SCREEN_DIM)
	M.draw_text(self, f, Vector2(cx + val_x, M.text_baseline_y(st_y, st_h, 12)), ("%.1f" % rw_val) + unit, HORIZONTAL_ALIGNMENT_CENTER, val_w, 12, M.COL_INK_DEEP, true)
	var rx2 := cx + half_c + 8.0
	M.draw_text(self, f, Vector2(rx2, M.text_baseline_y(st_y, st_h, 12)), "深", HORIZONTAL_ALIGNMENT_LEFT, lbl_w, 12, M.COL_SCREEN_DIM)
	M.draw_text(self, f, Vector2(rx2 + val_x, M.text_baseline_y(st_y, st_h, 12)), ("%.1f" % rd_val) + unit, HORIZONTAL_ALIGNMENT_CENTER, val_w, 12, M.COL_INK_DEEP, true)

	# Band 3: Visual Cost + 3D Baked Material Thumbnails Strip!
	var qy := float(sm["qy"])
	M.draw_hairline(self, ix, qy - 5.0, iw)
	var fee := int(_quote_cache.get("fee_bells", 0))
	var dur := int(_quote_cache.get("duration_sec", 0))
	var ch := String(_quote_cache.get("change_kind", "none"))
	var ch_zh := "结构" if ch == "structural" else ("外观" if ch == "cosmetic" else "无变")
	var ic_c := M.get_duotone_icon("coin", 12, false)
	if ic_c != null:
		draw_texture(ic_c, Vector2(ix, qy + 1.0))
	var mats: Dictionary = _quote_cache.get("materials", {}) as Dictionary if _quote_cache.get("materials") is Dictionary else {}
	var dur_txt := _format_dur_zh(dur)
	var dur_w := f.get_string_size(dur_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x + 4.0
	var quote_txt := "%s · %s G" % [ch_zh, IsleWalletScript.format_number(fee)]
	if tight:
		# One line in short windows: change · fee · materials ........ duration
		var mat_bits: PackedStringArray = []
		var mk := mats.keys()
		mk.sort()
		for mid in mk:
			mat_bits.append("%s%d" % [String(MAT_SHORT_ZH.get(String(mid), String(mid))), int(mats[mid])])
		if not mat_bits.is_empty():
			quote_txt += " · " + " ".join(mat_bits)
		var qw := iw - 16.0 - dur_w
		M.draw_text(self, f, Vector2(ix + 16.0, qy + 11.0), M.fit_text_px(quote_txt, qw, 12), HORIZONTAL_ALIGNMENT_LEFT, qw, 12, M.COL_INK_DEEP, true)
		M.draw_text(self, f, Vector2(ix + iw - dur_w, qy + 11.0), dur_txt, HORIZONTAL_ALIGNMENT_RIGHT, dur_w, 12, M.COL_ACCENT_TEXT)
		return
	M.draw_text(self, f, Vector2(ix + 16.0, qy + 11.0), quote_txt, HORIZONTAL_ALIGNMENT_LEFT, iw * 0.62, 12, M.COL_INK_DEEP, true)
	M.draw_text(self, f, Vector2(ix + iw * 0.62, qy + 11.0), dur_txt, HORIZONTAL_ALIGNMENT_RIGHT, iw * 0.38, 12, M.COL_ACCENT_TEXT)

	# Material 3D thumbnail chips!
	var chip_y := qy + (20.0 if _is_compact else 24.0)
	if mats.is_empty():
		M.draw_text(self, f, Vector2(ix, chip_y + 12.0), "无需建材", HORIZONTAL_ALIGNMENT_LEFT, iw, 12, M.COL_SCREEN_DIM)
	else:
		var m_keys := mats.keys()
		m_keys.sort()
		var max_chips := mini(m_keys.size(), 6)
		var chip_gap := 4.0
		var chip_w := floorf((iw - float(max_chips - 1) * chip_gap) / float(max_chips))
		var chip_h := 22.0 if _is_compact else 24.0
		for mi in range(max_chips):
			var mid := String(m_keys[mi])
			var qty := int(mats[mid])
			var cr := Rect2(ix + float(mi) * (chip_w + chip_gap), chip_y, chip_w, chip_h)
			M._draw_round_box(self, cr, Color("#F3EFE2"), M.COL_RULE, 1, 4)
			var th := _get_item_thumb(mid)
			var tsz := 16.0 if _is_compact else 18.0
			if th != null:
				draw_texture_rect(th, Rect2(cr.position.x + 2.0, roundf(cr.position.y + (chip_h - tsz) * 0.5), tsz, tsz), false)
				M.draw_text(self, f, Vector2(cr.position.x + tsz + 2.0, M.text_baseline_y(cr.position.y, chip_h, 12)), "%d" % qty, HORIZONTAL_ALIGNMENT_CENTER, cr.size.x - tsz - 4.0, 12, M.COL_INK_DEEP)
			else:
				M.draw_text(self, f, Vector2(cr.position.x + 2.0, M.text_baseline_y(cr.position.y, chip_h, 12)), "%s%d" % [String(MAT_SHORT_ZH.get(mid, mid)).left(1), qty], HORIZONTAL_ALIGNMENT_CENTER, cr.size.x - 4.0, 12, M.COL_INK_DEEP)


func _draw_street_exterior_info(f: Font, br: Rect2) -> void:
	var ix := br.position.x + 8.0
	var iw := br.size.x - 16.0
	var y := br.position.y + 6.0
	var sf_h := 22.0 if _is_compact else 27.0
	var sw_h := 19.0 if _is_compact else 22.0
	var rg := 5.0 if _is_compact else 8.0
	var lbl_w := _ext_lbl_w()
	var ry2 := y + sf_h + rg
	M.draw_text(self, f, Vector2(ix, M.text_baseline_y(ry2, sw_h, 12)), "屋瓦", HORIZONTAL_ALIGNMENT_LEFT, lbl_w - 2.0, 12, M.COL_SCREEN_DIM)
	var ry3 := ry2 + sw_h + rg
	M.draw_text(self, f, Vector2(ix, M.text_baseline_y(ry3, sw_h, 12)), "外墙", HORIZONTAL_ALIGNMENT_LEFT, lbl_w - 2.0, 12, M.COL_SCREEN_DIM)
	var qy := br.end.y - 22.0
	M.draw_hairline(self, ix, qy - 5.0, iw)
	var txt := "联排共墙 · 岛主免费即时生效" if bool(_street_cfg.get("rowhouse_join", false)) else "街坊美化 · 免工期即时生效"
	M.draw_text(self, f, Vector2(ix, qy + 11.0), M.fit_text_px(txt, iw, 12), HORIZONTAL_ALIGNMENT_LEFT, iw, 12, M.COL_ACCENT_TEXT, true)


func _draw_exterior_info(f: Font, br: Rect2) -> void:
	var ix := br.position.x + 8.0
	var iw := br.size.x - 16.0
	var ultra_short := size.y <= 310.0
	var y := br.position.y + (4.0 if ultra_short else 7.0)
	var sf_h := _ext_sf_h()
	var sw_h := _ext_sw_h()
	var lbl_w := _ext_lbl_w()

	var ry2 := y + sf_h + (4.0 if ultra_short else (7.0 if _is_compact else 9.0))
	M.draw_text(self, f, Vector2(ix, M.text_baseline_y(ry2, sw_h, 12)), "屋瓦", HORIZONTAL_ALIGNMENT_LEFT, lbl_w - 2.0, 12, M.COL_SCREEN_DIM)

	var ry2b := ry2 + sw_h + _ext_row_gap()
	M.draw_text(self, f, Vector2(ix, M.text_baseline_y(ry2b, sw_h, 12)), "镶边", HORIZONTAL_ALIGNMENT_LEFT, lbl_w - 2.0, 12, M.COL_SCREEN_DIM)

	var ry3 := ry2b + sw_h + _ext_row_gap()
	M.draw_text(self, f, Vector2(ix, M.text_baseline_y(ry3, sw_h, 12)), "外墙", HORIZONTAL_ALIGNMENT_LEFT, lbl_w - 2.0, 12, M.COL_SCREEN_DIM)

	# Bottom compact quote pill
	var qy := br.end.y - 24.0
	M.draw_hairline(self, ix, qy - 5.0, iw)
	var ch := String(_quote_cache.get("change_kind", "none"))
	var fee := int(_quote_cache.get("fee_bells", 0))
	var txt := "无外观变更"
	var col := M.COL_SCREEN_DIM
	if ch == "cosmetic":
		txt = "纯外观 · %s G · 即时生效" % IsleWalletScript.format_number(fee)
		if M.measure_text_px(txt, 12) > iw:
			txt = "外观 · %s G · 即时" % IsleWalletScript.format_number(fee)
		col = M.COL_ACCENT_TEXT
	elif ch == "structural":
		txt = "含结构变更 · %s G · 需立项" % IsleWalletScript.format_number(fee)
		if M.measure_text_px(txt, 12) > iw:
			txt = "结构 · %s G · 需立项" % IsleWalletScript.format_number(fee)
		col = M.COL_INK_DEEP
	M.draw_text(self, f, Vector2(ix, qy + 12.0), M.fit_text_px(txt, iw, 12), HORIZONTAL_ALIGNMENT_LEFT, iw, 12, col, true)


func _draw_drafts_info(f: Font, br: Rect2) -> void:
	var h_di: Variant = _resolve_bound_home()
	var ren: Variant = h_di.renovation
	var ix := br.position.x + 8.0
	var iw := br.size.x - 16.0
	var d_arr: Array = ren.drafts as Array
	if d_arr.is_empty():
		var ic_d := M.get_duotone_icon("newspaper", 24, true)
		if ic_d != null:
			draw_texture(ic_d, Vector2(roundf(br.position.x + (br.size.x - 24.0) * 0.5), br.position.y + 52.0))
		M.draw_text(self, f, Vector2(ix, br.position.y + 92.0), "暂无草案", HORIZONTAL_ALIGNMENT_CENTER, iw, 12, M.COL_SCREEN_DIM)
		return

	var rh := 23.0 if _is_compact else 26.0
	var total_pages := maxi(1, int(ceil(float(d_arr.size()) / 4.0)))
	if total_pages > 1:
		var py_nav := br.position.y + 8.0 + 4.0 * (rh + 4.0) + 15.0
		M.draw_text(self, f, Vector2(ix, py_nav), "%d / %d 页 · %d 份" % [_draft_page + 1, total_pages, d_arr.size()], HORIZONTAL_ALIGNMENT_CENTER, iw, 12, M.COL_SCREEN_DIM)

	var dd := _get_selected_draft()
	if not dd.is_empty():
		var iy := br.end.y - 84.0
		var pins := get_selected_draft_critique_pins()
		if not pins.is_empty():
			var latest_pin := pins[pins.size() - 1]
			var pin_y := iy - 23.0
			var p_auth := String(latest_pin.get("author", "player"))
			var p_badge := "搭档" if p_auth == "starter_uchi" else ("主角" if p_auth == "clover" else "自拟")
			var p_bg := Color("#FFF4DB") if p_auth == "starter_uchi" else (Color("#DFF2E4") if p_auth == "clover" else Color("#EFEADF"))
			M._draw_round_box(self, Rect2(ix, pin_y, iw, 16.0), p_bg, M.COL_RULE, 1, 4)
			var p_prefix := "%s建议%s·" % [p_badge, ("(%d)" % pins.size()) if pins.size() > 1 else ""]
			var p_line := p_prefix + String(latest_pin.get("note", ""))
			M.draw_text(self, f, Vector2(ix + 5.0, M.text_baseline_y(pin_y, 16.0, 12)), M.fit_text_px(p_line, iw - 10.0, 12), HORIZONTAL_ALIGNMENT_LEFT, iw - 10.0, 12, M.COL_INK_DEEP)
		M.draw_hairline(self, ix, iy - 5.0, iw)
		var note := String(dd.get("note", "")).strip_edges()
		if not note.is_empty():
			M.draw_text(self, f, Vector2(ix, iy + 8.0), M.fit_text_px(note, iw, 12), HORIZONTAL_ALIGNMENT_LEFT, iw, 12, M.COL_INK_DEEP)
		var disp_n := (_quote_cache.get("displaced_furniture", []) as Array).size()
		var ok_q := bool(_quote_cache.get("ok", false))
		var qline := "%s G · %s" % [IsleWalletScript.format_number(int(_quote_cache.get("fee_bells", 0))), "合规" if ok_q else "有冲突"]
		if disp_n > 0:
			qline += " · 暂存%d件" % disp_n
		M.draw_text(self, f, Vector2(ix, iy + (24.0 if not note.is_empty() else 16.0)), M.fit_text_px(qline, iw, 12), HORIZONTAL_ALIGNMENT_LEFT, iw, 12, M.COL_ACCENT_TEXT if ok_q else M.COL_DANGER, true)


static func _sorted_material_keys(req_m: Dictionary, res_m: Dictionary) -> Array[String]:
	var incomplete: Array[String] = []
	var complete: Array[String] = []
	for mk in req_m.keys():
		var mid := String(mk)
		if int(res_m.get(mid, 0)) < int(req_m[mid]):
			incomplete.append(mid)
		else:
			complete.append(mid)
	incomplete.sort()
	complete.sort()
	var out: Array[String] = []
	for a in incomplete:
		out.append(a)
	for b in complete:
		out.append(b)
	return out


func _draw_project_info(f: Font, br: Rect2) -> void:
	var h_pi: Variant = _resolve_bound_home()
	var ren: Variant = h_pi.renovation
	var ix := br.position.x + 8.0
	var iw := br.size.x - 16.0
	var sub_h := 20.0 if _is_compact else 22.0
	var body_top := br.position.y + 7.0 + sub_h + (5.0 if _is_compact else 7.0)

	if _project_subtab == "assets":
		_draw_project_assets_info(f, br, ix, iw, body_top)
		return

	if ren.is_preparing():
		var settle := get_start_settlement_preview()
		var ap: Dictionary = ren.active_project as Dictionary
		var fee := int(settle.get("fee_bells", ap.get("fee_bells", 0)))
		var res_b := int(settle.get("reserve_bells", ap.get("reserve_bells", 0)))
		var min_d := int(settle.get("min_down_payment", ap.get("min_loan_down_payment", 0)))

		# Funds Segmented Meter + Clean Numerics
		var meter_w := floorf(iw * 0.42)
		var frac_f := clampf(float(res_b) / float(maxi(1, fee)), 0.0, 1.0)
		M.draw_segmented_meter(self, Rect2(ix, body_top + 1.0, meter_w, 12.0), frac_f, 10, M.COL_METER)
		var fund_txt := "%s / %s G" % [IsleWalletScript.format_number(res_b), IsleWalletScript.format_number(fee)]
		if M.measure_text_px(fund_txt, 12) > iw - meter_w - 6.0:
			fund_txt = "%s/%s G" % [IsleWalletScript.format_number(res_b), IsleWalletScript.format_number(fee)]
		M.draw_text(self, f, Vector2(ix + meter_w + 6.0, body_top + 12.0), M.fit_text_px(fund_txt, iw - meter_w - 6.0, 12), HORIZONTAL_ALIGNMENT_LEFT, iw - meter_w - 6.0, 12, M.COL_INK_DEEP, true)

		var rh := 19.0 if _is_compact else 21.0
		var mat_top := body_top + (18.0 if _is_compact else 20.0) + rh + (5.0 if _is_compact else 6.0)

		if not _pending_procure.is_empty():
			# Crisp 2-Step Procurement Card with 3D Thumb + Unit Price + Total G!
			var card_h := 66.0 if _is_compact else 74.0
			M.draw_cozy_card(self, Rect2(ix, mat_top, iw, card_h), Color("#F6F1E4"), M.COL_GOLD, Color("#E2DAC8"), 4.0)
			var p_mid := String(_pending_procure["item_id"])
			var p_qty := int(_pending_procure["qty"])
			var p_unit := int(_pending_procure["unit_price"])
			var p_tot := p_qty * p_unit
			var p_th := _get_item_thumb(p_mid)
			var tx0 := ix + 8.0
			if p_th != null:
				draw_texture_rect(p_th, Rect2(tx0, mat_top + 6.0, 24.0, 24.0), false)
				tx0 += 28.0
			M.draw_text(self, f, Vector2(tx0, mat_top + 17.0), "%s · %d G/份" % [String(MAT_SHORT_ZH.get(p_mid, p_mid)), p_unit], HORIZONTAL_ALIGNMENT_LEFT, iw * 0.55, 12, M.COL_INK_DEEP, true)
			M.draw_text(self, f, Vector2(ix + iw - 96.0, mat_top + 17.0), "共 %s G" % IsleWalletScript.format_number(p_tot), HORIZONTAL_ALIGNMENT_RIGHT, 88.0, 12, M.COL_ACCENT_TEXT, true)
			M.draw_text(self, f, Vector2(ix + 34.0, mat_top + 51.0), "×%d" % p_qty, HORIZONTAL_ALIGNMENT_CENTER, 40.0, 12, M.COL_INK_DEEP, true)
		else:
			var req_m: Dictionary = ap.get("required_materials", {}) as Dictionary
			var res_m: Dictionary = ap.get("reserve_materials", {}) as Dictionary
			var ordered_mk := _sorted_material_keys(req_m, res_m)
			var row_h := 22.0 if _is_compact else 25.0
			var my := mat_top
			var shown_m := 0
			for mid in ordered_mk:
				if shown_m >= 6:
					break
				var have_q := int(res_m.get(mid, 0))
				var req_q := int(req_m[mid])
				var pend_q := int(ren.call("get_pending_procurement_qty", mid))
				var done_m := (have_q >= req_q)
				var th := _get_item_thumb(mid)
				var tsz := 16.0 if _is_compact else 20.0
				var lx := ix
				if th != null:
					M.draw_pixel_thumb(self, th, Rect2(lx, roundf(my + (row_h - tsz) * 0.5), tsz, tsz))
					lx += tsz + 5.0
				M.draw_led(self, Vector2(lx, roundf(my + (row_h - 6.0) * 0.5)), done_m)
				lx += 10.0
				var m_txt := "%s %d/%d" % [String(MAT_SHORT_ZH.get(mid, mid)), have_q, req_q]
				if pend_q > 0:
					m_txt += " +%d船" % pend_q
				M.draw_text(self, f, Vector2(lx, M.text_baseline_y(my, row_h, 12)), m_txt, HORIZONTAL_ALIGNMENT_LEFT, iw - (lx - ix) - 94.0, 12, M.COL_ACCENT_TEXT if done_m else M.COL_INK_DEEP)
				M.draw_hairline(self, ix, my + row_h - 1.0, iw - 94.0)
				my += row_h
				shown_m += 1

		# Pre-Start Settlement Summary Pill directly above Start Construction row!
		var pill_y := br.end.y - 54.0
		var pay_n := int(settle.get("pay_now", 0))
		var bor_n := int(settle.get("borrow_amount", 0))
		var ref_n := int(settle.get("refund_excess", 0))
		var use_l := bool(settle.get("use_loan", false))
		var warn_loan := (use_l and bor_n > 0)
		M._draw_round_box(self, Rect2(ix, pill_y, iw, 21.0), M.STATUS_WARN_BG if warn_loan else M.STATUS_OK_BG, M.STATUS_WARN_BORDER if warn_loan else M.STATUS_OK_BORDER, 1, 5)
		var s_line := ""
		var s_col := M.COL_INK_DEEP
		if use_l:
			s_line = "另付 %s G · 无息借 %s G · 最低首付 %s G" % [IsleWalletScript.format_number(pay_n), IsleWalletScript.format_number(bor_n), IsleWalletScript.format_number(min_d)]
			if M.measure_text_px(s_line, 12) > iw - 16.0:
				s_line = "付 %s G · 借 %s G" % [IsleWalletScript.format_number(pay_n), IsleWalletScript.format_number(bor_n)]
			s_col = M.STATUS_WARN_FG if bor_n > 0 else M.STATUS_OK_FG
		else:
			s_line = "另付 %s G · 借款 0 G" % IsleWalletScript.format_number(pay_n)
			s_col = M.STATUS_OK_FG if pay_n == 0 else M.COL_INK_DEEP
		if ref_n > 0:
			s_line += " · 退 %s G" % IsleWalletScript.format_number(ref_n)
		M.draw_text(self, f, Vector2(ix + 8.0, M.text_baseline_y(pill_y, 21.0, 12)), M.fit_text_px(s_line, iw - 16.0, 12), HORIZONTAL_ALIGNMENT_LEFT, iw - 16.0, 12, s_col, true)

	elif ren.is_under_construction():
		var ap2: Dictionary = ren.active_project as Dictionary
		var rem_s := int(ren.call("get_remaining_construction_sec", kernel.clock))
		var tot_s := maxi(1, int(ap2.get("duration_sec", 1)))
		var pct := clampf(1.0 - float(rem_s) / float(tot_s), 0.0, 1.0)
		if _cached_deliver_pre.is_empty():
			_refresh_deliver_pre_cache()
		var blocked_d := (String(_cached_deliver_pre.get("reason", "")) == "delivery_site_blocked")
		M.draw_cozy_card(self, Rect2(ix, body_top, iw, 70.0), Color("#FDF1EA") if blocked_d else Color("#F6F1E4"), M.COL_DANGER if blocked_d else Color("#D8CEB9"), Color("#E2DAC8"), 4.0)
		M.draw_text(self, f, Vector2(ix + 10.0, body_top + 20.0), ("占地受阻 · %s" if blocked_d else "施工中 · %s") % String(ap2.get("title", "住宅改建")), HORIZONTAL_ALIGNMENT_LEFT, iw - 20.0, 12, M.COL_DANGER if blocked_d else M.COL_INK_DEEP, true)
		M.draw_segmented_meter(self, Rect2(ix + 10.0, body_top + 30.0, iw - 20.0, 14.0), pct, 14, M.COL_DANGER if blocked_d else M.COL_METER)
		M.draw_text(self, f, Vector2(ix + 10.0, body_top + 60.0), "移开障碍后点下方交付" if blocked_d else ("剩余 %s · 离线计时" % _format_dur_zh(rem_s)), HORIZONTAL_ALIGNMENT_LEFT, iw - 20.0, 12, M.COL_DANGER if blocked_d else M.COL_ACCENT_TEXT)
	else:
		# Clean Idle Card + Hero-Owned Building Materials 3D Thumbnails
		var ic_h := M.get_duotone_icon("hardhat", 24, true)
		if ic_h != null:
			draw_texture(ic_h, Vector2(roundf(br.position.x + (br.size.x - 24.0) * 0.5), body_top + 24.0))
		M.draw_text(self, f, Vector2(ix, body_top + 64.0), "暂无进行中工程", HORIZONTAL_ALIGNMENT_CENTER, iw, 12, M.COL_SCREEN_DIM)
		var owned_m: Dictionary = ren.owned_building_materials as Dictionary
		if not owned_m.is_empty():
			M.draw_text(self, f, Vector2(ix, body_top + 88.0), "自留建材", HORIZONTAL_ALIGNMENT_LEFT, iw, 12, M.COL_SCREEN_DIM)
			var ok_list := owned_m.keys()
			ok_list.sort()
			var cx_o := ix
			for oi in range(mini(ok_list.size(), 5)):
				var mid_o := String(ok_list[oi])
				var cr_o := Rect2(cx_o, body_top + 96.0, 48.0, 22.0)
				M._draw_round_box(self, cr_o, Color("#F3EFE2"), M.COL_RULE, 1, 4)
				var th_o := _get_item_thumb(mid_o)
				if th_o != null:
					draw_texture_rect(th_o, Rect2(cr_o.position.x + 2.0, cr_o.position.y + 3.0, 16.0, 16.0), false)
				M.draw_text(self, f, Vector2(cr_o.position.x + 20.0, M.text_baseline_y(cr_o.position.y, 22.0, 12)), "%d" % int(owned_m[mid_o]), HORIZONTAL_ALIGNMENT_CENTER, 26.0, 12, M.COL_INK_DEEP)
				cx_o += 52.0


func _draw_project_assets_info(f: Font, br: Rect2, ix: float, iw: float, top_y: float) -> void:
	var h_ai: Variant = _resolve_bound_home()
	var ren: Variant = h_ai.renovation
	var loan_b := int(h_ai.loan_balance)
	var ultra_short := size.y <= 310.0
	var c_gap := 4.0 if ultra_short else 8.0
	# Card 1: Loan Status
	var loan_h := 44.0 if ultra_short else (54.0 if _is_compact else 62.0)
	M.draw_cozy_card(self, Rect2(ix, top_y, iw, loan_h), M.STATUS_WARN_BG if loan_b > 0 else M.STATUS_OK_BG, M.STATUS_WARN_BORDER if loan_b > 0 else M.STATUS_OK_BORDER, Color("#E2DAC8"), 4.0)
	var ic_l := M.get_duotone_icon("coin" if loan_b > 0 else "check", 12, false)
	if ic_l != null:
		draw_texture(ic_l, Vector2(ix + 10.0, top_y + (6.0 if ultra_short else 10.0)))
	M.draw_text(self, f, Vector2(ix + 26.0, top_y + (16.0 if ultra_short else 20.0)), "无息房贷", HORIZONTAL_ALIGNMENT_LEFT, 90.0, 12, M.COL_SCREEN_DIM)
	var loan_lbl := ("%s G" % IsleWalletScript.format_number(loan_b)) if loan_b > 0 else "已清零"
	M.draw_text(self, f, Vector2(ix + 10.0, top_y + loan_h - (8.0 if ultra_short else 12.0)), M.fit_text_px(loan_lbl, iw - 20.0, 12), HORIZONTAL_ALIGNMENT_LEFT, iw - 20.0, 12, M.STATUS_DANGER_FG if loan_b > 0 else M.STATUS_OK_FG, true)

	# Card 2: Independent Personal Storage + Segmented Usage Meter
	var st_y := top_y + loan_h + c_gap
	var st_h := 54.0 if ultra_short else (62.0 if _is_compact else 70.0)
	M.draw_cozy_card(self, Rect2(ix, st_y, iw, st_h), Color("#F6F1E4"), Color("#D8CEB9"), Color("#E2DAC8"), 4.0)
	var used_s := int(h_ai.get_storage_used_count())
	var cap_s := int(h_ai.get_storage_capacity())
	M.draw_text(self, f, Vector2(ix + 10.0, st_y + (15.0 if ultra_short else 18.0)), "个人仓储", HORIZONTAL_ALIGNMENT_LEFT, 80.0, 12, M.COL_INK_DEEP, true)
	M.draw_text(self, f, Vector2(ix + iw - 90.0, st_y + (15.0 if ultra_short else 18.0)), "%d / %d格" % [used_s, cap_s], HORIZONTAL_ALIGNMENT_RIGHT, 80.0, 12, M.COL_ACCENT_TEXT)
	M.draw_segmented_meter(self, Rect2(ix + 10.0, st_y + (19.0 if ultra_short else 24.0), iw - 20.0, 8.0 if ultra_short else 10.0), clampf(float(used_s) / float(maxi(1, cap_s)), 0.0, 1.0), 12, M.COL_METER)

	# Card 3: Free Temp Escrow with 3D Thumbnails of Escrowed Items!
	var esc_y := st_y + st_h + c_gap
	var esc_h := maxf(36.0 if ultra_short else 46.0, br.end.y - c_gap - esc_y)
	var esc_arr: Array = ren.temp_escrow_items as Array
	M.draw_cozy_card(self, Rect2(ix, esc_y, iw, esc_h), Color("#FFF7E6") if not esc_arr.is_empty() else Color("#F6F1E4"), M.COL_GOLD if not esc_arr.is_empty() else Color("#D8CEB9"), Color("#E2DAC8"), 4.0)
	M.draw_text(self, f, Vector2(ix + 10.0, esc_y + (15.0 if ultra_short else 18.0)), "临时收纳 · %d件" % esc_arr.size(), HORIZONTAL_ALIGNMENT_LEFT, iw - 90.0, 12, M.COL_INK_DEEP, true)
	if esc_arr.is_empty():
		M.draw_text(self, f, Vector2(ix + 10.0, esc_y + (29.0 if ultra_short else 36.0)), "空", HORIZONTAL_ALIGNMENT_LEFT, 60.0, 12, M.COL_SCREEN_DIM)
	else:
		var tx_e := ix + 10.0
		for ei in range(mini(esc_arr.size(), 6)):
			var eid := String((esc_arr[ei] as Dictionary).get("id", ""))
			var eth := _get_item_thumb(eid)
			if eth != null:
				draw_texture_rect(eth, Rect2(tx_e, esc_y + 22.0, 20.0, 20.0), false)
				tx_e += 23.0


func _ensure_venue_name_edit() -> void:
	if _venue_name_edit != null:
		return
	_venue_name_edit = LineEdit.new()
	_venue_name_edit.name = "VenueNameEdit"
	_venue_name_edit.max_length = 16
	_venue_name_edit.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_venue_name_edit.context_menu_enabled = false
	_venue_name_edit.visible = false
	var f := M.get_body_font()
	if f != null:
		_venue_name_edit.add_theme_font_override("font", f)
	_venue_name_edit.add_theme_font_size_override("font_size", 12)
	_venue_name_edit.add_theme_color_override("font_color", M.COL_INK_DEEP)
	_venue_name_edit.add_theme_color_override("font_placeholder_color", M.COL_SCREEN_DIM)
	_venue_name_edit.add_theme_color_override("caret_color", M.COL_HOT)
	_venue_name_edit.add_theme_stylebox_override("normal", M.make_pixel_input_style(false, Color("#FAF6EB"), 5, 2))
	_venue_name_edit.add_theme_stylebox_override("focus", M.make_pixel_input_style(true, Color("#FFFDF6"), 5, 2))
	M.apply_read_only_input_style(_venue_name_edit, 5, 2)
	_venue_name_edit.text_changed.connect(func(new_t: String) -> void:
		if _syncing_venue_name_edit:
			return
		_venue_name_draft = new_t.left(16)
		_layout_dirty = true
		queue_redraw()
	)
	add_child(_venue_name_edit)
	_venue_name_edit.placeholder_text = "主宅"


func _sync_venue_name_edit() -> void:
	var show_le := is_open and visible and not is_street_mode() and _tab == "venue" and _can_mutate_bound_home() and _venue_name_rect.has_area()
	if show_le:
		_ensure_venue_name_edit()
		_venue_name_edit.visible = true
		_venue_name_edit.position = _venue_name_rect.position
		_venue_name_edit.size = _venue_name_rect.size
		_venue_name_edit.placeholder_text = _get_venue_default_display_name()
		if _venue_name_edit.text != _venue_name_draft and not _venue_name_edit.has_focus():
			_syncing_venue_name_edit = true
			_venue_name_edit.text = _venue_name_draft
			_syncing_venue_name_edit = false
	elif _venue_name_edit != null:
		_venue_name_edit.visible = false
		if _venue_name_edit.has_focus():
			_venue_name_edit.release_focus()


func _load_venue_draft_from_home() -> void:
	_venue_name_draft = ""
	_venue_sign_mount = "none"
	_venue_sign_design_id = ""
	_venue_manager_cid = ""
	if kernel == null or kernel.get("homes") == null:
		return
	var hid := _resolve_bound_home_id()
	if kernel.homes.has_method("get_home_entry"):
		var entry: Dictionary = kernel.homes.get_home_entry(hid) as Dictionary
		_venue_name_draft = String(entry.get("display_name", "")).strip_edges().left(16)
	if kernel.homes.has_method("get_home_venue"):
		var vn: Dictionary = kernel.homes.get_home_venue(hid) as Dictionary
		_venue_sign_mount = String(vn.get("sign_mount", "none")).strip_edges()
		if not (_venue_sign_mount in ["none", "wall", "side", "stand"]):
			_venue_sign_mount = "none"
		_venue_sign_design_id = String(vn.get("sign_design_id", "")).strip_edges()
		_venue_manager_cid = String(vn.get("manager_cid", "")).strip_edges()
	if _venue_name_edit != null:
		_syncing_venue_name_edit = true
		_venue_name_edit.text = _venue_name_draft
		_syncing_venue_name_edit = false


func _get_venue_default_display_name() -> String:
	var hid := _resolve_bound_home_id()
	if hid == "home_clover":
		if kernel != null and kernel.get("onboarding") != null:
			var pnm := String(kernel.onboarding.get("player_name")).strip_edges()
			if not pnm.is_empty():
				return "%s的家" % pnm
		return "主宅"
	if kernel != null and kernel.get("homes") != null:
		var res_st: Variant = kernel.get("residents")
		if res_st != null and kernel.homes.has_method("get_residents_in_home"):
			var occ: Array = kernel.homes.get_residents_in_home(hid, res_st) as Array
			if not occ.is_empty():
				var first_cid := String(occ[0])
				var first_nm := _get_resident_label(first_cid)
				if not first_nm.is_empty():
					return ("%s的家" % first_nm) if occ.size() == 1 else ("%s等人的家" % first_nm)
		if kernel.homes.has_method("list_player_home_ids"):
			var pids: Array = kernel.homes.list_player_home_ids() as Array
			var idx := pids.find(hid)
			if idx >= 1:
				return "%d号住宅" % (idx + 1)
	return "新住宅"


func _is_venue_draft_dirty() -> bool:
	if kernel == null or kernel.get("homes") == null:
		return false
	var hid := _resolve_bound_home_id()
	var saved_nm := ""
	if kernel.homes.has_method("get_home_entry"):
		var entry: Dictionary = kernel.homes.get_home_entry(hid) as Dictionary
		saved_nm = String(entry.get("display_name", "")).strip_edges()
	var saved_vn: Dictionary = kernel.homes.get_home_venue(hid) as Dictionary if kernel.homes.has_method("get_home_venue") else {}
	return (
		_venue_name_draft.strip_edges() != saved_nm
		or _venue_sign_mount != String(saved_vn.get("sign_mount", "none")).strip_edges()
		or _venue_sign_design_id != String(saved_vn.get("sign_design_id", "")).strip_edges()
		or _venue_manager_cid != String(saved_vn.get("manager_cid", "")).strip_edges()
	)


func _is_venue_draft_default() -> bool:
	return (
		_venue_name_draft.strip_edges().is_empty()
		and _venue_sign_mount == "none"
		and _venue_sign_design_id.is_empty()
		and _venue_manager_cid.is_empty()
	)


func _list_venue_design_ids() -> Array[String]:
	var out: Array[String] = [""]
	if kernel != null and kernel.get("designs") != null and kernel.designs.get("slots") is Array:
		for sv in (kernel.designs.get("slots") as Array):
			if sv is Dictionary:
				var sid := String((sv as Dictionary).get("id", "")).strip_edges()
				if not sid.is_empty() and not out.has(sid):
					out.append(sid)
	return out


func _get_venue_design_label(design_id: String) -> String:
	var clean_id := design_id.strip_edges()
	if clean_id.is_empty():
		return "无图案"
	if kernel != null and kernel.get("designs") != null and kernel.designs.has_method("get_slot_by_id"):
		var sl: Dictionary = kernel.designs.get_slot_by_id(clean_id) as Dictionary
		if not sl.is_empty():
			var nm := String(sl.get("name", "")).strip_edges()
			if not nm.is_empty():
				return nm
	return clean_id


func _list_venue_manager_ids() -> Array[String]:
	var out: Array[String] = [""]
	if kernel != null and kernel.has_method("list_resident_ids"):
		var rids_v: Variant = kernel.call("list_resident_ids")
		if rids_v is Array:
			for rv in (rids_v as Array):
				var rcid := String(rv).strip_edges()
				if not rcid.is_empty() and not out.has(rcid):
					out.append(rcid)
	return out


func _get_resident_label(cid: String) -> String:
	var clean_cid := cid.strip_edges()
	if clean_cid.is_empty():
		return "无"
	if kernel != null and kernel.has_method("get_resident_display_name"):
		var dn := String(kernel.call("get_resident_display_name", clean_cid)).strip_edges()
		if not dn.is_empty():
			return dn
	if clean_cid == "clover":
		return "麦麦"
	if clean_cid == "starter_uchi":
		return "搭档"
	return clean_cid


func _resolve_venue_design_texture(design_id: String) -> ImageTexture:
	var clean_id := design_id.strip_edges()
	if clean_id.is_empty() or kernel == null or kernel.get("designs") == null:
		return null
	var d_obj: Variant = kernel.get("designs")
	var rev := 1
	var px_h := 0
	if d_obj.has_method("get_slot_by_id"):
		var sl: Dictionary = d_obj.call("get_slot_by_id", clean_id) as Dictionary
		if sl.is_empty():
			return null
		rev = int(sl.get("rev", 1))
		px_h = String(sl.get("px", "")).hash()
	var ckey := "%s|%d|%d" % [clean_id, rev, px_h]
	if _venue_design_tex_cache.has(ckey):
		return _venue_design_tex_cache[ckey] as ImageTexture
	if not d_obj.has_method("build_texture_image"):
		return null
	var img_v: Variant = d_obj.call("build_texture_image", clean_id)
	if not (img_v is Image):
		return null
	var img := (img_v as Image).duplicate() as Image
	if img.is_empty():
		return null
	if img.get_format() != Image.FORMAT_RGBA8:
		img.convert(Image.FORMAT_RGBA8)
	var lift := Color("#141012")
	for y in range(img.get_height()):
		for x in range(img.get_width()):
			var c := img.get_pixel(x, y)
			if c.a8 > 0 and c.r8 == 0 and c.g8 == 0 and c.b8 == 0:
				img.set_pixel(x, y, Color(lift.r, lift.g, lift.b, c.a))
	var tex := ImageTexture.create_from_image(img)
	if _venue_design_tex_cache.size() >= 32:
		_venue_design_tex_cache.clear()
	_venue_design_tex_cache[ckey] = tex
	return tex


func _build_preview_venue_ctx() -> Dictionary:
	if _venue_sign_mount == "none":
		return {}
	return {
		"sign_mount": _venue_sign_mount,
		"sign_tex": _resolve_venue_design_texture(_venue_sign_design_id),
		"lamp_lit": not _venue_manager_cid.is_empty(),
	}


func _build_preview_venue_sig() -> String:
	var d_rev := 0
	var d_h := 0
	if not _venue_sign_design_id.is_empty() and kernel != null and kernel.get("designs") != null and kernel.designs.has_method("get_slot_by_id"):
		var sl: Dictionary = kernel.designs.get_slot_by_id(_venue_sign_design_id) as Dictionary
		if not sl.is_empty():
			d_rev = int(sl.get("rev", 1))
			d_h = String(sl.get("px", "")).hash()
	return "v:%s:%s:%d:%d:%d" % [_venue_sign_mount, _venue_sign_design_id, d_rev, d_h, 1 if not _venue_manager_cid.is_empty() else 0]


func _venue_metrics(br: Rect2) -> Dictionary:
	var ultra_short := br.size.y <= 170.0 or size.y <= 310.0
	var top_pad := 4.0 if ultra_short else (7.0 if _is_compact else 10.0)
	var row_gap := 4.0 if ultra_short else (7.0 if _is_compact else 10.0)
	var row_h := 22.0 if ultra_short else (24.0 if _is_compact else 26.0)
	var des_h := 22.0 if ultra_short else (26.0 if _is_compact else 30.0)
	var ix := br.position.x + 8.0
	var iw := br.size.x - 16.0
	var lbl_w := 30.0
	var y_name := br.position.y + top_pad
	var y_mount := y_name + row_h + row_gap
	var y_design := y_mount + row_h + row_gap
	var y_mgr := y_design + des_h + row_gap
	var y_sum := y_mgr + row_h + row_gap
	var sum_h := maxf(38.0, br.end.y - top_pad - y_sum)
	return {
		"ultra_short": ultra_short,
		"ix": ix,
		"iw": iw,
		"lbl_w": lbl_w,
		"row_h": row_h,
		"des_h": des_h,
		"y_name": y_name,
		"y_mount": y_mount,
		"y_design": y_design,
		"y_mgr": y_mgr,
		"y_sum": y_sum,
		"sum_h": sum_h,
		"show_design_lbl": iw >= 240.0,
	}


func _layout_venue_tab(br: Rect2) -> void:
	var vm := _venue_metrics(br)
	var ix := float(vm["ix"])
	var iw := float(vm["iw"])
	var lbl_w := float(vm["lbl_w"])
	var row_h := float(vm["row_h"])
	var des_h := float(vm["des_h"])
	var can_mut := _can_mutate_bound_home()

	# 1. Name row
	var y_name := float(vm["y_name"])
	var clr_w := 22.0
	var edit_w := maxf(60.0, iw - lbl_w - clr_w - 3.0)
	_venue_name_rect = Rect2(ix + lbl_w, y_name, edit_w, row_h)
	_add_btn(
		Rect2(ix + iw - clr_w, y_name, clr_w, row_h),
		"venue_clear_name",
		null,
		"normal" if (can_mut and not _venue_name_draft.is_empty()) else "locked",
		false,
		"close",
		""
	)

	# 2. Sign mount row (4 compact keycaps: 无 / 墙挂 / 侧悬 / 立牌)
	var y_mount := float(vm["y_mount"])
	var m_gap := 2.0 if iw < 220.0 else 3.0
	var m_w := floorf((iw - lbl_w - m_gap * 3.0) / 4.0)
	for mi in range(VENUE_MOUNT_OPTIONS.size()):
		var opt := VENUE_MOUNT_OPTIONS[mi]
		var oid := String(opt["id"])
		var act_m := (_venue_sign_mount == oid)
		var m_sty := "locked" if not can_mut else ("mint" if act_m else "normal")
		_add_btn(
			Rect2(ix + lbl_w + float(mi) * (m_w + m_gap), y_mount, m_w, row_h),
			"venue_set_mount",
			oid,
			m_sty,
			act_m and can_mut,
			"",
			String(opt["label"])
		)

	# 3. Design pattern row ([thumb] [<] [design name] [>])
	var y_design := float(vm["y_design"])
	var show_dlbl := bool(vm["show_design_lbl"])
	var dx0 := ix + (lbl_w if show_dlbl else 0.0)
	_venue_thumb_rect = Rect2(dx0, y_design, des_h, des_h)
	var nav_w := 18.0 if iw < 220.0 else 20.0
	var nav_gap := 2.0 if iw < 220.0 else 3.0
	var prev_x := _venue_thumb_rect.end.x + (3.0 if iw < 220.0 else 4.0)
	var next_x := ix + iw - nav_w
	var has_designs := _list_venue_design_ids().size() > 1
	var nav_sty := "normal" if (can_mut and has_designs) else "locked"
	_add_btn(Rect2(prev_x, y_design, nav_w, des_h), "venue_cycle_design", -1, nav_sty, false, "chevron_left", "")
	_venue_design_name_rect = Rect2(prev_x + nav_w + nav_gap, y_design, maxf(40.0, next_x - nav_gap - (prev_x + nav_w + nav_gap)), des_h)
	_add_btn(Rect2(next_x, y_design, nav_w, des_h), "venue_cycle_design", 1, nav_sty, false, "chevron_right", "")

	# 4. Manager row (single cycling keycap)
	var y_mgr := float(vm["y_mgr"])
	var mgr_nm := _get_resident_label(_venue_manager_cid)
	var mgr_lbl := "主理人：%s" % mgr_nm
	var mgr_ic := "lamp" if iw >= 220.0 else ""
	var mgr_sty := "locked" if not can_mut else ("mint" if not _venue_manager_cid.is_empty() else "normal")
	_add_btn(Rect2(ix, y_mgr, iw, row_h), "venue_cycle_manager", null, mgr_sty, can_mut and not _venue_manager_cid.is_empty(), mgr_ic, mgr_lbl)

	# 5. Summary LCD card rect
	_venue_summary_rect = Rect2(ix, float(vm["y_sum"]), iw, float(vm["sum_h"]))


func _draw_venue_info(f: Font, br: Rect2) -> void:
	var vm := _venue_metrics(br)
	var ix := float(vm["ix"])
	var lbl_w := float(vm["lbl_w"])
	var row_h := float(vm["row_h"])
	var des_h := float(vm["des_h"])

	# Row 1 label (+ read-only box when user cannot mutate bound home)
	var y_name := float(vm["y_name"])
	M.draw_text(self, f, Vector2(ix, M.text_baseline_y(y_name, row_h, 12)), "名称", HORIZONTAL_ALIGNMENT_LEFT, lbl_w - 2.0, 12, M.COL_SCREEN_DIM)
	if not _can_mutate_bound_home() and _venue_name_rect.has_area():
		M._draw_round_box(self, _venue_name_rect, Color("#EFEAD9"), M.COL_RULE, 1, 4)
		var ro_nm := _venue_name_draft if not _venue_name_draft.is_empty() else _get_venue_default_display_name()
		M.draw_text(self, f, Vector2(_venue_name_rect.position.x + 5.0, M.text_baseline_y(_venue_name_rect.position.y, _venue_name_rect.size.y, 12)), M.fit_text_px(ro_nm, _venue_name_rect.size.x - 10.0, 12), HORIZONTAL_ALIGNMENT_LEFT, _venue_name_rect.size.x - 10.0, 12, M.COL_SCREEN_DIM)

	# Row 2 label
	var y_mount := float(vm["y_mount"])
	M.draw_text(self, f, Vector2(ix, M.text_baseline_y(y_mount, row_h, 12)), "店招", HORIZONTAL_ALIGNMENT_LEFT, lbl_w - 2.0, 12, M.COL_SCREEN_DIM)

	# Row 3 label + live square pixel pattern preview + name LCD
	var y_design := float(vm["y_design"])
	if bool(vm["show_design_lbl"]):
		M.draw_text(self, f, Vector2(ix, M.text_baseline_y(y_design, des_h, 12)), "图案", HORIZONTAL_ALIGNMENT_LEFT, lbl_w - 2.0, 12, M.COL_SCREEN_DIM)
	if _venue_thumb_rect.has_area():
		M._draw_round_box(self, _venue_thumb_rect, Color("#FAF6EB"), M.COL_LINE, 1, 3)
		var d_tex := _resolve_venue_design_texture(_venue_sign_design_id)
		if d_tex != null:
			draw_texture_rect(d_tex, _venue_thumb_rect.grow(-2.0), false)
		else:
			var inner_e := _venue_thumb_rect.grow(-4.0)
			draw_rect(inner_e, M.COL_RULE, false, 1.0)
			draw_line(inner_e.position, inner_e.end, M.COL_RULE, 1.0)
	if _venue_design_name_rect.has_area():
		M._draw_round_box(self, _venue_design_name_rect, Color("#F6F1E4"), M.COL_RULE, 1, 4)
		var d_lbl := _get_venue_design_label(_venue_sign_design_id)
		var d_fit := M.fit_text_px(d_lbl, _venue_design_name_rect.size.x - 8.0, 12)
		M.draw_text(
			self,
			f,
			Vector2(_venue_design_name_rect.position.x + 4.0, M.text_baseline_y(_venue_design_name_rect.position.y, _venue_design_name_rect.size.y, 12)),
			d_fit,
			HORIZONTAL_ALIGNMENT_CENTER,
			_venue_design_name_rect.size.x - 8.0,
			12,
			M.COL_INK_DEEP if not _venue_sign_design_id.is_empty() else M.COL_SCREEN_DIM
		)

	# Row 5: Read-only Venue Semantics Summary LCD Card
	if _venue_summary_rect.has_area():
		var sr := _venue_summary_rect
		M.draw_cozy_card(self, sr, Color("#F6F1E4"), Color("#D8CEB9"), Color("#E2DAC8"), 4.0)
		var home_v: Variant = _resolve_bound_home()
		var hid_v := _resolve_bound_home_id()
		var sem := IsleVenueSemanticsScript.inspect_home(home_v, kernel.get("db"), kernel.get("residents"), hid_v)
		var is_res := bool(sem.get("is_residential", false))
		var caps_raw: Array = sem.get("capabilities", []) as Array if (sem.get("capabilities") is Array) else []
		var cap_zh_arr := PackedStringArray()
		for cv in caps_raw:
			var ck := String(cv)
			cap_zh_arr.append(String(VENUE_CAP_ZH.get(ck, ck)))
		var ultra_short := bool(vm["ultra_short"])
		var line1_y := sr.position.y + (3.0 if ultra_short else 6.0)
		var line1_h := 14.0 if ultra_short else 16.0
		var led_c := M.COL_METER if not is_res else M.COL_GOLD
		var led_hi := Color("#D8FFE4") if not is_res else Color("#FFF4C4")
		M.draw_colored_led(self, Vector2(sr.position.x + 7.0, roundf(line1_y + (line1_h - 6.0) * 0.5)), true, led_c, led_hi)
		var kind_lbl := "常住住宅" if is_res else "独立场所"
		M.draw_text(self, f, Vector2(sr.position.x + 17.0, M.text_baseline_y(line1_y, line1_h, 12)), kind_lbl, HORIZONTAL_ALIGNMENT_LEFT, 80.0, 12, M.COL_INK_DEEP, true)
		var item_n := int(sem.get("item_count", 0))
		var stat_lbl := "设施%d项" % cap_zh_arr.size() if not cap_zh_arr.is_empty() else ("家具%d件" % item_n)
		M.draw_text(self, f, Vector2(sr.end.x - 86.0, M.text_baseline_y(line1_y, line1_h, 12)), stat_lbl, HORIZONTAL_ALIGNMENT_RIGHT, 78.0, 12, M.COL_SCREEN_DIM)

		var sep := "·" if sr.size.x < 230.0 else " / "
		var cap_txt := sep.join(cap_zh_arr) if not cap_zh_arr.is_empty() else "未摆设施"
		var cap_lines := M.wrap_text_px(cap_txt, sr.size.x - 16.0, 12)
		var cy := line1_y + line1_h + (1.0 if ultra_short else 4.0)
		var line_step := 12.0 if ultra_short else 15.0
		var max_lines := mini(cap_lines.size(), 2 if ultra_short else 3)
		for li in range(max_lines):
			var l_str := String(cap_lines[li])
			M.draw_text(self, f, Vector2(sr.position.x + 8.0, M.text_baseline_y(cy, line_step, 12)), l_str, HORIZONTAL_ALIGNMENT_LEFT, sr.size.x - 16.0, 12, M.COL_ACCENT_TEXT if not cap_zh_arr.is_empty() else M.COL_SCREEN_DIM)
			cy += line_step
