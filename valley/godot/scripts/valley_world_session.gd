extends RefCounted
## Live scene snapshots are independent of the editor's in-memory undo history.
## A template may cast the same character in several standalone demos. An
## explicit portal transfer gives that character a single world location.

const ItemLedger = preload("res://scripts/valley_item_ledger.gd")
const JournalLedger = preload("res://scripts/valley_journal_ledger.gd")
const WorldClock = preload("res://scripts/valley_world_clock.gd")
const WeatherModel = preload("res://scripts/valley_weather_model.gd")
const DailyCycle = preload("res://scripts/valley_daily_cycle.gd")
const WorldStore = preload("res://scripts/valley_world_store.gd")
const DEFAULT_ISLAND_NAME: String = "MaiValley"
const DEFAULT_WORLD_SEED: int = 20260401
const LEGACY_GAMEPLAY_KEYS: PackedStringArray = ["economy", "garden", "encyclopedia", "household"]
const LEGACY_CAMERA_YAWS := {
	"res://scenes_data/05_outdoor_town_street.json": -9.0,
	"res://scenes_data/06_outdoor_autumn_pond_garden.json": 6.0,
}

const READING_PROGRESS_PER_SEC: float = 0.015
const OFFLINE_MIN_ELAPSED_SEC: int = 30
const OFFLINE_READING_RATIO: float = 0.25
const OFFLINE_MAX_READING_SEC: float = 24.0

var scenes: Dictionary = {}
var residents: Dictionary = {}
var settlements: Dictionary = {}
var histories: Dictionary = {}
var character_packs: Dictionary = {}
var blueprints: Dictionary = {}
var catalog_overrides: Dictionary = {}
var item_ledger = ItemLedger.new()
var journal_ledger = JournalLedger.new()
var world_clock = WorldClock.new()
var activities: Dictionary = {} # char_id_lower -> active activity dict
var world_epoch: int = 1
var economy: Dictionary = {}
var garden: Dictionary = {}
var encyclopedia: Dictionary = {}
var household: Dictionary = {}
var gameplay: Dictionary = {}
var _gameplay_modules: Dictionary = {} # module_key -> object with export_state()/import_state(dict)
var _scene_reconciler: Callable = Callable()
var _txn_depth: int = 0
var settings: Dictionary = default_settings()
var world_seed: int = DEFAULT_WORLD_SEED
var island_name: String = DEFAULT_ISLAND_NAME
var weather_algo_version: int = WeatherModel.WEATHER_ALGO_VERSION
var realtime_clock_enabled: bool = false
var last_saved_unix: int = 0
var last_offline_catchup: Array[Dictionary] = []
var active_scene := ""
var world_mode := "formal"
var solar_hour := 10.5
var store
var load_error := ""
var recovered := false
var slot := ""


func set_scene_reconciler(cb: Callable) -> void:
	_scene_reconciler = cb


func set_realtime_clock_enabled(enabled: bool) -> void:
	realtime_clock_enabled = enabled


func set_hemisphere(hemi: String) -> String:
	var norm: String = hemi.strip_edges().to_lower()
	if not (norm in WorldStore.VALID_HEMISPHERES):
		norm = "north"
	settings["hemisphere"] = norm
	world_clock.set_hemisphere(norm)
	return norm


func set_setting(key: String, value: Variant) -> bool:
	var candidate: Dictionary = settings.duplicate(true)
	candidate[key] = value
	var chk: Dictionary = WorldStore.validate_settings(candidate)
	if not bool(chk.get("ok", false)):
		return false
	settings = candidate
	if key == "hemisphere":
		world_clock.set_hemisphere(String(settings["hemisphere"]))
	return true


func register_gameplay_module(key: String, mod: Variant) -> bool:
	var clean_key: String = key.strip_edges()
	if clean_key.is_empty() or clean_key.length() > 64 or mod == null:
		return false
	if not (mod is Object):
		return false
	var obj: Object = mod
	if not obj.has_method("export_state") or not obj.has_method("import_state"):
		return false
	_gameplay_modules[clean_key] = obj
	var seed_state: Dictionary = {}
	if gameplay.has(clean_key) and gameplay[clean_key] is Dictionary and not (gameplay[clean_key] as Dictionary).is_empty():
		seed_state = (gameplay[clean_key] as Dictionary).duplicate(true)
	elif clean_key in LEGACY_GAMEPLAY_KEYS:
		var legacy_d: Dictionary = _get_legacy_gameplay_dict(clean_key)
		if not legacy_d.is_empty():
			seed_state = legacy_d.duplicate(true)
			gameplay[clean_key] = seed_state.duplicate(true)
	if not seed_state.is_empty():
		obj.call("import_state", seed_state)
	else:
		var exported: Variant = obj.call("export_state")
		if exported is Dictionary:
			gameplay[clean_key] = (exported as Dictionary).duplicate(true)
			if clean_key in LEGACY_GAMEPLAY_KEYS:
				_set_legacy_gameplay_dict(clean_key, gameplay[clean_key])
	return true


func unregister_gameplay_module(key: String) -> void:
	var clean_key: String = key.strip_edges()
	if _gameplay_modules.has(clean_key):
		var obj: Object = _gameplay_modules[clean_key]
		if is_instance_valid(obj) and obj.has_method("export_state"):
			var exported: Variant = obj.call("export_state")
			if exported is Dictionary:
				gameplay[clean_key] = (exported as Dictionary).duplicate(true)
				if clean_key in LEGACY_GAMEPLAY_KEYS:
					_set_legacy_gameplay_dict(clean_key, gameplay[clean_key])
		_gameplay_modules.erase(clean_key)


func get_gameplay_module(key: String) -> Variant:
	return _gameplay_modules.get(key.strip_edges(), null)


