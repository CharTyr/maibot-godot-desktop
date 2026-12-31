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
const IsleMotorScript = preload("res://scripts/isle/player/isle_motor.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleTileNavScript = preload("res://scripts/isle/world/isle_tile_nav.gd")
const ResidentPassingScript = preload("res://scripts/resident_passing.gd")
const IsleRngScript = preload("res://scripts/isle/core/isle_rng.gd")
const Quirks = preload("res://scripts/isle/agents/isle_personality_quirks.gd")
const IsleReservationsScript = preload("res://scripts/isle/agents/isle_reservations.gd")
const IsleLifePickerScript = preload("res://scripts/isle/agents/isle_life_picker.gd")

## Emitted whenever the EFFECTIVE control owner (player > agent > autonomy) changes for a resident.
signal control_changed(cid: String, prev_owner: String, new_owner: String, new_gen: int)

const DEFAULT_PLAYER_HOLD_ID: String = "__default_player__"

const PRIO_AUTONOMY: int = 1
const PRIO_AGENT: int = 2
const PRIO_PLAYER: int = 3
const PARTNER_MORNING_START_HOUR: int = 7
const PARTNER_WORK_START_HOUR: int = 8
const PARTNER_WORK_END_HOUR: int = 20
const PARTNER_EVENING_END_HOUR: int = 22
const PARTNER_SLEEP_START_HOUR: int = 23


static func is_partner_work_hours(clock_hour: int) -> bool:
	var h := posmod(clock_hour, 24)
	return h >= PARTNER_WORK_START_HOUR and h < PARTNER_WORK_END_HOUR


static func is_partner_sleep_hours(clock_hour: int, villagers: Variant = null) -> bool:
	return Quirks.is_night(Quirks.settings(villagers, "starter_uchi"), clock_hour, PARTNER_SLEEP_START_HOUR)


static func is_partner_upstairs_hours(clock_hour: int, villagers: Variant = null) -> bool:
	var h := posmod(clock_hour, 24)
	return h >= PARTNER_EVENING_END_HOUR or is_partner_sleep_hours(h, villagers)


static func get_partner_target_cabin_room(clock_hour: int, villagers: Variant = null) -> String:
	if is_partner_work_hours(clock_hour):
		return "main"
	if is_partner_upstairs_hours(clock_hour, villagers):
		return "upstairs"
	return ""


static func is_partner_cabin_hours(clock_hour: int, villagers: Variant = null) -> bool:
	return not get_partner_target_cabin_room(clock_hour, villagers).is_empty()


const ACTIVITIES := [
	{"id": "stroll_plaza", "label": "正在广场悠闲漫步", "short": "广场漫步", "bubble": "music"},
	{"id": "fish_bank", "label": "正在岸边看水波", "short": "岸边观水", "bubble": "fish"},
	{"id": "water_garden", "label": "正在照料庭院花草", "short": "照料花草", "bubble": "flower"},
	{"id": "sip_tea", "label": "正在阳光下惬意品茶", "short": "窗边品茶", "bubble": "coffee"},
	{"id": "hum_tune", "label": "正在轻轻哼唱岛歌", "short": "哼唱岛歌", "bubble": "music"},
	{"id": "gaze_sky", "label": "正在仰望海岛云影", "short": "海边望云", "bubble": "star"},
]

const COZY_SEAT_PROPS: Array[String] = ["tea_cup", "coffee_cup", "book", "croissant"]
const GREET_BUBBLES: Array[String] = ["happy", "heart", "sparkle", "music"]
const _FOOTPRINT_OFFSETS: Array[Vector2] = [
	Vector2.ZERO,
	Vector2(0.36, 0.0),
	Vector2(-0.36, 0.0),
	Vector2(0.0, 0.36),
	Vector2(0.0, -0.36),
]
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
var _occupied_seats: Dictionary = {} # socket_uid ("pid:slot") -> cid (synced with _reservations)
var _reservations: IsleReservationsScript = IsleReservationsScript.new()
var _life_picker: IsleLifePickerScript = IsleLifePickerScript.new()
var _villager_seat: Dictionary = {} # cid -> socket_uid
var _pair_social_cds: Dictionary = {} # "cid_a|cid_b" -> remaining_sec
var _greet_cds: Dictionary = {} # cid -> remaining_sec
var _recent_outdoor_acts: Dictionary = {} # cid -> Array[String] (last 2 semantic outdoor acts for variety)
var _controlled_invite_global_cd: float = 0.0 # Island-wide 3600s (1h) cooldown for inviting player-controlled resident
var on_greet_player: Callable = Callable()
var water_target: Callable
var on_life_event: Callable = Callable()
## Set by IsleKernel: returns true while this resident's IsleResidentMover is actively driving them,
## so autonomy.tick never overwrites a unified frame-by-frame route.
var is_mover_active: Callable = Callable()
## Set by IsleKernel: (cid) -> bool. True while a non-hero resident is swimming, sleeping/resting
## (`body.mode != "awake"`), or actively casting a fishing rod (`is_resident_casting`), so
## autonomy.tick never interrupts them with a new wander/seat/cabin walk.
var is_resident_busy_state: Callable = Callable()
## Set by IsleKernel: (cid) -> void. Defensively clears any active swim state before relocating
## a non-hero resident indoors or onto a porch so dry-land swim softlock is impossible.
var force_land_resident_swim: Callable = Callable()
## Set by IsleKernel: (cid, world_pos, run_fast) -> bool. Routes outdoor autonomous walking through
## the ONE unified mover so a takeover / release never freezes or snaps an in-flight route.
## Unbound (standalone unit tests) cleanly falls back to the legacy in-autonomy stepper.
var command_walk_mover: Callable = Callable()
## Set by IsleKernel: (cid, world_pos, run_fast, action, meta) -> Dictionary. R2-C / R2-M: routes
## `walk_to_seat` / `walk_to_cabin` through the unified mover WITH an attached arrival action.
var command_walk_mover_action: Callable = Callable()
## Set by IsleKernel: cid -> Dictionary describing the LIVE mover execution (source / plan identity).
var get_mover_tag: Callable = Callable()
## Set by IsleKernel: (cid, reason) -> void. Cancels an AUTONOMY-OWNED mover route only.
var cancel_autonomy_mover: Callable = Callable()
## Set by IsleKernel: () -> Dictionary {"hour": int, "day_key": int}. R4-07: live clock lookup on arrival.
var get_live_clock: Callable = Callable()
## R4-09: true only while Clover is physically outdoors on the active map (prevents indoor Clover
## coordinates from leaking through `_bound_player` into outdoor semantic goals / co-sit / collision).
var _player_is_outdoors: bool = true
## R5-01: pure-runtime map of residents currently visiting inside `home:player` (single location
## truth: while visiting indoors, outdoor autonomy/walking/seating is paused and outdoor body hidden).
var _visiting_home_cids: Dictionary = {}
## cid -> execution_id that owns the current autonomy seat reservation (R2-C). A terminal event
## only releases the booking when the ids still match, so a NEWER execution is never cleared.
var _seat_exec_id: Dictionary = {}
const SEAT_EXEC_PENDING: int = -1
## cid -> control gen of the LAST player takeover / release handoff. Persisted inside autonomy so
## even a lazily-created gateway learns about a handoff that happened before it existed.
var handoff_gen: Dictionary = {}
var _cached_nav: IsleTileNavScript = null
var _bound_nav: IsleTileNavScript = null
var _npc_passing: Dictionary = {} # cid -> ResidentPassing
var _npc_vel: Dictionary = {} # cid -> Vector2
var _npc_facing: Dictionary = {} # cid -> Vector2
var _bound_player: ValleyResidentActor = null
var _bound_db: Variant = null
var _bound_catalog: Variant = null
var _bound_bugs: Variant = null
var _bound_homes: Variant = null
var _last_world_props: Variant = null
var _last_villagers: Variant = null
var _last_tile_map: IsleTileMapScript = null
var _last_is_raining: bool = false
var _last_hour_f: float = 10.0
var _last_world_seed: int = 101
var _last_day_key: int = 0
var co_focus_serene: bool = false # G2 Pomodoro Co-Focus serenity flag (pure runtime; suppresses noisy RPS/sync-dance)


func set_co_focus_serene(active: bool) -> void:
	co_focus_serene = active


func is_co_focus_serene() -> bool:
	return co_focus_serene


func bind_world_context(
	p_tile_nav: IsleTileNavScript = null,
	p_player_actor: ValleyResidentActor = null,
	p_db: Variant = null,
	p_catalog: Variant = null,
	p_bugs: Variant = null,
	p_homes: Variant = null
) -> void:
	_bound_nav = p_tile_nav
	_bound_player = p_player_actor
	_bound_db = p_db
	_bound_catalog = p_catalog
	if p_bugs != null:
		_bound_bugs = p_bugs
	if p_homes != null:
		_bound_homes = p_homes


func get_handoff_gen(vid: String) -> int:
	var cid := vid.strip_edges().to_lower()
	return int(handoff_gen.get(cid, 0))


func _note_handoff(cid: String, prev_owner: String, next_owner: String, next_gen: int) -> void:
	## A player takeover OR release is a handoff: commands captured before it are stale.
	if prev_owner == "player" or next_owner == "player":
		handoff_gen[cid] = next_gen


func set_player_outdoors(is_outdoors: bool) -> void:
	_player_is_outdoors = is_outdoors


func _outdoor_player_actor(explicit_actor: ValleyResidentActor = null) -> ValleyResidentActor:
	## R4-09: authoritative outdoor Clover handle; returns null whenever Clover is indoors.
	if not _player_is_outdoors:
		return null
	var pl: ValleyResidentActor = explicit_actor if (explicit_actor != null and is_instance_valid(explicit_actor)) else _bound_player
	if pl != null and is_instance_valid(pl) and pl.visible:
		return pl
	return null


func bind_reservations(res_hub: IsleReservationsScript) -> void:
	if res_hub == null or res_hub == _reservations:
		return
	for sk_v in _occupied_seats.keys():
		var sks := String(sk_v)
		var who := String(_occupied_seats[sk_v])
		if not sks.is_empty() and not who.is_empty():
			res_hub.claim(IsleReservationsScript.PREFIX_OUTDOOR_SEAT + sks, who, 0)
	_reservations = res_hub


func bind_life_picker(picker: IsleLifePickerScript) -> void:
	if picker != null:
		_life_picker = picker


func _claim_outdoor_seat_key(sock_uid: String, owner_id: String) -> void:
	_occupied_seats[sock_uid] = owner_id
	if _reservations != null:
		_reservations.claim(IsleReservationsScript.PREFIX_OUTDOOR_SEAT + sock_uid, owner_id, 0)


func _erase_outdoor_seat_key(sock_uid: String, owner_id: String = "") -> void:
	if owner_id.is_empty() or String(_occupied_seats.get(sock_uid, "")) == owner_id:
		_occupied_seats.erase(sock_uid)
	if _reservations != null:
		_reservations.release(IsleReservationsScript.PREFIX_OUTDOOR_SEAT + sock_uid, owner_id)


func clear_outdoor_seat_occupancy() -> void:
	_occupied_seats.clear()
	_villager_seat.clear()
	if _reservations != null:
		_reservations.clear_prefix(IsleReservationsScript.PREFIX_OUTDOOR_SEAT)


func is_outdoor_seat_owned_by(sock_uid: String, owner_id: String) -> bool:
	var sk := sock_uid.strip_edges()
	var who := owner_id.strip_edges().to_lower()
	if sk.is_empty() or who.is_empty():
		return false
	if String(_occupied_seats.get(sk, "")) == who:
		return true
	if _reservations != null and _reservations.owns(IsleReservationsScript.PREFIX_OUTDOOR_SEAT + sk, who):
		return true
	return false


func reset_runtime() -> void:
	control.clear()
	handoff_gen.clear()
	plans.clear()
	clear_outdoor_seat_occupancy()
	_pair_social_cds.clear()
	_greet_cds.clear()
	_recent_outdoor_acts.clear()
	_controlled_invite_global_cd = 0.0
	_cabin_duty_defer_rem.clear()
	_seat_exec_id.clear()
	_npc_passing.clear()
	_npc_vel.clear()
	_npc_facing.clear()
	_tick_accum = 0.0
	_cached_nav = null
	_bound_nav = null
	_bound_player = null
	_player_is_outdoors = true
	_visiting_home_cids.clear()
	_bound_db = null
	_bound_catalog = null
	_bound_bugs = null
	_bound_homes = null
	_last_world_props = null
	_last_villagers = null
	_last_tile_map = null
	_last_is_raining = false
	_last_hour_f = 10.0
	_last_world_seed = 101
	_last_day_key = 0
	co_focus_serene = false


static func _prio_for(owner: String) -> int:
	if owner == "player": return PRIO_PLAYER
	if owner == "agent": return PRIO_AGENT
	return PRIO_AUTONOMY


func _ensure_ctrl(cid: String) -> Dictionary:
	if not control.has(cid):
		control[cid] = {"owner": "autonomy", "prio": PRIO_AUTONOMY, "gen": 0, "player_gen": -1, "agent_leases": {}, "player_holds": {}}
	var cur := control[cid] as Dictionary
	# Scoped player holds (hold_id -> gen): a default/"gift" hold never destroys an explicit "control" hold.
	if not (cur.get("player_holds", null) is Dictionary):
		cur["player_holds"] = {}
		if int(cur.get("player_gen", -1)) >= 0:
			(cur["player_holds"] as Dictionary)[DEFAULT_PLAYER_HOLD_ID] = int(cur["player_gen"])
		control[cid] = cur
	return cur


func _release_seat_booking_for(cid: String, stand_actor: bool = false, world_props: Variant = null, tile_map: IsleTileMapScript = null) -> void:
	if not _villager_seat.has(cid):
		return
	var sock_key := String(_villager_seat[cid])
	_villager_seat.erase(cid)
	if String(_occupied_seats.get(sock_key, "")) == cid:
		_erase_outdoor_seat_key(sock_key, cid)
	for ok in _occupied_seats.keys():
		if String(_occupied_seats.get(ok, "")) == cid:
			_erase_outdoor_seat_key(String(ok), cid)
	var p := plans.get(cid, {}) as Dictionary
	if not p.is_empty():
		var stand_pos: Vector3 = p.get("seat_stand_pos", Vector3.INF) as Vector3
		var was_seated := String(p.get("mode", "")) == "seated"
		p["seat_pid"] = ""
		p["seat_socket_uid"] = ""
		p["seat_prop"] = ""
		p["seat_timer"] = 0.0
		p["seat_stand_pos"] = Vector3.INF
		if was_seated or String(p.get("mode", "")) == "walk_to_seat":
			p["mode"] = "idle"
			p["waypoint_timer"] = 1.6
		plans[cid] = p
		if stand_actor and was_seated:
			var wp: Variant = world_props if world_props != null else _last_world_props
			if wp != null and wp.has_method("get_npc_actor"):
				var actor: ValleyResidentActor = wp.call("get_npc_actor", cid) as ValleyResidentActor
				if actor != null and is_instance_valid(actor):
					actor.clear_curiosity_gaze()
					actor.unequip_handheld_prop(false)
					var tm := tile_map if tile_map != null else _last_tile_map
					stand_pos = _resolve_safe_dismount_pos(stand_pos, actor.current_anchor_pos, tm)
					actor.stand_up_to(stand_pos, false)
					_apply_weather_time_prop_for_actor(cid, actor, p, _bound_catalog)


func _resolve_safe_dismount_pos(desired_pos: Vector3, actor_pos: Vector3, tm: IsleTileMapScript) -> Vector3:
	if tm == null:
		return desired_pos if desired_pos.is_finite() else actor_pos
	var nav := _resolve_nav(tm, _bound_nav)
	var base_c := IsleTileMapScript.world_to_cell(actor_pos.x, actor_pos.z)
	var ref_h := tm.get_height(base_c.x, base_c.y) if tm.in_bounds(base_c.x, base_c.y) else 0
	if desired_pos.is_finite():
		var dc := IsleTileMapScript.world_to_cell(desired_pos.x, desired_pos.z)
		if tm.in_bounds(dc.x, dc.y) and nav.is_walkable(dc.x, dc.y) and tm.get_height(dc.x, dc.y) == ref_h:
			return desired_pos
	if tm.in_bounds(base_c.x, base_c.y) and nav.is_walkable(base_c.x, base_c.y):
		return tm.cell_center_world(base_c.x, base_c.y)
	for r in [1, 2]:
		for dz in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dz)) != r:
					continue
				var cc := base_c + Vector2i(dx, dz)
				if tm.in_bounds(cc.x, cc.y) and nav.is_walkable(cc.x, cc.y) and tm.get_height(cc.x, cc.y) == ref_h:
					return tm.cell_center_world(cc.x, cc.y)
	return tm.cell_center_world(base_c.x, base_c.y) if tm.in_bounds(base_c.x, base_c.y) else actor_pos


func is_socket_occupied(socket_uid: String, ignore_cid: String = "") -> bool:
	if socket_uid.is_empty():
		return false
	var ign := ignore_cid.strip_edges().to_lower()
	if _occupied_seats.has(socket_uid) and String(_occupied_seats[socket_uid]) != ign:
		return true
	if _reservations != null and _reservations.is_claimed(IsleReservationsScript.PREFIX_OUTDOOR_SEAT + socket_uid, ign):
		return true
	var pid_only := socket_uid.split(":")[0] if socket_uid.find(":") >= 0 else socket_uid
	if _occupied_seats.has(pid_only) and String(_occupied_seats[pid_only]) != ign:
		return true
	if _reservations != null and _reservations.is_claimed(IsleReservationsScript.PREFIX_OUTDOOR_SEAT + pid_only, ign):
		return true
	var pl_out := _outdoor_player_actor()
	if ign != "clover" and pl_out != null and pl_out.occupied_socket_uid == socket_uid:
		return true
	return false


func is_furniture_occupied(pid: String) -> bool:
	if pid.is_empty():
		return false
	var prefix := pid + ":"
	for sk in _occupied_seats.keys():
		var sk_s := String(sk)
		if sk_s == pid or sk_s.begins_with(prefix):
			return true
	var pl_out := _outdoor_player_actor()
	return pl_out != null and pl_out.occupied_socket_uid.begins_with(prefix)


func has_co_sitter_on_furniture(pid: String, ignore_cid: String = "") -> bool:
	if pid.is_empty():
		return false
	var prefix := pid + ":"
	var pl_out := _outdoor_player_actor()
	if ignore_cid != "clover" and pl_out != null and pl_out.occupied_socket_uid.begins_with(prefix):
		return true
	for sk in _occupied_seats.keys():
		var sk_s := String(sk)
		if (sk_s == pid or sk_s.begins_with(prefix)) and String(_occupied_seats[sk]) != ignore_cid:
			return true
	return false


func evict_seat(pid: String, world_props: Variant = null, tile_map: IsleTileMapScript = null) -> bool:
	## Safely stands up & releases all autonomous villagers AND visitors currently sitting on or walking to any socket of `pid`.
	var prefix := pid + ":"
	var matched_sockets: Array[Dictionary] = []
	for sk in _occupied_seats.keys():
		var sk_s := String(sk)
		if sk_s == pid or sk_s.begins_with(prefix):
			var c_id := String(_occupied_seats[sk])
			if not c_id.is_empty():
				matched_sockets.append({"sk": sk_s, "cid": c_id})
	if _reservations != null:
		var live_res: Dictionary = _reservations.list_by_prefix(IsleReservationsScript.PREFIX_OUTDOOR_SEAT)
		for bare_k in live_res.keys():
			var bk_s := String(bare_k)
			if bk_s == pid or bk_s.begins_with(prefix):
				var r_cid := String(live_res[bare_k])
				var dup := false
				for ex in matched_sockets:
					if String(ex["sk"]) == bk_s and String(ex["cid"]) == r_cid:
						dup = true
						break
				if not dup and not r_cid.is_empty():
					matched_sockets.append({"sk": bk_s, "cid": r_cid})
	if matched_sockets.is_empty():
		return false
	var released_villagers: Dictionary = {}
	for entry in matched_sockets:
		var sk_s := String(entry["sk"])
		var c_id := String(entry["cid"])
		if _villager_seat.has(c_id):
			if not released_villagers.has(c_id):
				released_villagers[c_id] = true
				_release_seat_booking_for(c_id, true, world_props, tile_map)
		else:
			_erase_outdoor_seat_key(sk_s, c_id)
	return true


func _seat_socket_indices_for_item(db_ref: Variant, catalog_ref: ValleyCatalog, iid: String, bid_override: String = "") -> Array[int]:
	var bid := bid_override
	if bid.is_empty() and db_ref != null:
		bid = String(db_ref.get_item(iid).get("block_id", ""))
		if (bid.is_empty() or catalog_ref == null or not catalog_ref.has_block(bid)) and Seating.Forge.CURATED_CATALOG_UPGRADES.has(iid):
			var upg: Dictionary = Seating.Forge.CURATED_CATALOG_UPGRADES.get(iid, {})
			bid = String(upg.get("bid", ""))
	var raw_sockets: Array = []
	if catalog_ref != null and not bid.is_empty() and catalog_ref.has_block(bid):
		var blk: Dictionary = catalog_ref.get_block(bid)
		if blk.get("sockets", null) is Array:
			raw_sockets = blk["sockets"] as Array
	var eff := Seating.effective_sockets(bid, iid, raw_sockets)
	var indices: Array[int] = []
	for i in range(eff.size()):
		var s_d := eff[i] as Dictionary
		if String(s_d.get("type", "")) in ["seat", "sleep"]:
			indices.append(i)
	if indices.is_empty():
		indices.append(0)
	return indices


func _count_seat_sockets_for_item(db_ref: Variant, catalog_ref: ValleyCatalog, iid: String, bid_override: String = "") -> int:
	return _seat_socket_indices_for_item(db_ref, catalog_ref, iid, bid_override).size()


