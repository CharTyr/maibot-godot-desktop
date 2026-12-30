extends Node
class_name IslePlayerController
## RimWorld-Style Direct Click-to-Move, Click-to-Interact & Free-Camera Input Controller (process_priority = -10).
## - WASD / Arrow keys / Middle-Mouse drag PAN THE FREE CAMERA (never steer the avatar directly!)
## - Left-Click world ground -> exact A* pathfinding via screen_to_sub_vp raycast + 3D destination ring -> stops cleanly!
## - Left-Click any world object/NPC/tree/rock/water/door/furniture -> auto-paths to adjacent tile & executes action!
## - Right-Click quick click (<280ms, <6px) -> opens RimWorld floating action menu; Right-Drag (>6px) -> ±18° oblique peek!
##
## Multi-resident Phase 1: this node keeps the SINGLE input/camera/HUD surface, while every resident owns an
## `IsleResidentMover` deep module. All registered movers are stepped from `_process()` on one clock, so a player
## walk and an Agent walk advance simultaneously without teleporting.

const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleTileNavScript = preload("res://scripts/isle/world/isle_tile_nav.gd")
const IsleTerrainChunksScript = preload("res://scripts/isle/world/isle_terrain_chunks.gd")
const IsleCameraRigScript = preload("res://scripts/isle/player/isle_camera_rig.gd")
const IsleEventBusScript = preload("res://scripts/isle/core/isle_event_bus.gd")
const IsleMotorScript = preload("res://scripts/isle/player/isle_motor.gd")
const IsleSeaFieldScript = preload("res://scripts/isle/world/isle_sea_field.gd")
const IsleSwimMotorScript = preload("res://scripts/isle/player/isle_swim_motor.gd")
const IsleSwimStateScript = preload("res://scripts/isle/player/isle_swim_state.gd")
const IsleResidentMoverScript = preload("res://scripts/isle/player/isle_resident_mover.gd")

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

## Multi-resident additions (pure runtime; never persisted).
signal resident_action_arrived(cid: String, action: Dictionary)
signal resident_action_aborted(cid: String, action: Dictionary, reason: String)
signal resident_action_started(cid: String, execution_id: int)
signal resident_route_terminated(cid: String, reason: String)
## R2-O: the ONE terminal lifecycle event per execution id ("done" / "cancelled" / "aborted" / "replaced").
signal resident_execution_finished(cid: String, execution_id: int, state: String, action: Dictionary, reason: String)

const RMB_DRAG_THRESHOLD_PX: float = 6.0
const RMB_CLICK_MAX_MS: int = 280
const ROD_HOLD_START_MS: int = 175
const HERO_CID: String = "clover"

var game: Node = null
var tile_map: IsleTileMapScript = null
var tile_nav: IsleTileNavScript = null
var terrain_chunks: IsleTerrainChunksScript = null
var camera_rig: IsleCameraRigScript = null
var event_bus: IsleEventBusScript = null
var actor_obstacles_getter: Callable = Callable()
var resident_obstacles_getter: Callable = Callable()

var input_blocked: bool = false
var camera_framing_only: bool = false # True during Camera Studio so WASD/Q/E/RMB/Wheel compose shots freely!

# Per-resident locomotion deep modules (cid -> IsleResidentMover).
var _movers: Dictionary = {}
var active_hero_cid: String = HERO_CID

# --- Backward-compatible hero ("clover") view over its own mover ---
var actor: ValleyResidentActor:
	get:
		return _clover().actor
	set(value):
		_clover().rebind_actor(value)

var motor: IsleMotorScript:
	get:
		return _clover().motor
	set(value):
		_clover().motor = value

var current_acre: Vector2i:
	get:
		return _clover().current_acre
	set(value):
		_clover().current_acre = value

var allow_vault_nav: bool:
	get:
		return _clover().allow_vault_nav
	set(value):
		_clover().allow_vault_nav = value

var allow_ladder_nav: bool:
	get:
		return _clover().allow_ladder_nav
	set(value):
		_clover().allow_ladder_nav = value