func _get_legacy_gameplay_dict(key: String) -> Dictionary:
	match key:
		"economy":
			return economy
		"garden":
			return garden
		"encyclopedia":
			return encyclopedia
		"household":
			return household
	return {}


func _set_legacy_gameplay_dict(key: String, val: Dictionary) -> void:
	var copy_d: Dictionary = val.duplicate(true)
	match key:
		"economy":
			economy = copy_d
		"garden":
			garden = copy_d
		"encyclopedia":
			encyclopedia = copy_d
		"household":
			household = copy_d


func _sync_registered_modules_to_gameplay() -> void:
	for lk in LEGACY_GAMEPLAY_KEYS:
		if _gameplay_modules.has(lk):
			var mod_obj: Object = _gameplay_modules[lk]
			if is_instance_valid(mod_obj) and mod_obj.has_method("export_state"):
				var exp_v: Variant = mod_obj.call("export_state")
				if exp_v is Dictionary:
					var exp_d: Dictionary = (exp_v as Dictionary).duplicate(true)
					gameplay[lk] = exp_d
					_set_legacy_gameplay_dict(lk, exp_d)
		else:
			var leg_d: Dictionary = _get_legacy_gameplay_dict(lk)
			if not leg_d.is_empty():
				gameplay[lk] = leg_d.duplicate(true)
			elif gameplay.has(lk) and gameplay[lk] is Dictionary:
				_set_legacy_gameplay_dict(lk, gameplay[lk])
	for mk in _gameplay_modules.keys():
		var mks: String = String(mk)
		if mks in LEGACY_GAMEPLAY_KEYS:
			continue
		var other_obj: Object = _gameplay_modules[mk]
		if is_instance_valid(other_obj) and other_obj.has_method("export_state"):
			var exp_o: Variant = other_obj.call("export_state")
			if exp_o is Dictionary:
				gameplay[mks] = (exp_o as Dictionary).duplicate(true)


func _import_gameplay_to_registered_modules() -> void:
	for mk in _gameplay_modules.keys():
		var mks: String = String(mk)
		var mod_obj: Object = _gameplay_modules[mk]
		if not is_instance_valid(mod_obj) or not mod_obj.has_method("import_state"):
			continue
		var state_d: Dictionary = {}
		if gameplay.has(mks) and gameplay[mks] is Dictionary:
			state_d = (gameplay[mks] as Dictionary).duplicate(true)
		elif mks in LEGACY_GAMEPLAY_KEYS:
			state_d = _get_legacy_gameplay_dict(mks).duplicate(true)
		mod_obj.call("import_state", state_d)


func _invoke_scene_reconciler(loader: ValleySceneLoader, phase: String) -> void:
	if loader == null or not _scene_reconciler.is_valid():
		return
	var arg_count: int = _scene_reconciler.get_argument_count()
	if arg_count <= 0:
		_scene_reconciler.call()
	elif arg_count == 1:
		_scene_reconciler.call(loader)
	else:
		_scene_reconciler.call(loader, phase)


static func default_settings() -> Dictionary:
	return {
		"hemisphere": "north",
		"ambience_muted": false,
		"sfx_muted": false,
		"compact_window": false,
		"always_on_top": false,
		"companion_corner": "bottom_right",
		"onboarded": false,
	}


static func _derive_default_seed(slot_name: String) -> int:
	if slot_name.is_empty():
		return DEFAULT_WORLD_SEED
	var h: int = DEFAULT_WORLD_SEED
	for i in range(slot_name.length()):
		h = ((h * 33) ^ slot_name.unicode_at(i)) & 0x7FFFFFFF
	return maxi(1, h)