func resolve_free_outdoor_seat(
	db_ref: Variant,
	catalog_ref: ValleyCatalog,
	map: IsleTileMapScript,
	placement: Dictionary,
	hint: Vector3,
	ignore_cid: String = "clover"
) -> Dictionary:
	var preferred := Seating.outdoor(db_ref, catalog_ref, map, placement, hint)
	var pref_sock := String(preferred.get("socket_uid", ""))
	if not is_socket_occupied(pref_sock, ignore_cid):
		return preferred
	var iid := String(placement.get("item_id", ""))
	var pid := String(placement.get("id", ""))
	var slot_indices := _seat_socket_indices_for_item(db_ref, catalog_ref, iid)
	if slot_indices.size() <= 1:
		return {}
	var center: Vector3 = map.cell_center_world(int(placement.cx), int(placement.cz))
	center += Vector3(int(placement.get("w", 1)) - 1, 0, int(placement.get("h", 1)) - 1) * map.TILE_SIZE_M * 0.5
	center.y = map.world_surface_y(center.x, center.z)
	for slot_i in slot_indices:
		var cand := Seating.resolve(db_ref, catalog_ref, iid, pid, center, float(placement.get("rot", 0)), hint, slot_i, Seating.IsleWorldPropsScript.WORLD_OUTDOOR_FURN_SCALE)
		if not is_socket_occupied(String(cand.get("socket_uid", "")), ignore_cid):
			return cand
	return {}


func resolve_free_plaza_bench_seat(
	catalog_ref: ValleyCatalog,
	pb_info: Dictionary,
	hint: Vector3,
	ignore_cid: String = "clover"
) -> Dictionary:
	if pb_info.is_empty():
		return {}
	var pb_wp: Vector3 = pb_info.get("world_pos", Vector3.ZERO) as Vector3
	var bid := String(pb_info.get("block_id", "prop_garden_bench"))
	var uid := String(pb_info.get("uid", "plaza_garden_bench"))
	var rot := float(pb_info.get("rot_deg", -14.0))
	var sc := float(pb_info.get("scale", 1.14))
	var preferred := Seating.resolve_block(catalog_ref, bid, uid, pb_wp, rot, hint, -1, sc)
	if not is_socket_occupied(String(preferred.get("socket_uid", "")), ignore_cid):
		return preferred
	var slot_indices := _seat_socket_indices_for_item(null, catalog_ref, "", bid)
	for slot_i in slot_indices:
		var cand := Seating.resolve_block(catalog_ref, bid, uid, pb_wp, rot, hint, slot_i, sc)
		if not is_socket_occupied(String(cand.get("socket_uid", "")), ignore_cid):
			return cand
	return {}


func claim_outdoor_seat_for_visitor(sock_uid: String, visitor_id: String) -> bool:
	var sk := sock_uid.strip_edges()
	var vid := visitor_id.strip_edges().to_lower()
	if sk.is_empty() or vid.is_empty():
		return false
	if is_socket_occupied(sk, vid):
		return false
	_claim_outdoor_seat_key(sk, vid)
	return true


func release_outdoor_seat_for_visitor(sock_uid: String, visitor_id: String) -> void:
	var sk := sock_uid.strip_edges()
	var vid := visitor_id.strip_edges().to_lower()
	if sk.is_empty() or vid.is_empty():
		return
	_erase_outdoor_seat_key(sk, vid)


func seat_resident_at_outdoor_socket(
	cid: String,
	actor: ValleyResidentActor,
	pid: String,
	seat_dict: Dictionary,
	world_props: Variant = null,
	tile_map: IsleTileMapScript = null
) -> bool:
	## Player / Agent seating uses the EXACT SAME `_occupied_seats` table as autonomous residents,
	## so a seat can never be double-booked and a later stand-up always restores the walkable spot.
	var c := cid.strip_edges().to_lower()
	if actor == null or not is_instance_valid(actor) or seat_dict.is_empty():
		return false
	var sock := String(seat_dict.get("socket_uid", ""))
	if sock.is_empty():
		sock = "%s:0" % pid
	if is_socket_occupied(sock, c):
		return false
	_release_seat_booking_for(c, true, world_props, tile_map)
	_claim_outdoor_seat_key(sock, c)
	_villager_seat[c] = sock
	var p: Dictionary = plans.get(c, {}) as Dictionary
	if p.is_empty():
		p = {
			"day_key": 0, "slot_hour": 0, "activity": ACTIVITIES[0], "target_cell": Vector2i(56, 63),
			"waypoint_timer": 1.0, "mode": "idle", "resume_mode": "", "path_wps": [], "path_idx": 0,
			"path_dirty": true, "seat_pid": "", "seat": {}, "seat_stand_pos": Vector3.INF, "seat_timer": 0.0,
			"seat_prop": "", "social_timer": 0.0, "wish_timer": 75.0, "weather_prop": "", "replan_seq": 0,
		}
	p["mode"] = "seated"
	p["seat_pid"] = pid
	p["seat_socket_uid"] = sock
	p["seat"] = seat_dict
	p["seat_stand_pos"] = seat_dict.get("stand_front_pos", actor.current_anchor_pos)
	p["seat_timer"] = 60.0
	p["seat_micro_cd"] = 4.5
	p["last_outdoor_activity"] = "seated"
	p["path_wps"] = []
	p["path_idx"] = 0
	p["path_dirty"] = true
	plans[c] = p
	actor.clear_curiosity_gaze()
	actor.unequip_handheld_prop(false)
	actor.sit_at_socket(seat_dict, false)
	return true


func stand_up_resident_if_seated(
	cid: String,
	actor: ValleyResidentActor,
	world_props: Variant = null,
	tile_map: IsleTileMapScript = null
) -> bool:
	## Cleanly stands a resident up and releases their seat booking before a new command moves them.
	var c := cid.strip_edges().to_lower()
	var had_booking := _villager_seat.has(c)
	var was_seated := actor != null and is_instance_valid(actor) and (actor.is_seated_or_seating() or actor.is_getting_up())
	_release_seat_booking_for(c, true, world_props, tile_map)
	var p: Dictionary = plans.get(c, {}) as Dictionary
	if not p.is_empty() and String(p.get("mode", "")) in ["seated", "walk_to_seat"]:
		p["mode"] = "idle"
		p["waypoint_timer"] = 1.6
		plans[c] = p
	if actor == null or not is_instance_valid(actor):
		return had_booking or was_seated
	if actor.is_getting_up():
		return true
	if not actor.is_seated_or_seating():
		return had_booking or was_seated
	var tm := tile_map if tile_map != null else _last_tile_map
	var stand_pos := actor.current_anchor_pos
	if tm != null:
		stand_pos = _resolve_safe_dismount_pos(stand_pos, actor.current_anchor_pos, tm)
	actor.clear_curiosity_gaze()
	actor.unequip_handheld_prop(false)
	actor.stand_up_to(stand_pos, false)
	_apply_weather_time_prop_for_actor(c, actor, plans.get(c, {}) as Dictionary, _bound_catalog)
	return true


func _recompute_effective_owner(cid: String, cur: Dictionary, clock_hour: int, day_key: int, world_seed: int, tile_map: IsleTileMapScript) -> void:
	## Recomputes who effectively owns a resident. NEVER stands anyone up, NEVER emerges the partner
	## from the cabin and NEVER force-replans an ongoing activity: ownership changes are side-effect free.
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
	var next_gen := int(cur.get("gen", 0)) + 1
	cur["gen"] = next_gen
	control[cid] = cur
	if next_owner == "autonomy" and prev_owner != "autonomy":
		_plan_or_preserve_for_autonomy(cid, clock_hour, day_key, world_seed, tile_map)
	_note_handoff(cid, prev_owner, next_owner, next_gen)
	control_changed.emit(cid, prev_owner, next_owner, next_gen)


func _plan_or_preserve_for_autonomy(cid: String, clock_hour: int, day_key: int, world_seed: int, tile_map: IsleTileMapScript) -> void:
	## A resident that is actively walking, seated or inside the cabin keeps its live plan; only an
	## idle resident gets a fresh deterministic slot plan for the current clock hour.
	var p: Dictionary = plans.get(cid, {}) as Dictionary
	if p.is_empty():
		_plan_for_hour(cid, day_key, clock_hour, world_seed, tile_map)
		return
	var mover_active := is_mover_active.is_valid() and bool(is_mover_active.call(cid))
	var mode := String(p.get("mode", ""))
	var seated := mode == "seated"
	if not seated and _last_world_props != null and _last_world_props.has_method("get_npc_actor"):
		var act_s: ValleyResidentActor = _last_world_props.call("get_npc_actor", cid) as ValleyResidentActor
		if act_s != null and is_instance_valid(act_s) and act_s.is_seated_or_seating():
			seated = true
	if mover_active or seated or mode == "in_cabin" or mode == "walk_to_cabin" or mode == "home_visit" or is_partner_visiting_home(cid):
		## R2-M / R6-03: active cabin / home_visit plans survive release instead of being re-planned to `walk`.
		p["slot_hour"] = clock_hour
		p["day_key"] = day_key
		if mover_active:
			p["path_dirty"] = true
		if is_partner_visiting_home(cid):
			p["mode"] = "home_visit"
			p["location"] = "home_visit"
		plans[cid] = p
		return
	_plan_for_hour(cid, day_key, clock_hour, world_seed, tile_map)


func get_control_gen(vid: String) -> int:
	var cid := vid.strip_edges().to_lower()
	return int((control.get(cid, {}) as Dictionary).get("gen", 0))


func has_player_hold(vid: String, hold_id: String = "") -> bool:
	var cid := vid.strip_edges().to_lower()
	var holds: Dictionary = ((control.get(cid, {}) as Dictionary).get("player_holds", {}) as Dictionary)
	if holds.is_empty():
		return false
	if hold_id.is_empty():
		return true
	return holds.has(hold_id)


func claim(vid: String, owner: String, lease_id: String = "", hold_id: String = "") -> Dictionary:
	var cid := vid.strip_edges().to_lower()
	var req_p := _prio_for(owner)
	var cur := _ensure_ctrl(cid)
	var prev_owner := String(cur.get("owner", "autonomy"))
	var next_gen := int(cur.get("gen", 0)) + 1
	if owner == "player":
		var hid := hold_id if not hold_id.is_empty() else DEFAULT_PLAYER_HOLD_ID
		var holds: Dictionary = (cur.get("player_holds", {}) as Dictionary).duplicate()
		holds[hid] = next_gen
		cur["player_holds"] = holds
		cur["player_gen"] = next_gen
		cur["owner"] = "player"
		cur["prio"] = PRIO_PLAYER
		cur["gen"] = next_gen
		control[cid] = cur
		_note_handoff(cid, prev_owner, "player", next_gen)
		control_changed.emit(cid, prev_owner, "player", next_gen)
		return {"ok": true, "owner": "player", "gen": next_gen, "hold_id": hid}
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
			_note_handoff(cid, prev_owner, "agent", next_gen)
			control_changed.emit(cid, prev_owner, "agent", next_gen)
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
	_note_handoff(cid, prev_owner, "autonomy", next_gen)
	control_changed.emit(cid, prev_owner, "autonomy", next_gen)
	return {"ok": true, "owner": "autonomy", "gen": next_gen}


func release(vid: String, owner: String, gen: int = -1, clock_hour: int = 10, day_key: int = 0, world_seed: int = 101, tile_map: IsleTileMapScript = null, lease_id: String = "", hold_id: String = "") -> bool:
	var cid := vid.strip_edges().to_lower()
	if not control.has(cid):
		return false
	var cur := control[cid] as Dictionary
	if owner == "player":
		var holds: Dictionary = (cur.get("player_holds", {}) as Dictionary).duplicate()
		if int(cur.get("player_gen", -1)) < 0 and holds.is_empty():
			return false
		if not hold_id.is_empty():
			if not holds.has(hold_id):
				return false
			if gen >= 0 and int(holds[hold_id]) != gen:
				return false
			holds.erase(hold_id)
		elif gen >= 0:
			var matched_h := ""
			for hk in holds.keys():
				if int(holds[hk]) == gen:
					matched_h = String(hk)
					break
			if matched_h.is_empty():
				return false
			holds.erase(matched_h)
		else:
			## BOTH `gen < 0` AND an empty `hold_id`: an UNSCOPED release. It may ONLY drop the
			## implicit default hold. A sole NAMED hold ("control", "gift", ...) is never guessed
			## away here - only a matching `hold_id` or an explicit matching `gen >= 0` releases it.
			if not holds.has(DEFAULT_PLAYER_HOLD_ID):
				return false
			holds.erase(DEFAULT_PLAYER_HOLD_ID)
		cur["player_holds"] = holds
		var best_gen := -1
		for hk2 in holds.keys():
			best_gen = maxi(best_gen, int(holds[hk2]))
		cur["player_gen"] = best_gen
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


func _drive_walk_via_mover(cid: String, actor: ValleyResidentActor, p: Dictionary, tile_map: IsleTileMapScript, mode: String) -> bool:
	## Returns true when this frame is owned by the unified mover (route started or still live).
	## Returns false to fall back to the legacy in-autonomy stepper (arrival, blocked, unreachable).
	## R2-A: every delegated route is tagged with the plan identity it serves, and the
	## source-specific narrow-bridge priority (10 stroll / 20 cabin) is restored.
	## R2-C / R2-M: `walk_to_seat` / `walk_to_cabin` carry an attached arrival ACTION so the
	## terminal transition (sit down / enter cabin) happens through the unified mover.
	var tgt_c: Vector2i = p.get("target_cell", Vector2i(-1, -1)) as Vector2i
	var tgt_w := tile_map.cell_center_world(tgt_c.x, tgt_c.y)
	var delegated := bool(p.get("_mover_delegated", false))
	var delegated_c: Vector2i = p.get("_mover_goal_cell", Vector2i(-99, -99)) as Vector2i
	if delegated and delegated_c != tgt_c:
		## The plan picked a fresh goal: drop the stale delegation and re-path.
		p.erase("_mover_delegated")
		p.erase("_mover_goal_cell")
		p["path_wps"] = []
		p["path_idx"] = 0
		p["path_dirty"] = true
		if int(_seat_exec_id.get(cid, 0)) != 0:
			_release_seat_booking_for(cid, false, _last_world_props, _last_tile_map)
			_seat_exec_id.erase(cid)
			p = plans.get(cid, {}) as Dictionary
		return false
	if delegated:
		var d_goal := Vector2(tgt_w.x - actor.current_anchor_pos.x, tgt_w.z - actor.current_anchor_pos.z).length()
		var arrive_tol := 1.45 if mode == "walk_to_cabin" else 0.95
		p.erase("_mover_delegated")
		p.erase("_mover_goal_cell")
		p["path_wps"] = []
		p["path_idx"] = 0
		p["path_dirty"] = false
		p.erase("_blocked_repath")
		p.erase("_blocked_count")
		p.erase("_walk_goal")
		if d_goal <= arrive_tol:
			## Arrived under the unified mover: let the arrival handling below run.
			return false
		## Stopped short (blocked / replaced): re-plan through the legacy stepper this frame.
		p["path_dirty"] = true
		return false
	var meta := {
		"mode": mode,
		"plan_seq": int(p.get("replan_seq", 0)),
		"target_cell": tgt_c,
	}
	var act: Dictionary = {}
	if mode == "walk_to_seat":
		act = {
			"kind": "autonomy_seat",
			"seat_pid": String(p.get("seat_pid", "")),
			"seat_socket_uid": String(p.get("seat_socket_uid", "")),
			"seat": p.get("seat", {}),
			"seat_hint": (p.get("seat", {}) as Dictionary).get("anchor_pos", tgt_w),
			"orig_stand_pos": tgt_w,
			"stand_pos": tgt_w,
			"face_pos": (p.get("seat", {}) as Dictionary).get("anchor_pos", tgt_w),
			"reach_m": 0.85,
		}
	elif mode == "walk_to_cabin":
		act = {
			"kind": "autonomy_cabin_return",
			"porch_cell": tgt_c,
			"clock_hour": int(p.get("slot_hour", 10)),
			"day_key": int(p.get("day_key", 0)),
			"orig_stand_pos": tgt_w,
			"stand_pos": tgt_w,
			"face_pos": tgt_w,
			"reach_m": 0.95,
		}
	if mode == "walk_to_seat":
		## Mark the booking as "a new seat execution is being installed" so the mover's `replaced`
		## terminal event for the superseded execution can never release the NEW booking.
		_seat_exec_id[cid] = SEAT_EXEC_PENDING
	if command_walk_mover_action.is_valid():
		var cmd: Variant = command_walk_mover_action.call(cid, tgt_w, mode == "walk_to_cabin", act, meta)
		var res: Dictionary = cmd as Dictionary if cmd is Dictionary else {"ok": false}
		if not bool(res.get("ok", false)):
			if mode == "walk_to_seat":
				_seat_exec_id.erase(cid)
			return false
		var eid := int(res.get("execution_id", 0))
		if mode == "walk_to_seat":
			if eid <= 0:
				_seat_exec_id.erase(cid)
				return false
		if String(res.get("state", "")) != "running":
			## R3-11 / R4-07: a SYNCHRONOUS zero-distance arrival already finished (`state == "done"`)
			## and settled through `on_mover_seat_arrival` or `on_mover_cabin_arrival`. Sync `p` in
			## place from the newly committed `plans[cid]` so the caller's `plans[cid] = p` NEVER
			## overwrites the settled state (`in_cabin` / `seated` / `idle`).
			if mode == "walk_to_seat":
				_seat_exec_id.erase(cid)
			if plans.has(cid) and plans[cid] is Dictionary:
				var settled_p := (plans[cid] as Dictionary).duplicate(false)
				p.clear()
				p.merge(settled_p, true)
			p["_mover_delegated"] = false
			p["path_wps"] = []
			p["path_idx"] = 0
			p["path_dirty"] = false
			return true
		if mode == "walk_to_seat":
			_seat_exec_id[cid] = eid
		p["_mover_delegated"] = true
		p["_mover_goal_cell"] = tgt_c
		p["path_wps"] = []
		p["path_idx"] = 0
		p["path_dirty"] = false
		return true
	if not act.is_empty():
		return false
	if not command_walk_mover.is_valid():
		return false
	if not bool(command_walk_mover.call(cid, tgt_w, mode == "walk_to_cabin")):
		## No mover in the scene / unreachable: fall back cleanly to the legacy stepper.
		return false
	p["_mover_delegated"] = true
	p["_mover_goal_cell"] = tgt_c
	p["path_wps"] = []
	p["path_idx"] = 0
	p["path_dirty"] = false
	return true


func has_recent_pair_social(cid_a: String, cid_b: String) -> bool:
	var a := cid_a.strip_edges().to_lower()
	var b := cid_b.strip_edges().to_lower()
	if a.is_empty() or b.is_empty() or a == b:
		return false
	var pk := ("%s|%s" % [a, b]) if a < b else ("%s|%s" % [b, a])
	return _pair_social_cds.has(pk)


func mark_pair_social_cd(cid_a: String, cid_b: String, sec: float) -> void:
	var a := cid_a.strip_edges().to_lower()
	var b := cid_b.strip_edges().to_lower()
	if a.is_empty() or b.is_empty() or a == b:
		return
	var pk := ("%s|%s" % [a, b]) if a < b else ("%s|%s" % [b, a])
	var cur := float(_pair_social_cds.get(pk, 0.0))
	_pair_social_cds[pk] = maxf(cur, maxf(1.0, sec))


func _is_stale_autonomy_delegation(cid: String, p: Dictionary) -> bool:
	## R2-A: is the LIVE execution an AUTONOMY-owned route whose plan has been superseded?
	## NEVER true for a player-owned, Agent-owned, or IslePersonalLife-dispatched route.
	if not get_mover_tag.is_valid():
		return false
	var tag_v: Variant = get_mover_tag.call(cid)
	if not (tag_v is Dictionary):
		return false
	var tag := tag_v as Dictionary
	if not bool(tag.get("valid", false)):
		return false
	if String(tag.get("source", "")) != "autonomy":
		return false
	if not String(tag.get("personal_duty", "")).is_empty():
		return false
	if p.is_empty():
		return false
	var mode := String(p.get("mode", ""))
	## A plan that no longer wants a walk at all supersedes any autonomy route.
	if mode in ["idle", "seated", "in_cabin", "social"]:
		return true
	if int(p.get("replan_seq", -1)) != int(tag.get("plan_seq", -2)):
		return true
	if mode != String(tag.get("mode", "")):
		return true
	var tc: Vector2i = p.get("target_cell", Vector2i(-99, -99)) as Vector2i
	if tc != (tag.get("target_cell", Vector2i(-98, -98)) as Vector2i):
		return true
	return false


func on_resident_execution_terminal(cid: String, execution_id: int, state: String) -> void:
	## R2-C.5: a terminal event releases the autonomy seat reservation ONLY when it belongs to
	## THIS exact execution id - a newer execution's booking is NEVER cleared and no terminal
	## path can leak `_occupied_seats`.
	var c := cid.strip_edges().to_lower()
	var cur := int(_seat_exec_id.get(c, 0))
	if cur == 0 or cur == SEAT_EXEC_PENDING:
		return
	if cur != execution_id:
		return
	_seat_exec_id.erase(c)
	if state == "done":
		return
	_release_seat_booking_for(c, false, _last_world_props, _last_tile_map)


func _idle_after_failed_arrival(cid: String, p: Dictionary) -> void:
	_seat_exec_id.erase(cid)
	if p.is_empty():
		return
	p["mode"] = "idle"
	p["waypoint_timer"] = 1.6
	p["path_wps"] = []
	p["path_idx"] = 0
	p["path_dirty"] = false
	p.erase("_mover_delegated")
	p.erase("_mover_goal_cell")
	plans[cid] = p


static func _arrival_is_local(actor_pos: Vector3, live_stand: Vector3, orig_stand: Vector3, max_m: float = 2.6, max_moved_m: float = 1.5) -> bool:
	## R2-H: a seat / furniture that moved away mid-walk must NEVER teleport the walker.
	var d_now := Vector2(live_stand.x - actor_pos.x, live_stand.z - actor_pos.z).length()
	if d_now > max_m:
		return false
	if orig_stand.is_finite():
		var d_moved := Vector2(live_stand.x - orig_stand.x, live_stand.z - orig_stand.z).length()
		if d_moved > max_moved_m:
			return false
	return true


