extends Node
class_name IsleKernel
## Composition root for MaiValley ACNH Baseline (formal default world from M1).
## Orchestrates L1-L7 Isle services, atomic IsleSession persistence, procedural 3D landmarks/NPCs,
## onboarding flow, and IsleUiRoot cleanly under 500 lines.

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
const IsleTreesScript = preload("res://scripts/isle/activities/isle_trees.gd")
const IsleDiyScript = preload("res://scripts/isle/activities/isle_diy.gd")
const IsleSkyGiftsScript = preload("res://scripts/isle/activities/isle_sky_gifts.gd")
const IsleRocksAndDigScript = preload("res://scripts/isle/activities/isle_rocks_and_dig.gd")
const IsleFishingScript = preload("res://scripts/isle/activities/isle_fishing.gd")
const IsleBugsScript = preload("res://scripts/isle/activities/isle_bugs.gd")
const IsleNookMilesScript = preload("res://scripts/isle/meta/isle_nook_miles.gd")
const IsleCritterpediaScript = preload("res://scripts/isle/meta/isle_critterpedia.gd")
const IsleOnboardingScript = preload("res://scripts/isle/facilities/isle_onboarding.gd")
const IsleMuseumScript = preload("res://scripts/isle/facilities/isle_museum.gd")
const IsleItemThumbBakerScript = preload("res://scripts/isle/world/isle_item_thumb_baker.gd")
const IsleUiRootScript = preload("res://scripts/isle/ui/isle_ui_root.gd")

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
var onboarding: IsleOnboardingScript
var museum: IsleMuseumScript
var camera_rig: IsleCameraRigScript
var player_controller: IslePlayerControllerScript
var player_actor: ValleyResidentActor = null
var thumb_baker: IsleItemThumbBakerScript = null
var ui_root: IsleUiRootScript = null

var _world_root: Node3D = null
var _is_booted: bool = false
var _last_rollover_check_s: float = 0.0
var _critter_refresh_acc: float = 0.0
var _live_time_s: float = 0.0
var _last_context_target: Dictionary = {}
var _test_force_photo_fail: bool = false


func boot(p_game: Node, args: PackedStringArray = PackedStringArray(), p_custom_save_root: String = "") -> Dictionary:
	game = p_game
	db = IsleContentDBScript.new()
	db.load_all()
	event_bus = IsleEventBusScript.new()
	save_store = IsleSaveScript.new(p_custom_save_root) if not p_custom_save_root.is_empty() else IsleSaveScript.new()
	session = IsleSessionScript.new(save_store, event_bus)

	var slot := "default"
	var seed_v := 20260501
	var layout_idx := 0
	var has_explicit_layout := false
	var hemi := "north"
	var volatile := false
	var skip_onboarding := false
	for a in args:
		if a == "--volatile-world":
			volatile = true
		elif a == "--isle-skip-onboarding":
			skip_onboarding = true
		elif a.begins_with("--isle-slot="):
			slot = a.substr("--isle-slot=".length())
		elif a.begins_with("--isle-seed="):
			seed_v = int(a.substr("--isle-seed=".length()))
		elif a.begins_with("--isle-layout="):
			layout_idx = int(a.substr("--isle-layout=".length()))
			has_explicit_layout = true
		elif a.begins_with("--isle-hemi="):
			hemi = a.substr("--isle-hemi=".length())
	session.volatile_mode = volatile
	if has_explicit_layout:
		skip_onboarding = true

	clock = IsleClockScript.new()
	clock.initialize_fresh(hemi)
	tile_map = IsleTileMapScript.new()
	wallet = IsleWalletScript.new()
	stamina = IsleStaminaScript.new()
	pockets = IslePocketsScript.new()
	pockets.setup(db, 20)
	tool_ring = IsleToolRingScript.new()
	nook_miles = IsleNookMilesScript.new()
	nook_miles.setup(db)
	trees = IsleTreesScript.new()
	trees.setup(db, tile_map, pockets, wallet, stamina, nook_miles)
	diy = IsleDiyScript.new()
	diy.setup(db)
	sky_gifts = IsleSkyGiftsScript.new()
	rocks_dig = IsleRocksAndDigScript.new()
	critterpedia = IsleCritterpediaScript.new()
	onboarding = IsleOnboardingScript.new()
	museum = IsleMuseumScript.new()
	fishing = IsleFishingScript.new()
	bugs = IsleBugsScript.new()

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
	session.register_module("museum", _wrap_module(museum))

	var open_res := session.open_or_create(slot, seed_v)
	if not bool(open_res.get("ok", false)):
		return open_res

	var is_new := bool(open_res.get("is_new", false))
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
			IsleIslandGenScript.generate_island(tile_map, session.world_seed, layout_idx, hemi, "晴风岛")
			trees.native_fruit = nat_fruit
			_tag_fruit_trees(nat_fruit)
			# Only settle Day-1 rollover immediately when skipping checkin; normal fresh saves settle ONCE at complete_checkin!
			if skip_onboarding:
				var dk := clock.get_current_day_key()
				var ev_init := {"local_sec": clock.get_local_unix_sec(), "current_day_key": dk, "delta_days": 0, "sim_day_keys": [dk], "skipped_excess_days": 0, "rolled_back": false}
				IsleDayRolloverScript.apply_rollover_days(clock, tile_map, trees, nook_miles, db, session.world_seed, ev_init, rocks_dig, sky_gifts, diy)
				onboarding.complete_checkin("四叶", "clover", hemi, layout_idx, clock.get_date_key_string(), nat_fruit)
				onboarding.finish_plaza_briefing(pockets, tile_map)
				var po := tile_map.get_plaza_origin()
				for off in [Vector2i(-5, 4), Vector2i(8, 4), Vector2i(-5, -3), Vector2i(8, -3)]:
					if IsleOnboardingScript.can_pitch_tent_at(tile_map, po.x + off.x, po.y + off.y):
						onboarding.pitch_player_tent(tile_map, pockets, nook_miles, po.x + off.x, po.y + off.y)
						break
				onboarding.phase = IsleOnboardingScript.PHASE_NAMING_CEREMONY
				onboarding.complete_naming_ceremony("晴风岛", nook_miles)
				onboarding.wake_up_day2(wallet)
				wallet.add_pocket_bells(2500, false)
			return {"ok": true}
		)
		if not bool(gen_res.get("ok", false)):
			return gen_res
	elif onboarding.phase != IsleOnboardingScript.PHASE_CHECKIN:
		var was_ro := session.read_only
		var roll_res := check_and_apply_day_rollover()
		if not was_ro and not bool(roll_res.get("ok", false)):
			return roll_res

	tile_nav = IsleTileNavScript.new()
	tile_nav.setup(tile_map)

	_mount_scene_objects()
	_mount_ui()
	_is_booted = true

	if onboarding.phase == IsleOnboardingScript.PHASE_CHECKIN:
		ui_root.onboarding_ui.open_checkin()
	elif onboarding.phase == IsleOnboardingScript.PHASE_LANDED_DOCK:
		_trigger_arrival_greeting()

	return {"ok": true, "slot": slot, "seed": session.world_seed, "layout_id": tile_map.layout_id, "phase": onboarding.phase}


func _validate_cross_module_consistency() -> String:
	if tile_map.landmarks.is_empty():
		return "corrupt_existing_save_missing_landmarks"
	var tent_placement: Dictionary = {}
	for pv in tile_map.placements.values():
		var pd := pv as Dictionary
		if String(pd.get("kind", "")) == "player_tent":
			tent_placement = pd
			break
	if onboarding.phase == IsleOnboardingScript.PHASE_CHECKIN:
		if (nook_miles.get_stat("days_visited") > 0) or (wallet.miles > 0) or (onboarding.player_tent_cell != Vector2i(-1, -1)) or not tent_placement.is_empty():
			return "corrupt_inconsistent_checkin_phase"
	elif onboarding.phase == IsleOnboardingScript.PHASE_LANDED_DOCK:
		if onboarding.player_tent_cell != Vector2i(-1, -1) or not tent_placement.is_empty():
			return "corrupt_landed_dock_unexpected_tent"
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
		if not tile_map.in_bounds(onboarding.player_tent_cell.x + 1, onboarding.player_tent_cell.y + 3):
			return "corrupt_player_tent_entrance_oob"
	return ""


