extends Node3D
class_name IsleInteriorStage
## Unified 3D Interior Scene Controller for MaiValley ACNH (M3 Tent & 6-Room House, scalable to M4–M5).
## Mounts RoomShellBuilder (build_camp_tent_node / build_room_node + volumetric sunlight shafts),
## spawns real 1:1 .glb furniture from IsleItemModelForge, isolates outdoor physics cleanly,
## supports 4-time visual light preview (never mutates IsleClock!), and manages exit/room-link transitions.

const IsleHomeScript = preload("res://scripts/isle/facilities/isle_home.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleRoomLayoutScript = preload("res://scripts/isle/world/isle_room_layout.gd")
const IsleInteriorSpecsScript = preload("res://scripts/isle/world/isle_interior_specs.gd")
const IsleInteriorWalkScript = preload("res://scripts/isle/world/isle_interior_walk.gd")
const IsleItemModelForgeScript = preload("res://scripts/isle/world/isle_item_model_forge.gd")
const IsleCritterSpriteForgeScript = preload("res://scripts/isle/world/isle_critter_sprite_forge.gd")

signal exit_requested()
signal room_switch_requested(target_room: String, entry: String)
signal interior_changed(is_active: bool, site_id: String, room_id: String)

const VISUAL_PREVIEW_HOURS: Array[float] = [7.2, 11.5, 17.4, 21.5]
const VISUAL_PREVIEW_LABELS: Array[String] = ["晨", "昼", "暮", "夜"]

var game: Node = null
var catalog: ValleyCatalog = null
var db: IsleContentDBScript = null
var home: IsleHomeScript = null
var outdoor_root: Node3D = null
var player_actor: ValleyResidentActor = null
var player_controller: Node = null
var camera_rig: Node = null

var is_active: bool = false
var site_id: String = ""
var room_id: String = "main"
var current_spec: Dictionary = {}
var current_mask_info: Dictionary = {}
var walk: IsleInteriorWalkScript = IsleInteriorWalkScript.new()
var decor_mode: bool = false
var visual_light_preview_idx: int = -1 # -1 = real clock hour, 0..3 = 晨/昼/暮/夜

var _shell_node: Node3D = null
var _window_rig: Node3D = null
var _windows_holder: Node3D = null
var _furniture_holder: Node3D = null
var _indoor_npcs_holder: Node3D = null
var _ambient_light: OmniLight3D = null
var _furniture_nodes: Dictionary = {} # uid -> Node3D
var _indoor_npc_actors: Dictionary = {} # npc_id -> ValleyResidentActor
var _lamp_states: Dictionary = {} # uid -> bool (light on/off toggle state!)
var _last_shell_signature: String = ""

var _outdoor_return_pos: Vector3 = Vector3.ZERO
var _outdoor_return_facing: Vector2 = Vector2(0.0, 1.0)
var _outdoor_return_zoom: float = 1.0
var _outdoor_return_peek: float = 0.0
var _entry_cooldown_s: float = 0.0
var _saved_outdoor_weather: String = "clear_pollen"
var _saved_outdoor_biome: String = "meadow_summer"
var _current_clock_hour_fn: Callable = Callable()
var _custom_site_ctx: Dictionary = {}
var _custom_room_items: Array = []


func setup(
	p_game: Node,
	p_catalog: ValleyCatalog,
	p_db: IsleContentDBScript,
	p_home: IsleHomeScript,
	p_outdoor_root: Node3D,
	p_actor: ValleyResidentActor,
	p_controller: Node,
	p_cam_rig: Node,
	p_clock_hour_fn: Callable = Callable()
) -> void:
	game = p_game
	catalog = p_catalog
	db = p_db
	home = p_home
	outdoor_root = p_outdoor_root
	player_actor = p_actor
	player_controller = p_controller
	camera_rig = p_cam_rig
	_current_clock_hour_fn = p_clock_hour_fn


func enter(p_site_id: String, p_room_id: String = "main", entry: String = "front") -> Dictionary:
	if home == null and p_site_id == "home:player":
		return {"ok": false, "reason": "missing_home"}
	var target_room := p_room_id
	if p_site_id == "home:player":
		var unlocked := home.get_unlocked_rooms()
		if not unlocked.has(target_room):
			target_room = "main"

	if not is_active:
		if player_actor != null:
			_outdoor_return_pos = player_actor.current_anchor_pos
		if player_controller != null and player_controller.get("motor") != null:
			_outdoor_return_facing = player_controller.get("motor").get("facing_xz") as Vector2
		if camera_rig != null:
			_outdoor_return_zoom = float(camera_rig.get("target_zoom_scale"))
			_outdoor_return_peek = float(camera_rig.get("latched_yaw_offset_deg"))
		_disable_outdoor_world()

	is_active = true
	site_id = p_site_id
	room_id = target_room
	decor_mode = false
	visual_light_preview_idx = -1
	_entry_cooldown_s = 0.72

	_rebuild_room_scene(true)

	# Place player safely on indoor walkable floor
	var sp := IsleInteriorSpecsScript.get_spawn_pos(current_spec, current_mask_info, entry)
	sp = walk.clamp_to_nearest_walkable(sp)
	if player_actor != null:
		player_actor.clear_pixel_bubble()
		_place_player_actor(sp, Vector2(0.0, -1.0) if entry == "front" else Vector2(0.0, 1.0))
	if player_controller != null and player_controller.has_method("set_interior_walk"):
		player_controller.call("set_interior_walk", walk)
	_apply_indoor_camera_constraints(false)
	_apply_indoor_environment(true)

	interior_changed.emit(true, site_id, room_id)
	return {"ok": true, "site_id": site_id, "room_id": room_id, "spawn": sp, "style": current_spec.get("style", "house_room")}


func switch_room(new_room_id: String, entry: String = "front") -> Dictionary:
	if not is_active:
		return {"ok": false, "reason": "not_in_interior"}
	if site_id == "home:player" and (home == null or not home.get_unlocked_rooms().has(new_room_id)):
		return {"ok": false, "reason": "room_locked"}
	room_id = new_room_id
	_entry_cooldown_s = 0.68
	_rebuild_room_scene(true)
	var sp := walk.clamp_to_nearest_walkable(IsleInteriorSpecsScript.get_spawn_pos(current_spec, current_mask_info, entry))
	if player_actor != null:
		player_actor.clear_pixel_bubble()
		_place_player_actor(sp, Vector2(0.0, -1.0))
	if player_controller != null and player_controller.has_method("set_interior_walk"):
		player_controller.call("set_interior_walk", walk)
	_apply_indoor_camera_constraints(decor_mode)
	_apply_indoor_environment(true)
	interior_changed.emit(true, site_id, room_id)
	return {"ok": true, "room_id": room_id, "spawn": sp}


func enter_custom_room(p_site_id: String, title_zh: String, room_dict: Dictionary, editable: bool = false) -> Dictionary:
	_custom_site_ctx = {
		"title_zh": title_zh,
		"theme": String(room_dict.get("theme", "oak_warm")),
		"width_m": float(room_dict.get("width_m", 9.6)),
		"depth_m": float(room_dict.get("depth_m", 7.2)),
		"wall_height_m": float(room_dict.get("wall_height_m", 4.6)),
		"editable": editable,
	}
	_custom_room_items = (room_dict.get("items", []) as Array).duplicate(true)
	return enter(p_site_id, "main", "front")


func exit() -> Dictionary:
	if not is_active:
		return {"ok": false, "reason": "not_in_interior"}
	is_active = false
	decor_mode = false
	visual_light_preview_idx = -1
	_custom_site_ctx = {}
	_custom_room_items = []

	_teardown_interior_nodes()
	_restore_outdoor_world()

	if player_controller != null and player_controller.has_method("set_interior_walk"):
		player_controller.call("set_interior_walk", null)
	if player_actor != null:
		player_actor.clear_pixel_bubble()
		_place_player_actor(_outdoor_return_pos, _outdoor_return_facing)
	if camera_rig != null:
		if camera_rig.has_method("clear_indoor_constraints"):
			camera_rig.call("clear_indoor_constraints", _outdoor_return_zoom, _outdoor_return_peek)
		if player_actor != null and camera_rig.has_method("snap_immediate"):
			camera_rig.call("snap_immediate", player_actor.current_anchor_pos)

	_apply_indoor_environment(false)
	interior_changed.emit(false, "", "")
	return {"ok": true, "return_pos": _outdoor_return_pos}


func reconcile(force_shell_rebuild: bool = false) -> void:
	if not is_active:
		return
	var next_spec := _resolve_current_spec()
	var sig := "%s|%s|%s|%s|%s" % [
		String(next_spec.get("style", "")),
		str(next_spec.get("width_m", 0)),
		str(next_spec.get("depth_m", 0)),
		String(next_spec.get("theme", "")),
		JSON.stringify(next_spec.get("finishes", {})),
	]
	if force_shell_rebuild or sig != _last_shell_signature:
		_rebuild_room_scene(true)
	else:
		current_spec = next_spec
		current_mask_info = IsleInteriorSpecsScript.build_mask_info(current_spec)
		_rebuild_furniture_nodes()
		walk.rebuild(current_mask_info, get_room_items(), db)
		if player_controller != null and player_controller.has_method("set_interior_walk"):
			player_controller.call("set_interior_walk", walk)
		if player_actor != null and not walk.is_point_walkable(player_actor.current_anchor_pos.x, player_actor.current_anchor_pos.z):
			_place_player_actor(walk.clamp_to_nearest_walkable(player_actor.current_anchor_pos), Vector2(0.0, 1.0))


func _place_player_actor(pos: Vector3, facing: Vector2) -> void:
	if player_actor == null:
		return
	player_actor.current_anchor_pos = pos
	player_actor.position = pos
	if player_actor.has_method("apply_driven_motion"):
		player_actor.apply_driven_motion(pos, facing, 0.0, 0.0)


func set_decor_camera_mode(active: bool) -> void:
	decor_mode = active
	if not is_active:
		return
	if not active and visual_light_preview_idx >= 0:
		set_visual_light_preview(-1)
	_apply_indoor_camera_constraints(active)


func set_visual_light_preview(preset_idx: int) -> void:
	## Pure visual lighting preview (0=晨, 1=昼, 2=暮, 3=夜, -1=live clock). NEVER mutates IsleClock!
	visual_light_preview_idx = clampi(preset_idx, -1, 3)
	if not is_active:
		return
	var h := _effective_render_hour()
	if game != null and game.has_method("apply_visual_render_hour"):
		game.call("apply_visual_render_hour", h)
	_rebuild_window_lighting_rig()
	_sync_indoor_fill_light(h)


func get_room_items() -> Array:
	if site_id == "home:player" and home != null and home.rooms.has(room_id):
		return (home.rooms[room_id] as Dictionary).get("items", []) as Array
	return _custom_room_items


func get_furniture_node(uid: String) -> Node3D:
	return _furniture_nodes.get(uid, null) as Node3D


func spawn_indoor_npc(npc_id: String, pos: Vector3, facing: Vector2, char_rec: Dictionary, disp_name: String) -> ValleyResidentActor:
	if not is_active or not is_inside_tree():
		return null
	if _indoor_npcs_holder == null or not is_instance_valid(_indoor_npcs_holder):
		_indoor_npcs_holder = Node3D.new()
		_indoor_npcs_holder.name = "InteriorNpcs"
		add_child(_indoor_npcs_holder)
	if _indoor_npc_actors.has(npc_id) and is_instance_valid(_indoor_npc_actors[npc_id]):
		(_indoor_npc_actors[npc_id] as Node).queue_free()
		_indoor_npc_actors.erase(npc_id)
	var act := ValleyResidentActor.new()
	act.name = "IndoorNpc_" + npc_id
	_indoor_npcs_holder.add_child(act)
	var pitch_d := float(game.get("cam_pitch_deg")) if game != null else -28.5
	var yaw_d := float(game.get("cam_yaw_deg")) if game != null else 0.0
	var rec := char_rec.duplicate(true)
	if not rec.has("id"):
		rec["id"] = npc_id
	if not rec.has("name"):
		rec["name"] = disp_name
	act.setup_resident_from_record(rec, pos, {}, pitch_d, yaw_d, false)
	act.begin_driven_control()
	act.apply_driven_motion(pos, facing.normalized() if facing.length_squared() > 0.01 else Vector2(0.0, 1.0), 0.0, 0.0)
	_indoor_npc_actors[npc_id] = act
	return act


func remove_indoor_npcs_except(keep_ids: Array) -> void:
	var to_rm: Array[String] = []
	for nid_v in _indoor_npc_actors.keys():
		var nid := String(nid_v)
		if not keep_ids.has(nid):
			to_rm.append(nid)
	for nid in to_rm:
		var n := _indoor_npc_actors[nid] as Node
		if n != null and is_instance_valid(n):
			n.queue_free()
		_indoor_npc_actors.erase(nid)


func get_nearest_indoor_npc(world_pos: Vector3, max_radius: float = 1.45) -> Dictionary:
	var best_id := ""
	var best_d := max_radius * max_radius
	var best_pos := Vector3.ZERO
	for nid_v in _indoor_npc_actors.keys():
		var act := _indoor_npc_actors[nid_v] as ValleyResidentActor
		if act == null or not is_instance_valid(act):
			continue
		var d2 := Vector2(act.current_anchor_pos.x - world_pos.x, act.current_anchor_pos.z - world_pos.z).length_squared()
		if d2 <= best_d:
			best_d = d2
			best_id = String(nid_v)
			best_pos = act.current_anchor_pos
	if best_id.is_empty():
		return {}
	return {"npc_id": best_id, "pos": best_pos}


func get_furniture_entry(uid: String) -> Dictionary:
	for it_v in get_room_items():
		var it := it_v as Dictionary
		if String(it.get("uid", "")) == uid:
			var out := it.duplicate(true)
			var n := get_furniture_node(uid)
			if n != null and is_instance_valid(n):
				out["world_pos"] = n.position
			return out
	return {}


func is_furniture_light_on(uid: String) -> bool:
	return bool(_lamp_states.get(uid, true))


func toggle_furniture_light(uid: String) -> Dictionary:
	var n := get_furniture_node(uid)
	if n == null or not is_instance_valid(n):
		return {"ok": false, "reason": "not_found"}
	var lights := n.find_children("*", "OmniLight3D", true, false)
	if lights.is_empty():
		return {"ok": false, "reason": "not_light"}
	var next_on := not is_furniture_light_on(uid)
	_lamp_states[uid] = next_on
	for lv in lights:
		var ol := lv as OmniLight3D
		if ol != null:
			ol.visible = next_on
	return {"ok": true, "is_on": next_on}


func pick_indoor_npc_by_ray(ro: Vector3, rd: Vector3) -> Dictionary:
	## Exact 3D upright-volume ray picking for indoor NPCs (zero vertical offset at -28.5 deg pitch!).
	var best_id := ""
	var best_t := INF
	var best_pos := Vector3.ZERO
	for nid_v in _indoor_npc_actors.keys():
		var act := _indoor_npc_actors[nid_v] as ValleyResidentActor
		if act == null or not is_instance_valid(act):
			continue
		var p := act.current_anchor_pos
		var aabb := AABB(Vector3(p.x - 0.80, p.y, p.z - 0.50), Vector3(1.60, 2.85, 1.00))
		var pt: Variant = aabb.intersects_ray(ro, rd)
		if pt != null:
			var t := ((pt as Vector3) - ro).dot(rd)
			if t >= 0.0 and t < best_t:
				best_t = t
				best_id = String(nid_v)
				best_pos = p
	if best_id.is_empty():
		return {}
	return {"npc_id": best_id, "pos": best_pos, "t": best_t}


static func _merge_mesh_bounds_recursive(node: Node, rel_xform: Transform3D, out_state: Dictionary) -> void:
	var cur_xf := rel_xform
	if node is Node3D:
		cur_xf = rel_xform * (node as Node3D).transform
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.visible and mi.mesh != null:
			var ma := mi.mesh.get_aabb()
			if ma.size.length_squared() > 0.0001:
				var wa := cur_xf * ma
				if not bool(out_state["has"]):
					out_state["aabb"] = wa
					out_state["has"] = true
				else:
					out_state["aabb"] = (out_state["aabb"] as AABB).merge(wa)
	for ch in node.get_children():
		_merge_mesh_bounds_recursive(ch, cur_xf, out_state)


func pick_placed_item_hit_by_ray(ro: Vector3, rd: Vector3) -> Dictionary:
	## Exact 3D ray-vs-AABB picking for indoor furniture using actual rendered MeshInstance3D bounds
	## merged with footprint fallback AABB, returning {"uid", "t"} for cross-category depth sorting!
	var items := get_room_items()
	var best_uid := ""
	var best_score := INF
	var best_raw_t := INF
	for it_v in items:
		var it := it_v as Dictionary
		var uid := String(it.get("uid", ""))
		var iid := String(it.get("id", ""))
		var rot := int(it.get("rot", 0))
		var fp := IsleRoomLayoutScript.get_item_footprint(iid, db, rot)
		var layer := IsleRoomLayoutScript.get_item_place_layer(iid, db)
		var n := get_furniture_node(uid)
		var pos := n.position if (n != null and is_instance_valid(n)) else IsleRoomLayoutScript.cell_to_world_center(int(it.get("x2", 0)), int(it.get("z2", 0)), fp)
		var hw := maxf(0.45, float(fp.x) * IsleRoomLayoutScript.CELL_M * 0.5)
		var hd := maxf(0.45, float(fp.y) * IsleRoomLayoutScript.CELL_M * 0.5)
		var y0 := pos.y
		var h_est := 1.25
		if layer == "rug":
			y0 = 0.0
			h_est = 0.16
		elif layer == "wall":
			y0 = maxf(0.95, pos.y - 0.55)
			h_est = 1.25
		elif layer == "surface":
			h_est = 0.92
		elif db != null and (db.item_has_tag(iid, "wardrobe") or db.item_has_tag(iid, "light") or iid.find("shelf") >= 0 or iid.find("wardrobe") >= 0 or iid.find("tree") >= 0 or iid.find("arch") >= 0 or iid.find("screen") >= 0):
			h_est = 2.05
		var aabb := AABB(Vector3(pos.x - hw, y0, pos.z - hd), Vector3(hw * 2.0, h_est, hd * 2.0))
		if n != null and is_instance_valid(n):
			var st := {"has": false, "aabb": AABB()}
			_merge_mesh_bounds_recursive(n, Transform3D.IDENTITY, st)
			if bool(st["has"]):
				var mesh_aabb: AABB = (st["aabb"] as AABB).grow(0.06)
				aabb = aabb.merge(mesh_aabb)
		var pt: Variant = aabb.intersects_ray(ro, rd)
		if pt != null:
			var t := ((pt as Vector3) - ro).dot(rd)
			# Slight layer tie-break so surface props beat table hosts & furniture beats rugs underneath
			var bias := -0.35 if layer == "surface" else (0.35 if layer == "rug" else 0.0)
			if t >= 0.0 and (t + bias) < best_score:
				best_score = t + bias
				best_raw_t = t
				best_uid = uid
	if best_uid.is_empty():
		return {}
	return {"uid": best_uid, "t": best_raw_t}


func pick_placed_item_uid_by_ray(ro: Vector3, rd: Vector3) -> String:
	var h := pick_placed_item_hit_by_ray(ro, rd)
	return String(h.get("uid", ""))


func pick_placed_item_uid_at_world(wx: float, wz: float) -> String:
	## Picks the placed item under world (wx, wz): prefers surface > floor > wall > rug.
	var items := get_room_items()
	var best_uid := ""
	var best_prio := -1
	var c := IsleRoomLayoutScript.world_to_cell2(wx, wz)
	for it_v in items:
		var it := it_v as Dictionary
		var iid := String(it.get("id", ""))
		var rot := int(it.get("rot", 0))
		var fp := IsleRoomLayoutScript.get_item_footprint(iid, db, rot)
		var r := Rect2i(int(it.get("x2", 0)), int(it.get("z2", 0)), fp.x, fp.y)
		if r.has_point(c):
			var layer := IsleRoomLayoutScript.get_item_place_layer(iid, db)
			var prio := 3 if layer == "surface" else (2 if layer == "floor" else (1 if layer == "wall" else 0))
			if prio >= best_prio:
				best_prio = prio
				best_uid = String(it.get("uid", ""))
	return best_uid


func _sync_indoor_2d_billboards() -> void:
	var pitch_d := player_actor.cam_pitch_deg if player_actor != null else (float(game.get("cam_pitch_deg")) if game != null else -28.5)
	var yaw_d := player_actor.cam_yaw_deg if player_actor != null else (float(game.get("cam_yaw_deg")) if game != null else 0.0)
	for nid_v in _indoor_npc_actors.keys():
		var act := _indoor_npc_actors[nid_v] as ValleyResidentActor
		if act != null and is_instance_valid(act):
			act.sync_to_camera(pitch_d, yaw_d)
	for uid_v in _furniture_nodes.keys():
		var fn := _furniture_nodes[uid_v] as Node3D
		if fn != null and is_instance_valid(fn) and fn.has_meta("critter_2d_billboard"):
			IsleCritterSpriteForgeScript.sync_billboard_to_camera(fn, pitch_d, yaw_d)


func tick(delta: float) -> void:
	if not is_active or player_actor == null:
		return
	_sync_indoor_2d_billboards()
	if _entry_cooldown_s > 0.0:
		_entry_cooldown_s = maxf(0.0, _entry_cooldown_s - delta)
		return
	if decor_mode:
		return
	var p := player_actor.current_anchor_pos
	var p2 := Vector2(p.x, p.z)

	# Check coir front exit mat (trigger only when walking onto the door threshold!)
	var exit_rect: Rect2 = current_mask_info.get("exit_rect", Rect2()) as Rect2
	if exit_rect.has_area() and exit_rect.has_point(p2):
		if player_controller == null or player_controller.call("is_moving"):
			_entry_cooldown_s = 0.5
			exit_requested.emit()
			return

	# Check inter-room doorway triggers
	var links: Array = current_mask_info.get("links", []) as Array
	for lk_v in links:
		var lk := lk_v as Dictionary
		var lr: Rect2 = lk.get("rect", Rect2()) as Rect2
		if lr.has_area() and lr.has_point(p2):
			if player_controller == null or player_controller.call("is_moving"):
				_entry_cooldown_s = 0.5
				room_switch_requested.emit(String(lk.get("target_room", "main")), String(lk.get("entry", "front")))
				return


func _resolve_current_spec() -> Dictionary:
	if site_id == "home:player" and home != null:
		return home.get_room_spec(room_id)
	return IsleInteriorSpecsScript.site_room_spec(site_id, room_id, _custom_site_ctx)


func _rebuild_room_scene(rebuild_shell: bool) -> void:
	current_spec = _resolve_current_spec()
	current_mask_info = IsleInteriorSpecsScript.build_mask_info(current_spec)
	var items := get_room_items()
	walk.rebuild(current_mask_info, items, db)

	if not is_inside_tree():
		return

	if rebuild_shell:
		_teardown_interior_nodes()
		if catalog != null:
			_shell_node = RoomShellBuilder.build_room_node(current_spec, catalog)
			add_child(_shell_node)

			_windows_holder = Node3D.new()
			_windows_holder.name = "InteriorWindows"
			add_child(_windows_holder)
			_spawn_room_windows()

		_ambient_light = OmniLight3D.new()
		_ambient_light.name = "InteriorCozyBounce"
		_ambient_light.position = Vector3(0.0, float(current_spec.get("wall_height_m", 4.2)) * 0.72, 0.25)
		_ambient_light.omni_range = maxf(float(current_spec.get("width_m", 9.6)), float(current_spec.get("depth_m", 7.2))) * 1.15
		_ambient_light.shadow_enabled = false
		add_child(_ambient_light)
		_sync_indoor_fill_light(_effective_render_hour())

		_furniture_holder = Node3D.new()
		_furniture_holder.name = "InteriorFurniture"
		add_child(_furniture_holder)
		_last_shell_signature = "%s|%s|%s|%s|%s" % [
			String(current_spec.get("style", "")),
			str(current_spec.get("width_m", 0)),
			str(current_spec.get("depth_m", 0)),
			String(current_spec.get("theme", "")),
			JSON.stringify(current_spec.get("finishes", {})),
		]
		if catalog != null:
			_rebuild_window_lighting_rig()

	_rebuild_furniture_nodes()


func _spawn_room_windows() -> void:
	if _windows_holder == null or catalog == null:
		return
	var wins: Array = current_spec.get("windows", []) as Array
	var hz := float(current_spec.get("depth_m", 7.2)) * 0.5
	for i in range(wins.size()):
		var wd := wins[i] as Dictionary
		var wall := String(wd.get("wall", "back"))
		var off := float(wd.get("offset", 0.0))
		var wy := float(wd.get("y", 2.55))
		var bid := "in_window_curtains_large" if catalog.has_block("in_window_curtains_large") else "window_arched_frame"
		if not catalog.has_block(bid):
			continue
		var wn: Node3D = IsleItemModelForgeScript.instantiate_catalog_block(catalog, bid, "default")
		if wn == null:
			continue
		wn.name = "RoomWindow_%d" % i
		if wall == "back":
			wn.position = Vector3(off, wy, -hz + 0.14)
			wn.rotation_degrees.y = 0.0
		_windows_holder.add_child(wn)


func _rebuild_window_lighting_rig() -> void:
	if _shell_node == null or not is_instance_valid(_shell_node) or catalog == null:
		return
	if _window_rig != null and is_instance_valid(_window_rig):
		if _window_rig.get_parent() != null:
			_window_rig.get_parent().remove_child(_window_rig)
		_window_rig.queue_free()
		_window_rig = null
	if String(current_spec.get("style", "")) == "camp_tent":
		return
	var wins: Array = current_spec.get("windows", []) as Array
	if wins.is_empty():
		return
	var loader: ValleySceneLoader = game.get("scene_loader") as ValleySceneLoader if game != null else null
	var shaft_mat: ShaderMaterial = loader.get("window_shaft_mat") as ShaderMaterial if loader != null else null
	if shaft_mat == null:
		return
	var hz := float(current_spec.get("depth_m", 7.2)) * 0.5
	var win_recs: Array = []
	for wd_v in wins:
		var wd := wd_v as Dictionary
		win_recs.append({
			"id": "in_window_curtains_large",
			"closed": false,
			"pos": Vector3(float(wd.get("offset", 0.0)), float(wd.get("y", 2.55)), -hz + 0.10),
			"rot_y": 0.0,
			"aperture_w": 2.35,
			"aperture_h": 2.02,
		})
	var sun_light: DirectionalLight3D = game.get("sun_light") as DirectionalLight3D if game != null else null
	var dir_to_sun := sun_light.basis.z.normalized() if sun_light != null else Vector3(0.32, 0.78, 0.54).normalized()
	_window_rig = RoomShellBuilder.build_indoor_window_lighting_rig(current_spec, win_recs, dir_to_sun, catalog, shaft_mat)
	_shell_node.add_child(_window_rig)


func _rebuild_furniture_nodes() -> void:
	if _furniture_holder == null or not is_instance_valid(_furniture_holder):
		return
	for c in _furniture_holder.get_children():
		_furniture_holder.remove_child(c)
		c.queue_free()
	_furniture_nodes.clear()

	var items := get_room_items()
	for it_v in items:
		var it := it_v as Dictionary
		var uid := String(it.get("uid", ""))
		var iid := String(it.get("id", ""))
		var rot := int(it.get("rot", 0))
		var var_s := String(it.get("variant", ""))
		var x2 := int(it.get("x2", 0))
		var z2 := int(it.get("z2", 0))
		var fp := IsleRoomLayoutScript.get_item_footprint(iid, db, rot)
		var layer := IsleRoomLayoutScript.get_item_place_layer(iid, db)

		var pos := IsleRoomLayoutScript.cell_to_world_center(x2, z2, fp)
		if layer == "rug":
			pos.y = 0.015
		elif layer == "wall":
			pos = IsleRoomLayoutScript.compute_wall_world_pos(x2, z2, fp, current_spec, rot)
		elif layer == "surface":
			# Check if mounted on a table host in same layout
			var surf_y := 0.0
			var cand_r := Rect2i(x2, z2, fp.x, fp.y)
			for host_v in items:
				var hd := host_v as Dictionary
				if String(hd.get("uid", "")) == uid:
					continue
				var hid := String(hd.get("id", ""))
				if IsleRoomLayoutScript.item_is_table_host(hid, db):
					var hfp := IsleRoomLayoutScript.get_item_footprint(hid, db, int(hd.get("rot", 0)))
					if cand_r.intersects(Rect2i(int(hd.get("x2", 0)), int(hd.get("z2", 0)), hfp.x, hfp.y)):
						surf_y = 0.86
						break
			pos.y = surf_y

		var node: Node3D = IsleItemModelForgeScript.build_item_model(iid, db, catalog, var_s, it.get("meta", {}) as Dictionary)
		node.name = "Furn_" + uid
		node.position = pos
		node.rotation_degrees.y = float(rot)
		if node.has_meta("critter_2d_billboard"):
			var pitch_d := player_actor.cam_pitch_deg if player_actor != null else -28.5
			var yaw_d := player_actor.cam_yaw_deg if player_actor != null else 0.0
			IsleCritterSpriteForgeScript.sync_billboard_to_camera(node, pitch_d, yaw_d)
		# Add / bind cozy toggleable warm lamp glow on indoor light fixtures (including AI-crafted UGC lights!)
		var idef_l: Dictionary = db.get_item(iid) if db != null else {}
		var tags_l: Array = idef_l.get("tags", []) as Array
		var is_light_item := (iid in ["furn_desk_lamp", "camp_lantern", "furn_campfire"]) or tags_l.has("light")
		var found_light := false
		for ol_n in node.find_children("*", "OmniLight3D", true, false):
			var ol := ol_n as OmniLight3D
			if ol != null:
				ol.visible = is_furniture_light_on(uid)
				found_light = true
		if is_light_item and not found_light:
			var glow := OmniLight3D.new()
			glow.name = "FixtureGlow"
			glow.light_color = Color("#FFBF78")
			glow.light_energy = 0.55 if iid != "furn_campfire" else 0.72
			glow.omni_range = 4.6
			glow.position = Vector3(0.0, 0.55, 0.0)
			glow.shadow_enabled = false
			glow.visible = is_furniture_light_on(uid)
			node.add_child(glow)
		_furniture_holder.add_child(node)
		_furniture_nodes[uid] = node


func _teardown_interior_nodes() -> void:
	_furniture_nodes.clear()
	_indoor_npc_actors.clear()
	_shell_node = null
	_window_rig = null
	_windows_holder = null
	_furniture_holder = null
	_indoor_npcs_holder = null
	_ambient_light = null
	# Opus's strict ordering rule: remove_child BEFORE queue_free so colliders detach same frame!
	for c in get_children():
		remove_child(c)
		c.queue_free()


func _disable_outdoor_world() -> void:
	if outdoor_root == null or not is_instance_valid(outdoor_root):
		return
	_set_collision_disable_mode_recursive(outdoor_root)
	outdoor_root.visible = false
	outdoor_root.process_mode = Node.PROCESS_MODE_DISABLED


func _restore_outdoor_world() -> void:
	if outdoor_root == null or not is_instance_valid(outdoor_root):
		return
	outdoor_root.process_mode = Node.PROCESS_MODE_INHERIT
	outdoor_root.visible = true


func _set_collision_disable_mode_recursive(node: Node) -> void:
	if node is CollisionObject3D:
		(node as CollisionObject3D).disable_mode = CollisionObject3D.DISABLE_MODE_REMOVE
	for c in node.get_children():
		_set_collision_disable_mode_recursive(c)


func _apply_indoor_camera_constraints(in_decor: bool) -> void:
	if camera_rig == null:
		return
	var is_tent := String(current_spec.get("style", "")) == "camp_tent"
	var peek_lim := float(current_spec.get("camera_peek_limit", 14.0))
	var zoom_t := float(current_spec.get("camera_zoom", 0.72))
	if in_decor:
		zoom_t = minf(zoom_t * 1.06, 1.04)
	var brect: Rect2 = current_mask_info.get("bounds_rect", Rect2(-4.0, -3.0, 8.0, 6.0)) as Rect2
	var pitch_d := -31.5 if in_decor else (-30.0 if is_tent else -28.5)
	var target_y := 1.02 if is_tent else (1.52 if float(current_spec.get("wall_height_m", 4.8)) >= 5.0 else 1.38)
	if camera_rig.has_method("set_indoor_constraints"):
		camera_rig.call("set_indoor_constraints", brect, peek_lim, zoom_t, pitch_d, target_y)
	if player_actor != null and camera_rig.has_method("snap_immediate"):
		var focus_p := Vector3(0.0, 0.0, 0.25) if (in_decor or is_tent) else Vector3(player_actor.current_anchor_pos.x * 0.45, 0.0, 0.15)
		camera_rig.call("snap_immediate", focus_p)


func _apply_indoor_environment(entering: bool) -> void:
	if game == null:
		return
	var loader: ValleySceneLoader = game.get("scene_loader") as ValleySceneLoader
	var ws: Variant = game.get("weather_system")
	var nature: Variant = game.get("nature")
	if entering:
		if loader != null:
			if not loader.is_indoor_scene:
				_saved_outdoor_weather = loader.scene_weather
				_saved_outdoor_biome = loader.outdoor_biome
			loader.is_indoor_scene = true
			loader.room_spec = current_spec
		if ws != null and ws.has_method("configure_weather"):
			ws.call("configure_weather", _saved_outdoor_weather, true, _saved_outdoor_biome)
		if nature != null and nature.has_method("on_scene"):
			nature.call("on_scene")
		var h := _effective_render_hour()
		if game.has_method("apply_visual_render_hour"):
			game.call("apply_visual_render_hour", h)
		_rebuild_window_lighting_rig()
		_sync_indoor_fill_light(h)
	else:
		if loader != null:
			loader.is_indoor_scene = false
			loader.room_spec = {}
			loader.scene_weather = _saved_outdoor_weather
			loader.outdoor_biome = _saved_outdoor_biome
		if ws != null and ws.has_method("configure_weather"):
			ws.call("configure_weather", _saved_outdoor_weather, false, _saved_outdoor_biome)
		if nature != null and nature.has_method("on_scene"):
			nature.call("on_scene")
		if game.has_method("apply_visual_render_hour"):
			game.call("apply_visual_render_hour", _effective_render_hour())


func _effective_render_hour() -> float:
	if visual_light_preview_idx >= 0 and visual_light_preview_idx < VISUAL_PREVIEW_HOURS.size():
		return VISUAL_PREVIEW_HOURS[visual_light_preview_idx]
	if _current_clock_hour_fn.is_valid():
		return float(_current_clock_hour_fn.call())
	return 11.5


func _sync_indoor_fill_light(hour_val: float) -> void:
	if _ambient_light == null or not is_instance_valid(_ambient_light):
		return
	var is_tent := String(current_spec.get("style", "")) == "camp_tent"
	var is_night := (hour_val < 6.0 or hour_val >= 19.2)
	var is_dusk := (not is_night) and (hour_val < 8.0 or hour_val >= 16.5)
	if is_night:
		_ambient_light.light_color = Color("#FFCA8A") if is_tent else Color("#FFD7A4")
		_ambient_light.light_energy = 0.78 if is_tent else 0.62
	elif is_dusk:
		_ambient_light.light_color = Color("#FFE0B0")
		_ambient_light.light_energy = 0.54
	else:
		_ambient_light.light_color = Color("#FFF4E2")
		_ambient_light.light_energy = 0.30 if is_tent else 0.22
