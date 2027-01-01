extends RefCounted
class_name IsleResidentMover
## Per-resident locomotion deep module (Phase 1 of docs/archive/multi-resident-plan.md).
##
## Owns everything that used to be hard-wired to the single hero inside IslePlayerController:
## A* waypoint following, actor-to-actor passing, cliff hops, river vaults, arrival/abort
## delivery of pending actions, and the 3D destination ring. One instance per resident; the
## single IslePlayerController keeps input / camera / HUD and steps EVERY registered mover on
## the same clock so two residents can walk simultaneously without ever teleporting.

const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleTileNavScript = preload("res://scripts/isle/world/isle_tile_nav.gd")
const IsleTerrainChunksScript = preload("res://scripts/isle/world/isle_terrain_chunks.gd")
const IsleEventBusScript = preload("res://scripts/isle/core/isle_event_bus.gd")
const IsleMotorScript = preload("res://scripts/isle/player/isle_motor.gd")
const IsleSeaFieldScript = preload("res://scripts/isle/world/isle_sea_field.gd")
const IsleSwimMotorScript = preload("res://scripts/isle/player/isle_swim_motor.gd")
const IsleSwimStateScript = preload("res://scripts/isle/player/isle_swim_state.gd")
const ResidentPassingScript = preload("res://scripts/resident_passing.gd")

signal action_arrived(action: Dictionary)
signal action_aborted(action: Dictionary, reason: String)
signal stage_step_off_requested()
signal acre_changed(acre: Vector2i)
## Emitted the instant a fresh execution identity is allocated for this resident.
signal execution_started(execution_id: int)
## Emitted when a live route is torn down without an arrival (invalid actor, map change, ...).
signal route_terminated(reason: String)
## R2-O: the ONE terminal lifecycle event per execution id. `state` is exactly one of
## "done" / "cancelled" / "aborted" / "replaced" and fires at most once per execution id
## (including bare walks with no pending action).
signal execution_finished(cid: String, execution_id: int, state: String, action: Dictionary, reason: String)

const HERO_CID: String = "clover"

const SRC_PLAYER: String = "player"
const SRC_AGENT: String = "agent"
const SRC_AUTONOMY: String = "autonomy"

const PRIO_AUTONOMY_STROLL: int = 10
const PRIO_AUTONOMY_CABIN: int = 20
const PRIO_LOCAL_WORK: int = 12
const PRIO_PLAYER_OR_AGENT: int = 30

var char_id: String = ""
var host: Node = null # IslePlayerController; used only as an audio / tree context node.
var actor: ValleyResidentActor = null
var motor: IsleMotorScript = IsleMotorScript.new()

var tile_map: IsleTileMapScript = null
var tile_nav: IsleTileNavScript = null
var terrain_chunks: IsleTerrainChunksScript = null
var event_bus: IsleEventBusScript = null

var current_acre: Vector2i = Vector2i(-1, -1)

# --- Route map binding (per resident, NEVER blindly re-copied from the hero every frame) ---
## Human-readable id of the map this mover's tile_map currently represents ("main", "harbor", "tour", ...).
var bound_map_id: String = ""
## Monotonic scene epoch captured when a route begins; a scene switch bumps it.
var bound_map_epoch: int = 0
## The map a LIVE route was pathed against. A later rebind to another map terminates the route.
var route_tile_map: IsleTileMapScript = null
var route_map_id: String = ""
var route_map_epoch: int = 0
## Last waypoint of the live route (Vector3.INF when idle).
var route_destination: Vector3 = Vector3.INF

var allow_vault_nav: bool = false
var allow_ladder_nav: bool = true # Residents can freely hop up/down 1 cliff tier.
var interior_walk: Variant = null # Non-null IsleInteriorWalk when inside any 3D interior.
var swim_field: IsleSeaFieldScript = null # Non-null ONLY while actively swimming.
var swim_motor: IsleSwimMotorScript = null
var swim_state: IsleSwimStateScript = null

var _nav_waypoints: Array[Vector3] = []
var _nav_edges: Array[String] = []
var _nav_rem_dist: PackedFloat32Array = PackedFloat32Array()
var _nav_wp_idx: int = 0
var _nav_running: bool = false
var _nav_sneaking: bool = false
var player_commanded_move: bool = false
var _stuck_timer_s: float = 0.0
var _last_step_pos: Vector3 = Vector3.ZERO
var _wp_best_dist: float = INF
var _wp_best_idx: int = -1
var _repath_attempts: int = 0
var _passing: ResidentPassingScript = ResidentPassingScript.new()
var _forced_input_xz: Vector2 = Vector2.ZERO
var _forced_running: bool = false

# Smooth parabolic 1-tier cliff hop state (up +1 or down -1 tier).
var _cliff_hop_active: bool = false
var _cliff_hop_t: float = 0.0
var _cliff_hop_dur: float = 0.28
var _cliff_hop_from: Vector3 = Vector3.ZERO
var _cliff_hop_to: Vector3 = Vector3.ZERO
var _cliff_hop_is_up: bool = true
var _cliff_hop_facing: Vector2 = Vector2(0.0, 1.0)
var _cliff_hop_advances_wp: bool = false

# Smooth vaulting-pole leap across rivers/ponds.
var _river_vault_active: bool = false
var _river_vault_t: float = 0.0
var _river_vault_dur: float = 0.56
var _river_vault_to: Vector3 = Vector3.ZERO
var _river_vault_facing: Vector2 = Vector2(0.0, 1.0)
var _river_vault_advances_wp: bool = false

# RimWorld Walk-Then-Interact pending action queue.
var _pending_action: Dictionary = {}
var _pending_face_pos: Vector3 = Vector3.ZERO
var _has_pending_face: bool = false

# Monotonic EXECUTION identity so a replaced command can never fire late.
# NOTE: `execution_id` is a mover-owned key. It NEVER touches a business `action_id`
# (dining / music / habitat / exhibition pills already use `action_id` as a String).
var execution_seq: int = 0
var active_execution_id: int = 0

# --- R2-A: execution provenance so autonomy can reconcile a superseded plan safely ---
## Who issued the LIVE execution: "player" / "agent" / "autonomy". ONLY an autonomy-owned
## execution may ever be re-planned by autonomy; player / Agent routes are never touched.
var source: String = SRC_PLAYER
## Source-specific narrow-bridge / passing priority (see resident_passing.guide_isle_driven).
var nav_prio: int = PRIO_PLAYER_OR_AGENT
## Autonomy plan identity captured when an autonomy-owned execution began.
var autonomy_plan_seq: int = -1
var autonomy_target_cell: Vector2i = Vector2i(-99, -99)
var autonomy_mode: String = ""
var autonomy_personal_duty: String = ""

# Subtle 3D ground destination ring showing where this resident is walking.
var _dest_ring_node: MeshInstance3D = null
var _dest_ring_parent: Node = null
var _dest_ring_pulse: float = 0.0


func setup(p_char_id: String, p_host: Node, p_actor: ValleyResidentActor) -> void:
	char_id = p_char_id
	host = p_host
	rebind_actor(p_actor)


func rebind_actor(p_actor: ValleyResidentActor) -> void:
	## Cleanly rebinds the visual actor when scene nodes are rebuilt, keeping runtime identity.
	var prev_valid := has_valid_actor()
	if p_actor == actor and prev_valid:
		_ensure_dest_ring()
		return
	var had_route := not _nav_waypoints.is_empty() or not _pending_action.is_empty() or _cliff_hop_active or _river_vault_active
	actor = p_actor
	_free_dest_ring()
	if not has_valid_actor():
		actor = null
		if prev_valid or had_route:
			_teardown_route("actor_released")
		return
	## A REBUILT actor is a different node: any in-flight route belonged to the old body and is
	## torn down instead of silently continuing from the new body's position.
	if prev_valid and had_route:
		_teardown_route("actor_rebuilt")
	_last_step_pos = actor.current_anchor_pos
	_ensure_dest_ring()


func detach_actor() -> void:
	## Explicitly releases a rebuilt / removed actor: the route, the ring and the pending action die.
	var was_valid := actor != null and is_instance_valid(actor)
	actor = null
	_free_dest_ring()
	if was_valid or not _nav_waypoints.is_empty() or not _pending_action.is_empty():
		_teardown_route("actor_released")