func on_mover_seat_arrival(cid: String, act: Dictionary) -> void:
	## R2-C.3: complete the seating INDEPENDENT of current ownership (an Agent lease or a player
	## takeover arriving mid-walk must not strand the resident standing on a booked seat).
	var c := cid.strip_edges().to_lower()
	var eid := int(act.get("execution_id", 0))
	if int(_seat_exec_id.get(c, 0)) == eid:
		_seat_exec_id.erase(c)
	var wp: Variant = _last_world_props
	var tm := _last_tile_map
	var p: Dictionary = plans.get(c, {}) as Dictionary
	if wp == null or tm == null or not wp.has_method("get_npc_actor"):
		_release_seat_booking_for(c, false, wp, tm)
		_idle_after_failed_arrival(c, p)
		return
	var actor: ValleyResidentActor = wp.call("get_npc_actor", c) as ValleyResidentActor
	if actor == null or not is_instance_valid(actor):
		_release_seat_booking_for(c, false, wp, tm)
		_idle_after_failed_arrival(c, p)
		return
	var spid := String(act.get("seat_pid", p.get("seat_pid", "")))
	if spid.is_empty() or not _outdoor_seat_still_exists(spid, tm, wp):
		_release_seat_booking_for(c, false, wp, tm)
		_idle_after_failed_arrival(c, p)
		return
	var seat_d: Dictionary = act.get("seat", {}) as Dictionary if (act.get("seat", null) is Dictionary) else (p.get("seat", {}) as Dictionary)
	var sock := String(seat_d.get("socket_uid", act.get("seat_socket_uid", spid + ":0")))
	if sock.is_empty() or is_socket_occupied(sock, c):
		_release_seat_booking_for(c, false, wp, tm)
		_idle_after_failed_arrival(c, p)
		return
	## R3-10: the socket is re-resolved LIVE (from the CURRENT placement / plaza bench), never
	## trusted from the stale `act.seat` snapshot captured when the walk started. This is the exact
	## same live resolver player seating uses.
	var hint_live: Vector3 = act.get("seat_hint", seat_d.get("anchor_pos", actor.current_anchor_pos)) as Vector3
	var cat_live: ValleyCatalog = _bound_catalog
	if cat_live == null and wp != null:
		cat_live = wp.get("catalog") as ValleyCatalog
	var live_seat: Dictionary = {}
	if tm.placements.has(spid):
		live_seat = resolve_free_outdoor_seat(_bound_db, cat_live, tm, tm.placements[spid] as Dictionary, hint_live, c)
	elif wp.has_method("get_plaza_bench_info"):
		var pb_live: Dictionary = wp.call("get_plaza_bench_info") as Dictionary
		if not pb_live.is_empty():
			live_seat = resolve_free_plaza_bench_seat(cat_live, pb_live, hint_live, c)
	if live_seat.is_empty():
		## The seat is no longer resolvable live (moved away / all sockets taken).
		_release_seat_booking_for(c, false, wp, tm)
		_idle_after_failed_arrival(c, p)
		return
	seat_d = live_seat
	sock = String(seat_d.get("socket_uid", sock))
	if sock.is_empty() or is_socket_occupied(sock, c):
		_release_seat_booking_for(c, false, wp, tm)
		_idle_after_failed_arrival(c, p)
		return
	var live_stand: Vector3 = seat_d.get("stand_front_pos", actor.current_anchor_pos) as Vector3
	var orig_stand: Vector3 = act.get("orig_stand_pos", Vector3.INF) as Vector3
	if not _arrival_is_local(actor.current_anchor_pos, live_stand, orig_stand):
		## Furniture moved away / out of local reach (live distance > 2.6m OR displacement from the
		## originally approached stand > 1.5m): release the booking and stay put.
		_release_seat_booking_for(c, false, wp, tm)
		_idle_after_failed_arrival(c, p)
		return
	if _occupied_seats.get(sock, "") == c:
		_erase_outdoor_seat_key(sock, c)
	if not seat_resident_at_outdoor_socket(c, actor, spid, seat_d, wp, tm):
		_release_seat_booking_for(c, false, wp, tm)
		_idle_after_failed_arrival(c, p)
		return
	var srng := IsleRngScript.for_stream(int(_last_world_seed), "seat_%s_%d" % [c, int(p.get("replan_seq", 0))], int(p.get("day_key", 0)))
	var cozy_p := _seat_prop(c, srng)
	if _bound_catalog != null:
		actor.equip_handheld_prop(_bound_catalog, cozy_p)
	var p2: Dictionary = plans.get(c, {}) as Dictionary
	var st_s: Variant = Quirks.settings(_last_villagers, c)
	var seat_sc := Quirks.seat_duration_scale(st_s)
	p2["mode"] = "seated"
	p2["last_outdoor_activity"] = "seated"
	p2["seat_prop"] = cozy_p
	p2["seat_timer"] = (srng.randf_range(55.0, 90.0) if has_co_sitter_on_furniture(spid, c) else srng.randf_range(40.0, 75.0)) * seat_sc
	p2["seat_micro_cd"] = 6.0 if has_co_sitter_on_furniture(spid, c) else 10.0
	p2.erase("_mover_delegated")
	p2.erase("_mover_goal_cell")
	plans[c] = p2


func on_mover_cabin_arrival(cid: String, _act: Dictionary) -> void:
	## R2-C.4 / R4-07 / R4-01: reach the porch cleanly across handoffs. Re-read the LIVE kernel
	## clock hour & day_key (never stale departure `act.clock_hour`) and confirm porch proximity
	## before hiding the partner inside the cabin.
	var c := cid.strip_edges().to_lower()
	var wp: Variant = _last_world_props
	var tm := _last_tile_map
	var p: Dictionary = plans.get(c, {}) as Dictionary
	var hour := int(_last_hour_f)
	var day_key := int(_last_day_key)
	if get_live_clock.is_valid():
		var live_c: Variant = get_live_clock.call()
		if live_c is Dictionary:
			hour = int((live_c as Dictionary).get("hour", hour))
			day_key = int((live_c as Dictionary).get("day_key", day_key))
	var actor: ValleyResidentActor = null
	if wp != null and wp.has_method("get_npc_actor"):
		actor = wp.call("get_npc_actor", c) as ValleyResidentActor
	var at_porch := true
	if actor != null and is_instance_valid(actor) and tm != null and _last_villagers != null:
		var porch_c := resolve_cabin_porch_cell(_last_villagers, tm, null, c)
		if porch_c.x >= 0:
			var porch_w := tm.cell_center_world(porch_c.x, porch_c.y)
			at_porch = Vector2(porch_w.x - actor.current_anchor_pos.x, porch_w.z - actor.current_anchor_pos.z).length() <= 2.6
	var is_mgr := c == "starter_uchi" and _last_villagers != null and bool(_last_villagers.get("manager_only"))
	if is_mgr and at_porch and get_owner(c) == "autonomy" and is_partner_cabin_hours(hour, _last_villagers) and not is_cabin_duty_deferred(c):
		place_partner_in_cabin(c, _last_villagers, tm, wp, day_key, hour, "", true)
		return
	if actor != null and is_instance_valid(actor):
		actor.end_driven_control()
		actor.face_towards_world_pos(actor.current_anchor_pos + Vector3(0.0, 0.0, 2.0), 3.0)
		actor.show_pixel_bubble("sparkle", "", 2.4)
	p["mode"] = "idle"
	p["day_key"] = day_key
	p["slot_hour"] = hour
	p["waypoint_timer"] = 6.0
	p["path_wps"] = []
	p["path_idx"] = 0
	p["path_dirty"] = false
	p.erase("_mover_delegated")
	p.erase("_mover_goal_cell")
	plans[c] = p


func get_activity_label(vid: String, compact: bool = false) -> String:
	var cid := vid.strip_edges().to_lower()
	if is_partner_visiting_home(cid):
		return "来做客" if compact else "正在家里做客"
	var p := plans.get(cid, {}) as Dictionary
	if String(p.get("mode", "")) == "in_cabin":
		var c_room := String(p.get("cabin_room", "main"))
		if c_room == "upstairs":
			return "搭档小屋" if compact else "搭档小屋 · 二楼"
		return "搭档小屋" if compact else "搭档小屋 · 一楼前厅"
	if String(p.get("mode", "")) == "walk_to_cabin":
		return "返回小屋" if compact else "正在走回搭档小屋"
	if String(p.get("mode", "")) == "walk_to_seat":
		return "去歇脚" if compact else "正走去找个座位歇脚"
	if String(p.get("mode", "")) == "seated":
		return "静坐小憩" if compact else "正在户外椅凳上惬意小憩"
	var act: Dictionary = p.get("activity", ACTIVITIES[0]) as Dictionary
	return String(act.get("short" if compact else "label", "广场漫步"))


func is_partner_in_cabin(vid: String = "starter_uchi") -> bool:
	var cid := vid.strip_edges().to_lower()
	return String((plans.get(cid, {}) as Dictionary).get("mode", "")) == "in_cabin"


func get_partner_cabin_room(vid: String = "starter_uchi") -> String:
	var cid := vid.strip_edges().to_lower()
	var p := plans.get(cid, {}) as Dictionary
	if String(p.get("mode", "")) != "in_cabin":
		return ""
	return String(p.get("cabin_room", "main"))


func is_partner_sleeping_in_cabin(vid: String = "starter_uchi") -> bool:
	var cid := vid.strip_edges().to_lower()
	var p := plans.get(cid, {}) as Dictionary
	return String(p.get("mode", "")) == "in_cabin" and String(p.get("cabin_room", "")) == "upstairs" and String(p.get("cabin_phase", "")) == "sleep"


func _cabin_activity_for(room_id: String, clock_hour: int) -> Dictionary:
	if room_id == "upstairs":
		if is_partner_sleep_hours(clock_hour, _last_villagers):
			return {"id": "cabin_sleep", "label": "搭档小屋 · 二楼", "short": "搭档小屋", "bubble": "sleep"}
		return {"id": "cabin_upstairs", "label": "搭档小屋 · 二楼", "short": "搭档小屋", "bubble": "music"}
	return {"id": "cabin_duty", "label": "搭档小屋 · 一楼前厅", "short": "搭档小屋", "bubble": "sparkle"}


func _emit_life_event(cid: String, kind: String, summary: String, details: Dictionary = {}, participants: Array = [], cooldown_s: float = 180.0) -> void:
	if summary.is_empty() or not on_life_event.is_valid():
		return
	var parts: Array = participants if not participants.is_empty() else [cid]
	on_life_event.call(cid, kind, summary, details, parts, cooldown_s)


func _seat_base_label(spid: String, tile_map: IsleTileMapScript) -> Dictionary:
	## {"name": String, "named": bool}. `named` is false when the seat's item name cannot be resolved,
	## so callers never write a "first time" memory for an unnamed seat ("第一次在椅子上坐了会儿").
	if spid in ["plaza_garden_bench", "plaza_bench"]:
		return {"name": "广场长椅", "named": true}
	if tile_map != null and tile_map.placements.has(spid):
		var bp: Dictionary = tile_map.placements[spid] as Dictionary
		var iid := String(bp.get("item_id", ""))
		if _bound_db != null and not iid.is_empty() and _bound_db.has_method("get_item_name"):
			var nm := String(_bound_db.call("get_item_name", iid)).strip_edges()
			if not nm.is_empty():
				return {"name": nm, "named": true}
	return {"name": "椅子", "named": false}


func _resolve_seat_display_name(spid: String, tile_map: IsleTileMapScript) -> String:
	return String(_seat_base_label(spid, tile_map).get("name", "椅子"))


func resolve_seat_label(spid: String, tile_map: IsleTileMapScript) -> Dictionary:
	## {"name", "phrase", "named"}. `phrase` disambiguates same-named seats by position, so two
	## identical chairs never produce two indistinguishable "第一次在X上坐了会儿" diary lines.
	var base := _seat_base_label(spid, tile_map)
	var nm := String(base.get("name", "椅子"))
	return {"name": nm, "phrase": _seat_phrase_with_qualifier(spid, nm, tile_map), "named": bool(base.get("named", false))}


func _seat_phrase_with_qualifier(spid: String, base: String, tile_map: IsleTileMapScript) -> String:
	if tile_map == null or base.is_empty() or base == "椅子":
		return base
	var peers: Array = [] # [pid, cx, cz] of every seat placement sharing this display name
	for pid_k in tile_map.placements.keys():
		var pid := String(pid_k)
		var entry: Dictionary = tile_map.placements[pid_k] as Dictionary
		if not _is_outdoor_seat_placement(entry, _bound_db):
			continue
		if String(_seat_base_label(pid, tile_map).get("name", "")) != base:
			continue
		peers.append([pid, int(entry.get("cx", 0)), int(entry.get("cz", 0))])
	if peers.size() < 2:
		return base
	var target: Array = []
	for pr in peers:
		if String(pr[0]) == spid:
			target = pr
	if target.is_empty():
		return base
	var min_x := 1 << 30
	var max_x := -(1 << 30)
	var min_z := 1 << 30
	var max_z := -(1 << 30)
	for pr in peers:
		min_x = mini(min_x, int(pr[1]))
		max_x = maxi(max_x, int(pr[1]))
		min_z = mini(min_z, int(pr[2]))
		max_z = maxi(max_z, int(pr[2]))
	var span_x := max_x - min_x
	var span_z := max_z - min_z
	if span_x <= 0 and span_z <= 0:
		return base
	# +x is east and +z is south on this grid (see IsleTileMapScript ramp/bridge directions).
	var use_x := span_x >= span_z
	var lo := min_x if use_x else min_z
	var hi := max_x if use_x else max_z
	var v := int(target[1]) if use_x else int(target[2])
	var side := "中间的"
	if v == hi and v != lo:
		side = "靠东边的" if use_x else "靠南边的"
	elif v == lo and v != hi:
		side = "靠西边的" if use_x else "靠北边的"
	return "%s%s" % [side, base]


func place_partner_in_cabin(
	vid: String,
	villagers: Variant,
	tile_map: IsleTileMapScript,
	world_props: Variant = null,
	day_key: int = 0,
	clock_hour: int = 10,
	room_override: String = "",
	record_event: bool = true
) -> void:
	var cid := vid.strip_edges().to_lower()
	if villagers == null or tile_map == null or bool(villagers.get("cabin_pending")):
		return
	if not control.has(cid):
		control[cid] = {"owner": "autonomy", "prio": PRIO_AUTONOMY, "gen": 1, "player_gen": -1, "agent_leases": {}, "player_holds": {}}
	if get_owner(cid) != "autonomy":
		return
	if force_land_resident_swim.is_valid():
		force_land_resident_swim.call(cid)
	var wp: Variant = world_props if world_props != null else _last_world_props
	var porch_cell := resolve_cabin_porch_cell(villagers, tile_map, null, cid)
	if porch_cell.x < 0:
		return
	var actor: ValleyResidentActor = null
	if wp != null and wp.has_method("get_npc_actor"):
		actor = wp.call("get_npc_actor", cid) as ValleyResidentActor
	_release_seat_booking_for(cid, true, wp, tile_map)
	if actor != null and is_instance_valid(actor):
		actor.end_driven_control()
		if porch_cell.x >= 0 and tile_map != null:
			var pw := tile_map.cell_center_world(porch_cell.x, porch_cell.y)
			actor.current_anchor_pos = pw
			actor.position = pw
		actor.visible = false
	var target_room := room_override if not room_override.is_empty() else get_partner_target_cabin_room(clock_hour, _last_villagers)
	if target_room.is_empty():
		target_room = "main"
	var phase := "sleep" if (target_room == "upstairs" and is_partner_sleep_hours(clock_hour, _last_villagers)) else ("relax" if target_room == "upstairs" else "duty")
	var prev: Dictionary = plans.get(cid, {}) as Dictionary
	var prev_mode := String(prev.get("mode", ""))
	var prev_room := String(prev.get("cabin_room", ""))
	var prev_phase := String(prev.get("cabin_phase", ""))
	plans[cid] = {
		"day_key": day_key,
		"slot_hour": clock_hour,
		"activity": _cabin_activity_for(target_room, clock_hour),
		"cabin_room": target_room,
		"cabin_phase": phase,
		"cabin_stint_s": 0.0,
		"target_cell": porch_cell if porch_cell.x >= 0 else Vector2i(56, 63),
		"waypoint_timer": 6.0,
		"mode": "in_cabin",
		"resume_mode": "",
		"path_wps": [],
		"path_idx": 0,
		"path_dirty": false,
		"seat_pid": "",
		"seat": {},
		"seat_stand_pos": Vector3.INF,
		"seat_timer": 0.0,
		"seat_prop": "",
		"social_timer": 0.0,
		"wish_timer": 75.0,
		"weather_prop": String(prev.get("weather_prop", "")),
		"replan_seq": int(prev.get("replan_seq", 0)) + 1,
	}
	if record_event and cid == "starter_uchi" and (prev_mode != "in_cabin" or prev_room != target_room or prev_phase != phase):
		if target_room == "upstairs":
			var kind_c := "sleep" if phase == "sleep" else "rest"
			var sum_c := "回小屋二楼睡下了" if phase == "sleep" else "回小屋二楼歇了会儿"
			_emit_life_event(cid, kind_c, sum_c, {"room": "upstairs", "phase": phase}, [cid], 240.0)
		else:
			_emit_life_event(cid, "shop", "回到小屋照看店面", {"room": "main", "phase": phase}, [cid], 240.0)


var _cabin_duty_defer_rem: Dictionary = {} # cid -> remaining_sec (sim delta, never wall-clock!)


func defer_cabin_duty(vid: String = "starter_uchi", seconds: float = 30.0) -> void:
	var cid := vid.strip_edges().to_lower()
	if cid.is_empty() or seconds <= 0.0:
		return
	var prev_rem := float(_cabin_duty_defer_rem.get(cid, 0.0))
	if seconds > prev_rem:
		_cabin_duty_defer_rem[cid] = seconds


func clear_cabin_duty_defer(vid: String = "starter_uchi") -> void:
	var cid := vid.strip_edges().to_lower()
	if not cid.is_empty():
		_cabin_duty_defer_rem.erase(cid)


func is_cabin_duty_deferred(vid: String = "starter_uchi") -> bool:
	var cid := vid.strip_edges().to_lower()
	return float(_cabin_duty_defer_rem.get(cid, 0.0)) > 0.0


func sync_partner_schedule_on_boot_or_jump(
	vid: String,
	villagers: Variant,
	tile_map: IsleTileMapScript,
	world_props: Variant = null,
	day_key: int = 0,
	clock_hour: int = 10
) -> void:
	var cid := vid.strip_edges().to_lower()
	if villagers == null or tile_map == null or not bool(villagers.get("manager_only")) or bool(villagers.get("cabin_pending")):
		return
	if get_owner(cid) != "autonomy":
		return
	clear_cabin_duty_defer(cid)
	var target_room := get_partner_target_cabin_room(clock_hour, _last_villagers)
	if not target_room.is_empty():
		place_partner_in_cabin(cid, villagers, tile_map, world_props, day_key, clock_hour, target_room, false)
	elif is_partner_in_cabin(cid):
		emerge_partner_from_cabin(cid, world_props, 0.0)


func is_partner_visiting_home(vid: String = "starter_uchi") -> bool:
	var cid := vid.strip_edges().to_lower()
	return bool(_visiting_home_cids.get(cid, false))


func set_partner_visiting_home(vid: String, active: bool, world_props: Variant = null) -> void:
	## R5-01: explicit runtime location transition for home visits inside `home:player`.
	## While active, the resident is indoors (outdoor actor hidden & outdoor autonomy skipped).
	var cid := vid.strip_edges().to_lower()
	if cid.is_empty():
		return
	var wp: Variant = world_props if world_props != null else _last_world_props
	var actor: ValleyResidentActor = null
	if wp != null and wp.has_method("get_npc_actor"):
		actor = wp.call("get_npc_actor", cid) as ValleyResidentActor
	if active:
		if force_land_resident_swim.is_valid():
			force_land_resident_swim.call(cid)
		_visiting_home_cids[cid] = true
		_seat_exec_id.erase(cid)
		_release_seat_booking_for(cid, false, wp, _last_tile_map)
		if actor != null and is_instance_valid(actor):
			actor.end_driven_control()
			actor.visible = false
		var p_in: Dictionary = plans.get(cid, {}) as Dictionary
		p_in["location"] = "home_visit"
		p_in["mode"] = "home_visit"
		p_in["path_wps"] = []
		p_in["path_idx"] = 0
		p_in["path_dirty"] = false
		p_in.erase("_mover_delegated")
		p_in.erase("_mover_goal_cell")
		plans[cid] = p_in
	else:
		_visiting_home_cids.erase(cid)
		if plans.has(cid):
			var p_out: Dictionary = plans[cid] as Dictionary
			if String(p_out.get("location", "")) == "home_visit":
				p_out["location"] = "main_island"
			if String(p_out.get("mode", "")) == "home_visit":
				p_out["mode"] = "idle"
				p_out["waypoint_timer"] = 1.6
				p_out["path_wps"] = []
				p_out["path_idx"] = 0
				p_out["path_dirty"] = false
			plans[cid] = p_out
		if actor != null and is_instance_valid(actor) and not is_partner_in_cabin(cid):
			actor.visible = true


func enter_mystery_tour(vid: String = "starter_uchi", world_props: Variant = null, tile_map: IsleTileMapScript = null) -> void:
	## R4-08: explicit location & occupancy transition on Mystery Tour departure so main-island
	## `in_cabin` / `seated` / `_occupied_seats` never bleed onto the tour island.
	var cid := vid.strip_edges().to_lower()
	if cid.is_empty():
		return
	_visiting_home_cids.erase(cid)
	var wp: Variant = world_props if world_props != null else _last_world_props
	var tm: IsleTileMapScript = tile_map if tile_map != null else _last_tile_map
	_seat_exec_id.erase(cid)
	_release_seat_booking_for(cid, false, wp, tm)
	var p: Dictionary = plans.get(cid, {}) as Dictionary
	p["mode"] = "idle"
	p["location"] = "mystery_tour"
	p["cabin_room"] = ""
	p["cabin_phase"] = ""
	p["seat_pid"] = ""
	p["seat_socket_uid"] = ""
	p["seat"] = {}
	p["seat_stand_pos"] = Vector3.INF
	p["seat_timer"] = 0.0
	p["seat_prop"] = ""
	p["resume_mode"] = ""
	p["path_wps"] = []
	p["path_idx"] = 0
	p["path_dirty"] = false
	p["waypoint_timer"] = 6.0
	p["activity"] = ACTIVITIES[0]
	p.erase("_mover_delegated")
	p.erase("_mover_goal_cell")
	plans[cid] = p


