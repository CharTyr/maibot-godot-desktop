extends RefCounted
class_name ValleyToyboxSfx
## Mai Valley Nintendo Edition · Procedural 16-bit 22,050 Hz Spatial Toybox Foley & Playable Instrument Synth
## Synthesizes tactile wooden knocks, pentatonic piano/gramophone/radio melodies, brass lamp pull-chains,
## linen curtain swishes, ember crackles, water stone-plops, leaf rustles, apple marimba bounces,
## crop plucks, celesta cooking chimes, and character-keyed hop bells with zero external audio dependencies.

const UI = preload("res://scripts/valley_pocket_ui_theme.gd")

const SAMPLE_RATE: int = 22050
const PENTATONIC_HZ: Array[float] = [
	523.25, # C5
	587.33, # D5
	659.25, # E5
	783.99, # G5
	880.00, # A5
	1046.50, # C6
	1174.66, # D6
	1318.51, # E6
]

const MELODY_PHRASES: Array[int] = [0, 2, 3, 4, 5, 4, 3, 2, 1, 2, 4, 3, 0, 1, 2, 0]

static var _wav_cache: Dictionary = {}
static var _players: Array[AudioStreamPlayer] = []
static var _ring_idx: int = 0
static var _melody_step: int = 0
static var _last_play_ms: Dictionary = {}


static func play(kind: String, ctx: Node, pitch_jitter: float = 0.04, vol_offset_db: float = 0.0) -> void:
	if ctx == null or not ctx.is_inside_tree() or not UI._is_audio_enabled(ctx):
		return
	var now_ms: int = Time.get_ticks_msec()
	var prev_ms: int = int(_last_play_ms.get(kind, -999))
	if now_ms - prev_ms < 28:
		return
	_last_play_ms[kind] = now_ms

	if not _wav_cache.has(kind):
		_wav_cache[kind] = _build_toybox_wav(kind)

	var pl: AudioStreamPlayer = _acquire_player(ctx.get_tree().root)
	if pl == null:
		return
	pl.stream = _wav_cache[kind]
	if pitch_jitter > 0.001:
		var h: float = fposmod(sin(float(now_ms) * 0.0713) * 43758.5453, 1.0)
		pl.pitch_scale = 1.0 + (h * 2.0 - 1.0) * pitch_jitter
	else:
		pl.pitch_scale = 1.0
	pl.volume_db = -14.0 + vol_offset_db
	pl.play()


static func play_instrument_note(block_id: String, ctx: Node) -> void:
	if ctx == null or not ctx.is_inside_tree() or not UI._is_audio_enabled(ctx):
		return
	var note_idx: int = MELODY_PHRASES[_melody_step % MELODY_PHRASES.size()]
	_melody_step += 1
	var bid: String = block_id.to_lower()
	var timbre: String = "piano"
	if "gramophone" in bid:
		timbre = "gramophone"
	elif "radio" in bid:
		timbre = "radio"
	var cache_key: String = "inst:%s:%d" % [timbre, note_idx]
	if not _wav_cache.has(cache_key):
		_wav_cache[cache_key] = _build_instrument_note_wav(timbre, PENTATONIC_HZ[note_idx])
	var pl: AudioStreamPlayer = _acquire_player(ctx.get_tree().root)
	if pl == null:
		return
	pl.stream = _wav_cache[cache_key]
	pl.pitch_scale = 1.0
	pl.volume_db = -12.5
	pl.play()


static func play_resident_chirp(char_id: String, ctx: Node) -> void:
	if ctx == null or not ctx.is_inside_tree() or not UI._is_audio_enabled(ctx):
		return
	var h: int = absi(char_id.to_lower().hash()) % PENTATONIC_HZ.size()
	var cache_key: String = "chirp:%d" % h
	if not _wav_cache.has(cache_key):
		_wav_cache[cache_key] = _build_chirp_wav(PENTATONIC_HZ[h])
	var pl: AudioStreamPlayer = _acquire_player(ctx.get_tree().root)
	if pl == null:
		return
	pl.stream = _wav_cache[cache_key]
	pl.pitch_scale = 1.0
	pl.volume_db = -15.0
	pl.play()