var interior_walk: Variant:
	get:
		return _clover().interior_walk
	set(value):
		_clover().interior_walk = value

var swim_field: IsleSeaFieldScript:
	get:
		return _clover().swim_field
	set(value):
		_clover().swim_field = value

var swim_motor: IsleSwimMotorScript:
	get:
		return _clover().swim_motor
	set(value):
		_clover().swim_motor = value

var swim_state: IsleSwimStateScript:
	get:
		return _clover().swim_state
	set(value):
		_clover().swim_state = value

var player_commanded_move: bool:
	get:
		return _clover().player_commanded_move
	set(value):
		_clover().player_commanded_move = value

var _pending_action: Dictionary:
	get:
		return _clover().get_pending_action()
	set(value):
		_clover().set_pending_action(value)

var _dest_ring_node: MeshInstance3D:
	get:
		return _clover()._dest_ring_node
	set(value):
		_clover()._dest_ring_node = value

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


# =============================================================================
# Multi-resident mover registry
# =============================================================================
func _clover() -> IsleResidentMoverScript:
	var key := active_hero_cid.strip_edges().to_lower() if not active_hero_cid.strip_edges().is_empty() else HERO_CID
	if not _movers.has(key):
		register_resident_mover(key, null, true, false)
	return _movers[key] as IsleResidentMoverScript


func register_resident_mover(cid: String, p_actor: ValleyResidentActor, p_allow_ladder: bool = false, p_allow_vault: bool = false) -> IsleResidentMoverScript:
	var key := cid.strip_edges().to_lower()
	if _movers.has(key):
		var existing := _movers[key] as IsleResidentMoverScript
		if p_actor != null:
			existing.rebind_actor(p_actor)
		return existing
	var mv := IsleResidentMoverScript.new()
	mv.setup(key, self, p_actor)
	mv.allow_ladder_nav = p_allow_ladder
	mv.allow_vault_nav = p_allow_vault
	_movers[key] = mv
	mv.action_arrived.connect(func(act: Dictionary) -> void: _on_mover_action_arrived(key, act))
	mv.action_aborted.connect(func(act: Dictionary, reason: String) -> void: _on_mover_action_aborted(key, act, reason))
	mv.execution_started.connect(func(eid: int) -> void: resident_action_started.emit(key, eid))
	mv.route_terminated.connect(func(reason: String) -> void: resident_route_terminated.emit(key, reason))
	mv.execution_finished.connect(func(p_cid: String, eid: int, state: String, act: Dictionary, reason: String) -> void: resident_execution_finished.emit(p_cid, eid, state, act, reason))
	mv.stage_step_off_requested.connect(func() -> void:
		if key == active_hero_cid:
			stage_step_off_requested.emit()
	)
	_push_context_to_mover(mv)
	return mv


func get_mover(cid: String) -> IsleResidentMoverScript:
	var key := cid.strip_edges().to_lower()
	if not _movers.has(key):
		return null
	return _movers[key] as IsleResidentMoverScript


func get_resident_cids() -> Array[String]:
	var out: Array[String] = []
	for k in _movers.keys():
		out.append(String(k))
	out.sort()
	return out


func _push_context_to_mover(mv: IsleResidentMoverScript) -> void:
	## Only the ambient / event context is pushed. `tile_map` / `tile_nav` / `terrain_chunks` are
	## owned by each mover (see `bind_resident_map`) so a main-island partner route can never be
	## silently re-pointed at Clover's Mystery Tour / Harbor map on every frame.
	mv.event_bus = event_bus
	mv.host = self


func _sync_movers_context() -> void:
	for k in _movers.keys():
		_push_context_to_mover(_movers[k] as IsleResidentMoverScript)


func bind_resident_map(cid: String, p_tile_map: IsleTileMapScript, p_tile_nav: IsleTileNavScript, p_terrain_chunks: IsleTerrainChunksScript, p_map_id: String, p_epoch: int) -> void:
	## Explicit per-resident map binding (main island / Mystery Tour / Harbor). Nothing else may
	## re-point a mover's navigation grid.
	var mv := get_mover(cid)
	if mv == null:
		mv = register_resident_mover(cid, null, cid != HERO_CID, false)
	mv.bind_map(p_tile_map, p_tile_nav, p_terrain_chunks, p_map_id, p_epoch)


