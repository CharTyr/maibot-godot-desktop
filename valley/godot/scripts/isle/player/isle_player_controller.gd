extends Node
class_name IslePlayerController
## RimWorld-Style Direct Click-to-Move, Click-to-Interact & Free-Camera Input Controller (process_priority = -10).
## - WASD / Arrow keys / Middle-Mouse drag PAN THE FREE CAMERA (never steer the avatar directly!)
## - Left-Click world ground -> exact A* pathfinding via screen_to_sub_vp raycast + 3D destination ring -> stops cleanly!
## - Left-Click any world object/NPC/tree/rock/water/door/furniture -> auto-paths to adjacent tile & executes action!
## - Right-Click quick click (<280ms, <6px) -> opens RimWorld floating action menu; Right-Drag (>6px) -> ±18° oblique peek!

const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleTileNavScript = preload("res://scripts/isle/world/isle_tile_nav.gd")
const IsleTerrainChunksScript = preload("res://scripts/isle/world/isle_terrain_chunks.gd")
const IsleCameraRigScript = preload("res://scripts/isle/player/isle_camera_rig.gd")
const IsleEventBusScript = preload("res://scripts/isle/core/isle_event_bus.gd")
const IsleMotorScript = preload("res://scripts/isle/player/isle_motor.gd")
const IsleSeaFieldScript = preload("res://scripts/isle/world/isle_sea_field.gd")
const IsleSwimMotorScript = preload("res://scripts/isle/player/isle_swim_motor.gd")
const IsleSwimStateScript = preload("res://scripts/isle/player/isle_swim_state.gd")

signal interact_requested(target_cell: Vector2i, facing_xz: Vector2)
signal world_brush_released()
signal world_left_clicked(screen_pos: Vector2, hit: Dictionary)
signal world_right_clicked(screen_pos: Vector2, hit: Dictionary)
signal world_hovered(screen_pos: Vector2, hit: Dictionary)
signal pending_action_arrived(action: Dictionary)
signal stage_step_off_requested()
signal pending_action_aborted(action: Dictionary, reason: String)
signal rod_charge_started(screen_pos: Vector2, hit: Dictionary)
signal rod_charge_updated(screen_pos: Vector2, hit: Dictionary, delta: float)
signal rod_charge_released(screen_pos: Vector2, hit: Dictionary)
signal rod_charge_cancelled()

const RMB_DRAG_THRESHOLD_PX: float = 6.0
const RMB_CLICK_MAX_MS: int = 280
const ROD_HOLD_START_MS: int = 175

var game: Node = null
var actor: ValleyResidentActor = null
var tile_map: IsleTileMapScript = null
var tile_nav: IsleTileNavScript = null
var terrain_chunks: IsleTerrainChunksScript = null
var camera_rig: IsleCameraRigScript = null
var event_bus: IsleEventBusScript = null
var motor: IsleMotorScript = IsleMotorScript.new()
var actor_obstacles_getter: Callable = Callable()

var input_blocked: bool = false
var camera_framing_only: bool = false # True during Camera Studio so WASD/Q/E/RMB/Wheel compose shots freely!
var current_acre: Vector2i = Vector2i(-1, -1)
var allow_vault_nav: bool = false
var allow_ladder_nav: bool = true # Players can freely hop up/down 1 cliff tier!
var interior_walk: Variant = null # Non-null IsleInteriorWalk when inside any 3D interior!
var swim_field: IsleSeaFieldScript = null # Non-null ONLY while actively swimming (mutually exclusive w/ interior_walk!)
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
var _passing := preload("res://scripts/resident_passing.gd").new()
var _forced_input_xz: Vector2 = Vector2.ZERO
var _forced_running: bool = false

# Smooth parabolic 1-tier cliff hop state (up +1 or down -1 tier!)
var _cliff_hop_active: bool = false
var _cliff_hop_t: float = 0.0
var _cliff_hop_dur: float = 0.28
var _cliff_hop_from: Vector3 = Vector3.ZERO
var _cliff_hop_to: Vector3 = Vector3.ZERO
var _cliff_hop_is_up: bool = true
var _cliff_hop_facing: Vector2 = Vector2(0.0, 1.0)
var _cliff_hop_advances_wp: bool = false

# Smooth vaulting-pole leap across rivers/ponds (mirrors vault_river tool motion!)
var _river_vault_active: bool = false
var _river_vault_t: float = 0.0
var _river_vault_dur: float = 0.56
var _river_vault_to: Vector3 = Vector3.ZERO
var _river_vault_facing: Vector2 = Vector2(0.0, 1.0)
var _river_vault_advances_wp: bool = false

# RimWorld Walk-Then-Interact pending action queue
var _pending_action: Dictionary = {}
var _pending_face_pos: Vector3 = Vector3.ZERO
var _has_pending_face: bool = false

# RMB quick-click vs oblique-peek drag disambiguation
var _rmb_pressed: bool = false
var _rmb_down_pos: Vector2 = Vector2.ZERO
var _rmb_down_ms: int = 0
var _rmb_is_dragging: bool = false
var _hover_mouse_pos: Vector2 = Vector2.ZERO
var _has_hover_mouse_pos: bool = false
var _hover_dirty: bool = false
var _mouse_inside_window := true
var _window_focused := true
var _placing_building := false
var _building_press_cell := Vector2i(-1, -1)

# Hold-to-charge fishing rod state (water press starts immediately; land hold >=175ms charges; short tap still walks/interacts!)
var rod_hold_enabled: bool = false
var _rod_charge_active: bool = false
var _rod_key_charging: bool = false
var _lmb_hold_pending: bool = false
var _lmb_down_pos: Vector2 = Vector2.ZERO
var _lmb_down_ms: int = 0
var _lmb_down_hit: Dictionary = {}
var _last_lmb_press_ms: int = -99999
var _last_lmb_press_pos: Vector2 = Vector2(-9999.0, -9999.0)
var _hover_last_cam_pos: Vector3 = Vector3(99999.0, 0.0, 0.0)
var _hover_last_cam_yaw: float = -999.0
var _hover_last_cam_step: int = -1
var _touch_points: Dictionary = {}
var _touch_pan_active: bool = false
var _touch_multi_gesture: bool = false
var _touch_down_pos: Vector2 = Vector2.ZERO
var _touch_pinch_dist: float = 0.0
var _suppress_touch_click_until_ms: int = 0


