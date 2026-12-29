extends Node3D
class_name ValleyResidentActor
static func _prop_forge(): return load("res://scripts/valley_prop_forge.gd")
static func _item_model_forge(): return load("res://scripts/isle/world/isle_item_model_forge.gd")
const ToyboxSfx = preload("res://scripts/valley_toybox_sfx.gd")
const Limbs = preload("res://scripts/valley_character_limbs.gd")
const VoxelRigScript = preload("res://scripts/voxel_character/voxel_actor_rig.gd")
const VoxelBridge = preload("res://scripts/voxel_character/voxel_recipe_bridge.gd")
const VoxelPaintBook = preload("res://scripts/voxel_character/voxel_paint_book.gd")
const IsleVoxelToolForgeScript = preload("res://scripts/isle/world/isle_voxel_tool_forge.gd")
const PetStateScript = preload("res://scripts/valley_pet_state.gd")

## Mai Valley v3 (r32 Phase 1) · 二头身角色 1:1 像素微生命状态机、多航点 3D 寻路避让、单轨 UGC 角色规范驱动与手持挂点原语
## 核心能力:
##   1. 严格锁定 46px 身高与 1:1 像素成像平面对齐 (cam_pitch_deg, cam_yaw_deg) 及 Vector3.ONE 整数纹素缩放。
##   2. 单轨角色规范驱动 (ValleyCharacterRegistry): 官方 4 角色与玩家/串门自定义 OC 共用同一套 Tier 0/1/2 贴图、骨骼、伞布与挂点契约。
##   3. 多航点 3D 寻路巡航与局部礼让避让 (resident_passing.gd + resident_stride.gd): 位移驱动步态、等候双脚落地、座位预留与失败回调。

signal move_finished(char_id: String, final_pos: Vector3, arrived: bool)
signal waypoint_reached(char_id: String, wp_idx: int, total_wps: int, pos: Vector3)
signal navigation_completed(char_id: String, final_pos: Vector3, arrived: bool, nav_meta: Dictionary)
signal bubble_changed(char_id: String, emote_id: String, text_str: String, active: bool)
signal prop_changed(char_id: String, prop_id: String)

enum State {
	STANDING,
	HOPPING_TO_SEAT,
	SITTING,
	HOPPING_TO_STAND,
	WALKING,
	DRIVEN
}

const PIXELS_PER_METER: float = 16.0
const SIT_HIP_FROM_BOTTOM_M: float = 7.0 / 16.0
const DIRECTIONAL_PROPS: Array[String] = [
	"watering_can",
	"watering_can_flimsy",
	"watering_can_golden",
	"paintbrush",
	"palette_brush",
	"wrench",
	"wrench_tool",
	"fishing_rod",
	"fishing_rod_flimsy",
	"fishing_rod_golden",
	"bug_net",
	"bug_net_flimsy",
	"bug_net_golden",
	"camp_axe",
	"camp_axe_flimsy",
	"camp_axe_stone",
	"camp_axe_iron",
	"camp_axe_golden",
	"shovel",
	"shovel_flimsy",
	"shovel_golden",
	"vault_pole",
	"ladder"
]

# 保留向后兼容常量只读视图，运行时实际统一走 ValleyCharacterRegistry
const CHAR_MANIFEST: Dictionary = {
	"clover": {"blink_offset": 0.40, "blink_period": 3.80, "hand_side": 1, "umbrella_ramp": "fabric_teal"},
	"whale":  {"blink_offset": 2.10, "blink_period": 4.10, "hand_side": -1, "umbrella_ramp": "roof_lavender"},
	"asya":   {"blink_offset": 1.25, "blink_period": 3.95, "hand_side": 1, "umbrella_ramp": "fabric_coral"},
	"marina": {"blink_offset": 2.95, "blink_period": 4.25, "hand_side": -1, "umbrella_ramp": "fabric_ochre"}
}

var char_id: String = "marina"
var character_spec: Dictionary = {}
var character_tier: int = 1
var character_source: String = "builtin"
var umbrella_ramp: String = "fabric_coral"
var has_dedicated_side: bool = false
var has_dedicated_diag: bool = false
var _standing_facing_mode: String = "front"
var _standing_facing_dir: int = 0
var _standing_facing_ttl: float = 0.0
var _world_facing_xz: Vector2 = Vector2(0.0, 1.0)
var _has_world_facing: bool = false

var state: int = State.STANDING
var occupied_socket_uid: String = ""
var occupied_seat_node: Node3D = null

var tex_front: Texture2D
var tex_front_blink: Texture2D
var tex_back: Texture2D
var tex_sit: Texture2D
var tex_sit_blink: Texture2D
var tex_side_right: Texture2D
var tex_side_right_blink: Texture2D
var tex_side_left: Texture2D
var tex_side_left_blink: Texture2D
var tex_diag_right: Texture2D
var tex_diag_right_blink: Texture2D
var tex_diag_left: Texture2D
var tex_diag_left_blink: Texture2D
var walk_strips: Dictionary = {}
var _last_applied_sprite_tex: Texture2D = null

var anchor_hand_front_m: Vector3 = Vector3(0.52, 0.78, 0.28)
var anchor_hand_side_m: Vector3 = Vector3(0.34, 0.78, 0.22)
var anchor_hand_sit_m: Vector3 = Vector3(0.48, 0.24, 0.56)
var anchor_head_top_row: int = 0
var anchor_sit_hip_m: float = SIT_HIP_FROM_BOTTOM_M

var sprite_mi: MeshInstance3D
var voxel_rig: VoxelRigScript = null
var voxel_book: VoxelPaintBook = null
var _voxel_stride_phase: float = 0.0
var _voxel_run_ratio: float = 0.5
var _voxel_moving_now: bool = false
var _voxel_seat_weight: float = 0.0
var _voxel_occlusion_enabled: bool = false
var _last_voxel_occ_floor_y: float = -99999.0
var _rig_pose_buf: Dictionary = {}
var _rig_px_mode_applied: bool = false
var _rig_px_pitch_applied: float = -999.0
var _rig_base_scale: Vector3 = Vector3.ONE
var _voxel_squash_scale: Vector3 = Vector3.ONE
var _rig_pet_active: bool = false
var _rig_dirty: bool = true
var _rig_pose_synced_once: bool = false
var _rig_had_tool_action: bool = false
var _rig_had_greet: bool = false
var _rig_last_blink: bool = false
var _rig_last_hold_m: int = -1
var _rig_last_umb: bool = false
var _rig_last_umb_open: float = -1.0
var _rig_last_hand_side: int = 0
var _rig_last_reading: bool = false
var _rig_last_seat_z_bias: float = -999.0
var _rig_last_squash_y: float = 1.0
var _rig_last_world_orig: Vector3 = Vector3(INF, INF, INF)
var _last_process_frame: int = -1
var _last_driven_frame: int = -1
var _driven_after_process: bool = false
var _driven_pending_dt: float = 0.0
var _driven_needs_sync: bool = false
const _EMPTY_TOOL_ACTION: Dictionary = {}
static var _trophy_sparkle_mesh: BoxMesh = null
static var _trophy_sparkle_mat: StandardMaterial3D = null
var shadow_mi: MeshInstance3D
var selection_ring_mi: MeshInstance3D
var is_player_selected: bool = false
var active_activity_posture: String = ""
var pick_body: StaticBody3D
var sprite_mat: ShaderMaterial
var shadow_mat: ShaderMaterial

static var _selection_ring_tex_cache: ImageTexture = null

# --- r18: 1:1 原生像素头顶对话/表情气泡节点 ---
var bubble_mi: MeshInstance3D
var bubble_mat: ShaderMaterial
var active_bubble_info: Dictionary = {}
# Isle residents express ambient reactions with icons. Dialogue has a separate entry point.
var symbol_only_reactions := false
var hud_bubble_delegate: bool = false
var _bubble_ttl: float = 0.0
var _bubble_permanent: bool = false
var _bubble_base_y: float = 2.98
var _bubble_pages: Array[String] = []
var _bubble_page_idx: int = 0
var _bubble_page_dur: float = 2.6
var light_touch_count: int = 0
var last_touch_perception: Dictionary = {}
var recent_perceptions: Array[Dictionary] = []

# --- r18: 手持 3D 像素道具挂点节点 ---
var prop_socket: Node3D
var equipped_prop_id: String = ""
var held_item_id: String = ""
var equipped_prop_paint_ramp: String = ""
var equipped_prop_node: Node3D = null
var prop_hand_side: int = 1
var appearance_revision: int = 0
var fishing_trophy_prop_id: String = ""
var _mirrored_appearance_rev: int = -1
var _mirrored_trophy_prop_id: String = ""

# --- r18: 多航点 3D 寻路状态 ---
var active_nav_waypoints: Array[Vector3] = []
var last_completed_nav_path: Array[Vector3] = []
var _nav_wp_idx: int = 0
var active_nav_meta: Dictionary = {}
var _seat_time_left := 0.0

var _stand_mesh: QuadMesh
var _stand_meshes_by_w_px: Dictionary = {}
var _sit_mesh: ArrayMesh
var _sit_meshes_cache: Dictionary = {}
var _stand_h_m: float = 2.875
var _sit_torso_bias: float = 0.18
var _sit_leg_adv: float = 0.68

var home_stand_pos: Vector3 = Vector3.ZERO
var current_anchor_pos: Vector3 = Vector3.ZERO
var last_stand_pos: Vector3 = Vector3.ZERO
var seat_facing_deg: float = 0.0

var cam_pitch_deg: float = -28.5
var cam_yaw_deg: float = 0.0

var blink_offset: float = 0.4
var blink_period: float = 3.9
var _anim_time: float = 0.0
var _forced_blink_timer: float = 0.0
var _force_blink_override: bool = false
var _greet_hop_timer: float = 0.0
var _greet_hop_dur: float = 0.24

# Desktop-companion presentation is an additive pose layer, independent of locomotion/activity state.
var pet_presentation_state: int = PetStateScript.State.IDLE
var pet_presentation_weight: float = 0.0
var _pet_presentation_target: int = PetStateScript.State.IDLE
var _pet_presentation_clock: float = 0.0

var _hop_timer: float = 0.0
var _hop_duration: float = 0.26
var _hop_from: Vector3 = Vector3.ZERO
var _hop_to: Vector3 = Vector3.ZERO
var _hop_show_back: bool = false
var _walk_target: Vector3 = Vector3.ZERO
var _passing := preload("res://scripts/resident_passing.gd").new()
var _stride := preload("res://scripts/resident_stride.gd").new()
var _driven_moving: bool = false
var _travel_speed := 0.0
var _heading := Vector2.ZERO
var _walk_speed: float = 4.4
var _walk_facing_back: bool = false
var _footstep_dist_m: float = 0.0
var _last_foot_strike_half: int = -1
var _footstep_phase_rad: float = PI * 0.56
var _footstep_next_right: bool = false
var _footstep_idle_s: float = 0.0
var _locomotion_sneaking: bool = false
var _cliff_hop_landed_sfx: bool = false
var _cached_isle_kernel_ref: WeakRef = null
var last_footstep_surface: String = ""
var last_footstep_wet: bool = false
var last_footstep_foliage: bool = false
var last_footstep_right_foot: bool = false
var footstep_emit_count: int = 0
const ARRIVAL_HEIGHT_M := 0.14
var _walk_stuck_accum: float = 0.0

# --- 6 阶段垂钓角色与 3D 鱼竿编舞状态 + 轻触情境连击 ---
var _fishing_phase: String = ""
var _fishing_charge_ratio: float = 0.0
var _fishing_phase_t: float = 0.0
var _fishing_water_pos: Vector3 = Vector3.ZERO
var _fishing_pulse_timer: float = 0.0
var _fishing_bite_hop_timer: float = 0.0
var _fishing_celebrate_timer: float = 0.0
var _fishing_trophy_node: Node3D = null
var _fishing_trophy_timer: float = 0.0
var _last_touch_ms: int = 0
var _touch_combo: int = 0

# --- 3D 体素工具与节庆手持挥动/浇水/射击/跃河/攀爬动作状态 ---
var _tool_action_kind: String = ""
var _tool_action_t: float = 0.0
var _tool_action_dur: float = 0.0
var _tool_action_fx_stage: int = 0
var _tool_action_delta_world: Vector3 = Vector3.ZERO
var _tool_action_target_world: Vector3 = Vector3.ZERO
var _tool_fx_root: Node3D = null
var _tool_fx_pool: Array[Dictionary] = []
var _item_transfer_arcs: Array[Dictionary] = []
var last_tool_action_recorded: String = ""
var last_item_arc_info: Dictionary = {}
var _pinwheel_spin_rad: float = 0.0
var _gaze_target_world: Vector3 = Vector3.INF
var _gaze_ttl: float = 0.0
var _gaze_happy_squint: bool = false


func setup_resident(
	initial_sprite_path: String,
	world_pos: Vector3,
	seat_info: Dictionary,
	p_cam_pitch: float,
	p_cam_yaw: float,
	registry: ValleyCharacterRegistry = null
) -> void:
	var reg: ValleyCharacterRegistry = registry if registry != null else ValleyCharacterRegistry.get_shared()
	var resolved_id: String = reg.resolve_char_id_from_sprite_name(initial_sprite_path)
	var rec: Dictionary = reg.get_character_record(resolved_id, true)
	var start_sitting: bool = ("_sit" in initial_sprite_path.get_file().to_lower())
	if not rec.is_empty():
		setup_resident_from_record(rec, world_pos, seat_info, p_cam_pitch, p_cam_yaw, start_sitting)
		return

	# 极端脱离注册表单独调用时的最小回退保护
	char_id = resolved_id if not resolved_id.is_empty() else "marina"
	var cfg: Dictionary = CHAR_MANIFEST.get(char_id, CHAR_MANIFEST["marina"])
	blink_offset = float(cfg["blink_offset"])
	blink_period = float(cfg["blink_period"])
	prop_hand_side = int(cfg.get("hand_side", 1))
	umbrella_ramp = String(cfg.get("umbrella_ramp", "fabric_coral"))
	tex_front = _load_tex_or_fallback("res://assets/characters/%s_front.png" % char_id, initial_sprite_path)
	tex_front_blink = _load_tex_or_fallback("res://assets/characters/%s_front_blink.png" % char_id, initial_sprite_path)
	tex_back = _load_tex_or_fallback("res://assets/characters/%s_back.png" % char_id, initial_sprite_path)
	tex_sit = _load_tex_or_fallback("res://assets/characters/%s_sit.png" % char_id, initial_sprite_path)
	tex_sit_blink = _load_tex_or_fallback("res://assets/characters/%s_sit_blink.png" % char_id, initial_sprite_path)
	_ensure_scene_nodes_built()
	voxel_book = VoxelBridge.book_for_builtin(char_id)
	if voxel_rig != null:
		voxel_rig.apply_book(voxel_book)
	_finalize_initial_pose(world_pos, seat_info, p_cam_pitch, p_cam_yaw, start_sitting)


func setup_resident_from_record(
	rec: Dictionary,
	world_pos: Vector3,
	seat_info: Dictionary,
	p_cam_pitch: float,
	p_cam_yaw: float,
	start_sitting: bool = false
) -> void:
	_ensure_scene_nodes_built()
	apply_character_record(rec, false)
	_finalize_initial_pose(world_pos, seat_info, p_cam_pitch, p_cam_yaw, start_sitting)


func apply_character_record(rec: Dictionary, refresh_visuals_now: bool = true) -> void:
	var sp: Dictionary = rec.get("spec", {})
	character_spec = sp.duplicate(true)
	char_id = String(rec.get("id", sp.get("id", "marina")))
	character_tier = int(rec.get("tier", sp.get("tier", 1)))
	character_source = String(rec.get("source", sp.get("source", "builtin")))

	var anim_d: Dictionary = sp.get("anim", {}) if sp.get("anim", null) is Dictionary else {}
	blink_offset = float(anim_d.get("blinkOffset", 0.4))
	blink_period = float(anim_d.get("blinkPeriod", 3.95))
	prop_hand_side = int(sp.get("hand_side", 1))
	umbrella_ramp = String(sp.get("umbrella_ramp", "fabric_coral"))

	var texs: Dictionary = rec.get("textures", {})
	tex_front = texs.get("front", null)
	tex_front_blink = texs.get("front_blink", tex_front)
	tex_back = texs.get("back", tex_front)
	tex_sit = texs.get("sit", tex_front)
	tex_sit_blink = texs.get("sit_blink", tex_front_blink)
	tex_side_right = texs.get("side_right", null)
	tex_side_right_blink = texs.get("side_right_blink", tex_side_right)
	tex_side_left = texs.get("side_left", null)
	tex_side_left_blink = texs.get("side_left_blink", tex_side_left)
	tex_diag_right = texs.get("diag_right", null)
	tex_diag_right_blink = texs.get("diag_right_blink", tex_diag_right)
	tex_diag_left = texs.get("diag_left", null)
	tex_diag_left_blink = texs.get("diag_left_blink", tex_diag_left)
	has_dedicated_side = (tex_side_right != null)
	has_dedicated_diag = (tex_diag_right != null)
	_stride.has_dedicated_side = has_dedicated_side
	_stride.has_dedicated_diag = has_dedicated_diag
	_stride.clear_cache()
	if not _is_2d_sprite_hidden() and sprite_mi != null:
		_stride.set_local_rig(rec.get("rig_vecs", {}) as Dictionary if rec.get("rig_vecs") is Dictionary else {})
		_stride.set_parts(rec.get("parts", {}) as Dictionary if rec.get("parts") is Dictionary else {})
		_stride.set_part_recipe(rec.get("part_recipe", {}) as Dictionary if rec.get("part_recipe") is Dictionary else {})
	_sit_meshes_cache.clear()

	walk_strips = (rec.get("strips", {}) as Dictionary).duplicate(true)

	var anc: Dictionary = rec.get("anchors", {})
	anchor_hand_front_m = anc.get("hand_front_m", Vector3(0.52, 0.78, 0.28))
	anchor_hand_side_m = anc.get("hand_side_m", Vector3(0.34, 0.78, 0.22))
	anchor_hand_sit_m = anc.get("hand_sit_m", Vector3(0.48, 0.24, 0.56))
	anchor_head_top_row = int(anc.get("head_top_row", 0))
	anchor_sit_hip_m = float(anc.get("sit_hip_from_bottom_px", 7.0)) / PIXELS_PER_METER

	_rebuild_stand_mesh_for(tex_front)
	if not _is_2d_sprite_hidden() and (_sit_mesh != null or state == State.SITTING):
		_rebuild_sit_mesh()

	voxel_book = VoxelBridge.book_from_record(rec)
	if voxel_rig != null:
		voxel_rig.apply_book(voxel_book)
	_rig_dirty = true
	_rig_pose_synced_once = false
	appearance_revision += 1

	if refresh_visuals_now and sprite_mi != null:
		if not _is_2d_sprite_hidden() and sprite_mi != null:
			sprite_mi.mesh = _sit_mesh if state == State.SITTING else _stand_mesh
		_sync_attachments_transform(0.0)
		_refresh_sprite_texture()
		_sync_voxel_rig(0.0, true)


func _ensure_scene_nodes_built() -> void:
	if sprite_mi != null:
		return
	sprite_mat = ShaderMaterial.new()
	sprite_mat.shader = load("res://shaders/resident_sprite3d.gdshader")

	sprite_mi = MeshInstance3D.new()
	sprite_mi.name = "ResidentSpriteMesh"
	sprite_mi.material_override = sprite_mat
	# Hide legacy 2D quad from camera rendering via layer mask 0 while preserving transform/mesh/overlay contract for tests & shader uniform forwarding.
	sprite_mi.layers = 0
	sprite_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(sprite_mi)

	voxel_rig = VoxelRigScript.new()
	voxel_rig.name = "VoxelCharacterRig"
	add_child(voxel_rig)

	# 1:1 原生像素头顶气泡面片 (运行在 442×278 SubViewport 内，render_priority = 6 避开深度二次描边)
	bubble_mat = ShaderMaterial.new()
	bubble_mat.shader = load("res://shaders/resident_bubble3d.gdshader")
	bubble_mat.render_priority = 6
	bubble_mi = MeshInstance3D.new()
	bubble_mi.name = "ResidentPixelBubble"
	bubble_mi.material_override = bubble_mat
	bubble_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	bubble_mi.visible = false
	add_child(bubble_mi)

	# 手持 3D 像素道具锚点插槽
	prop_socket = Node3D.new()
	prop_socket.name = "ResidentPropSocket"
	add_child(prop_socket)

	# render_priority = 1 置于 outline_post (0) 全屏不透明写屏之后，保留硬件深度测试与 y = 0.022 高度契约
	shadow_mat = ShaderMaterial.new()
	shadow_mat.shader = load("res://shaders/resident_shadow_disc.gdshader")
	shadow_mat.render_priority = 1
	shadow_mi = MeshInstance3D.new()
	shadow_mi.name = "ContactShadowDisc"
	var pm: PlaneMesh = PlaneMesh.new()
	pm.size = Vector2(1.12, 0.54)
	shadow_mi.mesh = pm
	shadow_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	shadow_mi.material_override = shadow_mat
	shadow_mi.position = Vector3(0.0, 0.022, 0.04)
	add_child(shadow_mi)

	# 静态 2px 阶梯像素地面选中光环 (无浮点旋转/缩放脉冲，严格零 #000000)
	var ring_mat := StandardMaterial3D.new()
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	ring_mat.alpha_scissor_threshold = 0.5
	ring_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	ring_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	ring_mat.albedo_texture = _get_or_build_selection_ring_texture()
	ring_mat.render_priority = 2
	selection_ring_mi = MeshInstance3D.new()
	selection_ring_mi.name = "PlayerSelectionRing"
	var ring_pm := PlaneMesh.new()
	ring_pm.size = Vector2(1.50, 0.75)
	selection_ring_mi.mesh = ring_pm
	selection_ring_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	selection_ring_mi.material_override = ring_mat
	selection_ring_mi.position = Vector3(0.0, 0.026, 0.04)
	selection_ring_mi.scale = Vector3.ONE
	selection_ring_mi.rotation = Vector3.ZERO
	selection_ring_mi.visible = is_player_selected
	add_child(selection_ring_mi)

	pick_body = StaticBody3D.new()
	pick_body.name = "ResidentPickBody"
	pick_body.collision_layer = 128
	pick_body.collision_mask = 0
	pick_body.position = Vector3(0.0, 1.32, 0.15)
	pick_body.set_meta("resident_actor", self)
	var cs: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(1.85, 2.75, 1.35)
	cs.shape = box
	pick_body.add_child(cs)
	add_child(pick_body)


func _is_2d_sprite_hidden() -> bool:
	return voxel_rig != null and voxel_rig.visible and sprite_mi != null and sprite_mi.layers == 0


func _rebuild_stand_mesh_for(ref_tex: Texture2D) -> void:
	if ref_tex == null:
		return
	var w_px: int = ref_tex.get_width()
	var h_px: int = ref_tex.get_height()
	_stand_h_m = float(h_px) / PIXELS_PER_METER
	if _is_2d_sprite_hidden():
		return
	var key := Vector2i(w_px, h_px)
	if not _stand_meshes_by_w_px.has(key):
		var qm := QuadMesh.new()
		qm.size = Vector2(float(w_px) / PIXELS_PER_METER, _stand_h_m)
		qm.center_offset = Vector3(0.0, _stand_h_m * 0.5, 0.0)
		_stand_meshes_by_w_px[key] = qm
	_stand_mesh = _stand_meshes_by_w_px[key]


func _finalize_initial_pose(
	world_pos: Vector3,
	seat_info: Dictionary,
	p_cam_pitch: float,
	p_cam_yaw: float,
	start_sitting: bool
) -> void:
	_rebuild_stand_mesh_for(tex_front)
	cam_pitch_deg = p_cam_pitch
	cam_yaw_deg = p_cam_yaw

	if start_sitting:
		var anchor_p: Vector3 = world_pos + Vector3(0.0, 0.30, 0.0)
		_sit_torso_bias = 0.18
		_sit_leg_adv = 0.68
		seat_facing_deg = p_cam_yaw
		if bool(seat_info.get("found", false)):
			anchor_p = seat_info["anchor_pos"]
			_sit_torso_bias = float(seat_info["torso_z_bias"])
			_sit_leg_adv = float(seat_info["leg_z_advance"])
			occupied_socket_uid = String(seat_info.get("socket_uid", ""))
			occupied_seat_node = seat_info.get("seat_node", null)
			seat_facing_deg = float(seat_info.get("facing_deg", 0.0))
			last_stand_pos = seat_info.get("stand_front_pos", Vector3(anchor_p.x, maxf(0.0, anchor_p.y - 0.72), anchor_p.z + 0.92))
		else:
			last_stand_pos = Vector3(world_pos.x, maxf(0.0, world_pos.y - 0.45), world_pos.z + 0.85)
		home_stand_pos = last_stand_pos
		_rebuild_sit_mesh()
		_enter_sitting_immediate(anchor_p)
	else:
		home_stand_pos = world_pos
		last_stand_pos = world_pos
		_enter_standing_immediate(world_pos)


static func _load_tex_or_fallback(primary_path: String, fallback_path: String) -> Texture2D:
	if ResourceLoader.exists(primary_path):
		var t: Texture2D = load(primary_path)
		if t != null:
			return t
	return load(fallback_path)


func _rebuild_sit_mesh() -> void:
	if tex_sit == null or _is_2d_sprite_hidden():
		return
	_sit_meshes_cache.clear()
	_sit_mesh = _get_or_build_sit_mesh_for(tex_sit, 0.0)


