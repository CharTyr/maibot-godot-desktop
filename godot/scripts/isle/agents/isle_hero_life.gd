extends RefCounted
## Owns transient plans only. Every completed action and its facts share a world commit.
const Living = preload("res://scripts/isle/agents/isle_agent_living.gd")
const Navigation = preload("res://scripts/isle/agents/isle_agent_navigation.gd")
const Cabin = preload("res://scripts/isle/facilities/isle_cabin.gd")
const Life = preload("res://scripts/isle/social/isle_daily_life.gd")
const TileMapData = preload("res://scripts/isle/world/isle_tile_map.gd")
const Trees = preload("res://scripts/isle/activities/isle_trees.gd")
const Rng = preload("res://scripts/isle/core/isle_rng.gd")
const House = preload("res://scripts/isle/agents/isle_housekeeping.gd")
const Gathering = preload("res://scripts/isle/agents/isle_resource_gathering.gd")
const Routine = preload("res://scripts/isle/agents/isle_routine.gd")
const CabinUi = preload("res://scripts/isle/ui/isle_cabin_ui.gd")
const Seating = preload("res://scripts/isle/world/isle_seating.gd")
const ToyboxSfx = preload("res://scripts/valley_toybox_sfx.gd")
const Quirks = preload("res://scripts/isle/agents/isle_personality_quirks.gd")
const RoomLayout = preload("res://scripts/isle/world/isle_room_layout.gd")
const InteriorSpecs = preload("res://scripts/isle/world/isle_interior_specs.gd")
const IndoorWorld = preload("res://scripts/isle/core/isle_indoor_world.gd")
const FoodEcology = preload("res://scripts/isle/activities/isle_food_ecology.gd")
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
var _active_local_excursion := false
var _active_local_rest := false
# Pure-runtime Nintendo micro-theatre state (never serialized, never consumes routine.rng!)
var micro_prop := ""
var _micro_rng: RandomNumberGenerator = null
var _micro_cd := 5.2
var _gaze_cd := 2.2
var _idle_act_cd := 16.0
var _idle_wish_cd := 26.0
var _indoor_roam_cd := 20.0
var _shop_hop_cd := 19.0
var _shop_resume_rem := 0.0
var _vignette_done_this_visit := false
var _vignette_kind := ""
var _vignette_item_id := ""
var _vignette_focus := Vector3.INF
var _stroll_context := ""
var _stroll_focus := Vector3.INF
var _watch_uid := ""
var _recent_pastimes: Array[String] = []
var _pending_wave_rem := 0.0
var _pending_wave_pos := Vector3.ZERO
var _dream_seq: int = 0
var _cam_watch_s := 0.0
var _cam_react_cd := 0.0
var _pending_rps_rem := 0.0
var _pending_rps_won := false
var _outdoor_roam_cd := 26.0
var _co_focus_settle_cd := 4.5
var _co_focus_active_style: Dictionary = {}
var _cast_restore_slot: int = -2
var _cast_borrowed_rod := false
var _crypto := Crypto.new()


func is_co_focus_serene(k: Node) -> bool:
	## True when Pomodoro Co-Focus is active, co-presence is enabled, Hero is local/awake/healthy, and has no explicit plan.
	if k == null or k.get("nook_miles") == null or k.get("villagers") == null or k.villagers.life == null:
		return false
	var nm: Variant = k.nook_miles
	if not bool(nm.get("focus_active")) or not bool(nm.get("focus_co_presence")):
		return false
	if not local(k):
		return false
	var life: Life = k.villagers.life
	if life.mode != "awake" or life.fullness <= Life.HUNGRY or life.energy <= Life.TIRED:
		return false
	return plan.is_empty()


func get_co_focus_style(k: Node) -> Dictionary:
	if k == null or k.get("villagers") == null:
		return Quirks.pick_co_focus_style("dreamy")
	return Quirks.pick_co_focus_style_for(k.villagers, "clover")


func _sync_autonomy_co_focus(k: Node) -> void:
	if k == null or k.get("autonomy") == null or not k.autonomy.has_method("set_co_focus_serene"):
		return
	var nm: Variant = k.get("nook_miles")
	var serene_flag := nm != null and bool(nm.get("focus_active")) and bool(nm.get("focus_co_presence"))
	k.autonomy.call("set_co_focus_serene", serene_flag)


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
	return not plan.is_empty() or _active_local_excursion or _active_local_rest or local(k)


func direct(k: Node, verb: String, args: Dictionary) -> Dictionary:
	if not k.villagers.manager_only or k.session.read_only or k.session.commit_unknown_locked:
		return {"ok": false, "reason": "unavailable"}
	var is_cancel_or_finish := verb in ["cancel_activity", "finish_activity"]
	var ui_blk := interrupts(k) if is_cancel_or_finish else blocked(k)
	if ui_blk or (k.fishing.cast_state != "idle" and not (angling and verb == "cancel_activity")) or k.villagers.life.mode != "awake" or (k.player_controller.is_moving() and not walking):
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
	var stage: Variant = k.get("_interior_stage")
	var clover_on_stage_dir: bool = bool(k.call("is_clover_on_active_stage")) if k.has_method("is_clover_on_active_stage") else (stage != null and stage.is_active)
	if clover_on_stage_dir and stage != null and stage.site_id != Cabin.SITE and not InteriorSpecs.is_player_home_site(String(stage.site_id)):
		return {"ok": false, "reason": "wrong_location"}
	if kind == "shop":
		if bool(k.villagers.get("cabin_pending")):
			return {"ok": false, "reason": "cabin_pending"}
		option.room = args.get("room", "left")
		if not option.room is String or not Cabin.TITLES.has(option.room):
			return {"ok": false, "reason": "wrong_location"}
	elif kind in AT_HOME:
		var clover_in_iw_dir: bool = k.get("indoor_world") != null and bool(k.indoor_world.is_indoors("clover"))
		var at_home: bool = (clover_on_stage_dir and stage != null and InteriorSpecs.is_player_home_site(String(stage.site_id))) or clover_in_iw_dir
		var target_h_dir: Variant = (
			k.get_active_stage_home() if (clover_on_stage_dir and k.has_method("get_active_stage_home"))
			else (k.call("get_home_by_id", k.indoor_world.get_home_id("clover")) if (clover_in_iw_dir and k.has_method("get_home_by_id")) else _clover_home(k))
		)
		var cur_room_dir: String = stage.room_id if (clover_on_stage_dir and stage != null) else (String(k.indoor_world.get_room_id("clover")) if clover_in_iw_dir else "main")
		option.room = args.get("room", cur_room_dir if at_home and kind != "decorate" else "main")
		var hdoor_dir: Vector2i = k.call("get_home_door_cell", _clover_home_id(k)) as Vector2i if k.has_method("get_home_door_cell") else k.onboarding.player_tent_cell
		if hdoor_dir.x < 0 or target_h_dir == null or not option.room is String or option.room not in target_h_dir.get_unlocked_rooms():
			return {"ok": false, "reason": "wrong_location"}
		if kind != "decorate":
			for item in target_h_dir.rooms[option.room].items:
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
	var out_id := String(plan.get("action_id", ""))
	if out_id.is_empty() and not outcomes.is_empty():
		out_id = String(outcomes.front().get("action_id", ""))
	return {"ok": true, "action_id": out_id, "kind": kind}


func local(k: Node) -> bool:
	var ai_online: bool = bool(k.call("is_resident_ai_online_fast", "clover")) if k.has_method("is_resident_ai_online_fast") else (k.resident_gateway != null and bool(k.resident_gateway.is_resident_ai_online("clover")))
	return k.autonomy.get_owner("clover") == "autonomy" and not ai_online


func interrupt(k: Node, player := false) -> void:
	_end_plan("interrupted")
	_active_local_excursion = false
	_active_local_rest = false
	_clear_micro_runtime(k)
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
		k._sync_player_handheld_prop()
		if k.villagers.manager_only and k.villagers.life.mode != "awake":
			request_rest(k, "awake")


func _is_clover_seated_now(k: Node) -> bool:
	if not _clover_on_active_stage(k) and k != null and k.get("indoor_world") != null and bool(k.indoor_world.is_indoors("clover")):
		var c_pres: Dictionary = k.indoor_world.get_presence("clover")
		return not (c_pres.get("seat", {}) as Dictionary).is_empty()
	return k != null and k.player_actor != null and k.player_actor.is_seated_or_seating()


func blocked(k: Node, waking := false) -> bool:
	var ui_blk: bool = k.ui_root == null or (bool(k.ui_root.call("is_autonomy_blocked")) if k.ui_root.has_method("is_autonomy_blocked") else bool(k.ui_root.is_input_blocked()))
	var on_harbor: bool = k.has_method("is_on_harbor") and bool(k.call("is_on_harbor"))
	return k.onboarding.phase != "active" or ui_blk \
		or k.mystery_tour.is_active or on_harbor or k.swim_state.is_in_water() or k.terraforming.helmet_on \
		or (not waking and _is_clover_seated_now(k) and activity not in ["read", "sit", "stroll", "vignette", "micro_stroll"]) or player_hold > 0.0


func interrupts(k: Node, waking := false) -> bool:
	var ui_intr: bool = k.ui_root == null or (bool(k.ui_root.call("is_autonomy_interrupting")) if k.ui_root.has_method("is_autonomy_interrupting") else (bool(k.ui_root.call("is_autonomy_blocked")) if k.ui_root.has_method("is_autonomy_blocked") else bool(k.ui_root.is_input_blocked())))
	var on_harbor: bool = k.has_method("is_on_harbor") and bool(k.call("is_on_harbor"))
	return k.onboarding.phase != "active" or ui_intr \
		or k.mystery_tour.is_active or on_harbor or k.swim_state.is_in_water() or k.terraforming.helmet_on \
		or (not waking and _is_clover_seated_now(k) and activity not in ["read", "sit", "stroll", "vignette", "micro_stroll"]) or player_hold > 0.0


func _clover_home_id(k: Node) -> String:
	if k != null and k.has_method("get_resident_home_id"):
		var hid := String(k.call("get_resident_home_id", "clover")).strip_edges()
		if not hid.is_empty():
			return hid
	return "home_clover"


func _clover_home(k: Node) -> Variant:
	if k != null and k.has_method("get_resident_home"):
		var rh: Variant = k.call("get_resident_home", "clover")
		if rh != null:
			return rh
	return k.home if k != null else null


func _clover_physically_indoors(k: Node) -> bool:
	if k == null:
		return false
	if k.has_method("is_clover_physically_indoors"):
		return bool(k.call("is_clover_physically_indoors"))
	return bool(k.is_interior_active())


func _clover_on_active_stage(k: Node) -> bool:
	if k == null:
		return false
	if k.has_method("is_clover_on_active_stage"):
		return bool(k.call("is_clover_on_active_stage"))
	return bool(k.is_interior_active())


func _stage_follows_clover(k: Node) -> bool:
	if k == null:
		return false
	return IndoorWorld.stage_follows_resident(k, "clover")


func _clover_can_walk_on_stage(k: Node) -> bool:
	if not _clover_on_active_stage(k):
		return false
	var stg: Variant = k.get("_interior_stage")
	return stg != null and bool(stg.get("player_actor_placed"))


func busy(k: Node, allow_indoor_needs := false) -> bool:
	return blocked(k) or (not allow_indoor_needs and _clover_physically_indoors(k)) or k.fishing.cast_state != "idle" or k.villagers.life.mode != "awake"


func resume(k: Node) -> void:
	if not k.villagers.manager_only or k.session.read_only or k.session.commit_unknown_locked:
		return
	var life: Life = k.villagers.life
	if life.mode == "sleep":
		var recovery: Dictionary = k.session.commit_op("system", "sleep_recovery", func() -> Dictionary:
			var r_rec := life.advance(k, 0.0, true)
			if k.has_method("advance_non_hero_bodies"):
				k.call("advance_non_hero_bodies", 0.0, true)
			return r_rec
		, "", {}, false, PackedStringArray(["residents", "villagers"]))
		if not recovery.ok:
			push_warning("sleep_recovery slot=%s result=%s" % [k.session.slot_name, recovery])
			return
	if life.mode != "awake":
		if life.home_rest and k.onboarding.phase == "active":
			var bed_hid := String(life.bed.get("home_id", k.get_resident_home_id("clover") if k.has_method("get_resident_home_id") else "home_clover")).strip_edges()
			if bed_hid.is_empty():
				bed_hid = "home_clover"
			var target_h: Variant = k.call("get_home_by_id", bed_hid) if k.has_method("get_home_by_id") else k.home
			var has_door: bool = (k.call("get_home_door_cell", bed_hid) as Vector2i).x >= 0 if k.has_method("get_home_door_cell") else (k.onboarding.player_tent_cell.x >= 0)
			if target_h != null and has_door:
				var room: String = life.bed.get("room", "main")
				if not target_h.get_unlocked_rooms().has(room):
					room = "main"
				if k.get("indoor_world") != null and not _stage_follows_clover(k):
					resume_after_rest = bool(k.indoor_world.enter_home_for(k, "clover", bed_hid, room, "front", true).get("ok", false))
				else:
					resume_after_rest = k.enter_player_home(room, bed_hid).ok
					if resume_after_rest:
						k._restore_bed(life.bed)
		_show_rest(k)


static func _clover_is_stay_behind(k: Node) -> bool:
	if k == null:
		return false
	var away: bool = (k.has_method("is_on_harbor") and bool(k.call("is_on_harbor"))) or (k.has_method("is_visiting_home") and bool(k.call("is_visiting_home")))
	if not away:
		return false
	if k.has_method("is_traveling_resident"):
		return not bool(k.call("is_traveling_resident", "clover"))
	return false


func _show_rest(k: Node) -> void:
	if _clover_is_stay_behind(k):
		return
	var mode: String = k.villagers.life.mode
	var was_napping: bool = String(k.player_actor.active_activity_posture) == "napping" or bool(k.player_actor.get_meta("resting_on_bed", false))
	var on_bed: bool = mode != "awake" and k._indoor_seated and k.villagers.life.home_rest
	k.player_actor.set_meta("resting_on_bed", on_bed)
	if mode == "awake":
		var instant_stand_r: bool = (k.player_actor != null and not k.player_actor.visible) or (_clover_physically_indoors(k) and not _clover_on_active_stage(k))
		k._stand_up_if_seated(instant_stand_r)
		if k.get("indoor_world") != null and bool(k.indoor_world.is_indoors("clover")) and not _clover_on_active_stage(k):
			k.indoor_world.stand_up_for(k, "clover", false)
		k.player_actor.clear_activity_posture()
		k.player_actor.clear_pixel_bubble()
		wake_grace = 180.0
		idle = 0.0
		if was_napping and local(k) and player_hold <= 0.0:
			k.player_actor.play_tool_action("stretch_yawn")
			k.player_actor.show_pixel_bubble("happy", "", 2.2)
	else:
		micro_prop = ""
		_dream_seq = 0
		k.player_actor.clear_curiosity_gaze()
		k.player_actor.set_activity_posture("napping")
		k.player_actor.show_pixel_bubble("sleep", "", 8.6)
		rest_bubble = 8.4
	k._sync_player_handheld_prop()