func open_slot(name: String) -> void:
	if name.is_empty():
		return
	if not name.is_valid_ascii_identifier() or name.length() > 64:
		load_error = "invalid_slot"
		return
	slot = name
	world_seed = _derive_default_seed(name)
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
	if world.has("items"):
		var items_check: Dictionary = ItemLedger.validate_items_dict(world["items"])
		if not bool(items_check.get("ok", false)):
			load_error = String(items_check.get("reason", "invalid_items"))
			return
	if world.has("journal"):
		var j_chk: Dictionary = JournalLedger.validate_entries(world["journal"])
		if not bool(j_chk.get("ok", false)):
			load_error = String(j_chk.get("reason", "invalid_journal"))
			return
	if world.has("clock"):
		var clk_chk: Dictionary = WorldClock.validate_state(world["clock"])
		if not bool(clk_chk.get("ok", false)):
			load_error = String(clk_chk.get("reason", "invalid_clock"))
			return
	if world.has("settings"):
		var st_chk: Dictionary = WorldStore.validate_settings(world["settings"])
		if not bool(st_chk.get("ok", false)):
			load_error = String(st_chk.get("reason", "invalid_settings"))
			return
	if world.has("gameplay"):
		var gp_chk: Dictionary = WorldStore.validate_gameplay(world["gameplay"])
		if not bool(gp_chk.get("ok", false)):
			load_error = String(gp_chk.get("reason", "invalid_gameplay"))
			return
	if world.has("weather_algo_version"):
		var wav_v: Variant = world["weather_algo_version"]
		if not (wav_v is int or wav_v is float) or not is_finite(float(wav_v)) or int(wav_v) < 1 or int(wav_v) > WeatherModel.WEATHER_ALGO_VERSION:
			load_error = "invalid_weather_algo_version"
			return
	for opt_k in ["economy", "garden", "encyclopedia", "household"]:
		if world.has(opt_k) and not (world[opt_k] is Dictionary):
			load_error = "invalid_" + opt_k
			return
	scenes = world.scenes
	residents = world.residents
	settlements = world.settlements
	character_packs = world.get("character_packs", {})
	blueprints = world.get("blueprints", {})
	catalog_overrides = world.get("catalog_overrides", {})
	active_scene = world.active_scene
	var saved_mode: String = String(world.get("world_mode", "")).strip_edges().to_lower()
	if saved_mode in ["formal", "dev"]:
		world_mode = saved_mode
	else:
		world_mode = "formal" if ValleyWorldTopology.is_formal_scene_path(active_scene) else "dev"
	if world.has("items"):
		item_ledger.import_items(world["items"], bool(world.get("items_bootstrapped", true)))
	else:
		item_ledger.clear()
		if world_mode == "formal":
			item_ledger.bootstrap_from_formal_templates()
	if world.has("journal") and world["journal"] is Array:
		journal_ledger.import_entries(world["journal"] as Array)
	else:
		journal_ledger.clear()
	if world.has("activities") and world["activities"] is Dictionary:
		activities = (world["activities"] as Dictionary).duplicate(true)
	else:
		activities = {}
	settings = default_settings()
	var had_settings_hemi: bool = false
	if world.has("settings") and world["settings"] is Dictionary:
		var loaded_settings: Dictionary = world["settings"]
		had_settings_hemi = loaded_settings.has("hemisphere")
		for sk in loaded_settings.keys():
			settings[sk] = loaded_settings[sk]
	last_saved_unix = int(result.get("saved_at_unix", 0))
	world_clock = WorldClock.new()
	if world.has("clock") and world["clock"] is Dictionary:
		world_clock.import_state(world["clock"] as Dictionary)
		if not had_settings_hemi and (world["clock"] as Dictionary).has("hemisphere"):
			settings["hemisphere"] = world_clock.hemisphere
	elif last_saved_unix > 0:
		# Legacy v1 saves without a clock block seed high-water from saved_at_unix so elapsed offline days are computed accurately.
		world_clock.advance_to(last_saved_unix)
	# Single source of truth: settings.hemisphere always drives world_clock.hemisphere.
	world_clock.set_hemisphere(String(settings.get("hemisphere", "north")))
	gameplay = (world["gameplay"] as Dictionary).duplicate(true) if (world.has("gameplay") and world["gameplay"] is Dictionary) else {}
	for lk in LEGACY_GAMEPLAY_KEYS:
		if world.has(lk) and world[lk] is Dictionary:
			var leg_copy: Dictionary = (world[lk] as Dictionary).duplicate(true)
			_set_legacy_gameplay_dict(lk, leg_copy)
			if not gameplay.has(lk) or (gameplay[lk] as Dictionary).is_empty():
				gameplay[lk] = leg_copy.duplicate(true)
		elif gameplay.has(lk) and gameplay[lk] is Dictionary:
			_set_legacy_gameplay_dict(lk, gameplay[lk])
		else:
			_set_legacy_gameplay_dict(lk, {})
	_import_gameplay_to_registered_modules()
	weather_algo_version = int(world.get("weather_algo_version", WeatherModel.WEATHER_ALGO_VERSION))
	world_seed = int(world["world_seed"]) if world.has("world_seed") else _derive_default_seed(name)
	var loaded_name: String = String(world.get("island_name", "")).strip_edges()
	island_name = loaded_name if not loaded_name.is_empty() else DEFAULT_ISLAND_NAME
	last_offline_catchup.clear()
	solar_hour = world.solar_hour
	recovered = bool(result.get("recovered", false))
	if not world.has("interior_version"):
		_split_shared_interiors()
	# Always increment world_epoch on every successful load (normal or backup recovery)
	# and persist immediately on non-volatile slots to invalidate pre-restart stale requests.
	var base_epoch: int = maxi(1, int(world.get("world_epoch", 1)))
	world_epoch = base_epoch + 1
	if store != null and load_error.is_empty():
		var epoch_opts: Dictionary = {"rotate_backup": false}
		if last_saved_unix > 0:
			epoch_opts["saved_at_unix"] = last_saved_unix
		store.save_world(_build_save_payload(), epoch_opts)


# Older worlds stored all doors of the same plan under one path. Keep the
# player's only copy with the building identified by its saved exit.
func _split_shared_interiors() -> void:
	for key in ValleyWorldTopology.HOMES:
		var info: Dictionary = ValleyWorldTopology.HOMES[key]
		if info.get("original", false):
			continue
		var source: String = ValleyWorldTopology.BUILTIN_SCENES[info.outside].path
		var old: String = ValleyWorldTopology.BUILTIN_SCENES[info.plan].path
		var target := ValleyWorldTopology.home_path(key)
		var outside: Dictionary = scenes.get(source, {})
		for group in ["buildings", "blocks"]:
			if not outside.get(group) is Array:
				continue
			var field := "id" if group == "buildings" else "attached_bldg"
			for entry in outside[group]:
				if entry is Dictionary and entry.get(field) == key and entry.get("portal_to") == old:
					entry.portal_to = target
		var saved: Dictionary = scenes.get(old, {})
		if scenes.has(target) or not saved.get("room_spec") is Dictionary or saved.room_spec.get("exit_portal_to") != source:
			continue
		saved["interior_key"] = key
		scenes[target] = saved
		scenes.erase(old)
		if active_scene == old:
			active_scene = target
		for person in residents.values():
			if person.scene_path == old:
				person.scene_path = target
		for receipt in settlements.values():
			if receipt.result.get("scene_path") == old:
				receipt["original_path"] = old
				receipt.result.scene_path = target


func restore_dependencies(loader: ValleySceneLoader) -> void:
	loader.capability_bus.runtime_catalog_overrides = catalog_overrides.duplicate(true)
	for cid in character_packs:
		var pack = character_packs[cid]
		if not pack is Dictionary or not pack.get("spec") is Dictionary or not pack.get("textures_b64") is Dictionary:
			load_error = "invalid_character_pack"
			return
		var spec_d: Dictionary = (pack.spec as Dictionary).duplicate(true)
		if not spec_d.has("id"):
			spec_d["id"] = String(cid)
		var result := loader.character_registry.register_custom_from_b64_payload(spec_d, pack.textures_b64, false, false, true)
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


