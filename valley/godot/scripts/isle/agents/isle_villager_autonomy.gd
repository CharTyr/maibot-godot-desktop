extends RefCounted
class_name IsleVillagerAutonomy
## Pure-runtime deterministic offline daily living loop for island residents (NO save module!).
## Enforces Opus Invariant #5 (`control_gen` priority hierarchy: player 3 > agent 2 > autonomy 1):
##   - Every claim bumps `gen`; stale async completions are dropped cleanly
##   - External AI lease acquisition seamlessly pauses autonomy; lease release/expiry immediately
##     hands back control & re-plans from current clock hour!
##   - Living island autonomy:
##       * IsleTileNav A* pathfinding across dry land, bridges & ramps
##       * Outdoor Seat Affordance (walk via A*, sit on chairs/benches w/ cozy handheld prop, stand cleanly!)
##       * Weather & Time-of-Day Handheld Props (rain umbrellas, dry dusk/night strolling hand lanterns)
##       * Friendly Proximity Wave to Clover (2.8m, 45s CD) + Peer Social Encounters (2.6m, 35s pair CD)
##       * Periodic Contextual 3D Stepped Wish Cloud Daydreams (~30s idle cadence: wish:lamp/soup/seat/star/fish/flower/fire)

const Seating = preload("res://scripts/isle/world/isle_seating.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleTileNavScript = preload("res://scripts/isle/world/isle_tile_nav.gd")
const IsleRngScript = preload("res://scripts/isle/core/isle_rng.gd")

const PRIO_AUTONOMY: int = 1
const PRIO_AGENT: int = 2
const PRIO_PLAYER: int = 3

const ACTIVITIES := [
	{"id": "stroll_plaza", "label": "正在广场悠闲漫步", "short": "广场漫步", "bubble": "music"},
	{"id": "fish_bank", "label": "正在溪畔悠闲垂钓", "short": "溪畔垂钓", "bubble": "fish"},
	{"id": "water_garden", "label": "正在照料庭院花草", "short": "照料花草", "bubble": "flower"},
	{"id": "sip_tea", "label": "正在阳光下惬意品茶", "short": "窗边品茶", "bubble": "coffee"},
	{"id": "hum_tune", "label": "正在轻轻哼唱岛歌", "short": "哼唱岛歌", "bubble": "music"},
	{"id": "gaze_sky", "label": "正在仰望海岛云影", "short": "海边望云", "bubble": "star"},
]

const COZY_SEAT_PROPS: Array[String] = ["tea_cup", "coffee_cup", "book", "croissant"]
const GREET_BUBBLES: Array[String] = ["happy", "heart", "sparkle", "music"]
const PEER_BUBBLE_PAIRS := [
	["chat", "happy"],
	["music", "heart"],
	["coffee", "happy"],
	["happy", "music"],
]

# control[vid] = {owner: "autonomy"|"agent"|"player", prio: int, gen: int, player_gen: int, agent_leases: {lease_id: gen}}
var control: Dictionary = {}
# plans[vid] = {day_key, slot_hour, activity, target_cell, waypoint_timer, mode, path_wps, path_idx, seat_pid, ...}
var plans: Dictionary = {}
var _tick_accum: float = 0.0

# Outdoor seat occupancy & social/weather state (pure runtime, never saved!)
var _occupied_seats: Dictionary = {} # pid -> cid
var _villager_seat: Dictionary = {} # cid -> pid
var _pair_social_cds: Dictionary = {} # "cid_a|cid_b" -> remaining_sec
var _greet_cds: Dictionary = {} # cid -> remaining_sec
var _cached_nav: IsleTileNavScript = null
var _bound_nav: IsleTileNavScript = null
var _bound_player: ValleyResidentActor = null
var _bound_db: Variant = null
var _bound_catalog: Variant = null
var _last_world_props: Variant = null
var _last_villagers: Variant = null
var _last_tile_map: IsleTileMapScript = null
var _last_is_raining: bool = false
var _last_hour_f: float = 10.0


func bind_world_context(
	p_tile_nav: IsleTileNavScript = null,
	p_player_actor: ValleyResidentActor = null,
	p_db: Variant = null,
	p_catalog: Variant = null
) -> void:
	_bound_nav = p_tile_nav
	_bound_player = p_player_actor
	_bound_db = p_db
	_bound_catalog = p_catalog


func reset_runtime() -> void:
	control.clear()
	plans.clear()
	_occupied_seats.clear()
	_villager_seat.clear()
	_pair_social_cds.clear()
	_greet_cds.clear()
	_tick_accum = 0.0
	_cached_nav = null
	_last_is_raining = false
	_last_hour_f = 10.0


static func _prio_for(owner: String) -> int:
	if owner == "player": return PRIO_PLAYER
	if owner == "agent": return PRIO_AGENT
	return PRIO_AUTONOMY


func _ensure_ctrl(cid: String) -> Dictionary:
	if not control.has(cid):
		control[cid] = {"owner": "autonomy", "prio": PRIO_AUTONOMY, "gen": 0, "player_gen": -1, "agent_leases": {}}
	return control[cid] as Dictionary


func _release_seat_booking_for(cid: String, stand_actor: bool = false, world_props: Variant = null, tile_map: IsleTileMapScript = null) -> void:
	if not _villager_seat.has(cid):
		return
	var pid := String(_villager_seat[cid])
	_villager_seat.erase(cid)
	if String(_occupied_seats.get(pid, "")) == cid:
		_occupied_seats.erase(pid)
	var p := plans.get(cid, {}) as Dictionary
	if not p.is_empty():
		var stand_pos: Vector3 = p.get("seat_stand_pos", Vector3.ZERO) as Vector3
		var was_seated := String(p.get("mode", "")) == "seated"
		p["seat_pid"] = ""
		p["seat_prop"] = ""
		p["seat_timer"] = 0.0
		if was_seated or String(p.get("mode", "")) == "walk_to_seat":
			p["mode"] = "idle"
			p["waypoint_timer"] = 1.6
		plans[cid] = p
		if stand_actor and was_seated:
			var wp: Variant = world_props if world_props != null else _last_world_props
			if wp != null and wp.has_method("get_npc_actor"):
				var actor: ValleyResidentActor = wp.call("get_npc_actor", cid) as ValleyResidentActor
				if actor != null and is_instance_valid(actor):
					actor.unequip_handheld_prop(false)
					var tm := tile_map if tile_map != null else _last_tile_map
					if stand_pos == Vector3.ZERO and tm != null:
						var c := IsleTileMapScript.world_to_cell(actor.current_anchor_pos.x, actor.current_anchor_pos.z)
						stand_pos = tm.cell_center_world(c.x, c.y)
					actor.stand_up_to(stand_pos, false)
					_apply_weather_time_prop_for_actor(cid, actor, p, _bound_catalog)


func is_furniture_occupied(pid: String) -> bool:
	return _occupied_seats.has(pid) or (is_instance_valid(_bound_player) and _bound_player.occupied_socket_uid.begins_with(pid + ":"))


func evict_seat(pid: String, world_props: Variant = null, tile_map: IsleTileMapScript = null) -> bool:
	## Safely stands up & releases any autonomous villager currently sitting on or walking to outdoor seat `pid`.
	if not _occupied_seats.has(pid):
		return false
	var cid := String(_occupied_seats[pid])
	_release_seat_booking_for(cid, true, world_props, tile_map)
	return true


func _recompute_effective_owner(cid: String, cur: Dictionary, clock_hour: int, day_key: int, world_seed: int, tile_map: IsleTileMapScript) -> void:
	var prev_owner := String(cur.get("owner", "autonomy"))
	var next_owner := "autonomy"
	var next_prio := PRIO_AUTONOMY
	if int(cur.get("player_gen", -1)) >= 0:
		next_owner = "player"
		next_prio = PRIO_PLAYER
	elif not (cur.get("agent_leases", {}) as Dictionary).is_empty():
		next_owner = "agent"
		next_prio = PRIO_AGENT
	cur["owner"] = next_owner
	cur["prio"] = next_prio
	cur["gen"] = int(cur.get("gen", 0)) + 1
	control[cid] = cur
	if next_owner == "autonomy" and prev_owner != "autonomy":
		_plan_for_hour(cid, day_key, clock_hour, world_seed, tile_map)


func claim(vid: String, owner: String, lease_id: String = "") -> Dictionary:
	var cid := vid.strip_edges().to_lower()
	var req_p := _prio_for(owner)
	var cur := _ensure_ctrl(cid)
	var next_gen := int(cur.get("gen", 0)) + 1
	if owner == "player":
		cur["player_gen"] = next_gen
		cur["owner"] = "player"
		cur["prio"] = PRIO_PLAYER
		cur["gen"] = next_gen
		control[cid] = cur
		return {"ok": true, "owner": "player", "gen": next_gen}
	if owner == "agent":
		var lid := lease_id if not lease_id.is_empty() else "__default_agent__"
		var leases: Dictionary = (cur.get("agent_leases", {}) as Dictionary).duplicate()
		leases[lid] = next_gen
		cur["agent_leases"] = leases
		cur["gen"] = next_gen
		if int(cur.get("player_gen", -1)) < 0:
			cur["owner"] = "agent"
			cur["prio"] = PRIO_AGENT
			control[cid] = cur
			_release_seat_booking_for(cid, true)
			return {"ok": true, "owner": "agent", "gen": next_gen, "lease_id": lid}
		# Player holds higher priority right now; lease is still tracked so player release falls back to agent!
		control[cid] = cur
		return {"ok": false, "queued_under_player": true, "owner": "player", "gen": next_gen, "lease_id": lid}
	if req_p < int(cur.get("prio", PRIO_AUTONOMY)):
		return {"ok": false, "owner": String(cur["owner"]), "gen": int(cur["gen"])}
	cur["owner"] = "autonomy"
	cur["prio"] = PRIO_AUTONOMY
	cur["gen"] = next_gen
	control[cid] = cur
	return {"ok": true, "owner": "autonomy", "gen": next_gen}


func release(vid: String, owner: String, gen: int = -1, clock_hour: int = 10, day_key: int = 0, world_seed: int = 101, tile_map: IsleTileMapScript = null, lease_id: String = "") -> bool:
	var cid := vid.strip_edges().to_lower()
	if not control.has(cid):
		return false
	var cur := control[cid] as Dictionary
	if owner == "player":
		var pgen := int(cur.get("player_gen", -1))
		if pgen < 0:
			return false
		if gen >= 0 and pgen != gen:
			return false
		cur["player_gen"] = -1
		_recompute_effective_owner(cid, cur, clock_hour, day_key, world_seed, tile_map)
		return true
	if owner == "agent":
		var leases: Dictionary = (cur.get("agent_leases", {}) as Dictionary).duplicate()
		if leases.is_empty():
			return false
		if not lease_id.is_empty():
			if not leases.has(lease_id):
				return false
			if gen >= 0 and int(leases[lease_id]) != gen:
				return false
			leases.erase(lease_id)
		elif gen >= 0:
			var matched_k := ""
			for lk in leases.keys():
				if int(leases[lk]) == gen:
					matched_k = String(lk); break
			if matched_k.is_empty():
				return false
			leases.erase(matched_k)
		else:
			if leases.has("__default_agent__"):
				leases.erase("__default_agent__")
			else:
				leases.clear()
		cur["agent_leases"] = leases
		_recompute_effective_owner(cid, cur, clock_hour, day_key, world_seed, tile_map)
		return true
	return false


func is_gen_current(vid: String, gen: int) -> bool:
	var cid := vid.strip_edges().to_lower()
	return int((control.get(cid, {}) as Dictionary).get("gen", -1)) == gen


func get_owner(vid: String) -> String:
	var cid := vid.strip_edges().to_lower()
	return String((control.get(cid, {}) as Dictionary).get("owner", "autonomy"))


func get_activity_label(vid: String, compact: bool = false) -> String:
	var cid := vid.strip_edges().to_lower()
	var p := plans.get(cid, {}) as Dictionary
	if String(p.get("mode", "")) == "seated":
		return "静坐小憩" if compact else "正在户外椅凳上惬意小憩"
	var act: Dictionary = p.get("activity", ACTIVITIES[0]) as Dictionary
	return String(act.get("short" if compact else "label", "广场漫步"))


func on_agent_lease_acquired(vid: String, lease_id: String = "") -> int:
	var r := claim(vid, "agent", lease_id)
	return int(r.get("gen", -1))


func on_agent_lease_ended(vid: String, clock_hour: int, day_key: int, world_seed: int, tile_map: IsleTileMapScript, lease_id: String = "") -> bool:
	return release(vid, "agent", -1, clock_hour, day_key, world_seed, tile_map, lease_id)


func sync_weather_and_time_props(
	is_raining: bool,
	hour_f: float,
	catalog: Variant,
	world_props: Variant = null,
	villagers: Variant = null
) -> void:
	## Auto-equips rain umbrellas during rain and glowing hand lanterns on dry evenings (18:30–05:30)
	## for non-seated autonomous outdoor villagers.
	_last_is_raining = is_raining
	_last_hour_f = hour_f
	if catalog != null:
		_bound_catalog = catalog
	var wp: Variant = world_props if world_props != null else _last_world_props
	var vil: Variant = villagers if villagers != null else _last_villagers
	if wp == null or vil == null or not wp.has_method("get_npc_actor"):
		return
	var ros: Dictionary = vil.get("roster") as Dictionary
	for vid_k in ros.keys():
		var cid := String(vid_k).strip_edges().to_lower()
		if get_owner(cid) != "autonomy":
			continue
		if wp.has_method("is_concert_spectator") and bool(wp.call("is_concert_spectator", cid)):
			continue
		var actor: ValleyResidentActor = wp.call("get_npc_actor", cid) as ValleyResidentActor
		if actor == null or not is_instance_valid(actor):
			continue
		var p := plans.get(cid, {}) as Dictionary
		if p.is_empty():
			continue
		_apply_weather_time_prop_for_actor(cid, actor, p, _bound_catalog)
		plans[cid] = p


func _apply_weather_time_prop_for_actor(cid: String, actor: ValleyResidentActor, p: Dictionary, cat_ref: Variant) -> void:
	if String(p.get("mode", "")) == "seated":
		return
	var desired := ""
	if _last_is_raining:
		desired = "umbrella"
	elif _last_hour_f >= 18.5 or _last_hour_f < 5.5:
		desired = "hand_lantern"
	var prev := String(p.get("weather_prop", ""))
	if desired == prev:
		if desired.is_empty() or actor.equipped_prop_id == desired:
			return
	if desired.is_empty():
		if actor.equipped_prop_id in ["umbrella", "hand_lantern"]:
			actor.unequip_handheld_prop(false)
		p["weather_prop"] = ""
	else:
		if cat_ref != null:
			var res := actor.equip_handheld_prop(cat_ref, desired)
			if bool(res.get("ok", false)):
				if desired == "umbrella":
					actor.set_meta("auto_rain_umbrella", true)
				p["weather_prop"] = desired
		else:
			p["weather_prop"] = desired


func _resolve_nav(tile_map: IsleTileMapScript, passed_nav: Variant) -> IsleTileNavScript:
	var nav: IsleTileNavScript = passed_nav as IsleTileNavScript if passed_nav is IsleTileNavScript else _bound_nav
	if nav == null:
		if _cached_nav == null or _cached_nav.tile_map != tile_map:
			_cached_nav = IsleTileNavScript.new()
			_cached_nav.setup(tile_map)
		nav = _cached_nav
	if nav != null and tile_map != null and (nav.built_revision != tile_map.terrain_revision or nav._built_nav_revision != tile_map.nav_revision):
		nav._ensure_synced()
	return nav


func _can_npc_step_to(actor: ValleyResidentActor, tile_map: IsleTileMapScript, cur_p: Vector3, next_p: Vector3) -> bool:
	if tile_map == null:
		return true
	var r_m := 0.36
	var cur_c := IsleTileMapScript.world_to_cell(cur_p.x, cur_p.z)
	var cur_c_ok := tile_map.get_walkable_land(cur_c.x, cur_c.y)
	for off in [Vector2.ZERO, Vector2(r_m, 0.0), Vector2(-r_m, 0.0), Vector2(0.0, r_m), Vector2(0.0, -r_m)]:
		var c := IsleTileMapScript.world_to_cell(next_p.x + off.x, next_p.z + off.y)
		if not tile_map.get_walkable_land(c.x, c.y):
			return false
		if cur_c_ok and c != cur_c:
			var sv := c - cur_c
			if absi(sv.x) <= 1 and absi(sv.y) <= 1 and (sv.x == 0 or sv.y == 0):
				if String(IsleTileNavScript.can_step_between_cells(tile_map, cur_c, c, false)).is_empty():
					return false
	if actor != null and actor.is_inside_tree():
		var w3d := actor.get_world_3d()
		if w3d != null and w3d.direct_space_state != null:
			var cur_solid_ok := ValleyPhysicsContract._is_capsule_free_at(w3d.direct_space_state, cur_p, r_m - 0.04, 1.76)
			if cur_solid_ok and not ValleyPhysicsContract._is_capsule_free_at(w3d.direct_space_state, next_p, r_m, 1.76):
				return false
	return true


static func _is_outdoor_seat_placement(entry: Dictionary, db_ref: Variant) -> bool:
	if String(entry.get("kind", "")) != "furniture":
		return false
	var iid := String(entry.get("item_id", "")).strip_edges().to_lower()
	if iid.is_empty():
		return false
	if db_ref != null and db_ref.has_method("item_has_tag"):
		if bool(db_ref.call("item_has_tag", iid, "seat")) or bool(db_ref.call("item_has_tag", iid, "chair")):
			return true
	for kw in ["chair", "bench", "sofa", "stool", "throne", "settee", "seat"]:
		if iid.find(kw) >= 0:
			return true
	return false


func _find_nearby_outdoor_seat(
	cid: String,
	actor_pos: Vector3,
	tile_map: IsleTileMapScript,
	nav: IsleTileNavScript,
	db_ref: Variant,
	rng: Variant
) -> Dictionary:
	if tile_map == null or nav == null:
		return {}
	var cands: Array[Dictionary] = []
	for pid_k in tile_map.placements.keys():
		var pid := String(pid_k)
		if is_furniture_occupied(pid):
			continue
		var entry := tile_map.placements[pid] as Dictionary
		if not _is_outdoor_seat_placement(entry, db_ref):
			continue
		var cx := int(entry.get("cx", 0))
		var cz := int(entry.get("cz", 0))
		var w := maxi(1, int(entry.get("w", 1)))
		var h := maxi(1, int(entry.get("h", 1)))
		var sx := IsleTileMapScript.ORIGIN_X + (float(cx) + float(w) * 0.5) * IsleTileMapScript.TILE_SIZE_M
		var sz := IsleTileMapScript.ORIGIN_Z + (float(cz) + float(h) * 0.5) * IsleTileMapScript.TILE_SIZE_M
		var dist := Vector2(sx - actor_pos.x, sz - actor_pos.z).length()
		if dist > 16.0:
			continue
		# Find an adjacent walkable stand-front cell around the seat footprint
		var rot_d := posmod(int(entry.get("rot", 0)), 360)
		var pref_dir := Vector2i(0, 1)
		if rot_d == 90: pref_dir = Vector2i(1, 0)
		elif rot_d == 180: pref_dir = Vector2i(0, -1)
		elif rot_d == 270: pref_dir = Vector2i(-1, 0)
		var probe_cells: Array[Vector2i] = []
		var front_c := Vector2i(cx + w / 2, cz + h / 2) + pref_dir
		probe_cells.append(front_c)
		var card_dirs: Array[Vector2i] = [Vector2i(0, 1), Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, -1)]
		for dd in card_dirs:
			var pc := Vector2i(cx + w / 2, cz + h / 2) + dd
			if not probe_cells.has(pc):
				probe_cells.append(pc)
		var best_stand_c := Vector2i(-1, -1)
		for pc in probe_cells:
			if nav.is_walkable(pc.x, pc.y) and tile_map.get_height(pc.x, pc.y) == tile_map.get_height(cx, cz):
				best_stand_c = pc
				break
		if best_stand_c.x < 0:
			continue
		var seat := Seating.outdoor(db_ref, _bound_catalog, tile_map, entry, actor_pos)
		cands.append({
			"pid": pid,
			"stand_cell": best_stand_c,
			"stand_pos": tile_map.cell_center_world(best_stand_c.x, best_stand_c.y),
			"seat": seat,
			"dist": dist,
		})
	if cands.is_empty():
		return {}
	cands.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["dist"]) < float(b["dist"]))
	var pick_n := mini(3, cands.size())
	var chosen := cands[rng.randi_range(0, pick_n - 1)]
	var path_res := nav.find_path_world(actor_pos, chosen["stand_pos"] as Vector3, false, false)
	if not bool(path_res.get("ok", false)):
		return {}
	chosen["path_wps"] = path_res.get("waypoints", [])
	return chosen


