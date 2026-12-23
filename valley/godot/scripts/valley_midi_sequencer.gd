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

const UI = preload("res://scripts/valley_pocket_ui_theme.gd")

const SAMPLE_RATE: int = 32000
const MAX_VOICES: int = 24
const ZONE_ROOT_MIDIS: Array[int] = [36, 48, 60, 72, 84] # C2, C3, C4, C5, C6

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

static var _swar_cache: Dictionary = {} # "patch:zone_midi" -> Dictionary
static var _parsed_midi_cache: Dictionary = {} # path -> parsed song Dictionary

var arrangement_mode: String = "chamber_original"
var loop_enabled: bool = false
var tempo_scale: float = 1.0
var master_volume_db: float = -5.5

var is_playing: bool = false
var playhead_sec: float = 0.0
var loaded_song: Dictionary = {}

# Sparse Ambient Director state
var ambient_director_enabled: bool = false
var allow_headless_director: bool = false
var ambient_countdown_sec: float = 0.0
var last_ambient_track_path: String = ""

var _played_this_round: Array[String] = []
var _world_id := 0
var _warm_task := -1
var _staged_bank := {}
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
	# Bake into a private dictionary. The worker never touches active voices or their shared cache.
	if _warm_task == -1 and _swar_cache.is_empty() and (allow_headless_director or DisplayServer.get_name() != "headless"):
		if OS.has_feature("web"):
			ensure_soundbank_warm()
		else:
			_warm_task = WorkerThreadPool.add_task(_fill_soundbank.bind(_staged_bank))


func _finish_warmup() -> void:
	WorkerThreadPool.wait_for_task_completion(_warm_task)
	_warm_task = -1
	_swar_cache.merge(_staged_bank)
	_staged_bank.clear()


func _exit_tree() -> void:
	if _warm_task != -1:
		_finish_warmup()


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


static func ensure_soundbank_warm() -> void:
	_fill_soundbank(_swar_cache)


static func _fill_soundbank(bank: Dictionary) -> void:
	var patches: Array[String] = [
		"felt_piano",
		"spruce_guitar",
		"celesta_box",
		"warm_strings",
		"woodwind_flute",
		"kalimba_noteblock",
		"acoustic_bass",
	]
	for p in patches:
		for zm in ZONE_ROOT_MIDIS:
			var key := "%s:%d" % [p, zm]
			if not bank.has(key):
				bank[key] = _bake_swar_zone(p, zm)


# ==============================================================================
# 0. Sparse Minecraft-Style Ambient BGM Scheduler & World Context Resolver
# ==============================================================================

static func discover_ambient_tracks() -> Array[String]:
	var tracks: Array[String] = []
	for bp in BUILTIN_AMBIENT_MIDIS:
		if FileAccess.file_exists(bp) and not tracks.has(bp):
			tracks.append(bp)
	for scan_dir: String in ["res://assets/music", "user://music"]:
		var da := DirAccess.open(scan_dir)
		if da != null:
			da.list_dir_begin()
			var fn := da.get_next()
			while not fn.is_empty():
				if not da.current_is_dir():
					var low := fn.to_lower()
					if low.ends_with(".mid") or low.ends_with(".midi"):
						var full: String = scan_dir.path_join(fn)
						if FileAccess.file_exists(full) and not tracks.has(full):
							tracks.append(full)
				fn = da.get_next()
			da.list_dir_end()
	tracks.sort()
	return tracks


func _is_diegetic_music_active(kernel: Variant) -> bool:
	if kernel == null:
		return false
	var live_steps_v: Variant = kernel.get("_live_song_steps_left")
	if live_steps_v != null and int(live_steps_v) > 0:
		return true
	var stage: Variant = kernel.get("interior_stage")
	var concert: Variant = kernel.get("concert")
	if stage != null and stage.is_active and stage.site_id == "home:player" \
			and concert != null and not concert.active_indoor_song_id.is_empty():
		return true
	# The modal getter creates the UI, so only access it during an actual visit.
	var ui_root: Variant = kernel.get("ui_root")
	if ui_root != null and ui_root.is_modal_open("town_hall_modal"):
		return ui_root.town_hall_modal._tune_playing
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
		var rain_v: Variant = nat.get("rain") if nat != null else null
		if rain_v != null and float(rain_v) > 0.35:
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
				if "night" in name_lc or "starlight" in name_lc or "quiet_water" in name_lc:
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
	if _warm_task != -1 and WorkerThreadPool.is_task_completed(_warm_task):
		_finish_warmup()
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

