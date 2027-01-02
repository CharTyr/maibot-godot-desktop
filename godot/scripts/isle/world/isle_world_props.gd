extends Node3D
class_name IsleWorldProps
## Procedural HD-2D 3D renderer for MaiValley ACNH landmarks, active-acre trees/rocks/weeds/items,
## OutdoorBuildingBuilder multi-stage houses & shops (with stone plinths & 1.0x GLB doors/windows),
## prop_camp_tent pavilions, unique ValleyCharacterMaker NPCs, 3D fishing line & ripples,
## animated mailbox red flag, and parabolic fruit drop arcs.

signal camera_anchors_ready(anchors: Dictionary)


class AnchorScan:
	var center: Vector2i
	var version: Array
	var rows := 0
	var next_prop := 0
	var ids := []
	var blossoms := PackedVector3Array()
	var perches := PackedVector3Array()
	var bank := PackedVector3Array()
	var water := PackedVector3Array()
	var falls := PackedVector3Array()
	var coast := PackedVector3Array()
	var lake_shore := PackedVector3Array()
	var tree_candidates: Array[Dictionary] = []


const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleOnboardingScript = preload("res://scripts/isle/facilities/isle_onboarding.gd")
const IsleItemModelForgeScript = preload("res://scripts/isle/world/isle_item_model_forge.gd")
const CritterSpriteForgeScript = preload("res://scripts/isle/world/isle_critter_sprite_forge.gd")
const IsleCritter3DSculpt = preload("res://scripts/isle/world/isle_critter_3d_sculpt.gd")
const IsleCritterSea3DScript = preload("res://scripts/isle/world/isle_critter_sea_3d.gd")
const IslePlant3D = preload("res://scripts/isle/world/isle_plant_3d.gd")
const IsleTree3D = preload("res://scripts/isle/world/isle_tree_3d.gd")
const IsleVillagerHousesScript = preload("res://scripts/isle/social/isle_villager_houses.gd")
const IsleHouseBlueprintScript = preload("res://scripts/isle/facilities/isle_house_blueprint.gd")
const IsleVenueSemanticsScript = preload("res://scripts/isle/facilities/isle_venue_semantics.gd")
const IsleBuildingSitesScript = preload("res://scripts/isle/facilities/isle_building_sites.gd")
const IsleClosetScript = preload("res://scripts/isle/player/isle_closet.gd")
const IsleHabitatsScript = preload("res://scripts/isle/activities/isle_habitats.gd")
const IsleFoodEcologyScript = preload("res://scripts/isle/activities/isle_food_ecology.gd")
const IsleTerrainChunksScript = preload("res://scripts/isle/world/isle_terrain_chunks.gd")
const IsleVoxelBlocksScript = preload("res://scripts/isle/world/isle_voxel_blocks.gd")
const IsleMotionScript = preload("res://scripts/isle/ui/isle_motion.gd")
const IslePhotoFrameTextureCacheScript = preload("res://scripts/isle/ui/isle_photo_frame_texture_cache.gd")
const CharacterMakerScript = preload("res://scripts/valley_character_maker.gd")
const ToyboxSfxScript = preload("res://scripts/valley_toybox_sfx.gd")
const ContextChemistryScript = preload("res://scripts/ugc_context_chemistry.gd")

## Unified 1A world proportion constants (read by IsleWorldProps, placement ghosts & peer occlusion/camera queries).
const WORLD_TREE_SCALE_BASE: float = 1.40
const WORLD_TENT_SCALE: float = 1.48
const WORLD_PAVILION_SCALE: float = 1.56
const WORLD_OUTDOOR_FURN_SCALE: float = 1.18

const _DIRS_4: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
const _DIRS_8: Array[Vector2i] = [
	Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
	Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1),
]
const _DIRS_LANE: Array[Vector2i] = [Vector2i(1, 0), Vector2i(0, 1)]

var tile_map: IsleTileMapScript
var catalog: ValleyCatalog
var db: IsleContentDBScript

var _landmarks_root: Node3D
var _events_root: Node3D
var _props_root: Node3D
var _bridges_root: Node3D
var _flora_root: Node3D
var _npcs_root: Node3D
var _critters_root: Node3D
var _fx_root: Node3D
var _voxel_blocks: IsleVoxelBlocksScript = null
var _manual_roof_cutaway: bool = false
var _auto_building_roof_cutaway: bool = false
var _building_roof_entries: Array[Dictionary] = []
var _building_roof_registered: Dictionary = {} # group_instance_id -> true
const _ROOF_CROWN_BLOCKS: Dictionary = {
	"chimney_stone": true,
	"roof_dormer_gable": true,
	"roof_weathervane_spire": true,
	"roof_skylight_glass": true,
}
const _ROOF_CAM_SIGHT_DIR: Vector3 = Vector3(0.0, 0.4771588, 0.8788171) # -28.5 deg MaiValley sightline toward camera (+Y, +Z)
const _ROOF_CUTAWAY_LIFT_M: float = 0.30
const _ROOF_CUTAWAY_ANIM_SEC: float = 0.13
var _context_chemistry = null
var _ghost_node: Node3D
var _seaplane_node: Node3D
var _seaplane_propeller: Node3D
var _lake_boat_node: Node3D = null
var _lake_boat_flag_pivot: Node3D = null
var _harbor_return_bollard_pos: Vector3 = Vector3.INF
var _was_tour_island_npcs: bool = false
var _plaza_bench_info: Dictionary = {}
var _harbor_windsock_pivot: Node3D = null
var _harbor_buoy_node: Node3D = null
var _campfire_flame: Node3D
var _campfire_light: OmniLight3D
var _island_flag_rigs: Array[Dictionary] = [] # [{pivot: Node3D, mi: MeshInstance3D}]
var _bridge_nodes: Dictionary = {} # bridge_id -> Node3D
var _town_hall_ref: Variant = null
var _villagers_ref: Variant = null
var _bobber_node: Node3D
var _fishing_line_mi: MeshInstance3D
var _splash_ring_a: MeshInstance3D
var _splash_ring_b: MeshInstance3D
var _extra_bobbers: Dictionary = {} # cid -> {bobber, line, ring_a, ring_b, last_state}
var _fish_aim_ring: MeshInstance3D = null
var _fish_aim_dots: Array[MeshInstance3D] = []
var _fish_aim_mat_ok: StandardMaterial3D = null
var _fish_aim_mat_bad: StandardMaterial3D = null
var _mailbox_flag_pivot: Node3D = null
var _mailbox_holder: Node3D = null
var _mailbox_flag_raised: bool = false
var _mailbox_flag_tween: Tween = null
var _mailbox_wobble_t: float = 0.0
var _campfire_nodes: Array[Node3D] = []
var _campfire_embers: Array[Dictionary] = []
var _campfire_ember_pool_hi: Array[MeshInstance3D] = []
var _campfire_ember_pool_lo: Array[MeshInstance3D] = []
var _campfire_ember_acc: float = 0.0
var _campfire_crackle_cd: float = 0.9
var _outdoor_glow_fac: float = 0.0
var _ceremony_puffs: Array[Dictionary] = []
var _chimney_smoke_shader: Shader = null
var _bug_shadow_shader: Shader = null
var _listener_world_pos: Vector3 = Vector3.ZERO
var _has_listener_pos: bool = false
var _spinning_wheel_pivot: Node3D = null
var _otter_node: Node3D = null
var _design_ground_nodes: Dictionary = {} # "cx,cz" -> {node, design_id, rev}
var _meteor_streaks: Array[Dictionary] = [] # [{node, start, end, t, dur}]
var _wish_stars: Array[Dictionary] = [] # [{node, center, angle, t, dur}]
var _visitors_today_cache: Array[String] = []

var _prop_nodes: Dictionary = {} # placement_id -> Node3D
var hidden_edit_pid: String = "" # Placement currently hidden while rotating/moving in Outdoor Decor mode
var _acre_flora_nodes: Dictionary = {} # Vector2i acre -> Node3D
var _flora_mm_nodes: Dictionary = {} # "flora_id|variant" -> MultiMeshInstance3D
var _flora_batches_dirty: bool = false
var _prop_mm_proto_cache: Dictionary = {} # cache_key -> {mesh: ArrayMesh, cast_shadow: int, child_xf: Transform3D}
var _cleared_ambient_flora_ref: Dictionary = {}
var _cleared_flora_by_acre: Dictionary = {}
var _npc_actors: Dictionary = {} # npc_id -> ValleyResidentActor
var _residents_ref: Variant = null
var _homes_ref: Variant = null
var _indoor_world_ref: Variant = null
var _guest_hero_home_ref: Variant = null
var _venue_building_nodes: Dictionary = {} # placement_id -> {home_id, bldg, last_lit, last_damp_q}
var _stall_lamp_nodes: Dictionary = {} # placement_id -> {node, lamp, manager_cid, last_lit, last_damp_q}
var _venue_lamp_sync_acc: float = 0.0
var _venue_sign_tex_cache: Dictionary = {} # "design_id|rev" -> ImageTexture

const STALL_LAMP_ITEM_IDS: Array[String] = [
	"furn_open_market_stall",
	"furn_wood_signpost",
	"furn_cafe_chalkboard_stand",
]
const STALL_LAMP_RADIUS_M: float = 5.0
const STALL_LAMP_MAX_DY_M: float = 2.4


func set_indoor_world_ref(iw: Variant) -> void:
	_indoor_world_ref = iw


func set_guest_hero_home(h: Variant) -> void:
	_guest_hero_home_ref = h
var _fish_nodes: Dictionary = {} # shadow_uid -> Node3D
var _bug_nodes: Dictionary = {} # bug_uid -> Node3D
var _shake_anims: Dictionary = {} # placement_id -> float remaining_sec
var _tree_fall_anims: Array[Dictionary] = [] # [{yaw_piv, tilt_piv, dir_xz, base_pos, t, dur, landed}]
var _drop_arcs: Array[Dictionary] = [] # [{node, start, end, t, dur}]
var _craft_puffs: Array[Dictionary] = [] # [{node, vel, t, dur}]
var _building_footprints: Array[Vector4] = [] # [cx, cz, hx, hz] for meadow_grass bldg_rects/shelter_rects!
var _boundary_tree_spots: Array[Vector4] = [] # [wx, wz, wy, style+scale] for meadow_grass tree_bases!
var _mat_ground_ref: ShaderMaterial = null
var _last_ground_sync_pos: Vector3 = Vector3(9999.0, 0.0, 9999.0)
var _cabin_ghost_node: Node3D = null
var _cabin_ghost_style_idx: int = -999
var _home_ghost: Node3D
var _home_ghost_sig: String = ""
var _cabin_ghost_on_plaza: bool = false
var lightweight_visuals := false
var _last_is_tour_island: bool = false
var _mat_palette: ShaderMaterial
var _mat_line: StandardMaterial3D
var _mat_splash: StandardMaterial3D
var _time_acc: float = 0.0
var _last_center_acre: Vector2i = Vector2i(-99, -99)
var _last_center_radius: int = -1
var _camera_view_acre: Vector2i = Vector2i(-99, -99)
var _camera_view_radius: int = 1
# One camera target at a time. Explicit world edits and scene setup can drain synchronously.
const CAMERA_STREAM_BUDGET_USEC := 1400
var _palm_ctx: IsleCritter3DSculpt.SculptCtx
var _palm_key := ""
var _palm_part := 0
var _stream_version: Array = []
var _stream_pending := false
var _anchor_scan: AnchorScan
var _stream_refresh := false
var _refreshing_adj_buildings := false
var _stream_props: Array[String] = []
var _stream_flora: Array[Vector2i] = []
var _stream_retire: Array[String] = []
var _stream_started_usec := 0
var stream_last_slice_usec := 0
var stream_max_slice_usec := 0
var stream_total_slices := 0
var stream_retargets := 0
var _last_cam_pitch: float = -28.5
var _last_cam_yaw: float = 0.0
var _concert_stage_root: Node3D = null
var _concert_stage_light: OmniLight3D = null
var _concert_stage_light_glow_scale: float = 1.0
var _concert_notes: Array[Dictionary] = []
var _concert_bokeh: Array[Dictionary] = []
var _concert_note_acc: float = 0.0
var _concert_playing: bool = false
var _concert_active: bool = false
var _lily_pivots: Array[Dictionary] = []
var _concert_spectator_ids: Array[String] = []
var _cafe_sign_pivot: Node3D = null
var _harbor_cafe_occ_count: int = 0
var _harbor_cafe_render_hour: float = 12.0
var _harbor_cafe_occ_plaque: Node3D = null
var _harbor_cafe_occ_label: Label3D = null
var _harbor_cafe_plaque_suppressed_for_capture: bool = false
var _harbor_cafe_plaque_pre_suppress_vis: bool = false
var _harbor_cafe_window_panes: Array[MeshInstance3D] = []
var _harbor_cafe_window_lights: Array[OmniLight3D] = []
var _harbor_clock_tower_root: Node3D = null
var _harbor_clock_hour_hand: Node3D = null
var _harbor_clock_min_hand: Node3D = null
var _harbor_clock_bell_pivot: Node3D = null
var _harbor_clock_bell_swing_t: float = 0.0
var _harbor_clock_bell_chime_count: int = 0
var _harbor_clock_board_holder: Node3D = null
var _harbor_clock_led_tex: ImageTexture = null
var _harbor_clock_led_img: Image = null
var _harbor_clock_led_last_txt: String = ""
var _harbor_clock_led_last_celeb: bool = false
var _harbor_clock_led_light: OmniLight3D = null
var _harbor_clock_last_dt: Dictionary = {}
var _harbor_clock_nye_active: bool = false
var _harbor_clock_nye_text: String = ""
var _harbor_clock_nye_celeb: bool = false
var _terraform_cursor: Node3D = null
var _terraform_cursor_target: Vector3 = Vector3.ZERO
var _terraform_cursor_shake_t: float = 0.0
var _terraform_cursor_state: String = ""
var _managed_outdoor_lights: Array[Dictionary] = [] # [{light: OmniLight3D, pid: String, base_e: float}]
var _m8_festival_root: Node3D = null
var _m8_festival_sig: String = ""
var _m8_led_tex: ImageTexture = null
var _m8_led_last_txt: String = ""
var _m8_petal_nodes: Dictionary = {}
var _m8_firework_nodes: Dictionary = {}
var _m8_sakura_tinted: bool = false
var _current_season_id: String = "summer"
var seasonal_tree_rebuild_count: int = 0
var first_tree_spawn_season: String = ""
var first_tree_spawn_sakura: bool = false
var first_horizon_season: String = ""
var first_horizon_sakura: bool = false
var _m8_fw_shader: Shader = null
var _stale_keys_buf: Array = []

const PREWARM_IDLE_DEADZONE_M: float = 0.15
const PREWARM_TELEPORT_JUMP_M: float = 24.0
const PREWARM_MAX_BUILDS_HARD_CAP: int = 1
const PREWARM_DEFAULT_BUDGET_MS: float = 8.0

const _PREWARM_NOOP_NO_MAP: Dictionary = {"built": 0, "skipped_reason": "no_map", "kind": "", "key": "", "acre": Vector2i(-1, -1), "ms": 0.0}
const _PREWARM_NOOP_IDLE: Dictionary = {"built": 0, "skipped_reason": "idle", "kind": "", "key": "", "acre": Vector2i(-1, -1), "ms": 0.0}
const _PREWARM_NOOP_BUDGET: Dictionary = {"built": 0, "skipped_reason": "budget_zero", "kind": "", "key": "", "acre": Vector2i(-1, -1), "ms": 0.0}
const _PREWARM_NOOP_TELEPORT: Dictionary = {"built": 0, "skipped_reason": "teleport_reset", "kind": "", "key": "", "acre": Vector2i(-1, -1), "ms": 0.0}
const _PREWARM_NOOP_GUARD: Dictionary = {"built": 0, "skipped_reason": "frame_budget_cooldown", "kind": "", "key": "", "acre": Vector2i(-1, -1), "ms": 0.0}
const _PREWARM_NOOP_COMPLETE: Dictionary = {"built": 0, "skipped_reason": "complete", "kind": "", "key": "", "acre": Vector2i(-1, -1), "ms": 0.0}

var _tree_prewarm_specs_by_acre: Dictionary = {} # Vector2i -> Array[Dictionary]
var _tree_prewarm_index_sig: String = ""
var _prewarm_map_id: int = 0
var _prewarm_map_epoch: int = -1
var _prewarm_season_sig: String = ""
var _prewarm_has_last_pos: bool = false
var _prewarm_last_cur_pos: Vector3 = Vector3.ZERO
var _prewarm_last_dir_xz: Vector2 = Vector2.ZERO
var _prewarm_last_look_acre: Vector2i = Vector2i(-99, -99)
var _prewarm_cooldown_frames: int = 0
var _prewarm_complete_valid: bool = false
var _prewarm_complete_cur_acre: Vector2i = Vector2i(-99, -99)
var _prewarm_complete_look_acre: Vector2i = Vector2i(-99, -99)
var _prewarm_complete_radius: int = -1
var _prewarm_complete_sig: String = ""
var _prewarm_complete_tree_cache_n: int = 0
var _prewarm_complete_root_cache_n: int = 0
var prewarm_total_builds: int = 0
var prewarm_tree_builds: int = 0
var prewarm_root_builds: int = 0
var prewarm_palm_builds: int = 0
var prewarm_total_build_ms: float = 0.0
var prewarm_last_build_ms: float = 0.0
var prewarm_max_build_ms: float = 0.0
var prewarm_last_key: String = ""
var prewarm_last_kind: String = ""
var prewarm_last_acre: Vector2i = Vector2i(-1, -1)
var prewarm_teleport_resets: int = 0
var prewarm_budget_guard_skips: int = 0
var _last_player_cast_state: String = ""
var _last_primary_cast_cid: String = "clover"
var _ember_shared_mesh: BoxMesh = null
var _ember_mat_hi: StandardMaterial3D = null
var _ember_mat_lo: StandardMaterial3D = null

# Compact hot-path sublists & shared primitive/mesh/material caches (eliminating per-frame scans & allocs)
var _animated_sea_props: Dictionary = {} # placement_id -> Node3D (live_sea_3d inner node)
var _animated_bug_props: Dictionary = {} # placement_id -> Dictionary {node, is_fly}
var _animated_habitat_props: Dictionary = {} # placement_id -> {node, bounds, fish_sprites, sea_entries, bug_entries, activity_pct}
var _animated_creel_props: Dictionary = {} # placement_id -> {node, buoy, base_y, ready, phase}
var _billboard_props: Dictionary = {} # placement_id -> Node3D
var _billboard_bugs: Dictionary = {} # bug_uid -> Node3D
var _rock_pools_root: Node3D = null
var _rock_pool_nodes: Array[Node3D] = []
var _rock_pool_cells: Array[Vector2i] = []
var _rock_pool_sig: String = ""
var _plaza_easel_node: Node3D = null
var _plaza_easel_info: Dictionary = {}
var _plaza_easel_sig: String = ""
var _plaza_easel_blocked_map: IsleTileMapScript = null
var _ugc_registry_ref: Variant = null
var _designs_ref: Variant = null
const Landscape = preload("res://scripts/isle/world/isle_landscape.gd")
const Layout = preload("res://scripts/isle/activities/isle_outdoor_layout.gd")
var hero: Node3D
var raining := false
var _tour_crate_node: Node3D = null
var _tour_crate_world_pos: Vector3 = Vector3.INF
var _tour_crate_last_sig: String = ""
const TREE_BLOCK_TILES := 4
const TREE_BLOCK_COLS := IsleTileMapScript.WIDTH / TREE_BLOCK_TILES
const TREE_BLOCK_ROWS := IsleTileMapScript.HEIGHT / TREE_BLOCK_TILES
const TREE_BLOCK_M := TREE_BLOCK_TILES * IsleTileMapScript.TILE_SIZE_M
const TREE_GROUND_RADIUS_M := 3.2
var _tree_base_texture: ImageTexture
var _tree_spots_cache_sig: String = ""
var _last_chemistry_sig: String = ""
var _cached_rod_tip_actor: WeakRef = null
var _cached_rod_tip_node: WeakRef = null
var _fish_shadow_mesh_cache: Dictionary = {} # sh_sz -> {body, pfin_l, pfin_r, tail, dorsal}
var _fish_sh_mat_body: StandardMaterial3D = null
var _fish_sh_mat_fin: StandardMaterial3D = null
var _fish_sh_mat_dorsal: StandardMaterial3D = null
var _bug_shadow_plane_norm: PlaneMesh = null
var _bug_shadow_plane_swarm: PlaneMesh = null
var _shared_box_meshes: Dictionary = {} # "w|h|d" -> BoxMesh
var _shared_box_mats: Dictionary = {} # "rgba|em" -> StandardMaterial3D
# Two read-only variants (lit/unlit). All landmark colors live in the mesh vertices.
static var _shared_merged_std_mats: Dictionary = {}
var _chimney_smoke_mat: ShaderMaterial = null
var _chimney_smoke_quads: Dictionary = {} # "%.2f" -> QuadMesh
var _tf_mat_line: StandardMaterial3D = null
var _tf_mat_corner: StandardMaterial3D = null
var _tf_mat_fill: StandardMaterial3D = null
var _m8_led_img: Image = null
var _m8_fw_quad: QuadMesh = null
var _m8_fw_quads: Dictionary = {} # "%.2f" -> QuadMesh
var _m8_fw_design_tex_cache: Dictionary = {} # "did|rev" -> {tex, dim}
var _design_plane_mesh: PlaneMesh = null
var _design_mat_cache: Dictionary = {} # "did|rev" -> StandardMaterial3D
var _design_mm_nodes: Dictionary = {} # "did|rev" -> MultiMeshInstance3D
var _design_ground_sig: String = ""

const _M8_FW_PAL_PAIRS := [
	[Color("#FF6848"), Color("#FFD24C")],
	[Color("#4CE09B"), Color("#FFE066")],
	[Color("#5CB8FF"), Color("#FFD85C")],
	[Color("#FF6FA8"), Color("#FFE678")],
]


func setup(
	p_tile_map: IsleTileMapScript,
	p_catalog: ValleyCatalog,
	p_db: IsleContentDBScript,
	p_initial_season_id: String = "",
	p_initial_sakura: bool = false
) -> void:
	tile_map = p_tile_map
	catalog = p_catalog
	db = p_db
	var init_s := p_initial_season_id.strip_edges().to_lower()
	if not init_s.is_empty():
		_current_season_id = init_s
	_m8_sakura_tinted = p_initial_sakura and (_current_season_id != "autumn" and _current_season_id != "winter")
	seasonal_tree_rebuild_count = 0
	first_tree_spawn_season = ""
	first_tree_spawn_sakura = false
	first_horizon_season = ""
	first_horizon_sakura = false
	reset_predictive_tree_prewarm(true)
	if catalog != null:
		IsleCritter3DSculpt.register_catalog(catalog)
		_mat_palette = catalog.get_surface_material("palette", "warm", {}, false)
	_mat_line = StandardMaterial3D.new()
	_mat_line.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat_line.albedo_color = Color("#FAF8F0")
	_mat_splash = StandardMaterial3D.new()
	_mat_splash.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat_splash.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat_splash.albedo_color = Color(0.98, 0.97, 0.94, 0.72)

	_landmarks_root = Node3D.new()
	_landmarks_root.name = "IsleLandmarks"
	add_child(_landmarks_root)
	_events_root = Node3D.new()
	_events_root.name = "IsleEvents"
	add_child(_events_root)
	_props_root = Node3D.new()
	_props_root.name = "IsleDynamicProps"
	add_child(_props_root)
	_bridges_root = Node3D.new()
	_bridges_root.name = "IsleBridges3D"
	add_child(_bridges_root)
	_flora_root = Node3D.new()
	_flora_root.name = "IsleAmbientFlora"
	add_child(_flora_root)
	_npcs_root = Node3D.new()
	_npcs_root.name = "IsleNpcs"
	add_child(_npcs_root)
	_critters_root = Node3D.new()
	_critters_root.name = "IsleLivingCritters"
	add_child(_critters_root)
	_fx_root = Node3D.new()
	_fx_root.name = "IsleWorldFx"
	add_child(_fx_root)
	_rock_pools_root = Node3D.new()
	_rock_pools_root.name = "IsleLowTideRockPools"
	add_child(_rock_pools_root)
	_voxel_blocks = IsleVoxelBlocksScript.new()
	_voxel_blocks.name = "IsleVoxelBlocks3D"
	add_child(_voxel_blocks)
	_voxel_blocks.setup(tile_map, catalog, _homes_ref)
	_context_chemistry = null


func _exit_tree() -> void:
	_managed_outdoor_lights.clear()
	_animated_sea_props.clear()
	_animated_bug_props.clear()
	_animated_habitat_props.clear()
	_animated_creel_props.clear()
	_billboard_props.clear()
	_venue_building_nodes.clear()
	_stall_lamp_nodes.clear()
	_venue_sign_tex_cache.clear()
	_venue_lamp_sync_acc = 0.0
	_billboard_bugs.clear()
	_rock_pool_nodes.clear()
	_rock_pool_cells.clear()
	if _plaza_easel_blocked_map != null and _plaza_easel_blocked_map.has_method("clear_runtime_blocked_cell"):
		_plaza_easel_blocked_map.clear_runtime_blocked_cell("plaza_easel")
	_plaza_easel_blocked_map = null
	_plaza_easel_node = null
	_plaza_easel_sig = ""
	_plaza_easel_info.clear()
	_voxel_blocks = null
	_ugc_registry_ref = null
	_designs_ref = null
	_island_flag_rigs.clear()
	_tree_base_texture = null
	_tree_spots_cache_sig = ""
	reset_predictive_tree_prewarm()
	_tree_prewarm_specs_by_acre.clear()
	_tree_prewarm_index_sig = ""
	_fish_shadow_mesh_cache.clear()
	_shared_box_meshes.clear()
	_shared_box_mats.clear()
	_chimney_smoke_quads.clear()
	_m8_fw_design_tex_cache.clear()
	_design_mat_cache.clear()
	_design_mm_nodes.clear()
	_flora_mm_nodes.clear()
	_flora_batches_dirty = false
	_prop_mm_proto_cache.clear()
	_extra_bobbers.clear()
	IslePlant3D.clear_cache()
	IsleTree3D.clear_cache()
	IsleCritterBug3D.clear_cache()
	IsleCritterSea3DScript.clear_cache()
	CritterSpriteForgeScript.clear_caches()
	IsleItemModelForgeScript.clear_cache()
	IsleCritter3DSculpt.clear_catalog()


func sync_npcs_to_camera(pitch_deg: float, yaw_deg: float) -> void:
	_last_cam_pitch = pitch_deg
	_last_cam_yaw = yaw_deg
	for a_v in _npc_actors.values():
		var a: ValleyResidentActor = a_v as ValleyResidentActor
		if a != null and is_instance_valid(a):
			a.sync_to_camera(pitch_deg, yaw_deg)
	if not _billboard_bugs.is_empty():
		var stale_bb: Array = []
		for bid_k in _billboard_bugs:
			var bn: Node3D = _billboard_bugs[bid_k] as Node3D
			if bn != null and is_instance_valid(bn):
				CritterSpriteForgeScript.sync_billboard_to_camera(bn, pitch_deg, yaw_deg)
			else:
				stale_bb.append(bid_k)
		for sk in stale_bb:
			_billboard_bugs.erase(sk)
	if not _billboard_props.is_empty():
		var stale_bp: Array = []
		for pid_k in _billboard_props:
			var pn: Node3D = _billboard_props[pid_k] as Node3D
			if pn != null and is_instance_valid(pn):
				CritterSpriteForgeScript.sync_billboard_to_camera(pn, pitch_deg, yaw_deg)
			else:
				stale_bp.append(pid_k)
		for sk in stale_bp:
			_billboard_props.erase(sk)
	for arc in _drop_arcs:
		var an := arc.get("node", null) as Node3D
		if an != null and is_instance_valid(an) and an.has_meta("critter_2d_billboard"):
			CritterSpriteForgeScript.sync_billboard_to_camera(an, pitch_deg, yaw_deg)
	if _context_chemistry != null and is_instance_valid(_context_chemistry) and _context_chemistry.has_method("sync_to_camera"):
		_context_chemistry.sync_to_camera(pitch_deg, yaw_deg)


func get_npc_actor(npc_id: String) -> ValleyResidentActor:
	if _npc_actors.has(npc_id) and is_instance_valid(_npc_actors[npc_id]):
		return _npc_actors[npc_id] as ValleyResidentActor
	return null


func set_listener_world_pos(pos: Vector3) -> void:
	_listener_world_pos = pos
	_has_listener_pos = true


func get_nearest_lit_campfire_distance(listener_pos: Vector3) -> float:
	if _campfire_nodes.is_empty() or not listener_pos.is_finite():
		return 999.0
	var main_lit := (_campfire_flame == null or (is_instance_valid(_campfire_flame) and _campfire_flame.visible))
	var best_d := 999.0
	for cf_n in _campfire_nodes:
		if cf_n == null or not is_instance_valid(cf_n) or not cf_n.is_inside_tree():
			continue
		if cf_n.name == "PlazaCampfire" and not main_lit:
			continue
		best_d = minf(best_d, cf_n.global_position.distance_to(listener_pos))
	return best_d


func _resolve_listener_pos() -> Vector3:
	if _has_listener_pos:
		return _listener_world_pos
	var root_vp := get_tree().root if (is_inside_tree() and get_tree() != null) else null
	if root_vp != null:
		for ch in root_vp.get_children():
			var ik: Variant = ch.get("isle_kernel")
			if ik != null:
				var pa: Variant = ik.get("player_actor")
				if pa is Node3D and is_instance_valid(pa):
					return (pa as Node3D).global_position
	if is_inside_tree() and get_viewport() != null:
		var cam := get_viewport().get_camera_3d()
		if cam != null:
			var fwd := -cam.global_basis.z
			if absf(fwd.y) > 0.08:
				var t_hit := clampf(-cam.global_position.y / fwd.y, 1.0, 24.0)
				return cam.global_position + fwd * t_hit
			return cam.global_position
	return Vector3.ZERO


func apply_actor_atmosphere_tint(player_act: Node3D, night_floor: Color, bubble_tint: Color) -> void:
	## Synchronizes time-of-day/weather night ambient floor & speech-bubble ambient tint across player & all NPC actors!
	var actors: Array = []
	if player_act != null and is_instance_valid(player_act):
		actors.append(player_act)
	for nid in _npc_actors.keys():
		var a: Variant = _npc_actors[nid]
		if a != null and is_instance_valid(a):
			actors.append(a)
	for act in actors:
		if act is ValleyResidentActor:
			var va := act as ValleyResidentActor
			if va.sprite_mat != null:
				va.sprite_mat.set_shader_parameter("night_ambient_floor", night_floor)
			va.set_bubble_ambient_tint(bubble_tint)
		else:
			var sm: Variant = act.get("sprite_mat")
			if sm is ShaderMaterial:
				(sm as ShaderMaterial).set_shader_parameter("night_ambient_floor", night_floor)
			if act.has_method("set_bubble_ambient_tint"):
				act.call("set_bubble_ambient_tint", bubble_tint)


func set_mailbox_flag_raised(raised: bool) -> void:
	var changed := (raised != _mailbox_flag_raised)
	_mailbox_flag_raised = raised
	if _mailbox_flag_pivot == null or not is_instance_valid(_mailbox_flag_pivot):
		return
	if _mailbox_flag_tween != null and is_instance_valid(_mailbox_flag_tween):
		_mailbox_flag_tween.kill()
		_mailbox_flag_tween = null
	var target_rot := Vector3(0.0, 0.0, -3.0) if raised else Vector3(0.0, 0.0, 84.0)
	if changed and _mailbox_flag_pivot.is_inside_tree() and DisplayServer.get_name() != "headless":
		var tw := _mailbox_flag_pivot.create_tween()
		if raised:
			tw.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			tw.tween_property(_mailbox_flag_pivot, "rotation_degrees", target_rot, 0.28)
		else:
			tw.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
			tw.tween_property(_mailbox_flag_pivot, "rotation_degrees", target_rot, 0.22)
		_mailbox_flag_tween = tw
	else:
		_mailbox_flag_pivot.rotation_degrees = target_rot


func wobble_mailbox() -> void:
	_mailbox_wobble_t = 0.45


func get_player_mailbox_world_pos() -> Vector3:
	if _mailbox_holder != null and is_instance_valid(_mailbox_holder) and _mailbox_holder.is_inside_tree():
		return _mailbox_holder.global_position
	return Vector3.INF


func spawn_drop_arc(start_world: Vector3, end_world: Vector3, item_id: String) -> void:
	if _fx_root == null or DisplayServer.get_name() == "headless":
		return
	var node := IsleItemModelForgeScript.build_item_model(item_id, db, catalog)
	node.scale = Vector3.ONE * 0.78
	node.position = start_world
	_fx_root.add_child(node)
	if node.has_meta("critter_2d_billboard"):
		CritterSpriteForgeScript.sync_billboard_to_camera(node, _last_cam_pitch, _last_cam_yaw)
	_drop_arcs.append({
		"node": node,
		"start": start_world,
		"end": end_world,
		"t": 0.0,
		"dur": 0.78,
		"multi_bounce": true,
		"bounced": false,
	})


func spawn_action_puff(world_pos: Vector3, kind: String = "dust") -> void:
	## Cozy pixel burst puffs for tool hits, digging, chopping, rock mining & drop landings!
	if _fx_root == null or DisplayServer.get_name() == "headless":
		return
	var clean_k := kind.strip_edges().to_lower()
	var cols: Array[Color] = [Color("#FAF4E6", 0.88), Color("#C4D8A2", 0.86)]
	var count := 4
	var sz_base := 0.20
	var spd_h := 0.58
	var spd_y := 1.05
	var dur := 0.42
	match clean_k:
		"dirt":
			cols = [Color("#8F684A", 0.92), Color("#B58E68", 0.90)]
			count = 5; sz_base = 0.16; spd_h = 0.85; spd_y = 1.45; dur = 0.44
		"wood":
			cols = [Color("#D8AE72", 0.92), Color("#AE7A48", 0.90)]
			count = 5; sz_base = 0.14; spd_h = 0.95; spd_y = 1.35; dur = 0.40
		"spark":
			cols = [Color("#FFE68A", 0.96), Color("#FFA652", 0.94)]
			count = 6; sz_base = 0.11; spd_h = 1.45; spd_y = 1.75; dur = 0.34
	for i in range(count):
		var ang := float(i) * TAU / float(count) + 0.35
		var s := sz_base * (1.0 if i % 2 == 0 else 0.78)
		var pf := _make_box_mesh(Vector3(s, s * 0.85, s), cols[i % cols.size()], true)
		pf.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if clean_k == "spark":
			pf.rotation_degrees = Vector3(45.0, 45.0, 0.0)
		pf.position = world_pos + Vector3(cos(ang) * 0.18, 0.20, sin(ang) * 0.18)
		_fx_root.add_child(pf)
		_craft_puffs.append({
			"node": pf,
			"vel": Vector3(cos(ang) * spd_h, spd_y + float(i % 2) * 0.28, sin(ang) * spd_h),
			"t": 0.0,
			"dur": dur,
		})


func spawn_building_ceremony_fx(world_pos: Vector3) -> void:
	## Plinth sawdust dust bursts + 4 staggered curling hearth chimney smoke puffs for house/shop upgrades!
	if _fx_root == null or DisplayServer.get_name() == "headless":
		return
	var base_offsets: Array[Vector3] = [
		Vector3(-2.1, 0.18, 1.6), Vector3(0.0, 0.16, 1.85), Vector3(2.1, 0.18, 1.6),
		Vector3(-2.3, 0.22, -0.4), Vector3(2.3, 0.22, -0.4),
		Vector3(-1.3, 0.20, 1.75), Vector3(1.3, 0.20, 1.75),
	]
	for i in range(base_offsets.size()):
		var s := 0.24 if (i % 2 == 0) else 0.18
		var col := Color("#FAF4E6", 0.90) if (i % 2 == 0) else Color("#F5E2B8", 0.88)
		var mi := _make_box_mesh(Vector3(s, s * 0.85, s), col, true)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.position = world_pos + base_offsets[i]
		_fx_root.add_child(mi)
		var out_dir := Vector3(base_offsets[i].x, 0.0, base_offsets[i].z).normalized()
		_ceremony_puffs.append({
			"node": mi,
			"vel": Vector3(out_dir.x * 0.65, 0.55 + float(i % 3) * 0.14, out_dir.z * 0.65),
			"t": 0.0,
			"dur": 0.95 + float(i % 2) * 0.22,
			"base_scale": 1.0,
		})
	var chim_pos := world_pos + Vector3(-1.45, 5.75, -0.45)
	for ci in range(4):
		var smi := _make_box_mesh(Vector3(0.32, 0.26, 0.32), Color("#F6F1E6", 0.78), true)
		smi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		smi.position = chim_pos + Vector3(float(ci) * 0.08, float(ci) * 0.22, 0.0)
		_fx_root.add_child(smi)
		_ceremony_puffs.append({
			"node": smi,
			"vel": Vector3(0.24 + float(ci) * 0.04, 0.72, -0.10),
			"t": -float(ci) * 0.28,
			"dur": 2.25,
			"base_scale": 1.15,
		})


func _attach_chimney_smoke(parent: Node3D, chimney_pos: Vector3, scale_f: float = 1.0) -> void:
	## Subtle continuous warm hearth smoke wisps rising above stone chimneys via coffee_steam.gdshader!
	if parent == null:
		return
	if _chimney_smoke_shader == null and ResourceLoader.exists("res://shaders/coffee_steam.gdshader"):
		_chimney_smoke_shader = load("res://shaders/coffee_steam.gdshader") as Shader
	if _chimney_smoke_shader == null:
		return
	if _chimney_smoke_mat == null:
		_chimney_smoke_mat = ShaderMaterial.new()
		_chimney_smoke_mat.shader = _chimney_smoke_shader
		_chimney_smoke_mat.set_shader_parameter("steam_core", Color("#FAF5EC"))
		_chimney_smoke_mat.set_shader_parameter("steam_soft", Color("#E4DDD2"))
		_chimney_smoke_mat.set_shader_parameter("steam_intensity", 0.58)
	var smoke_root := Node3D.new()
	smoke_root.name = "ChimneySmokeWisps"
	smoke_root.position = chimney_pos + Vector3(0.0, 2.34 * scale_f + 0.88 * scale_f, 0.0)
	var q_key := "%.2f" % scale_f
	var qm: QuadMesh = _chimney_smoke_quads.get(q_key, null) as QuadMesh
	if qm == null:
		qm = QuadMesh.new()
		qm.size = Vector2(0.92 * scale_f, 1.85 * scale_f)
		_chimney_smoke_quads[q_key] = qm
	for deg in [0.0, 62.0]:
		var mi := MeshInstance3D.new()
		mi.mesh = qm
		mi.material_override = _chimney_smoke_mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.rotation_degrees.y = deg
		smoke_root.add_child(mi)
	parent.add_child(smoke_root)


func spawn_craft_puffs(world_pos: Vector3) -> void:
	if _fx_root == null or DisplayServer.get_name() == "headless":
		return
	for i in range(4):
		var ang := float(i) * TAU / 4.0 + 0.4
		var pf := _make_box_mesh(Vector3(0.28, 0.28, 0.28), Color("#FAF4E6", 0.86), true)
		pf.position = world_pos + Vector3(cos(ang) * 0.22, 0.75, sin(ang) * 0.22)
		_fx_root.add_child(pf)
		_craft_puffs.append({
			"node": pf,
			"vel": Vector3(cos(ang) * 0.55, 1.35 + float(i % 2) * 0.35, sin(ang) * 0.55),
			"t": 0.0,
			"dur": 0.62,
		})


func sync_ground_building_rects(mat_ground: ShaderMaterial, player_pos: Vector3) -> void:
	## 建筑按距离筛选。树根、树荫和树下积雪按地表位置查询，移镜时保持不变。
	if mat_ground == null:
		return
	_mat_ground_ref = mat_ground
	_last_ground_sync_pos = player_pos
	var sorted := _building_footprints.duplicate()
	sorted.sort_custom(func(a: Vector4, b: Vector4) -> bool:
		var da := Vector2(a.x - player_pos.x, a.y - player_pos.z).length_squared()
		var db_sq := Vector2(b.x - player_pos.x, b.y - player_pos.z).length_squared()
		return da < db_sq
	)
	var b_arr: Array[Vector4] = []
	var b_axes: Array[Vector2] = []
	var s_arr: Array[Vector4] = []
	var s_axes: Array[Vector2] = []
	var lim := mini(8, sorted.size())
	for i in range(lim):
		var v: Vector4 = sorted[i] as Vector4
		b_arr.append(v)
		b_axes.append(Vector2(1.0, 0.0))
		s_arr.append(Vector4(v.x, v.y, v.z + 0.55, v.w + 0.55))
		s_axes.append(Vector2(1.0, 0.0))
	while b_arr.size() < 8:
		b_arr.append(Vector4(9999.0, 9999.0, 0.1, 0.1))
		b_axes.append(Vector2(1.0, 0.0))
	while s_arr.size() < 20:
		s_arr.append(Vector4(9999.0, 9999.0, 0.1, 0.1))
		s_axes.append(Vector2(1.0, 0.0))
	mat_ground.set_shader_parameter("bldg_count", lim)
	mat_ground.set_shader_parameter("bldg_rects", b_arr)
	mat_ground.set_shader_parameter("footprint_axis", b_axes)
	mat_ground.set_shader_parameter("shelter_count", lim)
	mat_ground.set_shader_parameter("shelter_rects", s_arr)
	mat_ground.set_shader_parameter("shelter_axes", s_axes)
	_sync_ground_tree_bases(mat_ground)


func maybe_resync_ground_chemistry(mat_ground: ShaderMaterial, focus_pos: Vector3) -> void:
	## 镜头移动 4 米后重新筛选附近建筑。
	if mat_ground == null:
		return
	var dx: float = focus_pos.x - _last_ground_sync_pos.x
	var dz: float = focus_pos.z - _last_ground_sync_pos.z
	if (dx * dx + dz * dz) >= 16.0 or _mat_ground_ref != mat_ground:
		sync_ground_building_rects(mat_ground, focus_pos)


func _is_cell_near_water(cx: int, cz: int) -> bool:
	if tile_map == null:
		return false
	for dz in range(-3, 4):
		for dx in range(-3, 4):
			if dx == 0 and dz == 0:
				continue
			var nx: int = cx + dx
			var nz: int = cz + dz
			if tile_map.in_bounds(nx, nz) and tile_map.is_water_cell(nx, nz):
				return true
	return false


func _tree_ground_bounce_color(is_beach: bool) -> Color:
	if is_beach:
		return Color(0.84, 0.74, 0.56, 0.62)
	if _current_season_id == "winter":
		return Color(0.76, 0.82, 0.92, 0.68)
	if _current_season_id == "autumn":
		return Color(0.76, 0.54, 0.25, 0.60)
	if tile_map != null and tile_map.is_lake():
		return Color(0.32, 0.50, 0.34, 0.66)
	return Color(0.42, 0.58, 0.30, 0.62)


func _apply_tree_ground_bounce_mi(mi: MeshInstance3D, bounce_col: Color, recede: float = 0.0) -> void:
	if mi == null or catalog == null:
		return
	if mi.material_override is ShaderMaterial:
		mi.material_override = catalog.get_tree_variant_material(mi.material_override as ShaderMaterial, bounce_col, recede)
	elif mi.mesh != null:
		for si in mi.mesh.get_surface_count():
			var sm := mi.get_surface_override_material(si)
			if sm == null:
				sm = mi.mesh.surface_get_material(si)
			if sm is ShaderMaterial:
				mi.set_surface_override_material(si, catalog.get_tree_variant_material(sm as ShaderMaterial, bounce_col, recede))


func _apply_tree_ground_bounce(node: Node3D, bounce_col: Color, recede: float = 0.0) -> void:
	if node == null or catalog == null:
		return
	if node is MeshInstance3D:
		_apply_tree_ground_bounce_mi(node as MeshInstance3D, bounce_col, recede)
		return
	for ch in node.find_children("*", "MeshInstance3D", true, false):
		var mi := ch as MeshInstance3D
		if mi != null:
			_apply_tree_ground_bounce_mi(mi, bounce_col, recede)


func _sync_ground_tree_bases(mat_ground: ShaderMaterial) -> void:
	if tile_map == null or mat_ground == null:
		return
	var sig := "%d|%d|%d|%d|%d|%s" % [
		tile_map.get_instance_id(),
		tile_map.reset_epoch,
		tile_map._ground_rev,
		tile_map._height_rev,
		tile_map.placement_revision,
		_current_season_id,
	]
	if sig == _tree_spots_cache_sig and mat_ground.get_shader_parameter("tree_bases") == _tree_base_texture:
		return
	var spots: Array[Vector4] = []
	var is_lake_m: bool = tile_map.is_lake()
	for pv in tile_map.placements.values():
		if not (pv is Dictionary):
			continue
		var p: Dictionary = pv as Dictionary
		var pk: String = String(p.get("kind", ""))
		if not (pk in ["tree", "fruit_tree", "hardwood_tree", "cedar_tree", "money_tree", "palm_tree", "stump"]):
			continue
		var cx: int = int(p.get("cx", 0))
		var cz: int = int(p.get("cz", 0))
		var wp: Vector3 = tile_map.cell_center_world(cx, cz)
		var style_i: int = 4
		var sc_eq: float = 1.12
		if pk != "stump":
			var seed_h: int = absi(cx * 73856093 ^ cz * 19349663)
			var arch: String = IsleTree3D.resolve_archetype(pk, String(p.get("subtype", "")), is_lake_m, _is_cell_near_water(cx, cz), seed_h)
			style_i = IsleTree3D.get_ground_shader_style(arch)
			var t_sc: float = 0.94 + float((seed_h >> 5) % 15) * 0.01
			sc_eq = t_sc * WORLD_TREE_SCALE_BASE
		var enc_w: float = float(style_i) + clampf(sc_eq * 0.5, 0.05, 0.95)
		spots.append(Vector4(wp.x, wp.z, wp.y, enc_w))
	spots.append_array(_boundary_tree_spots)
	var image := _tree_base_image(spots)
	if _tree_base_texture != null and _tree_base_texture.get_width() == image.get_width():
		_tree_base_texture.update(image)
	else:
		_tree_base_texture = ImageTexture.create_from_image(image)
	mat_ground.set_shader_parameter("tree_bases", _tree_base_texture)
	mat_ground.set_shader_parameter("tree_base_count", spots.size())
	_tree_spots_cache_sig = sig


static func _tree_base_image(spots: Array[Vector4]) -> Image:
	# 每个 4×4 格地块占一行。把树根写入其 3.2 米影响范围触及的所有地块，消除块边接缝。
	var buckets := {}
	var max_count := 0
	for spot in spots:
		var x := spot.x - IsleTileMapScript.ORIGIN_X
		var z := spot.y - IsleTileMapScript.ORIGIN_Z
		var left := maxi(0, floori((x - TREE_GROUND_RADIUS_M) / TREE_BLOCK_M))
		var right := mini(TREE_BLOCK_COLS - 1, floori((x + TREE_GROUND_RADIUS_M) / TREE_BLOCK_M))
		var top := maxi(0, floori((z - TREE_GROUND_RADIUS_M) / TREE_BLOCK_M))
		var bottom := mini(TREE_BLOCK_ROWS - 1, floori((z + TREE_GROUND_RADIUS_M) / TREE_BLOCK_M))
		for bz in range(top, bottom + 1):
			for bx in range(left, right + 1):
				var bucket: Array = buckets.get_or_add(bz * TREE_BLOCK_COLS + bx, [])
				bucket.append(spot)
				max_count = maxi(max_count, bucket.size())
	# 首列存数量，后续列保留世界坐标、高度、树型和缩放的原始浮点值。
	var image := Image.create_empty(max_count + 1, TREE_BLOCK_COLS * TREE_BLOCK_ROWS, false, Image.FORMAT_RGBAF)
	image.fill(Color(0, 0, 0, 0))
	for row: int in buckets:
		var bucket: Array = buckets[row]
		image.set_pixel(0, row, Color(bucket.size(), 0, 0, 0))
		for i in bucket.size():
			var tree: Vector4 = bucket[i]
			image.set_pixel(i + 1, row, Color(tree.x, tree.y, tree.z, tree.w))
	return image


func rebuild_landmarks(onboarding: IsleOnboardingScript, town_hall: Variant = null, villagers: Variant = null, is_tour_island: bool = false, home_is_lake_override: int = -1) -> void:
	_last_is_tour_island = is_tour_island
	if town_hall != null:
		_town_hall_ref = town_hall
	if villagers != null:
		_villagers_ref = villagers
	# Prune only _landmarks_root-descended campfires (preserve _props_root campfires & campsite fire!)
	for cfi in range(_campfire_nodes.size() - 1, -1, -1):
		var cfn: Node3D = _campfire_nodes[cfi]
		if cfn == null or not is_instance_valid(cfn) or _landmarks_root.is_ancestor_of(cfn):
			_campfire_nodes.remove_at(cfi)
	for ch in _landmarks_root.get_children():
		ch.free()
	# Prune invalid flag rigs & lights from freed landmarks (preserve movable _props_root flagpoles & _events_root!)
	for fri in range(_island_flag_rigs.size() - 1, -1, -1):
		var fr: Dictionary = _island_flag_rigs[fri]
		if not is_instance_valid(fr.get("pivot")) or not is_instance_valid(fr.get("mi")):
			_island_flag_rigs.remove_at(fri)
	_prune_managed_outdoor_lights()
	_prune_building_roof_entries()
	var is_harbor_map: bool = (tile_map != null and tile_map.is_harbor_bay())
	if _events_root != null and is_instance_valid(_events_root):
		_events_root.visible = (not is_tour_island) and (not is_harbor_map)
	if is_harbor_map:
		_clear_m8_festival_stage_nodes()
	_seaplane_node = null
	_seaplane_propeller = null
	_lake_boat_node = null
	_lake_boat_flag_pivot = null
	_harbor_return_bollard_pos = Vector3.INF
	_plaza_bench_info = {}
	_harbor_windsock_pivot = null
	_harbor_buoy_node = null
	_campfire_flame = null
	_campfire_light = null
	_tour_crate_node = null
	_tour_crate_world_pos = Vector3.INF
	_tour_crate_last_sig = ""
	_clear_plaza_easel()
	if tile_map == null:
		return
	var home_is_lake: bool = (home_is_lake_override == 1) if home_is_lake_override >= 0 else tile_map.is_lake()
	if is_harbor_map:
		_build_harbor_bay_landmarks()
	elif is_tour_island:
		_build_tour_island_dock_and_camp(home_is_lake)
	else:
		if _town_hall_ref != null and int(_town_hall_ref.get("stage")) >= 1:
			_build_resident_services_hall(onboarding, _town_hall_ref)
		else:
			_build_resident_services_tent(onboarding)
		_build_airport_dock_and_seaplane()
		if _ugc_registry_ref != null:
			sync_plaza_easel(_ugc_registry_ref, _designs_ref)
	_register_subtree_outdoor_lights(_landmarks_root, "")
	sync_bridges()
	sync_voxel_blocks(true)
	_build_boundary_horizon_framing(is_tour_island)
	_rebuild_building_footprint_cache()


func _bind_multimesh_surfaces(base_mesh: ArrayMesh, bounce_col: Color, recede: float) -> ArrayMesh:
	if base_mesh == null or catalog == null:
		return base_mesh
	var mm_mesh := base_mesh.duplicate(false) as ArrayMesh
	for si in range(mm_mesh.get_surface_count()):
		var sname := mm_mesh.surface_get_name(si)
		var slot_kind := "foliage" if ("foliage" in sname) else ("glass" if ("glass" in sname) else "palette")
		var base_mat := catalog.get_surface_material(slot_kind, "warm", {}, false)
		if base_mat is ShaderMaterial and (bounce_col.a > 0.001 or recede > 0.005):
			base_mat = catalog.get_tree_variant_material(base_mat as ShaderMaterial, bounce_col, recede)
		mm_mesh.surface_set_material(si, base_mat)
	return mm_mesh


func _build_palette_composite_mesh(parts: Array[Dictionary]) -> ArrayMesh:
	## Builds a single indexed ArrayMesh for MultiMesh instancing of repeated multi-box buoys/markers.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var use_pal := (_mat_palette != null and catalog != null)
	for pd in parts:
		var sz: Vector3 = pd["sz"] as Vector3
		var pos: Vector3 = pd["pos"] as Vector3
		var ramp_name := String(pd["ramp"])
		var uv := catalog.get_ramp_uv(ramp_name) if use_pal else Vector2.ZERO
		var col := Color.WHITE if use_pal else Color("#B89872")
		var hx := sz.x * 0.5; var hy := sz.y * 0.5; var hz := sz.z * 0.5
		var v000 := pos + Vector3(-hx, -hy, -hz); var v100 := pos + Vector3(hx, -hy, -hz)
		var v110 := pos + Vector3(hx, hy, -hz); var v010 := pos + Vector3(-hx, hy, -hz)
		var v001 := pos + Vector3(-hx, -hy, hz); var v101 := pos + Vector3(hx, -hy, hz)
		var v111 := pos + Vector3(hx, hy, hz); var v011 := pos + Vector3(-hx, hy, hz)
		var faces := [
			[v010, v110, v111, v011, Vector3.UP],
			[v001, v101, v100, v000, Vector3.DOWN],
			[v011, v111, v101, v001, Vector3(0, 0, 1)],
			[v110, v010, v000, v100, Vector3(0, 0, -1)],
			[v111, v110, v100, v101, Vector3(1, 0, 0)],
			[v010, v011, v001, v000, Vector3(-1, 0, 0)],
		]
		for fc in faces:
			st.set_color(col); st.set_normal(fc[4] as Vector3); st.set_uv(uv)
			st.add_vertex(fc[0] as Vector3); st.add_vertex(fc[1] as Vector3); st.add_vertex(fc[2] as Vector3)
			st.add_vertex(fc[0] as Vector3); st.add_vertex(fc[2] as Vector3); st.add_vertex(fc[3] as Vector3)
	st.index()
	var am := st.commit()
	if am != null and use_pal:
		am.surface_set_material(0, _mat_palette)
	return am


func _resolve_horizon_tree_zone(pos: Vector3, map_x0: float, map_x1: float, use_spatial_zones: bool) -> String:
	## Spatial quadrant key for perimeter forest MultiMesh frustum culling (Lake District & Harbor Bay).
	## Separates West/East mountain flanks from the North ridge so central/south camera views cull
	## off-screen flanks instead of submitting one full-map AABB.
	if not use_spatial_zones:
		return ""
	const SIDE_RIM_MARGIN_M: float = 19.0 # 9.5 tiles: covers inner L3 rim (edge_d < 9, 18m) + jitter cleanly
	if pos.x <= map_x0 + SIDE_RIM_MARGIN_M:
		return "west"
	if pos.x >= map_x1 - SIDE_RIM_MARGIN_M:
		return "east"
	return "north"


func _compute_horizon_batch_aabb(local_aabb: AABB, xfs: Array[Transform3D]) -> AABB:
	## Computes a tight world-space union AABB across all MultiMesh instances (+0.35m foliage sway pad)
	## so frustum/shadow culling has deterministic per-zone bounds immediately on mount.
	if xfs.is_empty():
		return AABB()
	var merged: AABB = xfs[0] * local_aabb
	for i in range(1, xfs.size()):
		merged = merged.merge(xfs[i] * local_aabb)
	return merged.grow(0.35)


func set_lightweight_visuals(enabled: bool) -> void:
	if lightweight_visuals == enabled:
		return
	lightweight_visuals = enabled
	for cid in _npc_actors:
		var actor := get_npc_actor(cid)
		if actor != null:
			actor.defer_offscreen_pose = enabled
			if not enabled:
				actor.flush_pending_pose()
	if is_instance_valid(_landmarks_root) and _landmarks_root.has_node("BoundaryHorizonFraming"):
		_build_boundary_horizon_framing(_last_is_tour_island)


func _build_boundary_horizon_framing(is_tour_island: bool) -> void:
	## Organic natural framing at and beyond map boundaries batched into MultiMeshInstance3D
	## (~14-26 DCs instead of 2,800-4,800 DCs; WebGL2-safe INSTANCE_CUSTOM, instance uniform = 0!):
	## - Lake District: dense layered biome-authentic alpine spruce/fir/scots-pine/birch/maple curtain
	##   with real cast shadows, root collars & meadow_grass shader tree-wells on the visible L3 ridge,
	##   spatially zoned so frustum culling discards off-screen mountain flanks!
	## - Harbor Bay: reuses the same spatial zone bucketing for North/West alpine pines & East sea-stacks.
	## - Ocean Island: cozy ACNH swim-zone cork buoys along the outer sea line + misty coastal black-pine sea stacks.
	if tile_map == null or _landmarks_root == null:
		return
	var existing_bh := _landmarks_root.get_node_or_null("BoundaryHorizonFraming")
	if existing_bh != null:
		existing_bh.free()
	_boundary_tree_spots.clear()
	_tree_spots_cache_sig = ""
	var root := Node3D.new()
	root.name = "BoundaryHorizonFraming"
	_landmarks_root.add_child(root)

	var cs := IsleTileMapScript.TILE_SIZE_M
	var map_x0 := IsleTileMapScript.ORIGIN_X
	var map_x1 := map_x0 + float(IsleTileMapScript.WIDTH) * cs
	var map_z0 := IsleTileMapScript.ORIGIN_Z
	var map_z1 := map_z0 + float(IsleTileMapScript.HEIGHT) * cs
	var is_lake_b: bool = tile_map.is_lake()
	var is_harbor_b: bool = tile_map.is_harbor_bay()
	var has_north_ridge := is_lake_b and not tile_map.is_water_cell(IsleTileMapScript.WIDTH / 2, 0)
	var use_spatial_zones := has_north_ridge or is_harbor_b
	var is_winter := (_current_season_id == "winter")
	var bounce_col: Color = _tree_ground_bounce_color(false)

	# Bucket horizon trees & embraces into MultiMesh batches (quantized to 3 recede tiers -> <=6 tree materials total!)
	var tree_buckets: Dictionary = {} # key -> {zone, arch, var_i, grounded, tier_idx, tier_rec, tier_bounce, xfs, custom}
	var embrace_buckets: Dictionary = {} # "zone|sp|v" -> {zone, species, var_i, xfs: Array[Transform3D]}

	var queue_horizon_tree := func(pos: Vector3, arch: String, sc: float, yaw_deg: float, var_i: int, grounded_near: bool, recede: float = 0.0) -> void:
		var zone_tag := _resolve_horizon_tree_zone(pos, map_x0, map_x1, use_spatial_zones)
		var use_var: int = (absi(var_i) % 2) if grounded_near else 0
		var tier_idx: int = 0
		var tier_rec: float = 0.0
		var tier_bounce: Color = Color(0.0, 0.0, 0.0, 0.0)
		if grounded_near:
			tier_bounce = bounce_col
			if recede < 0.25:
				tier_idx = 0; tier_rec = 0.0
			else:
				tier_idx = 1; tier_rec = 0.45
		elif recede > 0.005:
			tier_idx = 2; tier_rec = 0.80
		else:
			tier_idx = 3; tier_rec = 0.0
		var bkey := "%s|%s|%d|%d|%d" % [zone_tag, arch, use_var, 1 if grounded_near else 0, tier_idx]
		if not tree_buckets.has(bkey):
			tree_buckets[bkey] = {
				"zone": zone_tag,
				"arch": arch,
				"var_i": use_var,
				"grounded": grounded_near,
				"tier_idx": tier_idx,
				"tier_rec": tier_rec,
				"tier_bounce": tier_bounce,
				"xfs": [] as Array[Transform3D],
				"custom": [] as Array[Color],
			}
		var bkt: Dictionary = tree_buckets[bkey] as Dictionary
		var xf := Transform3D(Basis.from_euler(Vector3(0.0, deg_to_rad(yaw_deg), 0.0)).scaled(Vector3.ONE * sc), pos)
		(bkt["xfs"] as Array[Transform3D]).append(xf)
		var inst_b := bounce_col if grounded_near else Color(0.0, 0.0, 0.0, 0.0)
		(bkt["custom"] as Array[Color]).append(Color(inst_b.r, inst_b.g, inst_b.b, clampf(recede, 0.0, 1.0)))
		if grounded_near:
			var esp := IsleTree3D.get_embrace_species(arch)
			var ev := absi(var_i) % 2
			var ekey := "%s|%s|%d" % [zone_tag, esp, ev]
			if not embrace_buckets.has(ekey):
				embrace_buckets[ekey] = {"zone": zone_tag, "species": esp, "var_i": ev, "xfs": [] as Array[Transform3D]}
			(embrace_buckets[ekey]["xfs"] as Array[Transform3D]).append(Transform3D(Basis.IDENTITY, pos))
			var st_code: int = IsleTree3D.get_ground_shader_style(arch)
			var enc_w: float = float(st_code) + clampf((sc * WORLD_TREE_SCALE_BASE) * 0.5, 0.05, 0.95)
			_boundary_tree_spots.append(Vector4(pos.x, pos.z, pos.y, enc_w))

	if is_harbor_b:
		var y3_hb := IsleTileMapScript.tier_y(3)
		var y4_hb := y3_hb + IsleTileMapScript.LAYER_HEIGHT_M
		var wz_bay_f := IsleTileMapScript.HEIGHT - 16
		for cz_sb in range(32, IsleTileMapScript.HEIGHT):
			if tile_map.is_water_cell(0, cz_sb):
				wz_bay_f = cz_sb
				break
		var nx_bay_f := IsleTileMapScript.WIDTH - 16
		for cx_sb in range(32, IsleTileMapScript.WIDTH):
			if tile_map.is_water_cell(cx_sb, 0):
				nx_bay_f = cx_sb
				break
		# 1. Inner North & West L3 alpine pine curtain (never blocks East coastal vistas or South ocean!)
		for cz in range(0, wz_bay_f, 2):
			for cx in range(0, nx_bay_f, 2):
				var edge_nw := mini(cz, cx)
				if edge_nw >= 9:
					continue
				if tile_map.get_ground(cx, cz) != IsleTileMapScript.Ground.GRASS or tile_map.get_height(cx, cz) != 3:
					continue
				if not tile_map.get_any_placement_at(cx, cz).is_empty():
					continue
				var h_hb := absi(((cx * 374761393) + (cz * 668265263)) ^ ((cx * 17 + cz * 31) * 2654435761))
				if edge_nw <= 2:
					if ((h_hb >> 3) % 5) == 0:
						continue
				elif edge_nw <= 5:
					if ((h_hb >> 3) % 2) != 0:
						continue
				else:
					if ((h_hb >> 3) % 4) != 0:
						continue
				var wp_hb := tile_map.cell_center_world(cx, cz)
				var jx_hb := (float((h_hb >> 6) % 15) - 7.0) * 0.17
				var jz_hb := (float((h_hb >> 10) % 15) - 7.0) * 0.17
				var sp_hb: int = (h_hb >> 5) % 10
				var arch_hb: String = "lake_spruce" if sp_hb < 4 else ("lake_fir" if sp_hb < 6 else ("lake_scots_pine" if sp_hb < 8 else ("lake_birch" if sp_hb == 8 else "lake_maple")))
				var sc_hb := 0.96 + float((h_hb >> 14) % 7) * 0.036
				var rec_hb := clampf(float(5 - edge_nw) * 0.125, 0.0, 0.62)
				queue_horizon_tree.call(Vector3(wp_hb.x + jx_hb, y3_hb, wp_hb.z + jz_hb), arch_hb, sc_hb, float(((h_hb >> 2) % 60) - 30), (h_hb >> 1) % 3, true, rec_hb)
				if edge_nw >= 4 and (((h_hb >> 8) % 7) == 0):
					_add_catalog_piece(root, "env_mossy_boulders", Vector3(wp_hb.x + jx_hb * 0.6 + 1.1, y3_hb, wp_hb.z + jz_hb * 0.6 + 0.9), float((h_hb * 13) % 360), Vector3.ONE * 1.16)

		# 2. Outer North alpine pine rows (stopping cleanly west of eastern sea bay!)
		for ix_hb in range(-14, maxi(10, nx_bay_f - 4), 2):
			for row_hb in range(5):
				var hn_hb := absi(((ix_hb + 31) * 83492791) ^ ((row_hb + 7) * 2971215073))
				if row_hb >= 3 and ((hn_hb >> 2) % 4) == 0:
					continue
				var stag_x_hb := (cs * 0.5) if (row_hb % 2 == 1) else 0.0
				var wx_hb := map_x0 + float(ix_hb) * cs + stag_x_hb + (float((hn_hb >> 8) % 15) - 7.0) * 0.21
				var wz_hb := map_z0 - 1.2 - float(row_hb) * 3.7 + (float((hn_hb >> 4) % 15) - 7.0) * 0.20
				var wy_hb := y4_hb if wz_hb <= map_z0 - 15.0 else y3_hb
				var sc_n_hb := 0.96 + float(row_hb) * 0.055 + float(hn_hb % 7) * 0.032
				var sp_n_hb := (hn_hb >> 1) % 10
				var arch_n_hb: String = "lake_spruce" if sp_n_hb < 4 else ("lake_fir" if sp_n_hb < 7 else ("lake_scots_pine" if sp_n_hb < 9 else "lake_birch"))
				var rec_n_hb := clampf(0.68 + float(row_hb) * 0.085, 0.0, 0.98)
				queue_horizon_tree.call(Vector3(wx_hb, wy_hb, wz_hb), arch_n_hb, sc_n_hb, float((hn_hb % 60) - 30), hn_hb % 3, false, rec_n_hb)

		# 3. Outer West alpine pine columns (stopping cleanly above southern ocean bay!)
		for iz_hb in range(0, maxi(8, wz_bay_f - 4), 2):
			for col_hb in range(5):
				var hw_hb := absi(((iz_hb + 19) * 49979687) ^ ((col_hb + 5) * 15485863))
				if col_hb >= 4 and ((hw_hb >> 2) % 3) == 0:
					continue
				var stag_z_hb := (cs * 0.5) if (col_hb % 2 == 1) else 0.0
				var wz_w_hb := map_z0 + float(iz_hb) * cs + stag_z_hb + (float((hw_hb >> 7) % 15) - 7.0) * 0.21
				var wx_w_hb := map_x0 - 1.2 - float(col_hb) * 3.6 + (float((hw_hb >> 3) % 15) - 7.0) * 0.20
				var sc_w_hb := 0.96 + float(col_hb) * 0.055 + float(hw_hb % 7) * 0.032
				var sp_w_hb := (hw_hb >> 1) % 10
				var arch_w_hb: String = "lake_spruce" if sp_w_hb < 4 else ("lake_fir" if sp_w_hb < 7 else ("lake_scots_pine" if sp_w_hb < 9 else "lake_birch"))
				var rec_w_hb := clampf(0.68 + float(col_hb) * 0.085, 0.0, 0.98)
				queue_horizon_tree.call(Vector3(wx_w_hb, y3_hb, wz_w_hb), arch_w_hb, sc_w_hb, float((hw_hb % 60) - 30), hw_hb % 3, false, rec_w_hb)

		# 4. Coastal pines on distant East bay sea-stacks + tasteful harbor buoys along South/East waterlines
		var bay_stack_trees: Array[Array] = [
			[map_x1 + 32.0, -28.0, 1.25],
			[map_x1 + 28.0,  34.0, 1.10],
		]
		for bsi in range(bay_stack_trees.size()):
			var bstk: Array = bay_stack_trees[bsi]
			var bsx := float(bstk[0])
			var bsz := float(bstk[1])
			var bsh := float(bstk[2])
			queue_horizon_tree.call(Vector3(bsx - 2.0, bsh, bsz - 0.8), "island_black_pine", 0.98, float(((bsi * 67) % 50) - 25), bsi % 2, false)
			queue_horizon_tree.call(Vector3(bsx + 2.2, bsh, bsz + 0.9), "island_cedar", 0.90, float(((bsi * 113 + 35) % 50) - 25), (bsi + 1) % 2, false)
			_add_catalog_piece(root, "env_mossy_boulders", Vector3(bsx, bsh, bsz + 2.0), float((bsi * 41) % 360), Vector3.ONE * 1.20)

		var wy_bay_sea := IsleTileMapScript.tier_y(0) - 0.22
		var dock_hb := tile_map.get_airport_tile()
		var bay_buoy_xfs: Array[Transform3D] = []
		for cx_bb in range(10, IsleTileMapScript.WIDTH - 4, 8):
			if absi(cx_bb - dock_hb.x) > 10 and tile_map.get_ground(cx_bb, IsleTileMapScript.HEIGHT - 3) == IsleTileMapScript.Ground.SEA:
				var wpb := tile_map.cell_center_world(cx_bb, IsleTileMapScript.HEIGHT - 3)
				bay_buoy_xfs.append(Transform3D(Basis.IDENTITY, Vector3(wpb.x, wy_bay_sea, wpb.z)))
		for cz_bb in range(10, IsleTileMapScript.HEIGHT - 8, 8):
			if tile_map.get_ground(IsleTileMapScript.WIDTH - 3, cz_bb) == IsleTileMapScript.Ground.SEA:
				var wpe := tile_map.cell_center_world(IsleTileMapScript.WIDTH - 3, cz_bb)
				bay_buoy_xfs.append(Transform3D(Basis.IDENTITY, Vector3(wpe.x, wy_bay_sea, wpe.z)))
		if not bay_buoy_xfs.is_empty():
			var bay_b_mesh := _build_palette_composite_mesh([
				{"sz": Vector3(0.44, 0.22, 0.44), "pos": Vector3(0.0, 0.08, 0.0), "ramp": "roof_terracotta"},
				{"sz": Vector3(0.28, 0.20, 0.28), "pos": Vector3(0.0, 0.26, 0.0), "ramp": "wall_cream"},
			])
			if bay_b_mesh != null:
				var mm_hb := MultiMesh.new()
				mm_hb.transform_format = MultiMesh.TRANSFORM_3D
				mm_hb.mesh = bay_b_mesh
				mm_hb.instance_count = bay_buoy_xfs.size()
				for bi_h in range(bay_buoy_xfs.size()):
					mm_hb.set_instance_transform(bi_h, bay_buoy_xfs[bi_h])
				var mmi_hb := MultiMeshInstance3D.new()
				mmi_hb.name = "HorizonBayBuoysMM"
				mmi_hb.multimesh = mm_hb
				mmi_hb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				root.add_child(mmi_hb)
	elif has_north_ridge:
		var y3 := IsleTileMapScript.tier_y(3)
		var y4 := y3 + IsleTileMapScript.LAYER_HEIGHT_M
		# 1. Dense staggered alpine spruce/fir/scots-pine/birch/maple curtain across the L3 boundary ridge (including cx=0 / cz=0 rim!)
		for cz in range(0, IsleTileMapScript.HEIGHT - 12, 2):
			for cx in range(0, IsleTileMapScript.WIDTH, 2):
				var edge_d := mini(cz, mini(cx, IsleTileMapScript.WIDTH - 1 - cx))
				if edge_d >= 9:
					continue
				if tile_map.get_ground(cx, cz) != IsleTileMapScript.Ground.GRASS or tile_map.get_height(cx, cz) != 3:
					continue
				if not tile_map.get_any_placement_at(cx, cz).is_empty():
					continue
				var h := absi(((cx * 374761393) + (cz * 668265263)) ^ ((cx * 17 + cz * 31) * 2654435761))
				if edge_d <= 2:
					if ((h >> 3) % 5) == 0:
						continue
				elif edge_d <= 5:
					if ((h >> 3) % 2) != 0:
						continue
				else:
					if ((h >> 3) % 4) != 0:
						continue
				var wp := tile_map.cell_center_world(cx, cz)
				var jx := (float((h >> 6) % 15) - 7.0) * 0.17
				var jz := (float((h >> 10) % 15) - 7.0) * 0.17
				var sp_roll: int = (h >> 5) % 10
				var arch_r: String = "lake_spruce"
				if sp_roll < 4:
					arch_r = "lake_spruce"
				elif sp_roll < 6:
					arch_r = "lake_fir"
				elif sp_roll < 8:
					arch_r = "lake_scots_pine"
				elif sp_roll == 8:
					arch_r = "lake_birch"
				else:
					arch_r = "lake_maple"
				var sc := 0.96 + float((h >> 14) % 7) * 0.036
				# Whole-tree calm tonal recession: innermost playable-rim trees (edge_d>=5) stay 100% vivid; deeper rim steps quietly back!
				var rec_in := clampf(float(5 - edge_d) * 0.125, 0.0, 0.62)
				queue_horizon_tree.call(Vector3(wp.x + jx, y3, wp.z + jz), arch_r, sc, float(((h >> 2) % 60) - 30), (h >> 1) % 3, true, rec_in)
				if edge_d >= 4 and (((h >> 8) % 7) == 0):
					_add_catalog_piece(root, "env_mossy_boulders", Vector3(wp.x + jx * 0.6 + 1.1, y3, wp.z + jz * 0.6 + 0.9), float((h * 13) % 360), Vector3.ONE * 1.18)

		# 2. Dense overlapping outer alpine conifer forest (North, West, East) bridged seamlessly across map_x0/map_x1/map_z0 (zero firebreak gap!)
		for ix in range(-14, 126, 2):
			for row_i in range(5):
				var h_n := absi(((ix + 31) * 83492791) ^ ((row_i + 7) * 2971215073))
				if row_i >= 3 and ((h_n >> 2) % 4) == 0:
					continue
				var stag_x := (cs * 0.5) if (row_i % 2 == 1) else 0.0
				var jx_n := (float((h_n >> 8) % 15) - 7.0) * 0.21
				var jz_n := (float((h_n >> 4) % 15) - 7.0) * 0.20
				var wx := map_x0 + float(ix) * cs + stag_x + jx_n
				var wz := map_z0 - 1.2 - float(row_i) * 3.7 + jz_n
				var wy := y4 if wz <= map_z0 - 14.0 else y3
				var sc_n := 0.96 + float(row_i) * 0.055 + float(h_n % 7) * 0.032
				var sp_n := (h_n >> 1) % 10
				var arch_n: String = "lake_spruce" if sp_n < 4 else ("lake_fir" if sp_n < 7 else ("lake_scots_pine" if sp_n < 9 else "lake_birch"))
				var rec_n := clampf(0.68 + float(row_i) * 0.085, 0.0, 0.98)
				queue_horizon_tree.call(Vector3(wx, wy, wz), arch_n, sc_n, float((h_n % 60) - 30), h_n % 3, false, rec_n)

		var wz_row := IsleTileMapScript.HEIGHT - 14
		for cz_s in range(40, IsleTileMapScript.HEIGHT):
			if tile_map.is_water_cell(0, cz_s):
				wz_row = cz_s - 4
				break
		for iz in range(0, wz_row, 2):
			for col_i in range(5):
				var h_w := absi(((iz + 19) * 49979687) ^ ((col_i + 5) * 15485863))
				if col_i >= 4 and ((h_w >> 2) % 3) == 0:
					continue
				var stag_z := (cs * 0.5) if (col_i % 2 == 1) else 0.0
				var jx_w := (float((h_w >> 3) % 15) - 7.0) * 0.20
				var jz_w := (float((h_w >> 7) % 15) - 7.0) * 0.21
				var wz_w := map_z0 + float(iz) * cs + stag_z + jz_w
				var wx_w := map_x0 - 1.2 - float(col_i) * 3.6 + jx_w
				var sc_w := 0.96 + float(col_i) * 0.055 + float(h_w % 7) * 0.032
				var sp_w := (h_w >> 1) % 10
				var arch_w: String = "lake_spruce" if sp_w < 4 else ("lake_fir" if sp_w < 7 else ("lake_scots_pine" if sp_w < 9 else "lake_birch"))
				var rec_w := clampf(0.68 + float(col_i) * 0.085, 0.0, 0.98)
				queue_horizon_tree.call(Vector3(wx_w, y3, wz_w), arch_w, sc_w, float((h_w % 60) - 30), h_w % 3, false, rec_w)

				var h_e := absi(((iz + 43) * 67867967) ^ ((col_i + 11) * 32452843))
				var jx_e := (float((h_e >> 3) % 15) - 7.0) * 0.20
				var jz_e := (float((h_e >> 7) % 15) - 7.0) * 0.21
				var wz_e := map_z0 + float(iz) * cs + stag_z + jz_e
				var wx_e := map_x1 + 1.2 + float(col_i) * 3.6 + jx_e
				var sp_e := (h_e >> 1) % 10
				var arch_e: String = "lake_spruce" if sp_e < 4 else ("lake_fir" if sp_e < 7 else ("lake_scots_pine" if sp_e < 9 else "lake_birch"))
				queue_horizon_tree.call(Vector3(wx_e, y3, wz_e), arch_e, sc_w, float((h_e % 60) - 30), h_e % 3, false, rec_w)

		# 3. Subtle timber channel markers batched into 1 MultiMeshInstance3D along the southern lake horizon!
		var wy_lk := IsleTileMapScript.tier_y(0) - 0.22
		var marker_xfs: Array[Transform3D] = []
		for bx in range(10, IsleTileMapScript.WIDTH - 8, 16):
			if absi(bx - 55) <= 10:
				continue
			if tile_map.is_water_cell(bx, IsleTileMapScript.HEIGHT - 4):
				var bp := tile_map.cell_center_world(bx, IsleTileMapScript.HEIGHT - 4)
				marker_xfs.append(Transform3D(Basis.IDENTITY, Vector3(bp.x, wy_lk, bp.z)))
		if not marker_xfs.is_empty():
			var marker_mesh := _build_palette_composite_mesh([
				{"sz": Vector3(0.32, 0.78, 0.32), "pos": Vector3(0.0, 0.24, 0.0), "ramp": "wood_cedar"},
				{"sz": Vector3(0.38, 0.14, 0.38), "pos": Vector3(0.0, 0.66, 0.0), "ramp": "wall_cream" if is_winter else "roof_moss_green"},
			])
			if marker_mesh != null:
				var mm_m := MultiMesh.new()
				mm_m.transform_format = MultiMesh.TRANSFORM_3D
				mm_m.mesh = marker_mesh
				mm_m.instance_count = marker_xfs.size()
				for mi_i in range(marker_xfs.size()):
					mm_m.set_instance_transform(mi_i, marker_xfs[mi_i])
				var mmi_m := MultiMeshInstance3D.new()
				mmi_m.name = "HorizonLakeMarkersMM"
				mmi_m.multimesh = mm_m
				mmi_m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				root.add_child(mmi_m)
	else:
		# Ocean Island & Mystery Tour Islets: ACNH-style floating perimeter cork buoys batched into 2 MultiMeshInstance3Ds!
		var wy_sea := IsleTileMapScript.tier_y(0) - 0.22
		if not is_tour_island:
			var dock_c := tile_map.get_airport_tile()
			var main_buoy_xfs: Array[Transform3D] = []
			var mini_buoy_xfs: Array[Transform3D] = []
			var add_buoy := func(cx_b: int, cz_b: int, mini_float: bool = false) -> void:
				if not tile_map.in_bounds(cx_b, cz_b) or tile_map.get_ground(cx_b, cz_b) != IsleTileMapScript.Ground.SEA:
					return
				var wp_b := tile_map.cell_center_world(cx_b, cz_b)
				var b_xf := Transform3D(Basis.IDENTITY, Vector3(wp_b.x, wy_sea, wp_b.z))
				if mini_float:
					mini_buoy_xfs.append(b_xf)
				else:
					main_buoy_xfs.append(b_xf)
			for cx_b in range(4, IsleTileMapScript.WIDTH - 3, 5):
				var is_mid := ((cx_b - 4) % 10 != 0)
				add_buoy.call(cx_b, 2, is_mid)
				if absi(cx_b - dock_c.x) > 8:
					add_buoy.call(cx_b, IsleTileMapScript.HEIGHT - 3, is_mid)
			for cz_b in range(8, IsleTileMapScript.HEIGHT - 6, 5):
				var is_mid_z := ((cz_b - 8) % 10 != 0)
				add_buoy.call(2, cz_b, is_mid_z)
				add_buoy.call(IsleTileMapScript.WIDTH - 3, cz_b, is_mid_z)
			if not main_buoy_xfs.is_empty():
				var mb_mesh := _build_palette_composite_mesh([
					{"sz": Vector3(0.46, 0.22, 0.46), "pos": Vector3(0.0, 0.08, 0.0), "ramp": "roof_terracotta"},
					{"sz": Vector3(0.30, 0.20, 0.30), "pos": Vector3(0.0, 0.26, 0.0), "ramp": "wall_cream"},
				])
				if mb_mesh != null:
					var mm_b := MultiMesh.new()
					mm_b.transform_format = MultiMesh.TRANSFORM_3D
					mm_b.mesh = mb_mesh
					mm_b.instance_count = main_buoy_xfs.size()
					for bi in range(main_buoy_xfs.size()):
						mm_b.set_instance_transform(bi, main_buoy_xfs[bi])
					var mmi_b := MultiMeshInstance3D.new()
					mmi_b.name = "HorizonOceanBuoysMM"
					mmi_b.multimesh = mm_b
					mmi_b.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					root.add_child(mmi_b)
			if not mini_buoy_xfs.is_empty():
				var mf_mesh := _build_palette_composite_mesh([
					{"sz": Vector3(0.32, 0.22, 0.32), "pos": Vector3(0.0, 0.09, 0.0), "ramp": "wood_oak"},
					{"sz": Vector3(0.24, 0.10, 0.24), "pos": Vector3(0.0, 0.22, 0.0), "ramp": "wall_cream"},
				])
				if mf_mesh != null:
					var mm_f := MultiMesh.new()
					mm_f.transform_format = MultiMesh.TRANSFORM_3D
					mm_f.mesh = mf_mesh
					mm_f.instance_count = mini_buoy_xfs.size()
					for fi in range(mini_buoy_xfs.size()):
						mm_f.set_instance_transform(fi, mini_buoy_xfs[fi])
					var mmi_f := MultiMeshInstance3D.new()
					mmi_f.name = "HorizonOceanFloatsMM"
					mmi_f.multimesh = mm_f
					mmi_f.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					root.add_child(mmi_f)

		var sea_stacks: Array[Array] = [
			[map_x0 - 28.0, -44.0, 1.05],
			[map_x0 - 34.0, 38.0, 1.25],
			[map_x1 + 30.0, -32.0, 1.15],
			[map_x1 + 26.0, 52.0, 0.95],
			[-48.0, map_z0 - 26.0, 1.35],
			[56.0, map_z0 - 30.0, 1.20],
		]
		for si in range(sea_stacks.size()):
			var stk: Array = sea_stacks[si]
			var sx: float = float(stk[0])
			var sz: float = float(stk[1])
			var sh: float = float(stk[2])
			queue_horizon_tree.call(Vector3(sx - 2.2, sh, sz - 0.8), "island_black_pine", 0.98, float(((si * 67) % 50) - 25), si % 2, false)
			queue_horizon_tree.call(Vector3(sx + 2.4, sh, sz + 1.0), "island_oak" if (si % 2 == 0) else "island_cedar", 0.90, float(((si * 113 + 35) % 50) - 25), (si + 1) % 2, false)
			_add_catalog_piece(root, "env_mossy_boulders", Vector3(sx, sh, sz + 2.2), float((si * 41) % 360), Vector3.ONE * 1.25)

	# Commit all horizon tree MultiMeshInstance3D batches (INSTANCE_CUSTOM carries bounce + recede; instance uniform = 0!)
	# Strictly reuse bound ArrayMesh + materials across spatial zones (zero duplicate mesh/material variants).
	var bound_tree_meshes: Dictionary = {} # "arch|var_i|tier_idx" -> ArrayMesh
	for bkey in tree_buckets.keys():
		var bkt: Dictionary = tree_buckets[bkey] as Dictionary
		var xfs: Array[Transform3D] = bkt["xfs"] as Array[Transform3D]
		var cust: Array[Color] = bkt["custom"] as Array[Color]
		if xfs.is_empty():
			continue
		var zone_k := String(bkt["zone"])
		var arch_k := String(bkt["arch"])
		var var_k := int(bkt["var_i"])
		var tier_idx_k := int(bkt["tier_idx"])
		var grounded_k := bool(bkt["grounded"])
		if first_horizon_season.is_empty():
			first_horizon_season = _current_season_id
			first_horizon_sakura = _m8_sakura_tinted
		var mesh_key := "%s|%d|%d" % [arch_k, var_k, tier_idx_k]
		var bound_tmesh: ArrayMesh = bound_tree_meshes.get(mesh_key, null) as ArrayMesh
		if bound_tmesh == null:
			var base_tmesh := IsleTree3D.get_tree_mesh(arch_k, _current_season_id, _m8_sakura_tinted, var_k, catalog, lightweight_visuals and not grounded_k)
			if base_tmesh == null:
				continue
			bound_tmesh = _bind_multimesh_surfaces(base_tmesh, bkt["tier_bounce"] as Color, float(bkt["tier_rec"]))
			bound_tree_meshes[mesh_key] = bound_tmesh
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = bound_tmesh
		mm.instance_count = xfs.size()
		for i in range(xfs.size()):
			mm.set_instance_transform(i, xfs[i])
			mm.set_instance_custom_data(i, cust[i])
		var mmi := MultiMeshInstance3D.new()
		if zone_k.is_empty():
			mmi.name = "HorizonTrees_%s_v%d_t%d" % [arch_k, var_k, tier_idx_k]
		else:
			mmi.name = "HorizonTrees_%s_%s_v%d_t%d" % [zone_k, arch_k, var_k, tier_idx_k]
			mmi.set_meta("horizon_zone", zone_k)
			mmi.custom_aabb = _compute_horizon_batch_aabb(bound_tmesh.get_aabb(), xfs)
		mmi.multimesh = mm
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if grounded_k else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(mmi)

	# Commit inner-ridge grounding embraces into MultiMeshInstance3D batches (shadow OFF, shared ArrayMesh per species/variant)
	var bound_embrace_meshes: Dictionary = {} # "sp|var_i" -> ArrayMesh
	for ekey in embrace_buckets.keys():
		var eb: Dictionary = embrace_buckets[ekey] as Dictionary
		var exfs: Array[Transform3D] = eb["xfs"] as Array[Transform3D]
		if exfs.is_empty():
			continue
		var ezone_k := String(eb["zone"])
		var esp_k := String(eb["species"])
		var ev_k := int(eb["var_i"])
		var em_key := "%s|%d" % [esp_k, ev_k]
		var bound_emesh: ArrayMesh = bound_embrace_meshes.get(em_key, null) as ArrayMesh
		if bound_emesh == null:
			var base_emesh := IslePlant3D.get_tree_grounding_embrace_mesh(esp_k, _current_season_id, is_lake_b, ev_k, catalog, true)
			if base_emesh == null:
				continue
			bound_emesh = _bind_multimesh_surfaces(base_emesh, Color(0.0, 0.0, 0.0, 0.0), 0.0)
			bound_embrace_meshes[em_key] = bound_emesh
		var emm := MultiMesh.new()
		emm.transform_format = MultiMesh.TRANSFORM_3D
		emm.mesh = bound_emesh
		emm.instance_count = exfs.size()
		for ei in range(exfs.size()):
			emm.set_instance_transform(ei, exfs[ei])
		var emmi := MultiMeshInstance3D.new()
		if ezone_k.is_empty():
			emmi.name = "HorizonEmbrace_%s_v%d" % [esp_k, ev_k]
		else:
			emmi.name = "HorizonEmbrace_%s_%s_v%d" % [ezone_k, esp_k, ev_k]
			emmi.set_meta("horizon_zone", ezone_k)
			emmi.custom_aabb = _compute_horizon_batch_aabb(bound_emesh.get_aabb(), exfs)
		emmi.multimesh = emm
		emmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(emmi)


func _build_arrival_planks(root: Node3D, cedar: bool) -> void:
	var size := IsleTileMapScript.AIRPORT_PLANK_SIZE
	for i in range(tile_map.airport_plank_count()):
		var ramp := "wood_cedar" if cedar != (i % 3 == 1) else "wood_oak"
		var plank := _make_palette_box(size, ramp)
		var z := IsleTileMapScript.AIRPORT_PLANK_START_Z + i * IsleTileMapScript.AIRPORT_PLANK_SPACING
		plank.position = Vector3(0.0, size.y * 0.5, z)
		root.add_child(plank)
	var deck := tile_map.airport_deck_bounds()
	var surface := _add_solid_box_collider(root, "PierDeck", deck.size, deck.get_center())
	surface.collision_layer = ValleyPhysicsContract.LAYER_WALKABLE_SURFACE


func _build_tour_island_dock_and_camp(home_is_lake: bool = false) -> void:
	## Mystery Island Tour landmarks:
	## - Seamless Home-grade 3D timber pier transitioning naturally into tour island's beach OR mossy rock shore
	## - Unified Home-matched travel craft ("TourCraft"): Seaplane when Home is Island, Grand Lake Ferry Boat when Home is Lake!
	## - Cozy Traveler Campfire clearing (real interactive DIY workbench is placed on tile_map beside it).
	tile_map.tour_uses_ferry = home_is_lake
	var wp := tile_map.airport_base_world()
	var tour_is_lake := tile_map.is_lake()
	var root := Node3D.new()
	root.name = "TourLakesideDock" if home_is_lake else "TourSeaplaneDock"
	root.position = Vector3(wp.x, wp.y, wp.z)
	_landmarks_root.add_child(root)

	# 1. Match the home pier to the arrival craft.
	var pier_z0 := IsleTileMapScript.AIRPORT_PLANK_START_Z
	var pier_z1 := tile_map.airport_pier_end_z()
	_build_arrival_planks(root, tour_is_lake)

	# Smooth beveled timber ramp descending gently onto the Mystery Island shore (zero gap or z-fighting!)
	var entry_ramp := _make_palette_box(Vector3(4.06, 0.07, 0.56), "wood_oak" if tour_is_lake else "wood_cedar")
	entry_ramp.position = Vector3(0.0, 0.02, pier_z0 - 0.44)
	entry_ramp.rotation.x = 0.09
	root.add_child(entry_ramp)

	if tour_is_lake:
		var shore_slabs := [
			{"pos": Vector3(-0.32, 0.0, pier_z0 - 1.00), "sz": Vector3(1.52, 0.08, 0.60), "ry": 0.08, "ramp": "stone_warm"},
			{"pos": Vector3(0.92, 0.0, pier_z0 - 1.12), "sz": Vector3(1.20, 0.08, 0.54), "ry": -0.11, "ramp": "stone_warm"},
			{"pos": Vector3(0.16, 0.0, pier_z0 - 1.72), "sz": Vector3(1.56, 0.07, 0.56), "ry": -0.05, "ramp": "stone_warm"},
		]
		for sb_v in shore_slabs:
			var sb := sb_v as Dictionary
			var sb_p: Vector3 = sb["pos"] as Vector3
			var sby_loc := (tile_map.world_surface_y(wp.x + sb_p.x, wp.z + sb_p.z) - wp.y) if tile_map != null else 0.0
			var sbm := _make_palette_box(sb["sz"] as Vector3, String(sb["ramp"]))
			sbm.position = Vector3(sb_p.x, sby_loc + 0.025, sb_p.z)
			sbm.rotation.y = float(sb["ry"])
			root.add_child(sbm)
	else:
		var sand_sleepers := [
			{"pos": Vector3(-0.08, 0.0, pier_z0 - 0.98), "sz": Vector3(3.48, 0.07, 0.38), "ry": 0.025, "ramp": "wood_oak"},
			{"pos": Vector3(0.12, 0.0, pier_z0 - 1.54), "sz": Vector3(2.84, 0.07, 0.36), "ry": -0.04, "ramp": "wood_cedar"},
			{"pos": Vector3(-0.10, 0.0, pier_z0 - 2.10), "sz": Vector3(2.22, 0.06, 0.32), "ry": 0.03, "ramp": "wood_oak"},
		]
		for sl_v in sand_sleepers:
			var sl := sl_v as Dictionary
			var sp_p: Vector3 = sl["pos"] as Vector3
			var sy_loc := (tile_map.world_surface_y(wp.x + sp_p.x, wp.z + sp_p.z) - wp.y) if tile_map != null else 0.0
			var sp_m := _make_palette_box(sl["sz"] as Vector3, String(sl["ramp"]))
			sp_m.position = Vector3(sp_p.x, sy_loc + 0.025, sp_p.z)
			sp_m.rotation.y = float(sl["ry"])
			root.add_child(sp_m)

	# Flanking entry bollards + biome-matched shoreline dressing + side curbs & pilings
	for bx_s in [-2.18, 2.18]:
		var entry_post := _make_palette_box(Vector3(0.28, 0.66, 0.28), "wood_dark")
		entry_post.position = Vector3(bx_s, 0.28, pier_z0 - 0.46)
		root.add_child(entry_post)
		var post_cap := _make_palette_box(Vector3(0.32, 0.08, 0.32), "roof_moss_green" if tour_is_lake else "brass_gold")
		post_cap.position = Vector3(bx_s, 0.64, pier_z0 - 0.46)
		root.add_child(post_cap)
		if catalog != null:
			if tour_is_lake:
				_add_catalog_piece(root, "env_waterside_reeds", Vector3(bx_s * 1.24, -0.05, pier_z0 + 0.32), -16.0 if bx_s < 0.0 else 20.0, Vector3.ONE * 0.90)
				_add_catalog_piece(root, "env_mossy_boulders", Vector3(bx_s * 1.38, -0.04, pier_z0 - 0.88), 14.0 if bx_s < 0.0 else -24.0, Vector3.ONE * 0.78)
			else:
				_add_catalog_piece(root, "env_tall_grass_tuft", Vector3(bx_s * 1.18, -0.02, pier_z0 - 0.96), 24.0 if bx_s < 0.0 else -18.0, Vector3.ONE * 0.82)
				_add_catalog_piece(root, "env_waterside_reeds", Vector3(bx_s * 1.32, -0.06, pier_z0 + 0.42), -14.0 if bx_s < 0.0 else 22.0, Vector3.ONE * 0.78)

	for side_x in [-2.16, 2.16]:
		var curb := _make_palette_box(Vector3(0.18, 0.14, pier_z1 - pier_z0 + 0.28), "wood_dark")
		curb.position = Vector3(side_x, 0.08, (pier_z0 + pier_z1) * 0.5)
		root.add_child(curb)
		for pile_z in [0.4, 2.5, 4.6, 6.55]:
			var piling := _make_palette_box(Vector3(0.30, 1.12, 0.30), "wood_dark")
			piling.position = Vector3(side_x * 0.98, -0.10, pile_z)
			root.add_child(piling)
			var pcap := _make_palette_box(Vector3(0.34, 0.08, 0.34), "roof_moss_green" if tour_is_lake else "brass_gold")
			pcap.position = Vector3(side_x * 0.98, 0.48, pile_z)
			root.add_child(pcap)

	# Pier beacon lantern welcoming travelers back from the wilds
	if catalog != null:
		_add_catalog_piece(root, "lantern_pole_wood", Vector3(-1.92, 0.06, 6.28), 6.0, Vector3.ONE * 1.04)
		_add_solid_box_collider(root, "TourPierLampSolid", Vector3(0.32, 2.00, 0.32), Vector3(-1.92, 1.06, 6.28))
	var pier_lt := OmniLight3D.new()
	pier_lt.position = Vector3(-1.92, 2.25, 6.28)
	pier_lt.light_color = Color("#FFBA60"); pier_lt.light_energy = 0.54; pier_lt.omni_range = 4.8; pier_lt.omni_attenuation = 1.7
	root.add_child(pier_lt)

	# 2. Unified Home-Matched Travel Craft moored cleanly beside the Mystery Island pier!
	var tour_craft: Node3D = null
	if home_is_lake:
		var gangplank := _make_palette_box(Vector3(1.62, 0.09, 1.12), "wood_cedar")
		gangplank.position = Vector3(2.94, 0.05, 4.55)
		root.add_child(gangplank)
		var ferry := _build_lake_ferry_craft_node("TourCraft")
		ferry.position = Vector3(4.95, -0.12, 4.65)
		ferry.rotation.y = 0.08
		root.add_child(ferry)
		tour_craft = ferry
	else:
		var step_dock := _make_palette_box(Vector3(1.85, 0.10, 1.05), "wood_oak")
		step_dock.position = Vector3(-0.65, -0.04, 7.15)
		root.add_child(step_dock)
		var step_curb := _make_palette_box(Vector3(1.92, 0.14, 0.14), "wood_dark")
		step_curb.position = Vector3(-0.65, 0.02, 7.66)
		root.add_child(step_curb)
		var seaplane := _build_seaplane_craft_node("TourCraft")
		seaplane.position = Vector3(-0.85, -0.14, 8.95)
		seaplane.rotation.y = 0.44
		root.add_child(seaplane)
		tour_craft = seaplane
	_merge_static_landmark_meshes(root, "TourDockStatic", [tour_craft] if tour_craft != null else [])

	# 3. Cozy Traveler Campfire clearing (real interactive DIY workbench is placed on tile_map beside it!)
	var po := tile_map.get_plaza_origin()
	var cp := tile_map.cell_center_world(po.x + 2, po.y + 2)
	var camp := Node3D.new()
	camp.name = "TourTravelerCamp"
	camp.position = Vector3(cp.x, cp.y, cp.z)
	_landmarks_root.add_child(camp)
	_add_catalog_piece(camp, "prop_campfire_warm", Vector3.ZERO, 0.0, Vector3.ONE * 0.96)
	_add_solid_box_collider(camp, "TourCampfireSolid", Vector3(1.05, 0.85, 1.05), Vector3(0.0, 0.42, 0.0))
	_campfire_flame = Node3D.new()
	camp.add_child(_campfire_flame)
	var fl_o := _make_box_mesh(Vector3(0.30, 0.42, 0.30), Color(0.95, 0.52, 0.24), true)
	fl_o.position = Vector3(0.0, 0.40, 0.0); _campfire_flame.add_child(fl_o)
	var fl_i := _make_box_mesh(Vector3(0.16, 0.28, 0.16), Color(0.98, 0.84, 0.42), true)
	fl_i.position = Vector3(0.0, 0.44, 0.0); _campfire_flame.add_child(fl_i)
	_campfire_light = OmniLight3D.new()
	_campfire_light.position = Vector3(0.0, 0.90, 0.0)
	_campfire_light.light_color = Color("#FFAA4A"); _campfire_light.light_energy = 0.65
	_campfire_light.omni_range = 4.6; _campfire_light.omni_attenuation = 1.65
	camp.add_child(_campfire_light)
	_campfire_nodes.append(camp)

	# 4. G7 Ocean Tour Snorkel Rack fallback (if landmarks.snorkel_rack_cell is set without an active placement)
	#    and Partner's ephemeral Camp Tour Crate visual beside landmarks.partner_cell!
	_maybe_spawn_tour_snorkel_rack_landmark()
	sync_tour_crate_visual(null)


# The program is identical across worlds. Each flag binds its own texture on its material.
static var _island_flag_shader: Shader = null


func outdoor_material_samples() -> Array[Material]:
	var flag := ShaderMaterial.new()
	flag.shader = _get_island_flag_shader()
	return [flag, _mat_line, _mat_splash]


func _get_island_flag_shader() -> Shader:
	if _island_flag_shader != null:
		return _island_flag_shader
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode cull_disabled, fog_disabled;

uniform sampler2D flag_tex : source_color, filter_nearest, repeat_disable;
uniform float wind_speed = 4.6;
uniform float wave_amp = 0.14;

varying float v_fold;

void vertex() {
	float u = clamp(UV.x, 0.0, 1.0);
	float v = clamp(UV.y, 0.0, 1.0);
	float env = pow(u, 1.25);
	float phase1 = u * 7.2 - TIME * wind_speed + v * 1.15;
	float phase2 = u * 13.5 - TIME * (wind_speed * 1.58) - v * 1.8;
	float z_wave = (sin(phase1) * 0.72 + sin(phase2) * 0.28) * wave_amp * env;
	float y_flutter = cos(phase1 * 0.85 + 0.6) * (wave_amp * 0.34) * env;
	float x_pull = -abs(z_wave) * 0.22 * env;
	VERTEX.z += z_wave;
	VERTEX.y += y_flutter;
	VERTEX.x += x_pull;
	v_fold = cos(phase1) * env;
}

void fragment() {
	vec4 c = texture(flag_tex, UV);
	float shade = clamp(1.0 + v_fold * 0.14, 0.82, 1.14);
	ALBEDO = c.rgb * shade;
	ROUGHNESS = 0.82;
}
"""
	_island_flag_shader = sh
	return sh


func _build_island_flag_rig(parent: Node3D, local_pos: Vector3, town_hall: Variant) -> Node3D:
	var flag_root := Node3D.new()
	flag_root.name = "IslandFlagRig"
	flag_root.position = local_pos
	parent.add_child(flag_root)
	var f_base := _make_palette_box(Vector3(0.62, 0.34, 0.62), "stone_warm")
	f_base.position = Vector3(0.0, 0.17, 0.0); flag_root.add_child(f_base)
	_add_solid_box_collider(flag_root, "FlagBaseSolid", Vector3(0.62, 2.20, 0.62), Vector3(0.0, 1.10, 0.0))
	var f_pole := _make_palette_box(Vector3(0.12, 4.95, 0.12), "wood_oak")
	f_pole.position = Vector3(0.0, 2.64, 0.0); flag_root.add_child(f_pole)
	var f_ball := _make_palette_box(Vector3(0.24, 0.24, 0.24), "brass_gold")
	f_ball.position = Vector3(0.0, 5.18, 0.0); flag_root.add_child(f_ball)
	var fpiv := Node3D.new()
	fpiv.name = "FlagPivot"
	fpiv.position = Vector3(0.07, 4.26, 0.0)
	flag_root.add_child(fpiv)
	var fmi := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(2.10, 1.40)
	qm.subdivide_width = 16
	qm.subdivide_depth = 8
	fmi.mesh = qm
	fmi.position = Vector3(1.05, 0.0, 0.0)
	fpiv.add_child(fmi)
	_island_flag_rigs.append({"pivot": fpiv, "mi": fmi})
	refresh_island_flag(town_hall)
	return fpiv


func refresh_island_flag(town_hall: Variant) -> void:
	if town_hall != null:
		_town_hall_ref = town_hall
	if _town_hall_ref == null or _island_flag_rigs.is_empty():
		return
	var smat: ShaderMaterial = null
	if _town_hall_ref.has_method("build_flag_image"):
		var img: Image = _town_hall_ref.call("build_flag_image") as Image
		if img != null:
			var tex := ImageTexture.create_from_image(img)
			smat = ShaderMaterial.new()
			smat.shader = _get_island_flag_shader()
			smat.set_shader_parameter("flag_tex", tex)
			smat.set_shader_parameter("wind_speed", 4.6)
			smat.set_shader_parameter("wave_amp", 0.14)
	for i in range(_island_flag_rigs.size() - 1, -1, -1):
		var rig: Dictionary = _island_flag_rigs[i]
		var fmi: Variant = rig.get("mi", null)
		var fpiv: Variant = rig.get("pivot", null)
		if fmi == null or not is_instance_valid(fmi) or fpiv == null or not is_instance_valid(fpiv):
			_island_flag_rigs.remove_at(i)
		elif smat != null:
			(fmi as MeshInstance3D).material_override = smat


static func _add_solid_box_collider(parent: Node3D, cname: String, size: Vector3, center: Vector3) -> StaticBody3D:
	if parent == null or size.x <= 0.02 or size.y <= 0.02 or size.z <= 0.02:
		return null
	var sb := StaticBody3D.new()
	sb.name = cname
	sb.collision_layer = ValleyPhysicsContract.LAYER_WORLD_SOLID
	sb.collision_mask = 0
	var cs := CollisionShape3D.new()
	var bx := BoxShape3D.new()
	bx.size = size
	cs.shape = bx
	cs.position = center
	sb.add_child(cs)
	parent.add_child(sb)
	return sb


static func _accum_local_mesh_aabb(node: Node, rel_xf: Transform3D, max_y_sample: float, out_state: Dictionary) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		var nm := mi.name.to_lower()
		if mi.visible and mi.mesh != null and nm.find("shadow") < 0 and nm.find("footprint") < 0 and nm.find("steam") < 0 and nm.find("smoke") < 0 and nm.find("bubble") < 0:
			var bb := mi.mesh.get_aabb()
			if bb.size.length_squared() > 0.00001:
				var p0 := bb.position
				var s0 := bb.size
				var local_min := Vector3(INF, INF, INF)
				var local_max := Vector3(-INF, -INF, -INF)
				for ix in [0.0, 1.0]:
					for iy in [0.0, 1.0]:
						for iz in [0.0, 1.0]:
							var pt := rel_xf * Vector3(p0.x + s0.x * ix, p0.y + s0.y * iy, p0.z + s0.z * iz)
							local_min = local_min.min(pt)
							local_max = local_max.max(pt)
				if local_min.y <= max_y_sample and local_max.y >= 0.04:
					out_state["min"] = (out_state["min"] as Vector3).min(local_min)
					out_state["max"] = (out_state["max"] as Vector3).max(local_max)
					out_state["found"] = true
	for ch in node.get_children():
		if ch is Node3D:
			_accum_local_mesh_aabb(ch, rel_xf * (ch as Node3D).transform, max_y_sample, out_state)
		else:
			_accum_local_mesh_aabb(ch, rel_xf, max_y_sample, out_state)


static func _attach_model_solid_collider(parent: Node3D, model_node: Node3D, cname: String, shrink_xz: float = 0.05, max_y_sample: float = 2.25, min_ext_xz: float = 0.24) -> StaticBody3D:
	if parent == null or model_node == null:
		return null
	var st := {"found": false, "min": Vector3(INF, INF, INF), "max": Vector3(-INF, -INF, -INF)}
	_accum_local_mesh_aabb(model_node, model_node.transform, max_y_sample, st)
	if not bool(st["found"]):
		return null
	var mn: Vector3 = st["min"] as Vector3
	var mx: Vector3 = st["max"] as Vector3
	var sx := maxf(min_ext_xz, (mx.x - mn.x) - shrink_xz * 2.0)
	var sz := maxf(min_ext_xz, (mx.z - mn.z) - shrink_xz * 2.0)
	var y_lo := maxf(0.0, mn.y)
	var sy := clampf(mx.y - y_lo, 0.35, max_y_sample)
	return _add_solid_box_collider(parent, cname, Vector3(sx, sy, sz), Vector3((mn.x + mx.x) * 0.5, y_lo + sy * 0.5, (mn.z + mx.z) * 0.5))


static func _disable_shadows_recursive(node: Node) -> void:
	if node is GeometryInstance3D:
		(node as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for ch in node.get_children():
		_disable_shadows_recursive(ch)


func _add_catalog_piece(parent: Node3D, bid: String, pos: Vector3, rot_y_deg: float = 0.0, scale_v: Vector3 = Vector3.ONE, variant: String = "default", is_ghost: bool = false) -> Node3D:
	var inst := _instantiate_catalog_block(bid, variant, is_ghost)
	if inst == null:
		return null
	inst.position = pos
	inst.rotation_degrees.y = rot_y_deg
	inst.scale = scale_v
	if is_ghost:
		_disable_shadows_recursive(inst)
	parent.add_child(inst)
	return inst


func _build_dressed_bulletin_board(parent: Node3D, board_pos: Vector3) -> void:
	## Dressed Plaza bulletin board with stone plinth, pitched 2-tier shingle roof, pinned notes,
	## flanking fairy-light posts & 5 warm catenary amber bulbs!
	var holder := Node3D.new()
	holder.name = "PlazaBulletinBoard"
	holder.position = board_pos
	parent.add_child(holder)

	var pl := _make_palette_box(Vector3(1.66, 0.12, 0.44), "stone_warm")
	pl.position = Vector3(0.0, 0.06, 0.0); holder.add_child(pl)
	for px_b in [-0.62, 0.62]:
		var post := _make_palette_box(Vector3(0.14, 1.78, 0.14), "wood_cedar")
		post.position = Vector3(px_b, 0.89, 0.0); holder.add_child(post)
	var b_frame := _make_palette_box(Vector3(1.38, 0.90, 0.14), "wood_dark")
	b_frame.position = Vector3(0.0, 1.26, 0.0); holder.add_child(b_frame)
	var b_cork := _make_palette_box(Vector3(1.22, 0.74, 0.16), "wood_oak")
	b_cork.position = Vector3(0.0, 1.26, 0.02); holder.add_child(b_cork)
	# Two-tier pitched shingle roof
	var rf1 := _make_palette_box(Vector3(1.70, 0.14, 0.50), "roof_moss_green")
	rf1.position = Vector3(0.0, 1.80, 0.02); holder.add_child(rf1)
	var rf2 := _make_palette_box(Vector3(1.44, 0.12, 0.34), "roof_terracotta")
	rf2.position = Vector3(0.0, 1.92, 0.0); holder.add_child(rf2)
	# 3 stepped pixel notes + coral pushpin
	var notes := [
		{"pos": Vector3(-0.34, 1.34, 0.115), "sz": Vector3(0.30, 0.34, 0.025), "col": Color("#FAF8F0")},
		{"pos": Vector3(0.04, 1.20, 0.115), "sz": Vector3(0.32, 0.28, 0.025), "col": Color("#DCEAD8")},
		{"pos": Vector3(0.38, 1.35, 0.115), "sz": Vector3(0.26, 0.32, 0.025), "col": Color("#F7E3B5")},
	]
	for nd in notes:
		var nm := _make_box_mesh(nd["sz"] as Vector3, nd["col"] as Color)
		nm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		nm.position = nd["pos"] as Vector3; holder.add_child(nm)
	var pin := _make_box_mesh(Vector3(0.07, 0.07, 0.05), Color("#EE895C"))
	pin.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pin.position = Vector3(-0.34, 1.48, 0.13); holder.add_child(pin)

	# Flanking fairy-light posts, catenary cord & 5 warm glowing amber bulbs
	for fx in [-1.02, 1.02]:
		var fp := _make_palette_box(Vector3(0.10, 2.26, 0.10), "wood_cedar")
		fp.position = Vector3(fx, 1.13, -0.02); holder.add_child(fp)
	var cord := _make_palette_box(Vector3(2.04, 0.035, 0.035), "wood_dark")
	cord.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	cord.position = Vector3(0.0, 2.18, -0.02); holder.add_child(cord)
	for bi in range(5):
		var u := float(bi + 1) / 6.0
		var bx := lerpf(-1.02, 1.02, u)
		var sag := -sin(u * PI) * 0.15
		var bulb := _make_box_mesh(Vector3(0.11, 0.11, 0.11), Color("#FFE39F"), true)
		bulb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		bulb.position = Vector3(bx, 2.13 + sag, -0.02); holder.add_child(bulb)
	var fl := OmniLight3D.new()
	fl.light_color = Color("#FFE39F")
	fl.light_energy = 0.52
	fl.omni_range = 3.8
	fl.omni_attenuation = 1.75
	fl.shadow_enabled = false
	fl.position = Vector3(0.0, 2.04, 0.16)
	holder.add_child(fl)
	_register_subtree_outdoor_lights(holder, "")
	_add_solid_box_collider(holder, "BulletinBoardSolid", Vector3(1.66, 1.90, 0.48), Vector3(0.0, 0.95, 0.0))
	_merge_static_landmark_meshes(holder, "BulletinBoardStatic")


func _build_tent_pavilion(parent: Node3D, scale_f: float, variant: String = "default", add_collider: bool = true) -> void:
	## Reuses handcrafted palette-ramped `prop_camp_tent` GLB at >= 1.24x scale (doorway >= 2.45m tall!)
	var tent_inst := _add_catalog_piece(parent, "prop_camp_tent", Vector3.ZERO, 0.0, Vector3.ONE * scale_f, variant)
	if tent_inst != null:
		if add_collider:
			_attach_model_solid_collider(parent, tent_inst, "TentSolidBody", 0.06, 2.30, 1.60)
		return
	# Headless-safe fallback A-frame matching the real doorway proportions (>= 2.5m tall)
	var hw := 1.85 * scale_f
	var hd := 1.55 * scale_f
	var body := _make_box_mesh(Vector3(hw * 2.0, 2.8 * scale_f, hd * 2.0), Color("#F2E8D6"))
	body.position = Vector3(0.0, 1.4 * scale_f, 0.0)
	parent.add_child(body)
	if add_collider:
		_add_solid_box_collider(parent, "TentSolidBody", Vector3(hw * 2.0, 2.4 * scale_f, hd * 2.0), Vector3(0.0, 1.2 * scale_f, 0.0))


func _build_resident_services_tent(onboarding: IsleOnboardingScript) -> void:
	var po := tile_map.get_plaza_origin()
	var center_x := (float(po.x) + 3.0) * IsleTileMapScript.TILE_SIZE_M + IsleTileMapScript.ORIGIN_X
	var north_z := (float(po.y) + 1.0) * IsleTileMapScript.TILE_SIZE_M + IsleTileMapScript.ORIGIN_Z
	var base_y := tile_map.world_surface_y(center_x, north_z)

	var root := Node3D.new()
	root.name = "ResidentServicesTent"
	root.position = Vector3(center_x, base_y, north_z)
	_landmarks_root.add_child(root)

	var is_partner_mode := (_villagers_ref != null and bool(_villagers_ref.get("manager_only")))
	var movable_plaza := is_partner_mode and tile_map != null and bool(tile_map.landmarks.get("plaza_props_movable", false))
	if is_partner_mode:
		# Partner Cabin replaces the legacy Resident Services tent — keep the center of the brick
		# plaza completely clean and open (no fake tent and no stray wooden stakes).
		if movable_plaza:
			# In movable-plaza mode, the Plaza is pure starter brick flooring + real stowable/movable furniture placements!
			return
	else:
		# Spacious palette-ramped Resident Services Pavilion (1.56x so doorway & eaves shelter 2.875m residents!)
		_build_tent_pavilion(root, WORLD_PAVILION_SCALE, "default", true)

	# Stone perimeter curbing edging the brick Plaza strictly along the plaza border (no overhang into grass!)
	for kx in [-4.0, 0.0, 4.0]:
		_add_catalog_piece(root, "stone_curb_4m", Vector3(kx, -0.35, -2.02), 0.0, Vector3(0.95, 0.55, 0.16), "default")
	for kz in [-0.2, 3.8]:
		_add_catalog_piece(root, "stone_curb_4m", Vector3(-5.90, -0.35, kz), 90.0, Vector3(0.95, 0.55, 0.16), "default")
		_add_catalog_piece(root, "stone_curb_4m", Vector3(5.90, -0.35, kz), 90.0, Vector3(0.95, 0.55, 0.16), "default")

	var atm_x := -4.35 if is_partner_mode else -3.70
	var board_x := -4.45 if is_partner_mode else -3.80
	var diy_x := 4.45 if is_partner_mode else 3.75
	var pots_x := 4.65 if is_partner_mode else 3.35
	var bench_pos := Vector3(4.65, 0.0, 3.35) if is_partner_mode else Vector3(4.05, 0.0, 3.10)
	var diy_z := 0.35 if is_partner_mode else 0.60

	# Crafted MaiValley Plaza Props: wooden lamp posts, hydrangea bushes, sage garden bench, flowerpots!
	_add_catalog_piece(root, "lantern_pole_wood", Vector3(-5.30, 0.0, 2.55), 18.0, Vector3.ONE * 1.16)
	_add_solid_box_collider(root, "PlazaLampLSolid", Vector3(0.38, 2.10, 0.38), Vector3(-5.30, 1.05, 2.55))
	_add_catalog_piece(root, "lantern_pole_wood", Vector3(5.30, 0.0, 2.55), -162.0, Vector3.ONE * 1.16)
	_add_solid_box_collider(root, "PlazaLampRSolid", Vector3(0.38, 2.10, 0.38), Vector3(5.30, 1.05, 2.55))
	var p_bench := _add_catalog_piece(root, "prop_garden_bench", bench_pos, -14.0, Vector3.ONE * 1.14, "sage_bench")
	if p_bench != null:
		_attach_model_solid_collider(root, p_bench, "PlazaBenchSolid", 0.05, 1.40)
	_plaza_bench_info = {
		"world_pos": root.position + bench_pos,
		"rot_deg": -14.0,
		"scale": 1.14,
		"block_id": "prop_garden_bench",
		"uid": "plaza_garden_bench",
	}
	var p_bush_l := _add_catalog_piece(root, "env_bush_hydrangea", Vector3(-5.05, 0.0, -0.75), 14.0, Vector3.ONE * 1.18, "pink_hydrangea")
	if p_bush_l != null:
		_attach_model_solid_collider(root, p_bush_l, "PlazaBushLSolid", 0.08, 1.30)
	var p_bush_r := _add_catalog_piece(root, "env_bush_hydrangea", Vector3(5.05, 0.0, -0.75), -20.0, Vector3.ONE * 1.18, "lavender_hydrangea")
	if p_bush_r != null:
		_attach_model_solid_collider(root, p_bush_r, "PlazaBushRSolid", 0.08, 1.30)
	var p_pots := _add_catalog_piece(root, "prop_flowerpots", Vector3(pots_x, 0.0, 1.95), -12.0, Vector3.ONE * 1.12)
	if p_pots != null:
		_attach_model_solid_collider(root, p_pots, "PlazaPotsSolid", 0.06, 1.20)

	# Outdoor DIY workbench potting bench on right side of Plaza (clean front clearance on po.x+4, po.y+2)!
	var diy_bench := _add_catalog_piece(root, "ugc_diy_workbench", Vector3(diy_x, 0.0, diy_z), -18.0, Vector3.ONE * 1.06)
	if diy_bench != null:
		_attach_model_solid_collider(root, diy_bench, "PlazaDiyBenchSolid", 0.05, 1.60)
	else:
		var stump := _make_box_mesh(Vector3(0.76, 0.62, 0.76), Color(0.56, 0.39, 0.25))
		stump.position = Vector3(diy_x, 0.31, diy_z); root.add_child(stump)
		_add_solid_box_collider(root, "PlazaDiyBenchSolid", Vector3(0.76, 0.62, 0.76), Vector3(diy_x, 0.31, diy_z))

	# Live cloth-waving 16x16 IslandFlagRig standing proudly on the north-right corner of the Plaza!
	var tent_flag_piv := _build_island_flag_rig(root, Vector3(3.85, 0.0, -1.35), _town_hall_ref)

	# Crafted wooden island bulletin board w/ pitched shingle roof, notes & warm fairy-light bulbs
	_build_dressed_bulletin_board(root, Vector3(board_x, 0.0, 0.90))

	# Sculpted Millennium Nook Stop Terminal ATM kiosk
	var atm_base := _make_box_mesh(Vector3(0.92, 0.16, 0.78), Color(0.54, 0.50, 0.44))
	atm_base.position = Vector3(atm_x, 0.08, -0.58); root.add_child(atm_base)
	var atm_body := _make_box_mesh(Vector3(0.82, 1.54, 0.66), Color(0.89, 0.85, 0.76))
	atm_body.position = Vector3(atm_x, 0.92, -0.58); root.add_child(atm_body)
	var atm_bezel := _make_box_mesh(Vector3(0.66, 0.54, 0.10), Color(0.35, 0.33, 0.29))
	atm_bezel.position = Vector3(atm_x, 1.28, -0.26); root.add_child(atm_bezel)
	var atm_scr := _make_box_mesh(Vector3(0.56, 0.42, 0.12), Color(0.42, 0.82, 0.62), true)
	atm_scr.position = Vector3(atm_x, 1.28, -0.24); root.add_child(atm_scr)
	var atm_key := _make_box_mesh(Vector3(0.58, 0.14, 0.22), Color(0.94, 0.91, 0.84))
	atm_key.position = Vector3(atm_x, 0.86, -0.22); atm_key.rotation.x = 0.35; root.add_child(atm_key)
	var atm_canopy := _make_box_mesh(Vector3(0.90, 0.16, 0.78), Color(0.38, 0.66, 0.50))
	atm_canopy.position = Vector3(atm_x, 1.74, -0.56); root.add_child(atm_canopy)
	_add_solid_box_collider(root, "PlazaAtmSolid", Vector3(0.94, 1.82, 0.80), Vector3(atm_x, 0.91, -0.56))
	_merge_static_landmark_meshes(root, "PlazaTentStatic", [tent_flag_piv] if tent_flag_piv != null else [])

	# Warm Plaza Campfire: in partner mode place on southwest plaza corner so the center doorway stays 100% open!
	var fire_root := Node3D.new()
	fire_root.name = "PlazaCampfire"
	fire_root.position = Vector3(-4.25, 0.0, 3.65) if is_partner_mode else Vector3(0.0, 0.0, 4.35)
	root.add_child(fire_root)
	if _add_catalog_piece(fire_root, "prop_campfire_warm", Vector3.ZERO, 0.0, Vector3.ONE * 1.18) == null:
		for i in range(8):
			var ang := float(i) * TAU / 8.0
			var stone := _make_box_mesh(Vector3(0.28, 0.20, 0.24), Color(0.58, 0.56, 0.52))
			stone.position = Vector3(cos(ang) * 0.58, 0.10, sin(ang) * 0.58)
			fire_root.add_child(stone)
	_add_solid_box_collider(fire_root, "PlazaCampfireSolid", Vector3(1.16, 0.95, 1.16), Vector3(0.0, 0.48, 0.0))

	var lit := (onboarding == null or onboarding.phase in [IsleOnboardingScript.PHASE_NAMING_CEREMONY, IsleOnboardingScript.PHASE_DAY1_SLEEP, IsleOnboardingScript.PHASE_ACTIVE])
	_campfire_flame = Node3D.new()
	_campfire_flame.visible = lit
	fire_root.add_child(_campfire_flame)
	var fl_outer := _make_box_mesh(Vector3(0.32, 0.46, 0.32), Color(0.95, 0.52, 0.24), true)
	fl_outer.position = Vector3(0.0, 0.42, 0.0); _campfire_flame.add_child(fl_outer)
	var fl_inner := _make_box_mesh(Vector3(0.18, 0.32, 0.18), Color(0.98, 0.84, 0.42), true)
	fl_inner.position = Vector3(0.0, 0.46, 0.0); _campfire_flame.add_child(fl_inner)

	_campfire_light = OmniLight3D.new()
	_campfire_light.position = Vector3(0.0, 0.95, 0.0)
	_campfire_light.light_color = Color("#FFAA4A")
	_campfire_light.light_energy = 0.72 if lit else 0.0
	_campfire_light.omni_range = 5.2
	_campfire_light.omni_attenuation = 1.65
	fire_root.add_child(_campfire_light)
	_campfire_nodes.append(fire_root)


func _build_resident_services_hall(onboarding: IsleOnboardingScript, town_hall: Variant) -> void:
	## Carbon's Upgraded Resident Services Hall (red_brick_guild + roof_moss_green + clock tower + swaying 16x16 IslandFlagRig!)
	var po := tile_map.get_plaza_origin()
	var center_x := (float(po.x) + 3.0) * IsleTileMapScript.TILE_SIZE_M + IsleTileMapScript.ORIGIN_X
	var north_z := (float(po.y) + 1.0) * IsleTileMapScript.TILE_SIZE_M + IsleTileMapScript.ORIGIN_Z
	var base_y := tile_map.world_surface_y(center_x, north_z)

	var root := Node3D.new()
	root.name = "ResidentServicesHall"
	root.position = Vector3(center_x, base_y, north_z)
	_landmarks_root.add_child(root)

	if catalog != null:
		var hall_spec := {
			"id": "resident_services_hall",
			"pos": [0.0, 0.0, 0.0],
			"width_m": 7.6,
			"depth_m": 4.0,
			"floors": 1,
			"floor_height_m": 4.35,
			"plinth_height_m": 0.76,
			"roof_type": "gable_wide",
			"roof_height_m": 2.55,
			"wing_mode": "none",
			"recessed_porch": false,
			"theme": "red_brick_guild",
			"roof_ramp": "roof_moss_green",
		}
		var hall_bldg := OutdoorBuildingBuilder.build_building_node(hall_spec, catalog)
		root.add_child(hall_bldg)
		_register_building_roof_group(hall_bldg, false)
		var hall_roof_target := _get_crown_mount_target(root, hall_bldg)
		var fz := OutdoorBuildingBuilder.compute_front_wall_local_z(hall_spec, 0)
		_add_catalog_piece(root, "door_double_glass_french", Vector3(0.0, 0.76, fz), 0.0, Vector3.ONE * 1.02, "sage_conservatory")
		_add_catalog_piece(root, "stone_steps_2m", Vector3(0.0, 0.0, fz + 0.64), 0.0, Vector3(1.10, 0.74, 0.62))
		_add_catalog_piece(root, "awning_striped_cafe_3m", Vector3(0.0, 3.92, fz + 0.04), 0.0, Vector3(0.92, 1.02, 1.04), "ochre_stripe")

		# Palette-material Civic Clock Tower Dormer protruding cleanly from front slope + Pendulum Clock + Spire (mounted on BuildingRoofGroup!)
		var clk_body := _make_palette_box(Vector3(1.52, 1.54, 1.26), "wall_cream")
		clk_body.position = _crown_local_pos(hall_roof_target, root, hall_bldg, Vector3(0.0, 6.26, 1.26)); hall_roof_target.add_child(clk_body)
		var clk_trim := _make_palette_box(Vector3(1.70, 0.16, 1.38), "wood_dark")
		clk_trim.position = _crown_local_pos(hall_roof_target, root, hall_bldg, Vector3(0.0, 7.10, 1.26)); hall_roof_target.add_child(clk_trim)
		var clk_cap := _make_palette_box(Vector3(1.42, 0.14, 1.24), "roof_moss_green")
		clk_cap.position = _crown_local_pos(hall_roof_target, root, hall_bldg, Vector3(0.0, 7.25, 1.24)); hall_roof_target.add_child(clk_cap)
		_add_catalog_piece(hall_roof_target, "wall_clock_pendulum", _crown_local_pos(hall_roof_target, root, hall_bldg, Vector3(0.0, 6.28, 1.90)), 0.0, Vector3.ONE * 0.96, "oak_light")
		var hall_spire := OutdoorBuildingBuilder.compute_crown_placement(hall_spec, "roof_weathervane_spire", 1.18)
		_add_catalog_piece(hall_roof_target, "roof_weathervane_spire", _crown_local_pos(hall_roof_target, root, hall_bldg, (hall_spire["pos"] as Vector3) + Vector3(0.0, 0.0, -0.18)), 0.0, Vector3.ONE * 1.18, "verdigris_teal")

		# Symmetric flowerbox windows (clear of corners & lanterns), rear civic windows & side tapestry banner
		_add_catalog_piece(root, "window_shutters_flowerbox", Vector3(-2.72, 2.70, fz), 0.0, Vector3(0.96, 1.04, 1.04), "coral_shutter")
		_add_catalog_piece(root, "window_shutters_flowerbox", Vector3(2.72, 2.70, fz), 0.0, Vector3(0.96, 1.04, 1.04), "coral_shutter")
		_add_catalog_piece(root, "window_shutters_flowerbox", Vector3(-2.10, 2.70, -fz), 180.0, Vector3.ONE * 0.96, "coral_shutter")
		_add_catalog_piece(root, "window_shutters_flowerbox", Vector3(2.10, 2.70, -fz), 180.0, Vector3.ONE * 0.96, "coral_shutter")
		_add_catalog_piece(root, "lantern_wall_iron", Vector3(-1.60, 2.78, fz + 0.04), 0.0, Vector3.ONE * 1.04)
		_add_catalog_piece(root, "lantern_wall_iron", Vector3(1.60, 2.78, fz + 0.04), 0.0, Vector3.ONE * 1.04)
		_add_catalog_piece(root, "wall_banner_tapestry", Vector3(-3.84, 2.86, 0.0), -90.0, Vector3.ONE * 1.08, "coral_gold")
		for lx_l in [-1.72, 1.72]:
			var lnt := OmniLight3D.new()
			lnt.position = Vector3(lx_l, 2.90, fz + 0.44)
			lnt.light_color = Color("#FFB252"); lnt.light_energy = 0.44; lnt.omni_range = 3.8; lnt.omni_attenuation = 1.85
			root.add_child(lnt)

	# Stone perimeter curbing edging the brick Plaza strictly along plaza border
	for kx in [-4.0, 0.0, 4.0]:
		_add_catalog_piece(root, "stone_curb_4m", Vector3(kx, -0.35, -2.02), 0.0, Vector3(0.95, 0.55, 0.16), "default")
	for kz in [-0.2, 3.8]:
		_add_catalog_piece(root, "stone_curb_4m", Vector3(-5.90, -0.35, kz), 90.0, Vector3(0.95, 0.55, 0.16), "default")
		_add_catalog_piece(root, "stone_curb_4m", Vector3(5.90, -0.35, kz), 90.0, Vector3(0.95, 0.55, 0.16), "default")

	var movable_plaza_h := (_villagers_ref != null and bool(_villagers_ref.get("manager_only"))) and tile_map != null and bool(tile_map.landmarks.get("plaza_props_movable", false))
	if movable_plaza_h:
		return

	# Live cloth-waving 16x16 IslandFlagRig at right front plinth (4.25, 0, 2.65)
	_build_island_flag_rig(root, Vector3(4.25, 0.0, 2.65), town_hall)

	# Shifted bulletin board (-4.65, 0, 1.45) to clear 7.4m civic facade + plaza lanterns & bench
	_add_catalog_piece(root, "lantern_pole_wood", Vector3(-5.15, 0.0, 2.65), 18.0, Vector3.ONE)
	_add_solid_box_collider(root, "HallLampLSolid", Vector3(0.36, 2.10, 0.36), Vector3(-5.15, 1.05, 2.65))
	_add_catalog_piece(root, "lantern_pole_wood", Vector3(5.15, 0.0, 2.65), -162.0, Vector3.ONE)
	_add_solid_box_collider(root, "HallLampRSolid", Vector3(0.36, 2.10, 0.36), Vector3(5.15, 1.05, 2.65))
	var h_bench := _add_catalog_piece(root, "prop_garden_bench", Vector3(3.65, 0.0, 3.15), -14.0, Vector3.ONE * 0.94, "sage_bench")
	if h_bench != null:
		_attach_model_solid_collider(root, h_bench, "HallBenchSolid", 0.05, 1.40)
	_plaza_bench_info = {
		"world_pos": root.position + Vector3(3.65, 0.0, 3.15),
		"rot_deg": -14.0,
		"scale": 0.94,
		"block_id": "prop_garden_bench",
		"uid": "plaza_garden_bench",
	}
	var h_diy := _add_catalog_piece(root, "ugc_diy_workbench", Vector3(4.55, 0.0, 0.85), -18.0, Vector3.ONE * 0.94)
	if h_diy != null:
		_attach_model_solid_collider(root, h_diy, "HallDiySolid", 0.05, 1.60)
	_build_dressed_bulletin_board(root, Vector3(-4.65, 0.0, 1.45))

	# Plaza Campfire south of hall
	var fire_root := Node3D.new()
	fire_root.name = "PlazaCampfire"
	fire_root.position = Vector3(0.0, 0.0, 4.1)
	root.add_child(fire_root)
	_add_catalog_piece(fire_root, "prop_campfire_warm", Vector3.ZERO, 0.0, Vector3.ONE * 0.96)
	_add_solid_box_collider(fire_root, "PlazaCampfireSolid", Vector3(1.06, 0.90, 1.06), Vector3(0.0, 0.45, 0.0))
	var lit := (onboarding == null or onboarding.phase in [IsleOnboardingScript.PHASE_NAMING_CEREMONY, IsleOnboardingScript.PHASE_DAY1_SLEEP, IsleOnboardingScript.PHASE_ACTIVE])
	_campfire_flame = Node3D.new()
	_campfire_flame.visible = lit
	fire_root.add_child(_campfire_flame)
	var fl_o := _make_box_mesh(Vector3(0.32, 0.46, 0.32), Color(0.95, 0.52, 0.24), true)
	fl_o.position = Vector3(0.0, 0.42, 0.0); _campfire_flame.add_child(fl_o)
	var fl_i := _make_box_mesh(Vector3(0.18, 0.32, 0.18), Color(0.98, 0.84, 0.42), true)
	fl_i.position = Vector3(0.0, 0.46, 0.0); _campfire_flame.add_child(fl_i)
	_campfire_light = OmniLight3D.new()
	_campfire_light.position = Vector3(0.0, 0.95, 0.0)
	_campfire_light.light_color = Color("#FFAA4A"); _campfire_light.light_energy = 0.72 if lit else 0.0
	_campfire_light.omni_range = 5.2; _campfire_light.omni_attenuation = 1.65
	fire_root.add_child(_campfire_light)
	_campfire_nodes.append(fire_root)


func get_plaza_bench_info() -> Dictionary:
	return _plaza_bench_info


func get_harbor_return_bollard_world_pos() -> Vector3:
	return _harbor_return_bollard_pos


func get_dock_landmark_info() -> Dictionary:
	## Unified dock/pier landmark geometry & region contract for camera, X-Ray occlusion & agent framing.
	if tile_map == null:
		return {}
	var at := tile_map.get_airport_tile()
	var wp := tile_map.cell_center_world(at.x, at.y)
	var is_hb := tile_map.is_harbor_bay()
	var is_lk := tile_map.is_lake()
	return {
		"dock_tile": at,
		"dock_world": wp,
		"has_gatehouse": false,
		"gatehouse_center": wp,
		"gatehouse_half_extents": Vector3.ZERO,
		"region": "harbor_bay" if is_hb else ("lake" if is_lk else "island"),
		"landmark_name": "HarborTwinBerthPier" if is_hb else ("LakesideFerryDock" if is_lk else "AirportSeaplaneDock"),
	}


func _build_harbor_bay_landmarks() -> void:
	## Public Harbor ("海港") Signature Waterfront:
	## - Twin-berth wooden harbor pier (双泊位栈桥) welcoming both Ocean Seaplanes (West Berth)
	##   and Alpine Lake Ferries (East Berth), with return mooring bollard, warm harbor lamps,
	##   striped windsock, lifebuoy post & bobbing channel bell buoy.
	var at := tile_map.get_airport_tile()
	var wp := tile_map.cell_center_world(at.x, at.y)
	var root := Node3D.new()
	root.name = "HarborTwinBerthPier"
	root.position = Vector3(wp.x, wp.y, wp.z)
	_landmarks_root.add_child(root)

	# 1. Wide Central Timber Promenade Pier (8.6m wide, z = -1.2 .. 7.4)
	var pier_z0 := -1.20
	var pier_z1 := 7.40
	var pz := pier_z0
	var plank_idx := 0
	while pz <= pier_z1:
		var p_ramp := "wood_oak" if (plank_idx % 3 != 1) else "wood_cedar"
		var plank := _make_palette_box(Vector3(8.60, 0.09, 0.48), p_ramp)
		plank.position = Vector3(0.0, 0.045, pz)
		root.add_child(plank)
		pz += 0.56
		plank_idx += 1

	# Smooth beveled shore approach ramp & staggered sleeper planks
	var entry_ramp := _make_palette_box(Vector3(8.32, 0.08, 0.62), "wood_cedar")
	entry_ramp.position = Vector3(0.0, 0.02, pier_z0 - 0.46)
	entry_ramp.rotation.x = 0.08
	root.add_child(entry_ramp)
	for sl_v in [
		{"pos": Vector3(-0.12, 0.0, pier_z0 - 1.06), "sz": Vector3(7.20, 0.07, 0.40), "ry": 0.018, "ramp": "wood_oak"},
		{"pos": Vector3(0.14, 0.0, pier_z0 - 1.66), "sz": Vector3(6.10, 0.07, 0.38), "ry": -0.022, "ramp": "wood_cedar"},
	]:
		var sl := sl_v as Dictionary
		var sp_p: Vector3 = sl["pos"] as Vector3
		var sy_loc := (tile_map.world_surface_y(wp.x + sp_p.x, wp.z + sp_p.z) - wp.y) if tile_map != null else 0.0
		var sp_m := _make_palette_box(sl["sz"] as Vector3, String(sl["ramp"]))
		sp_m.position = Vector3(sp_p.x, sy_loc + 0.025, sp_p.z)
		sp_m.rotation.y = float(sl["ry"])
		root.add_child(sp_m)

	# 2. Twin Berth Side Fingers (West Seaplane Berth x = -9.6..-4.3, East Ferry Berth x = +4.3..+9.6)
	for side_s in [-1.0, 1.0]:
		var fx_c: float = side_s * 7.05
		for bi in range(9):
			var b_x: float = side_s * (4.55 + float(bi) * 0.62)
			var f_plank := _make_palette_box(Vector3(0.52, 0.08, 3.60), "wood_oak" if (bi % 2 == 0) else "wood_cedar")
			f_plank.position = Vector3(b_x, 0.02, 4.55)
			root.add_child(f_plank)
		var f_curb_n := _make_palette_box(Vector3(5.65, 0.14, 0.18), "wood_dark")
		f_curb_n.position = Vector3(fx_c, 0.08, 2.75)
		root.add_child(f_curb_n)
		var f_curb_s := _make_palette_box(Vector3(5.65, 0.14, 0.18), "wood_dark")
		f_curb_s.position = Vector3(fx_c, 0.08, 6.35)
		root.add_child(f_curb_s)
		for px_f in [side_s * 5.2, side_s * 9.55]:
			for pz_f in [2.80, 6.30]:
				var pile_f := _make_palette_box(Vector3(0.30, 1.12, 0.30), "wood_dark")
				pile_f.position = Vector3(px_f, -0.10, pz_f)
				root.add_child(pile_f)
				var pcap_f := _make_palette_box(Vector3(0.34, 0.08, 0.34), "brass_gold")
				pcap_f.position = Vector3(px_f, 0.48, pz_f)
				root.add_child(pcap_f)

	# Central pier curbs & brass-capped mooring pilings
	for side_x in [-4.34, 4.34]:
		var curb_n := _make_palette_box(Vector3(0.18, 0.14, 3.95), "wood_dark")
		curb_n.position = Vector3(side_x, 0.08, 0.78)
		root.add_child(curb_n)
		for pile_z in [-0.85, 1.65, 6.85]:
			var piling := _make_palette_box(Vector3(0.32, 1.14, 0.32), "wood_dark")
			piling.position = Vector3(side_x * 0.99, -0.08, pile_z)
			root.add_child(piling)
			var cap := _make_palette_box(Vector3(0.36, 0.09, 0.36), "brass_gold")
			cap.position = Vector3(side_x * 0.99, 0.50, pile_z)
			root.add_child(cap)

	# Prominent Return Mooring Bollard & Harbor Departure Post at south-center pier head (interactive!)
	var bol_local := Vector3(-1.85, 0.0, 6.45)
	var bol_base := _make_palette_box(Vector3(0.54, 0.16, 0.54), "stone_warm")
	bol_base.position = bol_local + Vector3(0.0, 0.12, 0.0)
	root.add_child(bol_base)
	var bol_post := _make_palette_box(Vector3(0.36, 0.86, 0.36), "wood_dark")
	bol_post.position = bol_local + Vector3(0.0, 0.56, 0.0)
	root.add_child(bol_post)
	var bol_rope := _make_palette_box(Vector3(0.42, 0.18, 0.42), "wood_drift")
	bol_rope.position = bol_local + Vector3(0.0, 0.64, 0.0)
	root.add_child(bol_rope)
	var bol_cap := _make_palette_box(Vector3(0.44, 0.12, 0.44), "brass_gold")
	bol_cap.position = bol_local + Vector3(0.0, 1.04, 0.0)
	root.add_child(bol_cap)
	_add_solid_box_collider(root, "HarborReturnBollardSolid", Vector3(0.56, 1.16, 0.56), bol_local + Vector3(0.0, 0.58, 0.0))
	_harbor_return_bollard_pos = wp + bol_local

	# Twin warm pier beacon lanterns welcoming arriving & returning travelers
	for lx_s in [-3.92, 3.92]:
		if catalog != null:
			_add_catalog_piece(root, "lantern_pole_wood", Vector3(lx_s, 0.08, 6.85), 8.0 if lx_s < 0.0 else -8.0, Vector3.ONE * 1.04)
			_add_solid_box_collider(root, "HarborPierLamp_%d" % (0 if lx_s < 0.0 else 1), Vector3(0.34, 2.05, 0.34), Vector3(lx_s, 1.08, 6.85))
		var h_lt := OmniLight3D.new()
		h_lt.position = Vector3(lx_s, 2.28, 6.85)
		h_lt.light_color = Color("#FFBA62")
		h_lt.light_energy = 0.58
		h_lt.omni_range = 5.4
		h_lt.omni_attenuation = 1.65
		root.add_child(h_lt)

	# Fluttering striped harbor windsock mast on west pier shoulder
	var ws_mast := _make_palette_box(Vector3(0.12, 3.45, 0.12), "wood_oak")
	ws_mast.position = Vector3(-4.15, 1.76, 0.45)
	root.add_child(ws_mast)
	var ws_top := _make_palette_box(Vector3(0.20, 0.16, 0.20), "brass_gold")
	ws_top.position = Vector3(-4.15, 3.52, 0.45)
	root.add_child(ws_top)
	var ws_piv := Node3D.new()
	ws_piv.name = "HarborWindsockPivot"
	ws_piv.position = Vector3(-4.15, 3.34, 0.45)
	ws_piv.rotation.y = -0.32
	root.add_child(ws_piv)
	_harbor_windsock_pivot = ws_piv
	for wi in range(4):
		var w_sz := lerpf(0.30, 0.16, float(wi) / 3.0)
		var w_seg := _make_palette_box(Vector3(0.30, w_sz, w_sz), "roof_terracotta" if (wi % 2 == 0) else "wall_cream")
		w_seg.position = Vector3(0.22 + float(wi) * 0.28, -float(wi) * 0.025, 0.0)
		ws_piv.add_child(w_seg)

	# Coral-and-cream harbor lifebuoy post on east pier shoulder
	var buoy_post := _make_palette_box(Vector3(0.18, 1.24, 0.18), "wood_oak")
	buoy_post.position = Vector3(4.12, 0.66, 0.55)
	root.add_child(buoy_post)
	var ring_root := Node3D.new()
	ring_root.position = Vector3(4.24, 0.92, 0.55)
	root.add_child(ring_root)
	for ri in range(4):
		var is_h := (ri % 2 == 0)
		var seg := _make_palette_box(Vector3(0.10, 0.14 if is_h else 0.44, 0.44 if is_h else 0.14), "roof_terracotta" if is_h else "wall_cream")
		seg.position = Vector3(0.0, 0.22 if ri == 0 else (-0.22 if ri == 2 else 0.0), 0.22 if ri == 1 else (-0.22 if ri == 3 else 0.0))
		ring_root.add_child(seg)

	# 3. Twin Moored Travel Craft:
	#    West Berth -> Ocean Seaplane (_seaplane_node); East Berth -> Alpine Lake Ferry Boat (_lake_boat_node)
	var plane := _build_seaplane_craft_node("HarborWestBerthSeaplane")
	plane.position = Vector3(-7.45, -0.14, 9.15)
	plane.rotation.y = 0.36
	root.add_child(plane)
	var ferry := _build_lake_ferry_craft_node("HarborEastBerthFerry")
	ferry.position = Vector3(7.65, -0.12, 8.95)
	ferry.rotation.y = -0.22
	root.add_child(ferry)

	# 4. Bobbing Channel Bell Buoy out in the eastern bay entrance
	var buoy_pos := Vector3(17.2, -0.14, 9.20)
	var b_cell := IsleTileMapScript.world_to_cell(wp.x + buoy_pos.x, wp.z + buoy_pos.z)
	if tile_map.in_bounds(b_cell.x, b_cell.y) and tile_map.get_ground(b_cell.x, b_cell.y) == IsleTileMapScript.Ground.SEA:
		var buoy := Node3D.new()
		buoy.name = "HarborChannelBuoy"
		buoy.position = buoy_pos
		root.add_child(buoy)
		_harbor_buoy_node = buoy
		var b_float := _make_palette_box(Vector3(0.76, 0.34, 0.76), "roof_terracotta")
		b_float.position = Vector3(0.0, 0.14, 0.0)
		buoy.add_child(b_float)
		var b_collar := _make_palette_box(Vector3(0.56, 0.16, 0.56), "wall_cream")
		b_collar.position = Vector3(0.0, 0.38, 0.0)
		buoy.add_child(b_collar)
		var b_tower := _make_palette_box(Vector3(0.24, 0.72, 0.24), "roof_terracotta")
		b_tower.position = Vector3(0.0, 0.80, 0.0)
		buoy.add_child(b_tower)
		var b_lamp := _make_box_mesh(Vector3(0.22, 0.22, 0.22), Color("#FFE49C"), true)
		b_lamp.position = Vector3(0.0, 1.24, 0.0)
		buoy.add_child(b_lamp)
		_merge_static_landmark_meshes(buoy, "HarborBuoyStatic")

	if _harbor_windsock_pivot != null:
		_merge_static_landmark_meshes(_harbor_windsock_pivot, "WindsockStatic")
	var excl_hb: Array[Node] = []
	if _harbor_windsock_pivot != null: excl_hb.append(_harbor_windsock_pivot)
	if _harbor_buoy_node != null: excl_hb.append(_harbor_buoy_node)
	if plane != null: excl_hb.append(plane)
	if ferry != null: excl_hb.append(ferry)
	_merge_static_landmark_meshes(root, "HarborPierStatic", excl_hb)


func _build_airport_dock_and_seaplane() -> void:
	if tile_map != null and tile_map.is_lake():
		_build_lakeside_boathouse_and_ferry()
		return
	var at := tile_map.get_airport_tile()
	var wp := tile_map.airport_base_world()
	var root := Node3D.new()
	root.name = "AirportSeaplaneDock"
	root.position = Vector3(wp.x, wp.y, wp.z)
	_landmarks_root.add_child(root)

	# 1. Raised 3D Timber Boardwalk Pier, Smooth Beveled Beach Approach, Side Curbs & Seaplane Step-Dock
	var pier_z0 := IsleTileMapScript.AIRPORT_PLANK_START_Z
	var pier_z1 := tile_map.airport_pier_end_z()
	_build_arrival_planks(root, false)
	# Smooth beveled timber ramp lip descending gently into beach sand (eliminates harsh vertical step!)
	var entry_ramp := _make_palette_box(Vector3(4.06, 0.07, 0.56), "wood_cedar")
	entry_ramp.position = Vector3(0.0, 0.02, pier_z0 - 0.44)
	entry_ramp.rotation.x = 0.09
	root.add_child(entry_ramp)
	# Staggered half-buried coastal driftwood sleeper planks grounded cleanly onto sloping beach sand
	var sand_sleepers := [
		{"pos": Vector3(-0.08, 0.0, pier_z0 - 0.98), "sz": Vector3(3.52, 0.07, 0.38), "ry": 0.025, "ramp": "wood_oak"},
		{"pos": Vector3(0.14, 0.0, pier_z0 - 1.54), "sz": Vector3(2.88, 0.07, 0.36), "ry": -0.04, "ramp": "wood_cedar"},
		{"pos": Vector3(-0.12, 0.0, pier_z0 - 2.12), "sz": Vector3(2.26, 0.06, 0.32), "ry": 0.035, "ramp": "wood_oak"},
	]
	for sl_v in sand_sleepers:
		var sl := sl_v as Dictionary
		var sp_p: Vector3 = sl["pos"] as Vector3
		var sy_loc := (tile_map.world_surface_y(wp.x + sp_p.x, wp.z + sp_p.z) - wp.y) if tile_map != null else 0.0
		var sp_m := _make_palette_box(sl["sz"] as Vector3, String(sl["ramp"]))
		sp_m.position = Vector3(sp_p.x, sy_loc + 0.025, sp_p.z)
		sp_m.rotation.y = float(sl["ry"])
		root.add_child(sp_m)
	# Flanking low weathered entry mooring bollards + coastal beach grass & warm pebbles softening the shoulders
	for bx_s in [-2.18, 2.18]:
		var entry_post := _make_palette_box(Vector3(0.28, 0.66, 0.28), "wood_dark")
		entry_post.position = Vector3(bx_s, 0.28, pier_z0 - 0.48)
		root.add_child(entry_post)
		var rope_wrap := _make_palette_box(Vector3(0.32, 0.14, 0.32), "wood_drift")
		rope_wrap.position = Vector3(bx_s, 0.44, pier_z0 - 0.48)
		root.add_child(rope_wrap)
		var post_cap := _make_palette_box(Vector3(0.30, 0.07, 0.30), "brass_gold")
		post_cap.position = Vector3(bx_s, 0.64, pier_z0 - 0.48)
		root.add_child(post_cap)
		if catalog != null:
			_add_catalog_piece(root, "env_tall_grass_tuft", Vector3(bx_s * 1.18, -0.02, pier_z0 - 0.96), 24.0 if bx_s < 0.0 else -18.0, Vector3.ONE * 0.82)
			_add_catalog_piece(root, "env_waterside_reeds", Vector3(bx_s * 1.32, -0.06, pier_z0 + 0.42), -14.0 if bx_s < 0.0 else 22.0, Vector3.ONE * 0.78)
	for side_x in [-2.16, 2.16]:
		var curb := _make_palette_box(Vector3(0.18, 0.14, pier_z1 - pier_z0 + 0.28), "wood_dark")
		curb.position = Vector3(side_x, 0.08, (pier_z0 + pier_z1) * 0.5)
		root.add_child(curb)
		for pile_z in [0.4, 2.6, 4.8, 6.75]:
			var piling := _make_palette_box(Vector3(0.30, 1.08, 0.30), "wood_dark")
			piling.position = Vector3(side_x * 0.98, -0.10, pile_z)
			root.add_child(piling)
			var cap := _make_palette_box(Vector3(0.34, 0.08, 0.34), "brass_gold")
			cap.position = Vector3(side_x * 0.98, 0.48, pile_z)
			root.add_child(cap)
	# Lower Seaplane Boarding Platform at southern pier tip
	var step_dock := _make_palette_box(Vector3(1.85, 0.10, 1.05), "wood_oak")
	step_dock.position = Vector3(-0.65, -0.04, 7.15)
	root.add_child(step_dock)
	var step_curb := _make_palette_box(Vector3(1.92, 0.14, 0.14), "wood_dark")
	step_curb.position = Vector3(-0.65, 0.02, 7.66)
	root.add_child(step_curb)

	# Pier Beacon Lantern, Lifebuoy Post, Waiting Luggage Trunks & Animated Harbor Windsock
	if catalog != null:
		_add_catalog_piece(root, "lantern_pole_wood", Vector3(-1.92, 0.06, 6.48), 6.0, Vector3.ONE * 0.96)
		_add_solid_box_collider(root, "PierLampSolid", Vector3(0.32, 2.00, 0.32), Vector3(-1.92, 1.06, 6.48))
		var p_sack := _add_catalog_piece(root, "prop_flour_sack", Vector3(-1.56, 0.08, 2.95), 18.0, Vector3.ONE * 0.88)
		if p_sack != null:
			_attach_model_solid_collider(root, p_sack, "PierSackSolid", 0.04, 1.00)
	var pier_lt := OmniLight3D.new()
	pier_lt.position = Vector3(-1.92, 2.15, 6.48)
	pier_lt.light_color = Color("#FFB85E"); pier_lt.light_energy = 0.52; pier_lt.omni_range = 4.6; pier_lt.omni_attenuation = 1.7
	root.add_child(pier_lt)

	# Traveler wooden trunk & parcel stack on left pier apron (central 2.4m pier walkway stays 100% clear)
	var trunk := _make_palette_box(Vector3(0.76, 0.44, 0.50), "wood_dark")
	trunk.position = Vector3(-1.52, 0.28, 3.62); trunk.rotation.y = 0.18; root.add_child(trunk)
	var trunk_band := _make_palette_box(Vector3(0.78, 0.08, 0.52), "brass_gold")
	trunk_band.position = Vector3(-1.52, 0.36, 3.62); trunk_band.rotation.y = 0.18; root.add_child(trunk_band)
	var parcel := _make_palette_box(Vector3(0.52, 0.30, 0.40), "roof_terracotta")
	parcel.position = Vector3(-1.48, 0.64, 3.58); parcel.rotation.y = -0.14; root.add_child(parcel)
	_add_solid_box_collider(root, "PierTrunkSolid", Vector3(0.78, 0.82, 0.54), Vector3(-1.52, 0.44, 3.62))

	# Coral-and-cream harbor lifebuoy post on right pier edge
	var buoy_post := _make_palette_box(Vector3(0.18, 1.24, 0.18), "wood_oak")
	buoy_post.position = Vector3(1.94, 0.66, 3.55); root.add_child(buoy_post)
	var ring_root := Node3D.new()
	ring_root.position = Vector3(2.06, 0.92, 3.55)
	root.add_child(ring_root)
	for ri in range(4):
		var seg_ramp := "roof_terracotta" if (ri % 2 == 0) else "wall_cream"
		var is_h := (ri % 2 == 0)
		var seg := _make_palette_box(Vector3(0.10, 0.14 if is_h else 0.44, 0.44 if is_h else 0.14), seg_ramp)
		var off_y := (0.22 if ri == 0 else (-0.22 if ri == 2 else 0.0))
		var off_z := (0.22 if ri == 1 else (-0.22 if ri == 3 else 0.0))
		seg.position = Vector3(0.0, off_y, off_z)
		ring_root.add_child(seg)

	# Fluttering striped harbor windsock mast on upper-left pier edge
	var ws_mast := _make_palette_box(Vector3(0.12, 3.35, 0.12), "wood_oak")
	ws_mast.position = Vector3(-2.12, 1.72, 0.85); root.add_child(ws_mast)
	var ws_top := _make_palette_box(Vector3(0.20, 0.16, 0.20), "brass_gold")
	ws_top.position = Vector3(-2.12, 3.44, 0.85); root.add_child(ws_top)
	var ws_piv := Node3D.new()
	ws_piv.name = "HarborWindsockPivot"
	ws_piv.position = Vector3(-2.12, 3.26, 0.85)
	ws_piv.rotation.y = -0.35
	root.add_child(ws_piv)
	_harbor_windsock_pivot = ws_piv
	for wi in range(4):
		var w_sz := lerpf(0.30, 0.16, float(wi) / 3.0)
		var w_ramp := "roof_terracotta" if (wi % 2 == 0) else "wall_cream"
		var w_seg := _make_palette_box(Vector3(0.30, w_sz, w_sz), w_ramp)
		w_seg.position = Vector3(0.22 + float(wi) * 0.28, -float(wi) * 0.025, 0.0)
		ws_piv.add_child(w_seg)

	# 3. Unified Palette-Shaded Twin-Pontoon Seaplane moored in real ocean water right off the southern pier tip!
	var plane := _build_seaplane_craft_node("MaiSeaplane")
	plane.position = Vector3(-0.85, -0.14, 8.95)
	plane.rotation.y = 0.44
	root.add_child(plane)

	# 4. Scenic Eastern Harbor Coastline & Offshore Channel Buoy (non-blocking visual framing!)
	if catalog != null and tile_map != null:
		var coastal_specs := [
			{"dx": 5, "dz": -1, "id": "prop_low_lantern_wood", "sc": 0.96, "rot": -16.0},
			{"dx": 7, "dz": 0, "id": "env_waterside_reeds", "sc": 0.94, "rot": 18.0},
			{"dx": 9, "dz": -1, "id": "env_wildflower_patch", "sc": 0.95, "rot": -24.0},
			{"dx": 10, "dz": 1, "id": "env_waterside_reeds", "sc": 1.04, "rot": -12.0},
			{"dx": 11, "dz": -2, "id": "env_tall_grass_tuft", "sc": 0.92, "rot": 32.0},
			{"dx": 12, "dz": 0, "id": "env_wildflower_patch", "sc": 0.90, "rot": 15.0},
		]
		for cs_v in coastal_specs:
			var cs := cs_v as Dictionary
			var tx := at.x + int(cs["dx"])
			var tz := at.y + int(cs["dz"])
			if tile_map.in_bounds(tx, tz) and not tile_map.is_water_cell(tx, tz) and tile_map.get_any_placement_at(tx, tz).is_empty():
				var cw := tile_map.cell_center_world(tx, tz) - wp
				_add_catalog_piece(root, String(cs["id"]), cw, float(cs["rot"]), Vector3.ONE * float(cs["sc"]))
		# Offshore mossy sea-stack reef boulders in open ocean east of pier
		for reef_off in [Vector3(19.2, -0.34, 9.2), Vector3(21.4, -0.40, 8.0)]:
			var r_cell := IsleTileMapScript.world_to_cell(wp.x + reef_off.x, wp.z + reef_off.z)
			if tile_map.in_bounds(r_cell.x, r_cell.y) and tile_map.get_ground(r_cell.x, r_cell.y) == IsleTileMapScript.Ground.SEA:
				_add_catalog_piece(root, "env_mossy_boulders", reef_off, 28.0, Vector3(1.18, 0.92, 1.12))

	# Bobbing coral-and-cream Harbor Channel Bell Buoy out in the eastern ocean vista
	var buoy_pos := Vector3(16.6, -0.14, 8.85)
	var b_cell := IsleTileMapScript.world_to_cell(wp.x + buoy_pos.x, wp.z + buoy_pos.z)
	if tile_map == null or (tile_map.in_bounds(b_cell.x, b_cell.y) and tile_map.get_ground(b_cell.x, b_cell.y) == IsleTileMapScript.Ground.SEA):
		var buoy := Node3D.new()
		buoy.name = "HarborChannelBuoy"
		buoy.position = buoy_pos
		root.add_child(buoy)
		_harbor_buoy_node = buoy
		var b_float := _make_palette_box(Vector3(0.76, 0.34, 0.76), "roof_terracotta")
		b_float.position = Vector3(0.0, 0.14, 0.0); buoy.add_child(b_float)
		var b_collar := _make_palette_box(Vector3(0.56, 0.16, 0.56), "wall_cream")
		b_collar.position = Vector3(0.0, 0.38, 0.0); buoy.add_child(b_collar)
		var b_tower := _make_palette_box(Vector3(0.24, 0.72, 0.24), "roof_terracotta")
		b_tower.position = Vector3(0.0, 0.80, 0.0); buoy.add_child(b_tower)
		var b_lamp := _make_box_mesh(Vector3(0.22, 0.22, 0.22), Color("#FFE49C"), true)
		b_lamp.position = Vector3(0.0, 1.24, 0.0); buoy.add_child(b_lamp)
		_merge_static_landmark_meshes(buoy, "HarborBuoyStatic")
	if _harbor_windsock_pivot != null:
		_merge_static_landmark_meshes(_harbor_windsock_pivot, "WindsockStatic")
	var excl_ap: Array[Node] = []
	if _harbor_windsock_pivot != null: excl_ap.append(_harbor_windsock_pivot)
	if _harbor_buoy_node != null: excl_ap.append(_harbor_buoy_node)
	if plane != null: excl_ap.append(plane)
	_merge_static_landmark_meshes(root, "AirportDockStatic", excl_ap)


func _build_lakeside_boathouse_and_ferry() -> void:
	## Lake District Signature Waterfront: open cedar ferry boardwalk, alpine trailhead signpost,
	## moored wooden Lake Ferry Boat, scenic lakeside fishing jetty & lush reed/boulder shoreline vista.
	var at := tile_map.get_airport_tile()
	var wp := tile_map.airport_base_world()
	var root := Node3D.new()
	root.name = "LakesideFerryDock"
	root.position = Vector3(wp.x, wp.y, wp.z)
	_landmarks_root.add_child(root)

	# Alpine wooden trailhead signpost on the west pier entry flank (keeps open entry lane clear!)
	var sign_post := _make_palette_box(Vector3(0.16, 2.15, 0.16), "wood_dark")
	sign_post.position = Vector3(-2.35, 1.08, 1.25); root.add_child(sign_post)
	_add_solid_box_collider(root, "BhSignpostSolid", Vector3(0.38, 2.10, 0.38), Vector3(-2.35, 1.05, 1.25))
	var sign_arm_a := _make_palette_box(Vector3(0.95, 0.24, 0.09), "wood_oak")
	sign_arm_a.position = Vector3(-1.96, 1.88, 1.25); sign_arm_a.rotation.y = 0.16; root.add_child(sign_arm_a)
	var sign_arm_b := _make_palette_box(Vector3(0.86, 0.22, 0.09), "wood_cedar")
	sign_arm_b.position = Vector3(-2.72, 1.56, 1.25); sign_arm_b.rotation.y = -0.22; root.add_child(sign_arm_b)

	# 1. Cedar Timber Lakeside Ferry Pier, Flagstone Shore Transition & Moss-Trimmed Pilings
	var pier_z0 := IsleTileMapScript.AIRPORT_PLANK_START_Z
	var pier_z1 := tile_map.airport_pier_end_z()
	_build_arrival_planks(root, true)
	# Smooth sloped cedar threshold & mossy stone stepping slabs joining the lakeside trail organically
	var lk_ramp := _make_palette_box(Vector3(4.06, 0.07, 0.54), "wood_oak")
	lk_ramp.position = Vector3(0.0, 0.02, pier_z0 - 0.42)
	lk_ramp.rotation.x = 0.09
	root.add_child(lk_ramp)
	var lake_slabs := [
		{"pos": Vector3(-0.35, 0.0, pier_z0 - 1.00), "sz": Vector3(1.55, 0.08, 0.62), "ry": 0.08, "ramp": "stone_warm"},
		{"pos": Vector3(0.95, 0.0, pier_z0 - 1.12), "sz": Vector3(1.22, 0.08, 0.56), "ry": -0.12, "ramp": "stone_warm"},
		{"pos": Vector3(0.18, 0.0, pier_z0 - 1.72), "sz": Vector3(1.62, 0.07, 0.58), "ry": -0.05, "ramp": "stone_warm"},
		{"pos": Vector3(-0.42, 0.0, pier_z0 - 2.38), "sz": Vector3(1.36, 0.07, 0.52), "ry": 0.11, "ramp": "stone_warm"},
	]
	for sb_v in lake_slabs:
		var sb := sb_v as Dictionary
		var sb_p: Vector3 = sb["pos"] as Vector3
		var sby_loc := (tile_map.world_surface_y(wp.x + sb_p.x, wp.z + sb_p.z) - wp.y) if tile_map != null else 0.0
		var sbm := _make_palette_box(sb["sz"] as Vector3, String(sb["ramp"]))
		sbm.position = Vector3(sb_p.x, sby_loc + 0.025, sb_p.z)
		sbm.rotation.y = float(sb["ry"])
		root.add_child(sbm)
	# Flanking cedar entry bollards + mossy shoreline boulders, lakeside reeds & warm stone garden lantern
	for lbx in [-2.18, 2.18]:
		var lpost := _make_palette_box(Vector3(0.28, 0.68, 0.28), "wood_dark")
		lpost.position = Vector3(lbx, 0.28, pier_z0 - 0.46)
		root.add_child(lpost)
		var lmcap := _make_palette_box(Vector3(0.32, 0.08, 0.32), "roof_moss_green")
		lmcap.position = Vector3(lbx, 0.64, pier_z0 - 0.46)
		root.add_child(lmcap)
		if catalog != null:
			_add_catalog_piece(root, "env_waterside_reeds", Vector3(lbx * 1.24, -0.05, pier_z0 + 0.35), -18.0 if lbx < 0.0 else 20.0, Vector3.ONE * 0.92)
			_add_catalog_piece(root, "env_mossy_boulders", Vector3(lbx * 1.38, -0.04, pier_z0 - 0.88), 16.0 if lbx < 0.0 else -26.0, Vector3.ONE * 0.80)
	if catalog != null:
		_add_catalog_piece(root, "prop_low_lantern_wood", Vector3(2.42, -0.02, pier_z0 - 1.48), -18.0, Vector3.ONE * 0.96, "stone_garden")
	for side_x in [-2.16, 2.16]:
		var curb := _make_palette_box(Vector3(0.18, 0.14, pier_z1 - pier_z0 + 0.28), "wood_dark")
		curb.position = Vector3(side_x, 0.08, (pier_z0 + pier_z1) * 0.5)
		root.add_child(curb)
		for pile_z in [0.4, 2.5, 4.6, 6.55]:
			var piling := _make_palette_box(Vector3(0.32, 1.14, 0.32), "wood_dark")
			piling.position = Vector3(side_x * 0.98, -0.08, pile_z)
			root.add_child(piling)
			var moss_cap := _make_palette_box(Vector3(0.34, 0.09, 0.34), "roof_moss_green")
			moss_cap.position = Vector3(side_x * 0.98, 0.48, pile_z)
			root.add_child(moss_cap)

	var step_dock := _make_palette_box(Vector3(1.95, 0.10, 1.05), "wood_cedar")
	step_dock.position = Vector3(-0.65, -0.04, 7.05)
	root.add_child(step_dock)
	# Place the lakeside pier beacon on a dedicated outer-west cedar piling so it frames the pier warmly
	# without crossing in front of onboarding/title preview residents standing on the timber deck!
	var lamp_piling := _make_palette_box(Vector3(0.42, 1.18, 0.42), "wood_dark")
	lamp_piling.position = Vector3(-2.62, -0.06, 5.88)
	root.add_child(lamp_piling)
	var lamp_cap := _make_palette_box(Vector3(0.46, 0.08, 0.46), "wood_cedar")
	lamp_cap.position = Vector3(-2.62, 0.52, 5.88)
	root.add_child(lamp_cap)
	if catalog != null:
		_add_catalog_piece(root, "lantern_pole_wood", Vector3(-2.62, 0.56, 5.88), 6.0, Vector3.ONE * 0.98)
		_add_solid_box_collider(root, "LakePierLampSolid", Vector3(0.44, 2.20, 0.44), Vector3(-2.62, 1.16, 5.88))
		if catalog.has_block("prop_fish_creel"):
			var f_cr := _add_catalog_piece(root, "prop_fish_creel", Vector3(1.56, 0.08, 5.45), -22.0, Vector3.ONE * 1.12)
			if f_cr != null:
				_attach_model_solid_collider(root, f_cr, "LakeCreelSolid", 0.04, 1.00)
	var pier_lt := OmniLight3D.new()
	pier_lt.position = Vector3(-2.62, 2.66, 5.88)
	pier_lt.light_color = Color("#FFBA60"); pier_lt.light_energy = 0.56; pier_lt.omni_range = 5.2; pier_lt.omni_attenuation = 1.68
	root.add_child(pier_lt)

	# 3. Unified Grand Lakeside Launch / Ferry Boat (`LakeFerryBoat` — flush gangplank connecting directly from east pier curb!)
	var gangplank := _make_palette_box(Vector3(1.62, 0.09, 1.12), "wood_cedar")
	gangplank.position = Vector3(2.94, 0.05, 4.55)
	root.add_child(gangplank)
	var boat := _build_lake_ferry_craft_node("LakeFerryBoat")
	boat.position = Vector3(4.95, -0.12, 4.65)
	boat.rotation.y = 0.08
	root.add_child(boat)
	_merge_static_landmark_meshes(root, "LakeDockStatic", [boat])

	# 4. Scenic Eastern & Western Lake Shoreline Framing (reeds, mossy boulders, pines, stone lanterns)
	if catalog != null and tile_map != null:
		var lake_vista_specs := [
			{"dx": 5, "dz": -1, "id": "prop_low_lantern_wood", "sc": 1.12, "rot": -16.0, "var": "stone_garden"},
			{"dx": 7, "dz": 0, "id": "env_waterside_reeds", "sc": 1.18, "rot": 18.0, "var": "default"},
			{"dx": 8, "dz": -1, "id": "env_mossy_boulders", "sc": 1.24, "rot": 24.0, "var": "default"},
			{"dx": 10, "dz": 0, "id": "env_waterside_reeds", "sc": 1.22, "rot": -12.0, "var": "default"},
			{"dx": 11, "dz": -2, "id": "env_wildflower_patch", "sc": 1.12, "rot": 22.0, "var": "lavender_field"},
			{"dx": -6, "dz": 0, "id": "env_waterside_reeds", "sc": 1.16, "rot": -28.0, "var": "default"},
			{"dx": -8, "dz": -1, "id": "env_mossy_boulders", "sc": 1.18, "rot": -15.0, "var": "slate_rocks"},
		]
		for ls_v in lake_vista_specs:
			var ls := ls_v as Dictionary
			var tx := at.x + int(ls["dx"])
			var tz := at.y + int(ls["dz"])
			if not tile_map.in_bounds(tx, tz):
				continue
			var lg := tile_map.get_ground(tx, tz)
			if lg != IsleTileMapScript.Ground.GRASS and lg != IsleTileMapScript.Ground.ROCK_SHORE:
				continue
			if tile_map.get_path(tx, tz) != IsleTileMapScript.PathKind.NONE or tile_map.is_gatehouse_cell(tx, tz):
				continue
			if tile_map.is_bridge_or_abutment_cell(tx, tz) or tile_map.is_ramp_or_approach_cell(tx, tz):
				continue
			if tile_map.is_plaza_landmark_cell(tx, tz) or tile_map.is_plaza_curb_clearance_cell(tx, tz):
				continue
			if tile_map.get_any_placement_at(tx, tz).is_empty():
				var cw := tile_map.cell_center_world(tx, tz) - wp
				_add_catalog_piece(root, String(ls["id"]), cw, float(ls["rot"]), Vector3.ONE * float(ls["sc"]), String(ls["var"]))
		# Mossy shallow lake rocks peeking above calm water east of boathouse
		for rk_off in [Vector3(16.8, -0.28, 7.6), Vector3(19.4, -0.34, 6.4)]:
			var r_cell := IsleTileMapScript.world_to_cell(wp.x + rk_off.x, wp.z + rk_off.z)
			if tile_map.in_bounds(r_cell.x, r_cell.y) and tile_map.get_ground(r_cell.x, r_cell.y) == IsleTileMapScript.Ground.SEA:
				_add_catalog_piece(root, "env_mossy_boulders", rk_off, 28.0, Vector3(1.32, 0.96, 1.26))

	# 5. Scenic Lakeside Cedar Fishing Jetty (from landmarks["lake_jetty_tile"])
	var lj_v: Variant = tile_map.landmarks.get("lake_jetty_tile", null)
	if lj_v is Array and (lj_v as Array).size() >= 2:
		var jx := int((lj_v as Array)[0])
		var jz := int((lj_v as Array)[1])
		var jwp := tile_map.cell_center_world(jx, jz)
		var jetty := Node3D.new()
		jetty.name = "LakesideFishingJetty"
		jetty.position = Vector3(jwp.x, jwp.y, jwp.z)
		_landmarks_root.add_child(jetty)
		for jp in range(11):
			var jplank := _make_palette_box(Vector3(2.10, 0.08, 0.44), "wood_cedar" if jp % 2 == 0 else "wood_oak")
			jplank.position = Vector3(0.0, 0.05, -0.4 + float(jp) * 0.52)
			jetty.add_child(jplank)
		for jsx in [-0.98, 0.98]:
			for jsz in [0.4, 2.6, 4.6]:
				var jpile := _make_palette_box(Vector3(0.24, 1.02, 0.24), "wood_dark")
				jpile.position = Vector3(jsx, -0.08, jsz)
				jetty.add_child(jpile)
		if catalog != null:
			_add_catalog_piece(jetty, "prop_low_lantern_wood", Vector3(-0.82, 0.10, 4.55), 14.0, Vector3.ONE * 1.05, "stone_garden")
			if catalog.has_block("prop_fish_creel"):
				_add_catalog_piece(jetty, "prop_fish_creel", Vector3(0.74, 0.10, 3.85), -18.0, Vector3.ONE * 1.02)
		_merge_static_landmark_meshes(jetty, "LakeJettyStatic")


func _build_seaplane_craft_node(node_name: String = "MaiSeaplane") -> Node3D:
	## Unified Twin-Pontoon Seaplane shared across Home Island dock & Mystery Island docks!
	var plane := Node3D.new()
	plane.name = node_name
	plane.set_meta("craft_kind", "seaplane")
	_seaplane_node = plane

	var fuse := _make_palette_box(Vector3(1.28, 1.08, 3.18), "roof_slate_blue")
	fuse.position = Vector3(0.0, 0.90, -0.10); plane.add_child(fuse)
	var belly := _make_palette_box(Vector3(1.32, 0.28, 3.22), "wall_cream")
	belly.position = Vector3(0.0, 0.72, -0.10); plane.add_child(belly)
	var nose := _make_palette_box(Vector3(0.98, 0.84, 0.76), "roof_terracotta")
	nose.position = Vector3(0.0, 0.86, 1.76); plane.add_child(nose)
	var cowl_ring := _make_palette_box(Vector3(0.82, 0.70, 0.18), "brass_gold")
	cowl_ring.position = Vector3(0.0, 0.86, 2.16); plane.add_child(cowl_ring)
	var cabin_glass := _make_box_mesh(Vector3(1.16, 0.46, 0.92), Color(0.78, 0.92, 0.98), true)
	cabin_glass.position = Vector3(0.0, 1.26, 0.98); plane.add_child(cabin_glass)
	for px_w in [-0.66, 0.66]:
		for pz_w in [-0.05, -0.78]:
			var port_w := _make_box_mesh(Vector3(0.06, 0.28, 0.34), Color(0.82, 0.94, 0.98), true)
			port_w.position = Vector3(px_w, 1.04, pz_w); plane.add_child(port_w)
	var wing := _make_palette_box(Vector3(5.10, 0.16, 1.24), "roof_terracotta")
	wing.position = Vector3(0.0, 1.58, 0.14); plane.add_child(wing)
	var wing_spar := _make_palette_box(Vector3(4.30, 0.06, 0.28), "wall_cream")
	wing_spar.position = Vector3(0.0, 1.64, 0.46); plane.add_child(wing_spar)
	var wing_tip_l := _make_palette_box(Vector3(0.42, 0.22, 1.28), "wall_cream")
	wing_tip_l.position = Vector3(-2.48, 1.58, 0.14); plane.add_child(wing_tip_l)
	var wing_tip_r := _make_palette_box(Vector3(0.42, 0.22, 1.28), "wall_cream")
	wing_tip_r.position = Vector3(2.48, 1.58, 0.14); plane.add_child(wing_tip_r)
	var nav_l := _make_box_mesh(Vector3(0.12, 0.12, 0.16), Color("#F06449"), true)
	nav_l.position = Vector3(-2.68, 1.60, 0.42); plane.add_child(nav_l)
	var nav_r := _make_box_mesh(Vector3(0.12, 0.12, 0.16), Color("#58C496"), true)
	nav_r.position = Vector3(2.68, 1.60, 0.42); plane.add_child(nav_r)
	var tail_v := _make_palette_box(Vector3(0.18, 1.04, 0.88), "roof_terracotta")
	tail_v.position = Vector3(0.0, 1.58, -1.56); plane.add_child(tail_v)
	var tail_fin_stripe := _make_palette_box(Vector3(0.20, 0.22, 0.84), "wall_cream")
	tail_fin_stripe.position = Vector3(0.0, 1.72, -1.56); plane.add_child(tail_fin_stripe)
	var tail_h := _make_palette_box(Vector3(1.96, 0.12, 0.60), "wall_cream")
	tail_h.position = Vector3(0.0, 1.24, -1.58); plane.add_child(tail_h)
	for sx in [-0.92, 0.92]:
		var flt := _make_palette_box(Vector3(0.42, 0.30, 3.24), "wall_cream")
		flt.position = Vector3(sx, 0.16, 0.18); plane.add_child(flt)
		var flt_stripe := _make_palette_box(Vector3(0.44, 0.08, 3.26), "roof_slate_blue")
		flt_stripe.position = Vector3(sx, 0.26, 0.18); plane.add_child(flt_stripe)
		var wing_strut := _make_palette_box(Vector3(0.08, 1.06, 0.10), "wood_oak")
		wing_strut.position = Vector3(sx * 1.38, 1.12, 0.18); wing_strut.rotation.z = 0.56 * signf(sx)
		plane.add_child(wing_strut)
		for sz_s in [-0.58, 0.68]:
			var strut := _make_palette_box(Vector3(0.10, 0.68, 0.10), "wood_dark")
			strut.position = Vector3(sx * 0.78, 0.54, sz_s); strut.rotation.z = -0.35 * signf(sx)
			plane.add_child(strut)
	_seaplane_propeller = Node3D.new()
	_seaplane_propeller.name = "SeaplanePropeller"
	_seaplane_propeller.position = Vector3(0.0, 0.86, 2.30)
	plane.add_child(_seaplane_propeller)
	var prop_hub := _make_palette_box(Vector3(0.24, 0.24, 0.20), "brass_gold")
	_seaplane_propeller.add_child(prop_hub)
	var blade_a := _make_palette_box(Vector3(1.36, 0.13, 0.06), "wood_oak")
	_seaplane_propeller.add_child(blade_a)
	var blade_b := _make_palette_box(Vector3(0.13, 1.36, 0.06), "wood_oak")
	_seaplane_propeller.add_child(blade_b)
	_merge_static_landmark_meshes(_seaplane_propeller, "SeaplanePropStatic")
	_merge_static_landmark_meshes(plane, "SeaplaneBodyStatic", [_seaplane_propeller])
	return plane


func _build_lake_ferry_craft_node(node_name: String = "LakeFerryBoat") -> Node3D:
	## Unified Grand Lakeside Launch / Ferry Boat shared across Home Lake dock & Mystery Island docks!
	## Features sculpted multi-tiered hull & keel, curved bow prow & stern transom, warm-cream & lake-navy
	## strakes, flared oak gunwales, bowsprit, brass cleats, rope fenders, covered wooden wheelhouse with
	## glowing mullioned lantern windows & helm wheel, striped-canopy aft deck, roof luggage rack + brass
	## railing, tall mast with fluttering pennant flag, navigation lanterns, lifebuoy ring & stern outboard!
	## Zero pure-black colors; 100% MaiValley palette ramps.
	var boat := Node3D.new()
	boat.name = node_name
	boat.set_meta("craft_kind", "lake_ferry")
	_lake_boat_node = boat

	# 1. Deep Keel & Multi-Tiered Sculpted Wooden Hull
	var keel_mid := _make_palette_box(Vector3(1.52, 0.24, 3.76), "fabric_navy")
	keel_mid.position = Vector3(0.0, 0.05, -0.04); boat.add_child(keel_mid)
	var keel_bow := _make_palette_box(Vector3(1.06, 0.22, 0.78), "fabric_navy")
	keel_bow.position = Vector3(0.0, 0.06, 2.06); boat.add_child(keel_bow)
	var keel_stern := _make_palette_box(Vector3(1.20, 0.22, 0.44), "fabric_navy")
	keel_stern.position = Vector3(0.0, 0.06, -2.02); boat.add_child(keel_stern)

	# Mid warm cedar planking + curved 3-tier tapered bow prow + rounded stern transom
	var hull_mid := _make_palette_box(Vector3(2.06, 0.34, 3.96), "wood_cedar")
	hull_mid.position = Vector3(0.0, 0.29, -0.02); boat.add_child(hull_mid)
	var bow_t1 := _make_palette_box(Vector3(1.64, 0.36, 0.56), "wood_cedar")
	bow_t1.position = Vector3(0.0, 0.31, 2.16); boat.add_child(bow_t1)
	var bow_t2 := _make_palette_box(Vector3(1.12, 0.38, 0.46), "wood_cedar")
	bow_t2.position = Vector3(0.0, 0.34, 2.54); boat.add_child(bow_t2)
	var bow_prow := _make_palette_box(Vector3(0.56, 0.42, 0.36), "wood_dark")
	bow_prow.position = Vector3(0.0, 0.38, 2.86); boat.add_child(bow_prow)
	var stern_t := _make_palette_box(Vector3(1.74, 0.34, 0.42), "wood_cedar")
	stern_t.position = Vector3(0.0, 0.30, -2.10); boat.add_child(stern_t)

	# Contrasting lake-navy belt & warm-cream shear strake wrapping flanks + bow
	var strake_navy := _make_palette_box(Vector3(2.14, 0.10, 4.00), "fabric_navy")
	strake_navy.position = Vector3(0.0, 0.36, -0.02); boat.add_child(strake_navy)
	var strake_navy_b := _make_palette_box(Vector3(1.68, 0.10, 0.54), "fabric_navy")
	strake_navy_b.position = Vector3(0.0, 0.38, 2.16); boat.add_child(strake_navy_b)
	var strake_cream := _make_palette_box(Vector3(2.16, 0.13, 4.02), "wall_cream")
	strake_cream.position = Vector3(0.0, 0.48, -0.02); boat.add_child(strake_cream)
	var strake_cream_b1 := _make_palette_box(Vector3(1.70, 0.13, 0.56), "wall_cream")
	strake_cream_b1.position = Vector3(0.0, 0.50, 2.16); boat.add_child(strake_cream_b1)
	var strake_cream_b2 := _make_palette_box(Vector3(1.18, 0.13, 0.46), "wall_cream")
	strake_cream_b2.position = Vector3(0.0, 0.53, 2.54); boat.add_child(strake_cream_b2)
	var strake_cream_s := _make_palette_box(Vector3(1.80, 0.13, 0.42), "wall_cream")
	strake_cream_s.position = Vector3(0.0, 0.49, -2.10); boat.add_child(strake_cream_s)

	# Flared dark-oak gunwales & sheer rub rails
	for sx in [-1.06, 1.06]:
		var gunwale := _make_palette_box(Vector3(0.16, 0.12, 4.06), "wood_dark")
		gunwale.position = Vector3(sx, 0.59, -0.02); boat.add_child(gunwale)
		var rub_rail := _make_palette_box(Vector3(0.08, 0.08, 3.92), "wood_oak")
		rub_rail.position = Vector3(sx * 1.06, 0.52, -0.02); boat.add_child(rub_rail)
		# Brass mooring cleats fore & aft
		for cz_cl in [-1.62, 1.72]:
			var cleat := _make_palette_box(Vector3(0.09, 0.08, 0.24), "brass_gold")
			cleat.position = Vector3(sx * 0.98, 0.67, cz_cl); boat.add_child(cleat)
		# Hanging woven rope fenders along port & starboard flanks
		for fz in [-1.18, 0.06, 1.24]:
			var fender := _make_palette_cyl(0.085, 0.095, 0.36, "wood_drift", 8)
			fender.position = Vector3(sx * 1.09, 0.36, fz); boat.add_child(fender)
			var f_band := _make_palette_cyl(0.098, 0.098, 0.07, "fabric_cream", 8)
			f_band.position = Vector3(sx * 1.09, 0.44, fz); boat.add_child(f_band)
	var stern_cap := _make_palette_box(Vector3(1.86, 0.12, 0.18), "wood_dark")
	stern_cap.position = Vector3(0.0, 0.59, -2.24); boat.add_child(stern_cap)
	var foredeck := _make_palette_box(Vector3(1.48, 0.10, 0.96), "wood_oak")
	foredeck.position = Vector3(0.0, 0.56, 2.24); boat.add_child(foredeck)

	# Port-side boarding step meeting the dock gangplank flush (x = -1.16, z = -0.05)
	var board_step := _make_palette_box(Vector3(0.32, 0.09, 1.04), "wood_oak")
	board_step.position = Vector3(-1.14, 0.50, -0.05); boat.add_child(board_step)
	var board_trim := _make_palette_box(Vector3(0.06, 0.08, 1.06), "brass_gold")
	board_trim.position = Vector3(-1.29, 0.51, -0.05); boat.add_child(board_trim)

	# Bowsprit spar with brass collar & finial tip
	var bowsprit := _make_palette_cyl(0.048, 0.072, 1.15, "wood_oak", 8)
	bowsprit.position = Vector3(0.0, 0.72, 3.22)
	bowsprit.rotation.x = 1.32
	boat.add_child(bowsprit)
	var sprit_tip := _make_palette_cyl(0.064, 0.064, 0.14, "brass_gold", 8)
	sprit_tip.position = Vector3(0.0, 0.85, 3.74)
	sprit_tip.rotation.x = 1.32
	boat.add_child(sprit_tip)

	# 2. Planked Oak Inner Deck & Cozy Cushioned Passenger Benches
	var inner_deck := _make_palette_box(Vector3(1.80, 0.09, 3.68), "wood_oak")
	inner_deck.position = Vector3(0.0, 0.30, -0.08); boat.add_child(inner_deck)
	var fore_bench := _make_palette_box(Vector3(1.36, 0.12, 0.38), "wood_oak")
	fore_bench.position = Vector3(0.0, 0.46, 1.88); boat.add_child(fore_bench)
	var fore_cush := _make_palette_box(Vector3(1.24, 0.08, 0.32), "fabric_coral")
	fore_cush.position = Vector3(0.0, 0.54, 1.88); boat.add_child(fore_cush)
	# Aft horseshoe lounge seating with lake-teal cushions
	var stern_bench := _make_palette_box(Vector3(1.58, 0.12, 0.42), "wood_oak")
	stern_bench.position = Vector3(0.0, 0.46, -1.78); boat.add_child(stern_bench)
	var stern_cush := _make_palette_box(Vector3(1.46, 0.09, 0.36), "fabric_teal")
	stern_cush.position = Vector3(0.0, 0.55, -1.78); boat.add_child(stern_cush)
	for side_b in [-0.72, 0.72]:
		var side_bench := _make_palette_box(Vector3(0.36, 0.12, 1.24), "wood_oak")
		side_bench.position = Vector3(side_b, 0.46, -1.00); boat.add_child(side_bench)
		var side_cush := _make_palette_box(Vector3(0.30, 0.08, 1.12), "fabric_cream")
		side_cush.position = Vector3(side_b, 0.54, -1.00); boat.add_child(side_cush)

	# 3. Covered Wooden Wheelhouse Cabin (warm glowing mullioned lantern windows + captain's helm!)
	var cab := Node3D.new()
	cab.name = "WheelhouseCabin"
	boat.add_child(cab)
	var cab_base := _make_palette_box(Vector3(1.66, 0.54, 1.54), "wood_cedar")
	cab_base.position = Vector3(0.0, 0.80, 0.78); cab.add_child(cab_base)
	var cab_trim := _make_palette_box(Vector3(1.72, 0.08, 1.60), "wall_cream")
	cab_trim.position = Vector3(0.0, 1.07, 0.78); cab.add_child(cab_trim)
	# Glowing warm lantern-window glass core + timber mullions
	var win_front := _make_box_mesh(Vector3(1.42, 0.54, 0.08), Color("#FFF0B5"), true)
	win_front.position = Vector3(0.0, 1.38, 1.51); cab.add_child(win_front)
	for mx_f in [-0.74, -0.26, 0.26, 0.74]:
		var mul_f := _make_palette_box(Vector3(0.08, 0.64, 0.11), "wood_dark")
		mul_f.position = Vector3(mx_f, 1.39, 1.52); cab.add_child(mul_f)
	for sx_w in [-0.80, 0.80]:
		var win_side := _make_box_mesh(Vector3(0.08, 0.54, 1.32), Color("#FFF0B5"), true)
		win_side.position = Vector3(sx_w, 1.38, 0.78); cab.add_child(win_side)
		for mz_s in [0.06, 0.54, 1.02, 1.50]:
			var mul_s := _make_palette_box(Vector3(0.11, 0.64, 0.08), "wood_dark")
			mul_s.position = Vector3(sx_w, 1.39, mz_s); cab.add_child(mul_s)
		var win_rail := _make_palette_box(Vector3(0.10, 0.06, 1.44), "wall_cream")
		win_rail.position = Vector3(sx_w, 1.66, 0.78); cab.add_child(win_rail)
	# Captain's wooden helm wheel & brass binnacle visible inside front windshield
	var helm_col := _make_palette_cyl(0.06, 0.08, 0.44, "wood_dark", 8)
	helm_col.position = Vector3(0.0, 1.12, 1.24); cab.add_child(helm_col)
	var helm_hub := _make_palette_cyl(0.07, 0.07, 0.09, "brass_gold", 8)
	helm_hub.position = Vector3(0.0, 1.34, 1.18); helm_hub.rotation.x = PI * 0.5; cab.add_child(helm_hub)
	var helm_spoke_a := _make_palette_box(Vector3(0.46, 0.05, 0.05), "wood_oak")
	helm_spoke_a.position = Vector3(0.0, 1.34, 1.18); cab.add_child(helm_spoke_a)
	var helm_spoke_b := _make_palette_box(Vector3(0.05, 0.46, 0.05), "wood_oak")
	helm_spoke_b.position = Vector3(0.0, 1.34, 1.18); cab.add_child(helm_spoke_b)
	var cabin_lt := OmniLight3D.new()
	cabin_lt.position = Vector3(0.0, 1.42, 0.80)
	cabin_lt.light_color = Color("#FFCC78"); cabin_lt.light_energy = 0.36; cabin_lt.omni_range = 3.2; cabin_lt.omni_attenuation = 1.85
	cab.add_child(cabin_lt)

	# Stepped wheelhouse roof + brass luggage rack & cozy traveler trunk!
	var cab_eave := _make_palette_box(Vector3(1.94, 0.10, 1.82), "wall_cream")
	cab_eave.position = Vector3(0.0, 1.74, 0.78); cab.add_child(cab_eave)
	var cab_roof := _make_palette_box(Vector3(1.82, 0.14, 1.70), "roof_moss_green")
	cab_roof.position = Vector3(0.0, 1.84, 0.78); cab.add_child(cab_roof)
	var roof_crown := _make_palette_box(Vector3(1.38, 0.08, 1.38), "wood_oak")
	roof_crown.position = Vector3(0.0, 1.93, 0.78); cab.add_child(roof_crown)
	# Brass roof safety railing + luggage rack
	for rx_r in [-0.76, 0.76]:
		var r_rail := _make_palette_box(Vector3(0.04, 0.04, 1.38), "brass_gold")
		r_rail.position = Vector3(rx_r, 2.16, 0.78); cab.add_child(r_rail)
		for rz_r in [0.14, 0.78, 1.42]:
			var r_post := _make_palette_cyl(0.025, 0.025, 0.24, "brass_gold", 6)
			r_post.position = Vector3(rx_r, 2.04, rz_r); cab.add_child(r_post)
	for rz_end in [0.14, 1.42]:
		var r_end := _make_palette_box(Vector3(1.56, 0.04, 0.04), "brass_gold")
		r_end.position = Vector3(0.0, 2.16, rz_end); cab.add_child(r_end)
	# Traveler leather trunk & rolled canvas pack strapped neatly on wheelhouse roof
	var roof_trunk := _make_palette_box(Vector3(0.68, 0.30, 0.44), "wood_dark")
	roof_trunk.position = Vector3(-0.26, 2.10, 0.56); roof_trunk.rotation.y = 0.08; cab.add_child(roof_trunk)
	var trunk_strap := _make_palette_box(Vector3(0.70, 0.07, 0.46), "brass_gold")
	trunk_strap.position = Vector3(-0.26, 2.16, 0.56); trunk_strap.rotation.y = 0.08; cab.add_child(trunk_strap)
	var canvas_roll := _make_palette_cyl(0.11, 0.11, 0.62, "fabric_cream", 8)
	canvas_roll.position = Vector3(0.36, 2.06, 0.62); canvas_roll.rotation.z = PI * 0.5; cab.add_child(canvas_roll)

	# 4. Striped-Canopy Aft Passenger Deck (moss-green & cream awning + slim oak stanchions)
	for px_a in [-0.88, 0.88]:
		for pz_a in [-1.68, -0.78]:
			var post_a := _make_palette_cyl(0.045, 0.052, 1.38, "wood_dark", 6)
			post_a.position = Vector3(px_a, 1.24, pz_a); boat.add_child(post_a)
	var canopy_base := _make_palette_box(Vector3(1.94, 0.11, 1.88), "roof_moss_green")
	canopy_base.position = Vector3(0.0, 1.94, -0.88); boat.add_child(canopy_base)
	for st_i in range(3):
		var stripe_z := -1.48 + float(st_i) * 0.58
		var stripe := _make_palette_box(Vector3(1.96, 0.06, 0.26), "fabric_cream")
		stripe.position = Vector3(0.0, 1.99, stripe_z); boat.add_child(stripe)
	for vx in [-0.96, 0.96]:
		var valance := _make_palette_box(Vector3(0.06, 0.14, 1.90), "fabric_cream")
		valance.position = Vector3(vx, 1.84, -0.88); boat.add_child(valance)
	var aft_valance := _make_palette_box(Vector3(1.94, 0.14, 0.06), "fabric_cream")
	aft_valance.position = Vector3(0.0, 1.84, -1.80); boat.add_child(aft_valance)

	# 5. Tall Timber Mast, Yardarm & Gently Fluttering Pennant Flag!
	var mast := _make_palette_cyl(0.036, 0.058, 1.48, "wood_oak", 8)
	mast.position = Vector3(0.0, 2.66, 1.18); boat.add_child(mast)
	var mast_finial := _make_palette_cyl(0.068, 0.050, 0.12, "brass_gold", 8)
	mast_finial.position = Vector3(0.0, 3.44, 1.18); boat.add_child(mast_finial)
	var yard := _make_palette_cyl(0.028, 0.028, 1.18, "wood_oak", 6)
	yard.position = Vector3(0.0, 2.94, 1.18); yard.rotation.z = PI * 0.5; boat.add_child(yard)
	var flag_piv := Node3D.new()
	flag_piv.name = "LakeBoatFlagPivot"
	flag_piv.position = Vector3(0.0, 3.24, 1.18)
	flag_piv.rotation.y = 0.16
	boat.add_child(flag_piv)
	_lake_boat_flag_pivot = flag_piv
	for fi in range(3):
		var f_h := lerpf(0.28, 0.13, float(fi) / 2.0)
		var f_seg := _make_palette_box(Vector3(0.05, f_h, 0.28), "fabric_coral" if (fi % 2 == 0) else "fabric_cream")
		f_seg.position = Vector3(0.0, -float(fi) * 0.02, -0.18 - float(fi) * 0.26)
		flag_piv.add_child(f_seg)

	# 6. Bow, Side & Stern Navigation Lanterns + Mounted Lifebuoy Ring + Stern Rudder/Outboard!
	var bow_post := _make_palette_cyl(0.035, 0.045, 0.48, "wood_dark", 6)
	bow_post.position = Vector3(0.0, 0.78, 2.74); boat.add_child(bow_post)
	var bow_cap := _make_palette_box(Vector3(0.24, 0.07, 0.24), "brass_gold")
	bow_cap.position = Vector3(0.0, 1.16, 2.74); boat.add_child(bow_cap)
	var bow_lamp := _make_box_mesh(Vector3(0.20, 0.24, 0.20), Color("#FFE49C"), true)
	bow_lamp.position = Vector3(0.0, 1.02, 2.74); boat.add_child(bow_lamp)
	var bow_lt := OmniLight3D.new()
	bow_lt.position = Vector3(0.0, 1.15, 2.80)
	bow_lt.light_color = Color("#FFBE68"); bow_lt.light_energy = 0.48; bow_lt.omni_range = 4.4; bow_lt.omni_attenuation = 1.72
	boat.add_child(bow_lt)
	# Port (coral-red) & Starboard (mint-green) eave navigation lamps
	var nav_port := _make_box_mesh(Vector3(0.11, 0.12, 0.14), Color("#F06449"), true)
	nav_port.position = Vector3(-0.98, 1.76, 1.54); boat.add_child(nav_port)
	var nav_stbd := _make_box_mesh(Vector3(0.11, 0.12, 0.14), Color("#58C496"), true)
	nav_stbd.position = Vector3(0.98, 1.76, 1.54); boat.add_child(nav_stbd)
	# Stern anchor lantern pole
	var stern_pole := _make_palette_cyl(0.03, 0.035, 0.88, "brass_gold", 6)
	stern_pole.position = Vector3(0.76, 1.02, -2.14); boat.add_child(stern_pole)
	var stern_lamp := _make_box_mesh(Vector3(0.16, 0.18, 0.16), Color("#FFE49C"), true)
	stern_lamp.position = Vector3(0.76, 1.50, -2.14); boat.add_child(stern_lamp)

	# Mounted cream-and-coral Lifebuoy Ring on starboard cabin flank
	var buoy_root := Node3D.new()
	buoy_root.name = "LifebuoyRing"
	buoy_root.position = Vector3(0.90, 0.86, 0.62)
	boat.add_child(buoy_root)
	for ri in range(4):
		var is_h := (ri % 2 == 0)
		var seg := _make_palette_box(Vector3(0.10, 0.13 if is_h else 0.42, 0.42 if is_h else 0.13), "fabric_coral" if is_h else "fabric_cream")
		var oy := 0.20 if ri == 0 else (-0.20 if ri == 2 else 0.0)
		var oz := 0.20 if ri == 1 else (-0.20 if ri == 3 else 0.0)
		seg.position = Vector3(0.0, oy, oz)
		buoy_root.add_child(seg)

	# Stern rudder blade & compact vintage lakeside outboard launch drive
	var rudder := _make_palette_box(Vector3(0.10, 0.62, 0.34), "wood_dark")
	rudder.position = Vector3(0.0, 0.14, -2.38); boat.add_child(rudder)
	var outboard_shaft := _make_palette_box(Vector3(0.18, 0.48, 0.22), "iron_dark")
	outboard_shaft.position = Vector3(0.0, 0.44, -2.36); boat.add_child(outboard_shaft)
	var outboard_cowl := _make_palette_box(Vector3(0.46, 0.34, 0.42), "roof_slate_blue")
	outboard_cowl.position = Vector3(0.0, 0.74, -2.36); boat.add_child(outboard_cowl)
	var outboard_band := _make_palette_box(Vector3(0.48, 0.08, 0.44), "wall_cream")
	outboard_band.position = Vector3(0.0, 0.78, -2.36); boat.add_child(outboard_band)
	var tiller := _make_palette_cyl(0.028, 0.032, 0.56, "brass_gold", 6)
	tiller.position = Vector3(0.0, 0.76, -2.02); tiller.rotation.x = 1.48; boat.add_child(tiller)
	if _lake_boat_flag_pivot != null:
		_merge_static_landmark_meshes(_lake_boat_flag_pivot, "FerryFlagStatic")
	_merge_static_landmark_meshes(boat, "LakeFerryStatic", [_lake_boat_flag_pivot] if _lake_boat_flag_pivot != null else [])
	return boat


func _ensure_unique_npc_record(reg: ValleyCharacterRegistry, npc_id: String, display_name: String) -> Dictionary:
	## Synthesizes a 100% distinct original MaiValley OC via ValleyCharacterMaker so NO NPC
	## EVER clones the player's "clover" sprite! Registered in-memory (persist_to_user=false).
	if reg == null:
		return {}
	var cid := "isle_npc_%s" % npc_id
	var existing: Dictionary = reg.get_character_record(cid, false)
	if not existing.is_empty():
		return existing
	# Curated distinct look recipes for each original MaiValley island character!
	var recipe: Dictionary = CharacterMakerScript.new_recipe()
	match npc_id:
		"steward_mai": # 麦叔：温暖栗棕短发 + 圆框眼镜 + 学院毛衣 + 垂耳萌感
			recipe["hair"] = 0; recipe["bangs"] = 4; recipe["hair_color"] = 2; recipe["eyes"] = 2
			recipe["outfit"] = 2; recipe["fabric"] = 7; recipe["trim"] = 3; recipe["glasses"] = 1
			recipe["mouth"] = 1; recipe["skin"] = 3
		"twin_lizi": # 栗子：暖杏糖内扣短发 + 雏菊发夹 + 格纹围巾
			recipe["hair"] = 1; recipe["bangs"] = 1; recipe["hair_color"] = 3; recipe["eyes"] = 2
			recipe["outfit"] = 1; recipe["fabric"] = 3; recipe["trim"] = 4; recipe["clip"] = 1; recipe["clip_color"] = 3
			recipe["mouth"] = 1; recipe["skin"] = 2
		"twin_songguo": # 松果：雪松精灵短发 + 嫩芽发夹 + 海盐格纹围巾
			recipe["hair"] = 6; recipe["bangs"] = 7; recipe["hair_color"] = 1; recipe["eyes"] = 6
			recipe["outfit"] = 1; recipe["fabric"] = 6; recipe["trim"] = 7; recipe["clip"] = 3; recipe["clip_color"] = 7
			recipe["mouth"] = 4; recipe["skin"] = 2
		"starter_uchi": # 初始大姐头岛民：莓果双丸子蓬松卷发 + 猫耳 + 鲸尾暖裙（绝不再撞脸四叶！）
			recipe["hair"] = 2; recipe["bangs"] = 8; recipe["hair_color"] = 4; recipe["eyes"] = 5
			recipe["ears"] = 1; recipe["ear_color"] = 4; recipe["outfit"] = 3; recipe["fabric"] = 4; recipe["trim"] = 8
			recipe["mouth"] = 4; recipe["face"] = 2; recipe["skin"] = 1
		"starter_jock": # 初始元气岛民：薄荷层次狼尾 + 星星发夹 + 户外旅行外套
			recipe["hair"] = 9; recipe["bangs"] = 0; recipe["hair_color"] = 7; recipe["eyes"] = 3
			recipe["outfit"] = 0; recipe["fabric"] = 6; recipe["trim"] = 3; recipe["clip"] = 4; recipe["clip_color"] = 3
			recipe["mouth"] = 1; recipe["face"] = 1; recipe["skin"] = 4
		"secretary_kui": # 小葵：暖蜜金高马尾 + 向日葵发夹 + 鹅黄学院开衫
			recipe["hair"] = 3; recipe["bangs"] = 1; recipe["hair_color"] = 3; recipe["eyes"] = 1
			recipe["outfit"] = 2; recipe["fabric"] = 3; recipe["trim"] = 6; recipe["clip"] = 1; recipe["clip_color"] = 3
			recipe["mouth"] = 1; recipe["skin"] = 1
		"pilot_haiyan": # 海燕：海蓝清爽短发 + 飞行员圆镜 + 蔚蓝机长外套
			recipe["hair"] = 0; recipe["bangs"] = 5; recipe["hair_color"] = 6; recipe["eyes"] = 3
			recipe["outfit"] = 0; recipe["fabric"] = 1; recipe["trim"] = 4; recipe["glasses"] = 1
			recipe["mouth"] = 4; recipe["skin"] = 3
		"vil_maisui": # 麦穗：浅麦双麻花辫 + 蝴蝶结 + 奶油格纹裙
			recipe["hair"] = 4; recipe["bangs"] = 2; recipe["hair_color"] = 2; recipe["eyes"] = 0
			recipe["outfit"] = 3; recipe["fabric"] = 2; recipe["trim"] = 3; recipe["mouth"] = 1; recipe["skin"] = 1
		"vil_migan": # 蜜柑：柑橘微卷波波头 + 橙色花夹 + 珊瑚裙
			recipe["hair"] = 1; recipe["bangs"] = 6; recipe["hair_color"] = 3; recipe["eyes"] = 4
			recipe["outfit"] = 3; recipe["fabric"] = 4; recipe["trim"] = 3; recipe["clip"] = 1; recipe["clip_color"] = 4
			recipe["mouth"] = 4; recipe["skin"] = 2
		"vil_taiwan": # 苔丸：抹茶蓬松卷发 + 嫩芽发夹 + 苔绿毛衣
			recipe["hair"] = 6; recipe["bangs"] = 3; recipe["hair_color"] = 7; recipe["eyes"] = 2
			recipe["outfit"] = 1; recipe["fabric"] = 6; recipe["trim"] = 2; recipe["clip"] = 3; recipe["clip_color"] = 6
			recipe["mouth"] = 1; recipe["skin"] = 2
		"vil_zisu": # 紫苏：烟紫优雅长卷发 + 薰衣草洋裙
			recipe["hair"] = 8; recipe["bangs"] = 4; recipe["hair_color"] = 5; recipe["eyes"] = 5
			recipe["outfit"] = 3; recipe["fabric"] = 5; recipe["trim"] = 2; recipe["mouth"] = 2; recipe["skin"] = 1
		"vil_yansong": # 岩松：铁灰沉稳短发 + 粗织户外外套
			recipe["hair"] = 0; recipe["bangs"] = 0; recipe["hair_color"] = 8; recipe["eyes"] = 6
			recipe["outfit"] = 0; recipe["fabric"] = 7; recipe["trim"] = 1; recipe["mouth"] = 3; recipe["skin"] = 4
		"vil_hupo": # 琥珀：暖棕层次短发 + 圆框金镜 + 礼服马甲
			recipe["hair"] = 9; recipe["bangs"] = 5; recipe["hair_color"] = 1; recipe["eyes"] = 5
			recipe["outfit"] = 2; recipe["fabric"] = 4; recipe["trim"] = 3; recipe["glasses"] = 1
			recipe["mouth"] = 4; recipe["skin"] = 2
		"vil_baihua": # 白桦：霜白齐肩直发 + 青绿园艺围裙衫
			recipe["hair"] = 7; recipe["bangs"] = 2; recipe["hair_color"] = 0; recipe["eyes"] = 1
			recipe["outfit"] = 1; recipe["fabric"] = 6; recipe["trim"] = 8; recipe["mouth"] = 1; recipe["skin"] = 1
		"vil_shayu": # 砂羽：暖陶棕长发 + 砂金旅行斗篷
			recipe["hair"] = 5; recipe["bangs"] = 7; recipe["hair_color"] = 2; recipe["eyes"] = 3
			recipe["outfit"] = 0; recipe["fabric"] = 3; recipe["trim"] = 7; recipe["mouth"] = 4; recipe["skin"] = 3
		"tailor_fangsha": # 纺纱（云锦衣坊前台裁缝）：莓果挑染暖金高马尾 + 樱结夹 + 茜红白领裁缝套装
			recipe["skin"] = 2; recipe["face"] = 2; recipe["eye_shape"] = 0; recipe["eyes"] = 3; recipe["left_eye"] = 0
			recipe["eye_gap"] = 0; recipe["eye_level"] = 0; recipe["brows"] = 2; recipe["mouth"] = 1
			recipe["hair"] = 5; recipe["bangs"] = 9; recipe["locks"] = 4; recipe["hair_color"] = 4; recipe["tips"] = 3; recipe["dye"] = 2
			recipe["ears"] = 0; recipe["ear_color"] = 0
			recipe["outfit"] = 2; recipe["fabric"] = 4; recipe["trim"] = 8; recipe["boots"] = 2
			recipe["bottom"] = 1; recipe["bottom_color"] = 2; recipe["hat"] = 0; recipe["hat_color"] = 0
			recipe["glasses"] = 0; recipe["clip"] = 2; recipe["clip_color"] = 3
		"tailor_zhijin": # 织锦（云锦衣坊刺绣姐姐）：栗棕公主切中分 + 圆框匠人镜 + 月白织带 + 薄荷衣配杏糖披肩
			recipe["skin"] = 1; recipe["face"] = 0; recipe["eye_shape"] = 2; recipe["eyes"] = 7; recipe["left_eye"] = 0
			recipe["eye_gap"] = 0; recipe["eye_level"] = 0; recipe["brows"] = 3; recipe["mouth"] = 2
			recipe["hair"] = 11; recipe["bangs"] = 4; recipe["locks"] = 0; recipe["hair_color"] = 2; recipe["tips"] = 8; recipe["dye"] = 0
			recipe["ears"] = 0; recipe["ear_color"] = 0
			recipe["outfit"] = 1; recipe["fabric"] = 3; recipe["trim"] = 7; recipe["boots"] = 1
			recipe["bottom"] = 1; recipe["bottom_color"] = 1; recipe["hat"] = 2; recipe["hat_color"] = 8
			recipe["glasses"] = 1; recipe["clip"] = 0; recipe["clip_color"] = 0
		"visitor_chanming": # 蝉鸣（酷红/墨绿捕虫达人）：酷红挑染墨绿冲天狼尾 + 琥珀猫瞳 + 墨绿猎装斜挎包配酷红内衬
			recipe["skin"] = 3; recipe["face"] = 1; recipe["eye_shape"] = 4; recipe["eyes"] = 3; recipe["left_eye"] = 0
			recipe["eye_gap"] = 0; recipe["eye_level"] = 0; recipe["brows"] = 2; recipe["mouth"] = 4
			recipe["hair"] = 9; recipe["bangs"] = 6; recipe["locks"] = 11; recipe["hair_color"] = 4; recipe["tips"] = 7; recipe["dye"] = 2
			recipe["ears"] = 0; recipe["ear_color"] = 0
			recipe["outfit"] = 0; recipe["fabric"] = 7; recipe["trim"] = 4; recipe["boots"] = 1
			recipe["bottom"] = 2; recipe["bottom_color"] = 1; recipe["hat"] = 0; recipe["hat_color"] = 0
			recipe["glasses"] = 0; recipe["clip"] = 3; recipe["clip_color"] = 4
		"visitor_langhua": # 浪花（浅蓝钓手马甲客）：海盐蓝海浪卷短双尾 + 阳光雀斑 + 浅蓝钓手斜挎马甲配亮橙扣与黄胶靴
			recipe["skin"] = 4; recipe["face"] = 1; recipe["eye_shape"] = 1; recipe["eyes"] = 6; recipe["left_eye"] = 0
			recipe["eye_gap"] = 0; recipe["eye_level"] = 0; recipe["brows"] = 0; recipe["mouth"] = 1
			recipe["hair"] = 5; recipe["bangs"] = 10; recipe["locks"] = 7; recipe["hair_color"] = 6; recipe["tips"] = 8; recipe["dye"] = 0
			recipe["ears"] = 0; recipe["ear_color"] = 0
			recipe["outfit"] = 0; recipe["fabric"] = 6; recipe["trim"] = 3; recipe["boots"] = 3
			recipe["bottom"] = 2; recipe["bottom_color"] = 6; recipe["hat"] = 0; recipe["hat_color"] = 0
			recipe["glasses"] = 0; recipe["clip"] = 4; recipe["clip_color"] = 3
		"visitor_rongsha": # 绒砂（暖驼色流苏地毯商）：栗棕螺旋卷 + 暖驼垂耳头巾感 + 暖驼流苏披肩配陶棕长衫与亚麻阔裤
			recipe["skin"] = 6; recipe["face"] = 0; recipe["eye_shape"] = 3; recipe["eyes"] = 7; recipe["left_eye"] = 0
			recipe["eye_gap"] = 2; recipe["eye_level"] = 0; recipe["brows"] = 1; recipe["mouth"] = 1
			recipe["hair"] = 10; recipe["bangs"] = 4; recipe["locks"] = 0; recipe["hair_color"] = 2; recipe["tips"] = 3; recipe["dye"] = 0
			recipe["ears"] = 2; recipe["ear_color"] = 3
			recipe["outfit"] = 1; recipe["fabric"] = 3; recipe["trim"] = 2; recipe["boots"] = 2
			recipe["bottom"] = 3; recipe["bottom_color"] = 8; recipe["hat"] = 0; recipe["hat_color"] = 0
			recipe["glasses"] = 0; recipe["clip"] = 0; recipe["clip_color"] = 0
		"visitor_xingyu": # 星语（深蓝星月披肩学者）：夜海蓝半染藤紫水母发 + 金紫异色星瞳 + 金星发夹 + 深蓝星辉流苏裙袍
			recipe["skin"] = 1; recipe["face"] = 2; recipe["eye_shape"] = 1; recipe["eyes"] = 3; recipe["left_eye"] = 5
			recipe["eye_gap"] = 0; recipe["eye_level"] = 0; recipe["brows"] = 0; recipe["mouth"] = 1
			recipe["hair"] = 8; recipe["bangs"] = 7; recipe["locks"] = 0; recipe["hair_color"] = 6; recipe["tips"] = 5; recipe["dye"] = 1
			recipe["ears"] = 0; recipe["ear_color"] = 0
			recipe["outfit"] = 3; recipe["fabric"] = 6; recipe["trim"] = 8; recipe["boots"] = 1
			recipe["bottom"] = 0; recipe["bottom_color"] = 0; recipe["hat"] = 0; recipe["hat_color"] = 0
			recipe["glasses"] = 0; recipe["clip"] = 4; recipe["clip_color"] = 3
		"visitor_ouming": # 鸥鸣（水手蓝白条纹船长）：月白挑染海蓝短发 + 海蓝水手帽 + 迷糊八字眉 + 白衣蓝领水手套装
			recipe["skin"] = 3; recipe["face"] = 2; recipe["eye_shape"] = 2; recipe["eyes"] = 6; recipe["left_eye"] = 0
			recipe["eye_gap"] = 0; recipe["eye_level"] = 0; recipe["brows"] = 3; recipe["mouth"] = 3
			recipe["hair"] = 0; recipe["bangs"] = 5; recipe["locks"] = 0; recipe["hair_color"] = 8; recipe["tips"] = 6; recipe["dye"] = 2
			recipe["ears"] = 0; recipe["ear_color"] = 0
			recipe["outfit"] = 2; recipe["fabric"] = 8; recipe["trim"] = 6; recipe["boots"] = 1
			recipe["bottom"] = 3; recipe["bottom_color"] = 6; recipe["hat"] = 1; recipe["hat_color"] = 6
			recipe["glasses"] = 0; recipe["clip"] = 0; recipe["clip_color"] = 0
		"musician_xian": # 弦音（周六广场木吉他民谣乐手）：暖燕麦琥珀尾蓬松卷发 + 一绺长刘海 + 侧马尾 + 鼠尾草绿围巾配奶油粗针毛衣
			recipe["skin"] = 2; recipe["face"] = 0; recipe["eye_shape"] = 2; recipe["eyes"] = 3; recipe["left_eye"] = 0
			recipe["eye_gap"] = 0; recipe["eye_level"] = 2; recipe["brows"] = 1; recipe["mouth"] = 1
			recipe["hair"] = 2; recipe["bangs"] = 11; recipe["locks"] = 9; recipe["hair_color"] = 8; recipe["tips"] = 3; recipe["dye"] = 0
			recipe["ears"] = 0; recipe["ear_color"] = 0
			recipe["outfit"] = 1; recipe["fabric"] = 7; recipe["trim"] = 8; recipe["boots"] = 2
			recipe["bottom"] = 3; recipe["bottom_color"] = 2; recipe["hat"] = 0; recipe["hat_color"] = 0
			recipe["glasses"] = 0; recipe["clip"] = 0; recipe["clip_color"] = 0
		"barista_beidou": # 焙豆（潮音咖啡角主理人）：烘焙栗棕贝雷帽 + 复古圆镜 + 深松绿长围裙白衬衫 + 温润垂眼微笑
			recipe["skin"] = 3; recipe["face"] = 0; recipe["eye_shape"] = 2; recipe["eyes"] = 2; recipe["left_eye"] = 0
			recipe["eye_gap"] = 0; recipe["eye_level"] = 0; recipe["brows"] = 1; recipe["mouth"] = 2
			recipe["hair"] = 7; recipe["bangs"] = 4; recipe["locks"] = 0; recipe["hair_color"] = 1; recipe["tips"] = 2; recipe["dye"] = 2
			recipe["ears"] = 0; recipe["ear_color"] = 0
			recipe["outfit"] = 2; recipe["fabric"] = 7; recipe["trim"] = 2; recipe["boots"] = 2
			recipe["bottom"] = 1; recipe["bottom_color"] = 7; recipe["hat"] = 1; recipe["hat_color"] = 2
			recipe["glasses"] = 1; recipe["clip"] = 0; recipe["clip_color"] = 0
		"host_yanhuo": # 阿灿（仲夏花火匠人）：靛蓝祭典羽织 + 珊瑚发饰 + 栗棕蓬松短发 + 灿烂笑容
			recipe["skin"] = 2; recipe["face"] = 0; recipe["eye_shape"] = 1; recipe["eyes"] = 4; recipe["left_eye"] = 0
			recipe["eye_gap"] = 0; recipe["eye_level"] = 0; recipe["brows"] = 2; recipe["mouth"] = 4
			recipe["hair"] = 9; recipe["bangs"] = 5; recipe["locks"] = 0; recipe["hair_color"] = 2; recipe["tips"] = 4; recipe["dye"] = 0
			recipe["ears"] = 0; recipe["ear_color"] = 0
			recipe["outfit"] = 0; recipe["fabric"] = 6; recipe["trim"] = 4; recipe["boots"] = 1
			recipe["bottom"] = 2; recipe["bottom_color"] = 6; recipe["hat"] = 2; recipe["hat_color"] = 4
			recipe["glasses"] = 0; recipe["clip"] = 1; recipe["clip_color"] = 4
		"host_nanguajue": # 南瓜爵（秋夜巡游主理人）：皇家紫斗篷马甲 + 金瞳猫眼 + 橙栗波波短发 + 调皮微笑
			recipe["skin"] = 1; recipe["face"] = 0; recipe["eye_shape"] = 4; recipe["eyes"] = 3; recipe["left_eye"] = 0
			recipe["eye_gap"] = 0; recipe["eye_level"] = 0; recipe["brows"] = 3; recipe["mouth"] = 4
			recipe["hair"] = 3; recipe["bangs"] = 6; recipe["locks"] = 0; recipe["hair_color"] = 3; recipe["tips"] = 5; recipe["dye"] = 2
			recipe["ears"] = 0; recipe["ear_color"] = 0
			recipe["outfit"] = 2; recipe["fabric"] = 5; recipe["trim"] = 3; recipe["boots"] = 2
			recipe["bottom"] = 3; recipe["bottom_color"] = 5; recipe["hat"] = 1; recipe["hat_color"] = 3
			recipe["glasses"] = 0; recipe["clip"] = 0; recipe["clip_color"] = 0
		"chef_maixiang": # 麦香（丰收宴主厨）：奶油双排扣主厨服 + 番红花领巾 + 蜂蜜色短发 + 红润笑颊
			recipe["skin"] = 2; recipe["face"] = 2; recipe["eye_shape"] = 2; recipe["eyes"] = 2; recipe["left_eye"] = 0
			recipe["eye_gap"] = 0; recipe["eye_level"] = 0; recipe["brows"] = 1; recipe["mouth"] = 1
			recipe["hair"] = 1; recipe["bangs"] = 2; recipe["locks"] = 0; recipe["hair_color"] = 3; recipe["tips"] = 8; recipe["dye"] = 0
			recipe["ears"] = 0; recipe["ear_color"] = 0
			recipe["outfit"] = 2; recipe["fabric"] = 8; recipe["trim"] = 3; recipe["boots"] = 1
			recipe["bottom"] = 1; recipe["bottom_color"] = 2; recipe["hat"] = 1; recipe["hat_color"] = 8
			recipe["glasses"] = 0; recipe["clip"] = 0; recipe["clip_color"] = 0
		"host_xueling": # 雪铃（冬夜星铃信使）：霜白莓尖双辫 + 小鹿耳 + 绯红镶毛冬装大衣
			recipe["skin"] = 0; recipe["face"] = 2; recipe["eye_shape"] = 1; recipe["eyes"] = 6; recipe["left_eye"] = 0
			recipe["eye_gap"] = 0; recipe["eye_level"] = 0; recipe["brows"] = 1; recipe["mouth"] = 1
			recipe["hair"] = 4; recipe["bangs"] = 2; recipe["locks"] = 0; recipe["hair_color"] = 0; recipe["tips"] = 4; recipe["dye"] = 2
			recipe["ears"] = 2; recipe["ear_color"] = 2
			recipe["outfit"] = 3; recipe["fabric"] = 4; recipe["trim"] = 8; recipe["boots"] = 2
			recipe["bottom"] = 3; recipe["bottom_color"] = 4; recipe["hat"] = 0; recipe["hat_color"] = 0
			recipe["glasses"] = 0; recipe["clip"] = 2; recipe["clip_color"] = 3
		"host_fuyuan": # 福圆（新春灯会主理人）：乌黑双团子发髻 + 金饰发夹 + 朱红鎏金拜年新衣 + 喜庆笑颜
			recipe["skin"] = 2; recipe["face"] = 2; recipe["eye_shape"] = 2; recipe["eyes"] = 3; recipe["left_eye"] = 0
			recipe["eye_gap"] = 0; recipe["eye_level"] = 0; recipe["brows"] = 1; recipe["mouth"] = 4
			recipe["hair"] = 5; recipe["bangs"] = 2; recipe["locks"] = 0; recipe["hair_color"] = 1; recipe["tips"] = 4; recipe["dye"] = 0
			recipe["ears"] = 0; recipe["ear_color"] = 0
			recipe["outfit"] = 3; recipe["fabric"] = 4; recipe["trim"] = 3; recipe["boots"] = 2
			recipe["bottom"] = 3; recipe["bottom_color"] = 4; recipe["hat"] = 0; recipe["hat_color"] = 0
			recipe["glasses"] = 0; recipe["clip"] = 3; recipe["clip_color"] = 3
		_:
			recipe = CharacterMakerScript.from_seed(absi(npc_id.hash()) + 104729)
			recipe["hat"] = 0 # Keep player's beret signature silhouette unique!
	if reg.has_method("register_runtime_recipe"):
		var fast_res: Dictionary = reg.register_runtime_recipe(recipe, cid, display_name)
		if bool(fast_res.get("ok", false)):
			return reg.get_character_record(cid, false)
	var maker := CharacterMakerScript.new()
	var gen := maker.generate(recipe, cid, display_name)
	if not gen.is_empty():
		var reg_res: Dictionary = reg.register_runtime_character(gen["spec"] as Dictionary, gen["images"] as Dictionary, true)
		if bool(reg_res.get("ok", false)):
			return reg.get_character_record(cid, false)
	return reg.get_character_record("clover", true)


func _resolve_residents_store() -> Variant:
	if _residents_ref != null:
		return _residents_ref
	if _villagers_ref != null:
		var rs: Variant = _villagers_ref.get("_residents_store")
		if rs != null:
			return rs
	return null


func _resolve_npc_display_name(nid: String) -> String:
	var key := nid.strip_edges().to_lower()
	var res_store: Variant = _resolve_residents_store()
	if res_store != null and res_store.has_method("get_resident"):
		var st: Variant = res_store.call("get_resident", key)
		if st != null and String(st.get("role")) == "resident":
			var rnm := String(st.get("display_name")).strip_edges()
			if not rnm.is_empty():
				return rnm
	var disp := db.get_npc_name(nid) if db != null else nid
	if nid == "starter_uchi" and _villagers_ref != null:
		var custom_nm := String(_villagers_ref.manager_name).strip_edges()
		if not custom_nm.is_empty():
			return custom_nm
	return disp


func _resolve_non_overlapping_resident_cell(preferred: Vector2i, fallback_anchor: Vector2i, used_cells: Dictionary) -> Vector2i:
	if tile_map == null:
		return preferred
	var cands: Array[Vector2i] = [preferred]
	for r in range(1, 9):
		for dz in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if absi(dx) != r and absi(dz) != r:
					continue
				cands.append(preferred + Vector2i(dx, dz))
	for c in cands:
		if used_cells.has(c):
			continue
		if tile_map.in_bounds(c.x, c.y) and tile_map.get_walkable_land(c.x, c.y) and not tile_map.is_water_cell(c.x, c.y) and tile_map.get_placement_at(c.x, c.y).is_empty():
			return c
	var fb := _resolve_safe_npc_dry_cell(fallback_anchor, fallback_anchor)
	if not used_cells.has(fb):
		return fb
	for r2 in range(1, 9):
		for dz2 in range(-r2, r2 + 1):
			for dx2 in range(-r2, r2 + 1):
				if absi(dx2) != r2 and absi(dz2) != r2:
					continue
				var c2 := fallback_anchor + Vector2i(dx2, dz2)
				if not used_cells.has(c2) and tile_map.in_bounds(c2.x, c2.y) and tile_map.get_walkable_land(c2.x, c2.y) and not tile_map.is_water_cell(c2.x, c2.y) and tile_map.get_placement_at(c2.x, c2.y).is_empty():
					return c2
	return fb


func sync_npcs(onboarding: IsleOnboardingScript, _museum: Variant = null, villagers: Variant = null, town_hall: Variant = null, tour_recruit_vid: String = "", is_tour_island: bool = false, visitors_today: Array = [], residents: Variant = null, homes: Variant = null) -> void:
	if tile_map == null or db == null:
		return
	if villagers != null:
		_villagers_ref = villagers
	if town_hall != null:
		_town_hall_ref = town_hall
	if residents != null:
		_residents_ref = residents
	if homes != null:
		_homes_ref = homes
	if not is_tour_island:
		_visitors_today_cache.clear()
		for vv in visitors_today:
			_visitors_today_cache.append(String(vv))
	var po := tile_map.get_plaza_origin()
	var at := tile_map.get_airport_tile()
	var layout_spots: Dictionary = {}
	var is_harbor_npcs := tile_map.is_harbor_bay()
	var tour_mode := (not is_harbor_npcs) and (is_tour_island or not tour_recruit_vid.is_empty())
	if is_harbor_npcs:
		# Public Harbor: Hero visits solo (starter_uchi NEVER spawns on Harbor!).
		# Only spawn Harbor pier attendant (pilot_haiyan) beside the twin-berth entrance for return assistance.
		var att_raw: Variant = tile_map.landmarks.get("attendant_cell", [at.x + 3, at.y - 2])
		var att_c := Vector2i(int((att_raw as Array)[0]), int((att_raw as Array)[1])) if (att_raw is Array and (att_raw as Array).size() >= 2) else Vector2i(at.x + 3, at.y - 2)
		layout_spots["pilot_haiyan"] = _resolve_safe_npc_dry_cell(att_c, at + Vector2i(2, -2))
	elif tour_mode:
		# Mystery Island mode: spawn the player's Partner ("starter_uchi") on verified dry ground beside the dock
		# (NEVER pilot_haiyan!) + optional recruitable villager on dry ground!
		var p_raw: Variant = tile_map.landmarks.get("partner_cell", [at.x - 2, at.y - 2])
		var p_cell := Vector2i(int((p_raw as Array)[0]), int((p_raw as Array)[1])) if (p_raw is Array and (p_raw as Array).size() >= 2) else Vector2i(at.x - 2, at.y - 2)
		layout_spots["starter_uchi"] = _resolve_safe_npc_dry_cell(p_cell, at + Vector2i(0, -2))
		if not tour_recruit_vid.is_empty() and tour_recruit_vid != "starter_uchi":
			var r_raw: Variant = tile_map.landmarks.get("recruit_cell", [po.x + 4, po.y + 3])
			var r_cell := Vector2i(int((r_raw as Array)[0]), int((r_raw as Array)[1])) if (r_raw is Array and (r_raw as Array).size() >= 2) else Vector2i(po.x + 4, po.y + 3)
			layout_spots[tour_recruit_vid] = _resolve_safe_npc_dry_cell(r_cell, po + Vector2i(4, 3))
	else:
		layout_spots = {
			"steward_mai": Vector2i(po.x + 2, po.y + 3),
			"twin_lizi": Vector2i(po.x + 0, po.y + 3),
			"twin_songguo": Vector2i(po.x + 6, po.y + 3),
			"pilot_haiyan": Vector2i(at.x + 1, at.y - 1),
		}
		if _villagers_ref != null and _villagers_ref.manager_only:
			layout_spots.clear()
		elif _town_hall_ref != null and int(_town_hall_ref.get("stage")) >= 1:
			layout_spots["secretary_kui"] = Vector2i(po.x + 4, po.y + 3)
		# M5 Weekly Rotating Visitors + Night Starlight Scholar + Festival Hosts (deduplicated slots!)
		var used_vis_cells: Dictionary = {}
		for ek in layout_spots.values():
			used_vis_cells[ek] = true
		for vis_id in _visitors_today_cache:
			var vcell := Vector2i(-1, -1)
			if vis_id in ["tailor_fangsha", "visitor_rongsha", "visitor_chanming", "visitor_langhua"]:
				vcell = Vector2i(po.x + 5, po.y + 5)
			elif vis_id == "visitor_xingyu":
				vcell = Vector2i(po.x + 1, po.y + 5)
			elif vis_id == "musician_xian":
				vcell = Vector2i(po.x + 3, po.y + 4)
			elif vis_id in ["host_yanhuo", "host_nanguajue", "chef_maixiang", "host_xueling", "host_fuyuan"]:
				vcell = Vector2i(po.x + 3, po.y + 5)
			elif vis_id == "visitor_ouming":
				# Place Captain 鸥鸣 cleanly on the sunny south beach west of the airport
				var b_cell := Vector2i(clampi(at.x - 10, 12, IsleTileMapScript.WIDTH - 12), clampi(at.y - 2, 12, IsleTileMapScript.HEIGHT - 8))
				var found_beach := false
				for bx in range(at.x - 16, at.x - 5):
					for bz in range(IsleTileMapScript.HEIGHT - 14, IsleTileMapScript.HEIGHT - 6):
						if tile_map.in_bounds(bx, bz) and tile_map.get_ground(bx, bz) == IsleTileMapScript.Ground.BEACH and tile_map.get_walkable_land(bx, bz):
							b_cell = Vector2i(bx, bz)
							found_beach = true
							break
					if found_beach:
						break
				vcell = _resolve_safe_npc_dry_cell(b_cell, at + Vector2i(-2, -1))
			if vcell.x >= 0:
				if used_vis_cells.has(vcell):
					for alt_v in [Vector2i(po.x + 3, po.y + 5), Vector2i(po.x + 4, po.y + 5), Vector2i(po.x + 2, po.y + 5), Vector2i(po.x + 5, po.y + 4), Vector2i(po.x + 1, po.y + 4)]:
						if not used_vis_cells.has(alt_v) and tile_map.in_bounds(alt_v.x, alt_v.y) and tile_map.get_walkable_land(alt_v.x, alt_v.y):
							vcell = alt_v
							break
				used_vis_cells[vcell] = true
				layout_spots[vis_id] = vcell
		if _villagers_ref != null:
			var ros: Dictionary = _villagers_ref.get("roster") as Dictionary
			for vid_k in ros.keys():
				var vid := String(vid_k)
				var vr := ros[vid] as Dictionary
				var hc: Array = vr.get("house_cell", [-1, -1]) as Array
				var fallback_sc := Vector2i(po.x + 2, po.y + 3) if (_villagers_ref.manager_only and bool(_villagers_ref.get("cabin_pending"))) else Vector2i(po.x + 1, po.y + 5)
				var stand_c := fallback_sc
				if hc.size() == 2 and int(hc[0]) >= 0:
					var hbld := tile_map.get_placement_at(int(hc[0]), int(hc[1]))
					var hbh := maxi(2, int(hbld.get("h", 3)))
					stand_c = Vector2i(int(hc[0]) + 1, int(hc[1]) + hbh + 1)
					if not tile_map.in_bounds(stand_c.x, stand_c.y) or not tile_map.get_walkable_land(stand_c.x, stand_c.y) or not tile_map.get_placement_at(stand_c.x, stand_c.y).is_empty():
						for alt_dx in [0, 2, -1, 3]:
							var ac := Vector2i(int(hc[0]) + alt_dx, int(hc[1]) + hbh + 1)
							if tile_map.in_bounds(ac.x, ac.y) and tile_map.get_walkable_land(ac.x, ac.y) and tile_map.get_placement_at(ac.x, ac.y).is_empty():
								stand_c = ac
								break
					stand_c = _resolve_safe_npc_dry_cell(stand_c, fallback_sc)
				if _villagers_ref.manager_only and onboarding != null and onboarding.phase == IsleOnboardingScript.PHASE_LANDED_DOCK:
					stand_c = at + Vector2i(1, 0)
				layout_spots[vid] = stand_c
			# Campsite visitor standing warmly outside the campsite tent!
			var cs_d: Dictionary = _villagers_ref.get("campsite") as Dictionary
			var c_vis := String(cs_d.get("visitor_id", ""))
			if not c_vis.is_empty() and int(cs_d.get("cx", -1)) >= 0:
				layout_spots[c_vis] = Vector2i(int(cs_d["cx"]) + 2, int(cs_d["cz"]) + 4)
		else:
			layout_spots["starter_uchi"] = Vector2i(po.x + 0, po.y + 5)
			layout_spots["starter_jock"] = Vector2i(po.x + 6, po.y + 5)
			if onboarding != null and onboarding.phase != IsleOnboardingScript.PHASE_LANDED_DOCK:
				for sid in ["starter_uchi", "starter_jock"]:
					if onboarding.villager_tent_cells.has(sid):
						var tc: Vector2i = onboarding.villager_tent_cells[sid] as Vector2i
						layout_spots[sid] = Vector2i(tc.x + 1, tc.y + 4)
		# Multi-resident Phase 3A: spawn every created playable resident (role == "resident")
		# on a clean walkable dry cell near their assigned home's porch (or plaza fallback), never overlapping existing actors.
		var res_store_sp: Variant = _resolve_residents_store()
		if _guest_hero_home_ref == null and res_store_sp != null and res_store_sp.has_method("list_resident_ids"):
			var used_res_cells: Dictionary = {}
			for ev_c in layout_spots.values():
				used_res_cells[ev_c] = true
			for ex_id in _npc_actors.keys():
				var ex_a: Variant = _npc_actors[ex_id]
				if is_instance_valid(ex_a) and ex_a is ValleyResidentActor:
					used_res_cells[IsleTileMapScript.world_to_cell((ex_a as ValleyResidentActor).current_anchor_pos.x, (ex_a as ValleyResidentActor).current_anchor_pos.z)] = true
			var r_ids: Array = res_store_sp.call("list_resident_ids") as Array
			var r_slot_idx := 0
			for rcid_v in r_ids:
				var rcid := String(rcid_v).strip_edges().to_lower()
				if rcid.is_empty() or rcid == "clover" or layout_spots.has(rcid):
					continue
				var rst: Variant = res_store_sp.call("get_resident", rcid)
				if rst == null or String(rst.get("role")) != "resident":
					continue
				var pref_c := Vector2i(po.x + 3 + (r_slot_idx % 3), po.y + 5 + int(r_slot_idx / 3))
				var hid := String(rst.get("home_id")).strip_edges()
				var home_anchor := Vector2i(-1, -1)
				if _homes_ref != null and not hid.is_empty() and _homes_ref.has_method("get_home_entry"):
					var hent: Dictionary = _homes_ref.call("get_home_entry", hid) as Dictionary
					var hpid := String(hent.get("placement_id", ""))
					if not hpid.is_empty() and tile_map.placements.has(hpid):
						var hpd := tile_map.placements[hpid] as Dictionary
						var hbw := maxi(2, int(hpd.get("w", 3)))
						var hbh := maxi(2, int(hpd.get("h", 3)))
						home_anchor = Vector2i(int(hpd.get("cx", 0)) + int(hbw / 2) + (r_slot_idx % 2), int(hpd.get("cz", 0)) + hbh + 1)
				if home_anchor.x < 0 and onboarding != null and onboarding.player_tent_cell.x >= 0:
					var tp_h := tile_map.get_placement_at(onboarding.player_tent_cell.x, onboarding.player_tent_cell.y)
					var t_w := maxi(3, int(tp_h.get("w", 3)))
					var t_h := maxi(3, int(tp_h.get("h", 3)))
					home_anchor = Vector2i(onboarding.player_tent_cell.x + int(t_w / 2) + (r_slot_idx % 2), onboarding.player_tent_cell.y + t_h + 1)
				if home_anchor.x >= 0:
					pref_c = home_anchor
				var chosen_c := _resolve_non_overlapping_resident_cell(pref_c, Vector2i(po.x + 3, po.y + 5), used_res_cells)
				used_res_cells[chosen_c] = true
				layout_spots[rcid] = chosen_c
				r_slot_idx += 1

	var reg: ValleyCharacterRegistry = null
	if not layout_spots.is_empty():
		reg = ValleyCharacterRegistry.get_shared(catalog)
	# Remove stale NPCs not in layout_spots (e.g. switching into/out of Mystery Island!)
	var stale_npcs: Array = []
	for old_id in _npc_actors.keys():
		if not layout_spots.has(old_id):
			stale_npcs.append(old_id)
	for sid_old in stale_npcs:
		var a_old: ValleyResidentActor = _npc_actors[sid_old] as ValleyResidentActor
		if a_old != null and is_instance_valid(a_old):
			a_old.queue_free()
		_npc_actors.erase(sid_old)

	var tour_switched := (tour_mode != _was_tour_island_npcs)
	_was_tour_island_npcs = tour_mode
	var res_store_b: Variant = _resolve_residents_store()
	for nid in layout_spots.keys():
		var nid_s := String(nid)
		var cell: Vector2i = layout_spots[nid] as Vector2i
		var wp := tile_map.cell_center_world(cell.x, cell.y)
		var disp := _resolve_npc_display_name(nid_s)
		var is_live_partner: bool = (nid_s == "starter_uchi" and _villagers_ref != null and not (_villagers_ref.manager_recipe as Dictionary).is_empty())
		var live_res_st: Variant = res_store_b.call("get_resident", nid_s) if (res_store_b != null and res_store_b.has_method("get_resident")) else null
		var p_cl_live: IsleClosetScript = (live_res_st.get("closet") as IsleClosetScript) if (is_live_partner and live_res_st != null) else null
		var p_cl_use: IsleClosetScript = p_cl_live if (p_cl_live != null and p_cl_live.bootstrapped) else null
		var partner_sig: String = ""
		if is_live_partner:
			partner_sig = build_resident_appearance_sig(disp, _villagers_ref.manager_recipe, p_cl_use, _designs_ref)
		var is_created_resident: bool = (live_res_st != null and String(live_res_st.get("role")) == "resident")
		var res_sig: String = ""
		if is_created_resident:
			var r_cl: IsleClosetScript = live_res_st.get("closet") as IsleClosetScript
			var r_rec: Dictionary = live_res_st.get("recipe") as Dictionary
			res_sig = build_resident_appearance_sig(disp, r_rec, r_cl, _designs_ref)
		if _npc_actors.has(nid) and is_instance_valid(_npc_actors[nid]):
			var existing: ValleyResidentActor = _npc_actors[nid] as ValleyResidentActor
			if is_live_partner and (partner_sig.is_empty() or String(existing.get_meta("manager_sig", "")) != partner_sig):
				var baked_upd := IsleClosetScript.bake_live_player_record(_villagers_ref.manager_recipe, p_cl_use, _designs_ref, reg, disp, "isle_manager_live")
				if not baked_upd.is_empty():
					existing.apply_character_record(baked_upd, true)
				existing.set_meta("manager_sig", partner_sig)
			elif is_created_resident and (res_sig.is_empty() or String(existing.get_meta("resident_sig", "")) != res_sig):
				var r_cl_u: IsleClosetScript = live_res_st.get("closet") as IsleClosetScript
				var baked_res_u := IsleClosetScript.bake_live_player_record(live_res_st.get("recipe") as Dictionary, r_cl_u, _designs_ref, reg, disp, "isle_resident_" + nid_s)
				if not baked_res_u.is_empty():
					existing.apply_character_record(baked_res_u, true)
				existing.set_meta("resident_sig", res_sig)
			if tour_mode or tour_switched or (is_live_partner and onboarding != null and onboarding.phase == IsleOnboardingScript.PHASE_LANDED_DOCK) or nid_s in ["pilot_haiyan", "steward_mai", "twin_lizi", "twin_songguo", "secretary_kui"]:
				existing.end_driven_control()
				if existing.is_seated_or_seating():
					existing.stand_up_to(wp, true)
				existing.visible = true
				existing.current_anchor_pos = wp
				existing.position = wp
				if tour_mode:
					existing.face_towards_world_pos(wp + Vector3(1.2, 0.0, 1.4))
			continue
		var actor := ValleyResidentActor.new()
		actor.name = "Npc_%s" % nid_s
		_npcs_root.add_child(actor)
		var rec: Dictionary
		if is_live_partner:
			rec = IsleClosetScript.bake_live_player_record(_villagers_ref.manager_recipe, p_cl_use, _designs_ref, reg, disp, "isle_manager_live")
			actor.set_meta("manager_sig", partner_sig)
		elif is_created_resident:
			var r_cl_b: IsleClosetScript = live_res_st.get("closet") as IsleClosetScript
			rec = IsleClosetScript.bake_live_player_record(live_res_st.get("recipe") as Dictionary, r_cl_b, _designs_ref, reg, disp, "isle_resident_" + nid_s)
			actor.set_meta("resident_sig", res_sig)
		else:
			rec = _ensure_unique_npc_record(reg, nid_s, disp)
		if not rec.is_empty():
			actor.setup_resident_from_record(rec, wp, {}, _last_cam_pitch, _last_cam_yaw, false)
		else:
			actor.setup_resident("res://assets/characters/clover_front.png", wp, {}, _last_cam_pitch, _last_cam_yaw, reg)
		actor.set_occlusion_hint(true)
		if tour_mode:
			actor.face_towards_world_pos(wp + Vector3(1.2, 0.0, 1.4))
		actor.defer_offscreen_pose = lightweight_visuals
		_npc_actors[nid] = actor
		if String(nid) == "musician_xian" and catalog != null:
			actor.equip_handheld_prop(catalog, "acoustic_guitar")


static func build_resident_appearance_sig(
	disp_name: String,
	base_recipe: Dictionary,
	closet: IsleClosetScript,
	designs_ref: Variant = null
) -> String:
	var use_cl := closet != null and closet.bootstrapped
	var wd_dict: Dictionary = closet.worn_design if use_cl else {}
	var design_sig := ""
	if not wd_dict.is_empty():
		if designs_ref == null:
			return ""
		var d_parts: Array[String] = []
		var d_keys := wd_dict.keys()
		d_keys.sort()
		for dk in d_keys:
			var wd_e: Variant = wd_dict[dk]
			var did := String((wd_e as Dictionary).get("design_id", "")) if (wd_e is Dictionary) else String(wd_e)
			var d_slot: Dictionary = designs_ref.call("get_slot_by_id", did) as Dictionary if (not did.is_empty() and designs_ref.has_method("get_slot_by_id")) else {}
			d_parts.append("%s=%s:%s" % [String(dk), did, str(d_slot.hash())])
		design_sig = ",".join(d_parts)
	return "%s|%s|%s|%s|%s|%s" % [
		disp_name,
		JSON.stringify(base_recipe),
		JSON.stringify(closet.equipped if use_cl else {}),
		JSON.stringify(closet.equipped_variant if use_cl else {}),
		JSON.stringify(wd_dict),
		design_sig,
	]


func _resolve_safe_npc_dry_cell(preferred: Vector2i, fallback_anchor: Vector2i) -> Vector2i:
	if tile_map == null:
		return preferred
	if tile_map.in_bounds(preferred.x, preferred.y) and tile_map.get_walkable_land(preferred.x, preferred.y) and not tile_map.is_water_cell(preferred.x, preferred.y):
		return preferred
	for r in range(1, 7):
		for dz in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if absi(dx) != r and absi(dz) != r:
					continue
				var c := preferred + Vector2i(dx, dz)
				if tile_map.in_bounds(c.x, c.y) and tile_map.get_walkable_land(c.x, c.y) and not tile_map.is_water_cell(c.x, c.y):
					return c
	return fallback_anchor


func get_occupied_npc_cells() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for nid in _npc_actors.keys():
		var a: ValleyResidentActor = _npc_actors[nid] as ValleyResidentActor
		if a == null or not is_instance_valid(a) or not a.visible:
			continue
		var c := IsleTileMapScript.world_to_cell(a.current_anchor_pos.x, a.current_anchor_pos.z)
		if not out.has(c):
			out.append(c)
	return out


func get_nearest_npc(world_pos: Vector3, max_dist_m: float = 3.2) -> Dictionary:
	var best_id := ""
	var best_d := max_dist_m
	var best_pos := Vector3.ZERO
	for nid in _npc_actors.keys():
		var a: ValleyResidentActor = _npc_actors[nid] as ValleyResidentActor
		if a == null or not is_instance_valid(a) or not a.visible:
			continue
		var d := Vector2(a.current_anchor_pos.x - world_pos.x, a.current_anchor_pos.z - world_pos.z).length()
		if d < best_d:
			best_d = d
			best_id = String(nid)
			best_pos = a.current_anchor_pos
	if best_id.is_empty():
		return {}
	return {"npc_id": best_id, "name": _resolve_npc_display_name(best_id), "dist": best_d, "pos": best_pos}


func get_nearby_npcs(world_pos: Vector3, max_dist_m: float = 3.2) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for nid in _npc_actors.keys():
		var a: ValleyResidentActor = _npc_actors[nid] as ValleyResidentActor
		if a == null or not is_instance_valid(a) or not a.visible:
			continue
		var d := Vector2(a.current_anchor_pos.x - world_pos.x, a.current_anchor_pos.z - world_pos.z).length()
		if d <= max_dist_m:
			out.append({"npc_id": String(nid), "name": _resolve_npc_display_name(String(nid)), "dist": d, "pos": a.current_anchor_pos})
	out.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return float(x.get("dist", 99.0)) < float(y.get("dist", 99.0)))
	return out


func clear_all_npcs() -> void:
	for nid in _npc_actors.keys():
		var a: Variant = _npc_actors[nid]
		if a != null and is_instance_valid(a):
			(a as Node).queue_free()
	_npc_actors.clear()


func clear_dynamic_props() -> void:
	if lightweight_visuals:
		_prop_mm_proto_cache.clear()
		_design_mat_cache.clear()
		_fish_shadow_mesh_cache.clear()
	_cancel_camera_stream()
	for ek in _extra_bobbers.keys():
		var erig: Dictionary = _extra_bobbers[ek] as Dictionary
		for rk in ["bobber", "line", "ring_a", "ring_b"]:
			var rn: Variant = erig.get(rk, null)
			if rn is Node and is_instance_valid(rn):
				(rn as Node).queue_free()
	_extra_bobbers.clear()
	for pid_k in _prop_nodes.keys():
		var n: Node3D = _prop_nodes[pid_k] as Node3D
		if n != null and is_instance_valid(n):
			n.queue_free()
	_prop_nodes.clear()
	_animated_sea_props.clear()
	_animated_bug_props.clear()
	_animated_habitat_props.clear()
	_animated_creel_props.clear()
	_billboard_props.clear()
	_venue_building_nodes.clear()
	_stall_lamp_nodes.clear()
	_venue_sign_tex_cache.clear()
	_venue_lamp_sync_acc = 0.0
	_clear_low_tide_rock_pools()
	_lily_pivots.clear()
	hidden_edit_pid = ""
	_spinning_wheel_pivot = null
	_cafe_sign_pivot = null
	_harbor_cafe_occ_plaque = null
	_harbor_cafe_occ_label = null
	_harbor_cafe_plaque_suppressed_for_capture = false
	_harbor_cafe_plaque_pre_suppress_vis = false
	_harbor_cafe_window_panes.clear()
	_harbor_cafe_window_lights.clear()
	_harbor_clock_tower_root = null
	_harbor_clock_hour_hand = null
	_harbor_clock_min_hand = null
	_harbor_clock_bell_pivot = null
	_harbor_clock_bell_swing_t = 0.0
	_harbor_clock_board_holder = null
	_harbor_clock_led_tex = null
	_harbor_clock_led_last_txt = ""
	_harbor_clock_led_light = null
	_mailbox_flag_pivot = null
	_mailbox_holder = null
	_clear_design_ground_batches()
	for cfi in range(_campfire_nodes.size() - 1, -1, -1):
		var cfn: Node3D = _campfire_nodes[cfi]
		if cfn == null or not is_instance_valid(cfn) or (_props_root != null and _props_root.is_ancestor_of(cfn)):
			_campfire_nodes.remove_at(cfi)
	for ak in _acre_flora_nodes.keys():
		var fn: Node3D = _acre_flora_nodes[ak] as Node3D
		if fn != null and is_instance_valid(fn):
			fn.queue_free()
	_acre_flora_nodes.clear()
	_clear_ambient_flora_multimeshes()
	for bk in _bridge_nodes.keys():
		var bn: Node3D = _bridge_nodes[bk] as Node3D
		if bn != null and is_instance_valid(bn):
			bn.queue_free()
	_bridge_nodes.clear()
	_shake_anims.clear()
	for tf in _tree_fall_anims:
		var ypiv := tf.get("yaw_piv", null) as Node3D
		if ypiv != null and is_instance_valid(ypiv):
			ypiv.queue_free()
	_tree_fall_anims.clear()
	if _context_chemistry != null and is_instance_valid(_context_chemistry):
		_context_chemistry.queue_free()
		_context_chemistry = null
	_last_chemistry_sig = ""
	_tree_spots_cache_sig = ""
	reset_predictive_tree_prewarm()
	_clear_m8_festival_stage_nodes()
	_clear_m8_firework_nodes()
	_prune_managed_outdoor_lights()
	_prune_building_roof_entries()
	_last_center_acre = Vector2i(-99, -99)
	_last_center_radius = -1


func sync_bridges() -> void:
	## Spawns Carbon's 5 full palette-material 3D walkable bridges over live flowing river water!
	if _bridges_root == null or tile_map == null:
		return
	var wanted: Dictionary = {}
	for bid_k in tile_map.bridges.keys():
		var b := tile_map.bridges[bid_k] as Dictionary
		var bid := String(bid_k)
		var sig := "%s|%d|%d|%s|%d" % [String(b.get("style", "log_bridge")), int(b.get("cx", 0)), int(b.get("cz", 0)), String(b.get("dir", "east")), int(b.get("span", 3))]
		wanted[bid] = true
		var need := (not _bridge_nodes.has(bid)) or (not is_instance_valid(_bridge_nodes[bid]))
		if not need and String((_bridge_nodes[bid] as Node3D).get_meta("bsig", "")) != sig:
			(_bridge_nodes[bid] as Node3D).queue_free()
			_bridge_nodes.erase(bid)
			need = true
		if need:
			var bn := _build_3d_bridge_node(b)
			bn.name = "Bridge_%s" % bid
			bn.set_meta("bsig", sig)
			_bridges_root.add_child(bn)
			_register_subtree_outdoor_lights(bn, bid)
			_bridge_nodes[bid] = bn
	var stale: Array = []
	for old_b in _bridge_nodes.keys():
		if not wanted.has(old_b):
			stale.append(old_b)
	for sb in stale:
		if is_instance_valid(_bridge_nodes[sb]):
			(_bridge_nodes[sb] as Node3D).queue_free()
		_bridge_nodes.erase(sb)


func build_infra_ghost(entry: Dictionary) -> Node3D:
	var root := Node3D.new()
	var style := String(entry.meta.style)
	if entry.kind == "bridge_furniture":
		var bridge := _build_3d_bridge_node({"style": style, "span": entry.meta.span, "dir": "east", "cx": entry.cx, "cz": entry.cz}, true)
		bridge.position = Vector3.ZERO
		root.add_child(bridge)
	else:
		var ramp := "stone_slate"
		match style:
			"natural_ramp": ramp = "foliage_meadow"
			"log_staircase": ramp = "wood_cedar"
			"brick_staircase": ramp = "roof_terracotta"
		var rise := IsleTileMapScript.LAYER_HEIGHT_M
		for i in 8:
			var height := rise * (i + 1) / 8.0
			var slab := _make_palette_box(Vector3(3.96, height, 0.25), ramp)
			slab.position = Vector3(0, height * 0.5, 0.875 - i * 0.25)
			root.add_child(slab)
	return root


func _build_3d_bridge_node(b: Dictionary, ghost := false) -> Node3D:
	var style := String(b.get("style", "log_bridge"))
	var cx := int(b.get("cx", 0))
	var cz := int(b.get("cz", 0))
	var dir := String(b.get("dir", "east"))
	var span := clampi(int(b.get("span", 3)), 2, 5)
	var cs := IsleTileMapScript.TILE_SIZE_M
	var is_ew := (dir == "east" or dir == "west")
	var span_m := float(span) * cs
	var width_m := 2.0 * cs # 4.0m wide!
	var dx := 1 if is_ew else 0
	var dz := 0 if is_ew else 1
	var lv := tile_map.get_height(cx - dx, cz - dz)
	var base_y := IsleTileMapScript.tier_y(lv)

	var root := Node3D.new()
	var mid_x := IsleTileMapScript.ORIGIN_X + (float(cx) + (float(span) * 0.5 if is_ew else 1.0)) * cs
	var mid_z := IsleTileMapScript.ORIGIN_Z + (float(cz) + (1.0 if is_ew else float(span) * 0.5)) * cs
	root.position = Vector3(mid_x, base_y, mid_z)
	if not is_ew:
		root.rotation_degrees.y = -90.0 # Local +X = along span, Local Z = across width (±2.0m)!

	# Side-rail physical colliders (LAYER_WORLD_SOLID) so walking across never slips into river while ends remain 100% open!
	if not ghost:
		var rail_body := StaticBody3D.new()
		rail_body.collision_layer = ValleyPhysicsContract.LAYER_WORLD_SOLID
		rail_body.collision_mask = 0
		for rz in [-width_m * 0.5 + 0.08, width_m * 0.5 - 0.08]:
			var sh := CollisionShape3D.new()
			var bx := BoxShape3D.new()
			bx.size = Vector3(span_m, 0.70, 0.16)
			sh.shape = bx
			sh.position = Vector3(0.0, 0.42, rz)
			rail_body.add_child(sh)
		root.add_child(rail_body)

	# 1. Deck + Abutments + Style-Specific Arches/Cables/Lanterns
	var half_s := span_m * 0.5
	var hw := width_m * 0.5

	if style == "log_bridge":
		var n_logs := int(roundf(span_m / 0.34))
		for i in range(n_logs):
			var lx := -half_s + (float(i) + 0.5) * (span_m / float(n_logs))
			var arch_y := 0.14 + sin((float(i) + 0.5) / float(n_logs) * PI) * 0.08
			var plank := _make_palette_cyl(0.17, 0.17, width_m - 0.16, "wood_cedar" if i % 2 == 0 else "wood_oak", 10)
			plank.rotation.x = PI * 0.5
			plank.scale.z = 0.55
			plank.position = Vector3(lx, arch_y - 0.06, 0.0); root.add_child(plank)
		for sz_r in [-hw + 0.12, hw - 0.12]:
			var beam := _make_palette_box(Vector3(span_m + 0.45, 0.22, 0.24), "wood_dark")
			beam.position = Vector3(0.0, 0.08, sz_r); root.add_child(beam)
			var rail := _make_palette_box(Vector3(span_m + 0.2, 0.11, 0.12), "wood_cedar")
			rail.position = Vector3(0.0, 0.64, sz_r); root.add_child(rail)
			for p_i in range(span + 1):
				var px_p := -half_s + float(p_i) * cs
				var post := _make_palette_box(Vector3(0.18, 0.68, 0.18), "wood_dark")
				post.position = Vector3(px_p, 0.34, sz_r); root.add_child(post)
				for y in [0.52, 0.59]:
					var tie := _make_palette_box(Vector3(0.22, 0.055, 0.22), "fabric_ochre")
					tie.position = Vector3(px_p, y, sz_r)
					root.add_child(tie)
		for ex in [-half_s - 0.16, half_s + 0.16]:
			var abut := _make_palette_box(Vector3(0.42, 0.54, width_m + 0.16), "stone_field")
			abut.position = Vector3(ex, -0.14, 0.0); root.add_child(abut)
	elif style == "suspension_bridge":
		var n_pl := int(roundf(span_m / 0.38))
		for i in range(n_pl):
			var lx := -half_s + (float(i) + 0.5) * (span_m / float(n_pl))
			var sag := 0.14 - sin((float(i) + 0.5) / float(n_pl) * PI) * 0.05
			var pl := _make_palette_box(Vector3(0.32, 0.12, width_m - 0.24), "wood_drift" if i % 2 == 0 else "wood_oak")
			pl.position = Vector3(lx, sag - 0.04, 0.0); root.add_child(pl)
		for sz_r in [-hw + 0.12, hw - 0.12]:
			for ex in [-half_s + 0.10, half_s - 0.10]:
				var pier := _make_palette_box(Vector3(0.38, 0.44, 0.38), "stone_warm")
				pier.position = Vector3(ex, 0.06, sz_r); root.add_child(pier)
				var tower := _make_palette_box(Vector3(0.22, 1.24, 0.22), "wood_dark")
				tower.position = Vector3(ex, 0.72, sz_r); root.add_child(tower)
				var band := _make_palette_box(Vector3(0.26, 0.08, 0.26), "iron_dark")
				band.position = Vector3(ex, 1.18, sz_r); root.add_child(band)
			var segs := 6
			for si in range(segs):
				var f0 := float(si) / float(segs)
				var f1 := float(si + 1) / float(segs)
				var fm := (f0 + f1) * 0.5
				var x_m := lerpf(-half_s + 0.10, half_s - 0.10, fm)
				var y_c := 1.24 - sin(fm * PI) * 0.52
				var cab := _make_palette_box(Vector3(span_m / float(segs) + 0.06, 0.08, 0.08), "fabric_ochre")
				cab.rotation.z = atan2(0.52 * (sin(f0 * PI) - sin(f1 * PI)), (span_m - 0.2) / segs)
				cab.position = Vector3(x_m, y_c, sz_r); root.add_child(cab)
				var drop_h := maxf(0.20, y_c - 0.12)
				var rope := _make_palette_box(Vector3(0.05, drop_h, 0.05), "fabric_cream")
				rope.position = Vector3(x_m, 0.12 + drop_h * 0.5, sz_r); root.add_child(rope)
	elif style == "wooden_plank_bridge":
		var deck := _make_palette_box(Vector3(span_m + 0.3, 0.16, width_m - 0.12), "wood_oak")
		deck.position = Vector3(0.0, 0.08, 0.0); root.add_child(deck)
		for sz_r in [-hw + 0.12, hw - 0.12]:
			var rail := _make_palette_box(Vector3(span_m + 0.2, 0.12, 0.14), "wood_oak")
			rail.position = Vector3(0.0, 0.68, sz_r); root.add_child(rail)
			for p_i in range(span + 1):
				var px_p := -half_s + float(p_i) * cs
				var piling := _make_palette_box(Vector3(0.22, 1.32, 0.22), "wood_dark")
				piling.position = Vector3(px_p, 0.08, sz_r); root.add_child(piling)
				var cap := _make_palette_box(Vector3(0.26, 0.10, 0.26), "brass_gold")
				cap.position = Vector3(px_p, 0.78, sz_r); root.add_child(cap)
	elif style == "stone_bridge" or style == "brick_bridge":
		var is_brick := (style == "brick_bridge")
		var r_wall := "terracotta_pot" if is_brick else "stone_field"
		var r_deck := "roof_terracotta" if is_brick else "stone_warm"
		var r_cap := "stone_warm"
		var r_arch := "stone_warm" if is_brick else "stone_slate"
		var n_seg := span * 3
		for i in range(n_seg):
			var fm := (float(i) + 0.5) / float(n_seg)
			var lx := lerpf(-half_s, half_s, fm)
			var ay := 0.14 + sin(fm * PI) * 0.14
			var depth := 0.34 + 1.15 * pow(absf(2.0 * fm - 1.0), 2.0)
			var arch := _make_palette_box(Vector3(span_m / n_seg + 0.02, depth, width_m - 0.26), r_arch)
			arch.position = Vector3(lx, ay - depth * 0.5 - 0.1, 0)
			root.add_child(arch)
			var slab := _make_palette_box(Vector3(span_m / float(n_seg) + 0.04, 0.22, width_m - 0.10), r_deck)
			slab.position = Vector3(lx, ay - 0.08, 0.0); root.add_child(slab)
			for sz_r in [-hw + 0.14, hw - 0.14]:
				var para := _make_palette_box(Vector3(span_m / float(n_seg) + 0.04, 0.54, 0.26), r_wall)
				para.position = Vector3(lx, ay + 0.26, sz_r); root.add_child(para)
				var coping := _make_palette_box(Vector3(span_m / float(n_seg) + 0.05, 0.09, 0.32), r_cap)
				coping.position = Vector3(lx, ay + 0.56, sz_r); root.add_child(coping)
		# Underwater masonry piers reaching down to riverbed so arches never float!
		for ex in [-half_s + 0.25, half_s - 0.25]:
			var pier_w := _make_palette_box(Vector3(0.65, 1.15, width_m + 0.08), r_arch)
			pier_w.position = Vector3(ex, -0.45, 0.0); root.add_child(pier_w)
		# 4 Corner Newel Pillars w/ Stone Lanterns or Warm Brass Globes!
		for ex in [-half_s + 0.16, half_s - 0.16]:
			for sz_r in [-hw + 0.14, hw - 0.14]:
				var col_n := _make_palette_box(Vector3(0.38, 0.78, 0.38), r_wall)
				col_n.position = Vector3(ex, 0.42, sz_r); root.add_child(col_n)
				var lamp := OmniLight3D.new()
				lamp.position = Vector3(ex, 1.18, sz_r)
				lamp.light_color = Color("#FFBE73")
				lamp.light_energy = 0.62
				lamp.omni_range = 4.0
				lamp.visible = not ghost
				root.add_child(lamp)
				if is_brick:
					var iron := _make_palette_box(Vector3(0.16, 0.36, 0.16), "iron_dark")
					iron.position = Vector3(ex, 0.92, sz_r)
					root.add_child(iron)
					var globe := _make_palette_box(Vector3(0.24, 0.24, 0.24), "brass_gold")
					globe.position = Vector3(ex, 1.18, sz_r); root.add_child(globe)
				else:
					_add_catalog_piece(root, "prop_low_lantern_wood", Vector3(ex, 0.80, sz_r), 0.0, Vector3.ONE * 0.65, "stone_garden")
	_merge_static_landmark_meshes(root, "BridgeStatic")
	return root


func _rebuild_building_footprint_cache() -> void:
	_building_footprints.clear()
	if tile_map == null:
		return
	var po := tile_map.get_plaza_origin()
	var pcx := (float(po.x) + 3.0) * IsleTileMapScript.TILE_SIZE_M + IsleTileMapScript.ORIGIN_X
	var pcz := (float(po.y) + 1.0) * IsleTileMapScript.TILE_SIZE_M + IsleTileMapScript.ORIGIN_Z
	var is_hall := (_town_hall_ref != null and int(_town_hall_ref.get("stage")) >= 1)
	var is_partner_open_plaza := (_villagers_ref != null and bool(_villagers_ref.get("manager_only")) and not is_hall)
	if not _last_is_tour_island and not is_partner_open_plaza:
		_building_footprints.append(Vector4(pcx, pcz, 4.1 if is_hall else 3.2, 2.5 if is_hall else 2.6))
	var dock_info := get_dock_landmark_info()
	if not dock_info.is_empty() and bool(dock_info.get("has_gatehouse", false)):
		var gc: Vector3 = dock_info["gatehouse_center"] as Vector3
		var gh_e: Vector3 = dock_info["gatehouse_half_extents"] as Vector3
		_building_footprints.append(Vector4(gc.x, gc.z, gh_e.x, gh_e.z))
	for pv in tile_map.placements.values():
		var p := pv as Dictionary
		var k := String(p.get("kind", ""))
		if k in ["player_tent", "villager_tent", "villager_house", "player_house", "shop_t1", "shop_t2", "tailor_site", "tailor_shop", "cafe_cabin", "campsite", "harbor_grand_lighthouse", "harbor_clock_tower"]:
			var cx := int(p.get("cx", 0))
			var cz := int(p.get("cz", 0))
			var w := maxi(1, int(p.get("w", 3)))
			var h := maxi(1, int(p.get("h", 3)))
			var wx := IsleTileMapScript.ORIGIN_X + (float(cx) + float(w) * 0.5) * IsleTileMapScript.TILE_SIZE_M
			var wz := IsleTileMapScript.ORIGIN_Z + (float(cz) + float(h) * 0.5) * IsleTileMapScript.TILE_SIZE_M
			_building_footprints.append(Vector4(wx, wz, float(w) * 0.95, float(h) * 0.85))


func set_camera_view_acre(acre: Vector2i, radius: int = 1, force: bool = false) -> void:
	request_camera_stream(acre, radius, force)
	if _stream_pending:
		_drain_camera_stream(0)


func request_camera_stream(acre: Vector2i, radius: int = 1, force: bool = false) -> void:
	_camera_view_acre = Vector2i(
		clampi(acre.x, 0, IsleTileMapScript.ACRES_X - 1),
		clampi(acre.y, 0, IsleTileMapScript.ACRES_Z - 1)
	)
	_camera_view_radius = maxi(1, radius)
	_queue_prop_window(_camera_view_acre, _camera_view_radius, force)


func set_hidden_edit_prop(pid: String) -> void:
	for bid in _bridge_nodes:
		_bridge_nodes[bid].visible = bid != pid
	if not hidden_edit_pid.is_empty() and _prop_nodes.has(hidden_edit_pid):
		var pn_prev := _prop_nodes[hidden_edit_pid] as Node3D
		if pn_prev != null and is_instance_valid(pn_prev):
			pn_prev.visible = true
	for child in Layout.children(tile_map, hidden_edit_pid):
		if _prop_nodes.has(child.id):
			_prop_nodes[child.id].visible = true
	hidden_edit_pid = pid
	for child in Layout.children(tile_map, pid):
		if _prop_nodes.has(child.id):
			_prop_nodes[child.id].visible = false
	if not hidden_edit_pid.is_empty() and _prop_nodes.has(hidden_edit_pid):
		var pn_cur := _prop_nodes[hidden_edit_pid] as Node3D
		if pn_cur != null and is_instance_valid(pn_cur):
			pn_cur.visible = false


func sync_active_props(center_acre: Vector2i, radius: int = 1, force: bool = false) -> void:
	var eff_acre := _camera_view_acre if _camera_view_acre.x >= 0 else center_acre
	var eff_radius := maxi(radius, _camera_view_radius) if _camera_view_acre.x >= 0 else maxi(1, radius)
	_queue_prop_window(eff_acre, eff_radius, force)
	if _stream_pending:
		_drain_camera_stream(0)
	if _voxel_blocks != null and is_instance_valid(_voxel_blocks) and tile_map != null:
		if force:
			tile_map.rebuild_rooftop_surfaces(_homes_ref)
		if force or _voxel_blocks._bound_map_id != tile_map.get_instance_id() or _voxel_blocks._bound_reset_epoch != tile_map.reset_epoch:
			_voxel_blocks.sync_all_chunks(tile_map, catalog, _homes_ref, false)


func get_voxel_blocks() -> IsleVoxelBlocksScript:
	return _voxel_blocks


func set_roof_cutaway(enabled: bool) -> void:
	set_voxel_roof_cutaway(enabled)


func is_roof_cutaway() -> bool:
	return is_voxel_roof_cutaway()


func set_voxel_roof_cutaway(enabled: bool) -> void:
	_manual_roof_cutaway = enabled
	if _voxel_blocks != null and is_instance_valid(_voxel_blocks):
		_voxel_blocks.set_manual_roof_cutaway(enabled)
	_apply_all_building_roof_cutaway(Vector3.INF, false)


func is_voxel_roof_cutaway() -> bool:
	if _manual_roof_cutaway:
		return true
	if _voxel_blocks != null and is_instance_valid(_voxel_blocks):
		return _voxel_blocks.is_manual_roof_cutaway()
	return false


func is_auto_building_roof_cutaway_active() -> bool:
	return _auto_building_roof_cutaway


func get_tracked_building_roof_groups() -> Array[Node3D]:
	_prune_building_roof_entries()
	var out: Array[Node3D] = []
	for entry in _building_roof_entries:
		var grp: Node3D = entry.get("group", null) as Node3D
		if grp != null and is_instance_valid(grp):
			out.append(grp)
	return out


func update_voxel_roof_cutaway(focus_world_pos: Vector3, is_voxel_building: bool = false) -> bool:
	var vox_active := false
	if _voxel_blocks != null and is_instance_valid(_voxel_blocks):
		vox_active = _voxel_blocks.update_roof_cutaway(focus_world_pos, is_voxel_building)
	var bldg_active := _apply_all_building_roof_cutaway(focus_world_pos, true)
	return _manual_roof_cutaway or vox_active or bldg_active


func _get_crown_mount_target(fallback_parent: Node3D, bldg_node: Node3D) -> Node3D:
	if bldg_node != null:
		var rg := OutdoorBuildingBuilder.get_roof_group(bldg_node)
		if rg != null and bool(rg.get_meta("main_roof_cutaway", true)):
			return rg
	return fallback_parent


func _crown_local_pos(target: Node3D, fallback_parent: Node3D, bldg_node: Node3D, pos_in_fallback: Vector3) -> Vector3:
	if target != fallback_parent and bldg_node != null:
		return pos_in_fallback - bldg_node.position
	return pos_in_fallback


func _register_building_roof_group(bldg_node: Node3D, is_preview: bool = false) -> void:
	if is_preview or bldg_node == null or not is_instance_valid(bldg_node):
		return
	var rg := OutdoorBuildingBuilder.get_roof_group(bldg_node)
	if rg == null or not is_instance_valid(rg):
		return
	var iid := rg.get_instance_id()
	if _building_roof_registered.has(iid):
		return
	_building_roof_registered[iid] = true
	var entry: Dictionary = {
		"group": rg,
		"bldg": bldg_node,
		"local_aabb": rg.get_meta("roof_local_aabb", AABB()) as AABB,
		"open_pavilion": bool(rg.get_meta("open_pavilion", false)),
		"hidden": false,
		"tween": null,
	}
	_building_roof_entries.append(entry)
	if _manual_roof_cutaway:
		_set_building_roof_entry_hidden(entry, true, true)


func _prune_building_roof_entries() -> void:
	for i in range(_building_roof_entries.size() - 1, -1, -1):
		var entry: Dictionary = _building_roof_entries[i]
		var grp: Variant = entry.get("group", null)
		var bldg: Variant = entry.get("bldg", null)
		if grp == null or bldg == null or not is_instance_valid(grp) or not is_instance_valid(bldg) or (grp as Node).is_queued_for_deletion() or (bldg as Node).is_queued_for_deletion():
			if grp != null and is_instance_valid(grp):
				_building_roof_registered.erase((grp as Object).get_instance_id())
			_building_roof_entries.remove_at(i)


func _roof_occludes_focus(entry: Dictionary, focus_world_pos: Vector3) -> bool:
	if not focus_world_pos.is_finite():
		return false
	var bldg: Node3D = entry.get("bldg", null) as Node3D
	if bldg == null or not is_instance_valid(bldg) or not bldg.is_inside_tree() or not bldg.is_visible_in_tree():
		return false
	var local_aabb: AABB = entry.get("local_aabb", AABB()) as AABB
	if local_aabb.size.length_squared() < 0.001:
		return false
	var w_aabb: AABB = bldg.global_transform * local_aabb
	if focus_world_pos.x < w_aabb.position.x - 0.45 or focus_world_pos.x > w_aabb.end.x + 0.45:
		return false
	# Open-air pavilion: also auto-cutaway when standing directly underneath its roof!
	if bool(entry.get("open_pavilion", false)):
		if focus_world_pos.z >= w_aabb.position.z - 0.35 and focus_world_pos.z <= w_aabb.end.z + 0.35 and focus_world_pos.y < w_aabb.position.y + 0.5:
			return true
	# Only occludes when resident is behind (-Z / north of) the roof's south eave
	if focus_world_pos.z >= w_aabb.end.z - 0.15:
		return false
	var max_dz: float = maxf(10.0, (w_aabb.end.y - focus_world_pos.y + 1.2) / 0.54295 + (w_aabb.end.z - w_aabb.position.z))
	if (w_aabb.end.z - focus_world_pos.z) > max_dz:
		return false
	# Test canonical -28.5 deg camera sightline from resident body envelope [y+0.65 .. y+2.15] against roof AABB
	var t_min: float = maxf(0.0, (w_aabb.position.z - focus_world_pos.z) / _ROOF_CAM_SIGHT_DIR.z)
	var t_max: float = (w_aabb.end.z - focus_world_pos.z) / _ROOF_CAM_SIGHT_DIR.z
	if t_max <= 0.0 or t_min > t_max:
		return false
	var ray_y_lo: float = (focus_world_pos.y + 0.65) + t_min * _ROOF_CAM_SIGHT_DIR.y
	var ray_y_hi: float = (focus_world_pos.y + 2.15) + t_max * _ROOF_CAM_SIGHT_DIR.y
	return ray_y_hi >= w_aabb.position.y - 0.10 and ray_y_lo <= w_aabb.end.y + 0.15


func _set_building_roof_entry_hidden(entry: Dictionary, hide_roof: bool, force_immediate: bool = false) -> void:
	var grp: Node3D = entry.get("group", null) as Node3D
	if grp == null or not is_instance_valid(grp):
		return
	var prev_hidden: bool = bool(entry.get("hidden", false))
	if not force_immediate and prev_hidden == hide_roof:
		return
	entry["hidden"] = hide_roof
	var prev_tw: Variant = entry.get("tween", null)
	if prev_tw is Tween and (prev_tw as Tween).is_valid():
		(prev_tw as Tween).kill()
	entry["tween"] = null
	# Toggle roof-only colliders immediately while leaving BuildingSolidBody walls & DoorPortalTrigger 100% pickable!
	for ch in grp.get_children():
		if ch is StaticBody3D and ch.has_meta("is_roof_cutaway_col"):
			var sb := ch as StaticBody3D
			var base_bits := int(sb.get_meta("base_collision_layer", sb.collision_layer))
			sb.collision_layer = 0 if hide_roof else base_bits
	var base_y: float = float(grp.get_meta("roof_base_y", 0.0))
	var immediate: bool = force_immediate or DisplayServer.get_name() == "headless" or IsleMotionScript.is_reduced_motion() or not grp.is_inside_tree()
	if immediate:
		grp.position.y = base_y + (_ROOF_CUTAWAY_LIFT_M if hide_roof else 0.0)
		grp.visible = not hide_roof
		return
	if hide_roof:
		var tw := grp.create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw.tween_property(grp, "position:y", base_y + _ROOF_CUTAWAY_LIFT_M, _ROOF_CUTAWAY_ANIM_SEC)
		tw.tween_callback(func() -> void:
			if is_instance_valid(grp):
				grp.visible = false
		)
		entry["tween"] = tw
	else:
		grp.visible = true
		if grp.position.y < base_y + 0.01:
			grp.position.y = base_y + _ROOF_CUTAWAY_LIFT_M
		var tw := grp.create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw.tween_property(grp, "position:y", base_y, _ROOF_CUTAWAY_ANIM_SEC)
		entry["tween"] = tw


func _apply_all_building_roof_cutaway(focus_world_pos: Vector3, allow_auto: bool) -> bool:
	_prune_building_roof_entries()
	var any_auto := false
	for entry in _building_roof_entries:
		var want_hide := _manual_roof_cutaway
		if not want_hide and allow_auto and focus_world_pos.is_finite():
			if _roof_occludes_focus(entry, focus_world_pos):
				want_hide = true
				any_auto = true
		_set_building_roof_entry_hidden(entry, want_hide, false)
	_auto_building_roof_cutaway = any_auto
	return _manual_roof_cutaway or any_auto


func sync_voxel_blocks(force: bool = false) -> void:
	if _voxel_blocks != null and is_instance_valid(_voxel_blocks):
		_voxel_blocks.set_designs_ref(_designs_ref)
		_voxel_blocks.set_tracked_actors(hero, _npc_actors)
		_voxel_blocks.sync_all_chunks(tile_map, catalog, _homes_ref, force)


func rebuild_voxel_chunks(acres: Array[Vector2i]) -> int:
	if _voxel_blocks != null and is_instance_valid(_voxel_blocks):
		_voxel_blocks.set_designs_ref(_designs_ref)
		_voxel_blocks.set_tracked_actors(hero, _npc_actors)
		return _voxel_blocks.rebuild_dirty_chunks(acres, _homes_ref)
	return 0


func update_voxel_ghost(vis: bool, vpos: Vector3i, mat_id: int, shape_id: int, rot_q: int, valid: bool, removing: bool = false) -> void:
	if _voxel_blocks != null and is_instance_valid(_voxel_blocks):
		_voxel_blocks.update_ghost(vis, vpos, mat_id, shape_id, rot_q, valid, removing, _homes_ref)


func update_voxel_stamp_ghost(vis: bool, origin_vpos: Vector3i, rotated_stamp: Dictionary, valid: bool) -> void:
	if _voxel_blocks != null and is_instance_valid(_voxel_blocks):
		_voxel_blocks.update_stamp_ghost(vis, origin_vpos, rotated_stamp, valid, _homes_ref)


func _camera_stream_version() -> Array:
	return [
		tile_map.get_instance_id(), tile_map.reset_epoch, tile_map.placement_revision,
		tile_map.terrain_revision, _current_season_id, _m8_sakura_tinted, raining,
	]


func _cancel_camera_stream() -> void:
	_palm_ctx = null
	_anchor_scan = null
	_stream_props.clear()
	_stream_flora.clear()
	_stream_retire.clear()
	_stream_version.clear()
	_stream_pending = false
	_stream_refresh = false


func _queue_prop_window(center: Vector2i, radius: int, force: bool) -> void:
	if tile_map == null:
		return
	var version := _camera_stream_version()
	if not force and center == _last_center_acre and radius == _last_center_radius and version == _stream_version:
		return
	if _stream_pending:
		stream_retargets += 1
	_stream_refresh = force or _stream_refresh or version != _stream_version
	_stream_version = version
	_stream_pending = true
	_stream_started_usec = Time.get_ticks_usec()
	_last_center_acre = center
	_last_center_radius = radius
	_stream_props.clear()
	_stream_flora.clear()
	_stream_retire.clear()
	var wanted := {}
	var acres: Array[Vector2i] = []
	for az in range(maxi(0, center.y - radius), mini(IsleTileMapScript.ACRES_Z, center.y + radius + 1)):
		for ax in range(maxi(0, center.x - radius), mini(IsleTileMapScript.ACRES_X, center.x + radius + 1)):
			acres.append(Vector2i(ax, az))
	# pop_back() submits the closest missing placements first, retaining overlap on reversals.
	acres.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.distance_squared_to(center) > b.distance_squared_to(center))
	for acre in acres:
		for pid: String in tile_map.placement_ids_in_acre(acre):
			wanted[pid] = true
			if _stream_refresh or not _prop_nodes.has(pid) or not is_instance_valid(_prop_nodes[pid]):
				_stream_props.append(pid)
		if catalog != null and (_stream_refresh or not _acre_flora_nodes.has(acre)):
			_stream_flora.append(acre)
	for pid: String in _prop_nodes:
		if not wanted.has(pid):
			_stream_retire.append(pid)


func request_camera_anchors(center: Vector2i) -> void:
	if not _stream_pending:
		_stream_started_usec = Time.get_ticks_usec()
	_anchor_scan = AnchorScan.new()
	_anchor_scan.center = center
	_anchor_scan.version = _camera_stream_version()


func _step_camera_anchors(deadline: int) -> void:
	if _anchor_scan.center != _camera_view_acre:
		_anchor_scan = null
		return
	if _anchor_scan.version != _camera_stream_version():
		request_camera_anchors(_camera_view_acre)
	var anchors := _scan_fauna_anchors(_anchor_scan, 1, false, deadline)
	if not anchors.is_empty():
		_anchor_scan = null
		camera_anchors_ready.emit(anchors)


func step_camera_stream(budget_usec: int = CAMERA_STREAM_BUDGET_USEC) -> bool:
	if not _stream_pending and _anchor_scan == null:
		return false
	var version := _stream_version if _stream_pending else _anchor_scan.version
	if tile_map == null or tile_map.get_instance_id() != version[0] or tile_map.reset_epoch != version[1]:
		_cancel_camera_stream()
		return false
	var start := Time.get_ticks_usec()
	var deadline := start + maxi(1, budget_usec)
	if _stream_pending:
		if _camera_stream_version() != _stream_version:
			_queue_prop_window(_last_center_acre, _last_center_radius, true)
		_drain_camera_stream(deadline)
	elif _anchor_scan != null:
		_step_camera_anchors(deadline)
	stream_last_slice_usec = Time.get_ticks_usec() - start
	stream_max_slice_usec = maxi(stream_max_slice_usec, stream_last_slice_usec)
	stream_total_slices += 1
	return true


func get_camera_stream_stats() -> Dictionary:
	return {
		"pending": _stream_pending or _anchor_scan != null, "placements": _stream_props.size(),
		"anchor_rows": _anchor_scan.rows if _anchor_scan != null else -1,
		"flora": _stream_flora.size(), "retiring": _stream_retire.size(),
		"age_usec": Time.get_ticks_usec() - _stream_started_usec if _stream_pending or _anchor_scan != null else 0,
		"last_usec": stream_last_slice_usec, "max_usec": stream_max_slice_usec,
		"slices": stream_total_slices, "retargets": stream_retargets,
	}


func _step_palm_mesh(variant_idx: int, deadline: int) -> bool:
	var cat := IsleCritter3DSculpt.resolve_catalog(catalog)
	var key := _tree_mesh_cache_key("island_palm", _current_season_id, false, variant_idx, cat)
	if IsleTree3D._mesh_cache.has(key):
		return true
	if _palm_ctx == null or key != _palm_key:
		_palm_ctx = IsleCritter3DSculpt.SculptCtx.new(cat)
		_palm_key = key
		_palm_part = 0
	var ramps := IsleTree3D._resolve_foliage_ramps("island_palm", _current_season_id, false)
	while _palm_part < IsleTree3D.PALM_PARTS:
		IsleTree3D.sculpt_palm_part(_palm_ctx, ramps.top, ramps.mid, ramps.deep, -1.0 if variant_idx == 1 else 1.0, _palm_part)
		_palm_part += 1
		if Time.get_ticks_usec() >= deadline:
			return false
	IsleTree3D._commit_tree(key, _palm_ctx)
	_palm_ctx = null
	return true


func _drain_camera_stream(deadline: int) -> void:
	while _stream_pending:
		if not _stream_props.is_empty():
			if deadline > 0:
				var p: Dictionary = tile_map.placements[_stream_props.back()]
				if p.get("kind") == "palm_tree":
					var seed_h := absi(int(p.cx) * 73856093 ^ int(p.cz) * 19349663)
					if not _step_palm_mesh((seed_h >> 2) % 2, deadline):
						break
			_sync_one_prop(_stream_props.pop_back())
		elif not _stream_flora.is_empty():
			_sync_flora_holder(_stream_flora.pop_back())
		elif not _stream_retire.is_empty():
			_remove_prop(_stream_retire.pop_back())
		else:
			_prune_flora_holders(_last_center_acre, _last_center_radius)
			if _stream_refresh:
				_rebuild_building_footprint_cache()
				if _mat_ground_ref != null:
					_sync_ground_tree_bases(_mat_ground_ref)
			_sync_outdoor_chemistry(_last_center_acre, _last_center_radius)
			_stream_refresh = false
			_stream_pending = false
		if deadline > 0 and Time.get_ticks_usec() >= deadline:
			break
	if _flora_batches_dirty:
		_flush_ambient_flora_multimeshes()


func _remove_prop(pid: String) -> void:
	var n := _prop_nodes.get(pid) as Node3D
	var prev_rect := Rect2i()
	var prev_lv := -1
	var was_bldg := false
	if is_instance_valid(n):
		was_bldg = IsleBuildingSitesScript.BUILDING_KIND_SET.has(String(n.get_meta("prop_kind", "")))
		if was_bldg and n.has_meta("bldg_rect"):
			prev_rect = n.get_meta("bldg_rect") as Rect2i
			prev_lv = int(n.get_meta("bldg_lv", -1))
		n.queue_free()
	_prop_nodes.erase(pid)
	_unregister_prop_hotlists(pid)
	if was_bldg and prev_rect.has_area() and not _refreshing_adj_buildings:
		if tile_map != null:
			tile_map.rebuild_rooftop_surfaces(_homes_ref)
		refresh_adjacent_buildings(prev_rect, prev_lv, pid)


func refresh_adjacent_buildings(anchor_rect: Rect2i, lv: int = -1, exclude_pid: String = "") -> int:
	## Localized hot-refresh for same-elevation buildings within <=2 tiles of a moved/added/removed building
	## so shared street plinths, seam shrubs, and party-wall eaves immediately update!
	if tile_map == null or not anchor_rect.has_area() or _refreshing_adj_buildings:
		return 0
	_refreshing_adj_buildings = true
	var refreshed := 0
	var search_rect := anchor_rect.grow_individual(2, 2, 2, 2)
	for nb_pid_k in tile_map.placements.keys():
		var nb_pid := String(nb_pid_k)
		if nb_pid == exclude_pid or not _prop_nodes.has(nb_pid):
			continue
		var nb_p: Variant = tile_map.placements[nb_pid]
		if not (nb_p is Dictionary):
			continue
		var nb_d := nb_p as Dictionary
		if not IsleBuildingSitesScript.BUILDING_KIND_SET.has(String(nb_d.get("kind", ""))):
			continue
		var nb_cx := int(nb_d.get("cx", 0))
		var nb_cz := int(nb_d.get("cz", 0))
		if lv >= 0 and tile_map.get_height(nb_cx, nb_cz) != lv:
			continue
		var nb_rect := Rect2i(nb_cx, nb_cz, maxi(1, int(nb_d.get("w", 1))), maxi(1, int(nb_d.get("h", 1))))
		if search_rect.intersects(nb_rect):
			_sync_one_prop(nb_pid)
			refreshed += 1
	if _voxel_blocks != null and is_instance_valid(_voxel_blocks):
		_voxel_blocks.rebuild_chunks_for_big_rect(anchor_rect, _homes_ref)
	_refreshing_adj_buildings = false
	return refreshed


func _resolve_home_for_placement(p: Dictionary) -> Dictionary:
	var pid := String(p.get("id", "")).strip_edges()
	var phid := String(p.get("home_id", "")).strip_edges()
	if _homes_ref == null:
		# Guest Visit mode (no local IsleHomesStore bound): ONLY bind primary main house to host's k.home!
		# Secondary player_house_* placements render purely from their public snapshot exterior fields.
		var is_primary := (pid in ["player_tent", "player_house_main", "player_tent_main"]) or (pid.is_empty() and (phid.is_empty() or phid == "home_clover"))
		if is_primary:
			return {"home_id": "home_clover", "is_hero": true, "home": _guest_hero_home_ref}
		return {"home_id": phid if not phid.is_empty() else pid, "is_hero": false, "home": null}
	if phid.is_empty() and _homes_ref.has_method("find_home_id_by_placement"):
		phid = String(_homes_ref.call("find_home_id_by_placement", pid)).strip_edges()
	if phid.is_empty():
		phid = "home_clover"
	var h_obj: Variant = null
	if _homes_ref.has_method("get_home") and _homes_ref.has_method("get_home_entry"):
		var hent: Dictionary = _homes_ref.call("get_home_entry", phid) as Dictionary
		var hpid := String(hent.get("placement_id", "")).strip_edges()
		if not hent.is_empty() and (hpid == pid or (phid == "home_clover" and hpid.is_empty())):
			h_obj = _homes_ref.call("get_home", phid)
	return {"home_id": phid, "home": h_obj, "is_hero": phid == "home_clover"}


func _resolve_player_house_blueprint(p: Dictionary) -> Dictionary:
	var h_info := _resolve_home_for_placement(p)
	var h_obj: Variant = h_info["home"]
	if h_obj != null and h_obj.has_method("get_effective_blueprint_readonly"):
		return (h_obj.call("get_effective_blueprint_readonly") as Dictionary).duplicate(true)
	if _homes_ref != null:
		var resolved := IsleHouseBlueprintScript._get_placement_blueprint(p, _homes_ref)
		if not resolved.is_empty():
			return resolved
	var bp_raw: Variant = p.get("blueprint", {})
	if bp_raw is Dictionary and not (bp_raw as Dictionary).is_empty():
		return IsleHouseBlueprintScript.normalize_blueprint(bp_raw as Dictionary)
	var hs := clampi(int(p.get("house_stage", 1)), 1, 7)
	var rc := String(p.get("roof_color", "terracotta"))
	var bp := IsleHouseBlueprintScript.default_blueprint_for_stage(hs, rc)
	if bp.get("exterior") is Dictionary:
		var ext_pub: Dictionary = bp["exterior"] as Dictionary
		var p_side := String(p.get("siding_style", "")).strip_edges()
		if not p_side.is_empty() and IsleHouseBlueprintScript.EXTERIOR_THEME_OPTIONS.has(p_side):
			ext_pub["theme"] = p_side
		var p_door := String(p.get("door_style", "")).strip_edges()
		if not p_door.is_empty():
			for dopt in IsleHouseBlueprintScript.DOOR_OPTIONS:
				if String(dopt.get("id", "")) == p_door:
					ext_pub["door_style"] = p_door
					break
	return bp


func _compute_prop_building_adjacency(p: Dictionary) -> Dictionary:
	var pk := String(p.get("kind", ""))
	if tile_map == null or not IsleBuildingSitesScript.BUILDING_KIND_SET.has(pk) or pk == "construction_site" or bool(p.get("on_plaza", false)):
		return {}
	var pid := String(p.get("id", ""))
	var cx := int(p.get("cx", 0))
	var cz := int(p.get("cz", 0))
	var w := maxi(1, int(p.get("w", 1)))
	var h := maxi(1, int(p.get("h", 1)))
	var bp := IsleHouseBlueprintScript._get_placement_blueprint(p, _homes_ref)
	return IsleHouseBlueprintScript.compute_building_adjacency(tile_map, pid, cx, cz, w, h, bp, _homes_ref)


func _build_shared_street_plinth(fw: int, fh: int, cx: int, cz: int, adj: Dictionary) -> MeshInstance3D:
	## Continuous low dressed-stone street terrace plinth (0.085~0.098m tall, non-blocking) fusing
	## clustered or street-fronting buildings into a cohesive stone quay/town street!
	if catalog == null or tile_map == null:
		return null
	var touch_l := bool(adj.get("touch_left", false))
	var touch_r := bool(adj.get("touch_right", false))
	var lv := tile_map.get_height(cx, cz)
	var front_ok := true
	for dx in range(fw):
		if tile_map.is_water_cell(cx + dx, cz + fh) or tile_map.get_height(cx + dx, cz + fh) != lv:
			front_ok = false
			break
	var x0 := -float(fw) if touch_l else (-float(fw) + 0.10)
	var x1 := float(fw) if touch_r else (float(fw) - 0.10)
	var z0 := -float(fh) + 0.14
	var z1 := (float(fh) + 1.38) if front_ok else (float(fh) - 0.04)
	var w_m := maxf(0.5, x1 - x0)
	var d_m := maxf(0.5, z1 - z0)
	var mx := (x0 + x1) * 0.5
	var mz := (z0 + z1) * 0.5

	var ctx := UgcProceduralAssetBuilder.BuildCtx.new(catalog)
	# Main continuous stone slab (sunk -0.10m into turf, top flush at +0.085m)
	ctx.add_box(Vector3(w_m, 0.185, d_m), Vector3(mx, -0.0075, mz), "stone_warm")
	# Beveled outer curb coping along open street/rear/side edges (top at +0.098m)
	ctx.add_box(Vector3(w_m, 0.10, 0.22), Vector3(mx, 0.048, z1 - 0.11), "stone_field")
	ctx.add_box(Vector3(w_m, 0.10, 0.20), Vector3(mx, 0.048, z0 + 0.10), "stone_field")
	if not touch_l and d_m > 0.50:
		ctx.add_box(Vector3(0.20, 0.10, d_m - 0.42), Vector3(x0 + 0.10, 0.048, mz), "stone_field")
	if not touch_r and d_m > 0.50:
		ctx.add_box(Vector3(0.20, 0.10, d_m - 0.42), Vector3(x1 - 0.10, 0.048, mz), "stone_field")
	if front_ok:
		var n_pavers := maxi(2, fw)
		var step_p := (w_m - 0.50) / float(n_pavers)
		for pi in range(n_pavers):
			var px_p := x0 + 0.25 + (float(pi) + 0.5) * step_p
			ctx.add_box(Vector3(maxf(0.45, step_p * 0.72), 0.016, 0.56), Vector3(px_p, 0.086, float(fh) + 0.52), "stone_field")

	var mi := MeshInstance3D.new()
	mi.name = "SharedStreetPlinth"
	mi.mesh = ctx.sts.palette.commit()
	mi.material_override = catalog.get_surface_material("palette", "warm", {}, false)
	return mi


func _build_eave_seam_joiner(fw: int, fh: int, cx: int, cz: int, front_wall_root_z: float, adj: Dictionary) -> Node3D:
	## Low stone planter + trimmed shrub cluster tucked 0.35m inside the south mouth of a ~0.9m
	## non-joined inter-building eave seam, spawned solely by the western building!
	if catalog == null:
		return null
	var ov_z: Array = adj.get("right_ov_z", []) as Array
	var ov_south_z := float(fh)
	if ov_z.size() >= 2:
		ov_south_z = (float(int(ov_z[1])) - (float(cz) + float(fh) * 0.5)) * IsleTileMapScript.TILE_SIZE_M
	var seam_x := float(fw)
	if bool(adj.get("connect_right", false)) and not bool(adj.get("right_nb_rowhouse", false)):
		seam_x += 0.26
	elif bool(adj.get("right_nb_rowhouse", false)) and not bool(adj.get("connect_right", false)):
		seam_x -= 0.26
	var seam_z := minf(ov_south_z - 0.35, front_wall_root_z - 0.35)
	var base_y := 0.085 if bool(adj.get("has_shared_plinth", false)) else 0.0

	var ctx := UgcProceduralAssetBuilder.BuildCtx.new(catalog)
	ctx.add_box(Vector3(0.62, 0.32, 0.68), Vector3(0.0, 0.16, 0.0), "stone_warm")
	ctx.add_box(Vector3(0.68, 0.08, 0.74), Vector3(0.0, 0.33, 0.0), "stone_field")
	ctx.add_box(Vector3(0.54, 0.05, 0.60), Vector3(0.0, 0.36, 0.0), "wood_dark")
	ctx.add_box(Vector3(0.58, 0.44, 0.62), Vector3(0.0, 0.56, 0.0), "roof_moss_green")
	ctx.add_box(Vector3(0.44, 0.22, 0.46), Vector3(0.0, 0.82, 0.0), "roof_moss_green")
	ctx.add_box(Vector3(0.14, 0.12, 0.14), Vector3(-0.14, 0.76, 0.22), "fabric_coral")
	ctx.add_box(Vector3(0.14, 0.12, 0.14), Vector3(0.14, 0.72, 0.24), "fabric_ochre")
	ctx.add_box(Vector3(0.13, 0.12, 0.13), Vector3(0.0, 0.94, 0.06), "wall_cream")

	var holder := Node3D.new()
	holder.name = "EaveSeamJoiner"
	holder.position = Vector3(seam_x, base_y, seam_z)
	var mi := MeshInstance3D.new()
	mi.mesh = ctx.sts.palette.commit()
	mi.material_override = catalog.get_surface_material("palette", "warm", {}, false)
	holder.add_child(mi)
	return holder


func _sync_one_prop(pid: String) -> void:
	var p: Dictionary = tile_map.placements[pid] as Dictionary
	var cx := int(p.get("cx", 0))
	var cz := int(p.get("cz", 0))
	var pk_now := String(p.get("kind", ""))
	if pk_now in ["bridge_furniture", "incline_furniture"]:
		_remove_prop(pid)
		return
	var hs_now := int(p.get("house_stage", 0))
	var rc_now := String(p.get("roof_color", ""))
	var bp_rev_now := int(p.get("blueprint_rev", 0))
	var home_bp_sig := ""
	if pk_now == "player_house":
		var hinfo_s := _resolve_home_for_placement(p)
		var h_obj_s: Variant = hinfo_s.get("home", null)
		var hid_s := String(hinfo_s.get("home_id", "")).strip_edges()
		if h_obj_s != null:
			var ren_s: Variant = h_obj_s.get("renovation")
			if ren_s != null:
				bp_rev_now = maxi(bp_rev_now, int(ren_s.get("blueprint_rev")))
			home_bp_sig = str(_resolve_player_house_blueprint(p).hash())
		if _homes_ref != null and not hid_s.is_empty() and _homes_ref.has_method("get_home_venue"):
			var vd_s: Dictionary = _homes_ref.call("get_home_venue", hid_s) as Dictionary
			var sm_s := String(vd_s.get("sign_mount", "none")).strip_edges()
			var sdid_s := String(vd_s.get("sign_design_id", "")).strip_edges()
			var d_rev_s := 0
			var d_hash_s := 0
			if not sdid_s.is_empty() and _designs_ref != null and _designs_ref.has_method("get_slot_by_id"):
				var dsl_s: Dictionary = _designs_ref.call("get_slot_by_id", sdid_s) as Dictionary
				if not dsl_s.is_empty():
					d_rev_s = int(dsl_s.get("rev", 1))
					d_hash_s = String(dsl_s.get("px", "")).hash()
			home_bp_sig += "|v:%s:%s:%d:%d" % [sm_s, sdid_s, d_rev_s, d_hash_s]
	elif IsleHouseBlueprintScript.STREET_FACADE_KINDS.has(pk_now):
		home_bp_sig = JSON.stringify(IsleHouseBlueprintScript.get_street_facade_config(tile_map, p))
	var uc_now := 1 if bool(p.get("under_construction", false)) else 0
	var hs_style_now := int(p.get("house_style_idx", p.get("style_idx", 0)))
	var on_plaza_now := 1 if bool(p.get("on_plaza", false)) else 0
	var adj_now := _compute_prop_building_adjacency(p)
	var adj_sig := String(adj_now.get("sig", ""))
	var bp_sig := "%d|%d|%d|%d|%d|%d|%d|%d|%s|%s" % [bp_rev_now, uc_now, cx, cz, int(p.get("w", 1)), int(p.get("h", 1)), hs_style_now, on_plaza_now, adj_sig, home_bp_sig]
	var cs_vis := String((_villagers_ref.get("campsite") as Dictionary).get("visitor_id", "")) if (pk_now == "campsite" and _villagers_ref != null) else ""
	var m_d: Dictionary = p.get("meta", {}) as Dictionary if (p.get("meta") is Dictionary) else {}
	var pl_d: Dictionary = m_d.get("planted", {}) as Dictionary if (m_d.get("planted") is Dictionary) else {}
	var m7_sig := "%s|%s|%d|%d|%d|%d|%d|%s|%d|%d|%d|%d|%d|%s|%d|%d|%d|%s|%s|%s|%s|%s" % [
		String(p.get("item_id", "")),
		String(p.get("fruit_id", "")),
		int(m_d.get("stage", 3)),
		1 if bool(m_d.get("watered_today", false)) else 0,
		1 if bool(m_d.get("watered", false)) else 0,
		int(m_d.get("yield_count", 1)),
		1 if bool(m_d.get("gold_primed", false)) else 0,
		String(m_d.get("produce_id", "")),
		int(p.get("rot", 0)),
		cx,
		cz,
		int(p.get("w", 1)),
		int(p.get("h", 1)),
		String(p.get("variant", "")),
		1 if bool(m_d.get("wilted", false)) else 0,
		1 if bool(m_d.get("lush", false)) else 0,
		1 if bool(m_d.get("mulched", false)) else 0,
		String(pl_d.get("item_id", "")),
		String(m_d.get("crop_type", "")),
		String(m_d.get("species", "")),
		String(m_d.get("color", "")),
		_compute_extra_prop_meta_sig(m_d),
	]
	if pk_now == "fence":
		m7_sig += str(Landscape.connections(tile_map, Vector2i(cx, cz), p.item_id), m_d.get("gate_mode", ""), _current_season_id)
	if p.has("growth_stage"):
		m7_sig += str(p.growth_stage, _current_season_id)
	if m_d.has("host_pid"):
		m7_sig += str(m_d, tile_map.placements.get(m_d.host_pid, {}).get("rot", 0))
	if m_d.has("design_id") and _designs_ref != null:
		m7_sig += str(_designs_ref.get_slot_by_id(m_d.design_id).hash())
	var need_spawn := (not _prop_nodes.has(pid)) or (not is_instance_valid(_prop_nodes[pid]))
	var prev_bldg_rect := Rect2i()
	var prev_bldg_lv := -1
	if not need_spawn:
		var cur_n: Node3D = _prop_nodes[pid] as Node3D
		if String(cur_n.get_meta("prop_kind", "")) != pk_now or int(cur_n.get_meta("house_stage", 0)) != hs_now or String(cur_n.get_meta("roof_color", "")) != rc_now or String(cur_n.get_meta("bp_sig", "")) != bp_sig or String(cur_n.get_meta("cs_vis", "")) != cs_vis or String(cur_n.get_meta("m7_visual_sig", "")) != m7_sig:
			if cur_n.has_meta("bldg_rect"):
				prev_bldg_rect = cur_n.get_meta("bldg_rect") as Rect2i
				prev_bldg_lv = int(cur_n.get_meta("bldg_lv", -1))
			cur_n.visible = false
			if cur_n.get_parent() != null:
				cur_n.get_parent().remove_child(cur_n)
			cur_n.queue_free()
			_prop_nodes.erase(pid)
			_unregister_prop_hotlists(pid)
			need_spawn = true
	if need_spawn:
		var node := _spawn_prop_node(p)
		if node != null:
			if p.has("growth_stage"):
				node.scale *= float([0.35, 0.58, 0.80, 1.0][clampi(int(p.growth_stage), 1, 4) - 1])
			node.set_meta("placement_id", pid)
			node.set_meta("prop_kind", pk_now)
			node.set_meta("house_stage", hs_now)
			node.set_meta("roof_color", rc_now)
			node.set_meta("bp_sig", bp_sig)
			node.set_meta("cs_vis", cs_vis)
			node.set_meta("m7_visual_sig", m7_sig)
			var is_bldg_now := IsleBuildingSitesScript.BUILDING_KIND_SET.has(pk_now)
			var cur_bldg_rect := Rect2i(cx, cz, maxi(1, int(p.get("w", 1))), maxi(1, int(p.get("h", 1))))
			var cur_bldg_lv := tile_map.get_height(cx, cz)
			if is_bldg_now:
				node.set_meta("bldg_rect", cur_bldg_rect)
				node.set_meta("bldg_lv", cur_bldg_lv)
			if not hidden_edit_pid.is_empty() and pid == hidden_edit_pid:
				node.visible = false
			_props_root.add_child(node)
			_prop_nodes[pid] = node
			_register_prop_hotlists(pid, node)
			_register_subtree_outdoor_lights(node, pid)
			if is_bldg_now and not _refreshing_adj_buildings:
				if pk_now == "player_house" and tile_map != null:
					tile_map.rebuild_rooftop_surfaces(_homes_ref)
				if prev_bldg_rect.has_area() and (prev_bldg_rect != cur_bldg_rect or prev_bldg_lv != cur_bldg_lv):
					refresh_adjacent_buildings(prev_bldg_rect, prev_bldg_lv, pid)
				refresh_adjacent_buildings(cur_bldg_rect, cur_bldg_lv, pid)
	else:
		var keep_n: Node3D = _prop_nodes[pid] as Node3D
		if not hidden_edit_pid.is_empty() and pid == hidden_edit_pid:
			keep_n.visible = false
		if pk_now == "fruit_tree" or pk_now == "palm_tree" or (pk_now == "tree" and String(p.get("subtype", "")) == "fruit"):
			var fc_node := keep_n.find_child("FruitCluster", true, false)
			if fc_node != null:
				fc_node.visible = int(p.get("fruit_count", 3)) > 0


func _sync_outdoor_chemistry(eff_acre: Vector2i, eff_radius: int) -> void:
	if (_context_chemistry == null or not is_instance_valid(_context_chemistry)) and not tile_map.placements.is_empty():
		_context_chemistry = ContextChemistryScript.new()
		_context_chemistry.name = "IsleContextChemistry"
		add_child(_context_chemistry)
		_context_chemistry.set_process(not _desktop_pet_paused)
		_last_chemistry_sig = ""
	if _context_chemistry != null and is_instance_valid(_context_chemistry):
		var chem_sig := "%d|%d|%d|%d|%d|%d|%d" % [
			tile_map.get_instance_id(),
			eff_acre.x,
			eff_acre.y,
			eff_radius,
			tile_map.terrain_revision,
			tile_map.nav_revision,
			tile_map.placement_revision,
		]
		chem_sig += str(raining)
		if chem_sig != _last_chemistry_sig:
			_last_chemistry_sig = chem_sig
			_context_chemistry.rebuild_for_isle_outdoor(tile_map, _building_footprints, catalog, db, eff_acre, eff_radius, raining)


func _register_prop_hotlists(pid: String, node: Node3D) -> void:
	if node == null:
		return
	if node.has_meta("critter_2d_billboard"):
		_billboard_props[pid] = node
	if node.has_meta("live_sea_3d"):
		var ls := node.get_meta("live_sea_3d") as Node3D
		if ls != null:
			_animated_sea_props[pid] = ls
	if node.has_meta("live_bug_3d"):
		var lb := node.get_meta("live_bug_3d") as Node3D
		if lb != null:
			var b_kind := String(lb.get_meta("critter_kind", "beetle"))
			_animated_bug_props[pid] = {"node": lb, "is_fly": b_kind in ["butterfly", "dragonfly", "bee", "firefly"]}
	if node.has_meta("_outdoor_habitat_anim"):
		var hrec: Variant = node.get_meta("_outdoor_habitat_anim")
		if hrec is Dictionary:
			_animated_habitat_props[pid] = hrec
	if node.has_meta("_outdoor_creel_anim"):
		var crec: Variant = node.get_meta("_outdoor_creel_anim")
		if crec is Dictionary:
			_animated_creel_props[pid] = crec
	if node.has_meta("_venue_bldg_rec"):
		var vrec_v: Variant = node.get_meta("_venue_bldg_rec")
		if vrec_v is Dictionary:
			var vrec := vrec_v as Dictionary
			_venue_building_nodes[pid] = {
				"home_id": String(vrec.get("home_id", "")),
				"bldg": vrec.get("bldg", null),
				"last_lit": -1,
				"last_damp_q": -1,
			}
			sync_venue_and_stall_lamps_now()
	if node.has_meta("_stall_lamp_rec"):
		var srec_v: Variant = node.get_meta("_stall_lamp_rec")
		if srec_v is Dictionary:
			var srec := srec_v as Dictionary
			_stall_lamp_nodes[pid] = {
				"node": node,
				"lamp": srec.get("lamp", null),
				"manager_cid": String(srec.get("manager_cid", "")).strip_edges(),
				"last_lit": -1,
				"last_damp_q": -1,
			}
			sync_venue_and_stall_lamps_now()


func _unregister_prop_hotlists(pid: String) -> void:
	_billboard_props.erase(pid)
	_animated_sea_props.erase(pid)
	_animated_bug_props.erase(pid)
	_animated_habitat_props.erase(pid)
	_animated_creel_props.erase(pid)
	_venue_building_nodes.erase(pid)
	_stall_lamp_nodes.erase(pid)


func set_cleared_ambient_flora(cleared_map: Dictionary, _rev: int) -> void:
	# The caller mutates the dictionary in place. Snapshot the cleared cells per acre,
	# including removals when restoring a save or returning from a tour.
	_cleared_ambient_flora_ref = cleared_map
	_cleared_flora_by_acre.clear()
	for cell_idx: int in cleared_map:
		var acre := IsleTileMapScript.cell_to_acre(cell_idx % IsleTileMapScript.WIDTH, cell_idx / IsleTileMapScript.WIDTH)
		if not _cleared_flora_by_acre.has(acre):
			_cleared_flora_by_acre[acre] = {}
		_cleared_flora_by_acre[acre][cell_idx] = true


static func _ambient_flora_harvest_info(flora_id: String, variant: String) -> Dictionary:
	match flora_id:
		"env_tall_grass_tuft":
			return {"harvest_item_id": "weed_clump", "label": "铲除草丛"}
		"env_waterside_reeds":
			return {"harvest_item_id": "weed_clump", "label": "铲除水草"}
		"env_wildflower_patch":
			var wf_iid := "flower_cosmos_white"
			if variant == "lavender_field":
				wf_iid = "flower_hyacinth_purple"
			elif variant == "coral_poppies":
				wf_iid = "flower_windflower_red"
			return {"harvest_item_id": wf_iid, "label": "铲除野花"}
		"env_bush_hydrangea":
			var bh_iid := "flower_hyacinth_blue"
			if variant == "pink_hydrangea":
				bh_iid = "flower_mum_pink"
			elif variant == "lavender_hydrangea":
				bh_iid = "flower_hyacinth_purple"
			elif variant == "cream_hydrangea":
				bh_iid = "flower_cosmos_white"
			return {"harvest_item_id": bh_iid, "label": "铲除花丛"}
		_:
			return {"harvest_item_id": "weed_clump", "label": "铲除草丛"}


static func collect_acre_ambient_flora(
	tile_map_ref: IsleTileMapScript,
	ax: int,
	az: int,
	season_id: String,
	cleared_cells: Dictionary = {}
) -> Dictionary:
	## Zero-shift deterministic acre query for ambient flora props.
	## Increments `placed` BEFORE checking `cleared_cells` or ground placements so clearing one tuft
	## or digging a hole on it NEVER shifts the placed < 14 quota to pop a brand-new tuft elsewhere!
	var out: Dictionary = {}
	if tile_map_ref == null:
		return out
	var x0 := ax * IsleTileMapScript.ACRE_SIZE
	var z0 := az * IsleTileMapScript.ACRE_SIZE
	var placed := 0
	var is_lk_flora := tile_map_ref.is_lake()
	for cz in range(z0, mini(IsleTileMapScript.HEIGHT, z0 + IsleTileMapScript.ACRE_SIZE)):
		if placed >= 14:
			break
		for cx in range(x0, mini(IsleTileMapScript.WIDTH, x0 + IsleTileMapScript.ACRE_SIZE)):
			if placed >= 14:
				break
			var h := absi((cx * 92821) ^ (cz * 68917) ^ 1337)
			# Keep placement order and quota intact. Only candidates need terrain and neighbor queries.
			var reed := h % (3 if is_lk_flora else 5) == 0
			var bush := h % 9 == 0
			var flowers := h % (39 if is_lk_flora else 47) == 0
			var grass := h % (53 if is_lk_flora else 67) == 0
			if not (reed or bush or flowers or grass):
				continue
			var cg := tile_map_ref.get_ground(cx, cz)
			if cg != IsleTileMapScript.Ground.GRASS and not (is_lk_flora and cg == IsleTileMapScript.Ground.ROCK_SHORE):
				continue
			if tile_map_ref.get_path(cx, cz) != IsleTileMapScript.PathKind.NONE:
				continue
			if tile_map_ref.is_cell_blocked_by_placement(cx, cz) or tile_map_ref.is_gatehouse_cell(cx, cz):
				continue
			var near_water := false
			var near_cliff := false
			var cur_h := tile_map_ref.get_height(cx, cz)
			for d4: Vector2i in _DIRS_4:
				var nx_w: int = cx + d4.x
				var nz_w: int = cz + d4.y
				if not tile_map_ref.in_bounds(nx_w, nz_w):
					continue
				var ng := tile_map_ref.get_ground(nx_w, nz_w)
				if cur_h <= 1 and (ng == IsleTileMapScript.Ground.RIVER or ng == IsleTileMapScript.Ground.POND or (is_lk_flora and ng == IsleTileMapScript.Ground.SEA)):
					near_water = true
				if tile_map_ref.get_height(nx_w, nz_w) > cur_h:
					near_cliff = true
			var flora_id := ""
			var variant := "default"
			var pos := Vector3.ZERO
			var sc := Vector3.ONE
			if near_water and reed:
				flora_id = "env_waterside_reeds"
				pos = tile_map_ref.cell_center_world(cx, cz) + Vector3(float((h % 7) - 3) * 0.14, 0.0, float(((h / 7) % 7) - 3) * 0.14)
				sc = Vector3.ONE * (1.14 if is_lk_flora else 1.06)
			elif cg == IsleTileMapScript.Ground.GRASS and near_cliff and bush:
				flora_id = "env_bush_hydrangea"
				var h_vars := ["default", "pink_hydrangea", "lavender_hydrangea", "cream_hydrangea"]
				variant = String(h_vars[h % h_vars.size()])
				pos = tile_map_ref.cell_center_world(cx, cz) + Vector3(float((h % 5) - 2) * 0.10, 0.0, float(((h / 5) % 5) - 2) * 0.10)
				sc = Vector3.ONE * 0.72
			elif cg == IsleTileMapScript.Ground.GRASS and flowers:
				flora_id = "env_wildflower_patch"
				variant = "default" if (h % 3 == 0) else ("lavender_field" if (h % 3 == 1) else "coral_poppies")
				pos = tile_map_ref.cell_center_world(cx, cz) + Vector3(float((h % 5) - 2) * 0.16, 0.0, float(((h / 5) % 5) - 2) * 0.16)
				sc = Vector3.ONE * 1.04
			elif cg == IsleTileMapScript.Ground.GRASS and grass:
				flora_id = "env_tall_grass_tuft"
				variant = "golden_wheat" if (season_id == "autumn" and (h % 3 == 0)) else "default"
				pos = tile_map_ref.cell_center_world(cx, cz) + Vector3(float((h % 5) - 2) * 0.14, 0.0, float(((h / 5) % 5) - 2) * 0.14)
				sc = Vector3.ONE * 0.96
			if flora_id.is_empty():
				continue
			placed += 1
			var cell_idx := cx + cz * IsleTileMapScript.WIDTH
			if cleared_cells.has(cell_idx):
				continue
			if not tile_map_ref.get_any_placement_at(cx, cz).is_empty():
				continue
			var hinfo := _ambient_flora_harvest_info(flora_id, variant)
			out[cell_idx] = {
				"flora_id": flora_id,
				"variant": variant,
				"pos": pos,
				"rot_deg": float(h % 360),
				"scale": sc,
				"harvest_item_id": String(hinfo["harvest_item_id"]),
				"label": String(hinfo["label"]),
				"cell": Vector2i(cx, cz),
			}
	return out


static func query_ambient_flora_at_cell(
	tile_map_ref: IsleTileMapScript,
	cx: int,
	cz: int,
	season_id: String,
	cleared_cells: Dictionary = {}
) -> Dictionary:
	if tile_map_ref == null or not tile_map_ref.in_bounds(cx, cz):
		return {}
	if tile_map_ref.is_harbor_bay():
		return {}
	var acre := IsleTileMapScript.cell_to_acre(cx, cz)
	var flora_map := collect_acre_ambient_flora(tile_map_ref, acre.x, acre.y, season_id, cleared_cells)
	var cell_idx := cx + cz * IsleTileMapScript.WIDTH
	return flora_map.get(cell_idx, {}) as Dictionary


func _sync_flora_holder(key: Vector2i) -> void:
	var ax := key.x
	var az := key.y
	# Both acre revisions include a one-cell border for cliff and water neighbors.
	var i := az * IsleTileMapScript.ACRES_X + ax
	var flora_rev_sig := [
		tile_map.get_instance_id(), tile_map.reset_epoch, tile_map.placement_index_epoch,
		tile_map._acre_nav_revs[i], tile_map._acre_sem_revs[i],
		_current_season_id, _cleared_flora_by_acre.get(key, {}),
	]
	if _acre_flora_nodes.has(key) and is_instance_valid(_acre_flora_nodes[key]):
		var ex_h := _acre_flora_nodes[key] as Node3D
		if ex_h.get_meta("flora_sig") == flora_rev_sig:
			return
		ex_h.queue_free()
		_acre_flora_nodes.erase(key)
	var holder := Node3D.new()
	holder.name = "FloraAcre_%d_%d" % [ax, az]
	holder.set_meta("flora_sig", flora_rev_sig)
	var flora_entries := collect_acre_ambient_flora(tile_map, ax, az, _current_season_id, _cleared_ambient_flora_ref)
	holder.set_meta("flora_entries", flora_entries)
	_flora_root.add_child(holder)
	_acre_flora_nodes[key] = holder
	_flora_batches_dirty = true


func _prune_flora_holders(center: Vector2i, radius: int) -> void:
	var stale: Array = []
	for ak: Vector2i in _acre_flora_nodes:
		if absi(ak.x - center.x) > radius or absi(ak.y - center.y) > radius:
			stale.append(ak)
	if stale.is_empty():
		return
	for ak in stale:
		var fn: Node3D = _acre_flora_nodes[ak] as Node3D
		if fn != null and is_instance_valid(fn):
			fn.queue_free()
		_acre_flora_nodes.erase(ak)
	_flora_batches_dirty = true


func play_tree_shake(pid: String) -> void:
	_shake_anims[pid] = 0.42


static func _strip_physics_bodies_recursive(node: Node) -> void:
	if node == null:
		return
	for ch in node.get_children():
		if ch is StaticBody3D or ch is Area3D or ch is CollisionShape3D:
			ch.queue_free()
		else:
			_strip_physics_bodies_recursive(ch)


func play_tree_fall(pid: String, fall_dir_xz: Vector2 = Vector2(1.0, 0.25)) -> bool:
	## Detaches the live 3D tree visual before stump replacement and topples it cleanly onto the grass
	## with accelerating gravity tilt, landing impact dust/wood puffs, and cozy shrink-pop finish!
	if _fx_root == null or not _prop_nodes.has(pid):
		return false
	var tree_n := _prop_nodes[pid] as Node3D
	_prop_nodes.erase(pid)
	_shake_anims.erase(pid)
	if tree_n == null or not is_instance_valid(tree_n):
		return false
	if DisplayServer.get_name() == "headless":
		tree_n.queue_free()
		return true
	var base_pos := tree_n.position
	var orig_rot_y := tree_n.rotation.y
	if tree_n.get_parent() != null:
		tree_n.get_parent().remove_child(tree_n)
	_strip_physics_bodies_recursive(tree_n)
	var dir2 := fall_dir_xz.normalized() if fall_dir_xz.length_squared() > 0.001 else Vector2(1.0, 0.22).normalized()
	var fall_yaw := atan2(dir2.x, dir2.y)
	var yaw_piv := Node3D.new()
	yaw_piv.name = "FallingTree_%s" % pid
	yaw_piv.position = base_pos + Vector3(0.0, 0.24, 0.0)
	yaw_piv.rotation.y = fall_yaw
	var tilt_piv := Node3D.new()
	yaw_piv.add_child(tilt_piv)
	tree_n.position = Vector3(0.0, -0.24, 0.0)
	tree_n.rotation = Vector3(0.0, orig_rot_y - fall_yaw, 0.0)
	tilt_piv.add_child(tree_n)
	_fx_root.add_child(yaw_piv)
	_tree_fall_anims.append({
		"yaw_piv": yaw_piv,
		"tilt_piv": tilt_piv,
		"dir_xz": dir2,
		"base_pos": base_pos,
		"t": 0.0,
		"dur": 0.94,
		"landed": false,
	})
	return true


func show_home_ghost(cell: Vector2i, bp: Dictionary, valid: bool, ignore_pid: String = "") -> void:
	if bool(bp.get("is_tent", false)):
		show_tent_ghost(cell, valid)
		return
	var fw := maxi(1, int(bp.get("footprint_w", 3)))
	var fh := maxi(1, int(bp.get("footprint_h", 3)))
	var adj := IsleHouseBlueprintScript.compute_building_adjacency(tile_map, ignore_pid, cell.x, cell.y, fw, fh, bp, _homes_ref) if tile_map != null else {}
	var next_sig := "%s|%s" % [JSON.stringify(bp), String(adj.get("sig", ""))]
	if is_instance_valid(_home_ghost) and _home_ghost_sig != next_sig:
		_home_ghost.queue_free()
		_home_ghost = null
	if not is_instance_valid(_home_ghost):
		_home_ghost = IsleHouseBlueprintScript.build_exterior_preview_node(bp, catalog, adj)
		_home_ghost_sig = next_sig
		for obj in _home_ghost.find_children("*", "CollisionObject3D", true, false):
			obj.collision_layer = 0
			obj.collision_mask = 0
		var base := _make_box_mesh(Vector3(float(fw) * 2.0, 0.1, float(fh) * 2.0), Color("#A4D687"), true, true)
		base.name = "Footprint"
		base.position.y = 0.12
		_home_ghost.add_child(base)
		add_child(_home_ghost)
	var gh_xz := IsleTileMapScript.cell_center_xz(cell.x, cell.y)
	var gh_y := IsleTileMapScript.tier_y(tile_map.get_height(cell.x, cell.y))
	_home_ghost.position = Vector3(gh_xz.x + float(fw - 1), gh_y, gh_xz.y + float(fh - 1))
	var mat := _home_ghost.get_node("Footprint").material_override as StandardMaterial3D
	mat.albedo_color = Color("#A4D687") if valid else Color("#E86D59")


func hide_home_ghost() -> void:
	if is_instance_valid(_home_ghost):
		_home_ghost.queue_free()
		_home_ghost = null
	_home_ghost_sig = ""


func show_tent_ghost(cell: Vector2i, is_valid: bool) -> void:
	if tile_map == null:
		return
	if _ghost_node == null or not is_instance_valid(_ghost_node):
		_ghost_node = Node3D.new()
		_ghost_node.name = "TentGhost"
		add_child(_ghost_node)
		var footprint := _make_box_mesh(Vector3(5.85, 0.08, 5.85), Color(0.46, 0.88, 0.58, 0.72), true, true)
		footprint.name = "Footprint"
		footprint.position = Vector3(0.0, 0.14, 0.0)
		if footprint.material_override is StandardMaterial3D:
			(footprint.material_override as StandardMaterial3D).transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			(footprint.material_override as StandardMaterial3D).render_priority = 2
		_ghost_node.add_child(footprint)
		var door_mat := _make_box_mesh(Vector3(1.75, 0.08, 1.45), Color(0.96, 0.88, 0.52, 0.82), true, true)
		door_mat.name = "DoorMarker"
		door_mat.position = Vector3(0.0, 0.16, 3.65)
		if door_mat.material_override is StandardMaterial3D:
			(door_mat.material_override as StandardMaterial3D).transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			(door_mat.material_override as StandardMaterial3D).render_priority = 3
		_ghost_node.add_child(door_mat)
		var tent := _instantiate_catalog_block("prop_camp_tent", "default", true)
		if tent != null:
			tent.scale = Vector3.ONE * WORLD_TENT_SCALE
			_ghost_node.add_child(tent)
		else:
			_build_tent_pavilion(_ghost_node, WORLD_TENT_SCALE, "default", false)
	_ghost_node.visible = true
	var cx_w := IsleTileMapScript.ORIGIN_X + (float(cell.x) + 1.5) * IsleTileMapScript.TILE_SIZE_M
	var cz_w := IsleTileMapScript.ORIGIN_Z + (float(cell.y) + 1.5) * IsleTileMapScript.TILE_SIZE_M
	var y_w := tile_map.world_surface_y(cx_w, cz_w)
	_ghost_node.position = Vector3(cx_w, y_w, cz_w)
	var fp := _ghost_node.get_node_or_null("Footprint") as MeshInstance3D
	if fp != null and fp.material_override is StandardMaterial3D:
		(fp.material_override as StandardMaterial3D).albedo_color = Color(0.46, 0.88, 0.58, 0.70) if is_valid else Color(0.92, 0.42, 0.34, 0.72)
	var dm := _ghost_node.get_node_or_null("DoorMarker") as MeshInstance3D
	if dm != null and dm.material_override is StandardMaterial3D:
		(dm.material_override as StandardMaterial3D).albedo_color = Color(0.96, 0.88, 0.56, 0.78) if is_valid else Color(0.92, 0.42, 0.34, 0.58)


func hide_tent_ghost() -> void:
	if _ghost_node != null and is_instance_valid(_ghost_node):
		_ghost_node.visible = false


func _mount_street_crown(piv: Node3D, spec: Dictionary, crown_id: String, is_preview: bool = false, default_sc: float = 1.08, bldg_node: Node3D = null) -> void:
	var opt := IsleHouseBlueprintScript.get_crown_option(crown_id)
	var crn_blk := String(opt.get("block", ""))
	var crn_var := String(opt.get("var", "default"))
	if crn_blk.is_empty():
		return
	var rt := String(spec.get("roof_type", "gable"))
	if crn_blk == "roof_dormer_gable" and rt in ["shed", "flat_parapet", "hip_pavilion", "dome_kasbah"]:
		crn_blk = "roof_weathervane_spire"
		crn_var = "verdigris_teal"
	var crn_sc := default_sc if crn_blk == "chimney_stone" else (0.94 if crn_blk == "roof_dormer_gable" else (1.0 if crn_blk == "roof_skylight_glass" else 1.12))
	var crn_p := OutdoorBuildingBuilder.compute_crown_placement(spec, crn_blk, crn_sc)
	var mount_parent := _get_crown_mount_target(piv, bldg_node)
	var crn_pos: Vector3 = _crown_local_pos(mount_parent, piv, bldg_node, crn_p["pos"] as Vector3)
	var crn_rot_y: float = float(crn_p["rot_y"])
	var crn_px: float = float(crn_p.get("pitch_x_deg", 0.0))
	var crn_rz: float = float(crn_p.get("rot_z_deg", 0.0))
	if crn_blk == "roof_skylight_glass":
		var sky := IsleHouseBlueprintScript.build_skylight_glass_node(catalog, false)
		sky.position = crn_pos
		sky.rotation_degrees = Vector3(crn_px, crn_rot_y, crn_rz)
		sky.scale = Vector3.ONE * crn_sc
		mount_parent.add_child(sky)
	else:
		var inst := _add_catalog_piece(mount_parent, crn_blk, crn_pos, crn_rot_y, Vector3.ONE * crn_sc, crn_var, is_preview)
		if inst != null and (absf(crn_px) > 0.01 or absf(crn_rz) > 0.01):
			inst.rotation_degrees = Vector3(crn_px, crn_rot_y, crn_rz)
		if crn_blk == "chimney_stone" and not is_preview:
			_attach_chimney_smoke(mount_parent, crn_pos, crn_sc)


func _mount_street_awning(
	piv: Node3D,
	awning_id: String,
	door_x: float,
	plinth_h: float,
	fz: float,
	cafe_y: float,
	cafe_sx: float,
	cafe_sz: float,
	porch_sx: float,
	is_preview: bool = false
) -> Dictionary:
	var opt := IsleHouseBlueprintScript.get_awning_option(awning_id)
	var blk := String(opt.get("block", ""))
	var v_s := String(opt.get("var", "default"))
	if blk.is_empty():
		return {"block": "", "porch_sx": 0.0}
	if blk == "awning_striped_cafe_3m":
		_add_catalog_piece(piv, blk, Vector3(door_x, cafe_y, fz + 0.04), 0.0, Vector3(cafe_sx, 1.00, cafe_sz), v_s, is_preview)
	else:
		_add_catalog_piece(piv, blk, Vector3(door_x, plinth_h, fz + 0.03), 0.0, Vector3(porch_sx, 0.98, 1.00), v_s, is_preview)
	return {"block": blk, "porch_sx": porch_sx}


func _populate_villager_house_visual(
	vh_piv: Node3D,
	st: Dictionary,
	bldg_id: String,
	on_plaza_vh: bool,
	is_ghost_preview: bool = false,
	adj_ctx: Dictionary = {},
	facade_cfg: Dictionary = {}
) -> void:
	var connect_l := (not on_plaza_vh) and bool(adj_ctx.get("connect_left", false))
	var connect_r := (not on_plaza_vh) and bool(adj_ctx.get("connect_right", false))
	var base_w := 3.76 if on_plaza_vh else 5.24
	var span := IsleHouseBlueprintScript.resolve_street_building_span(base_w, 6.0, connect_l, connect_r) if not on_plaza_vh else {"width_m": base_w, "offset_x": 0.0}
	var eff_theme := String(facade_cfg.get("theme", st.get("theme", "timber_cream"))) if (not on_plaza_vh and not facade_cfg.is_empty()) else String(st.get("theme", "timber_cream"))
	var eff_roof_type := String(facade_cfg.get("roof_type", st.get("roof_type", "gable"))) if (not on_plaza_vh and not facade_cfg.is_empty()) else String(st.get("roof_type", "gable"))
	var eff_roof_ramp := String(st.get("roof_ramp", "roof_terracotta"))
	if not on_plaza_vh and not facade_cfg.is_empty():
		var rc_k := String(facade_cfg.get("roof_color", ""))
		if IsleHouseBlueprintScript.ROOF_COLOR_TO_RAMP.has(rc_k):
			eff_roof_ramp = String(IsleHouseBlueprintScript.ROOF_COLOR_TO_RAMP[rc_k])
	var v_spec := {
		"id": bldg_id,
		"pos": [0.0, 0.0, 0.0],
		"width_m": float(span["width_m"]),
		"depth_m": 3.60 if on_plaza_vh else 3.80,
		"floors": 1,
		"floor_height_m": 4.00,
		"plinth_height_m": 0.68,
		"roof_type": eff_roof_type,
		"roof_height_m": 2.25,
		"wing_mode": "none",
		"recessed_porch": false,
		"theme": eff_theme,
		"roof_ramp": eff_roof_ramp,
		"skip_facade_windows": true,
		"connect_left": connect_l,
		"connect_right": connect_r,
	}
	var vh_bldg := OutdoorBuildingBuilder.build_building_node(v_spec, catalog, false, is_ghost_preview)
	vh_piv.add_child(vh_bldg)
	_register_building_roof_group(vh_bldg, is_ghost_preview)
	var fz := OutdoorBuildingBuilder.compute_front_wall_local_z(v_spec, 0)
	var door_bid := String(st.get("door", "door_oak_entry"))
	var is_fr := (door_bid == "door_double_glass_french")
	var door_sc := 0.90 if is_fr else 1.00
	var door_hw := (1.34 * door_sc) if is_fr else (0.983 * door_sc)
	_add_catalog_piece(vh_piv, door_bid, Vector3(0.0, 0.68, fz), 0.0, Vector3.ONE * door_sc, String(st.get("door_var", "default")), is_ghost_preview)
	_add_catalog_piece(vh_piv, "stone_steps_2m", Vector3(0.0, 0.0, fz + 0.56), 0.0, Vector3(0.92, 0.70, 0.54), "default", is_ghost_preview)
	if not on_plaza_vh and not facade_cfg.is_empty():
		var awn_id := String(facade_cfg.get("awning_style", "none"))
		var awn_sx := clampf((door_hw * 2.02) / 3.24, 0.64, 0.84)
		var p_sx := 0.92 if is_fr else 0.86
		var awn_res := _mount_street_awning(vh_piv, awn_id, 0.0, 0.68, fz, 3.52, awn_sx, 1.00, p_sx, is_ghost_preview)
		if String(awn_res["block"]) == "porch_awning_2m":
			door_hw = maxf(door_hw, 1.334 * p_sx + 0.03)
	else:
		var awn := String(st.get("awning", ""))
		if not awn.is_empty():
			if awn == "awning_striped_cafe_3m":
				var awn_sx := clampf((door_hw * 2.02) / 3.24, 0.64, 0.84)
				_add_catalog_piece(vh_piv, awn, Vector3(0.0, 3.52, fz + 0.03), 0.0, Vector3(awn_sx, 0.98, 1.00), String(st.get("awning_var", "default")), is_ghost_preview)
			else:
				var p_sx := 0.92 if is_fr else 0.86
				door_hw = maxf(door_hw, 1.334 * p_sx + 0.03)
				_add_catalog_piece(vh_piv, awn, Vector3(0.0, 0.68, fz + 0.03), 0.0, Vector3(p_sx, 0.98, 1.00), String(st.get("awning_var", "default")), is_ghost_preview)
	var win := String(st.get("window", "window_shutters_flowerbox"))
	var win_v := String(st.get("window_var", "default"))
	var raw_hw := 1.157 if win == "window_bay_oriel" else (0.92 if win == "window_shutters_flowerbox" else (0.815 if win == "window_round_rose" else 0.60))
	var in_x := door_hw + 0.06
	var half_bw := float(v_spec.width_m) * 0.5
	var win_sc_y := 0.76 if win == "window_round_rose" else (0.84 if win == "window_bay_oriel" else 0.94)
	var win_y := 2.38 if win == "window_bay_oriel" else 2.52
	for sgn in [-1.0, 1.0]:
		var side_conn := connect_l if sgn < 0.0 else connect_r
		var out_x := half_bw - (0.34 if side_conn else 0.12)
		var wx_abs := (in_x + out_x) * 0.5
		var avail_hw := maxf(0.32, (out_x - in_x) * 0.5)
		var win_sc_x := clampf(avail_hw / maxf(raw_hw, 0.35), 0.20 if on_plaza_vh else 0.50, win_sc_y)
		_add_catalog_piece(vh_piv, win, Vector3(sgn * wx_abs, win_y, fz), 0.0, Vector3(win_sc_x, win_sc_y, win_sc_y), win_v, is_ghost_preview)
	var rear_win := "window_shutters_flowerbox" if win == "window_bay_oriel" else win
	var rear_var := "default" if win == "window_bay_oriel" else win_v
	_add_catalog_piece(vh_piv, rear_win, Vector3(0.0, 2.52, -fz), 180.0, Vector3.ONE * 0.86, rear_var, is_ghost_preview)
	if not on_plaza_vh and not facade_cfg.is_empty():
		_mount_street_crown(vh_piv, v_spec, String(facade_cfg.get("crown_style", "chimney_stone")), is_ghost_preview, 1.08, vh_bldg)
	else:
		var crown := String(st.get("crown", "chimney_stone"))
		if not crown.is_empty():
			var crn_sc := 1.08 if crown != "roof_dormer_gable" else 0.94
			var crn_p := OutdoorBuildingBuilder.compute_crown_placement(v_spec, crown, crn_sc)
			var vh_crown_target := _get_crown_mount_target(vh_piv, vh_bldg)
			var crn_pos: Vector3 = _crown_local_pos(vh_crown_target, vh_piv, vh_bldg, crn_p["pos"] as Vector3)
			var crn_rot_y: float = float(crn_p["rot_y"])
			_add_catalog_piece(vh_crown_target, crown, crn_pos, crn_rot_y, Vector3.ONE * crn_sc, String(st.get("crown_var", "default")), is_ghost_preview)
			if crown == "chimney_stone" and not is_ghost_preview:
				_attach_chimney_smoke(vh_crown_target, crn_pos, crn_sc)
	var yp := "" if on_plaza_vh else String(st.get("yard_prop", "prop_flowerpots"))
	if not yp.is_empty():
		var yp_x := minf(2.12, half_bw - 0.52) - (0.24 if bool(adj_ctx.get("touch_right", false)) else 0.0)
		var yp_y := 0.085 if bool(adj_ctx.get("has_shared_plinth", false)) else 0.0
		var yp_n := _add_catalog_piece(vh_piv, yp, Vector3(yp_x, yp_y, fz + 0.60), -18.0, Vector3.ONE * 1.00, "default", is_ghost_preview)
		if yp_n != null and not is_ghost_preview:
			_attach_model_solid_collider(vh_piv, yp_n, "VhYardPropSolid", 0.05, 1.40)


func _populate_shop_t1_visual(s1_piv: Node3D, facade_cfg: Dictionary, adj_ctx: Dictionary, is_preview: bool = false) -> void:
	var connect_l := bool(adj_ctx.get("connect_left", false))
	var connect_r := bool(adj_ctx.get("connect_right", false))
	var touch_r := bool(adj_ctx.get("touch_right", false))
	var has_plinth := bool(adj_ctx.get("has_shared_plinth", false))
	var plinth_y := 0.085 if has_plinth else 0.0
	var span := IsleHouseBlueprintScript.resolve_street_building_span(6.60, 8.0, connect_l, connect_r)
	var eff_w := float(span["width_m"])
	var half_w := eff_w * 0.5
	var eff_theme := String(facade_cfg.get("theme", "butter_bakery"))
	var eff_rt := String(facade_cfg.get("roof_type", "gable_wide"))
	var eff_rr := String(IsleHouseBlueprintScript.ROOF_COLOR_TO_RAMP.get(String(facade_cfg.get("roof_color", "moss_green")), "roof_moss_green"))
	var fz_s1 := 2.05
	if catalog != null:
		var s_spec := {
			"id": "shop_t1_bldg",
			"pos": [0.0, 0.0, 0.0],
			"width_m": eff_w,
			"depth_m": 4.1,
			"floors": 1,
			"floor_height_m": 4.15,
			"plinth_height_m": 0.72,
			"roof_type": eff_rt,
			"roof_height_m": 2.45,
			"theme": eff_theme,
			"roof_ramp": eff_rr,
			"connect_left": connect_l,
			"connect_right": connect_r,
		}
		var s1_bldg := OutdoorBuildingBuilder.build_building_node(s_spec, catalog, false, is_preview)
		s1_piv.add_child(s1_bldg)
		_register_building_roof_group(s1_bldg, is_preview)
		fz_s1 = OutdoorBuildingBuilder.compute_front_wall_local_z(s_spec, 0)
		_mount_street_crown(s1_piv, s_spec, String(facade_cfg.get("crown_style", "spire_teal")), is_preview, 1.12, s1_bldg)
		_add_catalog_piece(s1_piv, "door_double_glass_french", Vector3(-0.58, 0.72, fz_s1), 0.0, Vector3.ONE * 1.00, "sage_conservatory", is_preview)
		_add_catalog_piece(s1_piv, "stone_steps_2m", Vector3(-0.58, 0.0, fz_s1 + 0.64), 0.0, Vector3(1.02, 0.74, 0.62), "default", is_preview)
		_mount_street_awning(s1_piv, String(facade_cfg.get("awning_style", "cafe_teal")), -0.58, 0.72, fz_s1, 3.74, 0.96, 1.04, 1.02, is_preview)
		_add_catalog_piece(s1_piv, "window_bay_oriel", Vector3(2.08, 2.32, fz_s1), 0.0, Vector3(0.86, 0.98, 0.98), "moss_roof", is_preview)
		_add_catalog_piece(s1_piv, "window_shutters_flowerbox", Vector3(0.0, 2.58, -fz_s1), 180.0, Vector3.ONE * 0.96, "default", is_preview)
		var sign_pos := Vector3(half_w - 0.34, 3.25, fz_s1 + 0.02) if connect_r else Vector3(half_w + 0.08, 3.16, 0.90)
		var sign_ry := -36.0 if connect_r else 90.0
		var sign_n := _add_catalog_piece(s1_piv, "wall_shop_signboard", sign_pos, sign_ry, Vector3.ONE * 1.14, "tea_house", is_preview)
		if sign_n != null:
			sign_n.name = "ShopSignboard"
			sign_n.set_meta("signboard_relocated", connect_r)
		var lamp_x := (half_w - 0.44) if connect_r else ((half_w - 0.12) if touch_r else (half_w + 0.16))
		_add_catalog_piece(s1_piv, "lantern_pole_wood", Vector3(lamp_x, plinth_y, fz_s1 + 0.66), -145.0, Vector3.ONE * 1.12, "default", is_preview)
		if not is_preview:
			_add_solid_box_collider(s1_piv, "ShopT1LampSolid", Vector3(0.36, 2.05, 0.36), Vector3(lamp_x, plinth_y + 1.02, fz_s1 + 0.66))
		var s1_bread := _add_catalog_piece(s1_piv, "prop_bread_basket", Vector3(1.95, plinth_y, fz_s1 + 0.72), -12.0, Vector3.ONE * 1.12, "default", is_preview)
		if s1_bread != null and not is_preview:
			_attach_model_solid_collider(s1_piv, s1_bread, "ShopT1BreadSolid", 0.04, 1.10)
		var s1_pots := _add_catalog_piece(s1_piv, "prop_flowerpots", Vector3(-2.00, plinth_y, fz_s1 + 0.66), 14.0, Vector3.ONE * 1.06, "default", is_preview)
		if s1_pots != null and not is_preview:
			_attach_model_solid_collider(s1_piv, s1_pots, "ShopT1PotsSolid", 0.05, 1.15)
		if not is_preview:
			var sl := OmniLight3D.new()
			sl.position = Vector3(-0.38, 3.05, fz_s1 + 0.55)
			sl.light_color = Color("#FFB454"); sl.light_energy = 0.46; sl.omni_range = 3.8; sl.omni_attenuation = 1.80
			s1_piv.add_child(sl)
	var db_body := _make_box_mesh(Vector3(0.84, 0.96, 0.66), Color(0.36, 0.58, 0.68))
	db_body.position = Vector3(-2.88, plinth_y + 0.48, fz_s1 + 0.54); s1_piv.add_child(db_body)
	var db_lid := _make_box_mesh(Vector3(0.92, 0.14, 0.74), Color(0.54, 0.40, 0.26))
	db_lid.position = Vector3(-2.88, plinth_y + 1.00, fz_s1 + 0.54); db_lid.rotation.x = 0.12; s1_piv.add_child(db_lid)
	var db_slot := _make_box_mesh(Vector3(0.54, 0.10, 0.08), Color(0.92, 0.78, 0.44))
	db_slot.position = Vector3(-2.88, plinth_y + 0.76, fz_s1 + 0.87); s1_piv.add_child(db_slot)
	if not is_preview:
		_add_solid_box_collider(s1_piv, "ShopT1DropBoxSolid", Vector3(0.92, 1.12, 0.74), Vector3(-2.88, plinth_y + 0.56, fz_s1 + 0.54))


func _populate_shop_t2_visual(s2_piv: Node3D, facade_cfg: Dictionary, adj_ctx: Dictionary, is_preview: bool = false) -> void:
	var connect_l := bool(adj_ctx.get("connect_left", false))
	var connect_r := bool(adj_ctx.get("connect_right", false))
	var touch_l := bool(adj_ctx.get("touch_left", false))
	var touch_r := bool(adj_ctx.get("touch_right", false))
	var has_plinth := bool(adj_ctx.get("has_shared_plinth", false))
	var plinth_y := 0.085 if has_plinth else 0.0
	var span := IsleHouseBlueprintScript.resolve_street_building_span(6.85, 8.0, connect_l, connect_r)
	var eff_w := float(span["width_m"])
	var half_w := eff_w * 0.5
	var eff_theme := String(facade_cfg.get("theme", "butter_bakery"))
	var eff_rt := String(facade_cfg.get("roof_type", "mansard"))
	var eff_rr := String(IsleHouseBlueprintScript.ROOF_COLOR_TO_RAMP.get(String(facade_cfg.get("roof_color", "slate_blue")), "roof_slate_blue"))
	var eff_crown := String(facade_cfg.get("crown_style", "spire_teal"))
	var fz0 := 2.10
	if catalog != null:
		var t2_spec := {
			"id": "shop_t2_bldg",
			"pos": [0.0, 0.0, 0.0],
			"width_m": eff_w,
			"depth_m": 4.2,
			"floors": 2,
			"floor_height_m": 3.25,
			"plinth_height_m": 0.74,
			"jetty_2f": true,
			"roof_type": eff_rt,
			"roof_height_m": 2.30,
			"wing_mode": "none",
			"theme": eff_theme,
			"roof_ramp": eff_rr,
			"connect_left": connect_l,
			"connect_right": connect_r,
		}
		if eff_theme == "butter_bakery":
			t2_spec["wall_ramp"] = "wall_butter"
			t2_spec["trim_ramp"] = "wood_cedar"
		var s2_bldg := OutdoorBuildingBuilder.build_building_node(t2_spec, catalog, false, is_preview)
		s2_piv.add_child(s2_bldg)
		_register_building_roof_group(s2_bldg, is_preview)
		fz0 = OutdoorBuildingBuilder.compute_front_wall_local_z(t2_spec, 0)
		var fz1 := fz0 + 0.14
		_add_catalog_piece(s2_piv, "door_double_glass_french", Vector3(-0.62, 0.74, fz0), 0.0, Vector3.ONE * 0.98, "oak_classic", is_preview)
		_add_catalog_piece(s2_piv, "stone_steps_2m", Vector3(-0.62, 0.0, fz0 + 0.64), 0.0, Vector3(1.02, 0.74, 0.62), "default", is_preview)
		_mount_street_awning(s2_piv, String(facade_cfg.get("awning_style", "cafe_ochre")), -0.62, 0.74, fz0, 3.74, 0.96, 1.04, 1.02, is_preview)
		var sb_frm := _make_palette_box(Vector3(2.22, 0.80, 0.12), "wood_dark")
		sb_frm.position = Vector3(0.0, 4.98, fz1 + 0.11); s2_piv.add_child(sb_frm)
		var sb_in := _make_palette_box(Vector3(1.98, 0.58, 0.12), "wall_cream")
		sb_in.position = Vector3(0.0, 4.98, fz1 + 0.13); s2_piv.add_child(sb_in)
		var sb_emb := _make_palette_box(Vector3(0.40, 0.40, 0.12), "brass_gold")
		sb_emb.position = Vector3(0.0, 4.98, fz1 + 0.16); s2_piv.add_child(sb_emb)
		var sign_pos := Vector3(half_w - 0.34, 4.10, fz1 + 0.02) if connect_r else Vector3(half_w + 0.095, 4.35, 0.90)
		var sign_ry := -36.0 if connect_r else 90.0
		var sign_n := _add_catalog_piece(s2_piv, "wall_shop_signboard", sign_pos, sign_ry, Vector3.ONE * 1.20, "tea_house", is_preview)
		if sign_n != null:
			sign_n.name = "ShopSignboard"
			sign_n.set_meta("signboard_relocated", connect_r)
		for sx_w in [-2.22, 2.22]:
			_add_catalog_piece(s2_piv, "window_arched_2f", Vector3(sx_w, 5.06, fz1), 0.0, Vector3.ONE * 1.04, "oak_light", is_preview)
			_add_catalog_piece(s2_piv, "wall_balcony_wood_2m", Vector3(sx_w, 4.12, fz1 + 0.06), 0.0, Vector3.ONE * 0.80, "sage_rail", is_preview)
		if eff_crown == "spire_teal" and eff_rt == "mansard":
			var s2_crown_target := _get_crown_mount_target(s2_piv, s2_bldg)
			var s2_dormer := OutdoorBuildingBuilder.compute_crown_placement(t2_spec, "roof_dormer_gable", 0.96)
			_add_catalog_piece(s2_crown_target, "roof_dormer_gable", _crown_local_pos(s2_crown_target, s2_piv, s2_bldg, s2_dormer["pos"] as Vector3), 0.0, Vector3.ONE * 0.96, "slate_blue", is_preview)
			var s2_spire := OutdoorBuildingBuilder.compute_crown_placement(t2_spec, "roof_weathervane_spire", 1.14)
			_add_catalog_piece(s2_crown_target, "roof_weathervane_spire", _crown_local_pos(s2_crown_target, s2_piv, s2_bldg, s2_spire["pos"] as Vector3), 0.0, Vector3.ONE * 1.14, "verdigris_teal", is_preview)
		else:
			_mount_street_crown(s2_piv, t2_spec, eff_crown, is_preview, 1.12, s2_bldg)
		_add_catalog_piece(s2_piv, "window_bay_oriel", Vector3(2.12, 2.30, fz0), 0.0, Vector3(0.86, 0.98, 0.98), "terracotta_roof", is_preview)
		_add_catalog_piece(s2_piv, "window_shutters_flowerbox", Vector3(0.0, 2.58, -fz0), 180.0, Vector3.ONE * 0.96, "default", is_preview)
		_add_catalog_piece(s2_piv, "window_arched_2f", Vector3(0.0, 5.06, -fz1), 180.0, Vector3.ONE * 0.98, "oak_light", is_preview)
		var stand_b := _make_palette_box(Vector3(1.72, 0.62, 0.72), "wood_oak")
		stand_b.position = Vector3(2.08, plinth_y + 0.31, fz0 + 0.68); s2_piv.add_child(stand_b)
		if not is_preview:
			_add_solid_box_collider(s2_piv, "ShopT2StandSolid", Vector3(1.74, 0.96, 0.74), Vector3(2.08, plinth_y + 0.48, fz0 + 0.68))
		_add_catalog_piece(s2_piv, "prop_bread_basket", Vector3(1.66, plinth_y + 0.62, fz0 + 0.68), -10.0, Vector3.ONE * 0.94, "default", is_preview)
		_add_catalog_piece(s2_piv, "prop_flowerpots", Vector3(2.48, plinth_y + 0.62, fz0 + 0.68), 14.0, Vector3.ONE * 0.90, "default", is_preview)
		_add_catalog_piece(s2_piv, "lantern_wall_iron", Vector3(-2.18, 2.74, fz0 + 0.05), 0.0, Vector3.ONE * 1.04, "default", is_preview)
		_add_catalog_piece(s2_piv, "lantern_wall_iron", Vector3(0.90, 2.74, fz0 + 0.05), 0.0, Vector3.ONE * 1.04, "default", is_preview)
		var lamp_l_x := -(half_w - 0.44) if connect_l else (-(half_w - 0.185) if touch_l else -(half_w + 0.095))
		var lamp_r_x := (half_w - 0.44) if connect_r else ((half_w - 0.185) if touch_r else (half_w + 0.095))
		_add_catalog_piece(s2_piv, "lantern_pole_wood", Vector3(lamp_l_x, plinth_y, fz0 + 0.66), 25.0, Vector3.ONE * 1.12, "default", is_preview)
		_add_catalog_piece(s2_piv, "lantern_pole_wood", Vector3(lamp_r_x, plinth_y, fz0 + 0.66), -145.0, Vector3.ONE * 1.12, "default", is_preview)
		if not is_preview:
			_add_solid_box_collider(s2_piv, "ShopT2LampLSolid", Vector3(0.36, 2.05, 0.36), Vector3(lamp_l_x, plinth_y + 1.02, fz0 + 0.66))
			_add_solid_box_collider(s2_piv, "ShopT2LampRSolid", Vector3(0.36, 2.05, 0.36), Vector3(lamp_r_x, plinth_y + 1.02, fz0 + 0.66))
			var l_t2 := OmniLight3D.new()
			l_t2.position = Vector3(-0.56, 3.22, fz0 + 0.65)
			l_t2.light_color = Color("#FFBA5E"); l_t2.light_energy = 0.52; l_t2.omni_range = 4.4; l_t2.omni_attenuation = 1.75
			s2_piv.add_child(l_t2)
	var db2 := _make_palette_box(Vector3(0.86, 1.02, 0.66), "fabric_teal")
	db2.position = Vector3(-2.90, plinth_y + 0.51, fz0 + 0.54); s2_piv.add_child(db2)
	var db2_top := _make_palette_box(Vector3(0.94, 0.14, 0.74), "wood_cedar")
	db2_top.position = Vector3(-2.90, plinth_y + 1.06, fz0 + 0.54); db2_top.rotation.x = 0.12; s2_piv.add_child(db2_top)
	var db2_slot := _make_palette_box(Vector3(0.54, 0.10, 0.08), "brass_gold")
	db2_slot.position = Vector3(-2.90, plinth_y + 0.78, fz0 + 0.87); s2_piv.add_child(db2_slot)
	if not is_preview:
		_add_solid_box_collider(s2_piv, "ShopT2DropBoxSolid", Vector3(0.94, 1.16, 0.74), Vector3(-2.90, plinth_y + 0.58, fz0 + 0.54))


func _populate_tailor_shop_visual(ts_piv: Node3D, facade_cfg: Dictionary, adj_ctx: Dictionary, is_preview: bool = false) -> void:
	if catalog == null:
		return
	var connect_l := bool(adj_ctx.get("connect_left", false))
	var connect_r := bool(adj_ctx.get("connect_right", false))
	var has_plinth := bool(adj_ctx.get("has_shared_plinth", false))
	var plinth_y := 0.085 if has_plinth else 0.0
	var span := IsleHouseBlueprintScript.resolve_street_building_span(6.50, 8.0, connect_l, connect_r)
	var eff_w := float(span["width_m"])
	var half_w := eff_w * 0.5
	var eff_theme := String(facade_cfg.get("theme", "blush_townhouse"))
	var eff_rt := String(facade_cfg.get("roof_type", "gambrel"))
	var eff_rr := String(IsleHouseBlueprintScript.ROOF_COLOR_TO_RAMP.get(String(facade_cfg.get("roof_color", "berry_red")), "roof_berry_red"))
	var t_spec := {
		"id": "tailor_shop_bldg",
		"pos": [0.0, 0.0, 0.0],
		"width_m": eff_w,
		"depth_m": 4.0,
		"floors": 1,
		"floor_height_m": 4.20,
		"plinth_height_m": 0.72,
		"roof_type": eff_rt,
		"roof_height_m": 2.50,
		"wing_mode": "none",
		"recessed_porch": false,
		"theme": eff_theme,
		"roof_ramp": eff_rr,
		"connect_left": connect_l,
		"connect_right": connect_r,
	}
	if eff_theme == "blush_townhouse":
		t_spec["wall_ramp"] = "wall_blush"
		t_spec["trim_ramp"] = "wood_cedar"
	var ts_bldg := OutdoorBuildingBuilder.build_building_node(t_spec, catalog, false, is_preview)
	ts_piv.add_child(ts_bldg)
	_register_building_roof_group(ts_bldg, is_preview)
	var fz := OutdoorBuildingBuilder.compute_front_wall_local_z(t_spec, 0)
	for wx_b in [-2.06, 2.06]:
		var wain := _make_palette_box(Vector3(2.22, 0.86, 0.14), "terracotta_pot")
		wain.position = Vector3(wx_b, 1.15, fz + 0.02); ts_piv.add_child(wain)
	_add_catalog_piece(ts_piv, "door_oak_entry", Vector3(0.0, 0.72, fz), 0.0, Vector3.ONE * 1.04, "berry_door", is_preview)
	_add_catalog_piece(ts_piv, "stone_steps_2m", Vector3(0.0, 0.0, fz + 0.64), 0.0, Vector3(1.00, 0.74, 0.62), "default", is_preview)
	_mount_street_awning(ts_piv, String(facade_cfg.get("awning_style", "cafe_default")), 0.0, 0.72, fz, 3.68, 0.74, 1.04, 0.92, is_preview)
	_add_catalog_piece(ts_piv, "window_shutters_flowerbox", Vector3(0.0, 2.58, -fz), 180.0, Vector3.ONE * 0.96, "coral_shutter", is_preview)
	for wi in range(2):
		var xw := -2.06 if wi == 0 else 2.06
		var w_bk := _make_palette_box(Vector3(1.42, 1.62, 0.05), "wall_cream")
		w_bk.position = Vector3(xw, 2.24, fz + 0.035); ts_piv.add_child(w_bk)
		var w_stage := _make_palette_box(Vector3(1.38, 0.08, 0.20), "wood_oak")
		w_stage.position = Vector3(xw, 1.48, fz + 0.16); ts_piv.add_child(w_stage)
		for j_s in [-1.0, 1.0]:
			var w_jamb := _make_palette_box(Vector3(0.12, 1.60, 0.30), "wood_cedar")
			w_jamb.position = Vector3(xw + j_s * 0.75, 2.24, fz + 0.15); ts_piv.add_child(w_jamb)
		var w_top := _make_palette_box(Vector3(1.66, 0.13, 0.32), "wood_cedar")
		w_top.position = Vector3(xw, 3.105, fz + 0.16); ts_piv.add_child(w_top)
		var w_bot := _make_palette_box(Vector3(1.66, 0.13, 0.32), "wood_cedar")
		w_bot.position = Vector3(xw, 1.375, fz + 0.16); ts_piv.add_child(w_bot)
		var m_post := _make_palette_box(Vector3(0.10, 1.08, 0.10), "wood_oak")
		m_post.position = Vector3(xw, 2.02, fz + 0.16); ts_piv.add_child(m_post)
		if wi == 0:
			var bust := _make_palette_box(Vector3(0.42, 0.44, 0.18), "fabric_cream")
			bust.position = Vector3(xw, 2.28, fz + 0.16); ts_piv.add_child(bust)
			var dress := _make_palette_box(Vector3(0.52, 0.50, 0.20), "fabric_coral")
			dress.position = Vector3(xw, 1.88, fz + 0.165); ts_piv.add_child(dress)
		else:
			var coat := _make_palette_box(Vector3(0.48, 0.62, 0.19), "fabric_teal")
			coat.position = Vector3(xw, 2.12, fz + 0.16); ts_piv.add_child(coat)
			var scarf := _make_palette_box(Vector3(0.28, 0.15, 0.21), "fabric_navy")
			scarf.position = Vector3(xw, 2.40, fz + 0.165); ts_piv.add_child(scarf)
		var glass := _make_box_mesh(Vector3(1.36, 1.58, 0.02), Color("#CBE8F6", 0.28), true)
		glass.position = Vector3(xw, 2.24, fz + 0.285); ts_piv.add_child(glass)
		if not is_preview:
			var wl := OmniLight3D.new()
			wl.position = Vector3(xw, 2.74, fz + 0.32)
			wl.light_color = Color("#FFC978"); wl.light_energy = 0.36; wl.omni_range = 2.6; wl.omni_attenuation = 1.8
			ts_piv.add_child(wl)
	var g_pl_y := 4.55 if eff_rt in ["hip_pavilion", "mansard", "shed"] else 5.18
	var g_pl_z := fz + (0.11 if g_pl_y < 4.90 else 0.18)
	var g_pl_target: Node3D = _get_crown_mount_target(ts_piv, ts_bldg) if g_pl_y >= 4.90 else ts_piv
	var g_pl := _make_palette_box(Vector3(1.58, 0.68, 0.10), "wood_dark")
	g_pl.position = _crown_local_pos(g_pl_target, ts_piv, ts_bldg, Vector3(0.0, g_pl_y, g_pl_z)); g_pl_target.add_child(g_pl)
	var sc1 := _make_palette_box(Vector3(0.64, 0.10, 0.06), "brass_gold")
	sc1.position = _crown_local_pos(g_pl_target, ts_piv, ts_bldg, Vector3(0.0, g_pl_y, g_pl_z + 0.06)); sc1.rotation_degrees.z = 28.0; g_pl_target.add_child(sc1)
	var sc2 := _make_palette_box(Vector3(0.64, 0.10, 0.06), "brass_gold")
	sc2.position = _crown_local_pos(g_pl_target, ts_piv, ts_bldg, Vector3(0.0, g_pl_y, g_pl_z + 0.06)); sc2.rotation_degrees.z = -28.0; g_pl_target.add_child(sc2)
	_mount_street_crown(ts_piv, t_spec, String(facade_cfg.get("crown_style", "none")), is_preview, 1.08, ts_bldg)
	var sign_pos := Vector3(half_w - 0.34, 3.45, fz + 0.02) if connect_r else Vector3(half_w + 0.07, 3.22, 0.85)
	var sign_ry := -36.0 if connect_r else 90.0
	var sign_n := _add_catalog_piece(ts_piv, "wall_shop_signboard", sign_pos, sign_ry, Vector3.ONE * 1.08, "berry_inn", is_preview)
	if sign_n != null:
		sign_n.name = "ShopSignboard"
		sign_n.set_meta("signboard_relocated", connect_r)
	var sw_rig := Node3D.new()
	sw_rig.name = "SpinningWheelRig"
	sw_rig.position = Vector3(-2.40, plinth_y, fz + 0.64)
	sw_rig.rotation_degrees.y = 18.0
	var sw_base := _make_palette_box(Vector3(0.78, 0.10, 0.36), "wood_oak")
	sw_base.position = Vector3(0.0, 0.38, 0.0); sw_rig.add_child(sw_base)
	for lx in [-0.28, 0.28]:
		var leg := _make_palette_box(Vector3(0.08, 0.42, 0.08), "wood_dark")
		leg.position = Vector3(lx, 0.21, 0.0); sw_rig.add_child(leg)
	var wpiv := Node3D.new()
	wpiv.name = "WheelPivot"
	wpiv.position = Vector3(-0.16, 0.78, 0.0)
	for seg in range(8):
		var sa := float(seg) * TAU / 8.0
		var rim := _make_palette_box(Vector3(0.28, 0.055, 0.055), "wood_cedar")
		rim.position = Vector3(cos(sa) * 0.34, sin(sa) * 0.34, 0.0)
		rim.rotation.z = sa + PI * 0.5
		wpiv.add_child(rim)
	for spk in [0.0, PI * 0.25, PI * 0.5, PI * 0.75]:
		var s_bar := _make_palette_box(Vector3(0.66, 0.045, 0.045), "wood_cedar")
		s_bar.rotation.z = spk; wpiv.add_child(s_bar)
	_merge_static_landmark_meshes(wpiv, "WheelSpokesStatic")
	sw_rig.add_child(wpiv)
	if not is_preview:
		_spinning_wheel_pivot = wpiv
	var yarn := _make_palette_box(Vector3(0.16, 0.14, 0.14), "fabric_cream")
	yarn.position = Vector3(0.24, 0.54, 0.0); sw_rig.add_child(yarn)
	if not is_preview:
		_add_solid_box_collider(sw_rig, "SpinningWheelSolid", Vector3(0.84, 1.15, 0.46), Vector3(0.0, 0.58, 0.0))
	_merge_static_landmark_meshes(sw_rig, "SpinWheelFrameStatic", [wpiv])
	ts_piv.add_child(sw_rig)
	var fb_rig := Node3D.new()
	fb_rig.name = "FabricBoltRack"
	fb_rig.position = Vector3(2.44, plinth_y, fz + 0.64)
	fb_rig.rotation_degrees.y = -16.0
	var rack_f := _make_palette_box(Vector3(0.96, 1.12, 0.10), "wood_cedar")
	rack_f.position = Vector3(0.0, 0.56, -0.18); fb_rig.add_child(rack_f)
	var bolt_ramps := ["fabric_coral", "fabric_teal", "fabric_ochre"]
	for bi in range(3):
		var bx := -0.28 + float(bi) * 0.28
		var bolt := _make_palette_box(Vector3(0.22, 0.92, 0.22), bolt_ramps[bi])
		bolt.position = Vector3(bx, 0.48, 0.04); bolt.rotation_degrees.x = -12.0; fb_rig.add_child(bolt)
		var core := _make_palette_box(Vector3(0.12, 0.94, 0.12), "fabric_cream")
		core.position = Vector3(bx, 0.48, 0.04); core.rotation_degrees.x = -12.0; fb_rig.add_child(core)
	if not is_preview:
		_add_solid_box_collider(fb_rig, "FabricRackSolid", Vector3(1.00, 1.15, 0.54), Vector3(0.0, 0.58, 0.0))
	_merge_static_landmark_meshes(fb_rig, "FabricRackStatic")
	ts_piv.add_child(fb_rig)
	var ts_excl: Array[Node] = [sw_rig, fb_rig]
	if sign_n != null:
		ts_excl.append(sign_n)
	_merge_static_landmark_meshes(ts_piv, "TailorShopStatic", ts_excl)


func _populate_cafe_cabin_visual(cf_piv: Node3D, p: Dictionary, facade_cfg: Dictionary, adj_ctx: Dictionary, is_preview: bool = false) -> void:
	if catalog == null:
		return
	var connect_l := bool(adj_ctx.get("connect_left", false))
	var connect_r := bool(adj_ctx.get("connect_right", false))
	var has_plinth := bool(adj_ctx.get("has_shared_plinth", false))
	var plinth_y := 0.085 if has_plinth else 0.0
	var span := IsleHouseBlueprintScript.resolve_street_building_span(6.60, 8.0, connect_l, connect_r)
	var eff_w := float(span["width_m"])
	var half_w := eff_w * 0.5
	var eff_theme := String(facade_cfg.get("theme", "butter_bakery"))
	var eff_rt := String(facade_cfg.get("roof_type", "gable_wide"))
	var eff_rr := String(IsleHouseBlueprintScript.ROOF_COLOR_TO_RAMP.get(String(facade_cfg.get("roof_color", "moss_green")), "roof_moss_green"))
	var cafe_spec := {
		"id": "cafe_shop_bldg",
		"pos": [0.0, 0.0, 0.0],
		"width_m": eff_w,
		"depth_m": 3.9,
		"floors": 1,
		"floor_height_m": 4.20,
		"plinth_height_m": 0.72,
		"roof_type": eff_rt,
		"roof_height_m": 2.45,
		"wing_mode": "none",
		"recessed_porch": false,
		"theme": eff_theme,
		"roof_ramp": eff_rr,
		"connect_left": connect_l,
		"connect_right": connect_r,
	}
	if eff_theme == "butter_bakery":
		cafe_spec["wall_ramp"] = "wall_cream"
		cafe_spec["trim_ramp"] = "wood_dark"
	var cf_bldg := OutdoorBuildingBuilder.build_building_node(cafe_spec, catalog, false, is_preview)
	cf_piv.add_child(cf_bldg)
	_register_building_roof_group(cf_bldg, is_preview)
	var fz := OutdoorBuildingBuilder.compute_front_wall_local_z(cafe_spec, 0)
	for wx_c in [-2.06, 2.06]:
		var w_c := _make_palette_box(Vector3(2.22, 0.90, 0.14), "wood_cedar")
		w_c.position = Vector3(wx_c, 1.17, fz + 0.02); cf_piv.add_child(w_c)
	_add_catalog_piece(cf_piv, "door_double_glass_french", Vector3(-0.12, 0.72, fz), 0.0, Vector3.ONE * 0.95, "oak_classic", is_preview)
	_add_catalog_piece(cf_piv, "stone_steps_2m", Vector3(-0.12, 0.0, fz + 0.64), 0.0, Vector3(0.98, 0.74, 0.62), "default", is_preview)
	_mount_street_awning(cf_piv, String(facade_cfg.get("awning_style", "cafe_teal")), -0.12, 0.72, fz, 3.66, 0.80, 0.76, 0.98, is_preview)
	var sb_out := _make_palette_box(Vector3(2.36, 0.56, 0.12), "wood_dark")
	sb_out.position = Vector3(-0.12, 4.48, fz + 0.11); cf_piv.add_child(sb_out)
	var sb_in := _make_palette_box(Vector3(2.14, 0.40, 0.12), "wood_cedar")
	sb_in.position = Vector3(-0.12, 4.48, fz + 0.13); cf_piv.add_child(sb_in)
	var bean_l := _make_palette_box(Vector3(0.16, 0.26, 0.12), "brass_gold")
	bean_l.position = Vector3(-0.22, 4.48, fz + 0.16); bean_l.rotation_degrees.z = 14.0; cf_piv.add_child(bean_l)
	var bean_r := _make_palette_box(Vector3(0.16, 0.26, 0.12), "brass_gold")
	bean_r.position = Vector3(-0.02, 4.48, fz + 0.16); bean_r.rotation_degrees.z = -14.0; cf_piv.add_child(bean_r)
	# Swinging Cast-Iron Hanging Cup Sign (projects south from front-right pilaster when connect_right!)
	var arm_c: MeshInstance3D
	var piv_c := Node3D.new()
	piv_c.name = "CafeHangingCupPivot"
	piv_c.set_meta("signboard_relocated", connect_r)
	if connect_r:
		arm_c = _make_palette_box(Vector3(0.09, 0.09, 0.56), "iron_dark")
		arm_c.position = Vector3(half_w - 0.68, 3.52, fz + 0.30)
		piv_c.position = Vector3(half_w - 0.68, 3.48, fz + 0.52)
	else:
		arm_c = _make_palette_box(Vector3(0.66, 0.09, 0.09), "iron_dark")
		arm_c.position = Vector3(half_w + 0.22, 3.52, 0.90)
		piv_c.position = Vector3(half_w + 0.44, 3.48, 0.90)
	cf_piv.add_child(arm_c)
	var h_saucer := _make_palette_box(Vector3(0.46, 0.07, 0.46), "wall_cream")
	h_saucer.position = Vector3(0.0, -0.36, 0.0); piv_c.add_child(h_saucer)
	var h_cup := _make_palette_box(Vector3(0.34, 0.26, 0.34), "wall_cream")
	h_cup.position = Vector3(0.0, -0.22, 0.0); piv_c.add_child(h_cup)
	var h_st := _make_palette_box(Vector3(0.07, 0.15, 0.07), "brass_gold")
	h_st.position = Vector3(0.0, -0.05, 0.0); piv_c.add_child(h_st)
	_merge_static_landmark_meshes(piv_c, "CafeCupSignStatic")
	cf_piv.add_child(piv_c)
	if not is_preview:
		_cafe_sign_pivot = piv_c
	_add_catalog_piece(cf_piv, "window_bay_oriel", Vector3(2.24, 2.34, fz), 0.0, Vector3(0.78, 0.96, 0.96), "moss_roof", is_preview)
	_add_catalog_piece(cf_piv, "window_shutters_flowerbox", Vector3(-2.42, 2.52, fz), 0.0, Vector3(0.76, 0.96, 0.96), "default", is_preview)
	_add_catalog_piece(cf_piv, "window_shutters_flowerbox", Vector3(0.0, 2.54, -fz), 180.0, Vector3.ONE * 0.94, "default", is_preview)
	_mount_street_crown(cf_piv, cafe_spec, String(facade_cfg.get("crown_style", "chimney_brick")), is_preview, 1.10, cf_bldg)
	_add_catalog_piece(cf_piv, "lantern_wall_iron", Vector3(-1.56, 2.72, fz + 0.05), 0.0, Vector3.ONE * 0.98, "default", is_preview)
	if not is_preview:
		var cl := OmniLight3D.new()
		cl.position = Vector3(-1.54, 2.88, fz + 0.55)
		cl.light_color = Color("#FFB85C"); cl.light_energy = 0.48; cl.omni_range = 4.0; cl.omni_attenuation = 1.8
		cf_piv.add_child(cl)
	var cafe_meta: Dictionary = p.get("meta", {}) as Dictionary if (p.get("meta") is Dictionary) else {}
	var is_harbor_cafe := (not is_preview) and (bool(cafe_meta.get("harbor_cafe", false)) or (tile_map != null and tile_map.is_harbor_bay()))
	if not is_harbor_cafe:
		var bt_z := fz + 0.96
		var bt_post := _make_palette_box(Vector3(0.12, 0.66, 0.12), "iron_dark")
		bt_post.position = Vector3(2.18, plinth_y + 0.33, bt_z); cf_piv.add_child(bt_post)
		var bt_top := _make_palette_box(Vector3(0.84, 0.07, 0.84), "wood_cedar")
		bt_top.position = Vector3(2.18, plinth_y + 0.68, bt_z); cf_piv.add_child(bt_top)
		var bt_cup := _make_palette_box(Vector3(0.18, 0.14, 0.18), "wall_cream")
		bt_cup.position = Vector3(2.10, plinth_y + 0.78, bt_z); cf_piv.add_child(bt_cup)
		for ch_x in [1.56, 2.80]:
			var ch_s := _make_palette_box(Vector3(0.42, 0.06, 0.42), "wood_oak")
			ch_s.position = Vector3(ch_x, plinth_y + 0.42, bt_z); cf_piv.add_child(ch_s)
			var ch_b := _make_palette_box(Vector3(0.06, 0.46, 0.40), "wood_dark")
			ch_b.position = Vector3(ch_x + (-0.18 if ch_x < 2.18 else 0.18), plinth_y + 0.66, bt_z); cf_piv.add_child(ch_b)
			var ch_l := _make_palette_box(Vector3(0.10, 0.42, 0.10), "wood_dark")
			ch_l.position = Vector3(ch_x, plinth_y + 0.21, bt_z); cf_piv.add_child(ch_l)
		if not is_preview:
			_add_solid_box_collider(cf_piv, "CafeBistroSolid", Vector3(1.66, 0.90, 0.92), Vector3(2.18, plinth_y + 0.45, bt_z))
	var ab_f := _make_palette_box(Vector3(0.54, 0.72, 0.08), "wood_dark")
	ab_f.position = Vector3(-1.72, plinth_y + 0.36, fz + 0.68); ab_f.rotation_degrees = Vector3(-12.0, 16.0, 0.0); cf_piv.add_child(ab_f)
	var ab_b := _make_palette_box(Vector3(0.44, 0.58, 0.10), "roof_moss_green")
	ab_b.position = Vector3(-1.72, plinth_y + 0.36, fz + 0.68); ab_b.rotation_degrees = Vector3(-12.0, 16.0, 0.0); cf_piv.add_child(ab_b)
	if not is_preview:
		_add_solid_box_collider(cf_piv, "CafeBoardSolid", Vector3(0.56, 0.78, 0.34), Vector3(-1.72, plinth_y + 0.39, fz + 0.68))

	var occ_excl: Array[Node] = [piv_c]
	if is_harbor_cafe:
		_harbor_cafe_window_panes.clear()
		_harbor_cafe_window_lights.clear()
		var pane_specs := [
			{"name": "CafeWindowGlowPane_L", "pos": Vector3(-2.42, 2.52, fz + 0.16), "sz": Vector3(0.92, 1.02, 0.06)},
			{"name": "CafeWindowGlowPane_R", "pos": Vector3(2.24, 2.38, fz + 0.34), "sz": Vector3(1.16, 1.12, 0.06)},
		]
		for ps in pane_specs:
			var gp := MeshInstance3D.new()
			gp.name = String(ps["name"])
			var bm_gp := BoxMesh.new()
			bm_gp.size = ps["sz"] as Vector3
			gp.mesh = bm_gp
			var gmat := StandardMaterial3D.new()
			gmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			gmat.albedo_color = Color("#FFD07A")
			gmat.emission_enabled = true
			gmat.emission = Color("#FFB85C")
			gmat.emission_energy_multiplier = 1.35
			gp.material_override = gmat
			gp.position = ps["pos"] as Vector3
			gp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			cf_piv.add_child(gp)
			_harbor_cafe_window_panes.append(gp)
			occ_excl.append(gp)

			var wlt := OmniLight3D.new()
			wlt.name = String(ps["name"]).replace("Pane", "Light")
			wlt.position = (ps["pos"] as Vector3) + Vector3(0.0, 0.05, 0.58)
			wlt.light_color = Color("#FFBF62")
			wlt.light_energy = 0.0
			wlt.omni_range = 5.4
			wlt.omni_attenuation = 1.55
			wlt.shadow_enabled = false
			wlt.visible = false
			wlt.set_meta("harbor_cafe_occ_light", true)
			cf_piv.add_child(wlt)
			_harbor_cafe_window_lights.append(wlt)

		var plaque := Node3D.new()
		plaque.name = "CafeOccupancyPlaque"
		plaque.position = Vector3(-0.12, 4.08, fz + 0.56)
		plaque.visible = false
		var p_frame := _make_box_mesh(Vector3(1.76, 0.44, 0.09), Color("#3A2A22"))
		plaque.add_child(p_frame)
		var p_face := _make_box_mesh(Vector3(1.62, 0.34, 0.10), Color("#5B3F30"))
		p_face.position = Vector3(0.0, 0.0, 0.01)
		plaque.add_child(p_face)
		var p_dot := _make_box_mesh(Vector3(0.11, 0.11, 0.12), Color("#FFB85C"), true)
		p_dot.position = Vector3(-0.62, 0.0, 0.02)
		plaque.add_child(p_dot)
		var lbl := Label3D.new()
		lbl.name = "CafeOccupancyLabel"
		lbl.position = Vector3(0.10, 0.0, 0.08)
		lbl.text = ""
		lbl.pixel_size = 0.014
		lbl.font_size = 24
		lbl.outline_size = 6
		lbl.modulate = Color("#FAF3E3")
		lbl.outline_modulate = Color("#3A2A22")
		lbl.shaded = false
		var px_f := ValleyPocketUiTheme.get_pixel_font()
		if px_f != null:
			lbl.font = px_f
		plaque.add_child(lbl)
		cf_piv.add_child(plaque)
		_harbor_cafe_occ_plaque = plaque
		_harbor_cafe_occ_label = lbl
		occ_excl.append(plaque)
		set_harbor_cafe_occupancy(_harbor_cafe_occ_count, _harbor_cafe_render_hour)

	_merge_static_landmark_meshes(cf_piv, "CafeCabinStatic", occ_excl)


func build_street_building_preview_node(pd: Dictionary, facade_cfg: Dictionary, adj_ctx: Dictionary = {}) -> Node3D:
	## Shared live 3D turntable builder for IsleHouseRenovationModal street-facade mode (Preview == Built!).
	var root := Node3D.new()
	root.name = "StreetBuildingPreview"
	if catalog == null or pd.is_empty():
		return root
	var kind := String(pd.get("kind", ""))
	var piv := Node3D.new()
	piv.name = "StreetPreviewPivot"
	root.add_child(piv)
	if kind == "villager_house":
		var on_plaza_vh := bool(pd.get("on_plaza", false))
		var sidx := int(pd.get("house_style_idx", pd.get("style_idx", 0)))
		var st := IsleVillagerHousesScript.get_exterior_style(sidx)
		_populate_villager_house_visual(piv, st, "preview_vh", on_plaza_vh, true, adj_ctx, facade_cfg)
	elif kind == "shop_t1":
		_populate_shop_t1_visual(piv, facade_cfg, adj_ctx, true)
	elif kind == "shop_t2":
		_populate_shop_t2_visual(piv, facade_cfg, adj_ctx, true)
	elif kind == "tailor_shop":
		_populate_tailor_shop_visual(piv, facade_cfg, adj_ctx, true)
	elif kind == "cafe_cabin":
		_populate_cafe_cabin_visual(piv, pd, facade_cfg, adj_ctx, true)
	return root


func show_partner_cabin_ghost(cell: Vector2i, on_plaza: bool, is_valid: bool, style_idx: int = 0) -> void:
	if tile_map == null:
		return
	if _cabin_ghost_node == null or not is_instance_valid(_cabin_ghost_node):
		_cabin_ghost_node = Node3D.new()
		_cabin_ghost_node.name = "PartnerCabinGhost"
		add_child(_cabin_ghost_node)
		var footprint := _make_box_mesh(Vector3(5.3, 0.08, 4.4), Color(0.46, 0.88, 0.58, 0.72), true, true)
		footprint.name = "Footprint"
		footprint.position = Vector3(0.0, 0.14, 0.0)
		if footprint.material_override is StandardMaterial3D:
			(footprint.material_override as StandardMaterial3D).transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			(footprint.material_override as StandardMaterial3D).render_priority = 2
		_cabin_ghost_node.add_child(footprint)
		var door_mat := _make_box_mesh(Vector3(1.85, 0.08, 1.35), Color(0.96, 0.88, 0.52, 0.82), true, true)
		door_mat.name = "DoorMarker"
		door_mat.position = Vector3(0.0, 0.16, 2.55)
		if door_mat.material_override is StandardMaterial3D:
			(door_mat.material_override as StandardMaterial3D).transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			(door_mat.material_override as StandardMaterial3D).render_priority = 3
		_cabin_ghost_node.add_child(door_mat)
		_cabin_ghost_style_idx = -999
	if _cabin_ghost_style_idx != style_idx or _cabin_ghost_on_plaza != on_plaza:
		_cabin_ghost_style_idx = style_idx
		_cabin_ghost_on_plaza = on_plaza
		var old_piv := _cabin_ghost_node.get_node_or_null("CabinPreviewPivot")
		if old_piv != null:
			_cabin_ghost_node.remove_child(old_piv)
			old_piv.free()
		var old_box := _cabin_ghost_node.get_node_or_null("FallbackPreviewBox")
		if old_box != null:
			_cabin_ghost_node.remove_child(old_box)
			old_box.free()
		var st := IsleVillagerHousesScript.get_exterior_style(style_idx)
		if catalog != null:
			var prev_piv := Node3D.new()
			prev_piv.name = "CabinPreviewPivot"
			_cabin_ghost_node.add_child(prev_piv)
			_populate_villager_house_visual(prev_piv, st, "partner_cabin_ghost", on_plaza, true)
		else:
			var box := _make_box_mesh(Vector3(5.0, 3.8, 3.8), Color(0.92, 0.88, 0.78))
			box.name = "FallbackPreviewBox"
			box.position = Vector3(0.0, 1.9, 0.0)
			_cabin_ghost_node.add_child(box)
	_cabin_ghost_node.visible = true
	var span_w := 2.0 if on_plaza else 3.0
	var span_h := 2.0 if on_plaza else 3.0
	var cx_w := IsleTileMapScript.ORIGIN_X + (float(cell.x) + span_w * 0.5) * IsleTileMapScript.TILE_SIZE_M
	var cz_w := IsleTileMapScript.ORIGIN_Z + (float(cell.y) + span_h * 0.5) * IsleTileMapScript.TILE_SIZE_M
	var y_w := tile_map.world_surface_y(cx_w, cz_w)
	_cabin_ghost_node.position = Vector3(cx_w, y_w, cz_w)
	var piv := _cabin_ghost_node.get_node_or_null("CabinPreviewPivot") as Node3D
	if piv != null:
		piv.position = Vector3(0.0, 0.0, -0.34 if on_plaza else -0.48)
	var fp := _cabin_ghost_node.get_node_or_null("Footprint") as MeshInstance3D
	if fp != null:
		fp.scale = Vector3(0.84, 1.0, 0.92) if on_plaza else Vector3(1.12, 1.0, 1.32)
		if fp.material_override is StandardMaterial3D:
			(fp.material_override as StandardMaterial3D).albedo_color = Color(0.46, 0.88, 0.58, 0.74) if is_valid else Color(0.92, 0.42, 0.34, 0.74)
	var cdm := _cabin_ghost_node.get_node_or_null("DoorMarker") as MeshInstance3D
	if cdm != null:
		cdm.position = Vector3(0.0, 0.16, 2.55 if on_plaza else 3.55)
		if cdm.material_override is StandardMaterial3D:
			(cdm.material_override as StandardMaterial3D).albedo_color = Color(0.96, 0.88, 0.56, 0.78) if is_valid else Color(0.92, 0.42, 0.34, 0.58)


func hide_partner_cabin_ghost() -> void:
	if _cabin_ghost_node != null and is_instance_valid(_cabin_ghost_node):
		_cabin_ghost_node.visible = false


var _desktop_pet_paused: bool = false


func set_desktop_pet_paused(paused: bool) -> void:
	if _desktop_pet_paused == paused:
		return
	_desktop_pet_paused = paused
	set_process(not paused)
	if _context_chemistry != null and is_instance_valid(_context_chemistry):
		_context_chemistry.set_process(not paused)


func _process(delta: float) -> void:
	if _desktop_pet_paused or not is_visible_in_tree():
		return
	_time_acc += delta
	if not _venue_building_nodes.is_empty() or not _stall_lamp_nodes.is_empty():
		_venue_lamp_sync_acc += delta
		if _venue_lamp_sync_acc >= 0.25:
			_venue_lamp_sync_acc = 0.0
			sync_venue_and_stall_lamps_now()
	if _voxel_blocks != null and is_instance_valid(_voxel_blocks):
		_voxel_blocks.set_tracked_actors(hero, _npc_actors)
	if _seaplane_node != null and is_instance_valid(_seaplane_node):
		_seaplane_node.position.y = -0.14 + sin(_time_acc * 1.9) * 0.055
		_seaplane_node.rotation.z = sin(_time_acc * 1.3) * 0.025
		if _seaplane_propeller != null and is_instance_valid(_seaplane_propeller):
			_seaplane_propeller.rotation.z += delta * 5.6
	if _lake_boat_node != null and is_instance_valid(_lake_boat_node):
		_lake_boat_node.position.y = -0.12 + sin(_time_acc * 1.15) * 0.028
		_lake_boat_node.rotation.z = sin(_time_acc * 0.85) * 0.016
		if _lake_boat_flag_pivot != null and is_instance_valid(_lake_boat_flag_pivot):
			_lake_boat_flag_pivot.rotation.y = 0.16 + sin(_time_acc * 2.55) * 0.24
			_lake_boat_flag_pivot.rotation.z = sin(_time_acc * 3.10) * 0.055
	if _harbor_windsock_pivot != null and is_instance_valid(_harbor_windsock_pivot):
		_harbor_windsock_pivot.rotation.y = -0.35 + sin(_time_acc * 1.45) * 0.20
		_harbor_windsock_pivot.rotation.z = 0.06 + sin(_time_acc * 2.85) * 0.065
	if _harbor_buoy_node != null and is_instance_valid(_harbor_buoy_node):
		_harbor_buoy_node.position.y = -0.14 + sin(_time_acc * 1.65 + 1.35) * 0.048
		_harbor_buoy_node.rotation.z = sin(_time_acc * 1.15 + 0.85) * 0.045
	if _campfire_flame != null and is_instance_valid(_campfire_flame) and _campfire_flame.visible:
		var s := 0.92 + sin(_time_acc * 9.5) * 0.12
		_campfire_flame.scale = Vector3(1.0, s, 1.0)
		if _campfire_light != null and is_instance_valid(_campfire_light):
			# Attenuate campfire OmniLight3D gently in bright daylight so sunlit midday turf stays crisp (full cozy glow at dusk/night!)
			var base_e := 0.18 + 0.54 * _outdoor_glow_fac
			var pulse_a := 0.03 + 0.07 * _outdoor_glow_fac
			_campfire_light.light_energy = base_e + sin(_time_acc * 7.2) * pulse_a
	# Rising warm campfire ember sparks & distance-attenuated (<= 12m) crackle foley
	if not _campfire_nodes.is_empty():
		for fi in range(_campfire_nodes.size() - 1, -1, -1):
			var fn_c: Node3D = _campfire_nodes[fi]
			if fn_c == null or not is_instance_valid(fn_c) or not fn_c.is_inside_tree():
				_campfire_nodes.remove_at(fi)
	if not _campfire_nodes.is_empty() and DisplayServer.get_name() != "headless":
		var main_lit := (_campfire_flame == null or (is_instance_valid(_campfire_flame) and _campfire_flame.visible))
		if _fx_root != null:
			_campfire_ember_acc += delta
			if _campfire_ember_acc >= 0.28 and _campfire_embers.size() < 10:
				_campfire_ember_acc = 0.0
				for cf_n in _campfire_nodes:
					if cf_n.name == "PlazaCampfire" and not main_lit:
						continue
					if _campfire_embers.size() >= 10:
						break
					var h_e := fposmod(sin(_time_acc * 17.3 + float(_campfire_embers.size()) * 5.7) * 43758.5453, 1.0)
					var is_hi := h_e > 0.45
					var pool_arr: Array[MeshInstance3D] = _campfire_ember_pool_hi if is_hi else _campfire_ember_pool_lo
					var em: MeshInstance3D = null
					while not pool_arr.is_empty():
						var cand := pool_arr.pop_back() as MeshInstance3D
						if cand != null and is_instance_valid(cand):
							em = cand
							break
					if em == null:
						em = _make_shared_campfire_ember(is_hi)
						em.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
						em.rotation_degrees = Vector3(45.0, 45.0, 0.0)
						_fx_root.add_child(em)
					elif em.get_parent() != _fx_root:
						if em.get_parent() != null:
							em.get_parent().remove_child(em)
						_fx_root.add_child(em)
					var ang_e := h_e * TAU
					em.position = cf_n.global_position + Vector3(cos(ang_e) * 0.20, 0.46, sin(ang_e) * 0.20)
					em.scale = Vector3.ONE
					em.visible = true
					_campfire_embers.append({
						"node": em,
						"hi": is_hi,
						"vel": Vector3(cos(ang_e) * 0.14, 0.95 + h_e * 0.42, sin(ang_e) * 0.14),
						"t": 0.0,
						"dur": 1.15 + h_e * 0.45,
						"phase": h_e * TAU,
					})
		_campfire_crackle_cd -= delta
		if _campfire_crackle_cd <= 0.0:
			_campfire_crackle_cd = 3.6 + fposmod(sin(_time_acc * 3.7) * 43.0, 3.2)
			var best_d := get_nearest_lit_campfire_distance(_resolve_listener_pos())
			if best_d <= 11.5:
				var atten_db := clampf(-8.5 - best_d * 0.80, -17.5, -8.5)
				ToyboxSfxScript.play("campfire_crackle", self, 0.09, atten_db)
	if not _campfire_embers.is_empty():
		for ei in range(_campfire_embers.size() - 1, -1, -1):
			var em_d: Dictionary = _campfire_embers[ei]
			var en: MeshInstance3D = em_d["node"] as MeshInstance3D
			var et := float(em_d["t"]) + delta
			var edur := float(em_d["dur"])
			if et >= edur or en == null or not is_instance_valid(en):
				if en != null and is_instance_valid(en):
					en.visible = false
					var dst_pool: Array[MeshInstance3D] = _campfire_ember_pool_hi if bool(em_d.get("hi", false)) else _campfire_ember_pool_lo
					if dst_pool.size() < 12:
						dst_pool.append(en)
					else:
						en.queue_free()
				_campfire_embers.remove_at(ei)
			else:
				var eu := et / edur
				var ev: Vector3 = em_d["vel"] as Vector3
				var ph_e := float(em_d["phase"])
				en.position += Vector3(ev.x + sin(_time_acc * 4.8 + ph_e) * 0.22, ev.y, ev.z + cos(_time_acc * 4.2 + ph_e) * 0.18) * delta
				en.scale = Vector3.ONE * maxf(0.12, (1.0 - eu) * 1.15)
				em_d["t"] = et
	# Dual-harmonic sea-breeze flutter on raised mailbox unread flag + spring wobble on interaction
	if _mailbox_flag_pivot != null and is_instance_valid(_mailbox_flag_pivot) and _mailbox_flag_raised:
		var tw_running := (_mailbox_flag_tween != null and is_instance_valid(_mailbox_flag_tween) and _mailbox_flag_tween.is_running())
		if not tw_running:
			_mailbox_flag_pivot.rotation_degrees.x = sin(_time_acc * 2.4) * 5.5 + sin(_time_acc * 5.1) * 1.8
			_mailbox_flag_pivot.rotation_degrees.z = -3.0 + sin(_time_acc * 1.9 + 0.8) * 3.2
	if _mailbox_wobble_t > 0.0:
		_mailbox_wobble_t = maxf(0.0, _mailbox_wobble_t - delta)
		if _mailbox_holder != null and is_instance_valid(_mailbox_holder):
			if _mailbox_wobble_t <= 0.0:
				_mailbox_holder.rotation.z = 0.0
			else:
				var wu := 1.0 - (_mailbox_wobble_t / 0.45)
				_mailbox_holder.rotation.z = sin(wu * 26.0) * 0.14 * (1.0 - wu)
	if not _island_flag_rigs.is_empty():
		var fy := -10.0 + sin(_time_acc * 1.85) * 14.0
		var fz := sin(_time_acc * 2.90 + 0.5) * 2.4
		for fri in range(_island_flag_rigs.size() - 1, -1, -1):
			var fp_v: Variant = (_island_flag_rigs[fri] as Dictionary).get("pivot", null)
			if fp_v != null and is_instance_valid(fp_v):
				(fp_v as Node3D).rotation_degrees.y = fy
				(fp_v as Node3D).rotation_degrees.z = fz
			else:
				_island_flag_rigs.remove_at(fri)
	if _spinning_wheel_pivot != null and is_instance_valid(_spinning_wheel_pivot):
		_spinning_wheel_pivot.rotation.z += delta * 0.65
	if _cafe_sign_pivot != null and is_instance_valid(_cafe_sign_pivot):
		_cafe_sign_pivot.rotation_degrees.z = sin(_time_acc * 1.85) * 3.4
	if _harbor_clock_bell_swing_t > 0.0:
		_harbor_clock_bell_swing_t = maxf(0.0, _harbor_clock_bell_swing_t - delta)
		if _harbor_clock_bell_pivot != null and is_instance_valid(_harbor_clock_bell_pivot):
			var elapsed_b := 5.4 - _harbor_clock_bell_swing_t
			_harbor_clock_bell_pivot.rotation.z = sin(elapsed_b * 5.2) * 0.42 * exp(-elapsed_b * 0.48) if _harbor_clock_bell_swing_t > 0.01 else 0.0
	if _terraform_cursor != null and is_instance_valid(_terraform_cursor) and _terraform_cursor.visible:
		var k_lerp := 1.0 - exp(-26.0 * delta)
		var cur_p := _terraform_cursor.position.lerp(_terraform_cursor_target, k_lerp)
		if _terraform_cursor_shake_t > 0.0:
			_terraform_cursor_shake_t = maxf(0.0, _terraform_cursor_shake_t - delta)
			var u_s := 1.0 - (_terraform_cursor_shake_t / 0.22)
			cur_p.x += sin(u_s * 44.0) * 0.085 * (1.0 - u_s)
		_terraform_cursor.position = cur_p
	# Sea otter world visual deferred per creature direction; keep diving gameplay state intact.
	if _otter_node != null and is_instance_valid(_otter_node):
		_otter_node.visible = false
	# M6: Saturday Concert Stage warm breathing glow, floating pixel 8th-notes & bokeh motes (static-safe in headless!)
	if _concert_active and _concert_stage_light != null and is_instance_valid(_concert_stage_light) and _concert_stage_light.visible:
		var cl_base := float(_concert_stage_light.get_meta("_mv_base_energy", 0.62))
		_concert_stage_light.light_energy = (cl_base + (sin(_time_acc * 4.2) * 0.05 if _concert_playing else 0.0)) * _concert_stage_light_glow_scale
	if _concert_active and _concert_playing and DisplayServer.get_name() != "headless":
		_concert_note_acc += delta
		if _concert_note_acc >= 0.55 and _concert_notes.size() < 6 and _concert_stage_root != null and is_instance_valid(_concert_stage_root):
			_concert_note_acc = 0.0
			_spawn_concert_music_note(_concert_stage_root.global_position + Vector3(0.0, 1.55, 3.85))
	if not _concert_notes.is_empty():
		for ni in range(_concert_notes.size() - 1, -1, -1):
			var nd: Dictionary = _concert_notes[ni]
			var raw_n: Variant = nd.get("node", null)
			var nt := float(nd["t"]) + delta
			var ndur := float(nd["dur"])
			if nt >= ndur or raw_n == null or not is_instance_valid(raw_n):
				if raw_n != null and is_instance_valid(raw_n):
					(raw_n as Node3D).queue_free()
				_concert_notes.remove_at(ni)
			else:
				var nn := raw_n as Node3D
				var u := nt / ndur
				var base_p: Vector3 = nd["base"] as Vector3
				nn.position = base_p + Vector3(sin(u * TAU * 1.2 + float(nd["phase"])) * 0.24, nt * 0.52, 0.0)
				var sc_n := lerpf(0.86, 1.0, minf(1.0, nt / 0.22))
				nn.scale = Vector3.ONE * sc_n
				nd["t"] = nt
	if not _concert_bokeh.is_empty() and DisplayServer.get_name() != "headless":
		for bi in range(_concert_bokeh.size() - 1, -1, -1):
			var bd_m: Dictionary = _concert_bokeh[bi]
			var raw_b: Variant = bd_m.get("node", null)
			if raw_b != null and is_instance_valid(raw_b):
				var bn := raw_b as Node3D
				var bp: Vector3 = bd_m["base"] as Vector3
				var ph_b := float(bd_m["phase"])
				bn.position = bp + Vector3(sin(_time_acc * 0.7 + ph_b) * 0.14, sin(_time_acc * 1.1 + ph_b * 1.3) * 0.12, 0.0)
			else:
				_concert_bokeh.remove_at(bi)
	if not _meteor_streaks.is_empty():
		for mi_i in range(_meteor_streaks.size() - 1, -1, -1):
			var ms: Dictionary = _meteor_streaks[mi_i]
			var mn: Node3D = ms["node"] as Node3D
			var mt := float(ms["t"]) + delta
			var mdur := float(ms["dur"])
			if mt >= mdur or mn == null or not is_instance_valid(mn):
				if mn != null and is_instance_valid(mn):
					mn.queue_free()
				_meteor_streaks.remove_at(mi_i)
			else:
				var u := mt / mdur
				mn.position = (ms["start"] as Vector3).lerp(ms["end"] as Vector3, u)
				ms["t"] = mt
	if not _wish_stars.is_empty():
		for wi in range(_wish_stars.size() - 1, -1, -1):
			var ws: Dictionary = _wish_stars[wi]
			var wn: Node3D = ws["node"] as Node3D
			var wt := float(ws["t"]) + delta
			var wdur := float(ws["dur"])
			if wt >= wdur or wn == null or not is_instance_valid(wn):
				if wn != null and is_instance_valid(wn):
					wn.queue_free()
				_wish_stars.remove_at(wi)
			else:
				var u := wt / wdur
				var ang := float(ws["angle"]) + u * 3.4
				var rad := lerpf(0.12, 0.76, u)
				var ctr := ws["center"] as Vector3
				wn.position = ctr + Vector3(cos(ang) * rad, u * 0.84, sin(ang) * rad)
				wn.scale = Vector3.ONE * (1.0 - u * 0.75)
				ws["t"] = wt
	_update_decorations(get_viewport().get_camera_3d() if lightweight_visuals else null)
	_tick_transient_effects(delta)


# Only absolute-time poses are culled. Lifetimes, gameplay and one-shot effects keep ticking.
func refresh_capture_decorations(cam: Camera3D) -> void:
	if lightweight_visuals:
		for cid in _npc_actors:
			var actor := get_npc_actor(cid)
			if actor != null:
				actor.flush_pending_pose()
		_update_decorations(cam)


func _update_decorations(cam: Camera3D) -> void:
	var visible_rect := Rect2()
	if cam != null and cam.projection == Camera3D.PROJECTION_ORTHOGONAL and cam.size > 0.0:
		var rect := cam.get_viewport().get_visible_rect()
		var pixels := rect.size.y if cam.keep_aspect == Camera3D.KEEP_HEIGHT else rect.size.x
		# Keep a 4 m apron for tall props, swaying tips and the next camera step.
		visible_rect = rect.grow(4.0 * pixels / cam.size)
	var cull := visible_rect.has_area()
	# M6: Gentle breeze sway on planted cliff-edge Lily of the Valley stems!
	if not _lily_pivots.is_empty():
		for li in range(_lily_pivots.size() - 1, -1, -1):
			var lp_d: Dictionary = _lily_pivots[li]
			var raw_l: Variant = lp_d.get("node", null)
			if raw_l != null and is_instance_valid(raw_l):
				if not cull or visible_rect.has_point(cam.unproject_position((raw_l as Node3D).global_position)):
					(raw_l as Node3D).rotation.z = sin(_time_acc * 2.1 + float(lp_d["phase"])) * 0.065
			else:
				_lily_pivots.remove_at(li)
	if not _animated_sea_props.is_empty():
		var s_idx := 0
		_stale_keys_buf.clear()
		for pid_s in _animated_sea_props:
			var ls := _animated_sea_props[pid_s] as Node3D
			if ls != null and is_instance_valid(ls):
				if not cull or visible_rect.has_point(cam.unproject_position(ls.global_position)):
					IsleCritterSea3DScript.animate_sea_3d(ls, _time_acc, float(s_idx) * 1.37)
			else:
				_stale_keys_buf.append(pid_s)
			s_idx += 1
		for sk in _stale_keys_buf:
			_animated_sea_props.erase(sk)
	if not _animated_bug_props.is_empty():
		var b_idx := 0
		_stale_keys_buf.clear()
		for pid_b in _animated_bug_props:
			var bd: Dictionary = _animated_bug_props[pid_b] as Dictionary
			var lb := bd.get("node", null) as Node3D
			if lb != null and is_instance_valid(lb):
				if not cull or visible_rect.has_point(cam.unproject_position(lb.global_position)):
					IsleCritterBug3D.animate_bug_3d(lb, _time_acc, float(b_idx) * 1.37, NAN, bool(bd.get("is_fly", false)), false, "idle")
			else:
				_stale_keys_buf.append(pid_b)
			b_idx += 1
		for sk in _stale_keys_buf:
			_animated_bug_props.erase(sk)
	# G5 Outdoor Habitats & Koi Basins (2D Lissajous fish + 3D bugs + 3D sea creatures)
	if not _animated_habitat_props.is_empty():
		_stale_keys_buf.clear()
		for pid_h in _animated_habitat_props:
			var hrec: Dictionary = _animated_habitat_props[pid_h] as Dictionary
			var hn := hrec.get("node", null) as Node3D
			if hn == null or not is_instance_valid(hn):
				_stale_keys_buf.append(pid_h)
				continue
			if cull and not visible_rect.has_point(cam.unproject_position(hn.global_position)):
				continue
			var hbounds: AABB = hrec.get("bounds", AABB()) as AABB
			var act_pct: int = clampi(int(hrec.get("activity_pct", 100)), 25, 100)
			var act_mult := lerpf(0.45, 1.05, clampf(float(act_pct) / 100.0, 0.0, 1.0))
			var f_sprites: Array = hrec.get("fish_sprites", []) as Array
			if not f_sprites.is_empty():
				CritterSpriteForgeScript.update_tank_fish_group(f_sprites, _time_acc, hbounds, act_pct)
			for se_v in (hrec.get("sea_entries", []) as Array):
				var se := se_v as Dictionary
				var s3d := se.get("node", null) as Node3D
				if s3d == null or not is_instance_valid(s3d):
					continue
				IsleCritterSea3DScript.animate_sea_3d(s3d, _time_acc * act_mult, float(se.get("phase", 0.0)))
				if bool(se.get("swim", false)) and hbounds.size.length_squared() > 1e-6:
					var swim_b := AABB(
						Vector3(hbounds.position.x, hbounds.position.y + hbounds.size.y * 0.16, hbounds.position.z),
						Vector3(hbounds.size.x, hbounds.size.y * 0.72, hbounds.size.z)
					)
					s3d.position = CritterSpriteForgeScript.get_tank_swim_position(_time_acc * 0.42, int(se.get("idx", 0)) + 3, swim_b, act_mult)
			for be_v in (hrec.get("bug_entries", []) as Array):
				var be := be_v as Dictionary
				var b3d := be.get("node", null) as Node3D
				if b3d == null or not is_instance_valid(b3d):
					continue
				var is_fly_h := bool(be.get("is_fly", false))
				var yaw_h := NAN
				if is_fly_h and hbounds.size.length_squared() > 1e-6:
					var fly_b := AABB(
						Vector3(hbounds.position.x, hbounds.position.y + hbounds.size.y * 0.28, hbounds.position.z),
						Vector3(hbounds.size.x, hbounds.size.y * 0.66, hbounds.size.z)
					)
					var bst := CritterSpriteForgeScript.get_tank_swim_state(_time_acc * 0.68, int(be.get("idx", 0)), fly_b, act_mult)
					b3d.position = bst["position"] as Vector3
					var bvel := bst["velocity"] as Vector3
					if bvel.x * bvel.x + bvel.z * bvel.z > 0.0001:
						yaw_h = atan2(bvel.x, bvel.z)
				IsleCritterBug3D.animate_bug_3d(b3d, _time_acc * act_mult, float(be.get("phase", 0.0)), yaw_h, is_fly_h, is_fly_h, "idle")
		for sk in _stale_keys_buf:
			_animated_habitat_props.erase(sk)
	# G7 Placed Lake Creel subtle buoy bob / ready-to-collect cue
	if not _animated_creel_props.is_empty():
		_stale_keys_buf.clear()
		for pid_c in _animated_creel_props:
			var crec: Dictionary = _animated_creel_props[pid_c] as Dictionary
			var cr_buoy := crec.get("buoy", null) as Node3D
			var cr_model := crec.get("model", null) as Node3D
			if cr_buoy == null or not is_instance_valid(cr_buoy):
				_stale_keys_buf.append(pid_c)
				continue
			if cull and not visible_rect.has_point(cam.unproject_position(cr_buoy.global_position)):
				continue
			var ph_c := float(crec.get("phase", 0.0))
			var is_rdy := bool(crec.get("ready", false))
			var freq := 4.8 if is_rdy else 1.7
			var amp := 0.048 if is_rdy else 0.014
			cr_buoy.position.y = float(crec.get("buoy_base_y", 0.36)) + sin(_time_acc * freq + ph_c) * amp
			cr_buoy.rotation.z = sin(_time_acc * (freq * 0.72) + ph_c) * (0.14 if is_rdy else 0.04)
			if is_rdy and cr_model != null and is_instance_valid(cr_model):
				cr_model.rotation.z = sin(_time_acc * 4.2 + ph_c) * 0.045
		for sk in _stale_keys_buf:
			_animated_creel_props.erase(sk)
	# G8 Low-tide intertidal rock pool subtle calm water breath (cached RockPoolWater ref, 0 per-frame tree lookups)
	if not _rock_pool_nodes.is_empty():
		for rpi in range(_rock_pool_nodes.size() - 1, -1, -1):
			var rpn := _rock_pool_nodes[rpi]
			if rpn == null or not is_instance_valid(rpn):
				_rock_pool_nodes.remove_at(rpi)
				continue
			if cull and not visible_rect.has_point(cam.unproject_position(rpn.global_position)):
				continue
			var water_disc: Node3D = (rpn.get_meta("_mv_rock_water") as Node3D) if rpn.has_meta("_mv_rock_water") else null
			if water_disc == null or not is_instance_valid(water_disc):
				water_disc = rpn.get_node_or_null("RockPoolWater") as Node3D
				if water_disc != null:
					rpn.set_meta("_mv_rock_water", water_disc)
			if water_disc != null:
				var breath := 1.0 + sin(_time_acc * 1.45 + float(rpi) * 2.1) * 0.015
				water_disc.scale = Vector3(breath, 1.0, breath)


func _tick_transient_effects(delta: float) -> void:
	if not _shake_anims.is_empty():
		_stale_keys_buf.clear()
		for pid in _shake_anims:
			var rem := float(_shake_anims[pid]) - delta
			if rem <= 0.0:
				_stale_keys_buf.append(pid)
				if _prop_nodes.has(pid) and is_instance_valid(_prop_nodes[pid]):
					(_prop_nodes[pid] as Node3D).rotation.z = 0.0
			else:
				_shake_anims[pid] = rem
				if _prop_nodes.has(pid) and is_instance_valid(_prop_nodes[pid]):
					(_prop_nodes[pid] as Node3D).rotation.z = sin(rem * 42.0) * 0.12 * (rem / 0.42)
		for d_pid in _stale_keys_buf:
			_shake_anims.erase(d_pid)
	if not _tree_fall_anims.is_empty():
		for tfi in range(_tree_fall_anims.size() - 1, -1, -1):
			var tf: Dictionary = _tree_fall_anims[tfi]
			var ypiv: Node3D = tf["yaw_piv"] as Node3D
			var tpiv: Node3D = tf["tilt_piv"] as Node3D
			var t := float(tf["t"]) + delta
			var dur := float(tf["dur"])
			if t >= dur or ypiv == null or not is_instance_valid(ypiv) or tpiv == null or not is_instance_valid(tpiv):
				if ypiv != null and is_instance_valid(ypiv):
					ypiv.queue_free()
				_tree_fall_anims.remove_at(tfi)
				continue
			var fall_t := 0.56
			var bounce_t := 0.72
			var max_ang := deg_to_rad(86.0)
			if t < fall_t:
				var u := clampf(t / fall_t, 0.0, 1.0)
				# Slow timber creak start -> accelerating gravity topple
				tpiv.rotation.x = max_ang * (u * u * (0.28 + 0.72 * u))
			else:
				if not bool(tf.get("landed", false)):
					tf["landed"] = true
					var bpos := tf["base_pos"] as Vector3
					var d2 := tf["dir_xz"] as Vector2
					var impact_mid := bpos + Vector3(d2.x * 1.95, 0.15, d2.y * 1.95)
					var impact_crown := bpos + Vector3(d2.x * 3.15, 0.18, d2.y * 3.15)
					spawn_action_puff(impact_mid, "wood")
					spawn_action_puff(impact_crown, "dust")
				if t < bounce_t:
					var bu := clampf((t - fall_t) / maxf(0.01, bounce_t - fall_t), 0.0, 1.0)
					tpiv.rotation.x = max_ang - sin(bu * PI) * deg_to_rad(5.5)
				else:
					tpiv.rotation.x = max_ang
					var fu := clampf((t - bounce_t) / maxf(0.01, dur - bounce_t), 0.0, 1.0)
					var sc := maxf(0.02, 1.0 - fu * fu)
					ypiv.scale = Vector3.ONE * sc
			tf["t"] = t
	if not _drop_arcs.is_empty():
		for ai in range(_drop_arcs.size() - 1, -1, -1):
			var arc: Dictionary = _drop_arcs[ai]
			var nd: Node3D = arc["node"] as Node3D
			var t := float(arc["t"]) + delta
			var dur := float(arc["dur"])
			if t >= dur or nd == null or not is_instance_valid(nd):
				if nd != null and is_instance_valid(nd):
					nd.queue_free()
				_drop_arcs.remove_at(ai)
			else:
				var f := t / dur
				var p0 := arc["start"] as Vector3
				var p1 := arc["end"] as Vector3
				var pos: Vector3
				if bool(arc.get("multi_bounce", false)):
					if f < 0.56:
						var f1 := f / 0.56
						pos = p0.lerp(p1, f1)
						pos.y += sin(f1 * PI) * 1.15
					elif f < 0.82:
						if not bool(arc.get("bounced", false)):
							arc["bounced"] = true
							spawn_action_puff(p1, "dust")
						var b1 := (f - 0.56) / 0.26
						pos = p1 + Vector3(0.0, sin(b1 * PI) * 0.34, 0.0)
					else:
						var b2 := (f - 0.82) / 0.18
						pos = p1 + Vector3(0.0, sin(b2 * PI) * 0.11, 0.0)
				else:
					pos = p0.lerp(p1, f)
					pos.y += sin(f * PI) * 1.15
				nd.position = pos
				if not nd.has_meta("critter_2d_billboard"):
					nd.rotation.y += delta * 5.2
				arc["t"] = t
	if not _craft_puffs.is_empty():
		for pfi in range(_craft_puffs.size() - 1, -1, -1):
			var pf: Dictionary = _craft_puffs[pfi]
			var nd: Node3D = pf["node"] as Node3D
			var t := float(pf["t"]) + delta
			var dur := float(pf["dur"])
			if t >= dur or nd == null or not is_instance_valid(nd):
				if nd != null and is_instance_valid(nd):
					nd.queue_free()
				_craft_puffs.remove_at(pfi)
			else:
				var f := t / dur
				nd.position += (pf["vel"] as Vector3) * delta
				nd.scale = Vector3.ONE * (1.0 + f * 0.75) * (1.0 - f * 0.65)
				pf["t"] = t
	if not _ceremony_puffs.is_empty():
		for cpi in range(_ceremony_puffs.size() - 1, -1, -1):
			var cp: Dictionary = _ceremony_puffs[cpi]
			var cn: Node3D = cp.get("node", null) as Node3D
			if cn == null or not is_instance_valid(cn):
				_ceremony_puffs.remove_at(cpi)
				continue
			var nt := float(cp["t"]) + delta
			cp["t"] = nt
			var cdur := maxf(0.1, float(cp["dur"]))
			if nt < 0.0:
				cn.visible = false
				continue
			cn.visible = true
			if nt >= cdur:
				cn.queue_free()
				_ceremony_puffs.remove_at(cpi)
				continue
			var u := nt / cdur
			var vel_c := cp["vel"] as Vector3
			cn.position += vel_c * delta * (1.0 - u * 0.45)
			cn.scale = Vector3.ONE * maxf(0.08, sin(u * PI) * float(cp.get("base_scale", 1.0)))


func _mount_mailbox_with_flag(parent: Node3D, pos: Vector3, rot_y: float, bind_hero_mailbox: bool = true) -> void:
	var mb_holder := Node3D.new()
	mb_holder.name = "PlayerMailboxRig"
	mb_holder.position = pos
	mb_holder.rotation_degrees.y = rot_y
	parent.add_child(mb_holder)
	if _add_catalog_piece(mb_holder, "prop_mailbox", Vector3.ZERO, 0.0, Vector3.ONE * 0.94) == null:
		var mp := _make_box_mesh(Vector3(0.14, 0.92, 0.14), Color(0.58, 0.40, 0.26))
		mp.position = Vector3(0.0, 0.46, 0.0); mb_holder.add_child(mp)
	# Animated Coral Red Flag mounted on right cheek of prop_mailbox (raises when unread/unclaimed mail arrives!)
	var piv := Node3D.new()
	piv.name = "MailboxFlagPivot"
	piv.position = Vector3(0.28, 1.24, 0.06)
	var flag_up := _mailbox_flag_raised if bind_hero_mailbox else false
	piv.rotation_degrees = Vector3(0.0, 0.0, -3.0) if flag_up else Vector3(0.0, 0.0, 84.0)
	mb_holder.add_child(piv)
	var stem := _make_box_mesh(Vector3(0.05, 0.34, 0.05), Color("#F4EDE0"))
	stem.position = Vector3(0.0, 0.17, 0.0); piv.add_child(stem)
	var pennant := _make_box_mesh(Vector3(0.22, 0.14, 0.04), Color("#E25A4E"), true)
	pennant.position = Vector3(0.11, 0.28, 0.0); piv.add_child(pennant)
	_add_solid_box_collider(mb_holder, "MailboxSolid", Vector3(0.46, 1.25, 0.46), Vector3(0.0, 0.62, 0.0))
	if bind_hero_mailbox:
		_mailbox_holder = mb_holder
		_mailbox_flag_pivot = piv


func _spawn_prop_node(p: Dictionary) -> Node3D:
	var kind := String(p.get("kind", ""))
	var cx := int(p.get("cx", 0))
	var cz := int(p.get("cz", 0))
	var w := maxi(1, int(p.get("w", 1)))
	var h := maxi(1, int(p.get("h", 1)))
	var wx := IsleTileMapScript.ORIGIN_X + (float(cx) + float(w) * 0.5) * IsleTileMapScript.TILE_SIZE_M
	var wz := IsleTileMapScript.ORIGIN_Z + (float(cz) + float(h) * 0.5) * IsleTileMapScript.TILE_SIZE_M
	var wy := IsleTileMapScript.tier_y(tile_map.get_height(cx, cz)) if IsleBuildingSitesScript.BUILDING_KIND_SET.has(kind) else tile_map.world_surface_y(wx, wz)

	var root := Node3D.new()
	root.position = Vector3(wx, wy, wz)

	if kind == "player_tent" or kind == "villager_tent":
		var tvar := "coral_stripe" if (kind == "villager_tent" and String(p.get("npc_id", "")) == "starter_uchi") else "default"
		var tent_piv := Node3D.new()
		tent_piv.name = "TentPavilionPivot"
		tent_piv.position = Vector3(0.0, 0.0, -0.34)
		root.add_child(tent_piv)
		_build_tent_pavilion(tent_piv, WORLD_TENT_SCALE, tvar, true)
		var tpots := _add_catalog_piece(root, "prop_flowerpots", Vector3(2.26, 0.0, 2.46), -18.0, Vector3.ONE * 0.92)
		if tpots != null:
			_attach_model_solid_collider(root, tpots, "TentPotsSolid", 0.05, 1.15)
		if kind == "player_tent":
			var hinfo_t := _resolve_home_for_placement(p)
			_mount_mailbox_with_flag(root, Vector3(-2.30, 0.0, 2.52), 14.0, bool(hinfo_t["is_hero"]))
		return root

	if kind == "villager_house":
		# Carbon's 10-Theme Zero-Clone OutdoorBuildingBuilder Villager House + Rowhouse & Street Facade Remodel!
		var on_plaza_vh := bool(p.get("on_plaza", false))
		var sidx := int(p.get("house_style_idx", p.get("style_idx", 0)))
		var st := IsleVillagerHousesScript.get_exterior_style(sidx)
		var vh_adj := {} if on_plaza_vh else _compute_prop_building_adjacency(p)
		var vh_cfg := {} if on_plaza_vh else IsleHouseBlueprintScript.get_street_facade_config(tile_map, p)
		if catalog != null:
			if bool(vh_adj.get("has_shared_plinth", false)):
				var vh_plinth := _build_shared_street_plinth(w, h, cx, cz, vh_adj)
				if vh_plinth != null:
					root.add_child(vh_plinth)
			var vh_piv := Node3D.new()
			vh_piv.name = "VillagerHousePivot"
			var vh_off_z := -0.34 if on_plaza_vh else -0.48
			var vh_span := IsleHouseBlueprintScript.resolve_street_building_span(5.24, float(w) * 2.0, bool(vh_adj.get("connect_left", false)), bool(vh_adj.get("connect_right", false))) if not on_plaza_vh else {"offset_x": 0.0}
			vh_piv.position = Vector3(float(vh_span["offset_x"]), 0.0, vh_off_z)
			root.add_child(vh_piv)
			_populate_villager_house_visual(vh_piv, st, "villager_house_%s" % str(p.get("npc_id", sidx)), on_plaza_vh, false, vh_adj, vh_cfg)
			if bool(vh_adj.get("seam_shrub_right", false)):
				var vh_seam := _build_eave_seam_joiner(w, h, cx, cz, vh_off_z + 1.90, vh_adj)
				if vh_seam != null:
					root.add_child(vh_seam)
		return root

	if kind == "campsite":
		# Carbon's Dual-State Elevated CampsiteTimberDeck (empty sleeping bag vs visitor prop_camp_tent 1.24x!)
		for px_p in [-2.35, 0.0, 2.35]:
			for pz_p in [-1.95, 1.95]:
				var pile := _make_palette_box(Vector3(0.26, 0.52, 0.26), "wood_dark")
				pile.position = Vector3(px_p, 0.10, pz_p); root.add_child(pile)
		var trim_n := _make_palette_box(Vector3(5.32, 0.16, 4.52), "wood_dark")
		trim_n.position = Vector3(0.0, 0.26, 0.0); root.add_child(trim_n)
		for i in range(9):
			var pl_z := -1.96 + float(i) * 0.49
			var plank := _make_palette_box(Vector3(5.16, 0.08, 0.45), "wood_oak" if i % 2 == 0 else "wood_cedar")
			plank.position = Vector3(0.0, 0.34, pl_z); root.add_child(plank)
		var st1 := _make_palette_box(Vector3(2.10, 0.18, 0.34), "wood_oak")
		st1.position = Vector3(0.0, 0.18, 2.38); root.add_child(st1)
		var st2 := _make_palette_box(Vector3(2.10, 0.12, 0.34), "wood_cedar")
		st2.position = Vector3(0.0, 0.06, 2.70); root.add_child(st2)
		var rail_l := _make_palette_box(Vector3(0.14, 0.62, 1.85), "wood_dark")
		rail_l.position = Vector3(-2.52, 0.65, -1.25); root.add_child(rail_l)
		var rail_b := _make_palette_box(Vector3(1.95, 0.62, 0.14), "wood_dark")
		rail_b.position = Vector3(-1.55, 0.65, -2.14); root.add_child(rail_b)
		_add_solid_box_collider(root, "CampsiteDeckSolid", Vector3(5.32, 1.10, 4.56), Vector3(0.0, 0.55, 0.0))
		var has_camper := (_villagers_ref != null and not String((_villagers_ref.get("campsite") as Dictionary).get("visitor_id", "")).is_empty())
		if has_camper:
			var t_holder := Node3D.new()
			t_holder.position = Vector3(0.0, 0.38, -0.12)
			root.add_child(t_holder)
			_build_tent_pavilion(t_holder, WORLD_TENT_SCALE, "coral_stripe", true)
		else:
			var roll_bg := _make_palette_box(Vector3(1.15, 0.34, 0.52), "fabric_cream")
			roll_bg.position = Vector3(-1.15, 0.55, -0.85); root.add_child(roll_bg)
			var strap := _make_palette_box(Vector3(0.18, 0.38, 0.56), "fabric_ochre")
			strap.position = Vector3(-1.15, 0.55, -0.85); root.add_child(strap)
		var cs_fire := Node3D.new()
		cs_fire.name = "CampsiteCampfire"
		cs_fire.position = Vector3(1.90, 0.0, 2.25)
		root.add_child(cs_fire)
		_add_catalog_piece(cs_fire, "prop_campfire_warm", Vector3.ZERO, 0.0, Vector3.ONE * 0.88)
		_add_solid_box_collider(cs_fire, "CampsiteFireSolid", Vector3(0.95, 0.85, 0.95), Vector3(0.0, 0.42, 0.0))
		_campfire_nodes.append(cs_fire)
		_add_catalog_piece(root, "prop_picnic_basket", Vector3(-1.90, 0.38, 1.42), 18.0, Vector3.ONE * 0.92)
		_add_catalog_piece(root, "lantern_pole_wood", Vector3(-2.55, 0.0, 2.05), 24.0, Vector3.ONE * 0.96)
		_add_solid_box_collider(root, "CampsiteLampSolid", Vector3(0.36, 2.00, 0.36), Vector3(-2.55, 1.00, 2.05))
		_merge_static_landmark_meshes(root, "CampsiteDeckStatic")
		return root

	if kind == "housing_plot":
		# 3x3 roped reserved residential plot w/ carved timber sale sign
		for sx in [-2.6, 2.6]:
			for sz in [-2.6, 2.6]:
				var pk_p := _make_palette_box(Vector3(0.16, 0.72, 0.16), "wood_oak")
				pk_p.position = Vector3(sx, 0.36, sz); root.add_child(pk_p)
		for sz_r in [-2.6, 2.6]:
			var rp := _make_palette_box(Vector3(5.2, 0.06, 0.06), "fabric_ochre")
			rp.position = Vector3(0.0, 0.56, sz_r); root.add_child(rp)
		for sx_r in [-2.6, 2.6]:
			var rp2 := _make_palette_box(Vector3(0.06, 0.06, 5.2), "fabric_ochre")
			rp2.position = Vector3(sx_r, 0.56, 0.0); root.add_child(rp2)
		var sign_p := _make_palette_box(Vector3(0.14, 1.15, 0.14), "wood_cedar")
		sign_p.position = Vector3(-1.35, 0.58, 2.45); root.add_child(sign_p)
		var sign_b := _make_palette_box(Vector3(0.95, 0.58, 0.10), "wall_cream")
		sign_b.position = Vector3(-1.35, 1.02, 2.48); root.add_child(sign_b)
		_add_solid_box_collider(root, "HousingPlotSolid", Vector3(5.36, 1.10, 5.36), Vector3(0.0, 0.55, 0.0))
		_merge_static_landmark_meshes(root, "HousingPlotStatic")
		return root

	if kind == "construction_site":
		if bool(p.get("reserve_marker", false)):
			return root
		# Original 「木工募捐桩」 — 4 timber stakes + ochre rope + pitched cedar donation post w/ brass coin slot!
		for sx in [-0.72, 0.72]:
			for sz in [-0.72, 0.72]:
				var st_p := _make_palette_box(Vector3(0.12, 0.62, 0.12), "wood_oak")
				st_p.position = Vector3(sx, 0.31, sz); root.add_child(st_p)
		var rope_f := _make_palette_box(Vector3(1.48, 0.05, 0.05), "fabric_ochre")
		rope_f.position = Vector3(0.0, 0.48, 0.72); root.add_child(rope_f)
		var box_p := _make_palette_box(Vector3(0.54, 0.96, 0.44), "wood_cedar")
		box_p.position = Vector3(0.0, 0.48, 0.0); root.add_child(box_p)
		var roof_p := _make_palette_box(Vector3(0.68, 0.14, 0.58), "roof_moss_green")
		roof_p.position = Vector3(0.0, 1.02, 0.0); root.add_child(roof_p)
		var helm := _make_palette_box(Vector3(0.32, 0.16, 0.32), "fabric_ochre")
		helm.position = Vector3(0.0, 1.16, 0.0); root.add_child(helm)
		var slot_b := _make_palette_box(Vector3(0.26, 0.09, 0.08), "brass_gold")
		slot_b.position = Vector3(0.0, 0.72, 0.23); root.add_child(slot_b)
		_add_solid_box_collider(root, "ConstructionSiteSolid", Vector3(1.52, 1.15, 1.52), Vector3(0.0, 0.58, 0.0))
		_merge_static_landmark_meshes(root, "ConstructionSiteStatic")
		return root

	if kind == "player_house":
		# Unified Procedural Blueprint Outdoor House Builder (resolves each placement's own IsleHome + rowhouse adjacency!)
		var hinfo_h := _resolve_home_for_placement(p)
		var h_obj: Variant = hinfo_h["home"]
		var hid_h := String(hinfo_h.get("home_id", "")).strip_edges()
		var bp := _resolve_player_house_blueprint(p)
		var under_c := bool(p.get("under_construction", false))
		if h_obj != null and h_obj.get("renovation") != null and h_obj.get("renovation").has_method("is_under_construction"):
			under_c = bool(h_obj.get("renovation").call("is_under_construction"))
		var adj := _compute_prop_building_adjacency(p)
		var venue_sign_mount := "none"
		var venue_ctx := {}
		if _homes_ref != null and not hid_h.is_empty() and _homes_ref.has_method("get_home_venue"):
			var vd_h: Dictionary = _homes_ref.call("get_home_venue", hid_h) as Dictionary
			venue_sign_mount = String(vd_h.get("sign_mount", "none")).strip_edges()
			if venue_sign_mount != "none":
				var v_did := String(vd_h.get("sign_design_id", "")).strip_edges()
				var v_tex := _resolve_design_sign_texture(v_did)
				var v_lit := IsleVenueSemanticsScript.is_venue_lamp_lit(
					hid_h, _homes_ref, _resolve_indoor_world_ref(), tile_map, Callable(self, "_resolve_actor_outdoor_pos")
				)
				venue_ctx = {
					"sign_mount": venue_sign_mount,
					"sign_tex": v_tex,
					"lamp_lit": v_lit,
				}
		var plan := IsleHouseBlueprintScript.build_outdoor_render_plan(bp, adj, venue_ctx)
		if catalog != null and not bool(plan.get("is_tent", false)):
			var has_plinth := bool(adj.get("has_shared_plinth", false))
			if has_plinth:
				var plinth_mi := _build_shared_street_plinth(w, h, cx, cz, adj)
				if plinth_mi != null:
					root.add_child(plinth_mi)
			var hpiv := Node3D.new()
			hpiv.name = "HousePlotPivot"
			var grp_off: Vector3 = plan.get("group_offset", Vector3.ZERO) as Vector3
			hpiv.position = grp_off
			root.add_child(hpiv)
			var h_spec: Dictionary = plan["b_spec"] as Dictionary
			var h_bldg := OutdoorBuildingBuilder.build_building_node(h_spec, catalog)
			hpiv.add_child(h_bldg)
			if venue_sign_mount != "none":
				root.set_meta("_venue_bldg_rec", {"home_id": hid_h, "bldg": h_bldg})
			_register_building_roof_group(h_bldg, false)
			var h_crown_target := _get_crown_mount_target(hpiv, h_bldg)
			var fz := float(plan.get("front_z", 2.0))
			var plinth_lift_y := 0.085 if has_plinth else 0.0
			var ground_solid_bids := ["lantern_pole_wood", "prop_flowerpots", "env_bush_hydrangea", "prop_garden_bench", "outdoor_cafe_bistro_set"]
			var piece_idx := 0
			for pc_v in (plan.get("pieces", []) as Array):
				var pc := pc_v as Dictionary
				var bid := String(pc.get("block", ""))
				var var_s := String(pc.get("var", "default"))
				var p_pos: Vector3 = pc.get("pos", Vector3.ZERO) as Vector3
				if has_plinth and ground_solid_bids.has(bid) and p_pos.y <= 0.02:
					p_pos.y += plinth_lift_y
				var p_ry := float(pc.get("rot_y", 0.0))
				var p_px := float(pc.get("pitch_x_deg", 0.0))
				var p_rz := float(pc.get("rot_z_deg", 0.0))
				var p_sc: Vector3 = pc.get("scale", Vector3.ONE) as Vector3
				var is_crown_piece: bool = _ROOF_CROWN_BLOCKS.has(bid)
				var piece_parent: Node3D = h_crown_target if is_crown_piece else hpiv
				var piece_pos: Vector3 = _crown_local_pos(piece_parent, hpiv, h_bldg, p_pos) if is_crown_piece else p_pos
				var p_inst: Node3D = null
				if bid == "roof_skylight_glass":
					p_inst = IsleHouseBlueprintScript.build_skylight_glass_node(catalog, false)
					p_inst.position = piece_pos
					p_inst.rotation_degrees = Vector3(p_px, p_ry, p_rz)
					p_inst.scale = p_sc
					piece_parent.add_child(p_inst)
				else:
					p_inst = _add_catalog_piece(piece_parent, bid, piece_pos, p_ry, p_sc, var_s)
					if p_inst != null and (absf(p_px) > 0.01 or absf(p_rz) > 0.01):
						p_inst.rotation_degrees = Vector3(p_px, p_ry, p_rz)
				if p_inst != null and ground_solid_bids.has(bid):
					if bid == "lantern_pole_wood":
						_add_solid_box_collider(hpiv, "HouseLampSolid_%d" % piece_idx, Vector3(0.36, 2.05, 0.36), Vector3(p_pos.x, p_pos.y + 1.02, p_pos.z))
					else:
						_attach_model_solid_collider(hpiv, p_inst, "HousePieceSolid_%d" % piece_idx, 0.05, 1.65)
				if bool(pc.get("add_flowerbox", false)):
					var fb := IsleHouseBlueprintScript._build_sill_flowerbox(catalog)
					fb.position = p_pos + Vector3(0.0, -0.78, 0.14)
					hpiv.add_child(fb)
				piece_idx += 1
			if bool(plan.get("has_chimney", false)):
				var ch_pos_raw: Vector3 = plan.get("chimney_pos", Vector3.ZERO) as Vector3
				_attach_chimney_smoke(h_crown_target, _crown_local_pos(h_crown_target, hpiv, h_bldg, ch_pos_raw), 1.10)
			var mb_pos: Vector3 = plan.get("mailbox_pos", Vector3(-2.35, 0.0, fz + 0.62)) as Vector3
			if has_plinth:
				mb_pos.y += plinth_lift_y
			_mount_mailbox_with_flag(hpiv, mb_pos, 16.0, bool(hinfo_h["is_hero"]))
			if bool(adj.get("seam_shrub_right", false)):
				var seam_n := _build_eave_seam_joiner(w, h, cx, cz, grp_off.z + fz, adj)
				if seam_n != null:
					root.add_child(seam_n)
			# Soft warm amber porch glow (never bleaches winter snowdrifts!)
			var hl := OmniLight3D.new()
			hl.position = plan.get("light_pos", Vector3(1.18, 2.82, fz + 0.45)) as Vector3
			hl.light_color = Color("#FFAD4E"); hl.light_energy = 0.42; hl.omni_range = 3.4; hl.omni_attenuation = 1.85
			hpiv.add_child(hl)
			if under_c:
				# Cozy roadside renovation notice stake beside mailbox (original house remains 100% live!)
				var sign_x := mb_pos.x - 0.62
				var post := _make_palette_box(Vector3(0.14, 1.05, 0.14), "wood_dark")
				post.position = Vector3(sign_x, 0.525 + plinth_lift_y, mb_pos.z); hpiv.add_child(post)
				var board := _make_palette_box(Vector3(0.84, 0.52, 0.10), "wood_oak")
				board.position = Vector3(sign_x, 0.96 + plinth_lift_y, mb_pos.z + 0.04); hpiv.add_child(board)
				var banner := _make_palette_box(Vector3(0.72, 0.34, 0.04), "fabric_ochre")
				banner.position = Vector3(sign_x, 0.96 + plinth_lift_y, mb_pos.z + 0.10); hpiv.add_child(banner)
				_add_solid_box_collider(hpiv, "RenoStakeSolid", Vector3(0.86, 1.20, 0.28), Vector3(sign_x, 0.60 + plinth_lift_y, mb_pos.z))
		return root

	if kind == "shop_t1":
		var s1_adj := _compute_prop_building_adjacency(p)
		var s1_cfg := IsleHouseBlueprintScript.get_street_facade_config(tile_map, p)
		var s1_span := IsleHouseBlueprintScript.resolve_street_building_span(6.60, float(w) * 2.0, bool(s1_adj.get("connect_left", false)), bool(s1_adj.get("connect_right", false)))
		if bool(s1_adj.get("has_shared_plinth", false)):
			var s1_plinth := _build_shared_street_plinth(w, h, cx, cz, s1_adj)
			if s1_plinth != null:
				root.add_child(s1_plinth)
		var s1_piv := Node3D.new()
		s1_piv.name = "ShopT1Pivot"
		s1_piv.position = Vector3(float(s1_span["offset_x"]), 0.0, -0.58)
		root.add_child(s1_piv)
		_populate_shop_t1_visual(s1_piv, s1_cfg, s1_adj, false)
		if bool(s1_adj.get("seam_shrub_right", false)):
			var s1_seam := _build_eave_seam_joiner(w, h, cx, cz, -0.58 + 2.05, s1_adj)
			if s1_seam != null:
				root.add_child(s1_seam)
		return root

	if kind == "shop_t2":
		var s2_adj := _compute_prop_building_adjacency(p)
		var s2_cfg := IsleHouseBlueprintScript.get_street_facade_config(tile_map, p)
		var s2_span := IsleHouseBlueprintScript.resolve_street_building_span(6.85, float(w) * 2.0, bool(s2_adj.get("connect_left", false)), bool(s2_adj.get("connect_right", false)))
		if bool(s2_adj.get("has_shared_plinth", false)):
			var s2_plinth := _build_shared_street_plinth(w, h, cx, cz, s2_adj)
			if s2_plinth != null:
				root.add_child(s2_plinth)
		var s2_piv := Node3D.new()
		s2_piv.name = "ShopT2Pivot"
		s2_piv.position = Vector3(float(s2_span["offset_x"]), 0.0, -0.58)
		root.add_child(s2_piv)
		_populate_shop_t2_visual(s2_piv, s2_cfg, s2_adj, false)
		if bool(s2_adj.get("seam_shrub_right", false)):
			var s2_seam := _build_eave_seam_joiner(w, h, cx, cz, -0.58 + 2.10, s2_adj)
			if s2_seam != null:
				root.add_child(s2_seam)
		return root

	if kind == "tailor_site":
		for sx in [-3.2, 3.2]:
			for sz in [-2.4, 2.4]:
				var ps := _make_palette_box(Vector3(0.18, 0.82, 0.18), "wood_cedar")
				ps.position = Vector3(sx, 0.41, sz); root.add_child(ps)
		var rp_f := _make_palette_box(Vector3(6.4, 0.06, 0.06), "fabric_coral")
		rp_f.position = Vector3(0.0, 0.58, 2.4); root.add_child(rp_f)
		var b_p := _make_palette_box(Vector3(1.20, 0.72, 0.12), "roof_berry_red")
		b_p.position = Vector3(0.0, 1.15, 2.2); root.add_child(b_p)
		_add_solid_box_collider(root, "TailorSiteSolid", Vector3(6.60, 1.10, 5.00), Vector3(0.0, 0.55, 0.0))
		return root

	if kind == "tailor_shop":
		if catalog != null:
			var ts_adj := _compute_prop_building_adjacency(p)
			var ts_cfg := IsleHouseBlueprintScript.get_street_facade_config(tile_map, p)
			var ts_span := IsleHouseBlueprintScript.resolve_street_building_span(6.50, float(w) * 2.0, bool(ts_adj.get("connect_left", false)), bool(ts_adj.get("connect_right", false)))
			if bool(ts_adj.get("has_shared_plinth", false)):
				var ts_plinth := _build_shared_street_plinth(w, h, cx, cz, ts_adj)
				if ts_plinth != null:
					root.add_child(ts_plinth)
			var ts_piv := Node3D.new()
			ts_piv.name = "TailorShopPivot"
			ts_piv.position = Vector3(float(ts_span["offset_x"]), 0.0, -0.42)
			root.add_child(ts_piv)
			_populate_tailor_shop_visual(ts_piv, ts_cfg, ts_adj, false)
			if bool(ts_adj.get("seam_shrub_right", false)):
				var ts_seam := _build_eave_seam_joiner(w, h, cx, cz, -0.42 + 2.00, ts_adj)
				if ts_seam != null:
					root.add_child(ts_seam)
		return root

	if kind == "cafe_cabin":
		if catalog != null:
			var cf_adj := _compute_prop_building_adjacency(p)
			var cf_cfg := IsleHouseBlueprintScript.get_street_facade_config(tile_map, p)
			var cf_span := IsleHouseBlueprintScript.resolve_street_building_span(6.60, float(w) * 2.0, bool(cf_adj.get("connect_left", false)), bool(cf_adj.get("connect_right", false)))
			if bool(cf_adj.get("has_shared_plinth", false)):
				var cf_plinth := _build_shared_street_plinth(w, h, cx, cz, cf_adj)
				if cf_plinth != null:
					root.add_child(cf_plinth)
			var cf_piv := Node3D.new()
			cf_piv.name = "CafeCabinPivot"
			cf_piv.position = Vector3(float(cf_span["offset_x"]), 0.0, -0.66)
			root.add_child(cf_piv)
			_populate_cafe_cabin_visual(cf_piv, p, cf_cfg, cf_adj, false)
			if bool(cf_adj.get("seam_shrub_right", false)):
				var cf_seam := _build_eave_seam_joiner(w, h, cx, cz, -0.66 + 1.95, cf_adj)
				if cf_seam != null:
					root.add_child(cf_seam)
		return root

	if kind == "harbor_arch_wing" or kind == "harbor_pavilion_backdrop":
		# Invisible 2D tile nav footprint paired with harbor_port_arch's wing colliders or harbor_hill_pavilion's backdrop collider.
		return root

	if kind == "harbor_port_arch":
		# Phase 5 Landmark A: Shallow Walk-Through South Pier Gatehouse ("港务拱门门楼", depth = 1.42m <= 1.5m -> <0.5s transit!)
		if catalog != null:
			var arch_piv := Node3D.new()
			arch_piv.name = "HarborPortArchPivot"
			root.add_child(arch_piv)
			var arch_spec := {
				"id": "harbor_port_arch_bldg",
				"pos": [0.0, 0.0, 0.0],
				"width_m": 10.8,
				"depth_m": 1.42,
				"floors": 1,
				"floor_height_m": 3.80,
				"plinth_height_m": 0.62,
				"roof_type": "gable_wide",
				"roof_height_m": 1.56,
				"pass_through_arch": true,
				"arch_width_m": 5.4,
				"arch_height_m": 3.35,
				"wing_mode": "none",
				"theme": "harbor_navy_inn",
				"wall_ramp": "wall_cream",
				"trim_ramp": "wood_dark",
				"roof_ramp": "roof_slate_blue",
				"roof_alt_ramp": "roof_terracotta",
			}
			var arch_bldg := OutdoorBuildingBuilder.build_building_node(arch_spec, catalog)
			arch_piv.add_child(arch_bldg)
			_register_building_roof_group(arch_bldg, false)
			root.set_meta("arch_depth_m", float(arch_spec["depth_m"]))
			var fz_a := OutdoorBuildingBuilder.compute_front_wall_local_z(arch_spec, 0)
			# Compact striped harbor eaves awnings flanking ONLY the solid wings (never over the central archway!)
			for sx_a in [-3.95, 3.95]:
				if catalog.has_block("awning_striped_cafe_3m"):
					_add_catalog_piece(arch_piv, "awning_striped_cafe_3m", Vector3(sx_a, 3.24, fz_a + 0.04), 0.0, Vector3(0.82, 0.92, 0.68), "teal_stripe")
					_add_catalog_piece(arch_piv, "awning_striped_cafe_3m", Vector3(sx_a, 3.24, -fz_a - 0.04), 180.0, Vector3(0.82, 0.92, 0.68), "teal_stripe")
				else:
					var eave_b := _make_palette_box(Vector3(2.45, 0.16, 0.64), "roof_terracotta")
					eave_b.position = Vector3(sx_a, 3.20, fz_a + 0.32)
					arch_piv.add_child(eave_b)
			for fz_sign: float in [-1.0, 1.0]:
				var plaque_z: float = fz_sign * (fz_a + 0.12)
				var sg_frame := _make_palette_box(Vector3(3.10, 0.54, 0.12), "wood_dark")
				sg_frame.position = Vector3(0.0, 3.92, plaque_z)
				arch_piv.add_child(sg_frame)
				var sg_inlay := _make_palette_box(Vector3(2.82, 0.36, 0.14), "fabric_navy")
				sg_inlay.position = Vector3(0.0, 3.92, plaque_z + fz_sign * 0.02)
				arch_piv.add_child(sg_inlay)
				var sg_crest := _make_palette_box(Vector3(0.32, 0.24, 0.16), "brass_gold")
				sg_crest.position = Vector3(0.0, 3.92, plaque_z + fz_sign * 0.04)
				arch_piv.add_child(sg_crest)
			# Warm iron wall lanterns + OmniLight3Ds flanking the archway on pier-facing side
			for lx_a in [-2.92, 2.92]:
				_add_catalog_piece(arch_piv, "lantern_wall_iron", Vector3(lx_a, 2.72, fz_a + 0.06), 0.0, Vector3.ONE * 1.00)
				var alt := OmniLight3D.new()
				alt.position = Vector3(lx_a, 2.90, fz_a + 0.56)
				alt.light_color = Color("#FFBC64")
				alt.light_energy = 0.56
				alt.omni_range = 5.4
				alt.omni_attenuation = 1.65
				alt.shadow_enabled = false
				arch_piv.add_child(alt)
			var arch_crown := OutdoorBuildingBuilder.compute_crown_placement(arch_spec, "roof_weathervane_spire", 1.18)
			var arch_crown_target := _get_crown_mount_target(arch_piv, arch_bldg)
			_add_catalog_piece(arch_crown_target, "roof_weathervane_spire", _crown_local_pos(arch_crown_target, arch_piv, arch_bldg, arch_crown["pos"] as Vector3), float(arch_crown["rot_y"]), Vector3.ONE * 1.18)
			_merge_static_landmark_meshes(arch_piv, "HarborPortArchStatic", [arch_bldg])
		return root

	if kind == "harbor_hill_pavilion":
		# Phase 5 Landmark B: South-Facing Open Stage Timber Pavilion ("面南敞亭 · 山坡木凉亭")
		# - Shallow 10.2m x 4.0m hip_pavilion roof shifted NORTH over cz=28.8..30.8 (south eave at local z=-0.43m, y=3.79m)
		# - Northern covered half houses ornate lattice-window back screen (花窗背墙), carved tea counter (茶台) + tea set,
		#   and decorative backed benches, strictly blocked by PavilionBackdropSolid (cz=28..30) so characters never hide under roof!
		# - Sunny south-eave verandah (cz=31..33) hosts all seatable benches & stone tea stools facing South with 0% occlusion!
		if catalog != null:
			var pav_piv := Node3D.new()
			pav_piv.name = "HarborHillPavilionPivot"
			root.add_child(pav_piv)
			var pav_roof_z := -2.85
			var pav_spec := {
				"id": "harbor_hill_pavilion_bldg",
				"pos": [0.0, 0.0, pav_roof_z],
				"width_m": 10.2,
				"depth_m": 4.0,
				"floors": 1,
				"floor_height_m": 3.55,
				"plinth_height_m": 0.24,
				"roof_type": "hip_pavilion",
				"roof_height_m": 1.95,
				"open_pavilion": true,
				"wing_mode": "none",
				"theme": "timber_cream",
				"trim_ramp": "wood_cedar",
				"roof_ramp": "roof_moss_green",
				"roof_alt_ramp": "wood_dark",
			}
			var pav_node := OutdoorBuildingBuilder.build_building_node(pav_spec, catalog)
			pav_piv.add_child(pav_node)
			_register_building_roof_group(pav_node, false)
			root.set_meta("pavilion_roof_depth_m", float(pav_spec["depth_m"]))
			root.set_meta("pavilion_south_eave_local_z", pav_roof_z + float(pav_spec["depth_m"]) * 0.5 + 0.42)

			# Unified low stone-bordered timber stage deck visually linking north tea backdrop & south verandah seating!
			var deck_stone := _make_palette_box(Vector3(10.6, 0.05, 5.95), "stone_warm")
			deck_stone.position = Vector3(0.0, 0.02, -1.95)
			pav_piv.add_child(deck_stone)
			var deck_wood := _make_palette_box(Vector3(10.0, 0.04, 5.45), "wood_oak")
			deck_wood.position = Vector3(0.0, 0.045, -1.95)
			pav_piv.add_child(deck_wood)

			# Ornate 3-bay wooden lattice-window back screen (花窗背墙) along the northern covered edge (z = -4.60m)
			var back_z := -4.60
			var wainscot := _make_palette_box(Vector3(9.60, 1.02, 0.16), "wood_cedar")
			wainscot.position = Vector3(0.0, 0.72, back_z)
			pav_piv.add_child(wainscot)
			var top_beam := _make_palette_box(Vector3(9.72, 0.22, 0.22), "wood_dark")
			top_beam.position = Vector3(0.0, 3.44, back_z)
			pav_piv.add_child(top_beam)
			var mid_rail := _make_palette_box(Vector3(9.64, 0.14, 0.20), "wood_dark")
			mid_rail.position = Vector3(0.0, 1.24, back_z)
			pav_piv.add_child(mid_rail)
			for mx_p in [-4.72, -1.62, 1.62, 4.72]:
				var mull := _make_palette_box(Vector3(0.18, 3.28, 0.22), "wood_dark")
				mull.position = Vector3(mx_p, 1.88, back_z)
				pav_piv.add_child(mull)
			for bay_cx in [-3.17, 0.0, 3.17]:
				var shoji := _make_palette_box(Vector3(2.92, 2.04, 0.07), "wall_cream")
				shoji.position = Vector3(bay_cx, 2.32, back_z - 0.02)
				pav_piv.add_child(shoji)
				# Horizontal & vertical cedar lattice muntin bars (花窗格栅)
				for ly_b in [1.72, 2.32, 2.92]:
					var h_bar := _make_palette_box(Vector3(2.94, 0.07, 0.12), "wood_cedar")
					h_bar.position = Vector3(bay_cx, ly_b, back_z + 0.02)
					pav_piv.add_child(h_bar)
				for lx_off in [-0.96, -0.32, 0.32, 0.96]:
					var v_bar := _make_palette_box(Vector3(0.07, 2.06, 0.12), "wood_cedar")
					v_bar.position = Vector3(bay_cx + lx_off, 2.32, back_z + 0.02)
					pav_piv.add_child(v_bar)
				# Decorative circular lattice medallion in center of each bay
				var med_ring := _make_palette_box(Vector3(0.72, 0.72, 0.14), "wood_dark")
				med_ring.position = Vector3(bay_cx, 2.32, back_z + 0.03)
				med_ring.rotation_degrees.z = 45.0
				pav_piv.add_child(med_ring)
				var med_in := _make_palette_box(Vector3(0.50, 0.50, 0.16), "wall_cream")
				med_in.position = Vector3(bay_cx, 2.32, back_z + 0.04)
				med_in.rotation_degrees.z = 45.0
				pav_piv.add_child(med_in)

			# Decorative carved timber tea-preparation counter (茶台) + teapot & cups centered in north backdrop!
			var tea_z := -3.15
			var tc_body := _make_palette_box(Vector3(2.64, 0.78, 0.92), "wood_dark")
			tc_body.position = Vector3(0.0, 0.48, tea_z)
			pav_piv.add_child(tc_body)
			var tc_top := _make_palette_box(Vector3(2.86, 0.10, 1.06), "wood_cedar")
			tc_top.position = Vector3(0.0, 0.90, tea_z)
			pav_piv.add_child(tc_top)
			for slat_i in range(7):
				var sl_x := -1.08 + float(slat_i) * 0.36
				var sl_b := _make_palette_box(Vector3(0.08, 0.64, 0.06), "wood_oak")
				sl_b.position = Vector3(sl_x, 0.48, tea_z + 0.46)
				pav_piv.add_child(sl_b)
			if catalog.has_block("prop_teapot_cups"):
				_add_catalog_piece(pav_piv, "prop_teapot_cups", Vector3(-0.35, 0.95, tea_z + 0.05), 14.0, Vector3.ONE * 1.18)
			else:
				var tp_b := _make_palette_box(Vector3(0.32, 0.24, 0.32), "terracotta_pot")
				tp_b.position = Vector3(-0.30, 1.07, tea_z)
				pav_piv.add_child(tp_b)
			var tea_tray := _make_palette_box(Vector3(0.68, 0.05, 0.44), "wood_dark")
			tea_tray.position = Vector3(0.58, 0.97, tea_z + 0.04)
			pav_piv.add_child(tea_tray)
			for cup_off in [-0.18, 0.04, 0.24]:
				var cup_m := _make_palette_box(Vector3(0.12, 0.11, 0.12), "wall_cream")
				cup_m.position = Vector3(0.58 + cup_off, 1.05, tea_z + 0.04)
				pav_piv.add_child(cup_m)

			# Decorative backed timber backdrop benches flanking the tea counter against the lattice screen (scenic only!)
			for bench_sx in [-3.15, 3.15]:
				var db_seat := _make_palette_box(Vector3(2.15, 0.10, 0.64), "wood_oak")
				db_seat.position = Vector3(bench_sx, 0.56, -3.72)
				pav_piv.add_child(db_seat)
				var db_back := _make_palette_box(Vector3(2.15, 0.62, 0.10), "wood_cedar")
				db_back.position = Vector3(bench_sx, 0.92, -4.00)
				pav_piv.add_child(db_back)
				for leg_off in [-0.88, 0.88]:
					var db_leg := _make_palette_box(Vector3(0.12, 0.52, 0.56), "wood_dark")
					db_leg.position = Vector3(bench_sx + leg_off, 0.28, -3.72)
					pav_piv.add_child(db_leg)
				var cush := _make_palette_box(Vector3(0.62, 0.10, 0.48), "fabric_ochre")
				cush.position = Vector3(bench_sx, 0.65, -3.70)
				pav_piv.add_child(cush)

			# Solid 3D StaticBody3D aligned 1:1 with the 5x3 (10m x 6m) harbor_hill_pavilion_backdrop nav block (cz=28..30, local z in [-6.95, -1.05])
			_add_solid_box_collider(pav_piv, "PavilionBackdropSolid", Vector3(10.0, 3.6, 5.90), Vector3(0.0, 1.80, -4.00))
			_merge_static_landmark_meshes(pav_piv, "HarborHillPavilionBackdropStatic", [pav_node])
		return root

	if kind == "harbor_grand_lighthouse":
		# Phase 5 Landmark C: East Coastal Headland Stone-Plinth Grand Lighthouse ("海港大灯塔", ~10.6m tall!)
		if catalog != null:
			var lh_piv := Node3D.new()
			lh_piv.name = "HarborGrandLighthousePivot"
			root.add_child(lh_piv)
			var base_spec := {
				"id": "harbor_lighthouse_base",
				"pos": [0.0, 0.0, 0.0],
				"width_m": 4.8,
				"depth_m": 4.8,
				"floors": 1,
				"floor_height_m": 2.45,
				"plinth_height_m": 0.72,
				"roof_type": "flat_parapet",
				"roof_height_m": 0.62,
				"wing_mode": "none",
				"theme": "stone_cottage",
				"wall_ramp": "stone_warm",
				"trim_ramp": "stone_slate",
				"roof_ramp": "stone_field",
				"roof_alt_ramp": "roof_terracotta",
			}
			var lh_base := OutdoorBuildingBuilder.build_building_node(base_spec, catalog)
			lh_piv.add_child(lh_base)
			# Keeper stone doorway on west-facing side (facing Harbor plaza & benches)
			var k_door := _make_palette_box(Vector3(0.16, 1.75, 1.08), "wood_dark")
			k_door.position = Vector3(-2.44, 1.60, 0.0)
			lh_piv.add_child(k_door)
			var k_lintel := _make_palette_box(Vector3(0.24, 0.22, 1.36), "stone_slate")
			k_lintel.position = Vector3(-2.46, 2.52, 0.0)
			lh_piv.add_child(k_lintel)

			# Multi-tier tapered white & coral-banded masonry tower rising from y=3.15m to y=8.55m
			var tier_defs := [
				{"w": 2.90, "h": 1.12, "y": 3.70, "ramp": "wall_cream"},
				{"w": 2.66, "h": 1.08, "y": 4.78, "ramp": "roof_terracotta"},
				{"w": 2.42, "h": 1.08, "y": 5.84, "ramp": "wall_cream"},
				{"w": 2.18, "h": 1.08, "y": 6.90, "ramp": "roof_terracotta"},
				{"w": 1.96, "h": 1.04, "y": 7.94, "ramp": "wall_cream"},
			]
			for ti in range(tier_defs.size()):
				var td := tier_defs[ti] as Dictionary
				var tw := float(td["w"])
				var th := float(td["h"])
				var ty := float(td["y"])
				var rmp := String(td["ramp"])
				var t_sq := _make_palette_box(Vector3(tw, th, tw), rmp)
				t_sq.position = Vector3(0.0, ty, 0.0)
				lh_piv.add_child(t_sq)
				var t_oct := _make_palette_box(Vector3(tw * 0.94, th * 0.98, tw * 0.94), rmp)
				t_oct.position = Vector3(0.0, ty, 0.0)
				t_oct.rotation.y = PI * 0.25
				lh_piv.add_child(t_oct)
				if ti == 1 or ti == 3:
					for p_ang in [0.0, 90.0, 180.0, 270.0]:
						var rad := deg_to_rad(p_ang)
						var pw_box := _make_palette_box(Vector3(0.32, 0.44, 0.14), "wood_dark")
						pw_box.position = Vector3(sin(rad) * (tw * 0.5 + 0.03), ty, cos(rad) * (tw * 0.5 + 0.03))
						pw_box.rotation_degrees.y = p_ang
						lh_piv.add_child(pw_box)

			# Cantilevered watch gallery deck & brass perimeter railing at y=8.55m
			var gal_deck := _make_palette_box(Vector3(2.86, 0.22, 2.86), "stone_slate")
			gal_deck.position = Vector3(0.0, 8.56, 0.0)
			lh_piv.add_child(gal_deck)
			for s_g in [-1.0, 1.0]:
				var rail_x := _make_palette_box(Vector3(2.82, 0.10, 0.10), "brass_gold")
				rail_x.position = Vector3(0.0, 9.18, s_g * 1.36)
				lh_piv.add_child(rail_x)
				var rail_z := _make_palette_box(Vector3(0.10, 0.10, 2.82), "brass_gold")
				rail_z.position = Vector3(s_g * 1.36, 9.18, 0.0)
				lh_piv.add_child(rail_z)
				for s_g2 in [-1.0, 1.0]:
					var rpost := _make_palette_box(Vector3(0.11, 0.62, 0.11), "iron_dark")
					rpost.position = Vector3(s_g * 1.34, 8.94, s_g2 * 1.34)
					lh_piv.add_child(rpost)

			# Glowing Glass Beacon Lantern Room + Slate Cupola Roof + Brass Finial Spire (~10.8m total height!)
			var glass_core := _make_box_mesh(Vector3(1.42, 1.18, 1.42), Color("#FFE294"), true)
			glass_core.position = Vector3(0.0, 9.26, 0.0)
			lh_piv.add_child(glass_core)
			for m_sx in [-0.72, 0.72]:
				for m_sz in [-0.72, 0.72]:
					var mull := _make_palette_box(Vector3(0.14, 1.24, 0.14), "iron_dark")
					mull.position = Vector3(m_sx, 9.26, m_sz)
					lh_piv.add_child(mull)
			var cup_base := _make_palette_box(Vector3(1.96, 0.24, 1.96), "roof_slate_blue")
			cup_base.position = Vector3(0.0, 9.96, 0.0)
			lh_piv.add_child(cup_base)
			var cup_mid := _make_palette_box(Vector3(1.32, 0.36, 1.32), "roof_slate_blue")
			cup_mid.position = Vector3(0.0, 10.22, 0.0)
			lh_piv.add_child(cup_mid)
			var cup_finial := _make_palette_box(Vector3(0.18, 0.52, 0.18), "brass_gold")
			cup_finial.position = Vector3(0.0, 10.62, 0.0)
			lh_piv.add_child(cup_finial)

			# Warm Nighttime Coastal Beacon OmniLight3D
			var beacon_lt := OmniLight3D.new()
			beacon_lt.name = "LighthouseBeaconLight"
			beacon_lt.position = Vector3(0.0, 9.35, 0.0)
			beacon_lt.light_color = Color("#FFD47A")
			beacon_lt.light_energy = 0.96
			beacon_lt.omni_range = 11.5
			beacon_lt.omni_attenuation = 1.45
			beacon_lt.shadow_enabled = false
			lh_piv.add_child(beacon_lt)

			_merge_static_landmark_meshes(lh_piv, "HarborGrandLighthouseStatic", [lh_base, glass_core])
		return root

	if kind == "harbor_clock_tower":
		# Phase 6 Landmark D: Harbor Stone & Timber Clock Tower ("港务钟楼", ~9.8m tall, cx=59..60, cz=49..50)
		# Real-time UTC+8 rotating hands at y=6.90m, NYE countdown LED mount directly below dial at y=5.25m,
		# 4-sided open timber belfry with swinging brass bell at y=8.22m, slate spire + brass weathervane at y=9.78m.
		var ct_piv := Node3D.new()
		ct_piv.name = "HarborClockTowerPivot"
		root.add_child(ct_piv)

		# 1. Granite Ashlar Plinth (y = 0.0 .. 1.96 m) + arched walnut service door on south face
		var foot := _make_palette_box(Vector3(3.40, 0.42, 3.40), "stone_slate")
		foot.position = Vector3(0.0, 0.21, 0.0); ct_piv.add_child(foot)
		var base_b := _make_palette_box(Vector3(3.04, 1.44, 3.04), "stone_warm")
		base_b.position = Vector3(0.0, 1.14, 0.0); ct_piv.add_child(base_b)
		var base_corn := _make_palette_box(Vector3(3.26, 0.20, 3.26), "stone_slate")
		base_corn.position = Vector3(0.0, 1.94, 0.0); ct_piv.add_child(base_corn)
		var s_door := _make_palette_box(Vector3(0.96, 1.32, 0.14), "wood_dark")
		s_door.position = Vector3(0.0, 1.08, 1.50); ct_piv.add_child(s_door)
		var s_door_trim := _make_palette_box(Vector3(1.16, 0.18, 0.18), "stone_slate")
		s_door_trim.position = Vector3(0.0, 1.76, 1.51); ct_piv.add_child(s_door_trim)
		var s_knob := _make_palette_box(Vector3(0.10, 0.16, 0.10), "brass_gold")
		s_knob.position = Vector3(0.28, 1.04, 1.58); ct_piv.add_child(s_knob)

		# 2. Walnut & Cedar Framed Tower Shaft (y = 2.04 .. 7.68 m)
		var shaft := _make_palette_box(Vector3(2.54, 5.64, 2.54), "wall_cream")
		shaft.position = Vector3(0.0, 4.86, 0.0); ct_piv.add_child(shaft)
		for cx_p in [-1.24, 1.24]:
			for cz_p in [-1.24, 1.24]:
				var pil := _make_palette_box(Vector3(0.26, 5.68, 0.26), "wood_cedar")
				pil.position = Vector3(cx_p, 4.86, cz_p); ct_piv.add_child(pil)
		for band_y in [3.86, 5.88, 7.62]:
			var band := _make_palette_box(Vector3(2.86, 0.20, 2.86), "wood_dark")
			band.position = Vector3(0.0, band_y, 0.0); ct_piv.add_child(band)
		# Lower lancet timber louvers on south/east/west faces
		for l_ang in [0.0, 90.0, 270.0]:
			var l_rad := deg_to_rad(l_ang)
			var l_fr := _make_palette_box(Vector3(0.56, 1.02, 0.14), "wood_dark")
			l_fr.position = Vector3(sin(l_rad) * 1.28, 2.94, cos(l_rad) * 1.28)
			l_fr.rotation_degrees.y = l_ang
			ct_piv.add_child(l_fr)
			var l_in := _make_palette_box(Vector3(0.38, 0.84, 0.16), "roof_slate_blue")
			l_in.position = Vector3(sin(l_rad) * 1.29, 2.94, cos(l_rad) * 1.29)
			l_in.rotation_degrees.y = l_ang
			ct_piv.add_child(l_in)

		# Corner warm brass wind-lanterns (connected to outdoor night lighting budget!)
		for lx_c in [-1.42, 1.42]:
			var brk := _make_palette_box(Vector3(0.28, 0.10, 0.28), "iron_dark")
			brk.position = Vector3(lx_c * 0.94, 3.84, 1.38); ct_piv.add_child(brk)
			var l_cap := _make_palette_box(Vector3(0.28, 0.10, 0.28), "brass_gold")
			l_cap.position = Vector3(lx_c, 3.74, 1.44); ct_piv.add_child(l_cap)
			var l_gl := _make_box_mesh(Vector3(0.22, 0.30, 0.22), Color("#FFD884"), true)
			l_gl.position = Vector3(lx_c, 3.54, 1.44); ct_piv.add_child(l_gl)
			var l_bot := _make_palette_box(Vector3(0.24, 0.08, 0.24), "brass_gold")
			l_bot.position = Vector3(lx_c, 3.36, 1.44); ct_piv.add_child(l_bot)
			var c_lt := OmniLight3D.new()
			c_lt.name = "ClockTowerLantern_%s" % ("W" if lx_c < 0.0 else "E")
			c_lt.position = Vector3(lx_c, 3.55, 1.88)
			c_lt.light_color = Color("#FFBF62")
			c_lt.light_energy = 0.62
			c_lt.omni_range = 6.2
			c_lt.omni_attenuation = 1.55
			c_lt.shadow_enabled = false
			ct_piv.add_child(c_lt)

		# 3. South-Facing Large Ivory & Brass Physical Clock Face (center y = 6.90 m, +Z facing camera!)
		var dial_center := Vector3(0.0, 6.90, 1.34)
		var bezel_mi := MeshInstance3D.new()
		var bez_cyl := CylinderMesh.new()
		bez_cyl.top_radius = 0.98
		bez_cyl.bottom_radius = 0.98
		bez_cyl.height = 0.16
		bez_cyl.radial_segments = 16
		bezel_mi.mesh = bez_cyl
		bezel_mi.rotation_degrees.x = 90.0
		bezel_mi.position = dial_center
		var bez_mat := StandardMaterial3D.new()
		bez_mat.albedo_color = Color("#D8B056")
		bez_mat.roughness = 0.45
		bezel_mi.material_override = bez_mat
		ct_piv.add_child(bezel_mi)

		var dial_mi := MeshInstance3D.new()
		dial_mi.name = "HarborClockDialFace"
		var dial_cyl := CylinderMesh.new()
		dial_cyl.top_radius = 0.86
		dial_cyl.bottom_radius = 0.86
		dial_cyl.height = 0.12
		dial_cyl.radial_segments = 16
		dial_mi.mesh = dial_cyl
		dial_mi.rotation_degrees.x = 90.0
		dial_mi.position = dial_center + Vector3(0.0, 0.0, 0.04)
		var dial_mat := StandardMaterial3D.new()
		dial_mat.albedo_color = Color("#FAF4E6")
		dial_mat.emission_enabled = true
		dial_mat.emission = Color("#F5E8CE")
		dial_mat.emission_energy_multiplier = 0.35
		dial_mi.material_override = dial_mat
		ct_piv.add_child(dial_mi)

		# 12 Hour Tick Marks (warm espresso #3A2A22 / #5B4638, zero pure black!)
		for h_idx in range(12):
			var ang_h := float(h_idx) * TAU / 12.0
			var is_card := (h_idx % 3 == 0)
			var tick_w := 0.075 if is_card else 0.052
			var tick_len := 0.18 if is_card else 0.11
			var tick_r := 0.72 if is_card else 0.75
			var tick := _make_box_mesh(Vector3(tick_w, tick_len, 0.04), Color("#3A2A22") if is_card else Color("#5B4638"), true)
			tick.position = dial_center + Vector3(sin(ang_h) * tick_r, cos(ang_h) * tick_r, 0.11)
			tick.rotation.z = -ang_h
			ct_piv.add_child(tick)

		# Real Rotating Hour & Minute Hands
		var hr_piv := Node3D.new()
		hr_piv.name = "HarborClockHourHand"
		hr_piv.position = dial_center + Vector3(0.0, 0.0, 0.14)
		var hr_bar := _make_box_mesh(Vector3(0.09, 0.48, 0.04), Color("#3A2A22"), true)
		hr_bar.position = Vector3(0.0, 0.19, 0.0)
		hr_piv.add_child(hr_bar)
		ct_piv.add_child(hr_piv)

		var min_piv := Node3D.new()
		min_piv.name = "HarborClockMinHand"
		min_piv.position = dial_center + Vector3(0.0, 0.0, 0.17)
		var min_bar := _make_box_mesh(Vector3(0.065, 0.68, 0.04), Color("#4A342B"), true)
		min_bar.position = Vector3(0.0, 0.28, 0.0)
		min_piv.add_child(min_bar)
		ct_piv.add_child(min_piv)

		var pin_cap := _make_box_mesh(Vector3(0.14, 0.14, 0.07), Color("#E5BD58"), true)
		pin_cap.position = dial_center + Vector3(0.0, 0.0, 0.20)
		ct_piv.add_child(pin_cap)

		var dial_lt := OmniLight3D.new()
		dial_lt.name = "ClockTowerDialLight"
		dial_lt.position = dial_center + Vector3(0.0, 0.12, 0.66)
		dial_lt.light_color = Color("#FFE296")
		dial_lt.light_energy = 0.52
		dial_lt.omni_range = 4.6
		dial_lt.omni_attenuation = 1.65
		dial_lt.shadow_enabled = false
		ct_piv.add_child(dial_lt)

		# 4. Mounted NYE LED Countdown Board Holder directly below dial (y = 5.25 m, visible strictly during NYE window!)
		var board_holder := Node3D.new()
		board_holder.name = "HarborClockCountdownMount"
		board_holder.position = Vector3(0.0, 5.25, 1.38)
		board_holder.visible = false
		var b_frame := _make_box_mesh(Vector3(2.74, 1.12, 0.18), Color("#4E3C32"))
		board_holder.add_child(b_frame)
		var b_top := _make_box_mesh(Vector3(2.86, 0.14, 0.24), Color("#F8D466"), true)
		b_top.position = Vector3(0.0, 0.60, 0.02); board_holder.add_child(b_top)
		var b_bot := _make_box_mesh(Vector3(2.80, 0.10, 0.22), Color("#D8B056"), true)
		b_bot.position = Vector3(0.0, -0.58, 0.02); board_holder.add_child(b_bot)
		if _harbor_clock_led_img == null:
			_harbor_clock_led_img = Image.create_empty(96, 32, false, Image.FORMAT_RGBA8)
		_harbor_clock_led_tex = ImageTexture.create_from_image(_harbor_clock_led_img)
		var b_screen := MeshInstance3D.new()
		b_screen.name = "HarborClockCountdownScreen"
		var b_qm := QuadMesh.new()
		b_qm.size = Vector2(2.48, 0.88)
		b_screen.mesh = b_qm
		b_screen.position = Vector3(0.0, 0.0, 0.115)
		var b_smat := StandardMaterial3D.new()
		b_smat.albedo_texture = _harbor_clock_led_tex
		b_smat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		b_smat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		b_screen.material_override = b_smat
		board_holder.add_child(b_screen)
		var b_lt := OmniLight3D.new()
		b_lt.name = "HarborClockBoardLight"
		b_lt.position = Vector3(0.0, 0.0, 0.85)
		b_lt.light_color = Color("#FFE288")
		b_lt.light_energy = 0.72
		b_lt.omni_range = 6.8
		b_lt.omni_attenuation = 1.50
		b_lt.shadow_enabled = false
		b_lt.visible = false
		b_lt.set_meta("harbor_clock_board_light", true)
		board_holder.add_child(b_lt)
		ct_piv.add_child(board_holder)

		# 5. Open 4-Sided Timber Belfry (y = 7.70 .. 8.80 m) with Hanging Swinging Brass Bell (y = 8.22 m)
		for bx_p in [-1.04, 1.04]:
			for bz_p in [-1.04, 1.04]:
				var bpost := _make_palette_box(Vector3(0.22, 1.12, 0.22), "wood_cedar")
				bpost.position = Vector3(bx_p, 8.24, bz_p); ct_piv.add_child(bpost)
		for s_b in [-1.0, 1.0]:
			var r_x := _make_palette_box(Vector3(2.20, 0.14, 0.14), "wood_dark")
			r_x.position = Vector3(0.0, 7.82, s_b * 1.04); ct_piv.add_child(r_x)
			var r_z := _make_palette_box(Vector3(0.14, 0.14, 2.20), "wood_dark")
			r_z.position = Vector3(s_b * 1.04, 7.82, 0.0); ct_piv.add_child(r_z)
		var belfry_eave := _make_palette_box(Vector3(2.68, 0.18, 2.68), "wood_dark")
		belfry_eave.position = Vector3(0.0, 8.78, 0.0); ct_piv.add_child(belfry_eave)

		var bell_piv := Node3D.new()
		bell_piv.name = "HarborClockBellPivot"
		bell_piv.position = Vector3(0.0, 8.66, 0.0)
		var bell_yoke := _make_palette_box(Vector3(0.76, 0.14, 0.20), "wood_dark")
		bell_yoke.position = Vector3(0.0, -0.06, 0.0); bell_piv.add_child(bell_yoke)
		var bell_crown := _make_palette_box(Vector3(0.42, 0.24, 0.42), "brass_gold")
		bell_crown.position = Vector3(0.0, -0.26, 0.0); bell_piv.add_child(bell_crown)
		var bell_waist := _make_palette_box(Vector3(0.58, 0.28, 0.58), "brass_gold")
		bell_waist.position = Vector3(0.0, -0.44, 0.0); bell_piv.add_child(bell_waist)
		var bell_lip := _make_palette_box(Vector3(0.76, 0.16, 0.76), "brass_gold")
		bell_lip.position = Vector3(0.0, -0.60, 0.0); bell_piv.add_child(bell_lip)
		var bell_clap := _make_palette_box(Vector3(0.18, 0.16, 0.18), "wood_dark")
		bell_clap.position = Vector3(0.0, -0.70, 0.0); bell_piv.add_child(bell_clap)
		ct_piv.add_child(bell_piv)

		var belfry_lt := OmniLight3D.new()
		belfry_lt.name = "ClockTowerBelfryLight"
		belfry_lt.position = Vector3(0.0, 8.32, 0.0)
		belfry_lt.light_color = Color("#FFD074")
		belfry_lt.light_energy = 0.54
		belfry_lt.omni_range = 4.8
		belfry_lt.omni_attenuation = 1.55
		belfry_lt.shadow_enabled = false
		ct_piv.add_child(belfry_lt)

		# 6. Stepped Slate Spire & Brass Weathervane Finial (top y = 9.78 m)
		var sp1 := _make_palette_box(Vector3(2.68, 0.26, 2.68), "roof_slate_blue")
		sp1.position = Vector3(0.0, 8.98, 0.0); ct_piv.add_child(sp1)
		var sp2 := _make_palette_box(Vector3(1.94, 0.28, 1.94), "roof_slate_blue")
		sp2.position = Vector3(0.0, 9.22, 0.0); ct_piv.add_child(sp2)
		var sp3 := _make_palette_box(Vector3(1.16, 0.26, 1.16), "roof_slate_blue")
		sp3.position = Vector3(0.0, 9.44, 0.0); ct_piv.add_child(sp3)
		var sp4 := _make_palette_box(Vector3(0.48, 0.18, 0.48), "roof_slate_blue")
		sp4.position = Vector3(0.0, 9.60, 0.0); ct_piv.add_child(sp4)
		var vane_rod := _make_palette_box(Vector3(0.10, 0.34, 0.10), "brass_gold")
		vane_rod.position = Vector3(0.0, 9.66, 0.0); ct_piv.add_child(vane_rod)
		var vane_arm := _make_palette_box(Vector3(0.76, 0.08, 0.08), "brass_gold")
		vane_arm.position = Vector3(0.0, 9.74, 0.0); ct_piv.add_child(vane_arm)

		_add_solid_box_collider(ct_piv, "HarborClockTowerSolid", Vector3(3.40, 8.0, 3.40), Vector3(0.0, 4.0, 0.0))
		_merge_static_landmark_meshes(ct_piv, "HarborClockTowerStatic", [bezel_mi, dial_mi, hr_piv, min_piv, pin_cap, board_holder, bell_piv])

		_harbor_clock_tower_root = ct_piv
		_harbor_clock_hour_hand = hr_piv
		_harbor_clock_min_hand = min_piv
		_harbor_clock_bell_pivot = bell_piv
		_harbor_clock_board_holder = board_holder
		_harbor_clock_led_light = b_lt
		_harbor_clock_led_last_txt = ""
		if not _harbor_clock_last_dt.is_empty():
			sync_harbor_clock_tower(_harbor_clock_last_dt, _harbor_clock_nye_active, _harbor_clock_nye_text, _harbor_clock_nye_celeb)
		return root

	if kind == "harbor_photo_stage_wing":
		# Phase 6 Split-Wing 3-Tier Open-Air Group Photo Stage ("合影台", ZERO roof/canopy, cedar + brass trim!)
		# Centered at cx=51..54 (wx=-6.0, wz=+18.0) or cx=58..61 (wx=+8.0, wz=+18.0), local Z aligned to tier centers:
		#   tier 0 (front south): local z=+1.65 (y=+0.12m), tier 1 (mid): z=+0.45 (y=+0.62m), tier 2 (back north): z=-0.75 (y=+1.12m)
		var st_piv := Node3D.new()
		st_piv.name = "HarborPhotoStageWingPivot"
		root.add_child(st_piv)
		var deck_w := 8.36
		var tier_specs := [
			{"z": 1.65, "d": 1.20, "h": 0.12, "ramp": "wood_oak"},
			{"z": 0.45, "d": 1.20, "h": 0.62, "ramp": "wood_cedar"},
			{"z": -0.75, "d": 1.20, "h": 1.12, "ramp": "wood_oak"},
		]
		for ts in tier_specs:
			var tz := float(ts["z"])
			var td := float(ts["d"])
			var th := float(ts["h"])
			var body := _make_palette_box(Vector3(deck_w, th, td), String(ts["ramp"]))
			body.position = Vector3(0.0, th * 0.5, tz)
			st_piv.add_child(body)
			# Gleaming brass front step nosing strip along south lip
			var lip := _make_palette_box(Vector3(deck_w + 0.04, 0.05, 0.06), "brass_gold")
			lip.position = Vector3(0.0, th - 0.025, tz + td * 0.5 + 0.01)
			st_piv.add_child(lip)
			# Crisp dark-walnut intermediate dado molding along taller 0.50m step faces
			if th >= 0.50:
				var dado := _make_palette_box(Vector3(deck_w + 0.02, 0.06, 0.04), "wood_dark")
				dado.position = Vector3(0.0, th - 0.25, tz + td * 0.5 + 0.01)
				st_piv.add_child(dado)
		# Stepped walnut side cheeks framing left & right riser edges cleanly across all 3 tiers
		for sx_st in [-deck_w * 0.5 - 0.07, deck_w * 0.5 + 0.07]:
			var cheek_0 := _make_palette_box(Vector3(0.14, 0.20, 3.62), "wood_dark")
			cheek_0.position = Vector3(sx_st, 0.10, 0.45); st_piv.add_child(cheek_0)
			var cheek_1 := _make_palette_box(Vector3(0.14, 0.52, 2.42), "wood_dark")
			cheek_1.position = Vector3(sx_st, 0.44, -0.15); st_piv.add_child(cheek_1)
			var cheek_2 := _make_palette_box(Vector3(0.14, 0.52, 1.22), "wood_dark")
			cheek_2.position = Vector3(sx_st, 0.94, -0.75); st_piv.add_child(cheek_2)
			# Discreet warm brass front corner bollard dot (low height 0.30m, never obscures faces!)
			var fpost := _make_palette_box(Vector3(0.18, 0.30, 0.18), "wood_dark")
			fpost.position = Vector3(sx_st, 0.15, 2.22); st_piv.add_child(fpost)
			var fcap := _make_box_mesh(Vector3(0.16, 0.09, 0.16), Color("#FFE288"), true)
			fcap.position = Vector3(sx_st, 0.32, 2.22); st_piv.add_child(fcap)
		# Low rear waist guardrail on back edge of tier 2 (z=-1.32, top y=1.58m — cleanly below tier-2 shoulders)
		var rear_rail := _make_palette_box(Vector3(deck_w + 0.14, 0.08, 0.08), "brass_gold")
		rear_rail.position = Vector3(0.0, 1.54, -1.32); st_piv.add_child(rear_rail)
		var rear_mid := _make_palette_box(Vector3(deck_w + 0.08, 0.06, 0.06), "wood_dark")
		rear_mid.position = Vector3(0.0, 1.32, -1.32); st_piv.add_child(rear_mid)
		for rx_p in [-deck_w * 0.5, -deck_w * 0.17, deck_w * 0.17, deck_w * 0.5]:
			var rpost := _make_palette_box(Vector3(0.10, 0.48, 0.10), "wood_dark")
			rpost.position = Vector3(rx_p, 1.34, -1.32); st_piv.add_child(rpost)

		_add_solid_box_collider(st_piv, "HarborPhotoStageSolid", Vector3(deck_w, 1.14, 3.60), Vector3(0.0, 0.57, 0.45))
		_merge_static_landmark_meshes(st_piv, "HarborPhotoStageWingStatic")
		return root

	if kind == "gyroid_spot":
		var bar1 := _make_box_mesh(Vector3(0.82, 0.05, 0.14), Color(0.32, 0.24, 0.18))
		bar1.position = Vector3(0.0, 0.03, 0.0); bar1.rotation.y = 0.785
		root.add_child(bar1)
		var bar2 := _make_box_mesh(Vector3(0.82, 0.05, 0.14), Color(0.32, 0.24, 0.18))
		bar2.position = Vector3(0.0, 0.03, 0.0); bar2.rotation.y = -0.785
		root.add_child(bar2)
		var clay_n := _make_box_mesh(Vector3(0.24, 0.07, 0.24), Color("#C88462"))
		clay_n.position = Vector3(0.0, 0.045, 0.0); root.add_child(clay_n)
		return root

	if kind == "gyroid_buried_fragment":
		var mound := _make_box_mesh(Vector3(0.86, 0.10, 0.86), Color("#6E523E"))
		mound.position = Vector3(0.0, 0.05, 0.0); root.add_child(mound)
		var gmd: Dictionary = p.get("meta", {}) as Dictionary if (p.get("meta") is Dictionary) else {}
		if bool(gmd.get("watered", false)):
			var wet_m := _make_box_mesh(Vector3(0.68, 0.12, 0.68), Color("#4E3729"))
			wet_m.position = Vector3(0.0, 0.06, 0.0); root.add_child(wet_m)
			IsleItemModelForgeScript._attach_coffee_steam_quads(root, Vector3(0.0, 0.56, 0.0), 2.15)
			# Crisp opaque pixel-art steam puffs rising unmistakably above watered buried gyroid!
			var puff_cols := [Color("#F6F1E4"), Color("#EDE6D6"), Color("#FAF6EC")]
			for pi in range(3):
				var s_sz := 0.24 - float(pi) * 0.03
				var pf := _make_box_mesh(Vector3(s_sz, s_sz * 0.85, s_sz), puff_cols[pi], true)
				pf.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				pf.position = Vector3((-0.14 if pi == 0 else (0.14 if pi == 1 else -0.02)), 0.34 + float(pi) * 0.28, (-0.06 if pi == 1 else 0.06))
				root.add_child(pf)
		return root

	if kind == "crop":
		var cmd: Dictionary = p.get("meta", {}) as Dictionary if (p.get("meta") is Dictionary) else {}
		var cnode := IsleItemModelForgeScript.build_planted_crop_node(
			String(cmd.get("crop_type", "wheat")),
			int(cmd.get("stage", 0)),
			int(cmd.get("yield_count", 1)),
			bool(cmd.get("watered_today", false)),
			String(cmd.get("produce_id", "")),
			bool(cmd.get("wilted", false)),
			bool(cmd.get("lush", false)),
			catalog
		)
		cnode.scale = Vector3.ONE * 1.48
		root.add_child(cnode)
		if bool(cmd.get("mulched", false)):
			var m_sp := _make_dew_orb(0.052, "window_night")
			m_sp.position = Vector3(0.24, 0.72, 0.14); root.add_child(m_sp)
		return root

	if kind == "glow_spot" or kind == "glow_hole":
		var glow := _make_box_mesh(Vector3(0.68, 0.08, 0.68), Color(0.98, 0.86, 0.38), true)
		glow.position = Vector3(0.0, 0.05, 0.0)
		root.add_child(glow)
		var gl := OmniLight3D.new()
		gl.position = Vector3(0.0, 0.55, 0.0)
		gl.light_color = Color(1.0, 0.88, 0.44); gl.light_energy = 0.68; gl.omni_range = 2.8; gl.omni_attenuation = 1.7
		root.add_child(gl)
		return root

	if kind == "hole":
		var rim := _make_box_mesh(Vector3(0.92, 0.07, 0.92), Color(0.56, 0.44, 0.32))
		rim.position = Vector3(0.0, 0.03, 0.0); root.add_child(rim)
		var pit := _make_box_mesh(Vector3(0.66, 0.08, 0.66), Color(0.24, 0.18, 0.15))
		pit.position = Vector3(0.0, 0.04, 0.0); root.add_child(pit)
		return root

	if kind == "stump":
		var is_lk_st: bool = (tile_map != null and tile_map.is_lake())
		var is_mossy := bool(p.get("mossy", false)) or (is_lk_st and not bool(p.get("stump_regrows", false)))
		IslePlant3D.build_tree_stump(root, is_mossy, catalog)
		IslePlant3D.build_tree_grounding_embrace(root, "stump", _current_season_id, is_lk_st, absi(cx * 31 + cz * 17) % 3, catalog, true)
		_apply_tree_ground_bounce(root, _tree_ground_bounce_color(false))
		return root

	if kind == "money_tree_sapling":
		IslePlant3D.build_money_tree_sapling(root, catalog)
		return root

	if kind == "money_tree":
		var is_lk_mt: bool = (tile_map != null and tile_map.is_lake())
		var seed_mt: int = absi(cx * 73856093 ^ cz * 19349663)
		var arch_mt: String = IsleTree3D.resolve_archetype("money_tree", "", is_lk_mt, false, seed_mt)
		var trunk_mt := Node3D.new()
		trunk_mt.rotation_degrees.y = float(((seed_mt >> 4) % 32) - 16)
		trunk_mt.scale = Vector3.ONE * 1.04
		var var_mt: int = (seed_mt >> 2) % 2
		if first_tree_spawn_season.is_empty():
			first_tree_spawn_season = _current_season_id
			first_tree_spawn_sakura = _m8_sakura_tinted
		var t_mi_mt := IsleTree3D.build_tree(trunk_mt, arch_mt, _current_season_id, _m8_sakura_tinted, var_mt, catalog, true)
		_apply_tree_ground_bounce(t_mi_mt if t_mi_mt != null else trunk_mt, _tree_ground_bounce_color(false))
		root.add_child(trunk_mt)
		IslePlant3D.build_tree_grounding_embrace(root, IsleTree3D.get_embrace_species(arch_mt), _current_season_id, is_lk_mt, (seed_mt >> 7) % 3, catalog, false)
		var bag_xfs: Array[Transform3D] = []
		for off: Vector3 in IsleTree3D.get_fruit_offsets(arch_mt, var_mt):
			bag_xfs.append(Transform3D(Basis.IDENTITY, off))
		_spawn_repeated_visual_as_multimesh(trunk_mt, "MoneyBagMM", "money_bag_hang", bag_xfs, func(tmp: Node3D) -> void:
			IslePlant3D.build_money_bag(tmp, catalog)
		)
		return root

	if kind == "clam_spurt":
		var pin := _make_box_mesh(Vector3(0.24, 0.05, 0.24), Color(0.42, 0.36, 0.30))
		pin.position = Vector3(0.0, 0.025, 0.0); root.add_child(pin)
		var jet := _make_box_mesh(Vector3(0.12, 0.55, 0.12), Color(0.86, 0.94, 0.98, 0.82), true)
		jet.position = Vector3(0.0, 0.30, 0.0); root.add_child(jet)
		return root

	if kind == "comm_part":
		var pin_c := _make_box_mesh(Vector3(0.28, 0.06, 0.28), Color("#6E5A48"))
		pin_c.position = Vector3(0.0, 0.03, 0.0); root.add_child(pin_c)
		var jet_c := _make_box_mesh(Vector3(0.14, 0.68, 0.14), Color("#B8E6FA", 0.88), true)
		jet_c.position = Vector3(0.0, 0.36, 0.0); root.add_child(jet_c)
		var glint_c := _make_box_mesh(Vector3(0.16, 0.08, 0.16), Color("#EAC465"), true)
		glint_c.position = Vector3(0.0, 0.08, 0.0); root.add_child(glint_c)
		return root

	if kind == "star_shard":
		var sh_id := String(p.get("item_id", "star_fragment"))
		var sh_m := IsleItemModelForgeScript.build_item_model(sh_id, db, catalog)
		sh_m.position = Vector3(0.0, 0.04, 0.0)
		sh_m.rotation_degrees = Vector3(14.0, float(cx * 37 + cz * 19), 0.0)
		root.add_child(sh_m)
		var sh_l := OmniLight3D.new()
		sh_l.position = Vector3(0.0, 0.42, 0.0)
		sh_l.light_color = Color("#FFEAA0")
		sh_l.light_energy = 0.38 if sh_id == "large_star_fragment" else 0.24
		sh_l.omni_range = 2.1
		sh_l.omni_attenuation = 1.8
		root.add_child(sh_l)
		return root

	if kind == "message_bottle":
		var btl := _make_box_mesh(Vector3(0.26, 0.26, 0.62), Color(0.68, 0.86, 0.82, 0.85))
		btl.position = Vector3(0.0, 0.14, 0.0); btl.rotation.y = 0.5; root.add_child(btl)
		var scr := _make_box_mesh(Vector3(0.16, 0.16, 0.38), Color(0.94, 0.86, 0.66))
		scr.position = Vector3(0.0, 0.14, 0.0); scr.rotation.y = 0.5; root.add_child(scr)
		return root

	if kind in ["fence", "shrub"]:
		var sculpt := Landscape.new()
		sculpt.observer = self
		var id := String(p.item_id)
		if kind == "fence":
			sculpt.fence(id, Landscape.connections(tile_map, Vector2i(cx, cz), id), _current_season_id, p.get("meta", {}).get("gate_mode", "auto"), true)
		else:
			sculpt.shrub(id, _current_season_id, int(p.get("growth_stage", 4)) == 4)
			Landscape.solid(sculpt, Vector3.UP * 0.36, Vector3(1.2, 0.72, 1.2))
		root.add_child(sculpt)
		return root

	if kind == "tree" or kind == "fruit_tree" or kind == "hardwood_tree" or kind == "cedar_tree" or kind == "palm_tree":
		var is_f := (kind == "fruit_tree") or (kind == "palm_tree") or (String(p.get("subtype", "")) == "fruit")
		var is_palm := (kind == "palm_tree")
		var is_lk_t: bool = (tile_map != null and tile_map.is_lake())
		var seed_h := absi(cx * 73856093 ^ cz * 19349663)
		var near_w: bool = _is_cell_near_water(cx, cz)
		var arch: String = IsleTree3D.resolve_archetype(kind, String(p.get("subtype", "")), is_lk_t, near_w, seed_h)
		var t_sc: float = 0.94 + float((seed_h >> 5) % 15) * 0.01 # Sheltering height (5.4m..7.2m) — balanced 1A world proportion!
		var trunk_w := Node3D.new()
		trunk_w.name = "TreeTrunkWrap"
		trunk_w.rotation_degrees.y = float(((seed_h >> 4) % 36) - 18)
		trunk_w.scale = Vector3.ONE * t_sc
		var var_t: int = (seed_h >> 2) % 2
		if first_tree_spawn_season.is_empty():
			first_tree_spawn_season = _current_season_id
			first_tree_spawn_sakura = _m8_sakura_tinted
		var t_mi := IsleTree3D.build_tree(trunk_w, arch, _current_season_id, _m8_sakura_tinted, var_t, catalog, true)
		_apply_tree_ground_bounce(t_mi if t_mi != null else trunk_w, _tree_ground_bounce_color(is_palm))
		root.add_child(trunk_w)
		# Camera-facing (+Z) foreground grass/moss/fallen-leaf/snow embrace mounted on unrotated root!
		IslePlant3D.build_tree_grounding_embrace(root, IsleTree3D.get_embrace_species(arch), _current_season_id, is_lk_t, (seed_h >> 7) % 3, catalog, false)
		if is_f:
			var fc := Node3D.new()
			fc.name = "FruitCluster"
			fc.visible = int(p.get("fruit_count", 3)) > 0
			var def_fruit: String = "fruit_coconut" if is_palm else "fruit_apple"
			var fruit_id := String(p.get("fruit_id", def_fruit))
			if fruit_id.is_empty():
				fruit_id = def_fruit
			var fr_idx := 0
			var fr_sc := 0.88 if is_palm else 0.82
			var fr_xfs: Array[Transform3D] = []
			for off: Vector3 in IsleTree3D.get_fruit_offsets(arch, var_t):
				var fr_yaw := deg_to_rad(float((seed_h + fr_idx * 97) % 360))
				fr_xfs.append(Transform3D(Basis(Vector3.UP, fr_yaw).scaled(Vector3.ONE * fr_sc), off))
				fr_idx += 1
			_spawn_repeated_visual_as_multimesh(fc, "FruitClusterMM", "fruit_hang|" + fruit_id, fr_xfs, func(tmp: Node3D) -> void:
				IslePlant3D.build_fruit(tmp, fruit_id, catalog, true)
			)
			trunk_w.add_child(fc)
		return root

	if kind == "rock":
		var rh := absi(cx * 31337 ^ cz * 179424673)
		var inst := _instantiate_catalog_block("env_mossy_boulders", "slate_rocks" if (rh % 3 == 0) else "default")
		if inst != null:
			inst.rotation_degrees.y = float(rh % 360)
			inst.scale = Vector3.ONE * 1.62
			root.add_child(inst)
		return root

	if kind == "flower":
		var fiid := String(p.get("item_id", ""))
		if fiid == "flower_lily_of_valley":
			var l_wrap := Node3D.new()
			l_wrap.scale = Vector3.ONE * 1.65
			IsleItemModelForgeScript._build_lily_of_valley(l_wrap, true, catalog)
			root.add_child(l_wrap)
			var lpiv := l_wrap.get_node_or_null("StemArchPivot") as Node3D
			if lpiv != null:
				_lily_pivots.append({"node": lpiv, "phase": float((cx * 17 + cz * 31) % 62) * 0.1})
			return root
		# M7 3-Stem Asymmetric Mendelian Flower Cluster (toon_palette wind_sway!) + Blue/Gold Shimmer + Watered Dew!
		var fmd: Dictionary = p.get("meta", {}) as Dictionary if (p.get("meta") is Dictionary) else {}
		var fh := absi(cx * 919 ^ cz * 4211)
		var eff_fiid := fiid if not fiid.is_empty() else String(p.get("seed_id", "flower_rose_red"))
		var offsets_f := [Vector3(-0.36, 0.0, -0.22), Vector3(0.38, 0.0, -0.10), Vector3(0.02, 0.0, 0.34)]
		var scales_f := [1.56, 1.44, 1.50]
		var stem_xfs: Array[Transform3D] = []
		for si in range(3):
			var syaw := deg_to_rad(float(((fh + si * 37) % 50) - 25))
			stem_xfs.append(Transform3D(Basis(Vector3.UP, syaw).scaled(Vector3.ONE * float(scales_f[si])), offsets_f[si]))
		if bool(fmd.get("lush", false)) and not bool(fmd.get("wilted", false)):
			var lyaw := deg_to_rad(float((fh % 70) - 35))
			stem_xfs.append(Transform3D(Basis(Vector3.UP, lyaw).scaled(Vector3.ONE * 1.38), Vector3(-0.08, 0.0, -0.34)))
		var fl_key := _mendelian_flower_mm_key(eff_fiid, fmd)
		_spawn_repeated_visual_as_multimesh(root, "FlowerClusterMM", fl_key, stem_xfs, func(tmp: Node3D) -> void:
			IsleItemModelForgeScript._build_mendelian_flower(tmp, eff_fiid, fmd, true, catalog)
		)
		var f_col := String(fmd.get("color", ""))
		var f_sp := String(fmd.get("species", ""))
		if f_sp == "rose" and (f_col == "gold" or f_col == "blue"):
			var rl := OmniLight3D.new()
			rl.position = Vector3(0.0, 0.45, 0.0)
			rl.light_color = Color("#FFCF68") if f_col == "gold" else Color("#B8DCFF")
			rl.light_energy = 0.36 if f_col == "gold" else 0.26
			rl.omni_range = 2.1 if f_col == "gold" else 1.85
			rl.omni_attenuation = 1.8
			root.add_child(rl)
			var spk := _make_dew_orb(0.048, "window_night" if f_col == "gold" else "sky_water")
			spk.position = Vector3(0.18, 0.66, 0.12); root.add_child(spk)
		if bool(fmd.get("watered_today", false)):
			for di in range(2):
				var dr := _make_dew_orb(0.044, "sky_water")
				dr.position = Vector3(-0.22 + float(di) * 0.44, 0.52, 0.14); root.add_child(dr)
		if bool(fmd.get("mulched", false)):
			var mulch_spk := _make_dew_orb(0.048, "window_night")
			mulch_spk.position = Vector3(0.0, 0.64, -0.14); root.add_child(mulch_spk)
		return root

	if kind == "weed":
		var wh := absi(cx * 1619 ^ cz * 3571)
		var inst := _instantiate_catalog_block("env_tall_grass_tuft", "golden_wheat" if (wh % 4 == 0) else "default")
		if inst != null:
			inst.rotation_degrees.y = float(wh % 360)
			inst.scale = Vector3.ONE * 1.32
			root.add_child(inst)
		else:
			IslePlant3D.build_weed(root, catalog)
		return root

	if kind == "ground_item" or kind == "shell" or kind == "lake_forage":
		var iid := String(p.get("item_id", ""))
		var model := IsleItemModelForgeScript.build_item_model(iid, db, catalog, String(p.get("variant", "")))
		if not model.has_meta("critter_2d_billboard"):
			model.scale = Vector3.ONE * (1.14 if (kind == "shell" or kind == "lake_forage") else 1.02)
		root.add_child(model)
		if model.has_meta("live_sea_3d"):
			root.set_meta("live_sea_3d", model.get_meta("live_sea_3d"))
		if model.has_meta("live_bug_3d"):
			root.set_meta("live_bug_3d", model.get_meta("live_bug_3d"))
		if model.has_meta("critter_2d_billboard"):
			root.set_meta("critter_2d_billboard", true)
			CritterSpriteForgeScript.sync_billboard_to_camera(model, _last_cam_pitch, _last_cam_yaw)
		return root

	if kind == "furniture":
		var iid := String(p.get("item_id", ""))
		var var_s := String(p.get("variant", ""))
		var p_meta: Dictionary = (p.get("meta", {}) as Dictionary) if (p.get("meta") is Dictionary) else {}
		root.rotation_degrees.y = float(p.get("rot", 0))
		var hp_id := String(p_meta.get("host_pid", ""))
		if not hp_id.is_empty() and (tile_map.placements.has(hp_id) or tile_map.is_voxel_surface_host(hp_id)):
			root.position = Layout.position(tile_map, tile_map.placements.get(hp_id, {}) as Dictionary, p_meta)
		if db != null and db.item_has_tag(iid, "landscape"):
			var sculpt := Landscape.new()
			sculpt.observer = self
			sculpt.build(iid, true)
			root.add_child(sculpt)
			Landscape.sign_face(sculpt, iid, p_meta, _designs_ref, db.get_item(iid))
			_maybe_attach_stall_manager_lamp(root, iid, p_meta)
			return root
		if iid == "furn_island_flagpole":
			_build_island_flag_rig(root, Vector3.ZERO, _town_hall_ref)
			return root
		var hspec := IsleHabitatsScript.get_habitat_spec(iid, db)
		var is_auto_hab := bool(hspec.get("is_auto_wrap", false))
		var model: Node3D
		if is_auto_hab:
			model = _build_outdoor_single_critter_autowrap(iid, hspec, p_meta)
		else:
			model = IsleItemModelForgeScript.build_item_model(iid, db, catalog, var_s, p_meta)
		if db != null and db.item_has_tag(iid, "arch"):
			var bounds: Dictionary = db.get_item(iid).get("aabb", {})
			var mx: Array = bounds.get("max", [1.28, 2.56, 0.64])
			Landscape.arch_collision(root, mx[0], minf(1.5, mx[2] * 2), 2.15)
		elif not model.has_meta("critter_2d_billboard"):
			model.scale = Vector3.ONE * WORLD_OUTDOOR_FURN_SCALE
		if db != null and db.item_has_tag(iid, "sign"):
			Landscape.sign_face(model, iid, p_meta, _designs_ref, db.get_item(iid))
		root.add_child(model)
		if iid == "furn_keepsake_photo_frame" or iid == "furn_keepsake_wall_frame" or bool(model.get_meta("is_keepsake_frame", false)):
			var pcache := IslePhotoFrameTextureCacheScript.get_shared()
			if pcache != null:
				pcache.apply_to_frame_node(model, p_meta)
		var is_pop_hab := false
		if bool(hspec.get("is_habitat", false)):
			is_pop_hab = _populate_outdoor_habitat(root, model, iid, var_s, p_meta)
		if IsleFoodEcologyScript.is_picnic_basket(iid):
			_attach_picnic_basket_dishes(root, p)
		if iid == "furn_lake_creel":
			_attach_lake_creel_buoy_cue(root, model, p_meta, cx, cz)
		if iid == "tour_snorkel_rack":
			root.set_meta("tour_snorkel_rack", true)
		if iid == "furn_campfire":
			root.name = "PlacedCampfire_%s" % String(p.get("id", "%d_%d" % [cx, cz]))
			var cf_l := OmniLight3D.new()
			cf_l.position = Vector3(0.0, 0.95, 0.0)
			cf_l.light_color = Color("#FFAA4A")
			cf_l.light_energy = 0.72
			cf_l.omni_range = 5.2
			cf_l.omni_attenuation = 1.65
			cf_l.set_meta("always_on_fire", true)
			root.add_child(cf_l)
			_campfire_nodes.append(root)
		if bool(p.get("blocking", true)) and not model.has_meta("critter_2d_billboard"):
			_attach_model_solid_collider(root, model, "FurnSolidBody", 0.06, 2.25, 0.28)
		# Living contained flowers inside Cedar Planter Box or Terracotta Flowerpots (NEVER spreads outside!)
		if db != null and db.item_has_tag(iid, "planter"):
			var pl_rec: Variant = p_meta.get("planted", {})
			if pl_rec is Dictionary and not (pl_rec as Dictionary).is_empty():
				var pl_d := pl_rec as Dictionary
				var pl_iid := String(pl_d.get("item_id", ""))
				var pl_meta: Dictionary = pl_d.get("meta", {}) as Dictionary if (pl_d.get("meta") is Dictionary) else {}
				var soil_y := (0.44 if iid == "furn_garden_planter_box" else 0.41) * WORLD_OUTDOOR_FURN_SCALE
				var slots_off: Array[Vector3] = []
				if iid == "furn_garden_planter_box":
					slots_off = [Vector3(-0.34, soil_y, -0.04), Vector3(0.0, soil_y, 0.06), Vector3(0.34, soil_y, -0.02)]
				else:
					slots_off = [Vector3(-0.10, soil_y, -0.06), Vector3(0.11, soil_y, -0.03), Vector3(0.0, soil_y, 0.10)]
				var pl_sc := 1.38 if iid == "furn_garden_planter_box" else 1.28
				var pl_xfs: Array[Transform3D] = []
				for so_i in range(slots_off.size()):
					var pyaw := deg_to_rad(float(so_i * 47 - 30))
					pl_xfs.append(Transform3D(Basis(Vector3.UP, pyaw).scaled(Vector3.ONE * pl_sc), slots_off[so_i]))
				var pl_key := _mendelian_flower_mm_key(pl_iid, pl_meta)
				_spawn_repeated_visual_as_multimesh(root, "PlanterFlowersMM", pl_key, pl_xfs, func(tmp: Node3D) -> void:
					IsleItemModelForgeScript._build_mendelian_flower(tmp, pl_iid, pl_meta, true, catalog)
				)
		if not is_pop_hab:
			if model.has_meta("live_sea_3d"):
				root.set_meta("live_sea_3d", model.get_meta("live_sea_3d"))
			if model.has_meta("live_bug_3d"):
				root.set_meta("live_bug_3d", model.get_meta("live_bug_3d"))
			if model.has_meta("critter_2d_billboard"):
				root.set_meta("critter_2d_billboard", true)
				CritterSpriteForgeScript.sync_billboard_to_camera(model, _last_cam_pitch, _last_cam_yaw)
		_maybe_attach_stall_manager_lamp(root, iid, p_meta)
		return root

	return root


func _instantiate_catalog_block(bid: String, variant: String = "default", is_ghost: bool = false) -> Node3D:
	if catalog == null or bid.is_empty():
		return null
	if not is_ghost:
		return IsleItemModelForgeScript.instantiate_catalog_block(catalog, bid, variant, {}, true)
	var blk := catalog.get_block(bid)
	if blk.is_empty():
		return null
	var remap := catalog.resolve_variant_remap(bid, variant) if not variant.is_empty() else {}
	var glass_mode := String(blk.get("glass_mode", "warm"))
	var inst: Node3D = null
	if catalog.is_ugc_procedural(bid):
		var ugc_pkg: Dictionary = UgcProceduralAssetBuilder.instantiate_ugc_node(catalog, blk, int(blk.get("default_seed", 101)), {}, remap, true)
		inst = ugc_pkg.get("node", null) as Node3D
	elif catalog.has_method("is_palette_mesh") and catalog.is_palette_mesh(bid):
		var pm: Mesh = catalog.get_palette_array_mesh(bid)
		if pm != null:
			inst = Node3D.new()
			inst.name = bid
			var pmi := MeshInstance3D.new()
			pmi.name = "PaletteMesh"
			pmi.mesh = pm
			inst.add_child(pmi)
	else:
		var packed := catalog.get_cached_glb_scene(bid)
		if packed != null:
			inst = packed.instantiate() as Node3D
	if inst != null and not catalog.is_ugc_procedural(bid):
		IsleCritter3DSculpt.bind_catalog_materials(catalog, inst, glass_mode, remap, true, false)
	if inst != null:
		_disable_shadows_recursive(inst)
	return inst


func sync_living_critters_and_sky(fishing: Variant, bugs: Variant, sky_gifts: Variant, player_actor: ValleyResidentActor = null) -> void:
	if _critters_root == null or tile_map == null:
		return
	# 1. Underwater Fish Shadows + Real 3D Fishing Line from RodTipAnchor + Splash Ripples!
	var want_fish: Dictionary = {}
	if fishing != null:
		var shadows: Dictionary = fishing.get("active_shadows") as Dictionary
		for uid in shadows.keys():
			var s := shadows[uid] as Dictionary
			want_fish[uid] = true
			if not _fish_nodes.has(uid) or not is_instance_valid(_fish_nodes[uid]):
				var fn := _build_articulated_fish_shadow(clampi(int(s.get("shadow", 2)), 1, 7))
				_critters_root.add_child(fn)
				_fish_nodes[uid] = fn
			var node_f := _fish_nodes[uid] as Node3D
			var wp: Vector3 = s["world_pos"] as Vector3
			var ai_s := String(s.get("ai_state", "idle"))
			var f_ang := float(s.get("facing", 0.0))
			var lunge := float(s.get("nibble_lunge", 0.0))
			var idle_drift := Vector3(sin(_time_acc * 1.3 + float(sh_sz_hash(uid))) * 0.12, 0.0, cos(_time_acc * 1.0 + float(sh_sz_hash(uid))) * 0.10) if ai_s == "idle" else Vector3.ZERO
			var lunge_off := Vector3(sin(f_ang) * lunge, 0.0, cos(f_ang) * lunge)
			node_f.position = Vector3(wp.x + idle_drift.x + lunge_off.x, wp.y + 0.09, wp.z + idle_drift.z + lunge_off.z)
			node_f.rotation.y = f_ang
			node_f.scale = Vector3.ONE
			# Articulated swishing tail fin (faster when cruising/approaching/nibbling/biting!)
			var tail_piv := node_f.get_meta("_tail_piv", null) as Node3D
			if tail_piv == null:
				tail_piv = node_f.get_node_or_null("TailPivot") as Node3D
			if tail_piv != null:
				var is_cr_f := bool(s.get("is_cruising", false))
				var swish_spd := 18.0 if ai_s in ["approaching", "nibbling", "biting"] else (11.5 if is_cr_f else 6.2)
				var swish_amp := 0.42 if ai_s in ["approaching", "nibbling", "biting"] else (0.32 if is_cr_f else 0.20)
				tail_piv.rotation.y = sin(_time_acc * swish_spd + float(sh_sz_hash(uid))) * swish_amp

		# Smooth panicked tail-whip escape for startled / escaped fish shadows!
		var f_flee_v: Variant = fishing.get("fleeing_shadows")
		if f_flee_v is Array:
			for fs_v in (f_flee_v as Array):
				var fs := fs_v as Dictionary
				var fuid := String(fs.get("uid", ""))
				if fuid.is_empty():
					continue
				want_fish[fuid] = true
				if not _fish_nodes.has(fuid) or not is_instance_valid(_fish_nodes[fuid]):
					var fn_f := _build_articulated_fish_shadow(clampi(int(fs.get("shadow", 2)), 1, 7))
					_critters_root.add_child(fn_f)
					_fish_nodes[fuid] = fn_f
				var node_ff := _fish_nodes[fuid] as Node3D
				var wp_ff: Vector3 = fs.get("world_pos", Vector3.ZERO) as Vector3
				node_ff.position = Vector3(wp_ff.x, wp_ff.y + 0.09, wp_ff.z)
				node_ff.rotation.y = float(fs.get("facing", 0.0))
				var fade_s := clampf(float(fs.get("ttl", 0.0)) / 0.35, 0.08, 1.0)
				node_ff.scale = Vector3.ONE * fade_s
				var tp_ff := node_ff.get_meta("_tail_piv", null) as Node3D
				if tp_ff == null:
					tp_ff = node_ff.get_node_or_null("TailPivot") as Node3D
				if tp_ff != null:
					tp_ff.rotation.y = sin(_time_acc * 26.0 + float(sh_sz_hash(fuid))) * 0.56

		var primary_cid := "clover"
		if player_actor != null and is_instance_valid(player_actor):
			var pa_cid := String(player_actor.char_id).strip_edges().to_lower()
			if not pa_cid.is_empty():
				primary_cid = pa_cid
		if primary_cid != _last_primary_cast_cid:
			_last_primary_cast_cid = primary_cid
			_last_player_cast_state = ""
		var primary_cs: Dictionary = fishing.call("get_cast_state", primary_cid) as Dictionary if fishing.has_method("get_cast_state") else {}
		var cstate := String(primary_cs.get("cast_state", fishing.get("cast_state"))) if not primary_cs.is_empty() else String(fishing.get("cast_state"))
		var primary_bpos: Vector3 = (primary_cs.get("cast_bobber_pos", fishing.get("cast_bobber_pos")) as Vector3) if not primary_cs.is_empty() else (fishing.get("cast_bobber_pos") as Vector3)
		if player_actor != null and is_instance_valid(player_actor) and player_actor.has_method("set_fishing_motion_phase"):
			var bpos_sync: Vector3 = primary_bpos
			var cur_actor_ph: String = String(player_actor.get("_fishing_phase"))
			if cstate != _last_player_cast_state:
				var actor_phase := ""
				if cstate == "casting_flight":
					actor_phase = "casting"
				elif cstate in ["floating", "noticing", "approaching", "waiting"]:
					actor_phase = "casting" if _last_player_cast_state in ["", "idle"] else "waiting"
				elif cstate == "nibbling":
					actor_phase = "nibbling"
				elif cstate == "biting":
					actor_phase = "biting"
				_last_player_cast_state = cstate
				if not (actor_phase.is_empty() and cur_actor_ph == "charging"):
					player_actor.call("set_fishing_motion_phase", actor_phase, bpos_sync)
		if cstate != "idle":
			if _bobber_node == null or not is_instance_valid(_bobber_node):
				_bobber_node = Node3D.new()
				var top_b := _make_box_mesh(Vector3(0.22, 0.14, 0.22), Color("#EE895C"), true)
				top_b.position = Vector3(0.0, 0.11, 0.0)
				_bobber_node.add_child(top_b)
				var bot_b := _make_box_mesh(Vector3(0.22, 0.11, 0.22), Color("#FAF4E6"))
				_bobber_node.add_child(bot_b)
				_critters_root.add_child(_bobber_node)

				_splash_ring_a = _make_ring_mesh(0.32, 0.05)
				_splash_ring_a.material_override = _mat_splash
				_critters_root.add_child(_splash_ring_a)
				_splash_ring_b = _make_ring_mesh(0.52, 0.05)
				_splash_ring_b.material_override = _mat_splash
				_critters_root.add_child(_splash_ring_b)

				_fishing_line_mi = MeshInstance3D.new()
				var lm := BoxMesh.new()
				lm.size = Vector3(0.025, 0.025, 1.0)
				_fishing_line_mi.mesh = lm
				_fishing_line_mi.material_override = _mat_line
				_critters_root.add_child(_fishing_line_mi)

			_bobber_node.visible = true
			var bpos: Vector3 = primary_bpos
			var b_live: Vector3
			if cstate == "casting_flight":
				b_live = bpos
			else:
				var dip := 0.04 if cstate == "biting" else (0.14 if cstate == "nibbling" else (0.24 + sin(_time_acc * 3.8) * 0.025))
				b_live = Vector3(bpos.x, bpos.y + dip, bpos.z)
			_bobber_node.position = b_live

			# Authentic ACNH water ripples: subtle ring on notice/nibble, big twin splash on plunge bite!
			var ripple_active := (cstate in ["noticing", "nibbling", "biting"])
			_splash_ring_a.visible = ripple_active
			_splash_ring_b.visible = (cstate == "biting")
			if ripple_active:
				var spd_r := 3.4 if cstate == "biting" else 2.2
				var p1 := fmod(_time_acc * spd_r, 1.0)
				_splash_ring_a.position = Vector3(bpos.x, bpos.y + 0.11, bpos.z)
				_splash_ring_a.scale = Vector3.ONE * (0.55 + p1 * (1.85 if cstate == "biting" else 1.15))
				var p2 := fmod(_time_acc * spd_r + 0.5, 1.0)
				_splash_ring_b.position = Vector3(bpos.x, bpos.y + 0.11, bpos.z)
				_splash_ring_b.scale = Vector3.ONE * (0.75 + p2 * 2.35)

			# Crisp 3D fishing line from player's cached RodTipAnchor to bobber
			var tip_pos := b_live + Vector3(0.0, 1.8, 1.2)
			if player_actor != null and is_instance_valid(player_actor):
				var tip_node: Node3D = null
				var cached_act: Variant = _cached_rod_tip_actor.get_ref() if _cached_rod_tip_actor != null else null
				var cached_tip: Variant = _cached_rod_tip_node.get_ref() if _cached_rod_tip_node != null else null
				if cached_act == player_actor and cached_tip is Node3D and is_instance_valid(cached_tip) and (cached_tip as Node3D).is_inside_tree():
					tip_node = cached_tip as Node3D
				else:
					tip_node = player_actor.find_child("RodTipAnchor", true, false) as Node3D
					_cached_rod_tip_actor = weakref(player_actor)
					_cached_rod_tip_node = weakref(tip_node) if tip_node != null else null
				if tip_node != null and tip_node.is_inside_tree():
					tip_pos = tip_node.global_position
				else:
					tip_pos = player_actor.current_anchor_pos + Vector3(0.0, 1.85, 0.0)
			var delta_v := b_live - tip_pos
			var dist := delta_v.length()
			if dist > 0.05:
				_fishing_line_mi.visible = true
				_fishing_line_mi.position = (tip_pos + b_live) * 0.5
				var up_ref := Vector3.UP if absf(delta_v.normalized().dot(Vector3.UP)) < 0.96 else Vector3.RIGHT
				_fishing_line_mi.look_at(b_live, up_ref)
				_fishing_line_mi.scale = Vector3(1.0, 1.0, dist)
			else:
				_fishing_line_mi.visible = false
		else:
			if _bobber_node != null and is_instance_valid(_bobber_node): _bobber_node.visible = false
			if _fishing_line_mi != null and is_instance_valid(_fishing_line_mi): _fishing_line_mi.visible = false
			if _splash_ring_a != null and is_instance_valid(_splash_ring_a): _splash_ring_a.visible = false
			if _splash_ring_b != null and is_instance_valid(_splash_ring_b): _splash_ring_b.visible = false

		# Per-resident bobber, splash rings & fishing line visuals for all non-hero casting residents!
		var want_extra_casts: Dictionary = {}
		if fishing.has_method("get_active_cast_cids"):
			for ecid_v in (fishing.call("get_active_cast_cids") as Array):
				var ecid := String(ecid_v)
				if ecid == primary_cid:
					continue
				var ecs: Dictionary = fishing.call("get_cast_state", ecid) as Dictionary
				var ecstate := String(ecs.get("cast_state", "idle"))
				if ecstate == "idle":
					continue
				want_extra_casts[ecid] = true
				var rig: Dictionary = _extra_bobbers.get(ecid, {}) as Dictionary
				if rig.is_empty() or not is_instance_valid(rig.get("bobber", null)):
					var eb := Node3D.new()
					var etop := _make_box_mesh(Vector3(0.22, 0.14, 0.22), Color("#EE895C"), true)
					etop.position = Vector3(0.0, 0.11, 0.0)
					eb.add_child(etop)
					var ebot := _make_box_mesh(Vector3(0.22, 0.11, 0.22), Color("#FAF4E6"))
					eb.add_child(ebot)
					_critters_root.add_child(eb)
					var era := _make_ring_mesh(0.32, 0.05)
					era.material_override = _mat_splash
					_critters_root.add_child(era)
					var erb := _make_ring_mesh(0.52, 0.05)
					erb.material_override = _mat_splash
					_critters_root.add_child(erb)
					var eline := MeshInstance3D.new()
					var elm := BoxMesh.new()
					elm.size = Vector3(0.025, 0.025, 1.0)
					eline.mesh = elm
					eline.material_override = _mat_line
					_critters_root.add_child(eline)
					rig = {"bobber": eb, "line": eline, "ring_a": era, "ring_b": erb, "last_state": ""}
					_extra_bobbers[ecid] = rig
				var eb_node := rig["bobber"] as Node3D
				var eline_mi := rig["line"] as MeshInstance3D
				var era_mi := rig["ring_a"] as MeshInstance3D
				var erb_mi := rig["ring_b"] as MeshInstance3D
				var ebpos: Vector3 = ecs.get("cast_bobber_pos", Vector3.ZERO) as Vector3
				var eb_live: Vector3 = ebpos if ecstate == "casting_flight" else Vector3(
					ebpos.x,
					ebpos.y + (0.04 if ecstate == "biting" else (0.14 if ecstate == "nibbling" else (0.24 + sin(_time_acc * 3.8 + float(ecid.hash() % 11)) * 0.025))),
					ebpos.z
				)
				eb_node.visible = true
				eb_node.position = eb_live
				var erip := (ecstate in ["noticing", "nibbling", "biting"])
				era_mi.visible = erip
				erb_mi.visible = (ecstate == "biting")
				if erip:
					var espd := 3.4 if ecstate == "biting" else 2.2
					var ep1 := fmod(_time_acc * espd, 1.0)
					era_mi.position = Vector3(ebpos.x, ebpos.y + 0.11, ebpos.z)
					era_mi.scale = Vector3.ONE * (0.55 + ep1 * (1.85 if ecstate == "biting" else 1.15))
					var ep2 := fmod(_time_acc * espd + 0.5, 1.0)
					erb_mi.position = Vector3(ebpos.x, ebpos.y + 0.11, ebpos.z)
					erb_mi.scale = Vector3.ONE * (0.75 + ep2 * 2.35)
				var eact := get_npc_actor(ecid)
				if eact == null and player_actor != null and is_instance_valid(player_actor) and String(player_actor.char_id).strip_edges().to_lower() == ecid:
					eact = player_actor
				var etip := eb_live + Vector3(0.0, 1.8, 1.2)
				if eact != null and is_instance_valid(eact):
					var etip_node: Node3D = (eact.get_meta("_mv_rod_tip_ref") as Node3D) if eact.has_meta("_mv_rod_tip_ref") else null
					if etip_node == null or not is_instance_valid(etip_node) or not eact.is_ancestor_of(etip_node):
						etip_node = eact.find_child("RodTipAnchor", true, false) as Node3D
						if etip_node != null:
							eact.set_meta("_mv_rod_tip_ref", etip_node)
					etip = etip_node.global_position if (etip_node != null and etip_node.is_inside_tree()) else (eact.current_anchor_pos + Vector3(0.0, 1.85, 0.0))
					if eact.has_method("set_fishing_motion_phase") and ecstate != String(rig.get("last_state", "")):
						var eph := ""
						if ecstate == "casting_flight":
							eph = "casting"
						elif ecstate in ["floating", "noticing", "approaching", "waiting"]:
							eph = "casting" if String(rig.get("last_state", "")) in ["", "idle"] else "waiting"
						elif ecstate == "nibbling":
							eph = "nibbling"
						elif ecstate == "biting":
							eph = "biting"
						rig["last_state"] = ecstate
						eact.call("set_fishing_motion_phase", eph, ebpos)
				var edv := eb_live - etip
				var edist := edv.length()
				if edist > 0.05:
					eline_mi.visible = true
					eline_mi.position = (etip + eb_live) * 0.5
					var eup := Vector3.UP if absf(edv.normalized().dot(Vector3.UP)) < 0.96 else Vector3.RIGHT
					eline_mi.look_at(eb_live, eup)
					eline_mi.scale = Vector3(1.0, 1.0, edist)
				else:
					eline_mi.visible = false
		for old_ecid in _extra_bobbers.keys():
			if not want_extra_casts.has(old_ecid):
				var old_rig: Dictionary = _extra_bobbers[old_ecid] as Dictionary
				for rk in ["bobber", "line", "ring_a", "ring_b"]:
					var rn: Variant = old_rig.get(rk, null)
					if rn is Node and is_instance_valid(rn):
						(rn as Node).queue_free()
				_extra_bobbers.erase(old_ecid)

	for old_f in _fish_nodes.keys():
		if not want_fish.has(old_f):
			if is_instance_valid(_fish_nodes[old_f]): (_fish_nodes[old_f] as Node3D).queue_free()
			_fish_nodes.erase(old_f)

	# 2. Procedural 3D Sculpted Bugs bound to ValleyCatalog toon_palette.gdshader (incl. multi-wasp buzzing swarms!)
	var want_bugs: Dictionary = {}
	if bugs != null and db != null:
		var abugs: Dictionary = bugs.get("active_bugs") as Dictionary
		for uid in abugs.keys():
			var b := abugs[uid] as Dictionary
			want_bugs[uid] = true
			var is_sw := bool(b.get("is_swarm", false))
			var bug_id_s := String(b.get("bug_id", "bug_wasp" if is_sw else "bug_common_butterfly"))
			var bdef := db.get_bug(bug_id_s)
			if not _bug_nodes.has(uid) or not is_instance_valid(_bug_nodes[uid]):
				var bn: Node3D
				if is_sw:
					bn = Node3D.new()
					bn.name = "WaspSwarm_" + String(uid)
					bn.set_meta("critter_3d", true)
					for wi in range(3):
						var wsub := IsleCritterBug3D.build_bug_node(bug_id_s, bdef, catalog, true)
						wsub.name = "Wasp_%d" % wi
						bn.add_child(wsub)
				else:
					bn = IsleCritterBug3D.build_bug_node(bug_id_s, bdef, catalog, true)
				# Soft ground-projected contact shadow disc beneath airborne bugs (matching resident_shadow_disc.gdshader!)
				if _bug_shadow_shader == null and ResourceLoader.exists("res://shaders/resident_shadow_disc.gdshader"):
					_bug_shadow_shader = load("res://shaders/resident_shadow_disc.gdshader") as Shader
				if _bug_shadow_shader != null:
					var sh_mat := ShaderMaterial.new()
					sh_mat.shader = _bug_shadow_shader
					sh_mat.render_priority = 1
					sh_mat.set_shader_parameter("opacity_scale", 0.68)
					var sh_mi := MeshInstance3D.new()
					sh_mi.name = "BugShadowDisc"
					if is_sw:
						if _bug_shadow_plane_swarm == null:
							_bug_shadow_plane_swarm = PlaneMesh.new()
							_bug_shadow_plane_swarm.size = Vector2(0.86, 0.48)
						sh_mi.mesh = _bug_shadow_plane_swarm
					else:
						if _bug_shadow_plane_norm == null:
							_bug_shadow_plane_norm = PlaneMesh.new()
							_bug_shadow_plane_norm.size = Vector2(0.56, 0.34)
						sh_mi.mesh = _bug_shadow_plane_norm
					sh_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					sh_mi.material_override = sh_mat
					bn.add_child(sh_mi)
					bn.set_meta("_bug_shadow", sh_mi)
				_critters_root.add_child(bn)
				_bug_nodes[uid] = bn
				if bn.has_meta("critter_2d_billboard"):
					_billboard_bugs[uid] = bn
			var node_b := _bug_nodes[uid] as Node3D
			var prev_p := node_b.position
			var b_pos: Vector3 = b["world_pos"] as Vector3
			node_b.position = b_pos
			if is_sw:
				var sw_idx := 0
				for ci_sw in range(node_b.get_child_count()):
					var wc := node_b.get_child(ci_sw) as Node3D
					if wc.name == "BugShadowDisc":
						continue
					var ang := _time_acc * 14.0 + float(sw_idx) * TAU / 3.0
					wc.position = Vector3(cos(ang) * 0.34, sin(_time_acc * 19.0 + float(sw_idx)) * 0.16, sin(ang) * 0.34)
					IsleCritterBug3D.animate_bug_3d(wc, _time_acc * 1.4, float(sw_idx), -ang, true)
					sw_idx += 1
			else:
				var ai_b := String(b.get("ai_state", "idle"))
				if ai_b == "threat":
					node_b.position.y += absf(sin(_time_acc * 12.0)) * 0.08
				var mv := Vector2(b_pos.x - prev_p.x, b_pos.z - prev_p.z)
				var is_mv := (mv.length_squared() > 0.00004 or ai_b in ["chase", "chasing", "crawl", "hop", "dart"])
				var h_yaw := float(node_b.get_meta("heading_yaw", 0.45))
				if mv.length_squared() > 0.00004:
					h_yaw = lerp_angle(h_yaw, atan2(mv.x, mv.y), 0.26)
					node_b.set_meta("heading_yaw", h_yaw)
				var hab_b := String(b.get("habitat", "flying"))
				var kind_b := String(node_b.get_meta("critter_kind", "beetle"))
				var is_fly := ((hab_b in ["flying", "water_surface"]) or (kind_b in ["butterfly", "dragonfly", "bee", "firefly"])) and (ai_b != "perch_flower")
				node_b.scale = Vector3.ONE
				IsleCritterBug3D.animate_bug_3d(node_b, _time_acc, float(b.get("phase", 0.0)), h_yaw, is_fly, is_mv, ai_b)
			var b_shadow := node_b.get_meta("_bug_shadow", null) as MeshInstance3D
			if b_shadow != null and is_instance_valid(b_shadow):
				var gy_bug := tile_map.world_surface_y(node_b.position.x, node_b.position.z)
				var h_above := maxf(0.0, node_b.position.y - gy_bug)
				b_shadow.position = Vector3(0.0, (gy_bug + 0.022) - node_b.position.y, 0.02)
				if b_shadow.material_override is ShaderMaterial:
					(b_shadow.material_override as ShaderMaterial).set_shader_parameter("opacity_scale", clampf(0.74 - h_above * 0.15, 0.28, 0.74))

		# Smooth skyward/hopping/scurrying escape animation for spooked bugs (zero 1-frame pop-out!)
		var b_flee_v: Variant = bugs.get("fleeing_bugs")
		if b_flee_v is Array:
			for fb_v in (b_flee_v as Array):
				var fb := fb_v as Dictionary
				var fuid := String(fb.get("uid", ""))
				if fuid.is_empty():
					continue
				want_bugs[fuid] = true
				var fbid := String(fb.get("bug_id", "bug_common_butterfly"))
				if not _bug_nodes.has(fuid) or not is_instance_valid(_bug_nodes[fuid]):
					var fbn := IsleCritterBug3D.build_bug_node(fbid, db.get_bug(fbid), catalog, false)
					_critters_root.add_child(fbn)
					_bug_nodes[fuid] = fbn
					if fbn.has_meta("critter_2d_billboard"):
						_billboard_bugs[fuid] = fbn
				var node_fb := _bug_nodes[fuid] as Node3D
				var fpos: Vector3 = fb.get("world_pos", Vector3.ZERO) as Vector3
				node_fb.position = fpos
				var vxz_f: Vector2 = fb.get("vel_xz", Vector2.ZERO) as Vector2
				var hy_f := atan2(vxz_f.x, vxz_f.y) if vxz_f.length_squared() > 0.01 else float(node_fb.get_meta("heading_yaw", 0.45))
				var fmode := String(fb.get("flee_mode", "fly_up"))
				var f_fly := fmode in ["fly_up", "dart_away"]
				var fade_b := clampf(float(fb.get("ttl", 0.0)) / 0.35, 0.08, 1.0)
				node_fb.scale = Vector3.ONE * fade_b
				IsleCritterBug3D.animate_bug_3d(node_fb, _time_acc, float(fb.get("phase", 0.0)), hy_f, f_fly, true, "fleeing")
				var f_sh := node_fb.get_meta("_bug_shadow", null) as MeshInstance3D
				if f_sh != null and is_instance_valid(f_sh):
					var gy_fb := tile_map.world_surface_y(fpos.x, fpos.z)
					f_sh.position = Vector3(0.0, (gy_fb + 0.022) - fpos.y, 0.02)
					if f_sh.material_override is ShaderMaterial:
						(f_sh.material_override as ShaderMaterial).set_shader_parameter("opacity_scale", clampf((0.68 - maxf(0.0, fpos.y - gy_fb) * 0.16) * fade_b, 0.0, 0.68))
	for old_b in _bug_nodes.keys():
		if not want_bugs.has(old_b):
			if is_instance_valid(_bug_nodes[old_b]): (_bug_nodes[old_b] as Node3D).queue_free()
			_bug_nodes.erase(old_b)
			_billboard_bugs.erase(old_b)


func _build_flat_shadow_poly_array_mesh(pts_xz: Array, y_thick: float = 0.04) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := pts_xz.size()
	if n >= 3:
		var ctr := Vector2.ZERO
		for v in pts_xz:
			ctr += v as Vector2
		ctr /= float(n)
		for i in range(n):
			var a: Vector2 = pts_xz[i] as Vector2
			var b: Vector2 = pts_xz[(i + 1) % n] as Vector2
			st.set_normal(Vector3.UP)
			st.add_vertex(Vector3(ctr.x, y_thick, ctr.y))
			st.add_vertex(Vector3(b.x, y_thick, b.y))
			st.add_vertex(Vector3(a.x, y_thick, a.y))
	st.index()
	return st.commit()


func _ensure_fish_shadow_cache(sh_sz: int) -> Dictionary:
	if _fish_sh_mat_body == null:
		_fish_sh_mat_body = StandardMaterial3D.new()
		_fish_sh_mat_body.albedo_color = Color(0.04, 0.11, 0.17, 0.38)
		_fish_sh_mat_body.roughness = 0.95
		_fish_sh_mat_body.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_fish_sh_mat_body.cull_mode = BaseMaterial3D.CULL_DISABLED
		_fish_sh_mat_body.render_priority = 2
		_fish_sh_mat_body.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_fish_sh_mat_fin = StandardMaterial3D.new()
		_fish_sh_mat_fin.albedo_color = Color(0.06, 0.14, 0.21, 0.26)
		_fish_sh_mat_fin.roughness = 0.95
		_fish_sh_mat_fin.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_fish_sh_mat_fin.cull_mode = BaseMaterial3D.CULL_DISABLED
		_fish_sh_mat_fin.render_priority = 2
		_fish_sh_mat_fin.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_fish_sh_mat_dorsal = StandardMaterial3D.new()
		_fish_sh_mat_dorsal.albedo_color = Color(0.24, 0.30, 0.38)
		_fish_sh_mat_dorsal.roughness = 0.85
		_fish_sh_mat_dorsal.cull_mode = BaseMaterial3D.CULL_DISABLED
	if _fish_shadow_mesh_cache.has(sh_sz):
		return _fish_shadow_mesh_cache[sh_sz] as Dictionary
	var sc := 0.88 + float(sh_sz - 1) * 0.18
	var body_pts := [
		Vector2(0.0, 0.56 * sc),
		Vector2(0.13 * sc, 0.46 * sc),
		Vector2(0.20 * sc, 0.24 * sc),
		Vector2(0.17 * sc, -0.04 * sc),
		Vector2(0.08 * sc, -0.32 * sc),
		Vector2(0.0, -0.36 * sc),
		Vector2(-0.08 * sc, -0.32 * sc),
		Vector2(-0.17 * sc, -0.04 * sc),
		Vector2(-0.20 * sc, 0.24 * sc),
		Vector2(-0.13 * sc, 0.46 * sc),
	]
	var entry: Dictionary = {
		"sc": sc,
		"body": _build_flat_shadow_poly_array_mesh(body_pts, 0.03),
		"pfin_l": null,
		"pfin_r": null,
		"tail": _build_flat_shadow_poly_array_mesh([
			Vector2(0.0, 0.02 * sc),
			Vector2(0.07 * sc, -0.06 * sc),
			Vector2(0.22 * sc, -0.34 * sc),
			Vector2(0.0, -0.20 * sc),
			Vector2(-0.22 * sc, -0.34 * sc),
			Vector2(-0.07 * sc, -0.06 * sc),
		], 0.028),
		"dorsal": null,
	}
	if sh_sz >= 4:
		entry["pfin_l"] = _build_flat_shadow_poly_array_mesh([
			Vector2(-0.14 * sc, 0.20 * sc),
			Vector2(-0.36 * sc, 0.04 * sc),
			Vector2(-0.30 * sc, -0.06 * sc),
			Vector2(-0.14 * sc, 0.06 * sc),
		], 0.025)
		entry["pfin_r"] = _build_flat_shadow_poly_array_mesh([
			Vector2(0.14 * sc, 0.20 * sc),
			Vector2(0.36 * sc, 0.04 * sc),
			Vector2(0.30 * sc, -0.06 * sc),
			Vector2(0.14 * sc, 0.06 * sc),
		], 0.025)
	if sh_sz == 7:
		var st_d := SurfaceTool.new()
		st_d.begin(Mesh.PRIMITIVE_TRIANGLES)
		var v0 := Vector3(0.0, 0.02, 0.24 * sc)
		var v1 := Vector3(0.0, 0.44, -0.04 * sc)
		var v2 := Vector3(0.0, 0.02, -0.14 * sc)
		var v3 := Vector3(0.0, 0.22, -0.06 * sc)
		for side_x in [-0.028, 0.028]:
			var off := Vector3(side_x, 0.0, 0.0)
			st_d.set_normal(Vector3(signf(side_x), 0.1, 0.0).normalized())
			st_d.add_vertex(v0 + off); st_d.add_vertex(v1 + off); st_d.add_vertex(v3 + off)
			st_d.add_vertex(v0 + off); st_d.add_vertex(v3 + off); st_d.add_vertex(v2 + off)
		st_d.index()
		entry["dorsal"] = st_d.commit()
	_fish_shadow_mesh_cache[sh_sz] = entry
	return entry


func sync_fishing_charge_preview(active: bool, tip_pos: Vector3, target_pos: Vector3, valid_water: bool, charge_ratio: float) -> void:
	## Live 3D water landing ring + parabolic dotted arc while holding fishing rod to charge cast length!
	if _critters_root == null or not is_instance_valid(_critters_root):
		return
	if not active:
		if _fish_aim_ring != null and is_instance_valid(_fish_aim_ring):
			_fish_aim_ring.visible = false
		for dm in _fish_aim_dots:
			if dm != null and is_instance_valid(dm):
				dm.visible = false
		return
	if _fish_aim_mat_ok == null:
		_fish_aim_mat_ok = StandardMaterial3D.new()
		_fish_aim_mat_ok.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_fish_aim_mat_ok.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_fish_aim_mat_ok.albedo_color = Color(0.46, 0.92, 0.62, 0.88)
		_fish_aim_mat_ok.render_priority = 3
		_fish_aim_mat_bad = StandardMaterial3D.new()
		_fish_aim_mat_bad.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_fish_aim_mat_bad.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_fish_aim_mat_bad.albedo_color = Color(0.95, 0.44, 0.36, 0.82)
		_fish_aim_mat_bad.render_priority = 3
	if _fish_aim_ring == null or not is_instance_valid(_fish_aim_ring):
		_fish_aim_ring = _make_ring_mesh(0.46, 0.08)
		_critters_root.add_child(_fish_aim_ring)
	if _fish_aim_dots.is_empty():
		var dot_mesh := BoxMesh.new()
		dot_mesh.size = Vector3(0.11, 0.11, 0.11)
		for _i in range(6):
			var dmi := MeshInstance3D.new()
			dmi.mesh = dot_mesh
			dmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_critters_root.add_child(dmi)
			_fish_aim_dots.append(dmi)
	var mat := _fish_aim_mat_ok if valid_water else _fish_aim_mat_bad
	var pulse := 0.94 + sin(_time_acc * 9.0) * 0.10
	_fish_aim_ring.visible = true
	_fish_aim_ring.material_override = mat
	_fish_aim_ring.position = Vector3(target_pos.x, target_pos.y + 0.14, target_pos.z)
	_fish_aim_ring.scale = Vector3.ONE * (pulse * lerpf(0.85, 1.15, clampf(charge_ratio, 0.0, 1.0)))

	var f_dist := Vector2(target_pos.x - tip_pos.x, target_pos.z - tip_pos.z).length()
	var ctrl_y := maxf(tip_pos.y, target_pos.y) + 0.82 + f_dist * 0.13
	for i in range(_fish_aim_dots.size()):
		var dmi := _fish_aim_dots[i]
		if dmi == null or not is_instance_valid(dmi):
			continue
		var u := float(i + 1) / float(_fish_aim_dots.size() + 1)
		var inv_u := 1.0 - u
		var horiz := tip_pos.lerp(target_pos, u)
		var py := inv_u * inv_u * tip_pos.y + 2.0 * inv_u * u * ctrl_y + u * u * target_pos.y
		dmi.visible = true
		dmi.material_override = mat
		dmi.position = Vector3(horiz.x, py, horiz.z)
		dmi.scale = Vector3.ONE * lerpf(0.72, 1.05, sin(u * PI))


func _build_articulated_fish_shadow(sh_sz: int) -> Node3D:
	## Cached smooth streamline underwater fish shadow (0 SurfaceTool/material allocs after warm-up).
	var entry := _ensure_fish_shadow_cache(sh_sz)
	var sc := float(entry["sc"])
	var fn := Node3D.new()

	var body_mi := MeshInstance3D.new()
	body_mi.mesh = entry["body"] as ArrayMesh
	body_mi.material_override = _fish_sh_mat_body
	body_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	fn.add_child(body_mi)

	if entry["pfin_l"] != null:
		var fl := MeshInstance3D.new()
		fl.mesh = entry["pfin_l"] as ArrayMesh
		fl.material_override = _fish_sh_mat_fin
		fl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		fn.add_child(fl)
		var fr := MeshInstance3D.new()
		fr.mesh = entry["pfin_r"] as ArrayMesh
		fr.material_override = _fish_sh_mat_fin
		fr.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		fn.add_child(fr)

	var tpiv := Node3D.new()
	tpiv.name = "TailPivot"
	tpiv.position = Vector3(0.0, 0.0, -0.30 * sc)
	fn.add_child(tpiv)
	var tail_mi := MeshInstance3D.new()
	tail_mi.mesh = entry["tail"] as ArrayMesh
	tail_mi.material_override = _fish_sh_mat_fin
	tail_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	tpiv.add_child(tail_mi)
	fn.set_meta("_tail_piv", tpiv)

	if entry["dorsal"] != null:
		var fin_mi := MeshInstance3D.new()
		fin_mi.mesh = entry["dorsal"] as ArrayMesh
		fin_mi.material_override = _fish_sh_mat_dorsal
		fn.add_child(fin_mi)
	return fn


func play_fish_catch_arc(fish_id: String, start_pos: Vector3, player_pos: Vector3, variant_override: String = "", fish_meta: Dictionary = {}) -> void:
	## Launches the real sculpted procedural 3D fish in a joyful parabolic leap out of the water straight into Clover's hands!
	if _critters_root == null:
		return
	var node := IsleItemModelForgeScript.build_item_model(fish_id, db, catalog, variant_override, fish_meta)
	node.position = start_pos
	node.scale = Vector3.ONE * 1.15
	_critters_root.add_child(node)
	if node.has_meta("critter_2d_billboard"):
		CritterSpriteForgeScript.sync_billboard_to_camera(node, _last_cam_pitch, _last_cam_yaw)
	_drop_arcs.append({
		"node": node,
		"start": start_pos,
		"end": player_pos + Vector3(0.0, 1.35, 0.15),
		"t": 0.0,
		"dur": 0.56,
		"multi_bounce": false,
	})
	# Sparkling water droplets bursting at the catch point
	for i in range(6):
		var a := float(i) * TAU / 6.0
		var dr := _make_box_mesh(Vector3(0.12, 0.12, 0.12), Color("#EBF7FA"), true)
		dr.position = start_pos + Vector3(0.0, 0.12, 0.0)
		_critters_root.add_child(dr)
		_craft_puffs.append({
			"node": dr,
			"vel": Vector3(cos(a) * 1.6, 2.2 + float(i % 2) * 0.5, sin(a) * 1.6),
			"t": 0.0,
			"dur": 0.42,
		})


func play_bug_catch_arc(bug_id: String, start_pos: Vector3, player_pos: Vector3) -> void:
	if _critters_root == null:
		return
	var node := IsleItemModelForgeScript.build_item_model(bug_id, db, catalog)
	node.position = start_pos
	node.scale = Vector3.ONE * 1.1
	_critters_root.add_child(node)
	if node.has_meta("critter_2d_billboard"):
		CritterSpriteForgeScript.sync_billboard_to_camera(node, _last_cam_pitch, _last_cam_yaw)
	_drop_arcs.append({
		"node": node,
		"start": start_pos,
		"end": player_pos + Vector3(0.0, 1.35, 0.15),
		"t": 0.0,
		"dur": 0.46,
		"multi_bounce": false,
	})


func _make_ring_mesh(radius: float, thickness: float) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segs := 16
	var r0 := maxf(0.05, radius - thickness)
	var r1 := radius
	for i in range(segs):
		var a0 := float(i) * TAU / float(segs)
		var a1 := float(i + 1) * TAU / float(segs)
		var p0 := Vector3(cos(a0) * r0, 0.0, sin(a0) * r0)
		var p1 := Vector3(cos(a0) * r1, 0.0, sin(a0) * r1)
		var p2 := Vector3(cos(a1) * r1, 0.0, sin(a1) * r1)
		var p3 := Vector3(cos(a1) * r0, 0.0, sin(a1) * r0)
		st.set_normal(Vector3.UP)
		st.add_vertex(p0); st.add_vertex(p2); st.add_vertex(p1)
		st.add_vertex(p0); st.add_vertex(p3); st.add_vertex(p2)
	st.index()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	return mi


func sh_sz_hash(s: String) -> int:
	return s.hash() & 255


func _get_shared_merged_std_mat(emissive: bool) -> StandardMaterial3D:
	var key := "1" if emissive else "0"
	if _shared_merged_std_mats.has(key):
		return _shared_merged_std_mats[key] as StandardMaterial3D
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.92
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED if emissive else BaseMaterial3D.SHADING_MODE_PER_PIXEL
	_shared_merged_std_mats[key] = mat
	return mat


func _merge_static_landmark_meshes(root: Node3D, name_prefix: String = "MergedStatic", exclude_nodes: Array = []) -> void:
	## PaletteMeshBatcher for procedural landmarks/buildings: merges static `_mv_prim` MeshInstance3D
	## subtrees into 1-3 indexed ArrayMesh buckets (palette shader vs opaque std vs unshaded std)
	## while leaving catalog GLB/UGC pieces, OutdoorBuildingBuilder walls, colliders & animated pivots intact.
	if root == null:
		return
	var excl_set: Dictionary = {}
	for en in exclude_nodes:
		if en != null:
			excl_set[en] = true
	var pal_buckets: Dictionary = {} # cast_shadow_int -> SurfaceTool
	var std_buckets: Dictionary = {} # "em|cast" -> {st, em, cast}
	var to_remove: Array[MeshInstance3D] = []
	var queue: Array[Dictionary] = []
	for ch in root.get_children():
		queue.append({"node": ch, "xf": Transform3D.IDENTITY})
	while not queue.is_empty():
		var item: Dictionary = queue.pop_front()
		var n := item["node"] as Node
		if excl_set.has(n) or n.name == OutdoorBuildingBuilder.ROOF_GROUP_NAME or n.has_meta("is_building_roof_group"):
			continue
		var parent_xf := item["xf"] as Transform3D
		if n is MeshInstance3D and n.has_meta("_mv_prim"):
			var mi := n as MeshInstance3D
			if mi.mesh == null or mi.get_child_count() > 0 or mi.mesh.get_surface_count() != 1:
				continue
			var arrays := mi.mesh.surface_get_arrays(0)
			if arrays.is_empty():
				continue
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var norms: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
			if verts.is_empty() or norms.size() != verts.size():
				continue
			var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			var xf := parent_xf * mi.transform
			var det := xf.basis.determinant()
			if absf(det) < 1e-8:
				continue
			var n_basis := xf.basis.inverse().transposed()
			var flip_w := det < 0.0
			var c_mode := int(mi.cast_shadow)
			if _mat_palette != null and mi.material_override == _mat_palette:
				var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
				if uvs.size() != verts.size():
					continue
				if not pal_buckets.has(c_mode):
					var st_p := SurfaceTool.new()
					st_p.begin(Mesh.PRIMITIVE_TRIANGLES)
					pal_buckets[c_mode] = st_p
				var st := pal_buckets[c_mode] as SurfaceTool
				if indices.size() > 0:
					var ti := 0
					while ti + 2 < indices.size():
						var i0 := indices[ti]
						var i1 := indices[ti + (2 if flip_w else 1)]
						var i2 := indices[ti + (1 if flip_w else 2)]
						st.set_color(Color.WHITE); st.set_uv(uvs[i0]); st.set_normal((n_basis * norms[i0]).normalized()); st.add_vertex(xf * verts[i0])
						st.set_color(Color.WHITE); st.set_uv(uvs[i1]); st.set_normal((n_basis * norms[i1]).normalized()); st.add_vertex(xf * verts[i1])
						st.set_color(Color.WHITE); st.set_uv(uvs[i2]); st.set_normal((n_basis * norms[i2]).normalized()); st.add_vertex(xf * verts[i2])
						ti += 3
				else:
					var vi := 0
					while vi + 2 < verts.size():
						var v0 := vi
						var v1 := vi + (2 if flip_w else 1)
						var v2 := vi + (1 if flip_w else 2)
						st.set_color(Color.WHITE); st.set_uv(uvs[v0]); st.set_normal((n_basis * norms[v0]).normalized()); st.add_vertex(xf * verts[v0])
						st.set_color(Color.WHITE); st.set_uv(uvs[v1]); st.set_normal((n_basis * norms[v1]).normalized()); st.add_vertex(xf * verts[v1])
						st.set_color(Color.WHITE); st.set_uv(uvs[v2]); st.set_normal((n_basis * norms[v2]).normalized()); st.add_vertex(xf * verts[v2])
						vi += 3
				to_remove.append(mi)
			elif mi.material_override is StandardMaterial3D:
				var smat := mi.material_override as StandardMaterial3D
				if smat.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED or smat.albedo_texture != null or smat.cull_mode != BaseMaterial3D.CULL_BACK:
					continue
				var is_em := (smat.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED)
				var skey := "%d|%d" % [1 if is_em else 0, c_mode]
				if not std_buckets.has(skey):
					var st_s := SurfaceTool.new()
					st_s.begin(Mesh.PRIMITIVE_TRIANGLES)
					std_buckets[skey] = {"st": st_s, "em": is_em, "cast": c_mode}
				var st_b := std_buckets[skey]["st"] as SurfaceTool
				var col := smat.albedo_color
				if indices.size() > 0:
					var ti2 := 0
					while ti2 + 2 < indices.size():
						var i0 := indices[ti2]
						var i1 := indices[ti2 + (2 if flip_w else 1)]
						var i2 := indices[ti2 + (1 if flip_w else 2)]
						st_b.set_color(col); st_b.set_normal((n_basis * norms[i0]).normalized()); st_b.add_vertex(xf * verts[i0])
						st_b.set_color(col); st_b.set_normal((n_basis * norms[i1]).normalized()); st_b.add_vertex(xf * verts[i1])
						st_b.set_color(col); st_b.set_normal((n_basis * norms[i2]).normalized()); st_b.add_vertex(xf * verts[i2])
						ti2 += 3
				else:
					var vi2 := 0
					while vi2 + 2 < verts.size():
						var v0 := vi2
						var v1 := vi2 + (2 if flip_w else 1)
						var v2 := vi2 + (1 if flip_w else 2)
						st_b.set_color(col); st_b.set_normal((n_basis * norms[v0]).normalized()); st_b.add_vertex(xf * verts[v0])
						st_b.set_color(col); st_b.set_normal((n_basis * norms[v1]).normalized()); st_b.add_vertex(xf * verts[v1])
						st_b.set_color(col); st_b.set_normal((n_basis * norms[v2]).normalized()); st_b.add_vertex(xf * verts[v2])
						vi2 += 3
				to_remove.append(mi)
		elif n is Node3D and not (n is StaticBody3D) and not (n is OmniLight3D) and not (n is MeshInstance3D) and not (n is MultiMeshInstance3D):
			var n3 := n as Node3D
			var sub_xf := parent_xf * n3.transform
			for gch in n3.get_children():
				queue.append({"node": gch, "xf": sub_xf})
	if to_remove.size() <= 1:
		_instance_repeated_static_submeshes(root, name_prefix, excl_set)
		return
	for mi_old in to_remove:
		var p_old := mi_old.get_parent()
		if p_old != null:
			p_old.remove_child(mi_old)
		mi_old.free()
	var idx_out := 0
	for c_key in pal_buckets.keys():
		var st_p2 := pal_buckets[c_key] as SurfaceTool
		st_p2.index()
		var am_p := st_p2.commit()
		if am_p == null:
			continue
		var mi_p := MeshInstance3D.new()
		mi_p.name = "%s_Pal%d" % [name_prefix, idx_out]
		mi_p.mesh = am_p
		mi_p.material_override = _mat_palette
		mi_p.cast_shadow = int(c_key) as GeometryInstance3D.ShadowCastingSetting
		root.add_child(mi_p)
		idx_out += 1
	for s_key in std_buckets.keys():
		var sb: Dictionary = std_buckets[s_key] as Dictionary
		var st_s2 := sb["st"] as SurfaceTool
		st_s2.index()
		var am_s := st_s2.commit()
		if am_s == null:
			continue
		var mi_s := MeshInstance3D.new()
		mi_s.name = "%s_Std%d" % [name_prefix, idx_out]
		mi_s.mesh = am_s
		mi_s.material_override = _get_shared_merged_std_mat(bool(sb["em"]))
		mi_s.cast_shadow = int(sb["cast"]) as GeometryInstance3D.ShadowCastingSetting
		root.add_child(mi_s)
		idx_out += 1
	_instance_repeated_static_submeshes(root, name_prefix, excl_set)


static func _mendelian_flower_mm_key(item_id: String, fmd: Dictionary) -> String:
	return "m7flower|%s|%s|%s|%d|%d" % [
		item_id,
		String(fmd.get("species", "")),
		String(fmd.get("color", "")),
		int(fmd.get("stage", 3)),
		1 if bool(fmd.get("wilted", false)) else 0,
	]


func _get_or_build_mm_proto(cache_key: String, build_proto_fn: Callable) -> Dictionary:
	var full_key := "%s|%d" % [cache_key, catalog.get_instance_id() if catalog != null else 0]
	if _prop_mm_proto_cache.has(full_key):
		return _prop_mm_proto_cache[full_key] as Dictionary
	var tmp := Node3D.new()
	build_proto_fn.call(tmp)
	var found_mi: MeshInstance3D = null
	var rel_xf := Transform3D.IDENTITY
	if tmp.get_child_count() == 1 and tmp.get_child(0) is MeshInstance3D:
		found_mi = tmp.get_child(0) as MeshInstance3D
		rel_xf = found_mi.transform
	else:
		var all_mis := tmp.find_children("*", "MeshInstance3D", true, false)
		if all_mis.size() == 1:
			found_mi = all_mis[0] as MeshInstance3D
			var cur: Node = found_mi
			while cur != null and cur != tmp and cur is Node3D:
				rel_xf = (cur as Node3D).transform * rel_xf
				cur = cur.get_parent()
	if found_mi == null or found_mi.mesh == null or found_mi.mesh.get_surface_count() == 0:
		tmp.free()
		return {}
	var base_mesh := found_mi.mesh.duplicate(false) as ArrayMesh
	if base_mesh == null:
		tmp.free()
		return {}
	for s in range(base_mesh.get_surface_count()):
		var mat: Material = found_mi.material_override
		if mat == null:
			mat = found_mi.get_surface_override_material(s)
		if mat == null:
			mat = found_mi.mesh.surface_get_material(s)
		if mat != null:
			base_mesh.surface_set_material(s, mat)
	var proto := {
		"mesh": base_mesh,
		"cast_shadow": int(found_mi.cast_shadow),
		"layers": found_mi.layers,
		"child_xf": rel_xf,
	}
	tmp.free()
	_prop_mm_proto_cache[full_key] = proto
	return proto


func _spawn_repeated_visual_as_multimesh(
	parent: Node3D,
	mm_name: String,
	cache_key: String,
	transforms: Array[Transform3D],
	build_proto_fn: Callable
) -> void:
	if parent == null or transforms.is_empty():
		return
	var proto := _get_or_build_mm_proto(cache_key, build_proto_fn)
	if proto.is_empty():
		for xf in transforms:
			var fb := Node3D.new()
			fb.transform = xf
			build_proto_fn.call(fb)
			parent.add_child(fb)
		return
	var child_xf: Transform3D = proto["child_xf"] as Transform3D
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = proto["mesh"] as Mesh
	mm.instance_count = transforms.size()
	for i in range(transforms.size()):
		mm.set_instance_transform(i, transforms[i] * child_xf)
	var mmi := MultiMeshInstance3D.new()
	mmi.name = mm_name
	mmi.multimesh = mm
	mmi.cast_shadow = int(proto["cast_shadow"]) as GeometryInstance3D.ShadowCastingSetting
	mmi.layers = int(proto["layers"])
	parent.add_child(mmi)


func _clear_ambient_flora_multimeshes() -> void:
	for fk in _flora_mm_nodes.keys():
		var mmi: MultiMeshInstance3D = _flora_mm_nodes[fk] as MultiMeshInstance3D
		if mmi != null and is_instance_valid(mmi):
			mmi.queue_free()
	_flora_mm_nodes.clear()
	_flora_batches_dirty = false


func _flush_ambient_flora_multimeshes() -> void:
	_flora_batches_dirty = false
	if _flora_root == null or not is_instance_valid(_flora_root):
		return
	var grouped: Dictionary = {} # "flora_id|variant" -> {fid, var_s, xfs: Array[Transform3D]}
	for ak: Vector2i in _acre_flora_nodes:
		var holder: Node3D = _acre_flora_nodes[ak] as Node3D
		if holder == null or not is_instance_valid(holder) or not holder.has_meta("flora_entries"):
			continue
		var entries: Dictionary = holder.get_meta("flora_entries") as Dictionary
		for fd_v in entries.values():
			var fd := fd_v as Dictionary
			var fid := String(fd.get("flora_id", ""))
			if fid.is_empty():
				continue
			var var_s := String(fd.get("variant", "default"))
			var gkey := fid + "|" + var_s
			if not grouped.has(gkey):
				grouped[gkey] = {"fid": fid, "var_s": var_s, "xfs": [] as Array[Transform3D]}
			var pos: Vector3 = fd["pos"] as Vector3
			var yaw := deg_to_rad(float(fd["rot_deg"]))
			var sc: Vector3 = fd["scale"] as Vector3
			(grouped[gkey]["xfs"] as Array[Transform3D]).append(Transform3D(Basis(Vector3.UP, yaw).scaled(sc), pos))

	var stale_keys: Array[String] = []
	for ex_k: String in _flora_mm_nodes.keys():
		if not grouped.has(ex_k):
			stale_keys.append(ex_k)
	for sk in stale_keys:
		var old_mmi: MultiMeshInstance3D = _flora_mm_nodes[sk] as MultiMeshInstance3D
		if old_mmi != null and is_instance_valid(old_mmi):
			old_mmi.queue_free()
		_flora_mm_nodes.erase(sk)

	for gkey: String in grouped.keys():
		var g: Dictionary = grouped[gkey] as Dictionary
		var fid_g := String(g["fid"])
		var var_g := String(g["var_s"])
		var xfs_g: Array[Transform3D] = g["xfs"] as Array[Transform3D]
		var proto := _get_or_build_mm_proto("flora|" + gkey, func(tmp: Node3D) -> void:
			var inst := _instantiate_catalog_block(fid_g, var_g, false)
			if inst != null:
				tmp.add_child(inst)
		)
		if proto.is_empty():
			continue
		var child_xf: Transform3D = proto["child_xf"] as Transform3D
		var mmi_f: MultiMeshInstance3D = _flora_mm_nodes.get(gkey, null) as MultiMeshInstance3D
		if mmi_f == null or not is_instance_valid(mmi_f):
			mmi_f = MultiMeshInstance3D.new()
			mmi_f.name = "FloraMM_%s_%s" % [fid_g, var_g]
			var mm_new := MultiMesh.new()
			mm_new.transform_format = MultiMesh.TRANSFORM_3D
			mmi_f.multimesh = mm_new
			_flora_root.add_child(mmi_f)
			_flora_mm_nodes[gkey] = mmi_f
		var mm := mmi_f.multimesh
		mm.mesh = proto["mesh"] as Mesh
		mm.instance_count = xfs_g.size()
		for idx in range(xfs_g.size()):
			mm.set_instance_transform(idx, xfs_g[idx] * child_xf)
		mmi_f.cast_shadow = int(proto["cast_shadow"]) as GeometryInstance3D.ShadowCastingSetting
		mmi_f.layers = int(proto["layers"])


func _instance_repeated_static_submeshes(root: Node3D, name_prefix: String, excl_set: Dictionary) -> void:
	if root == null or name_prefix.contains("Horizon") or name_prefix.contains("Boundary"):
		return
	var groups: Dictionary = {} # sig -> {mesh: Mesh, mats: Array, cast: int, layers: int, items: Array}
	var queue: Array[Dictionary] = []
	for ch in root.get_children():
		queue.append({"node": ch, "xf": Transform3D.IDENTITY})
	while not queue.is_empty():
		var item: Dictionary = queue.pop_front()
		var n := item["node"] as Node
		if excl_set.has(n) or n.name == OutdoorBuildingBuilder.ROOF_GROUP_NAME or n.has_meta("is_building_roof_group") or n.has_meta("_venue_bldg_rec") or n.has_meta("_stall_lamp_rec") or n.name == OutdoorBuildingBuilder.VENUE_LAMP_NODE_NAME or n.name == "StallManagerLamp":
			continue
		var parent_xf := item["xf"] as Transform3D
		if n is MeshInstance3D and not n.has_meta("_mv_prim"):
			var mi := n as MeshInstance3D
			if not mi.visible or mi.mesh == null or mi.get_child_count() > 0 or mi.material_overlay != null:
				continue
			var sc := mi.mesh.get_surface_count()
			if sc <= 0 or not (mi.mesh is ArrayMesh):
				continue
			var mats: Array[Material] = []
			var mat_ids := PackedStringArray()
			for s in range(sc):
				var m: Material = mi.material_override
				if m == null:
					m = mi.get_surface_override_material(s)
				if m == null:
					m = mi.mesh.surface_get_material(s)
				mats.append(m)
				mat_ids.append(str(m.get_instance_id()) if m != null else "0")
			var sig := "%d|%s|%d|%d" % [mi.mesh.get_instance_id(), ",".join(mat_ids), int(mi.cast_shadow), mi.layers]
			if not groups.has(sig):
				groups[sig] = {"mesh": mi.mesh, "mats": mats, "cast": int(mi.cast_shadow), "layers": mi.layers, "items": []}
			(groups[sig]["items"] as Array).append({"mi": mi, "xf": parent_xf * mi.transform})
		elif n is Node3D and not (n is CollisionObject3D) and not (n is OmniLight3D) and not (n is MeshInstance3D) and not (n is MultiMeshInstance3D):
			var n3 := n as Node3D
			if not n3.visible:
				continue
			var sub_xf := parent_xf * n3.transform
			for gch in n3.get_children():
				queue.append({"node": gch, "xf": sub_xf})

	var mm_idx := 0
	for sig: String in groups.keys():
		var g: Dictionary = groups[sig] as Dictionary
		var items: Array = g["items"] as Array
		if items.size() < 2:
			continue
		var base_am := (g["mesh"] as ArrayMesh).duplicate(false) as ArrayMesh
		if base_am == null:
			continue
		var mats_g: Array = g["mats"] as Array
		for s in range(base_am.get_surface_count()):
			if s < mats_g.size() and mats_g[s] != null:
				base_am.surface_set_material(s, mats_g[s] as Material)
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = base_am
		mm.instance_count = items.size()
		for i in range(items.size()):
			var entry: Dictionary = items[i] as Dictionary
			mm.set_instance_transform(i, entry["xf"] as Transform3D)
			var old_mi := entry["mi"] as MeshInstance3D
			if is_instance_valid(old_mi):
				var p_old := old_mi.get_parent()
				if p_old != null:
					p_old.remove_child(old_mi)
				old_mi.free()
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "%s_CatMM%d" % [name_prefix, mm_idx]
		mmi.multimesh = mm
		mmi.cast_shadow = int(g["cast"]) as GeometryInstance3D.ShadowCastingSetting
		mmi.layers = int(g["layers"])
		root.add_child(mmi)
		mm_idx += 1


func _make_palette_box(sz: Vector3, ramp_name: String) -> MeshInstance3D:
	## 100% MaiValley toon_palette.gdshader indexed procedural mesh box (ZERO flat StandardMaterial3D greybox!)
	if _mat_palette == null or catalog == null:
		return _make_box_mesh(sz, Color("#B89872"))
	var uv := catalog.get_ramp_uv(ramp_name)
	var hx := sz.x * 0.5; var hy := sz.y * 0.5; var hz := sz.z * 0.5
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var v000 := Vector3(-hx, -hy, -hz); var v100 := Vector3(hx, -hy, -hz)
	var v110 := Vector3(hx, hy, -hz); var v010 := Vector3(-hx, hy, -hz)
	var v001 := Vector3(-hx, -hy, hz); var v101 := Vector3(hx, -hy, hz)
	var v111 := Vector3(hx, hy, hz); var v011 := Vector3(-hx, hy, hz)
	var faces := [
		[v010, v110, v111, v011, Vector3.UP],
		[v001, v101, v100, v000, Vector3.DOWN],
		[v011, v111, v101, v001, Vector3(0, 0, 1)],
		[v110, v010, v000, v100, Vector3(0, 0, -1)],
		[v111, v110, v100, v101, Vector3(1, 0, 0)],
		[v010, v011, v001, v000, Vector3(-1, 0, 0)],
	]
	for fc in faces:
		st.set_color(Color.WHITE); st.set_normal(fc[4] as Vector3); st.set_uv(uv)
		st.add_vertex(fc[0] as Vector3); st.add_vertex(fc[1] as Vector3); st.add_vertex(fc[2] as Vector3)
		st.add_vertex(fc[0] as Vector3); st.add_vertex(fc[2] as Vector3); st.add_vertex(fc[3] as Vector3)
	st.index()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = _mat_palette
	mi.set_meta("_mv_prim", true)
	return mi


func _make_palette_cyl(radius_top: float, radius_bot: float, height: float, ramp_name: String, radial_seg: int = 8) -> MeshInstance3D:
	## Palette-shaded indexed tapered cylinder mesh for masts, fenders, bowsprit, helm & brass railings (zero pure black!).
	var segs := maxi(5, radial_seg)
	if _mat_palette == null or catalog == null:
		var mi_fb := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = radius_top
		cm.bottom_radius = radius_bot
		cm.height = height
		cm.radial_segments = segs
		mi_fb.mesh = cm
		var m_fb := StandardMaterial3D.new()
		m_fb.albedo_color = Color("#B89872")
		m_fb.roughness = 0.92
		mi_fb.material_override = m_fb
		mi_fb.set_meta("_mv_prim", true)
		return mi_fb
	var uv := catalog.get_ramp_uv(ramp_name)
	var hy := height * 0.5
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(segs):
		var a0 := TAU * float(i) / float(segs)
		var a1 := TAU * float(i + 1) / float(segs)
		var c0 := cos(a0); var s0 := sin(a0)
		var c1 := cos(a1); var s1 := sin(a1)
		var b0 := Vector3(c0 * radius_bot, -hy, s0 * radius_bot)
		var b1 := Vector3(c1 * radius_bot, -hy, s1 * radius_bot)
		var t0 := Vector3(c0 * radius_top, hy, s0 * radius_top)
		var t1 := Vector3(c1 * radius_top, hy, s1 * radius_top)
		var n0 := Vector3(c0, 0.0, s0).normalized()
		var n1 := Vector3(c1, 0.0, s1).normalized()
		# Side quad
		st.set_color(Color.WHITE); st.set_uv(uv)
		st.set_normal(n0); st.add_vertex(t0)
		st.set_normal(n1); st.add_vertex(t1)
		st.set_normal(n1); st.add_vertex(b1)
		st.set_normal(n0); st.add_vertex(t0)
		st.set_normal(n1); st.add_vertex(b1)
		st.set_normal(n0); st.add_vertex(b0)
		# Top cap
		if radius_top > 0.001:
			st.set_normal(Vector3.UP)
			st.add_vertex(Vector3(0.0, hy, 0.0)); st.add_vertex(t1); st.add_vertex(t0)
		# Bottom cap
		if radius_bot > 0.001:
			st.set_normal(Vector3.DOWN)
			st.add_vertex(Vector3(0.0, -hy, 0.0)); st.add_vertex(b0); st.add_vertex(b1)
	st.index()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = _mat_palette
	mi.set_meta("_mv_prim", true)
	return mi


func _make_shared_campfire_ember(is_gold: bool) -> MeshInstance3D:
	if _ember_shared_mesh == null:
		_ember_shared_mesh = BoxMesh.new()
		_ember_shared_mesh.size = Vector3(0.075, 0.075, 0.075)
	if _ember_mat_hi == null:
		_ember_mat_hi = StandardMaterial3D.new()
		_ember_mat_hi.albedo_color = Color("#FFD272", 0.95)
		_ember_mat_hi.roughness = 0.92
		_ember_mat_hi.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_ember_mat_hi.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if _ember_mat_lo == null:
		_ember_mat_lo = StandardMaterial3D.new()
		_ember_mat_lo.albedo_color = Color("#FF9448", 0.92)
		_ember_mat_lo.roughness = 0.92
		_ember_mat_lo.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_ember_mat_lo.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var mi := MeshInstance3D.new()
	mi.mesh = _ember_shared_mesh
	mi.material_override = _ember_mat_hi if is_gold else _ember_mat_lo
	return mi


func _make_box_mesh(sz: Vector3, col: Color, emissive: bool = false, unique_mat: bool = false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mkey := "%.3f|%.3f|%.3f" % [sz.x, sz.y, sz.z]
	var bm: BoxMesh = _shared_box_meshes.get(mkey, null) as BoxMesh
	if bm == null:
		bm = BoxMesh.new()
		bm.size = sz
		if _shared_box_meshes.size() < 256:
			_shared_box_meshes[mkey] = bm
	mi.mesh = bm
	var safe_c := Color(maxf(col.r, 0.14), maxf(col.g, 0.10), maxf(col.b, 0.10), col.a)
	if unique_mat:
		var m_u := StandardMaterial3D.new()
		m_u.albedo_color = safe_c
		m_u.roughness = 0.92
		m_u.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED if emissive else BaseMaterial3D.SHADING_MODE_PER_PIXEL
		if col.a < 0.99:
			m_u.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mi.material_override = m_u
	else:
		var ckey := "%s|%d" % [safe_c.to_html(true), 1 if emissive else 0]
		var m_s: StandardMaterial3D = _shared_box_mats.get(ckey, null) as StandardMaterial3D
		if m_s == null:
			m_s = StandardMaterial3D.new()
			m_s.albedo_color = safe_c
			m_s.roughness = 0.92
			m_s.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED if emissive else BaseMaterial3D.SHADING_MODE_PER_PIXEL
			if col.a < 0.99:
				m_s.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			if _shared_box_mats.size() < 256:
				_shared_box_mats[ckey] = m_s
		mi.material_override = m_s
	mi.set_meta("_mv_prim", true)
	return mi


func _make_dew_orb(radius: float, ramp_name: String = "sky_water") -> MeshInstance3D:
	## Sculpted shimmering dewdrop / mulch motes using ValleyCatalog glass shader slot (ZERO BoxMesh!).
	return IslePlant3D._get_or_build("dew|%.3f|%s" % [radius, ramp_name], catalog, func(sctx: IsleCritter3DSculpt.SculptCtx) -> void:
		IsleCritter3DSculpt.add_ellipsoid(sctx, Vector3.ZERO, Vector3(radius, radius * 1.22, radius), ramp_name, Vector3.ZERO, 4, 6, 1.0, "glass")
	, "DewOrbMesh", "warm", false)


func sync_design_weather(rain: float, snow: float) -> void:
	for mat: StandardMaterial3D in _design_mat_cache.values():
		mat.roughness = lerpf(0.94, 0.42, rain)
		mat.albedo_color = Color.WHITE.lerp(Color("#CFDCEE"), rain)
		mat.emission_enabled = snow > 0.01
		if mat.emission_enabled:
			mat.emission = Color("#ECF4F9") * (snow * 0.24)


func sync_m5_world_effects(diving: Variant, designs: Variant, ugc_registry: Variant = null) -> void:
	## Syncs floating 3D sea otter `otter_langzhe`, custom design 2x2m ground mats, and optional G10 plaza easel!
	if _critters_root == null or tile_map == null:
		return
	if designs != null:
		_designs_ref = designs
	if ugc_registry != null:
		_ugc_registry_ref = ugc_registry
	if _ugc_registry_ref != null:
		sync_plaza_easel(_ugc_registry_ref, _designs_ref if _designs_ref != null else designs)
	# Sea otter visual spawning deferred; keep custom ground design mats active.
	if _otter_node != null and is_instance_valid(_otter_node):
		_otter_node.visible = false

	# Custom design ground mats batched per (design_id, rev) into MultiMeshInstance3D (100x DC/VRAM cut + synced Y!)
	if designs != null and _props_root != null:
		if _last_is_tour_island:
			_clear_design_ground_batches()
			return
		var gr: Dictionary = designs.get("ground") as Dictionary
		var grouped: Dictionary = {} # "did|rev" -> {did, rev, xfs: Array[Transform3D]}
		var sig_parts := PackedStringArray([str(tile_map.get_instance_id()), str(tile_map.terrain_revision), str(gr.size())])
		for gk in gr.keys():
			var did := String(gr[gk])
			var sl: Dictionary = designs.call("get_slot_by_id", did) as Dictionary
			if sl.is_empty():
				continue
			var rev := int(sl.get("rev", 1))
			var parts := String(gk).split(",")
			if parts.size() != 2:
				continue
			var dcx := int(parts[0]); var dcz := int(parts[1])
			var dkey := "%s|%d" % [did, rev]
			sig_parts.append("%s:%s" % [String(gk), dkey])
			if not grouped.has(dkey):
				grouped[dkey] = {"did": did, "rev": rev, "xfs": [] as Array[Transform3D]}
			var wp := tile_map.cell_center_world(dcx, dcz)
			(grouped[dkey]["xfs"] as Array[Transform3D]).append(Transform3D(Basis.IDENTITY, Vector3(wp.x, wp.y + 0.035, wp.z)))
		var new_sig := ";".join(sig_parts)
		if new_sig == _design_ground_sig and not _design_mm_nodes.is_empty() == not grouped.is_empty():
			return
		_design_ground_sig = new_sig
		if _design_plane_mesh == null:
			_design_plane_mesh = PlaneMesh.new()
			_design_plane_mesh.size = Vector2(2.0, 2.0)
		for dkey_k in grouped.keys():
			var grp: Dictionary = grouped[dkey_k] as Dictionary
			var xfs: Array[Transform3D] = grp["xfs"] as Array[Transform3D]
			var mat: StandardMaterial3D = _design_mat_cache.get(dkey_k, null) as StandardMaterial3D
			if mat == null:
				var img: Image = designs.call("build_texture_image", String(grp["did"])) as Image
				if img == null:
					continue
				mat = StandardMaterial3D.new()
				img.convert(Image.FORMAT_RGBA8)
				for x in [0, img.get_width() - 1]:
					for y in [0, img.get_height() - 1]:
						var pixel := img.get_pixel(x, y)
						pixel.a *= 0.65
						img.set_pixel(x, y, pixel)
				mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				mat.albedo_texture = ImageTexture.create_from_image(img)
				mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
				mat.roughness = 0.94
				if _design_mat_cache.size() >= 64:
					_design_mat_cache.erase(_design_mat_cache.keys()[0])
				_design_mat_cache[dkey_k] = mat
			var mmi: MultiMeshInstance3D = _design_mm_nodes.get(dkey_k, null) as MultiMeshInstance3D
			if mmi == null or not is_instance_valid(mmi):
				mmi = MultiMeshInstance3D.new()
				mmi.name = "GroundDesignMM_%s" % String(grp["did"])
				mmi.material_override = mat
				mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				var mm := MultiMesh.new()
				mm.transform_format = MultiMesh.TRANSFORM_3D
				mm.mesh = _design_plane_mesh
				mmi.multimesh = mm
				_props_root.add_child(mmi)
				_design_mm_nodes[dkey_k] = mmi
			var mm_cur := mmi.multimesh
			mm_cur.instance_count = xfs.size()
			for i in range(xfs.size()):
				mm_cur.set_instance_transform(i, xfs[i])
		for old_dk in _design_mm_nodes.keys():
			if not grouped.has(old_dk):
				var old_mmi := _design_mm_nodes[old_dk] as MultiMeshInstance3D
				if old_mmi != null and is_instance_valid(old_mmi):
					old_mmi.queue_free()
				_design_mm_nodes.erase(old_dk)


func _clear_design_ground_batches() -> void:
	for dk in _design_mm_nodes.keys():
		var mmi := _design_mm_nodes[dk] as MultiMeshInstance3D
		if mmi != null and is_instance_valid(mmi):
			mmi.queue_free()
	_design_mm_nodes.clear()
	for ok in _design_ground_nodes.keys():
		var oe := _design_ground_nodes[ok] as Dictionary
		if is_instance_valid(oe.get("node")):
			(oe["node"] as Node).queue_free()
	_design_ground_nodes.clear()
	_design_ground_sig = ""


func spawn_sky_meteor_streak(player_pos: Vector3) -> void:
	## Carbon §3.1: Upper 26% sky-band diagonal warm-gold pixel meteor streak + grazing OmniLight3D!
	if _desktop_pet_paused or _fx_root == null:
		return
	var rig := Node3D.new()
	var core := _make_box_mesh(Vector3(0.22, 0.22, 0.22), Color("#FFF8DC"), true)
	core.rotation_degrees = Vector3(0.0, 0.0, 45.0)
	rig.add_child(core)
	var t_cols := [Color("#FFF2B2"), Color("#F6D265"), Color("#E6B854"), Color("#B8C8D8"), Color("#88BCE0"), Color("#78B8E0")]
	for si in range(6):
		var seg := _make_box_mesh(Vector3(0.46, maxf(0.05, 0.16 - float(si) * 0.022), 0.10), t_cols[si], true)
		seg.position = Vector3(0.32 + float(si) * 0.42, 0.06 + float(si) * 0.09, -0.10 - float(si) * 0.12)
		seg.rotation_degrees = Vector3(0.0, 14.0, 14.0)
		rig.add_child(seg)
	var ml := OmniLight3D.new()
	ml.light_color = Color("#FFE694"); ml.light_energy = 0.38; ml.omni_range = 9.0; ml.omni_attenuation = 1.5
	ml.set_meta("meteor_light", true)
	rig.add_child(ml)
	var p0 := player_pos + Vector3(6.5, 6.6, -7.2)
	var p1 := player_pos + Vector3(-6.5, 5.0, -4.0)
	rig.position = p0
	_fx_root.add_child(rig)
	_meteor_streaks.append({"node": rig, "start": p0, "end": p1, "t": 0.0, "dur": 1.15})


func spawn_wish_stardust(player_pos: Vector3) -> void:
	## Carbon §3.2: 8 spiraling golden/amber pixel stardust grains rising from clasped hands!
	if _fx_root == null:
		return
	var ctr := player_pos + Vector3(0.0, 1.32, 0.24)
	for i in range(8):
		var col := Color("#FFF3B8") if i % 2 == 0 else Color("#F6C458")
		var st := _make_box_mesh(Vector3(0.11, 0.11, 0.11), col, true)
		st.rotation_degrees = Vector3(45.0, 45.0, 0.0)
		st.position = ctr
		_fx_root.add_child(st)
		_wish_stars.append({"node": st, "center": ctr, "angle": float(i) * TAU / 8.0, "t": 0.0, "dur": 0.58})


func is_concert_spectator(vid: String) -> bool:
	return _concert_spectator_ids.has(vid.strip_edges().to_lower())


func sync_m6_concert_stage(concert_active: bool, is_playing: bool, villagers: Variant = null, autonomy_ref: Variant = null) -> void:
	## Carbon M6 §1.3: Saturday Evening Plaza Acoustic Guitar Stage (`PlazaConcertStage`).
	## Shifts PlazaCampfire cleanly to (3.15, 0, 4.55) to avoid overlap; builds woven rug, oak stool,
	## open leather guitar case, brass music stand, 7-bulb warm Edison string lights, OmniLight3D (#FFB868),
	## 4 wide-arc audience chairs leaving central sightline to Xian 100% unobstructed, and warm night bokeh motes!
	_concert_active = concert_active
	_concert_playing = is_playing
	if _landmarks_root == null or tile_map == null:
		_concert_spectator_ids.clear()
		return
	var hall_n: Node3D = null
	for ch in _landmarks_root.get_children():
		if ch.name in ["ResidentServicesHall", "ResidentServicesTent"]:
			hall_n = ch as Node3D
			break
	if hall_n != null:
		var fire_n := hall_n.get_node_or_null("PlazaCampfire") as Node3D
		if fire_n != null:
			var is_partner_m := (villagers != null and bool(villagers.get("manager_only")))
			fire_n.position = Vector3(3.15, 0.0, 4.55) if concert_active else (Vector3(-4.25, 0.0, 3.65) if is_partner_m else Vector3(0.0, 0.0, 4.10))

	if not concert_active:
		for prev_cid in _concert_spectator_ids:
			var prev_act := get_npc_actor(prev_cid)
			if prev_act != null and prev_act.is_seated_or_seating() and prev_act.occupied_socket_uid.begins_with("concert_seat_"):
				prev_act.stand_up_to(prev_act.last_stand_pos, true)
		_concert_spectator_ids.clear()
		if _concert_stage_root != null and is_instance_valid(_concert_stage_root):
			_concert_stage_root.queue_free()
			_concert_stage_root = null
			_concert_stage_light = null
		_concert_bokeh.clear()
		_prune_managed_outdoor_lights()
		return

	if _concert_stage_root == null or not is_instance_valid(_concert_stage_root):
		var st := Node3D.new()
		st.name = "PlazaConcertStage"
		var po := tile_map.get_plaza_origin()
		var hall_w := tile_map.cell_center_world(po.x + 3, po.y + 2)
		st.position = Vector3(hall_w.x, hall_w.y, hall_w.z)
		var ev_parent := _events_root if (_events_root != null and is_instance_valid(_events_root)) else _landmarks_root
		ev_parent.add_child(st)
		_concert_stage_root = st

		# Central woven rug & sage trim
		var rug := _make_palette_box(Vector3(2.40, 0.035, 1.65), "fabric_cream")
		rug.position = Vector3(0.0, 0.018, 3.85); st.add_child(rug)
		var trim := _make_palette_box(Vector3(2.04, 0.042, 1.32), "wall_sage")
		trim.position = Vector3(0.0, 0.022, 3.85); st.add_child(trim)

		# Musician high oak stool
		var stool_top := _make_palette_box(Vector3(0.50, 0.07, 0.50), "wood_oak")
		stool_top.position = Vector3(0.0, 0.52, 3.72); st.add_child(stool_top)
		for lx in [-0.16, 0.16]:
			for lz in [-0.16, 0.16]:
				var leg := _make_palette_box(Vector3(0.055, 0.50, 0.055), "wood_dark")
				leg.position = Vector3(lx, 0.25, 3.72 + lz); st.add_child(leg)
		var footring := _make_palette_box(Vector3(0.36, 0.03, 0.36), "brass_gold")
		footring.position = Vector3(0.0, 0.18, 3.72); st.add_child(footring)

		# Open vintage leather guitar case (left) + Brass music stand (right)
		var gcase := _make_palette_box(Vector3(0.76, 0.12, 0.34), "wood_dark")
		gcase.position = Vector3(-0.92, 0.06, 3.65); gcase.rotation_degrees.y = 18.0; st.add_child(gcase)
		var glining := _make_palette_box(Vector3(0.68, 0.04, 0.26), "wall_sage")
		glining.position = Vector3(-0.92, 0.125, 3.65); glining.rotation_degrees.y = 18.0; st.add_child(glining)
		var mstand_pole := _make_palette_box(Vector3(0.045, 0.92, 0.045), "iron_dark")
		mstand_pole.position = Vector3(0.78, 0.46, 4.02); st.add_child(mstand_pole)
		var mstand_board := _make_palette_box(Vector3(0.42, 0.30, 0.035), "wood_oak")
		mstand_board.position = Vector3(0.78, 0.94, 4.02); mstand_board.rotation_degrees = Vector3(-28.0, -24.0, 0.0); st.add_child(mstand_board)
		var mstand_sheet := _make_palette_box(Vector3(0.34, 0.24, 0.042), "wall_cream")
		mstand_sheet.position = Vector3(0.78, 0.945, 4.03); mstand_sheet.rotation_degrees = Vector3(-28.0, -24.0, 0.0); st.add_child(mstand_sheet)

		# Edison String Light Arch Posts (set wide on outer plaza shoulders so Mai & Kui stay 100% unobstructed!)
		for px_p in [-3.30, 3.30]:
			var post := _make_palette_box(Vector3(0.14, 2.35, 0.14), "wood_cedar")
			post.position = Vector3(px_p, 1.175, 4.10); st.add_child(post)
			var plinth := _make_palette_box(Vector3(0.34, 0.22, 0.34), "stone_warm")
			plinth.position = Vector3(px_p, 0.11, 4.10); st.add_child(plinth)
		for bi in range(7):
			var u := float(bi) / 6.0
			var bx := lerpf(-3.05, 3.05, u)
			var sag := 4.0 * u * (1.0 - u) * 0.34
			var by := 2.28 - sag
			var cap := _make_palette_box(Vector3(0.08, 0.08, 0.08), "brass_gold")
			cap.position = Vector3(bx, by, 4.10); st.add_child(cap)
			var bulb := _make_box_mesh(Vector3(0.13, 0.16, 0.13), Color("#FFD27D"), true)
			bulb.position = Vector3(bx, by - 0.11, 4.10); st.add_child(bulb)
			if bi < 6:
				var nx := lerpf(-3.05, 3.05, float(bi + 1) / 6.0)
				var ny := 2.28 - 4.0 * (float(bi + 1) / 6.0) * (1.0 - float(bi + 1) / 6.0) * 0.34
				var wire := _make_palette_box(Vector3(1.04, 0.03, 0.03), "iron_dark")
				wire.position = Vector3((bx + nx) * 0.5, (by + ny) * 0.5 + 0.02, 4.10); st.add_child(wire)

		var sl := OmniLight3D.new()
		sl.position = Vector3(0.0, 2.15, 4.30)
		sl.light_color = Color("#FFB868")
		sl.light_energy = 0.72
		sl.omni_range = 6.4
		sl.omni_attenuation = 1.55
		st.add_child(sl)
		_concert_stage_light = sl
		_register_subtree_outdoor_lights(st, "")

		# 4 Wide-Arc Audience Chairs (leaves central x in [-1.6, +1.6] 100% open so Xian's face & guitar are NEVER occluded!)
		var seats := [
			{"p": Vector3(-3.05, 0.0, 5.15), "ry": 146.0},
			{"p": Vector3(-2.15, 0.0, 6.25), "ry": 160.0},
			{"p": Vector3(2.15, 0.0, 6.25), "ry": -160.0},
			{"p": Vector3(3.05, 0.0, 5.15), "ry": -146.0},
		]
		for si in range(seats.size()):
			var s_pos: Vector3 = seats[si]["p"] as Vector3
			var s_ry: float = float(seats[si]["ry"])
			var ch_node := Node3D.new()
			ch_node.position = s_pos; ch_node.rotation_degrees.y = s_ry
			var seat_b := _make_palette_box(Vector3(0.50, 0.06, 0.44), "fabric_cream")
			seat_b.position = Vector3(0.0, 0.38, 0.0); ch_node.add_child(seat_b)
			var back_b := _make_palette_box(Vector3(0.50, 0.38, 0.06), "wood_oak")
			back_b.position = Vector3(0.0, 0.58, -0.20); ch_node.add_child(back_b)
			for clx in [-0.20, 0.20]:
				for clz in [-0.17, 0.17]:
					var cleg := _make_palette_box(Vector3(0.05, 0.38, 0.05), "wood_cedar")
					cleg.position = Vector3(clx, 0.19, clz); ch_node.add_child(cleg)
			st.add_child(ch_node)
		# Batch static stage rug, stool, guitar case, stand, Edison arch & 4 chairs into ~2 indexed DCs before adding animated bokeh!
		_merge_static_landmark_meshes(st, "ConcertStageStatic")

		# 8 Warm Night Bokeh Motes
		_concert_bokeh.clear()
		for mi in range(8):
			var ang := float(mi) * TAU / 8.0
			var rad := 2.2 + float(mi % 2) * 0.9
			var bp := Vector3(cos(ang) * rad, 1.0 + float(mi % 3) * 0.55, 3.9 + sin(ang) * 0.9)
			var mcol := Color("#FFE29A", 0.36) if mi % 2 == 0 else Color("#F9B7A2", 0.28)
			var mote := _make_box_mesh(Vector3(0.14, 0.14, 0.02), mcol, true)
			mote.rotation_degrees.z = 45.0
			mote.position = bp
			st.add_child(mote)
			_concert_bokeh.append({"node": mote, "base": bp, "phase": float(mi) * 0.9})

	# Seat up to 3 autonomy-owned resident spectators cleanly ON the audience chair cushions (never clipping inside chairs at y=0!)
	_concert_spectator_ids.clear()
	if villagers != null and _concert_stage_root != null:
		var ros: Dictionary = villagers.get("roster") as Dictionary
		var seat_specs := [
			{"off": Vector3(-3.05, 0.0, 5.15), "ry": 146.0},
			{"off": Vector3(3.05, 0.0, 5.15), "ry": -146.0},
			{"off": Vector3(-2.15, 0.0, 6.25), "ry": 160.0},
		]
		var placed_s := 0
		for vid_k in ros.keys():
			if placed_s >= seat_specs.size():
				break
			var cid := String(vid_k).strip_edges().to_lower()
			if autonomy_ref != null and autonomy_ref.has_method("get_owner") and String(autonomy_ref.call("get_owner", cid)) != "autonomy":
				continue
			var act := get_npc_actor(cid)
			if act != null:
				var sp_d: Dictionary = seat_specs[placed_s]
				var base_p: Vector3 = _concert_stage_root.position + (sp_d["off"] as Vector3)
				var s_ry := float(sp_d["ry"])
				var fwd := Vector3(sin(deg_to_rad(s_ry)), 0.0, cos(deg_to_rad(s_ry)))
				var sock_id := "concert_seat_%d" % placed_s
				if not act.is_seated_or_seating() or act.occupied_socket_uid != sock_id:
					act.sit_at_socket({
						"socket_uid": sock_id,
						"anchor_pos": base_p + Vector3(0.0, 0.38, 0.0),
						"facing_deg": s_ry,
						"stand_front_pos": base_p + fwd * 0.72,
					}, true)
				_concert_spectator_ids.append(cid)
				placed_s += 1
	if is_playing and _concert_stage_root != null and _concert_notes.is_empty() and DisplayServer.get_name() != "headless":
		for ni in range(3):
			_spawn_concert_music_note(_concert_stage_root.global_position + Vector3(-0.75 + float(ni) * 0.75, 1.75 + float(ni) * 0.22, 3.65))


func _spawn_concert_music_note(origin_w: Vector3) -> void:
	if _fx_root == null:
		return
	var cols: Array[Color] = [Color("#F08A5D"), Color("#F8D466"), Color("#8FD6A0")]
	var col: Color = cols[_concert_notes.size() % cols.size()]
	var note := Node3D.new()
	var head := _make_box_mesh(Vector3(0.16, 0.12, 0.05), col, true)
	note.add_child(head)
	var stem := _make_box_mesh(Vector3(0.045, 0.26, 0.05), col, true)
	stem.position = Vector3(0.065, 0.13, 0.0); note.add_child(stem)
	var flag := _make_box_mesh(Vector3(0.12, 0.055, 0.05), col, true)
	flag.position = Vector3(0.115, 0.23, 0.0); note.add_child(flag)
	var bpos := origin_w + Vector3(randf_range(-0.35, 0.35), 0.0, 0.0)
	note.position = bpos
	_fx_root.add_child(note)
	_concert_notes.append({"node": note, "base": bpos, "t": 0.0, "dur": 2.20, "phase": randf_range(0.0, TAU)})


func update_terraform_cursor(vis: bool, cell: Vector2i, state_kind: String, _cmask: int = 0) -> void:
	## Carbon M7 §1.3B: 12-segment 3D dashed ground frame for Island Designer Terraforming (built once, color-swapped!).
	if _fx_root == null or tile_map == null:
		return
	if not vis or not tile_map.in_bounds(cell.x, cell.y):
		if _terraform_cursor != null and is_instance_valid(_terraform_cursor):
			_terraform_cursor.visible = false
		return
	var was_visible := (_terraform_cursor != null and is_instance_valid(_terraform_cursor) and _terraform_cursor.visible)
	if _terraform_cursor == null or not is_instance_valid(_terraform_cursor):
		_terraform_cursor = Node3D.new()
		_terraform_cursor.name = "TerraformCursor3D"
		_tf_mat_line = StandardMaterial3D.new()
		_tf_mat_line.roughness = 0.92
		_tf_mat_line.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_tf_mat_corner = StandardMaterial3D.new()
		_tf_mat_corner.roughness = 0.92
		_tf_mat_corner.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_tf_mat_fill = StandardMaterial3D.new()
		_tf_mat_fill.roughness = 0.92
		_tf_mat_fill.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_tf_mat_fill.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		var fill_q := _make_box_mesh(Vector3(1.84, 0.014, 1.84), Color("#8FD6A0", 0.13), true)
		fill_q.material_override = _tf_mat_fill
		fill_q.position = Vector3(0.0, 0.01, 0.0)
		_terraform_cursor.add_child(fill_q)
		var h_off := 0.94
		for cx_s in [-1.0, 1.0]:
			for cz_s in [-1.0, 1.0]:
				var w1 := _make_box_mesh(Vector3(0.28, 0.042, 0.078), Color("#CFF8DA"), true)
				w1.material_override = _tf_mat_corner
				w1.position = Vector3(cx_s * (h_off - 0.14), 0.025, cz_s * h_off)
				_terraform_cursor.add_child(w1)
				var w2 := _make_box_mesh(Vector3(0.078, 0.042, 0.28), Color("#CFF8DA"), true)
				w2.material_override = _tf_mat_corner
				w2.position = Vector3(cx_s * h_off, 0.025, cz_s * (h_off - 0.14))
				_terraform_cursor.add_child(w2)
		for side_s in [-1.0, 1.0]:
			for d_off in [-0.28, 0.28]:
				var dh := _make_box_mesh(Vector3(0.36, 0.038, 0.068), Color("#98E4AE"), true)
				dh.material_override = _tf_mat_line
				dh.position = Vector3(d_off, 0.025, side_s * h_off)
				_terraform_cursor.add_child(dh)
				var dv := _make_box_mesh(Vector3(0.068, 0.038, 0.36), Color("#98E4AE"), true)
				dv.material_override = _tf_mat_line
				dv.position = Vector3(side_s * h_off, 0.025, d_off)
				_terraform_cursor.add_child(dv)
		_fx_root.add_child(_terraform_cursor)
		_terraform_cursor_state = ""
	if state_kind != _terraform_cursor_state:
		_terraform_cursor_state = state_kind
		var line_c := Color("#98E4AE")
		var corner_c := Color("#CFF8DA")
		var fill_c := Color("#8FD6A0", 0.13)
		if state_kind == "carve":
			line_c = Color("#F49D72"); corner_c = Color("#FFE0C8"); fill_c = Color("#F08A5D", 0.14)
		elif state_kind == "blocked":
			line_c = Color("#D96552"); corner_c = Color("#F4A496"); fill_c = Color("#C2452F", 0.16)
		if _tf_mat_line != null: _tf_mat_line.albedo_color = line_c
		if _tf_mat_corner != null: _tf_mat_corner.albedo_color = corner_c
		if _tf_mat_fill != null: _tf_mat_fill.albedo_color = fill_c
	var tgt_w := tile_map.cell_center_world(cell.x, cell.y)
	var ty := (IsleTileMapScript.tier_y(tile_map.get_height(cell.x, cell.y)) - 0.19) if tile_map.is_water_cell(cell.x, cell.y) else (IsleTileMapScript.tier_y(tile_map.get_height(cell.x, cell.y)) + 0.036)
	_terraform_cursor_target = Vector3(tgt_w.x, ty, tgt_w.z)
	_terraform_cursor.scale = Vector3.ONE
	if _cmask in [1, 2, 4, 8]:
		_terraform_cursor.scale = Vector3(0.5, 1, 0.5)
		_terraform_cursor_target += Vector3(-0.5 if _cmask in [1, 8] else 0.5, 0, -0.5 if _cmask in [1, 2] else 0.5)
	if not was_visible:
		_terraform_cursor.position = _terraform_cursor_target
	_terraform_cursor.visible = true


func trigger_terraform_blocked_shake() -> void:
	_terraform_cursor_shake_t = 0.22


func spawn_terraform_puff(world_pos: Vector3, is_water: bool = false) -> void:
	if _fx_root == null or DisplayServer.get_name() == "headless":
		return
	var col := Color("#DCF4FC", 0.88) if is_water else Color("#FAF4E6", 0.88)
	for i in range(4):
		var ang := float(i) * TAU / 4.0 + 0.3
		var pf := _make_box_mesh(Vector3(0.24, 0.24, 0.24), col, true)
		pf.position = world_pos + Vector3(cos(ang) * 0.24, 0.28, sin(ang) * 0.24)
		_fx_root.add_child(pf)
		_craft_puffs.append({
			"node": pf,
			"vel": Vector3(cos(ang) * 0.55, 1.15 + float(i % 2) * 0.25, sin(ang) * 0.55),
			"t": 0.0,
			"dur": 0.38,
		})


static func pulse_gyroid_node(node: Node3D, beat_idx: int) -> void:
	## Carbon M7 §2.3C: Volume-preserving squash & stretch + alternating arm percussion beat!
	## Resolves nested BodyPivot (outdoor root -> model -> BodyPivot) and kills stacked tweens cleanly.
	if node == null or not is_instance_valid(node):
		return
	var body: Node3D = null
	var cached_b: Variant = node.get_meta("_gyroid_body_pivot", null)
	if cached_b is Node3D and is_instance_valid(cached_b):
		body = cached_b as Node3D
	else:
		body = node.get_node_or_null("BodyPivot") as Node3D
		if body == null:
			body = node.find_child("BodyPivot", true, false) as Node3D
		if body != null:
			node.set_meta("_gyroid_body_pivot", body)
	if body == null:
		return
	var prev_tw: Variant = body.get_meta("_gyroid_tw", null)
	if prev_tw is Tween and is_instance_valid(prev_tw):
		(prev_tw as Tween).kill()
	var la := body.get_node_or_null("LeftArmPivot") as Node3D
	var ra := body.get_node_or_null("RightArmPivot") as Node3D
	var tw := body.create_tween()
	body.set_meta("_gyroid_tw", tw)
	tw.set_parallel(true)
	tw.tween_property(body, "scale", Vector3(0.92, 1.14, 0.92), 0.075).set_trans(Tween.TRANS_QUINT).set_ease(Tween.EASE_OUT)
	tw.tween_property(body, "position:y", 0.115, 0.075).set_trans(Tween.TRANS_QUINT).set_ease(Tween.EASE_OUT)
	tw.tween_property(body, "rotation:z", 0.085 if (beat_idx % 2 == 0) else -0.085, 0.075)
	if la != null and ra != null:
		tw.tween_property(la, "rotation_degrees:x", -34.0 if (beat_idx % 2 == 0) else 20.0, 0.07)
		tw.tween_property(ra, "rotation_degrees:x", 20.0 if (beat_idx % 2 == 0) else -34.0, 0.07)
	tw.chain().set_parallel(true)
	tw.tween_property(body, "scale", Vector3.ONE, 0.11).set_trans(Tween.TRANS_QUINT).set_ease(Tween.EASE_OUT)
	tw.tween_property(body, "position:y", 0.04, 0.11).set_trans(Tween.TRANS_QUINT).set_ease(Tween.EASE_OUT)
	tw.tween_property(body, "rotation:z", 0.0, 0.11)
	if la != null and ra != null:
		tw.tween_property(la, "rotation_degrees:x", 0.0, 0.11)
		tw.tween_property(ra, "rotation_degrees:x", 0.0, 0.11)


func sync_harbor_clock_tower(dt_utc8: Dictionary, nye_active: bool, countdown_text: String = "", is_celebration: bool = false) -> void:
	## Drives real-time Harbor UTC+8 physical clock hands & mounted LED countdown board below clock face.
	_harbor_clock_last_dt = dt_utc8.duplicate(true)
	_harbor_clock_nye_active = nye_active
	_harbor_clock_nye_text = countdown_text
	_harbor_clock_nye_celeb = is_celebration
	var hr := int(dt_utc8.get("hour", 0))
	var mn := int(dt_utc8.get("minute", 0))
	var sc := int(dt_utc8.get("second", 0))
	var min_frac := (float(mn) + float(sc) / 60.0) / 60.0
	var hour_frac := fmod(float(hr % 12) + min_frac, 12.0) / 12.0
	if _harbor_clock_min_hand != null and is_instance_valid(_harbor_clock_min_hand):
		_harbor_clock_min_hand.rotation.z = -TAU * min_frac
	if _harbor_clock_hour_hand != null and is_instance_valid(_harbor_clock_hour_hand):
		_harbor_clock_hour_hand.rotation.z = -TAU * hour_frac
	if _harbor_clock_board_holder != null and is_instance_valid(_harbor_clock_board_holder):
		_harbor_clock_board_holder.visible = nye_active
	if _harbor_clock_led_light != null and is_instance_valid(_harbor_clock_led_light):
		_harbor_clock_led_light.visible = nye_active
		_harbor_clock_led_light.light_energy = 0.78 if (nye_active and is_celebration) else (0.64 if nye_active else 0.0)
	if nye_active and _harbor_clock_led_tex != null:
		var clean_txt := countdown_text if not countdown_text.is_empty() else "00:00:00"
		if clean_txt != _harbor_clock_led_last_txt or is_celebration != _harbor_clock_led_last_celeb:
			_harbor_clock_led_last_txt = clean_txt
			_harbor_clock_led_last_celeb = is_celebration
			if _harbor_clock_led_img == null:
				_harbor_clock_led_img = Image.create_empty(96, 32, false, Image.FORMAT_RGBA8)
			_paint_led_countdown_texture(_harbor_clock_led_tex, clean_txt, is_celebration, _harbor_clock_led_img)


func trigger_harbor_clock_midnight_chime(play_audio: bool = true) -> void:
	_harbor_clock_bell_chime_count += 1
	_harbor_clock_bell_swing_t = 5.4
	if _harbor_clock_bell_pivot != null and is_instance_valid(_harbor_clock_bell_pivot):
		_harbor_clock_bell_pivot.rotation.z = 0.36
	if play_audio and is_inside_tree():
		var bell_pos := _harbor_clock_tower_root.global_position if (_harbor_clock_tower_root != null and is_instance_valid(_harbor_clock_tower_root)) else Vector3(8.0, 8.2, 4.0)
		ToyboxSfxScript.play("harbor_midnight_bell", self, 0.01, 2.5, 1.0, bell_pos)


func get_harbor_clock_tower_state() -> Dictionary:
	var root_ok := _harbor_clock_tower_root != null and is_instance_valid(_harbor_clock_tower_root)
	var board_ok := _harbor_clock_board_holder != null and is_instance_valid(_harbor_clock_board_holder)
	var dial_pos := _harbor_clock_hour_hand.global_position if (_harbor_clock_hour_hand != null and is_instance_valid(_harbor_clock_hour_hand)) else (Vector3(8.0, 6.90, 5.34) if root_ok else Vector3.ZERO)
	var led_pos := _harbor_clock_board_holder.global_position if board_ok else Vector3.ZERO
	return {
		"spawned": root_ok,
		"hour_hand_rot_z": _harbor_clock_hour_hand.rotation.z if (_harbor_clock_hour_hand != null and is_instance_valid(_harbor_clock_hour_hand)) else 0.0,
		"min_hand_rot_z": _harbor_clock_min_hand.rotation.z if (_harbor_clock_min_hand != null and is_instance_valid(_harbor_clock_min_hand)) else 0.0,
		"board_visible": board_ok and _harbor_clock_board_holder.visible,
		"board_text": _harbor_clock_led_last_txt,
		"board_celebration": _harbor_clock_led_last_celeb,
		"dial_world_pos": dial_pos,
		"led_world_pos": led_pos,
		"bell_swing_remaining": _harbor_clock_bell_swing_t,
		"bell_chime_count": _harbor_clock_bell_chime_count,
		"standalone_plaza_board_exists": _m8_festival_root != null and is_instance_valid(_m8_festival_root),
		"live_firework_node_count": _m8_firework_nodes.size(),
	}


func _clear_m8_festival_stage_nodes() -> void:
	if _m8_festival_root != null and is_instance_valid(_m8_festival_root):
		if _m8_festival_root.get_parent() != null:
			_m8_festival_root.get_parent().remove_child(_m8_festival_root)
		_m8_festival_root.queue_free()
	_m8_festival_root = null
	_m8_festival_sig = ""
	_m8_led_tex = null
	_m8_led_last_txt = ""


func _clear_m8_firework_nodes() -> void:
	for fw_k in _m8_firework_nodes.keys():
		var fn: Node3D = _m8_firework_nodes[fw_k] as Node3D
		if fn != null and is_instance_valid(fn):
			if fn.get_parent() != null:
				fn.get_parent().remove_child(fn)
			fn.queue_free()
	_m8_firework_nodes.clear()


func _get_m8_fw_quad(quad_size: float) -> QuadMesh:
	var qsz := clampf(quad_size, 2.5, 9.0)
	if is_equal_approx(qsz, 7.0):
		if _m8_fw_quad == null:
			_m8_fw_quad = QuadMesh.new()
			_m8_fw_quad.size = Vector2(7.0, 7.0)
		return _m8_fw_quad
	var key := "%.2f" % qsz
	var cached: QuadMesh = _m8_fw_quads.get(key, null) as QuadMesh
	if cached == null:
		cached = QuadMesh.new()
		cached.size = Vector2(qsz, qsz)
		_m8_fw_quads[key] = cached
	return cached


func sync_m8_festival_props(ev_info: Dictionary, sev: Variant, designs: Variant = null, season_id: String = "") -> void:
	## Synchronizes M8 Plaza Festival Stage (Tourney Tent, Raffle Stall, Feast Kitchen, Pumpkin Arch,
	## Winter Sleigh, Glowing LED Countdown Board) and Cherry Blossom pink canopy accents!
	if _landmarks_root == null or tile_map == null:
		return
	if tile_map.is_harbor_bay():
		# On Harbor, NEVER spawn the standalone main-island plaza booth (countdown LED is mounted on Harbor Clock Tower!).
		_clear_m8_festival_stage_nodes()
		return
	var booth := String(ev_info.get("plaza_booth", "none"))
	var courses_done := (sev.get("harvest_courses_done") as Array).size() if (sev != null and sev.get("harvest_courses_done") is Array) else 0
	var cd_txt := String(ev_info.get("countdown_text", "00:00:12"))
	var is_celeb := (String(ev_info.get("phase", "")) == "celebration")
	var sig := "%s|%d" % [booth, courses_done]
	var missing_live_stage := (booth != "none" and (_m8_festival_root == null or not is_instance_valid(_m8_festival_root)))
	if sig != _m8_festival_sig or missing_live_stage:
		_m8_festival_sig = sig
		if _m8_festival_root != null and is_instance_valid(_m8_festival_root):
			_m8_festival_root.queue_free()
			_m8_festival_root = null
		_m8_led_tex = null
		_m8_led_last_txt = ""
		if booth != "none":
			var po := tile_map.get_plaza_origin()
			var pcw := tile_map.cell_center_world(po.x + 3, po.y + 2)
			_m8_festival_root = Node3D.new()
			_m8_festival_root.name = "M8FestivalStage_%s" % booth
			_m8_festival_root.position = Vector3(pcw.x, IsleTileMapScript.tier_y(1), pcw.z)
			var ev_parent := _events_root if (_events_root != null and is_instance_valid(_events_root)) else _landmarks_root
			ev_parent.add_child(_m8_festival_root)
			_build_m8_plaza_booth(_m8_festival_root, booth, courses_done)
			_register_subtree_outdoor_lights(_m8_festival_root, "")
	if booth == "countdown_board" and _m8_led_tex != null and cd_txt != _m8_led_last_txt:
		_m8_led_last_txt = cd_txt
		if _m8_led_img == null:
			_m8_led_img = Image.create_empty(96, 32, false, Image.FORMAT_RGBA8)
		_paint_led_countdown_texture(_m8_led_tex, cd_txt, is_celeb, _m8_led_img)

	# Sakura pink canopy & autumn gold tint reusing native catalog variants (strictly hemisphere-aware via IsleClock.get_season_id()!)
	var want_sakura := bool(ev_info.get("cherry_blossom_visual", ev_info.get("cherry_blossom_active", false)))
	var want_s := season_id.strip_edges().to_lower()
	if want_s.is_empty():
		var ev_m := int(ev_info.get("month", 0))
		want_s = "autumn" if ev_m in [9, 10, 11] else ("spring" if ev_m in [3, 4, 5] else ("summer" if ev_m in [6, 7, 8] else "winter"))
	set_season_state(want_s, want_sakura, true)


func set_season_state(season_id: String, sakura_tinted: bool = false, rebuild_if_mounted: bool = true) -> void:
	var want_s := season_id.strip_edges().to_lower()
	if want_s.is_empty():
		want_s = "summer"
	var want_sakura := sakura_tinted and (want_s != "autumn" and want_s != "winter")
	if want_s == _current_season_id and want_sakura == _m8_sakura_tinted:
		return
	_current_season_id = want_s
	_m8_sakura_tinted = want_sakura
	reset_predictive_tree_prewarm()
	if rebuild_if_mounted and (not _prop_nodes.is_empty() or _last_center_acre.x >= 0 or (_landmarks_root != null and _landmarks_root.get_node_or_null("BoundaryHorizonFraming") != null)):
		_refresh_seasonal_hardwood_trees()


func set_season_id(season_id: String) -> void:
	var want_s := season_id.strip_edges().to_lower()
	if want_s.is_empty():
		want_s = "summer"
	var keep_sakura := _m8_sakura_tinted and (want_s != "autumn" and want_s != "winter")
	set_season_state(want_s, keep_sakura, true)


func _refresh_seasonal_hardwood_trees() -> void:
	## Refreshes ALL outdoor trees, stumps, ambient flora, and boundary horizon forest on season/sakura changes
	## via sync_active_props so prop metadata signatures stay 100% consistent (zero double-rebuild!).
	if tile_map == null:
		return
	var had_horizon := (_landmarks_root != null and _landmarks_root.get_node_or_null("BoundaryHorizonFraming") != null)
	if _last_center_acre.x >= 0 or had_horizon or not _prop_nodes.is_empty():
		seasonal_tree_rebuild_count += 1
	var to_respawn: Array[String] = []
	for pid_k in _prop_nodes.keys():
		var pd: Dictionary = tile_map.placements.get(pid_k, {}) as Dictionary
		var pk := String(pd.get("kind", ""))
		if pk in ["hardwood_tree", "cedar_tree", "fruit_tree", "tree", "money_tree", "palm_tree", "stump"]:
			to_respawn.append(String(pid_k))
	for pid_s in to_respawn:
		var old_n: Node3D = _prop_nodes.get(pid_s, null) as Node3D
		if old_n != null and is_instance_valid(old_n):
			old_n.queue_free()
		_prop_nodes.erase(pid_s)
		_unregister_prop_hotlists(pid_s)
	_tree_spots_cache_sig = ""
	if _last_center_acre.x >= 0:
		sync_active_props(_last_center_acre, maxi(1, _last_center_radius), true)
	if had_horizon:
		_build_boundary_horizon_framing(_last_is_tour_island)
	if _mat_ground_ref != null:
		_sync_ground_tree_bases(_mat_ground_ref)


func _tree_mesh_cache_key(archetype: String, season_id: String, sakura_tinted: bool, variant_idx: int, cat: ValleyCatalog) -> String:
	var s_clean := season_id.strip_edges().to_lower()
	if s_clean.is_empty():
		s_clean = "summer"
	var v_i := absi(variant_idx) % 2
	var allow_sak := (s_clean != "autumn" and s_clean != "winter")
	var sak_flag := allow_sak and sakura_tinted and (archetype in ["lake_birch", "lake_maple", "lake_willow", "island_oak", "island_banyan", "island_linden"])
	var pal := IsleTree3D._resolve_foliage_ramps(archetype, s_clean, sak_flag)
	return "tree3d|%s|%s|%s|%s|%d|%d|%s" % [
		archetype,
		String(pal["top"]),
		String(pal["mid"]),
		String(pal["deep"]),
		1 if bool(pal["snow"]) else 0,
		v_i,
		"cat" if cat != null else "fb",
	]


func _root_embrace_cache_key(species: String, season_id: String, is_lake: bool, variant_idx: int, compact: bool, cat: ValleyCatalog) -> String:
	var s_clean := season_id.strip_edges().to_lower()
	if s_clean.is_empty():
		s_clean = "summer"
	var v_i := absi(variant_idx) % 3
	return "tree_embrace|%s|%s|%d|%d|%d|%s" % [
		species,
		s_clean,
		1 if is_lake else 0,
		v_i,
		1 if compact else 0,
		"cat" if cat != null else "fb",
	]


func is_tree_mesh_cached(archetype: String, variant_idx: int = 0) -> bool:
	var cat := IsleCritter3DSculpt.resolve_catalog(catalog)
	var key := _tree_mesh_cache_key(archetype, _current_season_id, _m8_sakura_tinted, variant_idx, cat)
	return IsleTree3D._mesh_cache.has(key)


func is_root_mesh_cached(species: String, variant_idx: int = 0, compact: bool = false) -> bool:
	var cat := IsleCritter3DSculpt.resolve_catalog(catalog)
	var is_lk := tile_map != null and tile_map.is_lake()
	var key := _root_embrace_cache_key(species, _current_season_id, is_lk, variant_idx, compact, cat)
	return IslePlant3D._mesh_cache.has(key)


func _compute_prewarm_index_sig() -> String:
	if tile_map == null:
		return ""
	return "%d|%d|%d|%d|%d|%s|%d|%d" % [
		tile_map.get_instance_id(),
		tile_map.reset_epoch,
		tile_map._ground_rev,
		tile_map._height_rev,
		tile_map.placement_revision,
		_current_season_id,
		1 if _m8_sakura_tinted else 0,
		1 if IsleCritter3DSculpt.resolve_catalog(catalog) != null else 0,
	]


func _ensure_tree_prewarm_index(sig: String) -> void:
	if tile_map == null or sig == _tree_prewarm_index_sig:
		return
	_tree_prewarm_index_sig = sig
	_tree_prewarm_specs_by_acre.clear()
	var is_lk_m := tile_map.is_lake()
	var cat := IsleCritter3DSculpt.resolve_catalog(catalog)
	var seen_by_acre: Dictionary = {}
	for pv in tile_map.placements.values():
		if not (pv is Dictionary):
			continue
		var p: Dictionary = pv as Dictionary
		var pk := String(p.get("kind", ""))
		if not (pk in ["tree", "fruit_tree", "hardwood_tree", "cedar_tree", "palm_tree", "money_tree", "stump"]):
			continue
		var cx := int(p.get("cx", 0))
		var cz := int(p.get("cz", 0))
		var acre_k := IsleTileMapScript.cell_to_acre(cx, cz)
		if not _tree_prewarm_specs_by_acre.has(acre_k):
			_tree_prewarm_specs_by_acre[acre_k] = [] as Array[Dictionary]
			seen_by_acre[acre_k] = {}
		var specs: Array[Dictionary] = _tree_prewarm_specs_by_acre[acre_k] as Array[Dictionary]
		var seen: Dictionary = seen_by_acre[acre_k] as Dictionary
		if pk == "stump":
			var var_rs := absi(cx * 31 + cz * 17) % 3
			var skey := _root_embrace_cache_key("stump", _current_season_id, is_lk_m, var_rs, true, cat)
			if not seen.has(skey):
				seen[skey] = true
				specs.append({
					"kind": "root",
					"species": "stump",
					"arch": "",
					"var_i": var_rs,
					"compact": true,
					"key": skey,
					"prio": 3,
				})
			continue
		var seed_h := absi(cx * 73856093 ^ cz * 19349663)
		var near_w := false if pk == "money_tree" else _is_cell_near_water(cx, cz)
		var sub := "" if pk == "money_tree" else String(p.get("subtype", ""))
		var arch := IsleTree3D.resolve_archetype(pk, sub, is_lk_m, near_w, seed_h)
		var var_t := (seed_h >> 2) % 2
		var tkey := _tree_mesh_cache_key(arch, _current_season_id, _m8_sakura_tinted, var_t, cat)
		if not seen.has(tkey):
			seen[tkey] = true
			specs.append({
				"kind": "tree",
				"arch": arch,
				"species": IsleTree3D.get_embrace_species(arch),
				"var_i": var_t,
				"compact": false,
				"key": tkey,
				"prio": 0 if arch == "island_palm" else 2,
			})
		var esp := IsleTree3D.get_embrace_species(arch)
		var var_r := (seed_h >> 7) % 3
		var rkey := _root_embrace_cache_key(esp, _current_season_id, is_lk_m, var_r, false, cat)
		if not seen.has(rkey):
			seen[rkey] = true
			specs.append({
				"kind": "root",
				"arch": arch,
				"species": esp,
				"var_i": var_r,
				"compact": false,
				"key": rkey,
				"prio": 1 if esp == "palm" else 3,
			})


func reset_predictive_tree_prewarm(reset_telemetry: bool = false) -> void:
	_palm_ctx = null
	_prewarm_has_last_pos = false
	_prewarm_last_cur_pos = Vector3.ZERO
	_prewarm_last_dir_xz = Vector2.ZERO
	_prewarm_last_look_acre = Vector2i(-99, -99)
	_prewarm_cooldown_frames = 0
	_prewarm_complete_valid = false
	_prewarm_complete_cur_acre = Vector2i(-99, -99)
	_prewarm_complete_look_acre = Vector2i(-99, -99)
	_prewarm_complete_radius = -1
	_prewarm_complete_sig = ""
	_prewarm_complete_tree_cache_n = 0
	_prewarm_complete_root_cache_n = 0
	_prewarm_map_id = tile_map.get_instance_id() if tile_map != null else 0
	_prewarm_map_epoch = tile_map.reset_epoch if tile_map != null else -1
	_prewarm_season_sig = "%s|%d" % [_current_season_id, 1 if _m8_sakura_tinted else 0]
	if reset_telemetry:
		prewarm_total_builds = 0
		prewarm_tree_builds = 0
		prewarm_root_builds = 0
		prewarm_palm_builds = 0
		prewarm_total_build_ms = 0.0
		prewarm_last_build_ms = 0.0
		prewarm_max_build_ms = 0.0
		prewarm_last_key = ""
		prewarm_last_kind = ""
		prewarm_last_acre = Vector2i(-1, -1)
		prewarm_teleport_resets = 0
		prewarm_budget_guard_skips = 0


func sync_predictive_prewarm_camera_pos(cur_world_pos: Vector3) -> void:
	## Keeps last camera position fresh while terrain pregen claims the frame so smooth pans
	## spanning > 24m during a terrain burst do not falsely trigger teleport_reset.
	_prewarm_last_cur_pos = cur_world_pos
	_prewarm_has_last_pos = true


func step_predictive_tree_mesh_prewarm(
	cur_world_pos: Vector3,
	desired_world_pos: Vector3,
	window_radius: int,
	lookahead_m: float = IsleTerrainChunksScript.PREGEN_DEFAULT_LOOKAHEAD_M,
	max_builds_per_frame: int = 1,
	max_frame_budget_ms: float = PREWARM_DEFAULT_BUDGET_MS
) -> Dictionary:
	## On-demand time-sliced prewarming of missing tree & root meshes strictly reusing
	## IsleTree3D._mesh_cache and IslePlant3D._mesh_cache (<= 1 mesh/frame, O(1) stationary/complete).
	if tile_map == null:
		return _PREWARM_NOOP_NO_MAP
	var cur_map_id := tile_map.get_instance_id()
	var cur_map_epoch := tile_map.reset_epoch
	var cur_s_sig := "%s|%d" % [_current_season_id, 1 if _m8_sakura_tinted else 0]
	if _prewarm_map_id != cur_map_id or _prewarm_map_epoch != cur_map_epoch or _prewarm_season_sig != cur_s_sig:
		reset_predictive_tree_prewarm(false)

	# 1. Teleport / snap jump guard (> 24m jump hands off cleanly to sync fallback in _spawn_prop_node)
	if _prewarm_has_last_pos:
		var jdx := cur_world_pos.x - _prewarm_last_cur_pos.x
		var jdz := cur_world_pos.z - _prewarm_last_cur_pos.z
		if jdx * jdx + jdz * jdz > PREWARM_TELEPORT_JUMP_M * PREWARM_TELEPORT_JUMP_M:
			_prewarm_complete_valid = false
			_prewarm_cooldown_frames = 0
			_prewarm_last_dir_xz = Vector2.ZERO
			_prewarm_last_look_acre = Vector2i(-99, -99)
			_prewarm_last_cur_pos = cur_world_pos
			prewarm_teleport_resets += 1
			return _PREWARM_NOOP_TELEPORT
	_prewarm_last_cur_pos = cur_world_pos
	_prewarm_has_last_pos = true

	# 2. Stationary O(1) zero-allocation fast path
	var dx := desired_world_pos.x - cur_world_pos.x
	var dz := desired_world_pos.z - cur_world_pos.z
	var dist_sq := dx * dx + dz * dz
	if dist_sq < PREWARM_IDLE_DEADZONE_M * PREWARM_IDLE_DEADZONE_M:
		return _PREWARM_NOOP_IDLE

	# 3. Strict per-frame budget (<= 1 build/frame & <= max_frame_budget_ms guard)
	var budget := clampi(max_builds_per_frame, 0, PREWARM_MAX_BUILDS_HARD_CAP)
	if budget <= 0 or max_frame_budget_ms <= 0.0:
		return _PREWARM_NOOP_BUDGET
	if _prewarm_cooldown_frames > 0:
		_prewarm_cooldown_frames -= 1
		prewarm_budget_guard_skips += 1
		return _PREWARM_NOOP_GUARD

	# 4. Live heading & lookahead matching IsleTerrainChunks (stateless: zero stale queue on sharp reversals!)
	var inv_len := 1.0 / sqrt(dist_sq)
	var dir_x := dx * inv_len
	var dir_z := dz * inv_len
	_prewarm_last_dir_xz = Vector2(dir_x, dir_z)
	var eff_look := maxf(0.0, lookahead_m)
	var look_x := cur_world_pos.x + dir_x * eff_look
	var look_z := cur_world_pos.z + dir_z * eff_look
	var eff_rad := maxi(1, window_radius)

	var cur_cell := IsleTileMapScript.world_to_cell(cur_world_pos.x, cur_world_pos.z)
	var cur_acre := IsleTileMapScript.cell_to_acre(cur_cell.x, cur_cell.y)
	var look_cell := IsleTileMapScript.world_to_cell(look_x, look_z)
	var look_acre := IsleTileMapScript.cell_to_acre(look_cell.x, look_cell.y)
	_prewarm_last_look_acre = look_acre

	# 5. O(1) window-complete fast path (invalidates automatically if cache shrinks or map/season changes!)
	var idx_sig := _compute_prewarm_index_sig()
	if (
		_prewarm_complete_valid
		and _prewarm_complete_cur_acre == cur_acre
		and _prewarm_complete_look_acre == look_acre
		and _prewarm_complete_radius == eff_rad
		and _prewarm_complete_sig == idx_sig
		and IsleTree3D._mesh_cache.size() >= _prewarm_complete_tree_cache_n
		and IslePlant3D._mesh_cache.size() >= _prewarm_complete_root_cache_n
	):
		return _PREWARM_NOOP_COMPLETE

	_ensure_tree_prewarm_index(idx_sig)

	# 6. Pick at most 1 missing mesh key in lookahead + current window:
	#    Tier 0 (lookahead window) > Tier 1 (current window only),
	#    Category 0 (island_palm tree) > 1 (other tree) > 2 (palm root) > 3 (other root),
	#    tie-broken by squared distance to lookahead point.
	var min_ax := maxi(0, mini(cur_acre.x, look_acre.x) - eff_rad)
	var max_ax := mini(IsleTileMapScript.ACRES_X - 1, maxi(cur_acre.x, look_acre.x) + eff_rad)
	var min_az := maxi(0, mini(cur_acre.y, look_acre.y) - eff_rad)
	var max_az := mini(IsleTileMapScript.ACRES_Z - 1, maxi(cur_acre.y, look_acre.y) + eff_rad)
	var acre_m := float(IsleTileMapScript.ACRE_SIZE) * IsleTileMapScript.TILE_SIZE_M

	var best_spec: Dictionary = {}
	var best_acre := Vector2i(-1, -1)
	var best_tier := 2
	var best_prio := 99
	var best_dist_sq := INF

	for az in range(min_az, max_az + 1):
		var in_look_z := absi(az - look_acre.y) <= eff_rad
		var in_cur_z := absi(az - cur_acre.y) <= eff_rad
		if not in_look_z and not in_cur_z:
			continue
		var acre_cz := IsleTileMapScript.ORIGIN_Z + (float(az) + 0.5) * acre_m
		var dcz := acre_cz - look_z
		var dcz_sq := dcz * dcz
		for ax in range(min_ax, max_ax + 1):
			var in_look := in_look_z and (absi(ax - look_acre.x) <= eff_rad)
			var in_cur := in_cur_z and (absi(ax - cur_acre.x) <= eff_rad)
			if not in_look and not in_cur:
				continue
			var tier := 0 if in_look else 1
			if tier > best_tier:
				continue
			var key_acre := Vector2i(ax, az)
			var bucket_v: Variant = _tree_prewarm_specs_by_acre.get(key_acre, null)
			if bucket_v == null:
				continue
			var acre_cx := IsleTileMapScript.ORIGIN_X + (float(ax) + 0.5) * acre_m
			var dcx := acre_cx - look_x
			var cand_d_sq := dcx * dcx + dcz_sq
			var bucket := bucket_v as Array[Dictionary]
			for spec in bucket:
				var prio := int(spec["prio"])
				if tier == best_tier and (prio > best_prio or (prio == best_prio and cand_d_sq >= best_dist_sq)):
					continue
				var mk := String(spec["key"])
				var kind_s := String(spec["kind"])
				if kind_s == "tree":
					if IsleTree3D._mesh_cache.has(mk):
						continue
				else:
					if IslePlant3D._mesh_cache.has(mk):
						continue
				best_tier = tier
				best_prio = prio
				best_dist_sq = cand_d_sq
				best_spec = spec
				best_acre = key_acre

	if best_spec.is_empty():
		_prewarm_complete_valid = true
		_prewarm_complete_cur_acre = cur_acre
		_prewarm_complete_look_acre = look_acre
		_prewarm_complete_radius = eff_rad
		_prewarm_complete_sig = idx_sig
		_prewarm_complete_tree_cache_n = IsleTree3D._mesh_cache.size()
		_prewarm_complete_root_cache_n = IslePlant3D._mesh_cache.size()
		return _PREWARM_NOOP_COMPLETE

	var t0 := Time.get_ticks_usec()
	var b_kind := String(best_spec["kind"])
	var b_arch := String(best_spec["arch"])
	var b_species := String(best_spec["species"])
	var b_var := int(best_spec["var_i"])
	var b_key := String(best_spec["key"])
	if b_kind == "tree":
		if b_arch == "island_palm":
			if not _step_palm_mesh(b_var, t0 + int(max_frame_budget_ms * 1000)):
				var slice_ms := float(Time.get_ticks_usec() - t0) / 1000.0
				prewarm_total_build_ms += slice_ms
				prewarm_max_build_ms = maxf(prewarm_max_build_ms, slice_ms)
				return {"built": 0, "skipped_reason": "slicing", "kind": b_kind, "key": b_key, "acre": best_acre, "ms": slice_ms}
		else:
			IsleTree3D.get_tree_mesh(b_arch, _current_season_id, _m8_sakura_tinted, b_var, catalog)
		prewarm_tree_builds += 1
	else:
		IslePlant3D.get_tree_grounding_embrace_mesh(b_species, _current_season_id, tile_map.is_lake(), b_var, catalog, bool(best_spec["compact"]))
		prewarm_root_builds += 1
	var ms := float(Time.get_ticks_usec() - t0) / 1000.0
	prewarm_total_builds += 1
	if b_arch == "island_palm" or b_species == "palm":
		prewarm_palm_builds += 1
	prewarm_total_build_ms += ms
	prewarm_last_build_ms = ms
	prewarm_max_build_ms = maxf(prewarm_max_build_ms, ms)
	prewarm_last_key = b_key
	prewarm_last_kind = b_kind
	prewarm_last_acre = best_acre
	if ms > max_frame_budget_ms:
		_prewarm_cooldown_frames = 1
	return {
		"built": 1,
		"skipped_reason": "",
		"kind": b_kind,
		"key": b_key,
		"archetype": b_arch,
		"species": b_species,
		"acre": best_acre,
		"look_acre": look_acre,
		"ms": ms,
		"tier": best_tier,
	}


func _build_m8_plaza_booth(root: Node3D, booth: String, courses_done: int) -> void:
	match booth:
		"fishing_tent", "bug_tent":
			# Placed cleanly on right-front Plaza so resident NPCs at (-6,+2) & (-2,+2) remain 100% unobstructed at -18/0/+18 deg!
			var bpos := Vector3(2.25, 0.0, 3.35)
			if catalog != null and catalog.has_block("ugc_market_stall"):
				var stall_v := "navy_harbor" if booth == "fishing_tent" else "teal_pottery"
				_add_catalog_piece(root, "ugc_market_stall", bpos, 0.0, Vector3.ONE * 0.96, stall_v)
				var cooler_u := _make_box_mesh(Vector3(0.84, 0.56, 0.52), Color("#5892BC") if booth == "fishing_tent" else Color("#C79C64"))
				cooler_u.position = bpos + Vector3(1.52, 0.28, 0.25); root.add_child(cooler_u)
				for ti_u in range(3):
					var tc_u: Color = [Color("#B87A4E"), Color("#D4D8DF"), Color("#F2C44E")][ti_u] as Color
					var cup_u := _make_box_mesh(Vector3(0.18, 0.26, 0.18), tc_u, true)
					cup_u.position = bpos + Vector3(-0.62 + float(ti_u) * 0.30, 1.06, 0.16); root.add_child(cup_u)
			else:
				var stripe_c := Color("#6CA6CD") if booth == "fishing_tent" else Color("#E2AE54")
				var base := _make_box_mesh(Vector3(2.8, 0.14, 2.0), Color("#A69A86"))
				base.position = bpos + Vector3(0.0, 0.07, 0.0); root.add_child(base)
				for px in [-1.2, 1.2]:
					for pz in [-0.8, 0.8]:
						var post := _make_box_mesh(Vector3(0.14, 2.1, 0.14), Color("#9B724E"))
						post.position = bpos + Vector3(px, 1.05, pz); root.add_child(post)
				var roof := _make_box_mesh(Vector3(3.0, 0.24, 2.2), stripe_c)
				roof.position = bpos + Vector3(0.0, 2.15, 0.0); root.add_child(roof)
				var roof_t := _make_box_mesh(Vector3(2.6, 0.16, 1.8), Color("#FAF4E6"))
				roof_t.position = bpos + Vector3(0.0, 2.32, 0.0); root.add_child(roof_t)
				var cooler := _make_box_mesh(Vector3(0.95, 0.62, 0.58), Color("#5892BC") if booth == "fishing_tent" else Color("#C79C64"))
				cooler.position = bpos + Vector3(0.75, 0.42, 0.35); root.add_child(cooler)
				var shelf := _make_box_mesh(Vector3(0.90, 0.72, 0.42), Color("#8B6444"))
				shelf.position = bpos + Vector3(-0.68, 0.48, 0.12); root.add_child(shelf)
				for ti in range(3):
					var tc: Color = [Color("#B87A4E"), Color("#D4D8DF"), Color("#F2C44E")][ti] as Color
					var cup := _make_box_mesh(Vector3(0.18, 0.26, 0.18), tc, true)
					cup.position = bpos + Vector3(-0.96 + float(ti) * 0.28, 0.96, 0.12); root.add_child(cup)
		"raffle_stall":
			var rpos := Vector3(2.25, 0.0, 3.35)
			if catalog != null and catalog.has_block("ugc_market_stall"):
				_add_catalog_piece(root, "ugc_market_stall", rpos, 0.0, Vector3.ONE * 0.98, "default")
			else:
				var plinth := _make_box_mesh(Vector3(2.8, 0.14, 1.8), Color("#9C8F7C"))
				plinth.position = rpos + Vector3(0.0, 0.07, 0.0); root.add_child(plinth)
				var counter := _make_box_mesh(Vector3(2.5, 0.88, 0.90), Color("#B87A4E"))
				counter.position = rpos + Vector3(0.0, 0.56, 0.18); root.add_child(counter)
				for px in [-1.15, 1.15]:
					var post := _make_box_mesh(Vector3(0.14, 2.2, 0.14), Color("#7D563B"))
					post.position = rpos + Vector3(px, 1.10, -0.35); root.add_child(post)
				var awn := _make_box_mesh(Vector3(2.9, 0.22, 1.9), Color("#E5816E"))
				awn.position = rpos + Vector3(0.0, 2.22, 0.0); root.add_child(awn)
			for li in range(4):
				var lx := -1.0 + float(li) * 0.66
				var lan := _make_box_mesh(Vector3(0.24, 0.30, 0.24), Color("#F8D466") if li % 2 == 0 else Color("#F08A5D"), true)
				lan.position = rpos + Vector3(lx, 1.92, 0.72); root.add_child(lan)
			var drum := _make_box_mesh(Vector3(0.42, 0.42, 0.34), Color("#DFB553"))
			drum.position = rpos + Vector3(-0.48, 1.24, 0.22); drum.rotation_degrees.z = 22.0; root.add_child(drum)
			var ol := OmniLight3D.new()
			ol.position = rpos + Vector3(0.0, 1.75, 0.85)
			ol.light_color = Color("#FFB45A"); ol.light_energy = 0.62; ol.omni_range = 6.2; root.add_child(ol)
		"feast_kitchen":
			# Placed cleanly across upper-right/center-front Plaza so stove, steaming cauldron & 4 dishes stay fully visible!
			var fpos := Vector3(1.65, 0.0, 3.45)
			var plinth := _make_box_mesh(Vector3(4.2, 0.16, 2.2), Color("#A69A86"))
			plinth.position = fpos + Vector3(0.0, 0.08, 0.0); root.add_child(plinth)
			var stove := _make_box_mesh(Vector3(1.15, 0.92, 0.92), Color("#B86E4E"))
			stove.position = fpos + Vector3(-1.35, 0.60, 0.0); root.add_child(stove)
			var pot := _make_box_mesh(Vector3(0.64, 0.42, 0.64), Color("#D88E54"))
			pot.position = fpos + Vector3(-1.35, 1.24, 0.0); root.add_child(pot)
			IsleItemModelForgeScript._attach_coffee_steam_quads(root, fpos + Vector3(-1.35, 1.72, 0.0), 1.8)
			var tbl := _make_box_mesh(Vector3(2.4, 0.78, 1.18), Color("#B87846"))
			tbl.position = fpos + Vector3(0.65, 0.54, 0.0); root.add_child(tbl)
			var cloth := _make_box_mesh(Vector3(2.46, 0.08, 1.24), Color("#FAF4E6"))
			cloth.position = fpos + Vector3(0.65, 0.95, 0.0); root.add_child(cloth)
			var dish_cols := [Color("#F0C878"), Color("#E88A3E"), Color("#8FD6A0"), Color("#E57862")]
			for di in range(mini(4, maxi(1, courses_done))):
				var pl := _make_box_mesh(Vector3(0.42, 0.16, 0.36), dish_cols[di], true)
				pl.position = fpos + Vector3(-0.18 + float(di) * 0.54, 1.07, 0.0); root.add_child(pl)
			var ol := OmniLight3D.new()
			ol.position = fpos + Vector3(0.0, 2.1, 0.4)
			ol.light_color = Color("#FFBE68"); ol.light_energy = 0.58; ol.omni_range = 6.0; root.add_child(ol)
		"pumpkin_arch":
			var ppos := Vector3(2.0, 0.0, 3.45)
			for sx in [-1.55, 1.55]:
				var pil := _make_box_mesh(Vector3(0.56, 2.1, 0.56), Color("#DF7A32"))
				pil.position = ppos + Vector3(sx, 1.05, 0.0); root.add_child(pil)
				var glow_p := _make_box_mesh(Vector3(0.32, 0.34, 0.58), Color("#FFD066"), true)
				glow_p.position = ppos + Vector3(sx, 1.25, 0.02); root.add_child(glow_p)
			var lintel := _make_box_mesh(Vector3(3.75, 0.48, 0.62), Color("#E88A3E"))
			lintel.position = ppos + Vector3(0.0, 2.25, 0.0); root.add_child(lintel)
			var crown := _make_box_mesh(Vector3(0.92, 0.68, 0.72), Color("#F29C42"))
			crown.position = ppos + Vector3(0.0, 2.74, 0.0); root.add_child(crown)
			var face := _make_box_mesh(Vector3(0.56, 0.28, 0.74), Color("#FFE27A"), true)
			face.position = ppos + Vector3(0.0, 2.72, 0.02); root.add_child(face)
			var ol := OmniLight3D.new()
			ol.position = ppos + Vector3(0.0, 2.2, 0.8)
			ol.light_color = Color("#FF9E44"); ol.light_energy = 0.75; ol.omni_range = 7.0; root.add_child(ol)
		"winter_sleigh":
			var wpos := Vector3(-2.1, 0.0, 3.7)
			var body := _make_box_mesh(Vector3(2.2, 0.68, 1.24), Color("#C94E4C"))
			body.position = wpos + Vector3(0.0, 0.52, 0.0); root.add_child(body)
			for rz in [-0.56, 0.56]:
				var run := _make_box_mesh(Vector3(2.55, 0.14, 0.14), Color("#DFB553"))
				run.position = wpos + Vector3(0.0, 0.12, rz); root.add_child(run)
			var g_cols := [Color("#F8D466"), Color("#8FD6A0"), Color("#9CCEE8"), Color("#F08A5D")]
			for gi in range(4):
				var gb := _make_box_mesh(Vector3(0.46, 0.44, 0.46), g_cols[gi])
				gb.position = wpos + Vector3(-0.62 + float(gi) * 0.42, 1.06, -0.10 if gi % 2 == 0 else 0.14); root.add_child(gb)
			var tree_p := Vector3(1.9, 0.0, 3.6)
			for ti in range(3):
				var tw := 1.45 - float(ti) * 0.34
				var tr := _make_box_mesh(Vector3(tw, 0.72, tw), Color("#4A7D56"))
				tr.position = tree_p + Vector3(0.0, 0.56 + float(ti) * 0.62, 0.0); root.add_child(tr)
			var star := _make_box_mesh(Vector3(0.32, 0.32, 0.18), Color("#F8D466"), true)
			star.position = tree_p + Vector3(0.0, 2.38, 0.0); root.add_child(star)
			var ol := OmniLight3D.new()
			ol.position = tree_p + Vector3(0.0, 1.8, 0.6)
			ol.light_color = Color("#FFE08A"); ol.light_energy = 0.65; ol.omni_range = 6.8; root.add_child(ol)
		"countdown_board":
			var cpos := Vector3(1.85, 0.0, 3.05)
			var plinth := _make_box_mesh(Vector3(3.3, 0.34, 0.96), Color("#8B847C"))
			plinth.position = cpos + Vector3(0.0, 0.17, 0.0); root.add_child(plinth)
			for px_s in [-1.25, 1.25]:
				var leg := _make_box_mesh(Vector3(0.24, 1.35, 0.24), Color("#634A3C"))
				leg.position = cpos + Vector3(px_s, 0.85, -0.05); root.add_child(leg)
			var board_piv := Node3D.new()
			board_piv.position = cpos + Vector3(0.0, 1.85, 0.0)
			board_piv.rotation_degrees.x = -26.0
			root.add_child(board_piv)
			var frame := _make_box_mesh(Vector3(3.26, 1.56, 0.26), Color("#4E3C32"))
			board_piv.add_child(frame)
			var top_trim := _make_box_mesh(Vector3(3.38, 0.18, 0.32), Color("#F8D466"), true)
			top_trim.position = Vector3(0.0, 0.86, 0.0); board_piv.add_child(top_trim)
			if _m8_led_img == null:
				_m8_led_img = Image.create_empty(96, 32, false, Image.FORMAT_RGBA8)
			_m8_led_tex = ImageTexture.create_from_image(_m8_led_img)
			var screen := MeshInstance3D.new()
			var qm := QuadMesh.new()
			qm.size = Vector2(2.96, 1.24)
			screen.mesh = qm
			screen.position = Vector3(0.0, 0.0, 0.155)
			var smat := StandardMaterial3D.new()
			smat.albedo_texture = _m8_led_tex
			smat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
			smat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			screen.material_override = smat
			board_piv.add_child(screen)
			var ol := OmniLight3D.new()
			ol.position = cpos + Vector3(0.0, 2.0, 1.05)
			ol.light_color = Color("#FFE288"); ol.light_energy = 0.78; ol.omni_range = 7.4; root.add_child(ol)
		"spring_pavilion":
			# Grand Lunar New Year Plaza Stage: vermilion & gold ceremonial archway, hanging glowing palace lanterns,
			# twin lucky kumquat trees & festive red-lacquer reunion table (100% unobstructed from -18/0/+18 deg!).
			var spos := Vector3(1.85, 0.0, 3.15)
			var plinth := _make_box_mesh(Vector3(4.1, 0.16, 2.0), Color("#D6CBB8"))
			plinth.position = spos + Vector3(0.0, 0.08, 0.0); root.add_child(plinth)
			# Twin vermilion columns + carved stone bases
			for sx in [-1.55, 1.55]:
				var sbase := _make_box_mesh(Vector3(0.56, 0.34, 0.56), Color("#D8CFC0"))
				sbase.position = spos + Vector3(sx, 0.25, -0.35); root.add_child(sbase)
				var col_p := _make_box_mesh(Vector3(0.32, 2.35, 0.32), Color("#CC3A34"))
				col_p.position = spos + Vector3(sx, 1.48, -0.35); root.add_child(col_p)
				var gold_ring := _make_box_mesh(Vector3(0.38, 0.12, 0.38), Color("#F2C44E"))
				gold_ring.position = spos + Vector3(sx, 2.48, -0.35); root.add_child(gold_ring)
				# Hanging glowing crimson palace lantern
				var lan_b := _make_box_mesh(Vector3(0.36, 0.42, 0.36), Color("#F25242"), true)
				lan_b.position = spos + Vector3(sx * 0.68, 2.15, 0.06); root.add_child(lan_b)
				var lan_cap := _make_box_mesh(Vector3(0.24, 0.08, 0.24), Color("#F8D466"), true)
				lan_cap.position = spos + Vector3(sx * 0.68, 2.39, 0.06); root.add_child(lan_cap)
				var lan_tas := _make_box_mesh(Vector3(0.10, 0.26, 0.10), Color("#F8D466"), true)
				lan_tas.position = spos + Vector3(sx * 0.68, 1.80, 0.06); root.add_child(lan_tas)
			# Ceremonial lintel + golden diamond Fu plaque + tiered double eaves
			var beam := _make_box_mesh(Vector3(3.65, 0.38, 0.46), Color("#BA342E"))
			beam.position = spos + Vector3(0.0, 2.66, -0.35); root.add_child(beam)
			var eave1 := _make_box_mesh(Vector3(4.25, 0.22, 0.88), Color("#F2C44E"))
			eave1.position = spos + Vector3(0.0, 2.94, -0.35); root.add_child(eave1)
			var eave2 := _make_box_mesh(Vector3(2.85, 0.24, 0.72), Color("#D6443B"))
			eave2.position = spos + Vector3(0.0, 3.18, -0.35); root.add_child(eave2)
			var crest := _make_box_mesh(Vector3(0.44, 0.22, 0.30), Color("#F8D466"), true)
			crest.position = spos + Vector3(0.0, 3.40, -0.35); root.add_child(crest)
			var fu_plaque := _make_box_mesh(Vector3(0.56, 0.56, 0.12), Color("#F8D466"), true)
			fu_plaque.position = spos + Vector3(0.0, 2.66, -0.06); fu_plaque.rotation_degrees.z = 45.0; root.add_child(fu_plaque)
			var fu_core := _make_box_mesh(Vector3(0.36, 0.36, 0.14), Color("#C93832"))
			fu_core.position = spos + Vector3(0.0, 2.66, -0.04); fu_core.rotation_degrees.z = 45.0; root.add_child(fu_core)
			# Flanking lucky kumquat potted trees on both sides
			for kx in [-2.18, 2.18]:
				var kpot := _make_box_mesh(Vector3(0.48, 0.42, 0.48), Color("#C9423B"))
				kpot.position = spos + Vector3(kx, 0.28, 0.35); root.add_child(kpot)
				var kcan := _make_box_mesh(Vector3(0.72, 0.78, 0.72), Color("#48824E"))
				kcan.position = spos + Vector3(kx, 0.92, 0.35); root.add_child(kcan)
				for ko in [Vector3(0.28, 1.05, 0.22), Vector3(-0.26, 0.92, 0.26), Vector3(0.05, 1.24, 0.18)]:
					var kum := _make_box_mesh(Vector3(0.14, 0.14, 0.14), Color("#F8A832"), true)
					kum.position = spos + Vector3(kx, 0.0, 0.35) + ko; root.add_child(kum)
			# Festive red-lacquer tea & dumpling reunion table in front center
			var rtbl := _make_box_mesh(Vector3(1.85, 0.66, 0.88), Color("#9E342D"))
			rtbl.position = spos + Vector3(0.0, 0.46, 0.48); root.add_child(rtbl)
			var rcloth := _make_box_mesh(Vector3(1.92, 0.08, 0.94), Color("#F2C44E"))
			rcloth.position = spos + Vector3(0.0, 0.82, 0.48); root.add_child(rcloth)
			var dish_d := _make_box_mesh(Vector3(0.54, 0.14, 0.44), Color("#FAF4E6"), true)
			dish_d.position = spos + Vector3(-0.38, 0.93, 0.48); root.add_child(dish_d)
			var sweet_b := _make_box_mesh(Vector3(0.46, 0.18, 0.46), Color("#E24B40"), true)
			sweet_b.position = spos + Vector3(0.38, 0.95, 0.48); root.add_child(sweet_b)
			IsleItemModelForgeScript._attach_coffee_steam_quads(root, spos + Vector3(-0.38, 1.32, 0.48), 1.4)
			var ol := OmniLight3D.new()
			ol.position = spos + Vector3(0.0, 2.35, 0.95)
			ol.light_color = Color("#FFAE5C"); ol.light_energy = 0.88; ol.omni_range = 8.2; root.add_child(ol)
	_merge_static_landmark_meshes(root, "M8BoothStatic_%s" % booth)


static func _paint_led_countdown_texture(tex: ImageTexture, txt: String, is_celeb: bool, img_buf: Image = null) -> void:
	## Renders crisp 96x32 pixel-matrix LED digits onto Countdown Board (reuses persistent img_buf, zero pure black #2B2623!).
	var img := img_buf if img_buf != null else Image.create_empty(96, 32, false, Image.FORMAT_RGBA8)
	var bg := Color("#2B2623")
	var border := Color("#F8D466") if is_celeb else Color("#6C9D78")
	var fg := Color("#F8D466") if is_celeb else Color("#8FD6A0")
	img.fill(bg)
	for x in range(96):
		img.set_pixel(x, 0, border); img.set_pixel(x, 31, border)
	for y in range(32):
		img.set_pixel(0, y, border); img.set_pixel(95, y, border)
	const GLYPHS := {
		"0": ["111", "101", "101", "101", "111"],
		"1": ["010", "110", "010", "010", "111"],
		"2": ["111", "001", "111", "100", "111"],
		"3": ["111", "001", "111", "001", "111"],
		"4": ["101", "101", "111", "001", "001"],
		"5": ["111", "100", "111", "001", "111"],
		"6": ["111", "100", "111", "101", "111"],
		"7": ["111", "001", "001", "010", "010"],
		"8": ["111", "101", "111", "101", "111"],
		"9": ["111", "101", "111", "001", "111"],
		":": ["000", "010", "000", "010", "000"],
	}
	var scale_px := 5 if txt.length() <= 4 else 3
	var adv := 4 * scale_px
	var total_w := txt.length() * adv - scale_px
	var start_x := int((96 - total_w) / 2)
	var start_y := int((32 - 5 * scale_px) / 2)
	for ci in range(txt.length()):
		var ch := txt.substr(ci, 1)
		var rows: Array = GLYPHS.get(ch, GLYPHS["0"]) as Array
		var gx := start_x + ci * adv
		for ry in range(5):
			var row_s := String(rows[ry])
			for rx in range(3):
				if row_s.substr(rx, 1) == "1":
					for sy in range(scale_px):
						for sx in range(scale_px):
							var px := gx + rx * scale_px + sx
							var py := start_y + ry * scale_px + sy
							if px >= 1 and px < 95 and py >= 1 and py < 31:
								img.set_pixel(px, py, fg)
	tex.update(img)


func tick_m8_festival_fx(_delta: float, sev: Variant, designs: Variant = null, bursts_override: Variant = null) -> void:
	## Synchronizes swirling 3D sakura petals & live pixel-shader fireworks in the night sky!
	if _fx_root == null or (sev == null and bursts_override == null):
		return
	# 1. Swirling net-catchable sakura petals
	var petals: Array = sev.get("active_petals") as Array if (sev != null and sev.get("active_petals") is Array) else []
	var wanted_p: Dictionary = {}
	for pv in petals:
		var pd := pv as Dictionary
		var uid := String(pd.get("uid", ""))
		if uid.is_empty():
			continue
		wanted_p[uid] = true
		var pn: Node3D = _m8_petal_nodes.get(uid, null) as Node3D
		if pn == null or not is_instance_valid(pn):
			pn = Node3D.new()
			var b1 := _make_box_mesh(Vector3(0.30, 0.06, 0.22), Color("#F9BFD0"), true)
			var b2 := _make_box_mesh(Vector3(0.18, 0.06, 0.14), Color("#FCE4EC"), true)
			b2.position = Vector3(0.08, 0.05, -0.05)
			pn.add_child(b1); pn.add_child(b2)
			_fx_root.add_child(pn)
			_m8_petal_nodes[uid] = pn
		pn.position = pd.get("world_pos", Vector3.ZERO) as Vector3
		pn.rotation_degrees.y = float(pd.get("phase", 0.0)) * 65.0
	for old_p in _m8_petal_nodes.keys():
		if not wanted_p.has(old_p):
			if is_instance_valid(_m8_petal_nodes[old_p]):
				(_m8_petal_nodes[old_p] as Node3D).queue_free()
			_m8_petal_nodes.erase(old_p)

	# 2. Live Sky Fireworks (fireworks_sky.gdshader — procedural starburst + custom IsleDesigns 16x16/32x32!)
	var bursts: Array = (bursts_override as Array) if (bursts_override is Array) else (sev.get("live_bursts") as Array if (sev != null and sev.get("live_bursts") is Array) else [])
	if _m8_fw_shader == null and ResourceLoader.exists("res://shaders/fireworks_sky.gdshader"):
		_m8_fw_shader = load("res://shaders/fireworks_sky.gdshader") as Shader
	var wanted_b: Dictionary = {}
	for bv in bursts:
		var bd := bv as Dictionary
		var buid := String(bd.get("uid", ""))
		if buid.is_empty():
			continue
		wanted_b[buid] = true
		var bn: MeshInstance3D = _m8_firework_nodes.get(buid, null) as MeshInstance3D
		if bn == null or not is_instance_valid(bn):
			bn = MeshInstance3D.new()
			var qsz := float(bd.get("quad_size", 7.0))
			bn.mesh = _get_m8_fw_quad(qsz)
			bn.rotation_degrees.x = -38.0
			bn.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			if _m8_fw_shader != null:
				var sm := ShaderMaterial.new()
				sm.shader = _m8_fw_shader
				sm.render_priority = 4
				var bmode := int(bd.get("mode", 0))
				var sidx := int(bd.get("slot_idx", 0))
				if bmode == 1 and designs != null and designs.get("slots") is Array and sidx < (designs.get("slots") as Array).size():
					var sd := (designs.get("slots") as Array)[sidx] as Dictionary
					var did := String(sd.get("id", ""))
					var drev := int(sd.get("rev", 1))
					var fw_ckey := "%s|%d" % [did, drev]
					var cached_fw: Variant = _m8_fw_design_tex_cache.get(fw_ckey, null)
					if cached_fw == null and designs.has_method("build_texture_image"):
						var dimg: Image = designs.call("build_texture_image", did) as Image
						if dimg != null:
							if _m8_fw_design_tex_cache.size() >= 32:
								_m8_fw_design_tex_cache.erase(_m8_fw_design_tex_cache.keys()[0])
							cached_fw = {"tex": ImageTexture.create_from_image(dimg), "dim": float(dimg.get_width())}
							_m8_fw_design_tex_cache[fw_ckey] = cached_fw
					if cached_fw is Dictionary:
						sm.set_shader_parameter("design_tex", (cached_fw as Dictionary)["tex"])
						sm.set_shader_parameter("design_dim", float((cached_fw as Dictionary)["dim"]))
						sm.set_shader_parameter("burst_mode", 1)
				var pair: Array = _M8_FW_PAL_PAIRS[int(bd.get("color_idx", 0)) % _M8_FW_PAL_PAIRS.size()]
				sm.set_shader_parameter("col_primary", pair[0])
				sm.set_shader_parameter("col_accent", pair[1])
				sm.set_shader_parameter("burst_seed", float(absi(buid.hash()) % 97) + 1.0)
				bn.material_override = sm
			_fx_root.add_child(bn)
			_m8_firework_nodes[buid] = bn
		bn.position = bd.get("pos", Vector3.ZERO) as Vector3
		if bn.material_override is ShaderMaterial:
			(bn.material_override as ShaderMaterial).set_shader_parameter("progress", clampf(float(bd.get("progress", 0.3)), 0.0, 1.0))
	for old_b in _m8_firework_nodes.keys():
		if not wanted_b.has(old_b):
			if is_instance_valid(_m8_firework_nodes[old_b]):
				(_m8_firework_nodes[old_b] as Node3D).queue_free()
			_m8_firework_nodes.erase(old_b)


func collect_fauna_and_water_anchors(center_acre: Vector2i, radius: int = 1, include_fish_lanes: bool = true) -> Dictionary:
	var scan := AnchorScan.new()
	scan.center = center_acre
	return _scan_fauna_anchors(scan, radius, include_fish_lanes, 0)


func _scan_fauna_anchors(scan: AnchorScan, radius: int, include_fish_lanes: bool, deadline: int) -> Dictionary:
	# Resume in row and placement order so the same capped anchors win across slice boundaries.
	var center_acre := scan.center
	var blossoms := scan.blossoms
	var perches := scan.perches
	var bank := scan.bank
	var water := scan.water
	var falls := scan.falls
	var coast := scan.coast
	var lake_shore := scan.lake_shore
	var buildings: Array[Dictionary] = []
	var crowns: Array = []
	var fish_lanes: Array = []

	if tile_map == null:
		return {
			"blossoms": blossoms, "perches": perches, "bank": bank,
			"water": water, "falls": falls, "coast": coast, "lake_shore": lake_shore,
			"buildings": buildings, "crowns": crowns, "fish_lanes": fish_lanes, "tile_map": null,
		}

	var r := maxi(0, radius)
	var min_x := maxi(0, (center_acre.x - r) * IsleTileMapScript.ACRE_SIZE)
	var max_x := mini(IsleTileMapScript.WIDTH - 1, (center_acre.x + r + 1) * IsleTileMapScript.ACRE_SIZE - 1)
	var min_z := maxi(0, (center_acre.y - r) * IsleTileMapScript.ACRE_SIZE)
	var max_z := mini(IsleTileMapScript.HEIGHT - 1, (center_acre.y + r + 1) * IsleTileMapScript.ACRE_SIZE - 1)
	var center_wx := IsleTileMapScript.ORIGIN_X + (float(center_acre.x) + 0.5) * float(IsleTileMapScript.ACRE_SIZE) * IsleTileMapScript.TILE_SIZE_M
	var center_wz := IsleTileMapScript.ORIGIN_Z + (float(center_acre.y) + 0.5) * float(IsleTileMapScript.ACRE_SIZE) * IsleTileMapScript.TILE_SIZE_M
	var center_xz := Vector2(center_wx, center_wz)
	var is_lake_map := tile_map.is_lake()

	# 1. Scan active cells for true surf/lakeshore edges, inland water, waterfalls, bank reeds & fish lanes
	var lane_candidates: Array[Vector4] = []
	for cz in range(min_z + scan.rows, max_z + 1):
		for cx in range(min_x, max_x + 1):
			var g := tile_map.get_ground(cx, cz)
			var lv := tile_map.get_height(cx, cz)
			if g == IsleTileMapScript.Ground.SEA:
				if tile_map.is_water_obstacle_cell(cx, cz):
					continue
				var near_shore := false
				for ds: Vector2i in _DIRS_8:
					var sx: int = cx + ds.x
					var sz: int = cz + ds.y
					if tile_map.in_bounds(sx, sz) and tile_map.get_ground(sx, sz) != IsleTileMapScript.Ground.SEA:
						near_shore = true
						break
				if near_shore:
					var shore_pt := tile_map.cell_center_world(cx, cz)
					if is_lake_map:
						lake_shore.append(shore_pt)
					else:
						coast.append(shore_pt)
			elif g == IsleTileMapScript.Ground.RIVER or g == IsleTileMapScript.Ground.POND or g == IsleTileMapScript.Ground.WATERFALL:
				if tile_map.is_water_obstacle_cell(cx, cz):
					continue
				var here := tile_map.cell_center_world(cx, cz)
				water.append(here)
				if include_fish_lanes and g != IsleTileMapScript.Ground.WATERFALL:
					for d_step: Vector2i in _DIRS_LANE:
						var nx: int = cx + d_step.x
						var nz: int = cz + d_step.y
						if nx <= max_x and nz <= max_z and not tile_map.is_water_obstacle_cell(nx, nz):
							var ng := tile_map.get_ground(nx, nz)
							if ng == IsleTileMapScript.Ground.RIVER or ng == IsleTileMapScript.Ground.POND:
								if tile_map.get_height(nx, nz) == lv:
									var other := tile_map.cell_center_world(nx, nz)
									lane_candidates.append(Vector4(here.x, here.z, other.x, other.z))
				for d4: Vector2i in _DIRS_4:
					var fx: int = cx + d4.x
					var fz: int = cz + d4.y
					if tile_map.in_bounds(fx, fz) and tile_map.get_height(fx, fz) < lv and tile_map.is_water_cell(fx, fz):
						var f_other := tile_map.cell_center_world(fx, fz)
						falls.append((here + f_other) * 0.5)
			elif g == IsleTileMapScript.Ground.GRASS:
				if not tile_map.get_walkable_land(cx, cz) or not tile_map.get_any_placement_at(cx, cz).is_empty():
					continue
				var h_cell := absi((cx * 92821) ^ (cz * 68917) ^ 1337)
				if bank.size() < 48 and (h_cell % 3 == 0) and lv <= 1:
					var near_w := false
					for d4b: Vector2i in _DIRS_4:
						var bx_w: int = cx + d4b.x
						var bz_w: int = cz + d4b.y
						if not tile_map.in_bounds(bx_w, bz_w) or tile_map.is_water_obstacle_cell(bx_w, bz_w):
							continue
						var bg := tile_map.get_ground(bx_w, bz_w)
						if bg == IsleTileMapScript.Ground.RIVER or bg == IsleTileMapScript.Ground.POND or (is_lake_map and bg == IsleTileMapScript.Ground.SEA):
							near_w = true
							break
					if near_w:
						bank.append(tile_map.cell_center_world(cx, cz))
				elif blossoms.size() < 24 and (h_cell % 47 == 0) and tile_map.get_path(cx, cz) == IsleTileMapScript.PathKind.NONE:
					var bl_pt := tile_map.cell_center_world(cx, cz) + Vector3(0.0, 0.35, 0.0)
					if not tile_map.is_creature_obstacle_world(bl_pt, 0.45):
						blossoms.append(bl_pt)

		scan.rows += 1
		if deadline > 0 and Time.get_ticks_usec() >= deadline:
			return {}

	# 2. Scan active placements for flowers & trees (perches + water-reflection crowns)
	var tree_candidates := scan.tree_candidates
	var w_step := maxi(1, water.size() / 64)
	var ls_step := maxi(1, lake_shore.size() / 64)
	if scan.ids.is_empty():
		scan.ids = tile_map.placement_ids_in_window(center_acre, r)
	for index in range(scan.next_prop, scan.ids.size()):
		var p := tile_map.placements[scan.ids[index]] as Dictionary
		var cx := int(p.get("cx", 0))
		var cz := int(p.get("cz", 0))
		var k := String(p.get("kind", ""))
		if k == "flower":
			if blossoms.size() < 48:
				blossoms.append(tile_map.cell_center_world(cx, cz) + Vector3(0.0, 0.42, 0.0))
		elif k in ["tree", "fruit_tree", "hardwood_tree", "cedar_tree", "money_tree"]:
			var tp := tile_map.cell_center_world(cx, cz)
			if perches.size() < 32:
				perches.append(tp + Vector3(0.0, 4.35, 0.0))
			var min_wd2 := 9999.0
			for wi in range(0, water.size(), w_step):
				var wpt := water[wi]
				var wd2 := Vector2(tp.x - wpt.x, tp.z - wpt.z).length_squared()
				if wd2 < min_wd2:
					min_wd2 = wd2
			if is_lake_map:
				for li in range(0, lake_shore.size(), ls_step):
					var lpt := lake_shore[li]
					var ld2 := Vector2(tp.x - lpt.x, tp.z - lpt.z).length_squared()
					if ld2 < min_wd2:
						min_wd2 = ld2
			if min_wd2 <= 64.0:
				tree_candidates.append({
					"dist2": min_wd2 + Vector2(tp.x - center_wx, tp.z - center_wz).length_squared() * 0.08,
					"crown": Vector4(tp.x, tp.z, 4.35 * 0.94, 1.55),
				})

		scan.next_prop += 1
		if deadline > 0 and Time.get_ticks_usec() >= deadline:
			return {}

	tree_candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["dist2"]) < float(b["dist2"])
	)
	for ti in range(mini(8, tree_candidates.size())):
		crowns.append(tree_candidates[ti]["crown"])

	# 3. Pick up to 4 well-separated flat swim lanes closest to center_acre
	if include_fish_lanes and not lane_candidates.is_empty():
		lane_candidates.sort_custom(func(a: Vector4, b: Vector4) -> bool:
			var ma := Vector2((a.x + a.z) * 0.5, (a.y + a.w) * 0.5)
			var mb := Vector2((b.x + b.z) * 0.5, (b.y + b.w) * 0.5)
			return ma.distance_squared_to(center_xz) < mb.distance_squared_to(center_xz)
		)
		for cand in lane_candidates:
			var free := true
			var cmid := Vector2((cand.x + cand.z) * 0.5, (cand.y + cand.w) * 0.5)
			for existing in fish_lanes:
				var ev := existing as Vector4
				var emid := Vector2((ev.x + ev.z) * 0.5, (ev.y + ev.w) * 0.5)
				if cmid.distance_to(emid) < 6.5:
					free = false
					break
			if free:
				fish_lanes.append(cand)
			if fish_lanes.size() >= 4:
				break

	# 4. Export building OBB obstacle dictionaries for ValleyFauna flight/perch clearance
	for fp in _building_footprints:
		var by := tile_map.world_surface_y(fp.x, fp.y)
		buildings.append({
			"center": Vector2(fp.x, fp.y),
			"axis": Vector2(1.0, 0.0),
			"hw": fp.z + 0.45,
			"hd": fp.w + 0.45,
			"min_y": by - 0.30,
			"top_y": by + 6.2,
		})

	return {
		"blossoms": blossoms,
		"perches": perches,
		"bank": bank,
		"water": water,
		"falls": falls,
		"coast": coast,
		"lake_shore": lake_shore,
		"is_lake": is_lake_map,
		"buildings": buildings,
		"crowns": crowns,
		"fish_lanes": fish_lanes,
		"tile_map": tile_map,
	}


const MAX_OUTDOOR_CLUSTER_LIGHTS: int = 28
const MAX_OUTDOOR_CLUSTER_LIGHTS_WEB: int = 6


func set_harbor_cafe_occupancy(count: int, render_hour: float = -1.0) -> void:
	## Drives North Plaza "潮音咖啡馆" outdoor warm window glow + live "屋内 N 人" entrance plaque!
	_harbor_cafe_occ_count = maxi(0, count)
	if render_hour >= 0.0:
		_harbor_cafe_render_hour = render_hour
	var is_occ := _harbor_cafe_occ_count >= 1
	var is_night_or_dusk := (_harbor_cafe_render_hour < 6.5 or _harbor_cafe_render_hour >= 17.5)
	if _harbor_cafe_occ_plaque != null and is_instance_valid(_harbor_cafe_occ_plaque):
		if _harbor_cafe_plaque_suppressed_for_capture:
			_harbor_cafe_plaque_pre_suppress_vis = is_occ
			_harbor_cafe_occ_plaque.visible = false
		else:
			_harbor_cafe_occ_plaque.visible = is_occ
	if _harbor_cafe_occ_label != null and is_instance_valid(_harbor_cafe_occ_label):
		_harbor_cafe_occ_label.text = ("屋内 %d 人" % _harbor_cafe_occ_count) if is_occ else ""
	for gp in _harbor_cafe_window_panes:
		if gp != null and is_instance_valid(gp):
			gp.visible = is_occ or is_night_or_dusk
			var mat := gp.material_override as StandardMaterial3D
			if mat != null:
				mat.albedo_color = Color("#FFD47E") if is_occ else Color("#F5C478")
				mat.emission_energy_multiplier = 1.55 if (is_occ and is_night_or_dusk) else (1.25 if is_occ else 0.75)
	for wlt in _harbor_cafe_window_lights:
		if wlt != null and is_instance_valid(wlt):
			if is_occ:
				wlt.visible = true
				wlt.light_energy = 0.92 if is_night_or_dusk else 0.52
			elif is_night_or_dusk:
				wlt.visible = true
				wlt.light_energy = 0.28
			else:
				wlt.visible = false
				wlt.light_energy = 0.0


func set_harbor_cafe_plaque_suppressed_for_capture(suppressed: bool) -> void:
	## Temporarily hides the 3D wooden CafeOccupancyPlaque during camera shutter frames so no empty plaque
	## lingers above the striped cafe awning while 2D IsleWorldBubbleOverlay text is suppressed!
	if suppressed == _harbor_cafe_plaque_suppressed_for_capture:
		return
	_harbor_cafe_plaque_suppressed_for_capture = suppressed
	if _harbor_cafe_occ_plaque != null and is_instance_valid(_harbor_cafe_occ_plaque):
		if suppressed:
			_harbor_cafe_plaque_pre_suppress_vis = _harbor_cafe_occ_plaque.visible
			_harbor_cafe_occ_plaque.visible = false
		else:
			_harbor_cafe_occ_plaque.visible = _harbor_cafe_plaque_pre_suppress_vis
			_harbor_cafe_plaque_pre_suppress_vis = false


func get_harbor_cafe_plaque_anchor_world() -> Variant:
	if _harbor_cafe_occ_plaque == null or not is_instance_valid(_harbor_cafe_occ_plaque) or not _harbor_cafe_occ_plaque.visible:
		return null
	if not _harbor_cafe_occ_plaque.is_inside_tree():
		return null
	return _harbor_cafe_occ_plaque.global_position


func get_harbor_cafe_occupancy_state() -> Dictionary:
	var plaque_vis := _harbor_cafe_occ_plaque != null and is_instance_valid(_harbor_cafe_occ_plaque) and _harbor_cafe_occ_plaque.visible
	var label_txt := _harbor_cafe_occ_label.text if (_harbor_cafe_occ_label != null and is_instance_valid(_harbor_cafe_occ_label)) else ""
	var lit_lights := 0
	var max_energy := 0.0
	for wlt in _harbor_cafe_window_lights:
		if wlt != null and is_instance_valid(wlt) and wlt.visible and wlt.light_energy > 0.01:
			lit_lights += 1
			max_energy = maxf(max_energy, wlt.light_energy)
	var lit_panes := 0
	for gp in _harbor_cafe_window_panes:
		if gp != null and is_instance_valid(gp) and gp.visible:
			lit_panes += 1
	return {
		"count": _harbor_cafe_occ_count,
		"plaque_visible": plaque_vis,
		"label_text": label_txt,
		"lit_window_lights": lit_lights,
		"lit_window_panes": lit_panes,
		"max_window_energy": max_energy,
	}


func _register_subtree_outdoor_lights(subtree: Node, pid: String) -> void:
	if subtree == null or not is_instance_valid(subtree):
		return
	for lv in subtree.find_children("*", "OmniLight3D", true, false):
		var ol := lv as OmniLight3D
		if ol == null or not is_instance_valid(ol) or ol.has_meta("_mv_light_reg"):
			continue
		if ol == _campfire_light or ol.has_meta("always_on_fire") or ol.has_meta("meteor_light") or ol.has_meta("harbor_cafe_occ_light") or ol.has_meta("harbor_clock_board_light") or ol.has_meta("venue_presence_light"):
			continue
		var pname: String = ol.get_parent().name if ol.get_parent() != null else ""
		if "Campfire" in pname or "campfire" in pname or "Meteor" in pname or pname == OutdoorBuildingBuilder.VENUE_LAMP_NODE_NAME or pname == "StallManagerLamp":
			continue
		var base_e := maxf(ol.light_energy, 0.1)
		ol.set_meta("_mv_base_energy", base_e)
		ol.set_meta("_mv_light_reg", true)
		_managed_outdoor_lights.append({"light": ol, "pid": pid, "base_e": base_e})


func _prune_managed_outdoor_lights() -> void:
	for i in range(_managed_outdoor_lights.size() - 1, -1, -1):
		var ol_v: Variant = (_managed_outdoor_lights[i] as Dictionary).get("light", null)
		if ol_v == null or not is_instance_valid(ol_v):
			_managed_outdoor_lights.remove_at(i)


func sync_outdoor_light_budget(focus_pos: Vector3, dusk_w: float, night_w: float, is_rain: bool, manual_off_pids: Dictionary = {}) -> void:
	## Daytime lamp sleep + distance-prioritized cluster budget (Web/gl_compatibility <= 6+2=8 OmniLights, desktop <= 28).
	## Uses compact _managed_outdoor_lights registry (0 find_children tree walks!) & respects placement_id manual toggle!
	var glow_fac := clampf(maxf(night_w, maxf(dusk_w * 0.72, 0.34 if is_rain else 0.0)), 0.0, 1.0)
	_outdoor_glow_fac = glow_fac
	if _campfire_light != null and is_instance_valid(_campfire_light) and (_campfire_flame == null or (is_instance_valid(_campfire_flame) and _campfire_flame.visible)):
		_campfire_light.light_energy = 0.18 + 0.54 * glow_fac
	if _voxel_blocks != null and is_instance_valid(_voxel_blocks):
		_voxel_blocks.update_lamp_light_energy(lerpf(0.35, 1.25, glow_fac))
	var is_web_gl := OS.has_feature("web") or RenderingServer.get_current_rendering_method() == "gl_compatibility"
	var max_lights := MAX_OUTDOOR_CLUSTER_LIGHTS_WEB if is_web_gl else MAX_OUTDOOR_CLUSTER_LIGHTS
	_concert_stage_light_glow_scale = 0.0

	var candidates: Array[Dictionary] = []
	for i in range(_managed_outdoor_lights.size() - 1, -1, -1):
		var rec: Dictionary = _managed_outdoor_lights[i]
		var ol_v: Variant = rec.get("light", null)
		if ol_v == null or not is_instance_valid(ol_v):
			_managed_outdoor_lights.remove_at(i)
			continue
		var ol := ol_v as OmniLight3D
		if not ol.is_inside_tree():
			continue
		var pid := String(rec.get("pid", ""))
		var manually_off := (not pid.is_empty() and manual_off_pids.has(pid))
		if manually_off or glow_fac <= 0.02 or (_events_root != null and not _events_root.visible and _events_root.is_ancestor_of(ol)):
			ol.visible = false
			ol.light_energy = 0.0
			continue
		var d2 := ol.global_position.distance_squared_to(focus_pos)
		candidates.append({"lt": ol, "d2": d2, "base_e": float(rec.get("base_e", 0.45))})

	if candidates.size() > max_lights:
		candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return float(a["d2"]) < float(b["d2"])
		)
	for i in range(candidates.size()):
		var entry := candidates[i]
		var ol := entry["lt"] as OmniLight3D
		if i < max_lights:
			ol.light_energy = float(entry["base_e"]) * glow_fac
			ol.visible = true
			if ol == _concert_stage_light:
				_concert_stage_light_glow_scale = glow_fac
		else:
			ol.light_energy = 0.0
			ol.visible = false


# ==============================================================================
# G5 Outdoor Habitats & Koi Basins, G6 Picnic Basket Dishes, G7 Lake Creel /
# Ocean Tour Rack / Partner Tour Crate, G8 Low-Tide Rock Pools & G10 Plaza Easel
# ==============================================================================

static func _compute_extra_prop_meta_sig(m_d: Dictionary) -> String:
	if m_d.is_empty():
		return ""
	var has_extra := m_d.has("photo_file") or m_d.has("habitat_kind") or m_d.has("occupants") or m_d.has("scape") or m_d.has("activity_pct") or m_d.has("cleanliness_pct") or m_d.has("picnic_dishes") or m_d.has("creel_state") or m_d.has("stall")
	if not has_extra:
		return ""
	var parts := PackedStringArray()
	if m_d.has("photo_file"):
		parts.append("ph:%s" % String(m_d.get("photo_file", "")))
	if m_d.has("habitat_kind") or m_d.has("occupants") or m_d.has("scape") or m_d.has("activity_pct") or m_d.has("cleanliness_pct"):
		var occ_parts := PackedStringArray()
		var occ_v: Variant = m_d.get("occupants", [])
		if occ_v is Array:
			for ov in (occ_v as Array):
				if ov is Dictionary:
					var od := ov as Dictionary
					occ_parts.append("%s:%s" % [String(od.get("id", "")), String(od.get("variant", ""))])
		var sc_d: Dictionary = (m_d.get("scape", {}) as Dictionary) if (m_d.get("scape") is Dictionary) else {}
		parts.append("hb:%s/%s/%s/%s/%s/%d/%d" % [
			String(m_d.get("habitat_kind", "")),
			",".join(occ_parts),
			String(sc_d.get("flora", "")),
			String(sc_d.get("hardscape", "")),
			String(sc_d.get("lighting", "")),
			int(m_d.get("activity_pct", 100)),
			int(m_d.get("cleanliness_pct", 100)),
		])
	if m_d.has("picnic_dishes"):
		var pd_parts := PackedStringArray()
		var pd_v: Variant = m_d.get("picnic_dishes", [])
		if pd_v is Array:
			for dv in (pd_v as Array):
				if dv is Dictionary:
					var dd := dv as Dictionary
					var dmd: Dictionary = (dd.get("meta", {}) as Dictionary) if (dd.get("meta") is Dictionary) else {}
					pd_parts.append("%s:%s:%d" % [String(dd.get("id", "")), String(dd.get("variant", "")), int(dmd.get("served_portions", 0))])
		parts.append("pd:%s" % ",".join(pd_parts))
	if m_d.has("creel_state"):
		parts.append("cr:%s" % String(m_d.get("creel_state", "")))
	if m_d.has("stall"):
		var st_v: Variant = m_d.get("stall", null)
		if st_v is Dictionary:
			var st_d := st_v as Dictionary
			parts.append("st:%d:%s:%s:%s:%d" % [
				1 if not st_d.is_empty() else 0,
				String(st_d.get("name", "")),
				String(st_d.get("sign_design_id", "")),
				String(st_d.get("manager_cid", "")),
				1 if bool(st_d.get("enabled", false)) else 0,
			])
	return ";".join(parts)


static func sanitize_design_image(img: Image) -> Image:
	## Lifts any opaque pure-black pixel (0,0,0) to #141012 (M1 pure-black floor compliance).
	if img == null or img.is_empty():
		return null
	var out := img.duplicate() as Image
	if out.get_format() != Image.FORMAT_RGBA8:
		out.convert(Image.FORMAT_RGBA8)
	var lift := Color("#141012")
	var w := out.get_width()
	var h := out.get_height()
	for y in range(h):
		for x in range(w):
			var c := out.get_pixel(x, y)
			if c.a8 > 0 and c.r8 == 0 and c.g8 == 0 and c.b8 == 0:
				out.set_pixel(x, y, Color(lift.r, lift.g, lift.b, c.a))
	return out


static func build_safe_design_sign_texture(designs: Variant, design_id: String) -> ImageTexture:
	var clean_id := design_id.strip_edges()
	if clean_id.is_empty() or designs == null or not (designs is Object):
		return null
	var d_obj := designs as Object
	if not d_obj.has_method("build_texture_image"):
		return null
	var img_v: Variant = d_obj.call("build_texture_image", clean_id)
	if not (img_v is Image):
		return null
	var safe_img := sanitize_design_image(img_v as Image)
	if safe_img == null or safe_img.is_empty():
		return null
	return ImageTexture.create_from_image(safe_img)


func _resolve_design_sign_texture(design_id: String) -> Texture2D:
	var clean_id := design_id.strip_edges()
	if clean_id.is_empty() or _designs_ref == null or not (_designs_ref is Object):
		return null
	var d_obj := _designs_ref as Object
	var rev := 1
	var px_h := 0
	if d_obj.has_method("get_slot_by_id"):
		var sl_v: Variant = d_obj.call("get_slot_by_id", clean_id)
		if not (sl_v is Dictionary) or (sl_v as Dictionary).is_empty():
			return null
		var sl := sl_v as Dictionary
		rev = int(sl.get("rev", 1))
		px_h = String(sl.get("px", "")).hash()
	var ckey := "%s|%d|%d" % [clean_id, rev, px_h]
	if _venue_sign_tex_cache.has(ckey):
		return _venue_sign_tex_cache[ckey] as Texture2D
	var tex := build_safe_design_sign_texture(_designs_ref, clean_id)
	if tex != null:
		if _venue_sign_tex_cache.size() >= 64:
			_venue_sign_tex_cache.clear()
		_venue_sign_tex_cache[ckey] = tex
	return tex


func _resolve_indoor_world_ref() -> Variant:
	if _indoor_world_ref != null:
		if not (_indoor_world_ref is Node) or is_instance_valid(_indoor_world_ref):
			return _indoor_world_ref
		_indoor_world_ref = null
	var cur: Node = get_parent()
	var depth := 0
	while cur != null and is_instance_valid(cur) and depth < 8:
		var iw_v: Variant = cur.get("indoor_world")
		if iw_v != null:
			return iw_v
		var ik_v: Variant = cur.get("isle_kernel")
		if ik_v is Node and is_instance_valid(ik_v):
			var iw2: Variant = (ik_v as Node).get("indoor_world")
			if iw2 != null:
				return iw2
		cur = cur.get_parent()
		depth += 1
	return null


func _resolve_actor_outdoor_pos(cid: String) -> Variant:
	var clean_cid := cid.strip_edges().to_lower()
	if clean_cid.is_empty():
		return null
	var act: Node3D = null
	if clean_cid == "clover":
		if hero != null and is_instance_valid(hero):
			act = hero
		else:
			var cur: Node = get_parent()
			var depth := 0
			while cur != null and is_instance_valid(cur) and depth < 8:
				var pa_v: Variant = cur.get("player_actor")
				if pa_v is Node3D and is_instance_valid(pa_v):
					act = pa_v as Node3D
					break
				var ik_v: Variant = cur.get("isle_kernel")
				if ik_v is Node and is_instance_valid(ik_v):
					var pa2: Variant = (ik_v as Node).get("player_actor")
					if pa2 is Node3D and is_instance_valid(pa2):
						act = pa2 as Node3D
						break
				cur = cur.get_parent()
				depth += 1
	else:
		var npc_v: Variant = _npc_actors.get(clean_cid, _npc_actors.get(cid, null))
		if npc_v is Node3D and is_instance_valid(npc_v):
			act = npc_v as Node3D
	if act == null:
		return null
	if act.is_inside_tree():
		return act.global_position
	var anc_v: Variant = act.get("current_anchor_pos")
	if anc_v is Vector3:
		return anc_v as Vector3
	return act.position


func _maybe_attach_stall_manager_lamp(root: Node3D, iid: String, p_meta: Dictionary) -> void:
	if root == null or not (iid in STALL_LAMP_ITEM_IDS):
		return
	var stall_v: Variant = p_meta.get("stall", null)
	if not (stall_v is Dictionary) or (stall_v as Dictionary).is_empty():
		return
	var stall_d := stall_v as Dictionary
	var lamp_pos := Vector3(1.56, 2.38, 0.04) if iid == "furn_open_market_stall" else Vector3(0.0, 1.92, 0.16)
	var lamp := _build_stall_manager_lamp(lamp_pos)
	root.add_child(lamp)
	root.set_meta("_stall_lamp_rec", {
		"lamp": lamp,
		"manager_cid": String(stall_d.get("manager_cid", "")).strip_edges(),
	})


func _build_stall_manager_lamp(lamp_pos: Vector3) -> Node3D:
	var lamp := Node3D.new()
	lamp.name = "StallManagerLamp"
	lamp.position = lamp_pos
	lamp.set_meta("stall_lamp_lit", false)

	var iron_mat := StandardMaterial3D.new()
	iron_mat.albedo_color = Color("#4D4540")
	iron_mat.roughness = 0.85
	iron_mat.metallic = 0.0
	var brass_mat := StandardMaterial3D.new()
	brass_mat.albedo_color = Color("#C49B55")
	brass_mat.roughness = 0.72
	brass_mat.metallic = 0.0

	var hood := MeshInstance3D.new()
	hood.name = "LampHousing"
	var hbm := BoxMesh.new()
	hbm.size = Vector3(0.22, 0.05, 0.22)
	hood.mesh = hbm
	hood.position = Vector3(0.0, 0.08, 0.0)
	hood.material_override = iron_mat
	hood.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	lamp.add_child(hood)

	var cap := MeshInstance3D.new()
	cap.name = "LampCap"
	var cbm := BoxMesh.new()
	cbm.size = Vector3(0.07, 0.07, 0.07)
	cap.mesh = cbm
	cap.position = Vector3(0.0, 0.13, 0.0)
	cap.material_override = brass_mat
	cap.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	lamp.add_child(cap)

	var base_ring := MeshInstance3D.new()
	base_ring.name = "LampBase"
	var bbm := BoxMesh.new()
	bbm.size = Vector3(0.15, 0.03, 0.15)
	base_ring.mesh = bbm
	base_ring.position = Vector3(0.0, -0.09, 0.0)
	base_ring.material_override = brass_mat
	base_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	lamp.add_child(base_ring)

	var bulb := MeshInstance3D.new()
	bulb.name = "LampBulb"
	var bm := BoxMesh.new()
	bm.size = Vector3(0.11, 0.13, 0.11)
	bulb.mesh = bm
	bulb.position = Vector3(0.0, -0.01, 0.0)
	bulb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var bmat := StandardMaterial3D.new()
	bmat.albedo_color = Color("#D6CBB8")
	bmat.roughness = 0.72
	bmat.metallic = 0.0
	bmat.emission_enabled = false
	bmat.emission = Color("#FFB85C")
	bmat.emission_energy_multiplier = 0.0
	bulb.material_override = bmat
	lamp.add_child(bulb)

	var omni := OmniLight3D.new()
	omni.name = "LampOmni"
	omni.position = Vector3(0.0, -0.04, 0.06)
	omni.light_color = Color("#FFB85C")
	omni.light_energy = 0.0
	omni.omni_range = 2.4
	omni.omni_attenuation = 1.6
	omni.shadow_enabled = false
	omni.visible = false
	omni.set_meta("venue_presence_light", true)
	lamp.add_child(omni)

	return lamp


static func set_stall_lamp_lit(lamp: Node3D, lit: bool, day_damp: float = 1.0) -> void:
	if lamp == null or not is_instance_valid(lamp):
		return
	lamp.set_meta("stall_lamp_lit", lit)
	var omni := lamp.get_node_or_null("LampOmni") as OmniLight3D
	if omni != null:
		omni.shadow_enabled = false
		if lit:
			omni.light_color = Color("#FFB85C")
			omni.omni_range = 2.4
			omni.light_energy = 0.72 * clampf(day_damp, 0.25, 1.0)
			omni.visible = true
		else:
			omni.light_energy = 0.0
			omni.visible = false
	var bulb := lamp.get_node_or_null("LampBulb") as MeshInstance3D
	if bulb != null:
		var mat := bulb.material_override as StandardMaterial3D
		if mat == null:
			mat = StandardMaterial3D.new()
			bulb.material_override = mat
		if lit:
			mat.albedo_color = Color("#FFE3A3")
			mat.roughness = 0.45
			mat.emission_enabled = true
			mat.emission = Color("#FFB85C")
			mat.emission_energy_multiplier = 1.60 * clampf(day_damp, 0.35, 1.0)
		else:
			mat.albedo_color = Color("#D6CBB8")
			mat.roughness = 0.72
			mat.emission_enabled = false
			mat.emission_energy_multiplier = 0.0


func sync_venue_and_stall_lamps_now() -> void:
	var day_damp := clampf(0.35 + 0.65 * _outdoor_glow_fac, 0.35, 1.0)
	var damp_q := int(roundf(day_damp * 20.0))
	var iw: Variant = _resolve_indoor_world_ref()
	var actor_fn := Callable(self, "_resolve_actor_outdoor_pos")

	if not _venue_building_nodes.is_empty():
		var dead_v: Array[String] = []
		for pid_k in _venue_building_nodes.keys():
			var pid := String(pid_k)
			var rec: Dictionary = _venue_building_nodes[pid] as Dictionary
			var bldg_v: Variant = rec.get("bldg", null)
			if not (bldg_v is Node3D) or not is_instance_valid(bldg_v):
				dead_v.append(pid)
				continue
			var hid := String(rec.get("home_id", "")).strip_edges()
			var lit := IsleVenueSemanticsScript.is_venue_lamp_lit(hid, _homes_ref, iw, tile_map, actor_fn)
			var lit_i := 1 if lit else 0
			if int(rec.get("last_lit", -1)) != lit_i or int(rec.get("last_damp_q", -1)) != damp_q:
				OutdoorBuildingBuilder.set_venue_lamp_lit(bldg_v as Node3D, lit, day_damp)
				rec["last_lit"] = lit_i
				rec["last_damp_q"] = damp_q
		for dp in dead_v:
			_venue_building_nodes.erase(dp)

	if not _stall_lamp_nodes.is_empty():
		var dead_s: Array[String] = []
		for pid_k in _stall_lamp_nodes.keys():
			var pid := String(pid_k)
			var rec: Dictionary = _stall_lamp_nodes[pid] as Dictionary
			var sn_v: Variant = rec.get("node", null)
			var lamp_v: Variant = rec.get("lamp", null)
			if not (sn_v is Node3D) or not is_instance_valid(sn_v) or not (lamp_v is Node3D) or not is_instance_valid(lamp_v):
				dead_s.append(pid)
				continue
			var mgr_cid := String(rec.get("manager_cid", "")).strip_edges()
			if tile_map != null and tile_map.placements.has(pid):
				var pd: Dictionary = tile_map.placements[pid] as Dictionary
				var md: Dictionary = pd.get("meta", {}) as Dictionary if (pd.get("meta") is Dictionary) else {}
				var sd: Dictionary = md.get("stall", {}) as Dictionary if (md.get("stall") is Dictionary) else {}
				mgr_cid = String(sd.get("manager_cid", "")).strip_edges()
				rec["manager_cid"] = mgr_cid
			var lit_s := false
			if not mgr_cid.is_empty():
				var mgr_indoors := (iw != null and iw is Object and (iw as Object).has_method("is_indoors") and bool((iw as Object).call("is_indoors", mgr_cid)))
				if not mgr_indoors:
					var ap_v: Variant = _resolve_actor_outdoor_pos(mgr_cid)
					if ap_v is Vector3:
						var ap := ap_v as Vector3
						var sn := sn_v as Node3D
						var sp := sn.global_position if sn.is_inside_tree() else sn.position
						if is_finite(ap.x) and is_finite(ap.y) and is_finite(ap.z):
							var xz_d := Vector2(ap.x - sp.x, ap.z - sp.z).length()
							if xz_d <= STALL_LAMP_RADIUS_M and absf(ap.y - sp.y) <= STALL_LAMP_MAX_DY_M:
								lit_s = true
			var lit_si := 1 if lit_s else 0
			if int(rec.get("last_lit", -1)) != lit_si or int(rec.get("last_damp_q", -1)) != damp_q:
				set_stall_lamp_lit(lamp_v as Node3D, lit_s, day_damp)
				rec["last_lit"] = lit_si
				rec["last_damp_q"] = damp_q
		for dp in dead_s:
			_stall_lamp_nodes.erase(dp)


static func _make_outdoor_std_box(sz: Vector3, pos: Vector3, col: Color, rot_deg: Vector3 = Vector3.ZERO, alpha_glass: bool = false, rough: float = 0.78) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = sz
	mi.mesh = bm
	mi.position = pos
	mi.rotation_degrees = rot_deg
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.roughness = rough
	mat.metallic = 0.0
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	mat.cull_mode = BaseMaterial3D.CULL_BACK
	if alpha_glass:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.material_override = mat
	return mi


static func _make_outdoor_std_cyl(r_top: float, r_bot: float, h: float, pos: Vector3, col: Color, rot_deg: Vector3 = Vector3.ZERO, segs: int = 8, alpha_glass: bool = false, rough: float = 0.78) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r_top
	cm.bottom_radius = r_bot
	cm.height = h
	cm.radial_segments = segs
	mi.mesh = cm
	mi.position = pos
	mi.rotation_degrees = rot_deg
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.roughness = rough
	mat.metallic = 0.0
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	mat.cull_mode = BaseMaterial3D.CULL_BACK
	if alpha_glass:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.material_override = mat
	return mi


static func _make_outdoor_std_sphere(rad: float, sc: Vector3, pos: Vector3, col: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = rad
	sm.height = rad * 2.0
	sm.radial_segments = 10
	sm.rings = 6
	mi.mesh = sm
	mi.position = pos
	mi.scale = sc
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.roughness = 0.76
	mat.metallic = 0.0
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	mi.material_override = mat
	return mi


func _build_outdoor_single_critter_autowrap(iid: String, hspec: Dictionary, item_meta: Dictionary) -> Node3D:
	## G5 Compact single-critter free outdoor auto-wrap glass display box (0 SubViewport, 0 instance uniform, M1 safe).
	var node := Node3D.new()
	node.name = "OutdoorAutoWrap_%s" % iid
	var hkind := String(hspec.get("habitat_kind", "aquarium"))
	var is_aquatic := (hkind != "terrarium" and hkind != "cage")
	var wood_walnut := Color("#6E4B38")
	var wood_oak := Color("#B88552")
	var floor_col := Color("#E2D2AE") if is_aquatic else Color("#649658")
	var glass_col := Color(0.68, 0.90, 0.96, 0.24) if is_aquatic else Color(0.84, 0.94, 0.92, 0.22)

	node.add_child(_make_outdoor_std_box(Vector3(0.54, 0.052, 0.38), Vector3(0.0, 0.026, 0.0), wood_walnut))
	node.add_child(_make_outdoor_std_box(Vector3(0.50, 0.018, 0.34), Vector3(0.0, 0.060, 0.0), wood_oak))
	node.add_child(_make_outdoor_std_box(Vector3(0.46, 0.028, 0.30), Vector3(0.0, 0.080, 0.0), floor_col))
	for sx in [-0.252, 0.252]:
		for sz in [-0.172, 0.172]:
			node.add_child(_make_outdoor_std_box(Vector3(0.026, 0.33, 0.026), Vector3(sx, 0.235, sz), wood_walnut))
	node.add_child(_make_outdoor_std_box(Vector3(0.54, 0.032, 0.38), Vector3(0.0, 0.412, 0.0), wood_oak))
	if is_aquatic:
		var men := _make_outdoor_std_box(Vector3(0.47, 0.010, 0.31), Vector3(0.0, 0.368, 0.0), Color(0.54, 0.84, 0.92, 0.36), Vector3.ZERO, true, 0.12)
		men.name = "WaterMeniscus"
		node.add_child(men)
	var gf := _make_outdoor_std_box(Vector3(0.48, 0.31, 0.010), Vector3(0.0, 0.235, 0.172), glass_col, Vector3.ZERO, true, 0.14)
	gf.name = "GlassFront"
	node.add_child(gf)
	var gb := _make_outdoor_std_box(Vector3(0.48, 0.31, 0.010), Vector3(0.0, 0.235, -0.172), glass_col, Vector3.ZERO, true, 0.14)
	gb.name = "GlassBack"
	node.add_child(gb)
	var gl := _make_outdoor_std_box(Vector3(0.010, 0.31, 0.32), Vector3(-0.252, 0.235, 0.0), glass_col, Vector3.ZERO, true, 0.14)
	gl.name = "GlassLeft"
	node.add_child(gl)
	var gr := _make_outdoor_std_box(Vector3(0.010, 0.31, 0.32), Vector3(0.252, 0.235, 0.0), glass_col, Vector3.ZERO, true, 0.14)
	gr.name = "GlassRight"
	node.add_child(gr)

	var bounds := AABB(Vector3(-0.21, 0.10, -0.13), Vector3(0.42, 0.25, 0.26))
	var cb := Node3D.new()
	cb.name = "CritterBounds"
	cb.position = Vector3.ZERO
	cb.set_meta("bounds_aabb", bounds)
	cb.set_meta("bounds_center", bounds.get_center())
	cb.set_meta("bounds_size", bounds.size)
	cb.set_meta("habitat_kind", hkind)
	cb.set_meta("habitat_cap", 1)
	cb.set_meta("is_auto_wrap", true)
	node.add_child(cb)
	node.set_meta("critter_bounds", cb)
	node.set_meta("critter_bounds_aabb", bounds)
	node.set_meta("habitat_item_id", iid)
	node.set_meta("habitat_kind", hkind)
	node.set_meta("habitat_cap", 1)
	node.set_meta("is_auto_wrap", true)
	if not item_meta.is_empty():
		node.set_meta("habitat_source_meta", item_meta.duplicate(true))
	return node


static func _build_outdoor_habitat_scape_props(holder: Node3D, bounds: AABB, scape: Dictionary) -> void:
	var flora := String(scape.get("flora", "none")).strip_edges().to_lower()
	var hardscape := String(scape.get("hardscape", "none")).strip_edges().to_lower()
	if (flora.is_empty() or flora == "none") and (hardscape.is_empty() or hardscape == "none"):
		return
	var scape_root := Node3D.new()
	scape_root.name = "HabitatScapeProps"
	holder.add_child(scape_root)

	var c := bounds.get_center()
	var bx := bounds.size.x
	var by := bounds.size.y
	var bz := bounds.size.z
	var floor_y := bounds.position.y + 0.012

	match flora:
		"sea_wakame_kelp":
			var kh := clampf(by * 0.62, 0.08, 0.28)
			for i in range(3):
				var fx := c.x + (float(i) - 1.0) * bx * 0.24
				scape_root.add_child(_make_outdoor_std_box(
					Vector3(0.022, kh, 0.014),
					Vector3(fx, floor_y + kh * 0.5, c.z - bz * 0.22),
					Color("#4E8E62") if i != 1 else Color("#5EA672"),
					Vector3(0.0, 14.0 * float(i - 1), -6.0 * float(i - 1))
				))
		"sea_grapes":
			for i in range(4):
				var ang := float(i) * 1.55
				scape_root.add_child(_make_outdoor_std_sphere(
					clampf(minf(bx, by) * 0.14, 0.020, 0.042),
					Vector3(1.1, 0.9, 1.0),
					Vector3(c.x - bx * 0.22 + cos(ang) * 0.04, floor_y + 0.035 + float(i) * 0.016, c.z - bz * 0.14 + sin(ang) * 0.03),
					Color("#66B672")
				))
		"pond_lotus":
			var pad_r := clampf(minf(bx, bz) * 0.20, 0.045, 0.14)
			var top_y := bounds.position.y + by * 0.88
			scape_root.add_child(_make_outdoor_std_cyl(pad_r, pad_r, 0.012, Vector3(c.x - bx * 0.18, top_y, c.z + bz * 0.12), Color("#5A9454"), Vector3.ZERO, 10))
			scape_root.add_child(_make_outdoor_std_sphere(pad_r * 0.36, Vector3(1.1, 0.72, 1.1), Vector3(c.x - bx * 0.18, top_y + 0.024, c.z + bz * 0.12), Color("#F2B4C2")))
		"fern_moss":
			scape_root.add_child(_make_outdoor_std_sphere(clampf(minf(bx, bz) * 0.22, 0.04, 0.10), Vector3(1.3, 0.42, 1.1), Vector3(c.x - bx * 0.18, floor_y + 0.02, c.z - bz * 0.10), Color("#6AA85E")))
			scape_root.add_child(_make_outdoor_std_sphere(clampf(minf(bx, bz) * 0.18, 0.035, 0.08), Vector3(1.2, 0.45, 1.0), Vector3(c.x + bx * 0.20, floor_y + 0.018, c.z + bz * 0.08), Color("#7DB868")))
		"clover_tuft":
			for i in range(3):
				var tx := c.x + (float(i) - 1.0) * bx * 0.22
				scape_root.add_child(_make_outdoor_std_sphere(clampf(minf(bx, bz) * 0.12, 0.022, 0.048), Vector3(1.15, 0.65, 1.15), Vector3(tx, floor_y + 0.022, c.z + bz * 0.14), Color("#74B864")))

	match hardscape:
		"forage_driftwood":
			var dw_len := clampf(bx * 0.44, 0.12, 0.36)
			scape_root.add_child(_make_outdoor_std_cyl(0.016, 0.024, dw_len, Vector3(c.x + bx * 0.10, floor_y + dw_len * 0.24, c.z - bz * 0.12), Color("#8A6244"), Vector3(10.0, 18.0, 56.0), 7))
		"forage_river_pebble":
			for i in range(3):
				var px := c.x + (float(i) - 1.0) * bx * 0.18
				scape_root.add_child(_make_outdoor_std_sphere(clampf(minf(bx, bz) * 0.12, 0.022, 0.050), Vector3(1.3, 0.55, 1.0), Vector3(px, floor_y + 0.018, c.z + bz * 0.06 * float(i - 1)), Color("#ADA494") if i != 1 else Color("#C8BEA8")))
		"coral_arch":
			var ch := clampf(by * 0.52, 0.07, 0.20)
			scape_root.add_child(_make_outdoor_std_cyl(0.018, 0.026, ch, Vector3(c.x + bx * 0.16, floor_y + ch * 0.5, c.z - bz * 0.08), Color("#E48676"), Vector3(0.0, 0.0, 18.0), 7))
			scape_root.add_child(_make_outdoor_std_cyl(0.015, 0.022, ch * 0.82, Vector3(c.x + bx * 0.22, floor_y + ch * 0.45, c.z - bz * 0.06), Color("#EE9E8C"), Vector3(6.0, 0.0, -24.0), 7))
		"moss_stone":
			var sr := clampf(minf(bx, bz) * 0.18, 0.036, 0.085)
			scape_root.add_child(_make_outdoor_std_sphere(sr, Vector3(1.25, 0.72, 1.05), Vector3(c.x + bx * 0.14, floor_y + sr * 0.5, c.z - bz * 0.08), Color("#8E948A")))
			scape_root.add_child(_make_outdoor_std_sphere(sr * 0.78, Vector3(1.15, 0.36, 1.0), Vector3(c.x + bx * 0.14, floor_y + sr * 0.85, c.z - bz * 0.08), Color("#649A58")))
		"bamboo_hollow":
			var bh_len := clampf(bx * 0.40, 0.12, 0.32)
			scape_root.add_child(_make_outdoor_std_cyl(0.028, 0.030, bh_len, Vector3(c.x + bx * 0.08, floor_y + 0.032, c.z + bz * 0.08), Color("#86A65C"), Vector3(0.0, 18.0, 86.0), 8))


static func _apply_outdoor_habitat_scape_lighting(model: Node3D, lighting: String, cleanliness_pct: int) -> void:
	if model == null or not is_instance_valid(model):
		return
	var lt := lighting.strip_edges().to_lower()
	var glass_tint := Color(0.70, 0.90, 0.94, 0.24)
	var water_tint := Color(0.50, 0.82, 0.90, 0.38)
	match lt:
		"daylight_clear":
			glass_tint = Color(0.76, 0.94, 0.98, 0.22)
			water_tint = Color(0.56, 0.88, 0.96, 0.36)
		"moon_soft":
			glass_tint = Color(0.62, 0.74, 0.92, 0.26)
			water_tint = Color(0.46, 0.64, 0.86, 0.40)
		"off":
			glass_tint = Color(0.64, 0.72, 0.74, 0.25)
			water_tint = Color(0.48, 0.66, 0.70, 0.40)
	if cleanliness_pct < 50:
		var haze := clampf(float(50 - cleanliness_pct) / 30.0, 0.0, 1.0)
		glass_tint = glass_tint.lerp(Color(0.62, 0.76, 0.62, minf(0.38, glass_tint.a + 0.08)), haze * 0.45)
		water_tint = water_tint.lerp(Color(0.52, 0.72, 0.56, minf(0.52, water_tint.a + 0.08)), haze * 0.50)
	for ch in model.get_children():
		if not (ch is MeshInstance3D):
			continue
		var mi := ch as MeshInstance3D
		var nm := String(mi.name)
		if nm.begins_with("Glass") and mi.material_override is StandardMaterial3D:
			var gm := (mi.material_override as StandardMaterial3D).duplicate() as StandardMaterial3D
			gm.albedo_color = glass_tint
			mi.material_override = gm
		elif (nm == "WaterMeniscus" or nm == "KoiWaterSurface") and mi.material_override is StandardMaterial3D:
			var wm := (mi.material_override as StandardMaterial3D).duplicate() as StandardMaterial3D
			wm.albedo_color = water_tint
			mi.material_override = wm


func _populate_outdoor_habitat(root: Node3D, model: Node3D, iid: String, var_s: String, p_meta: Dictionary) -> bool:
	## G5 Populates outdoor koi basins, cages/coolers, enclosures, and single outdoor critters inside CritterBounds.
	if root == null or model == null:
		return false
	var hspec := IsleHabitatsScript.get_habitat_spec(iid, db)
	if not bool(hspec.get("is_habitat", false)):
		return false
	var hmeta := IsleHabitatsScript.init_habitat_meta(iid, p_meta, db)
	var cb := model.get_node_or_null("CritterBounds") as Node3D
	var bounds := IsleItemModelForgeScript.get_habitat_critter_bounds(model if cb != null else iid)
	if cb == null:
		cb = Node3D.new()
		cb.name = "CritterBounds"
		cb.position = Vector3.ZERO
		cb.set_meta("bounds_aabb", bounds)
		cb.set_meta("bounds_center", bounds.get_center())
		cb.set_meta("bounds_size", bounds.size)
		cb.set_meta("habitat_kind", String(hmeta.get("habitat_kind", hspec.get("habitat_kind", "aquarium"))))
		cb.set_meta("habitat_cap", int(hmeta.get("habitat_cap", hspec.get("habitat_cap", 2))))
		model.add_child(cb)
		model.set_meta("critter_bounds", cb)
		model.set_meta("critter_bounds_aabb", bounds)

	var live_holder := Node3D.new()
	live_holder.name = "HabitatLiveContents"
	cb.add_child(live_holder)

	var scape: Dictionary = (hmeta.get("scape", {}) as Dictionary) if (hmeta.get("scape") is Dictionary) else {}
	var activity_pct := clampi(int(hmeta.get("activity_pct", 100)), 25, 100)
	var cleanliness_pct := clampi(int(hmeta.get("cleanliness_pct", 100)), 20, 100)
	var light_mode := String(scape.get("lighting", "warm_amber")).strip_edges().to_lower()
	_build_outdoor_habitat_scape_props(live_holder, bounds, scape)
	_apply_outdoor_habitat_scape_lighting(model, light_mode, cleanliness_pct)

	var occupants: Array = (hmeta.get("occupants", []) as Array).duplicate(true) if (hmeta.get("occupants") is Array) else []
	if occupants.is_empty() and bool(hspec.get("is_auto_wrap", false)):
		occupants.append({"id": iid, "variant": var_s, "meta": p_meta.duplicate(true)})

	var fish_sprites: Array[Sprite3D] = []
	var sea_entries: Array[Dictionary] = []
	var bug_entries: Array[Dictionary] = []
	var occ_count := occupants.size()
	var center := bounds.get_center()

	for occ_i in range(occ_count):
		var occ_v: Variant = occupants[occ_i]
		if not (occ_v is Dictionary):
			continue
		var occ := occ_v as Dictionary
		var cid := String(occ.get("id", "")).strip_edges()
		if cid.is_empty():
			continue
		var cvar := String(occ.get("variant", ""))
		var cmeta: Dictionary = (occ.get("meta", {}) as Dictionary) if (occ.get("meta") is Dictionary) else {}
		var ccat := db.get_item_category(cid) if (db != null and db.has_item(cid)) else ""
		if ccat.is_empty():
			if cid.begins_with("fish_"):
				ccat = "fish"
			elif cid.begins_with("bug_"):
				ccat = "bug"
			elif cid.begins_with("sea_"):
				ccat = "sea"

		var slot_u := (float(occ_i) + 0.5) / float(maxi(1, occ_count)) - 0.5
		var spread_x := center.x + slot_u * bounds.size.x * 0.62
		var spread_z := center.z + (0.18 if (occ_i % 2 == 0) else -0.18) * bounds.size.z

		if ccat == "fish":
			var fsp := CritterSpriteForgeScript.build_tank_fish_sprite(cid, db, bounds, cvar, cmeta, occ_i)
			live_holder.add_child(fsp)
			fish_sprites.append(fsp)
		elif ccat == "sea":
			var sdef := db.get_sea_creature(cid) if db != null else {}
			var s3d := IsleCritterSea3DScript.build_sea_node(cid, sdef, catalog, false, false)
			if s3d != null:
				var anim_k := String(s3d.get_meta("sea_anim_kind", "benthic"))
				var swim_sea := anim_k in ["jellyfish", "dumbo", "firefly_squid", "nautilus", "octopus"]
				var fit_s := clampf(minf(bounds.size.x * 0.44, bounds.size.y * 0.72), 0.18, 0.48)
				s3d.scale = Vector3.ONE * fit_s
				var sy := (center.y + bounds.size.y * 0.08) if swim_sea else (bounds.position.y + 0.015)
				s3d.position = Vector3(spread_x, sy, spread_z)
				s3d.rotation_degrees.y = float((occ_i * 73) % 360)
				live_holder.add_child(s3d)
				sea_entries.append({
					"node": s3d,
					"phase": float(occ_i) * 1.43,
					"swim": swim_sea,
					"idx": occ_i,
				})
		elif ccat == "bug":
			var bdef := db.get_bug(cid) if db != null else {}
			var b3d := IsleCritterBug3D.build_bug_node(cid, bdef, catalog, false, false)
			if b3d != null:
				var b_kind := String(b3d.get_meta("critter_kind", "beetle"))
				var is_fly := b_kind in ["butterfly", "dragonfly", "bee", "firefly"]
				var fit_b := clampf(minf(bounds.size.x * 0.46, bounds.size.y * 0.68), 0.22, 0.48)
				b3d.scale = Vector3.ONE * fit_b
				var by_p := (center.y + bounds.size.y * 0.14) if is_fly else (bounds.position.y + 0.025)
				b3d.position = Vector3(spread_x, by_p, spread_z)
				b3d.rotation_degrees.y = float((occ_i * 67) % 360)
				live_holder.add_child(b3d)
				bug_entries.append({
					"node": b3d,
					"phase": float(occ_i) * 1.61,
					"is_fly": is_fly,
					"idx": occ_i,
				})

	root.set_meta("habitat_populated", true)
	root.set_meta("habitat_occupant_count", occ_count)
	root.set_meta("habitat_activity_pct", activity_pct)
	root.set_meta("_outdoor_habitat_anim", {
		"node": root,
		"bounds": bounds,
		"fish_sprites": fish_sprites,
		"sea_entries": sea_entries,
		"bug_entries": bug_entries,
		"activity_pct": activity_pct,
	})
	return true


func _attach_picnic_basket_dishes(root: Node3D, p: Dictionary) -> void:
	## G6 Outdoor Picnic Basket: renders up to 2 served dish models (IsleFoodEcology.get_picnic_dishes) beside the basket.
	var dishes := IsleFoodEcologyScript.get_picnic_dishes(p)
	if dishes.is_empty():
		return
	var holder := Node3D.new()
	holder.name = "PicnicServedDishes"
	root.add_child(holder)

	# Cozy folded gingham picnic cloth beside/in front of the basket so dishes ground naturally on grass/sand!
	holder.add_child(_make_outdoor_std_box(Vector3(0.88, 0.022, 0.46), Vector3(0.0, 0.011, 0.46), Color("#F6EFE0")))
	holder.add_child(_make_outdoor_std_box(Vector3(0.80, 0.026, 0.08), Vector3(0.0, 0.013, 0.46), Color("#E47868")))
	holder.add_child(_make_outdoor_std_box(Vector3(0.08, 0.026, 0.40), Vector3(-0.22, 0.013, 0.46), Color("#E47868")))
	holder.add_child(_make_outdoor_std_box(Vector3(0.08, 0.026, 0.40), Vector3(0.22, 0.013, 0.46), Color("#E47868")))

	var lim := mini(IsleFoodEcologyScript.PICNIC_BASKET_MAX_DISHES, dishes.size())
	var offsets: Array[Vector3] = [Vector3(0.0, 0.026, 0.46)] if lim == 1 else [Vector3(-0.22, 0.026, 0.46), Vector3(0.22, 0.026, 0.44)]
	for di in range(lim):
		var dd := dishes[di]
		var dish_id := String(dd.get("id", "")).strip_edges()
		if dish_id.is_empty():
			continue
		var dish_var := String(dd.get("variant", ""))
		var dish_meta: Dictionary = (dd.get("meta", {}) as Dictionary) if (dd.get("meta") is Dictionary) else {}
		var dnode := IsleItemModelForgeScript.build_item_model(dish_id, db, catalog, dish_var, dish_meta, false)
		if dnode == null:
			continue
		dnode.name = "PicnicDish_%d_%s" % [di, dish_id]
		dnode.position = offsets[di]
		dnode.scale = Vector3.ONE * 0.88
		dnode.rotation_degrees.y = -12.0 if di == 0 else 16.0
		holder.add_child(dnode)
	root.set_meta("picnic_dish_count", lim)


func _attach_lake_creel_buoy_cue(root: Node3D, model: Node3D, p_meta: Dictionary, cx: int, cz: int) -> void:
	## G7 Lake Creel buoy float cue (subtle calm drift when armed, lively ready-to-collect bob + ripple cue when ready!).
	var c_state := String(p_meta.get("creel_state", "armed")).strip_edges().to_lower()
	var is_ready := (c_state == "ready")
	var buoy_dir := Vector3(0.32, 0.0, 0.24)
	if tile_map != null:
		for d in _DIRS_4:
			var nx := cx + d.x
			var nz := cz + d.y
			if tile_map.in_bounds(nx, nz) and tile_map.is_water_cell(nx, nz):
				buoy_dir = Vector3(float(d.x) * 0.56, 0.0, float(d.y) * 0.56).rotated(Vector3.UP, -root.rotation.y)
				break

	var buoy := Node3D.new()
	buoy.name = "CreelBuoyCue"
	var base_y := 0.26 if is_ready else 0.22
	buoy.position = Vector3(buoy_dir.x, base_y, buoy_dir.z)
	root.add_child(buoy)

	# Painted red-coral & cream cedar fishing float cork + hemp cord tether
	buoy.add_child(_make_outdoor_std_cyl(0.068, 0.056, 0.11, Vector3(0.0, 0.0, 0.0), Color("#F6EFE0"), Vector3.ZERO, 10))
	buoy.add_child(_make_outdoor_std_cyl(0.056, 0.068, 0.09, Vector3(0.0, 0.09, 0.0), Color("#E66E5A"), Vector3.ZERO, 10))
	buoy.add_child(_make_outdoor_std_cyl(0.014, 0.014, 0.16, Vector3(0.0, 0.18, 0.0), Color("#C99A5B"), Vector3.ZERO, 6))
	if is_ready:
		# Warm golden ready-to-collect float tip + soft translucent water ripple ring (0 OmniLights, 0 pure black!)
		buoy.add_child(_make_outdoor_std_sphere(0.044, Vector3.ONE, Vector3(0.0, 0.27, 0.0), Color("#F6CE5A")))
		var rip := _make_outdoor_std_cyl(0.24, 0.24, 0.010, Vector3(0.0, -base_y + 0.03, 0.0), Color(0.86, 0.96, 0.98, 0.44), Vector3.ZERO, 14, true, 0.18)
		rip.name = "CreelReadyRipple"
		buoy.add_child(rip)

	root.set_meta("creel_state", c_state)
	root.set_meta("_outdoor_creel_anim", {
		"model": model,
		"buoy": buoy,
		"buoy_base_y": base_y,
		"ready": is_ready,
		"phase": float((cx * 29 + cz * 43) % 628) * 0.01,
	})


static func _parse_landmark_cell(raw: Variant) -> Vector2i:
	if raw is Vector2i:
		return raw as Vector2i
	if raw is Array and (raw as Array).size() >= 2:
		return Vector2i(int((raw as Array)[0]), int((raw as Array)[1]))
	return Vector2i(-1, -1)


func _maybe_spawn_tour_snorkel_rack_landmark() -> void:
	## G7 Ocean tour dock loaner snorkel rack fallback when landmarks.snorkel_rack_cell is present without a placement.
	if tile_map == null or _landmarks_root == null or tile_map.is_lake():
		return
	var rc := _parse_landmark_cell(tile_map.landmarks.get("snorkel_rack_cell", Vector2i(-1, -1)))
	if rc.x < 0 or not tile_map.in_bounds(rc.x, rc.y):
		return
	# If isle_tour_island_gen already added a live `tour_snorkel_rack` placement, avoid duplicating it!
	for pv in tile_map.placements.values():
		if pv is Dictionary:
			var pd := pv as Dictionary
			if String(pd.get("item_id", "")) == "tour_snorkel_rack" and int(pd.get("cx", -1)) == rc.x and int(pd.get("cz", -1)) == rc.y:
				return
	var holder := Node3D.new()
	holder.name = "TourSnorkelRackLandmark"
	var wp := tile_map.cell_center_world(rc.x, rc.y)
	holder.position = Vector3(wp.x, tile_map.world_surface_y(wp.x, wp.z), wp.z)
	holder.set_meta("tour_snorkel_rack", true)
	var rack := IsleItemModelForgeScript.build_item_model("tour_snorkel_rack", db, catalog)
	rack.scale = Vector3.ONE * WORLD_OUTDOOR_FURN_SCALE
	holder.add_child(rack)
	_landmarks_root.add_child(holder)
	_attach_model_solid_collider(holder, rack, "TourSnorkelRackSolid", 0.06, 1.80, 0.30)


func sync_tour_crate_visual(mystery_tour: Variant = null) -> Node3D:
	## G7 Renders Partner's weathered cedar expedition tour_crate beside landmarks.partner_cell during mystery tours.
	if tile_map == null or _landmarks_root == null:
		return null
	var on_tour := _last_is_tour_island or (mystery_tour != null and bool(mystery_tour.get("is_active")))
	if not on_tour:
		if _tour_crate_node != null and is_instance_valid(_tour_crate_node):
			_tour_crate_node.queue_free()
		_tour_crate_node = null
		_tour_crate_world_pos = Vector3.INF
		_tour_crate_last_sig = ""
		return null

	var crate_cell := Vector2i(-1, -1)
	if mystery_tour != null and mystery_tour.has_method("get_tour_crate_cell"):
		crate_cell = mystery_tour.call("get_tour_crate_cell") as Vector2i
	if crate_cell.x < 0:
		crate_cell = _parse_landmark_cell(tile_map.landmarks.get("tour_crate_cell", tile_map.landmarks.get("partner_cell", Vector2i(-1, -1))))
	if crate_cell.x < 0 or not tile_map.in_bounds(crate_cell.x, crate_cell.y):
		return null

	var item_cnt := 0
	if mystery_tour != null and mystery_tour.has_method("get_tour_crate_count"):
		item_cnt = clampi(int(mystery_tour.call("get_tour_crate_count")), 0, 12)
	var fill_tier := 0 if item_cnt <= 0 else (1 if item_cnt <= 4 else (2 if item_cnt <= 8 else 3))
	var sig := "%d|%d|%d|%d" % [tile_map.get_instance_id(), crate_cell.x, crate_cell.y, fill_tier]
	if sig == _tour_crate_last_sig and _tour_crate_node != null and is_instance_valid(_tour_crate_node):
		return _tour_crate_node
	_tour_crate_last_sig = sig

	if _tour_crate_node != null and is_instance_valid(_tour_crate_node):
		_tour_crate_node.queue_free()
		_tour_crate_node = null

	var base_w := tile_map.cell_center_world(crate_cell.x, crate_cell.y)
	var cx_w := base_w.x - 0.82
	var cz_w := base_w.z + 0.34
	var cy_w := tile_map.world_surface_y(cx_w, cz_w)

	var crate := Node3D.new()
	crate.name = "PartnerTourCrate"
	crate.position = Vector3(cx_w, cy_w, cz_w)
	crate.rotation_degrees.y = 14.0
	crate.set_meta("tour_crate", true)
	crate.set_meta("tour_crate_count", item_cnt)
	crate.set_meta("tour_crate_cell", crate_cell)
	_landmarks_root.add_child(crate)

	# Weathered cedar expedition cargo crate with corner ribs, brass clasps & folded canvas lid
	var cedar_main := Color("#B88450")
	var cedar_dark := Color("#7E5434")
	var cedar_hi := Color("#D2A06A")
	var brass_c := Color("#DFB858")
	var canvas_c := Color("#F2E8D4")
	crate.add_child(_make_outdoor_std_box(Vector3(0.86, 0.07, 0.62), Vector3(0.0, 0.035, 0.0), cedar_dark))
	crate.add_child(_make_outdoor_std_box(Vector3(0.82, 0.44, 0.58), Vector3(0.0, 0.29, 0.0), cedar_main))
	for sy in [0.16, 0.30, 0.44]:
		crate.add_child(_make_outdoor_std_box(Vector3(0.85, 0.045, 0.61), Vector3(0.0, sy, 0.0), cedar_hi))
	for sx in [-0.39, 0.39]:
		for sz in [-0.27, 0.27]:
			crate.add_child(_make_outdoor_std_box(Vector3(0.08, 0.50, 0.08), Vector3(sx, 0.28, sz), cedar_dark))
	# Brass corner bands & front expedition label plate
	crate.add_child(_make_outdoor_std_box(Vector3(0.86, 0.055, 0.62), Vector3(0.0, 0.52, 0.0), cedar_dark))
	crate.add_child(_make_outdoor_std_box(Vector3(0.24, 0.14, 0.025), Vector3(0.0, 0.30, 0.305), canvas_c))
	for lx in [-0.24, 0.24]:
		crate.add_child(_make_outdoor_std_box(Vector3(0.07, 0.11, 0.035), Vector3(lx, 0.48, 0.305), brass_c))

	# Stacked canvas/twine expedition supply parcels reflecting crate fill (0..3 tiers)
	if fill_tier >= 1:
		crate.add_child(_make_outdoor_std_box(Vector3(0.32, 0.18, 0.26), Vector3(-0.16, 0.62, -0.02), canvas_c, Vector3(0.0, 8.0, 0.0)))
		crate.add_child(_make_outdoor_std_box(Vector3(0.34, 0.04, 0.05), Vector3(-0.16, 0.62, -0.02), Color("#C9904C"), Vector3(0.0, 8.0, 0.0)))
	if fill_tier >= 2:
		crate.add_child(_make_outdoor_std_box(Vector3(0.28, 0.16, 0.24), Vector3(0.18, 0.61, 0.04), Color("#7FA886"), Vector3(0.0, -14.0, 0.0)))
	if fill_tier >= 3:
		crate.add_child(_make_outdoor_std_box(Vector3(0.26, 0.15, 0.22), Vector3(0.02, 0.78, -0.04), Color("#E6866A"), Vector3(0.0, 12.0, 0.0)))

	_add_solid_box_collider(crate, "PartnerTourCrateSolid", Vector3(0.88, 0.64, 0.64), Vector3(0.0, 0.32, 0.0))
	_tour_crate_node = crate
	_tour_crate_world_pos = crate.position
	return crate


func _clear_low_tide_rock_pools() -> void:
	for rpn in _rock_pool_nodes:
		if rpn != null and is_instance_valid(rpn):
			if rpn.get_parent() != null:
				rpn.get_parent().remove_child(rpn)
			rpn.queue_free()
	_rock_pool_nodes.clear()
	_rock_pool_cells.clear()
	_rock_pool_sig = ""


func sync_low_tide_rock_pools(tide_level: float, world_seed: int = 101, day_key: int = 0, explicit_cells: Array = []) -> int:
	## G8 Renders up to 2 subtle translucent coastal rock pools during Ocean low tide (0 on Lake / non-low tide, 0 pure black, 0 instance uniform).
	if tile_map == null or tile_map.is_lake() or tide_level > IsleTerrainChunksScript.LOW_TIDE_POOL_THRESHOLD:
		_clear_low_tide_rock_pools()
		return 0

	var cells: Array[Vector2i] = []
	if not explicit_cells.is_empty():
		for cv in explicit_cells:
			if cells.size() >= IsleTerrainChunksScript.MAX_LOW_TIDE_ROCK_POOLS:
				break
			var pc := _parse_landmark_cell(cv)
			if pc.x >= 0 and tile_map.in_bounds(pc.x, pc.y) and not cells.has(pc):
				cells.append(pc)
	else:
		cells = IsleTerrainChunksScript.find_low_tide_rock_pool_cells(tile_map, tide_level, world_seed, day_key)

	if cells.is_empty():
		_clear_low_tide_rock_pools()
		return 0

	var sig_parts := PackedStringArray([str(tile_map.get_instance_id())])
	for c in cells:
		sig_parts.append("%d,%d" % [c.x, c.y])
	var new_sig := "|".join(sig_parts)
	if new_sig == _rock_pool_sig and _rock_pool_nodes.size() == cells.size():
		return _rock_pool_nodes.size()

	_clear_low_tide_rock_pools()
	_rock_pool_sig = new_sig
	_rock_pool_cells = cells.duplicate()

	if _rock_pools_root == null or not is_instance_valid(_rock_pools_root):
		_rock_pools_root = Node3D.new()
		_rock_pools_root.name = "IsleLowTideRockPools"
		add_child(_rock_pools_root)

	for pi in range(cells.size()):
		var cell := cells[pi]
		var wp := tile_map.cell_center_world(cell.x, cell.y)
		var wy := tile_map.world_surface_y(wp.x, wp.z)
		var pool := Node3D.new()
		pool.name = "LowTideRockPool_%d" % pi
		pool.position = Vector3(wp.x, wy + 0.015, wp.z)
		pool.set_meta("rock_pool_cell", cell)
		_rock_pools_root.add_child(pool)

		# Recessed dark-slate pebble basin floor (warm muted coastal slate — ZERO pure black!)
		var basin := _make_outdoor_std_cyl(0.62, 0.66, 0.036, Vector3(0.0, 0.018, 0.0), Color("#5E7074"), Vector3.ZERO, 14)
		basin.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		pool.add_child(basin)

		# Irregular ring of smooth coastal tide-worn cobbles framing the intertidal pool
		var stone_cols: Array[Color] = [Color("#868C8A"), Color("#9CA098"), Color("#727B7D")]
		var seed_p := absi(cell.x * 97 + cell.y * 53 + pi * 19)
		for ri in range(7):
			var ang := float(ri) * TAU / 7.0 + float(seed_p % 17) * 0.08
			var rad_r := 0.64 + float((seed_p + ri * 7) % 5) * 0.028
			var st_rad := 0.14 + float((seed_p + ri * 11) % 4) * 0.025
			var cobble := _make_outdoor_std_sphere(
				st_rad,
				Vector3(1.25, 0.44, 1.05),
				Vector3(cos(ang) * rad_r, 0.045, sin(ang) * rad_r),
				stone_cols[ri % stone_cols.size()]
			)
			cobble.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			pool.add_child(cobble)

		# Tiny intertidal tidepool accents (blush sea-anemone fleck & kelp tuft beneath water)
		var anem := _make_outdoor_std_sphere(0.068, Vector3(1.1, 0.52, 1.1), Vector3(-0.18, 0.042, 0.12), Color("#E48676"))
		anem.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		pool.add_child(anem)
		var kelp_f := _make_outdoor_std_sphere(0.060, Vector3(1.3, 0.42, 0.9), Vector3(0.20, 0.040, -0.14), Color("#6AA67A"))
		kelp_f.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		pool.add_child(kelp_f)

		# Subtle translucent turquoise tidal water disc + soft seafoam shimmer rim (TRANSPARENCY_ALPHA, 0 instance uniform)
		var water := _make_outdoor_std_cyl(0.60, 0.60, 0.018, Vector3(0.0, 0.056, 0.0), Color(0.46, 0.80, 0.88, 0.44), Vector3.ZERO, 16, true, 0.14)
		water.name = "RockPoolWater"
		pool.add_child(water)
		var foam := _make_outdoor_std_cyl(0.54, 0.54, 0.008, Vector3(0.04, 0.068, -0.04), Color(0.92, 0.96, 0.96, 0.34), Vector3.ZERO, 14, true, 0.22)
		foam.name = "RockPoolFoamSheen"
		pool.add_child(foam)
		_rock_pool_nodes.append(pool)
	return _rock_pool_nodes.size()


func get_low_tide_rock_pool_cells() -> Array[Vector2i]:
	return _rock_pool_cells.duplicate()


static func _sanitize_easel_image(src: Image) -> Image:
	## Enforces M1 pure_black_floor >= (35, 25, 24) on custom pattern images displayed on the Plaza Easel.
	if src == null or src.is_empty():
		return null
	var img := src.duplicate() as Image
	if img.get_format() != Image.FORMAT_RGBA8:
		img.convert(Image.FORMAT_RGBA8)
	var raw: PackedByteArray = img.get_data()
	var total := raw.size()
	var bi := 0
	while bi + 3 < total:
		if raw[bi + 3] > 0:
			if raw[bi] < 35:
				raw[bi] = 35
			if raw[bi + 1] < 25:
				raw[bi + 1] = 25
			if raw[bi + 2] < 24:
				raw[bi + 2] = 24
		bi += 4
	return Image.create_from_data(img.get_width(), img.get_height(), false, Image.FORMAT_RGBA8, raw)


func _clear_plaza_easel() -> void:
	if _plaza_easel_blocked_map != null and _plaza_easel_blocked_map.has_method("clear_runtime_blocked_cell"):
		_plaza_easel_blocked_map.clear_runtime_blocked_cell("plaza_easel")
	_plaza_easel_blocked_map = null
	if _plaza_easel_node != null and is_instance_valid(_plaza_easel_node):
		if _plaza_easel_node.get_parent() != null:
			_plaza_easel_node.get_parent().remove_child(_plaza_easel_node)
		_plaza_easel_node.queue_free()
	_plaza_easel_node = null
	_plaza_easel_sig = ""
	_plaza_easel_info = {"active": false, "slot_id": "plaza_easel"}


func _resolve_plaza_easel_cell() -> Vector2i:
	if tile_map == null or not tile_map.landmarks.has("plaza_origin"):
		return Vector2i(-1, -1)
	var po := tile_map.get_plaza_origin()
	# Flank the west/east sides of the 6x5 plaza; NEVER occupy the south center gateway (po.x+2..3, po.y+4) or cabin apron!
	var cands: Array[Vector2i] = [
		Vector2i(po.x - 1, po.y + 2),
		Vector2i(po.x - 1, po.y + 3),
		Vector2i(po.x + 6, po.y + 2),
		Vector2i(po.x + 6, po.y + 3),
		Vector2i(po.x - 1, po.y + 1),
		Vector2i(po.x + 6, po.y + 1),
	]
	var fallback_non_blocking := Vector2i(-1, -1)
	for cand in cands:
		if not tile_map.in_bounds(cand.x, cand.y):
			continue
		if tile_map.is_water_cell(cand.x, cand.y) or tile_map.is_bridge_cell(cand.x, cand.y):
			continue
		if tile_map.is_boundary_ridge(cand.x, cand.y) or tile_map.is_gatehouse_cell(cand.x, cand.y):
			continue
		if tile_map.is_plaza_landmark_cell(cand.x, cand.y) or tile_map.is_plaza_curb_clearance_cell(cand.x, cand.y):
			continue
		if tile_map.is_building_doorway_or_apron_cell(cand.x, cand.y):
			continue
		if not tile_map.get_ramp_at(cand.x, cand.y).is_empty():
			continue
		if not tile_map.get_placement_at(cand.x, cand.y).is_empty():
			continue
		if tile_map.get_any_placement_at(cand.x, cand.y).is_empty():
			return cand
		if fallback_non_blocking.x < 0:
			fallback_non_blocking = cand
	return fallback_non_blocking


func sync_plaza_easel(ugc_registry: Variant, designs: Variant) -> Dictionary:
	## G10 Outdoor Community Plaza Easel: displays ugc_registry.get_exhibition_slot("plaza_easel") pattern via IsleDesigns.
	if ugc_registry != null:
		_ugc_registry_ref = ugc_registry
	if designs != null:
		_designs_ref = designs
	if tile_map == null or _last_is_tour_island:
		_clear_plaza_easel()
		return _plaza_easel_info

	var slot_d: Dictionary = {}
	if ugc_registry != null and ugc_registry.has_method("get_exhibition_slot"):
		var got_v: Variant = ugc_registry.call("get_exhibition_slot", "plaza_easel")
		if got_v is Dictionary:
			slot_d = got_v as Dictionary

	var design_id := ""
	var design_rev := 0
	var placard_title := ""
	var placard_note := ""
	if not slot_d.is_empty() and String(slot_d.get("kind", "")) == "design":
		design_id = String(slot_d.get("design_id", "")).strip_edges()
		placard_title = String(slot_d.get("placard_title", ""))
		placard_note = String(slot_d.get("placard_note", ""))
		if not design_id.is_empty() and designs != null and designs.has_method("get_slot_by_id"):
			var dslot: Dictionary = designs.call("get_slot_by_id", design_id) as Dictionary
			if not dslot.is_empty():
				design_rev = int(dslot.get("rev", 1))
			else:
				design_id = ""

	var cell := _resolve_plaza_easel_cell()
	if cell.x < 0 or not tile_map.in_bounds(cell.x, cell.y):
		_clear_plaza_easel()
		return _plaza_easel_info
	var wp := tile_map.cell_center_world(cell.x, cell.y)
	var wy := tile_map.world_surface_y(wp.x, wp.z)
	var world_pos := Vector3(wp.x, wy, wp.z)

	var new_sig := "%d|%d|%d,%d|%s|%d|%s" % [tile_map.get_instance_id(), tile_map.reset_epoch, cell.x, cell.y, design_id, design_rev, placard_title]
	if new_sig == _plaza_easel_sig and _plaza_easel_node != null and is_instance_valid(_plaza_easel_node):
		if _plaza_easel_blocked_map != tile_map and _plaza_easel_blocked_map != null and _plaza_easel_blocked_map.has_method("clear_runtime_blocked_cell"):
			_plaza_easel_blocked_map.clear_runtime_blocked_cell("plaza_easel")
		tile_map.set_runtime_blocked_cell("plaza_easel", cell)
		_plaza_easel_blocked_map = tile_map
		_plaza_easel_node.visible = true
		return _plaza_easel_info

	if _plaza_easel_blocked_map != tile_map and _plaza_easel_blocked_map != null and _plaza_easel_blocked_map.has_method("clear_runtime_blocked_cell"):
		_plaza_easel_blocked_map.clear_runtime_blocked_cell("plaza_easel")
	tile_map.set_runtime_blocked_cell("plaza_easel", cell)
	_plaza_easel_blocked_map = tile_map
	_plaza_easel_sig = new_sig
	if _plaza_easel_node != null and is_instance_valid(_plaza_easel_node):
		if _plaza_easel_node.get_parent() != null:
			_plaza_easel_node.get_parent().remove_child(_plaza_easel_node)
		_plaza_easel_node.queue_free()
		_plaza_easel_node = null

	var parent_n := _events_root if (_events_root != null and is_instance_valid(_events_root)) else self
	var easel := Node3D.new()
	easel.name = "PlazaCommunityEasel"
	easel.position = world_pos
	easel.rotation_degrees.y = 14.0
	easel.set_meta("exhibit_slot_id", "plaza_easel")
	easel.set_meta("exhibit_design_id", design_id)
	easel.set_meta("exhibit_placard_title", placard_title)
	easel.set_meta("exhibit_placard_note", placard_note)
	parent_n.add_child(easel)

	# Cedar A-frame community gallery easel (grounded at y=0, tilted -14 deg for crisp isometric display!)
	var wood_cedar := Color("#A87444")
	var wood_dark := Color("#744E32")
	var wood_oak := Color("#C99A60")
	var brass_c := Color("#DFB858")
	var linen_c := Color("#F6EFE0")

	# Two front splayed A-frame legs + rear hinged tripod leg + horizontal shelf ledge & top clamp
	easel.add_child(_make_outdoor_std_box(Vector3(0.085, 1.56, 0.085), Vector3(-0.34, 0.76, 0.04), wood_cedar, Vector3(-11.0, 0.0, -7.5)))
	easel.add_child(_make_outdoor_std_box(Vector3(0.085, 1.56, 0.085), Vector3(0.34, 0.76, 0.04), wood_cedar, Vector3(-11.0, 0.0, 7.5)))
	easel.add_child(_make_outdoor_std_box(Vector3(0.080, 1.48, 0.080), Vector3(0.0, 0.70, -0.34), wood_dark, Vector3(24.0, 0.0, 0.0)))
	easel.add_child(_make_outdoor_std_box(Vector3(0.86, 0.075, 0.14), Vector3(0.0, 0.62, 0.12), wood_oak, Vector3(-12.0, 0.0, 0.0)))
	easel.add_child(_make_outdoor_std_box(Vector3(0.26, 0.075, 0.12), Vector3(0.0, 1.54, -0.06), wood_dark, Vector3(-12.0, 0.0, 0.0)))
	easel.add_child(_make_outdoor_std_box(Vector3(0.30, 0.095, 0.028), Vector3(0.0, 0.61, 0.195), brass_c, Vector3(-12.0, 0.0, 0.0)))

	# Canvas oak backing frame tilted -14 deg back + UV-mapped QuadMesh ("EaselCanvasQuad") displaying IsleDesigns pattern!
	var tilt_deg := -14.0
	var tilt_b := Basis.from_euler(Vector3(deg_to_rad(tilt_deg), 0.0, 0.0))
	var board_c := Vector3(0.0, 1.09, 0.035)
	var board_rot := Vector3(tilt_deg, 0.0, 0.0)
	easel.add_child(_make_outdoor_std_box(Vector3(0.96, 0.96, 0.045), board_c, wood_oak, board_rot))
	easel.add_child(_make_outdoor_std_box(Vector3(0.88, 0.88, 0.020), board_c + tilt_b * Vector3(0.0, 0.0, 0.024), linen_c, board_rot))

	var quad := MeshInstance3D.new()
	quad.name = "EaselCanvasQuad"
	var qm := QuadMesh.new()
	qm.size = Vector2(0.82, 0.82)
	quad.mesh = qm
	quad.position = board_c + tilt_b * Vector3(0.0, 0.0, 0.042)
	quad.rotation_degrees = board_rot
	quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var cmat := StandardMaterial3D.new()
	cmat.roughness = 0.86
	cmat.metallic = 0.0
	cmat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	cmat.cull_mode = BaseMaterial3D.CULL_BACK
	cmat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	var applied_tex := false
	if not design_id.is_empty() and designs != null and designs.has_method("build_texture_image"):
		var raw_img: Image = designs.call("build_texture_image", design_id) as Image
		var clean_img := _sanitize_easel_image(raw_img)
		if clean_img != null and not clean_img.is_empty():
			cmat.albedo_texture = ImageTexture.create_from_image(clean_img)
			cmat.albedo_color = Color("#FAF6EC")
			applied_tex = true
	if not applied_tex:
		cmat.albedo_color = Color("#F5EDDC")
	quad.material_override = cmat
	easel.add_child(quad)
	easel.set_meta("easel_canvas_quad", quad)
	easel.set_meta("easel_has_design", applied_tex)

	_add_solid_box_collider(easel, "PlazaEaselSolid", Vector3(0.96, 1.56, 0.68), Vector3(0.0, 0.78, -0.04))
	_plaza_easel_node = easel
	_plaza_easel_info = {
		"active": true,
		"slot_id": "plaza_easel",
		"cell": cell,
		"world_pos": world_pos,
		"design_id": design_id,
		"has_design": applied_tex,
		"placard_title": placard_title,
		"placard_note": placard_note,
	}
	return _plaza_easel_info


func get_plaza_easel_info() -> Dictionary:
	return _plaza_easel_info.duplicate(true)
