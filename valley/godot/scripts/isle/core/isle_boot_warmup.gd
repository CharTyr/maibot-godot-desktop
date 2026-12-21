extends Node
## Bottom-up leaf-first GDScript compilation prewarmer for MaiValley Isle boot.
## Compiles leaf scripts sequentially before parent compositions so GDScriptParser
## reuses a flat top-of-heap AST arena instead of stacking recursive nested ASTs.

const LEAF_POST_ORDER: Array[String] = [
	"res://scripts/isle/social/isle_manager_lines.gd",
	"res://scripts/isle/player/isle_stamina.gd",
	"res://scripts/isle/core/isle_event_bus.gd",
	"res://scripts/isle/core/isle_rng.gd",
	"res://scripts/valley_lighting_preview.gd",
	"res://scripts/valley_catalog.gd",
	"res://scripts/ugc_procedural_asset_builder.gd",
	"res://scripts/valley_curtains.gd",
	"res://scripts/isle/core/isle_content_db.gd",
	"res://scripts/isle/player/isle_wallet.gd",
	"res://scripts/isle/meta/isle_nook_miles.gd",
	"res://scripts/isle/facilities/isle_town_hall.gd",
	"res://scripts/valley_character_ink.gd",
	"res://scripts/valley_character_wardrobe.gd",
	"res://scripts/voxel_character/voxel_clover_atlas.gd",
	"res://scripts/voxel_character/voxel_wardrobe.gd",
	"res://scripts/voxel_character/voxel_patterns.gd",
	"res://scripts/voxel_character/voxel_paint_book.gd",
	"res://scripts/voxel_character/voxel_recipe_bridge.gd",
	"res://scripts/voxel_character/voxel_portrait_baker.gd",
	"res://scripts/valley_character_maker.gd",
	"res://scripts/isle/player/isle_closet.gd",
	"res://scripts/isle/world/isle_bug_generator.gd",
	"res://scripts/isle/world/isle_critter_3d_sculpt.gd",
	"res://scripts/isle/world/isle_plant_3d.gd",
	"res://scripts/isle/world/isle_voxel_tool_forge.gd",
	"res://scripts/bubble_layout.gd",
	"res://scripts/outdoor_building_builder.gd",
	"res://scripts/valley_cas_store.gd",
	"res://scripts/valley_character_nb_garments.gd",
	"res://scripts/valley_character_limbs.gd",
	"res://scripts/resident_stride.gd",
	"res://scripts/valley_character_validator.gd",
	"res://scripts/valley_character_registry.gd",
	"res://scripts/valley_palette_mesh.gd",
	"res://scripts/valley_physics_contract.gd",
	"res://scripts/isle/world/isle_voxel_tool_motion.gd",
	"res://scripts/resident_passing.gd",
	"res://scripts/valley_pocket_ui_theme.gd",
	"res://scripts/valley_toybox_sfx.gd",
	"res://scripts/valley_midi_sequencer.gd",
	"res://scripts/voxel_character/voxel_patch_mesh.gd",
	"res://scripts/voxel_character/voxel_actor_rig.gd",
	"res://scripts/valley_resident_actor.gd",
	"res://scripts/valley_scene_loader.gd",
	"res://scripts/isle/world/isle_item_model_forge.gd",
	"res://scripts/isle/world/isle_tile_map.gd",
	"res://scripts/isle/facilities/isle_building_sites.gd",
	"res://scripts/isle/world/isle_room_layout.gd",
	"res://scripts/valley_room_finishes.gd",
	"res://scripts/isle/facilities/isle_house_blueprint.gd",
	"res://scripts/isle/activities/isle_food_ecology.gd",
	"res://scripts/isle/player/isle_pockets.gd",
	"res://scripts/isle/facilities/isle_onboarding.gd",
	"res://scripts/isle/social/isle_villager_houses.gd",
	"res://scripts/isle/world/isle_critter_bug_3d.gd",
	"res://scripts/isle/world/isle_tree_3d.gd",
	"res://scripts/isle/world/isle_world_props.gd",
	"res://scripts/isle/world/isle_seating.gd",
	"res://scripts/isle/player/isle_swim_state.gd",
	"res://scripts/isle/world/isle_tile_nav.gd",
	"res://scripts/isle/world/isle_sea_field.gd",
	"res://scripts/isle/player/isle_swim_motor.gd",
	"res://scripts/isle/meta/isle_critterpedia.gd",
	"res://scripts/isle/world/isle_clock.gd",
	"res://scripts/isle/world/isle_weather.gd",
	"res://scripts/isle/ui/isle_pixel_icon_atlas.gd",
	"res://scripts/isle/ui/isle_millennium_theme.gd",
	"res://scripts/isle/ui/isle_millennium_button.gd",
	"res://scripts/isle/facilities/isle_visitor_scheduler.gd",
	"res://scripts/isle/activities/isle_trees.gd",
	"res://scripts/isle/meta/isle_mailbox.gd",
	"res://scripts/isle/facilities/isle_shop.gd",
	"res://scripts/isle/facilities/isle_cabin.gd",
	"res://scripts/isle/social/isle_daily_life.gd",
	"res://scripts/isle/agents/isle_housekeeping.gd",
	"res://scripts/isle/agents/isle_resource_gathering.gd",
	"res://scripts/isle/agents/isle_agent_navigation.gd",
	"res://scripts/isle/agents/isle_routine.gd",
	"res://scripts/isle/meta/isle_starlight.gd",
	"res://scripts/isle/ui/isle_motion.gd",
	"res://scripts/isle/player/isle_tool_ring.gd",
	"res://scripts/isle/world/isle_interior_walk.gd",
	"res://scripts/isle/agents/isle_agent_living.gd",
	"res://scripts/isle/agents/isle_agent_scene.gd",
	"res://scripts/isle/agents/isle_agent_vision.gd",
	"res://scripts/isle/player/isle_motor.gd",
	"res://scripts/isle/core/isle_save.gd",
	"res://scripts/isle/social/isle_villagers.gd",
	"res://scripts/isle/world/isle_tour_island_gen.gd",
	"res://scripts/isle/facilities/isle_mystery_tour.gd",
	"res://scripts/isle/activities/isle_customization.gd",
	"res://scripts/isle/activities/isle_custom_woodcraft.gd",
	"res://scripts/valley_private_chat_store.gd",
	"res://scripts/isle/activities/isle_diy.gd",
	"res://scripts/valley_resident_events.gd",
	"res://scripts/isle/facilities/isle_museum.gd",
	"res://scripts/isle/agents/isle_ugc_validator.gd",
	"res://scripts/isle/agents/isle_ugc_registry.gd",
	"res://scripts/isle/ui/isle_cabin_ui.gd",
	"res://scripts/isle/activities/isle_designs.gd",
	"res://scripts/isle/core/isle_session.gd",
	"res://scripts/valley_weather_system.gd",
	"res://scripts/isle/facilities/isle_concert.gd",
	"res://scripts/isle/activities/isle_sky_gifts.gd",
	"res://scripts/valley_weather_model.gd",
	"res://scripts/isle/ui/isle_dialogue_box.gd",
	"res://scripts/isle/facilities/isle_tailor.gd",
	"res://scripts/isle/world/isle_interior_specs.gd",
	"res://scripts/isle/facilities/isle_house_renovation.gd",
	"res://scripts/isle/facilities/isle_home.gd",
	"res://scripts/isle/facilities/isle_turnip_market.gd",
	"res://scripts/isle/activities/isle_gyroids.gd",
	"res://scripts/valley_fauna.gd",
	"res://scripts/isle/activities/isle_farming.gd",
	"res://scripts/valley_fish_generator.gd",
	"res://scripts/isle/facilities/isle_cafe.gd",
	"res://scripts/isle/meta/isle_home_eval.gd",
	"res://scripts/isle/facilities/isle_nook_stop.gd",
	"res://scripts/isle/player/isle_camera_rig.gd",
	"res://scripts/isle/facilities/isle_construction.gd",
	"res://scripts/isle/ui/isle_context_menu.gd",
	"res://scripts/isle/activities/isle_diving.gd",
	"res://scripts/isle/meta/isle_island_eval.gd",
	"res://scripts/isle/facilities/isle_visitors.gd",
	"res://scripts/isle/world/isle_terrain_chunks.gd",
	"res://scripts/isle/player/isle_player_controller.gd",
	"res://scripts/isle/activities/isle_terraforming.gd",
	"res://scripts/isle/world/isle_critter_pixel_canvas.gd",
	"res://scripts/isle/world/isle_critter_sprite_forge.gd",
	"res://scripts/isle/world/isle_item_thumb_baker.gd",
	"res://scripts/isle/ui/isle_world_bubble_overlay.gd",
	"res://scripts/isle/agents/isle_villager_autonomy.gd",
	"res://scripts/isle/world/isle_day_rollover.gd",
	"res://scripts/isle/activities/isle_fishing.gd",
	"res://scripts/isle/activities/isle_bugs.gd",
	"res://scripts/isle/activities/isle_flower_genetics.gd",
	"res://scripts/isle/activities/isle_rocks_and_dig.gd",
	"res://scripts/isle/ui/isle_hud.gd",
	"res://scripts/isle/world/isle_island_gen.gd",
	"res://scripts/isle/agents/isle_hero_life.gd",
	"res://scripts/valley_nature.gd",
	"res://scripts/isle/world/isle_interior_stage.gd",
	"res://scripts/valley_resident_gateway.gd",
	"res://scripts/isle/agents/isle_resident_gateway.gd",
	"res://scripts/isle/ui/isle_ui_root.gd",
	"res://scripts/isle/facilities/isle_seasonal_events.gd"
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
	for ua in OS.get_cmdline_user_args():
		if ua in ["--legacy-world", "--verify-pipeline", "--rpc-daemon-test"] or ua.begins_with("--dev-scene"):
			return
	_pinned = prewarm_leaf_first()


func _ready() -> void:
	call_deferred("_release_pins")


func _release_pins() -> void:
	_pinned.clear()
