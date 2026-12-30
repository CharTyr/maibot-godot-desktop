extends Node3D
class_name IsleInteriorStage
## Unified 3D Interior Scene Controller for MaiValley ACNH (M3 Tent & 6-Room House, scalable to M4–M5).
## Mounts RoomShellBuilder (build_camp_tent_node / build_room_node + volumetric sunlight shafts),
## spawns real 1:1 .glb furniture from IsleItemModelForge, isolates outdoor physics cleanly,
## supports 4-time visual light preview (never mutates IsleClock!), and manages exit/room-link transitions.

const Cabin = preload("res://scripts/isle/facilities/isle_cabin.gd")
const IsleHomeScript = preload("res://scripts/isle/facilities/isle_home.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleRoomLayoutScript = preload("res://scripts/isle/world/isle_room_layout.gd")
const IsleInteriorSpecsScript = preload("res://scripts/isle/world/isle_interior_specs.gd")
const IsleIndoorWorldScript = preload("res://scripts/isle/core/isle_indoor_world.gd")
const IsleInteriorWalkScript = preload("res://scripts/isle/world/isle_interior_walk.gd")
const IsleItemModelForgeScript = preload("res://scripts/isle/world/isle_item_model_forge.gd")
const ValleyCurtainsScript = preload("res://scripts/valley_curtains.gd")
const ValleyToyboxSfxScript = preload("res://scripts/valley_toybox_sfx.gd")
const IsleCritterSpriteForgeScript = preload("res://scripts/isle/world/isle_critter_sprite_forge.gd")
const IsleCritterBug3DScript = preload("res://scripts/isle/world/isle_critter_bug_3d.gd")
const IsleCritterSea3DScript = preload("res://scripts/isle/world/isle_critter_sea_3d.gd")
const IslePhotoFrameTextureCacheScript = preload("res://scripts/isle/ui/isle_photo_frame_texture_cache.gd")
const IsleHabitatsScript = preload("res://scripts/isle/activities/isle_habitats.gd")
const UgcContextChemistryScript = preload("res://scripts/ugc_context_chemistry.gd")
const RoomShellBuilderScript = preload("res://scripts/room_shell_builder.gd")
static func _critter_sprite_forge(): return IsleCritterSpriteForgeScript
static func _bug_3d(): return IsleCritterBug3DScript
static func _sea_3d(): return IsleCritterSea3DScript
static func _chem_script(): return UgcContextChemistryScript

signal exit_requested()
signal room_switch_requested(target_room: String, entry: String)
signal interior_changed(is_active: bool, site_id: String, room_id: String)

const VISUAL_PREVIEW_HOURS: Array[float] = [7.2, 11.5, 17.4, 21.5]
const VISUAL_PREVIEW_LABELS: Array[String] = ["晨", "昼", "暮", "夜"]
const INDOOR_FURN_SCALE: float = 1.14
const WEB_MAX_OMNI_LIGHTS: int = 7

# G10 Quiet gallery alcoves in IsleCabin main lobby (16m x 18m; clear of doors, stairs & reception counter)
const CABIN_EXHIBIT_ANCHORS: Dictionary = {
	"exhibit_plinth_0": {"pos": Vector3(-6.20, 0.0, 2.05), "rot_y": 0.0, "owner": "clover"},
	"exhibit_plinth_1": {"pos": Vector3(6.20, 0.0, -2.05), "rot_y": 0.0, "owner": "starter_uchi"},
}

var visit_guard: Callable
var cabin_items: Callable
var game: Node = null
var catalog: ValleyCatalog = null
var db: IsleContentDBScript = null
var home: IsleHomeScript = null
var _default_home: IsleHomeScript = null
var _kernel_ref: Node = null
var villagers_ref: Variant = null
var ugc_registry_ref: Variant = null
var designs_ref: Variant = null
var outdoor_root: Node3D = null
var player_actor: ValleyResidentActor = null
var player_controller: Node = null
var _critter_anim_time: float = 0.0
var camera_rig: Node = null

var is_active: bool = false
var player_actor_placed: bool = false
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
var _alcoves_holder: Node3D = null
var _stairs_holder: Node3D = null
var _home_party_walls: Dictionary = {}
var _furniture_holder: Node3D = null
var _exhibition_holder: Node3D = null
var _partner_gift_holder: Node3D = null
var _room_draft_ghost_holder: Node3D = null
var _indoor_npcs_holder: Node3D = null
var _ambient_light: OmniLight3D = null
var _window_records: Array[Dictionary] = []
var _furniture_nodes: Dictionary = {} # uid -> Node3D
var _exhibition_plinth_nodes: Dictionary = {} # slot_id -> Node3D
var _partner_gift_nodes: Array[Node3D] = []
var _draft_hidden_live_uids: Array[String] = []
var _manual_draft_preview_active: bool = false
var _synced_decor_draft_sig: String = ""
var _live_habitats: Array[Dictionary] = [] # [{owner_tag, node, bounds, fish_sprites, sea_entries, bug_entries, activity_pct}]
var _billboard_nodes: Array[Node3D] = []
var _live_sea_nodes: Array[Node3D] = []
var _live_bug_nodes: Array[Node3D] = []
var _furniture_lights: Array[Dictionary] = [] # [{uid, kind, light, pos}]
var _indoor_npc_actors: Dictionary = {} # npc_id -> ValleyResidentActor
var _lamp_states: Dictionary = {} # uid -> bool (light on/off toggle state!)
var _hearth_states: Dictionary = {} # uid -> bool (hearth lit/unlit state!)
var _hearth_flames: Array[Dictionary] = [] # [{uid, flame, light, base_y, base_e, phase}]
var _hearth_crackle_cd: float = 1.4
var _hearth_time: float = 0.0
var _context_chemistry = null
var _last_shell_signature: String = ""
var _last_lighting_hour: float = -99.0
var _motes_active: bool = false

var _outdoor_return_pos: Vector3 = Vector3.ZERO
var _outdoor_return_facing: Vector2 = Vector2(0.0, 1.0)
var _outdoor_follow := false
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
	_default_home = p_home
	outdoor_root = p_outdoor_root
	player_actor = p_actor
	player_controller = p_controller
	camera_rig = p_cam_rig
	_current_clock_hour_fn = p_clock_hour_fn


func bind_stage_context(p_villagers: Variant = null, p_ugc_registry: Variant = null, p_designs: Variant = null) -> void:
	if p_villagers != null:
		villagers_ref = p_villagers
	if p_ugc_registry != null:
		ugc_registry_ref = p_ugc_registry
	if p_designs != null:
		designs_ref = p_designs


func _resolve_kernel() -> Variant:
	if _kernel_ref != null and is_instance_valid(_kernel_ref):
		return _kernel_ref
	if game != null:
		return game.get("isle_kernel")
	return null


func _resolve_home_for_site(p_site_id: String) -> IsleHomeScript:
	if IsleInteriorSpecsScript.is_player_home_site(p_site_id):
		var k: Variant = _resolve_kernel()
		if k != null and k.has_method("is_visiting_home") and bool(k.call("is_visiting_home")):
			return (k.home as IsleHomeScript) if k.get("home") != null else (_default_home if _default_home != null else home)
		var hid := IsleInteriorSpecsScript.home_id_from_site_id(p_site_id)
		if k != null and k.has_method("get_home_by_id"):
			var resolved := k.call("get_home_by_id", hid) as IsleHomeScript
			if resolved != null:
				return resolved
	return _default_home if _default_home != null else home


func _sync_active_home_binding(p_site_id: String) -> void:
	if IsleInteriorSpecsScript.is_player_home_site(p_site_id):
		home = _resolve_home_for_site(p_site_id)
	elif _default_home != null:
		home = _default_home
	var dui: Variant = _resolve_interior_decor_ui()
	if dui != null:
		dui.set("home", home)


func _resolve_villagers() -> Variant:
	if villagers_ref != null:
		return villagers_ref
	var k: Variant = _resolve_kernel()
	if k != null:
		return k.get("villagers")
	return null


func _resolve_ugc_registry() -> Variant:
	if ugc_registry_ref != null:
		return ugc_registry_ref
	var k: Variant = _resolve_kernel()
	if k != null:
		return k.get("ugc_registry")
	return null


func _resolve_interior_decor_ui() -> Variant:
	var k: Variant = _resolve_kernel()
	if k == null:
		return null
	var uir: Variant = k.get("ui_root")
	if uir != null:
		return uir.get("interior_decor_ui")
	return null


func enter(p_site_id: String, p_room_id: String = "main", entry: String = "front", p_opts: Dictionary = {}) -> Dictionary:
	if visit_guard.is_valid() and not visit_guard.call(p_site_id, p_room_id):
		return {"ok":false,"reason":"private_room"}
	var is_ph := IsleInteriorSpecsScript.is_player_home_site(p_site_id)
	_sync_active_home_binding(p_site_id)
	if home == null and is_ph:
		return {"ok": false, "reason": "missing_home"}
	var target_room := p_room_id
	if is_ph:
		var unlocked := home.get_unlocked_rooms()
		if not unlocked.has(target_room):
			target_room = "main"

	var was_player_placed := player_actor_placed
	var place_player := bool(p_opts.get("place_player_actor", true))
	if not is_active:
		if player_actor != null:
			_outdoor_return_pos = player_actor.current_anchor_pos
		if player_controller != null and player_controller.get("motor") != null:
			_outdoor_return_facing = player_controller.get("motor").get("facing_xz") as Vector2
		if camera_rig != null:
			_outdoor_follow = bool(camera_rig.get("follow_actor"))
			_outdoor_return_zoom = float(camera_rig.get("target_zoom_scale"))
			_outdoor_return_peek = float(camera_rig.get("latched_yaw_offset_deg"))
		_disable_outdoor_world()

	is_active = true
	player_actor_placed = place_player
	site_id = p_site_id
	room_id = target_room
	decor_mode = false
	visual_light_preview_idx = -1
	_entry_cooldown_s = 0.72
	_lamp_states.clear()
	_hearth_states.clear()

	_rebuild_room_scene(true, game != null)

	# Place player safely on indoor walkable floor ONLY when Clover actually enters this room.
	# NEVER bind `set_interior_walk` (which force-lands swimming & cancels outdoor routes) when
	# mounting a view-only stage for another resident (`place_player == false`)!
	var sp := IsleInteriorSpecsScript.get_spawn_pos(current_spec, current_mask_info, entry)
	sp = walk.clamp_to_nearest_walkable(sp)
	if player_actor != null:
		if place_player:
			player_actor.visible = true
			player_actor.clear_pixel_bubble()
			_place_player_actor(sp, Vector2(0.0, -1.0) if entry == "front" else Vector2(0.0, 1.0))
		else:
			player_actor.visible = false
	if player_controller != null and player_controller.has_method("set_interior_walk"):
		if place_player:
			player_controller.call("set_interior_walk", walk)
		elif was_player_placed:
			player_controller.call("set_interior_walk", null)
	_apply_indoor_camera_constraints(false)
	_apply_indoor_environment(true)

	interior_changed.emit(true, site_id, room_id)
	return {"ok": true, "site_id": site_id, "room_id": room_id, "spawn": sp, "style": current_spec.get("style", "house_room")}


func switch_room(new_room_id: String, entry: String = "front") -> Dictionary:
	if visit_guard.is_valid() and not visit_guard.call(site_id, new_room_id):
		return {"ok":false,"reason":"private_room"}
	if not is_active:
		return {"ok": false, "reason": "not_in_interior"}
	if IsleInteriorSpecsScript.is_player_home_site(site_id) and (home == null or not home.get_unlocked_rooms().has(new_room_id)):
		return {"ok": false, "reason": "room_locked"}
	if site_id == Cabin.SITE:
		var connected := false
		for link in current_mask_info.links:
			if link.target_room == new_room_id:
				connected = true
				entry = link.entry
				break
		if not connected:
			return {"ok": false, "reason": "not_connected"}
	room_id = new_room_id
	clear_room_draft_preview()
	_entry_cooldown_s = 0.68
	_lamp_states.clear()
	_hearth_states.clear()
	_rebuild_room_scene(true, game != null)
	var sp := walk.clamp_to_nearest_walkable(IsleInteriorSpecsScript.get_spawn_pos(current_spec, current_mask_info, entry))
	if player_actor != null:
		if player_actor_placed:
			player_actor.visible = true
			player_actor.clear_pixel_bubble()
			_place_player_actor(sp, Vector2(0.0, -1.0))
		else:
			player_actor.visible = false
	if player_actor_placed and player_controller != null and player_controller.has_method("set_interior_walk"):
		player_controller.call("set_interior_walk", walk)
	_apply_indoor_camera_constraints(decor_mode)
	_apply_indoor_environment(true)
	interior_changed.emit(true, site_id, room_id)
	return {"ok": true, "room_id": room_id, "spawn": sp}


func set_home_party_walls(pw: Dictionary) -> void:
	_home_party_walls = {
		"left": bool(pw.get("left", false)),
		"right": bool(pw.get("right", false)),
	}


func enter_custom_room(p_site_id: String, title_zh: String, room_dict: Dictionary, editable: bool = false) -> Dictionary:
	_custom_site_ctx = {
		"title_zh": title_zh,
		"theme": String(room_dict.get("theme", "oak_warm")),
		"width_m": float(room_dict.get("width_m", 9.6)),
		"depth_m": float(room_dict.get("depth_m", 7.2)),
		"wall_height_m": float(room_dict.get("wall_height_m", 4.6)),
		"editable": editable,
		"party_wall_left": bool(room_dict.get("party_wall_left", false)),
		"party_wall_right": bool(room_dict.get("party_wall_right", false)),
	}
	if room_dict.get("windows") is Array:
		_custom_site_ctx["windows"] = (room_dict["windows"] as Array).duplicate(true)
	_custom_room_items = (room_dict.get("items", []) as Array).duplicate(true)
	return enter(p_site_id, "main", "front")


func set_outdoor_follow_override(p_follow: bool) -> void:
	## R7-P2-02: explicit indoor view/follow choice (e.g. clicking "跟随" in Partner Panel or
	## entering free camera while inside) updates what `exit()` restores outdoors.
	if is_active:
		_outdoor_follow = p_follow


func exit(p_keep_free_camera: bool = false, p_restore_player_pos: bool = true, p_custom_return_pos: Vector3 = Vector3.INF) -> Dictionary:
	if not is_active:
		return {"ok": false, "reason": "not_in_interior"}
	var had_player_placed := player_actor_placed
	is_active = false
	player_actor_placed = false
	decor_mode = false
	visual_light_preview_idx = -1
	clear_room_draft_preview()
	_custom_site_ctx = {}
	_custom_room_items = []
	_home_party_walls = {}
	_lamp_states.clear()
	_hearth_states.clear()

	_teardown_interior_nodes()
	_sync_active_home_binding("")
	_restore_outdoor_world()

	var eff_return := p_custom_return_pos if p_custom_return_pos.is_finite() else _outdoor_return_pos
	# Only detach Clover's interior walk when Clover was actually placed on this stage (or explicitly restoring Clover's outdoor pos).
	# Exiting a view-only stage back outdoors must NEVER reset or cancel outdoor/swimming Clover's mover!
	if (had_player_placed or p_restore_player_pos or p_custom_return_pos.is_finite()) and player_controller != null and player_controller.has_method("set_interior_walk"):
		player_controller.call("set_interior_walk", null)
	if player_actor != null:
		if p_restore_player_pos or p_custom_return_pos.is_finite():
			player_actor.visible = true
			player_actor.clear_pixel_bubble()
			_place_player_actor(eff_return, _outdoor_return_facing)
	if camera_rig != null:
		if camera_rig.has_method("clear_indoor_constraints"):
			camera_rig.call("clear_indoor_constraints", _outdoor_return_zoom, _outdoor_return_peek)
		if camera_rig.has_method("set_follow_actor"):
			## R3-13: the player explicitly chose a FREE camera indoors (`view_cid == ""`), so the
			## pre-entry `follow_actor` snapshot must NOT be restored on the way out.
			camera_rig.call("set_follow_actor", false if p_keep_free_camera else _outdoor_follow)
		if p_keep_free_camera:
			camera_rig.target_actor = null
		elif player_actor != null and player_actor.visible and camera_rig.has_method("snap_immediate"):
			camera_rig.call("snap_immediate", player_actor.current_anchor_pos)

	_apply_indoor_environment(false)
	interior_changed.emit(false, "", "")
	return {"ok": true, "return_pos": eff_return}


func reconcile(force_shell_rebuild: bool = false) -> void:
	if not is_active:
		return
	if is_room_draft_preview_active():
		clear_room_draft_preview()
	var next_spec := _resolve_current_spec()
	var sig := _compute_shell_signature(next_spec)
	if force_shell_rebuild or sig != _last_shell_signature:
		_rebuild_room_scene(true)
	else:
		current_spec = next_spec
		current_mask_info = IsleInteriorSpecsScript.build_mask_info(current_spec)
		_rebuild_furniture_nodes()
		walk.rebuild(current_mask_info, get_room_items(), db, _collect_indoor_solid_rects())
		if player_actor_placed and player_controller != null and player_controller.has_method("set_interior_walk"):
			player_controller.call("set_interior_walk", walk)
		if player_actor_placed and player_actor != null and not walk.is_point_walkable(player_actor.current_anchor_pos.x, player_actor.current_anchor_pos.z):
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
	_last_lighting_hour = h
	_rebuild_window_lighting_rig()
	_sync_indoor_fill_light(h)
	_sync_window_lights(h)
	_sync_indoor_motes(h)


func get_room_items() -> Array:
	if site_id == Cabin.SITE:
		return cabin_items.call(room_id)
	if IsleInteriorSpecsScript.is_player_home_site(site_id) and home != null and home.rooms.has(room_id):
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


func remove_indoor_npc(npc_id: String) -> void:
	## R3-03: frees ONE indoor cameo cleanly (used when that resident atomically leaves the room).
	if not _indoor_npc_actors.has(npc_id):
		return
	var one := _indoor_npc_actors[npc_id] as Node
	if one != null and is_instance_valid(one):
		one.queue_free()
	_indoor_npc_actors.erase(npc_id)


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


func get_nearby_indoor_npcs(world_pos: Vector3, max_radius: float = 2.9) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var max_d2 := max_radius * max_radius
	for nid_v in _indoor_npc_actors.keys():
		var act := _indoor_npc_actors[nid_v] as ValleyResidentActor
		if act == null or not is_instance_valid(act):
			continue
		var d2 := Vector2(act.current_anchor_pos.x - world_pos.x, act.current_anchor_pos.z - world_pos.z).length_squared()
		if d2 <= max_d2:
			out.append({"npc_id": String(nid_v), "pos": act.current_anchor_pos, "dist": sqrt(d2)})
	out.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return float(x.get("dist", 99.0)) < float(y.get("dist", 99.0)))
	return out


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
	if _lamp_states.has(uid):
		return bool(_lamp_states[uid])
	if IsleInteriorSpecsScript.is_player_home_site(site_id) and home != null:
		return home.get_lamp_state(room_id, uid, true)
	return true