func _get_or_build_sit_mesh_for(ref_tex: Texture2D, rel_yaw_deg: float) -> ArrayMesh:
	if _is_2d_sprite_hidden():
		return null
	var use_tex: Texture2D = ref_tex if ref_tex != null else tex_sit
	if use_tex == null:
		return null
	var w_px: int = use_tex.get_width()
	var h_px: int = use_tex.get_height()
	var eff_torso_z: float = _sit_torso_bias
	var eff_leg_z: float = _sit_leg_adv
	var eff_hip_m: float = anchor_sit_hip_m
	var eff_x_off: float = 0.0
	var leg_x := 0.0

	if absf(rel_yaw_deg) > 25.0:
		var rel_rad: float = deg_to_rad(rel_yaw_deg)
		var cos_r: float = cos(rel_rad)
		var sin_r: float = sin(rel_rad)
		if absf(rel_yaw_deg) <= 50.0:
			eff_torso_z = _sit_torso_bias * cos_r
			eff_leg_z = _sit_leg_adv * cos_r
		elif absf(rel_yaw_deg) < 135.0:
			eff_torso_z = _sit_torso_bias * cos_r
			eff_leg_z = (_sit_torso_bias + 0.14) * cos_r
			eff_x_off = snappedf((_sit_torso_bias + 0.12) * sin_r, 0.0625)
			leg_x = snappedf(_sit_leg_adv * sin_r - eff_x_off, 0.0625)
		else:
			eff_torso_z = _sit_torso_bias * cos_r
			eff_leg_z = (_sit_torso_bias + 0.22) * cos_r

	var cache_key: String = "%d_%d_%d_%d_%d_%d_%d" % [
		w_px,
		h_px,
		roundi(eff_torso_z * 200.0),
		roundi(eff_leg_z * 200.0),
		roundi(eff_hip_m * 200.0),
		roundi(eff_x_off * 64.0), roundi(leg_x * 64.0)
	]
	if _sit_meshes_cache.has(cache_key):
		return _sit_meshes_cache[cache_key]
	if _sit_meshes_cache.size() >= 16:
		_sit_meshes_cache.clear()
	var built: ArrayMesh = build_sitting_resident_mesh(
		float(w_px) / PIXELS_PER_METER,
		float(h_px) / PIXELS_PER_METER,
		eff_torso_z,
		eff_leg_z,
		eff_hip_m,
		eff_x_off, leg_x
	)
	_sit_meshes_cache[cache_key] = built
	return built


static func build_sitting_resident_mesh(
	w_m: float,
	h_m: float,
	torso_z_bias: float,
	leg_z_advance: float,
	hip_from_bottom_m: float = SIT_HIP_FROM_BOTTOM_M,
	lateral_x_bias: float = 0.0,
	leg_x_advance: float = 0.0
) -> ArrayMesh:
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var strips: int = 16
	var half_w: float = w_m * 0.5
	var y_top: float = h_m - hip_from_bottom_m
	var y_bot: float = -hip_from_bottom_m
	var flat_n: Vector3 = Vector3(0.0, 0.0, 1.0)

	for i in range(strips):
		var v0: float = float(i) / float(strips)
		var v1: float = float(i + 1) / float(strips)
		var y0: float = lerpf(y_top, y_bot, v0)
		var y1: float = lerpf(y_top, y_bot, v1)

		var t0: float = clampf((v0 - 0.22) / 0.68, 0.0, 1.0)
		t0 = t0 * t0 * (3.0 - 2.0 * t0)
		var t1: float = clampf((v1 - 0.22) / 0.68, 0.0, 1.0)
		t1 = t1 * t1 * (3.0 - 2.0 * t1)

		var z0: float = lerpf(torso_z_bias, leg_z_advance, t0)
		var z1: float = lerpf(torso_z_bias, leg_z_advance, t1)

		# In profile the knees project across the screen, beyond the front of the cushion.
		var x0 := lateral_x_bias + leg_x_advance * smoothstep(0.0, 0.32, -y0 + 0.12)
		var x1 := lateral_x_bias + leg_x_advance * smoothstep(0.0, 0.32, -y1 + 0.12)
		var p_tl: Vector3 = Vector3(x0 - half_w, y0, z0)
		var p_tr: Vector3 = Vector3(x0 + half_w, y0, z0)
		var p_bl: Vector3 = Vector3(x1 - half_w, y1, z1)
		var p_br: Vector3 = Vector3(x1 + half_w, y1, z1)

		st.set_normal(flat_n); st.set_uv(Vector2(0.0, v0)); st.add_vertex(p_tl)
		st.set_normal(flat_n); st.set_uv(Vector2(1.0, v0)); st.add_vertex(p_tr)
		st.set_normal(flat_n); st.set_uv(Vector2(1.0, v1)); st.add_vertex(p_br)

		st.set_normal(flat_n); st.set_uv(Vector2(0.0, v0)); st.add_vertex(p_tl)
		st.set_normal(flat_n); st.set_uv(Vector2(1.0, v1)); st.add_vertex(p_br)
		st.set_normal(flat_n); st.set_uv(Vector2(0.0, v1)); st.add_vertex(p_bl)

	return st.commit()


func _uses_sitting_pose() -> bool:
	return state == State.SITTING or (state == State.HOPPING_TO_SEAT and _hop_timer >= _hop_duration * 0.48) \
		or (state == State.HOPPING_TO_STAND and _hop_timer < _hop_duration * 0.52)


func _pose_during_hop(seated_weight: float) -> void:
	_apply_camera_orientation(0.0)
	# Sitting sprites are anchored at the hips. Offset the origin during the
	# whole-frame pose swap so the head follows one smooth arc.
	var shift := (float(_uses_sitting_pose()) - seated_weight) * anchor_sit_hip_m
	sprite_mi.position = sprite_mi.basis.y * snappedf(shift, 1.0 / PIXELS_PER_METER)
	_voxel_seat_weight = clampf(seated_weight, 0.0, 1.0)
	_sync_attachments_transform(0.0)
	_refresh_sprite_texture()
	_sync_voxel_rig(0.0, true)


func is_getting_up() -> bool:
	return state == State.HOPPING_TO_STAND


func is_seated_or_seating() -> bool:
	return state == State.SITTING or state == State.HOPPING_TO_SEAT


func get_pick_aabb() -> AABB:
	## Accurate 3D click volume matching visual body in both standing and seated/napping poses.
	## When seated, extends down to dangling feet/legs and slightly forward along seat_facing_deg
	## so clicking the seated resident's head, torso, or legs reliably hits the actor before the bench.
	var p := current_anchor_pos
	if is_seated_or_seating() or active_activity_posture == "napping":
		var rad := deg_to_rad(seat_facing_deg)
		var fwd := Vector3(sin(rad), 0.0, cos(rad)) * 0.22
		var cx := p.x + fwd.x
		var cz := p.z + fwd.z
		return AABB(Vector3(cx - 0.72, p.y - 0.72, cz - 0.68), Vector3(1.44, 2.54, 1.36))
	return AABB(Vector3(p.x - 0.78, p.y, p.z - 0.62), Vector3(1.56, 2.75, 1.24))


func get_state_name() -> String:
	match state:
		State.STANDING:
			return "standing"
		State.HOPPING_TO_SEAT:
			return "hopping_to_seat"
		State.SITTING:
			return "sitting"
		State.HOPPING_TO_STAND:
			return "hopping_to_stand"
		State.WALKING:
			return "walking"
		State.DRIVEN:
			return "driven"
	return "unknown"


func react_to_light_touch(context_hint: Dictionary = {}) -> Dictionary:
	var now_ms: int = Time.get_ticks_msec()
	if _last_touch_ms > 0 and (now_ms - _last_touch_ms) <= 2200:
		_touch_combo += 1
	else:
		_touch_combo = 1
	_last_touch_ms = now_ms

	var feedback: String = "icon"
	if state == State.STANDING:
		_greet_hop_dur = 0.29 if (_touch_combo >= 3 and _fishing_phase.is_empty()) else 0.24
		trigger_greet_hop()
		feedback = "hop_and_icon"
	else:
		_forced_blink_timer = maxf(_forced_blink_timer, 0.16)

	var chosen_emote: String = "heart"
	var act_kind: String = String(context_hint.get("activity_kind", "")).to_lower()
	var role_kind: String = String(context_hint.get("role", "")).to_lower()
	if _fishing_phase == "biting":
		chosen_emote = "alert"
	elif _fishing_phase in ["waiting", "nibbling", "reeling"]:
		chosen_emote = "think"
	elif equipped_prop_id == "book" or act_kind == "reading":
		chosen_emote = "book" if _touch_combo == 1 else "heart"
	elif equipped_prop_id in ["coffee_cup", "tea_cup", "croissant", "pastry"] or active_activity_posture in ["tea", "cooking"]:
		chosen_emote = "coffee" if _touch_combo == 1 else "happy"
	elif equipped_prop_id == "music_sheet" or role_kind == "musical_stage":
		chosen_emote = "music"
	elif equipped_prop_id in ["watering_can", "flower_bouquet", "apple_fruit"] or active_activity_posture in ["watering", "foraging"]:
		chosen_emote = "leaf"
	elif bool(context_hint.get("is_wet_or_cold", false)):
		chosen_emote = "sweat"
	elif bool(context_hint.get("is_hungry", false)):
		chosen_emote = "coffee"
	elif bool(context_hint.get("is_sleepy", false)):
		chosen_emote = "think"
	elif _touch_combo == 2:
		chosen_emote = "happy"
	elif _touch_combo >= 3:
		chosen_emote = "music" if (_touch_combo % 2 == 1) else "chat"

	show_pixel_bubble(chosen_emote, "", 1.8)
	light_touch_count += 1
	var perception := {
		"seq": light_touch_count,
		"kind": "player_light_touch",
		"char_id": char_id,
		"state": get_state_name(),
		"feedback": feedback,
		"emote": chosen_emote,
		"combo": _touch_combo,
		"ticks_msec": now_ms
	}
	last_touch_perception = perception.duplicate(true)
	recent_perceptions.append(perception)
	if recent_perceptions.size() > 16:
		recent_perceptions.pop_front()
	return last_touch_perception


static func _get_or_build_selection_ring_texture() -> ImageTexture:
	if _selection_ring_tex_cache != null:
		return _selection_ring_tex_cache
	# 24x12 静态 2px 阶梯像素空心椭圆选中环（严格零 #000000）
	var w: int = 24
	var h: int = 12
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(1.0, 1.0, 1.0, 0.0))
	var col_outline := Color("#422A2D")
	var col_ring := Color("#EAC465")
	var col_hi := Color("#FAF4E6")
	for y in range(h):
		for x in range(w):
			# 2px 步进量化坐标呈现手绘像素椭圆阶梯轮廓
			var qx: float = (float((x / 2) * 2) + 1.0) / float(w)
			var qy: float = (float(y) + 0.5) / float(h)
			var dx: float = (qx - 0.5) * 2.0
			var dy: float = (qy - 0.5) * 2.0
			var r2: float = dx * dx + dy * dy
			if r2 > 1.0 or r2 < 0.44:
				continue
			if r2 >= 0.86 or r2 < 0.52:
				img.set_pixel(x, y, col_outline)
			elif y <= 3:
				img.set_pixel(x, y, col_hi)
			else:
				img.set_pixel(x, y, col_ring)
	_selection_ring_tex_cache = ImageTexture.create_from_image(img)
	return _selection_ring_tex_cache


func set_player_selected(selected: bool) -> void:
	is_player_selected = selected
	if selection_ring_mi != null:
		selection_ring_mi.visible = selected
		selection_ring_mi.scale = Vector3.ONE
		selection_ring_mi.rotation = Vector3.ZERO
		_sync_selection_ring_position(0.0)


func _sync_selection_ring_position(hop_y: float = 0.0) -> void:
	if selection_ring_mi == null:
		return
	selection_ring_mi.scale = Vector3.ONE
	selection_ring_mi.rotation = Vector3.ZERO
	if state == State.SITTING:
		var floor_y: float = _compute_occlusion_floor_y()
		selection_ring_mi.position = Vector3(0.0, floor_y - position.y + 0.026, 0.04)
	else:
		selection_ring_mi.position = Vector3(0.0, 0.026 - hop_y * 0.92, 0.04)


func set_activity_posture(
	posture_kind: String,
	target_world_pos: Vector3 = Vector3.ZERO,
	catalog: ValleyCatalog = null
) -> Dictionary:
	var clean: String = posture_kind.strip_edges().to_lower()
	active_activity_posture = clean
	if target_world_pos != Vector3.ZERO and state == State.STANDING:
		face_towards_world_pos(target_world_pos, 10.0)
	if clean.is_empty():
		return {"ok": true, "posture": ""}

	match clean:
		"fishing":
			if catalog != null and held_item_id.is_empty():
				if equipped_prop_id != "fishing_rod":
					equip_handheld_prop(catalog, "fishing_rod")
				set_meta("auto_activity_prop", true)
			set_fishing_motion_phase("casting", target_world_pos, {"catalog": catalog, "show_bubble": true})
		"foraging":
			if catalog != null and held_item_id.is_empty():
				equip_handheld_prop(catalog, "flower_bouquet")
				set_meta("auto_activity_prop", true)
			play_tool_action("pickup_ground", target_world_pos)
			play_foraging_cue()
		"cooking":
			if catalog != null and held_item_id.is_empty():
				equip_handheld_prop(catalog, "croissant")
				set_meta("auto_activity_prop", true)
			play_tool_action("cook_stir", target_world_pos)
			play_cooking_cue("cooking")
		"watering":
			if catalog != null and held_item_id.is_empty():
				equip_handheld_prop(catalog, "watering_can")
				set_meta("auto_activity_prop", true)
			show_pixel_bubble("check", "", 3.6)
		"tea":
			if catalog != null and held_item_id.is_empty():
				equip_handheld_prop(catalog, "tea_cup")
				set_meta("auto_activity_prop", true)
			show_pixel_bubble("coffee", "", 4.2)
		"napping":
			_forced_blink_timer = maxf(_forced_blink_timer, 0.45)
			show_pixel_bubble("think", "", 4.6)
	return {"ok": true, "posture": active_activity_posture}


func clear_activity_posture() -> void:
	active_activity_posture = ""
	set_fishing_motion_phase("ended")
	if state == State.STANDING and sprite_mi != null:
		sprite_mi.position = Vector3.ZERO
	if bool(get_meta("auto_activity_prop", false)) and held_item_id.is_empty():
		unequip_handheld_prop()


func _clear_fishing_trophy() -> void:
	if _fishing_trophy_node != null and is_instance_valid(_fishing_trophy_node):
		_fishing_trophy_node.queue_free()
	_fishing_trophy_node = null
	_fishing_trophy_timer = 0.0
	fishing_trophy_prop_id = ""


func _spawn_fishing_trophy(extra: Dictionary) -> void:
	_clear_fishing_trophy()
	var cat: ValleyCatalog = extra.get("catalog", null) as ValleyCatalog
	if cat == null:
		return
	var spec: Dictionary = extra.get("specimen", {}) as Dictionary if extra.get("specimen", null) is Dictionary else {}
	var sid: String = String(spec.get("species_id", "")).to_lower()
	var pvar: String = String(spec.get("pattern_variant", "")).to_lower()
	var trophy_prop: String = "caught_fish_teal"
	if bool(spec.get("is_rare_variant", false)) or "gold" in sid or "koi" in sid or "gold" in pvar:
		trophy_prop = "caught_fish_gold"
	elif "carp" in sid or "salmon" in sid or "trout" in sid or "coral" in pvar or "red" in pvar:
		trophy_prop = "caught_fish_coral"
	var built: Node3D = _prop_forge().build_handheld_prop_node(cat, trophy_prop, "fabric_coral", prop_hand_side)
	if built != null:
		built.name = "FishingCatchTrophy3D"
		# Attach 3 sparkling golden pixel motes around the caught fish (cached shared mesh/material)
		if _trophy_sparkle_mat == null:
			_trophy_sparkle_mat = StandardMaterial3D.new()
			_trophy_sparkle_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			_trophy_sparkle_mat.albedo_color = Color("#FFF4B8")
		if _trophy_sparkle_mesh == null:
			_trophy_sparkle_mesh = BoxMesh.new()
			_trophy_sparkle_mesh.size = Vector3(0.09, 0.09, 0.09)
		for si in range(3):
			var sp_mi := MeshInstance3D.new()
			sp_mi.name = "TrophySparkle_%d" % si
			sp_mi.mesh = _trophy_sparkle_mesh
			sp_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			sp_mi.material_override = _trophy_sparkle_mat
			var ang: float = float(si) * TAU / 3.0
			sp_mi.position = Vector3(cos(ang) * 0.34, 0.16 + sin(ang) * 0.18, 0.14)
			built.add_child(sp_mi)
		add_child(built)
		_fishing_trophy_node = built
		_fishing_trophy_timer = 1.25
		fishing_trophy_prop_id = trophy_prop


func _face_fishing_water_stance(water_pos: Vector3, hold_sec: float = 14.0) -> void:
	if (state != State.STANDING and not (state == State.DRIVEN and not _driven_moving)) or water_pos == Vector3.ZERO:
		return
	var rel_xz: Vector2 = Vector2(water_pos.x - current_anchor_pos.x, water_pos.z - current_anchor_pos.z)
	if rel_xz.length_squared() < 0.0004:
		return
	var dir_n: Vector2 = rel_xz.normalized()
	# South-shore polish: when casting almost straight North (-Z), turn 35 deg diagonally so rod, line & bobber stay exposed!
	if dir_n.y < -0.78 and absf(dir_n.x) < 0.45:
		var side_sgn: float = float(prop_hand_side) if prop_hand_side != 0 else 1.0
		dir_n = Vector2(0.58 * side_sgn, -0.81).normalized()
	_world_facing_xz = dir_n
	_has_world_facing = true
	_standing_facing_ttl = maxf(0.0, hold_sec)
	_update_standing_facing_from_world()
	_rig_dirty = true
	_sync_attachments_transform(0.0)
	_refresh_sprite_texture()
	if voxel_rig != null:
		_sync_voxel_rig(0.0, false)


func get_fishing_motion_phase() -> String:
	return _fishing_phase


static var _motion_script: Script


static func _tool_motion() -> Script:
	if _motion_script == null:
		_motion_script = load("res://scripts/isle/world/isle_voxel_tool_motion.gd") as Script
	return _motion_script


static func prepare_tool_motion() -> bool:
	# Keep the selector lightweight and compile choreography before the first idle pose.
	var motion := _tool_motion()
	if motion == null or not motion.can_instantiate():
		push_error("Failed to prepare isle_voxel_tool_motion.gd")
		return false
	return true


func play_tool_action(action_kind: String, target_world_pos: Vector3 = Vector3.ZERO, extra: Dictionary = {}) -> bool:
	## Trigger a full-body 3D voxel + handheld tool animation (net swoop, axe chop, shovel dig,
	## rock whack, watering pour + droplets, river vault arc,
	## cliff ladder climb, star wand twirl + sparkles, pinwheel gust, uchiwa fan, lightstick wave,
	## lantern salute, gift sack jingle).
	var norm_k: String = _tool_motion().normalize_kind(action_kind)
	if norm_k.is_empty():
		return false
	if target_world_pos != Vector3.ZERO:
		var base_p: Vector3 = global_position if is_inside_tree() else current_anchor_pos
		var to_t := Vector2(target_world_pos.x - base_p.x, target_world_pos.z - base_p.z)
		if to_t.length_squared() > 0.01:
			_world_facing_xz = to_t.normalized()
			_has_world_facing = true
			_standing_facing_ttl = maxf(_standing_facing_ttl, 1.2)
			_update_standing_facing_from_world()
	_tool_action_kind = norm_k
	last_tool_action_recorded = norm_k
	_tool_action_t = 0.0
	_tool_action_dur = float(extra.get("duration", _tool_motion().duration_for(norm_k)))
	_tool_action_fx_stage = 0
	_tool_action_delta_world = Vector3.ZERO
	_tool_action_target_world = target_world_pos
	if norm_k in ["vault_river", "climb_cliff"]:
		var start_p: Vector3 = extra.get("start_pos", Vector3.ZERO) as Vector3
		var end_p: Vector3 = extra.get("end_pos", current_anchor_pos) as Vector3
		if start_p != Vector3.ZERO:
			_tool_action_delta_world = start_p - end_p
	var arc_iid := String(extra.get("item_id", "")).strip_edges()
	if not arc_iid.is_empty():
		var arc_mode := String(extra.get("arc_mode", ""))
		if arc_mode.is_empty():
			if norm_k in ["pickup_ground", "pluck_harvest", "pickup_surface"]:
				arc_mode = "pickup"
			elif norm_k in ["place_item", "drop_item"]:
				arc_mode = "drop"
			elif norm_k == "eat_item":
				arc_mode = "eat"
		if not arc_mode.is_empty():
			var def_delay := 0.22 if norm_k == "pluck_harvest" else (0.14 if norm_k == "pickup_ground" else 0.11)
			var extra_arc := extra.duplicate()
			if not extra_arc.has("delay"):
				extra_arc["delay"] = def_delay
			if not extra_arc.has("pluck_jiggle"):
				extra_arc["pluck_jiggle"] = (norm_k == "pluck_harvest")
			play_item_transfer_arc(arc_iid, target_world_pos, target_world_pos, arc_mode, extra_arc)
	if voxel_rig != null:
		_sync_voxel_rig(0.0, false)
	return true


func play_item_transfer_arc(
	item_id: String,
	from_world: Vector3,
	to_world: Vector3 = Vector3.ZERO,
	mode: String = "pickup",
	extra: Dictionary = {}
) -> bool:
	## Spawns a tactile 3D miniature item arc synced to character hand contact (ground/counter -> pocket,
	## pocket -> drop/place tile, or held at mouth during nibbling). Works outdoors & inside cutaway rooms!
	var clean_iid := item_id.strip_edges()
	if clean_iid.is_empty():
		return false
	var clean_mode := mode.strip_edges().to_lower()
	var base_p: Vector3 = global_position if is_inside_tree() else current_anchor_pos
	var yaw_f: float = voxel_rig.rotation.y if voxel_rig != null else deg_to_rad(cam_yaw_deg)
	var fwd_v := Vector3(sin(yaw_f), 0.0, cos(yaw_f))
	var start_w := from_world if from_world != Vector3.ZERO else (base_p + fwd_v * 0.58 + Vector3(0.0, 0.18, 0.0))
	var end_w := to_world if to_world != Vector3.ZERO else (base_p + fwd_v * 0.62 + Vector3(0.0, 0.18, 0.0))
	last_item_arc_info = {
		"item_id": clean_iid,
		"mode": clean_mode,
		"from_world": start_w,
		"to_world": end_w,
	}
	if DisplayServer.get_name() == "headless" and not bool(extra.get("allow_headless_fx", false)):
		return true
	var forge: Variant = _item_model_forge()
	if forge == null:
		return false
	var db_ref: Variant = extra.get("db", null)
	var cat_ref: Variant = extra.get("catalog", null)
	var var_s := String(extra.get("variant", ""))
	var meta_d: Dictionary = extra.get("meta", {}) as Dictionary if (extra.get("meta") is Dictionary) else {}
	var node: Node3D = forge.build_item_model(clean_iid, db_ref, cat_ref, var_s, meta_d)
	if node == null:
		return false
	var fx_r := _ensure_tool_fx_root()
	fx_r.add_child(node)
	var base_sc := float(extra.get("scale", 0.54 if clean_mode == "eat" else 0.68))
	var delay_s := float(extra.get("delay", 0.14 if clean_mode == "pickup" else 0.04))
	var dur_s := float(extra.get("arc_dur", 0.56 if clean_mode == "eat" else 0.30))
	var start_local := fx_r.to_local(start_w) if fx_r.is_inside_tree() else (start_w - base_p)
	var end_local := fx_r.to_local(end_w) if fx_r.is_inside_tree() else (end_w - base_p)
	if clean_mode == "eat":
		node.position = Vector3(0.0, 0.64, 0.0) + fwd_v * 0.36
		node.scale = Vector3.ONE * (base_sc * 0.35)
	elif clean_mode in ["drop", "place"]:
		node.position = Vector3(0.0, 0.46, 0.0) + fwd_v * 0.20
		node.scale = Vector3.ONE * (base_sc * 0.32)
	else:
		node.position = start_local
		node.scale = Vector3.ONE * base_sc
	_item_transfer_arcs.append({
		"node": node,
		"mode": clean_mode,
		"start_world": start_w,
		"end_world": end_w,
		"start_local": start_local,
		"end_local": end_local,
		"base_scale": base_sc,
		"delay": maxf(0.0, delay_s),
		"dur": maxf(0.10, dur_s),
		"age": 0.0,
		"pluck_jiggle": bool(extra.get("pluck_jiggle", false)),
	})
	return true


func look_at_curiosity(world_pos: Vector3, duration_s: float = 3.2, happy_squint: bool = false) -> void:
	if not world_pos.is_finite():
		return
	_gaze_target_world = world_pos
	_gaze_ttl = maxf(0.25, duration_s)
	_gaze_happy_squint = happy_squint


func clear_curiosity_gaze() -> void:
	_gaze_target_world = Vector3.INF
	_gaze_ttl = 0.0
	_gaze_happy_squint = false


func has_curiosity_gaze() -> bool:
	return _gaze_ttl > 0.0 and _gaze_target_world.is_finite()


func is_tool_action_active() -> bool:
	return not _tool_action_kind.is_empty() and _tool_action_t < _tool_action_dur


func get_tool_action_kind() -> String:
	return _tool_action_kind if is_tool_action_active() else ""


func _ensure_tool_fx_root() -> Node3D:
	if _tool_fx_root == null or not is_instance_valid(_tool_fx_root):
		_tool_fx_root = Node3D.new()
		_tool_fx_root.name = "ToolActionFxRoot"
		add_child(_tool_fx_root)
	return _tool_fx_root


func _resolve_tool_fx_local_origin() -> Vector3:
	if _tool_motion().is_bare_hand_action(_tool_action_kind):
		var yaw_b: float = voxel_rig.rotation.y if voxel_rig != null else deg_to_rad(cam_yaw_deg)
		var fwd_b := Vector3(sin(yaw_b), 0.0, cos(yaw_b))
		if _tool_action_target_world != Vector3.ZERO:
			var base_p: Vector3 = global_position if is_inside_tree() else current_anchor_pos
			var rel := _tool_action_target_world - base_p
			var dist_xz := Vector2(rel.x, rel.z).length()
			if dist_xz <= 1.85:
				var cl_xz := Vector2(rel.x, rel.z).limit_length(0.95)
				var h_y := 0.14 if _tool_action_kind in ["pickup_ground", "pluck_harvest", "place_item", "drop_item"] else 0.56
				return Vector3(cl_xz.x, h_y, cl_xz.y)
		if _tool_action_kind in ["pickup_ground", "pluck_harvest", "place_item", "drop_item"]:
			return fwd_b * 0.56 + Vector3(0.0, 0.16, 0.0)
		elif _tool_action_kind == "eat_item":
			return fwd_b * 0.36 + Vector3(0.0, 0.64, 0.0)
		return fwd_b * 0.52 + Vector3(0.0, 0.56, 0.0)
	if equipped_prop_node != null and is_instance_valid(equipped_prop_node):
		for aname in ["SpoutTipAnchor", "ForkTipAnchor", "StarTipAnchor", "RodTipAnchor"]:
			var an := equipped_prop_node.get_node_or_null(aname) as Node3D
			if an != null:
				return prop_socket.transform * an.position
		return prop_socket.position + Vector3(0.0, 0.35, 0.0)
	return Vector3(0.0, 1.15, 0.0)


