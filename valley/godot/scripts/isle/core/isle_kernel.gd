extends Node
class_name IsleKernel
## Composition root for MaiValley dual-resident world (formal default runtime).
## Orchestrates L1-L7 Isle services, atomic IsleSession persistence, procedural 3D landmarks/NPCs,
## onboarding, autonomous living, external resident gateway, and IsleUiRoot.

const Seating = preload("res://scripts/isle/world/isle_seating.gd")
const IsleRngScript = preload("res://scripts/isle/core/isle_rng.gd")
const IsleEventBusScript = preload("res://scripts/isle/core/isle_event_bus.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleSaveScript = preload("res://scripts/isle/core/isle_save.gd")
const IsleSessionScript = preload("res://scripts/isle/core/isle_session.gd")
const IsleClockScript = preload("res://scripts/isle/world/isle_clock.gd")
const IsleDayRolloverScript = preload("res://scripts/isle/world/isle_day_rollover.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleIslandGenScript = preload("res://scripts/isle/world/isle_island_gen.gd")
const IsleTerrainChunksScript = preload("res://scripts/isle/world/isle_terrain_chunks.gd")
const IsleTileNavScript = preload("res://scripts/isle/world/isle_tile_nav.gd")
const IsleWorldPropsScript = preload("res://scripts/isle/world/isle_world_props.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")
const IsleStaminaScript = preload("res://scripts/isle/player/isle_stamina.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleToolRingScript = preload("res://scripts/isle/player/isle_tool_ring.gd")
const IsleCameraRigScript = preload("res://scripts/isle/player/isle_camera_rig.gd")
const IslePlayerControllerScript = preload("res://scripts/isle/player/isle_player_controller.gd")
const IsleMotorScript = preload("res://scripts/isle/player/isle_motor.gd")
const IsleHeroLifeScript = preload("res://scripts/isle/agents/isle_hero_life.gd")
const IsleTreesScript = preload("res://scripts/isle/activities/isle_trees.gd")
const IsleDiyScript = preload("res://scripts/isle/activities/isle_diy.gd")
const IsleSkyGiftsScript = preload("res://scripts/isle/activities/isle_sky_gifts.gd")
const IsleRocksAndDigScript = preload("res://scripts/isle/activities/isle_rocks_and_dig.gd")
const IsleFishingScript = preload("res://scripts/isle/activities/isle_fishing.gd")
const IsleBugsScript = preload("res://scripts/isle/activities/isle_bugs.gd")
const IsleNookMilesScript = preload("res://scripts/isle/meta/isle_nook_miles.gd")
const IsleCritterpediaScript = preload("res://scripts/isle/meta/isle_critterpedia.gd")
const IsleMailboxScript = preload("res://scripts/isle/meta/isle_mailbox.gd")
const IsleOnboardingScript = preload("res://scripts/isle/facilities/isle_onboarding.gd")
const IsleHomeScript = preload("res://scripts/isle/facilities/isle_home.gd")
const IsleShopScript = preload("res://scripts/isle/facilities/isle_shop.gd")
const IsleNookStopScript = preload("res://scripts/isle/facilities/isle_nook_stop.gd")
const IsleItemThumbBakerScript = preload("res://scripts/isle/world/isle_item_thumb_baker.gd")
const IsleItemModelForgeScript = preload("res://scripts/isle/world/isle_item_model_forge.gd")
const IsleRoomLayoutScript = preload("res://scripts/isle/world/isle_room_layout.gd")
const IsleUiRootScript = preload("res://scripts/isle/ui/isle_ui_root.gd")
const IsleUgcRegistryScript = preload("res://scripts/isle/agents/isle_ugc_registry.gd")
const IsleVillagerAutonomyScript = preload("res://scripts/isle/agents/isle_villager_autonomy.gd")
const IsleVillagersScript = preload("res://scripts/isle/social/isle_villagers.gd")
const IsleVillagerHousesScript = preload("res://scripts/isle/social/isle_villager_houses.gd")
const IsleTownHallScript = preload("res://scripts/isle/facilities/isle_town_hall.gd")
const Infra = preload("res://scripts/isle/facilities/isle_infrastructure.gd")
const IsleConstructionScript = preload("res://scripts/isle/facilities/isle_construction.gd")
const IsleMysteryTourScript = preload("res://scripts/isle/facilities/isle_mystery_tour.gd")
const IsleHarborIdentityScript = preload("res://scripts/isle/social/isle_harbor_identity.gd")

const RESIDENT_GATEWAY_DEFAULT_PORT: int = 19780
const HARBOR_WEATHER_SEED_CONST: int = 20261225
const HARBOR_HEMISPHERE_CONST: String = "north"
const TIDEBRIDGE_BOX_ID_CONST: String = "box_tidebridge_v1"

static func _interior_stage_script() -> Script: return load("res://scripts/isle/world/isle_interior_stage.gd") as Script
static func _desktop_pet_script() -> Script: return load("res://scripts/isle/ui/isle_desktop_pet_mode.gd") as Script
static func _resident_gateway_script() -> Script: return load("res://scripts/isle/agents/isle_resident_gateway.gd") as Script
static func _maibot_companion_script() -> Script: return load("res://scripts/isle/agents/isle_maibot_companion.gd") as Script
static func _harbor_gen_script() -> Script: return load("res://scripts/isle/world/isle_harbor_gen.gd") as Script
static func _harbor_excursion_script() -> Script: return load("res://scripts/isle/facilities/isle_harbor_excursion.gd") as Script
static func _harbor_net_script() -> Script: return load("res://scripts/isle/social/isle_harbor_net_client.gd") as Script
static func _harbor_peers_script() -> Script: return load("res://scripts/isle/social/isle_harbor_peers.gd") as Script
static func _harbor_shared_script() -> Script: return load("res://scripts/isle/social/isle_harbor_shared_items.gd") as Script
static func _tabletop_schema_script() -> Script: return load("res://scripts/isle/tabletop/isle_tabletop_schema.gd") as Script
static func _tabletop_starter_script() -> Script: return load("res://scripts/isle/tabletop/isle_tabletop_starter.gd") as Script
static func _tabletop_bridge_script() -> Script: return load("res://scripts/isle/tabletop/isle_tabletop_world_bridge.gd") as Script

class _DeferredGatewayModule extends RefCounted:
	var _kernel: Node = null
	var _pending_state: Dictionary = {}

	func _init(p_kernel: Node) -> void:
		_kernel = p_kernel

	static func _default_empty_state() -> Dictionary:
		return {
			"schema": "mai_valley_resident_gateway_v1",
			"world_epoch": 1,
			"credential_gen": {},
			"token_hashes": {},
			"companion_credential_gen": {},
			"companion_token_hashes": {},
			"companion_permissions": {},
			"resident_receipts": {},
			"offline_state": {},
			"events": {
				"schema": "mai_valley_resident_events_v1",
				"event_cursors": {},
				"event_buffers": {},
			},
		}

	func export_state() -> Dictionary:
		var gw: Variant = _kernel.get("_resident_gateway") if _kernel != null else null
		if gw != null and is_instance_valid(gw):
			return gw.call("export_state") as Dictionary
		return _pending_state.duplicate(true) if not _pending_state.is_empty() else _default_empty_state()

	func import_state(d: Dictionary) -> void:
		var gw: Variant = _kernel.get("_resident_gateway") if _kernel != null else null
		if gw != null and is_instance_valid(gw):
			gw.call("import_state", d)
		else:
			_pending_state = d.duplicate(true) if d is Dictionary else {}

	func to_dict() -> Dictionary:
		return export_state()

	func from_dict(d: Dictionary) -> void:
		import_state(d)

	func validate_state() -> Array[String]:
		var gw: Variant = _kernel.get("_resident_gateway") if _kernel != null else null
		if gw != null and is_instance_valid(gw) and gw.has_method("validate_state"):
			return gw.call("validate_state") as Array[String]
		return []
const IsleWeatherScript = preload("res://scripts/isle/world/isle_weather.gd")
const IsleSeaFieldScript = preload("res://scripts/isle/world/isle_sea_field.gd")
const IsleSwimStateScript = preload("res://scripts/isle/player/isle_swim_state.gd")
const IsleSwimMotorScript = preload("res://scripts/isle/player/isle_swim_motor.gd")
const IsleClosetScript = preload("res://scripts/isle/player/isle_closet.gd")
const IsleTailorScript = preload("res://scripts/isle/facilities/isle_tailor.gd")
const IsleDesignsScript = preload("res://scripts/isle/activities/isle_designs.gd")
const IsleDivingScript = preload("res://scripts/isle/activities/isle_diving.gd")
const IsleVisitorsScript = preload("res://scripts/isle/facilities/isle_visitors.gd")
const IsleStarlightScript = preload("res://scripts/isle/meta/isle_starlight.gd")
const IsleIslandEvalScript = preload("res://scripts/isle/meta/isle_island_eval.gd")
const IsleConcertScript = preload("res://scripts/isle/facilities/isle_concert.gd")
const IsleHomeEvalScript = preload("res://scripts/isle/meta/isle_home_eval.gd")
const Strokes = preload("res://scripts/isle/activities/isle_terraform_strokes.gd")
const BuildMaterials = preload("res://scripts/isle/activities/isle_build_materials.gd")
const IsleTerraformingScript = preload("res://scripts/isle/activities/isle_terraforming.gd")
const IsleFlowerGeneticsScript = preload("res://scripts/isle/activities/isle_flower_genetics.gd")
const IsleFarmingScript = preload("res://scripts/isle/activities/isle_farming.gd")
const IsleFoodEcologyScript = preload("res://scripts/isle/activities/isle_food_ecology.gd")
const IsleHabitatsScript = preload("res://scripts/isle/activities/isle_habitats.gd")
const IsleGyroidsScript = preload("res://scripts/isle/activities/isle_gyroids.gd")
const IsleCafeScript = preload("res://scripts/isle/facilities/isle_cafe.gd")
const IsleSeasonalEventsScript = preload("res://scripts/isle/facilities/isle_seasonal_events.gd")
const IsleCompanionMomentScript = preload("res://scripts/isle/agents/isle_companion_moment.gd")
const IsleDuoMicroEventsScript = preload("res://scripts/isle/agents/isle_duo_micro_events.gd")
const IsleContextMenuScript = preload("res://scripts/isle/ui/isle_context_menu.gd")
const IslePhotoFrameTextureCacheScript = preload("res://scripts/isle/ui/isle_photo_frame_texture_cache.gd")
const ValleyToyboxSfxScript = preload("res://scripts/valley_toybox_sfx.gd")
const ValleyMidiSequencerScript = preload("res://scripts/valley_midi_sequencer.gd")
const ValleyLightingPreviewScript = preload("res://scripts/valley_lighting_preview.gd")
const ValleyCharacterMakerScript = preload("res://scripts/valley_character_maker.gd")
const ValleyWeatherModelScript = preload("res://scripts/valley_weather_model.gd")
const BubbleLayoutScript = preload("res://scripts/bubble_layout.gd")

var game: Node = null
var db: IsleContentDBScript
var event_bus: IsleEventBusScript
var save_store: IsleSaveScript
var session: IsleSessionScript
var clock: IsleClockScript
var tile_map: IsleTileMapScript
var terrain_chunks: IsleTerrainChunksScript
var tile_nav: IsleTileNavScript
var world_props: IsleWorldPropsScript
var wallet: IsleWalletScript
var stamina: IsleStaminaScript
var pockets: IslePocketsScript
var tool_ring: IsleToolRingScript
var trees: IsleTreesScript
var diy: IsleDiyScript
var sky_gifts: IsleSkyGiftsScript
var rocks_dig: IsleRocksAndDigScript
var fishing: IsleFishingScript
var bugs: IsleBugsScript
var nook_miles: IsleNookMilesScript
var critterpedia: IsleCritterpediaScript
var mailbox: IsleMailboxScript
var onboarding: IsleOnboardingScript
var home: IsleHomeScript
var shop: IsleShopScript
var nook_stop: IsleNookStopScript
var ugc_registry: IsleUgcRegistryScript
var villagers: IsleVillagersScript
var town_hall: IsleTownHallScript
var construction: IsleConstructionScript
var mystery_tour: IsleMysteryTourScript
var _harbor_excursion: RefCounted = null
var harbor_excursion: RefCounted:
	get: return _ensure_harbor_excursion()
	set(v): _harbor_excursion = v
var harbor_identity: IsleHarborIdentityScript = null # Alias to nook_miles.harbor_identity (zero new save module!)
const HomeVisit = preload("res://scripts/isle/social/isle_home_visit.gd")
var home_visit := HomeVisit.new()
var _harbor_net: Node = null
var harbor_net: Node:
	get: return _ensure_harbor_net()
	set(v): _harbor_net = v
var _harbor_peers: Node = null
var harbor_peers: Node:
	get: return _ensure_harbor_peers()
	set(v): _harbor_peers = v
var _harbor_shared_items: Node = null
var harbor_shared_items: Node:
	get: return _ensure_harbor_shared_items()
	set(v): _harbor_shared_items = v
var _tabletop_bridge: RefCounted = null
var tabletop_bridge: RefCounted:
	get: return _ensure_tabletop_bridge()
	set(v): _tabletop_bridge = v
var _harbor_net_signals_connected: bool = false
var _harbor_tables_by_id: Dictionary = {}
var _harbor_active_table_id: String = ""
var _harbor_active_table_view: Dictionary = {}
var _harbor_active_table_box: Dictionary = {}
var _harbor_pending_table_invites: Array[Dictionary] = []
var _harbor_table_control_gen: int = 0
var _harbor_table_ui_requested: bool = false
var _harbor_last_notified_turn_key: String = ""
var _harbor_table_hydrate_tid: String = ""
var _harbor_table_hydrate_manifest_hash: String = ""
var _harbor_table_hydrate_needed: Dictionary = {}
var _tabletop_last_weather: String = ""
var _tabletop_last_time_phase: String = ""
var _tabletop_last_tide: String = ""
var _harbor_boot_args: PackedStringArray = PackedStringArray()
var web_config_override: Dictionary = {} # Test-injectable Web bridge ({search, config, free_wardrobe, freeWardrobe})
var _web_lifecycle_cb: Variant = null
var _web_lifecycle_owner_id: int = 0
var _dev_free_wardrobe: bool = false
var _harbor_speech_gen: int = 0
var _harbor_active_seat_uid: String = ""
var _harbor_seat_pending_ack: bool = false
var _harbor_suppress_held_sync: bool = false
var _harbor_last_sync_umbrella: String = ""
var _harbor_last_sync_tool: String = ""
var _harbor_was_moving: bool = false
var _harbor_move_sync_acc: float = 0.0
var _harbor_last_net_state: String = "offline"
var _harbor_on_photo_stage: bool = false
var _harbor_stage_stand_pos: Vector3 = Vector3.ZERO
var _harbor_nye_prev_local_sec: int = -1
var _harbor_nye_auto_captured_year: int = -1
var _harbor_nye_chime_year: int = -1
var _harbor_photo_cd_active: bool = false
var _harbor_photo_cd_cue_id: String = ""
var _harbor_photo_cd_from_name: String = ""
var _harbor_photo_cd_remaining_s: float = 0.0
var _harbor_photo_cd_last_tick_num: int = -1
var _harbor_photo_cd_pose_fired: bool = false
var _harbor_photo_cue_cooldown_s: float = 0.0
var _harbor_last_auto_photo_info: Dictionary = {}
var _active_cafe_dine_in_prop: String = ""
var _active_cafe_dine_in_timer: float = 0.0
var closet: IsleClosetScript
var tailor: IsleTailorScript
var designs: IsleDesignsScript
var diving: IsleDivingScript
var visitors: IsleVisitorsScript
var starlight: IsleStarlightScript
var island_eval: IsleIslandEvalScript
var concert: IsleConcertScript
var home_eval: IsleHomeEvalScript
var terraforming: IsleTerraformingScript
var flora_genetics: IsleFlowerGeneticsScript
var farming: IsleFarmingScript
var food_ecology: IsleFoodEcologyScript = IsleFoodEcologyScript.new()
var gyroids: IsleGyroidsScript
var cafe: IsleCafeScript
var seasonal_events: IsleSeasonalEventsScript
var sea_field: IsleSeaFieldScript
var swim_state: IsleSwimStateScript
var swim_motor: IsleSwimMotorScript
var _resident_gateway: Node = null
var resident_gateway: Node:
	get: return _ensure_resident_gateway()
	set(v): _resident_gateway = v
var _gateway_module_proxy: _DeferredGatewayModule = null
var _deferred_gateway_port: int = RESIDENT_GATEWAY_DEFAULT_PORT
var _deferred_gateway_tcp_disabled: bool = false
var _maibot_companion: Node = null
var maibot_companion: Node:
	get: return _ensure_maibot_companion()
	set(v): _maibot_companion = v
var autonomy: IsleVillagerAutonomyScript
var companion_moment: IsleCompanionMoment = null
var duo_micro_events: IsleDuoMicroEvents = null
var camera_rig: IsleCameraRigScript
var player_controller: IslePlayerControllerScript
var player_actor: ValleyResidentActor = null
var _interior_stage: Node = null
var interior_stage: Node:
	get: return _ensure_interior_stage()
	set(v): _interior_stage = v
var thumb_baker: IsleItemThumbBakerScript = null
var ui_root: IsleUiRootScript = null
var _desktop_pet_mode: Node = null
var desktop_pet_mode: Node:
	get: return _ensure_desktop_pet_mode()
	set(v): _desktop_pet_mode = v
var _last_vista_frame_sig: String = ""
var _last_checkin_hemi_preview_sig: String = ""

var _world_root: Node3D = null
var _outdoor_root: Node3D = null
var _is_booted: bool = false
var _last_rollover_check_s: float = 0.0
var _last_renovation_check_s: float = 0.0
var _critter_refresh_acc: float = 0.0
var _last_acre_critter_refresh_s: float = -10.0
var _freshness_tick_acc: float = 0.0
var _habitat_tick_acc: float = 0.0
var _creel_tick_acc: float = 0.0
var _outdoor_jam_acc: float = 0.0
var _outdoor_jam_step: int = 0
var _raindrop_chime_acc: float = 0.0
var _raindrop_chime_idx: int = 0
var _last_weather_sample: Dictionary = {}
var _last_weather_inputs: Array = []
var _weather_sample_count: int = 0
var _low_tide_rock_pool_cells: Array[Vector2i] = []
var _last_previewed_room_draft_id: String = ""
var _outdoor_inactive_music_pids: Dictionary = {}
var _active_midi_dialog: FileDialog = null
var _live_time_s: float = 0.0
var _cabin_retry_at := 0.0
const HANDHELD_ACTIONS := {
	"pinwheel": "吹风车", "uchiwa_fan": "扇扇风", "glow_lightstick": "挥动荧光棒",
	"spring_lantern_hand": "提起宫灯", "gift_sack": "晃晃礼物袋", "star_wand": "魔杖换装",
}
var _last_context_target: Dictionary = {}
var _nearby_entries: Array[Dictionary] = []
var terraform_strokes := Strokes.new()
var _terraform_hover_cell: Vector2i = Vector2i(-1, -1)
var _terraform_map_id := 0
var _terraform_cells := {}
var _terraform_acres := {}
var _terraform_last_cell: Vector2i
var _terraform_before: Vector3i
var _terraform_after: Vector3i
var terraform_refresh_count := 0
var last_terraform_refresh := {}
var _temporary_tool_visible := false
var _test_force_photo_fail: bool = false
var _wake_trail: Array[Dictionary] = [] # [{pos: Vector3, age: float, life: float}] for snow footprints & grass parting!
var _last_wake_pos: Vector3 = Vector3(-9999.0, 0.0, -9999.0)
var _wake_step_side: float = 1.0
var _wake_next_dist: float = 0.68
var _wake_step_seq: int = 0
var _fell_seq_active: bool = false
var _fell_seq_pid: String = ""
var _fell_seq_cell: Vector2i = Vector2i(-1, -1)
var _fell_seq_timer: float = 0.0
var _fell_seq_remaining_chops: int = 0
var _indoor_seated: bool = false
var _indoor_stand_pos: Vector3 = Vector3.ZERO
var _indoor_seat_room: String = ""
var _indoor_seat_uid: String = ""
var _gift_picker_vid: String = ""
var _gift_picker_gen: int = -1
var _last_meteor_idx_seen: int = -1
var _active_meteor_idx: int = -1
var _splash_ring_pos: Vector3 = Vector3.ZERO
var _splash_ring_t: float = 0.0
var _m5_effect_acc: float = 0.0
var _last_visitors_today_sig: String = ""
var _last_miles_claimable_n: int = 0
var _last_concert_stage_sig: String = ""
var _last_sprint_cell: Vector2i = Vector2i(-1, -1)
var _live_song_id: String = ""
var _live_song_steps_left: int = 0
var _live_song_step_idx: int = 0
var _live_song_acc: float = 0.0
var _live_song_freqs: Array[float] = []
var _live_song_bpm: float = 96.0
var _pending_concert_req: Dictionary = {}
var _indoor_jukebox_acc: float = 0.0
var _indoor_jukebox_step: int = 0
var _indoor_jukebox_freqs: Array[float] = []
var _indoor_jukebox_id: String = ""
var _indoor_jukebox_mode: String = ""
var _indoor_jukebox_midi: ValleyMidiSequencerScript = null
var _indoor_gyroid_acc: float = 0.0
var _indoor_gyroid_step: int = 0
var lighting_preview: RefCounted = null
var hero_life := preload("res://scripts/isle/agents/isle_hero_life.gd").new()
const ManagerLines = preload("res://scripts/isle/social/isle_manager_lines.gd")
const CabinUi = preload("res://scripts/isle/ui/isle_cabin_ui.gd")
const Cabin = preload("res://scripts/isle/facilities/isle_cabin.gd")
var _studio_return_source: String = ""
var _atmos_sync_acc: float = 0.0
var _last_atmos_sig: String = ""
var _outdoor_seated: bool = false
var _outdoor_stand_pos: Vector3 = Vector3.ZERO
var _outdoor_light_off_pids: Dictionary = {}
var _checkin_vista_active: bool = false
var _checkin_stage: IsleTerrainChunksScript
var _outdoor_materials: Array[Material] = []
var _checkin_saved_cam: Dictionary = {}
var _checkin_ripple_acc: float = 0.0
var _checkin_ripple_idx: int = 0
var _startup_select_mode: bool = false
var _created_from_save_select: bool = false
var _startup_preview_hemi: String = "north"
var _custom_save_root: String = ""
var _building_place_mode: Dictionary = {} # {kind, is_relocate, slot_idx, site, on_plaza, valid, reason, style_idx}
var _fish_charge_active: bool = false
var _fish_charge_t: float = 0.0
var _fish_charge_rising: bool = true
var _fish_charge_dir: Vector2 = Vector2(0.0, 1.0)
var _fish_charge_target: Vector3 = Vector3.ZERO
var _fish_charge_dist_m: float = 2.0
var _fish_charge_valid: bool = false

# Cached typed host refs populated once in boot() (eliminates per-frame get/has_method/call reflection)
var _host_weather_system: ValleyWeatherSystem = null
var _host_nature: Node = null
var _host_fauna: Node = null
var _host_fauna_can_set_cam: bool = false
var _host_catalog: ValleyCatalog = null
var _host_pixel_cam: Camera3D = null

# Dirty-key caches for idle 60 Hz context prompt scans
var _ctx_prompt_sig: String = ""
var _ctx_prompt_refresh_acc: float = 0.0
var _indoor_ctx_prompt_sig: String = ""
var _indoor_ctx_prompt_refresh_acc: float = 0.0

const FISH_CAST_MIN_M: float = 1.95
const FISH_CAST_MAX_M: float = 8.40
const FISH_CHARGE_RATE_UP: float = 0.95
const FISH_CHARGE_RATE_BOUNCE: float = 0.78


func _cache_host_refs(p_game: Node) -> void:
	_host_weather_system = null
	_host_nature = null
	_host_fauna = null
	_host_fauna_can_set_cam = false
	_host_catalog = null
	_host_pixel_cam = null
	if p_game == null:
		return
	var ws_v: Variant = p_game.get("weather_system")
	if ws_v is ValleyWeatherSystem:
		_host_weather_system = ws_v as ValleyWeatherSystem
	var nat_v: Variant = p_game.get("nature")
	if nat_v is Node:
		_host_nature = nat_v as Node
		var fau_v: Variant = _host_nature.get("fauna")
		if fau_v is Node:
			_host_fauna = fau_v as Node
			_host_fauna_can_set_cam = _host_fauna.has_method("set_camera_angles")
	var cat_v: Variant = p_game.get("catalog")
	if cat_v is ValleyCatalog:
		_host_catalog = cat_v as ValleyCatalog
	var cam_v: Variant = p_game.get("pixel_cam")
	if cam_v is Camera3D:
		_host_pixel_cam = cam_v as Camera3D


func is_interior_active() -> bool:
	return _interior_stage != null and is_instance_valid(_interior_stage) and bool(_interior_stage.get("is_active"))


func is_resident_ai_online_fast(vid: String) -> bool:
	return _resident_gateway != null and is_instance_valid(_resident_gateway) and bool(_resident_gateway.call("is_resident_ai_online", vid))


func _has_saved_maibot_config(slot_id: String) -> bool:
	if save_store == null or slot_id.is_empty():
		return false
	var sdir := String(save_store.slot_dir(slot_id))
	if sdir.is_empty():
		return false
	return FileAccess.file_exists("%s/maibot_companion_clover.json" % sdir) or FileAccess.file_exists("%s/maibot_companion_starter_uchi.json" % sdir)


func _ensure_resident_gateway() -> Node:
	if _resident_gateway != null and is_instance_valid(_resident_gateway):
		return _resident_gateway
	var gw: Node = _resident_gateway_script().new()
	gw.name = "IsleResidentGateway"
	_resident_gateway = gw
	add_child(gw)
	gw.call("setup_isle", self)
	gw.set("configured_port", _deferred_gateway_port)
	gw.set("tcp_disabled_by_flag", _deferred_gateway_tcp_disabled)
	gw.connect("lease_acquired", func(cid: String, lid: String) -> void:
		if cid == "clover" and hero_life.plan.is_empty():
			hero_life.interrupt(self)
		if autonomy != null:
			autonomy.on_agent_lease_acquired(cid, lid)
		_sync_cafe_cameo_npc()
	)
	gw.connect("lease_released", func(cid: String, lid: String, _r: String) -> void:
		if autonomy != null and clock != null:
			autonomy.on_agent_lease_ended(cid, int(clock.get_datetime().get("hour", 10)), clock.get_current_day_key(), session.world_seed, tile_map, lid)
		_sync_cafe_cameo_npc()
	)
	gw.connect("lease_expired", func(cid: String, lid: String, _r: String) -> void:
		if autonomy != null and clock != null:
			autonomy.on_agent_lease_ended(cid, int(clock.get_datetime().get("hour", 10)), clock.get_current_day_key(), session.world_seed, tile_map, lid)
		_sync_cafe_cameo_npc()
	)
	if _gateway_module_proxy != null and not _gateway_module_proxy._pending_state.is_empty():
		gw.call("import_state", _gateway_module_proxy._pending_state)
	if ui_root != null:
		ui_root._ctx["gateway"] = gw
		ui_root._refresh_built_modal_setup(["villager_modal", "settings_modal", "passport_modal", "miles_modal"])
	return gw


func _ensure_maibot_companion() -> Node:
	if _maibot_companion != null and is_instance_valid(_maibot_companion):
		return _maibot_companion
	var mc: Node = _maibot_companion_script().new()
	mc.name = "IsleMaiBotCompanion"
	_maibot_companion = mc
	add_child(mc)
	mc.call("setup", self)
	mc.connect("show_window_requested", func() -> void:
		if DisplayServer.get_name() != "headless":
			DisplayServer.window_move_to_foreground()
		if is_desktop_pet_active() and _desktop_pet_mode != null and _desktop_pet_mode.has_method("open_chat_drawer"):
			_desktop_pet_mode.call("open_chat_drawer")
		elif ui_root != null and onboarding != null and onboarding.phase == IsleOnboardingScript.PHASE_ACTIVE:
			ui_root.open_companion_chat()
	)
	if ui_root != null:
		ui_root.set_maibot_companion(mc)
	return mc


func _ensure_desktop_pet_mode() -> Node:
	if _desktop_pet_mode != null and is_instance_valid(_desktop_pet_mode):
		return _desktop_pet_mode
	var dpm: Node = _desktop_pet_script().new()
	dpm.name = "IsleDesktopPetMode"
	_desktop_pet_mode = dpm
	add_child(dpm)
	dpm.call("setup", self, game)
	dpm.connect("mode_entered", func() -> void:
		if terrain_chunks != null:
			terrain_chunks.reset_predictive_pregen()
		if world_props != null:
			world_props.reset_predictive_tree_prewarm()
	)
	dpm.connect("mode_exited", func() -> void:
		if terrain_chunks != null:
			terrain_chunks.reset_predictive_pregen()
		if world_props != null:
			world_props.reset_predictive_tree_prewarm()
	)
	return dpm


func _ensure_interior_stage() -> Node:
	if _interior_stage != null and is_instance_valid(_interior_stage):
		return _interior_stage
	var cat: ValleyCatalog = game.get("catalog") as ValleyCatalog if game != null else null
	var st: Node = _interior_stage_script().new()
	st.name = "IsleInteriorRoot"
	_interior_stage = st
	if _world_root != null and is_instance_valid(_world_root):
		_world_root.add_child(st)
	else:
		add_child(st)
	st.set("cabin_items", func(room: String) -> Array: return villagers.cabin.room_items(room))
	st.call("setup", game, cat, db, home, _outdoor_root, player_actor, player_controller, camera_rig, func() -> float: return clock.get_hour_float() if clock != null else 11.5)
	if st.has_method("bind_stage_context"):
		st.call("bind_stage_context", villagers, ugc_registry, designs)
	st.connect("exit_requested", func() -> void:
		# The route callback exits once and continues towards the next destination.
		if hero_life.indoors and hero_life.travel_phase == "exit":
			return
		if ui_root != null:
			ui_root.run_room_transition(func() -> void: exit_interior())
		else:
			exit_interior()
	)
	st.connect("room_switch_requested", func(tr: String, ent: String) -> void:
		# A routed visit switches rooms once, on reaching the doorway waypoint.
		if hero_life.indoors and hero_life.travel_phase == "door":
			return
		if ui_root != null:
			ui_root.run_room_transition(func() -> void: switch_interior_room(tr, ent))
		else:
			switch_interior_room(tr, ent)
	)
	st.connect("interior_changed", _on_interior_changed)
	if ui_root != null:
		ui_root._ctx["stage"] = st
		ui_root._refresh_built_modal_setup(["decor_ui", "camera_mode"])
		if ui_root.world_bubble_overlay != null and ui_root.world_bubble_overlay.has_method("_hook_actor_containers"):
			ui_root.world_bubble_overlay.call("_hook_actor_containers")
	return st


func _ensure_harbor_excursion() -> RefCounted:
	if _harbor_excursion != null:
		return _harbor_excursion
	_harbor_excursion = _harbor_excursion_script().new()
	if ui_root != null:
		ui_root.set_harbor_excursion(_harbor_excursion)
	return _harbor_excursion


func _ensure_harbor_net() -> Node:
	if _harbor_net != null and is_instance_valid(_harbor_net):
		return _harbor_net
	var hex := _ensure_harbor_excursion()
	var net_sc := _harbor_net_script()
	var hn: Node = net_sc.new()
	hn.name = "IsleHarborNetClient"
	_harbor_net = hn
	add_child(hn)
	if bool(net_sc.call("should_use_default_desktop_url", _harbor_boot_args)):
		hn.set("server_base_url", String(net_sc.get("DEFAULT_DESKTOP_HARBOR_URL")))
	hn.call("setup", harbor_identity, hex, _harbor_boot_args)
	_connect_harbor_net_signals()
	home_visit.bind_network(hn)
	return hn


func _ensure_harbor_peers() -> Node:
	if _harbor_peers != null and is_instance_valid(_harbor_peers):
		return _harbor_peers
	var hex := _ensure_harbor_excursion()
	var hn := _ensure_harbor_net()
	var cat_live: ValleyCatalog = game.get("catalog") as ValleyCatalog if game != null else (world_props.catalog if world_props != null else null)
	var hp: Node = _harbor_peers_script().new()
	hp.name = "IsleHarborPeers"
	_harbor_peers = hp
	add_child(hp)
	hp.call("setup", self, hn, harbor_identity, hex, db, cat_live)
	hp.peer_hydrated.connect(func(fp_id: String) -> void:
		if ui_root != null and _harbor_peers != null:
			ui_root.update_remote_peer_passport(_harbor_peers.build_peer_passport_info(fp_id, _resident_gateway))
	)
	hp.zone_counts_changed.connect(func(_cafe_cnt: int) -> void:
		_sync_harbor_cafe_outdoor_presence()
	)
	if ui_root != null and ui_root.world_bubble_overlay != null and ui_root.world_bubble_overlay.has_method("_hook_actor_containers"):
		ui_root.world_bubble_overlay.call("_hook_actor_containers")
	return hp


func _ensure_harbor_shared_items() -> Node:
	if _harbor_shared_items != null and is_instance_valid(_harbor_shared_items):
		return _harbor_shared_items
	var hex := _ensure_harbor_excursion()
	var hn := _ensure_harbor_net()
	var cat_live: ValleyCatalog = game.get("catalog") as ValleyCatalog if game != null else (world_props.catalog if world_props != null else null)
	var hs: Node = _harbor_shared_script().new()
	hs.name = "IsleHarborSharedItems"
	_harbor_shared_items = hs
	add_child(hs)
	hs.call("setup", self, hn, harbor_identity, hex, db, cat_live, ugc_registry, pockets, home, nook_miles, session)
	return hs


func _ensure_tabletop_bridge() -> RefCounted:
	if _tabletop_bridge != null:
		return _tabletop_bridge
	var tb: RefCounted = _tabletop_bridge_script().new()
	_tabletop_bridge = tb
	tb.call("setup", ugc_registry, harbor_identity, _get_local_tabletop_player_id(), _get_local_tabletop_display_name() if onboarding != null else "旅人")
	if ui_root != null:
		ui_root.setup_tabletop(tb, _get_local_tabletop_player_id(), _get_local_tabletop_display_name() if onboarding != null else "旅人")
	return tb


func _export_harbor_ephemeral_deferred() -> Dictionary:
	if _harbor_excursion == null:
		return {}
	return _harbor_excursion.call("export_harbor_ephemeral") as Dictionary


func _import_harbor_ephemeral_deferred(d: Dictionary) -> void:
	if d.is_empty():
		if _harbor_excursion != null:
			_harbor_excursion.call("import_harbor_ephemeral", d)
		return
	_ensure_harbor_excursion().call("import_harbor_ephemeral", d)


func boot(p_game: Node, args: PackedStringArray = PackedStringArray(), p_custom_save_root: String = "", startup_ui: IsleUiRootScript = null) -> Dictionary:
	game = p_game
	_harbor_boot_args = args.duplicate()
	_cache_host_refs(p_game)
	_custom_save_root = p_custom_save_root
	lighting_preview = ValleyLightingPreviewScript.new()
	db = IsleContentDBScript.new()
	if not db.load_all():
		return {"ok": false, "reason": "content_db_load_failed", "errors": db.load_errors}
	event_bus = IsleEventBusScript.new()
	if startup_ui != null:
		save_store = startup_ui.save_manager_modal.save_store
	else:
		save_store = IsleSaveScript.new(p_custom_save_root) if not p_custom_save_root.is_empty() else IsleSaveScript.new()
	session = IsleSessionScript.new(save_store, event_bus)

	var slot := "slot_1"
	var has_explicit_slot := false
	var seed_v := 20260501
	var layout_idx := 0
	var has_explicit_layout := false
	var hemi := "north"
	var volatile := false
	var skip_onboarding := false
	# Normal desktop launches always begin at the fixed three-slot selector.
	# Slot switches and the explicit gameplay flags below opt out of it.
	var startup_select := true
	var explicit_startup_select := false
	var from_save_select := false
	var focus_slot_arg := ""
	var resident_port := -1
	var resident_ws_url := ""
	var disable_gateway_tcp := false
	var sim_utc_arg := -1
	for a in args:
		if a == "--volatile-world":
			volatile = true
			if not explicit_startup_select:
				startup_select = false
		elif a == "--isle-save-select":
			startup_select = true
			explicit_startup_select = true
		elif a == "--isle-from-save-select":
			from_save_select = true
			startup_select = false
		elif a == "--no-startup-save-select":
			startup_select = false
		elif a.begins_with("--isle-focus-slot="):
			focus_slot_arg = a.substr("--isle-focus-slot=".length())
		elif a == "--isle-skip-onboarding":
			skip_onboarding = true
		elif a == "--no-resident-gateway":
			disable_gateway_tcp = true
		elif a.begins_with("--resident-port="):
			resident_port = int(a.substr("--resident-port=".length()))
		elif a.begins_with("--resident-ws="):
			resident_ws_url = a.substr("--resident-ws=".length()).strip_edges()
		elif a.begins_with("--isle-slot="):
			slot = a.substr("--isle-slot=".length())
			has_explicit_slot = true
			startup_select = false
		elif a.begins_with("--isle-seed="):
			seed_v = int(a.substr("--isle-seed=".length()))
		elif a.begins_with("--isle-layout="):
			layout_idx = int(a.substr("--isle-layout=".length()))
			has_explicit_layout = true
		elif a.begins_with("--isle-hemi="):
			hemi = a.substr("--isle-hemi=".length())
		elif a.begins_with("--isle-sim-utc="):
			sim_utc_arg = int(a.substr("--isle-sim-utc=".length()))
	_startup_select_mode = startup_select
	_created_from_save_select = from_save_select
	var target_port := resident_port if resident_port > 0 else RESIDENT_GATEWAY_DEFAULT_PORT
	_deferred_gateway_port = target_port
	_deferred_gateway_tcp_disabled = disable_gateway_tcp
	if _startup_select_mode:
		volatile = true
	elif not volatile and not has_explicit_slot:
		var last_slot := save_store.get_last_active_slot()
		if not last_slot.is_empty():
			slot = last_slot
	session.volatile_mode = volatile
	if has_explicit_layout:
		skip_onboarding = true

	var cat_boot: ValleyCatalog = game.get("catalog") as ValleyCatalog if game != null else null
	ugc_registry = IsleUgcRegistryScript.new()
	ugc_registry.setup(db, cat_boot, save_store, slot, volatile)

	clock = IsleClockScript.new()
	clock.initialize_fresh(hemi, sim_utc_arg)
	_partner_life_log_cds.clear()
	_partner_life_last_sig = ""
	_partner_life_clock_base_utc = -1
	tile_map = IsleTileMapScript.new()
	wallet = IsleWalletScript.new()
	stamina = IsleStaminaScript.new()
	pockets = IslePocketsScript.new()
	pockets.setup(db, 20)
	tool_ring = IsleToolRingScript.new()
	nook_miles = IsleNookMilesScript.new()
	nook_miles.setup(db)
	ugc_registry.bind_blob_lifetime(session, nook_miles)
	trees = IsleTreesScript.new()
	trees.setup(db, tile_map, pockets, wallet, stamina, nook_miles)
	diy = IsleDiyScript.new()
	diy.setup(db)
	sky_gifts = IsleSkyGiftsScript.new()
	rocks_dig = IsleRocksAndDigScript.new()
	critterpedia = IsleCritterpediaScript.new()
	mailbox = IsleMailboxScript.new()
	onboarding = IsleOnboardingScript.new()
	home = IsleHomeScript.new()
	diy.workbench_home = home
	shop = IsleShopScript.new()
	nook_stop = IsleNookStopScript.new()
	fishing = IsleFishingScript.new()
	bugs = IsleBugsScript.new()
	villagers = IsleVillagersScript.new()
	if villagers != null and villagers.life != null and villagers.life.has_method("bind_food_ecology"):
		villagers.life.call("bind_food_ecology", food_ecology)
	town_hall = IsleTownHallScript.new()
	shop.town_hall_ref = town_hall
	construction = IsleConstructionScript.new()
	mystery_tour = IsleMysteryTourScript.new()
	harbor_identity = nook_miles.harbor_identity
	home_visit.setup(self)
	closet = IsleClosetScript.new()
	tailor = IsleTailorScript.new()
	designs = IsleDesignsScript.new()
	if designs.has_method("bind_ugc_registry"):
		designs.call("bind_ugc_registry", ugc_registry)
	diving = IsleDivingScript.new()
	visitors = IsleVisitorsScript.new()
	starlight = IsleStarlightScript.new()
	island_eval = IsleIslandEvalScript.new()
	concert = IsleConcertScript.new()
	home_eval = IsleHomeEvalScript.new()
	terraforming = IsleTerraformingScript.new()
	flora_genetics = IsleFlowerGeneticsScript.new()
	farming = IsleFarmingScript.new()
	gyroids = IsleGyroidsScript.new()
	cafe = IsleCafeScript.new()
	seasonal_events = IsleSeasonalEventsScript.new()
	sea_field = IsleSeaFieldScript.new()
	swim_state = IsleSwimStateScript.new()
	swim_motor = IsleSwimMotorScript.new()
	autonomy = IsleVillagerAutonomyScript.new()
	# Pure-runtime companion & emergent duo coordinators (0 save modules; IsleSave v8 intact!)
	companion_moment = IsleCompanionMomentScript.new()
	duo_micro_events = IsleDuoMicroEventsScript.new()
	_gateway_module_proxy = _DeferredGatewayModule.new(self)

	# Opus G4 CRITICAL: Register ugc_registry FIRST before tile_map/pockets/home!
	session.register_module("ugc_registry", _wrap_module(ugc_registry))
	session.register_module("tile_map", tile_map)
	session.register_module("clock", _wrap_module(clock))
	session.register_module("wallet", _wrap_module(wallet))
	session.register_module("stamina", _wrap_module(stamina))
	session.register_module("pockets", _wrap_module(pockets))
	session.register_module("trees", _wrap_module(trees))
	session.register_module("nook_miles", _wrap_module(nook_miles))
	session.register_module("onboarding", _wrap_module(onboarding))
	session.register_module("tool_ring", _wrap_module(tool_ring))
	session.register_module("diy", _wrap_module(diy))
	session.register_module("sky_gifts", _wrap_module(sky_gifts))
	session.register_module("rocks_dig", _wrap_module(rocks_dig))
	session.register_module("critterpedia", _wrap_module(critterpedia))
	session.register_module("mailbox", _wrap_module(mailbox))
	session.register_module("home", _wrap_module(home))
	session.register_module("shop", _wrap_module(shop))
	session.register_module("nook_stop", _wrap_module(nook_stop))
	session.register_module("villagers", _wrap_module(villagers, clock, tile_map))
	session.register_module("town_hall", _wrap_module(town_hall))
	session.register_module("construction", _wrap_module(construction))
	session.register_module("mystery_tour", _wrap_module(mystery_tour))
	session.register_module("closet", _wrap_module(closet))
	session.register_module("tailor", _wrap_module(tailor))
	session.register_module("designs", _wrap_module(designs))
	session.register_module("diving", _wrap_module(diving))
	session.register_module("visitors", _wrap_module(visitors))
	session.register_module("starlight", _wrap_module(starlight))
	session.register_module("island_eval", _wrap_module(island_eval))
	session.register_module("concert", _wrap_module(concert))
	session.register_module("home_eval", _wrap_module(home_eval))
	session.register_module("terraforming", _wrap_module(terraforming, tile_map))
	session.register_module("flora_genetics", _wrap_module(flora_genetics, tile_map, db))
	session.register_module("farming", _wrap_module(farming, tile_map))
	session.register_module("gyroids", _wrap_module(gyroids, tile_map))
	session.register_module("cafe", _wrap_module(cafe, tile_map))
	session.register_module("seasonal_events", _wrap_module(seasonal_events, designs, db, villagers, clock))
	session.register_module("resident_gateway", _gateway_module_proxy)
	# P0-New: Register Mystery Island tour_map, Harbor excursion map, Diving runtime & Seasonal Events runtime as in-memory transactional rollback participants (NEVER persisted to isle.json!)
	session.register_ephemeral_module("mystery_tour_map", mystery_tour.export_tour_ephemeral, mystery_tour.import_tour_ephemeral)
	session.register_ephemeral_module("harbor_excursion_map", _export_harbor_ephemeral_deferred, _import_harbor_ephemeral_deferred)
	session.register_ephemeral_module("swim_tour_state", swim_state.export_tour_ephemeral, swim_state.import_tour_ephemeral)
	session.register_ephemeral_module("diving_runtime", diving.export_runtime_ephemeral, diving.import_runtime_ephemeral)
	session.register_ephemeral_module("seasonal_events_rt", seasonal_events.export_ephemeral, seasonal_events.import_ephemeral)
	session.world_imported.connect(_on_session_world_imported)
	if session.has_signal("world_rolled_back"):
		session.connect("world_rolled_back", _on_session_world_rolled_back)
	if nook_miles != null and nook_miles.has_method("bind_session"):
		nook_miles.call("bind_session", session)

	var open_res := session.open_or_create(slot, seed_v)
	if not bool(open_res.get("ok", false)):
		return open_res
	_fishing_quota_world_id = session.world_id
	if fishing != null and clock != null and critterpedia != null:
		fishing.sync_daily_quota(clock.get_current_day_key(), critterpedia.daily_fish_spawn_day_key, critterpedia.daily_fish_spawn_count)

	var is_new := bool(open_res.get("is_new", false))
	if sim_utc_arg > 0:
		clock.sim_now_utc_override = sim_utc_arg
	if not is_new:
		var cross_err := _validate_cross_module_consistency()
		if not cross_err.is_empty():
			session.read_only = true
			return {"ok": false, "reason": cross_err}
	if is_new:
		var fruit_pool := db.get_native_fruit_candidates()
		var rng := IsleRngScript.for_stream(session.world_seed, "native_fruit", 0)
		var nat_fruit := fruit_pool[rng.randi_range(0, fruit_pool.size() - 1)] if not fruit_pool.is_empty() else "fruit_apple"
		var gen_res := session.commit_op("system", "init_new_isle", func() -> Dictionary:
			var init_lake := false
			var init_hemi := hemi
			if _startup_select_mode:
				var preview_slot: Dictionary
				if startup_ui != null:
					preview_slot = startup_ui.save_manager_modal.get_selected_slot()
				else:
					var fixed_slots := save_store.list_fixed_slots()
					IsleSaveManagerModal.stage_preloaded_fixed_slots(save_store, fixed_slots)
					preview_slot = IsleSaveManagerModal.pick_preview_slot(fixed_slots)
				if not preview_slot.is_empty():
					init_lake = bool(preview_slot.get("is_lake", false))
					init_hemi = String(preview_slot.get("hemisphere", hemi))
			_startup_preview_hemi = init_hemi
			clock.initialize_fresh(init_hemi, sim_utc_arg)
			IsleIslandGenScript.generate_island(tile_map, session.world_seed, layout_idx, init_hemi, "MaiValley", init_lake)
			Infra.backfill(tile_map, db)
			trees.native_fruit = nat_fruit
			_tag_fruit_trees(nat_fruit)
			# Only settle Day-1 rollover immediately when skipping checkin; normal fresh saves settle ONCE at complete_checkin!
			if skip_onboarding:
				var dk := clock.get_current_day_key()
				var ev_init := {"local_sec": clock.get_local_unix_sec(), "current_day_key": dk, "delta_days": 0, "sim_day_keys": [dk], "skipped_excess_days": 0, "rolled_back": false}
				IsleDayRolloverScript.apply_rollover_days(clock, tile_map, trees, nook_miles, db, session.world_seed, ev_init, rocks_dig, sky_gifts, diy, _m3_bundle())
				onboarding.complete_checkin("麦麦", "clover", hemi, layout_idx, clock.get_date_key_string(), nat_fruit)
				onboarding.finish_plaza_briefing(pockets, tile_map)
				var site := IsleOnboardingScript.find_starter_site(tile_map)
				var pitch := onboarding.pitch_player_tent(tile_map, pockets, nook_miles, site.x, site.y)
				if not pitch.ok:
					return pitch
				onboarding.phase = IsleOnboardingScript.PHASE_NAMING_CEREMONY
				onboarding.complete_naming_ceremony("MaiValley", nook_miles)
				onboarding.wake_up_day2(wallet)
				wallet.add_pocket_bells(2500, false)
				villagers.ensure_m4_bootstrap(db, tile_map)
				IsleDayRolloverScript.ensure_m5_bootstrap(clock, db, session.world_seed, _m3_bundle(), tile_map, _get_player_base_recipe("clover"))
				IsleDayRolloverScript.ensure_m6_bootstrap(db, _m3_bundle(), tile_map)
				IsleDayRolloverScript.ensure_m7_bootstrap(clock, db, _m3_bundle(), tile_map, _get_initial_spawn_cell())
			return {"ok": true}
		)
		if not bool(gen_res.get("ok", false)):
			return gen_res
	elif onboarding.phase != IsleOnboardingScript.PHASE_CHECKIN:
		if not session.read_only and tile_map.is_lake() and not bool(tile_map.landmarks.get("lake_gen_v2", false)):
			var lake_upg_res := session.commit_op("system", "lake_v2_terrain_upgrade", func() -> Dictionary:
				var upg := IsleIslandGenScript.migrate_legacy_lake_terrain(tile_map, session.world_seed, {
					"onboarding": onboarding,
					"villagers": villagers,
					"shop": shop,
					"tailor": tailor,
					"cafe": cafe,
				})
				if not bool(upg.get("ok", false)):
					return upg
				if bool(upg.get("upgraded", false)):
					_tag_fruit_trees(onboarding.native_fruit)
					if flora_genetics != null and flora_genetics.bootstrapped:
						flora_genetics.backfill_legacy_flowers(tile_map, db)
					var x_err := _validate_cross_module_consistency()
					if not x_err.is_empty():
						return {"ok": false, "reason": x_err}
				return upg
			)
			if not bool(lake_upg_res.get("ok", false)):
				push_warning("Lake v2 legacy terrain upgrade rolled back: %s" % str(lake_upg_res))
		if not session.read_only and not session.commit_unknown_locked and _needs_infra_migration():
			var migrated := session.commit_op("system", "bridge_furniture_migration", func() -> Dictionary:
				return construction.migrate_legacy(self)
			)
			if not migrated.ok:
				return migrated
		var was_ro := session.read_only
		var roll_res := check_and_apply_day_rollover(true)
		if not was_ro and not bool(roll_res.get("ok", false)):
			return roll_res
		if not session.read_only:
			var bundle := _m3_bundle()
			if not IsleDayRolloverScript.pending_m3_bootstrap(bundle).is_empty():
				var m3_result := session.commit_op("system", "m3_bootstrap", func() -> Dictionary:
					var changed := IsleDayRolloverScript.ensure_m3_bootstrap(clock, db, session.world_seed, bundle, tile_map)
					return {"ok": true} if changed else {"ok": false, "reason": "m3_bootstrap_not_applied"}
				)
				if not m3_result.ok:
					return m3_result
			# Same-day v3 -> v4 save bootstrap (seeds starter villagers & Campsite deck cleanly without polluting migration!)
			if not villagers.manager_only and (villagers.roster.is_empty() or not bool(villagers.campsite.get("built", false))):
				session.commit_op("system", "m4_bootstrap", func() -> Dictionary:
					var booted4 := villagers.ensure_m4_bootstrap(db, tile_map)
					return {"ok": true, "bootstrapped": booted4}
				)
			if not IsleDayRolloverScript.pending_m5_bootstrap(bundle).is_empty():
				var m5_result := session.commit_op("system", "m5_bootstrap", func() -> Dictionary:
					var changed := IsleDayRolloverScript.ensure_m5_bootstrap(clock, db, session.world_seed, bundle, tile_map, _get_player_base_recipe(onboarding.player_preset))
					return {"ok": true} if changed else {"ok": false, "reason": "m5_bootstrap_not_applied"}
				)
				if not m5_result.ok:
					return m5_result
			# Same-day v5 -> v6 save bootstrap (evaluates island stars & syncs 3-star concert/designer unlock!)
			if not island_eval.bootstrapped:
				session.commit_op("system", "m6_bootstrap", func() -> Dictionary:
					var booted6 := IsleDayRolloverScript.ensure_m6_bootstrap(db, _m3_bundle(), tile_map)
					return {"ok": true, "bootstrapped": booted6}
				)
			# Same-day v6 -> v7 save bootstrap (backfills Mendelian flower genes; Seaside Cafe skipped in 2-resident core mode!)
			var want_cafe_boot := (not villagers.manager_only) and (not cafe.bootstrapped or ((home.stage >= 1 or town_hall.stage >= 1 or island_eval.cached_stars >= 3) and not cafe.is_open))
			if not flora_genetics.bootstrapped or want_cafe_boot:
				var boot7_res := session.commit_op("system", "m7_bootstrap", func() -> Dictionary:
					return IsleDayRolloverScript.ensure_m7_bootstrap(clock, db, _m3_bundle(), tile_map, _get_initial_spawn_cell(), _collect_active_npc_cells())
				)
				if not bool(boot7_res.get("ok", false)):
					session.read_only = true
					return {"ok": false, "reason": String(boot7_res.get("reason", "m7_bootstrap_failed")), "commit_unknown": session.commit_unknown_locked}

	var allow_ugc_sweep := (not session.read_only) and (not session.commit_unknown_locked) and (not bool(open_res.get("recovered_from_backup", false)))
	if not session.read_only and not session.commit_unknown_locked and home != null and home.renovation != null:
		# Settle any completed offline house renovation before mounting 3D scene & nav (prechecked: zero redundant writes if blocked!)
		var boot_pre := home.renovation.can_deliver_construction_now(home, tile_map, onboarding, clock)
		if bool(boot_pre.get("can_deliver", false)):
			session.commit_op("system", "house_renovation_boot_deliver", func() -> Dictionary:
				var d_res := home.renovation.check_and_deliver_construction(home, tile_map, onboarding, db, clock, mailbox)
				if bool(d_res.get("delivered", false)):
					if home.stage >= 1 and onboarding != null and onboarding.phone_unlocked and island_eval != null:
						island_eval.island_designer_unlocked = true
						onboarding.unlock_app("designer")
					if nook_miles != null:
						nook_miles.record_stat("homestead_projects_built", 1)
					var ref_r := _reconcile_persisted_home_refs_after_delivery()
					d_res["woke_bed"] = bool(ref_r.get("woke_bed", false))
				return {"ok": bool(d_res.get("delivered", false)), "delivery": d_res}
			)
		home.renovation.sync_tile_map_house_meta(tile_map, home.stage, home.roof_color)
	ugc_registry.set_read_only_guard(session.read_only or session.commit_unknown_locked)
	ugc_registry.sync_all_to_runtime(allow_ugc_sweep)
	if not _startup_select_mode and not is_new and not session.read_only and not session.commit_unknown_locked:
		_restore_pending_harbor_items()
	if designs != null and designs.has_method("bind_ugc_registry"):
		designs.call("bind_ugc_registry", ugc_registry)
	if nook_stop != null and nook_stop.has_method("sync_atelier_unlocks"):
		nook_stop.call("sync_atelier_unlocks", ugc_registry, designs)
	_sync_exhibition_season_runtime()
	if swim_state != null:
		swim_state.set_active_outdoor_map(tile_map)
	if villagers != null and villagers.manager_only and tile_map != null and not tile_map.landmarks.is_empty():
		tile_map.landmarks["open_plaza_center"] = true
		if not bool(tile_map.landmarks.get("plaza_props_seeded", false)):
			if not session.read_only and not session.commit_unknown_locked:
				session.commit_op("system", "seed_movable_plaza_props", func() -> Dictionary:
					_seed_movable_plaza_props(tile_map)
					return {"ok": true}
				)
			else:
				_seed_movable_plaza_props(tile_map)
	tile_nav = IsleTileNavScript.new()
	tile_nav.setup(tile_map)
	sea_field.rebuild(tile_map, tile_nav)
	diving.restore_otter_if_pending(clock.get_current_day_key(), clock.high_water_day_key, sea_field)
	_last_visitors_today_sig = ",".join(_get_visitors_today_ids())

	if villagers != null and villagers.cabin != null and tile_map != null:
		villagers.cabin.sync_biome(tile_map.is_lake())
	_sync_nook_miles_context(true)
	_last_miles_claimable_n = nook_miles.count_claimable_total() if nook_miles != null else 0
	if villagers.manager_only and not villagers.manager_name.is_empty():
		db.npcs[IsleVillagersScript.MANAGER_ID]["name"] = villagers.manager_name
	if startup_ui != null:
		return {"preview_pending": true}
	if not _startup_select_mode and onboarding.phase != IsleOnboardingScript.PHASE_CHECKIN:
		if not ValleyResidentActor.prepare_tool_motion():
			return {"ok": false, "reason": "resident_motion_load_failed"}
	_mount_world_and_ui(focus_slot_arg, mount_scene_landmarks())
	if OS.has_feature("web") and not _startup_select_mode:
		_prime_outdoor_materials()
	if _startup_select_mode:
		return _startup_result()
	if not disable_gateway_tcp and (resident_port > 0 or (DisplayServer.get_name() != "headless" and not OS.has_feature("web"))):
		_ensure_resident_gateway().call("start_listening_from_kernel", target_port)
	if resident_ws_url.is_empty():
		resident_ws_url = OS.get_environment("MAI_VALLEY_RESIDENT_WS").strip_edges()
	if FileAccess.file_exists("user://audio_settings.json"):
		var as_parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("user://audio_settings.json"))
		if as_parsed is Dictionary:
			var as_d := as_parsed as Dictionary
			if resident_ws_url.is_empty():
				resident_ws_url = String(as_d.get("resident_ws_url", "")).strip_edges()
			ValleyPocketUiTheme.ensure_audio_buses()
			var amb_m_b := bool(as_d.get("ambience_muted", false))
			var sfx_m_b := bool(as_d.get("sfx_muted", false))
			var amb_lv_b := "off" if amb_m_b else String(as_d.get("ambience_volume", "medium")).strip_edges().to_lower()
			var sfx_lv_b := "off" if sfx_m_b else String(as_d.get("sfx_volume", "medium")).strip_edges().to_lower()
			ValleyPocketUiTheme.sfx_muted = sfx_m_b or (sfx_lv_b == "off")
			ValleyPocketUiTheme.apply_bus_volume_levels(amb_lv_b, sfx_lv_b)
			if game != null and game.get("nature") != null:
				game.get("nature").set("muted", amb_m_b or (amb_lv_b == "off"))
	if sky_gifts != null:
		sky_gifts.balloon_active = false
	if not disable_gateway_tcp and not resident_ws_url.is_empty():
		_ensure_resident_gateway().call("connect_ws_relay", resident_ws_url)
	if game != null and game.get("catalog") != null and game.get("catalog").has_method("prune_unused_glb_cache"):
		game.get("catalog").call("prune_unused_glb_cache")
	_is_booted = true
	if not _startup_select_mode and session != null and not session.volatile_mode and get_tree() != null:
		get_tree().auto_accept_quit = false
	hero_life.resume(self)
	if not is_interior_active() and onboarding.phase != IsleOnboardingScript.PHASE_CHECKIN:
		_trigger_critter_refresh(true)

	if onboarding.phase == IsleOnboardingScript.PHASE_CHECKIN:
		ui_root.onboarding_ui.can_return_to_saves = _created_from_save_select or save_store.list_slots().size() > 1
		ui_root.onboarding_ui.open_checkin()
	elif onboarding.phase == IsleOnboardingScript.PHASE_LANDED_DOCK:
		_trigger_arrival_greeting()
	elif onboarding.phase == IsleOnboardingScript.PHASE_ACTIVE and villagers.manager_only:
		var boot_hr := int(clock.get_datetime().get("hour", 10))
		if not villagers.cabin_pending and autonomy != null and autonomy.get_owner(IsleVillagersScript.MANAGER_ID) == "autonomy":
			autonomy.sync_partner_schedule_on_boot_or_jump(IsleVillagersScript.MANAGER_ID, villagers, tile_map, world_props, clock.get_current_day_key(), boot_hr)
	if bool(open_res.get("recovered_from_backup", false)):
		ui_root.show_toast("主存档异常，已以只读模式打开备份")

	return {"ok": true, "slot": slot, "seed": session.world_seed, "layout_id": tile_map.layout_id, "phase": onboarding.phase, "migrated_from": int(open_res.get("migrated_from", 0))}


func finish_startup_preview(startup_ui: IsleUiRootScript, visuals: Dictionary) -> Dictionary:
	if not _startup_select_mode or _is_booted or _shutdown_done:
		return {"ok": false, "reason": "invalid_startup_preview"}
	_mount_world_and_ui("", visuals, startup_ui)
	return _startup_result()


func _startup_result() -> Dictionary:
	return {"ok": true, "slot": "", "startup_save_select": true, "slot_count": ui_root.save_manager_modal.slots.size()}


# WebGL2 links programs on first draw. Keep the StandardMaterial variants
# alive after the one-shot viewport goes away. The catalog and actor rig
# already own the two custom shaders.
func _prime_outdoor_materials() -> void:
	var fish := StandardMaterial3D.new()
	fish.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fish.cull_mode = BaseMaterial3D.CULL_DISABLED
	fish.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var snow := StandardMaterial3D.new()
	snow.vertex_color_use_as_albedo = true
	snow.emission_enabled = true
	var pixel := StandardMaterial3D.new()
	pixel.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	_outdoor_materials.assign([fish, pixel, snow, terrain_chunks.mat_mist])
	var preview := SubViewport.new()
	preview.name = "OutdoorWarmup"
	preview.size = Vector2i(8, 8)
	preview.own_world_3d = true
	preview.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(preview)
	var camera := Camera3D.new()
	camera.position.z = 2.0
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 2.0
	preview.add_child(camera)
	_draw_outdoor_variants(preview)
	RenderingServer.frame_post_draw.connect(preview.queue_free, CONNECT_ONE_SHOT)


func _draw_outdoor_variants(preview: SubViewport) -> void:
	# The first walk behind a tree switches the whole palette to a discard
	# shader. Prime regular and instanced meshes, with and without a local light.
	var cutaway := ShaderMaterial.new()
	cutaway.shader = world_props.catalog.toon_shader
	cutaway.set_shader_parameter("palette_tex", world_props.catalog.palette_tex)
	var actor := ShaderMaterial.new()
	actor.shader = VoxelActorRig.PaintShader
	actor.set_shader_parameter("solid", true)
	var sun := DirectionalLight3D.new()
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 4.0
	preview.add_child(sun)
	var lamp := OmniLight3D.new()
	lamp.position = Vector3(0.75, 0, 0.4)
	lamp.omni_range = 0.9
	preview.add_child(lamp)
	var samples := _outdoor_materials + world_props.outdoor_material_samples()
	samples.append(cutaway)
	var quad := QuadMesh.new()
	quad.size = Vector2(0.2, 0.2)
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.mesh = quad
	batch.instance_count = 1
	batch.set_instance_transform(0, Transform3D.IDENTITY)
	# Only the right column intersects the lamp, even for unshaded materials
	# whose WebGL programs also depend on the renderer's local-light flags.
	for x in [-0.65, 0.65]:
		for i in samples.size():
			var part := MeshInstance3D.new()
			part.mesh = quad
			part.material_override = samples[i]
			part.position = Vector3(x, (i + 0.5) * 2.0 / samples.size() - 1.0, 0.3)
			preview.add_child(part)
		for mat in [cutaway, actor]:
			var group := MultiMeshInstance3D.new()
			group.multimesh = batch
			group.material_override = mat
			group.position = Vector3(x * 0.58, 0.25 if mat == cutaway else -0.25, 0.3)
			preview.add_child(group)


func _mount_world_and_ui(focus_slot_arg: String, visuals: Dictionary, startup_ui: IsleUiRootScript = null) -> void:
	_mount_scene_objects(visuals)
	if villagers.manager_only:
		camera_rig.set_follow_actor(true)
	if not _startup_select_mode and session != null and not session.volatile_mode and _has_saved_maibot_config(session.slot_name):
		_ensure_maibot_companion()
	_dev_free_wardrobe = _resolve_initial_free_wardrobe(_harbor_boot_args)
	_install_web_lifecycle_hooks()
	_mount_ui(startup_ui)
	if ui_root != null:
		ui_root.set_free_wardrobe_enabled(_dev_free_wardrobe, false)
	event_bus.transaction_committed.connect(_on_transaction_committed)
	if _startup_select_mode:
		_is_booted = true
		frame_checkin_harbor_vista(true)
		if startup_ui == null:
			ui_root.open_save_manager_startup(save_store, focus_slot_arg)
		else:
			ui_root.save_manager_modal._emit_selected_biome_preview()


func _validate_cross_module_consistency() -> String:
	if tile_map.landmarks.is_empty():
		return "corrupt_existing_save_missing_landmarks"
	var tent_placement: Dictionary = {}
	var tent_count := 0
	for pv in tile_map.placements.values():
		var pd := pv as Dictionary
		var pk := String(pd.get("kind", ""))
		if pk == "player_tent" or pk == "player_house":
			tent_count += 1
			tent_placement = pd
	if villagers.manager_only:
		if onboarding.phase not in [IsleOnboardingScript.PHASE_LANDED_DOCK, IsleOnboardingScript.PHASE_ACTIVE]:
			return "corrupt_manager_arrival_phase"
		if onboarding.phase == IsleOnboardingScript.PHASE_ACTIVE:
			if not onboarding.relocation_paid or onboarding.relocation_debt_miles != 0 or onboarding.relocation_debt_bells != 0:
				return "corrupt_manager_arrival_debt"
			if villagers.cabin_pending and pockets.count_item("partner_cabin_kit") != 1:
				return "corrupt_pending_cabin_missing_kit"
		elif onboarding.phase == IsleOnboardingScript.PHASE_LANDED_DOCK:
			if pockets.count_item("partner_cabin_kit") != 0:
				return "corrupt_landed_dock_unexpected_cabin_kit"
	if tent_count > 1:
		return "corrupt_duplicate_player_home_placement"
	if onboarding.phase == IsleOnboardingScript.PHASE_CHECKIN:
		if (nook_miles.get_stat("days_visited") > 0) or (wallet.miles > 0) or (onboarding.player_tent_cell != Vector2i(-1, -1)) or not tent_placement.is_empty():
			return "corrupt_inconsistent_checkin_phase"
	elif onboarding.phase == IsleOnboardingScript.PHASE_LANDED_DOCK:
		if onboarding.player_tent_cell != Vector2i(-1, -1) or not tent_placement.is_empty():
			return "corrupt_landed_dock_unexpected_tent"
	elif onboarding.tent_pending:
		if not villagers.manager_only or not tent_placement.is_empty() or home.stage != 0 or home.pending_upgrade_stage >= 0:
			return "corrupt_pending_tent_home"
		if pockets.count_item("camp_tent_kit") != 1:
			return "corrupt_pitch_tent_missing_kit"
	elif onboarding.phase == IsleOnboardingScript.PHASE_PITCH_TENT:
		if pockets.count_item("camp_tent_kit") < 1:
			return "corrupt_pitch_tent_missing_kit"
		if onboarding.player_tent_cell != Vector2i(-1, -1) or not tent_placement.is_empty():
			return "corrupt_pitch_tent_unexpected_tent"
	elif onboarding.phase in [IsleOnboardingScript.PHASE_GATHER_CAMPFIRE, IsleOnboardingScript.PHASE_NAMING_CEREMONY, IsleOnboardingScript.PHASE_DAY1_SLEEP, IsleOnboardingScript.PHASE_ACTIVE]:
		if tent_placement.is_empty():
			return "corrupt_missing_player_tent_placement"
		if int(tent_placement.get("cx", -1)) != onboarding.player_tent_cell.x or int(tent_placement.get("cz", -1)) != onboarding.player_tent_cell.y:
			return "corrupt_player_tent_coord_mismatch"
		var tp_w := maxi(3, int(tent_placement.get("w", 3)))
		var tp_h := maxi(3, int(tent_placement.get("h", 3)))
		if not tile_map.in_bounds(onboarding.player_tent_cell.x + int(tp_w / 2), onboarding.player_tent_cell.y + tp_h):
			return "corrupt_player_tent_entrance_oob"
		var tk := String(tent_placement.get("kind", ""))
		if home != null and home.stage >= 1:
			if tk != "player_house":
				return "corrupt_home_stage_placement_kind_mismatch"
			if not tent_placement.has("house_stage") or int(tent_placement.get("house_stage", -1)) != home.stage:
				return "corrupt_home_stage_mismatch"
		elif home != null and home.stage == 0 and tk != "player_tent":
			return "corrupt_tent_stage_placement_kind_mismatch"
	if closet != null and designs != null:
		for wk in closet.worn_design.keys():
			var did := String(closet.worn_design[wk])
			if not did.is_empty() and designs.get_slot_by_id(did).is_empty():
				return "corrupt_dangling_worn_design"
	if villagers.manager_only and onboarding.phase == IsleOnboardingScript.PHASE_ACTIVE:
		if not island_eval.island_designer_unlocked or not onboarding.is_app_unlocked("designer"):
			return "corrupt_missing_homestead_designer"
	elif concert != null and concert.debut_played:
		if island_eval != null and not island_eval.island_designer_unlocked:
			return "corrupt_concert_designer_mismatch"
		if onboarding != null and onboarding.phone_unlocked and not onboarding.is_app_unlocked("designer"):
			return "corrupt_concert_phone_designer_mismatch"
	if island_eval != null and island_eval.golden_can_diy_granted and diy != null and not diy.is_learned("diy_golden_watering_can"):
		return "corrupt_golden_can_diy_missing"
	if concert != null and db != null:
		for tid in concert.jukebox_tracks:
			if not db.songs_by_id.has(tid):
				return "corrupt_unknown_jukebox_song"
		if not concert.active_indoor_song_id.is_empty() and not db.songs_by_id.has(concert.active_indoor_song_id):
			return "corrupt_unknown_active_jukebox_song"
	if terraforming != null:
		var tf_errs := terraforming.validate_state(tile_map)
		if not tf_errs.is_empty():
			return "corrupt_m7_terraforming_%s" % tf_errs[0]
		if island_eval != null and not island_eval.island_designer_unlocked:
			if terraforming.helmet_on:
				return "corrupt_helmet_without_designer"
			if not terraforming.unlocked_permits.is_empty():
				return "corrupt_permits_without_designer"
	if flora_genetics != null:
		var fg_errs := flora_genetics.validate_state(tile_map, db)
		if not fg_errs.is_empty():
			return "corrupt_m7_flora_%s" % fg_errs[0]
	if farming != null:
		var fm_errs := farming.validate_state(tile_map)
		if not fm_errs.is_empty():
			return "corrupt_m7_farming_%s" % fm_errs[0]
	if gyroids != null:
		var gy_errs := gyroids.validate_state(tile_map)
		if not gy_errs.is_empty():
			return "corrupt_m7_gyroids_%s" % gy_errs[0]
	if cafe != null:
		var cf_errs := cafe.validate_state(tile_map)
		if not cf_errs.is_empty():
			return "corrupt_m7_cafe_%s" % cf_errs[0]
	if villagers != null:
		var v_errs := villagers.validate_state(clock, tile_map)
		if not v_errs.is_empty():
			return "corrupt_villagers_%s" % v_errs[0]
	if seasonal_events != null:
		var se_errs := seasonal_events.validate_state(designs, db, villagers, clock)
		if not se_errs.is_empty():
			return "corrupt_m8_seasonal_%s" % se_errs[0]
	return ""


var _fishing_quota_world_id: String = ""


func _on_session_world_imported() -> void:
	_terraform_cells.clear()
	_terraform_acres.clear()
	_cancel_fell_tree_sequence()
	if nook_miles != null:
		harbor_identity = nook_miles.harbor_identity
		if _harbor_net != null:
			_harbor_net.harbor_identity = harbor_identity
		if _harbor_peers != null:
			_harbor_peers.harbor_identity = harbor_identity
		if _harbor_shared_items != null:
			_harbor_shared_items.harbor_identity = harbor_identity
	if sky_gifts != null:
		sky_gifts.balloon_active = false
	if fishing != null and session != null:
		if _fishing_quota_world_id != session.world_id:
			_fishing_quota_world_id = session.world_id
			fishing.reset_runtime()
			if clock != null and critterpedia != null:
				fishing.sync_daily_quota(clock.get_current_day_key(), critterpedia.daily_fish_spawn_day_key, critterpedia.daily_fish_spawn_count)
	if diving != null and clock != null and sea_field != null:
		var anchor := player_actor.current_anchor_pos if player_actor != null else Vector3.ZERO
		diving.restore_otter_if_pending(clock.get_current_day_key(), clock.high_water_day_key, sea_field, anchor)
		if world_props != null:
			world_props.sync_m5_world_effects(diving, designs)
	if db != null and villagers != null and villagers.manager_only and not villagers.manager_name.is_empty():
		if db.npcs.has(IsleVillagersScript.MANAGER_ID):
			db.npcs[IsleVillagersScript.MANAGER_ID]["name"] = villagers.manager_name
	if designs != null and designs.has_method("bind_ugc_registry"):
		designs.call("bind_ugc_registry", ugc_registry)
	if nook_stop != null and nook_stop.has_method("sync_atelier_unlocks"):
		nook_stop.call("sync_atelier_unlocks", ugc_registry, designs)
	if villagers != null and villagers.cabin != null and tile_map != null:
		villagers.cabin.sync_biome(tile_map.is_lake())
	if swim_state != null:
		swim_state.set_active_outdoor_map(_active_outdoor_map())
	if companion_moment != null:
		companion_moment.reset_runtime()
	if duo_micro_events != null:
		duo_micro_events.reset_runtime()
	_sync_exhibition_season_runtime()
	_refresh_player_closet_appearance()
	_sync_almanac_context()
	_ctx_prompt_sig = ""
	_indoor_ctx_prompt_sig = ""
	if terrain_chunks != null:
		terrain_chunks.reset_predictive_pregen()
	if world_props != null:
		world_props.reset_predictive_tree_prewarm()


func _on_session_world_rolled_back() -> void:
	_cancel_fell_tree_sequence()
	if sky_gifts != null:
		sky_gifts.balloon_active = false
	if diving != null and clock != null and sea_field != null:
		var anchor := player_actor.current_anchor_pos if player_actor != null else Vector3.ZERO
		diving.restore_otter_if_pending(clock.get_current_day_key(), clock.high_water_day_key, sea_field, anchor)
		if world_props != null:
			world_props.sync_m5_world_effects(diving, designs)
	if db != null and villagers != null and villagers.manager_only and not villagers.manager_name.is_empty():
		if db.npcs.has(IsleVillagersScript.MANAGER_ID):
			db.npcs[IsleVillagersScript.MANAGER_ID]["name"] = villagers.manager_name
	if nook_stop != null and nook_stop.has_method("sync_atelier_unlocks"):
		nook_stop.call("sync_atelier_unlocks", ugc_registry, designs)
	if companion_moment != null:
		companion_moment.reset_runtime()
	if duo_micro_events != null:
		duo_micro_events.reset_runtime()
	_refresh_player_closet_appearance()
	_sync_almanac_context()
	_ctx_prompt_sig = ""
	_indoor_ctx_prompt_sig = ""
	if terrain_chunks != null:
		terrain_chunks.reset_predictive_pregen()
	if world_props != null:
		world_props.reset_predictive_tree_prewarm()


func _tag_fruit_trees(fruit_id: String) -> void:
	for pid_k in tile_map.placements.keys():
		var p: Dictionary = tile_map.placements[pid_k] as Dictionary
		if IsleTreesScript.is_fruit_tree(p):
			if String(p.get("kind", "")) == "palm_tree":
				p["fruit_id"] = "fruit_coconut"
				p["fruit_count"] = int(p.get("fruit_count", 3))
			else:
				p["fruit_id"] = fruit_id
				p["fruit_count"] = 3
			tile_map.placements[pid_k] = p


func _wrap_module(obj: RefCounted, p_map: Variant = null, p_db: Variant = null, p_extra: Variant = null, p_extra2: Variant = null) -> RefCounted:
	var w := _ModuleAdapter.new()
	w.target = obj
	w.map_ref = p_map
	w.db_ref = p_db
	w.extra_ref = p_extra
	w.extra2_ref = p_extra2
	return w


class _ModuleAdapter extends RefCounted:
	var target: RefCounted
	var map_ref: Variant = null
	var db_ref: Variant = null
	var extra_ref: Variant = null
	var extra2_ref: Variant = null
	func export_state() -> Dictionary:
		return target.call("to_dict") as Dictionary
	func import_state(d: Dictionary) -> void:
		target.call("from_dict", d)
	func reset_fresh(p_seed: int = 0) -> void:
		if target.has_method("reset_fresh"):
			var argc := 0
			for ml in target.get_method_list():
				if String(ml.get("name", "")) == "reset_fresh":
					argc = (ml.get("args", []) as Array).size()
					break
			if argc >= 1:
				target.call("reset_fresh", p_seed)
			else:
				target.call("reset_fresh")
		else:
			target.call("from_dict", {})
	func validate_state() -> Array[String]:
		if target.has_method("validate_state"):
			if map_ref != null and db_ref != null and extra_ref != null and extra2_ref != null:
				return target.call("validate_state", map_ref, db_ref, extra_ref, extra2_ref) as Array[String]
			if map_ref != null and db_ref != null and extra_ref != null:
				return target.call("validate_state", map_ref, db_ref, extra_ref) as Array[String]
			if map_ref != null and db_ref != null:
				return target.call("validate_state", map_ref, db_ref) as Array[String]
			if map_ref != null:
				return target.call("validate_state", map_ref) as Array[String]
			return target.call("validate_state") as Array[String]
		return []


var _in_clock_guard: bool = false


func _guard_clock_before_economic_op() -> void:
	## Enforces DST-immune UTC rollback detection AND 05:00 forward day-rollover before ANY economic op.
	if _in_clock_guard or clock == null or session == null or session.read_only or session.commit_unknown_locked:
		return
	_in_clock_guard = true
	var can_rollover := (onboarding == null or onboarding.phase != IsleOnboardingScript.PHASE_CHECKIN) and not is_away_from_main_island()
	if clock.observe_now():
		if can_rollover:
			check_and_apply_day_rollover()
		else:
			var ev_rb := clock.evaluate_rollover()
			session.commit_op("system", "utc_rollback_guard", func() -> Dictionary:
				clock.apply_rollover_evaluation(ev_rb)
				return {"ok": true}
			)
	elif can_rollover and clock.get_current_day_key() > clock.high_water_day_key:
		check_and_apply_day_rollover()
	_in_clock_guard = false


func check_and_apply_day_rollover(is_offline_boot: bool = false) -> Dictionary:
	# Pause ordinary daily rollover during PHASE_CHECKIN, Mystery Island Tour, or Harbor Excursion (Opus Invariant #1)!
	if onboarding != null and onboarding.phase == IsleOnboardingScript.PHASE_CHECKIN:
		return {"ok": true, "rolled": false}
	if mystery_tour != null and mystery_tour.is_active:
		return {"ok": true, "rolled": false, "deferred_on_tour": true}
	if is_visiting_home():
		return {"ok":true,"rolled":false,"deferred_on_visit":true}
	if is_on_harbor():
		if clock != null:
			var ev_hb := clock.evaluate_rollover()
			if bool(ev_hb.get("needs_commit", false)) or int(ev_hb.get("delta_days", 0)) > 0:
				harbor_excursion.deferred_rollover_pending = true
		return {"ok": true, "rolled": false, "deferred_on_harbor": true}
	if clock == null or session == null or session.read_only or session.commit_unknown_locked:
		return {"ok": true, "rolled": false}
	clock.observe_now()
	var ev := clock.evaluate_rollover()
	if not bool(ev.get("needs_commit", false)):
		return {"ok": true, "rolled": false}
	var res := session.commit_op("system", "day_rollover", func() -> Dictionary:
		var sum := IsleDayRolloverScript.apply_rollover_days(clock, tile_map, trees, nook_miles, db, session.world_seed, ev, rocks_dig, sky_gifts, diy, _m3_bundle())
		if not bool(sum.get("ok", true)):
			return {"ok": false, "reason": String(sum.get("reason", "day_rollover_failed")), "summary": sum}
		if (not is_offline_boot) and int(sum.get("life_marks_archived_count", 0)) > 0 and villagers != null and villagers.manager_only:
			villagers.life.record(self, "life_marks", "跨日自动归档了 %d 处生活印记（+%d 印记）" % [int(sum["life_marks_archived_count"]), int(sum.get("life_marks_archived_reward", 0))], {"count": int(sum["life_marks_archived_count"]), "reward": int(sum.get("life_marks_archived_reward", 0))})
		var cabin_used_by_day: Dictionary = {}
		if villagers.manager_only and villagers.cabin != null:
			for cid_k in villagers.cabin.inbound.keys():
				var due_d := int(villagers.cabin.inbound[cid_k])
				var qty_c := maxi(1, int(villagers.cabin.quantities.get(cid_k, 1)))
				cabin_used_by_day[due_d] = int(cabin_used_by_day.get(due_d, 0)) + qty_c
			for ord_v in villagers.cabin.orders:
				if ord_v is Dictionary:
					var due_o := int((ord_v as Dictionary).get("due", 0))
					cabin_used_by_day[due_o] = int(cabin_used_by_day.get(due_o, 0)) + 1
			villagers.cabin.deliver(clock.high_water_day_key, mailbox, db)
		if home != null and home.renovation != null:
			var boat_res := home.renovation.settle_boat_deliveries(clock.high_water_day_key, villagers.cabin if villagers != null else null, cabin_used_by_day)
			if int(boat_res.get("delivered_total", 0)) > 0:
				sum["renovation_materials_delivered"] = boat_res.get("by_item", {})
			var deliv_res := home.renovation.check_and_deliver_construction(home, tile_map, onboarding, db, clock, mailbox)
			if bool(deliv_res.get("delivered", false)):
				if home.stage >= 1 and onboarding != null and onboarding.phone_unlocked and island_eval != null:
					island_eval.island_designer_unlocked = true
					onboarding.unlock_app("designer")
				if nook_miles != null:
					nook_miles.record_stat("homestead_projects_built", 1)
				var ref_r := _reconcile_persisted_home_refs_after_delivery()
				deliv_res["woke_bed"] = bool(ref_r.get("woke_bed", false))
				sum["renovation_delivered"] = deliv_res
		if tile_map != null and not tile_map.write_fence and db != null:
			var dt_ro := clock.get_datetime()
			var ro_w := IsleWeatherScript.sample_at(session.world_seed, clock.get_local_unix_sec(), clock.hemisphere, tile_map.is_lake())
			var creel_ro := IsleFishingScript.rollover_lake_creels(
				tile_map,
				db,
				session.world_seed,
				clock.get_current_day_key(),
				clock.hemisphere,
				int(dt_ro.get("month", 6)),
				bool(ro_w.get("is_raining_liquid", false)),
				ro_w
			)
			if int(creel_ro.get("resolved", 0)) > 0:
				sum["lake_creels_resolved"] = int(creel_ro.get("resolved", 0))
		_sync_exhibition_season_runtime()
		return {"ok": true, "summary": sum}
	)
	if bool(res.get("ok", false)):
		CabinUi.refresh(self)
		if swim_state != null and swim_state.is_in_water():
			force_land_from_swim()
		var sum_d: Dictionary = res.get("summary", {}) as Dictionary
		if not is_offline_boot and int(sum_d.get("flowers_bred", 0)) > 0 and companion_moment != null:
			var hyb_t := IsleDuoMicroEventsScript.find_shared_discovery_target(self, player_actor.current_anchor_pos if player_actor != null else Vector3.ZERO, 64.0)
			if String(hyb_t.get("discovery_kind", "")) == "hybrid":
				companion_moment.trigger_show_and_tell(self, "hybrid_bloom", {"item_id": String(hyb_t.get("item_id", ""))})
		var t_acres: Array = sum_d.get("touched_acres", []) as Array
		if not t_acres.is_empty():
			if terrain_chunks != null:
				terrain_chunks.sync_grid_data_texture()
			for ac_v in t_acres:
				var ac := ac_v as Vector2i
				if terrain_chunks != null:
					terrain_chunks.rebuild_acre(ac.x, ac.y)
			if tile_nav != null:
				tile_nav.patch_acres(t_acres)
			if sea_field != null:
				sea_field.rebuild(tile_map, tile_nav)
			if world_props != null:
				world_props.sync_bridges()
		if bool(sum_d.get("hall_upgraded", false)) and world_props != null:
			world_props.rebuild_landmarks(onboarding, town_hall, villagers)
			_sync_main_island_npcs()
		if sum_d.get("renovation_delivered") is Dictionary:
			_on_house_renovation_delivered_visual(sum_d["renovation_delivered"] as Dictionary)
		_sync_rain_crop_watering_if_raining()
		event_bus.day_rolled_over.emit(clock.get_current_day_key(), int(ev.get("delta_days", 0)))
		_apply_season_visuals()
		_sync_almanac_context()
		if world_props != null and player_actor != null:
			var pc := IsleTileMapScript.world_to_cell(player_actor.current_anchor_pos.x, player_actor.current_anchor_pos.z)
			world_props.sync_active_props(IsleTileMapScript.cell_to_acre(pc.x, pc.y), 1, true)
			if int(ev.get("delta_days", 0)) > 0 and (not is_interior_active()) and villagers != null and villagers.manager_only and not villagers.cabin_pending and autonomy != null:
				autonomy.sync_partner_schedule_on_boot_or_jump(IsleVillagersScript.MANAGER_ID, villagers, tile_map, world_props, clock.get_current_day_key(), int(clock.get_datetime().get("hour", 10)))
			_sync_main_island_npcs()
			world_props.sync_m5_world_effects(diving, designs)
			_sync_world_visual_hooks()
		if ui_root != null:
			ui_root.refresh_all_views()
	return res


func mount_scene_landmarks() -> Dictionary:
	var sub_vp: SubViewport = game.get("sub_viewport") as SubViewport if game != null else null
	var loader: ValleySceneLoader = game.get("scene_loader") as ValleySceneLoader if game != null else null
	var cat: ValleyCatalog = game.get("catalog") as ValleyCatalog if game != null else null
	var old_tg: Node = game.get("terrain_grid") as Node if game != null else null
	var old_flat: Node = game.get("flat_ground_root") as Node if game != null else null
	var old_flora: Node = game.get("flora_scatter") as Node if game != null else null
	var mat_g: ShaderMaterial = game.get("mat_ground_shared") as ShaderMaterial if game != null else null

	if loader != null:
		loader.clear_scene()
	if old_tg != null and old_tg.has_method("deactivate"):
		old_tg.call("deactivate")
	if old_flat is Node3D:
		(old_flat as Node3D).visible = false
	if old_flora is Node3D:
		(old_flora as Node3D).visible = false

	# Pause legacy gameplay/HUD/autonomy completely in formal Isle mode & stop legacy Resident Gateway (prevents 19780 port hijack!)
	for pname in ["pocket_hud", "command_input", "gameplay_runtime", "autonomy_director"]:
		var node_v: Variant = game.get(pname) if game != null else null
		if node_v is CanvasItem:
			(node_v as CanvasItem).visible = false
		if node_v is Node:
			var nd := node_v as Node
			nd.set_process(false)
			nd.set_process_unhandled_input(false)
			nd.process_mode = Node.PROCESS_MODE_DISABLED
		if pname == "gameplay_runtime" and node_v is Node:
			var lgw: Variant = (node_v as Node).get("gateway")
			if lgw is Node:
				if (lgw as Node).has_method("stop_listening"):
					(lgw as Node).call("stop_listening")
				(lgw as Node).set_process(false)
				(lgw as Node).process_mode = Node.PROCESS_MODE_DISABLED
			var lwv: Variant = (node_v as Node).get("world_visuals")
			if lwv is Node:
				(lwv as Node).set_process(false)
				(lwv as Node).visible = false
				(lwv as Node).process_mode = Node.PROCESS_MODE_DISABLED

	_world_root = Node3D.new()
	_world_root.name = "IsleWorldRoot"
	if sub_vp != null:
		sub_vp.add_child(_world_root)
	else:
		add_child(_world_root)

	_outdoor_root = Node3D.new()
	_outdoor_root.name = "IsleOutdoorRoot"
	_world_root.add_child(_outdoor_root)

	var init_vis := _resolve_visual_season_state()
	var init_season := String(init_vis["season_id"])
	var init_sakura := bool(init_vis["sakura_tinted"])

	terrain_chunks = IsleTerrainChunksScript.new()
	terrain_chunks.name = "IsleTerrainChunks"
	_outdoor_root.add_child(terrain_chunks)
	terrain_chunks.setup(tile_map, cat, mat_g)

	world_props = IsleWorldPropsScript.new()
	world_props.name = "IsleWorldProps"
	_outdoor_root.add_child(world_props)
	world_props.setup(tile_map, cat, db, init_season, init_sakura)
	world_props.camera_anchors_ready.connect(_apply_fauna_and_water_anchors)
	world_props.hero = player_actor
	_apply_season_visuals()
	_sync_world_props_ambient_flora_state()
	world_props.rebuild_landmarks(onboarding, town_hall, villagers)
	_sync_main_island_npcs()
	world_props.sync_m5_world_effects(diving, designs, ugc_registry)
	# The plaza easel is a runtime obstacle installed after the initial nav build.
	tile_nav._ensure_synced()
	return init_vis


func _mount_scene_objects(init_vis: Dictionary) -> void:
	var loader: ValleySceneLoader = game.get("scene_loader") as ValleySceneLoader if game != null else null
	var cat: ValleyCatalog = game.get("catalog") as ValleyCatalog if game != null else null
	var init_season := String(init_vis["season_id"])
	var init_sakura := bool(init_vis["sakura_tinted"])
	var is_vista_boot := _startup_select_mode or (onboarding != null and onboarding.phase == IsleOnboardingScript.PHASE_CHECKIN)
	var spawn_c := _get_initial_spawn_cell()
	var spawn_w := tile_map.cell_center_world(spawn_c.x, spawn_c.y)
	player_actor = _spawn_player_avatar(spawn_w, cat, loader, onboarding.player_preset)
	if autonomy != null:
		autonomy.bind_world_context(tile_nav, player_actor, db, cat)

	camera_rig = IsleCameraRigScript.new()
	camera_rig.name = "IsleCameraRig"
	add_child(camera_rig)
	camera_rig.setup(game, player_actor, world_props)

	# Keep a compact first frame only when the entire projected view fits.
	var init_acre := camera_rig.current_cam_acre
	var init_rad := _get_stream_radius(true)
	if is_vista_boot:
		var vista_anchor0 := _get_checkin_harbor_vista_anchor(_live_time_s)
		var vista_cell0 := IsleTileMapScript.world_to_cell(vista_anchor0.x, vista_anchor0.z)
		init_acre = IsleTileMapScript.cell_to_acre(vista_cell0.x, vista_cell0.y)
		init_rad = _get_stream_radius()
	terrain_chunks.set_active_window(init_acre, init_rad)
	world_props.set_camera_view_acre(init_acre, init_rad, true)
	_refresh_fauna_and_water_anchors(init_acre)
	if is_vista_boot:
		_last_vista_frame_sig = "%d|%d|%s|%.3f|%d|%d,%d|%d" % [
			tile_map.get_instance_id(), tile_map.reset_epoch, init_season,
			float(init_vis["snow_cover"]), 1 if init_sakura else 0,
			init_acre.x, init_acre.y, init_rad
		]
	else:
		_last_vista_frame_sig = ""

	camera_rig.stream_ground_ready = _camera_ground_ready
	camera_rig.camera_moved_acre.connect(_on_camera_moved_acre)
	camera_rig.camera_zoom_changed.connect(_on_camera_zoom_changed)

	player_controller = IslePlayerControllerScript.new()
	player_controller.name = "IslePlayerController"
	add_child(player_controller)
	player_controller.setup(game, player_actor, tile_map, tile_nav, terrain_chunks, camera_rig, event_bus)
	if player_controller.motor != null and player_controller.motor.has_method("bind_food_ecology"):
		player_controller.motor.call("bind_food_ecology", food_ecology)
	player_controller.actor_obstacles_getter = _collect_collidable_npc_actors
	player_controller.world_left_clicked.connect(_on_world_left_clicked)
	player_controller.world_brush_released.connect(_finish_brush)
	player_controller.world_right_clicked.connect(_on_world_right_clicked)
	player_controller.world_hovered.connect(_on_world_hovered)
	player_controller.pending_action_arrived.connect(_on_pending_action_arrived)
	player_controller.pending_action_aborted.connect(_on_pending_action_aborted)
	player_controller.rod_charge_started.connect(_on_rod_charge_started)
	player_controller.rod_charge_updated.connect(_on_rod_charge_updated)
	player_controller.rod_charge_released.connect(_on_rod_charge_released)
	player_controller.rod_charge_cancelled.connect(_on_rod_charge_cancelled)
	player_controller.stage_step_off_requested.connect(func() -> void: leave_harbor_photo_stage(false))

	event_bus.player_moved_acre.connect(_on_player_moved_acre)
	_sync_world_visual_hooks()
	_sync_player_handheld_prop()

	if game != null:
		game.set("cam_yaw_deg", 0.0)
		game.set("cam_base_yaw_deg", 0.0)
		if game.has_method("set_solar_hour"):
			game.call("set_solar_hour", clock.get_hour_float())
	if ui_root != null and ui_root.hud != null:
		ui_root.hud.is_raining = is_currently_raining()
		ui_root.hud.queue_redraw()
	_sync_isle_atmosphere(true)


func _sync_world_visual_hooks() -> void:
	if world_props == null:
		return
	if terrain_chunks != null and terrain_chunks.mat_ground != null:
		var focus_w := camera_rig.locked_target_pos if (camera_rig != null and not camera_rig.indoor_mode) else (player_actor.current_anchor_pos if player_actor != null else Vector3.ZERO)
		world_props.sync_ground_building_rects(terrain_chunks.mat_ground, focus_w)
	if mailbox != null:
		world_props.set_mailbox_flag_raised(mailbox.badge_count() > 0)


# A resident can borrow a tool for one motion without changing the player's equipped slot.
func _sync_player_handheld_prop(temporary_slot: int = -1) -> void:
	_temporary_tool_visible = false
	if player_actor == null or pockets == null:
		return
	var cat: ValleyCatalog = game.get("catalog") as ValleyCatalog if game != null else null
	if cat == null and _interior_stage != null:
		cat = _interior_stage.catalog
	if cat == null and world_props != null:
		cat = world_props.catalog
	if cat == null:
		return
	if hero_life.activity == "read" or not hero_life.book_source.is_empty():
		if player_actor.equipped_prop_id != "book":
			player_actor.equip_handheld_prop(cat, "book")
		return
	if hero_life.local(self) and not hero_life.micro_prop.is_empty() and (not hero_life.activity.is_empty() or _outdoor_seated) and (villagers == null or not villagers.manager_only or villagers.life.mode == "awake"):
		if player_actor.equipped_prop_id != hero_life.micro_prop:
			player_actor.equip_handheld_prop(cat, hero_life.micro_prop)
		return
	var in_water_now := swim_state != null and swim_state.is_in_water()
	var awake_now := not (villagers.manager_only and villagers.life.mode != "awake")
	var in_cafe_now = is_interior_active() and interior_stage.site_id == "cafe_shop"
	var eq := pockets.get_slot(temporary_slot) if temporary_slot >= 0 else pockets.get_equipped_item()
	var eq_prop := IsleItemModelForgeScript.resolve_handheld_prop_id_for_slot(eq, db) if not eq.is_empty() else ""
	if not in_water_now and awake_now:
		if in_cafe_now and not _active_cafe_dine_in_prop.is_empty():
			if player_actor.equipped_prop_id != _active_cafe_dine_in_prop:
				player_actor.equip_handheld_prop(cat, _active_cafe_dine_in_prop)
			_sync_harbor_held_state()
			return
		if IsleItemModelForgeScript.is_cafe_cup_prop(eq_prop) and (in_cafe_now or (not is_interior_active())):
			if player_actor.equipped_prop_id != eq_prop:
				player_actor.equip_handheld_prop(cat, eq_prop)
			_sync_harbor_held_state()
			return
	if _outdoor_seated or (is_interior_active()) or in_water_now or not awake_now:
		player_actor.equip_handheld_prop(cat, "")
		_sync_harbor_held_state()
		return
	if eq.is_empty():
		var ambient_prop := ""
		if temporary_slot < 0 and villagers != null and villagers.manager_only and onboarding != null and onboarding.phase == "active" and hero_life.local(self) and hero_life.player_hold <= 0.0 and not hero_life.angling:
			if is_currently_raining():
				ambient_prop = "umbrella"
			else:
				var hr_amb := _get_effective_isle_render_hour()
				if hr_amb >= 18.5 or hr_amb < 5.5:
					ambient_prop = "hand_lantern"
		if player_actor.equipped_prop_id != ambient_prop:
			player_actor.equip_handheld_prop(cat, ambient_prop)
			if ambient_prop == "umbrella":
				player_actor.set_meta("auto_rain_umbrella", true)
		_sync_harbor_held_state()
		return
	var paint_r := IsleItemModelForgeScript.tool_paint_ramp_for_variant(String(eq.get("variant", "")))
	player_actor.equip_handheld_prop(cat, eq_prop, 0, paint_r)
	_temporary_tool_visible = temporary_slot >= 0 and temporary_slot != pockets.equipped_slot
	_sync_harbor_held_state()


func is_in_harbor_cafe() -> bool:
	return is_on_harbor() and is_interior_active() and _interior_stage.site_id == "cafe_shop"


func get_harbor_cafe_occupant_count() -> int:
	if not is_on_harbor():
		return 0
	var peer_cnt = _harbor_peers.get_zone_peer_count("cafe") if _harbor_peers != null else 0
	return peer_cnt + (1 if is_in_harbor_cafe() else 0)


func _sync_harbor_cafe_outdoor_presence() -> void:
	if not is_on_harbor() or world_props == null or not world_props.has_method("set_harbor_cafe_occupancy"):
		return
	world_props.call("set_harbor_cafe_occupancy", get_harbor_cafe_occupant_count(), _get_effective_isle_render_hour())
	if ui_root != null and ui_root.world_bubble_overlay != null and ui_root.world_bubble_overlay.has_method("notify_actors_changed"):
		ui_root.world_bubble_overlay.notify_actors_changed()


func _sync_exhibition_season_runtime() -> void:
	if ugc_registry == null or clock == null or not ugc_registry.has_method("sync_exhibition_season"):
		return
	var dt := clock.get_datetime()
	var yr := int(dt.get("year", 2026))
	var s_id := clock.get_season_id()
	var sk := IsleUgcRegistryScript.compute_season_key(yr, s_id)
	ugc_registry.call("sync_exhibition_season", sk, s_id)


func is_on_harbor() -> bool:
	return _harbor_excursion != null and bool(_harbor_excursion.get("is_active"))


func is_home_multiplayer() -> bool:
	return home_visit.mode != ""


func is_visiting_home() -> bool:
	return home_visit.mode == HomeVisit.VISIT


func is_multiplayer_active() -> bool:
	return is_on_harbor() or is_home_multiplayer()


func multiplayer_zone() -> String:
	if not is_home_multiplayer():
		return "cafe" if is_in_harbor_cafe() else "outdoors"
	if interior_stage == null or not interior_stage.is_active:
		return "outdoors"
	if interior_stage.site_id == Cabin.SITE:
		return "cabin:" + interior_stage.room_id
	if interior_stage.site_id == "home:player":
		return "home:" + interior_stage.room_id
	return "cafe_shop" if interior_stage.site_id == "cafe_shop" else "outdoors"


func is_away_from_main_island() -> bool:
	return (mystery_tour != null and mystery_tour.is_active) or is_on_harbor() or is_visiting_home()


func get_display_clock_snapshot() -> Dictionary:
	if is_on_harbor():
		return harbor_excursion.get_display_clock_snapshot()
	return {}


func _cache_live_weather(sample: Dictionary, inputs: Array) -> Dictionary:
	sample.make_read_only()
	_last_weather_sample = sample
	_last_weather_inputs = inputs
	_weather_sample_count += 1
	return sample


func get_live_weather_sample() -> Dictionary:
	## All consumers share one immutable sample until its inputs change.
	if is_on_harbor():
		if _last_weather_sample.has("harbor_weather_seed") and _last_weather_sample["local_sec"] == _harbor_excursion.get_harbor_local_sec():
			return _last_weather_sample
		return _cache_live_weather(_harbor_excursion.sample_harbor_weather(), [])
	if clock == null or session == null:
		return _last_weather_sample.duplicate(true)
	var amap := _active_outdoor_map()
	var is_lk: bool = amap != null and amap.is_lake()
	var local_sec := clock.get_local_unix_sec()
	var phen := mystery_tour.active_phenomenon.strip_edges().to_lower() if mystery_tour != null and mystery_tour.is_active else ""
	var inputs := [session.world_seed, local_sec, clock.hemisphere, amap.get_instance_id() if amap != null else 0, is_lk, phen]
	if inputs == _last_weather_inputs:
		return _last_weather_sample
	var sample := IsleWeatherScript.sample_at(session.world_seed, local_sec, clock.hemisphere, is_lk)
	if phen == "rain" and not bool(sample.get("is_snowing", false)):
		sample["is_raining_liquid"] = true
		sample["is_precipitating_now"] = true
		sample["rain_amount"] = maxf(float(sample.get("rain_amount", 0.0)), 0.72)
		sample["weather_id"] = "summer_rain"
	elif phen == "fog":
		sample["lake_mist_mix"] = maxf(float(sample.get("lake_mist_mix", 0.0)), 0.75)
	elif phen == "meteor":
		sample["meteor"] = maxi(int(sample.get("meteor", 0)), 2)
	return _cache_live_weather(sample, inputs)


func is_currently_raining_liquid() -> bool:
	return clock != null and session != null and bool(get_live_weather_sample().get("is_raining_liquid", false))


func is_currently_snowing() -> bool:
	if clock != null and session != null:
		var sample := get_live_weather_sample()
		return bool(sample.get("is_snowing", false))
	return false


func get_low_tide_rock_pool_cells() -> Array[Vector2i]:
	return _low_tide_rock_pool_cells.duplicate()


func _resolve_live_weather_id(s_id: String = "") -> String:
	var eff_s = s_id if not s_id.is_empty() else (harbor_excursion.get_harbor_season_id() if is_on_harbor() else (clock.get_season_id() if clock != null else "summer"))
	if clock != null and session != null:
		var sample := get_live_weather_sample()
		if bool(sample.get("is_raining_liquid", false)):
			return "summer_rain"
		if bool(sample.get("is_snowing", false)) or eff_s == "winter":
			return "soft_snow"
		return String(sample.get("weather_id", "falling_leaves" if eff_s == "autumn" else "clear_pollen"))
	if eff_s == "winter":
		return "soft_snow"
	if eff_s == "autumn":
		return "falling_leaves"
	return "clear_pollen"


func _apply_season_visuals() -> void:
	if terrain_chunks == null:
		return
	var vis := _resolve_visual_season_state()
	var s_id := String(vis["season_id"])
	var snow := float(vis["snow_cover"])
	var sakura := bool(vis["sakura_tinted"])
	terrain_chunks.apply_season_state(s_id, snow)
	if world_props != null:
		world_props.set_season_state(s_id, sakura, true)
	if terrain_chunks.mat_ground != null:
		var sid_int := 0 if s_id == "spring" else (1 if s_id == "summer" else (2 if s_id == "autumn" else 3))
		terrain_chunks.mat_ground.set_shader_parameter("season_id", sid_int)
		terrain_chunks.mat_ground.set_shader_parameter("snow_cover", snow)
	var is_in := is_interior_active()
	var w_id := _resolve_live_weather_id(s_id)
	if _tabletop_bridge != null:
		var tt_w := _normalize_tabletop_weather(w_id)
		if tt_w != _tabletop_last_weather:
			_tabletop_last_weather = tt_w
			push_tabletop_world_event("world_weather_changed", {"weather": tt_w})
		var tt_tp := _resolve_tabletop_time_phase()
		if tt_tp != _tabletop_last_time_phase:
			_tabletop_last_time_phase = tt_tp
			push_tabletop_world_event("world_time_phase", {"time_phase": tt_tp})
		var tt_tide := _resolve_tabletop_tide_phase()
		if tt_tide != _tabletop_last_tide:
			_tabletop_last_tide = tt_tide
			push_tabletop_world_event("world_tide_changed", {"tide": tt_tide})
	var b_id := "autumn_ochre" if s_id == "autumn" else "meadow_summer"
	if game != null:
		var loader: ValleySceneLoader = game.get("scene_loader") as ValleySceneLoader
		if loader != null:
			loader.scene_weather = w_id
			loader.outdoor_biome = b_id
			loader.is_indoor_scene = is_in
		var ws: Variant = game.get("weather_system")
		if ws != null:
			if not is_in:
				ws.set("isle_tile_map_ref", _active_outdoor_map())
			if ws.has_method("configure_weather"):
				ws.call("configure_weather", "indoor_motes" if is_in else w_id, is_in, b_id)
			if ws.has_method("set_camera_angles"):
				ws.call("set_camera_angles", float(game.get("cam_pitch_deg")) if game.get("cam_pitch_deg") != null else -28.5, float(game.get("cam_yaw_deg")))
		if is_in and interior_stage != null and interior_stage.has_method("refresh_indoor_motes"):
			interior_stage.call("refresh_indoor_motes")
		var eff_h := _get_effective_isle_render_hour()
		var nat: Variant = game.get("nature")
		if nat != null:
			if nat.has_method("apply_isle_climate"):
				nat.call("apply_isle_climate", w_id, s_id, is_in, eff_h)
			elif nat.has_method("on_scene"):
				nat.call("on_scene")
	if ui_root != null and ui_root.hud != null:
		ui_root.hud.is_raining = is_currently_raining()
		ui_root.hud.queue_redraw()
	_sync_isle_atmosphere(true)


func _get_player_house_footprint() -> Dictionary:
	var tc := onboarding.player_tent_cell if onboarding != null else Vector2i(-1, -1)
	if tc.x < 0:
		return {"cx": -1, "cz": -1, "w": 3, "h": 3}
	var pl := tile_map.get_placement_at(tc.x, tc.y) if tile_map != null else {}
	var bw := maxi(3, int(pl.get("w", 3)))
	var bh := maxi(3, int(pl.get("h", 3)))
	return {"cx": tc.x, "cz": tc.y, "w": bw, "h": bh}


func _get_initial_spawn_cell() -> Vector2i:
	if onboarding.phase in [IsleOnboardingScript.PHASE_CHECKIN, IsleOnboardingScript.PHASE_LANDED_DOCK]:
		var at := tile_map.get_airport_tile()
		if villagers.manager_only:
			return at + Vector2i(0, 1)
		return Vector2i(at.x, at.y - 4)
	if onboarding.player_tent_cell.x >= 0:
		var fp := _get_player_house_footprint()
		return Vector2i(int(fp["cx"]) + int(int(fp["w"]) / 2), int(fp["cz"]) + int(fp["h"]))
	var spawn_arr: Array = tile_map.landmarks.get("spawn_tile", [56, 63]) as Array
	return Vector2i(int(spawn_arr[0]), int(spawn_arr[1])) if spawn_arr.size() >= 2 else Vector2i(56, 63)


func _collect_collidable_npc_actors() -> Array:
	var out: Array = []
	if is_interior_active():
		for n_v in interior_stage._indoor_npc_actors.values():
			if n_v is ValleyResidentActor and is_instance_valid(n_v) and (n_v as ValleyResidentActor).visible:
				out.append(n_v)
		return out
	if world_props != null:
		for n_v in world_props._npc_actors.values():
			if n_v is ValleyResidentActor and is_instance_valid(n_v) and (n_v as ValleyResidentActor).visible:
				out.append(n_v)
	return out


func _spawn_player_avatar(spawn_pos: Vector3, cat: ValleyCatalog, loader: ValleySceneLoader, _preset_id: String) -> ValleyResidentActor:
	var reg: ValleyCharacterRegistry = loader.character_registry if (loader != null and loader.character_registry != null) else ValleyCharacterRegistry.get_shared(cat)
	var pid := "clover"
	var base_rec := _get_player_base_recipe(pid)
	var disp_nm := onboarding.player_name if onboarding != null else "麦麦"
	var baked_rec := IsleClosetScript.bake_live_player_record(
		base_rec,
		closet if (closet != null and closet.bootstrapped) else null,
		designs,
		reg,
		disp_nm,
		"isle_player_live"
	)
	var rec: Dictionary = baked_rec if not baked_rec.is_empty() else (reg.get_character_record(pid, true) if reg != null else {})
	var act := ValleyResidentActor.new()
	act.name = "IslePlayerAvatar"
	act.symbol_only_reactions = true
	_world_root.add_child(act)
	var pitch_d := float(game.get("cam_pitch_deg")) if game != null else -28.5
	var yaw_d := float(game.get("cam_yaw_deg")) if game != null else 0.0
	if not rec.is_empty():
		var p_rec := rec.duplicate(false)
		p_rec["id"] = pid
		p_rec["name"] = disp_nm
		act.setup_resident_from_record(p_rec, spawn_pos, {}, pitch_d, yaw_d, false)
	else:
		act.setup_resident("res://assets/characters/%s_front.png" % pid, spawn_pos, {}, pitch_d, yaw_d, reg)
	act.set_occlusion_hint(true)
	act.set_meta("controller", "player")
	return act


func _water_partner_garden(cell: Vector2i) -> bool:
	if tile_map.write_fence or session.read_only or is_away_from_main_island() or autonomy.get_owner("starter_uchi") in ["player", "agent"]:
		return false
	var p := tile_map.get_ground_placement_at(cell.x, cell.y)
	if not autonomy.can_water(p, autonomy.garden_cells(tile_map)):
		return false
	var result := session.commit_op("starter_uchi", "water_garden", func() -> Dictionary:
		if p.kind == "crop":
			return farming.water_crop_area(cell, tile_map, false, "starter_uchi")
		return flora_genetics.water_flower_area(cell, tile_map, false, "starter_uchi")
	, "", {}, true)
	if result.ok and world_props != null:
		world_props.sync_active_props(IsleTileMapScript.cell_to_acre(cell.x, cell.y), 1, true)
	return result.ok


func _mount_ui(startup_ui: IsleUiRootScript = null) -> void:
	var cat: ValleyCatalog = game.get("catalog") as ValleyCatalog if game != null else null
	thumb_baker = IsleItemThumbBakerScript.new()
	thumb_baker.name = "IsleItemThumbBaker"
	add_child(thumb_baker)
	thumb_baker.setup(db, cat)

	if startup_ui != null:
		ui_root = startup_ui
	else:
		ui_root = IsleUiRootScript.new()
		ui_root.name = "IsleUiRoot"
		add_child(ui_root)
	ui_root.setup_all(db, tile_map, clock, stamina, nook_miles, onboarding, pockets, wallet, session.world_seed, get_player_cell, thumb_baker)
	ui_root._ctx["ugc_registry"] = ugc_registry
	ui_root.setup_m2(db, pockets, clock, tool_ring, diy, critterpedia, thumb_baker, cat)
	ui_root.setup_m3(db, pockets, wallet, clock, onboarding, shop, nook_stop, home, mailbox, thumb_baker)
	ui_root.set_pocket_allow_lock(villagers.manager_only)
	ui_root.set_nook_stop_residents(villagers)
	ui_root.setup_m4(db, pockets, wallet, clock, town_hall, construction, villagers, mystery_tour, autonomy, _resident_gateway, thumb_baker, cat)
	ui_root.set_harbor_excursion(_harbor_excursion)
	ui_root.setup_m5(db, closet, tailor, designs, visitors, pockets, wallet, clock, thumb_baker, town_hall)
	ui_root.setup_m6(db, island_eval, concert, home_eval, pockets, diy)
	ui_root.setup_m7(db, terraforming, cafe, wallet, pockets, thumb_baker, island_eval, session.world_seed, _get_native_flower_species(), designs)
	ui_root.setup_m8(db, seasonal_events, clock, wallet, pockets, designs, villagers, thumb_baker)
	ui_root.setup_interior(game, cat, db, pockets, home, _interior_stage, player_controller, player_actor, thumb_baker)
	ui_root.setup_outdoor_decor(game, cat, db, tile_map, _outdoor_root, player_controller, player_actor, autonomy, pockets, thumb_baker, world_props)
	ui_root.setup_camera_mode(camera_rig, onboarding, clock)
	ui_root.set_camera_capture_context(_build_camera_capture_context)
	ui_root.setup_renovation(self, cat)
	var yard_overlay := preload("res://scripts/isle/ui/isle_yard_overlay.gd").new()
	ui_root.ui_sub_viewport.add_child(yard_overlay)
	yard_overlay.setup(self)
	autonomy.water_target = _water_partner_garden
	if _tabletop_bridge != null:
		_sync_tabletop_identity_to_bridge()
		ui_root.setup_tabletop(_tabletop_bridge, _get_local_tabletop_player_id(), _get_local_tabletop_display_name())
	if companion_moment != null and companion_moment.has_signal("moment_action_requested"):
		companion_moment.moment_action_requested.connect(_on_companion_moment_action_requested)
	if _maibot_companion != null:
		ui_root.set_maibot_companion(_maibot_companion)
	if ui_root.world_bubble_overlay != null:
		ui_root.world_bubble_overlay.setup(ui_root, self)
	ui_root.capture_bubbles_suppressed.connect(_set_world_bubbles_suppressed)
	if game != null and game.has_method("set_performance_tier"):
		game.call("set_performance_tier", ui_root.get_initial_quality_mode())
	_sync_almanac_context()
	_sync_player_portraits_to_ui()
	thumb_baker.thumbnails_ready.connect(func() -> void:
		if ui_root != null:
			ui_root.refresh_all_views()
	)
	thumb_baker.mark_ready_lazy()
	ui_root.hud.villagers = villagers
	ui_root.hud.setup_camera_follow(game, ui_root, player_actor, camera_rig, self)
	if camera_rig != null:
		camera_rig.auto_follow_suppressed_checker = Callable(self, "is_camera_auto_follow_suppressed")
		if not camera_rig.follow_actor_changed.is_connected(ui_root.hud.set_camera_following):
			camera_rig.follow_actor_changed.connect(ui_root.hud.set_camera_following)
		ui_root.hud.set_camera_following(camera_rig.follow_actor)
	ui_root.hud.book_pressed.connect(func() -> void:
		if villagers.manager_only and not ui_root.is_input_blocked():
			ui_root.daily_book.open(self)
			ui_root._sync_hud_modal_flags()
	)
	ui_root.hud.wake_requested.connect(func() -> void:
		if villagers != null and villagers.manager_only and hero_life != null:
			hero_life.request_rest(self, "awake")
			if ui_root != null:
				ui_root.refresh_all_views()
	)
	ui_root.hud.cancel_building_place_requested.connect(func() -> void:
		cancel_building_place_mode(false)
	)
	if ui_root.hud.has_signal("focus_pressed"):
		ui_root.hud.focus_pressed.connect(_on_hud_focus_pressed)
	ui_root.interact_requested.connect(_on_world_interact)
	ui_root.nearby_entry_selected.connect(_on_nearby_entry_selected)
	ui_root.world_context_action_selected.connect(_dispatch_rimworld_action)
	ui_root.context_dining_action_selected.connect(_on_context_dining_action)
	ui_root.context_music_action_selected.connect(_on_context_music_action)
	ui_root.context_custom_midi_pick_requested.connect(_on_context_custom_midi_pick_requested)
	ui_root.context_habitat_action_selected.connect(_on_context_habitat_action)
	ui_root.context_exhibition_action_selected.connect(_on_context_exhibition_action)
	ui_root.pentatonic_note_played.connect(_on_pentatonic_note_played)
	ui_root.context_menu.ticket_outside_clicked.connect(_on_ticket_outside_clicked)
	ui_root.recenter_camera_requested.connect(func() -> void:
		if camera_rig != null:
			var was_following := camera_rig.follow_actor
			camera_rig.recenter_on_player(true)
			if camera_rig.follow_actor and not was_following:
				ValleyPocketUiTheme.play_sfx("confirm", self)
			elif not camera_rig.follow_actor and was_following:
				ValleyPocketUiTheme.play_sfx("select", self)
	)
	ui_root.offscreen_indicator_requested.connect(func() -> void:
		if camera_rig != null:
			camera_rig.fly_to_player_and_follow()
	)
	ui_root.pocket_action_requested.connect(_on_pocket_action)
	ui_root.phone_app_requested.connect(_on_phone_app)
	ui_root.claim_plus_requested.connect(_on_claim_plus)
	ui_root.claim_arrival_requested.connect(_on_claim_arrival_step)
	ui_root.reroll_plus_requested.connect(_on_reroll_plus)
	ui_root.miles_pin_offer_requested.connect(_on_pin_miles_offer)
	ui_root.claim_milestone_requested.connect(_on_claim_milestone)
	ui_root.claim_all_miles_requested.connect(_on_claim_all_miles)
	if ui_root.has_signal("focus_start_requested"):
		ui_root.focus_start_requested.connect(func(mins: int) -> void: start_focus_pomodoro_op(mins))
	if ui_root.has_signal("focus_cancel_requested"):
		ui_root.focus_cancel_requested.connect(func() -> void: cancel_focus_pomodoro_op())
	if ui_root.has_signal("focus_preset_selected"):
		ui_root.focus_preset_selected.connect(func(mins: int) -> void: select_focus_preset_op(mins))
	ui_root.title_changed.connect(_on_title_changed)
	ui_root.passport_profile_requested.connect(_on_passport_profile_requested)
	ui_root.checkin_completed.connect(_on_checkin_completed)
	ui_root.checkin_opened.connect(func() -> void: frame_checkin_harbor_vista(true))
	ui_root.checkin_closed.connect(func() -> void: _restore_from_checkin_vista())
	ui_root.checkin_hemisphere_changed.connect(func(hm: String) -> void: _apply_checkin_hemisphere_preview(hm))
	ui_root.checkin_region_changed.connect(func(is_lk: bool, l_idx: int) -> void: _apply_checkin_region_preview(is_lk, l_idx))
	ui_root.island_named.connect(_on_island_named)
	ui_root.tool_ring_slot_chosen.connect(_on_tool_ring_chosen)
	ui_root.tool_unequip_requested.connect(_on_tool_unequip)
	ui_root.diy_craft_requested.connect(_on_diy_craft)
	ui_root.diy_customize_requested.connect(_on_diy_customize)
	ui_root.diy_custom_craft_requested.connect(_on_diy_custom_craft)
	if ui_root.has_signal("woodcraft_sketch_save_requested"):
		ui_root.connect("woodcraft_sketch_save_requested", func(entry: Dictionary) -> void: save_woodcraft_sketch_op(entry))
	if ui_root.has_signal("woodcraft_sketch_delete_requested"):
		ui_root.connect("woodcraft_sketch_delete_requested", func(sketch_id: String) -> void: delete_woodcraft_sketch_op(sketch_id))
	ui_root.diy_open_design_requested.connect(func() -> void:
		if ui_root != null:
			ui_root.open_design_studio(_get_player_base_recipe())
	)
	ui_root.diy_open_tabletop_requested.connect(func() -> void: open_tabletop_hub())
	ui_root.tabletop_open_requested.connect(_on_tabletop_open_requested)
	ui_root.tabletop_join_requested.connect(_on_tabletop_join_requested)
	ui_root.tabletop_start_requested.connect(_on_tabletop_start_requested)
	ui_root.tabletop_action_requested.connect(_on_tabletop_action_requested)
	ui_root.tabletop_leave_requested.connect(_on_tabletop_leave_requested)
	ui_root.tabletop_invite_requested.connect(_on_tabletop_invite_requested)
	ui_root.tabletop_takeover_requested.connect(_on_tabletop_takeover_requested)
	ui_root.tabletop_box_save_requested.connect(_on_tabletop_box_save_requested)
	ui_root.tabletop_box_copy_requested.connect(_on_tabletop_box_copy_requested)
	ui_root.tabletop_box_take_to_pocket_requested.connect(func(bid: String) -> void:
		var gr := grant_tabletop_box_to_pocket(bid)
		if ui_root != null:
			ui_root.show_toast("已将桌游盒放入随身口袋" if bool(gr.get("ok", false)) else String(gr.get("toast", "口袋已满，无法放入桌游盒")))
			ui_root.refresh_all_views()
	)
	ui_root.tabletop_ensure_starter_requested.connect(func() -> void:
		ensure_starter_tabletop_box_available()
		if ui_root != null:
			ui_root.refresh_all_views()
	)
	ui_root.tabletop_modal_closed.connect(func() -> void:
		_harbor_table_ui_requested = false
		_sync_harbor_tabletop_overlay_pill()
	)
	ui_root.harbor_tabletop_reopen_requested.connect(_on_harbor_tabletop_reopen_requested)
	ui_root.harbor_tabletop_invite_response_requested.connect(_on_harbor_tabletop_invite_response)
	ui_root.stop_checkin_requested.connect(_on_stop_checkin)
	ui_root.stop_deposit_requested.connect(_on_stop_deposit)
	ui_root.stop_withdraw_requested.connect(_on_stop_withdraw)
	ui_root.stop_pay_loan_requested.connect(_on_stop_pay_loan)
	ui_root.stop_pay_relocation_requested.connect(_on_stop_pay_relocation)
	ui_root.stop_redeem_miles_requested.connect(_on_stop_redeem_miles)
	ui_root.home_upgrade_requested.connect(_on_home_upgrade)
	ui_root.home_storage_upgrade_requested.connect(_on_home_storage_upgrade)
	ui_root.home_deposit_requested.connect(_on_home_deposit)
	ui_root.home_withdraw_requested.connect(_on_home_withdraw)
	ui_root.home_fridge_deposit_requested.connect(_on_home_fridge_deposit)
	ui_root.home_fridge_withdraw_requested.connect(_on_home_fridge_withdraw)
	ui_root.home_roof_color_requested.connect(_on_home_roof_color)
	ui_root.enter_interior_decor_requested.connect(_on_enter_interior_decor)
	ui_root.exit_interior_requested.connect(func() -> void:
		ui_root.run_room_transition(func() -> void: exit_interior())
	)
	ui_root.interior_op_requested.connect(_on_interior_op)
	ui_root.interior_room_switch_requested.connect(func(rid: String) -> void:
		ui_root.run_room_transition(func() -> void: switch_interior_room(rid, "front"))
	)
	ui_root.room_draft_apply_requested.connect(_on_room_draft_apply_requested)
	ui_root.room_draft_discard_requested.connect(_on_room_draft_discard_requested)
	ui_root.mailbox_mark_read_requested.connect(_on_mailbox_mark_read)
	ui_root.mailbox_claim_requested.connect(_on_mailbox_claim)
	ui_root.mailbox_claim_all_requested.connect(_on_mailbox_claim_all)
	ui_root.studio_open_requested.connect(_on_studio_open_requested)
	ui_root.studio_applied.connect(_on_studio_applied)
	ui_root.camera_lighting_preview_requested.connect(_on_camera_lighting_preview)
	ui_root.camera_pose_requested.connect(_on_camera_pose_requested)
	ui_root.outdoor_place_requested.connect(_on_outdoor_place_committed)
	ui_root.outdoor_move_requested.connect(_on_outdoor_move_committed)
	ui_root.outdoor_stow_requested.connect(_on_outdoor_stow_committed)
	ui_root.decor_session_closed.connect(_flush_deferred_autosave_on_transition)
	ui_root.room_ceiling_light_toggle_requested.connect(_on_toggle_room_ceiling_light)
	ui_root.settings_quality_changed.connect(_on_settings_quality_changed)
	ui_root.free_wardrobe_toggled.connect(func(en: bool) -> void: set_free_wardrobe_enabled(en, true))
	ui_root.quick_wardrobe_requested.connect(func() -> void:
		if onboarding != null and onboarding.phase == IsleOnboardingScript.PHASE_ACTIVE:
			open_home_wardrobe()
	)
	ui_root.gateway_token_issued.connect(_on_gateway_credential_changed)
	ui_root.gateway_token_revoked.connect(_on_gateway_credential_changed)
	ui_root.companion_chat_requested.connect(func() -> void:
		if onboarding != null and onboarding.phase == IsleOnboardingScript.PHASE_ACTIVE:
			ui_root.open_companion_chat()
		else:
			ui_root.show_toast("登岛后即可与麦麦聊天")
	)
	ui_root.companion_settings_requested.connect(func() -> void:
		ui_root.open_settings("maibot")
	)
	ui_root.companion_desktop_pet_requested.connect(func() -> void:
		enter_desktop_pet_mode()
	)
	ui_root.save_open_requested.connect(func() -> void: open_save_manager())
	ui_root.save_enter_slot_requested.connect(func(sid: String) -> void:
		ui_root.save_manager_modal.queue_slot_transition(request_switch_to_slot.bind(sid))
	)
	ui_root.save_create_new_slot_requested.connect(func() -> void:
		var modal: IsleSaveManagerModal = ui_root.save_manager_modal
		modal.queue_slot_transition(request_create_new_slot.bind(modal.creation_target()))
	)
	ui_root.save_manual_save_requested.connect(func() -> void: manual_save_now())
	ui_root.save_return_to_startup_requested.connect(func() -> void:
		ui_root.save_manager_modal.queue_slot_transition(request_return_to_startup)
	)
	ui_root.save_slot_recovered.connect(func(src: String, dst: String) -> void:
		if not _startup_select_mode and session != null and src == session.slot_name and session.read_only and not dst.is_empty():
			ui_root.save_manager_modal.queue_slot_transition(request_switch_to_slot.bind(dst, true))
	)
	ui_root.save_preview_biome_changed.connect(func(lk: bool, hm: String) -> void: _apply_startup_save_preview(lk, hm))
	ui_root.onboarding_return_to_saves_requested.connect(_on_onboarding_return_to_saves, CONNECT_DEFERRED)

	ui_root.camera_photo_saved.connect(_on_camera_photo_saved)
	ui_root.camera_polaroid_captured.connect(_on_camera_polaroid_captured)
	ui_root.photo_frame_requested.connect(_on_photo_frame_requested)
	ui_root.town_hall_save_tune_requested.connect(_on_town_hall_save_tune)
	ui_root.town_hall_save_flag_requested.connect(_on_town_hall_save_flag)
	ui_root.town_hall_ordinance_requested.connect(_on_town_hall_ordinance)
	ui_root.town_hall_buy_plot_requested.connect(_on_town_hall_buy_plot)
	ui_root.reaction_triggered.connect(_on_reaction_triggered)
	ui_root.villager_gift_requested.connect(_on_villager_gift)
	ui_root.gift_picker_opened.connect(_on_gift_picker_opened)
	ui_root.gift_picker_closed.connect(_on_gift_picker_closed)
	ui_root.villager_recruit_requested.connect(_on_recruit_villager)
	ui_root.airport_depart_tour_requested.connect(func() -> void: depart_mystery_tour())
	ui_root.airport_depart_route_requested.connect(func(rt: Dictionary) -> void: depart_mystery_tour_route(rt))
	ui_root.airport_depart_harbor_requested.connect(func() -> void: depart_to_harbor(true))
	ui_root.airport_return_home_requested.connect(func() -> void:
		if is_on_harbor():
			return_from_harbor()
		else:
			return_from_mystery_tour()
	)
	ui_root.harbor_say_submitted.connect(func(txt: String, tfp: String) -> void: harbor_player_say(txt, tfp))
	ui_root.harbor_player_typing.connect(_on_harbor_player_typing)
	ui_root.harbor_channel_switch_requested.connect(func(ch_id: int) -> void: switch_harbor_route("channel", ch_id, ""))
	ui_root.harbor_passcode_switch_requested.connect(func(code: String) -> void: switch_harbor_route("passcode", 0, code))
	ui_root.harbor_auto_route_requested.connect(func() -> void: switch_harbor_route("auto", 0, ""))
	ui_root.harbor_channels_refresh_requested.connect(func() -> void:
		if harbor_net != null:
			harbor_net.request_channels()
	)
	ui_root.harbor_copy_passcode_requested.connect(func(_code: String) -> void:
		if ui_root != null:
			ui_root.show_toast("已复制航线暗号")
	)
	ui_root.harbor_photo_cue_requested.connect(func() -> void: request_harbor_photo_cue())
	ui_root.camera_harbor_sync_shutter_requested.connect(func() -> void: request_harbor_photo_cue())
	ui_root.passport_peer_block_toggled.connect(_on_harbor_peer_block_toggled)
	ui_root.passport_peer_say_to_requested.connect(_on_harbor_peer_say_to_requested)
	ui_root.wardrobe_apply_requested.connect(_on_wardrobe_apply)
	ui_root.boutique_checkout_requested.connect(_on_boutique_checkout)
	ui_root.design_saved.connect(_on_design_saved)
	ui_root.design_wear_requested.connect(_on_design_wear)
	ui_root.design_clear_wear_requested.connect(_on_design_clear_wear)
	ui_root.design_ground_requested.connect(_on_design_ground)
	ui_root.design_flag_requested.connect(_on_design_flag)
	ui_root.terraform_mode_selected.connect(_on_terraform_mode_selected)
	ui_root.terraform_path_selected.connect(_on_terraform_path_selected)
	ui_root.terraform_apply_requested.connect(func() -> void: terraform_apply_op(_terraform_hover_cell, terraforming.cliff_raise, terraform_strokes.corner))
	ui_root.build_command.connect(_build_command)
	ui_root.terraform_exit_requested.connect(func() -> void: toggle_terraforming_helmet_op(0))
	ui_root.terraform_permit_locked.connect(func(lbl: String) -> void:
		ui_root.show_toast("「%s」需先在掌机「生活印记」兑换对应施工许可" % lbl)
	)
	ui_root.event_start_derby_requested.connect(func(k: String) -> void: start_seasonal_derby_op(k))
	ui_root.event_redeem_swag_requested.connect(func(k: String) -> void: redeem_seasonal_swag_op(k))
	ui_root.event_empty_box_requested.connect(func(k: String, md: String) -> void: empty_seasonal_derby_box_op(k, md))
	ui_root.event_draw_raffle_requested.connect(func() -> void: draw_firework_raffle_op())
	ui_root.event_set_firework_queue_requested.connect(func(sl: Array) -> void: set_firework_queue_op(sl))
	ui_root.event_trade_pumpkin_requested.connect(func(t: String, gi: String) -> void: trade_pumpkin_candy_op(t, gi))
	ui_root.event_submit_harvest_requested.connect(func(cid: String) -> void: submit_harvest_course_op(cid))
	ui_root.event_barter_feast_requested.connect(func(vid: String) -> void: barter_feast_ingredient_op(vid))
	ui_root.event_claim_winter_sack_requested.connect(func() -> void: claim_winter_gift_sack_op())
	ui_root.event_deliver_winter_gift_requested.connect(func(vid: String) -> void: deliver_winter_gift_op(vid))
	ui_root.event_claim_dec25_stocking_requested.connect(func() -> void: claim_dec25_stocking_op())
	ui_root.event_claim_nye_pack_requested.connect(func() -> void: claim_nye_party_pack_op())
	ui_root.event_buy_nye_hat_requested.connect(func() -> void: buy_nye_silk_hat_op())
	ui_root.event_claim_nye_toast_requested.connect(func() -> void: claim_nye_midnight_toast_op())
	ui_root.event_claim_spring_envelope_requested.connect(func() -> void: claim_spring_red_envelope_op())
	ui_root.event_greet_spring_villager_requested.connect(func(vid: String) -> void: greet_spring_villager_op(vid))
	ui_root.event_draw_spring_fair_requested.connect(func() -> void: draw_spring_fair_op())


func _sync_ground_actor_contacts(delta: float) -> void:
	## Feeds live actors + short spring-damped grass parting / organic alternating snow footprints into meadow_grass.gdshader.
	if terrain_chunks == null or terrain_chunks.mat_ground == null or player_actor == null:
		return
	var ppos := player_actor.current_anchor_pos
	var snow_cov := float(terrain_chunks.mat_ground.get_shader_parameter("snow_cover"))
	var is_snow := snow_cov > 0.25
	var max_nodes := 13 if is_snow else 5
	var drop_dist := _wake_next_dist if is_snow else 0.56

	var step_v := Vector2(ppos.x - _last_wake_pos.x, ppos.z - _last_wake_pos.z)
	var step_d := step_v.length()
	if _last_wake_pos.x < -9000.0 or step_d > 1.85 or absf(ppos.y - _last_wake_pos.y) > 0.55:
		_last_wake_pos = ppos
	elif step_d >= drop_dist:
		var move_dir := step_v / maxf(step_d, 0.001)
		var lat := Vector2(-move_dir.y, move_dir.x)
		_wake_step_side = -_wake_step_side
		_wake_step_seq += 1
		# Deterministic organic per-step variation so footprints NEVER line up like a ruler-straight conveyor belt!
		var h1 := fposmod(sin(float(_wake_step_seq) * 12.9898 + ppos.x * 7.13 + ppos.z * 5.71) * 43758.5453, 1.0)
		var h2 := fposmod(sin(float(_wake_step_seq) * 78.233 + ppos.x * 3.91 - ppos.z * 9.37) * 28461.7131, 1.0)
		var h3 := fposmod(sin(float(_wake_step_seq) * 39.425 - ppos.x * 5.17 + ppos.z * 11.43) * 19384.2917, 1.0)
		# Foreshortening-aware left/right stride separation (camera pitches -28.5° -> Z is 2x compressed on screen!)
		var lat_base := (0.19 if absf(lat.x) >= absf(lat.y) else 0.27) if is_snow else 0.10
		var lat_wobble := (h1 - 0.5) * (0.10 if is_snow else 0.04)
		var fwd_wobble := (h2 - 0.5) * (0.14 if is_snow else 0.06)
		var plant_pos := Vector3(
			ppos.x + lat.x * (_wake_step_side * lat_base + lat_wobble) + move_dir.x * fwd_wobble,
			ppos.y,
			ppos.z + lat.y * (_wake_step_side * lat_base + lat_wobble) + move_dir.y * fwd_wobble
		)
		var life_s := lerpf(2.35, 3.75, h3) if is_snow else 0.85
		_wake_next_dist = lerpf(0.58, 0.86, h2)
		_last_wake_pos = ppos
		_wake_trail.push_front({"pos": plant_pos, "age": 0.0, "life": life_s})
		if _wake_trail.size() > max_nodes:
			_wake_trail.resize(max_nodes)

	var keep: Array[Dictionary] = []
	for w in _wake_trail:
		var life_w := float(w.get("life", 2.8 if is_snow else 0.85))
		var na := float(w["age"]) + delta
		if na < life_w:
			w["age"] = na
			keep.append(w)
	_wake_trail = keep

	var contacts: Array[Vector4] = []
	# Slot 0 is always the live player body (parts grass blades right under feet; skipped by discrete snow-print loop)
	contacts.append(Vector4(ppos.x, ppos.y, ppos.z, 0.72))
	for idx in range(_wake_trail.size()):
		if contacts.size() >= 14:
			break
		var w: Dictionary = _wake_trail[idx]
		var wp: Vector3 = w["pos"] as Vector3
		var life_w := maxf(float(w.get("life", 2.8 if is_snow else 0.85)), 0.1)
		var u := clampf(float(w["age"]) / life_w, 0.0, 1.0)
		var amp := 0.0
		if is_snow:
			# Organic snow-fill fade (per-step random life + smooth tail-slot taper -> dissolves naturally, zero conveyor-belt tail pop!)
			var age_fade := pow(1.0 - u, 1.45)
			var slot_fade := clampf(float(max_nodes - 1 - idx) / 3.8, 0.0, 1.0)
			amp = 0.96 * age_fade * slot_fade
			if amp <= 0.025:
				continue
		else:
			# Authentic damped-spring grass parting rebound (drives grass blades only; zero dark stain dots!)
			var env := (1.0 - u) * (1.0 - u)
			var slot_fade := clampf(float(max_nodes - 1 - idx) / 2.2, 0.0, 1.0)
			amp = 0.65 * env * cos(u * 4.25) * slot_fade
			if absf(amp) <= 0.018:
				continue
		contacts.append(Vector4(wp.x, wp.y, wp.z, amp))
	if world_props != null:
		for nid in world_props._npc_actors.keys():
			if contacts.size() >= 16:
				break
			var na_act: ValleyResidentActor = world_props._npc_actors[nid] as ValleyResidentActor
			if na_act != null and is_instance_valid(na_act):
				var np := na_act.current_anchor_pos
				if Vector2(np.x - ppos.x, np.z - ppos.z).length() <= 14.0:
					contacts.append(Vector4(np.x, np.y, np.z, 0.65))
	var cnt := contacts.size()
	while contacts.size() < 16:
		contacts.append(Vector4(9999.0, 0.0, 9999.0, 0.0))
	terrain_chunks.mat_ground.set_shader_parameter("actor_contact_count", cnt)
	terrain_chunks.mat_ground.set_shader_parameter("actor_contacts", contacts)
	if world_props != null:
		var focus_g := camera_rig.locked_target_pos if (camera_rig != null and not camera_rig.indoor_mode) else ppos
		world_props.maybe_resync_ground_chemistry(terrain_chunks.mat_ground, focus_g)


func _get_stream_radius(visible_only: bool = false) -> int:
	if camera_rig == null or camera_rig.indoor_mode:
		return 1
	const ACRE_M := IsleTileMapScript.ACRE_SIZE * IsleTileMapScript.TILE_SIZE_M
	var span := camera_rig.ground_view_half_span()
	if visible_only:
		var focus := camera_rig.locked_target_pos
		var origin := Vector2(IsleTileMapScript.ORIGIN_X, IsleTileMapScript.ORIGIN_Z)
		var center := origin + (Vector2(camera_rig.current_cam_acre) + Vector2.ONE * 0.5) * ACRE_M
		var offset := (Vector2(focus.x, focus.z) - center).abs()
		span -= Vector2.ONE * (ACRE_M * 0.5) - offset
		return maxi(1, ceili(maxf(span.x, span.y) / ACRE_M))
	# While panning, cover the view all the way to the next acre boundary.
	return maxi(2 if camera_rig.zoom_scale >= 1.45 else 1, ceili(maxf(span.x, span.y) / ACRE_M))


func _should_run_predictive_terrain_pregen() -> bool:
	if not _is_booted or _startup_select_mode or _checkin_vista_active:
		return false
	if _is_checkin_vista_open():
		return false
	if is_desktop_pet_active():
		return false
	if is_interior_active():
		return false
	if ui_root != null and ui_root._room_wipe_active:
		return false
	if terrain_chunks == null or camera_rig == null:
		return false
	if camera_rig.indoor_mode or camera_rig.desktop_pet_paused:
		return false
	if terrain_chunks.tile_map != _active_outdoor_map():
		return false
	return true


func _should_run_predictive_tree_prewarm() -> bool:
	if not _should_run_predictive_terrain_pregen():
		return false
	if world_props == null or world_props.tile_map != _active_outdoor_map():
		return false
	if onboarding != null and onboarding.phase in [IsleOnboardingScript.PHASE_CHECKIN, IsleOnboardingScript.PHASE_LANDED_DOCK]:
		return false
	return true


func _get_visual_view_cell(fallback_cell: Vector2i) -> Vector2i:
	if camera_rig != null and not camera_rig.indoor_mode:
		return IsleTileMapScript.world_to_cell(camera_rig.locked_target_pos.x, camera_rig.locked_target_pos.z)
	return fallback_cell


func _get_visual_view_acre(fallback_acre: Vector2i) -> Vector2i:
	if camera_rig != null and not camera_rig.indoor_mode:
		if camera_rig.current_cam_acre.x >= 0:
			return camera_rig.current_cam_acre
		var c := IsleTileMapScript.world_to_cell(camera_rig.locked_target_pos.x, camera_rig.locked_target_pos.z)
		return IsleTileMapScript.cell_to_acre(c.x, c.y)
	return fallback_acre


func _camera_ground_ready(step_changed: bool, snap: bool) -> bool:
	if terrain_chunks == null:
		return true
	var focus := camera_rig.locked_target_pos
	var cell := IsleTileMapScript.world_to_cell(focus.x, focus.z)
	var acre := IsleTileMapScript.cell_to_acre(cell.x, cell.y)
	if step_changed or acre != camera_rig.current_cam_acre:
		if not _should_run_predictive_terrain_pregen():
			return true
		terrain_chunks.set_active_window(acre, _get_stream_radius(), false, true)
	elif _get_stream_radius(true) > terrain_chunks._active_radius and _should_run_predictive_terrain_pregen():
		# The viewport can cross a boundary before its center does, including during yaw.
		_on_camera_zoom_changed(camera_rig.pixel_scale_step, camera_rig.zoom_scale)
	if not terrain_chunks.has_pending_window():
		return true
	return terrain_chunks.camera_ground_ready(focus, camera_rig.ground_view_half_span(), snap)


func _on_camera_zoom_changed(_pixel_scale_step: int, _zoom_scale: float) -> void:
	if is_interior_active():
		return
	var cam_acre := _get_visual_view_acre(IsleTileMapScript.cell_to_acre(56, 48))
	var rad := _get_stream_radius()
	if terrain_chunks != null:
		terrain_chunks.set_active_window(cam_acre, rad, false, _should_run_predictive_terrain_pregen())
	if world_props != null:
		world_props.request_camera_stream(cam_acre, rad)


func _on_camera_moved_acre(acre: Vector2i) -> void:
	if is_interior_active():
		return
	var rad := _get_stream_radius()
	if terrain_chunks != null:
		terrain_chunks.set_active_window(acre, rad, false, _should_run_predictive_terrain_pregen())
	if world_props != null:
		world_props.request_camera_stream(acre, rad)
		if terrain_chunks != null and terrain_chunks.mat_ground != null and camera_rig != null:
			world_props.sync_ground_building_rects(terrain_chunks.mat_ground, camera_rig.locked_target_pos)
		world_props.request_camera_anchors(acre)
	_trigger_critter_refresh(false)


func _on_player_moved_acre(_acre: Vector2i) -> void:
	# Free-roaming camera owns visual chunk/prop/fauna streaming so walking far away NEVER unloads
	# trees, buildings, flora, or ambience on the stationary camera's side!
	_sync_world_visual_hooks()
	_trigger_critter_refresh(false)


func _is_player_resting() -> bool:
	return villagers != null and villagers.manager_only and villagers.life != null and villagers.life.mode != "awake"


func _is_player_seated() -> bool:
	return _outdoor_seated or _indoor_seated or (player_actor != null and (player_actor.is_seated_or_seating() or player_actor.is_getting_up()))


func _trigger_critter_refresh(force: bool = false) -> void:
	if not _is_booted or _startup_select_mode or player_actor == null or db == null or clock == null or session == null:
		return
	if is_interior_active():
		return
	var pc := get_player_cell()
	var cam_c_live := _get_visual_view_cell(pc)
	var fish_empty := fishing != null and fishing.count_shadows_near(pc, 12.0) == 0 and fishing.count_shadows_near(cam_c_live, 12.0) == 0
	var min_interval := 2.5 if fish_empty else 6.0
	if not force and (_live_time_s - _last_acre_critter_refresh_s) < min_interval:
		return
	_last_acre_critter_refresh_s = _live_time_s
	var on_harbor_r := is_on_harbor()
	var dt_live = harbor_excursion.get_harbor_datetime() if on_harbor_r else clock.get_datetime()
	var m_now := int(dt_live.get("month", 6))
	var h_now := int(dt_live.get("hour", 10))
	var hemi_r := HARBOR_HEMISPHERE_CONST if on_harbor_r else clock.hemisphere
	var dk_now := clock.get_current_day_key()
	var w_sample_cr := get_live_weather_sample()
	var raining_now := bool(w_sample_cr["is_raining_liquid"])
	var amap_live := _active_outdoor_map()
	var on_tour_r := (mystery_tour != null and mystery_tour.is_active)
	if fishing != null:
		fishing.set_environment_modifiers(w_sample_cr)
		if food_ecology != null:
			var b_sec := food_ecology.get_fishing_bite_bonus_sec()
			fishing.set_breezy_pace(food_ecology.get_buff_resonance() == "breezy_pace")
			if b_sec > 0.0:
				fishing.set_bite_bonus_sec(b_sec)
		if not on_tour_r and critterpedia != null:
			fishing.sync_daily_quota(dk_now, critterpedia.daily_fish_spawn_day_key, critterpedia.daily_fish_spawn_count)
		fishing.refresh_nearby_shadows(pc, amap_live, db, hemi_r, m_now, h_now, raining_now, session.world_seed, cam_c_live, dk_now, on_tour_r, w_sample_cr)
		if not on_tour_r and critterpedia != null:
			critterpedia.daily_fish_spawn_day_key = fishing.daily_spawn_day_key
			critterpedia.daily_fish_spawn_count = fishing.daily_spawn_count
	if bugs != null:
		if on_harbor_r:
			# Harbor Phase 1: fishing only (no catchable bug spawns; ambient fauna stays decorative).
			bugs.active_bugs.clear()
			bugs.clear_hostile_pursuits()
		else:
			bugs.set_environment_modifiers(w_sample_cr)
			bugs.refresh_nearby_bugs(pc, amap_live, db, clock.hemisphere, m_now, h_now, raining_now, session.world_seed, cam_c_live, bool(w_sample_cr.get("is_full_moon", false)))
	if world_props != null:
		world_props.sync_living_critters_and_sky(fishing, bugs, null, player_actor)


func _active_outdoor_map() -> IsleTileMapScript:
	if is_on_harbor() and harbor_excursion.harbor_map != null:
		return harbor_excursion.harbor_map
	if mystery_tour != null and mystery_tour.is_active and mystery_tour.tour_map != null:
		return mystery_tour.tour_map
	return tile_map


func _active_outdoor_nav() -> IsleTileNavScript:
	if is_on_harbor() and harbor_excursion.harbor_nav != null:
		return harbor_excursion.harbor_nav
	if mystery_tour != null and mystery_tour.is_active and mystery_tour.tour_nav != null:
		return mystery_tour.tour_nav
	return tile_nav


func _find_adjacent_walkable_cell(target_cell: Vector2i, from_pos: Vector3) -> Vector2i:
	var amap := _active_outdoor_map()
	var best := Vector2i(-1, -1)
	var best_d := 1e9
	var dirs: Array[Vector2i] = [Vector2i(0, 1), Vector2i(0, -1), Vector2i(-1, 0), Vector2i(1, 0), Vector2i(-1, 1), Vector2i(1, 1), Vector2i(-1, -1), Vector2i(1, -1)]
	for off in dirs:
		var c: Vector2i = target_cell + off
		if amap != null and amap.in_bounds(c.x, c.y) and amap.get_walkable_land(c.x, c.y) and not amap.is_water_cell(c.x, c.y):
			var wp := amap.cell_center_world(c.x, c.y)
			var d := Vector2(wp.x - from_pos.x, wp.z - from_pos.z).length_squared()
			if d < best_d:
				best_d = d
				best = c
	return best


func _find_nearest_walkable_dry_cell(amap: IsleTileMapScript, preferred: Vector2i, max_radius: int = 12) -> Vector2i:
	if amap == null:
		return preferred
	if amap.in_bounds(preferred.x, preferred.y) and amap.get_walkable_land(preferred.x, preferred.y) and not amap.is_water_cell(preferred.x, preferred.y):
		return preferred
	for r in range(1, max_radius + 1):
		var best := Vector2i(-1, -1)
		var best_d := 1e9
		for dz in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if absi(dx) != r and absi(dz) != r:
					continue
				var c := preferred + Vector2i(dx, dz)
				if amap.in_bounds(c.x, c.y) and amap.get_walkable_land(c.x, c.y) and not amap.is_water_cell(c.x, c.y):
					var d := float(dx * dx + dz * dz)
					if d < best_d:
						best_d = d
						best = c
		if best.x >= 0:
			return best
	return preferred


func _placement_center_world(amap: IsleTileMapScript, bp: Dictionary) -> Vector3:
	var cx := int(bp.get("cx", 0))
	var cz := int(bp.get("cz", 0))
	var w := maxi(1, int(bp.get("w", 1)))
	var h := maxi(1, int(bp.get("h", 1)))
	var center := amap.cell_center_world(cx, cz)
	center += Vector3(float(w - 1), 0.0, float(h - 1)) * (IsleTileMapScript.TILE_SIZE_M * 0.5)
	center.y = amap.world_surface_y(center.x, center.z)
	return center


static func _dist_to_rect2(p: Vector2, r: Rect2) -> float:
	var dx := maxf(r.position.x - p.x, maxf(0.0, p.x - r.end.x))
	var dz := maxf(r.position.y - p.y, maxf(0.0, p.y - r.end.y))
	return sqrt(dx * dx + dz * dz)


func _outdoor_placement_rect(amap: IsleTileMapScript, bp: Dictionary) -> Rect2:
	var cx := int(bp.get("cx", 0))
	var cz := int(bp.get("cz", 0))
	var w := maxi(1, int(bp.get("w", 1)))
	var h := maxi(1, int(bp.get("h", 1)))
	var ts := IsleTileMapScript.TILE_SIZE_M
	return Rect2(
		IsleTileMapScript.ORIGIN_X + float(cx) * ts,
		IsleTileMapScript.ORIGIN_Z + float(cz) * ts,
		float(w) * ts,
		float(h) * ts
	)


func _indoor_furniture_rect(fent: Dictionary) -> Rect2:
	var fpos: Vector3 = fent.get("world_pos", Vector3.ZERO) as Vector3
	var fiid := String(fent.get("id", ""))
	var rot_i := int(fent.get("rot", 0))
	var fp_r := IsleRoomLayoutScript.get_item_footprint(fiid, db, rot_i)
	var wx := maxf(0.55, float(fp_r.x) * IsleRoomLayoutScript.CELL_M)
	var wz := maxf(0.55, float(fp_r.y) * IsleRoomLayoutScript.CELL_M)
	return Rect2(fpos.x - wx * 0.5, fpos.z - wz * 0.5, wx, wz)


static func _tag_actions_interact_rect(acts: Array[Dictionary], r: Rect2) -> void:
	for a in acts:
		if not a.has("interact_rect"):
			a["interact_rect"] = r


func _is_talk_framing_clear(player_pos: Vector3, npc_pos: Vector3, in_interior: bool, behind_cabin_counter: bool = false) -> bool:
	var rel := Vector2(player_pos.x - npc_pos.x, player_pos.z - npc_pos.z)
	var d := rel.length()
	if behind_cabin_counter:
		return d >= 1.15 and d <= 4.85
	var min_d := 1.72 if in_interior else 1.88
	var max_d := 3.15 if in_interior else 3.55
	if d < min_d or d > max_d:
		return false
	# Under the -28.5 deg orthographic camera, chibi voxel heads (~1.45m wide) overlap visually
	# unless laterally separated in X (since Z compresses by sin(28.5 deg) = 0.477).
	var min_dx := 1.62 if in_interior else 1.75
	if absf(rel.x) < min_dx:
		# Allow wide diagonal only if Z separation is generous enough to clear the upper head silhouette.
		if not (absf(rel.y) >= 2.55 and absf(rel.x) >= 1.05):
			return false
	return true


func _is_action_in_interact_range(act: Dictionary) -> bool:
	## Allows interacting immediately from ANY side when Clover is already within comfortable reach —
	## no forcing the character to walk around to the front of furniture, workbenches, chairs, trees, or NPCs!
	if player_actor == null or act.is_empty():
		return false
	var k := String(act.get("kind", ""))
	if k in ["walk", "swim_to", "enter_water", "exit_water"]:
		return false
	var p := player_actor.current_anchor_pos
	var p2 := Vector2(p.x, p.z)
	var stand_p: Vector3 = act.get("stand_pos", p) as Vector3
	var face_p: Vector3 = act.get("face_pos", stand_p) as Vector3
	var in_in := (is_interior_active())
	if not in_in and absf(p.y - face_p.y) > 0.90:
		return false
	var dist_stand := Vector2(p.x - stand_p.x, p.z - stand_p.z).length()
	var dist_face := Vector2(p.x - face_p.x, p.z - face_p.z).length()
	# Doorways, building entrances & room stairs: trigger directly when already near the doorway/landing!
	if k in ["home_hub", "shop", "enter_shop_t2", "enter_tailor_shop", "visit_villager_house", "cabin_enter", "sleep_tent", "switch_room", "exit_interior"]:
		if act.has("interact_rect") and _dist_to_rect2(p2, act["interact_rect"] as Rect2) <= (1.35 if in_in else 1.55):
			return true
		return dist_stand <= (1.55 if in_in else 2.05)
	# Counter & facility NPCs (fixed counters)
	if k in ["cabin_sell", "cabin_catalog", "cabin_ledger", "partner_shop_menu", "town_hall_counter", "open_live_concert"]:
		if in_in and interior_stage.site_id == Cabin.SITE and interior_stage.room_id == "main" and k in ["cabin_sell", "cabin_catalog", "cabin_ledger", "partner_shop_menu"]:
			return dist_face <= 4.85 or dist_stand <= 2.65
		return dist_face <= 3.15 or dist_stand <= 1.85
	# Face-to-face resident talks: require separated, camera-unoccluded framing before skipping walk!
	if k in ["partner_chat", "npc", "manager_services", "gift_villager", "seasonal_villager", "partner_cabin_site", "cafe_cameo_chat", "recruit_villager"]:
		var behind_cnt = in_in and interior_stage.site_id == Cabin.SITE and interior_stage.room_id == "main" and face_p.z < -0.35 and k in ["partner_chat", "manager_services", "gift_villager"]
		return _is_talk_framing_clear(p, face_p, in_in, behind_cnt)
	if k == "swing_net":
		return (not bool(act.get("sneak", false))) and dist_face <= 2.45
	if k == "scatter_bait":
		return dist_face <= 3.25 or dist_stand <= 1.65
	if k == "airport_counter":
		return dist_stand <= 3.20 or dist_face <= 4.20
	# All indoor & outdoor furniture, seats, tools, trees, rocks, ground items, mailbox, displays:
	if act.has("interact_rect"):
		var edge_d := _dist_to_rect2(p2, act["interact_rect"] as Rect2)
		return edge_d <= (1.45 if in_in else 1.85)
	return dist_face <= (1.95 if in_in else 2.95) or dist_stand <= 1.55


func _find_best_outdoor_placement_stand(amap: IsleTileMapScript, bp: Dictionary, from_pos: Vector3, seat_facing_deg: float = NAN) -> Vector3:
	## Scans ALL walkable perimeter cells around a multi-tile / diagonally rotated outdoor placement's FULL w*h footprint!
	## For seats, strongly prefers the open front/side hemisphere (never routing behind a chair's backrest when front/sides are open).
	if amap == null or bp.is_empty():
		return Vector3.INF
	var cx := int(bp.get("cx", 0))
	var cz := int(bp.get("cz", 0))
	var w := maxi(1, int(bp.get("w", 1)))
	var h := maxi(1, int(bp.get("h", 1)))
	var frect := Rect2i(cx, cz, w, h)
	var center := _placement_center_world(amap, bp)
	var base_h := amap.get_height(cx, cz)
	var nav_now: IsleTileNavScript = _active_outdoor_nav()
	var start_c := IsleTileMapScript.world_to_cell(from_pos.x, from_pos.z)
	var allow_v: bool = player_controller != null and player_controller.allow_vault_nav
	var allow_l: bool = player_controller != null and player_controller.allow_ladder_nav
	var start_walkable: bool = nav_now != null and nav_now.is_walkable(start_c.x, start_c.y)
	var has_seat_dir := not is_nan(seat_facing_deg)
	var front_v := Vector2(sin(deg_to_rad(seat_facing_deg)), cos(deg_to_rad(seat_facing_deg))) if has_seat_dir else Vector2.ZERO

	var best_front := Vector3.INF
	var best_front_score := INF
	var best_any := Vector3.INF
	var best_any_score := INF

	for tz in range(cz - 1, cz + h + 1):
		for tx in range(cx - 1, cx + w + 1):
			var c := Vector2i(tx, tz)
			if frect.has_point(c):
				continue
			if not amap.in_bounds(c.x, c.y) or not amap.get_walkable_land(c.x, c.y):
				continue
			if absi(amap.get_height(c.x, c.y) - base_h) > 1:
				continue
			if nav_now != null and not nav_now.is_walkable(c.x, c.y):
				continue
			# O(1) connected-component reachability check preserving vault/ladder nav!
			if nav_now != null and start_walkable and start_c != c:
				if not nav_now.are_cells_connected(start_c, c, allow_v, allow_l):
					continue
			var wp := amap.cell_center_world(c.x, c.y)
			var is_corner := (tx < cx or tx >= cx + w) and (tz < cz or tz >= cz + h)
			var dist_from_player := Vector2(wp.x - from_pos.x, wp.z - from_pos.z).length()
			var dist_to_center := Vector2(wp.x - center.x, wp.z - center.z).length()
			var score := dist_from_player + dist_to_center * 0.25 + (0.35 if is_corner else 0.0)
			if has_seat_dir:
				var rel := Vector2(wp.x - center.x, wp.z - center.z)
				var dot_f := rel.normalized().dot(front_v) if rel.length_squared() > 0.01 else 1.0
				# Prefer open front & side hemisphere (within ~100° of chair facing); reward front alignment gently!
				if dot_f >= -0.18:
					var seat_sc := score + (1.0 - dot_f) * 1.15
					if seat_sc < best_front_score:
						best_front_score = seat_sc
						best_front = wp
			if score < best_any_score:
				best_any_score = score
				best_any = wp
	if best_front.is_finite():
		return best_front
	return best_any


func _indoor_furniture_approach(fent: Dictionary, from_pos: Vector3) -> Vector3:
	## Picks the closest reachable walkable spot around an indoor furniture item's perimeter,
	## respecting its rotation & preferring its open front/sides instead of hardcoding +Z or snapping to the back!
	if interior_stage == null or interior_stage.walk == null:
		return fent.get("world_pos", from_pos) as Vector3
	var fpos: Vector3 = fent.get("world_pos", from_pos) as Vector3
	var fiid := String(fent.get("id", ""))
	var rot_deg := float(fent.get("rot", 0))
	var fp_r := IsleRoomLayoutScript.get_item_footprint(fiid, db, int(rot_deg))
	var hx := maxf(0.45, float(fp_r.x) * IsleRoomLayoutScript.CELL_M * 0.5)
	var hz := maxf(0.45, float(fp_r.y) * IsleRoomLayoutScript.CELL_M * 0.5)
	var base_r := maxf(hx, hz) + 0.52
	var best_pt := Vector3.INF
	var best_sc := INF
	var angles: Array[float] = [0.0, 45.0, -45.0, 90.0, -90.0, 135.0, -135.0, 180.0]
	for rad_add: float in [0.0, 0.30]:
		var r := base_r + rad_add
		for ang_off in angles:
			var ang := deg_to_rad(rot_deg + ang_off)
			var cand := Vector3(fpos.x + sin(ang) * r, 0.0, fpos.z + cos(ang) * r)
			if not interior_stage.walk.is_point_walkable(cand.x, cand.z, 0.22):
				continue
			var path_r = interior_stage.walk.find_path_world(from_pos, cand)
			if not bool(path_r.get("ok", false)):
				continue
			var sc := Vector2(cand.x - from_pos.x, cand.z - from_pos.z).length() + rad_add * 0.35
			if sc < best_sc:
				best_sc = sc
				best_pt = cand
		if best_pt.is_finite():
			break
	if best_pt.is_finite():
		return best_pt
	return interior_stage.walk.clamp_to_nearest_walkable(fpos + Vector3(sin(deg_to_rad(rot_deg)), 0.0, cos(deg_to_rad(rot_deg))) * base_r, from_pos)


func _find_tool_slot_by_kind(kind: String) -> int:
	if pockets == null or db == null:
		return -1
	for i in range(pockets.slots.size()):
		var sd := pockets.get_slot(i)
		if sd.is_empty():
			continue
		var iid := String(sd.get("id", ""))
		if db.get_item_category(iid) == "tool" and String(db.get_item(iid).get("tool_kind", "")) == kind:
			return i
	return -1


func _player_owns_tool_kind(kind: String) -> bool:
	if _find_tool_slot_by_kind(kind) >= 0:
		return true
	if home != null and db != null:
		for st_d in home.storage_items:
			var iid := String(st_d.get("id", ""))
			if db.get_item_category(iid) == "tool" and String(db.get_item(iid).get("tool_kind", "")) == kind:
				return true
		for rm_v in home.rooms.values():
			if rm_v is Dictionary:
				for fi_v in ((rm_v as Dictionary).get("items", []) as Array):
					if fi_v is Dictionary:
						var fi_id := String((fi_v as Dictionary).get("id", ""))
						if db.get_item_category(fi_id) == "tool" and String(db.get_item(fi_id).get("tool_kind", "")) == kind:
							return true
	return false


func _build_miles_context() -> Dictionary:
	var has_crop_plots := (farming != null and farming.total_harvested > 0) or (tile_map != null and IsleFarmingScript.count_crops(tile_map) > 0)
	return {
		"is_lake": tile_map != null and tile_map.is_lake(),
		"is_raining": is_currently_raining(),
		"manager_only": villagers != null and villagers.manager_only,
		"has_rod": _player_owns_tool_kind("rod"),
		"has_net": _player_owns_tool_kind("net"),
		"has_axe": _player_owns_tool_kind("axe"),
		"has_can": _player_owns_tool_kind("watering_can"),
		"cooking_unlocked": diy != null and diy.cooking_unlocked,
		"has_crops": has_crop_plots,
	}


static func _is_harbor_builtin_placement(p: Dictionary) -> bool:
	var md: Variant = p.get("meta", null)
	return md is Dictionary and bool((md as Dictionary).get("harbor_builtin", false))


func sync_decor_placed_peak() -> int:
	if nook_miles == null or is_on_harbor():
		return 0
	var total := 0
	if home != null and home.has_method("count_total_placed_furniture"):
		total += home.count_total_placed_furniture()
	if home != null and home.has_method("count_placed_bed_and_light"):
		var bed_lamp_n: int = int(home.call("count_placed_bed_and_light", db))
		if bed_lamp_n > 0:
			nook_miles.set_stat_max("home_bed_lamp_placed", bed_lamp_n)
	if trees != null and trees.has_method("count_outdoor_placed_decor"):
		total += trees.count_outdoor_placed_decor(tile_map)
	if total > 0:
		nook_miles.set_stat_max("decor_placed_peak", total)
	return total


func auto_archive_life_marks_in_tx(source: String = "sleep") -> Dictionary:
	if nook_miles == null or wallet == null or clock == null:
		return {"ok": false, "archived_count": 0, "total_reward": 0}
	var dt := clock.get_datetime()
	var dshort := "%d/%d" % [int(dt.get("month", 1)), int(dt.get("day", 1))]
	var ctx := _build_miles_context()
	var arch := nook_miles.auto_archive_unclaimed(wallet, dshort, ctx)
	_last_miles_claimable_n = nook_miles.count_claimable_total(ctx)
	var cnt := int(arch.get("archived_count", 0))
	var rew := int(arch.get("total_reward", 0))
	if cnt > 0 and villagers != null and villagers.manager_only:
		var prefix_s := "睡前顺手收好了" if source == "sleep" else "自动归档了"
		villagers.life.record(self, "life_marks", "%s %d 处生活印记（+%d 印记）" % [prefix_s, cnt, rew], {"source": source, "count": cnt, "reward": rew})
	return arch


func _sync_nook_miles_context(allow_sanitize_commit: bool = false) -> void:
	if nook_miles == null:
		return
	var ctx := _build_miles_context()
	var ws := session.world_seed if session != null else 20260501
	nook_miles.set_runtime_context(ctx, ws, false)
	if allow_sanitize_commit and not is_on_harbor() and not _startup_select_mode and session != null and not session.volatile_mode and not session.read_only and not session.commit_unknown_locked and onboarding != null and onboarding.phase != IsleOnboardingScript.PHASE_CHECKIN:
		var cur_decor_total := (home.count_total_placed_furniture() if home != null else 0) + (trees.count_outdoor_placed_decor(tile_map) if trees != null else 0)
		var cur_bed_lamp := int(home.call("count_placed_bed_and_light", db)) if (home != null and home.has_method("count_placed_bed_and_light")) else 0
		var need_peak_sync := (cur_decor_total > nook_miles.get_stat("decor_placed_peak")) or (cur_bed_lamp > nook_miles.get_stat("home_bed_lamp_placed"))
		if nook_miles.has_biome_illegal_active_card(ctx) or need_peak_sync:
			session.commit_op("system", "miles_biome_sanitize", func() -> Dictionary:
				sync_decor_placed_peak()
				var fixed := nook_miles.sanitize_active_cards_for_context(ws, ctx)
				return {"ok": true, "fixed": fixed}
			)


func _is_tool_equipped(kind: String) -> bool:
	if pockets == null or db == null or kind.is_empty():
		return false
	return String(IsleToolRingScript.get_equipped_tool_info(pockets, db).get("tool_kind", "")) == kind


func _tool_kind_name_zh(kind: String) -> String:
	match kind:
		"shovel": return "铲子"
		"axe": return "斧头"
		"watering_can": return "浇水壶"
		"net": return "捕虫网"
		"rod": return "钓竿"
		"vault_pole": return "撑杆跳杆"
		"ladder": return "梯子"
	return "对应工具"


func _auto_equip_tool_kind(kind: String) -> bool:
	var cur := IsleToolRingScript.get_equipped_tool_info(pockets, db)
	if String(cur.get("tool_kind", "")) == kind:
		if _temporary_tool_visible:
			_sync_player_handheld_prop()
		return true
	var idx := _find_tool_slot_by_kind(kind)
	if idx < 0:
		return false
	if pockets.equip_slot(idx):
		_sync_player_handheld_prop()
		if ui_root != null:
			ui_root.refresh_all_views()
		return true
	return false


func _find_building_front_door_pos(amap: IsleTileMapScript, bx: int, bz: int, bw: int, bh: int) -> Vector3:
	## Strictly resolves the SOUTH front doorway stand position (z = bz + bh or bz + bh + 1),
	## NEVER routing the player around to the back wall or sides of a building!
	var mid_x := bx + int(bw / 2)
	var cand_xs: Array[int] = [mid_x]
	for off in range(1, maxi(2, bw) + 1):
		if mid_x - off >= bx - 1:
			cand_xs.append(mid_x - off)
		if mid_x + off <= bx + bw:
			cand_xs.append(mid_x + off)
	for dz_v in [0, 1]:
		var tz: int = bz + bh + int(dz_v)
		for tx in cand_xs:
			if amap.in_bounds(tx, tz) and amap.get_walkable_land(tx, tz):
				return amap.cell_center_world(tx, tz)
	return amap.cell_center_world(mid_x, mini(IsleTileMapScript.HEIGHT - 2, bz + bh))


func _ray_aabb_t(ro: Vector3, rd: Vector3, aabb: AABB) -> float:
	var pt: Variant = aabb.intersects_ray(ro, rd)
	if pt == null:
		return -1.0
	var t := ((pt as Vector3) - ro).dot(rd)
	return t if t >= 0.0 else -1.0


func _building_world_aabb(amap: IsleTileMapScript, bx: int, bz: int, bw: int, bh: int, h_m: float, pad_m: float = 0.25) -> AABB:
	var cs := IsleTileMapScript.TILE_SIZE_M
	var min_x := IsleTileMapScript.ORIGIN_X + float(bx) * cs - pad_m
	var min_z := IsleTileMapScript.ORIGIN_Z + float(bz) * cs - pad_m
	var cx_w := min_x + float(bw) * cs * 0.5
	var cz_w := min_z + float(bh) * cs * 0.5
	var wy := amap.world_surface_y(cx_w, cz_w)
	return AABB(Vector3(min_x, wy, min_z), Vector3(float(bw) * cs + pad_m * 2.0, h_m, float(bh) * cs + pad_m * 2.0))


func _find_outdoor_talk_stand_pos(amap: IsleTileMapScript, npc_pos: Vector3, npc_act: ValleyResidentActor, from_pos: Vector3) -> Vector3:
	## Finds a reachable, laterally separated, camera-visible standing position for conversing outdoors.
	## Accounts for ~1.45m chibi voxel head width under the -28.5 deg camera so neither head/hat nor body overlaps.
	if amap == null:
		return from_pos
	var nav_now: IsleTileNavScript = _active_outdoor_nav()
	var npc_cell := IsleTileMapScript.world_to_cell(npc_pos.x, npc_pos.z)
	var npc_h := amap.get_height(npc_cell.x, npc_cell.y) if amap.in_bounds(npc_cell.x, npc_cell.y) else 1
	var start_c := IsleTileMapScript.world_to_cell(from_pos.x, from_pos.z)
	var is_seated := npc_act != null and is_instance_valid(npc_act) and npc_act.is_seated_or_seating()
	var seat_front := Vector2(sin(deg_to_rad(npc_act.seat_facing_deg)), cos(deg_to_rad(npc_act.seat_facing_deg))) if is_seated else Vector2.ZERO
	var w3d: World3D = player_actor.get_world_3d() if (player_actor != null and player_actor.is_inside_tree()) else null
	var reach_cache: Dictionary = {}

	var best_pt := Vector3.INF
	var best_sc := INF
	var lateral_angles: Array[float] = [90.0, -90.0, 78.0, -78.0, 102.0, -102.0, 66.0, -66.0, 114.0, -114.0, 52.0, -52.0, 128.0, -128.0, 35.0, -35.0, 145.0, -145.0]
	for rad_m: float in [2.05, 2.35, 1.88, 2.70]:
		for ang_deg in lateral_angles:
			var rad := deg_to_rad(ang_deg)
			var cx_w := npc_pos.x + sin(rad) * rad_m
			var cz_w := npc_pos.z + cos(rad) * rad_m
			var cc := IsleTileMapScript.world_to_cell(cx_w, cz_w)
			if not amap.in_bounds(cc.x, cc.y) or not amap.get_walkable_land(cc.x, cc.y) or amap.is_water_cell(cc.x, cc.y):
				continue
			var cand_y := amap.world_surface_y(cx_w, cz_w)
			if absf(cand_y - npc_pos.y) > 0.65:
				continue
			if nav_now != null and not nav_now.is_walkable(cc.x, cc.y):
				continue
			var cand := Vector3(cx_w, cand_y, cz_w)
			var rel := Vector2(cand.x - npc_pos.x, cand.z - npc_pos.z)
			var d_npc := rel.length()
			if d_npc < 1.82:
				continue
			if w3d != null and player_controller != null and not player_controller.motor._is_solid_clear_at(w3d, cand, IsleMotorScript.ACTOR_RADIUS_M):
				continue
			if nav_now != null and start_c != cc:
				if not reach_cache.has(cc):
					reach_cache[cc] = bool(nav_now.find_path_cells(start_c, cc).get("ok", false))
				if not bool(reach_cache[cc]):
					continue
			var d_player := Vector2(cand.x - from_pos.x, cand.z - from_pos.z).length()
			var sc := d_player * 0.45 + absf(d_npc - 2.08) * 0.45
			if amap.get_height(cc.x, cc.y) != npc_h:
				sc += 0.60
			# Camera framing: enforce >=1.75m lateral X separation so big voxel heads never clip on screen!
			if absf(rel.x) < 1.75:
				sc += 4.2 + (1.75 - absf(rel.x)) * 2.5
			elif absf(rel.y) <= 0.70:
				sc -= 0.55
			if is_seated:
				var dot_f := rel.normalized().dot(seat_front)
				if dot_f < -0.25:
					sc += 2.6
				elif dot_f >= 0.15:
					sc -= 0.30
			if sc < best_sc:
				best_sc = sc
				best_pt = cand
		if best_pt.is_finite() and best_sc < 2.2:
			break
	if best_pt.is_finite():
		return best_pt
	# Tight-space outdoor fallback: prioritize lateral X separation before accepting pure Z-axis spots.
	var fb_best := Vector3.INF
	var fb_sc := INF
	var tight_angles: Array[float] = [90.0, -90.0, 75.0, -75.0, 105.0, -105.0, 60.0, -60.0, 120.0, -120.0, 45.0, -45.0, 135.0, -135.0]
	for fb_r: float in [1.65, 1.45, 1.25]:
		for ang_deg in tight_angles:
			var rad := deg_to_rad(ang_deg)
			var cx_w := npc_pos.x + sin(rad) * fb_r
			var cz_w := npc_pos.z + cos(rad) * fb_r
			var cc := IsleTileMapScript.world_to_cell(cx_w, cz_w)
			if not amap.in_bounds(cc.x, cc.y) or not amap.get_walkable_land(cc.x, cc.y) or amap.is_water_cell(cc.x, cc.y):
				continue
			var cand_y := amap.world_surface_y(cx_w, cz_w)
			if absf(cand_y - npc_pos.y) > 0.65:
				continue
			if nav_now != null and not nav_now.is_walkable(cc.x, cc.y):
				continue
			var cand := Vector3(cx_w, cand_y, cz_w)
			if w3d != null and player_controller != null and not player_controller.motor._is_solid_clear_at(w3d, cand, IsleMotorScript.ACTOR_RADIUS_M):
				continue
			if nav_now != null and start_c != cc:
				if not reach_cache.has(cc):
					reach_cache[cc] = bool(nav_now.find_path_cells(start_c, cc).get("ok", false))
				if not bool(reach_cache[cc]):
					continue
			var rel_fb := Vector2(cand.x - npc_pos.x, cand.z - npc_pos.z)
			var d_player_fb := Vector2(cand.x - from_pos.x, cand.z - from_pos.z).length()
			var sc_fb := -absf(rel_fb.x) * 2.5 + absf(rel_fb.y) * 0.5 + d_player_fb * 0.15
			if amap.get_height(cc.x, cc.y) != npc_h:
				sc_fb += 0.60
			if sc_fb < fb_sc:
				fb_sc = sc_fb
				fb_best = cand
		if fb_best.is_finite():
			return fb_best
	# Adjacent cell fallback still strongly prefers East/West over stacking directly North/South.
	var adj_best := Vector3.INF
	var adj_sc := INF
	for off in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1), Vector2i(0, 1), Vector2i(0, -1)]:
		var ac: Vector2i = npc_cell + off
		if not amap.in_bounds(ac.x, ac.y) or not amap.get_walkable_land(ac.x, ac.y) or amap.is_water_cell(ac.x, ac.y):
			continue
		if nav_now != null and not nav_now.is_walkable(ac.x, ac.y):
			continue
		var wp := amap.cell_center_world(ac.x, ac.y)
		if absf(wp.y - npc_pos.y) > 0.65:
			continue
		if nav_now != null and start_c != ac:
			if not reach_cache.has(ac):
				reach_cache[ac] = bool(nav_now.find_path_cells(start_c, ac).get("ok", false))
			if not bool(reach_cache[ac]):
				continue
		var rel_a := Vector2(wp.x - npc_pos.x, wp.z - npc_pos.z)
		var d_pa := Vector2(wp.x - from_pos.x, wp.z - from_pos.z).length()
		var sc_a := -absf(rel_a.x) * 3.0 + absf(rel_a.y) * 0.6 + d_pa * 0.25
		if sc_a < adj_sc:
			adj_sc = sc_a
			adj_best = wp
	if adj_best.is_finite():
		return adj_best
	var adj_n := _find_adjacent_walkable_cell(npc_cell, from_pos)
	if adj_n.x >= 0:
		return amap.cell_center_world(adj_n.x, adj_n.y)
	var safe_n := _find_nearest_walkable_dry_cell(amap, npc_cell)
	if amap.in_bounds(safe_n.x, safe_n.y) and amap.get_walkable_land(safe_n.x, safe_n.y):
		return amap.cell_center_world(safe_n.x, safe_n.y)
	return from_pos


func _find_indoor_talk_stand_pos(npc_pos: Vector3, npc_act: ValleyResidentActor, from_pos: Vector3) -> Vector3:
	## Finds a reachable, laterally separated, camera-visible standing spot indoors (Cabin main/upstairs, player home, cafe).
	if interior_stage == null or interior_stage.walk == null:
		return from_pos
	# Partner standing behind the Cabin front-hall counter: meet at the counter front.
	if interior_stage.site_id == Cabin.SITE and interior_stage.room_id == "main" and npc_pos.z < -0.35:
		return interior_stage.walk.clamp_to_nearest_walkable(Vector3(clampf(npc_pos.x, -2.6, 2.6), 0.0, 1.35), from_pos)
	var is_seated := npc_act != null and is_instance_valid(npc_act) and npc_act.is_seated_or_seating()
	var seat_front := Vector2(sin(deg_to_rad(npc_act.seat_facing_deg)), cos(deg_to_rad(npc_act.seat_facing_deg))) if is_seated else Vector2.ZERO
	var best_pt := Vector3.INF
	var best_sc := INF
	var angles: Array[float] = [90.0, -90.0, 78.0, -78.0, 102.0, -102.0, 66.0, -66.0, 114.0, -114.0, 52.0, -52.0, 128.0, -128.0, 35.0, -35.0, 145.0, -145.0, 0.0, 180.0]
	for rad_m: float in [1.92, 2.22, 1.72, 2.52]:
		for ang_deg in angles:
			var rad := deg_to_rad(ang_deg)
			var cand := Vector3(npc_pos.x + sin(rad) * rad_m, 0.0, npc_pos.z + cos(rad) * rad_m)
			if not interior_stage.walk.is_point_walkable(cand.x, cand.z, 0.24):
				continue
			var rel := Vector2(cand.x - npc_pos.x, cand.z - npc_pos.z)
			var d_npc := rel.length()
			if d_npc < 1.68:
				continue
			var pr = interior_stage.walk.find_path_world(from_pos, cand)
			if not bool(pr.get("ok", false)):
				continue
			var d_player := Vector2(cand.x - from_pos.x, cand.z - from_pos.z).length()
			var sc := d_player * 0.45 + absf(d_npc - 1.95) * 0.45
			if absf(rel.x) < 1.62:
				sc += 4.2 + (1.62 - absf(rel.x)) * 2.5
			elif absf(rel.y) <= 0.65:
				sc -= 0.55
			if is_seated:
				var dot_f := rel.normalized().dot(seat_front)
				if dot_f < -0.25:
					sc += 2.4
				elif dot_f >= 0.15:
					sc -= 0.25
			if sc < best_sc:
				best_sc = sc
				best_pt = cand
		if best_pt.is_finite() and best_sc < 2.0:
			break
	if best_pt.is_finite():
		return best_pt
	# Tight-room fallback: still prioritize lateral separation over stacking along Z.
	var fb_best := Vector3.INF
	var fb_sc := INF
	for fb_r: float in [1.55, 1.35, 1.15]:
		for ang_deg in angles:
			var rad := deg_to_rad(ang_deg)
			var cand := Vector3(npc_pos.x + sin(rad) * fb_r, 0.0, npc_pos.z + cos(rad) * fb_r)
			if interior_stage.walk.is_point_walkable(cand.x, cand.z, 0.20):
				var pr2 = interior_stage.walk.find_path_world(from_pos, cand)
				if bool(pr2.get("ok", false)):
					var rel_fb := Vector2(cand.x - npc_pos.x, cand.z - npc_pos.z)
					var sc_fb := -absf(rel_fb.x) * 2.0 + absf(rel_fb.y) * 0.5
					if sc_fb < fb_sc:
						fb_sc = sc_fb
						fb_best = cand
		if fb_best.is_finite():
			return fb_best
	return from_pos


func _prop_mesh_hit(pid: String, ro: Vector3, rd: Vector3) -> float:
	var node: Node3D = world_props._prop_nodes.get(pid)
	if not is_instance_valid(node) or not node.is_visible_in_tree():
		return INF
	var best := INF
	for mi in node.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null or not mi.is_visible_in_tree():
			continue
		var inv: Transform3D = mi.global_transform.affine_inverse()
		var t := _ray_aabb_t(inv * ro, inv.basis * rd, mi.mesh.get_aabb())
		if t >= 0:
			best = minf(best, t)
	return best


func _pick_outdoor_volume_target(ro: Vector3, rd: Vector3, amap: IsleTileMapScript, on_tour: bool, ground_cell: Vector2i) -> Dictionary:
	## Exact 3D ray-vs-AABB closest-hit volume picker across ALL elevated outdoor interactables
	## (NPCs, bugs, buildings, trees, rocks, furniture & ground props),
	## with resident click priority over overlapping benches/furniture while preserving seat disambiguation.
	var best: Dictionary = {}
	var best_t := INF
	var best_npc: Dictionary = {}
	var best_npc_t := INF
	var overlap_seat: Dictionary = {}
	var overlap_seat_t := INF

	# 2. All Outdoor NPCs (accurate standing/seated 3D volume tracked independently for furniture overlap priority)
	if world_props != null:
		for nid_k in world_props._npc_actors.keys():
			var act := world_props._npc_actors[nid_k] as ValleyResidentActor
			if act == null or not is_instance_valid(act) or not act.visible:
				continue
			var np := act.current_anchor_pos
			var aabb_n: AABB = act.get_pick_aabb() if act.has_method("get_pick_aabb") else AABB(Vector3(np.x - 0.78, np.y, np.z - 0.62), Vector3(1.56, 2.75, 1.24))
			var tn := _ray_aabb_t(ro, rd, aabb_n)
			if tn >= 0.0 and tn < best_npc_t:
				best_npc_t = tn
				best_npc = {"type": "npc", "npc_id": String(nid_k), "pos": np, "t": tn}

	# 3. Live Bugs & Wasp Swarms
	if bugs != null:
		for buid in bugs.active_bugs.keys():
			var bd := bugs.active_bugs[buid] as Dictionary
			var bp3: Vector3 = bd.get("world_pos", Vector3.ZERO) as Vector3
			var tbug := _ray_aabb_t(ro, rd, AABB(Vector3(bp3.x - 0.85, bp3.y - 0.10, bp3.z - 0.85), Vector3(1.70, 1.50, 1.70)))
			if tbug >= 0.0 and tbug < best_t:
				best_t = tbug
				best = {"type": "bug", "bd": bd}

	# 4. Home-Island Facilities & Buildings (exact visual 3D boxes!)
	var on_harbor_v := is_on_harbor()
	var away_v := on_tour or on_harbor_v
	if not away_v:
		var po := amap.get_plaza_origin()
		var plaza_cx := (float(po.x) + 3.0) * IsleTileMapScript.TILE_SIZE_M + IsleTileMapScript.ORIGIN_X
		var plaza_nz := (float(po.y) + 1.0) * IsleTileMapScript.TILE_SIZE_M + IsleTileMapScript.ORIGIN_Z
		var is_partner_plaza := villagers != null and villagers.manager_only
		var movable_plaza := bool(amap.landmarks.get("plaza_props_movable", false))
		if not movable_plaza:
			var atm_w := Vector3(plaza_cx - 4.35, amap.world_surface_y(plaza_cx - 4.35, plaza_nz - 0.58), plaza_nz - 0.58) if is_partner_plaza else amap.cell_center_world(po.x + 1, po.y + 1)
			var atm_half := 0.74 if is_partner_plaza else 1.05
			var tatm := _ray_aabb_t(ro, rd, AABB(Vector3(atm_w.x - atm_half, atm_w.y, atm_w.z - atm_half), Vector3(atm_half * 2.0, 2.55, atm_half * 2.0)))
			if tatm >= 0.0 and tatm < best_t:
				best_t = tatm
				best = {"type": "atm"}
			var diy_w := Vector3(plaza_cx + 4.45, amap.world_surface_y(plaza_cx + 4.45, plaza_nz + 0.35), plaza_nz + 0.35) if is_partner_plaza else amap.cell_center_world(po.x + 4, po.y + 1)
			var diy_half := 0.74 if is_partner_plaza else 1.05
			var tdiy := _ray_aabb_t(ro, rd, AABB(Vector3(diy_w.x - diy_half, diy_w.y, diy_w.z - diy_half), Vector3(diy_half * 2.0, 1.55, diy_half * 2.0)))
			if tdiy >= 0.0 and tdiy < best_t:
				best_t = tdiy
				best = {"type": "plaza_diy"}
			if world_props != null:
				var pb_info: Dictionary = world_props.get_plaza_bench_info()
				if not pb_info.is_empty():
					var pb_w: Vector3 = pb_info.get("world_pos", Vector3.ZERO) as Vector3
					var pb_sc: float = float(pb_info.get("scale", 1.0))
					var pb_hx := 1.48 * pb_sc
					var pb_hz := 0.62 * pb_sc
					var tpb := _ray_aabb_t(ro, rd, AABB(Vector3(pb_w.x - pb_hx, pb_w.y, pb_w.z - pb_hz), Vector3(pb_hx * 2.0, 1.24 * pb_sc, pb_hz * 2.0)))
					if tpb >= 0.0:
						if tpb < overlap_seat_t:
							overlap_seat_t = tpb
							overlap_seat = {"type": "plaza_bench", "pos": ro + rd * tpb}
						if tpb < best_t:
							best_t = tpb
							best = {"type": "plaza_bench", "pos": ro + rd * tpb}
		if is_partner_plaza and villagers.cabin_pending and onboarding.phase == IsleOnboardingScript.PHASE_ACTIVE:
			var pslot := amap.get_plaza_cabin_cell()
			var tplot := _ray_aabb_t(ro, rd, _building_world_aabb(amap, pslot.x, pslot.y, 2, 2, 1.35, 0.35))
			if tplot >= 0.0 and tplot < best_t:
				best_t = tplot
				best = {"type": "plaza_cabin_plot"}
		elif is_partner_plaza and not villagers.cabin_pending:
			var pcab_p := amap.placements.get("vhouse_%s" % IsleVillagersScript.MANAGER_ID, {}) as Dictionary
			if not pcab_p.is_empty():
				var pcx := int(pcab_p.get("cx", 0))
				var pcz := int(pcab_p.get("cz", 0))
				var pcw := maxi(2, int(pcab_p.get("w", 2)))
				var pch := maxi(2, int(pcab_p.get("h", 2)))
				var tpcab := _ray_aabb_t(ro, rd, _building_world_aabb(amap, pcx, pcz, pcw, pch, 6.25, 0.58 if bool(pcab_p.get("on_plaza", false)) else 0.35))
				if tpcab >= 0.0 and tpcab < best_t:
					best_t = tpcab
					best = {"type": "partner_cabin", "cell": Vector2i(pcx, pcz), "bw": pcw, "bh": pch}

		if onboarding.player_tent_cell.x >= 0:
			var tc := onboarding.player_tent_cell
			var pt_p := amap.get_placement_at(tc.x, tc.y)
			var bw := maxi(3, int(pt_p.get("w", 4 if home.stage >= 1 else 3)))
			var bh := maxi(3, int(pt_p.get("h", 3)))
			# Mailbox front-left of tent/house (tracks live 3D mailbox rig so tent & house clickboxes never drift!)
			var mb_live := world_props.get_player_mailbox_world_pos() if world_props != null else Vector3.INF
			var mb_w := mb_live if mb_live.is_finite() else amap.cell_center_world(tc.x, tc.y + bh)
			var tmb := _ray_aabb_t(ro, rd, AABB(Vector3(mb_w.x - 0.72, mb_w.y, mb_w.z - 0.72), Vector3(1.44, 1.95, 1.44)))
			if onboarding.phase == IsleOnboardingScript.PHASE_ACTIVE and tmb >= 0.0 and tmb < best_t:
				best_t = tmb
				best = {"type": "mailbox"}
			var ph_h := 3.9 if home.stage <= 0 else home.get_effective_exterior_height_m()
			var th := _ray_aabb_t(ro, rd, _building_world_aabb(amap, tc.x, tc.y, bw, bh, ph_h, 0.35))
			if th >= 0.0 and th < best_t:
				best_t = th
				best = {"type": "player_home", "bw": bw, "bh": bh}

		if shop != null and shop.stage >= IsleShopScript.STAGE_T1 and shop.building_cell.x >= 0:
			var sc := shop.building_cell
			var sh_h := 8.55 if shop.stage >= IsleShopScript.STAGE_T2 else 6.55
			var ts := _ray_aabb_t(ro, rd, _building_world_aabb(amap, sc.x, sc.y, 4, 3, sh_h, 0.35))
			if ts >= 0.0 and ts < best_t:
				best_t = ts
				best = {"type": "shop"}

		if tailor != null and tailor.stage >= IsleTailorScript.STAGE_OPEN and tailor.site_cell.x >= 0:
			var tc_s := tailor.site_cell
			var tt := _ray_aabb_t(ro, rd, _building_world_aabb(amap, tc_s.x, tc_s.y, 4, 3, 6.65, 0.35))
			if tt >= 0.0 and tt < best_t:
				best_t = tt
				best = {"type": "tailor"}

		if cafe != null and cafe.is_open and cafe.building_cell.x >= 0:
			var cf_c := cafe.building_cell
			var tcf := _ray_aabb_t(ro, rd, _building_world_aabb(amap, cf_c.x, cf_c.y, 4, 3, 6.55, 0.35))
			if tcf >= 0.0 and tcf < best_t:
				best_t = tcf
				best = {"type": "cafe"}

	if on_harbor_v and amap != null and amap.placements.has("harbor_cafe"):
		var hcf := amap.placements["harbor_cafe"] as Dictionary
		var thcf := _ray_aabb_t(ro, rd, _building_world_aabb(amap, int(hcf.get("cx", 54)), int(hcf.get("cz", 50)), maxi(4, int(hcf.get("w", 4))), maxi(3, int(hcf.get("h", 3))), 6.55, 0.35))
		if thcf >= 0.0 and thcf < best_t:
			best_t = thcf
			best = {"type": "cafe"}

	# 4b. Waterfront Travel Craft & Harbor Pier Return Bollard (home, mystery tour & twin-berth Harbor!)
	if world_props != null and (away_v or (onboarding != null and onboarding.phase == IsleOnboardingScript.PHASE_ACTIVE)):
		var sp_node: Node3D = world_props.get("_seaplane_node") as Node3D
		var lb_node: Node3D = world_props.get("_lake_boat_node") as Node3D
		if sp_node != null and is_instance_valid(sp_node):
			var sp_w := sp_node.global_position
			var tsp := _ray_aabb_t(ro, rd, AABB(Vector3(sp_w.x - 3.15, sp_w.y - 0.25, sp_w.z - 2.55), Vector3(6.30, 2.65, 5.10)))
			if tsp >= 0.0 and tsp < best_t:
				best_t = tsp
				best = {"type": "airport_craft", "pos": sp_w}
		if lb_node != null and is_instance_valid(lb_node):
			var lb_w := lb_node.global_position
			var tlb := _ray_aabb_t(ro, rd, AABB(Vector3(lb_w.x - 2.65, lb_w.y - 0.30, lb_w.z - 3.30), Vector3(5.30, 3.65, 6.80)))
			if tlb >= 0.0 and tlb < best_t:
				best_t = tlb
				best = {"type": "airport_craft", "pos": lb_w}
		if on_harbor_v and world_props.has_method("get_harbor_return_bollard_world_pos"):
			var bol_w: Vector3 = world_props.call("get_harbor_return_bollard_world_pos") as Vector3
			if bol_w.is_finite():
				var tbol := _ray_aabb_t(ro, rd, AABB(Vector3(bol_w.x - 0.85, bol_w.y - 0.15, bol_w.z - 0.85), Vector3(1.70, 1.85, 1.70)))
				if tbol >= 0.0 and tbol < best_t:
					best_t = tbol
					best = {"type": "harbor_return_bollard", "pos": bol_w}

	# 5. Nearby Blocking & Ground Placements (scan [-4..+4, -2..+7] around ground_cell to catch foreground canopies/roofs!)
	var seen_pids: Dictionary = {}
	var cx0 := maxi(0, ground_cell.x - 4)
	var cx1 := mini(IsleTileMapScript.WIDTH - 1, ground_cell.x + 4)
	var cz0 := maxi(0, ground_cell.y - 2)
	var cz1 := mini(IsleTileMapScript.HEIGHT - 1, ground_cell.y + 7)
	for gz in range(cz0, cz1 + 1):
		for gx in range(cx0, cx1 + 1):
			for layer_i in range(2):
				var p: Dictionary = amap.get_placement_at(gx, gz) if layer_i == 0 else amap.get_ground_placement_at(gx, gz)
				if p.is_empty():
					continue
				var pid := String(p.get("id", "%d_%d_%d" % [gx, gz, layer_i]))
				if seen_pids.has(pid):
					continue
				seen_pids[pid] = true
				var pk := String(p.get("kind", ""))
				if pk in ["player_tent", "player_house", "shop_t1", "shop_t2", "tailor_shop", "cafe_cabin"]:
					continue
				var px := int(p.get("cx", gx))
				var pz := int(p.get("cz", gz))
				var pw := maxi(1, int(p.get("w", 1)))
				var ph := maxi(1, int(p.get("h", 1)))
				var p_aabb: AABB
				var is_seat_furn := false
				var is_opaque_occluder := false
				if pk == "villager_house":
					p_aabb = _building_world_aabb(amap, px, pz, pw, ph, 6.05, 0.55 if bool(p.get("on_plaza", false)) else 0.30)
					is_opaque_occluder = true
				elif IsleTreesScript.is_tree_kind(pk) or pk == "money_tree":
					var tw := amap.cell_center_world(px, pz)
					p_aabb = AABB(Vector3(tw.x - 1.35, tw.y, tw.z - 1.35), Vector3(2.70, 4.45, 2.70))
					is_opaque_occluder = true
				elif pk in ["rock", "shrub"]:
					var rw := amap.cell_center_world(px, pz)
					p_aabb = AABB(Vector3(rw.x - 0.95, rw.y, rw.z - 0.95), Vector3(1.90, 1.35, 1.90))
				elif pk == "harbor_photo_stage_wing":
					p_aabb = _building_world_aabb(amap, px, pz, pw, ph, 1.48, 0.22)
				elif pk in ["furniture", "fence"]:
					var p_iid := String(p.get("item_id", ""))
					is_seat_furn = (pk == "furniture" and db != null and db.item_has_tag(p_iid, "seat"))
					var fh_m := 5.10 if p_iid == "furn_island_flagpole" else (2.45 if p_iid in ["furn_wood_streetlamp", "furn_nook_terminal"] else (1.24 if is_seat_furn else 1.85))
					p_aabb = _building_world_aabb(amap, px, pz, pw, ph, fh_m, 0.02 if is_seat_furn else 0.10)
				elif pk in ["ground_item", "shell", "star_shard", "weed", "flower", "crop", "gyroid_spot", "gyroid_buried_fragment", "message_bottle", "comm_part", "glow_hole", "glow_spot", "clam_spurt", "hole", "stump"]:
					var gw := amap.cell_center_world(px, pz)
					p_aabb = AABB(Vector3(gw.x - 0.85, gw.y, gw.z - 0.85), Vector3(1.70, 0.95, 1.70))
				else:
					continue
				var tp := _ray_aabb_t(ro, rd, p_aabb)
				if world_props != null and pk == "furniture" and (amap.surface_children.has(pid) or db.item_has_tag(p.get("item_id", ""), "landscape")):
					tp = _prop_mesh_hit(pid, ro, rd)
					for sub_id in amap.surface_children.get(pid, []):
						var sub_t := _prop_mesh_hit(sub_id, ro, rd)
						if sub_t < best_t:
							best_t = sub_t
							best = {"type": "placement", "cell": Vector2i(px, pz), "pid": sub_id, "pos": ro + rd * sub_t}
				if tp >= 0.0:
					if is_seat_furn and tp < overlap_seat_t:
						overlap_seat_t = tp
						overlap_seat = {"type": "placement", "cell": Vector2i(px, pz), "pid": pid, "pos": ro + rd * tp}
					if tp < best_t:
						best_t = tp
						best = {"type": "placement", "cell": Vector2i(px, pz), "pid": pid, "is_ground": layer_i == 1, "pos": ro + rd * tp, "occluder": is_opaque_occluder}

	if not best_npc.is_empty():
		var best_type_s := String(best.get("type", ""))
		var blocked_by_opaque := (not best.is_empty()) and (best_t + 0.55 < best_npc_t) and (best_type_s in ["player_home", "partner_cabin", "shop", "tailor", "cafe"] or bool(best.get("occluder", false)))
		if blocked_by_opaque:
			return best
		if not overlap_seat.is_empty():
			best_npc["overlap_seat"] = overlap_seat
		return best_npc
	return best


func _build_indoor_npc_actions(in_npc: Dictionary, fast_nearby: bool = false, overlap_seat_fent: Dictionary = {}, overlap_seat_hint: Vector3 = Vector3.ZERO) -> Array[Dictionary]:
	var actions: Array[Dictionary] = []
	if interior_stage == null or in_npc.is_empty():
		return actions
	var in_nid := String(in_npc.get("npc_id", ""))
	var in_npos: Vector3 = in_npc.get("pos", Vector3.ZERO) as Vector3
	var in_act: ValleyResidentActor = interior_stage._indoor_npc_actors.get(in_nid, null) as ValleyResidentActor
	var from_p := player_actor.current_anchor_pos if player_actor != null else in_npos
	if interior_stage.site_id in [Cabin.SITE, "home:player"] and in_nid == IsleVillagersScript.MANAGER_ID:
		var partner_stand := from_p if fast_nearby else _find_indoor_talk_stand_pos(in_npos, in_act, from_p)
		if is_visiting_home():
			if interior_stage.site_id == Cabin.SITE and interior_stage.room_id == "main":
				actions.append({"kind": "cabin_sell", "label": "出售物品", "icon": "coin", "stand_pos": partner_stand, "face_pos": in_npos})
			return actions
		actions.append({"kind": "partner_chat", "npc_id": in_nid, "label": "交谈", "icon": "chat", "stand_pos": partner_stand, "face_pos": in_npos})
		if interior_stage.site_id == Cabin.SITE and interior_stage.room_id == "main":
			actions.append({"kind": "cabin_sell", "label": "出售物品", "icon": "coin", "stand_pos": partner_stand, "face_pos": in_npos})
			actions.append({"kind": "partner_shop_menu", "npc_id": in_nid, "label": "店务管理", "icon": "shop", "stand_pos": partner_stand, "face_pos": in_npos})
			actions.append({"kind": "gift_villager", "npc_id": in_nid, "label": "送礼物", "icon": "gift", "stand_pos": partner_stand, "face_pos": in_npos})
			actions.append({"kind": "manager_services", "npc_id": in_nid, "label": "家园管理", "icon": "home", "stand_pos": partner_stand, "face_pos": in_npos})
		else:
			actions.append({"kind": "npc", "npc_id": in_nid, "label": "打招呼", "icon": "chat", "stand_pos": partner_stand, "face_pos": in_npos})
			if not fast_nearby and not overlap_seat_fent.is_empty():
				var ov_iid := String(overlap_seat_fent.get("id", ""))
				var ov_uid := String(overlap_seat_fent.get("uid", ""))
				if not ov_uid.is_empty() and db != null and db.item_has_tag(ov_iid, "seat"):
					var free_in := _resolve_free_indoor_seat(overlap_seat_fent, overlap_seat_hint)
					if not free_in.is_empty():
						var seat_a: Vector3 = free_in.get("anchor_pos", overlap_seat_hint) as Vector3
						var ov_fpos: Vector3 = overlap_seat_fent.get("world_pos", seat_a) as Vector3
						actions.append({"kind": "indoor_furniture", "sub": "sit", "uid": ov_uid, "seat_hint": seat_a, "item_id": ov_iid, "label": "一起坐下", "icon": "chair", "stand_pos": _seat_approach(overlap_seat_fent, seat_a), "face_pos": ov_fpos})
			actions.append({"kind": "gift_villager", "npc_id": in_nid, "label": "送礼物", "icon": "gift", "stand_pos": partner_stand, "face_pos": in_npos})
			actions.append({"kind": "manager_services", "npc_id": in_nid, "label": "家园管理", "icon": "home", "stand_pos": partner_stand, "face_pos": in_npos})
		return actions
	var in_stand := from_p if fast_nearby else _find_indoor_talk_stand_pos(in_npos, in_act, from_p)
	if in_nid == "barista_beidou":
		var bar_stand = from_p if fast_nearby else interior_stage.walk.clamp_to_nearest_walkable(Vector3(in_npos.x, 0.0, in_npos.z + 2.35), from_p)
		actions.append({"kind": "cafe_barista_order", "npc_id": in_nid, "label": "和焙豆点单", "icon": "coffee", "stand_pos": bar_stand, "face_pos": in_npos})
		return actions
	actions.append({"kind": "cafe_cameo_chat", "npc_id": in_nid, "label": "打招呼" if villagers.manager_only else "和%s闲聊" % db.get_npc_name(in_nid).substr(0, 2), "icon": "chat", "stand_pos": in_stand, "face_pos": in_npos})
	if not fast_nearby and not overlap_seat_fent.is_empty():
		var ov_iid2 := String(overlap_seat_fent.get("id", ""))
		var ov_uid2 := String(overlap_seat_fent.get("uid", ""))
		if not ov_uid2.is_empty() and db != null and db.item_has_tag(ov_iid2, "seat"):
			var free_in2 := _resolve_free_indoor_seat(overlap_seat_fent, overlap_seat_hint)
			if not free_in2.is_empty():
				var seat_a2: Vector3 = free_in2.get("anchor_pos", overlap_seat_hint) as Vector3
				var ov_fpos2: Vector3 = overlap_seat_fent.get("world_pos", seat_a2) as Vector3
				actions.append({"kind": "indoor_furniture", "sub": "sit", "uid": ov_uid2, "seat_hint": seat_a2, "item_id": ov_iid2, "label": "一起坐下", "icon": "chair", "stand_pos": _seat_approach(overlap_seat_fent, seat_a2), "face_pos": ov_fpos2})
	return actions


func _is_storage_furniture(item_id: String) -> bool:
	if db == null or item_id.is_empty():
		return false
	return db.item_has_tag(item_id, "storage") or db.item_has_tag(item_id, "storage_decor")


func _build_indoor_furniture_actions(fent: Dictionary, seat_hint: Vector3, fast_nearby: bool = false) -> Array[Dictionary]:
	var actions: Array[Dictionary] = []
	if interior_stage == null or fent.is_empty() or player_actor == null:
		return actions
	var f_uid := String(fent.get("uid", ""))
	if f_uid.is_empty():
		return actions
	var fiid := String(fent.get("id", ""))
	var fname := db.get_item_name(fiid)
	var fpos: Vector3 = fent.get("world_pos", seat_hint) as Vector3
	var frect := _indoor_furniture_rect(fent)
	if interior_stage.site_id == "shop_t2":
		return actions
	if interior_stage.site_id == "cafe_shop":
		if db.item_has_tag(fiid, "seat"):
			var free_cf := _resolve_free_indoor_seat(fent, seat_hint)
			if not free_cf.is_empty():
				var cf_seat_a: Vector3 = free_cf.get("anchor_pos", seat_hint) as Vector3
				var cf_stand := player_actor.current_anchor_pos if fast_nearby else _seat_approach(fent, cf_seat_a)
				actions.append({"kind": "indoor_furniture", "sub": "sit", "uid": f_uid, "seat_hint": cf_seat_a, "item_id": fiid, "label": "坐下", "icon": "chair", "stand_pos": cf_stand, "face_pos": fpos})
		elif f_uid in ["cf_counter", "cf_siphon", "cf_grinder"] or fiid in ["furn_cafe_curved_counter", "furn_cafe_siphon_rig", "furn_cafe_vintage_grinder"]:
			var b_stand = player_actor.current_anchor_pos if fast_nearby else interior_stage.walk.clamp_to_nearest_walkable(Vector3(fpos.x, 0.0, fpos.z + 1.35), player_actor.current_anchor_pos)
			actions.append({"kind": "cafe_barista_order", "label": "点咖啡", "icon": "coffee", "stand_pos": b_stand, "face_pos": fpos})
		_tag_actions_interact_rect(actions, frect)
		return actions
	if interior_stage.site_id == Cabin.SITE and interior_stage.room_id != "upstairs":
		var stand_cab := player_actor.current_anchor_pos if fast_nearby else _indoor_furniture_approach(fent, player_actor.current_anchor_pos)
		var cab_acts: Array[Dictionary] = []
		if is_visiting_home() and interior_stage.room_id == "main" and f_uid == "counter":
			cab_acts = [{"kind": "cabin_sell", "label": "出售物品", "icon": "coin", "stand_pos": stand_cab, "face_pos": fpos}]
		else:
			cab_acts = CabinUi.actions(interior_stage.room_id, fent, "%s · %d G" % [fname, db.get_item(fiid).get("buy_price", 0)], stand_cab, fpos)
		_tag_actions_interact_rect(cab_acts, frect)
		return cab_acts
	if interior_stage.site_id == "tailor_shop":
		if fiid == "furn_tailor_sewing":
			var stand_tl := player_actor.current_anchor_pos if fast_nearby else _indoor_furniture_approach(fent, player_actor.current_anchor_pos)
			actions.append({"kind": "talk_weaver", "label": "和织锦聊织布", "icon": "scissors", "stand_pos": stand_tl, "face_pos": fpos})
		_tag_actions_interact_rect(actions, frect)
		return actions
	if interior_stage.site_id == "home:player" and db.item_has_tag(fiid, "sign"):
		actions.append({"kind": "indoor_furniture", "sub": "sign", "uid": f_uid, "label": "贴上图案", "icon": "leaf", "immediate": true})
	var is_seat_or_bed: bool = db.item_has_tag(fiid, "seat") or db.item_has_tag(fiid, "bed")
	var stand_i: Vector3
	if fast_nearby:
		stand_i = player_actor.current_anchor_pos
	elif is_seat_or_bed:
		stand_i = _seat_approach(fent, seat_hint)
	else:
		stand_i = _indoor_furniture_approach(fent, player_actor.current_anchor_pos)
	var f_meta: Dictionary = fent.get("meta", {}) as Dictionary if (fent.get("meta") is Dictionary) else {}
	if interior_stage.site_id == "home:player" and IsleFoodEcologyScript.is_dish_item(fiid, db):
		if IsleFoodEcologyScript.is_served_tabletop_dish(fent):
			for dp in IsleContextMenuScript.build_dining_pills({
				"source_kind": "table",
				"site_id": "home:player",
				"room_id": interior_stage.room_id,
				"dish_uid": f_uid,
				"uid": f_uid,
				"item_id": fiid,
				"served_portions": int(f_meta.get("served_portions", 2)),
				"stand_pos": stand_i,
				"face_pos": fpos,
			}):
				actions.append(dp)
		else:
			actions.append({"kind": "g1_serve_table_dish", "room_id": interior_stage.room_id, "dish_uid": f_uid, "item_id": fiid, "label": "摆盘开餐", "icon": "cooking_pot", "stand_pos": stand_i, "face_pos": fpos})
	if interior_stage.site_id == "home:player" and IsleHabitatsScript.is_habitat(fiid, f_meta, db):
		for hp in IsleContextMenuScript.build_habitat_pills({
			"scope": "indoor",
			"room_id": interior_stage.room_id,
			"uid": f_uid,
			"item_id": fiid,
			"meta": f_meta,
			"stand_pos": stand_i,
			"face_pos": fpos,
		}):
			actions.append(hp)
	if fiid == "furn_bookshelf" and villagers.manager_only and interior_stage.site_id == "home:player":
		actions.append({"kind": "indoor_furniture", "sub": "read", "uid": f_uid, "item_id": fiid, "label": "读书", "icon": "book", "stand_pos": stand_i, "face_pos": fpos})
	var in_tt_bid := _resolve_tabletop_box_id_from_placement(fiid, f_meta)
	if not in_tt_bid.is_empty():
		_append_tabletop_box_context_actions(actions, in_tt_bid, f_uid if is_home_multiplayer() else "", stand_i, fpos)
	if db.item_has_tag(fiid, "seat"):
		actions.append({"kind": "indoor_furniture", "sub": "sit", "uid": f_uid, "seat_hint": seat_hint, "item_id": fiid, "label": "坐下", "icon": "chair", "stand_pos": stand_i, "face_pos": fpos})
	if db.gyroids_by_id.has(fiid):
		for gp in IsleContextMenuScript.build_gyroid_pills({
			"scope": "indoor",
			"room_id": interior_stage.room_id,
			"uid": f_uid,
			"item_id": fiid,
			"meta": f_meta,
			"stand_pos": stand_i,
			"face_pos": fpos,
		}):
			actions.append(gp)
	elif db.item_has_tag(fiid, "hearth"):
		var lit = interior_stage.is_furniture_hearth_lit(f_uid)
		actions.append({"kind": "indoor_furniture", "sub": "hearth", "uid": f_uid, "item_id": fiid, "label": "熄火" if lit else "点火", "icon": "fire", "stand_pos": stand_i, "face_pos": fpos})
	elif db.item_has_tag(fiid, "light"):
		var is_on = interior_stage.is_furniture_light_on(f_uid)
		actions.append({"kind": "indoor_furniture", "sub": "toggle_light", "uid": f_uid, "item_id": fiid, "label": "关灯" if is_on else "开灯", "icon": "sun", "stand_pos": stand_i, "face_pos": fpos})
	elif db.item_has_tag(fiid, "wardrobe") or fiid.find("wardrobe") >= 0 or fiid.find("dresser") >= 0:
		actions.append({"kind": "open_wardrobe", "label": "换装衣橱", "icon": "shirt", "stand_pos": stand_i, "face_pos": fpos})
		if interior_stage.site_id == "home:player" and _is_storage_furniture(fiid):
			actions.append({"kind": "open_home_storage", "label": "打开储物", "icon": "package", "stand_pos": stand_i, "face_pos": fpos})
	elif db.item_has_tag(fiid, "vanity") or db.item_has_tag(fiid, "mirror") or fiid.find("vanity") >= 0 or fiid.find("mirror") >= 0:
		actions.append({"kind": "open_character_studio", "label": "角色自定义", "icon": "sparkle", "stand_pos": stand_i, "face_pos": fpos})
	elif db.item_has_tag(fiid, "bed"):
		var b_lbl := "入睡" if onboarding.phase == IsleOnboardingScript.PHASE_DAY1_SLEEP else "小憩"
		actions.append({"kind": "indoor_furniture", "sub": "rest", "seat_hint": seat_hint, "uid": f_uid, "item_id": fiid, "label": b_lbl, "icon": "sleep", "stand_pos": stand_i, "face_pos": fpos})
		if villagers.manager_only and interior_stage.site_id == "home:player":
			actions.append({"kind": "indoor_furniture", "sub": "rest", "mode": "sleep", "seat_hint": seat_hint, "uid": f_uid, "item_id": fiid, "label": "睡觉", "icon": "moon", "stand_pos": stand_i, "face_pos": fpos})
	elif db.item_has_tag(fiid, "music"):
		if _is_jukebox_item(fiid) and interior_stage.site_id == "home:player" and concert != null:
			actions.append({"kind": "indoor_furniture", "sub": "music", "uid": f_uid, "item_id": fiid, "label": "点唱机", "icon": "music", "stand_pos": stand_i, "face_pos": fpos})
			for jp in IsleContextMenuScript.build_jukebox_pills({
				"scope": "indoor",
				"uid": f_uid,
				"item_id": fiid,
				"arrangement_mode": String(concert.get("active_arrangement_mode")),
				"is_playing": (not concert.active_indoor_song_id.is_empty()) or (not String(concert.get("active_custom_midi_path")).is_empty()),
				"custom_midi_active": not String(concert.get("active_custom_midi_path")).is_empty(),
				"stand_pos": stand_i,
				"face_pos": fpos,
			}):
				actions.append(jp)
		else:
			for ip in IsleContextMenuScript.build_instrument_pills({
				"scope": "indoor",
				"uid": f_uid,
				"item_id": fiid,
				"label": fname,
				"world_pos": fpos,
				"stand_pos": stand_i,
				"face_pos": fpos,
			}):
				actions.append(ip)
	elif db.item_has_tag(fiid, "workbench"):
		actions.append({"kind": "diy_workbench", "label": "工作台", "icon": "hammer", "stand_pos": stand_i, "face_pos": fpos})
	elif db.item_has_tag(fiid, "cooking"):
		actions.append({"kind": "open_cooking_station", "label": "厨房烹饪", "icon": "cooking_pot", "stand_pos": stand_i, "face_pos": fpos})
		actions.append({"kind": "indoor_furniture", "sub": "hearth", "uid": f_uid, "item_id": fiid, "label": "暖炉", "icon": "fire", "stand_pos": stand_i, "face_pos": fpos})
	elif db.item_has_tag(fiid, "fridge"):
		actions.append({"kind": "open_fridge", "label": "打开冰箱", "icon": "cooking_pot", "stand_pos": stand_i, "face_pos": fpos})
	elif interior_stage.site_id == "home:player" and _is_storage_furniture(fiid):
		actions.append({"kind": "open_home_storage", "label": "打开储物", "icon": "package", "stand_pos": stand_i, "face_pos": fpos})
	elif actions.is_empty() and not db.item_has_tag(fiid, "seat"):
		actions.append({"kind": "indoor_furniture", "sub": "admire", "uid": f_uid, "item_id": fiid, "label": "查看·%s" % fname, "icon": "sparkle", "stand_pos": stand_i, "face_pos": fpos})
	if bool(interior_stage.current_spec.get("editable", false)):
		var can_open_decor := (not is_visiting_home()) or (home_visit != null and home_visit.ready and home_visit.tier == "full")
		if can_open_decor:
			actions.append({"kind": "open_decor_mode", "label": "布置房间", "icon": "house_edit", "immediate": true})
		if _can_show_indoor_stow_action(interior_stage.room_id, f_uid):
			actions.append({"kind": "indoor_stow_uid", "uid": f_uid, "label": "收回", "icon": "package", "immediate": true})
	_tag_actions_interact_rect(actions, frect)
	return actions


func _can_show_indoor_stow_action(room_id: String, uid: String) -> bool:
	if home == null or uid.is_empty() or not home.rooms.has(room_id):
		return false
	var r_items: Array = (home.rooms[room_id] as Dictionary).get("items", []) as Array
	var idx: int = home._find_room_item_index(r_items, uid)
	if idx < 0:
		return false
	var occ_op := {"occupied_uids": _sync_runtime_occupied_uids_for_room(room_id)}
	if is_visiting_home():
		if home_visit == null or not home_visit.ready or home_visit.tier != "full":
			return false
		var fiid := String((r_items[idx] as Dictionary).get("id", ""))
		if not home_visit.ops._soft(fiid):
			return false
		return not home_visit.ops._indoor_group_blocked(room_id, r_items, idx, occ_op)
	if home.is_room_item_group_occupied(room_id, r_items, idx, db, occ_op):
		return false
	if is_home_multiplayer() and home_visit != null and home_visit.ops.is_indoor_group_in_use_for_host(room_id, r_items, idx):
		return false
	return true


func _build_outdoor_npc_actions(npc: Dictionary, amap: IsleTileMapScript, on_tour: bool, overlap_seat: Dictionary = {}) -> Array[Dictionary]:
	var actions: Array[Dictionary] = []
	if npc.is_empty() or amap == null or player_actor == null:
		return actions
	var nid_s := String(npc["npc_id"])
	var npc_act: ValleyResidentActor = world_props.get_npc_actor(nid_s) if world_props != null else null
	var npos: Vector3 = npc_act.current_anchor_pos if (npc_act != null and is_instance_valid(npc_act)) else (npc["pos"] as Vector3)
	var stand_n := _find_outdoor_talk_stand_pos(amap, npos, npc_act, player_actor.current_anchor_pos)
	if is_on_harbor() and nid_s == "pilot_haiyan":
		actions.append({"kind": "return_from_harbor", "label": "返航回家", "icon": "home", "stand_pos": stand_n, "face_pos": npos, "confirm_menu": true})
		actions.append({"kind": "npc", "npc_id": nid_s, "label": "交谈", "icon": "chat", "stand_pos": stand_n, "face_pos": npos})
		return actions
	if on_tour and nid_s == IsleVillagersScript.MANAGER_ID:
		actions.append({"kind": "npc", "npc_id": nid_s, "label": "交谈", "icon": "chat", "stand_pos": stand_n, "face_pos": npos})
		return actions
	var is_manager := not on_tour and villagers.manager_only and nid_s == IsleVillagersScript.MANAGER_ID
	if is_manager and onboarding.phase == IsleOnboardingScript.PHASE_ACTIVE:
		actions.append({"kind": "partner_chat", "npc_id": nid_s, "label": "交谈", "icon": "chat", "stand_pos": stand_n, "face_pos": npos})
		actions.append({"kind": "npc", "npc_id": nid_s, "label": "打招呼", "icon": "chat", "stand_pos": stand_n, "face_pos": npos})
		_append_outdoor_overlap_seat_action(actions, overlap_seat, amap)
		actions.append({"kind": "gift_villager", "npc_id": nid_s, "label": "送礼物", "icon": "gift", "stand_pos": stand_n, "face_pos": npos})
		for event in _seasonal_choices(nid_s):
			actions.append({"kind": "seasonal_villager", "npc_id": nid_s, "event": event.id, "label": event.label, "icon": "gift", "stand_pos": stand_n, "face_pos": npos})
		actions.append({"kind": "manager_services", "npc_id": nid_s, "label": "家园管理", "icon": "home", "stand_pos": stand_n, "face_pos": npos})
		if villagers.cabin_pending:
			actions.append({"kind": "partner_cabin_site", "npc_id": nid_s, "label": "搭档小屋选址", "icon": "home", "stand_pos": stand_n, "face_pos": npos})
		else:
			actions.append({"kind": "shop", "label": "去搭档小屋", "icon": "shop", "immediate": true})
		actions.append({"kind": "profiles", "label": "角色档案", "icon": "sparkle", "immediate": true})
		return actions
	actions.append({"kind": "npc", "npc_id": nid_s, "label": "交谈", "icon": "chat", "stand_pos": stand_n, "face_pos": npos})
	if not on_tour:
		_append_outdoor_overlap_seat_action(actions, overlap_seat, amap)
	if onboarding.phase == IsleOnboardingScript.PHASE_ACTIVE:
		if not on_tour and nid_s == "steward_mai":
			actions.append({"kind": "nook_stop", "label": "终端机", "icon": "terminal", "stand_pos": stand_n, "face_pos": npos})
			actions.append({"kind": "diy_workbench", "label": "工作台", "icon": "hammer", "stand_pos": stand_n, "face_pos": npos})
		elif not on_tour and nid_s in ["twin_lizi", "twin_songguo"]:
			var hr_s := int(clock.get_datetime().get("hour", 10))
			var shop_open: bool = not (shop != null and shop.stage >= IsleShopScript.STAGE_T1 and not IsleShopScript.is_store_open(hr_s, town_hall))
			actions.append({
				"kind": "shop",
				"dropoff": not shop_open,
				"label": "杂货铺" if shop_open else "收购箱",
				"icon": "shop" if shop_open else "package",
				"stand_pos": stand_n,
				"face_pos": npos,
			})
		elif not on_tour and nid_s == "secretary_kui":
			actions.append({"kind": "town_hall_counter", "label": "岛务柜台", "icon": "flag", "stand_pos": stand_n, "face_pos": npos})
			actions.append({"kind": "villager_roster", "label": "伙伴名录", "icon": "users", "immediate": true})
		elif not on_tour and nid_s == "musician_xian" and not (villagers != null and villagers.manager_only):
			actions.append({"kind": "open_live_concert", "label": "点歌音乐会", "icon": "guitar", "stand_pos": stand_n, "face_pos": npos})
		elif nid_s == "pilot_haiyan":
			actions.append({"kind": "airport_counter", "label": "离岛出行" if not on_tour else "返回本岛", "icon": "plane", "stand_pos": stand_n, "face_pos": npos})
		elif not on_tour and villagers != null and villagers.roster.has(nid_s):
			actions.append({"kind": "gift_villager", "npc_id": nid_s, "label": "送礼物", "icon": "gift", "stand_pos": stand_n, "face_pos": npos})
			actions.append({"kind": "visit_villager_house", "npc_id": nid_s, "label": "参观家里", "icon": "home", "immediate": true})
			actions.append({"kind": "villager_roster", "npc_id": nid_s, "label": "伙伴档案", "icon": "users", "immediate": true})
		elif villagers != null and ((not on_tour and String(villagers.campsite.get("visitor_id", "")) == nid_s) or (on_tour and String(mystery_tour.tour_info.get("recruit_vid", "")) == nid_s)):
			actions.append({"kind": "recruit_villager", "npc_id": nid_s, "label": "邀请移居", "icon": "tent", "stand_pos": stand_n, "face_pos": npos})
	return actions


func _append_outdoor_overlap_seat_action(actions: Array[Dictionary], overlap_seat: Dictionary, amap: IsleTileMapScript) -> void:
	if overlap_seat.is_empty() or amap == null or player_actor == null:
		return
	var ov_type := String(overlap_seat.get("type", ""))
	var ov_hint: Vector3 = overlap_seat.get("pos", player_actor.current_anchor_pos) as Vector3
	if ov_type == "plaza_bench" and world_props != null:
		var pb_inf: Dictionary = world_props.get_plaza_bench_info()
		if pb_inf.is_empty():
			return
		var free_pb: Dictionary = autonomy.resolve_free_plaza_bench_seat(world_props.catalog, pb_inf, ov_hint, "clover") if autonomy != null else {}
		if free_pb.is_empty():
			return
		var pb_wp: Vector3 = pb_inf.get("world_pos", ov_hint) as Vector3
		var stand_pb: Vector3 = free_pb.get("stand_front_pos", pb_wp + Vector3(0.0, 0.0, 1.35)) as Vector3
		var sc_pb := IsleTileMapScript.world_to_cell(stand_pb.x, stand_pb.z)
		if not amap.in_bounds(sc_pb.x, sc_pb.y) or not amap.get_walkable_land(sc_pb.x, sc_pb.y):
			var adj_pb := _find_adjacent_walkable_cell(IsleTileMapScript.world_to_cell(pb_wp.x, pb_wp.z), player_actor.current_anchor_pos)
			if adj_pb.x >= 0:
				stand_pb = amap.cell_center_world(adj_pb.x, adj_pb.y)
		actions.append({"kind": "plaza_bench_sit", "seat_hint": free_pb.get("anchor_pos", ov_hint), "label": "一起坐下", "icon": "chair", "stand_pos": stand_pb, "face_pos": pb_wp})
	elif ov_type == "placement":
		var pid_s := String(overlap_seat.get("pid", ""))
		var bp: Dictionary = amap.placements.get(pid_s, {}) as Dictionary
		if bp.is_empty():
			var c_ov: Vector2i = overlap_seat.get("cell", Vector2i(-1, -1)) as Vector2i
			if amap.in_bounds(c_ov.x, c_ov.y):
				bp = amap.get_placement_at(c_ov.x, c_ov.y)
		if bp.is_empty():
			return
		var biid := String(bp.get("item_id", ""))
		if db == null or not db.item_has_tag(biid, "seat"):
			return
		var free_os: Dictionary = autonomy.resolve_free_outdoor_seat(db, world_props.catalog if world_props != null else null, amap, bp, ov_hint, "clover") if autonomy != null else Seating.outdoor(db, world_props.catalog if world_props != null else null, amap, bp, ov_hint)
		if free_os.is_empty():
			return
		var bpos := _placement_center_world(amap, bp)
		var sp_seat := _find_best_outdoor_placement_stand(amap, bp, player_actor.current_anchor_pos, float(free_os.get("facing_deg", float(bp.get("rot", 0)))))
		if not sp_seat.is_finite():
			var adj_s := _find_adjacent_walkable_cell(Vector2i(int(bp.get("cx", 0)), int(bp.get("cz", 0))), player_actor.current_anchor_pos)
			sp_seat = amap.cell_center_world(adj_s.x, adj_s.y) if adj_s.x >= 0 else player_actor.current_anchor_pos
		actions.append({"kind": "outdoor_sit", "seat_hint": free_os.get("anchor_pos", ov_hint), "pid": String(bp.get("id", pid_s)), "item_id": biid, "rot": int(bp.get("rot", 0)), "label": "一起坐下", "icon": "chair", "stand_pos": sp_seat, "face_pos": bpos})


func _build_outdoor_ground_actions(amap: IsleTileMapScript, gp: Dictionary, cell: Vector2i) -> Array[Dictionary]:
	var actions: Array[Dictionary] = []
	if amap == null or gp.is_empty() or player_actor == null:
		return actions
	var gk := String(gp.get("kind", ""))
	if (amap.is_harbor_bay() or _is_harbor_builtin_placement(gp)) and gk in ["flower", "weed", "crop"]:
		return actions
	var gpos := amap.cell_center_world(cell.x, cell.y)
	var grect := _outdoor_placement_rect(amap, {"cx": cell.x, "cz": cell.y, "w": 1, "h": 1})
	if gk in Infra.KINDS and amap == tile_map and not is_away_from_main_island():
		return [
			{"kind": "outdoor_decor_edit", "pid": gp.id, "label": "挪动", "icon": "house_edit", "immediate": true},
			{"kind": "outdoor_pickup_furniture", "pid": gp.id, "label": "收回", "icon": "package", "immediate": true},
		]
	if gk == "message_bottle":
		actions.append({"kind": "pickup_bottle", "pid": String(gp["id"]), "label": "漂流瓶", "icon": "gift", "stand_pos": gpos, "face_pos": gpos})
	elif gk == "weed":
		actions.append({"kind": "pickup", "cell": cell, "label": "拔草", "icon": "leaf", "stand_pos": gpos, "face_pos": gpos})
	elif gk == "flower":
		var has_wc_fl := _is_tool_equipped("watering_can")
		var has_sh_fl := _is_tool_equipped("shovel")
		var adj_fl := _find_adjacent_walkable_cell(cell, player_actor.current_anchor_pos)
		var sp_fl := amap.cell_center_world(adj_fl.x, adj_fl.y) if adj_fl.x >= 0 else gpos
		var fl_iid := IsleRocksAndDigScript.resolve_flower_dig_item_id(gp, db)
		var fl_nm := db.get_item_name(fl_iid) if (not fl_iid.is_empty() and db.has_item(fl_iid)) else "花朵"
		var fl_md: Dictionary = gp.get("meta", {}) as Dictionary if (gp.get("meta") is Dictionary) else {}
		if has_wc_fl:
			var w_lbl := "浇水舒叶" if bool(fl_md.get("wilted", false)) else "浇水育花"
			actions.append({"kind": "water_cell", "cell": cell, "require_tool": "watering_can", "label": w_lbl, "icon": "sparkle", "stand_pos": sp_fl, "face_pos": gpos})
		if is_visiting_home() and home_visit.tier == "full":
			actions.append({"kind":"home_move_flower","pid":gp.id,"cell":cell,"label":"移到脚边","icon":"leaf","stand_pos":sp_fl,"face_pos":gpos})
		elif has_sh_fl:
			actions.append({"kind": "shovel_cell", "cell": cell, "require_tool": "shovel", "label": "挖·%s" % fl_nm, "icon": "flower_bell" if fl_iid == "flower_lily_of_valley" else "leaf", "stand_pos": sp_fl, "face_pos": gpos})
	elif gk == "crop":
		var c_md: Dictionary = gp.get("meta", {}) as Dictionary if (gp.get("meta") is Dictionary) else {}
		var c_stg := int(c_md.get("stage", 0))
		var adj_cr := _find_adjacent_walkable_cell(cell, player_actor.current_anchor_pos)
		var sp_cr := amap.cell_center_world(adj_cr.x, adj_cr.y) if adj_cr.x >= 0 else gpos
		if c_stg >= 3:
			actions.append({"kind": "harvest_crop", "cell": cell, "label": "采收农作物", "icon": "crop_wheat", "stand_pos": gpos, "face_pos": gpos})
		if _is_tool_equipped("watering_can"):
			var cw_lbl := "浇水舒叶" if bool(c_md.get("wilted", false)) else "浇灌提产"
			actions.append({"kind": "water_cell", "cell": cell, "require_tool": "watering_can", "label": cw_lbl, "icon": "sparkle", "stand_pos": sp_cr, "face_pos": gpos})
		if _is_tool_equipped("shovel"):
			actions.append({"kind": "shovel_cell", "cell": cell, "require_tool": "shovel", "label": "挖起幼苗", "icon": "shovel_build", "stand_pos": sp_cr, "face_pos": gpos})
	elif gk == "gyroid_spot":
		if _is_tool_equipped("shovel"):
			var adj_gy := _find_adjacent_walkable_cell(cell, player_actor.current_anchor_pos)
			var sp_gy := amap.cell_center_world(adj_gy.x, adj_gy.y) if adj_gy.x >= 0 else gpos
			actions.append({"kind": "shovel_cell", "cell": cell, "require_tool": "shovel", "label": "挖陶俑", "icon": "gyroid", "stand_pos": sp_gy, "face_pos": gpos})
	elif gk == "gyroid_buried_fragment":
		var adj_gf := _find_adjacent_walkable_cell(cell, player_actor.current_anchor_pos)
		var sp_gf := amap.cell_center_world(adj_gf.x, adj_gf.y) if adj_gf.x >= 0 else gpos
		if _is_tool_equipped("watering_can"):
			actions.append({"kind": "water_cell", "cell": cell, "require_tool": "watering_can", "label": "浇水催芽", "icon": "sparkle", "stand_pos": sp_gf, "face_pos": gpos})
		if _is_tool_equipped("shovel"):
			actions.append({"kind": "shovel_cell", "cell": cell, "require_tool": "shovel", "label": "挖出碎片", "icon": "gyroid", "stand_pos": sp_gf, "face_pos": gpos})
	elif gk == "ground_item" or gk == "shell" or gk == "lake_forage" or gk == "star_shard":
		var nm := db.get_item_name(String(gp.get("item_id", "")))
		var pick_pfx := "采" if gk == "lake_forage" else "拾"
		actions.append({"kind": "pickup", "cell": cell, "label": "%s·%s" % [pick_pfx, nm], "icon": "meteor" if gk == "star_shard" else ("leaf" if gk == "lake_forage" else "hand"), "stand_pos": gpos, "face_pos": gpos})
	elif gk == "comm_part":
		if _is_tool_equipped("shovel"):
			var adj_cp := _find_adjacent_walkable_cell(cell, player_actor.current_anchor_pos)
			var sp_cp := amap.cell_center_world(adj_cp.x, adj_cp.y) if adj_cp.x >= 0 else gpos
			actions.append({"kind": "dig_comm_part", "pid": String(gp["id"]), "cell": cell, "require_tool": "shovel", "label": "挖通讯零件", "icon": "hammer", "stand_pos": sp_cp, "face_pos": gpos})
	elif gk == "glow_hole":
		var adj_gh := _find_adjacent_walkable_cell(cell, player_actor.current_anchor_pos)
		var sp_gh := amap.cell_center_world(adj_gh.x, adj_gh.y) if adj_gh.x >= 0 else gpos
		var bag_slot := _find_first_bells_bag_slot()
		var can_bury := (bag_slot >= 0) or (wallet != null and wallet.pocket_bells >= 1000)
		if can_bury:
			actions.append({"kind": "bury_glow_hole", "pid": String(gp["id"]), "cell": cell, "label": "种摇钱树", "icon": "bell_bag", "stand_pos": sp_gh, "face_pos": gpos})
		if _is_tool_equipped("shovel"):
			actions.append({"kind": "shovel_cell", "cell": cell, "require_tool": "shovel", "label": "填平坑", "icon": "hammer", "stand_pos": sp_gh, "face_pos": gpos})
	elif gk in ["glow_spot", "clam_spurt", "hole"]:
		if _is_tool_equipped("shovel"):
			var adj_g := _find_adjacent_walkable_cell(cell, player_actor.current_anchor_pos)
			var sp_g := amap.cell_center_world(adj_g.x, adj_g.y) if adj_g.x >= 0 else gpos
			var lbl_g := "挖金光" if gk == "glow_spot" else ("挖蛤蜊" if gk == "clam_spurt" else "填平坑")
			actions.append({"kind": "shovel_cell", "cell": cell, "require_tool": "shovel", "label": lbl_g, "icon": "hammer", "stand_pos": sp_g, "face_pos": gpos})
	_tag_actions_interact_rect(actions, grect)
	return actions


func _build_outdoor_placement_actions(amap: IsleTileMapScript, bp: Dictionary, cell: Vector2i, on_tour: bool, seat_hint: Vector3, fast_nearby: bool = false) -> Array[Dictionary]:
	var actions: Array[Dictionary] = []
	if amap == null or bp.is_empty() or player_actor == null:
		return actions
	var bk := String(bp.get("kind", ""))
	var bpos := amap.cell_center_world(cell.x, cell.y)
	if not on_tour and bk == "villager_house":
		var h_vid := String(bp.get("npc_id", ""))
		var vhx := int(bp.get("cx", cell.x))
		var vhz := int(bp.get("cz", cell.y))
		var vhw := maxi(2, int(bp.get("w", 3)))
		var vhh := maxi(2, int(bp.get("h", 3)))
		var v_door := _find_building_front_door_pos(amap, vhx, vhz, vhw, vhh)
		var v_face := amap.cell_center_world(vhx + int(vhw / 2), vhz + vhh - 1)
		if villagers.manager_only and h_vid == IsleVillagersScript.MANAGER_ID:
			actions.append({"kind": "shop", "label": "进入：搭档小屋", "icon": "home", "stand_pos": v_door, "face_pos": v_face})
			return actions
		actions.append({"kind": "visit_villager_house", "npc_id": h_vid, "label": "进入：%s家" % db.get_npc_name(h_vid), "icon": "home", "stand_pos": v_door, "face_pos": v_face})
		return actions
	if bk == "harbor_photo_stage_wing" and is_on_harbor():
		var wing_s := String(bp.get("wing", "w"))
		var near_slot = _harbor_gen_script().find_nearest_free_photo_stage_slot(seat_hint, Callable(self, "_is_harbor_stage_slot_occupied"), wing_s)
		var stage_face: Vector3 = (near_slot.get("world_pos", bpos) as Vector3) if not near_slot.is_empty() else bpos
		var approach_c := Vector2i(clampi(cell.x, 51, 61), 58)
		var sp_stage := amap.cell_center_world(approach_c.x, approach_c.y)
		if not amap.get_walkable_land(approach_c.x, approach_c.y):
			var adj_stg := _find_adjacent_walkable_cell(cell, player_actor.current_anchor_pos)
			if adj_stg.x >= 0:
				sp_stage = amap.cell_center_world(adj_stg.x, adj_stg.y)
		actions.append({
			"kind": "harbor_stage_stand",
			"wing": wing_s,
			"seat_hint": seat_hint,
			"label": "站上合影台" if not near_slot.is_empty() else "合影台已满",
			"icon": "camera",
			"disabled": near_slot.is_empty(),
			"disabled_toast": "合影台 48 席已满，可以直接站在台前广场空地同框合影！",
			"stand_pos": sp_stage,
			"face_pos": stage_face,
		})
		return actions
	var brect := _outdoor_placement_rect(amap, bp)
	if bk in ["furniture", "fence"]:
		bpos = _placement_center_world(amap, bp)
	var seat_rot_f := NAN
	if not fast_nearby and bk in ["furniture", "fence"]:
		var biid_pre := String(bp.get("item_id", ""))
		if db != null and db.item_has_tag(biid_pre, "seat"):
			seat_rot_f = float(bp.get("rot", 0))
			var seat_out := Seating.outdoor(db, world_props.catalog if world_props != null else null, amap, bp, seat_hint)
			if seat_out.has("facing_deg"):
				seat_rot_f = float(seat_out.get("facing_deg", seat_rot_f))
	var sp_b := player_actor.current_anchor_pos if fast_nearby else (_find_best_outdoor_placement_stand(amap, bp, player_actor.current_anchor_pos, seat_rot_f) if bk in ["furniture", "fence"] else Vector3.INF)
	if not sp_b.is_finite():
		var adj_b2 := _find_adjacent_walkable_cell(cell, player_actor.current_anchor_pos)
		if adj_b2.x >= 0:
			sp_b = amap.cell_center_world(adj_b2.x, adj_b2.y)
	if not sp_b.is_finite():
		return actions
	if bk in ["furniture", "fence"]:
		var biid := String(bp.get("item_id", ""))
		var bpid := String(bp.get("id", ""))
		var b_meta: Dictionary = bp.get("meta", {}) as Dictionary if (bp.get("meta") is Dictionary) else {}
		if not on_tour and IsleFoodEcologyScript.is_picnic_basket(biid):
			var pic_dishes := IsleFoodEcologyScript.get_picnic_dishes(bp)
			if not pic_dishes.is_empty():
				for pdp in IsleContextMenuScript.build_dining_pills({
					"source_kind": "picnic",
					"site_id": "outdoors",
					"picnic_pid": bpid,
					"pid": bpid,
					"item_id": biid,
					"served_portions": pic_dishes.size() * 2,
					"stand_pos": sp_b,
					"face_pos": bpos,
				}):
					actions.append(pdp)
			if pic_dishes.size() < IsleFoodEcologyScript.PICNIC_BASKET_MAX_DISHES and _find_first_pocket_dish_slot() >= 0:
				actions.append({"kind": "g1_serve_picnic_dish", "pid": bpid, "item_id": biid, "label": "摆上料理", "icon": "cooking_pot", "stand_pos": sp_b, "face_pos": bpos})
		if not on_tour and IsleHabitatsScript.is_habitat(biid, b_meta, db):
			for ohp in IsleContextMenuScript.build_habitat_pills({
				"scope": "outdoor",
				"pid": bpid,
				"item_id": biid,
				"meta": b_meta,
				"stand_pos": sp_b,
				"face_pos": bpos,
			}):
				actions.append(ohp)
		if not on_tour and IsleFishingScript.is_creel_placement(bp):
			var creel_st := String(b_meta.get("creel_state", "armed"))
			actions.append({
				"kind": "collect_lake_creel",
				"pid": bpid,
				"label": "收起鱼笼渔获" if creel_st == "ready" else "鱼笼待收获",
				"icon": "fish",
				"disabled": creel_st != "ready",
				"disabled_toast": "鱼笼正在静候渔获，约 20 分钟或次日 05:00 后即可收网",
				"stand_pos": sp_b,
				"face_pos": bpos,
			})
		if biid == "furn_diy_workbench" or (db != null and db.item_has_tag(biid, "workbench")):
			actions.append({"kind": "diy_workbench", "label": "工作台", "icon": "hammer", "stand_pos": sp_b, "face_pos": bpos})
		elif db != null and db.item_has_tag(biid, "terminal"):
			actions.append({"kind": "nook_stop", "label": "终端机", "icon": "terminal", "stand_pos": sp_b, "face_pos": bpos})
		elif db != null and db.item_has_tag(biid, "bulletin"):
			actions.append({"kind": "home_bulletin", "label": "查看公告", "icon": "newspaper", "stand_pos": sp_b, "face_pos": bpos})
		elif db != null and db.item_has_tag(biid, "flagpole"):
			actions.append({"kind": "open_flag_editor", "label": "更换旗帜", "icon": "flag", "stand_pos": sp_b, "face_pos": bpos})
		elif db != null and db.item_has_tag(biid, "cooking"):
			actions.append({"kind": "open_cooking_station", "label": "厨房烹饪", "icon": "cooking_pot", "stand_pos": sp_b, "face_pos": bpos})
		elif db != null and db.item_has_tag(biid, "fridge"):
			actions.append({"kind": "open_fridge", "label": "打开冰箱", "icon": "cooking_pot", "stand_pos": sp_b, "face_pos": bpos})
		elif db != null and db.item_has_tag(biid, "planter"):
			var bp_m: Dictionary = bp.get("meta", {}) as Dictionary if (bp.get("meta") is Dictionary) else {}
			var has_pl: bool = (bp_m.get("planted") is Dictionary) and not (bp_m["planted"] as Dictionary).is_empty()
			if has_pl:
				if _is_tool_equipped("watering_can"):
					actions.append({"kind": "planter_water", "pid": bpid, "require_tool": "watering_can", "label": "浇盆花", "icon": "sparkle", "stand_pos": sp_b, "face_pos": bpos})
				actions.append({"kind": "planter_retrieve", "pid": bpid, "label": "取出花株", "icon": "leaf", "stand_pos": sp_b, "face_pos": bpos})
			elif _find_first_planter_flower_slot() >= 0:
				actions.append({"kind": "planter_plant", "pid": bpid, "label": "移栽入箱", "icon": "leaf", "stand_pos": sp_b, "face_pos": bpos})
		elif db != null and (db.item_has_tag(biid, "wardrobe") or biid.find("wardrobe") >= 0 or biid.find("dresser") >= 0):
			actions.append({"kind": "open_wardrobe", "label": "换装衣橱", "icon": "shirt", "stand_pos": sp_b, "face_pos": bpos})
			if not on_tour and _is_storage_furniture(biid):
				actions.append({"kind": "open_home_storage", "label": "打开储物", "icon": "package", "stand_pos": sp_b, "face_pos": bpos})
		elif not on_tour and _is_storage_furniture(biid):
			actions.append({"kind": "open_home_storage", "label": "打开储物", "icon": "package", "stand_pos": sp_b, "face_pos": bpos})
		elif db != null and (db.item_has_tag(biid, "vanity") or db.item_has_tag(biid, "mirror") or biid.find("vanity") >= 0 or biid.find("mirror") >= 0):
			actions.append({"kind": "open_character_studio", "label": "角色自定义", "icon": "sparkle", "stand_pos": sp_b, "face_pos": bpos})
		elif db != null and db.item_has_tag(biid, "seat"):
			actions.append({"kind": "outdoor_sit", "seat_hint": seat_hint, "pid": bpid, "item_id": biid, "rot": int(bp.get("rot", 0)), "label": "坐下", "icon": "chair", "stand_pos": sp_b, "face_pos": bpos})
		if db != null and db.item_has_tag(biid, "light"):
			var l_off := _outdoor_light_off_pids.has(bpid)
			actions.append({"kind": "outdoor_toggle_light", "pid": bpid, "item_id": biid, "label": "开灯" if l_off else "关灯", "icon": "sun", "stand_pos": sp_b, "face_pos": bpos})
		elif db != null and db.item_has_tag(biid, "music"):
			if _is_jukebox_item(biid) and concert != null:
				for ojp in IsleContextMenuScript.build_jukebox_pills({
					"scope": "outdoor",
					"pid": bpid,
					"item_id": biid,
					"arrangement_mode": String(concert.get("active_arrangement_mode")),
					"is_playing": not _outdoor_inactive_music_pids.has(bpid),
					"custom_midi_active": not String(concert.get("active_custom_midi_path")).is_empty(),
					"stand_pos": sp_b,
					"face_pos": bpos,
				}):
					actions.append(ojp)
			else:
				for oip in IsleContextMenuScript.build_instrument_pills({
					"scope": "outdoor",
					"pid": bpid,
					"item_id": biid,
					"label": db.get_item_name(biid),
					"world_pos": bpos,
					"can_jam_sync": true,
					"stand_pos": sp_b,
					"face_pos": bpos,
				}):
					actions.append(oip)
		elif db != null and db.gyroids_by_id.has(biid):
			for ogp in IsleContextMenuScript.build_gyroid_pills({
				"scope": "outdoor",
				"pid": bpid,
				"item_id": biid,
				"meta": b_meta,
				"stand_pos": sp_b,
				"face_pos": bpos,
			}):
				actions.append(ogp)
		if amap.is_harbor_bay() and bool(b_meta.get("harbor_shared_furn", false)):
			var sh_uid := String(b_meta.get("harbor_furn_uid", ""))
			var sh_owner_fp := String(b_meta.get("owner_fp", "")).strip_edges().to_lower()
			var sh_owner_nm := String(b_meta.get("owner_name", "旅人")).strip_edges()
			var my_fp_h = harbor_shared_items._my_fp_id() if harbor_shared_items != null else ""
			if not sh_uid.is_empty() and sh_owner_fp == my_fp_h:
				actions.append({"kind": "harbor_stow_furn", "furn_uid": sh_uid, "pid": bpid, "label": "收回口袋", "icon": "package", "stand_pos": sp_b, "face_pos": bpos})
			else:
				actions.append({"kind": "harbor_inspect_furn", "furn_uid": sh_uid, "owner_name": sh_owner_nm, "label": "%s 摆放的家具" % sh_owner_nm, "icon": "sparkle", "immediate": true})
		var out_tt_bid := _resolve_tabletop_box_id_from_placement(biid, b_meta)
		if not out_tt_bid.is_empty():
			var sh_fuid_tt := bpid if is_home_multiplayer() else String(b_meta.get("harbor_furn_uid", ""))
			_append_tabletop_box_context_actions(actions, out_tt_bid, sh_fuid_tt, sp_b, bpos)
		if not on_tour:
			if is_visiting_home():
				if biid.begins_with("fence_gate_") and String(b_meta.get("gate_mode", "auto")) != "bolted":
					actions.append({"kind":"home_gate","pid":bpid,"label":"开关栅栏门","icon":"home","stand_pos":sp_b,"face_pos":bpos})
				if biid == "furn_moss_stone_well":
					actions.append({"kind": "draw_well", "pid": bpid, "label": "摇辘轳提水", "icon": "leaf", "stand_pos": sp_b, "face_pos": bpos})
				if home_visit.ops.can_guest_edit_outdoor_placement(bpid):
					actions.append({"kind": "outdoor_decor_edit", "pid": bpid, "label": "挪动", "icon": "house_edit", "immediate": true})
					actions.append({"kind": "outdoor_pickup_furniture", "pid": bpid, "cell": cell, "label": "收回", "icon": "package", "stand_pos": sp_b, "face_pos": bpos})
			else:
				if biid.begins_with("fence_gate_"):
					for mode in ["auto", "open", "bolted"]:
						if mode != b_meta.get("gate_mode", "auto"):
							actions.append({"kind": "gate_mode", "mode": mode, "pid": bpid, "label": {"auto": "自动感应", "open": "常开", "bolted": "插销合拢"}[mode], "icon": "house_edit", "immediate": true})
				if db.item_has_tag(biid, "sign"):
					actions.append({"kind": "sign_design", "pid": bpid, "label": "换图案", "icon": "leaf", "immediate": true})
				if biid == "furn_moss_stone_well":
					actions.append({"kind": "draw_well", "pid": bpid, "label": "摇辘轳提水", "icon": "leaf", "stand_pos": sp_b, "face_pos": bpos})
				actions.append({"kind": "outdoor_workbench", "label": "装修工作台", "icon": "hammer", "immediate": true})
				if not (is_home_multiplayer() and home_visit != null and home_visit.ops.is_outdoor_group_in_use_for_host(amap, bpid)):
					actions.append({"kind": "outdoor_decor_edit", "pid": bpid, "label": "挪动", "icon": "house_edit", "immediate": true})
					actions.append({"kind": "outdoor_pickup_furniture", "pid": bpid, "cell": cell, "label": "收回口袋", "icon": "package", "stand_pos": sp_b, "face_pos": bpos})
	elif bk == "rock":
		if _is_tool_equipped("shovel"):
			var rpid_b := String(bp["id"])
			var can_smash := stamina != null and stamina.current > 0
			var rem_hits := rocks_dig.remaining_rock_hits(rpid_b) if rocks_dig != null else 8
			if can_smash:
				actions.append({
					"kind": "hit_rock",
					"pid": rpid_b,
					"cell": cell,
					"require_tool": "shovel",
					"label": "挖走石头",
					"icon": "shovel_build",
					"stand_pos": sp_b,
					"face_pos": bpos,
				})
			else:
				if rem_hits > 0:
					actions.append({
						"kind": "hit_rock",
						"pid": rpid_b,
						"cell": cell,
						"require_tool": "shovel",
						"label": "敲矿",
						"icon": "shovel_build",
						"stand_pos": sp_b,
						"face_pos": bpos,
					})
				actions.append({
					"kind": "break_rock", "confirm_menu": true, "no_double_click": true,
					"pid": rpid_b,
					"cell": cell,
					"require_tool": "shovel",
					"label": "凿碎移位",
					"icon": "shovel_build",
					"stand_pos": sp_b,
					"face_pos": bpos,
				})
	elif bk == "shrub" and _is_tool_equipped("shovel"):
		actions.append({"kind": "shovel_cell", "cell": cell, "require_tool": "shovel", "label": "移栽灌木", "icon": "leaf", "stand_pos": sp_b, "face_pos": bpos})
	elif bk == "stump":
		if amap.is_harbor_bay() or _is_harbor_builtin_placement(bp):
			return actions
		if _is_tool_equipped("axe"):
			actions.append({"kind": "chop_stump", "pid": String(bp["id"]), "cell": cell, "require_tool": "axe", "label": "砍断树桩", "icon": "hammer", "stand_pos": sp_b, "face_pos": bpos})
		if _is_tool_equipped("shovel"):
			actions.append({"kind": "shovel_cell", "cell": cell, "require_tool": "shovel", "label": "铲除树桩", "icon": "hammer", "stand_pos": sp_b, "face_pos": bpos})
	elif bk == "money_tree":
		if amap.is_harbor_bay() or _is_harbor_builtin_placement(bp):
			return actions
		actions.append({"kind": "shake_money_tree", "pid": String(bp["id"]), "cell": cell, "label": "摇钱树", "icon": "bell_bag", "stand_pos": sp_b, "face_pos": bpos})
	elif IsleTreesScript.is_tree_kind(bk):
		if amap.is_harbor_bay() or _is_harbor_builtin_placement(bp):
			return actions
		var tpid_a := String(bp["id"])
		var adult := int(bp.get("growth_stage", 4)) == 4
		var has_ax := adult and _is_tool_equipped("axe")
		var has_sh_t := _is_tool_equipped("shovel")
		var can_shake := adult and (trees == null or trees.can_shake_tree(tpid_a))
		var chops_done := int(rocks_dig.tree_chops_today.get(tpid_a, 0)) if rocks_dig != null else 0
		var can_harvest_wood := has_ax and chops_done < 3
		var shake_act := {
			"kind": "tree",
			"pid": tpid_a,
			"cell": cell,
			"label": "摇树",
			"icon": "leaf",
			"stand_pos": sp_b,
			"face_pos": bpos,
		}
		var chop_act := {"kind": "chop_tree", "pid": tpid_a, "cell": cell, "require_tool": "axe", "label": "取木", "icon": "hammer", "stand_pos": sp_b, "face_pos": bpos}
		var fell_act := {"kind": "fell_tree", "pid": tpid_a, "cell": cell, "require_tool": "axe", "label": "砍断", "icon": "hammer", "stand_pos": sp_b, "face_pos": bpos, "no_double_click": true}
		if has_ax:
			if can_harvest_wood:
				actions.append(chop_act)
			else:
				actions.append({
					"kind": "chop_tree",
					"pid": tpid_a,
					"cell": cell,
					"label": "今日已取满",
					"icon": "hammer",
					"disabled": true,
					"disabled_toast": "这棵树今天已经取满木材了",
				})
			actions.append(fell_act)
			if can_shake:
				actions.append(shake_act)
		else:
			if can_shake:
				actions.append(shake_act)
		if not on_tour:
			actions.append({"kind": "growth_lock", "pid": tpid_a, "label": "恢复生长" if bp.get("meta", {}).get("growth_locked", false) else "定格树形", "icon": "leaf", "immediate": true})
		if stamina.current > 0 and has_sh_t:
			actions.append({"kind": "shovel_cell", "cell": cell, "require_tool": "shovel", "label": "移栽挖树", "icon": "leaf", "stand_pos": sp_b, "face_pos": bpos})
	_tag_actions_interact_rect(actions, brect)
	return actions


func resolve_world_actions(hit: Dictionary, for_hover: bool = false) -> Array[Dictionary]:
	## RimWorld target resolver: uses exact 3D ray-vs-AABB volume picking when ray_origin/ray_dir are present,
	## falling back cleanly to ground-cell resolution, and returning prioritized actionable commands.
	var actions: Array[Dictionary] = []
	if not bool(hit.get("ok", false)) or player_actor == null:
		return actions
	if terraforming != null and terraforming.helmet_on and not hit.get("indoor", false) and hit.has("cell") and not is_away_from_main_island():
		actions.append({"kind": "terraform_cell", "cell": hit.cell, "cliff_raise": terraforming.cliff_raise, "label": "施工", "icon": "hardhat", "immediate": true})
		return actions
	var wp: Vector3 = hit["pos"] as Vector3
	var has_ray: bool = hit.has("ray_origin") and hit.has("ray_dir")
	var ro: Vector3 = hit.get("ray_origin", Vector3.ZERO) as Vector3
	var rd: Vector3 = hit.get("ray_dir", Vector3.DOWN) as Vector3

	# === A. 3D Interior Click Resolution ===
	if bool(hit.get("indoor", false)) or (is_interior_active()):
		if not is_interior_active():
			return actions
		var p2 := Vector2(wp.x, wp.z)
		var exit_r: Rect2 = interior_stage.current_mask_info.get("exit_rect", Rect2()) as Rect2
		if exit_r.has_area() and exit_r.grow(0.45).has_point(p2):
			var ec := exit_r.get_center()
			var exit_lbl := "离开咖啡馆" if interior_stage.site_id == "cafe_shop" else ("离开小屋" if interior_stage.site_id == Cabin.SITE else "走出家门")
			actions.append({"kind": "exit_interior", "label": exit_lbl, "icon": "logout", "stand_pos": Vector3(ec.x, 0.0, ec.y - 0.15), "face_pos": Vector3(ec.x, 0.0, ec.y + 0.4)})
			return actions
		if is_multiplayer_active() and harbor_peers != null:
			var in_peer_hit: Dictionary = harbor_peers.pick_peer_by_ray(ro, rd, wp, has_ray)
			if not in_peer_hit.is_empty():
				var ip_fp := String(in_peer_hit.get("fp_id", ""))
				var ip_nm := String(in_peer_hit.get("name", "旅人"))
				if is_visiting_home() and ip_fp == IsleVillagersScript.MANAGER_ID and interior_stage.site_id == Cabin.SITE and interior_stage.room_id == "main":
					var sp_p: Vector3 = interior_stage.walk.clamp_to_nearest_walkable(Vector3(wp.x, 0.0, wp.z + 1.45), player_actor.current_anchor_pos)
					actions.append({"kind": "cabin_sell", "label": "出售物品", "icon": "coin", "stand_pos": sp_p, "face_pos": wp})
				actions.append({"kind": "harbor_peer_card", "fp_id": ip_fp, "name": ip_nm, "label": "查看 %s 的护照" % ip_nm, "icon": "passport", "immediate": true})
				return actions
		var link_hit: Dictionary = {}
		var link_t := INF
		for lk_v in (interior_stage.current_mask_info.get("links", []) as Array):
			var lk := lk_v as Dictionary
			var lr: Rect2 = lk.get("rect", Rect2()) as Rect2
			var dt := _ray_aabb_t(ro, rd, lk.door_box as AABB) if (has_ray and lk.has("door_box")) else -1.0
			if dt >= 0.0 and dt < link_t:
				link_t = dt
				link_hit = lk
			elif link_hit.is_empty() and lr.has_area() and lr.grow(0.20).has_point(p2):
				link_hit = lk
				link_t = ro.distance_to(Vector3(lr.get_center().x, 0.0, lr.get_center().y)) if has_ray else 0.0
		# Cross-category closest-ray-depth comparison between indoor windows, NPCs, furniture & doorways!
		var win_hit: Dictionary = interior_stage.pick_window_hit_by_ray(ro, rd) if (has_ray and interior_stage.has_method("pick_window_hit_by_ray")) else {}
		var in_npc: Dictionary = {}
		if interior_stage.site_id in ["cafe_shop", Cabin.SITE, "home:player"]:
			in_npc = interior_stage.pick_indoor_npc_by_ray(ro, rd) if has_ray else interior_stage.get_nearest_indoor_npc(wp, 1.45)
		var furn_hit: Dictionary = interior_stage.pick_placed_item_hit_by_ray(ro, rd) if has_ray else {}
		var f_uid := String(furn_hit.get("uid", ""))
		if f_uid.is_empty() and win_hit.is_empty():
			f_uid = interior_stage.pick_placed_item_uid_at_world(wp.x, wp.z)
		# The lobby counter in Partner Cabin is purely decorative on home island; visitors use it to sell items.
		if interior_stage.site_id == Cabin.SITE and f_uid == "counter" and not is_visiting_home():
			f_uid = ""
			furn_hit = {}
		var nt_best := float(in_npc.get("t", INF)) if (not in_npc.is_empty() and in_npc.has("t")) else INF
		var ft_best := float(furn_hit.get("t", INF)) if (not f_uid.is_empty() and furn_hit.has("t")) else INF
		if has_ray and interior_stage.site_id == Cabin.SITE and interior_stage.room_id == "main" and interior_stage.has_method("pick_exhibition_plinth_by_ray"):
			var exh_hit: Dictionary = interior_stage.call("pick_exhibition_plinth_by_ray", ro, rd) as Dictionary
			if not exh_hit.is_empty():
				var et := float(exh_hit.get("t", INF))
				if et <= nt_best and et <= ft_best:
					return _build_exhibition_slot_actions(String(exh_hit.get("slot_id", "exhibit_plinth_0")), exh_hit.get("pos", wp) as Vector3, for_hover)
		if not link_hit.is_empty() and link_t <= nt_best and (f_uid.is_empty() or link_t < ft_best):
			var lr_w: Rect2 = link_hit.get("rect", Rect2()) as Rect2
			var lc := lr_w.get_center()
			var lk_lbl := String(link_hit.get("label", "前往房间"))
			var lk_ic := "home"
			actions.append({"kind": "switch_room", "target_room": String(link_hit.get("target_room", "main")), "entry": String(link_hit.get("entry", "front")), "label": lk_lbl, "icon": lk_ic, "stand_pos": Vector3(lc.x, 0.0, lc.y), "face_pos": Vector3(lc.x, 0.0, lc.y)})
			return actions
		if not win_hit.is_empty():
			var wt := float(win_hit.get("t", INF))
			if wt <= nt_best and wt <= ft_best:
				var w_closed := bool(win_hit.get("closed", false))
				actions.append({
					"kind": "toggle_window_curtain",
					"win_idx": int(win_hit.get("win_idx", 0)),
					"label": "拉开窗帘" if w_closed else "拉上窗帘",
					"icon": "curtain",
					"immediate": true,
				})
				return actions
		var npc_wins := false
		if not in_npc.is_empty():
			if f_uid.is_empty():
				npc_wins = true
			elif has_ray and furn_hit.has("t") and in_npc.has("t"):
				# Resident takes priority over overlapping chairs/sofas/beds they sit on or stand beside.
				npc_wins = float(in_npc["t"]) <= float(furn_hit["t"]) + 1.45
			else:
				npc_wins = true
		if npc_wins:
			var ov_fent: Dictionary = interior_stage.get_furniture_entry(f_uid) if not f_uid.is_empty() else {}
			var ov_hint := ro + rd * float(furn_hit.t) if furn_hit.has("t") else wp
			return _build_indoor_npc_actions(in_npc, false, ov_fent, ov_hint)
		if not f_uid.is_empty():
			var fent = interior_stage.get_furniture_entry(f_uid)
			var seat_hint := ro + rd * float(furn_hit.t) if furn_hit.has("t") else wp
			return _build_indoor_furniture_actions(fent, seat_hint, for_hover)
		if interior_stage.walk.is_point_walkable(wp.x, wp.z, 0.16):
			actions.append({"kind": "walk", "label": "走到这里", "icon": "pin", "stand_pos": wp, "face_pos": wp})
		elif player_actor != null and interior_stage.walk.bounds_rect().grow(0.75).has_point(Vector2(wp.x, wp.z)):
			var cl_in: Vector3 = interior_stage.walk.clamp_to_nearest_walkable(wp, player_actor.current_anchor_pos)
			if Vector2(cl_in.x - wp.x, cl_in.z - wp.z).length() <= 1.85:
				actions.append({"kind": "walk", "label": "走到这里", "icon": "pin", "stand_pos": cl_in, "face_pos": wp})
		return actions

	# === B. Outdoor Island Click Resolution (strictly uses active outdoor map; disables home-island facilities on Mystery Island / Harbor!) ===
	var amap := _active_outdoor_map()
	var on_tour := (mystery_tour != null and mystery_tour.is_active)
	var on_harbor := is_on_harbor()
	var away_from_home := on_tour or on_harbor
	var cell: Vector2i = hit.get("cell", IsleTileMapScript.world_to_cell(wp.x, wp.z)) as Vector2i
	if amap == null or not amap.in_bounds(cell.x, cell.y):
		return actions

	# 0. Active swimming mode takes priority for ocean navigation, diving, otter trade & beach exit!
	if swim_state != null and swim_state.is_in_water():
		if diving != null and diving.otter_visible and Vector2(diving.otter_active_pos.x - wp.x, diving.otter_active_pos.z - wp.z).length() <= 2.4:
			actions.append({"kind": "trade_otter", "label": "送扇贝给浪哲", "icon": "snorkel", "immediate": true, "confirm_menu": true})
			if sea_field != null and sea_field.is_swimmable(cell.x, cell.y):
				var o_sw := amap.cell_center_world(cell.x, cell.y)
				o_sw.y = IsleTileMapScript.WATER_SURFACE_Y
				actions.append({"kind": "swim_to", "label": "游到这里", "icon": "snorkel", "stand_pos": o_sw, "face_pos": o_sw})
			return actions
		if sea_field != null and sea_field.is_swimmable(cell.x, cell.y):
			var sea_w := amap.cell_center_world(cell.x, cell.y)
			sea_w.y = IsleTileMapScript.WATER_SURFACE_Y
			actions.append({"kind": "swim_to", "label": "游到这里", "icon": "snorkel", "stand_pos": sea_w, "face_pos": sea_w})
			actions.append({"kind": "dive", "label": "原地潜入深海", "icon": "snorkel", "immediate": true})
			return actions
		if sea_field != null and sea_field.is_exit_cell(cell):
			var ex_sea := sea_field.get_entry_sea_cell(cell)
			if ex_sea.x >= 0:
				var ex_sw := amap.cell_center_world(ex_sea.x, ex_sea.y)
				ex_sw.y = IsleTileMapScript.WATER_SURFACE_Y
				actions.append({"kind": "exit_water", "cell": cell, "label": "登上沙滩", "icon": "pin", "stand_pos": ex_sw, "face_pos": amap.cell_center_world(cell.x, cell.y)})
				return actions
		actions.append({"kind": "dive", "label": "潜入深海", "icon": "snorkel", "immediate": true})
		return actions

	# 0b. Active fishing bobber takes instant priority on any left click!
	if fishing != null and fishing.cast_state != "idle":
		actions.append({"kind": "reel_fish", "label": "立即收杆" if fishing.cast_state == "biting" else "拉回鱼线", "icon": "fish", "immediate": true})
		return actions

	# 1. Pitching tent during onboarding
	if not away_from_home and onboarding.phase == IsleOnboardingScript.PHASE_PITCH_TENT:
		if amap.get_walkable_land(cell.x, cell.y):
			actions.append({"kind": "walk", "label": "走到这里", "icon": "pin", "stand_pos": amap.cell_center_world(cell.x, cell.y), "face_pos": wp})
		return actions

	# 1b. Exact 3D Ray-vs-AABB Volume Picking (zero vertical projection drift on NPCs, roofs, trees & balloons!)
	var vol_hit: Dictionary = _pick_outdoor_volume_target(ro, rd, amap, on_tour, cell) if has_ray else {}
	var vol_type := String(vol_hit.get("type", ""))
	if vol_type == "placement":
		cell = vol_hit["cell"] as Vector2i
		wp = amap.cell_center_world(cell.x, cell.y)

	# 2. NPC hit check (exact 3D standing/seated volume FIRST, fallback to 1.45m world radius!)
	if is_multiplayer_active() and harbor_peers != null:
		var peer_hit: Dictionary = harbor_peers.pick_peer_by_ray(ro, rd, wp, has_ray)
		if not peer_hit.is_empty():
			var p_fp := String(peer_hit.get("fp_id", ""))
			var p_nm := String(peer_hit.get("name", "旅人"))
			actions.append({"kind": "harbor_peer_card", "fp_id": p_fp, "name": p_nm, "label": "查看 %s 的护照" % p_nm, "icon": "passport", "immediate": true})
			return actions
	if is_multiplayer_active() and harbor_shared_items != null:
		var drop_hit: Dictionary = harbor_shared_items.pick_ground_drop_near(wp, 1.55)
		if not drop_hit.is_empty():
			var d_uid := String(drop_hit.get("drop_uid", ""))
			var d_owner := String(drop_hit.get("owner_fp", "")).strip_edges().to_lower()
			var d_cell := Vector2i(int(round(float(drop_hit.get("gx", cell.x)))), int(round(float(drop_hit.get("gz", cell.y)))))
			var d_wp := amap.cell_center_world(d_cell.x, d_cell.y)
			var d_stand_c := _find_nearest_walkable_dry_cell(amap, d_cell, 4)
			var is_mine_drop = d_owner == harbor_shared_items._my_fp_id()
			actions.append({
				"kind": "harbor_claim_drop",
				"drop_uid": d_uid,
				"owner_fp": d_owner,
				"label": "收回礼物" if is_mine_drop else "拾取海港礼物",
				"icon": "package",
				"stand_pos": amap.cell_center_world(d_stand_c.x, d_stand_c.y),
				"face_pos": d_wp,
			})
			return actions
	if world_props != null and (vol_type.is_empty() or vol_type == "npc"):
		var npc: Dictionary = {"npc_id": String(vol_hit["npc_id"]), "pos": vol_hit["pos"]} if vol_type == "npc" else world_props.get_nearest_npc(wp, 1.45)
		if not npc.is_empty():
			var ov_seat: Dictionary = vol_hit.get("overlap_seat", {}) as Dictionary if vol_type == "npc" else {}
			return _build_outdoor_npc_actions(npc, amap, on_tour, ov_seat)

	# 3-5b. Home-Island Facilities ONLY (strictly disabled on Mystery Island tours & Harbor!)
	if not away_from_home:
		# 3. Plaza Facilities (Nook Stop Terminal, DIY Stump)
		var po := amap.get_plaza_origin()
		var atm_c := Vector2i(po.x + 1, po.y + 1)
		# The tent footprint must win over the nearby plaza hit areas. Without this guard,
		# a starter tent placed beside the plaza exposes only the terminal/workbench menu.
		var clicked_player_home := false
		if onboarding.player_tent_cell.x >= 0:
			var early_tc := onboarding.player_tent_cell
			var early_pl := amap.get_placement_at(early_tc.x, early_tc.y)
			var early_w := maxi(3, int(early_pl.get("w", 4 if home.stage >= 1 else 3)))
			var early_h := maxi(3, int(early_pl.get("h", 3)))
			var early_door := Vector2i(early_tc.x + int(early_w / 2), early_tc.y + early_h)
			clicked_player_home = vol_type == "player_home" or Rect2i(early_tc.x, early_tc.y, early_w, early_h).has_point(cell) or cell == early_door
		var clicked_partner_cabin := false
		var pcab_rec := amap.placements.get("vhouse_%s" % IsleVillagersScript.MANAGER_ID, {}) as Dictionary if (villagers != null and villagers.manager_only and not villagers.cabin_pending) else {}
		if not pcab_rec.is_empty():
			var pcx := int(pcab_rec.get("cx", 0))
			var pcz := int(pcab_rec.get("cz", 0))
			var pcw := maxi(2, int(pcab_rec.get("w", 2)))
			var pch := maxi(2, int(pcab_rec.get("h", 2)))
			# Include full building footprint AND entire front doorway apron row (left/center/right)!
			clicked_partner_cabin = (vol_type == "partner_cabin") or (vol_type.is_empty() and Rect2i(pcx, pcz, pcw, pch + 1).has_point(cell))
		if clicked_partner_cabin:
			var pcx2 := int(pcab_rec.get("cx", 0))
			var pcz2 := int(pcab_rec.get("cz", 0))
			var pcw2 := maxi(2, int(pcab_rec.get("w", 2)))
			var pch2 := maxi(2, int(pcab_rec.get("h", 2)))
			var pc_door := _find_building_front_door_pos(amap, pcx2, pcz2, pcw2, pch2)
			var pc_face := amap.cell_center_world(pcx2 + int(pcw2 / 2), pcz2 + pch2 - 1)
			actions.append({"kind": "shop", "label": "进入：搭档小屋", "icon": "home", "stand_pos": pc_door, "face_pos": pc_face})
			return actions
		var movable_plaza_r := bool(amap.landmarks.get("plaza_props_movable", false))
		if not movable_plaza_r and not clicked_player_home and (vol_type == "atm" or (vol_type.is_empty() and cell.distance_to(atm_c) <= 0.85)):
			actions.append({"kind": "nook_stop", "label": "终端机", "icon": "terminal", "stand_pos": amap.cell_center_world(po.x + 1, po.y + 2), "face_pos": amap.cell_center_world(atm_c.x, atm_c.y)})
			return actions
		var diy_c := Vector2i(po.x + 4, po.y + 1)
		if not movable_plaza_r and not clicked_player_home and (vol_type == "plaza_diy" or (vol_type.is_empty() and cell.distance_to(diy_c) <= 0.85)):
			actions.append({"kind": "diy_workbench", "label": "工作台", "icon": "hammer", "stand_pos": amap.cell_center_world(po.x + 4, po.y + 2), "face_pos": amap.cell_center_world(diy_c.x, diy_c.y)})
			return actions
		if not movable_plaza_r and not clicked_player_home and world_props != null:
			var pb_r: Dictionary = world_props.get_plaza_bench_info()
			if not pb_r.is_empty():
				var pb_wp: Vector3 = pb_r.get("world_pos", Vector3.ZERO) as Vector3
				var pb_hit := (vol_type == "plaza_bench") or (vol_type.is_empty() and Vector2(wp.x - pb_wp.x, wp.z - pb_wp.z).length() <= 1.25)
				if pb_hit:
					var seat_b: Dictionary = Seating.resolve_block(world_props.catalog, String(pb_r.get("block_id", "prop_garden_bench")), String(pb_r.get("uid", "plaza_garden_bench")), pb_wp, float(pb_r.get("rot_deg", -14.0)), vol_hit.get("pos", wp), -1, float(pb_r.get("scale", 1.14)))
					var stand_pb: Vector3 = seat_b.get("stand_front_pos", pb_wp + Vector3(0.0, 0.0, 1.35)) as Vector3
					var sc_pb := IsleTileMapScript.world_to_cell(stand_pb.x, stand_pb.z)
					if not amap.in_bounds(sc_pb.x, sc_pb.y) or not amap.get_walkable_land(sc_pb.x, sc_pb.y):
						var adj_pb := _find_adjacent_walkable_cell(IsleTileMapScript.world_to_cell(pb_wp.x, pb_wp.z), player_actor.current_anchor_pos)
						if adj_pb.x >= 0:
							stand_pb = amap.cell_center_world(adj_pb.x, adj_pb.y)
					actions.append({"kind": "plaza_bench_sit", "seat_hint": vol_hit.get("pos", wp), "label": "坐下", "icon": "chair", "stand_pos": stand_pb, "face_pos": pb_wp})
					return actions
		if villagers != null and villagers.manager_only and villagers.cabin_pending and onboarding.phase == IsleOnboardingScript.PHASE_ACTIVE:
			var pslot_c := amap.get_plaza_cabin_cell()
			var pslot_r := Rect2i(pslot_c.x, pslot_c.y, 2, 2)
			if vol_type == "plaza_cabin_plot" or (vol_type.is_empty() and pslot_r.has_point(cell)):
				var p_stand := _find_building_front_door_pos(amap, pslot_c.x, pslot_c.y, 2, 2)
				var p_face := amap.cell_center_world(pslot_c.x + 1, pslot_c.y + 1)
				actions.append({"kind": "place_partner_cabin_plaza", "label": "安放搭档小屋", "icon": "home", "stand_pos": p_stand, "face_pos": p_face})
				return actions

		# 3b. G10 Plaza Easel Exhibition Canvas
		if world_props != null and world_props.has_method("get_plaza_easel_info"):
			var easel_inf: Dictionary = world_props.call("get_plaza_easel_info") as Dictionary
			if not easel_inf.is_empty():
				var e_wp: Vector3 = easel_inf.get("world_pos", Vector3.INF) as Vector3
				var e_c: Vector2i = easel_inf.get("cell", Vector2i(-1, -1)) as Vector2i
				if (e_c.x >= 0 and cell == e_c) or (e_wp.is_finite() and Vector2(wp.x - e_wp.x, wp.z - e_wp.z).length() <= 1.2):
					return _build_exhibition_slot_actions("plaza_easel", e_wp if e_wp.is_finite() else amap.cell_center_world(cell.x, cell.y), for_hover)

		# 4. Player Tent / House & Mailbox (ALWAYS approaches SOUTH front doorway!)
		if onboarding.player_tent_cell.x >= 0:
			var tc := onboarding.player_tent_cell
			var pt_pl := amap.get_placement_at(tc.x, tc.y)
			var h_bw := maxi(3, int(pt_pl.get("w", 4 if home.stage >= 1 else 3)))
			var h_bh := maxi(3, int(pt_pl.get("h", 3)))
			var mb_c := Vector2i(tc.x, tc.y + h_bh)
			var door_c := Vector2i(tc.x + int(h_bw / 2), tc.y + h_bh)
			var door_w := _find_building_front_door_pos(amap, tc.x, tc.y, h_bw, h_bh)
			var mb_stand := _find_building_front_door_pos(amap, tc.x, tc.y, 1, h_bh)
			if (vol_type == "mailbox" or (vol_type.is_empty() and cell == mb_c)) and onboarding.phase == IsleOnboardingScript.PHASE_ACTIVE:
				var has_new_mail := mailbox != null and (mailbox.unread_count() > 0 or mailbox.unclaimed_count() > 0)
				actions.append({"kind": "mailbox", "label": "看信箱（有新信）" if has_new_mail else "看晨报 / 信箱", "icon": "mail" if has_new_mail else "newspaper", "stand_pos": mb_stand, "face_pos": amap.cell_center_world(mb_c.x, mb_c.y)})
				if has_new_mail:
					actions.append({"kind": "open_almanac", "label": "每日晨报", "icon": "newspaper", "stand_pos": mb_stand, "face_pos": amap.cell_center_world(mb_c.x, mb_c.y)})
				return actions
			var house_r := Rect2i(tc.x, tc.y, h_bw, h_bh)
			if vol_type == "player_home" or (vol_type.is_empty() and (house_r.has_point(cell) or cell == door_c)):
				var face_h := amap.cell_center_world(tc.x + int(h_bw / 2), tc.y + h_bh - 1)
				if onboarding.phase == IsleOnboardingScript.PHASE_DAY1_SLEEP:
					actions.append({"kind": "sleep_tent", "label": "回帐篷睡", "icon": "sleep", "stand_pos": door_w, "face_pos": face_h})
				elif onboarding.phase == IsleOnboardingScript.PHASE_ACTIVE:
					actions.append({"kind": "home_hub", "label": "进入：露营帐篷" if home.stage <= 0 else "进入：我的家", "icon": "home", "stand_pos": door_w, "face_pos": face_h})
					if home.stage >= 1:
						actions.append({"kind": "open_home_storage", "label": "仓库", "icon": "package", "stand_pos": door_w, "face_pos": face_h})
						actions.append({"kind": "open_home_upgrade", "label": "改建", "icon": "roof", "stand_pos": door_w, "face_pos": face_h})
						actions.append({"kind": "mailbox", "label": "信箱", "icon": "mail", "stand_pos": mb_stand, "face_pos": amap.cell_center_world(mb_c.x, mb_c.y)})
				return actions

		# 5. General Store T1 / T2 & Legacy Tailor (disabled in 2-resident core mode; pure-UI shop actions stripped!)
		if not villagers.manager_only and shop != null and shop.stage >= IsleShopScript.STAGE_T2 and shop.building_cell.x >= 0:
			var sc := shop.building_cell
			var sr := Rect2i(sc.x, sc.y, 4, 3)
			var sdoor := Vector2i(sc.x + 2, sc.y + 3)
			if vol_type == "shop" or (vol_type.is_empty() and (sr.has_point(cell) or cell == sdoor or cell == Vector2i(sc.x + 1, sc.y + 3))):
				var hr_now := int(clock.get_datetime().get("hour", 10))
				var renov_now := shop.is_renovating_on_day(clock.get_current_day_key())
				var open_now := (not renov_now) and IsleShopScript.is_store_open(hr_now, town_hall)
				if open_now:
					var stand_s := _find_building_front_door_pos(amap, sc.x, sc.y, 4, 3)
					var face_s := amap.cell_center_world(sc.x + 2, sc.y + 2)
					actions.append({"kind": "enter_shop_t2", "label": "进入：杂货铺", "icon": "shop", "stand_pos": stand_s, "face_pos": face_s})
					return actions

		if not villagers.manager_only and tailor != null and tailor.stage >= IsleTailorScript.STAGE_OPEN and tailor.site_cell.x >= 0:
			var tc_s := tailor.site_cell
			var tr := Rect2i(tc_s.x, tc_s.y, 4, 3)
			var tdoor := Vector2i(tc_s.x + 2, tc_s.y + 3)
			if vol_type == "tailor" or (vol_type.is_empty() and (tr.has_point(cell) or cell == tdoor or cell == Vector2i(tc_s.x + 1, tc_s.y + 3))):
				var hr_t := int(clock.get_datetime().get("hour", 10))
				var open_t := IsleTailorScript.is_open_at_hour(hr_t, town_hall)
				var stand_t := _find_building_front_door_pos(amap, tc_s.x, tc_s.y, 4, 3)
				var face_t := amap.cell_center_world(tc_s.x + 2, tc_s.y + 2)
				actions.append({"kind": "enter_tailor_shop", "label": "进入：云锦衣坊" if open_t else "衣坊已打烊", "icon": "scissors", "disabled": not open_t, "stand_pos": stand_t, "face_pos": face_t})
				return actions

		if cafe != null and cafe.is_open and cafe.building_cell.x >= 0:
			var hcf_c := cafe.building_cell
			var hcf_r := Rect2i(hcf_c.x, hcf_c.y, 4, 3)
			var hcf_door_r := Rect2i(hcf_c.x + 1, hcf_c.y + 3, 2, 1)
			if vol_type == "cafe" or (vol_type.is_empty() and (hcf_r.has_point(cell) or hcf_door_r.has_point(cell))):
				var stand_hcf := _find_building_front_door_pos(amap, hcf_c.x, hcf_c.y, 4, 3)
				var face_hcf := amap.cell_center_world(hcf_c.x + 2, hcf_c.y + 2)
				actions.append({"kind": "enter_cafe_shop", "label": "进入潮音咖啡角", "icon": "coffee", "stand_pos": stand_hcf, "face_pos": face_hcf})
				return actions

	# 5b. Harbor North Plaza "潮音咖啡馆" (Always enterable on Harbor!)
	if on_harbor and amap.placements.has("harbor_cafe"):
		var cf_pl := amap.placements["harbor_cafe"] as Dictionary
		var cf_cx := int(cf_pl.get("cx", 54))
		var cf_cz := int(cf_pl.get("cz", 50))
		var cf_w := maxi(4, int(cf_pl.get("w", 4)))
		var cf_h := maxi(3, int(cf_pl.get("h", 3)))
		var cf_rect := Rect2i(cf_cx, cf_cz, cf_w, cf_h)
		var cf_door_row := Rect2i(cf_cx + 1, cf_cz + cf_h, 2, 1)
		if vol_type == "cafe" or (vol_type.is_empty() and (cf_rect.has_point(cell) or cf_door_row.has_point(cell))):
			var stand_cf := _find_building_front_door_pos(amap, cf_cx, cf_cz, cf_w, cf_h)
			var face_cf := amap.cell_center_world(cf_cx + int(cf_w / 2), cf_cz + cf_h - 1)
			actions.append({"kind": "enter_cafe_shop", "label": "进入潮音咖啡馆", "icon": "coffee", "stand_pos": stand_cf, "face_pos": face_cf})
			return actions

	# 5c. Waterfront Travel Craft & Harbor Return Bollard
	if on_harbor and (vol_type == "airport_craft" or vol_type == "harbor_return_bollard"):
		var ret_face: Vector3 = vol_hit.get("pos", amap.cell_center_world(amap.get_airport_tile().x, amap.get_airport_tile().y)) as Vector3
		var ret_stand := _find_dock_stand_pos(amap, false)
		actions.append({"kind": "return_from_harbor", "label": "返航回家", "icon": "home", "stand_pos": ret_stand, "face_pos": ret_face, "confirm_menu": true})
		return actions
	if vol_type == "airport_craft" and (on_tour or onboarding.phase == IsleOnboardingScript.PHASE_ACTIVE):
		var craft_pos: Vector3 = vol_hit.get("pos", amap.cell_center_world(amap.get_airport_tile().x, amap.get_airport_tile().y)) as Vector3
		var stand_craft := _find_dock_stand_pos(amap, on_tour)
		var is_lk_craft := (not on_tour) and amap.is_lake()
		var lbl_craft := "返回家园" if on_tour else ("乘船出发" if is_lk_craft else "乘机出发")
		var ic_craft := "home" if on_tour else "plane"
		actions.append({"kind": "airport_counter", "label": lbl_craft, "icon": ic_craft, "stand_pos": stand_craft, "face_pos": craft_pos})
		return actions

	# 5d. G7 Ocean Mystery Tour Loaner Wetsuit Rack & Partner Tour Crate
	if on_tour and mystery_tour != null:
		var rack_c := mystery_tour.get_snorkel_rack_cell()
		if rack_c.x >= 0 and mystery_tour.allow_current_tour_swim():
			var rack_wp := amap.cell_center_world(rack_c.x, rack_c.y)
			if cell == rack_c or Vector2(wp.x - rack_wp.x, wp.z - rack_wp.z).length() <= 1.25:
				var adj_rk := _find_adjacent_walkable_cell(rack_c, player_actor.current_anchor_pos)
				var sp_rk := amap.cell_center_world(adj_rk.x, adj_rk.y) if adj_rk.x >= 0 else rack_wp
				var worn_now := swim_state != null and swim_state.tour_loaner_wetsuit_worn
				actions.append({"kind": "toggle_tour_loaner_wetsuit", "label": "归还潜水服" if worn_now else "借用潜水服", "icon": "snorkel", "stand_pos": sp_rk, "face_pos": rack_wp})
				return actions
		var crate_c := mystery_tour.get_tour_crate_cell()
		if crate_c.x >= 0:
			var crate_wp := amap.cell_center_world(crate_c.x, crate_c.y)
			if cell == crate_c or Vector2(wp.x - crate_wp.x, wp.z - crate_wp.z).length() <= 1.25:
				var adj_cr := _find_adjacent_walkable_cell(crate_c, player_actor.current_anchor_pos)
				var sp_cr := amap.cell_center_world(adj_cr.x, adj_cr.y) if adj_cr.x >= 0 else crate_wp
				var c_cnt := mystery_tour.get_tour_crate_count()
				actions.append({"kind": "tour_crate_deposit", "label": "存入远行木箱 (%d/12)" % c_cnt, "icon": "package", "stand_pos": sp_cr, "face_pos": crate_wp})
				if c_cnt > 0:
					actions.append({"kind": "tour_crate_withdraw", "label": "从木箱取出", "icon": "package", "stand_pos": sp_cr, "face_pos": crate_wp})
				return actions

	# 6. Live Bugs & Buzzing Wasp Swarms (exact 3D hit FIRST, fallback to 2.1m ground radius! Only active while holding a net!)
	if bugs != null and _is_tool_equipped("net") and (vol_type.is_empty() or vol_type == "bug"):
		var bug_list: Array = [vol_hit["bd"]] if vol_type == "bug" else bugs.active_bugs.values()
		for bv in bug_list:
			var bd := bv as Dictionary
			var bpos: Vector3 = bd.get("world_pos", Vector3.ZERO) as Vector3
			if vol_type == "bug" or Vector2(bpos.x - wp.x, bpos.z - wp.z).length() <= 2.1:
				var is_sw := bool(bd.get("is_swarm", false))
				var sk := int(bd.get("skittish", 0))
				var dist_p := Vector2(bpos.x - player_actor.current_anchor_pos.x, bpos.z - player_actor.current_anchor_pos.z).length()
				if is_sw:
					actions.append({"kind": "swing_net", "require_tool": "net", "label": "捕黄蜂", "icon": "butterfly", "immediate": dist_p <= 3.4, "stand_pos": player_actor.current_anchor_pos, "face_pos": bpos})
					return actions
				var bcell: Vector2i = bd.get("cell", IsleTileMapScript.world_to_cell(bpos.x, bpos.z)) as Vector2i
				var adj_b := _find_adjacent_walkable_cell(bcell, player_actor.current_anchor_pos)
				if adj_b.x >= 0:
					var sp_bug := amap.cell_center_world(adj_b.x, adj_b.y)
					if sk >= 1:
						actions.append({"kind": "swing_net", "require_tool": "net", "sneak": true, "label": "潜行捕虫", "icon": "butterfly", "stand_pos": sp_bug, "face_pos": bpos})
					else:
						actions.append({"kind": "swing_net", "require_tool": "net", "label": "捕虫", "icon": "butterfly", "stand_pos": sp_bug, "face_pos": bpos})
					return actions

	# 7. Water / Fish Shadow / Ocean Swimming (River, Sea, Pond) — Waterscaping helmet takes priority on freshwater!
	var g := amap.get_ground(cell.x, cell.y)
	if g in [IsleTileMapScript.Ground.RIVER, IsleTileMapScript.Ground.SEA, IsleTileMapScript.Ground.POND, IsleTileMapScript.Ground.WATERFALL]:
		var eq_water_kind := String(IsleToolRingScript.get_equipped_tool_info(pockets, db).get("tool_kind", ""))
		if eq_water_kind == "vault_pole" and amap.is_vault_water(cell.x, cell.y):
			var vc := IsleRocksAndDigScript.find_vault_for_water_click(cell, player_actor.current_anchor_pos, amap)
			if bool(vc.get("ok", false)):
				var sc_v: Vector2i = vc["stand_cell"] as Vector2i
				var tc_v: Vector2i = vc["target_cell"] as Vector2i
				actions.append({
					"kind": "vault_river",
					"target_cell": tc_v,
					"require_tool": "vault_pole",
					"label": "撑杆跳河",
					"icon": "sparkle",
					"stand_pos": amap.cell_center_world(sc_v.x, sc_v.y),
					"face_pos": amap.cell_center_world(tc_v.x, tc_v.y),
				})
		var allow_tour_swim: bool = on_tour and mystery_tour != null and mystery_tour.allow_current_tour_swim()
		var wearing_ws: bool = swim_state != null and swim_state.is_wearing_effective_wetsuit(closet != null and closet.is_wearing_wetsuit(), on_tour, allow_tour_swim, amap)
		if (not away_from_home or allow_tour_swim) and g == IsleTileMapScript.Ground.SEA and wearing_ws and sea_field != null and sea_field.is_swimmable(cell.x, cell.y):
			var entry_c := sea_field.find_nearest_entry_cell(cell, 6)
			if entry_c.x >= 0:
				var adj_sea_c := sea_field.get_entry_sea_cell(entry_c)
				if adj_sea_c.x >= 0:
					actions.append({"kind": "enter_water", "sea_cell": adj_sea_c, "label": "下海潜水", "icon": "snorkel", "stand_pos": amap.cell_center_world(entry_c.x, entry_c.y), "face_pos": amap.cell_center_world(adj_sea_c.x, adj_sea_c.y)})
		# Fishing now uses tactile hold-to-charge casting while holding a rod (no click-to-walk 1-tile shore gate!).
		if pockets.count_item("fish_bait") > 0 and g != IsleTileMapScript.Ground.WATERFALL:
			var shore_b := _find_nearby_shore_cell(amap, cell, player_actor.current_anchor_pos, 3)
			if shore_b.x >= 0:
				var shore_w := amap.cell_center_world(shore_b.x, shore_b.y)
				var water_w := amap.cell_center_world(cell.x, cell.y)
				actions.append({"kind": "scatter_bait", "water_cell": cell, "label": "撒鱼饵", "icon": "sparkle", "stand_pos": shore_w, "face_pos": water_w})
		return actions

	# 8. Ground placements (items, weeds, shells, message bottle, glow spots)
	var gp := amap.get_ground_placement_at(cell.x, cell.y)
	var picked: Dictionary = amap.placements.get(vol_hit.get("pid", ""), gp)
	if picked.get("kind") in ["fence", "furniture"]:
		return _build_outdoor_placement_actions(amap, picked, cell, away_from_home, vol_hit.get("pos", wp), for_hover)
	if not gp.is_empty():
		var g_acts := _build_outdoor_ground_actions(amap, gp, cell)
		if not g_acts.is_empty():
			return g_acts

	# 9. Blocking world props (villager houses ALWAYS approach SOUTH front door; trees, rocks, stumps, money trees, outdoor workbench)
	var bp := amap.get_placement_at(cell.x, cell.y)
	if not bp.is_empty():
		var p_acts := _build_outdoor_placement_actions(amap, bp, cell, away_from_home, vol_hit.get("pos", _placement_center_world(amap, bp)), for_hover)
		if not p_acts.is_empty():
			return p_acts

	var active_nav: IsleTileNavScript = _active_outdoor_nav()
	if amap.get_walkable_land(cell.x, cell.y):
		var cpos := amap.cell_center_world(cell.x, cell.y)
		if not on_harbor and not amap.is_harbor_bay() and _is_tool_equipped("shovel"):
			var cur_s_af := clock.get_season_id() if clock != null else "summer"
			var af_hit := IsleWorldPropsScript.query_ambient_flora_at_cell(amap, cell.x, cell.y, cur_s_af, _get_active_ambient_flora_cleared())
			if not af_hit.is_empty():
				var adj_af := _find_adjacent_walkable_cell(cell, player_actor.current_anchor_pos)
				var sp_af := amap.cell_center_world(adj_af.x, adj_af.y) if adj_af.x >= 0 else cpos
				actions.append({"kind": "shovel_cell", "cell": cell, "require_tool": "shovel", "label": String(af_hit.get("label", "铲除草丛")), "icon": "leaf", "stand_pos": sp_af, "face_pos": cpos})
				return actions
		var wpos := active_nav.clamp_subtile_safe(wp, cell) if active_nav != null else cpos
		actions.append({"kind": "walk", "label": "走到这里", "icon": "pin", "stand_pos": wpos, "face_pos": wp})
		if not on_harbor and g in [IsleTileMapScript.Ground.GRASS, IsleTileMapScript.Ground.BEACH] and _is_tool_equipped("shovel"):
			var adj_d := _find_adjacent_walkable_cell(cell, player_actor.current_anchor_pos)
			if adj_d.x >= 0:
				actions.append({"kind": "shovel_cell", "cell": cell, "require_tool": "shovel", "label": "铲地挖坑", "icon": "hammer", "stand_pos": amap.cell_center_world(adj_d.x, adj_d.y), "face_pos": cpos})
	elif not for_hover and actions.is_empty() and active_nav != null and player_actor != null and player_controller != null and not (terraforming != null and terraforming.helmet_on):
		var snap_out := active_nav.resolve_reachable_world_goal(player_actor.current_anchor_pos, wp, player_controller.allow_vault_nav, player_controller.allow_ladder_nav, 3.4)
		if bool(snap_out.get("ok", false)):
			actions.append({"kind": "walk", "label": "走到这里", "icon": "pin", "stand_pos": snap_out["pos"] as Vector3, "face_pos": wp})
	return actions


func _on_world_hovered(screen_pos: Vector2, hit: Dictionary) -> void:
	if game != null and game.has_method("set_meadow_mouse_world_pos"):
		if bool(hit.get("ok", false)) and not bool(hit.get("indoor", false)) and hit.has("pos"):
			var hp := hit["pos"] as Vector3
			game.call("set_meadow_mouse_world_pos", Vector2(hp.x, hp.z))
		else:
			game.call("set_meadow_mouse_world_pos", Vector2(9999.0, 9999.0))
	var over_tf_bar: bool = ui_root != null and ui_root.is_terraforming_bar_hit(screen_pos)
	if is_building_place_mode():
		_pick_building_site(screen_pos, hit)
		if ui_root != null:
			ui_root.set_world_hover(screen_pos, "", "")
		return
	if terraforming != null and terraforming.helmet_on and not over_tf_bar and bool(hit.get("ok", false)) and not bool(hit.get("indoor", false)) and hit.has("cell"):
		_terraform_hover_cell = hit["cell"] as Vector2i
	else:
		_terraform_hover_cell = Vector2i(-1, -1)
	if ui_root == null:
		return
	if terraforming != null and terraforming.helmet_on:
		ui_root.set_world_hover(screen_pos, "", "")
		if _terraform_hover_cell.x >= 0:
			_update_brush(hit, false)
		return
	if over_tf_bar or ui_root.is_harbor_overlay_hit(screen_pos):
		ui_root.set_world_hover(screen_pos, "", "")
		return
	if _fish_charge_active or _is_player_resting():
		if ui_root != null:
			ui_root.set_world_hover(screen_pos, "", "")
		return
	var acts := resolve_world_actions(hit, true)
	if acts.is_empty() or String(acts[0].get("kind", "")) == "walk":
		if _can_hold_charge_fishing_rod() and bool(hit.get("ok", false)) and not bool(hit.get("indoor", false)) and hit.has("cell"):
			var hc_f := hit["cell"] as Vector2i
			var amap_f := _active_outdoor_map()
			if amap_f != null and amap_f.in_bounds(hc_f.x, hc_f.y) and amap_f.get_ground(hc_f.x, hc_f.y) in [IsleTileMapScript.Ground.RIVER, IsleTileMapScript.Ground.SEA, IsleTileMapScript.Ground.POND]:
				ui_root.set_world_hover(screen_pos, "长按蓄力抛竿", "fish")
				return
		ui_root.set_world_hover(screen_pos, "", "")
	else:
		ui_root.set_world_hover(screen_pos, String(acts[0].get("label", "")), String(acts[0].get("icon", "")))


var _last_single_click_ms: int = -99999
var _last_single_click_pos: Vector2 = Vector2(-9999.0, -9999.0)
var _last_single_click_cell: Vector2i = Vector2i(-999, -999)


func _finish_brush() -> void:
	terraform_strokes.finish()


func _update_brush(hit: Dictionary, pressed: bool) -> void:
	if not hit.get("ok", false) or hit.get("indoor", false) or not hit.has("cell"):
		return
	var c: Vector2i = hit.cell
	if not tile_map.in_bounds(c.x, c.y):
		return
	_terraform_hover_cell = c
	var center := tile_map.cell_center_world(c.x, c.y)
	var delta: Vector3 = hit.get("pos", center) - center
	terraform_strokes.corner = (1 if delta.x < 0 else 2) if delta.z < 0 else (8 if delta.x < 0 else 4)
	if pressed:
		terraform_strokes.begin(c, tile_map.get_height(c.x, c.y))
	if terraform_strokes.drawing:
		for point in terraform_strokes.line_to(c):
			terraform_apply_op(point, terraforming.cliff_raise, terraform_strokes.corner)
		if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			_finish_brush()


func _on_world_left_clicked(screen_pos: Vector2, hit: Dictionary) -> void:
	if terraforming != null and terraforming.helmet_on:
		if ui_root == null or not (ui_root.handle_terraforming_bar_click(screen_pos) or ui_root.is_harbor_overlay_hit(screen_pos) or ui_root.is_pentatonic_bar_hit(screen_pos)):
			_update_brush(hit, true)
		return
	_cancel_fell_tree_sequence()
	if is_building_place_mode():
		_pick_building_site(screen_pos, hit)
		if _building_place_mode.has("footprint"):
			_commit_building_place_at_cursor()
		return
	if _is_player_resting():
		if ui_root != null:
			ui_root.close_context_menu()
			ui_root.show_toast("需先起身")
		return
	if villagers == null or not villagers.manager_only or villagers.life.mode == "awake":
		hero_life.interrupt(self, true)
	if ui_root != null and ui_root.is_terraforming_bar_hit(screen_pos):
		ui_root.terraforming_bar.handle_click(screen_pos)
		return
	if ui_root != null and ui_root.is_pentatonic_bar_hit(screen_pos):
		return
	if ui_root != null and ui_root.is_harbor_overlay_hit(screen_pos):
		return
	if ui_root != null:
		ui_root.close_context_menu()
	var now_lmb_ms := Time.get_ticks_msec()
	var hit_cell_sc: Vector2i = hit.get("cell", Vector2i(-999, -999)) as Vector2i
	if bool(hit.get("is_double_click", false)) and _last_single_click_ms >= 0 and (now_lmb_ms - _last_single_click_ms) <= IsleContextMenuScript.DOUBLE_CLICK_MS:
		var same_spot := screen_pos.distance_to(_last_single_click_pos) <= 28.0 or (hit_cell_sc.x >= 0 and hit_cell_sc == _last_single_click_cell)
		if same_spot:
			_last_single_click_ms = -99999
			return
	if bool(hit.get("ok", false)) and not bool(hit.get("indoor", false)) and terrain_chunks != null and hit.has("cell"):
		var hc := hit["cell"] as Vector2i
		var amap_h := _active_outdoor_map()
		if amap_h != null and amap_h.in_bounds(hc.x, hc.y) and amap_h.get_ground(hc.x, hc.y) in [IsleTileMapScript.Ground.RIVER, IsleTileMapScript.Ground.SEA, IsleTileMapScript.Ground.POND]:
			var hwp := hit["pos"] as Vector3
			terrain_chunks.push_water_ripple(Vector2(hwp.x, hwp.z), 0.95)
	var acts := resolve_world_actions(hit)
	if acts.is_empty():
		_last_single_click_ms = -99999
		return
	var k0 := String(acts[0].get("kind", ""))
	# Single-option non-consumable interactions execute directly on left-click without popping a 1-item menu!
	# Multi-option interactables (acts.size() >= 2) & explicit-confirmation trades spring open bouncy icon-led action pills.
	var require_menu := bool(acts[0].get("confirm_menu", false)) or k0 == "trade_otter" or k0 == "return_from_harbor"
	if (acts.size() == 1 and not require_menu) or k0 == "reel_fish":
		if acts.size() == 1 and not require_menu and k0 != "walk" and k0 != "reel_fish":
			_last_single_click_ms = now_lmb_ms
			_last_single_click_pos = screen_pos
			_last_single_click_cell = hit_cell_sc
		else:
			_last_single_click_ms = -99999
		_dispatch_rimworld_action(acts[0])
		return
	_last_single_click_ms = -99999
	if ui_root != null:
		_show_world_menu(screen_pos, acts)
	else:
		_dispatch_rimworld_action(acts[0])


func _on_world_right_clicked(screen_pos: Vector2, hit: Dictionary) -> void:
	if is_building_place_mode():
		ValleyPocketUiTheme.play_sfx("close", self)
		cancel_building_place_mode(false)
		return
	if ui_root == null:
		return
	if ui_root.is_harbor_overlay_hit(screen_pos):
		return
	if _is_player_resting():
		ui_root.close_context_menu()
		return
	if terraforming != null and terraforming.helmet_on:
		return
	var acts := resolve_world_actions(hit)
	if acts.is_empty():
		return
	_show_world_menu(screen_pos, acts)


func _on_ticket_outside_clicked(screen_pos: Vector2) -> void:
	# Compare another display in one click. Empty floor only dismisses the ticket.
	if not interior_stage.is_active or interior_stage.site_id != Cabin.SITE:
		return
	var hit := player_controller.raycast_indoor_floor_from_screen(screen_pos)
	if not hit.get("ok", false):
		return
	var acts := resolve_world_actions(hit)
	if not acts.is_empty() and acts[0].kind == "cabin_buy":
		_show_world_menu(screen_pos, acts)


func _show_world_menu(screen_pos: Vector2, acts: Array[Dictionary]) -> void:
	# Bake the fitting only on click. Hover queries run every frame.
	var ticket := CabinUi.ticket(self, acts[0]) if acts[0].kind == "cabin_buy" else {}
	if acts[0].kind == "cabin_buy" and acts[0].has("dye"):
		for ai in range(1, acts.size()):
			acts[ai]["dye"] = acts[0]["dye"]
	ui_root.open_context_menu(screen_pos, acts, ticket)


func _dispatch_rimworld_action(act: Dictionary) -> void:
	if act.is_empty() or player_controller == null:
		return
	if bool(act.get("disabled", false)):
		ui_root.show_toast(String(act.get("disabled_toast", act.get("label", "需要对应工具才能操作"))))
		ValleyPocketUiTheme.play_sfx("deny", self)
		return
	var k := String(act.get("kind", ""))
	if k == "wake_from_rest":
		if villagers != null and villagers.manager_only and hero_life != null:
			hero_life.request_rest(self, "awake")
			if ui_root != null:
				ui_root.refresh_all_views()
		return
	if _is_player_resting():
		if ui_root != null:
			ui_root.show_toast("需先起身")
		return
	hero_life.interrupt(self, true)
	if k == "walk" or k == "swim_to":
		_stand_up_if_seated(false)
		var dst: Vector3 = act.get("stand_pos", Vector3.ZERO) as Vector3
		var run_f := Vector2(dst.x - player_actor.current_anchor_pos.x, dst.z - player_actor.current_anchor_pos.z).length() >= 9.0
		player_controller.walk_to_world_point(dst, run_f, true, true)
		if k == "walk" and is_on_harbor():
			_sync_harbor_local_move(dst, true)
		if k == "swim_to" and swim_motor != null:
			swim_motor.trigger_stroke_pulse()
		return
	_stand_up_if_seated(bool(act.get("immediate", false)))
	if bool(act.get("immediate", false)):
		_on_pending_action_arrived(act)
		return
	var is_talk_act := k in ["partner_chat", "npc", "manager_services", "partner_shop_menu", "gift_villager", "seasonal_villager", "partner_cabin_site", "cafe_cameo_chat", "recruit_villager"]
	var in_in_d := (is_interior_active())
	var stand_p: Vector3 = act.get("stand_pos", player_actor.current_anchor_pos) as Vector3
	var face_p: Vector3 = act.get("face_pos", stand_p) as Vector3
	var live_npc_act: ValleyResidentActor = null
	if is_talk_act and act.has("npc_id"):
		var target_nid := String(act.get("npc_id", ""))
		if in_in_d and interior_stage._indoor_npc_actors.has(target_nid):
			live_npc_act = interior_stage._indoor_npc_actors[target_nid] as ValleyResidentActor
			if live_npc_act != null and is_instance_valid(live_npc_act):
				# Pause any indoor visiting stroll so the partner doesn't drift into Clover during approach.
				live_npc_act.set_meta("_visit_walk_wps", [])
				live_npc_act.set_meta("_visit_walk_idx", 0)
		elif world_props != null and not is_away_from_main_island():
			live_npc_act = world_props.get_npc_actor(target_nid)
			if live_npc_act != null and is_instance_valid(live_npc_act) and autonomy != null and player_actor != null:
				autonomy.pause_for_conversation(target_nid, live_npc_act, player_actor)
		if live_npc_act != null and is_instance_valid(live_npc_act):
			face_p = live_npc_act.current_anchor_pos
			act["face_pos"] = face_p
	var already_in_range := _is_action_in_interact_range(act)
	if already_in_range:
		stand_p = player_actor.current_anchor_pos
	elif is_talk_act and live_npc_act != null and is_instance_valid(live_npc_act):
		# Re-solve a clean, separated stand position from the resident's LIVE position (prevents overlap after walking/drifting).
		stand_p = _find_indoor_talk_stand_pos(face_p, live_npc_act, player_actor.current_anchor_pos) if in_in_d else _find_outdoor_talk_stand_pos(_active_outdoor_map(), face_p, live_npc_act, player_actor.current_anchor_pos)
		act["stand_pos"] = stand_p
	var reach_m := 1.85 if k == "harbor_stage_stand" else (1.65 if k in ["cabin_sell", "cabin_catalog", "cabin_ledger", "partner_shop_menu", "plaza_bench_sit"] else ((0.65 if already_in_range else 0.30) if is_talk_act else (1.15 if k in ["diy_workbench", "nook_stop", "shop", "cabin_enter", "home_hub", "mailbox", "open_almanac", "place_partner_cabin_plaza", "visit_villager_house", "airport_counter"] else 0.78)))
	var ok := player_controller.walk_and_interact(stand_p, face_p, act, face_p, reach_m, true)
	if ok and is_multiplayer_active():
		_sync_harbor_local_move(stand_p, true)
	if not ok:
		var dist_now := Vector2(player_actor.current_anchor_pos.x - stand_p.x, player_actor.current_anchor_pos.z - stand_p.z).length()
		var face_now := Vector2(player_actor.current_anchor_pos.x - face_p.x, player_actor.current_anchor_pos.z - face_p.z).length()
		var behind_cnt_fb: bool = in_in_d and interior_stage.site_id == Cabin.SITE and interior_stage.room_id == "main" and face_p.z < -0.35 and k in ["partner_chat", "manager_services", "gift_villager"]
		var talk_fb_ok: bool = (not is_talk_act) or dist_now <= 0.65 or _is_talk_framing_clear(player_actor.current_anchor_pos, face_p, in_in_d, behind_cnt_fb)
		if minf(dist_now, face_now) <= 2.35 and talk_fb_ok:
			player_actor.face_towards_world_pos(face_p)
			_on_pending_action_arrived(act)
		else:
			ui_root.show_toast("走不过去")


func _find_dock_stand_pos(amap: IsleTileMapScript, on_tour: bool = false) -> Vector3:
	if amap == null:
		return player_actor.current_anchor_pos if player_actor != null else Vector3.ZERO
	var at := amap.get_airport_tile()
	var cands: Array[Vector2i] = []
	var craft_is_lake := (tile_map != null and tile_map.is_lake()) if on_tour else amap.is_lake()
	if amap.is_harbor_bay():
		cands = [at + Vector2i(0, 2), at + Vector2i(0, 1), at + Vector2i(-1, 2), at + Vector2i(1, 2), at]
	elif craft_is_lake:
		cands = [at + Vector2i(1, 2), at + Vector2i(0, 2), at + Vector2i(1, 1), at + Vector2i(0, 1), at]
	else:
		cands = [at + Vector2i(0, 2), at + Vector2i(0, 1), at, at + Vector2i(1, 2), at + Vector2i(-1, 2)]
	for c in cands:
		if amap.in_bounds(c.x, c.y) and amap.get_walkable_land(c.x, c.y):
			return amap.cell_center_world(c.x, c.y)
	var safe_c := _find_nearest_walkable_dry_cell(amap, at)
	return amap.cell_center_world(safe_c.x, safe_c.y)


func _find_nearby_shore_cell(amap: IsleTileMapScript, water_cell: Vector2i, ref_pos: Vector3, max_radius: int = 3) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_d := 1e9
	for dz in range(-max_radius, max_radius + 1):
		for dx in range(-max_radius, max_radius + 1):
			if dx == 0 and dz == 0:
				continue
			var c := Vector2i(water_cell.x + dx, water_cell.y + dz)
			if not amap.in_bounds(c.x, c.y) or not amap.get_walkable_land(c.x, c.y):
				continue
			var wp := amap.cell_center_world(c.x, c.y)
			var d := Vector2(wp.x - ref_pos.x, wp.z - ref_pos.z).length()
			if d < best_d:
				best_d = d
				best = c
	return best


func _can_hold_charge_fishing_rod() -> bool:
	if _startup_select_mode or player_actor == null or pockets == null or db == null or fishing == null:
		return false
	if is_interior_active():
		return false
	if swim_state != null and swim_state.is_in_water():
		return false
	if is_building_place_mode():
		return false
	if terraforming != null and terraforming.helmet_on:
		return false
	if _outdoor_seated or player_actor.is_seated_or_seating() or player_actor.is_getting_up():
		return false
	if _is_player_resting() or (hero_life != null and hero_life.angling):
		return false
	if ui_root != null and ui_root.is_input_blocked():
		return false
	if onboarding == null or onboarding.phase != IsleOnboardingScript.PHASE_ACTIVE:
		return false
	if fishing.cast_state != "idle":
		return false
	return String(IsleToolRingScript.get_equipped_tool_info(pockets, db).get("tool_kind", "")) == "rod"


func _get_rod_tip_world_pos() -> Vector3:
	if player_actor != null and is_instance_valid(player_actor):
		var tip_n := player_actor.find_child("RodTipAnchor", true, false) as Node3D
		if tip_n != null and tip_n.is_inside_tree():
			return tip_n.global_position
		return player_actor.current_anchor_pos + Vector3(0.0, 1.82, 0.0)
	return Vector3.ZERO


func _eval_fishing_charge_target(hit: Dictionary) -> void:
	var amap := _active_outdoor_map()
	if amap == null or player_actor == null:
		_fish_charge_valid = false
		return
	var ppos := player_actor.current_anchor_pos
	if not bool(hit.get("keyboard", false)) and hit.has("pos"):
		var hp := hit["pos"] as Vector3
		var to_h := Vector2(hp.x - ppos.x, hp.z - ppos.z)
		if to_h.length_squared() > 0.06:
			_fish_charge_dir = to_h.normalized()
	elif player_controller != null and player_controller.motor.facing_xz.length_squared() > 0.01:
		_fish_charge_dir = player_controller.motor.facing_xz.normalized()
	var dist_m := lerpf(FISH_CAST_MIN_M, FISH_CAST_MAX_M, clampf(_fish_charge_t, 0.0, 1.0))
	_fish_charge_dist_m = dist_m
	var cand := Vector3(ppos.x + _fish_charge_dir.x * dist_m, ppos.y, ppos.z + _fish_charge_dir.y * dist_m)
	var cc := IsleTileMapScript.world_to_cell(cand.x, cand.z)
	var valid := amap.in_bounds(cc.x, cc.y) and not IsleFishingScript.detect_water_habitat(amap, cc).is_empty()
	# On very quick bank presses (<0.14 charge), forgive slight shoreline offset up to +1.2m into water
	if not valid and _fish_charge_t < 0.14:
		for extra_d in [0.55, 1.10]:
			var snap_c := Vector3(ppos.x + _fish_charge_dir.x * (dist_m + extra_d), ppos.y, ppos.z + _fish_charge_dir.y * (dist_m + extra_d))
			var sc := IsleTileMapScript.world_to_cell(snap_c.x, snap_c.z)
			if amap.in_bounds(sc.x, sc.y) and not IsleFishingScript.detect_water_habitat(amap, sc).is_empty():
				cand = snap_c
				cc = sc
				_fish_charge_dist_m = dist_m + extra_d
				valid = true
				break
	# Reject casting straight through a higher cliff wall in front of the player
	if valid:
		var pc_h := amap.get_height(get_player_cell().x, get_player_cell().y)
		for step_i in range(1, 6):
			var u := float(step_i) / 6.0
			var mp := ppos.lerp(cand, u)
			var mc := IsleTileMapScript.world_to_cell(mp.x, mp.z)
			if amap.in_bounds(mc.x, mc.y) and amap.get_height(mc.x, mc.y) > pc_h + 1:
				valid = false
				break
	cand.y = amap.world_surface_y(cand.x, cand.z) + (0.08 if valid else 0.04)
	_fish_charge_target = cand
	_fish_charge_valid = valid


func _on_rod_charge_started(_screen_pos: Vector2, hit: Dictionary) -> void:
	if not _can_hold_charge_fishing_rod():
		if player_controller != null:
			player_controller.cancel_rod_charge(false)
		return
	if villagers == null or not villagers.manager_only or villagers.life.mode == "awake":
		hero_life.interrupt(self, true)
	if player_controller != null:
		player_controller.cancel_click_walk(true)
	if ui_root != null:
		ui_root.close_context_menu()
		ui_root.set_world_hover(Vector2.ZERO, "", "")
	_fish_charge_active = true
	_fish_charge_t = 0.0
	_fish_charge_rising = true
	if player_controller != null and player_controller.motor.facing_xz.length_squared() > 0.01:
		_fish_charge_dir = player_controller.motor.facing_xz.normalized()
	_eval_fishing_charge_target(hit)
	if player_controller != null:
		player_controller.face_world_point(_fish_charge_target)
	player_actor.set_fishing_motion_phase("charging", _fish_charge_target, {"charge": 0.0})
	if world_props != null:
		world_props.sync_fishing_charge_preview(true, _get_rod_tip_world_pos(), _fish_charge_target, _fish_charge_valid, 0.0)
	if ui_root != null and ui_root.hud != null:
		ui_root.hud.set_fishing_charge_state(true, 0.0, _fish_charge_valid, _fish_charge_dist_m)


func _on_rod_charge_updated(_screen_pos: Vector2, hit: Dictionary, delta: float) -> void:
	if not _fish_charge_active:
		return
	if not _can_hold_charge_fishing_rod():
		_on_rod_charge_cancelled()
		return
	if _fish_charge_rising:
		_fish_charge_t += delta * FISH_CHARGE_RATE_UP
		if _fish_charge_t >= 1.0:
			_fish_charge_t = 1.0
			_fish_charge_rising = false
	else:
		_fish_charge_t -= delta * FISH_CHARGE_RATE_BOUNCE
		if _fish_charge_t <= 0.22:
			_fish_charge_t = 0.22
			_fish_charge_rising = true
	_eval_fishing_charge_target(hit)
	if player_controller != null:
		player_controller.face_world_point(_fish_charge_target)
	player_actor.set_fishing_motion_phase("charging", _fish_charge_target, {"charge": _fish_charge_t})
	if world_props != null:
		world_props.sync_fishing_charge_preview(true, _get_rod_tip_world_pos(), _fish_charge_target, _fish_charge_valid, _fish_charge_t)
	if ui_root != null and ui_root.hud != null:
		ui_root.hud.set_fishing_charge_state(true, _fish_charge_t, _fish_charge_valid, _fish_charge_dist_m)


func _on_rod_charge_cancelled() -> void:
	_fish_charge_active = false
	_fish_charge_t = 0.0
	_fish_charge_valid = false
	if world_props != null:
		world_props.sync_fishing_charge_preview(false, Vector3.ZERO, Vector3.ZERO, false, 0.0)
	if ui_root != null and ui_root.hud != null:
		ui_root.hud.set_fishing_charge_state(false)
	if player_actor != null and String(player_actor.get("_fishing_phase")) == "charging":
		player_actor.set_fishing_motion_phase("ended")


func _on_rod_charge_released(_screen_pos: Vector2, hit: Dictionary) -> void:
	if not _fish_charge_active:
		return
	_eval_fishing_charge_target(hit)
	var target_w := _fish_charge_target
	var is_ok := _fish_charge_valid
	_fish_charge_active = false
	if world_props != null:
		world_props.sync_fishing_charge_preview(false, Vector3.ZERO, Vector3.ZERO, false, 0.0)
	if ui_root != null and ui_root.hud != null:
		ui_root.hud.set_fishing_charge_state(false)
	if not is_ok:
		if player_actor != null and String(player_actor.get("_fishing_phase")) == "charging":
			player_actor.set_fishing_motion_phase("ended")
		return
	var amap := _active_outdoor_map()
	var wc := IsleTileMapScript.world_to_cell(target_w.x, target_w.z)
	var pc := get_player_cell()
	var fdir := _get_facing_cell_dir()
	var on_harbor_cast := is_on_harbor()
	var dt = harbor_excursion.get_harbor_datetime() if on_harbor_cast else clock.get_datetime()
	var hemi_cast := HARBOR_HEMISPHERE_CONST if on_harbor_cast else clock.hemisphere
	var tip_w := _get_rod_tip_world_pos()
	_play_world_foley("rod_cast")
	var cr := fishing.cast_rod(pc, fdir, amap, pockets, db, hemi_cast, int(dt.get("month", 6)), int(dt.get("hour", 10)), is_currently_raining(), session.world_seed, wc, target_w, tip_w, true)
	if bool(cr.get("ok", false)):
		player_actor.set_fishing_motion_phase("casting", target_w)
		if is_multiplayer_active() and _harbor_net != null:
			var wg_c = _harbor_peers_script().world_to_grid(target_w)
			harbor_net.send_fish("cast", wg_c.x, wg_c.y)
	else:
		player_actor.set_fishing_motion_phase("ended")


func _on_pending_action_aborted(act: Dictionary, reason: String) -> void:
	if String(act.get("kind", "")) == "local_work":
		if reason == "blocked" and act.has("rest") and hero_life != null:
			hero_life.on_rest_path_blocked(self, act)
		return
	if ui_root != null:
		ui_root.show_toast("走不过去")


func _on_pending_action_arrived(act: Dictionary) -> void:
	_execute_world_action(act)


func _execute_world_action(act: Dictionary) -> void:
	if act.is_empty():
		return
	var k := String(act.get("kind", ""))
	if k == "wake_from_rest":
		if villagers != null and villagers.manager_only and hero_life != null:
			hero_life.request_rest(self, "awake")
			if ui_root != null:
				ui_root.refresh_all_views()
		return
	var req_tool := String(act.get("require_tool", ""))
	if not req_tool.is_empty():
		if not _is_tool_equipped(req_tool):
			if ui_root != null:
				ui_root.show_toast("请先手持%s" % _tool_kind_name_zh(req_tool))
			return
		if _temporary_tool_visible:
			_sync_player_handheld_prop()
	if k == "home_gate":
		home_visit.ops.request("toggle",{"pid":act.pid})
		return
	if k == "home_bulletin":
		ui_root.open_bulletin()
		return
	if is_visiting_home() and home_visit.ops.intercept(k,act):
		return
	if k == "enter_tailor_shop":
		enter_tailor_shop()
		return
	if k == "enter_shop_t2":
		enter_shop_t2()
		return
	if k == "enter_cafe_shop":
		enter_cafe_shop()
		return
	if k == "cafe_barista_order":
		_open_cafe_barista_dialogue()
		return
	if k == "cafe_cameo_chat":
		_greet_cafe_visitor(String(act.get("npc_id", "")))
		return
	if k == "open_cooking_station":
		_open_cooking_station()
		return
	if k == "open_fridge":
		play_actor_interaction(player_actor, "interact_touch", act.get("face_pos", Vector3.ZERO) as Vector3)
		if ui_root != null:
			ui_root.open_home("fridge")
		return
	if k == "planter_plant":
		planter_plant_op(String(act.get("pid", "")))
		return
	if k == "planter_water":
		planter_water_op(String(act.get("pid", "")))
		return
	if k == "planter_retrieve":
		planter_retrieve_op(String(act.get("pid", "")))
		return
	if k == "toggle_gyroid_mute":
		toggle_indoor_gyroid_mute_op(String(act.get("uid", "")))
		return
	if k == "g1_serve_table_dish":
		serve_dish_on_home_table_op(String(act.get("room_id", "main")), String(act.get("dish_uid", "")))
		return
	if k == "g1_serve_picnic_dish":
		serve_dish_to_picnic_basket_op(String(act.get("pid", "")))
		return
	if k in ["g1_taste_dish", "g1_invite_partner_dine", "g1_moment_inspect", "g1_moment_help_place", "g1_moment_mark_keepsake", "g1_moment_invite_partner"]:
		_on_context_dining_action(String(act.get("action_id", k)), act)
		return
	if k in ["g3_gyroid_cycle_pattern", "g3_gyroid_cycle_pitch", "g3_gyroid_toggle_mute", "g3_jukebox_cycle_mode", "g3_jukebox_toggle_play", "g3_jukebox_clear_custom_midi", "g3_instrument_play", "g3_instrument_jam_sync"]:
		_on_context_music_action(String(act.get("action_id", k)), act)
		return
	if k == "g3_jukebox_pick_custom_midi":
		_on_context_custom_midi_pick_requested(act)
		return
	if k in ["g5_habitat_stock_toggle", "g5_habitat_feed", "g5_habitat_clean", "g5_habitat_scape", "g5_habitat_toggle_light"]:
		_on_context_habitat_action(String(act.get("action_id", k)), act)
		return
	if k in ["g10_exhibit_curate", "g10_exhibit_reclaim", "g10_exhibit_admire"]:
		_on_context_exhibition_action(String(act.get("action_id", k)), act)
		return
	if k == "toggle_tour_loaner_wetsuit":
		toggle_tour_loaner_wetsuit_op()
		return
	if k == "tour_crate_deposit":
		tour_crate_deposit_op()
		return
	if k == "tour_crate_withdraw":
		tour_crate_withdraw_op()
		return
	if k == "collect_lake_creel":
		collect_lake_creel_op(String(act.get("pid", "")))
		return
	if k == "harvest_crop":
		harvest_crop_op(act.get("cell", get_player_cell()) as Vector2i)
		return
	if k == "water_cell":
		water_cell_op(act.get("cell", get_player_cell() + _get_facing_cell_dir()) as Vector2i)
		return
	if k == "terraform_cell":
		terraform_apply_op(act.get("cell", get_player_cell() + _get_facing_cell_dir()) as Vector2i, bool(act.get("cliff_raise", true)))
		return
	if k == "open_wardrobe":
		play_actor_interaction(player_actor, "interact_touch", act.get("face_pos", Vector3.ZERO) as Vector3)
		open_home_wardrobe()
		return
	if k == "talk_weaver":
		_do_talk_weaver()
		return
	if k == "vault_river":
		var dst_v: Vector2i = act.get("target_cell", Vector2i(-1, -1)) as Vector2i
		var amap_v := _active_outdoor_map()
		if amap_v != null and amap_v.in_bounds(dst_v.x, dst_v.y) and amap_v.get_walkable_land(dst_v.x, dst_v.y):
			var dst_wp := amap_v.cell_center_world(dst_v.x, dst_v.y)
			if player_controller != null:
				player_controller.start_river_vault(player_actor.current_anchor_pos, dst_wp, false, true)
			else:
				var start_v := player_actor.current_anchor_pos
				teleport_player_to_cell(dst_v)
				player_actor.play_tool_action("vault_river", player_actor.current_anchor_pos, {"start_pos": start_v, "end_pos": player_actor.current_anchor_pos})
		return
	if k == "enter_water":
		enter_water(act.get("sea_cell", Vector2i(-1, -1)) as Vector2i)
		return
	if k == "dive":
		start_dive()
		return
	if k == "exit_water":
		exit_water(act.get("cell", Vector2i(-1, -1)) as Vector2i)
		return
	if k == "trade_otter":
		trade_with_otter()
		return
	if k == "dig_comm_part":
		_do_dig_comm_part(String(act.get("pid", "")), act.get("cell", get_player_cell()) as Vector2i)
		return
	if k == "wish_meteor":
		wish_on_meteor()
		return
	if k == "local_work":
		hero_life.arrive(self, act)
		return
	if k == "cabin_enter":
		CabinUi.enter(self)
		return
	if k == "place_partner_cabin_plaza":
		_open_partner_cabin_placement(true, false)
		return
	if k == "partner_cabin_site":
		_open_partner_cabin_placement(false, false)
		return
	if k == "cabin_cabinet":
		play_actor_interaction(player_actor, "interact_touch", act.get("face_pos", Vector3.ZERO) as Vector3)
		CabinUi.open_cabinet(self, act.department)
		return
	if k == "cabin_ledger":
		play_actor_interaction(player_actor, "interact_touch", act.get("face_pos", Vector3.ZERO) as Vector3)
		CabinUi.open_ledger(self)
		return
	if k in ["cabin_sell", "cabin_catalog"]:
		CabinUi.list_items(self, k == "cabin_sell")
		return
	if k == "cabin_fitting_room":
		if interior_stage.is_active and interior_stage.site_id == Cabin.SITE:
			play_actor_interaction(player_actor, "interact_touch", act.get("face_pos", Vector3.ZERO) as Vector3)
			CabinUi.open_fitting_room(self)
		return
	if k == "cabin_buy":
		if interior_stage.is_active and interior_stage.site_id == Cabin.SITE:
			CabinUi.trade(self, {"id": act.id, "uid": act.uid, "dye": int(act.get("dye", 0)), "wear_now": bool(act.get("wear_now", true)), "price": db.get_item(act.id).buy_price})
		return
	if k == "shop" and villagers.manager_only:
		CabinUi.open(self)
		return
	if k == "profiles":
		_open_profiles()
		return
	if k == "partner_chat":
		_open_partner_dialogue()
		return
	if k == "partner_shop_menu":
		_open_partner_shop_menu()
		return
	if k == "use_pocket_kit":
		_activate_pending_kit_from_prompt(String(act.get("item_id", "")))
		return
	if k in ["manager_services", "partner_home_management"]:
		_open_manager_services()
		return
	if k == "town_hall_counter":
		ui_root.open_town_hall("tune")
		return
	if k == "open_flag_editor":
		ui_root.open_town_hall("flag")
		return
	if k == "open_live_concert":
		_open_musician_xian_interaction()
		return
	if k == "airport_counter":
		if bugs != null:
			bugs.clear_hostile_pursuits()
		_try_open_airport()
		return
	if k == "return_from_harbor":
		if bugs != null:
			bugs.clear_hostile_pursuits()
		return_from_harbor()
		return
	if k == "harbor_peer_card":
		var p_fp := String(act.get("fp_id", ""))
		if harbor_peers != null and ui_root != null and not p_fp.is_empty():
			var p_info: Dictionary = harbor_peers.build_peer_passport_info(p_fp, resident_gateway)
			if not p_info.is_empty():
				ui_root.open_remote_peer_passport(p_info)
		return
	if k == "harbor_claim_drop":
		if _harbor_shared_items != null:
			var cl_r: Dictionary = harbor_shared_items.claim_ground_drop(String(act.get("drop_uid", "")), get_player_cell())
			if not bool(cl_r.get("ok", false)) and ui_root != null:
				ui_root.show_toast(String(cl_r.get("toast", "暂时无法拾取礼物")))
				ValleyPocketUiTheme.play_sfx("deny", self)
		return
	if k == "harbor_stow_furn":
		if _harbor_shared_items != null:
			var st_r: Dictionary = harbor_shared_items.stow_furniture(String(act.get("furn_uid", "")))
			if not bool(st_r.get("ok", false)) and ui_root != null:
				ui_root.show_toast(String(st_r.get("toast", "无法收回家具")))
				ValleyPocketUiTheme.play_sfx("deny", self)
		return
	if k == "harbor_inspect_furn":
		if ui_root != null:
			ui_root.show_toast("%s 摆放的共享家具，可以一起坐下歇脚哦" % String(act.get("owner_name", "旅人")))
		return
	if k == "home_table_open":
		var remote: Dictionary = home_visit.public_boxes.get(act.box_id,{})
		if is_home_multiplayer() and remote.get("manifest_hash") == act.manifest_hash and multiplayer_zone() == act.zone:
			_harbor_table_ui_requested = true
			harbor_net.send_table_open(remote.manifest_hash,remote.manifest_hash,act.game_id,"rules","furniture",act.furn_uid,remote.get("sketch_bundle_hashes",[]),remote.get("layout_bundle_hashes",[]))
		return
	if k == "tabletop_box_open":
		open_tabletop_hub(String(act.get("box_id", "")))
		if is_home_multiplayer():
			_home_box_source = {"box":act.box_id,"uid":act.get("furn_uid",""),"zone":multiplayer_zone()}
		return
	if k == "tabletop_box_join":
		_on_tabletop_join_requested(String(act.get("table_id", "")), "player")
		return
	if k == "tabletop_box_spectate":
		_on_tabletop_join_requested(String(act.get("table_id", "")), "spectator")
		return
	if k == "tabletop_box_edit":
		if ui_root != null:
			var bid_e := String(act.get("box_id", ""))
			var mode_e := String(act.get("studio_mode", "remix"))
			ui_root.open_tabletop_studio(mode_e, bid_e)
		return
	if k == "villager_roster":
		ui_root.open_villagers(String(act.get("npc_id", "")))
		return
	if k == "seasonal_villager":
		_handle_seasonal_choice(act.npc_id, act.event)
		return
	if k == "gift_villager":
		var g_vid := String(act.get("npc_id", ""))
		ui_root.open_gift_picker(g_vid, db.get_npc_name(g_vid))
		return
	if k == "visit_villager_house":
		_on_visit_villager_house(String(act.get("npc_id", "")))
		return
	if k == "recruit_villager":
		_on_recruit_villager(String(act.get("npc_id", "")))
		return
	if k == "scatter_bait":
		var pc_b := get_player_cell()
		var wc_b: Vector2i = act.get("water_cell", pc_b + _get_facing_cell_dir()) as Vector2i
		var dir_b := Vector2i(clampi(wc_b.x - pc_b.x, -1, 1), clampi(wc_b.y - pc_b.y, -1, 1))
		if dir_b == Vector2i.ZERO:
			dir_b = _get_facing_cell_dir()
		var on_harbor_b := is_on_harbor()
		var dt_b = harbor_excursion.get_harbor_datetime() if on_harbor_b else clock.get_datetime()
		var hemi_b := HARBOR_HEMISPHERE_CONST if on_harbor_b else clock.hemisphere
		var amap_b := _active_outdoor_map()
		var bres := session.commit_op("player", "scatter_bait", func() -> Dictionary:
			return fishing.scatter_bait(pc_b, dir_b, amap_b, pockets, db, hemi_b, int(dt_b.get("month", 6)), int(dt_b.get("hour", 10)), is_currently_raining(), session.world_seed, wc_b)
		)
		if bool(bres.get("ok", false)):
			var bait_wp := amap_b.cell_center_world(wc_b.x, wc_b.y) if amap_b.in_bounds(wc_b.x, wc_b.y) else Vector3.ZERO
			play_actor_interaction(player_actor, "drop_item", bait_wp, "fish_bait", "", "drop")
			_play_world_foley("bait_scatter")
			player_actor.show_pixel_bubble("sparkle", "", 1.5)
			ui_root.refresh_all_views()
		else:
			ui_root.show_toast("请面向水面")
		return
	if k == "bury_glow_hole":
		var gh_id := String(act.get("pid", ""))
		var cc_gh: Vector2i = act.get("cell", pc_b_fallback()) as Vector2i
		var pc_gh := get_player_cell()
		var b_res := session.commit_op("player", "bury_bells", func() -> Dictionary:
			var bslot := _find_first_bells_bag_slot()
			if bslot < 0 and wallet != null and wallet.pocket_bells >= 1000:
				var sp_res := pockets.split_bells_bag(1000, wallet)
				if not bool(sp_res.get("ok", false)):
					return sp_res
				bslot = _find_first_bells_bag_slot()
			if bslot < 0:
				return {"ok": false, "reason": "need_bells_bag"}
			return rocks_dig.bury_bells_in_glow_hole(gh_id, bslot, tile_map, pockets, db, session.world_seed, pc_gh)
		)
		if bool(b_res.get("ok", false)):
			_play_world_foley("wood_tap")
			ValleyPocketUiTheme.play_sfx("success", self)
			player_actor.show_pixel_bubble("sparkle", "", 1.8)
			var g_cell: Vector2i = b_res.get("cell", cc_gh) as Vector2i
			play_actor_interaction(player_actor, "place_item", tile_map.cell_center_world(g_cell.x, g_cell.y), "bells_bag_1000", "", "place")
			var g_acre := IsleTileMapScript.cell_to_acre(g_cell.x, g_cell.y)
			tile_nav.patch_acre(g_acre.x, g_acre.y)
			if sea_field != null:
				sea_field.rebuild(tile_map, tile_nav)
			world_props.sync_active_props(g_acre, 1, true)
			ui_root.refresh_all_views()
		else:
			ui_root.show_toast("请站到坑旁" if String(b_res.get("reason", "")) == "cannot_bury_on_player" else "需要 1,000 G")
		return
	if k == "open_decor_mode":
		ui_root.open_decor_mode()
		return
	if k == "open_home_storage":
		play_actor_interaction(player_actor, "interact_touch", act.get("face_pos", Vector3.ZERO) as Vector3)
		ui_root.open_home("storage")
		return
	if k == "open_home_upgrade":
		ui_root.open_renovation("structure")
		return
	if k == "switch_room":
		switch_interior_room(String(act.get("target_room", "main")), String(act.get("entry", "front")))
		return
	if k == "indoor_stow_uid":
		_on_interior_op({"kind": "stow", "room_id": interior_stage.room_id, "uid": String(act.get("uid", ""))})
		return
	if k == "indoor_furniture":
		_handle_indoor_furniture_interact(act)
		return
	if k == "toggle_window_curtain":
		_on_toggle_window_curtain(int(act.get("win_idx", 0)))
		return
	if k == "open_character_studio":
		_on_studio_open_requested("vanity")
		return
	if k == "outdoor_workbench":
		ui_root.open_outdoor_workbench()
		return
	if k in ["growth_lock", "gate_mode", "sign_design"]:
		change_outdoor_setting(act.pid, "growth_locked" if k == "growth_lock" else k, act.get("mode", ""))
		return
	if k == "draw_well":
		var well: Node = world_props._prop_nodes.get(act.pid)
		if is_instance_valid(well):
			var bucket := well.find_child("WellBucket", true, false)
			if bucket != null:
				var tw := bucket.create_tween()
				tw.tween_property(bucket, "position:y", 1.65, 0.7)
				tw.tween_property(bucket, "position:y", 0.72, 0.9)
				_play_world_foley("furniture_pop")
		return
	if k == "outdoor_decor_edit":
		var edit_pid := String(act.get("pid", ""))
		if ui_root != null and (not is_away_from_main_island() or (is_visiting_home() and home_visit.tier == "full")):
			if is_visiting_home() and not home_visit.ops.can_guest_edit_outdoor_placement(edit_pid):
				ui_root.show_toast("这件家具受保护，无法挪动")
				ValleyPocketUiTheme.play_sfx("deny", self)
				return
			if is_home_multiplayer() and not is_visiting_home() and home_visit != null and home_visit.ops.is_outdoor_group_in_use_for_host(tile_map, edit_pid):
				ui_root.show_toast("访客正在使用该家具或桌面桌游，暂时无法挪动")
				ValleyPocketUiTheme.play_sfx("deny", self)
				return
			ui_root.open_outdoor_decor_edit(edit_pid)
		elif ui_root != null and is_visiting_home():
			ui_root.show_toast("需要主人开放共同布置")
		return
	if k == "outdoor_pickup_furniture":
		_on_outdoor_stow_committed(String(act.get("pid", "")))
		return
	if k == "harbor_stage_stand":
		var wing_pref := String(act.get("wing", ""))
		var hint_pos: Vector3 = act.get("seat_hint", player_actor.current_anchor_pos if player_actor != null else Vector3.ZERO) as Vector3
		var chosen = _harbor_gen_script().find_nearest_free_photo_stage_slot(hint_pos, Callable(self, "_is_harbor_stage_slot_occupied"), wing_pref)
		if chosen.is_empty():
			if ui_root != null:
				ui_root.show_toast("合影台 48 席已满，可直接站在台前广场同框合影！")
			ValleyPocketUiTheme.play_sfx("deny", self)
		else:
			enter_harbor_photo_stage(chosen, true)
		return
	if k in ["outdoor_sit", "plaza_bench_sit", "outdoor_toggle_light", "outdoor_music", "outdoor_pulse_gyroid"]:
		_handle_outdoor_furniture_interact(act)
		return
	# Route all remaining world interactions cleanly through _execute_context_target_action()!
	_last_context_target = act.duplicate(true)
	_execute_context_target_action(_last_context_target)


func _manage_cabin() -> void:
	if is_visiting_home() or (is_home_multiplayer() and home_visit.ops.cabin_occupied()):
		return
	if not villagers.manager_only or onboarding.phase != "active" or session.read_only or session.commit_unknown_locked:
		return
	var cabin := villagers.cabin
	var day := clock.high_water_day_key
	if day <= cabin.last_rotation and day <= cabin.last_procurement and cabin.pending_sales.is_empty():
		return
	# Never rearrange underneath a visitor, or run missed days while loading a save.
	var shop_occupied = (is_interior_active() and interior_stage.site_id == Cabin.SITE)
	if shop_occupied or not Cabin.locally_managed(self):
		return
	if _live_time_s < _cabin_retry_at:
		return
	var result := session.commit_op("starter_uchi", "manage_cabin", func() -> Dictionary:
		var old := cabin.stock.duplicate()
		var incoming := cabin.incoming_units()
		var managed := cabin.manage(day, session.world_seed, shop_occupied)
		var added := cabin.incoming_units() - incoming
		var shown := 0
		for id in cabin.stock:
			if old.get(id) != cabin.stock[id]:
				shown += 1
		if shown or added:
			villagers.life.record(self, "manage", "上架 %d 件，采购 %d 件" % [shown, added], {"shown": shown, "ordered": added}, ["starter_uchi"])
		return managed
	)
	if not result.ok:
		_cabin_retry_at = _live_time_s + 5.0


func _process(delta: float) -> void:
	if not _is_booted:
		return
	home_visit.tick(delta)
	_live_time_s += delta
	if _building_place_mode.has("footprint") and not player_controller.building_site_visible(_building_place_mode.footprint):
		_clear_building_preview()
	if _checkin_stage != null:
		_step_checkin_preview()
	elif _checkin_vista_active and not _startup_select_mode and world_props != null:
		if world_props.step_camera_stream() and not world_props.get_camera_stream_stats().pending:
			_refresh_fauna_and_water_anchors(_get_visual_view_acre(IsleTileMapScript.cell_to_acre(55, 86)))
	_tick_running_food_freshness(delta)
	_tick_active_habitats(delta)
	_tick_pomodoro_focus(delta)
	ui_root.hud.book_enabled = villagers.manager_only and onboarding.phase == "active"
	_manage_cabin()
	if not is_visiting_home():
		hero_life.tick(self, delta)
	if not _startup_select_mode and onboarding != null and onboarding.phase == IsleOnboardingScript.PHASE_ACTIVE:
		if companion_moment != null:
			companion_moment.tick(self, delta)
		if duo_micro_events != null:
			duo_micro_events.tick(self, delta, _build_duo_env_ctx())
	var blocked := ui_root != null and ui_root.is_input_blocked()
	var pet_active := is_desktop_pet_active()
	var framing_only := (not pet_active) and ui_root != null and ui_root.is_camera_framing_mode()
	if player_controller != null:
		player_controller.input_blocked = blocked or pet_active
		player_controller.camera_framing_only = framing_only
	_tick_live_atmosphere_and_shaders(delta)
	if _active_cafe_dine_in_timer > 0.0:
		_active_cafe_dine_in_timer = maxf(0.0, _active_cafe_dine_in_timer - delta)
		if _active_cafe_dine_in_timer <= 0.0 and not _active_cafe_dine_in_prop.is_empty():
			_active_cafe_dine_in_prop = ""
			_sync_player_handheld_prop()
	if ui_root != null and player_actor != null:
		var raining_now := is_currently_raining_liquid()
		if ui_root.hud != null:
			ui_root.hud.is_raining = raining_now
		if is_interior_active():
			_cancel_fell_tree_sequence()
			if player_controller != null:
				player_controller.rod_hold_enabled = false
				player_controller.allow_vault_nav = false
			if _fish_charge_active:
				_on_rod_charge_cancelled()
			interior_stage.tick(delta)
			_sync_room_draft_preview_to_stage()
			if interior_stage.has_method("tick_lighting"):
				interior_stage.call("tick_lighting", _get_effective_isle_render_hour())
			if is_multiplayer_active():
				if harbor_peers != null and game != null:
					harbor_peers.sync_camera_angles(float(game.get("cam_pitch_deg")) if game.get("cam_pitch_deg") != null else -28.5, float(game.get("cam_yaw_deg")))
				_tick_harbor_local_move_sync(delta)
			_update_indoor_context_prompt(delta)
			_tick_indoor_jukebox_audio(delta)
			_tick_raindrop_chime_echo(delta, true)
			_tick_cabin_indoor_partner_micro_life(delta)
			_tick_home_visiting_partner_micro_life(delta)
			_tick_partner_fourth_wall_camera(delta, true)
		else:
			_stop_indoor_jukebox_midi()
			var pc := get_player_cell()
			var dt_live := clock.get_datetime()
			ui_root.hud.player_cell = pc
			ui_root.hud.player_moving = player_controller != null and player_controller.is_moving()
			var amap_tick := _active_outdoor_map()
			var eq_frame: Dictionary = IsleToolRingScript.get_equipped_tool_info(pockets, db) if (pockets != null and db != null) else {}
			var eq_frame_kind: String = String(eq_frame.get("tool_kind", ""))
			if player_controller != null:
				player_controller.rod_hold_enabled = not terraforming.helmet_on and (not pet_active) and _can_hold_charge_fishing_rod()
				player_controller.allow_vault_nav = (
					not _startup_select_mode
					and not _is_player_resting()
					and (swim_state == null or not swim_state.is_in_water())
					and eq_frame_kind == "vault_pole"
				)
			# Authentic ACNH fishing: running right by water startles shadows; tick shadows & bobber while unblocked!
			if fishing != null and not blocked:
				var on_tour_f := (mystery_tour != null and mystery_tour.is_active)
				if player_controller != null and player_controller.is_running():
					var sc_cnt := fishing.scare_fish_near(player_actor.current_anchor_pos, true)
					if sc_cnt > 0:
						if not on_tour_f and critterpedia != null and fishing.daily_spawn_day_key >= 0:
							critterpedia.daily_fish_spawn_day_key = fishing.daily_spawn_day_key
							critterpedia.daily_fish_spawn_count = fishing.daily_spawn_count
						_play_world_foley("fish_escape")
				var fev := fishing.tick_cast(delta, amap_tick, session.world_seed)
				var evk := String(fev.get("event", "none"))
				if evk == "landed_splash":
					_play_world_foley("water_plop")
					if terrain_chunks != null:
						terrain_chunks.push_water_ripple(Vector2(fishing.cast_bobber_pos.x, fishing.cast_bobber_pos.z), 1.40)
				elif evk == "notice":
					_play_world_foley("fish_notice")
					if terrain_chunks != null:
						terrain_chunks.push_water_ripple(Vector2(fishing.cast_bobber_pos.x, fishing.cast_bobber_pos.z), 0.90)
				elif evk == "nibble":
					player_actor.set_fishing_motion_phase("nibble_pulse", fishing.cast_bobber_pos)
					_play_world_foley("fish_nibble")
					if terrain_chunks != null:
						terrain_chunks.push_water_ripple(Vector2(fishing.cast_bobber_pos.x, fishing.cast_bobber_pos.z), 1.05)
				elif evk == "bite":
					player_actor.set_fishing_motion_phase("biting", fishing.cast_bobber_pos)
					_play_world_foley("fish_bite")
					if terrain_chunks != null:
						terrain_chunks.push_water_ripple(Vector2(fishing.cast_bobber_pos.x, fishing.cast_bobber_pos.z), 1.55)
					player_actor.show_pixel_bubble("alert", "", 1.2)
					if is_multiplayer_active() and _harbor_net != null:
						var wg_b = _harbor_peers_script().world_to_grid(fishing.cast_bobber_pos)
						harbor_net.send_fish("hook", wg_b.x, wg_b.y)
				elif evk == "escaped":
					if not on_tour_f and critterpedia != null and fishing.daily_spawn_day_key >= 0:
						critterpedia.daily_fish_spawn_day_key = fishing.daily_spawn_day_key
						critterpedia.daily_fish_spawn_count = fishing.daily_spawn_count
					player_actor.set_fishing_motion_phase("escaped", fishing.cast_bobber_pos)
					_play_world_foley("fish_escape")
					if is_multiplayer_active() and _harbor_net != null:
						var wg_e = _harbor_peers_script().world_to_grid(fishing.cast_bobber_pos)
						harbor_net.send_fish("cancel", wg_e.x, wg_e.y)
			if bugs != null and not blocked and not is_on_harbor():
				var eq_net := (eq_frame_kind == "net")
				var b_tick := bugs.tick_bugs(
					_live_time_s,
					delta,
					player_actor.current_anchor_pos,
					player_controller != null and player_controller.is_moving(),
					player_controller != null and player_controller.is_running(),
					eq_net,
					player_controller != null and player_controller.is_sneaking()
				)
				for bev_v in (b_tick.get("events", []) as Array):
					var bev := bev_v as Dictionary
					var bkind := String(bev.get("kind", ""))
					if bkind == "wasp_sting":
						if bool(bev.get("faint", false)):
							_faint_player_home("")
						else:
							ValleyPocketUiTheme.play_sfx("deny", self)
							player_actor.show_pixel_bubble("sweat", "", 2.6)
					elif bkind == "tarantula_threat":
						player_actor.show_pixel_bubble("alert", "", 1.2)
					elif bkind == "tarantula_bite":
						_faint_player_home("")
				var poll_cells: Array = b_tick.get("pollinated_cells", []) as Array
				if not poll_cells.is_empty():
					_apply_bug_pollination_cells(poll_cells, mystery_tour != null and mystery_tour.is_active)
			var on_tour_live := is_away_from_main_island()
			var amap_live := _active_outdoor_map()
			_tick_m5_outdoor_runtime(delta, pc, dt_live, on_tour_live)
			_tick_m6_outdoor_runtime(delta, pc, on_tour_live)
			_tick_m7_outdoor_runtime(pc, on_tour_live)
			_tick_outdoor_gyroid_jam(delta, on_tour_live)
			_tick_raindrop_chime_echo(delta, false)
			_tick_lake_creels(delta, on_tour_live)
			_tick_m8_seasonal_runtime(delta, on_tour_live)
			_tick_fell_tree_sequence(delta)
			_critter_refresh_acc += delta
			# Calm, unhurried critter replenishment cadence (18s steady trickle; acre transitions handle gentle relocation)
			if _critter_refresh_acc >= 18.0:
				_critter_refresh_acc = 0.0
				_trigger_critter_refresh(true)
			if world_props != null:
				world_props.sync_living_critters_and_sky(fishing, bugs, null, player_actor)
			if autonomy != null and not is_away_from_main_island() and onboarding.phase == IsleOnboardingScript.PHASE_ACTIVE:
				if not autonomy.on_greet_player.is_valid():
					autonomy.on_greet_player = func(_cid: String, partner_pos: Vector3) -> void:
						if hero_life != null:
							hero_life.notify_partner_wave(self, partner_pos)
				if not autonomy.on_duo_game_player.is_valid():
					autonomy.on_duo_game_player = func(game_kind: String, partner_pos: Vector3, clover_wins: bool) -> bool:
						return hero_life != null and hero_life.notify_partner_duo_game(self, game_kind, partner_pos, clover_wins)
				if not autonomy.on_life_event.is_valid():
					autonomy.on_life_event = func(cid_ev: String, kind_ev: String, summary_ev: String, details_ev: Dictionary, parts_ev: Array, cd_ev: float) -> void:
						_record_partner_life_event(cid_ev, kind_ev, summary_ev, details_ev, parts_ev, cd_ev)
				var cat_aut: ValleyCatalog = game.get("catalog") as ValleyCatalog if game != null else null
				autonomy.tick(delta, villagers, world_props, tile_map, int(dt_live.get("hour", 10)), clock.get_current_day_key(), session.world_seed, tile_nav, player_actor, db, cat_aut)
				_tick_partner_fourth_wall_camera(delta, false)
			_sync_ground_actor_contacts(delta)
			if is_multiplayer_active():
				if harbor_peers != null and game != null:
					harbor_peers.sync_camera_angles(float(game.get("cam_pitch_deg")) if game.get("cam_pitch_deg") != null else -28.5, float(game.get("cam_yaw_deg")))
				_tick_harbor_local_move_sync(delta)
			_update_context_prompt(pc, delta, eq_frame)
		if is_on_harbor():
			_tick_harbor_nye_and_photo_runtime(delta)
	var can_stream := _should_run_predictive_terrain_pregen()
	if not can_stream and terrain_chunks != null and terrain_chunks.has_pending_capture():
		terrain_chunks.step_camera_stream(IsleTerrainChunksScript.STREAM_BUDGET_US, true)
	if can_stream and not terrain_chunks.step_camera_stream() and (world_props == null or not world_props.step_camera_stream()):
		var stream_rad := _get_stream_radius()
		var tg_res := terrain_chunks.step_predictive_pregen(
			camera_rig.locked_target_pos,
			camera_rig.desired_target_pos,
			stream_rad,
			IsleTerrainChunksScript.PREGEN_DEFAULT_LOOKAHEAD_M,
			0 if terrain_chunks.has_stream_build() and Engine.get_process_frames() % 3 == 0 else 1
		)
		var tg_reason := String(tg_res.get("skipped_reason", ""))
		var tg_built := int(tg_res.get("built", 0))
		if tg_reason == "teleport_reset":
			if world_props != null:
				world_props.reset_predictive_tree_prewarm()
		elif tg_built > 0 or tg_reason == "frame_guard_cooldown" or tg_reason == "slicing":
			if world_props != null:
				world_props.sync_predictive_prewarm_camera_pos(camera_rig.locked_target_pos)
		elif (
			tg_built == 0
			and tg_reason != "idle"
			and tg_reason != "no_map"
			and not terrain_chunks.is_predictive_pregen_in_cooldown()
			and _should_run_predictive_tree_prewarm()
		):
			world_props.step_predictive_tree_mesh_prewarm(
				camera_rig.locked_target_pos,
				camera_rig.desired_target_pos,
				stream_rad
			)
	if _is_booted and not _startup_select_mode and session != null and session.dirty_unflushed:
		var flush_wait: float = AUTOSAVE_FLUSH_INTERVAL_S
		if _autosave_fail_streak > 0:
			flush_wait = minf(60.0, AUTOSAVE_FLUSH_INTERVAL_S * pow(2.0, float(mini(_autosave_fail_streak, 4))))
		_autosave_flush_acc += delta
		if _autosave_flush_acc >= flush_wait:
			_autosave_flush_acc = 0.0
			var fl_r: Dictionary = session.flush_pending_save(false, "autosave_flush")
			if bool(fl_r.get("ok", false)):
				_autosave_fail_streak = 0
			else:
				_autosave_fail_streak += 1
				if _autosave_fail_streak == 1 and ui_root != null:
					ui_root.show_toast("自动保存暂未成功，稍后将自动重试")
	else:
		_autosave_flush_acc = 0.0
		_autosave_fail_streak = 0
	_last_rollover_check_s += delta
	if _last_rollover_check_s >= 15.0:
		_last_rollover_check_s = 0.0
		check_and_apply_day_rollover()
	if home != null and home.renovation != null and home.renovation.is_under_construction():
		_last_renovation_check_s += delta
		if _last_renovation_check_s >= 1.5:
			_last_renovation_check_s = 0.0
			check_and_deliver_house_renovation()


func _tree_display_name(bp: Dictionary) -> String:
	var bk := String(bp.get("kind", ""))
	if bk == "cedar_tree" or String(bp.get("subtype", "")) == "cedar":
		return "雪松"
	if bk == "palm_tree":
		return "椰子树"
	if IsleTreesScript.is_fruit_tree(bp):
		var fruit_id := String(bp.get("fruit_id", ""))
		if db != null and not fruit_id.is_empty() and db.has_item(fruit_id):
			return "%s树" % db.get_item_name(fruit_id)
		return "果树"
	return "阔叶树"


func _make_nearby_entry(key: String, obj_name: String, actions: Array[Dictionary], dist: float, priority: int, fallback_icon: String = "sparkle", single_label_override: String = "", primary_ctx: Dictionary = {}, allow_disabled: bool = false) -> Dictionary:
	if actions.is_empty():
		return {}
	if not allow_disabled:
		var any_enabled := false
		for a in actions:
			if not bool(a.get("disabled", false)):
				any_enabled = true
				break
		if not any_enabled:
			return {}
	var first_k := String(actions[0].get("kind", ""))
	var is_multi := (actions.size() >= 2) or bool(actions[0].get("confirm_menu", false)) or first_k == "trade_otter" or first_k == "cabin_buy"
	var lbl := obj_name if is_multi else (single_label_override if not single_label_override.is_empty() else String(actions[0].get("label", obj_name)))
	var ic := String(actions[0].get("icon", fallback_icon))
	return {
		"key": key,
		"name": obj_name,
		"label": lbl,
		"icon": ic,
		"multi": is_multi,
		"disabled": (not is_multi) and bool(actions[0].get("disabled", false)),
		"actions": actions,
		"dist": dist,
		"priority": priority,
		"primary_ctx": primary_ctx,
	}


func _push_nearby_entries(entries: Array[Dictionary]) -> void:
	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var pa := int(a.get("priority", 50))
		var pb := int(b.get("priority", 50))
		if pa != pb:
			return pa < pb
		var da := float(a.get("dist", 99.0))
		var db_d := float(b.get("dist", 99.0))
		if not is_equal_approx(da, db_d):
			return da < db_d
		return String(a.get("key", "")) < String(b.get("key", ""))
	)
	_nearby_entries = entries
	if entries.is_empty():
		_last_context_target = {}
	else:
		var pctx: Dictionary = entries[0].get("primary_ctx", {}) as Dictionary
		if not pctx.is_empty():
			_last_context_target = pctx.duplicate(true)
		else:
			var acts0: Array = entries[0].get("actions", []) as Array
			_last_context_target = (acts0[0] as Dictionary).duplicate(true) if not acts0.is_empty() else {}
	if ui_root != null and ui_root.hud != null:
		ui_root.hud.set_nearby_entries(_nearby_entries)


func _on_nearby_entry_selected(index: int, anchor_screen_pos: Vector2) -> void:
	if index < 0 or index >= _nearby_entries.size():
		return
	var ent := _nearby_entries[index]
	var acts_raw: Array = ent.get("actions", []) as Array
	var acts: Array[Dictionary] = []
	for av in acts_raw:
		if av is Dictionary:
			acts.append(av as Dictionary)
	if acts.is_empty():
		return
	if bool(ent.get("multi", false)):
		if ui_root != null:
			_show_world_menu(anchor_screen_pos, acts)
		return
	if ui_root != null:
		ui_root.close_context_menu()
	var act0 := acts[0]
	if bool(act0.get("direct_context", false)):
		_last_context_target = act0.duplicate(true)
		_on_world_interact()
	else:
		_dispatch_rimworld_action(act0)


func _update_context_prompt(pc: Vector2i, delta_s: float = 0.016, eq_cached: Dictionary = {}) -> void:
	if is_building_place_mode():
		_ctx_prompt_sig = "bplace"
		_push_nearby_entries([])
		return
	var p := player_actor.current_anchor_pos
	var rest_mode := String(villagers.life.mode) if (villagers != null and villagers.life != null) else "awake"
	var swim_m := int(swim_state.mode) if swim_state != null else 0
	var cast_st := String(fishing.cast_state) if fishing != null else "idle"
	var fdir_chk := _get_facing_cell_dir()
	var w_rev := int(session.world_revision) if session != null else 0
	var eq_slot := int(pockets.equipped_slot) if pockets != null else -1
	var stam_c := int(stamina.current) if stamina != null else 0
	var on_tour_k := 1 if (mystery_tour != null and mystery_tour.is_active) else (2 if is_on_harbor() else 0)
	var tf_on := 1 if (terraforming != null and terraforming.helmet_on) else 0
	var dlg_on := 1 if (ui_root != null and ui_root.dialogue != null and ui_root.dialogue.is_open) else 0
	var ctx_sig := "%d:%d|%d:%d|%d|%d|%s|%d|%d|%d|%s|%s|%d|%d|%d" % [
		int(roundf(p.x * 5.0)), int(roundf(p.z * 5.0)),
		fdir_chk.x, fdir_chk.y,
		w_rev, eq_slot, cast_st, stam_c, _active_meteor_idx,
		swim_m, rest_mode, onboarding.phase, on_tour_k, tf_on, dlg_on,
	]
	_ctx_prompt_refresh_acc += delta_s
	if ctx_sig == _ctx_prompt_sig and _ctx_prompt_refresh_acc < 0.15:
		return
	_ctx_prompt_sig = ctx_sig
	_ctx_prompt_refresh_acc = 0.0
	if _is_player_resting():
		var wk_lbl := "唤醒" if String(villagers.life.mode) == "sleep" else "起身"
		var wk_act := {"kind": "wake_from_rest", "label": wk_lbl, "icon": "sun", "immediate": true}
		_push_nearby_entries([_make_nearby_entry("wake_from_rest", wk_lbl, [wk_act], 0.0, 0, "sun", wk_lbl, wk_act)])
		return
	if onboarding.phase == IsleOnboardingScript.PHASE_PITCH_TENT:
		var ghost_c := Vector2i(pc.x - 1, pc.y - 3)
		var valid := IsleOnboardingScript.can_pitch_tent_at(tile_map, ghost_c.x, ghost_c.y)
		world_props.show_tent_ghost(ghost_c, valid)
		var pt_act := {"kind": "pitch_tent", "cell": ghost_c, "valid": valid, "label": "在此搭起帐篷" if valid else "此处空间不足", "icon": "tent", "direct_context": true}
		_push_nearby_entries([_make_nearby_entry("pitch_tent", "帐篷", [pt_act], 0.0, 0, "tent", String(pt_act["label"]), pt_act, true)])
		return
	if not (onboarding.tent_pending and ui_root.dialogue.is_open):
		world_props.hide_tent_ghost()
	if not (villagers.manager_only and ui_root.dialogue.is_open):
		world_props.hide_partner_cabin_ghost()

	var entries: Array[Dictionary] = []
	var p2 := Vector2(p.x, p.z)

	# 00. Swimming mode prompts (otter trade / climb ashore / dive — all applicable buttons shown!)
	if swim_state != null and swim_state.is_in_water():
		if diving != null and diving.otter_visible:
			var d_ot := Vector2(diving.otter_active_pos.x - p.x, diving.otter_active_pos.z - p.z).length()
			if d_ot <= 3.6:
				var ot_act := {"kind": "trade_otter", "label": "送扇贝给浪哲", "icon": "snorkel", "immediate": true, "confirm_menu": true}
				entries.append(_make_nearby_entry("otter", "海獭浪哲", [ot_act], d_ot, 1, "snorkel", "", {"kind": "trade_otter"}))
		if sea_field != null:
			var ex_c := sea_field.get_exit_land_cell(pc)
			if ex_c.x >= 0:
				var ex_act := {"kind": "exit_water", "cell": ex_c, "label": "登上沙滩", "icon": "pin", "direct_context": true}
				entries.append(_make_nearby_entry("exit_water", "登上沙滩", [ex_act], 0.5, 2, "pin", "登上沙滩", {"kind": "exit_water", "cell": ex_c}))
		var dive_lbl := "深海潜泳中..." if swim_state.is_diving() else "潜入深海捕捞"
		var dive_act := {"kind": "dive", "label": dive_lbl, "icon": "snorkel", "direct_context": true}
		entries.append(_make_nearby_entry("dive", dive_lbl, [dive_act], 1.0, 3, "snorkel", dive_lbl, {"kind": "dive"}))
		_push_nearby_entries(entries)
		return

	# 0. Active fishing bobber takes highest priority (instant reel-in on bite!)
	if fishing != null and fishing.cast_state != "idle":
		var rf_lbl := "立即收杆！" if fishing.cast_state == "biting" else "拉回鱼线"
		var rf_act := {"kind": "reel_fish", "label": rf_lbl, "icon": "fish", "direct_context": true}
		_push_nearby_entries([_make_nearby_entry("reel_fish", rf_lbl, [rf_act], 0.0, 0, "fish", rf_lbl, {"kind": "reel_fish"})])
		return

	var amap := _active_outdoor_map()
	var on_tour := (mystery_tour != null and mystery_tour.is_active)
	var on_harbor := is_on_harbor()
	var away_ctx := on_tour or on_harbor
	var eq := eq_cached if not eq_cached.is_empty() else IsleToolRingScript.get_equipped_tool_info(pockets, db)
	var eq_kind := String(eq.get("tool_kind", ""))
	var fdir := _get_facing_cell_dir()
	var p_h := amap.get_height(pc.x, pc.y) if (amap != null and amap.in_bounds(pc.x, pc.y)) else 0

	# 0a. Active shooting star in clear night sky while bare-handed -> instant Wish!
	if _active_meteor_idx >= 0 and eq.is_empty() and not away_ctx:
		var w_act := {"kind": "wish_meteor", "label": "空手许愿", "icon": "meteor", "direct_context": true}
		entries.append(_make_nearby_entry("meteor", "许愿", [w_act], 0.0, 4, "meteor", "空手许愿", {"kind": "wish_meteor"}))
	if companion_moment != null and companion_moment.is_moment_active() and not on_harbor:
		var m_pills := IsleContextMenuScript.build_show_and_tell_pills(companion_moment.get_active_moment())
		var ent_m := _make_nearby_entry("companion_moment", "展示小物", m_pills, 0.0, 6, "sparkle")
		if not ent_m.is_empty():
			entries.append(ent_m)

	# 0b. MV-05: Pending Day-1 placement kits in pockets -> direct one-click primary prompt
	var pending_cabin_kit := (not away_ctx) and onboarding.phase == IsleOnboardingScript.PHASE_ACTIVE and villagers != null and villagers.manager_only and villagers.cabin_pending and pockets != null and pockets.count_item("partner_cabin_kit") > 0
	var pending_tent_kit := (not away_ctx) and onboarding.phase == IsleOnboardingScript.PHASE_ACTIVE and onboarding.tent_pending and pockets != null and pockets.count_item("camp_tent_kit") > 0
	if pending_cabin_kit:
		var cab_kit_a := {"kind": "use_pocket_kit", "item_id": "partner_cabin_kit", "label": "安放搭档小屋", "icon": "home", "immediate": true}
		entries.append(_make_nearby_entry("kit_partner_cabin", "安放搭档小屋", [cab_kit_a], 0.0, 6, "home", "安放搭档小屋", cab_kit_a))
	elif pending_tent_kit:
		var tent_kit_a := {"kind": "use_pocket_kit", "item_id": "camp_tent_kit", "label": "搭起露营帐篷", "icon": "tent", "immediate": true}
		entries.append(_make_nearby_entry("kit_camp_tent", "搭起露营帐篷", [tent_kit_a], 0.0, 6, "tent", "搭起露营帐篷", tent_kit_a))

	# 1. ALL Nearby NPCs (within 3.15m)
	if world_props != null and amap != null:
		for npc in world_props.get_nearby_npcs(p, 3.15):
			var nid := String(npc.get("npc_id", ""))
			var n_acts := _build_outdoor_npc_actions(npc, amap, on_tour)
			if not n_acts.is_empty():
				var n_name := String(npc.get("name", db.get_npc_name(nid)))
				var primary_npc_act: Dictionary = n_acts[0]
				var ent_n := _make_nearby_entry("npc:%s" % nid, n_name, n_acts, float(npc.get("dist", 1.0)), 10, "chat", "与%s交谈" % n_name, primary_npc_act)
				if not ent_n.is_empty():
					entries.append(ent_n)

	# 2. Buildings, Facilities & Dock Travel Craft within reach
	if amap != null:
		if not away_ctx:
			# Partner Cabin doorway
			if villagers != null and villagers.manager_only and not villagers.cabin_pending:
				var pcab_rec := amap.placements.get("vhouse_%s" % IsleVillagersScript.MANAGER_ID, {}) as Dictionary
				if not pcab_rec.is_empty():
					var pcx := int(pcab_rec.get("cx", 0))
					var pcz := int(pcab_rec.get("cz", 0))
					var pcw := maxi(2, int(pcab_rec.get("w", 2)))
					var pch := maxi(2, int(pcab_rec.get("h", 2)))
					var pc_door := _find_building_front_door_pos(amap, pcx, pcz, pcw, pch)
					var d_pc := Vector2(p.x - pc_door.x, p.z - pc_door.z).length()
					var edge_pc := _dist_to_rect2(p2, _outdoor_placement_rect(amap, pcab_rec))
					if d_pc <= 2.90 or edge_pc <= 1.55:
						var pc_face := amap.cell_center_world(pcx + int(pcw / 2), pcz + pch - 1)
						var cab_a := {"kind": "shop", "label": "进入：搭档小屋", "icon": "home", "stand_pos": pc_door, "face_pos": pc_face}
						entries.append(_make_nearby_entry("partner_cabin", "搭档小屋", [cab_a], minf(d_pc, edge_pc), 18, "home", "进入：搭档小屋", {"kind": "shop"}))

			# Partner Cabin Plaza Plot (while pending — skip duplicate when direct pocket kit prompt is active)
			if not pending_cabin_kit and villagers != null and villagers.manager_only and villagers.cabin_pending and onboarding.phase == IsleOnboardingScript.PHASE_ACTIVE:
				var pslot_p := amap.get_plaza_cabin_cell()
				var p_stand := _find_building_front_door_pos(amap, pslot_p.x, pslot_p.y, 2, 2)
				var d_ps := Vector2(p.x - p_stand.x, p.z - p_stand.z).length()
				if d_ps <= 3.2:
					var ps_act := {"kind": "place_partner_cabin_plaza", "label": "安放搭档小屋", "icon": "home", "stand_pos": p_stand, "face_pos": amap.cell_center_world(pslot_p.x + 1, pslot_p.y + 1)}
					entries.append(_make_nearby_entry("plaza_cabin_plot", "安放搭档小屋", [ps_act], d_ps, 18, "home", "安放搭档小屋", {"kind": "place_partner_cabin_plaza"}))

			# Player Tent / House & Mailbox
			if onboarding.player_tent_cell.x >= 0:
				var fp_h := _get_player_house_footprint()
				var hcx := int(fp_h["cx"])
				var hcz := int(fp_h["cz"])
				var hbw := int(fp_h["w"])
				var hbh := int(fp_h["h"])
				var door_w := _find_building_front_door_pos(amap, hcx, hcz, hbw, hbh)
				var face_h := amap.cell_center_world(hcx + int(hbw / 2), hcz + hbh - 1)
				var d_hm := Vector2(p.x - door_w.x, p.z - door_w.z).length()
				var mb_c := Vector2i(hcx, hcz + hbh)
				var mb_live_u := world_props.get_player_mailbox_world_pos() if world_props != null else Vector3.INF
				var mb_w := mb_live_u if mb_live_u.is_finite() else amap.cell_center_world(mb_c.x, mb_c.y)
				var mb_stand := _find_building_front_door_pos(amap, hcx, hcz, 1, hbh)
				var d_mb := Vector2(p.x - mb_w.x, p.z - mb_w.z).length()
				if onboarding.phase == IsleOnboardingScript.PHASE_DAY1_SLEEP:
					if d_hm <= 3.2:
						var sl_a := {"kind": "sleep_tent", "label": "回帐篷休息", "icon": "sleep", "stand_pos": door_w, "face_pos": face_h}
						entries.append(_make_nearby_entry("player_home", "帐篷", [sl_a], d_hm, 16, "sleep", "回帐篷休息", {"kind": "sleep_tent"}))
				elif onboarding.phase == IsleOnboardingScript.PHASE_ACTIVE:
					if d_mb <= 2.45:
						var has_nm := mailbox != null and (mailbox.unread_count() > 0 or mailbox.unclaimed_count() > 0)
						var mb_acts: Array[Dictionary] = [{"kind": "mailbox", "label": "看信箱（有新信）" if has_nm else "看晨报 / 信箱", "icon": "mail" if has_nm else "newspaper", "stand_pos": mb_stand, "face_pos": mb_w}]
						if has_nm:
							mb_acts.append({"kind": "open_almanac", "label": "每日晨报", "icon": "newspaper", "stand_pos": mb_stand, "face_pos": mb_w})
						entries.append(_make_nearby_entry("mailbox", "信箱", mb_acts, d_mb, 19, "mail", "信箱", {"kind": "mailbox"}))
					if d_hm <= 2.95:
						var h_acts: Array[Dictionary] = [{"kind": "home_hub", "label": "进入：露营帐篷" if home.stage <= 0 else "进入：我的家", "icon": "home", "stand_pos": door_w, "face_pos": face_h}]
						if home.stage >= 1:
							h_acts.append({"kind": "open_home_storage", "label": "仓库", "icon": "package", "stand_pos": door_w, "face_pos": face_h})
							h_acts.append({"kind": "open_home_upgrade", "label": "改建", "icon": "roof", "stand_pos": door_w, "face_pos": face_h})
							h_acts.append({"kind": "mailbox", "label": "信箱", "icon": "mail", "stand_pos": mb_stand, "face_pos": mb_w})
						entries.append(_make_nearby_entry("player_home", "我的家" if home.stage >= 1 else "露营帐篷", h_acts, d_hm, 18, "home", "进入：露营帐篷", {"kind": "home_hub"}))

			# Legacy fixed Plaza facilities (only when plaza props are not yet movable placements)
			if not bool(amap.landmarks.get("plaza_props_movable", false)):
				var po := amap.get_plaza_origin()
				var atm_c := Vector2i(po.x + 1, po.y + 1)
				var atm_w := amap.cell_center_world(atm_c.x, atm_c.y)
				var d_atm := Vector2(p.x - atm_w.x, p.z - atm_w.z).length()
				if d_atm <= 3.2:
					var atm_a := {"kind": "nook_stop", "label": "终端机", "icon": "terminal", "stand_pos": amap.cell_center_world(po.x + 1, po.y + 2), "face_pos": atm_w}
					entries.append(_make_nearby_entry("plaza_atm", "终端机", [atm_a], d_atm, 22, "terminal", "终端机", {"kind": "nook_stop"}))
				var diy_c := Vector2i(po.x + 4, po.y + 1)
				var diy_w := amap.cell_center_world(diy_c.x, diy_c.y)
				var d_diy := Vector2(p.x - diy_w.x, p.z - diy_w.z).length()
				if d_diy <= 3.2:
					var diy_a := {"kind": "diy_workbench", "label": "工作台", "icon": "hammer", "stand_pos": amap.cell_center_world(po.x + 4, po.y + 2), "face_pos": diy_w}
					entries.append(_make_nearby_entry("plaza_diy", "工作台", [diy_a], d_diy, 22, "hammer", "工作台", {"kind": "diy_workbench"}))
				if world_props != null:
					var pb_r: Dictionary = world_props.get_plaza_bench_info()
					if not pb_r.is_empty():
						var pb_wp: Vector3 = pb_r.get("world_pos", Vector3.ZERO) as Vector3
						var d_pb := Vector2(p.x - pb_wp.x, p.z - pb_wp.z).length()
						if d_pb <= 2.6:
							var pb_a := {"kind": "plaza_bench_sit", "seat_hint": pb_wp, "label": "坐下 · 长椅", "icon": "chair", "stand_pos": p, "face_pos": pb_wp}
							entries.append(_make_nearby_entry("plaza_bench", "长椅", [pb_a], d_pb, 24, "chair", "坐下 · 长椅"))

			# Legacy Shop T2 & Tailor (non-manager_only)
			if not villagers.manager_only and shop != null and shop.stage >= IsleShopScript.STAGE_T2 and shop.building_cell.x >= 0:
				var sc_door := _find_building_front_door_pos(amap, shop.building_cell.x, shop.building_cell.y, 4, 3)
				var d_sh := Vector2(p.x - sc_door.x, p.z - sc_door.z).length()
				if d_sh <= 3.2:
					var hr_now := int(clock.get_datetime().get("hour", 10))
					var open_now := (not shop.is_renovating_on_day(clock.get_current_day_key())) and IsleShopScript.is_store_open(hr_now, town_hall)
					if open_now:
						var sh_a := {"kind": "enter_shop_t2", "label": "进入：杂货铺", "icon": "shop", "stand_pos": sc_door, "face_pos": amap.cell_center_world(shop.building_cell.x + 2, shop.building_cell.y + 2)}
						entries.append(_make_nearby_entry("shop_t2", "杂货铺", [sh_a], d_sh, 20, "shop", "进入：杂货铺", {"kind": "enter_shop_t2"}))
			if not villagers.manager_only and tailor != null and tailor.stage >= IsleTailorScript.STAGE_OPEN and tailor.site_cell.x >= 0:
				var tc_door := _find_building_front_door_pos(amap, tailor.site_cell.x, tailor.site_cell.y, 4, 3)
				var d_tl := Vector2(p.x - tc_door.x, p.z - tc_door.z).length()
				if d_tl <= 3.2:
					var hr_t2 := int(clock.get_datetime().get("hour", 10))
					var open_t2 := IsleTailorScript.is_open_at_hour(hr_t2, town_hall)
					var tl_a := {"kind": "enter_tailor_shop", "label": "进入：云锦衣坊" if open_t2 else "衣坊已打烊", "icon": "scissors", "disabled": not open_t2, "stand_pos": tc_door, "face_pos": amap.cell_center_world(tailor.site_cell.x + 2, tailor.site_cell.y + 2)}
					entries.append(_make_nearby_entry("tailor_shop", "云锦衣坊", [tl_a], d_tl, 20, "scissors", String(tl_a["label"]), {"kind": "enter_tailor_shop"}, true))

		# G10 Plaza Easel nearby entry
		if not away_ctx and world_props != null and world_props.has_method("get_plaza_easel_info"):
			var pe_inf: Dictionary = world_props.call("get_plaza_easel_info") as Dictionary
			if not pe_inf.is_empty() and (pe_inf.get("world_pos") is Vector3):
				var pe_wp: Vector3 = pe_inf["world_pos"] as Vector3
				var d_pe := Vector2(p.x - pe_wp.x, p.z - pe_wp.z).length()
				if d_pe <= 2.6:
					var pe_acts := _build_exhibition_slot_actions("plaza_easel", pe_wp, true)
					var ent_pe := _make_nearby_entry("plaza_easel", "广场画架", pe_acts, d_pe, 24, "palette")
					if not ent_pe.is_empty():
						entries.append(ent_pe)

		# G7 Ocean Mystery Tour Loaner Wetsuit Rack & Partner Tour Crate nearby entries
		if on_tour and mystery_tour != null:
			var rk_c := mystery_tour.get_snorkel_rack_cell()
			if rk_c.x >= 0 and mystery_tour.allow_current_tour_swim():
				var rk_wp := amap.cell_center_world(rk_c.x, rk_c.y)
				var d_rk := Vector2(p.x - rk_wp.x, p.z - rk_wp.z).length()
				if d_rk <= 2.6:
					var worn_r := swim_state != null and swim_state.tour_loaner_wetsuit_worn
					var rk_lbl := "归还潜水服" if worn_r else "借用潜水服"
					var rk_a := {"kind": "toggle_tour_loaner_wetsuit", "label": rk_lbl, "icon": "snorkel", "stand_pos": p, "face_pos": rk_wp}
					entries.append(_make_nearby_entry("tour_snorkel_rack", rk_lbl, [rk_a], d_rk, 20, "snorkel", rk_lbl))
			var cr_c := mystery_tour.get_tour_crate_cell()
			if cr_c.x >= 0:
				var cr_wp := amap.cell_center_world(cr_c.x, cr_c.y)
				var d_cr2 := Vector2(p.x - cr_wp.x, p.z - cr_wp.z).length()
				if d_cr2 <= 2.6:
					var cr_cnt := mystery_tour.get_tour_crate_count()
					var cr_acts: Array[Dictionary] = [
						{"kind": "tour_crate_deposit", "label": "存入远行木箱 (%d/12)" % cr_cnt, "icon": "package", "stand_pos": p, "face_pos": cr_wp},
					]
					if cr_cnt > 0:
						cr_acts.append({"kind": "tour_crate_withdraw", "label": "从木箱取出", "icon": "package", "stand_pos": p, "face_pos": cr_wp})
					entries.append(_make_nearby_entry("tour_crate", "远行木箱", cr_acts, d_cr2, 22, "package"))

		# Waterfront Travel Craft / Harbor North Plaza Cafe & Twin-Berth Pier Return Pill
		var setup_pending := (not away_ctx) and ((villagers != null and villagers.manager_only and villagers.cabin_pending) or (onboarding != null and onboarding.tent_pending))
		if on_harbor and amap.placements.has("harbor_cafe"):
			var hcf_pl := amap.placements["harbor_cafe"] as Dictionary
			var hcf_cx := int(hcf_pl.get("cx", 54))
			var hcf_cz := int(hcf_pl.get("cz", 50))
			var hcf_w := maxi(4, int(hcf_pl.get("w", 4)))
			var hcf_h := maxi(3, int(hcf_pl.get("h", 3)))
			var hcf_door := _find_building_front_door_pos(amap, hcf_cx, hcf_cz, hcf_w, hcf_h)
			var hcf_face := amap.cell_center_world(hcf_cx + int(hcf_w / 2), hcf_cz + hcf_h - 1)
			var d_hcf := Vector2(p.x - hcf_door.x, p.z - hcf_door.z).length()
			var edge_hcf := _dist_to_rect2(p2, _outdoor_placement_rect(amap, hcf_pl))
			if d_hcf <= 3.10 or edge_hcf <= 1.65:
				var cf_a := {"kind": "enter_cafe_shop", "label": "进入潮音咖啡馆", "icon": "coffee", "stand_pos": hcf_door, "face_pos": hcf_face}
				entries.append(_make_nearby_entry("harbor_cafe", "潮音咖啡馆", [cf_a], minf(d_hcf, edge_hcf), 16, "coffee", "进入潮音咖啡馆", {"kind": "enter_cafe_shop"}))
		if on_harbor and world_props != null:
			var dock_sp_h := _find_dock_stand_pos(amap, false)
			var bol_wp_h: Vector3 = world_props.call("get_harbor_return_bollard_world_pos") as Vector3 if world_props.has_method("get_harbor_return_bollard_world_pos") else dock_sp_h
			var face_h_ret: Vector3 = bol_wp_h if bol_wp_h.is_finite() else dock_sp_h
			var d_hb := minf(Vector2(p.x - dock_sp_h.x, p.z - dock_sp_h.z).length(), Vector2(p.x - face_h_ret.x, p.z - face_h_ret.z).length())
			if d_hb <= 4.2:
				var hr_a := {"kind": "return_from_harbor", "label": "返航回家", "icon": "home", "stand_pos": dock_sp_h, "face_pos": face_h_ret, "confirm_menu": true}
				entries.append(_make_nearby_entry("harbor_return", "返航回家", [hr_a], maxf(0.0, d_hb), 16, "home", "返航回家", hr_a))
		elif world_props != null and (on_tour or (onboarding.phase == IsleOnboardingScript.PHASE_ACTIVE and not setup_pending)):
			var sp_n: Node3D = world_props.get("_seaplane_node") as Node3D
			var lb_n: Node3D = world_props.get("_lake_boat_node") as Node3D
			var craft_node: Node3D = sp_n if (sp_n != null and is_instance_valid(sp_n)) else (lb_n if (lb_n != null and is_instance_valid(lb_n)) else null)
			if craft_node != null:
				var dock_sp := _find_dock_stand_pos(amap, on_tour)
				var craft_wp := craft_node.global_position
				var d_cr := minf(Vector2(p.x - dock_sp.x, p.z - dock_sp.z).length(), Vector2(p.x - craft_wp.x, p.z - craft_wp.z).length() - 1.2)
				if d_cr <= 3.4:
					var is_lk_c := (not on_tour) and amap.is_lake()
					var lbl_c := "返回家园" if on_tour else ("乘船出发" if is_lk_c else "乘机出发")
					var cr_a := {"kind": "airport_counter", "label": lbl_c, "icon": "home" if on_tour else "plane", "stand_pos": dock_sp, "face_pos": craft_wp}
					entries.append(_make_nearby_entry("travel_craft", lbl_c, [cr_a], maxf(0.0, d_cr), 20, String(cr_a["icon"]), lbl_c, {"kind": "airport_counter"}))

		# 3. Vaulting Pole across river
		if eq_kind == "vault_pole":
			var vr := IsleRocksAndDigScript.try_vault_river(pc, fdir, amap, pockets, db, true)
			if bool(vr.get("ok", false)):
				var va := {"kind": "vault_river", "target_cell": vr["target_cell"], "label": "撑杆跳河", "icon": "sparkle", "direct_context": true}
				entries.append(_make_nearby_entry("vault_river", "撑杆跳河", [va], 0.5, 24, "sparkle", "撑杆跳河", va))

		# 4. ALL Nearby Outdoor Placements (furniture, fences, construction sites, trees, rocks, stumps, villager houses)
		var seen_pids: Dictionary = {}
		var dedup_res_idx: Dictionary = {} # label -> index in entries (keeps closest among identical rocks/trees)
		for dz in range(-2, 3):
			for dx in range(-2, 3):
				var cc := Vector2i(pc.x + dx, pc.y + dz)
				if not amap.in_bounds(cc.x, cc.y):
					continue
				var bp := amap.get_placement_at(cc.x, cc.y)
				if bp.is_empty():
					continue
				var pid := String(bp.get("id", "%d_%d" % [cc.x, cc.y]))
				if seen_pids.has(pid):
					continue
				seen_pids[pid] = true
				var bk := String(bp.get("kind", ""))
				if bk in ["player_tent", "player_house", "shop_t1", "shop_t2", "tailor_shop", "cafe_cabin"]:
					continue
				if bk == "villager_house" and villagers != null and villagers.manager_only and String(bp.get("npc_id", "")) == IsleVillagersScript.MANAGER_ID:
					continue
				var bp_h := amap.get_height(int(bp.get("cx", cc.x)), int(bp.get("cz", cc.y)))
				if absi(bp_h - p_h) > 1:
					continue
				var brect := _outdoor_placement_rect(amap, bp)
				var edge_d := _dist_to_rect2(p2, brect)
				var is_furn := bk in ["furniture", "fence"]
				if edge_d > (1.85 if is_furn else 1.65):
					continue
				if not is_furn and (absi(dx) > 1 or absi(dz) > 1):
					continue
				var bpos := _placement_center_world(amap, bp) if is_furn else amap.cell_center_world(cc.x, cc.y)
				var p_acts := _build_outdoor_placement_actions(amap, bp, cc, away_ctx, bpos, true)
				if p_acts.is_empty():
					continue
				var obj_nm := ""
				var prio := 30
				if bk == "villager_house":
					obj_nm = "%s家" % db.get_npc_name(String(bp.get("npc_id", "")))
					prio = 20
				elif bk in ["furniture", "fence"]:
					obj_nm = db.get_item_name(String(bp.get("item_id", "")))
					prio = 28
				elif bk == "money_tree":
					obj_nm = "摇钱树"
					prio = 42
				elif IsleTreesScript.is_tree_kind(bk):
					obj_nm = _tree_display_name(bp)
					prio = 48
				elif bk == "rock":
					obj_nm = "岩石"
					prio = 46
				elif bk == "stump":
					obj_nm = "树桩"
					prio = 47
				else:
					continue
				var ent_p := _make_nearby_entry("prop:%s" % pid, obj_nm, p_acts, edge_d, prio)
				if ent_p.is_empty():
					continue
				# Keep distinct furniture/buildings individual; collapse duplicate identical adjacent trees/rocks to the nearest one.
				if not is_furn and bk != "villager_house":
					var rkey := "%s|%s|%d" % [bk, String(ent_p["label"]), 1 if bool(ent_p["multi"]) else 0]
					if dedup_res_idx.has(rkey):
						var prev_i := int(dedup_res_idx[rkey])
						if edge_d < float(entries[prev_i].get("dist", 99.0)):
							entries[prev_i] = ent_p
						continue
					dedup_res_idx[rkey] = entries.size()
				entries.append(ent_p)

		# 5. ALL Nearby Ground Placements (items, shells, weeds, bottles, mature crops, dig spots, flowers with water/shovel)
		var seen_gpids: Dictionary = {}
		var dedup_gp_idx: Dictionary = {}
		for dz in range(-1, 2):
			for dx in range(-1, 2):
				var cc := Vector2i(pc.x + dx, pc.y + dz)
				if not amap.in_bounds(cc.x, cc.y):
					continue
				var gp := amap.get_ground_placement_at(cc.x, cc.y)
				if gp.is_empty():
					continue
				var gpid := String(gp.get("id", "g_%d_%d" % [cc.x, cc.y]))
				if seen_gpids.has(gpid):
					continue
				seen_gpids[gpid] = true
				if absi(amap.get_height(cc.x, cc.y) - p_h) > 1:
					continue
				var gpos := amap.cell_center_world(cc.x, cc.y)
				var d_gp := Vector2(p.x - gpos.x, p.z - gpos.z).length()
				if d_gp > 2.95:
					continue
				var gk := String(gp.get("kind", ""))
				# Don't flood the nearby list with wild grass flowers unless holding watering can or shovel!
				if gk == "flower" and not (eq_kind in ["watering_can", "shovel"]):
					continue
				if gk == "crop":
					var cm_p: Dictionary = gp.get("meta", {}) as Dictionary if (gp.get("meta") is Dictionary) else {}
					var mature := int(cm_p.get("stage", 0)) >= 3
					if not mature and not (eq_kind in ["watering_can", "shovel"]):
						continue
				var g_acts := _build_outdoor_ground_actions(amap, gp, cc)
				if g_acts.is_empty():
					continue
				var g_name := ""
				var g_prio := 36
				if gk == "message_bottle":
					g_name = "漂流瓶"
					g_prio = 32
				elif gk == "weed":
					g_name = "杂草"
					g_prio = 40
				elif gk == "flower":
					var fl_iid := IsleRocksAndDigScript.resolve_flower_dig_item_id(gp, db)
					g_name = db.get_item_name(fl_iid) if (not fl_iid.is_empty() and db.has_item(fl_iid)) else "花朵"
					g_prio = 44
				elif gk == "crop":
					var cr_iid := String(gp.get("item_id", ""))
					g_name = db.get_item_name(cr_iid) if (not cr_iid.is_empty() and db.has_item(cr_iid)) else "农作物"
					g_prio = 35
				elif gk in ["ground_item", "shell", "lake_forage", "star_shard"]:
					g_name = db.get_item_name(String(gp.get("item_id", "")))
					g_prio = 34
				elif gk == "comm_part":
					g_name = "通讯零件"
					g_prio = 34
				elif gk == "glow_hole":
					g_name = "发光地洞"
					g_prio = 35
				elif gk in ["glow_spot", "clam_spurt", "hole", "gyroid_spot", "gyroid_buried_fragment"]:
					g_name = "地面"
					g_prio = 42
				else:
					continue
				var ent_g := _make_nearby_entry("ground:%s" % gpid, g_name, g_acts, d_gp, g_prio)
				if ent_g.is_empty():
					continue
				var gkey := "%s|%s|%d" % [gk, String(ent_g["label"]), 1 if bool(ent_g["multi"]) else 0]
				if dedup_gp_idx.has(gkey):
					var prev_gi := int(dedup_gp_idx[gkey])
					if d_gp < float(entries[prev_gi].get("dist", 99.0)):
						entries[prev_gi] = ent_g
					continue
				dedup_gp_idx[gkey] = entries.size()
				entries.append(ent_g)

		# 6. Equipped Tool & Handheld Fallback Actions (lower priority than world objects)
		if not on_harbor and eq_kind == "net":
			var net_a := {"kind": "swing_net", "label": "挥动捕虫网", "icon": "butterfly", "direct_context": true}
			entries.append(_make_nearby_entry("tool_net", "捕虫网", [net_a], 0.0, 58, "butterfly", "挥动捕虫网", net_a))
		if not on_harbor and not amap.is_harbor_bay() and eq_kind == "shovel":
			var cur_s_nb := clock.get_season_id() if clock != null else "summer"
			var af_cleared_nb := _get_active_ambient_flora_cleared()
			var ahead := pc + fdir
			var af_found_cell := Vector2i(-1, -1)
			var af_found_info: Dictionary = {}
			for af_cand in [ahead, pc]:
				if amap.in_bounds(af_cand.x, af_cand.y) and amap.get_any_placement_at(af_cand.x, af_cand.y).is_empty():
					var af_q := IsleWorldPropsScript.query_ambient_flora_at_cell(amap, af_cand.x, af_cand.y, cur_s_nb, af_cleared_nb)
					if not af_q.is_empty():
						af_found_cell = af_cand
						af_found_info = af_q
						break
			if af_found_cell.x >= 0:
				var af_lbl := String(af_found_info.get("label", "铲除草丛"))
				var af_a := {"kind": "shovel_cell", "cell": af_found_cell, "require_tool": "shovel", "label": af_lbl, "icon": "leaf", "direct_context": true}
				entries.append(_make_nearby_entry("ambient_flora:%d_%d" % [af_found_cell.x, af_found_cell.y], af_lbl, [af_a], 0.0 if af_found_cell == pc else 0.9, 41, "leaf", af_lbl, af_a))
			if af_found_cell != ahead and amap.in_bounds(ahead.x, ahead.y) and amap.get_any_placement_at(ahead.x, ahead.y).is_empty():
				var g_ah := amap.get_ground(ahead.x, ahead.y)
				if g_ah in [IsleTileMapScript.Ground.GRASS, IsleTileMapScript.Ground.BEACH]:
					var dig_a := {"kind": "shovel_cell", "cell": ahead, "label": "铲地挖坑", "icon": "hammer", "direct_context": true}
					entries.append(_make_nearby_entry("tool_dig", "铲地挖坑", [dig_a], 0.0, 62, "hammer", "铲地挖坑", dig_a))
		var prop := player_actor.equipped_prop_id
		if HANDHELD_ACTIONS.has(prop) and prop == IsleItemModelForgeScript.resolve_handheld_prop_id(eq.get("item_id", ""), db):
			var hh_lbl := String(HANDHELD_ACTIONS[prop])
			var hh_a := {"kind": "use_handheld", "prop": prop, "label": hh_lbl, "icon": "sparkle", "direct_context": true}
			entries.append(_make_nearby_entry("handheld:%s" % prop, hh_lbl, [hh_a], 0.0, 66, "sparkle", hh_lbl, hh_a))
		elif not on_harbor and eq_kind == "watering_can" and amap.in_bounds(pc.x + fdir.x, pc.y + fdir.y):
			var wc_a := {"kind": "water_cell", "cell": pc + fdir, "label": "浇水", "icon": "sparkle", "direct_context": true}
			entries.append(_make_nearby_entry("tool_water", "浇水", [wc_a], 0.0, 66, "sparkle", "浇水", wc_a))

	_push_nearby_entries(entries)


func _on_world_interact() -> void:
	if villagers.manager_only and (hero_life.angling or villagers.life.mode != "awake"):
		hero_life.interrupt(self, true)
		return
	if _last_context_target.is_empty():
		return
	_execute_world_action(_last_context_target)


func _execute_context_target_action(ctx_target: Dictionary) -> void:
	if ctx_target.is_empty():
		return
	if _temporary_tool_visible:
		_sync_player_handheld_prop()
	var k := String(ctx_target.get("kind", ""))
	if is_visiting_home() and home_visit.ops.intercept(k,ctx_target):
		return
	var pc := get_player_cell()
	var fdir := _get_facing_cell_dir()
	if k == "use_handheld":
		var eq := IsleToolRingScript.get_equipped_tool_info(pockets, db)
		var prop := player_actor.equipped_prop_id
		if prop != IsleItemModelForgeScript.resolve_handheld_prop_id(eq.get("item_id", ""), db):
			return
		if HANDHELD_ACTIONS.has(prop) and prop == _last_context_target.get("prop"):
			player_actor.play_tool_action(prop)
			if prop == "star_wand":
				open_home_wardrobe()
		return
	if k == "dive":
		start_dive()
		return
	if k == "exit_water":
		exit_water(_last_context_target.get("cell", Vector2i(-1, -1)) as Vector2i)
		return
	if k == "trade_otter":
		trade_with_otter()
		return
	if k == "wish_meteor":
		wish_on_meteor()
		return
	if k == "enter_tailor_shop":
		enter_tailor_shop()
		return
	if k == "enter_shop_t2":
		enter_shop_t2()
		return
	if k == "enter_cafe_shop":
		enter_cafe_shop()
		return
	if k == "cafe_barista_order":
		_open_cafe_barista_dialogue()
		return
	if k == "cafe_cameo_chat":
		_greet_cafe_visitor(String(_last_context_target.get("npc_id", "")))
		return
	if k == "open_cooking_station":
		_open_cooking_station()
		return
	if k == "open_fridge":
		play_actor_interaction(player_actor, "interact_touch", _last_context_target.get("face_pos", Vector3.ZERO) as Vector3)
		if ui_root != null:
			ui_root.open_home("fridge")
		return
	if k == "open_home_storage":
		play_actor_interaction(player_actor, "interact_touch", _last_context_target.get("face_pos", Vector3.ZERO) as Vector3)
		if ui_root != null:
			ui_root.open_home("storage")
		return
	if k == "planter_plant":
		planter_plant_op(String(_last_context_target.get("pid", "")))
		return
	if k == "planter_water":
		planter_water_op(String(_last_context_target.get("pid", "")))
		return
	if k == "planter_retrieve":
		planter_retrieve_op(String(_last_context_target.get("pid", "")))
		return
	if k == "toggle_gyroid_mute":
		toggle_indoor_gyroid_mute_op(String(_last_context_target.get("uid", "")))
		return
	if k == "harvest_crop":
		harvest_crop_op(_last_context_target.get("cell", pc) as Vector2i)
		return
	if k == "water_cell":
		water_cell_op(_last_context_target.get("cell", pc + fdir) as Vector2i)
		return
	if k == "terraform_cell":
		terraform_apply_op(_last_context_target.get("cell", pc + fdir) as Vector2i, bool(_last_context_target.get("cliff_raise", true)))
		return
	if k == "dig_comm_part":
		_do_dig_comm_part(String(_last_context_target.get("pid", "")), _last_context_target.get("cell", pc) as Vector2i)
		return
	if swim_state != null and swim_state.is_in_water():
		ui_root.show_toast("游泳时无法执行陆地操作")
		return
	if k == "pitch_tent":
		if bool(_last_context_target.get("valid", false)):
			var tc: Vector2i = _last_context_target["cell"] as Vector2i
			_do_pitch_tent(tc)
		else:
			ui_root.show_toast("请走到开阔平整的草坪再搭帐篷")
	elif k == "npc":
		_talk_to_npc(String(_last_context_target["npc_id"]))
	elif k == "sleep_tent":
		_do_sleep_into_day2()
	elif k == "diy_workbench":
		play_actor_interaction(player_actor, "interact_touch", _last_context_target.get("face_pos", Vector3.ZERO) as Vector3)
		ui_root.open_diy(true)
	elif k == "nook_stop":
		play_actor_interaction(player_actor, "interact_touch", _last_context_target.get("face_pos", Vector3.ZERO) as Vector3)
		ui_root.open_nook_stop("abd")
	elif k == "place_partner_cabin_plaza":
		_open_partner_cabin_placement(true, false)
	elif k == "partner_cabin_site":
		_open_partner_cabin_placement(false, false)
	elif k == "home_hub":
		enter_player_home("main")
	elif k == "exit_interior":
		exit_interior()
	elif k == "mailbox":
		play_actor_interaction(player_actor, "interact_touch", _last_context_target.get("face_pos", Vector3.ZERO) as Vector3)
		if world_props != null:
			world_props.wobble_mailbox()
		_sync_almanac_context()
		if mailbox != null and mailbox.unread_count() == 0 and mailbox.unclaimed_count() == 0:
			ui_root.open_almanac()
		else:
			ui_root.open_mailbox()
	elif k == "open_almanac":
		play_actor_interaction(player_actor, "interact_touch", _last_context_target.get("face_pos", Vector3.ZERO) as Vector3)
		if world_props != null:
			world_props.wobble_mailbox()
		_sync_almanac_context()
		ui_root.open_almanac()
	elif k == "shop":
		if villagers.manager_only:
			CabinUi.open(self)
			return
	elif k == "vault_river" or k == "climb_cliff":
		var need_tk := "vault_pole" if k == "vault_river" else "ladder"
		if not _is_tool_equipped(need_tk):
			if ui_root != null:
				ui_root.show_toast("请先手持%s" % _tool_kind_name_zh(need_tk))
			return
		var dst: Vector2i = _last_context_target["target_cell"] as Vector2i
		if k == "vault_river" and player_controller != null:
			var amap_vc := _active_outdoor_map()
			if amap_vc != null and amap_vc.in_bounds(dst.x, dst.y):
				player_controller.start_river_vault(player_actor.current_anchor_pos, amap_vc.cell_center_world(dst.x, dst.y), false, true)
				return
		ValleyPocketUiTheme.play_sfx("confirm", self)
		var start := player_actor.current_anchor_pos
		teleport_player_to_cell(dst)
		var end := player_actor.current_anchor_pos
		player_actor.play_tool_action(k, end, {"start_pos": start, "end_pos": end})
	elif k == "cast_rod":
		var on_harbor_c := is_on_harbor()
		var dt = harbor_excursion.get_harbor_datetime() if on_harbor_c else clock.get_datetime()
		var hemi_c := HARBOR_HEMISPHERE_CONST if on_harbor_c else clock.hemisphere
		var wc_opt: Vector2i = _last_context_target.get("water_cell", Vector2i(-1, -1)) as Vector2i
		_play_world_foley("rod_cast")
		var cr := fishing.cast_rod(pc, fdir, _active_outdoor_map(), pockets, db, hemi_c, int(dt.get("month", 6)), int(dt.get("hour", 10)), is_currently_raining(), session.world_seed, wc_opt, Vector3.INF, Vector3.INF, true)
		if bool(cr.get("ok", false)):
			player_actor.set_fishing_motion_phase("casting", fishing.cast_bobber_pos)
			_play_world_foley("water_plop")
			if terrain_chunks != null:
				terrain_chunks.push_water_ripple(Vector2(fishing.cast_bobber_pos.x, fishing.cast_bobber_pos.z), 1.35)
			if is_multiplayer_active() and _harbor_net != null:
				var wg_c2 = _harbor_peers_script().world_to_grid(fishing.cast_bobber_pos)
				harbor_net.send_fish("cast", wg_c2.x, wg_c2.y)
	elif k == "reel_fish":
		var on_harbor_rf := is_on_harbor()
		var r_res := session.commit_op("player", "reel_fish", func() -> Dictionary:
			var main_outdoor := _is_main_island_outdoor()
			var can_box := main_outdoor and seasonal_events != null and seasonal_events.can_box_derby_catch("fish")
			var f_out := fishing.reel_in(pockets, db, critterpedia, nook_miles, clock.get_date_key_string(), session.world_seed, can_box)
			if not (mystery_tour != null and mystery_tour.is_active) and critterpedia != null and fishing.daily_spawn_day_key >= 0:
				critterpedia.daily_fish_spawn_day_key = fishing.daily_spawn_day_key
				critterpedia.daily_fish_spawn_count = fishing.daily_spawn_count
			# MV-16: First-time Critterpedia discovery is a memorable experience -> Life Diary (inside the tx!).
			if not on_harbor_rf:
				_record_first_catch_in_tx("fish", "首次钓到", f_out)
			if main_outdoor and bool(f_out.get("ok", false)) and seasonal_events != null and seasonal_events.is_derby_running_for("fish"):
				var f_iid := String(f_out.get("fish_id", ""))
				var f_var := String(f_out.get("variant", "normal"))
				var f_meta: Dictionary = f_out.get("fish_meta", {}) as Dictionary
				var f_price := int(f_out.get("sell_price", db.get_sell_price(f_iid, trees.native_fruit)))
				if can_box:
					var d_rec := seasonal_events.record_derby_catch("fish", f_iid, f_price, f_meta, f_var, db)
					if bool(d_rec.get("ok", false)):
						f_out["derby_boxed"] = true
						f_out["full_pocket"] = false
						f_out["kept_in_pocket"] = false
				else:
					# Derby box is already 40/40: catch stayed safely in pockets (or full_pocket=true), still count round points!
					seasonal_events.record_derby_overflow_catch("fish")
					f_out["derby_box_full_overflow"] = true
			if f_out.ok and on_harbor_rf and harbor_excursion != null:
				harbor_excursion.record_harbor_catch(String(f_out.get("fish_id", "")), String(f_out.get("name", "")), float(f_out.get("cm", 0.0)))
			elif f_out.ok and villagers.manager_only:
				hero_life.record_fish(self, f_out)
			return f_out
		)
		if bool(r_res.get("ok", false)):
			if is_home_multiplayer():
				home_visit.facts["钓鱼"] = true
			_play_world_foley("reel_splash")
			ValleyPocketUiTheme.play_sfx("success", self)
			var cpos_r: Vector3 = r_res.get("catch_pos", player_actor.current_anchor_pos) as Vector3
			player_actor.set_fishing_motion_phase("landed", cpos_r)
			if terrain_chunks != null:
				terrain_chunks.push_water_ripple(Vector2(cpos_r.x, cpos_r.z), 1.65)
			player_actor.show_pixel_bubble("sparkle", "", 2.0)
			player_actor.trigger_greet_hop()
			_sync_player_handheld_prop()
			if world_props != null:
				var cpos_f: Vector3 = r_res.get("catch_pos", player_actor.current_anchor_pos) as Vector3
				world_props.play_fish_catch_arc(String(r_res.get("fish_id", "")), cpos_f, player_actor.current_anchor_pos, String(r_res.get("variant", "normal")), r_res.get("fish_meta", {}) as Dictionary)
			var v_id := String(r_res.get("variant", "normal"))
			if v_id != "normal" and thumb_baker != null and thumb_baker.has_method("queue_bake_item"):
				thumb_baker.call("queue_bake_item", String(r_res.get("fish_id", "")), v_id)
			var v_badge := String(r_res.get("variant_label", "")) if bool(r_res.get("is_rare_variant", false)) else ""
			ui_root.hud.show_catch_card(
				String(r_res.get("fish_id", "")),
				String(r_res.get("name", "")),
				float(r_res.get("cm", 0.0)),
				String(r_res.get("catch_quip", "")),
				bool(r_res.get("is_new", false)),
				int(r_res.get("cast_streak", 1)),
				thumb_baker,
				bool(r_res.get("full_pocket", false)),
				v_badge,
				v_id
			)
			if bool(r_res.get("is_new", false)):
				var f_iid_m := String(r_res.get("fish_id", ""))
				if companion_moment != null:
					companion_moment.trigger_show_and_tell(self, "first_catch", {"item_id": f_iid_m, "slot_idx": _find_first_pocket_slot_of(f_iid_m)})
				if duo_micro_events != null:
					duo_micro_events.notify_discovery(self, "fish", cpos_r, f_iid_m)
			if is_multiplayer_active() and _harbor_net != null:
				var wg_r = _harbor_peers_script().world_to_grid(cpos_r)
				harbor_net.send_fish("catch", wg_r.x, wg_r.y, String(r_res.get("fish_id", "")), float(r_res.get("cm", 0.0)))
			push_tabletop_world_event("world_actor_action", {"action": "fish_catch"})
			ui_root.refresh_all_views()
		else:
			if bool(r_res.get("escaped", false)) and not (mystery_tour != null and mystery_tour.is_active) and critterpedia != null and fishing.daily_spawn_day_key >= 0:
				critterpedia.daily_fish_spawn_day_key = fishing.daily_spawn_day_key
				critterpedia.daily_fish_spawn_count = fishing.daily_spawn_count
			_play_world_foley("fish_escape" if r_res.get("escaped", false) else "water_plop")
			player_actor.set_fishing_motion_phase("escaped" if r_res.get("escaped", false) else "ended")
			if is_multiplayer_active() and _harbor_net != null:
				var wg_rc = _harbor_peers_script().world_to_grid(fishing.cast_bobber_pos)
				harbor_net.send_fish("cancel", wg_rc.x, wg_rc.y)
		if world_props != null:
			world_props.sync_living_critters_and_sky(fishing, bugs, null, player_actor)
	elif k == "swing_net":
		player_actor.play_tool_action(k)
		_play_world_foley("tool_whoosh")
		var fxz := Vector2(float(fdir.x), float(fdir.y))
		var b_res := session.commit_op("player", "catch_bug", func() -> Dictionary:
			var main_outdoor_b := _is_main_island_outdoor()
			var can_box_b := main_outdoor_b and seasonal_events != null and seasonal_events.can_box_derby_catch("bug")
			var b_out := bugs.swing_net(player_actor.current_anchor_pos, fxz, pockets, db, critterpedia, nook_miles, clock.get_date_key_string(), session.world_seed, can_box_b)
			# MV-16: First-time Critterpedia discovery is a memorable experience -> Life Diary (inside the tx!).
			_record_first_catch_in_tx("bug", "首次捕获", b_out)
			if main_outdoor_b and bool(b_out.get("ok", false)) and seasonal_events != null and seasonal_events.is_derby_running_for("bug"):
				var b_iid := String(b_out.get("bug_id", ""))
				var b_var := String(b_out.get("variant", "classic"))
				var b_meta: Dictionary = b_out.get("bug_meta", {"cm": float(b_out.get("cm", 5.0))}) as Dictionary
				var b_price := int(b_out.get("sell_price", db.get_sell_price(b_iid, trees.native_fruit)))
				if can_box_b:
					var d_rec := seasonal_events.record_derby_catch("bug", b_iid, b_price, b_meta, b_var, db)
					if bool(d_rec.get("ok", false)):
						b_out["derby_boxed"] = true
						b_out["full_pocket"] = false
						b_out["kept_in_pocket"] = false
				else:
					seasonal_events.record_derby_overflow_catch("bug")
					b_out["derby_box_full_overflow"] = true
				return b_out
			if main_outdoor_b and not bool(b_out.get("ok", false)) and seasonal_events != null and seasonal_events.is_cherry_blossom_active(clock):
				var p_out := seasonal_events.try_catch_petal_with_net(player_actor.current_anchor_pos, fxz, clock, pockets, nook_miles)
				if bool(p_out.get("ok", false)):
					p_out["caught_petal"] = true
					return p_out
			return b_out
		)
		if bool(b_res.get("caught_petal", false)):
			ValleyPocketUiTheme.play_sfx("success", self)
			player_actor.show_pixel_bubble("sparkle", "", 2.0)
			player_actor.trigger_greet_hop()
			ui_root.refresh_all_views()
		elif bool(b_res.get("ok", false)):
			if is_home_multiplayer():
				home_visit.facts["捕虫"] = true
				harbor_net.send_state({"reaction":"sparkle"})
			ValleyPocketUiTheme.play_sfx("success", self)
			player_actor.show_pixel_bubble("sparkle", "", 2.0)
			player_actor.trigger_greet_hop()
			_sync_player_handheld_prop()
			if world_props != null:
				var cpos_b: Vector3 = b_res.get("catch_pos", player_actor.current_anchor_pos) as Vector3
				world_props.play_bug_catch_arc(String(b_res.get("bug_id", "")), cpos_b, player_actor.current_anchor_pos)
			ui_root.hud.show_catch_card(
				String(b_res.get("bug_id", "")),
				String(b_res.get("name", "")),
				float(b_res.get("cm", 0.0)),
				String(b_res.get("catch_quip", "")),
				bool(b_res.get("is_new", false)),
				0,
				thumb_baker,
				bool(b_res.get("full_pocket", false))
			)
			if bool(b_res.get("is_new", false)):
				var b_iid_m := String(b_res.get("bug_id", ""))
				var b_pos_m: Vector3 = b_res.get("catch_pos", player_actor.current_anchor_pos) as Vector3
				if companion_moment != null:
					companion_moment.trigger_show_and_tell(self, "first_catch", {"item_id": b_iid_m, "slot_idx": _find_first_pocket_slot_of(b_iid_m)})
				if duo_micro_events != null:
					duo_micro_events.notify_discovery(self, "butterfly", b_pos_m, b_iid_m)
			ui_root.refresh_all_views()
		else:
			ValleyPocketUiTheme.play_sfx("press", self)
			if bool(b_res.get("provoked_tarantula", false)):
				player_actor.show_pixel_bubble("alert", "", 1.4)
	elif k == "pickup_bottle":
		var bpid := String(_last_context_target["pid"])
		var amap_b := _active_outdoor_map()
		var pre_b: Dictionary = amap_b.placements.get(bpid, {}) as Dictionary
		var bc_x := int(pre_b.get("cx", pc.x))
		var bc_z := int(pre_b.get("cz", pc.y))
		var bottle_wp := amap_b.cell_center_world(bc_x, bc_z) + Vector3(0.0, 0.14, 0.0)
		var pb := session.commit_op("player", "pickup_bottle", func() -> Dictionary:
			return sky_gifts.pickup_bottle(bpid, amap_b, pockets)
		)
		if bool(pb.get("ok", false)):
			play_actor_interaction(player_actor, "pickup_ground", bottle_wp, String(pb.get("item_id", "message_bottle")), "", "pickup")
			ValleyPocketUiTheme.play_sfx("confirm", self)
			world_props.sync_active_props(IsleTileMapScript.cell_to_acre(pc.x, pc.y), 1, true)
			ui_root.refresh_all_views()
		elif String(pb.get("reason", "")) == "pocket_full":
			ui_root.show_toast("口袋已满")
	elif k == "hit_rock":
		var rpid := String(_last_context_target["pid"])
		var cc: Vector2i = _last_context_target["cell"] as Vector2i
		var amap_r := _active_outdoor_map()
		var h_res := session.commit_op("player", "hit_rock", func() -> Dictionary:
			return rocks_dig.hit_rock(rpid, amap_r, pockets, stamina, trees, wallet, db, nook_miles, Time.get_ticks_msec(), session.world_seed)
		, "", {}, true)
		if bool(h_res.get("ok", false)) and not bool(h_res.get("expired", false)):
			player_actor.play_tool_action(k, amap_r.cell_center_world(cc.x, cc.y))
			_play_world_foley("wood_tap")
			var rock_w := amap_r.cell_center_world(cc.x, cc.y)
			if world_props != null:
				world_props.spawn_action_puff(rock_w + Vector3(0.0, 0.45, 0.0), "spark")
			var dc_r: Vector2i = h_res.get("drop_cell", Vector2i(-1, -1)) as Vector2i
			if bool(h_res.get("smashed", false)):
				ValleyPocketUiTheme.play_sfx("success", self)
				if dc_r.x >= 0 and world_props != null:
					world_props.spawn_drop_arc(rock_w + Vector3(0.0, 0.65, 0.0), amap_r.cell_center_world(dc_r.x, dc_r.y) + Vector3(0.0, 0.2, 0.0), String(h_res.get("item_id", "stone")))
				if amap_r == tile_map and tile_nav != null:
					var r_ac := IsleTileMapScript.cell_to_acre(cc.x, cc.y)
					tile_nav.patch_acre(r_ac.x, r_ac.y)
					if sea_field != null:
						sea_field.rebuild(tile_map, tile_nav)
				_sync_player_handheld_prop()
				_sync_world_visual_hooks()
			else:
				_apply_rock_knockback(cc)
				if dc_r.x >= 0 and world_props != null:
					var drop_iid := "bells_bag_1000" if bool(h_res.get("is_money_rock", false)) else String(h_res.get("item_id", "stone"))
					world_props.spawn_drop_arc(rock_w + Vector3(0.0, 0.75, 0.0), amap_r.cell_center_world(dc_r.x, dc_r.y) + Vector3(0.0, 0.2, 0.0), drop_iid)
				if bool(h_res.get("is_money_rock", false)):
					ValleyPocketUiTheme.play_sfx("confirm", self)
				_sync_player_handheld_prop()
			world_props.sync_active_props(IsleTileMapScript.cell_to_acre(cc.x, cc.y), 1, true)
			ui_root.refresh_all_views()
		else:
			ValleyPocketUiTheme.play_sfx("deny", self)
			var h_reason := String(h_res.get("reason", ""))
			if h_reason == "need_shovel":
				ui_root.show_toast("请先手持铲子")
			elif h_reason == "rock_exhausted" or h_reason == "combo_window_expired" or bool(h_res.get("expired", false)):
				ui_root.show_toast("这块石头今天已经敲完了")
			elif h_reason == "surrounding_blocked":
				ui_root.show_toast("石头周围没有空位")
			elif h_reason == "wallet_and_abd_full":
				ui_root.show_toast("钱包和存款已满")
			_update_context_prompt(pc)
			ui_root.refresh_all_views()
	elif k == "break_rock":
		var br_pid := String(_last_context_target["pid"])
		var cc_br: Vector2i = _last_context_target["cell"] as Vector2i
		var amap_br := _active_outdoor_map()
		var br_res := session.commit_op("player", "break_rock", func() -> Dictionary:
			return rocks_dig.break_rock(br_pid, amap_br, pockets, stamina, trees, db, nook_miles)
		, "", {}, true)
		if bool(br_res.get("ok", false)):
			var rock_w_br := amap_br.cell_center_world(cc_br.x, cc_br.y)
			player_actor.play_tool_action("hit_rock", rock_w_br)
			_play_world_foley("wood_tap")
			ValleyPocketUiTheme.play_sfx("success", self)
			if world_props != null:
				world_props.spawn_action_puff(rock_w_br + Vector3(0.0, 0.45, 0.0), "spark")
				world_props.spawn_action_puff(rock_w_br + Vector3(0.0, 0.25, 0.0), "dirt")
				var dc_br: Vector2i = br_res.get("drop_cell", Vector2i(-1, -1)) as Vector2i
				if dc_br.x >= 0:
					world_props.spawn_drop_arc(rock_w_br + Vector3(0.0, 0.65, 0.0), amap_br.cell_center_world(dc_br.x, dc_br.y) + Vector3(0.0, 0.2, 0.0), String(br_res.get("item_id", "stone")))
			if amap_br == tile_map and tile_nav != null:
				var br_ac := IsleTileMapScript.cell_to_acre(cc_br.x, cc_br.y)
				tile_nav.patch_acre(br_ac.x, br_ac.y)
				if sea_field != null:
					sea_field.rebuild(tile_map, tile_nav)
			_sync_player_handheld_prop()
			world_props.sync_active_props(IsleTileMapScript.cell_to_acre(cc_br.x, cc_br.y), 1, true)
			_sync_world_visual_hooks()
			ui_root.refresh_all_views()
		else:
			ValleyPocketUiTheme.play_sfx("deny", self)
			if String(br_res.get("reason", "")) == "need_shovel":
				ui_root.show_toast("请先手持铲子")
			_update_context_prompt(pc)
			ui_root.refresh_all_views()
	elif k == "shovel_cell":
		var cc: Vector2i = _last_context_target["cell"] as Vector2i
		var amap_sh := _active_outdoor_map()
		if is_on_harbor() or (amap_sh != null and amap_sh.is_harbor_bay()):
			if ui_root != null:
				ui_root.show_toast("公共海港景观不可挖掘或破坏")
			return
		var on_tour_sh := (mystery_tour != null and mystery_tour.is_active)
		var cur_s_sh := clock.get_season_id() if clock != null else "summer"
		var tour_clr_override: Variant = mystery_tour.tour_cleared_ambient_flora if on_tour_sh else null
		player_actor.play_tool_action(k, amap_sh.cell_center_world(cc.x, cc.y))
		var sh_res := session.commit_op("player", "shovel_interact", func() -> Dictionary:
			return rocks_dig.shovel_interact(cc, amap_sh, pockets, stamina, wallet, db, nook_miles, gyroids, cur_s_sh, tour_clr_override)
		, "", {}, true)
		if bool(sh_res.get("ok", false)):
			var sh_act := String(sh_res.get("action", ""))
			if sh_act == "cleared_ambient_flora":
				if on_tour_sh and mystery_tour != null:
					mystery_tour.tour_ambient_flora_revision += 1
				_sync_world_props_ambient_flora_state()
				_play_world_foley("tree_rustle")
				ValleyPocketUiTheme.play_sfx("confirm", self)
			else:
				_play_world_foley("wood_tap")
			if world_props != null:
				world_props.spawn_action_puff(amap_sh.cell_center_world(cc.x, cc.y), "dirt")
			if sh_act == "dug_gyroid":
				ValleyPocketUiTheme.play_sfx("success", self)
				var g_iid := String(sh_res.get("item_id", ""))
				var g_var := String(sh_res.get("variant", ""))
				if thumb_baker != null and thumb_baker.has_method("queue_bake_item"):
					thumb_baker.call("queue_bake_item", g_iid, g_var)
			if amap_sh == tile_map and tile_nav != null:
				var sh_ac := IsleTileMapScript.cell_to_acre(cc.x, cc.y)
				tile_nav.patch_acre(sh_ac.x, sh_ac.y)
				if sea_field != null:
					sea_field.rebuild(tile_map, tile_nav)
			world_props.sync_active_props(IsleTileMapScript.cell_to_acre(cc.x, cc.y), 1, true)
			ui_root.refresh_all_views()
		elif String(sh_res.get("reason", "")) == "pocket_full":
			ui_root.show_toast("口袋已满")
	elif k == "chop_tree":
		var tpid := String(_last_context_target["pid"])
		var cc: Vector2i = _last_context_target["cell"] as Vector2i
		var amap_ch := _active_outdoor_map()
		if is_on_harbor() or (amap_ch != null and amap_ch.is_harbor_bay()) or (amap_ch != null and _is_harbor_builtin_placement(amap_ch.placements.get(tpid, {}) as Dictionary)):
			if ui_root != null:
				ui_root.show_toast("公共海港树木不可采伐")
			return
		player_actor.play_tool_action(k, amap_ch.cell_center_world(cc.x, cc.y))
		var ch_res := session.commit_op("player", "chop_tree", func() -> Dictionary:
			return rocks_dig.chop_tree(tpid, amap_ch, pockets, trees, db, nook_miles, session.world_seed, clock.get_current_day_key())
		, "", {}, true)
		if bool(ch_res.get("ok", false)):
			_play_world_foley("wood_tap")
			var tw_p := amap_ch.cell_center_world(cc.x, cc.y)
			var felled_now := bool(ch_res.get("felled", false))
			if felled_now:
				_play_world_foley("tree_rustle")
				if trees != null:
					trees.tree_shake_counts.erase(tpid)
				if world_props != null:
					world_props.play_tree_fall(tpid, _compute_tree_fall_dir_xz(tw_p))
			else:
				world_props.play_tree_shake(tpid)
			world_props.spawn_action_puff(tw_p + Vector3(0.0, 0.65, 0.0), "wood")
			var w_iid := String(ch_res.get("wood_id", ""))
			var w_list: Array = []
			if not w_iid.is_empty():
				w_list.append({"item_id": w_iid, "cell": ch_res.get("drop_cell", Vector2i(-1, -1))})
			_spawn_tree_drop_arcs(amap_ch, tw_p, w_list, ch_res.get("dropped_fruits", []) as Array)
			_sync_player_handheld_prop()
			world_props.sync_active_props(IsleTileMapScript.cell_to_acre(cc.x, cc.y), 1, true)
			if felled_now:
				_sync_world_visual_hooks()
			ui_root.refresh_all_views()
		elif ch_res.get("reason") == "surrounding_blocked":
			ui_root.show_toast("树周围没有足够的空地，请先拾取掉落物")
	elif k == "fell_tree":
		var tpid_f := String(_last_context_target["pid"])
		var cc_f: Vector2i = _last_context_target["cell"] as Vector2i
		var amap_f := _active_outdoor_map()
		if is_on_harbor() or (amap_f != null and amap_f.is_harbor_bay()) or (amap_f != null and _is_harbor_builtin_placement(amap_f.placements.get(tpid_f, {}) as Dictionary)):
			if ui_root != null:
				ui_root.show_toast("公共海港树木不可砍伐")
			return
		_start_fell_tree_sequence(tpid_f, cc_f, amap_f)
	elif k == "chop_stump":
		var spid_c := String(_last_context_target["pid"])
		var cc_s: Vector2i = _last_context_target["cell"] as Vector2i
		var amap_cs := _active_outdoor_map()
		if is_on_harbor() or (amap_cs != null and amap_cs.is_harbor_bay()):
			if ui_root != null:
				ui_root.show_toast("公共海港景观不可破坏")
			return
		player_actor.play_tool_action(k, amap_cs.cell_center_world(cc_s.x, cc_s.y))
		var cs_res := session.commit_op("player", "chop_stump", func() -> Dictionary:
			return rocks_dig.chop_stump(spid_c, amap_cs, pockets, trees, db, nook_miles, session.world_seed)
		, "", {}, true)
		if bool(cs_res.get("ok", false)):
			_play_world_foley("wood_tap")
			ValleyPocketUiTheme.play_sfx("confirm", self)
			var sw_p := amap_cs.cell_center_world(cc_s.x, cc_s.y)
			world_props.spawn_action_puff(sw_p + Vector3(0.0, 0.35, 0.0), "wood")
			var sw_iid := String(cs_res.get("wood_id", ""))
			if not sw_iid.is_empty():
				var sd_cell: Vector2i = cs_res.get("drop_cell", Vector2i(-1, -1)) as Vector2i
				var sdrop_to := amap_cs.cell_center_world(sd_cell.x, sd_cell.y) + Vector3(0.0, 0.25, 0.0) if sd_cell.x >= 0 else (sw_p + Vector3(0.0, 0.25, 0.0))
				world_props.spawn_drop_arc(sw_p + Vector3(0.0, 0.55, 0.0), sdrop_to, sw_iid)
			if amap_cs == tile_map and tile_nav != null:
				var cs_ac := IsleTileMapScript.cell_to_acre(cc_s.x, cc_s.y)
				tile_nav.patch_acre(cs_ac.x, cs_ac.y)
				if sea_field != null:
					sea_field.rebuild(tile_map, tile_nav)
			_sync_player_handheld_prop()
			world_props.sync_active_props(IsleTileMapScript.cell_to_acre(cc_s.x, cc_s.y), 1, true)
			_sync_world_visual_hooks()
			ui_root.refresh_all_views()
	elif k == "shake_money_tree":
		var mpid := String(_last_context_target["pid"])
		var cc: Vector2i = _last_context_target["cell"] as Vector2i
		var amap_mt := _active_outdoor_map()
		var mt_wp := amap_mt.cell_center_world(cc.x, cc.y)
		var mr := session.commit_op("player", "shake_money_tree", func() -> Dictionary:
			return rocks_dig.shake_money_tree(mpid, amap_mt, wallet)
		)
		if bool(mr.get("ok", false)):
			_play_world_foley("tree_rustle")
			play_actor_interaction(player_actor, "shake_tree", mt_wp)
			if player_actor != null:
				var cat_mt: ValleyCatalog = game.get("catalog") as ValleyCatalog if game != null else (world_props.catalog if world_props != null else null)
				player_actor.play_item_transfer_arc("bells_bag_1000", mt_wp + Vector3(0.0, 1.85, 0.0), player_actor.current_anchor_pos, "pickup", {"db": db, "catalog": cat_mt, "delay": 0.22})
			if world_props != null:
				world_props.play_tree_shake(mpid)
			ValleyPocketUiTheme.play_sfx("success", self)
			world_props.sync_active_props(IsleTileMapScript.cell_to_acre(cc.x, cc.y), 1, true)
			ui_root.refresh_all_views()
	elif k == "pickup":
		var cc: Vector2i = _last_context_target["cell"] as Vector2i
		var amap_pk := _active_outdoor_map()
		var pre_gp: Dictionary = amap_pk.get_ground_placement_at(cc.x, cc.y) if amap_pk != null else {}
		if is_on_harbor() or (amap_pk != null and amap_pk.is_harbor_bay()) or _is_harbor_builtin_placement(pre_gp):
			return
		var pre_gkind := String(pre_gp.get("kind", ""))
		var pre_var := String(pre_gp.get("variant", ""))
		var pk_wp := (amap_pk.cell_center_world(cc.x, cc.y) if amap_pk != null else tile_map.cell_center_world(cc.x, cc.y)) + Vector3(0.0, 0.14, 0.0)
		var res := session.commit_op("player", "pickup_item", func() -> Dictionary:
			var pickup := trees.pickup_at(cc.x, cc.y)
			if pickup.ok and villagers.manager_only and pickup.get("item_id", "") != "":
				hero_life.record_harvest(self, pickup.item_id, pickup.get("qty", 1), "拾取")
			return pickup
		, "", {}, true)
		if bool(res.get("ok", false)):
			var pk_iid := String(res.get("item_id", ""))
			var is_pluck := (pk_iid == "weed" or pk_iid.begins_with("flower_") or pre_gkind in ["weed", "flower"])
			play_actor_interaction(player_actor, "pluck_harvest" if is_pluck else "pickup_ground", pk_wp, pk_iid, pre_var, "pickup")
			if pk_iid == "weed" or pk_iid.begins_with("flower_") or pk_iid.begins_with("fruit_") or pk_iid.begins_with("shell_") or pk_iid == "tree_branch":
				_play_harvest_pluck_combo()
			ValleyPocketUiTheme.play_sfx("confirm", self)
			world_props.sync_active_props(IsleTileMapScript.cell_to_acre(cc.x, cc.y), 1, true)
			ui_root.refresh_all_views()
		elif String(res.get("reason", "")) == "pocket_full":
			ui_root.show_toast("口袋已满")
	elif k == "tree":
		var cc: Vector2i = _last_context_target["cell"] as Vector2i
		var amap_tr := _active_outdoor_map()
		if is_on_harbor() or (amap_tr != null and amap_tr.is_harbor_bay()):
			if ui_root != null:
				ui_root.show_toast("公共海港树木仅可观赏")
			return
		var tr_wp := amap_tr.cell_center_world(cc.x, cc.y) if amap_tr != null else tile_map.cell_center_world(cc.x, cc.y)
		var res := session.commit_op("player", "shake_tree", func() -> Dictionary:
			return trees.shake_tree_at(cc.x, cc.y, clock.get_current_day_key(), session.world_seed)
		, "", {}, true)
		if bool(res.get("ok", false)):
			play_actor_interaction(player_actor, "shake_tree", tr_wp)
			_play_world_foley("tree_rustle")
			world_props.play_tree_shake(String(res.get("tree_id", "")))
			var out := String(res.get("outcome", "rustle"))
			var tw_s := tr_wp
			if out == "fruit":
				_play_world_foley("apple_drop")
			if out in ["fruit", "bells", "branch", "forage", "furniture"]:
				var drop_id := String(res.get("fruit_id", "fruit_apple")) if out == "fruit" else ("bells_bag_1000" if out == "bells" else ("tree_branch" if out == "branch" else String(res.get("item_id", "tree_branch"))))
				world_props.spawn_drop_arc(tw_s + Vector3(0.0, 2.2, 0.0), tw_s + Vector3(0.95, 0.25, 0.75), drop_id)
			match out:
				"wasp":
					world_props.spawn_drop_arc(tw_s + Vector3(0.0, 2.2, 0.0), tw_s + Vector3(0.75, 0.2, 0.75), "wasp_nest")
					if bugs != null and player_actor != null:
						bugs.spawn_wasp_swarm(tw_s, player_actor.current_anchor_pos)
						if player_controller != null:
							player_controller.face_world_point(tw_s)
						player_actor.show_pixel_bubble("alert", "", 1.8)
					ValleyPocketUiTheme.play_sfx("deny", self)
				"blocked_drop": ui_root.show_toast("树下没有空位")
				"wallet_full": ui_root.show_toast("钱包已满")
			world_props.sync_active_props(IsleTileMapScript.cell_to_acre(cc.x, cc.y), 1, true)
			ui_root.refresh_all_views()
		else:
			ValleyPocketUiTheme.play_sfx("deny", self)


func _seed_movable_plaza_props(tm: IsleTileMapScript) -> void:
	## Seeds the Plaza's starter functional & decorative objects as REAL movable/stowable furniture placements
	## so the player can freely pick them up into Pockets and rearrange the Plaza or move them anywhere!
	if tm == null or tm.landmarks.is_empty():
		return
	tm.landmarks["plaza_props_movable"] = true
	tm.landmarks["plaza_props_seeded"] = true
	var po := tm.get_plaza_origin()
	var specs: Array[Dictionary] = [
		{"id": "plaza_bush_l", "item_id": "furn_hydrangea_bush", "cx": po.x - 1, "cz": po.y, "w": 1, "h": 1, "rot": 0, "var": "pink_hydrangea"},
		{"id": "plaza_terminal", "item_id": "furn_nook_terminal", "cx": po.x, "cz": po.y, "w": 1, "h": 1, "rot": 0, "var": ""},
		{"id": "plaza_bulletin", "item_id": "furn_bulletin_board", "cx": po.x + 1, "cz": po.y, "w": 1, "h": 1, "rot": 0, "var": ""},
		{"id": "plaza_flagpole", "item_id": "furn_island_flagpole", "cx": po.x + 4, "cz": po.y, "w": 1, "h": 1, "rot": 0, "var": ""},
		{"id": "plaza_lamp_r", "item_id": "furn_wood_streetlamp", "cx": po.x + 5, "cz": po.y, "w": 1, "h": 1, "rot": 180, "var": ""},
		{"id": "plaza_bush_r", "item_id": "furn_hydrangea_bush", "cx": po.x + 6, "cz": po.y, "w": 1, "h": 1, "rot": 0, "var": "lavender_hydrangea"},
		{"id": "plaza_lamp_l", "item_id": "furn_wood_streetlamp", "cx": po.x, "cz": po.y + 2, "w": 1, "h": 1, "rot": 0, "var": ""},
		{"id": "plaza_workbench", "item_id": "furn_diy_workbench", "cx": po.x + 4, "cz": po.y + 2, "w": 2, "h": 1, "rot": 0, "var": ""},
		{"id": "plaza_campfire", "item_id": "furn_campfire", "cx": po.x, "cz": po.y + 4, "w": 1, "h": 1, "rot": 0, "var": ""},
		{"id": "plaza_flowerpots", "item_id": "furn_plaza_flowerpots", "cx": po.x + 1, "cz": po.y + 4, "w": 1, "h": 1, "rot": 0, "var": ""},
		{"id": "plaza_bench", "item_id": "furn_garden_bench", "cx": po.x + 4, "cz": po.y + 4, "w": 2, "h": 1, "rot": 0, "var": "sage_bench"},
	]
	for sp in specs:
		var pid := String(sp["id"])
		if tm.placements.has(pid):
			continue
		var cx := int(sp["cx"])
		var cz := int(sp["cz"])
		var w := int(sp["w"])
		var h := int(sp["h"])
		var free_ok := true
		for dz in range(h):
			for dx in range(w):
				if not tm.in_bounds(cx + dx, cz + dz) or not tm.get_any_placement_at(cx + dx, cz + dz).is_empty():
					free_ok = false
					break
			if not free_ok:
				break
		if not free_ok:
			continue
		tm.add_placement({
			"id": pid,
			"kind": "furniture",
			"item_id": String(sp["item_id"]),
			"cx": cx,
			"cz": cz,
			"w": w,
			"h": h,
			"rot": int(sp["rot"]),
			"blocking": true,
			"variant": String(sp["var"]),
			"meta": {},
		})


func _on_checkin_completed(p_name: String, preset_id: String, hemi: String, layout_idx: int) -> void:
	if onboarding.phase != IsleOnboardingScript.PHASE_CHECKIN:
		ui_root.show_toast("当前阶段无法重复登记")
		return
	if not ValleyResidentActor.prepare_tool_motion():
		ui_root.show_toast("居民动作加载失败，无法完成登记")
		return
	layout_idx = clampi(layout_idx, 0, 5)
	var _prev_terrain_ok := (terrain_chunks != null and not terrain_chunks._chunks.is_empty() and tile_map != null and world_props != null)
	var _prev_ground_arr: PackedByteArray = tile_map.ground_arr.duplicate() if _prev_terrain_ok else PackedByteArray()
	var _prev_height_arr: PackedByteArray = tile_map.height_arr.duplicate() if _prev_terrain_ok else PackedByteArray()
	var _prev_path_arr: PackedByteArray = tile_map.path_arr.duplicate() if _prev_terrain_ok else PackedByteArray()
	var _prev_chamfer_arr: PackedByteArray = tile_map.chamfer_arr.duplicate() if _prev_terrain_ok else PackedByteArray()
	var _prev_ramps: Dictionary = tile_map.ramps.duplicate(true) if _prev_terrain_ok else {}
	var _prev_bridges: Dictionary = tile_map.bridges.duplicate(true) if _prev_terrain_ok else {}
	var _prev_lake: bool = tile_map.is_lake() if _prev_terrain_ok else false
	var _prev_season: String = terrain_chunks.current_season_id if _prev_terrain_ok else ""
	var _prev_snow: float = terrain_chunks.current_snow_cover if _prev_terrain_ok else -1.0
	var _prev_sakura: bool = bool(world_props._m8_sakura_tinted) if _prev_terrain_ok else false
	var fruit_pool := db.get_native_fruit_candidates()
	var rng := IsleRngScript.for_stream(session.world_seed, "native_fruit", layout_idx)
	var nat_fruit := fruit_pool[rng.randi_range(0, fruit_pool.size() - 1)] if not fruit_pool.is_empty() else "fruit_apple"
	var res := session.commit_op("player", "complete_checkin", func() -> Dictionary:
		if onboarding.phase != IsleOnboardingScript.PHASE_CHECKIN:
			return {"ok": false, "reason": "not_in_checkin"}
		clock.initialize_fresh(hemi, clock.sim_now_utc_override)
		var lake: bool = ui_root != null and ui_root.has_modal_built("onboarding_ui") and bool(ui_root.onboarding_ui.chosen_lake)
		var custom_isl_name: String = String(ui_root.onboarding_ui.get_chosen_island_name(lake, layout_idx)) if (ui_root != null and ui_root.has_modal_built("onboarding_ui")) else (IsleIslandGenScript.LAKE_NAMES[layout_idx] if lake else "MaiValley")
		var ob = ui_root.onboarding_ui if ui_root != null and ui_root.has_modal_built("onboarding_ui") else null
		if ob == null or not ob.apply_candidate(tile_map, session.world_seed, lake, layout_idx, hemi, custom_isl_name):
			if ob != null and ob.step == ob.LAST_CHECKIN_STEP:
				return {"ok": false, "reason": "checkin_candidate_not_ready"}
			# Scripted check-ins can choose a layout without visiting the map page.
			IsleIslandGenScript.generate_island(tile_map, session.world_seed, layout_idx, hemi, custom_isl_name, lake, ob.gen_params if ob != null else {})
		Infra.backfill(tile_map, db)
		tile_map.landmarks["open_plaza_center"] = true
		_seed_movable_plaza_props(tile_map)
		trees.native_fruit = nat_fruit
		trees.daily_secret_day = -1
		nook_miles.stats.clear()
		nook_miles.plus_day_key = -1
		_tag_fruit_trees(nat_fruit)
		var dk := clock.get_current_day_key()
		var ev_init := {"local_sec": clock.get_local_unix_sec(), "current_day_key": dk, "delta_days": 0, "sim_day_keys": [dk], "skipped_excess_days": 0, "rolled_back": false}
		IsleDayRolloverScript.apply_rollover_days(clock, tile_map, trees, nook_miles, db, session.world_seed, ev_init, rocks_dig, sky_gifts, diy, _m3_bundle())
		var bm: int = int(ui_root.onboarding_ui.chosen_birth_month) if (ui_root != null and ui_root.has_modal_built("onboarding_ui")) else 5
		var bd: int = int(ui_root.onboarding_ui.chosen_birth_day) if (ui_root != null and ui_root.has_modal_built("onboarding_ui")) else 1
		var c_rec: Dictionary = ui_root.onboarding_ui.custom_player_recipe if (ui_root != null and ui_root.has_modal_built("onboarding_ui")) else {}
		var p_preset_id := IsleOnboardingScript.DEFAULT_PARTNER_PRESET_ID
		var p_partner_rec: Dictionary = {}
		var p_partner_name := ""
		if ui_root != null and ui_root.has_modal_built("onboarding_ui"):
			p_preset_id = IsleOnboardingScript.normalize_partner_preset_id(ui_root.onboarding_ui.chosen_partner_preset)
			p_partner_rec = ui_root.onboarding_ui.get_chosen_partner_recipe()
			p_partner_name = String(ui_root.onboarding_ui.chosen_partner_name).strip_edges()
		if p_partner_rec.is_empty():
			p_partner_rec = IsleOnboardingScript.get_partner_preset_recipe(p_preset_id)
		if p_partner_name.is_empty():
			p_partner_name = IsleOnboardingScript.DEFAULT_PARTNER_NAME
		villagers.manager_only = true
		villagers.partner_preset = p_preset_id
		villagers.manager_recipe = p_partner_rec.duplicate(true)
		villagers.manager_name = p_partner_name.left(12)
		villagers.cabin.open_for_business(dk, lake)
		villagers.cabin.sync_biome(lake)
		onboarding.island_name = tile_map.island_name
		villagers.ensure_m4_bootstrap(db, tile_map)
		if not villagers.validate_state(clock, tile_map).is_empty():
			return {"ok": false, "reason": "manager_house_unavailable"}
		var chk_access := IsleClosetScript.full_catalog_access(db) if is_free_wardrobe_enabled() else {}
		var chk_res := onboarding.complete_checkin(p_name, preset_id, hemi, layout_idx, clock.get_date_key_string(), nat_fruit, bm, bd, c_rec, p_preset_id, chk_access)
		if bool(chk_res.get("ok", false)) and is_free_wardrobe_enabled() and not onboarding.player_recipe.is_empty():
			closet.bootstrap_from_recipe(onboarding.player_recipe, true)
		return chk_res
	)
	if not bool(res.get("ok", false)):
		if res.get("reason") == "not_owned":
			ui_root.show_toast("请换上初始衣物再登记")
		else:
			ui_root.show_toast("存档保存失败，请检查存档状态后重试")
		return
	IsleSaveScript.sync_web_idbfs("complete_checkin")
	if villagers.manager_only and not villagers.manager_name.is_empty() and db.npcs.has(IsleVillagersScript.MANAGER_ID):
		db.npcs[IsleVillagersScript.MANAGER_ID]["name"] = villagers.manager_name
	_sync_nook_miles_context(true)
	_last_miles_claimable_n = nook_miles.count_claimable_total() if nook_miles != null else 0
	_checkin_vista_active = false
	_checkin_saved_cam.clear()
	_last_vista_frame_sig = ""
	_last_checkin_hemi_preview_sig = ""
	ui_root.onboarding_ui.close_ui()
	ui_root.set_pocket_allow_lock(true)
	tile_nav.setup(tile_map)
	sea_field.rebuild(tile_map, tile_nav)
	var fin_vis := _resolve_visual_season_state()
	var fin_season := String(fin_vis["season_id"])
	var fin_snow := float(fin_vis["snow_cover"])
	var fin_sakura := bool(fin_vis["sakura_tinted"])
	var terrain_reusable := (
		_prev_terrain_ok
		and tile_map.is_lake() == _prev_lake
		and fin_season == _prev_season
		and is_equal_approx(fin_snow, _prev_snow)
		and fin_sakura == _prev_sakura
		and tile_map.ground_arr == _prev_ground_arr
		and tile_map.height_arr == _prev_height_arr
		and tile_map.path_arr == _prev_path_arr
		and tile_map.chamfer_arr == _prev_chamfer_arr
		and tile_map.ramps == _prev_ramps
		and tile_map.bridges == _prev_bridges
	)
	if terrain_reusable:
		terrain_chunks.rebind_unchanged_map_epoch()
	else:
		terrain_chunks.clear_all_chunks()
		world_props.clear_dynamic_props()
	world_props.set_season_state(fin_season, fin_sakura, false)
	_apply_season_visuals()
	if not terrain_reusable:
		terrain_chunks.sync_grid_data_texture()
	var spawn_c := _get_initial_spawn_cell()
	var acre := IsleTileMapScript.cell_to_acre(spawn_c.x, spawn_c.y)
	var rad_r := _get_stream_radius()
	terrain_chunks.set_active_window(acre, rad_r, not terrain_reusable)
	_sync_world_props_ambient_flora_state()
	world_props.rebuild_landmarks(onboarding, town_hall, villagers)
	_sync_main_island_npcs()
	world_props.set_camera_view_acre(acre, rad_r, true)
	world_props.sync_m5_world_effects(diving, designs, ugc_registry)
	# Apply the player's newly selected appearance preset immediately!
	_apply_player_preset(onboarding.player_preset, tile_map.cell_center_world(spawn_c.x, spawn_c.y))
	if player_actor != null:
		player_actor.visible = true
	if camera_rig != null:
		camera_rig.set_zoom_target(IsleCameraRigScript.DEFAULT_OUTDOOR_ZOOM_REF, true)
		camera_rig.set_peek_yaw_immediate(0.0)
		camera_rig.clear_outdoor_bounds()
	if _maibot_companion != null and is_instance_valid(_maibot_companion):
		_maibot_companion._seed_life_serial_cursor()
		_maibot_companion._sync_gateway_permissions()
	var rad_after := _get_stream_radius()
	if rad_after != rad_r:
		terrain_chunks.set_active_window(acre, rad_after, not terrain_reusable)
		world_props.set_camera_view_acre(acre, rad_after, true)
	teleport_player_to_cell(spawn_c)
	camera_rig.set_follow_actor(true)
	ui_root.refresh_all_views()
	_trigger_arrival_greeting()


func _apply_player_preset(preset_id: String, pos: Vector3) -> void:
	if player_actor == null or _world_root == null:
		return
	var cat: ValleyCatalog = game.get("catalog") as ValleyCatalog if game != null else null
	var loader: ValleySceneLoader = game.get("scene_loader") as ValleySceneLoader if game != null else null
	if _indoor_seated or _outdoor_seated:
		_stand_up_if_seated()
		pos = player_actor.current_anchor_pos
	var old_actor := player_actor
	player_actor = _spawn_player_avatar(pos, cat, loader, preset_id)
	if camera_rig != null:
		camera_rig.target_actor = player_actor
		camera_rig.snap_immediate(pos)
	if player_controller != null:
		player_controller.actor = player_actor
		player_actor.begin_driven_control()
	if _interior_stage != null:
		_interior_stage.player_actor = player_actor
	if ui_root != null:
		ui_root.set_player_actor_ref(player_actor)
	if autonomy != null:
		autonomy.bind_world_context(tile_nav, player_actor, db, cat)
	_sync_player_portraits_to_ui()
	_sync_player_handheld_prop()
	if old_actor != null and is_instance_valid(old_actor):
		old_actor.queue_free()


func _trigger_arrival_greeting() -> void:
	if villagers.manager_only:
		var host := world_props.get_npc_actor(IsleVillagersScript.MANAGER_ID)
		if host != null and player_actor != null:
			host.face_towards_world_pos(player_actor.current_anchor_pos)
			player_actor.face_towards_world_pos(host.current_anchor_pos)
		ui_root.open_dialogue([
			{"speaker_id": IsleVillagersScript.MANAGER_ID, "text": ManagerLines.ARRIVAL},
			{"speaker_id": IsleVillagersScript.MANAGER_ID, "text": ManagerLines.ARRIVAL_GUIDE},
		], _finish_manager_arrival)
		return
	ui_root.open_dialogue([
		{"speaker_id": "steward_mai", "text": "欢迎登上这座崭新的无人海岛，%s！我是负责岛屿移居事务的麦叔。" % onboarding.player_name},
		{"speaker_id": "twin_lizi", "text": "栗子和松果已经把服务处帐篷搭在中央红砖广场啦，往前走就能看到大家！"},
		{"speaker_id": "steward_mai", "text": "先到广场和我汇合吧，我把露营帐篷包交给你，挑块心仪的草坪安顿下来。"},
	])


func _finish_manager_arrival(_choice: String) -> void:
	if not villagers.manager_only or onboarding.phase != IsleOnboardingScript.PHASE_LANDED_DOCK:
		return
	var res := session.commit_op("player", "accept_arrival_supplies", func() -> Dictionary:
		var received := onboarding.accept_arrival_supplies(pockets, villagers.cabin_pending)
		if not bool(received.get("ok", false)):
			return received
		IsleDayRolloverScript.ensure_m5_bootstrap(clock, db, session.world_seed, _m3_bundle(), tile_map, _get_player_base_recipe())
		IsleDayRolloverScript.ensure_m6_bootstrap(db, _m3_bundle(), tile_map)
		IsleDayRolloverScript.ensure_m7_bootstrap(clock, db, _m3_bundle(), tile_map, get_player_cell())
		# The editor belongs to the homestead. Individual construction tools still need permits.
		island_eval.island_designer_unlocked = true
		onboarding.unlock_app("designer")
		return received
	)
	if not bool(res.get("ok", false)):
		ui_root.show_toast("口袋需要四个空位" if res.get("reason") == "pocket_full" else "未能保存，找搭档重新领取")
		return
	tile_nav.setup(tile_map)
	_sync_main_island_npcs()
	if autonomy != null and clock != null:
		var dt_arr := clock.get_datetime()
		if villagers.cabin_pending:
			autonomy.walk_partner_to_plaza(IsleVillagersScript.MANAGER_ID, tile_map, tile_nav, world_props, clock.get_current_day_key(), int(dt_arr.get("hour", 10)))
		else:
			autonomy.send_to_cabin(IsleVillagersScript.MANAGER_ID, villagers, tile_map, tile_nav, world_props, clock.get_current_day_key(), int(dt_arr.get("hour", 10)))
	world_props.sync_m5_world_effects(diving, designs)
	_sync_nook_miles_context(false)
	_last_miles_claimable_n = nook_miles.count_claimable_total() if nook_miles != null else 0
	ui_root.refresh_all_views()


func _open_profiles() -> void:
	var choices: Array[Dictionary] = [
		{"id": "clover", "label": "主角档案"},
		{"id": "starter_uchi", "label": "搭档档案"},
		{"id": "hero", "label": "主角 · 梳妆造型"},
	]
	if is_free_wardrobe_enabled():
		choices.append({"id": "free_tailor", "label": "主角 · 全服饰换装"})
	choices.append({"id": "manager", "label": "搭档 · 角色自定义"})
	ui_root.open_dialogue([{"speaker_id": "", "speaker_name": "角色", "text": "角色档案与外形", "choices": choices}], func(cid: String) -> void:
		if cid == "free_tailor":
			open_home_wardrobe()
		elif cid in ["hero", "manager"]:
			_on_studio_open_requested(cid)
		elif cid in ["clover", IsleVillagersScript.MANAGER_ID]:
			var doc := villagers.document(cid)
			var who := onboarding.player_name if cid == "clover" else db.get_npc_name(cid)
			ui_root.profile_editor.open(who, doc.text, func(markdown: String) -> bool:
				var saved := session.commit_op("player", "edit_document", func() -> Dictionary:
					return villagers.write_document(cid, markdown, int(doc.revision))
				)
				if not saved.ok:
					ui_root.show_toast("档案已有更新，请重新打开" if saved.get("reason") == "document_changed" else "保存失败 · 最多 8192 字")
				return saved.ok
			)
			ui_root._sync_hud_modal_flags()
	)


var _partner_life_log_cds: Dictionary = {}
var _partner_life_last_sig: String = ""
var _partner_life_clock_base_utc: int = -1


func _partner_life_now_s() -> float:
	var sim_s := float(autonomy._tick_accum) if autonomy != null else 0.0
	var clock_s := 0.0
	if clock != null:
		var eff_utc := int(clock.get_effective_utc_sec())
		if _partner_life_clock_base_utc < 0:
			_partner_life_clock_base_utc = eff_utc
		clock_s = float(maxi(0, eff_utc - _partner_life_clock_base_utc))
	return maxf(sim_s, clock_s)


func _has_partner_sat_seat_in_diary(cid: String, seat_pid: String) -> bool:
	if villagers == null or villagers.life == null or seat_pid.is_empty():
		return false
	for e in villagers.life.entries:
		if not (e is Dictionary):
			continue
		if String(e.get("kind", "")) != "sit":
			continue
		var parts: Variant = e.get("participants", [])
		if not (parts is Array) or not (cid in (parts as Array)):
			continue
		var det: Variant = e.get("details", {})
		if det is Dictionary and String((det as Dictionary).get("seat_pid", "")) == seat_pid:
			return true
	return false


func _record_partner_life_event(cid: String, kind: String, summary: String, details: Dictionary = {}, participants: Array = [], cooldown_s: float = 180.0) -> void:
	if villagers == null or not villagers.manager_only or villagers.life == null or clock == null:
		return
	if onboarding == null or onboarding.phase != IsleOnboardingScript.PHASE_ACTIVE:
		return
	if session != null and session.read_only:
		return
	if summary.is_empty():
		return
	var p_nm := String(onboarding.player_name).strip_edges()
	if p_nm.is_empty():
		p_nm = "主角"
	var text := summary.replace("{player}", p_nm)
	var now_s := _partner_life_now_s()
	var cd_key := "%s:%s" % [kind, "co" if bool(details.get("co_sit", false)) else cid]
	var seat_pid := String(details.get("seat_pid", "")) if kind == "sit" else ""
	var is_first_placed_seat := (
		kind == "sit"
		and not bool(details.get("co_sit", false))
		and not seat_pid.is_empty()
		and seat_pid not in ["plaza_garden_bench", "plaza_bench"]
		and not _has_partner_sat_seat_in_diary(cid, seat_pid)
	)
	var log_details := details.duplicate(true)
	if is_first_placed_seat:
		log_details["first_use"] = true
		if text.begins_with("在"):
			text = "第一次" + text
	var sig := "%s|%s" % [cd_key, text]
	if not is_first_placed_seat:
		if _partner_life_log_cds.has(cd_key) and now_s < float(_partner_life_log_cds[cd_key]):
			return
		if sig == _partner_life_last_sig and _partner_life_log_cds.has(cd_key) and now_s < float(_partner_life_log_cds[cd_key]) + 60.0:
			return
	_partner_life_log_cds[cd_key] = now_s + maxf(10.0, cooldown_s)
	_partner_life_last_sig = sig
	var parts: Array = participants if not participants.is_empty() else [cid]
	villagers.life.record(self, kind, text, log_details, parts)
	if session != null:
		session.mark_dirty()


func _record_first_catch_in_tx(kind: String, verb: String, res: Dictionary) -> void:
	## MV-16: Records a first-time Critterpedia discovery (bug / fish / sea creature) into the Life Diary.
	## Called INSIDE the catch transaction so the entry commits or rolls back together with the catch.
	if is_visiting_home():
		return
	if not bool(res.get("ok", false)) or not bool(res.get("is_new", false)):
		return
	if villagers == null or not villagers.manager_only or villagers.life == null or clock == null:
		return
	if session != null and session.read_only:
		return
	var iid := String(res.get("item_id", ""))
	if iid.is_empty():
		iid = String(res.get("fish_id", ""))
	if iid.is_empty():
		iid = String(res.get("bug_id", ""))
	var nm := String(res.get("name", "")).strip_edges()
	if nm.is_empty() and db != null and not iid.is_empty():
		nm = String(db.get_item_name(iid)).strip_edges()
	if nm.is_empty():
		return
	var cm_v := float(res.get("cm", 0.0))
	var text := "%s%s · 收录图鉴" % [verb, nm]
	if cm_v > 0.0:
		text = "%s%s %.1f 厘米 · 收录图鉴" % [verb, nm, cm_v]
	var det: Dictionary = {"item_id": iid, "cm": cm_v}
	var parts: Array = ["clover"]
	villagers.life.record(self, kind, text, det, parts)
	if session != null:
		session.mark_dirty()


func _record_tour_life_event(summary: String, details: Dictionary, participants: Array) -> void:
	## MV-16: Records Mystery Tour departure / return into the Life Diary.
	## Runs outside a transaction (runtime activation happens after the ticket commit) -> mark the save dirty.
	if villagers == null or not villagers.manager_only or villagers.life == null or clock == null:
		return
	if session != null and (session.read_only or session.is_ephemeral_scene):
		return
	if summary.is_empty():
		return
	villagers.life.record(self, "tour", summary, details, participants)
	if session != null:
		session.mark_dirty()


func _record_harbor_life_event(summary: String, details: Dictionary) -> void:
	## Harbor Phase 1: Records ONE concise objective fact entry into IsleDailyLife on returning home.
	## NEVER mutates villagers.documents!
	if villagers == null or villagers.life == null or clock == null:
		return
	if session != null and (session.read_only or session.is_ephemeral_scene):
		return
	if summary.strip_edges().is_empty():
		return
	if session != null and not session.commit_unknown_locked:
		session.commit_op("player", "harbor_return_summary", func() -> Dictionary:
			villagers.life.record(self, "harbor", summary, details, ["clover"])
			return {"ok": true}
		)
	else:
		villagers.life.record(self, "harbor", summary, details, ["clover"])
		if session != null:
			session.mark_dirty()


func _try_open_airport() -> bool:
	var on_away := is_away_from_main_island()
	if not on_away:
		var need_cabin := villagers != null and villagers.manager_only and villagers.cabin_pending
		var need_tent := onboarding != null and onboarding.tent_pending
		if need_cabin or need_tent:
			var msg := "请先把搭档小屋和自己的帐篷选好址再出发远行吧"
			if need_cabin and not need_tent:
				msg = "先把搭档小屋选址安顿好，再出发远行吧"
			elif need_tent and not need_cabin:
				msg = "先把自己的露营帐篷选址搭好，再出发远行吧"
			if ui_root != null:
				ui_root.show_toast(msg)
			ValleyPocketUiTheme.play_sfx("tab", self)
			return false
	if ui_root != null:
		ui_root.open_airport()
	return true


func _activate_pending_kit_from_prompt(item_id: String) -> void:
	if pockets == null or onboarding == null or onboarding.phase != IsleOnboardingScript.PHASE_ACTIVE:
		return
	if is_interior_active():
		if ui_root != null:
			ui_root.show_toast("需到户外使用")
		return
	if item_id == "partner_cabin_kit" and villagers != null and villagers.manager_only and villagers.cabin_pending:
		if pockets.count_item("partner_cabin_kit") <= 0:
			return
		var prefer_plaza := false
		if tile_map != null and player_actor != null:
			var pslot := tile_map.get_plaza_cabin_cell()
			var p_stand := _find_building_front_door_pos(tile_map, pslot.x, pslot.y, 2, 2)
			prefer_plaza = Vector2(player_actor.current_anchor_pos.x - p_stand.x, player_actor.current_anchor_pos.z - p_stand.z).length() <= 3.4
		_open_partner_cabin_placement(prefer_plaza, false)
		return
	if item_id == "camp_tent_kit" and onboarding.tent_pending:
		for si in range(pockets.capacity):
			if String(pockets.get_slot(si).get("id", "")) == "camp_tent_kit":
				_begin_building_place_mode("player_tent", false, false, si)
				return


func _find_partner_sit_together_action() -> Dictionary:
	if player_actor == null or db == null:
		return {}
	var vid := IsleVillagersScript.MANAGER_ID
	if is_interior_active():
		var in_act: ValleyResidentActor = interior_stage._indoor_npc_actors.get(vid, null) as ValleyResidentActor
		if in_act == null or not is_instance_valid(in_act) or not in_act.is_seated_or_seating():
			return {}
		var sock_in := String(in_act.occupied_socket_uid)
		var fuid := sock_in.split(":")[0] if sock_in.find(":") >= 0 else sock_in
		if fuid.is_empty():
			return {}
		var fent = interior_stage.get_furniture_entry(fuid)
		var fiid := String(fent.get("id", ""))
		if fent.is_empty() or not db.item_has_tag(fiid, "seat"):
			return {}
		var free_in := _resolve_free_indoor_seat(fent, player_actor.current_anchor_pos)
		if free_in.is_empty():
			return {}
		var seat_a: Vector3 = free_in.get("anchor_pos", player_actor.current_anchor_pos) as Vector3
		var fpos: Vector3 = fent.get("world_pos", seat_a) as Vector3
		return {"kind": "indoor_furniture", "sub": "sit", "uid": fuid, "seat_hint": seat_a, "item_id": fiid, "label": "一起坐下", "icon": "chair", "stand_pos": _seat_approach(fent, seat_a), "face_pos": fpos}
	if is_away_from_main_island():
		return {}
	var amap := _active_outdoor_map()
	if world_props == null or amap == null:
		return {}
	var out_act: ValleyResidentActor = world_props.get_npc_actor(vid)
	if out_act == null or not is_instance_valid(out_act) or not out_act.is_seated_or_seating():
		return {}
	var sock_out := String(out_act.occupied_socket_uid)
	var pid := sock_out.split(":")[0] if sock_out.find(":") >= 0 else sock_out
	if pid.is_empty():
		return {}
	if pid == "plaza_garden_bench":
		var pb_inf: Dictionary = world_props.get_plaza_bench_info()
		if pb_inf.is_empty():
			return {}
		var free_pb: Dictionary = autonomy.resolve_free_plaza_bench_seat(world_props.catalog, pb_inf, player_actor.current_anchor_pos, "clover") if autonomy != null else {}
		if free_pb.is_empty():
			return {}
		var pb_wp: Vector3 = pb_inf.get("world_pos", player_actor.current_anchor_pos) as Vector3
		var sp_pb: Vector3 = free_pb.get("stand_front_pos", pb_wp + Vector3(0.0, 0.0, 1.4)) as Vector3
		return {"kind": "plaza_bench_sit", "seat_hint": free_pb.get("anchor_pos", pb_wp), "label": "一起坐下", "icon": "chair", "stand_pos": sp_pb, "face_pos": pb_wp}
	if amap.placements.has(pid):
		var bp: Dictionary = amap.placements[pid] as Dictionary
		var biid := String(bp.get("item_id", ""))
		if not db.item_has_tag(biid, "seat"):
			return {}
		var free_os: Dictionary = autonomy.resolve_free_outdoor_seat(db, world_props.catalog, amap, bp, player_actor.current_anchor_pos, "clover") if autonomy != null else {}
		if free_os.is_empty():
			return {}
		var bpos := _placement_center_world(amap, bp)
		var sp_os: Vector3 = _find_best_outdoor_placement_stand(amap, bp, player_actor.current_anchor_pos, float(free_os.get("seat_facing_deg", NAN)))
		if not sp_os.is_finite():
			sp_os = free_os.get("stand_front_pos", bpos + Vector3(0.0, 0.0, 1.4)) as Vector3
		return {"kind": "outdoor_sit", "seat_hint": free_os.get("anchor_pos", bpos), "pid": pid, "item_id": biid, "rot": int(bp.get("rot", 0)), "label": "一起坐下", "icon": "chair", "stand_pos": sp_os, "face_pos": bpos}
	return {}


func _open_partner_shop_menu() -> void:
	if is_visiting_home():
		if ui_root != null:
			ui_root.show_toast("做客期间不能进行这项操作")
		return
	if villagers == null or not villagers.manager_only or villagers.cabin_pending:
		return
	var vid := IsleVillagersScript.MANAGER_ID
	ui_root.open_dialogue([{
		"speaker_id": vid,
		"speaker_name": db.get_npc_name(vid),
		"text": "目录订购和进货簿都在这边，想先看哪一项？",
		"choices": [
			{"id": "order_catalog", "label": "订购目录"},
			{"id": "stock_ledger", "label": "进货簿"},
		],
	}], func(cid: String) -> void:
		if cid == "order_catalog":
			CabinUi.list_items(self, false)
		elif cid == "stock_ledger":
			CabinUi.open_ledger(self)
	)


func _open_partner_dialogue() -> void:
	if not villagers.manager_only:
		_open_manager_services()
		return
	if onboarding.phase == IsleOnboardingScript.PHASE_LANDED_DOCK:
		_trigger_arrival_greeting()
		return
	var vid := IsleVillagersScript.MANAGER_ID
	if game != null and game.is_inside_tree():
		ValleyToyboxSfxScript.play_resident_chirp(vid, game)
	elif is_inside_tree():
		ValleyToyboxSfxScript.play_resident_chirp(vid, self)
	var in_cabin = (is_interior_active() and interior_stage.site_id == Cabin.SITE)
	var in_cabin_shop_floor = in_cabin and interior_stage.room_id == "main"
	var in_home_visit = (is_interior_active() and interior_stage.site_id == "home:player" and interior_stage._indoor_npc_actors.has(vid))
	if in_cabin or in_home_visit:
		var in_act: ValleyResidentActor = interior_stage._indoor_npc_actors.get(vid, null) as ValleyResidentActor
		if in_act != null and is_instance_valid(in_act) and player_actor != null:
			player_actor.face_towards_world_pos(in_act.current_anchor_pos)
			if in_act.is_seated_or_seating():
				in_act.look_at_curiosity(player_actor.current_anchor_pos + Vector3(0.0, 1.35, 0.0), 4.0, true)
			else:
				in_act.face_towards_world_pos(player_actor.current_anchor_pos)
				in_act.trigger_greet_hop()
			in_act.show_pixel_bubble("happy", "", 1.8)
	elif world_props != null and world_props._npc_actors.has(vid) and player_actor != null:
		var out_act: ValleyResidentActor = world_props._npc_actors[vid] as ValleyResidentActor
		if out_act != null and is_instance_valid(out_act):
			player_actor.face_towards_world_pos(out_act.current_anchor_pos)
			if out_act.is_seated_or_seating():
				out_act.look_at_curiosity(player_actor.current_anchor_pos + Vector3(0.0, 1.35, 0.0), 4.0, true)
			else:
				out_act.face_towards_world_pos(player_actor.current_anchor_pos)
				out_act.trigger_greet_hop()
			autonomy.pause_for_conversation(vid, out_act, player_actor)
	var intro := "正好碰上了！想聊聊家园的事，还是随便坐会儿？"
	var talk_hr := int(clock.get_datetime().get("hour", 10)) if clock != null else 10
	if villagers.cabin_pending:
		intro = ManagerLines.CABIN_SITE
	elif in_cabin and interior_stage.room_id == "upstairs":
		intro = "这么晚还没睡呀？我正准备休息，有事尽管说～" if IsleVillagerAutonomyScript.is_partner_sleep_hours(talk_hr) else "上来啦，随便坐吧！有什么事要商量吗？"
	elif in_cabin:
		intro = "来啦！我平时在这儿顺手帮大家代售些家具、衣服和工具，两边房间都能随便逛逛。今天想办什么事？"
	var sit_act := _find_partner_sit_together_action()
	var choices: Array = []
	if is_visiting_home():
		if in_cabin_shop_floor and not villagers.cabin_pending:
			choices.append({"id": "sell_items", "label": "出售物品"})
	else:
		if villagers.cabin_pending:
			choices.append({"id": "place_cabin", "label": "搭档小屋选址"})
		choices.append({"id": "greet", "label": "打个招呼"})
		if not sit_act.is_empty():
			choices.append({"id": "sit_together", "label": "一起坐下"})
		if in_cabin_shop_floor and not villagers.cabin_pending:
			choices.append({"id": "sell_items", "label": "出售物品"})
			choices.append({"id": "shop_management", "label": "店务管理"})
			choices.append({"id": "gift", "label": "送礼物"})
			for ev in _seasonal_choices(vid):
				choices.append({"id": "seasonal:" + String(ev.id), "label": String(ev.label)})
			choices.append({"id": "home_management", "label": "家园管理"})
		else:
			choices.append({"id": "gift", "label": "送礼物"})
			for ev in _seasonal_choices(vid):
				choices.append({"id": "seasonal:" + String(ev.id), "label": String(ev.label)})
			if not villagers.cabin_pending:
				choices.append({"id": "sell_items", "label": "出售物品"})
			choices.append({"id": "home_management", "label": "家园管理"})
			if not villagers.cabin_pending:
				choices.append({"id": "shop_management", "label": "店务管理"})
		choices.append({"id": "profiles", "label": "角色与档案"})
	if choices.is_empty():
		return
	ui_root.open_dialogue([{
		"speaker_id": vid,
		"speaker_name": db.get_npc_name(vid),
		"text": intro,
		"choices": choices,
	}], func(cid: String) -> void:
		if cid == "place_cabin":
			_open_partner_cabin_placement(false, false)
		elif cid == "greet":
			_talk_to_npc(vid)
		elif cid == "sit_together" and not sit_act.is_empty():
			_dispatch_rimworld_action(sit_act)
		elif cid == "gift":
			ui_root.open_gift_picker(vid, db.get_npc_name(vid))
		elif cid == "sell_items":
			CabinUi.list_items(self, true)
		elif cid == "home_management":
			_open_manager_services()
		elif cid == "shop_management":
			_open_partner_shop_menu()
		elif cid == "profiles":
			_open_profiles()
		elif cid.begins_with("seasonal:"):
			_handle_seasonal_choice(vid, cid.substr("seasonal:".length()))
	)


func _manager_settled() -> bool:
	return villagers.manager_only and (onboarding.player_tent_cell.x >= 0 or not villagers.cabin_pending)


func _open_manager_services() -> void:
	var choices := [
		{"id": "infra", "label": "岛歌 / 岛旗 / 条例"},
		{"id": "move_home", "label": "住宅迁移"},
		{"id": "home", "label": "住宅改建"},
		{"id": "cabin_site", "label": "搭档小屋选址" if villagers.cabin_pending else "迁移搭档小屋"},
		{"id": "terminal", "label": "终端机"},
		{"id": "workbench", "label": "工作台"},
		{"id": "travel", "label": "出行"},
	]
	ui_root.open_dialogue([{
		"speaker_id": IsleVillagersScript.MANAGER_ID if villagers.manager_only else "",
		"speaker_name": db.get_npc_name(IsleVillagersScript.MANAGER_ID) if villagers.manager_only else "搭档小屋",
		"text": ManagerLines.SERVICES,
		"choices": choices,
	}], func(cid: String) -> void:
		match cid:
			"infra":
				if _manager_settled():
					ui_root.open_town_hall("ordinance")
				else:
					ui_root.show_toast("先搭好帐篷或安放搭档小屋")
			"move_home": begin_home_relocation()
			"home":
				if onboarding.tent_pending:
					ui_root.show_toast(ManagerLines.PITCH)
				else:
					ui_root.open_renovation("structure")
			"cabin_site":
				if is_interior_active():
					exit_interior()
				_open_partner_cabin_placement(false, not villagers.cabin_pending)
			"terminal": ui_root.open_nook_stop("abd")
			"workbench": ui_root.open_diy(true)
			"travel": _try_open_airport()
	)


func _seasonal_choices(npc_id: String) -> Array:
	var v_choices: Array = []
	var ev_v := seasonal_events.evaluate_active_event(clock, db) if seasonal_events != null else {}
	var ev_vid := String(ev_v.get("id", "")) if not bool(ev_v.get("rolled_back", false)) else ""
	if ev_vid == "pumpkin_night" and pockets.count_item("item_candy") > 0:
		v_choices.append({"id": "m8_pumpkin_candy", "label": "赠送水果糖换南瓜节回礼"})
	elif ev_vid == "harvest_feast":
		v_choices.append({"id": "m8_harvest_barter", "label": "交换丰收盛宴食材"})
	elif ev_vid == "winter_gift_eve" and pockets.count_item("item_magic_gift_sack") > 0 and not seasonal_events.get_effective_winter_delivered_vids(int(ev_v.get("year", 2026))).has(npc_id):
		v_choices.append({"id": "m8_winter_deliver", "label": "派送冬夜星夜礼物"})
	elif ev_vid == "spring_festival" and not seasonal_events.get_effective_spring_greeted_vids(int(ev_v.get("lunar_year", int(ev_v.get("year", 2026))))).has(npc_id):
		v_choices.append({"id": "m8_spring_greet", "label": "新春拜年送吉祥祝福"})
	return v_choices


func _handle_seasonal_choice(npc_id: String, cid: String) -> void:
	if cid == "m8_pumpkin_candy": trade_pumpkin_candy_op(npc_id, "item_candy")
	elif cid == "m8_harvest_barter": barter_feast_ingredient_op(npc_id)
	elif cid == "m8_winter_deliver": deliver_winter_gift_op(npc_id)
	elif cid == "m8_spring_greet": greet_spring_villager_op(npc_id)


func _talk_to_npc(npc_id: String) -> void:
	if bugs != null:
		bugs.clear_hostile_pursuits()
	if is_on_harbor() and npc_id == "pilot_haiyan":
		if game != null and game.is_inside_tree():
			ValleyToyboxSfxScript.play_resident_chirp(npc_id, game)
		elif is_inside_tree():
			ValleyToyboxSfxScript.play_resident_chirp(npc_id, self)
		var nact_h: ValleyResidentActor = world_props.get_npc_actor(npc_id) if world_props != null else null
		if nact_h != null and is_instance_valid(nact_h) and player_actor != null:
			var to_p_h := Vector2(player_actor.current_anchor_pos.x - nact_h.current_anchor_pos.x, player_actor.current_anchor_pos.z - nact_h.current_anchor_pos.z)
			if to_p_h.length_squared() > 0.01:
				nact_h.face_towards_world_pos(player_actor.current_anchor_pos)
			nact_h.trigger_greet_hop()
			nact_h.show_pixel_bubble("happy", "", 1.8)
		var home_is_lake_h := tile_map != null and tile_map.is_lake()
		var line_h := "双泊位栈桥都稳着呢，%s随时可以起航送你回湖畔家园。要现在返航，还是再吹会儿海风？" % ("湖湾渡船" if home_is_lake_h else "水上飞机")
		ui_root.open_dialogue([{
			"speaker_id": npc_id,
			"speaker_name": db.get_npc_name(npc_id),
			"text": line_h,
			"choices": [
				{"id": "return_home", "label": "返航回家"},
				{"id": "stay_awhile", "label": "再待一会儿"},
			],
		}], func(cid: String) -> void:
			if cid == "return_home":
				return_from_harbor()
			elif cid == "stay_awhile" and nact_h != null and is_instance_valid(nact_h):
				nact_h.show_pixel_bubble("sparkle", "", 1.6)
		)
		return
	var on_tour := (mystery_tour != null and mystery_tour.is_active)
	if on_tour and npc_id == IsleVillagersScript.MANAGER_ID:
		if game != null and game.is_inside_tree():
			ValleyToyboxSfxScript.play_resident_chirp(npc_id, game)
		elif is_inside_tree():
			ValleyToyboxSfxScript.play_resident_chirp(npc_id, self)
		var nact_t: ValleyResidentActor = world_props.get_npc_actor(npc_id) if world_props != null else null
		if nact_t != null and is_instance_valid(nact_t) and player_actor != null:
			var to_p_t := Vector2(player_actor.current_anchor_pos.x - nact_t.current_anchor_pos.x, player_actor.current_anchor_pos.z - nact_t.current_anchor_pos.z)
			if to_p_t.length_squared() > 0.01:
				nact_t.face_towards_world_pos(player_actor.current_anchor_pos)
			nact_t.trigger_greet_hop()
			nact_t.show_pixel_bubble("happy", "", 1.8)
		var home_is_lake := tile_map != null and tile_map.is_lake()
		var tour_is_lake := mystery_tour.tour_map != null and mystery_tour.tour_map.is_lake()
		var tour_nm := String(mystery_tour.tour_info.get("name", "这座小岛"))
		var partner_nm := db.get_npc_name(npc_id)
		if villagers != null and not String(villagers.manager_name).strip_edges().is_empty():
			partner_nm = String(villagers.manager_name).strip_edges()
		var line_t := ""
		if home_is_lake:
			line_t = "这片%s的风景真清幽，我在码头旁帮你看着渡船呢。逛够了咱们就随时坐船回家吧！" % tour_nm if tour_is_lake else "吹着%s的海风真惬意呀，渡船我都系稳在码头边了。东西收齐了的话，要现在一起坐船回家吗？" % tour_nm
		else:
			line_t = "这处%s的湖风清清爽爽的，水上飞机就在码头边候着呢。要现在一起起飞回家，还是再多逛一会儿？" % tour_nm if tour_is_lake else "%s的风光真舒心呀，水上飞机已经稳稳停在码头边啦。要现在一起飞回家，还是再逛一会儿？" % tour_nm
		ui_root.open_dialogue([{
			"speaker_id": npc_id,
			"speaker_name": partner_nm,
			"text": line_t,
			"choices": [
				{"id": "return_home", "label": "返程回家"},
				{"id": "stay_awhile", "label": "再逛一会儿"},
			],
		}], func(cid: String) -> void:
			if cid == "return_home":
				return_from_mystery_tour()
			elif cid == "stay_awhile" and nact_t != null and is_instance_valid(nact_t):
				nact_t.show_pixel_bubble("sparkle", "", 1.6)
		)
		return
	if villagers.manager_only and npc_id == IsleVillagersScript.MANAGER_ID and onboarding.phase == IsleOnboardingScript.PHASE_LANDED_DOCK:
		_trigger_arrival_greeting()
		return
	var greeting := villagers.manager_only and npc_id == IsleVillagersScript.MANAGER_ID
	if game != null and game.is_inside_tree():
		ValleyToyboxSfxScript.play_resident_chirp(npc_id, game)
	elif is_inside_tree():
		ValleyToyboxSfxScript.play_resident_chirp(npc_id, self)
	var in_actor_greet: ValleyResidentActor = null
	if is_interior_active() and interior_stage._indoor_npc_actors.has(npc_id):
		in_actor_greet = interior_stage._indoor_npc_actors[npc_id] as ValleyResidentActor
	if in_actor_greet != null and is_instance_valid(in_actor_greet) and player_actor != null:
		player_actor.face_towards_world_pos(in_actor_greet.current_anchor_pos)
		if in_actor_greet.is_seated_or_seating():
			in_actor_greet.look_at_curiosity(player_actor.current_anchor_pos + Vector3(0.0, 1.35, 0.0), 4.0, true)
		else:
			var to_pi := Vector2(player_actor.current_anchor_pos.x - in_actor_greet.current_anchor_pos.x, player_actor.current_anchor_pos.z - in_actor_greet.current_anchor_pos.z)
			if to_pi.length_squared() > 0.01:
				in_actor_greet.face_towards_world_pos(player_actor.current_anchor_pos)
		if not greeting or not resident_gateway.is_resident_ai_online(npc_id):
			if not in_actor_greet.is_seated_or_seating():
				in_actor_greet.trigger_greet_hop()
			in_actor_greet.show_pixel_bubble("happy" if greeting else "chat", "", 1.8)
		if greeting and not resident_gateway.is_resident_ai_online("clover"):
			player_actor.show_pixel_bubble("music", "", 1.8)
	elif world_props != null and world_props._npc_actors.has(npc_id) and player_actor != null:
		var nact: ValleyResidentActor = world_props._npc_actors[npc_id] as ValleyResidentActor
		if nact != null and is_instance_valid(nact):
			player_actor.face_towards_world_pos(nact.current_anchor_pos)
			if nact.is_seated_or_seating():
				nact.look_at_curiosity(player_actor.current_anchor_pos + Vector3(0.0, 1.35, 0.0), 4.0, true)
			else:
				var to_p := Vector2(player_actor.current_anchor_pos.x - nact.current_anchor_pos.x, player_actor.current_anchor_pos.z - nact.current_anchor_pos.z)
				if to_p.length_squared() > 0.01:
					nact.face_towards_world_pos(player_actor.current_anchor_pos)
			if not greeting or not resident_gateway.is_resident_ai_online(npc_id):
				if not nact.is_seated_or_seating():
					nact.trigger_greet_hop()
				nact.show_pixel_bubble("happy" if greeting else "chat", "", 1.8)
			if greeting:
				autonomy.pause_for_conversation(npc_id, nact, player_actor)
				if not resident_gateway.is_resident_ai_online("clover"):
					player_actor.show_pixel_bubble("music", "", 1.8)
	var gr := session.commit_op("player", "greet_npc", func() -> Dictionary:
		if not greeting:
			nook_miles.record_stat("partner_chats", 1)
		if greeting:
			return villagers.talk_to_villager(npc_id, clock.get_current_day_key(), db, session.world_seed, nook_miles)
		return {"ok": true}
	)
	if not bool(gr.get("ok", false)):
		ui_root.show_toast("当前处于只读恢复模式，互动进度未写入存档" if session.read_only else "互动记录保存失败，请检查存档状态")
	if greeting:
		return
	if npc_id == "steward_mai":
		var ev_m := seasonal_events.evaluate_active_event(clock, db) if seasonal_events != null else {}
		if not bool(ev_m.get("rolled_back", false)) and (String(ev_m.get("id", "")) in ["nye_countdown", "spring_festival", "cherry_blossom"] or bool(ev_m.get("dec25_stocking_window", false))):
			var ev_eid := "winter_gift_eve" if bool(ev_m.get("dec25_stocking_window", false)) else String(ev_m.get("id", ""))
			var ev_lbl := "开启 12/25 冬夜壁挂长袜" if ev_eid == "winter_gift_eve" else ("进入迎春灯会" if ev_eid == "spring_festival" else ("进入跨年倒计时活动" if ev_eid == "nye_countdown" else "打开樱花祭手账"))
			ui_root.open_dialogue([{
				"speaker_id": "steward_mai",
				"text": "欢迎来到中心广场，%s！今天岛上正逢特别节庆呢，要一起参与吗？" % onboarding.player_name,
				"choices": [
					{"id": "open_event", "label": ev_lbl},
					{"id": "normal_steward", "label": "办理日常岛务 / 建房"},
				],
			}], func(cid: String) -> void:
				if cid == "open_event":
					ui_root.open_event_modal(ev_eid)
				else:
					_talk_to_steward()
			)
			return
		_talk_to_steward()
		return
	if npc_id == "secretary_kui":
		var ev_k := seasonal_events.evaluate_active_event(clock, db) if seasonal_events != null else {}
		if not bool(ev_k.get("rolled_back", false)) and (String(ev_k.get("id", "")) in ["nye_countdown", "spring_festival", "cherry_blossom"] or bool(ev_k.get("dec25_stocking_window", false))):
			var ev_keid := "winter_gift_eve" if bool(ev_k.get("dec25_stocking_window", false)) else String(ev_k.get("id", ""))
			var ev_klbl := "开启 12/25 冬夜壁挂长袜" if ev_keid == "winter_gift_eve" else ("进入迎春灯会" if ev_keid == "spring_festival" else ("进入跨年倒计时活动" if ev_keid == "nye_countdown" else "打开樱花祭手账"))
			ui_root.open_dialogue([{
				"speaker_id": "secretary_kui",
				"text": "岛主你好呀！今天正好是岛上的节庆时光，需要我为你打开活动面板还是服务处柜台呢？",
				"choices": [
					{"id": "open_event", "label": ev_klbl},
					{"id": "normal_kui", "label": "查看海岛条例与岛旗"},
				],
			}], func(cid: String) -> void:
				if cid == "open_event":
					ui_root.open_event_modal(ev_keid)
				else:
					ui_root.open_town_hall("ordinance")
			)
			return
		ui_root.open_town_hall("ordinance")
		return
	if npc_id == "musician_xian":
		_open_musician_xian_interaction()
		return
	if npc_id == "pilot_haiyan":
		_try_open_airport()
		return
	if npc_id in ["visitor_chanming", "visitor_langhua", "visitor_rongsha", "visitor_xingyu", "visitor_ouming", "tailor_fangsha", "tailor_zhijin"]:
		var ev_npc := seasonal_events.evaluate_active_event(clock, db) if seasonal_events != null else {}
		if bool(ev_npc.get("active", false)) and not bool(ev_npc.get("rolled_back", false)) and String(ev_npc.get("host_id", "")) == npc_id:
			ui_root.open_event_modal(String(ev_npc.get("id", "")))
			return
		_open_m5_visitor(npc_id)
		return
	if npc_id in ["host_yanhuo", "host_nanguajue", "chef_maixiang", "host_xueling", "host_fuyuan"]:
		var ev_h := seasonal_events.evaluate_active_event(clock, db) if seasonal_events != null else {}
		var ev_hid := String(ev_h.get("id", ""))
		if ev_hid.is_empty():
			ev_hid = "spring_festival" if npc_id == "host_fuyuan" else ("fireworks_show" if npc_id == "host_yanhuo" else ("pumpkin_night" if npc_id == "host_nanguajue" else ("harvest_feast" if npc_id == "chef_maixiang" else "winter_gift_eve")))
		ui_root.open_event_modal(ev_hid)
		return
	if villagers != null and villagers.roster.has(npc_id):
		var player_gen := claim_villager_for_player(npc_id)
		var t_res := session.commit_op("player", "talk_villager", func() -> Dictionary:
			return villagers.talk_to_villager(npc_id, clock.get_current_day_key(), db, session.world_seed, nook_miles)
		)
		var vdef := db.get_villager_def(npc_id)
		var cp := String(vdef.get("catchphrase", "呀呼"))
		var f_tier := IsleVillagersScript.get_friendship_label(int(t_res.get("friendship", 25)))
		var line := "嗨，%s！今天海风真惬意，真开心能遇到你，%s～（%s）" % [onboarding.player_name, cp, f_tier]
		if not String(t_res.get("new_reaction", "")).is_empty():
			var rdef := db.get_reaction_def(String(t_res["new_reaction"]))
			line += " 对了，教你一个新表情「%s」！" % String(rdef.get("name", ""))
		var v_choices := _seasonal_choices(npc_id)
		v_choices.append({"id": "gift", "label": "送你一份礼物"})
		v_choices.append({"id": "house", "label": "去参观你家"})
		v_choices.append({"id": "roster", "label": "查看伙伴名录"})
		ui_root.open_dialogue([{"speaker_id": npc_id, "text": line, "choices": v_choices}], func(cid: String) -> void:
			if cid == "gift":
				# Open gift picker BEFORE releasing dialogue claim so player priority stays unbroken across transition!
				ui_root.open_gift_picker(npc_id, db.get_npc_name(npc_id))
				release_villager_for_player(npc_id, player_gen)
			else:
				release_villager_for_player(npc_id, player_gen)
				if cid.begins_with("m8_"): _handle_seasonal_choice(npc_id, cid)
				elif cid == "house": _on_visit_villager_house(npc_id)
				elif cid == "roster": ui_root.open_villagers(npc_id)
		)
		return
	if villagers != null and (String(villagers.campsite.get("visitor_id", "")) == npc_id or (mystery_tour != null and mystery_tour.is_active and String(mystery_tour.tour_info.get("recruit_vid", "")) == npc_id)):
		var cv_def := db.get_villager_def(npc_id)
		var cv_cp := String(cv_def.get("catchphrase", "呀呼"))
		ui_root.open_dialogue([{
			"speaker_id": npc_id,
			"text": "你好呀，%s！这里风景真迷人，我都想留下来长住了呢，%s～" % [onboarding.player_name, cv_cp],
			"choices": [{"id": "recruit", "label": "邀请搬来MaiValley住！"}],
		}], func(cid: String) -> void:
			if cid == "recruit": _on_recruit_villager(npc_id)
		)
		return
	match npc_id:
		"twin_lizi", "twin_songguo":
			if onboarding.phase == IsleOnboardingScript.PHASE_ACTIVE:
				_talk_to_shop_twin(npc_id)
			elif npc_id == "twin_lizi":
				ui_root.open_dialogue([{"speaker_id": "twin_lizi", "text": "摇晃附近的果树就能收获熟透的%s，反复轻摇还能找到树枝哦！" % db.get_item_name(onboarding.native_fruit)}])
			else:
				ui_root.open_dialogue([{"speaker_id": "twin_songguo", "text": "海岸沙滩上每天都会被浪花送上贝壳，拾起它们放进口袋吧！"}])
		"starter_uchi":
			ui_root.open_dialogue([{"speaker_id": "starter_uchi", "text": "海风吹得真舒服呀，%s！这座岛有山有河，以后一定会热闹起来的。" % onboarding.player_name}])
		"starter_jock":
			ui_root.open_dialogue([{"speaker_id": "starter_jock", "text": "哈！刚下飞机我就绕着广场热身三圈了，%s，一起把营地建起来吧！" % onboarding.player_name}])
		_:
			ui_root.open_dialogue([{"speaker_id": npc_id, "text": "你好呀，今天也是风和日丽的好天气。"}])


func _talk_to_steward() -> void:
	match onboarding.phase:
		IsleOnboardingScript.PHASE_LANDED_DOCK:
			ui_root.open_dialogue([
				{"speaker_id": "steward_mai", "text": "太好了，%s 顺利来到广场了！这是属于你的露营帐篷包。" % onboarding.player_name},
				{"speaker_id": "steward_mai", "text": "沿着草坪走走看，找到一片宽敞平整的草地，就能亲手搭起你的第一顶帐篷！"},
			], func(_c: String) -> void:
				var br := session.commit_op("player", "finish_briefing", func() -> Dictionary:
					return onboarding.finish_plaza_briefing(pockets, tile_map)
				)
				if not bool(br.get("ok", false)):
					ui_root.show_toast("口袋空间不足，请先留出一格再来领取帐篷包" if String(br.get("reason", "")) == "pocket_full" else "保存失败，请重试")
					return
				tile_nav.setup(tile_map)
				_sync_main_island_npcs()
				var pc := get_player_cell()
				world_props.sync_active_props(IsleTileMapScript.cell_to_acre(pc.x, pc.y), 1, true)
				ui_root.refresh_all_views()
			)
		IsleOnboardingScript.PHASE_PITCH_TENT:
			ui_root.open_dialogue([{"speaker_id": "steward_mai", "text": "走到广场外宽阔的绿色草坪上，看到绿色帐篷预览框时轻点即可搭好帐篷。"}])
		IsleOnboardingScript.PHASE_GATHER_CAMPFIRE:
			var prog := onboarding.get_campfire_gather_progress(pockets)
			if bool(prog["ready"]):
				ui_root.open_dialogue([
					{"speaker_id": "steward_mai", "text": "树枝和%s全部备齐啦！这就把广场篝火点起来，大家围坐庆祝吧！" % db.get_item_name(onboarding.native_fruit)},
					{"speaker_id": "starter_uchi", "text": "趁着暖融融的火光，不如由 %s 来给我们的新岛起个响亮又好听的名字吧！" % onboarding.player_name},
				], func(_c: String) -> void:
					var dr := session.commit_op("player", "deliver_campfire", func() -> Dictionary:
						return onboarding.deliver_campfire_supplies(pockets)
					)
					if not bool(dr.get("ok", false)):
						ui_root.show_toast("交付材料保存失败，请重试")
						return
					world_props.rebuild_landmarks(onboarding)
					ui_root.refresh_all_views()
					ui_root.onboarding_ui.open_naming("MaiValley")
				)
			else:
				ui_root.open_dialogue([{
					"speaker_id": "steward_mai",
					"text": "今晚要办一场迎新篝火派对！还需要 %d 根树枝（已有 %d）和 %d 个%s（已有 %d）。" % [
						IsleOnboardingScript.REQUIRED_BRANCHES, int(prog["branches"]),
						IsleOnboardingScript.REQUIRED_FRUITS, db.get_item_name(onboarding.native_fruit), int(prog["fruits"]),
					],
				}])
		IsleOnboardingScript.PHASE_NAMING_CEREMONY:
			ui_root.onboarding_ui.open_naming("MaiValley")
		IsleOnboardingScript.PHASE_DAY1_SLEEP:
			ui_root.open_dialogue([{"speaker_id": "steward_mai", "text": "新岛名听着真舒心！忙碌了一天，回你的露营帐篷好好睡一觉吧，明天一早有份大礼送你。"}])
		_:
			var debt_s := "移居套餐剩余 %s 印记（或 %s G）" % [IsleWalletScript.format_number(onboarding.relocation_debt_miles), IsleWalletScript.format_number(onboarding.relocation_debt_bells)]
			if onboarding.relocation_paid:
				debt_s = "当前房贷余额 %s G" % IsleWalletScript.format_number(home.loan_balance)
			var choices: Array = [
				{"id": "nook_stop", "label": "打开储蓄终端"},
				{"id": "home", "label": "住宅扩建与仓库管理"},
				{"id": "town_hall", "label": "岛歌 / 岛旗 / 条例与公共建设"},
				{"id": "diy", "label": "使用 工作台"},
			]
			if town_hall != null and town_hall.stage == 0 and villagers != null and villagers.get_villager_count() >= 3 and shop != null and shop.stage >= 1:
				choices.push_front({"id": "upgrade_hall", "label": "升级为「居民服务处大楼」（小葵到任）"})
			choices.append({"id": "miles", "label": "查看生活印记"})
			ui_root.open_dialogue([{
				"speaker_id": "steward_mai",
				"text": "欢迎来到%s服务处！%s。广场两侧有终端机和 DIY 树桩随时使用。" % [onboarding.island_name, debt_s],
				"choices": choices,
			}], func(cid: String) -> void:
				if cid == "miles":
					_sync_nook_miles_context(false)
					ui_root.open_miles()
				elif cid == "diy": ui_root.open_diy(true)
				elif cid == "nook_stop": ui_root.open_nook_stop("abd")
				elif cid == "home": ui_root.open_home("upgrade")
				elif cid == "town_hall": ui_root.open_town_hall("tune")
				elif cid == "upgrade_hall": _do_upgrade_town_hall()
			)


func _frame_building_preview_camera(site: Vector2i, bw: int, bh: int) -> void:
	if camera_rig == null or tile_map == null:
		return
	var cx_w := IsleTileMapScript.ORIGIN_X + (float(site.x) + float(bw) * 0.5) * IsleTileMapScript.TILE_SIZE_M
	var cz_w := IsleTileMapScript.ORIGIN_Z + (float(site.y) + float(bh) * 0.5) * IsleTileMapScript.TILE_SIZE_M
	var cy_w := tile_map.world_surface_y(cx_w, cz_w)
	# Shift camera target slightly south (+2.8m Z) so the ghost building sits cleanly in upper-middle viewport ABOVE the dialogue box!
	camera_rig.focus_world_pos(Vector3(cx_w, cy_w, cz_w + 2.8), false)


func _find_partner_cabin_site_near_player(is_relocate: bool = false, search_radius: int = 5) -> Vector2i:
	var ignore_pid := ("vhouse_%s" % IsleVillagersScript.MANAGER_ID) if is_relocate else ""
	var pc := get_player_cell()
	var preferred := pc - Vector2i(1, 3)
	if not IsleVillagersScript.is_plaza_cabin_spot(tile_map, preferred.x, preferred.y) and bool(IsleVillagersScript.can_place_partner_cabin_at(tile_map, preferred.x, preferred.y, ignore_pid).get("ok", false)):
		return preferred
	var fdir := _get_facing_cell_dir()
	var focus_site := pc + fdir * 2 - Vector2i(1, 1)
	var allow_v: bool = player_controller != null and player_controller.allow_vault_nav
	var allow_l: bool = player_controller != null and player_controller.allow_ladder_nav
	var pc_walkable: bool = tile_nav != null and tile_nav.is_walkable(pc.x, pc.y)
	var best_site := Vector2i(-1, -1)
	var best_score := INF
	for dz in range(-search_radius, search_radius + 1):
		for dx in range(-search_radius, search_radius + 1):
			var cand := Vector2i(pc.x - 1 + dx, pc.y - 1 + dz)
			var score := Vector2(cand - focus_site).length() * 0.65 + Vector2(cand - preferred).length() * 0.35
			if score >= best_score:
				continue
			if IsleVillagersScript.is_plaza_cabin_spot(tile_map, cand.x, cand.y):
				continue
			var chk := IsleVillagersScript.can_place_partner_cabin_at(tile_map, cand.x, cand.y, ignore_pid)
			if not bool(chk.get("ok", false)):
				continue
			var door := cand + Vector2i(1, int(chk.get("h", 3)))
			if tile_nav != null and pc_walkable and pc != door:
				if not tile_nav.are_cells_connected(pc, door, allow_v, allow_l):
					continue
			best_score = score
			best_site = cand
	return best_site


func is_building_place_mode() -> bool:
	return not _building_place_mode.is_empty()


func is_camera_auto_follow_suppressed() -> bool:
	if terraforming != null and terraforming.helmet_on:
		return true
	if _startup_select_mode or is_desktop_pet_active():
		return true
	if is_interior_active():
		return true
	if onboarding != null and onboarding.phase == IsleOnboardingScript.PHASE_CHECKIN:
		return true
	if is_building_place_mode():
		return true
	if _fish_charge_active:
		return true
	if fishing != null and String(fishing.cast_state) != "idle" and fishing.player_owned_cast:
		return true
	if player_controller != null and player_controller.is_moving() and player_controller.player_commanded_move:
		return true
	if ui_root != null:
		if ui_root.is_modal_blocking():
			return true
		if ui_root.dialogue != null and ui_root.dialogue.is_open:
			return true
		if ui_root.context_menu != null and ui_root.context_menu.is_open:
			return true
		if ui_root.is_modal_open("camera_mode") or ui_root.is_modal_open("outdoor_decor_ui") or ui_root.is_modal_open("decor_ui"):
			return true
	return false


func _explain_building_footprint_reason(
	amap: IsleTileMapScript,
	site: Vector2i,
	w: int,
	h: int,
	ignore_pid: String = "",
	require_tier1: bool = false,
	check_plaza_clearance: bool = false,
	check_paths: bool = false,
	check_house_upgrade: bool = false
) -> String:
	if amap == null or not amap.in_bounds(site.x, site.y) or not amap.in_bounds(site.x + w - 1, site.y + h):
		return "靠近岛屿边缘"
	var base_lv := amap.get_height(site.x, site.y)
	for dz in range(h):
		for dx in range(w):
			var tx := site.x + dx
			var tz := site.y + dz
			if amap.is_boundary_ridge(tx, tz) or amap.is_gatehouse_cell(tx, tz):
				return "靠近岛屿边缘"
			var g := amap.get_ground(tx, tz)
			if g == IsleTileMapScript.Ground.SEA or g == IsleTileMapScript.Ground.RIVER or g == IsleTileMapScript.Ground.POND or g == IsleTileMapScript.Ground.WATERFALL:
				return "不可建在水面"
			if g == IsleTileMapScript.Ground.AIRPORT_DOCK:
				return "不可占码头区域"
			if g == IsleTileMapScript.Ground.PLAZA or amap.is_plaza_landmark_cell(tx, tz) or amap.is_plaza_curb_clearance_cell(tx, tz):
				return "不可占广场区域"
			if g == IsleTileMapScript.Ground.BEACH or g == IsleTileMapScript.Ground.ROCK_SHORE:
				return "不可建在沙滩或礁石"
			if check_paths and amap.get_path(tx, tz) != IsleTileMapScript.PathKind.NONE:
				return "不可占主路"
			if not amap.get_ramp_at(tx, tz).is_empty() or amap.is_bridge_cell(tx, tz):
				return "不可占桥坡通道"
			if (require_tier1 and amap.get_height(tx, tz) != 1) or amap.get_height(tx, tz) != base_lv:
				return "需平整草地"
			var occ := amap.get_any_placement_at(tx, tz)
			if not occ.is_empty() and (ignore_pid.is_empty() or String(occ.get("id", "")) != ignore_pid):
				return "此处有障碍物"
			if amap.is_building_doorway_or_apron_cell(tx, tz, ignore_pid):
				return "不可挡住建筑门口"
	if check_plaza_clearance:
		var po := amap.get_plaza_origin()
		if Rect2i(po.x - 2, po.y - 2, 10, 9).intersects(Rect2i(site.x, site.y, w, h + 1)):
			return "离广场太近"
	var door_x := site.x + int(w / 2)
	var door_z := site.y + h
	if not amap.in_bounds(door_x, door_z) or not amap.get_walkable_land(door_x, door_z) or amap.get_height(door_x, door_z) != base_lv:
		return "门前需留空通行"
	for dx_f in range(w):
		var fp_f := amap.get_any_placement_at(site.x + dx_f, door_z)
		if not fp_f.is_empty() and (ignore_pid.is_empty() or String(fp_f.get("id", "")) != ignore_pid) and bool(fp_f.get("blocking", true)):
			if dx_f == int(w / 2) or String(fp_f.get("kind", "")) in ["furniture", "fence"]:
				return "门前有障碍物"
	if check_house_upgrade:
		var up_chk: Dictionary = IsleOnboardingScript.HouseBlueprint.check_outdoor_footprint_site(amap, site.x, site.y, site.x, site.y, w, h, w, h, false)
		if not bool(up_chk.get("ok", true)):
			return "周边留空不足"
	return "此处空间不足"


func _explain_tent_invalid_reason(amap: IsleTileMapScript, site: Vector2i) -> String:
	return _explain_building_footprint_reason(amap, site, 3, 3, "", true, true, true, true)


func _explain_partner_cabin_invalid_reason(amap: IsleTileMapScript, site: Vector2i, reason: String, ignore_pid: String = "") -> String:
	match reason:
		"plaza_blocked": return "广场区域被占用"
		"plaza_door_blocked": return "广场门前被挡"
		"invalid_plaza_site": return "需对齐广场中央"
		_:
			return _explain_building_footprint_reason(amap, site, 3, 3, ignore_pid, false, false, false, false)


func begin_home_relocation() -> void:
	if onboarding.player_tent_cell.x < 0 or home.renovation.is_under_construction():
		ui_root.show_toast("请在搭帐篷或扩建完工后迁移")
		return
	if is_interior_active():
		exit_interior()
	_begin_building_place_mode("move_home", true)


func _clear_building_preview() -> void:
	player_controller.disarm_building_press()
	if _building_place_mode.get("reason") == "outside_view":
		return
	print_verbose("[placement] hide %s site=%s, waiting for a visible plot" % [_building_place_mode.kind, _building_place_mode.site])
	_building_place_mode.erase("footprint")
	_building_place_mode.merge({"site": Vector2i(-1, -1), "on_plaza": false, "valid": false, "reason": "outside_view"}, true)
	world_props.hide_home_ghost()
	world_props.hide_tent_ghost()
	world_props.hide_partner_cabin_ghost()
	ui_root.hud.set_building_place_banner({"valid": false, "text": "请选择画面内完整可见的地块  [WASD]移镜头 [右键]取消"})


func _building_footprint(cell: Vector2i) -> Rect2i:
	if _building_place_mode.kind == "partner_cabin":
		var pslot := tile_map.get_plaza_cabin_cell()
		if Rect2i(pslot.x - 1, pslot.y - 1, 4, 4).has_point(cell):
			return Rect2i(pslot, Vector2i(2, 2))
	elif _building_place_mode.kind == "move_home":
		var fp := _get_player_house_footprint()
		var span := Vector2i(fp.w, fp.h)
		return Rect2i(cell - span / 2, span)
	return Rect2i(cell - Vector2i.ONE, Vector2i(3, 3))


func _pick_building_site(screen_pos: Vector2, hit: Dictionary) -> void:
	if not hit.get("ok", false) or hit.get("indoor", false) or not hit.has("cell") or not player_controller.building_pointer_inside(screen_pos, hit.get("touch", false)):
		_clear_building_preview()
		return
	_update_building_place_hover(hit.cell)


func _update_building_place_hover(cell: Vector2i) -> void:
	if _building_place_mode.is_empty() or tile_map == null or world_props == null:
		return
	var footprint := _building_footprint(cell)
	if not player_controller.building_site_visible(footprint):
		_clear_building_preview()
		return
	_building_place_mode.footprint = footprint
	var site := footprint.position
	var bkind := String(_building_place_mode.get("kind", ""))
	if bkind == "partner_cabin":
		var is_reloc := bool(_building_place_mode.get("is_relocate", false))
		var ignore_pid := ("vhouse_%s" % IsleVillagersScript.MANAGER_ID) if is_reloc else ""
		var on_plaza := footprint.size.x == 2
		var chk := IsleVillagersScript.can_place_partner_cabin_at(tile_map, site.x, site.y, ignore_pid)
		var ok := bool(chk.get("ok", false))
		var reason := "" if ok else _explain_partner_cabin_invalid_reason(tile_map, site, String(chk.get("reason", "")), ignore_pid)
		var style_idx := int(_building_place_mode.get("style_idx", 0))
		_building_place_mode["site"] = site
		_building_place_mode["on_plaza"] = on_plaza
		_building_place_mode["valid"] = ok
		_building_place_mode["reason"] = reason
		if ok and bool(_building_place_mode.get("had_error_toast", false)) and ui_root != null:
			_building_place_mode["had_error_toast"] = false
			ui_root.clear_toast()
		world_props.show_partner_cabin_ghost(site, on_plaza, ok, style_idx)
		if ui_root != null and ui_root.hud != null:
			var spot_lbl := "广场中央 2×2" if on_plaza else "草地 3×3"
			var verb := "迁移搭档小屋" if is_reloc else "安放搭档小屋"
			var banner_txt := "%s · %s  [左键]放置 [WASD]移镜头 [右键]取消" % [verb, spot_lbl] if ok else "%s · %s" % [verb, reason]
			ui_root.hud.set_building_place_banner({"valid": ok, "text": banner_txt})
	elif bkind == "move_home":
		var chk := home.renovation.relocation_site(home, tile_map, onboarding, site)
		var reason := String(chk.get("reason", ""))
		_building_place_mode.merge({"site": site, "valid": chk.ok, "reason": reason}, true)
		var bp := home.renovation.get_effective_blueprint_readonly(home.stage, home.roof_color)
		world_props.show_home_ghost(site, bp, chk.ok)
		if ui_root != null and ui_root.hud != null:
			ui_root.hud.set_building_place_banner({"valid": chk.ok, "text": "住宅迁移 · 免费  [左键]放置 [右键]取消" if chk.ok else reason})
	elif bkind == "player_tent":
		var ok := IsleOnboardingScript.can_pitch_tent_at(tile_map, site.x, site.y)
		var reason := "" if ok else _explain_tent_invalid_reason(tile_map, site)
		_building_place_mode["site"] = site
		_building_place_mode["on_plaza"] = false
		_building_place_mode["valid"] = ok
		_building_place_mode["reason"] = reason
		if ok and bool(_building_place_mode.get("had_error_toast", false)) and ui_root != null:
			_building_place_mode["had_error_toast"] = false
			ui_root.clear_toast()
		world_props.show_tent_ghost(site, ok)
		if ui_root != null and ui_root.hud != null:
			var banner_txt := "露营帐篷 · 3×3 草地  [左键]放置 [WASD]移镜头 [右键]取消" if ok else "露营帐篷 · %s" % reason
			ui_root.hud.set_building_place_banner({"valid": ok, "text": banner_txt})


func _begin_building_place_mode(kind: String, is_relocate: bool = false, prefer_plaza: bool = false, slot_idx: int = -1) -> void:
	if tile_map == null or world_props == null:
		return
	if is_away_from_main_island():
		ui_root.show_toast("回家后再进行建筑选址")
		return
	if _is_player_resting() or _is_player_seated():
		ui_root.show_toast("需先起身")
		return
	if is_interior_active():
		ui_root.show_toast("请先走到户外再选择建筑位置")
		return
	if swim_state != null and swim_state.is_in_water():
		ui_root.show_toast("请先登上沙滩再选择建筑位置")
		return
	if kind == "partner_cabin" and (not villagers.manager_only or (not is_relocate and not villagers.cabin_pending)):
		return
	if kind == "player_tent" and not onboarding.tent_pending:
		return
	if ui_root != null:
		ui_root.close_all_modals(true)
	if player_controller != null:
		player_controller.cancel_click_walk(true)
	var style_idx := int((villagers.roster.get(IsleVillagersScript.MANAGER_ID, {}) as Dictionary).get("house_style_idx", 0)) if villagers != null else 0
	_building_place_mode = {
		"kind": kind,
		"is_relocate": is_relocate,
		"move_yard": true,
		"slot_idx": slot_idx,
		"site": Vector2i(-1, -1),
		"on_plaza": false,
		"valid": false,
		"reason": "",
		"style_idx": style_idx,
	}
	# Choose a sensible initial preview site so the ghost appears immediately before the mouse even moves!
	var init_hover_cell := get_player_cell() - Vector2i(0, 2)
	if kind == "partner_cabin":
		var pslot := tile_map.get_plaza_cabin_cell()
		var ignore_pid := ("vhouse_%s" % IsleVillagersScript.MANAGER_ID) if is_relocate else ""
		var plaza_ok := bool(IsleVillagersScript.can_place_partner_cabin_at(tile_map, pslot.x, pslot.y, ignore_pid).get("ok", false))
		var pc := get_player_cell()
		var near_plaza := Vector2(pc - (pslot + Vector2i(1, 2))).length() <= 6.5
		if (prefer_plaza or near_plaza) and plaza_ok:
			init_hover_cell = pslot + Vector2i(1, 1)
		else:
			var g_site := _find_partner_cabin_site_near_player(is_relocate, 6)
			if g_site.x >= 0:
				init_hover_cell = g_site + Vector2i(1, 1)
			elif plaza_ok:
				init_hover_cell = pslot + Vector2i(1, 1)
	elif kind == "move_home":
		var fp := _get_player_house_footprint()
		init_hover_cell = onboarding.player_tent_cell + Vector2i(int(fp.w) / 2, int(fp.h) / 2)
	else:
		var t_site := _find_pitch_tent_site_near_player()
		if t_site.x >= 0:
			init_hover_cell = t_site + Vector2i(1, 1)
	player_controller.set_building_placement(true)
	var initial := _building_footprint(init_hover_cell)
	_frame_building_preview_camera(initial.position, initial.size.x, initial.size.y)
	if player_controller.building_pointer_inside(get_viewport().get_mouse_position()):
		_update_building_place_hover(init_hover_cell)
	else:
		_clear_building_preview()
	ValleyPocketUiTheme.play_sfx("open", self)


func _commit_building_place_at_cursor() -> Dictionary:
	if _building_place_mode.is_empty():
		return {"ok": false, "reason": "not_placing"}
	if not _building_place_mode.has("footprint") or not player_controller.building_site_visible(_building_place_mode.footprint):
		_clear_building_preview()
		return {"ok": false, "reason": "outside_view"}
	if not bool(_building_place_mode.get("valid", false)):
		ValleyPocketUiTheme.play_sfx("deny", self)
		if ui_root != null:
			var err_reason := String(_building_place_mode.get("reason", ""))
			_building_place_mode["had_error_toast"] = true
			ui_root.show_toast(err_reason if not err_reason.is_empty() else "此处空间不足")
		return {"ok": false, "reason": "invalid_site"}
	var bkind := String(_building_place_mode.get("kind", ""))
	var is_reloc := bool(_building_place_mode.get("is_relocate", false))
	var site: Vector2i = _building_place_mode.get("site", Vector2i(-1, -1)) as Vector2i
	if bkind == "partner_cabin":
		var res := _do_place_partner_cabin(site, is_reloc)
		if bool(res.get("ok", false)):
			cancel_building_place_mode(true)
		return res
	if bkind == "move_home":
		var res := session.commit_op("player", "relocate_home", func() -> Dictionary:
			return home.renovation.relocate_home(home, tile_map, onboarding, site, _building_place_mode.get("move_yard", true))
		)
		if res.ok:
			cancel_building_place_mode(true)
			if Rect2i(site.x, site.y, res.entry.w, res.entry.h).has_point(get_player_cell()):
				teleport_player_to_cell(site + Vector2i(int(res.entry.w) / 2, res.entry.h))
			_refresh_after_house_visual_change(true)
			ui_root.show_toast(res.yard.get("message", "住宅迁移完成"))
		else:
			ui_root.show_toast(String(res.get("reason", "迁移失败")))
		return res
	if bkind == "player_tent":
		var origin_pc := get_player_cell()
		if Rect2i(site.x, site.y, 3, 3).has_point(origin_pc):
			teleport_player_to_cell(site + Vector2i(1, 3))
		var pitch_ok := _do_pitch_tent(site)
		if pitch_ok:
			cancel_building_place_mode(true)
		return {"ok": pitch_ok, "site": site}
	return {"ok": false, "reason": "unknown_kind"}


func cancel_building_place_mode(silent: bool = false) -> void:
	if _building_place_mode.is_empty():
		return
	_building_place_mode.clear()
	player_controller.set_building_placement(false)
	if world_props != null:
		world_props.hide_home_ghost()
		world_props.hide_tent_ghost()
		world_props.hide_partner_cabin_ghost()
	if ui_root != null and ui_root.hud != null:
		ui_root.hud.set_building_place_banner({})


func _open_partner_cabin_placement(prefer_plaza: bool = false, is_relocate: bool = false, _force_off_plaza: bool = false) -> void:
	_begin_building_place_mode("partner_cabin", is_relocate, prefer_plaza)


func _do_place_partner_cabin(site: Vector2i, is_relocate: bool = false) -> Dictionary:
	var res := session.commit_op("player", "relocate_partner_cabin" if is_relocate else "place_partner_cabin", func() -> Dictionary:
		const Yard = preload("res://scripts/isle/world/isle_personal_yard.gd")
		var before := Yard.capture(tile_map, "partner", is_relocate and _building_place_mode.get("move_yard", true))
		var result := villagers.place_partner_cabin(tile_map, pockets, site.x, site.y, is_relocate)
		if result.ok:
			result.yard = Yard.finish(tile_map, home, before, villagers)
		return result
	)
	if not bool(res.get("ok", false)):
		var ignore_pid := ("vhouse_%s" % IsleVillagersScript.MANAGER_ID) if is_relocate else ""
		var err_c := _explain_partner_cabin_invalid_reason(tile_map, site, String(res.get("reason", "")), ignore_pid)
		if not _building_place_mode.is_empty():
			_building_place_mode["had_error_toast"] = true
		ui_root.show_toast(err_c)
		return res
	if ui_root != null:
		ui_root.clear_toast()
	var bw := int(res.get("w", 3))
	var bh := int(res.get("h", 3))
	var pc_now := get_player_cell()
	if Rect2i(site.x, site.y, bw, bh).has_point(pc_now):
		var door_pos := _find_building_front_door_pos(tile_map, site.x, site.y, bw, bh)
		teleport_player_to_cell(IsleTileMapScript.world_to_cell(door_pos.x, door_pos.z))
	tile_nav.setup(tile_map)
	if sea_field != null:
		sea_field.rebuild(tile_map, tile_nav)
	world_props.hide_partner_cabin_ghost()
	world_props.rebuild_landmarks(onboarding, town_hall, villagers)
	var site_acre := IsleTileMapScript.cell_to_acre(site.x, site.y)
	world_props.sync_active_props(site_acre, 2, true)
	world_props.spawn_building_ceremony_fx(tile_map.cell_center_world(site.x + int(bw / 2), site.y + int(bh / 2)))
	if autonomy != null and clock != null:
		var dt_c := clock.get_datetime()
		autonomy.send_to_cabin(IsleVillagersScript.MANAGER_ID, villagers, tile_map, tile_nav, world_props, clock.get_current_day_key(), int(dt_c.get("hour", 10)))
	_sync_world_visual_hooks()
	ValleyPocketUiTheme.play_sfx("success", self)
	ui_root.refresh_all_views()
	if res.get("yard", {}).has("message"):
		ui_root.show_toast(res.yard.message)
	return res


func _find_pitch_tent_site_near_player() -> Vector2i:
	var pc := get_player_cell()
	var preferred := pc - Vector2i(1, 3)
	if IsleOnboardingScript.can_pitch_tent_at(tile_map, preferred.x, preferred.y):
		return preferred
	var fdir := _get_facing_cell_dir()
	var focus_site := pc + fdir * 2 - Vector2i(1, 1)
	var allow_v: bool = player_controller != null and player_controller.allow_vault_nav
	var allow_l: bool = player_controller != null and player_controller.allow_ladder_nav
	var pc_walkable: bool = tile_nav != null and tile_nav.is_walkable(pc.x, pc.y)
	var best_site := Vector2i(-1, -1)
	var best_score := INF
	for dz in range(-4, 3):
		for dx in range(-3, 4):
			var cand := Vector2i(pc.x - 1 + dx, pc.y - 1 + dz)
			var d_focus := Vector2(cand - focus_site).length()
			var d_pref := Vector2(cand - preferred).length()
			var score := d_focus * 0.65 + d_pref * 0.35
			if score >= best_score:
				continue
			if not IsleOnboardingScript.can_pitch_tent_at(tile_map, cand.x, cand.y):
				continue
			var door := cand + Vector2i(1, 3)
			if tile_nav != null and pc_walkable and pc != door:
				if not tile_nav.are_cells_connected(pc, door, allow_v, allow_l):
					continue
			best_score = score
			best_site = cand
	return best_site


func _do_pitch_tent(tc: Vector2i) -> bool:
	var res := session.commit_op("player", "pitch_tent", func() -> Dictionary:
		return onboarding.pitch_player_tent(tile_map, pockets, nook_miles, tc.x, tc.y)
	)
	if not bool(res.get("ok", false)):
		var rr := String(res.get("reason", ""))
		if not _building_place_mode.is_empty():
			_building_place_mode["had_error_toast"] = true
		if rr == "pocket_full_for_gifts":
			ui_root.show_toast("口袋已满")
		else:
			ui_root.show_toast(_explain_tent_invalid_reason(tile_map, tc))
		return false
	if ui_root != null:
		ui_root.clear_toast()
	ValleyPocketUiTheme.play_sfx("success", self)
	var tent_acres: Array = []
	for dz_a in range(4):
		for dx_a in range(3):
			var ac := IsleTileMapScript.cell_to_acre(tc.x + dx_a, tc.y + dz_a)
			if not tent_acres.has(ac):
				tent_acres.append(ac)
	tile_nav.patch_acres(tent_acres)
	world_props.hide_tent_ghost()
	world_props.sync_active_props(IsleTileMapScript.cell_to_acre(tc.x, tc.y), 1, true)
	ui_root.refresh_all_views()
	if villagers.manager_only:
		_sync_world_visual_hooks()
		return true
	ui_root.open_dialogue([
		{"speaker_id": "steward_mai", "text": "漂亮的露营选址！行军床和露营灯已经放进你的口袋啦。"},
		{"speaker_id": "steward_mai", "text": "接下来收集 10 根树枝和 6 个%s回广场找我，我们一起点起迎新篝火！" % db.get_item_name(onboarding.native_fruit)},
	])
	return true


func _on_island_named(chosen_name: String) -> void:
	var res := session.commit_op("player", "name_island", func() -> Dictionary:
		tile_map.island_name = chosen_name
		return onboarding.complete_naming_ceremony(chosen_name, nook_miles)
	)
	if not bool(res.get("ok", false)):
		ui_root.show_toast("岛屿命名保存失败，请重试")
		return
	ui_root.onboarding_ui.close_ui()
	_play_world_foley("inauguration_chord")
	ui_root.refresh_all_views()
	ui_root.open_dialogue([
		{"speaker_id": "steward_mai", "text": "全票通过！从今晚起，这里就是「%s」啦！干杯！" % onboarding.island_name},
		{"speaker_id": "steward_mai", "text": "夜深了，回你的露营帐篷好好休息吧，明早见！"},
	])


func _do_sleep_into_day2() -> void:
	var mode_chk := _require_land_mode(true, false)
	if not bool(mode_chk.get("ok", false)):
		ui_root.show_toast("请先上岸再回帐篷休息")
		return
	var res := session.commit_op("player", "sleep_day1_to_day2", func() -> Dictionary:
		clock.advance_to_next_morning(8)
		var ev := clock.evaluate_rollover()
		IsleDayRolloverScript.apply_rollover_days(clock, tile_map, trees, nook_miles, db, session.world_seed, ev, rocks_dig, sky_gifts, diy, _m3_bundle())
		var w_r := onboarding.wake_up_day2(wallet)
		villagers.ensure_m4_bootstrap(db, tile_map)
		IsleDayRolloverScript.ensure_m5_bootstrap(clock, db, session.world_seed, _m3_bundle(), tile_map, _get_player_base_recipe(onboarding.player_preset))
		IsleDayRolloverScript.ensure_m6_bootstrap(db, _m3_bundle(), tile_map)
		IsleDayRolloverScript.ensure_m7_bootstrap(clock, db, _m3_bundle(), tile_map, get_player_cell())
		return w_r
	)
	if not bool(res.get("ok", false)):
		ui_root.show_toast("入睡存档保存失败，请稍后重试")
		return
	if game != null and game.has_method("set_solar_hour"):
		game.call("set_solar_hour", clock.get_hour_float())
	world_props.rebuild_landmarks(onboarding, town_hall, villagers)
	_sync_main_island_npcs()
	var pc := get_player_cell()
	world_props.sync_active_props(IsleTileMapScript.cell_to_acre(pc.x, pc.y), 1, true)
	world_props.sync_m5_world_effects(diving, designs)
	ui_root.refresh_all_views()
	ui_root.open_dialogue([
		{"speaker_id": "steward_mai", "text": "早安，%s！欢迎迎来「%s」崭新的清晨！" % [onboarding.player_name, onboarding.island_name]},
		{"speaker_id": "steward_mai", "text": "这是专属岛民的「掌机」，地图、护照与生活印记都已经装好，左上角随时能打开。"},
		{"speaker_id": "steward_mai", "text": "另外，这次移居套餐的费用是 49,800 G——也可以用 5,000 印记轻松结清，慢慢享受海岛生活吧！"},
	])


func wear_pocket_garment(slot_idx: int) -> Dictionary:
	var wg_sd := pockets.get_slot(slot_idx)
	var wg_iid := String(wg_sd.get("id", ""))
	if tile_map != null and tile_map.is_lake() and wg_iid in IsleClosetScript.WETSUIT_IDS:
		return {"ok": false, "reason": "lake_no_diving"}
	var wg_def := db.get_item(wg_iid)
	var wslot := String(wg_def.get("wearable_slot", "outfit" if wg_iid in IsleClosetScript.WETSUIT_IDS else ""))
	var gid := String(wg_def.get("garment_id", wg_iid))
	if wslot.is_empty() or gid.is_empty():
		return {"ok": false, "reason": "not_wearable"}
	var wg_meta: Variant = wg_sd.get("meta", {})
	var dye := int((wg_meta as Dictionary).get("dye", 0)) if (wg_meta is Dictionary) else 0
	if dye < 0 or dye >= IsleClosetScript.Maker.DYES.size():
		return {"ok": false, "reason": "invalid_dye"}
	closet.grant_garment(gid, dye)
	var eq_g := closet.equip_garment(wslot, gid, dye)
	if not bool(eq_g.get("ok", false)):
		return eq_g
	pockets.remove_slot(slot_idx, 1)
	return {"ok": true, "item_id": wg_iid, "garment_id": gid, "slot": wslot, "dye": dye}


func _on_pocket_action(action: String, slot_idx: int, extra: Dictionary) -> void:
	if action == "drop_blocked_toast":
		var b_msg := String(extra.get("toast", "")).strip_edges()
		if not b_msg.is_empty() and ui_root != null:
			ui_root.show_toast(b_msg)
		return
	var is_indoor := is_interior_active()
	var is_swim := swim_state != null and swim_state.is_in_water()
	var is_rest := _is_player_resting()
	var is_seated := _is_player_seated()
	if is_rest and action in ["equip", "unequip", "eat", "drop", "place", "place_3d", "scatter_bait", "bury_bells", "plant", "pitch_tent", "place_partner_cabin", "wear_wetsuit", "wear_garment", "place_tailor_kit", "apply_compost", "open_airport", "use_medicine"]:
		ui_root.show_toast("需先起身")
		return
	if is_seated and action in ["drop", "place", "place_3d", "scatter_bait", "bury_bells", "plant", "pitch_tent", "place_partner_cabin", "wear_wetsuit", "place_tailor_kit", "apply_compost"]:
		ui_root.show_toast("需先起身")
		return
	if is_swim and action in ["equip", "unequip", "drop", "place", "place_3d", "scatter_bait", "bury_bells", "plant", "pitch_tent", "place_partner_cabin", "wear_wetsuit", "wear_garment", "place_tailor_kit", "apply_compost", "open_airport"]:
		ui_root.show_toast("需先上岸")
		return
	if action == "open_airport":
		if ui_root != null:
			if ui_root.has_modal_built("pocket_modal") and ui_root.pocket_modal.is_open:
				ui_root.pocket_modal.close_modal()
			_try_open_airport()
		return
	if action in ["tabletop_play", "tabletop_inspect"]:
		var tt_sd := pockets.get_slot(slot_idx)
		var tt_meta: Dictionary = tt_sd.get("meta", {}) as Dictionary if (tt_sd.get("meta") is Dictionary) else {}
		var tt_bid := _resolve_tabletop_box_id_from_placement(String(tt_sd.get("id", "")), tt_meta)
		if ui_root != null and ui_root.has_modal_built("pocket_modal") and ui_root.pocket_modal.is_open:
			ui_root.pocket_modal.close_modal()
		if action == "tabletop_inspect" and not tt_bid.is_empty():
			var bmeta: Dictionary = ugc_registry.get_tabletop_box_meta(tt_bid) if ugc_registry != null else {}
			var can_ed := bool(bmeta.get("can_edit", false))
			var lic_t := String(bmeta.get("license", "play_only"))
			if can_ed:
				ui_root.open_tabletop_studio("edit", tt_bid)
			elif lic_t == "allow_remix":
				ui_root.open_tabletop_studio("remix", tt_bid)
			else:
				open_tabletop_hub(tt_bid)
		else:
			open_tabletop_hub(tt_bid)
		return
	if is_indoor and action in ["place", "place_3d"]:
		if interior_stage != null and bool(interior_stage.current_spec.get("editable", false)) and ui_root != null:
			ui_root.open_decor_mode()
			if ui_root.decor_ui != null and ui_root.decor_ui.has_method("begin_place_from_pocket_slot"):
				ui_root.decor_ui.call("begin_place_from_pocket_slot", slot_idx)
		elif ui_root != null:
			ui_root.show_toast("这里不能摆放")
		return
	if is_indoor and action in ["drop", "scatter_bait", "bury_bells", "plant", "pitch_tent", "place_partner_cabin", "place_tailor_kit", "apply_compost"]:
		ui_root.show_toast("需到户外使用")
		return
	if is_on_harbor() and action == "harbor_place":
		if _harbor_shared_items != null:
			var hp_r: Dictionary = harbor_shared_items.place_furniture_from_pocket(slot_idx, get_player_cell(), _get_facing_cell_dir())
			if bool(hp_r.get("ok", false)):
				ValleyPocketUiTheme.play_sfx("confirm", self)
				if ui_root != null:
					if ui_root.has_modal_built("pocket_modal") and ui_root.pocket_modal.is_open:
						ui_root.pocket_modal.close_modal()
					ui_root.refresh_all_views()
					ui_root.show_toast("已在海港摆好家具")
			else:
				ValleyPocketUiTheme.play_sfx("deny", self)
				if ui_root != null:
					ui_root.show_toast(String(hp_r.get("toast", "此处无法摆放家具")))
		return
	if is_multiplayer_active() and (action == "harbor_drop" or (is_home_multiplayer() and action == "drop")):
		if _harbor_shared_items != null:
			var hd_r: Dictionary = harbor_shared_items.drop_gift_from_pocket(slot_idx, get_player_cell(), _get_facing_cell_dir())
			if bool(hd_r.get("ok", false)):
				ValleyPocketUiTheme.play_sfx("confirm", self)
				_sync_player_handheld_prop()
				if ui_root != null:
					if not bool(extra.get("keep_open", false)) and ui_root.has_modal_built("pocket_modal") and ui_root.pocket_modal.is_open:
						ui_root.pocket_modal.close_modal()
					ui_root.refresh_all_views()
					ui_root.show_toast("已将礼物放在地面")
			else:
				ValleyPocketUiTheme.play_sfx("deny", self)
				if ui_root != null:
					ui_root.show_toast(String(hd_r.get("toast", "该物品无法放在地上")))
		return
	if is_on_harbor() and action in ["place", "place_3d", "drop", "plant", "bury_bells", "apply_compost", "pitch_tent", "place_partner_cabin", "place_tailor_kit"]:
		if ui_root != null:
			ui_root.show_toast("海港暂不支持摆放、栽种或丢弃物品")
		return
	if action == "drop" and pockets.is_slot_locked(slot_idx):
		ValleyPocketUiTheme.play_sfx("deny", self)
		if ui_root != null:
			ui_root.show_toast("已锁定的物品不可丢弃")
		return
	if action == "drop" and String(pockets.get_slot(slot_idx).get("id", "")) in ["camp_tent_kit", "partner_cabin_kit", "harbor_pass"]:
		if ui_root != null:
			ui_root.show_toast("重要通行物品不可丢弃")
		return
	if action == "place_partner_cabin" and villagers.manager_only and villagers.cabin_pending:
		if String(pockets.get_slot(slot_idx).get("id", "")) != "partner_cabin_kit":
			return
		_open_partner_cabin_placement(false, false)
		return
	if action == "pitch_tent" and onboarding.tent_pending:
		if String(pockets.get_slot(slot_idx).get("id", "")) != "camp_tent_kit":
			return
		_begin_building_place_mode("player_tent", false, false, slot_idx)
		return
	if is_visiting_home() and action in ["place","place_3d"]:
		if home_visit.tier == "full":
			if not home_visit.ops.can_guest_place_pocket_slot(slot_idx):
				if ui_root != null:
					ui_root.show_toast("该物品受保护或不支持做客摆放")
				ValleyPocketUiTheme.play_sfx("deny", self)
				return
			var selected := pockets.get_slot(slot_idx)
			ui_root.open_outdoor_decor_place(slot_idx,String(selected.get("id","")),String(selected.get("variant","")))
		else:
			ui_root.show_toast("需要主人开放共同布置")
		return
	if action == "place_3d":
		if is_away_from_main_island():
			action = "place"
		else:
			var p3_sd := pockets.get_slot(slot_idx)
			if not p3_sd.is_empty() and ui_root != null:
				ui_root.open_outdoor_decor_place(slot_idx, String(p3_sd.get("id", "")), String(p3_sd.get("variant", "")))
			return
	var pc := get_player_cell()
	var fdir := _get_facing_cell_dir()
	var pre_act_slot := pockets.get_slot(slot_idx)
	var pre_eat_slot := pre_act_slot if action == "eat" else {}
	var defer_pocket_io: bool = action in ["toggle_lock", "sort", "equip", "unequip", "split_one", "split_slot", "move_slot", "drop", "place", "scatter_bait"]
	var res := session.commit_op("player", "pocket_%s" % action, func() -> Dictionary:
		if is_swim and action in ["equip", "unequip", "drop", "place", "place_3d", "scatter_bait", "bury_bells", "plant", "pitch_tent", "wear_wetsuit", "wear_garment", "place_tailor_kit", "apply_compost"]:
			return {"ok": false, "reason": "player_swimming"}
		if is_indoor and action in ["drop", "place", "place_3d", "scatter_bait", "bury_bells", "plant", "pitch_tent", "place_tailor_kit", "apply_compost"]:
			return {"ok": false, "reason": "outdoor_only_action"}
		match action:
			"toggle_lock":
				var item := pockets.get_slot(slot_idx)
				if item.is_empty() or not villagers.manager_only:
					return {"ok": false, "reason": "empty_slot"}
				var meta: Dictionary = item.get("meta", {})
				if meta.get("locked", false):
					meta.erase("locked")
				else:
					meta["locked"] = true
				item["meta"] = meta
				pockets.edit_slots()[slot_idx] = item
				return {"ok": true}
			"sort":
				pockets.sort_pockets()
				return {"ok": true}
			"equip":
				_active_cafe_dine_in_prop = ""
				_active_cafe_dine_in_timer = 0.0
				return {"ok": pockets.equip_slot(slot_idx)}
			"unequip":
				_active_cafe_dine_in_prop = ""
				_active_cafe_dine_in_timer = 0.0
				pockets.unequip()
				return {"ok": true}
			"eat":
				_active_cafe_dine_in_prop = ""
				_active_cafe_dine_in_timer = 0.0
				if villagers.manager_only:
					return villagers.life.eat(self, slot_idx, pockets.get_slot(slot_idx), false)
				return trees.eat_from_pocket(slot_idx)
			"split_one":
				return pockets.split_one(slot_idx)
			"split_slot":
				return pockets.split_slot(slot_idx, int(extra.get("qty", 1)), int(extra.get("target_slot", -1)))
			"move_slot":
				return pockets.move_or_merge_slot(slot_idx, int(extra.get("target_slot", -1)))
			"drop":
				return trees.drop_from_pocket(slot_idx, pc, fdir)
			"place":
				var pl_sd := pockets.get_slot(slot_idx)
				if String(pl_sd.get("id", "")) == IsleFishingScript.LAKE_CREEL_ITEM_ID:
					if is_away_from_main_island():
						return {"ok": false, "reason": "on_mystery_tour"}
					var cr_cell := pc + fdir
					var cr_r := IsleFishingScript.place_lake_creel(cr_cell, tile_map, clock.get_current_day_key())
					if bool(cr_r.get("ok", false)):
						var cr_pid := String(cr_r.get("pid", ""))
						if not cr_pid.is_empty() and tile_map.placements.has(cr_pid):
							var cr_e := (tile_map.placements[cr_pid] as Dictionary).duplicate(true)
							var cr_m: Dictionary = cr_e.get("meta", {}) as Dictionary if (cr_e.get("meta") is Dictionary) else {}
							cr_e["meta"] = IsleTreesScript.preserve_harbor_gift_meta(pl_sd.get("meta", {}) as Dictionary if (pl_sd.get("meta") is Dictionary) else {}, cr_m)
							tile_map.update_placement(cr_pid, cr_e)
						pockets.remove_slot(slot_idx, 1)
					return cr_r
				return trees.place_furniture_from_pocket(slot_idx, pc, fdir)
			"open_bag":
				return pockets.open_bells_bag(slot_idx, wallet)
			"redeem_voucher":
				var v_sd := pockets.get_slot(slot_idx)
				if String(v_sd.get("id", "")) != "bell_voucher":
					return {"ok": false, "reason": "not_voucher"}
				pockets.remove_slot(slot_idx, 1)
				wallet.credit_bells(3000, true)
				return {"ok": true, "amount": 3000}
			"split_bells":
				return pockets.split_bells_bag(int(extra.get("amount", 1000)), wallet)
			"learn_recipe":
				return diy.learn_card_from_pocket(pockets, slot_idx, nook_miles)
			"register_record":
				return concert.register_record_from_pocket(slot_idx, pockets, db)
			"open_present":
				return sky_gifts.open_present(slot_idx, pockets, wallet, diy, db, session.world_seed, seasonal_events, clock)
			"scatter_bait":
				var on_harbor_sb := is_on_harbor()
				var dt_b = harbor_excursion.get_harbor_datetime() if on_harbor_sb else clock.get_datetime()
				var hemi_sb := HARBOR_HEMISPHERE_CONST if on_harbor_sb else clock.hemisphere
				return fishing.scatter_bait(pc, fdir, _active_outdoor_map(), pockets, db, hemi_sb, int(dt_b.get("month", 6)), int(dt_b.get("hour", 10)), is_currently_raining(), session.world_seed)
			"prep_fresh":
				var dt_pf: Dictionary = clock.get_datetime() if clock != null else {"month": 6}
				var amap_pf := _active_outdoor_map()
				return IsleFoodEcologyScript.prep_live_critter_from_pocket(
					slot_idx,
					pockets,
					db,
					clock.get_season_id() if clock != null else "",
					int(dt_pf.get("month", 6)),
					clock.hemisphere if clock != null else "north",
					amap_pf != null and amap_pf.is_lake()
				)
			"spoiled_to_compost":
				return IsleFoodEcologyScript.convert_spoiled_to_compost(slot_idx, pockets)
			"spoiled_to_bait":
				return IsleFoodEcologyScript.convert_spoiled_to_bait(slot_idx, pockets)
			"discard_spoiled":
				return IsleFoodEcologyScript.discard_spoiled_slot(slot_idx, pockets)
			"apply_compost":
				return _apply_compost_from_pocket_tx(slot_idx, pc, fdir)
			"use_medicine":
				return bugs.use_medicine(slot_idx, pockets)
			"plant":
				var amap_pl := _active_outdoor_map()
				var p_cell := pc + fdir
				var slot_iid := String(pockets.get_slot(slot_idx).get("id", ""))
				if slot_iid == "gyroid_fragment":
					var found_h := Vector2i(-1, -1)
					for hc in [pc + fdir, pc + Vector2i(0, 1), pc + Vector2i(0, -1), pc + Vector2i(-1, 0), pc + Vector2i(1, 0)]:
						if String(amap_pl.get_ground_placement_at(hc.x, hc.y).get("kind", "")) == "hole":
							found_h = hc
							break
					if found_h.x >= 0:
						p_cell = found_h
				else:
					var is_non_block := (db != null and db.get_item_category(slot_iid) in ["seed", "flower"]) or IsleFarmingScript.crop_type_for_plantable_item(slot_iid, db) != ""
					if is_non_block and (not amap_pl.in_bounds(p_cell.x, p_cell.y) or amap_pl.get_ground(p_cell.x, p_cell.y) != IsleTileMapScript.Ground.GRASS or not amap_pl.get_any_placement_at(p_cell.x, p_cell.y).is_empty()):
						if amap_pl.get_ground(pc.x, pc.y) == IsleTileMapScript.Ground.GRASS and amap_pl.get_any_placement_at(pc.x, pc.y).is_empty():
							p_cell = pc
				return rocks_dig.plant_from_pocket(slot_idx, p_cell, amap_pl, pockets, db, nook_miles, pc, flora_genetics, farming, gyroids, session.world_seed, clock.get_current_day_key(), is_currently_raining())
			"bury_bells":
				var gh_pid := _find_adjacent_glow_hole(pc, fdir)
				if gh_pid.is_empty():
					return {"ok": false, "reason": "no_glow_hole"}
				return rocks_dig.bury_bells_in_glow_hole(gh_pid, slot_idx, _active_outdoor_map(), pockets, db, session.world_seed, pc)
			"pitch_tent":
				return {"ok": true, "close_and_pitch": true}
			"wear_wetsuit":
				if tile_map != null and tile_map.is_lake():
					return {"ok": false, "reason": "lake_no_diving"}
				var ws_sd := pockets.get_slot(slot_idx)
				var ws_id := String(ws_sd.get("id", ""))
				if not (ws_id in IsleClosetScript.WETSUIT_IDS):
					return {"ok": false, "reason": "not_wetsuit"}
				closet.grant_garment(ws_id, 0)
				var eq_w := closet.equip_garment("outfit", ws_id, 0)
				if not bool(eq_w.get("ok", false)):
					return eq_w
				pockets.remove_slot(slot_idx, 1)
				return {"ok": true, "wetsuit_id": ws_id}
			"wear_garment":
				return wear_pocket_garment(slot_idx)
			"place_tailor_kit":
				if is_away_from_main_island():
					return {"ok": false, "reason": "on_mystery_tour"}
				return tailor.place_tailor_site(pockets, tile_map, clock.get_current_day_key(), pc)
			_:
				return {"ok": false, "reason": "unknown_action"}
	, "", {}, defer_pocket_io)
	if bool(res.get("close_and_pitch", false)):
		ui_root.close_all_modals()
		_on_world_interact()
		return
	if bool(res.get("ok", false)):
		var act_iid := String(pre_act_slot.get("id", ""))
		var act_var := String(pre_act_slot.get("variant", ""))
		var amap_pa := _active_outdoor_map()
		var front_c := pc + fdir
		var front_wp := amap_pa.cell_center_world(front_c.x, front_c.y) if (amap_pa != null and amap_pa.in_bounds(front_c.x, front_c.y)) else Vector3.ZERO
		if action == "eat":
			var eat_iid := String(res.get("item_id", pre_eat_slot.get("id", "")))
			var eat_w_id := _resolve_live_weather_id()
			var eat_rain := is_currently_raining_liquid()
			food_ecology.apply_eat_buff(eat_iid, pre_eat_slot, db, eat_w_id, eat_rain)
			if fishing != null:
				var bonus_e := food_ecology.get_fishing_bite_bonus_sec()
				fishing.set_breezy_pace(food_ecology.get_buff_resonance() == "breezy_pace")
				if bonus_e > 0.0:
					fishing.set_bite_bonus_sec(bonus_e)
			play_actor_interaction(player_actor, "eat_item", Vector3.ZERO, eat_iid, act_var, "eat")
		elif action == "drop":
			var dc_p: Vector2i = res.get("cell", front_c) as Vector2i
			var d_wp := (amap_pa.cell_center_world(dc_p.x, dc_p.y) if (amap_pa != null and amap_pa.in_bounds(dc_p.x, dc_p.y)) else front_wp) + Vector3(0.0, 0.16, 0.0)
			play_actor_interaction(player_actor, "drop_item", d_wp, act_iid, act_var, "drop")
		elif action in ["open_present", "open_bag"]:
			play_actor_interaction(player_actor, "present_item")
		elif action == "prep_fresh":
			ValleyPocketUiTheme.play_sfx("confirm", self)
		elif action == "spoiled_to_compost":
			ValleyPocketUiTheme.play_sfx("success", self)
		elif action == "spoiled_to_bait":
			ValleyPocketUiTheme.play_sfx("success", self)
		elif action == "discard_spoiled":
			ValleyPocketUiTheme.play_sfx("confirm", self)
		elif action == "apply_compost":
			play_actor_interaction(player_actor, "place_item", front_wp, "compost_mulch", "", "place")
			ValleyPocketUiTheme.play_sfx("success", self)
			_play_world_foley("wood_tap")
		elif action == "redeem_voucher":
			ValleyPocketUiTheme.play_sfx("success", self)
		elif action == "learn_recipe":
			play_actor_interaction(player_actor, "present_item")
			var rec := db.get_recipe(String(res.get("recipe_id", "")))
			ui_root.show_toast("学会配方：%s" % db.get_item_name(String(rec.get("output", ""))))
		elif action == "register_record":
			play_actor_interaction(player_actor, "present_item")
			ValleyPocketUiTheme.play_sfx("success", self)
			var sdef_r := db.get_song_def(String(res.get("song_id", "")))
			ui_root.show_toast("已收录唱片：%s" % String(sdef_r.get("title", "新曲目")))
		elif action == "scatter_bait":
			play_actor_interaction(player_actor, "drop_item", front_wp, "fish_bait", "", "drop")
			_play_world_foley("bait_scatter")
		elif action == "use_medicine":
			play_actor_interaction(player_actor, "eat_item", Vector3.ZERO, act_iid, "", "eat")
			ValleyPocketUiTheme.play_sfx("success", self)
			if player_actor != null:
				player_actor.show_pixel_bubble("sparkle", "", 2.0)
		elif action == "place":
			var plc_c: Vector2i = res.get("cell", front_c) as Vector2i
			var plc_wp := (amap_pa.cell_center_world(plc_c.x, plc_c.y) if (amap_pa != null and amap_pa.in_bounds(plc_c.x, plc_c.y)) else front_wp) + Vector3(0.0, 0.16, 0.0)
			play_actor_interaction(player_actor, "place_item", plc_wp, act_iid, act_var, "place")
			_play_world_foley("furniture_pop")
			var p_acres: Array = res.get("touched_acres", [IsleTileMapScript.cell_to_acre(pc.x, pc.y)]) as Array
			var away_p := is_away_from_main_island()
			var nav_p: IsleTileNavScript = _active_outdoor_nav()
			if nav_p != null:
				nav_p.patch_acres(p_acres)
			if not away_p and sea_field != null:
				sea_field.rebuild(tile_map, tile_nav)
		elif action == "wear_garment":
			ValleyPocketUiTheme.play_sfx("confirm", self)
			_refresh_player_closet_appearance()
		elif action == "plant":
			var pl_c: Vector2i = res.get("cell", front_c) as Vector2i
			var pl_wp := (amap_pa.cell_center_world(pl_c.x, pl_c.y) if (amap_pa != null and amap_pa.in_bounds(pl_c.x, pl_c.y)) else front_wp) + Vector3(0.0, 0.14, 0.0)
			play_actor_interaction(player_actor, "place_item", pl_wp, act_iid, act_var, "place")
			_play_world_foley("wood_tap")
			ValleyPocketUiTheme.play_sfx("success", self)
			tile_nav.patch_acre(IsleTileMapScript.cell_to_acre(pc.x, pc.y).x, IsleTileMapScript.cell_to_acre(pc.x, pc.y).y)
			if sea_field != null:
				sea_field.rebuild(tile_map, tile_nav)
		elif action == "bury_bells":
			var bc_m: Vector2i = res.get("cell", pc) as Vector2i
			var bb_wp := (amap_pa.cell_center_world(bc_m.x, bc_m.y) if (amap_pa != null and amap_pa.in_bounds(bc_m.x, bc_m.y)) else front_wp) + Vector3(0.0, 0.14, 0.0)
			play_actor_interaction(player_actor, "place_item", bb_wp, act_iid, "", "place")
			tile_nav.patch_acre(IsleTileMapScript.cell_to_acre(bc_m.x, bc_m.y).x, IsleTileMapScript.cell_to_acre(bc_m.x, bc_m.y).y)
			if sea_field != null:
				sea_field.rebuild(tile_map, tile_nav)
		elif action == "wear_wetsuit":
			ValleyPocketUiTheme.play_sfx("confirm", self)
			_refresh_player_closet_appearance()
		elif action == "place_tailor_kit":
			ValleyPocketUiTheme.play_sfx("success", self)
			tile_nav.setup(tile_map)
			sea_field.rebuild(tile_map, tile_nav)
			ui_root.show_toast("云锦衣坊明日落成")
		world_props.sync_active_props(IsleTileMapScript.cell_to_acre(pc.x, pc.y), 1, true)
		_sync_player_handheld_prop()
		ui_root.refresh_all_views()
	else:
		var r := String(res.get("reason", ""))
		if r == "lake_no_diving": ui_root.show_toast("湖区无法潜水")
		elif r == "pocket_full": ui_root.show_toast("口袋已满")
		elif r == "stamina_full": ui_root.show_toast("体力已满")
		elif r == "insufficient_bells": ui_root.show_toast("余额不足")
		elif r == "item_protected": ui_root.show_toast("物品已锁定")
		elif r == "no_plant_target": ui_root.show_toast("前方没有花草或作物")
		elif r == "blocked": ui_root.show_toast("这里放不下")
		elif r == "already_learned": ui_root.show_toast("已学会该配方")
		elif r == "no_water_ahead": ui_root.show_toast("请面向水面")
		elif r == "no_glow_hole": ui_root.show_toast("请站到发光坑旁")
		elif r == "not_stung": pass
		elif r == "cannot_plant_on_player": ui_root.show_toast("这里种不下")
		elif r == "need_grass": ui_root.show_toast("需在草地栽种")
		elif r == "no_space_around": ui_root.show_toast("周围没有空地可以放下")


func _on_phone_app(app_id: String) -> void:
	match app_id:
		"nook_miles":
			_sync_nook_miles_context(false)
			ui_root.open_miles()
		"focus":
			_sync_nook_miles_context(false)
			ui_root.open_miles("today")
		"critterpedia": ui_root.open_critterpedia()
		"diy": ui_root.open_diy(false)
		"designs": ui_root.open_design_studio(_get_player_base_recipe())
		"map": ui_root.open_map()
		"passport": ui_root.open_passport()
		"neighbors": ui_root.open_villagers()
		"journal":
			_sync_almanac_context()
			ui_root.open_almanac()
		"album":
			ui_root.open_photo_album()
		"saves":
			open_save_manager()
		"settings":
			ui_root.open_settings()
		"designer":
			toggle_terraforming_helmet_op(-1)
		"camera":
			if player_actor != null:
				player_actor.clear_pixel_bubble()
			ui_root.camera_mode.force_fail_for_test = _test_force_photo_fail
			ui_root.open_camera_mode()
		"desktop_pet":
			enter_desktop_pet_mode()
		"rescue":
			if _is_player_resting() and hero_life != null:
				hero_life.request_rest(self, "awake")
			_stand_up_if_seated(true)
			if swim_state != null and swim_state.is_in_water():
				force_land_from_swim()
			if is_on_harbor() and harbor_excursion.harbor_map != null:
				var hsp: Vector2i = harbor_excursion.harbor_info.get("spawn_cell", _harbor_gen_script().SPAWN_CELL) as Vector2i
				teleport_player_to_cell(hsp)
			elif mystery_tour != null and mystery_tour.is_active and mystery_tour.tour_map != null:
				var tsp: Vector2i = mystery_tour.tour_info.get("spawn_cell", Vector2i(56, 68)) as Vector2i
				teleport_player_to_cell(tsp)
			else:
				var po := tile_map.get_plaza_origin()
				teleport_player_to_cell(Vector2i(po.x + 3, po.y + 6))


func _on_camera_photo_saved(_photo_path: String) -> void:
	var ph_res := session.commit_op("player", "take_photo", func() -> Dictionary:
		nook_miles.record_stat("photos_taken", 1)
		return {"ok": true}
	)
	if not bool(ph_res.get("ok", false)):
		ui_root.show_toast("保存失败")
		return
	ui_root.refresh_all_views()


func _notify_miles_claim_modal(kind: String) -> void:
	if ui_root != null and ui_root.is_modal_open("nook_miles_modal") and ui_root.nook_miles_modal != null and ui_root.nook_miles_modal.has_method("notify_claim_succeeded"):
		ui_root.nook_miles_modal.call("notify_claim_succeeded", kind)


func _on_claim_plus(slot_idx: int) -> void:
	var ctx := _build_miles_context()
	var res := session.commit_op("player", "claim_miles_plus", func() -> Dictionary:
		return nook_miles.claim_plus_card(slot_idx, wallet, session.world_seed, ctx)
	)
	if bool(res.get("ok", false)):
		_last_miles_claimable_n = nook_miles.count_claimable_total()
		_notify_miles_claim_modal("plus")
		ui_root.refresh_all_views()


func _on_claim_arrival_step(step_id: String) -> void:
	_sync_nook_miles_context(false)
	var res := session.commit_op("player", "claim_arrival_step", func() -> Dictionary:
		return nook_miles.claim_arrival_step(step_id, wallet)
	)
	if bool(res.get("ok", false)):
		_last_miles_claimable_n = nook_miles.count_claimable_total()
		_notify_miles_claim_modal("arrival")
		ui_root.refresh_all_views()


func _on_reroll_plus(slot_idx: int) -> void:
	_guard_clock_before_economic_op()
	var ctx := _build_miles_context()
	var cur_dk := clock.get_current_day_key()
	var hw_dk := clock.high_water_day_key
	var res := session.commit_op("player", "reroll_miles_plus", func() -> Dictionary:
		return nook_miles.reroll_plus_card(slot_idx, session.world_seed, cur_dk, hw_dk, ctx)
	)
	if bool(res.get("ok", false)):
		_last_miles_claimable_n = nook_miles.count_claimable_total()
		ui_root.refresh_all_views()


func _on_pin_miles_offer(offer_id: String) -> void:
	if offer_id.is_empty() or nook_miles.pinned_offer_id == offer_id:
		return
	var res := session.commit_op("player", "pin_miles_offer", func() -> Dictionary:
		nook_miles.pinned_offer_id = offer_id
		return {"ok": true}
	)
	if bool(res.get("ok", false)):
		ui_root.refresh_all_views()


func _on_claim_milestone(mid: String, tier_idx: int) -> void:
	var dt := clock.get_datetime()
	var dshort := "%d/%d" % [int(dt.get("month", 1)), int(dt.get("day", 1))]
	var res := session.commit_op("player", "claim_milestone", func() -> Dictionary:
		return nook_miles.claim_milestone_tier(mid, tier_idx, wallet, dshort)
	)
	if bool(res.get("ok", false)):
		_last_miles_claimable_n = nook_miles.count_claimable_total()
		_notify_miles_claim_modal("milestone")
		ui_root.refresh_all_views()


func _on_claim_all_miles() -> void:
	var dt := clock.get_datetime()
	var dshort := "%d/%d" % [int(dt.get("month", 1)), int(dt.get("day", 1))]
	var ctx := _build_miles_context()
	_sync_nook_miles_context(false)
	var res := session.commit_op("player", "claim_all_miles", func() -> Dictionary:
		var total_gain := 0
		if nook_miles.is_arrival_guide_active(ctx):
			var guard_a := 0
			while guard_a < 12:
				guard_a += 1
				var vis_a := nook_miles.get_visible_arrival_steps(4)
				var claimed_any_a := false
				for ad in vis_a:
					var sid := String(ad.get("id", ""))
					if nook_miles.can_claim_arrival_step(sid):
						var ar := nook_miles.claim_arrival_step(sid, wallet)
						if bool(ar.get("ok", false)):
							total_gain += int(ar.get("reward", 0))
							claimed_any_a = true
				if not claimed_any_a:
					break
		else:
			for i in range(nook_miles.active_plus_cards.size()):
				if nook_miles.can_claim_plus_card(i):
					var cr := nook_miles.claim_plus_card(i, wallet, session.world_seed, ctx)
					if bool(cr.get("ok", false)):
						total_gain += int(cr.get("reward", 0))
		for m in db.milestones:
			var md := m as Dictionary
			if not nook_miles.is_milestone_visible(md, ctx):
				continue
			var mid := String(md.get("id", ""))
			var tiers: Array = md.get("tiers", []) as Array
			for ti in range(tiers.size()):
				if nook_miles.can_claim_tier(mid, ti):
					var mr := nook_miles.claim_milestone_tier(mid, ti, wallet, dshort)
					if bool(mr.get("ok", false)):
						total_gain += int(mr.get("reward", 0))
		if total_gain <= 0:
			return {"ok": false, "reason": "nothing_claimable"}
		return {"ok": true, "reward": total_gain}
	)
	if bool(res.get("ok", false)):
		_last_miles_claimable_n = nook_miles.count_claimable_total()
		_notify_miles_claim_modal("all")
		ui_root.refresh_all_views()


func _on_hud_focus_pressed() -> void:
	if nook_miles == null or _startup_select_mode or (onboarding != null and onboarding.phase == IsleOnboardingScript.PHASE_CHECKIN):
		return
	if not nook_miles.focus_active:
		start_focus_pomodoro_op(nook_miles.preferred_focus_minutes)
	else:
		if ui_root != null:
			ui_root.open_miles("today")


func select_focus_preset_op(minutes: int) -> Dictionary:
	if nook_miles == null or not IsleNookMilesScript.FOCUS_PRESETS.has(minutes):
		return {"ok": false, "reason": "invalid_minutes"}
	var res := session.commit_op("player", "select_focus_preset", func() -> Dictionary:
		return {"ok": nook_miles.set_preferred_focus_minutes(minutes), "minutes": nook_miles.preferred_focus_minutes}
	)
	if bool(res.get("ok", false)) and ui_root != null:
		ui_root.refresh_all_views()
	return res


func start_focus_pomodoro_op(minutes: int = -1) -> Dictionary:
	if nook_miles == null or _startup_select_mode or session == null or session.read_only:
		return {"ok": false, "reason": "unavailable"}
	var res := session.commit_op("player", "start_focus_pomodoro", func() -> Dictionary:
		return nook_miles.start_focus(minutes)
	)
	if bool(res.get("ok", false)):
		if autonomy != null and autonomy.has_method("set_co_focus_serene"):
			autonomy.call("set_co_focus_serene", nook_miles.is_co_focus_active())
		ValleyPocketUiTheme.play_sfx("confirm", self)
		var mins := int(res.get("minutes", 25))
		var rew := int(res.get("reward", 300))
		if ui_root != null:
			ui_root.show_toast("已开启 %d 分钟专注，完成后自动入账 +%d 印记" % [mins, rew], 3.0)
			ui_root.refresh_all_views()
	return res


func cancel_focus_pomodoro_op() -> Dictionary:
	if nook_miles == null or not nook_miles.focus_active:
		return {"ok": false, "reason": "not_active"}
	var res := session.commit_op("player", "cancel_focus_pomodoro", func() -> Dictionary:
		return nook_miles.cancel_focus()
	)
	if bool(res.get("ok", false)):
		if autonomy != null and autonomy.has_method("set_co_focus_serene"):
			autonomy.call("set_co_focus_serene", false)
		ValleyPocketUiTheme.play_sfx("close", self)
		if ui_root != null:
			ui_root.show_toast("已结束本次专注", 2.0)
			ui_root.refresh_all_views()
	return res


func _tick_pomodoro_focus(delta: float) -> void:
	var co_focus_now: bool = nook_miles != null and nook_miles.has_method("is_co_focus_active") and bool(nook_miles.call("is_co_focus_active"))
	if autonomy != null and autonomy.has_method("set_co_focus_serene"):
		autonomy.call("set_co_focus_serene", co_focus_now)
	if nook_miles == null or not nook_miles.focus_active:
		return
	if _startup_select_mode or session == null or session.read_only or session.commit_unknown_locked:
		return
	if onboarding != null and onboarding.phase == IsleOnboardingScript.PHASE_CHECKIN:
		return
	if co_focus_now and hero_life != null and hero_life.has_method("is_co_focus_serene") and bool(hero_life.call("is_co_focus_serene", self)):
		if hero_life.plan.is_empty() and hero_life.activity.is_empty() and hero_life.has_method("try_start_co_focus_vignette"):
			hero_life.call("try_start_co_focus_vignette", self, is_interior_active())
	if not nook_miles.tick_focus(delta, true):
		if nook_miles.has_method("consume_focus_dirty") and bool(nook_miles.call("consume_focus_dirty")):
			session.commit_op("system", "pomodoro_focus_sync", func() -> Dictionary:
				return {"ok": true}
			, "", {}, true)
		return
	var cur_dk := clock.get_current_day_key() if clock != null else 0
	var res := session.commit_op("system", "complete_focus_pomodoro", func() -> Dictionary:
		var c_out := nook_miles.complete_focus(wallet, cur_dk)
		if bool(c_out.get("ok", false)) and villagers != null and villagers.manager_only:
			var cm := int(c_out.get("minutes", 25))
			var cr := int(c_out.get("reward", 300))
			var parts: Array = ["clover", "starter_uchi"] if bool(nook_miles.get("focus_co_presence")) else ["clover"]
			villagers.life.record(self, "focus", "静静专注相伴了 %d 分钟（+%d 印记）" % [cm, cr], {"minutes": cm, "reward": cr, "co_presence": bool(nook_miles.get("focus_co_presence"))}, parts)
		return c_out
	)
	if bool(res.get("ok", false)):
		if autonomy != null and autonomy.has_method("set_co_focus_serene"):
			autonomy.call("set_co_focus_serene", false)
		_last_miles_claimable_n = nook_miles.count_claimable_total()
		ValleyPocketUiTheme.play_sfx("fanfare", self)
		if ui_root != null:
			ui_root.show_toast("专注 %d 分钟完成！+%d 印记已入账" % [int(res.get("minutes", 25)), int(res.get("reward", 300))], 3.4)
			ui_root.refresh_all_views()


func _on_passport_profile_requested() -> void:
	if ui_root != null:
		ui_root.close_all_modals(true)
	_open_profiles()


func _on_title_changed(pref: String, suff: String) -> void:
	var tr_res := session.commit_op("player", "change_passport_title", func() -> Dictionary:
		return {"ok": nook_miles.set_passport_title(pref, suff)}
	)
	if not bool(tr_res.get("ok", false)):
		ui_root.show_toast("保存失败")
		return
	ui_root.refresh_all_views()


func _on_tool_ring_chosen(ring_idx: int) -> void:
	if _is_player_resting():
		if ui_root != null:
			ui_root.show_toast("需先起身")
		return
	var res := session.commit_op("player", "equip_tool_ring", func() -> Dictionary:
		var lm := _require_land_mode(true, true)
		if not bool(lm.get("ok", false)):
			return lm
		return tool_ring.equip_from_ring(ring_idx, pockets)
	, "", {}, true)
	if bool(res.get("ok", false)):
		ValleyPocketUiTheme.play_sfx("confirm", self)
		_sync_player_handheld_prop()
		if not bool(res.get("unequipped", false)):
			var eq_iid := String(res.get("item_id", ""))
			if eq_iid == "tool_star_wand":
				if player_actor.equipped_prop_id == "star_wand":
					player_actor.play_tool_action("star_wand")
				open_home_wardrobe()
		ui_root.refresh_all_views()
	elif String(res.get("reason", "")) == "player_swimming":
		ui_root.show_toast("需先上岸")


func _on_tool_unequip() -> void:
	if _is_player_resting():
		if ui_root != null:
			ui_root.show_toast("需先起身")
		return
	var res := session.commit_op("player", "unequip_tool", func() -> Dictionary:
		var lm := _require_land_mode(true, true)
		if not bool(lm.get("ok", false)):
			return lm
		pockets.unequip()
		return {"ok": true}
	, "", {}, true)
	if not bool(res.get("ok", false)):
		return
	_sync_player_handheld_prop()
	ui_root.refresh_all_views()


func _is_player_near_craft_station(station_kind: String) -> bool:
	## Computes craft-station proximity directly from authoritative world coordinates (never trusts modal boolean alone).
	if player_actor == null or db == null:
		return false
	var p := player_actor.current_anchor_pos
	var want_tag := "cooking" if station_kind == "cooking" else "workbench"
	if is_interior_active():
		var p2 := Vector2(p.x, p.z)
		for it_v in interior_stage.get_room_items():
			if not (it_v is Dictionary):
				continue
			var f_uid := String((it_v as Dictionary).get("uid", ""))
			if f_uid.is_empty():
				continue
			var fent = interior_stage.get_furniture_entry(f_uid)
			if fent.is_empty() or not fent.has("world_pos"):
				continue
			var fiid := String(fent.get("id", ""))
			if db.item_has_tag(fiid, want_tag) or (want_tag == "workbench" and fiid == "furn_diy_workbench"):
				if _dist_to_rect2(p2, _indoor_furniture_rect(fent)) <= 2.4:
					return true
		return false
	var amap := _active_outdoor_map()
	if amap == null:
		return false
	var pc := get_player_cell()
	for dz in range(-4, 5):
		for dx in range(-4, 5):
			var tx := pc.x + dx
			var tz := pc.y + dz
			if not amap.in_bounds(tx, tz):
				continue
			var bp := amap.get_placement_at(tx, tz)
			if bp.is_empty():
				continue
			var biid := String(bp.get("item_id", ""))
			if biid.is_empty():
				continue
			if db.item_has_tag(biid, want_tag) or (want_tag == "workbench" and biid == "furn_diy_workbench"):
				var bwp := _placement_center_world(amap, bp)
				if Vector2(p.x - bwp.x, p.z - bwp.z).length() <= 4.5:
					return true
	# Legacy fixed Plaza DIY stump (or steward_mai on main island)
	if want_tag == "workbench" and not is_away_from_main_island():
		if not bool(amap.landmarks.get("plaza_props_movable", false)):
			var po := amap.get_plaza_origin()
			var diy_w := amap.cell_center_world(po.x + 4, po.y + 1)
			if Vector2(p.x - diy_w.x, p.z - diy_w.z).length() <= 4.5:
				return true
		if world_props != null and (villagers == null or not villagers.manager_only):
			var mai_n := world_props.get_nearest_npc(p, 4.2)
			if String(mai_n.get("npc_id", "")) == "steward_mai":
				return true
	return false


func _on_diy_craft(recipe_id: String, batch_qty: int) -> void:
	var st_kind: String = "cooking" if (ui_root != null and ui_root.has_modal_built("diy_modal") and String(ui_root.diy_modal.station_mode) == "stove") else "craft"
	var near_station: bool = _is_player_near_craft_station("cooking" if st_kind == "cooking" else "workbench")
	if not near_station:
		if ui_root != null:
			ui_root.show_toast("需在工作台或炉灶旁制作")
		return
	var dt_cook: Dictionary = clock.get_datetime() if clock != null else {"month": 6}
	var cook_ctx := {
		"season": clock.get_season_id() if clock != null else "",
		"month": int(dt_cook.get("month", 6)),
		"hemisphere": clock.hemisphere if clock != null else "north",
		"is_lake": tile_map != null and tile_map.is_lake(),
	} if st_kind == "cooking" else {}
	var res := session.commit_op("player", "craft_diy", func() -> Dictionary:
		var cr := diy.craft_on(recipe_id, pockets, st_kind, nook_miles, batch_qty, {}, cook_ctx, home)
		if bool(cr.get("ok", false)):
			if villagers.manager_only:
				var verb := "做了" if st_kind == "cooking" else "制作"
				villagers.life.record(self, st_kind, verb + db.get_item_name(cr.output) + " ×%d" % cr.get("qty", 1), {"item_id": cr.output})
				villagers.life.effort(2)
			tool_ring.auto_fill_from_pockets(pockets, db)
		return cr
	)
	if bool(res.get("ok", false)):
		ValleyPocketUiTheme.play_sfx("success", self)
		var out_iid := String(res.get("output", ""))
		play_actor_interaction(player_actor, "cook_stir" if st_kind == "cooking" else "craft_work", Vector3.ZERO, out_iid, "", "pickup")
		if st_kind == "cooking":
			_play_world_foley("cook_chime")
			if companion_moment != null:
				companion_moment.trigger_show_and_tell(self, "cooking", {"item_id": out_iid, "slot_idx": _find_first_pocket_slot_of(out_iid)})
		if world_props != null and player_actor != null and (not is_interior_active()):
			world_props.spawn_craft_puffs(player_actor.current_anchor_pos)
		if player_actor != null:
			player_actor.show_pixel_bubble("sparkle", "", 1.6)
		if thumb_baker != null and thumb_baker.has_method("queue_bake_item"):
			thumb_baker.call("queue_bake_item", out_iid, "")
		ui_root.refresh_all_views()
	else:
		var r_d := String(res.get("reason", ""))
		if r_d == "wrong_station":
			ui_root.show_toast("需在炉灶制作")
		elif r_d == "cooking_locked":
			ui_root.show_toast("尚未解锁料理")
		elif r_d == "materials_locked":
			ui_root.show_toast("部分材料已锁定或装备中，请先在口袋解锁或卸下")
		else:
			ui_root.show_toast("材料或空间不足")


func _on_diy_customize(_pocket_slot: int, _variant_id: String) -> void:
	if ui_root != null:
		ui_root.show_toast("改色功能暂未开放")


func _on_diy_custom_craft(payload: Dictionary) -> void:
	var st_mode := "workbench"
	if ui_root != null and ui_root.has_modal_built("woodcraft_studio_modal") and bool(ui_root.woodcraft_studio_modal.is_open):
		st_mode = String(ui_root.woodcraft_studio_modal.station_mode)
	elif ui_root != null and ui_root.has_modal_built("diy_modal"):
		st_mode = String(ui_root.diy_modal.station_mode)
	if st_mode == "stove" or not _is_player_near_craft_station("workbench"):
		if ui_root != null:
			ui_root.show_toast("需在木工工作台旁打造")
		return
	if ugc_registry == null or not bool(payload.get("ok", false)):
		if ui_root != null:
			ui_root.show_toast("定制造物参数无效")
		return
	if ugc_registry.catalog == null and ui_root != null:
		if ui_root.has_modal_built("woodcraft_studio_modal") and ui_root.woodcraft_studio_modal.catalog != null:
			ugc_registry.catalog = ui_root.woodcraft_studio_modal.catalog
		elif ui_root.has_modal_built("diy_modal") and ui_root.diy_modal.catalog != null:
			ugc_registry.catalog = ui_root.diy_modal.catalog
	var pre_iid := String(payload.get("item_id", ""))
	var bp_hash := String(payload.get("bp_hash", ""))
	var bp_dict: Dictionary = payload.get("bp", {}) as Dictionary
	var cost_d: Dictionary = payload.get("cost", {}) as Dictionary
	var disp_name := String(payload.get("name", "手作家具"))
	if pre_iid.is_empty() or bp_hash.is_empty() or bp_dict.is_empty():
		return
	if not ugc_registry.defs.has(pre_iid):
		var sf_res := ugc_registry.write_blueprint_side_file(bp_hash, bp_dict)
		if not bool(sf_res.get("ok", false)):
			if ui_root != null:
				ui_root.show_toast("蓝图写入失败")
			return
	var res := session.commit_op("player", "craft_custom_ugc", func() -> Dictionary:
		var prot_excl: Dictionary = pockets.get_protected_slot_set(true)
		var locked_short := false
		for mat_k in cost_d.keys():
			var need_k := int(cost_d[mat_k])
			if pockets.count_item(String(mat_k), prot_excl) < need_k:
				if pockets.count_item(String(mat_k)) >= need_k:
					locked_short = true
				else:
					return {"ok": false, "reason": "missing_materials"}
		if locked_short:
			return {"ok": false, "reason": "materials_locked"}
		if not pockets.can_replace_items(cost_d, [{"id": "furn_wooden_chair", "qty": 1}], prot_excl, true):
			return {"ok": false, "reason": "pocket_full"}
		var reg_r := ugc_registry.register_validated_creation(payload, "clover", clock.get_current_day_key(), true)
		if not bool(reg_r.get("ok", false)):
			return reg_r
		var c_r := pockets.consume_items(cost_d, prot_excl, true)
		if not bool(c_r.get("ok", false)):
			return c_r
		ugc_registry.publish_runtime_item(pre_iid)
		var add_r := pockets.add_item(pre_iid, 1)
		if not bool(add_r.get("ok", false)):
			return add_r
		if nook_miles != null:
			nook_miles.record_stat("diy_crafted", 1)
			nook_miles.record_stat("ugc_crafted", 1)
		if villagers != null and villagers.manager_only:
			villagers.life.record(self, "ugc_create", "定制打造了「%s」" % disp_name, {"item_id": pre_iid})
			villagers.life.effort(2)
		return {"ok": true, "output": pre_iid, "name": disp_name}
	)
	if bool(res.get("ok", false)):
		ugc_registry.publish_runtime_item(pre_iid)
		ValleyPocketUiTheme.play_sfx("success", self)
		play_actor_interaction(player_actor, "craft_work", Vector3.ZERO, pre_iid, "", "pickup")
		if world_props != null and player_actor != null and (not is_interior_active()):
			world_props.spawn_craft_puffs(player_actor.current_anchor_pos)
		if player_actor != null:
			player_actor.show_pixel_bubble("sparkle", "", 1.6)
		if thumb_baker != null and thumb_baker.has_method("queue_bake_item"):
			thumb_baker.call("queue_bake_item", pre_iid, "")
		if companion_moment != null:
			companion_moment.trigger_show_and_tell(self, "woodcraft", {"item_id": pre_iid, "slot_idx": _find_first_pocket_slot_of(pre_iid)})
		if ui_root != null:
			ui_root.show_toast("打造完成：%s" % disp_name)
			ui_root.refresh_all_views()
	else:
		var rsn := String(res.get("reason", ""))
		if ui_root != null:
			if rsn == "pocket_full":
				ui_root.show_toast("口袋空间不足")
			elif rsn == "island_ugc_cap_reached":
				ui_root.show_toast("岛屿定制款式已达上限")
			elif rsn == "materials_locked":
				ui_root.show_toast("部分材料已锁定或装备中，请先在口袋解锁或卸下")
			else:
				ui_root.show_toast("所需材料不足")


func _queue_saved_variant_thumbs() -> void:
	if thumb_baker == null or not thumb_baker.has_method("queue_bake_item"):
		return
	var _enqueue := func(iid: String, var_s: String) -> void:
		var clean_v := var_s.strip_edges()
		# Preserve explicit "default" repaint too (items whose catalog default_variant != "default", e.g. furn_plush_sofa!)
		if not iid.is_empty() and not clean_v.is_empty() and clean_v != "normal":
			thumb_baker.call("queue_bake_item", iid, clean_v)
	if pockets != null:
		for sd_v in pockets.slots:
			var sd := sd_v as Dictionary
			_enqueue.call(String(sd.get("id", "")), String(sd.get("variant", "")))
	if home != null:
		for st_v in home.storage_items:
			var st := st_v as Dictionary
			_enqueue.call(String(st.get("id", "")), String(st.get("variant", "")))
		for rd_v in home.rooms.values():
			if rd_v is Dictionary:
				for it_v in ((rd_v as Dictionary).get("items", []) as Array):
					if it_v is Dictionary:
						var it := it_v as Dictionary
						_enqueue.call(String(it.get("id", "")), String(it.get("variant", "")))


func _find_adjacent_glow_hole(pc: Vector2i, fdir: Vector2i) -> String:
	var amap := _active_outdoor_map()
	for c in [pc + fdir, pc + Vector2i(0, 1), pc + Vector2i(0, -1), pc + Vector2i(-1, 0), pc + Vector2i(1, 0)]:
		if c == pc:
			continue
		var p := amap.get_ground_placement_at(c.x, c.y)
		if String(p.get("kind", "")) == "glow_hole":
			return String(p.get("id", ""))
	return ""


func _m3_bundle() -> Dictionary:
	return {
		"home": home,
		"shop": shop,
		"nook_stop": nook_stop,
		"mailbox": mailbox,
		"wallet": wallet,
		"pockets": pockets,
		"town_hall": town_hall,
		"construction": construction,
		"villagers": villagers,
		"bugs": bugs,
		"closet": closet,
		"tailor": tailor,
		"designs": designs,
		"diving": diving,
		"visitors": visitors,
		"starlight": starlight,
		"island_eval": island_eval,
		"concert": concert,
		"home_eval": home_eval,
		"onboarding": onboarding,
		"terraforming": terraforming,
		"flora_genetics": flora_genetics,
		"farming": farming,
		"gyroids": gyroids,
		"cafe": cafe,
		"seasonal_events": seasonal_events,
		"player_cell": get_player_cell(),
		"npc_cells": _collect_active_npc_cells(),
	}


func _talk_to_shop_twin(npc_id: String) -> void:
	var choices: Array = []
	if shop.stage == IsleShopScript.STAGE_TENT_COUNTER and home.stage >= 1:
		var req: Dictionary = IsleShopScript.BUILD_REQUIREMENTS
		var got: Dictionary = shop.build_progress
		choices.append({"id": "donate_t1", "label": "捐赠建店建材（木%d/%d 铁%d/%d）" % [int(got.get("wood_normal", 0)), int(req["wood_normal"]), int(got.get("iron_nugget", 0)), int(req["iron_nugget"])]})
	var intro := "欢迎光临！需要买东西或出手的物品请前往搭档小屋实物货架与收银台。"
	if shop.stage == IsleShopScript.STAGE_TENT_COUNTER and home.stage >= 1:
		intro = "我们正在筹备一间真正的木构杂货铺！如果你口袋里有木材、软木、硬木或铁矿石，可以随时捐给我们建新店哦！"
	ui_root.open_dialogue([{"speaker_id": npc_id, "text": intro, "choices": choices}], func(cid: String) -> void:
		if cid == "donate_t1": _do_donate_shop_t1()
	)


func _do_donate_shop_t1() -> void:
	var pc_now := get_player_cell()
	var cur_dk := clock.get_current_day_key()
	var res := session.commit_op("player", "donate_shop_t1", func() -> Dictionary:
		return shop.donate_build_materials(pockets, tile_map, pc_now, cur_dk)
	)
	if bool(res.get("ok", false)):
		ValleyPocketUiTheme.play_sfx("success", self)
		if bool(res.get("built_t1", false)):
			_play_world_foley("cottage_fanfare")
			var pc := get_player_cell()
			if world_props != null and shop.building_cell.x >= 0:
				world_props.spawn_building_ceremony_fx(tile_map.cell_center_world(shop.building_cell.x + 2, shop.building_cell.y + 2))
			tile_nav.setup(tile_map)
			world_props.sync_active_props(IsleTileMapScript.cell_to_acre(pc.x, pc.y), 1, true)
			_sync_world_visual_hooks()
			if player_actor != null:
				player_actor.show_pixel_bubble("heart", "", 2.4)
			ui_root.open_dialogue([
				{"speaker_id": "twin_lizi", "text": "所有建材都凑齐啦！杂货铺实体新店正式落成开业！"},
				{"speaker_id": "twin_songguo", "text": "以后每天 08:00–22:00 欢迎光临新店，打烊后也可以用门口的 24h 收购箱哦！"},
			])
		else:
			var d_sum := 0
			for v in (res.get("donated", {}) as Dictionary).values():
				d_sum += int(v)
			ui_root.show_toast("已捐赠 %d 份建店建材！" % d_sum)
		ui_root.refresh_all_views()
	else:
		var r := String(res.get("reason", ""))
		if r == "no_matching_materials":
			ui_root.show_toast("口袋里暂时没有所需的木材或铁矿石（需随身携带）")
		elif r == "no_valid_store_site":
			ui_root.show_toast("广场周边暂无空地落成商店，请先清理空地")
		else:
			ui_root.show_toast("捐赠未能完成，请重试")


func enter_player_home(room_id: String = "main") -> Dictionary:
	if not home_visit.can_enter("home:player",room_id):
		return {"ok":false,"reason":"private_room"}
	var lm := _require_land_mode(true, false)
	if not bool(lm.get("ok", false)):
		return lm
	var stg_h := _ensure_interior_stage()
	if stg_h == null:
		return {"ok": false, "reason": "no_interior_stage"}
	_deactivate_terraforming_helmet()
	ui_root.close_all_modals()
	if ui_root != null and ui_root.hud != null:
		ui_root.hud.clear_toast()
	_stand_up_if_seated()
	var res = interior_stage.enter("home:player", room_id, "front")
	if bool(res.get("ok", false)):
		play_actor_interaction(player_actor, "interact_touch")
		_flush_deferred_autosave_on_transition()
		_play_world_foley("door_step")
		ValleyPocketUiTheme.play_sfx("open", self)
		_apply_season_visuals()
		_sync_player_handheld_prop()
		_sync_home_visiting_partner(false)
		if ui_root != null:
			ui_root.pulse_room_reveal()
	return res


func _sync_cabin_indoor_partner() -> void:
	if is_visiting_home():
		return
	if not is_interior_active() or interior_stage.site_id != Cabin.SITE:
		return
	if not villagers.manager_only:
		return
	var vid := IsleVillagersScript.MANAGER_ID
	if autonomy == null or not autonomy.is_partner_in_cabin(vid):
		# Partner is currently outdoors (strolling plaza, daytime breather, walking home, or agent-leased):
		# never clone or teleport her into the cabin!
		interior_stage.remove_indoor_npcs_except([])
		return
	var hr := int(clock.get_datetime().get("hour", 10)) if clock != null else 10
	var p_plan: Dictionary = autonomy.plans.get(vid, {}) as Dictionary
	var target_room := IsleVillagerAutonomyScript.get_partner_target_cabin_room(hr)
	if int(p_plan.get("slot_hour", hr)) != hr and autonomy.get_owner(vid) == "autonomy":
		if target_room.is_empty():
			autonomy.emerge_partner_from_cabin(vid, world_props, 0.0)
			interior_stage.remove_indoor_npcs_except([])
			return
		autonomy.place_partner_in_cabin(vid, villagers, tile_map, world_props, clock.get_current_day_key(), hr, target_room)
	var cur_room := autonomy.get_partner_cabin_room(vid)
	if cur_room != interior_stage.room_id:
		interior_stage.remove_indoor_npcs_except([])
		return
	var cat_p: ValleyCatalog = game.get("catalog") as ValleyCatalog if game != null else null
	if cat_p == null and interior_stage != null:
		cat_p = interior_stage.catalog
	if cat_p == null and world_props != null:
		cat_p = world_props.catalog
	var loader_p: ValleySceneLoader = game.get("scene_loader") as ValleySceneLoader if game != null else null
	var reg_p: ValleyCharacterRegistry = loader_p.character_registry if (loader_p != null and loader_p.character_registry != null) else ValleyCharacterRegistry.get_shared(cat_p)
	var disp := db.get_npc_name(vid)
	var rec: Dictionary = {}
	if not (villagers.manager_recipe as Dictionary).is_empty():
		rec = IsleClosetScript.bake_live_player_record(villagers.manager_recipe, null, null, reg_p, disp, "isle_manager_live")
	if rec.is_empty() and world_props != null and reg_p != null:
		rec = world_props._ensure_unique_npc_record(reg_p, vid, disp)
	if rec.is_empty():
		return
	var pos := Vector3(-0.25, 0.0, -2.75) if interior_stage.room_id == "main" else Vector3(1.85, 0.0, 0.55)
	var p_actor = interior_stage.spawn_indoor_npc(vid, pos, Vector2(0.0, 1.0), rec, disp)
	if p_actor != null:
		p_actor.symbol_only_reactions = true
		p_actor.set_meta("_cabin_micro_cd", 3.5)
		p_actor.set_meta("_cabin_greet_cd", 0.0)


func _tick_cabin_indoor_partner_micro_life(delta: float) -> void:
	if delta > 0.5 or not is_interior_active() or interior_stage.site_id != Cabin.SITE:
		return
	if villagers == null or not villagers.manager_only or player_actor == null:
		return
	var vid := IsleVillagersScript.MANAGER_ID
	if (autonomy != null and autonomy.get_owner(vid) != "autonomy") or (is_resident_ai_online_fast(vid)):
		return
	var partner: ValleyResidentActor = interior_stage._indoor_npc_actors.get(vid, null) as ValleyResidentActor
	if partner == null or not is_instance_valid(partner):
		return
	var greet_cd := maxf(0.0, float(partner.get_meta("_cabin_greet_cd", 0.0)) - delta)
	partner.set_meta("_cabin_greet_cd", greet_cd)
	var dist_p := partner.current_anchor_pos.distance_to(player_actor.current_anchor_pos)
	if dist_p <= 4.4:
		partner.look_at_curiosity(player_actor.current_anchor_pos + Vector3(0.0, 0.95, 0.0), 1.8, dist_p <= 2.9)
	if dist_p <= 2.9 and greet_cd <= 0.0:
		partner.set_meta("_cabin_greet_cd", 28.0)
		partner.trigger_greet_hop()
		partner.show_pixel_bubble("happy", "", 2.4)
		if hero_life != null:
			hero_life.notify_partner_wave(self, partner.current_anchor_pos)
		return
	if partner.is_tool_action_active():
		if not partner.equipped_prop_id.is_empty() and float(partner.get_meta("_cabin_prop_clear_at", 0.0)) > 0.0:
			pass
		return
	if partner.equipped_prop_id == "tea_cup" and bool(partner.get_meta("_cabin_temp_cup", false)):
		partner.set_meta("_cabin_temp_cup", false)
		partner.unequip_handheld_prop(false)
	var mcd := float(partner.get_meta("_cabin_micro_cd", 5.0)) - delta
	if mcd > 0.0:
		partner.set_meta("_cabin_micro_cd", mcd)
		return
	partner.set_meta("_cabin_micro_cd", randf_range(9.5, 15.5))
	var cat_c: ValleyCatalog = game.get("catalog") as ValleyCatalog if game != null else interior_stage.catalog
	var roll := randf()
	if interior_stage.room_id == "main":
		if roll < 0.38:
			partner.play_tool_action("turn_page")
			partner.show_pixel_bubble("book", "", 2.0)
		elif roll < 0.72 and cat_c != null:
			partner.equip_handheld_prop(cat_c, "tea_cup")
			partner.set_meta("_cabin_temp_cup", true)
			partner.play_tool_action("sip_drink")
			partner.show_pixel_bubble("coffee", "", 2.2)
		else:
			partner.play_tool_action("hum_sway")
			partner.show_pixel_bubble("music", "", 2.2)
	else:
		var hr_up := int(clock.get_datetime().get("hour", 22)) if clock != null else 22
		if IsleVillagerAutonomyScript.is_partner_sleep_hours(hr_up):
			if roll < 0.55:
				partner.play_tool_action("doze_nod")
				partner.show_pixel_bubble("sleep", "", 2.6)
			else:
				partner.play_tool_action("stretch_yawn")
				partner.show_pixel_bubble("wish:star", "", 3.4)
		elif roll < 0.50:
			partner.play_tool_action("hum_sway")
			partner.show_pixel_bubble("music", "", 2.2)
		else:
			partner.play_tool_action("stretch_yawn")
			partner.show_pixel_bubble("sparkle", "", 2.0)


func _sync_home_visiting_partner(force: bool = false) -> ValleyResidentActor:
	if is_visiting_home():
		return null
	if not is_interior_active() or interior_stage.site_id != "home:player":
		return null
	if villagers == null or not villagers.manager_only or villagers.cabin_pending or onboarding == null or onboarding.phase != IsleOnboardingScript.PHASE_ACTIVE:
		interior_stage.remove_indoor_npcs_except([])
		return null
	var vid := IsleVillagersScript.MANAGER_ID
	var partner_offline_ok := (autonomy == null or autonomy.get_owner(vid) == "autonomy") and (not is_resident_ai_online_fast(vid)) and (hero_life == null or hero_life.local(self))
	var hr := int(clock.get_datetime().get("hour", 12)) if clock != null else 12
	if autonomy != null and autonomy.is_partner_in_cabin(vid) and autonomy.get_owner(vid) == "autonomy":
		var p_pl: Dictionary = autonomy.plans.get(vid, {}) as Dictionary
		if int(p_pl.get("slot_hour", hr)) != hr and IsleVillagerAutonomyScript.get_partner_target_cabin_room(hr).is_empty():
			autonomy.emerge_partner_from_cabin(vid, world_props, 0.0)
	var partner_free_outdoors := force or (autonomy == null or not autonomy.is_partner_in_cabin(vid))
	var visit_hour_ok := force or ((hr >= 20 and hr < 22) or (hr >= 7 and hr < 8))
	var hero_resting_plan := hero_life != null and (hero_life.walking_to_bed or String(hero_life.plan.get("kind", "")) in ["sleep", "rest", "decorate"] or hero_life.activity == "decorate")
	var room_ok = (interior_stage.room_id == "main") and (home != null and home.stage >= 1 or force) and not interior_stage.decor_mode and villagers.life.mode == "awake" and not hero_resting_plan
	if not partner_offline_ok or not partner_free_outdoors or not visit_hour_ok or not room_ok:
		interior_stage.remove_indoor_npcs_except([])
		return null
	if interior_stage._indoor_npc_actors.has(vid) and is_instance_valid(interior_stage._indoor_npc_actors[vid]):
		return interior_stage._indoor_npc_actors[vid] as ValleyResidentActor
	var cat_p: ValleyCatalog = game.get("catalog") as ValleyCatalog if game != null else null
	if cat_p == null and interior_stage != null:
		cat_p = interior_stage.catalog
	if cat_p == null and world_props != null:
		cat_p = world_props.catalog
	var loader_p: ValleySceneLoader = game.get("scene_loader") as ValleySceneLoader if game != null else null
	var reg_p: ValleyCharacterRegistry = loader_p.character_registry if (loader_p != null and loader_p.character_registry != null) else ValleyCharacterRegistry.get_shared(cat_p)
	var disp := db.get_npc_name(vid)
	var rec: Dictionary = {}
	if not (villagers.manager_recipe as Dictionary).is_empty():
		rec = IsleClosetScript.bake_live_player_record(villagers.manager_recipe, null, null, reg_p, disp, "isle_manager_live")
	if rec.is_empty() and world_props != null and reg_p != null:
		rec = world_props._ensure_unique_npc_record(reg_p, vid, disp)
	if rec.is_empty():
		return null
	var p_pos := player_actor.current_anchor_pos if player_actor != null else Vector3(0.0, 0.0, 1.8)
	var furn_positions: Array[Vector3] = []
	for fit_v in interior_stage.get_room_items():
		var f_ent: Dictionary = interior_stage.get_furniture_entry(String((fit_v as Dictionary).get("uid", "")))
		if f_ent.has("world_pos"):
			furn_positions.append(f_ent["world_pos"] as Vector3)
	var guest_pos := Vector3.INF
	for cand_p in [Vector3(-1.55, 0.0, 1.05), Vector3(1.55, 0.0, 1.05), Vector3(-1.45, 0.0, -0.35), Vector3(1.45, 0.0, -0.35), Vector3(0.0, 0.0, 0.45), Vector3(0.0, 0.0, -0.45)]:
		var cl_p: Vector3 = interior_stage.walk.clamp_to_nearest_walkable(cand_p)
		if cl_p.distance_to(p_pos) < 1.15:
			continue
		var clear_of_furn := true
		for fwp_chk in furn_positions:
			if Vector2(cl_p.x - fwp_chk.x, cl_p.z - fwp_chk.z).length() < 1.35:
				clear_of_furn = false
				break
		if clear_of_furn:
			guest_pos = cl_p
			break
	if not guest_pos.is_finite():
		for cand_fb in [Vector3(-1.35, 0.0, 0.85), Vector3(1.35, 0.0, 0.85), Vector3(0.0, 0.0, 0.25)]:
			var cl_fb: Vector3 = interior_stage.walk.clamp_to_nearest_walkable(cand_fb)
			if cl_fb.distance_to(p_pos) >= 1.10:
				guest_pos = cl_fb
				break
	if not guest_pos.is_finite():
		return null
	var face_v := Vector2(p_pos.x - guest_pos.x, p_pos.z - guest_pos.z)
	if face_v.length_squared() < 0.01:
		face_v = Vector2(0.0, 1.0)
	var g_actor = interior_stage.spawn_indoor_npc(vid, guest_pos, face_v.normalized(), rec, disp)
	if g_actor != null:
		g_actor.symbol_only_reactions = true
		g_actor.set_meta("_visit_forced", force)
		g_actor.set_meta("_visit_departing", false)
		g_actor.set_meta("_visit_greet_done", false)
		g_actor.set_meta("_visit_beat_cd", 0.65)
		g_actor.set_meta("_visit_duo_cd", 5.2)
		g_actor.set_meta("_visit_rps_rem", 0.0)
		g_actor.set_meta("_visit_rps_won", false)
		g_actor.set_meta("_visit_walk_wps", [])
		g_actor.set_meta("_visit_walk_idx", 0)
		g_actor.set_meta("_visit_admire_iid", "")
	return g_actor


func _tick_home_visiting_partner_micro_life(delta: float) -> void:
	if delta > 0.5 or not is_interior_active() or interior_stage.site_id != "home:player":
		return
	var vid := IsleVillagersScript.MANAGER_ID
	if not interior_stage._indoor_npc_actors.has(vid):
		return
	var partner: ValleyResidentActor = interior_stage._indoor_npc_actors.get(vid, null) as ValleyResidentActor
	if partner == null or not is_instance_valid(partner):
		return
	var offline_ok := (autonomy == null or autonomy.get_owner(vid) == "autonomy") and (not is_resident_ai_online_fast(vid)) and (hero_life == null or hero_life.local(self))
	var hero_going_sleep := hero_life != null and (hero_life.walking_to_bed or String(hero_life.plan.get("kind", "")) in ["sleep", "rest", "decorate"] or hero_life.activity == "decorate")
	if not offline_ok or interior_stage.decor_mode or villagers == null or villagers.life.mode != "awake" or hero_going_sleep:
		interior_stage.remove_indoor_npcs_except([])
		return
	# Pending RPS outcome beat
	var rps_rem := float(partner.get_meta("_visit_rps_rem", 0.0))
	if rps_rem > 0.0:
		rps_rem -= delta
		if rps_rem <= 0.0:
			partner.set_meta("_visit_rps_rem", 0.0)
			if bool(partner.get_meta("_visit_rps_won", false)):
				partner.play_tool_action("rps_win")
				partner.show_pixel_bubble("happy", "", 2.3)
			else:
				partner.play_tool_action("rps_lose")
				partner.show_pixel_bubble("sweat", "", 2.3)
		else:
			partner.set_meta("_visit_rps_rem", rps_rem)
		return
	var cur_hr_v := int(clock.get_datetime().get("hour", 20)) if clock != null else 20
	var visit_window_still_ok := bool(partner.get_meta("_visit_forced", false)) or ((cur_hr_v >= 20 and cur_hr_v < 22) or (cur_hr_v >= 7 and cur_hr_v < 8))
	if not visit_window_still_ok and not bool(partner.get_meta("_visit_departing", false)):
		partner.set_meta("_visit_departing", true)
		if player_actor != null:
			partner.face_towards_world_pos(player_actor.current_anchor_pos, 4.0)
		partner.play_tool_action("fourth_wall_wave")
		partner.show_pixel_bubble("happy", "", 2.0)
		var exit_r: Rect2 = interior_stage.current_mask_info.get("exit_rect", Rect2())
		var exit_pt := Vector3(exit_r.get_center().x, 0.0, exit_r.get_center().y) if exit_r.has_area() else Vector3(0.0, 0.0, 2.4)
		var exit_cl: Vector3 = interior_stage.walk.clamp_to_nearest_walkable(exit_pt)
		var ep_res: Dictionary = interior_stage.walk.find_path_world(partner.current_anchor_pos, exit_cl)
		var ewps: Array = ep_res.get("waypoints", [exit_cl]) as Array if bool(ep_res.get("ok", false)) else [exit_cl]
		partner.set_meta("_visit_walk_wps", ewps)
		partner.set_meta("_visit_walk_idx", 1 if ewps.size() > 1 else 0)
		return

	# Smooth indoor A* waypoint guest walk along walkable floor (with tangential slide around Clover!)
	if partner.is_tool_action_active():
		return
	var is_dep := bool(partner.get_meta("_visit_departing", false))
	if is_dep:
		var dep_s := float(partner.get_meta("_visit_depart_s", 0.0)) + delta
		partner.set_meta("_visit_depart_s", dep_s)
		if dep_s >= 7.5:
			interior_stage.remove_indoor_npcs_except([])
			if autonomy != null:
				autonomy.sync_partner_schedule_on_boot_or_jump(vid, villagers, tile_map, world_props, clock.get_current_day_key(), cur_hr_v)
			return
	var walk_wps: Array = partner.get_meta("_visit_walk_wps", []) as Array
	var walk_idx: int = int(partner.get_meta("_visit_walk_idx", 0))
	if walk_idx < walk_wps.size():
		var wp_t: Vector3 = walk_wps[walk_idx] as Vector3
		var to_t := Vector2(wp_t.x - partner.current_anchor_pos.x, wp_t.z - partner.current_anchor_pos.z)
		var d_t := to_t.length()
		var eps_t := 0.20 if (walk_idx < walk_wps.size() - 1) else (0.92 if is_dep else 0.16)
		if d_t <= eps_t:
			walk_idx += 1
			partner.set_meta("_visit_walk_idx", walk_idx)
			if walk_idx >= walk_wps.size():
				partner.set_meta("_visit_walk_wps", [])
				partner.apply_driven_motion(partner.current_anchor_pos, Vector2(0.0, 1.0), 0.0, 0.0)
				if bool(partner.get_meta("_visit_departing", false)):
					interior_stage.remove_indoor_npcs_except([])
					if autonomy != null:
						autonomy.sync_partner_schedule_on_boot_or_jump(vid, villagers, tile_map, world_props, clock.get_current_day_key(), cur_hr_v)
					return
				var admire_p: Vector3 = partner.get_meta("_visit_admire_pos", Vector3.INF) as Vector3
				var admire_iid := String(partner.get_meta("_visit_admire_iid", ""))
				if admire_p.is_finite():
					partner.face_towards_world_pos(admire_p, 3.8)
					partner.look_at_curiosity(admire_p + Vector3(0.0, 0.60, 0.0), 3.2, true)
					var v_cls := IsleHeroLifeScript.classify_vignette_item(self, admire_iid)
					if v_cls == "workbench":
						partner.play_tool_action("chin_think_eureka", admire_p)
						partner.show_pixel_bubble("lamp", "", 2.3)
					elif v_cls == "instrument":
						partner.play_tool_action("play_instrument", admire_p)
						partner.show_pixel_bubble("music", "", 2.4)
					elif v_cls == "jukebox":
						partner.play_tool_action("hum_sway", admire_p)
						partner.show_pixel_bubble("music", "", 2.4)
					elif v_cls == "bookshelf_browse":
						partner.play_tool_action("chin_think_eureka", admire_p)
						partner.show_pixel_bubble("book", "", 2.3)
					elif v_cls == "mirror":
						partner.play_tool_action("admire_mirror", admire_p)
						partner.show_pixel_bubble("sparkle", "", 2.3)
					elif v_cls == "hearth":
						partner.play_tool_action("warm_hands", admire_p)
						partner.show_pixel_bubble("fire", "", 2.3)
					else:
						partner.play_tool_action("interact_touch", admire_p)
						partner.show_pixel_bubble("sparkle", "", 2.2)
		else:
			var dir_t := to_t / d_t
			var step_t := minf(d_t, 1.48 * delta)
			var step_vec := dir_t * step_t
			var hero_obs: Array = [player_actor] if (player_actor != null and is_instance_valid(player_actor) and player_actor.visible) else []
			var try_steps: Array[Vector2] = [step_vec]
			var direct_p := partner.current_anchor_pos + Vector3(step_vec.x, 0.0, step_vec.y)
			var blk_h := IsleMotorScript.find_blocking_actor(partner, partner.current_anchor_pos, direct_p, hero_obs, IsleMotorScript.ACTOR_SEP_INDOOR_M, IsleMotorScript.ACTOR_SEP_INDOOR_SEATED_M)
			if blk_h != null:
				for sl_v in IsleMotorScript.build_actor_slide_candidates(step_vec, partner.current_anchor_pos, blk_h.current_anchor_pos, -1.0):
					try_steps.append(sl_v)
			var moved_ok := false
			for sv in try_steps:
				var cand_t := partner.current_anchor_pos + Vector3(sv.x, 0.0, sv.y)
				if not interior_stage.walk.is_point_walkable(cand_t.x, cand_t.z, IsleMotorScript.INDOOR_ACTOR_RADIUS_M):
					continue
				if IsleMotorScript.find_blocking_actor(partner, partner.current_anchor_pos, cand_t, hero_obs, IsleMotorScript.ACTOR_SEP_INDOOR_M, IsleMotorScript.ACTOR_SEP_INDOOR_SEATED_M) != null:
					continue
				partner.apply_driven_motion(cand_t, sv.normalized(), sv.length(), 0.0)
				moved_ok = true
				break
			if not moved_ok:
				if bool(partner.get_meta("_visit_departing", false)):
					interior_stage.remove_indoor_npcs_except([])
					if autonomy != null:
						autonomy.sync_partner_schedule_on_boot_or_jump(vid, villagers, tile_map, world_props, clock.get_current_day_key(), cur_hr_v)
				else:
					partner.set_meta("_visit_walk_wps", [])
					partner.apply_driven_motion(partner.current_anchor_pos, dir_t, 0.0, 0.0)
		return
	if not bool(partner.get_meta("_visit_greet_done", false)) and player_actor != null:
		var bcd0 := float(partner.get_meta("_visit_beat_cd", 0.5)) - delta
		if bcd0 > 0.0:
			partner.set_meta("_visit_beat_cd", bcd0)
			return
		partner.set_meta("_visit_greet_done", true)
		partner.set_meta("_visit_beat_cd", 6.5)
		partner.face_towards_world_pos(player_actor.current_anchor_pos, 3.6)
		partner.look_at_curiosity(player_actor.current_anchor_pos + Vector3(0.0, 0.95, 0.0), 3.0, true)
		partner.trigger_greet_hop()
		partner.show_pixel_bubble("heart", "", 2.5)
		if hero_life != null:
			hero_life.notify_partner_wave(self, partner.current_anchor_pos)
		return
	var duo_cd := maxf(0.0, float(partner.get_meta("_visit_duo_cd", 8.0)) - delta)
	partner.set_meta("_visit_duo_cd", duo_cd)
	if duo_cd <= 0.0 and player_actor != null and hero_life != null and hero_life.local(self):
		var dist_h := partner.current_anchor_pos.distance_to(player_actor.current_anchor_pos)
		if dist_h <= 3.35 and dist_h >= 0.85:
			partner.set_meta("_visit_duo_cd", randf_range(15.0, 22.0))
			partner.set_meta("_visit_beat_cd", 6.0)
			if randf() < 0.52:
				var c_wins := randf() < 0.5
				if hero_life.notify_partner_duo_game(self, "rps", partner.current_anchor_pos, c_wins):
					partner.face_towards_world_pos(player_actor.current_anchor_pos, 4.0)
					partner.play_tool_action("rps_throw", player_actor.current_anchor_pos)
					partner.show_pixel_bubble("think", "", 1.15)
					partner.set_meta("_visit_rps_rem", 1.16)
					partner.set_meta("_visit_rps_won", not c_wins)
					return
			else:
				if hero_life.notify_partner_duo_game(self, "sync_dance", partner.current_anchor_pos, true):
					var cy_in := deg_to_rad(partner.cam_yaw_deg)
					partner.face_towards_world_pos(partner.current_anchor_pos + Vector3(sin(cy_in), 0.0, cos(cy_in)) * 2.2, 4.0)
					partner.play_tool_action("sync_happy_dance")
					partner.show_pixel_bubble("heart", "", 2.4)
					return
	var bcd := float(partner.get_meta("_visit_beat_cd", 6.0)) - delta
	if bcd > 0.0:
		partner.set_meta("_visit_beat_cd", bcd)
		return
	partner.set_meta("_visit_beat_cd", randf_range(6.8, 11.2))
	var f_items = interior_stage.get_room_items()
	if not f_items.is_empty() and randf() < 0.58:
		var pick_it: Dictionary = f_items[randi_range(0, f_items.size() - 1)] as Dictionary
		var fent: Dictionary = interior_stage.get_furniture_entry(String(pick_it.get("uid", "")))
		if fent.has("world_pos"):
			var fwp: Vector3 = fent["world_pos"] as Vector3
			var appr: Vector3 = interior_stage.walk.clamp_to_nearest_walkable(fwp + Vector3(0.0, 0.0, 1.05))
			if appr.distance_to(fwp) <= 2.4 and (player_actor == null or appr.distance_to(player_actor.current_anchor_pos) >= 0.95):
				var f_path: Dictionary = interior_stage.walk.find_path_world(partner.current_anchor_pos, appr)
				if bool(f_path.get("ok", false)):
					var fwps: Array = f_path.get("waypoints", []) as Array
					if not fwps.is_empty():
						partner.set_meta("_visit_admire_pos", fwp)
						partner.set_meta("_visit_admire_iid", String(pick_it.get("id", "")))
						partner.set_meta("_visit_walk_wps", fwps)
						partner.set_meta("_visit_walk_idx", 1 if fwps.size() > 1 else 0)
						return
	if player_actor != null and partner.current_anchor_pos.distance_to(player_actor.current_anchor_pos) <= 4.2:
		partner.look_at_curiosity(player_actor.current_anchor_pos + Vector3(0.0, 0.95, 0.0), 2.8, true)
	if randf() < 0.52:
		partner.play_tool_action("hum_sway")
		partner.show_pixel_bubble("music", "", 2.2)
	else:
		partner.play_tool_action("chin_think_eureka")
		partner.show_pixel_bubble("sparkle", "", 2.2)


func _tick_partner_fourth_wall_camera(delta: float, is_indoor: bool) -> void:
	if delta >= 0.5 or villagers == null or not villagers.manager_only or ui_root == null or ui_root.is_input_blocked():
		return
	var vid := IsleVillagersScript.MANAGER_ID
	if (autonomy != null and autonomy.get_owner(vid) != "autonomy") or (is_resident_ai_online_fast(vid)):
		return
	var partner: ValleyResidentActor = null
	if is_indoor and is_interior_active():
		partner = interior_stage._indoor_npc_actors.get(vid, null) as ValleyResidentActor
	elif not is_indoor and world_props != null:
		partner = world_props.get_npc_actor(vid)
	if partner == null or not is_instance_valid(partner) or not partner.visible:
		return
	var cd := maxf(0.0, float(partner.get_meta("_fourth_wall_cd", 0.0)) - delta)
	partner.set_meta("_fourth_wall_cd", cd)
	if cd > 0.0 or partner.is_tool_action_active() or (player_controller != null and player_controller.is_moving()):
		partner.set_meta("_fourth_wall_watch_s", 0.0)
		return
	if hero_life != null and hero_life.is_camera_watching_closely(self, partner.current_anchor_pos):
		var ws := float(partner.get_meta("_fourth_wall_watch_s", 0.0)) + delta
		if ws >= 2.5:
			partner.set_meta("_fourth_wall_watch_s", 0.0)
			partner.set_meta("_fourth_wall_cd", 38.0)
			if not partner.is_seated_or_seating():
				var cy_p := deg_to_rad(partner.cam_yaw_deg)
				partner.face_towards_world_pos(partner.current_anchor_pos + Vector3(sin(cy_p), 0.0, cos(cy_p)) * 2.2, 4.0)
			var temp_p := hero_life.Quirks.resolve_temperament(villagers, vid)
			var react_p := hero_life.Quirks.fourth_wall_reaction_for(temp_p, randf())
			partner.play_tool_action(String(react_p.get("action", "fourth_wall_wave")))
			partner.show_pixel_bubble(String(react_p.get("emote", "music")), "", 2.6)
		else:
			partner.set_meta("_fourth_wall_watch_s", ws)
	else:
		partner.set_meta("_fourth_wall_watch_s", maxf(0.0, float(partner.get_meta("_fourth_wall_watch_s", 0.0)) - delta * 1.5))


func switch_interior_room(target_room: String, entry: String = "front") -> Dictionary:
	if not is_interior_active():
		return {"ok": false, "reason": "not_in_interior"}
	_stand_up_if_seated()
	var res = interior_stage.switch_room(target_room, entry)
	if bool(res.get("ok", false)):
		play_actor_interaction(player_actor, "interact_touch")
		if interior_stage.site_id == Cabin.SITE:
			_sync_cabin_indoor_partner()
		elif interior_stage.site_id == "home:player":
			_sync_home_visiting_partner(false)
		ValleyPocketUiTheme.play_sfx("tab", self)
		ui_root.refresh_all_views()
		ui_root.pulse_room_reveal()
	return res


func exit_interior() -> Dictionary:
	if not is_interior_active():
		return {"ok": false, "reason": "not_in_interior"}
	var was_harbor_cafe := is_in_harbor_cafe()
	if hero_life.indoors or not hero_life.activity.is_empty():
		hero_life.interrupt(self, true)
	if villagers.manager_only and villagers.life.mode != "awake":
		if not hero_life.request_rest(self, "awake").ok:
			return {"ok": false, "reason": "wake_failed"}
	_stand_up_if_seated()
	_active_cafe_dine_in_prop = ""
	_active_cafe_dine_in_timer = 0.0
	if ui_root != null and ui_root.is_modal_open("decor_ui"):
		ui_root.decor_ui.close_mode()
	# P0 SAFETY: Evacuate all remote peer actors out of interior_stage BEFORE _teardown_interior_nodes() frees children!
	if (was_harbor_cafe or is_home_multiplayer()) and harbor_peers != null:
		harbor_peers.detach_indoor_peers_before_interior_exit()
	var res = interior_stage.exit()
	if bool(res.get("ok", false)):
		play_actor_interaction(player_actor, "interact_touch")
		_flush_deferred_autosave_on_transition()
		_play_world_foley("door_step")
		ValleyPocketUiTheme.play_sfx("open", self)
		if was_harbor_cafe:
			var out_g = _harbor_peers_script().world_to_grid(player_actor.current_anchor_pos) if player_actor != null else Vector2(56.0, 54.0)
			if harbor_net != null:
				harbor_net.send_move(out_g.x, out_g.y, out_g.x, out_g.y, [], "outdoors")
				harbor_net.send_state({"zone": "outdoors", "cx": out_g.x, "cz": out_g.y, "seat_uid": ""})
			if _harbor_peers != null:
				harbor_peers.refresh_for_local_zone()
			_sync_harbor_cafe_outdoor_presence()
		_apply_season_visuals()
		_sync_world_visual_hooks()
		_sync_player_handheld_prop()
		var out_cell := get_player_cell()
		var out_acre := IsleTileMapScript.cell_to_acre(out_cell.x, out_cell.y)
		_refresh_fauna_and_water_anchors(out_acre)
		_sync_isle_atmosphere(true)
		if ui_root != null:
			ui_root.pulse_room_reveal()
	return res


func _on_interior_changed(active: bool, _site_id: String, _room_id: String) -> void:
	if is_home_multiplayer():
		if active:
			harbor_peers.ensure_indoor_peers_root(interior_stage)
		else:
			harbor_peers.detach_indoor_peers_before_interior_exit()
		harbor_peers.refresh_for_local_zone()
		home_visit.sync_zone()
	_ctx_prompt_sig = ""
	_indoor_ctx_prompt_sig = ""
	if terrain_chunks != null:
		terrain_chunks.reset_predictive_pregen()
	if world_props != null:
		world_props.reset_predictive_tree_prewarm()
	if not active and interior_stage != null and interior_stage.has_method("clear_room_draft_preview"):
		interior_stage.call("clear_room_draft_preview")
		_last_previewed_room_draft_id = ""
	if active and _site_id == Cabin.SITE:
		_mark_cabin_theme_browsed_if_active()
	if ui_root == null:
		return
	if ui_root.has_method("set_harbor_interior_active"):
		ui_root.call("set_harbor_interior_active", active and is_multiplayer_active())
	ui_root.hud.in_interior = active
	ui_root.hud.interior_editable = active and bool(interior_stage.current_spec.get("editable", false))
	ui_root.hud.room_light_on = interior_stage.is_ceiling_light_on() if (active and interior_stage != null) else true
	ui_root.hud.home_stage = home.stage if home != null else 0
	ui_root.hud._layout_controls()
	ui_root.hud.queue_redraw()


func _update_indoor_context_prompt(delta_s: float = 0.016) -> void:
	if not is_interior_active() or player_actor == null or ui_root == null:
		return
	var dec_open := ui_root.is_modal_open("decor_ui")
	var p := player_actor.current_anchor_pos
	var rest_in := String(villagers.life.mode) if (villagers != null and villagers.life != null) else "awake"
	var w_rev_in := int(session.world_revision) if session != null else 0
	var in_sig := "%d:%d|%s|%s|%d|%d|%s|%d" % [
		int(roundf(p.x * 6.0)), int(roundf(p.z * 6.0)),
		interior_stage.site_id, interior_stage.room_id,
		w_rev_in, 1 if dec_open else 0, rest_in, 1 if _indoor_seated else 0,
	]
	_indoor_ctx_prompt_refresh_acc += delta_s
	if in_sig == _indoor_ctx_prompt_sig and _indoor_ctx_prompt_refresh_acc < 0.15:
		return
	_indoor_ctx_prompt_sig = in_sig
	_indoor_ctx_prompt_refresh_acc = 0.0
	if dec_open:
		_push_nearby_entries([])
		return
	if _is_player_resting():
		var wk_in_lbl := "唤醒" if String(villagers.life.mode) == "sleep" else "起身"
		var wk_in_act := {"kind": "wake_from_rest", "label": wk_in_lbl, "icon": "sun", "immediate": true}
		_push_nearby_entries([_make_nearby_entry("wake_from_rest", wk_in_lbl, [wk_in_act], 0.0, 0, "sun", wk_in_lbl, wk_in_act)])
		return
	var p2 := Vector2(p.x, p.z)
	var entries: Array[Dictionary] = []
	if companion_moment != null and companion_moment.is_moment_active():
		var in_m_pills := IsleContextMenuScript.build_show_and_tell_pills(companion_moment.get_active_moment())
		var ent_im := _make_nearby_entry("companion_moment", "展示小物", in_m_pills, 0.0, 6, "sparkle")
		if not ent_im.is_empty():
			entries.append(ent_im)
	if interior_stage.site_id == Cabin.SITE and interior_stage.room_id == "main" and interior_stage.has_method("get_exhibition_plinth_node"):
		for slot_id in ["exhibit_plinth_0", "exhibit_plinth_1"]:
			var pnode: Node3D = interior_stage.call("get_exhibition_plinth_node", slot_id) as Node3D
			if pnode != null and is_instance_valid(pnode):
				var pwp := pnode.global_position
				var d_ep := Vector2(p.x - pwp.x, p.z - pwp.z).length()
				if d_ep <= 2.2:
					var ep_acts := _build_exhibition_slot_actions(slot_id, pwp, true)
					var ep_lbl := "我的展台" if slot_id == "exhibit_plinth_0" else "搭档展台"
					var ent_ep := _make_nearby_entry("exhibit:%s" % slot_id, ep_lbl, ep_acts, d_ep, 22, "stamp")
					if not ent_ep.is_empty():
						entries.append(ent_ep)

	# 1. Nearby indoor NPCs (Partner in Partner Cabin lobby/upstairs or visiting player home, cafe guests)
	if interior_stage.site_id in ["cafe_shop", Cabin.SITE, "home:player"]:
		var npc_near_r := 4.85 if (interior_stage.site_id == Cabin.SITE and interior_stage.room_id == "main") else (4.20 if interior_stage.site_id == "cafe_shop" else 3.05)
		for in_npc in interior_stage.get_nearby_indoor_npcs(p, npc_near_r):
			var nid := String(in_npc.get("npc_id", ""))
			var n_acts := _build_indoor_npc_actions(in_npc, true)
			if not n_acts.is_empty():
				var n_name := db.get_npc_name(nid)
				if nid == IsleVillagersScript.MANAGER_ID and villagers != null and not villagers.manager_name.is_empty():
					n_name = villagers.manager_name
				var ent_n := _make_nearby_entry("in_npc:%s" % nid, n_name, n_acts, float(in_npc.get("dist", 1.0)), 10, "chat")
				if not ent_n.is_empty():
					entries.append(ent_n)

	# 2. Nearby indoor room links / stairs / doorways
	for lk_v in (interior_stage.current_mask_info.get("links", []) as Array):
		var lk := lk_v as Dictionary
		var lr: Rect2 = lk.get("rect", Rect2()) as Rect2
		if lr.has_area() and lr.grow(1.15).has_point(p2):
			var lc := lr.get_center()
			var lk_lbl := String(lk.get("label", "前往房间"))
			var lk_a := {
				"kind": "switch_room",
				"target_room": String(lk.get("target_room", "main")),
				"entry": String(lk.get("entry", "front")),
				"label": lk_lbl,
				"icon": "home",
				"stand_pos": Vector3(lc.x, 0.0, lc.y),
				"face_pos": Vector3(lc.x, 0.0, lc.y),
				"interact_rect": lr,
			}
			var ent_lk := _make_nearby_entry("link:%s:%s" % [String(lk.get("target_room", "")), String(lk.get("entry", ""))], lk_lbl, [lk_a], _dist_to_rect2(p2, lr), 18, "home", lk_lbl)
			if not ent_lk.is_empty():
				entries.append(ent_lk)

	# 3. ALL Nearby indoor furniture & showroom displays
	for it_v in interior_stage.get_room_items():
		var it := it_v as Dictionary
		var f_uid := String(it.get("uid", ""))
		if f_uid.is_empty():
			continue
		if interior_stage.site_id == Cabin.SITE and f_uid == "counter" and not is_visiting_home():
			continue
		var fent = interior_stage.get_furniture_entry(f_uid)
		if fent.is_empty() or not fent.has("world_pos"):
			continue
		var frect := _indoor_furniture_rect(fent)
		var edge_d := _dist_to_rect2(p2, frect)
		if edge_d > 1.38:
			continue
		var fpos: Vector3 = fent["world_pos"] as Vector3
		var f_acts := _build_indoor_furniture_actions(fent, fpos, true)
		if f_acts.is_empty():
			continue
		var fiid := String(fent.get("id", ""))
		var fname := db.get_item_name(fiid)
		var single_ov := ""
		if f_acts.size() == 1 and String(f_acts[0].get("kind", "")) != "cabin_buy":
			var a0_lbl := String(f_acts[0].get("label", ""))
			if a0_lbl in ["坐下", "开灯", "关灯", "点火", "熄火", "小憩", "入睡"]:
				single_ov = "%s · %s" % [a0_lbl, fname]
		var ent_f := _make_nearby_entry("in_furn:%s" % f_uid, fname, f_acts, edge_d, 25, "sparkle", single_ov)
		if not ent_f.is_empty():
			entries.append(ent_f)

	# 4. Exit mat (Partner Cabin "离开小屋"; home "走出家门" filtered cleanly by HUD since top-left has exit keycap)
	var er: Rect2 = interior_stage.current_mask_info.get("exit_rect", Rect2()) as Rect2
	if er.has_area() and er.grow(0.55).has_point(p2):
		var ec := er.get_center()
		var ex_lbl := "离开小屋" if interior_stage.site_id == Cabin.SITE else "走出家门"
		var ex_a := {"kind": "exit_interior", "label": ex_lbl, "icon": "logout", "stand_pos": Vector3(ec.x, 0.0, ec.y - 0.15), "face_pos": Vector3(ec.x, 0.0, ec.y + 0.4), "interact_rect": er}
		entries.append(_make_nearby_entry("exit_interior", ex_lbl, [ex_a], _dist_to_rect2(p2, er), 40, "logout", ex_lbl, {"kind": "exit_interior"}))

	_push_nearby_entries(entries)


func _on_enter_interior_decor() -> void:
	if _ensure_interior_stage() == null:
		return
	if _is_player_resting():
		if ui_root != null:
			ui_root.show_toast("需先起身")
		return
	if not interior_stage.is_active:
		var er := enter_player_home("main")
		if not bool(er.get("ok", false)):
			return
	hero_life.interrupt(self, true)
	_stand_up_if_seated()
	ui_root.open_decor_mode()
	_sync_player_handheld_prop()


func _on_interior_op(op: Dictionary) -> void:
	if is_visiting_home():
		var req_r := {"ok": false, "reason": "forbidden"}
		var g_kind := String(op.get("kind", ""))
		if op.get("source", "pocket") == "pocket" and g_kind in ["place", "move", "stow", "rotate"]:
			req_r = home_visit.ops.request(g_kind, {
				"pid": String(op.get("uid", "")),
				"cx": float(op.get("x2", 0)) / 2.0,
				"cz": float(op.get("z2", 0)) / 2.0,
				"rot": posmod(roundi(float(op.get("rot", 0)) / 90.0), 4),
				"slot": int(op.get("source_idx", -1)),
			})
		if ui_root != null and ui_root.is_modal_open("decor_ui") and ui_root.decor_ui != null and ui_root.decor_ui.has_method("notify_interior_op_result"):
			ui_root.decor_ui.call("notify_interior_op_result", op, req_r)
		return
	if _indoor_seated or _is_player_resting():
		ui_root.show_toast("先起身再布置")
		return
	var pc2 := IsleRoomLayoutScript.world_to_cell2(player_actor.current_anchor_pos.x, player_actor.current_anchor_pos.z) if player_actor != null else Vector2i(99999, 99999)
	var kind := String(op.get("kind", "edit"))
	var pre_uid := String(op.get("uid", ""))
	var pre_ent: Dictionary = interior_stage.get_furniture_entry(pre_uid) if (is_interior_active() and not pre_uid.is_empty()) else {}
	var pre_wp: Vector3 = pre_ent.get("world_pos", Vector3.ZERO) as Vector3
	var s_idx_op := int(op.get("source_idx", op.get("slot_idx", -1)))
	var pre_slot_d: Dictionary = (home.storage_items[s_idx_op] if (String(op.get("source", "pocket")) == "storage" and s_idx_op >= 0 and s_idx_op < home.storage_items.size()) else pockets.get_slot(s_idx_op)) if kind == "place" else {}
	var op_eff: Dictionary = op.duplicate(true)
	var target_rid := String(op_eff.get("room_id", interior_stage.room_id if interior_stage != null else "main"))
	op_eff["occupied_uids"] = _sync_runtime_occupied_uids_for_room(target_rid)
	var defer_in_io: bool = kind in ["place", "move", "stow", "set_theme", "set_floor_pattern"]
	var res := session.commit_op("player", "interior_%s" % kind, func() -> Dictionary:
		if is_home_multiplayer() and home_visit != null and home != null and home.rooms.has(target_rid):
			var r_items_chk: Array = home.rooms[target_rid].get("items", []) as Array
			if kind in ["move", "stow", "rotate"]:
				var h_idx: int = home._find_room_item_index(r_items_chk, pre_uid)
				if h_idx >= 0 and home_visit.ops.is_indoor_group_in_use_for_host(target_rid, r_items_chk, h_idx):
					return {"ok": false, "reason": "occupied", "label": "访客正在使用该家具或桌面桌游，暂时无法挪动或收起"}
			if kind in ["place", "move", "rotate"]:
				var cur_it: Dictionary = home.find_room_item(target_rid, pre_uid) if kind != "place" else {}
				var h_iid := String(pre_slot_d.get("id", "")) if kind == "place" else String(cur_it.get("id", ""))
				var h_x2 := int(cur_it.get("x2", 0)) if kind == "rotate" else int(op_eff.get("x2", 0))
				var h_z2 := int(cur_it.get("z2", 0)) if kind == "rotate" else int(op_eff.get("z2", 0))
				var h_rot := posmod(int(cur_it.get("rot", 0)) + 90, 360) if kind == "rotate" else posmod(int(op_eff.get("rot", 0)), 360)
				var h_ign := "" if kind == "place" else pre_uid
				if home_visit.ops.is_indoor_rect_in_use_for_host(target_rid, r_items_chk, h_iid, h_x2, h_z2, h_rot, h_ign):
					return {"ok": false, "reason": "occupied", "label": "访客正在使用该桌面或桌游，暂时无法摆放"}
		var r_in := home.apply_interior_op(op_eff, pockets, db, pc2, tile_map, nook_miles)
		if bool(r_in.get("ok", false)) and kind == "place":
			sync_decor_placed_peak()
		if bool(r_in.get("ok", false)) and kind == "stow" and concert != null and not concert.active_indoor_song_id.is_empty():
			if not _house_has_any_jukebox():
				concert.set_active_indoor_song("")
				r_in["jukebox_auto_stopped"] = true
		return r_in
	, "", {}, defer_in_io)
	if bool(res.get("ok", false)):
		if bool(res.get("jukebox_auto_stopped", false)):
			_stop_indoor_jukebox_midi()
		if kind in ["place", "move", "stow"]:
			_play_world_foley("furniture_pop")
		if kind == "stow" and thumb_baker != null and thumb_baker.has_method("queue_bake_item"):
			var st_iid := String(res.get("item_id", ""))
			var st_var := String(res.get("variant", "")).strip_edges()
			if not st_iid.is_empty() and not st_var.is_empty() and st_var != "normal":
				thumb_baker.call("queue_bake_item", st_iid, st_var)
		if is_interior_active():
			interior_stage.reconcile(kind in ["set_theme", "set_floor_pattern"])
		if kind == "stow":
			play_actor_interaction(player_actor, "pickup_surface", pre_wp, String(res.get("item_id", pre_ent.get("id", ""))), String(res.get("variant", "")), "pickup")
		elif kind in ["place", "move"] and is_interior_active():
			var post_uid := String(res.get("uid", pre_uid))
			var post_ent: Dictionary = interior_stage.get_furniture_entry(post_uid) if not post_uid.is_empty() else {}
			var post_wp: Vector3 = post_ent.get("world_pos", pre_wp) as Vector3
			var pl_iid := String(post_ent.get("id", pre_slot_d.get("id", "")))
			play_actor_interaction(player_actor, "place_item", post_wp, pl_iid if kind == "place" else "", String(pre_slot_d.get("variant", "")), "place")
		ui_root.refresh_all_views()
	else:
		var lbl := String(res.get("label", ""))
		if lbl.is_empty():
			var r_in_err := String(res.get("reason", ""))
			if r_in_err == "occupied":
				lbl = "这件家具正在使用中，暂时无法挪动或收起"
			elif r_in_err == "habitat_not_empty":
				lbl = "请先取出生态缸里的生物"
		if not lbl.is_empty():
			ui_root.show_toast(lbl)
	if ui_root != null and ui_root.is_modal_open("decor_ui") and ui_root.decor_ui != null and ui_root.decor_ui.has_method("notify_interior_op_result"):
		ui_root.decor_ui.call("notify_interior_op_result", op, res)


func _on_home_roof_color(rc: String) -> void:
	var res := session.commit_op("player", "set_roof_color", func() -> Dictionary:
		return home.apply_interior_op({"kind": "set_roof_color", "roof_color": rc}, pockets, db, Vector2i(99999, 99999), tile_map)
	)
	if bool(res.get("ok", false)):
		ValleyPocketUiTheme.play_sfx("confirm", self)
		if world_props != null and player_actor != null:
			var pc := get_player_cell()
			world_props.sync_active_props(IsleTileMapScript.cell_to_acre(pc.x, pc.y), 1, true)
		ui_root.refresh_all_views()


func _on_shop_buy_limited(idx: int) -> void:
	_guard_clock_before_economic_op()
	var hr := int(clock.get_datetime().get("hour", 10))
	var cur_dk := clock.get_current_day_key()
	var res := session.commit_op("player", "shop_buy_limited", func() -> Dictionary:
		return shop.buy_limited(idx, pockets, wallet, db, nook_stop, nook_miles, hr, cur_dk)
	)
	if bool(res.get("ok", false)):
		play_actor_interaction(player_actor, "pickup_surface", Vector3.ZERO, String(res.get("item_id", "")), "", "pickup")
		ValleyPocketUiTheme.play_sfx("confirm", self)
		ui_root.refresh_all_views()
	else:
		var r := String(res.get("reason", ""))
		ui_root.show_toast("装修中" if r == "store_renovating" else ("已打烊" if r == "store_closed" else "余额或空间不足"))


func _on_shop_buy_cabinet(item_id: String, qty: int) -> void:
	if item_id == "item_candy" and seasonal_events != null:
		buy_october_candy_op()
		return
	_guard_clock_before_economic_op()
	var hr := int(clock.get_datetime().get("hour", 10))
	var cur_dk := clock.get_current_day_key()
	var nf := _get_native_flower_species()
	var res := session.commit_op("player", "shop_buy_cabinet", func() -> Dictionary:
		return shop.buy_cabinet(item_id, qty, pockets, wallet, db, nook_stop, nook_miles, hr, cur_dk, [], session.world_seed, nf)
	)
	if bool(res.get("ok", false)):
		play_actor_interaction(player_actor, "pickup_surface", Vector3.ZERO, item_id, "", "pickup")
		ValleyPocketUiTheme.play_sfx("confirm", self)
		ui_root.refresh_all_views()
	else:
		var r := String(res.get("reason", ""))
		ui_root.show_toast("装修中" if r == "store_renovating" else ("已打烊" if r == "store_closed" else "余额或空间不足"))


func _on_shop_sell_slots(slot_indices: Array, use_dropoff: bool) -> void:
	_guard_clock_before_economic_op()
	var hr := int(clock.get_datetime().get("hour", 10))
	var cur_dk := clock.get_current_day_key()
	var res := session.commit_op("player", "shop_sell", func() -> Dictionary:
		return shop.sell_slots(slot_indices, pockets, wallet, db, onboarding.native_fruit, use_dropoff, nook_miles, hr, town_hall, cur_dk)
	)
	if bool(res.get("ok", false)):
		play_actor_interaction(player_actor, "present_item")
		ValleyPocketUiTheme.play_sfx("success", self)
		if use_dropoff:
			var amt_s := IsleWalletScript.format_number(int(res.get("payout", 0)))
			ui_root.show_toast("明日入账 %s G" % amt_s)
		ui_root.refresh_all_views()
	elif String(res.get("reason", "")) in ["store_closed", "store_renovating"]:
		ui_root.show_toast("已打烊")


func _set_nook_stop_feedback(msg: String, is_err: bool = false) -> void:
	if ui_root == null:
		return
	var shown_in_modal := false
	if ui_root.has_modal_built("nook_stop_modal"):
		var ns = ui_root.nook_stop_modal
		if ns != null and bool(ns.get("is_open")) and ns.has_method("set_feedback"):
			ns.call("set_feedback", msg, is_err)
			shown_in_modal = true
	if not shown_in_modal:
		ui_root.show_toast(msg, 2.6)


func _on_stop_checkin() -> void:
	_set_nook_stop_feedback("储蓄终端已升级为纯粹银行服务", true)


func _on_stop_deposit(amount: int) -> void:
	_guard_clock_before_economic_op()
	var res := session.commit_op("player", "abd_deposit", func() -> Dictionary:
		return nook_stop.abd_deposit(amount, wallet)
	)
	if bool(res.get("ok", false)):
		ValleyPocketUiTheme.play_sfx("confirm", self)
		_set_nook_stop_feedback("已存入 %s G 到储蓄账户" % IsleWalletScript.format_number(int(res.get("deposited", 0))), false)
		ui_root.refresh_all_views()
	else:
		var dr := String(res.get("reason", ""))
		if dr == "abd_cap_exceeded":
			_set_nook_stop_feedback("储蓄账户已达上限", true)
		elif dr == "invalid_amount":
			_set_nook_stop_feedback("请输入有效的存入金额", true)
		else:
			_set_nook_stop_feedback("随身 G 不足，无法存入", true)


func _on_stop_withdraw(amount: int) -> void:
	_guard_clock_before_economic_op()
	var res := session.commit_op("player", "abd_withdraw", func() -> Dictionary:
		return nook_stop.abd_withdraw(amount, wallet)
	)
	if bool(res.get("ok", false)):
		ValleyPocketUiTheme.play_sfx("confirm", self)
		_set_nook_stop_feedback("已取出 %s G 到随身钱包" % IsleWalletScript.format_number(int(res.get("withdrawn", 0))), false)
		ui_root.refresh_all_views()
	else:
		var wr := String(res.get("reason", ""))
		if wr == "pocket_bells_cap_exceeded":
			_set_nook_stop_feedback("随身钱包最多携带 %s G" % IsleWalletScript.format_number(IsleWalletScript.POCKET_BELLS_CAP), true)
		elif wr == "invalid_amount":
			_set_nook_stop_feedback("请输入有效的取出金额", true)
		else:
			_set_nook_stop_feedback("储蓄账户余额不足", true)


func _on_stop_pay_loan(amount: int) -> void:
	_guard_clock_before_economic_op()
	var res := session.commit_op("player", "pay_loan", func() -> Dictionary:
		return home.pay_loan(amount, wallet, true, nook_miles)
	)
	if bool(res.get("ok", false)):
		ValleyPocketUiTheme.play_sfx("success", self)
		_set_nook_stop_feedback("房贷已全部结清！可以申请下一阶扩建啦" if bool(res.get("paid_off", false)) else "已偿还 %s G 房贷" % IsleWalletScript.format_number(int(res.get("paid", 0))), false)
		ui_root.refresh_all_views()


func _on_stop_pay_relocation(use_miles: bool) -> void:
	_guard_clock_before_economic_op()
	var res := session.commit_op("player", "pay_relocation", func() -> Dictionary:
		return home.pay_relocation_fee(onboarding, wallet, use_miles, nook_miles)
	)
	if bool(res.get("ok", false)):
		ValleyPocketUiTheme.play_sfx("success", self)
		_set_nook_stop_feedback("移居套餐已结清！可以建起你的第一座海岛小屋啦！", false)
		ui_root.refresh_all_views()
	else:
		_set_nook_stop_feedback("印记或 G 不足以结清移居套餐", true)


func _on_stop_redeem_miles(offer_id: String) -> void:
	_guard_clock_before_economic_op()
	var res := session.commit_op("player", "redeem_miles", func() -> Dictionary:
		var rr := nook_stop.redeem_miles_offer(offer_id, wallet, pockets, diy, nook_miles, terraforming, island_eval, db, tile_map != null and tile_map.is_lake(), villagers, ugc_registry, designs)
		if bool(rr.get("ok", false)) and nook_stop.has_method("sync_atelier_unlocks"):
			nook_stop.call("sync_atelier_unlocks", ugc_registry, designs)
		return rr
	)
	if bool(res.get("ok", false)):
		if nook_stop.has_method("sync_atelier_unlocks"):
			nook_stop.call("sync_atelier_unlocks", ugc_registry, designs)
		ValleyPocketUiTheme.play_sfx("success", self)
		var msg := "印记兑换成功！"
		if offer_id == "nook_miles_ticket":
			var is_lk_t := tile_map != null and tile_map.is_lake()
			msg = "已兑换「远行券」并放入口袋！前往码头%s即可出发" % ("渡船" if is_lk_t else "水上飞机")
		elif offer_id == "harbor_pass":
			var is_lk_hp := tile_map != null and tile_map.is_lake()
			msg = "已获得「海港航线通行证」！前往码头%s即可永久免费往返公共海港" % ("渡船" if is_lk_hp else "水上飞机")
		elif offer_id == "sketchbook_expand":
			msg = "木工手绘本已扩容至 48 格！"
		elif offer_id == "woodcraft_glaze_pack":
			msg = "已解锁 4 款木工釉彩新色！"
		elif offer_id == "pattern_pro_slots":
			msg = "我的设计画格已扩容至 20 格！"
		elif offer_id == "diy_gallery_plinth":
			msg = "已获得「手作展台」并收录配方！"
		else:
			for o in IsleNookStopScript.MILES_CATALOG:
				if String(o.get("id", "")) == offer_id:
					var okind := String(o.get("kind", ""))
					if okind == "item":
						msg = "已兑换「%s」并放入口袋！" % db.get_item_name(String(o.get("item_id", "")))
					elif okind == "pocket_upgrade":
						msg = "随身口袋已扩容至 %d 格！" % int(o.get("target_cap", 30))
					elif okind in ["recipe", "recipe_pack", "cooking_unlock"]:
						msg = "已学会新配方！前往工作台或厨房即可制作"
					elif okind == "reaction_pack":
						msg = "已学会 4 个新日常表情！打开表情轮盘即可使用"
					elif okind in ["terraform_permit", "terraform_permit_pack"]:
						msg = "已解锁施工许可！打开掌机「施工」即可使用"
					break
		_set_nook_stop_feedback(msg, false)
		ui_root.refresh_all_views()
	else:
		var r := String(res.get("reason", ""))
		if r == "all_recipes_already_learned" or r == "already_redeemed" or r == "already_learned":
			_set_nook_stop_feedback("这项内容你已经拥有啦", true)
		elif r == "designer_not_unlocked":
			_set_nook_stop_feedback("需先解锁地形施工后再兑换此许可", true)
		elif r == "pocket_full":
			_set_nook_stop_feedback("随身口袋已满，请先腾出一个空位再兑换", true)
		elif r == "insufficient_miles":
			_set_nook_stop_feedback("印记不足，在「生活印记」随手集章或开启专注均可积累印记", true)
		else:
			_set_nook_stop_feedback("印记不足、前置未解锁或口袋已满", true)


func _on_stop_order_shopping(item_id: String) -> void:
	if villagers.manager_only:
		if not villagers.cabin.known.has(item_id):
			ui_root.show_toast("搭档小屋还没有这件商品的购买记录")
			return
		CabinUi.confirm(self, {"id": item_id, "uid": villagers.cabin.catalog_uid(item_id), "catalog": true, "price": db.get_item(item_id).buy_price})
		return
	_guard_clock_before_economic_op()
	var res := session.commit_op("player", "order_shopping", func() -> Dictionary:
		return nook_stop.order_shopping_item(item_id, clock.get_current_day_key(), wallet, db, nook_miles, clock.high_water_day_key)
	)
	if bool(res.get("ok", false)):
		ValleyPocketUiTheme.play_sfx("confirm", self)
		ui_root.show_toast("明日送达信箱")
		ui_root.refresh_all_views()
	else:
		ui_root.show_toast("余额不足或今日已满")


func _on_home_upgrade() -> void:
	var res := session.commit_op("player", "upgrade_home", func() -> Dictionary:
		return home.request_house_upgrade(onboarding, true, tile_map, nook_miles)
	)
	if bool(res.get("ok", false)):
		_play_world_foley("cottage_fanfare")
		ValleyPocketUiTheme.play_sfx("success", self)
		var pc := get_player_cell()
		if world_props != null and onboarding.player_tent_cell.x >= 0:
			world_props.spawn_building_ceremony_fx(tile_map.cell_center_world(onboarding.player_tent_cell.x + 2, onboarding.player_tent_cell.y + 2))
		world_props.sync_active_props(IsleTileMapScript.cell_to_acre(pc.x, pc.y), 1, true)
		_sync_world_visual_hooks()
		if is_interior_active():
			interior_stage.reconcile(true)
			_on_interior_changed(true, interior_stage.site_id, interior_stage.room_id)
		ui_root.refresh_all_views()
	else:
		ui_root.show_toast("请先搭好帐篷" if onboarding.tent_pending else "请先结清当前房贷")


func _on_home_storage_upgrade() -> void:
	var res := renovation_upgrade_storage_op()
	if bool(res.get("ok", false)):
		ValleyPocketUiTheme.play_sfx("success", self)
		ui_root.refresh_all_views()
	else:
		var r := String(res.get("reason", ""))
		if r == "max_storage":
			ui_root.show_toast("仓库已达上限")
		elif r == "insufficient_bells":
			ui_root.show_toast("余额不足")
		elif r == "need_house_for_storage":
			ui_root.show_toast("需先升级房屋")


# =============================================================================
# House Renovation & Procedural Exterior Customization Transactional APIs
# =============================================================================
func _home_has_room_item(rid: String, uid: String) -> bool:
	if home == null or rid.is_empty() or not home.rooms.has(rid):
		return false
	if uid.is_empty():
		return true
	var rd: Dictionary = home.rooms[rid] as Dictionary
	for it_v in (rd.get("items", []) as Array):
		if it_v is Dictionary and String((it_v as Dictionary).get("uid", "")) == uid:
			return true
	return false


func _reconcile_persisted_home_refs_after_delivery() -> Dictionary:
	## Runs INSIDE the atomic delivery commit_op so removed/displaced beds NEVER leave dangling
	## `life.bed` or stale `sleep`/`rest` states on disk, while preserving unaffected beds untouched!
	var woke_bed := false
	if villagers != null and villagers.life != null:
		var life := villagers.life
		var b: Dictionary = life.bed
		if not b.is_empty():
			var br := String(b.get("room", ""))
			var bu := String(b.get("uid", ""))
			if not _home_has_room_item(br, bu):
				life.bed = {}
				if life.home_rest and life.mode != "awake":
					life.mode = "awake"
					life.home_rest = false
					life.sleep_at = 0
					woke_bed = true
		elif life.home_rest and life.mode != "awake" and not home.rooms.has("main"):
			life.mode = "awake"
			life.home_rest = false
			life.sleep_at = 0
			woke_bed = true
	var stopped_jukebox := false
	if concert != null and not concert.active_indoor_song_id.is_empty() and not _house_has_any_jukebox():
		concert.set_active_indoor_song("")
		stopped_jukebox = true
	return {"woke_bed": woke_bed, "stopped_jukebox": stopped_jukebox}


func _reconcile_runtime_home_refs_after_delivery(woke_bed: bool) -> void:
	## Cleans up live seated/resting/activity references ONLY when their room or furniture UID was
	## removed/displaced during renovation delivery; leaves unaffected seating/sleeping/activities intact!
	var seat_invalid := false
	if _indoor_seated and is_interior_active() and interior_stage.site_id == "home:player":
		var check_room = _indoor_seat_room if not _indoor_seat_room.is_empty() else interior_stage.room_id
		if not home.get_unlocked_rooms().has(check_room) or not _home_has_room_item(check_room, _indoor_seat_uid):
			seat_invalid = true
	if woke_bed or seat_invalid:
		if hero_life != null:
			hero_life.resume_after_rest = false
			hero_life.interrupt(self, true)
		_stand_up_if_seated(true)
		if player_actor != null:
			player_actor.clear_activity_posture()
			player_actor.clear_pixel_bubble()
	elif hero_life != null:
		# Interrupt active home plan ONLY if its targeted room or furniture UID was displaced
		var hp: Dictionary = hero_life.plan
		var hp_kind := String(hp.get("kind", ""))
		if not hp.is_empty() and hp_kind in hero_life.AT_HOME:
			var hp_room := String(hp.get("room", interior_stage.room_id if (is_interior_active()) else "main"))
			var hp_uid := String(hp.get("uid", ""))
			if not home.get_unlocked_rooms().has(hp_room) or (not hp_uid.is_empty() and not _home_has_room_item(hp_room, hp_uid)):
				hero_life.interrupt(self, true)
		elif not hero_life.book_source.is_empty() and is_interior_active() and interior_stage.site_id == "home:player":
			if not _home_has_room_item(interior_stage.room_id, hero_life.book_source):
				hero_life.interrupt(self, true)


func _refresh_after_house_visual_change(rebuild_nav: bool = false, woke_bed: bool = false) -> void:
	if rebuild_nav and tile_nav != null and tile_map != null:
		tile_nav.setup(tile_map)
		if sea_field != null:
			sea_field.rebuild(tile_map, tile_nav)
	if world_props != null:
		var pc := get_player_cell()
		world_props.sync_active_props(IsleTileMapScript.cell_to_acre(pc.x, pc.y), 1, true)
		_sync_world_visual_hooks()
	_reconcile_runtime_home_refs_after_delivery(woke_bed)
	if is_interior_active() and interior_stage.site_id == "home:player":
		if concert == null or concert.active_indoor_song_id.is_empty() or not _house_has_any_jukebox():
			_stop_indoor_jukebox_midi()
		if not home.get_unlocked_rooms().has(interior_stage.room_id):
			_stand_up_if_seated(true)
			interior_stage.switch_room("main", "front")
		else:
			interior_stage.reconcile(true)
			if player_actor != null and interior_stage.walk != null and not _indoor_seated:
				var p_in := player_actor.current_anchor_pos
				if not interior_stage.walk.is_point_walkable(p_in.x, p_in.z, 0.16):
					var clamped_in = interior_stage.walk.clamp_to_nearest_walkable(p_in, Vector3.ZERO)
					player_actor.current_anchor_pos = clamped_in
					player_actor.position = clamped_in
		_on_interior_changed(true, interior_stage.site_id, interior_stage.room_id)
	if ui_root != null:
		ui_root.refresh_all_views()


func _on_house_renovation_delivered_visual(deliv: Dictionary) -> void:
	if not bool(deliv.get("delivered", false)):
		return
	_play_world_foley("cottage_fanfare")
	ValleyPocketUiTheme.play_sfx("success", self)
	if world_props != null and onboarding.player_tent_cell.x >= 0:
		var fp := _get_player_house_footprint()
		world_props.spawn_building_ceremony_fx(tile_map.cell_center_world(int(fp["cx"]) + int(int(fp["w"]) / 2), int(fp["cz"]) + int(int(fp["h"]) / 2)))
	_refresh_after_house_visual_change(true, bool(deliv.get("woke_bed", false)))
	if ui_root != null:
		var disp_n := int(deliv.get("displaced_count", 0))
		var msg := "住宅改建已完工交付！" if disp_n <= 0 else ("住宅改建已完工！%d 件家具已转入免费临时收纳" % disp_n)
		ui_root.show_toast(deliv.get("yard", {}).get("message", msg))


func check_and_deliver_house_renovation() -> Dictionary:
	if home == null or home.renovation == null or not home.renovation.is_under_construction():
		return {"delivered": false}
	if tile_map != null and tile_map.write_fence:
		return {"delivered": false, "reason": "write_fence"}
	if session.read_only or session.commit_unknown_locked:
		return {"delivered": false, "reason": "read_only"}
	_guard_clock_before_economic_op()
	# Pure read-only precheck FIRST: avoid ANY repeated save commit writes while timer running or site blocked!
	var pre := home.renovation.can_deliver_construction_now(home, tile_map, onboarding, clock)
	if not bool(pre.get("can_deliver", false)):
		return {
			"delivered": false,
			"reason": String(pre.get("reason", "not_ready")),
			"remaining_sec": int(pre.get("remaining_sec", 0)),
			"conflicts": pre.get("conflicts", []),
		}
	var res := session.commit_op("system", "house_renovation_deliver", func() -> Dictionary:
		var d := home.renovation.check_and_deliver_construction(home, tile_map, onboarding, db, clock, mailbox)
		if bool(d.get("delivered", false)):
			if home.stage >= 1 and onboarding != null and onboarding.phone_unlocked and island_eval != null:
				island_eval.island_designer_unlocked = true
				onboarding.unlock_app("designer")
			if nook_miles != null:
				nook_miles.record_stat("homestead_projects_built", 1)
			var ref_r := _reconcile_persisted_home_refs_after_delivery()
			d["woke_bed"] = bool(ref_r.get("woke_bed", false))
		return {"ok": bool(d.get("delivered", false)), "delivery": d}
	)
	var deliv: Dictionary = res.get("delivery", {}) as Dictionary if res.get("delivery") is Dictionary else {}
	if bool(res.get("ok", false)) and bool(deliv.get("delivered", false)):
		_on_house_renovation_delivered_visual(deliv)
	return deliv


func renovation_quote(bp: Dictionary, preferred_origin: Vector2i = Vector2i(-999, -999)) -> Dictionary:
	if home == null or home.renovation == null:
		return {"ok": false, "reason": "missing_home"}
	return home.renovation.quote_blueprint(bp, home, tile_map, onboarding, db, preferred_origin)


func renovation_save_draft_op(draft_id: String, title: String, note: String, bp: Dictionary, preferred_origin: Vector2i = Vector2i(-999, -999)) -> Dictionary:
	var res := session.commit_op("player", "renovation_save_draft", func() -> Dictionary:
		return home.renovation.save_draft("player", draft_id, title, note, bp, home, tile_map, onboarding, db, clock, preferred_origin)
	)
	if bool(res.get("ok", false)) and ui_root != null:
		ValleyPocketUiTheme.play_sfx("confirm", self)
		ui_root.refresh_all_views()
	return res


func renovation_review_draft_op(draft_id: String, decision: String, comment: String = "") -> Dictionary:
	var res := session.commit_op("player", "renovation_review_draft", func() -> Dictionary:
		return home.renovation.review_draft("player", draft_id, decision, comment, clock)
	)
	if bool(res.get("ok", false)) and ui_root != null:
		ValleyPocketUiTheme.play_sfx("confirm", self)
		ui_root.refresh_all_views()
	return res


func renovation_delete_draft_op(draft_id: String) -> Dictionary:
	var res := session.commit_op("player", "renovation_delete_draft", func() -> Dictionary:
		return home.renovation.delete_draft("player", draft_id)
	)
	if bool(res.get("ok", false)) and ui_root != null:
		ValleyPocketUiTheme.play_sfx("confirm", self)
		ui_root.refresh_all_views()
	return res


func renovation_apply_cosmetic_op(bp: Dictionary) -> Dictionary:
	_guard_clock_before_economic_op()
	var res := session.commit_op("player", "renovation_apply_cosmetic", func() -> Dictionary:
		return home.renovation.apply_cosmetic("player", bp, home, wallet, tile_map, onboarding, db)
	)
	if bool(res.get("ok", false)):
		ValleyPocketUiTheme.play_sfx("success", self)
		_refresh_after_house_visual_change(false)
		if ui_root != null:
			ui_root.show_toast("房屋外观已焕新！")
	return res


func renovation_approve_draft_op(draft_id: String, move_yard: Variant = null) -> Dictionary:
	_guard_clock_before_economic_op()
	var res := session.commit_op("player", "renovation_approve_draft", func() -> Dictionary:
		var result := home.renovation.approve_draft_to_project("player", draft_id, home, tile_map, onboarding, db, clock)
		if result.ok and move_yard is bool:
			home.renovation.active_project.move_yard = move_yard
		return result
	)
	if bool(res.get("ok", false)) and ui_root != null:
		ValleyPocketUiTheme.play_sfx("success", self)
		ui_root.refresh_all_views()
	return res


func renovation_create_project_op(title: String, bp: Dictionary, preferred_origin: Vector2i = Vector2i(-999, -999), move_yard: Variant = null) -> Dictionary:
	_guard_clock_before_economic_op()
	var res := session.commit_op("player", "renovation_create_project", func() -> Dictionary:
		var result := home.renovation.create_project_from_blueprint("player", title, bp, home, tile_map, onboarding, db, clock, preferred_origin)
		if result.ok and move_yard is bool:
			home.renovation.active_project.move_yard = move_yard
		return result
	)
	if bool(res.get("ok", false)) and ui_root != null:
		ValleyPocketUiTheme.play_sfx("success", self)
		ui_root.refresh_all_views()
	return res


func renovation_deposit_funds_op(amount: int) -> Dictionary:
	_guard_clock_before_economic_op()
	var res := session.commit_op("player", "renovation_deposit_funds", func() -> Dictionary:
		return home.renovation.deposit_funds("player", amount, wallet, clock)
	)
	if bool(res.get("ok", false)) and ui_root != null:
		ValleyPocketUiTheme.play_sfx("confirm", self)
		ui_root.refresh_all_views()
	return res


func renovation_deposit_materials_op(item_id: String, qty: int) -> Dictionary:
	_guard_clock_before_economic_op()
	var res := session.commit_op("player", "renovation_deposit_materials", func() -> Dictionary:
		return home.renovation.deposit_materials("player", item_id, qty, pockets, home, db, clock)
	)
	if bool(res.get("ok", false)) and ui_root != null:
		ValleyPocketUiTheme.play_sfx("confirm", self)
		ui_root.refresh_all_views()
	return res


func renovation_commission_procurement_op(item_id: String, qty: int) -> Dictionary:
	_guard_clock_before_economic_op()
	var res := session.commit_op("player", "renovation_procurement", func() -> Dictionary:
		return home.renovation.commission_procurement("player", item_id, qty, wallet, clock)
	)
	if bool(res.get("ok", false)) and ui_root != null:
		ValleyPocketUiTheme.play_sfx("confirm", self)
		ui_root.refresh_all_views()
	return res


func renovation_revise_project_op(new_bp: Dictionary, preferred_origin: Vector2i = Vector2i(-999, -999), move_yard: Variant = null) -> Dictionary:
	_guard_clock_before_economic_op()
	var res := session.commit_op("player", "renovation_revise_project", func() -> Dictionary:
		var result := home.renovation.revise_active_project("player", new_bp, home, wallet, tile_map, onboarding, db, preferred_origin)
		if result.ok and move_yard is bool:
			home.renovation.active_project.move_yard = move_yard
		return result
	)
	if bool(res.get("ok", false)) and ui_root != null:
		ValleyPocketUiTheme.play_sfx("confirm", self)
		ui_root.refresh_all_views()
	return res


func renovation_cancel_project_op() -> Dictionary:
	_guard_clock_before_economic_op()
	var res := session.commit_op("player", "renovation_cancel_project", func() -> Dictionary:
		return home.renovation.cancel_active_project("player", wallet)
	)
	if bool(res.get("ok", false)) and ui_root != null:
		ValleyPocketUiTheme.play_sfx("confirm", self)
		ui_root.refresh_all_views()
	return res


func renovation_start_construction_op(expected_quote_hash: String, use_loan: bool) -> Dictionary:
	_guard_clock_before_economic_op()
	var res := session.commit_op("player", "renovation_start", func() -> Dictionary:
		return home.renovation.start_construction("player", expected_quote_hash, use_loan, home, wallet, tile_map, onboarding, db, clock)
	)
	if bool(res.get("ok", false)):
		ValleyPocketUiTheme.play_sfx("success", self)
		_refresh_after_house_visual_change(false)
		if ui_root != null:
			ui_root.show_toast("改建已开工！施工期间原住宅可照常居住")
	return res


func renovation_upgrade_storage_op() -> Dictionary:
	_guard_clock_before_economic_op()
	return session.commit_op("player", "upgrade_storage_independent", func() -> Dictionary:
		return home.buy_independent_storage_upgrade(wallet)
	)


func renovation_withdraw_escrow_op(idx: int, to_storage: bool = true) -> Dictionary:
	var res := session.commit_op("player", "renovation_withdraw_escrow", func() -> Dictionary:
		return home.renovation.withdraw_escrow_item(idx, to_storage, home, pockets, db)
	)
	if bool(res.get("ok", false)) and ui_root != null:
		ValleyPocketUiTheme.play_sfx("confirm", self)
		ui_root.refresh_all_views()
	return res


func renovation_pay_loan_op(amount: int) -> Dictionary:
	_guard_clock_before_economic_op()
	var res := session.commit_op("player", "renovation_pay_loan", func() -> Dictionary:
		if home.has_method("pay_loan_any"):
			return home.call("pay_loan_any", amount, wallet, nook_miles) as Dictionary
		var r_abd := home.pay_loan(amount, wallet, true, nook_miles)
		if bool(r_abd.get("ok", false)):
			return r_abd
		return home.pay_loan(amount, wallet, false, nook_miles)
	)
	if bool(res.get("ok", false)):
		ValleyPocketUiTheme.play_sfx("success", self)
		if ui_root != null:
			ui_root.refresh_all_views()
	return res


func save_woodcraft_sketch_op(entry: Dictionary) -> Dictionary:
	if ugc_registry == null or session == null:
		return {"ok": false, "reason": "no_registry"}
	var entry_c := entry.duplicate(true)
	if String(entry_c.get("id", "")).strip_edges().is_empty():
		entry_c["id"] = session.alloc_id("sk")
	if int(entry_c.get("updated_day", 0)) <= 0 and clock != null:
		entry_c["updated_day"] = clock.get_current_day_key()
	var res := session.commit_op("player", "woodcraft_save_sketch", func() -> Dictionary:
		return ugc_registry.save_woodcraft_sketch(entry_c)
	, "", {}, true)
	if ui_root != null and ui_root.has_modal_built("woodcraft_studio_modal") and ui_root.woodcraft_studio_modal != null and ui_root.woodcraft_studio_modal.has_method("notify_sketch_save_result"):
		ui_root.woodcraft_studio_modal.call("notify_sketch_save_result", res)
	return res


func delete_woodcraft_sketch_op(sketch_id: String) -> Dictionary:
	if ugc_registry == null or session == null:
		return {"ok": false, "reason": "no_registry"}
	var clean_id := sketch_id.strip_edges()
	var res := session.commit_op("player", "woodcraft_delete_sketch", func() -> Dictionary:
		var ok_del := ugc_registry.delete_woodcraft_sketch(clean_id)
		return {"ok": ok_del, "id": clean_id, "reason": "" if ok_del else "not_found"}
	, "", {}, true)
	if ui_root != null and ui_root.has_modal_built("woodcraft_studio_modal") and ui_root.woodcraft_studio_modal != null and ui_root.woodcraft_studio_modal.has_method("notify_sketch_delete_result"):
		ui_root.woodcraft_studio_modal.call("notify_sketch_delete_result", clean_id, bool(res.get("ok", false)))
	return res


func _on_home_deposit(pocket_slot: int) -> void:
	var res := session.commit_op("player", "home_deposit", func() -> Dictionary:
		return home.deposit_from_pocket(pocket_slot, pockets, db)
	)
	if bool(res.get("ok", false)):
		play_actor_interaction(player_actor, "place_item")
		ValleyPocketUiTheme.play_sfx("confirm", self)
		ui_root.refresh_all_views()
	else:
		var dr := String(res.get("reason", ""))
		if dr == "storage_full": ui_root.show_toast("储物空间已满")
		elif dr == "cannot_store_key_item": ui_root.show_toast("该物品无法存入储物")
		elif dr == "need_house_for_storage": ui_root.show_toast("暂无可用储物空间")


func _on_home_withdraw(storage_idx: int) -> void:
	var res := session.commit_op("player", "home_withdraw", func() -> Dictionary:
		return home.withdraw_to_pocket(storage_idx, 1, pockets, db)
	)
	if bool(res.get("ok", false)):
		play_actor_interaction(player_actor, "pickup_surface", Vector3.ZERO, String(res.get("item_id", "")), "", "pickup")
		ValleyPocketUiTheme.play_sfx("confirm", self)
		ui_root.refresh_all_views()
	elif String(res.get("reason", "")) == "pocket_full":
		ui_root.show_toast("口袋已满")


func _on_home_fridge_deposit(pocket_slot: int) -> void:
	var res := session.commit_op("player", "home_fridge_deposit", func() -> Dictionary:
		return home.deposit_to_fridge(pocket_slot, pockets, db)
	)
	if bool(res.get("ok", false)):
		play_actor_interaction(player_actor, "place_item")
		ValleyPocketUiTheme.play_sfx("confirm", self)
		ui_root.refresh_all_views()
	else:
		var rr := String(res.get("reason", ""))
		if rr == "fridge_full": ui_root.show_toast("冰箱已满（最多 40 格）")
		elif rr == "not_food_for_fridge": ui_root.show_toast("冰箱只能存放食材与料理")


func _on_home_fridge_withdraw(fridge_idx: int) -> void:
	var res := session.commit_op("player", "home_fridge_withdraw", func() -> Dictionary:
		return home.withdraw_from_fridge(fridge_idx, 1, pockets, db)
	)
	if bool(res.get("ok", false)):
		play_actor_interaction(player_actor, "pickup_surface", Vector3.ZERO, String(res.get("item_id", "")), "", "pickup")
		ValleyPocketUiTheme.play_sfx("confirm", self)
		ui_root.refresh_all_views()
	elif String(res.get("reason", "")) == "pocket_full":
		ui_root.show_toast("口袋已满")


func _has_any_perishable_food() -> bool:
	if db == null:
		return false
	return IsleFoodEcologyScript.has_any_perishable_world(pockets, home, db, tile_map)


func _tick_running_food_freshness(delta: float) -> void:
	if food_ecology == null or db == null or onboarding == null:
		return
	food_ecology.tick_buff(delta)
	if fishing != null:
		var bonus_s := food_ecology.get_fishing_bite_bonus_sec()
		fishing.set_breezy_pace(food_ecology.get_buff_resonance() == "breezy_pace")
		if bonus_s > 0.0:
			fishing.set_bite_bonus_sec(bonus_s)
	if _startup_select_mode or onboarding.phase == IsleOnboardingScript.PHASE_CHECKIN:
		return
	if session == null or session.read_only or session.commit_unknown_locked or session.is_ephemeral_scene:
		return
	_freshness_tick_acc += delta
	if _freshness_tick_acc < 15.0:
		return
	var step_s := _freshness_tick_acc
	_freshness_tick_acc = 0.0
	if not _has_any_perishable_food():
		return
	var chilled := home != null and home.has_placed_fridge(db, tile_map)
	var max_slots: int = home.get_storage_capacity() if home != null else IsleHomeScript.TENT_CHEST_STORAGE_CAPACITY
	var fr_box := {"spoiled_count": 0, "state_changed": false}
	var tx := session.commit_op("system", "tick_food_freshness", func() -> Dictionary:
		var fr := food_ecology.advance_running_freshness(step_s, pockets, home, db, chilled, max_slots, tile_map)
		if not bool(fr.get("changed", false)):
			return {"ok": false, "reason": "no_freshness_change"}
		fr_box["spoiled_count"] = int(fr.get("spoiled_count", 0))
		fr_box["state_changed"] = bool(fr.get("state_changed", false))
		return {"ok": true, "spoiled_count": fr_box["spoiled_count"], "state_changed": fr_box["state_changed"]}
	, "", {}, true)
	if not bool(tx.get("ok", false)):
		return
	if int(fr_box["spoiled_count"]) > 0:
		if ui_root != null:
			ui_root.show_toast("有 %d 份食材变质了，可制成堆肥或鱼饵" % int(fr_box["spoiled_count"]))
			CabinUi.refresh(self)
			ui_root.refresh_all_views()
	elif bool(fr_box["state_changed"]) and ui_root != null:
		CabinUi.refresh(self)
		ui_root.refresh_all_views()


func _stage_habitat_tick(item: Dictionary, room: String, seconds: int, changes: Array[Dictionary]) -> bool:
	var id := String(item.get("item_id" if room.is_empty() else "id", ""))
	var meta: Dictionary = item.get("meta", {})
	if not IsleHabitatsScript.is_habitat(id, meta, db):
		return true
	# Only the top-level meters and timers change. Stage them before opening a transaction.
	var next := meta.duplicate() if meta.has("habitat_kind") else IsleHabitatsScript.init_habitat_meta(id, meta, db)
	var tick := IsleHabitatsScript.tick_active_runtime(next, seconds)
	if not tick.ok:
		push_error("tick_habitats slot=%s item=%s reason=%s" % [session.slot_name, id, tick.reason])
		return false
	if tick.changed:
		changes.append({"item": item, "room": room, "meta": next, "visible": tick.visible_changed})
	return true


func _tick_active_habitats(delta: float) -> void:
	if db == null or onboarding == null or _startup_select_mode or onboarding.phase == IsleOnboardingScript.PHASE_CHECKIN:
		return
	if session == null or session.read_only or session.commit_unknown_locked or session.is_ephemeral_scene:
		return
	if get_tree().paused or delta <= 0.0:
		return
	_habitat_tick_acc += delta
	if _habitat_tick_acc < 30.0:
		return
	var seconds := int(_habitat_tick_acc)
	_habitat_tick_acc -= seconds
	var changes: Array[Dictionary] = []
	var touched := PackedStringArray()
	if home != null:
		for rid in home.get_unlocked_rooms():
			for item in home.rooms.get(rid, {}).get("items", []):
				if not _stage_habitat_tick(item, rid, seconds, changes):
					return
		if not changes.is_empty():
			touched.append("home")
	if tile_map != null and not tile_map.write_fence:
		var indoor_count := changes.size()
		for item in tile_map.placements.values():
			if not _stage_habitat_tick(item, "", seconds, changes):
				return
		if changes.size() > indoor_count:
			touched.append("tile_map")
	if changes.is_empty():
		return
	var tx := session.commit_op("system", "tick_habitats", func() -> Dictionary:
		for change in changes:
			var item: Dictionary = change.item
			if change.room.is_empty():
				var updated := item.duplicate()
				updated.meta = change.meta
				if not tile_map.update_placement(item.id, updated):
					return {"ok": false, "reason": "habitat_placement_update_failed", "id": item.id}
			elif not home.update_room_item_meta(change.room, item.uid, change.meta):
				return {"ok": false, "reason": "habitat_room_update_failed", "id": item.uid}
		return {"ok": true}
	, "", {}, true, touched)
	if not tx.ok:
		push_error("tick_habitats slot=%s result=%s" % [session.slot_name, tx])
		return
	for change in changes:
		if not change.visible:
			continue
		if is_interior_active():
			if interior_stage.site_id == "home:player" and interior_stage.room_id == change.room and not interior_stage.decor_mode:
				interior_stage.reconcile(false)
				break
		elif change.room.is_empty() and world_props != null and player_actor != null:
			var pc := get_player_cell()
			world_props.sync_active_props(IsleTileMapScript.cell_to_acre(pc.x, pc.y), 1, true)
			break


func _tick_lake_creels(delta: float, on_tour_live: bool) -> void:
	## G7 Active-runtime 20-minute (1200s) settlement ticker for placed `furn_lake_creel` traps.
	if on_tour_live or tile_map == null or tile_map.write_fence or db == null or clock == null:
		return
	if _startup_select_mode or session == null or session.read_only or session.commit_unknown_locked or session.is_ephemeral_scene:
		return
	if get_tree().paused or delta <= 0.0:
		return
	_creel_tick_acc += delta
	if _creel_tick_acc < 15.0:
		return
	var step_s := _creel_tick_acc
	_creel_tick_acc = 0.0
	var armed := IsleFishingScript.count_placed_creels(tile_map, true)
	if armed == 0:
		return
	var dt_c := clock.get_datetime()
	var w_c := get_live_weather_sample()
	var res_box := {"newly_ready": []}
	var tx := session.commit_op("system", "tick_lake_creels", func() -> Dictionary:
		var tr := IsleFishingScript.tick_lake_creels(
			step_s,
			tile_map,
			db,
			session.world_seed,
			clock.get_current_day_key(),
			clock.hemisphere,
			int(dt_c.get("month", 6)),
			int(dt_c.get("hour", 10)),
			bool(w_c.get("is_raining_liquid", false)),
			w_c
		)
		var upd := int(tr.get("updated", 0))
		res_box["newly_ready"] = tr.get("newly_ready", [])
		if upd != armed:
			return {"ok": false, "reason": "creel_update_failed", "expected": armed, "updated": upd}
		return {"ok": true, "updated": upd, "newly_ready": res_box["newly_ready"]}
	, "", {}, true, PackedStringArray(["tile_map"]))
	if not tx.ok:
		push_error("tick_lake_creels slot=%s result=%s" % [session.slot_name, tx])
		return
	if not (res_box["newly_ready"] as Array).is_empty():
		if world_props != null and player_actor != null:
			var pc_cr := get_player_cell()
			world_props.sync_active_props(IsleTileMapScript.cell_to_acre(pc_cr.x, pc_cr.y), 1, true)
		if ui_root != null:
			ui_root.show_toast("岸边的鱼笼有动静啦，快去收起渔获吧")


func _apply_bug_pollination_cells(poll_cells: Array, on_tour_live: bool) -> void:
	## G9 Connects IsleBugs butterfly/bee perch_flower events -> IsleFlowerGenetics.mark_pollinated_at inside deferred commit_op.
	if on_tour_live or flora_genetics == null or tile_map == null or tile_map.write_fence:
		return
	if session == null or session.read_only or session.commit_unknown_locked or session.is_ephemeral_scene:
		return
	var pending: Array[Vector2i] = []
	for cv in poll_cells:
		if not (cv is Vector2i):
			continue
		var c := cv as Vector2i
		if not tile_map.in_bounds(c.x, c.y):
			continue
		var gp := tile_map.get_ground_placement_at(c.x, c.y)
		if gp.is_empty() or String(gp.get("kind", "")) != "flower":
			continue
		var gmd: Dictionary = gp.get("meta", {}) as Dictionary if (gp.get("meta") is Dictionary) else {}
		if bool(gmd.get("pollinated_today", false)):
			continue
		if not pending.has(c):
			pending.append(c)
	if pending.is_empty():
		return
	session.commit_op("system", "pollinate_flower", func() -> Dictionary:
		var marked_n := 0
		for pc_f in pending:
			var pr := flora_genetics.mark_pollinated_at(pc_f, tile_map, false)
			if bool(pr.get("ok", false)) and not bool(pr.get("already_pollinated", false)):
				marked_n += 1
		if marked_n <= 0:
			return {"ok": false, "reason": "no_flower_pollinated"}
		if nook_miles != null:
			nook_miles.record_stat("pollinated_flowers", marked_n)
		return {"ok": true, "pollinated_count": marked_n}
	, "", {}, true)


func _build_duo_env_ctx() -> Dictionary:
	var w := get_live_weather_sample()
	var hr := int(clock.get_datetime().get("hour", 12)) if clock != null else 12
	var is_met: bool = int(w.get("meteor", 0)) > 0 and (hr >= 19 or hr < 5) and not bool(w.get("is_raining_liquid", false))
	return {
		"hour": hr,
		"is_raining_liquid": bool(w.get("is_raining_liquid", false)),
		"is_snowing": bool(w.get("is_snowing", false)),
		"is_meteor_night": is_met,
	}


func _sync_room_draft_preview_to_stage() -> void:
	if not is_interior_active():
		_last_previewed_room_draft_id = ""
		return
	var previewing := false
	var draft_d: Dictionary = {}
	if ui_root != null and ui_root.is_modal_open("decor_ui") and ui_root.decor_ui != null:
		var dui: Variant = ui_root.decor_ui
		if dui.has_method("is_previewing_room_draft") and bool(dui.call("is_previewing_room_draft")):
			previewing = true
			if dui.has_method("get_previewed_room_draft"):
				draft_d = dui.call("get_previewed_room_draft") as Dictionary
	var did := String(draft_d.get("id", "")) if previewing else ""
	if did == _last_previewed_room_draft_id:
		return
	_last_previewed_room_draft_id = did
	if previewing and not draft_d.is_empty():
		if interior_stage.has_method("set_room_draft_preview"):
			interior_stage.call("set_room_draft_preview", draft_d)
	else:
		if interior_stage.has_method("clear_room_draft_preview"):
			interior_stage.call("clear_room_draft_preview")


func _find_first_pocket_slot_of(item_id: String) -> int:
	if pockets == null or item_id.is_empty():
		return -1
	for i in range(pockets.capacity):
		var sd := pockets.get_slot(i)
		if not sd.is_empty() and String(sd.get("id", "")) == item_id:
			return i
	return -1


func _tick_outdoor_gyroid_jam(delta: float, on_tour_live: bool) -> void:
	## G3 10m outdoor gyroid jam sync around camp_radio / furn_record_player / lit furn_campfire!
	if on_tour_live or gyroids == null or db == null or tile_map == null or player_actor == null:
		return
	var step_dur := 60.0 / 96.0 * 0.5
	_outdoor_jam_acc += delta
	if _outdoor_jam_acc < step_dur:
		return
	_outdoor_jam_acc -= step_dur
	var cur_step := _outdoor_jam_step
	_outdoor_jam_step += 1
	var jam_sources := gyroids.get_outdoor_jam_sources(tile_map, _outdoor_light_off_pids, _outdoor_inactive_music_pids)
	if jam_sources.is_empty():
		return
	var listener_p := camera_rig.locked_target_pos if camera_rig != null else player_actor.current_anchor_pos
	var seen_pids: Dictionary = {}
	var jam_items: Array[Dictionary] = []
	for sv in jam_sources:
		var sp: Vector3 = sv.get("world_pos", Vector3.INF) as Vector3
		if not sp.is_finite():
			continue
		if Vector2(sp.x - listener_p.x, sp.z - listener_p.z).length() > 16.0:
			continue
		var near_g := gyroids.get_nearby_jam_gyroids(tile_map, sp, 10.0, false)
		for gv in near_g:
			var gpid := String(gv.get("uid", ""))
			if gpid.is_empty() or seen_pids.has(gpid):
				continue
			seen_pids[gpid] = true
			jam_items.append(gv)
	if jam_items.is_empty():
		return
	var ctx: Node = game if (game != null and game.is_inside_tree()) else self
	var root_hz := 261.63
	if _indoor_jukebox_midi != null and is_instance_valid(_indoor_jukebox_midi) and _indoor_jukebox_midi.has_method("get_current_root_hz"):
		var hz_v := float(_indoor_jukebox_midi.call("get_current_root_hz"))
		if is_finite(hz_v) and hz_v > 20.0:
			root_hz = hz_v
	var trig := gyroids.evaluate_music_step(cur_step, {"root_hz": root_hz}, jam_items, db, ctx)
	if world_props != null:
		for tv in trig:
			var tpid := String(tv.get("uid", ""))
			if world_props._prop_nodes.has(tpid):
				IsleWorldPropsScript.pulse_gyroid_node(world_props._prop_nodes[tpid] as Node3D, cur_step)


func _tick_raindrop_chime_echo(delta: float, is_indoor: bool) -> void:
	## G3 Gentle raindrop chime echo (-14 dB focused window only) during liquid rain!
	if not is_currently_raining_liquid() or player_actor == null:
		_raindrop_chime_acc = 0.0
		return
	if is_indoor:
		if interior_stage == null or not interior_stage.has_open_window():
			return
	_raindrop_chime_acc += delta
	if _raindrop_chime_acc < 3.4:
		return
	_raindrop_chime_acc = 0.0
	var root_hz := 261.63
	if _indoor_jukebox_midi != null and is_instance_valid(_indoor_jukebox_midi) and _indoor_jukebox_midi.is_playing:
		root_hz = _indoor_jukebox_midi.get_current_root_hz()
	var intervals := [0, 2, 4, 7, 9, 12]
	var semi := int(intervals[_raindrop_chime_idx % intervals.size()])
	_raindrop_chime_idx += 1
	var freq_hz := ValleyToyboxSfxScript.compute_pentatonic_hz(root_hz, semi)
	var ctx: Node = game if (game != null and game.is_inside_tree()) else self
	ValleyToyboxSfxScript.play_raindrop_chime_echo(freq_hz, ctx, player_actor.current_anchor_pos)


func _apply_compost_from_pocket_tx(slot_idx: int, pc: Vector2i, fdir: Vector2i) -> Dictionary:
	var sd := pockets.get_slot(slot_idx)
	if sd.is_empty() or String(sd.get("id", "")) != "compost_mulch":
		return {"ok": false, "reason": "not_compost"}
	var amap := _active_outdoor_map()
	if amap == null or amap.write_fence or amap.is_harbor_bay() or is_on_harbor():
		return {"ok": false, "reason": "harbor_protected"}
	var center := pc + fdir
	var boosted := 0
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var tx := center.x + dx
			var tz := center.y + dz
			if not amap.in_bounds(tx, tz):
				continue
			var gp := amap.get_ground_placement_at(tx, tz)
			if gp.is_empty():
				continue
			var gk := String(gp.get("kind", ""))
			if gk != "flower" and gk != "crop":
				continue
			var pid := String(gp.get("id", ""))
			var upd := gp.duplicate(true)
			var md: Dictionary = (upd.get("meta", {}) as Dictionary).duplicate(true) if (upd.get("meta") is Dictionary) else {}
			md["watered_today"] = true
			md["dry_days"] = 0
			md["wilted"] = false
			md["mulched"] = true
			upd["meta"] = md
			if amap.update_placement(pid, upd):
				boosted += 1
	if boosted <= 0:
		return {"ok": false, "reason": "no_plant_target"}
	pockets.remove_slot(slot_idx, 1)
	return {"ok": true, "boosted_count": boosted}


func _find_first_planter_flower_slot() -> int:
	if pockets == null or db == null:
		return -1
	for i in range(pockets.slots.size()):
		var sd := pockets.get_slot(i)
		if sd.is_empty():
			continue
		var iid := String(sd.get("id", ""))
		var cat := db.get_item_category(iid)
		if cat == "flower" or (cat == "seed" and iid.begins_with("seed_")):
			return i
	return -1


func toggle_plant_ornamental_op(_cell: Vector2i) -> Dictionary:
	return {"ok": false, "reason": "ornamental_retired"}


func _get_active_ambient_flora_cleared() -> Dictionary:
	if is_on_harbor():
		return {}
	if mystery_tour != null and mystery_tour.is_active:
		return mystery_tour.tour_cleared_ambient_flora
	return rocks_dig.cleared_ambient_flora if rocks_dig != null else {}


func _get_active_ambient_flora_revision() -> int:
	if is_on_harbor():
		return 0
	if mystery_tour != null and mystery_tour.is_active:
		return mystery_tour.tour_ambient_flora_revision
	return rocks_dig.ambient_flora_revision if rocks_dig != null else 0


func _sync_world_props_ambient_flora_state() -> void:
	if world_props != null:
		world_props.set_cleared_ambient_flora(_get_active_ambient_flora_cleared(), _get_active_ambient_flora_revision())


func _sync_rain_crop_watering_if_raining() -> void:
	if farming == null or tile_map == null or tile_map.write_fence or is_away_from_main_island():
		return
	if session != null and (session.read_only or session.commit_unknown_locked):
		return
	if not is_currently_raining():
		return
	if not IsleFarmingScript.has_unwatered_or_wilted_crop(tile_map):
		return
	var touched: Array[Vector2i] = []
	if session != null and not _in_clock_guard:
		var r_w := session.commit_op("system", "rain_water_crops", func() -> Dictionary:
			touched = farming.sync_rain_watering(tile_map)
			return {"ok": not touched.is_empty(), "touched_count": touched.size()}
		, "", {}, true)
		if not bool(r_w.get("ok", false)):
			return
	else:
		touched = farming.sync_rain_watering(tile_map)
	if not touched.is_empty() and world_props != null and (not is_interior_active()):
		var pc_rw := get_player_cell()
		world_props.sync_active_props(IsleTileMapScript.cell_to_acre(pc_rw.x, pc_rw.y), 1, true)


func _is_planter_placement(p: Dictionary) -> bool:
	if p.is_empty() or db == null:
		return false
	if String(p.get("kind", "")) != "furniture":
		return false
	var biid := String(p.get("item_id", ""))
	return not biid.is_empty() and db.item_has_tag(biid, "planter")


func planter_plant_op(pid: String, pocket_slot: int = -1) -> Dictionary:
	var amap := _active_outdoor_map()
	if amap == null or pid.is_empty():
		return {"ok": false, "reason": "invalid_target"}
	var use_slot := pocket_slot if pocket_slot >= 0 else _find_first_planter_flower_slot()
	if use_slot < 0:
		return {"ok": false, "reason": "no_flower_in_pocket"}
	var res := session.commit_op("player", "planter_plant", func() -> Dictionary:
		if not amap.placements.has(pid):
			return {"ok": false, "reason": "planter_missing"}
		var p: Dictionary = (amap.placements[pid] as Dictionary).duplicate(true)
		if not _is_planter_placement(p):
			return {"ok": false, "reason": "not_planter"}
		var md: Dictionary = (p.get("meta", {}) as Dictionary).duplicate(true) if (p.get("meta") is Dictionary) else {}
		if md.get("planted") is Dictionary and not (md["planted"] as Dictionary).is_empty():
			return {"ok": false, "reason": "planter_occupied"}
		var sd := pockets.get_slot(use_slot)
		if sd.is_empty():
			return {"ok": false, "reason": "empty_slot"}
		var src_id := String(sd.get("id", ""))
		var src_cat := db.get_item_category(src_id)
		if src_cat != "flower" and not (src_cat == "seed" and src_id.begins_with("seed_")):
			return {"ok": false, "reason": "not_flower_or_seed"}
		var fl_id := src_id.replace("seed_", "flower_") if src_cat == "seed" else src_id
		var fl_meta: Dictionary = (sd.get("meta", {}) as Dictionary).duplicate(true) if (sd.get("meta") is Dictionary) else {}
		fl_meta["contained"] = true
		fl_meta["stage"] = 3
		fl_meta["watered_today"] = true
		fl_meta["dry_days"] = 0
		fl_meta["wilted"] = false
		fl_meta["lush"] = true
		pockets.remove_slot(use_slot, 1)
		md["planted"] = {"item_id": fl_id, "meta": fl_meta}
		p["meta"] = md
		if not amap.update_placement(pid, p):
			return {"ok": false, "reason": "update_failed"}
		return {"ok": true, "item_id": fl_id, "cell": Vector2i(int(p.get("cx", 0)), int(p.get("cz", 0)))}
	)
	if bool(res.get("ok", false)):
		ValleyPocketUiTheme.play_sfx("success", self)
		var c_p: Vector2i = res.get("cell", get_player_cell()) as Vector2i
		play_actor_interaction(player_actor, "place_item", amap.cell_center_world(c_p.x, c_p.y) + Vector3(0.0, 0.55, 0.0), String(res.get("item_id", "")), "", "place")
		if world_props != null:
			world_props.sync_active_props(IsleTileMapScript.cell_to_acre(c_p.x, c_p.y), 1, true)
		if ui_root != null:
			ui_root.refresh_all_views()
	return res


func planter_water_op(pid: String) -> Dictionary:
	var amap := _active_outdoor_map()
	if amap == null or pid.is_empty():
		return {"ok": false, "reason": "invalid_target"}
	if not _is_tool_equipped("watering_can"):
		if ui_root != null:
			ui_root.show_toast("请先手持浇水壶")
		return {"ok": false, "reason": "need_watering_can"}
	if _temporary_tool_visible:
		_sync_player_handheld_prop()
	var res := session.commit_op("player", "planter_water", func() -> Dictionary:
		if not amap.placements.has(pid):
			return {"ok": false, "reason": "planter_missing"}
		var p: Dictionary = (amap.placements[pid] as Dictionary).duplicate(true)
		if not _is_planter_placement(p):
			return {"ok": false, "reason": "not_planter"}
		var md: Dictionary = (p.get("meta", {}) as Dictionary).duplicate(true) if (p.get("meta") is Dictionary) else {}
		if not (md.get("planted") is Dictionary) or (md["planted"] as Dictionary).is_empty():
			return {"ok": false, "reason": "planter_empty"}
		var pl: Dictionary = (md["planted"] as Dictionary).duplicate(true)
		var p_meta: Dictionary = (pl.get("meta", {}) as Dictionary).duplicate(true) if (pl.get("meta") is Dictionary) else {}
		p_meta["watered_today"] = true
		p_meta["dry_days"] = 0
		p_meta["wilted"] = false
		p_meta["lush"] = true
		pl["meta"] = p_meta
		md["planted"] = pl
		p["meta"] = md
		if not amap.update_placement(pid, p):
			return {"ok": false, "reason": "update_failed"}
		return {"ok": true, "cell": Vector2i(int(p.get("cx", 0)), int(p.get("cz", 0)))}
	)
	if bool(res.get("ok", false)):
		_play_world_foley("water_pour")
		var c_p: Vector2i = res.get("cell", get_player_cell()) as Vector2i
		if player_actor != null:
			if not player_actor.equipped_prop_id.begins_with("watering_can"):
				_sync_player_handheld_prop()
			if player_actor.equipped_prop_id.begins_with("watering_can"):
				player_actor.play_tool_action("water_can", amap.cell_center_world(c_p.x, c_p.y))
		if world_props != null:
			world_props.sync_active_props(IsleTileMapScript.cell_to_acre(c_p.x, c_p.y), 1, true)
	return res


func planter_retrieve_op(pid: String) -> Dictionary:
	var amap := _active_outdoor_map()
	if amap == null or pid.is_empty():
		return {"ok": false, "reason": "invalid_target"}
	var res := session.commit_op("player", "planter_retrieve", func() -> Dictionary:
		if not amap.placements.has(pid):
			return {"ok": false, "reason": "planter_missing"}
		var p: Dictionary = (amap.placements[pid] as Dictionary).duplicate(true)
		if not _is_planter_placement(p):
			return {"ok": false, "reason": "not_planter"}
		var md: Dictionary = (p.get("meta", {}) as Dictionary).duplicate(true) if (p.get("meta") is Dictionary) else {}
		if not (md.get("planted") is Dictionary) or (md["planted"] as Dictionary).is_empty():
			return {"ok": false, "reason": "planter_empty"}
		var pl: Dictionary = md["planted"] as Dictionary
		var fl_id := String(pl.get("item_id", ""))
		var fl_meta: Dictionary = (pl.get("meta", {}) as Dictionary).duplicate(true) if (pl.get("meta") is Dictionary) else {}
		fl_meta.erase("contained")
		if not pockets.can_add(fl_id, 1, "", fl_meta):
			return {"ok": false, "reason": "pocket_full"}
		pockets.add_item(fl_id, 1, -1, "", fl_meta)
		md.erase("planted")
		p["meta"] = md
		if not amap.update_placement(pid, p):
			return {"ok": false, "reason": "update_failed"}
		return {"ok": true, "item_id": fl_id, "cell": Vector2i(int(p.get("cx", 0)), int(p.get("cz", 0)))}
	)
	if bool(res.get("ok", false)):
		ValleyPocketUiTheme.play_sfx("confirm", self)
		var c_p: Vector2i = res.get("cell", get_player_cell()) as Vector2i
		play_actor_interaction(player_actor, "pickup_surface", amap.cell_center_world(c_p.x, c_p.y) + Vector3(0.0, 0.55, 0.0), String(res.get("item_id", "")), "", "pickup")
		if world_props != null:
			world_props.sync_active_props(IsleTileMapScript.cell_to_acre(c_p.x, c_p.y), 1, true)
		if ui_root != null:
			ui_root.refresh_all_views()
	return res


func _on_mailbox_mark_read(mail_id: String) -> void:
	session.commit_op("player", "mark_mail_read", func() -> Dictionary:
		return {"ok": mailbox.mark_read(mail_id)}
	)
	_sync_world_visual_hooks()
	ui_root.refresh_all_views()


func _on_mailbox_claim(mail_id: String) -> void:
	_guard_clock_before_economic_op()
	var res := session.commit_op("player", "claim_mail", func() -> Dictionary:
		return mailbox.claim_attachment(mail_id, pockets, wallet)
	)
	if bool(res.get("ok", false)):
		play_actor_interaction(player_actor, "pickup_surface", Vector3.ZERO, String(res.get("item_id", "")), "", "pickup")
		ValleyPocketUiTheme.play_sfx("success", self)
		if world_props != null:
			world_props.wobble_mailbox()
		_sync_world_visual_hooks()
		ui_root.refresh_all_views()
	elif String(res.get("reason", "")) == "pocket_full":
		ui_root.show_toast("口袋已满")
	elif String(res.get("reason", "")) == "wallet_and_abd_full":
		ui_root.show_toast("钱包与存款已满")


func _on_mailbox_claim_all() -> void:
	_guard_clock_before_economic_op()
	if mailbox == null:
		return
	var res := session.commit_op("player", "claim_all_mail", func() -> Dictionary:
		if mailbox.has_method("claim_all_attachments"):
			return mailbox.call("claim_all_attachments", pockets, wallet, home) as Dictionary
		# Pre-merge single-transaction batch fallback (continues past pocket-full items to claim Bells/stackables)
		var claimed_cnt := 0
		var skipped_cnt := 0
		var last_skip_reason := ""
		var pending_ids: Array[String] = []
		for lv in mailbox.letters:
			var ld := lv as Dictionary
			var att_v: Variant = ld.get("attachment", ld.get("attachments", {}))
			var has_att := (att_v is Dictionary and not (att_v as Dictionary).is_empty()) or (att_v is Array and not (att_v as Array).is_empty())
			if has_att and not bool(ld.get("claimed", false)):
				pending_ids.append(String(ld.get("id", "")))
		if pending_ids.is_empty():
			return {"ok": false, "reason": "nothing_to_claim", "claimed_count": 0, "skipped_count": 0}
		for mid in pending_ids:
			var r := mailbox.claim_attachment(mid, pockets, wallet)
			if bool(r.get("ok", false)):
				claimed_cnt += 1
			else:
				skipped_cnt += 1
				if last_skip_reason.is_empty():
					last_skip_reason = String(r.get("reason", ""))
		if claimed_cnt <= 0:
			return {"ok": false, "reason": last_skip_reason if not last_skip_reason.is_empty() else "nothing_to_claim", "claimed_count": 0, "skipped_count": skipped_cnt, "skip_reason": last_skip_reason}
		return {"ok": true, "claimed_count": claimed_cnt, "skipped_count": skipped_cnt, "skip_reason": last_skip_reason}
	)
	var claimed_n := int(res.get("claimed_count", int(res.get("claimed", 0))))
	var skipped_n := int(res.get("skipped_count", int(res.get("skipped", 0))))
	var fail_r := String(res.get("skip_reason", res.get("reason", "")))
	if bool(res.get("ok", false)) and claimed_n > 0:
		play_actor_interaction(player_actor, "pickup_surface")
		ValleyPocketUiTheme.play_sfx("success", self)
		if world_props != null:
			world_props.wobble_mailbox()
		_sync_world_visual_hooks()
		if ui_root != null:
			if skipped_n > 0:
				ui_root.show_toast("已领取 %d 封附件，%d 封因口袋或钱包已满暂留邮箱" % [claimed_n, skipped_n])
			ui_root.refresh_all_views()
	elif ui_root != null:
		if fail_r == "pocket_full":
			ui_root.show_toast("口袋已满")
		elif fail_r == "wallet_and_abd_full":
			ui_root.show_toast("钱包与存款已满")


func _get_facing_cell_dir() -> Vector2i:
	if player_controller == null:
		return Vector2i(0, 1)
	var f: Vector2 = player_controller.motor.facing_xz
	if f.length_squared() < 0.01:
		return Vector2i(0, 1)
	if absf(f.x) > absf(f.y):
		return Vector2i(1 if f.x > 0.0 else -1, 0)
	return Vector2i(0, 1 if f.y > 0.0 else -1)


func get_player_cell() -> Vector2i:
	if player_actor == null:
		return Vector2i(56, 63)
	return IsleTileMapScript.world_to_cell(player_actor.current_anchor_pos.x, player_actor.current_anchor_pos.z)


func teleport_player_to_cell(cell: Vector2i) -> void:
	var amap := _active_outdoor_map()
	if player_actor == null or amap == null:
		return
	_cancel_fell_tree_sequence()
	_stand_up_if_seated()
	var safe_cell := _find_nearest_walkable_dry_cell(amap, cell)
	var wp := amap.cell_center_world(safe_cell.x, safe_cell.y)
	player_actor.current_anchor_pos = wp
	player_actor.position = wp
	var acre := IsleTileMapScript.cell_to_acre(safe_cell.x, safe_cell.y)
	var rad_t := _get_stream_radius()
	if terrain_chunks != null:
		terrain_chunks.reset_predictive_pregen()
		terrain_chunks.set_active_window(acre, rad_t)
	if world_props != null:
		world_props.reset_predictive_tree_prewarm()
		world_props.set_camera_view_acre(acre, rad_t, true)
	if camera_rig != null:
		camera_rig.snap_immediate(wp)
	if player_controller != null:
		player_controller.abort_cliff_hop()
		player_controller.cancel_click_walk()


func is_currently_raining() -> bool:
	if clock != null and session != null:
		var sample := get_live_weather_sample()
		if bool(sample.get("is_raining_liquid", false)):
			return true
		if bool(sample.get("is_snowing", false)):
			return false
	if game == null:
		return false
	var loader: ValleySceneLoader = game.get("scene_loader") as ValleySceneLoader
	if loader != null:
		var sw := String(loader.scene_weather).to_lower()
		if "snow" in sw or "blizzard" in sw:
			return false
		if "rain" in sw or "storm" in sw or "drizzle" in sw:
			return true
	var ws: Variant = game.get("weather_system")
	if ws != null:
		var raw_wid: Variant = ws.get("current_weather_id") if ws.get("current_weather_id") != null else ws.get("current_weather")
		var cur_w := String(raw_wid if raw_wid != null else "").to_lower()
		if "snow" in cur_w or "blizzard" in cur_w:
			return false
		if "rain" in cur_w or "storm" in cur_w:
			return true
	return false


var _harvest_combo_count: int = 0
var _harvest_combo_last_ms: int = -99999


func play_actor_interaction(
	actor: ValleyResidentActor,
	action_kind: String,
	target_pos: Vector3 = Vector3.ZERO,
	item_id: String = "",
	variant: String = "",
	arc_mode: String = ""
) -> void:
	if actor == null or not is_instance_valid(actor):
		return
	var cat_ref: ValleyCatalog = game.get("catalog") as ValleyCatalog if game != null else (world_props.catalog if world_props != null else null)
	var extra := {"db": db, "catalog": cat_ref}
	if not item_id.is_empty():
		extra["item_id"] = item_id
	if not variant.is_empty():
		extra["variant"] = variant
	if not arc_mode.is_empty():
		extra["arc_mode"] = arc_mode
	actor.play_tool_action(action_kind, target_pos, extra)


func _play_world_foley(
	sfx_name: String,
	pitch_scale_override: float = -1.0,
	world_pos: Vector3 = Vector3.INF,
	vol_offset_db: float = 0.0
) -> void:
	if game != null and game.is_inside_tree():
		ValleyToyboxSfxScript.play(sfx_name, game, 0.03, vol_offset_db, pitch_scale_override, world_pos)
	elif is_inside_tree():
		ValleyToyboxSfxScript.play(sfx_name, self, 0.03, vol_offset_db, pitch_scale_override, world_pos)


func _play_harvest_pluck_combo() -> void:
	## Ascending semitone harvest combo (up to +7 semitones within 1.85s chain) for crisp tactile foraging & crop picking!
	var now_ms := Time.get_ticks_msec()
	if now_ms - _harvest_combo_last_ms <= 1850:
		_harvest_combo_count = mini(_harvest_combo_count + 1, 7)
	else:
		_harvest_combo_count = 0
	_harvest_combo_last_ms = now_ms
	_play_world_foley("crop_pluck", pow(2.0, float(_harvest_combo_count) / 12.0))


static func _is_jukebox_item(item_id: String) -> bool:
	var low := item_id.strip_edges().to_lower()
	return ("record" in low) or ("stereo" in low) or ("jukebox" in low) or ("radio" in low) or ("gramophone" in low) or ("music_box" in low)


func _find_first_bells_bag_slot() -> int:
	if pockets == null:
		return -1
	for i in range(pockets.slots.size()):
		var sd := pockets.slots[i] as Dictionary
		if String(sd.get("id", "")).begins_with("bells_bag_"):
			return i
	return -1


func pc_b_fallback() -> Vector2i:
	return get_player_cell()


func _cancel_fell_tree_sequence() -> void:
	_fell_seq_active = false
	_fell_seq_pid = ""
	_fell_seq_cell = Vector2i(-1, -1)
	_fell_seq_timer = 0.0
	_fell_seq_remaining_chops = 0


func _compute_tree_fall_dir_xz(tree_world: Vector3) -> Vector2:
	if player_actor == null:
		return Vector2(1.0, 0.18).normalized()
	var away := Vector2(tree_world.x - player_actor.current_anchor_pos.x, tree_world.z - player_actor.current_anchor_pos.z)
	if away.length_squared() < 0.01:
		return Vector2(1.0, 0.18).normalized()
	away = away.normalized()
	# Slight sideways bias so the falling trunk reads cleanly in isometric view and never clips into the player
	var side := Vector2(-away.y, away.x) * (0.45 if away.x >= 0.0 else -0.45)
	return (away + side).normalized()


func _spawn_tree_drop_arcs(amap_t: IsleTileMapScript, tree_w: Vector3, wood_list: Array, fruit_list: Array) -> void:
	if world_props == null or amap_t == null:
		return
	for w_v in wood_list:
		if not (w_v is Dictionary):
			continue
		var wd := w_v as Dictionary
		var w_iid := String(wd.get("item_id", ""))
		if w_iid.is_empty():
			continue
		var wc: Vector2i = wd.get("cell", Vector2i(-1, -1)) as Vector2i
		var dst := amap_t.cell_center_world(wc.x, wc.y) + Vector3(0.0, 0.25, 0.0) if wc.x >= 0 else (tree_w + Vector3(0.85, 0.25, 0.55))
		world_props.spawn_drop_arc(tree_w + Vector3(0.0, 1.4, 0.0), dst, w_iid)
	var has_fruit := false
	for f_v in fruit_list:
		if not (f_v is Dictionary):
			continue
		var fd := f_v as Dictionary
		var f_iid := String(fd.get("item_id", ""))
		if f_iid.is_empty():
			continue
		has_fruit = true
		var fc: Vector2i = fd.get("cell", Vector2i(-1, -1)) as Vector2i
		var fdst := amap_t.cell_center_world(fc.x, fc.y) + Vector3(0.0, 0.25, 0.0) if fc.x >= 0 else (tree_w + Vector3(-0.75, 0.25, 0.65))
		world_props.spawn_drop_arc(tree_w + Vector3(0.0, 2.35, 0.0), fdst, f_iid)
	if has_fruit:
		_play_world_foley("apple_drop")


func _start_fell_tree_sequence(tpid: String, cc: Vector2i, amap: IsleTileMapScript) -> void:
	_cancel_fell_tree_sequence()
	if amap == null or not amap.placements.has(tpid):
		return
	if is_on_harbor() or amap.is_harbor_bay() or _is_harbor_builtin_placement(amap.placements.get(tpid, {}) as Dictionary):
		return
	var chops_done := int(rocks_dig.tree_chops_today.get(tpid, 0)) if rocks_dig != null else 0
	var needed := maxi(0, 3 - chops_done)
	var tree: Dictionary = amap.placements[tpid]
	if IsleTreesScript.is_fruit_tree(tree):
		needed += maxi(0, int(tree.get("fruit_count", 0)))
	if needed > 0 and trees.find_free_drop_cells(cc.x, cc.y, needed).size() < needed:
		ui_root.show_toast("树周围没有足够的空地，请先拾取掉落物")
		return
	var total_swings := maxi(1, 3 - chops_done)
	if total_swings <= 1:
		_execute_fell_tree_final_swing(tpid, cc, amap)
		return
	if _execute_fell_tree_mid_swing(tpid, cc, amap):
		_fell_seq_active = true
		_fell_seq_pid = tpid
		_fell_seq_cell = cc
		_fell_seq_remaining_chops = total_swings - 1
		_fell_seq_timer = 0.44


func _execute_fell_tree_mid_swing(tpid: String, cc: Vector2i, amap: IsleTileMapScript) -> bool:
	if amap == null or not amap.placements.has(tpid):
		return false
	if not _is_tool_equipped("axe"):
		return false
	if _temporary_tool_visible:
		_sync_player_handheld_prop()
	var tw_p := amap.cell_center_world(cc.x, cc.y)
	player_actor.play_tool_action("chop_tree", tw_p)
	var ch_res := session.commit_op("player", "chop_tree", func() -> Dictionary:
		return rocks_dig.chop_tree(tpid, amap, pockets, trees, db, nook_miles, session.world_seed, clock.get_current_day_key())
	, "", {}, true)
	if not bool(ch_res.get("ok", false)):
		return false
	_play_world_foley("wood_tap")
	var felled_now := bool(ch_res.get("felled", false))
	if felled_now:
		_play_world_foley("tree_rustle")
		if trees != null:
			trees.tree_shake_counts.erase(tpid)
		if world_props != null:
			world_props.play_tree_fall(tpid, _compute_tree_fall_dir_xz(tw_p))
	elif world_props != null:
		world_props.play_tree_shake(tpid)
	if world_props != null:
		world_props.spawn_action_puff(tw_p + Vector3(0.0, 0.65, 0.0), "wood")
	var w_iid := String(ch_res.get("wood_id", ""))
	var w_list: Array = []
	if not w_iid.is_empty():
		w_list.append({"item_id": w_iid, "cell": ch_res.get("drop_cell", Vector2i(-1, -1))})
	_spawn_tree_drop_arcs(amap, tw_p, w_list, ch_res.get("dropped_fruits", []) as Array)
	_sync_player_handheld_prop()
	if world_props != null:
		world_props.sync_active_props(IsleTileMapScript.cell_to_acre(cc.x, cc.y), 1, true)
	if felled_now:
		_sync_world_visual_hooks()
	ui_root.refresh_all_views()
	return not felled_now


func _execute_fell_tree_final_swing(tpid: String, cc: Vector2i, amap: IsleTileMapScript) -> void:
	if amap == null or not amap.placements.has(tpid):
		return
	if not _is_tool_equipped("axe"):
		return
	if _temporary_tool_visible:
		_sync_player_handheld_prop()
	var tw_f := amap.cell_center_world(cc.x, cc.y)
	player_actor.play_tool_action("fell_tree", tw_f)
	var fl_res := session.commit_op("player", "fell_tree", func() -> Dictionary:
		return rocks_dig.fell_tree(tpid, amap, pockets, trees, db, nook_miles, session.world_seed, clock.get_current_day_key(), true)
	, "", {}, true)
	if bool(fl_res.get("ok", false)):
		_play_world_foley("wood_tap")
		_play_world_foley("tree_rustle")
		if trees != null:
			trees.tree_shake_counts.erase(tpid)
		if world_props != null:
			world_props.play_tree_fall(tpid, _compute_tree_fall_dir_xz(tw_f))
			world_props.spawn_action_puff(tw_f + Vector3(0.0, 0.72, 0.0), "wood")
		_spawn_tree_drop_arcs(amap, tw_f, fl_res.get("dropped_woods", []) as Array, fl_res.get("dropped_fruits", []) as Array)
		_sync_player_handheld_prop()
		if world_props != null:
			world_props.sync_active_props(IsleTileMapScript.cell_to_acre(cc.x, cc.y), 1, true)
		_sync_world_visual_hooks()
		ui_root.refresh_all_views()


func _tick_fell_tree_sequence(delta: float) -> void:
	if not _fell_seq_active:
		return
	var amap := _active_outdoor_map()
	if amap == null or player_actor == null or not amap.placements.has(_fell_seq_pid):
		_cancel_fell_tree_sequence()
		return
	if not _is_tool_equipped("axe") or (player_controller != null and player_controller.is_moving()) or _is_player_resting() or (swim_state != null and swim_state.is_in_water()) or (ui_root != null and ui_root.is_input_blocked()):
		_cancel_fell_tree_sequence()
		return
	if get_player_cell().distance_squared_to(_fell_seq_cell) > 4:
		_cancel_fell_tree_sequence()
		return
	var tp := amap.placements[_fell_seq_pid] as Dictionary
	if not IsleTreesScript.is_tree_kind(String(tp.get("kind", ""))):
		_cancel_fell_tree_sequence()
		return
	_fell_seq_timer -= delta
	if _fell_seq_timer > 0.0:
		return
	var tpid := _fell_seq_pid
	var cc := _fell_seq_cell
	if _fell_seq_remaining_chops > 1:
		_fell_seq_remaining_chops -= 1
		if _execute_fell_tree_mid_swing(tpid, cc, amap):
			_fell_seq_timer = 0.44
		else:
			_cancel_fell_tree_sequence()
	else:
		_cancel_fell_tree_sequence()
		_execute_fell_tree_final_swing(tpid, cc, amap)


func _apply_rock_knockback(rock_cell: Vector2i) -> bool:
	## Authentic ACNH rock recoil: pushes Clover back ~0.52m UNLESS braced by a dug hole, tree, fence, rock or cliff behind!
	var amap_k := _active_outdoor_map()
	if player_actor == null or amap_k == null:
		return false
	var rock_w := amap_k.cell_center_world(rock_cell.x, rock_cell.y)
	var away := Vector2(player_actor.current_anchor_pos.x - rock_w.x, player_actor.current_anchor_pos.z - rock_w.z)
	if away.length_squared() < 0.01:
		away = Vector2(0.0, 1.0)
	else:
		away = away.normalized()
	var back_probe := player_actor.current_anchor_pos + Vector3(away.x * 0.72, 0.0, away.y * 0.72)
	var bc := IsleTileMapScript.world_to_cell(back_probe.x, back_probe.z)
	if not amap_k.in_bounds(bc.x, bc.y) or not amap_k.get_walkable_land(bc.x, bc.y):
		return false # Braced by cliff/water!
	if amap_k.get_height(bc.x, bc.y) != amap_k.get_height(get_player_cell().x, get_player_cell().y):
		return false # Braced by ledge!
	var any_p := amap_k.get_any_placement_at(bc.x, bc.y)
	if not any_p.is_empty():
		var pk := String(any_p.get("kind", ""))
		if bool(any_p.get("blocking", false)) or pk in ["hole", "glow_hole", "fence", "rock", "stump"]:
			return false # Braced by dug hole / fence / tree — classic ACNH 2-hole rock trick works!
	var recoil_pos := player_actor.current_anchor_pos + Vector3(away.x * 0.52, 0.0, away.y * 0.52)
	recoil_pos.y = amap_k.world_surface_y(recoil_pos.x, recoil_pos.z)
	player_actor.current_anchor_pos = recoil_pos
	player_actor.position = recoil_pos
	player_actor.apply_driven_motion(recoil_pos, -away, 0.0, 0.0)
	return true


func _faint_player_home(toast_msg: String) -> void:
	if bugs != null:
		bugs.clear_hostile_pursuits()
	if fishing != null:
		fishing.cancel_cast()
	var dst := Vector2i(56, 68)
	if is_on_harbor() and harbor_excursion.harbor_map != null:
		dst = harbor_excursion.harbor_info.get("spawn_cell", _harbor_gen_script().SPAWN_CELL) as Vector2i
	elif mystery_tour != null and mystery_tour.is_active and mystery_tour.tour_map != null:
		dst = mystery_tour.tour_info.get("spawn_cell", Vector2i(56, 68)) as Vector2i
	else:
		dst = _get_initial_spawn_cell()
		if onboarding != null and onboarding.player_tent_cell.x >= 0:
			var fp_f := _get_player_house_footprint()
			dst = Vector2i(int(fp_f["cx"]) + int(int(fp_f["w"]) / 2), int(fp_f["cz"]) + int(fp_f["h"]))
	teleport_player_to_cell(dst)
	ValleyPocketUiTheme.play_sfx("deny", self)
	if player_actor != null:
		player_actor.show_pixel_bubble("sweat", "", 2.8)
	if ui_root != null and not toast_msg.is_empty():
		ui_root.show_toast(toast_msg)


func _stand_up_if_seated(instant := true) -> void:
	if player_actor == null:
		return
	if _harbor_on_photo_stage:
		leave_harbor_photo_stage(instant, true)
		return
	if player_actor.is_getting_up():
		if instant:
			player_actor.stand_up_to(player_actor.current_anchor_pos, true)
			player_actor.begin_driven_control()
		return
	if not (_indoor_seated or _outdoor_seated):
		if player_actor.is_seated_or_seating():
			_harbor_active_seat_uid = ""
			_harbor_seat_pending_ack = false
			if player_actor.active_activity_posture == "sitting":
				player_actor.clear_activity_posture()
			player_actor.stand_up_to(player_actor.current_anchor_pos, instant)
			if instant:
				player_actor.begin_driven_control()
			_sync_player_handheld_prop()
		return
	var floor_pos := _indoor_stand_pos if _indoor_seated else _outdoor_stand_pos
	var prev_seat_room := _indoor_seat_room
	var prev_seat_uid := _indoor_seat_uid
	var was_harbor_seat := (_outdoor_seated or _indoor_seated) and not _harbor_active_seat_uid.is_empty()
	_indoor_seated = false
	_indoor_seat_room = ""
	_indoor_seat_uid = ""
	_outdoor_seated = false
	_harbor_active_seat_uid = ""
	_harbor_seat_pending_ack = false
	if was_harbor_seat and is_multiplayer_active() and harbor_net != null:
		_sync_harbor_local_move(floor_pos, false)
		harbor_net.send_state({"seat_uid": ""})
	if home != null and not prev_seat_room.is_empty() and not prev_seat_uid.is_empty() and home.has_method("set_runtime_occupied_uid"):
		home.call("set_runtime_occupied_uid", prev_seat_room, prev_seat_uid, false)
	var facing := deg_to_rad(player_actor.seat_facing_deg)
	player_controller.motor.facing_xz = Vector2(sin(facing), cos(facing))
	if player_actor.active_activity_posture == "sitting":
		player_actor.clear_activity_posture()
	player_actor.stand_up_to(floor_pos, instant)
	# Navigation starts at the landing point while the rendered hop is still in flight.
	player_actor.current_anchor_pos = floor_pos
	if instant:
		player_actor.begin_driven_control()
	_sync_player_handheld_prop()


func _take_seat(seat: Dictionary, indoor: bool, instant := false) -> void:
	_stand_up_if_seated()
	player_controller.cancel_click_walk()
	player_controller.motor.reset()
	if indoor:
		_indoor_stand_pos = player_actor.current_anchor_pos
		_indoor_seated = true
		_indoor_seat_room = interior_stage.room_id if interior_stage != null else ""
		_indoor_seat_uid = String(seat.get("uid", ""))
		if is_home_multiplayer():
			_harbor_active_seat_uid = "%s:%s:%d" % [multiplayer_zone(),_indoor_seat_uid,int(seat.get("slot",0))]
			harbor_net.send_state({"zone":multiplayer_zone(),"seat_uid":_harbor_active_seat_uid})
		if home != null and not _indoor_seat_room.is_empty() and not _indoor_seat_uid.is_empty() and home.has_method("set_runtime_occupied_uid"):
			home.call("set_runtime_occupied_uid", _indoor_seat_room, _indoor_seat_uid, true)
	else:
		_outdoor_stand_pos = player_actor.current_anchor_pos
		_outdoor_seated = true
	_sync_player_handheld_prop()
	player_actor.sit_at_socket(seat, instant)
	player_actor.set_activity_posture("sitting")
	push_tabletop_world_event("world_actor_action", {"action": "sit"})


func _indoor_seat(entry: Dictionary, hint: Vector3, slot := -1) -> Dictionary:
	var furn_sc: float = 1.0 if interior_stage.site_id == Cabin.SITE else float(_interior_stage_script().get("INDOOR_FURN_SCALE"))
	var seat: Dictionary = Seating.resolve(db, interior_stage.catalog, entry.id, entry.uid, entry.world_pos, entry.get("rot", 0), hint, slot, furn_sc)
	seat["uid"] = String(entry.get("uid", ""))
	return seat


func _is_indoor_socket_occupied_by_npc(socket_uid: String) -> bool:
	if socket_uid.is_empty() or interior_stage == null:
		return false
	for na_v in interior_stage._indoor_npc_actors.values():
		var na := na_v as ValleyResidentActor
		if na != null and is_instance_valid(na) and na.visible and na.occupied_socket_uid == socket_uid:
			return true
	return false


func _is_indoor_socket_occupied_by_harbor_peer(f_uid: String, slot_idx: int) -> bool:
	if not is_multiplayer_active() or harbor_peers == null or f_uid.is_empty():
		return false
	return harbor_peers.is_seat_occupied_by_peer("%s:%s:%d" % [multiplayer_zone(), f_uid, slot_idx])


func _resolve_free_indoor_seat(entry: Dictionary, hint: Vector3, preferred_slot: int = -1) -> Dictionary:
	## Resolves the nearest UNOCCUPIED indoor seat socket (prevents sitting on an indoor partner's lap
	## or a remote Harbor peer's cafe seat, and enables "一起坐下" on 2-seat sofas/benches!).
	if entry.is_empty() or interior_stage == null:
		return {}
	var f_uid := String(entry.get("uid", ""))
	var pref := _indoor_seat(entry, hint, preferred_slot)
	if not pref.is_empty():
		var pref_slot := int(pref.get("slot", 0))
		if not _is_indoor_socket_occupied_by_npc(String(pref.get("socket_uid", ""))) and not _is_indoor_socket_occupied_by_harbor_peer(f_uid, pref_slot):
			return pref
	var best_s: Dictionary = {}
	var best_d := INF
	for sl_i in range(4):
		var cand := _indoor_seat(entry, hint, sl_i)
		if cand.is_empty() or int(cand.get("slot", -1)) != sl_i:
			continue
		if _is_indoor_socket_occupied_by_npc(String(cand.get("socket_uid", ""))) or _is_indoor_socket_occupied_by_harbor_peer(f_uid, sl_i):
			continue
		var ap: Vector3 = cand.get("anchor_pos", Vector3.ZERO) as Vector3
		var d2 := Vector2(ap.x - hint.x, ap.z - hint.z).length_squared()
		if d2 < best_d:
			best_d = d2
			best_s = cand
	return best_s


func _seat_approach(entry: Dictionary, hint: Vector3) -> Vector3:
	var seat := _indoor_seat(entry, hint)
	var from_p := player_actor.current_anchor_pos if player_actor != null else (seat.get("stand_front_pos", Vector3.ZERO) as Vector3)
	var best_front := Vector3.INF
	var best_front_sc := INF
	var best_any := Vector3.INF
	var best_any_sc := INF
	for c_d in Seating.approach_candidates(seat):
		var cand: Vector3 = c_d["pos"] as Vector3
		if not interior_stage.walk.is_point_walkable(cand.x, cand.z, 0.22):
			continue
		var pr = interior_stage.walk.find_path_world(from_p, cand)
		if not bool(pr.get("ok", false)):
			continue
		var sc := Vector2(cand.x - from_p.x, cand.z - from_p.z).length() + float(c_d["penalty"])
		if not bool(c_d["is_back"]):
			if sc < best_front_sc:
				best_front_sc = sc
				best_front = cand
		if sc < best_any_sc:
			best_any_sc = sc
			best_any = cand
	if best_front.is_finite():
		return best_front
	if best_any.is_finite():
		return best_any
	return interior_stage.walk.clamp_to_nearest_walkable(seat.stand_front_pos, from_p)


func _bed_seat(entry: Dictionary, hint: Vector3, slot := -1) -> Dictionary:
	# Keep the selected side for walking up and getting out. A reclining
	# character occupies the middle of the mattress, not the seat at its edge.
	var seat := _indoor_seat(entry, hint, slot)
	var center: Vector3 = entry.world_pos
	center.y = seat.anchor_pos.y
	seat.anchor_pos = center
	if entry.id == "camp_cot":
		# The two daybed cushions act as pillows at opposite ends of the X axis.
		seat.facing_deg = float(entry.get("rot", 0)) + (90.0 if seat.slot == 0 else -90.0)
	return seat


func _restore_bed(bed: Dictionary) -> void:
	var entry = interior_stage.get_furniture_entry(bed.get("uid", ""))
	if not entry.has("world_pos") or not db.item_has_tag(entry.id, "bed"):
		# Older saves have no bed identity. Prefer a remaining bed in this room.
		for item in interior_stage.get_room_items():
			if db.item_has_tag(item.id, "bed"):
				entry = interior_stage.get_furniture_entry(item.uid)
				break
	if not entry.has("world_pos") or not db.item_has_tag(entry.id, "bed"):
		return
	var seat := _bed_seat(entry, player_actor.current_anchor_pos, int(bed.get("slot", -1)))
	_take_seat(seat, true, true)
	_indoor_stand_pos = interior_stage.walk.clamp_to_nearest_walkable(seat.stand_front_pos)


func _handle_indoor_furniture_interact(act: Dictionary) -> void:
	if not is_interior_active() or player_actor == null:
		return
	var fuid := String(act.get("uid", ""))
	var sub := String(act.get("sub", "admire"))
	var fent = interior_stage.get_furniture_entry(fuid)
	var fiid := String(fent.get("id", String(act.get("item_id", ""))))
	var fname := db.get_item_name(fiid)

	if sub == "sign" and db.item_has_tag(fiid, "sign") and interior_stage.site_id == "home:player" and not designs.slots.is_empty():
		var room: String = interior_stage.room_id
		var md: Dictionary = home.find_room_item(room, fuid).get("meta", {}).duplicate(true)
		md.design_id = _next_sign_design(md.get("design_id", ""))
		var result := session.commit_op("player", "indoor_sign", func() -> Dictionary:
			return {"ok": home.update_room_item_meta(room, fuid, md)}
		)
		if result.ok:
			IsleWorldPropsScript.Landscape.sign_face(interior_stage.get_furniture_node(fuid), fiid, md, designs, db.get_item(fiid))
		return
	if sub == "read" and fiid == "furn_bookshelf" and interior_stage.site_id == "home:player" and villagers.manager_only:
		hero_life.player_hold = 0.0
		hero_life.leave_home = false
		hero_life.start(self, {"kind": "read", "uid": fuid})
		return
	if sub in ["toggle_light", "hearth"]:
		if not fent.has("world_pos"):
			return
		var fire := sub == "hearth"
		if fire and not (db.item_has_tag(fiid, "hearth") or db.item_has_tag(fiid, "cooking")):
			return
		if not fire and (not db.item_has_tag(fiid, "light") or db.item_has_tag(fiid, "hearth")):
			return
		var enabled = not (interior_stage.is_furniture_hearth_lit(fuid) if fire else interior_stage.is_furniture_light_on(fuid))
		if interior_stage.site_id == "home:player":
			var room = interior_stage.room_id
			var receipt := session.commit_op("player", "toggle_indoor_hearth" if fire else "toggle_indoor_lamp", func() -> Dictionary:
				if fire:
					home.set_hearth_state(room, fuid, enabled)
				else:
					home.set_lamp_state(room, fuid, enabled)
				return {"ok": true}
			)
			if not receipt.ok:
				return
		var applied = interior_stage.apply_furniture_hearth(fuid, enabled) if fire else interior_stage.apply_furniture_light(fuid, enabled)
		if not applied.ok:
			return
		if fire:
			_sync_isle_atmosphere(true)
		play_actor_interaction(player_actor, "interact_touch", fent.get("world_pos", Vector3.ZERO) as Vector3)
		_play_world_foley(("hearth_on" if fire else "lamp_on") if enabled else "lamp_off")
		player_actor.show_pixel_bubble("sparkle" if enabled else "happy", "", 1.4)
		return
	if sub == "sit":
		if not fent.has("world_pos") or not db.item_has_tag(fiid, "seat"):
			return
		var free_seat_in := _resolve_free_indoor_seat(fent, act.get("seat_hint", player_actor.current_anchor_pos))
		if free_seat_in.is_empty():
			if ui_root != null:
				ui_root.show_toast("这个座位已经有人坐着啦" if is_in_harbor_cafe() else "已有伙伴坐着")
			return
		if is_in_harbor_cafe():
			var cf_slot := int(free_seat_in.get("slot", 0))
			var cf_seat_uid := "cafe:%s:%d" % [fuid, cf_slot]
			var cf_anchor: Vector3 = free_seat_in.get("anchor_pos", fent.get("world_pos", Vector3.ZERO)) as Vector3
			_harbor_suppress_held_sync = true
			_take_seat(free_seat_in, true)
			_harbor_suppress_held_sync = false
			_harbor_active_seat_uid = cf_seat_uid
			var tool_now := String(player_actor.equipped_prop_id)
			if tool_now == "umbrella":
				tool_now = ""
			_harbor_last_sync_umbrella = ""
			_harbor_last_sync_tool = tool_now
			if harbor_net != null:
				var sent_cf = harbor_net.send_state({
					"zone": "cafe",
					"cx": cf_anchor.x,
					"cz": cf_anchor.z,
					"seat_uid": cf_seat_uid,
					"umbrella_id": "",
					"held_tool": tool_now,
				})
				_harbor_seat_pending_ack = sent_cf and harbor_net.is_connected_online()
			ValleyPocketUiTheme.play_sfx("confirm", self)
			player_actor.show_pixel_bubble("coffee", "", 2.4)
			return
		_take_seat(free_seat_in, true)
		ValleyPocketUiTheme.play_sfx("confirm", self)
		player_actor.show_pixel_bubble("tea", "", 2.4)
		var p_in_act: ValleyResidentActor = interior_stage._indoor_npc_actors.get(IsleVillagersScript.MANAGER_ID, null) as ValleyResidentActor
		if p_in_act != null and is_instance_valid(p_in_act) and p_in_act.is_seated_or_seating():
			var p_in_sock := String(p_in_act.occupied_socket_uid)
			if p_in_sock == fuid or p_in_sock.begins_with(fuid + ":"):
				var p_nm_in := db.get_npc_name(IsleVillagersScript.MANAGER_ID) if db != null else "搭档"
				_record_partner_life_event(IsleVillagersScript.MANAGER_ID, "sit", "和%s并排坐在%s上待了会儿" % [p_nm_in, fname], {"seat_uid": fuid, "co_sit": true, "indoor": true}, ["clover", IsleVillagersScript.MANAGER_ID], 90.0)
		return
	if sub == "rest":
		if not fent.has("world_pos") or not db.item_has_tag(fiid, "bed"):
			return
		if onboarding.phase == IsleOnboardingScript.PHASE_DAY1_SLEEP:
			_do_sleep_into_day2()
			return
		var hint: Vector3 = act.get("seat_hint", player_actor.current_anchor_pos)
		if villagers.manager_only and interior_stage.site_id == "home:player":
			hero_life.request_rest(self, act.get("mode", "rest"), false, fuid, hint)
			return
		_take_seat(_indoor_seat(fent, hint), true)
		ValleyPocketUiTheme.play_sfx("confirm", self)
		player_actor.show_pixel_bubble("sleep", "", 2.8)
		return
	if sub == "music":
		play_actor_interaction(player_actor, "interact_touch", fent.get("world_pos", Vector3.ZERO) as Vector3)
		if _is_jukebox_item(fiid) and is_interior_active() and interior_stage.site_id == "home:player" and concert != null:
			if _open_home_jukebox_picker(fiid):
				return
		var timbre_key := fiid if not _is_jukebox_item(fiid) else ("gramophone" if "record" in fiid else "radio")
		if game != null and game.is_inside_tree():
			ValleyToyboxSfxScript.play_instrument_note(timbre_key, game)
		elif is_inside_tree():
			ValleyToyboxSfxScript.play_instrument_note(timbre_key, self)
		player_actor.show_pixel_bubble("music", "", 2.4)
		return
	play_actor_interaction(player_actor, "interact_touch", fent.get("world_pos", Vector3.ZERO) as Vector3)
	ValleyPocketUiTheme.play_sfx("confirm", self)
	player_actor.show_pixel_bubble("happy", "", 1.8)


# =============================================================================
# M4: Town Hall, Island Tune/Flag, Ordinances, Bridges/Inclines, Villagers,
# Reactions, Cozy AI Roster & Mystery Island Tours (write_fence Protected!)
# =============================================================================
const AUTOSAVE_FLUSH_INTERVAL_S: float = 10.0
const AUTOSAVE_HUD_COOLDOWN_S: float = 25.0
const SILENT_AUTOSAVE_OPS: Array[String] = [
	"manual_save", "init_new_isle", "daily_needs", "sleep_recovery", "manage_cabin",
	"miles_biome_sanitize", "visit_cabin", "browse_cabin_theme", "toggle_window_curtain", "toggle_ceiling_light",
	"exit_flush", "shutdown_flush", "save_manager_flush", "tick_food_freshness",
	"tick_habitats", "tick_lake_creels", "pollinate_flower",
	"pomodoro_focus_sync",
]
var _autosave_flush_acc: float = 0.0
var _autosave_fail_streak: int = 0
var _last_autosave_hud_s: float = -999.0


func _flush_deferred_autosave_on_transition() -> void:
	if not _is_booted or _startup_select_mode or session == null or not session.dirty_unflushed:
		return
	_autosave_flush_acc = 0.0
	session.flush_pending_save(false, "autosave_flush")


func flush_for_quit() -> Dictionary:
	_tick_pomodoro_focus(0.0)
	if not _is_booted or _startup_select_mode or session == null:
		return {"ok": true, "noop": true}
	if not session.volatile_mode and (session.commit_unknown_locked or (session.read_only and session.dirty_unflushed)):
		return {"ok": false, "reason": "dirty_state_blocked"}
	if session.read_only or session.volatile_mode or session.is_ephemeral_scene:
		return {"ok": true, "noop": true}
	if villagers != null and villagers.manager_only:
		hero_life.advance(self)
	if session.dirty_unflushed:
		var fl_q := session.flush_pending_save(false, "exit_flush")
		IsleSaveScript.sync_web_idbfs("flush_quit")
		return fl_q
	IsleSaveScript.sync_web_idbfs("flush_quit")
	return {"ok": true, "clean": true}


func _install_web_lifecycle_hooks() -> void:
	if not OS.has_feature("web"):
		return
	_web_lifecycle_cb = JavaScriptBridge.create_callback(_on_web_lifecycle_flush)
	var win := JavaScriptBridge.get_interface("window")
	if win == null:
		return
	_web_lifecycle_owner_id = get_instance_id()
	win._mvKernelLifecycleCb = _web_lifecycle_cb
	win._mvKernelLifecycleOwner = _web_lifecycle_owner_id
	JavaScriptBridge.eval("""
		(function(){
			if (window._mvKernelLifecycleBound) return;
			window._mvKernelLifecycleBound = true;
			document.addEventListener('visibilitychange', function(){
				if (document.visibilityState === 'hidden' && window._mvKernelLifecycleCb) {
					try { window._mvKernelLifecycleCb('visibility_hidden'); } catch (_e) {}
				}
			});
			window.addEventListener('pagehide', function(){
				if (window._mvKernelLifecycleCb) {
					try { window._mvKernelLifecycleCb('pagehide'); } catch (_e) {}
				}
			});
		})();
	""", true)


func _cleanup_web_lifecycle_hooks() -> void:
	var prev_cb: Variant = _web_lifecycle_cb
	var owner_id := _web_lifecycle_owner_id
	_web_lifecycle_cb = null
	_web_lifecycle_owner_id = 0
	if OS.has_feature("web") and (prev_cb != null or owner_id != 0):
		var win := JavaScriptBridge.get_interface("window")
		if win != null:
			var cur_owner: Variant = win._mvKernelLifecycleOwner
			var same_owner: bool = (owner_id != 0 and cur_owner != null and int(cur_owner) == owner_id)
			var same_cb: bool = (prev_cb != null and bool(win._mvKernelLifecycleCb == prev_cb))
			if same_owner or same_cb:
				win._mvKernelLifecycleCb = null
				win._mvKernelLifecycleOwner = 0


func _restore_pending_harbor_items() -> void:
	# Setup schedules persisted gift downloads even when there is no outgoing escrow.
	if not nook_miles.harbor_escrow.is_empty():
		_ensure_harbor_shared_items().reconcile_harbor_escrow(false)
	elif not nook_miles.pending_tabletop_gifts.is_empty():
		_ensure_harbor_shared_items()


func _on_web_lifecycle_flush(args: Array) -> void:
	var tag := String(args[0]) if not args.is_empty() else "web_lifecycle"
	if tag in ["save_synced", "storage_synced", "save_sync_failed"] and _harbor_shared_items != null:
		if tag != "save_sync_failed":
			_harbor_shared_items.flush_web_gift_acks()
		_harbor_shared_items.settle_web_drops(tag != "save_sync_failed")
	if tag == "storage_synced":
		return
	if tag in ["save_synced", "save_sync_failed"]:
		if ui_root != null:
			var failed := tag == "save_sync_failed"
			var msg := "浏览器保存失败，请重试或导出存档" if failed else "家园进度已保存"
			ui_root.show_toast(msg)
			if ui_root.is_modal_open("save_manager_modal"):
				ui_root.save_manager_modal.set_feedback(msg, failed)
		return
	_tick_pomodoro_focus(0.0)
	if _is_booted and not _startup_select_mode and session != null and not session.read_only and not session.volatile_mode and not session.is_ephemeral_scene:
		if villagers != null and villagers.manager_only:
			hero_life.advance(self)
		if session.dirty_unflushed:
			session.flush_pending_save(false, "exit_flush")
	IsleSaveScript.sync_web_idbfs(tag)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_tick_pomodoro_focus(0.0)
	if what in [NOTIFICATION_WM_CLOSE_REQUEST, NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT]:
		_tick_pomodoro_focus(0.0)
		if _is_booted and not _startup_select_mode and session != null and not session.read_only and not session.volatile_mode and not session.is_ephemeral_scene:
			if what in [NOTIFICATION_WM_CLOSE_REQUEST, NOTIFICATION_APPLICATION_PAUSED] and villagers != null and villagers.manager_only:
				hero_life.advance(self)
			if session.dirty_unflushed:
				session.flush_pending_save(false, "exit_flush")
			IsleSaveScript.sync_web_idbfs("notification")


var _shutdown_done: bool = false


func is_desktop_pet_active() -> bool:
	return _desktop_pet_mode != null and is_instance_valid(_desktop_pet_mode) and bool(_desktop_pet_mode.get("is_active"))


func enter_desktop_pet_mode() -> Dictionary:
	var dpm := _ensure_desktop_pet_mode()
	if dpm == null or not is_instance_valid(dpm):
		return {"ok": false, "reason": "desktop_pet_unmounted"}
	return dpm.call("enter_mode") as Dictionary


func exit_desktop_pet_mode(immediate: bool = false) -> Dictionary:
	if _desktop_pet_mode == null or not is_instance_valid(_desktop_pet_mode):
		return {"ok": true, "already_inactive": true}
	return _desktop_pet_mode.call("exit_mode", immediate) as Dictionary


func toggle_desktop_pet_mode() -> Dictionary:
	if is_desktop_pet_active():
		return exit_desktop_pet_mode()
	return enter_desktop_pet_mode()


func shutdown_kernel() -> void:
	if _shutdown_done:
		return
	if is_home_multiplayer():
		home_visit.finish()
	_shutdown_done = true
	_cancel_checkin_preview()
	if _desktop_pet_mode != null and is_instance_valid(_desktop_pet_mode) and bool(_desktop_pet_mode.get("is_active")):
		_desktop_pet_mode.call("exit_mode", true)
	if _is_booted and not _startup_select_mode and session != null and not session.read_only and not session.volatile_mode and not session.is_ephemeral_scene:
		if villagers != null and villagers.manager_only:
			hero_life.advance(self)
		if session.dirty_unflushed:
			session.flush_pending_save(false, "shutdown_flush")
		IsleSaveScript.sync_web_idbfs("shutdown")
	# Release the session retained through its own nook_miles module after the final flush.
	if nook_miles != null:
		nook_miles.bind_session(null)
	_cleanup_web_lifecycle_hooks()
	_is_booted = false
	set_process(false)
	set_physics_process(false)
	set_process_input(false)
	set_process_unhandled_input(false)
	_cancel_fell_tree_sequence()
	_stop_indoor_jukebox_midi()
	_cancel_live_concert_runtime()
	ValleyMidiSequencerScript.set_music_indoor_muffle(false)
	if companion_moment != null:
		companion_moment.reset_runtime()
	if duo_micro_events != null:
		duo_micro_events.reset_runtime()
	if _active_midi_dialog != null and is_instance_valid(_active_midi_dialog):
		_active_midi_dialog.queue_free()
		_active_midi_dialog = null
	if ugc_registry != null:
		ugc_registry._revoke_stale_runtime_items({})
		ugc_registry.reset_fresh()
	_outdoor_light_off_pids.clear()
	_saved_capture_bubble_vis.clear()
	_partner_life_log_cds.clear()
	_partner_life_last_sig = ""
	_partner_life_clock_base_utc = -1
	_world_bubbles_suppressed = false
	if autonomy != null:
		autonomy.on_greet_player = Callable()
		autonomy.on_duo_game_player = Callable()
		autonomy.on_life_event = Callable()
	if _maibot_companion != null and is_instance_valid(_maibot_companion):
		_maibot_companion.call("shutdown")
	if _harbor_net != null and is_instance_valid(_harbor_net):
		_harbor_net.call("leave_room_gracefully")
	if _harbor_peers != null and is_instance_valid(_harbor_peers):
		_harbor_peers.set_process(false)
		_harbor_peers.call("clear_all_peers")
	if _harbor_shared_items != null and is_instance_valid(_harbor_shared_items):
		_harbor_shared_items.call("clear_runtime_scene", true)
	if _resident_gateway != null and is_instance_valid(_resident_gateway):
		_resident_gateway.call("stop_listening")
	if ui_root != null and is_instance_valid(ui_root):
		ui_root.visible = false
		ui_root.set_process(false)
		ui_root.set_process_input(false)
		ui_root.set_process_unhandled_input(false)
	if game != null:
		var ws: Variant = game.get("weather_system")
		if ws != null:
			ws.set("isle_tile_map_ref", null)
		if game.has_method("set_indoor_lighting_override"):
			game.call("set_indoor_lighting_override", false, true, true)
		var cat_sd: Variant = game.get("catalog")
		if cat_sd != null and cat_sd.has_method("clear_indoor_daylight_field"):
			cat_sd.call("clear_indoor_daylight_field")
	if _world_root != null and is_instance_valid(_world_root):
		if _world_root.get_parent() != null:
			_world_root.get_parent().remove_child(_world_root)
		_world_root.free()
		_world_root = null
	_outdoor_root = null
	_interior_stage = null
	player_actor = null
	terrain_chunks = null
	world_props = null
	_host_weather_system = null
	_host_nature = null
	_host_fauna = null
	_host_fauna_can_set_cam = false
	_host_catalog = null
	_host_pixel_cam = null
	_ctx_prompt_sig = ""
	_indoor_ctx_prompt_sig = ""


func _exit_tree() -> void:
	shutdown_kernel()


func _on_transaction_committed(op_name: String, _world_rev: int) -> void:
	_ctx_prompt_sig = ""
	_indoor_ctx_prompt_sig = ""
	if not _is_booted or _startup_select_mode:
		return
	_sync_nook_miles_context(false)
	if nook_miles != null:
		_last_miles_claimable_n = nook_miles.count_claimable_total()
	if session == null or session.volatile_mode or session.read_only or session.is_ephemeral_scene:
		return
	if op_name in SILENT_AUTOSAVE_OPS:
		return
	if (_live_time_s - _last_autosave_hud_s) < AUTOSAVE_HUD_COOLDOWN_S:
		return
	_last_autosave_hud_s = _live_time_s
	if ui_root != null and ui_root.hud != null:
		ui_root.hud.pulse_autosave("正在保存" if OS.has_feature("web") else "已自动保存", 1.35)


func open_save_manager() -> void:
	if ui_root == null:
		return
	if _startup_select_mode:
		ui_root.open_save_manager_startup(save_store)
		return
	if session != null and session.dirty_unflushed:
		session.flush_pending_save(false, "save_manager_flush")
	var live_getter := func() -> Dictionary:
		if session == null:
			return {}
		return {
			"world": session.export_world_dict(),
			"generation": session.save_generation,
			"saved_at_unix": session.last_saved_at_unix,
		}
	ui_root.open_save_manager_ingame(
		save_store,
		session.slot_name if session != null else "default",
		session.read_only if session != null else false,
		session.recovered_from_backup if session != null else false,
		live_getter,
		session.volatile_mode if session != null else false
	)


func manual_save_now() -> Dictionary:
	if _startup_select_mode:
		return {"ok": false, "reason": "startup_select_mode"}
	if session == null:
		return {"ok": false, "reason": "no_session"}
	if session.volatile_mode:
		if ui_root != null:
			ui_root.show_toast("当前为临时预览世界，不写入本地磁盘")
		return {"ok": false, "reason": "volatile_mode"}
	if session.is_ephemeral_scene:
		if ui_root != null:
			ui_root.show_toast("外岛游览期间暂不可保存，请先返回本岛")
		return {"ok": false, "reason": "ephemeral_scene_read_only"}
	if session.commit_unknown_locked or session.read_only:
		if ui_root != null:
			ui_root.show_toast("当前存档处于只读保护模式，请在存档管理中另存恢复档")
		return {"ok": false, "reason": "read_only_session"}
	if villagers != null and villagers.manager_only:
		hero_life.advance(self)
	var res := session.commit_op("player", "manual_save", func() -> Dictionary:
		return {"ok": true}
	)
	if bool(res.get("ok", false)):
		_last_autosave_hud_s = _live_time_s
		save_store.set_last_active_slot(session.slot_name)
		IsleSaveScript.sync_web_idbfs("manual_save")
		if ui_root != null:
			if ui_root.hud != null:
				ui_root.hud.pulse_autosave("正在保存" if OS.has_feature("web") else "已手动保存", 1.8)
			ui_root.show_toast("正在保存到浏览器" if OS.has_feature("web") else "家园进度已立即保存")
			if ui_root.is_modal_open("save_manager_modal"):
				ui_root.save_manager_modal.refresh_slots(session.slot_name)
				ui_root.save_manager_modal.set_feedback("正在保存到浏览器" if OS.has_feature("web") else "当前家园进度已立即保存", false)
	else:
		if ui_root != null:
			ui_root.show_toast("保存未成功：%s" % String(res.get("reason", "save_failed")))
	return res


func _save_before_leaving() -> Dictionary:
	if _startup_select_mode or session == null or session.volatile_mode:
		return {"ok": true}
	if not session.read_only and not session.commit_unknown_locked and not session.is_ephemeral_scene:
		return manual_save_now()
	if not session.dirty_unflushed and not session.commit_unknown_locked:
		return {"ok": true}
	if ui_root != null:
		var msg := "进度尚未保存，请先重试或导出存档"
		ui_root.show_toast(msg)
		if ui_root.is_modal_open("save_manager_modal"):
			ui_root.save_manager_modal.set_feedback(msg, true)
	return {"ok": false, "reason": "dirty_state_blocked"}


func request_switch_to_slot(slot_id: String, recovered: bool = false) -> Dictionary:
	var clean := slot_id.strip_edges().to_lower()
	if clean.is_empty():
		return {"ok": false, "reason": "empty_slot"}
	if not _startup_select_mode and session != null and not session.volatile_mode and clean == session.slot_name:
		if ui_root != null and ui_root.is_modal_open("save_manager_modal"):
			ui_root.save_manager_modal.close_modal()
		return {"ok": true, "slot": clean, "noop": true}
	var guard := _save_before_leaving()
	if not bool(guard.get("ok", false)):
		return guard
	if game != null and game.has_method("switch_isle_slot"):
		if not save_store.slot_exists(clean):
			return {"ok": false, "reason": "slot_no_longer_exists"}
		var result := game.call("switch_isle_slot", clean, PackedStringArray(), _custom_save_root) as Dictionary
		if recovered and result.get("ok", false):
			game.isle_kernel.ui_root.show_toast("已从备份恢复并切入可写新档！")
		return result
	return {"ok": false, "reason": "host_switch_unavailable"}


func request_create_new_slot(requested: String = "") -> Dictionary:
	if requested.is_empty() and ui_root != null and ui_root.save_manager_modal != null:
		requested = ui_root.save_manager_modal.creation_target()
	var guard := _save_before_leaving()
	if not bool(guard.get("ok", false)):
		return guard
	if game != null and game.has_method("create_and_boot_new_isle_slot"):
		return game.call("create_and_boot_new_isle_slot", _custom_save_root, requested) as Dictionary
	return {"ok": false, "reason": "host_create_unavailable"}


func request_return_to_startup() -> Dictionary:
	var focus_s := session.slot_name if (session != null and not session.volatile_mode and not _startup_select_mode) else ""
	var guard := _save_before_leaving()
	if not bool(guard.get("ok", false)):
		return guard
	if game != null and game.has_method("open_isle_startup_save_select"):
		return game.call("open_isle_startup_save_select", focus_s, _custom_save_root) as Dictionary
	return {"ok": false, "reason": "host_startup_unavailable"}


func _on_onboarding_return_to_saves() -> void:
	if _shutdown_done or not is_inside_tree():
		return
	if session != null and (session.dirty_unflushed or session.commit_unknown_locked) and not _save_before_leaving().ok:
		return
	var draft_generation := session.save_generation if session != null else 0
	var cur_slot := session.slot_name if session != null else ""
	var should_discard := (
		_created_from_save_select
		and onboarding != null
		and onboarding.phase == IsleOnboardingScript.PHASE_CHECKIN
		and session != null
		and not session.volatile_mode
		and not session.read_only
		and draft_generation <= 2
		and not cur_slot.is_empty()
	)
	if game != null and game.has_method("open_isle_startup_save_select"):
		var store_ref := save_store
		var result := game.call("open_isle_startup_save_select", "", _custom_save_root) as Dictionary
		if not result.get("ok", false):
			game.call("_report_boot_failure", result)
			return
		if should_discard and store_ref != null:
			var discarded := store_ref.delete_unstarted_slot(cur_slot, draft_generation)
			var modal: IsleSaveManagerModal = game.isle_kernel.ui_root.save_manager_modal
			modal.refresh_slots()
			if not discarded.get("ok", false):
				modal.set_feedback("未能删除登记草稿，%s" % discarded.get("reason"), true)


func _do_upgrade_town_hall(immediate: bool = true) -> void:
	var res := session.commit_op("player", "upgrade_town_hall", func() -> Dictionary:
		return town_hall.request_hall_upgrade(villagers.get_villager_count(), shop.stage, clock.get_current_day_key(), immediate)
	)
	if bool(res.get("ok", false)):
		_play_world_foley("cottage_fanfare")
		ValleyPocketUiTheme.play_sfx("success", self)
		if world_props != null:
			world_props.rebuild_landmarks(onboarding, town_hall, villagers)
			var po_th := tile_map.get_plaza_origin()
			world_props.spawn_building_ceremony_fx(tile_map.cell_center_world(po_th.x + 3, po_th.y + 1))
			_sync_main_island_npcs()
			_sync_world_visual_hooks()
		ui_root.show_toast("居民服务处大楼落成！小葵已正式到任柜台！")
		ui_root.refresh_all_views()
	else:
		ui_root.show_toast("需入住至少 3 位伙伴且杂货铺落成实体店后才能升级服务处")


func _on_town_hall_save_tune(notes: Array) -> void:
	var res := session.commit_op("player", "set_island_tune", func() -> Dictionary:
		return town_hall.set_tune(notes)
	)
	if bool(res.get("ok", false)):
		ValleyPocketUiTheme.play_sfx("success", self)
		if ui_root != null:
			ui_root.town_hall_modal.set_status("岛歌已保存")


func _on_town_hall_save_flag(pixels: PackedInt32Array) -> void:
	var res := session.commit_op("player", "set_island_flag", func() -> Dictionary:
		return town_hall.set_flag_pixels(pixels)
	)
	if bool(res.get("ok", false)):
		ValleyPocketUiTheme.play_sfx("success", self)
		if world_props != null:
			world_props.refresh_island_flag(town_hall)
		if ui_root != null:
			ui_root.town_hall_modal.set_status("新旗帜已升起")


func _on_town_hall_ordinance(ord_id: String) -> void:
	_guard_clock_before_economic_op()
	var res := session.commit_op("player", "enact_ordinance", func() -> Dictionary:
		return town_hall.enact_ordinance(ord_id, clock.get_current_day_key(), wallet, nook_miles, false, _manager_settled())
	)
	if bool(res.get("ok", false)):
		ValleyPocketUiTheme.play_sfx("success", self)
		if ui_root != null:
			ui_root.town_hall_modal.set_status("条例已受理！将于明日 05:00 正式生效")
			ui_root.show_toast("岛屿条例已颁布，明日 05:00 生效！")
			ui_root.refresh_all_views()
	else:
		var rr := String(res.get("reason", ""))
		var msg := "请先升级服务处大楼" if rr == "need_town_hall" else ("不足 20,000 G" if rr == "insufficient_bells" else "该条例当前已在生效中")
		if ui_root != null:
			ui_root.town_hall_modal.set_status(msg)
			ui_root.show_toast(msg)


func _on_town_hall_buy_plot() -> void:
	_guard_clock_before_economic_op()
	var res := session.commit_op("player", "buy_housing_plot", func() -> Dictionary:
		return villagers.buy_housing_plot(tile_map, wallet)
	)
	if bool(res.get("ok", false)):
		ValleyPocketUiTheme.play_sfx("success", self)
		var pc := get_player_cell()
		tile_nav.setup(tile_map)
		if world_props != null:
			world_props.sync_active_props(IsleTileMapScript.cell_to_acre(pc.x, pc.y), 1, true)
		if ui_root != null:
			ui_root.town_hall_modal.set_status("新宅地已划定！可前往露营地或离岛邀请新伙伴")
			ui_root.show_toast("划定新邻居宅地成功！")
			ui_root.refresh_all_views()
	else:
		var msg := "已达 10 户宅地上限" if String(res.get("reason", "")) == "max_villagers_reached" else "需要 10,000 G 才能划定新宅地"
		if ui_root != null:
			ui_root.town_hall_modal.set_status(msg)
			ui_root.show_toast(msg)


func _on_reaction_triggered(reaction_id: String) -> void:
	if _is_player_resting():
		return
	var rdef := db.get_reaction_def(reaction_id)
	var b_icon := String(rdef.get("bubble", "sparkle"))
	if player_actor != null:
		player_actor.show_pixel_bubble(b_icon, "", 2.4)
		player_actor.trigger_greet_hop()
		if is_multiplayer_active() and _harbor_net != null:
			harbor_net.send_state({"reaction": b_icon})
		push_tabletop_world_event("world_actor_emote", {"emote": reaction_id})
		# Nearby island residents within 5.5m warmly echo the reaction!
		if world_props != null:
			for nid in world_props._npc_actors.keys():
				var nact: ValleyResidentActor = world_props._npc_actors[nid] as ValleyResidentActor
				if nact != null and is_instance_valid(nact):
					if Vector2(nact.current_anchor_pos.x - player_actor.current_anchor_pos.x, nact.current_anchor_pos.z - player_actor.current_anchor_pos.z).length() <= 5.5:
						nact.show_pixel_bubble(b_icon, "", 2.2)
						nact.trigger_greet_hop()


func claim_villager_for_player(vid: String) -> int:
	## P1-08: Shared player > agent > autonomy control authority entry used by real Isle interactions & gateway!
	if autonomy == null or vid.is_empty():
		return -1
	var cr := autonomy.claim(vid, "player")
	return int(cr.get("gen", -1))


func release_villager_for_player(vid: String, gen: int = -1) -> String:
	## Releases player priority on villager cleanly (falls back to live external Agent lease if present, else autonomy!).
	if autonomy == null or vid.is_empty():
		return "autonomy"
	var hr := int(clock.get_datetime().get("hour", 10)) if clock != null else 10
	var dk := clock.get_current_day_key() if clock != null else 0
	autonomy.release(vid, "player", gen, hr, dk, session.world_seed, tile_map)
	return autonomy.get_owner(vid)


func _on_gift_picker_opened(vid: String) -> void:
	if is_away_from_main_island():
		if ui_root != null:
			ui_root.gift_picker_modal.close_modal()
			ui_root.show_toast("外出途中暂不可向主岛伙伴赠礼，返航后再送吧")
		return
	if not _gift_picker_vid.is_empty():
		release_villager_for_player(_gift_picker_vid, _gift_picker_gen)
	_gift_picker_vid = vid
	_gift_picker_gen = claim_villager_for_player(vid)


func _on_gift_picker_closed(vid: String) -> void:
	var rel_v := _gift_picker_vid if not _gift_picker_vid.is_empty() else vid
	if not rel_v.is_empty():
		release_villager_for_player(rel_v, _gift_picker_gen)
	_gift_picker_vid = ""
	_gift_picker_gen = -1


func _on_villager_gift(vid: String, pocket_slot: int, auto_wrap: bool) -> void:
	if is_away_from_main_island():
		if ui_root != null:
			ui_root.show_toast("外出途中暂不可向主岛伙伴赠礼，返航后再送吧")
		return
	var held_by_picker := (_gift_picker_vid == vid and _gift_picker_gen >= 0)
	var p_gen := _gift_picker_gen if held_by_picker else claim_villager_for_player(vid)
	var res := session.commit_op("player", "gift_villager", func() -> Dictionary:
		var gift := villagers.give_gift(vid, pocket_slot, auto_wrap, clock.get_current_day_key(), pockets, wallet, db, onboarding.native_fruit, session.world_seed, mailbox, nook_miles)
		if gift.ok and villagers.manager_only:
			villagers.life.record(self, "gift", "%s送给%s一份%s" % [onboarding.player_name, db.get_npc_name(vid), db.get_item_name(gift.item_id)], {"item_id": gift.item_id}, ["clover", vid])
		return gift
	)
	if not held_by_picker:
		release_villager_for_player(vid, p_gen)
	if bool(res.get("ok", false)):
		ValleyPocketUiTheme.play_sfx("success", self)
		var vname := db.get_npc_name(vid)
		var nact := world_props.get_npc_actor(vid) if world_props != null else null
		if (nact == null or not nact.visible) and is_interior_active() and interior_stage._indoor_npc_actors.has(vid):
			nact = interior_stage._indoor_npc_actors[vid] as ValleyResidentActor
		var gift_iid := String(res.get("item_id", ""))
		var tgt_wp := nact.current_anchor_pos if nact != null else Vector3.ZERO
		play_actor_interaction(player_actor, "present_item", tgt_wp)
		if nact != null:
			play_actor_interaction(nact, "pickup_surface", player_actor.current_anchor_pos if player_actor != null else Vector3.ZERO, gift_iid, "", "pickup")
			nact.show_pixel_bubble("gift" if villagers.manager_only else "heart", "", 2.6)
		var msg := "「%s」非常开心收下了礼物！" % vname
		if villagers.manager_only:
			msg = "%s收到了%s" % [vname, db.get_item_name(String(res["item_id"]))]
		elif bool(res.get("got_photo", false)):
			msg = "挚友纪念！「%s」送出了珍藏的个人相框！" % vname
		elif not String(res.get("return_item_id", "")).is_empty():
			var r_nm := db.get_item_name(String(res["return_item_id"]))
			msg = "「%s」回赠了「%s」%s" % [vname, r_nm, "（已寄往信箱）" if bool(res.get("mailed_return", false)) else "！"]
		if ui_root != null:
			ui_root.show_toast(msg)
			ui_root.refresh_all_views()
		if vid == IsleVillagersScript.MANAGER_ID and is_interior_active() and interior_stage.site_id == Cabin.SITE and interior_stage.room_id == "upstairs" and interior_stage.has_method("refresh_partner_gift_anchors"):
			interior_stage.call("refresh_partner_gift_anchors", villagers)
		_sync_world_visual_hooks()
	else:
		var rr := String(res.get("reason", ""))
		var err_s := "再多聊几天熟络起来就能送礼啦" if rr == "friendship_too_low" else ("今天已经送过礼物啦，明天再来吧" if rr == "already_gifted_today" else "这件物品暂时无法作为礼物送出")
		if rr == "villager_inventory_full":
			err_s = "对方的背包装不下了"
		elif rr == "protected":
			err_s = "已锁定或装备中的物品不可赠送"
		if ui_root != null:
			ui_root.show_toast(err_s)


func _on_visit_villager_house(vid: String) -> void:
	if swim_state != null and swim_state.is_in_water():
		if ui_root != null:
			ui_root.show_toast("请先登上沙滩再登门拜访伙伴哦")
		return
	if is_away_from_main_island():
		if ui_root != null:
			ui_root.show_toast("外出途中暂不可登门拜访主岛居民，返航后再去吧")
		return
	if _ensure_interior_stage() == null or villagers == null or not villagers.roster.has(vid):
		return
	if villagers.manager_only and vid == IsleVillagersScript.MANAGER_ID:
		ui_root.close_all_modals()
		CabinUi.enter(self)
		return
	_deactivate_terraforming_helmet()
	var vdef := db.get_villager_def(vid)
	var vrec := villagers.roster[vid] as Dictionary
	var ugc_ids: Array = vrec.get("ugc_crafted", []) as Array
	var rdict := IsleVillagerHousesScript.build_villager_interior_room_dict(vdef, ugc_ids)
	ui_root.close_all_modals()
	var res = interior_stage.enter_custom_room("villager:%s" % vid, "%s的家" % db.get_npc_name(vid), rdict, false)
	if bool(res.get("ok", false)):
		_play_world_foley("door_step")
		ValleyPocketUiTheme.play_sfx("open", self)
		_apply_season_visuals()
		_sync_player_handheld_prop()
		ui_root.pulse_room_reveal()


func _on_recruit_villager(vid: String) -> void:
	var on_tour := (mystery_tour != null and mystery_tour.is_active)
	var res := session.commit_op("player", "recruit_villager", func() -> Dictionary:
		# P1-01: On Mystery Island (main tile_map is write_fenced!), reserve the plot as "sold" & build house cleanly upon return!
		return villagers.recruit_villager(vid, db, tile_map, clock.get_current_day_key(), not on_tour)
	)
	if bool(res.get("ok", false)):
		ValleyPocketUiTheme.play_sfx("success", self)
		var vname := db.get_npc_name(vid)
		if not on_tour:
			tile_nav.setup(tile_map)
			var pc := get_player_cell()
			if world_props != null:
				_sync_main_island_npcs()
				world_props.sync_active_props(IsleTileMapScript.cell_to_acre(pc.x, pc.y), 1, true)
		if ui_root != null:
			ui_root.show_toast("太棒了！「%s」欣然同意搬来MaiValley 定居！" % vname)
			ui_root.refresh_all_views()
	else:
		var rr := String(res.get("reason", ""))
		var msg := "请先在服务处「公共基建」划定一块空宅地哦" if rr == "no_empty_plot" else "岛上已满 10 位常驻伙伴啦"
		if ui_root != null:
			ui_root.show_toast(msg)


func _clear_outdoor_critter_runtime() -> void:
	## Clears transient outdoor fish shadows, active bobber cast, diving spawns, bugs, petals, fireworks & hostile pursuits when switching islands!
	if fishing != null:
		fishing.reset_runtime()
	if diving != null:
		diving.active_spawns.clear()
	if bugs != null:
		bugs.active_bugs.clear()
		bugs.clear_hostile_pursuits()
	if seasonal_events != null:
		seasonal_events.active_petals.clear()
		seasonal_events.live_bursts.clear()


func depart_mystery_tour_route(route: Dictionary) -> Dictionary:
	return depart_mystery_tour(String(route.get("archetype_id", "")), String(route.get("biome", "")), route)


func depart_mystery_tour(force_archetype: String = "", force_biome: String = "", charted_route: Dictionary = {}) -> Dictionary:
	if is_home_multiplayer():
		return {"ok":false,"reason":"home_session_active"}
	## Opus Invariant #1 & M5 §2: Reject while swimming or on Harbor; persist ticket consumption FIRST!
	if swim_state != null and swim_state.is_in_water():
		return {"ok": false, "reason": "player_swimming"}
	if is_on_harbor():
		return {"ok": false, "reason": "on_harbor"}
	if mystery_tour == null or mystery_tour.is_active:
		return {"ok": false, "reason": "already_on_tour"}
	if is_interior_active():
		exit_interior()
	var plan_res := session.commit_op("player", "depart_mystery_tour", func() -> Dictionary:
		var dep: Dictionary
		if not charted_route.is_empty():
			dep = mystery_tour.depart_on_charted_route(charted_route, tile_map, pockets, villagers, db, onboarding.native_fruit, clock.get_current_day_key(), session.world_seed, nook_miles, true)
		else:
			dep = mystery_tour.depart_with_ticket(tile_map, pockets, villagers, db, onboarding.native_fruit, clock.get_current_day_key(), session.world_seed, nook_miles, force_archetype, true, force_biome)
		if bool(dep.get("ok", false)) and terraforming != null and terraforming.helmet_on:
			terraforming.force_helmet_off()
		return dep
	)
	if not bool(plan_res.get("ok", false)):
		if ui_root != null:
			ui_root.show_toast("需要远行券" if String(plan_res.get("reason", "")) == "need_nook_miles_ticket" else "暂时无法出发")
		return plan_res
	_deactivate_terraforming_helmet()
	_stand_up_if_seated(true)
	if hero_life != null:
		hero_life.interrupt(self, false)
	if player_controller != null:
		player_controller.abort_cliff_hop()
		player_controller.cancel_click_walk(true)
	var res := mystery_tour.activate_tour_runtime(tile_map, plan_res)
	if not bool(res.get("ok", false)):
		return res
	# MV-16: Mystery Tour departure is a memorable experience -> Life Diary (partner always rides along).
	var dep_nm := String(res.get("island_name", "素材离岛")).strip_edges()
	if dep_nm.is_empty():
		dep_nm = "素材离岛"
	var dep_is_lake := tile_map != null and tile_map.is_lake()
	var dep_det: Dictionary = {"tour": dep_nm, "event": "depart", "archetype": String(res.get("archetype_id", "")), "is_lake": dep_is_lake}
	var dep_parts: Array = ["clover", "starter_uchi"]
	_record_tour_life_event("%s前往「%s」远行" % ["乘船" if dep_is_lake else "乘机", dep_nm], dep_det, dep_parts)
	_clear_outdoor_critter_runtime()
	_cancel_live_concert_runtime()
	_last_concert_stage_sig = ""
	# Switch render & nav targets to tour_map (kernel.tile_map stays fenced & untouched!)
	var tmap: IsleTileMapScript = mystery_tour.tour_map
	var tnav: IsleTileNavScript = mystery_tour.tour_nav
	if swim_state != null:
		swim_state.set_active_outdoor_map(tmap)
		swim_state.clear_tour_loaner_wetsuit()
	var home_is_lake := tile_map != null and tile_map.is_lake()
	var raw_spawn: Vector2i = res.get("spawn_cell", Vector2i(56, 68)) as Vector2i
	var spawn_c := _find_nearest_walkable_dry_cell(tmap, raw_spawn)
	var acre := IsleTileMapScript.cell_to_acre(spawn_c.x, spawn_c.y)
	var rad_tr := _get_stream_radius()
	var tour_vis := _resolve_visual_season_state()
	var tour_season := String(tour_vis["season_id"])
	var tour_snow := float(tour_vis["snow_cover"])
	var tour_sakura := bool(tour_vis["sakura_tinted"])
	if terrain_chunks != null:
		terrain_chunks.tile_map = tmap
		terrain_chunks.clear_all_chunks()
		terrain_chunks.apply_season_state(tour_season, tour_snow)
		terrain_chunks.sync_grid_data_texture()
		terrain_chunks.set_active_window(acre, rad_tr, true)
	if world_props != null:
		world_props.tile_map = tmap
		world_props.clear_dynamic_props()
		world_props.set_season_state(tour_season, tour_sakura, false)
		_sync_world_props_ambient_flora_state()
		world_props.sync_m6_concert_stage(false, false, null)
		world_props.rebuild_landmarks(onboarding, null, villagers, true, 1 if home_is_lake else 0)
		world_props.sync_npcs(onboarding, null, villagers, null, String(res.get("recruit_vid", "")), true)
		if world_props.has_method("sync_tour_crate_visual"):
			world_props.call("sync_tour_crate_visual", mystery_tour)
		world_props.set_camera_view_acre(acre, rad_tr, true)
	if ui_root != null:
		ui_root.set_active_world_map(tmap, true, String(res.get("island_name", "素材离岛")))
	if player_controller != null:
		player_controller.tile_map = tmap
		player_controller.tile_nav = tnav
	if trees != null:
		trees.tile_map = tmap
	if sea_field != null:
		sea_field.rebuild(tmap, tnav)
	if player_actor != null:
		var wp := tmap.cell_center_world(spawn_c.x, spawn_c.y)
		player_actor.current_anchor_pos = wp
		player_actor.position = wp
		player_actor.apply_driven_motion(wp, Vector2(0.0, -1.0), 0.0, 0.0)
		if camera_rig != null:
			camera_rig.set_outdoor_bounds(Rect2(-64.0, -54.0, 128.0, 114.0))
			camera_rig.snap_immediate(wp)
	if terrain_chunks != null:
		terrain_chunks.reset_predictive_pregen()
	if world_props != null:
		world_props.reset_predictive_tree_prewarm()
	_apply_season_visuals()
	_sync_world_visual_hooks()
	_critter_refresh_acc = 16.5
	if world_props != null:
		world_props.sync_living_critters_and_sky(fishing, bugs, null, player_actor)
	if ui_root != null:
		ui_root.refresh_all_views()
	return res


func return_from_mystery_tour() -> Dictionary:
	if mystery_tour == null or not mystery_tour.is_active:
		return {"ok": false, "reason": "not_on_tour"}
	if swim_state != null:
		if swim_state.is_in_water():
			if player_controller != null:
				player_controller.set_swim_context(null, null, null)
			_sync_m5_shaders(false)
		# Ephemeral tour_loaner_wetsuit_worn ALWAYS cleared on return (NEVER persisted into IsleCloset!)
		swim_state.reset_on_tour_return()
		swim_state.set_active_outdoor_map(tile_map)
	_stand_up_if_seated(true)
	if player_controller != null:
		player_controller.abort_cliff_hop()
		player_controller.cancel_click_walk(true)
	_clear_outdoor_critter_runtime()
	# MV-16: Capture the tour island name BEFORE return_to_main_island() clears the excursion runtime.
	var ret_nm := String(mystery_tour.tour_info.get("name", "素材离岛")).strip_edges()
	if ret_nm.is_empty():
		ret_nm = "素材离岛"
	var ret := mystery_tour.return_to_main_island()
	# G7 Atomic tour_crate flush into Home Warehouse / Mailbox ONLY AFTER verifying main tile_map write_fence == false!
	# Preserves gift_from meta and NEVER records gifted critters in IsleCritterpedia.
	var write_fence_ok := (tile_map != null and not tile_map.write_fence and not mystery_tour.is_active)
	if mystery_tour.get_tour_crate_count() > 0 and session != null and not session.read_only and not session.commit_unknown_locked:
		var crate_res := session.commit_op("system", "flush_tour_crate", func() -> Dictionary:
			return mystery_tour.flush_tour_crate_to_home(home, mailbox, write_fence_ok, db, clock.get_current_day_key() if clock != null else -1)
		)
		ret["tour_crate_flush"] = crate_res
		if bool(crate_res.get("ok", false)) and int(crate_res.get("flushed", 0)) > 0 and ui_root != null:
			var to_wh := int(crate_res.get("to_warehouse", 0))
			var to_mb := int(crate_res.get("to_mailbox", 0))
			var c_msg: String = ("远行木箱已入库 %d 件" % to_wh) if to_mb <= 0 else ("远行木箱已入库 %d 件，另 %d 件寄至信箱" % [to_wh, to_mb])
			ui_root.show_toast(c_msg, 3.0)
	if bool(ret.get("ok", false)):
		var ret_det: Dictionary = {"tour": ret_nm, "event": "return"}
		var ret_parts: Array = ["clover", "starter_uchi"]
		_record_tour_life_event("结束了「%s」远行，回到家园" % ret_nm, ret_det, ret_parts)
	# P1-01: Atomically build houses for any villagers recruited on Mystery Island now that main tile_map is unfenced!
	if villagers != null and not session.read_only:
		var s_res := session.commit_op("system", "settle_tour_recruits", func() -> Dictionary:
			var moved_vids := villagers.settle_pending_sold_plots(tile_map, db, clock.get_current_day_key() if clock != null else -1)
			return {"ok": true, "moved_in": moved_vids}
		)
		var moved_out: Array = s_res.get("moved_in", []) as Array if bool(s_res.get("ok", false)) else []
		if not moved_out.is_empty():
			tile_nav.setup(tile_map)
			ret["settled_recruits"] = moved_out
	var at := tile_map.get_airport_tile()
	var spawn_c := _find_nearest_walkable_dry_cell(tile_map, Vector2i(at.x, at.y - 3))
	var acre := IsleTileMapScript.cell_to_acre(spawn_c.x, spawn_c.y)
	var rad_rt := _get_stream_radius()
	var home_vis := _resolve_visual_season_state()
	var home_season := String(home_vis["season_id"])
	var home_snow := float(home_vis["snow_cover"])
	var home_sakura := bool(home_vis["sakura_tinted"])
	if terrain_chunks != null:
		terrain_chunks.tile_map = tile_map
		terrain_chunks.clear_all_chunks()
		terrain_chunks.apply_season_state(home_season, home_snow)
		terrain_chunks.sync_grid_data_texture()
		terrain_chunks.set_active_window(acre, rad_rt, true)
	if world_props != null:
		world_props.tile_map = tile_map
		world_props.clear_dynamic_props()
		world_props.set_season_state(home_season, home_sakura, false)
		_sync_world_props_ambient_flora_state()
		world_props.rebuild_landmarks(onboarding, town_hall, villagers, false, 1 if tile_map.is_lake() else 0)
		_last_concert_stage_sig = ""
		_sync_main_island_npcs()
		_sync_m6_concert_stage(true)
		world_props.set_camera_view_acre(acre, rad_rt, true)
		world_props.sync_m5_world_effects(diving, designs)
		if world_props.has_method("sync_plaza_easel"):
			world_props.call("sync_plaza_easel", ugc_registry, designs)
		if seasonal_events != null and clock != null:
			world_props.sync_m8_festival_props(seasonal_events.evaluate_active_event(clock, db), seasonal_events, designs, home_season)
	_refresh_fauna_and_water_anchors(acre)
	if ui_root != null:
		ui_root.set_active_world_map(tile_map, false, "")
	if player_controller != null:
		player_controller.tile_map = tile_map
		player_controller.tile_nav = tile_nav
	if trees != null:
		trees.tile_map = tile_map
	if sea_field != null:
		sea_field.rebuild(tile_map, tile_nav)
	if camera_rig != null:
		camera_rig.clear_outdoor_bounds()
	teleport_player_to_cell(spawn_c)
	_apply_season_visuals()
	_sync_world_visual_hooks()
	_critter_refresh_acc = 16.5
	if world_props != null:
		world_props.sync_living_critters_and_sky(fishing, bugs, null, player_actor)
	check_and_apply_day_rollover()
	if ui_root != null:
		ui_root.refresh_all_views()
	return ret


func _sync_fishing_quota_to_critterpedia() -> void:
	if fishing == null or critterpedia == null or fishing.daily_spawn_day_key < 0:
		return
	if critterpedia.daily_fish_spawn_day_key == fishing.daily_spawn_day_key:
		critterpedia.daily_fish_spawn_count = maxi(critterpedia.daily_fish_spawn_count, fishing.daily_spawn_count)
		fishing.daily_spawn_count = critterpedia.daily_fish_spawn_count
	elif fishing.daily_spawn_day_key > critterpedia.daily_fish_spawn_day_key:
		critterpedia.daily_fish_spawn_day_key = fishing.daily_spawn_day_key
		critterpedia.daily_fish_spawn_count = fishing.daily_spawn_count


func depart_to_harbor(manual_player_ui: bool = false) -> Dictionary:
	if is_home_multiplayer():
		return {"ok":false,"reason":"home_session_active"}
	## Public Harbor ("海港") Solo Excursion Departure (Phase 1).
	## Strict Agency Guard: ONLY manual player UI interaction can depart (`manual_player_ui == true`)!
	if not manual_player_ui:
		return {"ok": false, "reason": "manual_player_ui_only"}
	if swim_state != null and swim_state.is_in_water():
		return {"ok": false, "reason": "player_swimming"}
	if mystery_tour != null and mystery_tour.is_active:
		return {"ok": false, "reason": "on_mystery_tour"}
	if is_on_harbor():
		return {"ok": false, "reason": "already_at_harbor"}
	if onboarding != null and onboarding.phase != IsleOnboardingScript.PHASE_ACTIVE:
		return {"ok": false, "reason": "onboarding_incomplete"}
	if (villagers != null and villagers.manager_only and villagers.cabin_pending) or (onboarding != null and onboarding.tent_pending):
		if ui_root != null:
			ui_root.show_toast("先安顿好营地再前往海港吧")
		return {"ok": false, "reason": "day1_setup_pending"}
	if not _harbor_excursion_script().is_harbor_pass_unlocked(nook_stop, pockets, home):
		if ui_root != null:
			ui_root.show_toast("需在印记目录兑换海港航线通行证")
		return {"ok": false, "reason": "harbor_pass_required"}
	if is_interior_active():
		exit_interior()
	# Lazily generate & persist save-bound RSA-2048 Harbor identity (inside existing v8 nook_miles module)
	# and turn off terraforming helmet BEFORE fencing main_tile_map!
	var need_id_commit := harbor_identity != null and not harbor_identity.has_identity()
	var need_helmet_off := terraforming != null and terraforming.helmet_on
	if (need_id_commit or need_helmet_off) and session != null and not session.read_only and not session.commit_unknown_locked:
		session.commit_op("player", "harbor_prepare_depart", func() -> Dictionary:
			if need_id_commit:
				var id_res := harbor_identity.ensure_identity()
				if not bool(id_res.get("ok", false)):
					return id_res
			if need_helmet_off:
				terraforming.force_helmet_off()
			return {"ok": true}
		)
	elif need_id_commit:
		harbor_identity.ensure_identity()
	_deactivate_terraforming_helmet()
	_stand_up_if_seated(true)
	if hero_life != null:
		hero_life.interrupt(self, false)
	if player_controller != null:
		player_controller.abort_cliff_hop()
		player_controller.cancel_click_walk(true)
	if ui_root != null:
		ui_root.close_all_modals()
	_sync_fishing_quota_to_critterpedia()

	var res = harbor_excursion.depart(tile_map, db, nook_stop, pockets, home, manual_player_ui)
	if not bool(res.get("ok", false)):
		return res

	_clear_outdoor_critter_runtime()
	if fishing != null and critterpedia != null and clock != null:
		fishing.sync_daily_quota(clock.get_current_day_key(), critterpedia.daily_fish_spawn_day_key, critterpedia.daily_fish_spawn_count)
	_cancel_live_concert_runtime()
	_last_concert_stage_sig = ""

	var hmap: IsleTileMapScript = harbor_excursion.harbor_map
	var hnav: IsleTileNavScript = harbor_excursion.harbor_nav
	if swim_state != null:
		swim_state.set_active_outdoor_map(hmap)
		swim_state.clear_tour_loaner_wetsuit()
	var raw_spawn: Vector2i = res.get("spawn_cell", _harbor_gen_script().SPAWN_CELL) as Vector2i
	var spawn_c := _find_nearest_walkable_dry_cell(hmap, raw_spawn)
	var acre := IsleTileMapScript.cell_to_acre(spawn_c.x, spawn_c.y)
	var rad_hb := _get_stream_radius()
	var hb_season = harbor_excursion.get_harbor_season_id()
	var hb_snow := 0.85 if hb_season == "winter" else 0.0
	if terrain_chunks != null:
		terrain_chunks.tile_map = hmap
		terrain_chunks.clear_all_chunks()
		terrain_chunks.apply_season_state(hb_season, hb_snow)
		terrain_chunks.sync_grid_data_texture()
		terrain_chunks.set_active_window(acre, rad_hb, true)
	if world_props != null:
		world_props.tile_map = hmap
		world_props.clear_dynamic_props()
		world_props.set_season_state(hb_season, false, false)
		_sync_world_props_ambient_flora_state()
		world_props.sync_m6_concert_stage(false, false, null)
		# Harbor spawns ONLY pilot_haiyan on the twin-berth pier (starter_uchi stays home!)
		world_props.rebuild_landmarks(onboarding, null, null, false, -1)
		world_props.sync_npcs(onboarding, null, null, null, "", false, [])
		world_props.set_camera_view_acre(acre, rad_hb, true)
	_refresh_fauna_and_water_anchors(acre)
	if ui_root != null:
		ui_root.set_active_world_map(hmap, true, String(res.get("island_name", _harbor_gen_script().HARBOR_DISPLAY_NAME)))
	if player_controller != null:
		player_controller.tile_map = hmap
		player_controller.tile_nav = hnav
	if trees != null:
		trees.tile_map = hmap
	if sea_field != null:
		sea_field.rebuild(hmap, hnav)
	if player_actor != null:
		var wp := hmap.cell_center_world(spawn_c.x, spawn_c.y)
		player_actor.current_anchor_pos = wp
		player_actor.position = wp
		player_actor.apply_driven_motion(wp, Vector2(0.0, -1.0), 0.0, 0.0)
		if camera_rig != null:
			camera_rig.set_outdoor_bounds(Rect2(-64.0, -54.0, 128.0, 114.0))
			camera_rig.snap_immediate(wp)
	if terrain_chunks != null:
		terrain_chunks.reset_predictive_pregen()
	if world_props != null:
		world_props.reset_predictive_tree_prewarm()
	_apply_season_visuals()
	_sync_world_visual_hooks()
	_trigger_critter_refresh(true)
	_critter_refresh_acc = 0.0
	if world_props != null:
		world_props.sync_living_critters_and_sky(fishing, bugs, null, player_actor)
	if ui_root != null:
		ui_root.refresh_all_views()
		ui_root.show_toast("已抵达%s" % String(res.get("island_name", _harbor_gen_script().HARBOR_DISPLAY_NAME)), 2.4)
	_start_harbor_multiplayer_session()
	_reset_harbor_phase6_runtime()
	if world_props != null and harbor_excursion != null:
		var init_nye = harbor_excursion.evaluate_harbor_nye_event()
		world_props.sync_harbor_clock_tower(
			harbor_excursion.get_harbor_datetime(),
			bool(init_nye.get("is_nye", false)),
			String(init_nye.get("countdown_text", "00:00:00")),
			String(init_nye.get("phase", "")) == "celebration"
		)
	res["fp_id"] = harbor_identity.fp_id if harbor_identity != null else ""
	return res


func return_from_harbor() -> Dictionary:
	if not is_on_harbor():
		return {"ok": false, "reason": "not_at_harbor"}
	if ui_root != null and ui_root.has_modal_built("camera_mode"):
		ui_root.camera_mode.cancel_pending_auto_capture(false)
	if is_in_harbor_cafe():
		exit_interior()
	if ui_root != null:
		ui_root.close_all_modals()
	if swim_state != null:
		if swim_state.is_in_water():
			if player_controller != null:
				player_controller.set_swim_context(null, null, null)
			_sync_m5_shaders(false)
		swim_state.reset_on_tour_return()
		swim_state.set_active_outdoor_map(tile_map)
	_stand_up_if_seated(true)
	_reset_harbor_phase6_runtime()
	_stop_harbor_multiplayer_session()
	if player_controller != null:
		player_controller.abort_cliff_hop()
		player_controller.cancel_click_walk(true)
	_sync_fishing_quota_to_critterpedia()
	_clear_outdoor_critter_runtime()

	var ret = harbor_excursion.return_to_main_island()
	if bool(ret.get("ok", false)):
		var lsum: Dictionary = ret.get("life_summary", {}) as Dictionary
		_record_harbor_life_event(
			String(lsum.get("summary", "去海港逛了一圈平安返航")),
			lsum.get("details", {}) as Dictionary
		)
	if fishing != null and critterpedia != null and clock != null:
		fishing.sync_daily_quota(clock.get_current_day_key(), critterpedia.daily_fish_spawn_day_key, critterpedia.daily_fish_spawn_count)

	var at := tile_map.get_airport_tile()
	var spawn_c := _find_nearest_walkable_dry_cell(tile_map, Vector2i(at.x, at.y - 3))
	var acre := IsleTileMapScript.cell_to_acre(spawn_c.x, spawn_c.y)
	var rad_rt := _get_stream_radius()
	var home_vis := _resolve_visual_season_state()
	var home_season := String(home_vis["season_id"])
	var home_snow := float(home_vis["snow_cover"])
	var home_sakura := bool(home_vis["sakura_tinted"])
	if terrain_chunks != null:
		terrain_chunks.tile_map = tile_map
		terrain_chunks.clear_all_chunks()
		terrain_chunks.apply_season_state(home_season, home_snow)
		terrain_chunks.sync_grid_data_texture()
		terrain_chunks.set_active_window(acre, rad_rt, true)
	if world_props != null:
		world_props.tile_map = tile_map
		world_props.clear_dynamic_props()
		world_props.set_season_state(home_season, home_sakura, false)
		_sync_world_props_ambient_flora_state()
		world_props.rebuild_landmarks(onboarding, town_hall, villagers, false, 1 if tile_map.is_lake() else 0)
		_last_concert_stage_sig = ""
		_sync_main_island_npcs()
		_sync_m6_concert_stage(true)
		world_props.set_camera_view_acre(acre, rad_rt, true)
		world_props.sync_m5_world_effects(diving, designs)
		if world_props.has_method("sync_plaza_easel"):
			world_props.call("sync_plaza_easel", ugc_registry, designs)
		if seasonal_events != null and clock != null:
			world_props.sync_m8_festival_props(seasonal_events.evaluate_active_event(clock, db), seasonal_events, designs, home_season)
	_refresh_fauna_and_water_anchors(acre)
	if ui_root != null:
		ui_root.set_active_world_map(tile_map, false, "")
	if player_controller != null:
		player_controller.tile_map = tile_map
		player_controller.tile_nav = tile_nav
	if trees != null:
		trees.tile_map = tile_map
	if sea_field != null:
		sea_field.rebuild(tile_map, tile_nav)
	if camera_rig != null:
		camera_rig.clear_outdoor_bounds()
	teleport_player_to_cell(spawn_c)
	_apply_season_visuals()
	_sync_world_visual_hooks()
	_critter_refresh_acc = 16.5
	if world_props != null:
		world_props.sync_living_critters_and_sky(fishing, bugs, null, player_actor)
	var ro_res := check_and_apply_day_rollover()
	ret["day_rollover"] = ro_res
	if ui_root != null:
		ui_root.refresh_all_views()
		ui_root.show_toast("已平安返航回家", 2.2)
	return ret


# ==============================================================================
# Public Harbor Wave 2-B Multiplayer Coordinator & W2-A Duck-Typed Contract
# ==============================================================================
func _connect_harbor_net_signals() -> void:
	if _harbor_net == null or _harbor_net_signals_connected:
		return
	_harbor_net_signals_connected = true
	var harbor_net := _harbor_net
	harbor_net.live_profile_provider = Callable(self, "_build_harbor_live_pose_ctx")
	harbor_net.state_changed.connect(_on_harbor_net_state_changed)
	harbor_net.room_capacity_changed.connect(func(cap: int, _soft_cap: int) -> void:
		if _harbor_peers != null:
			harbor_peers.set_room_capacity(cap)
	)
	harbor_net.photo_countdown_received.connect(_on_harbor_photo_countdown_received)
	harbor_net.channels_loaded.connect(func(ch_list: Array) -> void:
		if ui_root != null and ui_root.harbor_overlay != null:
			ui_root.harbor_overlay.update_channels_list(ch_list)
	)
	harbor_net.welcome_received.connect(_on_harbor_welcome)
	harbor_net.peer_joined.connect(func(peer: Dictionary) -> void:
		if _harbor_peers != null:
			harbor_peers.add_or_update_peer(peer)
		_sync_harbor_overlay_route()
	)
	harbor_net.peer_resumed.connect(func(peer: Dictionary) -> void:
		if _harbor_peers != null:
			harbor_peers.add_or_update_peer(peer)
		_sync_harbor_overlay_route()
	)
	harbor_net.peer_grace.connect(func(fp_id: String, until_ms: int) -> void:
		if _harbor_peers != null:
			harbor_peers.mark_peer_grace(fp_id, until_ms)
	)
	harbor_net.peer_left.connect(func(fp_id: String, rem_furn: Array, rem_drops: Array) -> void:
		if _harbor_peers != null:
			harbor_peers.remove_peer(fp_id)
		if _harbor_shared_items != null:
			harbor_shared_items.on_peer_left_cleanup(rem_furn, rem_drops)
		_sync_harbor_overlay_route()
	)
	harbor_net.peer_move.connect(func(msg: Dictionary) -> void:
		if _harbor_peers != null:
			harbor_peers.apply_peer_move(msg)
	)
	harbor_net.peer_state.connect(func(msg: Dictionary) -> void:
		if _harbor_peers != null:
			harbor_peers.apply_peer_state(msg)
	)
	harbor_net.state_ack.connect(_on_harbor_state_ack)
	harbor_net.peer_fish.connect(func(msg: Dictionary) -> void:
		if _harbor_peers != null:
			harbor_peers.apply_peer_fish(msg)
	)
	harbor_net.chat_received.connect(_on_harbor_chat_received)
	harbor_net.murmur_received.connect(func(msg: Dictionary) -> void:
		if _harbor_peers != null:
			harbor_peers.apply_peer_murmur(msg)
	)
	harbor_net.furn_placed.connect(func(furn: Dictionary) -> void:
		if _harbor_shared_items != null:
			harbor_shared_items.on_furn_placed(furn)
	)
	harbor_net.furn_stowed.connect(func(uid: String, owner_fp: String) -> void:
		if _harbor_shared_items != null:
			harbor_shared_items.on_furn_stowed(uid, owner_fp)
	)
	harbor_net.drop_spawned.connect(func(drop: Dictionary) -> void:
		if _harbor_shared_items != null:
			harbor_shared_items.on_drop_spawned(drop)
			if is_home_multiplayer() and drop.get("owner_fp") == harbor_identity.fp_id:
				home_visit.facts["送礼"] = true
	)
	harbor_net.drop_claimed.connect(func(msg: Dictionary) -> void:
		if _harbor_shared_items != null:
			harbor_shared_items.on_drop_claimed(msg)
	)
	harbor_net.bye_acked.connect(_on_harbor_bye_acked)
	harbor_net.server_error.connect(func(msg: Dictionary) -> void:
		_on_harbor_server_error(msg)
		if _harbor_shared_items != null:
			harbor_shared_items.on_server_error(msg)
	)
	harbor_net.blob_ready.connect(func(bhash: String, data: Dictionary) -> void:
		if _harbor_peers != null:
			harbor_peers.on_blob_ready(bhash, data)
		if _harbor_shared_items != null:
			harbor_shared_items.on_blob_ready(bhash, data)
		_on_harbor_table_blob_ready(bhash, data)
	)
	harbor_net.blob_failed.connect(func(bhash: String, reason: String) -> void:
		if _harbor_shared_items != null:
			harbor_shared_items.on_blob_failed(bhash, reason)
	)
	harbor_net.tables_snapshot_received.connect(_on_harbor_tables_snapshot)
	harbor_net.table_opened_received.connect(_on_harbor_table_opened_or_updated)
	harbor_net.table_updated_received.connect(_on_harbor_table_opened_or_updated)
	harbor_net.table_closed_received.connect(_on_harbor_table_closed)
	harbor_net.table_view_received.connect(_on_harbor_table_view_received)
	harbor_net.table_action_ack_received.connect(_on_harbor_table_action_ack)
	harbor_net.table_left_received.connect(_on_harbor_table_left)
	harbor_net.table_invited_received.connect(_on_harbor_table_invited)
	harbor_net.table_list_received.connect(func(msg: Dictionary) -> void:
		if msg.get("tables") is Array:
			_on_harbor_tables_snapshot(msg["tables"] as Array)
	)


func _build_harbor_live_pose_ctx() -> Dictionary:
	var z_id := multiplayer_zone()
	var in_cf := z_id != "outdoors"
	var cx_v := 0.0
	var cz_v := 4.35
	if in_cf:
		if player_actor != null and is_instance_valid(player_actor):
			cx_v = player_actor.current_anchor_pos.x
			cz_v = player_actor.current_anchor_pos.z
	else:
		var gc = _harbor_peers_script().world_to_grid(player_actor.current_anchor_pos) if (player_actor != null and is_instance_valid(player_actor)) else Vector2(56.0, 73.0)
		cx_v = gc.x
		cz_v = gc.y
	return {"zone": z_id, "cx": cx_v, "cz": cz_v}


func _build_harbor_self_profile() -> Dictionary:
	var p_nm := onboarding.player_name.strip_edges() if (onboarding != null and not onboarding.player_name.strip_edges().is_empty()) else "麦麦"
	var h_nm := onboarding.island_name.strip_edges() if (onboarding != null and not onboarding.island_name.strip_edges().is_empty()) else "麦谷"
	var title_s := ""
	if nook_miles != null and nook_miles.has_method("get_full_title"):
		title_s = String(nook_miles.call("get_full_title"))
	elif onboarding != null and onboarding.has_method("get_full_title"):
		title_s = String(onboarding.call("get_full_title"))
	var is_lk := tile_map != null and tile_map.is_lake()
	var pb_dict: Dictionary = {}
	if player_actor != null and is_instance_valid(player_actor) and player_actor.voxel_book != null and player_actor.voxel_book.has_method("to_voxel_dict"):
		pb_dict = player_actor.voxel_book.call("to_voxel_dict", false) as Dictionary
	var z_id := multiplayer_zone()
	var in_cf := z_id != "outdoors"
	var cx_v := 0.0
	var cz_v := 4.35
	if in_cf:
		if player_actor != null:
			cx_v = player_actor.current_anchor_pos.x
			cz_v = player_actor.current_anchor_pos.z
	else:
		var gc = _harbor_peers_script().world_to_grid(player_actor.current_anchor_pos) if player_actor != null else Vector2(56.0, 73.0)
		cx_v = gc.x
		cz_v = gc.y
	return {
		"name": p_nm,
		"home": h_nm,
		"title": title_s,
		"is_lake": is_lk,
		"paint_book_dict": pb_dict,
		"profile": {},
		"zone": z_id,
		"cx": cx_v,
		"cz": cz_v,
	}


func _sync_harbor_self_appearance() -> void:
	if not is_multiplayer_active() or harbor_net == null or player_actor == null or not is_instance_valid(player_actor):
		return
	if player_actor.voxel_book != null and player_actor.voxel_book.has_method("to_voxel_dict"):
		var pb_dict: Dictionary = player_actor.voxel_book.call("to_voxel_dict", false) as Dictionary
		if not pb_dict.is_empty():
			harbor_net.refresh_self_appearance(pb_dict)


func _reset_gateway_harbor_session() -> void:
	_harbor_speech_gen = 0
	if _resident_gateway != null and _resident_gateway.has_method("reset_harbor_session"):
		_resident_gateway.call("reset_harbor_session")


func _sync_harbor_local_move(dst_override: Vector3 = Vector3.INF, include_waypoints: bool = true) -> void:
	if not is_multiplayer_active() or harbor_net == null or player_actor == null or not is_instance_valid(player_actor):
		return
	var cur_p := player_actor.current_anchor_pos
	var tgt_p := dst_override if dst_override.is_finite() else cur_p
	if multiplayer_zone() != "outdoors":
		var wire_in: Array = []
		if include_waypoints and player_controller != null and player_controller.has_method("get_nav_waypoints"):
			var raw_in: Array[Vector3] = player_controller.get_nav_waypoints()
			for wp_in in raw_in:
				wire_in.append([wp_in.x, wp_in.z])
		harbor_net.send_move(cur_p.x, cur_p.z, tgt_p.x, tgt_p.z, wire_in, multiplayer_zone())
		_harbor_move_sync_acc = 0.0
		return
	var cur_g = _harbor_peers_script().world_to_grid(cur_p)
	var dst_g = _harbor_peers_script().world_to_grid(tgt_p)
	var wire_wps: Array = []
	if include_waypoints and player_controller != null and player_controller.has_method("get_nav_waypoints"):
		var raw_path: Array[Vector3] = player_controller.get_nav_waypoints()
		for wp_v in raw_path:
			var wg = _harbor_peers_script().world_to_grid(wp_v)
			wire_wps.append([wg.x, wg.y])
	harbor_net.send_move(cur_g.x, cur_g.y, dst_g.x, dst_g.y, wire_wps, "outdoors")
	_harbor_move_sync_acc = 0.0


func _tick_harbor_local_move_sync(delta: float) -> void:
	if harbor_net == null or player_actor == null or not is_instance_valid(player_actor) or not harbor_net.is_connected_online():
		return
	# Never emit drift `move` frames while seated, hopping onto a seat, or standing on the Harbor photo stage (would auto-clear server seat_uid!)
	if _indoor_seated or _outdoor_seated or _harbor_on_photo_stage or player_actor.is_seated_or_seating():
		_harbor_was_moving = false
		_harbor_move_sync_acc = 0.0
		return
	var moving_now := player_controller != null and player_controller.is_moving()
	_harbor_move_sync_acc += delta
	var just_stopped := _harbor_was_moving and not moving_now
	_harbor_was_moving = moving_now
	if multiplayer_zone() != "outdoors":
		var cur_in := player_actor.current_anchor_pos
		var drift_in := Vector2(cur_in.x - harbor_net.last_sent_cx, cur_in.z - harbor_net.last_sent_cz).length()
		if (just_stopped and drift_in >= 0.35) or (drift_in >= 1.2 and _harbor_move_sync_acc >= 0.25):
			_sync_harbor_local_move(cur_in, false)
		return
	var cur_g = _harbor_peers_script().world_to_grid(player_actor.current_anchor_pos)
	var drift := Vector2(cur_g.x - harbor_net.last_sent_cx, cur_g.y - harbor_net.last_sent_cz).length()
	if (just_stopped and drift >= 0.35) or (drift >= 1.8 and _harbor_move_sync_acc >= 0.25):
		_sync_harbor_local_move(player_actor.current_anchor_pos, false)


func _start_harbor_multiplayer_session() -> void:
	var cat_live: ValleyCatalog = game.get("catalog") as ValleyCatalog if game != null else (world_props.catalog if world_props != null else null)
	var hp_s := _ensure_harbor_peers()
	if hp_s != null:
		hp_s.catalog = cat_live
		hp_s.harbor_identity = harbor_identity
		hp_s.ensure_peers_root(world_props)
		hp_s.clear_all_peers()
	var hs_s := _ensure_harbor_shared_items()
	if hs_s != null:
		hs_s.catalog = cat_live
		hs_s.harbor_identity = harbor_identity
		hs_s.ensure_drops_root(world_props)
		hs_s.clear_runtime_scene(true)
	_harbor_active_seat_uid = ""
	_harbor_seat_pending_ack = false
	_harbor_suppress_held_sync = false
	_harbor_last_sync_umbrella = ""
	_harbor_last_sync_tool = ""
	_harbor_was_moving = false
	_harbor_move_sync_acc = 0.0
	_harbor_last_net_state = "offline"
	_reset_gateway_harbor_session()
	if ui_root != null and ui_root.harbor_overlay != null:
		ui_root.harbor_overlay.set_harbor_active(true)
	var hn_s := _ensure_harbor_net()
	if hn_s != null:
		hn_s.harbor_identity = harbor_identity
		if not is_home_multiplayer():
			hn_s.connect_harbor(_build_harbor_self_profile(), "auto")
	_sync_harbor_overlay_route()
	_sync_harbor_cafe_outdoor_presence()


func _stop_harbor_multiplayer_session() -> void:
	_harbor_active_seat_uid = ""
	_harbor_seat_pending_ack = false
	_harbor_suppress_held_sync = false
	_harbor_last_sync_umbrella = ""
	_harbor_last_sync_tool = ""
	_harbor_was_moving = false
	_harbor_move_sync_acc = 0.0
	_harbor_last_net_state = "offline"
	_reset_gateway_harbor_session()
	if _harbor_net != null:
		_harbor_net.finish_room_after_gifts()
	if _harbor_peers != null:
		harbor_peers.clear_all_peers()
	if _harbor_shared_items != null:
		harbor_shared_items.clear_runtime_scene(true)
		harbor_shared_items.reconcile_harbor_escrow(true)
	if ui_root != null and ui_root.harbor_overlay != null:
		ui_root.harbor_overlay.set_harbor_active(false)


func switch_harbor_route(mode: String, channel_id: int = 0, passcode: String = "") -> Dictionary:
	if not is_on_harbor() or harbor_net == null:
		return {"ok": false, "reason": "not_at_harbor"}
	if ui_root != null and ui_root.has_modal_built("camera_mode"):
		ui_root.camera_mode.cancel_pending_auto_capture(false)
	if is_in_harbor_cafe():
		exit_interior()
	_stand_up_if_seated(true)
	_reset_gateway_harbor_session()
	if _harbor_peers != null:
		harbor_peers.clear_all_peers()
	var was_online = harbor_net.is_connected_online()
	if not was_online and harbor_shared_items != null:
		# Offline stroll -> no server bye_ack; reconcile local escrow immediately before switching
		harbor_shared_items.clear_runtime_scene(false)
		harbor_shared_items.reconcile_harbor_escrow(true)
	# When online, defer escrow reconciliation until `_on_harbor_bye_acked(msg)` arrives (strictly using `returned_drop_ids`!)
	var res = harbor_net.switch_room(mode, channel_id, passcode, _build_harbor_self_profile())
	_sync_harbor_overlay_route()
	return res


func _on_harbor_bye_acked(msg: Dictionary) -> void:
	if harbor_net.current_room_id.begins_with("home-"):
		harbor_shared_items.reconcile_against_bye_ack(msg)
		for receipt in msg.get("gift_receipts",[]):
			harbor_shared_items.on_drop_claimed(receipt)
		return
	if not is_on_harbor():
		if harbor_shared_items != null and msg.has("returned_drop_ids"):
			harbor_shared_items.reconcile_against_bye_ack(msg)
		return
	if _harbor_shared_items != null:
		harbor_shared_items.reconcile_against_bye_ack(msg)
		harbor_shared_items.clear_runtime_scene(false)
	if _harbor_peers != null:
		harbor_peers.clear_all_peers()
	_sync_harbor_overlay_route()


func _on_harbor_net_state_changed(new_state: String, _label: String) -> void:
	var prev_state := _harbor_last_net_state
	_harbor_last_net_state = new_state
	# P0-2: Dropping from online/reconnecting back to offline (e.g. >50s grace_timeout) MUST clean peers/scene & reconcile escrow!
	if is_on_harbor() and new_state == _harbor_net_script().STATE_OFFLINE and prev_state != _harbor_net_script().STATE_OFFLINE:
		if (_outdoor_seated or _indoor_seated or _harbor_on_photo_stage) and not _harbor_active_seat_uid.is_empty():
			_harbor_active_seat_uid = ""
			_harbor_seat_pending_ack = false
			_stand_up_if_seated(false)
		_clear_harbor_photo_countdown()
		if _harbor_peers != null:
			harbor_peers.clear_all_peers()
		if _harbor_shared_items != null:
			harbor_shared_items.clear_runtime_scene(false)
			harbor_shared_items.reconcile_harbor_escrow(true)
		_sync_harbor_cafe_outdoor_presence()
	_sync_harbor_overlay_route()


func _sync_harbor_overlay_route() -> void:
	if ui_root == null or ui_root.harbor_overlay == null:
		return
	var peer_n = harbor_peers.get_peer_count() if harbor_peers != null else 0
	var st = harbor_net.net_state if harbor_net != null else "offline"
	var lbl = harbor_net.display_label if harbor_net != null else "单人漫步"
	var priv = harbor_net.is_private_room if harbor_net != null else false
	var ch = harbor_net.current_channel_id if harbor_net != null else 0
	var code = harbor_net.current_passcode if harbor_net != null else ""
	var cap_v = harbor_net.room_cap if harbor_net != null else 24
	ui_root.harbor_overlay.home_visit = home_visit if is_home_multiplayer() else null
	if is_home_multiplayer() and harbor_peers.has_peer("starter_uchi"):
		peer_n -= 1
	ui_root.harbor_overlay.update_route_status(st, lbl, priv, ch, code, 1 + peer_n, cap_v)


func _on_harbor_welcome(msg: Dictionary) -> void:
	if not is_multiplayer_active():
		return
	if harbor_peers != null and harbor_net != null:
		harbor_peers.set_room_capacity(harbor_net.room_cap)
	var resumed := bool(msg.get("resumed", false))
	_harbor_seat_pending_ack = false
	var self_st_v: Variant = msg.get("self_state", null)
	var ssd: Dictionary = (self_st_v as Dictionary) if (self_st_v is Dictionary) else {}
	var srv_zone = _harbor_net_script().normalize_zone(String(ssd.get("zone", "outdoors")))
	var local_zone := multiplayer_zone()
	var zone_mismatch = (srv_zone != local_zone)
	var locally_seated := _outdoor_seated or _indoor_seated or _harbor_on_photo_stage or (player_actor != null and player_actor.is_seated_or_seating())

	if zone_mismatch:
		# P1-2 Case 1: Hero crossed cafe door while disconnected/reconnecting, or non-resumed reconnect while in cafe_shop
		if locally_seated or not _harbor_active_seat_uid.is_empty():
			_harbor_active_seat_uid = ""
			_stand_up_if_seated(false)
	elif not resumed:
		if locally_seated or not _harbor_active_seat_uid.is_empty():
			_harbor_active_seat_uid = ""
			_stand_up_if_seated(false)
	else:
		# P1-2 Case 2: srv_zone == local_zone and resumed == true -> reconcile stolen/cleared seat!
		var srv_seat := String(ssd.get("seat_uid", "")).strip_edges()
		if srv_seat.is_empty():
			if locally_seated or not _harbor_active_seat_uid.is_empty():
				_harbor_active_seat_uid = ""
				_stand_up_if_seated(false)
		elif srv_zone == "cafe" and is_in_harbor_cafe() and interior_stage != null:
			if srv_seat.begins_with("cafe:"):
				if _indoor_seated and _harbor_active_seat_uid == srv_seat and player_actor != null and player_actor.is_seated_or_seating():
					pass
				else:
					var sparts := srv_seat.split(":")
					if sparts.size() >= 3:
						var f_ent = interior_stage.get_furniture_entry(sparts[1])
						if not f_ent.is_empty():
							var sl_i := int(sparts[2]) if sparts[2].is_valid_int() else 0
							var s_res := _indoor_seat(f_ent, f_ent.get("world_pos", Vector3.ZERO), sl_i)
							if not s_res.is_empty():
								_harbor_active_seat_uid = ""
								_harbor_suppress_held_sync = true
								_take_seat(s_res, true, true)
								_harbor_suppress_held_sync = false
								_harbor_active_seat_uid = srv_seat
		elif srv_zone == "outdoors" and not srv_seat.is_empty() and srv_seat != _harbor_active_seat_uid:
			if srv_seat.begins_with("stage:"):
				var st_slot = _harbor_gen_script().resolve_photo_stage_slot(srv_seat)
				if not st_slot.is_empty():
					enter_harbor_photo_stage(st_slot, false)
			else:
				_harbor_active_seat_uid = srv_seat

	var peers_arr: Array = msg.get("peers", []) as Array if (msg.get("peers") is Array) else []
	var furn_arr: Array = msg.get("placed_furniture", []) as Array if (msg.get("placed_furniture") is Array) else []
	var drops_arr: Array = msg.get("ground_drops", []) as Array if (msg.get("ground_drops") is Array) else []
	# P0-2: Clear stale runtime scene BEFORE syncing fresh welcome snapshot, sync placed furniture BEFORE peers so seated peers resolve frame-1 seats, then reconcile escrow!
	if _harbor_shared_items != null:
		harbor_shared_items.clear_runtime_scene(false,true)
		harbor_shared_items.sync_initial_placed_furniture(furn_arr)
		harbor_shared_items.sync_initial_ground_drops(drops_arr)
	if _harbor_peers != null:
		if multiplayer_zone() != "outdoors" and interior_stage != null:
			harbor_peers.ensure_indoor_peers_root(interior_stage)
		harbor_peers.sync_initial_peers(peers_arr)
	if _harbor_shared_items != null:
		var receipts: Array = msg.get("gift_receipts", []) if msg.get("gift_receipts") is Array else []
		harbor_shared_items.reconcile_against_welcome(resumed, furn_arr, drops_arr, receipts)
		for receipt in receipts:
			if receipt is Dictionary and not String(receipt.get("drop_uid", "")).is_empty():
				harbor_shared_items.on_drop_claimed(receipt)
	if zone_mismatch and harbor_net != null:
		var live_pose := _build_harbor_live_pose_ctx()
		var live_x := float(live_pose.get("cx", 0.0 if local_zone == "cafe" else 56.0))
		var live_z := float(live_pose.get("cz", 4.35 if local_zone == "cafe" else 73.0))
		if player_actor != null and is_instance_valid(player_actor):
			_sync_harbor_local_move(player_actor.current_anchor_pos, false)
		else:
			harbor_net.send_move(live_x, live_z, live_x, live_z, [], local_zone)
		var umb_push := "" if local_zone == "cafe" else _harbor_last_sync_umbrella
		harbor_net.send_state({"zone": local_zone, "cx": live_x, "cz": live_z, "seat_uid": "", "umbrella_id": umb_push})
	_sync_harbor_overlay_route()
	_sync_harbor_cafe_outdoor_presence()
	_apply_season_visuals()
	_sync_harbor_held_state()


func _on_harbor_state_ack(msg: Dictionary) -> void:
	if is_visiting_home() and msg.get("forced_exit",false):
		home_visit._eject_private()
		teleport_player_to_cell(_find_nearest_walkable_dry_cell(tile_map,Vector2i(roundi(msg.cx),roundi(msg.cz))))
		_sync_harbor_local_move()
		return
	if not is_multiplayer_active():
		return
	var locally_seated := _outdoor_seated or _indoor_seated or _harbor_on_photo_stage or (player_actor != null and player_actor.is_seated_or_seating())
	if locally_seated and not _harbor_active_seat_uid.is_empty() and msg.has("seat_uid"):
		var ack_seat := String(msg.get("seat_uid", ""))
		if ack_seat == _harbor_active_seat_uid:
			_harbor_seat_pending_ack = false
		elif not _harbor_seat_pending_ack:
			_harbor_active_seat_uid = ""
			_stand_up_if_seated(false)


func _on_harbor_seat_rejected() -> void:
	## P1-4 / P2-8: Server rejected optimistic seat claim (`seat_occupied` / `invalid_seat_zone` / `rate_limited`) -> stand local hero up smoothly (outdoors & indoors).
	_harbor_seat_pending_ack = false
	var locally_seated := _outdoor_seated or _indoor_seated or _harbor_on_photo_stage or (player_actor != null and player_actor.is_seated_or_seating())
	if locally_seated and not _harbor_active_seat_uid.is_empty():
		_harbor_active_seat_uid = ""
		_stand_up_if_seated(false)


func _on_harbor_furniture_removed(furn_uid: String) -> void:
	if _outdoor_seated and _harbor_active_seat_uid.begins_with("furn:%s:" % furn_uid):
		_harbor_active_seat_uid = ""
		_harbor_seat_pending_ack = false
		_stand_up_if_seated(false)
	if _harbor_peers != null:
		harbor_peers.stand_up_peers_on_furniture(furn_uid)


# ==============================================================================
# Public Harbor Phase 6: Photo Stage, NYE Clock Tower, Fireworks & Sync Shutter
# ==============================================================================
func is_on_harbor_photo_stage() -> bool:
	return is_on_harbor() and (not is_in_harbor_cafe()) and _harbor_on_photo_stage and _harbor_active_seat_uid.begins_with("stage:")


func _clear_harbor_photo_countdown() -> void:
	_harbor_photo_cd_active = false
	_harbor_photo_cd_cue_id = ""
	_harbor_photo_cd_from_name = ""
	_harbor_photo_cd_remaining_s = 0.0
	_harbor_photo_cd_last_tick_num = -1
	_harbor_photo_cd_pose_fired = false
	if ui_root != null:
		if ui_root.harbor_overlay != null:
			ui_root.harbor_overlay.update_photo_countdown(false, 3, "")
		if ui_root.has_modal_built("camera_mode"):
			ui_root.camera_mode.set_harbor_photo_countdown(false, 3, "")


const HARBOR_PHOTO_CUE_COOLDOWN_SEC: float = 8.0


func _on_harbor_server_error(msg: Dictionary) -> void:
	if not is_multiplayer_active():
		return
	var code := String(msg.get("code", "")).strip_edges()
	var action := String(msg.get("action", "")).strip_edges()
	var sync_photo_ui := false
	if code == "photo_cue_cooldown":
		var retry_ms := maxi(0, int(msg.get("retry_after_ms", 0)))
		var retry_s := clampf(float(retry_ms) / 1000.0, 0.5, 30.0) if retry_ms > 0 else HARBOR_PHOTO_CUE_COOLDOWN_SEC
		_harbor_photo_cue_cooldown_s = retry_s
		sync_photo_ui = true
		if ui_root != null:
			ui_root.show_toast("合影倒计时冷却中，请 %d 秒后再试" % maxi(1, int(ceilf(retry_s))))
	elif code == "not_on_photo_stage":
		_harbor_photo_cue_cooldown_s = 0.0
		sync_photo_ui = true
		if ui_root != null:
			ui_root.show_toast("请先站上合影台再发起 3-2-1 合影")
	elif code == "rate_limited" and action == "photo_cue":
		var rl_ms := maxi(0, int(msg.get("retry_after_ms", 0)))
		_harbor_photo_cue_cooldown_s = clampf(float(rl_ms) / 1000.0, 0.0, 30.0) if rl_ms > 0 else 0.0
		sync_photo_ui = true
		if ui_root != null:
			ui_root.show_toast("操作太快啦，请稍后再发起合影")
	else:
		var tt_err_msg := ""
		match code:
			"remix_parent_not_found":
				tt_err_msg = "二创作品缺少原作档案，暂无法在海港开桌，请重新保存或检查原作后再试"
			"invalid_remix_lineage":
				tt_err_msg = "二创署名或共享许可核验未通过，暂无法在海港开桌"
			"table_limit_reached", "host_table_limit_reached":
				tt_err_msg = "当前海港桌游席位已满，请稍后再开新桌"
			"already_in_table":
				tt_err_msg = "你当前已在另一张桌局中，请先离席后再开新桌或入座"
			"invalid_box", "invalid_manifest", "invalid_box_id", "invalid_box_version", "game_not_found":
				tt_err_msg = "这份桌游盒内容有误，暂无法在海港开桌"
			"missing_blob", "manifest_not_found", "bundle_not_found", "blob_read_failed", "bundle_hash_mismatch", "invalid_bundle", "invalid_bundle_hashes":
				tt_err_msg = "桌游盒素材尚未同步完成，请稍后重试开桌"
			"table_not_found":
				tt_err_msg = "这张桌局已结束或不存在"
			"table_full":
				tt_err_msg = "这张桌局已满座，可以试试围观"
			"not_host", "not_table_host":
				tt_err_msg = "仅房主可以开始对局"
			"not_enough_players":
				tt_err_msg = "入座旅人还不够，先邀请同伴再开始对局吧"
		if not tt_err_msg.is_empty() and ui_root != null:
			ui_root.show_toast(tt_err_msg)
			if ui_root.is_tabletop_modal_open() and ui_root.tabletop_modal != null and ui_root.tabletop_modal.has_method("set_status_message"):
				ui_root.tabletop_modal.call("set_status_message", tt_err_msg)
	if sync_photo_ui and ui_root != null:
		var outdoors_now := is_on_harbor() and not is_in_harbor_cafe()
		if ui_root.harbor_overlay != null:
			ui_root.harbor_overlay.update_photo_stage_state(is_on_harbor_photo_stage(), _harbor_photo_cue_cooldown_s)
		if ui_root.has_modal_built("camera_mode"):
			ui_root.camera_mode.set_harbor_photo_context(outdoors_now, is_on_harbor_photo_stage(), _harbor_photo_cue_cooldown_s)


func _reset_harbor_phase6_runtime() -> void:
	if ui_root != null and ui_root.has_modal_built("camera_mode"):
		ui_root.camera_mode.cancel_pending_auto_capture(false)
	_harbor_on_photo_stage = false
	_harbor_stage_stand_pos = Vector3.ZERO
	_harbor_nye_prev_local_sec = harbor_excursion.get_harbor_local_sec() if (harbor_excursion != null and is_on_harbor()) else -1
	_harbor_nye_auto_captured_year = -1
	_harbor_nye_chime_year = -1
	_harbor_photo_cue_cooldown_s = 0.0
	_harbor_last_auto_photo_info.clear()
	_clear_harbor_photo_countdown()
	if player_actor != null and is_instance_valid(player_actor) and player_actor.occupied_socket_uid.begins_with("stage:"):
		player_actor.occupied_socket_uid = ""
	if ui_root != null:
		if ui_root.harbor_overlay != null:
			ui_root.harbor_overlay.update_photo_stage_state(false, 0.0)
		if ui_root.has_modal_built("camera_mode"):
			ui_root.camera_mode.set_harbor_photo_context(is_on_harbor() and not is_in_harbor_cafe(), false, 0.0)


func _is_harbor_stage_slot_occupied(seat_uid: String) -> bool:
	return harbor_peers != null and harbor_peers.is_seat_occupied_by_peer(seat_uid)


func enter_harbor_photo_stage(slot_info: Dictionary, send_net: bool = true) -> bool:
	if not is_on_harbor() or is_in_harbor_cafe() or player_actor == null or slot_info.is_empty():
		return false
	var uid := String(slot_info.get("seat_uid", "")).strip_edges()
	if not _harbor_gen_script().is_photo_stage_seat_uid(uid):
		return false
	var wp: Vector3 = slot_info.get("world_pos", Vector3.ZERO) as Vector3
	var prev_pos := player_actor.current_anchor_pos
	_stand_up_if_seated(true)
	if player_controller != null:
		player_controller.cancel_click_walk(true)
		if player_controller.motor != null:
			player_controller.motor.reset()
	var amap := _active_outdoor_map()
	var approach_pos: Vector3 = slot_info.get("approach_pos", Vector3.INF) as Vector3
	var stand_floor := prev_pos
	if amap != null:
		var prev_c := IsleTileMapScript.world_to_cell(prev_pos.x, prev_pos.z)
		var dist_to_front := Vector2(prev_pos.x - approach_pos.x, prev_pos.z - approach_pos.z).length() if approach_pos.is_finite() else Vector2(prev_pos.x - wp.x, prev_pos.z - wp.z).length()
		var unsafe_prev := (
			not amap.in_bounds(prev_c.x, prev_c.y)
			or not amap.get_walkable_land(prev_c.x, prev_c.y)
			or prev_c.y < 58
			or prev_c.y > 59
			or dist_to_front > 3.5
		)
		if unsafe_prev:
			if approach_pos.is_finite():
				var ac := IsleTileMapScript.world_to_cell(approach_pos.x, approach_pos.z)
				if amap.in_bounds(ac.x, ac.y) and amap.get_walkable_land(ac.x, ac.y):
					stand_floor = Vector3(approach_pos.x, float(amap.world_surface_y(approach_pos.x, approach_pos.z)), approach_pos.z)
				else:
					var app_c2 := _find_nearest_walkable_dry_cell(amap, Vector2i(clampi(ac.x, 51, 61), 58), 4)
					stand_floor = amap.cell_center_world(app_c2.x, app_c2.y)
			else:
				var app_cx := clampi(int(roundf((wp.x - IsleTileMapScript.ORIGIN_X) / IsleTileMapScript.TILE_SIZE_M)), 51, 61)
				var app_c := _find_nearest_walkable_dry_cell(amap, Vector2i(app_cx, 58), 4)
				stand_floor = amap.cell_center_world(app_c.x, app_c.y)
	_harbor_stage_stand_pos = stand_floor
	_harbor_on_photo_stage = true
	_harbor_active_seat_uid = uid
	_harbor_seat_pending_ack = send_net and harbor_net != null and harbor_net.is_connected_online()
	if player_actor.is_seated_or_seating():
		player_actor.stand_up_to(wp, true)
	if player_actor.active_activity_posture == "sitting":
		player_actor.clear_activity_posture()
	player_actor.begin_driven_control()
	player_actor.occupied_socket_uid = uid
	player_actor.current_anchor_pos = wp
	player_actor.position = wp
	player_actor.apply_driven_motion(wp, Vector2(0.0, 1.0), 0.0, 0.0)
	if player_controller != null and player_controller.motor != null:
		player_controller.motor.facing_xz = Vector2(0.0, 1.0)
	player_actor.trigger_greet_hop()
	ValleyPocketUiTheme.play_sfx("confirm", self)
	if send_net and harbor_net != null:
		var prop_now := String(player_actor.equipped_prop_id)
		var umb_now := "umbrella" if prop_now == "umbrella" else ""
		var tool_now := "" if prop_now == "umbrella" else prop_now
		harbor_net.send_state({"seat_uid": uid, "umbrella_id": umb_now, "held_tool": tool_now})
	if ui_root != null:
		if ui_root.harbor_overlay != null:
			ui_root.harbor_overlay.update_photo_stage_state(true, _harbor_photo_cue_cooldown_s)
		if ui_root.has_modal_built("camera_mode"):
			ui_root.camera_mode.set_harbor_photo_context(true, true, _harbor_photo_cue_cooldown_s)
	return true


func leave_harbor_photo_stage(instant: bool = true, send_net: bool = true) -> void:
	if not _harbor_on_photo_stage:
		return
	var amap := _active_outdoor_map()
	var floor_pos := _harbor_stage_stand_pos
	if floor_pos == Vector3.ZERO and amap != null:
		floor_pos = amap.cell_center_world(56, 58)
	_harbor_on_photo_stage = false
	var had_stage_uid := _harbor_active_seat_uid.begins_with("stage:")
	if had_stage_uid:
		_harbor_active_seat_uid = ""
		_harbor_seat_pending_ack = false
	if player_actor != null and is_instance_valid(player_actor):
		if player_actor.occupied_socket_uid.begins_with("stage:"):
			player_actor.occupied_socket_uid = ""
		player_actor.begin_driven_control()
		player_actor.current_anchor_pos = floor_pos
		player_actor.position = floor_pos
		player_actor.apply_driven_motion(floor_pos, Vector2(0.0, 1.0), 0.0, 0.0)
		if not instant:
			player_actor.trigger_greet_hop()
	if send_net and had_stage_uid and is_on_harbor() and harbor_net != null:
		_sync_harbor_local_move(floor_pos, false)
		harbor_net.send_state({"seat_uid": ""})
	if ui_root != null:
		if ui_root.harbor_overlay != null:
			ui_root.harbor_overlay.update_photo_stage_state(false, _harbor_photo_cue_cooldown_s)
		if ui_root.has_modal_built("camera_mode"):
			ui_root.camera_mode.set_harbor_photo_context(is_on_harbor() and not is_in_harbor_cafe(), false, _harbor_photo_cue_cooldown_s)


func request_harbor_photo_cue() -> Dictionary:
	if not is_on_harbor() or is_in_harbor_cafe():
		return {"ok": false, "reason": "not_harbor_outdoors"}
	if not is_on_harbor_photo_stage():
		if ui_root != null:
			ui_root.show_toast("先站上合影台再发起 3-2-1 合影吧")
		return {"ok": false, "reason": "not_on_photo_stage"}
	if _harbor_photo_cd_active:
		return {"ok": false, "reason": "countdown_active"}
	if _harbor_photo_cue_cooldown_s > 0.05:
		if ui_root != null:
			ui_root.show_toast("请稍等 %d 秒再发起合影倒计时" % int(ceilf(_harbor_photo_cue_cooldown_s)))
		return {"ok": false, "reason": "cooldown"}
	_harbor_photo_cue_cooldown_s = HARBOR_PHOTO_CUE_COOLDOWN_SEC
	if harbor_net != null and (harbor_net.is_connected_online() or (harbor_net.record_sent_for_test and harbor_net.net_state == _harbor_net_script().STATE_CONNECTED)):
		if harbor_net.send_photo_cue():
			return {"ok": true, "mode": "online"}
	var my_nm := onboarding.player_name.strip_edges() if (onboarding != null and not onboarding.player_name.strip_edges().is_empty()) else "麦麦"
	_start_harbor_photo_countdown("local_%d" % Time.get_ticks_msec(), my_nm, 3.2)
	return {"ok": true, "mode": "offline"}


func _on_harbor_photo_countdown_received(payload: Dictionary) -> void:
	if not is_on_harbor() or is_in_harbor_cafe():
		return
	var delay_s := clampf(float(payload.get("delay_ms", 3200)) / 1000.0, 0.35, 8.0)
	var cue_id := String(payload.get("cue_id", "")).strip_edges()
	var from_nm := String(payload.get("from_name", "旅人")).strip_edges()
	_start_harbor_photo_countdown(cue_id, from_nm, delay_s)


func _start_harbor_photo_countdown(cue_id: String, from_name: String, delay_s: float) -> void:
	_harbor_photo_cd_active = true
	_harbor_photo_cd_cue_id = cue_id
	_harbor_photo_cd_from_name = from_name
	_harbor_photo_cd_remaining_s = maxf(0.1, delay_s)
	_harbor_photo_cd_last_tick_num = -1
	_harbor_photo_cd_pose_fired = false
	push_tabletop_world_event("world_actor_action", {"action": "photo_countdown"})
	var show_n := clampi(int(ceilf(_harbor_photo_cd_remaining_s)), 1, 3)
	if ui_root != null:
		if ui_root.harbor_overlay != null:
			ui_root.harbor_overlay.update_photo_countdown(true, show_n, from_name)
		if ui_root.has_modal_built("camera_mode"):
			ui_root.camera_mode.set_harbor_photo_countdown(true, show_n, from_name)


func _pose_harbor_stage_participants() -> void:
	if player_actor != null and is_instance_valid(player_actor):
		if is_on_harbor_photo_stage() or (ui_root != null and ui_root.is_modal_open("camera_mode")):
			var south_pt := player_actor.current_anchor_pos + Vector3(0.0, 0.0, 8.0)
			if player_controller != null:
				player_controller.face_world_point(south_pt)
			player_actor.apply_driven_motion(player_actor.current_anchor_pos, Vector2(0.0, 1.0), 0.0, 0.0)
			player_actor.trigger_greet_hop()
			player_actor.play_tool_action("fourth_wall_wave")
			player_actor.show_pixel_bubble("happy", "", 1.8)
	if _harbor_peers != null:
		harbor_peers.trigger_stage_peers_camera_pose()


func _wake_harbor_peers_for_active_camera() -> void:
	if not is_on_harbor() or harbor_peers == null:
		return
	var cam: Camera3D = game.get("pixel_cam") as Camera3D if game != null else null
	harbor_peers.update_visibility_sleep(cam)
	harbor_peers.tick_peers(0.0, cam)


func trigger_harbor_group_photo_capture(trigger_source: String, toast_msg: String = "", force_nye_tag: bool = false) -> Dictionary:
	if is_desktop_pet_active():
		return {"ok": false, "reason": "desktop_pet_active"}
	if not is_on_harbor() or is_in_harbor_cafe() or ui_root == null:
		return {"ok": false, "reason": "not_harbor_outdoors"}
	var cm: Variant = ui_root.prepare_camera_mode_for_auto_capture(true, is_on_harbor_photo_stage(), _harbor_photo_cue_cooldown_s)
	if cm == null:
		return {"ok": false, "reason": "camera_unavailable"}
	var nye_ev: Dictionary = harbor_excursion.evaluate_harbor_nye_event() if harbor_excursion != null else {}
	var is_nye := force_nye_tag or bool(nye_ev.get("is_nye", false))
	var ev_tag := "nye_harbor_group_photo" if is_nye else "harbor_group_photo"
	var silent := not ui_root.is_modal_open("camera_mode")
	cm.trigger_auto_group_photo({
		"silent_auto": silent,
		"use_group_cam": true,
		"event_tag": ev_tag,
		"trigger_source": trigger_source,
		"toast_msg": toast_msg,
	})
	return {"ok": true, "silent_auto": silent, "event_tag": ev_tag}


func _tick_harbor_nye_and_photo_runtime(delta: float) -> void:
	if not is_on_harbor() or harbor_excursion == null:
		return
	harbor_excursion.tick_debug_clock(delta)
	if _harbor_photo_cue_cooldown_s > 0.0:
		_harbor_photo_cue_cooldown_s = maxf(0.0, _harbor_photo_cue_cooldown_s - delta)

	var dt_hb = harbor_excursion.get_harbor_datetime()
	var nye_ev = harbor_excursion.evaluate_harbor_nye_event()
	var is_nye := bool(nye_ev.get("is_nye", false))
	var nye_phase := String(nye_ev.get("phase", "none"))
	var is_celeb := is_nye and nye_phase == "celebration"
	var celeb_yr := int(nye_ev.get("celebration_year", int(dt_hb.get("year", 2026))))
	var cur_local_s := int(nye_ev.get("local_sec", 0))
	var mid_local_s := int(nye_ev.get("midnight_local_sec", 0))
	var since_mid_s := float(nye_ev.get("since_midnight_s", -1.0))

	# Support debug clock rewind cleanly during automated / rehearsal time-travel
	if _harbor_nye_prev_local_sec >= 0 and cur_local_s < _harbor_nye_prev_local_sec:
		if not is_celeb:
			_harbor_nye_auto_captured_year = -1
			_harbor_nye_chime_year = -1
		_harbor_nye_prev_local_sec = cur_local_s

	var outdoors_now := not is_in_harbor_cafe()
	if outdoors_now and world_props != null:
		world_props.sync_harbor_clock_tower(
			dt_hb,
			is_nye,
			String(nye_ev.get("countdown_text", "00:00:00")),
			is_celeb
		)
		if is_celeb:
			var bursts = _harbor_excursion_script().build_harbor_nye_firework_bursts(since_mid_s, celeb_yr)
			world_props.tick_m8_festival_fx(delta, null, null, bursts)
		else:
			world_props.tick_m8_festival_fx(delta, null, null, [])

		var crossed_midnight := (
			is_celeb
			and _harbor_nye_prev_local_sec >= 0
			and _harbor_nye_prev_local_sec < mid_local_s
			and cur_local_s >= mid_local_s
			and since_mid_s >= 0.0
			and since_mid_s <= 30.0
		)
		if crossed_midnight:
			if _harbor_nye_chime_year != celeb_yr:
				_harbor_nye_chime_year = celeb_yr
				world_props.trigger_harbor_clock_midnight_chime(true)
			if _harbor_nye_auto_captured_year != celeb_yr:
				_harbor_nye_auto_captured_year = celeb_yr
				# Guarantee full midnight opening salvo is pushed into fireworks_sky BEFORE shutter!
				var salvo_bursts = _harbor_excursion_script().build_harbor_nye_firework_bursts(maxf(0.0, since_mid_s), celeb_yr)
				world_props.tick_m8_festival_fx(0.0, null, null, salvo_bursts)
				_pose_harbor_stage_participants()
				trigger_harbor_group_photo_capture("nye_midnight", "已自动保存跨年合影", true)

	_harbor_nye_prev_local_sec = cur_local_s

	if _harbor_photo_cd_active:
		if not outdoors_now:
			_clear_harbor_photo_countdown()
		else:
			_harbor_photo_cd_remaining_s -= delta
			var show_num := clampi(int(ceilf(maxf(0.01, _harbor_photo_cd_remaining_s))), 1, 3)
			if show_num != _harbor_photo_cd_last_tick_num:
				_harbor_photo_cd_last_tick_num = show_num
				ValleyPocketUiTheme.play_sfx("select", self)
			if not _harbor_photo_cd_pose_fired and _harbor_photo_cd_remaining_s <= 0.60:
				_harbor_photo_cd_pose_fired = true
				_pose_harbor_stage_participants()
			if ui_root != null:
				if ui_root.harbor_overlay != null:
					ui_root.harbor_overlay.update_photo_countdown(true, show_num, _harbor_photo_cd_from_name)
				if ui_root.has_modal_built("camera_mode"):
					ui_root.camera_mode.set_harbor_photo_countdown(true, show_num, _harbor_photo_cd_from_name)
			if _harbor_photo_cd_remaining_s <= 0.0:
				var should_snap := is_on_harbor_photo_stage() or (ui_root != null and ui_root.is_modal_open("camera_mode"))
				_clear_harbor_photo_countdown()
				if should_snap:
					var toast_txt := "已自动保存跨年合影" if is_nye else "已保存海港合影"
					trigger_harbor_group_photo_capture("photo_cue", toast_txt, is_nye)

	if ui_root != null:
		if ui_root.harbor_overlay != null:
			ui_root.harbor_overlay.update_photo_stage_state(is_on_harbor_photo_stage(), _harbor_photo_cue_cooldown_s)
		if ui_root.has_modal_built("camera_mode"):
			ui_root.camera_mode.set_harbor_photo_context(outdoors_now, is_on_harbor_photo_stage(), _harbor_photo_cue_cooldown_s)


func _sync_harbor_held_state() -> void:
	if _harbor_suppress_held_sync or not is_multiplayer_active() or harbor_net == null or player_actor == null:
		return
	var prop_now := String(player_actor.equipped_prop_id)
	var umb := "umbrella" if prop_now == "umbrella" else ""
	var tool := "" if prop_now == "umbrella" else prop_now
	if umb == _harbor_last_sync_umbrella and tool == _harbor_last_sync_tool:
		return
	_harbor_last_sync_umbrella = umb
	_harbor_last_sync_tool = tool
	harbor_net.send_state({"umbrella_id": umb, "held_tool": tool})


func _on_harbor_player_typing() -> void:
	if resident_gateway != null and resident_gateway.has_method("notify_harbor_player_typing"):
		resident_gateway.call("notify_harbor_player_typing")


func _on_harbor_peer_block_toggled(fp_id: String, blocked: bool) -> void:
	var key := fp_id.strip_edges().to_lower()
	if key.is_empty() or harbor_identity == null:
		return
	var do_blk := func() -> Dictionary:
		harbor_identity.set_blocked(key, blocked)
		return {"ok": true}
	if session != null and not session.read_only and not session.commit_unknown_locked:
		session.commit_op("player", "harbor_toggle_block", do_blk)
	else:
		do_blk.call()
	if home_visit.mode == HomeVisit.HOST and harbor_peers.has_peer(key):
		harbor_net.send_home({"t":"home_block","target_fp":key,"blocked":blocked})
	if _harbor_peers != null:
		harbor_peers.apply_block_state(key, blocked)
	if blocked and ui_root != null and ui_root.harbor_overlay != null:
		ui_root.harbor_overlay.purge_blocked_fp(key)
	if ui_root != null:
		if _harbor_peers != null:
			ui_root.update_remote_peer_passport(harbor_peers.build_peer_passport_info(key, resident_gateway))
		ui_root.show_toast("已屏蔽该旅人" if blocked else "已取消屏蔽该旅人")


func _on_harbor_peer_say_to_requested(fp_id: String, peer_name: String) -> void:
	if ui_root != null and ui_root.harbor_overlay != null:
		ui_root.harbor_overlay.set_chat_target(fp_id, peer_name, true)


func _sanitize_harbor_chat_text(raw: String) -> String:
	var clean := ""
	for i in range(raw.length()):
		var c := raw.unicode_at(i)
		if c < 32 or c == 127:
			clean += " "
		else:
			clean += raw.substr(i, 1)
	clean = clean.strip_edges()
	if clean.length() > 100:
		clean = clean.substr(0, 100)
	return clean


func harbor_player_say(text: String, target_fp: String = "") -> Dictionary:
	## W2-A/W2-B duck-typed contract: manual player speech in Harbor.
	if not is_multiplayer_active():
		return {"ok": false, "reason": "not_at_harbor"}
	var clean := _sanitize_harbor_chat_text(text)
	if clean.is_empty():
		return {"ok": false, "reason": "empty_text"}
	var tgt := target_fp.strip_edges().to_lower()
	var speech_gen := _harbor_speech_gen + 1
	var gw_synced := false
	if resident_gateway != null and resident_gateway.has_method("notify_harbor_player_spoke"):
		var gw_res: Variant = resident_gateway.call("notify_harbor_player_spoke", clean, tgt)
		if gw_res is int:
			speech_gen = int(gw_res)
			gw_synced = true
		elif gw_res is Dictionary and (gw_res as Dictionary).has("speech_gen"):
			speech_gen = int((gw_res as Dictionary)["speech_gen"])
			gw_synced = true
	_harbor_speech_gen = speech_gen if gw_synced else maxi(_harbor_speech_gen + 1, speech_gen)
	var sent := false
	if harbor_net != null:
		sent = harbor_net.send_say(clean, tgt, _harbor_speech_gen)
	if player_actor != null and is_instance_valid(player_actor):
		player_actor.show_dialogue_bubble(clean, 5.2)
	var my_nm := onboarding.player_name if (onboarding != null and not onboarding.player_name.is_empty()) else "我"
	var my_fp := harbor_identity.fp_id if harbor_identity != null else ""
	var local_msg := {
		"msg_id": "self_%d_%d" % [Time.get_ticks_msec(), _harbor_speech_gen],
		"from_fp": my_fp,
		"from_name": my_nm,
		"text": clean,
		"target_fp": tgt,
		"ts_ms": int(Time.get_unix_time_from_system() * 1000.0),
	}
	if ui_root != null and ui_root.harbor_overlay != null:
		ui_root.harbor_overlay.append_earshot_message(local_msg, true)
	return {"ok": true, "sent": sent, "speech_gen": _harbor_speech_gen, "text": clean}


func harbor_agent_say(text: String, target_fp: String = "", expected_speech_gen: int = -1) -> Dictionary:
	## W2-A/W2-B duck-typed contract: external Resident Gateway AI speech in Harbor (strictly preemptible by player!).
	if not is_multiplayer_active():
		return {"ok": false, "reason": "not_at_harbor"}
	var clean := _sanitize_harbor_chat_text(text)
	if clean.is_empty():
		return {"ok": false, "reason": "empty_text"}
	if resident_gateway != null and resident_gateway.has_method("validate_harbor_agent_speech"):
		var v_res: Variant = resident_gateway.call("validate_harbor_agent_speech", expected_speech_gen)
		if v_res is bool and not bool(v_res):
			return {"ok": false, "reason": "preempted"}
		elif v_res is Dictionary and not bool((v_res as Dictionary).get("ok", true)):
			return {"ok": false, "reason": String((v_res as Dictionary).get("reason", "preempted"))}
	elif expected_speech_gen >= 0 and expected_speech_gen != _harbor_speech_gen:
		return {"ok": false, "reason": "stale_speech_gen"}
	var tgt := target_fp.strip_edges().to_lower()
	var sent := false
	if harbor_net != null:
		sent = harbor_net.send_say(clean, tgt, _harbor_speech_gen)
	if player_actor != null and is_instance_valid(player_actor):
		player_actor.show_dialogue_bubble(clean, 5.2)
	var my_nm := onboarding.player_name if (onboarding != null and not onboarding.player_name.is_empty()) else "我"
	var my_fp := harbor_identity.fp_id if harbor_identity != null else ""
	if ui_root != null and ui_root.harbor_overlay != null:
		ui_root.harbor_overlay.append_earshot_message({
			"msg_id": "agent_%d_%d" % [Time.get_ticks_msec(), _harbor_speech_gen],
			"from_fp": my_fp,
			"from_name": my_nm,
			"text": clean,
			"target_fp": tgt,
		}, true)
	return {"ok": true, "sent": sent, "speech_gen": _harbor_speech_gen, "text": clean}


func get_harbor_status_snapshot() -> Dictionary:
	var my_fp := harbor_identity.fp_id if (harbor_identity != null and harbor_identity.has_identity()) else ""
	return {
		"active": is_multiplayer_active(),
		"connected": harbor_net != null and harbor_net.is_connected_online(),
		"mode": harbor_net.current_mode if harbor_net != null else "auto",
		"room_id": harbor_net.current_room_id if harbor_net != null else "",
		"display_label": harbor_net.display_label if harbor_net != null else "单人漫步",
		"channel_id": harbor_net.current_channel_id if harbor_net != null else 0,
		"passcode": harbor_net.current_passcode if harbor_net != null else "",
		"my_fp_id": my_fp,
		"peer_count": harbor_peers.get_peer_count() if harbor_peers != null else 0,
		"placed_count": harbor_shared_items.get_placed_furniture_count() if harbor_shared_items != null else 0,
		"escrow_count": nook_miles.count_harbor_escrow() if nook_miles != null else 0,
	}


func _on_harbor_chat_received(msg: Dictionary) -> void:
	var from_fp := String(msg.get("from_fp", "")).strip_edges().to_lower()
	if from_fp.is_empty():
		return
	if harbor_identity != null and harbor_identity.is_blocked(from_fp):
		return
	var my_fp := harbor_identity.fp_id if (harbor_identity != null and harbor_identity.has_identity()) else ""
	if from_fp == my_fp:
		return # Already shown & appended locally when we spoke!
	if _harbor_peers != null:
		if not harbor_peers.apply_peer_chat(msg):
			return
	if ui_root != null and ui_root.harbor_overlay != null:
		ui_root.harbor_overlay.append_earshot_message(msg, false)
	if resident_gateway != null and resident_gateway.has_method("ingest_harbor_earshot_chat"):
		var enriched := msg.duplicate(true)
		if String(enriched.get("from_home", "")).strip_edges().is_empty() and harbor_peers != null:
			enriched["from_home"] = harbor_peers.get_peer_home_name(from_fp)
		resident_gateway.call("ingest_harbor_earshot_chat", enriched)


# ==============================================================================
# M5: Mode Guards, Ocean Swimming/Diving, Starlight Wishing, Tailor, Designs & Visitors
# ==============================================================================

func get_player_mode() -> String:
	if is_interior_active():
		return "interior"
	if swim_state != null and swim_state.is_in_water():
		return "swimming"
	if is_on_harbor():
		return "harbor"
	if mystery_tour != null and mystery_tour.is_active:
		return "tour"
	return "land"


func _require_land_mode(allow_interior: bool = false, allow_tour: bool = true) -> Dictionary:
	if swim_state != null and swim_state.is_in_water():
		return {"ok": false, "reason": "player_swimming"}
	if not allow_interior and is_interior_active():
		return {"ok": false, "reason": "outdoor_only_action"}
	if not allow_tour and is_on_harbor():
		return {"ok": false, "reason": "on_harbor"}
	if not allow_tour and mystery_tour != null and mystery_tour.is_active:
		return {"ok": false, "reason": "on_mystery_tour"}
	return {"ok": true}


func _get_player_base_recipe(preset_id: String = "") -> Dictionary:
	if onboarding != null:
		if preset_id.is_empty() or preset_id == onboarding.player_preset or preset_id == "clover":
			var eff_r := onboarding.get_effective_player_recipe()
			if not eff_r.is_empty():
				return eff_r
	return IsleOnboardingScript.get_preset_base_recipe("clover")


func _refresh_player_closet_appearance() -> void:
	if player_actor == null:
		return
	var base := _get_player_base_recipe()
	if base.is_empty():
		return
	var cat: ValleyCatalog = game.get("catalog") as ValleyCatalog if game != null else null
	var loader: ValleySceneLoader = game.get("scene_loader") as ValleySceneLoader if game != null else null
	var reg: ValleyCharacterRegistry = loader.character_registry if (loader != null and loader.character_registry != null) else ValleyCharacterRegistry.get_shared(cat)
	var disp_nm := onboarding.player_name if onboarding != null else "麦麦"
	var baked := IsleClosetScript.bake_live_player_record(
		base,
		closet if (closet != null and closet.bootstrapped) else null,
		designs,
		reg,
		disp_nm,
		"isle_player_live"
	)
	if not baked.is_empty():
		var p_rec := baked.duplicate(false)
		p_rec["id"] = player_actor.char_id if not player_actor.char_id.is_empty() else "clover"
		p_rec["name"] = disp_nm
		player_actor.apply_character_record(p_rec, true)
		player_actor.set_occlusion_hint(true)
	_sync_player_portraits_to_ui()


func _sync_player_portraits_to_ui() -> void:
	if ui_root == null:
		return
	var p_tex: Texture2D = player_actor.tex_front if player_actor != null else null
	ui_root.set_live_player_portrait(p_tex, _get_player_base_recipe())


func _get_visitors_today_ids() -> Array[String]:
	var out: Array[String] = []
	if clock == null:
		return out
	var cur_dk := clock.get_current_day_key()
	var hw_dk := clock.high_water_day_key
	var hr := int(clock.get_datetime().get("hour", 10))
	if visitors != null and not (villagers != null and villagers.manager_only):
		for vid in visitors.get_visitors_today(cur_dk, hw_dk, hr):
			out.append(vid)
	if concert != null and not (villagers != null and villagers.manager_only) and concert.is_xian_on_plaza(cur_dk, hw_dk, hr, clock.is_clock_rolled_back(), _live_song_steps_left > 0) and not out.has("musician_xian"):
		out.append("musician_xian")
	if seasonal_events != null:
		var sev_ev := seasonal_events.evaluate_active_event(clock, db)
		var sh_id := String(sev_ev.get("host_id", ""))
		if bool(sev_ev.get("active", false)) and not bool(sev_ev.get("rolled_back", false)) and not sh_id.is_empty() and not (sh_id in ["steward_mai", "secretary_kui"]) and not out.has(sh_id):
			out.append(sh_id)
	return out


func _sync_main_island_npcs() -> void:
	if is_visiting_home():
		return
	## Single authoritative main-island NPC sync so Town Hall upgrades, villager recruits & rollovers NEVER wipe today's visitors or Musician Xian!
	if world_props == null:
		return
	var vis_now := _get_visitors_today_ids()
	_last_visitors_today_sig = ",".join(vis_now)
	world_props.sync_npcs(onboarding, null, villagers, town_hall, "", false, vis_now)
	if villagers.manager_only:
		var manager := world_props.get_npc_actor(IsleVillagersScript.MANAGER_ID)
		if manager != null:
			manager.symbol_only_reactions = true
			if autonomy != null and autonomy.is_partner_in_cabin(IsleVillagersScript.MANAGER_ID):
				manager.visible = false
	_sync_m6_concert_stage(false)


func _can_dive_active_map(on_tour_live: bool, amap_ref: Variant = null) -> bool:
	var amap_d: Variant = amap_ref if amap_ref != null else _active_outdoor_map()
	if amap_d == null:
		return false
	if amap_d.has_method("is_lake") and bool(amap_d.call("is_lake")):
		return false
	if amap_d.has_method("is_harbor_bay") and bool(amap_d.call("is_harbor_bay")):
		return false
	if not on_tour_live:
		return true
	if is_visiting_home():
		return true
	return mystery_tour != null and mystery_tour.is_active and mystery_tour.allow_current_tour_swim()


func _personal_diving_clock() -> IsleClockScript:
	if is_visiting_home() and home_visit != null and home_visit.scene != null and home_visit.scene.original.has("clock"):
		return home_visit.scene.original["clock"] as IsleClockScript
	return clock


func _diving_caught_scope() -> String:
	if not is_visiting_home() or home_visit == null or home_visit.scene == null or home_visit.scene.original.is_empty():
		return ""
	var scope_id := ""
	if not String(home_visit.host_fp).strip_edges().is_empty():
		scope_id = String(home_visit.host_fp).strip_edges()
	elif harbor_net != null and not String(harbor_net.current_room_id).strip_edges().is_empty():
		scope_id = String(harbor_net.current_room_id).strip_edges()
	else:
		scope_id = "remote"
	return "visit:%s" % scope_id


func _tick_m5_outdoor_runtime(delta: float, pc: Vector2i, dt_live: Dictionary, on_tour_live: bool) -> void:
	_splash_ring_t = maxf(0.0, _splash_ring_t - delta * 1.45)
	var cur_dk := clock.get_current_day_key()
	var hw_dk := clock.high_water_day_key
	var visit_ephemeral_clock: bool = is_visiting_home() and home_visit != null and home_visit.scene != null and not home_visit.scene.original.is_empty() and clock != home_visit.scene.original.get("clock")
	if visit_ephemeral_clock and cur_dk != hw_dk:
		clock.high_water_day_key = cur_dk
		hw_dk = cur_dk
		if diving != null:
			var dk_prefix := "%d:" % cur_dk
			var purged_stale := false
			for sid_k in diving.active_spawns.keys():
				if not String(sid_k).begins_with(dk_prefix):
					diving.active_spawns.erase(sid_k)
					purged_stale = true
			if purged_stale:
				_m5_effect_acc = maxf(_m5_effect_acc, 1.6)
				if world_props != null:
					world_props.sync_m5_world_effects(diving, designs)
	var gate_dk := maxi(cur_dk, hw_dk)
	var hr_now := int(dt_live.get("hour", 10))
	var min_now := int(dt_live.get("minute", 0))
	var sec_now := int(dt_live.get("second", 0))

	# 1. Swimming & Diving pure-runtime state machine
	var amap_m5 := _active_outdoor_map()
	var can_dive_here := _can_dive_active_map(on_tour_live, amap_m5)
	if swim_state != null and swim_state.is_in_water():
		var sev := swim_state.tick(delta)
		if sev == "entered_surface":
			if swim_state.target_sea_cell.x >= 0 and player_actor != null and amap_m5 != null:
				var sw := amap_m5.cell_center_world(swim_state.target_sea_cell.x, swim_state.target_sea_cell.y)
				sw.y = IsleTileMapScript.WATER_SURFACE_Y
				player_actor.current_anchor_pos = sw
		elif sev == "dive_resolved":
			var catch_r := resolve_dive_catch_op()
			swim_state.clear_dive_resolution_pending()
			if bool(catch_r.get("ok", false)) and ui_root != null:
				_play_world_foley("reel_splash")
				ValleyPocketUiTheme.play_sfx("success", self)
				ui_root.hud.show_catch_card(
					String(catch_r.get("item_id", "")),
					String(catch_r.get("name", "")),
					float(catch_r.get("cm", 12.0)),
					String(catch_r.get("quip", "")),
					bool(catch_r.get("is_new", false)),
					0,
					thumb_baker,
					false
				)
				if bool(catch_r.get("is_new", false)) and companion_moment != null:
					var d_iid := String(catch_r.get("item_id", ""))
					companion_moment.trigger_show_and_tell(self, "first_catch", {"item_id": d_iid, "slot_idx": _find_first_pocket_slot_of(d_iid)})
				if bool(catch_r.get("summoned_otter", false)):
					ui_root.show_toast("远海浮起一只仰泳海獭！浪哲似乎对你的扇贝很感兴趣～")
				if world_props != null:
					world_props.sync_m5_world_effects(diving, designs)
				ui_root.refresh_all_views()
			elif not bool(catch_r.get("ok", false)) and String(catch_r.get("reason", "")) == "pocket_full":
				if ui_root != null:
					ui_root.show_toast("随身口袋已满，先腾出空位再来捕捞吧")
				ValleyPocketUiTheme.play_sfx("deny", self)
			if swim_state.pending_exit_after_surface:
				var pend_lc := swim_state.target_exit_cell
				swim_state.pending_exit_after_surface = false
				swim_state.target_exit_cell = Vector2i(-1, -1)
				if pend_lc.x >= 0:
					exit_water(pend_lc)
		elif sev == "exited_land":
			_finish_exit_to_land(swim_state.target_exit_cell, false)

	# 2. Deep-sea shadows & flee simulation (Home island or Ocean Mystery Tour!)
	if can_dive_here and diving != null and sea_field != null and player_actor != null:
		_m5_effect_acc += delta
		if _m5_effect_acc >= 1.6:
			_m5_effect_acc = 0.0
			if cur_dk == hw_dk:
				diving.refresh_nearby_spawns(pc, sea_field, db, session.world_seed, gate_dk, clock.hemisphere, int(dt_live.get("month", 6)), hr_now, _get_visual_view_cell(pc), _diving_caught_scope())
			if world_props != null:
				world_props.sync_m5_world_effects(diving, designs)
		if swim_state != null and swim_state.is_in_water():
			var fast_now := swim_motor != null and swim_motor.is_fast_stroke
			diving.tick_shadows(delta, player_actor.current_anchor_pos, fast_now, swim_state.is_diving(), sea_field)

	# 3. Deterministic shooting stars (19:00 - 04:59) & dynamic visitor presence sync (e.g. visitor_xingyu at 19:00!)
	if not on_tour_live and visitors != null and world_props != null:
		var vis_now := _get_visitors_today_ids()
		var vis_sig := ",".join(vis_now)
		if vis_sig != _last_visitors_today_sig:
			_sync_main_island_npcs()
	var starry_now := false
	_active_meteor_idx = -1
	if not on_tour_live and (hr_now >= 19 or hr_now < 5):
		var winfo := IsleWeatherScript.day(session.world_seed, cur_dk, clock.hemisphere)
		if int(winfo.get("meteor", 0)) > 0:
			starry_now = true
			var s19 := IsleWeatherScript.sec_since_1900(hr_now, min_now, sec_now)
			var midx := IsleWeatherScript.active_meteor_at(session.world_seed, cur_dk, s19, IsleWeatherScript.DEFAULT_WISH_WINDOW_SEC, clock.hemisphere)
			_active_meteor_idx = midx
			if midx >= 0 and midx != _last_meteor_idx_seen:
				_last_meteor_idx_seen = midx
				if world_props != null and player_actor != null:
					world_props.spawn_sky_meteor_streak(player_actor.current_anchor_pos)
				_play_world_foley("meteor_chime")

	# 4. Sync M5 water, post-process & swimmer waterline shaders
	_sync_m5_shaders(starry_now)


func _sync_m5_shaders(starry_now: bool) -> void:
	var in_water := swim_state != null and swim_state.is_in_water()
	var sub_mix := swim_state.submerge_blend if in_water else 0.0
	var on_tour_now := is_away_from_main_island()
	var can_dive_sh := _can_dive_active_map(on_tour_now)
	if terrain_chunks != null and terrain_chunks.mat_water != null:
		terrain_chunks.mat_water.set_shader_parameter("dive_submerge_mix", sub_mix)
		terrain_chunks.mat_water.set_shader_parameter("meteor_mix", 1.0 if starry_now else 0.0)
		var b_arr: Array[Vector4] = []
		if diving != null and can_dive_sh:
			for sid_k in diving.active_spawns.keys():
				if b_arr.size() >= 12:
					break
				var sd := diving.active_spawns[sid_k] as Dictionary
				var wp: Vector3 = sd.get("world_pos", Vector3.ZERO) as Vector3
				var shadow_sz: int = clampi(int(sd.get("shadow", 2)), 1, 5)
				var bst := String(sd.get("bubble", "pulse"))
				var bpat: int = 3 if bst == "glint" else (2 if bst == "burst" else (1 if bst == "pulse" else 0))
				var packed_z: float = float(shadow_sz) + float(bpat) * 0.1
				var ph_h: int = absi(String(sid_k).hash() ^ int(roundf(wp.x * 13.0)) ^ (int(roundf(wp.z * 29.0)) * 7))
				var frac_phase: float = 0.01 + float(ph_h % 980) / 1000.0
				b_arr.append(Vector4(wp.x, wp.z, packed_z, frac_phase))
		var bcnt := b_arr.size()
		while b_arr.size() < 12:
			b_arr.append(Vector4(9999.0, 9999.0, 0.0, 0.0))
		terrain_chunks.mat_water.set_shader_parameter("dive_bubble_count", bcnt)
		terrain_chunks.mat_water.set_shader_parameter("dive_bubbles", b_arr)
		var ring_active := _splash_ring_t > 0.001
		var ring_prog := clampf(1.0 - _splash_ring_t, 0.0, 1.0) if ring_active else 1.0
		terrain_chunks.mat_water.set_shader_parameter("dive_splash_ring", Vector4(_splash_ring_pos.x, _splash_ring_pos.z, ring_prog, 1.0 if ring_active else 0.0))
	var cat: ValleyCatalog = game.get("catalog") as ValleyCatalog if game != null else null
	if cat != null and cat.outline_post_mat != null:
		cat.outline_post_mat.set_shader_parameter("underwater_mix", sub_mix * 0.85)
	if player_actor != null and player_actor.sprite_mat != null:
		player_actor.sprite_mat.set_shader_parameter("swim_waterline_uv", 0.62 if in_water else 1.0)
		player_actor.sprite_mat.set_shader_parameter("swim_submerge_mix", sub_mix)


func enter_water(sea_cell: Vector2i = Vector2i(-1, -1)) -> Dictionary:
	## Pure runtime ocean entry (NEVER calls commit_op). Enforces wetsuit/loaner + walkable beach entry + strict 4-adjacent sea cell!
	var amap := _active_outdoor_map()
	var anav := _active_outdoor_nav()
	if swim_state == null or sea_field == null or player_actor == null or amap == null or anav == null:
		return {"ok": false, "reason": "missing_dep"}
	swim_state.set_active_outdoor_map(amap)
	var pc := get_player_cell()
	var on_entry := sea_field.is_entry_cell(pc) and anav.is_walkable(pc.x, pc.y)
	var in_int := is_interior_active()
	var on_t := is_away_from_main_island()
	var on_mystery_ocean := mystery_tour != null and mystery_tour.is_active and mystery_tour.allow_current_tour_swim()
	var allow_tour_swim := (is_visiting_home() and not amap.is_lake()) or on_mystery_ocean
	var ui_blk := ui_root != null and ui_root.is_any_modal_open()
	var chk := swim_state.can_enter(closet != null and closet.is_wearing_wetsuit(), on_entry, in_int, on_t, ui_blk, allow_tour_swim)
	if not bool(chk.get("ok", false)):
		if ui_root != null and String(chk.get("reason", "")) == "need_wetsuit":
			ui_root.show_toast("请先在岸边潜具架借用潜水服哦" if on_mystery_ocean else "请先穿上潜水服再下海潜水哦")
		return chk
	var target_s := sea_cell if sea_cell.x >= 0 else sea_field.get_entry_sea_cell(pc)
	if target_s.x < 0 or not sea_field.is_swimmable(target_s.x, target_s.y):
		return {"ok": false, "reason": "no_swimmable_sea"}
	if absi(target_s.x - pc.x) + absi(target_s.y - pc.y) != 1:
		return {"ok": false, "reason": "sea_cell_not_adjacent"}
	if not swim_state.begin_enter(target_s):
		return {"ok": false, "reason": "enter_failed"}
	_deactivate_terraforming_helmet()
	var sw := amap.cell_center_world(target_s.x, target_s.y)
	sw.y = IsleTileMapScript.WATER_SURFACE_Y
	player_actor.current_anchor_pos = sw
	player_actor.position = Vector3(sw.x, sw.y - 0.58, sw.z)
	if player_controller != null:
		player_controller.set_swim_context(sea_field, swim_motor, swim_state)
	_sync_player_handheld_prop()
	_splash_ring_pos = sw
	_splash_ring_t = 1.0
	if terrain_chunks != null:
		terrain_chunks.push_water_ripple(Vector2(sw.x, sw.z), 1.60)
	_play_world_foley("dive_splash")
	_sync_m5_shaders(false)
	return {"ok": true, "sea_cell": target_s, "used_loaner_wetsuit": bool(chk.get("used_loaner_wetsuit", false))}


func start_dive() -> Dictionary:
	if swim_state == null or not swim_state.is_surface():
		return {"ok": false, "reason": "not_on_surface"}
	if not swim_state.begin_dive():
		return {"ok": false, "reason": "dive_failed"}
	if player_actor != null:
		_splash_ring_pos = player_actor.current_anchor_pos
		_splash_ring_t = 1.0
		if terrain_chunks != null:
			terrain_chunks.push_water_ripple(Vector2(_splash_ring_pos.x, _splash_ring_pos.z), 1.75)
	_play_world_foley("dive_splash")
	return {"ok": true}


func resolve_dive_catch_op() -> Dictionary:
	## Strict server-authoritative dive catch:
	## - NEVER accepts external spoofed spawn_id or bypass flags; resolves ONLY live nearby shadow during an unconsumed dive window!
	if diving == null or player_actor == null or swim_state == null:
		return {"ok": false, "reason": "missing_dep"}
	if not swim_state.has_active_dive_window():
		return {"ok": false, "reason": "dive_already_consumed" if swim_state.dive_catch_consumed else "not_diving"}
	var sid := diving.find_catchable_spawn(player_actor.current_anchor_pos, 1.45)
	if sid.is_empty():
		return {"ok": false, "reason": "nothing_underneath"}
	var parsed := IsleDivingScript.parse_spawn_id(sid)
	if not bool(parsed.get("ok", false)):
		return {"ok": false, "reason": "invalid_spawn_id"}
	var canon_sid := "%d:%d:%d" % [int(parsed["dk"]), int(parsed["hour"]), int(parsed["serial"])]
	var dt := clock.get_datetime()
	var m_now := int(dt.get("month", 6))
	var hr_now := int(dt.get("hour", 12))
	var pclock := _personal_diving_clock()
	var p_cur_dk := pclock.get_current_day_key()
	var p_hw_dk := pclock.high_water_day_key
	var d_str := pclock.get_date_key_string(maxi(p_cur_dk, p_hw_dk))
	var caught_scope := _diving_caught_scope()
	var ppos := player_actor.current_anchor_pos
	var res := session.commit_op("player", "dive_catch", func() -> Dictionary:
		var d_out: Dictionary = diving.resolve_dive_catch(canon_sid, true, clock.get_current_day_key(), clock.high_water_day_key, session.world_seed, clock.hemisphere, m_now, pockets, db, critterpedia, nook_miles, d_str, ppos, sea_field, hr_now, p_cur_dk, p_hw_dk, caught_scope)
		# MV-16: First-time Critterpedia discovery is a memorable experience -> Life Diary (inside the tx!).
		_record_first_catch_in_tx("sea", "首次潜获", d_out)
		return d_out
	, "dive:%s" % canon_sid, {"spawn_id": canon_sid})
	if bool(res.get("ok", false)):
		if is_home_multiplayer():
			home_visit.facts["潜海"] = true
			harbor_net.send_state({"reaction":"sparkle"})
		swim_state.consume_dive_window()
	return res


func exit_water(exit_cell: Vector2i = Vector2i(-1, -1)) -> Dictionary:
	var amap := _active_outdoor_map()
	var anav := _active_outdoor_nav()
	if swim_state == null or not swim_state.is_in_water() or sea_field == null or amap == null or anav == null:
		return {"ok": false, "reason": "not_swimming"}
	var pc := get_player_cell()
	var lc := exit_cell if exit_cell.x >= 0 else sea_field.get_exit_land_cell(pc)
	if lc.x < 0 or not sea_field.is_exit_cell(lc):
		return {"ok": false, "reason": "no_exit_beach"}
	if absi(lc.x - pc.x) + absi(lc.y - pc.y) != 1:
		return {"ok": false, "reason": "exit_cell_not_adjacent"}
	if not anav.is_walkable(lc.x, lc.y):
		sea_field.rebuild(amap, anav)
		return {"ok": false, "reason": "exit_cell_blocked"}
	if not swim_state.begin_exit(lc):
		return {"ok": false, "reason": "exit_failed"}
	return {"ok": true, "exit_cell": lc}


func _finish_exit_to_land(exit_cell: Vector2i, is_forced: bool = false) -> void:
	var amap := _active_outdoor_map()
	var anav := _active_outdoor_nav()
	var lc := exit_cell
	var pc := get_player_cell()
	var adj_ok := is_forced or (lc.x >= 0 and absi(lc.x - pc.x) + absi(lc.y - pc.y) == 1)
	var live_ok := adj_ok and lc.x >= 0 and sea_field != null and sea_field.is_exit_cell(lc) and anav != null and anav.is_walkable(lc.x, lc.y)
	if not is_forced and not live_ok:
		# Player swam away or target beach cell became blocked mid-exit -> stay safely on water surface (NEVER teleport!)
		if sea_field != null and amap != null and anav != null:
			sea_field.rebuild(amap, anav)
		if swim_state != null:
			swim_state.mode = IsleSwimStateScript.Mode.SURFACE
			swim_state.timer_s = 0.0
			swim_state.target_exit_cell = Vector2i(-1, -1)
			swim_state.pending_exit_after_surface = false
		return
	if not live_ok:
		if sea_field != null and amap != null and anav != null:
			sea_field.rebuild(amap, anav)
		var fallback_spawn := _get_initial_spawn_cell()
		if mystery_tour != null and mystery_tour.is_active and amap != null:
			fallback_spawn = _find_nearest_walkable_dry_cell(amap, Vector2i(56, 68))
		var near := sea_field.find_nearest_exit_for_sea_cell(pc, 40) if sea_field != null else {}
		var cand: Vector2i = near.get("land_cell", fallback_spawn) as Vector2i if bool(near.get("ok", false)) else fallback_spawn
		lc = cand if (anav != null and anav.is_walkable(cand.x, cand.y)) else fallback_spawn
	if swim_state != null:
		if swim_state.has_method("force_land_from_swim"):
			swim_state.call("force_land_from_swim")
		else:
			swim_state.force_land()
	if player_controller != null:
		player_controller.set_swim_context(null, null, null)
	if player_actor != null and amap != null:
		var lw := amap.cell_center_world(lc.x, lc.y)
		if terrain_chunks != null:
			terrain_chunks.push_water_ripple(Vector2(player_actor.current_anchor_pos.x, player_actor.current_anchor_pos.z), 1.30)
		player_actor.current_anchor_pos = lw
		player_actor.position = lw
	_sync_player_handheld_prop()
	_sync_m5_shaders(false)


func force_land_from_swim() -> void:
	if swim_state == null or not swim_state.is_in_water():
		return
	_finish_exit_to_land(Vector2i(-1, -1), true)


func trade_with_otter() -> Dictionary:
	_guard_clock_before_economic_op()
	var pclock := _personal_diving_clock()
	var p_seed: int = int(home_visit.scene.original["session"].world_seed) if (is_visiting_home() and home_visit != null and home_visit.scene != null and home_visit.scene.original.has("session")) else session.world_seed
	var res := session.commit_op("player", "otter_trade", func() -> Dictionary:
		return diving.trade_scallop_with_otter(pclock.get_current_day_key(), pclock.high_water_day_key, p_seed, pockets, diy, db)
	)
	if bool(res.get("ok", false)) and ui_root != null:
		ValleyPocketUiTheme.play_sfx("success", self)
		if String(res.get("reward_kind", "")) == "diy":
			var rec := db.get_recipe(String(res.get("recipe_id", "")))
			ui_root.show_toast("浪哲开心地收下了扇贝，送你「%s」人鱼配方！" % db.get_item_name(String(rec.get("output", ""))))
		else:
			ui_root.show_toast("浪哲开心地收下了扇贝，回赠你一颗「天然珍珠」！")
		if world_props != null:
			world_props.sync_m5_world_effects(diving, designs)
		ui_root.refresh_all_views()
	return res


func wish_on_meteor(explicit_meteor_idx: int = -1, explicit_sec_1900: float = -1.0) -> Dictionary:
	_guard_clock_before_economic_op()
	var lm := _require_land_mode(false, false)
	if not bool(lm.get("ok", false)):
		return lm
	var bare := pockets.get_equipped_item().is_empty()
	var dt := clock.get_datetime()
	var s19 := explicit_sec_1900 if explicit_sec_1900 >= 0.0 else IsleWeatherScript.sec_since_1900(int(dt.get("hour", 21)), int(dt.get("minute", 0)), int(dt.get("second", 0)))
	var cur_dk := clock.get_current_day_key()
	var midx := explicit_meteor_idx if explicit_meteor_idx >= 0 else IsleWeatherScript.active_meteor_at(session.world_seed, cur_dk, s19, IsleWeatherScript.DEFAULT_WISH_WINDOW_SEC, clock.hemisphere)
	var req_id := "wish:%d:%d" % [cur_dk, midx]
	var res := session.commit_op("player", "star_wish", func() -> Dictionary:
		return starlight.make_wish(midx, cur_dk, clock.high_water_day_key, clock.clock_rollback_event_id, s19, session.world_seed, clock.hemisphere, bare, nook_miles)
	, req_id, {"dk": cur_dk, "meteor_idx": midx})
	if bool(res.get("ok", false)):
		_play_world_foley("wish_confirm")
		if world_props != null and player_actor != null:
			world_props.spawn_wish_stardust(player_actor.current_anchor_pos)
			player_actor.trigger_greet_hop()
			player_actor.show_pixel_bubble("sparkle", "", 2.0)
		if ui_root != null:
			ui_root.refresh_all_views()
	elif ui_root != null:
		var r := String(res.get("reason", ""))
		if r == "must_be_bare_handed": ui_root.show_toast("请先收起工具")
		elif r == "max_wishes_reached": ui_root.show_toast("今晚许愿已满")
	return res


func enter_tailor_shop() -> Dictionary:
	var lm := _require_land_mode(false, false)
	if not bool(lm.get("ok", false)):
		return lm
	if tailor == null or tailor.stage < IsleTailorScript.STAGE_OPEN:
		return {"ok": false, "reason": "shop_not_built"}
	var hr := int(clock.get_datetime().get("hour", 10))
	if not IsleTailorScript.is_open_at_hour(hr, town_hall):
		if ui_root != null:
			ui_root.show_toast("已打烊")
		return {"ok": false, "reason": "store_closed"}
	var room_dict := {
		"theme": "blush_walnut",
		"width_m": 11.2,
		"depth_m": 8.0,
		"wall_height_m": 4.9,
		"items": [
			{"uid": "t_sewing", "id": "furn_tailor_sewing", "x2": -7, "z2": -4, "rot": 0},
			{"uid": "t_rack", "id": "furn_tailor_rack", "x2": -2, "z2": -5, "rot": 0},
			{"uid": "t_mann1", "id": "furn_tailor_mannequin", "x2": -4, "z2": 0, "rot": 0},
			{"uid": "t_mann2", "id": "furn_tailor_mannequin", "x2": 3, "z2": 0, "rot": 0},
			{"uid": "t_booth", "id": "furn_tailor_booth", "x2": 7, "z2": -4, "rot": 0},
		],
	}
	if ui_root != null:
		ui_root.close_all_modals()
	_deactivate_terraforming_helmet()
	var res = interior_stage.enter_custom_room("tailor_shop", "云锦衣坊", room_dict, false)
	if bool(res.get("ok", false)):
		play_actor_interaction(player_actor, "interact_touch")
		_play_world_foley("door_step")
		ValleyPocketUiTheme.play_sfx("open", self)
		_apply_season_visuals()
		_sync_player_handheld_prop()
		if ui_root != null:
			ui_root.pulse_room_reveal()
	return res


func enter_shop_t2() -> Dictionary:
	var lm := _require_land_mode(false, false)
	if not bool(lm.get("ok", false)):
		return lm
	if shop == null or shop.stage < IsleShopScript.STAGE_T2:
		return {"ok": false, "reason": "shop_not_t2"}
	var hr := int(clock.get_datetime().get("hour", 10))
	if shop.is_renovating_on_day(clock.get_current_day_key()) or not IsleShopScript.is_store_open(hr, town_hall):
		if ui_root != null:
			ui_root.show_toast("杂货铺暂未营业，可使用门口 24h 收购箱")
		return {"ok": false, "reason": "store_closed"}
	var room_dict := {
		"theme": "terracotta_bakery",
		"width_m": 12.8,
		"depth_m": 8.8,
		"wall_height_m": 5.0,
		"items": [
			{"uid": "s_lim0", "id": "furn_plush_sofa", "x2": -8, "z2": -5, "rot": 0},
			{"uid": "s_lim1", "id": "furn_dining_table", "x2": -1, "z2": -5, "rot": 0},
			{"uid": "s_lim2", "id": "furn_wardrobe", "x2": 7, "z2": -5, "rot": 0},
			{"uid": "s_sm0", "id": "furn_mermaid_lamp", "x2": -6, "z2": 1, "rot": 0},
			{"uid": "s_sm1", "id": "furn_ceramic_vase", "x2": 5, "z2": 1, "rot": 0},
			{"uid": "s_sm2", "id": "furn_record_player", "x2": 8, "z2": 1, "rot": 0},
		],
	}
	if ui_root != null:
		ui_root.close_all_modals()
	_deactivate_terraforming_helmet()
	var res = interior_stage.enter_custom_room("shop_t2", "杂货铺 · 二代店", room_dict, false)
	if bool(res.get("ok", false)):
		play_actor_interaction(player_actor, "interact_touch")
		_play_world_foley("door_step")
		ValleyPocketUiTheme.play_sfx("open", self)
		_apply_season_visuals()
		_sync_player_handheld_prop()
		if ui_root != null:
			ui_root.pulse_room_reveal()
	return res


func open_tailor_fitting() -> Dictionary:
	var lm := _require_land_mode(true, false)
	if not bool(lm.get("ok", false)):
		if ui_root != null:
			ui_root.show_toast("请先上岸再进入试衣间哦")
		return lm
	var hr := int(clock.get_datetime().get("hour", 10))
	var gate := tailor.can_enter_fitting_room(closet, hr, town_hall)
	if not bool(gate.get("ok", false)):
		return gate
	return {"ok": false, "reason": "pure_ui_shop_removed"}


func open_home_wardrobe() -> Dictionary:
	var lm := _require_land_mode(true, true)
	if not bool(lm.get("ok", false)):
		if ui_root != null:
			ui_root.show_toast("游泳时无法更换衣服哦")
		return lm
	if ui_root != null:
		ui_root.open_tailor("wardrobe", _get_player_base_recipe())
	return {"ok": true}


func _on_wardrobe_apply(eq: Dictionary, ev: Dictionary, wd: Dictionary = {}) -> void:
	var res := session.commit_op("player", "wardrobe_equip", func() -> Dictionary:
		var lm := _require_land_mode(true, true)
		if not bool(lm.get("ok", false)):
			return lm
		var free_mode := is_free_wardrobe_enabled()
		if free_mode and not closet.bootstrapped:
			closet.bootstrap_from_recipe(_get_player_base_recipe(), false)
		for sk in IsleClosetScript.VALID_SLOTS:
			if eq.has(sk):
				var gid := String(eq[sk])
				var dv := clampi(int(ev.get(sk, 0)), 0, ValleyCharacterMakerScript.DYES.size() - 1)
				if free_mode and not gid.is_empty() and IsleClosetScript.slot_for_garment(gid) == sk:
					closet.grant_garment(gid, dv)
				var r := closet.equip_garment(sk, gid, dv)
				if not bool(r.get("ok", false)):
					return r
		if not wd.is_empty():
			for dsk in IsleClosetScript.DESIGNABLE_SLOTS:
				if not wd.has(dsk):
					continue
				var did := String(wd[dsk]).strip_edges()
				var eq_g := String(closet.equipped.get(dsk, ""))
				if did.is_empty() or eq_g.is_empty() or eq_g in IsleClosetScript.WETSUIT_IDS:
					closet.worn_design.erase(dsk)
				elif designs != null and not designs.get_slot_by_id(did).is_empty():
					closet.worn_design[dsk] = did
				else:
					return {"ok": false, "reason": "unknown_design"}
		return {"ok": true}
	)
	if bool(res.get("ok", false)):
		ValleyPocketUiTheme.play_sfx("confirm", self)
		_refresh_player_closet_appearance()
		_sync_harbor_self_appearance()
		if player_actor != null:
			if player_actor.equipped_prop_id == "star_wand":
				player_actor.play_tool_action("star_wand")
			elif player_actor.get("voxel_rig") != null:
				player_actor.voxel_rig.trigger_fitting_reaction("confirm")
		if ui_root != null:
			ui_root.tailor_modal.set_status("穿搭已保存")
			ui_root.refresh_all_views()


func _on_boutique_checkout(cart: Array, eq: Dictionary, ev: Dictionary, wear_now: bool) -> void:
	CabinUi.checkout_fitting_room(self, cart, eq, ev, wear_now)


func _do_talk_weaver() -> void:
	var gate_dk := maxi(clock.get_current_day_key(), clock.high_water_day_key)
	var res := session.commit_op("player", "talk_weaver", func() -> Dictionary:
		return tailor.talk_to_weaver(gate_dk)
	)
	if bool(res.get("ok", false)) and ui_root != null:
		var cnt := int(res.get("talk_count", 1))
		if bool(res.get("fabric_unlocked", false)):
			ui_root.open_dialogue([{"speaker_id": "tailor_zhijin", "text": "谢谢你每天都来陪我聊织布～这批手工织花布料送给你留作纪念哦！（好感 %d/10 已解锁）" % cnt}])
		else:
			ui_root.open_dialogue([{"speaker_id": "tailor_zhijin", "text": "哒哒哒……这匹棉麻织得正顺手，欢迎常来衣坊坐坐呀。（熟络进度 %d/10）" % cnt}])


func _on_design_saved(design_id: String, kind: String, design_name: String, pixels: PackedInt32Array) -> void:
	var res := session.commit_op("player", "save_design", func() -> Dictionary:
		var lm := _require_land_mode(true, true)
		if not bool(lm.get("ok", false)):
			return lm
		return designs.save_slot(design_id, kind, design_name, pixels)
	)
	if bool(res.get("ok", false)):
		ValleyPocketUiTheme.play_sfx("success", self)
		_refresh_player_closet_appearance()
		if world_props != null:
			world_props.sync_m5_world_effects(diving, designs)
		if ui_root != null:
			ui_root.design_modal.set_status("图案已保存")
			ui_root.refresh_all_views()


func _on_design_wear(design_id: String) -> void:
	var target_gid := "canvas_tee"
	var target_slot := "outfit"
	var item_lbl := "自制衣装"
	if ui_root != null and ui_root.design_modal != null:
		if ui_root.design_modal.has_method("get_wear_garment_id"):
			target_gid = String(ui_root.design_modal.call("get_wear_garment_id"))
		if ui_root.design_modal.has_method("get_wear_slot_id"):
			target_slot = String(ui_root.design_modal.call("get_wear_slot_id"))
		if ui_root.design_modal.has_method("get_wear_garment_label"):
			item_lbl = String(ui_root.design_modal.call("get_wear_garment_label"))
	var res := session.commit_op("player", "wear_design", func() -> Dictionary:
		var lm := _require_land_mode(true, true)
		if not bool(lm.get("ok", false)):
			return lm
		if designs.get_slot_by_id(design_id).is_empty():
			return {"ok": false, "reason": "unknown_design"}
		return closet.set_worn_design(design_id, target_gid, target_slot)
	)
	if bool(res.get("ok", false)):
		ValleyPocketUiTheme.play_sfx("confirm", self)
		_refresh_player_closet_appearance()
		if ui_root != null:
			ui_root.design_modal.set_status("已穿到「%s」" % item_lbl)
			ui_root.refresh_all_views()


func _on_design_clear_wear(slot_id: String) -> void:
	var res := session.commit_op("player", "clear_worn_design", func() -> Dictionary:
		var lm := _require_land_mode(true, true)
		if not bool(lm.get("ok", false)):
			return lm
		return closet.set_worn_design("", "", slot_id)
	)
	if bool(res.get("ok", false)):
		ValleyPocketUiTheme.play_sfx("tab", self)
		_refresh_player_closet_appearance()
		if ui_root != null:
			ui_root.design_modal.set_status("已卸下当前部位图案")
			ui_root.refresh_all_views()


func _on_design_ground(design_id: String) -> void:
	var pc := get_player_cell()
	var before := tile_map.get_terrain_revisions()
	var res := session.commit_op("player", "design_ground", func() -> Dictionary:
		var lm := _require_land_mode(false, false)
		if not bool(lm.get("ok", false)):
			return lm
		if not terraforming.has_permit("permit_path_custom"):
			return {"ok": false, "reason": "permit_required"}
		var guard := terraforming.can_terraform_cell("path", pc.x, pc.y, tile_map, Vector2i(-1, -1), _collect_active_npc_cells())
		if not guard.ok:
			return guard
		var old_path := tile_map.get_path(pc.x, pc.y)
		tile_map.set_path(pc.x, pc.y, 0)
		var applied := designs.apply_to_ground(tile_map, pc.x, pc.y, design_id)
		if applied.ok and Strokes.ROAD.has(old_path):
			return BuildMaterials.new(pockets, home).consume_build_materials({Strokes.ROAD[old_path]: -1})
		return applied
	)
	if bool(res.get("ok", false)):
		ValleyPocketUiTheme.play_sfx("confirm", self)
		if ui_root != null:
			ui_root.design_modal.set_status("已铺设地砖图案")
		_sync_terraform({"cells": [pc], "dirty_acres": terraforming.compute_dirty_acres_with_halo(pc.x, pc.y)}, before)
	elif ui_root != null:
		ui_root.design_modal.set_status("请先兑换匠造与花砖铺装许可" if res.get("reason") == "permit_required" else "此处无法铺设图案")


func _on_design_flag(design_id: String) -> void:
	var res := session.commit_op("player", "design_flag", func() -> Dictionary:
		var lm := _require_land_mode(true, false)
		if not bool(lm.get("ok", false)):
			return lm
		return designs.copy_to_island_flag(town_hall, design_id)
	)
	if bool(res.get("ok", false)):
		ValleyPocketUiTheme.play_sfx("success", self)
		if world_props != null:
			world_props.refresh_island_flag(town_hall)
		if ui_root != null:
			ui_root.design_modal.set_status("已设为家园旗帜")
			ui_root.refresh_all_views()


func _open_m5_visitor(vid: String) -> void:
	if vid == "tailor_zhijin":
		_do_talk_weaver()
		return
	if vid == "tailor_fangsha":
		var cur_dk_t := clock.get_current_day_key()
		var hw_dk_t := clock.high_water_day_key
		if tailor.stage == IsleTailorScript.STAGE_OPEN:
			return
		var fangsha_live := cur_dk_t >= hw_dk_t and String(visitors.active_plaza.get("vid", "")) == "tailor_fangsha" and int(visitors.active_plaza.get("dk", -1)) == cur_dk_t
		var visit_id := String(visitors.active_plaza.get("visit_id", ""))
		if fangsha_live and tailor.can_issue_construction_kit(visit_id):
			var kr := session.commit_op("player", "issue_tailor_kit", func() -> Dictionary:
				return tailor.issue_construction_kit_if_eligible(visit_id, cur_dk_t, mailbox)
			)
			if bool(kr.get("ok", false)) and ui_root != null:
				ValleyPocketUiTheme.play_sfx("success", self)
				_sync_world_visual_hooks()
				ui_root.open_dialogue([{"speaker_id": "tailor_fangsha", "text": "谢谢你这么捧场！我和姐姐织锦决定在MaiValley开一家正式的「云锦衣坊」，施工包已经寄到你家信箱啦！"}])
				ui_root.refresh_all_views()


func _do_dig_comm_part(pid: String, cc: Vector2i) -> void:
	if not _is_tool_equipped("shovel"):
		if ui_root != null:
			ui_root.show_toast("请先手持铲子")
		return
	var res := session.commit_op("player", "dig_comm_part", func() -> Dictionary:
		var lm := _require_land_mode(false, false)
		if not bool(lm.get("ok", false)):
			return lm
		return visitors.dig_gull_part(pid, clock.get_current_day_key(), clock.high_water_day_key, tile_map, pockets)
	)
	if bool(res.get("ok", false)):
		player_actor.play_tool_action("dig_shovel", tile_map.cell_center_world(cc.x, cc.y))
		_play_world_foley("wood_tap")
		ValleyPocketUiTheme.play_sfx("confirm", self)
		if world_props != null:
			world_props.sync_active_props(IsleTileMapScript.cell_to_acre(cc.x, cc.y), 1, true)
		if ui_root != null:
			ui_root.show_toast("挖出一枚「通讯器零件」（已收集 %d / 5）！" % visitors.count_valid_gull_parts(pockets))
			ui_root.refresh_all_views()
	elif ui_root != null and String(res.get("reason", "")) == "pocket_full":
		ui_root.show_toast("口袋已满，请先留出一格空位")


func _on_visitor_buy_stall_item(stock_idx: int) -> void:
	_guard_clock_before_economic_op()
	var res := session.commit_op("player", "tailor_stall_buy", func() -> Dictionary:
		var lm := _require_land_mode(false, false)
		if not bool(lm.get("ok", false)):
			return lm
		var cur_dk := clock.get_current_day_key()
		var hw_dk := clock.high_water_day_key
		if cur_dk < hw_dk:
			return {"ok": false, "reason": "clock_rolled_back"}
		if String(visitors.active_plaza.get("vid", "")) != "tailor_fangsha" or int(visitors.active_plaza.get("dk", -1)) != cur_dk:
			return {"ok": false, "reason": "visitor_not_present"}
		var vid_now := String(visitors.active_plaza.get("visit_id", ""))
		return tailor.buy_from_stall(stock_idx, vid_now, closet, wallet, town_hall)
	)
	if bool(res.get("ok", false)):
		ValleyPocketUiTheme.play_sfx("confirm", self)
		if ui_root != null:
			ui_root.show_toast("已购入并存入衣橱！（摊位累计 %s G）" % IsleWalletScript.format_number(int(res.get("stall_spent_bells", 0))))
			ui_root.refresh_all_views()
	elif ui_root != null:
		var rr := String(res.get("reason", ""))
		if rr == "clock_rolled_back" or rr == "visitor_not_present":
			ui_root.show_toast("纺纱今日暂未在广场摆摊")
		elif rr == "already_owned":
			ui_root.show_toast("衣橱里已有同款同色衣物啦")
		else:
			ui_root.show_toast("随身 G 不足")


# ==============================================================================
# M6: Island Star Rating, Saturday Acoustic Concert, Jukebox & Home Aesthetics
# ==============================================================================

func _sync_m6_concert_stage(force: bool = false) -> void:
	if world_props == null or clock == null or concert == null:
		return
	var on_tour := is_away_from_main_island()
	var cur_dk := clock.get_current_day_key()
	var hw_dk := clock.high_water_day_key
	var hr := int(clock.get_datetime().get("hour", 10))
	var rb := clock.is_clock_rolled_back()
	var perf_now := _live_song_steps_left > 0
	var active := (not on_tour) and (not (villagers != null and villagers.manager_only)) and concert.is_xian_on_plaza(cur_dk, hw_dk, hr, rb, perf_now)
	var playing := active and (perf_now or concert.is_concert_window_open(cur_dk, hw_dk, hr, rb))
	var sig := "%s|%s|%d" % [str(active), str(playing), villagers.get_villager_count() if villagers != null else 0]
	if force or sig != _last_concert_stage_sig:
		_last_concert_stage_sig = sig
		world_props.sync_m6_concert_stage(active, playing, villagers, autonomy)


static func _compile_song_freqs(sdef: Dictionary) -> Array[float]:
	## Compiles 16-bar scale-degree `bars` + `root_hz` into exact 64-step acoustic guitar frequencies (0.0 = rest).
	const MAJOR_SEMITONES := [0, 2, 4, 5, 7, 9, 11, 12, 14, 16]
	var out: Array[float] = []
	var root_hz := float(sdef.get("root_hz", 261.63))
	var bars_v: Variant = sdef.get("bars", [])
	if bars_v is Array:
		for bar in (bars_v as Array):
			if bar is Array:
				for deg_v in (bar as Array):
					var deg := int(deg_v)
					if deg < 0:
						out.append(0.0)
					else:
						var semi: int = MAJOR_SEMITONES[clampi(deg, 0, MAJOR_SEMITONES.size() - 1)]
						out.append(root_hz * pow(2.0, float(semi) / 12.0))
	if out.is_empty():
		out = [root_hz, root_hz * 1.25, root_hz * 1.5, root_hz * 2.0]
	return out


func _tick_m6_outdoor_runtime(delta: float, pc: Vector2i, on_tour_live: bool) -> void:
	if not on_tour_live:
		_sync_m6_concert_stage(false)
		# P1-03: Sprinting flower trample commits atomically through session.commit_op (strictly honors read_only & rollback!).
		if player_controller != null and player_controller.is_running() and pc != _last_sprint_cell:
			_last_sprint_cell = pc
			if session != null and not session.read_only and not session.commit_unknown_locked and IsleIslandEvalScript.can_trample_flower_at(tile_map, pc.x, pc.y):
				var tr_res := session.commit_op("player", "trample_flower", func() -> Dictionary:
					var tr := IsleIslandEvalScript.try_trample_flower_at(tile_map, pc.x, pc.y, true)
					if not bool(tr.get("trampled", false)):
						return {"ok": false, "reason": String(tr.get("reason", "not_trampled"))}
					tr["ok"] = true
					return tr
				)
				if bool(tr_res.get("ok", false)) and world_props != null:
					world_props.sync_active_props(IsleTileMapScript.cell_to_acre(pc.x, pc.y), 1, true)
		elif player_controller == null or not player_controller.is_running():
			_last_sprint_cell = pc

	# Live Plaza Acoustic Guitar 16-bar Sequencer (P1-04: settles atomically upon final 64th note!)
	if not on_tour_live and _live_song_steps_left > 0 and not _live_song_freqs.is_empty():
		var step_dur := 60.0 / maxf(60.0, _live_song_bpm) * 0.5
		_live_song_acc += delta
		if _live_song_acc >= step_dur:
			_live_song_acc -= step_dur
			var freq: float = _live_song_freqs[_live_song_step_idx % _live_song_freqs.size()]
			if freq > 1.0:
				var is_bass := (_live_song_step_idx % 4 == 0)
				var ctx: Node = game if (game != null and game.is_inside_tree()) else self
				ValleyToyboxSfxScript.play_acoustic_guitar_note(freq, step_dur * 1.45, is_bass, ctx)
			_live_song_step_idx += 1
			_live_song_steps_left -= 1
			if _live_song_steps_left <= 0:
				finish_live_concert_op()


func _ensure_indoor_jukebox_midi() -> ValleyMidiSequencerScript:
	if _indoor_jukebox_midi != null and is_instance_valid(_indoor_jukebox_midi):
		return _indoor_jukebox_midi
	_indoor_jukebox_midi = ValleyMidiSequencerScript.new()
	_indoor_jukebox_midi.name = "IndoorJukeboxMidi"
	_indoor_jukebox_midi.ambient_director_enabled = false
	_indoor_jukebox_midi.loop_enabled = true
	_indoor_jukebox_midi.master_volume_db = -4.5
	add_child(_indoor_jukebox_midi)
	_indoor_jukebox_midi.set_process(false)
	_indoor_jukebox_midi.step_16_pulsed.connect(_on_indoor_jukebox_step_16_pulsed)
	return _indoor_jukebox_midi


var _indoor_jukebox_muffled: bool = false


func _house_has_any_jukebox() -> bool:
	if home == null:
		return false
	for rid in home.get_unlocked_rooms():
		var rd: Dictionary = home.rooms.get(rid, {}) as Dictionary
		for it_v in (rd.get("items", []) as Array):
			if it_v is Dictionary and _is_jukebox_item(String((it_v as Dictionary).get("id", ""))):
				return true
	return false


func _room_has_jukebox(room_items: Array) -> bool:
	for it_v in room_items:
		if it_v is Dictionary and _is_jukebox_item(String((it_v as Dictionary).get("id", ""))):
			return true
	return false


func _apply_indoor_jukebox_room_acoustics(seq: ValleyMidiSequencerScript, room_items: Array) -> void:
	var in_room := _room_has_jukebox(room_items)
	var in_house := in_room or _house_has_any_jukebox()
	# Muffle through interior doorway (2800 Hz LPF + -8.0 dB) only when a speaker exists in another room!
	var want_muffle := (in_house and not in_room)
	seq.master_volume_db = -8.0 if want_muffle else -4.5
	if want_muffle != _indoor_jukebox_muffled:
		_indoor_jukebox_muffled = want_muffle
		ValleyMidiSequencerScript.set_music_indoor_muffle(want_muffle)


func _stop_indoor_jukebox_midi() -> void:
	if _indoor_jukebox_midi != null and is_instance_valid(_indoor_jukebox_midi) and _indoor_jukebox_midi.is_playing:
		_indoor_jukebox_midi.stop_playback()
	if _indoor_jukebox_muffled:
		_indoor_jukebox_muffled = false
		ValleyMidiSequencerScript.set_music_indoor_muffle(false)
	_indoor_jukebox_id = ""
	_indoor_jukebox_mode = ""


func _resolve_room_jukebox_arrangement(room_items: Array) -> String:
	if concert != null:
		var pref_m := String(concert.get("active_arrangement_mode")).strip_edges()
		if ValleyMidiSequencerScript.is_valid_arrangement_mode(pref_m) and pref_m != "chamber_original":
			return pref_m
	var has_music_box := false
	var has_full_player := false
	for it_v in room_items:
		if it_v is Dictionary:
			var iid := String((it_v as Dictionary).get("id", ""))
			if iid == "toy_winter_music_box":
				has_music_box = true
			elif _is_jukebox_item(iid):
				has_full_player = true
	if has_music_box and not has_full_player:
		return "rainy_music_box"
	if concert != null:
		var fallback_m := String(concert.get("active_arrangement_mode")).strip_edges()
		if ValleyMidiSequencerScript.is_valid_arrangement_mode(fallback_m):
			return fallback_m
	return "chamber_original"


func _on_indoor_jukebox_step_16_pulsed(step_idx: int, root_hz: float) -> void:
	_indoor_jukebox_step = step_idx + 1
	if gyroids == null or not is_interior_active() or interior_stage.site_id != "home:player" or db == null:
		return
	var ctx: Node = game if (game != null and game.is_inside_tree()) else self
	var room_items = interior_stage.get_room_items()
	if room_items.is_empty():
		return
	var trig := gyroids.evaluate_music_step(step_idx, {"root_hz": root_hz}, room_items, db, ctx)
	for tv in trig:
		IsleWorldPropsScript.pulse_gyroid_node(interior_stage.get_furniture_node(String(tv.get("uid", ""))), step_idx)


func _tick_indoor_jukebox_audio(delta: float) -> void:
	# P2-04: Home jukebox & musical Gyroids ONLY play inside the player's own house!
	if not is_interior_active() or interior_stage.site_id != "home:player" or db == null:
		_stop_indoor_jukebox_midi()
		return
	var ctx: Node = game if (game != null and game.is_inside_tree()) else self
	var room_items = interior_stage.get_room_items()
	var target_mode := _resolve_room_jukebox_arrangement(room_items)
	# G3 Desktop-only custom .mid runtime playback (strictly runtime-only active_custom_midi_path; NEVER persisted into active_indoor_song_id!)
	var custom_mid_path := String(concert.get("active_custom_midi_path")).strip_edges() if concert != null else ""
	if not custom_mid_path.is_empty() and ValleyMidiSequencerScript.is_custom_midi_supported():
		var seq_c := _ensure_indoor_jukebox_midi()
		var custom_key := "custom:" + custom_mid_path
		if not seq_c.is_playing or _indoor_jukebox_id != custom_key:
			var cp_res := seq_c.play_user_custom_midi(custom_mid_path, target_mode, false)
			if bool(cp_res.get("ok", false)):
				_indoor_jukebox_id = custom_key
				_indoor_jukebox_mode = target_mode
			else:
				concert.clear_active_custom_midi()
				_indoor_jukebox_id = ""
		elif _indoor_jukebox_mode != target_mode:
			seq_c.set_arrangement_mode(target_mode)
			_indoor_jukebox_mode = target_mode
		if seq_c.is_playing and _indoor_jukebox_id == custom_key:
			_apply_indoor_jukebox_room_acoustics(seq_c, room_items)
			var rem_c := clampf(delta, 0.0, 2.0)
			while rem_c > 0.0001:
				var sl_c := minf(rem_c, 0.05)
				seq_c.advance_playback(sl_c)
				rem_c -= sl_c
			return
	if concert != null and not concert.active_indoor_song_id.is_empty():
		var sid := concert.active_indoor_song_id
		var sdef := db.get_song_def(sid)
		if not sdef.is_empty():
			var midi_path := ValleyMidiSequencerScript.get_vinyl_midi_path(sid)
			if FileAccess.file_exists(midi_path):
				var seq := _ensure_indoor_jukebox_midi()
				if not seq.is_playing or _indoor_jukebox_id != sid:
					var parsed := ValleyMidiSequencerScript.load_midi_file(midi_path)
					if bool(parsed.get("ok", false)):
						var song_doc := parsed.duplicate(false)
						song_doc["root_hz"] = float(sdef.get("root_hz", parsed.get("root_hz", 261.63)))
						seq.loop_enabled = true
						seq.start_loaded_song(song_doc, target_mode, false)
						_indoor_jukebox_id = sid
						_indoor_jukebox_mode = target_mode
				elif _indoor_jukebox_mode != target_mode:
					seq.set_arrangement_mode(target_mode)
					_indoor_jukebox_mode = target_mode
				if seq.is_playing:
					_apply_indoor_jukebox_room_acoustics(seq, room_items)
					var rem := clampf(delta, 0.0, 2.0)
					while rem > 0.0001:
						var sl := minf(rem, 0.05)
						seq.advance_playback(sl)
						rem -= sl
					return
			# Fallback only if external song lacks a .mid asset
			if _indoor_jukebox_id != sid or _indoor_jukebox_freqs.is_empty():
				_indoor_jukebox_id = sid
				_indoor_jukebox_freqs = _compile_song_freqs(sdef)
			var bpm := float(int(sdef.get("bpm", 96)))
			var step_dur := 60.0 / maxf(60.0, bpm) * 0.5
			_indoor_jukebox_acc += delta
			if _indoor_jukebox_acc >= step_dur:
				_indoor_jukebox_acc -= step_dur
				var cur_step := _indoor_jukebox_step
				var freq: float = _indoor_jukebox_freqs[cur_step % _indoor_jukebox_freqs.size()]
				if freq > 1.0:
					ValleyToyboxSfxScript.play_acoustic_guitar_note(freq, step_dur * 1.35, cur_step % 4 == 0, ctx)
				if gyroids != null:
					var trig := gyroids.evaluate_music_step(cur_step, sdef, room_items, db, ctx)
					for tv in trig:
						IsleWorldPropsScript.pulse_gyroid_node(interior_stage.get_furniture_node(String(tv.get("uid", ""))), cur_step)
				_indoor_jukebox_step += 1
			return
	_stop_indoor_jukebox_midi()
	# Ambient 96 BPM pulse for unmuted indoor gyroids even when jukebox is quiet!
	if gyroids != null and not room_items.is_empty():
		_indoor_gyroid_acc += delta
		var amb_dur := 60.0 / 96.0 * 0.5
		if _indoor_gyroid_acc >= amb_dur:
			_indoor_gyroid_acc -= amb_dur
			var trig2 := gyroids.evaluate_music_step(_indoor_gyroid_step, {"root_hz": 261.63}, room_items, db, ctx)
			for tv2 in trig2:
				IsleWorldPropsScript.pulse_gyroid_node(interior_stage.get_furniture_node(String(tv2.get("uid", ""))), _indoor_gyroid_step)
			_indoor_gyroid_step += 1


func _start_live_song_playback(song_id: String) -> void:
	if db == null:
		return
	var sdef := db.get_song_def(song_id)
	if sdef.is_empty():
		return
	_live_song_id = song_id
	_live_song_freqs = _compile_song_freqs(sdef)
	_live_song_bpm = float(int(sdef.get("bpm", 96)))
	_live_song_step_idx = 0
	_live_song_steps_left = _live_song_freqs.size()
	_live_song_acc = 0.0
	if world_props != null:
		_sync_m6_concert_stage(true)


func _cancel_live_concert_runtime() -> void:
	## Stops in-progress live concert audio/state cleanly without premature settlement (e.g., departing on Mystery Tour).
	_live_song_id = ""
	_live_song_steps_left = 0
	_live_song_step_idx = 0
	_live_song_acc = 0.0
	_live_song_freqs.clear()
	_pending_concert_req.clear()


func _open_musician_xian_interaction() -> void:
	if concert == null or clock == null:
		return
	var cur_dk := clock.get_current_day_key()
	var hw_dk := clock.high_water_day_key
	var hr := int(clock.get_datetime().get("hour", 10))
	var rb := clock.is_clock_rolled_back()
	if _live_song_steps_left <= 0 and not concert.is_concert_window_open(cur_dk, hw_dk, hr, rb):
		if ui_root != null:
			var msg := "时钟回拨期间暂不能点歌演出哦，恢复正常时间后再来找我吧。" if rb else "午安呀，我正在广场给木吉他调音～傍晚 18:00 音乐会正式开场，到时候记得来找我点歌！"
			ui_root.open_dialogue([{"speaker_id": "musician_xian", "text": msg}])
		return
	if ui_root != null:
		ui_root.open_concert("live_concert")


func claim_golden_can_diy_op() -> Dictionary:
	if island_eval == null or session == null:
		return {"ok": false, "reason": "missing_dep"}
	var res := session.commit_op("player", "claim_golden_can_diy", func() -> Dictionary:
		return island_eval.grant_golden_can_if_eligible(tile_map, diy, nook_miles)
	)
	if bool(res.get("ok", false)) and not bool(res.get("already_granted", false)):
		ValleyPocketUiTheme.play_sfx("success", self)
		if ui_root != null:
			ui_root.show_toast("花木繁茂！已学会「金色浇水壶」手作配方")
			ui_root.refresh_all_views()
	return res


func perform_concert_op(req_mode: String = "title", arg: String = "song_01", finish_immediately: bool = false) -> Dictionary:
	## P1-04 & P1-05: Validates eligibility & starts live 64-step plaza performance FIRST (keeping Xian + stage active!),
	## then commits debut/vinyl/Designer unlock atomically upon song completion or explicit curtain-call skip!
	_guard_clock_before_economic_op()
	var lm := _require_land_mode(false, false)
	if not bool(lm.get("ok", false)):
		return lm
	if _live_song_steps_left > 0 or not _pending_concert_req.is_empty():
		return {"ok": false, "reason": "concert_already_performing"}
	var cur_dk := clock.get_current_day_key()
	var hw_dk := clock.high_water_day_key
	var hr := int(clock.get_datetime().get("hour", 20))
	var rb := clock.is_clock_rolled_back()
	var prep := concert.prepare_concert_request(req_mode, arg, cur_dk, hw_dk, hr, session.world_seed, db, rb)
	if not bool(prep.get("ok", false)):
		if ui_root != null:
			var rr := String(prep.get("reason", ""))
			var emsg := "18:00 后才能点歌演出哦" if rr == "concert_not_open" else ("回拨时钟期间暂无法点歌" if rr == "clock_rolled_back" else "广场音乐会尚未筹备完成")
			ui_root.show_toast(emsg)
		return prep

	var sid := String(prep.get("song_id", "song_01"))
	var sdef := prep.get("song", {}) as Dictionary
	var s_title := String(sdef.get("title", sid))
	_pending_concert_req = {
		"mode": req_mode,
		"arg": arg,
		"song_id": sid,
		"title": s_title,
	}
	_start_live_song_playback(sid)
	_sync_main_island_npcs()
	ValleyPocketUiTheme.play_sfx("confirm", self)
	if ui_root != null:
		ui_root.refresh_all_views()
	if finish_immediately:
		return finish_live_concert_op()
	return {"ok": true, "performing": true, "song_id": sid, "title": s_title, "steps": _live_song_steps_left}


func finish_live_concert_op() -> Dictionary:
	## Atomically settles the currently performing live concert (final 64th step OR explicit skip/curtain call).
	if _pending_concert_req.is_empty():
		_cancel_live_concert_runtime()
		return {"ok": false, "reason": "no_pending_concert"}
	_guard_clock_before_economic_op()
	var req := _pending_concert_req.duplicate(true)
	_live_song_steps_left = 0
	_live_song_acc = 0.0
	_pending_concert_req.clear()

	var cur_dk := clock.get_current_day_key()
	var hw_dk := clock.high_water_day_key
	var hr := int(clock.get_datetime().get("hour", 20))
	var rb := clock.is_clock_rolled_back()
	var locked_sid := String(req.get("song_id", "song_01"))
	var res := session.commit_op("player", "concert_request", func() -> Dictionary:
		# P1-04: Always settle the EXACT locked song_id that was played (never re-roll random/mood across day change!)
		return concert.perform_concert_request(
			"title",
			locked_sid,
			cur_dk, hw_dk, hr, session.world_seed, db, pockets, mailbox, island_eval, onboarding, nook_miles, rb, true
		)
	)
	if bool(res.get("ok", false)):
		ValleyPocketUiTheme.play_sfx("success", self)
		var s_title := String(res.get("title", req.get("title", "")))
		if bool(res.get("record_granted", false)) and thumb_baker != null and thumb_baker.has_method("queue_bake_item"):
			thumb_baker.call("queue_bake_item", String(res.get("record_id", "")), "")
		_sync_main_island_npcs()
		_sync_m6_concert_stage(true)
		_sync_world_visual_hooks()
		if ui_root != null:
			var st_msg := "「%s」演奏落幕！" % s_title
			if bool(res.get("record_granted", false)):
				st_msg += "（获赠实体黑胶%s）" % ("已寄信箱" if String(res.get("delivered_to", "")) == "mailbox" else "已入口袋")
			if bool(res.get("debut_completed", false)):
				st_msg = "首场音乐会圆满落幕！岛屿规划师 App 已解锁！"
			ui_root.show_toast(st_msg)
			ui_root.refresh_all_views()
	elif ui_root != null:
		var rr := String(res.get("reason", ""))
		var emsg := "回拨时钟期间暂无法完成演出结算" if rr == "clock_rolled_back" else "演出结算失败"
		ui_root.show_toast(emsg)
	return res



func register_jukebox_record_op(pocket_slot: int) -> Dictionary:
	var res := session.commit_op("player", "register_jukebox_record", func() -> Dictionary:
		return concert.register_record_from_pocket(pocket_slot, pockets, db)
	)
	if bool(res.get("ok", false)):
		ValleyPocketUiTheme.play_sfx("confirm", self)
		if ui_root != null:
			ui_root.refresh_all_views()
	return res


func _find_pocket_record_slots() -> Array[int]:
	var out: Array[int] = []
	if pockets == null or db == null:
		return out
	for si in range(pockets.capacity):
		var sd := pockets.get_slot(si)
		if not sd.is_empty() and db.item_has_tag(String(sd.get("id", "")), "music_record"):
			out.append(si)
	return out


func _open_home_jukebox_picker(item_id: String) -> bool:
	if ui_root == null or concert == null or db == null:
		return false
	var rec_slots := _find_pocket_record_slots()
	if concert.jukebox_tracks.is_empty() and rec_slots.is_empty():
		return false
	var choices: Array = []
	if not rec_slots.is_empty():
		choices.append({"id": "register_pocket", "label": "收录口袋唱片"})
	if not concert.active_indoor_song_id.is_empty():
		choices.append({"id": "stop", "label": "停止播放"})
	for sid in concert.jukebox_tracks:
		var sdef := db.get_song_def(sid)
		var title := String(sdef.get("title", sid))
		var genre := String(sdef.get("genre", ""))
		var prefix := "♪ " if sid == concert.active_indoor_song_id else ""
		var lbl := "%s%s · %s" % [prefix, title, genre] if not genre.is_empty() else (prefix + title)
		choices.append({"id": "play:" + sid, "label": lbl})
	var head_line := "还没有点播唱片。"
	if not concert.active_indoor_song_id.is_empty():
		var cur_def := db.get_song_def(concert.active_indoor_song_id)
		head_line = "♪ %s · %s" % [String(cur_def.get("title", concert.active_indoor_song_id)), String(cur_def.get("genre", "黑胶"))]
	ui_root.open_dialogue([{
		"speaker_id": "",
		"speaker_name": db.get_item_name(item_id),
		"text": head_line,
		"choices": choices,
	}], func(cid: String) -> void:
		if cid == "register_pocket":
			var added_cnt := 0
			for si in range(pockets.capacity - 1, -1, -1):
				var sd_r := pockets.get_slot(si)
				if not sd_r.is_empty() and db.item_has_tag(String(sd_r.get("id", "")), "music_record"):
					if bool(register_jukebox_record_op(si).get("ok", false)):
						added_cnt += 1
			if added_cnt > 0:
				ui_root.show_toast("已收录 %d 张黑胶唱片" % added_cnt)
			_open_home_jukebox_picker(item_id)
		elif cid == "stop":
			play_jukebox_song_op("")
		elif cid.begins_with("play:"):
			var target_sid := cid.substr("play:".length())
			if bool(play_jukebox_song_op(target_sid).get("ok", false)) and player_actor != null:
				player_actor.show_pixel_bubble("music", "", 2.4)
	)
	return true


func play_jukebox_song_op(song_id: String) -> Dictionary:
	var res := session.commit_op("player", "play_jukebox_song", func() -> Dictionary:
		return concert.set_active_indoor_song(song_id)
	)
	if bool(res.get("ok", false)):
		_stop_indoor_jukebox_midi()
		_indoor_jukebox_step = 0
		_indoor_jukebox_acc = 0.0
		ValleyPocketUiTheme.play_sfx("confirm", self)
		if ui_root != null:
			ui_root.refresh_all_views()
	return res





# ==============================================================================
# M7: 3D Island Designer Terraforming, Mendelian Flowers, 2.0 Farming/Cooking,
#     Rainy-Day Musical Gyroids & 3★ Seaside Café ("潮音咖啡角" · 焙豆)
# ==============================================================================

func _get_native_flower_species() -> String:
	if tile_map != null:
		var nf := String(tile_map.native_flower).strip_edges().to_lower()
		if not nf.is_empty():
			return nf
	return "rose"


func _collect_active_npc_cells() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if world_props == null:
		return out
	for nid_v in world_props._npc_actors.keys():
		var act := world_props._npc_actors[nid_v] as ValleyResidentActor
		if act != null and is_instance_valid(act):
			out.append(IsleTileMapScript.world_to_cell(act.current_anchor_pos.x, act.current_anchor_pos.z))
	return out


func _deactivate_terraforming_helmet() -> void:
	_flush_terraform_visuals()
	terraform_strokes = Strokes.new()
	_set_build_grid(false, Vector2i(-1, -1))
	_terraform_hover_cell = Vector2i(-1, -1)
	if terraforming != null and terraforming.helmet_on:
		terraforming.force_helmet_off()
	if world_props != null:
		world_props.update_terraform_cursor(false, Vector2i(-1, -1), "build", 0)
	if ui_root != null:
		ui_root.sync_terraforming_bar(false, false)


func _set_build_grid(active: bool, c: Vector2i) -> void:
	if terrain_chunks == null or terrain_chunks.mat_ground == null:
		return
	var mat := terrain_chunks.mat_ground
	if mat.get_shader_parameter("show_build_grid") != active:
		mat.set_shader_parameter("show_build_grid", active)
	if active:
		var wp := tile_map.cell_center_world(c.x, c.y) if tile_map.in_bounds(c.x, c.y) else Vector3(9999, 0, 9999)
		mat.set_shader_parameter("hovered_cell_center", Vector2(wp.x, wp.z))


func _tick_m7_outdoor_runtime(pc: Vector2i, on_tour_live: bool) -> void:
	if terraforming == null or world_props == null:
		return
	world_props.hero = player_actor
	var wet := is_currently_raining()
	if wet != world_props.raining:
		world_props.raining = wet
		world_props.sync_active_props(IsleTileMapScript.cell_to_acre(pc.x, pc.y), 1, true)
	var show_tf := terraforming.helmet_on and (ui_root == null or not ui_root.is_modal_open("outdoor_decor_ui")) and (not on_tour_live) and (swim_state == null or not swim_state.is_in_water())
	var decor := ui_root != null and ui_root.is_modal_open("outdoor_decor_ui")
	_set_build_grid(show_tf or decor, ui_root.outdoor_decor_ui._cand_cell if decor else _terraform_hover_cell)
	if not show_tf:
		world_props.update_terraform_cursor(false, Vector2i(-1, -1), "build", 0)
		if ui_root != null:
			ui_root.sync_terraforming_bar(false, false)
		return
	var tc := _terraform_hover_cell if (_terraform_hover_cell.x >= 0 and tile_map.in_bounds(_terraform_hover_cell.x, _terraform_hover_cell.y)) else (pc + _get_facing_cell_dir())
	var op_chk := "path"
	if terraforming.active_mode == "water":
		op_chk = terraforming.water_op
	elif terraforming.active_mode == "chamfer":
		op_chk = "chamfer"
	elif terraforming.active_mode == "cliff":
		op_chk = "cliff_up" if terraforming.cliff_raise else "cliff_down"
	var chk := terraforming.can_terraform_cell(op_chk, tc.x, tc.y, tile_map, pc, _collect_active_npc_cells())
	var ok_c := bool(chk.get("ok", false))
	var sk := "blocked"
	if ok_c:
		sk = "carve" if (terraforming.active_mode == "water" and not tile_map.is_freshwater_cell(tc.x, tc.y)) else "build"
	var cmask := terraform_strokes.corner if op_chk == "chamfer" else 0
	world_props.update_terraform_cursor(true, tc, sk, cmask)
	if ui_root != null:
		ui_root.sync_terraforming_bar(true, ok_c)
		var g := tile_map.get_ground(tc.x, tc.y)
		if op_chk == "water":
			op_chk = "carve_freshwater" if g == IsleTileMapScript.Ground.GRASS else "reclaim_grass"
		ui_root.terraforming_bar.sync_stock(pockets, home, op_chk, g, terraforming.selected_path_kind)


func _on_terraform_mode_selected(mode: String) -> void:
	if terraforming == null:
		return
	terraforming.set_active_mode(mode)
	if ui_root != null and ui_root.has_modal_built("terraforming_bar"):
		ui_root.terraforming_bar.queue_redraw()


func _on_terraform_path_selected(path_kind: int, design_slot: int = 0) -> void:
	if terraforming == null:
		return
	terraforming.set_selected_path(path_kind, design_slot)
	if ui_root != null and ui_root.has_modal_built("terraforming_bar"):
		ui_root.terraforming_bar.queue_redraw()


func toggle_terraforming_helmet_op(force_state: int = -1) -> Dictionary:
	if terraforming == null or session == null:
		return {"ok": false, "reason": "missing_dep"}
	var want_enable := (force_state == 1) or (force_state == -1 and not terraforming.helmet_on)
	if want_enable and (_is_player_resting() or _is_player_seated()):
		if ui_root != null:
			ui_root.show_toast("需先起身")
		return {"ok": false, "reason": "player_resting"}
	var on_t := is_away_from_main_island()
	var in_i := (is_interior_active())
	var sw_n := (swim_state != null and swim_state.is_in_water())
	var res := session.commit_op("player", "toggle_terraform_helmet", func() -> Dictionary:
		return terraforming.toggle_helmet(island_eval, onboarding, on_t, in_i, sw_n, force_state)
	)
	if bool(res.get("ok", false)):
		ValleyPocketUiTheme.play_sfx("confirm" if terraforming.helmet_on else "close", self)
		if not terraforming.helmet_on:
			_deactivate_terraforming_helmet()
		else:
			if ui_root != null:
				ui_root.close_all_modals()
				ui_root.sync_terraforming_bar(true, true)
			if camera_rig != null:
				camera_rig.set_follow_actor(false)
	elif ui_root != null:
		var rr := String(res.get("reason", ""))
		if rr == "designer_locked" or rr == "designer_app_locked":
			ui_root.show_toast("尚未解锁施工")
		else:
			ui_root.show_toast("仅限户外陆地")
	return res


func _build_command(command: String) -> void:
	match command:
		"toggle":
			if not is_building_place_mode():
				toggle_terraforming_helmet_op()
		"decor":
			if terraforming.helmet_on and toggle_terraforming_helmet_op(0).ok:
				ui_root.open_outdoor_workbench()
		"undo", "redo":
			if terraforming.helmet_on and _require_land_mode(false, false).ok:
				var before := tile_map.get_terrain_revisions()
				var res := terraform_strokes.replay(self, command == "redo")
				if res.ok:
					_sync_terraform(res, before)
				var error: Dictionary = res.skipped if res.ok else res
				if not error.is_empty():
					_terraform_error(error)


func _sync_terraform(res: Dictionary, before: Vector3i) -> void:
	if tile_nav != null:
		# 路面只影响通行成本。按地图的分区版本刷新，保留已有连通表。
		tile_nav._ensure_synced()
	if sea_field != null and not tile_map.is_lake() and res.get("sea_changed", false):
		sea_field.rebuild(tile_map, tile_nav)
	var drawing := terraform_strokes.drawing
	# 同帧可再次拾取地形。道路和倒角不会改变碰撞行。
	if drawing and terrain_chunks != null and before.y != tile_map.nav_revision:
		for cell: Vector2i in res.cells:
			terrain_chunks.patch_terraform_colliders(cell)

	if _terraform_map_id != tile_map.get_instance_id():
		_terraform_map_id = tile_map.get_instance_id()
		_terraform_cells.clear()
		_terraform_acres.clear()
	if _terraform_cells.is_empty():
		_terraform_before = before
		if drawing:
			# 等本帧输入和悬停拾取全部完成，再提交去重后的区块和纹理。
			get_tree().create_timer(0.0).timeout.connect(_flush_terraform_visuals)
	elif before != _terraform_after:
		_terraform_before = Vector3i(-1, -1, -1)
	_terraform_after = tile_map.get_terrain_revisions()
	for cell: Vector2i in res.cells:
		_terraform_cells[cell] = true
		_terraform_last_cell = cell
	for acre: Vector2i in res.dirty_acres:
		_terraform_acres[acre] = true
	if not drawing:
		_flush_terraform_visuals()


func _flush_terraform_visuals() -> void:
	if _terraform_cells.is_empty() or _shutdown_done:
		return
	var start := Time.get_ticks_usec()
	var cells := _terraform_cells.keys()
	var acres := _terraform_acres.keys()
	_terraform_cells.clear()
	_terraform_acres.clear()
	if _terraform_map_id != tile_map.get_instance_id() or (terrain_chunks != null and terrain_chunks.tile_map != tile_map):
		last_terraform_refresh = {"frame": Engine.get_process_frames(), "skipped_reason": "map_changed"}
		return
	var rebuilt := 0
	if terrain_chunks != null:
		terrain_chunks.patch_grid_data_cells(cells)
		for ac: Vector2i in acres:
			terrain_chunks.rebuild_acre(ac.x, ac.y)
			rebuilt += 1
	if world_props != null:
		world_props.sync_active_props(IsleTileMapScript.cell_to_acre(_terraform_last_cell.x, _terraform_last_cell.y), 1, true)
		world_props.sync_m5_world_effects(diving, designs)
	if ui_root != null and ui_root.hud != null:
		var stale := _terraform_after != tile_map.get_terrain_revisions()
		ui_root.hud.rebuild_minimap_texture(stale, cells, _terraform_before)
	terraform_refresh_count += 1
	last_terraform_refresh = {"frame": Engine.get_process_frames(), "cells": cells.size(), "rebuilt_acres": rebuilt,
		"elapsed_us": Time.get_ticks_usec() - start}


func terraform_apply_op(target_cell: Vector2i = Vector2i(-1, -1), cliff_raise: bool = true, chamfer_bit: int = 0) -> Dictionary:
	if _is_player_resting() or _is_player_seated():
		return {"ok": false, "reason": "player_resting"}
	var lm := _require_land_mode(false, false)
	if not bool(lm.get("ok", false)):
		return lm
	if terraforming == null or not terraforming.helmet_on:
		return {"ok": false, "reason": "helmet_off"}
	var pc := get_player_cell()
	var tc := target_cell if target_cell.x >= 0 else (_terraform_hover_cell if (_terraform_hover_cell.x >= 0 and tile_map.in_bounds(_terraform_hover_cell.x, _terraform_hover_cell.y)) else (pc + _get_facing_cell_dir()))
	var before := tile_map.get_terrain_revisions()
	var res := terraform_strokes.apply(self, tc, cliff_raise, chamfer_bit if chamfer_bit != 0 else terraform_strokes.corner)
	if res.ok:
		var op_k := String(res.op)
		var rb_t0 := Time.get_ticks_usec()
		_sync_terraform(res, before)
		if terraform_strokes.drawing:
			res.visuals_queued = true
		else:
			res.rebuild_ms = float(Time.get_ticks_usec() - rb_t0) / 1000.0
		if world_props != null:
			world_props.spawn_terraform_puff(tile_map.cell_center_world(tc.x, tc.y), op_k in ["carve_water", "carve_waterfall", "carve_sea"])
		_play_world_foley("water_plop" if op_k in ["carve_water", "carve_waterfall"] else "wood_tap")
		ValleyPocketUiTheme.play_sfx("confirm", self)
	elif res.get("reason") not in ["stroke_layer", "unchanged"]:
		_terraform_error(res)
	return res


func _terraform_error(res: Dictionary) -> void:
	if world_props != null:
		world_props.trigger_terraform_blocked_shake()
	ValleyPocketUiTheme.play_sfx("deny", self)
	if ui_root != null:
		var rr := String(res.get("reason", ""))
		if rr == "missing_material": ui_root.show_toast("缺少 %s ×%d" % [db.get_item_name(res.item), res.missing])
		elif rr == "storage_full": ui_root.show_toast("请先腾出口袋或仓库空间")
		elif rr == "no_history": ui_root.show_toast("暂无可回放的施工")
		elif rr == "permit_required": ui_root.show_toast("需先兑换施工许可")
		elif rr == "max_cliff_tier_reached": ui_root.show_toast("已达最高层")
		elif rr == "water_retaining_wall": ui_root.show_toast("需先填平上方水域")
		elif rr == "building_footprint_locked": ui_root.show_toast("建筑范围不可施工")
		elif rr == "bridge_abutment_locked" or rr == "incline_access_locked": ui_root.show_toast("桥坡范围不可施工")
		elif rr == "plaza_protected" or rr == "landmark_protected": ui_root.show_toast("地标范围不可改造")
		elif rr == "occupied_by_placement": ui_root.show_toast("请先清理地上物品")
		elif rr == "not_convex_corner": ui_root.show_toast("仅限凸角倒角")
		else: ui_root.show_toast("此处无法施工")


func water_cell_op(target_cell: Vector2i = Vector2i(-1, -1)) -> Dictionary:
	var lm := _require_land_mode(false, true)
	if not bool(lm.get("ok", false)):
		return lm
	if is_on_harbor():
		return {"ok": false, "reason": "harbor_protected"}
	if _temporary_tool_visible:
		_sync_player_handheld_prop()
	if not _is_tool_equipped("watering_can"):
		if ui_root != null:
			ui_root.show_toast("请先手持浇水壶")
		return {"ok": false, "reason": "need_watering_can"}
	var eq := IsleToolRingScript.get_equipped_tool_info(pockets, db)
	var is_gold := (String(eq.get("item_id", "")) == "tool_golden_watering_can")
	var pc := get_player_cell()
	var tc := target_cell if target_cell.x >= 0 else (_terraform_hover_cell if (_terraform_hover_cell.x >= 0 and tile_map.in_bounds(_terraform_hover_cell.x, _terraform_hover_cell.y)) else (pc + _get_facing_cell_dir()))
	var amap := _active_outdoor_map()
	if player_actor != null and amap.in_bounds(tc.x, tc.y):
		player_actor.play_tool_action("water_can", amap.cell_center_world(tc.x, tc.y))
	var res := session.commit_op("player", "water_cell", func() -> Dictionary:
		var fw := flora_genetics.water_flower_area(tc, amap, is_gold, "player") if flora_genetics != null else {"watered_count": 0}
		var cw := farming.water_crop_area(tc, amap, is_gold, "player") if farming != null else {"watered_count": 0}
		var gw := gyroids.water_buried_area(tc, amap, is_gold) if gyroids != null else {"watered_count": 0}
		var total_w := int(fw.get("watered_count", 0)) + int(cw.get("watered_count", 0)) + int(gw.get("watered_count", 0))
		if total_w <= 0:
			return {"ok": false, "reason": "nothing_to_water"}
		if villagers.manager_only:
			villagers.life.record(self, "water", "浇水 %d 处" % total_w)
			villagers.life.effort(2)
		if nook_miles != null:
			nook_miles.record_stat("flowers_watered", total_w)
		return {
			"ok": true,
			"total_watered": total_w,
			"flowers": int(fw.get("watered_count", 0)),
			"crops": int(cw.get("watered_count", 0)),
			"gyroids": int(gw.get("watered_count", 0)),
			"gold_primed": int(fw.get("gold_primed_count", 0)),
			"is_golden_can": is_gold,
		}
	)
	if bool(res.get("ok", false)):
		_play_world_foley("water_pour")
		ValleyPocketUiTheme.play_sfx("confirm", self)
		if world_props != null:
			world_props.sync_active_props(IsleTileMapScript.cell_to_acre(tc.x, tc.y), 1, true)
		if player_actor != null:
			player_actor.show_pixel_bubble("sparkle", "", 1.5)
		if ui_root != null:
			ui_root.refresh_all_views()
	return res


func harvest_crop_op(target_cell: Vector2i) -> Dictionary:
	var lm := _require_land_mode(false, true)
	if not bool(lm.get("ok", false)):
		return lm
	var amap := _active_outdoor_map()
	var res := session.commit_op("player", "harvest_crop", func() -> Dictionary:
		var result := farming.harvest_crop_at(target_cell, amap, pockets, nook_miles, false, is_currently_raining())
		if result.ok and villagers.manager_only:
			hero_life.record_harvest(self, result.produce_id, result.qty)
		return result
	)
	if bool(res.get("ok", false)):
		var crop_wp := amap.cell_center_world(target_cell.x, target_cell.y) + Vector3(0.0, 0.16, 0.0)
		play_actor_interaction(player_actor, "pluck_harvest", crop_wp, String(res.get("produce_id", "")), "", "pickup")
		_play_harvest_pluck_combo()
		ValleyPocketUiTheme.play_sfx("success", self)
		if world_props != null:
			world_props.spawn_action_puff(crop_wp, "dirt")
			world_props.sync_active_props(IsleTileMapScript.cell_to_acre(target_cell.x, target_cell.y), 1, true)
		if player_actor != null:
			player_actor.show_pixel_bubble("sparkle", "", 1.8)
		if ui_root != null:
			ui_root.refresh_all_views()
	elif ui_root != null:
		var rr := String(res.get("reason", ""))
		if rr == "pocket_full": ui_root.show_toast("口袋已满")
		elif rr == "not_mature": ui_root.show_toast("尚未成熟")
	return res


func _open_cooking_station() -> void:
	if diy == null or ui_root == null:
		return
	if not diy.cooking_unlocked:
		ui_root.show_toast("尚未解锁料理")
		return
	play_actor_interaction(player_actor, "interact_touch")
	ui_root.open_diy(true, "cooking", "stove")


func toggle_indoor_gyroid_mute_op(uid: String) -> Dictionary:
	if not is_interior_active() or interior_stage.site_id != "home:player" or home == null:
		return {"ok": false, "reason": "not_in_player_home"}
	var rid = interior_stage.room_id
	var res := session.commit_op("player", "toggle_gyroid_mute", func() -> Dictionary:
		if not home.rooms.has(rid):
			return {"ok": false, "reason": "unknown_room"}
		var rdict := home.rooms[rid] as Dictionary
		var items_arr: Array = rdict.get("items", []) as Array
		for i in range(items_arr.size()):
			var it := (items_arr[i] as Dictionary).duplicate(true)
			if String(it.get("uid", "")) == uid:
				var md: Dictionary = (it.get("meta", {}) as Dictionary).duplicate(true) if (it.get("meta") is Dictionary) else {}
				var next_m := not bool(md.get("muted", false))
				md["muted"] = next_m
				it["meta"] = md
				items_arr[i] = it
				rdict["items"] = items_arr
				home.rooms[rid] = rdict
				return {"ok": true, "uid": uid, "muted": next_m}
		return {"ok": false, "reason": "uid_not_found"}
	)
	if bool(res.get("ok", false)):
		var gent = interior_stage.get_furniture_entry(uid)
		play_actor_interaction(player_actor, "interact_touch", gent.get("world_pos", Vector3.ZERO) as Vector3)
		ValleyPocketUiTheme.play_sfx("confirm", self)
	return res


static func _build_harbor_cafe_room_dict() -> Dictionary:
	## Phase 5 Rework Grand Harbor "潮音咖啡馆" (26.0m x 20.0m x 5.4m, 28 fixed seats across 4 distinct areas,
	## single-screen full-room framing at 1320x828 via shop_framing):
	##   1. North Center Walnut Siphon Bar (6 barstools: cf_stool1..cf_stool6)
	##   2. Central Long Communal Table (中央长条公共桌, 8 seats: cf_comm_chair1..cf_comm_chair8)
	##   3. West Window Bistro Tables & Cushioned Window Booth (8 seats: cf_west_chair1..6 + 2-seat cf_west_booth1)
	##   4. East Stone Hearth Lounge & SE Window Booth (6 seats: 2-seat cf_east_sofa + cf_east_arm1..2 + 2-seat cf_east_booth1)
	return {
		"theme": "walnut_cafe",
		"width_m": 26.0,
		"depth_m": 20.0,
		"wall_height_m": 5.4,
		"items": [
			# Area 1: North Center Walnut Siphon Bar (6 seats)
			{"uid": "cf_shelf", "id": "furn_cafe_back_shelf", "x2": -11, "z2": -19, "rot": 0},
			{"uid": "cf_books", "id": "furn_bookshelf", "x2": -3, "z2": -19, "rot": 0},
			{"uid": "cf_shelf_e", "id": "furn_cafe_back_shelf", "x2": 5, "z2": -19, "rot": 0},
			{"uid": "cf_counter", "id": "furn_cafe_curved_counter", "variant": "wide_harbor", "x2": -5, "z2": -14, "rot": 0},
			{"uid": "cf_siphon", "id": "furn_cafe_siphon_rig", "x2": -6, "z2": -14, "rot": 0},
			{"uid": "cf_grinder", "id": "furn_cafe_vintage_grinder", "x2": 5, "z2": -14, "rot": 0},
			{"uid": "cf_pendant", "id": "furn_cafe_pendant_trio", "x2": -4, "z2": -14, "rot": 0},
			{"uid": "cf_pendant_e", "id": "furn_cafe_pendant_trio", "x2": 4, "z2": -14, "rot": 0},
			{"uid": "cf_stool1", "id": "furn_cafe_barstool", "x2": -9, "z2": -11, "rot": 180},
			{"uid": "cf_stool2", "id": "furn_cafe_barstool", "x2": -6, "z2": -11, "rot": 180},
			{"uid": "cf_stool3", "id": "furn_cafe_barstool", "x2": -3, "z2": -11, "rot": 180},
			{"uid": "cf_stool4", "id": "furn_cafe_barstool", "x2": 0, "z2": -11, "rot": 180},
			{"uid": "cf_stool5", "id": "furn_cafe_barstool", "x2": 3, "z2": -11, "rot": 180},
			{"uid": "cf_stool6", "id": "furn_cafe_barstool", "x2": 6, "z2": -11, "rot": 180},
			# Area 2: Central Long Communal Table (中央长条公共桌, 8 seats)
			{"uid": "cf_comm_rug", "id": "rug_woven_kilim", "x2": -2, "z2": 1, "rot": 0},
			{"uid": "cf_comm_tbl_w", "id": "furn_stone_table", "variant": "walnut_communal", "x2": -5, "z2": 1, "rot": 0},
			{"uid": "cf_comm_tbl_e", "id": "furn_stone_table", "variant": "walnut_communal", "x2": 2, "z2": 1, "rot": 0},
			{"uid": "cf_comm_siphon", "id": "furn_siphon_brewer", "x2": -2, "z2": 2, "rot": 0},
			{"uid": "cf_comm_beans", "id": "furn_coffee_beans", "x2": 1, "z2": 1, "rot": 0},
			{"uid": "cf_comm_cup1", "id": "furn_bone_china_cup", "x2": -6, "z2": 1, "rot": 0},
			{"uid": "cf_comm_cup2", "id": "furn_bone_china_cup", "x2": 4, "z2": 1, "rot": 0},
			{"uid": "cf_comm_chair1", "id": "furn_wooden_chair", "x2": -7, "z2": -2, "rot": 0},
			{"uid": "cf_comm_chair2", "id": "furn_wooden_chair", "x2": -3, "z2": -2, "rot": 0},
			{"uid": "cf_comm_chair3", "id": "furn_wooden_chair", "x2": 1, "z2": -2, "rot": 0},
			{"uid": "cf_comm_chair4", "id": "furn_wooden_chair", "x2": 5, "z2": -2, "rot": 0},
			{"uid": "cf_comm_chair5", "id": "furn_wooden_chair", "x2": -7, "z2": 6, "rot": 180},
			{"uid": "cf_comm_chair6", "id": "furn_wooden_chair", "x2": -3, "z2": 6, "rot": 180},
			{"uid": "cf_comm_chair7", "id": "furn_wooden_chair", "x2": 1, "z2": 6, "rot": 180},
			{"uid": "cf_comm_chair8", "id": "furn_wooden_chair", "x2": 5, "z2": 6, "rot": 180},
			# Area 3: West Window Bistro Tables & Cushioned Window Booth (8 seats)
			{"uid": "cf_w_plant", "id": "furn_coffee_plant", "x2": -24, "z2": -18, "rot": 0},
			{"uid": "cf_w_tbl1", "id": "furn_stone_table", "x2": -20, "z2": -13, "rot": 0},
			{"uid": "cf_w_cup1", "id": "furn_bone_china_cup", "x2": -19, "z2": -12, "rot": 0},
			{"uid": "cf_west_chair1", "id": "furn_wooden_chair", "x2": -24, "z2": -13, "rot": 90},
			{"uid": "cf_west_chair2", "id": "furn_wooden_chair", "x2": -15, "z2": -13, "rot": 270},
			{"uid": "cf_w_tbl2", "id": "furn_stone_table", "x2": -20, "z2": -5, "rot": 0},
			{"uid": "cf_w_cup2", "id": "furn_bone_china_cup", "x2": -19, "z2": -4, "rot": 0},
			{"uid": "cf_west_chair3", "id": "furn_wooden_chair", "x2": -24, "z2": -5, "rot": 90},
			{"uid": "cf_west_chair4", "id": "furn_wooden_chair", "x2": -15, "z2": -5, "rot": 270},
			{"uid": "cf_west_booth1", "id": "furn_window_daybed_bench", "x2": -25, "z2": 1, "rot": 90},
			{"uid": "cf_w_tbl3", "id": "furn_stone_table", "x2": -18, "z2": 3, "rot": 0},
			{"uid": "cf_w_cup3", "id": "furn_bone_china_cup", "x2": -17, "z2": 4, "rot": 0},
			{"uid": "cf_w_tbl4", "id": "furn_stone_table", "x2": -20, "z2": 14, "rot": 0},
			{"uid": "cf_w_cup4", "id": "furn_bone_china_cup", "x2": -19, "z2": 15, "rot": 0},
			{"uid": "cf_west_chair5", "id": "furn_wooden_chair", "x2": -24, "z2": 14, "rot": 90},
			{"uid": "cf_west_chair6", "id": "furn_wooden_chair", "x2": -15, "z2": 14, "rot": 270},
			# Area 4: East Stone Hearth Lounge & SE East-Window Booth (6 seats)
			{"uid": "cf_rec", "id": "furn_record_player", "x2": 11, "z2": -19, "rot": 0},
			{"uid": "cf_hearth", "id": "furn_harvest_hearth", "x2": 15, "z2": -19, "rot": 0},
			{"uid": "cf_lamp", "id": "furn_floor_lamp", "x2": 22, "z2": -18, "rot": 0},
			{"uid": "cf_east_rug", "id": "rug_harbor_mosaic", "x2": 16, "z2": -11, "rot": 0},
			{"uid": "cf_east_coffee_tbl", "id": "furn_stone_table", "x2": 17, "z2": -10, "rot": 0},
			{"uid": "cf_east_cup", "id": "furn_bone_china_cup", "x2": 18, "z2": -9, "rot": 0},
			{"uid": "cf_east_sofa", "id": "furn_plush_sofa", "x2": 15, "z2": -3, "rot": 180},
			{"uid": "cf_east_arm1", "id": "furn_harvest_chair", "x2": 12, "z2": -10, "rot": 90},
			{"uid": "cf_east_arm2", "id": "furn_harvest_chair", "x2": 22, "z2": -10, "rot": 270},
			{"uid": "cf_east_booth1", "id": "furn_window_daybed_bench", "x2": 22, "z2": 5, "rot": 270},
			{"uid": "cf_e_tbl2", "id": "furn_stone_table", "x2": 15, "z2": 7, "rot": 0},
			{"uid": "cf_e_cup2", "id": "furn_bone_china_cup", "x2": 16, "z2": 8, "rot": 0},
			{"uid": "cf_e_plant", "id": "furn_potted_plant", "x2": 11, "z2": 15, "rot": 0},
		],
	}


func enter_cafe_shop() -> Dictionary:
	var on_harbor_now := is_on_harbor()
	var lm := _require_land_mode(false, on_harbor_now)
	if not bool(lm.get("ok", false)):
		return lm
	if not on_harbor_now and (cafe == null or not cafe.is_open):
		return {"ok": false, "reason": "cafe_not_open"}
	if _ensure_interior_stage() == null:
		return {"ok": false, "reason": "no_interior_stage"}
	_deactivate_terraforming_helmet()
	_stand_up_if_seated(true)
	var room_title := "潮音咖啡馆" if on_harbor_now else "潮音咖啡角"
	var room_dict := _build_harbor_cafe_room_dict() if on_harbor_now else {
		"theme": "walnut_cafe",
		"width_m": 11.2,
		"depth_m": 7.6,
		"wall_height_m": 4.9,
		"items": [
			{"uid": "cf_shelf", "id": "furn_cafe_back_shelf", "x2": -3, "z2": -7, "rot": 0},
			{"uid": "cf_counter", "id": "furn_cafe_curved_counter", "x2": -4, "z2": -2, "rot": 0},
			{"uid": "cf_siphon", "id": "furn_cafe_siphon_rig", "x2": -4, "z2": -2, "rot": 0},
			{"uid": "cf_grinder", "id": "furn_cafe_vintage_grinder", "x2": 2, "z2": -2, "rot": 0},
			{"uid": "cf_stool1", "id": "furn_cafe_barstool", "x2": -3, "z2": 1, "rot": 0},
			{"uid": "cf_stool2", "id": "furn_cafe_barstool", "x2": 0, "z2": 1, "rot": 0},
			{"uid": "cf_stool3", "id": "furn_cafe_barstool", "x2": 3, "z2": 1, "rot": 0},
			{"uid": "cf_pendant", "id": "furn_cafe_pendant_trio", "x2": -1, "z2": -2, "rot": 0},
			{"uid": "cf_rec", "id": "furn_record_player", "x2": 8, "z2": -6, "rot": 0},
		],
	}
	if ui_root != null:
		if ui_root.has_modal_built("camera_mode"):
			ui_root.camera_mode.cancel_pending_auto_capture(false)
		ui_root.close_all_modals()
	var res = interior_stage.enter_custom_room("cafe_shop", room_title, room_dict, false)
	if bool(res.get("ok", false)):
		play_actor_interaction(player_actor, "interact_touch")
		_play_world_foley("door_step")
		ValleyPocketUiTheme.play_sfx("open", self)
		# Elevate counter-top coffee gear & tabletop cups cleanly!
		var bar_top_y := 1.20 if on_harbor_now else 1.06
		for top_uid in ["cf_siphon", "cf_grinder"]:
			var tn = interior_stage.get_furniture_node(top_uid)
			if tn != null:
				tn.position.y = bar_top_y
		if on_harbor_now:
			for comm_uid in ["cf_comm_siphon", "cf_comm_beans", "cf_comm_cup1", "cf_comm_cup2"]:
				var cmn = interior_stage.get_furniture_node(comm_uid)
				if cmn != null:
					cmn.position.y = 0.92
			for cup_uid in ["cf_w_cup1", "cf_w_cup2", "cf_w_cup3", "cf_w_cup4", "cf_east_cup", "cf_e_cup2"]:
				var cn = interior_stage.get_furniture_node(cup_uid)
				if cn != null:
					cn.position.y = 0.78
		var cat_cf: ValleyCatalog = game.get("catalog") as ValleyCatalog if game != null else null
		var reg_cf := ValleyCharacterRegistry.get_shared(cat_cf)
		if world_props != null and reg_cf != null:
			var b_rec := world_props._ensure_unique_npc_record(reg_cf, "barista_beidou", "焙豆")
			if not b_rec.is_empty():
				var barista_pos := Vector3(0.0, 0.0, -7.85) if on_harbor_now else Vector3(0.15, 0.0, -1.72)
				interior_stage.spawn_indoor_npc("barista_beidou", barista_pos, Vector2(0.0, 1.0), b_rec, "焙豆")
		if on_harbor_now:
			if _harbor_peers != null:
				harbor_peers.ensure_indoor_peers_root(interior_stage)
				harbor_peers.refresh_for_local_zone()
			var sp_in := player_actor.current_anchor_pos if player_actor != null else Vector3(0.0, 0.0, 8.55)
			if harbor_net != null:
				harbor_net.send_move(sp_in.x, sp_in.z, sp_in.x, sp_in.z, [], "cafe")
				harbor_net.send_state({"zone": "cafe", "cx": sp_in.x, "cz": sp_in.z, "seat_uid": "", "umbrella_id": ""})
			_sync_harbor_cafe_outdoor_presence()
		else:
			var hr_c := int(clock.get_datetime().get("hour", 10))
			var cameo_vid := cafe.get_cameo_villager_id(villagers, autonomy, session.world_seed, clock.get_current_day_key(), hr_c)
			if not cameo_vid.is_empty() and world_props != null and reg_cf != null:
				var c_rec := world_props._ensure_unique_npc_record(reg_cf, cameo_vid, db.get_npc_name(cameo_vid))
				if not c_rec.is_empty():
					_spawn_cafe_visitor(cameo_vid, c_rec)
		_apply_season_visuals()
		_sync_player_handheld_prop()
		if ui_root != null:
			ui_root.pulse_room_reveal()
	return res


func _open_cafe_barista_dialogue() -> void:
	if ui_root == null or not is_interior_active() or interior_stage.site_id != "cafe_shop":
		return
	var on_harbor_now := is_on_harbor()
	var p_days := cafe.patron_days if cafe != null else 0
	var takeout_ok := on_harbor_now or (cafe != null and cafe.takeout_unlocked)
	var greet_txt := "欢迎光临潮音咖啡馆。海风吹得正舒服，今天想喝点什么？（累计常客 %d 天 · 海港首日即开放外带）" % p_days if on_harbor_now else ("欢迎光临潮音咖啡角，刚磨好的豆子正香着呢。（累计常客 %d 天）" % p_days)
	var takeout_lbl := "打包外带杯（300 G · 3 口）" if takeout_ok else "打包外带杯（满 3 天常客解锁）"
	ui_root.open_dialogue([{
		"speaker_id": "barista_beidou",
		"speaker_name": "焙豆",
		"text": greet_txt,
		"choices": [
			{"id": "dine_in", "label": "堂食现冲（200 G · +1 体力）"},
			{"id": "takeout", "label": takeout_lbl},
			{"id": "close", "label": "再坐坐"},
		],
	}], func(mode_choice: String) -> void:
		if mode_choice == "dine_in":
			_open_cafe_brew_picker("dine_in")
		elif mode_choice == "takeout":
			if not takeout_ok:
				ui_root.show_toast("光临满 3 天即可解锁外带服务")
				return
			_open_cafe_brew_picker("takeout")
	)


func _open_cafe_brew_picker(order_mode: String) -> void:
	if ui_root == null:
		return
	var prompt_txt := "堂食现冲需要 200 G，请挑一款今天的豆子吧。" if order_mode == "dine_in" else "打包外带杯需要 300 G（共 3 口），请挑一款风味吧。"
	ui_root.open_dialogue([{
		"speaker_id": "barista_beidou",
		"speaker_name": "焙豆",
		"text": prompt_txt,
		"choices": [
			{"id": "cafe_blend_tide", "label": "潮音深烘拼配"},
			{"id": "cafe_oat_latte", "label": "海盐燕麦拿铁"},
			{"id": "cafe_citrus_brew", "label": "蜜柑手冲"},
			{"id": "cafe_cane_mocha", "label": "蔗香琥珀摩卡"},
			{"id": "cancel", "label": "先不点了"},
		],
	}], func(brew_choice: String) -> void:
		if not IsleCafeScript.VALID_BREW_IDS.has(brew_choice):
			return
		if order_mode == "takeout":
			cafe_order_takeout_op(brew_choice)
			return
		ui_root.open_dialogue([{
			"speaker_id": "barista_beidou",
			"speaker_name": "焙豆",
			"text": "刚萃好的咖啡正冒着热气，要趁热喝还是稍微晾温？",
			"choices": [
				{"id": "hot", "label": "趁热喝"},
				{"id": "cool", "label": "稍微晾温"},
			],
		}], func(cool_c: String) -> void:
			if cool_c in ["hot", "cool"]:
				cafe_order_dine_in_op(brew_choice, cool_c)
		)
	)


func _spawn_cafe_visitor(cameo_vid: String, c_rec: Dictionary) -> void:
	var visitor = interior_stage.spawn_indoor_npc(cameo_vid, Vector3(-1.55, 0.0, 0.88), Vector2(0.0, -1.0), c_rec, db.get_npc_name(cameo_vid))
	if visitor != null and villagers.manager_only:
		visitor.symbol_only_reactions = true


func _greet_cafe_visitor(npc_id: String) -> void:
	if npc_id.is_empty() or not interior_stage.is_active or interior_stage.site_id != "cafe_shop":
		return
	var visitor: ValleyResidentActor = interior_stage._indoor_npc_actors.get(npc_id)
	if not is_instance_valid(visitor) or resident_gateway.is_resident_ai_online(npc_id):
		return
	if villagers.manager_only:
		visitor.show_pixel_bubble("coffee", "", 2.4)
		if not resident_gateway.is_resident_ai_online("clover"):
			player_actor.show_pixel_bubble("music", "", 1.8)
	else:
		ui_root.open_dialogue([{"speaker_id": npc_id, "text": "焙豆泡的手冲咖啡香气太治愈啦，你也来坐下喝一杯吧！"}])


func _sync_cafe_cameo_npc() -> void:
	if not is_interior_active() or interior_stage.site_id != "cafe_shop" or cafe == null or clock == null:
		return
	# Clear any existing non-barista cameo NPC first so lease takeovers & Harbor cafe stay barista-only!
	if interior_stage.has_method("remove_indoor_npcs_except"):
		interior_stage.call("remove_indoor_npcs_except", ["barista_beidou"])
	if is_on_harbor():
		return
	var hr_c := int(clock.get_datetime().get("hour", 10))
	var cameo_vid := cafe.get_cameo_villager_id(villagers, autonomy, session.world_seed, clock.get_current_day_key(), hr_c)
	if cameo_vid.is_empty():
		return
	var cat_cf: ValleyCatalog = game.get("catalog") as ValleyCatalog if game != null else null
	var reg_cf := ValleyCharacterRegistry.get_shared(cat_cf)
	if world_props != null and reg_cf != null:
		var c_rec := world_props._ensure_unique_npc_record(reg_cf, cameo_vid, db.get_npc_name(cameo_vid))
		if not c_rec.is_empty():
			_spawn_cafe_visitor(cameo_vid, c_rec)


func cafe_order_dine_in_op(
	brew_id: String = "cafe_blend_tide",
	cool_choice: String = "hot",
	actor_id: String = "player",
	request_id: String = "",
	request_args: Dictionary = {},
	op_name: String = "cafe_dine_in"
) -> Dictionary:
	if mystery_tour != null and mystery_tour.is_active:
		return {"ok": false, "reason": "not_in_cafe"}
	if not is_interior_active() or interior_stage.site_id != "cafe_shop":
		return {"ok": false, "reason": "not_in_cafe"}
	_guard_clock_before_economic_op()
	var cur_dk := clock.get_current_day_key()
	var hw_dk := clock.high_water_day_key
	var rb := clock.is_clock_rolled_back()
	var allow_harbor := is_on_harbor()
	var res := session.commit_op(actor_id, op_name, func() -> Dictionary:
		return cafe.order_dine_in_coffee(brew_id, wallet, stamina, pockets, diy, mailbox, cur_dk, hw_dk, rb, nook_miles, allow_harbor)
	, request_id, request_args)
	if bool(res.get("replayed", false)):
		return res
	if bool(res.get("ok", false)):
		ValleyPocketUiTheme.play_sfx("success", self)
		_active_cafe_dine_in_prop = String(res.get("brew_id", brew_id))
		_active_cafe_dine_in_timer = 12.0
		_sync_player_handheld_prop()
		if player_actor != null:
			player_actor.show_pixel_bubble("coffee", "", 2.4)
		var ms_list: Array = res.get("milestones", []) as Array
		for mv in ms_list:
			var md := mv as Dictionary
			if thumb_baker != null and thumb_baker.has_method("queue_bake_item") and not String(md.get("item_id", "")).is_empty():
				thumb_baker.call("queue_bake_item", String(md.get("item_id", "")), "")
		if ui_root != null:
			var cool_s := "趁热品尝，醇香直暖心底" if cool_choice == "hot" else "稍微晾温，柔顺回甘"
			var st_add := int(res.get("stamina_added", 0))
			var st_tag := "+%d 体力" % st_add if st_add > 0 else "体力已满"
			var st_msg := "%s！（%s · 累计常客 %d 天）" % [cool_s, st_tag, int(res.get("patron_days", 0))]
			if not ms_list.is_empty():
				var first_m := ms_list[0] as Dictionary
				st_msg = "达成常客里程碑！「%s」已发放！" % String(first_m.get("title", ""))
			ui_root.show_toast(st_msg)
			ui_root.refresh_all_views()
	elif ui_root != null:
		var rr := String(res.get("reason", ""))
		var emsg := "不足 200 G" if rr == "insufficient_bells" else "咖啡馆暂未营业"
		ui_root.show_toast(emsg)
	return res



func cafe_order_takeout_op(
	brew_id: String = "cafe_blend_tide",
	actor_id: String = "player",
	request_id: String = "",
	request_args: Dictionary = {},
	op_name: String = "cafe_takeout"
) -> Dictionary:
	if mystery_tour != null and mystery_tour.is_active:
		return {"ok": false, "reason": "not_in_cafe"}
	if not is_interior_active() or interior_stage.site_id != "cafe_shop":
		return {"ok": false, "reason": "not_in_cafe"}
	_guard_clock_before_economic_op()
	var cur_dk := clock.get_current_day_key()
	var hw_dk := clock.high_water_day_key
	var rb := clock.is_clock_rolled_back()
	var allow_harbor := is_on_harbor()
	var res := session.commit_op(actor_id, op_name, func() -> Dictionary:
		var out_r := cafe.order_takeout_coffee(brew_id, wallet, pockets, cur_dk, hw_dk, rb, allow_harbor, diy, mailbox, nook_miles)
		if bool(out_r.get("ok", false)):
			var s_idx := int(out_r.get("slot_idx", -1))
			if s_idx >= 0 and pockets != null:
				pockets.equip_slot(s_idx)
		return out_r
	, request_id, request_args)
	if bool(res.get("replayed", false)):
		return res
	if bool(res.get("ok", false)):
		ValleyPocketUiTheme.play_sfx("confirm", self)
		_active_cafe_dine_in_prop = ""
		_active_cafe_dine_in_timer = 0.0
		_sync_player_handheld_prop()
		if player_actor != null:
			player_actor.show_pixel_bubble("coffee", "", 2.4)
		if thumb_baker != null and thumb_baker.has_method("queue_bake_item"):
			thumb_baker.call("queue_bake_item", "cafe_takeout_coffee", "")
		var ms_list: Array = res.get("milestones", []) as Array
		for mv in ms_list:
			var md := mv as Dictionary
			if thumb_baker != null and thumb_baker.has_method("queue_bake_item") and not String(md.get("item_id", "")).is_empty():
				thumb_baker.call("queue_bake_item", String(md.get("item_id", "")), "")
		if ui_root != null:
			var msg := "已打包一杯现磨外带咖啡（共 3 口，每口 +1 体力，今日余 %d 杯）" % int(res.get("remaining_today", 0))
			if not ms_list.is_empty():
				var first_m := ms_list[0] as Dictionary
				msg = "达成常客里程碑！「%s」已发放！" % String(first_m.get("title", ""))
			ui_root.show_toast(msg)
			ui_root.refresh_all_views()
	elif ui_root != null:
		var rr := String(res.get("reason", ""))
		var emsg := "光临满 3 天即可解锁外带服务" if rr == "takeout_locked" else ("今日外带 3 杯限额已满" if rr == "daily_takeout_limit" else ("口袋已满，请先腾出空位" if rr == "pocket_full" else ("时钟回拨期间暂不支持外带" if rr == "clock_rolled_back" else "不足 300 G")))
		ui_root.show_toast(emsg)
	return res


# ==============================================================================
# Milestone M8: Year-Round 8 Seasonal Events Transactional Operations & Runtime
# ==============================================================================

var _derby_settle_retry_s: float = 0.0
var _derby_settle_failures: int = 0
var _derby_hud_last_sec: int = -1


func _clear_transient_derby_state() -> void:
	if seasonal_events != null:
		seasonal_events.derby_active = false
		seasonal_events.derby_kind = ""
		seasonal_events.derby_time_left_s = 0.0
		seasonal_events.derby_catches_round = 0
	_derby_settle_retry_s = 0.0
	_derby_settle_failures = 0
	_derby_hud_last_sec = -1


func _tick_m8_seasonal_runtime(delta: float, on_tour_live: bool) -> void:
	if seasonal_events == null or clock == null or on_tour_live or _startup_select_mode or _is_checkin_vista_open():
		return
	var ev := seasonal_events.evaluate_active_event(clock, db)
	var po := tile_map.get_plaza_origin() if tile_map != null else Vector2i(52, 42)
	var pcw := tile_map.cell_center_world(po.x + 3, po.y + 2) if tile_map != null else Vector3.ZERO
	var ppos := player_actor.current_anchor_pos if player_actor != null else pcw
	var tr := seasonal_events.tick_runtime(delta, clock, ppos, pcw, designs)
	if bool(tr.get("derby_expired", false)):
		if _derby_settle_retry_s > 0.0:
			_derby_settle_retry_s = maxf(0.0, _derby_settle_retry_s - delta)
		if _derby_settle_retry_s <= 0.0:
			var sr := settle_seasonal_derby_op()
			if bool(sr.get("ok", false)):
				_derby_settle_failures = 0
				_derby_settle_retry_s = 0.0
				_derby_hud_last_sec = -1
			else:
				var sr_r := String(sr.get("reason", ""))
				var non_retryable := sr_r.begins_with("read_only") or sr_r in [
					"commit_unknown_locked", "validation_failed", "clock_rolled_back",
					"not_active", "must_be_main_island", "ephemeral_scene_read_only",
				]
				if non_retryable:
					_clear_transient_derby_state()
					if ui_root != null:
						ui_root.show_toast("当前存档处于只读或受限状态，本轮计时赛已结束")
						ui_root.refresh_all_views()
				else:
					_derby_settle_failures += 1
					if _derby_settle_failures >= 3:
						_clear_transient_derby_state()
						if ui_root != null:
							ui_root.show_toast("赛会结算暂未成功，已结束本轮计时赛")
							ui_root.refresh_all_views()
					else:
						_derby_settle_retry_s = pow(2.0, float(_derby_settle_failures - 1))
	else:
		_derby_settle_retry_s = 0.0
		_derby_settle_failures = 0
	if world_props != null:
		world_props.sync_m8_festival_props(ev, seasonal_events, designs, clock.get_season_id())
		world_props.tick_m8_festival_fx(delta, seasonal_events, designs)
	if ui_root != null and ui_root.hud != null:
		if seasonal_events.derby_active:
			var cur_sec := int(ceilf(seasonal_events.derby_time_left_s))
			if cur_sec != _derby_hud_last_sec:
				_derby_hud_last_sec = cur_sec
				ui_root.hud.queue_redraw()
		elif _derby_hud_last_sec >= 0:
			_derby_hud_last_sec = -1
			ui_root.hud.queue_redraw()


func _is_main_island_outdoor() -> bool:
	var away := is_away_from_main_island()
	var indoor := (is_interior_active())
	return (not away) and (not indoor)


func _m8_feedback(ok: bool, text: String, item_id: String = "", delivered_to: String = "") -> void:
	if ui_root != null:
		ui_root.set_event_feedback(ok, text, item_id, delivered_to)


func start_seasonal_derby_op(kind: String) -> Dictionary:
	if not _is_main_island_outdoor():
		var r_blk := {"ok": false, "reason": "must_be_main_island_outdoor"}
		_m8_feedback(false, "请回到主岛广场再开启计时赛哦")
		return r_blk
	_guard_clock_before_economic_op()
	var res := session.commit_op("player", "m8_start_derby", func() -> Dictionary:
		return seasonal_events.start_derby(kind, clock, wallet)
	)
	if ui_root != null:
		if bool(res.get("ok", false)):
			ValleyPocketUiTheme.play_sfx("confirm", self)
			ui_root.close_all_modals()
			ui_root.show_toast("3 分钟计时赛正式开始！钓起 3 次以上额外 +2 分！" if kind == "fish" else "3 分钟捕虫赛正式开始！捕捉 3 次以上额外 +2 分！")
			ui_root.refresh_all_views()
		else:
			var rr := String(res.get("reason", ""))
			var msg := "赛会箱已满 40 件，请先出售或取回" if rr == "derby_box_full" else ("当前时钟异常，无法开启赛会" if rr == "clock_rolled_back" else "赛会未开放或不足 500 G")
			_m8_feedback(false, msg)
	return res


func settle_seasonal_derby_op() -> Dictionary:
	if is_away_from_main_island():
		return {"ok": false, "reason": "must_be_main_island"}
	_guard_clock_before_economic_op()
	var res := session.commit_op("player", "m8_settle_derby", func() -> Dictionary:
		return seasonal_events.settle_derby_round(clock, pockets, mailbox, db)
	)
	if bool(res.get("ok", false)) and ui_root != null:
		ValleyPocketUiTheme.play_sfx("success", self)
		_m8_feedback(true, "赛会结算：本轮 +%d 分（累计 %d 分）！" % [int(res.get("points_earned", 0)), int(res.get("lifetime", 0))])
		ui_root.refresh_all_views()
	return res


func redeem_seasonal_swag_op(kind: String) -> Dictionary:
	if not _is_main_island_outdoor():
		_m8_feedback(false, "请回到主岛广场再兑换赛会限定礼")
		return {"ok": false, "reason": "must_be_main_island_outdoor"}
	_guard_clock_before_economic_op()
	var res := session.commit_op("player", "m8_redeem_swag", func() -> Dictionary:
		return seasonal_events.redeem_derby_swag(kind, clock, session.world_seed, pockets, mailbox, db)
	)
	if ui_root != null:
		if bool(res.get("ok", false)):
			var iid := String(res.get("item_id", ""))
			var del := String(res.get("delivered_to", "pockets"))
			var nm := db.get_item_name(iid)
			_m8_feedback(true, "兑换成功：「%s」已送达%s！" % [nm, "信箱" if del == "mailbox" else "口袋"], iid, del)
			ui_root.refresh_all_views()
		else:
			_m8_feedback(false, "积分不足 10 分或活动已结束")
	return res


func empty_seasonal_derby_box_op(kind: String, mode: String = "sell_premium") -> Dictionary:
	if not _is_main_island_outdoor():
		_m8_feedback(false, "请回到主岛广场再处理赛会箱")
		return {"ok": false, "reason": "must_be_main_island_outdoor"}
	_guard_clock_before_economic_op()
	var res := session.commit_op("player", "m8_empty_derby_box", func() -> Dictionary:
		return seasonal_events.empty_derby_box(kind, mode, pockets, wallet, db, trees.native_fruit, clock)
	)
	if ui_root != null:
		if bool(res.get("ok", false)):
			if mode == "sell_premium":
				_m8_feedback(true, "1.5 倍高价售出 %d 件，入账 %d G！" % [int(res.get("count", 0)), int(res.get("bells", 0))])
			else:
				_m8_feedback(true, "已取回 %d 件收获至口袋（箱内余 %d 件）！" % [int(res.get("moved", 0)), int(res.get("remaining", 0))])
			ui_root.refresh_all_views()
		else:
			var rr := String(res.get("reason", ""))
			var msg := "钱包与存款已达上限，物品已安全保留在赛会箱" if rr == "wallet_and_abd_full" else ("口袋已满，腾出空位后再取回哦" if rr == "pocket_full" else ("时钟回拨期间暂不支持高价售出" if rr == "clock_rolled_back" else "赛会箱里暂无收获"))
			_m8_feedback(false, msg)
	return res


func draw_firework_raffle_op() -> Dictionary:
	if not _is_main_island_outdoor():
		_m8_feedback(false, "请回到主岛广场参加花火抽签")
		return {"ok": false, "reason": "must_be_main_island_outdoor"}
	_guard_clock_before_economic_op()
	var res := session.commit_op("player", "m8_draw_raffle", func() -> Dictionary:
		return seasonal_events.draw_firework_raffle(clock, session.world_seed, wallet, pockets, mailbox, db)
	)
	if ui_root != null:
		if bool(res.get("ok", false)):
			var iid := String(res.get("item_id", ""))
			var del := String(res.get("delivered_to", "pockets"))
			_m8_feedback(true, "抽中仲夏好礼：「%s」已入%s！" % [db.get_item_name(iid), "信箱" if del == "mailbox" else "口袋"], iid, del)
			ui_root.refresh_all_views()
		else:
			_m8_feedback(false, "抽签需 500 G 且仅在花火大会期间开放")
	return res


func set_firework_queue_op(slot_indices: Array) -> Dictionary:
	if is_away_from_main_island():
		_m8_feedback(false, "请回到主岛后再调整烟花队列")
		return {"ok": false, "reason": "must_be_main_island"}
	var res := session.commit_op("player", "m8_set_firework_queue", func() -> Dictionary:
		return seasonal_events.set_firework_queue(slot_indices, designs)
	)
	if ui_root != null:
		if bool(res.get("ok", false)):
			_m8_feedback(true, "已装填 %d 发自制图案礼花入夜空队列！" % (res.get("firework_queue", []) as Array).size())
			ui_root.refresh_all_views()
		else:
			_m8_feedback(false, "装填失败：请先选择有效自制图案")
	return res


func buy_october_candy_op() -> Dictionary:
	if is_away_from_main_island():
		return {"ok": false, "reason": "must_be_main_island"}
	_guard_clock_before_economic_op()
	var res := session.commit_op("player", "m8_buy_candy", func() -> Dictionary:
		return seasonal_events.buy_october_candy(clock, wallet, pockets, town_hall)
	)
	if ui_root != null:
		if bool(res.get("ok", false)):
			ValleyPocketUiTheme.play_sfx("confirm", self)
			ui_root.refresh_all_views()
		else:
			ui_root.show_toast("余额不足或今日已购")
	return res


func trade_pumpkin_candy_op(target_id: String, give_item_id: String = "item_candy") -> Dictionary:
	if not _is_main_island_outdoor():
		_m8_feedback(false, "请回到主岛广场参加秋夜南瓜节")
		return {"ok": false, "reason": "must_be_main_island_outdoor"}
	_guard_clock_before_economic_op()
	var res := session.commit_op("player", "m8_trade_pumpkin", func() -> Dictionary:
		return seasonal_events.trade_pumpkin_candy(target_id, give_item_id, clock, session.world_seed, pockets, mailbox, db, villagers)
	)
	if ui_root != null:
		if bool(res.get("ok", false)):
			var iid := String(res.get("reward_item", ""))
			var del := String(res.get("delivered_to", "pockets"))
			var extra := "，并习得新表情！" if not String(res.get("reaction_unlocked", "")).is_empty() else ""
			_m8_feedback(true, "收获回礼：「%s」已入%s%s" % [db.get_item_name(iid), "信箱" if del == "mailbox" else "口袋", extra], iid, del)
			ui_root.refresh_all_views()
		else:
			_m8_feedback(false, "口袋缺少对应糖果或不在秋夜南瓜节时段")
	return res


func submit_harvest_course_op(course_id: String) -> Dictionary:
	if not _is_main_island_outdoor():
		_m8_feedback(false, "请回到主岛广场丰收厨房呈交食材")
		return {"ok": false, "reason": "must_be_main_island_outdoor"}
	_guard_clock_before_economic_op()
	var res := session.commit_op("player", "m8_harvest_course", func() -> Dictionary:
		return seasonal_events.submit_harvest_course(course_id, clock, pockets, diy, mailbox, db, nook_miles, false, tile_map != null and tile_map.is_lake())
	)
	if ui_root != null:
		if bool(res.get("ok", false)):
			var riid := String(res.get("reward_item", ""))
			var del := String(res.get("delivered_to", "pockets"))
			var del_zh := "信箱" if del == "mailbox" else "口袋"
			var msg_h := "佳肴呈上（%d/4）！回礼「%s」已入%s" % [int(res.get("courses_done", 0)), db.get_item_name(riid), del_zh]
			if bool(res.get("grand_complete", false)):
				var g_iid := String(res.get("grand_bonus_item", "furn_harvest_feast_table"))
				var g_del := String(res.get("grand_bonus_delivered_to", "pockets"))
				var g_del_zh := "信箱" if g_del == "mailbox" else "口袋"
				if del == g_del:
					msg_h = "四道全席圆满！「%s」与「%s」均已入%s，解锁 4 款丰收配方！" % [db.get_item_name(riid), db.get_item_name(g_iid), del_zh]
				else:
					msg_h = "四道全席圆满！「%s」已入%s，「%s」已入%s，解锁 4 款丰收配方！" % [db.get_item_name(riid), del_zh, db.get_item_name(g_iid), g_del_zh]
			_m8_feedback(true, msg_h, riid, del)
			ui_root.refresh_all_views()
		else:
			_m8_feedback(false, "还缺少部分丰收食材，可点「向伙伴换食材」或去田海收集")
	return res


func barter_feast_ingredient_op(vid: String = "") -> Dictionary:
	if not _is_main_island_outdoor():
		_m8_feedback(false, "请回到主岛再与伙伴交换食材")
		return {"ok": false, "reason": "must_be_main_island_outdoor"}
	_guard_clock_before_economic_op()
	var target_v := vid
	if target_v.is_empty() and villagers != null and not villagers.roster.is_empty():
		target_v = String(villagers.roster.keys()[0])
	if target_v.is_empty():
		target_v = "starter_uchi"
	var offer_slot := -1
	var fallback_slot := -1
	for si in range(pockets.slots.size()):
		var sd := pockets.get_slot(si)
		if not sd.is_empty() and db.get_item_category(String(sd.get("id", ""))) in ["fish", "sea", "fruit", "crop"]:
			if int(sd.get("qty", 1)) == 1:
				offer_slot = si
				break
			if fallback_slot < 0:
				fallback_slot = si
	if offer_slot < 0:
		offer_slot = fallback_slot
	if offer_slot < 0:
		_m8_feedback(false, "口袋里需要 1 份鱼类、水果或农作物才能换取食材")
		return {"ok": false, "reason": "need_ingredient_offer"}
	var res := session.commit_op("player", "m8_barter_feast", func() -> Dictionary:
		return seasonal_events.barter_feast_ingredient(target_v, offer_slot, clock, session.world_seed, pockets, db, villagers, tile_map != null and tile_map.is_lake())
	)
	if ui_root != null:
		if bool(res.get("ok", false)):
			var got := String(res.get("received_item", ""))
			_m8_feedback(true, "交换成功！换得「%s」（%s）" % [db.get_item_name(got), String(res.get("tip", ""))], got, "pockets")
			ui_root.refresh_all_views()
		else:
			_m8_feedback(false, "口袋已满或当前不在丰收感恩宴时段")
	return res


func claim_winter_gift_sack_op() -> Dictionary:
	if not _is_main_island_outdoor():
		_m8_feedback(false, "请回到主岛广场向雪铃领取礼物袋")
		return {"ok": false, "reason": "must_be_main_island_outdoor"}
	_guard_clock_before_economic_op()
	var res := session.commit_op("player", "m8_claim_winter_sack", func() -> Dictionary:
		return seasonal_events.claim_winter_gift_sack(clock, pockets, mailbox)
	)
	if ui_root != null:
		if bool(res.get("ok", false)):
			var del := String(res.get("delivered_to", "pockets"))
			_m8_feedback(true, "已领到「雪铃星夜礼物袋」（入%s），点击下方伙伴即可派礼！" % ("信箱" if del == "mailbox" else "口袋"), "item_magic_gift_sack", del)
			ui_root.refresh_all_views()
		else:
			var rr := String(res.get("reason", ""))
			_m8_feedback(false, "今年礼物袋已领取，请检查口袋或信箱" if rr == "sack_already_claimed" else "当前不在冬夜赠礼节时段")
	return res


func deliver_winter_gift_op(vid: String) -> Dictionary:
	if not _is_main_island_outdoor():
		_m8_feedback(false, "请回到主岛再派送冬夜礼物")
		return {"ok": false, "reason": "must_be_main_island_outdoor"}
	_guard_clock_before_economic_op()
	var res := session.commit_op("player", "m8_deliver_winter_gift", func() -> Dictionary:
		return seasonal_events.deliver_winter_gift_to_villager(vid, maxi(1, villagers.roster.size()), clock, pockets, diy, mailbox, db, nook_miles, villagers.roster)
	)
	if bool(res.get("ok", false)) and player_actor != null and player_actor.equipped_prop_id == "gift_sack":
		player_actor.play_tool_action("gift_sack")
	if ui_root != null:
		if bool(res.get("ok", false)):
			var rew_arr: Array = res.get("rewards", []) as Array
			var first_rew := String(rew_arr[rew_arr.size() - 1]) if not rew_arr.is_empty() else ""
			var extra := " 获赠「%s」！" % db.get_item_name(first_rew) if not first_rew.is_empty() else ""
			_m8_feedback(true, "已送达给 %s（%d/%d）！%s" % [db.get_npc_name(vid), int(res.get("delivered_count", 0)), int(res.get("target_count", 1)), extra], first_rew)
			ui_root.refresh_all_views()
		else:
			var rr := String(res.get("reason", ""))
			var msg := "请先领取「雪铃星夜礼物袋」再派礼哦" if rr == "missing_gift_sack" else ("这位伙伴已经收到过礼物啦" if rr == "already_delivered_to_villager" else "无法派送礼物")
			_m8_feedback(false, msg)
	return res


func claim_dec25_stocking_op() -> Dictionary:
	if is_away_from_main_island():
		_m8_feedback(false, "请回到主岛再开启壁挂长袜")
		return {"ok": false, "reason": "must_be_main_island"}
	_guard_clock_before_economic_op()
	var res := session.commit_op("player", "m8_claim_dec25_stocking", func() -> Dictionary:
		return seasonal_events.claim_dec25_stocking(clock, pockets, mailbox)
	)
	if ui_root != null:
		if bool(res.get("ok", false)):
			_m8_feedback(true, "开启壁挂长袜：获得「雪铃纪念相框」与「星铃八音雪花球」！", "toy_winter_music_box")
			ui_root.refresh_all_views()
		else:
			_m8_feedback(false, "请于 12 月 25 日完成前日派礼后再开启壁挂长袜")
	return res


func claim_nye_party_pack_op() -> Dictionary:
	if not _is_main_island_outdoor():
		_m8_feedback(false, "请回到主岛广场领取跨年应援包")
		return {"ok": false, "reason": "must_be_main_island_outdoor"}
	_guard_clock_before_economic_op()
	var res := session.commit_op("player", "m8_claim_nye_pack", func() -> Dictionary:
		return seasonal_events.claim_nye_party_pack(clock, pockets, mailbox)
	)
	if ui_root != null:
		if bool(res.get("ok", false)):
			_m8_feedback(true, "已领到「跨年荧光应援棒」与「气泡苹果饮」！", "item_glow_lightstick")
			ui_root.refresh_all_views()
		else:
			_m8_feedback(false, "今年跨年应援包已领取")
	return res


func buy_nye_silk_hat_op() -> Dictionary:
	if not _is_main_island_outdoor():
		_m8_feedback(false, "请回到主岛广场购买丝绸礼帽")
		return {"ok": false, "reason": "must_be_main_island_outdoor"}
	_guard_clock_before_economic_op()
	var res := session.commit_op("player", "m8_buy_nye_hat", func() -> Dictionary:
		return seasonal_events.buy_nye_silk_hat(clock, wallet, pockets, mailbox)
	)
	if ui_root != null:
		if bool(res.get("ok", false)):
			var del := String(res.get("delivered_to", "pockets"))
			_m8_feedback(true, "购得「跨年星辰丝绸礼帽」已入%s！" % ("信箱" if del == "mailbox" else "口袋"), "hat_nye_silk_top", del)
			ui_root.refresh_all_views()
		else:
			_m8_feedback(false, "不足 500 G 或不在跨年时段")
	return res


func claim_nye_midnight_toast_op() -> Dictionary:
	if not _is_main_island_outdoor():
		_m8_feedback(false, "请回到主岛广场共迎新年零点")
		return {"ok": false, "reason": "must_be_main_island_outdoor"}
	_guard_clock_before_economic_op()
	var res := session.commit_op("player", "m8_claim_nye_toast", func() -> Dictionary:
		return seasonal_events.claim_midnight_new_year_toast(clock, wallet, pockets, mailbox, villagers)
	)
	if ui_root != null:
		if bool(res.get("ok", false)):
			var del := String(res.get("delivered_to", "pockets"))
			_m8_feedback(true, "%d 新年快乐！+1,000 印记、干杯表情与金色拱门已入%s！" % [int(res.get("celebration_year", 2027)), "信箱" if del == "mailbox" else "口袋"], "furn_new_year_arch", del)
			ui_root.refresh_all_views()
		else:
			var rr := String(res.get("reason", ""))
			var msg := "今年新年举杯礼已领取" if rr == "toast_already_claimed" else ("印记已达上限，请先兑换部分印记" if rr == "miles_cap_reached" else "请待零点钟声敲响后再点击举杯哦")
			_m8_feedback(false, msg)
	return res


func claim_spring_red_envelope_op() -> Dictionary:
	if not _is_main_island_outdoor():
		_m8_feedback(false, "请回到主岛中心广场领取压岁红封")
		return {"ok": false, "reason": "must_be_main_island_outdoor"}
	_guard_clock_before_economic_op()
	var res := session.commit_op("player", "m8_claim_spring_envelope", func() -> Dictionary:
		return seasonal_events.claim_spring_red_envelope(clock, wallet, pockets, mailbox)
	)
	if ui_root != null:
		if bool(res.get("ok", false)):
			_m8_feedback(true, "%s大吉！已领 1,688 G、压岁红封与红金宫灯！" % String(res.get("lunar_label", "新春")), "item_red_envelope")
			ui_root.refresh_all_views()
		else:
			var rr := String(res.get("reason", ""))
			var msg := "今年新春压岁红封已领取" if rr == "red_envelope_already_claimed" else ("钱包与存款已满，请先整理再领压岁钱" if rr == "wallet_and_abd_full" else "请于农历除夕至正月初三来领压岁红封")
			_m8_feedback(false, msg)
	return res


func greet_spring_villager_op(vid: String) -> Dictionary:
	if not _is_main_island_outdoor():
		_m8_feedback(false, "请回到主岛向伙伴拜年送福")
		return {"ok": false, "reason": "must_be_main_island_outdoor"}
	_guard_clock_before_economic_op()
	var res := session.commit_op("player", "m8_greet_spring_villager", func() -> Dictionary:
		return seasonal_events.greet_spring_villager(vid, maxi(1, villagers.roster.size()), clock, session.world_seed, wallet, pockets, mailbox, db, villagers, villagers.roster)
	)
	if ui_root != null:
		if bool(res.get("ok", false)):
			var riid := String(res.get("reward_item", ""))
			var del := String(res.get("delivered_to", "pockets"))
			var extra := " 全岛拜年圆满！解锁「新春迎福大牌楼」+1,000 印记与「拱手作揖」！" if not String(res.get("reaction_unlocked", "")).is_empty() else ""
			_m8_feedback(true, "向 %s 拜年成功（%d/%d），获回礼「%s」（入%s）！%s" % [db.get_npc_name(vid), int(res.get("greeted_count", 0)), int(res.get("target_count", 1)), db.get_item_name(riid), "信箱" if del == "mailbox" else "口袋", extra], riid, del)
			ui_root.refresh_all_views()
		else:
			var rr := String(res.get("reason", ""))
			var msg := "今年已向这位伙伴拜过年啦" if rr == "already_greeted_villager" else ("印记已达上限，请先兑换部分印记" if rr == "miles_cap_reached" else "当前不在迎春灯会拜年时段")
			_m8_feedback(false, msg)
	return res


func draw_spring_fair_op() -> Dictionary:
	if not _is_main_island_outdoor():
		_m8_feedback(false, "请回到主岛广场逛新春年货亭")
		return {"ok": false, "reason": "must_be_main_island_outdoor"}
	_guard_clock_before_economic_op()
	var res := session.commit_op("player", "m8_draw_spring_fair", func() -> Dictionary:
		return seasonal_events.draw_spring_fair(clock, session.world_seed, wallet, pockets, mailbox, db)
	)
	if ui_root != null:
		if bool(res.get("ok", false)):
			var iid := String(res.get("item_id", ""))
			var del := String(res.get("delivered_to", "pockets"))
			_m8_feedback(true, "喜抽新春年货：「%s」已入%s！" % [db.get_item_name(iid), "信箱" if del == "mailbox" else "口袋"], iid, del)
			ui_root.refresh_all_views()
		else:
			_m8_feedback(false, "新春年货抽签需 500 G 且仅在春节期间开放")
	return res


func delete_design_slot_op(design_id: String) -> Dictionary:
	var res := session.commit_op("player", "delete_design_slot", func() -> Dictionary:
		var idx := -1
		for i in range(designs.slots.size()):
			if String((designs.slots[i] as Dictionary).get("id", "")) == design_id:
				idx = i
				break
		var dr := designs.delete_slot(design_id, closet, tile_map, ugc_registry)
		if bool(dr.get("ok", false)) and seasonal_events != null and idx >= 0:
			seasonal_events.on_design_slot_deleted(idx, designs.slots.size())
		return dr
	)
	if bool(res.get("ok", false)):
		if terrain_chunks != null:
			terrain_chunks.sync_grid_data_texture()
			terrain_chunks.invalidate_hidden_chunks()
			var view_ac := _get_visual_view_acre(IsleTileMapScript.cell_to_acre(get_player_cell().x, get_player_cell().y))
			terrain_chunks.set_active_window(view_ac, _get_stream_radius(), true)
		if world_props != null:
			world_props.sync_m5_world_effects(diving, designs)
			if world_props.has_method("sync_plaza_easel"):
				world_props.call("sync_plaza_easel", ugc_registry, designs)
		if ui_root != null:
			ui_root.refresh_all_views()
	return res


# ==============================================================================
# Wave 2 Heritage Polish: Character Studio, Live Atmosphere/Shaders/Fauna/Water,
# Camera Lighting & Pose, Interactive Curtains, Outdoor 3D Decor & Morning Almanac
# ==============================================================================

func _is_checkin_vista_open() -> bool:
	if _startup_select_mode:
		return true
	return ui_root != null and ui_root.is_onboarding_checkin_open()


func _resolve_visual_season_state() -> Dictionary:
	if _startup_select_mode:
		var dt_st := clock.get_datetime() if (clock != null and clock.sim_now_utc_override > 0) else Time.get_datetime_dict_from_system()
		var m_st := clampi(int(dt_st.get("month", 6)), 1, 12)
		var d_st := clampi(int(dt_st.get("day", 1)), 1, 31)
		var s_st := ValleyWeatherModelScript.season_for_month(m_st, _startup_preview_hemi)
		var sak_st := (s_st == "spring") and IsleSeasonalEventsScript.is_cherry_blossom_date(m_st, d_st, _startup_preview_hemi)
		return {"season_id": s_st, "snow_cover": 0.85 if s_st == "winter" else 0.0, "sakura_tinted": sak_st}
	var in_checkin_preview := _is_checkin_vista_open() or (onboarding != null and onboarding.phase == IsleOnboardingScript.PHASE_CHECKIN)
	if in_checkin_preview:
		var ob_built := ui_root != null and ui_root.has_modal_built("onboarding_ui")
		var ob_step := int(ui_root.onboarding_ui.step) if ob_built else 0
		var ob_hemi := String(ui_root.onboarding_ui.chosen_hemisphere) if ob_built else "north"
		if ob_step == 0 and (clock == null or clock.sim_now_utc_override <= 0):
			return {"season_id": "summer", "snow_cover": 0.0, "sakura_tinted": false}
		var dt_ck := clock.get_datetime() if (clock != null and clock.sim_now_utc_override > 0) else Time.get_datetime_dict_from_system()
		var m_ck := clampi(int(dt_ck.get("month", 6)), 1, 12)
		var d_ck := clampi(int(dt_ck.get("day", 1)), 1, 31)
		var s_ck := ValleyWeatherModelScript.season_for_month(m_ck, ob_hemi)
		var sak_ck := (s_ck == "spring") and IsleSeasonalEventsScript.is_cherry_blossom_date(m_ck, d_ck, ob_hemi)
		return {"season_id": s_ck, "snow_cover": 0.85 if s_ck == "winter" else 0.0, "sakura_tinted": sak_ck}
	if is_on_harbor():
		var s_hb = harbor_excursion.get_harbor_season_id()
		return {"season_id": s_hb, "snow_cover": 0.85 if s_hb == "winter" else 0.0, "sakura_tinted": false}
	var s_live := clock.get_season_id() if clock != null else "summer"
	var sak_live := false
	if seasonal_events != null and clock != null:
		var ev_live := seasonal_events.evaluate_active_event(clock, db)
		sak_live = bool(ev_live.get("cherry_blossom_visual", ev_live.get("cherry_blossom_active", false)))
	return {"season_id": s_live, "snow_cover": 0.85 if s_live == "winter" else 0.0, "sakura_tinted": sak_live}


func get_visual_season_id() -> String:
	return String(_resolve_visual_season_state()["season_id"])


func _get_checkin_harbor_vista_anchor(time_s: float) -> Vector3:
	if tile_map == null:
		return Vector3.ZERO
	var at := tile_map.get_airport_tile()
	var wp := tile_map.cell_center_world(at.x, at.y)
	return wp + Vector3(9.35 + sin(time_s * 0.28) * 0.42, 0.0, -3.35 + cos(time_s * 0.22) * 0.20)


func frame_checkin_harbor_vista(immediate: bool = true, stream_props: bool = false) -> void:
	## Frames the live 3D HD-2D Southern Harbor Gatehouse, Timber Pier, Seaplane, Ocean Waves & Beach
	## cleanly around the Boarding Pass card whenever IsleOnboardingUi opens in checkin mode.
	if tile_map == null or camera_rig == null:
		return
	if is_interior_active():
		return
	if not _checkin_vista_active:
		_checkin_saved_cam = {
			"desired": camera_rig.desired_target_pos,
			"zoom": camera_rig.target_zoom_scale,
			"peek": camera_rig.latched_yaw_offset_deg,
			"follow": camera_rig.follow_actor,
			"player_vis": player_actor.visible if player_actor != null else true,
		}
		_checkin_vista_active = true
	if terrain_chunks != null:
		terrain_chunks.reset_predictive_pregen()
	if world_props != null:
		world_props.reset_predictive_tree_prewarm()
	if player_actor != null:
		player_actor.visible = false
	var hm: String = String(ui_root.onboarding_ui.chosen_hemisphere) if (ui_root != null and ui_root.has_modal_built("onboarding_ui")) else _startup_preview_hemi
	_apply_checkin_hemisphere_preview(hm)
	var vista_anchor := _get_checkin_harbor_vista_anchor(_live_time_s)
	var vista_cell := IsleTileMapScript.world_to_cell(vista_anchor.x, vista_anchor.z)
	var vista_acre := IsleTileMapScript.cell_to_acre(vista_cell.x, vista_cell.y)
	var vista_rad := _get_stream_radius()
	var vis_chk := _resolve_visual_season_state()
	var v_sig := "%d|%d|%s|%.3f|%d|%d,%d|%d" % [
		tile_map.get_instance_id(), tile_map.reset_epoch, String(vis_chk["season_id"]),
		float(vis_chk["snow_cover"]), 1 if bool(vis_chk["sakura_tinted"]) else 0,
		vista_acre.x, vista_acre.y, vista_rad
	]
	if v_sig != _last_vista_frame_sig:
		_last_vista_frame_sig = v_sig
		if terrain_chunks != null:
			terrain_chunks.set_active_window(vista_acre, vista_rad)
		if world_props != null:
			if stream_props:
				world_props.request_camera_stream(vista_acre, vista_rad, true)
			else:
				world_props.set_camera_view_acre(vista_acre, vista_rad, false)
			if terrain_chunks != null and terrain_chunks.mat_ground != null:
				world_props.sync_ground_building_rects(terrain_chunks.mat_ground, vista_anchor)
		if not stream_props:
			_refresh_fauna_and_water_anchors(vista_acre)
	elif world_props != null and terrain_chunks != null and terrain_chunks.mat_ground != null:
		world_props.sync_ground_building_rects(terrain_chunks.mat_ground, vista_anchor)
	camera_rig.follow_actor = false
	camera_rig.set_zoom_target(IsleCameraRigScript.DEFAULT_OUTDOOR_ZOOM_REF, immediate)
	var yaw_off := -3.2 + sin(_live_time_s * 0.34) * 1.8
	if immediate:
		camera_rig.snap_immediate(vista_anchor)
		camera_rig.set_peek_yaw_immediate(yaw_off)
	else:
		camera_rig.desired_target_pos = camera_rig._clamp_camera_target(vista_anchor + camera_rig.follow_offset)
		camera_rig.latched_yaw_offset_deg = yaw_off
	if terrain_chunks != null:
		var at := tile_map.get_airport_tile()
		var wp := tile_map.cell_center_world(at.x, at.y)
		terrain_chunks.push_water_ripple(Vector2(wp.x - 1.65, wp.z + 8.95), 1.05)
		terrain_chunks.push_water_ripple(Vector2(wp.x + 0.05, wp.z + 9.05), 0.90)


func _apply_checkin_hemisphere_preview(_hemi: String) -> void:
	if not _is_checkin_vista_open() or terrain_chunks == null:
		return
	var vis := _resolve_visual_season_state()
	var s_id := String(vis["season_id"])
	var snow := float(vis["snow_cover"])
	var sakura := bool(vis["sakura_tinted"])
	var w_id := "soft_snow" if s_id == "winter" else ("falling_leaves" if s_id == "autumn" else "clear_pollen")
	var b_id := "autumn_ochre" if s_id == "autumn" else "meadow_summer"
	var h_sig := "%d|%d|%s|%.3f|%d|%s|%s" % [
		tile_map.get_instance_id() if tile_map != null else 0,
		tile_map.reset_epoch if tile_map != null else -1,
		s_id, snow, 1 if sakura else 0, w_id, b_id
	]
	if h_sig == _last_checkin_hemi_preview_sig:
		return
	_last_checkin_hemi_preview_sig = h_sig
	terrain_chunks.apply_season_state(s_id, snow)
	if world_props != null:
		world_props.set_season_state(s_id, sakura, true)
	if terrain_chunks.mat_ground != null:
		var sid_int := 0 if s_id == "spring" else (1 if s_id == "summer" else (2 if s_id == "autumn" else 3))
		terrain_chunks.mat_ground.set_shader_parameter("season_id", sid_int)
		terrain_chunks.mat_ground.set_shader_parameter("snow_cover", snow)
	if game != null:
		var loader: ValleySceneLoader = game.get("scene_loader") as ValleySceneLoader
		if loader != null:
			loader.scene_weather = w_id
			loader.outdoor_biome = b_id
			loader.is_indoor_scene = false
		var ws: Variant = game.get("weather_system")
		if ws != null and ws.has_method("configure_weather"):
			ws.call("configure_weather", w_id, false, b_id)
		if game.has_method("sync_atmosphere_uniforms"):
			game.call("sync_atmosphere_uniforms", 10.35)
	_sync_isle_atmosphere(true)


func _cancel_checkin_preview() -> void:
	if _checkin_stage != null:
		_checkin_stage.free()
		_checkin_stage = null


func _apply_checkin_region_preview(is_lake: bool, layout_idx: int) -> void:
	_cancel_checkin_preview()
	if not _is_checkin_vista_open() or terrain_chunks == null:
		return
	var ob = ui_root.onboarding_ui
	var candidate := IsleTileMapScript.new()
	if not ob.apply_candidate(candidate, session.world_seed, is_lake, layout_idx, ob.chosen_hemisphere, ob.get_chosen_island_name()):
		push_error("Check-in preview missing for seed=%d lake=%s layout=%d" % [session.world_seed, is_lake, layout_idx])
		return
	var anchor := _get_checkin_harbor_vista_anchor(_live_time_s)
	var cell := IsleTileMapScript.world_to_cell(anchor.x, anchor.z)
	_checkin_stage = terrain_chunks.prepare_checkin_window(candidate, IsleTileMapScript.cell_to_acre(cell.x, cell.y), _get_stream_radius())


func _step_checkin_preview() -> void:
	if not _is_checkin_vista_open() or not ui_root.onboarding_ui.is_current_candidate(_checkin_stage.tile_map, session.world_seed):
		_cancel_checkin_preview()
		return
	var candidate := _checkin_stage.tile_map
	if _checkin_stage.current_season_id != terrain_chunks.current_season_id or _checkin_stage.current_snow_cover != terrain_chunks.current_snow_cover:
		_apply_checkin_region_preview(candidate.is_lake(), candidate.layout_id)
		return
	if terrain_chunks.step_checkin_window(_checkin_stage):
		return
	candidate.hemisphere = ui_root.onboarding_ui.chosen_hemisphere
	candidate.island_name = ui_root.onboarding_ui.get_chosen_island_name()
	terrain_chunks.publish_checkin_window(_checkin_stage)
	print_verbose("[checkin] published %s, terrain stream %s" % [candidate.landmarks.gen_params, _checkin_stage.get_pregen_stats()])
	_cancel_checkin_preview()
	_last_vista_frame_sig = ""
	_last_checkin_hemi_preview_sig = ""
	if world_props != null:
		var vis := _resolve_visual_season_state()
		world_props.clear_dynamic_props()
		world_props.set_season_state(vis.season_id, vis.sakura_tinted, false)
		world_props.rebuild_landmarks(onboarding, town_hall, villagers)
	frame_checkin_harbor_vista(true, true)


func _apply_startup_save_preview(is_lake: bool, hemi: String) -> void:
	if not _startup_select_mode or tile_map == null:
		return
	var clean_hm := "south" if hemi == "south" else "north"
	_startup_preview_hemi = clean_hm
	var vis := _resolve_visual_season_state()
	var s_id := String(vis["season_id"])
	var snow := float(vis["snow_cover"])
	var sakura := bool(vis["sakura_tinted"])
	if tile_map.is_lake() != is_lake or tile_map.hemisphere != clean_hm:
		_last_vista_frame_sig = ""
		_last_checkin_hemi_preview_sig = ""
		var nm := String(IsleIslandGenScript.LAKE_NAMES[0]) if is_lake else "MaiValley"
		IsleIslandGenScript.generate_island(tile_map, session.world_seed, 0, clean_hm, nm, is_lake)
		if terrain_chunks != null:
			terrain_chunks.clear_all_chunks()
			terrain_chunks.apply_season_state(s_id, snow)
			terrain_chunks.sync_grid_data_texture()
		if world_props != null:
			world_props.clear_dynamic_props()
			world_props.set_season_state(s_id, sakura, false)
			world_props.rebuild_landmarks(onboarding, town_hall, villagers)
	frame_checkin_harbor_vista(true)


func _restore_from_checkin_vista() -> void:
	_cancel_checkin_preview()
	if not _checkin_vista_active:
		return
	_checkin_vista_active = false
	_last_vista_frame_sig = ""
	_last_checkin_hemi_preview_sig = ""
	if player_actor != null:
		player_actor.visible = bool(_checkin_saved_cam.get("player_vis", true))
	if camera_rig != null and not _checkin_saved_cam.is_empty():
		camera_rig.follow_actor = bool(_checkin_saved_cam.get("follow", false))
		camera_rig.set_zoom_target(float(_checkin_saved_cam.get("zoom", IsleCameraRigScript.DEFAULT_OUTDOOR_ZOOM_REF)), true)
		camera_rig.set_peek_yaw_immediate(float(_checkin_saved_cam.get("peek", 0.0)))
		var prev_des: Vector3 = _checkin_saved_cam.get("desired", camera_rig.desired_target_pos) as Vector3
		camera_rig.desired_target_pos = prev_des
		camera_rig.locked_target_pos = prev_des
		camera_rig._push_to_game(true, 0.016)
		camera_rig._check_camera_acre_change()
	_checkin_saved_cam.clear()
	_apply_season_visuals()


func _get_effective_isle_render_hour() -> float:
	if _is_checkin_vista_open():
		return 10.35
	var base_h = harbor_excursion.get_harbor_hour_float() if is_on_harbor() else (clock.get_hour_float() if clock != null else 11.5)
	if lighting_preview != null and lighting_preview.has_method("effective_render_hour"):
		return float(lighting_preview.call("effective_render_hour", base_h))
	return base_h


func _sync_almanac_context() -> void:
	if ui_root == null:
		return
	ui_root.set_almanac_context({
		"clock": clock,
		"shop": shop,
		"visitors": visitors,
		"seasonal_events": seasonal_events,
		"onboarding": onboarding,
		"world_seed": session.world_seed if session != null else 20260501,
		"thumb_baker": thumb_baker,
		"db": db,
	})


func _refresh_fauna_and_water_anchors(center_acre: Vector2i) -> void:
	if world_props == null or (is_interior_active()):
		return
	_apply_fauna_and_water_anchors(world_props.collect_fauna_and_water_anchors(center_acre, 1, false))


func _apply_fauna_and_water_anchors(anchors: Dictionary) -> void:
	if terrain_chunks != null and terrain_chunks.has_method("sync_water_anchors"):
		# Never feed decorative shader-only fish_lanes into the live island water: every visible fish shadow
		# in water MUST correspond 1:1 to a real catchable IsleFishing shadow that vanishes when caught!
		terrain_chunks.call("sync_water_anchors", anchors.get("crowns", []) as Array, [])
	if game != null:
		var nat: Variant = game.get("nature")
		if nat != null and nat.has_method("sync_isle_spatial_anchors"):
			nat.call("sync_isle_spatial_anchors", anchors)


func _sync_isle_atmosphere(force: bool = false) -> void:
	if clock == null:
		return
	var eff_h := _get_effective_isle_render_hour()
	var is_in := is_interior_active()
	var checkin_open := _is_checkin_vista_open() and not is_in
	var s_id = harbor_excursion.get_harbor_season_id() if is_on_harbor() else clock.get_season_id()
	var w_sample := get_live_weather_sample()
	var w_id := _resolve_live_weather_id(s_id)
	if checkin_open:
		s_id = get_visual_season_id()
		w_id = "soft_snow" if s_id == "winter" else ("falling_leaves" if s_id == "autumn" else "clear_pollen")
	var rain_now: bool = (not is_in) and (not checkin_open) and bool(w_sample.get("is_raining_liquid", false))
	var rain_amt_f := float(w_sample.get("rain_amount", 1.0 if rain_now else 0.0)) if rain_now else 0.0
	var rainbow_amt_f := float(w_sample.get("rainbow_mix", 0.0)) if (not is_in and not checkin_open) else 0.0
	var tide_lvl_f := float(w_sample.get("tide_level", 0.0))
	var moon_glow_f := float(w_sample.get("moon_glow_mix", 0.0))
	var lake_mist_f := float(w_sample.get("lake_mist_mix", 0.0))
	var prev_active := checkin_open or (lighting_preview != null and bool(lighting_preview.call("is_active")))
	var in_win_sig := ""
	if is_in and _interior_stage != null:
		in_win_sig = "|%d|%d" % [1 if interior_stage.has_open_window() else 0, 1 if interior_stage.is_ceiling_light_on() else 0]
	var sig := "%d|%s|%s|%s|%s|%d|%d|%d%s" % [
		int(roundf(eff_h * 12.0)), s_id, w_id, str(is_in), str(prev_active),
		int(roundf(rainbow_amt_f * 20.0)), int(roundf(tide_lvl_f * 20.0)), int(roundf(moon_glow_f * 20.0)),
		in_win_sig,
	]
	if not force and sig == _last_atmos_sig:
		return
	_last_atmos_sig = sig
	if fishing != null:
		fishing.set_environment_modifiers(w_sample)
	if bugs != null:
		bugs.set_environment_modifiers(w_sample)

	if game != null:
		var nat: Variant = game.get("nature")
		if nat != null:
			if nat.has_method("sync_isle_indoor_acoustics"):
				nat.call(
					"sync_isle_indoor_acoustics",
					_interior_stage.get_open_window_ratio() if (is_in and _interior_stage != null) else 0.0,
					_interior_stage.has_lit_hearth() if (is_in and _interior_stage != null) else false,
					_interior_stage.is_camp_tent() if (is_in and _interior_stage != null) else false
				)
			if nat.has_method("apply_isle_climate"):
				nat.call("apply_isle_climate", w_id, s_id, is_in, eff_h)
		if prev_active or is_in:
			if game.has_method("apply_visual_render_hour"):
				game.call("apply_visual_render_hour", eff_h)
		else:
			if game.has_method("set_solar_hour"):
				game.call("set_solar_hour", eff_h)
		var ws_sync: Variant = game.get("weather_system")
		if ws_sync != null and not is_in:
			ws_sync.set("isle_tile_map_ref", _active_outdoor_map())
			if world_props != null and ws_sync.has_method("set_rain_cover"):
				var fps: Array = world_props._building_footprints
				var r_rects := PackedVector4Array()
				var r_axes := PackedVector2Array()
				for fv in fps:
					if fv is Vector4:
						r_rects.append(fv as Vector4)
						r_axes.append(Vector2(1.0, 0.0))
				ws_sync.call("set_rain_cover", r_rects, r_axes, r_rects.size())
			var b_id_live := "autumn_ochre" if s_id == "autumn" else "meadow_summer"
			if ws_sync.has_method("configure_weather"):
				if String(ws_sync.get("current_weather_id")) != w_id or bool(ws_sync.get("is_indoor")):
					ws_sync.call("configure_weather", w_id, false, b_id_live)
				elif w_id == "summer_rain":
					var rmm := ws_sync.get("ripple_mm_inst") as MultiMeshInstance3D
					if rmm != null and (not rmm.visible or (rmm.multimesh != null and rmm.multimesh.visible_instance_count <= 0)):
						ws_sync.call("_rebuild_ripples")

	if is_in and _interior_stage != null:
		if interior_stage.has_method("tick_lighting"):
			interior_stage.call("tick_lighting", eff_h)
		if interior_stage.has_method("refresh_indoor_motes"):
			interior_stage.call("refresh_indoor_motes")
	if is_on_harbor():
		_sync_harbor_cafe_outdoor_presence()

	var night_ev := smoothstep(18.25, 20.10, eff_h)
	var night_mo := 1.0 - smoothstep(5.05, 6.65, eff_h)
	var night_w := clampf(maxf(night_ev, night_mo), 0.0, 1.0)
	var dusk_af := smoothstep(15.35, 17.45, eff_h) * (1.0 - smoothstep(18.45, 19.75, eff_h))
	var dusk_w := clampf(dusk_af * (1.0 - night_w * 0.88), 0.0, 1.0)
	# Match acnh_water.gdshader positive time_shade_bias contract (0.0 day -> 0.40 dusk -> 1.02 night)
	var shade_bias := lerpf(lerpf(0.30 if rain_now else 0.0, 0.40, dusk_w), 1.02, night_w)
	var night_tint := Color(1.0, 1.0, 1.0).lerp(Color(0.98, 0.82, 0.68), dusk_w * 0.65).lerp(Color(0.56, 0.68, 0.90), night_w * 0.88)
	if terrain_chunks != null:
		terrain_chunks.apply_time_of_day(shade_bias, night_tint, rain_amt_f, night_w * 0.72, rainbow_amt_f, tide_lvl_f, moon_glow_f)
		terrain_chunks.apply_weather_environment(w_sample)
		if world_props != null:
			world_props.sync_design_weather(rain_amt_f, terrain_chunks.current_snow_cover)
		var rp_seed := HARBOR_WEATHER_SEED_CONST if is_on_harbor() else session.world_seed
		var rp_dk = harbor_excursion.get_harbor_day_key() if is_on_harbor() else clock.get_current_day_key()
		_low_tide_rock_pool_cells = terrain_chunks.get_low_tide_rock_pool_cells(tide_lvl_f, rp_seed, rp_dk)
		if world_props != null and not is_in and world_props.has_method("sync_low_tide_rock_pools"):
			world_props.call("sync_low_tide_rock_pools", tide_lvl_f, rp_seed, rp_dk, _low_tide_rock_pool_cells)
	# Lakeside morning & post-rain valley mist (reuses outline_post mist_basin/mist_far at zero extra pass cost!)
	var cat_m: ValleyCatalog = game.get("catalog") as ValleyCatalog if game != null else null
	if cat_m != null and cat_m.outline_post_mat != null:
		var om := cat_m.outline_post_mat
		var amap_m := _active_outdoor_map()
		var has_north_ridge_m := (amap_m != null and amap_m.is_lake() and not amap_m.is_water_cell(IsleTileMapScript.WIDTH / 2, 0))
		if not is_in and amap_m != null and amap_m.is_lake():
			var dawn_mist := smoothstep(4.6, 6.2, eff_h) * (1.0 - smoothstep(7.4, 9.2, eff_h))
			var nat_m: Variant = game.get("nature") if game != null else null
			var post_rain_w := clampf(float(nat_m.get("wet")), 0.0, 1.0) if (nat_m != null and nat_m.get("wet") != null) else 0.0
			var wet_mist := 0.30 if rain_now else (post_rain_w * 0.28)
			var basin_s := clampf(maxf(maxf(dawn_mist * 0.36, wet_mist), lake_mist_f * 0.36) + 0.06, 0.0, 0.42)
			var far_s := clampf(0.11 + maxf(dawn_mist * 0.16, lake_mist_f * 0.16) + (0.12 if rain_now else post_rain_w * 0.10), 0.0, 0.34)
			var mist_col := Color(0.88, 0.94, 0.92).lerp(Color(0.95, 0.88, 0.84), dusk_w * 0.55).lerp(Color(0.42, 0.52, 0.64), night_w * 0.72)
			om.set_shader_parameter("mist_basin_strength", basin_s)
			om.set_shader_parameter("mist_far_strength", far_s)
			om.set_shader_parameter("mist_color", mist_col)
			om.set_shader_parameter("mist_base_y", IsleTileMapScript.WATER_SURFACE_Y)
			if has_north_ridge_m:
				var bw_min_x := IsleTileMapScript.ORIGIN_X + 9.0
				var bw_max_x := IsleTileMapScript.ORIGIN_X + float(IsleTileMapScript.WIDTH) * IsleTileMapScript.TILE_SIZE_M - 9.0
				var bw_min_z := IsleTileMapScript.ORIGIN_Z + 9.0
				om.set_shader_parameter("border_woods_fade", Vector4(bw_min_x, bw_max_x, bw_min_z, 1.0))
			else:
				om.set_shader_parameter("border_woods_fade", Vector4(-99.0, 99.0, -83.0, 0.0))
		else:
			if not is_in:
				om.set_shader_parameter("mist_basin_strength", 0.0)
				om.set_shader_parameter("mist_far_strength", 0.0)
			om.set_shader_parameter("border_woods_fade", Vector4(-99.0, 99.0, -83.0, 0.0))
	# Lake District towering ring-mountain sunlight occlusion (shifts naturally with solar hour; strictly 0.0 on Ocean Island, open-water Mystery Lake Isles & indoors!)
	var amap_sh := _active_outdoor_map()
	var lk_sh_on := (not is_in and amap_sh != null and amap_sh.is_lake() and not amap_sh.is_water_cell(IsleTileMapScript.WIDTH / 2, 0))
	if game != null:
		game.set("lake_mountain_shadow_active", lk_sh_on)
	if lk_sh_on:
		var sun_v := Vector3(-0.22, 0.72, 0.65)
		if game != null and game.get("sun_light") is DirectionalLight3D:
			sun_v = (game.get("sun_light") as DirectionalLight3D).basis.z.normalized()
		var mtn_sh_w := clampf((1.0 - night_w * 0.92) * (1.0 - (0.55 if rain_now else 0.0)), 0.0, 1.0)
		var lk_vec := Vector4(sun_v.x, maxf(sun_v.y, 0.16), sun_v.z, mtn_sh_w)
		if game != null:
			game.set("last_lake_shadow_vec", lk_vec)
		RenderingServer.global_shader_parameter_set("mv_lake_shadow", lk_vec)
	else:
		var zero_vec := Vector4(0.0, 1.0, 0.0, 0.0)
		if game != null:
			game.set("last_lake_shadow_vec", zero_vec)
		RenderingServer.global_shader_parameter_set("mv_lake_shadow", zero_vec)
	if world_props != null:
		var actor_floor := Color(1.0, 1.0, 1.0).lerp(Color(0.98, 0.86, 0.76), dusk_w * 0.55).lerp(Color(0.70, 0.78, 0.94), night_w * 0.75)
		var bub_tint := Color(1.0, 1.0, 1.0).lerp(Color(0.92, 0.94, 1.0), night_w * 0.35)
		if is_in and _interior_stage != null:
			var has_w_in = interior_stage.has_open_window()
			var ceil_in = interior_stage.is_ceiling_light_on()
			if not has_w_in:
				actor_floor = Color(1.0, 0.98, 0.94) if ceil_in else Color(0.58, 0.62, 0.76)
				bub_tint = Color(1.0, 1.0, 1.0) if ceil_in else Color(0.88, 0.90, 0.98)
			elif not ceil_in:
				actor_floor = Color(0.88, 0.90, 0.95).lerp(Color(0.85, 0.76, 0.74), dusk_w * 0.55).lerp(Color(0.54, 0.60, 0.76), night_w * 0.85)
				bub_tint = Color(0.96, 0.97, 1.0).lerp(Color(0.86, 0.89, 0.98), night_w * 0.45)
			else:
				actor_floor = Color(1.0, 1.0, 1.0).lerp(Color(0.99, 0.90, 0.82), dusk_w * 0.45).lerp(Color(0.88, 0.87, 0.90), night_w * 0.55)
		world_props.apply_actor_atmosphere_tint(player_actor, actor_floor, bub_tint)
		if is_in and _interior_stage != null:
			for in_act_v in interior_stage._indoor_npc_actors.values():
				var in_va := in_act_v as ValleyResidentActor
				if in_va != null and is_instance_valid(in_va):
					if in_va.sprite_mat != null:
						in_va.sprite_mat.set_shader_parameter("night_ambient_floor", actor_floor)
					in_va.set_bubble_ambient_tint(bub_tint)
		if not is_in and world_props.is_inside_tree() and world_props.has_method("sync_outdoor_light_budget"):
			var lt_focus := camera_rig.locked_target_pos if camera_rig != null else (player_actor.current_anchor_pos if player_actor != null else Vector3.ZERO)
			world_props.call("sync_outdoor_light_budget", lt_focus, dusk_w, night_w, rain_now, _outdoor_light_off_pids)
	if autonomy != null and not is_in:
		var cat_a: ValleyCatalog = game.get("catalog") as ValleyCatalog if game != null else null
		autonomy.sync_weather_and_time_props(rain_now, eff_h, cat_a)
	if not is_in and not _temporary_tool_visible and hero_life != null and hero_life.local(self):
		_sync_player_handheld_prop()
	if not checkin_open:
		_sync_rain_crop_watering_if_raining()


func _is_point_occluded_by_outdoor_tall_prop(p: Vector3) -> bool:
	# Lightweight O(N_nearby) check so outdoor geometry keeps Early-Z toon_palette_opaque whenever unobstructed,
	# and switches cleanly to X-Ray cutaway only when Clover walks behind a building or nearby tall tree.
	if world_props != null:
		for fv in world_props._building_footprints:
			if fv is Vector4:
				var r := fv as Vector4
				if absf(p.x - r.x) <= r.z + 1.45 and p.z <= r.y + r.w + 0.35 and p.z >= r.y - r.w - 4.4:
					return true
	var amap := _active_outdoor_map()
	if amap != null:
		var c := IsleTileMapScript.world_to_cell(p.x, p.z)
		for dz in range(1, 3):
			for dx in range(-1, 2):
				var pl: Dictionary = amap.get_placement_at(c.x + dx, c.y + dz)
				if not pl.is_empty():
					var pk := String(pl.get("kind", ""))
					if pk.ends_with("_tree") or pk in ["fruit_tree", "cedar_tree", "hardwood_tree", "bamboo_tree", "money_tree", "palm_tree"]:
						return true
	return false


func _tick_live_atmosphere_and_shaders(delta: float) -> void:
	var is_in := is_interior_active()
	var checkin_open := _is_checkin_vista_open() and not is_in
	if checkin_open and camera_rig != null and tile_map != null:
		var want_vis := _resolve_visual_season_state()
		var want_s := String(want_vis["season_id"])
		var want_sak := bool(want_vis["sakura_tinted"])
		if (terrain_chunks != null and terrain_chunks.current_season_id != want_s) or (world_props != null and (world_props._current_season_id != want_s or world_props._m8_sakura_tinted != want_sak)):
			var hm_prev := String(ui_root.onboarding_ui.chosen_hemisphere) if (ui_root != null and ui_root.has_modal_built("onboarding_ui")) else _startup_preview_hemi
			_apply_checkin_hemisphere_preview(hm_prev)
		var vista_a := _get_checkin_harbor_vista_anchor(_live_time_s)
		camera_rig.desired_target_pos = camera_rig._clamp_camera_target(vista_a + camera_rig.follow_offset)
		camera_rig.latched_yaw_offset_deg = -3.2 + sin(_live_time_s * 0.34) * 1.8
		_checkin_ripple_acc += delta
		if _checkin_ripple_acc >= 0.92 and terrain_chunks != null:
			_checkin_ripple_acc = 0.0
			var at_r := tile_map.get_airport_tile()
			var wp_r := tile_map.cell_center_world(at_r.x, at_r.y)
			var pts := [
				Vector2(wp_r.x - 1.65, wp_r.z + 8.95),
				Vector2(wp_r.x + 0.05, wp_r.z + 9.05),
				Vector2(wp_r.x + 16.60, wp_r.z + 8.85),
			]
			var pt: Vector2 = pts[_checkin_ripple_idx % pts.size()]
			_checkin_ripple_idx += 1
			terrain_chunks.push_water_ripple(pt, 0.95)
	if terrain_chunks != null and not is_in:
		terrain_chunks.tick_water_fx(delta)
	if world_props != null:
		var listen_p := camera_rig.locked_target_pos if (camera_rig != null and not is_in) else (player_actor.current_anchor_pos if player_actor != null else Vector3.ZERO)
		world_props.set_listener_world_pos(listen_p)
	if game != null:
		var pitch_d := float(game.cam_pitch_deg) if ("cam_pitch_deg" in game) else -28.5
		var yaw_d := float(game.cam_yaw_deg) if ("cam_yaw_deg" in game) else 0.0
		var focus_p := Vector3.ZERO
		if not is_in:
			if camera_rig != null:
				focus_p = camera_rig.locked_target_pos
			elif player_actor != null:
				focus_p = player_actor.current_anchor_pos
		if _host_weather_system != null and is_instance_valid(_host_weather_system):
			_host_weather_system.set_focus_origin(focus_p)
			_host_weather_system.set_camera_angles(pitch_d, yaw_d)
		if _host_fauna != null and is_instance_valid(_host_fauna) and _host_fauna_can_set_cam:
			_host_fauna.call("set_camera_angles", pitch_d, yaw_d)
		var cat: ValleyCatalog = _host_catalog
		var cam: Camera3D = _host_pixel_cam if is_instance_valid(_host_pixel_cam) else null
		if cat != null and player_actor != null:
			var cam_open: bool = (ui_root != null and ui_root.is_modal_open("camera_mode")) or checkin_open
			var cam_fwd := (-cam.global_basis.z) if cam != null else Vector3(0.0, -0.47, -0.88)
			var in_decor_open: bool = is_in and ui_root != null and ui_root.is_modal_open("decor_ui")
			var out_decor_open: bool = (not is_in) and ui_root != null and ui_root.is_modal_open("outdoor_decor_ui")
			var xray_focus := player_actor.current_anchor_pos
			var want_xray := false
			if not cam_open:
				if in_decor_open:
					want_xray = true
					var df_v: Variant = ui_root.decor_ui.call("get_xray_focus_world") if ui_root.decor_ui.has_method("get_xray_focus_world") else ui_root.decor_ui.get("_cand_world_pos")
					if df_v is Vector3:
						xray_focus = df_v as Vector3
				elif out_decor_open:
					want_xray = true
					var odf_v: Variant = ui_root.outdoor_decor_ui.call("get_xray_focus_world") if ui_root.outdoor_decor_ui.has_method("get_xray_focus_world") else ui_root.outdoor_decor_ui.get("_cand_world_pos")
					if odf_v is Vector3:
						xray_focus = odf_v as Vector3
				elif not is_in:
					want_xray = _is_point_occluded_by_outdoor_tall_prop(player_actor.current_anchor_pos)
			cat.update_xray_cutaway(want_xray, xray_focus, cam_fwd, 2.05, xray_focus.y)
			player_actor.set_occlusion_hint(not is_in)
		if cam != null and cam.get_viewport() != null and (ui_root == null or ui_root.world_bubble_overlay == null):
			var bub_actors: Array = []
			if player_actor != null and is_instance_valid(player_actor) and player_actor.bubble_mi != null and player_actor.bubble_mi.visible and player_actor.bubble_mi.mesh != null:
				bub_actors.append(player_actor)
			if not is_in and world_props != null:
				for nid_b in world_props._npc_actors.keys():
					var na_b := world_props._npc_actors[nid_b] as ValleyResidentActor
					if na_b != null and is_instance_valid(na_b) and na_b.bubble_mi != null and na_b.bubble_mi.visible and na_b.bubble_mi.mesh != null:
						bub_actors.append(na_b)
			elif is_in and _interior_stage != null:
				for nid_i in interior_stage._indoor_npc_actors.keys():
					var na_i := interior_stage._indoor_npc_actors[nid_i] as ValleyResidentActor
					if na_i != null and is_instance_valid(na_i) and na_i.bubble_mi != null and na_i.bubble_mi.visible and na_i.bubble_mi.mesh != null:
						bub_actors.append(na_i)
			if not bub_actors.is_empty():
				BubbleLayoutScript.place(bub_actors, cam)
	_atmos_sync_acc += delta
	if _atmos_sync_acc >= 0.85:
		_atmos_sync_acc = 0.0
		_sync_isle_atmosphere(false)


func _on_studio_open_requested(from_source: String) -> void:
	if ui_root == null:
		return
	_studio_return_source = from_source
	var cat: ValleyCatalog = game.get("catalog") as ValleyCatalog if game != null else null
	var loader: ValleySceneLoader = game.get("scene_loader") as ValleySceneLoader if game != null else null
	var reg: ValleyCharacterRegistry = loader.character_registry if (loader != null and loader.character_registry != null) else ValleyCharacterRegistry.get_shared(cat)
	var maker: Variant = reg.character_maker() if (reg != null and reg.has_method("character_maker")) else ValleyCharacterMakerScript.new()
	if from_source == "manager" and villagers.manager_only:
		var initial := villagers.manager_recipe.duplicate(true)
		if initial.is_empty():
			initial = ValleyCharacterMakerScript.new_recipe()
			initial.merge({"hair": 2, "bangs": 8, "hair_color": 4, "eyes": 5, "ears": 1, "ear_color": 4, "outfit": 3, "fabric": 4, "trim": 8, "mouth": 4, "face": 2, "skin": 1}, true)
		ui_root.open_character_studio(maker, initial, db.get_npc_name(IsleVillagersScript.MANAGER_ID), false, null, from_source)
		return
	if from_source == "onboarding_partner" and ui_root.onboarding_ui != null and onboarding.phase == IsleOnboardingScript.PHASE_CHECKIN:
		var init_pr: Dictionary = ui_root.onboarding_ui.get_chosen_partner_recipe()
		var raw_pnm: String = ui_root.onboarding_ui._partner_name_edit.text if ui_root.onboarding_ui._partner_name_edit != null else ui_root.onboarding_ui.chosen_partner_name
		var init_pnm: String = raw_pnm.strip_edges()
		if init_pnm.is_empty():
			init_pnm = IsleOnboardingScript.DEFAULT_PARTNER_NAME
		ui_root.open_character_studio(maker, init_pr, init_pnm, false, null, from_source)
		return
	if from_source == "onboarding" and ui_root.onboarding_ui != null and onboarding.phase == IsleOnboardingScript.PHASE_CHECKIN:
		var init_r: Dictionary = ui_root.onboarding_ui.custom_player_recipe
		if init_r.is_empty():
			init_r = IsleOnboardingScript.get_preset_base_recipe(ui_root.onboarding_ui.chosen_preset)
		var raw_nm: String = ui_root.onboarding_ui._name_edit.text if ui_root.onboarding_ui._name_edit != null else ui_root.onboarding_ui.chosen_name
		var init_nm: String = raw_nm.strip_edges()
		if init_nm.is_empty():
			init_nm = ui_root.onboarding_ui.chosen_name.strip_edges()
		if init_nm.is_empty():
			init_nm = "麦麦"
		var ob_free := is_free_wardrobe_enabled()
		var ob_access := IsleClosetScript.full_catalog_access(db) if ob_free else IsleClosetScript.starter_access()
		ui_root.open_character_studio(maker, init_r, init_nm, true, ob_access, from_source, ob_free)
		return
	var current := closet.apply_to_recipe(_get_player_base_recipe(), designs) if closet.bootstrapped else _get_player_base_recipe()
	var hero_free := (from_source == "hero") and is_free_wardrobe_enabled()
	var hero_access := IsleClosetScript.full_catalog_access(db) if hero_free else (closet.owned if closet.bootstrapped else IsleClosetScript.starter_access())
	ui_root.open_character_studio(maker, current, onboarding.player_name, false, hero_access, from_source, hero_free)


func _on_studio_applied(new_recipe: Dictionary, new_name: String) -> void:
	var clean_rec := ValleyCharacterMakerScript.read_recipe(new_recipe)
	var clean_nm := new_name.strip_edges()
	var cat: ValleyCatalog = game.get("catalog") as ValleyCatalog if game != null else null
	var loader: ValleySceneLoader = game.get("scene_loader") as ValleySceneLoader if game != null else null
	var reg: ValleyCharacterRegistry = loader.character_registry if (loader != null and loader.character_registry != null) else ValleyCharacterRegistry.get_shared(cat)
	if _studio_return_source == "manager" and villagers.manager_only:
		if clean_rec.is_empty():
			ui_root.show_toast("角色外形无效")
			return
		var vid := IsleVillagersScript.MANAGER_ID
		var changed := session.commit_op("player", "manager_appearance", func() -> Dictionary:
			villagers.manager_recipe = clean_rec.duplicate(true)
			villagers.manager_name = clean_nm.left(12) if not clean_nm.is_empty() else db.get_npc_name(vid)
			return {"ok": true}
		)
		if not changed.ok:
			ui_root.show_toast("保存失败")
			return
		db.npcs[vid]["name"] = villagers.manager_name
		var actor := world_props.get_npc_actor(vid)
		if actor != null:
			var baked := IsleClosetScript.bake_live_player_record(clean_rec, null, null, reg, villagers.manager_name, "isle_manager_live")
			actor.apply_character_record(baked, true)
		_sync_cabin_indoor_partner()
		return
	if _studio_return_source == "onboarding_partner" and onboarding != null and onboarding.phase == IsleOnboardingScript.PHASE_CHECKIN:
		if clean_rec.is_empty():
			ui_root.show_toast("搭档外形无效")
			return
		var p_nm_final := clean_nm.left(12) if not clean_nm.is_empty() else IsleOnboardingScript.DEFAULT_PARTNER_NAME
		var prev_p_rec := IsleClosetScript.bake_live_player_record(clean_rec, null, null, reg, p_nm_final, "isle_partner_checkin_preview")
		var prev_p_texs: Dictionary = prev_p_rec.get("textures", {}) as Dictionary if (prev_p_rec.get("textures") is Dictionary) else {}
		var prev_p_tex: Texture2D = (prev_p_texs.get("front", prev_p_rec.get("front", null))) as Texture2D
		if ui_root != null and ui_root.onboarding_ui != null:
			ui_root.onboarding_ui.set_custom_partner_preview(prev_p_tex, clean_rec, p_nm_final)
		ValleyPocketUiTheme.play_sfx("confirm", self)
		return
	var free_mode := is_free_wardrobe_enabled()
	var access := IsleClosetScript.full_catalog_access(db) if free_mode else (closet.owned if closet.bootstrapped else IsleClosetScript.starter_access())
	if clean_rec.is_empty() or not IsleClosetScript.permits_studio_outfit(clean_rec, access):
		ui_root.show_toast("请换上衣橱里已有的衣物")
		return
	if _studio_return_source == "onboarding" and onboarding != null and onboarding.phase == IsleOnboardingScript.PHASE_CHECKIN:
		var prev_rec := IsleClosetScript.bake_live_player_record(clean_rec, null, null, reg, clean_nm if not clean_nm.is_empty() else "麦麦", "isle_checkin_preview")
		var prev_texs: Dictionary = prev_rec.get("textures", {}) as Dictionary if (prev_rec.get("textures") is Dictionary) else {}
		var prev_tex: Texture2D = (prev_texs.get("front", prev_rec.get("front", null))) as Texture2D
		if ui_root != null and ui_root.onboarding_ui != null:
			if not clean_nm.is_empty():
				ui_root.onboarding_ui.chosen_name = clean_nm
				if ui_root.onboarding_ui._name_edit != null:
					ui_root.onboarding_ui._name_edit.text = clean_nm
			ui_root.onboarding_ui.set_custom_player_preview(prev_tex, clean_rec)
		ValleyPocketUiTheme.play_sfx("confirm", self)
		return
	var res := session.commit_op("player", "apply_character_studio", func() -> Dictionary:
		if free_mode and not closet.bootstrapped:
			closet.bootstrap_from_recipe(_get_player_base_recipe(), false)
		if closet.bootstrapped:
			if free_mode:
				closet.grant_equipped_from_recipe(clean_rec)
			var worn := closet.apply_studio_outfit(clean_rec)
			if not worn.ok:
				return worn
		onboarding.player_recipe = clean_rec.duplicate(true)
		if not clean_nm.is_empty():
			onboarding.player_name = clean_nm.substr(0, 12)
		return {"ok": true}
	)
	if bool(res.get("ok", false)):
		ValleyPocketUiTheme.play_sfx("confirm", self)
		_refresh_player_closet_appearance()
		_sync_harbor_self_appearance()
		if ui_root != null:
			ui_root.refresh_all_views()
	else:
		ui_root.show_toast("保存失败")


func _on_camera_lighting_preview(preset_idx: int) -> void:
	if lighting_preview == null:
		return
	if preset_idx < 0 or preset_idx >= ValleyLightingPreviewScript.PRESET_ORDER.size():
		lighting_preview.call("clear_preview")
	else:
		lighting_preview.call("set_preview_preset", ValleyLightingPreviewScript.PRESET_ORDER[preset_idx])
	if ui_root != null and ui_root.hud != null:
		ui_root.hud.is_raining = is_currently_raining()
		ui_root.hud.queue_redraw()
	_sync_isle_atmosphere(true)


func _on_camera_pose_requested() -> void:
	ValleyPocketUiTheme.play_sfx("confirm", self)
	var cam: Camera3D = game.get("pixel_cam") as Camera3D if game != null else null
	var look_pt := cam.global_position if cam != null else (player_actor.current_anchor_pos + Vector3(0.0, 0.0, 6.0) if player_actor != null else Vector3(0.0, 0.0, 6.0))
	if player_actor != null:
		if player_controller != null:
			player_controller.face_world_point(look_pt)
		player_actor.trigger_greet_hop()
		player_actor.show_pixel_bubble("happy", "", 2.4)
	if world_props != null and (not is_interior_active()):
		var ppos := player_actor.current_anchor_pos if player_actor != null else Vector3.ZERO
		for nid_p in world_props._npc_actors.keys():
			var nact := world_props._npc_actors[nid_p] as ValleyResidentActor
			if nact != null and is_instance_valid(nact):
				if Vector2(nact.current_anchor_pos.x - ppos.x, nact.current_anchor_pos.z - ppos.z).length() <= 11.5:
					nact.face_towards_world_pos(look_pt)
					nact.trigger_greet_hop()
					nact.show_pixel_bubble("sparkle", "", 2.2)
		if is_on_harbor() and harbor_peers != null:
			harbor_peers.trigger_stage_peers_camera_pose()


func _on_toggle_window_curtain(win_idx: int) -> void:
	if not is_interior_active():
		return
	var cr: Dictionary = interior_stage.toggle_window_curtain(win_idx, session)
	if not cr.ok:
		push_warning("toggle_window_curtain room=%s window=%d result=%s" % [interior_stage.room_id, win_idx, cr])
		return
	play_actor_interaction(player_actor, "interact_touch", cr.get("world_pos", Vector3.ZERO) as Vector3)
	_sync_isle_atmosphere(true)


func _on_toggle_room_ceiling_light() -> void:
	if not is_interior_active() or interior_stage.site_id != "home:player" or home == null or session == null:
		return
	if session.read_only:
		ValleyPocketUiTheme.play_sfx("deny", self)
		if ui_root != null:
			ui_root.show_toast("只读存档不可更改房间照明")
		return
	var res: Dictionary = interior_stage.toggle_ceiling_light(session)
	if not res.ok:
		push_warning("toggle_ceiling_light slot=%s room=%s result=%s" % [session.slot_name, interior_stage.room_id, res])
		return
	if ui_root != null and ui_root.hud != null:
		ui_root.hud.room_light_on = res.ceiling_light_on
		ui_root.hud._layout_controls()
		ui_root.hud.queue_redraw()
	_sync_isle_atmosphere(true)


func _needs_infra_migration() -> bool:
	if not construction.active_project.is_empty() or not construction.built_bridges.is_empty() or not construction.built_inclines.is_empty():
		return true
	for pid in tile_map.bridges:
		if not tile_map.placements.has(pid):
			return true
	for r in tile_map.ramps.values():
		if tile_map.get_ground_placement_at(r.cx, r.cz).get("kind") != "incline_furniture":
			return true
	return false


func _sync_infra(res: Dictionary) -> void:
	if not res.get("ok", false) or not res.has("dirty_acres"):
		return
	if terrain_chunks != null:
		terrain_chunks.sync_grid_data_texture()
		for ac in res.dirty_acres:
			terrain_chunks.rebuild_acre(ac.x, ac.y)
	if world_props != null:
		world_props.sync_bridges()


func change_outdoor_setting(pid: String, key: String, value := "") -> void:
	if is_away_from_main_island() or not tile_map.placements.has(pid):
		return
	var p: Dictionary = tile_map.placements[pid].duplicate(true)
	var md: Dictionary = p.get("meta", {})
	match key:
		"locked", "growth_locked":
			md[key] = not bool(md.get(key, false))
		"gate_mode":
			if not String(p.item_id).begins_with("fence_gate_") or value not in ["auto", "open", "bolted"]:
				return
			var cell := Vector2i(p.cx, p.cz)
			if value == "bolted" and (cell == get_player_cell() or cell in _collect_active_npc_cells()):
				ui_root.show_toast("有人正在通行")
				return
			md.gate_mode = value
			p.blocking = value == "bolted"
		"sign_design":
			if designs.slots.is_empty() or not db.item_has_tag(p.item_id, "sign"):
				return
			md.design_id = _next_sign_design(md.get("design_id", ""))
		_:
			return
	p.meta = md
	var result := session.commit_op("player", "outdoor_decor_setting", func() -> Dictionary:
		return {"ok": tile_map.update_placement(pid, p)}
	, "", {}, true)
	if result.ok:
		var ac := IsleTileMapScript.cell_to_acre(p.cx, p.cz)
		tile_nav.patch_acres([ac])
		world_props.sync_active_props(ac, 1, true)


func _next_sign_design(current: String) -> String:
	for i in range(designs.slots.size()):
		if designs.slots[i].id == current:
			return designs.slots[(i + 1) % designs.slots.size()].id
	return designs.slots[0].id


func _finish_guest_outdoor_decor_request(op_kind: String, req_r: Dictionary) -> void:
	if world_props != null:
		world_props.set_hidden_edit_prop("")
	if ui_root != null:
		if ui_root.is_modal_open("outdoor_decor_ui"):
			if ui_root.outdoor_decor_ui.has_method("notify_outdoor_op_result"):
				ui_root.outdoor_decor_ui.call("notify_outdoor_op_result", op_kind, req_r)
			elif ui_root.outdoor_decor_ui.has_method("notify_operation_committed"):
				ui_root.outdoor_decor_ui.call("notify_operation_committed", op_kind, req_r)
		ValleyPocketUiTheme.play_sfx("confirm" if bool(req_r.get("ok", false)) else "deny", self)
		ui_root.refresh_all_views()


func _on_outdoor_place_committed(slot_idx: int, cell: Vector2i, rot_deg: int) -> void:
	if is_visiting_home():
		var req_r: Dictionary = home_visit.ops.request("place",{"cx":cell.x,"cz":cell.y,"rot":posmod(roundi(float(rot_deg) / 90.0),4),"slot":slot_idx})
		_finish_guest_outdoor_decor_request("place", req_r)
		return
	if _is_player_resting():
		if ui_root != null:
			ui_root.show_toast("需先起身")
		return
	if is_away_from_main_island():
		return
	var pc := get_player_cell()
	var pre_op_sd := IsleTreesScript.Layout.source(pockets, home, slot_idx)
	var npc_cells: Array[Vector2i] = world_props.get_occupied_npc_cells() if world_props != null else []
	var res := session.commit_op("player", "outdoor_decor_place", func() -> Dictionary:
		var lm := _require_land_mode(false, false)
		if not bool(lm.get("ok", false)):
			return lm
		if db.get_item(pre_op_sd.get("id", "")).has("infra_kind"):
			return {"ok":false,"reason":"home_construction_paused"} if is_home_multiplayer() else Infra.apply(tile_map, db, pockets, home, npc_cells + [pc], "", cell, rot_deg, slot_idx)
		if String(pre_op_sd.get("id", "")) == IsleFishingScript.LAKE_CREEL_ITEM_ID:
			var cr_pl := IsleFishingScript.place_lake_creel(cell, tile_map, clock.get_current_day_key())
			if bool(cr_pl.get("ok", false)):
				var cr_pl_pid := String(cr_pl.get("pid", ""))
				if not cr_pl_pid.is_empty() and tile_map.placements.has(cr_pl_pid):
					var cr_pl_e := (tile_map.placements[cr_pl_pid] as Dictionary).duplicate(true)
					var cr_pl_m: Dictionary = cr_pl_e.get("meta", {}) as Dictionary if (cr_pl_e.get("meta") is Dictionary) else {}
					cr_pl_e["meta"] = IsleTreesScript.preserve_harbor_gift_meta(pre_op_sd.get("meta", {}) as Dictionary if (pre_op_sd.get("meta") is Dictionary) else {}, cr_pl_m)
					tile_map.update_placement(cr_pl_pid, cr_pl_e)
				IsleTreesScript.Layout.consume(pockets, home, slot_idx)
				cr_pl["touched_acres"] = [IsleTileMapScript.cell_to_acre(cell.x, cell.y)]
			return cr_pl
		var iid := String(pre_op_sd.get("id", ""))
		if IslePocketsScript.is_slot_dict_locked(pre_op_sd):
			return {"ok": false, "reason": "locked"}
		if is_home_multiplayer() and home_visit != null:
			var cat_p = world_props.catalog if world_props != null else null
			var snap_hp: Dictionary = IsleTreesScript.Layout.snap(tile_map, db, cat_p, iid, cell)
			if not snap_hp.is_empty() and home_visit.ops.is_outdoor_group_in_use_for_host(tile_map, String(snap_hp.get("host_pid", ""))):
				return {"ok": false, "reason": "occupied", "label": "访客正在使用该桌面或桌游，暂时无法摆放"}
			var fp_hp: Vector2i = IsleTreesScript.compute_outdoor_tile_footprint(iid, db, rot_deg)
			if home_visit.ops.is_outdoor_rect_in_use_for_host(tile_map, cell, fp_hp, ""):
				return {"ok": false, "reason": "occupied", "label": "访客正在使用该位置家具，暂时无法摆放"}
		if db.get_item_category(iid) in ["seed", "flower", "fruit"] or iid == "potted_tree" or iid.begins_with("start_"):
			if cell in npc_cells:
				return {"ok": false, "reason": "overlaps_npc"}
			var packet := IslePocketsScript.new()
			packet.setup(db)
			packet.slots[0] = pre_op_sd.duplicate(true)
			var planted := rocks_dig.plant_from_pocket(0, cell, tile_map, packet, db, nook_miles, pc, flora_genetics, farming, gyroids, session.world_seed, clock.get_current_day_key(), is_currently_raining())
			if planted.ok:
				IsleTreesScript.Layout.consume(pockets, home, slot_idx)
				planted.entry = tile_map.get_any_placement_at(cell.x, cell.y)
			return planted
		var pl_r := trees.place_furniture_from_pocket(slot_idx, pc, Vector2i.ZERO, rot_deg, cell, npc_cells, home, world_props.catalog if world_props != null else null)
		if bool(pl_r.get("ok", false)):
			sync_decor_placed_peak()
		return pl_r
	, "", {}, true)
	_sync_infra(res)
	if bool(res.get("ok", false)):
		var op_wp := tile_map.cell_center_world(cell.x, cell.y) + Vector3(0.0, 0.16, 0.0)
		play_actor_interaction(player_actor, "place_item", op_wp, String(pre_op_sd.get("id", "")), String(pre_op_sd.get("variant", "")), "place")
		if world_props != null:
			world_props.spawn_action_puff(op_wp, "dust")
		_play_world_foley("furniture_pop")
		ValleyPocketUiTheme.play_sfx("confirm", self)
		var p_acres: Array = res.get("touched_acres", [IsleTileMapScript.cell_to_acre(cell.x, cell.y)]) as Array
		if tile_nav != null:
			tile_nav.patch_acres(p_acres)
		if sea_field != null and (res.has("dirty_acres") or _is_near_coastal_beach(cell, 2)):
			sea_field.rebuild(tile_map, tile_nav)
		if terrain_chunks != null and terrain_chunks.has_method("patch_grid_data_halo"):
			terrain_chunks.patch_grid_data_halo(cell.x, cell.y, 2)
		if world_props != null:
			world_props.sync_active_props(IsleTileMapScript.cell_to_acre(cell.x, cell.y), 1, true)
		_refresh_fauna_and_water_anchors(IsleTileMapScript.cell_to_acre(cell.x, cell.y))
		if ui_root != null:
			ui_root.clear_toast()
			if ui_root.is_modal_open("outdoor_decor_ui"):
				if ui_root.outdoor_decor_ui.has_method("notify_outdoor_op_result"):
					ui_root.outdoor_decor_ui.call("notify_outdoor_op_result", "place", res)
				elif ui_root.outdoor_decor_ui.has_method("notify_operation_committed"):
					ui_root.outdoor_decor_ui.call("notify_operation_committed", "place", res)
			ui_root.refresh_all_views()
	elif ui_root != null:
		if ui_root.is_modal_open("outdoor_decor_ui") and ui_root.outdoor_decor_ui.has_method("notify_outdoor_op_result"):
			ui_root.outdoor_decor_ui.call("notify_outdoor_op_result", "place", res)
		ValleyPocketUiTheme.play_sfx("deny", self)
		ui_root.show_toast(String(res.get("label", "此处无法摆放")))


func _on_outdoor_move_committed(pid: String, cell: Vector2i, rot_deg: int) -> void:
	if is_visiting_home():
		var req_r: Dictionary = home_visit.ops.request("move",{"pid":pid,"cx":cell.x,"cz":cell.y,"rot":posmod(roundi(float(rot_deg) / 90.0),4)})
		_finish_guest_outdoor_decor_request("move", req_r)
		return
	if _is_player_resting() or (_outdoor_seated and player_actor.occupied_socket_uid.begins_with(pid + ":")):
		if world_props != null:
			world_props.set_hidden_edit_prop("")
		ui_root.show_toast("需先起身")
		return
	if is_away_from_main_island():
		if world_props != null:
			world_props.set_hidden_edit_prop("")
		return
	var was_occupied := autonomy != null and autonomy.is_furniture_occupied(pid)
	var old_cell := Vector2i(-999, -999)
	if tile_map != null and tile_map.placements.has(pid):
		var pe := tile_map.placements[pid] as Dictionary
		old_cell = Vector2i(int(pe.get("cx", -999)), int(pe.get("cz", -999)))
	var pc := get_player_cell()
	var npc_cells: Array[Vector2i] = []
	if world_props != null:
		for nc in world_props.get_occupied_npc_cells():
			if was_occupied and old_cell.x >= 0 and absi(nc.x - old_cell.x) <= 2 and absi(nc.y - old_cell.y) <= 2:
				continue
			npc_cells.append(nc)
	var res := session.commit_op("player", "outdoor_decor_move", func() -> Dictionary:
		var lm := _require_land_mode(false, false)
		if not bool(lm.get("ok", false)):
			return lm
		if tile_map.placements.get(pid, {}).get("kind") in Infra.KINDS:
			return {"ok":false,"reason":"home_construction_paused"} if is_home_multiplayer() else Infra.apply(tile_map, db, pockets, home, npc_cells + [pc], pid, cell, rot_deg)
		if is_home_multiplayer() and home_visit != null:
			if home_visit.ops.is_outdoor_group_in_use_for_host(tile_map, pid):
				return {"ok": false, "reason": "occupied", "label": "访客正在使用该家具或桌面桌游，暂时无法移动"}
			var mv_ent: Dictionary = tile_map.placements.get(pid, {}) as Dictionary
			var mv_iid := String(mv_ent.get("item_id", ""))
			var cat_m = world_props.catalog if world_props != null else null
			var snap_hm: Dictionary = IsleTreesScript.Layout.snap(tile_map, db, cat_m, mv_iid, cell, pid)
			if not snap_hm.is_empty() and home_visit.ops.is_outdoor_group_in_use_for_host(tile_map, String(snap_hm.get("host_pid", ""))):
				return {"ok": false, "reason": "occupied", "label": "目标桌面正在使用中，暂时无法移动"}
			var fp_hm: Vector2i = IsleTreesScript.compute_outdoor_tile_footprint(mv_iid, db, rot_deg)
			if home_visit.ops.is_outdoor_rect_in_use_for_host(tile_map, cell, fp_hm, pid):
				return {"ok": false, "reason": "occupied", "label": "访客正在使用目标区域家具，暂时无法移动"}
		return trees.move_placed_furniture(pid, cell, rot_deg, tile_map, db, pc, npc_cells, world_props.catalog if world_props != null else null)
	, "", {}, true)
	_sync_infra(res)
	if bool(res.get("ok", false)):
		if was_occupied:
			autonomy.evict_seat(pid, world_props, tile_map)
		var mv_wp := tile_map.cell_center_world(cell.x, cell.y) + Vector3(0.0, 0.16, 0.0)
		play_actor_interaction(player_actor, "place_item", mv_wp)
		if world_props != null:
			world_props.spawn_action_puff(mv_wp, "dust")
		_play_world_foley("furniture_pop")
		ValleyPocketUiTheme.play_sfx("confirm", self)
		var m_acres: Array = res.get("touched_acres", [IsleTileMapScript.cell_to_acre(cell.x, cell.y)]) as Array
		if tile_nav != null:
			tile_nav.patch_acres(m_acres)
		if sea_field != null and (res.has("dirty_acres") or (_is_near_coastal_beach(cell, 2) or (old_cell.x >= 0 and _is_near_coastal_beach(old_cell, 2)))):
			sea_field.rebuild(tile_map, tile_nav)
		if terrain_chunks != null and terrain_chunks.has_method("patch_grid_data_halo"):
			terrain_chunks.patch_grid_data_halo(cell.x, cell.y, 2)
			if old_cell.x >= 0:
				terrain_chunks.patch_grid_data_halo(old_cell.x, old_cell.y, 2)
		if world_props != null:
			world_props.set_hidden_edit_prop("")
			world_props.sync_active_props(IsleTileMapScript.cell_to_acre(cell.x, cell.y), 1, true)
		_refresh_fauna_and_water_anchors(IsleTileMapScript.cell_to_acre(cell.x, cell.y))
		if ui_root != null:
			ui_root.clear_toast()
			if ui_root.is_modal_open("outdoor_decor_ui"):
				if ui_root.outdoor_decor_ui.has_method("notify_outdoor_op_result"):
					ui_root.outdoor_decor_ui.call("notify_outdoor_op_result", "move", res)
				elif ui_root.outdoor_decor_ui.has_method("notify_operation_committed"):
					ui_root.outdoor_decor_ui.call("notify_operation_committed", "move", res)
			ui_root.refresh_all_views()
	else:
		if world_props != null:
			world_props.set_hidden_edit_prop("")
		if ui_root != null:
			if ui_root.is_modal_open("outdoor_decor_ui") and ui_root.outdoor_decor_ui.has_method("notify_outdoor_op_result"):
				ui_root.outdoor_decor_ui.call("notify_outdoor_op_result", "move", res)
			ValleyPocketUiTheme.play_sfx("deny", self)
			ui_root.show_toast(String(res.get("label", "此处无法摆放")))


func _on_outdoor_stow_committed(pid: String) -> void:
	if is_visiting_home():
		var req_r: Dictionary = home_visit.ops.request("stow",{"pid":pid})
		_finish_guest_outdoor_decor_request("stow", req_r)
		return
	if _is_player_resting() or (_outdoor_seated and player_actor.occupied_socket_uid.begins_with(pid + ":")):
		if world_props != null:
			world_props.set_hidden_edit_prop("")
		ui_root.show_toast("需先起身")
		return
	if is_away_from_main_island():
		if world_props != null:
			world_props.set_hidden_edit_prop("")
		return
	var was_occupied := autonomy != null and autonomy.is_furniture_occupied(pid)
	var res := session.commit_op("player", "outdoor_decor_stow", func() -> Dictionary:
		var lm := _require_land_mode(false, false)
		if not bool(lm.get("ok", false)):
			return lm
		if tile_map != null and tile_map.placements.has(pid):
			var st_pd: Dictionary = tile_map.placements[pid] as Dictionary
			if st_pd.get("kind") in Infra.KINDS:
				var occupied := world_props.get_occupied_npc_cells() if world_props != null else []
				return {"ok":false,"reason":"home_construction_paused"} if is_home_multiplayer() else Infra.apply(tile_map, db, pockets, home, occupied + [get_player_cell()], pid, Vector2i.ZERO, 0, -1, true)
			if is_home_multiplayer() and home_visit != null and home_visit.ops.is_outdoor_group_in_use_for_host(tile_map, pid):
				return {"ok": false, "reason": "occupied", "label": "访客正在使用该家具或桌面桌游，暂时无法收起"}
			var st_iid_chk := String(st_pd.get("item_id", ""))
			var st_md_chk: Dictionary = st_pd.get("meta", {}) as Dictionary if (st_pd.get("meta") is Dictionary) else {}
			if IsleHabitatsScript.is_enclosure_item(st_iid_chk, db) and IsleHabitatsScript.is_habitat_non_empty(st_md_chk):
				return {"ok": false, "reason": "habitat_not_empty"}
		return trees.pickup_placed_furniture(pid, tile_map, pockets, db, home)
	, "", {}, true)
	_sync_infra(res)
	if bool(res.get("ok", false)):
		_outdoor_light_off_pids.erase(pid)
		if was_occupied:
			autonomy.evict_seat(pid, world_props, tile_map)
		_play_world_foley("furniture_pop")
		ValleyPocketUiTheme.play_sfx("confirm", self)
		var st_iid := String(res.get("item_id", ""))
		var st_var := String(res.get("variant", "")).strip_edges()
		var st_cell: Vector2i = res.get("cell", get_player_cell()) as Vector2i
		var st_wp := tile_map.cell_center_world(st_cell.x, st_cell.y) + Vector3(0.0, 0.22, 0.0)
		play_actor_interaction(player_actor, "pickup_surface", st_wp, st_iid, st_var, "pickup")
		if world_props != null:
			world_props.spawn_action_puff(st_wp, "dust")
		if thumb_baker != null and thumb_baker.has_method("queue_bake_item") and not st_iid.is_empty() and not st_var.is_empty() and st_var != "normal":
			thumb_baker.call("queue_bake_item", st_iid, st_var)
		var s_acres: Array = res.get("touched_acres", [IsleTileMapScript.cell_to_acre(st_cell.x, st_cell.y)]) as Array
		if tile_nav != null:
			tile_nav.patch_acres(s_acres)
		if sea_field != null and (res.has("dirty_acres") or _is_near_coastal_beach(st_cell, 2)):
			sea_field.rebuild(tile_map, tile_nav)
		if terrain_chunks != null and terrain_chunks.has_method("patch_grid_data_halo"):
			terrain_chunks.patch_grid_data_halo(st_cell.x, st_cell.y, 2)
		if world_props != null:
			world_props.set_hidden_edit_prop("")
			var pc_s := get_player_cell()
			world_props.sync_active_props(IsleTileMapScript.cell_to_acre(pc_s.x, pc_s.y), 1, true)
		if ui_root != null and ui_root.is_modal_open("outdoor_decor_ui"):
			if ui_root.outdoor_decor_ui.has_method("notify_outdoor_op_result"):
				ui_root.outdoor_decor_ui.call("notify_outdoor_op_result", "stow", res)
			elif ui_root.outdoor_decor_ui.has_method("notify_operation_committed"):
				ui_root.outdoor_decor_ui.call("notify_operation_committed", "stow", res)
		if ui_root != null:
			ui_root.refresh_all_views()
	else:
		if world_props != null:
			world_props.set_hidden_edit_prop("")
		if ui_root != null:
			if ui_root.is_modal_open("outdoor_decor_ui") and ui_root.outdoor_decor_ui.has_method("notify_outdoor_op_result"):
				ui_root.outdoor_decor_ui.call("notify_outdoor_op_result", "stow", res)
			ValleyPocketUiTheme.play_sfx("deny", self)
			var rsn := String(res.get("reason", ""))
			if rsn == "habitat_not_empty":
				ui_root.show_toast("请先取出生态缸里的生物")
			else:
				ui_root.show_toast("口袋已满" if rsn in ["pocket_full", "pockets_full"] else String(res.get("label", "无法收起")))


func _handle_outdoor_furniture_interact(act: Dictionary) -> void:
	if player_actor == null:
		return
	var k := String(act.get("kind", ""))
	var pid := String(act.get("pid", ""))
	var iid := String(act.get("item_id", ""))
	if k == "plaza_bench_sit":
		if world_props == null:
			return
		var pb_inf: Dictionary = world_props.get_plaza_bench_info()
		if pb_inf.is_empty():
			return
		var pb_hint: Vector3 = act.get("seat_hint", player_actor.current_anchor_pos) as Vector3
		var pb_seat: Dictionary = autonomy.resolve_free_plaza_bench_seat(world_props.catalog, pb_inf, pb_hint, "clover") if autonomy != null else Seating.resolve_block(
			world_props.catalog,
			String(pb_inf.get("block_id", "prop_garden_bench")),
			String(pb_inf.get("uid", "plaza_garden_bench")),
			pb_inf.get("world_pos", Vector3.ZERO) as Vector3,
			float(pb_inf.get("rot_deg", -14.0)),
			pb_hint,
			-1,
			float(pb_inf.get("scale", 1.14))
		)
		if pb_seat.is_empty():
			if ui_root != null:
				ui_root.show_toast("已有伙伴坐着")
			return
		_take_seat(pb_seat, false)
		ValleyPocketUiTheme.play_sfx("confirm", self)
		player_actor.show_pixel_bubble("tea", "", 2.4)
		var pb_uid_s := String(pb_inf.get("uid", "plaza_garden_bench"))
		if autonomy != null and autonomy.has_co_sitter_on_furniture(pb_uid_s, "clover"):
			var p_nm_pb := db.get_npc_name(IsleVillagersScript.MANAGER_ID) if db != null else "搭档"
			_record_partner_life_event(IsleVillagersScript.MANAGER_ID, "sit", "和%s并排坐在长椅上待了会儿" % p_nm_pb, {"seat_pid": pb_uid_s, "co_sit": true}, ["clover", IsleVillagersScript.MANAGER_ID], 90.0)
		return
	if k == "outdoor_sit":
		var placement: Dictionary = _active_outdoor_map().placements.get(pid, {})
		if placement.get("item_id") != iid or not db.item_has_tag(iid, "seat"):
			return
		var hint: Vector3 = act.get("seat_hint", player_actor.current_anchor_pos)
		var free_seat: Dictionary = {}
		var harbor_wire_seat_uid := ""
		if is_multiplayer_active():
			var pl_meta: Dictionary = placement.get("meta", {}) as Dictionary if (placement.get("meta") is Dictionary) else {}
			var is_shared_f := bool(pl_meta.get("harbor_shared_furn", false))
			var f_uid_h := String(pl_meta.get("harbor_furn_uid", pid))
			var cand_seat := Seating.outdoor(db, world_props.catalog, _active_outdoor_map(), placement, hint)
			if not cand_seat.is_empty():
				var chosen_slot := int(cand_seat.get("slot_idx", 0))
				var prefix_s := ("furn:%s:" % f_uid_h) if is_shared_f else ("hb:%s:" % pid)
				if harbor_peers != null and harbor_peers.is_seat_occupied_by_peer("%s%d" % [prefix_s, chosen_slot]):
					var alt_found := false
					var center_h := _placement_center_world(_active_outdoor_map(), placement)
					for alt_slot in range(3):
						if alt_slot == chosen_slot or harbor_peers.is_seat_occupied_by_peer("%s%d" % [prefix_s, alt_slot]):
							continue
						var alt_s := Seating.resolve(db, world_props.catalog, iid, pid, center_h, float(placement.get("rot", 0)), hint, alt_slot, 1.18)
						if not alt_s.is_empty() and int(alt_s.get("slot_idx", alt_slot)) == alt_slot:
							cand_seat = alt_s
							chosen_slot = alt_slot
							alt_found = true
							break
					if not alt_found:
						if ui_root != null:
							ui_root.show_toast("这个座位已经有人坐着啦")
						return
				free_seat = cand_seat
				harbor_wire_seat_uid = "%s%d" % [prefix_s, chosen_slot]
		else:
			free_seat = autonomy.resolve_free_outdoor_seat(db, world_props.catalog, _active_outdoor_map(), placement, hint, "clover") if autonomy != null else Seating.outdoor(db, world_props.catalog, _active_outdoor_map(), placement, hint)
		if free_seat.is_empty():
			if ui_root != null:
				ui_root.show_toast("已有伙伴坐着")
			return
		var harbor_sit_sync := is_multiplayer_active() and not harbor_wire_seat_uid.is_empty()
		if harbor_sit_sync:
			_harbor_suppress_held_sync = true
		_take_seat(free_seat, false)
		if harbor_sit_sync:
			_harbor_suppress_held_sync = false
			_harbor_active_seat_uid = harbor_wire_seat_uid
			var prop_now := String(player_actor.equipped_prop_id)
			var umb_now := "umbrella" if prop_now == "umbrella" else ""
			var tool_now := "" if prop_now == "umbrella" else prop_now
			_harbor_last_sync_umbrella = umb_now
			_harbor_last_sync_tool = tool_now
			_sync_harbor_local_move(free_seat.get("anchor_pos", player_actor.current_anchor_pos) as Vector3, false)
			var sent_seat := false
			if harbor_net != null:
				sent_seat = harbor_net.send_state({"seat_uid": _harbor_active_seat_uid, "umbrella_id": umb_now, "held_tool": tool_now})
			_harbor_seat_pending_ack = sent_seat
		ValleyPocketUiTheme.play_sfx("confirm", self)
		player_actor.show_pixel_bubble("tea", "", 2.4)
		if not is_on_harbor() and autonomy != null and autonomy.has_co_sitter_on_furniture(pid, "clover"):
			var p_nm_os := db.get_npc_name(IsleVillagersScript.MANAGER_ID) if db != null else "搭档"
			var s_nm_os := db.get_item_name(iid) if db != null else "椅子"
			_record_partner_life_event(IsleVillagersScript.MANAGER_ID, "sit", "和%s并排坐在%s上待了会儿" % [p_nm_os, s_nm_os], {"seat_pid": pid, "co_sit": true}, ["clover", IsleVillagersScript.MANAGER_ID], 90.0)
	elif k == "outdoor_toggle_light":
		var now_off := not _outdoor_light_off_pids.has(pid)
		if now_off:
			_outdoor_light_off_pids[pid] = true
		else:
			_outdoor_light_off_pids.erase(pid)
		var l_wp := act.get("face_pos", Vector3.ZERO) as Vector3
		if world_props != null and world_props._prop_nodes.has(pid):
			var pnode := world_props._prop_nodes[pid] as Node3D
			if pnode != null and is_instance_valid(pnode):
				l_wp = pnode.global_position
				for ch in pnode.find_children("*", "Light3D", true, false):
					(ch as Light3D).visible = not now_off
		play_actor_interaction(player_actor, "interact_touch", l_wp)
		_play_world_foley("lamp_off" if now_off else "lamp_on")
		if world_props != null and world_props.is_inside_tree() and world_props.has_method("sync_outdoor_light_budget"):
			_last_atmos_sig = ""
			_sync_isle_atmosphere(true)
	elif k == "outdoor_music":
		var m_wp := (world_props._prop_nodes[pid] as Node3D).global_position if (world_props != null and world_props._prop_nodes.has(pid) and is_instance_valid(world_props._prop_nodes[pid])) else (act.get("face_pos", Vector3.ZERO) as Vector3)
		play_actor_interaction(player_actor, "interact_touch", m_wp)
		var o_timbre := iid if not _is_jukebox_item(iid) else ("gramophone" if "record" in iid else "radio")
		var o_ctx: Node = game if (game != null and game.is_inside_tree()) else self
		if o_ctx.is_inside_tree():
			ValleyToyboxSfxScript.play_instrument_note(o_timbre, o_ctx)
		player_actor.show_pixel_bubble("music", "", 2.2)
	elif k == "outdoor_pulse_gyroid":
		var g_wp := (world_props._prop_nodes[pid] as Node3D).global_position if (world_props != null and world_props._prop_nodes.has(pid) and is_instance_valid(world_props._prop_nodes[pid])) else (act.get("face_pos", Vector3.ZERO) as Vector3)
		play_actor_interaction(player_actor, "interact_touch", g_wp)
		if world_props != null and world_props._prop_nodes.has(pid):
			IsleWorldPropsScript.pulse_gyroid_node(world_props._prop_nodes[pid] as Node3D, randi() % 8)
		var ctx: Node = game if (game != null and game.is_inside_tree()) else self
		if gyroids != null and db != null:
			gyroids.evaluate_music_step(randi() % 16, {"root_hz": 261.63}, [{"uid": pid, "id": iid}], db, ctx)
		player_actor.show_pixel_bubble("music", "", 1.8)


var _saved_capture_bubble_vis: Dictionary = {}
var _world_bubbles_suppressed: bool = false


func _set_world_bubbles_suppressed(suppressed: bool) -> void:
	if suppressed == _world_bubbles_suppressed:
		return
	_world_bubbles_suppressed = suppressed
	if ui_root != null and ui_root.get("world_bubble_overlay") != null:
		ui_root.get("world_bubble_overlay").set("suppressed_for_capture", suppressed)
	if world_props != null and world_props.has_method("set_harbor_cafe_plaque_suppressed_for_capture"):
		world_props.call("set_harbor_cafe_plaque_suppressed_for_capture", suppressed)
	if suppressed:
		_saved_capture_bubble_vis.clear()
		var actors: Array = []
		if player_actor != null and is_instance_valid(player_actor):
			actors.append(player_actor)
		if world_props != null:
			for na in world_props._npc_actors.values():
				if na != null and is_instance_valid(na):
					actors.append(na)
		if interior_stage != null:
			for ina in interior_stage._indoor_npc_actors.values():
				if ina != null and is_instance_valid(ina):
					actors.append(ina)
		if _harbor_peers != null:
			for hpa in harbor_peers.get_all_peer_actors():
				if hpa != null and is_instance_valid(hpa):
					actors.append(hpa)
		for a in actors:
			var va := a as ValleyResidentActor
			if va != null and va.bubble_mi != null and va.bubble_mi.visible:
				_saved_capture_bubble_vis[va.get_instance_id()] = va
				va.bubble_mi.visible = false
	else:
		for va_v in _saved_capture_bubble_vis.values():
			var va := va_v as ValleyResidentActor
			if va != null and is_instance_valid(va) and va.bubble_mi != null and not va.active_bubble_info.is_empty():
				va.bubble_mi.visible = true
		_saved_capture_bubble_vis.clear()


func _on_gateway_credential_changed(resident_id: String) -> void:
	if session == null or session.read_only or session.commit_unknown_locked:
		return
	session.commit_op("player", "gateway_credential_change", func() -> Dictionary:
		return {"ok": true, "resident_id": resident_id}
	)


static func _is_truthy_web_flag(val: Variant) -> bool:
	if val is bool:
		return bool(val)
	if val is int or val is float:
		return int(val) == 1
	if val is String:
		return String(val).strip_edges().to_lower() in ["1", "true", "yes", "on"]
	return false


static func _is_falsy_web_flag(val: Variant) -> bool:
	if val is bool:
		return not bool(val)
	if val is int or val is float:
		return int(val) == 0
	if val is String:
		return String(val).strip_edges().to_lower() in ["0", "false", "no", "off"]
	return false


static func read_web_free_wardrobe_override(web_override: Dictionary = {}) -> int:
	## Tri-state Web free-wardrobe resolver: 1 = enabled, 0 = explicitly disabled by URL ?free_wardrobe=0/false, -1 = unset.
	if not web_override.is_empty():
		if web_override.has("search"):
			var qp = _harbor_net_script()._parse_query_params(String(web_override.get("search", "")))
			if qp.has("free_wardrobe"):
				var qv: Variant = qp.get("free_wardrobe", "")
				if _is_truthy_web_flag(qv):
					return 1
				if _is_falsy_web_flag(qv):
					return 0
		if web_override.get("query_params") is Dictionary:
			var qpd := web_override["query_params"] as Dictionary
			if qpd.has("free_wardrobe"):
				var qdv: Variant = qpd.get("free_wardrobe", "")
				if _is_truthy_web_flag(qdv):
					return 1
				if _is_falsy_web_flag(qdv):
					return 0
		var cfg_v: Variant = web_override.get("maivalley_config", web_override.get("config", null))
		if cfg_v is Dictionary:
			var cfg_d := cfg_v as Dictionary
			if _is_truthy_web_flag(cfg_d.get("freeWardrobe", cfg_d.get("free_wardrobe", false))):
				return 1
		if _is_truthy_web_flag(web_override.get("freeWardrobe", web_override.get("free_wardrobe", false))):
			return 1
		return -1
	if not OS.has_feature("web"):
		return -1
	var raw_res: Variant = JavaScriptBridge.eval("""
		(function(){
			try {
				var sp = new URLSearchParams((window.location && window.location.search) ? window.location.search : '');
				if (sp.has('free_wardrobe')) {
					var q = String(sp.get('free_wardrobe') || '').trim().toLowerCase();
					if (q === '1' || q === 'true' || q === 'yes' || q === 'on') return '1';
					if (q === '0' || q === 'false' || q === 'no' || q === 'off') return '0';
				}
				var cfg = (window.MAIVALLEY_CONFIG && typeof window.MAIVALLEY_CONFIG === 'object') ? window.MAIVALLEY_CONFIG : {};
				var c = cfg.freeWardrobe !== undefined ? cfg.freeWardrobe : cfg.free_wardrobe;
				if (c === true || c === 1 || String(c || '').trim().toLowerCase() === 'true' || String(c || '').trim().toLowerCase() === '1') return '1';
				return '-1';
			} catch (_e) {
				return '-1';
			}
		})();
	""", true)
	var s := String(raw_res).strip_edges().to_lower()
	if s == "1" or s == "true":
		return 1
	if s == "0" or s == "false":
		return 0
	return -1


static func read_web_free_wardrobe_flag(web_override: Dictionary = {}) -> bool:
	return read_web_free_wardrobe_override(web_override) == 1


func _resolve_initial_free_wardrobe(extra_args: PackedStringArray = PackedStringArray()) -> bool:
	var enabled := false
	if FileAccess.file_exists("user://audio_settings.json"):
		var raw_s := FileAccess.get_file_as_string("user://audio_settings.json")
		if not raw_s.is_empty():
			var parsed: Variant = JSON.parse_string(raw_s)
			if parsed is Dictionary:
				enabled = bool((parsed as Dictionary).get("dev_free_wardrobe", false))
	var sources: Array[PackedStringArray] = [
		extra_args,
		OS.get_cmdline_user_args(),
		OS.get_cmdline_args(),
	]
	for src in sources:
		for raw_a in src:
			var a := String(raw_a).strip_edges()
			if a == "--free-wardrobe" or a == "--dev-mode":
				return true
	var env_v := OS.get_environment("MAIVALLEY_FREE_WARDROBE").strip_edges().to_lower()
	if env_v in ["1", "true"]:
		return true
	var web_ov := read_web_free_wardrobe_override(web_config_override)
	if web_ov == 1:
		return true
	if web_ov == 0:
		return false
	return enabled


func _persist_free_wardrobe_setting(enabled: bool) -> void:
	var payload: Dictionary = {}
	if FileAccess.file_exists("user://audio_settings.json"):
		var raw_s := FileAccess.get_file_as_string("user://audio_settings.json")
		if not raw_s.is_empty():
			var parsed: Variant = JSON.parse_string(raw_s)
			if parsed is Dictionary:
				payload = (parsed as Dictionary).duplicate(true)
	payload["dev_free_wardrobe"] = enabled
	var fa := FileAccess.open("user://audio_settings.json", FileAccess.WRITE)
	if fa != null:
		fa.store_string(JSON.stringify(payload, "\t"))
		fa.close()
		IsleSaveScript.sync_web_idbfs("audio_settings")


func is_free_wardrobe_enabled() -> bool:
	return _dev_free_wardrobe


func set_free_wardrobe_enabled(enabled: bool, persist: bool = true) -> void:
	_dev_free_wardrobe = enabled
	if persist:
		_persist_free_wardrobe_setting(enabled)
	if ui_root != null:
		ui_root.set_free_wardrobe_enabled(enabled, persist)


func _on_settings_quality_changed(mode_id: String) -> void:
	if game != null and game.has_method("set_performance_tier"):
		game.call("set_performance_tier", mode_id)


func _is_near_coastal_beach(center_c: Vector2i, radius: int = 2) -> bool:
	if tile_map == null:
		return false
	for zz in range(center_c.y - radius, center_c.y + radius + 1):
		for xx in range(center_c.x - radius, center_c.x + radius + 1):
			if tile_map.in_bounds(xx, zz):
				var g := tile_map.get_ground(xx, zz)
				if g == IsleTileMapScript.Ground.BEACH or g == IsleTileMapScript.Ground.SEA:
					return true
	return false


# ==============================================================================
# Singleplayer Wave-2 Wiring: G1 Dining/Show-and-Tell/Occupied Protection,
# G3 Gyroid Tuning/4-Mode MIDI/Custom Desktop .mid/Pentatonic Bar,
# G4 Polaroid & Keepsake Frames, G5 Habitats, G7 Tour Rack/Crate/Creel,
# G10 Exhibition Plinths & Plaza Easel, G11 Cabin Themes & Room Drafts
# ==============================================================================

func _collect_occupied_indoor_uids(room_id: String) -> Array[String]:
	var out: Array[String] = []
	if _indoor_seated and _indoor_seat_room == room_id and not _indoor_seat_uid.is_empty():
		out.append(_indoor_seat_uid)
	if player_actor != null and is_instance_valid(player_actor):
		var psock := String(player_actor.occupied_socket_uid)
		if not psock.is_empty():
			var puid := psock.get_slice(":", 0)
			if not puid.is_empty() and not out.has(puid):
				out.append(puid)
	if villagers != null and villagers.life != null:
		var bed_v: Variant = villagers.life.get("bed")
		var buid := String((bed_v as Dictionary).get("uid", "")) if bed_v is Dictionary else ""
		var life_mode_v: Variant = villagers.life.get("mode")
		if not buid.is_empty() and str(life_mode_v) != "awake" and not out.has(buid):
			out.append(buid)
	if is_interior_active() and interior_stage.room_id == room_id:
		for n_v in interior_stage._indoor_npc_actors.values():
			if n_v is ValleyResidentActor and is_instance_valid(n_v):
				var nsock := String((n_v as ValleyResidentActor).occupied_socket_uid)
				if not nsock.is_empty():
					var nuid := nsock.get_slice(":", 0)
					if not nuid.is_empty() and not out.has(nuid):
						out.append(nuid)
	if companion_moment != null and companion_moment.has_active_dining():
		var ad := companion_moment.get_active_dining()
		if String(ad.get("source_kind", "")) == "table" and String(ad.get("room_id", "")) == room_id:
			var duid := String(ad.get("dish_uid", ""))
			if not duid.is_empty() and not out.has(duid):
				out.append(duid)
	if is_home_multiplayer():
		var rzone := "home:" + room_id
		if harbor_peers != null:
			for peer in harbor_peers._peers.values():
				if String(peer.get("zone", "")) != rzone:
					continue
				var su := String(peer.get("seat_uid", ""))
				if su.begins_with(rzone + ":"):
					var p_fuid := su.trim_prefix(rzone + ":").get_slice(":", 0)
					if not p_fuid.is_empty() and not out.has(p_fuid):
						out.append(p_fuid)
		for td_v in _harbor_tables_by_id.values():
			if td_v is Dictionary and String((td_v as Dictionary).get("zone", rzone)) == rzone:
				var tfu := String((td_v as Dictionary).get("furn_uid", ""))
				if not tfu.is_empty() and not out.has(tfu):
					out.append(tfu)
		if home_visit != null:
			var z_arr: Variant = home_visit.active_tables_by_zone.get(rzone, [])
			if z_arr is Array:
				for tu in (z_arr as Array):
					var tus := String(tu)
					if not tus.is_empty() and not out.has(tus):
						out.append(tus)
	return out


func _sync_runtime_occupied_uids_for_room(room_id: String) -> Array[String]:
	var occ := _collect_occupied_indoor_uids(room_id)
	if home != null and home.has_method("clear_runtime_occupied_uids"):
		home.call("clear_runtime_occupied_uids", room_id)
		for uid in occ:
			home.call("set_runtime_occupied_uid", room_id, uid, true)
	return occ


func _sync_all_home_runtime_occupied_uids() -> void:
	if home == null:
		return
	for rid_v in home.rooms.keys():
		_sync_runtime_occupied_uids_for_room(String(rid_v))


func _find_first_pocket_dish_slot() -> int:
	if pockets == null or db == null:
		return -1
	for i in range(pockets.capacity):
		var sd := pockets.get_slot(i)
		if not sd.is_empty() and IsleFoodEcologyScript.is_dish_item(String(sd.get("id", "")), db):
			return i
	return -1


func _should_walk_before_context_pill(payload: Dictionary) -> bool:
	if player_controller == null or player_actor == null:
		return false
	if bool(payload.get("immediate", false)) or not payload.has("stand_pos"):
		return false
	var sp: Vector3 = payload.get("stand_pos", player_actor.current_anchor_pos) as Vector3
	if not sp.is_finite():
		return false
	return Vector2(sp.x - player_actor.current_anchor_pos.x, sp.z - player_actor.current_anchor_pos.z).length() > 2.3


func _on_companion_moment_action_requested(action_id: String, payload: Dictionary) -> void:
	if action_id == "help_place" and ui_root != null:
		var site_s := String(payload.get("site_id", "outdoors"))
		var s_idx := int(payload.get("slot_idx", -1))
		var iid := String(payload.get("item_id", ""))
		if site_s == "home:player" and is_interior_active():
			ui_root.open_decor_mode()
		elif s_idx >= 0 and not iid.is_empty() and (not is_interior_active()) and not is_away_from_main_island():
			var sd: Dictionary = pockets.get_slot(s_idx) if pockets != null else {}
			ui_root.open_outdoor_decor_place(s_idx, iid, String(sd.get("variant", "")))


func serve_dish_on_home_table_op(room_id: String, dish_uid: String, cooked_by: String = "clover") -> Dictionary:
	if companion_moment == null:
		return {"ok": false, "reason": "missing_companion_moment"}
	var res := companion_moment.serve_dish_on_home_table(self, room_id, dish_uid, cooked_by)
	if bool(res.get("ok", false)):
		ValleyPocketUiTheme.play_sfx("confirm", self)
		if is_interior_active():
			interior_stage.reconcile(false)
		if ui_root != null:
			ui_root.show_toast("热菜已端上桌，可随时品尝或邀搭档共餐")
			ui_root.refresh_all_views()
	return res


func serve_dish_to_picnic_basket_op(basket_pid: String, slot_idx: int = -1, cooked_by: String = "clover") -> Dictionary:
	if companion_moment == null:
		return {"ok": false, "reason": "missing_companion_moment"}
	var use_slot := slot_idx if slot_idx >= 0 else _find_first_pocket_dish_slot()
	if use_slot < 0:
		if ui_root != null:
			ui_root.show_toast("口袋里还没有可以摆盘的料理哦")
		return {"ok": false, "reason": "no_dish_in_pocket"}
	var res := companion_moment.serve_dish_to_picnic_basket(self, basket_pid, use_slot, cooked_by)
	if bool(res.get("ok", false)):
		ValleyPocketUiTheme.play_sfx("confirm", self)
		if world_props != null and player_actor != null:
			var pc := get_player_cell()
			world_props.sync_active_props(IsleTileMapScript.cell_to_acre(pc.x, pc.y), 1, true)
		if ui_root != null:
			ui_root.show_toast("已将料理摆上户外野餐篮")
			ui_root.refresh_all_views()
	return res


func invite_partner_to_dine_op(dining_info: Dictionary = {}) -> Dictionary:
	if companion_moment == null:
		return {"ok": false, "reason": "missing_companion_moment"}
	var res := companion_moment.invite_partner_to_dine(self, dining_info)
	if bool(res.get("ok", false)):
		if bool(res.get("accepted", false)):
			ValleyPocketUiTheme.play_sfx("confirm", self)
			complete_shared_meal_op(true)
		elif bool(res.get("pending", false)):
			ValleyPocketUiTheme.play_sfx("confirm", self)
			if ui_root != null:
				ui_root.show_toast("已向搭档发出共餐邀请")
		else:
			if ui_root != null:
				ui_root.show_toast("搭档正在值守中，先留一份热菜给她吧")
	return res


func taste_served_dish_op(target_info: Dictionary, eater_cid: String = "clover") -> Dictionary:
	if companion_moment == null:
		return {"ok": false, "reason": "missing_companion_moment"}
	var res := companion_moment.taste_served_dish(self, target_info, eater_cid)
	if bool(res.get("ok", false)):
		if nook_miles != null and session != null and not session.read_only and not session.commit_unknown_locked:
			session.commit_op("system", "record_shared_meal_stat", func() -> Dictionary:
				nook_miles.record_stat("shared_meals", 1)
				nook_miles.record_stat("living_habitat_moments", 1)
				return {"ok": true}
			, "", {}, true)
		if fishing != null and food_ecology != null:
			var b_sec := food_ecology.get_fishing_bite_bonus_sec()
			fishing.set_breezy_pace(food_ecology.get_buff_resonance() == "breezy_pace")
			if b_sec > 0.0:
				fishing.set_bite_bonus_sec(b_sec)
		if player_actor != null:
			play_actor_interaction(player_actor, "eat_item", Vector3.ZERO, String(res.get("item_id", "")), "", "eat")
		ValleyPocketUiTheme.play_sfx("confirm", self)
		if is_interior_active():
			interior_stage.reconcile(false)
		elif world_props != null and player_actor != null:
			var pc := get_player_cell()
			world_props.sync_active_props(IsleTileMapScript.cell_to_acre(pc.x, pc.y), 1, true)
		if ui_root != null:
			ui_root.refresh_all_views()
	return res


func complete_shared_meal_op(partner_joined: bool = true) -> Dictionary:
	if companion_moment == null:
		return {"ok": false, "reason": "missing_companion_moment"}
	var res := companion_moment.complete_shared_meal(self, partner_joined)
	if bool(res.get("ok", false)):
		if nook_miles != null and session != null and not session.read_only and not session.commit_unknown_locked:
			session.commit_op("system", "record_shared_meal_stat", func() -> Dictionary:
				nook_miles.record_stat("shared_meals", 1)
				nook_miles.record_stat("living_habitat_moments", 1)
				return {"ok": true}
			, "", {}, true)
		if fishing != null and food_ecology != null:
			var b_sec := food_ecology.get_fishing_bite_bonus_sec()
			fishing.set_breezy_pace(food_ecology.get_buff_resonance() == "breezy_pace")
			if b_sec > 0.0:
				fishing.set_bite_bonus_sec(b_sec)
		ValleyPocketUiTheme.play_sfx("success", self)
		if is_interior_active():
			interior_stage.reconcile(false)
		elif world_props != null and player_actor != null:
			var pc := get_player_cell()
			world_props.sync_active_props(IsleTileMapScript.cell_to_acre(pc.x, pc.y), 1, true)
		if ui_root != null:
			ui_root.refresh_all_views()
	return res


func _on_context_dining_action(action_id: String, payload: Dictionary) -> void:
	if _should_walk_before_context_pill(payload):
		var walk_act := payload.duplicate(true)
		walk_act["immediate"] = false
		_dispatch_rimworld_action(walk_act)
		return
	match action_id:
		"taste_dish":
			taste_served_dish_op(payload, "clover")
		"invite_partner_dine":
			invite_partner_to_dine_op(payload)
		"inspect", "help_place", "mark_keepsake", "invite_partner":
			if companion_moment != null:
				var m_res := companion_moment.perform_moment_action(self, action_id)
				if bool(m_res.get("ok", false)) and action_id == "mark_keepsake" and ui_root != null:
					ui_root.show_toast("已标记为珍藏纪念品")
					ui_root.refresh_all_views()


# --- G3 Music, Gyroid 2-Tap Tuning, 4-Mode MIDI, Desktop Custom .mid & Pentatonic Bar ---

func tune_gyroid_op(payload: Dictionary, field: String = "auto") -> Dictionary:
	if gyroids == null or session == null:
		return {"ok": false, "reason": "missing_dep"}
	var scope := String(payload.get("scope", "indoor" if (is_interior_active()) else "outdoor"))
	var target_uid := String(payload.get("uid", ""))
	var target_pid := String(payload.get("pid", ""))
	var rid := String(payload.get("room_id", interior_stage.room_id if interior_stage != null else "main"))
	var res := session.commit_op("player", "tune_gyroid", func() -> Dictionary:
		if scope == "indoor":
			if home == null or not home.rooms.has(rid):
				return {"ok": false, "reason": "unknown_room"}
			var rdict: Dictionary = home.rooms[rid] as Dictionary
			var items_arr: Array = rdict.get("items", []) as Array
			for i in range(items_arr.size()):
				var it: Dictionary = (items_arr[i] as Dictionary).duplicate(true)
				if String(it.get("uid", "")) == target_uid:
					var md: Dictionary = (it.get("meta", {}) as Dictionary).duplicate(true) if (it.get("meta") is Dictionary) else {}
					gyroids.cycle_gyroid_tuning(md, field)
					it["meta"] = md
					items_arr[i] = it
					rdict["items"] = items_arr
					home.rooms[rid] = rdict
					if nook_miles != null:
						nook_miles.record_stat("acoustic_jams", 1)
					return {"ok": true, "scope": "indoor", "uid": target_uid, "item_id": String(it.get("id", "")), "meta": md}
			return {"ok": false, "reason": "uid_not_found"}
		if tile_map == null or tile_map.write_fence or not tile_map.placements.has(target_pid):
			return {"ok": false, "reason": "pid_not_found"}
		var pd: Dictionary = (tile_map.placements[target_pid] as Dictionary).duplicate(true)
		var pmd: Dictionary = (pd.get("meta", {}) as Dictionary).duplicate(true) if (pd.get("meta") is Dictionary) else {}
		gyroids.cycle_gyroid_tuning(pmd, field)
		pd["meta"] = pmd
		tile_map.placements[target_pid] = pd
		if nook_miles != null:
			nook_miles.record_stat("acoustic_jams", 1)
		return {"ok": true, "scope": "outdoor", "pid": target_pid, "item_id": String(pd.get("item_id", "")), "meta": pmd}
	, "", {}, true)
	if bool(res.get("ok", false)):
		var ctx: Node = game if (game != null and game.is_inside_tree()) else self
		var res_md: Dictionary = res.get("meta", {}) as Dictionary
		var res_iid := String(res.get("item_id", ""))
		if scope == "indoor" and is_interior_active():
			var gent = interior_stage.get_furniture_entry(target_uid)
			play_actor_interaction(player_actor, "interact_touch", gent.get("world_pos", Vector3.ZERO) as Vector3)
			IsleWorldPropsScript.pulse_gyroid_node(interior_stage.get_furniture_node(target_uid), 0)
		elif world_props != null and world_props._prop_nodes.has(target_pid):
			var gnode := world_props._prop_nodes[target_pid] as Node3D
			if gnode != null and is_instance_valid(gnode):
				play_actor_interaction(player_actor, "interact_touch", gnode.global_position)
				IsleWorldPropsScript.pulse_gyroid_node(gnode, 0)
		if not bool(res_md.get("muted", false)) and db != null:
			gyroids.evaluate_music_step(0, {"root_hz": 261.63}, [{"uid": target_uid if scope == "indoor" else target_pid, "id": res_iid, "meta": res_md}], db, ctx)
		ValleyPocketUiTheme.play_sfx("confirm", self)
		if ui_root != null:
			ui_root.refresh_all_views()
	return res


func cycle_jukebox_arrangement_mode_op(step: int = 1) -> Dictionary:
	if concert == null or session == null:
		return {"ok": false, "reason": "missing_dep"}
	var res := session.commit_op("player", "cycle_jukebox_arrangement", func() -> Dictionary:
		return concert.cycle_active_arrangement_mode(step)
	, "", {}, true)
	if bool(res.get("ok", false)):
		var mode_s := String(res.get("mode", "chamber_original"))
		if _indoor_jukebox_midi != null and is_instance_valid(_indoor_jukebox_midi) and _indoor_jukebox_midi.is_playing:
			_indoor_jukebox_midi.set_arrangement_mode(mode_s)
			_indoor_jukebox_mode = mode_s
		ValleyPocketUiTheme.play_sfx("confirm", self)
		if ui_root != null:
			ui_root.show_toast("编曲切换为：%s" % String(res.get("label", mode_s)))
			ui_root.refresh_all_views()
	return res


func set_custom_midi_runtime_op(path_or_name: String) -> Dictionary:
	## Pure runtime custom Desktop .mid playback (0 save writes; NEVER touches active_indoor_song_id!).
	if concert == null:
		return {"ok": false, "reason": "missing_concert"}
	if not ValleyMidiSequencerScript.is_custom_midi_supported():
		if ui_root != null:
			ui_root.show_toast("自选乐谱仅支持桌面版使用")
		return {"ok": false, "reason": "desktop_only"}
	var res := concert.set_active_custom_midi(path_or_name)
	if bool(res.get("ok", false)):
		_stop_indoor_jukebox_midi()
		_indoor_jukebox_step = 0
		_indoor_jukebox_acc = 0.0
		ValleyPocketUiTheme.play_sfx("success", self)
		if ui_root != null:
			var ttl := String(res.get("title", "")).strip_edges()
			ui_root.show_toast("开始播放自选乐谱：%s" % (ttl if not ttl.is_empty() else path_or_name.get_file()))
	elif ui_root != null:
		ui_root.show_toast("未能加载该乐谱文件（仅支持 512KB 以内的标准 MIDI）")
	return res


func clear_custom_midi_runtime_op() -> Dictionary:
	if concert == null:
		return {"ok": false, "reason": "missing_concert"}
	concert.clear_active_custom_midi()
	_stop_indoor_jukebox_midi()
	ValleyPocketUiTheme.play_sfx("confirm", self)
	if ui_root != null:
		ui_root.show_toast("已切回内置黑胶曲目")
	return {"ok": true}


func _open_custom_midi_picker(_payload: Dictionary = {}) -> void:
	if concert == null or ui_root == null:
		return
	if not ValleyMidiSequencerScript.is_custom_midi_supported():
		ui_root.show_toast("自选乐谱仅支持桌面版使用")
		return
	var listed := concert.list_user_custom_midis()
	if not listed.is_empty():
		var choices: Array = []
		for mv in listed:
			var pth := String(mv.get("path", ""))
			var nm := String(mv.get("title", pth.get_file()))
			choices.append({"id": "mid:" + pth, "label": "♪ " + nm})
		if DisplayServer.get_name() != "headless":
			choices.append({"id": "browse_file", "label": "从本地文件选择..."})
		ui_root.open_dialogue([{
			"speaker_id": "",
			"speaker_name": "自选乐谱",
			"text": "选择一首本地 MIDI 乐谱进行即时编曲演奏：",
			"choices": choices,
		}], func(cid: String) -> void:
			if cid.begins_with("mid:"):
				set_custom_midi_runtime_op(cid.substr(4))
			elif cid == "browse_file":
				_open_desktop_midi_file_dialog()
		)
		return
	if DisplayServer.get_name() != "headless":
		_open_desktop_midi_file_dialog()
	else:
		ui_root.show_toast("暂无可用自选乐谱文件")


func _open_desktop_midi_file_dialog() -> void:
	if not ValleyMidiSequencerScript.is_custom_midi_supported() or DisplayServer.get_name() == "headless":
		return
	if _active_midi_dialog != null and is_instance_valid(_active_midi_dialog):
		_active_midi_dialog.queue_free()
	var dlg := FileDialog.new()
	dlg.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	dlg.access = FileDialog.ACCESS_FILESYSTEM
	dlg.use_native_dialog = true
	dlg.title = "选择本地 MIDI 乐谱"
	dlg.filters = PackedStringArray(["*.mid, *.midi ; MIDI 乐谱文件"])
	dlg.file_selected.connect(func(sel_path: String) -> void:
		set_custom_midi_runtime_op(sel_path)
		if is_instance_valid(dlg):
			dlg.queue_free()
		if _active_midi_dialog == dlg:
			_active_midi_dialog = null
	)
	dlg.canceled.connect(func() -> void:
		if is_instance_valid(dlg):
			dlg.queue_free()
		if _active_midi_dialog == dlg:
			_active_midi_dialog = null
	)
	_active_midi_dialog = dlg
	add_child(dlg)
	dlg.popup_centered_ratio(0.6)


func _on_context_custom_midi_pick_requested(payload: Dictionary) -> void:
	_open_custom_midi_picker(payload)


func _on_context_music_action(action_id: String, payload: Dictionary) -> void:
	if action_id == "jukebox_pick_custom_midi":
		return
	if _should_walk_before_context_pill(payload):
		var walk_act := payload.duplicate(true)
		walk_act["immediate"] = false
		_dispatch_rimworld_action(walk_act)
		return
	match action_id:
		"gyroid_cycle_pattern":
			tune_gyroid_op(payload, "pattern")
		"gyroid_cycle_pitch":
			tune_gyroid_op(payload, "pitch")
		"gyroid_toggle_mute":
			tune_gyroid_op(payload, "mute")
		"jukebox_cycle_mode":
			cycle_jukebox_arrangement_mode_op(1)
		"jukebox_clear_custom_midi":
			clear_custom_midi_runtime_op()
		"jukebox_toggle_play":
			var scope_m := String(payload.get("scope", "indoor"))
			if scope_m == "outdoor":
				var opid := String(payload.get("pid", ""))
				if _outdoor_inactive_music_pids.has(opid):
					_outdoor_inactive_music_pids.erase(opid)
					if ui_root != null:
						ui_root.show_toast("户外唱片机已开始播放，附近 10 米陶俑将合奏呼应")
				else:
					_outdoor_inactive_music_pids[opid] = true
					if ui_root != null:
						ui_root.show_toast("已暂停户外唱片机")
				ValleyPocketUiTheme.play_sfx("confirm", self)
			elif concert != null:
				var has_any: bool = (not concert.active_indoor_song_id.is_empty()) or (not String(concert.get("active_custom_midi_path")).is_empty())
				if has_any:
					concert.clear_active_custom_midi()
					play_jukebox_song_op("")
				elif not _open_home_jukebox_picker(String(payload.get("item_id", "camp_radio"))):
					if not concert.jukebox_tracks.is_empty():
						play_jukebox_song_op(String(concert.jukebox_tracks[0]))
		"instrument_play", "instrument_jam_sync":
			if ui_root != null:
				var iid := String(payload.get("item_id", "piano"))
				var lbl := String(payload.get("label", db.get_item_name(iid) if db != null else ""))
				var apos: Vector3 = payload.get("world_pos", player_actor.current_anchor_pos if player_actor != null else Vector3.INF) as Vector3
				var root_hz := _indoor_jukebox_midi.get_current_root_hz() if (_indoor_jukebox_midi != null and is_instance_valid(_indoor_jukebox_midi) and _indoor_jukebox_midi.is_playing) else 261.63
				ui_root.open_pentatonic_bar(iid, apos, lbl, root_hz, _indoor_jukebox_midi)
				if player_actor != null:
					player_actor.show_pixel_bubble("music", "", 2.4)


func _on_pentatonic_note_played(_hz: float, actor_pos: Vector3) -> void:
	var note_pos := actor_pos if actor_pos.is_finite() else (player_actor.current_anchor_pos if player_actor != null else Vector3.ZERO)
	if player_actor != null and is_instance_valid(player_actor):
		player_actor.show_pixel_bubble("music", "", 1.8)
	var accompanied := false
	if duo_micro_events != null:
		var n_res := duo_micro_events.notify_instrument_note(self, note_pos)
		accompanied = bool(n_res.get("ok", false))
	# Direct off-duty Partner hum_sway accompaniment <= 8m even if duo_micro_events is cooling down
	if not accompanied and autonomy != null and autonomy.get_owner(IsleVillagersScript.MANAGER_ID) == "autonomy":
		var inside_now := is_interior_active()
		var hr_now := int(clock.get_datetime().get("hour", 12)) if clock != null else 12
		if inside_now or not IsleVillagerAutonomyScript.is_partner_work_hours(hr_now):
			var partner_act: Variant = null
			if inside_now and interior_stage._indoor_npc_actors.has(IsleVillagersScript.MANAGER_ID):
				partner_act = interior_stage._indoor_npc_actors[IsleVillagersScript.MANAGER_ID]
			elif not inside_now and world_props != null:
				partner_act = world_props.get_npc_actor(IsleVillagersScript.MANAGER_ID)
			if partner_act != null and is_instance_valid(partner_act) and bool(partner_act.get("visible")):
				var pp: Vector3 = (partner_act as ValleyResidentActor).current_anchor_pos
				if Vector2(pp.x - note_pos.x, pp.z - note_pos.z).length() <= 8.0:
					(partner_act as ValleyResidentActor).play_tool_action("hum_sway", note_pos)
					(partner_act as ValleyResidentActor).show_pixel_bubble("music", "", 2.2)
	if nook_miles != null and session != null and not session.read_only and not session.commit_unknown_locked and not session.is_ephemeral_scene:
		session.commit_op("system", "record_acoustic_jam_stat", func() -> Dictionary:
			nook_miles.record_stat("acoustic_jams", 1)
			return {"ok": true}
		, "", {}, true)


# --- G4 Polaroid Capture Sidecar & 0G Keepsake Photo Frame ---

func _build_camera_capture_context() -> Dictionary:
	var is_in := is_interior_active()
	var on_hb := is_on_harbor()
	var site_s = interior_stage.site_id if is_in else ("harbor" if on_hb else ("tour" if (mystery_tour != null and mystery_tour.is_active) else "outdoors"))
	var room_s = interior_stage.room_id if is_in else ""
	var w_s := _resolve_live_weather_id()
	var ctx := {
		"site": site_s,
		"room": room_s,
		"weather": w_s,
	}
	if is_multiplayer_active():
		var cam: Camera3D = game.get("pixel_cam") as Camera3D if game != null else null
		var vp_sz := Vector2.ZERO
		if cam != null and cam.get_viewport() != null:
			vp_sz = Vector2(cam.get_viewport().get_visible_rect().size)
		var focus_p: Vector3 = Vector3.INF
		if camera_rig != null and camera_rig.get("locked_target_pos") is Vector3:
			focus_p = camera_rig.locked_target_pos
		elif game != null and game.get("cam_target_pos") is Vector3:
			focus_p = game.get("cam_target_pos") as Vector3
		var residents: Array = []
		if player_actor != null and is_instance_valid(player_actor):
			residents.append({
				"id": "clover",
				"pos": player_actor.current_anchor_pos,
				"visible": player_actor.visible,
			})
		if is_in and _interior_stage != null:
			for nid_in in interior_stage._indoor_npc_actors.keys():
				var ia := interior_stage._indoor_npc_actors[nid_in] as ValleyResidentActor
				if ia != null and is_instance_valid(ia):
					residents.append({"id": String(nid_in), "pos": ia.current_anchor_pos, "visible": ia.visible})
		elif not is_in and world_props != null:
			for nid_out in world_props._npc_actors.keys():
				var oa := world_props._npc_actors[nid_out] as ValleyResidentActor
				if oa != null and is_instance_valid(oa):
					residents.append({"id": String(nid_out), "pos": oa.current_anchor_pos, "visible": oa.visible})
		if _harbor_peers != null:
			for pr in harbor_peers.get_visible_same_zone_peer_records():
				residents.append(pr)
		var nye_ev: Dictionary = harbor_excursion.evaluate_harbor_nye_event() if harbor_excursion != null else {}
		ctx["camera"] = cam
		if vp_sz.x > 1.0 and vp_sz.y > 1.0:
			ctx["viewport_size"] = vp_sz
		ctx["focus_pos"] = focus_p
		ctx["residents"] = residents
		ctx["is_harbor"] = on_hb
		ctx["is_harbor_nye"] = on_hb and bool(nye_ev.get("is_nye", false))
		ctx["max_dist_m"] = 34.0
		ctx["min_norm"] = 0.03
		ctx["max_norm"] = 0.97
	return ctx


func _on_camera_polaroid_captured(photo_info: Dictionary) -> void:
	if is_home_multiplayer():
		home_visit.facts["合影"] = true
		return
	if is_on_harbor() or String(photo_info.get("site", "")) == "harbor":
		_harbor_last_auto_photo_info = photo_info.duplicate(true)
		if harbor_excursion != null:
			harbor_excursion.record_harbor_group_photo(photo_info)
		if bool(photo_info.get("silent_auto", false)) and ui_root != null:
			var tmsg := String(photo_info.get("toast_msg", "")).strip_edges()
			if tmsg.is_empty():
				tmsg = "已自动保存跨年合影" if String(photo_info.get("event_tag", "")) == "nye_harbor_group_photo" else "已保存海港合影"
			ui_root.show_toast(tmsg, 3.0)
		return
	if companion_moment == null:
		return
	companion_moment.record_duo_photo_fact(self, photo_info)
	if bool(photo_info.get("is_duo_shot", false)):
		var trig_p := photo_info.duplicate(true)
		trig_p["record_photo_fact"] = false
		trig_p["is_duo"] = true
		companion_moment.trigger_show_and_tell(self, "duo_polaroid", trig_p)


func _on_photo_frame_requested(frame_item: Dictionary) -> void:
	if session == null or pockets == null or db == null:
		return
	var iid := String(frame_item.get("id", "furn_keepsake_photo_frame")).strip_edges()
	if not (iid in ["furn_keepsake_photo_frame", "furn_keepsake_wall_frame"]):
		iid = "furn_keepsake_photo_frame"
	var raw_meta: Dictionary = (frame_item.get("meta", {}) as Dictionary).duplicate(true) if (frame_item.get("meta") is Dictionary) else {}
	raw_meta["keepsake"] = true
	raw_meta.erase("unsellable")
	var res := session.commit_op("player", "frame_polaroid_photo", func() -> Dictionary:
		if pockets.can_add(iid, 1, "", raw_meta):
			var ar := pockets.add_item(iid, 1, -1, "", raw_meta)
			if bool(ar.get("ok", false)):
				return {"ok": true, "delivered_to": "pockets", "item_id": iid}
		if mailbox != null:
			var cur_dk := clock.get_current_day_key() if clock != null else 0
			mailbox.deliver_letter(
				"拍立得装裱",
				"纪念相框已寄达",
				"你的拍立得照片已装裱成 0 G 纪念相框，因随身口袋已满，已妥善为你放入信箱。",
				cur_dk,
				{"item_id": iid, "qty": 1, "meta": raw_meta}
			)
			return {"ok": true, "delivered_to": "mailbox", "item_id": iid}
		return {"ok": false, "reason": "pocket_full"}
	)
	if bool(res.get("ok", false)):
		ValleyPocketUiTheme.play_sfx("success", self)
		if ui_root != null:
			var dest := String(res.get("delivered_to", "pockets"))
			ui_root.show_toast("已装裱纪念相框并寄至信箱" if dest == "mailbox" else "已装裱纪念相框并放入口袋")
			ui_root.refresh_all_views()
		_sync_world_visual_hooks()
	elif ui_root != null:
		ui_root.show_toast("口袋空间不足，暂时无法装裱")


# --- G5 Living Habitats Context Actions ---

func _find_compatible_pocket_critter_slot(habitat_meta: Dictionary) -> int:
	if pockets == null or db == null:
		return -1
	for i in range(pockets.capacity):
		var sd := pockets.get_slot(i)
		if sd.is_empty():
			continue
		var chk := IsleHabitatsScript.can_add_occupant(habitat_meta, String(sd.get("id", "")), db)
		if bool(chk.get("ok", false)):
			return i
	return -1


func habitat_action_op(action_id: String, payload: Dictionary) -> Dictionary:
	if session == null or db == null:
		return {"ok": false, "reason": "missing_dep"}
	var scope := String(payload.get("scope", "indoor" if (is_interior_active()) else "outdoor"))
	var target_uid := String(payload.get("uid", ""))
	var target_pid := String(payload.get("pid", ""))
	var rid := String(payload.get("room_id", interior_stage.room_id if interior_stage != null else "main"))
	var res := session.commit_op("player", "habitat_%s" % action_id, func() -> Dictionary:
		var item_id := ""
		var md: Dictionary = {}
		var item_idx := -1
		var rdict: Dictionary = {}
		var r_items: Array = []
		var pd: Dictionary = {}
		if scope == "indoor":
			if home == null or not home.rooms.has(rid):
				return {"ok": false, "reason": "unknown_room"}
			rdict = home.rooms[rid] as Dictionary
			r_items = rdict.get("items", []) as Array
			for i in range(r_items.size()):
				var cand := r_items[i] as Dictionary
				if String(cand.get("uid", "")) == target_uid:
					item_idx = i
					item_id = String(cand.get("id", ""))
					md = (cand.get("meta", {}) as Dictionary).duplicate(true) if (cand.get("meta") is Dictionary) else {}
					break
			if item_idx < 0:
				return {"ok": false, "reason": "habitat_not_found"}
		else:
			if tile_map == null or tile_map.write_fence or not tile_map.placements.has(target_pid):
				return {"ok": false, "reason": "habitat_not_found"}
			pd = (tile_map.placements[target_pid] as Dictionary).duplicate(true)
			item_id = String(pd.get("item_id", ""))
			md = (pd.get("meta", {}) as Dictionary).duplicate(true) if (pd.get("meta") is Dictionary) else {}
		md = IsleHabitatsScript.init_habitat_meta(item_id, md, db)
		var op_r: Dictionary = {}
		match action_id:
			"feed":
				op_r = IsleHabitatsScript.feed(md)
			"clean":
				op_r = IsleHabitatsScript.clean(md)
			"toggle_light":
				op_r = IsleHabitatsScript.toggle_light(md)
			"scape", "set_scape":
				if payload.has("scape_patch") and payload.get("scape_patch") is Dictionary:
					op_r = IsleHabitatsScript.set_scape(md, payload["scape_patch"])
				else:
					var slot_sc := String(payload.get("scape_slot", "flora"))
					var val_sc := String(payload.get("scape_value", ""))
					op_r = IsleHabitatsScript.set_scape(md, slot_sc, val_sc)
			"add_occupant_from_pocket":
				var add_slot := int(payload.get("slot_idx", _find_compatible_pocket_critter_slot(md)))
				op_r = IsleHabitatsScript.add_occupant_from_pocket(md, add_slot, pockets, db)
			"remove_occupant_to_pocket":
				var rm_idx := int(payload.get("occupant_index", -1))
				op_r = IsleHabitatsScript.remove_occupant_to_pocket(md, rm_idx, pockets, db)
			"stock_or_remove":
				var compat_slot := _find_compatible_pocket_critter_slot(md)
				if compat_slot >= 0:
					op_r = IsleHabitatsScript.add_occupant_from_pocket(md, compat_slot, pockets, db)
					op_r["sub_action"] = "added"
				elif IsleHabitatsScript.is_habitat_non_empty(md):
					op_r = IsleHabitatsScript.remove_occupant_to_pocket(md, -1, pockets, db)
					op_r["sub_action"] = "removed"
				else:
					op_r = {"ok": false, "reason": "no_compatible_critter_or_occupant"}
			_:
				op_r = {"ok": false, "reason": "unknown_habitat_action"}
		if not bool(op_r.get("ok", false)):
			return op_r
		if scope == "indoor":
			var upd_it: Dictionary = (r_items[item_idx] as Dictionary).duplicate(true)
			upd_it["meta"] = md
			r_items[item_idx] = upd_it
			rdict["items"] = r_items
			home.rooms[rid] = rdict
		else:
			pd["meta"] = md
			tile_map.placements[target_pid] = pd
		if nook_miles != null and action_id in ["feed", "clean", "scape", "set_scape", "add_occupant_from_pocket", "stock_or_remove"]:
			nook_miles.record_stat("habitat_care_actions", 1)
			nook_miles.record_stat("living_habitat_moments", 1)
		op_r["meta"] = md
		op_r["scope"] = scope
		return op_r
	)
	if bool(res.get("ok", false)):
		ValleyPocketUiTheme.play_sfx("confirm", self)
		if scope == "indoor" and is_interior_active():
			interior_stage.reconcile(false)
		elif world_props != null and player_actor != null:
			var pc := get_player_cell()
			world_props.sync_active_props(IsleTileMapScript.cell_to_acre(pc.x, pc.y), 1, true)
		if ui_root != null:
			if action_id == "feed":
				ui_root.show_toast("已喂食，小家伙们更有活力啦")
			elif action_id == "clean":
				ui_root.show_toast("生态缸已清理得清澈透亮")
			elif action_id == "toggle_light":
				ui_root.show_toast("生态缸照明已开启" if bool(res.get("light_on", true)) else "生态缸照明已关闭")
			elif action_id in ["scape", "set_scape"]:
				ui_root.show_toast("已更换生态缸内景")
			elif action_id in ["add_occupant_from_pocket", "remove_occupant_to_pocket", "stock_or_remove"]:
				var sub_a := String(res.get("sub_action", "added" if action_id == "add_occupant_from_pocket" else "removed"))
				ui_root.show_toast("已放入生态缸" if sub_a == "added" else "已收回随身口袋")
			ui_root.refresh_all_views()
	elif ui_root != null:
		var hr := String(res.get("reason", ""))
		if hr == "habitat_full":
			ui_root.show_toast("这个生态缸已经住满啦")
		elif hr == "pocket_full":
			ui_root.show_toast("口袋已满，请先腾出一个空位")
		elif hr == "no_compatible_critter_or_occupant" or hr == "incompatible_critter":
			ui_root.show_toast("口袋里暂无可放入此生态缸的鱼虫")
	return res


func _on_context_habitat_action(action_id: String, payload: Dictionary) -> void:
	if _should_walk_before_context_pill(payload):
		var walk_act := payload.duplicate(true)
		walk_act["immediate"] = false
		_dispatch_rimworld_action(walk_act)
		return
	habitat_action_op(action_id, payload)


# --- G7 Ocean Tour Loaner Wetsuit Rack, Tour Crate & Lake Creel ---

func toggle_tour_loaner_wetsuit_op() -> Dictionary:
	## Pure runtime loaner wetsuit toggle at ocean tour dock snorkel rack (NEVER persisted into IsleCloset!).
	if swim_state == null or mystery_tour == null or not mystery_tour.is_active:
		return {"ok": false, "reason": "not_on_tour"}
	var res := swim_state.toggle_tour_loaner_wetsuit(true, _active_outdoor_map())
	if bool(res.get("ok", false)):
		ValleyPocketUiTheme.play_sfx("confirm", self)
		if player_actor != null:
			play_actor_interaction(player_actor, "interact_touch")
			player_actor.show_pixel_bubble("sparkle", "", 1.8)
		if ui_root != null:
			ui_root.show_toast("已借用潜具架的潜水服，可下海潜水啦" if bool(res.get("tour_loaner_wetsuit_worn", false)) else "已归还借用潜水服")
			ui_root.refresh_all_views()
	elif ui_root != null:
		ui_root.show_toast("当前水域不可使用潜水服")
	return res


func tour_crate_deposit_op(slot_idx: int = -1) -> Dictionary:
	if mystery_tour == null or not mystery_tour.is_active or pockets == null:
		return {"ok": false, "reason": "not_on_tour"}
	var use_slot := slot_idx
	if use_slot < 0:
		for i in range(pockets.capacity):
			var sd := pockets.get_slot(i)
			if sd.is_empty():
				continue
			var iid := String(sd.get("id", ""))
			if db != null and db.get_item_category(iid) != "tool" and iid != "nook_miles_ticket":
				use_slot = i
				break
	if use_slot < 0:
		if ui_root != null:
			ui_root.show_toast("口袋里没有可暂存进木箱的采集物")
		return {"ok": false, "reason": "no_depositable_item"}
	var res := session.commit_op("player", "tour_crate_deposit", func() -> Dictionary:
		return mystery_tour.deposit_pocket_slot_to_tour_crate(use_slot, pockets, db)
	)
	if bool(res.get("ok", false)):
		ValleyPocketUiTheme.play_sfx("confirm", self)
		if world_props != null and world_props.has_method("sync_tour_crate_visual"):
			world_props.call("sync_tour_crate_visual", mystery_tour)
		if ui_root != null:
			ui_root.show_toast("已存入远行木箱（%d/12），返航后自动入库" % mystery_tour.get_tour_crate_count())
			ui_root.refresh_all_views()
	elif ui_root != null:
		ui_root.show_toast("远行木箱已满（12/12）" if String(res.get("reason", "")) == "tour_crate_full" else "暂时无法存入木箱")
	return res


func tour_crate_withdraw_op(crate_idx: int = -1) -> Dictionary:
	if mystery_tour == null or not mystery_tour.is_active or pockets == null:
		return {"ok": false, "reason": "not_on_tour"}
	var idx := crate_idx if crate_idx >= 0 else (mystery_tour.get_tour_crate_count() - 1)
	if idx < 0:
		return {"ok": false, "reason": "tour_crate_empty"}
	var res := session.commit_op("player", "tour_crate_withdraw", func() -> Dictionary:
		return mystery_tour.withdraw_from_tour_crate(idx, pockets)
	)
	if bool(res.get("ok", false)):
		ValleyPocketUiTheme.play_sfx("confirm", self)
		if world_props != null and world_props.has_method("sync_tour_crate_visual"):
			world_props.call("sync_tour_crate_visual", mystery_tour)
		if ui_root != null:
			ui_root.show_toast("已从远行木箱取回口袋")
			ui_root.refresh_all_views()
	elif ui_root != null:
		ui_root.show_toast("随身口袋已满")
	return res


func should_record_critter_in_critterpedia(meta: Dictionary) -> bool:
	return IsleMysteryTourScript.should_record_in_critterpedia(meta)


func collect_lake_creel_op(pid: String, rearm: bool = true) -> Dictionary:
	if tile_map == null or tile_map.write_fence or pockets == null or db == null or clock == null:
		return {"ok": false, "reason": "unavailable"}
	var res := session.commit_op("player", "collect_lake_creel", func() -> Dictionary:
		return IsleFishingScript.collect_lake_creel(
			pid,
			tile_map,
			pockets,
			db,
			clock.get_current_day_key(),
			critterpedia,
			nook_miles,
			clock.get_date_key_string(),
			rearm
		)
	)
	if bool(res.get("ok", false)):
		ValleyPocketUiTheme.play_sfx("success", self)
		var fiid := String(res.get("fish_id", ""))
		if player_actor != null:
			play_actor_interaction(player_actor, "pickup_surface", Vector3.ZERO, fiid, "", "pickup")
			player_actor.show_pixel_bubble("sparkle", "", 2.0)
		if world_props != null and player_actor != null:
			var pc := get_player_cell()
			world_props.sync_active_props(IsleTileMapScript.cell_to_acre(pc.x, pc.y), 1, true)
		if ui_root != null:
			ui_root.show_toast("鱼笼收获「%s」！" % db.get_item_name(fiid))
			ui_root.refresh_all_views()
	elif ui_root != null:
		var rsn := String(res.get("reason", ""))
		ui_root.show_toast("随身口袋已满" if rsn == "pocket_full" else "鱼笼还在静候渔获哦")
	return res


func _on_airport_depart_route_requested(route: Dictionary) -> void:
	depart_mystery_tour_route(route)


# --- G10 Exhibition Plinths & Plaza Easel + G11 Cabin Theme Browsing & Room Drafts ---

func _build_exhibition_slot_actions(slot_id: String, world_pos: Vector3, fast_nearby: bool = false) -> Array[Dictionary]:
	var slot_d: Dictionary = ugc_registry.get_exhibition_slot(slot_id) if (ugc_registry != null and ugc_registry.has_method("get_exhibition_slot")) else {}
	var has_exh := not slot_d.is_empty()
	var stand_p := player_actor.current_anchor_pos if (fast_nearby and player_actor != null) else world_pos
	if not fast_nearby:
		if is_interior_active():
			stand_p = interior_stage.walk.clamp_to_nearest_walkable(world_pos + Vector3(0.0, 0.0, 1.1), player_actor.current_anchor_pos if player_actor != null else Vector3.INF)
		else:
			var amap := _active_outdoor_map()
			if amap != null:
				var adj_e := _find_adjacent_walkable_cell(IsleTileMapScript.world_to_cell(world_pos.x, world_pos.z), player_actor.current_anchor_pos if player_actor != null else world_pos)
				if adj_e.x >= 0:
					stand_p = amap.cell_center_world(adj_e.x, adj_e.y)
	return IsleContextMenuScript.build_exhibition_pills({
		"exhibit_slot": slot_id,
		"has_exhibit": has_exh,
		"stand_pos": stand_p,
		"face_pos": world_pos,
	})


func _find_first_exhibitable_pocket_slot() -> int:
	if pockets == null or db == null:
		return -1
	var fallback := -1
	for i in range(pockets.capacity):
		var sd := pockets.get_slot(i)
		if sd.is_empty():
			continue
		var iid := String(sd.get("id", ""))
		if db.is_key_item(iid):
			continue
		var md: Dictionary = sd.get("meta", {}) as Dictionary if (sd.get("meta") is Dictionary) else {}
		if bool(md.get("keepsake", false)) or iid.begins_with("ugc_"):
			return i
		if fallback < 0 and db.is_decoratable_item(iid):
			fallback = i
	return fallback


func exhibition_action_op(action_id: String, payload: Dictionary) -> Dictionary:
	if ugc_registry == null or session == null or clock == null:
		return {"ok": false, "reason": "missing_dep"}
	var slot_id := String(payload.get("exhibit_slot", payload.get("slot_id", "exhibit_plinth_0")))
	var dt := clock.get_datetime()
	var s_key := IsleUgcRegistryScript.compute_season_key(int(dt.get("year", 2026)), clock.get_season_id())
	var cur_dk := clock.get_current_day_key()
	var res := session.commit_op("player", "exhibition_%s" % action_id, func() -> Dictionary:
		match action_id:
			"curate":
				if slot_id == "plaza_easel":
					var did := String(payload.get("design_id", ""))
					if did.is_empty() and designs != null and not designs.slots.is_empty():
						did = String((designs.slots[0] as Dictionary).get("id", ""))
					if did.is_empty():
						return {"ok": false, "reason": "no_design_available"}
					var d_rec: Dictionary = designs.get_slot_by_id(did) if designs != null else {}
					return ugc_registry.curate_exhibit_design(slot_id, "player", did, designs, String(d_rec.get("name", "广场画作")), "", cur_dk, s_key, false, nook_miles, wallet)
				var s_idx := int(payload.get("slot_idx", _find_first_exhibitable_pocket_slot()))
				if s_idx < 0:
					return {"ok": false, "reason": "no_exhibitable_item"}
				var sd := pockets.get_slot(s_idx)
				var ttl := db.get_item_name(String(sd.get("id", ""))) if db != null else "展品"
				return ugc_registry.curate_exhibit_item(slot_id, "player", "pocket", s_idx, {"pockets": pockets, "home": home}, ttl, "", cur_dk, s_key, false, nook_miles, wallet)
			"reclaim":
				return ugc_registry.reclaim_exhibit(slot_id, "player", {"pockets": pockets, "home": home}, false)
			"admire":
				return ugc_registry.record_exhibit_admire(slot_id, "player")
		return {"ok": false, "reason": "unknown_exhibition_action"}
	)
	if bool(res.get("ok", false)):
		ValleyPocketUiTheme.play_sfx("success" if action_id == "curate" else "confirm", self)
		if player_actor != null:
			play_actor_interaction(player_actor, "present_item" if action_id == "curate" else "interact_touch", payload.get("face_pos", Vector3.ZERO) as Vector3)
			player_actor.show_pixel_bubble("sparkle" if action_id == "admire" else "heart", "", 2.4)
		if is_interior_active() and interior_stage.has_method("refresh_exhibition_plinths"):
			interior_stage.call("refresh_exhibition_plinths", ugc_registry)
		if world_props != null and world_props.has_method("sync_plaza_easel"):
			world_props.call("sync_plaza_easel", ugc_registry, designs)
		if ui_root != null:
			if action_id == "curate":
				var stamp_bonus := int(res.get("miles_awarded", 0))
				ui_root.show_toast("展品已摆上展亭！获得本季参展章 +%d 印记" % stamp_bonus if stamp_bonus > 0 else "展品已摆上应季展亭")
			elif action_id == "reclaim":
				ui_root.show_toast("已取回展品")
			elif action_id == "admire":
				var ex_d := ugc_registry.get_exhibition_slot(slot_id)
				var p_ttl := String(ex_d.get("placard_title", "展品"))
				ui_root.show_toast("驻足欣赏了「%s」" % p_ttl)
			ui_root.refresh_all_views()
	elif ui_root != null:
		var er := String(res.get("reason", ""))
		if er == "no_exhibitable_item":
			ui_root.show_toast("口袋里暂无可参展的手作或摆件")
		elif er == "no_design_available":
			ui_root.show_toast("请先在设计绘本创作一幅图案")
		elif er == "pocket_full":
			ui_root.show_toast("口袋已满，请先腾出一个空位")
	return res


func _on_context_exhibition_action(action_id: String, payload: Dictionary) -> void:
	if _should_walk_before_context_pill(payload):
		var walk_act := payload.duplicate(true)
		walk_act["immediate"] = false
		_dispatch_rimworld_action(walk_act)
		return
	exhibition_action_op(action_id, payload)


func _mark_cabin_theme_browsed_if_active() -> void:
	if villagers == null or not villagers.manager_only or villagers.cabin == null or clock == null:
		return
	if session == null or session.read_only or session.commit_unknown_locked:
		return
	var day := clock.high_water_day_key
	if not villagers.cabin.is_theme_active_on(day):
		return
	session.commit_op("player", "browse_cabin_theme", func() -> Dictionary:
		var br := villagers.cabin.mark_theme_browsed(day, nook_miles)
		if not bool(br.get("ok", false)) or not bool(br.get("counted", false)):
			return {"ok": false, "reason": "theme_already_browsed"}
		return br
	, "", {}, true)


func _on_room_draft_apply_requested(draft_id: String, _draft: Dictionary) -> void:
	if home == null or home.renovation == null or session == null:
		return
	var res := session.commit_op("player", "accept_room_draft", func() -> Dictionary:
		_sync_all_home_runtime_occupied_uids()
		var draft_guard := func(op_payload: Dictionary, rid: String, _cur_it: Dictionary, iid: String) -> Dictionary:
			if not home.rooms.has(rid):
				return {"ok": true}
			var r_items: Array = (home.rooms[rid] as Dictionary).get("items", []) as Array
			var occ_op := {"occupied_uids": _sync_runtime_occupied_uids_for_room(rid)}
			var kind_d := String(op_payload.get("kind", ""))
			var uid_d := String(op_payload.get("uid", ""))
			if kind_d in ["move", "stow"]:
				var idx_d: int = home._find_room_item_index(r_items, uid_d)
				if idx_d >= 0:
					if home.is_room_item_group_occupied(rid, r_items, idx_d, db, occ_op):
						return {"ok": false, "reason": "occupied"}
					if is_home_multiplayer() and home_visit != null and home_visit.ops.is_indoor_group_in_use_for_host(rid, r_items, idx_d):
						return {"ok": false, "reason": "occupied"}
			if kind_d in ["place", "move"]:
				var gx2 := int(op_payload.get("x2", 0))
				var gz2 := int(op_payload.get("z2", 0))
				var grot := posmod(int(op_payload.get("rot", 0)), 360)
				var gign := "" if kind_d == "place" else uid_d
				if home.is_room_rect_occupied(rid, r_items, iid, gx2, gz2, grot, db, gign, occ_op):
					return {"ok": false, "reason": "occupied"}
				if is_home_multiplayer() and home_visit != null and home_visit.ops.is_indoor_rect_in_use_for_host(rid, r_items, iid, gx2, gz2, grot, gign):
					return {"ok": false, "reason": "occupied"}
			return {"ok": true}
		return home.renovation.accept_room_draft("player", draft_id, home, pockets, db, clock, draft_guard)
	)
	if _interior_stage != null and _interior_stage.has_method("clear_room_draft_preview"):
		_interior_stage.call("clear_room_draft_preview")
	_last_previewed_room_draft_id = ""
	if bool(res.get("ok", false)):
		ValleyPocketUiTheme.play_sfx("success", self)
		if is_interior_active():
			interior_stage.reconcile(false)
		if ui_root != null:
			var sk_arr: Array = res.get("skipped_ops", []) as Array
			var had_occ := sk_arr.any(func(s): return String((s as Dictionary).get("reason", "")) == "occupied")
			ui_root.show_toast("已应用部分方案，使用中的家具或桌游已跳过" if had_occ else "已应用房间布置方案")
			ui_root.refresh_all_views()
	elif ui_root != null:
		if String(res.get("reason", "")) == "occupied":
			ValleyPocketUiTheme.play_sfx("deny", self)
			ui_root.show_toast("访客正在使用相关家具或桌面桌游，草案暂未应用")
		else:
			ui_root.show_toast("该布置草案已过期或部分家具被锁定")


# ==============================================================================
# UGC Tabletop World Integration (Home Duo, World Events & Harbor Multiplayer)
# ==============================================================================
func _get_local_tabletop_player_id() -> String:
	if harbor_identity != null and harbor_identity.has_method("get_fp_id"):
		var fp := String(harbor_identity.call("get_fp_id", false)).strip_edges()
		if not fp.is_empty():
			return fp
	return "local_player"


func _get_local_tabletop_display_name() -> String:
	if onboarding != null and not onboarding.player_name.strip_edges().is_empty():
		return onboarding.player_name.strip_edges()
	return "麦麦"


func _sync_tabletop_identity_to_bridge() -> void:
	if _tabletop_bridge == null:
		return
	_tabletop_bridge.setup(ugc_registry, harbor_identity, _get_local_tabletop_player_id(), _get_local_tabletop_display_name())


func _current_tabletop_venue() -> String:
	if is_on_harbor():
		return "harbor_cafe_pocket" if is_in_harbor_cafe() else "harbor_outdoor"
	if is_interior_active():
		return "home_indoor"
	return "home_outdoor"


func ensure_starter_tabletop_box_available() -> Dictionary:
	## Idempotently ensures the built-in 《潮桥湾》 starter box is registered in ugc_registry
	## (NEVER mutates starting pocket items during M1 arrival!).
	if ugc_registry == null:
		return {"ok": false, "reason": "ugc_registry_missing"}
	var dk := clock.get_current_day_key() if clock != null else 0
	var already_meta := ugc_registry.get_tabletop_box_meta(TIDEBRIDGE_BOX_ID_CONST)
	if not already_meta.is_empty():
		ugc_registry.ensure_tabletop_box_runtime_item(TIDEBRIDGE_BOX_ID_CONST)
		return {"ok": true, "box_id": TIDEBRIDGE_BOX_ID_CONST, "already_present": true}
	if session != null and (session.read_only or session.commit_unknown_locked):
		return {"ok": false, "reason": "read_only_session"}
	var install_op := func() -> Dictionary:
		var r := ugc_registry.ensure_starter_tidebridge_box(dk)
		if bool(r.get("ok", false)):
			ugc_registry.ensure_tabletop_box_runtime_item(TIDEBRIDGE_BOX_ID_CONST)
		return r
	return session.commit_op("system", "ensure_starter_tabletop_box", install_op) as Dictionary if session != null else install_op.call()


func _locate_tabletop_box_entities(box_id: String) -> Dictionary:
	var clean_id := box_id.strip_edges()
	var out := {
		"pocket_slots": [] as Array[int],
		"storage_indices": [] as Array[int],
		"overflow_indices": [] as Array[int],
		"placed_outdoor_count": 0,
		"placed_indoor_count": 0,
		"escrow_count": 0,
		"total_count": 0,
	}
	if clean_id.is_empty():
		return out
	var expected_iid := IsleUgcRegistryScript.tabletop_box_item_id(clean_id)
	if pockets != null:
		for si in range(pockets.capacity):
			var sd := pockets.get_slot(si)
			if sd.is_empty():
				continue
			var iid_s := String(sd.get("id", ""))
			var m_d: Dictionary = sd.get("meta", {}) as Dictionary if sd.get("meta") is Dictionary else {}
			if iid_s == expected_iid or _resolve_tabletop_box_id_from_placement(iid_s, m_d) == clean_id:
				(out["pocket_slots"] as Array[int]).append(si)
	if home != null:
		if home.get("storage_items") is Array:
			var st_arr: Array = home.get("storage_items") as Array
			for idx in range(st_arr.size()):
				if not (st_arr[idx] is Dictionary):
					continue
				var std := st_arr[idx] as Dictionary
				var iid_st := String(std.get("id", ""))
				var m_st: Dictionary = std.get("meta", {}) as Dictionary if std.get("meta") is Dictionary else {}
				if iid_st == expected_iid or _resolve_tabletop_box_id_from_placement(iid_st, m_st) == clean_id:
					(out["storage_indices"] as Array[int]).append(idx)
		if home.get("migration_overflow") is Array:
			var mo_arr: Array = home.get("migration_overflow") as Array
			for idx2 in range(mo_arr.size()):
				if not (mo_arr[idx2] is Dictionary):
					continue
				var mod := mo_arr[idx2] as Dictionary
				var iid_mo := String(mod.get("id", ""))
				var m_mo: Dictionary = mod.get("meta", {}) as Dictionary if mod.get("meta") is Dictionary else {}
				if iid_mo == expected_iid or _resolve_tabletop_box_id_from_placement(iid_mo, m_mo) == clean_id:
					(out["overflow_indices"] as Array[int]).append(idx2)
		if home.get("rooms") is Dictionary:
			var rooms_d := home.get("rooms") as Dictionary
			for rk in rooms_d.keys():
				var rv: Variant = rooms_d[rk]
				if rv is Dictionary and (rv as Dictionary).get("items") is Array:
					for r_it in ((rv as Dictionary)["items"] as Array):
						if not (r_it is Dictionary):
							continue
						var rid := String((r_it as Dictionary).get("id", ""))
						var rm: Dictionary = (r_it as Dictionary).get("meta", {}) as Dictionary if (r_it as Dictionary).get("meta") is Dictionary else {}
						if rid == expected_iid or _resolve_tabletop_box_id_from_placement(rid, rm) == clean_id:
							out["placed_indoor_count"] = int(out["placed_indoor_count"]) + 1
	if tile_map != null and tile_map.get("placements") is Dictionary:
		for pk in (tile_map.placements as Dictionary).keys():
			var pv: Variant = tile_map.placements[pk]
			if not (pv is Dictionary):
				continue
			var pd := pv as Dictionary
			var pid_i := String(pd.get("item_id", pd.get("def_id", "")))
			var pm: Dictionary = pd.get("meta", {}) as Dictionary if pd.get("meta") is Dictionary else {}
			if pid_i == expected_iid or _resolve_tabletop_box_id_from_placement(pid_i, pm) == clean_id:
				out["placed_outdoor_count"] = int(out["placed_outdoor_count"]) + 1
	if nook_miles != null and nook_miles.get("harbor_escrow") is Array:
		for ev in (nook_miles.harbor_escrow as Array):
			if not (ev is Dictionary):
				continue
			var snap_v: Variant = (ev as Dictionary).get("slot_snapshot", {})
			if snap_v is Dictionary:
				var sn := snap_v as Dictionary
				var eid_i := String(sn.get("id", ""))
				var em: Dictionary = sn.get("meta", {}) as Dictionary if sn.get("meta") is Dictionary else {}
				if eid_i == expected_iid or _resolve_tabletop_box_id_from_placement(eid_i, em) == clean_id:
					out["escrow_count"] = int(out["escrow_count"]) + 1
	out["total_count"] = (out["pocket_slots"] as Array[int]).size() \
		+ (out["storage_indices"] as Array[int]).size() \
		+ (out["overflow_indices"] as Array[int]).size() \
		+ int(out["placed_outdoor_count"]) \
		+ int(out["placed_indoor_count"]) \
		+ int(out["escrow_count"])
	return out


func check_tabletop_box_take_pocket(box_id: String) -> Dictionary:
	## Determines whether "收入口袋" is allowed for `box_id` and whether it retrieves an existing
	## physical entity (storage/overflow move) or materializes a copy (strictly forbidden for play_only gifts!).
	if ugc_registry == null or pockets == null:
		return {"can_take": false, "mode": "blocked", "reason": "not_ready", "label": "收入口袋", "toast": "口袋尚未就绪"}
	var meta := ugc_registry.get_tabletop_box_meta(box_id)
	if meta.is_empty():
		if box_id == TIDEBRIDGE_BOX_ID_CONST:
			return {"can_take": true, "mode": "mint", "reason": "", "label": "收入口袋", "toast": ""}
		return {"can_take": false, "mode": "blocked", "reason": "box_not_found", "label": "收入口袋", "toast": "未找到该桌游盒"}
	var loc := _locate_tabletop_box_entities(box_id)
	if not (loc["pocket_slots"] as Array[int]).is_empty():
		return {"can_take": false, "mode": "already_in_pocket", "reason": "already_in_pocket", "label": "已在口袋", "toast": "该桌游盒已在口袋中"}
	if not (loc["storage_indices"] as Array[int]).is_empty():
		return {"can_take": true, "mode": "withdraw_storage", "storage_idx": (loc["storage_indices"] as Array[int])[0], "reason": "", "label": "从仓取出", "toast": ""}
	if not (loc["overflow_indices"] as Array[int]).is_empty():
		return {"can_take": true, "mode": "withdraw_overflow", "overflow_idx": (loc["overflow_indices"] as Array[int])[0], "reason": "", "label": "取回原件", "toast": ""}

	var lic := String(meta.get("license", "play_only"))
	var ownership := String(meta.get("ownership", ""))
	var lin: Dictionary = meta.get("lineage", {}) as Dictionary if meta.get("lineage") is Dictionary else {}
	var local_fp := _get_local_tabletop_player_id()
	var is_author := bool(meta.get("can_edit", false)) or (ownership in ["authored", "remixed"] and String(lin.get("current_author_fp", "")) == local_fp)
	var is_builtin := (ownership == "builtin")
	var can_copy_lic := (lic == "allow_copy" or lic == "allow_remix")
	var placed_or_escrow := int(loc["placed_outdoor_count"]) + int(loc["placed_indoor_count"]) + int(loc["escrow_count"])

	if not is_author and not is_builtin and not can_copy_lic:
		if placed_or_escrow > 0:
			return {"can_take": false, "mode": "placed", "reason": "entity_placed_or_escrowed", "label": "已摆放", "toast": "该受赠原件已摆放在场景或海港中，请先收回原件"}
		if bool(meta.get("physical_transferred", false)):
			return {"can_take": false, "mode": "transferred", "reason": "play_only_transferred", "label": "已赠出", "toast": "该仅供游玩的原件已赠出，无法再次领取"}
		return {"can_take": false, "mode": "blocked", "reason": "play_only_no_copy", "label": "不可复制", "toast": "该受赠桌游盒仅供游玩，不可重新铸造实体"}

	return {"can_take": true, "mode": "mint", "reason": "", "label": "收入口袋", "toast": "", "preserve_gift": (ownership == "gifted")}


func grant_tabletop_box_to_pocket(box_id: String) -> Dictionary:
	if ugc_registry == null or pockets == null:
		return {"ok": false, "reason": "not_ready", "toast": "口袋尚未就绪"}
	if box_id == TIDEBRIDGE_BOX_ID_CONST:
		ensure_starter_tabletop_box_available()
	var meta := ugc_registry.get_tabletop_box_meta(box_id)
	if meta.is_empty():
		return {"ok": false, "reason": "box_not_found", "toast": "未找到该桌游盒"}
	var chk := check_tabletop_box_take_pocket(box_id)
	if not bool(chk.get("can_take", false)):
		return {"ok": false, "reason": String(chk.get("reason", "forbidden")), "toast": String(chk.get("toast", "当前无法收入口袋"))}

	var mode := String(chk.get("mode", "mint"))
	var iid := ugc_registry.ensure_tabletop_box_runtime_item(box_id)
	if iid.is_empty():
		return {"ok": false, "reason": "runtime_item_failed", "toast": "无法准备桌游盒物品"}

	# Mode 1: Move physical original from Home Storage -> Pockets (100% preserves harbor_gift & 0G!)
	if mode == "withdraw_storage" and home != null:
		var st_idx := int(chk.get("storage_idx", -1))
		var wd_op := func() -> Dictionary:
			return home.withdraw_to_pocket(st_idx, 1, pockets, db)
		var wd_r: Dictionary = session.commit_op("player", "withdraw_tabletop_box_pocket", wd_op) as Dictionary if session != null else wd_op.call()
		if bool(wd_r.get("ok", false)):
			wd_r["toast"] = "已从家中储物取出桌游盒原件"
			wd_r["moved_original"] = true
		elif String(wd_r.get("reason", "")) == "pocket_full":
			wd_r["toast"] = "口袋已满，请先腾出空位"
		return wd_r

	# Mode 2: Move physical original from migration_overflow -> Pockets (100% preserves harbor_gift & 0G!)
	if mode == "withdraw_overflow" and home != null and home.get("migration_overflow") is Array:
		var ov_idx := int(chk.get("overflow_idx", -1))
		var ov_op := func() -> Dictionary:
			var mo: Array = home.get("migration_overflow") as Array
			if ov_idx < 0 or ov_idx >= mo.size() or not (mo[ov_idx] is Dictionary):
				return {"ok": false, "reason": "overflow_missing"}
			var entry := (mo[ov_idx] as Dictionary).duplicate(true)
			var e_iid := String(entry.get("id", iid))
			var e_var := String(entry.get("variant", ""))
			var e_meta: Dictionary = (entry.get("meta", {}) as Dictionary).duplicate(true) if entry.get("meta") is Dictionary else {}
			if not pockets.can_add(e_iid, 1, e_var, e_meta):
				return {"ok": false, "reason": "pocket_full"}
			var add_r := pockets.add_item(e_iid, 1, int(entry.get("durability", -1)), e_var, e_meta)
			if bool(add_r.get("ok", false)):
				mo.remove_at(ov_idx)
			return add_r
		var ov_r: Dictionary = session.commit_op("player", "withdraw_tabletop_box_overflow", ov_op) as Dictionary if session != null else ov_op.call()
		if bool(ov_r.get("ok", false)):
			ov_r["toast"] = "已取回桌游盒原件"
			ov_r["moved_original"] = true
		elif String(ov_r.get("reason", "")) == "pocket_full":
			ov_r["toast"] = "口袋已满，请先腾出空位"
		return ov_r

	# Mode 3: Permitted materialization (author / builtin / allow_copy / allow_remix); NEVER launders gift provenance!
	var item_meta := {
		"tabletop_box_id": box_id,
		"tabletop_box_title": String(meta.get("title", "桌游盒")),
		"sell_price_override": 0,
	}
	if bool(chk.get("preserve_gift", false)) or String(meta.get("ownership", "")) == "gifted":
		item_meta["harbor_gift"] = true
		if not String(meta.get("gifted_by_fp", "")).is_empty():
			item_meta["gift_from_fp"] = String(meta.get("gifted_by_fp", ""))
		if not String(meta.get("gifted_by_name", "")).is_empty():
			item_meta["gift_from_name"] = String(meta.get("gifted_by_name", ""))
	if not pockets.can_add(iid, 1, "", item_meta):
		return {"ok": false, "reason": "pocket_full", "toast": "口袋已满，请先腾出空位"}
	var add_op := func() -> Dictionary:
		return pockets.add_item(iid, 1, -1, "", item_meta)
	return session.commit_op("player", "grant_tabletop_box_pocket", add_op) as Dictionary if session != null else add_op.call()


func _resolve_tabletop_box_id_from_placement(item_id: String, meta: Dictionary) -> String:
	var bid := String(meta.get("tabletop_box_id", "")).strip_edges()
	if not bid.is_empty():
		return bid
	if meta.get("tabletop_box_ref") is Dictionary:
		var bid2 := String((meta["tabletop_box_ref"] as Dictionary).get("box_id", "")).strip_edges()
		if not bid2.is_empty():
			return bid2
	if ugc_registry != null and ugc_registry.has_method("find_tabletop_box_id_by_item_id"):
		return String(ugc_registry.call("find_tabletop_box_id_by_item_id", item_id))
	return ""


var _home_box_source := {}


func _append_tabletop_box_context_actions(actions: Array[Dictionary], box_id: String, furn_uid: String, stand_pos: Vector3, face_pos: Vector3) -> void:
	var active_tid := _find_harbor_table_for_furn(furn_uid)
	if is_home_multiplayer() and home_visit.public_boxes.has(box_id) and not furn_uid.is_empty():
		var summary: Dictionary = home_visit.public_boxes[box_id]
		if active_tid != "":
			actions.append({"kind":"tabletop_box_join","table_id":active_tid,"label":"加入对局","icon":"users","immediate":true})
			actions.append({"kind":"tabletop_box_spectate","table_id":active_tid,"label":"围观对局","icon":"search","immediate":true})
			return
		var owned := ugc_registry.get_tabletop_box_meta(box_id)
		if owned.get("manifest_hash") != summary.manifest_hash:
			for game_info in summary.get("games",[]):
				actions.append({"kind":"home_table_open","box_id":box_id,"furn_uid":furn_uid,"manifest_hash":summary.manifest_hash,
					"game_id":game_info.get("game_id",""),"zone":multiplayer_zone(),"label":"开桌 · "+String(game_info.get("title",summary.title)),"icon":"book","immediate":true})
			return
	actions.append({
		"kind": "tabletop_box_open",
		"furn_uid":furn_uid,
		"box_id": box_id,
		"label": "回桌 / 开桌" if (not active_tid.is_empty() or (tabletop_bridge != null and tabletop_bridge.has_active_table())) else "开桌游玩",
		"icon": "book",
		"stand_pos": stand_pos,
		"face_pos": face_pos,
		"immediate": true,
	})
	if not active_tid.is_empty():
		actions.append({"kind": "tabletop_box_join", "table_id": active_tid, "label": "加入对局", "icon": "users", "immediate": true})
		actions.append({"kind": "tabletop_box_spectate", "table_id": active_tid, "label": "围观对局", "icon": "search", "immediate": true})
	var bmeta: Dictionary = ugc_registry.get_tabletop_box_meta(box_id) if ugc_registry != null else {}
	var can_ed := bool(bmeta.get("can_edit", false))
	var lic_s := String(bmeta.get("license", "play_only"))
	if can_ed:
		actions.append({"kind": "tabletop_box_edit", "box_id": box_id, "studio_mode": "edit", "label": "编辑桌游盒", "icon": "diy_card", "immediate": true})
	elif lic_s == "allow_remix":
		actions.append({"kind": "tabletop_box_edit", "box_id": box_id, "studio_mode": "remix", "label": "二创编辑", "icon": "diy_card", "immediate": true})


func _find_harbor_table_for_furn(furn_uid: String) -> String:
	if furn_uid.is_empty():
		return ""
	for tid_k in _harbor_tables_by_id.keys():
		var td := _harbor_tables_by_id[tid_k] as Dictionary
		if String(td.get("furn_uid", "")) == furn_uid:
			return String(tid_k)
	return ""


func is_furniture_active_tabletop(furn_uid: String, zone: String = "") -> bool:
	if furn_uid.is_empty():
		return false
	if _find_harbor_table_for_furn(furn_uid) != "":
		return true
	if home_visit != null and not home_visit.mode.is_empty():
		return home_visit.has_active_table_in_zone(zone, furn_uid)
	return false


func _collect_invitable_tabletop_peers() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if is_multiplayer_active() and harbor_peers != null:
		var local_z := String(harbor_peers.call("get_local_zone")) if harbor_peers.has_method("get_local_zone") else ("cafe" if is_in_harbor_cafe() else "outdoors")
		var peers_v: Variant = null
		if harbor_peers.has_method("list_visible_peers"):
			peers_v = harbor_peers.call("list_visible_peers")
		elif harbor_peers.has_method("get_visible_same_zone_peer_records"):
			peers_v = harbor_peers.call("get_visible_same_zone_peer_records")
		var seen: Dictionary = {}
		if peers_v is Array:
			for pv in (peers_v as Array):
				if pv is Dictionary:
					var pd := pv as Dictionary
					var fp := String(pd.get("fp_id", pd.get("id", ""))).strip_edges().to_lower()
					if fp != "starter_uchi" and not fp.is_empty() and not seen.has(fp) and (tabletop_bridge == null or not tabletop_bridge.is_blocked(fp)):
						seen[fp] = true
						out.append({"id": fp, "name": String(pd.get("name", "旅人")), "kind": "harbor_peer"})
		var raw_peers: Variant = harbor_peers.get("_peers")
		if raw_peers is Dictionary:
			var fp_keys := (raw_peers as Dictionary).keys()
			fp_keys.sort()
			for fp_k in fp_keys:
				var pd_v: Variant = (raw_peers as Dictionary)[fp_k]
				if not (pd_v is Dictionary):
					continue
				var pd := pd_v as Dictionary
				var fp := String(pd.get("fp_id", fp_k)).strip_edges().to_lower()
				if fp.is_empty() or fp == "starter_uchi" or seen.has(fp):
					continue
				if tabletop_bridge != null and tabletop_bridge.is_blocked(fp):
					continue
				if harbor_peers.has_method("_is_blocked") and bool(harbor_peers.call("_is_blocked", fp)):
					continue
				var pz := String(pd.get("zone", "outdoors")).strip_edges().to_lower()
				if pz != local_z:
					continue
				seen[fp] = true
				out.append({"id": fp, "name": String(pd.get("name", "旅人")), "kind": "harbor_peer"})
	elif not is_multiplayer_active():
		var partner_nm := db.get_npc_name("starter_uchi") if db != null else "搭档"
		out.append({"id": "starter_uchi", "name": partner_nm, "kind": "home_partner"})
	return out


func open_tabletop_hub(focus_box_id: String = "") -> void:
	_home_box_source.clear()
	if ui_root == null:
		return
	_ensure_tabletop_bridge()
	_sync_tabletop_identity_to_bridge()
	if ugc_registry != null and ugc_registry.list_tabletop_boxes().is_empty():
		ensure_starter_tabletop_box_available()
	ui_root.setup_tabletop(tabletop_bridge, _get_local_tabletop_player_id(), _get_local_tabletop_display_name())
	var tm := ui_root.tabletop_modal
	if tm != null:
		if tm.has_method("set_world_context"):
			tm.call("set_world_context", _current_tabletop_venue(), is_multiplayer_active(), _harbor_tables_by_id.values(), _collect_invitable_tabletop_peers())
		tm.set("pocket_availability_provider", Callable(self, "check_tabletop_box_take_pocket"))
	# If an active table is already running and caller didn't explicitly ask to pick another box:
	# - Jump straight into play ONLY when status is playing/ended (or local view without status).
	# - Keep status == "lobby" in Lobby with active table_id & view injected so host can invite peers & click Start!
	if focus_box_id.is_empty():
		if not _harbor_active_table_id.is_empty() and not _harbor_active_table_view.is_empty():
			if _is_tabletop_view_active_play(_harbor_active_table_view):
				ui_root.open_tabletop_play(_harbor_active_table_id, _harbor_active_table_view, _harbor_active_table_box, true)
				return
			var h_bid := String(_harbor_active_table_view.get("box_id", ""))
			ui_root.open_tabletop_lobby(h_bid)
			var tm_h := ui_root.tabletop_modal
			if tm_h != null:
				tm_h.set("_is_remote_harbor_table", true)
				tm_h.set("_active_table_id", _harbor_active_table_id)
				tm_h.call("update_live_view", _harbor_active_table_view)
			return
		if _tabletop_bridge != null and _tabletop_bridge.has_active_table():
			var tid = tabletop_bridge.get_active_table_id()
			var v = tabletop_bridge.get_view(tid, _get_local_tabletop_player_id())
			var b_id := String(v.get("box_id", ""))
			var b_set: Dictionary = ugc_registry.get_tabletop_box_bundle_set(b_id) if (ugc_registry != null and not b_id.is_empty()) else {}
			var local_sum: Dictionary = tabletop_bridge.get_table_summary(tid)
			var local_st := String(local_sum.get("status", v.get("status", ""))).strip_edges().to_lower()
			if local_st == "lobby":
				ui_root.open_tabletop_lobby(b_id)
				var tm_l := ui_root.tabletop_modal
				if tm_l != null:
					tm_l.set("_is_remote_harbor_table", false)
					tm_l.set("_active_table_id", tid)
					var v_lob = v.duplicate(true)
					v_lob["table_id"] = tid
					v_lob["status"] = "lobby"
					tm_l.call("update_live_view", v_lob)
				return
			ui_root.open_tabletop_play(tid, v, b_set.get("assembled_box", {}) as Dictionary, false)
			return
	ui_root.open_tabletop_lobby(focus_box_id)


func open_home_tabletop_with_partner(box_id: String, game_id: String, play_mode: String = "rules", auto_start: bool = true, rng_seed: int = 0) -> Dictionary:
	## Opens a local home 2-player match with local Hero + partner `starter_uchi`.
	## When `starter_uchi` has no active external Agent lease, offline turns step silently with ZERO fake speech bubbles!
	_ensure_tabletop_bridge()
	_sync_tabletop_identity_to_bridge()
	if box_id == TIDEBRIDGE_BOX_ID_CONST:
		ensure_starter_tabletop_box_available()
	var partner_nm := db.get_npc_name("starter_uchi") if db != null else "搭档"
	var partner_is_agent := _is_partner_controlled_by_external_agent()
	var seats: Array = [
		{"seat_id": "seat_0", "player_id": _get_local_tabletop_player_id(), "display_name": _get_local_tabletop_display_name(), "is_agent": false},
		{"seat_id": "seat_1", "player_id": "starter_uchi", "display_name": partner_nm, "is_agent": partner_is_agent},
	]
	var res = tabletop_bridge.open_table({
		"box_id": box_id,
		"game_id": game_id,
		"play_mode": play_mode,
		"venue": _current_tabletop_venue(),
		"seats": seats,
		"auto_start": auto_start,
		"rng_seed": rng_seed,
	})
	if bool(res.get("ok", false)):
		var tid := String(res["table_id"])
		var b_set := ugc_registry.get_tabletop_box_bundle_set(box_id) if ugc_registry != null else {}
		var view = tabletop_bridge.get_view(tid, _get_local_tabletop_player_id())
		if ui_root != null:
			ui_root.open_tabletop_play(tid, view, b_set.get("assembled_box", {}) as Dictionary, false)
		_sync_harbor_tabletop_overlay_pill()
	return res


func _is_partner_controlled_by_external_agent() -> bool:
	if _resident_gateway == null:
		return false
	if _resident_gateway.has_method("is_resident_ai_online"):
		return bool(_resident_gateway.call("is_resident_ai_online", "starter_uchi"))
	if _resident_gateway.has_method("is_agent_online"):
		return bool(_resident_gateway.call("is_agent_online", "starter_uchi"))
	return false


func step_offline_partner_tabletop_turn(table_id: String = "") -> Dictionary:
	## Gentle deterministic local heuristic for `starter_uchi` when no external Agent lease is active.
	## When `starter_uchi` holds an active online AI lease, yields immediately and notifies `tabletop_turn`.
	## STRICT RED LINE: NEVER emits fake dialogue or speech bubbles!
	if tabletop_bridge == null:
		return {"ok": false, "reason": "no_bridge"}
	var tid = table_id if not table_id.is_empty() else tabletop_bridge.get_active_table_id()
	if _is_partner_controlled_by_external_agent():
		if not tid.is_empty() and resident_gateway != null and resident_gateway.has_method("notify_resident_event"):
			var pv_ag = tabletop_bridge.get_view(tid, "starter_uchi")
			if bool(pv_ag.get("ok", false)) and not bool(pv_ag.get("ended", false)) and bool(pv_ag.get("is_my_turn", false)):
				resident_gateway.call("notify_resident_event", "starter_uchi", "tabletop_turn", {
					"table_id": tid,
					"state_rev": int(pv_ag.get("state_rev", 1)),
					"control_gen": int(pv_ag.get("control_gen", 0)),
					"invite_id": "",
					"seat_id": String(pv_ag.get("my_seat_id", "seat_1")),
					"game_id": String(pv_ag.get("game_id", "")),
					"play_mode": String(pv_ag.get("play_mode", "rules")),
					"phase": String(pv_ag.get("phase", "")),
					"turn_number": int(pv_ag.get("turn_number", 1)),
				}, "high")
		return {"ok": true, "deferred_to_agent": true, "table_id": tid}
	if tid.is_empty():
		return {"ok": false, "reason": "no_active_table"}
	var p_view = tabletop_bridge.get_view(tid, "starter_uchi")
	if not bool(p_view.get("ok", false)) or bool(p_view.get("ended", false)):
		return {"ok": false, "reason": "not_playing"}
	if not bool(p_view.get("is_my_turn", false)):
		return {"ok": false, "reason": "not_partner_turn"}
	var p_seat := String(p_view.get("my_seat_id", "seat_1"))
	var legals: Array = p_view.get("legal_actions", []) as Array if p_view.get("legal_actions") is Array else []
	var rev := int(p_view.get("state_rev", 1))
	var actions_taken: Array[Dictionary] = []

	# Perform up to 1 substantive legal move/roll/card, then cleanly end turn (silent, 0 bubbles!)
	var chosen_act: Dictionary = {}
	for la_v in legals:
		if not (la_v is Dictionary):
			continue
		var la := la_v as Dictionary
		var op := String(la.get("op", ""))
		if op == "move_piece":
			var targs: Array = la.get("targets", []) as Array
			if not targs.is_empty():
				chosen_act = {"op": "move_piece", "seat_id": p_seat, "piece_uid": String(la["piece_uid"]), "to_stop": String(targs[0]), "expected_rev": rev}
				break
		elif op == "roll_dice":
			chosen_act = {"op": "roll_dice", "seat_id": p_seat, "die_id": String(la.get("die_id", "")), "expected_rev": rev}
			break
		elif op == "play_card" and String(la.get("target_kind", "none")) == "none":
			chosen_act = {"op": "play_card", "seat_id": p_seat, "card_uid": String(la.get("card_uid", "")), "expected_rev": rev}
			break
	if not chosen_act.is_empty():
		var r1 = tabletop_bridge.submit_action(tid, chosen_act)
		if bool(r1.get("ok", false)):
			actions_taken.append(r1)
			rev = int(r1.get("state_rev", rev + 1))

	var p_view2 = tabletop_bridge.get_view(tid, "starter_uchi")
	if bool(p_view2.get("ok", false)) and not bool(p_view2.get("ended", false)) and bool(p_view2.get("is_my_turn", false)):
		var end_op := "free_next_turn" if String(p_view2.get("play_mode", "rules")) == "free" else "end_turn"
		var r2 = tabletop_bridge.submit_action(tid, {"op": end_op, "seat_id": p_seat, "expected_rev": int(p_view2.get("state_rev", rev))})
		if bool(r2.get("ok", false)):
			actions_taken.append(r2)

	if ui_root != null and ui_root.is_tabletop_modal_open():
		var h_view = tabletop_bridge.get_view(tid, _get_local_tabletop_player_id())
		ui_root.tabletop_modal.call("update_live_view", h_view)
	return {"ok": true, "table_id": tid, "actions_taken": actions_taken.size(), "silent": true}


func open_harbor_tabletop_from_pocket(box_id: String, game_id: String, play_mode: String = "rules", source_kind: String = "pocket", furn_uid: String = "") -> Dictionary:
	## Confirmed-upload gated Harbor table_open (works in BOTH Harbor outdoors AND Harbor cafe pocket!).
	if harbor_net == null or ugc_registry == null:
		return {"ok": false, "reason": "harbor_not_ready"}
	var bset := ugc_registry.get_tabletop_box_bundle_set(box_id)
	if not bool(bset.get("ok", false)):
		return {"ok": false, "reason": String(bset.get("reason", "box_not_found"))}
	var manifest := bset["manifest"] as Dictionary
	var m_hash := String(bset["manifest_hash"])
	var board := manifest.get("board", {}) as Dictionary
	var sk_hashes: Array = board.get("sketch_bundle_hashes", []) as Array
	var ly_hashes: Array = board.get("layout_bundle_hashes", []) as Array
	var blobs := (bset["blobs"] as Dictionary).duplicate(true)
	var private_rules := {}
	var room: String = harbor_net.current_room_id
	if is_home_multiplayer() and manifest.get("license","play_only") == "play_only":
		blobs.clear()
		m_hash = HomeVisit.Snapshot.add_play_view(bset,blobs)
		if m_hash.is_empty():
			return {"ok":false,"reason":"invalid_play_view"}
		if source_kind == "pocket":
			private_rules = manifest

	var out_status := {"ok": true, "pending_upload": true, "sent_table_open": false}
	harbor_net.ensure_blobs_uploaded(blobs, func(up_res: Dictionary) -> void:
		if not bool(up_res.get("ok", false)):
			out_status["ok"] = false
			out_status["pending_upload"] = false
			out_status["reason"] = String(up_res.get("reason", "blob_upload_failed"))
			if ui_root != null:
				ui_root.show_toast("桌游盒素材上传失败，无法开桌，请稍后重试")
			return
		var sent = room == harbor_net.current_room_id and harbor_net.send_table_open(m_hash, m_hash, game_id, play_mode, source_kind, furn_uid, sk_hashes, ly_hashes, 0, private_rules)
		out_status["pending_upload"] = false
		out_status["sent_table_open"] = sent
	)
	return out_status


func _on_tabletop_open_requested(params: Dictionary) -> void:
	var box_id := String(params.get("box_id", TIDEBRIDGE_BOX_ID_CONST))
	var game_id := String(params.get("game_id", ""))
	var play_mode := String(params.get("play_mode", "rules"))
	var source_kind := String(params.get("source_kind", "pocket"))
	var furn_uid := String(params.get("furn_uid", ""))
	if is_home_multiplayer() and _home_box_source.get("box") == box_id and _home_box_source.get("zone") == multiplayer_zone() and _home_box_source.get("uid","") != "":
		source_kind = "furniture"
		furn_uid = _home_box_source.uid
	_home_box_source.clear()
	if is_multiplayer_active() and harbor_net != null and (harbor_net.is_connected_online() or harbor_net.record_sent_for_test):
		_harbor_table_ui_requested = true
		open_harbor_tabletop_from_pocket(box_id, game_id, play_mode, source_kind, furn_uid)
		return
	open_home_tabletop_with_partner(box_id, game_id, play_mode, true)


func _on_tabletop_join_requested(table_id: String, role: String) -> void:
	if is_multiplayer_active() and harbor_net != null and (harbor_net.is_connected_online() or harbor_net.record_sent_for_test):
		_harbor_table_ui_requested = true
		_begin_harbor_table_box_hydration(table_id)
		harbor_net.send_table_join(table_id, role)
		return
	if tabletop_bridge != null:
		if role == "spectator":
			tabletop_bridge.join_spectator(table_id, _get_local_tabletop_player_id(), _get_local_tabletop_display_name())
		else:
			tabletop_bridge.join_seat(table_id, _get_local_tabletop_player_id(), _get_local_tabletop_display_name(), false)
		var v = tabletop_bridge.get_view(table_id, _get_local_tabletop_player_id())
		if bool(v.get("ok", false)) and ui_root != null:
			ui_root.open_tabletop_play(table_id, v, {}, false)


func _on_tabletop_start_requested(table_id: String) -> void:
	if is_multiplayer_active() and harbor_net != null and (harbor_net.is_connected_online() or harbor_net.record_sent_for_test):
		harbor_net.send_table_start(table_id)
		return
	if tabletop_bridge != null:
		var sr = tabletop_bridge.start_match(table_id, _get_local_tabletop_player_id())
		if bool(sr.get("ok", false)) and ui_root != null:
			var v = tabletop_bridge.get_view(table_id, _get_local_tabletop_player_id())
			ui_root.open_tabletop_play(table_id, v, {}, false)


func _on_tabletop_action_requested(table_id: String, action: Dictionary) -> void:
	if not _harbor_active_table_id.is_empty() and table_id == _harbor_active_table_id and harbor_net != null:
		_harbor_table_control_gen += 1
		if resident_gateway != null and resident_gateway.has_method("notify_harbor_tabletop_takeover"):
			resident_gateway.call("notify_harbor_tabletop_takeover", table_id, _harbor_table_control_gen, true)
		var act_wire := action.duplicate(true)
		act_wire["control_gen"] = _harbor_table_control_gen
		harbor_net.send_table_action(table_id, act_wire)
		return
	if tabletop_bridge == null:
		return
	var res = tabletop_bridge.submit_action(table_id, action)
	var h_view = tabletop_bridge.get_view(table_id, _get_local_tabletop_player_id())
	if ui_root != null and ui_root.is_tabletop_modal_open():
		if not bool(res.get("ok", false)):
			ui_root.tabletop_modal.call("set_status_message", "操作未生效：%s" % String(res.get("error", "")))
		ui_root.tabletop_modal.call("update_live_view", h_view)
	# If it's now offline partner's turn in a local home match, step silently (ZERO fake speech bubbles!)
	if bool(res.get("ok", false)) and not bool(h_view.get("ended", false)) and not bool(h_view.get("is_my_turn", false)):
		step_offline_partner_tabletop_turn(table_id)


func _on_tabletop_leave_requested(table_id: String) -> void:
	if not _harbor_active_table_id.is_empty() and table_id == _harbor_active_table_id and harbor_net != null:
		harbor_net.send_table_leave(table_id)
		_harbor_active_table_id = ""
		_harbor_active_table_view.clear()
		_clear_harbor_table_box()
		_harbor_table_ui_requested = false
		_harbor_table_control_gen = 0
		_harbor_last_notified_turn_key = ""
		_sync_harbor_tabletop_overlay_pill()
		return
	if tabletop_bridge != null and not table_id.is_empty():
		tabletop_bridge.leave_table(table_id, _get_local_tabletop_player_id())
	_sync_harbor_tabletop_overlay_pill()


func _on_tabletop_invite_requested(table_id: String, target_id: String, target_name: String) -> void:
	if is_multiplayer_active() and harbor_net != null and (harbor_net.is_connected_online() or harbor_net.record_sent_for_test):
		var tid := table_id if not table_id.is_empty() else _harbor_active_table_id
		if not tid.is_empty():
			harbor_net.send_table_invite(tid, target_id)
		return
	if tabletop_bridge != null:
		var tid_l = table_id if not table_id.is_empty() else tabletop_bridge.get_active_table_id()
		if not tid_l.is_empty():
			tabletop_bridge.send_invite(tid_l, _get_local_tabletop_player_id(), target_id, target_name)
			if target_id == "starter_uchi":
				tabletop_bridge.join_seat(tid_l, "starter_uchi", target_name, false)
				if ui_root != null:
					ui_root.show_toast("已邀请 %s 入座" % target_name)


func _on_tabletop_takeover_requested(table_id: String, seat_id: String) -> void:
	if not _harbor_active_table_id.is_empty() and table_id == _harbor_active_table_id:
		_harbor_table_control_gen += 1
		if resident_gateway != null and resident_gateway.has_method("notify_harbor_tabletop_takeover"):
			resident_gateway.call("notify_harbor_tabletop_takeover", table_id, _harbor_table_control_gen, true)
	if tabletop_bridge != null and not table_id.is_empty():
		tabletop_bridge.player_takeover_seat(table_id, seat_id)


func _on_tabletop_box_save_requested(save_mode: String, parent_box_id: String, draft_box: Dictionary) -> void:
	if ugc_registry == null:
		return
	var fp := _get_local_tabletop_player_id()
	var nm := _get_local_tabletop_display_name()
	var dk := clock.get_current_day_key() if clock != null else 0
	var save_op := func() -> Dictionary:
		if save_mode == "edit":
			return ugc_registry.update_tabletop_box(parent_box_id, draft_box, fp, dk)
		if save_mode == "remix":
			return ugc_registry.remix_tabletop_box(parent_box_id, draft_box, fp, nm, dk)
		return ugc_registry.register_tabletop_box(draft_box, fp, nm, dk)
	var r: Dictionary = session.commit_op("player", "save_tabletop_box", save_op) as Dictionary if session != null else save_op.call()
	if bool(r.get("ok", false)):
		var saved_id := String(r.get("box_id", draft_box.get("box_id", "")))
		ugc_registry.ensure_tabletop_box_runtime_item(saved_id)
		if ui_root != null:
			ui_root.show_toast("桌游盒已保存")
			ui_root.open_tabletop_lobby(saved_id)
	elif ui_root != null:
		ui_root.show_toast("保存失败：%s" % String(r.get("reason", "格式有误")))


func _on_tabletop_box_copy_requested(src_box_id: String) -> void:
	if ugc_registry == null:
		return
	var new_id := "%s_cp_%d" % [src_box_id.substr(0, 24), Time.get_ticks_msec() % 100000]
	var fp := _get_local_tabletop_player_id()
	var dk := clock.get_current_day_key() if clock != null else 0
	var copy_op := func() -> Dictionary:
		return ugc_registry.copy_tabletop_box(src_box_id, new_id, fp, dk)
	var r: Dictionary = session.commit_op("player", "copy_tabletop_box", copy_op) as Dictionary if session != null else copy_op.call()
	if bool(r.get("ok", false)):
		ugc_registry.ensure_tabletop_box_runtime_item(new_id)
		if ui_root != null:
			ui_root.show_toast("已复制一份桌游盒")
			ui_root.open_tabletop_lobby(new_id)
	elif ui_root != null:
		ui_root.show_toast("该作品许可不支持复制")


func _normalize_tabletop_weather(raw_w: String) -> String:
	var w := raw_w.strip_edges().to_lower()
	if "rain" in w or "storm" in w or "shower" in w:
		return "rain"
	if "snow" in w or "blizzard" in w:
		return "snow"
	if "wind" in w or "leaf" in w or "leaves" in w or "sakura" in w:
		return "breeze"
	return "clear"


func _resolve_tabletop_time_phase() -> String:
	var dt: Dictionary = harbor_excursion.get_harbor_datetime() if (is_on_harbor() and harbor_excursion != null) else (clock.get_datetime() if clock != null else {})
	var hr := int(dt.get("hour", 12))
	if hr >= 5 and hr < 9:
		return "dawn"
	if hr >= 9 and hr < 17:
		return "day"
	if hr >= 17 and hr < 20:
		return "dusk"
	return "night"


func _resolve_tabletop_tide_phase() -> String:
	var dt: Dictionary = harbor_excursion.get_harbor_datetime() if (is_on_harbor() and harbor_excursion != null) else (clock.get_datetime() if clock != null else {})
	var hr := int(dt.get("hour", 12))
	var mod6 := hr % 6
	if mod6 == 0 or mod6 == 1:
		return "high"
	if mod6 == 3 or mod6 == 4:
		return "low"
	return "mid"


func push_tabletop_world_event(evt_type: String, payload: Dictionary = {}) -> Dictionary:
	var res := {"ok": true, "delivered_count": 0}
	if _tabletop_bridge != null and _tabletop_bridge.has_active_table():
		var full_p := payload.duplicate(true)
		full_p["actor_fp"] = _get_local_tabletop_player_id()
		full_p["zone"] = _current_tabletop_venue()
		res = tabletop_bridge.push_world_event(evt_type, full_p)
		if ui_root != null and ui_root.is_tabletop_modal_open() and tabletop_bridge.has_active_table():
			ui_root.tabletop_modal.call("update_live_view", tabletop_bridge.get_view(tabletop_bridge.get_active_table_id(), _get_local_tabletop_player_id()))
	if is_multiplayer_active() and not _harbor_active_table_id.is_empty() and harbor_net != null and (harbor_net.is_connected_online() or harbor_net.record_sent_for_test):
		harbor_net.send_table_world_evt(evt_type, payload, _harbor_active_table_id)
	return res


func _on_harbor_tables_snapshot(tables: Array) -> void:
	_harbor_tables_by_id.clear()
	for tv in tables:
		if tv is Dictionary:
			var td := (tv as Dictionary).duplicate(true)
			var tid := String(td.get("table_id", ""))
			if not tid.is_empty():
				_harbor_tables_by_id[tid] = td
	if ui_root != null and ui_root.outdoor_decor_ui != null and ui_root.outdoor_decor_ui.is_open:
		ui_root.outdoor_decor_ui.refresh()
	if ui_root != null and ui_root.decor_ui != null and ui_root.decor_ui.is_open:
		ui_root.decor_ui.refresh()
	_sync_all_home_runtime_occupied_uids()
	_sync_harbor_tabletop_overlay_pill()


func _on_harbor_table_opened_or_updated(table: Dictionary) -> void:
	var tid := String(table.get("table_id", ""))
	if not tid.is_empty():
		_harbor_tables_by_id[tid] = table.duplicate(true)
	if ui_root != null and ui_root.is_tabletop_modal_open() and ui_root.tabletop_modal != null and ui_root.tabletop_modal.has_method("set_world_context"):
		ui_root.tabletop_modal.call("set_world_context", _current_tabletop_venue(), is_multiplayer_active(), _harbor_tables_by_id.values(), _collect_invitable_tabletop_peers())
	if ui_root != null and ui_root.outdoor_decor_ui != null and ui_root.outdoor_decor_ui.is_open:
		ui_root.outdoor_decor_ui.refresh()
	if ui_root != null and ui_root.decor_ui != null and ui_root.decor_ui.is_open:
		ui_root.decor_ui.refresh()
	_sync_all_home_runtime_occupied_uids()
	_sync_harbor_tabletop_overlay_pill()


func _on_harbor_table_closed(msg: Dictionary) -> void:
	var tid := String(msg.get("table_id", ""))
	_harbor_tables_by_id.erase(tid)
	_remove_harbor_pending_invites_for_table(tid)
	if _harbor_table_hydrate_tid == tid:
		_clear_harbor_table_box()
	if ui_root != null and ui_root.outdoor_decor_ui != null and ui_root.outdoor_decor_ui.is_open:
		ui_root.outdoor_decor_ui.refresh()
	if ui_root != null and ui_root.decor_ui != null and ui_root.decor_ui.is_open:
		ui_root.decor_ui.refresh()
	_sync_all_home_runtime_occupied_uids()
	if _harbor_active_table_id == tid:
		_harbor_active_table_id = ""
		_harbor_active_table_view.clear()
		_harbor_table_ui_requested = false
		_harbor_table_control_gen = 0
		_harbor_last_notified_turn_key = ""
		if resident_gateway != null and resident_gateway.has_method("notify_resident_event"):
			resident_gateway.call("notify_resident_event", "clover", "tabletop_ended", {
				"table_id": tid,
				"reason": String(msg.get("reason", "closed")),
			})
		if ui_root != null and ui_root.is_tabletop_modal_open():
			if ui_root.tabletop_modal != null:
				ui_root.tabletop_modal.set("_active_table_id", "")
				ui_root.tabletop_modal.set("_active_view", {})
				ui_root.tabletop_modal.set("_is_remote_harbor_table", false)
			ui_root.open_tabletop_lobby()
			ui_root.show_toast("海港桌局已结束")
	_sync_harbor_tabletop_overlay_pill()


static func _extract_harbor_view_seat_key(view: Dictionary) -> String:
	return _tabletop_schema_script().normalize_seat_key(view.get("my_seat_key", view.get("my_seat_id", null)))


static func _is_tabletop_view_active_play(view: Dictionary, my_seat_key: String = "") -> bool:
	var v_status := String(view.get("status", "")).strip_edges().to_lower()
	if not v_status.is_empty():
		return v_status in ["playing", "ended"]
	var v_rev := int(view.get("state_rev", 0))
	var v_role := String(view.get("viewer_role", "")).strip_edges().to_lower()
	var s_key := my_seat_key if not my_seat_key.is_empty() else _extract_harbor_view_seat_key(view)
	var v_in_table := (not s_key.is_empty()) or (v_role == "spectator")
	return v_rev > 0 and v_in_table


func _on_harbor_table_view_received(view: Dictionary) -> void:
	if is_home_multiplayer():
		home_visit.facts["桌游"] = true
	var norm_view = _tabletop_schema_script().normalize_wire_view(view)
	var tid := String(norm_view.get("table_id", ""))
	if tid.is_empty():
		return
	var previous_box := _harbor_active_table_box
	var previous_tid := _harbor_active_table_id
	_harbor_active_table_id = tid
	_harbor_active_table_view = norm_view
	var my_seat_key := _extract_harbor_view_seat_key(norm_view)
	var my_fp_l := String(harbor_identity.fp_id).strip_edges().to_lower() if harbor_identity != null else ""
	if norm_view.get("seats") is Array:
		for sv in (norm_view["seats"] as Array):
			if not (sv is Dictionary):
				continue
			var sd := sv as Dictionary
			var s_fp := String(sd.get("fp_id", "")).strip_edges().to_lower()
			var s_key = _tabletop_schema_script().normalize_seat_key(sd.get("seat_key", sd.get("seat_id", null)))
			if (not my_fp_l.is_empty() and s_fp == my_fp_l) or (not my_seat_key.is_empty() and s_key == my_seat_key):
				var srv_cg := int(sd.get("control_gen", 0))
				if srv_cg > _harbor_table_control_gen:
					_harbor_table_control_gen = srv_cg
				break
	_begin_harbor_table_box_hydration(tid)
	if ui_root != null:
		var pet_collapsed = tabletop_bridge != null and tabletop_bridge.is_desktop_pet_collapsed()
		var v_status := String(_harbor_active_table_view.get("status", "")).strip_edges().to_lower()
		var is_active_play := _is_tabletop_view_active_play(_harbor_active_table_view, my_seat_key)
		if ui_root.is_tabletop_modal_open():
			var tm_open := ui_root.tabletop_modal
			if tm_open != null and tm_open.has_method("set_world_context"):
				tm_open.call("set_world_context", _current_tabletop_venue(), is_multiplayer_active(), _harbor_tables_by_id.values(), _collect_invitable_tabletop_peers())
			var cur_mode := String(tm_open.get("screen_mode")) if tm_open != null else ""
			var changed_box := previous_tid != tid or not is_same(previous_box, _harbor_active_table_box)
			if is_active_play and (cur_mode == "lobby" or (cur_mode == "play" and changed_box)):
				ui_root.open_tabletop_play(tid, _harbor_active_table_view, _harbor_active_table_box, true)
			elif tm_open != null:
				tm_open.set("_is_remote_harbor_table", true)
				tm_open.call("update_live_view", _harbor_active_table_view)
		elif _harbor_table_ui_requested and not pet_collapsed:
			if is_active_play:
				ui_root.open_tabletop_play(tid, _harbor_active_table_view, _harbor_active_table_box, true)
			elif v_status == "lobby":
				ui_root.open_tabletop_lobby(String(_harbor_active_table_view.get("box_id", "")))
				var tm_lob := ui_root.tabletop_modal
				if tm_lob != null:
					if tm_lob.has_method("set_world_context"):
						tm_lob.call("set_world_context", _current_tabletop_venue(), is_multiplayer_active(), _harbor_tables_by_id.values(), _collect_invitable_tabletop_peers())
					tm_lob.set("_is_remote_harbor_table", true)
					tm_lob.set("_active_table_id", tid)
					tm_lob.call("update_live_view", _harbor_active_table_view)
	if resident_gateway != null and bool(_harbor_active_table_view.get("is_my_turn", false)) and not bool(_harbor_active_table_view.get("ended", false)):
		var rev_i := int(_harbor_active_table_view.get("state_rev", 0))
		var t_key := "%s:%d" % [tid, rev_i]
		if t_key != _harbor_last_notified_turn_key:
			_harbor_last_notified_turn_key = t_key
			var turn_payload := {
				"table_id": tid,
				"state_rev": rev_i,
				"control_gen": _harbor_table_control_gen,
				"seat_id": my_seat_key,
				"game_id": String(_harbor_active_table_view.get("game_id", "")),
				"play_mode": String(_harbor_active_table_view.get("play_mode", "")),
				"phase": String(_harbor_active_table_view.get("phase", "")),
				"legal_action_count": (_harbor_active_table_view.get("legal_actions", []) as Array).size() if _harbor_active_table_view.get("legal_actions") is Array else 0,
			}
			if resident_gateway.has_method("ingest_harbor_tabletop_event"):
				resident_gateway.call("ingest_harbor_tabletop_event", "table_turn_mine", turn_payload)
			if resident_gateway.has_method("notify_resident_event"):
				resident_gateway.call("notify_resident_event", "clover", "tabletop_turn", turn_payload)
	_sync_harbor_tabletop_overlay_pill()


func _on_harbor_table_action_ack(msg: Dictionary) -> void:
	if not bool(msg.get("ok", true)) and ui_root != null and ui_root.is_tabletop_modal_open():
		ui_root.tabletop_modal.call("set_status_message", "操作未生效：%s" % String(msg.get("error", "")))


func _on_harbor_table_left(table_id: String) -> void:
	if _harbor_table_hydrate_tid == table_id:
		_clear_harbor_table_box()
	if _harbor_active_table_id == table_id:
		_harbor_active_table_id = ""
		_harbor_active_table_view.clear()
		_harbor_table_ui_requested = false
		_harbor_table_control_gen = 0
		_harbor_last_notified_turn_key = ""
	_sync_harbor_tabletop_overlay_pill()


func _on_harbor_table_invited(msg: Dictionary) -> void:
	var from_fp := String(msg.get("from_fp", "")).strip_edges().to_lower()
	if tabletop_bridge != null and tabletop_bridge.is_blocked(from_fp):
		return
	var tbl: Dictionary = msg.get("table", {}) as Dictionary if msg.get("table") is Dictionary else {}
	var tid := String(msg.get("table_id", tbl.get("table_id", ""))).strip_edges()
	var inv_id := "hinv_%s_%s" % [tid, from_fp]
	var inv := {
		"invite_id": inv_id,
		"table_id": tid,
		"from_fp": from_fp,
		"from_id": from_fp,
		"from_name": String(msg.get("from_name", "旅人")),
		"title": String(tbl.get("title", "桌游")),
		"box_title": String(tbl.get("title", "桌游")),
		"game_id": String(tbl.get("game_id", "")),
		"play_mode": String(tbl.get("play_mode", "rules")),
		"zone": String(tbl.get("zone", "outdoors")),
		"venue": "harbor_cafe_pocket" if String(tbl.get("zone", "outdoors")) == "cafe" else "harbor_outdoor",
		"status": "pending",
		"harbor_online": true,
	}
	var updated_existing := false
	for idx in range(_harbor_pending_table_invites.size()):
		if String(_harbor_pending_table_invites[idx].get("invite_id", "")) == inv_id:
			_harbor_pending_table_invites[idx] = inv
			updated_existing = true
			break
	if not updated_existing:
		_harbor_pending_table_invites.append(inv)
		while _harbor_pending_table_invites.size() > 16:
			_harbor_pending_table_invites.remove_at(0)
	if resident_gateway != null:
		if resident_gateway.has_method("ingest_harbor_tabletop_event"):
			resident_gateway.call("ingest_harbor_tabletop_event", "table_invite", inv)
		if resident_gateway.has_method("notify_resident_event"):
			resident_gateway.call("notify_resident_event", "clover", "tabletop_invite", inv)
	if ui_root != null and ui_root.harbor_overlay != null:
		ui_root.harbor_overlay.set_pending_tabletop_invite(inv)


func _remove_harbor_pending_invites_for_table(table_id: String) -> void:
	if table_id.is_empty():
		return
	var kept: Array[Dictionary] = []
	for iv in _harbor_pending_table_invites:
		if String(iv.get("table_id", "")) != table_id:
			kept.append(iv)
	_harbor_pending_table_invites = kept


func _clear_harbor_table_box() -> void:
	_harbor_active_table_box = {}
	_harbor_table_hydrate_tid = ""
	_harbor_table_hydrate_manifest_hash = ""
	_harbor_table_hydrate_needed.clear()


func _begin_harbor_table_box_hydration(table_id: String) -> void:
	if harbor_net == null or table_id.is_empty():
		return
	if not _harbor_active_table_id.is_empty() and _harbor_active_table_id != table_id:
		return
	var meta := _harbor_tables_by_id.get(table_id, {}) as Dictionary
	var view := _harbor_active_table_view if _harbor_active_table_id == table_id else {}
	# 公开清单的哈希包含权限字段，本地组装时会去掉这些字段。
	var m_hash := String(view.get("manifest_hash", meta.get("manifest_hash", view.get("box_version_hash", "")))).strip_edges()
	if _harbor_table_hydrate_tid == table_id and _harbor_table_hydrate_manifest_hash == m_hash:
		if not _harbor_table_hydrate_needed.is_empty():
			_try_assemble_hydrated_harbor_table_box()
		return
	_clear_harbor_table_box()
	_harbor_table_hydrate_tid = table_id
	_harbor_table_hydrate_manifest_hash = m_hash
	if m_hash.is_empty():
		return
	# Fast local match against starter or ugc_registry
	var st_pk = _tabletop_starter_script().load_tidebridge_packed()
	if bool(st_pk.get("ok", false)) and String(st_pk.get("manifest_hash", "")) == m_hash:
		_harbor_active_table_box = _tabletop_starter_script().load_tidebridge_full_box()
		return
	if ugc_registry != null:
		for bv in ugc_registry.list_tabletop_boxes():
			if bv is Dictionary and String((bv as Dictionary).get("manifest_hash", "")) == m_hash:
				var bs := ugc_registry.get_tabletop_box_bundle_set(String((bv as Dictionary).get("box_id", "")))
				if bool(bs.get("ok", false)):
					_harbor_active_table_box = (bs["assembled_box"] as Dictionary).duplicate(true)
					return
	_harbor_table_hydrate_needed[m_hash] = true
	_add_harbor_table_bundle_hashes(view if view.has("manifest_hash") else meta)
	_try_assemble_hydrated_harbor_table_box()


func _add_harbor_table_bundle_hashes(source: Dictionary) -> void:
	for arr_k in ["sketch_bundle_hashes", "layout_bundle_hashes"]:
		var arr_v: Variant = source.get(arr_k, [])
		if arr_v is Array:
			for h_v in (arr_v as Array):
				var hs := String(h_v).strip_edges()
				if not hs.is_empty():
					_harbor_table_hydrate_needed[hs] = true


func _on_harbor_table_blob_ready(bhash: String, _data: Dictionary) -> void:
	if _harbor_table_hydrate_needed.is_empty() or not _harbor_table_hydrate_needed.has(bhash):
		return
	_try_assemble_hydrated_harbor_table_box()
	if not _harbor_active_table_box.is_empty() and ui_root != null and ui_root.is_tabletop_modal_open() and _harbor_active_table_id == _harbor_table_hydrate_tid:
		if _is_tabletop_view_active_play(_harbor_active_table_view):
			ui_root.open_tabletop_play(_harbor_active_table_id, _harbor_active_table_view, _harbor_active_table_box, true)
		elif ui_root.tabletop_modal != null:
			ui_root.tabletop_modal.set("_selected_box_assembled", _harbor_active_table_box.duplicate(true))
			ui_root.tabletop_modal.call("update_live_view", _harbor_active_table_view)


func _try_assemble_hydrated_harbor_table_box() -> void:
	if harbor_net == null or _harbor_table_hydrate_manifest_hash.is_empty():
		return
	var man: Dictionary = {}
	if harbor_net.has_cached_blob(_harbor_table_hydrate_manifest_hash):
		man = harbor_net.get_cached_blob(_harbor_table_hydrate_manifest_hash)
		if man.get("board") is Dictionary:
			_add_harbor_table_bundle_hashes(man.board)
	var missing: Array[String] = []
	for h in _harbor_table_hydrate_needed:
		if not harbor_net.has_cached_blob(h):
			missing.append(h)
	if not missing.is_empty():
		for mh in missing:
			harbor_net.fetch_blob(mh)
		return
	var lookup := {}
	for h in _harbor_table_hydrate_needed:
		if h != _harbor_table_hydrate_manifest_hash:
			lookup[h] = harbor_net.get_cached_blob(h)
	var asm = _tabletop_schema_script().assemble_box_from_bundles(man, lookup)
	if not bool(asm.get("ok", false)):
		push_error("tabletop_assembly_failed table=%s manifest=%s reason=%s" % [
			_harbor_table_hydrate_tid, _harbor_table_hydrate_manifest_hash, asm.get("error", "invalid_box")])
		_clear_harbor_table_box()
		return
	_harbor_active_table_box = asm["box"]
	if is_home_multiplayer():
		var viewer := "" if man.get("license") == "play_only" else _get_local_tabletop_player_id()
		_harbor_active_table_box = _tabletop_schema_script().strip_edit_source_for_play(_harbor_active_table_box, viewer)
	_harbor_table_hydrate_needed.clear()


func is_harbor_tabletop_online() -> bool:
	return is_multiplayer_active() and harbor_net != null and (harbor_net.is_connected_online() or harbor_net.record_sent_for_test)


func get_harbor_tabletop_state() -> Dictionary:
	var tbls: Array[Dictionary] = []
	for tk in _harbor_tables_by_id.keys():
		var td := _harbor_tables_by_id[tk] as Dictionary
		var host_fp := String(td.get("host_fp", "")).strip_edges().to_lower()
		if tabletop_bridge != null and tabletop_bridge.is_blocked(host_fp):
			continue
		tbls.append(td.duplicate(true))
	return {
		"connected": is_harbor_tabletop_online(),
		"tables": tbls,
		"active_table_id": _harbor_active_table_id,
		"active_view": _harbor_active_table_view.duplicate(true),
		"pending_invites": _harbor_pending_table_invites.duplicate(true),
		"control_gen": _harbor_table_control_gen,
	}


func harbor_agent_join_table(table_id: String, role: String = "seat") -> Dictionary:
	if not is_harbor_tabletop_online():
		return {"ok": false, "error": "harbor_offline"}
	var wire_role := "spectator" if role == "spectator" else "player"
	_begin_harbor_table_box_hydration(table_id)
	var sent = harbor_net.send_table_join(table_id, wire_role)
	return {"ok": sent, "table_id": table_id, "role": role, "harbor_online": true, "sent": sent}


func harbor_agent_respond_invite(invite_id: String, accept: bool, role: String = "seat") -> Dictionary:
	var found_idx := -1
	for i in range(_harbor_pending_table_invites.size()):
		if String(_harbor_pending_table_invites[i].get("invite_id", "")) == invite_id:
			found_idx = i
			break
	if found_idx < 0:
		return {"ok": false, "error": "invite_not_found"}
	var inv := _harbor_pending_table_invites[found_idx].duplicate(true)
	_harbor_pending_table_invites.remove_at(found_idx)
	var tid := String(inv.get("table_id", ""))
	if not accept:
		return {"ok": true, "invite_id": invite_id, "table_id": tid, "accepted": false, "harbor_online": true}
	var jr := harbor_agent_join_table(tid, role)
	jr["invite_id"] = invite_id
	jr["accepted"] = true
	return jr


func harbor_agent_start_table(table_id: String) -> Dictionary:
	if not is_harbor_tabletop_online():
		return {"ok": false, "error": "harbor_offline"}
	var sent = harbor_net.send_table_start(table_id)
	return {"ok": sent, "table_id": table_id, "harbor_online": true, "sent": sent}


func harbor_agent_leave_table(table_id: String) -> Dictionary:
	if not is_harbor_tabletop_online():
		return {"ok": false, "error": "harbor_offline"}
	var sent = harbor_net.send_table_leave(table_id)
	if _harbor_active_table_id == table_id:
		_harbor_active_table_id = ""
		_harbor_active_table_view.clear()
		_clear_harbor_table_box()
		_harbor_table_control_gen = 0
		_harbor_last_notified_turn_key = ""
	_sync_harbor_tabletop_overlay_pill()
	return {"ok": sent, "table_id": table_id, "harbor_online": true, "sent": sent}


func harbor_agent_invite_table(table_id: String, target_fp: String) -> Dictionary:
	if not is_harbor_tabletop_online():
		return {"ok": false, "error": "harbor_offline"}
	if tabletop_bridge != null and tabletop_bridge.is_blocked(target_fp):
		return {"ok": false, "error": "peer_blocked"}
	var sent = harbor_net.send_table_invite(table_id, target_fp)
	return {"ok": sent, "table_id": table_id, "target_fp": target_fp, "harbor_online": true, "sent": sent}


func harbor_agent_act_table(table_id: String, action: Dictionary) -> Dictionary:
	if not is_harbor_tabletop_online():
		return {"ok": false, "error": "harbor_offline"}
	var req_gen := int(action.get("control_gen", -1))
	if req_gen < _harbor_table_control_gen:
		return {"ok": false, "error": "preempted_by_player", "current_control_gen": _harbor_table_control_gen}
	var sent = harbor_net.send_table_action(table_id, action)
	return {"ok": sent, "table_id": table_id, "harbor_online": true, "sent": sent, "control_gen": _harbor_table_control_gen}


func _on_harbor_tabletop_reopen_requested() -> void:
	_harbor_table_ui_requested = true
	open_tabletop_hub()


func _on_harbor_tabletop_invite_response(table_id: String, accept: bool, role: String) -> void:
	_remove_harbor_pending_invites_for_table(table_id)
	if accept and not table_id.is_empty():
		_harbor_table_ui_requested = true
		_on_tabletop_join_requested(table_id, role)


func _sync_harbor_tabletop_overlay_pill() -> void:
	if ui_root == null or ui_root.harbor_overlay == null:
		return
	var lbl := ""
	if not _harbor_active_table_id.is_empty() and not _harbor_active_table_view.is_empty():
		lbl = String(_harbor_active_table_view.get("title", _harbor_active_table_view.get("game_title", "海港桌游")))
	elif _tabletop_bridge != null and _tabletop_bridge.has_active_table():
		var sm = tabletop_bridge.get_table_summary()
		lbl = String(sm.get("box_title", "桌游"))
	ui_root.harbor_overlay.set_active_tabletop_label(lbl)


func _on_room_draft_discard_requested(draft_id: String) -> void:
	if home == null or home.renovation == null or session == null:
		return
	var res := session.commit_op("player", "discard_room_draft", func() -> Dictionary:
		return home.renovation.discard_room_draft("player", draft_id)
	)
	if _interior_stage != null and _interior_stage.has_method("clear_room_draft_preview"):
		_interior_stage.call("clear_room_draft_preview")
	_last_previewed_room_draft_id = ""
	if bool(res.get("ok", false)):
		ValleyPocketUiTheme.play_sfx("close", self)
		if ui_root != null:
			ui_root.show_toast("已舍弃该房间布置草案")
			ui_root.refresh_all_views()
