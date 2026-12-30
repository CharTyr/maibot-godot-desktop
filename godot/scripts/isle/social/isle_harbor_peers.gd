extends Node
class_name IsleHarborPeers
## Remote Traveler Actor Pool & Performance Manager for Public Harbor ("海港").
## - Registers up to 98 remote peers immediately. Welcome actors and custom appearances
##   share a two-model frame budget, prioritizing peers in the local camera view.
## - Off-screen animation sleep: suspends bone/blink/rig updates for peers outside active camera frustum
##   while keeping lightweight logical waypoint interpolation ticking.
## - Real-time local blocklist enforcement: immediately strips custom VoxelPaintBook back to plain default,
##   clears & suppresses speech/murmur bubbles, and prevents future hydration until unblocked.
## - Synchronizes low-frequency pathfinding movement, side-by-side fishing (cast/hook/catch/cancel),
##   shared bench & furniture co-sitting, umbrellas, held tools, reactions, and click-to-passport cards.

const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleHarborGenScript = preload("res://scripts/isle/world/isle_harbor_gen.gd")
const IsleHarborIdentityScript = preload("res://scripts/isle/social/isle_harbor_identity.gd")
const IsleHarborNetClientScript = preload("res://scripts/isle/social/isle_harbor_net_client.gd")
const IsleItemModelForgeScript = preload("res://scripts/isle/world/isle_item_model_forge.gd")
const Seating = preload("res://scripts/isle/world/isle_seating.gd")
const VoxelPaintBookScript = preload("res://scripts/voxel_character/voxel_paint_book.gd")
const VoxelBridgeScript = preload("res://scripts/voxel_character/voxel_recipe_bridge.gd")
const ValleyResidentActorScript = preload("res://scripts/valley_resident_actor.gd")

const MAX_REMOTE_PEERS: int = 23
const HARD_MAX_REMOTE_PEERS: int = 98

signal peer_hydrated(fp_id: String)
signal zone_counts_changed(cafe_peer_count: int)
const MAX_HYDRATIONS_PER_FRAME: int = 2
const SPAWN_BUDGET_USEC := 2500
const MAX_HEARD_LINES_PER_PEER: int = 16
const WALK_SPEED_MPS: float = 3.9
const CATCHUP_SPEED_MPS: float = 5.8
const OFFSCREEN_MARGIN_M: float = 3.5

var max_remote_peers: int = MAX_REMOTE_PEERS

var kernel: Node = null
var net_client: Variant = null
var harbor_identity: IsleHarborIdentityScript = null
var harbor_excursion: Variant = null
var db: Variant = null
var catalog: ValleyCatalog = null

var peers_root: Node3D = null
var indoor_peers_root: Node3D = null
var _peers: Dictionary = {} # fp_id -> Dictionary state
var _spawn_queue := {} # fp_id -> pending peer state, updated by live events before first draw
var _hydration_queue: Array[String] = [] # fp_id waiting to apply downloaded VoxelPaintBook
var _plain_template_book: RefCounted = null
var _plain_template_recipe: Dictionary = {}
var _shared_books_by_hash: Dictionary = {} # appearance_hash -> immutable VoxelPaintBook (bounded LRU 48)
var _shared_books_lru: Array[String] = []
var _cam_pitch_deg: float = -28.5
var _cam_yaw_deg: float = 0.0
var _cam_angles_dirty: bool = true
var _last_emitted_cafe_count: int = -1

# Observability counters for automated performance regression checks
var last_frame_hydrated_count: int = 0
var max_single_frame_hydrated: int = 0
var hydration_order_log: Array[Dictionary] = []


func setup(p_kernel: Node, p_net: Variant, p_identity: IsleHarborIdentityScript, p_excursion: Variant, p_db: Variant, p_catalog: ValleyCatalog = null) -> void:
	kernel = p_kernel
	net_client = p_net
	harbor_identity = p_identity
	harbor_excursion = p_excursion
	db = p_db
	catalog = p_catalog


func set_room_capacity(cap: int) -> void:
	max_remote_peers = clampi(cap - 1, 1, HARD_MAX_REMOTE_PEERS)


func ensure_peers_root(parent_node: Node3D) -> Node3D:
	if peers_root != null and is_instance_valid(peers_root):
		if parent_node != null and peers_root.get_parent() != parent_node:
			if peers_root.get_parent() != null:
				peers_root.get_parent().remove_child(peers_root)
			parent_node.add_child(peers_root)
		return peers_root
	peers_root = Node3D.new()
	peers_root.name = "HarborPeersRoot"
	if parent_node != null:
		parent_node.add_child(peers_root)
	else:
		add_child(peers_root)
	return peers_root


static func normalize_zone(raw_zone: String) -> String:
	return IsleHarborNetClientScript.normalize_zone(raw_zone)


func get_local_zone() -> String:
	if kernel != null and is_instance_valid(kernel):
		if kernel.has_method("multiplayer_zone"):
			return kernel.multiplayer_zone()
		if kernel.has_method("is_in_harbor_cafe") and bool(kernel.call("is_in_harbor_cafe")):
			return "cafe"
		var ist: Variant = kernel.get("_interior_stage")
		if ist != null and is_instance_valid(ist) and bool(ist.get("is_active")) and String(ist.get("site_id")) == "cafe_shop":
			return "cafe"
	return "outdoors"


func get_zone_peer_count(zone_id: String) -> int:
	var target_z := normalize_zone(zone_id)
	var n := 0
	for pd_v in _peers.values():
		if normalize_zone(String((pd_v as Dictionary).get("zone", "outdoors"))) == target_z:
			n += 1
	return n


func _notify_zone_counts_changed(force: bool = false) -> void:
	var cnt := get_zone_peer_count("cafe")
	if force or cnt != _last_emitted_cafe_count:
		_last_emitted_cafe_count = cnt
		zone_counts_changed.emit(cnt)


func ensure_indoor_peers_root(stage_node: Node3D) -> Node3D:
	if indoor_peers_root != null and is_instance_valid(indoor_peers_root):
		if stage_node != null and indoor_peers_root.get_parent() != stage_node:
			if indoor_peers_root.get_parent() != null:
				indoor_peers_root.get_parent().remove_child(indoor_peers_root)
			stage_node.add_child(indoor_peers_root)
		return indoor_peers_root
	indoor_peers_root = Node3D.new()
	indoor_peers_root.name = "HarborIndoorPeersRoot"
	if stage_node != null:
		stage_node.add_child(indoor_peers_root)
	else:
		add_child(indoor_peers_root)
	return indoor_peers_root


func detach_indoor_peers_before_interior_exit() -> void:
	## P0 SAFETY: Evacuates ALL remote peer actors out of `interior_stage` BEFORE `interior_stage.exit()`
	## runs `_teardown_interior_nodes()`, guaranteeing ZERO peer ValleyResidentActors are ever freed!
	var fallback_parent: Node = peers_root if (peers_root != null and is_instance_valid(peers_root)) else self
	for pd_v in _peers.values():
		var pd := pd_v as Dictionary
		var act := _safe_actor(pd.get("actor", null))
		if act != null:
			var p := act.get_parent()
			if p != fallback_parent:
				if p != null:
					p.remove_child(act)
				fallback_parent.add_child(act)
			if normalize_zone(String(pd.get("zone", "outdoors"))) != "outdoors":
				pd["sleeping"] = true
				act.visible = false
				act.set_process(false)
				act.set_meta("harbor_sleeping", true)
				act.set_occlusion_hint(false)
				if act.voxel_rig != null:
					act.voxel_rig.visible = false
				act.clear_pixel_bubble()
	if indoor_peers_root != null and is_instance_valid(indoor_peers_root):
		if indoor_peers_root.get_parent() != null:
			indoor_peers_root.get_parent().remove_child(indoor_peers_root)
		indoor_peers_root.queue_free()
	indoor_peers_root = null


func _parent_root_for_zone(zone_id: String) -> Node:
	if zone_id != "outdoors" and get_local_zone() == zone_id and indoor_peers_root != null and is_instance_valid(indoor_peers_root):
		return indoor_peers_root
	return peers_root if (peers_root != null and is_instance_valid(peers_root)) else self


func _zone_coords_to_world(zone_id: String, cx: float, cz: float) -> Vector3:
	if zone_id != "outdoors":
		var wp := Vector3(clampf(cx, -14.5, 14.5), 0.0, clampf(cz, -11.5, 11.5))
		if get_local_zone() == zone_id and kernel != null and is_instance_valid(kernel):
			var ist: Variant = kernel.get("_interior_stage")
			if ist != null and is_instance_valid(ist) and bool(ist.get("is_active")):
				var walk_v: Variant = ist.get("walk")
				if walk_v != null and walk_v.has_method("clamp_to_nearest_walkable"):
					wp = walk_v.call("clamp_to_nearest_walkable", wp) as Vector3
		return wp
	return grid_to_world(_get_harbor_map(), cx, cz)


func _sync_peer_zone_parent_and_visibility(pd: Dictionary) -> void:
	var pz := normalize_zone(String(pd.get("zone", "outdoors")))
	var lz := get_local_zone()
	var same_zone := (pz == lz)
	if pz != "outdoors":
		_clear_peer_fishing_visuals(pd)
		pd["fish_phase"] = "idle"
	var act := _safe_actor(pd.get("actor", null))
	if act == null:
		return
	var want_parent := _parent_root_for_zone(pz)
	if act.get_parent() != want_parent:
		if act.get_parent() != null:
			act.get_parent().remove_child(act)
		want_parent.add_child(act)
	if not same_zone:
		pd["sleeping"] = true
		act.visible = false
		act.set_process(false)
		act.set_meta("harbor_sleeping", true)
		act.set_occlusion_hint(false)
		if act.voxel_rig != null:
			act.voxel_rig.visible = false
		act.clear_pixel_bubble()
	else:
		act.visible = true
		if lz != "outdoors":
			act.set_occlusion_hint(false)
		var wp: Vector3 = pd["world_pos"] as Vector3
		act.position = wp
		act.current_anchor_pos = wp