func _has_text_input_focus() -> bool:
	var vp := get_viewport()
	if vp != null:
		var fc := vp.gui_get_focus_owner()
		if fc is LineEdit or fc is TextEdit:
			return true
	var ik: Variant = game.get("isle_kernel") if game != null else null
	if ik == null:
		ik = get_parent()
	var uir: Variant = ik.get("ui_root") if ik != null else null
	if uir != null:
		if uir.has_method("is_harbor_chat_focused") and bool(uir.call("is_harbor_chat_focused")):
			return true
		if uir.has_method("get_ui_viewport"):
			var uvp: Viewport = uir.call("get_ui_viewport") as Viewport
			if uvp != null:
				var ufc := uvp.gui_get_focus_owner()
				if ufc is LineEdit or ufc is TextEdit:
					return true
	return false


func _mark_input_handled() -> void:
	var vp := get_viewport()
	if vp != null:
		vp.set_input_as_handled()

# Subtle 3D ground destination ring showing where Clover is walking
var _dest_ring_node: MeshInstance3D = null
var _dest_ring_pulse: float = 0.0


func _is_any_ui_modal_open() -> bool:
	if game == null:
		return false
	var ik: Variant = game.get("isle_kernel")
	var uir: Variant = ik.get("ui_root") if ik != null else null
	if uir != null and uir.has_method("is_any_modal_open"):
		return bool(uir.call("is_any_modal_open"))
	return false


func _ready() -> void:
	process_priority = -10
	get_viewport().size_changed.connect(_cancel_building_pointer)
	get_window().dpi_changed.connect(_cancel_building_pointer)


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_WM_MOUSE_EXIT:
			_mouse_inside_window = false
			_cancel_building_pointer()
		NOTIFICATION_WM_MOUSE_ENTER:
			_mouse_inside_window = true
		NOTIFICATION_WM_WINDOW_FOCUS_OUT, NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED:
			_window_focused = false
			_cancel_building_pointer()
		NOTIFICATION_WM_WINDOW_FOCUS_IN, NOTIFICATION_APPLICATION_FOCUS_IN, NOTIFICATION_APPLICATION_RESUMED:
			_window_focused = true


func _exit_tree() -> void:
	if _dest_ring_node != null and is_instance_valid(_dest_ring_node):
		_dest_ring_node.queue_free()
	_dest_ring_node = null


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


func setup(p_game: Node, p_actor: ValleyResidentActor, p_map: IsleTileMapScript, p_nav: IsleTileNavScript, p_chunks: IsleTerrainChunksScript, p_cam: IsleCameraRigScript, p_bus: IsleEventBusScript) -> void:
	game = p_game
	actor = p_actor
	tile_map = p_map
	tile_nav = p_nav
	terrain_chunks = p_chunks
	camera_rig = p_cam
	event_bus = p_bus
	if actor != null:
		actor.begin_driven_control()
		_update_current_acre(actor.current_anchor_pos)
		_ensure_dest_ring()


func _ensure_dest_ring() -> void:
	if _dest_ring_node != null and is_instance_valid(_dest_ring_node):
		return
	if actor == null or actor.get_parent() == null:
		return
	var ring := MeshInstance3D.new()
	ring.name = "IsleClickDestRing"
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
	actor.get_parent().add_child(ring)
	_dest_ring_node = ring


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
	if actor == null:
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
	if actor == null or actor.is_seated_or_seating() or actor.is_getting_up():
		return
	var d := Vector2(world_pt.x - actor.current_anchor_pos.x, world_pt.z - actor.current_anchor_pos.z)
	if d.length_squared() > 0.0025:
		motor.facing_xz = d.normalized()
		actor.apply_driven_motion(actor.current_anchor_pos, motor.facing_xz, 0.0, 0.0)


func cancel_click_walk(clear_pending: bool = true) -> void:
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
	if actor != null:
		actor.set_meta("isle_nav_prio", 10)
	if _cliff_hop_active:
		_cliff_hop_advances_wp = false
	if _river_vault_active:
		_river_vault_advances_wp = false
	if clear_pending:
		_pending_action.clear()
		_has_pending_face = false
	_hide_dest_ring()


func is_moving() -> bool:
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
	# Beach (0) <-> L1 grass (1) is a smooth walkable slope; real cliffs are strictly L1<->L2 and L2<->L3!
	if h0 < 1 or h1 < 1 or absi(h1 - h0) != 1:
		return false
	# Respect ramp cheek walls and let ramps themselves walk smoothly without hopping
	if not tile_map.ramps.is_empty():
		var r0 := tile_map.get_ramp_at(from_c.x, from_c.y)
		var r1 := tile_map.get_ramp_at(to_c.x, to_c.y)
		if not r0.is_empty() or not r1.is_empty():
			return false
	# Ensure destination cell center is not blocked by a solid building/prop collider (unified ACTOR_RADIUS_M = 0.40!)
	if actor != null and actor.is_inside_tree():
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
	ValleyPocketUiTheme.play_sfx("select", self)


func start_river_vault(from_pos: Vector3, to_pos: Vector3, advances_wp: bool = false, p_player_commanded: bool = false) -> void:
	if actor == null:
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
	ValleyPocketUiTheme.play_sfx("confirm", self)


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
	## Enforces Opus §2 invariant: `interior_walk` and `swim_field` can NEVER be non-null simultaneously!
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