func _other_actors_for(cid: String) -> Array:
	if resident_obstacles_getter.is_valid():
		var r: Variant = resident_obstacles_getter.call(cid)
		if r is Array:
			return r as Array
	if cid == active_hero_cid and actor_obstacles_getter.is_valid():
		var r2: Variant = actor_obstacles_getter.call()
		if r2 is Array:
			return r2 as Array
	return []


func _on_mover_action_arrived(cid: String, act: Dictionary) -> void:
	if cid == active_hero_cid:
		pending_action_arrived.emit(act)
	resident_action_arrived.emit(cid, act)


func _on_mover_action_aborted(cid: String, act: Dictionary, reason: String) -> void:
	if cid == active_hero_cid:
		pending_action_aborted.emit(act, reason)
	resident_action_aborted.emit(cid, act, reason)


func walk_resident_to(cid: String, world_pt: Vector3, run_fast: bool = false, clear_pending: bool = true, p_player_commanded: bool = false, p_source: String = "player", p_meta: Dictionary = {}) -> bool:
	var mv := get_mover(cid)
	if mv == null:
		return false
	_push_context_to_mover(mv)
	return mv.walk_to_world_point(world_pt, run_fast, clear_pending, p_player_commanded, p_source, p_meta)


func walk_resident_and_interact(cid: String, stand_pos: Vector3, face_pos: Vector3, action: Dictionary, ring_pos: Vector3 = Vector3.ZERO, reach_m: float = 0.55, p_player_commanded: bool = false, p_source: String = "player", p_meta: Dictionary = {}) -> bool:
	var mv := get_mover(cid)
	if mv == null:
		return false
	_push_context_to_mover(mv)
	return mv.walk_and_interact(stand_pos, face_pos, action, ring_pos, reach_m, p_player_commanded, p_source, p_meta)


func cancel_resident_walk(cid: String, clear_pending: bool = true, reason: String = "cancelled") -> void:
	var mv := get_mover(cid)
	if mv != null:
		mv.cancel_click_walk(clear_pending, reason)


func get_resident_autonomy_tag(cid: String) -> Dictionary:
	## R2-A: what the LIVE execution of `cid` actually is (source / plan identity).
	var mv := get_mover(cid)
	if mv == null:
		return {"valid": false}
	return mv.get_autonomy_tag()


func get_resident_execution_seq(cid: String) -> int:
	var mv := get_mover(cid)
	return mv.execution_seq if mv != null else 0


func has_resident_active_execution(cid: String) -> bool:
	var mv := get_mover(cid)
	return mv != null and mv.has_active_execution()


func is_resident_moving(cid: String) -> bool:
	var mv := get_mover(cid)
	return mv != null and mv.is_moving()


func has_resident_pending_action(cid: String) -> bool:
	var mv := get_mover(cid)
	return mv != null and mv.has_pending_action()


func detach_resident_actor(cid: String) -> void:
	## Calle when an NPC actor is removed / rebuilt: frees the ring and kills any live route.
	var mv := get_mover(cid)
	if mv != null:
		mv.detach_actor()


func step_resident_movers(delta: float) -> void:
	## Steps EVERY registered resident on the same clock (live play and headless tests alike).
	_sync_movers_context()
	var yaw_deg := float(game.get("cam_yaw_deg")) if game != null else 0.0
	for k in _movers.keys():
		var cid := String(k)
		var mv := _movers[k] as IsleResidentMoverScript
		if mv == null:
			continue
		## Movers whose actor was rebuilt / removed tear themselves down instead of reporting
		## `is_moving() == true` forever (a stuck-busy gateway resident + a visible ghost ring).
		mv.step(delta, _other_actors_for(cid), input_blocked, yaw_deg)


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