func refresh_for_local_zone() -> void:
	## Synchronizes all remote peers after local Hero switches between Harbor outdoors and `"潮音咖啡馆"`.
	var lz := get_local_zone()
	for pd_v in _peers.values():
		var pd := pd_v as Dictionary
		var pz := normalize_zone(String(pd.get("zone", "outdoors")))
		pd["world_pos"] = _zone_coords_to_world(pz, float(pd.get("cx", 0.0)), float(pd.get("cz", 0.0)))
		_sync_peer_zone_parent_and_visibility(pd)
		if pz == lz:
			_apply_peer_equipment_and_seat(pd)
	update_visibility_sleep()
	if kernel != null and is_instance_valid(kernel):
		var uir: Variant = kernel.get("ui_root")
		if uir != null and is_instance_valid(uir):
			var wbo: Variant = uir.get("world_bubble_overlay")
			if wbo != null and wbo.has_method("notify_actors_changed"):
				wbo.call("notify_actors_changed")


func clear_all_peers(notify := true) -> void:
	for fp_k in _peers.keys():
		var pd := _peers[fp_k] as Dictionary
		_dispose_peer_visuals(pd)
	_peers.clear()
	_spawn_queue.clear()
	_hydration_queue.clear()
	last_frame_hydrated_count = 0
	max_single_frame_hydrated = 0
	hydration_order_log.clear()
	if notify:
		_notify_zone_counts_changed()


func get_peer_count() -> int:
	return _peers.size()


func has_peer(fp_id: String) -> bool:
	return _peers.has(fp_id.strip_edges().to_lower())


func get_peer_state(fp_id: String) -> Dictionary:
	var key := fp_id.strip_edges().to_lower()
	if not _peers.has(key):
		return {}
	var pd := _peers[key] as Dictionary
	return {
		"fp_id": String(pd["fp_id"]),
		"name": String(pd["name"]),
		"home": String(pd["home"]),
		"title": String(pd["title"]),
		"is_lake": bool(pd["is_lake"]),
		"appearance_hash": String(pd["appearance_hash"]),
		"hydrated_hash": String(pd["hydrated_hash"]),
		"is_custom_hydrated": bool(pd["is_custom_hydrated"]),
		"zone": normalize_zone(String(pd.get("zone", "outdoors"))),
		"cx": float(pd["cx"]),
		"cz": float(pd["cz"]),
		"seat_uid": String(pd["seat_uid"]),
		"umbrella_id": String(pd["umbrella_id"]),
		"held_tool": String(pd["held_tool"]),
		"in_grace": bool(pd["in_grace"]),
		"sleeping": bool(pd["sleeping"]),
		"fish_phase": String(pd["fish_phase"]),
	}


static func _safe_actor(v: Variant) -> ValleyResidentActor:
	if v != null and is_instance_valid(v) and v is ValleyResidentActor:
		return v as ValleyResidentActor
	return null


static func _safe_node3d(v: Variant) -> Node3D:
	if v != null and is_instance_valid(v) and v is Node3D:
		return v as Node3D
	return null


static func _safe_mesh_inst(v: Variant) -> MeshInstance3D:
	if v != null and is_instance_valid(v) and v is MeshInstance3D:
		return v as MeshInstance3D
	return null


func get_peer_home_name(fp_id: String) -> String:
	var key := fp_id.strip_edges().to_lower()
	if _peers.has(key):
		return String((_peers[key] as Dictionary).get("home", ""))
	return ""


func stand_up_peers_on_furniture(furn_uid: String) -> int:
	## P1-4: Cleanly stands up any remote peers seated on a removed/stowed Harbor furniture item.
	var clean_u := furn_uid.strip_edges()
	if clean_u.is_empty():
		return 0
	var prefix := "furn:%s:" % clean_u
	var stood := 0
	for pd_v in _peers.values():
		var pd := pd_v as Dictionary
		if String(pd.get("seat_uid", "")).begins_with(prefix):
			pd["seat_uid"] = ""
			var act := _safe_actor(pd.get("actor", null))
			if act != null and act.is_seated_or_seating():
				act.clear_activity_posture()
				act.stand_up_to(pd["world_pos"] as Vector3, true)
				act.begin_driven_control()
			stood += 1
	return stood


func get_all_peer_actors() -> Array[ValleyResidentActor]:
	var out: Array[ValleyResidentActor] = []
	for pd_v in _peers.values():
		var pd := pd_v as Dictionary
		var act := _safe_actor(pd.get("actor", null))
		if act != null:
			out.append(act)
	return out


func get_awake_peer_count() -> int:
	var n := 0
	for pd_v in _peers.values():
		if not bool((pd_v as Dictionary).get("sleeping", false)):
			n += 1
	return n


func get_sleeping_peer_count() -> int:
	var n := 0
	for pd_v in _peers.values():
		if bool((pd_v as Dictionary).get("sleeping", false)):
			n += 1
	return n


func get_occlusion_enabled_peer_count() -> int:
	var n := 0
	for pd_v in _peers.values():
		var act := _safe_actor((pd_v as Dictionary).get("actor", null))
		if act != null and act.voxel_rig != null and bool(act.voxel_rig.get("_occlusion_enabled")):
			n += 1
	return n


func is_peer_sleeping(fp_id: String) -> bool:
	var key := fp_id.strip_edges().to_lower()
	if not _peers.has(key):
		return false
	return bool((_peers[key] as Dictionary).get("sleeping", false))


func is_seat_occupied_by_peer(seat_uid: String) -> bool:
	if seat_uid.is_empty():
		return false
	for pd_v in _peers.values():
		if String((pd_v as Dictionary).get("seat_uid", "")) == seat_uid:
			return true
	return false


func sync_camera_angles(pitch_deg: float, yaw_deg: float) -> void:
	if not _cam_angles_dirty and is_equal_approx(pitch_deg, _cam_pitch_deg) and is_equal_approx(yaw_deg, _cam_yaw_deg):
		return
	_cam_angles_dirty = false
	_cam_pitch_deg = pitch_deg
	_cam_yaw_deg = yaw_deg
	for pd_v in _peers.values():
		var pd := pd_v as Dictionary
		if bool(pd.get("sleeping", false)):
			continue
		var act := _safe_actor(pd.get("actor", null))
		if act != null:
			act.sync_to_camera(pitch_deg, yaw_deg)


static func grid_to_world(amap: Variant, gx: float, gz: float) -> Vector3:
	var wx := IsleTileMapScript.ORIGIN_X + (gx + 0.5) * IsleTileMapScript.TILE_SIZE_M
	var wz := IsleTileMapScript.ORIGIN_Z + (gz + 0.5) * IsleTileMapScript.TILE_SIZE_M
	var wy := 0.0
	if amap != null and amap.has_method("world_surface_y"):
		wy = float(amap.call("world_surface_y", wx, wz))
	return Vector3(wx, wy, wz)


static func world_to_grid(wp: Vector3) -> Vector2:
	var gx := clampf((wp.x - IsleTileMapScript.ORIGIN_X) / IsleTileMapScript.TILE_SIZE_M - 0.5, 0.0, float(IsleTileMapScript.WIDTH - 1))
	var gz := clampf((wp.z - IsleTileMapScript.ORIGIN_Z) / IsleTileMapScript.TILE_SIZE_M - 0.5, 0.0, float(IsleTileMapScript.HEIGHT - 1))
	return Vector2(gx, gz)


func _is_blocked(fp_id: String) -> bool:
	return harbor_identity != null and harbor_identity.is_blocked(fp_id)


func _get_harbor_map() -> IsleTileMapScript:
	if kernel != null and kernel.has_method("is_home_multiplayer") and kernel.is_home_multiplayer():
		return kernel.tile_map
	if harbor_excursion != null:
		return harbor_excursion.get("harbor_map") as IsleTileMapScript
	return null


func _get_harbor_nav() -> RefCounted:
	if kernel != null and kernel.has_method("is_home_multiplayer") and kernel.is_home_multiplayer():
		return kernel.tile_nav
	if harbor_excursion != null:
		return harbor_excursion.get("harbor_nav") as RefCounted
	return null


func _ensure_plain_default_book() -> RefCounted:
	if _plain_template_book == null:
		_plain_template_book = VoxelBridgeScript.book_for_builtin("clover")
		_plain_template_book.set_meta("_shared_tex_key", "plain_clover")
		_plain_template_recipe = VoxelBridgeScript.default_maimai_recipe()
	return _plain_template_book


func _clone_plain_default_book() -> RefCounted:
	## Remote peers never mutate their plain VoxelPaintBook in-place (hydration/blocking replaces voxel_book),
	## so sharing the immutable template + its GPU ImageTexture bundle avoids 60x snapshot/restore & VRAM bloat.
	return _ensure_plain_default_book()


