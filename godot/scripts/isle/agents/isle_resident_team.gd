extends RefCounted
## One explicit player request. Only this pair's material access, routes, co-op tasks, and
## pickup intentions belong to the team. No inventory copies or persisted assignments.
const Tile = preload("res://scripts/isle/world/isle_tile_map.gd")
const HOLD := "resident_help"
const MAX_DROPS := 12
const MAX_TASKS := 6
const FOLLOW_DISTANCE := 4.5
const WORK_RADIUS_SQ := 25

var leader := ""
var helper := ""
var _gen := -1
var _route := 0
var _collecting := false
var _goal := Vector2i(-1, -1)
var _delay := 0.0
var _drops: Array[Dictionary] = []
var _tasks: Array[Dictionary] = [] # [{kind: "team_water"|"team_harvest", cell, pid}]
var _companion_fishing: bool = false
var _companion_fish_water := Vector2i(-1, -1)
var _companion_seated: bool = false
var _companion_seated_indoor: bool = false


func _awake(k: Node, cid: String) -> bool:
	if cid == "clover":
		return k.villagers.life.mode == "awake"
	var body: Variant = k.get_resident_body(cid)
	return body != null and body.mode == "awake" and not k.autonomy.is_partner_sleeping_in_cabin(cid)


static func _has_watering_can(k: Node, cid: String) -> bool:
	if k == null or k.get("db") == null:
		return false
	var pk: Variant = k.get_resident_pockets(cid)
	if pk == null:
		return false
	for i in range(pk.capacity):
		var sd: Dictionary = pk.get_slot(i)
		if sd.is_empty():
			continue
		var iid := String(sd.get("id", ""))
		if iid.is_empty():
			continue
		var item_def: Dictionary = k.db.get_item(iid)
		if String(item_def.get("tool_kind", "")) == "watering_can":
			return true
		if iid.begins_with("tool_watering_can") or iid in ["tool_flimsy_watering_can", "tool_golden_watering_can"] or k.db.item_has_tag(iid, "watering_can"):
			return true
	return false


static func _outdoor_actor_ready(k: Node, cid: String, act: Variant) -> bool:
	if act == null or not is_instance_valid(act):
		return false
	if k._is_resident_indoors(cid):
		return false
	# When the player switches view_cid to spectate a 3rd resident indoors, `player_actor.visible`
	# may be hidden by the view-only interior stage even though `cid` is physically outdoors.
	return bool(act.visible) or bool(k.is_interior_active())


func current(k: Node) -> String:
	if helper.is_empty() or k.is_away_from_main_island() or k.controlled_cid != leader:
		return ""
	if not k.has_explicit_player_control(leader) or not k.autonomy.has_player_hold(helper, HOLD):
		return ""
	if not _awake(k, leader) or not _awake(k, helper):
		return ""
	return helper


func can_handover(k: Node, prev_leader: String, new_leader: String) -> bool:
	var prev := prev_leader.strip_edges().to_lower()
	var next := new_leader.strip_edges().to_lower()
	if prev.is_empty() or next.is_empty() or prev == next:
		return false
	if leader != prev or helper != next or current(k) != next:
		return false
	if k.is_away_from_main_island() or not k.is_playable_resident(prev):
		return false
	return _awake(k, prev) and _awake(k, next)


func handover_leader(k: Node, prev_leader: String, new_leader: String) -> Dictionary:
	## Seamless leader handover when player switches directly from leader to the paired helper:
	## releases `resident_help` on `new_leader` and claims `resident_help` on `prev_leader` so
	## `(leader, helper)` becomes `(new_leader, prev_leader)` without disbanding the team!
	var prev := prev_leader.strip_edges().to_lower()
	var next := new_leader.strip_edges().to_lower()
	if not can_handover(k, prev, next):
		return {"ok": false, "reason": "cannot_handover"}
	_clear_companion_poses(k)
	_cancel_route(k)
	_drops.clear()
	_tasks.clear()
	_delay = 0.0
	var old_gen := _gen
	var new_claim: Dictionary = k.autonomy.claim(prev, "player", "", HOLD)
	var new_gen := int(new_claim.get("gen", -1))
	k.autonomy.release(next, "player", old_gen, k.clock.get_datetime().hour, k.clock.get_current_day_key(), k.session.world_seed, k.tile_map, "", HOLD)
	leader = next
	helper = prev
	_gen = new_gen
	return {"ok": true, "leader": leader, "helper": helper, "gen": _gen}


