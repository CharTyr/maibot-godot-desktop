extends "res://scripts/isle/core/isle_session.gd"
## Only personal economic operations use the original registered modules. No guest
## module is registered with the local store, even during rollback or shutdown.
const Map = preload("res://scripts/isle/world/isle_tile_map.gd")
const Nav = preload("res://scripts/isle/world/isle_tile_nav.gd")
const PERSONAL := ["agent_sell_pocket","agent_buy_display","pocket_equip","pocket_unequip","pocket_wear_wetsuit","pocket_wear_garment","pocket_sort","pocket_move_slot","catch_bug","cast_line","agent_cast_line","stow_borrowed_rod","reel_fish","dive_catch","otter_trade","equip_tool_ring","unequip_tool","cabin_trade","cabin_sell_batch","cabin_fitting_checkout","harbor_toggle_block","visit_cabin","enter_water","exit_water","equip_item","equip_tool"]
const SHOP_FACT_OPS := ["cabin_trade","cabin_sell_batch","cabin_fitting_checkout","agent_sell_pocket","agent_buy_display"]
const SWAP := ["session","tile_map","tile_nav","home","villagers","clock","town_hall","cafe","trees","rocks_dig","farming","flora_genetics","gyroids","designs","mailbox"]
var original := {}
var needs_bind := true
var placement_patched := false
var _manifest := {}
var _hall := {}
var _blueprints := {}
var _visit_ref: WeakRef = null


func commit_op(actor_id: String, op_name: String, fn: Callable, request_id: String = "", request_args: Dictionary = {}, defer_disk_write: bool = false, touched_modules: PackedStringArray = PackedStringArray()) -> Dictionary:
	var visit_obj = _visit_ref.get_ref() if _visit_ref != null else null
	var active_traveler_cid := "clover"
	if visit_obj != null and visit_obj.get("k") != null and visit_obj.k.has_method("get_traveler_cid"):
		active_traveler_cid = String(visit_obj.k.call("get_traveler_cid")).strip_edges().to_lower()
		if active_traveler_cid.is_empty():
			active_traveler_cid = "clover"
	var clean_actor := actor_id.strip_edges().to_lower()
	var actor_allowed := (clean_actor == "player") or (clean_actor == active_traveler_cid) or (clean_actor == "clover" and active_traveler_cid == "clover")
	if op_name in PERSONAL and original.has("session") and actor_allowed:
		var scoped_id := (world_id + ":" + request_id).sha256_text() if not request_id.is_empty() else ""
		var res: Dictionary = original.session.commit_op(actor_id,op_name,fn,scoped_id,request_args,false,touched_modules)
		if op_name in SHOP_FACT_OPS and bool(res.get("ok",false)) and String(res.get("status","")) != "rolled_back" and not bool(res.get("rolled_back",false)) and original.session._tx_depth == 0:
			if visit_obj != null:
				visit_obj.facts["购物"] = true
		return res
	return {"ok":false,"status":"rejected","reason":"ephemeral_scene_read_only"}