func _apply_plain_default_book(pd: Dictionary) -> void:
	var act := _safe_actor(pd.get("actor", null))
	pd["hydrated_hash"] = ""
	pd["is_custom_hydrated"] = false
	pd["paint_book_dict"] = {}
	if act != null:
		var plain := _clone_plain_default_book()
		act.voxel_book = plain
		if act.voxel_rig != null:
			act.voxel_rig.apply_book(plain)
		act._rig_dirty = true
		act._rig_pose_synced_once = false
		act.appearance_revision += 1
		if act.is_seated_or_seating() or not bool(pd.get("sleeping", false)):
			act._sync_voxel_rig(0.0, true)
			if bool(pd.get("sleeping", false)) and act.voxel_rig != null:
				act.voxel_rig.visible = false


func sync_initial_peers(peers_list: Array) -> void:
	clear_all_peers(false)
	for peer in peers_list:
		if peer is Dictionary:
			_register_peer(peer, true)
	update_visibility_sleep()
	_notify_zone_counts_changed()


func add_or_update_peer(p_dict: Dictionary) -> Dictionary:
	return _register_peer(p_dict, false)


func _register_peer(p_dict: Dictionary, batch: bool) -> Dictionary:
	var fp := String(p_dict.get("fp_id", "")).strip_edges().to_lower()
	if fp.is_empty():
		return {}
	if harbor_identity != null and fp == harbor_identity.fp_id:
		return {}
	var is_new := not _peers.has(fp)
	if is_new and _peers.size() >= max_remote_peers:
		return {}

	var zone_id := normalize_zone(String(p_dict.get("zone", "outdoors")))
	var cx := float(p_dict.get("cx", 0.0 if zone_id != "outdoors" else 56.0))
	var cz := float(p_dict.get("cz", 8.6 if zone_id != "outdoors" else 73.0))
	var tx := float(p_dict.get("tx", cx))
	var tz := float(p_dict.get("tz", cz))
	var wp := _zone_coords_to_world(zone_id, cx, cz)

	var pd: Dictionary
	if is_new:
		pd = {
			"fp_id": fp,
			"name": String(p_dict.get("name", "旅人")),
			"home": String(p_dict.get("home", "麦谷")),
			"title": String(p_dict.get("title", "")),
			"is_lake": bool(p_dict.get("is_lake", false)),
			"appearance_hash": String(p_dict.get("appearance_hash", "")),
			"profile": (p_dict.get("profile", {}) as Dictionary).duplicate(true) if (p_dict.get("profile") is Dictionary) else {},
			"zone": zone_id,
			"cx": cx,
			"cz": cz,
			"tx": tx,
			"tz": tz,
			"world_pos": wp,
			"waypoints": [] as Array[Vector3],
			"wp_idx": 0,
			"facing_xz": Vector2(0.0, 1.0),
			"seat_uid": String(p_dict.get("seat_uid", "")),
			"umbrella_id": String(p_dict.get("umbrella_id", "")),
			"held_tool": String(p_dict.get("held_tool", "")),
			"in_grace": bool(p_dict.get("in_grace", false)),
			"grace_until_ms": int(p_dict.get("grace_until_ms", 0)),
			"sleeping": false,
			"hydrated_hash": "",
			"is_custom_hydrated": false,
			"paint_book_dict": {},
			"actor": null,
			"bobber_node": null,
			"fish_line_mi": null,
			"fish_phase": "idle",
			"fish_water_pos": Vector3.ZERO,
			"heard_lines": [] as Array[Dictionary],
		}
		_peers[fp] = pd
		if batch:
			_spawn_queue[fp] = pd
		else:
			pd.actor = _spawn_peer_actor(fp, wp, zone_id)
	else:
		pd = _peers[fp] as Dictionary
		pd["name"] = String(p_dict.get("name", pd["name"]))
		pd["home"] = String(p_dict.get("home", pd["home"]))
		pd["title"] = String(p_dict.get("title", pd["title"]))
		pd["is_lake"] = bool(p_dict.get("is_lake", pd["is_lake"]))
		pd["in_grace"] = bool(p_dict.get("in_grace", false))
		pd["grace_until_ms"] = int(p_dict.get("grace_until_ms", 0))
		if p_dict.has("zone"):
			pd["zone"] = zone_id
			pd["cx"] = cx
			pd["cz"] = cz
			pd["tx"] = tx
			pd["tz"] = tz
			pd["world_pos"] = wp
			(pd["waypoints"] as Array).clear()
			pd["wp_idx"] = 0
		if p_dict.has("appearance_hash"):
			pd["appearance_hash"] = String(p_dict.get("appearance_hash", ""))
		if p_dict.has("seat_uid"):
			pd["seat_uid"] = String(p_dict.get("seat_uid", ""))
		if p_dict.has("umbrella_id"):
			pd["umbrella_id"] = String(p_dict.get("umbrella_id", ""))
		if p_dict.has("held_tool"):
			pd["held_tool"] = String(p_dict.get("held_tool", ""))

	if not batch:
		_sync_peer_zone_parent_and_visibility(pd)
		if pd.zone == get_local_zone():
			_apply_peer_equipment_and_seat(pd)
		update_visibility_sleep(null, [pd])
		_notify_zone_counts_changed()
		if _is_blocked(fp):
			_apply_plain_default_book(pd)
		else:
			_request_or_enqueue_hydration(fp, String(pd.appearance_hash).strip_edges().to_lower())

	# Record encounter objectively in Harbor excursion (without writing to villagers.documents)
	if harbor_excursion != null and harbor_excursion.has_method("record_harbor_acquaintance") and not _is_blocked(fp):
		harbor_excursion.call("record_harbor_acquaintance", fp, String(pd["name"]), String(pd["home"]), bool(pd["is_lake"]), false)

	return pd


func step_spawn_budget(focus: Vector3, cam: Camera3D = null) -> int:
	var deadline := Time.get_ticks_usec() + SPAWN_BUDGET_USEC
	var spawned := 0
	var zone := get_local_zone()
	var limit := MAX_HYDRATIONS_PER_FRAME if _hydration_queue.is_empty() else 1
	while spawned < limit and not _spawn_queue.is_empty():
		var best := ""
		var best_rank := 3
		var best_dist := INF
		for key in _spawn_queue:
			var candidate: Dictionary = _spawn_queue[key]
			var rank := 2 if candidate.zone != zone else (1 if candidate.sleeping else 0)
			var pos: Vector3 = candidate.world_pos
			var dist := Vector2(pos.x - focus.x, pos.z - focus.z).length_squared()
			if rank < best_rank or (rank == best_rank and dist < best_dist):
				best = key
				best_rank = rank
				best_dist = dist
		var pd: Dictionary = _spawn_queue[best]
		_spawn_queue.erase(best)
		pd.actor = _spawn_peer_actor(best, pd.world_pos, pd.zone)
		_sync_peer_zone_parent_and_visibility(pd)
		if pd.zone == zone:
			_apply_peer_equipment_and_seat(pd)
			if pd.has("pending_fish"):
				apply_peer_fish(pd.pending_fish)
		pd.erase("pending_fish")
		update_visibility_sleep(cam, [pd])
		_request_or_enqueue_hydration(best, String(pd.appearance_hash).strip_edges().to_lower())
		spawned += 1
		if Time.get_ticks_usec() >= deadline:
			break
	return spawned


func _spawn_peer_actor(fp_id: String, world_pos: Vector3, zone_id: String = "outdoors") -> ValleyResidentActor:
	var act: ValleyResidentActor = ValleyResidentActorScript.new()
	act.name = "HarborPeer_%s" % fp_id
	act.char_id = fp_id
	var use_hud_bubbles := false
	if kernel != null and is_instance_valid(kernel):
		var uir: Variant = kernel.get("ui_root")
		if uir != null and is_instance_valid(uir) and uir.get("world_bubble_overlay") != null:
			use_hud_bubbles = true
	act.hud_bubble_delegate = use_hud_bubbles
	var parent_r: Node = _parent_root_for_zone(zone_id)
	parent_r.add_child(act)
	act._ensure_scene_nodes_built()
	var plain_book := _clone_plain_default_book()
	act.voxel_book = plain_book
	if act.voxel_rig != null:
		act.voxel_rig.apply_book(plain_book)
	act._finalize_initial_pose(world_pos, {}, _cam_pitch_deg, _cam_yaw_deg, false)
	act.begin_driven_control()
	act.apply_driven_motion(world_pos, Vector2(0.0, 1.0), 0.0, 0.0)
	act.set_occlusion_hint(false)
	if use_hud_bubbles:
		var uir2: Variant = kernel.get("ui_root")
		var wbo: Variant = uir2.get("world_bubble_overlay") if uir2 != null else null
		if wbo != null and wbo.has_method("notify_actors_changed"):
			wbo.call("notify_actors_changed")
	return act


func _dispose_peer_visuals(pd: Dictionary) -> void:
	_clear_peer_fishing_visuals(pd)
	var act := _safe_actor(pd.get("actor", null))
	if act != null:
		act.queue_free()
	pd["actor"] = null


func mark_peer_grace(fp_id: String, grace_until_ms: int) -> void:
	var key := fp_id.strip_edges().to_lower()
	if not _peers.has(key):
		return
	var pd := _peers[key] as Dictionary
	pd["in_grace"] = true
	pd["grace_until_ms"] = grace_until_ms
	(pd["waypoints"] as Array).clear()


func remove_peer(fp_id: String) -> void:
	var key := fp_id.strip_edges().to_lower()
	_hydration_queue.erase(key)
	_spawn_queue.erase(key)
	if not _peers.has(key):
		return
	var pd := _peers[key] as Dictionary
	_dispose_peer_visuals(pd)
	_peers.erase(key)
	_notify_zone_counts_changed()