func _tag_fruit_trees(fruit_id: String) -> void:
	for pid_k in tile_map.placements.keys():
		var p: Dictionary = tile_map.placements[pid_k] as Dictionary
		if IsleTreesScript.is_fruit_tree(p):
			p["fruit_id"] = fruit_id
			p["fruit_count"] = 3
			tile_map.placements[pid_k] = p


func _wrap_module(obj: RefCounted) -> RefCounted:
	var w := _ModuleAdapter.new()
	w.target = obj
	return w


class _ModuleAdapter extends RefCounted:
	var target: RefCounted
	func export_state() -> Dictionary:
		return target.call("to_dict") as Dictionary
	func import_state(d: Dictionary) -> void:
		target.call("from_dict", d)
	func validate_state() -> Array[String]:
		if target.has_method("validate_state"):
			return target.call("validate_state") as Array[String]
		return []


func check_and_apply_day_rollover() -> Dictionary:
	# Pause ordinary daily rollover during PHASE_CHECKIN so arrival settles Day-1 strictly ONCE!
	if onboarding != null and onboarding.phase == IsleOnboardingScript.PHASE_CHECKIN:
		return {"ok": true, "rolled": false}
	var ev := clock.evaluate_rollover()
	if not bool(ev.get("needs_commit", false)):
		return {"ok": true, "rolled": false}
	var res := session.commit_op("system", "day_rollover", func() -> Dictionary:
		var sum := IsleDayRolloverScript.apply_rollover_days(clock, tile_map, trees, nook_miles, db, session.world_seed, ev, rocks_dig, sky_gifts, diy)
		return {"ok": true, "summary": sum}
	)
	if bool(res.get("ok", false)):
		event_bus.day_rolled_over.emit(clock.get_current_day_key(), int(ev.get("delta_days", 0)))
		if world_props != null and player_actor != null:
			var pc := IsleTileMapScript.world_to_cell(player_actor.current_anchor_pos.x, player_actor.current_anchor_pos.z)
			world_props.sync_active_props(IsleTileMapScript.cell_to_acre(pc.x, pc.y), 1, true)
		if ui_root != null:
			ui_root.refresh_all_views()
	return res


func _mount_scene_objects() -> void:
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

	# Pause legacy gameplay/HUD/autonomy completely in formal Isle mode
	for pname in ["pocket_hud", "command_input", "gameplay_runtime", "autonomy_director"]:
		var node_v: Variant = game.get(pname) if game != null else null
		if node_v is CanvasItem:
			(node_v as CanvasItem).visible = false
		if node_v is Node:
			(node_v as Node).set_process(false)
			(node_v as Node).set_process_unhandled_input(false)
		if pname == "gameplay_runtime" and node_v is Node:
			var lwv: Variant = (node_v as Node).get("world_visuals")
			if lwv is Node:
				(lwv as Node).set_process(false)
				(lwv as Node).visible = false

	_world_root = Node3D.new()
	_world_root.name = "IsleWorldRoot"
	if sub_vp != null:
		sub_vp.add_child(_world_root)
	else:
		add_child(_world_root)

	terrain_chunks = IsleTerrainChunksScript.new()
	terrain_chunks.name = "IsleTerrainChunks"
	_world_root.add_child(terrain_chunks)
	terrain_chunks.setup(tile_map, cat, mat_g)
	_apply_season_visuals()

	world_props = IsleWorldPropsScript.new()
	world_props.name = "IsleWorldProps"
	_world_root.add_child(world_props)
	world_props.setup(tile_map, cat, db)
	world_props.rebuild_landmarks(onboarding)
	world_props.sync_npcs(onboarding, museum)

	var spawn_c := _get_initial_spawn_cell()
	var spawn_acre := IsleTileMapScript.cell_to_acre(spawn_c.x, spawn_c.y)
	terrain_chunks.set_active_window(spawn_acre, 1)
	world_props.sync_active_props(spawn_acre, 1, true)

	var spawn_w := tile_map.cell_center_world(spawn_c.x, spawn_c.y)
	player_actor = _spawn_player_avatar(spawn_w, cat, loader, onboarding.player_preset)

	camera_rig = IsleCameraRigScript.new()
	camera_rig.name = "IsleCameraRig"
	add_child(camera_rig)
	camera_rig.setup(game, player_actor)

	player_controller = IslePlayerControllerScript.new()
	player_controller.name = "IslePlayerController"
	add_child(player_controller)
	player_controller.setup(game, player_actor, tile_map, tile_nav, terrain_chunks, camera_rig, event_bus)

	event_bus.player_moved_acre.connect(_on_player_moved_acre)

	if game != null:
		game.set("cam_yaw_deg", 0.0)
		game.set("cam_base_yaw_deg", 0.0)
		if game.has_method("set_solar_hour"):
			game.call("set_solar_hour", clock.get_hour_float())


func _apply_season_visuals() -> void:
	if terrain_chunks == null:
		return
	var s_id := clock.get_season_id()
	var snow := 0.85 if s_id == "winter" else 0.0
	terrain_chunks.apply_season_state(s_id, snow)
	if terrain_chunks.mat_ground != null:
		var sid_int := 0 if s_id == "spring" else (1 if s_id == "summer" else (2 if s_id == "autumn" else 3))
		terrain_chunks.mat_ground.set_shader_parameter("season_id", sid_int)
		terrain_chunks.mat_ground.set_shader_parameter("snow_cover", snow)


func _get_initial_spawn_cell() -> Vector2i:
	if onboarding.phase == IsleOnboardingScript.PHASE_LANDED_DOCK:
		var at := tile_map.get_airport_tile()
		return Vector2i(at.x, at.y - 4)
	if onboarding.player_tent_cell.x >= 0:
		return Vector2i(onboarding.player_tent_cell.x + 1, onboarding.player_tent_cell.y + 3)
	var spawn_arr: Array = tile_map.landmarks.get("spawn_tile", [56, 63]) as Array
	return Vector2i(int(spawn_arr[0]), int(spawn_arr[1])) if spawn_arr.size() >= 2 else Vector2i(56, 63)


func _spawn_player_avatar(spawn_pos: Vector3, cat: ValleyCatalog, loader: ValleySceneLoader, preset_id: String) -> ValleyResidentActor:
	var reg: ValleyCharacterRegistry = loader.character_registry if (loader != null and loader.character_registry != null) else ValleyCharacterRegistry.get_shared(cat)
	var pid := preset_id if preset_id in ["clover", "marina", "asya", "whale"] else "clover"
	var rec: Dictionary = reg.get_character_record(pid, true) if reg != null else {}
	var act := ValleyResidentActor.new()
	act.name = "IslePlayerAvatar"
	_world_root.add_child(act)
	var pitch_d := float(game.get("cam_pitch_deg")) if game != null else -31.0
	var yaw_d := float(game.get("cam_yaw_deg")) if game != null else 0.0
	if not rec.is_empty():
		var p_rec := rec.duplicate(true)
		p_rec["id"] = "player"
		p_rec["name"] = onboarding.player_name
		act.setup_resident_from_record(p_rec, spawn_pos, {}, pitch_d, yaw_d, false)
	else:
		act.setup_resident("res://assets/characters/%s_front.png" % pid, spawn_pos, {}, pitch_d, yaw_d, reg)
	act.set_meta("controller", "player")
	return act