func _is_any_ui_modal_open() -> bool:
	if game == null:
		return false
	var ik: Variant = game.get("isle_kernel")
	var uir: Variant = ik.get("ui_root") if ik != null else null
	if uir != null and uir.has_method("is_any_modal_open"):
		return bool(uir.call("is_any_modal_open"))
	return false


func _resolve_kernel() -> Variant:
	var ik: Variant = game.get("isle_kernel") if game != null else null
	if ik == null:
		ik = get_parent()
	return ik


func is_hero_key_interaction_allowed() -> bool:
	## Keyboard interactions (Space / Enter / F) may ONLY act on the resident the player currently
	## controls. Hands-off (`""`) or partner-controlled sessions must never wake / interrupt Clover.
	var ik: Variant = _resolve_kernel()
	if ik == null:
		return true
	var ctl: Variant = ik.get("controlled_cid")
	if ctl == null:
		return true
	return String(ctl).strip_edges().to_lower() == active_hero_cid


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
	for k in _movers.keys():
		var mv := _movers[k] as IsleResidentMoverScript
		if mv != null:
			mv.dispose()
	_movers.clear()


func setup(p_game: Node, p_actor: ValleyResidentActor, p_map: IsleTileMapScript, p_nav: IsleTileNavScript, p_chunks: IsleTerrainChunksScript, p_cam: IsleCameraRigScript, p_bus: IsleEventBusScript) -> void:
	game = p_game
	tile_map = p_map
	tile_nav = p_nav
	terrain_chunks = p_chunks
	camera_rig = p_cam
	event_bus = p_bus
	var mv := register_resident_mover(HERO_CID, p_actor, true, false)
	_push_context_to_mover(mv)
	mv.bind_map(p_map, p_nav, p_chunks, "main", 0)
	if p_actor != null:
		p_actor.begin_driven_control()
		mv.refresh_current_acre(p_actor.current_anchor_pos)


func start_river_vault(from_pos: Vector3, to_pos: Vector3, advances_wp: bool = false, p_player_commanded: bool = false) -> void:
	## Public hero forwarding verb (vaulting-pole leap). Kept byte-compatible with the original
	## single-resident IslePlayerController API so `isle_gathering_check` and the kernel keep working.
	_clover().start_river_vault(from_pos, to_pos, advances_wp, p_player_commanded)


func set_scripted_input(dir_xz: Vector2, running: bool = false, p_player_commanded: bool = false) -> void:
	## Reserved strictly for headless automated motion tests.
	_clover().set_scripted_input(dir_xz, running, p_player_commanded)


func get_player_cell() -> Vector2i:
	return _clover().get_player_cell()


func get_facing_tile() -> Vector2i:
	return _clover().get_facing_tile()


func face_world_point(world_pt: Vector3) -> void:
	_clover().face_world_point(world_pt)


func cancel_click_walk(clear_pending: bool = true, reason: String = "cancelled") -> void:
	_clover().cancel_click_walk(clear_pending, reason)


func is_moving() -> bool:
	return _clover().is_moving()


func is_running() -> bool:
	return _clover().is_running()


func is_sneaking() -> bool:
	return _clover().is_sneaking()


func get_nav_waypoints() -> Array[Vector3]:
	return _clover().get_nav_waypoints()


func is_cliff_hopping() -> bool:
	return _clover().is_cliff_hopping()


func is_river_vaulting() -> bool:
	return _clover().is_river_vaulting()


func abort_cliff_hop() -> void:
	_clover().abort_cliff_hop()


func is_busy_with_action() -> bool:
	return not _clover().get_pending_action().is_empty()


func set_interior_walk(p_walk: Variant) -> void:
	_clover().set_interior_walk(p_walk)


func set_swim_context(p_sea_field: IsleSeaFieldScript, p_swim_motor: IsleSwimMotorScript, p_swim_state: IsleSwimStateScript) -> void:
	_clover().set_swim_context(p_sea_field, p_swim_motor, p_swim_state)


