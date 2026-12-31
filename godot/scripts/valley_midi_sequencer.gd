extends Node
class_name ValleyMidiSequencer
## Mai Valley · Nintendo-Style Standard MIDI (.mid) Sequencer, Multi-Zone SWAR Synth
## & Minecraft-Paced Sparse Ambient Background Music Director
##
## Architecture:
##   1. Sequence Layer (SMF .mid Binary Parser): Directly reads Format 0/1 .mid files (~4.3 KB per
##      2.5-min multi-track piece vs. ~3.7 MB MP3 — >840x smaller) with variable tempo maps,
##      running status, Program Change, velocity, stereo pan (CC10), and Sustain Pedal (CC64).
##   2. SoundBank Layer (5-Octave Multi-Zone Procedural SWAR Cache): Generates 5 pure-harmonic
##      octave root zones (C2..C6) per instrument once in memory (< 1.2 MB RAM, zero external .sf2)
##      with exact integer-period LOOP_FORWARD points for sustained bowed strings & woodwinds.
##   3. Ambient music waits for a quiet moment, plays once, then leaves room for natural sound.
##      A rotation covers the whole library. Weather and daylight guide the next track and arrangement.

signal step_16_pulsed(step_idx: int, root_hz: float)
signal note_triggered(channel: int, pitch: int, velocity: int, patch_id: String)
signal playback_finished(song_title: String)
signal ambient_track_started(path: String, mode: String)
signal arrangement_mode_changed(mode: String)

const UI = preload("res://scripts/valley_pocket_ui_theme.gd")

const SAMPLE_RATE: int = 32000
const MAX_VOICES: int = 24
const ZONE_ROOT_MIDIS: Array[int] = [36, 48, 60, 72, 84] # C2, C3, C4, C5, C6
const SOUNDBANK_PATCHES: Array[String] = [
	"felt_piano",
	"spruce_guitar",
	"celesta_box",
	"warm_strings",
	"woodwind_flute",
	"kalimba_noteblock",
	"acoustic_bass",
]
const PARSED_MIDI_CACHE_MAX: int = 32

const BUILTIN_AMBIENT_MIDIS: Array[String] = [
	"res://assets/music/sunlight_through_the_pines.mid",
	"res://assets/music/harbor_morning_breeze.mid",
	"res://assets/music/raindrops_on_the_eaves.mid",
]

const VINYL_RECORDS_DIR: String = "res://assets/music/records"


static func get_vinyl_midi_path(song_id: String) -> String:
	return "%s/%s.mid" % [VINYL_RECORDS_DIR, song_id.strip_edges()]

# Active play time only. Concerts and the record player take priority over the score.
const AMBIENT_INITIAL_MIN_SEC := 90.0
const AMBIENT_INITIAL_MAX_SEC := 180.0
const AMBIENT_COOLDOWN_MIN_SEC := 420.0
const AMBIENT_COOLDOWN_MAX_SEC := 840.0
const AMBIENT_SETTLE_SEC := 6.0
const AMBIENT_EARLY_INTERRUPT_SEC := 45.0
const AMBIENT_OPENING_CONTEXT_BIAS := 0.6
const AMBIENT_AFTER_PERFORMANCE_SEC := 60.0
const AMBIENT_FADE_IN_SEC := 6.0
const AMBIENT_END_FADE_SEC := 4.0
const AMBIENT_FADE_OUT_SEC := 1.6

const ARRANGEMENT_MODES: Array[String] = [
	"chamber_original",
	"rainy_music_box",
	"campfire_guitar",
	"toy_noteblock",
]
const ARRANGEMENT_MODE_LABELS := {
	"chamber_original": "室内乐原声",
	"rainy_music_box": "雨天八音盒",
	"campfire_guitar": "篝火木吉他",
	"toy_noteblock": "木琴音符盒",
}
const USER_CUSTOM_MIDI_DIR: String = "user://music"
const CUSTOM_MIDI_MAX_BYTES: int = 524288 # 512 KB hard ceiling for Desktop custom MIDIs
const CUSTOM_MIDI_MAX_NOTES: int = 20000
const CUSTOM_MIDI_MAX_TRACKS: int = 64

static var _swar_cache: Dictionary = {} # "patch:zone_midi" -> Dictionary
static var _parsed_midi_cache: Dictionary = {} # path -> parsed song Dictionary
static var _parsed_midi_cache_order: Array[String] = []

var arrangement_mode: String = "chamber_original"
var loop_enabled: bool = false
var tempo_scale: float = 1.0
var master_volume_db: float = -5.5

var is_playing: bool = false
var playhead_sec: float = 0.0
var current_root_hz: float = 261.63
var current_step_16: int = -1
var loaded_song: Dictionary = {}

# Sparse Ambient Director state
var ambient_director_enabled: bool = false
var allow_headless_director: bool = false
var ambient_countdown_sec: float = 0.0
var last_ambient_track_path: String = ""

var _played_this_round: Array[String] = []
var _world_id := 0
var _warm_task := -1
var _warm_queue: Array[Array] = []
var _game_host: Node = null
var _rng := RandomNumberGenerator.new()
var _fade_gain_lin: float = 1.0
var _fading_out: bool = false
var _fade_out_rate: float = 0.65

var _event_cursor: int = 0
var _last_step16: int = -1
var _channel_program: PackedInt32Array = PackedInt32Array()
var _channel_volume: PackedFloat32Array = PackedFloat32Array()
var _channel_pan: PackedFloat32Array = PackedFloat32Array()
var _channel_pedal: Array[bool] = []
var _voices: Array[Dictionary] = []
const ToyboxSfx = preload("res://scripts/valley_toybox_sfx.gd")
var _priority_duck_db: float = 0.0
var _music_target_cutoff_hz: float = 7600.0
var _music_current_cutoff_hz: float = 7600.0
var _last_music_occlusion: Dictionary = {}


func _ready() -> void:
	_rng.randomize()
	_init_channel_state()
	ensure_music_bus()
	_ensure_voice_pool()


func setup_ambient_director(game_host: Node, seed_override: int = 0) -> void:
	_game_host = game_host
	if seed_override != 0:
		_rng.seed = seed_override
	else:
		_rng.randomize()
	loop_enabled = false
	ambient_director_enabled = true
	schedule_next_ambient_cooldown(true)
	# Enqueue missing SWAR zones for frame-sliced main-thread warmup (zero Web _ready freeze,
	# zero off-thread Resource creation, and zero main-vs-worker double-bake race).
	var total_zones: int = SOUNDBANK_PATCHES.size() * ZONE_ROOT_MIDIS.size()
	if _warm_task == -1 and _swar_cache.size() < total_zones and (allow_headless_director or DisplayServer.get_name() != "headless"):
		_warm_queue.clear()
		for p in SOUNDBANK_PATCHES:
			for zm in ZONE_ROOT_MIDIS:
				var key := "%s:%d" % [p, zm]
				if not _swar_cache.has(key):
					_warm_queue.append([p, zm])
		if not _warm_queue.is_empty():
			_warm_task = 1


func _tick_soundbank_warmup() -> void:
	if _warm_task == -1:
		return
	var is_web := OS.has_feature("web")
	var start_us := Time.get_ticks_usec()
	var budget_us := 1800 # <= 1.8 ms/frame on desktop; strictly 1 zone/frame on Web
	var baked_this_frame := 0
	while not _warm_queue.is_empty():
		var item: Array = _warm_queue.pop_front()
		var p := String(item[0])
		var zm := int(item[1])
		var key := "%s:%d" % [p, zm]
		if _swar_cache.has(key):
			continue
		_swar_cache[key] = _bake_swar_zone(p, zm)
		baked_this_frame += 1
		if is_web or (Time.get_ticks_usec() - start_us) >= budget_us:
			break
	if _warm_queue.is_empty():
		_warm_task = -1


func _exit_tree() -> void:
	_warm_queue.clear()
	_warm_task = -1


func schedule_next_ambient_cooldown(is_initial: bool = false) -> float:
	if is_initial:
		ambient_countdown_sec = _rng.randf_range(AMBIENT_INITIAL_MIN_SEC, AMBIENT_INITIAL_MAX_SEC)
	else:
		ambient_countdown_sec = _rng.randf_range(AMBIENT_COOLDOWN_MIN_SEC, AMBIENT_COOLDOWN_MAX_SEC)
	return ambient_countdown_sec


