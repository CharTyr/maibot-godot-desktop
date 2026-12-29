extends RefCounted
class_name IsleBootAudio
## Millennium Retro Monitor Boot Sound Choreography (44.1 kHz, 16-bit mono procedural WAV).
## Warm, tactile cues synchronized with IsleTitleScreen:
##   1. power_on      (t = 0.00s, ~310 ms): polycarbonate power-switch latch + warm CRT filament hum
##   2. diag_ok[0..3] (t = 0.08/0.30/0.54/0.78s, ~95 ms): relay micro-tick + C5-D5-E5-G5 pentatonic chime
##   3. meter_tick    (t = 0.84..1.26s, ~26 ms, >= 75 ms throttle): soft damped polycarbonate micro-detent
##   4. raster_reveal (t = 1.30s, ~880 ms): G5->C6 data latch + phosphor pentatonic bell shimmer
##   5. vista_bloom   (t = 2.20s, ~700 ms): rolled Cmaj9, settle tick and Robin greeting
## Plus reversible Ambience bus glass-attenuation ducking (-14 dB -> 0 dB) never persisted to disk.

const Pcm = preload("res://scripts/isle/ui/isle_frontend_pcm.gd")
const SAMPLE_RATE: int = Pcm.RATE
const DIAG_FREQS: Array[float] = [523.25, 587.33, 659.25, 783.99] # C5, D5, E5, G5
const REVEAL_GRAIN_FREQS: Array[float] = [523.25, 659.25, 783.99, 880.00, 1046.50, 1174.66] # C5 E5 G5 A5 C6 D6
const BLOOM_CHORD_FREQS: Array[float] = [261.63, 392.00, 493.88, 587.33, 659.25] # Cmaj9: C4 G4 B4 D5 E5

const AMBIENCE_CLOSED_DUCK_DB: float = -14.0
const METER_TICK_MIN_GAP_S: float = 0.075
const METER_TICK_MAX_COUNT: int = 5
const POOL_SIZE: int = 3

const CUE_GAIN_DB: Dictionary = {
	"power_on": -2.0,
	"diag_ok": -4.5,
	"meter_tick": -11.0,
	"raster_reveal": -2.5,
	"vista_bloom": -1.5,
}

static var _wav_cache: Dictionary = {}
static var _arrival_task := -1

var _host: Node = null
var _players: Array[AudioStreamPlayer] = []
var _next_player_idx: int = 0
var _ambience_duck_active: bool = false
var current_ambience_duck_db: float = 0.0
var fired_cues: Array[String] = []

# Per-boot playback schedule trackers
var _played_power_on: bool = false
var _played_diag_mask: int = 0
var _last_meter_seg: int = -1
var _last_meter_tick_t: float = -1.0
var _meter_ticks_fired: int = 0
var _played_raster_reveal: bool = false
var _played_vista_bloom: bool = false


func attach_to_host(host: Node) -> void:
	_host = host


func _ensure_players() -> void:
	if _host == null or not is_instance_valid(_host):
		return
	ValleyPocketUiTheme.ensure_audio_buses()
	var alive: Array[AudioStreamPlayer] = []
	for p in _players:
		if p != null and is_instance_valid(p):
			alive.append(p)
	_players = alive
	while _players.size() < POOL_SIZE:
		var p := AudioStreamPlayer.new()
		p.name = "BootAudioPlayer_%d" % _players.size()
		p.bus = &"SFX"
		_host.add_child(p)
		_players.append(p)


func reset_sequence(enable_ambience_duck: bool = true) -> void:
	stop_all_players()
	fired_cues.clear()
	_played_power_on = false
	_played_diag_mask = 0
	_last_meter_seg = -1
	_last_meter_tick_t = -1.0
	_meter_ticks_fired = 0
	_played_raster_reveal = false
	_played_vista_bloom = false
	if enable_ambience_duck:
		_set_ambience_duck(AMBIENCE_CLOSED_DUCK_DB)
	else:
		release_ambience_duck()


func stop_all_players() -> void:
	for p in _players:
		if p != null and is_instance_valid(p) and p.playing:
			p.stop()


func release_ambience_duck() -> void:
	if _ambience_duck_active or absf(current_ambience_duck_db) > 0.001:
		_ambience_duck_active = false
		current_ambience_duck_db = 0.0
		ValleyPocketUiTheme.set_boot_ambience_duck_db(0.0)


func stop_and_release_ambience() -> void:
	stop_all_players()
	release_ambience_duck()


func _set_ambience_duck(duck_db: float) -> void:
	var clamped := clampf(duck_db, AMBIENCE_CLOSED_DUCK_DB, 0.0)
	_ambience_duck_active = (clamped < -0.01)
	if absf(clamped - current_ambience_duck_db) > 0.01 or not _ambience_duck_active:
		current_ambience_duck_db = clamped
		ValleyPocketUiTheme.set_boot_ambience_duck_db(clamped)