func apply_peer_move(msg: Dictionary) -> void:
	var fp := String(msg.get("fp_id", "")).strip_edges().to_lower()
	if not _peers.has(fp):
		return
	var pd := _peers[fp] as Dictionary
	var prev_zone := normalize_zone(String(pd.get("zone", "outdoors")))
	var next_zone := normalize_zone(String(msg.get("zone", prev_zone))) if msg.has("zone") else prev_zone
	var zone_changed := (next_zone != prev_zone)
	pd["zone"] = next_zone

	var cx := float(msg.get("cx", pd["cx"]))
	var cz := float(msg.get("cz", pd["cz"]))
	var tx := float(msg.get("tx", cx))
	var tz := float(msg.get("tz", cz))
	pd["cx"] = cx
	pd["cz"] = cz
	pd["tx"] = tx
	pd["tz"] = tz
	pd["in_grace"] = false

	if zone_changed:
		pd["seat_uid"] = ""
		_clear_peer_fishing_visuals(pd)
		pd["fish_phase"] = "idle"
		var snap_wp := _zone_coords_to_world(next_zone, cx, cz)
		pd["world_pos"] = snap_wp
		pd["waypoints"] = [] as Array[Vector3]
		pd["wp_idx"] = 0
		var act_z := _safe_actor(pd.get("actor", null))
		if act_z != null and act_z.is_seated_or_seating():
			act_z.clear_activity_posture()
			act_z.stand_up_to(snap_wp, true)
			act_z.begin_driven_control()
		_sync_peer_zone_parent_and_visibility(pd)
		if next_zone == get_local_zone():
			_apply_peer_equipment_and_seat(pd)
			update_visibility_sleep(null, [pd])
		_notify_zone_counts_changed()

	var amap := _get_harbor_map()
	var hnav := _get_harbor_nav()
	var cur_wp: Vector3 = pd["world_pos"] as Vector3
	var dst_wp_chk := _zone_coords_to_world(next_zone, tx, tz)
	var move_dist_m := Vector2(dst_wp_chk.x - cur_wp.x, dst_wp_chk.z - cur_wp.z).length()
	if move_dist_m > 0.65 and String(pd.get("fish_phase", "idle")) not in ["", "idle"]:
		_clear_peer_fishing_visuals(pd)
		pd["fish_phase"] = "idle"
	var explicit_clear_seat := msg.has("seat_uid") and String(msg.get("seat_uid", "")).strip_edges().is_empty()
	var stand_thresh_m := 0.35 if next_zone != "outdoors" else 0.65
	if not String(pd.get("seat_uid", "")).is_empty() or explicit_clear_seat:
		if explicit_clear_seat or move_dist_m > stand_thresh_m:
			pd["seat_uid"] = ""
			var act_s := _safe_actor(pd.get("actor", null))
			if act_s != null:
				if act_s.occupied_socket_uid.begins_with("stage:"):
					act_s.occupied_socket_uid = ""
				if act_s.is_seated_or_seating():
					act_s.clear_activity_posture()
					act_s.stand_up_to(cur_wp, true)
					act_s.begin_driven_control()

	# Build smooth walkable waypoint path (indoor meter walk for "cafe", Harbor navmesh for "outdoors")
	var target_wp := dst_wp_chk
	var wire_wps_v: Variant = msg.get("waypoints", [])
	var has_wire_wps := (wire_wps_v is Array) and not (wire_wps_v as Array).is_empty()
	var jump_dist_m := move_dist_m
	var snap_thresh := 12.0 if next_zone != "outdoors" else 24.0
	if (not has_wire_wps and jump_dist_m > snap_thresh) or (zone_changed and move_dist_m <= 0.12):
		pd["cx"] = tx
		pd["cz"] = tz
		pd["world_pos"] = target_wp
		pd["waypoints"] = [] as Array[Vector3]
		pd["wp_idx"] = 0
		var act_snap := _safe_actor(pd.get("actor", null))
		if act_snap != null:
			act_snap.current_anchor_pos = target_wp
			act_snap.position = target_wp
			if not act_snap.is_seated_or_seating() and next_zone == get_local_zone():
				act_snap.apply_driven_motion(target_wp, pd["facing_xz"] as Vector2, 0.0, 0.0)
		return
	var path_wps: Array[Vector3] = []
	if next_zone != "outdoors":
		if has_wire_wps:
			for item in (wire_wps_v as Array):
				if item is Array and (item as Array).size() >= 2:
					path_wps.append(_zone_coords_to_world(next_zone, float((item as Array)[0]), float((item as Array)[1])))
		if path_wps.is_empty() and get_local_zone() == next_zone and kernel != null and is_instance_valid(kernel):
			var ist: Variant = kernel.get("_interior_stage")
			if ist != null and is_instance_valid(ist) and bool(ist.get("is_active")):
				var walk_v: Variant = ist.get("walk")
				if walk_v != null and walk_v.has_method("find_path_world"):
					var ir: Dictionary = walk_v.call("find_path_world", cur_wp, target_wp) as Dictionary
					if bool(ir.get("ok", false)):
						for wv_i in (ir.get("waypoints", []) as Array):
							if wv_i is Vector3:
								path_wps.append(wv_i as Vector3)
		if path_wps.is_empty():
			path_wps.append(target_wp)
	else:
		if hnav != null and hnav.has_method("find_path_world"):
			var nav_r: Dictionary = hnav.call("find_path_world", cur_wp, target_wp, false, true) as Dictionary
			if bool(nav_r.get("ok", false)):
				var raw_wps: Array = nav_r.get("waypoints", []) as Array
				for wv in raw_wps:
					if wv is Vector3:
						path_wps.append(wv as Vector3)
		if path_wps.is_empty():
			if has_wire_wps:
				for item in (wire_wps_v as Array):
					if item is Array and (item as Array).size() >= 2:
						path_wps.append(grid_to_world(amap, float((item as Array)[0]), float((item as Array)[1])))
			if path_wps.is_empty():
				path_wps.append(target_wp)
	pd["waypoints"] = path_wps
	pd["wp_idx"] = 1 if path_wps.size() > 1 else 0


func apply_peer_state(msg: Dictionary) -> void:
	var fp := String(msg.get("fp_id", "")).strip_edges().to_lower()
	if not _peers.has(fp):
		return
	var pd := _peers[fp] as Dictionary
	var prev_zone := normalize_zone(String(pd.get("zone", "outdoors")))
	var zone_changed := false
	if msg.has("zone"):
		var next_zone := normalize_zone(String(msg.get("zone", prev_zone)))
		if next_zone != prev_zone:
			zone_changed = true
			pd["zone"] = next_zone
			(pd["waypoints"] as Array).clear()
			pd["wp_idx"] = 0
	var cur_zone := normalize_zone(String(pd.get("zone", "outdoors")))
	if msg.has("cx") or msg.has("cz"):
		var ncx := float(msg.get("cx", pd["cx"]))
		var ncz := float(msg.get("cz", pd["cz"]))
		pd["cx"] = ncx
		pd["cz"] = ncz
		pd["tx"] = ncx
		pd["tz"] = ncz
		pd["world_pos"] = _zone_coords_to_world(cur_zone, ncx, ncz)
	if msg.has("seat_uid"):
		pd["seat_uid"] = String(msg.get("seat_uid", ""))
		if not String(pd["seat_uid"]).is_empty() and String(pd.get("fish_phase", "idle")) not in ["", "idle"]:
			_clear_peer_fishing_visuals(pd)
			pd["fish_phase"] = "idle"
	if msg.has("umbrella_id"):
		pd["umbrella_id"] = String(msg.get("umbrella_id", ""))
	if msg.has("held_tool"):
		pd["held_tool"] = String(msg.get("held_tool", ""))
		if not String(pd["held_tool"]).contains("rod") and String(pd.get("fish_phase", "idle")) in ["cast", "hook"]:
			_clear_peer_fishing_visuals(pd)
			pd["fish_phase"] = "idle"
	if msg.has("appearance_hash"):
		var next_ah := String(msg.get("appearance_hash", "")).strip_edges().to_lower()
		if next_ah != String(pd.get("appearance_hash", "")):
			pd["appearance_hash"] = next_ah
			if not _is_blocked(fp) and not next_ah.is_empty():
				_request_or_enqueue_hydration(fp, next_ah)
	if zone_changed:
		_sync_peer_zone_parent_and_visibility(pd)
		_notify_zone_counts_changed()
	if cur_zone == get_local_zone():
		_apply_peer_equipment_and_seat(pd)
		if zone_changed:
			update_visibility_sleep(null, [pd])
		var reaction := String(msg.get("reaction", "")).strip_edges()
		if not reaction.is_empty() and not _is_blocked(fp):
			var act := _safe_actor(pd.get("actor", null))
			if act != null:
				act.show_pixel_bubble(reaction, "", 2.4)