func is_furniture_hearth_lit(uid: String) -> bool:
	if _hearth_states.has(uid):
		return bool(_hearth_states[uid])
	if IsleInteriorSpecsScript.is_player_home_site(site_id) and home != null:
		return home.get_hearth_state(room_id, uid, true)
	return true


func _apply_lamp_visual_state(node: Node3D, is_on: bool) -> void:
	## Synchronizes emissive lamp glass surfaces (via ValleySceneLoader lamp_off) and procedural unshaded shades.
	if node == null or not is_instance_valid(node):
		return
	var rebind_targets: Array[Node3D] = []
	if node.has_meta("_mv_glass_mode"):
		rebind_targets.append(node)
	for ch in node.find_children("*", "Node3D", true, false):
		var c3 := ch as Node3D
		if c3 != null and c3.has_meta("_mv_glass_mode"):
			rebind_targets.append(c3)
	if catalog != null and not rebind_targets.is_empty():
		for tgt in rebind_targets:
			var gmode := String(tgt.get_meta("_mv_glass_mode", "warm"))
			var rmp: Dictionary = tgt.get_meta("_mv_remap", {}) as Dictionary
			ValleySceneLoader.bind_block_materials_with_catalog(catalog, tgt, gmode, rmp, false, not is_on)
		return
	# Fallback for procedural StandardMaterial3D lamps (e.g. desk lamps / lanterns without catalog GLB glass)
	for m_v in node.find_children("*", "MeshInstance3D", true, false):
		var mi := m_v as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var mat := mi.material_override as StandardMaterial3D
		if mat == null and mi.mesh.get_surface_count() > 0:
			mat = mi.mesh.surface_get_material(0) as StandardMaterial3D
		if mat == null:
			continue
		var looks_emissive := (mat.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED) or mat.emission_enabled or mi.has_meta("_mv_lamp_orig_col")
		if not looks_emissive:
			continue
		if not mi.has_meta("_mv_lamp_orig_col"):
			var dup := mat.duplicate() as StandardMaterial3D
			mi.material_override = dup
			mi.set_meta("_mv_lamp_orig_col", dup.albedo_color)
			mi.set_meta("_mv_lamp_orig_unshaded", dup.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED)
			mi.set_meta("_mv_lamp_orig_em", dup.emission_enabled)
			mat = dup
		var orig_c: Color = mi.get_meta("_mv_lamp_orig_col", mat.albedo_color) as Color
		var orig_unsh := bool(mi.get_meta("_mv_lamp_orig_unshaded", false))
		var orig_em := bool(mi.get_meta("_mv_lamp_orig_em", false))
		if is_on:
			mat.albedo_color = orig_c
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED if orig_unsh else BaseMaterial3D.SHADING_MODE_PER_PIXEL
			mat.emission_enabled = orig_em
		else:
			mat.albedo_color = Color(maxf(orig_c.r * 0.62, 0.22), maxf(orig_c.g * 0.60, 0.20), maxf(orig_c.b * 0.64, 0.22), orig_c.a)
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
			mat.emission_enabled = false


func _apply_hearth_visual_state(node: Node3D, is_lit: bool) -> void:
	if node == null or not is_instance_valid(node):
		return
	for ch in node.find_children("*", "Node3D", true, false):
		var c3 := ch as Node3D
		if c3 == null:
			continue
		var cname := c3.name.to_lower()
		if cname == "hearthflame" or cname.find("flame") >= 0 or cname.find("ember") >= 0:
			c3.visible = is_lit
	for lv in node.find_children("*", "OmniLight3D", true, false):
		var ol := lv as OmniLight3D
		if ol != null:
			ol.visible = is_lit
	_apply_lamp_visual_state(node, is_lit)


func apply_furniture_light(uid: String, next_on: bool) -> Dictionary:
	var n := get_furniture_node(uid)
	if n == null or not is_instance_valid(n):
		return {"ok": false, "reason": "not_found"}
	var lights := n.find_children("*", "OmniLight3D", true, false)
	if lights.is_empty():
		return {"ok": false, "reason": "not_light"}
	_lamp_states[uid] = next_on
	for lv in lights:
		var ol := lv as OmniLight3D
		if ol != null:
			ol.visible = next_on
	_apply_lamp_visual_state(n, next_on)
	_apply_indoor_light_budget()
	return {"ok": true, "is_on": next_on}


func apply_furniture_hearth(uid: String, next_lit: bool) -> Dictionary:
	var n := get_furniture_node(uid)
	if n == null or not is_instance_valid(n):
		return {"ok": false, "reason": "not_found"}
	_hearth_states[uid] = next_lit
	_apply_hearth_visual_state(n, next_lit)
	_apply_indoor_light_budget()
	return {"ok": true, "is_lit": next_lit}


func pick_indoor_npc_by_ray(ro: Vector3, rd: Vector3) -> Dictionary:
	## Exact 3D upright/seated-volume ray picking for indoor NPCs (zero vertical offset at -28.5 deg pitch!).
	var best_id := ""
	var best_t := INF
	var best_pos := Vector3.ZERO
	for nid_v in _indoor_npc_actors.keys():
		var act := _indoor_npc_actors[nid_v] as ValleyResidentActor
		if act == null or not is_instance_valid(act) or not act.visible:
			continue
		var p := act.current_anchor_pos
		var aabb: AABB = act.get_pick_aabb() if act.has_method("get_pick_aabb") else AABB(Vector3(p.x - 0.78, p.y, p.z - 0.62), Vector3(1.56, 2.75, 1.24))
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


func _is_item_pickable_in_current_mode(uid: String, iid: String) -> bool:
	if site_id == "cafe_shop" and not decor_mode:
		if db != null and db.item_has_tag(iid, "seat"):
			return true
		if uid == "cf_counter" or iid == "furn_cafe_curved_counter":
			return true
		return false
	return true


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
		if not _is_item_pickable_in_current_mode(uid, iid):
			continue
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
			var has_cached := n.has_meta("_pick_mesh_xf") and (n.get_meta("_pick_mesh_xf") as Transform3D) == n.transform
			var has_mesh_b := false
			var mesh_aabb := AABB()
			if has_cached:
				has_mesh_b = bool(n.get_meta("_pick_mesh_has", false))
				if has_mesh_b:
					mesh_aabb = n.get_meta("_pick_mesh_aabb") as AABB
			else:
				var st := {"has": false, "aabb": AABB()}
				_merge_mesh_bounds_recursive(n, Transform3D.IDENTITY, st)
				has_mesh_b = bool(st["has"])
				if has_mesh_b:
					mesh_aabb = (st["aabb"] as AABB).grow(0.06)
				n.set_meta("_pick_mesh_xf", n.transform)
				n.set_meta("_pick_mesh_has", has_mesh_b)
				n.set_meta("_pick_mesh_aabb", mesh_aabb)
			if has_mesh_b:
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
		var uid := String(it.get("uid", ""))
		var iid := String(it.get("id", ""))
		if not _is_item_pickable_in_current_mode(uid, iid):
			continue
		var rot := int(it.get("rot", 0))
		var fp := IsleRoomLayoutScript.get_item_footprint(iid, db, rot)
		var r := Rect2i(int(it.get("x2", 0)), int(it.get("z2", 0)), fp.x, fp.y)
		if r.has_point(c):
			var layer := IsleRoomLayoutScript.get_item_place_layer(iid, db)
			var prio := 3 if layer == "surface" else (2 if layer == "floor" else (1 if layer == "wall" else 0))
			if prio >= best_prio:
				best_prio = prio
				best_uid = uid
	return best_uid


func _sync_indoor_2d_billboards() -> void:
	if _indoor_npc_actors.is_empty() and _billboard_nodes.is_empty():
		return
	var pitch_d := player_actor.cam_pitch_deg if player_actor != null else (float(game.get("cam_pitch_deg")) if game != null else -28.5)
	var yaw_d := player_actor.cam_yaw_deg if player_actor != null else (float(game.get("cam_yaw_deg")) if game != null else 0.0)
	for nid_v in _indoor_npc_actors.keys():
		var act := _indoor_npc_actors[nid_v] as ValleyResidentActor
		if act != null and is_instance_valid(act):
			act.sync_to_camera(pitch_d, yaw_d)
	for fn in _billboard_nodes:
		if fn != null and is_instance_valid(fn):
			IsleCritterSpriteForgeScript.sync_billboard_to_camera(fn, pitch_d, yaw_d)


func _tick_indoor_3d_critters() -> void:
	var c_idx := 0
	for fn in _live_sea_nodes:
		if fn != null and is_instance_valid(fn):
			IsleCritterSea3DScript.animate_sea_3d(fn.get_meta("live_sea_3d") as Node3D, _critter_anim_time, float(c_idx) * 1.41)
		c_idx += 1
	for fn in _live_bug_nodes:
		if fn != null and is_instance_valid(fn):
			var lb := fn.get_meta("live_bug_3d") as Node3D
			var b_kind := String(lb.get_meta("critter_kind", "beetle")) if (lb != null and is_instance_valid(lb)) else "beetle"
			var b_fly := (b_kind in ["butterfly", "dragonfly", "bee", "firefly"])
			IsleCritterBug3DScript.animate_bug_3d(lb, _critter_anim_time, float(c_idx) * 1.41, NAN, b_fly, false, "idle")
		c_idx += 1
	# G5 Live Indoor Habitats (2D Lissajous fish + 3D bugs + 3D sea creatures reflecting activity_pct)
	for hi in range(_live_habitats.size() - 1, -1, -1):
		var hrec: Dictionary = _live_habitats[hi]
		var hnode: Node3D = hrec.get("node", null) as Node3D
		if hnode == null or not is_instance_valid(hnode):
			_live_habitats.remove_at(hi)
			continue
		var bounds: AABB = hrec.get("bounds", AABB()) as AABB
		var act_pct: int = clampi(int(hrec.get("activity_pct", 100)), 25, 100)
		var act_mult := lerpf(0.45, 1.05, clampf(float(act_pct) / 100.0, 0.0, 1.0))
		var f_sprites: Array = hrec.get("fish_sprites", []) as Array
		if not f_sprites.is_empty():
			IsleCritterSpriteForgeScript.update_tank_fish_group(f_sprites, _critter_anim_time, bounds, act_pct)
		var sea_list: Array = hrec.get("sea_entries", []) as Array
		for se_v in sea_list:
			var se := se_v as Dictionary
			var s3d := se.get("node", null) as Node3D
			if s3d == null or not is_instance_valid(s3d):
				continue
			IsleCritterSea3DScript.animate_sea_3d(s3d, _critter_anim_time * act_mult, float(se.get("phase", 0.0)))
			if bool(se.get("swim", false)) and bounds.size.length_squared() > 1e-6:
				var swim_b := AABB(
					Vector3(bounds.position.x, bounds.position.y + bounds.size.y * 0.18, bounds.position.z),
					Vector3(bounds.size.x, bounds.size.y * 0.72, bounds.size.z)
				)
				s3d.position = IsleCritterSpriteForgeScript.get_tank_swim_position(_critter_anim_time * 0.42, int(se.get("idx", 0)) + 3, swim_b, act_mult)
		var bug_list: Array = hrec.get("bug_entries", []) as Array
		for be_v in bug_list:
			var be := be_v as Dictionary
			var b3d := be.get("node", null) as Node3D
			if b3d == null or not is_instance_valid(b3d):
				continue
			var is_fly := bool(be.get("is_fly", false))
			var heading_yaw := NAN
			if is_fly and bounds.size.length_squared() > 1e-6:
				var fly_b := AABB(
					Vector3(bounds.position.x, bounds.position.y + bounds.size.y * 0.28, bounds.position.z),
					Vector3(bounds.size.x, bounds.size.y * 0.66, bounds.size.z)
				)
				var st := IsleCritterSpriteForgeScript.get_tank_swim_state(_critter_anim_time * 0.68, int(be.get("idx", 0)), fly_b, act_mult)
				b3d.position = st["position"] as Vector3
				var vel := st["velocity"] as Vector3
				if vel.x * vel.x + vel.z * vel.z > 0.0001:
					heading_yaw = atan2(vel.x, vel.z)
			IsleCritterBug3DScript.animate_bug_3d(b3d, _critter_anim_time * act_mult, float(be.get("phase", 0.0)), heading_yaw, is_fly, is_fly, "idle")


func pick_window_hit_by_ray(ro: Vector3, rd: Vector3) -> Dictionary:
	## 3D ray picking against mounted interior windows (back / left / right walls) for interactive curtains.
	var wins: Array = current_spec.get("windows", []) as Array
	if wins.is_empty():
		return {}
	var best_idx := -1
	var best_t := INF
	var best_pos := Vector3.ZERO
	var best_closed := false
	for i in range(wins.size()):
		var wd := wins[i] as Dictionary
		var wall := String(wd.get("wall", "back")).strip_edges().to_lower()
		if not (wall in ["back", "left", "right"]):
			continue
		var tr := _window_transform_for_spec(wd)
		var wpos: Vector3 = tr["pos"] as Vector3
		var half_ext := Vector3(1.52, 1.45, 0.48) if wall == "back" else Vector3(0.48, 1.45, 1.52)
		var aabb := AABB(wpos - half_ext, half_ext * 2.0)
		var pt: Variant = aabb.intersects_ray(ro, rd)
		if pt != null:
			var t := ((pt as Vector3) - ro).dot(rd)
			if t >= 0.0 and t < best_t:
				best_t = t
				best_idx = i
				best_pos = wpos
				best_closed = _is_window_closed(i)
	if best_idx < 0:
		return {}
	return {"win_idx": best_idx, "closed": best_closed, "pos": best_pos, "t": best_t}


func _resolve_session() -> Variant:
	if game != null:
		var k: Variant = game.get("isle_kernel")
		if k != null:
			return k.get("session")
	return null


func apply_window_curtain_visual(win_idx: int, next_closed: bool, play_sfx: bool = true) -> Dictionary:
	var wins: Array = current_spec.get("windows", []) as Array
	if win_idx < 0 or win_idx >= wins.size():
		return {"ok": false, "reason": "invalid_window_index"}
	var wpos := Vector3.ZERO
	var found_rec := false
	for rec in _window_records:
		if int(rec.get("idx", -1)) == win_idx:
			rec["closed"] = next_closed
			wpos = rec.get("pos", Vector3.ZERO) as Vector3
			found_rec = true
			var curtains: Variant = rec.get("curtains", null)
			if curtains != null and is_instance_valid(curtains) and curtains.has_method("set_closed"):
				curtains.call("set_closed", next_closed, true)
			var wl := rec.get("light", null) as OmniLight3D
			if wl != null and is_instance_valid(wl):
				wl.visible = not next_closed
			break
	if not found_rec:
		var wd := wins[win_idx] as Dictionary
		wpos = _window_transform_for_spec(wd).get("pos", Vector3.ZERO) as Vector3
	if play_sfx and game != null:
		ValleyToyboxSfxScript.play("curtain_close" if next_closed else "curtain_open", game)
	var h := _effective_render_hour()
	_sync_room_lighting_override(true)
	if game != null and game.has_method("apply_visual_render_hour"):
		game.call("apply_visual_render_hour", h)
	_sync_window_lights(h)
	_rebuild_window_lighting_rig()
	_sync_indoor_fill_light(h)
	_sync_indoor_motes(h)
	_apply_indoor_light_budget()
	return {"ok": true, "win_idx": win_idx, "closed": next_closed, "world_pos": wpos}


func toggle_window_curtain(win_idx: int, session: Variant = null) -> Dictionary:
	## Opens or closes the pleated ValleyCurtains on window `win_idx`, persists commit-first into IsleHome,
	## toggles window daylight bounce OmniLight3D, and rebuilds volumetric sunbeams & floor patches live!
	var wins: Array = current_spec.get("windows", []) as Array
	if win_idx < 0 or win_idx >= wins.size():
		return {"ok": false, "reason": "invalid_window_index"}
	var next_closed := not _is_window_closed(win_idx)
	if IsleInteriorSpecsScript.is_player_home_site(site_id) and home != null:
		var sess: Variant = session if session != null else _resolve_session()
		if sess == null:
			return {"ok": false, "reason": "missing_session"}
		var rid := room_id
		var saved: Dictionary = sess.commit_op("player", "toggle_window_curtain", func() -> Dictionary:
			home.set_window_curtain(rid, win_idx, next_closed)
			return {"ok": true}
		, "", {}, true, PackedStringArray(["homes"]))
		if not saved.ok:
			return saved
	return apply_window_curtain_visual(win_idx, next_closed, true)


func is_camp_tent() -> bool:
	return is_active and String(current_spec.get("style", "")) == "camp_tent"