func ensure_formal_items_bootstrapped() -> void:
	if world_mode == "formal":
		item_ledger.bootstrap_from_formal_templates()


func capture(loader: ValleySceneLoader, hour: float) -> void:
	var path := loader.current_scene_path
	if path.is_empty() or path.begins_with("guest://"):
		return
	active_scene = path
	# When real-time clock drives the world, external/preview hour must never overwrite authoritative solar_hour.
	if not realtime_clock_enabled and is_finite(hour):
		solar_hour = hour
	catalog_overrides = loader.capability_bus.runtime_catalog_overrides.duplicate(true)
	item_ledger.sync_from_live_scene(loader)
	var scene := loader.serialize_scene_dict()
	var refs: Array = []
	for actor in loader.resident_actors:
		if not is_instance_valid(actor):
			continue
		var cid: String = actor.char_id
		if loader.character_registry != null and not loader.character_registry.is_builtin(cid):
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
		if not actor.held_item_id.is_empty():
			ref["held_item_id"] = actor.held_item_id
		if not actor.equipped_prop_id.is_empty() and not actor.get_meta("auto_rain_umbrella", false):
			ref["equipped_prop"] = actor.equipped_prop_id
		refs.append(ref)
		var tracked: bool = (world_mode == "formal") or residents.get(cid, {}).get("transferred", false)
		residents[cid] = {"scene_path": path, "transferred": tracked}
		if world_mode == "formal":
			for other in scenes:
				if other != path:
					_remove_resident(scenes[other], cid)
	scene["residents_ref"] = refs
	scenes[path] = scene
	_sync_active_reading_to_journal()


func transfer(cid: String, path: String) -> void:
	residents[cid] = {"scene_path": path, "transferred": true}
	for other in scenes:
		if other != path:
			_remove_resident(scenes[other], cid)


func remove_resident_everywhere(cid: String) -> void:
	if cid.is_empty():
		return
	residents.erase(cid)
	activities.erase(cid.strip_edges().to_lower())
	for sc_path in scenes:
		_remove_resident(scenes[sc_path], cid)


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


func prepare_scene(path: String, registry: ValleyCharacterRegistry, reset: bool, initial: Dictionary = {}, catalog: ValleyCatalog = null) -> Dictionary:
	if path.is_empty() or path.begins_with("guest://"):
		return {}
	var data: Variant = null if reset else scenes.get(path)
	if data == null and not initial.is_empty():
		data = initial
	if data == null and not path.begins_with("interior://") and FileAccess.file_exists(path):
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
	# Saved scenes include the original camera header. Keep any custom yaw.
	if not reset and scenes.has(path) and LEGACY_CAMERA_YAWS.has(path):
		var camera: Dictionary = scene.get("camera", {})
		if camera.get("yaw") == LEGACY_CAMERA_YAWS[path]:
			camera["yaw"] = 0.0
	# Preserve customised rooms. Only extend a legacy built-in floor with its original dimensions.
	if not reset and scenes.has(path) and path.begins_with("res://scenes_data/") and scene.has("room_spec"):
		var room: Dictionary = scene.room_spec
		if not room.has("front_wing") and FileAccess.file_exists(path):
			var template = JSON.parse_string(FileAccess.get_file_as_string(path))
			if template is Dictionary and template.get("room_spec") is Dictionary:
				var base: Dictionary = template.room_spec
				if base.has("front_wing") and room.get("width_m") == base.width_m and room.get("depth_m") == base.depth_m and room.get("door_x", 0.0) == 0.0:
					room["front_wing"] = base.front_wing
					room["door_x"] = base.door_x
	for ref in scene.get("residents_ref", []):
		ref["char_id"] = registry.resolve_char_id_from_ref(ref)
	for cid in residents:
		var person: Dictionary = residents[cid]
		if (world_mode == "formal" or person.get("transferred", false)) and person.scene_path != path:
			_remove_resident(scene, cid)
	if world_mode == "formal":
		item_ledger.bootstrap_from_formal_templates()
	item_ledger.reconcile_scene_dict(scene, path, catalog)
	return scene


func status() -> Dictionary:
	var locations := {}
	for cid in residents:
		if world_mode == "formal" or residents[cid].get("transferred", false):
			locations[cid] = residents[cid].scene_path
	return {"slot": slot, "world_mode": world_mode, "world_epoch": world_epoch,
		"day_serial": world_clock.day_serial, "island_name": island_name, "world_seed": world_seed,
		"hemisphere": String(settings.get("hemisphere", world_clock.hemisphere)),
		"weather_algo_version": weather_algo_version,
		"persistent": store != null and load_error.is_empty(),
		"load_error": load_error, "recovered": recovered, "resident_locations": locations,
		"settlement_count": settlements.size(), "item_count": item_ledger.items.size(),
		"journal_count": journal_ledger.entries.size()}


func _build_save_payload() -> Dictionary:
	world_clock.set_hemisphere(String(settings.get("hemisphere", "north")))
	_sync_registered_modules_to_gameplay()
	return {
		"interior_version": 1,
		"world_mode": world_mode,
		"world_epoch": world_epoch,
		"active_scene": active_scene,
		"solar_hour": solar_hour,
		"scenes": scenes,
		"residents": residents,
		"settlements": settlements,
		"character_packs": character_packs,
		"blueprints": blueprints,
		"catalog_overrides": catalog_overrides,
		"items": item_ledger.export_items(),
		"items_bootstrapped": item_ledger.bootstrapped_formal,
		"activities": activities.duplicate(true),
		"journal": journal_ledger.export_entries(),
		"clock": world_clock.export_state(),
		"economy": economy.duplicate(true),
		"garden": garden.duplicate(true),
		"encyclopedia": encyclopedia.duplicate(true),
		"household": household.duplicate(true),
		"gameplay": gameplay.duplicate(true),
		"settings": settings.duplicate(true),
		"world_seed": world_seed,
		"island_name": island_name,
		"weather_algo_version": weather_algo_version,
	}


