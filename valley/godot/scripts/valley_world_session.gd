extends RefCounted
## Live scene snapshots are independent of the editor's in-memory undo history.
## A template may cast the same character in several standalone demos. An
## explicit portal transfer gives that character a single world location.

var scenes: Dictionary = {}
var residents: Dictionary = {}
var settlements: Dictionary = {}
var histories: Dictionary = {}
var character_packs: Dictionary = {}
var blueprints: Dictionary = {}
var catalog_overrides: Dictionary = {}
var active_scene := ""
var solar_hour := 10.5
var store
var load_error := ""
var recovered := false
var slot := ""


func open_slot(name: String) -> void:
	if name.is_empty():
		return
	if not name.is_valid_ascii_identifier() or name.length() > 64:
		load_error = "invalid_slot"
		return
	slot = name
	store = preload("res://scripts/valley_world_store.gd").new("user://worlds/" + name)
	var result: Dictionary = store.load_world()
	if not result.ok:
		if result.reason != "no_save":
			load_error = result.reason
		return
	var world: Dictionary = result.world
	for key in ["character_packs", "blueprints", "catalog_overrides"]:
		if not world.get(key, {}) is Dictionary:
			load_error = "invalid_world_dependencies"
			return
	for person in world.residents.values():
		if not person is Dictionary or not person.get("scene_path") is String:
			load_error = "invalid_world_resident"
			return
	for receipt in world.settlements.values():
		if not receipt is Dictionary or not receipt.get("fingerprint") is String or not receipt.get("result") is Dictionary:
			load_error = "invalid_receipt"
			return
	scenes = world.scenes
	residents = world.residents
	settlements = world.settlements
	character_packs = world.get("character_packs", {})
	blueprints = world.get("blueprints", {})
	catalog_overrides = world.get("catalog_overrides", {})
	active_scene = world.active_scene
	solar_hour = world.solar_hour
	recovered = result.get("recovered", false)


func restore_dependencies(loader: ValleySceneLoader) -> void:
	loader.capability_bus.runtime_catalog_overrides = catalog_overrides.duplicate(true)
	for cid in character_packs:
		var pack = character_packs[cid]
		if not pack is Dictionary or not pack.get("spec") is Dictionary or not pack.get("textures_b64") is Dictionary:
			load_error = "invalid_character_pack"
			return
		var result := loader.character_registry.register_custom_from_b64_payload(pack.spec, pack.textures_b64)
		if not result.get("ok", false):
			load_error = "invalid_character_pack"
			return
	for bid in blueprints:
		var bp = blueprints[bid]
		if not bp is Dictionary or bp.get("id") != bid:
			load_error = "invalid_blueprint"
			return
		if not UgcProceduralAssetBuilder.lint_blueprint(loader.catalog, bp).get("ok", false):
			load_error = "invalid_blueprint"
			return
		loader.catalog.register_ugc_blueprint(bp, false)


func capture(loader: ValleySceneLoader, hour: float) -> void:
	var path := loader.current_scene_path
	if path.is_empty() or path.begins_with("guest://"):
		return
	active_scene = path
	solar_hour = hour
	catalog_overrides = loader.capability_bus.runtime_catalog_overrides.duplicate(true)
	var scene := loader.serialize_scene_dict()
	var refs: Array = []
	for actor in loader.resident_actors:
		if not is_instance_valid(actor):
			continue
		var cid: String = actor.char_id
		if store != null and not loader.character_registry.is_builtin(cid):
			var pack := loader.character_registry.export_character_for_bundle(cid)
			if not pack.is_empty():
				character_packs[cid] = pack
		var seated: bool = actor.is_seated_or_seating() and not actor.occupied_socket_uid.is_empty()
		var pos: Vector3 = actor.current_anchor_pos
		if actor.state == ValleyResidentActor.State.HOPPING_TO_STAND:
			pos = actor.last_stand_pos
		var ref := {"char_id": cid, "pos": [pos.x, pos.y, pos.z],
			"sprite": cid + ("_sit.png" if seated else "_front.png")}
		if seated:
			ref["seat_uid"] = actor.occupied_socket_uid
		if not actor.equipped_prop_id.is_empty() and not actor.get_meta("auto_rain_umbrella", false):
			ref["equipped_prop"] = actor.equipped_prop_id
		refs.append(ref)
		var tracked: bool = residents.get(cid, {}).get("transferred", false)
		residents[cid] = {"scene_path": path, "transferred": tracked}
	scene["residents_ref"] = refs
	scenes[path] = scene


func transfer(cid: String, path: String) -> void:
	residents[cid] = {"scene_path": path, "transferred": true}
	for other in scenes:
		if other != path:
			_remove_resident(scenes[other], cid)