static func load_midi_file(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"ok": false, "reason": "file_not_found", "path": path}
	var bytes: PackedByteArray = FileAccess.get_file_as_bytes(path)
	var parsed: Dictionary = parse_smf_bytes(bytes)
	if bool(parsed.get("ok", false)):
		parsed["path"] = path
		parsed["byte_size"] = bytes.size()
	return parsed


static func parse_smf_bytes(data: PackedByteArray) -> Dictionary:
	var sz: int = data.size()
	if sz < 14:
		return {"ok": false, "reason": "midi_too_short"}
	if data.slice(0, 4).get_string_from_ascii() != "MThd":
		return {"ok": false, "reason": "invalid_mthd_magic"}

	var hdr_len: int = _read_u32_be(data, 4)
	var fmt: int = _read_u16_be(data, 8)
	var n_tracks: int = _read_u16_be(data, 10)
	var division: int = _read_u16_be(data, 12)
	if (division & 0x8000) != 0 or division <= 0:
		return {"ok": false, "reason": "unsupported_smpte_division"}
	var tpq: int = division

	var pos: int = 8 + hdr_len
	var raw_events: Array[Dictionary] = []
	var tempo_changes: Array[Dictionary] = [{"tick": 0, "us_per_beat": 500000}]
	var title: String = ""
	var track_names: Array[String] = []
	var max_tick: int = 0

	for _ti in range(n_tracks):
		if pos + 8 > sz:
			break
		var cid: String = data.slice(pos, pos + 4).get_string_from_ascii()
		var clen: int = _read_u32_be(data, pos + 4)
		pos += 8
		var tend: int = mini(sz, pos + clen)
		if cid != "MTrk":
			pos = tend
			continue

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
				elif meta_type == 0x03 and mlen > 0:
					t_name = data.slice(pos, mend).get_string_from_utf8().strip_edges()
					if title.is_empty() and not t_name.is_empty():
						title = t_name
				pos = mend
			elif status == 0xF0 or status == 0xF7:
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
	for ev in raw_events:
		ev["time_sec"] = _tick_to_sec(int(ev["tick"]), tpq, tempo_segments)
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
	var duration_sec: float = _tick_to_sec(max_tick, tpq, tempo_segments) + 1.25

	return {
		"ok": true,
		"format": fmt,
		"tpq": tpq,
		"bpm": initial_bpm,
		"title": title if not title.is_empty() else "Untitled MIDI",
		"track_names": track_names,
		"note_count": note_count,
		"duration_sec": duration_sec,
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


static func _bake_swar_zone(patch: String, zone_midi: int) -> Dictionary:
	var target_hz: float = _midi_to_hz(zone_midi)
	var is_looped: bool = patch in ["warm_strings", "woodwind_flute"]

	var period_samples: int = maxi(16, int(roundf(float(SAMPLE_RATE) / target_hz)))
	var f0: float = (float(SAMPLE_RATE) / float(period_samples)) if is_looped else target_hz
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)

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
	var buf := PackedFloat32Array()
	buf.resize(total_n)

	var oct_u: float = clampf(float(zone_midi - 36) / 48.0, 0.0, 1.0)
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
			var tail_fade: float = clampf(float(total_n - 1 - i) / (0.025 * float(SAMPLE_RATE)), 0.0, 1.0)
			s *= tail_fade
		buf[i] = clampf(s, -0.92, 0.92)

	var pcm := PackedByteArray()
	pcm.resize(total_n * 2)
	for i in range(total_n):
		var q: int = clampi(int(roundf(buf[i] * 32767.0)), -32767, 32767)
		var u: int = q & 0xFFFF
		pcm[i * 2] = u & 0xFF
		pcm[i * 2 + 1] = (u >> 8) & 0xFF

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
		"samples": buf,
		"base_hz": f0,
		"zone_midi": zone_midi,
		"looped": is_looped,
		"loop_start": loop_start,
		"loop_end": loop_end,
	}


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
	return {"ok": true, "title": String(parsed.get("title", "")), "note_count": int(parsed.get("note_count", 0)), "byte_size": int(parsed.get("byte_size", 0))}


func start_loaded_song(song: Dictionary, mode: String = "chamber_original", soft_fade_in: bool = false) -> void:
	ensure_music_bus()
	if _warm_task != -1:
		_finish_warmup()
	ensure_soundbank_warm()
	_ensure_voice_pool()
	stop_playback()
	loaded_song = song
	set_arrangement_mode(mode)
	_init_channel_state()
	_prewarm_loaded_song_swar()
	playhead_sec = 0.0
	_event_cursor = 0
	_last_step16 = -1
	_fading_out = false
	_fade_gain_lin = 0.08 if soft_fade_in else 1.0
	is_playing = true