func checkpoint() -> Dictionary:
	if not load_error.is_empty():
		return {"ok": false, "reason": load_error}
	if store == null:
		return {"ok": false, "reason": "volatile_world"}
	var saved: Dictionary = store.save_world(_build_save_payload())
	if bool(saved.get("ok", false)):
		last_saved_unix = int(Time.get_unix_time_from_system())
	return saved


func _sync_active_reading_to_journal() -> void:
	for ck in activities.keys():
		var act_rec: Dictionary = activities[ck]
		if String(act_rec.get("kind", "")) != "reading" or not bool(act_rec.get("book_opened", false)):
			continue
		var item_id := String(act_rec.get("item_id", ""))
		var cur_prog := float(act_rec.get("current_progress", 0.0))
		if not item_id.is_empty():
			var it: Dictionary = item_ledger.get_item(item_id)
			if not it.is_empty():
				cur_prog = float((it.get("state", {}) as Dictionary).get("reading_progress", cur_prog))
				act_rec["current_progress"] = snappedf(cur_prog, 0.0001)
		record_activity_event({
			"event_kind": "reading_progress",
			"activity_id": String(act_rec.get("activity_id", "")),
			"char_id": String(act_rec.get("char_id", String(ck))),
			"item_id": item_id,
			"item_title": String(act_rec.get("item_title", "书籍")),
			"scene_path": String(act_rec.get("scene_path", "")),
			"seat_uid": String(act_rec.get("seat_uid", "")),
			"book_opened": true,
			"start_progress": float(act_rec.get("start_progress", 0.0)),
			"end_progress": cur_prog,
			"elapsed_s": float(act_rec.get("session_elapsed_s", 0.0)),
			"source": String(act_rec.get("source", "autonomous")),
			"outcome": "in_progress",
			"timestamp_unix": int(act_rec.get("last_tick_unix", int(Time.get_unix_time_from_system()))),
		}, solar_hour)


func record_activity_event(ev: Dictionary, hour: float = -1.0) -> Dictionary:
	var use_hr := solar_hour if realtime_clock_enabled else (hour if (hour >= 0.0 and is_finite(hour)) else solar_hour)
	var ev_copy := ev.duplicate(true)
	if not ev_copy.has("day_serial") and world_clock != null:
		ev_copy["day_serial"] = maxi(1, int(world_clock.day_serial))
	return journal_ledger.record_activity_event(ev_copy, use_hr)


func record_journal_fact(fact: Dictionary) -> Dictionary:
	var f_copy := fact.duplicate(true)
	if realtime_clock_enabled or not f_copy.has("solar_hour"):
		f_copy["solar_hour"] = solar_hour
	if not f_copy.has("day_serial") and world_clock != null:
		f_copy["day_serial"] = maxi(1, int(world_clock.day_serial))
	return journal_ledger.record_fact(f_copy)


func commit_journal_fact(loader: ValleySceneLoader, hour: float, fact: Dictionary) -> Dictionary:
	return _run_transaction(loader, hour, func() -> Dictionary:
		var f_copy := fact.duplicate(true)
		var eff_hour: float = solar_hour if realtime_clock_enabled else (hour if is_finite(hour) else solar_hour)
		f_copy["solar_hour"] = eff_hour
		var entry: Dictionary = journal_ledger.record_fact(f_copy)
		if entry.is_empty():
			return {"ok": false, "reason": "invalid_fact"}
		return {"ok": true, "entry": entry}
	)


func _finish_saved_reading_activity(
	cid_key: String,
	act_rec: Dictionary,
	catalog: ValleyCatalog,
	source_tag: String,
	now_unix: int
) -> Dictionary:
	var cid := String(act_rec.get("char_id", cid_key))
	var item_id := String(act_rec.get("item_id", ""))
	var sc_path := String(act_rec.get("scene_path", ""))
	var return_target: Dictionary = act_rec.get("return_target", {}) if act_rec.get("return_target", null) is Dictionary else {}
	var dest_kind := "backpack"
	if not sc_path.is_empty() and scenes.has(sc_path) and scenes[sc_path] is Dictionary:
		var place_res: Dictionary = item_ledger.place_item_on_saved_scene_surface(
			scenes[sc_path], sc_path, catalog, cid, item_id, return_target
		)
		if bool(place_res.get("ok", false)):
			dest_kind = String(place_res.get("destination", "world_surface"))
	else:
		var stow_res: Dictionary = item_ledger.stow_held_item(null, cid, item_id)
		if bool(stow_res.get("ok", false)):
			dest_kind = "backpack"
	var final_item: Dictionary = item_ledger.get_item(item_id)
	var end_prog := float((final_item.get("state", {}) as Dictionary).get("reading_progress", act_rec.get("current_progress", 0.0)))
	var summary := {
		"event_kind": "reading_finished",
		"activity_id": String(act_rec.get("activity_id", "")),
		"char_id": cid,
		"item_id": item_id,
		"item_title": String(act_rec.get("item_title", final_item.get("title", "书籍"))),
		"scene_path": sc_path,
		"book_opened": bool(act_rec.get("book_opened", true)),
		"start_progress": snappedf(float(act_rec.get("start_progress", 0.0)), 0.0001),
		"end_progress": snappedf(end_prog, 0.0001),
		"elapsed_s": snappedf(float(act_rec.get("session_elapsed_s", 0.0)), 0.1),
		"source": source_tag,
		"outcome": "completed",
		"returned_to": dest_kind,
		"timestamp_unix": now_unix,
	}
	activities.erase(cid_key)
	record_activity_event(summary, solar_hour)
	return summary