func leave_mystery_tour(vid: String, villagers: Variant, tile_map: IsleTileMapScript, world_props: Variant = null, day_key: int = 0, clock_hour: int = 10) -> void:
	## R4-08: restore main-island location and reconcile schedule when returning from Mystery Tour.
	var cid := vid.strip_edges().to_lower()
	if cid.is_empty():
		return
	if plans.has(cid):
		var p: Dictionary = plans[cid] as Dictionary
		p["location"] = "main_island"
		plans[cid] = p
	if get_owner(cid) == "autonomy":
		sync_partner_schedule_on_boot_or_jump(cid, villagers, tile_map, world_props, day_key, clock_hour)


func emerge_partner_from_cabin(vid: String = "starter_uchi", world_props: Variant = null, grace_seconds: float = 35.0) -> void:
	var cid := vid.strip_edges().to_lower()
	if grace_seconds > 0.0:
		defer_cabin_duty(cid, grace_seconds)
	var wp: Variant = world_props if world_props != null else _last_world_props
	if wp != null and wp.has_method("get_npc_actor"):
		var actor: ValleyResidentActor = wp.call("get_npc_actor", cid) as ValleyResidentActor
		if actor != null and is_instance_valid(actor):
			if not actor.visible and _last_villagers != null and _last_tile_map != null:
				var porch := resolve_cabin_porch_cell(_last_villagers, _last_tile_map, null, cid)
				if porch.x >= 0:
					var pw := _last_tile_map.cell_center_world(porch.x, porch.y)
					actor.current_anchor_pos = pw
					actor.position = pw
			actor.visible = true
	if plans.has(cid):
		var p := plans[cid] as Dictionary
		if String(p.get("mode", "")) == "in_cabin":
			p["mode"] = "idle"
			p["cabin_room"] = ""
			p["cabin_phase"] = ""
			p["activity"] = ACTIVITIES[0]
			p["waypoint_timer"] = 6.0
			plans[cid] = p


static func resolve_cabin_porch_cell(villagers: Variant, tile_map: IsleTileMapScript, nav: IsleTileNavScript = null, cid: String = "starter_uchi") -> Vector2i:
	if villagers == null or tile_map == null:
		return Vector2i(-1, -1)
	var ros_v: Variant = villagers.get("roster")
	if not (ros_v is Dictionary) or not (ros_v as Dictionary).has(cid):
		return Vector2i(-1, -1)
	var vr := (ros_v as Dictionary)[cid] as Dictionary
	var hc: Array = vr.get("house_cell", [-1, -1]) as Array
	if hc.size() < 2 or int(hc[0]) < 0 or int(hc[1]) < 0:
		return Vector2i(-1, -1)
	var hx := int(hc[0])
	var hz := int(hc[1])
	var bld := tile_map.get_placement_at(hx, hz)
	var bw := maxi(1, int(bld.get("w", 3)))
	var bh := maxi(1, int(bld.get("h", 3)))
	var mid_x := hx + bw / 2
	var candidates: Array[Vector2i] = [
		Vector2i(mid_x, hz + bh),
		Vector2i(mid_x, hz + bh + 1),
		Vector2i(mid_x - 1, hz + bh),
		Vector2i(mid_x + 1, hz + bh),
		Vector2i(mid_x - 1, hz + bh + 1),
		Vector2i(mid_x + 1, hz + bh + 1),
	]
	for cand in candidates:
		if not tile_map.in_bounds(cand.x, cand.y):
			continue
		if nav != null:
			if nav.is_walkable(cand.x, cand.y):
				return cand
		elif tile_map.get_walkable_land(cand.x, cand.y):
			return cand
	return Vector2i(-1, -1)


func walk_partner_to_plaza(
	vid: String,
	tile_map: IsleTileMapScript,
	tile_nav: Variant = null,
	world_props: Variant = null,
	day_key: int = 0,
	clock_hour: int = 10
) -> bool:
	var cid := vid.strip_edges().to_lower()
	if tile_map == null:
		return false
	if not control.has(cid):
		control[cid] = {"owner": "autonomy", "prio": PRIO_AUTONOMY, "gen": 1, "player_gen": -1, "agent_leases": {}, "player_holds": {}}
	if get_owner(cid) != "autonomy":
		return false
	var nav := _resolve_nav(tile_map, tile_nav)
	var po := tile_map.get_plaza_origin()
	var target_cell := Vector2i(-1, -1)
	for cand in [Vector2i(po.x + 2, po.y + 3), Vector2i(po.x + 3, po.y + 3), Vector2i(po.x + 2, po.y + 4), Vector2i(po.x + 3, po.y + 4)]:
		if nav.is_walkable(cand.x, cand.y):
			target_cell = cand
			break
	if target_cell.x < 0:
		return false
	var wp: Variant = world_props if world_props != null else _last_world_props
	var actor: ValleyResidentActor = null
	if wp != null and wp.has_method("get_npc_actor"):
		actor = wp.call("get_npc_actor", cid) as ValleyResidentActor
	_release_seat_booking_for(cid, true, wp, tile_map)
	var prev: Dictionary = plans.get(cid, {}) as Dictionary
	var prev_wprop := String(prev.get("weather_prop", ""))
	var target_w := tile_map.cell_center_world(target_cell.x, target_cell.y)
	var path_wps: Array = []
	var path_dirty := true
	if actor != null and is_instance_valid(actor):
		actor.visible = true
		var pres := nav.find_path_world(actor.current_anchor_pos, target_w, false, false)
		if bool(pres.get("ok", false)):
			path_wps = pres.get("waypoints", []) as Array
			path_dirty = false
	_greet_cds[cid] = 20.0
	plans[cid] = {
		"day_key": day_key,
		"slot_hour": clock_hour,
		"activity": {"id": "wait_plaza_site", "label": "在广场等候选址", "short": "等候选址", "bubble": "sparkle"},
		"target_cell": target_cell,
		"waypoint_timer": 6.0,
		"mode": "walk",
		"resume_mode": "",
		"path_wps": path_wps,
		"path_idx": 1 if path_wps.size() > 1 else 0,
		"path_dirty": path_dirty,
		"_best_porch_dist": 9999.0,
		"_stall_s": 0.0,
		"_stall_repaths": 0,
		"seat_pid": "",
		"seat": {},
		"seat_stand_pos": Vector3.INF,
		"seat_timer": 0.0,
		"seat_prop": "",
		"social_timer": 0.0,
		"wish_timer": 75.0,
		"weather_prop": prev_wprop,
		"replan_seq": int(prev.get("replan_seq", 0)) + 1,
	}
	return true


func send_to_cabin(
	vid: String,
	villagers: Variant,
	tile_map: IsleTileMapScript,
	tile_nav: Variant = null,
	world_props: Variant = null,
	day_key: int = 0,
	clock_hour: int = 10
) -> bool:
	var cid := vid.strip_edges().to_lower()
	if villagers == null or tile_map == null or bool(villagers.get("cabin_pending")):
		return false
	if not control.has(cid):
		control[cid] = {"owner": "autonomy", "prio": PRIO_AUTONOMY, "gen": 1, "player_gen": -1, "agent_leases": {}, "player_holds": {}}
	if get_owner(cid) != "autonomy":
		return false
	var nav := _resolve_nav(tile_map, tile_nav)
	var porch_cell := resolve_cabin_porch_cell(villagers, tile_map, nav, cid)
	if porch_cell.x < 0:
		return false
	var wp: Variant = world_props if world_props != null else _last_world_props
	var actor: ValleyResidentActor = null
	if wp != null and wp.has_method("get_npc_actor"):
		actor = wp.call("get_npc_actor", cid) as ValleyResidentActor
	_release_seat_booking_for(cid, true, wp, tile_map)
	var prev: Dictionary = plans.get(cid, {}) as Dictionary
	var prev_wprop := String(prev.get("weather_prop", ""))
	var target_w := tile_map.cell_center_world(porch_cell.x, porch_cell.y)
	var path_wps: Array = []
	var path_dirty := true
	if actor != null and is_instance_valid(actor):
		actor.visible = true
		var pres := nav.find_path_world(actor.current_anchor_pos, target_w, false, false)
		if bool(pres.get("ok", false)):
			path_wps = pres.get("waypoints", []) as Array
			path_dirty = false
	_greet_cds[cid] = 25.0
	plans[cid] = {
		"day_key": day_key,
		"slot_hour": clock_hour,
		"activity": {"id": "return_cabin", "label": "正在走回搭档小屋", "short": "返回小屋", "bubble": "sparkle"},
		"target_cell": porch_cell,
		"waypoint_timer": 5.5,
		"mode": "walk_to_cabin",
		"resume_mode": "",
		"path_wps": path_wps,
		"path_idx": 1 if path_wps.size() > 1 else 0,
		"path_dirty": path_dirty,
		"_best_porch_dist": 9999.0,
		"_stall_s": 0.0,
		"_stall_repaths": 0,
		"seat_pid": "",
		"seat": {},
		"seat_stand_pos": Vector3.INF,
		"seat_timer": 0.0,
		"seat_prop": "",
		"social_timer": 0.0,
		"wish_timer": 75.0,
		"weather_prop": prev_wprop,
		"replan_seq": int(prev.get("replan_seq", 0)) + 1,
		"_blocked_repath": false,
		"_blocked_count": 0,
	}
	return true


func on_agent_lease_acquired(vid: String, lease_id: String = "") -> int:
	var r := claim(vid, "agent", lease_id)
	return int(r.get("gen", -1))


func on_agent_lease_ended(vid: String, clock_hour: int, day_key: int, world_seed: int, tile_map: IsleTileMapScript, lease_id: String = "") -> bool:
	var was_released := release(vid, "agent", -1, clock_hour, day_key, world_seed, tile_map, lease_id)
	var cid := vid.strip_edges().to_lower()
	if was_released and get_owner(cid) == "autonomy" and not is_partner_sleep_hours(clock_hour, _last_villagers) and not is_partner_in_cabin(cid):
		defer_cabin_duty(cid, 30.0)
		## R5-02: if the Agent cancelled an in-flight `walk_to_cabin` before disconnecting (so no
		## active mover is driving them), clear the stale `walk_to_cabin` plan to `idle` so the
		## 30s defer actually keeps them outdoors. (If a mover IS still actively walking, leave it!)
		if plans.has(cid) and String((plans[cid] as Dictionary).get("mode", "")) == "walk_to_cabin":
			var mover_running := is_mover_active.is_valid() and bool(is_mover_active.call(cid))
			if not mover_running:
				var p_d: Dictionary = plans[cid] as Dictionary
				p_d["mode"] = "idle"
				p_d["waypoint_timer"] = 4.0
				p_d["path_wps"] = []
				p_d["path_idx"] = 0
				p_d["path_dirty"] = false
				p_d.erase("_mover_delegated")
				p_d.erase("_mover_goal_cell")
				plans[cid] = p_d
	return was_released


func _collect_autonomy_resident_ids(vil: Variant) -> Array[String]:
	var out: Array[String] = []
	if vil == null:
		return out
	var ros_v: Variant = vil.get("roster")
	if ros_v is Dictionary:
		for vid_k in (ros_v as Dictionary).keys():
			var cid := String(vid_k).strip_edges().to_lower()
			if not cid.is_empty() and cid != "clover" and not out.has(cid):
				out.append(cid)
	var rs: Variant = vil.get("_residents_store")
	if rs != null and rs.has_method("list_resident_ids"):
		for rcid_v in (rs.call("list_resident_ids") as Array):
			var rcid := String(rcid_v).strip_edges().to_lower()
			if not rcid.is_empty() and rcid != "clover" and not out.has(rcid):
				out.append(rcid)
	return out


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
	for cid in _collect_autonomy_resident_ids(vil):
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


func _collect_solid_other_actors(self_actor: ValleyResidentActor, world_props: Variant = null, p_actor: ValleyResidentActor = null) -> Array:
	var out: Array = []
	var pl := _outdoor_player_actor(p_actor)
	if pl != null and pl != self_actor:
		out.append(pl)
	var wp: Variant = world_props if world_props != null else _last_world_props
	if wp != null:
		var npc_map: Variant = wp.get("_npc_actors")
		if npc_map is Dictionary:
			for nv in (npc_map as Dictionary).values():
				if nv is ValleyResidentActor and is_instance_valid(nv) and nv != self_actor and (nv as ValleyResidentActor).visible:
					out.append(nv)
	return out


func _resolve_npc_actor_overlap(actor: ValleyResidentActor, tile_map: IsleTileMapScript, other_actors: Array, delta: float, cid_seed: String = "") -> bool:
	## Smoothly glides a standing autonomous NPC out of any accidental body overlap (e.g. spawn/emerge/stand-up).
	if actor == null or tile_map == null or other_actors.is_empty() or delta <= 0.0:
		return false
	if not actor.visible or actor.is_seated_or_seating() or actor.is_getting_up():
		return false
	var cur_p := actor.current_anchor_pos
	var ov := IsleMotorScript.find_overlapping_actor(actor, cur_p, other_actors, IsleMotorScript.ACTOR_SEP_OUTDOOR_M, IsleMotorScript.ACTOR_SEP_OUTDOOR_SEATED_M)
	if ov.is_empty():
		return false
	var pen := float(ov["pen"])
	var step_len := clampf(pen + 0.04, 0.04, maxf(0.10, 2.4 * delta))
	var away: Vector2 = ov["away_xz"] as Vector2
	if float(ov["dist"]) <= 0.005:
		var ang0 := float(absi(cid_seed.hash()) % 8) * (PI * 0.25)
		away = Vector2(cos(ang0), sin(ang0))
	var hand := 1.0 if (absi(cid_seed.hash()) % 2 == 0) else -1.0
	var cur_solid_state := [-1]
	for deg in [0.0, 35.0 * hand, -35.0 * hand, 75.0 * hand, -75.0 * hand, 115.0 * hand, -115.0 * hand, 160.0 * hand]:
		var d := away.rotated(deg_to_rad(deg))
		var cand := Vector3(cur_p.x + d.x * step_len, 0.0, cur_p.z + d.y * step_len)
		cand.y = tile_map.world_surface_y(cand.x, cand.z)
		if _can_npc_step_to(actor, tile_map, cur_p, cand, other_actors, cur_solid_state):
			actor.apply_driven_motion(cand, d, step_len, 0.0)
			return true
	return false


func _get_npc_passing(cid: String) -> ResidentPassingScript:
	if not _npc_passing.has(cid):
		_npc_passing[cid] = ResidentPassingScript.new()
	return _npc_passing[cid] as ResidentPassingScript


func _compute_npc_pursuit(cur_p: Vector3, wps: Array, pidx: int, lookahead_m: float, tile_map: IsleTileMapScript = null) -> Dictionary:
	var n := wps.size()
	if pidx >= n:
		return {"target": cur_p, "rem_m": 0.0}
	var p2 := Vector2(cur_p.x, cur_p.z)
	var w0 := wps[pidx] as Vector3
	var d0 := Vector2(w0.x, w0.z) - p2
	var l0 := d0.length()
	var rem_total := l0
	for j in range(pidx + 1, n):
		var a_j := wps[j - 1] as Vector3
		var b_j := wps[j] as Vector3
		rem_total += Vector2(b_j.x - a_j.x, b_j.z - a_j.z).length()
	if pidx >= n - 1 or l0 >= lookahead_m:
		return {"target": w0, "rem_m": rem_total}
	var rem_l := lookahead_m - l0
	var carrot := w0
	var idx := pidx
	while idx < n - 1 and rem_l > 0.001:
		var va := wps[idx] as Vector3
		var vb := wps[idx + 1] as Vector3
		if absf(vb.y - va.y) > 0.35:
			break
		var seg := Vector2(vb.x - va.x, vb.z - va.z)
		var sl := seg.length()
		if sl <= 0.001:
			idx += 1
			continue
		if rem_l <= sl:
			var t := rem_l / sl
			carrot = Vector3(lerpf(va.x, vb.x, t), lerpf(va.y, vb.y, t), lerpf(va.z, vb.z, t))
			break
		carrot = vb
		rem_l -= sl
		idx += 1
	if tile_map != null:
		var mid_x := (cur_p.x + carrot.x) * 0.5
		var mid_z := (cur_p.z + carrot.z) * 0.5
		var cc := IsleTileMapScript.world_to_cell(cur_p.x, cur_p.z)
		var mc := IsleTileMapScript.world_to_cell(mid_x, mid_z)
		if not tile_map.in_bounds(mc.x, mc.y) or not tile_map.get_walkable_land(mc.x, mc.y) or tile_map.is_water_cell(mc.x, mc.y) or tile_map.get_height(mc.x, mc.y) != tile_map.get_height(cc.x, cc.y):
			return {"target": w0, "rem_m": rem_total}
	return {"target": carrot, "rem_m": rem_total}


func _step_actor_safely(
	actor: ValleyResidentActor,
	tile_map: IsleTileMapScript,
	cur_p: Vector3,
	wp_pos: Vector3,
	step_len: float,
	avoid_player: bool = true,
	other_actors: Array = [],
	cid_seed: String = ""
) -> Vector3:
	var d2 := Vector2(wp_pos.x - cur_p.x, wp_pos.z - cur_p.z)
	if d2.length_squared() <= 0.00001:
		return cur_p
	var dir := d2.normalized()
	var solid_actors: Array = other_actors if not other_actors.is_empty() else _collect_solid_other_actors(actor)
	var hand := 1.0 if (absi(cid_seed.hash()) % 2 == 0) else -1.0
	var cur_solid_state := [-1] # lazily evaluated ONCE per step across all candidate probes

	# 1. Proactive tangential circle-steering around nearby player / NPCs (NEVER cancels to zero head-on!)
	if avoid_player and not solid_actors.is_empty():
		var near_blk: ValleyResidentActor = null
		var near_d_sq := 1.24 * 1.24
		var near_req := IsleMotorScript.ACTOR_SEP_OUTDOOR_M
		for o_v in solid_actors:
			if not (o_v is ValleyResidentActor):
				continue
			var other := o_v as ValleyResidentActor
			if other == actor or not is_instance_valid(other) or not other.visible:
				continue
			if absf(other.current_anchor_pos.y - cur_p.y) > IsleMotorScript.ACTOR_SEP_MAX_DY_M:
				continue
			var diff_o := Vector2(cur_p.x - other.current_anchor_pos.x, cur_p.z - other.current_anchor_pos.z)
			var od_sq := diff_o.length_squared()
			if od_sq >= near_d_sq:
				continue
			var req_o := IsleMotorScript.ACTOR_SEP_OUTDOOR_SEATED_M if (other.is_seated_or_seating() or other.is_getting_up()) else IsleMotorScript.ACTOR_SEP_OUTDOOR_M
			var req_pad := req_o + 0.06
			var moving_into := (od_sq < req_pad * req_pad) or (od_sq > 0.000025 and (-diff_o).dot(dir) > 0.12 * sqrt(od_sq))
			if moving_into:
				near_d_sq = od_sq
				near_blk = other
				near_req = req_o
		if near_blk != null:
			var near_d := sqrt(near_d_sq)
			var bp := near_blk.current_anchor_pos
			var diff_b := Vector2(cur_p.x - bp.x, cur_p.z - bp.z)
			var away_b := (diff_b / near_d) if near_d > 0.005 else Vector2(-dir.y * hand, dir.x * hand)
			var tang_l := Vector2(-away_b.y, away_b.x)
			var tang_r := Vector2(away_b.y, -away_b.x)
			var dot_l := tang_l.dot(dir)
			var dot_r := tang_r.dot(dir)
			var tang_pref := tang_r if (dot_r > dot_l + 0.05 or (absf(dot_r - dot_l) <= 0.05 and hand >= 0.0)) else tang_l
			var tang_alt := tang_l if tang_pref == tang_r else tang_r
			var steer_dirs: Array[Vector2] = []
			if near_d < near_req:
				# Already overlapping: prioritize escaping cleanly outward first!
				steer_dirs = [
					away_b,
					(away_b * 0.78 + tang_pref * 0.62).normalized(),
					(away_b * 0.78 + tang_alt * 0.62).normalized(),
					tang_pref,
					tang_alt,
					(tang_pref * 0.65 - away_b * 0.35).normalized(),
					(tang_alt * 0.65 - away_b * 0.35).normalized(),
				]
			else:
				# Approaching personal space: curve smoothly around their shoulder!
				steer_dirs = [
					(dir * 0.50 + tang_pref * 0.86).normalized(),
					tang_pref,
					(tang_pref * 0.76 + away_b * 0.65).normalized(),
					(dir * 0.50 + tang_alt * 0.86).normalized(),
					tang_alt,
					(tang_alt * 0.76 + away_b * 0.65).normalized(),
					away_b,
				]
			for sdir: Vector2 in steer_dirs:
				if sdir.length_squared() < 0.01:
					continue
				var cand_s := Vector3(cur_p.x + sdir.x * step_len, 0.0, cur_p.z + sdir.y * step_len)
				cand_s.y = tile_map.world_surface_y(cand_s.x, cand_s.z)
				if _can_npc_step_to(actor, tile_map, cur_p, cand_s, solid_actors, cur_solid_state):
					return cand_s

	# 2. Direct step (strictly enforces solid actor collision!)
	var cand_direct := Vector3(cur_p.x + dir.x * step_len, 0.0, cur_p.z + dir.y * step_len)
	cand_direct.y = tile_map.world_surface_y(cand_direct.x, cand_direct.z)
	if _can_npc_step_to(actor, tile_map, cur_p, cand_direct, solid_actors, cur_solid_state):
		return cand_direct

	# 3. Corner-slide & perpendicular detour fallback so 3D prop / actor colliders never freeze NPCs in place!
	var cands: Array[Vector2] = []
	if absf(dir.x) >= absf(dir.y):
		if absf(dir.x) > 0.05:
			cands.append(Vector2(signf(dir.x), 0.0))
		if absf(dir.y) > 0.05:
			cands.append(Vector2(0.0, signf(dir.y)))
	else:
		if absf(dir.y) > 0.05:
			cands.append(Vector2(0.0, signf(dir.y)))
		if absf(dir.x) > 0.05:
			cands.append(Vector2(signf(dir.x), 0.0))
	var perp_l := Vector2(-dir.y, dir.x).normalized()
	var perp_r := Vector2(dir.y, -dir.x).normalized()
	cands.append((dir + (perp_r if hand >= 0.0 else perp_l)).normalized())
	cands.append((dir + (perp_l if hand >= 0.0 else perp_r)).normalized())
	cands.append(perp_r if hand >= 0.0 else perp_l)
	cands.append(perp_l if hand >= 0.0 else perp_r)
	var cur_c := IsleTileMapScript.world_to_cell(cur_p.x, cur_p.z)
	var cc_w := tile_map.cell_center_world(cur_c.x, cur_c.y)
	var to_cc := Vector2(cc_w.x - cur_p.x, cc_w.z - cur_p.z)
	if to_cc.length_squared() > 0.08 * 0.08:
		cands.append(to_cc.normalized())
	for cdir in cands:
		var cand := Vector3(cur_p.x + cdir.x * step_len, 0.0, cur_p.z + cdir.y * step_len)
		cand.y = tile_map.world_surface_y(cand.x, cand.z)
		if _can_npc_step_to(actor, tile_map, cur_p, cand, solid_actors, cur_solid_state):
			return cand
	return Vector3(INF, INF, INF)


