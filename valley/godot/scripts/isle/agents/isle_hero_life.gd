extends RefCounted
## Owns transient plans only. Every completed action and its facts share a world commit.
const Living = preload("res://scripts/isle/agents/isle_agent_living.gd")
const Navigation = preload("res://scripts/isle/agents/isle_agent_navigation.gd")
const Cabin = preload("res://scripts/isle/facilities/isle_cabin.gd")
const Life = preload("res://scripts/isle/social/isle_daily_life.gd")
const TileMapData = preload("res://scripts/isle/world/isle_tile_map.gd")
const House = preload("res://scripts/isle/agents/isle_housekeeping.gd")
const Gathering = preload("res://scripts/isle/agents/isle_resource_gathering.gd")
const Routine = preload("res://scripts/isle/agents/isle_routine.gd")
const CabinUi = preload("res://scripts/isle/ui/isle_cabin_ui.gd")
const IDLE_SECONDS := 45.0
const CAN := "tool_flimsy_watering_can"
var idle := 0.0
var walking := false
var generation := 0
var player_hold := 0.0
var elapsed := 0.0
var wake_grace := 0.0
var angling := false
var cast_time := 0.0
var routine := Routine.new()
var activity := ""
var remaining := 0.0
var indoors := false
var leave_home := false
# Control may change between falling asleep and getting up, including across reloads.
var resume_after_rest := false
var walking_to_bed := false
var rest_bubble := 0.0
var book_source := ""
# The route belongs to the resident. A new lease changes who may direct it.
const AT_HOME := ["decorate", "read", "sit", "rest", "sleep"]
const LEISURE := AT_HOME + ["stroll", "view", "shop"]
var plan := {}
var outcomes := []
var pending := {}
var travel_phase := "walking"


func status() -> Dictionary:
	var current := plan.duplicate()
	if not current.is_empty():
		current["phase"] = activity if not activity.is_empty() else travel_phase
		if not activity.is_empty():
			current["seconds_left_in_phase"] = ceili(remaining)
	return {"current": current, "recent": outcomes.duplicate(true)}


func _end_plan(state: String, reason := "") -> void:
	if plan.is_empty():
		return
	plan["state"] = state
	if not reason.is_empty():
		plan["reason"] = reason
	outcomes.push_front(plan)
	if outcomes.size() > 12:
		outcomes.pop_back()
	plan = {}
	pending = {}


func _continuing(k: Node) -> bool:
	return not plan.is_empty() or local(k)


func direct(k: Node, verb: String, args: Dictionary) -> Dictionary:
	if not k.villagers.manager_only or k.session.read_only or k.session.commit_unknown_locked:
		return {"ok": false, "reason": "unavailable"}
	if blocked(k) or (k.fishing.cast_state != "idle" and not (angling and verb == "cancel_activity")) or k.villagers.life.mode != "awake" or (k.player_controller.is_moving() and not walking):
		return {"ok": false, "reason": "player_priority_active"}
	if args.get("action_id", "") != plan.get("action_id", ""):
		return {"ok": false, "reason": "activity_changed", "current": status().current}
	if verb != "start_activity":
		if plan.is_empty():
			return {"ok": false, "reason": "no_activity"}
		var id: String = plan.action_id
		if verb == "cancel_activity":
			interrupt(k)
		elif activity == plan.kind:
			remaining = 0.0
		elif book_source.is_empty() or activity == "take_book":
			return {"ok": false, "reason": "not_started"}
		else:
			return {"ok": false, "reason": "already_finishing"}
		return {"ok": true, "action_id": id}
	var kind = args.get("kind")
	if kind not in LEISURE or not args.get("uid", "") is String:
		return {"ok": false, "reason": "invalid_params"}
	var option := {"kind": kind}
	var stage = k.interior_stage
	if stage.is_active and stage.site_id not in [Cabin.SITE, "home:player"]:
		return {"ok": false, "reason": "wrong_location"}
	if kind == "shop":
		if bool(k.villagers.get("cabin_pending")):
			return {"ok": false, "reason": "cabin_pending"}
		option.room = args.get("room", "left")
		if not option.room is String or not Cabin.TITLES.has(option.room):
			return {"ok": false, "reason": "wrong_location"}
	elif kind in AT_HOME:
		var at_home: bool = stage.is_active and stage.site_id == "home:player"
		option.room = args.get("room", stage.room_id if at_home and kind != "decorate" else "main")
		if k.onboarding.player_tent_cell.x < 0 or not option.room is String or option.room not in k.home.get_unlocked_rooms():
			return {"ok": false, "reason": "wrong_location"}
		if kind != "decorate":
			for item in k.home.rooms[option.room].items:
				if args.get("uid", "") != "" and item.uid != args.uid:
					continue
				if kind == "read" and item.id == "furn_bookshelf":
					option.uid = item.uid
					break
				if k.db.item_has_tag(item.id, "bed" if kind in ["rest", "sleep"] else "seat"):
					option.uid = item.uid
			if not option.has("uid"):
				return {"ok": false, "reason": "missing_furniture"}
	if not plan.is_empty():
		interrupt(k)
	leave_home = false
	if not start(k, option):
		return {"ok": false, "reason": "unreachable"}
	return {"ok": true, "action_id": plan.action_id, "kind": kind}


func local(k: Node) -> bool:
	return k.autonomy.get_owner("clover") == "autonomy" and not k.resident_gateway.is_resident_ai_online("clover")


func interrupt(k: Node, player := false) -> void:
	_end_plan("interrupted")
	if not activity.is_empty() or not book_source.is_empty():
		_finish_activity(k, true)
	if indoors or walking_to_bed:
		leave_home = true
	indoors = false
	if walking and k.player_controller != null:
		k.player_controller.cancel_click_walk()
	if angling:
		k.fishing.cancel_cast()
		_end_cast(k)
	walking = false
	walking_to_bed = false
	if player:
		resume_after_rest = false
		leave_home = false
	generation += 1
	idle = 0.0
	if player:
		player_hold = 1.0
		if k.villagers.manager_only and k.villagers.life.mode != "awake":
			request_rest(k, "awake")


func blocked(k: Node, waking := false) -> bool:
	return k.onboarding.phase != "active" or k.ui_root == null or k.ui_root.is_input_blocked() \
		or k.mystery_tour.is_active or k.swim_state.is_in_water() or k.terraforming.helmet_on \
		or (not waking and k.player_actor.is_seated_or_seating() and activity not in ["read", "sit"]) or player_hold > 0.0


func busy(k: Node, allow_indoor_needs := false) -> bool:
	return blocked(k) or (k.interior_stage.is_active and not allow_indoor_needs) or k.fishing.cast_state != "idle" or k.villagers.life.mode != "awake"


