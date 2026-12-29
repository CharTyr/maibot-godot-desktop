extends RefCounted
class_name IsleBootAudio
## Millennium Retro Monitor Boot Sound Choreography (44.1 kHz, 16-bit mono procedural WAV).
## Warm, tactile, Fletcher-Munson rolled-off (~3.2–3.8 kHz) cues synced 1:1 with IsleTitleScreen:
##   1. power_on      (t = 0.00s, ~265 ms): polycarbonate power-switch latch + warm CRT filament hum
##   2. diag_ok[0..3] (t = 0.08/0.30/0.54/0.78s, ~68 ms): relay micro-tick + C5-D5-E5-G5 pentatonic chime
##   3. meter_tick    (t = 0.84..1.26s, ~26 ms, >= 75 ms throttle): soft damped polycarbonate micro-detent
##   4. raster_reveal (t = 1.30s, ~880 ms): G5->C6 data latch + phosphor pentatonic bell shimmer & warm BP sweep
##   5. vista_bloom   (t = 2.20s, ~700 ms): soft air expansion whoosh + warm Cmaj9 arrival chord + UI settle tick
## Plus reversible Ambience bus glass-attenuation ducking (-14 dB -> 0 dB) never persisted to disk.

const SAMPLE_RATE: int = 44100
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
	_ensure_players()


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


func _play_stream(stream: AudioStreamWAV, cue_tag: String, gain_db: float) -> void:
	fired_cues.append(cue_tag)
	if stream == null or not _can_emit_live_audio():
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
	chosen.stream = stream
	chosen.volume_db = gain_db
	chosen.pitch_scale = 1.0
	chosen.play()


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
		_play_stream(get_cached_cue("power_on"), "power_on", float(CUE_GAIN_DB["power_on"]))

	# 2. Staggered OK diagnostic pentatonic chimes (t = 0.08, 0.30, 0.54, 0.78s)
	for i in range(mini(diag_reveal_times.size(), DIAG_FREQS.size())):
		var bit := 1 << i
		if (_played_diag_mask & bit) == 0 and boot_elapsed_s >= diag_reveal_times[i]:
			_played_diag_mask |= bit
			_play_stream(get_cached_cue("diag_ok_%d" % i), "diag_ok_%d" % i, float(CUE_GAIN_DB["diag_ok"]))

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
			_play_stream(get_cached_cue("meter_tick_%d" % tidx), "meter_tick_%d" % tidx, float(CUE_GAIN_DB["meter_tick"]))

	# 4. Stage 1 raster scanline reveal shimmer at t = 1.30s
	if not _played_raster_reveal and boot_elapsed_s >= t_terminal_end:
		_played_raster_reveal = true
		_play_stream(get_cached_cue("raster_reveal"), "raster_reveal", float(CUE_GAIN_DB["raster_reveal"]))

	# 5. Stage 2 monitor bezel push-through & Cmaj9 arrival bloom at t = 2.20s
	if not _played_vista_bloom and boot_elapsed_s >= t_reveal_end:
		_played_vista_bloom = true
		_play_stream(get_cached_cue("vista_bloom"), "vista_bloom", float(CUE_GAIN_DB["vista_bloom"]))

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