func _can_npc_step_to(
	actor: ValleyResidentActor,
	tile_map: IsleTileMapScript,
	cur_p: Vector3,
	next_p: Vector3,
	other_actors: Array = [],
	cur_solid_state: Array = []
) -> bool:
	if tile_map == null:
		return true
	if not other_actors.is_empty():
		if IsleMotorScript.find_blocking_actor(actor, cur_p, next_p, other_actors, IsleMotorScript.ACTOR_SEP_OUTDOOR_M, IsleMotorScript.ACTOR_SEP_OUTDOOR_SEATED_M) != null:
			return false
	var r_m := 0.36
	var cur_c := IsleTileMapScript.world_to_cell(cur_p.x, cur_p.z)
	var cur_c_ok := tile_map.get_walkable_land(cur_c.x, cur_c.y)
	for off in _FOOTPRINT_OFFSETS:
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
			var cur_solid_ok := false
			if not cur_solid_state.is_empty() and int(cur_solid_state[0]) >= 0:
				cur_solid_ok = (int(cur_solid_state[0]) == 1)
			else:
				cur_solid_ok = ValleyPhysicsContract._is_capsule_free_at(w3d.direct_space_state, cur_p, r_m - 0.04, 1.76)
				if not cur_solid_state.is_empty():
					cur_solid_state[0] = 1 if cur_solid_ok else 0
			if cur_solid_ok and not ValleyPhysicsContract._is_capsule_free_at(w3d.direct_space_state, next_p, r_m, 1.76):
				return false
	return true


static func _is_outdoor_seat_placement(entry: Dictionary, db_ref: Variant) -> bool:
	if String(entry.get("kind", "")) != "furniture":
		return false
	var iid := String(entry.get("item_id", "")).strip_edges().to_lower()
	if iid.is_empty():
		return false
	if db_ref != null and db_ref.has_method("has_item") and bool(db_ref.call("has_item", iid)):
		if db_ref.has_method("item_has_tag"):
			return bool(db_ref.call("item_has_tag", iid, "seat")) or bool(db_ref.call("item_has_tag", iid, "chair"))
	return false


func _outdoor_seat_still_exists(spid: String, tile_map: IsleTileMapScript, world_props: Variant = null) -> bool:
	if spid.is_empty():
		return false
	if tile_map != null and tile_map.placements.has(spid):
		return true
	var wp: Variant = world_props if world_props != null else _last_world_props
	if spid == "plaza_garden_bench" and wp != null and wp.has_method("get_plaza_bench_info"):
		var pb: Dictionary = wp.call("get_plaza_bench_info") as Dictionary
		return not pb.is_empty()
	return false


func _find_walkable_stand_for_seat(seat: Dictionary, fallback_cell: Vector2i, tile_map: IsleTileMapScript, nav: IsleTileNavScript) -> Vector2i:
	var sfp: Vector3 = seat.get("stand_front_pos", seat.get("anchor_pos", Vector3.ZERO)) as Vector3
	var sc := IsleTileMapScript.world_to_cell(sfp.x, sfp.z)
	var ref_h := tile_map.get_height(fallback_cell.x, fallback_cell.y) if tile_map.in_bounds(fallback_cell.x, fallback_cell.y) else 0
	if nav.is_walkable(sc.x, sc.y) and tile_map.get_height(sc.x, sc.y) == ref_h:
		return sc
	for off in [Vector2i(0, 1), Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, -1), Vector2i(1, 1), Vector2i(-1, 1)]:
		var pc: Vector2i = fallback_cell + off
		if nav.is_walkable(pc.x, pc.y) and tile_map.get_height(pc.x, pc.y) == ref_h:
			return pc
	return Vector2i(-1, -1)


func _collect_outdoor_seat_candidates(
	cid: String,
	actor_pos: Vector3,
	tile_map: IsleTileMapScript,
	nav: IsleTileNavScript,
	db_ref: Variant,
	world_props: Variant = null,
	max_dist: float = 18.0
) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if tile_map == null or nav == null:
		return out
	var cat_ref: ValleyCatalog = _bound_catalog as ValleyCatalog
	var wp: Variant = world_props if world_props != null else _last_world_props
	# 1. Day-1 Plaza Garden Bench (2-cushion co-sitting centerpiece!)
	if wp != null and wp.has_method("get_plaza_bench_info"):
		var pb_info: Dictionary = wp.call("get_plaza_bench_info") as Dictionary
		if not pb_info.is_empty():
			var pb_wp: Vector3 = pb_info.get("world_pos", Vector3.ZERO) as Vector3
			var d_pb := Vector2(pb_wp.x - actor_pos.x, pb_wp.z - actor_pos.z).length()
			if d_pb <= max_dist:
				var pb_uid := String(pb_info.get("uid", "plaza_garden_bench"))
				var pb_seat := resolve_free_plaza_bench_seat(cat_ref, pb_info, actor_pos, cid)
				if not pb_seat.is_empty():
					var pb_c := IsleTileMapScript.world_to_cell(pb_wp.x, pb_wp.z)
					var pb_stand := _find_walkable_stand_for_seat(pb_seat, pb_c, tile_map, nav)
					if pb_stand.x >= 0:
						var co_pb := has_co_sitter_on_furniture(pb_uid, cid)
						out.append({
							"pid": pb_uid,
							"socket_uid": String(pb_seat.get("socket_uid", pb_uid + ":0")),
							"stand_cell": pb_stand,
							"stand_pos": tile_map.cell_center_world(pb_stand.x, pb_stand.y),
							"seat": pb_seat,
							"dist": d_pb,
							"co_sit": co_pb,
							"score": (d_pb * 0.15 - 8.0) if co_pb else d_pb,
						})
	# 2. Placed outdoor chairs, sofas & benches (per-socket aware!)
	for pid_k in tile_map.placements.keys():
		var pid := String(pid_k)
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
		if dist > max_dist:
			continue
		var seat := resolve_free_outdoor_seat(db_ref, cat_ref, tile_map, entry, actor_pos, cid)
		if seat.is_empty():
			continue
		var best_stand_c := _find_walkable_stand_for_seat(seat, Vector2i(cx + w / 2, cz + h / 2), tile_map, nav)
		if best_stand_c.x < 0:
			continue
		var co_f := has_co_sitter_on_furniture(pid, cid)
		out.append({
			"pid": pid,
			"socket_uid": String(seat.get("socket_uid", pid + ":0")),
			"stand_cell": best_stand_c,
			"stand_pos": tile_map.cell_center_world(best_stand_c.x, best_stand_c.y),
			"seat": seat,
			"dist": dist,
			"co_sit": co_f,
			"score": (dist * 0.15 - 8.0) if co_f else dist,
		})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["score"]) < float(b["score"]))
	return out


func find_free_outdoor_bench_for_hero(
	hero_pos: Vector3,
	tile_map: IsleTileMapScript,
	nav: IsleTileNavScript,
	db_ref: Variant,
	world_props: Variant,
	require_co_sitter: bool = false
) -> Dictionary:
	var cands := _collect_outdoor_seat_candidates("clover", hero_pos, tile_map, nav, db_ref, world_props, 20.0)
	var hero_c := IsleTileMapScript.world_to_cell(hero_pos.x, hero_pos.z)
	for cand in cands:
		if require_co_sitter and not bool(cand.get("co_sit", false)):
			continue
		if not nav.are_cells_connected(hero_c, cand["stand_cell"] as Vector2i):
			continue
		if bool(nav.find_path_world(hero_pos, cand["stand_pos"] as Vector3, false, false).get("ok", false)):
			return cand
	return {}


func _find_nearby_outdoor_seat(
	cid: String,
	actor_pos: Vector3,
	tile_map: IsleTileMapScript,
	nav: IsleTileNavScript,
	db_ref: Variant,
	rng: Variant
) -> Dictionary:
	var cands := _collect_outdoor_seat_candidates(cid, actor_pos, tile_map, nav, db_ref, _last_world_props, 18.0)
	if cands.is_empty():
		return {}
	var acell := IsleTileMapScript.world_to_cell(actor_pos.x, actor_pos.z)
	var pick_n := 1 if bool(cands[0].get("co_sit", false)) else mini(3, cands.size())
	var start_idx: int = int(rng.randi_range(0, pick_n - 1))
	for off in cands.size():
		var chosen: Dictionary = cands[(start_idx + off) % cands.size()]
		if not nav.are_cells_connected(acell, chosen["stand_cell"] as Vector2i):
			continue
		var path_res := nav.find_path_world(actor_pos, chosen["stand_pos"] as Vector3, false, false)
		if bool(path_res.get("ok", false)):
			chosen["path_wps"] = path_res.get("waypoints", [])
			return chosen
	return {}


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


const OPEN_STROLL_ACTIVITIES := [
	{"id": "stroll_plaza", "label": "正在岛上悠闲漫步", "short": "悠闲漫步", "bubble": "music"},
	{"id": "hum_tune", "label": "正在轻轻哼唱岛歌", "short": "哼唱岛歌", "bubble": "music"},
	{"id": "sip_tea", "label": "正在微风里散步小憩", "short": "散步小憩", "bubble": "coffee"},
]


func _plan_for_hour(cid: String, day_key: int, clock_hour: int, world_seed: int, tile_map: IsleTileMapScript) -> void:
	var rng := IsleRngScript.for_stream(world_seed, "routine_%s" % cid, day_key * 24 + posmod(clock_hour, 24))
	var act: Dictionary = OPEN_STROLL_ACTIVITIES[rng.randi_range(0, OPEN_STROLL_ACTIVITIES.size() - 1)]
	var target := Vector2i(56, 63)
	if tile_map != null:
		var po := tile_map.get_plaza_origin()
		var anchor_center := po
		var span_x := 12
		var span_z := 10
		if cid == "starter_uchi" and _last_villagers != null and bool(_last_villagers.get("manager_only")):
			var cabin_c := resolve_cabin_porch_cell(_last_villagers, tile_map, null, cid)
			if cabin_c.x >= 0:
				if is_partner_work_hours(clock_hour):
					anchor_center = cabin_c
					span_x = 6
					span_z = 5
				else:
					anchor_center = Vector2i(int((cabin_c.x + po.x + 3) / 2), int((cabin_c.y + po.y + 3) / 2))
					span_x = 14
					span_z = 12
		for _i in range(24):
			var tx := clampi(anchor_center.x + rng.randi_range(-span_x, span_x), 10, IsleTileMapScript.WIDTH - 12)
			var tz := clampi(anchor_center.y + rng.randi_range(-span_z, span_z), 12, IsleTileMapScript.HEIGHT - 12)
			if tile_map.get_walkable_land(tx, tz):
				target = Vector2i(tx, tz)
				break
	var prev: Dictionary = plans.get(cid, {}) as Dictionary
	var prev_wish_t := float(prev.get("wish_timer", rng.randf_range(55.0, 110.0)))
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
		"seat_stand_pos": Vector3.INF,
		"seat_timer": 0.0,
		"seat_prop": "",
		"social_timer": 0.0,
		"wish_timer": prev_wish_t,
		"weather_prop": prev_wprop,
		"replan_seq": int(prev.get("replan_seq", 0)) + 1,
	}


func _seat_prop(cid: String, rng: IsleRngScript.StreamHandle) -> String:
	var state: Variant = Quirks.settings(_last_villagers, cid)
	if Quirks.enjoys(state, "read") and rng.randf() < 0.7:
		return "book"
	if (Quirks.enjoys(state, "sip_tea") or "贪吃" in Quirks.traits_of(state)) and rng.randf() < 0.65:
		return "croissant"
	return COZY_SEAT_PROPS[rng.randi_range(0, COZY_SEAT_PROPS.size() - 1)]


func _clear_outdoor_hobby_prop(actor: ValleyResidentActor, p: Dictionary) -> void:
	if actor == null or not is_instance_valid(actor):
		return
	var hprop := String(p.get("hobby_prop", ""))
	if not hprop.is_empty():
		p["hobby_prop"] = ""
		if String(actor.equipped_prop_id) == hprop:
			actor.unequip_handheld_prop(false)
			_apply_weather_time_prop_for_actor("", actor, p, _bound_catalog)


func _resident_owns_tool_kind(cid: String, kind: String) -> bool:
	var st: Variant = Quirks.settings(_last_villagers, cid)
	if st == null or not ("pockets" in st) or st.pockets == null or _bound_db == null:
		return false
	var pk: Variant = st.pockets
	for i in range(int(pk.capacity)):
		var sd: Dictionary = pk.get_slot(i) as Dictionary
		if sd.is_empty():
			continue
		var iid := String(sd.get("id", ""))
		if iid.is_empty():
			continue
		if String((_bound_db.get_item(iid) as Dictionary).get("tool_kind", "")) == kind:
			return true
	return false


func _resolve_resident_home_anchor_cell(cid: String, tile_map: IsleTileMapScript) -> Vector2i:
	if tile_map == null or _bound_homes == null:
		return Vector2i(-1, -1)
	var st: Variant = Quirks.settings(_last_villagers, cid)
	if st == null or not ("home_id" in st):
		return Vector2i(-1, -1)
	var hid := String(st.home_id).strip_edges()
	if hid.is_empty() or hid == "home_partner_cabin":
		return Vector2i(-1, -1)
	var pl: Dictionary = _bound_homes.get_home_placement(hid, tile_map) as Dictionary
	if pl.is_empty():
		return Vector2i(-1, -1)
	var cx := int(pl.get("cx", -1))
	var cz := int(pl.get("cz", -1))
	var bw := maxi(2, int(pl.get("w", 3)))
	var bh := maxi(2, int(pl.get("h", 3)))
	if cx < 0 or cz < 0:
		return Vector2i(-1, -1)
	return Vector2i(cx + int(bw / 2), cz + bh + 1)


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
	_clear_outdoor_hobby_prop(actor, p)
	var seq := int(p.get("replan_seq", 0)) + 1
	var rng := IsleRngScript.for_stream(world_seed, "goal_%s_%d" % [cid, seq], day_key * 24 + posmod(clock_hour, 24))
	var last := String(p.get("last_outdoor_activity", ""))
	p["goal_face_pos"] = Vector3.INF
	p.erase("campfire_pos")
	var pl_out := _outdoor_player_actor()
	var player_seated_outdoors := pl_out != null and not pl_out.occupied_socket_uid.is_empty()
	var state: Variant = Quirks.settings(_last_villagers, cid)
	var traits := Quirks.traits_of(state)
	var seat_prob := 0.84 if player_seated_outdoors else 0.42
	var quiet_hours := Quirks.is_night(state, clock_hour, 23)
	if quiet_hours and cid != "starter_uchi":
		# Shorter walks and longer pauses at night, still interruptible by the player.
		p["waypoint_timer"] = rng.randf_range(42.0, 78.0)
		if last != "night_rest":
			p["mode"] = "idle"
			p["last_outdoor_activity"] = "night_rest"
			p["activity"] = {"id": "night_rest", "label": "正在歇脚", "short": "歇脚", "bubble": "sleep"}
			p["replan_seq"] = seq
			return
	if player_seated_outdoors and "内向" in traits:
		seat_prob = 0.25
	elif player_seated_outdoors and ("外向" in traits or "体贴" in traits):
		seat_prob = 0.96
	elif Quirks.enjoys(state, "read") or "悠闲" in traits or "慵懒" in traits:
		seat_prob = 0.68
	elif "勤快" in traits or "活泼" in traits:
		seat_prob = 0.26
	if last != "seated" and not _last_is_raining and rng.randf() < seat_prob:
		var seat_pick := _find_nearby_outdoor_seat(cid, actor.current_anchor_pos, tile_map, nav, db_ref, rng)
		if not seat_pick.is_empty():
			var spid := String(seat_pick["pid"])
			var ssock := String(seat_pick.get("socket_uid", spid + ":0"))
			_claim_outdoor_seat_key(ssock, cid)
			_villager_seat[cid] = ssock
			p["mode"] = "walk_to_seat"
			p["seat_pid"] = spid
			p["seat_socket_uid"] = ssock
			p["seat"] = seat_pick["seat"]
			p["seat_stand_pos"] = seat_pick["stand_pos"]
			p["target_cell"] = seat_pick["stand_cell"]
			p["path_wps"] = seat_pick["path_wps"]
			p["path_idx"] = 0
			p["path_dirty"] = false
			p["replan_seq"] = seq
			return
	# Evening dry-weather plaza campfire gathering (warm hands & hum island melody by the fire!)
	var campfire_prob := 0.62 if Quirks.has_habit_for_hour(state, clock_hour, "campfire") else 0.36
	if last != "campfire_warm" and not _last_is_raining and (clock_hour >= 18 or clock_hour < 6) and _last_world_props != null and rng.randf() < campfire_prob:
		var cf_goal := _find_campfire_gather_spot(actor.current_anchor_pos, tile_map, nav, rng)
		if not cf_goal.is_empty():
			p["activity"] = {"id": "campfire_warm", "label": "正在篝火旁烤火哼歌", "short": "篝火小聚", "bubble": "fire"}
			p["target_cell"] = cf_goal["cell"]
			p["campfire_pos"] = cf_goal["fire_pos"]
			p["mode"] = "walk"
			p["path_wps"] = cf_goal["path_wps"]
			p["path_idx"] = 0
			p["path_dirty"] = false
			p["waypoint_timer"] = rng.randf_range(9.0, 14.0) * Quirks.idle_pause_scale(state)
			p["replan_seq"] = seq
			return
	# Grounded semantic landmark goal (bugs, easels, instruments, tabletop, shoreline, flowers, workbench, bulletin, music, photo spot!)
	var is_partner_breather := (cid == "starter_uchi" and _last_villagers != null and bool(_last_villagers.get("manager_only")) and is_partner_work_hours(clock_hour))
	var roam_sc := Quirks.roam_radius_scale(state)
	var sem_max_r := (11.0 if is_partner_breather or quiet_hours else 24.0) * roam_sc
	var sem_prob := 0.84 if ("好奇" in traits or "规律" in traits or not Quirks.matching_habits_for_hour(state, clock_hour).is_empty()) else (0.62 if "随性" in traits else 0.74)
	if rng.randf() < sem_prob:
		var sem_goal := _find_semantic_outdoor_goal(cid, actor.current_anchor_pos, tile_map, nav, db_ref, clock_hour, sem_max_r, rng, last)
		if not sem_goal.is_empty():
			p["activity"] = sem_goal["activity"]
			p["target_cell"] = sem_goal["cell"]
			p["goal_face_pos"] = sem_goal["face_pos"]
			p["mode"] = "walk"
			p["path_wps"] = sem_goal["path_wps"]
			p["path_idx"] = 0
			p["path_dirty"] = false
			p["waypoint_timer"] = rng.randf_range(24.0, 45.0) * clampf(Quirks.idle_pause_scale(state) * Quirks.focus_duration_scale(state), 0.55, 2.0)
			p["replan_seq"] = seq
			return

	# Otherwise pick a fresh reachable stroll target via IsleTileNav A* (using honest open-stroll activity labels!)
	var po := tile_map.get_plaza_origin()
	var roam_anchor := po
	var roam_rx := maxi(5, int(round(12.0 * roam_sc)))
	var roam_rz := maxi(5, int(round(10.0 * roam_sc)))
	if cid == "starter_uchi" and _last_villagers != null and bool(_last_villagers.get("manager_only")):
		var cabin_p := resolve_cabin_porch_cell(_last_villagers, tile_map, nav, cid)
		if cabin_p.x >= 0:
			if is_partner_work_hours(clock_hour):
				roam_anchor = cabin_p
				roam_rx = 6
				roam_rz = 5
			else:
				roam_anchor = Vector2i(int((cabin_p.x + po.x + 3) / 2), int((cabin_p.y + po.y + 3) / 2))
				roam_rx = maxi(6, int(round(14.0 * roam_sc)))
				roam_rz = maxi(6, int(round(12.0 * roam_sc)))
	elif Quirks.prefers_home_stay(state):
		var home_anc := _resolve_resident_home_anchor_cell(cid, tile_map)
		if home_anc.x >= 0:
			roam_anchor = home_anc
			roam_rx = maxi(5, int(round(8.0 * roam_sc)))
			roam_rz = maxi(5, int(round(7.0 * roam_sc)))
	var acell := IsleTileMapScript.world_to_cell(actor.current_anchor_pos.x, actor.current_anchor_pos.z)
	var chosen_cell := acell
	var chosen_wps: Array = []
	for attempt in range(18):
		var anchor_c := roam_anchor if attempt < 12 else acell
		var tx := clampi(anchor_c.x + rng.randi_range(-roam_rx, roam_rx), 10, IsleTileMapScript.WIDTH - 12)
		var tz := clampi(anchor_c.y + rng.randi_range(-roam_rz, roam_rz), 12, IsleTileMapScript.HEIGHT - 12)
		var cand_c := Vector2i(tx, tz)
		if not nav.is_walkable(tx, tz) or cand_c == acell or not nav.are_cells_connected(acell, cand_c):
			continue
		var tgt_w := tile_map.cell_center_world(tx, tz)
		var res := nav.find_path_world(actor.current_anchor_pos, tgt_w, false, false)
		if bool(res.get("ok", false)):
			chosen_cell = cand_c
			chosen_wps = res.get("waypoints", []) as Array
			break
	var strolls := OPEN_STROLL_ACTIVITIES.filter(func(act): return act.id != last)
	p["activity"] = strolls[rng.randi_range(0, strolls.size() - 1)]
	p["target_cell"] = chosen_cell
	p["mode"] = "walk"
	p["path_wps"] = chosen_wps
	p["path_idx"] = 0
	p["path_dirty"] = false
	p["waypoint_timer"] = rng.randf_range(20.0, 36.0) * Quirks.idle_pause_scale(state)
	p["replan_seq"] = seq