func _pick_contextual_wish(cid: String, p: Dictionary, clock_hour: int, rng: Variant) -> String:
	var pool: Array[String] = []
	if _last_is_raining:
		pool = ["wish:soup", "wish:fire", "wish:lamp", "wish:seat"]
	elif clock_hour >= 18 or clock_hour < 6:
		pool = ["wish:lamp", "wish:star", "wish:fire", "wish:soup"]
	else:
		var act_id := String((p.get("activity", {}) as Dictionary).get("id", ""))
		if act_id == "fish_bank":
			pool = ["wish:fish", "wish:seat", "wish:soup"]
		elif act_id == "water_garden":
			pool = ["wish:flower", "wish:seat", "wish:star"]
		else:
			pool = ["wish:seat", "wish:soup", "wish:flower", "wish:star", "wish:lamp"]
	return pool[rng.randi_range(0, pool.size() - 1)]


func _plan_for_hour(cid: String, day_key: int, clock_hour: int, world_seed: int, tile_map: IsleTileMapScript) -> void:
	var rng := IsleRngScript.for_stream(world_seed, "routine_%s" % cid, day_key * 24 + posmod(clock_hour, 24))
	var act: Dictionary = ACTIVITIES[rng.randi_range(0, ACTIVITIES.size() - 1)]
	var target := Vector2i(56, 63)
	if tile_map != null:
		var po := tile_map.get_plaza_origin()
		for _i in range(24):
			var tx := clampi(po.x + rng.randi_range(-12, 14), 10, IsleTileMapScript.WIDTH - 12)
			var tz := clampi(po.y + rng.randi_range(-8, 12), 12, IsleTileMapScript.HEIGHT - 12)
			if tile_map.get_walkable_land(tx, tz):
				target = Vector2i(tx, tz)
				break
	var prev: Dictionary = plans.get(cid, {}) as Dictionary
	var prev_wish_t := float(prev.get("wish_timer", rng.randf_range(16.0, 32.0)))
	var prev_wprop := String(prev.get("weather_prop", ""))
	_release_seat_booking_for(cid, true, _last_world_props, tile_map)
	plans[cid] = {
		"day_key": day_key,
		"slot_hour": clock_hour,
		"activity": act,
		"target_cell": target,
		"waypoint_timer": rng.randf_range(4.0, 8.5),
		"mode": "walk",
		"path_wps": [],
		"path_idx": 0,
		"path_dirty": true,
		"seat_pid": "",
		"seat": {},
		"seat_stand_pos": Vector3.ZERO,
		"seat_timer": 0.0,
		"seat_prop": "",
		"social_timer": 0.0,
		"wish_timer": prev_wish_t,
		"weather_prop": prev_wprop,
		"replan_seq": int(prev.get("replan_seq", 0)) + 1,
	}