func request_rest(k: Node, mode: String, auto_home := false, bed_uid := "", hint := Vector3.INF) -> Dictionary:
	if not k.villagers.manager_only or k.onboarding.phase != "active":
		return {"ok": false, "reason": "not_resident"}
	var stg_r: Variant = k.get("_interior_stage")
	var clover_on_stg: bool = _clover_on_active_stage(k)
	var clover_in_iw: bool = k.get("indoor_world") != null and bool(k.indoor_world.is_indoors("clover"))
	var clover_indoors: bool = clover_in_iw or clover_on_stg
	var at_home: bool = clover_in_iw or (clover_on_stg and stg_r != null and InteriorSpecs.is_player_home_site(String(stg_r.site_id)))
	var charging_rod: bool = bool(k.get("_fish_charge_active"))
	var placing_bld: bool = k.has_method("is_building_place_mode") and bool(k.call("is_building_place_mode"))
	var helmet_on: bool = k.terraforming != null and bool(k.terraforming.helmet_on)
	if k.player_actor != null and (not k.player_actor.visible or ( clover_in_iw and not clover_on_stg)) and bool(k.player_actor.is_getting_up()):
		k.player_actor.stand_up_to(k.player_actor.current_anchor_pos, true)
	var seated_or_hop: bool = bool(k.get("_outdoor_seated")) or bool(k.get("_indoor_seated")) or bool(k.player_actor.is_seated_or_seating()) or (k.player_actor.visible and bool(k.player_actor.is_getting_up())) or (k.player_controller != null and bool(k.player_controller.is_cliff_hopping()))
	var on_harbor_r: bool = k.has_method("is_on_harbor") and bool(k.call("is_on_harbor"))
	if mode != "awake" and (k.mystery_tour.is_active or on_harbor_r or k.swim_state.is_in_water() or k.fishing.cast_state != "idle" or charging_rod or placing_bld or helmet_on or (clover_indoors and not at_home) or seated_or_hop):
		return {"ok": false, "reason": "busy"}
	var seat := {}
	var bed := {}
	if not bed_uid.is_empty():
		var entry: Dictionary = stg_r.get_furniture_entry(bed_uid) if (clover_on_stg and stg_r != null and is_instance_valid(stg_r)) else {}
		if not at_home or not clover_on_stg or not entry.has("world_pos") or not k.db.item_has_tag(entry.id, "bed"):
			return {"ok": false, "reason": "missing_bed"}
		var bed_hint: Vector3 = hint if hint.is_finite() else k.player_actor.current_anchor_pos
		if k.has_method("_resolve_free_indoor_bed_seat"):
			var free_bed_r: Dictionary = k.call("_resolve_free_indoor_bed_seat", entry, bed_hint) as Dictionary
			if not bool(free_bed_r.get("ok", false)):
				if not auto_home and k.ui_root != null:
					k.ui_root.show_toast("这张床已经有人在休息了")
				return {"ok": false, "reason": String(free_bed_r.get("reason", "bed_occupied"))}
			seat = free_bed_r["seat"] as Dictionary
		else:
			seat = k._bed_seat(entry, bed_hint)
		var bed_hid := InteriorSpecs.home_id_from_site_id(String(k.interior_stage.site_id))
		bed = {"home_id": bed_hid, "room": k.interior_stage.room_id, "uid": bed_uid, "slot": seat.slot}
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
	if _clover_is_stay_behind(k):
		return
	if k._temporary_tool_visible and not k.player_actor.is_tool_action_active():
		k._sync_player_handheld_prop()
	player_hold = maxf(0.0, player_hold - delta)
	wake_grace = maxf(0.0, wake_grace - delta)
	routine.quiet = maxf(0.0, routine.quiet - delta)
	if not k.villagers.manager_only or k.onboarding.phase != "active" or k.session.read_only or k.session.commit_unknown_locked:
		return
	_sync_autonomy_co_focus(k)
	var life: Life = k.villagers.life
	elapsed += delta
	var flush_interval: float = 2.0 if life.mode != "awake" else 30.0
	if elapsed >= flush_interval:
		advance(k)
	if life.mode != "awake":
		rest_bubble -= delta
		if rest_bubble <= 0.0:
			_refresh_rest_dream_bubble(k)
		return
	if k.player_actor.is_getting_up():
		if not k.player_actor.visible or (_clover_physically_indoors(k) and not _clover_on_active_stage(k)):
			k.player_actor.stand_up_to(k.player_actor.current_anchor_pos, true)
		else:
			return
	if not pending.is_empty():
		var option := pending
		pending = {}
		var pend_blk := interrupts(k) if not plan.is_empty() else blocked(k)
		if pend_blk or not _launch(k, option):
			_end_plan("failed")
		return
	if angling:
		_tick_cast(k, delta)
		return
	if not activity.is_empty():
		if not _continuing(k) or interrupts(k) or k.player_controller.is_moving():
			interrupt(k)
			return
		# Short, unscheduled pauses are still free time. Finish the gesture before deciding.
		if plan.is_empty() and activity in ["micro_stroll", "vignette"]:
			idle += delta
		remaining -= delta
		if remaining > 0.0 and local(k):
			_tick_active_micro_theatre(k, delta)
			if activity.is_empty() or walking:
				return
		if remaining <= 0 and activity == "take_book" and life.fullness > Life.HUNGRY and life.energy > Life.TIRED:
			activity = ""
			_read_nearby(k)
		elif remaining <= 0 or life.fullness <= Life.HUNGRY or life.energy <= Life.TIRED:
			_finish_activity(k)
		return
	var stg_t: Variant = k.get("_interior_stage")
	var clover_on_stage: bool = _clover_on_active_stage(k)
	var clover_indoors_t: bool = _clover_physically_indoors(k)
	if (leave_home or (resume_after_rest and local(k))) and not blocked(k) and not walking_to_bed and not indoors and activity != "vignette":
		if not clover_indoors_t:
			resume_after_rest = false
			leave_home = false
		else:
			var in_ph_leave: bool = (k.get("indoor_world") != null and bool(k.indoor_world.is_indoors("clover"))) or (clover_on_stage and stg_t != null and InteriorSpecs.is_player_home_site(String(stg_t.site_id)))
			if in_ph_leave:
				# A rested resident can stay in for the rest of the night.
				if local(k) and Quirks.is_night(Quirks.settings(k.villagers, "clover"), k.clock.get_datetime().hour):
					if life.fullness > Life.HUNGRY or _meal(k):
						return
				resume_after_rest = false
				leave_home = false
				if k.has_method("exit_interior_for_clover"):
					k.exit_interior_for_clover()
				elif k.get("indoor_world") != null:
					k.indoor_world.exit_home_for(k, "clover", false)
				elif _stage_follows_clover(k):
					k.exit_interior()
				clover_on_stage = _clover_on_active_stage(k)
				clover_indoors_t = _clover_physically_indoors(k)
			elif clover_on_stage and stg_t != null and leave_home and stg_t.site_id == Cabin.SITE:
				resume_after_rest = false
				leave_home = false
				if _stage_follows_clover(k):
					k.exit_interior()
				clover_on_stage = _clover_on_active_stage(k)
				clover_indoors_t = _clover_physically_indoors(k)
	if walking_to_bed or indoors:
		if interrupts(k) or not _continuing(k) or not clover_on_stage or not k.player_controller.is_moving():
			interrupt(k)
		return
	# An idle resident left at home (on-stage OR off-stage in indoor_world!) or in the shop can still eat and rest.
	var inside_ph: bool = (k.get("indoor_world") != null and bool(k.indoor_world.is_indoors("clover"))) or (clover_on_stage and stg_t != null and InteriorSpecs.is_player_home_site(String(stg_t.site_id)))
	var inside_cabin: bool = clover_on_stage and stg_t != null and stg_t.site_id == Cabin.SITE
	var inside: bool = inside_ph or inside_cabin
	var intr_now: bool = interrupts(k) or (not inside and clover_indoors_t) or k.fishing.cast_state != "idle" or k.villagers.life.mode != "awake"
	if intr_now:
		if walking:
			interrupt(k)
		idle = 0.0
		return
	if busy(k, inside):
		# Pure observation modals (NookPhone, Partner Panel, Daily Book) pause starting NEW
		# autonomous work without interrupting an already-started Agent or local walk.
		if walking and k.player_controller.is_moving():
			if plan.get("destination") == "manager" and Living.can_talk(k):
				k.player_controller.cancel_click_walk()
				_finish_approach(k)
				return
			if not plan.is_empty():
				idle = 0.0
		return
	if k.player_controller.is_moving():
		if walking and plan.get("destination") == "manager" and Living.can_talk(k):
			# Stop at speaking distance even when the manager moved during the approach.
			k.player_controller.cancel_click_walk()
			_finish_approach(k)
			return
		# A local detour suspends the idle clock. Manual travel starts a fresh wait.
		if not walking or not plan.is_empty():
			idle = 0.0
		return
	if walking:
		if plan.get("destination") == "manager" and Living.can_talk(k):
			walking = false
			_finish_approach(k)
			return
		_end_plan("failed", "path_stopped")
		_active_local_excursion = false
	walking = false
	if not local(k):
		idle = 0.0
		return
	idle += delta
	if idle < IDLE_SECONDS:
		_tick_idle_micro_life(k, delta, inside)
		return
	idle = 0.0
	if life.fullness <= Life.HUNGRY and _meal(k):
		return
	var hour: int = k.clock.get_datetime().hour
	var night := Quirks.is_night(Quirks.settings(k.villagers, "clover"), hour)
	var tired := _needs_rest(k, night)
	if inside:
		if tired and inside_ph:
			if _clover_can_walk_on_stage(k):
				_find_bed(k, "sleep" if night else "rest")
			else:
				_find_bed_offstage(k, "sleep" if night else "rest")
		elif tired or life.fullness <= Life.HUNGRY:
			if inside_ph:
				if k.has_method("exit_interior_for_clover"):
					k.exit_interior_for_clover()
				elif k.get("indoor_world") != null:
					k.indoor_world.exit_home_for(k, "clover", false)
			elif _stage_follows_clover(k):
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
	# G2 Pomodoro Co-Focus: guide Hero into a serene temperament-matched vignette instead of noisy chores!
	if is_co_focus_serene(k):
		_try_start_co_focus_vignette(k, false)
		return
	var options := routine.options(k, targets(k))
	for option in options:
		if start(k, option):
			routine.remember(k, option.kind)
			return
	# Staying put is valid, including when the path to an activity is blocked.
	routine.quiet = 15 * 60


func _needs_rest(k: Node, night: bool) -> bool:
	var life: Life = k.villagers.life
	return wake_grace <= 0 and (life.energy <= Life.TIRED or (night and life.energy < 80 and not _slept_tonight(k)))


func _can_roam(k: Node, inside: bool) -> bool:
	var life: Life = k.villagers.life
	if life.fullness <= Life.HUNGRY or life.energy <= Life.TIRED:
		return false
	var hour: int = k.clock.get_datetime().hour
	var night := Quirks.is_night(Quirks.settings(k.villagers, "clover"), hour)
	return not _needs_rest(k, night) and (inside or night or routine.quiet > 0.0)


func _slept_tonight(k: Node) -> bool:
	var dt: Dictionary = k.clock.get_datetime()
	var bedtime := Quirks.bedtime(Quirks.settings(k.villagers, "clover"))
	var since: int = k.clock.get_effective_utc_sec() - (posmod(dt.hour - bedtime, 24) * 3600 + dt.minute * 60 + dt.second)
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
	var ate: Array[String] = []
	var result: Dictionary = k.session.commit_op("system", "daily_needs", func() -> Dictionary:
		var h_adv: Dictionary = k.villagers.life.advance(k, seconds)
		if k.has_method("advance_non_hero_bodies"):
			k.call("advance_non_hero_bodies", seconds, false)
			_feed_residents(k, ate)
		return h_adv
	, "", {}, true, PackedStringArray(["residents", "villagers"]))
	if not result.ok:
		push_warning("daily_needs slot=%s result=%s" % [k.session.slot_name, result])
		return
	for cid in ate:
		var actor: Variant = k.get_resident_actor(cid)
		if actor != null and actor.visible:
			actor.play_tool_action("eat_item")
	if k.villagers.life.mode != before:
		_show_rest(k)


func _walk(k: Node, stand: Vector3, face: Vector3, action: Dictionary) -> bool:
	action.kind = "local_work"
	action.generation = generation
	var started_local_exc: bool = local(k) and plan.is_empty() and (action.has("micro_excursion") or action.has("spot_vignette") or action.has("pause") or action.has("bench_seat"))
	var is_rest_step: bool = plan.is_empty() and (action.has("rest") or action.has("bedroom") or action.has("bed"))
	var keep_local_rest: bool = is_rest_step and (local(k) or _active_local_rest)
	walking = true
	_active_local_excursion = started_local_exc
	_active_local_rest = keep_local_rest
	if k.player_controller.walk_and_interact(stand, face, action):
		return true
	walking = false
	_active_local_excursion = false
	_active_local_rest = false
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
	var id := _crypto.generate_random_bytes(12).hex_encode()
	generation += 1
	travel_phase = "walking"
	plan = {"kind": "walk", "state": "running", "action_id": id, "destination_cell": [cell.x, cell.y]}
	if target.has("face") and not bool(target.get("manager_in_cabin", false)):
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
	var launched_id := _crypto.generate_random_bytes(12).hex_encode()
	plan = {"action_id": launched_id, "kind": option.kind, "state": "running"}
	if k.player_actor.is_getting_up():
		pending = option
		return true
	if not _launch(k, option):
		if not plan.is_empty():
			_end_plan("failed", "unreachable")
		elif not outcomes.is_empty() and outcomes.front().get("action_id") == launched_id and outcomes.front().get("state") == "done":
			return true
		return false
	return not plan.is_empty() or (not outcomes.is_empty() and outcomes.front().get("action_id") == launched_id and outcomes.front().get("state") == "done")


func _launch(k: Node, option: Dictionary) -> bool:
	if _clover_can_walk_on_stage(k) and option.kind in LEISURE:
		_browse(k, option)
		return not plan.is_empty()
	if k.get("indoor_world") != null and bool(k.indoor_world.is_indoors("clover")) and option.kind in LEISURE:
		if option.kind in AT_HOME or option.kind in ["tidy", "cook"]:
			_perform_offstage_home_option(k, option)
			return not plan.is_empty() or (not outcomes.is_empty() and outcomes.front().get("state") == "done")
		if not bool((k.exit_interior_for_clover() if k.has_method("exit_interior_for_clover") else k.indoor_world.exit_home_for(k, "clover", false)).get("ok", false)):
			return false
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
			if bool(k.villagers.get("cabin_pending")) or not _stage_follows_clover(k):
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
	_stroll_context = ""
	_stroll_focus = Vector3.INF
	if routine.rng == null:
		routine.seed_for_today(k)
	var here: Vector2i = k.get_player_cell()
	var first := routine.rng.randi_range(0, 7)
	if kind == "stroll" and local(k):
		var scenic := _pick_scenic_stroll_destination(k)
		if not scenic.is_empty():
			var sc_action: Dictionary = {"pause": "stroll"}
			if scenic.has("bench_seat"):
				sc_action["bench_seat"] = scenic["bench_seat"]
			if scenic.has("context"):
				sc_action["stroll_context"] = scenic["context"]
				sc_action["stroll_focus"] = scenic["face"]
			if _walk(k, scenic["stand"] as Vector3, scenic["face"] as Vector3, sc_action):
				return true
	for r in range(1, 15):
		for i in 8:
			var dir := Vector2.RIGHT.rotated((first + i) * PI / 4.0)
			var dest := here + Vector2i((dir * (r + 4 if kind == "stroll" else r)).round())
			if not k.tile_nav.is_walkable(dest.x, dest.y) or not k.tile_nav.are_cells_connected(here, dest):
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
	_vignette_done_this_visit = false
	_shop_resume_rem = 0.0
	if option.kind == "shop":
		if not _stage_follows_clover(k):
			_end_plan("failed", "stage_busy")
			return
		CabinUi.enter(k)
		if not k.is_interior_active() or k.interior_stage.site_id != Cabin.SITE:
			_end_plan("failed", "entry_failed")
			return
		_browse(k, option)
		return
	var target_hid := _clover_home_id(k)
	var enter_res: Dictionary = (
		k.indoor_world.enter_home_for(k, "clover", target_hid, "main", "front", false)
		if k.get("indoor_world") != null
		else k.enter_player_home("main", target_hid)
	)
	if not bool(enter_res.get("ok", false)):
		_end_plan("failed")
		return
	if not _clover_can_walk_on_stage(k):
		_perform_offstage_home_option(k, option)
		return
	if option.kind in AT_HOME or (option.kind == "cook" and String(option.get("room", "main")) != k.interior_stage.room_id):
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


func _perform_offstage_home_option(k: Node, option: Dictionary) -> void:
	if k == null or k.get("indoor_world") == null or not bool(k.indoor_world.is_indoors("clover")):
		_end_plan("failed", "not_indoors")
		return
	var want_room := String(option.get("room", "")).strip_edges()
	if not want_room.is_empty() and String(k.indoor_world.get_room_id("clover")) != want_room:
		var sw_r: Dictionary = k.indoor_world.switch_room_for(k, "clover", want_room)
		if not bool(sw_r.get("ok", false)):
			_end_plan("failed", "door_blocked")
			leave_home = true
			return
		if _clover_can_walk_on_stage(k):
			_browse(k, option)
			return
	var kind := String(option.get("kind", ""))
	var req_uid := String(option.get("uid", ""))
	var cur_hid := String(k.indoor_world.get_home_id("clover"))
	var cur_rid := String(k.indoor_world.get_room_id("clover"))
	var cur_h: Variant = k.call("get_home_by_id", cur_hid) if k.has_method("get_home_by_id") else _clover_home(k)
	if kind == "tidy":
		if _tidy(k):
			activity = "tidy"
			remaining = 6.0
		else:
			leave_home = true
		return
	if kind == "decorate":
		activity = "decorate"
		remaining = 600.0
		return
	if kind in ["rest", "sleep"]:
		var rr_bed: Dictionary = k.indoor_world.rest_for(k, "clover", kind, req_uid, -1, "clover")
		if bool(rr_bed.get("ok", false)):
			walking = false
			walking_to_bed = false
			_active_local_rest = false
			leave_home = false
			resume_after_rest = true
			_show_rest(k)
			var bed_d: Dictionary = rr_bed.get("bed", {}) as Dictionary
			plan.uid = String(bed_d.get("uid", req_uid))
			_end_plan("done")
		else:
			_end_plan("failed", String(rr_bed.get("reason", "missing_bed")))
			leave_home = true
		return
	if kind == "sit":
		var sr: Dictionary = k.indoor_world.sit_for(k, "clover", req_uid, -1, "sit", "", false)
		if bool(sr.get("ok", false)):
			var sit_uid := String(sr.get("uid", req_uid))
			var sit_iid := ""
			if cur_h != null and cur_h.has_method("find_room_item"):
				var it_s: Dictionary = cur_h.call("find_room_item", cur_rid, sit_uid) as Dictionary
				sit_iid = String(it_s.get("id", ""))
			_pause(k, "sit", sit_iid)
		else:
			_end_plan("failed", String(sr.get("reason", "unreachable_furniture")))
			leave_home = true
		return
	if kind == "read":
		var rd_r: Dictionary = k.indoor_world.read_book_for(k, "clover", req_uid, "")
		if bool(rd_r.get("ok", false)):
			book_source = String(rd_r.get("book_source", req_uid))
			_pause(k, "read", "furn_bookshelf")
		else:
			_end_plan("failed", String(rd_r.get("reason", "unreachable_furniture")))
			leave_home = true
		return
	if kind == "cook":
		var cook_r: Dictionary = k.session.commit_op("clover", "cook", func(): return House.cook(k, option.recipe))
		if bool(cook_r.get("ok", false)):
			activity = "cook"
			remaining = 12.0
			if k.ui_root != null:
				k.ui_root.refresh_all_views()
		else:
			leave_home = true
		return
	_end_plan("failed", "offstage")
	leave_home = true