func bind_map(p_tile_map: IsleTileMapScript, p_tile_nav: IsleTileNavScript, p_terrain_chunks: IsleTerrainChunksScript, p_map_id: String, p_epoch: int) -> void:
	## Per-resident map binding. A live route pathed against a different map is terminated
	## instead of running against the wrong navigation grid.
	## R2-W: an identical re-bind (the same map / nav / chunks AND the ring still parented to the
	## same node) is a PURE NO-OP: `get_resident_mover()` re-binds on every access, so an
	## unconditional free would destroy an ACTIVE destination ring (and reallocate its mesh +
	## material) mid-walk.
	var same_maps := (tile_map == p_tile_map and tile_nav == p_tile_nav and terrain_chunks == p_terrain_chunks)
	tile_map = p_tile_map
	tile_nav = p_tile_nav
	terrain_chunks = p_terrain_chunks
	bound_map_id = p_map_id
	bound_map_epoch = p_epoch
	if route_tile_map != null and route_tile_map != tile_map:
		_teardown_route("map_changed")
		return
	var parent_now: Node = null
	if has_valid_actor():
		parent_now = actor.get_parent()
	var ring_parent_ok := (parent_now != null and parent_now == _dest_ring_parent and _dest_ring_node != null and is_instance_valid(_dest_ring_node))
	if not (same_maps and ring_parent_ok):
		_free_dest_ring()
	if has_valid_actor() and _dest_ring_node == null:
		_ensure_dest_ring()


func has_valid_actor() -> bool:
	return actor != null and is_instance_valid(actor)


func _free_dest_ring() -> void:
	if _dest_ring_node != null and is_instance_valid(_dest_ring_node):
		_dest_ring_node.queue_free()
	_dest_ring_node = null
	_dest_ring_parent = null


func _teardown_route(reason: String) -> void:
	## Cancels everything this mover owns without delivering anything.
	_nav_waypoints.clear()
	_nav_edges.clear()
	_nav_rem_dist.clear()
	_nav_wp_idx = 0
	_nav_running = false
	_nav_sneaking = false
	player_commanded_move = false
	_stuck_timer_s = 0.0
	_wp_best_dist = INF
	_wp_best_idx = -1
	_repath_attempts = 0
	_forced_input_xz = Vector2.ZERO
	_forced_running = false
	_cliff_hop_active = false
	_cliff_hop_advances_wp = false
	_river_vault_active = false
	_river_vault_advances_wp = false
	var term_act := _pending_action
	_pending_action = {}
	_has_pending_face = false
	_pending_face_pos = Vector3.ZERO
	route_tile_map = null
	route_map_id = ""
	route_map_epoch = 0
	route_destination = Vector3.INF
	_passing.reset()
	_hide_dest_ring()
	## R2-O: a teardown ALWAYS closes the live execution exactly once (never a zero-id outcome).
	## R2-J: retirement happens BEFORE anything else can observe the cleared route.
	_finish_execution("cancelled", reason, term_act)
	route_terminated.emit(reason)


func dispose() -> void:
	_free_dest_ring()
	_passing.reset()


# =============================================================================
# Execution lifecycle (R2-A / R2-J / R2-O)
# =============================================================================
func has_active_execution() -> bool:
	return active_execution_id > 0


func _finish_execution(state: String, reason: String, action: Dictionary) -> bool:
	## The single terminal lifecycle event for the LIVE execution. Never fires twice for one id
	## and never fires for a zero id.
	if active_execution_id <= 0:
		return false
	var eid := active_execution_id
	active_execution_id = 0
	execution_finished.emit(char_id, eid, state, action, reason)
	return true


func _finish_execution_if(eid: int, state: String, reason: String, action: Dictionary) -> bool:
	## Re-entrancy guard: an arrival handler may synchronously start a NEW execution, so the
	## terminal event for `eid` must never retire the newer identity.
	if eid <= 0 or active_execution_id != eid:
		return false
	active_execution_id = 0
	execution_finished.emit(char_id, eid, state, action, reason)
	return true


static func normalize_source(p_source: String) -> String:
	var s := p_source.strip_edges().to_lower()
	if s == SRC_AGENT:
		return SRC_AGENT
	if s == SRC_AUTONOMY:
		return SRC_AUTONOMY
	return SRC_PLAYER


static func _resolve_nav_prio(p_source: String, p_meta: Dictionary, act: Dictionary) -> int:
	## R2-A: source-specific passing / narrow-bridge priority. A delegated AUTONOMY route must
	## keep yielding to the hero (10 / 20), never inherit the player rank (30).
	var kind := String(act.get("kind", ""))
	if kind == "local_work" or p_meta.get("team", false):
		return PRIO_LOCAL_WORK
	if p_source == SRC_AUTONOMY:
		var mode := String(p_meta.get("mode", "walk"))
		return PRIO_AUTONOMY_CABIN if mode == "walk_to_cabin" else PRIO_AUTONOMY_STROLL
	return PRIO_PLAYER_OR_AGENT


func _begin_execution(p_source: String, p_meta: Dictionary, act: Dictionary) -> int:
	## Atomically retires any previous execution as "replaced" and installs a fresh identity.
	var prev_eid := active_execution_id
	if prev_eid > 0:
		var prev_act := _pending_action.duplicate(true)
		active_execution_id = 0
		execution_finished.emit(char_id, prev_eid, "replaced", prev_act, "superseded")
	execution_seq += 1
	active_execution_id = execution_seq
	source = normalize_source(p_source)
	nav_prio = _resolve_nav_prio(source, p_meta, act)
	if source == SRC_AUTONOMY:
		autonomy_plan_seq = int(p_meta.get("plan_seq", -1))
		autonomy_target_cell = p_meta.get("target_cell", Vector2i(-99, -99)) as Vector2i
		autonomy_mode = String(p_meta.get("mode", "walk"))
		autonomy_personal_duty = String(p_meta.get("personal_duty", "")).strip_edges()
	else:
		autonomy_plan_seq = -1
		autonomy_target_cell = Vector2i(-99, -99)
		autonomy_mode = ""
		autonomy_personal_duty = ""
	execution_started.emit(active_execution_id)
	return active_execution_id


func allocate_execution_id() -> int:
	## Legacy helper: installs a fresh execution identity, retiring any previous one as "replaced".
	return _begin_execution(source, {}, _pending_action)


func stamp_action(act: Dictionary, p_source: String = "") -> Dictionary:
	## Every pending walk/interaction action carries its executing resident and a monotonic execution id.
	## Any existing business `action_id` (String, e.g. "taste_dish") is left completely untouched.
	var out := act.duplicate(true)
	out["actor_cid"] = char_id
	out["execution_id"] = _begin_execution(normalize_source(p_source) if not p_source.is_empty() else source, {}, act)
	return out


func get_autonomy_tag() -> Dictionary:
	## R2-A: what the LIVE execution actually is, so autonomy can tell whether its plan was superseded.
	return {
		"valid": active_execution_id > 0,
		"execution_id": active_execution_id,
		"source": source,
		"nav_prio": nav_prio,
		"plan_seq": autonomy_plan_seq,
		"target_cell": autonomy_target_cell,
		"mode": autonomy_mode,
		"personal_duty": autonomy_personal_duty,
	}


func get_route_destination() -> Vector3:
	return route_destination


func get_pending_action() -> Dictionary:
	return _pending_action


func set_pending_action(act: Dictionary) -> void:
	_pending_action = act


func has_pending_action() -> bool:
	return not _pending_action.is_empty()


func _rebuild_nav_rem_dist() -> void:
	var n := _nav_waypoints.size()
	_nav_rem_dist.resize(n)
	if n == 0:
		return
	_nav_rem_dist[n - 1] = 0.0
	for i in range(n - 2, -1, -1):
		var a := _nav_waypoints[i]
		var b := _nav_waypoints[i + 1]
		var dx := b.x - a.x
		var dz := b.z - a.z
		_nav_rem_dist[i] = _nav_rem_dist[i + 1] + sqrt(dx * dx + dz * dz)