func _assign_next_goal(
	cid: String,
	actor: ValleyResidentActor,
	p: Dictionary,
	tile_map: IsleTileMapScript,
	nav: IsleTileNavScript,
	db_ref: Variant,
	day_key: int,
	clock_hour: int,
	world_seed: int
) -> void:
	var seq := int(p.get("replan_seq", 0)) + 1
	var rng := IsleRngScript.for_stream(world_seed, "goal_%s_%d" % [cid, seq], day_key * 24 + posmod(clock_hour, 24))
	# 38% chance to seek an inviting unoccupied outdoor seat/bench nearby!
	if rng.randf() < 0.38:
		var seat_pick := _find_nearby_outdoor_seat(cid, actor.current_anchor_pos, tile_map, nav, db_ref, rng)
		if not seat_pick.is_empty():
			var spid := String(seat_pick["pid"])
			_occupied_seats[spid] = cid
			_villager_seat[cid] = spid
			p["mode"] = "walk_to_seat"
			p["seat_pid"] = spid
			p["seat"] = seat_pick["seat"]
			p["seat_stand_pos"] = seat_pick["stand_pos"]
			p["target_cell"] = seat_pick["stand_cell"]
			p["path_wps"] = seat_pick["path_wps"]
			p["path_idx"] = 0
			p["path_dirty"] = false
			p["replan_seq"] = seq
			return
	# Otherwise pick a fresh reachable stroll target via IsleTileNav A*!
	var po := tile_map.get_plaza_origin()
	var acell := IsleTileMapScript.world_to_cell(actor.current_anchor_pos.x, actor.current_anchor_pos.z)
	var chosen_cell := acell
	var chosen_wps: Array = []
	for attempt in range(18):
		var anchor_c := po if attempt < 10 else acell
		var tx := clampi(anchor_c.x + rng.randi_range(-10, 10), 10, IsleTileMapScript.WIDTH - 12)
		var tz := clampi(anchor_c.y + rng.randi_range(-8, 10), 12, IsleTileMapScript.HEIGHT - 12)
		if not nav.is_walkable(tx, tz) or Vector2i(tx, tz) == acell:
			continue
		var tgt_w := tile_map.cell_center_world(tx, tz)
		var res := nav.find_path_world(actor.current_anchor_pos, tgt_w, false, false)
		if bool(res.get("ok", false)):
			chosen_cell = Vector2i(tx, tz)
			chosen_wps = res.get("waypoints", []) as Array
			break
	p["activity"] = ACTIVITIES[rng.randi_range(0, ACTIVITIES.size() - 1)]
	p["target_cell"] = chosen_cell
	p["mode"] = "walk"
	p["path_wps"] = chosen_wps
	p["path_idx"] = 0
	p["path_dirty"] = false
	p["waypoint_timer"] = rng.randf_range(4.5, 9.0)
	p["replan_seq"] = seq