func _tick_item_transfer_arcs(delta: float, fwd_v: Vector3) -> void:
	if _item_transfer_arcs.is_empty():
		return
	var fx_r := _ensure_tool_fx_root()
	var base_p: Vector3 = global_position if is_inside_tree() else current_anchor_pos
	var chest_local := Vector3(0.0, 0.46, 0.0) + fwd_v * 0.20
	var mouth_local := Vector3(0.0, 0.64, 0.0) + fwd_v * 0.36
	var i := _item_transfer_arcs.size() - 1
	while i >= 0:
		var arc := _item_transfer_arcs[i]
		var nd := arc.get("node", null) as Node3D
		var age := float(arc.get("age", 0.0)) + delta
		var delay_s := float(arc.get("delay", 0.0))
		var dur_s := float(arc.get("dur", 0.30))
		if nd == null or not is_instance_valid(nd) or age >= delay_s + dur_s:
			if nd != null and is_instance_valid(nd):
				nd.queue_free()
			_item_transfer_arcs.remove_at(i)
		else:
			arc["age"] = age
			var mode_a := String(arc.get("mode", "pickup"))
			var base_sc := float(arc.get("base_scale", 0.68))
			var st_w: Vector3 = arc.get("start_world", base_p) as Vector3
			var en_w: Vector3 = arc.get("end_world", base_p) as Vector3
			var st_loc := fx_r.to_local(st_w) if fx_r.is_inside_tree() else (st_w - base_p)
			var en_loc := fx_r.to_local(en_w) if fx_r.is_inside_tree() else (en_w - base_p)
			if age < delay_s:
				var pre_u := age / maxf(delay_s, 0.001)
				if mode_a == "eat":
					nd.position = mouth_local
					nd.scale = Vector3.ONE * lerpf(base_sc * 0.35, base_sc, pre_u)
				else:
					var jig := Vector3.ZERO
					if bool(arc.get("pluck_jiggle", false)) and pre_u > 0.38:
						jig = Vector3(sin(age * 54.0) * 0.035, pre_u * 0.06, cos(age * 48.0) * 0.035)
					nd.position = (chest_local if mode_a in ["drop", "place"] else st_loc) + jig
			elif mode_a == "eat":
				var f_e := clampf((age - delay_s) / dur_s, 0.0, 1.0)
				var nib := absf(sin(f_e * PI * 3.0)) * 0.05
				nd.position = mouth_local + Vector3(0.0, nib, 0.0)
				var sc_e := base_sc * (1.0 - clampf((f_e - 0.55) / 0.45, 0.0, 1.0) * 0.88)
				nd.scale = Vector3.ONE * maxf(sc_e, 0.05)
			else:
				var f := clampf((age - delay_s) / dur_s, 0.0, 1.0)
				var sm := f * f * (3.0 - 2.0 * f)
				if mode_a in ["drop", "place"]:
					var pos_d := chest_local.lerp(en_loc, sm)
					pos_d.y += sin(f * PI) * 0.38
					nd.position = pos_d
					nd.scale = Vector3.ONE * lerpf(base_sc * 0.35, base_sc, clampf(f * 1.8, 0.0, 1.0))
				else:
					var pos_p := st_loc.lerp(chest_local, sm)
					pos_p.y += sin(f * PI) * 0.46
					nd.position = pos_p
					var tuck_f := 1.0 - clampf((f - 0.68) / 0.32, 0.0, 1.0) * 0.82
					nd.scale = Vector3.ONE * maxf(base_sc * tuck_f, 0.06)
				if not nd.has_meta("critter_2d_billboard"):
					nd.rotation.y += delta * 6.4
		i -= 1


func _tick_tool_action_and_fx(delta: float) -> void:
	# Always tick continuous pinwheel breeze rotation (gentle idle, brisk when moving or blowing!)
	if equipped_prop_id == "pinwheel" and equipped_prop_node != null and is_instance_valid(equipped_prop_node):
		var rotor := equipped_prop_node.get_node_or_null("PinwheelBlades") as Node3D
		if rotor != null:
			var spin_spd := 2.4
			if _tool_action_kind == "pinwheel" and _tool_action_t < _tool_action_dur:
				spin_spd = 22.0 * sin(clampf(_tool_action_t / maxf(_tool_action_dur, 0.01), 0.0, 1.0) * PI) + 5.0
			elif _voxel_moving_now:
				spin_spd = 12.5
			_pinwheel_spin_rad = wrapf(_pinwheel_spin_rad + delta * spin_spd, 0.0, TAU)
			rotor.rotation.z = _pinwheel_spin_rad

	var yaw_f: float = voxel_rig.rotation.y if voxel_rig != null else deg_to_rad(cam_yaw_deg)
	var fwd_v := Vector3(sin(yaw_f), 0.0, cos(yaw_f))
	if not _tool_fx_pool.is_empty():
		_tool_motion().tick_micro_fx(_tool_fx_pool, delta)
	_tick_item_transfer_arcs(delta, fwd_v)
	if _tool_action_kind.is_empty():
		return
	_tool_action_t += delta
	var u: float = clampf(_tool_action_t / maxf(_tool_action_dur, 0.01), 0.0, 1.0)
	var nf: Color = voxel_rig.get_night_ambient_floor() if voxel_rig != null else Color(0.95, 0.95, 0.98, 1.0)

	# Timed crisp 3D voxel micro-VFX bursts synced to exact swing/pour/scoop/tap frames!
	var allow_vfx := DisplayServer.get_name() != "headless"
	if _tool_action_kind == "water_can":
		var stage_want := 0
		if u >= 0.22 and u <= 0.78:
			stage_want = 1 + int(floor((u - 0.22) / 0.14))
		if stage_want > _tool_action_fx_stage and allow_vfx:
			_tool_action_fx_stage = stage_want
			_tool_motion().spawn_micro_fx(_ensure_tool_fx_root(), _tool_fx_pool, "water_can", _resolve_tool_fx_local_origin(), fwd_v, nf)
	elif _tool_action_kind in ["shake_tree", "craft_work", "cook_stir", "eat_item", "sip_drink", "hum_sway", "warm_hands", "play_instrument", "sketch_paint", "floor_roll", "food_bliss_spin", "sync_happy_dance"]:
		var stage_multi := 0
		if u >= 0.18 and u <= 0.80:
			stage_multi = 1 + int(floor((u - 0.18) / 0.21))
		if stage_multi > _tool_action_fx_stage and allow_vfx:
			_tool_action_fx_stage = stage_multi
			_tool_motion().spawn_micro_fx(_ensure_tool_fx_root(), _tool_fx_pool, _tool_action_kind, _resolve_tool_fx_local_origin(), fwd_v, nf)
	elif _tool_action_kind == "star_wand":
		if u >= 0.18 and _tool_action_fx_stage == 0 and allow_vfx:
			_tool_action_fx_stage = 1
			_tool_motion().spawn_micro_fx(_ensure_tool_fx_root(), _tool_fx_pool, "star_wand", _resolve_tool_fx_local_origin(), fwd_v, nf)
	elif _tool_action_kind in ["swing_net", "chop_axe", "hit_rock", "dig_shovel", "uchiwa_fan", "gift_sack"]:
		var trigger_u := 0.36 if _tool_action_kind in ["swing_net", "uchiwa_fan", "gift_sack"] else 0.44
		if u >= trigger_u and _tool_action_fx_stage == 0 and allow_vfx:
			_tool_action_fx_stage = 1
			_tool_motion().spawn_micro_fx(_ensure_tool_fx_root(), _tool_fx_pool, _tool_action_kind, _resolve_tool_fx_local_origin(), fwd_v, nf)
	elif _tool_action_kind in ["pickup_ground", "pluck_harvest", "pickup_surface", "place_item", "drop_item", "interact_touch", "present_item", "stretch_yawn", "admire_mirror", "sky_gaze_wish", "fourth_wall_wave", "camera_shy_blush", "chin_think_eureka", "cute_sneeze_hiccup", "window_peek", "rps_win"]:
		var trig_b := 0.60 if _tool_action_kind == "chin_think_eureka" else (0.50 if _tool_action_kind == "cute_sneeze_hiccup" else (0.45 if _tool_action_kind == "pluck_harvest" else (0.42 if _tool_action_kind in ["place_item", "drop_item"] else 0.28)))
		if u >= trig_b and _tool_action_fx_stage == 0 and allow_vfx:
			_tool_action_fx_stage = 1
			_tool_motion().spawn_micro_fx(_ensure_tool_fx_root(), _tool_fx_pool, _tool_action_kind, _resolve_tool_fx_local_origin(), fwd_v, nf)

	if _tool_action_t >= _tool_action_dur:
		_tool_action_kind = ""
		_tool_action_t = 0.0
		_tool_action_dur = 0.0
		_tool_action_fx_stage = 0
		_tool_action_delta_world = Vector3.ZERO
		_tool_action_target_world = Vector3.ZERO
		if prop_socket != null:
			prop_socket.scale = Vector3.ONE
			prop_socket.visible = true


func get_fishing_rod_tip_world_pos(fallback_wp: Vector3 = Vector3.ZERO) -> Vector3:
	if equipped_prop_id.begins_with("fishing_rod") and equipped_prop_node != null and is_instance_valid(equipped_prop_node):
		var tip_n: Node3D = equipped_prop_node.get_node_or_null("RodTipAnchor") as Node3D
		if tip_n != null and tip_n.is_inside_tree():
			return tip_n.global_position
	var base_p: Vector3 = global_position if is_inside_tree() else current_anchor_pos
	var dir_w: Vector3 = fallback_wp - base_p
	dir_w.y = 0.0
	var fwd: Vector3 = dir_w.normalized() if dir_w.length_squared() > 0.01 else Vector3.FORWARD
	return base_p + fwd * 1.18 + Vector3(0.0, 1.56, 0.0)


func set_fishing_motion_phase(phase: String, water_world_pos: Vector3 = Vector3.ZERO, extra: Dictionary = {}) -> void:
	var ph: String = phase.strip_edges().to_lower()
	if water_world_pos != Vector3.ZERO:
		_fishing_water_pos = water_world_pos
	if ph in ["", "ended", "cancelled", "done"]:
		if _fishing_phase.is_empty() and _fishing_trophy_timer <= 0.0 and _fishing_celebrate_timer <= 0.0:
			return
		# Soft idle sync ("") from world-props polling must not cut off a just-triggered catch/escape cue!
		if ph.is_empty() and _fishing_phase in ["landed", "escaped"]:
			var hold_dur: float = 1.25 if _fishing_phase == "landed" else 0.72
			if _fishing_phase_t < hold_dur or _fishing_trophy_timer > 0.0:
				return
		_fishing_phase = ""
		_fishing_phase_t = 0.0
		_fishing_pulse_timer = 0.0
		_fishing_bite_hop_timer = 0.0
		_fishing_celebrate_timer = 0.0
		_clear_fishing_trophy()
		if equipped_prop_node != null and is_instance_valid(equipped_prop_node):
			var il_idle: Node3D = equipped_prop_node.get_node_or_null("IdleLure") as Node3D
			if il_idle != null:
				il_idle.visible = true
		_rig_dirty = true
		_sync_attachments_transform(0.0)
		if voxel_rig != null:
			_sync_voxel_rig(0.0, false)
		return

	var can_face_stance: bool = (state == State.STANDING) or (state == State.DRIVEN and not _driven_moving)
	if ph == "charging":
		_tool_action_kind = ""
		_tool_action_t = 0.0
		_tool_action_dur = 0.0
		_clear_fishing_trophy()
		_fishing_charge_ratio = clampf(float(extra.get("charge", _fishing_charge_ratio)), 0.0, 1.0)
		if _fishing_phase != "charging":
			_fishing_phase = "charging"
			_fishing_phase_t = 0.0
		if _fishing_water_pos != Vector3.ZERO and can_face_stance:
			_face_fishing_water_stance(_fishing_water_pos, 18.0)
		_rig_dirty = true
		_sync_attachments_transform(0.0)
		_refresh_sprite_texture()
		if voxel_rig != null:
			_sync_voxel_rig(0.0, false)
		return

	if ph == "nibble_pulse":
		_tool_action_kind = ""
		_tool_action_t = 0.0
		_tool_action_dur = 0.0
		if _fishing_phase != "nibbling":
			_fishing_phase = "nibbling"
			_fishing_phase_t = 0.0
		_fishing_pulse_timer = 0.38
		if _fishing_water_pos != Vector3.ZERO and can_face_stance:
			_face_fishing_water_stance(_fishing_water_pos, 14.0)
		_rig_dirty = true
		_sync_attachments_transform(0.0)
		if voxel_rig != null:
			_sync_voxel_rig(0.0, false)
		return

	# Let an active 0.60s casting backswing + whip finish smoothly before entering "waiting".
	if ph == "waiting" and _fishing_phase == "casting" and _fishing_phase_t < 0.60:
		return
	# Idempotent guard: repeated polling of the same active phase must not reset _fishing_phase_t!
	if ph == _fishing_phase:
		return

	_tool_action_kind = ""
	_tool_action_t = 0.0
	_tool_action_dur = 0.0
	_tool_action_fx_stage = 0
	_tool_action_delta_world = Vector3.ZERO
	_tool_action_target_world = Vector3.ZERO
	if prop_socket != null:
		prop_socket.scale = Vector3.ONE
		prop_socket.visible = true
	_fishing_phase = ph
	_fishing_phase_t = 0.0
	match ph:
		"casting":
			_clear_fishing_trophy()
			_fishing_pulse_timer = 0.0
		"waiting":
			_fishing_pulse_timer = 0.0
		"nibbling":
			_fishing_pulse_timer = 0.38
		"biting":
			_clear_fishing_trophy()
			_fishing_bite_hop_timer = 0.22
		"reeling":
			_clear_fishing_trophy()
		"landed":
			_fishing_celebrate_timer = 0.56
			_spawn_fishing_trophy(extra)
			if can_face_stance:
				var yaw_r: float = deg_to_rad(cam_yaw_deg)
				_world_facing_xz = Vector2(sin(yaw_r), cos(yaw_r))
				_has_world_facing = true
				_update_standing_facing_from_world()
		"escaped":
			_clear_fishing_trophy()

	if ph != "landed" and _fishing_water_pos != Vector3.ZERO and can_face_stance and _fishing_trophy_timer <= 0.0:
		_face_fishing_water_stance(_fishing_water_pos, 16.0)
	if bool(extra.get("show_bubble", false)):
		play_fishing_cue(ph)
	_rig_dirty = true
	_sync_attachments_transform(0.0)
	_refresh_sprite_texture()
	if voxel_rig != null:
		_sync_voxel_rig(0.0, false)


func play_fishing_cue(phase: String) -> void:
	match phase.strip_edges().to_lower():
		"casting", "waiting":
			show_pixel_bubble("think", "", 3.2)
		"nibbling":
			show_pixel_bubble("question", "", 2.0)
		"biting":
			show_pixel_bubble("alert", "", 2.4)
		"landed":
			if state == State.STANDING:
				trigger_greet_hop()
			show_pixel_bubble("happy", "", 3.6)
		"escaped":
			show_pixel_bubble("sweat", "", 2.6)
		_:
			show_pixel_bubble("think", "", 2.8)


func play_foraging_cue() -> void:
	if state == State.STANDING:
		trigger_greet_hop()
	show_pixel_bubble("happy", "", 3.0)


func play_cooking_cue(stage: String = "cooking") -> void:
	match stage.strip_edges().to_lower():
		"done", "finished", "served":
			if state == State.STANDING:
				trigger_greet_hop()
			show_pixel_bubble("happy", "", 3.8)
		_:
			show_pixel_bubble("coffee", "", 4.0)


static func _split_speech_pages(raw_text: String, max_chars: int = 12) -> Array[String]:
	var clean := raw_text.strip_edges()
	var pages: Array[String] = []
	if clean.is_empty():
		return pages
	if clean.length() <= max_chars:
		pages.append(clean)
		return pages
	var pos := 0
	var total := clean.length()
	var break_chars := "，。！？；、,.!?; "
	while pos < total and pages.size() < 4:
		if total - pos <= max_chars:
			pages.append(clean.substr(pos).strip_edges())
			break
		var cut := max_chars
		for back in range(max_chars, maxi(5, max_chars - 5), -1):
			var ch := clean.substr(pos + back - 1, 1)
			if ch in break_chars:
				cut = back
				break
		pages.append(clean.substr(pos, cut).strip_edges())
		pos += cut
	return pages


func _build_bubble_meta_lightweight(emote_id: String, text_str: String, style_tone: String) -> Dictionary:
	var pf: Variant = _prop_forge()
	var raw_emote: String = emote_id.strip_edges().to_lower()
	var is_wish: bool = raw_emote.begins_with("wish:")
	var clean_emote: String = raw_emote.substr(5).strip_edges() if is_wish else raw_emote
	if clean_emote in ["sparkle", "joy"]:
		clean_emote = "star" if is_wish else "happy"
	elif clean_emote in ["tea", "cup"]:
		clean_emote = "coffee"
	elif clean_emote in ["water", "garden"]:
		clean_emote = "flower"
	elif clean_emote == "star" and not is_wish and not pf.EMOTE_ICONS_11X11.has("star"):
		clean_emote = "happy"
	var has_icon: bool = pf.EMOTE_ICONS_11X11.has(clean_emote)
	var clean_text: String = text_str.strip_edges()
	if clean_text.length() > 12:
		clean_text = clean_text.substr(0, 12)
	if not has_icon and clean_text.is_empty():
		clean_emote = "star" if is_wish else "happy"
		has_icon = true
	var chosen_style: String = String(pf.infer_style_for_emote(clean_emote, style_tone))
	var stored_em: String = raw_emote if is_wish else clean_emote
	var approx_w: int = (11 if has_icon else 0) + (clean_text.length() * 8) + (14 if is_wish else 10)
	return {
		"emote": stored_em,
		"kind": "wish" if is_wish else "speech",
		"text": "" if is_wish else clean_text,
		"style": chosen_style,
		"width_px": maxi(21, approx_w),
		"height_px": 21,
	}


func _apply_bubble_visual_and_info(emote_id: String, page_text: String, full_text: String, page_dur: float, style_tone: String) -> Dictionary:
	var raw_em_l: String = emote_id.strip_edges().to_lower()
	var is_wish_em: bool = raw_em_l.begins_with("wish:")
	var stored_em: String
	var shown_text: String
	var chosen_style: String
	var width_px: int
	var height_px: int

	if hud_bubble_delegate:
		var meta: Dictionary = _build_bubble_meta_lightweight(emote_id, page_text, style_tone)
		stored_em = String(meta["emote"])
		shown_text = String(meta["text"])
		chosen_style = String(meta["style"])
		width_px = int(meta["width_px"])
		height_px = int(meta["height_px"])
		if bubble_mi != null:
			bubble_mi.mesh = null
			bubble_mi.scale = Vector3.ONE
			bubble_mi.visible = true
		if bubble_mat != null:
			bubble_mat.set_shader_parameter("bubble_tex", null)
			bubble_mat.set_shader_parameter("opacity", 0.0)
	else:
		var built: Dictionary = _prop_forge().build_bubble_texture(emote_id, page_text, style_tone)
		var tex: Texture2D = built["texture"]
		width_px = int(built["width_px"])
		height_px = int(built["height_px"])
		stored_em = raw_em_l if is_wish_em else String(built["emote"])
		shown_text = "" if is_wish_em else String(built["text"])
		chosen_style = String(built["style"])
		if bubble_mi != null:
			var w_m: float = float(width_px) / PIXELS_PER_METER
			var h_m: float = float(height_px) / PIXELS_PER_METER
			var qm: QuadMesh = bubble_mi.mesh as QuadMesh
			if qm == null:
				qm = QuadMesh.new()
				bubble_mi.mesh = qm
			qm.size = Vector2(w_m, h_m)
			qm.center_offset = Vector3(0.0, h_m * 0.5, 0.0)
			bubble_mi.scale = Vector3.ONE
			bubble_mi.visible = true
		if bubble_mat != null:
			bubble_mat.set_shader_parameter("bubble_tex", tex)
			bubble_mat.set_shader_parameter("opacity", 1.0)

	_bubble_ttl = maxf(page_dur, 0.0)
	active_bubble_info = {
		"emote": stored_em,
		"kind": "wish" if is_wish_em else "speech",
		"text": shown_text,
		"full_text": "" if is_wish_em else full_text,
		"page_index": _bubble_page_idx,
		"page_count": maxi(1, _bubble_pages.size()),
		"style": chosen_style,
		"width_px": width_px,
		"height_px": height_px,
	}
	_sync_attachments_transform(0.0)
	emit_signal("bubble_changed", char_id, stored_em, shown_text, true)
	return active_bubble_info.duplicate(true)


func _apply_bubble_page(emote_id: String, page_text: String, full_text: String, page_dur: float, style_tone: String) -> Dictionary:
	return _apply_bubble_visual_and_info(emote_id, page_text, full_text, page_dur, style_tone)


func show_pixel_bubble(emote_id: String, text_str: String = "", duration_s: float = 5.5, style_tone: String = "") -> Dictionary:
	return _display_bubble(emote_id, "" if symbol_only_reactions else text_str, duration_s, style_tone)


func show_dialogue_bubble(text: String, duration_s: float) -> Dictionary:
	return _display_bubble("chat", text, duration_s, "")


func _display_bubble(emote_id: String, text_str: String, duration_s: float, style_tone: String) -> Dictionary:
	var clean_full := text_str.strip_edges()
	_bubble_pages = _split_speech_pages(clean_full, 12)
	_bubble_page_idx = 0
	_bubble_permanent = (duration_s <= 0.0)
	if _bubble_pages.size() > 1 and not _bubble_permanent:
		_bubble_page_dur = clampf(duration_s / float(_bubble_pages.size()), 2.1, 3.2)
		return _apply_bubble_visual_and_info(emote_id, _bubble_pages[0], clean_full, _bubble_page_dur, style_tone)
	_bubble_pages.clear()
	return _apply_bubble_visual_and_info(emote_id, text_str, clean_full, duration_s, style_tone)


func clear_pixel_bubble() -> void:
	var was_active: bool = not active_bubble_info.is_empty() or (bubble_mi != null and bubble_mi.visible)
	if bubble_mi != null:
		bubble_mi.visible = false
		bubble_mi.mesh = null
	if bubble_mat != null:
		bubble_mat.set_shader_parameter("bubble_tex", null)
	_bubble_ttl = 0.0
	_bubble_permanent = false
	_bubble_pages.clear()
	_bubble_page_idx = 0
	if not was_active:
		return
	var prev_e: String = String(active_bubble_info.get("emote", ""))
	var prev_t: String = String(active_bubble_info.get("text", ""))
	active_bubble_info.clear()
	emit_signal("bubble_changed", char_id, prev_e, prev_t, false)


func set_bubble_ambient_tint(tint: Color) -> void:
	if bubble_mat != null:
		bubble_mat.set_shader_parameter("ambient_tint", tint)


func set_hud_bubble_delegate(enabled: bool) -> void:
	var changed: bool = (hud_bubble_delegate != enabled)
	hud_bubble_delegate = enabled
	refresh_bubble_delegate_opacity()
	if not changed:
		return
	if enabled:
		if bubble_mi != null:
			bubble_mi.mesh = null
		if bubble_mat != null:
			bubble_mat.set_shader_parameter("bubble_tex", null)
	elif bubble_mi != null and bubble_mi.visible and bubble_mi.mesh == null and not active_bubble_info.is_empty():
		var built: Dictionary = _prop_forge().build_bubble_texture(
			String(active_bubble_info.get("emote", "")),
			String(active_bubble_info.get("text", "")),
			String(active_bubble_info.get("style", ""))
		)
		var w_px: int = int(built["width_px"])
		var h_px: int = int(built["height_px"])
		var qm := QuadMesh.new()
		qm.size = Vector2(float(w_px) / PIXELS_PER_METER, float(h_px) / PIXELS_PER_METER)
		qm.center_offset = Vector3(0.0, qm.size.y * 0.5, 0.0)
		bubble_mi.mesh = qm
		active_bubble_info["width_px"] = w_px
		active_bubble_info["height_px"] = h_px
		if bubble_mat != null:
			bubble_mat.set_shader_parameter("bubble_tex", built["texture"])


func refresh_bubble_delegate_opacity() -> void:
	if bubble_mat != null:
		bubble_mat.set_shader_parameter("opacity", 0.0 if hud_bubble_delegate else 1.0)


func equip_handheld_prop(catalog: ValleyCatalog, prop_id: String, hand_side_override: int = 0, paint_ramp: String = "") -> Dictionary:
	var clean_id: String = prop_id.strip_edges().to_lower()
	if clean_id.is_empty() or clean_id == "none":
		unequip_handheld_prop()
		return {"ok": true, "char_id": char_id, "equipped_prop": ""}

	var target_hand_side: int = prop_hand_side
	if hand_side_override != 0:
		target_hand_side = 1 if hand_side_override > 0 else -1

	var cloth: String = "fabric_coral"
	if clean_id in ["umbrella", "rain_umbrella"]:
		cloth = umbrella_ramp if not umbrella_ramp.is_empty() else "fabric_coral"
		if catalog != null and not catalog.ramp_rows.is_empty() and not catalog.ramp_rows.has(cloth):
			cloth = "fabric_coral"
	var built_node: Node3D = _prop_forge().build_handheld_prop_node(catalog, clean_id, cloth, target_hand_side, paint_ramp)
	if built_node == null:
		return {"ok": false, "char_id": char_id, "msg": "Failed to build prop: " + clean_id}

	var switching_prop: bool = (clean_id != equipped_prop_id)
	unequip_handheld_prop(false)
	if switching_prop:
		_tool_action_kind = ""
		_tool_action_t = 0.0
		_tool_action_dur = 0.0
		_tool_action_fx_stage = 0
		_tool_action_delta_world = Vector3.ZERO
		_tool_action_target_world = Vector3.ZERO
	if prop_socket != null:
		prop_socket.scale = Vector3.ONE
		prop_socket.visible = true
	prop_hand_side = target_hand_side
	equipped_prop_id = clean_id
	held_item_id = ""
	equipped_prop_paint_ramp = paint_ramp
	equipped_prop_node = built_node
	set_meta("auto_rain_umbrella", false)
	set_meta("auto_activity_prop", false)
	if prop_socket != null:
		prop_socket.add_child(equipped_prop_node)
	_rig_dirty = true
	if voxel_rig != null:
		_sync_voxel_rig(0.0, true)
	_sync_attachments_transform(0.0)
	emit_signal("prop_changed", char_id, equipped_prop_id)
	return {"ok": true, "char_id": char_id, "equipped_prop": equipped_prop_id}