func _remove_resident(scene: Dictionary, cid: String) -> void:
	var refs: Array = scene.get("residents_ref", [])
	for i in range(refs.size() - 1, -1, -1):
		if refs[i].get("char_id", "") == cid:
			refs.remove_at(i)
	for block in scene.get("blocks", []):
		var state: Dictionary = block.get("state", {})
		var ids: Array = state.get("occupant_ids", [])
		if state.get("occupant_id", "") == cid or ids.has(cid):
			ids.erase(cid)
			state["occupied"] = not ids.is_empty()
			state["occupant_id"] = ids.front() if not ids.is_empty() else ""


func prepare_scene(path: String, registry: ValleyCharacterRegistry, reset: bool) -> Dictionary:
	if path.is_empty() or path.begins_with("guest://"):
		return {}
	var data: Variant = null if reset else scenes.get(path)
	if data == null and FileAccess.file_exists(path):
		var parser := JSON.new()
		if parser.parse(FileAccess.get_file_as_string(path)) == OK:
			data = parser.data
	# Validate before clearing the live scene or consuming its undo stack.
	if not data is Dictionary or data.get("type") not in ["indoor", "outdoor"]:
		return {}
	for key in ["blocks", "residents_ref", "buildings", "asset_links"]:
		if not data.get(key, []) is Array:
			return {}
		for item in data.get(key, []):
			if not item is Dictionary:
				return {}
			if key != "asset_links":
				var pos = item.get("pos", [0, 0, 0])
				if not pos is Array or pos.size() != 3:
					return {}
				for n in pos:
					if not (n is float or n is int) or not is_finite(n):
						return {}
	for key in ["room_spec", "terrain_grid", "camera"]:
		if not data.get(key, {}) is Dictionary:
			return {}
	var scene: Dictionary = data.duplicate(true)
	for ref in scene.get("residents_ref", []):
		ref["char_id"] = registry.resolve_char_id_from_ref(ref)
	for cid in residents:
		var person: Dictionary = residents[cid]
		if person.get("transferred", false) and person.scene_path != path:
			_remove_resident(scene, cid)
	return scene


func status() -> Dictionary:
	var locations := {}
	for cid in residents:
		if residents[cid].get("transferred", false):
			locations[cid] = residents[cid].scene_path
	return {"slot": slot, "persistent": store != null and load_error.is_empty(),
		"load_error": load_error, "recovered": recovered, "resident_locations": locations,
		"settlement_count": settlements.size()}


func checkpoint() -> Dictionary:
	if not load_error.is_empty():
		return {"ok": false, "reason": load_error}
	if store == null:
		return {"ok": false, "reason": "volatile_world"}
	return store.save_world({"active_scene": active_scene, "solar_hour": solar_hour,
		"scenes": scenes, "residents": residents, "settlements": settlements,
		"character_packs": character_packs, "blueprints": blueprints, "catalog_overrides": catalog_overrides})


# Request IDs are scoped to the world. The scene is part of the fingerprint
# because different scenes may use the same local furniture ID.
func settle_asset(loader: ValleySceneLoader, hour: float, request_id: String, uid: String,
		action: String, args: Dictionary) -> Dictionary:
	var path := loader.current_scene_path
	if path.begins_with("guest://"):
		return {"ok": false, "reason": "guest_world"}
	if request_id.length() > 128 or request_id.strip_edges().is_empty():
		return {"ok": false, "reason": "invalid_request_id"}
	var fingerprint := JSON.stringify([path, uid, action, args], "", true, true).sha256_text()
	if settlements.has(request_id):
		var previous: Dictionary = settlements[request_id]
		if previous.fingerprint != fingerprint:
			return {"ok": false, "reason": "request_id_conflict"}
		var replay: Dictionary = previous.result.duplicate(true)
		replay["replayed"] = true
		return replay
	if not load_error.is_empty():
		return {"ok": false, "reason": load_error}
	var bus := loader.capability_bus
	var before := {}
	if store != null:
		for rec in loader.spawned_records:
			before[rec.data.inst_uid] = rec.capabilities.state.duplicate(true)
	if not bus.invoke_asset_action(loader, uid, action, args):
		return {"ok": false, "reason": "action_rejected"}
	var result := {"ok": true, "request_id": request_id, "scene_path": path,
		"target_uid": uid, "action": action, "durable": store != null,
		"state": loader.find_record_by_uid(uid).capabilities.state.duplicate(true)}
	settlements[request_id] = {"fingerprint": fingerprint, "result": result}
	if store != null:
		capture(loader, hour)
		var saved := checkpoint()
		if not saved.ok:
			settlements.erase(request_id)
			for rec in loader.spawned_records:
				rec.capabilities.state = before[rec.data.inst_uid]
			bus.sync_all_scene_effectors(loader)
			capture(loader, hour)
			return {"ok": false, "reason": saved.reason}
	return result
