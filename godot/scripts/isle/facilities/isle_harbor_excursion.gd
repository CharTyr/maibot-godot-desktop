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
const IsleSeasonalEventsScript = preload("res://scripts/isle/facilities/isle_seasonal_events.gd")

const HARBOR_WEATHER_SEED: int = 20261225
const HARBOR_UTC_PLUS_8_SEC: int = 28800
const HARBOR_HEMISPHERE: String = "north"
const HARBOR_PASS_ITEM_ID: String = "harbor_pass"
const HARBOR_PASS_MILES_COST: int = 1500

# Deterministic Harbor NYE Fireworks sky bounding volume directly above "潮音咖啡馆" & "港务钟楼":
#   world_x in [ORIGIN_X + 107.0, ORIGIN_X + 123.0] = [-5.0 .. +11.0]
#   world_z in [ORIGIN_Z + 102.4, ORIGIN_Z + 105.2] = [+6.4 .. +9.2]
#   world_y = tier_y(1) + h_above_ground, h in [7.6 .. 9.0] m
#   quad_size in [4.8 .. 5.2] m (crisp visible spark crown radius ~1.8..2.0 m, 100% unclipped in 1320x828 & 800x500!)
const HARBOR_FW_X_MIN: float = IsleTileMapScript.ORIGIN_X + 107.0
const HARBOR_FW_X_MAX: float = IsleTileMapScript.ORIGIN_X + 123.0
const HARBOR_FW_Z_MIN: float = IsleTileMapScript.ORIGIN_Z + 102.4
const HARBOR_FW_Z_MAX: float = IsleTileMapScript.ORIGIN_Z + 105.2
const HARBOR_FW_H_MIN: float = 7.6
const HARBOR_FW_H_MAX: float = 9.0
const HARBOR_FW_QUAD_SIZE_MIN: float = 4.8
const HARBOR_FW_QUAD_SIZE_MAX: float = 5.2

# Pure-runtime excursion state (NEVER persisted to isle.json!)
var is_active: bool = false
var harbor_map: IsleTileMapScript = null
var harbor_nav: IsleTileNavScript = null
var harbor_info: Dictionary = {}
var deferred_rollover_pending: bool = false
var last_return_write_fence_ok: bool = false
var server_time_offset_sec: int = 0 # Calibration offset for Phase 2 room handshake
var server_time_offset_precise_sec: float = 0.0
var sim_utc_override: int = -1 # Deterministic test hook (>= 0 overrides OS wall clock)
var debug_harbor_utc_override_sec: float = -1.0 # Precise float UTC override for NYE rehearsal & E2E tests
var _debug_override_auto_advance: bool = false
var departed_utc_sec: int = 0
var session_catches: Array[Dictionary] = [] # [{fish_id, name, cm}]
var session_acquaintances: Dictionary = {} # fp_id -> {fp_id, name, home, is_lake, chatted}
var session_group_photos: Array[Dictionary] = [] # [{is_nye, event_tag, caption, peer_count, remote_peers, photo_file, ...}]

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
	session_group_photos.clear()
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


func set_debug_harbor_utc_override(unix_utc_sec: float, auto_advance: bool = false) -> void:
	## Precise sub-second Harbor UTC clock override (isolated strictly to Harbor; NEVER mutates home IsleClock!).
	debug_harbor_utc_override_sec = unix_utc_sec
	sim_utc_override = int(floor(unix_utc_sec))
	_debug_override_auto_advance = auto_advance


func advance_debug_harbor_utc(delta_sec: float) -> void:
	if debug_harbor_utc_override_sec >= 0.0:
		debug_harbor_utc_override_sec += delta_sec
		sim_utc_override = int(floor(debug_harbor_utc_override_sec))


func tick_debug_clock(delta_sec: float) -> void:
	if _debug_override_auto_advance and debug_harbor_utc_override_sec >= 0.0 and delta_sec > 0.0:
		debug_harbor_utc_override_sec += delta_sec
		sim_utc_override = int(floor(debug_harbor_utc_override_sec))


func clear_debug_harbor_utc_override() -> void:
	debug_harbor_utc_override_sec = -1.0
	sim_utc_override = -1
	_debug_override_auto_advance = false


func calibrate_server_utc_ms(server_utc_ms: int) -> void:
	if server_utc_ms <= 0 or debug_harbor_utc_override_sec >= 0.0 or sim_utc_override >= 0:
		return
	var offset_f := float(server_utc_ms) * 0.001 - Time.get_unix_time_from_system()
	server_time_offset_precise_sec = offset_f
	server_time_offset_sec = int(round(offset_f))