func set_resident_swim_context(cid: String, p_sea_field: IsleSeaFieldScript, p_swim_motor: IsleSwimMotorScript, p_swim_state: IsleSwimStateScript) -> void:
	var mv := get_mover(cid)
	if mv != null:
		mv.set_swim_context(p_sea_field, p_swim_motor, p_swim_state)


func walk_to_world_point(world_pt: Vector3, run_fast: bool = false, clear_pending: bool = true, p_player_commanded: bool = false, p_source: String = "player", p_meta: Dictionary = {}) -> bool:
	var mv := _clover()
	_push_context_to_mover(mv)
	return mv.walk_to_world_point(world_pt, run_fast, clear_pending, p_player_commanded, p_source, p_meta)


func walk_and_interact(stand_pos: Vector3, face_pos: Vector3, action: Dictionary, ring_pos: Vector3 = Vector3.ZERO, reach_m: float = 0.55, p_player_commanded: bool = false, p_source: String = "player", p_meta: Dictionary = {}) -> bool:
	var mv := _clover()
	_push_context_to_mover(mv)
	return mv.walk_and_interact(stand_pos, face_pos, action, ring_pos, reach_m, p_player_commanded, p_source, p_meta)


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
	var ray_actor := actor
	if game == null or ray_actor == null or not ray_actor.is_inside_tree():
		return {"ok": false}
	if _placing_building and not _building_view_rect().has_point(screen_pos):
		return {"ok": false}
	var cam: Camera3D = game.get("pixel_cam") as Camera3D
	if cam == null:
		return {"ok": false}
	var vp_pos := _screen_to_subvp_exact(screen_pos)
	var ro := cam.project_ray_origin(vp_pos)
	var rd := cam.project_ray_normal(vp_pos)
	var space := ray_actor.get_world_3d().direct_space_state
	if space != null:
		var q := PhysicsRayQueryParameters3D.create(ro, ro + rd * 240.0, 4 | 64)
		var hit := space.intersect_ray(q)
		if not hit.is_empty():
			var hp: Vector3 = hit["position"] as Vector3
			var hn: Vector3 = hit.get("normal", Vector3.UP) as Vector3
			var hcol: Variant = hit.get("collider", null)
			var cell := IsleTileMapScript.world_to_cell(hp.x, hp.z)
			return {"ok": true, "indoor": false, "pos": hp, "normal": hn, "collider": hcol, "cell": cell, "ray_origin": ro, "ray_dir": rd}
	# Analytical water/ground fallback (so clicking sea/river/pond fish shadows ALWAYS registers!)
	var plane_hit: Variant = Plane(Vector3.UP, 0.0).intersects_ray(ro, rd)
	if plane_hit != null:
		var hp2 := plane_hit as Vector3
		var c2 := IsleTileMapScript.world_to_cell(hp2.x, hp2.z)
		if tile_map != null and tile_map.in_bounds(c2.x, c2.y):
			hp2.y = tile_map.world_surface_y(hp2.x, hp2.z)
			return {"ok": true, "indoor": false, "pos": hp2, "normal": Vector3.UP, "collider": null, "cell": c2, "ray_origin": ro, "ray_dir": rd}
	return {"ok": false}