func _ensure_dest_ring() -> void:
	if _dest_ring_node != null and is_instance_valid(_dest_ring_node):
		return
	if not has_valid_actor() or actor.get_parent() == null:
		return
	var ring := MeshInstance3D.new()
	ring.name = "IsleClickDestRing_%s" % char_id
	var tm := TorusMesh.new()
	tm.inner_radius = 0.34
	tm.outer_radius = 0.48
	tm.rings = 16
	tm.ring_segments = 6
	ring.mesh = tm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("#8FD6A0")
	mat.emission_enabled = true
	mat.emission = Color("#FAF5E6")
	mat.emission_energy_multiplier = 0.45
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.roughness = 1.0
	ring.material_override = mat
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring.visible = false
	var ring_parent := actor.get_parent()
	ring_parent.add_child(ring)
	_dest_ring_node = ring
	_dest_ring_parent = ring_parent


func _show_dest_ring(wp: Vector3, is_action: bool = false) -> void:
	_ensure_dest_ring()
	if _dest_ring_node == null or not is_instance_valid(_dest_ring_node):
		return
	_dest_ring_node.position = Vector3(wp.x, wp.y + 0.06, wp.z)
	var mat := _dest_ring_node.material_override as StandardMaterial3D
	if mat != null:
		mat.albedo_color = Color("#F08A5D") if is_action else Color("#8FD6A0")
	_dest_ring_node.visible = true
	_dest_ring_pulse = 0.0


func _hide_dest_ring() -> void:
	if _dest_ring_node != null and is_instance_valid(_dest_ring_node):
		_dest_ring_node.visible = false


func set_scripted_input(dir_xz: Vector2, running: bool = false, p_player_commanded: bool = false) -> void:
	## Reserved strictly for headless automated motion tests.
	_forced_input_xz = dir_xz
	_forced_running = running
	if dir_xz.length_squared() > 0.001:
		player_commanded_move = p_player_commanded
	elif _nav_waypoints.is_empty() and not _cliff_hop_active and not _river_vault_active:
		player_commanded_move = false


func get_player_cell() -> Vector2i:
	if not has_valid_actor():
		return Vector2i.ZERO
	return IsleTileMapScript.world_to_cell(actor.current_anchor_pos.x, actor.current_anchor_pos.z)


func get_facing_tile() -> Vector2i:
	var c := get_player_cell()
	var f := motor.facing_xz
	var step := Vector2i.ZERO
	if absf(f.x) >= absf(f.y):
		step.x = 1 if f.x >= 0.0 else -1
	else:
		step.y = 1 if f.y >= 0.0 else -1
	return Vector2i(
		clampi(c.x + step.x, 0, IsleTileMapScript.WIDTH - 1),
		clampi(c.y + step.y, 0, IsleTileMapScript.HEIGHT - 1)
	)


func face_world_point(world_pt: Vector3) -> void:
	if not has_valid_actor() or actor.is_seated_or_seating() or actor.is_getting_up():
		return
	var d := Vector2(world_pt.x - actor.current_anchor_pos.x, world_pt.z - actor.current_anchor_pos.z)
	if d.length_squared() > 0.0025:
		motor.facing_xz = d.normalized()
		actor.apply_driven_motion(actor.current_anchor_pos, motor.facing_xz, 0.0, 0.0)


func cancel_click_walk(clear_pending: bool = true, reason: String = "cancelled") -> void:
	## R2-J: EVERY external cancellation path retires the live execution FIRST (and emits the
	## terminal `cancelled` event) so no saved / late arrival callback can ever match again.
	## The ONLY exception is the internal post-arrival cleanup (`clear_pending == false`), whose
	## terminal event is emitted by the delivery / abort path that owns it.
	if clear_pending:
		_finish_execution("cancelled", reason, _pending_action)
	_nav_waypoints.clear()
	_nav_edges.clear()
	_nav_rem_dist.clear()
	_nav_wp_idx = 0
	_nav_running = false
	_nav_sneaking = false
	player_commanded_move = false
	_stuck_timer_s = 0.0
	_wp_best_dist = INF
	_wp_best_idx = -1
	_repath_attempts = 0
	_passing.reset()
	if has_valid_actor():
		actor.set_meta("isle_nav_prio", PRIO_AUTONOMY_STROLL)
	if _cliff_hop_active:
		_cliff_hop_advances_wp = false
	if _river_vault_active:
		_river_vault_advances_wp = false
	if clear_pending:
		_pending_action = {}
		_has_pending_face = false
	route_tile_map = null
	route_map_id = ""
	route_map_epoch = 0
	route_destination = Vector3.INF
	_hide_dest_ring()


func is_moving() -> bool:
	## A mover whose actor was freed / removed is NEVER considered busy.
	if not has_valid_actor():
		return false
	return _cliff_hop_active or _river_vault_active or not _nav_waypoints.is_empty() or _forced_input_xz.length_squared() > 0.001


func get_nav_waypoints() -> Array[Vector3]:
	return _nav_waypoints.duplicate()


func is_cliff_hopping() -> bool:
	return _cliff_hop_active


func is_river_vaulting() -> bool:
	return _river_vault_active


func abort_cliff_hop() -> void:
	_cliff_hop_active = false
	_cliff_hop_advances_wp = false
	_river_vault_active = false
	_river_vault_advances_wp = false


func hard_stop_for_map_switch(reason: String = "map_changed") -> void:
	## R3-01: a scene / map switch is a HARD STOP for this resident's BODY.
	## `cancel_click_walk()` alone only clears `_cliff_hop_advances_wp` / `_river_vault_advances_wp`
	## and the route map, so a resident caught MID-HOP / MID-VAULT kept `_cliff_hop_active == true`
	## and was teleported to the hop target on the next frame (106m on a Mystery Tour depart),
	## and a scripted forced input / motor velocity kept pushing the body across the switch.
	## Every map-switch entrypoint MUST call this on EVERY resident before binding a new map.
	_cliff_hop_active = false
	_cliff_hop_advances_wp = false
	_river_vault_active = false
	_river_vault_advances_wp = false
	_forced_input_xz = Vector2.ZERO
	_forced_running = false
	motor.reset()
	cancel_click_walk(true, reason)


func _can_cliff_hop_between(from_c: Vector2i, to_c: Vector2i) -> bool:
	if tile_map == null or from_c == to_c:
		return false
	if not tile_map.in_bounds(to_c.x, to_c.y) or not tile_map.get_walkable_land(to_c.x, to_c.y):
		return false
	var step := to_c - from_c
	if absi(step.x) + absi(step.y) != 1:
		return false
	var h0 := tile_map.get_height(from_c.x, from_c.y)
	var h1 := tile_map.get_height(to_c.x, to_c.y)
	# Beach (0) <-> L1 grass (1) is a smooth walkable slope; real cliffs are strictly L1<->L2 and L2<->L3.
	if h0 < 1 or h1 < 1 or absi(h1 - h0) != 1:
		return false
	# Respect ramp cheek walls and let ramps themselves walk smoothly without hopping.
	if not tile_map.ramps.is_empty():
		var r0 := tile_map.get_ramp_at(from_c.x, from_c.y)
		var r1 := tile_map.get_ramp_at(to_c.x, to_c.y)
		if not r0.is_empty() or not r1.is_empty():
			return false
	# Ensure destination cell center is not blocked by a solid building/prop collider.
	if actor != null and actor.is_inside_tree() and not bool(actor.get_meta("stay_behind_main_island", false)):
		var w3d := actor.get_world_3d()
		if w3d != null and w3d.direct_space_state != null:
			var dst_w := tile_map.cell_center_world(to_c.x, to_c.y)
			if not ValleyPhysicsContract._is_capsule_free_at(w3d.direct_space_state, dst_w, IsleMotorScript.ACTOR_RADIUS_M, IsleMotorScript.ACTOR_HEIGHT_M):
				return false
	return true


func _start_cliff_hop(from_pos: Vector3, to_pos: Vector3, advances_wp: bool) -> void:
	_cliff_hop_active = true
	_cliff_hop_t = 0.0
	_cliff_hop_from = from_pos
	_cliff_hop_to = to_pos
	_cliff_hop_is_up = (to_pos.y > from_pos.y + 0.1)
	_cliff_hop_dur = 0.30 if _cliff_hop_is_up else 0.26
	_cliff_hop_advances_wp = advances_wp
	var d_xz := Vector2(to_pos.x - from_pos.x, to_pos.z - from_pos.z)
	if d_xz.length_squared() > 0.0004:
		_cliff_hop_facing = d_xz.normalized()
		motor.facing_xz = _cliff_hop_facing
	else:
		_cliff_hop_facing = motor.facing_xz
	motor.reset()
	_stuck_timer_s = 0.0
	ValleyPocketUiTheme.play_sfx("select", host)