func resolve_floor_surface_at(wx: float, wz: float) -> String:
	## Resolves tactile indoor footstep material ("rug", "mat", "tile", or "wood") at local (wx, wz).
	if not is_active:
		return "wood"
	var c2 := IsleRoomLayoutScript.world_to_cell2(wx, wz)
	var items := get_room_items()
	for it_v in items:
		var it := it_v as Dictionary
		var iid := String(it.get("id", ""))
		if iid.is_empty():
			continue
		if IsleRoomLayoutScript.get_item_place_layer(iid, db) != "rug":
			continue
		var rot := int(it.get("rot", 0))
		var fp := IsleRoomLayoutScript.get_item_footprint(iid, db, rot)
		var r := Rect2i(int(it.get("x2", 0)), int(it.get("z2", 0)), fp.x, fp.y)
		if r.has_point(c2):
			var low_id := iid.to_lower()
			if "tatami" in low_id or "straw" in low_id or "bamboo" in low_id or "rush" in low_id or "mat" in low_id:
				return "mat"
			return "rug"
	if is_camp_tent():
		return "mat"
	var finish_d: Dictionary = current_spec.get("finishes", {}) as Dictionary if current_spec.get("finishes") is Dictionary else {}
	var eff_theme := String(finish_d.get("floor", current_spec.get("theme", "oak_warm")))
	var raw_zones: Variant = current_spec.get("floor_zones", [])
	if raw_zones is Array:
		for zv in (raw_zones as Array):
			if not (zv is Dictionary):
				continue
			var zd := zv as Dictionary
			var z_th := String(zd.get("theme", ""))
			if z_th.is_empty():
				continue
			if zd.has("rect") and zd["rect"] is Array and (zd["rect"] as Array).size() >= 4:
				var ra := zd["rect"] as Array
				var rx := float(ra[0])
				var rz := float(ra[1])
				var rw := float(ra[2])
				var rd := float(ra[3])
				if wx >= rx and wx <= rx + rw and wz >= rz and wz <= rz + rd:
					eff_theme = z_th
			elif zd.has("min_x"):
				if wx >= float(zd.get("min_x", 0.0)) and wx <= float(zd.get("max_x", 0.0)) and wz >= float(zd.get("min_z", 0.0)) and wz <= float(zd.get("max_z", 0.0)):
					eff_theme = z_th
	var low_th := eff_theme.to_lower()
	if low_th in ["terracotta_bakery", "slate_studio"] or "stone" in low_th or "tile" in low_th or "terracotta" in low_th or "brick" in low_th or "slate" in low_th:
		return "tile"
	return "wood"


func get_open_window_ratio() -> float:
	if not is_active or String(current_spec.get("style", "")) == "camp_tent":
		return 0.0
	var wins: Array = current_spec.get("windows", []) as Array
	var total_w := 0
	var open_w := 0
	for i in range(wins.size()):
		var wd := wins[i] as Dictionary
		var wall := String(wd.get("wall", "back")).strip_edges().to_lower()
		if wall in ["back", "left", "right"]:
			total_w += 1
			if not _is_window_closed(i):
				open_w += 1
	if total_w <= 0:
		return 0.0
	return clampf(float(open_w) / float(total_w), 0.0, 1.0)


func has_lit_hearth() -> bool:
	if not is_active or _hearth_flames.is_empty():
		return false
	for rec in _hearth_flames:
		var uid := String(rec.get("uid", ""))
		if not uid.is_empty() and is_furniture_hearth_lit(uid):
			return true
	return false


func has_open_window() -> bool:
	return get_open_window_ratio() > 0.0


func is_ceiling_light_on() -> bool:
	if IsleInteriorSpecsScript.is_player_home_site(site_id) and home != null:
		return home.is_ceiling_light_on(room_id)
	return true


func apply_ceiling_light_visual(play_sfx: bool = true) -> void:
	if not is_active or not IsleInteriorSpecsScript.is_player_home_site(site_id) or home == null:
		return
	var is_on := is_ceiling_light_on()
	if play_sfx and game != null:
		ValleyToyboxSfxScript.play("lamp_on" if is_on else "lamp_off", game)
	var h := _effective_render_hour()
	_sync_room_lighting_override(true)
	if game != null and game.has_method("apply_visual_render_hour"):
		game.call("apply_visual_render_hour", h)
	_sync_indoor_fill_light(h)
	_sync_window_lights(h)
	_sync_indoor_motes(h)
	_apply_indoor_light_budget()


func toggle_ceiling_light(session: Variant = null) -> Dictionary:
	if not is_active or not IsleInteriorSpecsScript.is_player_home_site(site_id) or home == null:
		return {"ok": false, "reason": "not_own_home"}
	var next_on := not is_ceiling_light_on()
	var sess: Variant = session if session != null else _resolve_session()
	if sess == null:
		return {"ok": false, "reason": "missing_session"}
	var rid := room_id
	var saved: Dictionary = sess.commit_op("player", "toggle_ceiling_light", func() -> Dictionary:
		home.set_ceiling_light_on(rid, next_on)
		return {"ok": true, "room_id": rid, "ceiling_light_on": next_on}
	, "", {}, true, PackedStringArray(["homes"]))
	if not saved.ok:
		return saved
	apply_ceiling_light_visual(true)
	return saved


func _sync_room_lighting_override(entering: bool) -> void:
	var has_win := has_open_window() if entering else true
	var ceil_on := is_ceiling_light_on() if entering else true
	if game != null and game.has_method("set_indoor_lighting_override"):
		game.call("set_indoor_lighting_override", entering, has_win, ceil_on)
	elif catalog != null and catalog.has_method("set_indoor_room_lighting_state"):
		catalog.call("set_indoor_room_lighting_state", entering, has_win, ceil_on)


func tick_lighting(hour_val: float) -> void:
	## Smoothly updates indoor sunbeams, window bounce lights, and sunlit dust motes when solar hour shifts > 0.08h.
	if not is_active:
		return
	var eff_h := _effective_render_hour() if visual_light_preview_idx >= 0 else hour_val
	var dh := absf(eff_h - _last_lighting_hour)
	if dh > 12.0:
		dh = 24.0 - dh
	if _last_lighting_hour > -50.0 and dh <= 0.08:
		return
	_last_lighting_hour = eff_h
	_sync_indoor_fill_light(eff_h)
	_sync_window_lights(eff_h)
	_rebuild_window_lighting_rig()
	_sync_indoor_motes(eff_h)


func refresh_indoor_motes() -> void:
	if not is_active:
		return
	_motes_active = false
	_sync_indoor_motes(_effective_render_hour())


func tick(delta: float) -> void:
	if not is_active or player_actor == null:
		return
	_critter_anim_time += delta
	_sync_indoor_2d_billboards()
	_tick_indoor_3d_critters()
	_sync_decor_ui_room_draft_preview()
	tick_lighting(_effective_render_hour())
	_tick_indoor_hearths(delta)
	if _entry_cooldown_s > 0.0:
		_entry_cooldown_s = maxf(0.0, _entry_cooldown_s - delta)
		return
	if decor_mode or not player_actor.visible or not player_actor_placed:
		return
	var k_chk: Variant = _resolve_kernel()
	var is_visiting_guest: bool = k_chk != null and is_instance_valid(k_chk) and k_chk.has_method("is_visiting_home") and bool(k_chk.call("is_visiting_home"))
	var is_ph_tick: bool = (not is_visiting_guest) and IsleInteriorSpecsScript.is_player_home_site(site_id)
	var follow_clover := true
	if is_ph_tick and k_chk != null and is_instance_valid(k_chk):
		follow_clover = IsleIndoorWorldScript.stage_follows_resident(k_chk, "clover")
	var p := player_actor.current_anchor_pos
	var p2 := Vector2(p.x, p.z)

	var pending_kind := ""
	if player_controller != null and player_controller.get("_pending_action") is Dictionary:
		pending_kind = String((player_controller.get("_pending_action") as Dictionary).get("kind", ""))

	# Check coir front exit mat (trigger only when walking onto the door threshold, never hijacking furniture/NPC actions!)
	var exit_rect: Rect2 = current_mask_info.get("exit_rect", Rect2()) as Rect2
	if exit_rect.has_area() and exit_rect.has_point(p2) and (pending_kind.is_empty() or pending_kind == "exit_interior"):
		if player_controller == null or player_controller.call("is_moving"):
			_entry_cooldown_s = 0.5
			if follow_clover:
				exit_requested.emit()
			elif k_chk != null and is_instance_valid(k_chk):
				var hl_ex: Variant = k_chk.get("hero_life")
				if not (hl_ex != null and bool(hl_ex.get("indoors")) and String(hl_ex.get("travel_phase")) == "exit"):
					if k_chk.has_method("exit_interior_for_clover"):
						k_chk.call("exit_interior_for_clover")
			return

	# Check inter-room doorway / stair triggers (never hijack when walking toward furniture or NPCs!)
	var links: Array = current_mask_info.get("links", []) as Array
	for lk_v in links:
		var lk := lk_v as Dictionary
		var lr: Rect2 = lk.get("rect", Rect2()) as Rect2
		if lr.has_area() and lr.has_point(p2) and (pending_kind.is_empty() or pending_kind == "switch_room"):
			if player_controller == null or player_controller.call("is_moving"):
				_entry_cooldown_s = 0.5
				var tr_s := String(lk.get("target_room", "main"))
				var ent_s := String(lk.get("entry", "front"))
				if follow_clover:
					room_switch_requested.emit(tr_s, ent_s)
				elif k_chk != null and is_instance_valid(k_chk):
					var hl_sw: Variant = k_chk.get("hero_life")
					if not (hl_sw != null and bool(hl_sw.get("indoors")) and String(hl_sw.get("travel_phase")) == "door"):
						var iw_sw: Variant = k_chk.get("indoor_world")
						if iw_sw != null:
							iw_sw.switch_room_for(k_chk, "clover", tr_s, ent_s)
				return


static func _compute_shell_signature(spec: Dictionary) -> String:
	return "%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s" % [
		String(spec.get("style", "")),
		str(spec.get("width_m", 0)),
		str(spec.get("depth_m", 0)),
		str(spec.get("wall_height_m", 0)),
		String(spec.get("theme", "")),
		String(spec.get("exit_side", "front")),
		JSON.stringify(spec.get("finishes", {})),
		JSON.stringify(spec.get("partition", {})),
		JSON.stringify(spec.get("room_doors", [])),
		JSON.stringify(spec.get("windows", [])),
		JSON.stringify(spec.get("party_wall_sides", [])),
	]


func _resolve_current_spec() -> Dictionary:
	if IsleInteriorSpecsScript.is_player_home_site(site_id) and home != null:
		return home.get_room_spec(room_id, _home_party_walls)
	return IsleInteriorSpecsScript.site_room_spec(site_id, room_id, _custom_site_ctx)


func _rebuild_room_scene(rebuild_shell: bool, defer_lighting_sync: bool = false) -> void:
	current_spec = _resolve_current_spec()
	current_mask_info = IsleInteriorSpecsScript.build_mask_info(current_spec)
	var items := get_room_items()

	if not is_inside_tree():
		walk.rebuild(current_mask_info, items, db)
		return

	if rebuild_shell:
		_teardown_interior_nodes()
		if catalog != null:
			_shell_node = RoomShellBuilderScript.build_room_node(current_spec, catalog)
			add_child(_shell_node)
			if site_id == Cabin.SITE:
				IsleItemModelForgeScript.dress_showroom(_shell_node, current_spec)

			_windows_holder = Node3D.new()
			_windows_holder.name = "InteriorWindows"
			add_child(_windows_holder)
			_spawn_room_windows()

			_alcoves_holder = Node3D.new()
			_alcoves_holder.name = "InteriorPartyWallAlcoves"
			add_child(_alcoves_holder)
			_spawn_party_wall_alcoves()

			_stairs_holder = Node3D.new()
			_stairs_holder.name = "InteriorLoftStairs"
			add_child(_stairs_holder)
			_spawn_loft_stairs()

		_ambient_light = OmniLight3D.new()
		_ambient_light.name = "InteriorCozyBounce"
		_ambient_light.position = Vector3(0.0, float(current_spec.get("wall_height_m", 4.2)) * 0.72, 0.25)
		_ambient_light.omni_range = maxf(float(current_spec.get("width_m", 9.6)), float(current_spec.get("depth_m", 7.2))) * 1.15
		_ambient_light.shadow_enabled = false
		add_child(_ambient_light)

		_furniture_holder = Node3D.new()
		_furniture_holder.name = "InteriorFurniture"
		add_child(_furniture_holder)
		_exhibition_holder = Node3D.new()
		_exhibition_holder.name = "CabinExhibitionPlinths"
		add_child(_exhibition_holder)
		_partner_gift_holder = Node3D.new()
		_partner_gift_holder.name = "PartnerUpstairsGifts"
		add_child(_partner_gift_holder)
		_context_chemistry = UgcContextChemistryScript.new()
		_context_chemistry.name = "InteriorContextChemistry"
		add_child(_context_chemistry)
		_last_shell_signature = _compute_shell_signature(current_spec)
		if not defer_lighting_sync:
			var init_h := _effective_render_hour()
			_last_lighting_hour = init_h
			_sync_room_lighting_override(true)
			if game != null and game.has_method("apply_visual_render_hour"):
				game.call("apply_visual_render_hour", init_h)
			_sync_indoor_fill_light(init_h)
			_sync_window_lights(init_h)
			if catalog != null:
				_rebuild_window_lighting_rig()
			_sync_indoor_motes(init_h)

	_rebuild_furniture_nodes()
	walk.rebuild(current_mask_info, items, db, _collect_indoor_solid_rects())
	if rebuild_shell and is_active and site_id == "cafe_shop":
		var k_re: Variant = _resolve_kernel()
		if k_re != null and is_instance_valid(k_re) and k_re.has_method("is_on_harbor") and bool(k_re.call("is_on_harbor")):
			var hp_re: Variant = k_re.get("harbor_peers")
			if hp_re != null and is_instance_valid(hp_re):
				if hp_re.has_method("ensure_indoor_peers_root"):
					hp_re.call("ensure_indoor_peers_root", self)
				if hp_re.has_method("refresh_for_local_zone"):
					hp_re.call("refresh_for_local_zone")


static func _accum_indoor_mesh_xz(node: Node, rel_xf: Transform3D, out_st: Dictionary) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		var nm := mi.name.to_lower()
		if mi.visible and mi.mesh != null and nm.find("shadow") < 0 and nm.find("steam") < 0 and nm.find("smoke") < 0 and nm.find("flame") < 0:
			var bb := mi.mesh.get_aabb()
			if bb.size.length_squared() > 0.00001:
				var p0 := bb.position
				var s0 := bb.size
				var lmin := Vector3(INF, INF, INF)
				var lmax := Vector3(-INF, -INF, -INF)
				for ix in [0.0, 1.0]:
					for iy in [0.0, 1.0]:
						for iz in [0.0, 1.0]:
							var pt := rel_xf * Vector3(p0.x + s0.x * ix, p0.y + s0.y * iy, p0.z + s0.z * iz)
							lmin = lmin.min(pt)
							lmax = lmax.max(pt)
				# Ignore ceiling pendants (min_y > 1.75m) and flat decals/rugs (max_y < 0.04m)
				if lmin.y <= 1.75 and lmax.y >= 0.04:
					out_st["min_x"] = minf(float(out_st["min_x"]), lmin.x)
					out_st["max_x"] = maxf(float(out_st["max_x"]), lmax.x)
					out_st["min_z"] = minf(float(out_st["min_z"]), lmin.z)
					out_st["max_z"] = maxf(float(out_st["max_z"]), lmax.z)
					out_st["found"] = true
	for ch in node.get_children():
		if ch is Node3D:
			_accum_indoor_mesh_xz(ch, rel_xf * (ch as Node3D).transform, out_st)
		else:
			_accum_indoor_mesh_xz(ch, rel_xf, out_st)


func _collect_indoor_solid_rects() -> Array[Rect2]:
	var rects: Array[Rect2] = []
	if _furniture_holder == null or not is_instance_valid(_furniture_holder):
		return rects
	# Manager Cabin showroom items run at 1.0x scale with wide decorative retail plinths (+0.42m)
	# that intentionally sit flush against 0.5m showroom walkways; logical fp cells govern showroom collision.
	# In IsleCabin main lobby, also reserve the two G10 quiet-alcove exhibition plinth footprints.
	if site_id == Cabin.SITE:
		if room_id == "main":
			for pl_v in _exhibition_plinth_nodes.values():
				var pl_n := pl_v as Node3D
				if pl_n != null and is_instance_valid(pl_n):
					rects.append(Rect2(pl_n.position.x - 0.46, pl_n.position.z - 0.46, 0.92, 0.92))
		return rects
	var items := get_room_items()
	for it_v in items:
		if not (it_v is Dictionary):
			continue
		var it := it_v as Dictionary
		var uid := String(it.get("uid", ""))
		var iid := String(it.get("id", ""))
		var layer := IsleRoomLayoutScript.get_item_place_layer(iid, db)
		if layer == "rug" or layer == "wall":
			continue
		var node := _furniture_nodes.get(uid, null) as Node3D
		if node == null or not is_instance_valid(node):
			continue
		# Table-mounted surface items ride on a table host that is already solid
		if layer == "surface" and node.position.y > 0.25:
			continue
		var st := {"found": false, "min_x": INF, "max_x": -INF, "min_z": INF, "max_z": -INF}
		_accum_indoor_mesh_xz(node, node.transform, st)
		if not bool(st["found"]):
			continue
		var shrink := 0.06
		var x0 := float(st["min_x"]) + shrink
		var x1 := float(st["max_x"]) - shrink
		var z0 := float(st["min_z"]) + shrink
		var z1 := float(st["max_z"]) - shrink
		if x1 - x0 < 0.22:
			var mx := (x0 + x1) * 0.5
			x0 = mx - 0.11; x1 = mx + 0.11
		if z1 - z0 < 0.22:
			var mz := (z0 + z1) * 0.5
			z0 = mz - 0.11; z1 = mz + 0.11
		rects.append(Rect2(x0, z0, x1 - x0, z1 - z0))
	return rects


func _is_window_closed(win_idx: int) -> bool:
	if IsleInteriorSpecsScript.is_player_home_site(site_id) and home != null:
		return home.is_window_curtain_closed(room_id, win_idx)
	for rec in _window_records:
		if int(rec.get("idx", -1)) == win_idx:
			return bool(rec.get("closed", false))
	return false