func _init_channel_state() -> void:
	_channel_program.resize(16)
	_channel_volume.resize(16)
	_channel_pan.resize(16)
	_channel_pedal.clear()
	for c in range(16):
		_channel_program[c] = 0
		_channel_volume[c] = 0.86
		_channel_pan[c] = 0.0
		_channel_pedal.append(false)


static func ensure_music_bus() -> void:
	UI.ensure_audio_buses()


static func set_music_indoor_muffle(is_outdoor_distant: bool) -> void:
	UI.ensure_audio_buses()
	var idx: int = AudioServer.get_bus_index("Music")
	if idx >= 0:
		for ei in range(AudioServer.get_bus_effect_count(idx)):
			var fx: AudioEffect = AudioServer.get_bus_effect(idx, ei)
			if fx is AudioEffectLowPassFilter:
				(fx as AudioEffectLowPassFilter).cutoff_hz = 2800.0 if is_outdoor_distant else 7600.0
				break


func apply_spatial_music_occlusion(source_pos: Vector3, listener_pos: Vector3, zone_ctx: Dictionary = {}, immediate: bool = false) -> Dictionary:
	## Smoothly drives Music-bus LPF cutoff Hz & priority ducking across doors, windows, walls, and cliffs.
	var occl := ToyboxSfx.compute_sound_occlusion(source_pos, listener_pos, zone_ctx)
	var target_hz := clampf(float(occl["cutoff_hz"]), 520.0, 7600.0)
	_music_target_cutoff_hz = target_hz
	_last_music_occlusion = occl
	ToyboxSfx.apply_bus_occlusion_state(target_hz, float(occl["atten_db"]), ToyboxSfx.PRIORITY_P3_MUSIC, immediate)
	if immediate:
		_music_current_cutoff_hz = target_hz
		UI.ensure_audio_buses()
		var idx: int = AudioServer.get_bus_index("Music")
		if idx >= 0:
			for ei in range(AudioServer.get_bus_effect_count(idx)):
				var fx: AudioEffect = AudioServer.get_bus_effect(idx, ei)
				if fx is AudioEffectLowPassFilter:
					(fx as AudioEffectLowPassFilter).cutoff_hz = _music_current_cutoff_hz
					break
	return occl


func get_last_music_occlusion() -> Dictionary:
	return _last_music_occlusion.duplicate(true)


static func ensure_soundbank_warm() -> void:
	_fill_soundbank(_swar_cache)


static func _fill_soundbank(bank: Dictionary) -> void:
	for p in SOUNDBANK_PATCHES:
		for zm in ZONE_ROOT_MIDIS:
			var key := "%s:%d" % [p, zm]
			if not bank.has(key):
				bank[key] = _bake_swar_zone(p, zm)


# ==============================================================================
# 0. Sparse Minecraft-Style Ambient BGM Scheduler & World Context Resolver
# ==============================================================================

static func is_custom_midi_supported() -> bool:
	return not OS.has_feature("web")


static func get_arrangement_modes() -> Array[String]:
	return ARRANGEMENT_MODES.duplicate()


static func is_valid_arrangement_mode(mode: String) -> bool:
	return ARRANGEMENT_MODES.has(mode)


static func next_arrangement_mode(cur_mode: String, step: int = 1) -> String:
	var idx := ARRANGEMENT_MODES.find(cur_mode)
	if idx < 0:
		idx = 0
	return ARRANGEMENT_MODES[posmod(idx + step, ARRANGEMENT_MODES.size())]


static func get_arrangement_mode_label(mode: String) -> String:
	return String(ARRANGEMENT_MODE_LABELS.get(mode, mode))


static func normalize_user_custom_midi_path(path_or_name: String) -> String:
	## Strictly confines custom MIDI paths to single-level Desktop `user://music/*.mid`.
	var clean := path_or_name.strip_edges()
	if clean.is_empty() or clean.contains("\\") or clean.contains(".."):
		return ""
	for ci in range(clean.length()):
		if clean.unicode_at(ci) < 32:
			return ""
	var prefix := "%s/" % USER_CUSTOM_MIDI_DIR
	var file_part := clean
	if clean.begins_with(prefix):
		file_part = clean.trim_prefix(prefix)
	elif clean.contains("://") or clean.contains("/"):
		return ""
	if file_part.is_empty() or file_part.contains("/") or file_part.begins_with("."):
		return ""
	if not file_part.to_lower().ends_with(".mid"):
		return ""
	return "%s%s" % [prefix, file_part]


static func list_user_custom_midis() -> Array[Dictionary]:
	## Desktop-only read-only scanner for `user://music/*.mid` (zero dir creation / write / network side effects).
	var out: Array[Dictionary] = []
	if not is_custom_midi_supported():
		return out
	var da := DirAccess.open(USER_CUSTOM_MIDI_DIR)
	if da == null:
		return out
	var names: Array[String] = []
	da.list_dir_begin()
	var fn := da.get_next()
	while not fn.is_empty():
		if not da.current_is_dir():
			var norm := normalize_user_custom_midi_path(fn)
			if not norm.is_empty():
				names.append(fn)
		fn = da.get_next()
	da.list_dir_end()
	names.sort()
	for name_s in names:
		var full := normalize_user_custom_midi_path(name_s)
		if full.is_empty():
			continue
		var f := FileAccess.open(full, FileAccess.READ)
		if f == null:
			continue
		var fsize: int = int(f.get_length())
		if fsize < 14 or fsize > CUSTOM_MIDI_MAX_BYTES:
			f.close()
			continue
		var hdr := f.get_buffer(4)
		f.close()
		if hdr.size() < 4 or hdr.get_string_from_ascii() != "MThd":
			continue
		out.append({
			"path": full,
			"filename": name_s,
			"title": name_s.get_basename(),
			"byte_size": fsize,
		})
	return out


static func discover_ambient_tracks() -> Array[String]:
	var tracks: Array[String] = []
	for bp in BUILTIN_AMBIENT_MIDIS:
		if FileAccess.file_exists(bp) and not tracks.has(bp):
			tracks.append(bp)
	var da := DirAccess.open("res://assets/music")
	if da != null:
		da.list_dir_begin()
		var fn := da.get_next()
		while not fn.is_empty():
			if not da.current_is_dir():
				var low := fn.to_lower()
				if low.ends_with(".mid") or low.ends_with(".midi"):
					var full: String = "res://assets/music".path_join(fn)
					if FileAccess.file_exists(full) and not tracks.has(full):
						tracks.append(full)
			fn = da.get_next()
		da.list_dir_end()
	if is_custom_midi_supported():
		for cm in list_user_custom_midis():
			var cp := String(cm.get("path", ""))
			if not cp.is_empty() and not tracks.has(cp):
				tracks.append(cp)
	tracks.sort()
	return tracks


func _is_diegetic_music_active(kernel: Variant) -> bool:
	if kernel == null:
		return false
	var steps_v: Variant = kernel.get("_live_song_steps_left")
	if (steps_v is int or steps_v is float) and int(steps_v) > 0:
		return true
	var stage: Variant = kernel.get("_interior_stage")
	var concert: Variant = kernel.get("concert")
	if stage != null and stage.is_active and stage.site_id == "home:player" \
			and concert != null and not concert.active_indoor_song_id.is_empty():
		return true
	# The modal getter creates the UI, so only access it during an actual visit.
	var ui_root: Variant = kernel.get("ui_root")
	if ui_root != null and ui_root.is_modal_open("town_hall_modal"):
		var thm: Variant = ui_root.get("town_hall_modal")
		return thm != null and bool(thm.get("_tune_playing"))
	return false


func _entrance_busy(kernel: Variant) -> bool:
	if kernel == null:
		return false
	var ui_root: Variant = kernel.get("ui_root")
	if ui_root != null and (ui_root.is_input_blocked() or ui_root.get("_room_wipe_active")):
		return true
	var fishing: Variant = kernel.get("fishing")
	return kernel.get("_fish_charge_active") == true or (fishing != null and fishing.cast_state in ["nibbling", "biting"])


