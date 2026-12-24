extends RefCounted
class_name IsleHarborExcursion
## Public Harbor ("海港") Solo Excursion Runtime Controller (Phase 1).
## Modeled strictly on Opus Invariant #1 (zero new persistent IsleSession module; IsleSave v8 intact!):
##   - Hero (`clover`) departs SOLO (starter_uchi stays home on main island!)
##   - Manual player UI interaction ONLY (external Agents, MaiBot Companion & IsleHeroLife NEVER depart!)
##   - Permanent free unlimited trips once `harbor_pass` is redeemed (0 nook_miles_ticket consumed!)
##   - Sets `main_tile_map.write_fence = true` + captures checksum & snapshot on departure, verifying/restoring on return
##   - Defers main-island 05:00 day rollover cleanly until return home
##   - Drives Harbor's unified UTC+8 real-time clock, sun/sky, lunar phase, 44714s semidiurnal tide & intraday weather
##     using deterministic seed 20261225 WITHOUT mutating the player's main-island IsleClock offset!
##   - Pure runtime (never saved as active excursion) -> closing/crashing safely reboots at home island with pockets intact!

const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleTileNavScript = preload("res://scripts/isle/world/isle_tile_nav.gd")
const IsleHarborGenScript = preload("res://scripts/isle/world/isle_harbor_gen.gd")
const IsleMysteryTourScript = preload("res://scripts/isle/facilities/isle_mystery_tour.gd")
const IsleClockScript = preload("res://scripts/isle/world/isle_clock.gd")
const IsleWeatherScript = preload("res://scripts/isle/world/isle_weather.gd")

const HARBOR_WEATHER_SEED: int = 20261225
const HARBOR_UTC_PLUS_8_SEC: int = 28800
const HARBOR_HEMISPHERE: String = "north"
const HARBOR_PASS_ITEM_ID: String = "harbor_pass"
const HARBOR_PASS_MILES_COST: int = 1500

# Pure-runtime excursion state (NEVER persisted to isle.json!)
var is_active: bool = false
var harbor_map: IsleTileMapScript = null
var harbor_nav: IsleTileNavScript = null
var harbor_info: Dictionary = {}
var deferred_rollover_pending: bool = false
var last_return_write_fence_ok: bool = false
var server_time_offset_sec: int = 0 # Calibration offset for Phase 2 room handshake
var sim_utc_override: int = -1 # Deterministic test hook (>= 0 overrides OS wall clock)
var departed_utc_sec: int = 0
var session_catches: Array[Dictionary] = [] # [{fish_id, name, cm}]
var session_acquaintances: Dictionary = {} # fp_id -> {fp_id, name, home, is_lake, chatted}

var _main_tile_map: IsleTileMapScript = null
var _departure_checksum: String = ""
var _departure_snapshot: Dictionary = {}
var _base_terrain_rev: int = -1


func reset_runtime() -> void:
	if _main_tile_map != null:
		_main_tile_map.write_fence = false
	is_active = false
	harbor_map = null
	harbor_nav = null
	harbor_info = {}
	deferred_rollover_pending = false
	last_return_write_fence_ok = false
	departed_utc_sec = 0
	session_catches.clear()
	session_acquaintances.clear()
	_main_tile_map = null
	_departure_checksum = ""
	_departure_snapshot = {}
	_base_terrain_rev = -1


static func is_harbor_pass_unlocked(nook_stop: Variant, pockets: Variant = null, home: Variant = null) -> bool:
	if nook_stop != null and nook_stop.has_method("has_harbor_pass"):
		return bool(nook_stop.call("has_harbor_pass", pockets, home))
	if nook_stop != null:
		var ro_v: Variant = nook_stop.get("redeemed_once")
		if ro_v is Array and (ro_v as Array).has(HARBOR_PASS_ITEM_ID):
			return true
	if pockets != null and pockets.has_method("count_item") and int(pockets.call("count_item", HARBOR_PASS_ITEM_ID)) > 0:
		return true
	return false