func _apply_peer_equipment_and_seat(pd: Dictionary) -> void:
	var act := _safe_actor(pd.get("actor", null))
	if act == null:
		return
	var pz := normalize_zone(String(pd.get("zone", "outdoors")))
	var seat_uid := String(pd.get("seat_uid", "")).strip_edges()
	if seat_uid.begins_with("stage:") and pz == "outdoors":
		var stage_info := IsleHarborGenScript.resolve_photo_stage_slot(seat_uid)
		if not stage_info.is_empty():
			(pd["waypoints"] as Array).clear()
			var stage_wp: Vector3 = stage_info["world_pos"] as Vector3
			pd["world_pos"] = stage_wp
			pd["facing_xz"] = Vector2(0.0, 1.0)
			if act.is_seated_or_seating():
				act.clear_activity_posture()
				act.stand_up_to(stage_wp, true)
			act.occupied_socket_uid = seat_uid
			act.position = stage_wp
			act.current_anchor_pos = stage_wp
			act.begin_driven_control()
			act.apply_driven_motion(stage_wp, Vector2(0.0, 1.0), 0.0, 0.0)
			if bool(pd.get("sleeping", false)) and act.voxel_rig != null:
				act.voxel_rig.visible = false
	elif not seat_uid.is_empty():
		var seat_info := _resolve_harbor_seat_uid(seat_uid, pz)
		if not seat_info.is_empty():
			(pd["waypoints"] as Array).clear()
			var anc: Vector3 = seat_info.get("anchor_pos", pd["world_pos"]) as Vector3
			pd["world_pos"] = anc
			act.sit_at_socket(seat_info, true)
			act.set_activity_posture("sitting")
			if bool(pd.get("sleeping", false)) and act.voxel_rig != null:
				act.voxel_rig.visible = false
	else:
		var was_on_stage := act.occupied_socket_uid.begins_with("stage:")
		if was_on_stage:
			act.occupied_socket_uid = ""
			var ground_wp := _zone_coords_to_world(pz, float(pd.get("cx", 56.0)), float(pd.get("cz", 58.0)))
			pd["world_pos"] = ground_wp
			act.position = ground_wp
			act.current_anchor_pos = ground_wp
			if not act.is_seated_or_seating():
				act.begin_driven_control()
				act.apply_driven_motion(ground_wp, pd.get("facing_xz", Vector2(0.0, 1.0)) as Vector2, 0.0, 0.0)
				if bool(pd.get("sleeping", false)) and act.voxel_rig != null:
					act.voxel_rig.visible = false
		if act.is_seated_or_seating():
			act.clear_activity_posture()
			act.stand_up_to(pd["world_pos"] as Vector3, true)
			act.begin_driven_control()

	# Equip umbrella (outdoors only) or held tool / coffee cup
	if catalog != null:
		var umb := String(pd.get("umbrella_id", "")).strip_edges() if pz == "outdoors" else ""
		var held := String(pd.get("held_tool", "")).strip_edges()
		var want_prop := ""
		if not umb.is_empty():
			want_prop = "umbrella"
		elif not held.is_empty():
			want_prop = IsleItemModelForgeScript.resolve_handheld_prop_id(held, db)
			if want_prop.is_empty():
				want_prop = held
		if act.equipped_prop_id != want_prop:
			act.equip_handheld_prop(catalog, want_prop)


func _resolve_harbor_seat_uid(seat_uid: String, zone_id: String = "outdoors") -> Dictionary:
	var parts := seat_uid.split(":")
	# Indoor Harbor cafe seats: "cafe:<furn_uid>:<slot_idx>"
	if (parts.size() >= 2 and parts[0] == "cafe") or zone_id != "outdoors":
		if get_local_zone() != zone_id or kernel == null or not is_instance_valid(kernel):
			return {}
		var ist: Variant = kernel.get("_interior_stage")
		if ist == null or not is_instance_valid(ist) or not bool(ist.get("is_active")):
			return {}
		if zone_id != "cafe":
			parts = seat_uid.trim_prefix(zone_id + ":").split(":")
		var f_uid := parts[1] if (parts.size() >= 2 and parts[0] == "cafe") else parts[0]
		var f_slot := int(parts[2]) if (parts.size() >= 3 and parts[2].is_valid_int()) else (int(parts[1]) if (parts.size() >= 2 and parts[0] != "cafe" and parts[1].is_valid_int()) else 0)
		var entry: Dictionary = ist.call("get_furniture_entry", f_uid) as Dictionary
		if entry.is_empty():
			return {}
		var origin: Vector3 = entry.get("world_pos", Vector3.ZERO) as Vector3
		var rot_deg := float(entry.get("rot", 0))
		var iid := String(entry.get("id", ""))
		var seat := Seating.resolve(db, catalog, iid, f_uid, origin, rot_deg, origin, f_slot, 1.14)
		seat["socket_uid"] = "%s:%s:%d" % [zone_id, f_uid, int(seat.get("slot", f_slot))]
		return seat

	var amap := _get_harbor_map()
	if amap == null:
		return {}
	var placements: Dictionary = amap.get("placements") as Dictionary
	if placements.is_empty():
		return {}
	# Expected formats: "furn:<uid>:<slot>" or "hb:<pid>:<slot>" or "<pid>:<slot>"
	var pid_cand := ""
	var slot_idx := 0
	if parts.size() >= 3 and parts[0] == "furn":
		var furn_uid := parts[1]
		slot_idx = int(parts[2]) if parts[2].is_valid_int() else 0
		pid_cand = "hb_sh_%s" % furn_uid
		if not placements.has(pid_cand):
			pid_cand = furn_uid
	elif parts.size() >= 3 and parts[0] == "hb":
		pid_cand = parts[1]
		slot_idx = int(parts[2]) if parts[2].is_valid_int() else 0
	elif parts.size() >= 2:
		pid_cand = parts[0]
		slot_idx = int(parts[1]) if parts[1].is_valid_int() else 0
	else:
		pid_cand = seat_uid
	if not placements.has(pid_cand):
		return {}
	var pl := placements[pid_cand] as Dictionary
	var center: Vector3 = amap.call("cell_center_world", int(pl.get("cx", 0)), int(pl.get("cz", 0))) as Vector3
	center += Vector3(maxi(1, int(pl.get("w", 1))) - 1, 0, maxi(1, int(pl.get("h", 1))) - 1) * IsleTileMapScript.TILE_SIZE_M * 0.5
	center.y = float(amap.call("world_surface_y", center.x, center.z))
	return Seating.resolve(db, catalog, String(pl.get("item_id", "")), pid_cand, center, float(pl.get("rot", 0)), center, slot_idx, 1.18)


func apply_peer_fish(msg: Dictionary) -> void:
	var fp := String(msg.get("fp_id", "")).strip_edges().to_lower()
	if not _peers.has(fp):
		return
	var pd := _peers[fp] as Dictionary
	var act := _safe_actor(pd.get("actor", null))
	var phase := String(msg.get("phase", "idle")).strip_edges().to_lower()
	if phase == "cancel":
		phase = "idle"
	pd["fish_phase"] = phase
	if act == null:
		if phase == "idle":
			pd.erase("pending_fish")
		else:
			pd.pending_fish = msg.duplicate()
		return
	var amap := _get_harbor_map()
	var wx := float(msg.get("wx", pd["cx"]))
	var wz := float(msg.get("wz", pd["cz"]))
	var water_wp := grid_to_world(amap, wx, wz)
	if amap == null:
		water_wp.y = IsleTileMapScript.WATER_SURFACE_Y
	pd["fish_water_pos"] = water_wp
	var fish_id := String(msg.get("fish_id", "")).strip_edges()
	var size_cm := float(msg.get("size_cm", 0.0))

	if phase == "cast":
		var peer_wp: Vector3 = pd["world_pos"] as Vector3
		var to_w := Vector2(water_wp.x - peer_wp.x, water_wp.z - peer_wp.z)
		if to_w.length_squared() > 0.01:
			pd["facing_xz"] = to_w.normalized()
			if not act.is_seated_or_seating():
				act.apply_driven_motion(peer_wp, pd["facing_xz"] as Vector2, 0.0, 0.0)
		if catalog != null and act.equipped_prop_id != "fishing_rod":
			act.equip_handheld_prop(catalog, "fishing_rod")
		act.set_fishing_motion_phase("casting", water_wp)
		_ensure_peer_bobber_visual(pd, water_wp)
	elif phase == "hook":
		if catalog != null and act.equipped_prop_id != "fishing_rod":
			act.equip_handheld_prop(catalog, "fishing_rod")
		act.set_fishing_motion_phase("biting", water_wp)
		_ensure_peer_bobber_visual(pd, water_wp)
		if not _is_blocked(fp):
			act.show_pixel_bubble("alert", "", 1.4)
		if kernel != null and kernel.get("terrain_chunks") != null:
			var tc: Variant = kernel.get("terrain_chunks")
			if tc.has_method("push_water_ripple"):
				tc.call("push_water_ripple", Vector2(water_wp.x, water_wp.z), 1.45)
	elif phase == "catch":
		_clear_peer_fishing_visuals(pd)
		act.set_fishing_motion_phase("landed", water_wp, {"fish_id": fish_id, "size_cm": size_cm})
		act.trigger_greet_hop()
		if not _is_blocked(fp):
			act.show_pixel_bubble("sparkle", "", 2.2)
	else:
		_clear_peer_fishing_visuals(pd)
		act.set_fishing_motion_phase("ended")
		_apply_peer_equipment_and_seat(pd)