func start_river_vault(from_pos: Vector3, to_pos: Vector3, advances_wp: bool = false, p_player_commanded: bool = false) -> void:
	if not has_valid_actor():
		return
	_cliff_hop_active = false
	_river_vault_active = true
	_river_vault_t = 0.0
	_river_vault_dur = 0.56
	_river_vault_to = to_pos
	_river_vault_advances_wp = advances_wp
	if not advances_wp:
		player_commanded_move = p_player_commanded
	var d_xz := Vector2(to_pos.x - from_pos.x, to_pos.z - from_pos.z)
	if d_xz.length_squared() > 0.0004:
		_river_vault_facing = d_xz.normalized()
		motor.facing_xz = _river_vault_facing
	else:
		_river_vault_facing = motor.facing_xz
	motor.reset()
	_stuck_timer_s = 0.0
	if terrain_chunks != null and terrain_chunks.tile_map == tile_map:
		terrain_chunks.ensure_route_ground([to_pos])
	actor.apply_driven_motion(to_pos, _river_vault_facing, 0.0, 0.0)
	actor.play_tool_action("vault_river", to_pos, {"start_pos": from_pos, "end_pos": to_pos, "duration": _river_vault_dur})
	_last_step_pos = to_pos
	ValleyPocketUiTheme.play_sfx("confirm", host)


func is_running() -> bool:
	return is_moving() and (_nav_running or _forced_running) and not _nav_sneaking


func is_sneaking() -> bool:
	return is_moving() and _nav_sneaking


func set_interior_walk(p_walk: Variant) -> void:
	if p_walk != null:
		swim_field = null
		swim_motor = null
		if swim_state != null:
			swim_state.force_land()
	_cliff_hop_active = false
	_river_vault_active = false
	interior_walk = p_walk
	cancel_click_walk(true)
	motor.reset()


func set_swim_context(p_sea_field: IsleSeaFieldScript, p_swim_motor: IsleSwimMotorScript, p_swim_state: IsleSwimStateScript) -> void:
	## Enforces the invariant: `interior_walk` and `swim_field` can NEVER be non-null simultaneously.
	_cliff_hop_active = false
	_cliff_hop_advances_wp = false
	_river_vault_active = false
	_river_vault_advances_wp = false
	if p_sea_field != null:
		interior_walk = null
		swim_field = p_sea_field
		swim_motor = p_swim_motor
		swim_state = p_swim_state
		if swim_motor != null:
			swim_motor.reset(motor.facing_xz)
	else:
		if swim_motor != null:
			motor.facing_xz = swim_motor.facing_xz
		swim_field = null
		swim_motor = null
		swim_state = null
		motor.reset()
	cancel_click_walk(true)


func walk_to_world_point(world_pt: Vector3, run_fast: bool = false, clear_pending: bool = true, p_player_commanded: bool = false, p_source: String = SRC_PLAYER, p_meta: Dictionary = {}) -> bool:
	## R2-O: the path is computed FIRST. Nothing about the live execution (waypoints, route map,
	## pending action, execution id) is mutated until a real route exists, so a failed
	## replacement leaves the previous route 100% intact.
	if not has_valid_actor():
		return false
	var plan := _compute_path(world_pt, clear_pending)
	if not bool(plan.get("ok", false)):
		return false
	_begin_execution(p_source, p_meta, _pending_action if not clear_pending else {})
	if clear_pending:
		_pending_action = {}
		_has_pending_face = false
	_install_route(plan, run_fast, p_player_commanded, not clear_pending, Vector3.ZERO, clear_pending)
	return not _nav_waypoints.is_empty()


func precompute_path(world_pt: Vector3, start_override: Vector3 = Vector3.INF, clear_pending: bool = true) -> Dictionary:
	## R3-07 / R3-03: PURE path pre-computation from an OPTIONAL hypothetical start position
	## (a seat dismount spot, a cabin porch, ...). Reads state only - mutates NOTHING (no
	## waypoints, no route map, no pending action, no execution id) - so a caller can verify
	## reachability BEFORE standing anyone up or leaving a cabin.
	if not has_valid_actor():
		return {"ok": false}
	if not start_override.is_finite() or interior_walk != null or swim_field != null or tile_nav == null:
		return _compute_path(world_pt, clear_pending)
	## Exactly the same math as `_compute_path` (including the reachable-goal snap), but from
	## `start_override` instead of the live body position.
	var goal_pt := world_pt
	var res := tile_nav.find_path_world(start_override, goal_pt, allow_vault_nav, allow_ladder_nav)
	var snapped := false
	if not bool(res.get("ok", false)) and clear_pending:
		var snap_g := tile_nav.resolve_reachable_world_goal(start_override, world_pt, allow_vault_nav, allow_ladder_nav, 3.4)
		if bool(snap_g.get("ok", false)):
			goal_pt = snap_g["pos"] as Vector3
			res = tile_nav.find_path_world(start_override, goal_pt, allow_vault_nav, allow_ladder_nav)
			if bool(res.get("ok", false)) and bool(snap_g.get("snapped", false)):
				snapped = true
	if not bool(res.get("ok", false)):
		return {"ok": false}
	var wps_o: Array[Vector3] = []
	for wp_o in (res.get("waypoints", []) as Array):
		wps_o.append(wp_o as Vector3)
	if wps_o.is_empty():
		return {"ok": false}
	var edges_o: Array[String] = []
	for ed_o in (res.get("edges", []) as Array):
		edges_o.append(String(ed_o))
	return {"ok": true, "kind": "tile", "waypoints": wps_o, "edges": edges_o, "goal": goal_pt, "face_pos": world_pt if snapped else Vector3.INF, "snapped": snapped}


func _compute_path(world_pt: Vector3, clear_pending: bool) -> Dictionary:
	## PURE path computation: reads state, mutates NOTHING (no waypoints, no route map, no pending
	## action, no execution id). Returns {ok, kind, waypoints, edges, goal, face_pos, snapped}.
	if not has_valid_actor():
		return {"ok": false}
	if interior_walk != null:
		var res_i: Dictionary = interior_walk.call("find_path_world", actor.current_anchor_pos, world_pt) as Dictionary
		if not bool(res_i.get("ok", false)):
			return {"ok": false}
		var wps_i: Array[Vector3] = []
		for wp in (res_i.get("waypoints", []) as Array):
			wps_i.append(wp as Vector3)
		if wps_i.is_empty():
			return {"ok": false}
		return {"ok": true, "kind": "interior", "waypoints": wps_i, "edges": [] as Array[String], "goal": world_pt, "face_pos": Vector3.INF, "snapped": false}
	if swim_field != null:
		var sea_wps := swim_field.find_sea_path_world(actor.current_anchor_pos, world_pt)
		if sea_wps.is_empty():
			return {"ok": false}
		var wps_s: Array[Vector3] = []
		for wp_s in sea_wps:
			wps_s.append(wp_s)
		return {"ok": true, "kind": "swim", "waypoints": wps_s, "edges": [] as Array[String], "goal": world_pt, "face_pos": Vector3.INF, "snapped": false}
	if tile_nav == null:
		return {"ok": false}
	var goal_pt := world_pt
	var res := tile_nav.find_path_world(actor.current_anchor_pos, goal_pt, allow_vault_nav, allow_ladder_nav)
	var snapped := false
	if not bool(res.get("ok", false)) and clear_pending:
		var snap_g := tile_nav.resolve_reachable_world_goal(actor.current_anchor_pos, world_pt, allow_vault_nav, allow_ladder_nav, 3.4)
		if bool(snap_g.get("ok", false)):
			goal_pt = snap_g["pos"] as Vector3
			res = tile_nav.find_path_world(actor.current_anchor_pos, goal_pt, allow_vault_nav, allow_ladder_nav)
			if bool(res.get("ok", false)) and bool(snap_g.get("snapped", false)):
				snapped = true
	if not bool(res.get("ok", false)):
		return {"ok": false}
	var wps_t: Array[Vector3] = []
	for wp2 in (res.get("waypoints", []) as Array):
		wps_t.append(wp2 as Vector3)
	if wps_t.is_empty():
		return {"ok": false}
	var edges_t: Array[String] = []
	for ed in (res.get("edges", []) as Array):
		edges_t.append(String(ed))
	return {"ok": true, "kind": "tile", "waypoints": wps_t, "edges": edges_t, "goal": goal_pt, "face_pos": world_pt if snapped else Vector3.INF, "snapped": snapped}