func _mount_ui() -> void:
	var cat: ValleyCatalog = game.get("catalog") as ValleyCatalog if game != null else null
	thumb_baker = IsleItemThumbBakerScript.new()
	thumb_baker.name = "IsleItemThumbBaker"
	add_child(thumb_baker)
	thumb_baker.setup(db, cat)

	ui_root = IsleUiRootScript.new()
	ui_root.name = "IsleUiRoot"
	add_child(ui_root)
	ui_root.setup_all(db, tile_map, clock, stamina, nook_miles, onboarding, pockets, wallet, session.world_seed, get_player_cell, thumb_baker)
	ui_root.setup_m2(db, pockets, clock, tool_ring, diy, critterpedia, museum, thumb_baker)
	thumb_baker.thumbnails_ready.connect(func() -> void:
		if ui_root != null:
			ui_root.refresh_all_views()
	)
	thumb_baker.bake_all_async()
	ui_root.interact_requested.connect(_on_world_interact)
	ui_root.pocket_action_requested.connect(_on_pocket_action)
	ui_root.phone_app_requested.connect(_on_phone_app)
	ui_root.claim_plus_requested.connect(_on_claim_plus)
	ui_root.claim_milestone_requested.connect(_on_claim_milestone)
	ui_root.claim_all_miles_requested.connect(_on_claim_all_miles)
	ui_root.title_changed.connect(_on_title_changed)
	ui_root.checkin_completed.connect(_on_checkin_completed)
	ui_root.island_named.connect(_on_island_named)
	ui_root.tool_ring_slot_chosen.connect(_on_tool_ring_chosen)
	ui_root.tool_unequip_requested.connect(_on_tool_unequip)
	ui_root.diy_craft_requested.connect(_on_diy_craft)
	ui_root.museum_assess_requested.connect(_on_museum_assess)
	ui_root.museum_donate_requested.connect(_on_museum_donate)


func _on_player_moved_acre(acre: Vector2i) -> void:
	if world_props != null:
		world_props.sync_active_props(acre, 1, false)


func _process(delta: float) -> void:
	if not _is_booted:
		return
	_live_time_s += delta
	var blocked := ui_root != null and ui_root.is_input_blocked()
	if player_controller != null:
		player_controller.input_blocked = blocked
	if ui_root != null and player_actor != null:
		var pc := get_player_cell()
		ui_root.hud.player_cell = pc
		ui_root.hud.player_moving = player_controller != null and player_controller.is_moving()
		# Tick live fishing bobber, procedural bugs & drifting sky balloons
		if fishing != null and fishing.cast_state != "idle":
			var fev := fishing.tick_cast(delta)
			var evk := String(fev.get("event", "none"))
			if evk == "nibble":
				ValleyPocketUiTheme.play_sfx("hover", self)
			elif evk == "bite":
				ValleyPocketUiTheme.play_sfx("confirm", self)
				ui_root.show_toast("上钩啦！快收杆！")
			elif evk == "escaped":
				ui_root.show_toast("鱼儿悄悄游走了...")
		if bugs != null:
			bugs.tick_bugs(_live_time_s)
		if sky_gifts != null and onboarding.phase == IsleOnboardingScript.PHASE_ACTIVE:
			sky_gifts.tick_balloon(delta, clock.get_local_unix_sec(), session.world_seed, tile_map)
		_critter_refresh_acc += delta
		if _critter_refresh_acc >= 2.2:
			_critter_refresh_acc = 0.0
			var dt := clock.get_datetime()
			var m_now := int(dt.get("month", 6))
			var h_now := int(dt.get("hour", 10))
			if fishing != null:
				fishing.refresh_nearby_shadows(pc, tile_map, db, clock.hemisphere, m_now, h_now, false, session.world_seed)
			if bugs != null:
				bugs.refresh_nearby_bugs(pc, tile_map, db, clock.hemisphere, m_now, h_now, false, session.world_seed)
		if world_props != null:
			world_props.sync_living_critters_and_sky(fishing, bugs, sky_gifts)
		_update_context_prompt(pc)
	_last_rollover_check_s += delta
	if _last_rollover_check_s >= 15.0:
		_last_rollover_check_s = 0.0
		check_and_apply_day_rollover()