func resume(k: Node) -> void:
	if not k.villagers.manager_only or k.session.read_only or k.session.commit_unknown_locked:
		return
	var life: Life = k.villagers.life
	if life.mode == "sleep":
		k.session.commit_op("system", "sleep_recovery", func() -> Dictionary:
			return life.advance(k, 0.0, true)
		)
	if life.mode != "awake":
		if life.home_rest and k.onboarding.player_tent_cell.x >= 0 and k.onboarding.phase == "active":
			var room: String = life.bed.get("room", "main")
			if not k.home.get_unlocked_rooms().has(room):
				room = "main"
			resume_after_rest = k.enter_player_home(room).ok
			if resume_after_rest:
				k._restore_bed(life.bed)
		_show_rest(k)


func _show_rest(k: Node) -> void:
	var mode: String = k.villagers.life.mode
	var on_bed: bool = mode != "awake" and k._indoor_seated and k.villagers.life.home_rest
	k.player_actor.set_meta("resting_on_bed", on_bed)
	if mode == "awake":
		k._stand_up_if_seated(false)
		k.player_actor.clear_activity_posture()
		k.player_actor.clear_pixel_bubble()
		wake_grace = 180.0
		idle = 0.0
	else:
		k.player_actor.set_activity_posture("napping")
		k.player_actor.show_pixel_bubble("sleep", "", 10.0)
		rest_bubble = 9.5
	k._sync_player_handheld_prop()


func request_rest(k: Node, mode: String, auto_home := false, bed_uid := "", hint := Vector3.INF) -> Dictionary:
	if not k.villagers.manager_only or k.onboarding.phase != "active":
		return {"ok": false, "reason": "not_resident"}
	var at_home: bool = k.interior_stage.is_active and k.interior_stage.site_id == "home:player"
	var charging_rod: bool = bool(k.get("_fish_charge_active"))
	var placing_bld: bool = k.has_method("is_building_place_mode") and bool(k.call("is_building_place_mode"))
	var helmet_on: bool = k.terraforming != null and bool(k.terraforming.helmet_on)
	var seated_or_hop: bool = bool(k.get("_outdoor_seated")) or bool(k.get("_indoor_seated")) or bool(k.player_actor.is_seated_or_seating()) or bool(k.player_actor.is_getting_up()) or (k.player_controller != null and bool(k.player_controller.is_cliff_hopping()))
	if mode != "awake" and (k.mystery_tour.is_active or k.swim_state.is_in_water() or k.fishing.cast_state != "idle" or charging_rod or placing_bld or helmet_on or (k.interior_stage.is_active and not at_home) or seated_or_hop):
		return {"ok": false, "reason": "busy"}
	var seat := {}
	var bed := {}
	if not bed_uid.is_empty():
		var entry: Dictionary = k.interior_stage.get_furniture_entry(bed_uid)
		if not at_home or not entry.has("world_pos") or not k.db.item_has_tag(entry.id, "bed"):
			return {"ok": false, "reason": "missing_bed"}
		seat = k._bed_seat(entry, hint if hint.is_finite() else k.player_actor.current_anchor_pos)
		bed = {"room": k.interior_stage.room_id, "uid": bed_uid, "slot": seat.slot}
	if not auto_home:
		player_hold = 1.0
	if elapsed >= 1.0:
		var before: String = k.villagers.life.mode
		advance(k)
		if before != mode and k.villagers.life.mode == mode:
			return {"ok": true, "mode": mode}
	var result: Dictionary = k.session.commit_op("player" if not auto_home else "clover", "rest", func() -> Dictionary:
		return k.villagers.life.change_rest(k, mode, at_home, bed)
	)
	if result.ok:
		k.player_controller.cancel_click_walk()
		if mode != "awake":
			if k.has_method("_on_rod_charge_cancelled"):
				k.call("_on_rod_charge_cancelled")
			k.player_controller.cancel_rod_charge(false)
			k.player_controller.rod_hold_enabled = false
			if k.ui_root != null:
				k.ui_root.close_context_menu()
				k.ui_root.set_world_hover(Vector2.ZERO, "", "")
		walking = false
		leave_home = false
		resume_after_rest = auto_home and at_home and mode != "awake"
		if not seat.is_empty():
			k._take_seat(seat, true)
		_show_rest(k)
	return result


func tick(k: Node, delta: float) -> void:
	if k._temporary_tool_visible and not k.player_actor.is_tool_action_active():
		k._sync_player_handheld_prop()
	player_hold = maxf(0.0, player_hold - delta)
	wake_grace = maxf(0.0, wake_grace - delta)
	routine.quiet = maxf(0.0, routine.quiet - delta)
	if not k.villagers.manager_only or k.onboarding.phase != "active" or k.session.read_only or k.session.commit_unknown_locked:
		return
	elapsed += delta
	if elapsed >= 30.0:
		advance(k)
	var life: Life = k.villagers.life
	if life.mode != "awake":
		rest_bubble -= delta
		if rest_bubble <= 0:
			_show_rest(k)
		return
	if k.player_actor.is_getting_up():
		return
	if not pending.is_empty():
		var option := pending
		pending = {}
		if blocked(k) or not _launch(k, option):
			_end_plan("failed")
		return
	if angling:
		_tick_cast(k, delta)
		return
	if not activity.is_empty():
		if not _continuing(k) or blocked(k) or k.player_controller.is_moving():
			interrupt(k)
			return
		remaining -= delta
		if remaining <= 0 and activity == "take_book" and life.fullness > Life.HUNGRY and life.energy > Life.TIRED:
			activity = ""
			_read_nearby(k)
		elif remaining <= 0 or life.fullness <= Life.HUNGRY or life.energy <= Life.TIRED:
			_finish_activity(k)
		return
	if (leave_home or (resume_after_rest and local(k))) and not blocked(k):
		# A rested resident can stay in for the rest of the night.
		if local(k) and k.interior_stage.is_active and k.interior_stage.site_id == "home:player" and k.clock.get_datetime().hour < 6:
			if life.fullness > Life.HUNGRY or _meal(k):
				return
		var can_leave: bool = k.interior_stage.site_id == "home:player" or (leave_home and k.interior_stage.site_id == Cabin.SITE)
		resume_after_rest = false
		leave_home = false
		if k.interior_stage.is_active and can_leave:
			k.exit_interior()
	if walking_to_bed or indoors:
		if blocked(k) or not _continuing(k) or not k.interior_stage.is_active or not k.player_controller.is_moving():
			interrupt(k)
		return
	# An idle resident left at home or in the shop can still eat and rest.
	var inside: bool = k.interior_stage.is_active and k.interior_stage.site_id in ["home:player", Cabin.SITE]
	if busy(k, inside):
		if walking:
			interrupt(k)
		idle = 0.0
		return
	if k.player_controller.is_moving():
		if walking and plan.get("destination") == "manager" and Living.can_talk(k):
			# Stop at speaking distance even when the manager moved during the approach.
			k.player_controller.cancel_click_walk()
			_finish_approach(k)
			return
		idle = 0.0
		return
	if walking:
		if plan.get("destination") == "manager" and Living.can_talk(k):
			walking = false
			_finish_approach(k)
			return
		_end_plan("failed", "path_stopped")
	walking = false
	idle += delta
	if idle < IDLE_SECONDS or not local(k):
		return
	idle = 0.0
	if life.fullness <= Life.HUNGRY and _meal(k):
		return
	var hour: int = k.clock.get_datetime().hour
	var night := hour >= 22 or hour < 6
	var tired: bool = wake_grace <= 0 and (life.energy <= Life.TIRED or (night and life.energy < 80 and not _slept_tonight(k)))
	if inside:
		if tired and k.interior_stage.site_id == "home:player":
			_find_bed(k, "sleep" if night else "rest")
		elif tired or life.fullness <= Life.HUNGRY:
			k.exit_interior()
		return
	if tired:
		_go_home(k, "sleep" if night else "rest")
		return
	# Needs can interrupt quiet time. Optional work and leisure wait their turn.
	if k.pockets.count_free_slots() <= 1:
		var plan := House.sorting_plan(k)
		if not plan.is_empty() and start(k, {"kind": "tidy", "home": not plan.store.is_empty()}):
			return
	if life.fullness <= Life.HUNGRY and (not night or life.fullness <= 15):
		for target in targets(k):
			if target.task in ["harvest_crop", "harvest"] and start(k, {"kind": target.task, "targets": [target]}):
				return
	if night or routine.quiet > 0:
		return
	var options := routine.options(k, targets(k))
	for option in options:
		if start(k, option):
			routine.remember(k, option.kind)
			return
	# Staying put is valid, including when the path to an activity is blocked.
	routine.quiet = 15 * 60