func _ambient_context() -> String:
	if _game_host == null:
		return "day"
	var hour := 12.0
	var kernel: Variant = _game_host.get("isle_kernel")
	if kernel != null and kernel.get("_is_booted"):
		if kernel.is_currently_raining():
			return "rain"
		hour = kernel._get_effective_isle_render_hour()
	else:
		var nat: Variant = _game_host.get("nature")
		if nat != null and float(nat.get("rain")) > 0.35:
			return "rain"
		if _game_host.has_method("get_effective_render_hour"):
			hour = _game_host.call("get_effective_render_hour")
	if hour >= 19.5 or hour < 5.2:
		return "night"
	return "morning" if hour < 11.0 else "day"


func _choose_ambient_track(tracks: Array[String], context: String) -> String:
	var remaining: Array[String] = []
	for path in tracks:
		if not _played_this_round.has(path):
			remaining.append(path)
	if remaining.is_empty():
		_played_this_round.clear()
		remaining.assign(tracks)
	if remaining.size() > 1:
		remaining.erase(last_ambient_track_path)
	var preferred: Array[String] = []
	for path in remaining:
		var name_lc := path.get_file().to_lower()
		match context:
			"morning":
				if "morning" in name_lc or "breeze" in name_lc:
					preferred.append(path)
			"day":
				if "sunlight" in name_lc or "pines" in name_lc:
					preferred.append(path)
			"night":
				if "night" in name_lc or "quiet_water" in name_lc:
					preferred.append(path)
			"rain":
				if "rain" in name_lc or "eaves" in name_lc:
					preferred.append(path)
	# Leave some variety for short visits at the same hour. Later picks favor any unplayed match.
	var use_context := not _played_this_round.is_empty() or _rng.randf() < AMBIENT_OPENING_CONTEXT_BIAS
	var pool := preferred if use_context and not preferred.is_empty() else remaining
	return pool[_rng.randi_range(0, pool.size() - 1)]


func _trigger_next_ambient_track() -> bool:
	var tracks := discover_ambient_tracks()
	var context := _ambient_context()
	var mode := "chamber_original"
	if context == "rain":
		mode = "rainy_music_box"
	elif context == "night":
		mode = "campfire_guitar"
	# A bad user MIDI should not spend an entire quiet interval or get stuck at the end of a round.
	while not tracks.is_empty():
		var chosen := _choose_ambient_track(tracks, context)
		if not _parsed_midi_cache.has(chosen):
			var parsed := load_midi_file(chosen)
			if not parsed.get("ok", false) or int(parsed.get("note_count", 0)) == 0:
				tracks.erase(chosen)
				continue
			_parsed_midi_cache[chosen] = parsed
		_played_this_round.append(chosen)
		last_ambient_track_path = chosen
		loop_enabled = false
		start_loaded_song(_parsed_midi_cache[chosen], mode, true)
		ambient_track_started.emit(chosen, mode)
		return true
	return false


func fade_out_playback(fade_sec: float = AMBIENT_FADE_OUT_SEC) -> void:
	if not is_playing:
		return
	if fade_sec <= 0.02:
		stop_playback()
		return
	_fading_out = true
	_fade_out_rate = 1.0 / fade_sec


func _tick_ambient_director(dt: float) -> void:
	if not ambient_director_enabled:
		return
	if _warm_task != -1:
		_tick_soundbank_warmup()
	if not allow_headless_director and DisplayServer.get_name() == "headless":
		return

	var kernel: Variant = _game_host.get("isle_kernel") if _game_host != null else null
	if _game_host != null and _game_host.get("isle_mode_active"):
		# The sequencer survives save selection and slot switches. The old island's song must not.
		var current_id: int = kernel.get_instance_id() if is_instance_valid(kernel) else 0
		if _world_id != 0 and _world_id != current_id:
			stop_playback()
			_played_this_round.clear()
			last_ambient_track_path = ""
			schedule_next_ambient_cooldown(true)
		_world_id = current_id
		if current_id == 0 or not kernel.get("_is_booted") or kernel.get("_startup_select_mode") \
				or kernel.onboarding == null or kernel.onboarding.phase != "active":
			if is_playing:
				stop_playback()
				schedule_next_ambient_cooldown(true)
			return

	var nat: Variant = _game_host.get("nature") if _game_host != null else null
	if UI.ambience_volume_level == "off" or (nat != null and nat.get("muted")):
		if is_playing:
			stop_playback()
			schedule_next_ambient_cooldown(true)
		return
	if _is_diegetic_music_active(kernel):
		if is_playing and not _fading_out:
			fade_out_playback()
			schedule_next_ambient_cooldown(playhead_sec < AMBIENT_EARLY_INTERRUPT_SEC)
		ambient_countdown_sec = maxf(ambient_countdown_sec, AMBIENT_AFTER_PERFORMANCE_SEC)
		return
	if is_playing:
		return

	# Keep elapsed quiet time during menus. Only gate the entrance, never cut a song for a menu.
	ambient_countdown_sec -= dt
	if ambient_countdown_sec <= AMBIENT_SETTLE_SEC and _entrance_busy(kernel):
		ambient_countdown_sec = AMBIENT_SETTLE_SEC
		return
	if ambient_countdown_sec <= 0.0 and _warm_task == -1 and not _trigger_next_ambient_track():
		schedule_next_ambient_cooldown(true)


# ==============================================================================
# 1. Zero-Dependency Standard MIDI (.mid) Binary Parser
# ==============================================================================

static func parse_custom_smf_bytes(data: PackedByteArray) -> Dictionary:
	## Strict Desktop custom MIDI validator/parser (<= 512 KB, <= 20,000 notes, malformed header rejection).
	if not is_custom_midi_supported():
		return {"ok": false, "reason": "web_unsupported"}
	if data.size() > CUSTOM_MIDI_MAX_BYTES:
		return {"ok": false, "reason": "file_too_large", "byte_size": data.size(), "max_bytes": CUSTOM_MIDI_MAX_BYTES}
	return parse_smf_bytes(data, CUSTOM_MIDI_MAX_NOTES, true)


static func load_user_custom_midi(path_or_name: String) -> Dictionary:
	## Desktop-only safe custom MIDI loader for `user://music/*.mid`:
	## enforces size <= 512 KB, note count <= 20,000, malformed header rejection, zero write/network side effects.
	if not is_custom_midi_supported():
		return {"ok": false, "reason": "web_unsupported"}
	var norm_path := normalize_user_custom_midi_path(path_or_name)
	if norm_path.is_empty():
		return {"ok": false, "reason": "invalid_custom_midi_path", "path": path_or_name}
	var f := FileAccess.open(norm_path, FileAccess.READ)
	if f == null:
		return {"ok": false, "reason": "file_not_found", "path": norm_path}
	var fsize: int = int(f.get_length())
	if fsize < 14:
		f.close()
		return {"ok": false, "reason": "midi_too_short", "path": norm_path, "byte_size": fsize}
	if fsize > CUSTOM_MIDI_MAX_BYTES:
		f.close()
		return {"ok": false, "reason": "file_too_large", "path": norm_path, "byte_size": fsize, "max_bytes": CUSTOM_MIDI_MAX_BYTES}
	var bytes: PackedByteArray = f.get_buffer(fsize)
	f.close()
	var parsed: Dictionary = parse_custom_smf_bytes(bytes)
	if bool(parsed.get("ok", false)):
		parsed["path"] = norm_path
		parsed["byte_size"] = bytes.size()
		if String(parsed.get("title", "")) == "Untitled MIDI":
			parsed["title"] = norm_path.get_file().get_basename()
		return parsed
	parsed["path"] = norm_path
	return parsed


static func load_midi_file(path: String) -> Dictionary:
	if path.begins_with("user://"):
		return load_user_custom_midi(path)
	if _parsed_midi_cache.has(path):
		return (_parsed_midi_cache[path] as Dictionary).duplicate()
	if not FileAccess.file_exists(path):
		return {"ok": false, "reason": "file_not_found", "path": path}
	var bytes: PackedByteArray = FileAccess.get_file_as_bytes(path)
	var parsed: Dictionary = parse_smf_bytes(bytes)
	if bool(parsed.get("ok", false)):
		parsed["path"] = path
		parsed["byte_size"] = bytes.size()
		if _parsed_midi_cache_order.size() >= PARSED_MIDI_CACHE_MAX:
			var evict_p: String = _parsed_midi_cache_order.pop_front()
			_parsed_midi_cache.erase(evict_p)
		_parsed_midi_cache[path] = parsed
		_parsed_midi_cache_order.append(path)
		return parsed.duplicate()
	return parsed