func request(k: Node, cid: String) -> Dictionary:
	var who := cid.strip_edges().to_lower()
	var actor: String = k.controlled_cid
	if not k.is_playable_resident(who) or actor == who:
		return {"ok": false, "reason": "invalid_helper"}
	if not k.has_explicit_player_control(actor):
		return {"ok": false, "reason": "no_control"}
	if k.is_away_from_main_island() or k.onboarding.phase != "active":
		return {"ok": false, "reason": "away"}
	if not _awake(k, actor) or not _awake(k, who):
		return {"ok": false, "reason": "sleeping"}
	if who == current(k):
		return {"ok": true, "helper_cid": who}
	if k.is_resident_swimming(who) or k.is_resident_player_commanded(who) or k.fishing.is_resident_casting(who):
		return {"ok": false, "reason": "busy"}
	if k.autonomy.has_player_hold(who) or (k._partner_stroll != null and k._partner_stroll.is_active()):
		return {"ok": false, "reason": "busy"}
	finish(k)
	leader = actor
	helper = who
	_gen = k.autonomy.claim(who, "player", "", HOLD).gen
	k._notify_player_interaction(who, "request_help", actor)
	return {"ok": true, "helper_cid": who}


func _cancel_route(k: Node) -> void:
	if _route > 0 and not helper.is_empty():
		var mover: Variant = k.player_controller.get_mover(helper)
		if mover != null and mover.active_execution_id == _route:
			mover.cancel_click_walk(true, "team_finished")
	_route = 0
	_collecting = false
	_goal = Vector2i(-1, -1)


func _clear_companion_fishing(k: Node) -> void:
	if not _companion_fishing:
		return
	_companion_fishing = false
	_companion_fish_water = Vector2i(-1, -1)
	if helper.is_empty():
		return
	var h_act: Variant = k.get_resident_actor(helper)
	if h_act != null and is_instance_valid(h_act):
		if String(h_act.active_activity_posture) == "fishing":
			h_act.clear_activity_posture()
		h_act.set_fishing_motion_phase("ended")
		if String(h_act.equipped_prop_id).begins_with("fishing_rod"):
			h_act.unequip_handheld_prop(false)
		if helper == "clover" and k.has_method("_sync_player_handheld_prop"):
			k.call("_sync_player_handheld_prop")


func _clear_companion_seat(k: Node) -> void:
	if _companion_seated and not helper.is_empty():
		_companion_seated = false
		var h_act: Variant = k.get_resident_actor(helper)
		if h_act != null and is_instance_valid(h_act):
			if helper == "clover":
				k._stand_up_if_seated(false, "clover")
			elif k.autonomy != null:
				k.autonomy.stand_up_resident_if_seated(helper, h_act, k.world_props, k.tile_map)
	if _companion_seated_indoor and not helper.is_empty():
		_companion_seated_indoor = false
		if k.indoor_world != null and k.indoor_world.is_indoors(helper):
			k.indoor_world.stand_up_for(k, helper, true)


func _clear_companion_poses(k: Node) -> void:
	_clear_companion_fishing(k)
	_clear_companion_seat(k)


func finish(k: Node) -> void:
	if helper.is_empty():
		return
	_clear_companion_poses(k)
	_cancel_route(k)
	_drops.clear()
	_tasks.clear()
	_delay = 0.0
	var who := helper
	helper = ""
	leader = ""
	k.autonomy.release(who, "player", _gen, k.clock.get_datetime().hour, k.clock.get_current_day_key(), k.session.world_seed, k.tile_map, "", HOLD)
	_gen = -1


func _eligible(p: Dictionary) -> bool:
	if p.is_empty() or p.has("bells_amount") or p.get("player_dropped", false) or p.get("locked", false):
		return false
	var meta: Variant = p.get("meta", {})
	return meta is Dictionary and not meta.get("locked", false) and not meta.get("harbor_gift", false)


func _queue(k: Node, cell: Vector2i, expected_id: String = "") -> void:
	if _drops.size() >= MAX_DROPS or not k.tile_map.in_bounds(cell.x, cell.y):
		return
	var p: Dictionary = k.tile_map.get_ground_placement_at(cell.x, cell.y)
	if not _eligible(p):
		return
	if not expected_id.is_empty() and p.get("item_id", "") != expected_id:
		return
	var job := {"cell": cell, "pid": p.id}
	if not _drops.has(job):
		_drops.append(job)


func _queue_task(task: Dictionary) -> bool:
	if _tasks.size() >= MAX_TASKS:
		return false
	for ex in _tasks:
		if String(ex.get("kind", "")) == String(task.get("kind", "")) and ex.get("cell") == task.get("cell"):
			return false
	_tasks.append(task)
	return true