func get_harbor_utc_unix_precise() -> float:
	if debug_harbor_utc_override_sec >= 0.0:
		return debug_harbor_utc_override_sec
	if sim_utc_override >= 0:
		return float(sim_utc_override + server_time_offset_sec)
	var off := server_time_offset_precise_sec if absf(server_time_offset_precise_sec) > 0.0001 else float(server_time_offset_sec)
	return Time.get_unix_time_from_system() + off


func get_harbor_local_unix_precise() -> float:
	return get_harbor_utc_unix_precise() + float(HARBOR_UTC_PLUS_8_SEC)


func get_harbor_utc_sec() -> int:
	if debug_harbor_utc_override_sec >= 0.0:
		return int(floor(debug_harbor_utc_override_sec))
	if sim_utc_override >= 0:
		return sim_utc_override + server_time_offset_sec
	return int(Time.get_unix_time_from_system()) + server_time_offset_sec


func get_harbor_local_sec() -> int:
	## Unified UTC+8 real-time Harbor wall/calibrated timestamp (independent of home IsleClock offset!).
	return get_harbor_utc_sec() + HARBOR_UTC_PLUS_8_SEC


func evaluate_harbor_nye_event() -> Dictionary:
	## Pure Harbor UTC+8 NYE evaluator (12-31 05:00:00 .. 01-01 00:59:59 UTC+8), ZERO home-save mutation!
	var local_f := get_harbor_local_unix_precise()
	var local_s := int(floor(local_f))
	var ev := IsleSeasonalEventsScript.evaluate_event_for_local_sec(local_s, HARBOR_HEMISPHERE, false, null)
	var is_nye := (String(ev.get("id", "")) == "nye_countdown")
	var phase := String(ev.get("phase", "none")) if is_nye else "none"
	var celeb_year := int(ev.get("celebration_year", int(ev.get("year", 2026)) + 1))
	var dk := int(ev.get("day_key", 0))
	var midnight_local_s := (dk + 1) * 86400
	var since_mid_s := local_f - float(midnight_local_s)
	return {
		"is_nye": is_nye,
		"phase": phase, # "none" | "countdown" | "celebration"
		"celebration_year": celeb_year,
		"countdown_text": String(ev.get("countdown_text", "00:00:00")),
		"sec_to_midnight": int(ev.get("sec_to_midnight", 0)),
		"midnight_local_sec": midnight_local_s,
		"since_midnight_s": since_mid_s,
		"local_sec": local_s,
		"local_sec_precise": local_f,
	}


static func _det_hash_unit(seed_val: int, salt: int) -> float:
	var h: int = (seed_val ^ (salt * 0x45D9F3B)) & 0x7FFFFFFF
	h = ((h >> 16) ^ h) * 0x45D9F3B & 0x7FFFFFFF
	h = ((h >> 16) ^ h) & 0x7FFFFFFF
	return float(h % 100000) / 100000.0