func _install_route(plan: Dictionary, run_fast: bool, p_player_commanded: bool, action_ring: bool, ring_pos: Vector3 = Vector3.ZERO, clear_pending: bool = true) -> void:
	## Installs an ALREADY-COMPUTED route atomically. Only called once a real path exists.
	var kind := String(plan.get("kind", "tile"))
	var face_pos: Vector3 = plan.get("face_pos", Vector3.INF) as Vector3
	if face_pos.is_finite() and clear_pending:
		_pending_face_pos = face_pos
		_has_pending_face = true
	_repath_attempts = 0
	_passing.reset()
	actor.set_meta("isle_nav_prio", nav_prio)
	_nav_waypoints.clear()
	_nav_edges.clear()
	for wp in (plan.get("waypoints", []) as Array):
		_nav_waypoints.append(wp as Vector3)
	for ed2 in (plan.get("edges", []) as Array):
		_nav_edges.append(String(ed2))
	_rebuild_nav_rem_dist()
	if kind == "tile" and terrain_chunks != null and terrain_chunks.tile_map == tile_map:
		terrain_chunks.ensure_route_ground(_nav_waypoints)
	_nav_wp_idx = 0 if kind == "swim" else (1 if _nav_waypoints.size() > 1 else 0)
	if kind == "tile" and _nav_wp_idx < _nav_waypoints.size():
		var first_d := Vector2(_nav_waypoints[_nav_wp_idx].x - actor.current_anchor_pos.x, _nav_waypoints[_nav_wp_idx].z - actor.current_anchor_pos.z)
		if first_d.length_squared() > 0.0004 and motor.current_velocity_xz.dot(first_d.normalized()) < 0.0:
			motor.reset()
	_nav_running = run_fast
	_nav_sneaking = false
	player_commanded_move = p_player_commanded and not _nav_waypoints.is_empty()
	_stuck_timer_s = 0.0
	_wp_best_dist = INF
	_wp_best_idx = -1
	_last_step_pos = actor.current_anchor_pos
	if not _nav_waypoints.is_empty():
		if action_ring and ring_pos != Vector3.ZERO:
			_show_dest_ring(ring_pos, true)
		else:
			_show_dest_ring(_nav_waypoints[_nav_waypoints.size() - 1], action_ring)
	_capture_route(plan.get("goal", Vector3.ZERO) as Vector3)


func _capture_route(world_pt: Vector3) -> void:
	## Records the map this route was pathed against plus its final waypoint.
	route_tile_map = tile_map
	route_map_id = bound_map_id
	route_map_epoch = bound_map_epoch
	if not _nav_waypoints.is_empty():
		route_destination = _nav_waypoints[_nav_waypoints.size() - 1]
	else:
		route_destination = world_pt


func walk_and_interact(stand_pos: Vector3, face_pos: Vector3, action: Dictionary, ring_pos: Vector3 = Vector3.ZERO, reach_m: float = 0.55, p_player_commanded: bool = false, p_source: String = SRC_PLAYER, p_meta: Dictionary = {}) -> bool:
	## RimWorld core verb: walk cleanly to stand_pos, face face_pos, and auto-trigger action on arrival.
	## R2-O: nothing is mutated until a real route (or a real synchronous arrival) exists.
	if not has_valid_actor():
		return false
	var dist_now := Vector2(stand_pos.x - actor.current_anchor_pos.x, stand_pos.z - actor.current_anchor_pos.z).length()
	if dist_now <= reach_m:
		## Synchronous zero-distance arrival: retire the previous execution (`replaced`), install a
		## fresh identity and deliver IMMEDIATELY (the kernel must keep `state == "done"`).
		var stamped0 := action.duplicate(true)
		stamped0["actor_cid"] = char_id
		## R3-11: the previous execution is retired as `replaced` by `_begin_execution` AND the
		## superseded pending action / face target are cleared BEFORE the synchronous delivery, so
		## `get_pending_action()` is empty afterwards (never a stale action from the replaced route).
		stamped0["execution_id"] = _begin_execution(p_source, p_meta, action)
		cancel_click_walk(false)
		_pending_action = {}
		_has_pending_face = false
		_pending_face_pos = Vector3.ZERO
		if actor.is_getting_up():
			# Deliver even a zero-distance follow-up only after both feet are down.
			_nav_waypoints.append(actor.current_anchor_pos)
			_rebuild_nav_rem_dist()
			_nav_wp_idx = 0
			player_commanded_move = p_player_commanded
			_pending_action = stamped0
			_pending_face_pos = face_pos
			_has_pending_face = true
			_capture_route(stand_pos)
			return true
		face_world_point(face_pos)
		var eid0 := active_execution_id
		action_arrived.emit(stamped0)
		_finish_execution_if(eid0, "done", "arrived", stamped0)
		return true
	var plan := _compute_path(stand_pos, false)
	if not bool(plan.get("ok", false)):
		return false
	var stamped := action.duplicate(true)
	stamped["actor_cid"] = char_id
	stamped["execution_id"] = _begin_execution(p_source, p_meta, action)
	_pending_action = stamped
	_pending_face_pos = face_pos
	_has_pending_face = true
	var do_sneak := bool(stamped.get("sneak", false))
	var run_fast := (not do_sneak) and dist_now >= 9.0
	_install_route(plan, run_fast, p_player_commanded, true, ring_pos if ring_pos != Vector3.ZERO else face_pos, false)
	_nav_sneaking = do_sneak
	if String(stamped.get("kind", "")) == "local_work":
		_hide_dest_ring()
	return true


func install_precomputed_route(plan: Dictionary, p_source: String = SRC_PLAYER, p_meta: Dictionary = {}, action: Dictionary = {}, face_pos: Vector3 = Vector3.ZERO, ring_pos: Vector3 = Vector3.ZERO, p_player_commanded: bool = false, run_fast: bool = false) -> int:
	## R3-03: installs an ALREADY-COMPUTED route (a path validated from a future start position,
	## e.g. the cabin porch, BEFORE any body / cabin state changed). Nothing is re-pathed here, so
	## the caller can validate first and only then mutate. Returns the new execution id (0 = not
	## installable, e.g. no valid actor / empty plan).
	if not has_valid_actor():
		return 0
	if not bool(plan.get("ok", false)):
		return 0
	var wps_raw: Array = plan.get("waypoints", []) as Array
	if wps_raw.is_empty():
		return 0
	var has_action := not action.is_empty()
	var stamped: Dictionary = {}
	if has_action:
		stamped = action.duplicate(true)
		stamped["actor_cid"] = char_id
		stamped["execution_id"] = _begin_execution(p_source, p_meta, action)
	else:
		_begin_execution(p_source, p_meta, {})
	var eid := active_execution_id
	_pending_action = stamped
	_pending_face_pos = face_pos
	_has_pending_face = has_action
	_install_route(plan, run_fast, p_player_commanded, has_action, ring_pos if ring_pos != Vector3.ZERO else face_pos, not has_action)
	if has_action and String(stamped.get("kind", "")) == "local_work":
		_hide_dest_ring()
	return eid


func _waypoint_actor_clearance_r(wp: Vector3, other_actors: Array, indoor: bool) -> float:
	if other_actors.is_empty():
		return 0.0
	var max_r := 0.0
	for ov in other_actors:
		var op := Vector3.ZERO
		var seated := false
		if ov is ValleyResidentActor:
			var va := ov as ValleyResidentActor
			if not is_instance_valid(va) or not va.visible:
				continue
			op = va.current_anchor_pos
			seated = va.is_seated_or_seating()
		elif ov is Dictionary:
			var od := ov as Dictionary
			op = od.get("pos", Vector3.ZERO) as Vector3
			seated = bool(od.get("seated", false))
		elif ov is Node3D and is_instance_valid(ov):
			var onode := ov as Node3D
			if not onode.visible:
				continue
			op = onode.global_position
		else:
			continue
		if absf(op.y - wp.y) > IsleMotorScript.ACTOR_SEP_MAX_DY_M:
			continue
		var req_d := (IsleMotorScript.ACTOR_SEP_INDOOR_SEATED_M if seated else IsleMotorScript.ACTOR_SEP_INDOOR_M) if indoor else (IsleMotorScript.ACTOR_SEP_OUTDOOR_SEATED_M if seated else IsleMotorScript.ACTOR_SEP_OUTDOOR_M)
		var dx := wp.x - op.x
		var dz := wp.z - op.z
		var lim := req_d + 0.16
		if dx * dx + dz * dz <= lim * lim:
			max_r = maxf(max_r, req_d)
	return max_r