func on_drops(k: Node, result: Dictionary, cid: String = "clover") -> void:
	# Only freshly spawned work products, never a general sweep of player drops.
	if leader != cid or current(k).is_empty() or result.get("is_money_rock", false):
		return
	if result.get("outcome", "") in ["fruit", "branch", "forage"]:
		for p in result.spawned:
			_queue(k, Vector2i(p.cx, p.cz), p.item_id)
	if result.has("drop_cell"):
		_queue(k, result.drop_cell, result.get("wood_id", result.get("item_id", "")))
	for group in ["dropped_woods", "dropped_fruits"]:
		for drop in result.get(group, []):
			_queue(k, drop.cell, drop.item_id)


func on_pickup(k: Node, cid: String, cell: Vector2i, kind: String) -> void:
	if cid != leader or kind not in ["weed", "shell", "lake_forage"] or current(k).is_empty():
		return
	# One nearby match per player action. A helper's own pickup cannot chain.
	for radius in range(1, 4):
		for y in range(-radius, radius + 1):
			for x in range(-radius, radius + 1):
				if maxi(absi(x), absi(y)) != radius:
					continue
				var c := cell + Vector2i(x, y)
				if not k.tile_map.in_bounds(c.x, c.y):
					continue
				var p: Dictionary = k.tile_map.get_ground_placement_at(c.x, c.y)
				if p.get("kind", "") == kind:
					var n := _drops.size()
					_queue(k, c)
					if _drops.size() > n:
						return


# =============================================================================
# Phase 3B Co-op Extensions: Indoor Follow, Split Water/Harvest, Angling, Co-Sit
# =============================================================================
func on_leader_enter_home(k: Node, cid: String, home_id: String, room_id: String = "main") -> void:
	var who_l := cid.strip_edges().to_lower()
	if who_l != leader or current(k).is_empty() or home_id.is_empty():
		return
	if k.indoor_world == null or not _awake(k, helper) or k.is_resident_swimming(helper):
		return
	_clear_companion_poses(k)
	_cancel_route(k)
	_drops.clear()
	_tasks.clear()
	if k.indoor_world.is_in_room(helper, home_id, room_id):
		return
	k.indoor_world.enter_home_for(k, helper, home_id, room_id, "front", true)


func on_leader_switch_room(k: Node, cid: String, home_id: String, target_room: String, entry: String = "") -> void:
	var who_l := cid.strip_edges().to_lower()
	if who_l != leader or current(k).is_empty() or home_id.is_empty() or target_room.is_empty():
		return
	if k.indoor_world == null or not _awake(k, helper):
		return
	_clear_companion_seat(k)
	if k.indoor_world.is_in_home(helper, home_id):
		if k.indoor_world.get_room_id(helper) != target_room:
			k.indoor_world.switch_room_for(k, helper, target_room, entry)
	elif not k.is_resident_swimming(helper):
		k.indoor_world.enter_home_for(k, helper, home_id, target_room, entry if not entry.is_empty() else "front", true)


func on_leader_exit_home(k: Node, cid: String, prev_home_id: String = "") -> void:
	var who_l := cid.strip_edges().to_lower()
	if who_l != leader or current(k).is_empty():
		return
	if k.indoor_world == null or not k.indoor_world.is_indoors(helper):
		return
	if not prev_home_id.is_empty() and k.indoor_world.get_home_id(helper) != prev_home_id:
		return
	_clear_companion_seat(k)
	k.indoor_world.exit_home_for(k, helper, true)