func _update_context_prompt(pc: Vector2i) -> void:
	if onboarding.phase == IsleOnboardingScript.PHASE_PITCH_TENT:
		var ghost_c := Vector2i(pc.x - 1, pc.y - 3)
		var valid := IsleOnboardingScript.can_pitch_tent_at(tile_map, ghost_c.x, ghost_c.y)
		world_props.show_tent_ghost(ghost_c, valid)
		_last_context_target = {"kind": "pitch_tent", "cell": ghost_c, "valid": valid}
		ui_root.hud.set_context_prompt("在此搭起帐篷" if valid else "此处空间不足")
		return
	world_props.hide_tent_ghost()

	# 0. Active fishing bobber takes highest priority (instant reel-in on bite!)
	if fishing != null and fishing.cast_state != "idle":
		_last_context_target = {"kind": "reel_fish"}
		ui_root.hud.set_context_prompt("立即收杆！" if fishing.cast_state == "biting" else "拉回鱼线")
		return

	var eq := IsleToolRingScript.get_equipped_tool_info(pockets, db)
	var eq_kind := String(eq.get("tool_kind", ""))
	var fdir := _get_facing_cell_dir()

	# 0b. Balloon overhead with Slingshot equipped
	if eq_kind == "slingshot" and sky_gifts != null and sky_gifts.balloon_active:
		var bc := Vector2i(int(round(sky_gifts.balloon_cell_f.x)), int(round(sky_gifts.balloon_cell_f.y)))
		if Vector2(float(bc.x - pc.x), float(bc.y - pc.y)).length() <= 6.5:
			_last_context_target = {"kind": "shoot_balloon"}
			ui_root.hud.set_context_prompt("弹弓击落气球")
			return

	# 1. Nearby NPC
	var npc := world_props.get_nearest_npc(player_actor.current_anchor_pos, 3.0)
	if not npc.is_empty():
		_last_context_target = {"kind": "npc", "npc_id": String(npc["npc_id"])}
		ui_root.hud.set_context_prompt("与%s交谈" % String(npc["name"]))
		return

	# 2. Standing near own tent entrance on Day 1 Sleep phase
	if onboarding.phase == IsleOnboardingScript.PHASE_DAY1_SLEEP and onboarding.player_tent_cell.x >= 0:
		var door_c := Vector2i(onboarding.player_tent_cell.x + 1, onboarding.player_tent_cell.y + 3)
		if pc.distance_to(door_c) <= 2.0:
			_last_context_target = {"kind": "sleep_tent"}
			ui_root.hud.set_context_prompt("回帐篷休息")
			return

	# 2b. Near Plaza DIY Stump or placed DIY Workbench
	var po := tile_map.get_plaza_origin()
	var diy_stump_c := Vector2i(po.x + 4, po.y + 1)
	if pc.distance_to(diy_stump_c) <= 2.2:
		_last_context_target = {"kind": "diy_workbench"}
		ui_root.hud.set_context_prompt("使用 DIY 工作台")
		return
	for check_wb in [pc + fdir, pc + Vector2i(0, -1), pc + Vector2i(0, 1), pc + Vector2i(-1, 0), pc + Vector2i(1, 0)]:
		var wbp := tile_map.get_placement_at(check_wb.x, check_wb.y)
		if String(wbp.get("item_id", "")) == "furn_diy_workbench":
			_last_context_target = {"kind": "diy_workbench"}
			ui_root.hud.set_context_prompt("使用 DIY 工作台")
			return

	# 3. Vaulting Pole across river / Ladder on cliff
	if eq_kind == "vault_pole":
		var vr := IsleRocksAndDigScript.try_vault_river(pc, fdir, tile_map, pockets, db)
		if bool(vr.get("ok", false)):
			_last_context_target = {"kind": "vault_river", "target_cell": vr["target_cell"]}
			ui_root.hud.set_context_prompt("撑杆跳河")
			return
	if eq_kind == "ladder":
		var lr := IsleRocksAndDigScript.try_climb_cliff(pc, fdir, tile_map, pockets, db)
		if bool(lr.get("ok", false)):
			_last_context_target = {"kind": "climb_cliff", "target_cell": lr["target_cell"]}
			ui_root.hud.set_context_prompt("架梯攀爬悬崖")
			return

	# 4. Rod facing water -> Cast Rod
	if eq_kind == "rod" and fishing != null:
		var wc := fishing.find_water_cell_ahead(pc, fdir, tile_map)
		if wc.x >= 0:
			_last_context_target = {"kind": "cast_rod"}
			ui_root.hud.set_context_prompt("抛竿垂钓")
			return

	# 5. Net equipped -> Swing Net (especially near bug)
	if eq_kind == "net":
		_last_context_target = {"kind": "swing_net"}
		ui_root.hud.set_context_prompt("挥动捕虫网")
		return

	# 6. Ground items / Message Bottle / Weeds / Shells
	for check_c in [pc, pc + fdir, pc + Vector2i(0, 1), pc + Vector2i(0, -1), pc + Vector2i(-1, 0), pc + Vector2i(1, 0)]:
		var gp := tile_map.get_ground_placement_at(check_c.x, check_c.y)
		if not gp.is_empty():
			var k := String(gp.get("kind", ""))
			if k == "message_bottle":
				_last_context_target = {"kind": "pickup_bottle", "pid": String(gp["id"])}
				ui_root.hud.set_context_prompt("拾取漂流瓶")
				return
			if k == "weed":
				_last_context_target = {"kind": "pickup", "cell": check_c}
				ui_root.hud.set_context_prompt("拔除杂草")
				return
			if k == "ground_item" or k == "shell":
				var nm := db.get_item_name(String(gp.get("item_id", "")))
				_last_context_target = {"kind": "pickup", "cell": check_c}
				ui_root.hud.set_context_prompt("拾取 %s" % nm)
				return
			if eq_kind == "shovel" and k in ["fossil_spot", "glow_spot", "clam_spurt", "hole", "glow_hole"]:
				var lbl := "挖掘星星化石" if k == "fossil_spot" else ("挖掘发光地面" if k == "glow_spot" else ("挖掘蛤蜊" if k == "clam_spurt" else "填平地洞"))
				_last_context_target = {"kind": "shovel_cell", "cell": check_c}
				ui_root.hud.set_context_prompt(lbl)
				return

	# 7. Adjacent Rock / Tree / Stump / Money Tree
	for check_c in [pc + fdir, pc + Vector2i(0, -1), pc + Vector2i(0, 1), pc + Vector2i(-1, 0), pc + Vector2i(1, 0)]:
		var bp := tile_map.get_placement_at(check_c.x, check_c.y)
		if bp.is_empty():
			continue
		var bk := String(bp.get("kind", ""))
		if bk == "rock" and (eq_kind == "shovel" or eq_kind == "axe"):
			_last_context_target = {"kind": "hit_rock", "pid": String(bp["id"]), "cell": check_c}
			ui_root.hud.set_context_prompt("碎石" if stamina.current > 0 else "敲击岩石")
			return
		if bk == "stump" and eq_kind == "shovel":
			_last_context_target = {"kind": "shovel_cell", "cell": check_c}
			ui_root.hud.set_context_prompt("铲除树桩")
			return
		if bk == "money_tree":
			_last_context_target = {"kind": "shake_money_tree", "pid": String(bp["id"]), "cell": check_c}
			ui_root.hud.set_context_prompt("摇晃摇钱树")
			return
		if IsleTreesScript.is_tree_kind(bk):
			if eq_kind == "axe":
				_last_context_target = {"kind": "chop_tree", "pid": String(bp["id"]), "cell": check_c}
				ui_root.hud.set_context_prompt("斧头取木")
				return
			_last_context_target = {"kind": "tree", "cell": check_c}
			ui_root.hud.set_context_prompt("摇晃树木")
			return

	# 8. Shovel on bare grass/sand -> dig hole
	if eq_kind == "shovel":
		var ahead := pc + fdir
		if tile_map.in_bounds(ahead.x, ahead.y) and tile_map.get_any_placement_at(ahead.x, ahead.y).is_empty():
			var g := tile_map.get_ground(ahead.x, ahead.y)
			if g in [IsleTileMapScript.Ground.GRASS, IsleTileMapScript.Ground.BEACH]:
				_last_context_target = {"kind": "shovel_cell", "cell": ahead}
				ui_root.hud.set_context_prompt("铲地挖坑")
				return

	_last_context_target = {}
	ui_root.hud.set_context_prompt("")