func tick_offscene_activities(
	active_scene_path: String,
	delta_s: float,
	catalog: ValleyCatalog = null,
	now_unix: int = -1
) -> Array[Dictionary]:
	## 游戏运行中、镜头切到别的场景时的简化推进（与关机补算严格分离）。
	var events: Array[Dictionary] = []
	if delta_s <= 0.0 or activities.is_empty():
		return events
	var ts := now_unix if now_unix > 0 else int(Time.get_unix_time_from_system())
	var keys := activities.keys()
	for ck in keys:
		var cid_key := String(ck)
		if not activities.has(cid_key):
			continue
		var act_rec: Dictionary = activities[cid_key]
		if String(act_rec.get("kind", "")) != "reading":
			continue
		var act_scene := String(act_rec.get("scene_path", ""))
		if act_scene == active_scene_path or act_scene.is_empty():
			continue
		var cid := String(act_rec.get("char_id", cid_key))
		var item_id := String(act_rec.get("item_id", ""))
		var phase := String(act_rec.get("phase", ""))

		if phase == "fetching_book":
			# 尚未拿起书：仅检查书是否还在原地，不凭空隔空开读
			var chk: Dictionary = item_ledger.is_book_accessible_for(item_id, cid, act_scene)
			if not bool(chk.get("ok", false)):
				activities.erase(cid_key)
			continue

		if phase == "putting_away":
			events.append(_finish_saved_reading_activity(cid_key, act_rec, catalog, "background_sim", ts))
			continue

		var held: Dictionary = item_ledger.get_held_item_for(cid)
		if held.is_empty() or String(held.get("item_id", "")) != item_id:
			activities.erase(cid_key)
			continue

		if phase == "seeking_seat":
			act_rec["phase"] = "reading"
			if not bool(act_rec.get("book_opened", false)):
				act_rec["book_opened"] = true
				var cur_p := float((held.get("state", {}) as Dictionary).get("reading_progress", 0.0))
				act_rec["start_progress"] = snappedf(cur_p, 0.0001)
				act_rec["current_progress"] = snappedf(cur_p, 0.0001)

		var target_dur := maxf(4.0, float(act_rec.get("target_duration_s", 16.0)))
		var elapsed := float(act_rec.get("session_elapsed_s", 0.0)) + delta_s
		var adv_res: Dictionary = item_ledger.advance_reading_progress(item_id, delta_s * READING_PROGRESS_PER_SEC, cid)
		var new_prog := float(act_rec.get("current_progress", 0.0))
		if bool(adv_res.get("ok", false)):
			new_prog = float(((adv_res["item"] as Dictionary).get("state", {}) as Dictionary).get("reading_progress", new_prog))
		act_rec["session_elapsed_s"] = snappedf(elapsed, 0.01)
		act_rec["current_progress"] = snappedf(new_prog, 0.0001)
		act_rec["background_progressed"] = true
		act_rec["last_tick_unix"] = ts

		if elapsed >= target_dur or new_prog >= 0.9999:
			events.append(_finish_saved_reading_activity(cid_key, act_rec, catalog, "background_sim", ts))
		elif bool(act_rec.get("book_opened", false)):
			record_activity_event({
				"event_kind": "reading_progress",
				"activity_id": String(act_rec.get("activity_id", "")),
				"char_id": cid,
				"item_id": item_id,
				"item_title": String(act_rec.get("item_title", "书籍")),
				"scene_path": act_scene,
				"seat_uid": String(act_rec.get("seat_uid", "")),
				"book_opened": true,
				"start_progress": float(act_rec.get("start_progress", 0.0)),
				"end_progress": new_prog,
				"elapsed_s": elapsed,
				"source": "background_sim",
				"outcome": "in_progress",
				"timestamp_unix": ts,
			}, solar_hour)
	return events


func apply_offline_catchup(now_unix: int, catalog: ValleyCatalog = null) -> Array[Dictionary]:
	## 关机重开后的温和上限补算（遵循总纲第八节与第六节防系统时钟回拨规则），与切镜头推进完全分离。
	var events: Array[Dictionary] = []
	if last_saved_unix <= 0 or now_unix <= last_saved_unix:
		return events
	var elapsed_sec := now_unix - last_saved_unix
	if elapsed_sec < OFFLINE_MIN_ELAPSED_SEC:
		return events
	last_saved_unix = now_unix
	if activities.is_empty():
		return events
	var keys := activities.keys()
	for ck in keys:
		var cid_key := String(ck)
		if not activities.has(cid_key):
			continue
		var act_rec: Dictionary = activities[cid_key]
		if String(act_rec.get("kind", "")) != "reading":
			continue
		var cid := String(act_rec.get("char_id", cid_key))
		var item_id := String(act_rec.get("item_id", ""))
		var phase := String(act_rec.get("phase", ""))
		if phase == "fetching_book" or not bool(act_rec.get("book_opened", false)):
			# 关机前尚未翻开书：取消该次未开始尝试，不虚构未发生的阅读
			activities.erase(cid_key)
			continue
		if phase == "putting_away":
			events.append(_finish_saved_reading_activity(cid_key, act_rec, catalog, "offline_catchup", now_unix))
			continue
		var held: Dictionary = item_ledger.get_held_item_for(cid)
		if held.is_empty() or String(held.get("item_id", "")) != item_id:
			activities.erase(cid_key)
			continue
		var target_dur := maxf(4.0, float(act_rec.get("target_duration_s", 16.0)))
		var cur_elapsed := float(act_rec.get("session_elapsed_s", 0.0))
		var rem_s := maxf(0.0, target_dur - cur_elapsed)
		var sim_s := minf(rem_s, minf(float(elapsed_sec) * OFFLINE_READING_RATIO, OFFLINE_MAX_READING_SEC))
		if sim_s > 0.01:
			var adv: Dictionary = item_ledger.advance_reading_progress(item_id, sim_s * READING_PROGRESS_PER_SEC, cid)
			var new_p := float(act_rec.get("current_progress", 0.0))
			if bool(adv.get("ok", false)):
				new_p = float(((adv["item"] as Dictionary).get("state", {}) as Dictionary).get("reading_progress", new_p))
			act_rec["session_elapsed_s"] = snappedf(cur_elapsed + sim_s, 0.01)
			act_rec["current_progress"] = snappedf(new_p, 0.0001)
			act_rec["offline_progressed"] = true
			act_rec["last_tick_unix"] = now_unix
			if float(act_rec["session_elapsed_s"]) >= target_dur - 0.01 or new_p >= 0.9999:
				events.append(_finish_saved_reading_activity(cid_key, act_rec, catalog, "offline_catchup", now_unix))
	if not events.is_empty():
		last_offline_catchup.append_array(events)
	return events