func on_water_cell(k: Node, cid: String, leader_cell: Vector2i) -> bool:
	var who_l := cid.strip_edges().to_lower()
	if who_l != leader or current(k).is_empty() or k._is_resident_indoors(leader) or k._is_resident_indoors(helper):
		return false
	if not _has_watering_can(k, helper):
		return false
	var h_act: Variant = k.get_resident_actor(helper)
	var ref_p: Vector3 = h_act.current_anchor_pos if (h_act != null and is_instance_valid(h_act)) else k.tile_map.cell_center_world(leader_cell.x, leader_cell.y)
	var best_cell := Vector2i(-1, -1)
	var best_pid := ""
	var best_d2 := INF
	for dz in range(-5, 6):
		for dx in range(-5, 6):
			if dx * dx + dz * dz > WORK_RADIUS_SQ:
				continue
			var c := leader_cell + Vector2i(dx, dz)
			if c == leader_cell or not k.tile_map.in_bounds(c.x, c.y):
				continue
			var p: Dictionary = k.tile_map.get_ground_placement_at(c.x, c.y)
			if p.is_empty():
				continue
			var pk := String(p.get("kind", ""))
			if pk != "crop" and pk != "flower":
				continue
			var md: Dictionary = (p.get("meta", {}) as Dictionary) if (p.get("meta") is Dictionary) else {}
			if bool(p.get("locked", false)) or bool(md.get("locked", false)):
				continue
			if bool(md.get("watered_today", false)):
				continue
			if pk == "flower" and (String(p.get("item_id", "")) == "flower_lily_of_valley" or bool(md.get("sterile", false))):
				continue
			var wp: Vector3 = k.tile_map.cell_center_world(c.x, c.y)
			var d2 := Vector2(wp.x - ref_p.x, wp.z - ref_p.z).length_squared()
			if d2 < best_d2:
				best_d2 = d2
				best_cell = c
				best_pid = String(p.get("id", ""))
	if best_cell.x < 0:
		return false
	_delay = 0.0
	return _queue_task({"kind": "team_water", "cell": best_cell, "pid": best_pid})


func on_harvest_crop(k: Node, cid: String, leader_cell: Vector2i) -> bool:
	var who_l := cid.strip_edges().to_lower()
	if who_l != leader or current(k).is_empty() or k._is_resident_indoors(leader) or k._is_resident_indoors(helper):
		return false
	var h_pk: Variant = k.get_resident_pockets(helper)
	if h_pk == null or h_pk.count_free_slots() <= 0:
		return false
	var h_act: Variant = k.get_resident_actor(helper)
	var ref_p: Vector3 = h_act.current_anchor_pos if (h_act != null and is_instance_valid(h_act)) else k.tile_map.cell_center_world(leader_cell.x, leader_cell.y)
	var best_cell := Vector2i(-1, -1)
	var best_pid := ""
	var best_d2 := INF
	for dz in range(-5, 6):
		for dx in range(-5, 6):
			if dx * dx + dz * dz > WORK_RADIUS_SQ:
				continue
			var c := leader_cell + Vector2i(dx, dz)
			if c == leader_cell or not k.tile_map.in_bounds(c.x, c.y):
				continue
			var p: Dictionary = k.tile_map.get_ground_placement_at(c.x, c.y)
			if p.is_empty() or String(p.get("kind", "")) != "crop":
				continue
			var md: Dictionary = (p.get("meta", {}) as Dictionary) if (p.get("meta") is Dictionary) else {}
			if bool(p.get("locked", false)) or bool(md.get("locked", false)):
				continue
			if int(md.get("stage", 0)) < 3:
				continue
			var wp: Vector3 = k.tile_map.cell_center_world(c.x, c.y)
			var d2 := Vector2(wp.x - ref_p.x, wp.z - ref_p.z).length_squared()
			if d2 < best_d2:
				best_d2 = d2
				best_cell = c
				best_pid = String(p.get("id", ""))
	if best_cell.x < 0:
		return false
	_delay = 0.0
	return _queue_task({"kind": "team_harvest", "cell": best_cell, "pid": best_pid})


func on_cast_line(k: Node, cid: String, leader_water_cell: Vector2i) -> bool:
	var who_l := cid.strip_edges().to_lower()
	if who_l != leader or current(k).is_empty() or k._is_resident_indoors(leader) or k._is_resident_indoors(helper) or k.is_resident_swimming(helper):
		return false
	var a: Variant = k.get_resident_actor(leader)
	var b: Variant = k.get_resident_actor(helper)
	if not _outdoor_actor_ready(k, leader, a) or not _outdoor_actor_ready(k, helper, b):
		return false
	var lpos: Vector3 = a.current_anchor_pos
	var lcell := Tile.world_to_cell(lpos.x, lpos.z)
	var best_shore := Vector2i(-1, -1)
	var best_water := Vector2i(-1, -1)
	var best_score := INF
	for dz in range(-5, 6):
		for dx in range(-5, 6):
			var sc := lcell + Vector2i(dx, dz)
			if not k.tile_map.in_bounds(sc.x, sc.y) or not k.tile_nav.is_walkable(sc.x, sc.y):
				continue
			var sw: Vector3 = k.tile_map.cell_center_world(sc.x, sc.y)
			var dist_l := Vector2(sw.x - lpos.x, sw.z - lpos.z).length()
			if dist_l < 2.2 or dist_l > 6.5:
				continue
			for off in [Vector2i.DOWN, Vector2i.UP, Vector2i.LEFT, Vector2i.RIGHT]:
				var wc: Vector2i = sc + off
				if wc == leader_water_cell or not k.tile_map.in_bounds(wc.x, wc.y):
					continue
				if k.fishing == null or k.fishing.detect_water_habitat(k.tile_map, wc).is_empty():
					continue
				var score := absf(dist_l - 3.6) + Vector2(sw.x - b.current_anchor_pos.x, sw.z - b.current_anchor_pos.z).length() * 0.25
				if score < best_score:
					best_score = score
					best_shore = sc
					best_water = wc
	if best_shore.x < 0:
		return false
	_clear_companion_seat(k)
	var shore_w: Vector3 = k.tile_map.cell_center_world(best_shore.x, best_shore.y)
	var water_w: Vector3 = k.tile_map.cell_center_world(best_water.x, best_water.y)
	var act := {
		"kind": "team_companion_fish",
		"shore_cell": best_shore,
		"water_cell": best_water,
		"team_gen": _gen,
		"stand_pos": shore_w,
		"face_pos": water_w,
		"reach_m": 0.95,
	}
	if b.current_anchor_pos.distance_to(shore_w) <= 1.05:
		_enter_companion_fishing_pose(k, water_w, best_water)
		return true
	_walk(k, best_shore, shore_w, act)
	return _route > 0