func _on_world_interact() -> void:
	if _last_context_target.is_empty():
		return
	var k := String(_last_context_target.get("kind", ""))
	var pc := get_player_cell()
	var fdir := _get_facing_cell_dir()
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
		ui_root.open_diy(true)
	elif k == "vault_river" or k == "climb_cliff":
		var dst: Vector2i = _last_context_target["target_cell"] as Vector2i
		ValleyPocketUiTheme.play_sfx("confirm", self)
		teleport_player_to_cell(dst)
		ui_root.show_toast("轻盈跃过溪流！" if k == "vault_river" else "顺利攀上悬崖！")
	elif k == "cast_rod":
		var dt := clock.get_datetime()
		var cr := fishing.cast_rod(pc, fdir, tile_map, pockets, db, clock.hemisphere, int(dt.get("month", 6)), int(dt.get("hour", 10)), false, session.world_seed)
		if bool(cr.get("ok", false)):
			ValleyPocketUiTheme.play_sfx("press", self)
			ui_root.show_toast("噗通～浮标落水，静候鱼儿试探...")
		else:
			ui_root.show_toast("这片水面附近暂时没有鱼影")
	elif k == "reel_fish":
		var r_res := session.commit_op("player", "reel_fish", func() -> Dictionary:
			return fishing.reel_in(pockets, db, critterpedia, nook_miles, clock.get_date_key_string(), session.world_seed)
		)
		if bool(r_res.get("ok", false)):
			ValleyPocketUiTheme.play_sfx("success", self)
			var tag := "【新图鉴！】" if bool(r_res.get("is_new", false)) else ""
			var broke_s := "（钓竿断掉了）" if bool(r_res.get("tool_broke", false)) else ""
			ui_root.show_toast("%s钓到了 %s (%.1fcm)！%s" % [tag, String(r_res.get("name", "")), float(r_res.get("cm", 0.0)), broke_s])
			ui_root.refresh_all_views()
		else:
			ui_root.show_toast("拉早了一点，鱼儿逃走了...")
	elif k == "swing_net":
		var fxz := Vector2(float(fdir.x), float(fdir.y))
		var b_res := session.commit_op("player", "catch_bug", func() -> Dictionary:
			return bugs.swing_net(player_actor.current_anchor_pos, fxz, pockets, db, critterpedia, nook_miles, clock.get_date_key_string(), session.world_seed)
		)
		if bool(b_res.get("ok", false)):
			ValleyPocketUiTheme.play_sfx("success", self)
			var tag := "【新图鉴！】" if bool(b_res.get("is_new", false)) else ""
			var broke_s := "（捕虫网断掉了）" if bool(b_res.get("tool_broke", false)) else ""
			ui_root.show_toast("%s抓到了 %s！%s" % [tag, String(b_res.get("name", "")), broke_s])
			ui_root.refresh_all_views()
		else:
			ValleyPocketUiTheme.play_sfx("press", self)
			if int(b_res.get("scared_count", 0)) > 0:
				ui_root.show_toast("差一点！昆虫受惊飞走了")
	elif k == "shoot_balloon":
		var s_res := session.commit_op("player", "shoot_balloon", func() -> Dictionary:
			return sky_gifts.shoot_balloon(pc, pockets, tile_map, trees, db, nook_miles, session.world_seed)
		)
		if bool(s_res.get("ok", false)):
			ValleyPocketUiTheme.play_sfx("success", self)
			if bool(s_res.get("splashed", false)):
				ui_root.show_toast("啪！礼物盒落进水里沉下去了...")
			else:
				ui_root.show_toast("啪！击落了天空礼物盒，快去拾取吧！")
			world_props.sync_active_props(IsleTileMapScript.cell_to_acre(pc.x, pc.y), 1, true)
			ui_root.refresh_all_views()
	elif k == "pickup_bottle":
		var bpid := String(_last_context_target["pid"])
		var pb := session.commit_op("player", "pickup_bottle", func() -> Dictionary:
			return sky_gifts.pickup_bottle(bpid, tile_map, pockets)
		)
		if bool(pb.get("ok", false)):
			ValleyPocketUiTheme.play_sfx("confirm", self)
			ui_root.show_toast("拾取了漂流瓶里的 DIY 配方卡片！打开口袋学习吧")
			world_props.sync_active_props(IsleTileMapScript.cell_to_acre(pc.x, pc.y), 1, true)
			ui_root.refresh_all_views()
		elif String(pb.get("reason", "")) == "pocket_full":
			ui_root.show_toast("口袋已满，无法拾取漂流瓶")
	elif k == "hit_rock":
		var rpid := String(_last_context_target["pid"])
		var cc: Vector2i = _last_context_target["cell"] as Vector2i
		var h_res := session.commit_op("player", "hit_rock", func() -> Dictionary:
			return rocks_dig.hit_rock(rpid, tile_map, pockets, stamina, trees, wallet, db, nook_miles, Time.get_ticks_msec(), session.world_seed)
		)
		if bool(h_res.get("ok", false)):
			ValleyPocketUiTheme.play_sfx("confirm", self)
			if bool(h_res.get("smashed", false)):
				ui_root.show_toast("咔嚓！消耗 1 体力敲碎了岩石（明日将再生）")
			elif bool(h_res.get("is_money_rock", false)):
				ui_root.show_toast("铃钱石第 %d 击！叮当 +%d 铃钱！" % [int(h_res.get("hit_num", 1)), int(h_res.get("bells", 100))])
			else:
				ui_root.show_toast("岩石第 %d 击：敲出 %s！" % [int(h_res.get("hit_num", 1)), db.get_item_name(String(h_res.get("item_id", "stone")))])
			world_props.sync_active_props(IsleTileMapScript.cell_to_acre(cc.x, cc.y), 1, true)
			ui_root.refresh_all_views()
		else:
			ui_root.show_toast("这块岩石今天的敲击已结束")
	elif k == "shovel_cell":
		var cc: Vector2i = _last_context_target["cell"] as Vector2i
		var sh_res := session.commit_op("player", "shovel_interact", func() -> Dictionary:
			return rocks_dig.shovel_interact(cc, tile_map, pockets, stamina, wallet, db, nook_miles)
		)
		if bool(sh_res.get("ok", false)):
			ValleyPocketUiTheme.play_sfx("confirm", self)
			match String(sh_res.get("action", "")):
				"dug_fossil": ui_root.show_toast("挖出了 未鉴定的化石！拿去给馆长墨羽鉴定吧")
				"dug_glow_spot": ui_root.show_toast("挖出 1,000 铃钱！往发光坑埋入铃钱袋可种摇钱树")
				"dug_clam": ui_root.show_toast("挖出了一枚 蛤蜊！（可制作鱼饲料）")
				"filled_hole": ui_root.show_toast("已填平地洞")
				"dug_stump": ui_root.show_toast("已铲除树桩")
			world_props.sync_active_props(IsleTileMapScript.cell_to_acre(cc.x, cc.y), 1, true)
			ui_root.refresh_all_views()
		elif String(sh_res.get("reason", "")) == "pocket_full":
			ui_root.show_toast("口袋已满，请先腾出空位")
	elif k == "chop_tree":
		var tpid := String(_last_context_target["pid"])
		var cc: Vector2i = _last_context_target["cell"] as Vector2i
		var ch_res := session.commit_op("player", "chop_tree", func() -> Dictionary:
			return rocks_dig.chop_tree(tpid, tile_map, pockets, trees, db, nook_miles, session.world_seed)
		)
		if bool(ch_res.get("ok", false)):
			ValleyPocketUiTheme.play_sfx("press", self)
			world_props.play_tree_shake(tpid)
			var wname := db.get_item_name(String(ch_res.get("wood_id", "wood_normal")))
			if bool(ch_res.get("felled", false)):
				ui_root.show_toast("大树倒下变成了树桩！（树桩还会吸引天牛哦）")
			elif not String(ch_res.get("wood_id", "")).is_empty():
				ui_root.show_toast("砍下了 %s！" % wname)
			world_props.sync_active_props(IsleTileMapScript.cell_to_acre(cc.x, cc.y), 1, true)
			ui_root.refresh_all_views()
		else:
			ui_root.show_toast("这棵树今天的木材已经取完啦")
	elif k == "shake_money_tree":
		var mpid := String(_last_context_target["pid"])
		var cc: Vector2i = _last_context_target["cell"] as Vector2i
		var mr := session.commit_op("player", "shake_money_tree", func() -> Dictionary:
			return rocks_dig.shake_money_tree(mpid, tile_map, wallet)
		)
		if bool(mr.get("ok", false)):
			ValleyPocketUiTheme.play_sfx("success", self)
			ui_root.show_toast("叮当！摇钱树收获 %s 铃钱！" % IsleWalletScript.format_number(int(mr.get("total_bells", 0))))
			world_props.sync_active_props(IsleTileMapScript.cell_to_acre(cc.x, cc.y), 1, true)
			ui_root.refresh_all_views()
	elif k == "pickup":
		var cc: Vector2i = _last_context_target["cell"] as Vector2i
		var res := session.commit_op("player", "pickup_item", func() -> Dictionary:
			return trees.pickup_at(cc.x, cc.y)
		)
		if bool(res.get("ok", false)):
			ValleyPocketUiTheme.play_sfx("confirm", self)
			var nm := db.get_item_name(String(res.get("item_id", "")))
			ui_root.show_toast("获得 %s" % nm)
			world_props.sync_active_props(IsleTileMapScript.cell_to_acre(cc.x, cc.y), 1, true)
			ui_root.refresh_all_views()
		elif String(res.get("reason", "")) == "pocket_full":
			ui_root.show_toast("口袋已满，请先整理或放下物品")
	elif k == "tree":
		var cc: Vector2i = _last_context_target["cell"] as Vector2i
		var res := session.commit_op("player", "shake_tree", func() -> Dictionary:
			return trees.shake_tree_at(cc.x, cc.y, clock.get_current_day_key(), session.world_seed)
		)
		if bool(res.get("ok", false)):
			ValleyPocketUiTheme.play_sfx("press", self)
			world_props.play_tree_shake(String(res.get("tree_id", "")))
			var out := String(res.get("outcome", "rustle"))
			match out:
				"fruit": ui_root.show_toast("摇落了熟透的 %s！" % db.get_item_name(String(res.get("fruit_id", "fruit_apple"))))
				"furniture": ui_root.show_toast("哇！树冠里掉下一件 %s！" % db.get_item_name(String(res.get("item_id", ""))))
				"bells": ui_root.show_toast("叮当！掉下了 100 铃钱！")
				"wasp": ui_root.show_toast("小心！摇落了一个蜂巢！")
				"branch": ui_root.show_toast("树梢落下一根树枝")
			world_props.sync_active_props(IsleTileMapScript.cell_to_acre(cc.x, cc.y), 1, true)
			ui_root.refresh_all_views()