func _window_transform_for_spec(wd: Dictionary) -> Dictionary:
	var hx := float(current_spec.get("width_m", 9.6)) * 0.5
	var hz := float(current_spec.get("depth_m", 7.2)) * 0.5
	var wall := String(wd.get("wall", "back")).strip_edges().to_lower()
	var off := float(wd.get("offset", 0.0))
	var wy := float(wd.get("y", 2.55))
	if wall == "left":
		return {
			"wall": "left",
			"pos": Vector3(-hx + 0.14, wy, off),
			"rig_pos": Vector3(-hx + 0.10, wy, off),
			"rot_y": 90.0,
			"normal": Vector3(1.0, 0.0, 0.0),
		}
	if wall == "right":
		return {
			"wall": "right",
			"pos": Vector3(hx - 0.14, wy, off),
			"rig_pos": Vector3(hx - 0.10, wy, off),
			"rot_y": -90.0,
			"normal": Vector3(-1.0, 0.0, 0.0),
		}
	return {
		"wall": "back",
		"pos": Vector3(off, wy, -hz + 0.14),
		"rig_pos": Vector3(off, wy, -hz + 0.10),
		"rot_y": 0.0,
		"normal": Vector3(0.0, 0.0, 1.0),
	}


func _spawn_room_windows() -> void:
	_window_records.clear()
	if _windows_holder == null or catalog == null:
		return
	var wins: Array = current_spec.get("windows", []) as Array
	for i in range(wins.size()):
		var wd := wins[i] as Dictionary
		var wall := String(wd.get("wall", "back")).strip_edges().to_lower()
		if not (wall in ["back", "left", "right"]):
			continue
		var tr := _window_transform_for_spec(wd)
		var bid := "in_window_curtains_large" if catalog.has_block("in_window_curtains_large") else "window_arched_frame"
		if not catalog.has_block(bid):
			continue
		var wn: Node3D = IsleItemModelForgeScript.instantiate_catalog_block(catalog, bid, "default")
		if wn == null:
			continue
		wn.name = "RoomWindow_%d" % i
		wn.position = tr["pos"] as Vector3
		wn.rotation_degrees.y = float(tr["rot_y"])
		_windows_holder.add_child(wn)

		var is_closed := _is_window_closed(i)
		var b_meta: Dictionary = catalog.get_block(bid)
		var curtains: Node3D = ValleyCurtainsScript.new(catalog, b_meta, {}, {})
		wn.add_child(curtains)
		curtains.set_closed(is_closed, false)

		var wl := OmniLight3D.new()
		wl.name = "WindowDaylightBounce_%d" % i
		wl.position = (tr["pos"] as Vector3) + (tr["normal"] as Vector3) * 0.92 + Vector3(0.0, -0.28, 0.0)
		wl.omni_range = 6.2
		wl.omni_attenuation = 1.45
		wl.shadow_enabled = false
		wl.light_color = Color("#FFF4DE")
		wl.light_energy = 0.32
		wl.visible = not is_closed
		_windows_holder.add_child(wl)

		_window_records.append({
			"idx": i,
			"wall": wall,
			"pos": tr["pos"],
			"rig_pos": tr["rig_pos"],
			"rot_y": float(tr["rot_y"]),
			"normal": tr["normal"],
			"node": wn,
			"curtains": curtains,
			"light": wl,
			"closed": is_closed,
		})


func _spawn_party_wall_alcoves() -> void:
	## Spawns recessed brick-and-timber arched book & warm sconce alcoves flush (<= 0.14m protrusion)
	## along shared rowhouse party walls (`party_wall_sides`), cleanly avoiding side doors & stairs!
	if _alcoves_holder == null or catalog == null:
		return
	var p_sides: Array = current_spec.get("party_wall_sides", []) as Array if current_spec.get("party_wall_sides") is Array else []
	if p_sides.is_empty():
		return
	var w_m := float(current_spec.get("width_m", 12.4))
	var d_m := float(current_spec.get("depth_m", 9.0))
	var wh_m := float(current_spec.get("wall_height_m", 5.5))
	var hx := w_m * 0.5
	var hz := d_m * 0.5
	var seg_d := d_m * 0.25
	var th_id := String(current_spec.get("theme", "oak_warm"))
	var th: Dictionary = RoomShellBuilderScript.get_theme_by_id(th_id)
	var trim_ramp := String(th.get("trim", "wood_dark"))
	var wood_ramp := String(th.get("floor_a", "wood_oak"))
	var stone_ramp := "stone_slate" if th_id in ["slate_studio", "navy_library"] else "stone_warm"
	var brick_ramp := "terracotta_pot"
	var mat := catalog.get_surface_material("palette", "warm", {}, false)

	var alc_w := clampf(seg_d - 0.24, 1.66, 2.04)
	var half_aw := alc_w * 0.5
	var top_y := minf(3.62, wh_m * 0.74 - 0.18)

	for s_v in p_sides:
		var side := String(s_v).strip_edges().to_lower()
		if side != "left" and side != "right":
			continue
		var sign_in := 1.0 if side == "left" else -1.0
		var wall_x := -hx if side == "left" else hx
		var openings: Array[Vector2] = RoomShellBuilderScript.side_door_openings_z(current_spec, side)
		# Prefer Segment 1 (center -hz*0.25, wall height = 0.74*wall_h) so alcove never straddles cutaway step;
		# fall back to Segment 0 (center -hz*0.75, full wall_h) if a side room_door overlaps Segment 1!
		var z_cands: Array[float] = [-hz * 0.25, -hz * 0.75]
		var alc_z := z_cands[0]
		for zc in z_cands:
			var clear_z := true
			for op in openings:
				if zc + half_aw + 0.14 > op.x and zc - half_aw - 0.14 < op.y:
					clear_z = false
					break
			if clear_z:
				alc_z = zc
				break

		var ctx := UgcProceduralAssetBuilder.BuildCtx.new(catalog)
		var _box := func(depth_in: float, h: float, w_z: float, x_in_center: float, y_c: float, z_off: float, ramp: String) -> void:
			ctx.add_box(Vector3(depth_in, h, w_z), Vector3(sign_in * x_in_center, y_c, z_off), ramp)

		# 1. Recessed warm brick masonry backing (flush 0.00..0.036m) + horizontal mortar courses
		var inner_w := alc_w - 0.34
		var arch_spring_y := minf(2.94, top_y - 0.64)
		var sill_y := 1.00
		var back_h := maxf(1.20, arch_spring_y + 0.36 - (sill_y + 0.08))
		_box.call(0.030, back_h, inner_w, 0.015, sill_y + 0.08 + back_h * 0.5, 0.0, brick_ramp)
		for ci in range(4):
			var cy := sill_y + 0.36 + float(ci) * 0.48
			if cy < arch_spring_y + 0.12:
				_box.call(0.038, 0.032, inner_w - 0.06, 0.019, cy, 0.0, stone_ramp)

		# 2. Corbeled timber & stone sill ledge (max protrusion = 0.134m <= 0.14m!)
		_box.call(0.134, 0.10, alc_w + 0.14, 0.067, sill_y, 0.0, trim_ramp)
		_box.call(0.120, 0.045, alc_w + 0.06, 0.060, sill_y + 0.072, 0.0, wood_ramp)
		for cor_s in [-1.0, 1.0]:
			_box.call(0.105, 0.14, 0.16, 0.0525, sill_y - 0.11, cor_s * (half_aw - 0.16), stone_ramp)

		# 3. Twin pilasters + stepped stone/wood arch crown & brass keystone
		var pil_h := maxf(1.20, arch_spring_y - (sill_y + 0.05))
		for ps in [-1.0, 1.0]:
			_box.call(0.118, pil_h, 0.17, 0.059, sill_y + 0.05 + pil_h * 0.5, ps * (half_aw - 0.085), trim_ramp)
			_box.call(0.090, pil_h - 0.10, 0.08, 0.045, sill_y + 0.05 + pil_h * 0.5, ps * (half_aw - 0.19), stone_ramp)
		# 4-tier stepped arch surround
		var arch_tiers := [
			{"y": arch_spring_y + 0.09, "h": 0.16, "span_in": inner_w - 0.10},
			{"y": arch_spring_y + 0.25, "h": 0.16, "span_in": inner_w - 0.38},
			{"y": arch_spring_y + 0.41, "h": 0.15, "span_in": inner_w - 0.78},
		]
		for at in arch_tiers:
			var ay := float(at["y"])
			var ah := float(at["h"])
			var sp_in := maxf(0.24, float(at["span_in"]))
			var cheek_w := maxf(0.16, (alc_w - sp_in) * 0.5)
			for ps in [-1.0, 1.0]:
				_box.call(0.116, ah, cheek_w, 0.058, ay, ps * (half_aw - cheek_w * 0.5), trim_ramp)
				_box.call(0.088, ah, 0.09, 0.044, ay, ps * (sp_in * 0.5 + 0.045), stone_ramp)
		var crown_y := arch_spring_y + 0.55
		_box.call(0.124, 0.16, alc_w - 0.34, 0.062, crown_y, 0.0, trim_ramp)
		_box.call(0.132, 0.22, 0.24, 0.066, crown_y + 0.02, 0.0, stone_ramp)
		_box.call(0.135, 0.10, 0.10, 0.0675, crown_y + 0.02, 0.0, "brass_gold")

		# 4. Two recessed oak bookshelves w/ colorful pixel hardcover books & ceramic jar!
		var sh1_y := sill_y + 0.62
		var sh2_y := sill_y + 1.24
		_box.call(0.120, 0.065, inner_w + 0.04, 0.060, sh1_y, 0.0, wood_ramp)
		_box.call(0.120, 0.065, inner_w + 0.04, 0.060, sh2_y, 0.0, wood_ramp)
		var lower_books := [
			{"z": -0.56, "w": 0.11, "h": 0.34, "r": "fabric_coral"},
			{"z": -0.43, "w": 0.10, "h": 0.30, "r": "fabric_teal"},
			{"z": -0.31, "w": 0.11, "h": 0.36, "r": "fabric_navy"},
			{"z": -0.18, "w": 0.10, "h": 0.28, "r": "fabric_ochre"},
			{"z": -0.05, "w": 0.10, "h": 0.32, "r": "roof_moss_green"},
			{"z": 0.22, "w": 0.11, "h": 0.31, "r": "roof_berry_red"},
			{"z": 0.35, "w": 0.10, "h": 0.27, "r": "wood_cedar"},
		]
		for bk in lower_books:
			var bh_b := float(bk["h"])
			_box.call(0.088, bh_b, float(bk["w"]), 0.066, sh1_y + 0.032 + bh_b * 0.5, float(bk["z"]), String(bk["r"]))
		# Cozy glazed ceramic jar on lower-right shelf
		_box.call(0.092, 0.20, 0.18, 0.068, sh1_y + 0.132, 0.56, "wall_cream")
		_box.call(0.072, 0.07, 0.12, 0.068, sh1_y + 0.255, 0.56, "terracotta_pot")
		# Upper shelf flanking books + mini potted sprout (center clear for warm wall sconce!)
		var upper_books := [
			{"z": -0.58, "w": 0.11, "h": 0.30, "r": "fabric_ochre"},
			{"z": -0.45, "w": 0.10, "h": 0.35, "r": "fabric_teal"},
			{"z": -0.33, "w": 0.10, "h": 0.26, "r": "roof_berry_red"},
		]
		for ub in upper_books:
			var ubh := float(ub["h"])
			_box.call(0.088, ubh, float(ub["w"]), 0.066, sh2_y + 0.032 + ubh * 0.5, float(ub["z"]), String(ub["r"]))
		_box.call(0.088, 0.15, 0.16, 0.066, sh2_y + 0.107, 0.50, "terracotta_pot")
		_box.call(0.096, 0.16, 0.20, 0.068, sh2_y + 0.245, 0.50, "roof_moss_green")

		# 5. Central warm brass wall sconce bracket + glowing amber lantern core
		var sconce_y := minf(sh2_y + 0.44, arch_spring_y - 0.06)
		_box.call(0.044, 0.26, 0.16, 0.022, sconce_y, 0.0, "iron_dark")
		_box.call(0.116, 0.06, 0.07, 0.058, sconce_y - 0.05, 0.0, "brass_gold")
		_box.call(0.124, 0.05, 0.18, 0.068, sconce_y + 0.17, 0.0, "iron_dark")

		var alc_root := Node3D.new()
		alc_root.name = "PartyWallAlcove_%s" % side
		alc_root.position = Vector3(wall_x, 0.0, alc_z)
		alc_root.set_meta("party_wall_side", side)
		alc_root.set_meta("max_protrusion_m", 0.135)

		var mi := MeshInstance3D.new()
		mi.name = "AlcoveMasonryMesh"
		mi.mesh = ctx.sts.palette.commit()
		mi.material_override = mat
		alc_root.add_child(mi)

		# Glowing warm amber sconce lantern (zero #000000!)
		var glow_mi := MeshInstance3D.new()
		glow_mi.name = "AlcoveSconceGlow"
		var bm := BoxMesh.new()
		bm.size = Vector3(0.088, 0.20, 0.14)
		glow_mi.mesh = bm
		glow_mi.position = Vector3(sign_in * 0.074, sconce_y + 0.06, 0.0)
		var gmat := StandardMaterial3D.new()
		gmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		gmat.albedo_color = Color("#FFE29C")
		gmat.emission_enabled = true
		gmat.emission = Color("#FFBE5C")
		gmat.emission_energy_multiplier = 1.45
		glow_mi.material_override = gmat
		glow_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		alc_root.add_child(glow_mi)

		# Gentle warm indoor sconce light pool
		var slt := OmniLight3D.new()
		slt.name = "AlcoveSconceLight"
		slt.position = Vector3(sign_in * 0.56, sconce_y + 0.06, 0.0)
		slt.light_color = Color("#FFCA78")
		slt.light_energy = 0.42
		slt.omni_range = 4.2
		slt.omni_attenuation = 1.65
		slt.shadow_enabled = false
		alc_root.add_child(slt)

		_alcoves_holder.add_child(alc_root)


func _spawn_loft_stairs() -> void:
	## Renders cozy timber loft stairs beside upstairs/basement doorways when RoomShellBuilder didn't build spec["stairs"].
	if _stairs_holder == null or catalog == null or current_spec.has("stairs"):
		return
	var links: Array = current_spec.get("links", []) as Array
	if links.is_empty():
		return
	var hz := float(current_spec.get("depth_m", 7.2)) * 0.5
	var mat := catalog.get_surface_material("palette", "warm", {})
	var st_idx := 0
	for lk_v in links:
		var lk := lk_v as Dictionary
		var tgt := String(lk.get("target_room", ""))
		var entry_k := String(lk.get("entry", ""))
		var is_up_stair := (tgt == "upstairs")
		var is_down_stair := (tgt == "basement") or (room_id == "upstairs" and tgt == "main")
		var is_from_basement := (room_id == "basement" and tgt == "main")
		if not is_up_stair and not is_down_stair and not is_from_basement and entry_k != "stairs":
			continue
		var lr: Rect2 = lk.get("rect", Rect2()) as Rect2
		if not lr.has_area():
			continue
		var going_down := is_down_stair and not is_up_stair and not is_from_basement
		var ctx := UgcProceduralAssetBuilder.BuildCtx.new(catalog)
		var rmp_wood := "wood_oak"
		var rmp_trim := "wood_dark"
		var rmp_runner := "fabric_coral" if not going_down else "fabric_teal"
		var rmp_cream := "wall_cream"
		var is_centered := absf(lr.get_center().x) < 0.5
		var sw := clampf(lr.size.x * 0.88, 1.35, 2.05) if is_centered else clampf(lr.size.x * 0.92, 1.35, 1.95)
		var steps := 6 if is_centered else 5
		var step_d := 0.27 if is_centered else 0.24
		var step_h := (0.24 if is_centered else 0.22) if not going_down else 0.14
		var base_x := lr.get_center().x
		var back_z := -hz + 0.16
		for si in range(steps):
			var rise_i := float(steps - si) if not going_down else float(si + 1)
			var h_i := rise_i * step_h
			var z_i := back_z + float(si) * step_d + step_d * 0.5
			ctx.add_box(Vector3(sw, h_i, step_d), Vector3(base_x, h_i * 0.5, z_i), rmp_trim)
			ctx.add_box(Vector3(sw + 0.06, 0.07, step_d + 0.04), Vector3(base_x, h_i + 0.035, z_i), rmp_wood)
			ctx.add_box(Vector3(sw * 0.56, 0.03, step_d), Vector3(base_x, h_i + 0.075, z_i), rmp_runner)
		# Timber newel posts & handrail(s) along the stair run (both sides for centered grand stairs!)
		var rail_sides: Array[float] = []
		if is_centered:
			rail_sides = [-1.0, 1.0]
		elif base_x >= 0.0:
			rail_sides = [-1.0]
		else:
			rail_sides = [1.0]
		var front_z := back_z + float(steps) * step_d
		for rail_side in rail_sides:
			var rail_x := base_x + rail_side * (sw * 0.5 + 0.05)
			ctx.add_box(Vector3(0.11, 1.12, 0.11), Vector3(rail_x, 0.56, front_z - 0.06), rmp_trim)
			ctx.add_box(Vector3(0.15, 0.09, 0.15), Vector3(rail_x, 1.15, front_z - 0.06), rmp_cream)
			ctx.add_box(Vector3(0.11, 1.85 if is_centered else 1.65, 0.11), Vector3(rail_x, (0.925 if is_centered else 0.825), back_z + 0.10), rmp_trim)
			ctx.add_box(Vector3(0.15, 0.09, 0.15), Vector3(rail_x, 1.88 if is_centered else 1.68, back_z + 0.10), rmp_cream)
			ctx.add_box(Vector3(0.08, 0.08, float(steps) * step_d + 0.06), Vector3(rail_x, 1.18 if is_centered else 1.12, back_z + float(steps) * step_d * 0.5), rmp_wood)
		if is_centered:
			# Warm upstairs/downstairs wall archway framing the stair landing on the back wall
			var arch_y := (float(steps) * step_h) if not going_down else 0.0
			var arch_h := 2.25 if not going_down else 2.60
			ctx.add_box(Vector3(sw + 0.42, arch_h, 0.14), Vector3(base_x, arch_y + arch_h * 0.5, back_z - 0.04), rmp_trim)
			ctx.add_box(Vector3(sw - 0.06, arch_h - 0.22, 0.10), Vector3(base_x, arch_y + (arch_h - 0.22) * 0.5, back_z + 0.01), "wood_dark")
			ctx.add_box(Vector3(sw + 0.56, 0.16, 0.24), Vector3(base_x, arch_y + arch_h + 0.05, back_z + 0.02), rmp_wood)
		var mi := MeshInstance3D.new()
		mi.name = "LoftStair_%d" % st_idx
		mi.mesh = ctx.sts.palette.commit()
		if mat != null:
			mi.set_surface_override_material(0, mat)
		_stairs_holder.add_child(mi)
		st_idx += 1


