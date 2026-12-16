extends RefCounted
## Live scene snapshots are independent of the editor's in-memory undo history.
## A template may cast the same character in several standalone demos. An
## explicit portal transfer gives that character a single world location.

const ItemLedger = preload("res://scripts/valley_item_ledger.gd")
const JournalLedger = preload("res://scripts/valley_journal_ledger.gd")
const WorldClock = preload("res://scripts/valley_world_clock.gd")
const WeatherModel = preload("res://scripts/valley_weather_model.gd")
const DailyCycle = preload("res://scripts/valley_daily_cycle.gd")
const DEFAULT_ISLAND_NAME: String = "晴风小岛"
const DEFAULT_WORLD_SEED: int = 20260401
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
var settings: Dictionary = default_settings()
var world_seed: int = DEFAULT_WORLD_SEED
var island_name: String = DEFAULT_ISLAND_NAME
var last_saved_unix: int = 0
var last_offline_catchup: Array[Dictionary] = []
var active_scene := ""
var world_mode := "formal"
var solar_hour := 10.5
var store
var load_error := ""
var recovered := false
var slot := ""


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
	for opt_k in ["economy", "garden", "encyclopedia", "household", "settings"]:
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
	if world.has("settings") and world["settings"] is Dictionary:
		var loaded_settings: Dictionary = world["settings"]
		for sk in loaded_settings.keys():
			settings[sk] = loaded_settings[sk]
		if not (String(settings.get("hemisphere", "north")) in ["north", "south"]):
			settings["hemisphere"] = "north"
	world_clock = WorldClock.new()
	if world.has("clock") and world["clock"] is Dictionary:
		world_clock.import_state(world["clock"] as Dictionary)
	else:
		world_clock.set_hemisphere(String(settings.get("hemisphere", "north")))
	economy = (world["economy"] as Dictionary).duplicate(true) if (world.has("economy") and world["economy"] is Dictionary) else {}
	garden = (world["garden"] as Dictionary).duplicate(true) if (world.has("garden") and world["garden"] is Dictionary) else {}
	encyclopedia = (world["encyclopedia"] as Dictionary).duplicate(true) if (world.has("encyclopedia") and world["encyclopedia"] is Dictionary) else {}
	household = (world["household"] as Dictionary).duplicate(true) if (world.has("household") and world["household"] is Dictionary) else {}
	world_seed = int(world["world_seed"]) if world.has("world_seed") else _derive_default_seed(name)
	var loaded_name: String = String(world.get("island_name", "")).strip_edges()
	island_name = loaded_name if not loaded_name.is_empty() else DEFAULT_ISLAND_NAME
	last_saved_unix = int(result.get("saved_at_unix", 0))
	last_offline_catchup.clear()
	solar_hour = world.solar_hour
	recovered = bool(result.get("recovered", false))
	var base_epoch: int = maxi(1, int(world.get("world_epoch", 1)))
	world_epoch = base_epoch + 1 if recovered else base_epoch
	if not world.has("interior_version"):
		_split_shared_interiors()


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
	if is_finite(hour):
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
		"persistent": store != null and load_error.is_empty(),
		"load_error": load_error, "recovered": recovered, "resident_locations": locations,
		"settlement_count": settlements.size(), "item_count": item_ledger.items.size(),
		"journal_count": journal_ledger.entries.size()}


func checkpoint() -> Dictionary:
	if not load_error.is_empty():
		return {"ok": false, "reason": load_error}
	if store == null:
		return {"ok": false, "reason": "volatile_world"}
	var saved: Dictionary = store.save_world({"interior_version": 1, "world_mode": world_mode,
		"world_epoch": world_epoch, "active_scene": active_scene,
		"solar_hour": solar_hour, "scenes": scenes, "residents": residents, "settlements": settlements,
		"character_packs": character_packs, "blueprints": blueprints, "catalog_overrides": catalog_overrides,
		"items": item_ledger.export_items(), "items_bootstrapped": item_ledger.bootstrapped_formal,
		"activities": activities.duplicate(true), "journal": journal_ledger.export_entries(),
		"clock": world_clock.export_state(), "economy": economy.duplicate(true),
		"garden": garden.duplicate(true), "encyclopedia": encyclopedia.duplicate(true),
		"household": household.duplicate(true), "settings": settings.duplicate(true),
		"world_seed": world_seed, "island_name": island_name})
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
	var use_hr := hour if (hour >= 0.0 and is_finite(hour)) else solar_hour
	return journal_ledger.record_activity_event(ev, use_hr)


func record_journal_fact(fact: Dictionary) -> Dictionary:
	var f_copy := fact.duplicate(true)
	if not f_copy.has("solar_hour"):
		f_copy["solar_hour"] = solar_hour
	return journal_ledger.record_fact(f_copy)