func _decrement_cooldowns(delta: float) -> void:
	_controlled_invite_global_cd = maxf(0.0, _controlled_invite_global_cd - delta)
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
	for dk in _cabin_duty_defer_rem.keys():
		var rem_d := float(_cabin_duty_defer_rem[dk]) - delta
		if rem_d <= 0.0:
			_cabin_duty_defer_rem.erase(dk)
		else:
			_cabin_duty_defer_rem[dk] = rem_d


func pause_for_conversation(cid: String, actor: ValleyResidentActor, speaker: ValleyResidentActor) -> void:
	if not is_instance_valid(actor):
		return
	if actor.is_seated_or_seating():
		if is_instance_valid(speaker):
			actor.look_at_curiosity(speaker.current_anchor_pos + Vector3(0.0, 1.35, 0.0), 6.0, true)
		if plans.has(cid):
			var sp: Dictionary = plans[cid]
			sp["seat_timer"] = maxf(16.0, float(sp.get("seat_timer", 0.0)))
			sp["wish_timer"] = maxf(14.0, float(sp.get("wish_timer", 0.0)))
		return
	if get_owner(cid) != "autonomy" or not plans.has(cid):
		return
	var plan: Dictionary = plans[cid]
	var cur_m := String(plan.get("mode", ""))
	if cur_m in ["seated", "sit", "sleep", "in_cabin"]:
		return
	if cur_m == "walk_to_seat":
		_release_seat_booking_for(cid, false)
	actor.end_driven_control()
	if is_instance_valid(speaker):
		actor.face_towards_world_pos(speaker.current_anchor_pos, 4.0)
	if cur_m == "walk_to_cabin":
		plan["resume_mode"] = "walk_to_cabin"
		plan["path_dirty"] = true
	plan.mode = "social"
	plan.social_timer = 8.0 if cur_m == "walk_to_cabin" else 12.0
	plan.wish_timer = maxf(14.0, float(plan.get("wish_timer", 0.0)))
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
	catalog: Variant = null,
	player_is_outdoors: bool = true
) -> void:
	if villagers == null or tile_map == null:
		return
	_tick_accum += delta
	_last_world_props = world_props
	_last_villagers = villagers
	_last_tile_map = tile_map
	_last_world_seed = world_seed
	_last_day_key = day_key
	_last_hour_f = float(clock_hour)
	_player_is_outdoors = player_is_outdoors
	if db != null:
		_bound_db = db
	elif _bound_db == null and world_props != null:
		_bound_db = world_props.get("db")
	if catalog != null:
		_bound_catalog = catalog
	elif _bound_catalog == null and world_props != null:
		_bound_catalog = world_props.get("catalog")
	## R3-17 / R4-09: an INDOOR player must NEVER be resurrected from `_bound_player` (an indoor
	## Clover is not an outdoor social actor and must not leak into outdoor obstacle / greeting /
	## semantic-goal / co-sit checks).
	var p_actor: ValleyResidentActor = null
	if player_is_outdoors:
		p_actor = player_actor as ValleyResidentActor if player_actor is ValleyResidentActor else _bound_player
		if p_actor != null and is_instance_valid(p_actor):
			_bound_player = p_actor
	var nav := _resolve_nav(tile_map, tile_nav)

	_decrement_cooldowns(delta)

	var aut_cids := _collect_autonomy_resident_ids(villagers)
	var active_social_actors: Array[Dictionary] = [] # [{cid, actor, p}]

	# Collect visible solid outdoor actors ONCE per tick (eliminating O(N^2) scans per villager!)
	var frame_visible_actors: Array = []
	if p_actor != null and is_instance_valid(p_actor) and p_actor.visible:
		frame_visible_actors.append(p_actor)
	if world_props != null:
		var npc_map_f: Variant = world_props.get("_npc_actors")
		if npc_map_f is Dictionary:
			for nv_f in (npc_map_f as Dictionary).values():
				if is_instance_valid(nv_f) and nv_f is ValleyResidentActor and (nv_f as ValleyResidentActor).visible:
					frame_visible_actors.append(nv_f)

	for cid in aut_cids:
		if not control.has(cid):
			control[cid] = {"owner": "autonomy", "prio": PRIO_AUTONOMY, "gen": 1, "player_gen": -1, "agent_leases": {}, "player_holds": {}}
		## R5-01: a resident currently visiting inside `home:player` is NOT outdoors — skip ALL
		## outdoor movement, seat picking, and legacy stepper fallback so no dual-actor activity occurs.
		if is_partner_visiting_home(cid):
			continue
		if is_resident_busy_state.is_valid() and bool(is_resident_busy_state.call(cid)):
			continue
		# A unified IsleResidentMover already drives this resident frame-by-frame; autonomy must never
		# overwrite their position until they arrive. The plan is kept and re-pathed on handback.
		## R2-A: an AUTONOMY-owned mover whose plan has been superseded (fixture relocation, fresh
		## goal, idle state, ...) MUST be cancelled so the new plan can run. A player-owned or
		## Agent-owned route is NEVER touched.
		if is_mover_active.is_valid() and bool(is_mover_active.call(cid)):
			var p_mv: Dictionary = plans.get(cid, {}) as Dictionary
			if get_owner(cid) == "autonomy" and _is_stale_autonomy_delegation(cid, p_mv):
				if cancel_autonomy_mover.is_valid():
					cancel_autonomy_mover.call(cid, "replanned")
				p_mv.erase("_mover_delegated")
				p_mv.erase("_mover_goal_cell")
				p_mv["path_wps"] = []
				p_mv["path_idx"] = 0
				p_mv["path_dirty"] = true
				plans[cid] = p_mv
			else:
				if not p_mv.is_empty():
					## A route already delegated to the unified mover keeps its own target; only a
					## plan that was never delegated needs a re-path once the mover is done with it.
					if not bool(p_mv.get("_mover_delegated", false)):
						p_mv["path_dirty"] = true
					plans[cid] = p_mv
				continue
		if get_owner(cid) != "autonomy":
			## R2-M / R2-C: the moment autonomy stops owning a mid-walk plan (player takeover /
			## Agent lease / release), the ALREADY-PLANNED route is handed to the unified mover so
			## the resident keeps walking to the seat / porch instead of FREEZING in place.
			if command_walk_mover_action.is_valid():
				var p_own: Dictionary = plans.get(cid, {}) as Dictionary
				var mode_own := String(p_own.get("mode", ""))
				## R2-C: an autonomous `walk_to_seat` keeps running across ANY handover.
				## R3-02: a `walk_to_cabin` ALSO keeps running across BOTH a player takeover AND an
				## Agent lease (the reproduced mid-walk freeze); the porch arrival decides whether
				## the partner actually enters the cabin.
				var carry_ok := mode_own == "walk_to_seat" or (mode_own == "walk_to_cabin" and get_owner(cid) in ["player", "agent"])
				if carry_ok and not bool(p_own.get("_mover_delegated", false)) and not bool(p_own.get("_mover_porch_arrived", false)):
					var act_own: ValleyResidentActor = world_props.call("get_npc_actor", cid) as ValleyResidentActor if (world_props != null and world_props.has_method("get_npc_actor")) else null
					if act_own != null and is_instance_valid(act_own):
						if _drive_walk_via_mover(cid, act_own, p_own, tile_map, mode_own):
							plans[cid] = p_own
			continue
		if world_props != null and world_props.has_method("is_concert_spectator") and bool(world_props.call("is_concert_spectator", cid)):
			continue
		var p := plans.get(cid, {}) as Dictionary
		var cur_mode_chk := String(p.get("mode", ""))
		var is_partner_mgr := (cid == "starter_uchi" and bool(villagers.get("manager_only")) and not bool(villagers.get("cabin_pending")))
		if p.is_empty() or (cur_mode_chk != "walk_to_cabin" and cur_mode_chk != "in_cabin" and String(p.get("resume_mode", "")) != "walk_to_cabin" and (int(p.get("day_key", -1)) != day_key or int(p.get("slot_hour", -1)) != clock_hour)):
			if is_partner_mgr and is_partner_cabin_hours(clock_hour, _last_villagers) and not is_cabin_duty_deferred(cid) and not p.is_empty():
				if send_to_cabin(cid, villagers, tile_map, nav, world_props, day_key, clock_hour):
					p = plans[cid] as Dictionary
				else:
					_plan_for_hour(cid, day_key, clock_hour, world_seed, tile_map)
					p = plans[cid] as Dictionary
			elif not p.is_empty() and cur_mode_chk in ["seated", "walk_to_seat", "social"]:
				# Keep mid-seat / mid-greeting residents naturally finishing their activity across hour rollover.
				p["day_key"] = day_key
				p["slot_hour"] = clock_hour
				plans[cid] = p
			else:
				_plan_for_hour(cid, day_key, clock_hour, world_seed, tile_map)
				p = plans[cid] as Dictionary
		elif cur_mode_chk == "walk_to_cabin" or cur_mode_chk == "in_cabin":
			p["day_key"] = day_key
			p["slot_hour"] = clock_hour

		if world_props == null or not world_props.has_method("get_npc_actor"):
			continue
		var actor: ValleyResidentActor = world_props.call("get_npc_actor", cid) as ValleyResidentActor
		if actor == null or not is_instance_valid(actor):
			continue

		var mode := String(p.get("mode", "walk"))
		if mode == "in_cabin":
			var desired_room := get_partner_target_cabin_room(clock_hour, _last_villagers) if is_partner_mgr else ""
			if is_partner_mgr and not desired_room.is_empty() and not is_cabin_duty_deferred(cid):
				var cur_c_room := String(p.get("cabin_room", "main"))
				var desired_phase := "sleep" if (desired_room == "upstairs" and is_partner_sleep_hours(clock_hour, _last_villagers)) else ("relax" if desired_room == "upstairs" else "duty")
				if cur_c_room != desired_room or String(p.get("cabin_phase", "")) != desired_phase:
					p["cabin_room"] = desired_room
					p["cabin_phase"] = desired_phase
					p["activity"] = _cabin_activity_for(desired_room, clock_hour)
					if cur_c_room != desired_room:
						p["cabin_stint_s"] = 0.0
					if cid == "starter_uchi":
						if desired_room == "upstairs":
							_emit_life_event(cid, "sleep" if desired_phase == "sleep" else "rest", "上二楼睡下了" if desired_phase == "sleep" else "上二楼歇了会儿", {"room": "upstairs", "phase": desired_phase}, [cid], 240.0)
						else:
							_emit_life_event(cid, "shop", "下楼照看店面了", {"room": "main", "phase": desired_phase}, [cid], 240.0)
				if desired_room == "main" and delta <= 0.5:
					var stint_s := float(p.get("cabin_stint_s", 0.0)) + delta
					p["cabin_stint_s"] = stint_s
					# Daytime porch sunshine breather after >= 95s continuous indoor duty!
					if stint_s >= 95.0 and not _last_is_raining:
						p["cabin_stint_s"] = 0.0
						plans[cid] = p
						emerge_partner_from_cabin(cid, world_props, 52.0)
						p = plans[cid] as Dictionary
						actor.play_tool_action("stretch_yawn")
						actor.show_pixel_bubble("coffee", "", 2.6)
						if cid == "starter_uchi":
							_emit_life_event(cid, "stroll", "走出小屋到户外透了透气", {"from_cabin": true}, [cid], 240.0)
						mode = String(p.get("mode", "idle"))
					else:
						actor.visible = false
						plans[cid] = p
						continue
				else:
					actor.visible = false
					plans[cid] = p
					continue
			else:
				emerge_partner_from_cabin(cid, world_props, 0.0)
				p = plans[cid] as Dictionary
				mode = String(p.get("mode", "idle"))

		# 1. Gentle depenetration if standing NPC ever overlaps player or another NPC (never affects seated/in_cabin)
		var other_actors: Array = []
		if mode != "seated":
			for fa in frame_visible_actors:
				if fa != actor:
					other_actors.append(fa)
			if _resolve_npc_actor_overlap(actor, tile_map, other_actors, delta, cid):
				plans[cid] = p
				continue

		# 1b. Periodic daydream wish cloud (calm ~70-140s slice-of-life cadence when idle / seated / stroll)
		var wish_t := float(p.get("wish_timer", 75.0)) - delta
		if wish_t <= 0.0:
			var wrng := IsleRngScript.for_stream(world_seed, "wish_%s_%d" % [cid, int(_tick_accum)], day_key * 24 + posmod(clock_hour, 24))
			p["wish_timer"] = wrng.randf_range(70.0, 140.0)
			if mode in ["idle", "seated", "walk"]:
				if _life_picker == null or _life_picker.allow_ambient_bubble(cid, "outdoor_wish", _tick_accum, 65.0):
					var wish_id := _pick_contextual_wish(cid, p, clock_hour, wrng)
					actor.show_pixel_bubble(wish_id, "", 4.8)
		else:
			p["wish_timer"] = wish_t

		# 2. Friendly proximity encounter with Clover (2.8m, 45s CD; 3600s island-wide CD when player explicitly controls Clover!)
		if is_instance_valid(p_actor) and p_actor.visible and mode in ["walk", "idle"]:
			var d_pl_sq := Vector2(p_actor.current_anchor_pos.x - actor.current_anchor_pos.x, p_actor.current_anchor_pos.z - actor.current_anchor_pos.z).length_squared()
			var clover_is_player_controlled := get_owner("clover") == "player"
			var allow_greet_now := (not _greet_cds.has(cid)) and (not clover_is_player_controlled or _controlled_invite_global_cd <= 0.0)
			if d_pl_sq <= 2.8 * 2.8 and allow_greet_now:
				_greet_cds[cid] = 45.0
				if clover_is_player_controlled:
					_controlled_invite_global_cd = 3600.0
				actor.end_driven_control()
				actor.face_towards_world_pos(p_actor.current_anchor_pos, 3.2)
				actor.look_at_curiosity(p_actor.current_anchor_pos + Vector3(0.0, 0.95, 0.0), 3.0, true)
				actor.trigger_greet_hop()
				var gr_em := GREET_BUBBLES[absi(cid.hash() + int(_tick_accum)) % GREET_BUBBLES.size()]
				actor.show_pixel_bubble(gr_em, "", 2.8)
				if on_greet_player.is_valid():
					on_greet_player.call(cid, actor.current_anchor_pos)
				p["mode"] = "social"
				p["social_timer"] = 1.8
				plans[cid] = p
				continue

		# 3. Mode state machine: seated -> social -> walk_to_seat -> walk -> idle
		if mode == "seated":
			var spid := String(p.get("seat_pid", ""))
			var st_rem := float(p.get("seat_timer", 0.0)) - delta
			if spid.is_empty() or not _outdoor_seat_still_exists(spid, tile_map, world_props) or st_rem <= 0.0:
				_release_seat_booking_for(cid, true, world_props, tile_map)
				p = plans[cid] as Dictionary
				_assign_next_goal(cid, actor, p, tile_map, nav, _bound_db, day_key, clock_hour, world_seed)
			else:
				p["seat_timer"] = st_rem
				_tick_seated_partner_micro_life(cid, actor, p, p_actor, delta, clock_hour, world_seed)
			plans[cid] = p
			continue

		if mode == "social":
			var soc_rem := float(p.get("social_timer", 0.0)) - delta
			if soc_rem <= 0.0:
				var res_m := String(p.get("resume_mode", ""))
				if not res_m.is_empty():
					p["mode"] = res_m
					p["resume_mode"] = ""
					p["path_dirty"] = true
				else:
					p["mode"] = "idle"
					p["waypoint_timer"] = 1.4
			else:
				p["social_timer"] = soc_rem
			plans[cid] = p
			continue

		if mode == "walk_to_seat":
			var spid := String(p.get("seat_pid", ""))
			var ssock_chk := String(p.get("seat_socket_uid", spid + ":0"))
			if spid.is_empty() or not _outdoor_seat_still_exists(spid, tile_map, world_props) or is_socket_occupied(ssock_chk, cid):
				_release_seat_booking_for(cid, false, world_props, tile_map)
				p = plans[cid] as Dictionary
				_assign_next_goal(cid, actor, p, tile_map, nav, _bound_db, day_key, clock_hour, world_seed)
				plans[cid] = p
				continue

		if mode == "walk" or mode == "walk_to_seat" or mode == "walk_to_cabin":
			## Unified mover delegation: the frame-by-frame locomotion is owned by the one
			## IsleResidentMover, so a takeover / release never freezes or snaps the route.
			## R2-C / R2-M: `walk_to_seat` and `walk_to_cabin` now ALSO route through the mover
			## with an attached arrival action (`autonomy_seat` / `autonomy_cabin_return`).
			## R3-02: production `autonomy.tick()` delegates `walk_to_cabin` from the START, exactly
			## like `walk` / `walk_to_seat` - the route must never freeze waiting for a handover.
			var delegated_ok := false
			if command_walk_mover_action.is_valid():
				delegated_ok = _drive_walk_via_mover(cid, actor, p, tile_map, mode)
			elif command_walk_mover.is_valid() and mode == "walk":
				delegated_ok = _drive_walk_via_mover(cid, actor, p, tile_map, mode)
			if delegated_ok:
				plans[cid] = p
				continue
			if bool(p.get("path_dirty", false)):
				p["path_dirty"] = false
				var tgt_c: Vector2i = p["target_cell"] as Vector2i
				var tgt_w := tile_map.cell_center_world(tgt_c.x, tgt_c.y)
				var pres := nav.find_path_world(actor.current_anchor_pos, tgt_w, false, false)
				if bool(pres.get("ok", false)):
					var new_wps := pres.get("waypoints", []) as Array
					p["path_wps"] = new_wps
					p["path_idx"] = 1 if new_wps.size() > 1 else 0
				else:
					# Never straight-line walk through houses, furniture, rivers or cliffs when A* fails!
					# R4-01: NEVER teleport into the cabin from afar; only enter if ALREADY within porch reach.
					if mode == "walk_to_cabin" and is_partner_mgr and is_partner_cabin_hours(clock_hour, _last_villagers) and not is_cabin_duty_deferred(cid):
						var dist_porch_fail := Vector2(tgt_w.x - actor.current_anchor_pos.x, tgt_w.z - actor.current_anchor_pos.z).length()
						if dist_porch_fail <= 2.45:
							place_partner_in_cabin(cid, villagers, tile_map, world_props, day_key, clock_hour)
							continue
					if mode == "walk_to_seat":
						_release_seat_booking_for(cid, false, world_props, tile_map)
						p = plans[cid] as Dictionary
					actor.end_driven_control()
					p["path_wps"] = []
					p["path_idx"] = 0
					p["mode"] = "idle"
					p["waypoint_timer"] = 4.0 if mode == "walk_to_cabin" else 1.2
					p["_blocked_repath"] = false
					p["_blocked_count"] = 0
					p["_stall_repaths"] = 0
					plans[cid] = p
					continue

			var wps: Array = p.get("path_wps", []) as Array
			var pidx := int(p.get("path_idx", 0))
			if mode == "walk_to_cabin":
				var porch_w0 := tile_map.cell_center_world((p["target_cell"] as Vector2i).x, (p["target_cell"] as Vector2i).y)
				var dist_porch0 := Vector2(porch_w0.x - actor.current_anchor_pos.x, porch_w0.z - actor.current_anchor_pos.z).length()
				if dist_porch0 <= 1.45:
					if is_partner_mgr and is_partner_cabin_hours(clock_hour, _last_villagers) and not is_cabin_duty_deferred(cid):
						place_partner_in_cabin(cid, villagers, tile_map, world_props, day_key, clock_hour)
						continue
					pidx = wps.size()
					p["path_idx"] = pidx
				else:
					var best_d := float(p.get("_best_porch_dist", 9999.0))
					if dist_porch0 < best_d - 0.12:
						p["_best_porch_dist"] = dist_porch0
						p["_stall_s"] = 0.0
					else:
						var stall_s := float(p.get("_stall_s", 0.0)) + delta
						p["_stall_s"] = stall_s
						if stall_s >= 1.5:
							var sr := int(p.get("_stall_repaths", 0)) + 1
							p["_stall_repaths"] = sr
							p["_stall_s"] = 0.0
							if dist_porch0 <= 2.45:
								if is_partner_mgr and is_partner_cabin_hours(clock_hour, _last_villagers) and not is_cabin_duty_deferred(cid):
									place_partner_in_cabin(cid, villagers, tile_map, world_props, day_key, clock_hour)
									continue
								pidx = wps.size()
								p["path_idx"] = pidx
							elif sr >= 2:
								## R4-01: stalled far from the porch -> wait / replan instead of teleporting into the cabin.
								actor.end_driven_control()
								p["mode"] = "idle"
								p["waypoint_timer"] = 4.0
								p["path_wps"] = []
								p["path_idx"] = 0
								p["path_dirty"] = false
								p["_stall_repaths"] = 0
								plans[cid] = p
								continue
							else:
								p["path_wps"] = []
								p["path_idx"] = 0
								p["path_dirty"] = true
								plans[cid] = p
								continue
			if pidx < wps.size():
				var my_prio := 20 if mode == "walk_to_cabin" else 10
				actor.set_meta("isle_nav_prio", my_prio)
				var wp_pos := wps[pidx] as Vector3
				var d2 := Vector2(wp_pos.x - actor.current_anchor_pos.x, wp_pos.z - actor.current_anchor_pos.z)
				var dist := d2.length()
				var arrive_eps := 0.30 if (pidx < wps.size() - 1) else 0.36
				if not other_actors.is_empty():
					for oa_v in other_actors:
						if not (oa_v is ValleyResidentActor):
							continue
						var oa := oa_v as ValleyResidentActor
						if oa == actor or not is_instance_valid(oa) or not oa.visible:
							continue
						var oap := oa.current_anchor_pos
						if absf(oap.y - wp_pos.y) > IsleMotorScript.ACTOR_SEP_MAX_DY_M:
							continue
						var o_req := IsleMotorScript.ACTOR_SEP_OUTDOOR_SEATED_M if (oa.is_seated_or_seating() or oa.is_getting_up()) else IsleMotorScript.ACTOR_SEP_OUTDOOR_M
						if Vector2(wp_pos.x - oap.x, wp_pos.z - oap.z).length() <= o_req + 0.18:
							arrive_eps = maxf(arrive_eps, (o_req + 0.72) if (pidx < wps.size() - 1) else (o_req + 0.28))
				if dist > arrive_eps:
					var pur_npc := _compute_npc_pursuit(actor.current_anchor_pos, wps, pidx, 0.58, tile_map)
					var carrot_p: Vector3 = pur_npc["target"] as Vector3
					var rem_npc := float(pur_npc["rem_m"])
					var raw_d2 := Vector2(carrot_p.x - actor.current_anchor_pos.x, carrot_p.z - actor.current_anchor_pos.z)
					var raw_dir := raw_d2.normalized() if raw_d2.length_squared() > 0.0001 else d2.normalized()
					var pass_inst := _get_npc_passing(cid)
					var g_res := pass_inst.guide_isle_driven(actor, other_actors, tile_map, null, raw_dir, rem_npc, my_prio, delta)
					if bool(g_res.get("yielding", false)):
						p["_was_yielding"] = true
					elif bool(p.get("_was_yielding", false)):
						p["_was_yielding"] = false
						p["path_dirty"] = true
						plans[cid] = p
						continue
					if bool(g_res.get("yielding", false)) and bool(g_res.get("planted", false)):
						p["_stall_s"] = 0.0
						p["_walk_stall_s"] = 0.0
						_npc_vel[cid] = Vector2.ZERO
						var gz_act: ValleyResidentActor = g_res.get("gaze_actor") as ValleyResidentActor
						var look_dir := raw_dir
						if gz_act != null and is_instance_valid(gz_act):
							var to_gz := Vector2(gz_act.current_anchor_pos.x - actor.current_anchor_pos.x, gz_act.current_anchor_pos.z - actor.current_anchor_pos.z)
							if to_gz.length_squared() > 0.001:
								look_dir = IsleMotorScript.rotate_dir_smooth(_npc_facing.get(cid, to_gz.normalized()) as Vector2, to_gz.normalized(), delta, 10.5)
								_npc_facing[cid] = look_dir
							actor.look_at_curiosity(gz_act.current_anchor_pos + Vector3(0.0, 0.95, 0.0), 1.2, true)
						actor.apply_driven_motion(actor.current_anchor_pos, look_dir, 0.0, 0.0)
						plans[cid] = p
						continue
					var steer_dir: Vector2 = g_res["dir"] as Vector2
					var base_spd := 1.85 if mode == "walk_to_cabin" else (1.48 * Quirks.walk_speed_scale(Quirks.settings(_last_villagers, cid)))
					var arrive_sc := clampf(sqrt(maxf(rem_npc, 0.0) / 0.62), 0.34, 1.0) if (rem_npc < 0.62 and not bool(g_res.get("yielding", false))) else 1.0
					var eff_spd := base_spd * arrive_sc * float(g_res.get("speed_scale", 1.0))
					var prev_v: Vector2 = _npc_vel.get(cid, Vector2.ZERO) as Vector2
					var cur_v := prev_v.move_toward(steer_dir * eff_spd, 14.5 * delta)
					_npc_vel[cid] = cur_v
					if bool(g_res.get("yielding", false)):
						p["_stall_s"] = 0.0
						p["_walk_stall_s"] = 0.0
						var gz_mov: ValleyResidentActor = g_res.get("gaze_actor") as ValleyResidentActor
						if gz_mov != null and is_instance_valid(gz_mov):
							actor.look_at_curiosity(gz_mov.current_anchor_pos + Vector3(0.0, 0.95, 0.0), 1.4, true)
					var step_target := actor.current_anchor_pos + Vector3(steer_dir.x * 1.2, 0.0, steer_dir.y * 1.2)
					var step := minf(rem_npc + 0.35, cur_v.length() * delta)
					var next_p := _step_actor_safely(actor, tile_map, actor.current_anchor_pos, step_target if bool(g_res.get("yielding", false)) else carrot_p, maxf(step, 0.008), true, other_actors, cid)
					var stalled_step := is_inf(next_p.x)
					if not stalled_step:
						# Sidestepping a prop can oscillate forever without approaching the waypoint.
						var remaining := Vector2(wp_pos.x - next_p.x, wp_pos.z - next_p.z).length()
						if p.get("_walk_goal") != wp_pos or bool(g_res.get("yielding", false)):
							p["_walk_goal"] = wp_pos
							p["_walk_best"] = dist
							p["_walk_stall_s"] = 0.0
						if remaining <= float(p["_walk_best"]) - 0.14:
							p["_walk_best"] = remaining
							p["_walk_stall_s"] = 0.0
							p["_blocked_repath"] = false
							p["_blocked_count"] = 0
						else:
							var ws := float(p.get("_walk_stall_s", 0.0)) + delta
							p["_walk_stall_s"] = ws
							if ws >= 0.90:
								p["_walk_stall_s"] = 0.0
								p.erase("_walk_goal")
								stalled_step = true
					if stalled_step:
						actor.end_driven_control()
						var bcnt := int(p.get("_blocked_count", 0)) + 1
						p["_blocked_count"] = bcnt
						if mode == "walk_to_cabin":
							var porch_w := tile_map.cell_center_world((p["target_cell"] as Vector2i).x, (p["target_cell"] as Vector2i).y)
							var dist_porch := Vector2(porch_w.x - actor.current_anchor_pos.x, porch_w.z - actor.current_anchor_pos.z).length()
							if dist_porch <= 2.35:
								if is_partner_mgr and is_partner_cabin_hours(clock_hour, _last_villagers) and not is_cabin_duty_deferred(cid):
									place_partner_in_cabin(cid, villagers, tile_map, world_props, day_key, clock_hour)
								else:
									p["mode"] = "idle"
									p["waypoint_timer"] = 3.0
									p["_blocked_count"] = 0
									plans[cid] = p
								continue
							if bcnt >= 3:
								## R4-01: repeatedly blocked far from the porch -> wait / replan, never teleport.
								p["mode"] = "idle"
								p["waypoint_timer"] = 4.0
								p["path_wps"] = []
								p["path_idx"] = 0
								p["path_dirty"] = false
								p["_blocked_count"] = 0
								p["_blocked_repath"] = false
								plans[cid] = p
								continue
							# Skip stuck intermediate waypoint first before forcing a full repath!
							if pidx + 1 < wps.size():
								p["path_idx"] = pidx + 1
							else:
								p["path_wps"] = []
								p["path_idx"] = 0
								p["path_dirty"] = true
							plans[cid] = p
							continue
						# For regular walk / walk_to_seat: skip intermediate waypoint blocked by an actor, repath once, then pick a fresh goal!
						if pidx + 1 < wps.size() and bcnt == 1:
							p["path_idx"] = pidx + 1
							plans[cid] = p
							continue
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
							p["_blocked_count"] = 0
						plans[cid] = p
						continue
					var move_v := Vector2(next_p.x - actor.current_anchor_pos.x, next_p.z - actor.current_anchor_pos.z)
					var move_len := move_v.length()
					var raw_m_dir := move_v / move_len if move_len > 0.0001 else d2.normalized()
					var smooth_f := IsleMotorScript.rotate_dir_smooth(_npc_facing.get(cid, raw_m_dir) as Vector2, raw_m_dir, delta, 13.0)
					_npc_facing[cid] = smooth_f
					var npc_rr := clampf(cur_v.length() / maxf(IsleMotorScript.WALK_SPEED_MPS, 0.1), 0.0, 1.0) * 0.44
					actor.apply_driven_motion(next_p, smooth_f, move_len, npc_rr)
					# Exclude walk_to_seat and walk_to_cabin so peer social never orphans seat reservations!
					if mode == "walk":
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
					var cozy_p := _seat_prop(cid, srng)
					if _bound_catalog != null:
						actor.equip_handheld_prop(_bound_catalog, cozy_p)
					var co_now := has_co_sitter_on_furniture(String(p.get("seat_pid", "")), cid)
					var seat_sc_a := Quirks.seat_duration_scale(Quirks.settings(_last_villagers, cid))
					p["mode"] = "seated"
					p["last_outdoor_activity"] = "seated"
					p["seat_prop"] = cozy_p
					p["seat_timer"] = (srng.randf_range(55.0, 90.0) if co_now else srng.randf_range(40.0, 75.0)) * seat_sc_a
					p["seat_micro_cd"] = 6.0 if co_now else 10.0
					if cid == "starter_uchi":
						var spid_log := String(p.get("seat_pid", ""))
						var seat_nm := String(resolve_seat_label(spid_log, tile_map).get("phrase", "椅子"))
						if co_now:
							_emit_life_event(cid, "sit", "和{player}一起坐在%s上待了会儿" % seat_nm, {"seat_pid": spid_log, "co_sit": true}, ["clover", cid], 90.0)
						else:
							_emit_life_event(cid, "sit", "在%s上坐了会儿" % seat_nm, {"seat_pid": spid_log}, [cid], 180.0)
				elif mode == "walk_to_cabin":
					var porch_end_w := tile_map.cell_center_world((p["target_cell"] as Vector2i).x, (p["target_cell"] as Vector2i).y)
					var dist_porch_end := Vector2(porch_end_w.x - actor.current_anchor_pos.x, porch_end_w.z - actor.current_anchor_pos.z).length()
					if dist_porch_end <= 2.45 and is_partner_mgr and is_partner_cabin_hours(clock_hour, _last_villagers) and not is_cabin_duty_deferred(cid):
						place_partner_in_cabin(cid, villagers, tile_map, world_props, day_key, clock_hour, "", true)
						continue
					else:
						actor.face_towards_world_pos(actor.current_anchor_pos + Vector3(0.0, 0.0, 2.0), 3.0)
						actor.show_pixel_bubble("sparkle", "", 2.4)
						p["mode"] = "idle"
						p["waypoint_timer"] = 4.0 if dist_porch_end > 2.45 else 6.0
				else:
					p["mode"] = "idle"
					p["idle_micro_cd"] = 2.4
					var g_face: Vector3 = p.get("goal_face_pos", Vector3.INF) as Vector3
					if g_face.is_finite():
						actor.face_towards_world_pos(g_face, 4.5)
					var act_inf: Dictionary = p.get("activity", {}) as Dictionary
					var act_id_a := String(act_inf.get("id", ""))
					p["last_outdoor_activity"] = act_id_a
					if act_id_a == "water_garden":
						if g_face.is_finite():
							actor.look_at_curiosity(g_face + Vector3(0.0, 0.25, 0.0), 3.0, true)
						actor.play_tool_action("interact_touch", g_face)
						actor.show_pixel_bubble("flower", "", 2.4)
						if cid == "starter_uchi" and g_face.is_finite() and water_target.is_valid() and water_target.call(IsleTileMapScript.world_to_cell(g_face.x, g_face.z)):
							_emit_life_event(cid, "water", "去照料了院子里的花草", {"activity": act_id_a}, [cid], 240.0)
					elif act_id_a == "diy_tinker":
						if g_face.is_finite():
							actor.look_at_curiosity(g_face + Vector3(0.0, 0.85, 0.0), 3.0, false)
						actor.play_tool_action("interact_touch", g_face)
						actor.show_pixel_bubble("lamp", "", 2.4)
						if cid == "starter_uchi":
							_emit_life_event(cid, "craft", "在工作台旁琢磨了会儿木工", {"activity": act_id_a}, [cid], 240.0)
					elif act_id_a == "bulletin_read":
						if g_face.is_finite():
							actor.look_at_curiosity(g_face + Vector3(0.0, 1.05, 0.0), 3.0, false)
						actor.play_tool_action("interact_touch", g_face)
						actor.show_pixel_bubble("question", "", 2.3)
					elif act_id_a == "music_listen":
						actor.play_tool_action("hum_sway", g_face)
						if not co_focus_serene:
							actor.show_pixel_bubble("music", "", 2.4)
					elif act_id_a == "instrument":
						actor.play_tool_action("play_instrument", g_face)
						actor.show_pixel_bubble("music", "", 2.5)
					elif act_id_a == "easel":
						if _bound_catalog != null and not _last_is_raining:
							actor.equip_handheld_prop(_bound_catalog, "paintbrush")
							p["hobby_prop"] = "paintbrush"
						actor.play_tool_action("sketch_paint", g_face)
						actor.show_pixel_bubble("star", "", 2.5)
					elif act_id_a == "tabletop":
						actor.play_tool_action("interact_touch", g_face)
						actor.show_pixel_bubble("happy", "", 2.4)
					elif act_id_a == "bug_watch":
						if g_face.is_finite():
							actor.look_at_curiosity(g_face + Vector3(0.0, 0.35, 0.0), 3.6, true)
						if _bound_catalog != null and not _last_is_raining and _resident_owns_tool_kind(cid, "net"):
							actor.equip_handheld_prop(_bound_catalog, "bug_net")
							p["hobby_prop"] = "bug_net"
						actor.play_tool_action("interact_touch", g_face)
						actor.show_pixel_bubble("sparkle", "", 2.5)
					elif act_id_a in ["photo_spot", "sea_shore"]:
						if g_face.is_finite():
							actor.look_at_curiosity(g_face + Vector3(0.0, 0.45, 0.0), 3.6, false)
						actor.play_tool_action("window_peek" if act_id_a == "photo_spot" else "sky_gaze_wish", g_face)
						actor.show_pixel_bubble("sparkle" if act_id_a == "photo_spot" else "fish", "", 2.5)
					elif act_id_a == "fish_bank":
						if g_face.is_finite():
							actor.look_at_curiosity(g_face, 3.4, false)
						actor.show_pixel_bubble("fish", "", 2.4)
						if cid == "starter_uchi":
							_emit_life_event(cid, "view", "在岸边看了会儿水波", {"activity": act_id_a}, [cid], 240.0)
					elif act_id_a == "campfire_warm":
						var cf_p: Vector3 = p.get("campfire_pos", Vector3.INF) as Vector3
						if cf_p.is_finite():
							actor.face_towards_world_pos(cf_p, 4.5)
							actor.play_tool_action("warm_hands", cf_p)
							actor.show_pixel_bubble("fire", "", 2.5)
						if cid == "starter_uchi":
							_emit_life_event(cid, "rest", "在篝火旁暖了暖手", {"activity": act_id_a}, [cid], 240.0)
					elif act_id_a == "hum_tune":
						actor.play_tool_action("hum_sway")
					elif act_id_a == "gaze_sky":
						actor.play_tool_action("sky_gaze_wish")
						actor.show_pixel_bubble("star" if (clock_hour >= 19 or clock_hour < 6) else "sun", "", 2.4)
						if cid == "starter_uchi":
							var sky_s := "仰头看了会儿夜空" if (clock_hour >= 19 or clock_hour < 6) else "抬头望了会儿天空"
							_emit_life_event(cid, "view", sky_s, {"activity": act_id_a}, [cid], 240.0)
					elif act_id_a == "stroll_plaza" and cid == "starter_uchi":
						_emit_life_event(cid, "stroll", "在广场附近散了会儿步", {"activity": act_id_a}, [cid], 240.0)
			plans[cid] = p
			continue

		# Polite idle path-clearing etiquette: if Clover is actively walking straight through our spot (e.g. narrow bridgehead / doorway), step 0.65m aside & watch!
		if p_actor != null and is_instance_valid(p_actor) and p_actor.visible and bool(p_actor.get("_driven_moving")):
			var rel_id := Vector2(actor.current_anchor_pos.x - p_actor.current_anchor_pos.x, actor.current_anchor_pos.z - p_actor.current_anchor_pos.z)
			var d_id := rel_id.length()
			var pf_id: Vector2 = p_actor.get("_world_facing_xz") as Vector2
			if d_id > 0.02 and d_id < 2.35 and pf_id.length_squared() > 0.01:
				var pfn := pf_id.normalized()
				var ahead_id := pfn.dot(rel_id)
				var lat_id := Vector2(-pfn.y, pfn.x).dot(rel_id)
				if ahead_id > -0.15 and absf(lat_id) < 0.92:
					var perp_r := Vector2(-pfn.y, pfn.x)
					var pref_s := 1.0 if lat_id >= 0.0 else -1.0
					var yield_step := minf(0.95 - absf(lat_id), 1.95 * delta)
					var moved_aside := false
					for s_try: float in [pref_s, -pref_s, 0.0]:
						var try_d := (perp_r * s_try + pfn * 0.28).normalized() if s_try != 0.0 else pfn
						var cand_y := Vector3(actor.current_anchor_pos.x + try_d.x * yield_step, 0.0, actor.current_anchor_pos.z + try_d.y * yield_step)
						cand_y.y = tile_map.world_surface_y(cand_y.x, cand_y.z)
						if _can_npc_step_to(actor, tile_map, actor.current_anchor_pos, cand_y, other_actors):
							var to_p := (-rel_id).normalized()
							actor.apply_driven_motion(cand_y, to_p, yield_step, 0.0)
							actor.look_at_curiosity(p_actor.current_anchor_pos + Vector3(0.0, 0.95, 0.0), 1.5, true)
							moved_aside = true
							break
					if moved_aside:
						plans[cid] = p
						continue

		# Idle wait before picking next stroll / seat goal (with curiosity gaze & micro-choreo!)
		active_social_actors.append({"cid": cid, "actor": actor, "p": p})
		_tick_idle_partner_micro_life(cid, actor, p, p_actor, delta, clock_hour, world_seed)
		var wt := float(p.get("waypoint_timer", 5.0)) - delta
		if wt <= 0.0:
			if is_partner_mgr and is_partner_cabin_hours(clock_hour, _last_villagers) and not is_cabin_duty_deferred(cid):
				send_to_cabin(cid, villagers, tile_map, nav, world_props, day_key, clock_hour)
				continue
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
			var dist_ab_sq := Vector2(act_a.current_anchor_pos.x - act_b.current_anchor_pos.x, act_a.current_anchor_pos.z - act_b.current_anchor_pos.z).length_squared()
			if dist_ab_sq > 2.6 * 2.6:
				continue
			var pair_key := ("%s|%s" % [cid_a, cid_b]) if cid_a < cid_b else ("%s|%s" % [cid_b, cid_a])
			if _pair_social_cds.has(pair_key):
				continue
			var st_a_soc: Variant = Quirks.settings(villagers, cid_a)
			var st_b_soc: Variant = Quirks.settings(villagers, cid_b)
			var soc_mult := maxf(Quirks.social_cooldown_scale(st_a_soc), Quirks.social_cooldown_scale(st_b_soc))
			_pair_social_cds[pair_key] = clampf(55.0 * soc_mult, 30.0, 115.0)
			act_a.end_driven_control()
			act_b.end_driven_control()
			# Keep lateral spacing |Δx| >= 1.15m so the -28.5° camera never stacks peers N/S
			var peer_dx := act_b.current_anchor_pos.x - act_a.current_anchor_pos.x
			if absf(peer_dx) < 1.15 and tile_map != null and not act_a.is_seated_or_seating() and not act_b.is_seated_or_seating():
				var p_side := 1.0 if peer_dx >= 0.0 else -1.0
				var shift_x := (1.15 - absf(peer_dx)) * 0.5 + 0.05
				var cand_b := Vector3(act_b.current_anchor_pos.x + p_side * shift_x, 0.0, act_b.current_anchor_pos.z)
				var cb_cell := IsleTileMapScript.world_to_cell(cand_b.x, cand_b.z)
				if tile_map.in_bounds(cb_cell.x, cb_cell.y) and tile_map.get_walkable_land(cb_cell.x, cb_cell.y):
					cand_b.y = tile_map.world_surface_y(cand_b.x, cand_b.z)
					act_b.current_anchor_pos = cand_b
					act_b.position = cand_b
				var cand_a := Vector3(act_a.current_anchor_pos.x - p_side * shift_x, 0.0, act_a.current_anchor_pos.z)
				var ca_cell := IsleTileMapScript.world_to_cell(cand_a.x, cand_a.z)
				if tile_map.in_bounds(ca_cell.x, ca_cell.y) and tile_map.get_walkable_land(ca_cell.x, ca_cell.y):
					cand_a.y = tile_map.world_surface_y(cand_a.x, cand_a.z)
					act_a.current_anchor_pos = cand_a
					act_a.position = cand_a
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