func _rebuild_window_lighting_rig() -> void:
	if _shell_node == null or not is_instance_valid(_shell_node) or catalog == null:
		return
	if _window_rig != null and is_instance_valid(_window_rig):
		if _window_rig.get_parent() != null:
			_window_rig.get_parent().remove_child(_window_rig)
		_window_rig.queue_free()
		_window_rig = null
	if String(current_spec.get("style", "")) == "camp_tent":
		catalog.clear_indoor_daylight_field()
		return
	var wins: Array = current_spec.get("windows", []) as Array
	var loader: ValleySceneLoader = game.get("scene_loader") as ValleySceneLoader if game != null else null
	var shaft_mat: ShaderMaterial = loader.get("window_shaft_mat") as ShaderMaterial if loader != null else null
	var win_recs: Array = []
	for i in range(wins.size()):
		var wd := wins[i] as Dictionary
		var wall := String(wd.get("wall", "back")).strip_edges().to_lower()
		if not (wall in ["back", "left", "right"]):
			continue
		var tr := _window_transform_for_spec(wd)
		win_recs.append({
			"id": "in_window_curtains_large",
			"closed": _is_window_closed(i),
			"pos": tr["rig_pos"],
			"rot_y": float(tr["rot_y"]),
			"aperture_w": 2.35,
			"aperture_h": 2.02,
		})
	# The builder also refreshes ambient light for windowless rooms, even without a shaft material.
	var sun_light: DirectionalLight3D = game.get("sun_light") as DirectionalLight3D if game != null else null
	var dir_to_sun := sun_light.basis.z.normalized() if sun_light != null else Vector3(0.32, 0.78, 0.54).normalized()
	_window_rig = RoomShellBuilderScript.build_indoor_window_lighting_rig(current_spec, win_recs, dir_to_sun, catalog, shaft_mat)
	_shell_node.add_child(_window_rig)


func _rebuild_furniture_nodes() -> void:
	if _furniture_holder == null or not is_instance_valid(_furniture_holder):
		return
	for c in _furniture_holder.get_children():
		_furniture_holder.remove_child(c)
		c.queue_free()
	_furniture_nodes.clear()
	_billboard_nodes.clear()
	_live_sea_nodes.clear()
	_live_bug_nodes.clear()
	_live_habitats.clear()
	_furniture_lights.clear()
	if IsleInteriorSpecsScript.is_player_home_site(site_id):
		_lamp_states.clear()
		_hearth_states.clear()
	_hearth_flames.clear()

	var items := get_room_items()
	var table_hosts: Array[Dictionary] = []
	for host_v in items:
		var hd := host_v as Dictionary
		var hid := String(hd.get("id", ""))
		if IsleRoomLayoutScript.item_is_table_host(hid, db):
			var hfp := IsleRoomLayoutScript.get_item_footprint(hid, db, int(hd.get("rot", 0)))
			var hsy := IsleRoomLayoutScript.get_table_surface_y(hid, db, catalog)
			if site_id != Cabin.SITE:
				hsy *= INDOOR_FURN_SCALE
			table_hosts.append({
				"uid": String(hd.get("uid", "")),
				"rect": Rect2i(int(hd.get("x2", 0)), int(hd.get("z2", 0)), hfp.x, hfp.y),
				"surf_y": hsy,
			})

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

		var scale_indoor := (site_id != Cabin.SITE) and (layer != "rug") and (layer != "wall")
		var pos := IsleRoomLayoutScript.cell_to_world_center(x2, z2, fp)
		if layer == "rug":
			pos.y = 0.015
		elif layer == "wall":
			pos = IsleRoomLayoutScript.compute_wall_world_pos(x2, z2, fp, current_spec, rot)
		elif layer == "surface":
			# Prefer fully enclosing table host; fall back to intersecting host for pre-fix legacy saves
			var surf_y := 0.0
			var cand_r := Rect2i(x2, z2, fp.x, fp.y)
			var fallback_y := -1.0
			for th in table_hosts:
				if String(th["uid"]) == uid:
					continue
				var hrect: Rect2i = th["rect"] as Rect2i
				if hrect.encloses(cand_r):
					surf_y = float(th["surf_y"])
					fallback_y = -1.0
					break
				if fallback_y < 0.0 and hrect.intersects(cand_r):
					fallback_y = float(th["surf_y"])
			if surf_y <= 0.0 and fallback_y > 0.0:
				surf_y = fallback_y
			pos.y = surf_y

		var item_meta: Dictionary = (it.get("meta", {}) as Dictionary) if (it.get("meta") is Dictionary) else {}
		var node: Node3D
		if site_id == Cabin.SITE and it.has("fixture"):
			node = IsleItemModelForgeScript.build_shop_fixture(it.fixture, iid)
		else:
			node = _build_item_or_autowrap_habitat(iid, var_s, item_meta, site_id != Cabin.SITE)
		if site_id == Cabin.SITE and it.get("display", false):
			IsleItemModelForgeScript.add_retail_plinth(node, fp, z2)
		node.name = "Furn_" + uid
		node.position = pos
		node.rotation_degrees.y = float(rot)
		if scale_indoor and not node.has_meta("critter_2d_billboard"):
			node.scale = Vector3.ONE * INDOOR_FURN_SCALE
		_apply_keepsake_photo_frame(node, iid, item_meta)
		var is_pop_hab := _populate_habitat_visuals(node, iid, var_s, item_meta, "room_furn")
		if not is_pop_hab:
			if node.has_meta("critter_2d_billboard"):
				var pitch_d := player_actor.cam_pitch_deg if player_actor != null else -28.5
				var yaw_d := player_actor.cam_yaw_deg if player_actor != null else 0.0
				IsleCritterSpriteForgeScript.sync_billboard_to_camera(node, pitch_d, yaw_d)
				_billboard_nodes.append(node)
			if node.has_meta("live_sea_3d"):
				_live_sea_nodes.append(node)
			elif node.has_meta("live_bug_3d"):
				_live_bug_nodes.append(node)
		# Add / bind cozy toggleable warm lamp glow & hearth flame on indoor fixtures (with persisted state!)
		var idef_l: Dictionary = db.get_item(iid) if db != null else {}
		var tags_l: Array = idef_l.get("tags", []) as Array
		var existing_flame := node.find_child("HearthFlame", true, false) as Node3D
		var is_hearth_item := tags_l.has("hearth") or existing_flame != null
		var is_light_item := (not is_hearth_item) and ((iid in ["furn_desk_lamp", "camp_lantern", "furn_campfire"]) or tags_l.has("light"))
		if is_hearth_item:
			var lit_h := is_furniture_hearth_lit(uid)
			_hearth_states[uid] = lit_h
			if existing_flame == null:
				existing_flame = _build_fallback_hearth_flame()
				node.add_child(existing_flame)
			var h_light: OmniLight3D = null
			for ol_h in node.find_children("*", "OmniLight3D", true, false):
				if ol_h is OmniLight3D:
					h_light = ol_h as OmniLight3D
					break
			if h_light == null:
				h_light = OmniLight3D.new()
				h_light.name = "HearthGlow"
				h_light.light_color = Color("#FFA854")
				h_light.light_energy = 0.78
				h_light.omni_range = 5.4
				h_light.omni_attenuation = 1.55
				h_light.position = Vector3(0.0, 0.72, 0.52)
				h_light.shadow_enabled = false
				node.add_child(h_light)
			_apply_hearth_visual_state(node, lit_h)
			_furniture_lights.append({"uid": uid, "kind": "hearth", "light": h_light, "pos": pos})
			_hearth_flames.append({
				"uid": uid,
				"flame": existing_flame,
				"light": h_light,
				"base_y": existing_flame.position.y,
				"base_e": maxf(h_light.light_energy, 0.45),
				"phase": float(absi(uid.hash()) % 628) * 0.01,
			})
		else:
			var on_l := is_furniture_light_on(uid)
			var found_light := false
			for ol_n in node.find_children("*", "OmniLight3D", true, false):
				var ol := ol_n as OmniLight3D
				if ol != null:
					ol.visible = on_l
					_furniture_lights.append({"uid": uid, "kind": "lamp", "light": ol, "pos": pos})
					found_light = true
			if is_light_item and not found_light:
				var glow := OmniLight3D.new()
				glow.name = "FixtureGlow"
				glow.light_color = Color("#FFBF78")
				glow.light_energy = 0.55 if iid != "furn_campfire" else 0.72
				glow.omni_range = 4.6
				glow.position = Vector3(0.0, 0.55, 0.0)
				glow.shadow_enabled = false
				glow.visible = on_l
				node.add_child(glow)
				_furniture_lights.append({"uid": uid, "kind": "lamp", "light": glow, "pos": pos})
				found_light = true
			if found_light:
				_lamp_states[uid] = on_l
				if not on_l:
					_apply_lamp_visual_state(node, false)
		_furniture_holder.add_child(node)
		_furniture_nodes[uid] = node

	refresh_exhibition_plinths()
	refresh_partner_gift_anchors()
	_apply_indoor_light_budget()
	if _context_chemistry != null and is_instance_valid(_context_chemistry):
		_context_chemistry.rebuild_for_isle_indoor(items, catalog, db, current_spec)
	if catalog != null and catalog.has_method("prune_unused_glb_cache"):
		catalog.prune_unused_glb_cache()


func _build_fallback_hearth_flame() -> Node3D:
	var fl := Node3D.new()
	fl.name = "HearthFlame"
	fl.position = Vector3(0.0, 0.42, 0.16)
	var specs := [
		{"sz": Vector3(0.28, 0.34, 0.18), "pos": Vector3(0.0, 0.17, 0.0), "col": Color("#F07834")},
		{"sz": Vector3(0.16, 0.24, 0.14), "pos": Vector3(0.02, 0.14, 0.04), "col": Color("#FFD064")},
	]
	for sp in specs:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = sp["sz"] as Vector3
		mi.mesh = bm
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = sp["col"] as Color
		mi.material_override = mat
		mi.position = sp["pos"] as Vector3
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		fl.add_child(mi)
	return fl


func _tick_indoor_hearths(delta: float) -> void:
	if _hearth_flames.is_empty():
		return
	_hearth_time += delta
	var any_lit := false
	for rec in _hearth_flames:
		var uid := String(rec.get("uid", ""))
		var lit := is_furniture_hearth_lit(uid)
		if not lit:
			continue
		any_lit = true
		var ph := float(rec.get("phase", 0.0))
		var t := _hearth_time * 7.2 + ph
		var w := 0.5 + 0.5 * sin(t) * 0.65 + 0.35 * sin(t * 1.93 + 1.1)
		var fl := rec.get("flame", null) as Node3D
		if fl != null and is_instance_valid(fl) and fl.visible:
			fl.scale = Vector3(1.0 + (w - 0.5) * 0.10, 0.88 + w * 0.24, 1.0)
			fl.position.y = float(rec.get("base_y", fl.position.y)) + (w - 0.5) * 0.015
		var hl := rec.get("light", null) as OmniLight3D
		if hl != null and is_instance_valid(hl) and hl.visible:
			hl.light_energy = float(rec.get("base_e", 0.78)) * (0.86 + w * 0.26)
	if any_lit and game != null and DisplayServer.get_name() != "headless":
		_hearth_crackle_cd -= delta
		if _hearth_crackle_cd <= 0.0:
			_hearth_crackle_cd = randf_range(4.8, 8.6)
			ValleyToyboxSfxScript.play("campfire_crackle", game, 0.08, -11.5)


func _teardown_interior_nodes() -> void:
	_furniture_nodes.clear()
	_exhibition_plinth_nodes.clear()
	_partner_gift_nodes.clear()
	_draft_hidden_live_uids.clear()
	_manual_draft_preview_active = false
	_synced_decor_draft_sig = ""
	_live_habitats.clear()
	_billboard_nodes.clear()
	_live_sea_nodes.clear()
	_live_bug_nodes.clear()
	_furniture_lights.clear()
	_hearth_flames.clear()
	_indoor_npc_actors.clear()
	_window_records.clear()
	_shell_node = null
	_window_rig = null
	_windows_holder = null
	_alcoves_holder = null
	_stairs_holder = null
	_furniture_holder = null
	_exhibition_holder = null
	_partner_gift_holder = null
	_room_draft_ghost_holder = null
	_indoor_npcs_holder = null
	_context_chemistry = null
	_ambient_light = null
	_last_lighting_hour = -99.0
	_motes_active = false
	# P0-1 SAFETY: Evacuate Harbor indoor remote peer actors BEFORE tearing down children on ANY shell rebuild/exit!
	var k_td: Variant = _resolve_kernel()
	if k_td != null and is_instance_valid(k_td):
		var hp_td: Variant = k_td.get("_harbor_peers")
		if hp_td != null and is_instance_valid(hp_td) and hp_td.has_method("detach_indoor_peers_before_interior_exit"):
			hp_td.call("detach_indoor_peers_before_interior_exit")
	# Opus's strict ordering rule: remove_child BEFORE queue_free so colliders detach same frame!
	for c in get_children():
		remove_child(c)
		if c.name == "HarborIndoorPeersRoot":
			continue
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
	var zoom_t := float(current_spec.get("camera_zoom", 1.0))
	if in_decor:
		zoom_t = 1.0
	var brect: Rect2 = current_mask_info.get("bounds_rect", Rect2(-4.0, -3.0, 8.0, 6.0)) as Rect2
	var pitch_d := -31.5 if in_decor else (-30.0 if is_tent else -28.5)
	var target_y := 1.02 if is_tent else (1.52 if float(current_spec.get("wall_height_m", 4.8)) >= 5.0 else 1.38)
	if camera_rig.has_method("set_indoor_constraints"):
		var room_w_m := float(current_spec.get("width_m", 10.4))
		var room_d_m := float(current_spec.get("depth_m", 8.0))
		var wall_h_m := float(current_spec.get("wall_height_m", 4.8))
		var fw_rect: Rect2 = RoomShellBuilderScript.front_wing(current_spec)
		if fw_rect.has_area():
			room_d_m += fw_rect.size.y
		var left_door_extra := 0.0
		var right_door_extra := 0.0
		for rd_v in (current_spec.get("room_doors", []) as Array):
			if rd_v is Dictionary:
				var sd_s := String((rd_v as Dictionary).get("side", ""))
				if sd_s == "left":
					left_door_extra = 1.85
				elif sd_s == "right":
					right_door_extra = 1.85
		var pitch_rad := absf(deg_to_rad(pitch_d))
		var fit_w_m := room_w_m + left_door_extra + right_door_extra + 2.2
		var fit_h_m := room_d_m * sin(pitch_rad) + wall_h_m * cos(pitch_rad) + 1.8
		var is_wide_venue := (site_id == Cabin.SITE) or (site_id == "cafe_shop" and room_w_m >= 22.0)
		var shop_span_m := room_w_m + (5.0 if (site_id == Cabin.SITE and room_id == "main") else 3.0)
		camera_rig.call("set_indoor_constraints", brect, peek_lim, zoom_t, pitch_d, target_y, is_wide_venue, shop_span_m * 16.0, fit_w_m * 16.0, fit_h_m * 16.0)
	if player_actor != null and camera_rig.has_method("snap_immediate"):
		var k_cam: Variant = _resolve_kernel()
		var keep_free_cam: bool = k_cam != null and String(k_cam.get("view_cid")).strip_edges().is_empty()
		camera_rig.call("set_follow_actor", false if keep_free_cam else (not in_decor))
		var focus_p: Vector3 = Vector3(0.0, 0.0, 0.25) if (in_decor or keep_free_cam) else (camera_rig.call("_target_for_actor") as Vector3)
		var wide_focus := (site_id == Cabin.SITE) or (site_id == "cafe_shop" and float(current_spec.get("width_m", 0.0)) >= 22.0)
		if wide_focus:
			focus_p = Vector3.ZERO
			if not keep_free_cam:
				camera_rig.set_follow_actor(true)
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
		if nature != null and nature.has_method("on_scene") and not bool(nature.get("_isle_climate_active")):
			nature.call("on_scene")
		var h := _effective_render_hour()
		_sync_room_lighting_override(true)
		if game.has_method("apply_visual_render_hour"):
			game.call("apply_visual_render_hour", h)
		_last_lighting_hour = h
		_rebuild_window_lighting_rig()
		_sync_indoor_fill_light(h)
		_sync_window_lights(h)
		_sync_indoor_motes(h)
	else:
		_sync_room_lighting_override(false)
		if catalog != null:
			catalog.clear_indoor_daylight_field()
		_motes_active = false
		_last_lighting_hour = -99.0
		if loader != null:
			loader.is_indoor_scene = false
			loader.room_spec = {}
			loader.scene_weather = _saved_outdoor_weather
			loader.outdoor_biome = _saved_outdoor_biome
		if ws != null and ws.has_method("configure_weather"):
			ws.call("configure_weather", _saved_outdoor_weather, false, _saved_outdoor_biome)
		if nature != null and nature.has_method("on_scene") and not bool(nature.get("_isle_climate_active")):
			nature.call("on_scene")
		if game.has_method("apply_visual_render_hour"):
			game.call("apply_visual_render_hour", _effective_render_hour())