func _slept_tonight(k: Node) -> bool:
	var dt: Dictionary = k.clock.get_datetime()
	var since: int = k.clock.get_effective_utc_sec() - ((dt.hour + 2) % 24 * 3600 + dt.minute * 60 + dt.second)
	for fact in k.villagers.life.recent("clover", 16):
		if fact.kind == "sleep" and fact.time >= since:
			return true
	return false


func advance(k: Node) -> void:
	if elapsed <= 0.0 or not k.villagers.manager_only or k.session.read_only or k.session.commit_unknown_locked:
		return
	var before: String = k.villagers.life.mode
	var seconds := elapsed
	elapsed = 0.0
	var result: Dictionary = k.session.commit_op("system", "daily_needs", func() -> Dictionary:
		return k.villagers.life.advance(k, seconds)
	, "", {}, true)
	if result.ok and k.villagers.life.mode != before:
		_show_rest(k)


func _walk(k: Node, stand: Vector3, face: Vector3, action: Dictionary) -> bool:
	action.kind = "local_work"
	action.generation = generation
	walking = true
	if k.player_controller.walk_and_interact(stand, face, action):
		return true
	walking = false
	return false


func _finish_approach(k: Node) -> void:
	walking = false
	var actor = k.world_props.get_npc_actor(Living.MANAGER)
	k.player_controller.face_world_point(actor.current_anchor_pos)
	k.autonomy.pause_for_conversation(Living.MANAGER, actor, k.player_actor)
	var here: Vector2i = k.get_player_cell()
	plan.cell = [here.x, here.y]
	_end_plan("done")


func walk_to(k: Node, target: Dictionary) -> Dictionary:
	var cell: Vector2i = target.cell
	var point: Vector3 = k.tile_map.cell_center_world(cell.x, cell.y)
	var face := point
	if target.has("face"):
		face = k.tile_map.cell_center_world(target.face.x, target.face.y)
	if target.has("water"):
		face = k.tile_map.cell_center_world(target.water[0], target.water[1])
	var id := Crypto.new().generate_random_bytes(12).hex_encode()
	generation += 1
	travel_phase = "walking"
	plan = {"kind": "walk", "state": "running", "action_id": id, "destination_cell": [cell.x, cell.y]}
	if target.has("face"):
		plan.destination = "manager"
	if target.has("water"):
		plan.water = target.water
		plan.shadow = target.shadow
	var receipt := plan.duplicate()
	if not _walk(k, point, face, {"destination": cell, "sneak": target.has("water")}):
		_end_plan("failed", "unreachable")
		return {"ok": false, "reason": "unreachable"}
	receipt.ok = true
	if plan.is_empty():
		receipt = outcomes.front().duplicate()
		receipt.ok = receipt.state == "done"
	return receipt


func start(k: Node, option: Dictionary) -> bool:
	if option.kind not in LEISURE:
		return _launch(k, option)
	if not plan.is_empty():
		return false
	resume_after_rest = false
	routine.seed_for_today(k)
	generation += 1
	travel_phase = "walking"
	plan = {"action_id": Crypto.new().generate_random_bytes(12).hex_encode(), "kind": option.kind, "state": "running"}
	if k.player_actor.is_getting_up():
		pending = option
		return true
	if not _launch(k, option):
		_end_plan("failed", "unreachable")
	return not plan.is_empty()


func _launch(k: Node, option: Dictionary) -> bool:
	if k.interior_stage.is_active and option.kind in LEISURE:
		_browse(k, option)
		return not plan.is_empty()
	travel_phase = "walking"
	match option.kind:
		"fish":
			return _walk_fish(k)
		"plant":
			var plan: Dictionary = option.plot
			return _walk(k, k.tile_map.cell_center_world(plan.stand.x, plan.stand.y),
				k.tile_map.cell_center_world(plan.cell.x, plan.cell.y), {"plot": plan})
		"tidy":
			if not option.home:
				return _tidy(k)
			return _visit_home(k, {"visit": option})
		"read", "sit", "rest", "sleep", "decorate", "cook":
			return _visit_home(k, {"visit": option})
		"shop":
			if bool(k.villagers.get("cabin_pending")):
				return false
			var house: Array = k.villagers.roster.starter_uchi.house_cell
			if house.size() < 2 or int(house[0]) < 0:
				return false
			var bld_s: Dictionary = k.tile_map.get_placement_at(int(house[0]), int(house[1]))
			var bw_s := maxi(2, int(bld_s.get("w", 3)))
			var bh_s := maxi(2, int(bld_s.get("h", 3)))
			var porch := Navigation.shop_door(k)
			return _walk(k, porch, k.tile_map.cell_center_world(int(house[0]) + int(bw_s / 2), int(house[1]) + bh_s - 1), {"visit": option})
		"view", "stroll":
			return _outdoors(k, option.kind)
	for target in option.targets:
		var wp: Vector3 = k.tile_map.cell_center_world(target.x, target.z)
		var stand: Vector3 = k.tile_map.cell_center_world(target.stand_x, target.stand_z)
		if _walk(k, stand, wp, {"pid": target.pid, "task": target.task}):
			return true
	return false


func _outdoors(k: Node, kind: String) -> bool:
	var here: Vector2i = k.get_player_cell()
	var first := routine.rng.randi_range(0, 7)
	for r in range(1, 15):
		for i in 8:
			var dir := Vector2.RIGHT.rotated((first + i) * PI / 4.0)
			var dest := here + Vector2i((dir * (r + 4 if kind == "stroll" else r)).round())
			if not k.tile_nav.is_walkable(dest.x, dest.y):
				continue
			var point: Vector3 = k.tile_map.cell_center_world(dest.x, dest.y)
			if kind == "stroll":
				if _walk(k, point, point, {"pause": kind}):
					return true
				continue
			for side in [Vector2i.DOWN, Vector2i.UP, Vector2i.LEFT, Vector2i.RIGHT]:
				var bank: Vector2i = dest + side
				if TileMapData.in_bounds(bank.x, bank.y) and k.tile_map.get_ground(bank.x, bank.y) in [TileMapData.Ground.SEA, TileMapData.Ground.POND, TileMapData.Ground.RIVER]:
					if _walk(k, point, k.tile_map.cell_center_world(bank.x, bank.y), {"pause": kind}):
						return true
	return false