func on_end_cast(k: Node, cid: String) -> void:
	if cid.strip_edges().to_lower() != leader:
		return
	_clear_companion_fishing(k)


func _enter_companion_fishing_pose(k: Node, water_w: Vector3, water_c: Vector2i) -> void:
	var b: Variant = k.get_resident_actor(helper)
	if not _outdoor_actor_ready(k, helper, b):
		return
	var cat: Variant = k.game.get("catalog") if k.get("game") != null else (k.world_props.catalog if k.get("world_props") != null else null)
	b.end_driven_control()
	b.face_towards_world_pos(water_w, 3.5)
	if cat != null:
		b.equip_handheld_prop(cat, "fishing_rod")
	b.set_activity_posture("fishing", water_w)
	b.set_fishing_motion_phase("casting", water_w)
	b.show_pixel_bubble("fish", "", 2.4)
	_companion_fishing = true
	_companion_fish_water = water_c


func on_leader_sit(k: Node, cid: String, seat_info: Dictionary, indoor: bool = false) -> bool:
	var who_l := cid.strip_edges().to_lower()
	if who_l != leader or current(k).is_empty():
		return false
	_clear_companion_fishing(k)
	if indoor:
		if k.indoor_world == null or not k.indoor_world.is_indoors(helper):
			return false
		var l_hid := String(seat_info.get("home_id", k.indoor_world.get_home_id(leader)))
		var l_rid := String(seat_info.get("room_id", k.indoor_world.get_room_id(leader)))
		if not k.indoor_world.is_in_room(helper, l_hid, l_rid):
			return false
		var l_uid := String(seat_info.get("uid", ""))
		if not l_uid.is_empty():
			var same_r: Dictionary = k.indoor_world.sit_for(k, helper, l_uid, -1, "sit", "", false)
			if bool(same_r.get("ok", false)):
				_companion_seated_indoor = true
				return true
		var near_r: Dictionary = k.indoor_world.sit_for(k, helper, "", -1, "sit", "", false)
		if bool(near_r.get("ok", false)):
			_companion_seated_indoor = true
			return true
		return false

	# Outdoor side-by-side seat search within 3.5m of leader's seat!
	if k._is_resident_indoors(leader) or k._is_resident_indoors(helper) or k.autonomy == null or k.world_props == null or k.is_resident_swimming(helper):
		return false
	var b: Variant = k.get_resident_actor(helper)
	if not _outdoor_actor_ready(k, helper, b):
		return false
	var l_anchor: Vector3 = seat_info.get("anchor_pos", k.get_resident_actor(leader).current_anchor_pos) as Vector3
	var l_pid := String(seat_info.get("pid", seat_info.get("uid", "")))
	if l_pid.contains(":"):
		l_pid = l_pid.get_slice(":", 0)
	var chosen_pid := ""
	var chosen_seat: Dictionary = {}
	var chosen_plaza := false
	if l_pid == "plaza_garden_bench" and k.world_props.has_method("get_plaza_bench_info"):
		var pb_inf: Dictionary = k.world_props.call("get_plaza_bench_info") as Dictionary
		var s_pb: Dictionary = k.autonomy.resolve_free_plaza_bench_seat(k.world_props.catalog, pb_inf, b.current_anchor_pos, helper)
		if not s_pb.is_empty():
			chosen_pid = l_pid
			chosen_seat = s_pb
			chosen_plaza = true
	elif not l_pid.is_empty() and k.tile_map.placements.has(l_pid):
		var s_same: Dictionary = k.autonomy.resolve_free_outdoor_seat(k.db, k.world_props.catalog, k.tile_map, k.tile_map.placements[l_pid] as Dictionary, b.current_anchor_pos, helper)
		if not s_same.is_empty():
			chosen_pid = l_pid
			chosen_seat = s_same
	if chosen_seat.is_empty():
		var cands: Array[Dictionary] = k.autonomy._collect_outdoor_seat_candidates(helper, l_anchor, k.tile_map, k.tile_nav, k.db, k.world_props, 3.5)
		if not cands.is_empty():
			chosen_pid = String(cands[0]["pid"])
			chosen_seat = cands[0]["seat"] as Dictionary
			chosen_plaza = (chosen_pid == "plaza_garden_bench")
	if chosen_seat.is_empty():
		return false
	var stand_p: Vector3 = chosen_seat.get("stand_front_pos", chosen_seat.get("anchor_pos", l_anchor)) as Vector3
	var stand_c := Tile.world_to_cell(stand_p.x, stand_p.z)
	if b.current_anchor_pos.distance_to(stand_p) <= 1.25:
		return _seat_helper_outdoor(k, chosen_pid, chosen_seat)
	var act := {
		"kind": "team_sit_outdoor",
		"pid": chosen_pid,
		"is_plaza_bench": chosen_plaza,
		"seat": chosen_seat,
		"team_gen": _gen,
		"stand_pos": stand_p,
		"face_pos": chosen_seat.get("anchor_pos", stand_p),
		"reach_m": 0.95,
	}
	_walk(k, stand_c, stand_p, act)
	return _route > 0