static func _pack_mono_wav(samples: PackedFloat32Array, target_peak: float = 0.58, fade_in_ms: float = 2.5, fade_out_ms: float = 24.0, lpf_hz: float = 3500.0) -> AudioStreamWAV:
	var n := samples.size()
	var buf := PackedFloat32Array()
	buf.resize(n)
	if n == 0:
		var empty_wav := AudioStreamWAV.new()
		empty_wav.format = AudioStreamWAV.FORMAT_16_BITS
		empty_wav.mix_rate = SAMPLE_RATE
		empty_wav.stereo = false
		empty_wav.loop_mode = AudioStreamWAV.LOOP_DISABLED
		return empty_wav

	# 1. Warm single-pole Fletcher-Munson output low-pass roll-off
	var rc := 1.0 / (TAU * maxf(200.0, lpf_hz))
	var dt := 1.0 / float(SAMPLE_RATE)
	var alpha := dt / (rc + dt)
	var lp := 0.0
	for i in range(n):
		lp += alpha * (samples[i] - lp)
		buf[i] = lp

	# 2. Remove any residual DC offset
	var mean := 0.0
	for i in range(n):
		mean += buf[i]
	mean /= float(n)
	for i in range(n):
		buf[i] -= mean

	# 3. Raised-cosine fade-in & fade-out (guarantees click-free zero-crossing edges)
	var fi_n := clampi(int(roundf(fade_in_ms * 0.001 * float(SAMPLE_RATE))), 8, n / 4)
	var fo_n := clampi(int(roundf(fade_out_ms * 0.001 * float(SAMPLE_RATE))), 16, n / 2)
	for i in range(fi_n):
		var w := 0.5 * (1.0 - cos(PI * float(i) / float(fi_n)))
		buf[i] *= w
	for i in range(fo_n):
		var idx := n - 1 - i
		var w := 0.5 * (1.0 - cos(PI * float(i) / float(fo_n)))
		buf[idx] *= w

	# 4. Peak-normalize cleanly with safe headroom
	var max_abs := 0.00001
	for i in range(n):
		var a := absf(buf[i])
		if a > max_abs:
			max_abs = a
	var scale := clampf(target_peak, 0.08, 0.80) / max_abs

	var pcm := PackedByteArray()
	pcm.resize(n * 2)
	for i in range(n):
		var v := clampi(int(roundf(buf[i] * scale * 32767.0)), -32767, 32767)
		pcm.encode_s16(i * 2, v)
	# Explicitly guarantee boundary zero-level cleanliness
	pcm.encode_s16(0, 0)
	pcm.encode_s16((n - 1) * 2, 0)

	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	wav.loop_mode = AudioStreamWAV.LOOP_DISABLED
	wav.data = pcm
	return wav


static func _soft_tri(phase: float) -> float:
	# Band-limited warm triangle (1st + 3rd harmonic) — cozy retro character with zero aliasing!
	return sin(phase) - 0.111 * sin(phase * 3.0) + 0.025 * sin(phase * 5.0)


static func _det_noise(state: Array[int]) -> float:
	# Deterministic LCG noise in [-1.0, 1.0]
	var s: int = (state[0] * 1103515245 + 12345) & 0x7FFFFFFF
	state[0] = s
	return (float(s) / 1073741823.5) - 1.0


static func synth_power_on() -> AudioStreamWAV:
	## 265 ms: polycarbonate power-button latch click (0-28 ms) -> warm analog CRT filament/transformer hum.
	var dur_s := 0.265
	var n := int(roundf(dur_s * float(SAMPLE_RATE)))
	var out := PackedFloat32Array()
	out.resize(n)

	var rng_st: Array[int] = [19990501]
	var click_ph := 0.0
	var thud_ph := 0.0
	var swell_ph := 0.0
	var spring_lp := 0.0
	var spring_hp := 0.0
	var prev_noise := 0.0
	var dt := 1.0 / float(SAMPLE_RATE)

	for i in range(n):
		var t := float(i) * dt
		var s := 0.0

		# A. Polycarbonate power-button latch click (0..28 ms)
		if t < 0.045:
			var click_f := lerpf(460.0, 280.0, clampf(t / 0.022, 0.0, 1.0))
			click_ph += TAU * click_f * dt
			var body_click := _soft_tri(click_ph) * exp(-t * 135.0) * 0.56

			var thud_f := lerpf(178.0, 126.0, clampf(t / 0.028, 0.0, 1.0))
			thud_ph += TAU * thud_f * dt
			var chassis_thud := sin(thud_ph) * exp(-t * 72.0) * 0.52

			var wn := _det_noise(rng_st)
			spring_hp = 0.82 * (spring_hp + wn - prev_noise)
			prev_noise = wn
			spring_lp += 0.24 * (spring_hp - spring_lp)
			var spring_ping := (sin(TAU * 1420.0 * t) * 0.55 + spring_lp * 0.45) * exp(-t * 185.0) * 0.42
			s += body_click + chassis_thud + spring_ping

		# B. Warm analog CRT filament / transformer hum (14..265 ms)
		if t >= 0.012:
			var th := t - 0.012
			var hum_env := (1.0 - exp(-th * 24.0)) * exp(-maxf(0.0, th - 0.14) * 5.8)
			var hum := (sin(TAU * 110.0 * th) * 0.48 + sin(TAU * 220.0 * th) * 0.24 + sin(TAU * 330.0 * th) * 0.08) * hum_env

			var sw_f := lerpf(520.0, 740.0, clampf(th / 0.22, 0.0, 1.0))
			swell_ph += TAU * sw_f * dt
			var sw_env := sin(clampf(th / 0.25, 0.0, 1.0) * PI) * 0.22
			var warm_swell := (sin(swell_ph) * 0.80 + sin(swell_ph * 2.0) * 0.20) * sw_env
			s += hum + warm_swell

		out[i] = s

	return _pack_mono_wav(out, 0.54, 1.5, 36.0, 3400.0)