func _enter(k: Node, option: Dictionary) -> void:
	if option.kind == "shop":
		CabinUi.enter(k)
		if not k.interior_stage.is_active or k.interior_stage.site_id != Cabin.SITE:
			_end_plan("failed", "entry_failed")
			return
		_browse(k, option)
		return
	elif not k.enter_player_home().ok:
		_end_plan("failed")
		return
	if option.kind in AT_HOME:
		_browse(k, option)
		return
	if option.kind == "tidy":
		if _tidy(k):
			activity = "tidy"
			remaining = 6.0
		else:
			leave_home = true
		return
	if not _walk_furniture(k, option):
		_end_plan("failed")
		leave_home = true


func _browse(k: Node, option: Dictionary) -> void:
	var stage = k.interior_stage
	# Leave through the main room, then continue the same plan on the outdoor map.
	var destination := Cabin.SITE if option.kind == "shop" else ("home:player" if option.kind in AT_HOME else "outdoors")
	var leaving: bool = stage.site_id != destination
	var room: String = "main" if leaving else option.get("room", stage.room_id)
	if leaving and stage.room_id == "main":
		var mat: Rect2 = stage.current_mask_info.get("exit_rect", Rect2())
		if mat.has_area():
			var exit_point := Vector3(mat.get_center().x, 0, mat.get_center().y)
			indoors = true
			travel_phase = "exit"
			if _walk(k, stage.walk.clamp_to_nearest_walkable(exit_point), exit_point, {"depart": option, "site": stage.site_id}):
				return
			indoors = false
		_end_plan("failed", "unreachable_exit")
		return
	if not leaving:
		plan["room"] = room
	if stage.room_id != room:
		var next: String = room if stage.room_id == "main" else "main"
		if stage.site_id == "home:player" and k.home != null and k.home.has_method("find_room_path"):
			var rpath: Array[String] = k.home.find_room_path(stage.room_id, room)
			if rpath.size() >= 2:
				next = rpath[1]
		for link in stage.current_mask_info.links:
			if link.target_room != next:
				continue
			var door: Vector2 = link.rect.get_center()
			var point := Vector3(door.x, 0, door.y)
			indoors = true
			travel_phase = "door"
			if _walk(k, stage.walk.clamp_to_nearest_walkable(point), point, {"browse": option, "site": stage.site_id, "room": next, "entry": link.entry}):
				return
			indoors = false
		_end_plan("failed", "unreachable_door")
	elif option.kind == "decorate":
		activity = "decorate"
		remaining = 600.0
		return
	elif option.kind in AT_HOME:
		if _walk_furniture(k, option):
			return
		_end_plan("failed", "unreachable_furniture")
	else:
		var displays: Array = stage.get_room_items().filter(func(item): return item.uid != "counter" and not bool(item.get("decor", false)))
		if displays.is_empty():
			displays = stage.get_room_items()
		if not displays.is_empty():
			var first := routine.rng.randi_range(0, displays.size() - 1)
			for offset in displays.size():
				var display: Dictionary = displays[(first + offset) % displays.size()]
				if _walk_furniture(k, {"kind": "shop", "uid": display.uid}):
					return
		_end_plan("failed", "no_reachable_display")
	leave_home = true


func _walk_furniture(k: Node, option: Dictionary) -> bool:
	var entry: Dictionary = k.interior_stage.get_furniture_entry(option.uid)
	if not entry.has("world_pos"):
		return false
	var offset := Vector3(0, 0, 1.1).rotated(Vector3.UP, deg_to_rad(float(entry.get("rot", 0))))
	var stand: Vector3 = k.interior_stage.walk.clamp_to_nearest_walkable(entry.world_pos + offset)
	if option.kind in ["rest", "sleep"] or (option.kind in ["read", "sit"] and k.db.item_has_tag(entry.id, "seat")):
		stand = k._seat_approach(entry, k.player_actor.current_anchor_pos)
	if stand.distance_to(entry.world_pos) > 3.0:
		return false
	indoors = true
	travel_phase = "return_book" if option.kind == "return_book" else ("find_seat" if not book_source.is_empty() else "approach")
	if _walk(k, stand, entry.world_pos, {"inside": option}):
		return true
	indoors = false
	return false


func _read_nearby(k: Node) -> void:
	var shelf: Dictionary = k.interior_stage.get_furniture_entry(book_source)
	if shelf.get("id") != "furn_bookshelf" or k.interior_stage.site_id != "home:player":
		_finish_activity(k, true)
		return
	var seats := []
	for item in k.interior_stage.get_room_items():
		if not k.db.item_has_tag(item.id, "seat"):
			continue
		var entry: Dictionary = k.interior_stage.get_furniture_entry(item.uid)
		if entry.has("world_pos"):
			var stand: Vector3 = k._seat_approach(entry, k.player_actor.current_anchor_pos)
			seats.append({"uid": item.uid, "distance": stand.distance_squared_to(k.player_actor.current_anchor_pos)})
	seats.sort_custom(func(a, b): return a.distance < b.distance)
	for seat in seats:
		if _walk_furniture(k, {"kind": "read", "uid": seat.uid}):
			return
	# With no accessible chair she can stay and read by the shelf.
	_pause(k, "read", shelf.id)


func _tidy(k: Node) -> bool:
	var result: Dictionary = k.session.commit_op("clover", "tidy", func(): return House.tidy(k))
	if result.ok:
		k.player_actor.show_pixel_bubble("bag" if result.stored else "coin", "", 3.0)
		k.ui_root.refresh_all_views()
	return result.ok


func _at_furniture(k: Node, option: Dictionary) -> void:
	var entry: Dictionary = k.interior_stage.get_furniture_entry(option.uid)
	var shop: bool = option.kind == "shop"
	if k.interior_stage.site_id != (Cabin.SITE if shop else "home:player") or not entry.has("world_pos") or k.player_actor.current_anchor_pos.distance_to(entry.world_pos) > 3.2:
		_finish_activity(k, true)
		return
	if option.kind in ["rest", "sleep"]:
		var result := request_rest(k, option.kind, true, option.uid)
		if result.ok:
			plan.uid = option.uid
			_end_plan("done")
		else:
			_end_plan("failed", result.get("reason", "missing_bed"))
		return
	if option.kind == "read" and entry.id == "furn_bookshelf":
		book_source = option.uid
		activity = "take_book"
		remaining = 0.85
		k._sync_player_handheld_prop()
		return
	if option.kind == "return_book":
		if entry.id != "furn_bookshelf" or option.uid != book_source:
			_finish_activity(k, true)
			return
		activity = "put_book"
		remaining = 0.7
		return
	if option.kind == "cook":
		if not k.db.item_has_tag(entry.id, "cooking"):
			leave_home = true
			return
		var result: Dictionary = k.session.commit_op("clover", "cook", func(): return House.cook(k, option.recipe))
		if not result.ok:
			leave_home = true
			return
		activity = "cook"
		remaining = 12.0
		k.player_actor.set_activity_posture("cooking")
		k._play_world_foley("cook_chime")
		k.ui_root.refresh_all_views()
		return
	if not shop:
		if not k.db.item_has_tag(entry.id, "seat"):
			_finish_activity(k, true)
			return
		k._handle_indoor_furniture_interact({"sub": "sit", "uid": option.uid, "automatic": true})
	_pause(k, option.kind, entry.id)