func _compute_pursuit_steer(cur_pos: Vector3, start_idx: int, lookahead_m: float) -> Dictionary:
	## Continuous Pure-Pursuit carrot along consecutive flat 'walk' segments; halts lookahead at jump/cliff anchors.
	var n := _nav_waypoints.size()
	if start_idx >= n:
		return {"dir": Vector2.ZERO, "rem_m": 0.0}
	var p_cur := Vector2(cur_pos.x, cur_pos.z)
	var first_wp := _nav_waypoints[start_idx]
	var d0 := Vector2(first_wp.x, first_wp.z) - p_cur
	var l0 := d0.length()
	var rem_total := l0 + (_nav_rem_dist[start_idx] if start_idx < _nav_rem_dist.size() else 0.0)
	var cur_edge := _nav_edges[start_idx - 1] if (start_idx - 1 >= 0 and start_idx - 1 < _nav_edges.size()) else "walk"
	var nxt_edge := _nav_edges[start_idx] if (start_idx >= 0 and start_idx < _nav_edges.size()) else "walk"
	if cur_edge != "walk" or nxt_edge != "walk" or start_idx >= n - 1 or l0 >= lookahead_m:
		return {"dir": (d0 / l0) if l0 > 0.0001 else Vector2.ZERO, "rem_m": rem_total}
	var rem_look := lookahead_m - l0
	var carrot := Vector2(first_wp.x, first_wp.z)
	var idx := start_idx
	while idx < n - 1 and rem_look > 0.001:
		var ed := _nav_edges[idx] if (idx >= 0 and idx < _nav_edges.size()) else "walk"
		if ed != "walk" or absf(_nav_waypoints[idx + 1].y - _nav_waypoints[idx].y) > 0.35:
			break
		var a2 := Vector2(_nav_waypoints[idx].x, _nav_waypoints[idx].z)
		var b2 := Vector2(_nav_waypoints[idx + 1].x, _nav_waypoints[idx + 1].z)
		var seg := b2 - a2
		var sl := seg.length()
		if sl <= 0.001:
			idx += 1
			continue
		if rem_look <= sl:
			carrot = a2 + (seg / sl) * rem_look
			break
		carrot = b2
		rem_look -= sl
		idx += 1
	# Obstacle-safe corner guard: never cut across an unwalkable furniture/cliff/water corner.
	var mid_c := (p_cur + carrot) * 0.5
	if interior_walk != null:
		if not bool(interior_walk.call("is_point_walkable", mid_c.x, mid_c.y, 0.24)):
			return {"dir": (d0 / l0) if l0 > 0.0001 else Vector2.ZERO, "rem_m": rem_total}
	elif tile_map != null and swim_field == null:
		var cur_c := IsleTileMapScript.world_to_cell(cur_pos.x, cur_pos.z)
		var mid_cell := IsleTileMapScript.world_to_cell(mid_c.x, mid_c.y)
		if not tile_map.in_bounds(mid_cell.x, mid_cell.y) or not tile_map.get_walkable_land(mid_cell.x, mid_cell.y) or tile_map.is_water_cell(mid_cell.x, mid_cell.y) or tile_map.get_height(mid_cell.x, mid_cell.y) != tile_map.get_height(cur_c.x, cur_c.y):
			return {"dir": (d0 / l0) if l0 > 0.0001 else Vector2.ZERO, "rem_m": rem_total}
	var to_c := carrot - p_cur
	return {"dir": to_c.normalized() if to_c.length_squared() > 0.00001 else (d0 / maxf(l0, 0.0001)), "rem_m": rem_total}