func _on_checkin_completed(p_name: String, preset_id: String, hemi: String, layout_idx: int) -> void:
	if onboarding.phase != IsleOnboardingScript.PHASE_CHECKIN:
		ui_root.show_toast("当前阶段无法重复登记")
		return
	var fruit_pool := db.get_native_fruit_candidates()
	var rng := IsleRngScript.for_stream(session.world_seed, "native_fruit", layout_idx)
	var nat_fruit := fruit_pool[rng.randi_range(0, fruit_pool.size() - 1)] if not fruit_pool.is_empty() else "fruit_apple"
	var res := session.commit_op("player", "complete_checkin", func() -> Dictionary:
		if onboarding.phase != IsleOnboardingScript.PHASE_CHECKIN:
			return {"ok": false, "reason": "not_in_checkin"}
		clock.initialize_fresh(hemi)
		IsleIslandGenScript.generate_island(tile_map, session.world_seed, layout_idx, hemi, "晴风岛")
		trees.native_fruit = nat_fruit
		trees.daily_secret_day = -1
		nook_miles.stats.clear()
		nook_miles.plus_day_key = -1
		_tag_fruit_trees(nat_fruit)
		var dk := clock.get_current_day_key()
		var ev_init := {"local_sec": clock.get_local_unix_sec(), "current_day_key": dk, "delta_days": 0, "sim_day_keys": [dk], "skipped_excess_days": 0, "rolled_back": false}
		IsleDayRolloverScript.apply_rollover_days(clock, tile_map, trees, nook_miles, db, session.world_seed, ev_init, rocks_dig, sky_gifts, diy)
		return onboarding.complete_checkin(p_name, preset_id, hemi, layout_idx, clock.get_date_key_string(), nat_fruit)
	)
	if not bool(res.get("ok", false)):
		ui_root.show_toast("存档保存失败，请检查存档状态后重试")
		return
	ui_root.onboarding_ui.close_ui()
	tile_nav.setup(tile_map)
	terrain_chunks.sync_grid_data_texture()
	_apply_season_visuals()
	var spawn_c := _get_initial_spawn_cell()
	var acre := IsleTileMapScript.cell_to_acre(spawn_c.x, spawn_c.y)
	terrain_chunks.clear_all_chunks()
	terrain_chunks.set_active_window(acre, 1, true)
	world_props.clear_dynamic_props()
	world_props.rebuild_landmarks(onboarding)
	world_props.sync_npcs(onboarding, museum)
	world_props.sync_active_props(acre, 1, true)
	# Apply the player's newly selected appearance preset immediately!
	_apply_player_preset(onboarding.player_preset, tile_map.cell_center_world(spawn_c.x, spawn_c.y))
	teleport_player_to_cell(spawn_c)
	ui_root.refresh_all_views()
	_trigger_arrival_greeting()


func _apply_player_preset(preset_id: String, pos: Vector3) -> void:
	if player_actor == null or _world_root == null:
		return
	var cat: ValleyCatalog = game.get("catalog") as ValleyCatalog if game != null else null
	var loader: ValleySceneLoader = game.get("scene_loader") as ValleySceneLoader if game != null else null
	var old_actor := player_actor
	player_actor = _spawn_player_avatar(pos, cat, loader, preset_id)
	if camera_rig != null:
		camera_rig.target_actor = player_actor
		camera_rig.snap_immediate(pos)
	if player_controller != null:
		player_controller.actor = player_actor
		player_actor.begin_driven_control()
	if old_actor != null and is_instance_valid(old_actor):
		old_actor.queue_free()


func _trigger_arrival_greeting() -> void:
	ui_root.open_dialogue([
		{"speaker_id": "steward_mai", "text": "欢迎登上这座崭新的无人海岛，%s！我是负责岛屿移居事务的麦叔。" % onboarding.player_name},
		{"speaker_id": "twin_lizi", "text": "栗子和松果已经把服务处帐篷搭在中央红砖广场啦，往前走就能看到大家！"},
		{"speaker_id": "steward_mai", "text": "先到广场和我汇合吧，我把露营帐篷包交给你，挑块心仪的草坪安顿下来。"},
	])


func _talk_to_npc(npc_id: String) -> void:
	var gr := session.commit_op("player", "greet_npc", func() -> Dictionary:
		nook_miles.record_stat("villagers_greeted", 1)
		return {"ok": true}
	)
	if not bool(gr.get("ok", false)):
		ui_root.show_toast("当前处于只读恢复模式，互动进度未写入存档" if session.read_only else "互动记录保存失败，请检查存档状态")
	if npc_id == "steward_mai":
		_talk_to_steward()
		return
	if npc_id == "curator_moyu":
		ui_root.open_museum()
		return
	var nm := db.get_npc_name(npc_id)
	match npc_id:
		"twin_lizi":
			ui_root.open_dialogue([{"speaker_id": "twin_lizi", "text": "摇晃附近的果树就能收获熟透的%s，反复轻摇还能找到树枝哦！" % db.get_item_name(onboarding.native_fruit)}])
		"twin_songguo":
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
				world_props.sync_npcs(onboarding, museum)
				var pc := get_player_cell()
				world_props.sync_active_props(IsleTileMapScript.cell_to_acre(pc.x, pc.y), 1, true)
				ui_root.show_toast("获得 露营帐篷包！")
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
					ui_root.onboarding_ui.open_naming("晴风岛")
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
			ui_root.onboarding_ui.open_naming("晴风岛")
		IsleOnboardingScript.PHASE_DAY1_SLEEP:
			ui_root.open_dialogue([{"speaker_id": "steward_mai", "text": "新岛名听着真舒心！忙碌了一天，回你的露营帐篷好好睡一觉吧，明天一早有份大礼送你。"}])
		_:
			var debt_s := "移居套餐剩余 %s 里（或 %s 铃钱）" % [IsleWalletScript.format_number(onboarding.relocation_debt_miles), IsleWalletScript.format_number(onboarding.relocation_debt_bells)]
			var choices: Array = [{"id": "diy", "label": "使用 DIY 工作台"}]
			var critter_slot := _find_first_donatable_critter_slot()
			if museum.stage == IsleMuseumScript.STAGE_NONE and critter_slot >= 0:
				choices.append({"id": "donate_mai", "label": "交出生物筹建博物馆 (%d/5)" % museum.total_donations()})
			choices.append({"id": "miles", "label": "查看晴风里程"})
			choices.append({"id": "bye", "label": "我先去逛逛"})
			ui_root.open_dialogue([{
				"speaker_id": "steward_mai",
				"text": "欢迎来到%s服务处！%s。广场右边的树桩可以随时动手做 DIY 哦。" % [onboarding.island_name, debt_s],
				"choices": choices,
			}], func(cid: String) -> void:
				if cid == "miles":
					ui_root.open_miles()
				elif cid == "diy":
					ui_root.open_diy(true)
				elif cid == "donate_mai":
					_do_donate_to_mai()
			)


func _do_pitch_tent(tc: Vector2i) -> void:
	var res := session.commit_op("player", "pitch_tent", func() -> Dictionary:
		return onboarding.pitch_player_tent(tile_map, pockets, nook_miles, tc.x, tc.y)
	)
	if not bool(res.get("ok", false)):
		var rr := String(res.get("reason", ""))
		if rr == "pocket_full_for_gifts":
			ui_root.show_toast("请至少留出 1 个空位，以便收下麦叔赠送的露营床与营地灯")
		else:
			ui_root.show_toast("此处无法搭起帐篷或保存失败")
		return
	ValleyPocketUiTheme.play_sfx("success", self)
	tile_nav.patch_acre(IsleTileMapScript.cell_to_acre(tc.x, tc.y).x, IsleTileMapScript.cell_to_acre(tc.x, tc.y).y)
	world_props.hide_tent_ghost()
	world_props.sync_active_props(IsleTileMapScript.cell_to_acre(tc.x, tc.y), 1, true)
	ui_root.refresh_all_views()
	ui_root.open_dialogue([
		{"speaker_id": "steward_mai", "text": "漂亮的露营选址！行军床和露营灯已经放进你的口袋啦。"},
		{"speaker_id": "steward_mai", "text": "接下来收集 10 根树枝和 6 个%s回广场找我，我们一起点起迎新篝火！" % db.get_item_name(onboarding.native_fruit)},
	])