func equip_held_item(catalog: ValleyCatalog, p_item_id: String, prop_id: String, hand_side_override: int = 0) -> Dictionary:
	var res: Dictionary = equip_handheld_prop(catalog, prop_id, hand_side_override)
	if bool(res.get("ok", false)):
		held_item_id = p_item_id.strip_edges()
		res["held_item_id"] = held_item_id
	return res


func unequip_handheld_prop(emit_ev: bool = true) -> void:
	if equipped_prop_node != null and is_instance_valid(equipped_prop_node):
		if equipped_prop_node.is_inside_tree():
			equipped_prop_node.queue_free()
		else:
			if equipped_prop_node.get_parent() != null:
				equipped_prop_node.get_parent().remove_child(equipped_prop_node)
			equipped_prop_node.free()
	equipped_prop_node = null
	var had_prop: bool = not equipped_prop_id.is_empty() or not held_item_id.is_empty()
	equipped_prop_id = ""
	held_item_id = ""
	equipped_prop_paint_ramp = ""
	set_meta("auto_rain_umbrella", false)
	set_meta("auto_activity_prop", false)
	if is_instance_valid(prop_socket):
		prop_socket.transform = Transform3D.IDENTITY
	_rig_dirty = true
	if emit_ev and voxel_rig != null:
		_sync_voxel_rig(0.0, true)
	if emit_ev and had_prop:
		emit_signal("prop_changed", char_id, "")


func get_bubble_anchor_info() -> Dictionary:
	## Authoritative world-space bubble anchor & face guard bounds across ALL poses
	## (standing, seated, umbrella-held, AND lying horizontally on a bed!).
	var base_w := global_position if is_inside_tree() else current_anchor_pos
	var resting_bed := bool(get_meta("resting_on_bed", false)) and (active_activity_posture == "napping" or _uses_sitting_pose())
	var has_umb := equipped_prop_id in ["umbrella", "rain_umbrella"]
	if voxel_rig != null and is_instance_valid(voxel_rig) and voxel_rig.visible and voxel_rig.head_pivot != null and voxel_rig.is_inside_tree():
		var u_v: float = voxel_rig.U
		var lie_b: float = clampf(float(voxel_rig.get("_game_lie_blend")), 0.0, 1.0)
		var is_lying: bool = resting_bed or lie_b > 0.45
		var head_ctr_w: Vector3 = voxel_rig.head_pivot.to_global(Vector3(0.0, 4.0 * u_v, 0.0))
		if is_lying:
			var sc_y: float = absf(voxel_rig.scale.y)
			var head_r_y: float = maxf(0.32, 4.4 * u_v * sc_y)
			var face_top_l := head_ctr_w + Vector3(0.0, head_r_y, 0.0)
			var face_bot_l := head_ctr_w + Vector3(0.0, -head_r_y * 0.65, 0.0)
			return {
				"anchor_world": face_top_l + Vector3(0.0, 0.24, 0.0),
				"face_top_world": face_top_l,
				"face_bot_world": face_bot_l,
				"is_lying": true,
				"has_umbrella": false,
			}
		var crown_u := 8.4
		if voxel_rig.book != null:
			var hat_id := int(voxel_rig.book.settings.get("hat", 0))
			if hat_id in [7, 10, 15, 16]:
				crown_u += 4.2
			elif hat_id > 0:
				crown_u += 2.6
			elif int(voxel_rig.book.settings.get("locks", 0)) in [2, 6, 7, 12, 13]:
				crown_u += 2.2
		var crown_w: Vector3 = voxel_rig.head_pivot.to_global(Vector3(0.0, crown_u * u_v, 0.0))
		var face_top_w := Vector3(head_ctr_w.x, maxf(crown_w.y, head_ctr_w.y + 0.34), head_ctr_w.z)
		var face_bot_w := Vector3(head_ctr_w.x, maxf(base_w.y + 0.35, head_ctr_w.y - 0.58), head_ctr_w.z)
		var anchor_w := face_top_w + Vector3(0.0, 0.22, 0.0)
		if has_umb:
			anchor_w = Vector3(head_ctr_w.x, face_top_w.y + 0.90, head_ctr_w.z)
		elif (equipped_prop_id.begins_with("fishing_rod") or equipped_prop_id in ["broom", "lantern", "hand_lantern"]) and state != State.SITTING:
			anchor_w.y += 0.20
		return {
			"anchor_world": anchor_w,
			"face_top_world": face_top_w,
			"face_bot_world": face_bot_w,
			"is_lying": false,
			"has_umbrella": has_umb,
		}
	# Fallback for 2D billboard actors
	var spr_off := Vector3(sprite_mi.position.x, 0.0, sprite_mi.position.z) if sprite_mi != null else Vector3.ZERO
	if resting_bed:
		var ft := base_w + spr_off + Vector3(0.0, 1.10, 0.0)
		return {
			"anchor_world": ft + Vector3(0.0, 0.24, 0.0),
			"face_top_world": ft,
			"face_bot_world": base_w + spr_off + Vector3(0.0, 0.55, 0.0),
			"is_lying": true,
			"has_umbrella": false,
		}
	var head_y_fb := 2.10 if is_seated_or_seating() else 2.68
	var ft_fb := base_w + spr_off + Vector3(0.0, head_y_fb, 0.0)
	var anc_fb := ft_fb + Vector3(0.0, 0.88 if has_umb else 0.24, 0.0)
	return {
		"anchor_world": anc_fb,
		"face_top_world": ft_fb,
		"face_bot_world": base_w + spr_off + Vector3(0.0, 0.95, 0.0),
		"is_lying": false,
		"has_umbrella": has_umb,
	}


func _sync_attachments_transform(stride_bob: float = 0.0) -> void:
	var yaw_rad: float = deg_to_rad(cam_yaw_deg)
	var cam_right: Vector3 = Vector3(cos(yaw_rad), 0.0, -sin(yaw_rad))
	var cam_fwd: Vector3 = Vector3(sin(yaw_rad), 0.0, cos(yaw_rad))

	if bubble_mi != null and bubble_mi.visible:
		# Layout runs after movement so it sees all speakers in the same frame.
		var top_pad_m: float = float(anchor_head_top_row) / PIXELS_PER_METER
		var sit_ahoge_lift: float = maxf(0.0, float(6 - anchor_head_top_row) / PIXELS_PER_METER)
		var stand_top_y: float = _stand_h_m - top_pad_m + 0.25
		if voxel_rig != null and voxel_rig.book != null:
			stand_top_y = maxf(stand_top_y, voxel_rig.get_head_top_m() + 0.26)
		var resting_bed_b := bool(get_meta("resting_on_bed", false)) and (active_activity_posture == "napping" or _uses_sitting_pose())
		if resting_bed_b:
			_bubble_base_y = 1.375
		else:
			_bubble_base_y = snappedf(2.3125 + sit_ahoge_lift, 0.0625) if state == State.SITTING else snappedf(stand_top_y, 0.0625)
		if equipped_prop_id in ["umbrella", "rain_umbrella"]:
			# Project the scaled 3D voxel umbrella's brass finial (~3.56m standing / ~3.24m sitting) cleanly into bubble world-up frame.
			var umb_finial_y := 3.38 - (0.32 if state == State.SITTING else 0.0)
			if voxel_rig != null and voxel_rig.book != null:
				umb_finial_y = maxf(umb_finial_y, voxel_rig.get_head_top_m() + 0.72 - (0.32 if state == State.SITTING else 0.0))
			_bubble_base_y = snappedf(umb_finial_y + 0.125, 0.0625)
		elif (equipped_prop_id.begins_with("fishing_rod") or equipped_prop_id in ["broom", "lantern", "hand_lantern"]) and state != State.SITTING:
			_bubble_base_y += 0.3125
		bubble_mi.position = Vector3(sprite_mi.position.x, _bubble_base_y, sprite_mi.position.z + 0.08)
		bubble_mi.rotation_degrees = Vector3(cam_pitch_deg, cam_yaw_deg, 0.0)
		bubble_mi.scale = Vector3.ONE

	if _fishing_trophy_node != null and is_instance_valid(_fishing_trophy_node):
		var trophy_side: float = float(prop_hand_side)
		# Hold caught fish proudly at upper-front-side completely clear of beret & face
		_fishing_trophy_node.position = sprite_mi.position + cam_right * (0.56 * trophy_side) + Vector3(0.0, 2.28, 0.0) + cam_fwd * 0.44
		if _fishing_trophy_node.has_meta("prop_2d_billboard"):
			_fishing_trophy_node.rotation_degrees = Vector3(cam_pitch_deg, cam_yaw_deg, sin(_anim_time * 12.0) * 6.0)
		else:
			_fishing_trophy_node.rotation_degrees = Vector3(cam_pitch_deg * 0.25, cam_yaw_deg + sin(_anim_time * 12.0) * 9.0, 10.0 * trophy_side + sin(_anim_time * 15.0) * 5.0)
		for si in range(3):
			var sp_n: Node3D = _fishing_trophy_node.get_node_or_null("TrophySparkle_%d" % si) as Node3D
			if sp_n != null:
				var ang_s: float = _anim_time * 4.2 + float(si) * TAU / 3.0
				sp_n.position = Vector3(cos(ang_s) * 0.38, 0.16 + sin(ang_s * 1.4) * 0.16, 0.14)
				var s_sc: float = 0.65 + 0.45 * absf(sin(_anim_time * 7.5 + float(si)))
				sp_n.scale = Vector3.ONE * s_sc

	if prop_socket != null and equipped_prop_node != null:
		var side_f: float = float(prop_hand_side)
		var is_dir_prop: bool = equipped_prop_id in DIRECTIONAL_PROPS
		if equipped_prop_node.has_meta("voxel_tool_3d") and voxel_rig != null:
			pass # Synced once after VoxelActorRig updates its fist bone inside _sync_voxel_rig().
		elif equipped_prop_id in ["umbrella", "rain_umbrella"]:
			var roll := sprite_mi.rotation.z * 0.45
			var umbrella_basis := Basis.from_euler(Vector3(deg_to_rad(cam_pitch_deg), yaw_rad, roll))
			var offset := Vector3.ZERO
			if state == State.SITTING:
				offset.y = -0.45
			prop_socket.transform = Transform3D(umbrella_basis, umbrella_basis * offset + sprite_mi.position)
		elif is_tool_action_active() and _tool_action_kind == "sip_drink" and equipped_prop_id in ["tea_cup", "coffee_cup", "soup_bowl", "stew_bowl", "croissant", "pastry"] and voxel_rig != null:
			var hand_sip_xf := voxel_rig.get_hand_grip_transform(prop_hand_side)
			var rig_yaw_sip := voxel_rig.rotation.y
			var cup_basis := Basis(Vector3.UP, rig_yaw_sip) * Basis(Vector3.RIGHT, deg_to_rad(-16.0))
			prop_socket.scale = Vector3.ONE
			prop_socket.transform = Transform3D(cup_basis, hand_sip_xf.origin + Vector3(0.0, -0.10, 0.0))
		elif equipped_prop_id == "book" and _uses_sitting_pose() and (active_activity_posture == "reading" or is_getting_up()):
			if voxel_rig != null:
				# Lock the 3D open book cleanly between the seated voxel reader's two cradling hands with zero torso/leg/sofa occlusion!
				var rig_yaw := voxel_rig.rotation.y
				var fwd_3d := Vector3(sin(rig_yaw), 0.0, cos(rig_yaw))
				var r_hand := voxel_rig.get_hand_grip_transform(1).origin
				var l_hand := voxel_rig.get_hand_grip_transform(-1).origin
				var hands_mid := (r_hand + l_hand) * 0.5
				var book_basis := Basis(Vector3.UP, rig_yaw + PI) * Basis(Vector3.RIGHT, deg_to_rad(-26.0))
				var book_center_target := hands_mid + fwd_3d * 0.09 + Vector3(0.0, 0.05, 0.0)
				prop_socket.transform = Transform3D(book_basis, book_center_target - book_basis * Vector3(0.0, 0.22, 0.0))
			else:
				var lap := Basis.from_euler(Vector3(deg_to_rad(cam_pitch_deg), yaw_rad, 0))
				var relative := deg_to_rad(seat_facing_deg - cam_yaw_deg)
				var book_pos := Vector3(0.86 * sin(relative), 0.20, (_sit_leg_adv + 0.08) * cos(relative) + 0.32 * absf(sin(relative)))
				prop_socket.transform = Transform3D(lap, sprite_mi.position + lap * book_pos)
		elif equipped_prop_node.has_meta("prop_2d_billboard"):
			# Always-2D, always-camera-facing pixel-art handheld tool / festival lantern / lightstick!
			var p2d_walk: bool = (state == State.WALKING) or (state == State.DRIVEN and _driven_moving)
			var p2d_stand: bool = (state == State.STANDING) or (state == State.DRIVEN and not _driven_moving)
			var p2d_side: float = side_f
			if has_dedicated_side and ((p2d_walk and _stride.side_dir() != 0) or (p2d_stand and _standing_facing_mode == "side" and _standing_facing_dir != 0)):
				p2d_side = float(_stride.side_dir() if p2d_walk else _standing_facing_dir)
			elif has_dedicated_diag and ((p2d_walk and _stride.diag_dir() != 0 and not _walk_facing_back) or (p2d_stand and _standing_facing_mode == "diag" and _standing_facing_dir != 0)):
				p2d_side = float(_stride.diag_dir() if p2d_walk else _standing_facing_dir)
			var is_back_p2d: bool = (p2d_walk and _walk_facing_back) or (p2d_stand and _standing_facing_mode == "back")
			var swing_2d: float = stride_bob * 0.48
			var roll_2d: float = sprite_mi.rotation_degrees.z * 0.35
			if equipped_prop_id.begins_with("fishing_rod") and not _fishing_phase.is_empty():
				match _fishing_phase:
					"charging": roll_2d = lerpf(-12.0, -34.0, clampf(_fishing_charge_ratio, 0.0, 1.0)) * p2d_side
					"casting": roll_2d = lerpf(-28.0, 22.0, clampf(_fishing_phase_t / 0.60, 0.0, 1.0)) * p2d_side
					"waiting": roll_2d = (6.0 + sin(_anim_time * 2.0) * 3.0) * p2d_side
					"nibbling": roll_2d = (12.0 + sin(_anim_time * 16.0) * 5.0) * p2d_side
					"biting": roll_2d = (22.0 + sin(_fishing_phase_t * 32.0) * 6.0) * p2d_side
					"reeling": roll_2d = (-18.0 + sin(_fishing_phase_t * 20.0) * 10.0) * p2d_side
					"landed": roll_2d = -26.0 * p2d_side
			elif equipped_prop_id in ["spring_lantern_hand", "glow_lightstick"]:
				roll_2d += sin(_anim_time * 2.6) * 3.5
			var lat_m: float = 0.78 if equipped_prop_id in ["spring_lantern_hand", "glow_lightstick"] else (0.72 if equipped_prop_id.begins_with("fishing_rod") else 0.64)
			var y_m: float = (anchor_hand_sit_m.y + 0.14) if state == State.SITTING else (anchor_hand_front_m.y + (0.04 if equipped_prop_id in ["spring_lantern_hand", "glow_lightstick"] else -0.10) + swing_2d)
			var fwd_m: float = 0.18 if is_back_p2d else 0.36
			if state != State.SITTING and _stride.has_parts():
				var p_dir_2d := _current_pose_dir(p2d_walk)
				var h_px := _stride.get_hand_px(p_dir_2d, _active_arm_hold_mode(), int(p2d_side))
				var hand_x_m := absf((float(h_px.x) - 23.5) / PIXELS_PER_METER) + (0.14 if equipped_prop_id in ["spring_lantern_hand", "glow_lightstick"] else 0.08)
				var hand_y_m := (46.0 - float(h_px.y)) / PIXELS_PER_METER - 0.04
				lat_m = hand_x_m
				y_m = hand_y_m + swing_2d
			prop_socket.position = sprite_mi.position + cam_right * (lat_m * p2d_side) + Vector3(0.0, y_m, 0.0) + cam_fwd * fwd_m
			prop_socket.rotation_degrees = Vector3(cam_pitch_deg, cam_yaw_deg, roll_2d)
			prop_socket.scale = Vector3(1.0 if p2d_side >= 0.0 else -1.0, 1.0, 1.0)
		elif equipped_prop_id.begins_with("fishing_rod"):
			var swing_fr: float = stride_bob * 0.42
			var hand_off_fr: Vector3 = cam_right * (anchor_hand_front_m.x * side_f) + Vector3(0.0, anchor_hand_front_m.y + swing_fr, 0.0) + cam_fwd * anchor_hand_front_m.z
			var fr_walk: bool = (state == State.WALKING) or (state == State.DRIVEN and _driven_moving)
			var fr_stand: bool = (state == State.STANDING) or (state == State.DRIVEN and not _driven_moving)
			if state == State.SITTING:
				hand_off_fr = cam_right * (0.24 * side_f) + Vector3(0.0, anchor_hand_sit_m.y + 0.08, 0.0) + cam_fwd * 0.28
			elif has_dedicated_side and ((fr_walk and _stride.side_dir() != 0) or (fr_stand and _standing_facing_mode == "side" and _standing_facing_dir != 0)):
				var fr_s: float = float(_stride.side_dir() if fr_walk else _standing_facing_dir)
				hand_off_fr = cam_right * (anchor_hand_side_m.x * fr_s) + Vector3(0.0, anchor_hand_side_m.y + swing_fr, 0.0) + cam_fwd * anchor_hand_side_m.z
			elif has_dedicated_diag and ((fr_walk and _stride.diag_dir() != 0 and not _walk_facing_back) or (fr_stand and _standing_facing_mode == "diag" and _standing_facing_dir != 0)):
				var fr_d: float = float(_stride.diag_dir() if fr_walk else _standing_facing_dir)
				var fr_dx: float = lerpf(anchor_hand_side_m.x, anchor_hand_front_m.x, 0.5) * fr_d
				var fr_dz: float = lerpf(anchor_hand_side_m.z, anchor_hand_front_m.z, 0.5)
				hand_off_fr = cam_right * fr_dx + Vector3(0.0, anchor_hand_front_m.y + swing_fr, 0.0) + cam_fwd * fr_dz
			elif (fr_walk and _walk_facing_back) or (fr_stand and _standing_facing_mode == "back"):
				hand_off_fr = cam_right * (anchor_hand_front_m.x * 0.58 * side_f) + Vector3(0.0, anchor_hand_front_m.y + swing_fr, 0.0) - cam_fwd * 0.20

			var aim_xz: Vector2 = Vector2(sin(yaw_rad), cos(yaw_rad))
			if not _fishing_phase.is_empty() and _fishing_water_pos != Vector3.ZERO:
				var to_w: Vector2 = Vector2(_fishing_water_pos.x - current_anchor_pos.x, _fishing_water_pos.z - current_anchor_pos.z)
				if to_w.length_squared() > 0.0025:
					aim_xz = to_w.normalized()
				elif _has_world_facing and _world_facing_xz.length_squared() > 0.0025:
					aim_xz = _world_facing_xz.normalized()
			elif _has_world_facing and _world_facing_xz.length_squared() > 0.0025:
				aim_xz = _world_facing_xz.normalized()

			var rod_yaw_rad: float = atan2(aim_xz.x, aim_xz.y)
			var rod_pitch_rad: float = -0.34 + stride_bob * 0.35
			var rod_yaw_off_rad: float = -0.16 * side_f
			var rod_roll_rad: float = 0.0
			var show_idle_lure: bool = true

			if not _fishing_phase.is_empty() and state != State.WALKING:
				rod_yaw_off_rad = 0.0
				match _fishing_phase:
					"casting":
						var ct: float = clampf(_fishing_phase_t / 0.60, 0.0, 1.0)
						show_idle_lure = (ct < 0.34)
						if ct < 0.36:
							var u: float = ct / 0.36
							rod_pitch_rad = lerpf(-0.20, -1.22, u * u * (3.0 - 2.0 * u))
						elif ct < 0.72:
							var w: float = (ct - 0.36) / 0.36
							rod_pitch_rad = lerpf(-1.22, 0.36, 1.0 - pow(1.0 - w, 3.0))
						else:
							var st_c: float = (ct - 0.72) / 0.28
							rod_pitch_rad = lerpf(0.36, 0.05, st_c)
					"waiting":
						if _fishing_trophy_timer > 0.0:
							show_idle_lure = true
							rod_pitch_rad = -0.78
							rod_yaw_off_rad = -0.35 * side_f
						else:
							show_idle_lure = false
							rod_pitch_rad = 0.05 + sin(_anim_time * 1.85) * 0.045
							rod_yaw_off_rad = sin(_anim_time * 1.10) * 0.035
					"nibbling":
						show_idle_lure = false
						var p_age: float = maxf(0.0, 0.38 - _fishing_pulse_timer)
						var dip: float = (exp(-p_age * 5.2) * absf(sin(p_age * 24.0)) * 0.28) if _fishing_pulse_timer > 0.0 else (0.03 * sin(_fishing_phase_t * 9.0))
						rod_pitch_rad = 0.08 + dip
						rod_roll_rad = (sin(p_age * 26.0) * 0.08 * exp(-p_age * 4.5)) if _fishing_pulse_timer > 0.0 else 0.0
					"biting":
						show_idle_lure = false
						rod_pitch_rad = 0.46 + sin(_fishing_phase_t * 38.0) * 0.07
						rod_yaw_off_rad = sin(_fishing_phase_t * 29.0) * 0.045
						rod_roll_rad = cos(_fishing_phase_t * 34.0) * 0.06
					"reeling":
						show_idle_lure = false
						var p_cyc: float = fposmod(_fishing_phase_t * 3.2, 1.0)
						var pull_arc: float = sin(p_cyc * PI)
						rod_pitch_rad = lerpf(0.34, -0.48, pull_arc) + sin(_fishing_phase_t * 42.0) * 0.035
						rod_roll_rad = sin(_fishing_phase_t * 22.0) * 0.11
						rod_yaw_off_rad = sin(_fishing_phase_t * 6.4) * 0.06
					"landed":
						show_idle_lure = true
						rod_pitch_rad = -0.82 + sin(_fishing_phase_t * 10.0) * 0.06
						rod_yaw_off_rad = -0.38 * side_f
					"escaped":
						show_idle_lure = true
						rod_pitch_rad = -0.64 * exp(-_fishing_phase_t * 5.2) + sin(_fishing_phase_t * 18.0) * 0.05

			var idle_lure_n: Node3D = equipped_prop_node.get_node_or_null("IdleLure") as Node3D
			if idle_lure_n != null:
				idle_lure_n.visible = show_idle_lure
			var rod_basis: Basis = Basis(Vector3.UP, rod_yaw_rad + rod_yaw_off_rad) * Basis(Vector3.RIGHT, rod_pitch_rad) * Basis(Vector3.FORWARD, rod_roll_rad)
			prop_socket.transform = Transform3D(rod_basis, sprite_mi.position + hand_off_fr)
		elif state == State.SITTING:
			prop_socket.scale = Vector3.ONE
			var rel_sit_yaw: float = wrapf(seat_facing_deg - cam_yaw_deg, -180.0, 180.0)
			var sit_y: float = anchor_hand_sit_m.y + 0.08
			if absf(rel_sit_yaw) > 50.0 and absf(rel_sit_yaw) < 135.0 and has_dedicated_side:
				var sit_s: float = 1.0 if rel_sit_yaw > 0.0 else -1.0
				var flip_sit_s: float = 180.0 if (is_dir_prop and sit_s < 0.0) else 0.0
				prop_socket.position = cam_right * (0.32 * sit_s) + Vector3(0.0, sit_y, 0.0) + cam_fwd * 0.20
				prop_socket.rotation_degrees = Vector3(0.0, cam_yaw_deg - 14.0 * sit_s + flip_sit_s, 0.0)
			elif absf(rel_sit_yaw) >= 135.0:
				var flip_sit_b: float = 180.0 if (is_dir_prop and side_f < 0.0) else 0.0
				prop_socket.position = cam_right * (0.24 * side_f) + Vector3(0.0, sit_y, 0.0) - cam_fwd * 0.22
				prop_socket.rotation_degrees = Vector3(0.0, cam_yaw_deg + 16.0 * side_f + flip_sit_b, 0.0)
			else:
				var sit_lat_x: float = clampf(anchor_hand_sit_m.x * 0.56, 0.18, 0.30) * side_f
				var sit_lap_z: float = clampf(anchor_hand_sit_m.z * 0.62, 0.24, 0.38)
				var flip_sit_f: float = 180.0 if (is_dir_prop and side_f < 0.0) else 0.0
				prop_socket.position = cam_right * sit_lat_x + Vector3(0.0, sit_y, 0.0) + cam_fwd * sit_lap_z
				prop_socket.rotation_degrees = Vector3(0.0, cam_yaw_deg - 16.0 * side_f + flip_sit_f, 0.0)
		elif has_dedicated_side and (((state == State.WALKING or (state == State.DRIVEN and _driven_moving)) and _stride.side_dir() != 0) or ((state == State.STANDING or (state == State.DRIVEN and not _driven_moving)) and _standing_facing_mode == "side" and _standing_facing_dir != 0)):
			var walk_s: float = float(_stride.side_dir() if (state == State.WALKING or (state == State.DRIVEN and _driven_moving)) else _standing_facing_dir)
			var swing_y_s: float = stride_bob * 0.42
			var flip_y_s: float = 180.0 if (is_dir_prop and walk_s < 0.0) else 0.0
			prop_socket.scale = Vector3.ONE
			prop_socket.position = sprite_mi.position + cam_right * (anchor_hand_side_m.x * walk_s) + Vector3(0.0, anchor_hand_side_m.y + swing_y_s, 0.0) + cam_fwd * anchor_hand_side_m.z
			prop_socket.rotation_degrees = Vector3(0.0, cam_yaw_deg - 14.0 * walk_s + flip_y_s, 0.0)
		elif has_dedicated_diag and (((state == State.WALKING or (state == State.DRIVEN and _driven_moving)) and _stride.diag_dir() != 0 and not _walk_facing_back) or ((state == State.STANDING or (state == State.DRIVEN and not _driven_moving)) and _standing_facing_mode == "diag" and _standing_facing_dir != 0)):
			var diag_s: float = float(_stride.diag_dir() if (state == State.WALKING or (state == State.DRIVEN and _driven_moving)) else _standing_facing_dir)
			var swing_y_d: float = stride_bob * 0.42
			var flip_y_d: float = 180.0 if (is_dir_prop and diag_s < 0.0) else 0.0
			var diag_x: float = lerpf(anchor_hand_side_m.x, anchor_hand_front_m.x, 0.5) * diag_s
			var diag_z: float = lerpf(anchor_hand_side_m.z, anchor_hand_front_m.z, 0.5)
			prop_socket.scale = Vector3.ONE
			prop_socket.position = sprite_mi.position + cam_right * diag_x + Vector3(0.0, anchor_hand_front_m.y + swing_y_d, 0.0) + cam_fwd * diag_z
			prop_socket.rotation_degrees = Vector3(0.0, cam_yaw_deg - 16.0 * diag_s + flip_y_d, 0.0)
		elif ((state == State.WALKING or (state == State.DRIVEN and _driven_moving)) and _walk_facing_back) or ((state == State.STANDING or (state == State.DRIVEN and not _driven_moving)) and _standing_facing_mode == "back"):
			var swing_y_b: float = stride_bob * 0.42
			var flip_y_b: float = 180.0 if (is_dir_prop and side_f < 0.0) else 0.0
			prop_socket.scale = Vector3.ONE
			prop_socket.position = sprite_mi.position + cam_right * (anchor_hand_front_m.x * 0.58 * side_f) + Vector3(0.0, anchor_hand_front_m.y + swing_y_b, 0.0) - cam_fwd * 0.24
			prop_socket.rotation_degrees = Vector3(0.0, cam_yaw_deg + 16.0 * side_f + flip_y_b, 0.0)
		else:
			var swing_y: float = stride_bob * 0.42
			var flip_y_f: float = 180.0 if (is_dir_prop and side_f < 0.0) else 0.0
			prop_socket.scale = Vector3.ONE
			prop_socket.position = sprite_mi.position + cam_right * (anchor_hand_front_m.x * side_f) + Vector3(0.0, anchor_hand_front_m.y + swing_y, 0.0) + cam_fwd * anchor_hand_front_m.z
			prop_socket.rotation_degrees = Vector3(0.0, cam_yaw_deg - 18.0 * side_f + flip_y_f, 0.0)