func _snapshot(loader: ValleySceneLoader = null) -> Dictionary:
	world_clock.set_hemisphere(String(settings.get("hemisphere", "north")))
	_sync_registered_modules_to_gameplay()
	var live_cap_states: Dictionary = {}
	if loader != null:
		for rec in loader.spawned_records:
			var r_data: Dictionary = rec.get("data", {})
			var r_uid: String = String(r_data.get("inst_uid", ""))
			if not r_uid.is_empty() and rec.has("capabilities") and rec["capabilities"] != null:
				live_cap_states[r_uid] = (rec["capabilities"].state as Dictionary).duplicate(true)
	var offline_copy: Array = []
	for ev in last_offline_catchup:
		offline_copy.append(ev.duplicate(true))
	return {
		"world_mode": world_mode,
		"world_epoch": world_epoch,
		"active_scene": active_scene,
		"solar_hour": solar_hour,
		"realtime_clock_enabled": realtime_clock_enabled,
		"scenes": scenes.duplicate(true),
		"residents": residents.duplicate(true),
		"settlements": settlements.duplicate(true),
		"character_packs": character_packs.duplicate(true),
		"blueprints": blueprints.duplicate(true),
		"catalog_overrides": catalog_overrides.duplicate(true),
		"items": item_ledger.export_items(),
		"items_bootstrapped": item_ledger.bootstrapped_formal,
		"activities": activities.duplicate(true),
		"journal": journal_ledger.export_entries(),
		"clock": world_clock.export_state(),
		"economy": economy.duplicate(true),
		"garden": garden.duplicate(true),
		"encyclopedia": encyclopedia.duplicate(true),
		"household": household.duplicate(true),
		"gameplay": gameplay.duplicate(true),
		"settings": settings.duplicate(true),
		"world_seed": world_seed,
		"island_name": island_name,
		"weather_algo_version": weather_algo_version,
		"last_offline_catchup": offline_copy,
		"last_saved_unix": last_saved_unix,
		"live_cap_states": live_cap_states,
	}


func _restore(snap: Dictionary, loader: ValleySceneLoader = null) -> void:
	world_mode = String(snap["world_mode"])
	world_epoch = int(snap["world_epoch"])
	active_scene = String(snap["active_scene"])
	solar_hour = float(snap["solar_hour"])
	realtime_clock_enabled = bool(snap["realtime_clock_enabled"])
	scenes = (snap["scenes"] as Dictionary).duplicate(true)
	residents = (snap["residents"] as Dictionary).duplicate(true)
	settlements = (snap["settlements"] as Dictionary).duplicate(true)
	character_packs = (snap["character_packs"] as Dictionary).duplicate(true)
	blueprints = (snap["blueprints"] as Dictionary).duplicate(true)
	catalog_overrides = (snap["catalog_overrides"] as Dictionary).duplicate(true)
	item_ledger.import_items((snap["items"] as Dictionary), bool(snap["items_bootstrapped"]))
	activities = (snap["activities"] as Dictionary).duplicate(true)
	journal_ledger.import_entries(snap["journal"] as Array)
	settings = (snap["settings"] as Dictionary).duplicate(true)
	world_clock.import_state(snap["clock"] as Dictionary)
	world_clock.set_hemisphere(String(settings.get("hemisphere", "north")))
	economy = (snap["economy"] as Dictionary).duplicate(true)
	garden = (snap["garden"] as Dictionary).duplicate(true)
	encyclopedia = (snap["encyclopedia"] as Dictionary).duplicate(true)
	household = (snap["household"] as Dictionary).duplicate(true)
	gameplay = (snap["gameplay"] as Dictionary).duplicate(true)
	_import_gameplay_to_registered_modules()
	world_seed = int(snap["world_seed"])
	island_name = String(snap["island_name"])
	weather_algo_version = int(snap["weather_algo_version"])
	last_saved_unix = int(snap["last_saved_unix"])
	last_offline_catchup.clear()
	for ev in (snap["last_offline_catchup"] as Array):
		if ev is Dictionary:
			last_offline_catchup.append((ev as Dictionary).duplicate(true))
	if loader != null:
		if loader.capability_bus != null:
			loader.capability_bus.runtime_catalog_overrides = catalog_overrides.duplicate(true)
		item_ledger.reconcile_live_surface_items(loader)
		item_ledger.reconcile_live_actors(loader)
		var cap_states: Dictionary = snap.get("live_cap_states", {}) as Dictionary
		if not cap_states.is_empty():
			for rec in loader.spawned_records:
				var r_uid: String = String((rec.get("data", {}) as Dictionary).get("inst_uid", ""))
				if cap_states.has(r_uid) and rec.has("capabilities") and rec["capabilities"] != null:
					rec["capabilities"].state = (cap_states[r_uid] as Dictionary).duplicate(true)
			if loader.capability_bus != null:
				loader.capability_bus.sync_all_scene_effectors(loader)
		_invoke_scene_reconciler(loader, "rollback")