func set_arrangement_mode(mode: String) -> void:
	if ARRANGEMENT_MODES.has(mode):
		arrangement_mode = mode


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
	if ambient_director_enabled and not loop_enabled:
		var tail := smoothstep(0.0, AMBIENT_END_FADE_SEC, total_dur - playhead_sec)
		_fade_gain_lin = minf(_fade_gain_lin, tail)

	var bpm: float = maxf(40.0, float(loaded_song.get("bpm", 75.0)))
	var step16_dur: float = 60.0 / bpm * 0.25
	var cur_step16: int = int(floor(playhead_sec / step16_dur))
	var song_root_hz: float = float(loaded_song.get("root_hz", 261.63))
	while _last_step16 < cur_step16:
		_last_step16 += 1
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

	if _event_cursor >= n_ev and playhead_sec >= total_dur:
		var title_s := String(loaded_song.get("title", ""))
		if loop_enabled:
			_init_channel_state()
			for v_loop in _voices:
				if bool(v_loop["active"]):
					v_loop["held_by_pedal"] = false
					v_loop["releasing"] = true
			playhead_sec = 0.0
			_event_cursor = 0
			_last_step16 = -1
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
	var vel_lin: float = pow(float(vel) / 127.0, 1.35) * maxf(0.05, _channel_volume[ch])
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
	v["base_db"] = base_db
	v["release_db"] = 0.0
	v["release_rate_db"] = 22.0 if bool(zdata["looped"]) else (46.0 if arrangement_mode == "toy_noteblock" else 28.0)
	v["start_sec"] = playhead_sec
	note_triggered.emit(ch, pitch, vel, patch)


func _tick_voice_envelopes(dt: float) -> void:
	var fade_db: float = linear_to_db(maxf(0.001, _fade_gain_lin))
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
		var cur_db: float = float(v["base_db"]) + float(v["release_db"]) + fade_db
		if cur_db <= -58.0:
			if pl.playing:
				pl.stop()
			v["active"] = false
			v["releasing"] = false
		else:
			pl.volume_db = cur_db


# ==============================================================================
# 4. Deterministic Stereophonic PCM Renderer (Offline Export & Headless QA)
# ==============================================================================