func _find_bed_offstage(k: Node, mode: String) -> void:
	walking_to_bed = false
	_active_local_rest = false
	if k == null or k.get("indoor_world") == null or not bool(k.indoor_world.is_indoors("clover")):
		request_rest(k, mode, true)
		return
	var res: Dictionary = k.indoor_world.rest_for(k, "clover", mode, "", -1, "clover")
	if not bool(res.get("ok", false)):
		var cur_hid := String(k.indoor_world.get_home_id("clover"))
		var cur_rid := String(k.indoor_world.get_room_id("clover"))
		var target_h: Variant = k.call("get_home_by_id", cur_hid) if k.has_method("get_home_by_id") else _clover_home(k)
		if target_h != null:
			for rid_v in target_h.get_unlocked_rooms():
				var rid := String(rid_v)
				if rid == cur_rid:
					continue
				var r_items: Array = (target_h.rooms.get(rid, {}) as Dictionary).get("items", []) as Array
				if r_items.any(func(item): return k.db != null and k.db.item_has_tag(String(item.get("id", "")), "bed")):
					var sw_r: Dictionary = k.indoor_world.switch_room_for(k, "clover", rid)
					if bool(sw_r.get("ok", false)):
						res = k.indoor_world.rest_for(k, "clover", mode, "", -1, "clover")
						if bool(res.get("ok", false)):
							break
	if bool(res.get("ok", false)):
		walking = false
		leave_home = false
		resume_after_rest = true
		_show_rest(k)
	else:
		request_rest(k, mode, true)


func _browse(k: Node, option: Dictionary) -> void:
	var stage = k.interior_stage
	# Leave through the main room, then continue the same plan on the outdoor map.
	var home_dest: bool = option.kind in AT_HOME or option.kind in ["cook", "vignette"]
	var cur_site_s := String(stage.site_id)
	var active_home_site := cur_site_s if InteriorSpecs.is_player_home_site(cur_site_s) else "home:player"
	var destination := Cabin.SITE if option.kind == "shop" else (active_home_site if home_dest else "outdoors")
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
	if not leaving and not plan.is_empty():
		plan["room"] = room
	if stage.room_id != room:
		var next: String = room if stage.room_id == "main" else "main"
		var browse_home: Variant = k.get_active_stage_home() if k.has_method("get_active_stage_home") else k.home
		if InteriorSpecs.is_player_home_site(String(stage.site_id)) and browse_home != null and browse_home.has_method("find_room_path"):
			var rpath: Array[String] = browse_home.find_room_path(stage.room_id, room)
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
	elif home_dest:
		if _walk_furniture(k, option):
			return
		_end_plan("failed", "unreachable_furniture")
	else:
		var displays: Array = stage.get_room_items().filter(func(item): return item.uid != "counter" and not bool(item.get("decor", false)))
		if displays.is_empty():
			displays = stage.get_room_items()
		if not displays.is_empty():
			if routine.rng == null:
				routine.seed_for_today(k)
			var first := routine.rng.randi_range(0, displays.size() - 1)
			for offset in displays.size():
				var display: Dictionary = displays[(first + offset) % displays.size()]
				if _walk_furniture(k, {"kind": "shop", "uid": display.uid}):
					return
		_end_plan("failed", "no_reachable_display")
	leave_home = true


func _furniture_max_reach(k: Node, entry: Dictionary, for_arrival := false) -> float:
	var iid := String(entry.get("id", ""))
	if k.db != null and (k.db.item_has_tag(iid, "seat") or k.db.item_has_tag(iid, "bed")):
		return 4.45 if for_arrival else 4.25
	return 3.45 if for_arrival else 3.25


func _walk_furniture(k: Node, option: Dictionary) -> bool:
	var entry: Dictionary = k.interior_stage.get_furniture_entry(option.uid)
	if not entry.has("world_pos"):
		return false
	var offset := Vector3(0, 0, 1.1).rotated(Vector3.UP, deg_to_rad(float(entry.get("rot", 0))))
	var stand: Vector3 = k.interior_stage.walk.clamp_to_nearest_walkable(entry.world_pos + offset)
	if option.kind in ["rest", "sleep"] or (option.kind in ["read", "sit"] and k.db.item_has_tag(entry.id, "seat")):
		stand = k._seat_approach(entry, k.player_actor.current_anchor_pos)
	if stand.distance_to(entry.world_pos) > _furniture_max_reach(k, entry, false):
		return false
	indoors = true
	travel_phase = "return_book" if option.kind == "return_book" else ("find_seat" if not book_source.is_empty() else "approach")
	if _walk(k, stand, entry.world_pos, {"inside": option}):
		return true
	indoors = false
	return false


func _read_nearby(k: Node) -> void:
	var shelf: Dictionary = k.interior_stage.get_furniture_entry(book_source)
	if shelf.get("id") != "furn_bookshelf" or not InteriorSpecs.is_player_home_site(String(k.interior_stage.site_id)):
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
	var site_ok: bool = (k.interior_stage.site_id == Cabin.SITE) if shop else InteriorSpecs.is_player_home_site(String(k.interior_stage.site_id))
	if not site_ok or not entry.has("world_pos") or k.player_actor.current_anchor_pos.distance_to(entry.world_pos) > _furniture_max_reach(k, entry, true):
		_finish_activity(k, true)
		return
	if option.kind == "vignette":
		_begin_room_vignette_at(k, entry, option)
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
		k._play_world_foley("cook_chime", -1.0, entry.get("world_pos", k.player_actor.current_anchor_pos) as Vector3, -3.5)
		k.ui_root.refresh_all_views()
		return
	if shop and _shop_resume_rem > 0.0:
		activity = "shop"
		remaining = _shop_resume_rem
		_shop_resume_rem = 0.0
		_shop_hop_cd = _rng_micro(k).randf_range(18.0, 26.0)
		k.player_actor.look_at_curiosity((entry.world_pos as Vector3) + Vector3(0.0, 0.55, 0.0), 3.4, false)
		k.player_actor.play_tool_action("interact_touch", entry.world_pos as Vector3)
		var sh_em := "sparkle" if _rng_micro(k).randf() < 0.55 else "question"
		k.player_actor.show_pixel_bubble(sh_em, "", 2.4)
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
	if routine.rng == null:
		routine.seed_for_today(k)
	remaining = routine.rng.randf_range(span.x, span.y)
	if kind in ["sit", "read", "view"]:
		remaining = minf(remaining * 2.0, 1800.0)
	# Let an offline resident linger by the water without scheduling extra trips.
	if kind == "view" and local(k):
		remaining = maxf(remaining, 15 * 60.0)
	_micro_cd = _rng_micro(k).randf_range(3.6, 6.8)
	_shop_hop_cd = _rng_micro(k).randf_range(18.0, 26.0)
	if kind == "sit" and local(k):
		var hr_sit := int(k.clock.get_datetime().get("hour", 14))
		micro_prop = "tea_cup" if (hr_sit >= 16 or hr_sit < 9 or k.is_currently_raining()) else "coffee_cup"
		k._sync_player_handheld_prop()
	if kind == "read":
		k._sync_player_handheld_prop()
	if k._indoor_seated and kind == "read":
		k.player_actor.set_activity_posture("reading")
	if kind == "shop" and local(k):
		k.player_actor.play_tool_action("interact_touch")
	var icon: String = {"read":"book", "sit":"tea", "stroll":"leaf", "view":"sun", "shop":"shop"}[kind]
	if kind == "stroll" and _stroll_context == "campfire":
		icon = "fire"
	elif kind == "stroll" and _stroll_context == "flower":
		icon = "flower"
	elif kind == "stroll" and k._outdoor_seated:
		icon = "tea"
	k.player_actor.show_pixel_bubble(icon, "", 3.0)


func _finish_activity(k: Node, interrupted := false) -> void:
	var finished_kind := activity
	var was_auto_visit := not plan.is_empty()
	var return_book: bool = not interrupted and activity == "read" and not book_source.is_empty() and k._indoor_seated
	activity = ""
	remaining = 0
	_active_local_excursion = false
	_active_local_rest = false
	if interrupted or was_auto_visit or finished_kind not in ["micro_stroll", "vignette"]:
		idle = 0.0
	micro_prop = ""
	_vignette_kind = ""
	_vignette_item_id = ""
	_vignette_focus = Vector3.INF
	_stroll_context = ""
	_stroll_focus = Vector3.INF
	_watch_uid = ""
	_shop_resume_rem = 0.0
	k.player_actor.clear_curiosity_gaze()
	k.player_actor.clear_activity_posture()
	k.player_actor.clear_pixel_bubble()
	var instant_stand_fa: bool = (k.player_actor != null and not k.player_actor.visible) or (_clover_physically_indoors(k) and not _clover_on_active_stage(k))
	k._stand_up_if_seated(instant_stand_fa)
	if k.get("indoor_world") != null and bool(k.indoor_world.is_indoors("clover")) and not _clover_on_active_stage(k):
		k.indoor_world.stand_up_for(k, "clover", false)
	if return_book and _clover_can_walk_on_stage(k) and InteriorSpecs.is_player_home_site(String(k.interior_stage.site_id)):
		if _walk_furniture(k, {"kind": "return_book", "uid": book_source}):
			return
		interrupted = true
	if not interrupted and finished_kind == "sit" and local(k) and _clover_can_walk_on_stage(k) and InteriorSpecs.is_player_home_site(String(k.interior_stage.site_id)) and not _vignette_done_this_visit:
		var life: Life = k.villagers.life
		if life.fullness > Life.HUNGRY and life.energy > Life.TIRED:
			if _try_start_room_vignette(k, true):
				return
	if interrupted:
		_end_plan("failed", "interaction_failed")
	else:
		_end_plan("done")
	book_source = ""
	k._sync_player_handheld_prop()
	leave_home = _clover_physically_indoors(k) and (was_auto_visit or finished_kind != "vignette")


func _go_home(k: Node, mode: String) -> void:
	generation += 1
	if not _visit_home(k, {"rest": mode}):
		request_rest(k, mode, true)


func on_rest_path_blocked(k: Node, action: Dictionary) -> void:
	if not walking or action.get("generation") != generation or not plan.is_empty():
		return
	if not _continuing(k) or interrupts(k) or k.player_controller.is_moving() or k.session.read_only or k.session.commit_unknown_locked:
		return
	# The dock's solid props can block a direct return from a fishing spot.
	# Try its boarding aisle once, then use the usual unreachable-home fallback.
	if not _clover_physically_indoors(k) and not action.has("dock_step"):
		var here: Vector2i = k.get_player_cell()
		if k.tile_map.get_ground(here.x, here.y) == TileMapData.Ground.AIRPORT_DOCK:
			var aisle: Vector3 = k._find_dock_stand_pos(k.tile_map)
			if k.player_actor.current_anchor_pos.distance_to(aisle) > 0.6:
				if _walk(k, aisle, aisle, {"rest": action.rest, "dock_step": "aisle"}):
					return
	walking = false
	walking_to_bed = false
	_active_local_rest = false
	idle = 0.0
	request_rest(k, action.rest, true)


func _find_bed(k: Node, mode: String) -> void:
	var stage = k.interior_stage
	walking_to_bed = true
	for item in stage.get_room_items():
		if not k.db.item_has_tag(item.id, "bed"):
			continue
		var entry: Dictionary = stage.get_furniture_entry(item.uid)
		if not entry.has("world_pos"):
			continue
		if k.has_method("_resolve_free_indoor_bed_seat"):
			var chk_bed: Dictionary = k.call("_resolve_free_indoor_bed_seat", entry, k.player_actor.current_anchor_pos) as Dictionary
			if not bool(chk_bed.get("ok", false)):
				continue
		var stand: Vector3 = k._seat_approach(entry, k.player_actor.current_anchor_pos)
		if _walk(k, stand, entry.world_pos, {"bed": item.uid, "rest": mode}):
			return
	# Follow shortest BFS hop through room connections to any unlocked bedroom containing a bed!
	var bed_next_room := ""
	var active_h: Variant = k.call("get_active_stage_home") if (k.has_method("get_active_stage_home") and _clover_on_active_stage(k)) else _clover_home(k)
	if active_h == null:
		active_h = _clover_home(k)
	if active_h != null and active_h.has_method("find_room_path"):
		for rid in active_h.get_unlocked_rooms():
			if rid == stage.room_id:
				continue
			var room_d: Dictionary = active_h.rooms.get(rid, {})
			var r_items: Array = room_d.get("items", [])
			if r_items.any(func(item): return k.db.item_has_tag(item.id, "bed")):
				var rpath: Array[String] = active_h.find_room_path(stage.room_id, rid)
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
	_active_local_rest = false
	request_rest(k, mode, true)


func _clover_home_placement(k: Node) -> Dictionary:
	var hid := _clover_home_id(k)
	if k != null and k.get("homes") != null and k.tile_map != null:
		var pl: Dictionary = k.homes.get_home_placement(hid, k.tile_map)
		if not pl.is_empty():
			return pl
	var cell: Vector2i = k.onboarding.player_tent_cell
	if cell.x >= 0 and k.tile_map != null:
		return k.tile_map.get_placement_at(cell.x, cell.y)
	return {}


func home_door(k: Node) -> Vector3:
	var ch: Variant = _clover_home(k)
	var ch_stage: int = int(ch.stage) if ch != null else (int(k.home.stage) if k.home != null else 0)
	var house: Dictionary = _clover_home_placement(k)
	var cx: int = int(house.get("cx", k.onboarding.player_tent_cell.x))
	var cz: int = int(house.get("cz", k.onboarding.player_tent_cell.y))
	var w := maxi(3, int(house.get("w", 4 if ch_stage >= 1 else 3)))
	var h := maxi(3, int(house.get("h", 3)))
	return k._find_building_front_door_pos(k.tile_map, cx, cz, w, h)


func _visit_home(k: Node, action: Dictionary) -> bool:
	var house: Dictionary = _clover_home_placement(k)
	var cx: int = int(house.get("cx", k.onboarding.player_tent_cell.x))
	var cz: int = int(house.get("cz", k.onboarding.player_tent_cell.y))
	return cx >= 0 and cz >= 0 and _walk(k, home_door(k), k.tile_map.cell_center_world(cx, cz), action)


func _meal_slot(k: Node, items: Array, equipped := -1, shared := false) -> int:
	var slot := -1
	var best := -1.0
	for i in items.size():
		var item: Dictionary = items[i]
		if item.is_empty() or Life.protected(item) or i == equipped:
			continue
		var iid := String(item.get("id", ""))
		if iid == "spoiled_food" or item.get("meta", {}).has("gift_to"):
			continue
		if shared and not iid.begins_with("dish_") and k.db.get_item_category(iid) != "fruit":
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
	return slot


# Reserve only prepared dishes and fruit from shared refrigerators. Keep raw ingredients for cooking.
func _fridge_meal(k: Node, cid: String, pockets: Variant) -> Dictionary:
	if k.is_away_from_main_island() or k.tile_map.write_fence:
		return {}
	var key := cid.strip_edges().to_lower()
	if key.is_empty():
		key = "clover"
	for hid in k.homes.list_player_home_ids():
		var home: Variant = k.homes.get_home(hid)
		if home == null:
			continue
		var idx := _meal_slot(k, home.fridge_items, -1, true)
		if idx < 0:
			continue
		# Nested calls expand the daily_needs snapshot only when a fridge actually supplies food.
		return k.session.commit_op(key, "fridge_meal", func() -> Dictionary:
			if pockets != null and pockets.count_free_slots() > 0:
				var taken: Dictionary = home.withdraw_from_fridge(idx, 1, pockets, k.db)
				if not taken.ok:
					return taken
				var slot := _meal_slot(k, pockets.slots, pockets.equipped_slot)
				if slot < 0:
					return {"ok": false, "reason": "meal_changed"}
				return k.villagers.life.eat(k, slot, pockets.get_slot(slot), true, key)
			# Full-pocket direct consumption from shared fridge (eliminates full-pocket hunger deadlock!)
			if idx < 0 or idx >= home.fridge_items.size():
				return {"ok": false, "reason": "meal_changed"}
			var ft: Dictionary = home.fridge_items[idx]
			if ft.is_empty() or Life.protected(ft):
				return {"ok": false, "reason": "protected"}
			var iid := String(ft.get("id", ""))
			if iid.is_empty() or iid == "spoiled_food":
				return {"ok": false, "reason": "cannot_eat"}
			var f_meta: Dictionary = (ft.get("meta", {}) as Dictionary) if (ft.get("meta") is Dictionary) else {}
			if f_meta.has("gift_to"):
				return {"ok": false, "reason": "protected"}
			if f_meta.get("fresh_u") is Array and not (f_meta["fresh_u"] as Array).is_empty():
				if int((f_meta["fresh_u"] as Array)[0]) <= 0:
					return {"ok": false, "reason": "spoiled"}
			var points: int = int(k.db.get_edible_stamina(iid))
			if points <= 0 or int(k.db.get_item(iid).get("max_sips", 0)) > 1:
				return {"ok": false, "reason": "not_meal"}
			var bd: Variant = k.call("get_resident_body", key) if k.has_method("get_resident_body") else (k.villagers.life if key == "clover" else null)
			if bd == null and key == "clover":
				bd = k.villagers.life
			if bd == null or String(bd.mode) != "awake":
				return {"ok": false, "reason": "cannot_eat"}
			if float(bd.fullness) >= 100.0:
				return {"ok": false, "reason": "not_meal"}
			var have := maxi(1, int(ft.get("qty", 1)))
			var sp := FoodEcology.pop_fifo_fresh_meta(iid, f_meta, have, 1, k.db)
			var taken_item := ft.duplicate(true)
			taken_item["qty"] = 1
			taken_item["meta"] = (sp.get("taken_meta", f_meta) as Dictionary).duplicate(true)
			if have <= 1:
				home.fridge_items.remove_at(idx)
			else:
				ft["qty"] = have - 1
				ft["meta"] = (sp.get("remain_meta", f_meta) as Dictionary).duplicate(true)
				home.fridge_items[idx] = ft
			if key == "clover" and k.nook_miles != null:
				k.nook_miles.record_stat("fruit_eaten", 1)
			if key == "clover" and k.villagers != null and k.villagers.life != null and k.villagers.life.food_ecology != null and k.villagers.life.food_ecology.has_method("apply_eat_buff"):
				var is_rain := bool(k.call("is_currently_raining")) if k.has_method("is_currently_raining") else false
				var w_id := String(k.call("_resolve_live_weather_id")) if k.has_method("_resolve_live_weather_id") else ""
				k.villagers.life.food_ecology.call("apply_eat_buff", iid, taken_item, k.db, w_id, is_rain)
			bd.fullness = minf(100.0, float(bd.fullness) + 24.0 + 8.0 * float(points))
			bd.energy = minf(100.0, float(bd.energy) + 3.0 * float(points))
			k.villagers.life.record(k, "eat", "吃了" + k.db.get_item_name(iid), {"item_id": iid}, [key])
			return {
				"ok": true,
				"item_id": iid,
				"actor_cid": key,
				"fullness": float(bd.fullness),
				"energy": float(bd.energy),
				"direct_from_fridge": true,
			}
		, "", {}, true, PackedStringArray(["homes", "residents", "villagers", "nook_miles"]) if key != "clover" else PackedStringArray())
	return {}