func _find_campfire_gather_spot(actor_pos: Vector3, tile_map: IsleTileMapScript, nav: IsleTileNavScript, rng: Variant) -> Dictionary:
	if tile_map == null or nav == null:
		return {}
	var fire_points: Array[Vector3] = []
	if _last_world_props != null:
		var cnodes: Variant = _last_world_props.get("_campfire_nodes")
		if cnodes is Array:
			for fn_v in (cnodes as Array):
				var fn := fn_v as Node3D
				if fn != null and is_instance_valid(fn) and fn.is_inside_tree():
					fire_points.append(fn.global_position)
	for pv in tile_map.placements.values():
		var pd := pv as Dictionary
		if String(pd.get("item_id", "")) == "furn_campfire":
			fire_points.append(tile_map.cell_center_world(int(pd.get("cx", 0)), int(pd.get("cz", 0))))
	var acell_cf := IsleTileMapScript.world_to_cell(actor_pos.x, actor_pos.z)
	for fp in fire_points:
		if Vector2(fp.x - actor_pos.x, fp.z - actor_pos.z).length_squared() > 22.0 * 22.0:
			continue
		var fc := IsleTileMapScript.world_to_cell(fp.x, fp.z)
		var ring: Array[Vector2i] = [Vector2i(-2, 1), Vector2i(2, 1), Vector2i(0, 2), Vector2i(-2, 0), Vector2i(2, 0), Vector2i(-1, 2), Vector2i(1, 2)]
		var start_i := int(rng.randi_range(0, ring.size() - 1))
		for off in ring.size():
			var sc: Vector2i = fc + ring[(start_i + off) % ring.size()]
			if not nav.is_walkable(sc.x, sc.y) or not nav.are_cells_connected(acell_cf, sc):
				continue
			var sw := tile_map.cell_center_world(sc.x, sc.y)
			var pr := nav.find_path_world(actor_pos, sw, false, false)
			if bool(pr.get("ok", false)):
				return {"cell": sc, "fire_pos": fp, "path_wps": pr.get("waypoints", [])}
	return {}