static func play_asset_interaction_sfx(block_id: String, tags: Array, new_state: Dictionary, ctx: Node) -> void:
	var bid: String = block_id.to_lower()
	if tags.has("musical") or "piano" in bid or "gramophone" in bid or "radio" in bid:
		if bool(new_state.get("playing", true)):
			play_instrument_note(bid, ctx)
		else:
			play("lamp_off", ctx, 0.02, -2.0)
		return
	if tags.has("lighting") or "lamp" in bid or "lantern" in bid or "sconce" in bid:
		play("lamp_on" if bool(new_state.get("powered", true)) else "lamp_off", ctx, 0.03)
		return
	if "curtain" in bid or "window" in bid or new_state.has("open"):
		play("curtain_open" if bool(new_state.get("open", true)) else "curtain_close", ctx, 0.03)
		return
	if tags.has("thermal") or "hearth" in bid or "campfire" in bid or "stove" in bid:
		play("hearth_on" if bool(new_state.get("active_heat", new_state.get("powered", true))) else "lamp_off", ctx, 0.04)
		return
	play("furniture_pop", ctx, 0.06)


static func _acquire_player(root_vp: Window) -> AudioStreamPlayer:
	if root_vp == null:
		return null
	var valid: Array[AudioStreamPlayer] = []
	for p in _players:
		if is_instance_valid(p) and p.is_inside_tree():
			valid.append(p)
	_players = valid
	if _players.is_empty():
		for idx in range(6):
			var pl := AudioStreamPlayer.new()
			pl.name = "ValleyToyboxSfx_%d" % idx
			pl.volume_db = -14.0
			root_vp.add_child(pl)
			_players.append(pl)
	var chosen: AudioStreamPlayer = _players[_ring_idx % _players.size()]
	_ring_idx += 1
	return chosen


static func _noise_at(i: int) -> float:
	var n: int = (i * 1103515245 + 12345) & 0x7FFFFFFF
	return (float(n % 65536) / 32768.0) - 1.0


static func _pack_pcm(samples: PackedFloat32Array) -> AudioStreamWAV:
	var count: int = samples.size()
	var pcm := PackedByteArray()
	pcm.resize(count * 2)
	for i in range(count):
		var q: int = clampi(int(roundf(samples[i] * 32767.0)), -32767, 32767)
		var u: int = q & 0xFFFF
		pcm[i * 2] = u & 0xFF
		pcm[i * 2 + 1] = (u >> 8) & 0xFF
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	wav.data = pcm
	return wav