static func parse_smf_bytes(data: PackedByteArray, max_notes: int = -1, strict_header: bool = false) -> Dictionary:
	var sz: int = data.size()
	if sz < 14:
		return {"ok": false, "reason": "midi_too_short"}
	if data.slice(0, 4).get_string_from_ascii() != "MThd":
		return {"ok": false, "reason": "invalid_mthd_magic"}

	var hdr_len: int = _read_u32_be(data, 4)
	if hdr_len < 6 or 8 + hdr_len > sz:
		return {"ok": false, "reason": "invalid_mthd_length"}
	var fmt: int = _read_u16_be(data, 8)
	var n_tracks: int = _read_u16_be(data, 10)
	var division: int = _read_u16_be(data, 12)
	if strict_header:
		if fmt < 0 or fmt > 2:
			return {"ok": false, "reason": "invalid_smf_format"}
		if n_tracks <= 0 or n_tracks > CUSTOM_MIDI_MAX_TRACKS:
			return {"ok": false, "reason": "invalid_track_count"}
		if fmt == 0 and n_tracks != 1:
			return {"ok": false, "reason": "invalid_format0_track_count"}
	if (division & 0x8000) != 0 or division <= 0:
		return {"ok": false, "reason": "unsupported_smpte_division"}
	var tpq: int = division

	var pos: int = 8 + hdr_len
	var raw_events: Array[Dictionary] = []
	var tempo_changes: Array[Dictionary] = [{"tick": 0, "us_per_beat": 500000}]
	var ts_num: int = 4
	var ts_denom: int = 4
	var has_time_sig: bool = false
	var title: String = ""
	var track_names: Array[String] = []
	var max_tick: int = 0
	var parsed_note_ons: int = 0
	var mtrk_count: int = 0

	for _ti in range(n_tracks):
		if pos + 8 > sz:
			if strict_header:
				return {"ok": false, "reason": "truncated_track_header"}
			break
		var cid: String = data.slice(pos, pos + 4).get_string_from_ascii()
		var clen: int = _read_u32_be(data, pos + 4)
		pos += 8
		if strict_header and (clen < 0 or pos + clen > sz):
			return {"ok": false, "reason": "truncated_track_chunk"}
		var tend: int = mini(sz, pos + clen)
		if cid != "MTrk":
			pos = tend
			continue
		mtrk_count += 1

		var cur_tick: int = 0
		var running_status: int = 0
		var t_name: String = ""

		while pos < tend:
			var vlq_res: Vector2i = _read_vlq(data, pos, tend)
			cur_tick += vlq_res.x
			pos = vlq_res.y
			if pos >= tend:
				break

			var b0: int = data[pos]
			var status: int = running_status
			if b0 >= 0x80:
				status = b0
				pos += 1
				if b0 < 0xF0:
					running_status = b0
				elif b0 == 0xF0 or b0 == 0xF7:
					running_status = 0

			if status == 0xFF:
				if pos >= tend:
					break
				var meta_type: int = data[pos]
				pos += 1
				var mlen_res: Vector2i = _read_vlq(data, pos, tend)
				var mlen: int = mlen_res.x
				pos = mlen_res.y
				var mend: int = mini(tend, pos + mlen)
				if meta_type == 0x51 and mlen == 3 and pos + 3 <= tend:
					var us: int = (int(data[pos]) << 16) | (int(data[pos + 1]) << 8) | int(data[pos + 2])
					if us > 0:
						tempo_changes.append({"tick": cur_tick, "us_per_beat": us})
				elif meta_type == 0x58 and mlen >= 2 and pos + 2 <= tend and not has_time_sig:
					var num_v: int = int(data[pos])
					var den_pow: int = clampi(int(data[pos + 1]), 0, 5)
					if num_v > 0:
						ts_num = num_v
						ts_denom = 1 << den_pow
						has_time_sig = true
				elif meta_type == 0x03 and mlen > 0:
					t_name = data.slice(pos, mend).get_string_from_utf8().strip_edges()
					if title.is_empty() and not t_name.is_empty():
						title = t_name
				pos = mend
			elif status == 0xF0 or status == 0xF7:
				running_status = 0
				var slen_res: Vector2i = _read_vlq(data, pos, tend)
				pos = mini(tend, slen_res.y + slen_res.x)
			else:
				var hi: int = status & 0xF0
				var ch: int = status & 0x0F
				if hi == 0xC0 or hi == 0xD0:
					if pos < tend:
						var d1: int = data[pos]
						pos += 1
						if hi == 0xC0:
							raw_events.append({"tick": cur_tick, "order": 1, "kind": "program", "ch": ch, "val": d1})
				elif hi in [0x80, 0x90, 0xA0, 0xB0, 0xE0]:
					if pos + 1 < tend:
						var p1: int = data[pos]
						var p2: int = data[pos + 1]
						pos += 2
						if hi == 0x90 and p2 > 0:
							parsed_note_ons += 1
							if max_notes > 0 and parsed_note_ons > max_notes:
								return {"ok": false, "reason": "note_count_exceeded", "max_notes": max_notes}
							raw_events.append({"tick": cur_tick, "order": 4, "kind": "note_on", "ch": ch, "pitch": p1, "vel": p2})
							if cur_tick > max_tick:
								max_tick = cur_tick
						elif hi == 0x80 or (hi == 0x90 and p2 == 0):
							raw_events.append({"tick": cur_tick, "order": 3, "kind": "note_off", "ch": ch, "pitch": p1, "vel": 0})
							if cur_tick > max_tick:
								max_tick = cur_tick
						elif hi == 0xB0:
							raw_events.append({"tick": cur_tick, "order": 2, "kind": "cc", "ch": ch, "cc": p1, "val": p2})
				else:
					pos += 1
		if not t_name.is_empty():
			track_names.append(t_name)
		pos = tend

	if strict_header and mtrk_count <= 0:
		return {"ok": false, "reason": "missing_mtrk_chunk"}
	if strict_header and parsed_note_ons <= 0:
		return {"ok": false, "reason": "empty_midi_no_notes"}

	tempo_changes.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a["tick"]) < int(b["tick"])
	)
	var tempo_segments: Array[Dictionary] = []
	var acc_sec: float = 0.0
	var prev_t: int = 0
	var cur_us: int = 500000
	for tc in tempo_changes:
		var tk: int = int(tc["tick"])
		if tk > prev_t:
			acc_sec += float(tk - prev_t) * (float(cur_us) / 1000000.0) / float(tpq)
		cur_us = int(tc["us_per_beat"])
		prev_t = tk
		if not tempo_segments.is_empty() and int(tempo_segments[tempo_segments.size() - 1]["tick"]) == tk:
			tempo_segments[tempo_segments.size() - 1] = {"tick": tk, "sec": acc_sec, "us_per_beat": cur_us}
		else:
			tempo_segments.append({"tick": tk, "sec": acc_sec, "us_per_beat": cur_us})

	raw_events.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ta: int = int(a["tick"])
		var tb: int = int(b["tick"])
		if ta != tb:
			return ta < tb
		return int(a["order"]) < int(b["order"])
	)

	var note_count: int = 0
	var pitch_hist := PackedInt32Array()
	pitch_hist.resize(12)
	var seg_idx: int = 0
	var n_segs: int = tempo_segments.size()
	var inv_tpq: float = 1.0 / float(tpq)
	for ev in raw_events:
		var ev_tick: int = int(ev["tick"])
		while seg_idx + 1 < n_segs and int(tempo_segments[seg_idx + 1]["tick"]) <= ev_tick:
			seg_idx += 1
		var seg: Dictionary = tempo_segments[seg_idx]
		var dtick: int = maxi(0, ev_tick - int(seg["tick"]))
		ev["time_sec"] = float(seg["sec"]) + float(dtick) * (float(int(seg["us_per_beat"])) / 1000000.0) * inv_tpq
		if String(ev["kind"]) == "note_on":
			note_count += 1
			var pc: int = posmod(int(ev["pitch"]), 12)
			pitch_hist[pc] += 1

	var best_pc: int = 0
	for pc_i in range(12):
		if pitch_hist[pc_i] > pitch_hist[best_pc]:
			best_pc = pc_i
	var root_hz: float = 261.63 * pow(2.0, float(best_pc) / 12.0)
	var initial_bpm: float = roundf(60000000.0 / float(int(tempo_segments[0]["us_per_beat"])) * 100.0) / 100.0
	var raw_end_sec: float = _tick_to_sec(max_tick, tpq, tempo_segments)
	var duration_sec: float = raw_end_sec + 1.25
	var bar_ticks: int = maxi(tpq, int(roundf(float(tpq * ts_num) * 4.0 / float(maxi(1, ts_denom)))))
	var loop_bars: int = maxi(1, int(ceilf(float(maxi(1, max_tick)) / float(bar_ticks))))
	var loop_ticks: int = loop_bars * bar_ticks
	var loop_duration_sec: float = _tick_to_sec(loop_ticks, tpq, tempo_segments)

	return {
		"ok": true,
		"format": fmt,
		"tpq": tpq,
		"bpm": initial_bpm,
		"title": title if not title.is_empty() else "Untitled MIDI",
		"track_names": track_names,
		"note_count": note_count,
		"duration_sec": duration_sec,
		"loop_duration_sec": loop_duration_sec,
		"loop_ticks": loop_ticks,
		"tempo_segments": tempo_segments,
		"root_hz": root_hz,
		"events": raw_events,
		"byte_size": sz,
	}


