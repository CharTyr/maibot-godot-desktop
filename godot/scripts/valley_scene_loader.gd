extends Node3D
class_name ValleySceneLoader
## Slim zero-_process forwarding facade preserving live Isle atmosphere mirror fields,
## character_registry, window_shaft_mat, and ValleyBlockMaterialBinder delegation
## without Legacy V2 ValleyCapabilityBus, MultiMesh, hydration, or BubbleLayout overhead.

const SOLID_RAIN_CANOPY_BLOCKS: Array[String] = ValleyBlockMaterialBinder.SOLID_RAIN_CANOPY_BLOCKS

var catalog: ValleyCatalog = null
var _character_registry: ValleyCharacterRegistry = null
var character_registry: ValleyCharacterRegistry:
	get:
		if _character_registry == null and catalog != null:
			_character_registry = ValleyCharacterRegistry.get_shared(catalog)
		return _character_registry
	set(v):
		_character_registry = v
var window_shaft_mat: ShaderMaterial = null
var capability_bus = null

# Atmosphere & scene mirror fields shared with IsleKernel, IsleInteriorStage, ValleyNature & ValleyResidentActor.
var outdoor_biome: String = "meadow_summer"
var transient_weather_base: String = ""
var scene_weather: String = "clear_pollen"
var is_indoor_scene: bool = false
var room_spec: Dictionary = {}
var current_scene_path: String = ""

var last_time_preset: int = 0
var visual_preview_active: bool = false
var last_dusk_w: float = 0.0
var last_night_w: float = 0.0
var last_sun_dir_to_light: Vector3 = Vector3(0.34, 0.79, 0.51).normalized()
var last_weather_id: String = "clear_pollen"
var light_budget_focus_pos: Vector3 = Vector3.ZERO
var has_terrain_grid: bool = false
var hud_bubble_delegate: bool = true

# Empty compatibility collections for shared readers (ValleyNature, UgcContextChemistry, ValleyResidentGateway).
var outdoor_buildings: Array[Dictionary] = []
var spawned_records: Array[Dictionary] = []
var night_point_lights: Array[Dictionary] = []
var always_point_lights: Array[Dictionary] = []
var resident_actors: Array[ValleyResidentActor] = []
var resident_mats: Array[ShaderMaterial] = []


func setup(p_catalog: ValleyCatalog) -> void:
	catalog = p_catalog
	if window_shaft_mat == null:
		window_shaft_mat = ShaderMaterial.new()
		window_shaft_mat.shader = load("res://shaders/window_light_shaft.gdshader")
		window_shaft_mat.render_priority = 4


func clear_scene() -> void:
	reset_mirror_state()


func reset_mirror_state() -> void:
	outdoor_biome = "meadow_summer"
	transient_weather_base = ""
	scene_weather = "clear_pollen"
	is_indoor_scene = false
	room_spec = {}
	current_scene_path = ""
	last_time_preset = 0
	visual_preview_active = false
	last_dusk_w = 0.0
	last_night_w = 0.0
	last_weather_id = "clear_pollen"
	light_budget_focus_pos = Vector3.ZERO


static func bind_block_materials_with_catalog(
	catalog_ref: ValleyCatalog,
	node: Node,
	glass_mode: String,
	remap_dict: Dictionary,
	is_ghost: bool,
	lamp_off: bool = false
) -> void:
	ValleyBlockMaterialBinder.bind_block_materials_with_catalog(catalog_ref, node, glass_mode, remap_dict, is_ghost, lamp_off)


func bind_block_materials(node: Node, glass_mode: String, remap_dict: Dictionary, is_ghost: bool) -> void:
	ValleyBlockMaterialBinder.bind_block_materials_with_catalog(catalog, node, glass_mode, remap_dict, is_ghost, false)


static func logical_transform(rec: Dictionary) -> Transform3D:
	return ValleyBlockMaterialBinder.logical_transform(rec)


func apply_continuous_lights(dusk_w: float, night_w: float, weather_id: String, sun_dir_to_light: Vector3) -> void:
	last_dusk_w = dusk_w
	last_night_w = night_w
	last_weather_id = weather_id
	last_sun_dir_to_light = sun_dir_to_light


func update_light_budget_focus(focus_pos: Vector3) -> void:
	light_budget_focus_pos = focus_pos


func sync_residents_to_camera(_pitch_deg: float, _yaw_deg: float) -> void:
	pass


func _enforce_light_visibility_and_cluster_budget() -> void:
	pass