static func _build_instrument_note_wav(timbre: String, freq: float) -> AudioStreamWAV:
	var dur: float = 0.34 if timbre != "radio" else 0.24
	var n: int = int(float(SAMPLE_RATE) * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var s: float = 0.0
		if timbre == "piano":
			var env: float = exp(-t * 9.5) * minf(1.0, t * 420.0)
			var hammer: float = exp(-t * 95.0) * sin(TAU * freq * 4.0 * t) * 0.14
			s = (sin(TAU * freq * t) * 0.65 + sin(TAU * freq * 2.0 * t) * 0.22 + sin(TAU * freq * 3.0 * t) * 0.08) * env + hammer
		elif timbre == "gramophone":
			var vib: float = 1.0 + 0.0045 * sin(TAU * 5.8 * t)
			var env_g: float = exp(-t * 6.8) * minf(1.0, t * 180.0)
			var crackle: float = 0.025 if ((i * 7919) % 997 == 0) else 0.0
			s = (sin(TAU * freq * vib * t) * 0.55 + sin(TAU * freq * 1.5 * vib * t) * 0.24 + sin(TAU * freq * 2.0 * vib * t) * 0.16) * env_g + crackle
		else:
			var env_r: float = exp(-t * 14.0) * minf(1.0, t * 350.0)
			s = (asin(sin(TAU * freq * t)) * (2.0 / PI) * 0.55 + sin(TAU * freq * 2.0 * t) * 0.20) * env_r
		buf[i] = clampf(s * 0.44, -0.95, 0.95)
	return _pack_pcm(buf)


static func _build_chirp_wav(base_hz: float) -> AudioStreamWAV:
	var dur: float = 0.095
	var n: int = int(float(SAMPLE_RATE) * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var f: float = lerpf(base_hz * 0.86, base_hz * 1.18, clampf(t / dur, 0.0, 1.0))
		var env: float = sin(clampf(t / dur, 0.0, 1.0) * PI) * exp(-t * 18.0)
		buf[i] = (sin(TAU * f * t) * 0.72 + sin(TAU * f * 2.0 * t) * 0.20) * env * 0.36
	return _pack_pcm(buf)


static func _build_toybox_wav(kind: String) -> AudioStreamWAV:
	var dur: float = 0.11
	match kind:
		"lamp_on", "lamp_off":
			dur = 0.055
		"curtain_open", "curtain_close":
			dur = 0.140
		"hearth_on":
			dur = 0.180
		"furniture_pop":
			dur = 0.075
		"tree_rustle":
			dur = 0.155
		"apple_drop":
			dur = 0.195
		"water_plop":
			dur = 0.135
		"crop_pluck":
			dur = 0.095
		"water_pour":
			dur = 0.175
		"cook_chime":
			dur = 0.320
		"door_step":
			dur = 0.085
	var n: int = int(float(SAMPLE_RATE) * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var lp: float = 0.0
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var wn: float = _noise_at(i)
		var s: float = 0.0
		match kind:
			"lamp_on":
				var t2: float = maxf(0.0, t - 0.022)
				s = sin(TAU * 1420.0 * t) * exp(-t * 180.0) * 0.35
				if t >= 0.022:
					s += sin(TAU * 2120.0 * t2) * exp(-t2 * 165.0) * 0.42
			"lamp_off":
				var t2_o: float = maxf(0.0, t - 0.022)
				s = sin(TAU * 1820.0 * t) * exp(-t * 180.0) * 0.35
				if t >= 0.022:
					s += sin(TAU * 1180.0 * t2_o) * exp(-t2_o * 165.0) * 0.38
			"curtain_open", "curtain_close":
				var alpha: float = 0.24 if kind == "curtain_open" else 0.16
				lp = lp + alpha * (wn - lp)
				var env_c: float = sin(clampf(t / dur, 0.0, 1.0) * PI) * exp(-t * 8.0)
				s = lp * env_c * 0.48
			"hearth_on":
				lp = lp + 0.09 * (wn - lp)
				var pop1: float = sin(TAU * 240.0 * t) * exp(-t * 48.0) * 0.45
				var pop2: float = sin(TAU * 520.0 * maxf(0.0, t - 0.06)) * exp(-maxf(0.0, t - 0.06) * 85.0) * (0.35 if t >= 0.06 else 0.0)
				s = pop1 + pop2 + lp * exp(-t * 10.0) * 0.32
			"furniture_pop":
				var f_p: float = lerpf(285.0, 470.0, clampf(t / dur, 0.0, 1.0))
				s = (sin(TAU * f_p * t) + 0.28 * sin(TAU * f_p * 2.3 * t)) * exp(-t * 58.0) * 0.38
			"tree_rustle":
				lp = lp + 0.34 * (wn - lp)
				var burst1: float = exp(-pow((t - 0.03) / 0.028, 2.0))
				var burst2: float = exp(-pow((t - 0.095) / 0.034, 2.0)) * 0.82
				s = (wn * 0.35 + lp * 0.65) * (burst1 + burst2) * 0.36
			"apple_drop":
				s = sin(TAU * 390.0 * t) * exp(-t * 55.0) * 0.42
				if t >= 0.095:
					var tb: float = t - 0.095
					s += sin(TAU * 515.0 * tb) * exp(-tb * 68.0) * 0.34
			"water_plop":
				var f_w: float = 410.0 + 620.0 * clampf(t / 0.095, 0.0, 1.0) * clampf(t / 0.095, 0.0, 1.0)
				var env_w: float = sin(clampf(t / dur, 0.0, 1.0) * PI) * exp(-t * 22.0)
				s = sin(TAU * f_w * t) * env_w * 0.44
			"crop_pluck":
				var f_cp: float = lerpf(320.0, 790.0, clampf(t / 0.065, 0.0, 1.0))
				s = (sin(TAU * f_cp * t) + 0.3 * sin(TAU * f_cp * 2.0 * t)) * exp(-t * 42.0) * 0.40
			"water_pour":
				lp = lp + 0.28 * (wn - lp)
				var ripple_mod: float = 0.72 + 0.28 * sin(TAU * 26.0 * t)
				s = (lp * 0.65 + sin(TAU * (620.0 + 90.0 * sin(TAU * 17.0 * t)) * t) * 0.14) * ripple_mod * sin(clampf(t / dur, 0.0, 1.0) * PI) * 0.38
			"cook_chime":
				var n1: float = 659.25
				var n2: float = 830.61
				var n3: float = 987.77
				var fn: float = n1 if t < 0.085 else (n2 if t < 0.170 else n3)
				var lt: float = t if t < 0.085 else ((t - 0.085) if t < 0.170 else (t - 0.170))
				s = (sin(TAU * fn * t) + 0.30 * sin(TAU * fn * 2.0 * t)) * exp(-lt * 22.0) * 0.38
			"door_step":
				s = (sin(TAU * 195.0 * t) * exp(-t * 72.0) * 0.46 + wn * exp(-t * 140.0) * 0.18)
		buf[i] = clampf(s, -0.95, 0.95)
	return _pack_pcm(buf)