func _effective_render_hour() -> float:
	if visual_light_preview_idx >= 0 and visual_light_preview_idx < VISUAL_PREVIEW_HOURS.size():
		return VISUAL_PREVIEW_HOURS[visual_light_preview_idx]
	if _current_clock_hour_fn.is_valid():
		return float(_current_clock_hour_fn.call())
	return 11.5


func _get_live_outdoor_weather_id() -> String:
	var k: Variant = _resolve_kernel()
	if k != null:
		if k.has_method("is_currently_raining") and bool(k.call("is_currently_raining")):
			var s_id := ""
			if k.has_method("is_on_harbor") and bool(k.call("is_on_harbor")) and k.get("harbor_excursion") != null:
				s_id = String(k.get("harbor_excursion").call("get_harbor_season_id"))
			elif k.get("clock") != null:
				s_id = String(k.get("clock").call("get_season_id"))
			return "soft_snow" if s_id == "winter" else "summer_rain"
	if game != null:
		var loader: ValleySceneLoader = game.get("scene_loader") as ValleySceneLoader
		if loader != null and not loader.scene_weather.is_empty():
			return loader.scene_weather
	return _saved_outdoor_weather


func _sync_indoor_fill_light(hour_val: float) -> void:
	if _ambient_light == null or not is_instance_valid(_ambient_light):
		return
	var is_tent := String(current_spec.get("style", "")) == "camp_tent"
	var ceil_on := is_ceiling_light_on()
	if not ceil_on:
		_ambient_light.visible = false
		_ambient_light.light_energy = 0.0
		return
	_ambient_light.visible = true
	if not has_open_window():
		# Windowless room (tent, basement, hall, or closed curtains): steady warm interior light independent of outdoor sun!
		_ambient_light.light_color = Color("#FFDCAA") if is_tent else Color("#FFE6C2")
		_ambient_light.light_energy = 0.68 if is_tent else 0.58
		return
	var weather_id := _get_live_outdoor_weather_id()
	var is_rain := (weather_id == "summer_rain")
	var is_snow := (weather_id == "soft_snow")
	var is_night := (hour_val < 6.0 or hour_val >= 19.2)
	var is_dusk := (not is_night) and (hour_val < 8.0 or hour_val >= 16.5)
	if is_night:
		_ambient_light.light_color = Color("#FFD7A4")
		_ambient_light.light_energy = 0.68
	elif is_rain:
		_ambient_light.light_color = Color("#FFE0B4")
		_ambient_light.light_energy = 0.52
	elif is_dusk:
		_ambient_light.light_color = Color("#FFE0B0")
		_ambient_light.light_energy = 0.54
	elif is_snow:
		_ambient_light.light_color = Color("#F5F0E6")
		_ambient_light.light_energy = 0.36
	else:
		_ambient_light.light_color = Color("#FFF4E2")
		_ambient_light.light_energy = 0.28


func _is_compat_renderer() -> bool:
	return OS.has_feature("web") or RenderingServer.get_current_rendering_method() == "gl_compatibility"


func _apply_indoor_light_budget() -> void:
	## Caps active indoor OmniLight3D nodes to WEB_MAX_OMNI_LIGHTS (7) under WebGL2 / gl_compatibility
	## so OpenGL ES 3's 8-omni-per-mesh limit never causes lighting pop-in while emissive shades stay lit.
	var compat := _is_compat_renderer()
	var budget := WEB_MAX_OMNI_LIGHTS
	var used := 0
	if _ambient_light != null and is_instance_valid(_ambient_light):
		var want_amb := is_ceiling_light_on()
		_ambient_light.visible = want_amb and ((not compat) or used < budget)
		if _ambient_light.visible:
			used += 1
	var focus := player_actor.current_anchor_pos if player_actor != null else Vector3.ZERO
	var ranked: Array[Dictionary] = []
	for rec in _furniture_lights:
		var ol := rec.get("light", null) as OmniLight3D
		if ol == null or not is_instance_valid(ol):
			continue
		var uid := String(rec.get("uid", ""))
		var kind := String(rec.get("kind", "lamp"))
		var want_on := is_furniture_hearth_lit(uid) if kind == "hearth" else is_furniture_light_on(uid)
		if not want_on:
			ol.visible = false
			continue
		if not compat:
			ol.visible = true
			continue
		var p := rec.get("pos", Vector3.ZERO) as Vector3
		var prio := 0 if kind == "hearth" else 1
		ranked.append({"light": ol, "prio": prio, "d2": (p - focus).length_squared()})
	for wrec in _window_records:
		var wl := wrec.get("light", null) as OmniLight3D
		if wl == null or not is_instance_valid(wl):
			continue
		var want_w := not bool(wrec.get("closed", false))
		if not want_w:
			wl.visible = false
			continue
		if not compat:
			wl.visible = true
			continue
		var wp := wrec.get("pos", Vector3.ZERO) as Vector3
		ranked.append({"light": wl, "prio": 2, "d2": (wp - focus).length_squared()})
	if not compat:
		return
	ranked.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var pa := int(a["prio"])
		var pb := int(b["prio"])
		if pa != pb:
			return pa < pb
		return float(a["d2"]) < float(b["d2"])
	)
	for entry in ranked:
		var ol2 := entry["light"] as OmniLight3D
		if used < budget:
			ol2.visible = true
			used += 1
		else:
			ol2.visible = false


func _sync_window_lights(hour_val: float) -> void:
	if _window_records.is_empty():
		_apply_indoor_light_budget()
		return
	var weather_id := _get_live_outdoor_weather_id()
	var is_rain := (weather_id == "summer_rain")
	var is_snow := (weather_id == "soft_snow")
	var is_night := (hour_val < 5.6 or hour_val >= 19.6)
	var is_dusk := (not is_night) and (hour_val < 8.2 or hour_val >= 16.4)
	var w_col := Color("#A8C2E6") if is_night else (Color("#98B8D4") if is_rain else (Color("#DCEAF8") if is_snow else (Color("#FFD29B") if is_dusk else Color("#FFF5E0"))))
	var w_energy := 0.14 if is_night else (0.22 if is_rain else (0.34 if is_snow else (0.38 if is_dusk else 0.44)))
	for rec in _window_records:
		var wl := rec.get("light", null) as OmniLight3D
		if wl == null or not is_instance_valid(wl):
			continue
		var closed := bool(rec.get("closed", false))
		wl.light_color = w_col
		wl.light_energy = 0.0 if closed else w_energy
		wl.visible = not closed
	_apply_indoor_light_budget()


func _sync_indoor_motes(hour_val: float) -> void:
	if game == null:
		return
	var ws: Variant = game.get("weather_system")
	if ws == null or not is_instance_valid(ws):
		return
	var air_mm_inst := ws.get("air_mm_inst") as MultiMeshInstance3D
	var air_mat := ws.get("air_mat") as ShaderMaterial
	if air_mm_inst == null or air_mat == null or air_mm_inst.multimesh == null:
		return
	var is_tent := String(current_spec.get("style", "")) == "camp_tent"
	var has_open_window := false
	for i in range((current_spec.get("windows", []) as Array).size()):
		if not _is_window_closed(i):
			has_open_window = true
			break
	var is_day := (hour_val >= 6.4 and hour_val <= 18.2)
	var is_rain := _get_live_outdoor_weather_id() == "summer_rain"
	var want_motes := is_active and (not is_tent) and has_open_window and is_day and (not is_rain)
	if not want_motes:
		if _motes_active:
			air_mm_inst.visible = false
			air_mm_inst.multimesh.instance_count = 0
			_motes_active = false
		return
	var is_golden := (hour_val < 8.2 or hour_val >= 16.2)
	var pal: Array[Color] = [
		Color("#FFE3A6") if is_golden else Color("#FFF7E0"),
		Color("#FFD58C") if is_golden else Color("#FFECC2"),
		Color("#FFF3D4"),
		Color("#F5D89B"),
		Color("#FFFBF0"),
	]
	air_mat.set_shader_parameter("weather_mode", 0)
	air_mat.set_shader_parameter("intensity", 1.0)
	air_mat.set_shader_parameter("focus_origin", Vector3.ZERO)
	air_mat.set_shader_parameter("cam_angles", Vector2(float(ws.get("cam_pitch_rad")), float(ws.get("cam_yaw_rad"))))
	air_mat.set_shader_parameter("pal_count", pal.size())
	for pi in range(5):
		air_mat.set_shader_parameter("pal_col_%d" % pi, pal[pi])
	var mm_air := air_mm_inst.multimesh
	if not _motes_active or mm_air.instance_count != 32:
		var qm := ws.get("_quad_mesh") as Mesh
		mm_air.instance_count = 0
		if qm != null:
			mm_air.mesh = qm
		mm_air.instance_count = 32
		for i in range(32):
			var fi := float(i)
			var h1 := fposmod(sin(fi * 1.37 + 0.1) * 43758.5453, 1.0)
			var h2 := fposmod(sin(fi * 2.93 + 3.7) * 43758.5453, 1.0)
			var h3 := fposmod(sin(fi * 4.19 + 9.2) * 43758.5453, 1.0)
			mm_air.set_instance_transform(i, Transform3D.IDENTITY)
			mm_air.set_instance_custom_data(i, Color(h1, h2, h3, float(i % pal.size())))
	air_mm_inst.visible = true
	_motes_active = true


# ==============================================================================
# G4 Keepsake Polaroid Frames, G4 Partner Upstairs Gift Anchors, G5 Live Indoor
# Habitats, G10 Cabin Exhibition Plinths & G11 Zero-Mutation Room Draft Ghosts
# ==============================================================================

static func _is_keepsake_photo_frame(iid: String, node: Node3D = null) -> bool:
	if iid == "furn_keepsake_photo_frame" or iid == "furn_keepsake_wall_frame":
		return true
	return node != null and is_instance_valid(node) and bool(node.get_meta("is_keepsake_frame", false))


func _apply_keepsake_photo_frame(node: Node3D, iid: String, item_meta: Dictionary) -> void:
	if not _is_keepsake_photo_frame(iid, node):
		return
	var cache := IslePhotoFrameTextureCacheScript.get_shared()
	if cache != null:
		cache.apply_to_frame_node(node, item_meta)


static func _make_stage_box_mi(sz: Vector3, pos: Vector3, col: Color, rot_deg: Vector3 = Vector3.ZERO, alpha_glass: bool = false, rough: float = 0.78) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = sz
	mi.mesh = bm
	mi.position = pos
	mi.rotation_degrees = rot_deg
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.roughness = rough
	mat.metallic = 0.0
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	mat.cull_mode = BaseMaterial3D.CULL_BACK
	if alpha_glass:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.material_override = mat
	return mi


static func _make_stage_cyl_mi(r_top: float, r_bot: float, h: float, pos: Vector3, col: Color, rot_deg: Vector3 = Vector3.ZERO, segs: int = 8) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r_top
	cm.bottom_radius = r_bot
	cm.height = h
	cm.radial_segments = segs
	mi.mesh = cm
	mi.position = pos
	mi.rotation_degrees = rot_deg
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.roughness = 0.78
	mat.metallic = 0.0
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	mi.material_override = mat
	return mi