func install(k, data: Dictionary) -> bool:
	## R3-01: a Home Visit ENTER swaps the session / tile map / nav: hard-stop EVERY resident body
	## (mid cliff-hop / river-vault / forced input / motor velocity) BEFORE anything is swapped.
	if k != null and k.has_method("_cancel_all_resident_executions"):
		k.call("_cancel_all_resident_executions", "home_visit_enter")
	if k != null and k.has_method("force_land_all_non_hero_swims"):
		k.call("force_land_all_non_hero_swims")
	var interior: Dictionary = data.interiors_and_shop_chunk
	if not interior.get("home") is Dictionary or not interior.get("cabin") is Dictionary or not interior.get("town_hall") is Dictionary:
		return false
	needs_bind = original.is_empty() or _manifest.terrain_chunk != data.manifest.terrain_chunk
	var outdoor: bool = needs_bind or placement_patched or _manifest.outdoor_world_chunk != data.manifest.outdoor_world_chunk or _blueprints != data.assets.blueprints
	var assets: bool = needs_bind or _manifest.assets != data.manifest.assets
	var tm: Map = Map.new() if needs_bind else k.tile_map
	if outdoor:
		if needs_bind:
			tm.import_state(data.terrain_chunk)
		else:
			tm.placements = data.outdoor_world_chunk.duplicate(true)
			tm.rebuild_placement_indices()
		if not tm.validate_state().is_empty():
			return false
	if original.is_empty():
		if k != null and k.has_method("_capture_stay_behind_positions"):
			k.call("_capture_stay_behind_positions")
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
		_visit_ref = weakref(k.home_visit) if k.get("home_visit") != null else null
		if k.diving != null:
			k.diving.reset_runtime()
		k._clear_outdoor_critter_runtime()
		var tr_inst: String = String(k.call("get_traveler_cid")) if k.has_method("get_traveler_cid") else "clover"
		k._stand_up_if_seated(true, tr_inst)
		if k.player_controller != null:
			k.player_controller.cancel_click_walk(true)
	if needs_bind:
		if k.diving != null:
			k.diving.reset_runtime()
		k.tile_map = tm
		k.tile_nav.setup(tm)
		k.trees.setup(k.db,tm,k.pockets,k.wallet,k.stamina,k.nook_miles)
		k.trees.native_fruit = "fruit_" + tm.native_fruit.trim_prefix("fruit_")
	elif outdoor:
		k.tile_nav.rebuild_all()
	var clock_changed: bool = needs_bind or world_seed != int(interior.weather_seed) or k.clock.timezone_offset_sec != int(interior.timezone_offset_sec) or k.clock.fixed_offset_sec != int(interior.fixed_offset_sec)
	if clock_changed:
		world_seed = int(interior.weather_seed)
		var sim_utc: int = int(original.clock.sim_now_utc_override) if (original.has("clock") and original.clock != null) else -1
		k.clock.initialize_fresh(tm.hemisphere, sim_utc)
		k.clock.timezone_offset_sec = int(interior.timezone_offset_sec)
		k.clock.fixed_offset_sec = int(interior.fixed_offset_sec)
		k.clock.high_water_day_key = k.clock.get_current_day_key()
	var landmarks: bool = needs_bind or _hall != interior.town_hall or k.cafe.is_open != bool(data.manifest.cafe_shop)
	if landmarks:
		_hall = interior.town_hall
		k.town_hall.from_dict(_hall)
		k.cafe.is_open = bool(data.manifest.cafe_shop)
	var house: bool = needs_bind or k.home.renovation.current_blueprint != interior.home.blueprint
	for key in ["stage","roof_color","siding_style","door_style","rooms"]:
		if needs_bind or k.home.get(key) != interior.home[key]:
			house = true
			k.home.set(key,interior.home[key])
	if house:
		k.home.renovation.current_blueprint = interior.home.blueprint
		k.home.renovation.invalidate_cache()
	var cabin = k.villagers.cabin
	var shop: bool = needs_bind or cabin.rooms != interior.cabin.rooms or cabin.stock != interior.cabin.stock or cabin.upstairs_decor != interior.cabin.upstairs_decor
	if shop:
		cabin.rooms = interior.cabin.rooms
		cabin.stock = interior.cabin.stock
		cabin.upstairs_decor = interior.cabin.upstairs_decor
		cabin.is_lake = tm.is_lake()
	if outdoor or assets:
		k.villagers.manager_only = true
		k.villagers.manager_name = data.assets.people.starter_uchi.name
		for p in tm.placements.values():
			if p.kind in ["villager_house","villager_tent"]:
				k.villagers.roster.starter_uchi = {"house_cell":[p.cx,p.cz],"name":k.villagers.manager_name}
	if needs_bind or k.mailbox.bulletin_notes != interior.bulletin_notes:
		k.mailbox.from_dict({"letters":[],"bulletin_notes":interior.bulletin_notes})
		if not needs_bind and k.ui_root != null and k.ui_root.is_modal_open("mailbox_modal"):
			k.ui_root.mailbox_modal.refresh_notes()
	var flora: bool = needs_bind or k.rocks_dig.cleared_ambient_flora.keys() != interior.cleared
	if flora:
		k.rocks_dig.cleared_ambient_flora.clear()
		for idx in interior.cleared:
			k.rocks_dig.cleared_ambient_flora[int(idx)] = true
	if assets:
		k.designs.from_dict({"slots":data.assets.patterns.values(),"ground":data.assets.ground})
		if not k.designs.validate_state().is_empty():
			return false
	tm.write_fence = true
	var herd=interior.get("herd",[])
	set_meta("visiting_herd",herd.slice(0,28) if herd is Array else [])
	_manifest = data.manifest
	_blueprints = data.assets.blueprints
	placement_patched = false
	if not needs_bind:
		if (house or shop or assets) and k.is_interior_active():
			k._interior_stage.reconcile(true)
			if shop and k._interior_stage.site_id == k.Cabin.SITE:
				preload("res://scripts/isle/ui/isle_cabin_ui.gd").refresh(k)
		if k.world_props != null:
			if landmarks:
				k.world_props.rebuild_landmarks(k.onboarding,k.town_hall,k.villagers,false,1 if tm.is_lake() else 0)
			if assets:
				k.world_props.sync_m5_world_effects(k.diving,k.designs)
			if outdoor or assets or flora or landmarks:
				var cell: Vector2i = k.get_player_cell()
				k.world_props.sync_active_props(Map.cell_to_acre(cell.x,cell.y),k._get_stream_radius(),true)
		if clock_changed:
			var prev_sup_clk := bool(k.get("_harbor_suppress_held_sync"))
			k.set("_harbor_suppress_held_sync", true)
			k._apply_season_visuals()
			k.set("_harbor_suppress_held_sync", prev_sup_clk)
		if outdoor or flora or landmarks or clock_changed:
			k._sync_world_visual_hooks()
	return true