func _enter_standing_immediate(pos: Vector3, preserve_facing: Vector2 = Vector2.ZERO) -> void:
	_stride.reset()
	_footstep_phase_rad = PI * 0.56
	_footstep_idle_s = 0.0
	_walk_facing_back = false
	_standing_facing_mode = "front"
	_standing_facing_dir = 0
	_standing_facing_ttl = 0.0
	if preserve_facing.length_squared() > 0.0004:
		_world_facing_xz = preserve_facing.normalized()
		_has_world_facing = true
		_update_standing_facing_from_world()
	else:
		var yaw_rad: float = deg_to_rad(cam_yaw_deg)
		_world_facing_xz = Vector2(sin(yaw_rad), cos(yaw_rad))
		_has_world_facing = true
	seat_facing_deg = cam_yaw_deg
	shadow_mi.position.y = 0.022
	state = State.STANDING
	current_anchor_pos = pos
	position = pos
	_voxel_squash_scale = Vector3.ONE
	_rebuild_stand_mesh_for(tex_front)
	if not _is_2d_sprite_hidden() and sprite_mi != null:
		sprite_mi.mesh = _stand_mesh
	sprite_mi.position = Vector3.ZERO
	sprite_mi.scale = Vector3.ONE
	sprite_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if voxel_rig != null:
		voxel_rig.set_cast_shadow_enabled(true)
	_voxel_seat_weight = 0.0
	_voxel_moving_now = false
	_rig_dirty = true
	shadow_mi.visible = true
	shadow_mat.set_shader_parameter("opacity_scale", 1.0)
	_sync_selection_ring_position(0.0)
	pick_body.position = Vector3(0.0, 1.35, 0.10)
	_apply_camera_orientation(0.0)
	_sync_attachments_transform(0.0)
	_refresh_sprite_texture()
	_sync_voxel_rig(0.0, true)


func _enter_sitting_immediate(anchor_pos: Vector3) -> void:
	state = State.SITTING
	current_anchor_pos = anchor_pos
	position = anchor_pos
	_voxel_squash_scale = Vector3.ONE
	if not _is_2d_sprite_hidden() and sprite_mi != null:
		if _sit_mesh == null:
			_rebuild_sit_mesh()
		sprite_mi.mesh = _sit_mesh
	sprite_mi.position = Vector3.ZERO
	sprite_mi.scale = Vector3.ONE
	sprite_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if voxel_rig != null:
		voxel_rig.set_cast_shadow_enabled(false)
	_voxel_seat_weight = 1.0
	_voxel_moving_now = false
	_rig_dirty = true
	shadow_mi.visible = false
	_sync_selection_ring_position(0.0)
	pick_body.position = Vector3(0.0, 0.92, 0.38)
	_apply_camera_orientation(0.0)
	_sync_attachments_transform(0.0)
	_refresh_sprite_texture()
	_sync_voxel_rig(0.0, true)


func sit_at_socket(seat_info: Dictionary, instant: bool = false) -> void:
	active_nav_waypoints.clear()
	active_nav_meta.clear()
	if state == State.STANDING:
		last_stand_pos = current_anchor_pos
	occupied_socket_uid = String(seat_info.get("socket_uid", ""))
	occupied_seat_node = seat_info.get("seat_node", null)
	seat_facing_deg = float(seat_info.get("facing_deg", 0.0))
	_sit_torso_bias = float(seat_info.get("torso_z_bias", 0.18))
	_sit_leg_adv = float(seat_info.get("leg_z_advance", 0.68))
	var target_p: Vector3 = seat_info["anchor_pos"]
	if seat_info.has("stand_front_pos") and state == State.SITTING:
		last_stand_pos = seat_info["stand_front_pos"]
	_rebuild_sit_mesh()

	if instant:
		_enter_sitting_immediate(target_p)
		return

	state = State.HOPPING_TO_SEAT
	_hop_timer = 0.0
	_hop_duration = 0.26
	_hop_from = position
	_hop_to = target_p
	_hop_show_back = (target_p.z < _hop_from.z - 0.32)
	sprite_mi.mesh = _stand_mesh
	sprite_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if voxel_rig != null:
		voxel_rig.set_cast_shadow_enabled(false)
	shadow_mi.visible = false


func stand_up_to(target_floor_pos: Vector3, instant: bool = false) -> void:
	occupied_socket_uid = ""
	occupied_seat_node = null
	var stand_face_rad: float = deg_to_rad(seat_facing_deg)
	var stand_world_face: Vector2 = Vector2(sin(stand_face_rad), cos(stand_face_rad))
	if instant:
		_enter_standing_immediate(target_floor_pos, stand_world_face)
		return

	state = State.HOPPING_TO_STAND
	_hop_timer = 0.0
	_hop_duration = 0.24
	_hop_from = position
	_hop_to = target_floor_pos
	_hop_show_back = false
	_world_facing_xz = stand_world_face
	_has_world_facing = true
	_update_standing_facing_from_world()
	_pose_during_hop(1.0)
	sprite_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if voxel_rig != null:
		voxel_rig.set_cast_shadow_enabled(true)
	shadow_mi.visible = false


# The claim lives only as long as this walk. Moving or replacing the chair
# invalidates it, even when a new piece reuses the old instance UID.
func _seat_claim_error() -> String:
	if _seat_time_left <= 0.0:
		return "reservation_timeout"
	var seat_iid: int = int(active_nav_meta.get("target_iid", 0))
	if seat_iid == 0:
		return "target_removed"
	var seat := instance_from_id(seat_iid) as Node3D
	if not is_instance_valid(seat) or not seat.is_inside_tree() or seat.is_queued_for_deletion():
		return "target_removed"
	var target_xf: Variant = active_nav_meta.get("target_transform", null)
	if not (target_xf is Transform3D) or seat.global_transform != (target_xf as Transform3D):
		return "target_moved"
	return ""


func reserved_socket_uid() -> String:
	if state != State.WALKING or not active_nav_meta.has("reserved_socket"):
		return ""
	return active_nav_meta.reserved_socket if _seat_claim_error().is_empty() else ""


func cancel_navigation(reason: String = "interrupted") -> void:
	if state == State.DRIVEN:
		_apply_camera_orientation(0.0)
		_sync_attachments_transform()
		_refresh_sprite_texture()
		_sync_voxel_rig(0.0, false)
		return

	if state == State.WALKING:
		_finish_active_navigation(false, reason)


func walk_to_world_pos(target_pos: Vector3, speed_m_s: float = 4.4, instant: bool = false) -> void:
	follow_nav_waypoints([target_pos], speed_m_s, instant, {})


func follow_nav_waypoints(
	waypoints: Array[Vector3],
	speed_m_s: float = 4.8,
	instant: bool = false,
	nav_meta: Dictionary = {}
) -> void:
	if state == State.WALKING and not active_nav_waypoints.is_empty():
		var replaced_meta: Dictionary = active_nav_meta.duplicate(true)
		replaced_meta["reason"] = "replaced"
		active_nav_waypoints.clear()
		active_nav_meta.clear()
		_nav_wp_idx = 0
		emit_signal("navigation_completed", char_id, current_anchor_pos, false, replaced_meta)

	if waypoints.is_empty():
		emit_signal("move_finished", char_id, current_anchor_pos, true)
		emit_signal("navigation_completed", char_id, current_anchor_pos, true, nav_meta)
		return

	if is_seated_or_seating() or state == State.HOPPING_TO_STAND:
		stand_up_to(last_stand_pos, true)

	if state != State.WALKING:
		_stride.reset()
		_travel_speed = 0.0
		_heading = Vector2.ZERO
	_passing.reset()
	_walk_speed = clampf(speed_m_s, 1.2, 14.0)
	_walk_stuck_accum = 0.0
	active_nav_waypoints = waypoints.duplicate()
	last_completed_nav_path = [current_anchor_pos]
	for wp_c in waypoints:
		last_completed_nav_path.append(wp_c)
	_nav_wp_idx = 0
	active_nav_meta = nav_meta.duplicate(true)
	if active_nav_meta.has("reserved_socket"):
		_seat_time_left = 3.0
		for j in range(1, last_completed_nav_path.size()):
			_seat_time_left += 1.8 * last_completed_nav_path[j - 1].distance_to(last_completed_nav_path[j]) / _walk_speed

	var final_goal_xz := Vector2(waypoints[waypoints.size() - 1].x - current_anchor_pos.x, waypoints[waypoints.size() - 1].z - current_anchor_pos.z)
	if final_goal_xz.length_squared() > 0.0004:
		_world_facing_xz = final_goal_xz.normalized()
		_has_world_facing = true

	if instant:
		var final_t: Vector3 = waypoints[waypoints.size() - 1]
		var ground := ValleyPhysicsContract.query_walkable_height(get_world_3d(), final_t.x, final_t.z,
			final_t.y, ARRIVAL_HEIGHT_M + 0.01, ARRIVAL_HEIGHT_M + 0.01, false)
		if not ground.valid or absf(ground.y - final_t.y) > ARRIVAL_HEIGHT_M:
			_finish_active_navigation(false, "wrong_level")
			return
		final_t.y = ground.y
		if not ValleyPhysicsContract._is_capsule_free_at(get_world_3d().direct_space_state, final_t, 0.25, 1.76):
			_finish_active_navigation(false, "blocked")
			return
		if waypoints.size() >= 2:
			var last_seg := Vector2(final_t.x - waypoints[waypoints.size() - 2].x, final_t.z - waypoints[waypoints.size() - 2].z)
			if last_seg.length_squared() > 0.0004:
				_world_facing_xz = last_seg.normalized()
				_has_world_facing = true
		current_anchor_pos = final_t
		_finish_active_navigation(true)
		return

	_walk_target = active_nav_waypoints[0]
	state = State.WALKING
	sprite_mi.mesh = _stand_mesh
	sprite_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if voxel_rig != null:
		voxel_rig.set_cast_shadow_enabled(true)
	shadow_mi.visible = true


func get_remaining_nav_polyline() -> Array[Vector3]:
	var pts: Array[Vector3] = []
	if state == State.WALKING and not active_nav_waypoints.is_empty():
		pts.append(current_anchor_pos)
		for i in range(_nav_wp_idx, active_nav_waypoints.size()):
			pts.append(active_nav_waypoints[i])
	elif last_completed_nav_path.size() >= 2:
		pts = last_completed_nav_path.duplicate()
	return pts


func _update_standing_facing_from_world() -> void:
	if _world_facing_xz.length_squared() < 0.0004:
		return
	var yaw_rad: float = deg_to_rad(cam_yaw_deg)
	var cam_right_xz: Vector2 = Vector2(cos(yaw_rad), -sin(yaw_rad))
	var cam_fwd_xz: Vector2 = Vector2(sin(yaw_rad), cos(yaw_rad))
	var wn: Vector2 = _world_facing_xz.normalized()
	var vx: float = wn.dot(cam_right_xz)
	var vz: float = wn.dot(cam_fwd_xz)

	var front_back_vx_thr: float = 0.38 if (_standing_facing_mode == "front" or _standing_facing_mode == "back") else 0.28
	var diag_vz_thr: float = 0.16 if _standing_facing_mode == "diag" else 0.27
	if vz <= -0.72:
		_standing_facing_mode = "back"
		_standing_facing_dir = 0
	elif absf(vx) < front_back_vx_thr:
		_standing_facing_mode = "front" if vz >= 0.0 else "back"
		_standing_facing_dir = 0
	else:
		var sgn: int = 1 if vx > 0.0 else -1
		if vz > diag_vz_thr and has_dedicated_diag:
			_standing_facing_mode = "diag"
			_standing_facing_dir = sgn
		elif has_dedicated_side:
			_standing_facing_mode = "side"
			_standing_facing_dir = sgn
		elif vz < -0.25:
			_standing_facing_mode = "back"
			_standing_facing_dir = 0
		elif has_dedicated_diag:
			_standing_facing_mode = "diag"
			_standing_facing_dir = sgn
		else:
			_standing_facing_mode = "front"
			_standing_facing_dir = 0


func face_towards_world_pos(target_pos: Vector3, hold_sec: float = 6.2) -> void:
	if state != State.STANDING:
		return
	var rel_xz: Vector2 = Vector2(target_pos.x - current_anchor_pos.x, target_pos.z - current_anchor_pos.z)
	if rel_xz.length_squared() < 0.0004:
		return
	_world_facing_xz = rel_xz.normalized()
	_has_world_facing = true
	_standing_facing_ttl = maxf(0.0, hold_sec)
	_update_standing_facing_from_world()
	_sync_attachments_transform(0.0)
	_refresh_sprite_texture()
	_sync_voxel_rig(0.0, true)


func trigger_greet_hop() -> void:
	if state == State.STANDING:
		_greet_hop_timer = _greet_hop_dur
		_forced_blink_timer = 0.16


func set_force_blink_preview(enabled: bool) -> void:
	_force_blink_override = enabled
	_rig_dirty = true
	_refresh_sprite_texture()
	_sync_voxel_rig(0.0, true)


var _cam_angles_synced_once: bool = false
var _last_shadow_opacity_scale: float = -1.0


func _set_shadow_opacity(val: float) -> void:
	if shadow_mat == null or is_equal_approx(val, _last_shadow_opacity_scale):
		return
	_last_shadow_opacity_scale = val
	shadow_mat.set_shader_parameter("opacity_scale", val)


func sync_to_camera(p_pitch_deg: float, p_yaw_deg: float) -> void:
	if _cam_angles_synced_once and is_equal_approx(p_pitch_deg, cam_pitch_deg) and is_equal_approx(p_yaw_deg, cam_yaw_deg):
		return
	_cam_angles_synced_once = true
	cam_pitch_deg = p_pitch_deg
	cam_yaw_deg = p_yaw_deg
	if (state == State.STANDING or (state == State.DRIVEN and not _driven_moving)) and _has_world_facing:
		_update_standing_facing_from_world()
	_apply_camera_orientation(0.0)
	_sync_attachments_transform(0.0)
	_refresh_sprite_texture()
	_sync_voxel_rig(0.0, false)


func _apply_camera_orientation(extra_roll_deg: float = 0.0) -> void:
	if sprite_mi == null:
		return
	# 站姿与坐姿统一平行于正交相机成像平面 (底边锚定 y=0 零入地)，消除 cos(15.7°) 纵向像素抽行压缩，严格保证 1:1 原生 46px 完整像素行!
	sprite_mi.rotation_degrees = Vector3(cam_pitch_deg, cam_yaw_deg, extra_roll_deg)


func _is_blinking_now() -> bool:
	if _force_blink_override or _forced_blink_timer > 0.0:
		return true
	var t_shifted: float = _anim_time + blink_offset
	var cycle_t: float = fposmod(t_shifted, blink_period)
	var cycle_idx: int = int(floorf(t_shifted / maxf(blink_period, 0.5)))
	if cycle_t < 0.13:
		return true
	if (cycle_idx % 3 == 1) and (cycle_t > 0.24 and cycle_t < 0.36):
		return true
	return false


var _occlusion_mat: ShaderMaterial


func _compute_occlusion_floor_y() -> float:
	if state == State.SITTING and is_instance_valid(occupied_seat_node):
		return occupied_seat_node.global_position.y
	if is_inside_tree():
		return global_position.y
	return current_anchor_pos.y


func _sync_occlusion_material(active_tex: Texture2D) -> void:
	if _occlusion_mat == null:
		return
	if active_tex != null:
		_occlusion_mat.set_shader_parameter("sprite_tex", active_tex)
	_occlusion_mat.set_shader_parameter("actor_floor_y", _compute_occlusion_floor_y())
	_occlusion_mat.set_shader_parameter("use_actor_floor_y", true)


func set_occlusion_hint(enabled: bool) -> void:
	var floor_y: float = _compute_occlusion_floor_y()
	var changed: bool = (_voxel_occlusion_enabled != enabled)
	_voxel_occlusion_enabled = enabled
	if not _is_2d_sprite_hidden() and sprite_mi != null:
		if enabled and _occlusion_mat == null and ResourceLoader.exists("res://shaders/resident_occlusion.gdshader"):
			var occ_sh: Shader = load("res://shaders/resident_occlusion.gdshader") as Shader
			if occ_sh != null:
				_occlusion_mat = ShaderMaterial.new()
				_occlusion_mat.shader = occ_sh
				_occlusion_mat.render_priority = 2
		var wanted: ShaderMaterial = _occlusion_mat if enabled else null
		if sprite_mi.material_overlay != wanted:
			if enabled and _occlusion_mat != null:
				var cur_tex: Texture2D = _last_applied_sprite_tex if _last_applied_sprite_tex != null else (sprite_mat.get_shader_parameter("sprite_tex") as Texture2D if sprite_mat != null else null)
				_sync_occlusion_material(cur_tex)
			sprite_mi.material_overlay = wanted
	if voxel_rig != null:
		if changed or (enabled and not is_equal_approx(floor_y, _last_voxel_occ_floor_y)):
			_last_voxel_occ_floor_y = floor_y if enabled else -99999.0
			voxel_rig.set_occlusion_overlay(enabled, floor_y)
			_rig_dirty = true


func begin_driven_control() -> void:
	if state == State.WALKING:
		cancel_navigation("player_override")
	state = State.DRIVEN
	_walk_stuck_accum = 0.0
	_travel_speed = 0.0
	_driven_moving = false


func set_locomotion_sneak(sneaking: bool) -> void:
	_locomotion_sneaking = sneaking


func end_driven_control() -> void:
	if state == State.DRIVEN:
		state = State.STANDING
		sprite_mi.position = Vector3.ZERO
		_travel_speed = 0.0
		_driven_moving = false
		_last_foot_strike_half = -1
		_footstep_phase_rad = PI * 0.56
		_footstep_idle_s = 0.0
		_locomotion_sneaking = false
		_stride.reset()
		_refresh_sprite_texture()


func get_foot_contact_state() -> Dictionary:
	## 模块化双脚踩地接触状态（供草地露珠/沙滩脚印/涉水涟漪/脚步声按单脚触地精确采样）。
	var moving_now: bool = ((state == State.WALKING) or (state == State.DRIVEN and _driven_moving)) and _stride.is_active()
	var sup: int = _stride.active_support_foot() if moving_now else -1
	var l_lift: int = _stride.foot_lift_px(0) if moving_now else 0
	var r_lift: int = _stride.foot_lift_px(1) if moving_now else 0
	return {
		"moving": moving_now,
		"pose_index": _stride.pose_index() if moving_now else 0,
		"support_foot": sup,
		"left_grounded": l_lift == 0,
		"right_grounded": r_lift == 0,
		"left_lift_px": l_lift,
		"right_lift_px": r_lift,
	}


func _active_arm_hold_mode() -> int:
	if equipped_prop_id.is_empty() or state == State.SITTING:
		return Limbs.ArmMode.IDLE
	if equipped_prop_id in ["umbrella", "rain_umbrella", "spring_lantern_hand", "glow_lightstick", "star_wand", "bug_net", "bug_net_flimsy", "bug_net_golden"]:
		return Limbs.ArmMode.HOLD_HIGH
	return Limbs.ArmMode.HOLD


func _current_pose_dir(is_walking_pose: bool) -> int:
	if is_walking_pose:
		var s_d: int = _stride.side_dir()
		var d_d: int = _stride.diag_dir()
		if has_dedicated_side and s_d != 0:
			return 2 if s_d > 0 else 4
		if has_dedicated_diag and d_d != 0 and not _walk_facing_back:
			return 1 if d_d > 0 else 5
		return 3 if _walk_facing_back else 0
	if _standing_facing_mode == "side" and has_dedicated_side and _standing_facing_dir != 0:
		return 2 if _standing_facing_dir > 0 else 4
	if _standing_facing_mode == "diag" and has_dedicated_diag and _standing_facing_dir != 0:
		return 1 if _standing_facing_dir > 0 else 5
	if _standing_facing_mode == "back":
		return 3
	return 0


func apply_driven_motion(new_anchor: Vector3, facing_xz: Vector2, moved_m: float, run_ratio: float = 1.0) -> void:
	if state != State.DRIVEN:
		state = State.DRIVEN
	var before := current_anchor_pos
	current_anchor_pos = new_anchor
	var disp := new_anchor - before
	var disp_xz := Vector2(disp.x, disp.z)
	if facing_xz.length_squared() > 0.0001:
		_world_facing_xz = facing_xz.normalized()
		_has_world_facing = true
	var step_disp_len := disp_xz.length()
	if moved_m > 0.0008 and step_disp_len > 0.0008:
		_driven_moving = true
		_voxel_moving_now = true
		_footstep_idle_s = 0.0
		_voxel_run_ratio = clampf(run_ratio, 0.0, 1.0)
		_voxel_stride_phase = fposmod(_voxel_stride_phase + step_disp_len * 3.1, TAU)
		var cadence_scale := lerpf(0.76, 0.84, _voxel_run_ratio)
		_stride.advance(disp_xz * cadence_scale, deg_to_rad(cam_yaw_deg))
		_walk_facing_back = _stride._back
		if step_disp_len <= 1.85:
			_advance_footstep_cadence(step_disp_len, _voxel_run_ratio)
		else:
			_footstep_phase_rad = PI * 0.56
		# Keep sprite centered on snapped texel grid so 46px pixel rows NEVER shimmer or blur while moving!
		if sprite_mi != null:
			sprite_mi.position = Vector3.ZERO
	else:
		_driven_moving = false
		_voxel_moving_now = false
		_last_foot_strike_half = -1
		if step_disp_len > 1.85:
			_footstep_phase_rad = PI * 0.56
		_stride.reset()
		_update_standing_facing_from_world()
		if sprite_mi != null:
			sprite_mi.position = Vector3.ZERO
	# Keep actor transform smooth; resident_sprite3d.gdshader snaps the billboard quad directly to integer SubViewport
	# pixels so follow-camera walking never beats world-space 1/16m Z quantization against -28.5° camera subpixel compensation!
	position = current_anchor_pos
	if shadow_mi != null:
		shadow_mi.position.y = 0.022
	_set_shadow_opacity(1.0)
	_voxel_squash_scale = Vector3.ONE
	_sync_selection_ring_position(0.0)
	var cur_f: int = Engine.get_process_frames()
	_last_driven_frame = cur_f
	if is_inside_tree() and is_processing() and _last_process_frame != cur_f:
		_driven_needs_sync = true
		return
	var dt_use: float = 0.0
	if _last_process_frame == cur_f:
		_driven_after_process = true
		dt_use = _driven_pending_dt
		_driven_pending_dt = 0.0
	_driven_needs_sync = false
	_apply_camera_orientation(0.0)
	_sync_attachments_transform()
	_refresh_sprite_texture()
	_sync_voxel_rig(dt_use, false)


func apply_cliff_hop_pose(world_pos: Vector3, facing_xz: Vector2, u: float, is_up: bool, ground_y_below: float) -> void:
	## Drives a crisp parabolic 1-tier cliff hop (up or down) with grounded shadow separation & subtle squash/stretch.
	if state != State.DRIVEN:
		state = State.DRIVEN
	current_anchor_pos = world_pos
	position = world_pos
	if facing_xz.length_squared() > 0.0001:
		_world_facing_xz = facing_xz.normalized()
		_has_world_facing = true
	var t := clampf(u, 0.0, 1.0)
	var air_k := sin(t * PI)
	_driven_moving = (t < 0.999)
	_voxel_moving_now = (t < 0.999)
	_voxel_run_ratio = 1.0 if is_up else 0.78
	_voxel_stride_phase = fposmod(PI * (0.45 + t * 0.85), TAU)
	_update_standing_facing_from_world()
	sprite_mi.position = Vector3.ZERO
	var h_above := maxf(0.0, world_pos.y - ground_y_below)
	shadow_mi.position.y = clampf(ground_y_below - world_pos.y, -4.2, 0.0) + 0.022
	_set_shadow_opacity(clampf(1.0 - minf(h_above * 0.24, 0.56), 0.36, 1.0))
	if t >= 0.999:
		_voxel_squash_scale = Vector3.ONE
	else:
		var stretch_y := 1.0 + air_k * (0.10 if is_up else 0.07)
		if t > 0.84:
			var land_k := sin(((t - 0.84) / 0.16) * PI)
			stretch_y = 1.0 - land_k * 0.09
		var squash_xz := 1.0 / sqrt(maxf(stretch_y, 0.75))
		_voxel_squash_scale = Vector3(squash_xz, stretch_y, squash_xz)
	_sync_selection_ring_position(h_above)
	var cur_f: int = Engine.get_process_frames()
	_last_driven_frame = cur_f
	if not (is_inside_tree() and is_processing() and _last_process_frame != cur_f):
		var dt_use: float = 0.0
		if _last_process_frame == cur_f:
			_driven_after_process = true
			dt_use = _driven_pending_dt
			_driven_pending_dt = 0.0
		_driven_needs_sync = false
		_apply_camera_orientation(0.0)
		_sync_attachments_transform()
		_refresh_sprite_texture()
		_sync_voxel_rig(dt_use, false)
	else:
		_driven_needs_sync = true
	if t < 0.20:
		_cliff_hop_landed_sfx = false
	elif t >= 0.96 and not _cliff_hop_landed_sfx:
		_cliff_hop_landed_sfx = true
		emit_landing_footstep()