func _can_emit_live_audio() -> bool:
	if _host == null or not is_instance_valid(_host):
		return false
	if not ValleyPocketUiTheme._is_audio_enabled(_host):
		return false
	if ValleyPocketUiTheme.sfx_muted or ValleyPocketUiTheme.sfx_volume_level == "off":
		return false
	return true


func _play_cue(cue_tag: String, gain_db: float) -> void:
	fired_cues.append(cue_tag)
	if not _can_emit_live_audio():
		return
	_ensure_players()
	if _players.is_empty():
		return
	var chosen: AudioStreamPlayer = null
	for p in _players:
		if p != null and is_instance_valid(p) and not p.playing:
			chosen = p
			break
	if chosen == null:
		chosen = _players[_next_player_idx % _players.size()]
		_next_player_idx = (_next_player_idx + 1) % _players.size()
	chosen.bus = &"SFX"
	chosen.stream = get_cached_cue(cue_tag)
	chosen.volume_db = gain_db
	chosen.pitch_scale = 1.0
	chosen.play()
	if cue_tag == "power_on" and not OS.has_feature("web") and _arrival_task == -1 and not _wav_cache.has("vista_bloom"):
		_arrival_task = WorkerThreadPool.add_task(_render_arrival)


# The worker owns its buffers. Only the main thread publishes streams, and
# no completion callback references the host or plays audio after a skip.
static func _render_arrival() -> void:
	var raster := synth_raster_reveal()
	var bloom := synth_vista_bloom()
	_publish_arrival.call_deferred(raster, bloom)


static func _publish_arrival(raster: AudioStreamWAV, bloom: AudioStreamWAV) -> void:
	WorkerThreadPool.wait_for_task_completion(_arrival_task)
	_arrival_task = -1
	_wav_cache["raster_reveal"] = raster
	_wav_cache["vista_bloom"] = bloom


func tick_boot_choreography(
	boot_elapsed_s: float,
	stage: int,
	diag_reveal_times: Array[float],
	t_terminal_end: float,
	t_reveal_end: float,
	t_push_end: float,
	world_vista_ready: bool = true
) -> void:
	# 1. Power-on latch + warm CRT filament hum at t = 0.00s
	if not _played_power_on and boot_elapsed_s >= 0.0:
		_played_power_on = true
		_play_cue("power_on", float(CUE_GAIN_DB["power_on"]))

	# 2. Staggered OK diagnostic pentatonic chimes (t = 0.08, 0.30, 0.54, 0.78s)
	for i in range(mini(diag_reveal_times.size(), DIAG_FREQS.size())):
		var bit := 1 << i
		if (_played_diag_mask & bit) == 0 and boot_elapsed_s >= diag_reveal_times[i]:
			_played_diag_mask |= bit
			_play_cue("diag_ok_%d" % i, float(CUE_GAIN_DB["diag_ok"]))

	# 3. Gentle throttled progress bar micro-detents during 0.84s .. 1.26s
	if boot_elapsed_s >= 0.84 and boot_elapsed_s < minf(1.26, t_terminal_end) and _meter_ticks_fired < METER_TICK_MAX_COUNT:
		var frac := clampf(boot_elapsed_s / maxf(0.01, t_terminal_end), 0.0, 1.0)
		if not world_vista_ready:
			frac = minf(frac, 0.92)
		var lit_segs := int(roundf(frac * 12.0))
		if lit_segs > _last_meter_seg and (_last_meter_tick_t < 0.0 or (boot_elapsed_s - _last_meter_tick_t) >= METER_TICK_MIN_GAP_S):
			_last_meter_seg = lit_segs
			_last_meter_tick_t = boot_elapsed_s
			var tidx := _meter_ticks_fired
			_meter_ticks_fired += 1
			_play_cue("meter_tick_%d" % tidx, float(CUE_GAIN_DB["meter_tick"]))

	# 4. Stage 1 raster scanline reveal shimmer at t = 1.30s
	if not _played_raster_reveal and boot_elapsed_s >= t_terminal_end:
		_played_raster_reveal = true
		_play_cue("raster_reveal", float(CUE_GAIN_DB["raster_reveal"]))

	# 5. Stage 2 monitor bezel push-through & Cmaj9 arrival bloom at t = 2.20s
	if not _played_vista_bloom and boot_elapsed_s >= t_reveal_end:
		_played_vista_bloom = true
		_play_cue("vista_bloom", float(CUE_GAIN_DB["vista_bloom"]))

	# 6. Smooth Ambience swell from behind CRT glass (-14 dB) into open outdoor air (0 dB)
	if stage >= 3 or boot_elapsed_s >= t_push_end - 0.05:
		release_ambience_duck()
	elif boot_elapsed_s <= t_terminal_end:
		_set_ambience_duck(AMBIENCE_CLOSED_DUCK_DB)
	else:
		var swell_span := maxf(0.05, (t_push_end - 0.05) - t_terminal_end)
		var u := clampf((boot_elapsed_s - t_terminal_end) / swell_span, 0.0, 1.0)
		# Smooth ease-out quadratic swell so waves & breeze bloom warmly as pixels reveal
		var k := 1.0 - (1.0 - u) * (1.0 - u)
		_set_ambience_duck(lerpf(AMBIENCE_CLOSED_DUCK_DB, 0.0, k))