static func synth_diag_ok(step_idx: int) -> AudioStreamWAV:
	## 68 ms: soft terminal relay micro-tick + warm pentatonic triangle chime (C5 -> D5 -> E5 -> G5).
	var idx := clampi(step_idx, 0, DIAG_FREQS.size() - 1)
	var freq := DIAG_FREQS[idx]
	var dur_s := 0.068
	var n := int(roundf(dur_s * float(SAMPLE_RATE)))
	var out := PackedFloat32Array()
	out.resize(n)

	var dt := 1.0 / float(SAMPLE_RATE)
	var rng_st: Array[int] = [202601 + idx * 97]
	var n_lp := 0.0

	for i in range(n):
		var t := float(i) * dt
		var s := 0.0
		# Soft terminal relay micro-tick (0..7 ms)
		if t < 0.009:
			var wn := _det_noise(rng_st)
			n_lp += 0.26 * (wn - n_lp)
			s += (sin(TAU * (920.0 + float(idx) * 65.0) * t) * 0.45 + n_lp * 0.35) * exp(-t * 360.0) * 0.30
		# Warm filtered chime (1.5..68 ms)
		if t >= 0.0015:
			var tc := t - 0.0015
			var env := (1.0 - exp(-tc * 420.0)) * exp(-tc * 38.0)
			var ph := TAU * freq * tc
			var chime := (_soft_tri(ph) * 0.82 + sin(ph * 2.0) * 0.16 * exp(-tc * 55.0)) * env
			s += chime
		out[i] = s

	return _pack_mono_wav(out, 0.38, 1.5, 14.0, 3300.0)


static func synth_meter_tick(tick_idx: int = 0) -> AudioStreamWAV:
	## 26 ms: soft damped wood/plastic micro-detent for progress segments.
	var dur_s := 0.026
	var n := int(roundf(dur_s * float(SAMPLE_RATE)))
	var out := PackedFloat32Array()
	out.resize(n)

	var dt := 1.0 / float(SAMPLE_RATE)
	var base_f := 680.0 + float(clampi(tick_idx, 0, 8)) * 42.0
	var ph := 0.0
	for i in range(n):
		var t := float(i) * dt
		var f := lerpf(base_f * 1.18, base_f * 0.82, clampf(t / 0.012, 0.0, 1.0))
		ph += TAU * f * dt
		var env := (1.0 - exp(-t * 950.0)) * exp(-t * 210.0)
		var tap := (_soft_tri(ph) * 0.72 + sin(TAU * (base_f * 2.1) * t) * 0.28 * exp(-t * 320.0)) * env
		out[i] = tap

	return _pack_mono_wav(out, 0.16, 1.0, 7.0, 2800.0)


