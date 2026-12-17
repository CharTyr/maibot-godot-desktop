extends Node
class_name IslePlayerController
## Unified direct-control (WASD/Arrows + Sprint) & accurate click-to-walk (Layer 4|64 raycast)
## player controller running at process_priority = -10.

const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleTileNavScript = preload("res://scripts/isle/world/isle_tile_nav.gd")
const IsleTerrainChunksScript = preload("res://scripts/isle/world/isle_terrain_chunks.gd")
const IsleCameraRigScript = preload("res://scripts/isle/player/isle_camera_rig.gd")
const IsleEventBusScript = preload("res://scripts/isle/core/isle_event_bus.gd")
const IsleMotorScript = preload("res://scripts/isle/player/isle_motor.gd")

signal interact_requested(target_cell: Vector2i, facing_xz: Vector2)

var game: Node = null
var actor: ValleyResidentActor = null
var tile_map: IsleTileMapScript = null
var tile_nav: IsleTileNavScript = null
var terrain_chunks: IsleTerrainChunksScript = null
var camera_rig: IsleCameraRigScript = null
var event_bus: IsleEventBusScript = null
var motor: IsleMotorScript = IsleMotorScript.new()

var input_blocked: bool = false
var current_acre: Vector2i = Vector2i(-1, -1)
var allow_vault_nav: bool = false
var allow_ladder_nav: bool = false

var _nav_waypoints: Array[Vector3] = []
var _nav_wp_idx: int = 0
var _forced_input_xz: Vector2 = Vector2.ZERO
var _forced_running: bool = false


func _ready() -> void:
	process_priority = -10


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


func set_scripted_input(dir_xz: Vector2, running: bool = false) -> void:
	_forced_input_xz = dir_xz
	_forced_running = running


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


func cancel_click_walk() -> void:
	_nav_waypoints.clear()
	_nav_wp_idx = 0


func is_moving() -> bool:
	return not _nav_waypoints.is_empty() or _forced_input_xz.length_squared() > 0.001 \
		or Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_A) \
		or Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_D) \
		or Input.is_key_pressed(KEY_UP) or Input.is_key_pressed(KEY_DOWN) \
		or Input.is_key_pressed(KEY_LEFT) or Input.is_key_pressed(KEY_RIGHT)


func walk_to_world_point(world_pt: Vector3) -> bool:
	if actor == null or tile_nav == null:
		return false
	var res := tile_nav.find_path_world(actor.current_anchor_pos, world_pt, allow_vault_nav, allow_ladder_nav)
	if not bool(res.get("ok", false)):
		return false
	_nav_waypoints.clear()
	for wp in (res.get("waypoints", []) as Array):
		_nav_waypoints.append(wp as Vector3)
	_nav_wp_idx = 1 if _nav_waypoints.size() > 1 else 0
	return not _nav_waypoints.is_empty()


func raycast_terrain_from_screen(screen_pos: Vector2) -> Dictionary:
	## Fixes legacy y=0 plane cliff distortion: raycasts directly against terrain colliders (Layer 4|64).
	if game == null or actor == null or not actor.is_inside_tree():
		return {"ok": false}
	var cam: Camera3D = game.get("pixel_cam") as Camera3D
	if cam == null:
		return {"ok": false}
	var vp_pos := screen_pos
	if game.has_method("_window_to_subviewport_pos"):
		vp_pos = game.call("_window_to_subviewport_pos", screen_pos)
	var ro := cam.project_ray_origin(vp_pos)
	var rd := cam.project_ray_normal(vp_pos)
	var space := actor.get_world_3d().direct_space_state
	if space == null:
		return {"ok": false}
	var q := PhysicsRayQueryParameters3D.create(ro, ro + rd * 200.0, 4 | 64)
	var hit := space.intersect_ray(q)
	if hit.is_empty():
		return {"ok": false}
	var hp: Vector3 = hit["position"] as Vector3
	var cell := IsleTileMapScript.world_to_cell(hp.x, hp.z)
	return {"ok": true, "pos": hp, "cell": cell}


func _unhandled_input(event: InputEvent) -> void:
	if input_blocked or actor == null:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var ke := event as InputEventKey
		if ke.keycode == KEY_E or ke.keycode == KEY_SPACE or ke.keycode == KEY_ENTER:
			interact_requested.emit(get_facing_tile(), motor.facing_xz)
		elif ke.keycode == KEY_Q and camera_rig != null:
			camera_rig.toggle_sky_peek()
	elif event is InputEventMouseButton and event.pressed and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		var hit := raycast_terrain_from_screen((event as InputEventMouseButton).position)
		if bool(hit.get("ok", false)):
			walk_to_world_point(hit["pos"] as Vector3)


func _process(delta: float) -> void:
	if actor == null or tile_map == null or not is_instance_valid(actor):
		return
	var dir_xz := Vector2.ZERO
	var running := false
	if not input_blocked:
		if _forced_input_xz.length_squared() > 0.001:
			dir_xz = _forced_input_xz
			running = _forced_running
		else:
			if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT): dir_xz.x -= 1.0
			if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT): dir_xz.x += 1.0
			if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP): dir_xz.y -= 1.0
			if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN): dir_xz.y += 1.0
			running = Input.is_key_pressed(KEY_SHIFT)

	if dir_xz.length_squared() > 0.001:
		cancel_click_walk()
	elif not _nav_waypoints.is_empty():
		while _nav_wp_idx < _nav_waypoints.size():
			var wp := _nav_waypoints[_nav_wp_idx]
			var to_xz := Vector2(wp.x - actor.current_anchor_pos.x, wp.z - actor.current_anchor_pos.z)
			if to_xz.length() <= 0.24:
				_nav_wp_idx += 1
			else:
				dir_xz = to_xz.normalized()
				break
		if _nav_wp_idx >= _nav_waypoints.size():
			cancel_click_walk()

	# Project movement into camera yaw plane
	var yaw_rad := deg_to_rad(float(game.get("cam_yaw_deg"))) if game != null else 0.0
	var world_dir := Vector2.ZERO
	if dir_xz.length_squared() > 0.001:
		var n := dir_xz.normalized()
		if _nav_waypoints.is_empty():
			var r_v := Vector2(cos(yaw_rad), -sin(yaw_rad))
			var f_v := Vector2(sin(yaw_rad), cos(yaw_rad))
			world_dir = (r_v * n.x + f_v * n.y).normalized()
		else:
			world_dir = n

	motor.step(actor, tile_map, world_dir, running, delta)
	if camera_rig != null:
		camera_rig.set_move_direction_xz(world_dir)
	_update_current_acre(actor.current_anchor_pos)


func _update_current_acre(world_pos: Vector3) -> void:
	var c := IsleTileMapScript.world_to_cell(world_pos.x, world_pos.z)
	var a := IsleTileMapScript.cell_to_acre(c.x, c.y)
	if a != current_acre:
		current_acre = a
		if terrain_chunks != null:
			terrain_chunks.set_active_window(a, 1)
		if event_bus != null:
			event_bus.player_moved_acre.emit(a)