func _resolve_isle_kernel() -> Variant:
	if _cached_isle_kernel_ref != null:
		var cached_ik: Variant = _cached_isle_kernel_ref.get_ref()
		if cached_ik != null and is_instance_valid(cached_ik):
			return cached_ik
	var root_vp := get_tree().root if get_tree() != null else null
	if root_vp == null:
		return null
	for ch in root_vp.get_children():
		if ch.get("tile_map") != null and ch.get("world_props") != null:
			_cached_isle_kernel_ref = weakref(ch)
			return ch
		var ik: Variant = ch.get("isle_kernel")
		if ik != null and is_instance_valid(ik) and (ch.get("isle_mode_active") == null or bool(ch.get("isle_mode_active"))):
			_cached_isle_kernel_ref = weakref(ik)
			return ik
	return null


static func _is_near_waterline_swash(tm: Variant, cx: int, cz: int, wx: float, wz: float) -> bool:
	## True when standing on the sloped wet-sand swash band bordering ocean, lake, or river-mouth water.
	var has_c2w: bool = tm.has_method("cell_center_xz")
	var cell_ctr: Vector2 = tm.call("cell_center_xz", cx, cz) if has_c2w else Vector2(-111.0 + float(cx) * 2.0, -95.0 + float(cz) * 2.0)
	for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var nx: int = cx + d.x
		var nz: int = cz + d.y
		if not bool(tm.call("in_bounds", nx, nz)):
			continue
		var ng: int = int(tm.call("get_ground", nx, nz))
		if ng == 0 or ng == 4 or ng == 5: # SEA / RIVER / POND
			var edge_x: float = cell_ctr.x + (1.0 if d.x > 0 else -1.0)
			var edge_z: float = cell_ctr.y + (1.0 if d.y > 0 else -1.0)
			var dist_edge: float = absf(wx - edge_x) if d.x != 0 else absf(wz - edge_z)
			if dist_edge <= 1.65:
				return true
	return false


func resolve_footstep_context_at(world_pos: Vector3) -> Dictionary:
	## Authoritative surface material resolver for both cutaway interiors and outdoor biomes.
	## Returns {"surface": String, "wet": bool, "foliage": bool}.
	var surf: String = "grass"
	var is_wet: bool = false
	var has_foliage: bool = false

	var ik: Variant = _resolve_isle_kernel()
	if ik != null:
		var in_st: Variant = ik.get("_interior_stage")
		if in_st != null and is_instance_valid(in_st) and bool(in_st.get("is_active")):
			if in_st.has_method("resolve_floor_surface_at"):
				surf = String(in_st.call("resolve_floor_surface_at", world_pos.x, world_pos.z))
			else:
				surf = "wood"
			return {"surface": surf, "wet": false, "foliage": false}

		var swim_st: Variant = ik.get("swim_state")
		if self == ik.get("player_actor") and swim_st != null and swim_st.is_in_water():
			var motor: Variant = ik.get("swim_motor")
			return {
				"surface": "swim", "wet": false, "foliage": false,
				"fast_stroke": motor != null and motor.is_fast_stroke,
				"diving": swim_st.is_diving(),
			}

		var tm: Variant = ik.call("_active_outdoor_map") if ik.has_method("_active_outdoor_map") else ik.get("tile_map")
		if tm != null and tm.has_method("get_ground") and tm.has_method("get_path"):
			var clk: Variant = ik.get("clock")
			var season_s: String = String(ik.call("get_visual_season_id")) if ik.has_method("get_visual_season_id") else (String(clk.call("get_season_id")) if (clk != null and clk.has_method("get_season_id")) else "summer")
			var tc: Variant = ik.get("terrain_chunks")
			var snow_shader: bool = false
			if tc != null and tc.get("mat_ground") != null:
				snow_shader = float(tc.get("mat_ground").get_shader_parameter("snow_cover")) > 0.25
			var snow_active: bool = (season_s == "winter") or snow_shader
			var is_raining: bool = ik.has_method("is_currently_raining") and bool(ik.call("is_currently_raining"))

			var c_isle: Vector2i = tm.call("world_to_cell", world_pos.x, world_pos.z)
			var cx: int = c_isle.x
			var cz: int = c_isle.y
			var g_id: int = int(tm.call("get_ground", cx, cz))
			var p_id: int = int(tm.call("get_path", cx, cz))
			var on_bridge: bool = tm.has_method("is_bridge_cell") and bool(tm.call("is_bridge_cell", cx, cz))

			if g_id == 0 and not on_bridge and world_pos.y <= -0.10:
				return {"surface": "swim", "wet": false, "foliage": false}

			# 1. Check non-blocking ground placements (outdoor rugs/mats & flowerbeds/weeds/crops)
			if tm.has_method("get_ground_placement_at"):
				var gp: Dictionary = tm.call("get_ground_placement_at", cx, cz) as Dictionary
				if not gp.is_empty():
					var gp_def: String = String(gp.get("def_id", "")).to_lower()
					var gp_kind: String = String(gp.get("kind", "")).to_lower()
					if "rug" in gp_def or gp_kind == "rug":
						return {"surface": "rug", "wet": false, "foliage": false}
					if "tatami" in gp_def or "straw" in gp_def or ("mat" in gp_def and gp_kind != "material"):
						return {"surface": "mat", "wet": false, "foliage": false}
					if gp_kind in ["flower", "weed", "crop"] or "flower" in gp_def or "weed" in gp_def or "crop" in gp_def:
						has_foliage = true

			# 2. Bridges (timber/suspension vs stone vs brick)
			if on_bridge:
				var b_cells: Dictionary = tm.get("_bridge_cells") as Dictionary if tm.get("_bridge_cells") is Dictionary else {}
				var bridges_d: Dictionary = tm.get("bridges") as Dictionary if tm.get("bridges") is Dictionary else {}
				var b_idx: int = int(tm.call("idx", cx, cz)) if tm.has_method("idx") else (cz * 112 + cx)
				var bid: String = String(b_cells.get(b_idx, ""))
				var bd: Dictionary = bridges_d.get(bid, {}) as Dictionary
				var b_style: String = String(bd.get("style", "log_bridge")).to_lower()
				if "brick" in b_style:
					surf = "brick"
				elif "stone" in b_style:
					surf = "stone"
				else:
					surf = "dock_wood"
			else:
				var rd: Dictionary = (tm.call("get_ramp_at", cx, cz) as Dictionary) if tm.has_method("get_ramp_at") else {}
				# 3. Inclines & staircases
				if not rd.is_empty():
					var r_style: String = String(rd.get("style", "stone")).to_lower()
					if "brick" in r_style:
						surf = "brick"
					elif "log" in r_style or "wood" in r_style:
						surf = "dock_wood"
					elif "natural" in r_style:
						surf = "snow" if snow_active else "dirt"
					else:
						surf = "stone"
				# 4. Harbor Pier / Airport timber deck
				elif g_id == 8: # AIRPORT_DOCK
					surf = "dock_wood"
				# 5. Constructed Paths (DIRT/DARK_DIRT/SAND/STONE/BRICK/WOOD/TERRACOTTA/CUSTOM)
				elif p_id != 0:
					match p_id:
						1, 2: surf = "dirt" # DIRT, DARK_DIRT
						3: surf = "wet_sand" if is_raining else "sand" # SAND
						4: surf = "stone" # STONE
						5, 7: surf = "brick" # BRICK, TERRACOTTA
						6: surf = "wood" # WOOD
						8: surf = "tile" # CUSTOM
						_: surf = "grass"
				# 6. Natural Terrain
				else:
					match g_id:
						7: surf = "brick" # PLAZA herringbone brick paving
						2: surf = "stone" # ROCK_SHORE coastal rock
						1: # BEACH (wet swash shoreline vs dry inland beach sand)
							if is_raining or _is_near_waterline_swash(tm, cx, cz, world_pos.x, world_pos.z):
								surf = "wet_sand"
							else:
								surf = "sand"
						_:
							surf = "snow" if snow_active else "grass"

			is_wet = is_raining and not (surf in ["snow", "swim", "wet_sand"])
			return {"surface": surf, "wet": is_wet, "foliage": has_foliage}

	# Legacy v3 scene fallback
	var root_vp := get_tree().root if get_tree() != null else null
	if root_vp != null:
		for ch in root_vp.get_children():
			var sc_l: Variant = ch.get("scene_loader")
			if sc_l != null:
				if bool(sc_l.get("is_indoor_scene")):
					surf = "wood"
				elif String(sc_l.get("scene_weather")) == "soft_snow":
					surf = "snow"
				else:
					if String(sc_l.get("scene_weather")) == "summer_rain":
						is_wet = true
					var tg: Variant = ch.get("terrain_grid")
					if tg != null and bool(tg.get("is_active")) and tg.has_method("world_to_cell") and tg.has_method("get_surface"):
						var c2: Vector2i = tg.call("world_to_cell", world_pos.x, world_pos.z)
						var sid: int = int(tg.call("get_surface", c2.x, c2.y))
						if sid == 1 or sid == 3:
							surf = "stone"
						elif sid == 2:
							surf = "dirt"
				break
	return {"surface": surf, "wet": is_wet, "foliage": has_foliage}


func _is_in_swim_water_fast() -> bool:
	var ik: Variant = _resolve_isle_kernel()
	if ik != null and self == ik.get("player_actor"):
		var swim_st: Variant = ik.get("swim_state")
		if swim_st != null and swim_st.is_in_water():
			return true
	return current_anchor_pos.y <= -0.10 and last_footstep_surface == "swim"


func _advance_footstep_cadence(disp_len: float, run_ratio: float) -> void:
	var phase_rate: float = 2.15 if _is_in_swim_water_fast() else 3.1
	_footstep_phase_rad += disp_len * phase_rate
	if _footstep_phase_rad < PI:
		return
	var ctx_d: Dictionary = {}
	while _footstep_phase_rad >= PI:
		_footstep_phase_rad -= PI
		_footstep_next_right = not _footstep_next_right
		if ctx_d.is_empty():
			ctx_d = resolve_footstep_context_at(current_anchor_pos)
		_emit_surface_footstep(ctx_d, _footstep_next_right, run_ratio, _locomotion_sneaking, false)


func emit_landing_footstep() -> void:
	var ctx_d := resolve_footstep_context_at(current_anchor_pos)
	_footstep_phase_rad = 0.28
	_footstep_next_right = not _footstep_next_right
	_emit_surface_footstep(ctx_d, _footstep_next_right, 0.85, false, true)


func _emit_surface_footstep(ctx_d: Dictionary, is_right: bool, run_ratio: float, sneaking: bool, is_landing: bool) -> void:
	var surf := String(ctx_d.get("surface", "grass"))
	var is_wet := bool(ctx_d.get("wet", false))
	var has_fol := bool(ctx_d.get("foliage", false))
	# Swimming normalizes speed to each stroke's maximum, so even slow strokes can reach 1.0.
	if ctx_d.has("fast_stroke"):
		run_ratio = 1.0 if ctx_d.fast_stroke else 0.45
		sneaking = sneaking or ctx_d.diving
	last_footstep_surface = surf
	last_footstep_wet = is_wet
	last_footstep_foliage = has_fol
	last_footstep_right_foot = is_right
	footstep_emit_count += 1
	ToyboxSfx.play_footstep_at(
		surf,
		current_anchor_pos,
		self,
		is_right,
		run_ratio,
		sneaking,
		is_wet,
		has_fol,
		is_landing
	)


func _emit_soft_footstep() -> void:
	var ctx_d := resolve_footstep_context_at(current_anchor_pos)
	_footstep_next_right = not _footstep_next_right
	_emit_surface_footstep(ctx_d, _footstep_next_right, _voxel_run_ratio, _locomotion_sneaking, false)


var _last_sprite_sig: int = 0

func _refresh_sprite_texture() -> void:
	if sprite_mat == null or _is_2d_sprite_hidden():
		return
	var blink: bool = _is_blinking_now()
	var is_walking_pose: bool = (state == State.WALKING) or (state == State.DRIVEN and _driven_moving)
	var chosen: Texture2D = tex_front
	var using_side_profile: bool = false
	var using_diag_profile: bool = false
	var strip_key: String = ""

	var seated := _uses_sitting_pose()
	if seated:
		blink = blink or active_activity_posture == "napping"
		if active_activity_posture == "sitting" and fposmod(_anim_time + blink_offset, 38.0) < 2.4:
			blink = true
		var rel_sit_yaw: float = wrapf(seat_facing_deg - cam_yaw_deg, -180.0, 180.0)
		if absf(rel_sit_yaw) <= 50.0:
			chosen = tex_sit_blink if blink else tex_sit
		elif rel_sit_yaw > 50.0 and rel_sit_yaw < 135.0:
			chosen = (tex_side_right_blink if blink else tex_side_right) if has_dedicated_side else (tex_sit_blink if blink else tex_sit)
		elif rel_sit_yaw < -50.0 and rel_sit_yaw > -135.0:
			chosen = (tex_side_left_blink if blink else tex_side_left) if has_dedicated_side else (tex_sit_blink if blink else tex_sit)
		else:
			chosen = tex_back if tex_back != null else (tex_sit_blink if blink else tex_sit)
		var target_sit_mesh: ArrayMesh = _get_or_build_sit_mesh_for(chosen, rel_sit_yaw)
		if target_sit_mesh != null:
			_sit_mesh = target_sit_mesh
			if sprite_mi.mesh != _sit_mesh:
				sprite_mi.mesh = _sit_mesh
	elif ((state == State.HOPPING_TO_SEAT or state == State.HOPPING_TO_STAND) and _hop_show_back and (_hop_timer < _hop_duration * 0.65)):
		chosen = tex_back
	elif is_walking_pose:
		var s_dir: int = _stride.side_dir()
		var d_dir: int = _stride.diag_dir()
		if has_dedicated_side and s_dir != 0:
			using_side_profile = true
			if s_dir > 0:
				chosen = tex_side_right_blink if blink else tex_side_right
				strip_key = "walk_side_strip"
			else:
				chosen = tex_side_left_blink if blink else tex_side_left
				strip_key = "walk_side_left_strip"
		elif has_dedicated_diag and d_dir != 0 and not _walk_facing_back:
			using_diag_profile = true
			if d_dir > 0:
				chosen = tex_diag_right_blink if blink else tex_diag_right
			else:
				chosen = tex_diag_left_blink if blink else tex_diag_left
		elif _walk_facing_back:
			chosen = tex_back
			strip_key = "walk_back_strip"
		else:
			chosen = tex_front_blink if blink else tex_front
			strip_key = "walk_front_strip"
	else:
		if _standing_facing_mode == "side" and has_dedicated_side and _standing_facing_dir != 0:
			chosen = (tex_side_right_blink if blink else tex_side_right) if _standing_facing_dir > 0 else (tex_side_left_blink if blink else tex_side_left)
		elif _standing_facing_mode == "diag" and has_dedicated_diag and _standing_facing_dir != 0:
			chosen = (tex_diag_right_blink if blink else tex_diag_right) if _standing_facing_dir > 0 else (tex_diag_left_blink if blink else tex_diag_left)
		elif _standing_facing_mode == "back":
			chosen = tex_back
		else:
			chosen = tex_front_blink if blink else tex_front

	var hold_m: int = _active_arm_hold_mode()
	var pose_dir_now: int = _current_pose_dir(is_walking_pose)
	var eff_hand_s: int = prop_hand_side
	if pose_dir_now in [1, 2]:
		eff_hand_s = 1
	elif pose_dir_now in [4, 5]:
		eff_hand_s = -1

	if is_walking_pose and chosen != null:
		if not strip_key.is_empty() and walk_strips.has(strip_key):
			var sd: Dictionary = walk_strips[strip_key]
			chosen = _stride.frame_from_strip(sd["texture"], chosen, int(sd["frames"]))
		else:
			chosen = _stride.frame(char_id, chosen, using_side_profile, using_diag_profile, blink, hold_m, eff_hand_s)
	elif not seated and not is_walking_pose and hold_m != Limbs.ArmMode.IDLE and _stride.has_parts():
		var held_tex := _stride.standing_hold_frame(pose_dir_now, blink, hold_m, eff_hand_s)
		if held_tex != null:
			chosen = held_tex

	# A driven resident can rest on the ground without claiming a furniture socket.
	if state == State.DRIVEN and not is_walking_pose and active_activity_posture == "napping" and tex_sit_blink != null:
		chosen = tex_sit_blink
	if not seated and chosen != null:
		_rebuild_stand_mesh_for(chosen)
		if sprite_mi.mesh != _stand_mesh:
			sprite_mi.mesh = _stand_mesh

	if chosen != _last_applied_sprite_tex:
		_last_applied_sprite_tex = chosen
		sprite_mat.set_shader_parameter("sprite_tex", chosen)
		_sync_occlusion_material(chosen)


func _finish_active_navigation(arrived_ok: bool, failure_reason: String = "") -> void:
	var done_meta: Dictionary = active_nav_meta.duplicate(true)
	if not arrived_ok:
		done_meta["reason"] = failure_reason
	var preserved_facing: Vector2 = _world_facing_xz
	var keep_facing: bool = _has_world_facing and preserved_facing.length_squared() > 0.25
	active_nav_waypoints.clear()
	active_nav_meta.clear()
	_nav_wp_idx = 0
	_enter_standing_immediate(current_anchor_pos, preserved_facing if keep_facing else Vector2.ZERO)
	last_stand_pos = current_anchor_pos
	emit_signal("move_finished", char_id, current_anchor_pos, arrived_ok)
	emit_signal("navigation_completed", char_id, current_anchor_pos, arrived_ok, done_meta)


# Brake into bends and the final stop. Collinear nav samples cost no speed.
func _walk_step(direction: Vector2, remaining: float, last: bool, delta: float) -> Vector2:
	var exit_ratio := 0.0
	if not last:
		var after := active_nav_waypoints[_nav_wp_idx + 1] - _walk_target
		var onward := Vector2(after.x, after.z).normalized()
		exit_ratio = clampf(0.56 + 0.44 * direction.dot(onward), 0.25, 1.0)
	var brake := _walk_speed / 0.19
	var runway := maxf(0.0, remaining - (0.06 if last else 0.22))
	var exit_speed := _walk_speed * exit_ratio
	var limit := minf(_walk_speed, sqrt(exit_speed * exit_speed + 2.0 * brake * runway))
	_travel_speed = minf(limit, _travel_speed + delta * _walk_speed / 0.15)
	# Bound the radius even for fast agents. Reverse commands take effect immediately.
	if _heading != Vector2.ZERO and _heading.dot(direction) > -0.35 and remaining > 0.3:
		var turn := maxf(13.0, _travel_speed / 0.14) * delta
		_heading = _heading.rotated(clampf(_heading.angle_to(direction), -turn, turn)).normalized()
	else:
		_heading = direction
	return _heading * minf(_travel_speed * delta, remaining)


func _advance_fishing_timers(delta: float, is_driven: bool) -> void:
	if _fishing_phase.is_empty() and _fishing_trophy_timer <= 0.0:
		return
	_fishing_phase_t += delta
	if _fishing_pulse_timer > 0.0:
		_fishing_pulse_timer = maxf(0.0, _fishing_pulse_timer - delta)
	if _fishing_bite_hop_timer > 0.0:
		_fishing_bite_hop_timer = maxf(0.0, _fishing_bite_hop_timer - delta)
	if _fishing_celebrate_timer > 0.0:
		_fishing_celebrate_timer = maxf(0.0, _fishing_celebrate_timer - delta)
	if _fishing_trophy_timer > 0.0:
		_fishing_trophy_timer = maxf(0.0, _fishing_trophy_timer - delta)
		if _fishing_trophy_timer <= 0.0:
			_clear_fishing_trophy()
			if not is_driven and not _fishing_phase.is_empty() and _fishing_water_pos != Vector3.ZERO and state == State.STANDING:
				_face_fishing_water_stance(_fishing_water_pos, 14.0)
	if _fishing_phase == "casting" and _fishing_phase_t >= 0.60:
		_fishing_phase = "waiting"
		_fishing_phase_t = 0.0
	elif _fishing_phase == "escaped" and _fishing_phase_t >= 0.72:
		_fishing_phase = ""
		_fishing_phase_t = 0.0
		_rig_dirty = true
	elif _fishing_phase == "landed" and _fishing_phase_t >= 1.25 and _fishing_trophy_timer <= 0.0:
		_fishing_phase = ""
		_fishing_phase_t = 0.0
		_rig_dirty = true


func set_pet_presentation(value: int) -> void:
	var next := clampi(value, PetStateScript.State.IDLE, PetStateScript.State.CRYING)
	if _pet_presentation_target == next:
		return
	_pet_presentation_target = next
	if pet_presentation_state == PetStateScript.State.IDLE and next != PetStateScript.State.IDLE:
		pet_presentation_state = next
		pet_presentation_weight = 0.0
		_pet_presentation_clock = 0.0


func clear_pet_presentation() -> void:
	pet_presentation_state = PetStateScript.State.IDLE
	pet_presentation_weight = 0.0
	_pet_presentation_target = PetStateScript.State.IDLE
	_pet_presentation_clock = 0.0


func _tick_pet_presentation(delta: float) -> void:
	var step := maxf(delta, 0.0) / PetStateScript.STATE_TRANSITION_SEC
	if pet_presentation_state != _pet_presentation_target:
		pet_presentation_weight = move_toward(pet_presentation_weight, 0.0, step)
		if pet_presentation_weight <= 0.0:
			pet_presentation_state = _pet_presentation_target
			_pet_presentation_clock = 0.0
	else:
		var target_weight := 0.0 if pet_presentation_state == PetStateScript.State.IDLE else 1.0
		pet_presentation_weight = move_toward(pet_presentation_weight, target_weight, step)
	if pet_presentation_state != PetStateScript.State.IDLE:
		_pet_presentation_clock += maxf(delta, 0.0)


