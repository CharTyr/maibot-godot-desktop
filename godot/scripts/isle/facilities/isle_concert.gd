extends RefCounted
class_name IsleConcert
## Saturday Evening Plaza Acoustic Concert (`musician_xian` · 弦音) & Home Vinyl Jukebox Engine.
## - Unlocks automatically once island reaches 3★ (`debut_pending = true`).
## - Debut celebration plays anytime on `cur_dk == hw_dk`; thereafter every Saturday 05:00-23:59 on plaza,
##   and live song requests open 18:00-23:59 (suppressed whenever `cur_dk < hw_dk`).
## - Monotonic `last_record_week_id` guarantees strictly 1 free live vinyl aircheck per calendar week
##   (pocket-full safe with automatic mailbox fallback).
## - First completed concert atomically unlocks `island_eval.island_designer_unlocked = true`
##   and `onboarding.unlock_app("designer")` for M7 terraforming!

const IsleClockScript = preload("res://scripts/isle/world/isle_clock.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleMailboxScript = preload("res://scripts/isle/meta/isle_mailbox.gd")
const IsleRngScript = preload("res://scripts/isle/core/isle_rng.gd")

static func _midi_seq_script() -> Script:
	return load("res://scripts/valley_midi_sequencer.gd") as Script

const VALID_ARRANGEMENT_MODES: Array[String] = [
	"chamber_original",
	"rainy_music_box",
	"campfire_guitar",
	"toy_noteblock",
]

const VALID_MOODS: Array[String] = ["breezy", "cozy", "wistful", "adventure", "random"]
const VALID_SONG_IDS: Array[String] = [
	"song_01", "song_02", "song_03", "song_04", "song_05", "song_06",
	"song_07", "song_08", "song_09", "song_10", "song_11", "song_12",
]

# Persisted state
var unlocked: bool = false
var debut_pending: bool = false
var debut_played: bool = false
var debut_day_key: int = -1
var last_record_week_id: int = -1
var last_song_id: String = ""
var total_concerts_attended: int = 0
var collected_songs: Dictionary = {} # song_id -> true
var jukebox_tracks: Array[String] = [] # registered song_ids playable on indoor record players
var active_indoor_song_id: String = ""
var active_arrangement_mode: String = "chamber_original"
# CRITICAL ANTI-CORRUPTION FENCE: Strictly RUNTIME-ONLY Desktop custom MIDI path (`user://music/*.mid`).
# NEVER persisted in to_dict()/from_dict() and NEVER written into active_indoor_song_id!
var active_custom_midi_path: String = ""
var _import_errors: Array[String] = []


func reset_fresh() -> void:
	unlocked = false
	debut_pending = false
	debut_played = false
	debut_day_key = -1
	last_record_week_id = -1
	last_song_id = ""
	total_concerts_attended = 0
	collected_songs.clear()
	jukebox_tracks.clear()
	active_indoor_song_id = ""
	active_arrangement_mode = "chamber_original"
	active_custom_midi_path = ""
	_import_errors.clear()


func unlock_from_3star() -> bool:
	if unlocked:
		return false
	unlocked = true
	if not debut_played:
		debut_pending = true
	return true


func on_day_rollover(_cur_dk: int) -> Dictionary:
	return {"ok": true, "unlocked": unlocked, "debut_pending": debut_pending}


func is_xian_on_plaza(cur_dk: int, hw_dk: int, hour: int, clock_rolled_back: bool = false, performing_now: bool = false) -> bool:
	if not unlocked or cur_dk < hw_dk or clock_rolled_back:
		return false
	if performing_now:
		return true
	if debut_pending and not debut_played:
		return true
	if debut_played and debut_day_key == cur_dk and cur_dk >= hw_dk:
		return true
	var wd := IsleClockScript.get_game_day_weekday(cur_dk)
	return wd == 6 and hour >= 5 and hour <= 23


func is_concert_window_open(cur_dk: int, hw_dk: int, hour: int, clock_rolled_back: bool = false) -> bool:
	if not unlocked or cur_dk < hw_dk or clock_rolled_back:
		return false
	if debut_pending and not debut_played:
		return true
	if debut_played and debut_day_key == cur_dk and cur_dk >= hw_dk:
		return true
	var wd := IsleClockScript.get_game_day_weekday(cur_dk)
	return wd == 6 and hour >= 18 and hour <= 23


func prepare_concert_request(
	mode: String,
	arg: String,
	cur_dk: int,
	hw_dk: int,
	hour: int,
	world_seed: int,
	db: IsleContentDBScript,
	clock_rolled_back: bool = false
) -> Dictionary:
	## Pure validation + deterministic song resolution BEFORE playback starts (zero premature settlement!).
	if not unlocked:
		return {"ok": false, "reason": "concert_locked"}
	if cur_dk < hw_dk or clock_rolled_back:
		return {"ok": false, "reason": "clock_rolled_back"}
	if not is_concert_window_open(cur_dk, hw_dk, hour, clock_rolled_back):
		return {"ok": false, "reason": "concert_not_open"}
	var eff_mode := "debut" if (debut_pending and not debut_played) else mode
	return resolve_song_request(eff_mode, arg, db, world_seed, cur_dk)


func resolve_song_request(mode: String, arg: String, db: IsleContentDBScript, world_seed: int, cur_dk: int) -> Dictionary:
	if db == null:
		return {"ok": false, "reason": "missing_db"}
	var all_songs: Array = db.get_all_songs()
	if all_songs.is_empty():
		return {"ok": false, "reason": "no_songs"}

	if mode == "debut":
		var s0 := db.get_song_def("song_01")
		if s0.is_empty():
			s0 = all_songs[0] as Dictionary
		return {"ok": true, "song": s0, "song_id": String(s0.get("id", "song_01"))}

	if mode == "title":
		var clean := arg.strip_edges()
		for sv in all_songs:
			var sd := sv as Dictionary
			if String(sd.get("id", "")) == clean or String(sd.get("title", "")) == clean:
				return {"ok": true, "song": sd, "song_id": String(sd.get("id", ""))}
		return {"ok": false, "reason": "unknown_song"}

	# Mood or random selection (deterministically prefers uncollected songs!)
	var mood_k := arg.strip_edges().to_lower()
	if not VALID_MOODS.has(mood_k):
		mood_k = "random"
	var pool: Array[Dictionary] = []
	for sv2 in all_songs:
		var sd2 := sv2 as Dictionary
		if mood_k == "random" or String(sd2.get("mood", "")) == mood_k:
			pool.append(sd2)
	if pool.is_empty():
		for sv3 in all_songs:
			pool.append(sv3 as Dictionary)
	var uncollected: Array[Dictionary] = []
	for sd_u in pool:
		if not collected_songs.has(String(sd_u.get("id", ""))):
			uncollected.append(sd_u)
	var pick_from := uncollected if not uncollected.is_empty() else pool
	var rng := IsleRngScript.for_stream(world_seed, "xian_mood_%s_%d" % [mood_k, total_concerts_attended], cur_dk)
	var chosen := pick_from[rng.randi_range(0, pick_from.size() - 1)]
	return {"ok": true, "song": chosen, "song_id": String(chosen.get("id", "song_01"))}


func perform_concert_request(
	mode: String,
	arg: String,
	cur_dk: int,
	hw_dk: int,
	hour: int,
	world_seed: int,
	db: IsleContentDBScript,
	pockets: IslePocketsScript,
	mailbox: IsleMailboxScript,
	island_eval: Variant = null,
	onboarding: Variant = null,
	nook_miles: Variant = null,
	clock_rolled_back: bool = false,
	allow_finish_in_progress: bool = false
) -> Dictionary:
	if not unlocked:
		return {"ok": false, "reason": "concert_locked"}
	if cur_dk < hw_dk or clock_rolled_back:
		return {"ok": false, "reason": "clock_rolled_back"}
	if not allow_finish_in_progress and not is_concert_window_open(cur_dk, hw_dk, hour, clock_rolled_back):
		return {"ok": false, "reason": "concert_not_open"}

	var eff_mode := "debut" if (debut_pending and not debut_played) else mode
	var resolved := resolve_song_request(eff_mode, arg, db, world_seed, cur_dk)
	if not bool(resolved.get("ok", false)):
		return resolved

	var song_id := String(resolved["song_id"])
	var song_def := resolved["song"] as Dictionary
	var record_id := "music_%s" % song_id
	var cur_wid := IsleClockScript.get_week_id_for_day_key(cur_dk)
	var eligible_for_record := (cur_dk >= hw_dk) and (not clock_rolled_back) and (cur_wid > last_record_week_id)
	var record_granted := false
	var delivered_to := ""

	if eligible_for_record:
		if pockets != null and pockets.can_add(record_id, 1):
			var ar := pockets.add_item(record_id, 1)
			if bool(ar.get("ok", false)):
				record_granted = true
				delivered_to = "pockets"
		if not record_granted and mailbox != null:
			mailbox.deliver_letter(
				"弦音",
				"今夜演出的黑胶唱片",
				"把今晚海风里的吉他声刻进了「%s」这张唱片，带回家慢慢听吧。" % String(song_def.get("title", song_id)),
				cur_dk,
				{"item_id": record_id, "qty": 1}
			)
			record_granted = true
			delivered_to = "mailbox"
		if not record_granted:
			return {"ok": false, "reason": "delivery_unavailable"}
		last_record_week_id = cur_wid
		collected_songs[song_id] = true

	var unlocked_designer_now := false
	if not debut_played:
		debut_played = true
		debut_pending = false
		debut_day_key = cur_dk
		if island_eval != null:
			island_eval.set("island_designer_unlocked", true)
			unlocked_designer_now = true
		if onboarding != null and onboarding.has_method("unlock_app"):
			onboarding.call("unlock_app", "designer")

	last_song_id = song_id
	total_concerts_attended += 1
	if nook_miles != null and nook_miles.has_method("record_stat"):
		nook_miles.call("record_stat", "concerts_attended", 1)

	return {
		"ok": true,
		"song_id": song_id,
		"title": String(song_def.get("title", song_id)),
		"record_id": record_id,
		"record_granted": record_granted,
		"delivered_to": delivered_to,
		"debut_completed": unlocked_designer_now,
		"island_designer_unlocked": unlocked_designer_now or (island_eval != null and bool(island_eval.get("island_designer_unlocked"))),
	}


func register_record_from_pocket(slot_idx: int, pockets: IslePocketsScript, db: IsleContentDBScript) -> Dictionary:
	if pockets == null or db == null:
		return {"ok": false, "reason": "missing_dep"}
	var sd := pockets.get_slot(slot_idx)
	if sd.is_empty():
		return {"ok": false, "reason": "empty_slot"}
	var iid := String(sd.get("id", ""))
	if not iid.begins_with("music_song_"):
		return {"ok": false, "reason": "not_music_record"}
	var song_id := iid.trim_prefix("music_")
	if db.get_song_def(song_id).is_empty():
		return {"ok": false, "reason": "unknown_song"}
	if jukebox_tracks.has(song_id):
		return {"ok": false, "reason": "already_registered"}
	var rm := pockets.remove_slot(slot_idx, 1)
	if not bool(rm.get("ok", false)):
		return rm
	jukebox_tracks.append(song_id)
	jukebox_tracks.sort()
	collected_songs[song_id] = true
	if active_indoor_song_id.is_empty():
		active_indoor_song_id = song_id
	return {"ok": true, "song_id": song_id, "jukebox_count": jukebox_tracks.size()}


func set_active_indoor_song(song_id: String) -> Dictionary:
	if song_id.is_empty():
		active_indoor_song_id = ""
		active_custom_midi_path = ""
		return {"ok": true, "song_id": ""}
	if not _is_valid_song_id(song_id):
		return {"ok": false, "reason": "invalid_song_id"}
	if not jukebox_tracks.has(song_id):
		return {"ok": false, "reason": "track_not_registered"}
	active_indoor_song_id = song_id
	active_custom_midi_path = ""
	return {"ok": true, "song_id": song_id}


func set_active_arrangement_mode(mode: String) -> Dictionary:
	if not VALID_ARRANGEMENT_MODES.has(mode):
		return {"ok": false, "reason": "unknown_arrangement_mode", "mode": mode}
	active_arrangement_mode = mode
	return {
		"ok": true,
		"mode": active_arrangement_mode,
		"label": String(_midi_seq_script().get_arrangement_mode_label(active_arrangement_mode)),
	}


func cycle_active_arrangement_mode(step: int = 1) -> Dictionary:
	var next_m: String = String(_midi_seq_script().next_arrangement_mode(active_arrangement_mode, step))
	return set_active_arrangement_mode(next_m)


func list_user_custom_midis() -> Array[Dictionary]:
	return _midi_seq_script().list_user_custom_midis() as Array[Dictionary]


func set_active_custom_midi(path_or_name: String) -> Dictionary:
	## Sets strictly runtime-only custom Desktop MIDI path without ever writing to active_indoor_song_id.
	var clean := path_or_name.strip_edges()
	if clean.is_empty():
		active_custom_midi_path = ""
		return {"ok": true, "path": ""}
	var parsed: Dictionary = _midi_seq_script().load_user_custom_midi(clean)
	if not bool(parsed.get("ok", false)):
		return parsed
	active_custom_midi_path = String(parsed.get("path", ""))
	return {
		"ok": true,
		"path": active_custom_midi_path,
		"title": String(parsed.get("title", "")),
		"note_count": int(parsed.get("note_count", 0)),
		"byte_size": int(parsed.get("byte_size", 0)),
		"root_hz": float(parsed.get("root_hz", 261.63)),
	}


func clear_active_custom_midi() -> void:
	active_custom_midi_path = ""


static func _is_valid_song_id(sid: String, db: IsleContentDBScript = null) -> bool:
	if db != null and not db.songs_by_id.is_empty():
		return db.songs_by_id.has(sid)
	return VALID_SONG_IDS.has(sid)


func validate_state(db: IsleContentDBScript = null) -> Array[String]:
	var errs: Array[String] = _import_errors.duplicate()
	if total_concerts_attended < 0:
		errs.append("negative_concerts")
	if debut_played and debut_pending:
		errs.append("debut_both_played_and_pending")
	if not unlocked:
		if debut_pending or debut_played or total_concerts_attended > 0 or debut_day_key >= 0 or last_record_week_id >= 0 or not last_song_id.is_empty():
			errs.append("locked_concert_has_progress")
	if debut_played and debut_day_key < 0:
		errs.append("debut_played_missing_day_key")
	if not debut_played and (debut_day_key >= 0 or total_concerts_attended > 0):
		errs.append("concert_progress_without_debut")
	if not last_song_id.is_empty() and not _is_valid_song_id(last_song_id, db):
		errs.append("unknown_last_song_%s" % last_song_id)
	for ck in collected_songs.keys():
		if not _is_valid_song_id(String(ck), db):
			errs.append("unknown_collected_song_%s" % String(ck))
	var seen_jt: Dictionary = {}
	for jt in jukebox_tracks:
		if not _is_valid_song_id(jt, db):
			errs.append("unknown_jukebox_track_%s" % jt)
		elif seen_jt.has(jt):
			errs.append("duplicate_jukebox_track_%s" % jt)
		seen_jt[jt] = true
	if not active_indoor_song_id.is_empty():
		if not _is_valid_song_id(active_indoor_song_id, db):
			errs.append("unknown_active_indoor_song_%s" % active_indoor_song_id)
		elif not jukebox_tracks.has(active_indoor_song_id):
			errs.append("dangling_active_indoor_song")
	if not VALID_ARRANGEMENT_MODES.has(active_arrangement_mode):
		errs.append("unknown_active_arrangement_mode_%s" % active_arrangement_mode)
	return errs


func to_dict() -> Dictionary:
	return {
		"unlocked": unlocked,
		"debut_pending": debut_pending,
		"debut_played": debut_played,
		"debut_day_key": debut_day_key,
		"last_record_week_id": last_record_week_id,
		"last_song_id": last_song_id,
		"total_concerts_attended": total_concerts_attended,
		"collected_songs": collected_songs.duplicate(true),
		"jukebox_tracks": jukebox_tracks.duplicate(),
		"active_indoor_song_id": active_indoor_song_id,
		"active_arrangement_mode": active_arrangement_mode,
	}


func _read_strict_int(d: Dictionary, key: String, default_val: int) -> int:
	if not d.has(key):
		return default_val
	var raw: Variant = d[key]
	if raw is int:
		return int(raw)
	if raw is float:
		var fv := float(raw)
		if is_nan(fv) or is_inf(fv) or absf(fv) > 9007199254740991.0 or fv != floor(fv):
			_import_errors.append("non_integer_%s" % key)
			return default_val
		return int(fv)
	_import_errors.append("invalid_type_%s" % key)
	return default_val


func from_dict(d: Dictionary) -> void:
	reset_fresh()
	if d.is_empty():
		return
	unlocked = bool(d.get("unlocked", false))
	debut_played = bool(d.get("debut_played", false))
	debut_pending = bool(d.get("debut_pending", false))
	debut_day_key = _read_strict_int(d, "debut_day_key", -1)
	last_record_week_id = _read_strict_int(d, "last_record_week_id", -1)
	last_song_id = String(d.get("last_song_id", ""))
	total_concerts_attended = _read_strict_int(d, "total_concerts_attended", 0)
	if d.has("collected_songs"):
		var cs_v: Variant = d.get("collected_songs")
		if cs_v is Dictionary:
			for k in (cs_v as Dictionary).keys():
				var ks := String(k)
				var val: Variant = (cs_v as Dictionary)[k]
				if not (val is bool) or not bool(val):
					_import_errors.append("invalid_collected_song_flag_%s" % ks)
				else:
					collected_songs[ks] = true
		else:
			_import_errors.append("invalid_collected_songs_type")
	if d.has("jukebox_tracks"):
		var jt_v: Variant = d.get("jukebox_tracks")
		if jt_v is Array:
			for sv in (jt_v as Array):
				jukebox_tracks.append(String(sv))
		else:
			_import_errors.append("invalid_jukebox_tracks_type")
	active_indoor_song_id = String(d.get("active_indoor_song_id", ""))
	if d.has("active_arrangement_mode"):
		var raw_am: Variant = d.get("active_arrangement_mode")
		if raw_am is String:
			var am_s := String(raw_am)
			active_arrangement_mode = am_s if not am_s.is_empty() else "chamber_original"
		else:
			_import_errors.append("invalid_active_arrangement_mode_type")
	# active_custom_midi_path is intentionally runtime-only and stays "" after load.