# Called inside daily_needs so the meal, its ingredients and the journal roll back together.
func _feed_residents(k: Node, ate: Array[String]) -> void:
	if k.is_away_from_main_island() or k.tile_map.write_fence or k.onboarding.phase != "active":
		return
	for cid in k.residents.list_resident_ids():
		if cid == "clover" or k.autonomy.get_owner(cid) != "autonomy":
			continue
		var body: Variant = k.get_resident_body(cid)
		if body.mode != "awake" or body.fullness > Life.HUNGRY:
			continue
		if k.is_resident_ai_online_fast(cid) or k.is_resident_moving(cid) or k.is_resident_swimming(cid) or k.fishing.is_resident_casting(cid):
			continue
		if k.autonomy.is_partner_sleeping_in_cabin(cid) or k.player_controller.has_resident_pending_action(cid):
			continue
		var pockets: Variant = k.get_resident_pockets(cid)
		var slot := _meal_slot(k, pockets.slots, pockets.equipped_slot)
		var meal: Dictionary = k.villagers.life.eat(k, slot, pockets.get_slot(slot), true, cid) if slot >= 0 else _fridge_meal(k, cid, pockets)
		if meal.get("ok", false):
			ate.append(cid)


func _meal(k: Node) -> bool:
	var slot := _meal_slot(k, k.pockets.slots, k.pockets.equipped_slot)
	if slot < 0:
		var shared := _fridge_meal(k, "clover", k.pockets)
		if not shared.is_empty():
			return _finish_meal(k, shared)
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
	return _finish_meal(k, result)


func _finish_meal(k: Node, result: Dictionary) -> bool:
	if result.ok:
		if local(k) and String(result.get("item_id", "")).begins_with("dish_"):
			# Tomodachi Life "Super All-Time Favorite" gourmet cooked-dish bliss spin!
			k.player_actor.play_tool_action("food_bliss_spin")
			k.player_actor.show_pixel_bubble("heart", "", 2.8)
		else:
			if local(k):
				k.player_actor.play_tool_action("eat_item")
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
			var c_md: Dictionary = (p.get("meta", {}) as Dictionary) if (p.get("meta") is Dictionary) else {}
			if bool(p.get("locked", false)) or bool(c_md.get("locked", false)):
				continue
			if int(c_md.get("stage", 0)) >= 3:
				if not House.can_auto_harvest_crop(k, p):
					continue
				task = "harvest_crop"
			else:
				task = "water"
				if c_md.get("watered_today", false) or k.is_currently_raining():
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
		if k.get("personal_life") != null:
			var claim_k := ""
			if task == "water":
				claim_k = "crop_water:" + String(p.id)
			elif task == "harvest_crop":
				claim_k = "crop_harvest:" + String(p.id)
			elif task in ["harvest", "gather"]:
				claim_k = "gather:" + String(p.id)
			if not claim_k.is_empty():
				var claim_owner: String = k.personal_life.get_duty_target_owner(claim_k)
				if not claim_owner.is_empty() and claim_owner != "clover":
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
			target.requires = "shovel" if task == "hit_rock" else "non_felling_axe"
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
			if retries < 8:
				var target := Navigation.destination(k, {"destination":"manager"}, {"ok":true, "mode":"none"})
				if target.ok:
					var cell: Vector2i = target.cell
					plan.destination_cell = [cell.x, cell.y]
					if bool(target.get("manager_in_cabin", false)):
						plan.erase("destination")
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
		var is_ph_dep: bool = InteriorSpecs.is_player_home_site(String(action.site))
		var dep_ok := false
		if not interrupts(k) and k.is_interior_active() and k._interior_stage.site_id == action.site and k._interior_stage.room_id == "main":
			if is_ph_dep:
				dep_ok = bool((k.exit_interior_for_clover() if k.has_method("exit_interior_for_clover") else k.indoor_world.exit_home_for(k, "clover", false)).get("ok", false))
			elif _stage_follows_clover(k):
				dep_ok = bool(k.exit_interior().get("ok", false))
		if not dep_ok:
			_end_plan("failed", "exit_blocked")
		elif not _launch(k, action.depart):
			_end_plan("failed", "unreachable")
		return
	if action.has("browse"):
		indoors = false
		var is_ph_br: bool = InteriorSpecs.is_player_home_site(String(action.site))
		var br_ok := false
		if not interrupts(k) and k.is_interior_active() and k._interior_stage.site_id == action.site:
			if is_ph_br and k.get("indoor_world") != null:
				br_ok = bool(k.indoor_world.switch_room_for(k, "clover", action.room, action.entry).get("ok", false))
			elif _stage_follows_clover(k):
				br_ok = bool(k.switch_interior_room(action.room, action.entry).get("ok", false))
		if br_ok:
			if _clover_can_walk_on_stage(k):
				_browse(k, action.browse)
			else:
				_perform_offstage_home_option(k, action.browse)
		else:
			_end_plan("failed", "door_blocked")
			leave_home = true
		return
	if action.has("micro_excursion"):
		if (_active_local_excursion or local(k)) and not interrupts(k) and not _clover_physically_indoors(k):
			_begin_outdoor_micro_excursion_at(k, action.micro_excursion as Dictionary)
		else:
			_finish_activity(k, true)
		return
	if action.has("spot_vignette"):
		indoors = false
		if _continuing(k) and not interrupts(k) and _clover_on_active_stage(k) and InteriorSpecs.is_player_home_site(String(k.interior_stage.site_id)):
			_begin_spot_vignette_at(k, action.spot_vignette as Dictionary)
		else:
			_finish_activity(k, true)
		return
	if action.has("inside"):
		indoors = false
		if _continuing(k) and not interrupts(k) and _clover_on_active_stage(k):
			_at_furniture(k, action.inside)
		else:
			_finish_activity(k, true)
		return
	if action.has("bedroom") or action.has("bed"):
		walking_to_bed = false
		if not interrupts(k) and _continuing(k) and _clover_on_active_stage(k) and InteriorSpecs.is_player_home_site(String(k.interior_stage.site_id)):
			if action.has("bedroom"):
				var sw_bed_res: Dictionary = (
					k.indoor_world.switch_room_for(k, "clover", action.bedroom, action.entry)
					if k.get("indoor_world") != null
					else k.switch_interior_room(action.bedroom, action.entry)
				)
				if bool(sw_bed_res.get("ok", false)):
					if _clover_can_walk_on_stage(k):
						_find_bed(k, action.rest)
					else:
						_find_bed_offstage(k, action.rest)
				else:
					_active_local_rest = false
					leave_home = true
			else:
				_active_local_rest = false
				if not request_rest(k, action.rest, true, action.bed).ok:
					leave_home = true
		else:
			_active_local_rest = false
		return
	var intr_fin: bool = interrupts(k) or _clover_physically_indoors(k) or k.fishing.cast_state != "idle" or k.villagers.life.mode != "awake"
	if intr_fin or not _continuing(k):
		_end_plan("interrupted")
		_active_local_excursion = false
		_active_local_rest = false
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
		if action.get("dock_step") == "aisle":
			if not _visit_home(k, {"rest": action.rest, "dock_step": "return"}):
				_active_local_rest = false
				request_rest(k, action.rest, true)
		else:
			var target_hid_r := _clover_home_id(k)
			var enter_r: Dictionary = (
				k.indoor_world.enter_home_for(k, "clover", target_hid_r, "main", "front", false)
				if k.get("indoor_world") != null
				else k.enter_player_home("main", target_hid_r)
			)
			if bool(enter_r.get("ok", false)):
				if _clover_can_walk_on_stage(k):
					_find_bed(k, action.rest)
				else:
					_find_bed_offstage(k, action.rest)
			else:
				_active_local_rest = false
				request_rest(k, action.rest, true)
		return
	if action.has("pause"):
		if action.has("stroll_context"):
			_stroll_context = String(action["stroll_context"])
			_stroll_focus = action.get("stroll_focus", Vector3.INF) as Vector3
		if action.has("bench_seat") and (_active_local_excursion or local(k)):
			var live_bseat: Dictionary = _resolve_live_hero_bench_seat(k, action, action["bench_seat"] as Dictionary)
			if not live_bseat.is_empty():
				k._take_seat(live_bseat, false)
				var hr_b := int(k.clock.get_datetime().get("hour", 14))
				micro_prop = "tea_cup" if (hr_b >= 16 or hr_b < 9) else "coffee_cup"
		_pause(k, action.pause)
		if not micro_prop.is_empty():
			k._sync_player_handheld_prop()
		if _stroll_context == "campfire" and _stroll_focus.is_finite():
			k.player_actor.play_tool_action("warm_hands", _stroll_focus)
		elif _stroll_context == "flower" and _stroll_focus.is_finite():
			k.player_actor.play_tool_action("interact_touch", _stroll_focus)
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
		if automatic and (bool(p.get("locked", false)) or bool(p.meta.get("locked", false))):
			return {"ok": false, "reason": "locked"}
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
		if automatic and (bool(p.get("locked", false)) or bool(p.meta.get("locked", false))):
			return {"ok": false, "reason": "locked"}
		if automatic and not House.can_auto_harvest_crop(k, p):
			return {"ok": false, "reason": "not_auto_harvestable"}
		var crop: Dictionary = k.farming.harvest_crop_at(cell, k.tile_map, k.pockets, k.nook_miles, false, k.is_currently_raining())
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
		# Strip transient freshness metadata (fresh_u / fresh_state) so normal harvested produce stays sellable!
		var reserve := House.reserve(k, id)
		var plain := 0
		for item in k.pockets.slots:
			var item_meta: Dictionary = item.get("meta", {}) if item.get("meta") is Dictionary else {}
			if item.get("id") == id and FoodEcology.strip_freshness_meta(item_meta).is_empty() and item.get("variant", "") == "":
				plain += int(item.qty)
		for i in k.pockets.capacity:
			var item: Dictionary = k.pockets.get_slot(i)
			var item_meta: Dictionary = item.get("meta", {}) if item.get("meta") is Dictionary else {}
			if i == k.pockets.equipped_slot or item.get("id") != id or not FoodEcology.strip_freshness_meta(item_meta).is_empty() or item.get("variant", "") != "":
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
		k._play_world_foley("wood_tap", -1.0, pos, -3.5)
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


func fishing_spots(k: Node, include_shadow := false) -> Array:
	var out := []
	var here: Vector2i = k.get_player_cell()
	for fish in k.fishing.active_shadows.values():
		var water: Vector2i = TileMapData.world_to_cell(fish.world_pos.x, fish.world_pos.z)
		for dir in [Vector2i.DOWN, Vector2i.UP, Vector2i.LEFT, Vector2i.RIGHT]:
			for step in range(1, 4):
				var land: Vector2i = water + dir * step
				if k.tile_nav.is_walkable(land.x, land.y):
					var spot := {"x": water.x, "z": water.y, "stand_x": land.x, "stand_z": land.y,
						"rank": here.distance_squared_to(land)}
					if include_shadow:
						spot.watch_uid = fish.uid
					out.append(spot)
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
	var prev_eq: int = k.pockets.equipped_slot
	var rod: int = k._find_tool_slot_by_kind("rod")
	if rod < 0 or not k.pockets.equip_slot(rod):
		return {"ok": false, "reason": "need_rod"}
	var dt: Dictionary = k.clock.get_datetime()
	var result: Dictionary = k.fishing.cast_rod(here, dir, k.tile_map, k.pockets, k.db, k.clock.hemisphere,
		dt.month, dt.hour, k.is_currently_raining(), k.session.world_seed, water)
	if not result.ok:
		if automatic and prev_eq != rod:
			k.pockets.equip_slot(prev_eq)
		return result
	if automatic and prev_eq != rod:
		_cast_restore_slot = prev_eq
		_cast_borrowed_rod = true
	else:
		_cast_borrowed_rod = false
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
	k._play_world_foley("water_plop", -1.0, k.fishing.cast_bobber_pos, -3.0)
	k.ui_root.refresh_all_views()


func record_fish(k: Node, fish: Dictionary) -> void:
	k.villagers.life.record(k, "fish", "钓到%s  %d 毫米" % [fish.name, fish.length_mm],
		{"item_id": fish.fish_id, "length_mm": fish.length_mm, "kept": fish.kept_in_pocket})
	k.villagers.life.effort(4)


func _end_cast(k: Node) -> void:
	angling = false
	idle = 0
	k.player_actor.clear_activity_posture()
	if _cast_borrowed_rod:
		var restore_s := _cast_restore_slot
		_cast_borrowed_rod = false
		if k != null and k.session != null and not k.session.read_only and not k.session.commit_unknown_locked:
			k.session.commit_op("system", "stow_borrowed_rod", func() -> Dictionary:
				k.pockets.equip_slot(restore_s)
				return {"ok": true}
			, "", {}, true)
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
	var restore_on_reel := _cast_borrowed_rod
	var restore_slot_reel := _cast_restore_slot
	var result: Dictionary = k.session.commit_op("clover", "daily_fish", func() -> Dictionary:
		var fish: Dictionary = k.fishing.reel_in(k.pockets, k.db, k.critterpedia, k.nook_miles, k.clock.get_date_key_string(), k.session.world_seed)
		if restore_on_reel:
			k.pockets.equip_slot(restore_slot_reel)
		if fish.ok:
			record_fish(k, fish)
		return fish
	)
	if restore_on_reel and result.ok:
		_cast_borrowed_rod = false
	_end_cast(k)
	if not plan.is_empty():
		if result.ok:
			plan.catch = {"id": result.fish_id, "name": result.name, "length_mm": result.length_mm}
			_end_plan("done")
		else:
			_end_plan("failed", result.get("reason", "reel_failed"))
	if result.ok:
		var land_pos: Vector3 = k.fishing.decode_vec3(result.get("catch_pos", null), k.player_actor.current_anchor_pos)
		k.player_actor.set_fishing_motion_phase("landed", land_pos)
		k.player_actor.trigger_greet_hop()
		if k.world_props != null:
			k.world_props.sync_living_critters_and_sky(k.fishing, k.bugs, null, k.player_actor)
		k.ui_root.refresh_all_views()


# =============================================================================
# Nintendo-Style Offline Micro-Theatre (Zero routine.rng or journal side effects)
# =============================================================================

func _rng_micro(k: Node) -> RandomNumberGenerator:
	if _micro_rng == null:
		_micro_rng = RandomNumberGenerator.new()
		var sd := int(k.session.world_seed) if (k != null and k.session != null) else 20260404
		var ts := int(k.clock.get_effective_utc_sec()) if (k != null and k.clock != null) else 1
		_micro_rng.seed = int((sd * 1103515245 + ts * 12345 + 0x5A17) & 0x7FFFFFFF)
	return _micro_rng


func _clear_micro_runtime(k: Node) -> void:
	micro_prop = ""
	_vignette_kind = ""
	_vignette_item_id = ""
	_vignette_focus = Vector3.INF
	_stroll_context = ""
	_stroll_focus = Vector3.INF
	_watch_uid = ""
	_shop_resume_rem = 0.0
	_pending_wave_rem = 0.0
	_pending_rps_rem = 0.0
	_cam_watch_s = 0.0
	if k != null and k.player_actor != null:
		k.player_actor.clear_curiosity_gaze()


func _refresh_rest_dream_bubble(k: Node) -> void:
	if _clover_is_stay_behind(k):
		return
	var on_bed: bool = k.villagers.life.mode != "awake" and k._indoor_seated and k.villagers.life.home_rest
	k.player_actor.set_meta("resting_on_bed", on_bed)
	k.player_actor.set_activity_posture("napping")
	_dream_seq += 1
	if local(k) and (_dream_seq % 2 == 1):
		var temp := Quirks.resolve_temperament(k.villagers, "clover")
		var has_rod: bool = int(k._find_tool_slot_by_kind("rod")) >= 0
		var dream_em := Quirks.pick_sleep_dream_wish(temp, bool(k.is_currently_raining()), has_rod, _dream_seq / 2)
		k.player_actor.show_pixel_bubble(dream_em, "", 7.8)
		rest_bubble = 8.2
	else:
		k.player_actor.show_pixel_bubble("sleep", "", 8.6)
		rest_bubble = 8.8