func get_harbor_utc_sec() -> int:
	if sim_utc_override >= 0:
		return sim_utc_override + server_time_offset_sec
	return int(Time.get_unix_time_from_system()) + server_time_offset_sec


func get_harbor_local_sec() -> int:
	## Unified UTC+8 real-time Harbor wall/calibrated timestamp (independent of home IsleClock offset!).
	return get_harbor_utc_sec() + HARBOR_UTC_PLUS_8_SEC


func get_harbor_datetime() -> Dictionary:
	return Time.get_datetime_dict_from_unix_time(get_harbor_local_sec())


func get_harbor_hour_float() -> float:
	var dt := get_harbor_datetime()
	return float(dt.get("hour", 10)) + float(dt.get("minute", 0)) / 60.0 + float(dt.get("second", 0)) / 3600.0


func get_harbor_time_hm_string() -> String:
	var dt := get_harbor_datetime()
	return "%02d:%02d" % [int(dt.get("hour", 10)), int(dt.get("minute", 0))]


func get_harbor_day_key() -> int:
	return IsleClockScript.day_key_for_local_sec(get_harbor_local_sec())


func get_harbor_season_id() -> String:
	return IsleClockScript.get_season_for_day_key(get_harbor_day_key(), HARBOR_HEMISPHERE)


func get_harbor_time_band() -> String:
	var h := get_harbor_hour_float()
	if h >= 5.0 and h < 7.5:
		return "dawn"
	if h >= 7.5 and h < 17.0:
		return "day"
	if h >= 17.0 and h < 19.5:
		return "dusk"
	return "night"


func sample_harbor_weather() -> Dictionary:
	## Deterministic pure-function Harbor weather, 29.53-day moon & 44714s semidiurnal ocean tide
	## anchored to UTC+8 timestamp + HARBOR_WEATHER_SEED (20261225), never mutating home IsleClock!
	var s := IsleWeatherScript.sample_at(HARBOR_WEATHER_SEED, get_harbor_local_sec(), HARBOR_HEMISPHERE, false)
	s["harbor_weather_seed"] = HARBOR_WEATHER_SEED
	s["harbor_tz_offset_sec"] = HARBOR_UTC_PLUS_8_SEC
	return s


func get_display_clock_snapshot() -> Dictionary:
	var dt := get_harbor_datetime()
	return {
		"datetime": dt,
		"hm": get_harbor_time_hm_string(),
		"season_id": get_harbor_season_id(),
		"time_band": get_harbor_time_band(),
		"day_key": get_harbor_day_key(),
		"local_sec": get_harbor_local_sec(),
		"is_harbor": true,
	}


func depart(
	main_tile_map: IsleTileMapScript,
	db: Variant,
	nook_stop: Variant,
	pockets: Variant = null,
	home: Variant = null,
	manual_player_ui: bool = false
) -> Dictionary:
	## Strict Agency Guard: ONLY manual player UI interaction can trigger Harbor departure!
	if not manual_player_ui:
		return {"ok": false, "reason": "manual_player_ui_only"}
	if is_active:
		return {"ok": false, "reason": "already_at_harbor"}
	if main_tile_map == null:
		return {"ok": false, "reason": "missing_main_tile_map"}
	if not is_harbor_pass_unlocked(nook_stop, pockets, home):
		return {"ok": false, "reason": "harbor_pass_required"}

	_main_tile_map = main_tile_map
	_departure_snapshot = IsleMysteryTourScript._capture_main_snapshot(main_tile_map)
	_departure_checksum = IsleMysteryTourScript._fast_tile_map_digest(main_tile_map)
	main_tile_map.write_fence = true
	deferred_rollover_pending = false
	last_return_write_fence_ok = false
	session_catches.clear()
	session_acquaintances.clear()
	departed_utc_sec = get_harbor_utc_sec()

	harbor_info = IsleHarborGenScript.generate_harbor_map(db)
	harbor_map = harbor_info["tile_map"] as IsleTileMapScript
	_base_terrain_rev = harbor_map.terrain_revision
	harbor_nav = IsleTileNavScript.new()
	harbor_nav.setup(harbor_map)
	is_active = true
	return {
		"ok": true,
		"archetype_id": "harbor_bay",
		"island_name": String(harbor_info.get("name", IsleHarborGenScript.HARBOR_DISPLAY_NAME)),
		"spawn_cell": harbor_info.get("spawn_cell", IsleHarborGenScript.SPAWN_CELL),
		"attendant_cell": harbor_info.get("attendant_cell", IsleHarborGenScript.ATTENDANT_CELL),
		"departure_checksum": _departure_checksum,
		"ticket_consumed": 0,
		"solo_hero": true,
	}