func _on_island_named(chosen_name: String) -> void:
	var res := session.commit_op("player", "name_island", func() -> Dictionary:
		tile_map.island_name = chosen_name
		return onboarding.complete_naming_ceremony(chosen_name, nook_miles)
	)
	if not bool(res.get("ok", false)):
		ui_root.show_toast("岛屿命名保存失败，请重试")
		return
	ui_root.onboarding_ui.close_ui()
	ui_root.refresh_all_views()
	ui_root.open_dialogue([
		{"speaker_id": "steward_mai", "text": "全票通过！从今晚起，这里就是「%s」啦！干杯！" % onboarding.island_name},
		{"speaker_id": "steward_mai", "text": "夜深了，回你的露营帐篷好好休息吧，明早见！"},
	])


func _do_sleep_into_day2() -> void:
	var res := session.commit_op("player", "sleep_day1_to_day2", func() -> Dictionary:
		clock.advance_to_next_morning(8)
		var ev := clock.evaluate_rollover()
		IsleDayRolloverScript.apply_rollover_days(clock, tile_map, trees, nook_miles, db, session.world_seed, ev, rocks_dig, sky_gifts, diy)
		return onboarding.wake_up_day2(wallet)
	)
	if not bool(res.get("ok", false)):
		ui_root.show_toast("入睡存档保存失败，请稍后重试")
		return
	if game != null and game.has_method("set_solar_hour"):
		game.call("set_solar_hour", clock.get_hour_float())
	world_props.rebuild_landmarks(onboarding)
	var pc := get_player_cell()
	world_props.sync_active_props(IsleTileMapScript.cell_to_acre(pc.x, pc.y), 1, true)
	ui_root.refresh_all_views()
	ui_root.open_dialogue([
		{"speaker_id": "steward_mai", "text": "早安，%s！欢迎迎来「%s」崭新的清晨！" % [onboarding.player_name, onboarding.island_name]},
		{"speaker_id": "steward_mai", "text": "这是专属岛民的「晴风手机」，地图、护照与里程+ 都已经装好，左上角随时能打开。"},
		{"speaker_id": "steward_mai", "text": "另外，这次移居套餐的费用是 49,800 铃钱——也可以用 5,000 晴风里数轻松结清，慢慢享受海岛生活吧！"},
	])


func _on_pocket_action(action: String, slot_idx: int, extra: Dictionary) -> void:
	var pc := get_player_cell()
	var fdir := _get_facing_cell_dir()
	var res := session.commit_op("player", "pocket_%s" % action, func() -> Dictionary:
		match action:
			"sort":
				pockets.sort_pockets()
				return {"ok": true}
			"equip":
				return {"ok": pockets.equip_slot(slot_idx)}
			"unequip":
				pockets.unequip()
				return {"ok": true}
			"eat":
				return trees.eat_from_pocket(slot_idx)
			"split_one":
				return pockets.split_one(slot_idx)
			"drop":
				return trees.drop_from_pocket(slot_idx, pc, fdir)
			"place":
				return trees.place_furniture_from_pocket(slot_idx, pc, fdir)
			"open_bag":
				return pockets.open_bells_bag(slot_idx, wallet)
			"split_bells":
				return pockets.split_bells_bag(int(extra.get("amount", 1000)), wallet)
			"learn_recipe":
				return diy.learn_card_from_pocket(pockets, slot_idx, nook_miles)
			"open_present":
				return sky_gifts.open_present(slot_idx, pockets, wallet, diy, db, session.world_seed)
			"scatter_bait":
				var dt_b := clock.get_datetime()
				return fishing.scatter_bait(pc, fdir, tile_map, pockets, db, clock.hemisphere, int(dt_b.get("month", 6)), int(dt_b.get("hour", 10)), false, session.world_seed)
			"bury_bells":
				var gh_pid := _find_adjacent_glow_hole(pc, fdir)
				if gh_pid.is_empty():
					return {"ok": false, "reason": "no_glow_hole"}
				return rocks_dig.bury_bells_in_glow_hole(gh_pid, slot_idx, tile_map, pockets, db, session.world_seed)
			"pitch_tent":
				return {"ok": true, "close_and_pitch": true}
			_:
				return {"ok": false, "reason": "unknown_action"}
	)
	if bool(res.get("close_and_pitch", false)):
		ui_root.close_all_modals()
		_on_world_interact()
		return
	if bool(res.get("ok", false)):
		if action == "eat":
			ui_root.show_toast("元气满满！体力 %d / 10" % stamina.current)
		elif action == "split_bells":
			ui_root.show_toast("已分出 %s 铃钱袋" % IsleWalletScript.format_number(int(extra.get("amount", 1000))))
		elif action == "open_bag":
			ui_root.show_toast("已收回 %s 铃钱到钱包" % IsleWalletScript.format_number(int(res.get("amount", 0))))
		elif action == "learn_recipe":
			var rec := db.get_recipe(String(res.get("recipe_id", "")))
			ui_root.show_toast("学会了新配方：%s！" % db.get_item_name(String(rec.get("output", ""))))
		elif action == "open_present":
			ui_root.show_toast("拆开了礼物盒！获得 %s ×%d" % [db.get_item_name(String(res.get("reward_id", ""))), int(res.get("qty", 1))])
		elif action == "scatter_bait":
			ui_root.show_toast("撒下鱼饲料！水面聚起了新鱼影")
		elif action == "bury_bells":
			ui_root.show_toast("埋下了 %s 铃钱！3 天后将结出摇钱树！" % IsleWalletScript.format_number(int(res.get("buried_amount", 1000))))
		world_props.sync_active_props(IsleTileMapScript.cell_to_acre(pc.x, pc.y), 1, true)
		ui_root.refresh_all_views()
	else:
		var r := String(res.get("reason", ""))
		if r == "pocket_full": ui_root.show_toast("口袋已满")
		elif r == "stamina_full": ui_root.show_toast("体力已经满格啦")
		elif r == "insufficient_bells": ui_root.show_toast("随身铃钱不足")
		elif r == "blocked": ui_root.show_toast("前方格子无法摆放")
		elif r == "already_learned": ui_root.show_toast("这份配方你已经学过啦")
		elif r == "no_water_ahead": ui_root.show_toast("请面向水面再撒鱼饲料")
		elif r == "no_glow_hole": ui_root.show_toast("请站到发光坑旁边再埋下铃钱")


func _on_phone_app(app_id: String) -> void:
	match app_id:
		"nook_miles": ui_root.open_miles()
		"critterpedia": ui_root.open_critterpedia()
		"diy": ui_root.open_diy(false)
		"map": ui_root.open_map()
		"passport": ui_root.open_passport()
		"camera":
			if _test_force_photo_fail or DisplayServer.get_name() == "headless" or get_viewport() == null or get_viewport().get_texture() == null:
				ui_root.show_toast("海岛留影画面未就绪，未能保存")
				return
			var img := get_viewport().get_texture().get_image()
			if img == null or img.is_empty():
				ui_root.show_toast("海岛留影画面为空，未能保存")
				return
			var pdir := ProjectSettings.globalize_path("user://isles/photos")
			if DirAccess.make_dir_recursive_absolute(pdir) != OK:
				ui_root.show_toast("海岛留影目录创建失败")
				return
			var photo_path := "%s/photo_%d_%d.png" % [pdir, int(Time.get_unix_time_from_system()), Time.get_ticks_usec()]
			if img.save_png(photo_path) != OK:
				ui_root.show_toast("海岛留影写入失败，请检查磁盘空间")
				return
			var ph_res := session.commit_op("player", "take_photo", func() -> Dictionary:
				nook_miles.record_stat("photos_taken", 1)
				return {"ok": true}
			)
			if not bool(ph_res.get("ok", false)):
				ui_root.show_toast("留影记录保存失败（只读或存档异常）")
				return
			ui_root.show_toast("咔嚓！海岛留影已保存")
			ui_root.refresh_all_views()
		"rescue":
			var po := tile_map.get_plaza_origin()
			teleport_player_to_cell(Vector2i(po.x + 3, po.y + 6))
			ui_root.show_toast("海风救援已将你安全送回广场")