func step(delta: float, other_actors: Array, input_blocked: bool, game_yaw_deg: float) -> Dictionary:
	## Advances this resident by one frame. Returns a small summary of what happened so the
	## host can react to arrival / abort / stage-step-off / acre events without polling.
	var result := {"arrived": false, "aborted": false, "step_off": false, "terminated": ""}
	## A freed / removed actor must NEVER leave a stuck-busy mover, a visible destination ring or
	## a dangling pending action behind.
	if not has_valid_actor():
		if not _nav_waypoints.is_empty() or not _pending_action.is_empty() or _dest_ring_node != null or _cliff_hop_active or _river_vault_active:
			_teardown_route("actor_released")
			result["terminated"] = "actor_released"
		return result
	if tile_map == null:
		if not _nav_waypoints.is_empty() or not _pending_action.is_empty() or _cliff_hop_active or _river_vault_active:
			_teardown_route("no_map")
			result["terminated"] = "no_map"
		return result
	## A live route pathed against another map (main island vs Mystery Tour / Harbor) never runs.
	if route_tile_map != null and route_tile_map != tile_map:
		_teardown_route("map_changed")
		result["terminated"] = "map_changed"
		return result
	delta = minf(maxf(0.0, delta), IsleMotorScript.MAX_STEP_DELTA_S)

	if actor.is_getting_up():
		return result

	# 1c. Active 1-tier parabolic cliff hop animation (up +1 or down -1 tier).
	if _cliff_hop_active:
		_cliff_hop_t += delta
		var u := clampf(_cliff_hop_t / maxf(_cliff_hop_dur, 0.05), 0.0, 1.0)
		var ux := lerpf(u, u * u * (3.0 - 2.0 * u), 0.35)
		var cx := lerpf(_cliff_hop_from.x, _cliff_hop_to.x, ux)
		var cz := lerpf(_cliff_hop_from.z, _cliff_hop_to.z, ux)
		# Quadratic Bezier arc clears the upper cliff lip smoothly without clipping into CliffBody.
		var p0 := _cliff_hop_from.y
		var p2 := _cliff_hop_to.y
		var ctrl_y := maxf(p0, p2) + (1.15 if _cliff_hop_is_up else 0.72)
		var inv_u := 1.0 - u
		var cy := inv_u * inv_u * p0 + 2.0 * inv_u * u * ctrl_y + u * u * p2
		var hop_pos := Vector3(cx, cy, cz)
		var g_below := tile_map.world_surface_y(cx, cz)
		actor.apply_cliff_hop_pose(hop_pos, _cliff_hop_facing, u, _cliff_hop_is_up, g_below)
		if u >= 1.0:
			_cliff_hop_active = false
			actor.apply_driven_motion(_cliff_hop_to, _cliff_hop_facing, 0.0, 0.0)
			_last_step_pos = _cliff_hop_to
			_stuck_timer_s = 0.0
			if _cliff_hop_advances_wp and _nav_wp_idx < _nav_waypoints.size():
				_nav_wp_idx += 1
				if _nav_wp_idx >= _nav_waypoints.size():
					if _deliver_pending_action():
						result["arrived"] = true
			elif _nav_waypoints.is_empty():
				player_commanded_move = false
		if interior_walk == null:
			_update_current_acre(actor.current_anchor_pos)
		return result

	# 1d. Active vaulting-pole river leap animation.
	if _river_vault_active:
		_river_vault_t += delta
		if _river_vault_t >= _river_vault_dur:
			_river_vault_active = false
			actor.apply_driven_motion(_river_vault_to, _river_vault_facing, 0.0, 0.0)
			if actor.has_method("emit_landing_footstep"):
				actor.call("emit_landing_footstep")
			_last_step_pos = _river_vault_to
			_stuck_timer_s = 0.0
			if _river_vault_advances_wp and _nav_wp_idx < _nav_waypoints.size():
				_nav_wp_idx += 1
				if _nav_wp_idx >= _nav_waypoints.size():
					if _deliver_pending_action():
						result["arrived"] = true
			elif _nav_waypoints.is_empty():
				player_commanded_move = false
		if interior_walk == null:
			_update_current_acre(actor.current_anchor_pos)
		return result

	# 2. Avatar locomotion: strictly click-to-walk waypoints (or scripted test input).
	var world_dir := Vector2.ZERO
	var running := false
	var nav_speed_scale := 1.0
	if not input_blocked and _forced_input_xz.length_squared() > 0.001:
		var keep_cmd := player_commanded_move
		cancel_click_walk(true)
		player_commanded_move = keep_cmd
		var yaw_rad := deg_to_rad(game_yaw_deg)
		var n := _forced_input_xz.normalized()
		var r_v := Vector2(cos(yaw_rad), -sin(yaw_rad))
		var f_v := Vector2(sin(yaw_rad), cos(yaw_rad))
		world_dir = (r_v * n.x + f_v * n.y).normalized()
		running = _forced_running
	elif not _nav_waypoints.is_empty():
		# A teammate can reach a drop from alongside the leader, including
		# before the final waypoint when the leader occupies the path.
		if _pending_action.get("kind", "") == "team_pickup" and _has_pending_face:
			if actor.current_anchor_pos.distance_to(_pending_face_pos) <= 2.65 and absf(actor.current_anchor_pos.y - _pending_face_pos.y) < 0.5:
				result["arrived"] = _deliver_pending_action()
				return result
		while _nav_wp_idx < _nav_waypoints.size():
			var wp := _nav_waypoints[_nav_wp_idx]
			var to_xz := Vector2(wp.x - actor.current_anchor_pos.x, wp.z - actor.current_anchor_pos.z)
			var dist_wp_now := to_xz.length()
			var is_last_wp := (_nav_wp_idx >= _nav_waypoints.size() - 1)
			var cur_edge_tag := _nav_edges[_nav_wp_idx - 1] if (_nav_wp_idx - 1 >= 0 and _nav_wp_idx - 1 < _nav_edges.size()) else "walk"
			var nxt_edge_tag := _nav_edges[_nav_wp_idx] if (_nav_wp_idx >= 0 and _nav_wp_idx < _nav_edges.size()) else "walk"
			var reach_wp := 0.22
			if not is_last_wp and cur_edge_tag == "walk" and nxt_edge_tag == "walk" and absf(wp.y - actor.current_anchor_pos.y) < 0.30:
				if interior_walk != null:
					reach_wp = 0.20
				elif tile_map != null and _nav_wp_idx + 1 < _nav_waypoints.size():
					var nxt_wp_v := _nav_waypoints[_nav_wp_idx + 1]
					var mid_nx := (actor.current_anchor_pos.x + nxt_wp_v.x) * 0.5
					var mid_nz := (actor.current_anchor_pos.z + nxt_wp_v.z) * 0.5
					var mc_n := IsleTileMapScript.world_to_cell(mid_nx, mid_nz)
					var cc_n := IsleTileMapScript.world_to_cell(actor.current_anchor_pos.x, actor.current_anchor_pos.z)
					if tile_map.in_bounds(mc_n.x, mc_n.y) and tile_map.get_walkable_land(mc_n.x, mc_n.y) and not tile_map.is_water_cell(mc_n.x, mc_n.y) and tile_map.get_height(mc_n.x, mc_n.y) == tile_map.get_height(cc_n.x, cc_n.y):
						reach_wp = 0.32
			if not other_actors.is_empty():
				var occ_r := _waypoint_actor_clearance_r(wp, other_actors, interior_walk != null)
				if occ_r > 0.0:
					if is_last_wp:
						reach_wp = maxf(reach_wp, occ_r + 0.24)
					elif cur_edge_tag == "walk" and nxt_edge_tag == "walk":
						reach_wp = maxf(reach_wp, occ_r + 0.72)
			if dist_wp_now <= reach_wp:
				_nav_wp_idx += 1
			else:
				if interior_walk == null and swim_field == null:
					var edge_tag := cur_edge_tag
					if edge_tag == "vault":
						if dist_wp_now <= 11.0:
							start_river_vault(actor.current_anchor_pos, wp, true)
							return result
					var cur_c_wp := IsleTileMapScript.world_to_cell(actor.current_anchor_pos.x, actor.current_anchor_pos.z)
					var next_c_wp := IsleTileMapScript.world_to_cell(wp.x, wp.z)
					var edge_is_cliff := (edge_tag == "ladder")
					var h_cur_wp := tile_map.get_height(cur_c_wp.x, cur_c_wp.y)
					var h_nxt_wp := tile_map.get_height(next_c_wp.x, next_c_wp.y)
					var is_true_cliff := (h_cur_wp >= 1 and h_nxt_wp >= 1 and absi(h_nxt_wp - h_cur_wp) == 1)
					if allow_ladder_nav and (edge_is_cliff or is_true_cliff) and dist_wp_now <= 1.54 and _can_cliff_hop_between(cur_c_wp, next_c_wp):
						_start_cliff_hop(actor.current_anchor_pos, wp, true)
						return result
				if swim_field != null:
					world_dir = to_xz.normalized()
					running = _nav_running
				else:
					var look_r := 0.42 if interior_walk != null else (0.88 if _nav_running else 0.64)
					var pur := _compute_pursuit_steer(actor.current_anchor_pos, _nav_wp_idx, look_r)
					world_dir = pur["dir"] as Vector2
					var rem_m := float(pur["rem_m"])
					running = _nav_running and rem_m > 0.95
					var slow_r := 0.54 if interior_walk != null else 0.82
					if rem_m < slow_r:
						nav_speed_scale = clampf(sqrt(maxf(rem_m, 0.0) / slow_r), 0.28, 1.0)
					if not other_actors.is_empty():
						var hero_prio := int(actor.get_meta("isle_nav_prio", 30))
						var pass_res := _passing.guide_isle_driven(actor, other_actors, tile_map, interior_walk, world_dir, rem_m, hero_prio, delta)
						world_dir = pass_res["dir"] as Vector2
						nav_speed_scale *= float(pass_res.get("speed_scale", 1.0))
						if bool(pass_res.get("yielding", false)):
							_stuck_timer_s = 0.0
							var h_gz: ValleyResidentActor = pass_res.get("gaze_actor") as ValleyResidentActor
							if h_gz != null and is_instance_valid(h_gz):
								actor.look_at_curiosity(h_gz.current_anchor_pos + Vector3(0.0, 0.95, 0.0), 1.2, true)
				break
		if _nav_wp_idx >= _nav_waypoints.size():
			if _deliver_pending_action():
				result["arrived"] = true

	# Arrival can take a seat synchronously. An idle motor step would undo it.
	if actor.is_seated_or_seating() or actor.is_getting_up():
		motor.reset()
		return result
	# Standing upright on the Harbor Group Photo Stage ("stage:*"): preserve exact riser elevation
	# while idle, and cleanly step off onto walkable ground if direct movement is commanded.
	if actor.occupied_socket_uid.begins_with("stage:"):
		if world_dir.length_squared() > 0.001:
			result["step_off"] = true
			stage_step_off_requested.emit()
		else:
			motor.reset()
			return result
	if actor.has_method("set_locomotion_sneak"):
		actor.call("set_locomotion_sneak", _nav_sneaking)
	var step_dt := delta * (0.52 if _nav_sneaking else 1.0)
	if interior_walk != null:
		var im_res := motor.step_interior(actor, interior_walk, world_dir, running and not _nav_sneaking, step_dt, other_actors, nav_speed_scale)
		if world_dir.length_squared() <= 0.001 and float(im_res.get("moved_m", 0.0)) <= 0.0001 and not other_actors.is_empty():
			motor.resolve_overlap_indoors(actor, interior_walk, other_actors, delta)
	elif swim_field != null and swim_motor != null and swim_state != null:
		swim_motor.step_swim(actor, swim_field, swim_state, world_dir, running and not _nav_sneaking, step_dt)
	else:
		var m_res := motor.step(actor, tile_map, world_dir, running and not _nav_sneaking, step_dt, other_actors, nav_speed_scale)
		if world_dir.length_squared() <= 0.001 and float(m_res.get("moved_m", 0.0)) <= 0.0001 and not other_actors.is_empty():
			motor.resolve_overlap_outdoors(actor, tile_map, other_actors, delta)
		# Direct input pushing straight into a +/-1 cliff edge also hops cleanly up or down 1 tier.
		if allow_ladder_nav and world_dir.length_squared() > 0.01 and float(m_res.get("moved_m", 0.0)) < 0.004:
			var cur_c_m := IsleTileMapScript.world_to_cell(actor.current_anchor_pos.x, actor.current_anchor_pos.z)
			var card_step := Vector2i(1 if world_dir.x >= 0.0 else -1, 0) if absf(world_dir.x) >= absf(world_dir.y) else Vector2i(0, 1 if world_dir.y >= 0.0 else -1)
			var adj_c_m := cur_c_m + card_step
			if _can_cliff_hop_between(cur_c_m, adj_c_m):
				var dst_w_m := tile_map.cell_center_world(adj_c_m.x, adj_c_m.y)
				var is_wp_match := (not _nav_waypoints.is_empty() and _nav_wp_idx < _nav_waypoints.size() and IsleTileMapScript.world_to_cell(_nav_waypoints[_nav_wp_idx].x, _nav_waypoints[_nav_wp_idx].z) == adj_c_m)
				_start_cliff_hop(actor.current_anchor_pos, _nav_waypoints[_nav_wp_idx] if is_wp_match else dst_w_m, is_wp_match)
				return result

	# Stuck-path safeguard: detect both standstill AND orbiting around an obstacle without closing on waypoint.
	if not _nav_waypoints.is_empty() and _nav_wp_idx < _nav_waypoints.size():
		if swim_state != null and swim_state.is_input_locked():
			_stuck_timer_s = 0.0
			_last_step_pos = actor.current_anchor_pos
		else:
			var progress := Vector2(actor.current_anchor_pos.x - _last_step_pos.x, actor.current_anchor_pos.z - _last_step_pos.z).length()
			var cur_wp_v := _nav_waypoints[_nav_wp_idx]
			var cur_wp_d := Vector2(cur_wp_v.x - actor.current_anchor_pos.x, cur_wp_v.z - actor.current_anchor_pos.z).length()
			if _wp_best_idx != _nav_wp_idx:
				_wp_best_idx = _nav_wp_idx
				_wp_best_dist = cur_wp_d
			var closing := (cur_wp_d < _wp_best_dist - 0.03)
			if closing:
				_wp_best_dist = cur_wp_d
			var dt_stuck := minf(delta, 0.10)
			var expected_min_mps := 0.45 if (_nav_sneaking or swim_field != null) else 0.75
			var min_prog := expected_min_mps * dt_stuck * clampf(nav_speed_scale, 0.28, 1.0)
			if progress < min_prog or not closing:
				_stuck_timer_s += dt_stuck if (progress < min_prog) else (dt_stuck * 0.45)
				if _stuck_timer_s >= 0.24 and _repath_attempts < 2 and interior_walk == null and swim_field == null and tile_nav != null and world_dir.length_squared() > 0.01:
					_repath_attempts += 1
					var probe_p := actor.current_anchor_pos + Vector3(world_dir.x * 0.72, 0.0, world_dir.y * 0.72)
					var blk_c := IsleTileMapScript.world_to_cell(probe_p.x, probe_p.z)
					tile_nav.mark_temp_cell_penalty(blk_c.x, blk_c.y, 2.9, 5000)
					var final_goal := _nav_waypoints[_nav_waypoints.size() - 1]
					var retry_r := tile_nav.find_path_world(actor.current_anchor_pos, final_goal, allow_vault_nav, allow_ladder_nav)
					if bool(retry_r.get("ok", false)):
						_nav_waypoints.clear()
						_nav_edges.clear()
						for rwp in (retry_r.get("waypoints", []) as Array):
							_nav_waypoints.append(rwp as Vector3)
						for red in (retry_r.get("edges", []) as Array):
							_nav_edges.append(String(red))
						_rebuild_nav_rem_dist()
						_nav_wp_idx = 1 if _nav_waypoints.size() > 1 else 0
						_stuck_timer_s = 0.0
						_wp_best_idx = -1
						_wp_best_dist = INF
				var stuck_limit := 1.28 if String(_pending_action.get("kind", "")) == "local_work" else 0.72
				if _stuck_timer_s >= stuck_limit:
					if _handle_stuck_abort():
						result["aborted"] = true
			else:
				_stuck_timer_s = 0.0
			_last_step_pos = actor.current_anchor_pos

	# Animate subtle 3D destination ring pulse.
	if _dest_ring_node != null and is_instance_valid(_dest_ring_node) and _dest_ring_node.visible:
		_dest_ring_pulse += delta * 4.5
		var s := 1.0 + sin(_dest_ring_pulse) * 0.12
		_dest_ring_node.scale = Vector3(s, 1.0, s)

	if interior_walk == null:
		_update_current_acre(actor.current_anchor_pos)
	return result