# =============================================================================
# Pure Static Procedural 44.1 kHz 16-bit Mono WAV Synthesis (Test-Callable)
# =============================================================================
static func get_cached_cue(cue_id: String) -> AudioStreamWAV:
	if _wav_cache.has(cue_id):
		return _wav_cache[cue_id] as AudioStreamWAV
	var stream: AudioStreamWAV = null
	if cue_id == "power_on":
		stream = synth_power_on()
	elif cue_id.begins_with("diag_ok_"):
		stream = synth_diag_ok(int(cue_id.substr(8)))
	elif cue_id.begins_with("meter_tick_"):
		stream = synth_meter_tick(int(cue_id.substr(11)))
	elif cue_id == "raster_reveal":
		stream = synth_raster_reveal()
	elif cue_id == "vista_bloom":
		stream = synth_vista_bloom()
	if stream != null:
		_wav_cache[cue_id] = stream
	return stream


static func synth_power_on() -> AudioStreamWAV:
	var v := Pcm.new(0.310)
	v.strike(0.0, 372.0, 0.88, 0.009, 0.89)
	v.strike(0.011, 158.0, 1.0, 0.019)
	v.strike(0.021, 1060.0, 0.43, 0.006)
	# Slightly saturating transformer and a tuning filament above its first partials.
	for i in range(v.samples.size()):
		var t := float(i) / SAMPLE_RATE
		var ph := TAU * 110.0 * t
		var env := (1.0 - exp(-t * 17.0)) * exp(-maxf(0.0, t - 0.106) * 9.0)
		v.samples[i] += env * (0.42 * sin(ph + 0.32 * sin(ph)) + 0.09 * sin(3.0 * ph))
	v.glide(0.024, 0.23, 378.0, 523.25, 0.13, 42.0)
	return v.finish(0.56, 0.9, 52, 3480)


static func synth_diag_ok(step_idx: int) -> AudioStreamWAV:
	var idx := clampi(step_idx, 0, DIAG_FREQS.size() - 1)
	var v := Pcm.new(0.086 + idx * 0.007)
	v.strike(0.0, 730.0 + idx * 82.0, 0.46, 0.0045)
	v.strike(0.009, 390.0 + idx * 28.0, 0.14, 0.004)
	v.tine(0.004, DIAG_FREQS[idx], 0.83, 0.026 + idx * 0.003, 0.002)
	return v.finish(0.36 + idx * 0.008, 0.8, 19, 3360)


static func synth_meter_tick(tick_idx: int = 0) -> AudioStreamWAV:
	var idx := clampi(tick_idx, 0, METER_TICK_MAX_COUNT - 1)
	var v := Pcm.new(0.026)
	v.strike(0.0, 496.0 + idx * 46.0, 0.76, 0.004, 0.81)
	v.strike(0.0065, 948.0 + idx * 59.0, 0.29, 0.0028)
	return v.finish(0.19, 0.7, 7, 3140)


static func synth_raster_reveal() -> AudioStreamWAV:
	var v := Pcm.new(0.88)
	v.tine(0.0, 783.99, 0.40, 0.025)
	v.tine(0.034, 1046.50, 0.33, 0.036)
	# Tuned, slightly detuned pairs trace the rising scan with no broadband hiss.
	for i in range(REVEAL_GRAIN_FREQS.size()):
		var at := 0.068 + i * 0.102
		var hz := REVEAL_GRAIN_FREQS[i]
		v.tine(at, hz, 0.31 - i * 0.027, 0.105, 0.008)
		v.tine(at + 0.014, hz * 1.004, 0.096, 0.082, 0.016)
	v.glide(0.026, 0.79, 261.63, 523.25, 0.056, 57.0)
	return v.finish(0.47, 3, 85, 3500)