func _process(delta: float) -> void:
	_anim_time += delta
	_tick_pet_presentation(delta)
	if _forced_blink_timer > 0.0:
		_forced_blink_timer = maxf(0.0, _forced_blink_timer - delta)
	if state == State.STANDING and _standing_facing_ttl > 0.0:
		_standing_facing_ttl = maxf(0.0, _standing_facing_ttl - delta)
	if _gaze_ttl > 0.0:
		_gaze_ttl = maxf(0.0, _gaze_ttl - delta)
		if _gaze_ttl <= 0.0:
			_gaze_target_world = Vector3.INF
			_gaze_happy_squint = false

	if not active_bubble_info.is_empty() and not _bubble_permanent:
		_bubble_ttl -= delta
		if _bubble_ttl <= 0.0:
			if _bubble_pages.size() > 1 and (_bubble_page_idx + 1) < _bubble_pages.size():
				_bubble_page_idx += 1
				_apply_bubble_page(
					String(active_bubble_info.get("emote", "")),
					_bubble_pages[_bubble_page_idx],
					String(active_bubble_info.get("full_text", "")),
					_bubble_page_dur,
					String(active_bubble_info.get("style", ""))
				)
			else:
				clear_pixel_bubble()

	if not _voxel_moving_now:
		_footstep_idle_s += delta
		if _footstep_idle_s >= 0.16:
			_footstep_phase_rad = PI * 0.56

	if state == State.DRIVEN:
		var cur_f: int = Engine.get_process_frames()
		if _greet_hop_timer > 0.0:
			_greet_hop_timer = maxf(0.0, _greet_hop_timer - delta)
		_advance_fishing_timers(delta, true)
		_tick_tool_action_and_fx(delta)
		if _driven_after_process and _last_driven_frame == cur_f - 1 and cur_f > 0 and _last_process_frame != cur_f:
			_last_process_frame = cur_f
			_driven_pending_dt += delta
			return
		_last_process_frame = cur_f
		if _driven_after_process and _last_driven_frame < cur_f - 1:
			_driven_after_process = false
		var dt_driven: float = delta + _driven_pending_dt
		_driven_pending_dt = 0.0
		_driven_needs_sync = false
		_apply_camera_orientation(0.0)
		_sync_attachments_transform()
		_refresh_sprite_texture()
		_sync_voxel_rig(dt_driven, false)
		return
	_tick_tool_action_and_fx(delta)

	if state == State.WALKING:
		if active_nav_meta.has("reserved_socket"):
			_seat_time_left -= delta
			var error := _seat_claim_error()
			if not error.is_empty():
				cancel_navigation(error)
				return
		var is_last_wp: bool = (_nav_wp_idx >= active_nav_waypoints.size() - 1)
		var reach_thresh: float = 0.08 if is_last_wp else 0.22
		var to_xz: Vector2 = Vector2(_walk_target.x - current_anchor_pos.x, _walk_target.z - current_anchor_pos.z)
		var dist_rem: float = to_xz.length()

		while dist_rem <= reach_thresh or (
			not is_last_wp and dist_rem < 0.70 and _passing.crowded_corner(self)
		):
			# Approach the riser before switching to the next waypoint.
			if absf(current_anchor_pos.y - _walk_target.y) > (ARRIVAL_HEIGHT_M if is_last_wp else 0.24):
				break
			if dist_rem <= reach_thresh:
				emit_signal("waypoint_reached", char_id, _nav_wp_idx, maxi(1, active_nav_waypoints.size()), current_anchor_pos)
			if _nav_wp_idx < active_nav_waypoints.size() - 1:
				_nav_wp_idx += 1
				_walk_target = active_nav_waypoints[_nav_wp_idx]
				_walk_stuck_accum = 0.0
				is_last_wp = (_nav_wp_idx >= active_nav_waypoints.size() - 1)
				reach_thresh = 0.08 if is_last_wp else 0.22
				to_xz = Vector2(_walk_target.x - current_anchor_pos.x, _walk_target.z - current_anchor_pos.z)
				dist_rem = to_xz.length()
			else:
				_finish_active_navigation(true)
				return

		var heading := _passing.guide(self, to_xz.normalized(), dist_rem, is_last_wp, delta)
		var step_vec := _walk_step(heading, dist_rem, is_last_wp, delta) * _passing.speed_scale
		var before := current_anchor_pos
		var sw_res: Dictionary = ValleyPhysicsContract.sweep_actor_step_move(
			get_world_3d(), current_anchor_pos, step_vec, 0.25, 1.76,
			0.72, 0.96, _walk_target.y)
		var next_p: Vector3 = sw_res.get("pos", current_anchor_pos)
		var held := _passing.speed_scale < 0.01 or _passing.blocks_step(before, next_p)
		_passing.waiting = _passing.waiting + delta if held else 0.0
		if held:
			_walk_stuck_accum = 0.0
			if _passing.waiting > 2.4:
				_finish_active_navigation(false, "resident_blocked")
				return
		elif next_p.distance_squared_to(current_anchor_pos) < minf(0.000004, step_vec.length_squared() * 0.25) or next_p == current_anchor_pos:
			_walk_stuck_accum += delta
			if _walk_stuck_accum > 0.28:
				var wrong_level := absf(current_anchor_pos.y - _walk_target.y) > ARRIVAL_HEIGHT_M
				_finish_active_navigation(false, "wrong_level" if wrong_level else "blocked")
				return
		else:
			_walk_stuck_accum = 0.0
			current_anchor_pos = next_p
		# Drive the cycle by the distance actually covered, after collision response.
		var displacement := current_anchor_pos - before
		var disp_xz := Vector2(displacement.x, displacement.z)
		if disp_xz.length_squared() > 0.000016:
			_world_facing_xz = disp_xz.normalized()
			_has_world_facing = true
			_voxel_moving_now = true
			_voxel_run_ratio = clampf(_travel_speed / maxf(_walk_speed, 0.1), 0.25, 1.0)
			_voxel_stride_phase = fposmod(_voxel_stride_phase + disp_xz.length() * 3.1, TAU)
		else:
			_voxel_moving_now = false
		_stride.advance(disp_xz, deg_to_rad(cam_yaw_deg))
		_walk_facing_back = _stride._back
		if disp_xz.length_squared() > 0.00001:
			_footstep_idle_s = 0.0
			_advance_footstep_cadence(disp_xz.length(), _voxel_run_ratio)
		var weight := _stride.weight_offset() * minf(1.0, _travel_speed / _walk_speed)
		var yaw := deg_to_rad(cam_yaw_deg)
		sprite_mi.position = Vector3(cos(yaw), 0, -sin(yaw)) * weight
		position = current_anchor_pos
		shadow_mi.position.y = 0.022
		_set_shadow_opacity(1.0)
		_sync_selection_ring_position(0.0)
		_apply_camera_orientation(0.0)
		_sync_attachments_transform()
		_refresh_sprite_texture()
		_sync_voxel_rig(delta, false)
		return

	if state == State.HOPPING_TO_SEAT:
		_hop_timer += delta
		var t: float = clampf(_hop_timer / _hop_duration, 0.0, 1.0)
		var st: float = t * t * (3.0 - 2.0 * t)
		position = _hop_from.lerp(_hop_to, st) + Vector3(0.0, sin(t * PI) * 0.48, 0.0)
		_pose_during_hop(st)
		if t >= 1.0:
			_forced_blink_timer = 0.14
			_enter_sitting_immediate(_hop_to)
		return

	if state == State.HOPPING_TO_STAND:
		_hop_timer += delta
		var t2: float = clampf(_hop_timer / _hop_duration, 0.0, 1.0)
		var st2: float = t2 * t2 * (3.0 - 2.0 * t2)
		position = _hop_from.lerp(_hop_to, st2) + Vector3(0.0, sin(t2 * PI) * 0.44, 0.0)
		_pose_during_hop(1.0 - st2)
		if t2 >= 1.0:
			var stand_face := _world_facing_xz
			var keep_stand_face := _has_world_facing and stand_face.length_squared() > 0.25
			_forced_blink_timer = 0.13
			_enter_standing_immediate(_hop_to, stand_face if keep_stand_face else Vector2.ZERO)
			emit_landing_footstep()
		return

	_advance_fishing_timers(delta, false)

	if state == State.STANDING:
		var hop_y: float = 0.0
		if _greet_hop_timer > 0.0:
			_greet_hop_timer = maxf(0.0, _greet_hop_timer - delta)
			var gt: float = 1.0 - (_greet_hop_timer / _greet_hop_dur)
			hop_y = sin(gt * PI) * 0.34

		var fish_hop_y: float = 0.0
		var fish_shift_px: int = 0
		if not _fishing_phase.is_empty():
			match _fishing_phase:
				"charging":
					fish_shift_px = -1
				"casting":
					var ct_b: float = clampf(_fishing_phase_t / 0.60, 0.0, 1.0)
					if ct_b < 0.36:
						fish_shift_px = -1
					elif ct_b < 0.72:
						fish_hop_y = sin(((ct_b - 0.36) / 0.36) * PI) * 0.24
						fish_shift_px = 1
				"biting":
					fish_shift_px = -1
					if _fishing_bite_hop_timer > 0.0:
						var bt: float = 1.0 - (_fishing_bite_hop_timer / 0.22)
						fish_hop_y = sin(bt * PI) * 0.26
				"reeling":
					var r_cyc: float = fposmod(_fishing_phase_t * 3.2, 1.0)
					var r_arc: float = sin(r_cyc * PI)
					fish_hop_y = r_arc * 0.16
					fish_shift_px = -2 if r_arc > 0.52 else -1
				"landed":
					pass
		if _fishing_celebrate_timer > 0.0:
			var cel_t: float = 1.0 - (_fishing_celebrate_timer / 0.56)
			fish_hop_y = maxf(fish_hop_y, absf(sin(cel_t * PI * 2.0)) * 0.32)

		hop_y = maxf(hop_y, fish_hop_y)
		if fish_shift_px != 0:
			var yaw_s: float = deg_to_rad(cam_yaw_deg)
			var c_right: Vector3 = Vector3(cos(yaw_s), 0.0, -sin(yaw_s))
			var to_wxz: Vector2 = Vector2(_fishing_water_pos.x - current_anchor_pos.x, _fishing_water_pos.z - current_anchor_pos.z)
			var w_dot: float = to_wxz.dot(Vector2(c_right.x, c_right.z))
			var dir_sgn: float = (1.0 if w_dot >= 0.0 else -1.0) if absf(w_dot) > 0.08 else float(prop_hand_side)
			sprite_mi.position = c_right * (float(fish_shift_px) * dir_sgn / PIXELS_PER_METER)
		else:
			sprite_mi.position = Vector3.ZERO

		position = current_anchor_pos + Vector3(0.0, hop_y, 0.0)
		# 锁定 1.0 整数纹理比例，杜绝非整数缩放导致最近邻采样在眼部/嘴部吃掉 1px 像素行
		sprite_mi.scale = Vector3.ONE
		shadow_mi.position.y = 0.022 - hop_y * 0.92
		_set_shadow_opacity(clampf(1.0 - hop_y * 1.4, 0.35, 1.0))
		_sync_selection_ring_position(hop_y)
		_apply_camera_orientation(0.0)
		_sync_attachments_transform(0.0)
	elif state == State.SITTING:
		position = current_anchor_pos
		# Keep the whole sprite on the same texels while idle. Blinking uses
		# texture swaps so it can animate without shifting the body or the prop.
		sprite_mi.position = Vector3.ZERO
		sprite_mi.scale = Vector3.ONE
		_sync_selection_ring_position(0.0)
		_apply_camera_orientation(0.0)
		_sync_attachments_transform(0.0)

	_refresh_sprite_texture()
	_sync_voxel_rig(delta, false)


func _sync_voxel_rig(dt: float, instant: bool = false) -> void:
	if voxel_rig == null:
		return
	if voxel_book == null:
		voxel_book = VoxelBridge.book_for_builtin(char_id)
		voxel_rig.setup(voxel_book)
		_rig_dirty = true
		_rig_pose_synced_once = false
	var tool_active: bool = is_tool_action_active()
	if sprite_mi != null:
		if voxel_rig.visible != sprite_mi.visible:
			voxel_rig.visible = sprite_mi.visible
			_rig_dirty = true
		if not voxel_rig.visible and not instant:
			return
		var act_travel_off := Vector3.ZERO
		if tool_active and _tool_action_kind in ["vault_river", "climb_cliff"]:
			var u_tr := clampf(_tool_action_t / maxf(_tool_action_dur, 0.01), 0.0, 1.0)
			act_travel_off = _tool_motion().eval_vault_or_climb_offset(_tool_action_kind, u_tr, _tool_action_delta_world)
		var want_rig_pos := Vector3(sprite_mi.position.x, 0.0, sprite_mi.position.z) + act_travel_off
		if not voxel_rig.position.is_equal_approx(want_rig_pos):
			voxel_rig.position = want_rig_pos
			_rig_dirty = true
	var in_water := false
	if sprite_mat != null:
		var nf: Variant = sprite_mat.get_shader_parameter("night_ambient_floor")
		if nf is Color:
			voxel_rig.set_night_ambient_floor(nf as Color)
		var wl_v: Variant = sprite_mat.get_shader_parameter("swim_waterline_uv")
		var sm_v: Variant = sprite_mat.get_shader_parameter("swim_submerge_mix")
		var wl := float(wl_v) if (wl_v is float or wl_v is int) else 1.0
		var sm := float(sm_v) if (sm_v is float or sm_v is int) else 0.0
		in_water = (wl < 0.99 or sm > 0.01)
		var water_world_y := (global_position.y if is_inside_tree() else current_anchor_pos.y) + 1.02 if wl < 0.99 else -999.0
		voxel_rig.set_swim_shader_params(wl, water_world_y, sm)

	var seated := _uses_sitting_pose()
	var napping_ground := (state == State.DRIVEN and not _driven_moving and active_activity_posture == "napping")
	var resting_on_bed := bool(get_meta("resting_on_bed", false)) and (active_activity_posture == "napping" or seated)
	var seat_w := _voxel_seat_weight
	if resting_on_bed:
		seat_w = 0.0
	elif state == State.SITTING or napping_ground:
		seat_w = 1.0
	elif state != State.HOPPING_TO_SEAT and state != State.HOPPING_TO_STAND:
		seat_w = 0.0
	var lying_w := 1.0 if resting_on_bed else 0.0
	var moving_flag := (state == State.WALKING and _voxel_moving_now) or (state == State.DRIVEN and _driven_moving)

	var yaw_rad := deg_to_rad(cam_yaw_deg)
	if seated or resting_on_bed:
		yaw_rad = deg_to_rad(seat_facing_deg)
	elif _has_world_facing and _world_facing_xz.length_squared() > 0.0004:
		yaw_rad = atan2(_world_facing_xz.x, _world_facing_xz.y)

	# Flattering 3D target heading: continuous smooth steering while walking (360 deg turnaround),
	# locking crisply to pixel-aligned 8-way headings (0 / +-36 / +-68 / +-135 / 180) when settled!
	var rel_yaw_raw := wrapf(rad_to_deg(yaw_rad) - cam_yaw_deg, -180.0, 180.0)
	var rel_yaw_deg := rel_yaw_raw
	var profile_head_yaw := 0.0
	if resting_on_bed:
		rel_yaw_deg = rel_yaw_raw
		profile_head_yaw = 0.0
	elif moving_flag:
		var sgn := 1.0 if rel_yaw_raw >= 0.0 else -1.0
		rel_yaw_deg = VoxelRigScript.pixel_heading_deg(rel_yaw_raw)
		var q_a := absf(rel_yaw_deg)
		if q_a == 68.0 and not _walk_facing_back:
			profile_head_yaw = -sgn * 14.0
		elif q_a == 0.0:
			profile_head_yaw = VoxelRigScript.FRONT_HEAD_YAW_DEG
	else:
		rel_yaw_deg = wrapf(roundf(rel_yaw_raw / 45.0) * 45.0, -180.0, 180.0)
		if absf(rel_yaw_deg) > 78.0 and absf(rel_yaw_deg) < 102.0 and not _walk_facing_back:
			var sgn_side := signf(rel_yaw_deg)
			rel_yaw_deg = sgn_side * 68.0
			profile_head_yaw = -sgn_side * 14.0
		elif absf(rel_yaw_deg) > 35.0 and absf(rel_yaw_deg) < 55.0:
			rel_yaw_deg = signf(rel_yaw_deg) * 36.0
		elif absf(rel_yaw_deg) < 10.0:
			profile_head_yaw = VoxelRigScript.FRONT_HEAD_YAW_DEG
	yaw_rad = deg_to_rad(cam_yaw_deg + rel_yaw_deg)

	# Dirty-guard set_pixel_perfect_mode() so idle actors do not upload 31+ uniforms every frame,
	# and compose cliff-hop squash/stretch on top of the pixel-perfect pitch-compensated base scale!
	var px_mode_dirty := (not _rig_px_mode_applied) or not is_equal_approx(_rig_px_pitch_applied, cam_pitch_deg)
	if px_mode_dirty:
		voxel_rig.set_pixel_perfect_mode(true, cam_pitch_deg)
		_rig_px_mode_applied = true
		_rig_px_pitch_applied = cam_pitch_deg
		_rig_base_scale = voxel_rig.scale
		_rig_dirty = true
	var want_rig_scale: Vector3 = _rig_base_scale * _voxel_squash_scale
	if not voxel_rig.scale.is_equal_approx(want_rig_scale):
		voxel_rig.scale = want_rig_scale
		_rig_dirty = true

	var blink_now := _is_blinking_now()
	if seated or napping_ground or resting_on_bed:
		if active_activity_posture == "napping" or resting_on_bed:
			blink_now = true
		elif active_activity_posture == "sitting" and fposmod(_anim_time + blink_offset, 38.0) < 2.4:
			blink_now = true
	if pet_presentation_state == PetStateScript.State.CRYING and pet_presentation_weight > 0.35:
		blink_now = true

	var greet_w := 0.0
	if _greet_hop_timer > 0.0 and _greet_hop_dur > 0.001:
		greet_w = sin((1.0 - clampf(_greet_hop_timer / _greet_hop_dur, 0.0, 1.0)) * PI)

	var hold_m := _active_arm_hold_mode()
	var reading_book := (equipped_prop_id == "book" and seated and not resting_on_bed and (active_activity_posture == "reading" or is_getting_up()))
	var hold_k_now := 0 if prop_hand_side >= 0 else 1
	var has_handheld_prop := not equipped_prop_id.is_empty() and equipped_prop_node != null and is_instance_valid(equipped_prop_node)
	var is_holding_umb := equipped_prop_id in ["umbrella", "rain_umbrella"]
	var umb_side_open := (
		sin(clampf((rel_yaw_deg * float(prop_hand_side) - 8.0) / 72.0, 0.0, 1.0) * PI)
		if is_holding_umb else 0.0
	)
	var seat_z_bias_eff := _sit_torso_bias if (seated and not resting_on_bed) else 0.0
	var gaze_yaw_d := 0.0
	var gaze_pitch_d := 0.0
	if _gaze_ttl > 0.0 and _gaze_target_world.is_finite() and not resting_on_bed and not moving_flag and _fishing_phase.is_empty():
		var head_orig: Vector3 = (global_position if is_inside_tree() else current_anchor_pos) + Vector3(0.0, 1.25 if seated else 1.55, 0.0)
		var to_g := _gaze_target_world - head_orig
		var dist_g_xz := Vector2(to_g.x, to_g.z).length()
		if dist_g_xz > 0.18:
			var world_g_yaw := atan2(to_g.x, to_g.z)
			var diff_g_yaw := rad_to_deg(angle_difference(yaw_rad, world_g_yaw))
			if absf(diff_g_yaw) <= 105.0:
				gaze_yaw_d = clampf(diff_g_yaw * 0.55, -24.0, 24.0)
				gaze_pitch_d = clampf(-rad_to_deg(atan2(to_g.y, maxf(0.45, dist_g_xz))) * 0.52, -18.0, 15.0)
				if _gaze_happy_squint and fposmod(_anim_time + blink_offset, 2.8) < 0.75:
					blink_now = true

	var pet_is_active: bool = (pet_presentation_state != PetStateScript.State.IDLE) or (pet_presentation_weight > 0.0001)
	var rig_world_orig: Vector3 = voxel_rig.global_position if voxel_rig.is_inside_tree() else (position + voxel_rig.position)
	var occ_floor_y: float = _compute_occlusion_floor_y() if _voxel_occlusion_enabled else -99999.0
	var occ_floor_dirty: bool = _voxel_occlusion_enabled and not is_equal_approx(occ_floor_y, _last_voxel_occ_floor_y)

	var can_skip_idle: bool = (
		not instant
		and _rig_pose_synced_once
		and not _rig_dirty
		and not moving_flag
		and not in_water
		and lying_w <= 0.001
		and _fishing_phase.is_empty()
		and not tool_active
		and not _rig_had_tool_action
		and greet_w <= 0.0001
		and not _rig_had_greet
		and not pet_is_active
		and not _rig_pet_active
		and not occ_floor_dirty
		and blink_now == _rig_last_blink
		and hold_m == _rig_last_hold_m
		and is_holding_umb == _rig_last_umb
		and is_equal_approx(umb_side_open, _rig_last_umb_open)
		and prop_hand_side == _rig_last_hand_side
		and reading_book == _rig_last_reading
		and is_equal_approx(seat_z_bias_eff, _rig_last_seat_z_bias)
		and is_equal_approx(_voxel_squash_scale.y, _rig_last_squash_y)
		and rig_world_orig.is_equal_approx(_rig_last_world_orig)
		and voxel_rig._game_yaw_initialized
		and absf(angle_difference(voxel_rig._game_yaw_rad, yaw_rad)) <= 0.0005
		and absf(voxel_rig._game_prof_head_yaw - profile_head_yaw) <= 0.05
		and absf(voxel_rig._game_gaze_yaw - gaze_yaw_d) <= 0.05
		and absf(voxel_rig._game_gaze_pitch - gaze_pitch_d) <= 0.05
		and voxel_rig._game_walk_blend <= 0.001
		and absf(voxel_rig._game_seat_blend - seat_w) <= 0.001
		and absf(voxel_rig._game_lie_blend - lying_w) <= 0.001
		and voxel_rig._game_swim_blend <= 0.001
	)
	if can_skip_idle:
		if has_handheld_prop and equipped_prop_node.has_meta("voxel_tool_3d"):
			if is_holding_umb or equipped_prop_id in ["spring_lantern_hand", "lantern", "hand_lantern"]:
				_sync_voxel_tool_attachment(0.0)
		return

	var tool_act_rig: Dictionary = _EMPTY_TOOL_ACTION
	if tool_active:
		var u_act := clampf(_tool_action_t / maxf(_tool_action_dur, 0.01), 0.0, 1.0)
		tool_act_rig = _tool_motion().eval_rig_pose(_tool_action_kind, u_act, hold_k_now, has_handheld_prop, is_holding_umb)
	_rig_pose_buf["moving"] = moving_flag
	_rig_pose_buf["stride_phase"] = _voxel_stride_phase
	_rig_pose_buf["run_ratio"] = _voxel_run_ratio
	_rig_pose_buf["seat_weight"] = seat_w
	_rig_pose_buf["seat_z_bias"] = seat_z_bias_eff
	_rig_pose_buf["lying_weight"] = lying_w
	_rig_pose_buf["reading"] = reading_book
	_rig_pose_buf["swim_active"] = in_water
	_rig_pose_buf["blinking"] = blink_now
	_rig_pose_buf["arm_hold_mode"] = hold_m
	_rig_pose_buf["holding_umbrella"] = is_holding_umb
	_rig_pose_buf["umbrella_side_open"] = umb_side_open
	_rig_pose_buf["hand_side"] = prop_hand_side
	_rig_pose_buf["fishing_phase"] = _fishing_phase
	_rig_pose_buf["fishing_phase_t"] = _fishing_phase_t
	_rig_pose_buf["tool_action"] = tool_act_rig
	_rig_pose_buf["greet_weight"] = greet_w
	_rig_pose_buf["yaw_rad"] = yaw_rad
	_rig_pose_buf["profile_head_yaw_deg"] = profile_head_yaw
	_rig_pose_buf["gaze_yaw_deg"] = gaze_yaw_d
	_rig_pose_buf["gaze_pitch_deg"] = gaze_pitch_d
	_rig_pose_buf["instant"] = instant
	voxel_rig.apply_game_pose(dt, _rig_pose_buf)
	if pet_is_active or _rig_pet_active:
		voxel_rig.apply_pet_presentation(
			PetStateScript.state_name(pet_presentation_state),
			pet_presentation_weight,
			_pet_presentation_clock
		)
		_rig_pet_active = pet_is_active
	if shadow_mi != null and voxel_rig.root_pelvis != null:
		var pel_off: Vector3 = voxel_rig.transform.basis * Vector3(voxel_rig.root_pelvis.position.x, 0.0, 0.0)
		shadow_mi.position.x = pel_off.x
		shadow_mi.position.z = 0.04 + pel_off.z
	if occ_floor_dirty:
		_last_voxel_occ_floor_y = occ_floor_y
		voxel_rig.set_occlusion_overlay(true, occ_floor_y)
	if has_handheld_prop:
		if equipped_prop_node.has_meta("voxel_tool_3d"):
			_sync_voxel_tool_attachment(0.0)
		elif reading_book or (tool_active and _tool_action_kind == "sip_drink"):
			_sync_attachments_transform(0.0)

	_rig_dirty = false
	_rig_pose_synced_once = true
	_rig_had_tool_action = tool_active
	_rig_had_greet = (greet_w > 0.0001)
	_rig_last_blink = blink_now
	_rig_last_hold_m = hold_m
	_rig_last_umb = is_holding_umb
	_rig_last_umb_open = umb_side_open
	_rig_last_hand_side = prop_hand_side
	_rig_last_reading = reading_book
	_rig_last_seat_z_bias = seat_z_bias_eff
	_rig_last_squash_y = _voxel_squash_scale.y
	_rig_last_world_orig = rig_world_orig