static func render_song_to_wav_file(
	song: Dictionary,
	out_wav_path: String,
	mode: String = "chamber_original",
	max_duration_sec: float = -1.0
) -> Dictionary:
	if not bool(song.get("ok", false)):
		return {"ok": false, "reason": "invalid_song"}
	ensure_soundbank_warm()

	var dur_s: float = float(song.get("duration_sec", 10.0))
	if max_duration_sec > 0.1:
		dur_s = minf(dur_s, max_duration_sec)
	var total_frames: int = maxi(1024, int(roundf(dur_s * float(SAMPLE_RATE))))
	var mix_l := PackedFloat32Array()
	var mix_r := PackedFloat32Array()
	mix_l.resize(total_frames)
	mix_r.resize(total_frames)

	var ch_prog := PackedInt32Array()
	var ch_vol := PackedFloat32Array()
	var ch_pan := PackedFloat32Array()
	var ch_ped: Array[bool] = []
	ch_prog.resize(16)
	ch_vol.resize(16)
	ch_pan.resize(16)
	for c in range(16):
		ch_prog[c] = 0
		ch_vol[c] = 0.86
		ch_pan[c] = 0.0
		ch_ped.append(false)

	var active_notes: Array[Dictionary] = []
	var completed_notes: Array[Dictionary] = []
	var events: Array = song.get("events", []) as Array

	for ev_v in events:
		var ev := ev_v as Dictionary
		var t_sec: float = float(ev["time_sec"])
		if t_sec > dur_s:
			break
		var kind := String(ev["kind"])
		var ch := clampi(int(ev.get("ch", 0)), 0, 15)
		if kind == "program":
			ch_prog[ch] = int(ev.get("val", 0))
		elif kind == "cc":
			var cc := int(ev.get("cc", 0))
			var val := int(ev.get("val", 0))
			if cc == 7:
				ch_vol[ch] = clampf(float(val) / 127.0, 0.0, 1.0)
			elif cc == 10:
				ch_pan[ch] = clampf((float(val) - 64.0) / 64.0, -1.0, 1.0)
			elif cc == 64:
				var down: bool = (val >= 64) and (mode != "toy_noteblock")
				var was_down: bool = ch_ped[ch]
				ch_ped[ch] = down
				if was_down and not down:
					for i in range(active_notes.size() - 1, -1, -1):
						var an := active_notes[i]
						if int(an["ch"]) == ch and bool(an["pedal_hold"]):
							an["off_sec"] = t_sec
							completed_notes.append(an)
							active_notes.remove_at(i)
		elif kind == "note_on":
			var pitch := clampi(int(ev.get("pitch", 60)), 21, 108)
			var vel := clampi(int(ev.get("vel", 80)), 1, 127)
			for i in range(active_notes.size() - 1, -1, -1):
				var ex := active_notes[i]
				if int(ex["ch"]) == ch and int(ex["pitch"]) == pitch:
					ex["off_sec"] = t_sec
					completed_notes.append(ex)
					active_notes.remove_at(i)
			active_notes.append({
				"ch": ch,
				"prog": ch_prog[ch],
				"pitch": pitch,
				"vel": vel,
				"vol": ch_vol[ch],
				"pan": ch_pan[ch],
				"on_sec": t_sec,
				"off_sec": dur_s,
				"pedal_hold": false,
			})
		elif kind == "note_off":
			var pitch_o := clampi(int(ev.get("pitch", 60)), 21, 108)
			for i in range(active_notes.size() - 1, -1, -1):
				var an2 := active_notes[i]
				if int(an2["ch"]) == ch and int(an2["pitch"]) == pitch_o and not bool(an2["pedal_hold"]):
					var patch_o := resolve_patch_for_channel(ch, int(an2["prog"]), pitch_o, mode)
					if ch_ped[ch] and not (patch_o in ["warm_strings", "woodwind_flute"]):
						an2["pedal_hold"] = true
					else:
						an2["off_sec"] = t_sec
						completed_notes.append(an2)
						active_notes.remove_at(i)
					break

	for rem in active_notes:
		rem["off_sec"] = dur_s
		completed_notes.append(rem)

	for nd in completed_notes:
		var ch_n: int = int(nd["ch"])
		var pitch_n: int = int(nd["pitch"])
		var patch_n: String = resolve_patch_for_channel(ch_n, int(nd["prog"]), pitch_n, mode)
		var zm_n: int = _nearest_zone_midi(pitch_n)
		var zdata := _swar_cache["%s:%d" % [patch_n, zm_n]] as Dictionary
		var src: PackedFloat32Array = zdata["samples"]
		var src_len: int = src.size()
		var looped: bool = bool(zdata["looped"])
		var l_start: float = float(int(zdata["loop_start"]))
		var l_span: float = float(maxi(1, int(zdata["loop_end"]) - int(zdata["loop_start"])))

		var rate: float = clampf(_midi_to_hz(pitch_n) / maxf(20.0, float(zdata["base_hz"])), 0.5, 2.0)
		var on_f: int = clampi(int(roundf(float(nd["on_sec"]) * float(SAMPLE_RATE))), 0, total_frames - 1)
		var off_f: int = clampi(int(roundf(float(nd["off_sec"]) * float(SAMPLE_RATE))), on_f + 1, total_frames - 1)
		if mode == "toy_noteblock":
			off_f = mini(off_f, on_f + int(0.18 * float(SAMPLE_RATE)))

		var rel_sec: float = 0.42 if looped else (0.16 if mode == "toy_noteblock" else 0.30)
		var rel_frames: int = maxi(64, int(roundf(rel_sec * float(SAMPLE_RATE))))
		var end_f: int = mini(total_frames, off_f + rel_frames)

		var amp: float = pow(float(int(nd["vel"])) / 127.0, 1.32) * float(nd["vol"]) * 0.40
		var key_pan: float = clampf(float(nd["pan"]) * 0.5 + (float(pitch_n - 60) / 48.0) * 0.32, -0.75, 0.75)
		var gain_l: float = amp * sqrt(0.5 * (1.0 - key_pan))
		var gain_r: float = amp * sqrt(0.5 * (1.0 + key_pan))

		var phase: float = 0.0
		for f in range(on_f, end_f):
			if looped and phase >= float(int(zdata["loop_end"])):
				phase = l_start + fposmod(phase - l_start, l_span)
			elif not looped and phase >= float(src_len - 2):
				break
			var idx0: int = int(phase)
			var frac: float = phase - float(idx0)
			var s_val: float = src[idx0] * (1.0 - frac) + src[idx0 + 1] * frac
			if f >= off_f:
				var u_rel: float = float(f - off_f) / float(rel_frames)
				s_val *= (1.0 - u_rel) * (1.0 - u_rel)
			mix_l[f] += s_val * gain_l
			mix_r[f] += s_val * gain_r
			phase += rate

	var d1: int = int(0.0297 * float(SAMPLE_RATE))
	var d2: int = int(0.0371 * float(SAMPLE_RATE))
	var d3: int = int(0.0437 * float(SAMPLE_RATE))
	var c1 := PackedFloat32Array(); c1.resize(d1)
	var c2 := PackedFloat32Array(); c2.resize(d2)
	var c3 := PackedFloat32Array(); c3.resize(d3)
	var p1: int = 0
	var p2: int = 0
	var p3: int = 0
	var lp_l: float = 0.0
	var lp_r: float = 0.0
	var peak: float = 0.01

	for i in range(total_frames):
		var dry_l: float = mix_l[i]
		var dry_r: float = mix_r[i]
		var mono_in: float = (dry_l + dry_r) * 0.5
		var o1: float = c1[p1]
		var o2: float = c2[p2]
		var o3: float = c3[p3]
		c1[p1] = mono_in + o1 * 0.46
		c2[p2] = mono_in + o2 * 0.42
		c3[p3] = mono_in + o3 * 0.38
		p1 = (p1 + 1) % d1
		p2 = (p2 + 1) % d2
		p3 = (p3 + 1) % d3
		lp_l += 0.35 * ((o1 + o3) * 0.5 - lp_l)
		lp_r += 0.35 * ((o2 + o3) * 0.5 - lp_r)
		var out_l: float = dry_l * 0.86 + lp_l * 0.22
		var out_r: float = dry_r * 0.86 + lp_r * 0.22
		mix_l[i] = out_l
		mix_r[i] = out_r
		var m_abs: float = maxf(absf(out_l), absf(out_r))
		if m_abs > peak:
			peak = m_abs

	var norm_gain: float = minf(1.35, 0.88 / peak)
	var wav_bytes: PackedByteArray = _encode_riff_wav_stereo16(mix_l, mix_r, norm_gain, SAMPLE_RATE)
	var fa := FileAccess.open(out_wav_path, FileAccess.WRITE)
	if fa == null:
		return {"ok": false, "reason": "open_write_failed", "path": out_wav_path}
	fa.store_buffer(wav_bytes)
	fa.close()

	return {
		"ok": true,
		"out_wav_path": out_wav_path,
		"rendered_notes": completed_notes.size(),
		"duration_sec": dur_s,
		"peak_before_norm": peak,
		"wav_bytes": wav_bytes.size(),
	}