static func is_camera_watching_closely(k: Node, actor_pos: Vector3, radius_m: float = 2.65) -> bool:
	if k == null or k.camera_rig == null:
		return false
	var cr = k.camera_rig
	var step_now: int = int(cr.pixel_scale_step)
	var zoomed_close := false
	if bool(cr.indoor_mode):
		var min_in: int = int(cr._min_pixel_scale()) if cr.has_method("_min_pixel_scale") else 2
		zoomed_close = step_now >= mini(8, min_in + 1) or step_now >= 5
	else:
		zoomed_close = step_now >= 4
	if not zoomed_close:
		return false
	var z_off: float = 0.15 if bool(cr.indoor_mode) else float((cr.follow_offset as Vector3).z)
	var focus_xz := Vector2(float(cr.locked_target_pos.x), float(cr.locked_target_pos.z) - z_off)
	return focus_xz.distance_to(Vector2(actor_pos.x, actor_pos.z)) <= radius_m


func trigger_fourth_wall_reaction(k: Node) -> bool:
	if k == null or k.player_actor == null or not local(k) or blocked(k) or angling or walking or k.villagers.life.mode != "awake":
		return false
	_cam_react_cd = 38.0
	_cam_watch_s = 0.0
	var actor: ValleyResidentActor = k.player_actor
	actor.clear_curiosity_gaze()
	if not actor.is_seated_or_seating():
		var cy := deg_to_rad(actor.cam_yaw_deg)
		actor.face_towards_world_pos(actor.current_anchor_pos + Vector3(sin(cy), 0.0, cos(cy)) * 2.2, 4.2)
	var temp := Quirks.resolve_temperament(k.villagers, "clover")
	var react := Quirks.fourth_wall_reaction_for(temp, _rng_micro(k).randf())
	actor.play_tool_action(String(react.get("action", "fourth_wall_wave")))
	actor.show_pixel_bubble(String(react.get("emote", "happy")), "", 2.6)
	return true


func _tick_fourth_wall_and_duo_timers(k: Node, delta: float) -> void:
	if _cam_react_cd > 0.0:
		_cam_react_cd = maxf(0.0, _cam_react_cd - delta)
	if _pending_rps_rem > 0.0:
		_pending_rps_rem -= delta
		if _pending_rps_rem <= 0.0 and local(k) and not blocked(k) and not walking and not angling and k.player_actor != null:
			if _pending_rps_won:
				k.player_actor.play_tool_action("rps_win")
				k.player_actor.show_pixel_bubble("happy", "", 2.3)
			else:
				k.player_actor.play_tool_action("rps_lose")
				k.player_actor.show_pixel_bubble("sweat", "", 2.3)
	if delta >= 0.5 or k == null or k.player_actor == null or not local(k) or blocked(k) or walking or angling or k.player_controller.is_moving():
		_cam_watch_s = 0.0
		return
	if _cam_react_cd <= 0.0 and not k.player_actor.is_tool_action_active() and is_camera_watching_closely(k, k.player_actor.current_anchor_pos):
		_cam_watch_s += delta
		if _cam_watch_s >= 2.5:
			trigger_fourth_wall_reaction(k)
	else:
		_cam_watch_s = maxf(0.0, _cam_watch_s - delta * 1.5)


func notify_partner_duo_game(k: Node, game_kind: String, partner_pos: Vector3, clover_wins: bool = true) -> bool:
	if k == null or k.player_actor == null or not local(k) or blocked(k) or angling or walking or k.villagers.life.mode != "awake":
		return false
	if is_co_focus_serene(k) and game_kind in ["rps", "sync_dance"]:
		return false
	if k.player_actor.is_seated_or_seating() or k.player_controller.is_moving() or not activity.is_empty():
		return false
	var actor: ValleyResidentActor = k.player_actor
	actor.clear_curiosity_gaze()
	if game_kind == "rps":
		actor.face_towards_world_pos(partner_pos, 4.0)
		actor.play_tool_action("rps_throw", partner_pos)
		actor.show_pixel_bubble("think", "", 1.15)
		_pending_rps_rem = 1.16
		_pending_rps_won = clover_wins
		_idle_act_cd = maxf(_idle_act_cd, 10.0)
		return true
	if game_kind == "sync_dance":
		var cy := deg_to_rad(actor.cam_yaw_deg)
		actor.face_towards_world_pos(actor.current_anchor_pos + Vector3(sin(cy), 0.0, cos(cy)) * 2.2, 4.0)
		actor.play_tool_action("sync_happy_dance")
		actor.show_pixel_bubble("music", "", 2.4)
		_idle_act_cd = maxf(_idle_act_cd, 10.0)
		return true
	return false


func notify_partner_wave(k: Node, partner_pos: Vector3) -> void:
	if k == null or not local(k) or blocked(k) or angling or k.villagers.life.mode != "awake":
		return
	_pending_wave_rem = 0.34
	_pending_wave_pos = partner_pos


func _process_pending_partner_wave(k: Node, delta: float) -> void:
	if _pending_wave_rem <= 0.0:
		return
	_pending_wave_rem -= delta
	if _pending_wave_rem > 0.0:
		return
	if not local(k) or blocked(k) or angling or k.player_actor == null:
		return
	k.player_actor.look_at_curiosity(_pending_wave_pos + Vector3(0.0, 0.95, 0.0), 2.8, true)
	if not k.player_actor.is_seated_or_seating() and not walking and not k.player_controller.is_moving():
		k.player_actor.face_towards_world_pos(_pending_wave_pos, 4.2)
		k.player_actor.trigger_greet_hop()
	var reply_icons: Array[String] = ["happy", "heart", "music", "sparkle"]
	var r := _rng_micro(k)
	k.player_actor.show_pixel_bubble(reply_icons[r.randi_range(0, reply_icons.size() - 1)], "", 2.4)


func _tick_active_micro_theatre(k: Node, delta: float) -> void:
	_process_pending_partner_wave(k, delta)
	_tick_fourth_wall_and_duo_timers(k, delta)
	if k.player_actor == null or k.player_actor.is_tool_action_active():
		return
	var r := _rng_micro(k)
	if activity == "shop" and delta < 0.5 and k.is_interior_active() and k.interior_stage.site_id == Cabin.SITE:
		_shop_hop_cd -= delta
		if _shop_hop_cd <= 0.0 and remaining > 16.0:
			_shop_hop_cd = r.randf_range(18.0, 26.0)
			var displays: Array = k.interior_stage.get_room_items().filter(func(it): return String(it.get("uid", "")) != "counter" and not bool(it.get("decor", false)))
			if displays.size() >= 2:
				var start_i := r.randi_range(0, displays.size() - 1)
				for off in displays.size():
					var cand: Dictionary = displays[(start_i + off) % displays.size()]
					var e: Dictionary = k.interior_stage.get_furniture_entry(String(cand.get("uid", "")))
					if e.has("world_pos") and k.player_actor.current_anchor_pos.distance_to(e.world_pos as Vector3) > 1.35:
						_shop_resume_rem = remaining
						activity = ""
						if _walk_furniture(k, {"kind": "shop", "uid": String(cand.get("uid", ""))}):
							return
						activity = "shop"
						_shop_resume_rem = 0.0
	_micro_cd -= delta
	if _micro_cd > 0.0:
		return
	var serene_focus := is_co_focus_serene(k)
	var focus_style := get_co_focus_style(k) if serene_focus else {}
	var hour: int = int(k.clock.get_datetime().get("hour", 12))
	match activity:
		"read":
			_micro_cd = r.randf_range(14.0, 22.0) if serene_focus else r.randf_range(6.8, 12.2)
			var roll := r.randf()
			if roll < 0.56:
				k.player_actor.play_tool_action("turn_page")
				if not serene_focus and r.randf() < 0.36:
					var b_icons: Array[String] = ["book", "question", "sparkle", "happy"]
					k.player_actor.show_pixel_bubble(b_icons[r.randi_range(0, b_icons.size() - 1)], "", 2.1)
			elif k._indoor_seated and roll < 0.86:
				k.player_actor.play_tool_action("swing_legs")
			else:
				var focus := _scan_curiosity_target(k)
				if focus.is_finite():
					k.player_actor.look_at_curiosity(focus, 2.8, false)
		"sit":
			_micro_cd = r.randf_range(14.0, 22.0) if serene_focus else r.randf_range(6.5, 11.8)
			var roll_s := r.randf()
			if not micro_prop.is_empty() and roll_s < 0.44:
				k.player_actor.play_tool_action("sip_drink")
				if not serene_focus and r.randf() < 0.35:
					k.player_actor.show_pixel_bubble("coffee", "", 2.1)
			elif roll_s < 0.76:
				k.player_actor.play_tool_action("swing_legs")
			elif (hour >= 15 or hour < 7 or k.villagers.life.energy < 58.0) and roll_s < 0.92:
				k.player_actor.play_tool_action("doze_nod")
				k.player_actor.show_pixel_bubble("sleep", "", 1.9)
			else:
				var s_focus := _scan_curiosity_target(k)
				if s_focus.is_finite():
					k.player_actor.look_at_curiosity(s_focus, 3.0, true)
		"vignette":
			_micro_cd = r.randf_range(14.0, 22.0) if serene_focus else r.randf_range(4.6, 7.2)
			if serene_focus and _vignette_kind == "rug_roll":
				k.player_actor.play_tool_action(String(focus_style.get("action", "sip_drink")))
			else:
				_replay_vignette_beat(k)
		"view":
			_micro_cd = r.randf_range(14.0, 22.0) if serene_focus else r.randf_range(6.4, 11.5)
			var v_focus := _scan_curiosity_target(k)
			if v_focus.is_finite():
				k.player_actor.look_at_curiosity(v_focus, 3.4, false)
			if k.is_currently_raining():
				k.player_actor.play_tool_action("sky_gaze_wish")
				if not serene_focus and r.randf() < 0.42:
					k.player_actor.show_pixel_bubble("leaf", "", 2.4)
			elif hour >= 19 or hour < 5:
				k.player_actor.play_tool_action("sky_gaze_wish")
				if not serene_focus and r.randf() < 0.48:
					k.player_actor.show_pixel_bubble("star", "", 2.6)
			elif r.randf() < 0.62:
				k.player_actor.play_tool_action("hum_sway")
			else:
				k.player_actor.play_tool_action("stretch_yawn")
		"stroll", "micro_stroll":
			_micro_cd = r.randf_range(14.0, 22.0) if serene_focus else (r.randf_range(5.2, 9.4) if activity == "micro_stroll" else r.randf_range(5.8, 10.2))
			if activity == "micro_stroll" and not _refresh_excursion_focus(k):
				_finish_activity(k)
				return
			if activity == "micro_stroll" and _stroll_context in ["workbench", "bulletin", "music", "bug_watch", "fish_watch", "partner_visit", "tree"]:
				_replay_outdoor_micro_excursion_beat(k, r)
				return
			if k._outdoor_seated:
				var mate_p := _find_adjacent_bench_partner_pos(k)
				if mate_p.is_finite() and r.randf() < 0.55:
					k.player_actor.look_at_curiosity(mate_p + Vector3(0.0, 0.95, 0.0), 2.8, true)
					if not serene_focus:
						var duet_em: Array[String] = ["heart", "music", "coffee", "happy"]
						k.player_actor.show_pixel_bubble(duet_em[r.randi_range(0, duet_em.size() - 1)], "", 2.3)
				if not micro_prop.is_empty() and r.randf() < 0.48:
					k.player_actor.play_tool_action("sip_drink")
				else:
					k.player_actor.play_tool_action("swing_legs")
			elif _stroll_context == "campfire" and _stroll_focus.is_finite():
				k.player_actor.play_tool_action("warm_hands", _stroll_focus)
				if not serene_focus and r.randf() < 0.40:
					k.player_actor.show_pixel_bubble("fire", "", 2.2)
			elif _stroll_context == "flower" and _stroll_focus.is_finite() and r.randf() < 0.55:
				k.player_actor.look_at_curiosity(_stroll_focus + Vector3(0.0, 0.25, 0.0), 2.8, true)
				k.player_actor.play_tool_action("interact_touch", _stroll_focus)
				if not serene_focus:
					k.player_actor.show_pixel_bubble("flower", "", 2.2)
			else:
				var st_focus := _scan_curiosity_target(k)
				if st_focus.is_finite():
					k.player_actor.look_at_curiosity(st_focus, 2.8, false)
				if k.is_currently_raining() or hour >= 19 or hour < 5:
					k.player_actor.play_tool_action("sky_gaze_wish")
				else:
					k.player_actor.play_tool_action("hum_sway")
		"shop":
			_micro_cd = r.randf_range(14.0, 22.0) if serene_focus else r.randf_range(6.2, 10.5)
			var sh_focus := _scan_curiosity_target(k)
			if sh_focus.is_finite():
				k.player_actor.look_at_curiosity(sh_focus, 2.8, true)
			if r.randf() < 0.5:
				k.player_actor.play_tool_action("hum_sway")
			elif not serene_focus:
				k.player_actor.show_pixel_bubble("happy" if r.randf() < 0.5 else "sparkle", "", 2.0)


func _tick_idle_micro_life(k: Node, delta: float, inside: bool) -> void:
	_process_pending_partner_wave(k, delta)
	_tick_fourth_wall_and_duo_timers(k, delta)
	if delta >= 0.5 or k.player_actor == null or blocked(k) or angling:
		return
	if inside and not _clover_on_active_stage(k):
		return
	var r := _rng_micro(k)
	var serene_focus := is_co_focus_serene(k)
	if serene_focus:
		_co_focus_settle_cd -= delta
		if _co_focus_settle_cd <= 0.0:
			_co_focus_settle_cd = r.randf_range(16.0, 24.0)
			if _try_start_co_focus_vignette(k, inside):
				return
		_micro_cd = maxf(_micro_cd, 14.0)
		if not k.player_actor.is_tool_action_active() and not k.player_actor.is_seated_or_seating():
			_idle_act_cd -= delta
			if _idle_act_cd <= 0.0:
				_idle_act_cd = r.randf_range(14.0, 22.0)
				var cf_st := get_co_focus_style(k)
				_co_focus_active_style = cf_st
				var cf_prop := String(cf_st.get("prop", "tea_cup"))
				if not cf_prop.is_empty() and micro_prop != cf_prop:
					micro_prop = cf_prop
					k._sync_player_handheld_prop()
				var cf_act := String(cf_st.get("action", "hum_sway"))
				if cf_act in ["sync_happy_dance", "floor_roll"]:
					cf_act = "hum_sway"
				k.player_actor.play_tool_action(cf_act)
		return
	_gaze_cd -= delta
	if _gaze_cd <= 0.0:
		_gaze_cd = r.randf_range(3.4, 6.2)
		var focus := _scan_curiosity_target(k)
		if focus.is_finite():
			var near_partner := _is_partner_near_pos(k, focus, 0.9)
			k.player_actor.look_at_curiosity(focus, r.randf_range(2.2, 3.6), near_partner)
	if inside and _clover_can_walk_on_stage(k) and InteriorSpecs.is_player_home_site(String(k.interior_stage.site_id)) and not resume_after_rest:
		_indoor_roam_cd -= delta
		if _indoor_roam_cd <= 0.0:
			_indoor_roam_cd = r.randf_range(18.0, 28.0)
			if _can_roam(k, true) and _try_start_room_vignette(k, false):
				return
	elif not inside and not k.player_actor.is_seated_or_seating():
		_outdoor_roam_cd -= delta
		if _outdoor_roam_cd <= 0.0:
			_outdoor_roam_cd = r.randf_range(24.0, 38.0)
			if _can_roam(k, false) and _try_start_outdoor_micro_excursion(k):
				return
	_idle_wish_cd -= delta
	if _idle_wish_cd <= 0.0:
		_idle_wish_cd = r.randf_range(27.0, 38.0)
		var hr_w := int(k.clock.get_datetime().get("hour", 12))
		var w_pool: Array[String] = ["wish:flower", "wish:seat", "wish:soup", "wish:star"]
		if k.is_currently_raining():
			w_pool = ["wish:soup", "wish:fire", "wish:lamp", "wish:seat"]
		elif hr_w >= 18 or hr_w < 6:
			w_pool = ["wish:star", "wish:lamp", "wish:fire", "wish:soup"]
		elif k._find_tool_slot_by_kind("rod") >= 0:
			w_pool = ["wish:fish", "wish:flower", "wish:soup", "wish:star"]
		k.player_actor.show_pixel_bubble(w_pool[r.randi_range(0, w_pool.size() - 1)], "", 4.4)
	if k.player_actor.is_tool_action_active() or k.player_actor.is_seated_or_seating():
		return
	_idle_act_cd -= delta
	if _idle_act_cd <= 0.0:
		_idle_act_cd = r.randf_range(14.5, 23.5)
		var fire_p := _nearest_outdoor_campfire_pos(k, 3.8)
		var hr_i := int(k.clock.get_datetime().get("hour", 12))
		var chilly_or_wet: bool = bool(k.is_currently_raining()) or hr_i >= 21 or hr_i < 6
		var temp_i := Quirks.resolve_temperament(k.villagers, "clover")
		if not inside and fire_p.is_finite():
			k.player_actor.play_tool_action("warm_hands", fire_p)
		elif chilly_or_wet and r.randf() < 0.22:
			k.player_actor.play_tool_action("cute_sneeze_hiccup")
			k.player_actor.show_pixel_bubble("sweat", "", 2.1)
		elif not inside and (k.is_currently_raining() or hr_i >= 19 or hr_i < 5) and r.randf() < 0.58:
			k.player_actor.play_tool_action("sky_gaze_wish")
		else:
			var qk := Quirks.pick_signature_idle_quirk(temp_i, false, r.randf())
			k.player_actor.play_tool_action(String(qk.get("action", "hum_sway")))
			var q_em := String(qk.get("emote", ""))
			if not q_em.is_empty():
				k.player_actor.show_pixel_bubble(q_em, "", 2.2)