static func _tick_to_sec(tick: int, tpq: int, segs: Array[Dictionary]) -> float:
	if segs.is_empty():
		return float(tick) * 0.5 / float(tpq)
	var chosen: Dictionary = segs[0]
	for s in segs:
		if int(s["tick"]) <= tick:
			chosen = s
		else:
			break
	var dtick: int = maxi(0, tick - int(chosen["tick"]))
	return float(chosen["sec"]) + float(dtick) * (float(int(chosen["us_per_beat"])) / 1000000.0) / float(tpq)


static func _sec_to_tick(sec: float, tpq: int, segs: Array) -> float:
	if segs.is_empty():
		return maxf(0.0, sec) * 2.0 * float(tpq)
	var chosen: Dictionary = segs[0] as Dictionary
	for s_v in segs:
		var s := s_v as Dictionary
		if float(s["sec"]) <= sec:
			chosen = s
		else:
			break
	var dsec: float = maxf(0.0, sec - float(chosen["sec"]))
	var sec_per_beat: float = maxf(0.05, float(int(chosen["us_per_beat"])) / 1000000.0)
	return float(int(chosen["tick"])) + (dsec / sec_per_beat) * float(tpq)


static func _read_u16_be(d: PackedByteArray, o: int) -> int:
	return (int(d[o]) << 8) | int(d[o + 1])


static func _read_u32_be(d: PackedByteArray, o: int) -> int:
	return (int(d[o]) << 24) | (int(d[o + 1]) << 16) | (int(d[o + 2]) << 8) | int(d[o + 3])


static func _read_vlq(d: PackedByteArray, o: int, limit: int) -> Vector2i:
	var val: int = 0
	var p: int = o
	var steps: int = 0
	while p < limit and steps < 4:
		var b: int = int(d[p])
		p += 1
		steps += 1
		val = (val << 7) | (b & 0x7F)
		if (b & 0x80) == 0:
			break
	return Vector2i(val, p)


# ==============================================================================
# 2. Nintendo SBNK / SWAR Multi-Zone Procedural Micro-Wavetable Generator
# ==============================================================================

static func resolve_patch_for_channel(ch: int, program: int, pitch: int, mode: String) -> String:
	if ch == 9:
		return "kalimba_noteblock"
	match mode:
		"rainy_music_box":
			if (program >= 32 and program < 40) or pitch < 46:
				return "acoustic_bass"
			if program >= 40 and program < 56:
				return "woodwind_flute"
			return "celesta_box" if ch == 0 or pitch >= 65 else "kalimba_noteblock"
		"campfire_guitar":
			if (program >= 32 and program < 40) or pitch < 47:
				return "acoustic_bass"
			if program >= 40 and program < 56:
				return "woodwind_flute"
			return "spruce_guitar"
		"toy_noteblock":
			if pitch < 47:
				return "acoustic_bass"
			if pitch >= 74:
				return "celesta_box"
			return "kalimba_noteblock"
		_:
			if program >= 24 and program < 32:
				return "spruce_guitar"
			if program >= 32 and program < 40:
				return "acoustic_bass"
			if program >= 40 and program < 56:
				return "warm_strings"
			if program >= 64 and program < 80:
				return "woodwind_flute"
			if program >= 8 and program < 16:
				return "celesta_box"
			return "felt_piano"


static func _nearest_zone_midi(pitch: int) -> int:
	var best: int = ZONE_ROOT_MIDIS[0]
	var best_d: int = absi(pitch - best)
	for zm in ZONE_ROOT_MIDIS:
		var d: int = absi(pitch - zm)
		if d < best_d:
			best_d = d
			best = zm
	return best


static func _midi_to_hz(midi: int) -> float:
	return 440.0 * pow(2.0, (float(midi) - 69.0) / 12.0)


# Fixed-size PCM only. A different browser math result falls back to the reference
# loop below before the sample reaches the mixer. Indexed by ZONE_ROOT_MIDIS.
const ZONE_PCM_HASHES := {
	"felt_piano": [437389530, 1679942582, 3277198725, 3915397679, 817356581],
	"spruce_guitar": [1400362167, 521728552, 3599809341, 109425376, 1949714380],
	"celesta_box": [2427023388, 1286111277, 10258303, 3309154955, 3650791029],
	"warm_strings": [1186300545, 2005330938, 2332784346, 3709418410, 935717508],
	"woodwind_flute": [1031746187, 463322678, 3959300052, 1365314707, 71358002],
	"kalimba_noteblock": [2496734346, 1787233755, 2586781856, 2302790468, 555752635],
	"acoustic_bass": [2641617593, 3735231240, 791384421, 3221532612, 2631976586],
}

# Run the hot sample loop in the browser JIT. Godot owns all pitch, looping,
# lifetime and playback decisions. Only built-in numeric parameters enter JS.
const WEB_ZONE_PCM_JS := """
((patch, n, f0, rate, octave, attack, loopSamples) => {
    const {sin, exp, min, max, floor, abs, sign} = Math;
    const pcm = new Int16Array(n);
    const tau = 2 * Math.PI, dt = 1 / rate, tail = 1 / (0.025 * rate);
    const loop = max(0.05, loopSamples * dt);
    const lerp = (a,b) => a + (b-a) * octave;
    const body = lerp(1.8,4.2), mid = lerp(4.2,8.8), hi = lerp(11,22);
    const strike = lerp(34,58), guitar = lerp(3,5.6);
    for (let i = 0; i < n; i++) {
        const t = i * dt, p = tau * f0 * t;
        let s;
        switch (patch) {
            case 0: {
                const h1 = sin(p)*0.64, h2 = sin(p*2+0.25)*0.26*(1-0.25*octave);
                const h3 = sin(p*3+0.70)*0.115*exp(-t*mid);
                const h4 = sin(p*4+1.15)*0.052*exp(-t*hi);
                const h5 = sin(p*5+0.40)*0.028*exp(-t*strike);
                const thump = sin(p*0.5)*exp(-t*95)*0.025*(1-0.5*octave);
                s = ((h1+h2)*exp(-t*body)+h3+h4+h5+thump)*min(1,t/0.0045)*0.54;
                break;
            }
            case 1:
                s = (sin(p)*0.66 + sin(p*2+0.4)*0.25*exp(-t*1.8) +
                     (sin(p*3)*0.10+sin(p*4)*0.045)*exp(-t*16))*exp(-t*guitar)*min(1,t/0.0035)*0.52;
                break;
            case 2: {
                const bell = sin(p*4+0.6)*0.14*exp(-t*24) + sin(p*6)*0.06*exp(-t*38);
                const base = (sin(p)*0.75 + sin(p*2)*0.18*exp(-t*7) + sin(p*3)*0.07*exp(-t*12))*exp(-t*4);
                s = (base+bell)*min(1,t/0.0025)*0.46;
                break;
            }
            case 3: {
                const a = min(1,t/(attack*dt)), mod = 1+0.08*sin(tau*t/loop);
                s = (sin(p)*0.56 + sin(p*2+0.5)*0.24*mod + sin(p*3+1.1)*0.12 +
                     sin(p*4+1.9)*0.055*(2-mod))*(a*a*(3-2*a))*0.34;
                break;
            }
            case 4:
                s = (sin(p)*0.80 + sin(p*2+0.3)*0.12 + sin(p*3)*0.07)*(1+0.07*sin(tau*t/loop))*min(1,t/(attack*dt))*0.36;
                break;
            case 5:
                s = ((sin(p)*0.78 + sin(p*2)*0.15 + sin(p*3)*0.06*exp(-t*18))*exp(-t*8.4) +
                     sin(p*4)*0.14*exp(-t*48))*min(1,t/0.0022)*0.50;
                break;
            case 6:
                s = (sin(p)*0.74 + sin(p*2)*0.22*exp(-t*3.2) + sin(p*3)*0.06*exp(-t*7.5))*exp(-t*2.7)*min(1,t/0.007)*0.58;
                break;
        }
        if (!loopSamples) s *= min(1, (n-1-i)*tail);
        pcm[i] = sign(s)*floor(min(abs(s),0.92)*32767+0.5);
    }
    return new Uint8Array(pcm.buffer);
})
"""