func _seat_helper_outdoor(k: Node, pid: String, seat: Dictionary) -> bool:
	var b: Variant = k.get_resident_actor(helper)
	if not _outdoor_actor_ready(k, helper, b):
		return false
	if helper == "clover":
		k._take_seat(seat, false, false)
		_companion_seated = true
		return true
	var ok: bool = k.autonomy.seat_resident_at_outdoor_socket(helper, b, pid, seat, k.world_props, k.tile_map)
	if ok:
		_companion_seated = true
		b.show_pixel_bubble("tea", "", 2.4)
	return ok


func on_leader_stand(k: Node, cid: String) -> void:
	if cid.strip_edges().to_lower() != leader:
		return
	_clear_companion_seat(k)


func arrive(k: Node, cid: String, action: Dictionary) -> void:
	if cid != current(k) or action.get("team_gen", -1) != _gen:
		return
	var akind := String(action.get("kind", ""))
	if k._is_resident_indoors(leader) or k._is_resident_indoors(helper):
		return
	if akind == "team_pickup":
		var cell: Vector2i = action.cell
		var p: Dictionary = k.tile_map.get_ground_placement_at(cell.x, cell.y)
		if not _eligible(p):
			return
		k.execute_resident_pickup(cid, cell, action.expected_pid)
		return
	if akind == "team_water":
		if not _has_watering_can(k, cid):
			return
		var wcell: Vector2i = action.cell
		var wp_d: Dictionary = k.tile_map.get_ground_placement_at(wcell.x, wcell.y)
		if wp_d.is_empty() or String(wp_d.get("id", "")) != String(action.get("expected_pid", "")):
			return
		var wmd: Dictionary = (wp_d.get("meta", {}) as Dictionary) if (wp_d.get("meta") is Dictionary) else {}
		if bool(wp_d.get("locked", false)) or bool(wmd.get("locked", false)):
			return
		var wkind := String(wp_d.get("kind", ""))
		var w_res: Dictionary = k.session.commit_op(cid, "team_water_cell", func() -> Dictionary:
			if wkind == "crop":
				return k.farming.water_crop_area(wcell, k.tile_map, false, cid)
			if wkind == "flower":
				return k.flora_genetics.water_flower_area(wcell, k.tile_map, false, cid)
			return {"ok": false, "reason": "nothing_to_water"}
		, "", {}, true, PackedStringArray(["tile_map", "farming", "flora_genetics"]))
		if bool(w_res.get("ok", false)):
			var h_act: Variant = k.get_resident_actor(cid)
			var wpos: Vector3 = k.tile_map.cell_center_world(wcell.x, wcell.y)
			if h_act != null and is_instance_valid(h_act):
				h_act.play_tool_action("water_can", wpos)
				h_act.show_pixel_bubble("sparkle", "", 2.0)
			if k.has_method("_play_world_foley"):
				k.call("_play_world_foley", "water_pour")
			if k.world_props != null:
				k.world_props.sync_active_props(Tile.cell_to_acre(wcell.x, wcell.y), 1, true)
		return
	if akind == "team_harvest":
		var hcell: Vector2i = action.cell
		var hp_d: Dictionary = k.tile_map.get_ground_placement_at(hcell.x, hcell.y)
		var hmd: Dictionary = (hp_d.get("meta", {}) as Dictionary) if (hp_d.get("meta") is Dictionary) else {}
		if hp_d.is_empty() or String(hp_d.get("id", "")) != String(action.get("expected_pid", "")) or String(hp_d.get("kind", "")) != "crop" or int(hmd.get("stage", 0)) < 3 or bool(hp_d.get("locked", false)) or bool(hmd.get("locked", false)):
			return
		var h_pk: Variant = k.get_resident_pockets(cid)
		if h_pk == null:
			return
		var h_res: Dictionary = k.session.commit_op(cid, "team_harvest_crop", func() -> Dictionary:
			return k.farming.harvest_crop_at(hcell, k.tile_map, h_pk, null, false, k.is_currently_raining())
		, "", {}, false, PackedStringArray(["tile_map", "farming", "residents"]))
		if bool(h_res.get("ok", false)):
			var h_act2: Variant = k.get_resident_actor(cid)
			var hpos: Vector3 = k.tile_map.cell_center_world(hcell.x, hcell.y)
			if h_act2 != null and is_instance_valid(h_act2):
				h_act2.play_tool_action("pluck_harvest", hpos)
				h_act2.show_pixel_bubble("sparkle", "", 2.0)
			if k.world_props != null:
				k.world_props.sync_active_props(Tile.cell_to_acre(hcell.x, hcell.y), 1, true)
		return
	if akind == "team_companion_fish":
		if k.fishing == null or not k.fishing.is_resident_casting(leader):
			return
		var wc_f: Vector2i = action.get("water_cell", Vector2i(-1, -1)) as Vector2i
		if wc_f.x < 0:
			return
		_enter_companion_fishing_pose(k, k.tile_map.cell_center_world(wc_f.x, wc_f.y), wc_f)
		return
	if akind == "team_sit_outdoor":
		var l_act: Variant = k.get_resident_actor(leader)
		if l_act == null or not is_instance_valid(l_act) or not l_act.is_seated_or_seating():
			return
		var spid := String(action.get("pid", ""))
		var live_seat: Dictionary = {}
		var h_act_s: Variant = k.get_resident_actor(cid)
		var hint_s: Vector3 = h_act_s.current_anchor_pos if (h_act_s != null and is_instance_valid(h_act_s)) else Vector3.ZERO
		if bool(action.get("is_plaza_bench", false)) and k.world_props != null and k.world_props.has_method("get_plaza_bench_info"):
			live_seat = k.autonomy.resolve_free_plaza_bench_seat(k.world_props.catalog, k.world_props.call("get_plaza_bench_info") as Dictionary, hint_s, cid)
		elif k.tile_map.placements.has(spid):
			live_seat = k.autonomy.resolve_free_outdoor_seat(k.db, k.world_props.catalog, k.tile_map, k.tile_map.placements[spid] as Dictionary, hint_s, cid)
		if not live_seat.is_empty():
			_seat_helper_outdoor(k, spid, live_seat)