func _pause(k: Node, kind: String, item := "") -> void:
	var summary: String = {"read": "在家读书", "sit": "坐下来歇一会儿", "stroll": "出门散步",
		"view": "在水边看风景", "shop": "逛了家具厅"}[kind]
	if kind == "shop":
		summary = "逛了" + String(Cabin.TITLES[k.interior_stage.room_id])
	if kind == "sit":
		summary = "坐在" + k.db.get_item_name(item) + "上"
	var result: Dictionary = k.session.commit_op("clover", "leisure", func() -> Dictionary:
		k.villagers.life.record(k, kind, summary, {"item_id": item} if not item.is_empty() else {})
		return {"ok": true}
	)
	if not result.ok:
		_finish_activity(k, true)
		return
	activity = kind
	var span: Vector2 = {"read": Vector2(480, 1080), "sit": Vector2(210, 540), "view": Vector2(240, 660),
		"stroll": Vector2(60, 180), "shop": Vector2(60, 180)}[kind]
	remaining = routine.rng.randf_range(span.x, span.y)
	if kind in ["sit", "read", "view"]:
		remaining = minf(remaining * 2.0, 1800.0)
	# Let an offline resident linger by the water without scheduling extra trips.
	if kind == "view" and local(k):
		remaining = maxf(remaining, 15 * 60.0)
	if kind == "read":
		k._sync_player_handheld_prop()
	if k._indoor_seated and kind == "read":
		k.player_actor.set_activity_posture("reading")
	var icon: String = {"read":"book", "sit":"tea", "stroll":"leaf", "view":"sun", "shop":"shop"}[kind]
	k.player_actor.show_pixel_bubble(icon, "", 3.0)


func _finish_activity(k: Node, interrupted := false) -> void:
	var return_book: bool = not interrupted and activity == "read" and not book_source.is_empty() and k._indoor_seated
	activity = ""
	remaining = 0
	idle = 0
	k.player_actor.clear_activity_posture()
	k.player_actor.clear_pixel_bubble()
	k._stand_up_if_seated(false)
	if return_book and k.interior_stage.site_id == "home:player":
		if _walk_furniture(k, {"kind": "return_book", "uid": book_source}):
			return
		interrupted = true
	if interrupted:
		_end_plan("failed", "interaction_failed")
	else:
		_end_plan("done")
	book_source = ""
	k._sync_player_handheld_prop()
	leave_home = k.interior_stage.is_active


func _go_home(k: Node, mode: String) -> void:
	if not _visit_home(k, {"rest": mode}):
		request_rest(k, mode, true)


func _find_bed(k: Node, mode: String) -> void:
	var stage = k.interior_stage
	walking_to_bed = true
	for item in stage.get_room_items():
		if not k.db.item_has_tag(item.id, "bed"):
			continue
		var entry: Dictionary = stage.get_furniture_entry(item.uid)
		if not entry.has("world_pos"):
			continue
		var stand: Vector3 = k._seat_approach(entry, k.player_actor.current_anchor_pos)
		if _walk(k, stand, entry.world_pos, {"bed": item.uid, "rest": mode}):
			return
	# Follow shortest BFS hop through room connections to any unlocked bedroom containing a bed!
	var bed_next_room := ""
	if k.home != null and k.home.has_method("find_room_path"):
		for rid in k.home.get_unlocked_rooms():
			if rid == stage.room_id:
				continue
			var room_d: Dictionary = k.home.rooms.get(rid, {})
			var r_items: Array = room_d.get("items", [])
			if r_items.any(func(item): return k.db.item_has_tag(item.id, "bed")):
				var rpath: Array[String] = k.home.find_room_path(stage.room_id, rid)
				if rpath.size() >= 2:
					bed_next_room = rpath[1]
					break
	if not bed_next_room.is_empty():
		for link in stage.current_mask_info.links:
			if String(link.target_room) != bed_next_room:
				continue
			var door: Vector2 = link.rect.get_center()
			var point := Vector3(door.x, 0, door.y)
			if _walk(k, stage.walk.clamp_to_nearest_walkable(point), point, {"bedroom": link.target_room, "entry": link.entry, "rest": mode}):
				return
	walking_to_bed = false
	request_rest(k, mode, true)


func home_door(k: Node) -> Vector3:
	var cell: Vector2i = k.onboarding.player_tent_cell
	var house: Dictionary = k.tile_map.get_placement_at(cell.x, cell.y)
	var w := maxi(3, int(house.get("w", 4 if k.home.stage >= 1 else 3)))
	var h := maxi(3, int(house.get("h", 3)))
	return k._find_building_front_door_pos(k.tile_map, cell.x, cell.y, w, h)


func _visit_home(k: Node, action: Dictionary) -> bool:
	var cell: Vector2i = k.onboarding.player_tent_cell
	return cell.x >= 0 and _walk(k, home_door(k), k.tile_map.cell_center_world(cell.x, cell.y), action)


func _meal(k: Node) -> bool:
	var slot := -1
	var best := -1.0
	for i in k.pockets.capacity:
		var item: Dictionary = k.pockets.get_slot(i)
		if item.is_empty() or Life.protected(item) or i == k.pockets.equipped_slot:
			continue
		var iid := String(item.get("id", ""))
		if iid == "spoiled_food":
			continue
		if k.db.get_edible_stamina(iid) > 0 and int(k.db.get_item(iid).get("max_sips", 0)) <= 1:
			var score := 3.0 if iid.begins_with("dish_") else (2.0 if k.db.get_item_category(iid) == "fruit" else 1.0)
			var meta_d: Dictionary = item.get("meta", {}) if item.get("meta") is Dictionary else {}
			if meta_d.get("fresh_u") is Array and not (meta_d["fresh_u"] as Array).is_empty():
				var rem_s := int((meta_d["fresh_u"] as Array)[0])
				if rem_s <= 0:
					continue
				# Eat sooner-expiring fresh meals/fruit first (within up to +0.85 priority bonus)
				score += clampf(1.0 - float(rem_s) / 259200.0, 0.0, 0.85)
			if score > best:
				best = score
				slot = i
	var food := ""
	if slot < 0:
		for id in k.villagers.cabin.rooms.crops:
			if id in Cabin.FRUITS and k.villagers.cabin.stock.has(id) and k.db.get_item(id).buy_price <= k.wallet.pocket_bells + k.wallet.abd_bells:
				food = id
				break
		if food.is_empty() or k.pockets.count_free_slots() == 0:
			return false
	var result: Dictionary = k.session.commit_op("clover", "meal", func() -> Dictionary:
		var index := slot
		if index < 0:
			var shop: Cabin = k.villagers.cabin
			var uid: String = shop.stock[food]
			var purchase := shop.buy(k, food, uid)
			if not purchase.ok:
				return purchase
			for i in k.pockets.capacity:
				if k.pockets.get_slot(i).get("meta", {}).get("stock_id") == uid:
					index = i
					break
		return k.villagers.life.eat(k, index, k.pockets.get_slot(index), true)
	)
	if result.ok:
		k.player_actor.show_pixel_bubble("apple", "", 2.6)
		k.ui_root.refresh_all_views()
	return result.ok