func _scan_curiosity_target(k: Node) -> Vector3:
	if k == null or k.player_actor == null:
		return Vector3.INF
	var origin: Vector3 = k.player_actor.current_anchor_pos
	var stg_sc: Variant = k.get("_interior_stage")
	if _clover_on_active_stage(k) and stg_sc != null:
		var near_npcs: Array[Dictionary] = stg_sc.get_nearby_indoor_npcs(origin, 4.5)
		if not near_npcs.is_empty():
			return (near_npcs[0]["pos"] as Vector3) + Vector3(0.0, 0.95, 0.0)
		var best_in := Vector3.INF
		var best_in_d := 5.2 * 5.2
		for item_v in stg_sc.get_room_items():
			var it: Dictionary = item_v as Dictionary
			var iid := String(it.get("id", ""))
			var uid := String(it.get("uid", ""))
			var interesting: bool = bool(k.db.item_has_tag(iid, "hearth")) or bool(k.db.item_has_tag(iid, "music")) or bool(k.db.item_has_tag(iid, "critter")) or bool(k.db.item_has_tag(iid, "fish")) or bool(k.db.item_has_tag(iid, "bug"))
			if not interesting:
				continue
			var ent: Dictionary = stg_sc.get_furniture_entry(uid)
			if not ent.has("world_pos"):
				continue
			var wp: Vector3 = ent.world_pos as Vector3
			var d2 := origin.distance_squared_to(wp)
			if d2 < best_in_d:
				best_in_d = d2
				best_in = wp + Vector3(0.0, 0.65, 0.0)
		return best_in
	# Outdoor curiosity priority: nearby partner -> fluttering bug -> swimming fish -> lit campfire
	if k.world_props != null:
		var mgr: ValleyResidentActor = k.world_props.get_npc_actor(Living.MANAGER)
		if mgr != null and is_instance_valid(mgr) and mgr.visible:
			var dm: float = origin.distance_to(mgr.current_anchor_pos)
			if dm <= 5.2:
				return mgr.current_anchor_pos + Vector3(0.0, 0.95, 0.0)
	if k.bugs != null and k.bugs.get("active_bugs") is Dictionary:
		var abugs: Dictionary = k.bugs.get("active_bugs") as Dictionary
		var best_b := Vector3.INF
		var best_bd := 6.0 * 6.0
		for bv in abugs.values():
			if bv is Dictionary and (bv as Dictionary).has("world_pos"):
				var bp: Vector3 = (bv as Dictionary)["world_pos"] as Vector3
				var d2b := origin.distance_squared_to(bp)
				if d2b < best_bd:
					best_bd = d2b
					best_b = bp + Vector3(0.0, 0.35, 0.0)
		if best_b.is_finite():
			return best_b
	if k.fishing != null:
		var best_f := Vector3.INF
		var best_fd := 7.2 * 7.2
		for fv in k.fishing.active_shadows.values():
			if fv is Dictionary and (fv as Dictionary).has("world_pos"):
				var fp: Vector3 = (fv as Dictionary)["world_pos"] as Vector3
				var d2f := origin.distance_squared_to(fp)
				if d2f < best_fd:
					best_fd = d2f
					best_f = fp
		if best_f.is_finite():
			return best_f
	var cfire := _nearest_outdoor_campfire_pos(k, 5.4)
	if cfire.is_finite():
		return cfire + Vector3(0.0, 0.45, 0.0)
	return Vector3.INF


func _is_partner_near_pos(k: Node, pos: Vector3, tol: float) -> bool:
	var stg_pn: Variant = k.get("_interior_stage")
	if _clover_on_active_stage(k) and stg_pn != null:
		return not stg_pn.get_nearby_indoor_npcs(pos, tol).is_empty()
	if k.world_props != null:
		var mgr: ValleyResidentActor = k.world_props.get_npc_actor(Living.MANAGER)
		if mgr != null and is_instance_valid(mgr) and mgr.visible:
			return Vector2(mgr.current_anchor_pos.x - pos.x, mgr.current_anchor_pos.z - pos.z).length() <= tol
	return false


func _nearest_outdoor_campfire_pos(k: Node, max_dist: float) -> Vector3:
	if k == null or k.player_actor == null:
		return Vector3.INF
	var origin: Vector3 = k.player_actor.current_anchor_pos
	var best := Vector3.INF
	var best_d := max_dist
	if k.world_props != null:
		for fn_v in k.world_props._campfire_nodes:
			var fn := fn_v as Node3D
			if fn == null or not is_instance_valid(fn) or not fn.is_inside_tree():
				continue
			var d := Vector2(fn.global_position.x - origin.x, fn.global_position.z - origin.z).length()
			if d < best_d:
				best_d = d
				best = fn.global_position
	if k.tile_map != null:
		var off_lights: Dictionary = k.get("_outdoor_light_off_pids") as Dictionary if k.get("_outdoor_light_off_pids") is Dictionary else {}
		for pv in k.tile_map.placements.values():
			var pd := pv as Dictionary
			if String(pd.get("item_id", "")) != "furn_campfire" or off_lights.has(String(pd.get("id", ""))):
				continue
			var fw: Vector3 = k.tile_map.cell_center_world(int(pd.get("cx", 0)), int(pd.get("cz", 0)))
			var df := Vector2(fw.x - origin.x, fw.z - origin.z).length()
			if df < best_d:
				best_d = df
				best = fw
	return best


func _find_adjacent_bench_partner_pos(k: Node) -> Vector3:
	if k == null or k.player_actor == null or k.world_props == null:
		return Vector3.INF
	var sock: String = String(k.player_actor.occupied_socket_uid)
	if sock.is_empty() or sock.find(":") < 0:
		return Vector3.INF
	var bench_pid := sock.split(":")[0]
	var mgr: ValleyResidentActor = k.world_props.get_npc_actor(Living.MANAGER)
	if mgr != null and is_instance_valid(mgr) and mgr.visible and mgr.is_seated_or_seating():
		if mgr.occupied_socket_uid.begins_with(bench_pid + ":"):
			return mgr.current_anchor_pos
	return Vector3.INF


func _pick_scenic_stroll_destination(k: Node) -> Dictionary:
	if k == null or k.tile_map == null or k.tile_nav == null or k.player_actor == null:
		return {}
	var r := _rng_micro(k)
	var origin: Vector3 = k.player_actor.current_anchor_pos
	# 1. Co-sitting magnet: if partner is sitting on a 2-seat bench nearby with an open cushion, join her!
	if k.autonomy != null and k.world_props != null:
		var co_pick: Dictionary = k.autonomy.find_free_outdoor_bench_for_hero(origin, k.tile_map, k.tile_nav, k.db, k.world_props, true)
		if not co_pick.is_empty() and r.randf() < 0.80:
			return {"stand": co_pick["stand_pos"], "face": (co_pick["seat"] as Dictionary).get("origin", co_pick["stand_pos"]), "bench_seat": co_pick["seat"], "context": "bench_duet"}
	# 2. Evening / chilly plaza campfire hand-warming stroll
	var hr_st := int(k.clock.get_datetime().get("hour", 14))
	if not k.is_currently_raining() and (hr_st >= 17 or hr_st < 7) and r.randf() < 0.55:
		var fire_w := _nearest_outdoor_campfire_pos(k, 22.0)
		if fire_w.is_finite():
			var fc := TileMapData.world_to_cell(fire_w.x, fire_w.z)
			for off in [Vector2i(0, 2), Vector2i(-2, 0), Vector2i(2, 0), Vector2i(-1, 2), Vector2i(1, 2)]:
				var sc: Vector2i = fc + off
				if k.tile_nav.is_walkable(sc.x, sc.y):
					var sw: Vector3 = k.tile_map.cell_center_world(sc.x, sc.y)
					if bool(k.tile_nav.find_path_world(origin, sw, false, false).get("ok", false)):
						return {"stand": sw, "face": fire_w, "context": "campfire"}
	# 3. Solo plaza / garden bench breather on dry days
	if not k.is_currently_raining() and k.autonomy != null and k.world_props != null and r.randf() < 0.38:
		var solo_b: Dictionary = k.autonomy.find_free_outdoor_bench_for_hero(origin, k.tile_map, k.tile_nav, k.db, k.world_props, false)
		if not solo_b.is_empty():
			return {"stand": solo_b["stand_pos"], "face": (solo_b["seat"] as Dictionary).get("origin", solo_b["stand_pos"]), "bench_seat": solo_b["seat"], "context": "bench"}
	# 4. Blooming flower appreciation pause
	var here_c: Vector2i = k.get_player_cell()
	var flowers: Array[Dictionary] = []
	for pv in k.tile_map.placements.values():
		var pd := pv as Dictionary
		if String(pd.get("kind", "")) != "flower":
			continue
		var fc2 := Vector2i(int(pd.get("cx", 0)), int(pd.get("cz", 0)))
		if here_c.distance_squared_to(fc2) > 16 * 16:
			continue
		for side in [Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP]:
			var adj: Vector2i = fc2 + side
			if k.tile_nav.is_walkable(adj.x, adj.y) and k.tile_map.get_height(adj.x, adj.y) == k.tile_map.get_height(fc2.x, fc2.y):
				flowers.append({"stand": k.tile_map.cell_center_world(adj.x, adj.y), "face": k.tile_map.cell_center_world(fc2.x, fc2.y)})
				break
		if flowers.size() >= 6:
			break
	if not flowers.is_empty() and r.randf() < 0.45:
		var pick_f: Dictionary = flowers[r.randi_range(0, flowers.size() - 1)]
		if bool(k.tile_nav.find_path_world(origin, pick_f["stand"] as Vector3, false, false).get("ok", false)):
			return {"stand": pick_f["stand"], "face": pick_f["face"], "context": "flower"}
	return {}


static func classify_vignette_item(k: Node, iid: String, uid: String = "") -> String:
	if k == null or k.db == null or iid.is_empty():
		return ""
	var low := iid.to_lower()
	if bool(k._is_jukebox_item(iid)):
		return "jukebox"
	if bool(k.db.item_has_tag(iid, "music")) or low.find("piano") >= 0 or low.find("guitar") >= 0 or low.find("harp") >= 0 or low.find("cello") >= 0 or low.find("violin") >= 0 or low.find("drum") >= 0 or low.find("marimba") >= 0 or low.find("flute") >= 0:
		return "instrument"
	if low.find("easel") >= 0 or low.find("canvas") >= 0 or low.find("paint_set") >= 0:
		return "easel"
	if k.db.item_has_tag(iid, "vanity") or k.db.item_has_tag(iid, "mirror") or low.find("vanity") >= 0 or low.find("mirror") >= 0:
		return "mirror"
	if k.db.item_has_tag(iid, "hearth") or iid == "furn_campfire":
		var stg_h: Variant = k.get("_interior_stage")
		if uid.is_empty() or stg_h == null or not is_instance_valid(stg_h) or stg_h.is_furniture_hearth_lit(uid):
			return "hearth"
	if iid == "furn_diy_workbench" or k.db.item_has_tag(iid, "workbench"):
		return "workbench"
	if iid == "furn_bookshelf":
		return "bookshelf_browse"
	if k.db.item_has_tag(iid, "critter") or k.db.item_has_tag(iid, "fish") or k.db.item_has_tag(iid, "bug") or k.db.item_has_tag(iid, "sea") or k.db.item_has_tag(iid, "specimen_model"):
		return "critter"
	return ""


func _remember_pastime(kind: String) -> void:
	_recent_pastimes.push_front("bench" if kind == "bench_duet" else kind)
	if _recent_pastimes.size() > 2:
		_recent_pastimes.pop_back()


# Prefer new activities without enforcing a fixed rotation. Several insects or
# identical furniture pieces should not crowd out an entire room's other choices.
func _pick_pastime(k: Node, candidates: Array[Dictionary], key: String) -> Dictionary:
	var groups := {}
	for candidate in candidates:
		var kind := String(candidate[key])
		if kind == "bench_duet":
			kind = "bench"
		if not groups.has(kind):
			groups[kind] = {"weight": candidate.get("weight", 1), "options": []}
		groups[kind].options.append(candidate)
	if groups.size() > 1 and not _recent_pastimes.is_empty():
		groups.erase(_recent_pastimes[0])
	if _recent_pastimes.size() == 2 and groups.has(_recent_pastimes[1]):
		groups[_recent_pastimes[1]].weight *= 0.35
	var temperament := Quirks.resolve_temperament(k.villagers, "clover")
	var state: Variant = Quirks.settings(k.villagers, "clover")
	for kind in groups:
		if Quirks.enjoys(state, kind):
			groups[kind].weight *= 3
		elif Quirks.favors_pastime(temperament, kind):
			groups[kind].weight *= 2
	var r := _rng_micro(k)
	var group: Dictionary = Rng.pick_weighted(r, groups.values())
	return group.options[r.randi_range(0, group.options.size() - 1)]


func _try_start_room_vignette(k: Node, current_room_only: bool) -> bool:
	if k == null or not _clover_can_walk_on_stage(k) or not InteriorSpecs.is_player_home_site(String(k.interior_stage.site_id)):
		return false
	var cur_room: String = k.interior_stage.room_id
	var cands: Array[Dictionary] = []
	var rooms_to_check: Array[String] = [cur_room]
	var vig_home: Variant = k.get_active_stage_home() if k.has_method("get_active_stage_home") else k.home
	if not current_room_only and vig_home != null:
		for rid_v in vig_home.get_unlocked_rooms():
			var rs := String(rid_v)
			if not rooms_to_check.has(rs):
				rooms_to_check.append(rs)
	for rid in rooms_to_check:
		var r_items: Array = k.interior_stage.get_room_items() if rid == cur_room else ((vig_home.rooms.get(rid, {}) as Dictionary).get("items", []) as Array)
		for it_v in r_items:
			var it := it_v as Dictionary
			var iid := String(it.get("id", ""))
			var uid := String(it.get("uid", ""))
			var vkind := classify_vignette_item(k, iid, uid if rid == cur_room else "")
			if not vkind.is_empty():
				cands.append({"kind": "vignette", "uid": uid, "room": rid, "vignette_kind": vkind, "item_id": iid})
	var r := _rng_micro(k)
	# Tomodachi Life ("人森") spatial room vignettes in current room: rug/floor rolling, floor sitting & window peeking!
	for spot_opt in _collect_tomodachi_room_spots(k, r):
		cands.append(spot_opt)
	if cands.is_empty():
		return false
	var start_idx := cands.find(_pick_pastime(k, cands, "vignette_kind"))
	for off in cands.size():
		var opt: Dictionary = cands[(start_idx + off) % cands.size()]
		if String(opt.get("kind", "")) == "spot_vignette":
			if _walk_spot_vignette(k, opt):
				_vignette_done_this_visit = true
				return true
		elif String(opt["room"]) == cur_room:
			if _walk_furniture(k, opt):
				_vignette_done_this_visit = true
				return true
		else:
			_vignette_done_this_visit = true
			_browse(k, opt)
			if indoors or walking or not activity.is_empty():
				return true
	return false