func _tick_seated_partner_micro_life(
	cid: String,
	actor: ValleyResidentActor,
	p: Dictionary,
	p_actor: ValleyResidentActor,
	delta: float,
	clock_hour: int,
	world_seed: int
) -> void:
	if delta > 0.5 or actor == null or actor.is_tool_action_active():
		return
	var cd := float(p.get("seat_micro_cd", 4.0)) - delta
	if cd > 0.0:
		p["seat_micro_cd"] = cd
		return
	var mrng := IsleRngScript.for_stream(world_seed, "seat_micro_%s_%d" % [cid, int(_tick_accum * 10.0)], clock_hour)
	var spid := String(p.get("seat_pid", ""))
	var sprop := String(p.get("seat_prop", ""))
	var co_with_hero := (p_actor != null and is_instance_valid(p_actor) and not spid.is_empty() and p_actor.occupied_socket_uid.begins_with(spid + ":"))
	p["seat_micro_cd"] = mrng.randf_range(14.0, 22.0) if co_focus_serene else (mrng.randf_range(4.6, 7.8) if co_with_hero else mrng.randf_range(5.8, 9.8))
	if co_with_hero:
		# Side-by-Side Bench Duet: share warm glances, staggered sips & dangling legs!
		actor.look_at_curiosity(p_actor.current_anchor_pos + Vector3(0.0, 0.95, 0.0), 2.8, true)
		if get_owner("clover") == "autonomy":
			p_actor.look_at_curiosity(actor.current_anchor_pos + Vector3(0.0, 0.95, 0.0), 2.6, true)
		var d_roll := mrng.randf()
		if sprop in ["tea_cup", "coffee_cup"] and d_roll < 0.42:
			actor.play_tool_action("sip_drink")
			actor.show_pixel_bubble("coffee", "", 2.2)
		elif d_roll < 0.76:
			actor.play_tool_action("swing_legs")
			if mrng.randf() < 0.55:
				actor.show_pixel_bubble("heart" if mrng.randf() < 0.5 else "happy", "", 2.2)
		else:
			actor.play_tool_action("hum_sway")
			actor.show_pixel_bubble("music", "", 2.3)
		return
	if p_actor != null and is_instance_valid(p_actor) and actor.current_anchor_pos.distance_to(p_actor.current_anchor_pos) <= 4.8:
		actor.look_at_curiosity(p_actor.current_anchor_pos + Vector3(0.0, 0.95, 0.0), 2.6, true)
	var roll := mrng.randf()
	var st_seat: Variant = Quirks.settings(_last_villagers, cid)
	var seat_traits := Quirks.traits_of(st_seat)
	if "慵懒" in seat_traits and roll < 0.36:
		actor.play_tool_action("doze_nod")
	elif sprop in ["tea_cup", "coffee_cup", "croissant"] and roll < 0.44:
		actor.play_tool_action("sip_drink")
	elif sprop == "book" and roll < 0.50:
		actor.play_tool_action("turn_page")
	elif roll < 0.78:
		actor.play_tool_action("swing_legs")
	elif clock_hour >= 15 or clock_hour < 7:
		actor.play_tool_action("doze_nod")
	else:
		actor.play_tool_action("hum_sway")


func _tick_idle_partner_micro_life(
	cid: String,
	actor: ValleyResidentActor,
	p: Dictionary,
	p_actor: ValleyResidentActor,
	delta: float,
	clock_hour: int,
	world_seed: int
) -> void:
	if delta > 0.5 or actor == null or actor.is_tool_action_active():
		return
	var cd := float(p.get("idle_micro_cd", 3.5)) - delta
	if cd > 0.0:
		p["idle_micro_cd"] = cd
		return
	var irng := IsleRngScript.for_stream(world_seed, "idle_micro_%s_%d" % [cid, int(_tick_accum * 10.0)], clock_hour)
	p["idle_micro_cd"] = irng.randf_range(18.0, 28.0) if co_focus_serene else irng.randf_range(10.0, 20.0)
	if not co_focus_serene and irng.randf() < 0.40:
		# Quiet slice-of-life breathing beat (~40% stillness so residents don't fidget nonstop).
		return
	if p_actor != null and is_instance_valid(p_actor) and actor.current_anchor_pos.distance_to(p_actor.current_anchor_pos) <= 5.0:
		actor.look_at_curiosity(p_actor.current_anchor_pos + Vector3(0.0, 0.95, 0.0), 2.6, true)
	var act_id := String((p.get("activity", {}) as Dictionary).get("id", ""))
	if act_id == "campfire_warm":
		var cf_p: Vector3 = p.get("campfire_pos", Vector3.INF) as Vector3
		if cf_p.is_finite():
			actor.play_tool_action("warm_hands" if irng.randf() < 0.65 else "hum_sway", cf_p)
			return
	if co_focus_serene:
		actor.play_tool_action("sky_gaze_wish" if (_last_is_raining or clock_hour >= 19 or clock_hour < 5) else "hum_sway")
		return
	var temp_p := Quirks.resolve_temperament(_last_villagers, cid)
	if (_last_is_raining or clock_hour >= 19 or clock_hour < 5) and irng.randf() < 0.52:
		actor.play_tool_action("sky_gaze_wish")
	else:
		var g_face_i: Vector3 = p.get("goal_face_pos", Vector3.INF) as Vector3
		if act_id == "water_garden" and g_face_i.is_finite() and irng.randf() < 0.60:
			actor.face_towards_world_pos(g_face_i, 4.0)
			actor.play_tool_action("interact_touch", g_face_i)
			actor.show_pixel_bubble("flower", "", 2.1)
			return
		if act_id == "diy_tinker" and g_face_i.is_finite() and irng.randf() < 0.60:
			actor.face_towards_world_pos(g_face_i, 4.0)
			actor.play_tool_action("interact_touch", g_face_i)
			actor.show_pixel_bubble("lamp" if irng.randf() < 0.5 else "sparkle", "", 2.1)
			return
		if act_id == "music_listen" and irng.randf() < 0.68:
			actor.play_tool_action("hum_sway")
			actor.show_pixel_bubble("music", "", 2.2)
			return
		if act_id == "instrument" and g_face_i.is_finite() and irng.randf() < 0.70:
			actor.face_towards_world_pos(g_face_i, 4.0)
			actor.play_tool_action("play_instrument", g_face_i)
			actor.show_pixel_bubble("music", "", 2.2)
			return
		if act_id == "easel" and g_face_i.is_finite() and irng.randf() < 0.72:
			actor.face_towards_world_pos(g_face_i, 4.0)
			actor.play_tool_action("sketch_paint", g_face_i)
			actor.show_pixel_bubble("star", "", 2.2)
			return
		if act_id == "tabletop" and g_face_i.is_finite() and irng.randf() < 0.65:
			actor.face_towards_world_pos(g_face_i, 4.0)
			actor.play_tool_action("interact_touch", g_face_i)
			actor.show_pixel_bubble("happy", "", 2.2)
			return
		if act_id == "bug_watch" and g_face_i.is_finite() and irng.randf() < 0.68:
			actor.face_towards_world_pos(g_face_i, 4.0)
			actor.look_at_curiosity(g_face_i + Vector3(0.0, 0.35, 0.0), 3.2, true)
			actor.play_tool_action("interact_touch", g_face_i)
			actor.show_pixel_bubble("sparkle" if irng.randf() < 0.6 else "leaf", "", 2.2)
			return
		if act_id in ["photo_spot", "sea_shore"] and g_face_i.is_finite() and irng.randf() < 0.65:
			actor.face_towards_world_pos(g_face_i, 4.0)
			actor.play_tool_action("window_peek" if act_id == "photo_spot" else "sky_gaze_wish", g_face_i)
			actor.show_pixel_bubble("sparkle" if act_id == "photo_spot" else "fish", "", 2.2)
			return
		var qk_p := Quirks.pick_signature_idle_quirk(temp_p, false, irng.randf())
		actor.play_tool_action(String(qk_p.get("action", "hum_sway")))
		var qem_p := String(qk_p.get("emote", ""))
		if not qem_p.is_empty() and irng.randf() < 0.55:
			actor.show_pixel_bubble(qem_p, "", 2.1)


static func garden_cells(tm: IsleTileMapScript) -> Dictionary:
	const Yard = preload("res://scripts/isle/world/isle_personal_yard.gd")
	var yards := Yard.derive(tm)
	var result: Dictionary = yards.partner.cells
	var po := tm.get_plaza_origin()
	for x in range(po.x - 3, po.x + 9):
		for z in range(po.y - 3, po.y + 8):
			if not yards.hero.cells.has(Vector2i(x, z)):
				result[Vector2i(x, z)] = true
	return result


static func can_water(p: Dictionary, cells: Dictionary) -> bool:
	const Life = preload("res://scripts/isle/social/isle_daily_life.gd")
	return p.get("kind") in ["flower", "crop"] and cells.has(Vector2i(p.cx, p.cz)) and not Life.protected(p) and not p.get("meta", {}).get("watered_today", false)


func _find_semantic_outdoor_goal(
	cid: String,
	actor_pos: Vector3,
	tile_map: IsleTileMapScript,
	nav: IsleTileNavScript,
	db_ref: Variant,
	clock_hour: int,
	max_dist_m: float,
	rng: Variant,
	last_activity: String = ""
) -> Dictionary:
	if tile_map == null or nav == null:
		return {}
	var acell := IsleTileMapScript.world_to_cell(actor_pos.x, actor_pos.z)
	var max_cells := maxi(5, int(round(max_dist_m / IsleTileMapScript.TILE_SIZE_M)))
	var pool: Array[Dictionary] = []

	# 1. Off-duty social stroll toward Clover ONLY when Clover is visibly outdoors!
	var pl_sem := _outdoor_player_actor()
	if not is_partner_work_hours(clock_hour) and pl_sem != null:
		var d_hero := Vector2(pl_sem.current_anchor_pos.x - actor_pos.x, pl_sem.current_anchor_pos.z - actor_pos.z).length()
		if d_hero >= 4.0 and d_hero <= max_dist_m:
			var hc := IsleTileMapScript.world_to_cell(pl_sem.current_anchor_pos.x, pl_sem.current_anchor_pos.z)
			for hoff in [Vector2i(0, 1), Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, -1), Vector2i(1, 1), Vector2i(-1, 1)]:
				var h_stand: Vector2i = hc + hoff
				if nav.is_walkable(h_stand.x, h_stand.y) and h_stand != acell:
					pool.append({
						"cell": h_stand,
						"face_pos": pl_sem.current_anchor_pos,
						"activity": {"id": "visit_clover", "label": "正在散步顺路看看伙伴", "short": "探望伙伴", "bubble": "heart"},
					})
					break

	# 2. Real island placements: flowers/crops, DIY workbench, bulletin board, outdoor music/radio, easel, instrument, tabletop
	var garden := garden_cells(tile_map)
	var has_fl := false
	var has_wb := false
	var has_bb := false
	var has_mu := false
	var has_ea := false
	var has_in := false
	var has_tt := false
	for pv in tile_map.placements.values():
		var pd := pv as Dictionary
		var pk := String(pd.get("kind", ""))
		var piid := String(pd.get("item_id", ""))
		var pcx := int(pd.get("cx", 0))
		var pcz := int(pd.get("cz", 0))
		if absi(pcx - acell.x) > max_cells or absi(pcz - acell.y) > max_cells:
			continue
		var act_spec: Dictionary = {}
		if not has_fl and not _last_is_raining and pk in ["flower", "crop"] and can_water(pd, garden):
			act_spec = {"id": "water_garden", "label": "正在照料庭院花草", "short": "照料花草", "bubble": "flower"}
		elif not has_ea and not _last_is_raining and pk == "furniture" and (piid == "furn_artist_easel_canvas" or (db_ref != null and db_ref.has_method("item_has_tag") and bool(db_ref.call("item_has_tag", piid, "art")))):
			act_spec = {"id": "easel", "label": "正在户外画架前写生", "short": "户外写生", "bubble": "star"}
		elif not has_in and not _last_is_raining and pk == "furniture" and (db_ref != null and db_ref.has_method("item_has_tag") and bool(db_ref.call("item_has_tag", piid, "instrument"))):
			act_spec = {"id": "instrument", "label": "正在弹奏户外乐器", "short": "弹奏乐器", "bubble": "music"}
		elif not has_tt and not _last_is_raining and pk == "furniture" and (piid.begins_with("ugc_tbox_") or (db_ref != null and db_ref.has_method("item_has_tag") and bool(db_ref.call("item_has_tag", piid, "tabletop")))):
			act_spec = {"id": "tabletop", "label": "正在研究桌游棋盘", "short": "玩会儿桌游", "bubble": "happy"}
		elif not has_wb and not _last_is_raining and pk == "furniture" and (piid == "furn_diy_workbench" or (db_ref != null and db_ref.has_method("item_has_tag") and bool(db_ref.call("item_has_tag", piid, "workbench")))):
			act_spec = {"id": "diy_tinker", "label": "正在工作台琢磨手作", "short": "琢磨手作", "bubble": "lamp"}
		elif not has_bb and pk == "furniture" and (piid == "furn_bulletin_board" or (db_ref != null and db_ref.has_method("item_has_tag") and bool(db_ref.call("item_has_tag", piid, "bulletin")))):
			act_spec = {"id": "bulletin_read", "label": "正在公告栏看岛屿近况", "short": "浏览公告", "bubble": "question"}
		elif not has_mu and pk == "furniture" and (piid in ["camp_radio", "furn_record_player"] or (db_ref != null and db_ref.has_method("item_has_tag") and bool(db_ref.call("item_has_tag", piid, "music")))):
			act_spec = {"id": "music_listen", "label": "正在伴着音乐轻轻摇摆", "short": "听曲摇摆", "bubble": "music"}
		if act_spec.is_empty():
			continue
		var pw_w := maxi(1, int(pd.get("w", 1)))
		var pw_h := maxi(1, int(pd.get("h", 1)))
		var fp_w := Vector3(
			IsleTileMapScript.ORIGIN_X + (float(pcx) + float(pw_w) * 0.5) * IsleTileMapScript.TILE_SIZE_M,
			0.0,
			IsleTileMapScript.ORIGIN_Z + (float(pcz) + float(pw_h) * 0.5) * IsleTileMapScript.TILE_SIZE_M
		)
		fp_w.y = tile_map.world_surface_y(fp_w.x, fp_w.z)
		for sc_cand in [Vector2i(pcx, pcz + pw_h), Vector2i(pcx - 1, pcz), Vector2i(pcx + pw_w, pcz), Vector2i(pcx, pcz - 1)]:
			if sc_cand != acell and nav.is_walkable(sc_cand.x, sc_cand.y) and tile_map.get_height(sc_cand.x, sc_cand.y) == tile_map.get_height(pcx, pcz):
				pool.append({"cell": sc_cand, "face_pos": fp_w, "activity": act_spec})
				var aid := String(act_spec["id"])
				if aid == "water_garden": has_fl = true
				elif aid == "diy_tinker": has_wb = true
				elif aid == "bulletin_read": has_bb = true
				elif aid == "music_listen": has_mu = true
				elif aid == "easel": has_ea = true
				elif aid == "instrument": has_in = true
				elif aid == "tabletop": has_tt = true
				break

	# 2b. Live outdoor butterflies/beetles observation & gentle stalking (for 捕虫 / 好奇 residents!)
	if not _last_is_raining and _bound_bugs != null and _bound_bugs.get("active_bugs") is Dictionary:
		var abugs: Dictionary = _bound_bugs.get("active_bugs") as Dictionary
		var bug_added := false
		for bv in abugs.values():
			if bug_added or not (bv is Dictionary):
				break
			var bd := bv as Dictionary
			if bool(bd.get("is_swarm", false)) or String(bd.get("ai_state", "")) in ["chasing", "wasp_alert", "wasp_chasing"]:
				continue
			if not bd.has("world_pos"):
				continue
			var bp: Vector3 = bd["world_pos"] as Vector3
			var bd_m := Vector2(bp.x - actor_pos.x, bp.z - actor_pos.z).length()
			if bd_m < 1.6 or bd_m > max_dist_m:
				continue
			var bc := IsleTileMapScript.world_to_cell(bp.x, bp.z)
			for boff in [Vector2i(0, 1), Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, -1)]:
				var b_adj: Vector2i = bc + boff
				if b_adj != acell and nav.is_walkable(b_adj.x, b_adj.y) and tile_map.get_height(b_adj.x, b_adj.y) == tile_map.get_height(bc.x, bc.y):
					pool.append({
						"cell": b_adj,
						"face_pos": bp,
						"activity": {"id": "bug_watch", "label": "正在凑近观察昆虫", "short": "观察昆虫", "bubble": "sparkle"},
					})
					bug_added = true
					break

	# 3. Real shoreline water-gazing / sea-watching / scenic photo spot (strictly adjacent to actual RIVER / POND / SEA!)
	var state_sem: Variant = Quirks.settings(_last_villagers, cid)
	var likes_sea := Quirks.enjoys(state_sem, "sea_shore")
	var likes_photo := Quirks.enjoys(state_sem, "photo_spot")
	var added_sea := false
	var added_water := false
	for _wi in range(20):
		var wx := clampi(acell.x + int(rng.randi_range(-max_cells, max_cells)), 8, IsleTileMapScript.WIDTH - 9)
		var wz := clampi(acell.y + int(rng.randi_range(-max_cells, max_cells)), 8, IsleTileMapScript.HEIGHT - 9)
		if Vector2i(wx, wz) == acell or not nav.is_walkable(wx, wz):
			continue
		var water_nb := Vector2i(-1, -1)
		var water_g := -1
		for wdir: Vector2i in [Vector2i.DOWN, Vector2i.UP, Vector2i.LEFT, Vector2i.RIGHT]:
			var nb: Vector2i = Vector2i(wx, wz) + wdir
			if tile_map.in_bounds(nb.x, nb.y):
				var g_nb := tile_map.get_ground(nb.x, nb.y)
				if g_nb in [IsleTileMapScript.Ground.RIVER, IsleTileMapScript.Ground.POND, IsleTileMapScript.Ground.SEA]:
					water_nb = nb
					water_g = g_nb
					break
		if water_nb.x >= 0:
			if water_g == IsleTileMapScript.Ground.SEA and likes_sea and not added_sea:
				pool.append({
					"cell": Vector2i(wx, wz),
					"face_pos": tile_map.cell_center_world(water_nb.x, water_nb.y),
					"activity": {"id": "sea_shore", "label": "正在海边看浪花", "short": "海边看浪", "bubble": "fish"},
				})
				added_sea = true
			elif not added_water:
				var w_act: Dictionary
				if likes_photo and not _last_is_raining:
					w_act = {"id": "photo_spot", "label": "正在水岸边取景赏景", "short": "水岸赏景", "bubble": "sparkle"}
				else:
					w_act = ACTIVITIES[1] if (int(rng.randi_range(0, 1)) == 0 and not _last_is_raining) else ACTIVITIES[5]
				pool.append({
					"cell": Vector2i(wx, wz),
					"face_pos": tile_map.cell_center_world(water_nb.x, water_nb.y),
					"activity": w_act,
				})
				added_water = true
			if added_water and (not likes_sea or added_sea):
				break

	if pool.is_empty():
		return {}
	# Weighted preference scoring: hobby enjoyment + current-period learned habits + 好奇 curiosity bonus + variety decay!
	var cur_mult := Quirks.curiosity_weight_mult(state_sem)
	var rec_acts: Array = _recent_outdoor_acts.get(cid, []) as Array
	var scored: Array[Dictionary] = []
	for idx in range(pool.size()):
		var cand := pool[idx]
		var aid_s := String((cand["activity"] as Dictionary).get("id", ""))
		if aid_s == last_activity and last_activity != "water_garden":
			continue
		var w_sc := 1.0
		if Quirks.enjoys(state_sem, aid_s):
			w_sc += 4.5
		if aid_s in ["bug_watch", "bulletin_read", "fish_bank", "photo_spot", "easel", "tabletop"]:
			w_sc *= cur_mult
		var hab_id := ""
		match aid_s:
			"bug_watch": hab_id = "bug_watch"
			"water_garden": hab_id = "garden"
			"diy_tinker": hab_id = "craft"
			"easel": hab_id = "paint"
			"instrument", "music_listen": hab_id = "music"
			"tabletop": hab_id = "tabletop"
			"fish_bank", "sea_shore", "photo_spot", "gaze_sky": hab_id = "stroll_shore"
		if not hab_id.is_empty() and Quirks.has_habit_for_hour(state_sem, clock_hour, hab_id):
			w_sc += 3.5
		if rec_acts.has(aid_s):
			w_sc *= 0.45
		if _life_picker != null:
			w_sc *= _life_picker.fatigue_multiplier(cid, "out_" + aid_s)
		scored.append({"cand": cand, "score": w_sc + rng.randf_range(0.0, 1.8)})
	if scored.is_empty():
		for cand_fb in pool:
			scored.append({"cand": cand_fb, "score": rng.randf_range(0.0, 1.0)})
	var max_dist_sq := max_dist_m * max_dist_m
	var remaining: Array[Dictionary] = scored.duplicate()
	while not remaining.is_empty():
		var sc_item := IsleLifePickerScript.pick_top_k(remaining, rng, "score", 3)
		remaining.erase(sc_item)
		var cand := sc_item["cand"] as Dictionary
		var c_cell := cand["cell"] as Vector2i
		if not nav.are_cells_connected(acell, c_cell):
			continue
		var sw := tile_map.cell_center_world(c_cell.x, c_cell.y)
		if Vector2(sw.x - actor_pos.x, sw.z - actor_pos.z).length_squared() > max_dist_sq:
			continue
		var pr := nav.find_path_world(actor_pos, sw, false, false)
		if bool(pr.get("ok", false)):
			cand["path_wps"] = pr.get("waypoints", [])
			var chosen_aid := String((cand["activity"] as Dictionary).get("id", ""))
			if not chosen_aid.is_empty():
				var hist: Array = (_recent_outdoor_acts.get(cid, []) as Array).duplicate()
				hist.append(chosen_aid)
				while hist.size() > 2:
					hist.remove_at(0)
				_recent_outdoor_acts[cid] = hist
				if _life_picker != null:
					_life_picker.record_activity(cid, "out_" + chosen_aid, 0.30)
			return cand
	return {}