func _collectible(p: Dictionary) -> bool:
	return not p.get("player_dropped", false) and (p.kind == "shell" or (p.kind == "ground_item" and p.get("item_id") == "tree_branch")) and p.get("meta", {}).is_empty()


func targets(k: Node, limit := 10) -> Array:
	var here: Vector2i = k.get_player_cell()
	var candidates := []
	var resources := {"chop_tree": [], "hit_rock": []}
	var free: int = k.pockets.count_free_slots()
	for p in k.tile_map.placements.values():
		var task := ""
		var priority := 0
		if p.kind == "crop":
			task = "harvest_crop" if int(p.meta.get("stage", 0)) >= 3 else "water"
			if task == "water":
				if p.meta.get("watered_today", false) or k.is_currently_raining():
					continue
				if k._find_tool_slot_by_kind("watering_can") < 0 and (not k.villagers.cabin.stock.has(CAN) or k.wallet.pocket_bells + k.wallet.abd_bells < int(k.db.get_item(CAN).buy_price)):
					continue
		elif p.kind == "fruit_tree" and int(p.get("fruit_count", 3)) > 0:
			task = "harvest"
			priority = 1
		elif _collectible(p):
			task = "gather"
			priority = 2
		else:
			task = Gathering.task_for(k, p)
			if task.is_empty() or (task == "hit_rock" and k.stamina.current > 0):
				continue
		if task != "water" and free == 0:
			continue
		var cell := Vector2i(int(p.cx), int(p.cz))
		var distance := here.distance_squared_to(cell)
		if distance > 32 * 32:
			continue
		var adj := Vector2i(-1, -1)
		var best := INF
		for offset in [Vector2i.DOWN, Vector2i.UP, Vector2i.LEFT, Vector2i.RIGHT, Vector2i(-1, 1), Vector2i(1, 1), Vector2i(-1, -1), Vector2i(1, -1)]:
			var candidate: Vector2i = cell + offset
			if not k.tile_nav.is_walkable(candidate.x, candidate.y) or k.tile_map.get_height(candidate.x, candidate.y) != k.tile_map.get_height(cell.x, cell.y):
				continue
			var d := here.distance_squared_to(candidate)
			if d < best:
				best = d
				adj = candidate
		if adj.x < 0:
			continue
		var target := {"pid": p.id, "x": cell.x, "z": cell.y, "stand_x": adj.x, "stand_z": adj.y,
			"task": task, "rank": distance + priority * 1025}
		if resources.has(task):
			target.remaining = Gathering.remaining(k, p.id, task)
			if target.remaining > 0 and not k.trees.find_free_drop_cells(cell.x, cell.y, 1).is_empty():
				resources[task].append(target)
		else:
			candidates.append(target)
	# Reserve space for both materials even in dense forests and gardens.
	var nearby := []
	for task in Gathering.TASKS:
		var group: Array = resources[task]
		group.sort_custom(func(a, b): return a.rank < b.rank)
		var ready := Gathering.tool_slot(k, task) >= 0
		for target in group.slice(0, 2):
			target.tool_ready = ready
			target.requires = "shovel_or_axe" if task == "hit_rock" else "non_felling_axe"
			nearby.append(target)
	candidates.sort_custom(func(a, b): return a.rank < b.rank)
	return (candidates.slice(0, maxi(1, limit - nearby.size())) + nearby).slice(0, limit)


func arrive(k: Node, action: Dictionary) -> void:
	if not walking or generation != action.generation:
		return
	walking = false
	if action.has("destination"):
		if plan.get("destination") == "manager":
			if Living.can_talk(k):
				_finish_approach(k)
				return
			var retries: int = action.get("retarget", 0)
			if retries < 2:
				var target := Navigation.destination(k, {"destination":"manager"}, {"ok":true, "mode":"none"})
				if target.ok:
					var cell: Vector2i = target.cell
					plan.destination_cell = [cell.x, cell.y]
					var stand: Vector3 = k.tile_map.cell_center_world(cell.x, cell.y)
					if _walk(k, stand, stand, {"destination":cell, "retarget":retries + 1}):
						return
			_end_plan("failed", "manager_moved")
			return
		var here: Vector2i = k.get_player_cell()
		plan.cell = [here.x, here.y]
		if here == action.destination:
			_end_plan("done")
		else:
			_end_plan("failed", "arrival_missed")
		return
	if action.has("depart"):
		indoors = false
		if blocked(k) or k.interior_stage.site_id != action.site or k.interior_stage.room_id != "main" or not k.exit_interior().ok:
			_end_plan("failed", "exit_blocked")
		elif not _launch(k, action.depart):
			_end_plan("failed", "unreachable")
		return
	if action.has("browse"):
		indoors = false
		if not blocked(k) and k.interior_stage.site_id == action.site and k.switch_interior_room(action.room, action.entry).ok:
			_browse(k, action.browse)
		else:
			_end_plan("failed", "door_blocked")
			leave_home = true
		return
	if action.has("inside"):
		indoors = false
		if _continuing(k) and not blocked(k) and k.interior_stage.is_active:
			_at_furniture(k, action.inside)
		else:
			_finish_activity(k, true)
		return
	if action.has("bedroom") or action.has("bed"):
		walking_to_bed = false
		if not blocked(k) and local(k) and k.interior_stage.is_active and k.interior_stage.site_id == "home:player":
			if action.has("bedroom"):
				if k.switch_interior_room(action.bedroom, action.entry).ok:
					_find_bed(k, action.rest)
				else:
					leave_home = true
			elif not request_rest(k, action.rest, true, action.bed).ok:
				leave_home = true
		return
	if busy(k) or not _continuing(k):
		_end_plan("interrupted")
		return
	if action.has("visit"):
		_enter(k, action.visit)
		return
	if action.has("plot"):
		var planted: Dictionary = k.session.commit_op("clover", "plant", func(): return House.plant(k, action.plot))
		if planted.ok:
			k.world_props.sync_active_props(TileMapData.cell_to_acre(action.plot.cell.x, action.plot.cell.y), 1, true)
			k.player_actor.show_pixel_bubble("leaf", "", 2.4)
			k.ui_root.refresh_all_views()
		return
	if action.has("rest"):
		if k.enter_player_home().ok:
			_find_bed(k, action.rest)
		else:
			request_rest(k, action.rest, true)
		return
	if action.has("pause"):
		_pause(k, action.pause)
		return
	if action.has("water"):
		start_cast(k, action.water, true)
		return
	var result: Dictionary = k.session.commit_op("clover", "local_work", func() -> Dictionary:
		return work(k, action.pid, true, action.get("task", ""))
	)
	if result.ok:
		feedback(k, action.pid, result)