func _run_transaction(loader: ValleySceneLoader, hour: float, op: Callable) -> Dictionary:
	if not load_error.is_empty():
		return {"ok": false, "reason": load_error}
	if loader != null and loader.current_scene_path.begins_with("guest://"):
		return {"ok": false, "reason": "guest_world"}
	if not op.is_valid():
		return {"ok": false, "reason": "invalid_op"}
	if _txn_depth > 0:
		_txn_depth += 1
		var nested_raw: Variant = op.call()
		_txn_depth -= 1
		var nested_res: Dictionary = nested_raw if nested_raw is Dictionary else {"ok": bool(nested_raw)}
		nested_res["nested"] = true
		nested_res["durable"] = false
		return nested_res
	var snap: Dictionary = _snapshot(loader)
	_txn_depth = 1
	var raw_res: Variant = op.call()
	_txn_depth = 0
	var res: Dictionary = raw_res if raw_res is Dictionary else {"ok": bool(raw_res)}
	if not bool(res.get("ok", false)):
		_restore(snap, loader)
		res["rolled_back"] = true
		return res
	if store != null:
		if loader != null:
			item_ledger.reconcile_live_surface_items(loader)
			item_ledger.reconcile_live_actors(loader)
			_invoke_scene_reconciler(loader, "commit")
			capture(loader, hour)
		var saved: Dictionary = checkpoint()
		if not bool(saved.get("ok", false)):
			_restore(snap, loader)
			return {"ok": false, "reason": String(saved.get("reason", "save_failed")), "rolled_back": true}
		res["durable"] = true
	else:
		if loader != null:
			_invoke_scene_reconciler(loader, "commit")
		res["durable"] = false
	return res


func commit_gameplay_op(loader: ValleySceneLoader, hour: float, op: Callable) -> Dictionary:
	return _run_transaction(loader, hour, op)


func commit_item_op(loader: ValleySceneLoader, hour: float, op: Callable) -> Dictionary:
	return _run_transaction(loader, hour, op)


func advance_world_clock(now_utc: int, weather_model = null, callbacks: Dictionary = {}) -> Dictionary:
	realtime_clock_enabled = true
	world_clock.set_hemisphere(String(settings.get("hemisphere", "north")))
	var adv: Dictionary = world_clock.advance_to(now_utc)
	var snap: Dictionary = adv.get("snapshot", {}) as Dictionary
	if snap.has("solar_hour") and is_finite(float(snap["solar_hour"])):
		solar_hour = float(snap["solar_hour"])
	var daily_res: Dictionary = {}
	var persisted: bool = false
	var crossed: Array = adv.get("crossed_days", []) as Array
	if not bool(adv.get("rollback_frozen", false)) and not crossed.is_empty():
		var day_meta: Dictionary = {}
		for d_entry in crossed:
			if d_entry is Dictionary:
				day_meta[int(d_entry["day_serial"])] = d_entry
		var cb_merged: Dictionary = callbacks.duplicate()
		if not cb_merged.has("day_meta"):
			cb_merged["day_meta"] = day_meta
		var first_s: int = int((crossed.front() as Dictionary)["day_serial"])
		var last_s: int = int((crossed.back() as Dictionary)["day_serial"])
		var wm = weather_model if weather_model != null else WeatherModel.new()
		daily_res = DailyCycle.new().process_day_range(self, first_s, last_s, wm, cb_merged)
		var condensed: Array = daily_res.get("condensed_summary", []) as Array
		for s_entry in condensed:
			if not (s_entry is Dictionary):
				continue
			var sd: Dictionary = s_entry
			var d_ser: int = int(sd.get("day_serial", last_s))
			var summary_str: String = String(sd.get("summary_zh", "")).strip_edges()
			if not summary_str.is_empty():
				last_offline_catchup.append(sd.duplicate(true))
				journal_ledger.record_fact({
					"kind": "daily_summary",
					"char_id": "island",
					"summary": summary_str,
					"source": "offline_catchup",
					"outcome": "completed",
					"day_serial": d_ser,
					"solar_hour": 5.0,
					"timestamp_unix": now_utc,
					"scene_path": active_scene,
					"merge_key": "daily_cycle_d%d" % d_ser,
					"detail": {
						"civil_day_key": int(sd.get("civil_day_key", 0)),
						"season": String(sd.get("season", "")),
						"weather_id": String(sd.get("weather_id", "")),
						"rained": bool(sd.get("rained", false)),
						"phenomenon": String(sd.get("phenomenon", "")),
					},
				})
		if store != null and load_error.is_empty():
			var cp_res: Dictionary = checkpoint()
			persisted = bool(cp_res.get("ok", false))
	return {"clock": adv, "daily_cycle": daily_res, "persisted": persisted}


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
		if previous.has("original_path"):
			if previous.result.scene_path != path:
				return {"ok": false, "reason": "request_id_conflict"}
			fingerprint = JSON.stringify([previous.original_path, uid, action, args], "", true, true).sha256_text()
		if previous.fingerprint != fingerprint:
			return {"ok": false, "reason": "request_id_conflict"}
		var replay: Dictionary = previous.result.duplicate(true)
		replay["replayed"] = true
		return replay
	if not load_error.is_empty():
		return {"ok": false, "reason": load_error}
	var bus = loader.capability_bus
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
	while settlements.size() > 512:
		settlements.erase(settlements.keys()[0])
	return result