func _ensure_peer_bobber_visual(pd: Dictionary, water_wp: Vector3) -> void:
	var bob := _safe_node3d(pd.get("bobber_node", null))
	if bob == null:
		bob = Node3D.new()
		bob.name = "PeerBobber_%s" % String(pd["fp_id"])
		var mi := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.11
		sm.height = 0.22
		sm.radial_segments = 8
		sm.rings = 4
		mi.mesh = sm
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color("#E0644F")
		mat.roughness = 0.75
		mi.material_override = mat
		bob.add_child(mi)
		var parent_r: Node = peers_root if (peers_root != null and is_instance_valid(peers_root)) else self
		parent_r.add_child(bob)
		pd["bobber_node"] = bob
	bob.position = Vector3(water_wp.x, water_wp.y + 0.08, water_wp.z)
	bob.visible = not bool(pd.get("sleeping", false))
	# Crisp slender warm-ivory fishing line from peer's rod tip to bobber
	var fl := _safe_mesh_inst(pd.get("fish_line_mi", null))
	if fl == null:
		fl = MeshInstance3D.new()
		fl.name = "PeerFishLine_%s" % String(pd["fp_id"])
		var lmat := StandardMaterial3D.new()
		lmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		lmat.albedo_color = Color("#F5EFE0")
		fl.material_override = lmat
		var parent_l: Node = peers_root if (peers_root != null and is_instance_valid(peers_root)) else self
		parent_l.add_child(fl)
		pd["fish_line_mi"] = fl
	var peer_wp: Vector3 = pd["world_pos"] as Vector3
	var fxz: Vector2 = pd["facing_xz"] as Vector2
	var tip_p := peer_wp + Vector3(fxz.x * 1.15, 1.55, fxz.y * 1.15)
	var bob_p := bob.position + Vector3(0.0, 0.08, 0.0)
	var im := ImmediateMesh.new()
	im.surface_begin(Mesh.PRIMITIVE_LINES)
	var segs := 6
	for i in range(segs):
		var u0 := float(i) / float(segs)
		var u1 := float(i + 1) / float(segs)
		var p0 := tip_p.lerp(bob_p, u0) - Vector3(0.0, sin(u0 * PI) * 0.22, 0.0)
		var p1 := tip_p.lerp(bob_p, u1) - Vector3(0.0, sin(u1 * PI) * 0.22, 0.0)
		im.surface_add_vertex(p0)
		im.surface_add_vertex(p1)
	im.surface_end()
	fl.mesh = im
	fl.visible = bob.visible


func _clear_peer_fishing_visuals(pd: Dictionary) -> void:
	pd.erase("pending_fish")
	var bob := _safe_node3d(pd.get("bobber_node", null))
	if bob != null:
		bob.queue_free()
	pd["bobber_node"] = null
	var fl := _safe_mesh_inst(pd.get("fish_line_mi", null))
	if fl != null:
		fl.queue_free()
	pd["fish_line_mi"] = null


func apply_peer_chat(msg: Dictionary) -> bool:
	## Displays warm overhead dialogue bubble & records earshot line (strictly returns false if sender is blocked!).
	var fp := String(msg.get("from_fp", "")).strip_edges().to_lower()
	if fp.is_empty() or _is_blocked(fp):
		return false
	var text := String(msg.get("text", "")).strip_edges()
	if text.is_empty():
		return false
	if not _peers.has(fp):
		return true
	var pd := _peers[fp] as Dictionary
	var lines: Array = pd["heard_lines"] as Array
	var ts_ms := int(msg.get("ts_ms", int(Time.get_unix_time_from_system() * 1000.0)))
	var time_hm := String(msg.get("time_hm", "")).strip_edges()
	if time_hm.is_empty():
		if harbor_excursion != null and harbor_excursion.has_method("get_harbor_datetime"):
			var hdt: Dictionary = harbor_excursion.call("get_harbor_datetime") as Dictionary
			time_hm = "%02d:%02d" % [int(hdt.get("hour", 0)), int(hdt.get("minute", 0))]
		else:
			var utc8_sec := int(ts_ms / 1000) + 8 * 3600
			var d_hm := Time.get_datetime_dict_from_unix_time(utc8_sec)
			time_hm = "%02d:%02d" % [int(d_hm.get("hour", 0)), int(d_hm.get("minute", 0))]
	lines.append({
		"msg_id": String(msg.get("msg_id", "")),
		"from_fp": fp,
		"from_name": String(msg.get("from_name", pd["name"])),
		"from_home": String(msg.get("from_home", pd["home"])),
		"text": text,
		"time_hm": time_hm,
		"target_fp": String(msg.get("target_fp", "")),
		"ts_ms": ts_ms,
	})
	while lines.size() > MAX_HEARD_LINES_PER_PEER:
		lines.pop_front()
	var act := _safe_actor(pd.get("actor", null))
	if act != null and normalize_zone(String(pd.get("zone", "outdoors"))) == get_local_zone():
		act.show_dialogue_bubble(text, 5.2)
	if harbor_excursion != null and harbor_excursion.has_method("record_harbor_acquaintance"):
		harbor_excursion.call("record_harbor_acquaintance", fp, String(pd["name"]), String(pd["home"]), bool(pd["is_lake"]), true)
	return true


func apply_peer_murmur(msg: Dictionary) -> bool:
	## Out-of-earshot (> 14 tiles / > 7.2m indoor) restrained "..." bubble with ZERO text leakage!
	var fp := String(msg.get("from_fp", "")).strip_edges().to_lower()
	if fp.is_empty() or _is_blocked(fp):
		return false
	if not _peers.has(fp):
		return false
	var pd := _peers[fp] as Dictionary
	var act := _safe_actor(pd.get("actor", null))
	if act != null and normalize_zone(String(pd.get("zone", "outdoors"))) == get_local_zone():
		act.show_pixel_bubble("", "…", 2.4)
	return true


func apply_block_state(fp_id: String, blocked: bool) -> void:
	var key := fp_id.strip_edges().to_lower()
	if not _peers.has(key):
		return
	var pd := _peers[key] as Dictionary
	if blocked:
		_hydration_queue.erase(key)
		_apply_plain_default_book(pd)
		var act := _safe_actor(pd.get("actor", null))
		if act != null:
			act.clear_pixel_bubble()
	else:
		var ahash := String(pd.get("appearance_hash", "")).strip_edges().to_lower()
		if not ahash.is_empty():
			_request_or_enqueue_hydration(key, ahash)


func on_blob_ready(blob_hash: String, data: Dictionary) -> void:
	var h := blob_hash.strip_edges().to_lower()
	if h.is_empty() or data.is_empty():
		return
	for fp_k in _peers.keys():
		var fp := String(fp_k)
		if _spawn_queue.has(fp) or _is_blocked(fp):
			continue
		var pd := _peers[fp] as Dictionary
		if String(pd.get("appearance_hash", "")).to_lower() == h and String(pd.get("hydrated_hash", "")) != h:
			if not _hydration_queue.has(fp):
				_hydration_queue.append(fp)


func _request_or_enqueue_hydration(fp_id: String, ahash: String) -> void:
	if _spawn_queue.has(fp_id) or _is_blocked(fp_id) or ahash.is_empty() or _peers[fp_id].hydrated_hash == ahash:
		return
	if net_client != null and net_client.has_method("has_cached_blob") and bool(net_client.call("has_cached_blob", ahash)):
		if not _hydration_queue.has(fp_id):
			_hydration_queue.append(fp_id)
		return
	if net_client != null and net_client.has_method("fetch_blob"):
		net_client.call("fetch_blob", ahash)


func step_hydration_budget(cam_world_pos: Vector3, budget := MAX_HYDRATIONS_PER_FRAME) -> int:
	## Hydrates at most MAX_HYDRATIONS_PER_FRAME (2) nearest waiting peers per frame!
	last_frame_hydrated_count = 0
	if budget <= 0 or _hydration_queue.is_empty() or net_client == null:
		return 0
	# Sort waiting peers nearest-to-camera first
	_hydration_queue.sort_custom(func(a_fp: String, b_fp: String) -> bool:
		var pa := _peers.get(a_fp, {}) as Dictionary
		var pb := _peers.get(b_fp, {}) as Dictionary
		var wa: Vector3 = pa.get("world_pos", Vector3.ZERO) as Vector3
		var wb: Vector3 = pb.get("world_pos", Vector3.ZERO) as Vector3
		var da := Vector2(wa.x - cam_world_pos.x, wa.z - cam_world_pos.z).length_squared()
		var db_d := Vector2(wb.x - cam_world_pos.x, wb.z - cam_world_pos.z).length_squared()
		if absf(da - db_d) > 0.001:
			return da < db_d
		return a_fp < b_fp
	)
	var hydrated_now := 0
	var frame_i := Engine.get_process_frames()
	while hydrated_now < mini(budget, MAX_HYDRATIONS_PER_FRAME) and not _hydration_queue.is_empty():
		var fp: String = String(_hydration_queue.pop_front())
		if not _peers.has(fp) or _is_blocked(fp):
			continue
		var pd := _peers[fp] as Dictionary
		var ahash := String(pd.get("appearance_hash", "")).strip_edges().to_lower()
		if ahash.is_empty() or String(pd.get("hydrated_hash", "")) == ahash:
			continue
		var blob_d: Dictionary = net_client.call("get_cached_blob", ahash) as Dictionary
		if blob_d.is_empty():
			continue
		var book: RefCounted = _shared_books_by_hash.get(ahash, null) as RefCounted
		if book == null:
			var fresh_b := VoxelPaintBookScript.new(false)
			if not fresh_b.from_voxel_dict(blob_d, true):
				pd["hydrated_hash"] = ahash # Mark bad blob handled so we don't spin forever
				continue
			fresh_b.set_meta("_shared_tex_key", "hb:" + ahash)
			if _shared_books_by_hash.size() >= 48 and not _shared_books_lru.is_empty():
				_shared_books_by_hash.erase(_shared_books_lru.pop_front())
			_shared_books_by_hash[ahash] = fresh_b
			_shared_books_lru.append(ahash)
			book = fresh_b
		else:
			_shared_books_lru.erase(ahash)
			_shared_books_lru.append(ahash)
		var act := _safe_actor(pd.get("actor", null))
		if act != null:
			act.voxel_book = book
			if act.voxel_rig != null:
				act.voxel_rig.apply_book(book)
			act._rig_dirty = true
			act._rig_pose_synced_once = false
			act.appearance_revision += 1
			if act.is_seated_or_seating() or not bool(pd.get("sleeping", false)):
				act._sync_voxel_rig(0.0, true)
				if bool(pd.get("sleeping", false)) and act.voxel_rig != null:
					act.voxel_rig.visible = false
		pd["hydrated_hash"] = ahash
		pd["is_custom_hydrated"] = true
		pd["paint_book_dict"] = blob_d.duplicate(true)
		hydrated_now += 1
		peer_hydrated.emit(fp)
		var wp_h: Vector3 = pd.get("world_pos", Vector3.ZERO) as Vector3
		hydration_order_log.append({
			"frame": frame_i,
			"fp_id": fp,
			"dist_sq": Vector2(wp_h.x - cam_world_pos.x, wp_h.z - cam_world_pos.z).length_squared(),
		})
		if hydration_order_log.size() > 64:
			hydration_order_log.pop_front()
	last_frame_hydrated_count = hydrated_now
	if hydrated_now > max_single_frame_hydrated:
		max_single_frame_hydrated = hydrated_now
	return hydrated_now


