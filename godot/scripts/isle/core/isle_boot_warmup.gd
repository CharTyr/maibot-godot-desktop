extends Node
## Bottom-up leaf-first GDScript compilation prewarmer for MaiValley Isle boot.
## Prewarms the 7 startup-core architecture hubs sequentially before loading IsleKernel so
## GDScriptParser avoids nested recursive AST arena spikes while keeping deferred subsystems
## (interior stage, resident gateway, desktop pet mode) off the cold/warm boot critical path.

const LEAF_POST_ORDER: Array[String] = [
	"res://scripts/isle/facilities/isle_onboarding.gd",
	"res://scripts/isle/world/isle_world_props.gd",
	"res://scripts/isle/social/isle_villagers.gd",
	"res://scripts/isle/world/isle_item_model_forge.gd",
	"res://scripts/isle/player/isle_player_controller.gd",
	"res://scripts/isle/agents/isle_hero_life.gd",
	"res://scripts/isle/ui/isle_ui_root.gd",
]

# On single-threaded Web, give input and the Millennium Terminal animation a turn between
# heavy GDScript parses by loading the heaviest startup modules in bottom-up topological order.
# Strictly excludes DEFERRED_SUBSYSTEMS (interior_stage, resident_gateway, desktop_pet_mode,
# room_shell_builder, isle_voxel_tool_motion) so deferred subsystems stay uncached at boot.
const WEB_FRAME_ORDER: Array[String] = [
	"res://scripts/isle/core/isle_content_db.gd",
	"res://scripts/voxel_character/voxel_wardrobe.gd",
	"res://scripts/voxel_character/voxel_patterns.gd",
	"res://scripts/voxel_character/voxel_paint_book.gd",
	"res://scripts/voxel_character/voxel_recipe_bridge.gd",
	"res://scripts/voxel_character/voxel_portrait_baker.gd",
	"res://scripts/valley_character_maker.gd",
	"res://scripts/isle/player/isle_closet.gd",
	"res://scripts/isle/activities/isle_procedural_cooking.gd",
	"res://scripts/isle/activities/isle_food_ecology.gd",
	"res://scripts/isle/player/isle_pockets.gd",
	"res://scripts/isle/meta/isle_nook_miles.gd",
	"res://scripts/isle/world/isle_tile_map.gd",
	"res://scripts/isle/activities/isle_bugs.gd",
	"res://scripts/isle/activities/isle_habitats.gd",
	"res://scripts/isle/facilities/isle_shop.gd",
	"res://scripts/isle/facilities/isle_cabin.gd",
	"res://scripts/isle/world/isle_room_layout.gd",
	"res://scripts/isle/world/isle_interior_specs.gd",
	"res://scripts/isle/facilities/isle_house_blueprint.gd",
	"res://scripts/isle/facilities/isle_onboarding.gd",
	"res://scripts/isle/activities/isle_trees.gd",
	"res://scripts/isle/facilities/isle_house_renovation.gd",
	"res://scripts/isle/facilities/isle_home.gd",
	"res://scripts/isle/activities/isle_designs.gd",
	"res://scripts/isle/activities/isle_diy.gd",
	"res://scripts/isle/world/isle_tile_nav.gd",
	"res://scripts/isle/activities/isle_diving.gd",
	"res://scripts/isle/activities/isle_fishing.gd",
	"res://scripts/isle/activities/isle_flower_genetics.gd",
	"res://scripts/valley_toybox_sfx.gd",
	"res://scripts/isle/activities/isle_gyroids.gd",
	"res://scripts/ugc_procedural_asset_builder.gd",
	"res://scripts/isle/world/isle_critter_3d_sculpt.gd",
	"res://scripts/isle/world/isle_critter_sea_3d.gd",
	"res://scripts/isle/world/isle_critter_pixel_canvas.gd",
	"res://scripts/isle/world/isle_critter_bug_art.gd",
	"res://scripts/isle/world/isle_critter_fish_art.gd",
	"res://scripts/isle/world/isle_critter_sea_art.gd",
	"res://scripts/isle/world/isle_tool_sprite_atlas.gd",
	"res://scripts/isle/world/isle_critter_sprite_forge.gd",
	"res://scripts/isle/world/isle_critter_bug_3d.gd",
	"res://scripts/isle/world/isle_plant_3d.gd",
	"res://scripts/isle/world/isle_seasonal_model_forge.gd",
	"res://scripts/isle/world/isle_voxel_tool_forge.gd",
	"res://scripts/valley_prop_forge.gd",
	"res://scripts/voxel_character/voxel_actor_rig.gd",
	"res://scripts/isle/world/isle_item_model_forge.gd",
	"res://scripts/isle/world/isle_terrain_chunks.gd",
	"res://scripts/isle/world/isle_tree_3d.gd",
	"res://scripts/isle/world/isle_voxel_blocks.gd",
	"res://scripts/isle/world/isle_world_props.gd",
	"res://scripts/isle/activities/isle_rocks_and_dig.gd",
	"res://scripts/isle/world/isle_landform.gd",
	"res://scripts/isle/world/isle_island_gen.gd",
	"res://scripts/isle/activities/isle_terraforming.gd",
	"res://scripts/isle/core/isle_homes_store.gd",
	"res://scripts/isle/social/isle_villagers.gd",
	"res://scripts/isle/core/isle_indoor_world.gd",
	"res://scripts/isle/ui/isle_cabin_ui.gd",
	"res://scripts/isle/agents/isle_hero_life.gd",
	"res://scripts/isle/agents/isle_ugc_registry.gd",
	"res://scripts/isle/player/isle_motor.gd",
	"res://scripts/isle/agents/isle_villager_autonomy.gd",
	"res://scripts/isle/core/isle_housing.gd",
	"res://scripts/isle/core/isle_session.gd",
	"res://scripts/isle/world/isle_tour_island_gen.gd",
	"res://scripts/isle/facilities/isle_mystery_tour.gd",
	"res://scripts/isle/facilities/isle_nook_stop.gd",
	"res://scripts/isle/facilities/isle_seasonal_events.gd",
	"res://scripts/isle/facilities/isle_visitors.gd",
	"res://scripts/isle/player/isle_camera_rig.gd",
	"res://scripts/isle/player/isle_resident_mover.gd",
	"res://scripts/isle/player/isle_player_controller.gd",
	"res://scripts/isle/tabletop/isle_tabletop_schema.gd",
	"res://scripts/isle/social/isle_home_snapshot.gd",
	"res://scripts/isle/social/isle_home_ops.gd",
	"res://scripts/isle/social/isle_home_visit.gd",
	"res://scripts/isle/ui/isle_context_menu.gd",
	"res://scripts/isle/ui/isle_harbor_overlay.gd",
	"res://scripts/isle/ui/isle_hud.gd",
	"res://scripts/isle/ui/isle_world_bubble_overlay.gd",
	"res://scripts/isle/ui/isle_ui_root.gd",
	"res://scripts/isle/world/isle_item_thumb_baker.gd",
	"res://scripts/valley_midi_sequencer.gd",
	# Remaining scripts isle_kernel.gd would otherwise compile inside its own load.
	"res://scripts/isle/activities/isle_build_materials.gd",
	"res://scripts/isle/activities/isle_sky_gifts.gd",
	"res://scripts/isle/activities/isle_terraform_strokes.gd",
	"res://scripts/isle/agents/isle_island_tourists.gd",
	"res://scripts/isle/agents/isle_personal_life.gd",
	"res://scripts/isle/agents/isle_resident_team.gd",
	"res://scripts/isle/facilities/isle_cafe.gd",
	"res://scripts/isle/facilities/isle_infrastructure.gd",
	"res://scripts/isle/facilities/isle_construction.gd",
	"res://scripts/isle/facilities/isle_tailor.gd",
	"res://scripts/isle/meta/isle_island_eval.gd",
	"res://scripts/isle/meta/isle_starlight.gd",
	"res://scripts/isle/ui/isle_frontend_pcm.gd",
	"res://scripts/isle/ui/isle_frontend_sfx.gd",
	"res://scripts/isle/ui/isle_save_manager_modal.gd",
	"res://scripts/isle/ui/isle_yard_overlay.gd",
]

var _pinned: Array = []


static func prewarm_leaf_first() -> Array:
	if ResourceLoader.has_cached("res://scripts/isle/core/isle_kernel.gd"):
		return []
	var out: Array = []
	for sp in LEAF_POST_ORDER:
		if not ResourceLoader.has_cached(sp):
			out.append(load(sp))
	return out


func _init() -> void:
	var e_args := OS.get_cmdline_args()
	for ea in e_args:
		if ea == "--check-only" or ea == "-s" or ea == "--script" or ea.begins_with("--script="):
			return
	_pinned = prewarm_leaf_first()


func _ready() -> void:
	call_deferred("_release_pins")


func _release_pins() -> void:
	_pinned.clear()