func record_harvest(k: Node, id: String, qty: int, verb := "采收") -> void:
	k.villagers.life.record(k, "harvest", "%s%s ×%d" % [verb, k.db.get_item_name(id), qty], {"item_id": id, "qty": qty})
	k.villagers.life.effort(3)


func work(k: Node, pid: String, automatic: bool, task := "") -> Dictionary:
	var p: Dictionary = k.tile_map.placements.get(pid, {})
	var here: Vector2i = k.get_player_cell()
	if p.is_empty():
		return {"ok": false, "reason": "missing_target"}
	var cell := Vector2i(int(p.cx), int(p.cz))
	if here.distance_squared_to(cell) > 2 or k.tile_map.get_height(here.x, here.y) != k.tile_map.get_height(cell.x, cell.y):
		return {"ok": false, "reason": "too_far"}
	if task in Gathering.TASKS:
		return Gathering.strike(k, p, task, automatic)
	if not task.is_empty():
		var current := "gather" if _collectible(p) else "harvest"
		if p.kind == "crop":
			current = "harvest_crop" if int(p.meta.get("stage", 0)) >= 3 else "water"
		if task != current:
			return {"ok": false, "reason": "target_changed"}
	var id := ""
	var qty := 0
	var verb := "采收"
	if p.kind == "crop" and int(p.meta.get("stage", 0)) < 3:
		if p.meta.get("watered_today", false) or k.is_currently_raining():
			return {"ok": false, "reason": "no_water_needed"}
		var cost := 0
		if k._find_tool_slot_by_kind("watering_can") < 0:
			if not automatic:
				return {"ok": false, "reason": "need_watering_can"}
			var bought: Dictionary = k.villagers.cabin.buy(k, CAN, k.villagers.cabin.stock.get(CAN, ""))
			if not bought.ok:
				return bought
			cost = bought.price
		var watered: Dictionary = k.farming.water_crop_area(cell, k.tile_map, false, "clover")
		if watered.ok:
			k.villagers.life.record(k, "water", "给作物浇了水", {"count": watered.watered_count})
			k.villagers.life.effort(2)
		return {"ok": watered.ok, "watered": true, "spent": cost}
	if p.kind == "crop":
		var crop: Dictionary = k.farming.harvest_crop_at(cell, k.tile_map, k.pockets, k.nook_miles)
		if not crop.ok:
			return crop
		id = crop.produce_id
		qty = crop.qty
	elif _collectible(p):
		var found: Dictionary = k.trees.pickup_at(cell.x, cell.y)
		if not found.ok or found.removed_pid != pid:
			return {"ok": false, "reason": "pickup_failed"}
		id = found.item_id
		qty = found.qty
		verb = "拾取"
	elif p.kind == "fruit_tree" and int(p.get("fruit_count", 3)) > 0:
		var shake: Dictionary = k.trees.shake_tree_at(cell.x, cell.y, k.clock.get_current_day_key(), k.session.world_seed)
		if shake.get("outcome") != "fruit":
			return {"ok": false, "reason": "no_harvest"}
		for drop in shake.spawned:
			var picked: Dictionary = k.trees.pickup_at(drop.cx, drop.cz)
			if not picked.ok or picked.get("removed_pid") != drop.id:
				return {"ok": false, "reason": "pickup_failed"}
			id = picked.item_id
			qty += picked.qty
		verb = "采摘"
	else:
		return {"ok": false, "reason": "not_ripe"}
	if qty == 0:
		return {"ok": false, "reason": "no_harvest"}
	var earned := 0
	var kept := qty
	if automatic:
		# Keep food and crafting reserves. Never sell more than the new yield.
		var reserve := House.reserve(k, id)
		var plain := 0
		for item in k.pockets.slots:
			if item.get("id") == id and item.get("meta", {}).is_empty() and item.get("variant", "") == "":
				plain += int(item.qty)
		for i in k.pockets.capacity:
			var item: Dictionary = k.pockets.get_slot(i)
			if i == k.pockets.equipped_slot or item.get("id") != id or not item.get("meta", {}).is_empty() or item.get("variant", "") != "":
				continue
			for j in mini(item.qty, mini(kept, maxi(0, plain - reserve))):
				var sale := Cabin.sell(k, i, k.pockets.get_slot(i), true, true)
				if not sale.ok:
					return sale
				earned += int(sale.price)
				kept -= 1
				plain -= 1
	if earned > 0:
		var line := "%s%s ×%d，卖出 %d  +%d G" % [verb, k.db.get_item_name(id), qty, qty - kept, earned]
		k.villagers.life.record(k, "harvest", line, {"item_id": id, "qty": qty, "kept": kept, "sold": qty - kept, "earned": earned})
		k.villagers.life.effort(3)
	else:
		record_harvest(k, id, qty, verb)
	return {"ok": true, "fruit": id, "verb": verb, "kept": kept, "earned": earned, "cell": cell}


func feedback(k: Node, pid: String, result: Dictionary) -> void:
	var cell: Vector2i = k.get_player_cell()
	k.world_props.sync_active_props(TileMapData.cell_to_acre(cell.x, cell.y), 1, true)
	if result.get("task") in Gathering.TASKS:
		var source: Dictionary = k.tile_map.placements[pid]
		var center := Vector2i(source.cx, source.cz)
		var pos: Vector3 = k.tile_map.cell_center_world(center.x, center.y)
		var wood: bool = result.task == "chop_tree"
		k._sync_player_handheld_prop(Gathering.tool_slot(k, result.task))
		k.player_actor.play_tool_action(result.task, pos)
		k._play_world_foley("wood_tap")
		if wood:
			k.world_props.play_tree_shake(pid)
		else:
			k._apply_rock_knockback(center)
		k.world_props.spawn_action_puff(pos + Vector3.UP * 0.6, "wood" if wood else "spark")
		k.world_props.spawn_drop_arc(pos + Vector3.UP, k.player_actor.current_anchor_pos + Vector3.UP * 0.4, result.item_id)
	elif result.get("watered", false):
		var crop: Dictionary = k.tile_map.placements[pid]
		k._sync_player_handheld_prop(k._find_tool_slot_by_kind("watering_can"))
		k.player_actor.play_tool_action("water_can", k.tile_map.cell_center_world(crop.cx, crop.cz))
		k.player_actor.show_pixel_bubble("flower", "", 2.0)
	else:
		var h_cell: Vector2i = result.get("cell", cell) as Vector2i
		var h_wp: Vector3 = k.tile_map.cell_center_world(h_cell.x, h_cell.y)
		var h_iid := String(result.get("fruit", ""))
		if result.verb == "采摘":
			k.world_props.play_tree_shake(pid)
			k.play_actor_interaction(k.player_actor, "shake_tree", h_wp)
			if not h_iid.is_empty():
				k.player_actor.play_item_transfer_arc(h_iid, h_wp + Vector3(0.0, 1.8, 0.0), k.player_actor.current_anchor_pos, "pickup", {"db": k.db, "catalog": k.world_props.catalog, "delay": 0.24})
		elif result.verb == "采收" or h_iid == "weed" or h_iid.begins_with("flower_"):
			k.play_actor_interaction(k.player_actor, "pluck_harvest", h_wp + Vector3(0.0, 0.16, 0.0), h_iid, "", "pickup")
		else:
			k.play_actor_interaction(k.player_actor, "pickup_ground", h_wp + Vector3(0.0, 0.14, 0.0), h_iid, "", "pickup")
	k.ui_root.refresh_all_views()