static func build_harbor_nye_firework_bursts(since_midnight_s: float, celebration_year: int) -> Array[Dictionary]:
	## Pure zero-traffic deterministic Harbor NYE fireworks strictly above "潮音咖啡馆" & "港务钟楼"
	## (world_x in [-5.0..+11.0], world_z in [+6.4..+9.2], h_above_ground in [7.6..9.0] m, quad_size in [4.8..5.2] m).
	## At 00:00:00.0 (since_midnight_s == 0.0), immediately yields 4 lush staggered bursts (progress in 0.35..0.46)
	## guaranteeing a vivid, crisp, 100%-unclipped sky in both 1320x828 & 800x500 midnight auto-shutter frames!
	var out: Array[Dictionary] = []
	if since_midnight_s < 0.0 or since_midnight_s >= 3600.0:
		return out
	var base_y := IsleTileMapScript.tier_y(1)

	# 1. Instant Midnight Opening Salvo (active during 0.0 .. ~2.0s after 00:00:00.0)
	if since_midnight_s <= 2.2:
		const SALVO := [
			{"id": "salvo_0", "ox": 107.8, "h": 7.9, "oz": 104.2, "p0": 0.44, "col": 0, "qs": 5.0},
			{"id": "salvo_1", "ox": 112.4, "h": 8.7, "oz": 103.2, "p0": 0.38, "col": 1, "qs": 4.8},
			{"id": "salvo_2", "ox": 116.8, "h": 8.2, "oz": 103.8, "p0": 0.46, "col": 2, "qs": 5.0},
			{"id": "salvo_3", "ox": 122.4, "h": 8.5, "oz": 103.4, "p0": 0.35, "col": 3, "qs": 4.8},
		]
		for sv in SALVO:
			var prog := float(sv["p0"]) + since_midnight_s * 0.34
			if prog >= 0.04 and prog < 0.98:
				out.append({
					"uid": "hfw_%d_%s" % [celebration_year, String(sv["id"])],
					"slot_idx": 0,
					"mode": 0,
					"progress": prog,
					"quad_size": float(sv["qs"]),
					"pos": Vector3(
						IsleTileMapScript.ORIGIN_X + float(sv["ox"]),
						base_y + float(sv["h"]),
						IsleTileMapScript.ORIGIN_Z + float(sv["oz"])
					),
					"color_idx": int(sv["col"]),
				})

	# 2. Continuous Deterministic Wave across 00:00:00 .. 00:59:59 UTC+8 (anchored to HARBOR_WEATHER_SEED = 20261225)
	var cadence := 0.95
	var life := 2.35
	var k_max := int(floor(since_midnight_s / cadence))
	var k_min := maxi(0, int(floor((since_midnight_s - life) / cadence)))
	var seed_base := HARBOR_WEATHER_SEED ^ (celebration_year * 1315423911)
	for k in range(k_min, k_max + 1):
		var spawn_t := float(k) * cadence + 0.65
		var age := since_midnight_s - spawn_t
		if age < 0.0 or age >= life:
			continue
		var prog := clampf(0.14 + (age / life) * 0.84, 0.05, 0.99)
		var ux := _det_hash_unit(seed_base, k * 17 + 3)
		var uh := _det_hash_unit(seed_base, k * 31 + 7)
		var uz := _det_hash_unit(seed_base, k * 47 + 13)
		var wx := lerpf(HARBOR_FW_X_MIN, HARBOR_FW_X_MAX, ux)
		var h_cur := lerpf(HARBOR_FW_H_MIN, HARBOR_FW_H_MAX, uh)
		var wy := base_y + h_cur
		var wz := lerpf(HARBOR_FW_Z_MIN, HARBOR_FW_Z_MAX, uz)
		# Higher bursts use crisp 4.8m crowns; lower bursts bloom up to 5.2m — 100% inside top margin!
		var qsz := snappedf(lerpf(HARBOR_FW_QUAD_SIZE_MAX, HARBOR_FW_QUAD_SIZE_MIN, uh), 0.1)
		out.append({
			"uid": "hfw_%d_%d" % [celebration_year, k],
			"slot_idx": 0,
			"mode": 0,
			"progress": prog,
			"quad_size": qsz,
			"pos": Vector3(wx, wy, wz),
			"color_idx": posmod(k + celebration_year, 4),
		})
	return out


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
	session_group_photos.clear()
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


func record_harbor_group_photo(photo_info: Dictionary) -> Dictionary:
	if not is_active:
		return {}
	var raw_peers: Array = photo_info.get("remote_peers", []) as Array if (photo_info.get("remote_peers") is Array) else []
	var peers_clean: Array[Dictionary] = []
	for pv in raw_peers:
		if pv is Dictionary:
			var pd := pv as Dictionary
			var fp := String(pd.get("fp_id", "")).strip_edges().to_lower()
			var short_fp := String(pd.get("fp_short", fp.substr(3, 8) if fp.begins_with("hb_") else fp.substr(0, 8))).strip_edges().to_lower()
			var nm := String(pd.get("name", "旅人")).strip_edges()
			if nm.is_empty():
				nm = "旅人"
			peers_clean.append({
				"fp_id": fp,
				"fp_short": short_fp,
				"name": nm,
				"home": String(pd.get("home", "")).strip_edges(),
			})
	var ev_tag := String(photo_info.get("event_tag", "")).strip_edges()
	var is_nye := (ev_tag == "nye_harbor_group_photo")
	if not is_nye:
		is_nye = bool(evaluate_harbor_nye_event().get("is_nye", false))
	var cap_s := String(photo_info.get("caption", "")).strip_edges()
	if cap_s.is_empty():
		if is_nye:
			cap_s = ("跨年夜在海港与 %d 人合影" % peers_clean.size()) if not peers_clean.is_empty() else "跨年夜在海港留影"
		elif not peers_clean.is_empty():
			cap_s = "在海港与 %d 人合影" % peers_clean.size()
		else:
			cap_s = "在海港留影"
	var rec := {
		"is_nye": is_nye,
		"event_tag": ev_tag if not ev_tag.is_empty() else ("nye_harbor_group_photo" if is_nye else "harbor_group_photo"),
		"caption": cap_s,
		"peer_count": peers_clean.size(),
		"remote_peers": peers_clean,
		"photo_file": String(photo_info.get("photo_file", "")),
		"local_date": String(photo_info.get("local_date", "")),
		"local_hm": String(photo_info.get("local_hm", "")),
	}
	session_group_photos.append(rec)
	while session_group_photos.size() > 16:
		session_group_photos.pop_front()
	return rec