func _sync_voxel_tool_attachment(stride_bob: float = 0.0) -> void:
	## Lock 3D voxel tools directly into VoxelActorRig's animated 3D fist bone with zero lag,
	## shear-free orientation, natural wrist posture per tool archetype, and 1:1 shader sync!
	if prop_socket == null or equipped_prop_node == null or not is_instance_valid(equipped_prop_node) or voxel_rig == null:
		return
	# Anatomical Right hand ("右手") sits at character-local -X (arm_x_sign = -1.0); Left hand ("左手") at +X (+1.0).
	var arm_x_sign: float = -1.0 if prop_hand_side >= 0 else 1.0
	var hand_xf: Transform3D = voxel_rig.get_hand_grip_transform(prop_hand_side)
	var spec: Dictionary = IsleVoxelToolForgeScript.get_hand_pose_spec(equipped_prop_id)
	var mode_s: String = String(spec.get("mode", "hand"))
	var nudge_v: Vector3 = spec.get("grip_nudge_v", Vector3.ZERO) as Vector3
	var rot_d: Vector3 = spec.get("rot_deg", Vector3.ZERO) as Vector3
	var signed_nudge: Vector3 = Vector3(nudge_v.x * arm_x_sign, nudge_v.y, nudge_v.z)
	var grip_pos: Vector3 = hand_xf.origin + hand_xf.basis * (signed_nudge * IsleVoxelToolForgeScript.V)
	# Smoothly blend outward-showcase bias (best for front/back views) into forward-projecting profile carry
	# when facing left/right relative to the camera so near-side tools never point straight into the lens!
	var rel_cam_yaw: float = wrapf(voxel_rig.rotation.y - deg_to_rad(cam_yaw_deg), -PI, PI)
	var side_profile_w: float = clampf((absf(sin(rel_cam_yaw)) - 0.35) / 0.55, 0.0, 1.0)
	var out_bias: float = 1.0 - side_profile_w * 0.88
	var eff_char_yaw: float = voxel_rig.rotation.y + (voxel_rig.root_pelvis.rotation.y if voxel_rig.root_pelvis != null else 0.0)
	var tool_act_pose: Dictionary = {}
	var tuck_sc := 1.0
	if is_tool_action_active():
		var u_tp := clampf(_tool_action_t / maxf(_tool_action_dur, 0.01), 0.0, 1.0)
		tool_act_pose = _tool_motion().eval_tool_pose(_tool_action_kind, u_tp, arm_x_sign)
		tuck_sc = clampf(float(tool_act_pose.get("tuck_scale", 1.0)), 0.0, 1.0)

	prop_socket.visible = (tuck_sc > 0.02)
	prop_socket.scale = Vector3.ONE * maxf(tuck_sc, 0.02)
	if bool(tool_act_pose.get("active", false)) and mode_s != "rod":
		var ab: float = clampf(float(tool_act_pose.get("blend", 1.0)), 0.0, 1.0)
		var act_nudge: Vector3 = (tool_act_pose.get("nudge_v", Vector3.ZERO) as Vector3) * IsleVoxelToolForgeScript.V * ab
		var char_basis_yaw := Basis(Vector3.UP, eff_char_yaw)
		var act_pos: Vector3 = grip_pos + char_basis_yaw * act_nudge
		var act_basis: Basis = (
			char_basis_yaw
			* Basis(Vector3.UP, deg_to_rad(float(tool_act_pose.get("yaw_deg", 0.0))))
			* Basis(Vector3.BACK, deg_to_rad(float(tool_act_pose.get("roll_deg", 0.0))))
			* Basis(Vector3.RIGHT, deg_to_rad(float(tool_act_pose.get("pitch_deg", 0.0))))
		).orthonormalized()
		var rest_basis: Basis
		if mode_s == "hang":
			rest_basis = (
				Basis(Vector3.UP, eff_char_yaw + deg_to_rad(rot_d.y) * out_bias * arm_x_sign)
				* Basis(Vector3.RIGHT, deg_to_rad(rot_d.x))
				* Basis(Vector3.BACK, -deg_to_rad(rot_d.z) * out_bias * arm_x_sign)
			).orthonormalized()
		else:
			rest_basis = (
				char_basis_yaw
				* Basis(Vector3.BACK, -deg_to_rad(rot_d.z) * out_bias * arm_x_sign)
				* Basis(Vector3.RIGHT, deg_to_rad(rot_d.x) + deg_to_rad(22.0) * side_profile_w)
				* Basis(Vector3.UP, deg_to_rad(rot_d.y) * out_bias * arm_x_sign)
			).orthonormalized()
		var blended_basis: Basis = Basis(rest_basis.get_rotation_quaternion().slerp(act_basis.get_rotation_quaternion(), ab)).orthonormalized()
		prop_socket.transform = Transform3D(blended_basis, act_pos)
		var lantern_drop_a: Node3D = equipped_prop_node.get_node_or_null("LanternDrop") as Node3D
		if lantern_drop_a != null:
			var sway_la: float = sin(_anim_time * 5.2) * 0.14
			lantern_drop_a.basis = blended_basis.inverse() * char_basis_yaw * Basis(Vector3.RIGHT, sway_la)
	elif mode_s == "rod":
		var yaw_rad: float = voxel_rig.rotation.y
		var rod_pitch_rad: float = deg_to_rad(rot_d.x + 16.0 * side_profile_w) + sin(_voxel_stride_phase) * (0.055 if _voxel_moving_now else 0.0) + stride_bob * 0.25
		var rod_yaw_off_rad: float = deg_to_rad(rot_d.y) * out_bias * arm_x_sign
		var rod_roll_rad: float = -deg_to_rad(rot_d.z) * out_bias * arm_x_sign
		var show_idle_lure: bool = true

		if not _fishing_phase.is_empty() and state != State.WALKING:
			var aim_xz: Vector2 = Vector2(sin(yaw_rad), cos(yaw_rad))
			if _fishing_water_pos != Vector3.ZERO:
				var to_w: Vector2 = Vector2(_fishing_water_pos.x - current_anchor_pos.x, _fishing_water_pos.z - current_anchor_pos.z)
				if to_w.length_squared() > 0.0025:
					aim_xz = to_w.normalized()
			yaw_rad = atan2(aim_xz.x, aim_xz.y)
			rod_yaw_off_rad = 0.0
			rod_roll_rad = 0.0
			match _fishing_phase:
				"charging":
					var cr_c: float = clampf(_fishing_charge_ratio, 0.0, 1.0)
					var sm_c: float = cr_c * cr_c * (3.0 - 2.0 * cr_c)
					show_idle_lure = true
					var jitter_c: float = sin(_anim_time * 22.0) * 0.032 * sm_c
					rod_pitch_rad = lerpf(-0.22, -1.32, sm_c) + jitter_c
					rod_roll_rad = -0.36 * arm_x_sign * sm_c
					rod_yaw_off_rad = 0.24 * arm_x_sign * sm_c
				"casting":
					var ct: float = clampf(_fishing_phase_t / 0.60, 0.0, 1.0)
					show_idle_lure = (ct < 0.34)
					if ct < 0.36:
						var u: float = ct / 0.36
						var sm_u: float = u * u * (3.0 - 2.0 * u)
						rod_pitch_rad = lerpf(-0.18, -1.24, sm_u)
						rod_roll_rad = -0.34 * arm_x_sign * sm_u
						rod_yaw_off_rad = 0.24 * arm_x_sign * sm_u
					elif ct < 0.72:
						var w: float = (ct - 0.36) / 0.36
						var eo_w: float = 1.0 - pow(1.0 - w, 3.0)
						rod_pitch_rad = lerpf(-1.24, 0.56, eo_w)
						rod_roll_rad = lerpf(-0.34 * arm_x_sign, 0.0, eo_w)
						rod_yaw_off_rad = lerpf(0.24 * arm_x_sign, 0.0, eo_w)
					else:
						var st_c: float = (ct - 0.72) / 0.28
						rod_pitch_rad = lerpf(0.56, 0.14, st_c)
				"waiting":
					if _fishing_trophy_timer > 0.0:
						show_idle_lure = true
						rod_pitch_rad = -0.58
						rod_yaw_off_rad = 0.36 * arm_x_sign
					else:
						show_idle_lure = false
						rod_pitch_rad = 0.14 + sin(_anim_time * 1.85) * 0.045
						rod_yaw_off_rad = sin(_anim_time * 1.10) * 0.035
				"nibbling":
					show_idle_lure = false
					var p_age: float = maxf(0.0, 0.38 - _fishing_pulse_timer)
					var dip: float = (exp(-p_age * 5.2) * absf(sin(p_age * 24.0)) * 0.26) if _fishing_pulse_timer > 0.0 else (0.03 * sin(_fishing_phase_t * 9.0))
					rod_pitch_rad = 0.16 + dip
					rod_roll_rad = (sin(p_age * 26.0) * 0.08 * exp(-p_age * 4.5)) if _fishing_pulse_timer > 0.0 else 0.0
				"biting":
					show_idle_lure = false
					rod_pitch_rad = 0.50 + sin(_fishing_phase_t * 38.0) * 0.07
					rod_yaw_off_rad = sin(_fishing_phase_t * 29.0) * 0.045
					rod_roll_rad = cos(_fishing_phase_t * 34.0) * 0.06
				"reeling":
					show_idle_lure = false
					var p_cyc: float = fposmod(_fishing_phase_t * 3.2, 1.0)
					var pull_arc: float = sin(p_cyc * PI)
					rod_pitch_rad = lerpf(0.42, -0.36, pull_arc) + sin(_fishing_phase_t * 42.0) * 0.035
					rod_roll_rad = sin(_fishing_phase_t * 22.0) * 0.11
					rod_yaw_off_rad = sin(_fishing_phase_t * 6.4) * 0.06
				"landed":
					show_idle_lure = true
					rod_pitch_rad = -0.60 + sin(_fishing_phase_t * 10.0) * 0.06
					rod_yaw_off_rad = 0.38 * arm_x_sign
				"escaped":
					show_idle_lure = true
					rod_pitch_rad = -0.48 * exp(-_fishing_phase_t * 5.2) + sin(_fishing_phase_t * 18.0) * 0.05

		var rod_basis: Basis = (Basis(Vector3.UP, yaw_rad + rod_yaw_off_rad) * Basis(Vector3.RIGHT, rod_pitch_rad) * Basis(Vector3.BACK, rod_roll_rad)).orthonormalized()
		prop_socket.transform = Transform3D(rod_basis, grip_pos)
		var idle_lure_n: Node3D = equipped_prop_node.get_node_or_null("IdleLure") as Node3D
		if idle_lure_n != null:
			idle_lure_n.visible = show_idle_lure
			if show_idle_lure:
				# Keep dangling line & bobber hanging straight vertically under gravity!
				idle_lure_n.basis = rod_basis.inverse() * Basis(Vector3.UP, yaw_rad)
	elif mode_s == "umbrella":
		# True 3D over-the-shoulder / crown-sheltering voxel umbrella poise:
		# - Grip locked 100% inside VoxelActorRig's animated 3D fist across all 360 deg facings, walk cycles & seats
		# - Gentle backward tilt + inward crown centering keeps the plump dome centered over head/beret/ahoge,
		#   with diagonal face-corridor opening & seated headroom compensation so the face is NEVER obstructed!
		var rel_deg_u: float = rad_to_deg(rel_cam_yaw)
		var cross_u: float = sin(clampf((rel_deg_u * float(prop_hand_side) - 8.0) / 72.0, 0.0, 1.0) * PI)
		var sit_lift_u: Vector3 = Vector3(0.0, 0.14 * _voxel_seat_weight, 0.0)
		var umb_walk_pitch: float = sin(_voxel_stride_phase * 2.0) * (0.024 if _voxel_moving_now else 0.0)
		var umb_walk_roll: float = sin(_voxel_stride_phase) * (0.022 if _voxel_moving_now else 0.0)
		var umb_breath: float = sin(_anim_time * 1.8 + blink_offset) * 0.012
		var eff_roll_deg: float = lerpf(rot_d.z, -9.2, cross_u)
		var eff_pitch_deg: float = lerpf(rot_d.x, rot_d.x - 3.0, cross_u)
		var umb_basis: Basis = (
			Basis(Vector3.UP, eff_char_yaw)
			* Basis(Vector3.BACK, -deg_to_rad(eff_roll_deg) * arm_x_sign + umb_walk_roll)
			* Basis(Vector3.RIGHT, deg_to_rad(eff_pitch_deg) + umb_walk_pitch + umb_breath)
		).orthonormalized()
		prop_socket.transform = Transform3D(umb_basis, grip_pos + sit_lift_u)
	elif mode_s == "hang":
		var walk_sway: float = sin(_voxel_stride_phase) * (0.09 if _voxel_moving_now else 0.0)
		var hang_basis: Basis = (
			Basis(Vector3.UP, voxel_rig.rotation.y + deg_to_rad(rot_d.y) * out_bias * arm_x_sign)
			* Basis(Vector3.RIGHT, deg_to_rad(rot_d.x) + walk_sway)
			* Basis(Vector3.BACK, -deg_to_rad(rot_d.z) * out_bias * arm_x_sign)
		).orthonormalized()
		prop_socket.transform = Transform3D(hang_basis, grip_pos)
		var lantern_drop: Node3D = equipped_prop_node.get_node_or_null("LanternDrop") as Node3D
		if lantern_drop != null:
			var sway_l: float = sin(_anim_time * 2.8) * 0.06 + walk_sway * 0.6
			lantern_drop.basis = hang_basis.inverse() * Basis(Vector3.UP, voxel_rig.rotation.y) * Basis(Vector3.RIGHT, sway_l)
	else:
		# Classic upright-and-outward Nintendo 3D handheld carry pose locked tightly to the 3D voxel fist:
		# - Origin stays 100% glued inside the animated fist (hand_xf.origin)
		# - Front/back leans outward away from head/hair; left/right profile pitches cleanly forward ahead of fist!
		var walk_swing: float = sin(_voxel_stride_phase) * (0.12 if _voxel_moving_now else 0.0)
		var greet_boost: float = 0.0
		if _greet_hop_timer > 0.0 and _greet_hop_dur > 0.001:
			greet_boost = sin((1.0 - clampf(_greet_hop_timer / _greet_hop_dur, 0.0, 1.0)) * PI) * 0.42
		var sit_pitch: float = 0.24 if state == State.SITTING else 0.0
		var prof_pitch: float = deg_to_rad(22.0) * side_profile_w
		var carry_basis: Basis = (
			Basis(Vector3.UP, voxel_rig.rotation.y)
			* Basis(Vector3.BACK, -(deg_to_rad(rot_d.z) * out_bias + greet_boost) * arm_x_sign)
			* Basis(Vector3.RIGHT, deg_to_rad(rot_d.x) + prof_pitch + sit_pitch + walk_swing)
			* Basis(Vector3.UP, deg_to_rad(rot_d.y) * out_bias * arm_x_sign)
		).orthonormalized()
		prop_socket.transform = Transform3D(carry_basis, grip_pos)

	var rig_orig_ws: Vector3 = voxel_rig.global_position if voxel_rig.is_inside_tree() else (position + voxel_rig.position)
	IsleVoxelToolForgeScript.sync_tool_shader(
		equipped_prop_node,
		rig_orig_ws,
		voxel_rig.get_night_ambient_floor(),
		voxel_rig.is_pixel_perfect_enabled(),
		voxel_rig.get_swim_waterline_uv(),
		voxel_rig.get_swim_waterline_world_y(),
		voxel_rig.get_swim_submerge_mix()
	)


static func _disable_shadows_recursive(node: Node) -> void:
	if node is GeometryInstance3D:
		(node as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for ch in node.get_children():
		_disable_shadows_recursive(ch)


func configure_as_desktop_pet_mirror(p_cam_pitch_deg: float = -12.0, p_pixel_perfect: bool = true) -> void:
	## Turns this actor instance into a pure read-only visual mirror for Desktop Pet Mode:
	## zero simulation ticks, zero footsteps, zero physics picking, zero ground shadow, zero occlusion ghost.
	_ensure_scene_nodes_built()
	set_process(false)
	set_physics_process(false)
	cam_pitch_deg = p_cam_pitch_deg
	cam_yaw_deg = 0.0
	if shadow_mi != null:
		shadow_mi.layers = 0
		shadow_mi.visible = false
	if selection_ring_mi != null:
		selection_ring_mi.visible = false
	if bubble_mi != null:
		bubble_mi.visible = false
	if pick_body != null:
		pick_body.collision_layer = 0
		pick_body.collision_mask = 0
	set_occlusion_hint(false)
	if voxel_rig != null:
		voxel_rig.set_cast_shadow_enabled(false)
		voxel_rig.set_occlusion_overlay(false, 0.0)
		voxel_rig.set_pixel_perfect_mode(p_pixel_perfect, p_cam_pitch_deg)


func sync_desktop_pet_mirror_from(
	src: ValleyResidentActor,
	dt: float,
	catalog: ValleyCatalog,
	pet_state_override: int = PetStateScript.State.IDLE,
	pet_weight_override: float = 0.0,
	pet_clock_override: float = 0.0,
	local_hop_t: float = 0.0,
	local_hop_dur: float = 0.24,
	local_blink_bonus: bool = false,
	p_cam_pitch_deg: float = -12.0,
	instant: bool = false,
	pixel_perfect: bool = true
) -> void:
	## Mirrors live appearance, wardrobe/decals, handheld props, fishing/reading/sleeping/tool poses,
	## and companion reactions directly from the authoritative Isle player_actor without mutating it.
	if src == null or not is_instance_valid(src):
		return
	_ensure_scene_nodes_built()
	_anim_time += maxf(dt, 0.0)
	cam_pitch_deg = p_cam_pitch_deg
	cam_yaw_deg = 0.0

	# 1. Sync appearance, clothes, dyes, accessories & custom pattern decals whenever revised
	if _mirrored_appearance_rev != src.appearance_revision or voxel_book == null:
		_mirrored_appearance_rev = src.appearance_revision
		char_id = src.char_id
		character_spec = src.character_spec.duplicate(true)
		umbrella_ramp = src.umbrella_ramp
		blink_offset = src.blink_offset
		blink_period = src.blink_period
		anchor_sit_hip_m = src.anchor_sit_hip_m
		_stand_h_m = src._stand_h_m
		_sit_torso_bias = src._sit_torso_bias
		_sit_leg_adv = src._sit_leg_adv
		if src.voxel_book != null:
			var cloned_book := VoxelPaintBook.new()
			cloned_book.restore(src.voxel_book.snapshot())
			voxel_book = cloned_book
		else:
			voxel_book = VoxelBridge.book_for_builtin(char_id)
		if voxel_rig != null:
			voxel_rig.apply_book(voxel_book)
			voxel_rig.set_cast_shadow_enabled(false)
			voxel_rig.set_occlusion_overlay(false, 0.0)

	# 2. Sync live handheld prop/tool (books, fishing rods, umbrellas, tools, lanterns, drinks, painted variants)
	if equipped_prop_id != src.equipped_prop_id or prop_hand_side != src.prop_hand_side or equipped_prop_paint_ramp != src.equipped_prop_paint_ramp:
		if src.equipped_prop_id.is_empty():
			unequip_handheld_prop(false)
			prop_hand_side = src.prop_hand_side
		elif catalog != null:
			equip_handheld_prop(catalog, src.equipped_prop_id, src.prop_hand_side, src.equipped_prop_paint_ramp)
			if equipped_prop_node != null and is_instance_valid(equipped_prop_node):
				_disable_shadows_recursive(equipped_prop_node)

	# 3. Sync fishing catch trophy node when celebrating a real catch
	if src._fishing_trophy_timer > 0.0 and not src.fishing_trophy_prop_id.is_empty():
		if _mirrored_trophy_prop_id != src.fishing_trophy_prop_id or _fishing_trophy_node == null or not is_instance_valid(_fishing_trophy_node):
			_clear_fishing_trophy()
			_mirrored_trophy_prop_id = src.fishing_trophy_prop_id
			if catalog != null:
				var built_t: Node3D = _prop_forge().build_handheld_prop_node(catalog, src.fishing_trophy_prop_id, "fabric_coral", prop_hand_side)
				if built_t != null:
					built_t.name = "PetMirrorFishingTrophy"
					_disable_shadows_recursive(built_t)
					add_child(built_t)
					_fishing_trophy_node = built_t
					_fishing_trophy_timer = src._fishing_trophy_timer
					fishing_trophy_prop_id = src.fishing_trophy_prop_id
		else:
			_fishing_trophy_timer = src._fishing_trophy_timer
	elif _fishing_trophy_node != null or not _mirrored_trophy_prop_id.is_empty():
		_clear_fishing_trophy()
		_mirrored_trophy_prop_id = ""

	# 4. Copy read-only visual animation & activity state from authoritative Isle actor
	state = src.state
	active_activity_posture = src.active_activity_posture
	_driven_moving = src._driven_moving
	_voxel_moving_now = src._voxel_moving_now
	_voxel_stride_phase = src._voxel_stride_phase
	_voxel_run_ratio = src._voxel_run_ratio
	_voxel_seat_weight = src._voxel_seat_weight
	_sit_torso_bias = src._sit_torso_bias
	_fishing_phase = src._fishing_phase
	_fishing_phase_t = src._fishing_phase_t
	_fishing_charge_ratio = src._fishing_charge_ratio
	_fishing_pulse_timer = src._fishing_pulse_timer
	_fishing_bite_hop_timer = src._fishing_bite_hop_timer
	_fishing_celebrate_timer = src._fishing_celebrate_timer
	_fishing_water_pos = Vector3.ZERO
	_tool_action_kind = src._tool_action_kind
	_tool_action_t = src._tool_action_t
	_tool_action_dur = src._tool_action_dur
	_pinwheel_spin_rad = src._pinwheel_spin_rad
	var resting_on_bed := bool(src.get_meta("resting_on_bed", false)) and (active_activity_posture == "napping" or src._uses_sitting_pose())
	set_meta("resting_on_bed", resting_on_bed)

	var in_water := false
	if src.sprite_mat != null:
		var wl_v: Variant = src.sprite_mat.get_shader_parameter("swim_waterline_uv")
		var sm_v: Variant = src.sprite_mat.get_shader_parameter("swim_submerge_mix")
		var wl := float(wl_v) if (wl_v is float or wl_v is int) else 1.0
		var sm := float(sm_v) if (sm_v is float or sm_v is int) else 0.0
		in_water = (wl < 0.99 or sm > 0.01)

	var seated := src._uses_sitting_pose()
	var napping_ground := (state == State.DRIVEN and not _driven_moving and active_activity_posture == "napping")
	var seat_w := _voxel_seat_weight
	if resting_on_bed:
		seat_w = 0.0
	elif state == State.SITTING or napping_ground:
		seat_w = 1.0
	elif state != State.HOPPING_TO_SEAT and state != State.HOPPING_TO_STAND:
		seat_w = 0.0
	var lying_w := 1.0 if resting_on_bed else 0.0
	var moving_flag := (state == State.WALKING and _voxel_moving_now) or (state == State.DRIVEN and _driven_moving)
	var reading_book := (equipped_prop_id == "book" and seated and not resting_on_bed and (active_activity_posture == "reading" or is_getting_up()))

	# Combine desktop dragging override vs authoritative actor presentation
	var eff_pet_state := src.pet_presentation_state
	var eff_pet_weight := src.pet_presentation_weight
	var eff_pet_clock := src._pet_presentation_clock
	if pet_state_override != PetStateScript.State.IDLE and pet_weight_override > 0.001:
		eff_pet_state = pet_state_override
		eff_pet_weight = pet_weight_override
		eff_pet_clock = pet_clock_override

	# Flattering desktop orientation: always keeps the protagonist readable and expressive!
	var desk_yaw_deg := 0.0
	var profile_head_yaw := VoxelRigScript.FRONT_HEAD_YAW_DEG
	if eff_pet_state == PetStateScript.State.DRAGGING and eff_pet_weight > 0.15:
		desk_yaw_deg = 0.0
		profile_head_yaw = 0.0
	elif resting_on_bed:
		# Sideways cozy sleeping profile so face, closed eyes, and breathing are clearly visible
		desk_yaw_deg = 62.0
		profile_head_yaw = 0.0
	elif not _fishing_phase.is_empty():
		var side_f := 1.0 if prop_hand_side >= 0 else -1.0
		desk_yaw_deg = 34.0 * side_f
		profile_head_yaw = -10.0 * side_f
	elif reading_book:
		desk_yaw_deg = 16.0
		profile_head_yaw = -6.0
	elif moving_flag and src._has_world_facing and src._world_facing_xz.length_squared() > 0.0004:
		var wf := src._world_facing_xz.normalized()
		if absf(wf.x) > 0.22:
			var sgn := 1.0 if wf.x >= 0.0 else -1.0
			desk_yaw_deg = VoxelRigScript.pixel_heading_deg(sgn * lerpf(24.0, 56.0, clampf(absf(wf.x), 0.0, 1.0)))
			profile_head_yaw = -sgn * (14.0 if absf(desk_yaw_deg) == 68.0 else 10.0)
		elif wf.y < -0.25:
			# Walking north on the island: show lively 3/4 view instead of only the back of the head
			desk_yaw_deg = VoxelRigScript.pixel_heading_deg(32.0)
			profile_head_yaw = -10.0
		else:
			desk_yaw_deg = 0.0
			profile_head_yaw = VoxelRigScript.FRONT_HEAD_YAW_DEG
	elif seated:
		desk_yaw_deg = 14.0
		profile_head_yaw = -4.0

	var hop_y := 0.0
	var greet_w := 0.0
	if src._greet_hop_timer > 0.0 and src._greet_hop_dur > 0.001:
		var gt_s := 1.0 - clampf(src._greet_hop_timer / src._greet_hop_dur, 0.0, 1.0)
		greet_w = maxf(greet_w, sin(gt_s * PI))
		hop_y = maxf(hop_y, sin(gt_s * PI) * 0.28)
	if local_hop_t > 0.0 and local_hop_dur > 0.001:
		var gt_l := 1.0 - clampf(local_hop_t / local_hop_dur, 0.0, 1.0)
		greet_w = maxf(greet_w, sin(gt_l * PI))
		hop_y = maxf(hop_y, sin(gt_l * PI) * 0.30)
	if _fishing_bite_hop_timer > 0.0:
		var bt_m := 1.0 - clampf(_fishing_bite_hop_timer / 0.22, 0.0, 1.0)
		hop_y = maxf(hop_y, sin(bt_m * PI) * 0.22)
	if _fishing_celebrate_timer > 0.0:
		var ct_m := 1.0 - clampf(_fishing_celebrate_timer / 0.56, 0.0, 1.0)
		hop_y = maxf(hop_y, absf(sin(ct_m * PI * 2.0)) * 0.28)
	if seated or resting_on_bed:
		hop_y = 0.0

	current_anchor_pos = Vector3.ZERO
	position = Vector3(0.0, hop_y, 0.0)
	if sprite_mi != null:
		sprite_mi.position = Vector3.ZERO
		sprite_mi.scale = Vector3.ONE
		sprite_mi.visible = true

	var blink_now := src._is_blinking_now() or local_blink_bonus
	if seated or napping_ground or resting_on_bed:
		if active_activity_posture == "napping" or resting_on_bed:
			blink_now = true
		elif active_activity_posture == "sitting" and fposmod(src._anim_time + blink_offset, 38.0) < 2.4:
			blink_now = true
	if eff_pet_state == PetStateScript.State.CRYING and eff_pet_weight > 0.35:
		blink_now = true

	var hold_m := _active_arm_hold_mode()
	var hold_k_now := 0 if prop_hand_side >= 0 else 1
	var has_handheld_prop := not equipped_prop_id.is_empty() and equipped_prop_node != null and is_instance_valid(equipped_prop_node)
	var is_holding_umb := equipped_prop_id in ["umbrella", "rain_umbrella"]
	var tool_act_rig: Dictionary = {}
	if is_tool_action_active():
		var u_act := clampf(_tool_action_t / maxf(_tool_action_dur, 0.01), 0.0, 1.0)
		tool_act_rig = _tool_motion().eval_rig_pose(_tool_action_kind, u_act, hold_k_now, has_handheld_prop, is_holding_umb)

	if voxel_rig != null:
		voxel_rig.visible = true
		voxel_rig.position = Vector3.ZERO
		# Keep bright cozy desktop illumination (never crushed dark at island night) & zero world-Y water clip
		voxel_rig.set_night_ambient_floor(Color(0.97, 0.96, 0.95, 1.0))
		voxel_rig.set_swim_shader_params(1.0, -999.0, 0.0)
		voxel_rig.set_pixel_perfect_mode(pixel_perfect, p_cam_pitch_deg)
		voxel_rig.apply_game_pose(dt, {
			"moving": moving_flag,
			"stride_phase": _voxel_stride_phase,
			"run_ratio": _voxel_run_ratio,
			"seat_weight": seat_w,
			"seat_z_bias": _sit_torso_bias if (seated and not resting_on_bed) else 0.0,
			"lying_weight": lying_w,
			"reading": reading_book,
			"swim_active": in_water,
			"blinking": blink_now,
			"arm_hold_mode": hold_m,
			"holding_umbrella": is_holding_umb,
			"umbrella_side_open": (
				sin(clampf((desk_yaw_deg * float(prop_hand_side) - 8.0) / 72.0, 0.0, 1.0) * PI)
				if is_holding_umb else 0.0
			),
			"hand_side": prop_hand_side,
			"fishing_phase": _fishing_phase,
			"fishing_phase_t": _fishing_phase_t,
			"tool_action": tool_act_rig,
			"greet_weight": greet_w,
			"yaw_rad": deg_to_rad(desk_yaw_deg),
			"profile_head_yaw_deg": profile_head_yaw,
			"gaze_yaw_deg": 0.0,
			"gaze_pitch_deg": 0.0,
			"instant": instant,
		})
		voxel_rig.apply_pet_presentation(
			PetStateScript.state_name(eff_pet_state),
			eff_pet_weight,
			eff_pet_clock
		)
	if equipped_prop_id == "pinwheel" and equipped_prop_node != null and is_instance_valid(equipped_prop_node):
		var rotor := equipped_prop_node.get_node_or_null("PinwheelBlades") as Node3D
		if rotor != null:
			rotor.rotation.z = _pinwheel_spin_rad
	if equipped_prop_node != null and is_instance_valid(equipped_prop_node):
		if equipped_prop_node.has_meta("voxel_tool_3d"):
			_sync_voxel_tool_attachment(0.0)
		else:
			_sync_attachments_transform(0.0)
	if _fishing_trophy_node != null and is_instance_valid(_fishing_trophy_node):
		_sync_attachments_transform(0.0)