func tick(k: Node, delta: float) -> void:
	if helper.is_empty():
		return
	if current(k).is_empty():
		finish(k)
		return
	if k._is_resident_indoors(leader):
		_clear_companion_fishing(k)
		_cancel_route(k)
		_drops.clear()
		_tasks.clear()
		return
	if _companion_fishing:
		var l_casting: bool = k.fishing != null and k.fishing.is_resident_casting(leader)
		var la_f: Variant = k.get_resident_actor(leader)
		var ha_f: Variant = k.get_resident_actor(helper)
		var far_f: bool = (la_f == null or ha_f == null or la_f.current_anchor_pos.distance_to(ha_f.current_anchor_pos) > 9.0)
		if not l_casting or far_f:
			_clear_companion_fishing(k)
		else:
			return
	if _companion_seated:
		var la_s: Variant = k.get_resident_actor(leader)
		var ha_s: Variant = k.get_resident_actor(helper)
		var leader_still_seated: bool = la_s != null and is_instance_valid(la_s) and la_s.is_seated_or_seating()
		var far_s: bool = (la_s == null or ha_s == null or la_s.current_anchor_pos.distance_to(ha_s.current_anchor_pos) > 5.0)
		if not leader_still_seated or far_s:
			_clear_companion_seat(k)
		else:
			return
	_delay -= delta
	if _delay > 0.0:
		return
	_delay = 0.55
	if k.ui_root.is_input_blocked() or k.is_resident_swimming(leader) or k.is_resident_swimming(helper):
		return
	var mv: Variant = k.player_controller.get_mover(helper)
	if mv != null and mv.has_active_execution():
		if mv.active_execution_id == _route:
			if _collecting:
				return
		elif mv.source != "autonomy":
			return
	if k.indoor_world.is_indoors(helper):
		if not k.indoor_world.exit_home_for(k, helper, true).ok:
			return
	if k.autonomy.is_partner_in_cabin(helper):
		k.autonomy.emerge_partner_from_cabin(helper, k.world_props)
	if k._is_resident_indoors(helper):
		return
	var a: Variant = k.get_resident_actor(leader)
	var b: Variant = k.get_resident_actor(helper)
	if not _outdoor_actor_ready(k, leader, a) or not _outdoor_actor_ready(k, helper, b):
		return
	var dest: Vector3 = a.current_anchor_pos
	var center := Tile.world_to_cell(dest.x, dest.z)
	while not _tasks.is_empty():
		var tjob: Dictionary = _tasks.pop_front()
		var tc: Vector2i = tjob["cell"] as Vector2i
		var tk_kind := String(tjob["kind"])
		var t_pid := String(tjob["pid"])
		var live_p: Dictionary = k.tile_map.get_ground_placement_at(tc.x, tc.y)
		if tc.distance_squared_to(center) > WORK_RADIUS_SQ or String(live_p.get("id", "")) != t_pid:
			continue
		var live_md: Dictionary = (live_p.get("meta", {}) as Dictionary) if (live_p.get("meta") is Dictionary) else {}
		if bool(live_p.get("locked", false)) or bool(live_md.get("locked", false)):
			continue
		if tk_kind == "team_water" and not _has_watering_can(k, helper):
			continue
		var adj_t: Vector2i = k._find_adjacent_walkable_cell(tc, b.current_anchor_pos)
		if adj_t.x < 0:
			continue
		var stand_t: Vector3 = k.tile_map.cell_center_world(adj_t.x, adj_t.y)
		var face_t: Vector3 = k.tile_map.cell_center_world(tc.x, tc.y)
		var act_t := {
			"kind": tk_kind,
			"expected_pid": t_pid,
			"cell": tc,
			"team_gen": _gen,
			"stand_pos": stand_t,
			"face_pos": face_t,
			"reach_m": 1.35,
		}
		_walk(k, adj_t, stand_t, act_t)
		return
	while not _drops.is_empty():
		var job: Dictionary = _drops.pop_front()
		var c: Vector2i = job.cell
		if c.distance_squared_to(center) > WORK_RADIUS_SQ or k.tile_map.get_ground_placement_at(c.x, c.y).get("id", "") != job.pid:
			continue
		var spot: Vector3 = k.tile_map.cell_center_world(c.x, c.y)
		var reach := 2.65 if absf(b.current_anchor_pos.y - spot.y) < 0.5 else 0.35
		var act := {"kind": "team_pickup", "expected_pid": job.pid, "cell": c, "team_gen": _gen,
			"stand_pos": spot, "face_pos": spot, "reach_m": reach}
		_walk(k, c, spot, act)
		return
	if dest.distance_to(b.current_anchor_pos) <= FOLLOW_DISTANCE:
		_cancel_route(k)
		return
	if mv != null and mv.has_active_execution() and mv.active_execution_id == _route and _goal.distance_squared_to(center) <= 9:
		return
	var next: Vector2i = k._find_adjacent_walkable_cell(center, b.current_anchor_pos)
	if next.x >= 0:
		_walk(k, next, k.tile_map.cell_center_world(next.x, next.y), {})


func _walk(k: Node, cell: Vector2i, target: Vector3, action: Dictionary) -> void:
	if helper == "clover" and k.hero_life.walking:
		k.hero_life.interrupt(k, true)
	var pos: Vector3 = k.get_resident_actor(helper).current_anchor_pos
	var result: Dictionary = k.command_resident_walk(helper, target, pos.distance_to(target) > 8.0, "player", action, {"team": true})
	if result.ok:
		_goal = cell
		_route = result.execution_id
		_collecting = not action.is_empty()
	else:
		_delay = 2.0