func walk_to_world_point(world_pt: Vector3, run_fast: bool = false, clear_pending: bool = true, p_player_commanded: bool = false) -> bool:
	if actor == null:
		return false
	if clear_pending:
		_pending_action.clear()
		_has_pending_face = false
	if interior_walk != null:
		var res_i: Dictionary = interior_walk.call("find_path_world", actor.current_anchor_pos, world_pt) as Dictionary
		if not bool(res_i.get("ok", false)):
			return false
		_repath_attempts = 0
		_passing.reset()
		actor.set_meta("isle_nav_prio", 12 if String(_pending_action.get("kind", "")) == "local_work" else 30)
		_nav_waypoints.clear()
		_nav_edges.clear()
		for wp in (res_i.get("waypoints", []) as Array):
			_nav_waypoints.append(wp as Vector3)
		_rebuild_nav_rem_dist()
		_nav_wp_idx = 1 if _nav_waypoints.size() > 1 else 0
		_nav_running = run_fast
		player_commanded_move = p_player_commanded and not _nav_waypoints.is_empty()
		_stuck_timer_s = 0.0
		_wp_best_dist = INF
		_wp_best_idx = -1
		_last_step_pos = actor.current_anchor_pos
		if not _nav_waypoints.is_empty():
			_show_dest_ring(_nav_waypoints[_nav_waypoints.size() - 1], not clear_pending)
		return not _nav_waypoints.is_empty()
	if swim_field != null:
		var sea_wps := swim_field.find_sea_path_world(actor.current_anchor_pos, world_pt)
		if sea_wps.is_empty():
			return false
		_nav_waypoints.clear()
		for wp_s in sea_wps:
			_nav_waypoints.append(wp_s)
		_rebuild_nav_rem_dist()
		_nav_wp_idx = 0
		_nav_running = run_fast
		player_commanded_move = p_player_commanded
		_stuck_timer_s = 0.0
		_wp_best_dist = INF
		_wp_best_idx = -1
		_last_step_pos = actor.current_anchor_pos
		if not _nav_waypoints.is_empty():
			_show_dest_ring(_nav_waypoints[_nav_waypoints.size() - 1], not clear_pending)
		return true
	if tile_nav == null:
		return false
	var goal_pt := world_pt
	var res := tile_nav.find_path_world(actor.current_anchor_pos, goal_pt, allow_vault_nav, allow_ladder_nav)
	if not bool(res.get("ok", false)) and clear_pending:
		var snap_g := tile_nav.resolve_reachable_world_goal(actor.current_anchor_pos, world_pt, allow_vault_nav, allow_ladder_nav, 3.4)
		if bool(snap_g.get("ok", false)):
			goal_pt = snap_g["pos"] as Vector3
			res = tile_nav.find_path_world(actor.current_anchor_pos, goal_pt, allow_vault_nav, allow_ladder_nav)
			if bool(res.get("ok", false)) and bool(snap_g.get("snapped", false)):
				_pending_face_pos = world_pt
				_has_pending_face = true
	if not bool(res.get("ok", false)):
		return false
	_repath_attempts = 0
	_passing.reset()
	actor.set_meta("isle_nav_prio", 12 if String(_pending_action.get("kind", "")) == "local_work" else 30)
	_nav_waypoints.clear()
	_nav_edges.clear()
	for wp in (res.get("waypoints", []) as Array):
		_nav_waypoints.append(wp as Vector3)
	for ed in (res.get("edges", []) as Array):
		_nav_edges.append(String(ed))
	_rebuild_nav_rem_dist()
	if terrain_chunks != null and terrain_chunks.tile_map == tile_map:
		terrain_chunks.ensure_route_ground(_nav_waypoints)
	_nav_wp_idx = 1 if _nav_waypoints.size() > 1 else 0
	if _nav_wp_idx < _nav_waypoints.size():
		var first_d := Vector2(_nav_waypoints[_nav_wp_idx].x - actor.current_anchor_pos.x, _nav_waypoints[_nav_wp_idx].z - actor.current_anchor_pos.z)
		if first_d.length_squared() > 0.0004 and motor.current_velocity_xz.dot(first_d.normalized()) < 0.0:
			motor.reset()
	_nav_running = run_fast
	player_commanded_move = p_player_commanded and not _nav_waypoints.is_empty()
	_stuck_timer_s = 0.0
	_wp_best_dist = INF
	_wp_best_idx = -1
	_last_step_pos = actor.current_anchor_pos
	if not _nav_waypoints.is_empty():
		_show_dest_ring(_nav_waypoints[_nav_waypoints.size() - 1], not clear_pending)
	return not _nav_waypoints.is_empty()


func walk_and_interact(stand_pos: Vector3, face_pos: Vector3, action: Dictionary, ring_pos: Vector3 = Vector3.ZERO, reach_m: float = 0.55, p_player_commanded: bool = false) -> bool:
	## RimWorld core verb: walk Clover cleanly to stand_pos, face face_pos, and auto-trigger action on arrival!
	if actor == null:
		return false
	var dist_now := Vector2(stand_pos.x - actor.current_anchor_pos.x, stand_pos.z - actor.current_anchor_pos.z).length()
	if dist_now <= reach_m:
		cancel_click_walk(true)
		if actor.is_getting_up():
			# Deliver even a zero-distance follow-up only after both feet are down.
			_nav_waypoints.append(actor.current_anchor_pos)
			_rebuild_nav_rem_dist()
			player_commanded_move = p_player_commanded
			_pending_action = action.duplicate(true)
			_pending_face_pos = face_pos
			_has_pending_face = true
			return true
		face_world_point(face_pos)
		pending_action_arrived.emit(action)
		return true
	_pending_action = action.duplicate(true)
	_pending_face_pos = face_pos
	_has_pending_face = true
	var do_sneak := bool(action.get("sneak", false))
	var run_fast := (not do_sneak) and dist_now >= 9.0
	var ok := walk_to_world_point(stand_pos, run_fast, false, p_player_commanded)
	if not ok:
		_pending_action.clear()
		_has_pending_face = false
		return false
	_nav_sneaking = do_sneak
	if String(action.get("kind", "")) == "local_work":
		_hide_dest_ring()
	else:
		_show_dest_ring(ring_pos if ring_pos != Vector3.ZERO else face_pos, true)
	return true


func set_building_placement(active: bool) -> void:
	_placing_building = active
	clear_hover_tracking()
	_reset_pointer_gestures()
	if active:
		cancel_rod_charge(true)


func disarm_building_press() -> void:
	_building_press_cell = Vector2i(-1, -1)


func _reset_pointer_gestures() -> void:
	disarm_building_press()
	_rmb_pressed = false
	_rmb_is_dragging = false
	_touch_points.clear()
	_touch_pan_active = false
	_touch_multi_gesture = false
	if camera_rig != null:
		if camera_rig.is_mouse_panning:
			camera_rig.end_mouse_pan()
		if camera_rig.is_mouse_peeking:
			camera_rig.end_mouse_peek(false)


func _cancel_building_pointer() -> void:
	if _placing_building:
		_reset_pointer_gestures()
		clear_hover_tracking()
		world_hovered.emit(Vector2.ZERO, {"ok": false})


func _building_view_rect() -> Rect2:
	if game == null or not _window_focused:
		return Rect2()
	# Events and the world display use logical window pixels. The pixel camera
	# sees extra texels for subpixel scrolling that never appear on screen.
	var display := game.get("upscaler_rect") as Control
	if display == null or not display.is_visible_in_tree():
		return Rect2()
	var logical: Vector2 = game.call("_get_active_window_size")
	return Rect2(Vector2.ZERO, logical).intersection(display.get_global_rect())


