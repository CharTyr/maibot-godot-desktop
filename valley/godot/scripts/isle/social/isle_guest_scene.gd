extends "res://scripts/isle/core/isle_session.gd"
## Only personal economic operations use the original registered modules. No guest
## module is registered with the local store, even during rollback or shutdown.
const Map = preload("res://scripts/isle/world/isle_tile_map.gd")
const Nav = preload("res://scripts/isle/world/isle_tile_nav.gd")
const PERSONAL := ["agent_sell_pocket","agent_buy_display","pocket_equip","pocket_unequip","pocket_wear_wetsuit","pocket_wear_garment","pocket_sort","pocket_move_slot","catch_bug","reel_fish","dive_catch","equip_tool_ring","unequip_tool","cabin_trade","cabin_sell_batch","cabin_fitting_checkout","harbor_toggle_block","visit_cabin","enter_water","exit_water","equip_item","equip_tool"]
const SWAP := ["session","tile_map","tile_nav","home","villagers","clock","town_hall","cafe","trees","rocks_dig","farming","flora_genetics","gyroids","designs","mailbox"]
var original := {}


func commit_op(actor_id: String, op_name: String, fn: Callable, request_id: String = "", request_args: Dictionary = {}, defer_disk_write: bool = false, touched_modules: PackedStringArray = PackedStringArray()) -> Dictionary:
	if op_name in PERSONAL and original.has("session") and actor_id in ["player","clover"]:
		var scoped_id := (world_id + ":" + request_id).sha256_text() if not request_id.is_empty() else ""
		return original.session.commit_op(actor_id,op_name,fn,scoped_id,request_args,false,touched_modules)
	return {"ok":false,"status":"rejected","reason":"ephemeral_scene_read_only"}


func install(k, data: Dictionary) -> bool:
	var tm := Map.new()
	tm.import_state(data.terrain_chunk)
	if not tm.validate_state().is_empty():
		return false
	var interior: Dictionary = data.interiors_and_shop_chunk
	if not interior.get("home") is Dictionary or not interior.get("cabin") is Dictionary or not interior.get("town_hall") is Dictionary:
		return false
	if original.is_empty():
		for key in SWAP:
			original[key] = k.get(key)
		original.tile_map.write_fence = true
		is_ephemeral_scene = true
		volatile_mode = true
		slot_name = "guest://" + k.harbor_net.current_room_id
		world_id = slot_name
		k.session = self
		for key in SWAP.slice(3):
			k.set(key,original[key].get_script().new())
		k.tile_nav = Nav.new()
		k._clear_outdoor_critter_runtime()
		k._stand_up_if_seated(true)
		if k.player_controller != null:
			k.player_controller.cancel_click_walk(true)
	world_seed = int(interior.weather_seed)
	k.tile_map = tm
	k.tile_nav.setup(tm)
	k.trees.setup(k.db,tm,k.pockets,k.wallet,k.stamina,k.nook_miles)
	k.trees.native_fruit = "fruit_" + tm.native_fruit.trim_prefix("fruit_")
	k.clock.initialize_fresh(tm.hemisphere)
	k.clock.timezone_offset_sec = int(interior.timezone_offset_sec)
	k.clock.fixed_offset_sec = int(interior.fixed_offset_sec)
	k.clock.high_water_day_key = k.clock.get_current_day_key()
	k.town_hall.from_dict(interior.town_hall)
	k.cafe.is_open = bool(data.manifest.cafe_shop)
	for key in ["stage","roof_color","siding_style","door_style","rooms"]:
		k.home.set(key,interior.home[key])
	k.home.renovation.current_blueprint = interior.home.blueprint
	k.home.renovation.invalidate_cache()
	k.villagers.manager_only = true
	k.villagers.manager_name = data.assets.people.starter_uchi.name
	k.villagers.cabin.rooms = interior.cabin.rooms
	k.villagers.cabin.stock = interior.cabin.stock
	k.villagers.cabin.upstairs_decor = interior.cabin.upstairs_decor
	k.villagers.cabin.is_lake = tm.is_lake()
	for p in tm.placements.values():
		if p.kind in ["villager_house","villager_tent"]:
			k.villagers.roster.starter_uchi = {"house_cell":[p.cx,p.cz],"name":k.villagers.manager_name}
	k.mailbox.from_dict({"letters":[],"bulletin_notes":interior.bulletin_notes})
	k.rocks_dig.cleared_ambient_flora.clear()
	for idx in interior.cleared:
		k.rocks_dig.cleared_ambient_flora[int(idx)] = true
	k.designs.from_dict({"slots":data.assets.patterns.values(),"ground":data.assets.ground})
	if not k.designs.validate_state().is_empty():
		return false
	tm.write_fence = true
	return true


func restore(k) -> void:
	if original.is_empty():
		return
	for key in original:
		k.set(key,original[key])
	k.tile_map.write_fence = false
	original.clear()


static func bind_scene(k, visiting: bool, arrive: bool) -> void:
	var tm = k.tile_map
	if k.interior_stage != null:
		k.interior_stage.home = k.home
		k.interior_stage.villagers_ref = k.villagers
		k.interior_stage.designs_ref = k.designs
		k.interior_stage.visit_guard = k.home_visit.can_enter if visiting else Callable()
		if k.interior_stage.is_active:
			k.interior_stage.reconcile(true)
	if k.ui_root != null:
		for key in ["home","villagers","mailbox","clock","town_hall","designs","tile_map","session"]:
			k.ui_root._ctx[key] = k.get(key)
		k.ui_root._ctx.world_seed = k.session.world_seed
		var refresh: Array[String] = ["mailbox_modal","decor_ui","outdoor_decor_ui","pocket_modal","map_modal"]
		k.ui_root._refresh_built_modal_setup(refresh)
		k.ui_root.set_active_world_map(tm,visiting,tm.island_name if visiting else "")
		k.ui_root.refresh_all_views()
	if k.player_controller != null:
		k.player_controller.tile_map = tm
		k.player_controller.tile_nav = k.tile_nav
	k.swim_state.set_active_outdoor_map(tm)
	if k.sea_field != null:
		k.sea_field.rebuild(tm,k.tile_nav)
	var cell: Vector2i = k.get_player_cell()
	if arrive:
		cell = k._find_nearest_walkable_dry_cell(tm,tm.get_airport_tile() + Vector2i(0,-3))
	var acre := Map.cell_to_acre(cell.x,cell.y)
	var radius: int = k._get_stream_radius()
	if k.terrain_chunks != null:
		k.terrain_chunks.tile_map = tm
		k.terrain_chunks.clear_all_chunks()
		k.terrain_chunks.sync_grid_data_texture()
		k.terrain_chunks.set_active_window(acre,radius,true)
	if k.world_props != null:
		k.world_props.tile_map = tm
		k.world_props.clear_dynamic_props()
		k.world_props.rebuild_landmarks(k.onboarding,k.town_hall,k.villagers,false,1 if tm.is_lake() else 0)
		if visiting:
			k.world_props.sync_npcs(k.onboarding,null,null,null,"",false,[])
		else:
			k._sync_main_island_npcs()
		k.world_props.set_camera_view_acre(acre,radius,true)
		k.world_props.sync_m5_world_effects(k.diving,k.designs)
	k._refresh_fauna_and_water_anchors(acre)
	if arrive:
		k.teleport_player_to_cell(cell)
	k._apply_season_visuals()
	k._sync_world_visual_hooks()
	k._trigger_critter_refresh(true)