static func synth_vista_bloom() -> AudioStreamWAV:
	var v := Pcm.new(0.70)
	const WEIGHTS := [0.39, 0.32, 0.24, 0.21, 0.23]
	for i in range(BLOOM_CHORD_FREQS.size()):
		v.tine(0.012 + i * 0.013, BLOOM_CHORD_FREQS[i], WEIGHTS[i], 0.235, 0.009)
	v.tine(0.022, 130.81, 0.19, 0.25, 0.028)
	v.strike(0.420, 330.0, 0.12, 0.008)
	v.robin(0.365, 0.089, 1.78) # 2.565–2.850 s, just ahead of the settled logo.
	return v.finish(0.60, 5, 72, 3550)


# =============================================================================
# Offline Exact RIFF/WAV Mix Renderer (for Video QA & Audio Inspection)
# =============================================================================
static func mix_wav_into(acc: PackedFloat32Array, wav: AudioStreamWAV, start_s: float, gain_db: float) -> void:
	if wav == null or wav.data.is_empty():
		return
	var gain := db_to_linear(gain_db)
	var start_idx := int(roundf(start_s * float(SAMPLE_RATE)))
	var pcm := wav.data
	var sample_cnt := pcm.size() / 2
	var acc_len := acc.size()
	for i in range(sample_cnt):
		var dst := start_idx + i
		if dst < 0 or dst >= acc_len:
			continue
		var v := float(pcm.decode_s16(i * 2)) / 32767.0
		acc[dst] += v * gain


static func render_boot_sequence_wav_bytes(total_dur_s: float = 4.0) -> PackedByteArray:
	## Renders the exact 4.0s 44.1 kHz 16-bit mono RIFF/WAVE mix of all IsleBootAudio cues
	## at their exact IsleTitleScreen boot timestamps (0.00s .. 2.90s + clean tail to 4.00s).
	var total_n := int(roundf(maxf(3.2, total_dur_s) * float(SAMPLE_RATE)))
	var acc := PackedFloat32Array()
	acc.resize(total_n)

	mix_wav_into(acc, get_cached_cue("power_on"), 0.00, float(CUE_GAIN_DB["power_on"]))
	var diag_ts := [0.08, 0.30, 0.54, 0.78]
	for i in range(diag_ts.size()):
		mix_wav_into(acc, get_cached_cue("diag_ok_%d" % i), float(diag_ts[i]), float(CUE_GAIN_DB["diag_ok"]))
	# First tick at the gate, then rounded 12-segment transitions.
	var meter_ts := [0.84, 1.30 * 8.5 / 12, 1.30 * 9.5 / 12, 1.30 * 10.5 / 12, 1.30 * 11.5 / 12]
	for mi in range(meter_ts.size()):
		mix_wav_into(acc, get_cached_cue("meter_tick_%d" % mi), float(meter_ts[mi]), float(CUE_GAIN_DB["meter_tick"]))
	mix_wav_into(acc, get_cached_cue("raster_reveal"), 1.30, float(CUE_GAIN_DB["raster_reveal"]))
	mix_wav_into(acc, get_cached_cue("vista_bloom"), 2.20, float(CUE_GAIN_DB["vista_bloom"]))

	return encode_mix(acc)


static func encode_mix(acc: PackedFloat32Array) -> PackedByteArray:
	var total_n := acc.size()
	# Encode standard 44-byte RIFF/WAVE header + 16-bit signed PCM payload
	var data_bytes := total_n * 2
	var out := PackedByteArray()
	out.resize(44 + data_bytes)
	# "RIFF"
	out[0] = 0x52; out[1] = 0x49; out[2] = 0x46; out[3] = 0x46
	out.encode_u32(4, 36 + data_bytes)
	# "WAVE"
	out[8] = 0x57; out[9] = 0x41; out[10] = 0x56; out[11] = 0x45
	# "fmt "
	out[12] = 0x66; out[13] = 0x6D; out[14] = 0x74; out[15] = 0x20
	out.encode_u32(16, 16) # PCM chunk size
	out.encode_u16(20, 1)  # PCM format
	out.encode_u16(22, 1)  # Mono
	out.encode_u32(24, SAMPLE_RATE)
	out.encode_u32(28, SAMPLE_RATE * 2) # Byte rate
	out.encode_u16(32, 2)  # Block align
	out.encode_u16(34, 16) # Bits per sample
	# "data"
	out[36] = 0x64; out[37] = 0x61; out[38] = 0x74; out[39] = 0x61
	out.encode_u32(40, data_bytes)

	# Scale the entire mix only if needed. A per-sample threshold creates a
	# discontinuity where the loudest transients cross it.
	var peak := 0.87
	for x in acc:
		if not is_finite(x):
			return PackedByteArray()
		peak = maxf(peak, absf(x))
	var scale := 32767.0 * 0.87 / peak
	for i in range(total_n):
		out.encode_s16(44 + i * 2, roundi(acc[i] * scale))
	return out