func _collect_tomodachi_room_spots(k: Node, r: RandomNumberGenerator) -> Array[Dictionary]:
	var spots: Array[Dictionary] = []
	var stage: Variant = k.get("_interior_stage")
	if stage == null or not is_instance_valid(stage) or not stage.is_active or not InteriorSpecs.is_player_home_site(String(stage.site_id)) or stage.walk == null:
		return spots
	var cur_room: String = stage.room_id
	# 1. Rug or open living-room floor spot for carefree floor_roll (ゴロゴロ) / floor_sit_relax
	var floor_spot := Vector3.INF
	for it_v in stage.get_room_items():
		var it := it_v as Dictionary
		var iid := String(it.get("id", ""))
		var uid := String(it.get("uid", ""))
		var is_rug: bool = RoomLayout.get_item_place_layer(iid, k.db) == "rug" or (k.db != null and bool(k.db.item_has_tag(iid, "rug"))) or iid.to_lower().find("rug") >= 0
		if not is_rug:
			continue
		var ent: Dictionary = stage.get_furniture_entry(uid)
		if not ent.has("world_pos"):
			continue
		var rp := Vector3((ent.world_pos as Vector3).x, 0.0, (ent.world_pos as Vector3).z)
		if _has_floor_roll_clearance(stage, rp):
			floor_spot = rp
			break
	if not floor_spot.is_finite():
		for probe in [Vector3(0.0, 0.0, 0.35), Vector3(0.0, 0.0, -0.35), Vector3(-0.75, 0.0, 0.35), Vector3(0.75, 0.0, 0.35)]:
			if _has_floor_roll_clearance(stage, probe):
				floor_spot = probe
				break
	if floor_spot.is_finite():
		var v_fl := "rug_roll" if r.randf() < 0.62 else "floor_sit"
		spots.append({
			"kind": "spot_vignette",
			"room": cur_room,
			"vignette_kind": v_fl,
			"stand_pos": floor_spot,
			"face_pos": floor_spot + Vector3(0.0, 0.0, 1.8),
		})
	# 1b. Visiting Partner in living room -> walk up & interact warmly as host!
	if stage._indoor_npc_actors is Dictionary and (stage._indoor_npc_actors as Dictionary).has(Living.MANAGER):
		var g_npc: ValleyResidentActor = (stage._indoor_npc_actors as Dictionary).get(Living.MANAGER, null) as ValleyResidentActor
		if g_npc != null and is_instance_valid(g_npc) and g_npc.visible:
			var gp: Vector3 = g_npc.current_anchor_pos
			for goff in [Vector3(0.0, 0.0, 1.35), Vector3(1.25, 0.0, 0.35), Vector3(-1.25, 0.0, 0.35), Vector3(0.0, 0.0, -1.35)]:
				var gs_cand: Vector3 = stage.walk.clamp_to_nearest_walkable(gp + goff)
				var gd := Vector2(gs_cand.x - gp.x, gs_cand.z - gp.z).length()
				if gd >= 0.95 and gd <= 2.35:
					spots.append({
						"kind": "spot_vignette",
						"room": cur_room,
						"vignette_kind": "guest_chat",
						"stand_pos": gs_cand,
						"face_pos": gp,
						"focus_pos": gp,
					})
					break
	# 2. Open room window light-shaft spot for window_peek
	var win_recs: Variant = stage.get("_window_records")
	if win_recs is Array:
		for wr_v in (win_recs as Array):
			var wr := wr_v as Dictionary
			if bool(wr.get("closed", false)):
				continue
			var wp_w: Vector3 = wr.get("pos", Vector3.ZERO) as Vector3
			var wn_w: Vector3 = wr.get("normal", Vector3(0.0, 0.0, 1.0)) as Vector3
			var target_stand := Vector3(wp_w.x, 0.0, wp_w.z) + Vector3(wn_w.x, 0.0, wn_w.z) * 1.08
			var stand_cl: Vector3 = stage.walk.clamp_to_nearest_walkable(target_stand)
			if Vector2(stand_cl.x - wp_w.x, stand_cl.z - wp_w.z).length() <= 1.85:
				spots.append({
					"kind": "spot_vignette",
					"room": cur_room,
					"vignette_kind": "window_peek",
					"stand_pos": stand_cl,
					"face_pos": Vector3(wp_w.x, 0.0, wp_w.z),
					"focus_pos": wp_w,
				})
				break
	return spots


static func _has_floor_roll_clearance(stage: Variant, p: Vector3) -> bool:
	if stage == null or stage.walk == null:
		return false
	for off in [Vector2.ZERO, Vector2(-0.58, 0.0), Vector2(0.58, 0.0), Vector2(0.0, -0.45), Vector2(0.0, 0.55)]:
		if not stage.walk.is_point_walkable(p.x + off.x, p.z + off.y):
			return false
	return true


func _walk_spot_vignette(k: Node, opt: Dictionary) -> bool:
	var stand: Vector3 = opt.get("stand_pos", Vector3.ZERO) as Vector3
	var face: Vector3 = opt.get("face_pos", stand + Vector3(0.0, 0.0, 1.0)) as Vector3
	indoors = true
	travel_phase = "approach"
	if _walk(k, stand, face, {"spot_vignette": opt}):
		return true
	indoors = false
	return false


func _begin_spot_vignette_at(k: Node, opt: Dictionary) -> void:
	var vkind := String(opt.get("vignette_kind", ""))
	if vkind.is_empty():
		_finish_activity(k, true)
		return
	var serene_focus := is_co_focus_serene(k)
	_vignette_done_this_visit = true
	_vignette_kind = vkind
	_remember_pastime(vkind)
	_vignette_item_id = ""
	_vignette_focus = opt.get("focus_pos", opt.get("face_pos", k.player_actor.current_anchor_pos)) as Vector3
	activity = "vignette"
	remaining = _rng_micro(k).randf_range(26.0, 42.0) if serene_focus else _rng_micro(k).randf_range(10.5, 14.5)
	_micro_cd = _rng_micro(k).randf_range(14.0, 22.0) if serene_focus else 5.4
	micro_prop = String(get_co_focus_style(k).get("prop", "")) if serene_focus else ""
	k._sync_player_handheld_prop()
	var face_p: Vector3 = opt.get("face_pos", k.player_actor.current_anchor_pos + Vector3(0.0, 0.0, 1.5)) as Vector3
	k.player_actor.face_towards_world_pos(face_p, 5.0)
	_replay_vignette_beat(k, _vignette_focus)


func _begin_room_vignette_at(k: Node, entry: Dictionary, option: Dictionary) -> void:
	var iid := String(entry.get("id", option.get("item_id", "")))
	var uid := String(option.get("uid", ""))
	var vkind := String(option.get("vignette_kind", classify_vignette_item(k, iid, uid)))
	if vkind.is_empty():
		_finish_activity(k, true)
		return
	var serene_focus := is_co_focus_serene(k)
	_vignette_done_this_visit = true
	_vignette_kind = vkind
	_remember_pastime(vkind)
	_vignette_item_id = iid
	activity = "vignette"
	remaining = _rng_micro(k).randf_range(26.0, 42.0) if serene_focus else _rng_micro(k).randf_range(11.5, 16.0)
	_micro_cd = _rng_micro(k).randf_range(14.0, 22.0) if serene_focus else 5.0
	micro_prop = "paintbrush" if vkind == "easel" else (String(get_co_focus_style(k).get("prop", "")) if serene_focus else "")
	k._sync_player_handheld_prop()
	var wp: Vector3 = entry.get("world_pos", k.player_actor.current_anchor_pos) as Vector3
	k.player_actor.face_towards_world_pos(wp, 5.0)
	k.player_actor.look_at_curiosity(wp + Vector3(0.0, 0.65, 0.0), 4.0, vkind in ["mirror", "critter"])
	_replay_vignette_beat(k, wp)


func try_start_co_focus_vignette(k: Node, inside: bool = false) -> bool:
	return _try_start_co_focus_vignette(k, inside)


func _try_start_co_focus_vignette(k: Node, inside: bool) -> bool:
	## Guides Hero into a temperament-matched serene co-focus vignette without consuming routine.rng or interrupting plans.
	if not is_co_focus_serene(k) or blocked(k) or walking or angling or not activity.is_empty():
		return false
	var style := get_co_focus_style(k)
	_co_focus_active_style = style
	var r := _rng_micro(k)
	var pref_vigs: Array = style.get("preferred_vignettes", ["window_peek", "sit"]) as Array
	if inside and _clover_can_walk_on_stage(k) and InteriorSpecs.is_player_home_site(String(k.interior_stage.site_id)):
		var cur_room: String = k.interior_stage.room_id
		var room_items: Array = k.interior_stage.get_room_items()
		var spots := _collect_tomodachi_room_spots(k, r)
		for pref_v in pref_vigs:
			var pv := String(pref_v)
			if pv in ["window_peek", "floor_sit"]:
				for sp in spots:
					if String(sp.get("vignette_kind", "")) == pv and _walk_spot_vignette(k, sp):
						_vignette_done_this_visit = true
						return true
			elif pv == "read":
				for it_v in room_items:
					var it := it_v as Dictionary
					if String(it.get("id", "")) == "furn_bookshelf" and _walk_furniture(k, {"kind": "vignette", "uid": String(it.get("uid", "")), "room": cur_room, "vignette_kind": "bookshelf_browse", "item_id": "furn_bookshelf"}):
						_vignette_done_this_visit = true
						return true
			elif pv == "sit":
				for it_v2 in room_items:
					var it2 := it_v2 as Dictionary
					var iid2 := String(it2.get("id", ""))
					if k.db != null and k.db.item_has_tag(iid2, "seat"):
						if _walk_furniture(k, {"kind": "sit", "uid": String(it2.get("uid", "")), "room": cur_room}):
							return true
			else:
				for it_v3 in room_items:
					var it3 := it_v3 as Dictionary
					var iid3 := String(it3.get("id", ""))
					var uid3 := String(it3.get("uid", ""))
					if classify_vignette_item(k, iid3, uid3) == pv:
						if _walk_furniture(k, {"kind": "vignette", "uid": uid3, "room": cur_room, "vignette_kind": pv, "item_id": iid3}):
							_vignette_done_this_visit = true
							return true
		return false
	if not inside and k.tile_map != null and k.tile_nav != null and k.player_actor != null:
		var origin: Vector3 = k.player_actor.current_anchor_pos
		var here_c: Vector2i = k.get_player_cell()
		var out_ctx := String(style.get("outdoor_context", "bench"))
		if out_ctx == "campfire" and not k.is_currently_raining():
			var fire_w := _nearest_outdoor_campfire_pos(k, 18.0)
			if fire_w.is_finite():
				var fc := TileMapData.world_to_cell(fire_w.x, fire_w.z)
				for foff in [Vector2i(0, 2), Vector2i(-2, 0), Vector2i(2, 0), Vector2i(-1, 2), Vector2i(1, 2)]:
					var sc_f: Vector2i = fc + foff
					if k.tile_nav.is_walkable(sc_f.x, sc_f.y) and k.tile_nav.are_cells_connected(here_c, sc_f):
						var sw_f: Vector3 = k.tile_map.cell_center_world(sc_f.x, sc_f.y)
						if bool(k.tile_nav.find_path_world(origin, sw_f, false, false).get("ok", false)):
							generation += 1
							return _walk(k, sw_f, fire_w, {"micro_excursion": {"context": "campfire", "stand": sw_f, "face": fire_w}})
		if not k.is_currently_raining() and k.autonomy != null and k.world_props != null:
			var solo_b: Dictionary = k.autonomy.find_free_outdoor_bench_for_hero(origin, k.tile_map, k.tile_nav, k.db, k.world_props, false)
			if not solo_b.is_empty():
				generation += 1
				var chosen_b := {
					"context": "bench",
					"stand": solo_b["stand_pos"],
					"face": (solo_b["seat"] as Dictionary).get("origin", solo_b["stand_pos"]),
					"bench_seat": solo_b["seat"],
				}
				return _walk(k, chosen_b["stand"] as Vector3, chosen_b["face"] as Vector3, {"micro_excursion": chosen_b})
	return false


func _replay_vignette_beat(k: Node, target_pos := Vector3.INF) -> void:
	if k == null or k.player_actor == null:
		return
	var wp := target_pos
	match _vignette_kind:
		"instrument":
			k.player_actor.play_tool_action("play_instrument", wp)
			var ctx_i: Node = k.game if (k.game != null and k.game.is_inside_tree()) else k
			if ctx_i.is_inside_tree() and not _vignette_item_id.is_empty():
				ToyboxSfx.play_instrument_note(_vignette_item_id, ctx_i, wp, -3.5)
			k.player_actor.show_pixel_bubble("music", "", 2.4)
		"jukebox":
			k.player_actor.play_tool_action("hum_sway", wp)
			var vinyl_live: bool = (k.concert != null and not String(k.concert.active_indoor_song_id).is_empty())
			if not vinyl_live:
				var ctx_j: Node = k.game if (k.game != null and k.game.is_inside_tree()) else k
				if ctx_j.is_inside_tree():
					var tkey := "gramophone" if _vignette_item_id.find("record") >= 0 else "radio"
					ToyboxSfx.play_instrument_note(tkey, ctx_j, wp, -3.5)
			k.player_actor.show_pixel_bubble("music", "", 2.4)
		"easel":
			k.player_actor.play_tool_action("sketch_paint", wp)
			k.player_actor.show_pixel_bubble("star", "", 2.3)
		"mirror":
			k.player_actor.play_tool_action("admire_mirror", wp)
			k.player_actor.show_pixel_bubble("sparkle", "", 2.3)
		"hearth":
			k.player_actor.play_tool_action("warm_hands", wp)
			k.player_actor.show_pixel_bubble("fire", "", 2.3)
		"critter":
			k.player_actor.play_tool_action("interact_touch", wp)
			var c_em: String = "fish" if (k.db != null and (bool(k.db.item_has_tag(_vignette_item_id, "fish")) or bool(k.db.item_has_tag(_vignette_item_id, "sea")))) else "leaf"
			k.player_actor.show_pixel_bubble(c_em, "", 2.4)
		"rug_roll":
			var cam_f: Vector3 = (k.player_actor.current_anchor_pos as Vector3) + Vector3(0.0, 0.0, 2.0)
			k.player_actor.face_towards_world_pos(cam_f, 4.5)
			k.player_actor.play_tool_action("floor_roll")
			k.player_actor.show_pixel_bubble("happy" if _rng_micro(k).randf() < 0.6 else "music", "", 2.5)
		"floor_sit":
			var cam_f2: Vector3 = (k.player_actor.current_anchor_pos as Vector3) + Vector3(0.0, 0.0, 2.0)
			k.player_actor.face_towards_world_pos(cam_f2, 4.5)
			k.player_actor.play_tool_action("floor_sit_relax")
			k.player_actor.show_pixel_bubble("heart" if _rng_micro(k).randf() < 0.55 else "coffee", "", 2.5)
		"window_peek":
			var wf := wp if wp.is_finite() else _vignette_focus
			if wf.is_finite():
				k.player_actor.face_towards_world_pos(Vector3(wf.x, 0.0, wf.z), 4.5)
				k.player_actor.look_at_curiosity(wf + Vector3(0.0, 0.45, 0.0), 3.6, false)
			k.player_actor.play_tool_action("window_peek", wf)
			var hr_wp := int(k.clock.get_datetime().get("hour", 12))
			var w_em: String = "leaf" if bool(k.is_currently_raining()) else ("star" if (hr_wp >= 19 or hr_wp < 6) else "sun")
			k.player_actor.show_pixel_bubble(w_em, "", 2.5)
		"workbench":
			if _rng_micro(k).randf() < 0.55:
				k.player_actor.play_tool_action("chin_think_eureka", wp)
				k.player_actor.show_pixel_bubble("lamp", "", 2.3)
			else:
				k.player_actor.play_tool_action("interact_touch", wp)
				k.player_actor.show_pixel_bubble("sparkle", "", 2.3)
		"bookshelf_browse":
			k.player_actor.play_tool_action("chin_think_eureka", wp)
			k.player_actor.show_pixel_bubble("book", "", 2.3)
		"guest_chat":
			var gf := _vignette_focus
			var stg_gc: Variant = k.get("_interior_stage")
			if stg_gc != null and is_instance_valid(stg_gc) and stg_gc._indoor_npc_actors.has(Living.MANAGER):
				var live_g: ValleyResidentActor = stg_gc._indoor_npc_actors[Living.MANAGER] as ValleyResidentActor
				if live_g != null and is_instance_valid(live_g):
					gf = live_g.current_anchor_pos
			if gf.is_finite():
				k.player_actor.face_towards_world_pos(gf, 4.5)
				k.player_actor.look_at_curiosity(gf + Vector3(0.0, 0.95, 0.0), 3.2, true)
			k.player_actor.trigger_greet_hop()
			k.player_actor.show_pixel_bubble("heart" if _rng_micro(k).randf() < 0.55 else "happy", "", 2.4)


func try_start_outdoor_micro_excursion(k: Node) -> bool:
	return _try_start_outdoor_micro_excursion(k)