func commit_journal_fact(loader: ValleySceneLoader, hour: float, fact: Dictionary) -> Dictionary:
	if not load_error.is_empty():
		return {"ok": false, "reason": load_error}
	if loader != null and loader.current_scene_path.begins_with("guest://"):
		return {"ok": false, "reason": "guest_world"}
	var before_journal: Array = journal_ledger.export_entries()
	var before_scenes: Dictionary = scenes.duplicate(true) if store != null else {}
	var f_copy := fact.duplicate(true)
	f_copy["solar_hour"] = hour if is_finite(hour) else solar_hour
	var entry: Dictionary = journal_ledger.record_fact(f_copy)
	if entry.is_empty():
		return {"ok": false, "reason": "invalid_fact"}
	if store != null:
		if loader != null:
			capture(loader, hour)
		var saved: Dictionary = checkpoint()
		if not bool(saved.get("ok", false)):
			journal_ledger.import_entries(before_journal)
			scenes = before_scenes
			return {"ok": false, "reason": String(saved.get("reason", "save_failed"))}
		return {"ok": true, "durable": true, "entry": entry}
	return {"ok": true, "durable": false, "entry": entry}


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


func commit_gameplay_op(loader: ValleySceneLoader, hour: float, op: Callable) -> Dictionary:
	if not load_error.is_empty():
		return {"ok": false, "reason": load_error}
	if loader != null and loader.current_scene_path.begins_with("guest://"):
		return {"ok": false, "reason": "guest_world"}
	if not op.is_valid():
		return {"ok": false, "reason": "invalid_op"}
	var before_items: Dictionary = item_ledger.export_items()
	var before_boot: bool = item_ledger.bootstrapped_formal
	var before_journal: Array = journal_ledger.export_entries()
	var before_economy: Dictionary = economy.duplicate(true)
	var before_garden: Dictionary = garden.duplicate(true)
	var before_encyclopedia: Dictionary = encyclopedia.duplicate(true)
	var before_household: Dictionary = household.duplicate(true)
	var before_clock: Dictionary = world_clock.export_state()
	var before_settings: Dictionary = settings.duplicate(true)
	var before_activities: Dictionary = activities.duplicate(true)
	var before_scenes: Dictionary = scenes.duplicate(true)
	var before_residents: Dictionary = residents.duplicate(true)
	var before_solar_hour: float = solar_hour
	var raw_res: Variant = op.call()
	var res: Dictionary = raw_res if raw_res is Dictionary else {"ok": bool(raw_res)}
	if not bool(res.get("ok", false)):
		item_ledger.import_items(before_items, before_boot)
		journal_ledger.import_entries(before_journal)
		economy = before_economy
		garden = before_garden
		encyclopedia = before_encyclopedia
		household = before_household
		world_clock.import_state(before_clock)
		settings = before_settings
		activities = before_activities
		scenes = before_scenes
		residents = before_residents
		solar_hour = before_solar_hour
		if loader != null:
			item_ledger.reconcile_live_surface_items(loader)
			item_ledger.reconcile_live_actors(loader)
		return res
	if store != null:
		if loader != null:
			capture(loader, hour)
		var saved: Dictionary = checkpoint()
		if not bool(saved.get("ok", false)):
			item_ledger.import_items(before_items, before_boot)
			journal_ledger.import_entries(before_journal)
			economy = before_economy
			garden = before_garden
			encyclopedia = before_encyclopedia
			household = before_household
			world_clock.import_state(before_clock)
			settings = before_settings
			activities = before_activities
			scenes = before_scenes
			residents = before_residents
			solar_hour = before_solar_hour
			if loader != null:
				item_ledger.reconcile_live_surface_items(loader)
				item_ledger.reconcile_live_actors(loader)
			return {"ok": false, "reason": String(saved.get("reason", "save_failed")), "rolled_back": true}
		res["durable"] = true
	else:
		res["durable"] = false
	return res


func advance_world_clock(now_utc: int, weather_model = null, callbacks: Dictionary = {}) -> Dictionary:
	var adv: Dictionary = world_clock.advance_to(now_utc)
	var snap: Dictionary = adv.get("snapshot", {}) as Dictionary
	if snap.has("solar_hour") and is_finite(float(snap["solar_hour"])):
		solar_hour = float(snap["solar_hour"])
	var daily_res: Dictionary = {}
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
	return {"clock": adv, "daily_cycle": daily_res}


func commit_item_op(loader: ValleySceneLoader, hour: float, op: Callable) -> Dictionary:
	if not load_error.is_empty():
		return {"ok": false, "reason": load_error}
	if loader != null and loader.current_scene_path.begins_with("guest://"):
		return {"ok": false, "reason": "guest_world"}
	var before_items: Dictionary = item_ledger.export_items()
	var before_boot: bool = item_ledger.bootstrapped_formal
	var before_scenes: Dictionary = scenes.duplicate(true) if store != null else {}
	var res: Dictionary = op.call()
	if not bool(res.get("ok", false)):
		return res
	if store != null:
		capture(loader, hour)
		var saved: Dictionary = checkpoint()
		if not bool(saved.get("ok", false)):
			item_ledger.import_items(before_items, before_boot)
			scenes = before_scenes
			item_ledger.reconcile_live_surface_items(loader)
			item_ledger.reconcile_live_actors(loader)
			return {"ok": false, "reason": String(saved.get("reason", "save_failed"))}
		res["durable"] = true
	else:
		res["durable"] = false
	return res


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