func building_pointer_inside(pos: Vector2, touch: bool = false) -> bool:
	return (touch or _mouse_inside_window) and _building_view_rect().has_point(pos)


func building_site_visible(footprint: Rect2i) -> bool:
	var view := _building_view_rect()
	if not view.has_area() or not footprint.has_area():
		return false
	var cam := game.get("pixel_cam") as Camera3D
	var start := footprint.position
	var first := tile_map.cell_center_world(start.x, start.y)
	var origin := first - Vector3(0.5, 0, 0.5) * IsleTileMapScript.TILE_SIZE_M
	for dx in [0, footprint.size.x]:
		for dz in [0, footprint.size.y]:
			var corner := origin + Vector3(dx, 0, dz) * IsleTileMapScript.TILE_SIZE_M
			if not cam.is_position_in_frustum(corner) or not view.has_point(game.call("sub_vp_to_screen", cam.unproject_position(corner))):
				return false
	return true


func _building_pick(pos: Vector2, pressed: bool, touch: bool = false) -> void:
	# A click belongs to one plot. Recast on release because the camera can move
	# between events, even if the cursor hasn't moved.
	var down := _building_press_cell
	disarm_building_press()
	var hit := raycast_terrain_from_screen(pos)
	hit["touch"] = touch
	if not touch:
		_hover_mouse_pos = pos
		_has_hover_mouse_pos = true
		_hover_dirty = false
	if hit.ok:
		if pressed:
			_building_press_cell = hit.cell
		elif down.x >= 0 and down == hit.cell:
			world_left_clicked.emit(pos, hit)
			return
	world_hovered.emit(pos, hit)


func _screen_to_subvp_exact(screen_pos: Vector2) -> Vector2:
	## CRITICAL FIX: Uses main_valley_v3.screen_to_sub_vp() so 1320x828 / 540x360 clicks map 1:1 into pixel_cam!
	if game != null:
		if game.has_method("screen_to_sub_vp"):
			return game.call("screen_to_sub_vp", screen_pos) as Vector2
		var svp: SubViewport = game.get("sub_viewport") as SubViewport
		if svp != null:
			var win_sz: Vector2 = game.get_viewport_rect().size
			if win_sz.x > 1.0 and win_sz.y > 1.0:
				return Vector2(screen_pos.x / win_sz.x * float(svp.size.x), screen_pos.y / win_sz.y * float(svp.size.y))
	return screen_pos


func raycast_indoor_floor_from_screen(screen_pos: Vector2, plane_y: float = 0.0) -> Dictionary:
	## Exact analytical plane raycast for 3D indoor floor & furniture picking under ±14° oblique peek!
	if game == null:
		return {"ok": false}
	var cam: Camera3D = game.get("pixel_cam") as Camera3D
	if cam == null:
		return {"ok": false}
	var vp_pos := _screen_to_subvp_exact(screen_pos)
	var ro := cam.project_ray_origin(vp_pos)
	var rd := cam.project_ray_normal(vp_pos)
	var hit: Variant = Plane(Vector3.UP, plane_y).intersects_ray(ro, rd)
	if hit == null:
		return {"ok": false}
	var hp := hit as Vector3
	return {"ok": true, "indoor": true, "pos": hp, "ray_origin": ro, "ray_dir": rd}


func raycast_terrain_from_screen(screen_pos: Vector2) -> Dictionary:
	## Pixel-exact terrain + water raycast via screen_to_sub_vp()!
	if game == null or actor == null or not actor.is_inside_tree():
		return {"ok": false}
	if _placing_building and not _building_view_rect().has_point(screen_pos):
		return {"ok": false}
	var cam: Camera3D = game.get("pixel_cam") as Camera3D
	if cam == null:
		return {"ok": false}
	var vp_pos := _screen_to_subvp_exact(screen_pos)
	var ro := cam.project_ray_origin(vp_pos)
	var rd := cam.project_ray_normal(vp_pos)
	var space := actor.get_world_3d().direct_space_state
	if space != null:
		var q := PhysicsRayQueryParameters3D.create(ro, ro + rd * 240.0, 4 | 64)
		var hit := space.intersect_ray(q)
		if not hit.is_empty():
			var hp: Vector3 = hit["position"] as Vector3
			var cell := IsleTileMapScript.world_to_cell(hp.x, hp.z)
			return {"ok": true, "indoor": false, "pos": hp, "cell": cell, "ray_origin": ro, "ray_dir": rd}
	# Analytical water/ground fallback (so clicking sea/river/pond fish shadows ALWAYS registers!)
	var plane_hit: Variant = Plane(Vector3.UP, 0.0).intersects_ray(ro, rd)
	if plane_hit != null:
		var hp2 := plane_hit as Vector3
		var c2 := IsleTileMapScript.world_to_cell(hp2.x, hp2.z)
		if tile_map != null and tile_map.in_bounds(c2.x, c2.y):
			hp2.y = tile_map.world_surface_y(hp2.x, hp2.z)
			return {"ok": true, "indoor": false, "pos": hp2, "cell": c2, "ray_origin": ro, "ray_dir": rd}
	return {"ok": false}


func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
		world_brush_released.emit()
	## Capture KEY_SPACE rod hold-charging BEFORE ui_root._unhandled_input() consumes Space for interact!
	if input_blocked or camera_framing_only or actor == null or not is_instance_valid(actor):
		return
	if not (event is InputEventKey):
		return
	var ke := event as InputEventKey
	if ke.keycode != KEY_SPACE:
		return
	if _has_text_input_focus() or _is_any_ui_modal_open():
		return
	if ke.pressed and not ke.echo:
		if rod_hold_enabled and not _rod_charge_active:
			_rod_charge_active = true
			_rod_key_charging = true
			_lmb_hold_pending = false
			var aim_w := actor.current_anchor_pos + Vector3(motor.facing_xz.x * 4.0, 0.0, motor.facing_xz.y * 4.0)
			rod_charge_started.emit(Vector2.ZERO, {"ok": true, "pos": aim_w, "cell": IsleTileMapScript.world_to_cell(aim_w.x, aim_w.z), "keyboard": true})
			_mark_input_handled()
	elif not ke.pressed and _rod_key_charging:
		_rod_charge_active = false
		_rod_key_charging = false
		var aim_r := actor.current_anchor_pos + Vector3(motor.facing_xz.x * 4.0, 0.0, motor.facing_xz.y * 4.0)
		rod_charge_released.emit(Vector2.ZERO, {"ok": true, "pos": aim_r, "cell": IsleTileMapScript.world_to_cell(aim_r.x, aim_r.z), "keyboard": true})
		_mark_input_handled()