func _deliver_pending_action() -> bool:
	## Delivers the pending action (if any) and ALWAYS closes the live execution exactly once
	## with the terminal `done` event - including a BARE WALK with an empty pending action
	## (R2-O #1: a plain walk must never leave `active_execution_id` / `walk_state == "running"`).
	var done_act := _pending_action
	var had_action := not done_act.is_empty()
	var eid := active_execution_id
	_pending_action = {}
	var do_face := _has_pending_face
	var fp := _pending_face_pos
	_has_pending_face = false
	cancel_click_walk(false)
	if do_face:
		face_world_point(fp)
	if had_action:
		action_arrived.emit(done_act)
	## Re-entrant guard: an arrival handler may synchronously start a NEW execution.
	_finish_execution_if(eid, "done", "arrived" if had_action else "arrived_bare_walk", done_act)
	return had_action


func _handle_stuck_abort() -> bool:
	var stuck_act := _pending_action
	var had_action := not stuck_act.is_empty()
	var eid := active_execution_id
	_pending_action = {}
	var do_face_s := _has_pending_face
	var fp_s := _pending_face_pos
	_has_pending_face = false
	var last_wp := _nav_waypoints[_nav_waypoints.size() - 1] if not _nav_waypoints.is_empty() else actor.current_anchor_pos
	cancel_click_walk(false)
	if not had_action:
		## A bare walk that got stuck still owns an execution: close it as `aborted`.
		_finish_execution_if(eid, "aborted", "blocked", {})
		return false
	var dist_wp := Vector2(last_wp.x - actor.current_anchor_pos.x, last_wp.z - actor.current_anchor_pos.z).length()
	var dist_face := Vector2(fp_s.x - actor.current_anchor_pos.x, fp_s.z - actor.current_anchor_pos.z).length() if do_face_s else dist_wp
	var ak_s := String(stuck_act.get("kind", ""))
	var is_talk_s := ak_s in ["partner_chat", "npc", "manager_services", "gift_villager", "seasonal_villager", "partner_cabin_site", "cafe_cameo_chat", "recruit_villager"]
	var close_reach := 2.45 if (is_talk_s or ak_s in ["diy_workbench", "nook_stop", "shop", "cabin_enter", "cabin_sell", "cabin_catalog", "cabin_ledger", "home_hub", "mailbox", "place_partner_cabin_plaza", "airport_counter"]) else 1.75
	var rel_s := Vector2(actor.current_anchor_pos.x - fp_s.x, actor.current_anchor_pos.z - fp_s.z) if do_face_s else Vector2.ZERO
	var behind_cnt_s: bool = interior_walk != null and do_face_s and fp_s.z < -0.35 and ak_s in ["partner_chat", "manager_services", "gift_villager"]
	var framing_ok_s: bool = dist_wp <= 0.65 or behind_cnt_s or absf(rel_s.x) >= 1.15 or (absf(rel_s.y) >= 2.25 and absf(rel_s.x) >= 0.85)
	var sep_ok_s: bool = (not is_talk_s) or ((dist_face >= 1.00 or dist_wp <= 0.65) and framing_ok_s)
	if sep_ok_s and (dist_wp <= close_reach or dist_face <= close_reach):
		if do_face_s:
			face_world_point(fp_s)
		action_arrived.emit(stuck_act)
		_finish_execution_if(eid, "done", "arrived_close_enough", stuck_act)
	else:
		action_aborted.emit(stuck_act, "blocked")
		_finish_execution_if(eid, "aborted", "blocked", stuck_act)
	return true


func refresh_current_acre(world_pos: Vector3) -> void:
	_update_current_acre(world_pos)


func _update_current_acre(world_pos: Vector3) -> void:
	var c := IsleTileMapScript.world_to_cell(world_pos.x, world_pos.z)
	var a := IsleTileMapScript.cell_to_acre(c.x, c.y)
	if a != current_acre:
		current_acre = a
		acre_changed.emit(a)
		## `player_moved_acre` is the HERO's world streaming / ecology trigger. A partner crossing an
		## acre boundary must never fire it, or the world would re-centre around the wrong resident.
		if event_bus != null and char_id == HERO_CID:
			event_bus.player_moved_acre.emit(a)