func _try_start_outdoor_micro_excursion(k: Node) -> bool:
	if k == null or k.tile_map == null or k.tile_nav == null or k.player_actor == null:
		return false
	if not local(k) or blocked(k) or walking or angling or not activity.is_empty() or _clover_physically_indoors(k):
		return false
	var r := _rng_micro(k)
	var origin: Vector3 = k.player_actor.current_anchor_pos
	var here_c: Vector2i = k.get_player_cell()
	var rain_now: bool = bool(k.is_currently_raining())
	var hr_now: int = int(k.clock.get_datetime().get("hour", 14))
	var cands: Array[Dictionary] = []

	# 1. Partner social magnet: co-sit on bench OR stroll over to greet/play when Partner is outdoors!
	if not rain_now and k.autonomy != null and k.world_props != null:
		var co_pick: Dictionary = k.autonomy.find_free_outdoor_bench_for_hero(origin, k.tile_map, k.tile_nav, k.db, k.world_props, true)
		if not co_pick.is_empty():
			cands.append({
				"context": "bench_duet",
				"stand": co_pick["stand_pos"],
				"face": (co_pick["seat"] as Dictionary).get("origin", co_pick["stand_pos"]),
				"bench_seat": co_pick["seat"],
				"weight": 5,
			})
		var mgr: ValleyResidentActor = k.world_props.get_npc_actor(Living.MANAGER)
		if mgr != null and is_instance_valid(mgr) and mgr.visible and not mgr.is_seated_or_seating():
			var dm_sq := origin.distance_squared_to(mgr.current_anchor_pos)
			if dm_sq >= 3.4 * 3.4 and dm_sq <= 22.0 * 22.0:
				var mc := TileMapData.world_to_cell(mgr.current_anchor_pos.x, mgr.current_anchor_pos.z)
				for moff in [Vector2i(0, 1), Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, -1)]:
					var adj_m: Vector2i = mc + moff
					if k.tile_nav.is_walkable(adj_m.x, adj_m.y) and k.tile_nav.are_cells_connected(here_c, adj_m):
						var mw: Vector3 = k.tile_map.cell_center_world(adj_m.x, adj_m.y)
						if bool(k.tile_nav.find_path_world(origin, mw, false, false).get("ok", false)):
							cands.append({"context": "partner_visit", "stand": mw, "face": mgr.current_anchor_pos, "weight": 4})
							break

	# 2. Live fluttering butterfly / beetle observation (non-swarm, gentle admiration!)
	if k.bugs != null and k.bugs.get("active_bugs") is Dictionary:
		var abugs: Dictionary = k.bugs.get("active_bugs") as Dictionary
		for bv in abugs.values():
			if not (bv is Dictionary):
				continue
			var bd := bv as Dictionary
			if not _watchable_bug(bd):
				continue
			var bp: Vector3 = bd["world_pos"] as Vector3
			var bp_d2 := origin.distance_squared_to(bp)
			if bp_d2 > 14.5 * 14.5 or bp_d2 < 1.8 * 1.8:
				continue
			var bc := TileMapData.world_to_cell(bp.x, bp.z)
			for boff in [Vector2i(0, 1), Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, -1)]:
				var b_adj: Vector2i = bc + boff
				if k.tile_nav.is_walkable(b_adj.x, b_adj.y) and k.tile_map.get_height(b_adj.x, b_adj.y) == k.tile_map.get_height(bc.x, bc.y) and k.tile_nav.are_cells_connected(here_c, b_adj):
					var b_sw: Vector3 = k.tile_map.cell_center_world(b_adj.x, b_adj.y)
					if bool(k.tile_nav.find_path_world(origin, b_sw, false, false).get("ok", false)):
						cands.append({"context": "bug_watch", "watch_uid": bd.uid, "stand": b_sw, "face": bp, "weight": 3})
						break
			if cands.size() >= 6:
				break

	# 3. Live fish shadow shoreline watching
	if k.fishing != null:
		for fspot in fishing_spots(k, true).slice(0, 3):
			var fc_s := Vector2i(int(fspot.stand_x), int(fspot.stand_z))
			if not k.tile_nav.are_cells_connected(here_c, fc_s):
				continue
			var f_sw: Vector3 = k.tile_map.cell_center_world(fc_s.x, fc_s.y)
			var f_d2 := origin.distance_squared_to(f_sw)
			if f_d2 <= 16.5 * 16.5 and f_d2 >= 2.0 * 2.0:
				if bool(k.tile_nav.find_path_world(origin, f_sw, false, false).get("ok", false)):
					var f_fw: Vector3 = k.tile_map.cell_center_world(int(fspot.x), int(fspot.z))
					cands.append({"context": "fish_watch", "watch_uid": fspot.watch_uid, "stand": f_sw, "face": f_fw, "weight": 2})
					break

	# 4. Outdoor DIY Workbench, Bulletin Board, Jukebox/Music, Blooming Flowers & Campfire
	var found_wb := false
	var found_bb := false
	var found_mus := false
	var found_fl := false
	var found_tree := false
	var acre := TileMapData.cell_to_acre(here_c.x, here_c.y)
	for pid in k.tile_map.placement_ids_in_window(acre, 1):
		if found_wb and found_bb and found_mus and ((found_fl and found_tree) or rain_now):
			break
		var pd: Dictionary = k.tile_map.placements[pid]
		var pk := String(pd.get("kind", ""))
		var piid := String(pd.get("item_id", ""))
		var pcx := int(pd.get("cx", 0))
		var pcz := int(pd.get("cz", 0))
		var cells_sq := here_c.distance_squared_to(Vector2i(pcx, pcz))
		if cells_sq > 9 * 9:
			continue
		var ctx_tag := ""
		var wt_p := 2
		if not found_wb and pk == "furniture" and (piid == "furn_diy_workbench" or (k.db != null and k.db.item_has_tag(piid, "workbench"))):
			ctx_tag = "workbench"
			wt_p = 3
		elif not found_bb and pk == "furniture" and (piid == "furn_bulletin_board" or (k.db != null and k.db.item_has_tag(piid, "bulletin"))):
			ctx_tag = "bulletin"
		elif not found_mus and pk == "furniture" and (bool(k._is_jukebox_item(piid)) or (k.db != null and k.db.item_has_tag(piid, "music"))):
			ctx_tag = "music"
			wt_p = 3
		elif not found_fl and not rain_now and pk in ["flower", "crop"]:
			ctx_tag = "flower"
		elif not found_tree and not rain_now and Trees.is_tree_kind(pk) and cells_sq <= 7 * 7:
			ctx_tag = "tree"
		if ctx_tag.is_empty():
			continue
		var pw_w := maxi(1, int(pd.get("w", 1)))
		var pw_h := maxi(1, int(pd.get("h", 1)))
		var face_p := Vector3(
			TileMapData.ORIGIN_X + (float(pcx) + float(pw_w) * 0.5) * TileMapData.TILE_SIZE_M,
			0.0,
			TileMapData.ORIGIN_Z + (float(pcz) + float(pw_h) * 0.5) * TileMapData.TILE_SIZE_M
		)
		face_p.y = k.tile_map.world_surface_y(face_p.x, face_p.z)
		if origin.distance_squared_to(face_p) < 3.0 * 3.0:
			continue
		var stand_candidates: Array[Vector2i] = [
			Vector2i(pcx, pcz + pw_h),
			Vector2i(pcx + pw_w - 1, pcz + pw_h),
			Vector2i(pcx - 1, pcz),
			Vector2i(pcx + pw_w, pcz),
			Vector2i(pcx, pcz - 1),
		]
		for sc_p in stand_candidates:
			if k.tile_nav.is_walkable(sc_p.x, sc_p.y) and k.tile_map.get_height(sc_p.x, sc_p.y) == k.tile_map.get_height(pcx, pcz) and k.tile_nav.are_cells_connected(here_c, sc_p):
				var sw_p: Vector3 = k.tile_map.cell_center_world(sc_p.x, sc_p.y)
				if origin.distance_squared_to(sw_p) >= 1.6 * 1.6 and bool(k.tile_nav.find_path_world(origin, sw_p, false, false).get("ok", false)):
					cands.append({"context": ctx_tag, "stand": sw_p, "face": face_p, "weight": wt_p, "pid": pd.id})
					if ctx_tag == "workbench": found_wb = true
					elif ctx_tag == "bulletin": found_bb = true
					elif ctx_tag == "music": found_mus = true
					elif ctx_tag == "flower": found_fl = true
					elif ctx_tag == "tree": found_tree = true
					break

	# 5. Evening campfire warmth or solo bench breather
	if not rain_now and (hr_now >= 17 or hr_now < 7):
		var fire_w := _nearest_outdoor_campfire_pos(k, 18.0)
		if fire_w.is_finite() and origin.distance_squared_to(fire_w) >= 2.2 * 2.2:
			var fc_m := TileMapData.world_to_cell(fire_w.x, fire_w.z)
			for foff in [Vector2i(0, 2), Vector2i(-2, 0), Vector2i(2, 0), Vector2i(-1, 2), Vector2i(1, 2)]:
				var sc_f: Vector2i = fc_m + foff
				if k.tile_nav.is_walkable(sc_f.x, sc_f.y) and k.tile_nav.are_cells_connected(here_c, sc_f):
					var sw_f: Vector3 = k.tile_map.cell_center_world(sc_f.x, sc_f.y)
					if bool(k.tile_nav.find_path_world(origin, sw_f, false, false).get("ok", false)):
						cands.append({"context": "campfire", "stand": sw_f, "face": fire_w, "weight": 3})
						break
	if not rain_now and k.autonomy != null and k.world_props != null and r.randf() < 0.35:
		var solo_b: Dictionary = k.autonomy.find_free_outdoor_bench_for_hero(origin, k.tile_map, k.tile_nav, k.db, k.world_props, false)
		if not solo_b.is_empty() and not solo_b.co_sit:
			cands.append({
				"context": "bench",
				"stand": solo_b["stand_pos"],
				"face": (solo_b["seat"] as Dictionary).get("origin", solo_b["stand_pos"]),
				"bench_seat": solo_b["seat"],
				"weight": 2,
			})

	if cands.is_empty():
		return false
	var chosen := _pick_pastime(k, cands, "context")
	generation += 1
	return _walk(k, chosen["stand"] as Vector3, chosen["face"] as Vector3, {"micro_excursion": chosen})


static func _watchable_bug(bug: Dictionary) -> bool:
	return (bug.has("uid") and bug.has("world_pos") and not bug.get("is_swarm", false)
		and bug.get("ai_state", "") not in ["chasing", "wasp_alert", "wasp_chasing"])


# Resolve the same subject again on arrival and before each gesture. A moving
# subject may draw the resident's gaze, never another chase across the island.
func _refresh_excursion_focus(k: Node) -> bool:
	var max_distance := 5.0
	match _stroll_context:
		"bug_watch":
			var bug: Dictionary = k.bugs.active_bugs.get(_watch_uid, {})
			if not _watchable_bug(bug):
				return false
			_stroll_focus = bug.world_pos
		"fish_watch":
			var fish: Dictionary = k.fishing.active_shadows.get(_watch_uid, {})
			if fish.is_empty():
				return false
			_stroll_focus = fish.world_pos
			max_distance = 7.5 # A bank may be three cells away.
		"partner_visit":
			var partner: ValleyResidentActor = k.world_props.get_npc_actor(Living.MANAGER)
			if not is_instance_valid(partner) or not partner.visible:
				return false
			_stroll_focus = partner.current_anchor_pos
		_:
			if _watch_uid.is_empty():
				return true
			if _watch_uid in ["plaza_garden_bench", "plaza_bench"] and not k.tile_map.placements.has(_watch_uid):
				if k.world_props == null or not k.world_props.has_method("get_plaza_bench_info"):
					return false
				var pb_f: Dictionary = k.world_props.call("get_plaza_bench_info") as Dictionary
				if pb_f.is_empty():
					return false
				_stroll_focus = pb_f.get("world_pos", _stroll_focus) as Vector3
				return k.player_actor.current_anchor_pos.distance_squared_to(_stroll_focus) <= max_distance * max_distance
			var placement: Dictionary = k.tile_map.placements.get(_watch_uid, {})
			if placement.is_empty():
				return false
			var cell := TileMapData.world_to_cell(_stroll_focus.x, _stroll_focus.z)
			return Rect2i(placement.cx, placement.cz, placement.get("w", 1), placement.get("h", 1)).has_point(cell)
	return k.player_actor.current_anchor_pos.distance_squared_to(_stroll_focus) <= max_distance * max_distance


func _resolve_live_hero_bench_seat(k: Node, spec: Dictionary, orig_seat: Dictionary) -> Dictionary:
	if k == null or k.player_actor == null or k.autonomy == null or orig_seat.is_empty():
		return {}
	var b_sock := String(spec.get("socket_uid", orig_seat.get("socket_uid", "")))
	if b_sock.is_empty():
		return {}
	var pid := String(spec.get("pid", ""))
	if pid.is_empty():
		pid = b_sock.get_slice(":", 0)
	var cat_ref: ValleyCatalog = k.world_props.catalog if (k.world_props != null) else null
	var live_seat: Dictionary = {}
	if k.tile_map != null and k.tile_map.placements.has(pid):
		var bp: Dictionary = k.tile_map.placements[pid] as Dictionary
		live_seat = k.autonomy.resolve_free_outdoor_seat(k.db, cat_ref, k.tile_map, bp, k.player_actor.current_anchor_pos, "clover")
	elif pid in ["plaza_garden_bench", "plaza_bench"]:
		if k.world_props == null or not k.world_props.has_method("get_plaza_bench_info"):
			return {}
		var pb: Dictionary = k.world_props.call("get_plaza_bench_info") as Dictionary
		if pb.is_empty():
			return {}
		live_seat = k.autonomy.resolve_free_plaza_bench_seat(cat_ref, pb, k.player_actor.current_anchor_pos, "clover")
	else:
		return {}
	if live_seat.is_empty():
		return {}
	var live_sock := String(live_seat.get("socket_uid", ""))
	if live_sock.is_empty() or k.autonomy.is_socket_occupied(live_sock, "clover"):
		return {}
	var live_stand: Vector3 = live_seat.get("stand_front_pos", live_seat.get("anchor_pos", Vector3.ZERO)) as Vector3
	var orig_stand: Vector3 = orig_seat.get("stand_front_pos", orig_seat.get("anchor_pos", live_stand)) as Vector3
	var d_actor := Vector2(live_stand.x - k.player_actor.current_anchor_pos.x, live_stand.z - k.player_actor.current_anchor_pos.z).length()
	var d_moved := Vector2(live_stand.x - orig_stand.x, live_stand.z - orig_stand.z).length()
	if d_actor > 2.8 or d_moved > 1.5:
		return {}
	return live_seat


func _begin_outdoor_micro_excursion_at(k: Node, spec: Dictionary) -> void:
	var ctx := String(spec.get("context", "stroll"))
	var r := _rng_micro(k)
	_stroll_context = ctx
	_stroll_focus = spec.get("face", k.player_actor.current_anchor_pos) as Vector3
	_watch_uid = String(spec.get("watch_uid", spec.get("pid", "")))
	if not _refresh_excursion_focus(k):
		_clear_micro_runtime(k)
		return
	micro_prop = ""
	if spec.has("bench_seat") and (_active_local_excursion or local(k)):
		var bseat: Dictionary = _resolve_live_hero_bench_seat(k, spec, spec["bench_seat"] as Dictionary)
		if bseat.is_empty():
			_clear_micro_runtime(k)
			return
		k._take_seat(bseat, false)
		var hr_b := int(k.clock.get_datetime().get("hour", 14))
		micro_prop = "tea_cup" if (hr_b >= 16 or hr_b < 9) else "coffee_cup"
	_remember_pastime(ctx)
	var serene_focus := is_co_focus_serene(k)
	activity = "micro_stroll"
	remaining = r.randf_range(28.0, 44.0) if serene_focus else (r.randf_range(20.0, 32.0) if k._outdoor_seated else r.randf_range(11.0, 18.0))
	_micro_cd = r.randf_range(14.0, 22.0) if serene_focus else r.randf_range(4.2, 6.8)
	if serene_focus and micro_prop.is_empty():
		micro_prop = String(get_co_focus_style(k).get("prop", "tea_cup"))
	k._sync_player_handheld_prop()
	if not k._outdoor_seated and _stroll_focus.is_finite():
		k.player_actor.face_towards_world_pos(_stroll_focus, 4.5)
	if k._outdoor_seated:
		k.player_actor.show_pixel_bubble("tea", "", 2.4)
	elif ctx == "campfire":
		k.player_actor.play_tool_action("warm_hands", _stroll_focus)
		k.player_actor.show_pixel_bubble("fire", "", 2.3)
	elif ctx == "flower":
		k.player_actor.play_tool_action("interact_touch", _stroll_focus)
		k.player_actor.show_pixel_bubble("flower", "", 2.3)
	else:
		_replay_outdoor_micro_excursion_beat(k, r)


func _replay_outdoor_micro_excursion_beat(k: Node, r: RandomNumberGenerator) -> void:
	if k == null or k.player_actor == null:
		return
	match _stroll_context:
		"tree":
			k.player_actor.look_at_curiosity(_stroll_focus + Vector3.UP * 3.2, 3.6, false)
			if not is_co_focus_serene(k):
				k.player_actor.play_tool_action("stretch_yawn" if r.randf() < 0.5 else "hum_sway")
		"workbench":
			if _stroll_focus.is_finite():
				k.player_actor.face_towards_world_pos(_stroll_focus, 4.2)
				k.player_actor.look_at_curiosity(_stroll_focus + Vector3(0.0, 0.85, 0.0), 3.0, false)
			if r.randf() < 0.58:
				k.player_actor.play_tool_action("chin_think_eureka", _stroll_focus)
				k.player_actor.show_pixel_bubble("lamp", "", 2.3)
			else:
				k.player_actor.play_tool_action("interact_touch", _stroll_focus)
				k.player_actor.show_pixel_bubble("sparkle", "", 2.2)
		"bulletin":
			if _stroll_focus.is_finite():
				k.player_actor.face_towards_world_pos(_stroll_focus, 4.2)
				k.player_actor.look_at_curiosity(_stroll_focus + Vector3(0.0, 1.1, 0.0), 3.2, false)
			k.player_actor.play_tool_action("chin_think_eureka", _stroll_focus)
			k.player_actor.show_pixel_bubble("question" if r.randf() < 0.5 else "lamp", "", 2.2)
		"music":
			if _stroll_focus.is_finite():
				k.player_actor.face_towards_world_pos(_stroll_focus, 4.0)
			if is_co_focus_serene(k):
				k.player_actor.play_tool_action("hum_sway", _stroll_focus)
			else:
				k.player_actor.play_tool_action("sync_happy_dance" if r.randf() < 0.45 else "hum_sway", _stroll_focus)
				k.player_actor.show_pixel_bubble("music", "", 2.4)
		"bug_watch":
			if _stroll_focus.is_finite():
				k.player_actor.face_towards_world_pos(_stroll_focus, 4.2)
				k.player_actor.look_at_curiosity(_stroll_focus + Vector3(0.0, 0.35, 0.0), 3.4, true)
			k.player_actor.show_pixel_bubble("sparkle" if r.randf() < 0.55 else "question", "", 2.3)
		"fish_watch":
			if _stroll_focus.is_finite():
				k.player_actor.face_towards_world_pos(_stroll_focus, 4.2)
				k.player_actor.look_at_curiosity(_stroll_focus, 3.4, false)
			k.player_actor.show_pixel_bubble("fish" if r.randf() < 0.6 else "question", "", 2.3)
		"partner_visit":
			k.player_actor.face_towards_world_pos(_stroll_focus, 4.5)
			k.player_actor.look_at_curiosity(_stroll_focus + Vector3(0.0, 0.95, 0.0), 3.0, true)