static func _bake_swar_zone(patch: String, zone_midi: int) -> Dictionary:
	var target_hz: float = _midi_to_hz(zone_midi)
	var is_looped: bool = patch in ["warm_strings", "woodwind_flute"]

	var period_samples: int = maxi(16, int(roundf(float(SAMPLE_RATE) / target_hz)))
	var f0: float = (float(SAMPLE_RATE) / float(period_samples)) if is_looped else target_hz

	var loop_cycles: int = maxi(12, int(roundf(0.32 * f0)))
	var attack_samples: int = int(roundf(0.24 * float(SAMPLE_RATE)))
	var loop_start: int = attack_samples
	var loop_end: int = attack_samples + period_samples * loop_cycles

	var dur_sec: float = 2.15
	match patch:
		"felt_piano":
			dur_sec = lerpf(2.65, 1.15, clampf(float(zone_midi - 36) / 48.0, 0.0, 1.0))
		"spruce_guitar":
			dur_sec = lerpf(2.05, 1.05, clampf(float(zone_midi - 36) / 48.0, 0.0, 1.0))
		"celesta_box":
			dur_sec = 1.35
		"kalimba_noteblock":
			dur_sec = 0.58
		"acoustic_bass":
			dur_sec = 1.85

	var total_n: int = (loop_end + period_samples) if is_looped else int(roundf(dur_sec * float(SAMPLE_RATE)))
	var oct_u: float = clampf(float(zone_midi - 36) / 48.0, 0.0, 1.0)
	var pcm := PackedByteArray()
	if OS.has_feature("web") and ZONE_PCM_HASHES.has(patch) and zone_midi in ZONE_ROOT_MIDIS:
		var params := [SOUNDBANK_PATCHES.find(patch), total_n, f0, SAMPLE_RATE, oct_u, attack_samples, loop_end - loop_start if is_looped else 0]
		var result: Variant = JavaScriptBridge.eval(WEB_ZONE_PCM_JS + "(..." + JSON.stringify(params, "", true, true) + ")")
		if result is PackedByteArray and result.size() == total_n * 2 and hash(result) == ZONE_PCM_HASHES[patch][ZONE_ROOT_MIDIS.find(zone_midi)]:
			pcm = result
	if pcm.is_empty():
		pcm = _render_zone_pcm(patch, total_n, f0, oct_u, is_looped, attack_samples, period_samples, loop_cycles)

	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	if is_looped:
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = loop_start
		wav.loop_end = loop_end
	wav.data = pcm

	return {
		"wav": wav,
		"base_hz": f0,
		"zone_midi": zone_midi,
		"looped": is_looped,
		"loop_start": loop_start,
		"loop_end": loop_end,
	}


static func _render_zone_pcm(patch: String, total_n: int, f0: float, oct_u: float, is_looped: bool, attack_samples: int, period_samples: int, loop_cycles: int) -> PackedByteArray:
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var pcm := PackedByteArray()
	pcm.resize(total_n * 2)

	var inv_tail: float = 1.0 / (0.025 * float(SAMPLE_RATE))
	for i in range(total_n):
		var t: float = float(i) * inv_sr
		var ph: float = TAU * f0 * t
		var s: float = 0.0

		match patch:
			"felt_piano":
				var atk: float = minf(1.0, t / 0.0045)
				var body_dec: float = exp(-t * lerpf(1.80, 4.20, oct_u))
				var mid_dec: float = exp(-t * lerpf(4.2, 8.8, oct_u))
				var hi_dec: float = exp(-t * lerpf(11.0, 22.0, oct_u))
				var strike_dec: float = exp(-t * lerpf(34.0, 58.0, oct_u))
				var h1: float = sin(ph) * 0.64
				var h2: float = sin(ph * 2.0 + 0.25) * 0.26 * (1.0 - 0.25 * oct_u)
				var h3: float = sin(ph * 3.0 + 0.70) * 0.115 * mid_dec
				var h4: float = sin(ph * 4.0 + 1.15) * 0.052 * hi_dec
				var h5: float = sin(ph * 5.0 + 0.40) * 0.028 * strike_dec
				var felt_thump: float = sin(TAU * f0 * 0.5 * t) * exp(-t * 95.0) * 0.025 * (1.0 - 0.5 * oct_u)
				s = ((h1 + h2) * body_dec + h3 + h4 + h5 + felt_thump) * atk * 0.54
			"spruce_guitar":
				var atk_g: float = minf(1.0, t / 0.0035)
				var dec_g: float = exp(-t * lerpf(3.0, 5.6, oct_u))
				var pluck_g: float = exp(-t * 16.0)
				s = (
					sin(ph) * 0.66
					+ sin(ph * 2.0 + 0.4) * 0.25 * exp(-t * 1.8)
					+ (sin(ph * 3.0) * 0.10 + sin(ph * 4.0) * 0.045) * pluck_g
				) * dec_g * atk_g * 0.52
			"celesta_box":
				var atk_c: float = minf(1.0, t / 0.0025)
				var tine_bell: float = sin(ph * 4.0 + 0.6) * 0.14 * exp(-t * 24.0) + sin(ph * 6.0) * 0.06 * exp(-t * 38.0)
				var body_c: float = (sin(ph) * 0.75 + sin(ph * 2.0) * 0.18 * exp(-t * 7.0) + sin(ph * 3.0) * 0.07 * exp(-t * 12.0)) * exp(-t * 4.0)
				s = (body_c + tine_bell) * atk_c * 0.46
			"kalimba_noteblock":
				var atk_k: float = minf(1.0, t / 0.0022)
				var click_k: float = sin(ph * 4.0) * 0.14 * exp(-t * 48.0)
				var wood_k: float = (sin(ph) * 0.78 + sin(ph * 2.0) * 0.15 + sin(ph * 3.0) * 0.06 * exp(-t * 18.0)) * exp(-t * 8.4)
				s = (wood_k + click_k) * atk_k * 0.50
			"acoustic_bass":
				var atk_b: float = minf(1.0, t / 0.007)
				var dec_b: float = exp(-t * 2.7)
				s = (sin(ph) * 0.74 + sin(ph * 2.0) * 0.22 * exp(-t * 3.2) + sin(ph * 3.0) * 0.06 * exp(-t * 7.5)) * dec_b * atk_b * 0.58
			"warm_strings":
				var loop_dur: float = float(period_samples * loop_cycles) * inv_sr
				var lfo_ph: float = TAU * t / maxf(0.05, loop_dur)
				var shimmer: float = 1.0 + 0.08 * sin(lfo_ph)
				var atk_s: float = clampf(t / (float(attack_samples) * inv_sr), 0.0, 1.0)
				atk_s = atk_s * atk_s * (3.0 - 2.0 * atk_s)
				var str_sum: float = (
					sin(ph) * 0.56
					+ sin(ph * 2.0 + 0.5) * 0.24 * shimmer
					+ sin(ph * 3.0 + 1.1) * 0.12
					+ sin(ph * 4.0 + 1.9) * 0.055 * (2.0 - shimmer)
				)
				s = str_sum * atk_s * 0.34
			"woodwind_flute":
				var loop_dur_w: float = float(period_samples * loop_cycles) * inv_sr
				var breath_w: float = 1.0 + 0.07 * sin(TAU * t / maxf(0.05, loop_dur_w))
				var atk_w: float = clampf(t / (float(attack_samples) * inv_sr), 0.0, 1.0)
				s = (sin(ph) * 0.80 + sin(ph * 2.0 + 0.3) * 0.12 + sin(ph * 3.0) * 0.07) * breath_w * atk_w * 0.36

		if not is_looped:
			var tail_fade: float = clampf(float(total_n - 1 - i) * inv_tail, 0.0, 1.0)
			s *= tail_fade
		var q: int = clampi(int(roundf(clampf(s, -0.92, 0.92) * 32767.0)), -32767, 32767)
		var u: int = q & 0xFFFF
		pcm[i * 2] = u & 0xFF
		pcm[i * 2 + 1] = (u >> 8) & 0xFF
	return pcm