func _get_active_camera() -> Camera3D:
	if kernel != null and is_instance_valid(kernel):
		var g_v: Variant = kernel.get("game")
		if g_v != null and is_instance_valid(g_v) and g_v is Node:
			var pcam_v: Variant = (g_v as Node).get("pixel_cam")
			if pcam_v != null and is_instance_valid(pcam_v) and pcam_v is Camera3D:
				return pcam_v as Camera3D
	var vp := get_viewport()
	return vp.get_camera_3d() if vp != null else null


func _get_camera_focus_pos() -> Vector3:
	if kernel != null and is_instance_valid(kernel):
		var cr: Variant = kernel.get("camera_rig")
		if cr != null and is_instance_valid(cr):
			var ltp: Variant = cr.get("locked_target_pos")
			if ltp is Vector3:
				return ltp as Vector3
		var pa := _safe_actor(kernel.get("player_actor"))
		if pa != null:
			return pa.current_anchor_pos
	var cam := _get_active_camera()
	return cam.global_position if cam != null else Vector3.ZERO


func _is_world_pos_on_screen(cam: Camera3D, wp: Vector3) -> bool:
	if cam == null or not is_instance_valid(cam):
		# Headless fallback without a Camera3D: compare against camera focus point (~16m view box)
		var focus := _get_camera_focus_pos()
		return absf(wp.x - focus.x) <= 18.0 and absf(wp.z - focus.z) <= 14.0
	if cam.projection == Camera3D.PROJECTION_ORTHOGONAL:
		var local_p := cam.global_transform.affine_inverse() * wp
		var half_h := cam.size * 0.5 + OFFSCREEN_MARGIN_M
		var aspect := 1.59
		var vp := cam.get_viewport()
		if vp != null:
			var vr := vp.get_visible_rect().size
			if vr.y > 1.0:
				aspect = vr.x / vr.y
		var half_w := cam.size * 0.5 * aspect + OFFSCREEN_MARGIN_M
		return absf(local_p.x) <= half_w and absf(local_p.y) <= half_h and local_p.z <= 12.0 and local_p.z >= -cam.far
	if cam.is_position_behind(wp):
		return false
	return cam.is_position_in_frustum(wp)


func update_visibility_sleep(cam_override: Camera3D = null, changed: Array = []) -> void:
	var cam := cam_override if cam_override != null else _get_active_camera()
	var local_z := get_local_zone()
	var has_cam := cam != null and is_instance_valid(cam)
	var is_ortho := has_cam and cam.projection == Camera3D.PROJECTION_ORTHOGONAL
	var cam_inv := Transform3D.IDENTITY
	var half_w := 18.0
	var half_h := 14.0
	var cam_far := 120.0
	var focus := Vector3.ZERO
	if is_ortho:
		cam_inv = cam.global_transform.affine_inverse()
		half_h = cam.size * 0.5 + OFFSCREEN_MARGIN_M
		var aspect := 1.59
		var vp := cam.get_viewport()
		if vp != null:
			var vr := vp.get_visible_rect().size
			if vr.y > 1.0:
				aspect = vr.x / vr.y
		half_w = cam.size * 0.5 * aspect + OFFSCREEN_MARGIN_M
		cam_far = cam.far
	elif not has_cam:
		focus = _get_camera_focus_pos()
	for pd_v in (_peers.values() if changed.is_empty() else changed):
		var pd := pd_v as Dictionary
		var pz := normalize_zone(String(pd.get("zone", "outdoors")))
		var same_zone := (pz == local_z)
		var wp: Vector3 = pd["world_pos"] as Vector3
		var on_scr := false
		if same_zone:
			if is_ortho:
				var local_p := cam_inv * wp
				on_scr = absf(local_p.x) <= half_w and absf(local_p.y) <= half_h and local_p.z <= 12.0 and local_p.z >= -cam_far
			elif has_cam:
				on_scr = (not cam.is_position_behind(wp)) and cam.is_position_in_frustum(wp)
			else:
				on_scr = absf(wp.x - focus.x) <= 18.0 and absf(wp.z - focus.z) <= 14.0
		var want_sleep := not on_scr
		var was_sleep := bool(pd.get("sleeping", false))
		pd["sleeping"] = want_sleep
		var act := _safe_actor(pd.get("actor", null))
		if act != null:
			if act.visible != same_zone:
				act.visible = same_zone
			var want_occ := (not want_sleep) and local_z == "outdoors"
			if want_sleep:
				if act._voxel_occlusion_enabled:
					act.set_occlusion_hint(false)
				if not was_sleep or act.is_processing():
					act.set_process(false)
					act.set_meta("harbor_sleeping", true)
				if act.voxel_rig != null and act.voxel_rig.visible:
					act.voxel_rig.visible = false
			else:
				if was_sleep or not act.is_processing():
					act.set_process(true)
					act.set_meta("harbor_sleeping", false)
					if act.voxel_rig != null:
						act.voxel_rig.visible = true
					act.sync_to_camera(_cam_pitch_deg, _cam_yaw_deg)
					if not act.is_seated_or_seating():
						act.apply_driven_motion(wp, pd["facing_xz"] as Vector2, 0.0, 0.0)
						pd["_last_driven_pos"] = wp
						pd["_last_driven_facing"] = pd["facing_xz"]
						pd["_was_moving"] = false
					var bub_v: Variant = act.get("active_bubble_info")
					if bub_v is Dictionary and not (bub_v as Dictionary).is_empty() and kernel != null and kernel.get("ui_root") != null:
						var wbo: Variant = kernel.get("ui_root").get("world_bubble_overlay")
						if wbo != null and wbo.has_method("notify_actors_changed"):
							wbo.call("notify_actors_changed")
				# Couple voxel_occlusion.gdshader silhouette strictly to on-screen awake outdoor peers
				# (0 overlay draw passes off-screen or indoors; auto-updates actor_floor_y across elevation tiers!)
				if act._voxel_occlusion_enabled != want_occ or (want_occ and not is_equal_approx(wp.y, act._last_voxel_occ_floor_y)):
					act.set_occlusion_hint(want_occ)
		var bob := _safe_node3d(pd.get("bobber_node", null))
		if bob != null:
			bob.visible = same_zone and (not want_sleep)
		var fl := _safe_mesh_inst(pd.get("fish_line_mi", null))
		if fl != null:
			fl.visible = same_zone and (not want_sleep)


func trigger_stage_peers_camera_pose() -> int:
	## Faces all outdoor Harbor photo-stage peers squarely South toward the Group Photo camera & hops joyfully!
	var posed := 0
	for pd_v in _peers.values():
		var pd := pd_v as Dictionary
		if normalize_zone(String(pd.get("zone", "outdoors"))) != "outdoors":
			continue
		var suid := String(pd.get("seat_uid", "")).strip_edges()
		if not suid.begins_with("stage:"):
			continue
		pd["facing_xz"] = Vector2(0.0, 1.0)
		var act := _safe_actor(pd.get("actor", null))
		if act != null:
			var wp: Vector3 = pd.get("world_pos", act.current_anchor_pos) as Vector3
			if not act.is_seated_or_seating():
				act.apply_driven_motion(wp, Vector2(0.0, 1.0), 0.0, 0.0)
			act.trigger_greet_hop()
			act.play_tool_action("fourth_wall_wave")
			posed += 1
	return posed


func get_visible_same_zone_peer_records() -> Array[Dictionary]:
	## Returns structured metadata for every visible non-blocked peer in the local zone (used by CameraMode photo recognition).
	var local_z := get_local_zone()
	var out: Array[Dictionary] = []
	for fp_k in _peers.keys():
		var pd := _peers[fp_k] as Dictionary
		if normalize_zone(String(pd.get("zone", "outdoors"))) != local_z:
			continue
		var act := _safe_actor(pd.get("actor", null))
		if act == null or not act.visible:
			continue
		var fp_s := String(pd.get("fp_id", fp_k)).strip_edges().to_lower()
		if _is_blocked(fp_s):
			continue
		var short_fp := fp_s.substr(3, 8) if fp_s.begins_with("hb_") else fp_s.substr(0, 8)
		out.append({
			"id": fp_s,
			"pos": pd.get("world_pos", act.current_anchor_pos) as Vector3,
			"visible": true,
			"is_remote_peer": true,
			"fp_id": fp_s,
			"fp_short": short_fp,
			"name": String(pd.get("name", "旅人")),
			"home": String(pd.get("home", "麦谷")),
			"seat_uid": String(pd.get("seat_uid", "")),
		})
	return out