static func _encode_riff_wav_stereo16(
	left: PackedFloat32Array,
	right: PackedFloat32Array,
	gain: float,
	sr: int
) -> PackedByteArray:
	var n: int = left.size()
	var data_bytes: int = n * 4
	var out := PackedByteArray()
	out.resize(44 + data_bytes)

	var hdr_ascii: PackedByteArray = "RIFF".to_ascii_buffer()
	for i in range(4):
		out[i] = hdr_ascii[i]
	_put_u32_le(out, 4, 36 + data_bytes)
	var wave_fmt: PackedByteArray = "WAVEfmt ".to_ascii_buffer()
	for i in range(8):
		out[8 + i] = wave_fmt[i]
	_put_u32_le(out, 16, 16)
	_put_u16_le(out, 20, 1)
	_put_u16_le(out, 22, 2)
	_put_u32_le(out, 24, sr)
	_put_u32_le(out, 28, sr * 4)
	_put_u16_le(out, 32, 4)
	_put_u16_le(out, 34, 16)
	var data_tag: PackedByteArray = "data".to_ascii_buffer()
	for i in range(4):
		out[36 + i] = data_tag[i]
	_put_u32_le(out, 40, data_bytes)

	var o: int = 44
	for i in range(n):
		var sl: int = clampi(int(roundf(tanh(left[i] * gain) * 32767.0)), -32767, 32767) & 0xFFFF
		var sr_v: int = clampi(int(roundf(tanh(right[i] * gain) * 32767.0)), -32767, 32767) & 0xFFFF
		out[o] = sl & 0xFF
		out[o + 1] = (sl >> 8) & 0xFF
		out[o + 2] = sr_v & 0xFF
		out[o + 3] = (sr_v >> 8) & 0xFF
		o += 4
	return out


static func _put_u16_le(b: PackedByteArray, o: int, v: int) -> void:
	b[o] = v & 0xFF
	b[o + 1] = (v >> 8) & 0xFF


static func _put_u32_le(b: PackedByteArray, o: int, v: int) -> void:
	b[o] = v & 0xFF
	b[o + 1] = (v >> 8) & 0xFF
	b[o + 2] = (v >> 16) & 0xFF
	b[o + 3] = (v >> 24) & 0xFF