func _unhandled_input(event: InputEvent) -> void:
	if _placing_building and (event is InputEventMouse or event is InputEventScreenTouch or event is InputEventScreenDrag or event is InputEventGesture):
		var touch := event is InputEventScreenTouch or event is InputEventScreenDrag
		if event is InputEventMouse and event.device == InputEvent.DEVICE_ID_EMULATION:
			return
		if not building_pointer_inside(event.position, touch) or event.is_canceled():
			_cancel_building_pointer()
			return
		if event is InputEventScreenDrag and not _touch_points.has(event.index):
			return
	if (input_blocked and not camera_framing_only) or actor == null:
		_reset_pointer_gestures()
		cancel_rod_charge(true)
		return

	if event is InputEventScreenTouch:
		if camera_rig != null:
			camera_rig.notify_user_activity()
		var st := event as InputEventScreenTouch
		if st.pressed:
			_touch_points[st.index] = st.position
			if _touch_points.size() == 1:
				_touch_down_pos = st.position
				if _placing_building:
					_building_pick(st.position, true, true)
				_touch_pan_active = false
				_touch_multi_gesture = false
			elif _touch_points.size() >= 2:
				_touch_multi_gesture = true
				cancel_rod_charge(true)
				var vals := _touch_points.values()
				_touch_pinch_dist = (vals[0] as Vector2).distance_to(vals[1] as Vector2)
				_suppress_touch_click_until_ms = Time.get_ticks_msec() + 260
				if _touch_pan_active and camera_rig != null and camera_rig.is_mouse_panning:
					camera_rig.end_mouse_pan()
				_touch_pan_active = false
		else:
			var was_tap := (_touch_points.size() == 1 and not _touch_pan_active and not _touch_multi_gesture and st.position.distance_to(_touch_down_pos) < 10.0 and Time.get_ticks_msec() >= _suppress_touch_click_until_ms)
			_touch_points.erase(st.index)
			if _touch_pan_active:
				_suppress_touch_click_until_ms = Time.get_ticks_msec() + 220
				if camera_rig != null and camera_rig.is_mouse_panning:
					camera_rig.end_mouse_pan()
				_touch_pan_active = false
			elif _placing_building:
				if was_tap and _touch_points.is_empty() and not camera_framing_only:
					_building_pick(st.position, false, true)
				else:
					disarm_building_press()
			elif was_tap and not camera_framing_only:
				var thit := raycast_indoor_floor_from_screen(st.position, 0.0) if interior_walk != null else raycast_terrain_from_screen(st.position)
				if bool(thit.get("ok", false)):
					world_left_clicked.emit(st.position, thit)
			if _touch_points.size() < 2:
				_touch_pinch_dist = 0.0
			if _touch_points.is_empty():
				_touch_multi_gesture = false
		return
	elif event is InputEventScreenDrag:
		if camera_rig != null:
			camera_rig.notify_user_activity()
		var sd := event as InputEventScreenDrag
		_touch_points[sd.index] = sd.position
		if _touch_points.size() >= 2 and camera_rig != null:
			_touch_multi_gesture = true
			cancel_rod_charge(true)
			var vals := _touch_points.values()
			var cur_d := (vals[0] as Vector2).distance_to(vals[1] as Vector2)
			if _touch_pinch_dist > 1.0 and absf(cur_d - _touch_pinch_dist) >= 28.0:
				camera_rig.step_zoom(-1 if cur_d > _touch_pinch_dist else 1)
				_touch_pinch_dist = cur_d
			_suppress_touch_click_until_ms = Time.get_ticks_msec() + 260
			return
		if _touch_points.size() == 1 and camera_rig != null and not _touch_multi_gesture:
			if not _touch_pan_active and sd.position.distance_to(_touch_down_pos) >= 10.0:
				_touch_pan_active = true
				cancel_rod_charge(true)
				camera_rig.begin_mouse_pan()
			if _touch_pan_active:
				camera_rig.update_mouse_pan(sd.relative)
				_suppress_touch_click_until_ms = Time.get_ticks_msec() + 220
		return

	if event is InputEventKey:
		if _has_text_input_focus():
			return
		var ke := event as InputEventKey
		if ke.pressed and camera_rig != null:
			camera_rig.notify_user_activity()
		if ke.keycode == KEY_ESCAPE and ke.pressed and not ke.echo and (_rod_charge_active or _lmb_hold_pending):
			cancel_rod_charge(true)
			_mark_input_handled()
			return
		if not camera_framing_only and ke.keycode == KEY_SPACE:
			if ke.pressed and not ke.echo:
				if rod_hold_enabled and not _rod_charge_active:
					_rod_charge_active = true
					_rod_key_charging = true
					_lmb_hold_pending = false
					var aim_w := actor.current_anchor_pos + Vector3(motor.facing_xz.x * 4.0, 0.0, motor.facing_xz.y * 4.0)
					rod_charge_started.emit(Vector2.ZERO, {"ok": true, "pos": aim_w, "cell": IsleTileMapScript.world_to_cell(aim_w.x, aim_w.z), "keyboard": true})
				elif not _rod_charge_active:
					interact_requested.emit(get_facing_tile(), motor.facing_xz)
				_mark_input_handled()
			elif not ke.pressed and _rod_key_charging:
				_rod_charge_active = false
				_rod_key_charging = false
				var aim_r := actor.current_anchor_pos + Vector3(motor.facing_xz.x * 4.0, 0.0, motor.facing_xz.y * 4.0)
				rod_charge_released.emit(Vector2.ZERO, {"ok": true, "pos": aim_r, "cell": IsleTileMapScript.world_to_cell(aim_r.x, aim_r.z), "keyboard": true})
				_mark_input_handled()
			return
		if ke.pressed and not ke.echo:
			if not camera_framing_only and (ke.keycode == KEY_ENTER or ke.keycode == KEY_F):
				interact_requested.emit(get_facing_tile(), motor.facing_xz)
				_mark_input_handled()
			elif camera_rig != null:
				match ke.keycode:
					KEY_Q:
						camera_rig.step_peek_yaw(-1, true)
						_mark_input_handled()
					KEY_E:
						camera_rig.step_peek_yaw(1, true)
						_mark_input_handled()
					KEY_COMMA:
						camera_rig.step_peek_yaw(-1, false)
						_mark_input_handled()
					KEY_PERIOD:
						camera_rig.step_peek_yaw(1, false)
						_mark_input_handled()
					KEY_HOME:
						camera_rig.step_peek_yaw(0)
						camera_rig.recenter_on_player(false)
						_mark_input_handled()
	elif event is InputEventMagnifyGesture:
		if camera_rig != null:
			camera_rig.apply_magnify_gesture((event as InputEventMagnifyGesture).factor)
			var vp_mg := get_viewport()
			if vp_mg != null:
				vp_mg.set_input_as_handled()
		return
	elif event is InputEventPanGesture:
		if camera_rig != null:
			var pg := event as InputEventPanGesture
			if absf(pg.delta.y) > 0.0005 and absf(pg.delta.y) >= absf(pg.delta.x) * 0.35:
				camera_rig.apply_pan_zoom_gesture(pg.delta.y)
			var vp_pg := get_viewport()
			if vp_pg != null:
				vp_pg.set_input_as_handled()
		return
	elif event is InputEventMouseButton:
		if camera_rig != null:
			camera_rig.notify_user_activity()
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed and camera_rig != null:
			camera_rig.step_zoom(-1)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed and camera_rig != null:
			camera_rig.step_zoom(1)
		elif mb.button_index == MOUSE_BUTTON_MIDDLE and camera_rig != null:
			if mb.pressed:
				camera_rig.begin_mouse_pan()
				if _has_hover_mouse_pos:
					_hover_dirty = false
					world_hovered.emit(_hover_mouse_pos, {"ok": false})
			else:
				camera_rig.end_mouse_pan()
		elif mb.button_index == MOUSE_BUTTON_RIGHT and camera_rig != null:
			if mb.pressed:
				if _rod_charge_active or _lmb_hold_pending:
					cancel_rod_charge(true)
					return
				_rmb_pressed = true
				_rmb_is_dragging = false
				_rmb_down_pos = mb.position
				_rmb_down_ms = Time.get_ticks_msec()
			else:
				if _placing_building and not _rmb_pressed:
					return
				var was_drag := _rmb_is_dragging
				var elapsed_ms := Time.get_ticks_msec() - _rmb_down_ms
				_rmb_pressed = false
				_rmb_is_dragging = false
				if camera_rig.is_mouse_peeking:
					camera_rig.end_mouse_peek(mb.shift_pressed)
				if not camera_framing_only and not was_drag and elapsed_ms <= RMB_CLICK_MAX_MS:
					var rhit := raycast_indoor_floor_from_screen(mb.position, 0.0) if interior_walk != null else raycast_terrain_from_screen(mb.position)
					if bool(rhit.get("ok", false)):
						world_right_clicked.emit(mb.position, rhit)
		elif not camera_framing_only and mb.button_index == MOUSE_BUTTON_LEFT:
			if _placing_building:
				if _touch_points.is_empty() and not camera_rig.is_mouse_panning and not _rmb_pressed:
					_building_pick(mb.position, mb.pressed)
				return
			if mb.device == InputEvent.DEVICE_ID_EMULATION and not _touch_points.is_empty():
				return
			if mb.pressed:
				if _touch_pan_active or not _touch_points.is_empty() or Time.get_ticks_msec() < _suppress_touch_click_until_ms:
					return
				var lhit := raycast_indoor_floor_from_screen(mb.position, 0.0) if interior_walk != null else raycast_terrain_from_screen(mb.position)
				if not bool(lhit.get("ok", false)):
					return
				var now_lmb_ms := Time.get_ticks_msec()
				var is_fast_dbl := mb.double_click or (_last_lmb_press_ms >= 0 and (now_lmb_ms - _last_lmb_press_ms) <= 380 and mb.position.distance_to(_last_lmb_press_pos) <= 28.0)
				_last_lmb_press_ms = now_lmb_ms
				_last_lmb_press_pos = mb.position
				lhit["is_double_click"] = is_fast_dbl
				if rod_hold_enabled and interior_walk == null and swim_field == null:
					_hover_mouse_pos = mb.position
					_has_hover_mouse_pos = true
					_lmb_down_pos = mb.position
					_lmb_down_ms = now_lmb_ms
					_lmb_down_hit = lhit
					var lc: Vector2i = lhit.get("cell", Vector2i(-1, -1)) as Vector2i
					var is_water_press := tile_map != null and tile_map.in_bounds(lc.x, lc.y) and not tile_map.is_bridge_cell(lc.x, lc.y) and tile_map.get_ground(lc.x, lc.y) in [IsleTileMapScript.Ground.RIVER, IsleTileMapScript.Ground.SEA, IsleTileMapScript.Ground.POND]
					if is_water_press:
						_rod_charge_active = true
						_rod_key_charging = false
						_lmb_hold_pending = false
						rod_charge_started.emit(mb.position, lhit)
					else:
						_lmb_hold_pending = true
					return
				world_left_clicked.emit(mb.position, lhit)
			else:
				if _rod_charge_active and not _rod_key_charging:
					_rod_charge_active = false
					_lmb_hold_pending = false
					var r_hit := raycast_terrain_from_screen(mb.position)
					if not bool(r_hit.get("ok", false)):
						r_hit = _lmb_down_hit
					rod_charge_released.emit(mb.position, r_hit)
					return
				if _lmb_hold_pending:
					_lmb_hold_pending = false
					world_left_clicked.emit(_lmb_down_pos, _lmb_down_hit)
					return
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if camera_rig != null and (mm.button_mask != 0 or _lmb_hold_pending or _rod_charge_active or _rmb_pressed):
			camera_rig.notify_user_activity()
		if camera_rig != null and camera_rig.is_mouse_panning:
			camera_rig.update_mouse_pan(mm.relative)
			return
		if _rmb_pressed and camera_rig != null:
			if not _rmb_is_dragging and mm.position.distance_to(_rmb_down_pos) >= RMB_DRAG_THRESHOLD_PX:
				_rmb_is_dragging = true
				camera_rig.begin_mouse_peek(MOUSE_BUTTON_RIGHT)
				if _has_hover_mouse_pos:
					_hover_dirty = false
					world_hovered.emit(_hover_mouse_pos, {"ok": false})
			if _rmb_is_dragging:
				camera_rig.update_mouse_peek_dx(mm.relative.x)
			return
		if camera_framing_only:
			return
		# Coalesce high-frequency mouse motion to once per frame in _process() for silky 60/120Hz hover pills!
		_hover_mouse_pos = mm.position
		_has_hover_mouse_pos = true
		_hover_dirty = true