static func synth_raster_reveal() -> AudioStreamWAV:
	## 880 ms: G5->C6 data-latch double chirp + cascading C5-E5-G5-A5-C6-D6 phosphor bell shimmer + warm BP sweep (580->1680 Hz).
	var dur_s := 0.880
	var n := int(roundf(dur_s * float(SAMPLE_RATE)))
	var out := PackedFloat32Array()
	out.resize(n)

	var dt := 1.0 / float(SAMPLE_RATE)
	var rng_st: Array[int] = [19991231]
	# State-variable filter for smooth velvety sweeping band-pass (580 -> 1680 Hz)
	var svf_low := 0.0
	var svf_band := 0.0

	for i in range(n):
		var t := float(i) * dt
		var s := 0.0

		# 1. Crisp data-latch double micro-chirp (G5 at 0ms -> C6 at 34ms)
		if t < 0.055:
			var e1 := (1.0 - exp(-t * 500.0)) * exp(-t * 82.0)
			s += _soft_tri(TAU * 783.99 * t) * e1 * 0.34
		if t >= 0.034 and t < 0.115:
			var t2 := t - 0.034
			var e2 := (1.0 - exp(-t2 * 500.0)) * exp(-t2 * 64.0)
			s += (_soft_tri(TAU * 1046.50 * t2) * 0.80 + sin(TAU * 2093.0 * t2) * 0.15) * e2 * 0.38

		# 2. Cascading pentatonic phosphor bell/glass grains (C5 E5 G5 A5 C6 D6)
		for gi in range(REVEAL_GRAIN_FREQS.size()):
			var t0 := 0.068 + float(gi) * 0.102
			if t >= t0:
				var tg := t - t0
				if tg < 0.34:
					var gf := REVEAL_GRAIN_FREQS[gi]
					var g_env := (1.0 - exp(-tg * 180.0)) * exp(-tg * 9.5)
					var g_ph := TAU * gf * tg
					var bell := (
						sin(g_ph) * 0.72
						+ sin(g_ph * 2.0) * 0.20 * exp(-tg * 14.0)
						+ sin(g_ph * 3.0) * 0.07 * exp(-tg * 26.0)
					)
					s += bell * g_env * 0.24

		# 3. Velvety band-passed phosphor raster sweep (580 Hz -> 1680 Hz)
		if t >= 0.035 and t < 0.855:
			var ts_u := clampf((t - 0.035) / 0.80, 0.0, 1.0)
			var sweep_hz := lerpf(580.0, 1680.0, 1.0 - (1.0 - ts_u) * (1.0 - ts_u))
			var f_coef := 2.0 * sin(PI * minf(sweep_hz, 3600.0) / float(SAMPLE_RATE))
			var q_damp := 0.42
			var wn := _det_noise(rng_st)
			var svf_high := wn - svf_low - q_damp * svf_band
			svf_band += f_coef * svf_high
			svf_low += f_coef * svf_band
			var sweep_env := sin(ts_u * PI) * 0.24
			s += svf_band * sweep_env

		out[i] = s

	return _pack_mono_wav(out, 0.52, 4.0, 72.0, 3650.0)


static func synth_vista_bloom() -> AudioStreamWAV:
	## 700 ms: soft optical air expansion whoosh (220->720->340 Hz) + warm Cmaj9 electric-piano/marimba chord + subtle UI settle click at 420 ms.
	var dur_s := 0.700
	var n := int(roundf(dur_s * float(SAMPLE_RATE)))
	var out := PackedFloat32Array()
	out.resize(n)

	var dt := 1.0 / float(SAMPLE_RATE)
	var rng_st: Array[int] = [20261229]
	var svf_low := 0.0
	var svf_band := 0.0
	var settle_ph := 0.0

	for i in range(n):
		var t := float(i) * dt
		var s := 0.0

		# 1. Soft optical/air expansion whoosh (220 -> 720 -> 340 Hz)
		if t < 0.50:
			var wu := clampf(t / 0.48, 0.0, 1.0)
			var w_hz := lerpf(220.0, 720.0, wu * 2.0) if wu < 0.5 else lerpf(720.0, 340.0, (wu - 0.5) * 2.0)
			var f_coef := 2.0 * sin(PI * w_hz / float(SAMPLE_RATE))
			var q_damp := 0.62
			var wn := _det_noise(rng_st)
			var svf_high := wn - svf_low - q_damp * svf_band
			svf_band += f_coef * svf_high
			svf_low += f_coef * svf_band
			var whoosh_env := sin(wu * PI) * (1.0 - wu * 0.30) * 0.30
			s += svf_band * whoosh_env

		# 2. Warm MaiValley Cmaj9 arrival chord (gentle 13 ms strum roll, Rhodes/marimba-bell timbre)
		var chord_weights := [0.30, 0.24, 0.19, 0.18, 0.21]
		for ci in range(BLOOM_CHORD_FREQS.size()):
			var t0 := 0.028 + float(ci) * 0.013
			if t >= t0:
				var tc := t - t0
				var cf := BLOOM_CHORD_FREQS[ci]
				var env := (1.0 - exp(-tc * 115.0)) * exp(-tc * 4.4)
				var ph := TAU * cf * tc
				var voice := (
					sin(ph) * 0.74
					+ sin(ph * 2.0) * 0.20 * exp(-tc * 9.0)
					+ sin(ph * 3.0) * 0.06 * exp(-tc * 22.0)
				)
				s += voice * env * float(chord_weights[ci])

		# 3. Subtle mechanical UI settle click at t = 420 ms when _settled_layer glides in
		if t >= 0.420 and t < 0.455:
			var ts_c := t - 0.420
			var cf_s := lerpf(380.0, 260.0, clampf(ts_c / 0.018, 0.0, 1.0))
			settle_ph += TAU * cf_s * dt
			var settle_env := (1.0 - exp(-ts_c * 700.0)) * exp(-ts_c * 170.0)
			s += (_soft_tri(settle_ph) * 0.65 + sin(TAU * 1240.0 * ts_c) * 0.25 * exp(-ts_c * 240.0)) * settle_env * 0.22

		out[i] = s

	return _pack_mono_wav(out, 0.60, 6.0, 88.0, 3550.0)