func _on_claim_plus(slot_idx: int) -> void:
	var res := session.commit_op("player", "claim_miles_plus", func() -> Dictionary:
		return nook_miles.claim_plus_card(slot_idx, wallet, session.world_seed)
	)
	if bool(res.get("ok", false)):
		ui_root.show_toast("领取 +%d 里数！已刷新新任务" % int(res.get("reward", 0)))
		ui_root.refresh_all_views()


func _on_claim_milestone(mid: String, tier_idx: int) -> void:
	var dt := clock.get_datetime()
	var dshort := "%d/%d" % [int(dt.get("month", 1)), int(dt.get("day", 1))]
	var res := session.commit_op("player", "claim_milestone", func() -> Dictionary:
		return nook_miles.claim_milestone_tier(mid, tier_idx, wallet, dshort)
	)
	if bool(res.get("ok", false)):
		ui_root.show_toast("盖章完成！+%d 里数，解锁新称号词条" % int(res.get("reward", 0)))
		ui_root.refresh_all_views()


func _on_claim_all_miles() -> void:
	var dt := clock.get_datetime()
	var dshort := "%d/%d" % [int(dt.get("month", 1)), int(dt.get("day", 1))]
	var res := session.commit_op("player", "claim_all_miles", func() -> Dictionary:
		var total_gain := 0
		for i in range(nook_miles.active_plus_cards.size()):
			if nook_miles.can_claim_plus_card(i):
				var cr := nook_miles.claim_plus_card(i, wallet, session.world_seed)
				if bool(cr.get("ok", false)):
					total_gain += int(cr.get("reward", 0))
		for m in db.milestones:
			var md := m as Dictionary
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
		ui_root.show_toast("已全部领取 +%d 里数！" % int(res.get("reward", 0)))
		ui_root.refresh_all_views()


func _on_title_changed(pref: String, suff: String) -> void:
	var tr_res := session.commit_op("player", "change_passport_title", func() -> Dictionary:
		return {"ok": nook_miles.set_passport_title(pref, suff)}
	)
	if not bool(tr_res.get("ok", false)):
		ui_root.show_toast("称号修改保存失败")
		return
	ui_root.refresh_all_views()


func _on_tool_ring_chosen(ring_idx: int) -> void:
	var res := session.commit_op("player", "equip_tool_ring", func() -> Dictionary:
		return tool_ring.equip_from_ring(ring_idx, pockets)
	)
	if bool(res.get("ok", false)):
		ValleyPocketUiTheme.play_sfx("confirm", self)
		if bool(res.get("unequipped", false)):
			ui_root.show_toast("已收起工具")
		else:
			ui_root.show_toast("已装备 %s" % db.get_item_name(String(res.get("item_id", ""))))
		ui_root.refresh_all_views()


func _on_tool_unequip() -> void:
	session.commit_op("player", "unequip_tool", func() -> Dictionary:
		pockets.unequip()
		return {"ok": true}
	)
	ui_root.show_toast("已收起手持工具")
	ui_root.refresh_all_views()


func _on_diy_craft(recipe_id: String, batch_qty: int) -> void:
	var res := session.commit_op("player", "craft_diy", func() -> Dictionary:
		var cr := diy.craft(recipe_id, pockets, nook_miles, batch_qty)
		if bool(cr.get("ok", false)):
			tool_ring.auto_fill_from_pockets(pockets, db)
		return cr
	)
	if bool(res.get("ok", false)):
		ValleyPocketUiTheme.play_sfx("success", self)
		ui_root.show_toast("制作完成！获得 %s ×%d" % [db.get_item_name(String(res.get("output", ""))), int(res.get("qty", 1))])
		ui_root.refresh_all_views()
	else:
		ui_root.show_toast("口袋空间或材料不足，未能制作")


func _on_museum_assess() -> void:
	var res := session.commit_op("player", "assess_fossils", func() -> Dictionary:
		return museum.assess_all_fossils(pockets, db, session.world_seed, nook_miles)
	)
	if bool(res.get("ok", false)):
		ValleyPocketUiTheme.play_sfx("success", self)
		var arr: Array = res.get("assessed", []) as Array
		var first_d: Dictionary = arr[0] as Dictionary if not arr.is_empty() else {}
		var blurb := "鉴定完成 %d 件！%s：%s" % [arr.size(), String(first_d.get("name", "")), String(first_d.get("blurb", ""))]
		ui_root.museum_modal.set_status_blurb(blurb)
		ui_root.show_toast("馆长墨羽已鉴定 %d 件化石！" % arr.size())
		ui_root.refresh_all_views()


func _on_museum_donate(slot_indices: Array) -> void:
	var res := session.commit_op("player", "donate_museum", func() -> Dictionary:
		return museum.batch_donate(slot_indices, pockets, critterpedia, db, nook_miles)
	)
	if bool(res.get("ok", false)):
		ValleyPocketUiTheme.play_sfx("success", self)
		var cnt := int(res.get("count", 0))
		var msg := "呼呼～感谢你捐赠 %d 件珍贵藏品！" % cnt
		if bool(res.get("hall_upgrade_ready", false)):
			msg += " 馆藏已满 15 件，宏伟主馆即将动工！"
		ui_root.museum_modal.set_status_blurb(msg)
		ui_root.show_toast("成功捐赠 %d 件藏品给博物馆！" % cnt)
		ui_root.refresh_all_views()


func _find_first_donatable_critter_slot() -> int:
	for i in range(pockets.slots.size()):
		var sd := pockets.slots[i] as Dictionary
		if sd.is_empty():
			continue
		var iid := String(sd.get("id", ""))
		if db.get_item_category(iid) in ["fish", "bug", "sea"] and museum.can_donate_item(iid, db):
			return i
	return -1


func _do_donate_to_mai() -> void:
	var slot_i := _find_first_donatable_critter_slot()
	if slot_i < 0:
		return
	var res := session.commit_op("player", "donate_to_mai", func() -> Dictionary:
		return museum.donate_to_mai_for_unlock(slot_i, pockets, tile_map, critterpedia, db, nook_miles)
	)
	if bool(res.get("ok", false)):
		ValleyPocketUiTheme.play_sfx("success", self)
		if bool(res.get("unlocked_tent", false)):
			var pc := get_player_cell()
			tile_nav.setup(tile_map)
			world_props.sync_npcs(onboarding, museum)
			world_props.sync_active_props(IsleTileMapScript.cell_to_acre(pc.x, pc.y), 1, true)
			ui_root.open_dialogue([
				{"speaker_id": "steward_mai", "text": "集齐 5 种珍贵生物啦！我的老朋友馆长「墨羽」已经赶来搭起了博物帐篷！"},
				{"speaker_id": "curator_moyu", "text": "呼呼～今后未鉴定的化石与新发现的鱼虫，都尽管交给我墨羽来保管吧！"},
			])
		else:
			ui_root.show_toast("已交给麦叔记录！还差 %d 种解锁博物馆帐篷" % int(res.get("remaining_for_tent", 0)))
		ui_root.refresh_all_views()


func _find_adjacent_glow_hole(pc: Vector2i, fdir: Vector2i) -> String:
	for c in [pc + fdir, pc, pc + Vector2i(0, 1), pc + Vector2i(0, -1), pc + Vector2i(-1, 0), pc + Vector2i(1, 0)]:
		var p := tile_map.get_ground_placement_at(c.x, c.y)
		if String(p.get("kind", "")) == "glow_hole":
			return String(p.get("id", ""))
	return ""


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
	if player_actor == null or tile_map == null:
		return
	var wp := tile_map.cell_center_world(cell.x, cell.y)
	player_actor.current_anchor_pos = wp
	player_actor.position = wp
	var acre := IsleTileMapScript.cell_to_acre(cell.x, cell.y)
	if terrain_chunks != null:
		terrain_chunks.set_active_window(acre, 1)
	if world_props != null:
		world_props.sync_active_props(acre, 1, true)
	if camera_rig != null:
		camera_rig.snap_immediate(wp)
	if player_controller != null:
		player_controller.cancel_click_walk()