func clear_hover_tracking() -> void:
	_has_hover_mouse_pos = false
	_hover_dirty = false


func is_rod_charging() -> bool:
	return _rod_charge_active


func cancel_rod_charge(emit_sig: bool = false) -> void:
	var was_active := _rod_charge_active
	_rod_charge_active = false
	_rod_key_charging = false
	_lmb_hold_pending = false
	_lmb_down_hit = {}
	if was_active and emit_sig:
		rod_charge_cancelled.emit()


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
	## Continuous Pure-Pursuit carrot along consecutive flat 'walk' segments; halts lookahead at jump/cliff anchors!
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
	# Obstacle-safe corner guard: never cut across an unwalkable furniture/cliff/water corner!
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


func _process(delta: float) -> void:
	if actor == null or tile_map == null or not is_instance_valid(actor):
		return
	delta = minf(maxf(0.0, delta), IsleMotorScript.MAX_STEP_DELTA_S)

	# 0. Hold-to-charge fishing rod state progression (land hold >=175ms transitions into charge; active charge streams aim every frame!)
	if (input_blocked or not rod_hold_enabled) and (_rod_charge_active or _lmb_hold_pending):
		cancel_rod_charge(true)
	elif _lmb_hold_pending:
		if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			_lmb_hold_pending = false
			world_left_clicked.emit(_lmb_down_pos, _lmb_down_hit)
		elif Time.get_ticks_msec() - _lmb_down_ms >= ROD_HOLD_START_MS:
			_lmb_hold_pending = false
			_rod_charge_active = true
			_rod_key_charging = false
			var m_pos := _hover_mouse_pos if _has_hover_mouse_pos else _lmb_down_pos
			var cur_h := raycast_terrain_from_screen(m_pos)
			if not bool(cur_h.get("ok", false)):
				cur_h = _lmb_down_hit
			rod_charge_started.emit(m_pos, cur_h)
	elif _rod_charge_active:
		if camera_rig != null:
			camera_rig.notify_user_activity()
		if _rod_key_charging:
			if not Input.is_key_pressed(KEY_SPACE):
				_rod_charge_active = false
				_rod_key_charging = false
				var aim_kr := actor.current_anchor_pos + Vector3(motor.facing_xz.x * 4.0, 0.0, motor.facing_xz.y * 4.0)
				rod_charge_released.emit(Vector2.ZERO, {"ok": true, "pos": aim_kr, "cell": IsleTileMapScript.world_to_cell(aim_kr.x, aim_kr.z), "keyboard": true})
			else:
				var aim_ku := actor.current_anchor_pos + Vector3(motor.facing_xz.x * 4.0, 0.0, motor.facing_xz.y * 4.0)
				rod_charge_updated.emit(Vector2.ZERO, {"ok": true, "pos": aim_ku, "cell": IsleTileMapScript.world_to_cell(aim_ku.x, aim_ku.z), "keyboard": true}, delta)
		else:
			var m_now := _hover_mouse_pos if _has_hover_mouse_pos else _lmb_down_pos
			var h_now := raycast_terrain_from_screen(m_now)
			if not bool(h_now.get("ok", false)):
				h_now = _lmb_down_hit
			if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
				_rod_charge_active = false
				rod_charge_released.emit(m_now, h_now)
			else:
				rod_charge_updated.emit(m_now, h_now, delta)

	# 1. RimWorld Free-Camera Panning via WASD / Arrow keys (NEVER moves Clover!)
	if (not input_blocked or camera_framing_only) and camera_rig != null and not _has_text_input_focus():
		var cam_pan := Vector2.ZERO
		if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT): cam_pan.x -= 1.0
		if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT): cam_pan.x += 1.0
		if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP): cam_pan.y -= 1.0
		if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN): cam_pan.y += 1.0
		if cam_pan.length_squared() > 0.001:
			camera_rig.pan_by_input(cam_pan, Input.is_key_pressed(KEY_SHIFT), delta)

	# 1b. Frame-locked world hover picking (runs at most once per display frame, even while seated!)
	_tick_hover_picking()

	if actor.is_getting_up():
		return

	# 1c. Active 1-tier parabolic cliff hop animation (up +1 or down -1 tier!)
	if _cliff_hop_active:
		_cliff_hop_t += delta
		var u := clampf(_cliff_hop_t / maxf(_cliff_hop_dur, 0.05), 0.0, 1.0)
		var ux := lerpf(u, u * u * (3.0 - 2.0 * u), 0.35)
		var cx := lerpf(_cliff_hop_from.x, _cliff_hop_to.x, ux)
		var cz := lerpf(_cliff_hop_from.z, _cliff_hop_to.z, ux)
		# Quadratic Bezier arc clears the upper cliff lip smoothly without clipping into CliffBody!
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
					var done_act_h := _pending_action
					_pending_action = {}
					var do_face_h := _has_pending_face
					var fp_h := _pending_face_pos
					_has_pending_face = false
					cancel_click_walk(false)
					if do_face_h:
						face_world_point(fp_h)
					if not done_act_h.is_empty():
						pending_action_arrived.emit(done_act_h)
			elif _nav_waypoints.is_empty():
				player_commanded_move = false
		if interior_walk == null:
			_update_current_acre(actor.current_anchor_pos)
		return

	# 1d. Active vaulting-pole river leap animation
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
					var done_act_v := _pending_action
					_pending_action = {}
					var do_face_v := _has_pending_face
					var fp_v := _pending_face_pos
					_has_pending_face = false
					cancel_click_walk(false)
					if do_face_v:
						face_world_point(fp_v)
					if not done_act_v.is_empty():
						pending_action_arrived.emit(done_act_v)
			elif _nav_waypoints.is_empty():
				player_commanded_move = false
		if interior_walk == null:
			_update_current_acre(actor.current_anchor_pos)
		return

	# 2. Avatar locomotion: strictly click-to-walk waypoints (or scripted test input)
	var other_actors: Array = actor_obstacles_getter.call() if actor_obstacles_getter.is_valid() else []
	var world_dir := Vector2.ZERO
	var running := false
	var nav_speed_scale := 1.0
	if not input_blocked and _forced_input_xz.length_squared() > 0.001:
		var keep_cmd := player_commanded_move
		cancel_click_walk(true)
		player_commanded_move = keep_cmd
		var yaw_rad := deg_to_rad(float(game.get("cam_yaw_deg"))) if game != null else 0.0
		var n := _forced_input_xz.normalized()
		var r_v := Vector2(cos(yaw_rad), -sin(yaw_rad))
		var f_v := Vector2(sin(yaw_rad), cos(yaw_rad))
		world_dir = (r_v * n.x + f_v * n.y).normalized()
		running = _forced_running
	elif not _nav_waypoints.is_empty():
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
							return
					var cur_c_wp := IsleTileMapScript.world_to_cell(actor.current_anchor_pos.x, actor.current_anchor_pos.z)
					var next_c_wp := IsleTileMapScript.world_to_cell(wp.x, wp.z)
					var edge_is_cliff := (edge_tag == "ladder")
					var h_cur_wp := tile_map.get_height(cur_c_wp.x, cur_c_wp.y)
					var h_nxt_wp := tile_map.get_height(next_c_wp.x, next_c_wp.y)
					var is_true_cliff := (h_cur_wp >= 1 and h_nxt_wp >= 1 and absi(h_nxt_wp - h_cur_wp) == 1)
					if allow_ladder_nav and (edge_is_cliff or is_true_cliff) and dist_wp_now <= 1.54 and _can_cliff_hop_between(cur_c_wp, next_c_wp):
						_start_cliff_hop(actor.current_anchor_pos, wp, true)
						return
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
			var done_act := _pending_action
			_pending_action = {}
			var do_face := _has_pending_face
			var fp := _pending_face_pos
			_has_pending_face = false
			cancel_click_walk(false)
			if do_face:
				face_world_point(fp)
			if not done_act.is_empty():
				pending_action_arrived.emit(done_act)

	# Arrival can take a seat synchronously. An idle motor step would undo it.
	if actor.is_seated_or_seating() or actor.is_getting_up():
		motor.reset()
		return
	# Standing upright on the Harbor Group Photo Stage ("stage:*"): preserve exact riser elevation & South facing
	# while idle, and cleanly step off onto walkable ground if direct movement is commanded.
	if actor.occupied_socket_uid.begins_with("stage:"):
		if world_dir.length_squared() > 0.001:
			stage_step_off_requested.emit()
		else:
			motor.reset()
			return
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
		# Direct input pushing straight into a ±1 cliff edge also hops cleanly up or down 1 tier!
		if allow_ladder_nav and world_dir.length_squared() > 0.01 and float(m_res.get("moved_m", 0.0)) < 0.004:
			var cur_c_m := IsleTileMapScript.world_to_cell(actor.current_anchor_pos.x, actor.current_anchor_pos.z)
			var card_step := Vector2i(1 if world_dir.x >= 0.0 else -1, 0) if absf(world_dir.x) >= absf(world_dir.y) else Vector2i(0, 1 if world_dir.y >= 0.0 else -1)
			var adj_c_m := cur_c_m + card_step
			if _can_cliff_hop_between(cur_c_m, adj_c_m):
				var dst_w_m := tile_map.cell_center_world(adj_c_m.x, adj_c_m.y)
				var is_wp_match := (not _nav_waypoints.is_empty() and _nav_wp_idx < _nav_waypoints.size() and IsleTileMapScript.world_to_cell(_nav_waypoints[_nav_wp_idx].x, _nav_waypoints[_nav_wp_idx].z) == adj_c_m)
				_start_cliff_hop(actor.current_anchor_pos, _nav_waypoints[_nav_wp_idx] if is_wp_match else dst_w_m, is_wp_match)
				return

	# Stuck-path safeguard: detect both standstill AND orbiting around an obstacle without closing on waypoint!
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
			var expected_min_mps := 0.45 if (_nav_sneaking or swim_field != null) else 0.75
			var min_prog := expected_min_mps * delta * clampf(nav_speed_scale, 0.28, 1.0)
			if progress < min_prog or not closing:
				_stuck_timer_s += delta if (progress < min_prog) else (delta * 0.45)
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
					var stuck_act := _pending_action
					_pending_action = {}
					var do_face_s := _has_pending_face
					var fp_s := _pending_face_pos
					_has_pending_face = false
					var last_wp := _nav_waypoints[_nav_waypoints.size() - 1]
					cancel_click_walk(false)
					if not stuck_act.is_empty():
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
							pending_action_arrived.emit(stuck_act)
						else:
							pending_action_aborted.emit(stuck_act, "blocked")
			else:
				_stuck_timer_s = 0.0
			_last_step_pos = actor.current_anchor_pos

	# Animate subtle 3D destination ring pulse
	if _dest_ring_node != null and is_instance_valid(_dest_ring_node) and _dest_ring_node.visible:
		_dest_ring_pulse += delta * 4.5
		var s := 1.0 + sin(_dest_ring_pulse) * 0.12
		_dest_ring_node.scale = Vector3(s, 1.0, s)

	if interior_walk == null:
		_update_current_acre(actor.current_anchor_pos)