# ==============================================================================
# 3. Live Polyphonic Sequencer Runtime (24-Voice Stealing + CC64 Sustain)
# ==============================================================================

func _ensure_voice_pool() -> void:
	if not _voices.is_empty():
		return
	for i in range(MAX_VOICES):
		var pl := AudioStreamPlayer.new()
		pl.name = "ValleyMidiVoice_%02d" % i
		pl.bus = "Music"
		add_child(pl)
		_voices.append({
			"player": pl,
			"active": false,
			"releasing": false,
			"held_by_pedal": false,
			"ch": 0,
			"pitch": 60,
			"patch": "felt_piano",
			"looped": false,
			"vel_lin": 0.7,
			"base_db": -12.0,
			"release_db": 0.0,
			"release_rate_db": 36.0,
			"start_sec": 0.0,
		})


func play_midi_file(path: String, mode: String = "chamber_original", soft_fade_in: bool = false) -> Dictionary:
	var parsed: Dictionary = load_midi_file(path)
	if not bool(parsed.get("ok", false)):
		return parsed
	start_loaded_song(parsed, mode, soft_fade_in)
	return {
		"ok": true,
		"path": String(parsed.get("path", path)),
		"title": String(parsed.get("title", "")),
		"note_count": int(parsed.get("note_count", 0)),
		"byte_size": int(parsed.get("byte_size", 0)),
		"root_hz": float(parsed.get("root_hz", 261.63)),
	}


func play_user_custom_midi(path_or_name: String, mode: String = "", soft_fade_in: bool = false) -> Dictionary:
	var parsed: Dictionary = load_user_custom_midi(path_or_name)
	if not bool(parsed.get("ok", false)):
		return parsed
	var use_mode := mode if ARRANGEMENT_MODES.has(mode) else arrangement_mode
	start_loaded_song(parsed, use_mode, soft_fade_in)
	return {
		"ok": true,
		"path": String(parsed.get("path", "")),
		"title": String(parsed.get("title", "")),
		"note_count": int(parsed.get("note_count", 0)),
		"byte_size": int(parsed.get("byte_size", 0)),
		"root_hz": float(parsed.get("root_hz", 261.63)),
		"mode": arrangement_mode,
	}


func start_loaded_song(song: Dictionary, mode: String = "chamber_original", soft_fade_in: bool = false) -> void:
	ensure_music_bus()
	_ensure_voice_pool()
	stop_playback()
	loaded_song = song
	current_root_hz = clampf(float(loaded_song.get("root_hz", 261.63)), 82.0, 1046.5)
	current_step_16 = -1
	set_arrangement_mode(mode)
	_init_channel_state()
	# Lazily bake only the specific zones needed by this song (never blocking on all 35 zones).
	_prewarm_loaded_song_swar()
	playhead_sec = 0.0
	_event_cursor = 0
	_last_step16 = -1
	_fading_out = false
	_fade_gain_lin = 0.08 if soft_fade_in else 1.0
	is_playing = true


func set_arrangement_mode(mode: String) -> void:
	if not ARRANGEMENT_MODES.has(mode):
		return
	var changed := (arrangement_mode != mode)
	arrangement_mode = mode
	if changed and not loaded_song.is_empty():
		_prewarm_loaded_song_swar()
	if changed:
		arrangement_mode_changed.emit(arrangement_mode)


func cycle_arrangement_mode(step: int = 1) -> String:
	var next_m := next_arrangement_mode(arrangement_mode, step)
	set_arrangement_mode(next_m)
	return arrangement_mode


func get_current_root_hz() -> float:
	if not loaded_song.is_empty():
		var hz := float(loaded_song.get("root_hz", current_root_hz))
		if is_finite(hz) and hz > 20.0:
			current_root_hz = clampf(hz, 82.0, 1046.5)
	return current_root_hz


func get_current_step_16() -> int:
	return current_step_16


func _prewarm_loaded_song_swar() -> void:
	var events: Array = loaded_song.get("events", []) as Array
	if events.is_empty():
		return
	var prog_sim: Array[int] = []
	prog_sim.resize(16)
	prog_sim.fill(0)
	for ev_v in events:
		var ev := ev_v as Dictionary
		var kind := String(ev.get("kind", ""))
		var ch := clampi(int(ev.get("ch", 0)), 0, 15)
		if kind == "program":
			prog_sim[ch] = int(ev.get("val", 0))
		elif kind == "note_on":
			var pitch := clampi(int(ev.get("pitch", 60)), 21, 108)
			var patch := resolve_patch_for_channel(ch, prog_sim[ch], pitch, arrangement_mode)
			var zm := _nearest_zone_midi(pitch)
			var key := "%s:%d" % [patch, zm]
			if not _swar_cache.has(key):
				_swar_cache[key] = _bake_swar_zone(patch, zm)


func stop_playback() -> void:
	is_playing = false
	_fading_out = false
	current_step_16 = -1
	for v in _voices:
		var pl := v["player"] as AudioStreamPlayer
		if pl != null and pl.playing:
			pl.stop()
		v["active"] = false
		v["releasing"] = false
		v["held_by_pedal"] = false


func _process(delta: float) -> void:
	var raw_dt: float = clampf(delta, 0.0, 0.25)
	_tick_ambient_director(raw_dt)
	advance_playback(raw_dt)


func advance_playback(raw_dt: float) -> void:
	if not is_playing or loaded_song.is_empty():
		return

	if _fading_out:
		_fade_gain_lin = maxf(0.0, _fade_gain_lin - _fade_out_rate * raw_dt)
		if _fade_gain_lin <= 0.002:
			stop_playback()
			return
	elif _fade_gain_lin < 1.0:
		_fade_gain_lin = minf(1.0, _fade_gain_lin + raw_dt / maxf(0.2, AMBIENT_FADE_IN_SEC))

	var dt: float = minf(raw_dt, 0.1) * maxf(0.25, tempo_scale)
	playhead_sec += dt
	var total_dur: float = float(loaded_song.get("duration_sec", 0.0))
	var loop_dur: float = float(loaded_song.get("loop_duration_sec", total_dur)) if loop_enabled else total_dur
	if ambient_director_enabled and not loop_enabled:
		var tail := smoothstep(0.0, AMBIENT_END_FADE_SEC, total_dur - playhead_sec)
		_fade_gain_lin = minf(_fade_gain_lin, tail)

	var segs: Array = loaded_song.get("tempo_segments", []) as Array
	var cur_step16: int = 0
	if not segs.is_empty():
		var tpq: int = maxi(1, int(loaded_song.get("tpq", 480)))
		var cur_tick_f: float = _sec_to_tick(playhead_sec, tpq, segs)
		cur_step16 = int(floor(cur_tick_f * 4.0 / float(tpq)))
	else:
		var bpm: float = maxf(40.0, float(loaded_song.get("bpm", 75.0)))
		var step16_dur: float = 60.0 / bpm * 0.25
		cur_step16 = int(floor(playhead_sec / step16_dur))
	var song_root_hz: float = get_current_root_hz()
	while _last_step16 < cur_step16:
		_last_step16 += 1
		current_step_16 = _last_step16
		step_16_pulsed.emit(_last_step16, song_root_hz)

	var events: Array = loaded_song.get("events", []) as Array
	var n_ev: int = events.size()
	while _event_cursor < n_ev:
		var ev := events[_event_cursor] as Dictionary
		if float(ev["time_sec"]) > playhead_sec:
			break
		_dispatch_live_event(ev)
		_event_cursor += 1

	_tick_voice_envelopes(dt)

	if _event_cursor >= n_ev and playhead_sec >= loop_dur:
		var title_s := String(loaded_song.get("title", ""))
		if loop_enabled:
			_init_channel_state()
			for v_loop in _voices:
				if bool(v_loop["active"]):
					v_loop["held_by_pedal"] = false
					v_loop["releasing"] = true
			playhead_sec = fposmod(playhead_sec, maxf(0.05, loop_dur))
			_event_cursor = 0
			_last_step16 = -1
			while _event_cursor < n_ev:
				var ev0 := events[_event_cursor] as Dictionary
				if float(ev0["time_sec"]) > playhead_sec:
					break
				_dispatch_live_event(ev0)
				_event_cursor += 1
		else:
			stop_playback()
			if ambient_director_enabled:
				schedule_next_ambient_cooldown(false)
			playback_finished.emit(title_s)