func record_harbor_catch(fish_id: String, fish_name: String, cm_val: float = 0.0) -> void:
	if not is_active or fish_id.strip_edges().is_empty():
		return
	session_catches.append({
		"fish_id": fish_id.strip_edges(),
		"name": fish_name.strip_edges() if not fish_name.strip_edges().is_empty() else fish_id.strip_edges(),
		"cm": snappedf(maxf(0.0, cm_val), 0.1),
	})


func record_harbor_acquaintance(fp_id: String, peer_name: String, peer_home: String = "", is_lake: bool = false, chatted: bool = false) -> void:
	if not is_active:
		return
	var clean_fp := fp_id.strip_edges().to_lower()
	if clean_fp.is_empty():
		return
	var clean_nm := peer_name.strip_edges()
	if clean_nm.is_empty():
		clean_nm = "旅人"
	var clean_hm := peer_home.strip_edges()
	var prev: Dictionary = session_acquaintances.get(clean_fp, {}) as Dictionary
	var had_chat := bool(prev.get("chatted", false))
	session_acquaintances[clean_fp] = {
		"fp_id": clean_fp,
		"name": clean_nm,
		"home": clean_hm if not clean_hm.is_empty() else String(prev.get("home", "")),
		"is_lake": is_lake or bool(prev.get("is_lake", false)),
		"chatted": had_chat or chatted,
	}


func build_return_life_summary() -> Dictionary:
	## Builds ONE concise objective fact summary for IsleDailyLife (never mutates villagers.documents!).
	var catch_n := session_catches.size()
	var species_names: Array[String] = []
	var fish_ids: Array[String] = []
	for c in session_catches:
		var nm := String(c.get("name", "")).strip_edges()
		var fid := String(c.get("fish_id", "")).strip_edges()
		if not fid.is_empty():
			fish_ids.append(fid)
		if not nm.is_empty() and not species_names.has(nm):
			species_names.append(nm)

	var acq_keys: Array[String] = []
	for fk in session_acquaintances.keys():
		acq_keys.append(String(fk))
	acq_keys.sort()
	var acq_list: Array[Dictionary] = []
	var chatted_names: Array[String] = []
	var met_names: Array[String] = []
	for fk in acq_keys:
		var rec := (session_acquaintances[fk] as Dictionary).duplicate(true)
		acq_list.append(rec)
		var anm := String(rec.get("name", "旅人"))
		if bool(rec.get("chatted", false)) and not chatted_names.has(anm):
			chatted_names.append(anm)
		if not met_names.has(anm):
			met_names.append(anm)

	var acq_clause := ""
	if not chatted_names.is_empty():
		var c_prev: Array[String] = []
		for i in range(mini(2, chatted_names.size())):
			c_prev.append(chatted_names[i])
		var c_tail := "等 %d 位旅人" % chatted_names.size() if chatted_names.size() > 2 else ""
		acq_clause = "和%s%s聊了几句" % ["、".join(c_prev), c_tail]
	elif not met_names.is_empty():
		var m_prev: Array[String] = []
		for i in range(mini(2, met_names.size())):
			m_prev.append(met_names[i])
		var m_tail := "等 %d 位旅人" % met_names.size() if met_names.size() > 2 else ""
		acq_clause = "遇见了%s%s" % ["、".join(m_prev), m_tail]

	var summary := "去海港逛了一圈平安返航"
	if catch_n == 1:
		var one_nm := species_names[0] if not species_names.is_empty() else "一条鱼"
		summary = "去了海港吹风垂钓，带回了%s" % one_nm
		if not acq_clause.is_empty():
			summary += "，还" + acq_clause
	elif catch_n > 1:
		var preview: Array[String] = []
		for i in range(mini(2, species_names.size())):
			preview.append(species_names[i])
		var tail := "等" if species_names.size() > 2 else ""
		var list_s := "、".join(preview) + tail
		summary = "去了海港吹风垂钓，带回了 %d 条鱼（%s）" % [catch_n, list_s]
		if not acq_clause.is_empty():
			summary += "，还" + acq_clause
	elif not acq_clause.is_empty():
		summary = "去了海港漫步，%s后平安返航" % acq_clause

	var details: Dictionary = {
		"place": "harbor",
		"event": "return",
		"fish_count": catch_n,
		"fish_ids": fish_ids,
		"species": species_names,
	}
	if not acq_list.is_empty():
		details["acquaintances"] = acq_list
	return {
		"summary": summary,
		"details": details,
	}