func _tick_hover_picking() -> void:
	if input_blocked or camera_framing_only or not _has_hover_mouse_pos:
		return
	var is_cam_drag := (camera_rig != null and (camera_rig.is_mouse_panning or camera_rig.is_mouse_peeking))
	if is_cam_drag:
		return
	var cam_changed := false
	if camera_rig != null:
		cam_changed = (
			camera_rig.locked_target_pos.distance_squared_to(_hover_last_cam_pos) > 0.0004
			or absf(camera_rig.current_yaw_offset_deg - _hover_last_cam_yaw) > 0.02
			or camera_rig.pixel_scale_step != _hover_last_cam_step
		)
	if not _hover_dirty and not cam_changed:
		return
	_hover_dirty = false
	if camera_rig != null:
		_hover_last_cam_pos = camera_rig.locked_target_pos
		_hover_last_cam_yaw = camera_rig.current_yaw_offset_deg
		_hover_last_cam_step = camera_rig.pixel_scale_step
	var hhit := raycast_indoor_floor_from_screen(_hover_mouse_pos, 0.0) if interior_walk != null else raycast_terrain_from_screen(_hover_mouse_pos)
	world_hovered.emit(_hover_mouse_pos, hhit)


func _update_current_acre(world_pos: Vector3) -> void:
	var c := IsleTileMapScript.world_to_cell(world_pos.x, world_pos.z)
	var a := IsleTileMapScript.cell_to_acre(c.x, c.y)
	if a != current_acre:
		current_acre = a
		if event_bus != null:
			event_bus.player_moved_acre.emit(a)