func _dispatch_live_event(ev: Dictionary) -> void:
	var kind: String = String(ev["kind"])
	var ch: int = clampi(int(ev.get("ch", 0)), 0, 15)
	if kind == "program":
		_channel_program[ch] = int(ev.get("val", 0))
	elif kind == "cc":
		var cc: int = int(ev.get("cc", 0))
		var val: int = int(ev.get("val", 0))
		if cc == 7:
			_channel_volume[ch] = clampf(float(val) / 127.0, 0.0, 1.0)
		elif cc == 10:
			_channel_pan[ch] = clampf((float(val) - 64.0) / 64.0, -1.0, 1.0)
		elif cc == 64:
			var down: bool = (val >= 64) and (arrangement_mode != "toy_noteblock")
			var was_down: bool = _channel_pedal[ch]
			_channel_pedal[ch] = down
			if was_down and not down:
				for v in _voices:
					if bool(v["active"]) and int(v["ch"]) == ch and bool(v["held_by_pedal"]):
						v["held_by_pedal"] = false
						v["releasing"] = true
	elif kind == "note_on":
		if not _fading_out:
			var pitch: int = clampi(int(ev.get("pitch", 60)), 21, 108)
			var vel: int = clampi(int(ev.get("vel", 80)), 1, 127)
			_trigger_live_voice(ch, pitch, vel)
	elif kind == "note_off":
		var pitch_off: int = clampi(int(ev.get("pitch", 60)), 21, 108)
		for v in _voices:
			if bool(v["active"]) and not bool(v["releasing"]) and int(v["ch"]) == ch and int(v["pitch"]) == pitch_off:
				if _channel_pedal[ch] and not bool(v["looped"]):
					v["held_by_pedal"] = true
				else:
					v["releasing"] = true


func _trigger_live_voice(ch: int, pitch: int, vel: int) -> void:
	var patch: String = resolve_patch_for_channel(ch, _channel_program[ch], pitch, arrangement_mode)
	var zm: int = _nearest_zone_midi(pitch)
	var key := "%s:%d" % [patch, zm]
	if not _swar_cache.has(key):
		_swar_cache[key] = _bake_swar_zone(patch, zm)
	var zdata := _swar_cache[key] as Dictionary

	var chosen_idx: int = -1
	for i in range(_voices.size()):
		var v0 := _voices[i]
		if bool(v0["active"]) and int(v0["ch"]) == ch and int(v0["pitch"]) == pitch:
			chosen_idx = i
			break
	if chosen_idx < 0:
		for i in range(_voices.size()):
			if not bool(_voices[i]["active"]):
				chosen_idx = i
				break
	if chosen_idx < 0:
		var best_score: float = -1e9
		for i in range(_voices.size()):
			var vs := _voices[i]
			var age: float = playhead_sec - float(vs["start_sec"])
			var sc: float = age + (100.0 if bool(vs["releasing"]) else 0.0) - float(vs["release_db"])
			if sc > best_score:
				best_score = sc
				chosen_idx = i

	var v := _voices[chosen_idx]
	var pl := v["player"] as AudioStreamPlayer
	var target_hz: float = _midi_to_hz(pitch)
	var base_hz: float = float(zdata["base_hz"])
	var note_vel_lin: float = pow(float(vel) / 127.0, 1.35)
	var vel_lin: float = note_vel_lin * maxf(0.05, _channel_volume[ch])
	var base_db: float = clampf(linear_to_db(maxf(0.001, vel_lin)) + master_volume_db - 4.5, -52.0, 2.0)
	var fade_db: float = linear_to_db(maxf(0.001, _fade_gain_lin))

	pl.stream = zdata["wav"] as AudioStreamWAV
	pl.pitch_scale = clampf(target_hz / maxf(20.0, base_hz), 0.5, 2.0)
	pl.volume_db = base_db + fade_db
	if pl.is_inside_tree():
		pl.play()

	v["active"] = true
	v["releasing"] = (arrangement_mode == "toy_noteblock")
	v["held_by_pedal"] = false
	v["ch"] = ch
	v["pitch"] = pitch
	v["patch"] = patch
	v["looped"] = bool(zdata["looped"])
	v["vel_lin"] = note_vel_lin
	v["base_db"] = base_db
	v["release_db"] = 0.0
	v["release_rate_db"] = 22.0 if bool(zdata["looped"]) else (46.0 if arrangement_mode == "toy_noteblock" else 28.0)
	v["start_sec"] = playhead_sec
	note_triggered.emit(ch, pitch, vel, patch)


func _tick_voice_envelopes(dt: float) -> void:
	var target_duck: float = ToyboxSfx.get_tier_duck_db(ToyboxSfx.PRIORITY_P3_MUSIC)
	var k_duck: float = 1.0 - exp(-dt * 14.0)
	_priority_duck_db = lerpf(_priority_duck_db, target_duck, k_duck)
	if absf(_priority_duck_db - target_duck) < 0.02:
		_priority_duck_db = target_duck
	if absf(_music_current_cutoff_hz - _music_target_cutoff_hz) > 1.5:
		_music_current_cutoff_hz = lerpf(_music_current_cutoff_hz, _music_target_cutoff_hz, 1.0 - exp(-dt * 6.5))
		var m_idx: int = AudioServer.get_bus_index("Music")
		if m_idx >= 0:
			for ei in range(AudioServer.get_bus_effect_count(m_idx)):
				var fx: AudioEffect = AudioServer.get_bus_effect(m_idx, ei)
				if fx is AudioEffectLowPassFilter:
					(fx as AudioEffectLowPassFilter).cutoff_hz = _music_current_cutoff_hz
					break
	var fade_db: float = linear_to_db(maxf(0.001, _fade_gain_lin))
	var active_count: int = 0
	var soft_cap: int = 16 if target_duck <= -4.0 else MAX_VOICES
	for v in _voices:
		if not bool(v["active"]):
			continue
		var pl := v["player"] as AudioStreamPlayer
		if pl == null or (pl.is_inside_tree() and not pl.playing):
			v["active"] = false
			v["releasing"] = false
			v["held_by_pedal"] = false
			continue
		if bool(v["releasing"]):
			var rdb: float = float(v["release_db"]) - float(v["release_rate_db"]) * dt
			v["release_db"] = rdb
		var ch_v: int = clampi(int(v["ch"]), 0, 15)
		var dyn_lin: float = float(v.get("vel_lin", 0.7)) * maxf(0.05, _channel_volume[ch_v])
		var dyn_base_db: float = clampf(linear_to_db(maxf(0.001, dyn_lin)) + master_volume_db - 4.5, -52.0, 2.0)
		var cur_db: float = dyn_base_db + float(v["release_db"]) + fade_db + _priority_duck_db
		if cur_db <= -58.0 or (active_count >= soft_cap and bool(v["releasing"])):
			if pl.playing:
				pl.stop()
			v["active"] = false
			v["releasing"] = false
		else:
			pl.volume_db = cur_db
			active_count += 1
	ToyboxSfx.report_tier_active_voices(ToyboxSfx.PRIORITY_P3_MUSIC, mini(active_count, 4))