func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
		world_brush_released.emit()
	## Capture KEY_SPACE rod hold-charging BEFORE ui_root._unhandled_input() consumes Space for interact!
	var in_actor := actor
	if input_blocked or camera_framing_only or in_actor == null or not is_instance_valid(in_actor):
		return
	if not (event is InputEventKey):
		return
	var ke := event as InputEventKey
	if ke.keycode != KEY_SPACE:
		return
	if _has_text_input_focus() or _is_any_ui_modal_open():
		return
	if not is_hero_key_interaction_allowed():
		return
	if ke.pressed and not ke.echo:
		if rod_hold_enabled and not _rod_charge_active:
			_rod_charge_active = true
			_rod_key_charging = true
			_lmb_hold_pending = false
			var aim_w := in_actor.current_anchor_pos + Vector3(motor.facing_xz.x * 4.0, 0.0, motor.facing_xz.y * 4.0)
			rod_charge_started.emit(Vector2.ZERO, {"ok": true, "pos": aim_w, "cell": IsleTileMapScript.world_to_cell(aim_w.x, aim_w.z), "keyboard": true})
			_mark_input_handled()
	elif not ke.pressed and _rod_key_charging:
		_rod_charge_active = false
		_rod_key_charging = false
		var aim_r := in_actor.current_anchor_pos + Vector3(motor.facing_xz.x * 4.0, 0.0, motor.facing_xz.y * 4.0)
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
	var in_actor := actor
	if (input_blocked and not camera_framing_only) or in_actor == null:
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
				var thit := raycast_indoor_floor_from_screen(st.position, 0.0) if _use_indoor_floor_raycast() else raycast_terrain_from_screen(st.position)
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
			var vals2 := _touch_points.values()
			var cur_d := (vals2[0] as Vector2).distance_to(vals2[1] as Vector2)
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
				if not is_hero_key_interaction_allowed():
					## Hands-off / partner-controlled: a strict no-op that never touches Clover.
					_mark_input_handled()
					return
				if rod_hold_enabled and not _rod_charge_active:
					_rod_charge_active = true
					_rod_key_charging = true
					_lmb_hold_pending = false
					var aim_w := in_actor.current_anchor_pos + Vector3(motor.facing_xz.x * 4.0, 0.0, motor.facing_xz.y * 4.0)
					rod_charge_started.emit(Vector2.ZERO, {"ok": true, "pos": aim_w, "cell": IsleTileMapScript.world_to_cell(aim_w.x, aim_w.z), "keyboard": true})
				elif not _rod_charge_active:
					interact_requested.emit(get_facing_tile(), motor.facing_xz)
				_mark_input_handled()
			elif not ke.pressed and _rod_key_charging:
				_rod_charge_active = false
				_rod_key_charging = false
				var aim_r := in_actor.current_anchor_pos + Vector3(motor.facing_xz.x * 4.0, 0.0, motor.facing_xz.y * 4.0)
				rod_charge_released.emit(Vector2.ZERO, {"ok": true, "pos": aim_r, "cell": IsleTileMapScript.world_to_cell(aim_r.x, aim_r.z), "keyboard": true})
				_mark_input_handled()
			return
		if ke.pressed and not ke.echo:
			if not camera_framing_only and (ke.keycode == KEY_ENTER or ke.keycode == KEY_F):
				if is_hero_key_interaction_allowed():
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
					KEY_V:
						if not ke.is_command_or_control_pressed():
							camera_rig.toggle_overhead_view(false)
							_mark_input_handled()
					KEY_U:
						if not ke.is_command_or_control_pressed():
							var uk: Variant = _resolve_kernel()
							if uk != null and uk.has_method("toggle_roof_cutaway_op"):
								uk.call("toggle_roof_cutaway_op")
								_mark_input_handled()
					KEY_HOME:
						camera_rig.step_peek_yaw(0)
						## Home resolves one valid visible resident (adopting it into view_cid).
						var hk: Variant = _resolve_kernel()
						if hk != null and hk.has_method("recenter_camera_on_resident"):
							hk.call("recenter_camera_on_resident", false, false)
						else:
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
					var rhit := raycast_indoor_floor_from_screen(mb.position, 0.0) if _use_indoor_floor_raycast() else raycast_terrain_from_screen(mb.position)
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
				var use_in_ray := _use_indoor_floor_raycast()
				var lhit := raycast_indoor_floor_from_screen(mb.position, 0.0) if use_in_ray else raycast_terrain_from_screen(mb.position)
				if not bool(lhit.get("ok", false)):
					return
				var now_lmb_ms := Time.get_ticks_msec()
				var is_fast_dbl := mb.double_click or (_last_lmb_press_ms >= 0 and (now_lmb_ms - _last_lmb_press_ms) <= 380 and mb.position.distance_to(_last_lmb_press_pos) <= 28.0)
				_last_lmb_press_ms = now_lmb_ms
				_last_lmb_press_pos = mb.position
				lhit["is_double_click"] = is_fast_dbl
				## R2-S: verify hero control RIGHT NOW (never wait for the next frame's
				## `rod_hold_enabled` refresh, which a control switch may not have applied yet).
				## ZP-1: only arm hold-to-charge on water within cast reach so trackpad presses on
				## dry land/doors/villagers and distant water clicks cleanly walk/interact instead of
				## misfiring a red dry-land charge!
				if rod_hold_enabled and not use_in_ray and swim_field == null and is_hero_key_interaction_allowed():
					var lc: Vector2i = lhit.get("cell", Vector2i(-1, -1)) as Vector2i
					var is_water_press := tile_map != null and tile_map.in_bounds(lc.x, lc.y) and not tile_map.is_bridge_cell(lc.x, lc.y) and tile_map.get_ground(lc.x, lc.y) in [IsleTileMapScript.Ground.RIVER, IsleTileMapScript.Ground.SEA, IsleTileMapScript.Ground.POND]
					var within_cast_reach := false
					if is_water_press and actor != null and is_instance_valid(actor) and lhit.has("pos"):
						var hp_w := lhit["pos"] as Vector3
						var ap_w := actor.current_anchor_pos
						within_cast_reach = Vector2(hp_w.x - ap_w.x, hp_w.z - ap_w.z).length() <= 9.2
					if is_water_press and within_cast_reach:
						_hover_mouse_pos = mb.position
						_has_hover_mouse_pos = true
						_lmb_down_pos = mb.position
						_lmb_down_ms = now_lmb_ms
						_lmb_down_hit = lhit
						_rod_charge_active = true
						_rod_key_charging = false
						_lmb_hold_pending = false
						rod_charge_started.emit(mb.position, lhit)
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