func tick_peers(delta: float, cam_override: Camera3D = null) -> void:
	if _peers.is_empty():
		last_frame_hydrated_count = 0
		return
	var dt := clampf(delta, 0.0, 0.1)
	var amap := _get_harbor_map()

	# 1. Lightweight logical waypoint interpolation for all peers (even sleeping ones)
	for pd_v in _peers.values():
		var pd := pd_v as Dictionary
		var pz := normalize_zone(String(pd.get("zone", "outdoors")))
		var act := _safe_actor(pd.get("actor", null))
		var sleeping := bool(pd.get("sleeping", false))
		var moved_m := 0.0
		var run_ratio := 0.0
		if not bool(pd.get("in_grace", false)) and String(pd.get("seat_uid", "")).is_empty():
			var wps: Array = pd["waypoints"] as Array
			var wp_idx := int(pd.get("wp_idx", 0))
			if wp_idx < wps.size():
				var cur_p: Vector3 = pd["world_pos"] as Vector3
				var tgt_p: Vector3 = wps[wp_idx] as Vector3
				var to_xz := Vector2(tgt_p.x - cur_p.x, tgt_p.z - cur_p.z)
				var rem_d := to_xz.length()
				var spd := CATCHUP_SPEED_MPS if (wps.size() - wp_idx > 4 or rem_d > 5.0) else WALK_SPEED_MPS
				var step_m := spd * dt
				if rem_d <= maxf(0.08, step_m):
					cur_p = tgt_p
					wp_idx += 1
					moved_m = rem_d
				else:
					var dir_xz := to_xz / rem_d
					cur_p.x += dir_xz.x * step_m
					cur_p.z += dir_xz.y * step_m
					if pz != "outdoors":
						cur_p.y = 0.0
					elif amap != null and amap.has_method("world_surface_y"):
						cur_p.y = float(amap.call("world_surface_y", cur_p.x, cur_p.z))
					pd["facing_xz"] = dir_xz
					moved_m = step_m
				run_ratio = 1.0 if spd > WALK_SPEED_MPS + 0.5 else 0.45
				pd["world_pos"] = cur_p
				pd["wp_idx"] = wp_idx
				if pz != "outdoors":
					pd["cx"] = cur_p.x
					pd["cz"] = cur_p.z
				else:
					var gc := world_to_grid(cur_p)
					pd["cx"] = gc.x
					pd["cz"] = gc.y
				if wp_idx >= wps.size():
					wps.clear()
					pd["wp_idx"] = 0
		if act != null:
			var wp_now: Vector3 = pd["world_pos"] as Vector3
			if sleeping:
				if not act.position.is_equal_approx(wp_now):
					act.position = wp_now
					act.current_anchor_pos = wp_now
			elif not act.is_seated_or_seating():
				var fac_now: Vector2 = pd["facing_xz"] as Vector2
				var moving_now := moved_m > 0.0008
				var was_moving := bool(pd.get("_was_moving", true))
				var last_p: Variant = pd.get("_last_driven_pos", null)
				var last_f: Variant = pd.get("_last_driven_facing", null)
				var dirty_motion := moving_now or was_moving or not (last_p is Vector3 and (last_p as Vector3).is_equal_approx(wp_now)) or not (last_f is Vector2 and (last_f as Vector2).is_equal_approx(fac_now))
				if dirty_motion:
					act.apply_driven_motion(wp_now, fac_now, moved_m, run_ratio)
					pd["_last_driven_pos"] = wp_now
					pd["_last_driven_facing"] = fac_now
					pd["_was_moving"] = moving_now

	# 2. Update off-screen sleep state from live camera frustum
	update_visibility_sleep(cam_override)

	# 3. Share the budget between newly arrived actors and downloaded appearances.
	var focus := _get_camera_focus_pos()
	var spawned := step_spawn_budget(focus, cam_override) if not _spawn_queue.is_empty() else 0
	step_hydration_budget(focus, MAX_HYDRATIONS_PER_FRAME - spawned)


func _process(delta: float) -> void:
	if (harbor_excursion == null or not bool(harbor_excursion.get("is_active"))) and not (kernel != null and kernel.has_method("is_home_multiplayer") and kernel.is_home_multiplayer()):
		return
	tick_peers(delta)


static func _ray_aabb_t(ro: Vector3, rd: Vector3, box: AABB) -> float:
	var tmin := -INF
	var tmax := INF
	for axis in range(3):
		var o := ro[axis]
		var d := rd[axis]
		var mn := box.position[axis]
		var mx := box.end[axis]
		if absf(d) < 0.00001:
			if o < mn or o > mx:
				return -1.0
		else:
			var t1 := (mn - o) / d
			var t2 := (mx - o) / d
			if t1 > t2:
				var tmp := t1
				t1 = t2
				t2 = tmp
			tmin = maxf(tmin, t1)
			tmax = minf(tmax, t2)
			if tmin > tmax:
				return -1.0
	return tmin if tmin >= 0.0 else (tmax if tmax >= 0.0 else -1.0)


func pick_peer_by_ray(ro: Vector3, rd: Vector3, fallback_world: Vector3, has_ray: bool = true) -> Dictionary:
	var local_z := get_local_zone()
	var best_fp := ""
	var best_t := INF
	var best_pos := Vector3.ZERO
	if has_ray:
		for fp_k in _peers.keys():
			var pd := _peers[fp_k] as Dictionary
			if normalize_zone(String(pd.get("zone", "outdoors"))) != local_z:
				continue
			var act := _safe_actor(pd.get("actor", null))
			if act == null or not act.visible:
				continue
			var box: AABB = act.get_pick_aabb().grow(0.18)
			var t := _ray_aabb_t(ro, rd, box)
			if t >= 0.0 and t < best_t:
				best_t = t
				best_fp = String(fp_k)
				best_pos = pd["world_pos"] as Vector3
	if best_fp.is_empty():
		var best_d := 1.45
		for fp_k in _peers.keys():
			var pd := _peers[fp_k] as Dictionary
			if normalize_zone(String(pd.get("zone", "outdoors"))) != local_z:
				continue
			var wp: Vector3 = pd["world_pos"] as Vector3
			var d := Vector2(wp.x - fallback_world.x, wp.z - fallback_world.z).length()
			if d < best_d:
				best_d = d
				best_fp = String(fp_k)
				best_pos = wp
	if best_fp.is_empty():
		return {}
	var hit_pd := _peers[best_fp] as Dictionary
	return {
		"fp_id": best_fp,
		"name": String(hit_pd["name"]),
		"pos": best_pos,
		"t": best_t,
	}


func get_heard_lines_for_peer(fp_id: String, gateway_ref: Variant = null) -> Array[Dictionary]:
	## P2-1: Uses authoritative gateway earshot list when available (avoiding 2x duplicate lines after W2-A merge),
	## and strictly deduplicates by both `msg_id` and `text|time_hm`.
	var key := fp_id.strip_edges().to_lower()
	if _is_blocked(key):
		return []
	var out: Array[Dictionary] = []
	var seen_ids: Dictionary = {}
	var seen_sig: Dictionary = {}
	if gateway_ref != null and gateway_ref.has_method("get_harbor_heard_lines_for_peer"):
		var gw_lines: Variant = gateway_ref.call("get_harbor_heard_lines_for_peer", key)
		if gw_lines is Array and not (gw_lines as Array).is_empty():
			for gl in (gw_lines as Array):
				if gl is Dictionary:
					var gld := (gl as Dictionary).duplicate(true)
					var mid := String(gld.get("msg_id", "")).strip_edges()
					var sig := "%s|%s" % [String(gld.get("text", "")).strip_edges(), String(gld.get("time_hm", "")).strip_edges()]
					if (not mid.is_empty() and seen_ids.has(mid)) or seen_sig.has(sig):
						continue
					if not mid.is_empty():
						seen_ids[mid] = true
					seen_sig[sig] = true
					out.append(gld)
			return out
	if _peers.has(key):
		var local_lines: Array = (_peers[key] as Dictionary).get("heard_lines", []) as Array
		for ll in local_lines:
			if ll is Dictionary:
				var lld := (ll as Dictionary).duplicate(true)
				var mid := String(lld.get("msg_id", "")).strip_edges()
				var sig := "%s|%s" % [String(lld.get("text", "")).strip_edges(), String(lld.get("time_hm", "")).strip_edges()]
				if (not mid.is_empty() and seen_ids.has(mid)) or seen_sig.has(sig):
					continue
				if not mid.is_empty():
					seen_ids[mid] = true
				seen_sig[sig] = true
				out.append(lld)
	return out


func build_peer_passport_info(fp_id: String, gateway_ref: Variant = null) -> Dictionary:
	var key := fp_id.strip_edges().to_lower()
	if not _peers.has(key):
		return {}
	var pd := _peers[key] as Dictionary
	var blocked := _is_blocked(key)
	var act := _safe_actor(pd.get("actor", null))
	var pb: RefCounted = null
	if blocked:
		pb = _clone_plain_default_book()
	elif act != null and act.voxel_book != null:
		pb = act.voxel_book
	else:
		pb = _clone_plain_default_book()
	var is_lk := bool(pd.get("is_lake", false))
	var recipe_d := VoxelBridgeScript.recipe_from_book(pb) if pb != null else _plain_template_recipe.duplicate(true)
	return {
		"fp_id": key,
		"name": String(pd.get("name", "旅人")),
		"home_name": String(pd.get("home", "麦谷")),
		"home_biome": "lake" if is_lk else "island",
		"is_lake": is_lk,
		"title": String(pd.get("title", "")),
		"paint_book": pb,
		"recipe": recipe_d,
		"blocked": blocked,
		"heard_lines": get_heard_lines_for_peer(key, gateway_ref),
	}