# =============================================================================
# Offline Exact RIFF/WAV Mix Renderer (for Video QA & Audio Inspection)
# =============================================================================
static func _mix_wav_into(acc: PackedFloat32Array, wav: AudioStreamWAV, start_s: float, gain_db: float) -> void:
	if wav == null or wav.data.is_empty():
		return
	var gain := db_to_linear(gain_db)
	var start_idx := int(roundf(start_s * float(SAMPLE_RATE)))
	var sample_cnt := wav.data.size() / 2
	var acc_len := acc.size()
	for i in range(sample_cnt):
		var dst := start_idx + i
		if dst < 0 or dst >= acc_len:
			continue
		var v := float(wav.data.decode_s16(i * 2)) / 32767.0
		acc[dst] += v * gain


static func render_boot_sequence_wav_bytes(total_dur_s: float = 4.0) -> PackedByteArray:
	## Renders the exact 4.0s 44.1 kHz 16-bit mono RIFF/WAVE mix of all IsleBootAudio cues
	## at their exact IsleTitleScreen boot timestamps (0.00s .. 2.90s + clean tail to 4.00s).
	var total_n := int(roundf(maxf(3.2, total_dur_s) * float(SAMPLE_RATE)))
	var acc := PackedFloat32Array()
	acc.resize(total_n)

	_mix_wav_into(acc, get_cached_cue("power_on"), 0.00, float(CUE_GAIN_DB["power_on"]))
	var diag_ts := [0.08, 0.30, 0.54, 0.78]
	for i in range(diag_ts.size()):
		_mix_wav_into(acc, get_cached_cue("diag_ok_%d" % i), float(diag_ts[i]), float(CUE_GAIN_DB["diag_ok"]))
	var meter_ts := [0.86, 0.96, 1.06, 1.16]
	for mi in range(meter_ts.size()):
		_mix_wav_into(acc, get_cached_cue("meter_tick_%d" % mi), float(meter_ts[mi]), float(CUE_GAIN_DB["meter_tick"]))
	_mix_wav_into(acc, get_cached_cue("raster_reveal"), 1.30, float(CUE_GAIN_DB["raster_reveal"]))
	_mix_wav_into(acc, get_cached_cue("vista_bloom"), 2.20, float(CUE_GAIN_DB["vista_bloom"]))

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

	for i in range(total_n):
		# Soft limiter (tanh) prevents any clipping while staying transparent below 0.75
		var x := acc[i]
		var limited := tanh(x * 1.05) / 1.05 if absf(x) > 0.65 else x
		var pcm_v := clampi(int(roundf(limited * 32767.0)), -32767, 32767)
		out.encode_s16(44 + i * 2, pcm_v)
	return out