func restore(k) -> void:
	if original.is_empty():
		return
	if k.diving != null:
		k.diving.reset_runtime()
	for key in original:
		k.set(key,original[key])
	k.tile_map.write_fence = false
	original.clear()
	_visit_ref = null
	_manifest = {}
	_blueprints = {}
	_hall = {}
	placement_patched = false


static func bind_scene(k, visiting: bool, arrive: bool) -> void:
	var tm = k.tile_map
	var stg: Variant = k.get("_interior_stage")
	if stg != null and is_instance_valid(stg):
		stg.home = k.home
		stg._default_home = k.home
		stg.villagers_ref = k.villagers
		stg.designs_ref = k.designs
		stg.visit_guard = k.home_visit.can_enter if visiting else Callable()
		if stg.is_active:
			stg.reconcile(true)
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
		k.world_props._homes_ref = null if visiting else k.homes
		k.world_props._residents_ref = null if visiting else k.residents
		if k.world_props.has_method("set_guest_hero_home"):
			k.world_props.call("set_guest_hero_home", k.home if visiting else null)
		k.world_props.clear_dynamic_props()
		k.world_props.rebuild_landmarks(k.onboarding,k.town_hall,k.villagers,false,1 if tm.is_lake() else 0)
		if visiting:
			k.world_props.sync_npcs(k.onboarding,null,null,null,"",false,[])
		else:
			k._sync_main_island_npcs()
		k.world_props.set_camera_view_acre(acre,radius,true)
		k.world_props.sync_m5_world_effects(k.diving,k.designs)
	k._refresh_fauna_and_water_anchors(acre)
	if visiting and k.has_method("_sync_stay_behind_actors"):
		k.call("_sync_stay_behind_actors")
	var prev_sup_bind := bool(k.get("_harbor_suppress_held_sync"))
	if visiting:
		k.set("_harbor_suppress_held_sync", true)
		var trav_cid: String = String(k.call("get_traveler_cid")) if k.has_method("get_traveler_cid") else "clover"
		if k.player_actor != null and k.has_method("bake_resident_appearance_onto_actor"):
			k.call("bake_resident_appearance_onto_actor", k.player_actor, trav_cid)
		if k.has_method("_sync_player_handheld_prop"):
			k.call("_sync_player_handheld_prop")
		if k.player_actor != null:
			k.player_actor.visible = (not k.is_interior_active() or bool(k._interior_stage.player_actor_placed))
	if arrive:
		if not visiting and k.has_method("_finish_travel_return_placement"):
			k.call("_finish_travel_return_placement", cell)
		else:
			k.teleport_player_to_cell(cell)
	if not visiting and k.diving != null:
		if not tm.is_lake() and k.sea_field != null:
			var anchor: Vector3 = k.player_actor.current_anchor_pos if k.player_actor != null else Vector3.ZERO
			k.diving.restore_otter_if_pending(k.clock.get_current_day_key(), k.clock.high_water_day_key, k.sea_field, anchor)
		else:
			k.diving.otter_visible = false
			k.diving.otter_active_pos = Vector3.ZERO
		if k.world_props != null:
			k.world_props.sync_m5_world_effects(k.diving, k.designs)
	k._apply_season_visuals()
	## R2-D / R2-K: the guest scene swapped `k.tile_map` / `k.tile_nav` / `k.terrain_chunks`, so
	## EVERY resident mover must be rebound: Clover's mover follows the active guest map while the
	## stay-at-home partner is detached (never handed the guest map).
	if k.has_method("_cancel_all_resident_executions"):
		k.call("_cancel_all_resident_executions", "guest_scene_bind")
	if k.has_method("_rebind_resident_movers"):
		k.call("_rebind_resident_movers", true)
	k._sync_world_visual_hooks()
	k._trigger_critter_refresh(true)
	if visiting:
		k.set("_harbor_suppress_held_sync", prev_sup_bind)