static func format_group_photo_fact_text(rec: Dictionary) -> String:
	var is_nye := bool(rec.get("is_nye", false))
	var peers: Array = rec.get("remote_peers", []) as Array if (rec.get("remote_peers") is Array) else []
	var n := peers.size()
	var head := ""
	if is_nye:
		head = ("跨年夜在海港与 %d 人合影" % n) if n >= 1 else "跨年夜在海港留影"
	else:
		head = ("在海港与 %d 人合影" % n) if n >= 1 else "在海港留影"
	if n <= 0:
		return head
	var tags: Array[String] = []
	var lim := mini(6, n)
	for i in range(lim):
		var pd := peers[i] as Dictionary
		var nm := String(pd.get("name", "旅人"))
		var sfp := String(pd.get("fp_short", ""))
		tags.append("%s#%s" % [nm, sfp] if not sfp.is_empty() else nm)
	var tail := ("等 %d 人" % n) if n > lim else ""
	return "%s（同伴：%s%s）" % [head, "、".join(tags), tail]


func get_recent_group_photo_fact_lines(limit: int = 3) -> Array[String]:
	var out: Array[String] = []
	for i in range(session_group_photos.size() - 1, -1, -1):
		out.append(format_group_photo_fact_text(session_group_photos[i]))
		if out.size() >= limit:
			break
	return out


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

	var best_photo: Dictionary = {}
	for gp_rec in session_group_photos:
		if best_photo.is_empty():
			best_photo = gp_rec
			continue
		var cur_nye := bool(gp_rec.get("is_nye", false))
		var best_nye := bool(best_photo.get("is_nye", false))
		if (cur_nye and not best_nye) or (cur_nye == best_nye and int(gp_rec.get("peer_count", 0)) >= int(best_photo.get("peer_count", 0))):
			best_photo = gp_rec
	var photo_clause := format_group_photo_fact_text(best_photo) if not best_photo.is_empty() else ""

	var summary := "去海港逛了一圈平安返航"
	if catch_n == 1:
		var one_nm := species_names[0] if not species_names.is_empty() else "一条鱼"
		summary = "去了海港吹风垂钓，带回了%s" % one_nm
		if not acq_clause.is_empty():
			summary += "，还" + acq_clause
		if not photo_clause.is_empty():
			summary += "，" + photo_clause
	elif catch_n > 1:
		var preview: Array[String] = []
		for i in range(mini(2, species_names.size())):
			preview.append(species_names[i])
		var tail := "等" if species_names.size() > 2 else ""
		var list_s := "、".join(preview) + tail
		summary = "去了海港吹风垂钓，带回了 %d 条鱼（%s）" % [catch_n, list_s]
		if not acq_clause.is_empty():
			summary += "，还" + acq_clause
		if not photo_clause.is_empty():
			summary += "，" + photo_clause
	elif not photo_clause.is_empty():
		summary = photo_clause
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
	if not session_group_photos.is_empty():
		details["group_photos"] = session_group_photos.duplicate(true)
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
			"session_group_photos": session_group_photos.duplicate(true),
		}
	return {
		"active": true,
		"fast": false,
		"harbor_map": harbor_map.export_state(),
		"session_catches": session_catches.duplicate(true),
		"session_group_photos": session_group_photos.duplicate(true),
	}


func import_harbor_ephemeral(snap: Dictionary) -> void:
	if not bool(snap.get("active", false)) or not is_active or harbor_map == null:
		return
	if snap.get("session_catches") is Array:
		session_catches.clear()
		for cv in (snap["session_catches"] as Array):
			if cv is Dictionary:
				session_catches.append((cv as Dictionary).duplicate(true))
	if snap.get("session_group_photos") is Array:
		session_group_photos.clear()
		for gpv in (snap["session_group_photos"] as Array):
			if gpv is Dictionary:
				session_group_photos.append((gpv as Dictionary).duplicate(true))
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