func return_to_main_island() -> Dictionary:
	if not is_active:
		return {"ok": false, "reason": "not_at_harbor"}
	var main_tm := _main_tile_map
	var exp_cs := _departure_checksum
	var snap := _departure_snapshot
	var had_deferred_ro := deferred_rollover_pending
	var summary_pack := build_return_life_summary()
	var catches_copy := session_catches.duplicate(true)

	reset_runtime()
	var intact := true
	if main_tm != null:
		var cur_cs := IsleMysteryTourScript._fast_tile_map_digest(main_tm)
		if cur_cs != exp_cs:
			IsleMysteryTourScript._restore_main_snapshot(main_tm, snap)
			intact = false
	last_return_write_fence_ok = intact
	return {
		"ok": true,
		"main_island_intact": intact,
		"write_fence_ok": intact,
		"checksum": exp_cs,
		"deferred_rollover_pending": had_deferred_ro,
		"session_catches": catches_copy,
		"life_summary": summary_pack,
	}


func export_harbor_ephemeral() -> Dictionary:
	if not is_active or harbor_map == null:
		return {"active": false}
	if harbor_map.terrain_revision == _base_terrain_rev:
		return {
			"active": true,
			"fast": true,
			"terrain_rev": harbor_map.terrain_revision,
			"nav_rev": harbor_nav.built_revision if harbor_nav != null else -1,
			"placements": harbor_map.placements.duplicate(true),
			"session_catches": session_catches.duplicate(true),
		}
	return {
		"active": true,
		"fast": false,
		"harbor_map": harbor_map.export_state(),
		"session_catches": session_catches.duplicate(true),
	}


func import_harbor_ephemeral(snap: Dictionary) -> void:
	if not bool(snap.get("active", false)) or not is_active or harbor_map == null:
		return
	if snap.get("session_catches") is Array:
		session_catches.clear()
		for cv in (snap["session_catches"] as Array):
			if cv is Dictionary:
				session_catches.append((cv as Dictionary).duplicate(true))
	if bool(snap.get("fast", false)) and harbor_map.terrain_revision == int(snap.get("terrain_rev", -1)) and snap.get("placements") is Dictionary:
		var snap_pl := snap["placements"] as Dictionary
		var changed := (harbor_map.placements != snap_pl)
		if changed:
			harbor_map.placements = snap_pl.duplicate(true)
			harbor_map.rebuild_placement_indices()
			harbor_map._mark_all_nav_dirty()
		if harbor_nav != null and (changed or harbor_nav.built_revision != int(snap.get("nav_rev", -1))):
			harbor_nav.setup(harbor_map)
		return
	if snap.get("harbor_map") is Dictionary:
		harbor_map.import_state(snap["harbor_map"] as Dictionary)
		_base_terrain_rev = harbor_map.terrain_revision
		if harbor_nav != null:
			harbor_nav.setup(harbor_map)