func _decrement_cooldowns(delta: float) -> void:
	for k in _greet_cds.keys():
		var rem := float(_greet_cds[k]) - delta
		if rem <= 0.0:
			_greet_cds.erase(k)
		else:
			_greet_cds[k] = rem
	for pk in _pair_social_cds.keys():
		var rem_p := float(_pair_social_cds[pk]) - delta
		if rem_p <= 0.0:
			_pair_social_cds.erase(pk)
		else:
			_pair_social_cds[pk] = rem_p


func pause_for_conversation(cid: String, actor: ValleyResidentActor, speaker: ValleyResidentActor) -> void:
	if get_owner(cid) != "autonomy" or not plans.has(cid) or not is_instance_valid(actor):
		return
	var plan: Dictionary = plans[cid]
	if plan.get("mode") not in ["walk", "idle", "social"]:
		return
	actor.end_driven_control()
	actor.face_towards_world_pos(speaker.current_anchor_pos, 4.0)
	plan.mode = "social"
	plan.social_timer = 12.0
	plan.wish_timer = maxf(14.0, plan.get("wish_timer", 0.0))
	_greet_cds[cid] = 45.0


func tick(
	delta: float,
	villagers: Variant,
	world_props: Variant,
	tile_map: IsleTileMapScript,
	clock_hour: int,
	day_key: int,
	world_seed: int,
	tile_nav: Variant = null,
	player_actor: Variant = null,
	db: Variant = null,
	catalog: Variant = null
) -> void:
	if villagers == null or tile_map == null:
		return
	_tick_accum += delta
	_last_world_props = world_props
	_last_villagers = villagers
	_last_tile_map = tile_map
	if db != null:
		_bound_db = db
	elif _bound_db == null and world_props != null:
		_bound_db = world_props.get("db")
	if catalog != null:
		_bound_catalog = catalog
	elif _bound_catalog == null and world_props != null:
		_bound_catalog = world_props.get("catalog")
	var p_actor: ValleyResidentActor = player_actor as ValleyResidentActor if player_actor is ValleyResidentActor else _bound_player
	var nav := _resolve_nav(tile_map, tile_nav)

	_decrement_cooldowns(delta)

	var ros: Dictionary = villagers.get("roster") as Dictionary
	var active_social_actors: Array[Dictionary] = [] # [{cid, actor, p}]

	for vid_k in ros.keys():
		var cid := String(vid_k).strip_edges().to_lower()
		if not control.has(cid):
			control[cid] = {"owner": "autonomy", "prio": PRIO_AUTONOMY, "gen": 1, "player_gen": -1, "agent_leases": {}}
		if get_owner(cid) != "autonomy":
			continue
		if world_props != null and world_props.has_method("is_concert_spectator") and bool(world_props.call("is_concert_spectator", cid)):
			continue
		var p := plans.get(cid, {}) as Dictionary
		if p.is_empty() or int(p.get("day_key", -1)) != day_key or int(p.get("slot_hour", -1)) != clock_hour:
			_plan_for_hour(cid, day_key, clock_hour, world_seed, tile_map)
			p = plans[cid] as Dictionary

		if world_props == null or not world_props.has_method("get_npc_actor"):
			continue
		var actor: ValleyResidentActor = world_props.call("get_npc_actor", cid) as ValleyResidentActor
		if actor == null or not is_instance_valid(actor):
			continue

		var mode := String(p.get("mode", "walk"))

		# 1. Periodic daydream wish cloud (~30s cadence when idle / seated / calm stroll)
		var wish_t := float(p.get("wish_timer", 26.0)) - delta
		if wish_t <= 0.0:
			var wrng := IsleRngScript.for_stream(world_seed, "wish_%s_%d" % [cid, int(_tick_accum)], day_key * 24 + posmod(clock_hour, 24))
			p["wish_timer"] = wrng.randf_range(26.0, 34.0)
			if mode in ["idle", "seated", "walk"]:
				var wish_id := _pick_contextual_wish(cid, p, clock_hour, wrng)
				actor.show_pixel_bubble(wish_id, "", 4.8)
		else:
			p["wish_timer"] = wish_t

		# 2. Friendly proximity wave to Clover (2.8m radius, 45s per-villager cooldown!)
		if p_actor != null and is_instance_valid(p_actor) and mode in ["walk", "idle"]:
			var d_pl := Vector2(p_actor.current_anchor_pos.x - actor.current_anchor_pos.x, p_actor.current_anchor_pos.z - actor.current_anchor_pos.z).length()
			if d_pl <= 2.8 and not _greet_cds.has(cid):
				_greet_cds[cid] = 45.0
				actor.end_driven_control()
				actor.face_towards_world_pos(p_actor.current_anchor_pos, 3.2)
				actor.trigger_greet_hop()
				var gr_em := GREET_BUBBLES[absi(cid.hash() + int(_tick_accum)) % GREET_BUBBLES.size()]
				actor.show_pixel_bubble(gr_em, "", 2.8)
				p["mode"] = "social"
				p["social_timer"] = 1.6
				plans[cid] = p
				continue

		# 3. Mode state machine: seated -> social -> walk_to_seat -> walk -> idle
		if mode == "seated":
			var spid := String(p.get("seat_pid", ""))
			var st_rem := float(p.get("seat_timer", 0.0)) - delta
			if spid.is_empty() or not tile_map.placements.has(spid) or st_rem <= 0.0:
				_release_seat_booking_for(cid, true, world_props, tile_map)
				p = plans[cid] as Dictionary
				_assign_next_goal(cid, actor, p, tile_map, nav, _bound_db, day_key, clock_hour, world_seed)
			else:
				p["seat_timer"] = st_rem
			plans[cid] = p
			continue

		if mode == "social":
			var soc_rem := float(p.get("social_timer", 0.0)) - delta
			if soc_rem <= 0.0:
				p["mode"] = "idle"
				p["waypoint_timer"] = 1.4
			else:
				p["social_timer"] = soc_rem
			plans[cid] = p
			continue

		if mode == "walk_to_seat":
			var spid := String(p.get("seat_pid", ""))
			if spid.is_empty() or not tile_map.placements.has(spid):
				_release_seat_booking_for(cid, false, world_props, tile_map)
				p = plans[cid] as Dictionary
				_assign_next_goal(cid, actor, p, tile_map, nav, _bound_db, day_key, clock_hour, world_seed)
				plans[cid] = p
				continue

		if mode == "walk" or mode == "walk_to_seat":
			if bool(p.get("path_dirty", false)):
				p["path_dirty"] = false
				var tgt_c: Vector2i = p["target_cell"] as Vector2i
				var tgt_w := tile_map.cell_center_world(tgt_c.x, tgt_c.y)
				var pres := nav.find_path_world(actor.current_anchor_pos, tgt_w, false, false)
				if bool(pres.get("ok", false)):
					p["path_wps"] = pres.get("waypoints", []) as Array
					p["path_idx"] = 0
				else:
					# Never straight-line walk through houses, furniture, rivers or cliffs when A* fails!
					if mode == "walk_to_seat":
						_release_seat_booking_for(cid, false, world_props, tile_map)
						p = plans[cid] as Dictionary
					actor.end_driven_control()
					p["path_wps"] = []
					p["path_idx"] = 0
					p["mode"] = "idle"
					p["waypoint_timer"] = 1.2
					p["_blocked_repath"] = false
					plans[cid] = p
					continue

			var wps: Array = p.get("path_wps", []) as Array
			var pidx := int(p.get("path_idx", 0))
			if pidx < wps.size():
				var wp_pos := wps[pidx] as Vector3
				var d2 := Vector2(wp_pos.x - actor.current_anchor_pos.x, wp_pos.z - actor.current_anchor_pos.z)
				var dist := d2.length()
				if dist > 0.32:
					var dir := d2.normalized()
					var spd := 1.48
					var step := minf(dist, spd * delta)
					var next_p := Vector3(actor.current_anchor_pos.x + dir.x * step, 0.0, actor.current_anchor_pos.z + dir.y * step)
					next_p.y = tile_map.world_surface_y(next_p.x, next_p.z)
					if not _can_npc_step_to(actor, tile_map, actor.current_anchor_pos, next_p):
						actor.end_driven_control()
						p["path_wps"] = []
						p["path_idx"] = 0
						if not bool(p.get("_blocked_repath", false)):
							p["_blocked_repath"] = true
							p["path_dirty"] = true
						else:
							if mode == "walk_to_seat":
								_release_seat_booking_for(cid, false, world_props, tile_map)
								p = plans[cid] as Dictionary
							p["mode"] = "idle"
							p["waypoint_timer"] = 1.0
							p["_blocked_repath"] = false
						plans[cid] = p
						continue
					p["_blocked_repath"] = false
					actor.apply_driven_motion(next_p, dir, step, 0.0)
					active_social_actors.append({"cid": cid, "actor": actor, "p": p})
					plans[cid] = p
					continue
				else:
					pidx += 1
					p["path_idx"] = pidx

			if pidx >= wps.size():
				actor.end_driven_control()
				if mode == "walk_to_seat":
					actor.unequip_handheld_prop(false)
					actor.sit_at_socket(p.seat, false)
					var srng := IsleRngScript.for_stream(world_seed, "seat_%s_%d" % [cid, int(p.get("replan_seq", 0))], day_key)
					var cozy_p := COZY_SEAT_PROPS[srng.randi_range(0, COZY_SEAT_PROPS.size() - 1)]
					if _bound_catalog != null:
						actor.equip_handheld_prop(_bound_catalog, cozy_p)
					p["mode"] = "seated"
					p["seat_prop"] = cozy_p
					p["seat_timer"] = srng.randf_range(12.0, 22.0)
				else:
					p["mode"] = "idle"
			plans[cid] = p
			continue

		# Idle wait before picking next stroll / seat goal
		active_social_actors.append({"cid": cid, "actor": actor, "p": p})
		var wt := float(p.get("waypoint_timer", 5.0)) - delta
		if wt <= 0.0:
			var act_d: Dictionary = p.get("activity", ACTIVITIES[0]) as Dictionary
			actor.show_pixel_bubble(String(act_d.get("bubble", "sparkle")), "", 2.4)
			_assign_next_goal(cid, actor, p, tile_map, nav, _bound_db, day_key, clock_hour, world_seed)
		else:
			p["waypoint_timer"] = wt
		plans[cid] = p

	# 4. Peer Social Encounters (two autonomous villagers within 2.6m, 35s pair cooldown!)
	for i in range(active_social_actors.size()):
		var a_rec := active_social_actors[i]
		var cid_a := String(a_rec["cid"])
		var pa := plans.get(cid_a, {}) as Dictionary
		if String(pa.get("mode", "")) == "social":
			continue
		var act_a := a_rec["actor"] as ValleyResidentActor
		for j in range(i + 1, active_social_actors.size()):
			var b_rec := active_social_actors[j]
			var cid_b := String(b_rec["cid"])
			var pb := plans.get(cid_b, {}) as Dictionary
			if String(pb.get("mode", "")) == "social":
				continue
			var act_b := b_rec["actor"] as ValleyResidentActor
			var dist_ab := Vector2(act_a.current_anchor_pos.x - act_b.current_anchor_pos.x, act_a.current_anchor_pos.z - act_b.current_anchor_pos.z).length()
			if dist_ab > 2.6:
				continue
			var pair_key := ("%s|%s" % [cid_a, cid_b]) if cid_a < cid_b else ("%s|%s" % [cid_b, cid_a])
			if _pair_social_cds.has(pair_key):
				continue
			_pair_social_cds[pair_key] = 35.0
			act_a.end_driven_control()
			act_b.end_driven_control()
			act_a.face_towards_world_pos(act_b.current_anchor_pos, 3.0)
			act_b.face_towards_world_pos(act_a.current_anchor_pos, 3.0)
			act_a.trigger_greet_hop()
			var pair_em: Array = PEER_BUBBLE_PAIRS[absi(pair_key.hash() + int(_tick_accum)) % PEER_BUBBLE_PAIRS.size()] as Array
			act_a.show_pixel_bubble(String(pair_em[0]), "", 2.8)
			act_b.show_pixel_bubble(String(pair_em[1]), "", 2.8)
			pa["mode"] = "social"
			pa["social_timer"] = 2.6
			pb["mode"] = "social"
			pb["social_timer"] = 2.6
			plans[cid_a] = pa
			plans[cid_b] = pb
			break