func _process(delta: float) -> void:
	## Headless regression tests call this manually after set_process(false); every registered
	## resident mover is stepped here so Clover and Partner advance on the exact same clock.
	_sync_movers_context()
	delta = minf(maxf(0.0, delta), IsleMotorScript.MAX_STEP_DELTA_S)
	var in_actor := actor
	var has_actor := in_actor != null and is_instance_valid(in_actor) and tile_map != null
	if has_actor:
		_tick_rod_charge_gesture(delta)
		_tick_camera_pan(delta)
		_tick_hover_picking()
	step_resident_movers(delta)


func _tick_rod_charge_gesture(delta: float) -> void:
	# 0. Hold-to-charge fishing rod state progression (land hold >=175ms transitions into charge; active charge streams aim every frame!)
	## R2-S: a hero-control check is part of the activation gate, not just `rod_hold_enabled`.
	if (input_blocked or not rod_hold_enabled or not is_hero_key_interaction_allowed()) and (_rod_charge_active or _lmb_hold_pending):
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


func _tick_camera_pan(delta: float) -> void:
	# 1. RimWorld Free-Camera Panning via WASD / Arrow keys (NEVER moves a resident!)
	if (not input_blocked or camera_framing_only) and camera_rig != null and not _has_text_input_focus():
		var cam_pan := Vector2.ZERO
		if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT): cam_pan.x -= 1.0
		if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT): cam_pan.x += 1.0
		if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP): cam_pan.y -= 1.0
		if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN): cam_pan.y += 1.0
		if cam_pan.length_squared() > 0.001:
			camera_rig.pan_by_input(cam_pan, Input.is_key_pressed(KEY_SHIFT), delta)


func _use_indoor_floor_raycast() -> bool:
	if interior_walk != null:
		return true
	var p: Variant = get_parent()
	if p != null and p.has_method("is_interior_active") and bool(p.call("is_interior_active")):
		return true
	if game != null and game.get("isle_kernel") != null:
		var gk: Variant = game.get("isle_kernel")
		if gk.has_method("is_interior_active") and bool(gk.call("is_interior_active")):
			return true
	return false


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
	var hhit := raycast_indoor_floor_from_screen(_hover_mouse_pos, 0.0) if _use_indoor_floor_raycast() else raycast_terrain_from_screen(_hover_mouse_pos)
	world_hovered.emit(_hover_mouse_pos, hhit)