static func _make_stage_sphere_mi(rad: float, sc: Vector3, pos: Vector3, col: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = rad
	sm.height = rad * 2.0
	sm.radial_segments = 10
	sm.rings = 6
	mi.mesh = sm
	mi.position = pos
	mi.scale = sc
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.roughness = 0.76
	mat.metallic = 0.0
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	mi.material_override = mat
	return mi


func _build_single_critter_autowrap_node(iid: String, hspec: Dictionary, item_meta: Dictionary) -> Node3D:
	## Compact single-critter free auto-wrap glass display case (0 SubViewport, 0 instance uniform, M1 safe).
	var root := Node3D.new()
	root.name = "AutoWrapHabitat_%s" % iid
	var hkind := String(hspec.get("habitat_kind", "aquarium"))
	var is_aquatic := (hkind != "terrarium" and hkind != "cage")
	var wood_walnut := Color("#6E4B38")
	var wood_oak := Color("#B88552")
	var floor_col := Color("#E2D2AE") if is_aquatic else Color("#649658")
	var glass_col := Color(0.68, 0.90, 0.96, 0.24) if is_aquatic else Color(0.84, 0.94, 0.92, 0.22)

	root.add_child(_make_stage_box_mi(Vector3(0.54, 0.052, 0.38), Vector3(0.0, 0.026, 0.0), wood_walnut))
	root.add_child(_make_stage_box_mi(Vector3(0.50, 0.018, 0.34), Vector3(0.0, 0.060, 0.0), wood_oak))
	root.add_child(_make_stage_box_mi(Vector3(0.46, 0.028, 0.30), Vector3(0.0, 0.080, 0.0), floor_col))
	for sx in [-0.252, 0.252]:
		for sz in [-0.172, 0.172]:
			root.add_child(_make_stage_box_mi(Vector3(0.026, 0.33, 0.026), Vector3(sx, 0.235, sz), wood_walnut))
	root.add_child(_make_stage_box_mi(Vector3(0.54, 0.032, 0.38), Vector3(0.0, 0.412, 0.0), wood_oak))

	if is_aquatic:
		var men := _make_stage_box_mi(Vector3(0.47, 0.010, 0.31), Vector3(0.0, 0.368, 0.0), Color(0.54, 0.84, 0.92, 0.36), Vector3.ZERO, true, 0.12)
		men.name = "WaterMeniscus"
		root.add_child(men)
	var gf := _make_stage_box_mi(Vector3(0.48, 0.31, 0.010), Vector3(0.0, 0.235, 0.172), glass_col, Vector3.ZERO, true, 0.14)
	gf.name = "GlassFront"
	root.add_child(gf)
	var gb := _make_stage_box_mi(Vector3(0.48, 0.31, 0.010), Vector3(0.0, 0.235, -0.172), glass_col, Vector3.ZERO, true, 0.14)
	gb.name = "GlassBack"
	root.add_child(gb)
	var gl := _make_stage_box_mi(Vector3(0.010, 0.31, 0.32), Vector3(-0.252, 0.235, 0.0), glass_col, Vector3.ZERO, true, 0.14)
	gl.name = "GlassLeft"
	root.add_child(gl)
	var gr := _make_stage_box_mi(Vector3(0.010, 0.31, 0.32), Vector3(0.252, 0.235, 0.0), glass_col, Vector3.ZERO, true, 0.14)
	gr.name = "GlassRight"
	root.add_child(gr)

	var bounds := AABB(Vector3(-0.21, 0.10, -0.13), Vector3(0.42, 0.25, 0.26))
	var cb := Node3D.new()
	cb.name = "CritterBounds"
	cb.position = Vector3.ZERO
	cb.set_meta("bounds_aabb", bounds)
	cb.set_meta("bounds_center", bounds.get_center())
	cb.set_meta("bounds_size", bounds.size)
	cb.set_meta("habitat_kind", hkind)
	cb.set_meta("habitat_cap", 1)
	cb.set_meta("is_auto_wrap", true)
	root.add_child(cb)
	root.set_meta("critter_bounds", cb)
	root.set_meta("critter_bounds_aabb", bounds)
	root.set_meta("habitat_item_id", iid)
	root.set_meta("habitat_kind", hkind)
	root.set_meta("habitat_cap", 1)
	root.set_meta("is_auto_wrap", true)
	if not item_meta.is_empty():
		root.set_meta("habitat_source_meta", item_meta.duplicate(true))
	return root


func _build_item_or_autowrap_habitat(iid: String, var_s: String, item_meta: Dictionary, allow_autowrap: bool = true) -> Node3D:
	if allow_autowrap:
		var hspec := IsleHabitatsScript.get_habitat_spec(iid, db)
		if bool(hspec.get("is_auto_wrap", false)):
			return _build_single_critter_autowrap_node(iid, hspec, item_meta)
	var item := IsleItemModelForgeScript.build_item_model(iid, db, catalog, var_s, item_meta)
	if db.item_has_tag(iid, "sign"):
		IsleItemModelForgeScript.Landscape.sign_face(item, iid, item_meta, designs_ref, db.get_item(iid))
	return item


static func _build_habitat_scape_props(holder: Node3D, bounds: AABB, scape: Dictionary) -> void:
	## Lightweight procedural flora & hardscape cues positioned strictly inside CritterBounds.
	var flora := String(scape.get("flora", "none")).strip_edges().to_lower()
	var hardscape := String(scape.get("hardscape", "none")).strip_edges().to_lower()
	if (flora.is_empty() or flora == "none") and (hardscape.is_empty() or hardscape == "none"):
		return
	var scape_root := Node3D.new()
	scape_root.name = "HabitatScapeProps"
	holder.add_child(scape_root)

	var c := bounds.get_center()
	var bx := bounds.size.x
	var by := bounds.size.y
	var bz := bounds.size.z
	var floor_y := bounds.position.y + 0.012

	match flora:
		"sea_wakame_kelp":
			var kh := clampf(by * 0.62, 0.08, 0.28)
			for i in range(3):
				var fx := c.x + (float(i) - 1.0) * bx * 0.24
				scape_root.add_child(_make_stage_box_mi(
					Vector3(0.022, kh, 0.014),
					Vector3(fx, floor_y + kh * 0.5, c.z - bz * 0.22),
					Color("#4E8E62") if i != 1 else Color("#5EA672"),
					Vector3(0.0, 14.0 * float(i - 1), -6.0 * float(i - 1))
				))
		"sea_grapes":
			for i in range(4):
				var ang := float(i) * 1.55
				scape_root.add_child(_make_stage_sphere_mi(
					clampf(minf(bx, by) * 0.14, 0.020, 0.042),
					Vector3(1.1, 0.9, 1.0),
					Vector3(c.x - bx * 0.22 + cos(ang) * 0.04, floor_y + 0.035 + float(i) * 0.016, c.z - bz * 0.14 + sin(ang) * 0.03),
					Color("#66B672")
				))
		"pond_lotus":
			var pad_r := clampf(minf(bx, bz) * 0.20, 0.045, 0.12)
			var top_y := bounds.position.y + by * 0.88
			scape_root.add_child(_make_stage_cyl_mi(pad_r, pad_r, 0.012, Vector3(c.x - bx * 0.18, top_y, c.z + bz * 0.12), Color("#5A9454"), Vector3.ZERO, 10))
			scape_root.add_child(_make_stage_sphere_mi(pad_r * 0.36, Vector3(1.1, 0.72, 1.1), Vector3(c.x - bx * 0.18, top_y + 0.024, c.z + bz * 0.12), Color("#F2B4C2")))
		"fern_moss":
			scape_root.add_child(_make_stage_sphere_mi(clampf(minf(bx, bz) * 0.22, 0.04, 0.10), Vector3(1.3, 0.42, 1.1), Vector3(c.x - bx * 0.18, floor_y + 0.02, c.z - bz * 0.10), Color("#6AA85E")))
			scape_root.add_child(_make_stage_sphere_mi(clampf(minf(bx, bz) * 0.18, 0.035, 0.08), Vector3(1.2, 0.45, 1.0), Vector3(c.x + bx * 0.20, floor_y + 0.018, c.z + bz * 0.08), Color("#7DB868")))
		"clover_tuft":
			for i in range(3):
				var tx := c.x + (float(i) - 1.0) * bx * 0.22
				scape_root.add_child(_make_stage_sphere_mi(clampf(minf(bx, bz) * 0.12, 0.022, 0.048), Vector3(1.15, 0.65, 1.15), Vector3(tx, floor_y + 0.022, c.z + bz * 0.14), Color("#74B864")))

	match hardscape:
		"forage_driftwood":
			var dw_len := clampf(bx * 0.44, 0.12, 0.36)
			scape_root.add_child(_make_stage_cyl_mi(0.016, 0.024, dw_len, Vector3(c.x + bx * 0.10, floor_y + dw_len * 0.24, c.z - bz * 0.12), Color("#8A6244"), Vector3(10.0, 18.0, 56.0), 7))
		"forage_river_pebble":
			for i in range(3):
				var px := c.x + (float(i) - 1.0) * bx * 0.18
				scape_root.add_child(_make_stage_sphere_mi(clampf(minf(bx, bz) * 0.12, 0.022, 0.050), Vector3(1.3, 0.55, 1.0), Vector3(px, floor_y + 0.018, c.z + bz * 0.06 * float(i - 1)), Color("#ADA494") if i != 1 else Color("#C8BEA8")))
		"coral_arch":
			var ch := clampf(by * 0.52, 0.07, 0.20)
			scape_root.add_child(_make_stage_cyl_mi(0.018, 0.026, ch, Vector3(c.x + bx * 0.16, floor_y + ch * 0.5, c.z - bz * 0.08), Color("#E48676"), Vector3(0.0, 0.0, 18.0), 7))
			scape_root.add_child(_make_stage_cyl_mi(0.015, 0.022, ch * 0.82, Vector3(c.x + bx * 0.22, floor_y + ch * 0.45, c.z - bz * 0.06), Color("#EE9E8C"), Vector3(6.0, 0.0, -24.0), 7))
		"moss_stone":
			var sr := clampf(minf(bx, bz) * 0.18, 0.036, 0.085)
			scape_root.add_child(_make_stage_sphere_mi(sr, Vector3(1.25, 0.72, 1.05), Vector3(c.x + bx * 0.14, floor_y + sr * 0.5, c.z - bz * 0.08), Color("#8E948A")))
			scape_root.add_child(_make_stage_sphere_mi(sr * 0.78, Vector3(1.15, 0.36, 1.0), Vector3(c.x + bx * 0.14, floor_y + sr * 0.85, c.z - bz * 0.08), Color("#649A58")))
		"bamboo_hollow":
			var bh_len := clampf(bx * 0.40, 0.12, 0.32)
			scape_root.add_child(_make_stage_cyl_mi(0.028, 0.030, bh_len, Vector3(c.x + bx * 0.08, floor_y + 0.032, c.z + bz * 0.08), Color("#86A65C"), Vector3(0.0, 18.0, 86.0), 8))


static func _apply_habitat_scape_lighting(node: Node3D, lighting: String, cleanliness_pct: int) -> void:
	if node == null or not is_instance_valid(node):
		return
	var lt := lighting.strip_edges().to_lower()
	var glass_tint := Color(0.68, 0.90, 0.96, 0.24)
	var water_tint := Color(0.54, 0.84, 0.92, 0.36)
	match lt:
		"daylight_clear":
			glass_tint = Color(0.76, 0.94, 0.98, 0.22)
			water_tint = Color(0.58, 0.88, 0.96, 0.34)
		"moon_soft":
			glass_tint = Color(0.62, 0.74, 0.92, 0.26)
			water_tint = Color(0.46, 0.64, 0.86, 0.38)
		"off":
			glass_tint = Color(0.64, 0.72, 0.74, 0.25)
			water_tint = Color(0.48, 0.66, 0.70, 0.38)
		_:
			glass_tint = Color(0.76, 0.90, 0.90, 0.24)
			water_tint = Color(0.56, 0.84, 0.88, 0.36)
	if cleanliness_pct < 50:
		var haze := clampf(float(50 - cleanliness_pct) / 30.0, 0.0, 1.0)
		glass_tint = glass_tint.lerp(Color(0.62, 0.76, 0.62, minf(0.38, glass_tint.a + 0.08)), haze * 0.45)
		water_tint = water_tint.lerp(Color(0.52, 0.72, 0.56, minf(0.50, water_tint.a + 0.08)), haze * 0.50)

	for ch in node.get_children():
		if not (ch is MeshInstance3D):
			continue
		var mi := ch as MeshInstance3D
		var nm := String(mi.name)
		if nm.begins_with("Glass") and mi.material_override is StandardMaterial3D:
			var gm := (mi.material_override as StandardMaterial3D).duplicate() as StandardMaterial3D
			gm.albedo_color = glass_tint
			mi.material_override = gm
		elif (nm == "WaterMeniscus" or nm == "KoiWaterSurface") and mi.material_override is StandardMaterial3D:
			var wm := (mi.material_override as StandardMaterial3D).duplicate() as StandardMaterial3D
			wm.albedo_color = water_tint
			mi.material_override = wm


func _prune_habitats_by_owner(owner_tag: String) -> void:
	for i in range(_live_habitats.size() - 1, -1, -1):
		if String((_live_habitats[i] as Dictionary).get("owner_tag", "")) == owner_tag:
			_live_habitats.remove_at(i)


func _populate_habitat_visuals(node: Node3D, iid: String, var_s: String, item_meta: Dictionary, owner_tag: String) -> bool:
	if node == null or not is_instance_valid(node):
		return false
	var hspec := IsleHabitatsScript.get_habitat_spec(iid, db)
	if not bool(hspec.get("is_habitat", false)):
		return false
	var hmeta := IsleHabitatsScript.init_habitat_meta(iid, item_meta, db)
	var cb := node.get_node_or_null("CritterBounds") as Node3D
	var bounds := IsleItemModelForgeScript.get_habitat_critter_bounds(node if cb != null else iid)
	if cb == null:
		cb = Node3D.new()
		cb.name = "CritterBounds"
		cb.position = Vector3.ZERO
		cb.set_meta("bounds_aabb", bounds)
		cb.set_meta("bounds_center", bounds.get_center())
		cb.set_meta("bounds_size", bounds.size)
		cb.set_meta("habitat_kind", String(hmeta.get("habitat_kind", hspec.get("habitat_kind", "aquarium"))))
		cb.set_meta("habitat_cap", int(hmeta.get("habitat_cap", hspec.get("habitat_cap", 2))))
		node.add_child(cb)
		node.set_meta("critter_bounds", cb)
		node.set_meta("critter_bounds_aabb", bounds)

	var old_live := cb.get_node_or_null("HabitatLiveContents")
	if old_live != null:
		cb.remove_child(old_live)
		old_live.queue_free()
	var live_holder := Node3D.new()
	live_holder.name = "HabitatLiveContents"
	cb.add_child(live_holder)

	var scape: Dictionary = (hmeta.get("scape", {}) as Dictionary) if (hmeta.get("scape") is Dictionary) else {}
	var activity_pct := clampi(int(hmeta.get("activity_pct", 100)), 25, 100)
	var cleanliness_pct := clampi(int(hmeta.get("cleanliness_pct", 100)), 20, 100)
	var light_mode := String(scape.get("lighting", "warm_amber")).strip_edges().to_lower()
	_build_habitat_scape_props(live_holder, bounds, scape)
	_apply_habitat_scape_lighting(node, light_mode, cleanliness_pct)

	var occupants: Array = (hmeta.get("occupants", []) as Array).duplicate(true) if (hmeta.get("occupants") is Array) else []
	if occupants.is_empty() and bool(hspec.get("is_auto_wrap", false)):
		occupants.append({"id": iid, "variant": var_s, "meta": item_meta.duplicate(true)})

	var sp_mod := Color(0.98, 0.97, 0.94, 1.0)
	if light_mode == "daylight_clear":
		sp_mod = Color(0.96, 0.99, 1.0, 1.0)
	elif light_mode == "moon_soft":
		sp_mod = Color(0.84, 0.90, 1.0, 1.0)
	elif light_mode == "off":
		sp_mod = Color(0.80, 0.80, 0.78, 1.0)

	var fish_sprites: Array[Sprite3D] = []
	var sea_entries: Array[Dictionary] = []
	var bug_entries: Array[Dictionary] = []
	var occ_count := occupants.size()
	var center := bounds.get_center()

	for occ_i in range(occ_count):
		var occ_v: Variant = occupants[occ_i]
		if not (occ_v is Dictionary):
			continue
		var occ := occ_v as Dictionary
		var cid := String(occ.get("id", "")).strip_edges()
		if cid.is_empty():
			continue
		var cvar := String(occ.get("variant", ""))
		var cmeta: Dictionary = (occ.get("meta", {}) as Dictionary) if (occ.get("meta") is Dictionary) else {}
		var ccat := db.get_item_category(cid) if (db != null and db.has_item(cid)) else ""
		if ccat.is_empty():
			if cid.begins_with("fish_"):
				ccat = "fish"
			elif cid.begins_with("bug_"):
				ccat = "bug"
			elif cid.begins_with("sea_"):
				ccat = "sea"

		var slot_u := (float(occ_i) + 0.5) / float(maxi(1, occ_count)) - 0.5
		var spread_x := center.x + slot_u * bounds.size.x * 0.64
		var spread_z := center.z + (0.18 if (occ_i % 2 == 0) else -0.18) * bounds.size.z

		if ccat == "fish":
			var fsp := IsleCritterSpriteForgeScript.build_tank_fish_sprite(cid, db, bounds, cvar, cmeta, occ_i)
			fsp.modulate = sp_mod
			live_holder.add_child(fsp)
			fish_sprites.append(fsp)
		elif ccat == "sea":
			var sdef := db.get_sea_creature(cid) if db != null else {}
			var s3d := IsleCritterSea3DScript.build_sea_node(cid, sdef, catalog, false, false)
			if s3d != null:
				var anim_k := String(s3d.get_meta("sea_anim_kind", "benthic"))
				var swim_sea := anim_k in ["jellyfish", "dumbo", "firefly_squid", "nautilus", "octopus"]
				var fit_s := clampf(minf(bounds.size.x * 0.44, bounds.size.y * 0.72), 0.18, 0.48)
				s3d.scale = Vector3.ONE * fit_s
				var sy := (center.y + bounds.size.y * 0.08) if swim_sea else (bounds.position.y + 0.015)
				s3d.position = Vector3(spread_x, sy, spread_z)
				s3d.rotation_degrees.y = float((occ_i * 73) % 360)
				live_holder.add_child(s3d)
				sea_entries.append({
					"node": s3d,
					"phase": float(occ_i) * 1.43,
					"swim": swim_sea,
					"idx": occ_i,
				})
		elif ccat == "bug":
			var bdef := db.get_bug(cid) if db != null else {}
			var b3d := IsleCritterBug3DScript.build_bug_node(cid, bdef, catalog, false, false)
			if b3d != null:
				var b_kind := String(b3d.get_meta("critter_kind", "beetle"))
				var is_fly := b_kind in ["butterfly", "dragonfly", "bee", "firefly"]
				var fit_b := clampf(minf(bounds.size.x * 0.46, bounds.size.y * 0.68), 0.22, 0.48)
				b3d.scale = Vector3.ONE * fit_b
				var by_p := (center.y + bounds.size.y * 0.14) if is_fly else (bounds.position.y + 0.025)
				b3d.position = Vector3(spread_x, by_p, spread_z)
				b3d.rotation_degrees.y = float((occ_i * 67) % 360)
				live_holder.add_child(b3d)
				bug_entries.append({
					"node": b3d,
					"phase": float(occ_i) * 1.61,
					"is_fly": is_fly,
					"idx": occ_i,
				})

	node.set_meta("habitat_populated", true)
	node.set_meta("habitat_occupant_count", occ_count)
	node.set_meta("habitat_activity_pct", activity_pct)
	node.set_meta("habitat_cleanliness_pct", cleanliness_pct)
	node.set_meta("habitat_lighting", light_mode)
	_live_habitats.append({
		"owner_tag": owner_tag,
		"node": node,
		"bounds": bounds,
		"fish_sprites": fish_sprites,
		"sea_entries": sea_entries,
		"bug_entries": bug_entries,
		"activity_pct": activity_pct,
	})
	return true


func _fit_display_model_to_pad(ex_node: Node3D, max_xz_m: float, base_scale: float = 0.92) -> Vector3:
	if ex_node == null or not is_instance_valid(ex_node):
		return Vector3.ZERO
	var st := {"has": false, "aabb": AABB()}
	_merge_mesh_bounds_recursive(ex_node, Transform3D.IDENTITY, st)
	if not bool(st["has"]):
		ex_node.scale = Vector3.ONE * base_scale
		return Vector3.ZERO
	var bb := st["aabb"] as AABB
	var max_xz := maxf(bb.size.x, bb.size.z)
	var sc := base_scale
	if max_xz > max_xz_m and max_xz > 0.001:
		sc = clampf(max_xz_m / max_xz, 0.34, base_scale)
	ex_node.scale = Vector3.ONE * sc
	var y_lift := maxf(0.0, -bb.position.y * sc)
	return Vector3(0.0, y_lift, 0.0)


func refresh_partner_gift_anchors(p_villagers: Variant = null) -> void:
	## G4 Non-mutating upstairs projection of up to 2 Clover-gifted items in starter_uchi's cabin upstairs room.
	if _partner_gift_holder == null or not is_instance_valid(_partner_gift_holder):
		_partner_gift_holder = Node3D.new()
		_partner_gift_holder.name = "PartnerUpstairsGifts"
		add_child(_partner_gift_holder)
	for ch in _partner_gift_holder.get_children():
		_partner_gift_holder.remove_child(ch)
		ch.queue_free()
	_partner_gift_nodes.clear()
	_prune_habitats_by_owner("partner_gifts")

	var is_partner_upstairs := ((site_id == Cabin.SITE or site_id == "villager:starter_uchi") and room_id == "upstairs")
	if not is_partner_upstairs:
		return
	var v_ref: Variant = p_villagers if p_villagers != null else _resolve_villagers()
	if v_ref == null or not v_ref.has_method("get_partner_gift_display_items"):
		return
	var gifts_v: Variant = v_ref.call("get_partner_gift_display_items", db, 2, "starter_uchi")
	if not (gifts_v is Array):
		return
	var gifts := gifts_v as Array
	if gifts.is_empty():
		return

	# Resolve fixed upstairs tabletop/alcove anchors (partner_desk right side + partner_nightstand top)
	var anchor_positions: Array[Vector3] = []
	var desk_n := get_furniture_node("partner_desk")
	if desk_n != null and is_instance_valid(desk_n):
		var desk_y := IsleRoomLayoutScript.get_table_surface_y("furn_writing_desk", db, catalog)
		anchor_positions.append(desk_n.position + Vector3(0.42, desk_y, 0.10))
	else:
		anchor_positions.append(Vector3(4.92, 0.86, 0.35))
	var ns_n := get_furniture_node("partner_nightstand")
	if ns_n != null and is_instance_valid(ns_n):
		var ns_y := IsleRoomLayoutScript.get_table_surface_y("furn_nightstand_wood", db, catalog)
		anchor_positions.append(ns_n.position + Vector3(0.0, ns_y, 0.04))
	else:
		anchor_positions.append(Vector3(-5.75, 0.72, 0.79))

	var lim := mini(2, mini(gifts.size(), anchor_positions.size()))
	for gi in range(lim):
		var g_v: Variant = gifts[gi]
		if not (g_v is Dictionary):
			continue
		var gd := g_v as Dictionary
		var iid := String(gd.get("id", "")).strip_edges()
		if iid.is_empty():
			continue
		var var_s := String(gd.get("variant", ""))
		var imeta: Dictionary = (gd.get("meta", {}) as Dictionary) if (gd.get("meta") is Dictionary) else {}
		var gnode := _build_item_or_autowrap_habitat(iid, var_s, imeta, true)
		if gnode == null:
			continue
		gnode.name = "PartnerGiftAnchor_%d_%s" % [gi, iid]
		_apply_keepsake_photo_frame(gnode, iid, imeta)
		var is_hab := _populate_habitat_visuals(gnode, iid, var_s, imeta, "partner_gifts")
		var lift := _fit_display_model_to_pad(gnode, 0.62, 0.90)
		gnode.position = anchor_positions[gi] + lift
		gnode.rotation_degrees.y = 0.0
		gnode.set_meta("partner_gift_anchor_idx", gi)
		gnode.set_meta("partner_gift_item_id", iid)
		if not is_hab:
			if gnode.has_meta("critter_2d_billboard"):
				var pitch_d := player_actor.cam_pitch_deg if player_actor != null else -28.5
				var yaw_d := player_actor.cam_yaw_deg if player_actor != null else 0.0
				IsleCritterSpriteForgeScript.sync_billboard_to_camera(gnode, pitch_d, yaw_d)
				_billboard_nodes.append(gnode)
			if gnode.has_meta("live_sea_3d"):
				_live_sea_nodes.append(gnode)
			elif gnode.has_meta("live_bug_3d"):
				_live_bug_nodes.append(gnode)
		_partner_gift_holder.add_child(gnode)
		_partner_gift_nodes.append(gnode)


func get_partner_gift_nodes() -> Array[Node3D]:
	return _partner_gift_nodes.duplicate()


func refresh_exhibition_plinths(p_ugc_registry: Variant = null) -> void:
	## G10 Exhibition Plinths in IsleCabin main quiet alcoves — reads ugc_registry.exhibition ONLY (NEVER IsleCabin.stock/rooms!).
	if _exhibition_holder == null or not is_instance_valid(_exhibition_holder):
		_exhibition_holder = Node3D.new()
		_exhibition_holder.name = "CabinExhibitionPlinths"
		add_child(_exhibition_holder)
	for ch in _exhibition_holder.get_children():
		_exhibition_holder.remove_child(ch)
		ch.queue_free()
	_exhibition_plinth_nodes.clear()
	_prune_habitats_by_owner("cabin_exhibit")

	if site_id != Cabin.SITE or room_id != "main":
		return
	var reg: Variant = p_ugc_registry if p_ugc_registry != null else _resolve_ugc_registry()
	for slot_id in ["exhibit_plinth_0", "exhibit_plinth_1"]:
		var anchor_cfg: Dictionary = CABIN_EXHIBIT_ANCHORS[slot_id] as Dictionary
		var plinth := IsleItemModelForgeScript.build_item_model("furn_gallery_plinth", db, catalog)
		plinth.name = "ExhibitPlinth_" + slot_id
		plinth.position = anchor_cfg["pos"] as Vector3
		plinth.rotation_degrees.y = float(anchor_cfg.get("rot_y", 0.0))
		plinth.set_meta("exhibit_slot_id", slot_id)
		plinth.set_meta("exhibit_owner", String(anchor_cfg.get("owner", "clover")))

		var slot_d: Dictionary = {}
		if reg != null and reg.has_method("get_exhibition_slot"):
			var got_v: Variant = reg.call("get_exhibition_slot", slot_id)
			if got_v is Dictionary:
				slot_d = got_v as Dictionary

		if not slot_d.is_empty() and String(slot_d.get("kind", "")) == "item" and (slot_d.get("item_entry") is Dictionary):
			var entry := slot_d["item_entry"] as Dictionary
			var iid := String(entry.get("id", "")).strip_edges()
			if not iid.is_empty():
				var var_s := String(entry.get("variant", ""))
				var imeta: Dictionary = (entry.get("meta", {}) as Dictionary) if (entry.get("meta") is Dictionary) else {}
				var ex_node := _build_item_or_autowrap_habitat(iid, var_s, imeta, true)
				if ex_node != null:
					ex_node.name = "ExhibitedItem_" + iid
					_apply_keepsake_photo_frame(ex_node, iid, imeta)
					var is_hab := _populate_habitat_visuals(ex_node, iid, var_s, imeta, "cabin_exhibit")
					var lift := _fit_display_model_to_pad(ex_node, 0.64, 0.92)
					var anchor_node := plinth.get_node_or_null("ExhibitAnchor") as Node3D
					var anchor_off := IsleItemModelForgeScript.get_exhibit_anchor_offset(plinth)
					if anchor_node != null:
						ex_node.position = lift
						anchor_node.add_child(ex_node)
					else:
						ex_node.position = anchor_off + lift
						plinth.add_child(ex_node)
					if not is_hab:
						if ex_node.has_meta("critter_2d_billboard"):
							var pitch_d := player_actor.cam_pitch_deg if player_actor != null else -28.5
							var yaw_d := player_actor.cam_yaw_deg if player_actor != null else 0.0
							IsleCritterSpriteForgeScript.sync_billboard_to_camera(ex_node, pitch_d, yaw_d)
							_billboard_nodes.append(ex_node)
						if ex_node.has_meta("live_sea_3d"):
							_live_sea_nodes.append(ex_node)
						elif ex_node.has_meta("live_bug_3d"):
							_live_bug_nodes.append(ex_node)
					plinth.set_meta("exhibit_item_id", iid)
					plinth.set_meta("exhibit_placard_title", String(slot_d.get("placard_title", "")))
					plinth.set_meta("exhibit_placard_note", String(slot_d.get("placard_note", "")))

		_exhibition_holder.add_child(plinth)
		_exhibition_plinth_nodes[slot_id] = plinth


func get_exhibition_plinth_node(slot_id: String) -> Node3D:
	return _exhibition_plinth_nodes.get(slot_id, null) as Node3D


func pick_exhibition_plinth_by_ray(ro: Vector3, rd: Vector3) -> Dictionary:
	if _exhibition_plinth_nodes.is_empty():
		return {}
	var best_slot := ""
	var best_t := INF
	var best_node: Node3D = null
	for sid_v in _exhibition_plinth_nodes.keys():
		var pn := _exhibition_plinth_nodes[sid_v] as Node3D
		if pn == null or not is_instance_valid(pn):
			continue
		var p := pn.position
		var aabb := AABB(Vector3(p.x - 0.52, p.y, p.z - 0.52), Vector3(1.04, 1.85, 1.04))
		var pt: Variant = aabb.intersects_ray(ro, rd)
		if pt != null:
			var t := ((pt as Vector3) - ro).dot(rd)
			if t >= 0.0 and t < best_t:
				best_t = t
				best_slot = String(sid_v)
				best_node = pn
	if best_slot.is_empty() or best_node == null:
		return {}
	return {
		"slot_id": best_slot,
		"pos": best_node.position,
		"t": best_t,
		"item_id": String(best_node.get_meta("exhibit_item_id", "")),
		"placard_title": String(best_node.get_meta("exhibit_placard_title", "")),
		"placard_note": String(best_node.get_meta("exhibit_placard_note", "")),
		"owner": String(best_node.get_meta("exhibit_owner", "")),
	}


func _resolve_room_draft_preview_items(draft_or_items: Variant) -> Array[Dictionary]:
	## Pure zero-mutation projector translating a room_draft (`items` OR `ops`) into proposed layout entries.
	var out: Array[Dictionary] = []
	if draft_or_items == null:
		return out
	if draft_or_items is Array:
		for dv in (draft_or_items as Array):
			if dv is Dictionary:
				out.append((dv as Dictionary).duplicate(true))
		return out
	if not (draft_or_items is Dictionary):
		return out
	var draft := draft_or_items as Dictionary
	var raw_items_v: Variant = draft.get("items", null)
	if raw_items_v is Array and not (raw_items_v as Array).is_empty():
		for iv in (raw_items_v as Array):
			if iv is Dictionary:
				out.append((iv as Dictionary).duplicate(true))
		return out
	var ops_v: Variant = draft.get("ops", null)
	if not (ops_v is Array) or (ops_v as Array).is_empty():
		return out

	# Project ops onto a temporary deep copy of live room items — NEVER mutates home.rooms!
	var sim: Array[Dictionary] = []
	for live_v in get_room_items():
		if live_v is Dictionary:
			sim.append((live_v as Dictionary).duplicate(true))
	for op_idx in range((ops_v as Array).size()):
		var op_v: Variant = (ops_v as Array)[op_idx]
		if not (op_v is Dictionary):
			continue
		var op := op_v as Dictionary
		var okind := String(op.get("kind", "")).strip_edges().to_lower()
		match okind:
			"move":
				var m_uid := String(op.get("uid", "")).strip_edges()
				for si in range(sim.size()):
					if String(sim[si].get("uid", "")) == m_uid:
						sim[si]["x2"] = int(op.get("x2", sim[si].get("x2", 0)))
						sim[si]["z2"] = int(op.get("z2", sim[si].get("z2", 0)))
						sim[si]["rot"] = posmod(int(op.get("rot", sim[si].get("rot", 0))), 360)
						sim[si]["_draft_changed"] = true
						break
			"stow":
				var s_uid := String(op.get("uid", "")).strip_edges()
				for si2 in range(sim.size() - 1, -1, -1):
					if String(sim[si2].get("uid", "")) == s_uid:
						sim.remove_at(si2)
						break
			"place":
				var p_iid := String(op.get("item_id", op.get("id", ""))).strip_edges()
				if not p_iid.is_empty():
					sim.append({
						"uid": "_draft_place_%d" % op_idx,
						"id": p_iid,
						"variant": String(op.get("variant", "")),
						"x2": int(op.get("x2", 0)),
						"z2": int(op.get("z2", 0)),
						"rot": posmod(int(op.get("rot", 0)), 360),
						"meta": (op.get("meta", {}) as Dictionary).duplicate(true) if (op.get("meta") is Dictionary) else {},
						"_draft_changed": true,
					})
			"ghost_sketch":
				var sk_id := String(op.get("sketch_id", "")).strip_edges()
				if not sk_id.is_empty():
					var sk_iid := sk_id if (db != null and db.has_item(sk_id)) else ("ugc_" + sk_id)
					if db != null and not db.has_item(sk_iid):
						sk_iid = "furn_wooden_table"
					sim.append({
						"uid": "_draft_sketch_%d" % op_idx,
						"id": sk_iid,
						"variant": "",
						"x2": int(op.get("x2", 0)),
						"z2": int(op.get("z2", 0)),
						"rot": posmod(int(op.get("rot", 0)), 360),
						"meta": {"sketch_id": sk_id},
						"_draft_changed": true,
					})
	return sim


static func _apply_translucent_ghost_material(node: Node3D, ghost_mat: StandardMaterial3D) -> void:
	if node == null or not is_instance_valid(node):
		return
	for ch in node.find_children("*", "MeshInstance3D", true, false):
		var mi := ch as MeshInstance3D
		if mi != null:
			mi.material_override = ghost_mat
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if node is MeshInstance3D:
		var mroot := node as MeshInstance3D
		mroot.material_override = ghost_mat
		mroot.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for ch_sp in node.find_children("*", "Sprite3D", true, false):
		var sp := ch_sp as Sprite3D
		if sp != null:
			sp.modulate = Color(0.82, 0.98, 0.90, 0.56)
			sp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _render_room_draft_ghosts(draft_or_items: Variant) -> int:
	_clear_room_draft_ghost_nodes_only()
	var proposed := _resolve_room_draft_preview_items(draft_or_items)
	if proposed.is_empty():
		return 0

	# Visually hide live furniture nodes during preview (ZERO data mutation to home.rooms!)
	for live_v in get_room_items():
		if live_v is Dictionary:
			var luid := String((live_v as Dictionary).get("uid", ""))
			if not luid.is_empty():
				var ln := get_furniture_node(luid)
				if ln != null and is_instance_valid(ln) and ln.visible:
					ln.visible = false
					_draft_hidden_live_uids.append(luid)

	_room_draft_ghost_holder = Node3D.new()
	_room_draft_ghost_holder.name = "RoomDraftGhostPreview"
	add_child(_room_draft_ghost_holder)

	# Dual-backend translucent StandardMaterial3D (TRANSPARENCY_ALPHA, 0 instance uniform, 0 pure black)
	var ghost_mat := StandardMaterial3D.new()
	ghost_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ghost_mat.albedo_color = Color(0.72, 0.94, 0.84, 0.48)
	ghost_mat.roughness = 0.62
	ghost_mat.metallic = 0.0
	ghost_mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	ghost_mat.cull_mode = BaseMaterial3D.CULL_BACK

	var draft_hosts: Array[Dictionary] = []
	for hi_v in proposed:
		var hd := hi_v as Dictionary
		var hid := String(hd.get("id", ""))
		if IsleRoomLayoutScript.item_is_table_host(hid, db):
			var hfp := IsleRoomLayoutScript.get_item_footprint(hid, db, int(hd.get("rot", 0)))
			var hsy := IsleRoomLayoutScript.get_table_surface_y(hid, db, catalog)
			if site_id != Cabin.SITE:
				hsy *= INDOOR_FURN_SCALE
			draft_hosts.append({
				"uid": String(hd.get("uid", "")),
				"rect": Rect2i(int(hd.get("x2", 0)), int(hd.get("z2", 0)), hfp.x, hfp.y),
				"surf_y": hsy,
			})

	var spawned := 0
	for gi in range(proposed.size()):
		var it := proposed[gi]
		var iid := String(it.get("id", "")).strip_edges()
		if iid.is_empty():
			continue
		var uid := String(it.get("uid", "_draft_%d" % gi))
		var var_s := String(it.get("variant", ""))
		var x2 := int(it.get("x2", 0))
		var z2 := int(it.get("z2", 0))
		var rot := posmod(int(it.get("rot", 0)), 360)
		var imeta: Dictionary = (it.get("meta", {}) as Dictionary) if (it.get("meta") is Dictionary) else {}
		var gnode := IsleItemModelForgeScript.build_item_model(iid, db, catalog, var_s, imeta, false)
		if gnode == null:
			continue
		_apply_translucent_ghost_material(gnode, ghost_mat)

		var fp := IsleRoomLayoutScript.get_item_footprint(iid, db, rot)
		var layer := IsleRoomLayoutScript.get_item_place_layer(iid, db)
		var pos := IsleRoomLayoutScript.cell_to_world_center(x2, z2, fp)
		if layer == "rug":
			pos.y = 0.025
		elif layer == "wall":
			pos = IsleRoomLayoutScript.compute_wall_world_pos(x2, z2, fp, current_spec, rot)
		elif layer == "surface":
			var sy := 0.0
			var cand_r := Rect2i(x2, z2, fp.x, fp.y)
			for th in draft_hosts:
				if String(th["uid"]) == uid:
					continue
				if (th["rect"] as Rect2i).encloses(cand_r):
					sy = float(th["surf_y"])
					break
			pos.y = sy + 0.01
		else:
			pos.y = 0.01

		gnode.name = "DraftGhost_%d_%s" % [gi, iid]
		gnode.position = pos
		gnode.rotation_degrees.y = float(rot)
		var scale_in := (site_id != Cabin.SITE) and (layer != "rug") and (layer != "wall")
		if scale_in and not gnode.has_meta("critter_2d_billboard"):
			gnode.scale = Vector3.ONE * INDOOR_FURN_SCALE
		gnode.set_meta("room_draft_ghost", true)
		gnode.set_meta("draft_item_id", iid)
		_room_draft_ghost_holder.add_child(gnode)
		spawned += 1
	return spawned


func _clear_room_draft_ghost_nodes_only() -> void:
	for uid in _draft_hidden_live_uids:
		var ln := get_furniture_node(uid)
		if ln != null and is_instance_valid(ln):
			ln.visible = true
	_draft_hidden_live_uids.clear()
	if _room_draft_ghost_holder != null and is_instance_valid(_room_draft_ghost_holder):
		if _room_draft_ghost_holder.get_parent() != null:
			_room_draft_ghost_holder.get_parent().remove_child(_room_draft_ghost_holder)
		_room_draft_ghost_holder.queue_free()
	_room_draft_ghost_holder = null


func set_room_draft_preview(draft_or_items: Variant) -> int:
	## G11 Zero-mutation room_draft ghost preview (accepts room_draft Dict w/ ops or items, or Array; null/empty clears).
	if draft_or_items == null:
		clear_room_draft_preview()
		return 0
	if (draft_or_items is Dictionary and (draft_or_items as Dictionary).is_empty()) or (draft_or_items is Array and (draft_or_items as Array).is_empty()):
		clear_room_draft_preview()
		return 0
	var cnt := _render_room_draft_ghosts(draft_or_items)
	_manual_draft_preview_active = cnt > 0
	_synced_decor_draft_sig = ""
	return cnt


func clear_room_draft_preview() -> void:
	_clear_room_draft_ghost_nodes_only()
	_manual_draft_preview_active = false
	_synced_decor_draft_sig = ""


func is_room_draft_preview_active() -> bool:
	return _room_draft_ghost_holder != null and is_instance_valid(_room_draft_ghost_holder) and _room_draft_ghost_holder.get_child_count() > 0


func get_room_draft_ghost_count() -> int:
	if _room_draft_ghost_holder == null or not is_instance_valid(_room_draft_ghost_holder):
		return 0
	return _room_draft_ghost_holder.get_child_count()


func _sync_decor_ui_room_draft_preview() -> void:
	if _manual_draft_preview_active:
		return
	var dui: Variant = _resolve_interior_decor_ui()
	if dui == null or not dui.has_method("is_previewing_room_draft"):
		if not _synced_decor_draft_sig.is_empty():
			_clear_room_draft_ghost_nodes_only()
			_synced_decor_draft_sig = ""
		return
	if not bool(dui.call("is_previewing_room_draft")):
		if not _synced_decor_draft_sig.is_empty():
			_clear_room_draft_ghost_nodes_only()
			_synced_decor_draft_sig = ""
		return
	# If IsleInteriorDecorUi already spawned 3D ghosts inside RoomDraftPreviewGhosts, avoid duplicating them.
	var ui_ghosts := get_node_or_null("RoomDraftPreviewGhosts") as Node3D
	if ui_ghosts != null and is_instance_valid(ui_ghosts) and ui_ghosts.get_child_count() > 0:
		if not _synced_decor_draft_sig.is_empty():
			_clear_room_draft_ghost_nodes_only()
			_synced_decor_draft_sig = ""
		return
	var draft_v: Variant = dui.call("get_previewed_room_draft")
	if not (draft_v is Dictionary) or (draft_v as Dictionary).is_empty():
		return
	var draft := draft_v as Dictionary
	var sig := "%s|%d|%s" % [String(draft.get("id", "")), int(draft.get("updated_utc", 0)), room_id]
	if sig != _synced_decor_draft_sig:
		_synced_decor_draft_sig = sig
		_render_room_draft_ghosts(draft)