func fishing_spots(k: Node) -> Array:
	var out := []
	var here: Vector2i = k.get_player_cell()
	for fish in k.fishing.active_shadows.values():
		var water: Vector2i = TileMapData.world_to_cell(fish.world_pos.x, fish.world_pos.z)
		for dir in [Vector2i.DOWN, Vector2i.UP, Vector2i.LEFT, Vector2i.RIGHT]:
			for step in range(1, 4):
				var land: Vector2i = water + dir * step
				if k.tile_nav.is_walkable(land.x, land.y):
					out.append({"x": water.x, "z": water.y, "stand_x": land.x, "stand_z": land.y,
						"rank": here.distance_squared_to(land)})
					break
	out.sort_custom(func(a, b): return a.rank < b.rank)
	return out


func _walk_fish(k: Node) -> bool:
	if k.pockets.count_free_slots() == 0 or k.seasonal_events.is_derby_running_for("fish"):
		return false
	if k._find_tool_slot_by_kind("rod") < 0:
		if k.pockets.count_free_slots() < 2 or not k.villagers.cabin.stock.has("tool_flimsy_rod"):
			return false
		if k.wallet.pocket_bells + k.wallet.abd_bells < k.db.get_item("tool_flimsy_rod").buy_price:
			return false
	for target in fishing_spots(k).slice(0, 6):
		var face: Vector3 = k.tile_map.cell_center_world(target.x, target.z)
		var stand: Vector3 = k.tile_map.cell_center_world(target.stand_x, target.stand_z)
		if _walk(k, stand, face, {"water": Vector2i(target.x, target.z), "sneak": true}):
			return true
	return false


func cast(k: Node, water: Vector2i, automatic: bool) -> Dictionary:
	var here: Vector2i = k.get_player_cell()
	var dir := water - here
	if dir.length_squared() > 9 or not TileMapData.in_bounds(water.x, water.y) or k.fishing.detect_water_habitat(k.tile_map, water).is_empty():
		return {"ok": false, "reason": "invalid_fishing_spot"}
	if k.pockets.count_free_slots() < 1 or k.seasonal_events.is_derby_running_for("fish"):
		return {"ok": false, "reason": "cannot_fish"}
	if k._find_tool_slot_by_kind("rod") < 0 and automatic and k.pockets.count_free_slots() >= 2:
		var shop: Cabin = k.villagers.cabin
		var purchase := shop.buy(k, "tool_flimsy_rod", shop.stock.get("tool_flimsy_rod", ""))
		if not purchase.ok:
			return purchase
	var rod: int = k._find_tool_slot_by_kind("rod")
	if rod < 0 or not k.pockets.equip_slot(rod):
		return {"ok": false, "reason": "need_rod"}
	var dt: Dictionary = k.clock.get_datetime()
	var result: Dictionary = k.fishing.cast_rod(here, dir, k.tile_map, k.pockets, k.db, k.clock.hemisphere,
		dt.month, dt.hour, k.is_currently_raining(), k.session.world_seed, water)
	if not result.ok:
		return result
	var receipt := {"ok": true, "casting": true}
	if not automatic:
		receipt.action_id = Crypto.new().generate_random_bytes(12).hex_encode()
	return receipt


func start_cast(k: Node, water: Vector2i, automatic: bool) -> void:
	var result: Dictionary = k.session.commit_op("clover", "cast", func() -> Dictionary:
		return cast(k, water, automatic)
	)
	cast_feedback(k, result)


func cast_feedback(k: Node, result: Dictionary) -> void:
	if not result.ok:
		k.fishing.cancel_cast()
		return
	if result.has("action_id"):
		travel_phase = k.fishing.cast_state
		plan = {"kind": "cast_line", "action_id": result.action_id, "state": "running"}
	angling = true
	cast_time = 0
	k._sync_player_handheld_prop()
	k.player_actor.set_activity_posture("fishing", k.fishing.cast_bobber_pos)
	k._play_world_foley("water_plop")
	k.ui_root.refresh_all_views()


func record_fish(k: Node, fish: Dictionary) -> void:
	k.villagers.life.record(k, "fish", "钓到%s  %d 毫米" % [fish.name, fish.length_mm],
		{"item_id": fish.fish_id, "length_mm": fish.length_mm, "kept": fish.kept_in_pocket})
	k.villagers.life.effort(4)


func _end_cast(k: Node) -> void:
	angling = false
	idle = 0
	k.player_actor.clear_activity_posture()
	k._sync_player_handheld_prop()


func _tick_cast(k: Node, delta: float) -> void:
	cast_time += delta
	if blocked(k) or k.player_controller.is_moving():
		interrupt(k)
		return
	travel_phase = k.fishing.cast_state
	if travel_phase == "idle" or cast_time > 25:
		_end_plan("failed", "escaped" if travel_phase == "idle" else "no_bite")
		k.fishing.cancel_cast()
		_end_cast(k)
		return
	if k.fishing.cast_state != "biting":
		return
	var result: Dictionary = k.session.commit_op("clover", "daily_fish", func() -> Dictionary:
		var fish: Dictionary = k.fishing.reel_in(k.pockets, k.db, k.critterpedia, k.nook_miles, k.clock.get_date_key_string(), k.session.world_seed)
		if fish.ok:
			record_fish(k, fish)
		return fish
	)
	_end_cast(k)
	if not plan.is_empty():
		if result.ok:
			plan.catch = {"id": result.fish_id, "name": result.name, "length_mm": result.length_mm}
			_end_plan("done")
		else:
			_end_plan("failed", result.get("reason", "reel_failed"))
	if result.ok:
		k.player_actor.set_fishing_motion_phase("landed", result.catch_pos)
		k.player_actor.trigger_greet_hop()
		if k.world_props != null:
			var on_t_fl: bool = k.mystery_tour != null and bool(k.mystery_tour.is_active)
			k.world_props.sync_living_critters_and_sky(k.fishing, k.bugs, null if on_t_fl else k.sky_gifts, k.player_actor)
		k.ui_root.refresh_all_views()
