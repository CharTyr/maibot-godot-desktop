extends Node
## Web-only entry scene (`run/main_scene.web`). The real main scene pulls ~90 GDScript files
## into one synchronous compile, which on slower Windows machines blocks the single WASM main
## thread long enough for the browser "Page unresponsive" dialog. Compile the same graph a
## few files per frame (dependencies first), keep them cached, then switch to the real scene.

const MAIN_SCENE := "res://scenes/main.tscn"
const FRAME_BUDGET_US := 30000
const PIN_META := &"mv_web_boot_pins"

# Dependency-first order of every script compiled by scenes/main.tscn + isle_ui_root.gd + isle_save.gd.
const ORDER: Array[String] = [
	"res://scripts/valley_catalog.gd",
	"res://scripts/valley_block_material_binder.gd",
	"res://scripts/valley_character_ink.gd",
	"res://scripts/valley_character_nb_garments.gd",
	"res://scripts/valley_character_limbs.gd",
	"res://scripts/valley_character_wardrobe.gd",
	"res://scripts/voxel_character/voxel_wardrobe.gd",
	"res://scripts/voxel_character/voxel_clover_atlas.gd",
	"res://scripts/voxel_character/voxel_patterns.gd",
	"res://scripts/voxel_character/voxel_paint_book.gd",
	"res://scripts/isle/player/isle_wallet.gd",
	"res://scripts/isle/core/isle_content_db.gd",
	"res://scripts/isle/activities/isle_procedural_cooking.gd",
	"res://scripts/isle/core/isle_rng.gd",
	"res://scripts/isle/social/isle_harbor_identity.gd",
	"res://scripts/isle/activities/isle_food_ecology.gd",
	"res://scripts/isle/player/isle_pockets.gd",
	"res://scripts/isle/player/isle_stamina.gd",
	"res://scripts/isle/core/isle_event_bus.gd",
	"res://scripts/isle/core/isle_save.gd",
	"res://scripts/isle/core/isle_session.gd",
	"res://scripts/isle/core/isle_resident_traits.gd",
	"res://scripts/isle/agents/isle_personality_quirks.gd",
	"res://scripts/isle/core/isle_resident_body.gd",
	"res://scripts/isle/core/isle_resident_state.gd",
	"res://scripts/isle/facilities/isle_town_hall.gd",
	"res://scripts/isle/meta/isle_nook_miles.gd",
	"res://scripts/isle/player/isle_closet.gd",
	"res://scripts/isle/player/isle_tool_ring.gd",
	"res://scripts/voxel_character/voxel_portrait_baker.gd",
	"res://scripts/voxel_character/voxel_recipe_bridge.gd",
	"res://scripts/valley_character_maker.gd",
	"res://scripts/resident_stride.gd",
	"res://scripts/valley_character_registry.gd",
	"res://scripts/isle/ui/isle_motion.gd",
	"res://scripts/isle/ui/isle_pixel_icon_atlas.gd",
	"res://scripts/valley_pocket_ui_theme.gd",
	"res://scripts/valley_toybox_sfx.gd",
	"res://scripts/voxel_character/voxel_patch_mesh.gd",
	"res://scripts/voxel_character/voxel_actor_rig.gd",
	"res://scripts/isle/world/isle_voxel_tool_forge.gd",
	"res://scripts/valley_pet_state.gd",
	"res://scripts/valley_physics_contract.gd",
	"res://scripts/resident_passing.gd",
	"res://scripts/valley_resident_actor.gd",
	"res://scripts/valley_scene_loader.gd",
	"res://scripts/ugc_procedural_asset_builder.gd",
	"res://scripts/outdoor_building_builder.gd",
	"res://scripts/valley_weather_model.gd",
	"res://scripts/isle/ui/isle_millennium_theme.gd",
	"res://scripts/isle/ui/isle_millennium_button.gd",
	"res://scripts/isle/ui/isle_character_studio_thumbs.gd",
	"res://scripts/isle/world/isle_tile_map.gd",
	"res://scripts/isle/facilities/isle_building_sites.gd",
	"res://scripts/isle/world/isle_room_layout.gd",
	"res://scripts/valley_room_finishes.gd",
	"res://scripts/isle/meta/isle_mailbox.gd",
	"res://scripts/isle/facilities/isle_shop.gd",
	"res://scripts/isle/facilities/isle_cabin.gd",
	"res://scripts/isle/world/isle_interior_specs.gd",
	"res://scripts/isle/social/isle_villager_houses.gd",
	"res://scripts/isle/facilities/isle_house_blueprint.gd",
	"res://scripts/isle/facilities/isle_onboarding.gd",
	"res://scripts/isle/ui/isle_resident_rail.gd",
	"res://scripts/isle/world/isle_clock.gd",
	"res://scripts/isle/ui/isle_hud.gd",
	"res://scripts/isle/ui/isle_world_bubble_overlay.gd",
	"res://scripts/isle/ui/isle_dialogue_box.gd",
	"res://scripts/isle/ui/isle_context_menu.gd",
	"res://scripts/isle/ui/isle_pentatonic_bar.gd",
	"res://scripts/isle/ui/isle_harbor_overlay.gd",
	"res://scripts/isle/ui/isle_desktop_confirm_overlay.gd",
	"res://scripts/isle/activities/isle_habitats.gd",
	"res://scripts/isle/activities/isle_outdoor_layout.gd",
	"res://scripts/isle/core/isle_homes_store.gd",
	"res://scripts/isle/core/isle_housing.gd",
	"res://scripts/isle/core/isle_residents_store.gd",
	"res://scripts/isle/facilities/isle_home.gd",
	"res://scripts/isle/facilities/isle_homestead_storage.gd",
	"res://scripts/isle/facilities/isle_house_renovation.gd",
	"res://scripts/isle/facilities/isle_player_commerce.gd",
	"res://scripts/isle/social/isle_daily_life.gd",
	"res://scripts/isle/social/isle_villagers.gd",
	"res://scripts/isle/world/isle_generation_budget.gd",
	"res://scripts/isle/world/isle_personal_yard.gd",
	"res://scripts/isle/world/isle_tile_nav.gd",
	"res://scripts/isle/activities/isle_trees.gd",
	"res://scripts/isle/activities/isle_farming.gd",
	"res://scripts/isle/agents/isle_yard_actions.gd",
	"res://scripts/isle/ui/isle_yard_draft_bar.gd",
	"res://scripts/isle/ui/isle_ui_root.gd",
	"res://scripts/valley_weather_system.gd",
	"res://scripts/main_valley_v3.gd",
]


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var pins: Array = []
	Engine.set_meta(PIN_META, pins)
	var total := ORDER.size()
	var t0 := Time.get_ticks_usec()
	for i in range(total):
		var path := ORDER[i]
		if not ResourceLoader.has_cached(path):
			var sc := load(path)
			if sc != null:
				pins.append(sc)
		if Time.get_ticks_usec() - t0 >= FRAME_BUDGET_US:
			_report(i + 1, total)
			await get_tree().process_frame
			t0 = Time.get_ticks_usec()
	_report(total, total)
	await get_tree().process_frame
	_mark("boot_scripts_done")
	get_tree().change_scene_to_file(MAIN_SCENE)


static func release_pins() -> void:
	if Engine.has_meta(PIN_META):
		Engine.remove_meta(PIN_META)


func _report(done: int, total: int) -> void:
	if OS.has_feature("web"):
		JavaScriptBridge.eval("window._mvBootCompileProgress && window._mvBootCompileProgress(%d, %d)" % [done, total], true)


func _mark(stage: String) -> void:
	if OS.has_feature("web"):
		JavaScriptBridge.eval("performance.mark('mv:%s')" % stage, true)
