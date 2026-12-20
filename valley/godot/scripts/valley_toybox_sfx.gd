extends RefCounted
class_name ValleyToyboxSfx
## Mai Valley · Gentle Warm Procedural Toybox Foley & Felt-Kalimba Synth
## Uses phase-integrated oscillators, smooth cosine/exponential envelopes (zero digital pops),
## mellow Nintendo-style wooden/felt voicing, camera-focus 3D distance attenuation,
## and per-kind cooldown throttling routed through the SFX velvet LPF & compressor bus.

const UI = preload("res://scripts/valley_pocket_ui_theme.gd")

const SAMPLE_RATE: int = 44100
# Warm felt-kalimba C4–E5 pentatonic scale (1 octave lower than piercing C5–E6)
const PENTATONIC_HZ: Array[float] = [
	261.63, # C4
	293.66, # D4
	329.63, # E4
	392.00, # G4
	440.00, # A4
	523.25, # C5
	587.33, # D5
	659.25, # E5
]

const MELODY_PHRASES: Array[int] = [0, 2, 3, 4, 5, 4, 3, 2, 1, 2, 4, 3, 0, 1, 2, 0]

static var _wav_cache: Dictionary = {}
static var _players: Array[AudioStreamPlayer] = []
static var _footstep_players: Array[AudioStreamPlayer] = []
static var _ring_idx: int = 0
static var _footstep_ring_idx: int = 0
static var _footstep_variant_seq: int = 0
static var _melody_step: int = 0
static var _last_play_ms: Dictionary = {}
static var _last_footstep_event: Dictionary = {}

const VALID_FOOTSTEP_SURFACES: Array[String] = [
	"grass", "dirt", "sand", "wet_sand", "stone", "brick",
	"wood", "dock_wood", "rug", "mat", "tile", "snow", "swim"
]


static func resolve_listener_world_pos(ctx: Node) -> Vector3:
	## Resolves the active companion camera focus position so off-screen autonomous foley
	## attenuates naturally with distance instead of playing unattenuated in the user's ear.
	if ctx == null or not ctx.is_inside_tree():
		return Vector3.INF
	var root_vp: Window = ctx.get_tree().root
	if root_vp == null:
		return Vector3.INF
	for ch in root_vp.get_children():
		var ik: Variant = ch.get("isle_kernel")
		if ik != null and is_instance_valid(ik) and bool(ch.get("isle_mode_active")):
			var in_st: Variant = ik.get("interior_stage")
			if in_st != null and is_instance_valid(in_st) and bool(in_st.get("is_active")):
				var pa_in: Variant = ik.get("player_actor")
				if pa_in != null and is_instance_valid(pa_in):
					return pa_in.get("current_anchor_pos") as Vector3
				return Vector3.ZERO
			var cr: Variant = ik.get("camera_rig")
			if cr != null and is_instance_valid(cr) and cr.get("locked_target_pos") is Vector3:
				return cr.get("locked_target_pos") as Vector3
			var pa: Variant = ik.get("player_actor")
			if pa != null and is_instance_valid(pa) and pa.get("current_anchor_pos") is Vector3:
				return pa.get("current_anchor_pos") as Vector3
		if ch.get("cam_target_pos") is Vector3:
			return ch.get("cam_target_pos") as Vector3
	return Vector3.INF


static func compute_spatial_atten_db(world_pos: Vector3, ctx: Node, near_m: float = 4.5, far_m: float = 22.0) -> float:
	## Returns 0.0 dB within near_m, smooth natural rolloff down to -20.0 dB at far_m,
	## and -999.0 beyond far_m so distant off-screen actions stay peacefully silent.
	if not world_pos.is_finite():
		return 0.0
	var listener := resolve_listener_world_pos(ctx)
	if not listener.is_finite():
		return 0.0
	var dist := Vector2(world_pos.x - listener.x, world_pos.z - listener.z).length()
	if dist <= near_m:
		return 0.0
	if dist >= far_m:
		return -999.0
	var u := clampf((dist - near_m) / maxf(0.1, far_m - near_m), 0.0, 1.0)
	var smooth_u := u * u * (3.0 - 2.0 * u)
	return lerpf(0.0, -20.0, smooth_u)


static func play(
	kind: String,
	ctx: Node,
	pitch_jitter: float = 0.03,
	vol_offset_db: float = 0.0,
	pitch_scale_override: float = -1.0,
	world_pos: Vector3 = Vector3.INF
) -> void:
	if ctx == null or not ctx.is_inside_tree() or not UI._is_audio_enabled(ctx):
		return
	var spatial_db := compute_spatial_atten_db(world_pos, ctx)
	if spatial_db <= -900.0:
		return
	var now_ms: int = Time.get_ticks_msec()
	var prev_ms: int = int(_last_play_ms.get(kind, -999))
	var min_gap_ms: int = 45 if pitch_scale_override > 0.0 else 95
	if now_ms - prev_ms < min_gap_ms:
		return
	_last_play_ms[kind] = now_ms

	UI.ensure_audio_buses()
	if not _wav_cache.has(kind):
		_wav_cache[kind] = _build_toybox_wav(kind)

	var pl: AudioStreamPlayer = _acquire_player(ctx.get_tree().root)
	if pl == null:
		return
	pl.bus = "SFX"
	pl.stream = _wav_cache[kind]
	if pitch_scale_override > 0.05:
		pl.pitch_scale = clampf(pitch_scale_override, 0.5, 2.2)
	elif pitch_jitter > 0.001:
		var h: float = fposmod(sin(float(now_ms) * 0.0713) * 43758.5453, 1.0)
		pl.pitch_scale = 1.0 + (h * 2.0 - 1.0) * pitch_jitter
	else:
		pl.pitch_scale = 1.0
	pl.volume_db = -11.5 + vol_offset_db + spatial_db
	pl.play()


static func get_last_footstep_event() -> Dictionary:
	return _last_footstep_event.duplicate(true)


static func resolve_camera_lateral_offset(world_pos: Vector3, ctx: Node) -> float:
	## Signed lateral screen-space meters relative to camera focus & yaw (<0 left, >0 right).
	if not world_pos.is_finite() or ctx == null or not ctx.is_inside_tree():
		return 0.0
	var listener := resolve_listener_world_pos(ctx)
	if not listener.is_finite():
		return 0.0
	var yaw_deg := 0.0
	var root_vp: Window = ctx.get_tree().root
	if root_vp != null:
		for ch in root_vp.get_children():
			if ch.get("cam_yaw_deg") is float:
				yaw_deg = float(ch.get("cam_yaw_deg"))
				break
			var ik: Variant = ch.get("isle_kernel")
			if ik != null and is_instance_valid(ik) and ik.get("camera_rig") != null:
				var cr: Variant = ik.get("camera_rig")
				if cr.get("current_yaw_offset_deg") is float:
					yaw_deg = float(cr.get("current_yaw_offset_deg"))
				break
	var yaw_r := deg_to_rad(yaw_deg)
	var right_xz := Vector2(cos(yaw_r), -sin(yaw_r))
	return Vector2(world_pos.x - listener.x, world_pos.z - listener.z).dot(right_xz)


static func play_footstep(surface: String, ctx: Node) -> void:
	play_footstep_at(surface, Vector3.INF, ctx)


static func play_footstep_at(
	surface: String,
	world_pos: Vector3,
	ctx: Node,
	is_right_foot: bool = false,
	run_ratio: float = 0.45,
	is_sneaking: bool = false,
	is_wet: bool = false,
	has_foliage: bool = false,
	is_landing: bool = false,
	ignore_cooldown: bool = false
) -> void:
	var clean_surf := surface if VALID_FOOTSTEP_SURFACES.has(surface) else "grass"
	if clean_surf == "swim":
		is_wet = false
		has_foliage = false
	# Tighter 18.0m camera radius for footsteps (11.5m when window is unfocused as background white noise)
	var far_r: float = 11.5 if UI.is_background_companion_mode() else 18.0
	var spatial_db := compute_spatial_atten_db(world_pos, ctx, 4.2, far_r) if (ctx != null and ctx.is_inside_tree()) else 0.0
	if spatial_db <= -900.0:
		return
	# Per-actor anti-double-trigger guard (90 ms easily passes 187 ms sprint cadence & never collides across residents!)
	var actor_key := "__step_%d__" % (ctx.get_instance_id() if ctx != null else 0)
	var now_ms: int = Time.get_ticks_msec()
	if not ignore_cooldown and not is_landing and (now_ms - int(_last_play_ms.get(actor_key, -999)) < 90):
		return
	_last_play_ms[actor_key] = now_ms

	_footstep_variant_seq = (_footstep_variant_seq + 1) & 0x7FFFFFFF
	var v_idx: int = _footstep_variant_seq % 4
	var cache_key := "fstep:%s:%d:%d:%d:%d" % [
		clean_surf,
		v_idx,
		1 if is_right_foot else 0,
		1 if is_wet else 0,
		1 if has_foliage else 0
	]
	if not _wav_cache.has(cache_key):
		_wav_cache[cache_key] = _build_footstep_wav(clean_surf, v_idx, is_right_foot, is_wet, has_foliage)

	# Dynamics: sneaking is extra hushed (-5.5 dB), walking is warm ASMR (-13.2 dB), running adds brisk presence (+2.2 dB), landing (+2.6 dB)
	var gait_db := 0.0
	if is_landing:
		gait_db = 2.6
	elif is_sneaking:
		gait_db = -5.5
	else:
		gait_db = lerpf(-1.2, 2.2, clampf(run_ratio, 0.0, 1.0))
	var final_db := -13.2 + gait_db + spatial_db

	# Subtle L/R foot pitch weight + organic micro-jitter
	var foot_bias := 1.022 if is_right_foot else 0.980
	if is_landing:
		foot_bias = 0.945
	elif is_sneaking:
		foot_bias *= 0.955
	var jitter_h := fposmod(sin(float(now_ms) * 0.0617 + float(_footstep_variant_seq) * 1.73) * 43758.5453, 1.0)
	var final_pitch := clampf(foot_bias * (1.0 + (jitter_h * 2.0 - 1.0) * 0.035), 0.78, 1.25)

	var lat_m := resolve_camera_lateral_offset(world_pos, ctx)
	var target_bus := "SFX"
	if lat_m < -1.65:
		target_bus = "SFXStepL"
	elif lat_m > 1.65:
		target_bus = "SFXStepR"

	_last_footstep_event = {
		"surface": clean_surf,
		"wet": is_wet,
		"foliage": has_foliage,
		"right_foot": is_right_foot,
		"landing": is_landing,
		"sneaking": is_sneaking,
		"run_ratio": run_ratio,
		"volume_db": final_db,
		"pitch_scale": final_pitch,
		"bus": target_bus,
		"cache_key": cache_key,
	}

	if ctx == null or not ctx.is_inside_tree() or not UI._is_audio_enabled(ctx):
		return
	UI.ensure_audio_buses()
	var pl: AudioStreamPlayer = _acquire_footstep_player(ctx.get_tree().root)
	if pl == null:
		return
	pl.bus = target_bus if AudioServer.get_bus_index(target_bus) >= 0 else "SFX"
	pl.stream = _wav_cache[cache_key]
	pl.pitch_scale = final_pitch
	pl.volume_db = final_db
	pl.play()


static func play_instrument_note(
	block_id: String,
	ctx: Node,
	world_pos: Vector3 = Vector3.INF,
	vol_offset_db: float = 0.0
) -> void:
	if ctx == null or not ctx.is_inside_tree() or not UI._is_audio_enabled(ctx):
		return
	var spatial_db := compute_spatial_atten_db(world_pos, ctx, 4.5, 21.0)
	if spatial_db <= -900.0:
		return
	var total_offset_db := vol_offset_db + spatial_db
	var now_ms: int = Time.get_ticks_msec()
	if now_ms - int(_last_play_ms.get("__inst__", -999)) < 145:
		return
	_last_play_ms["__inst__"] = now_ms

	UI.ensure_audio_buses()
	var note_idx: int = MELODY_PHRASES[_melody_step % MELODY_PHRASES.size()]
	_melody_step += 1
	var bid: String = block_id.to_lower()
	if "guitar" in bid or "ukulele" in bid or "harp" in bid or "lute" in bid or "banjo" in bid:
		play_acoustic_guitar_note(PENTATONIC_HZ[note_idx], 0.48, note_idx <= 1, ctx, total_offset_db)
		return
	if "marimba" in bid or "xylophone" in bid or "kalimba" in bid:
		play_gyroid_percussion("marimba", PENTATONIC_HZ[note_idx], ctx, total_offset_db)
		return
	if "drum" in bid or "bongo" in bid or "taiko" in bid:
		play_gyroid_percussion("bass_drum" if (note_idx % 2 == 0) else "woodblock", PENTATONIC_HZ[note_idx] * 0.55, ctx, total_offset_db)
		return
	if "flute" in bid or "ocarina" in bid or "panpipe" in bid:
		play_gyroid_percussion("ocarina_hoot", PENTATONIC_HZ[note_idx], ctx, total_offset_db)
		return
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
	pl.bus = "SFX"
	pl.stream = _wav_cache[cache_key]
	pl.pitch_scale = 1.0
	pl.volume_db = -10.5 + total_offset_db
	pl.play()


static func play_resident_chirp(char_id: String, ctx: Node) -> void:
	if ctx == null or not ctx.is_inside_tree() or not UI._is_audio_enabled(ctx):
		return
	var now_ms: int = Time.get_ticks_msec()
	if now_ms - int(_last_play_ms.get("__chirp__", -999)) < 260:
		return
	_last_play_ms["__chirp__"] = now_ms

	UI.ensure_audio_buses()
	var h: int = absi(char_id.to_lower().hash()) % PENTATONIC_HZ.size()
	var cache_key: String = "chirp:%d" % h
	if not _wav_cache.has(cache_key):
		_wav_cache[cache_key] = _build_chirp_wav(PENTATONIC_HZ[h])
	var pl: AudioStreamPlayer = _acquire_player(ctx.get_tree().root)
	if pl == null:
		return
	pl.bus = "SFX"
	pl.stream = _wav_cache[cache_key]
	pl.pitch_scale = 1.0
	pl.volume_db = -12.5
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
	play("furniture_pop", ctx, 0.05)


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
			pl.bus = "SFX"
			pl.volume_db = -11.5
			root_vp.add_child(pl)
			_players.append(pl)
	var chosen: AudioStreamPlayer = _players[_ring_idx % _players.size()]
	_ring_idx += 1
	return chosen


static func _acquire_footstep_player(root_vp: Window) -> AudioStreamPlayer:
	if root_vp == null:
		return null
	var valid: Array[AudioStreamPlayer] = []
	for p in _footstep_players:
		if is_instance_valid(p) and p.is_inside_tree():
			valid.append(p)
	_footstep_players = valid
	if _footstep_players.is_empty():
		for idx in range(6):
			var pl := AudioStreamPlayer.new()
			pl.name = "ValleyFootstepSfx_%d" % idx
			pl.bus = "SFX"
			pl.volume_db = -13.2
			root_vp.add_child(pl)
			_footstep_players.append(pl)
	var chosen: AudioStreamPlayer = _footstep_players[_footstep_ring_idx % _footstep_players.size()]
	_footstep_ring_idx += 1
	return chosen


static func _build_footstep_wav(
	surface: String,
	variant_idx: int,
	is_right_foot: bool,
	is_wet: bool,
	has_foliage: bool
) -> AudioStreamWAV:
	## Physically voiced Nintendo-style ASMR footsteps across 13 distinct materials + rain film & foliage brush.
	## Every surface sits safely below 2.8 kHz (zero 3.5-4.5 kHz ear-canal harshness) with balanced tactile energy.
	var dur: float = 0.092
	match surface:
		"grass": dur = 0.096
		"dirt": dur = 0.088
		"sand": dur = 0.118
		"wet_sand": dur = 0.094
		"stone": dur = 0.068
		"brick": dur = 0.064
		"wood": dur = 0.076
		"dock_wood": dur = 0.098
		"rug": dur = 0.078
		"mat": dur = 0.086
		"tile": dur = 0.058
		"snow": dur = 0.112
		"swim": dur = 0.175
	if is_wet or has_foliage:
		dur = maxf(dur, 0.104)

	var n: int = int(float(SAMPLE_RATE) * dur)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)

	var seed_off: int = variant_idx * 9973 + (4391 if is_right_foot else 0)
	var f_mul: float = (1.025 if is_right_foot else 0.975) * (0.97 + 0.02 * float(variant_idx))
	var lp1: float = 0.0
	var lp2: float = 0.0
	var lp_slow: float = 0.0
	var out_lp1: float = 0.0
	var out_lp2: float = 0.0
	var velvet_a: float = 0.24
	match surface:
		"rug", "swim": velvet_a = 0.16
		"grass", "wood", "dock_wood": velvet_a = 0.22
		"sand", "wet_sand", "mat", "snow", "dirt": velvet_a = 0.23
		"stone", "brick", "tile": velvet_a = 0.27
	var ph1: float = 0.0
	var ph2: float = 0.0
	var ph_wet: float = 0.0

	# Deterministic micro-grain times for dirt/snow/straw texture
	var g1_t: float = 0.014 + 0.005 * float(variant_idx)
	var g2_t: float = 0.033 + 0.004 * float((variant_idx + 1) % 4)
	var g3_t: float = 0.052 + 0.005 * float((variant_idx + 2) % 4)

	for i in range(n):
		var t: float = float(i) * inv_sr
		var u: float = clampf(t / dur, 0.0, 1.0)
		var wn: float = _noise_at(i + seed_off)
		var atk: float = minf(1.0, t / (0.022 if surface == "swim" else (0.009 if surface in ["sand", "rug", "snow"] else 0.0032)))
		var rel: float = clampf((dur - t) / 0.014, 0.0, 1.0)
		var s: float = 0.0

		match surface:
			"grass":
				# Cushioned meadow turf pad (96->58 Hz) + soft dual-tuft velvet grass blade brush
				lp1 += 0.145 * (wn - lp1)
				lp2 += 0.135 * (lp1 - lp2)
				lp_slow += 0.028 * (lp2 - lp_slow)
				var bp_blade: float = lp2 - lp_slow
				var f_pad: float = lerpf(98.0, 58.0, minf(1.0, t / 0.034)) * f_mul
				ph1 += TAU * f_pad * inv_sr
				var turf_pad: float = sin(ph1) * exp(-t * 58.0) * 0.24
				var tuft_env: float = exp(-pow((t - 0.018) / 0.020, 2.0)) + 0.62 * exp(-pow((t - 0.048) / 0.026, 2.0))
				s = turf_pad + bp_blade * tuft_env * 1.65

			"dirt":
				# Firm packed earth thud (142->84 Hz) + 3 fine mineral pebble micro-grains
				lp1 += 0.22 * (wn - lp1)
				lp2 += 0.20 * (lp1 - lp2)
				lp_slow += 0.055 * (lp2 - lp_slow)
				var grit: float = lp2 - lp_slow
				var f_earth: float = lerpf(144.0, 82.0, minf(1.0, t / 0.028)) * f_mul
				ph1 += TAU * f_earth * inv_sr
				var thud: float = sin(ph1) * exp(-t * 68.0) * 0.34
				var gr_env: float = (
					exp(-pow((t - g1_t) / 0.008, 2.0))
					+ 0.78 * exp(-pow((t - g2_t) / 0.009, 2.0))
					+ 0.52 * exp(-pow((t - g3_t) / 0.010, 2.0))
				)
				s = thud + grit * gr_env * 1.95

			"sand":
				# Yielding dry beach sand sink + smooth heel-then-toe quartz grain slide
				lp1 += 0.19 * (wn - lp1)
				lp2 += 0.17 * (lp1 - lp2)
				lp_slow += 0.050 * (lp2 - lp_slow)
				var quartz: float = lp2 - lp_slow
				var f_sink: float = lerpf(86.0, 50.0, minf(1.0, t / 0.045)) * f_mul
				ph1 += TAU * f_sink * inv_sr
				var sink_pad: float = sin(ph1) * exp(-t * 42.0) * 0.17
				var slide_env: float = 0.75 * exp(-pow((t - 0.024) / 0.022, 2.0)) + 0.92 * exp(-pow((t - 0.064) / 0.032, 2.0))
				s = sink_pad + quartz * slide_env * 1.85

			"wet_sand":
				# Firm shoreline wet-sand slap + gentle upward Minnaert water-film release
				lp1 += 0.17 * (wn - lp1)
				lp2 += 0.16 * (lp1 - lp2)
				var f_slap: float = lerpf(156.0, 96.0, minf(1.0, t / 0.024)) * f_mul
				var f_film: float = lerpf(360.0, 690.0, clampf((t - 0.012) / 0.055, 0.0, 1.0)) * f_mul
				ph1 += TAU * f_slap * inv_sr
				ph2 += TAU * f_film * inv_sr
				var slap: float = sin(ph1) * exp(-t * 72.0) * 0.34
				var film: float = sin(ph2) * exp(-pow((t - 0.030) / 0.020, 2.0)) * 0.16
				s = slap + film + lp2 * exp(-t * 34.0) * 0.78

			"stone":
				# Grounded natural slate / cobble knock (inharmonic mineral modes, zero harsh click)
				lp1 += 0.23 * (wn - lp1)
				lp2 += 0.21 * (lp1 - lp2)
				var f_st1: float = 238.0 * f_mul
				var f_st2: float = 462.0 * f_mul
				s = (
					sin(TAU * f_st1 * t) * exp(-t * 88.0) * 0.32
					+ sin(TAU * f_st2 * t) * exp(-t * 124.0) * 0.19
					+ (lp1 - lp2) * exp(-t * 105.0) * 0.85
				)

			"brick":
				# Warm Town-Plaza terracotta / fired-brick paver tap (cleaner, slightly higher ceramic body than granite)
				lp1 += 0.25 * (wn - lp1)
				lp2 += 0.22 * (lp1 - lp2)
				var f_br1: float = 312.0 * f_mul
				var f_br2: float = 618.0 * f_mul
				var f_br3: float = 935.0 * f_mul
				s = (
					sin(TAU * f_br1 * t) * exp(-t * 96.0) * 0.29
					+ sin(TAU * f_br2 * t) * exp(-t * 136.0) * 0.20
					+ sin(TAU * f_br3 * t) * exp(-t * 175.0) * 0.08
					+ (lp1 - lp2) * exp(-t * 125.0) * 0.65
				)

			"wood":
				# Warm cottage oak/cedar floorboard resonance + soft leather sole tap
				lp1 += 0.15 * (wn - lp1)
				var f_wd1: float = 164.0 * f_mul
				var f_wd2: float = 308.0 * f_mul
				var f_wd3: float = 515.0 * f_mul
				s = (
					sin(TAU * f_wd1 * t) * exp(-t * 64.0) * 0.35
					+ sin(TAU * f_wd2 * t) * exp(-t * 94.0) * 0.20
					+ sin(TAU * f_wd3 * t) * exp(-t * 145.0) * 0.08
					+ lp1 * exp(-t * 98.0) * 0.38
				)

			"dock_wood":
				# Hollow harbor pier & timber bridge deck planks over water (deep 112 Hz chest + secondary board settle)
				lp1 += 0.14 * (wn - lp1)
				var f_dk1: float = 112.0 * f_mul
				var f_dk2: float = 204.0 * f_mul
				var main_plank: float = (
					sin(TAU * f_dk1 * t) * exp(-t * 46.0) * 0.36
					+ sin(TAU * f_dk2 * t) * exp(-t * 72.0) * 0.22
					+ lp1 * exp(-t * 86.0) * 0.35
				)
				var settle: float = 0.0
				if t >= 0.024:
					var ts: float = t - 0.024
					settle = sin(TAU * (268.0 * f_mul) * ts) * minf(1.0, ts / 0.003) * exp(-ts * 95.0) * 0.13
				s = main_plank + settle

			"rug":
				# Pillowy woven wool/cotton rug: deep muted cushion thump + warm low-passed fabric nap brush
				lp1 += 0.075 * (wn - lp1)
				lp2 += 0.075 * (lp1 - lp2)
				var f_rug: float = lerpf(92.0, 56.0, minf(1.0, t / 0.038)) * f_mul
				ph1 += TAU * f_rug * inv_sr
				s = sin(ph1) * exp(-t * 52.0) * 0.36 + lp2 * sin(u * PI) * exp(-t * 28.0) * 0.85

			"mat":
				# Camp tent woven rush/tatami straw mat: soft earth pad + dry woven reed fiber flex
				lp1 += 0.18 * (wn - lp1)
				lp2 += 0.16 * (lp1 - lp2)
				lp_slow += 0.045 * (lp2 - lp_slow)
				var reed: float = lp2 - lp_slow
				var f_mat: float = lerpf(126.0, 78.0, minf(1.0, t / 0.030)) * f_mul
				ph1 += TAU * f_mat * inv_sr
				var reed_env: float = exp(-pow((t - 0.016) / 0.015, 2.0)) + 0.68 * exp(-pow((t - 0.042) / 0.020, 2.0))
				s = sin(ph1) * exp(-t * 62.0) * 0.25 + reed * reed_env * 1.75

			"tile":
				# Smooth indoor glazed terracotta / slate studio tile tap (clean rounded ceramic knock, zero grit)
				lp1 += 0.16 * (wn - lp1)
				var f_tl1: float = 376.0 * f_mul
				var f_tl2: float = 748.0 * f_mul
				s = (
					sin(TAU * f_tl1 * t) * exp(-t * 108.0) * 0.28
					+ sin(TAU * f_tl2 * t) * exp(-t * 155.0) * 0.17
					+ lp1 * exp(-t * 140.0) * 0.22
				)

			"snow":
				# Cozy fresh powder crunch: low compression pad + multi-grain ice-crystal creak envelope
				lp1 += 0.21 * (wn - lp1)
				lp2 += 0.19 * (lp1 - lp2)
				lp_slow += 0.048 * (lp2 - lp_slow)
				var crystal: float = lp2 - lp_slow
				var f_sn: float = lerpf(96.0, 58.0, minf(1.0, t / 0.040)) * f_mul
				ph1 += TAU * f_sn * inv_sr
				var creak_mod: float = 0.68 + 0.32 * sin(TAU * (34.0 + 4.0 * float(variant_idx)) * t)
				var sn_env: float = 0.85 * exp(-pow((t - 0.022) / 0.020, 2.0)) + 0.90 * exp(-pow((t - 0.058) / 0.028, 2.0))
				s = sin(ph1) * exp(-t * 48.0) * 0.20 + crystal * creak_mod * sn_env * 1.90

			"swim":
				# Gentle velvety water stroke glide (zero dry impact click)
				lp1 += 0.11 * (wn - lp1)
				lp2 += 0.10 * (lp1 - lp2)
				var f_sw: float = lerpf(165.0, 285.0, sin(u * PI * 0.85)) * f_mul
				ph1 += TAU * f_sw * inv_sr
				var sw_env: float = pow(sin(u * PI), 1.35) * exp(-t * 4.2)
				s = (lp2 * 1.75 + sin(ph1) * 0.11) * sw_env

		# Dynamic Rainy-Day Wet Sheen Layer: delicate water-film droplet kiss on wet outdoor stone/brick/wood/grass/dirt
		if is_wet:
			var fw_chirp: float = (lerpf(520.0, 880.0, clampf((t - 0.014) / 0.024, 0.0, 1.0)) if t < 0.042 else lerpf(640.0, 1060.0, clampf((t - 0.042) / 0.026, 0.0, 1.0))) * f_mul
			ph_wet += TAU * fw_chirp * inv_sr
			var wet_env: float = exp(-pow((t - 0.024) / 0.011, 2.0)) + 0.65 * exp(-pow((t - 0.052) / 0.013, 2.0))
			s += sin(ph_wet) * wet_env * 0.095 + lp2 * wet_env * 0.35

		# Dynamic Flowerbed / Tall-Weed Foliage Brush Layer
		if has_foliage:
			var fol_env: float = exp(-pow((t - 0.046) / 0.026, 2.0))
			s += lp2 * fol_env * 0.72

		out_lp1 += velvet_a * (s - out_lp1)
		out_lp2 += velvet_a * (out_lp1 - out_lp2)
		buf[i] = out_lp2 * atk * rel

	# Normalize per-surface perceptual peak envelope so soft turf/sand/rug are never drowned out by ambient beds,
	# while wood/brick/stone stay warm, rounded, and gentle!
	var target_peak: float = 0.44
	match surface:
		"rug": target_peak = 0.36
		"grass", "sand", "mat": target_peak = 0.42
		"wet_sand", "dirt", "snow": target_peak = 0.45
		"wood", "dock_wood": target_peak = 0.46
		"stone", "brick", "tile": target_peak = 0.44
		"swim": target_peak = 0.38
	var max_abs: float = 0.0001
	for i in range(n):
		var a: float = absf(buf[i])
		if a > max_abs:
			max_abs = a
	var gain: float = target_peak / max_abs
	for i in range(n):
		buf[i] = clampf(buf[i] * gain, -0.88, 0.88)
	return _pack_pcm(buf)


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
	var dur: float = 0.38 if timbre != "radio" else 0.25
	var n: int = int(float(SAMPLE_RATE) * dur)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var ph: float = 0.0
	for i in range(n):
		var t: float = float(i) * inv_sr
		var rel: float = clampf((dur - t) / 0.018, 0.0, 1.0)
		var s: float = 0.0
		if timbre == "piano":
			# Felt upright piano: gentle hammer onset (7ms) and warm low-harmonic body
			var env: float = exp(-t * 7.6) * minf(1.0, t / 0.007)
			ph += TAU * freq * inv_sr
			s = (sin(ph) * 0.78 + sin(ph * 2.0) * 0.16 * exp(-t * 3.0) + sin(ph * 3.0) * 0.03 * exp(-t * 6.0)) * env
		elif timbre == "gramophone":
			var f_v: float = freq * (1.0 + 0.0035 * sin(TAU * 4.8 * t))
			ph += TAU * f_v * inv_sr
			var env_g: float = exp(-t * 6.2) * minf(1.0, t / 0.010)
			s = (sin(ph) * 0.72 + sin(ph * 1.5) * 0.15 + sin(ph * 2.0) * 0.09) * env_g
		else:
			ph += TAU * freq * inv_sr
			var env_r: float = exp(-t * 10.8) * minf(1.0, t / 0.007)
			s = (sin(ph) * 0.76 + sin(ph * 2.0) * 0.12) * env_r
		buf[i] = clampf(s * 0.32 * rel, -0.9, 0.9)
	return _pack_pcm(buf)


static func _build_chirp_wav(base_hz: float) -> AudioStreamWAV:
	var dur: float = 0.094
	var n: int = int(float(SAMPLE_RATE) * dur)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var ph: float = 0.0
	for i in range(n):
		var t: float = float(i) * inv_sr
		var u: float = clampf(t / dur, 0.0, 1.0)
		var f: float = lerpf(base_hz * 0.90, base_hz * 1.10, u)
		ph += TAU * f * inv_sr
		var env: float = sin(u * PI) * minf(1.0, t / 0.0065) * exp(-t * 13.5)
		buf[i] = (sin(ph) * 0.82 + sin(ph * 2.0) * 0.10) * env * 0.26
	return _pack_pcm(buf)


static func _build_toybox_wav(kind: String) -> AudioStreamWAV:
	var dur: float = 0.11
	match kind:
		"lamp_on", "lamp_off":
			dur = 0.058
		"curtain_open", "curtain_close":
			dur = 0.165
		"hearth_on":
			dur = 0.200
		"furniture_pop":
			dur = 0.075
		"tree_rustle":
			dur = 0.180
		"apple_drop":
			dur = 0.195
		"water_plop":
			dur = 0.138
		"crop_pluck":
			dur = 0.095
		"water_pour":
			dur = 0.195
		"cook_chime":
			dur = 0.340
		"meteor_chime":
			dur = 0.440
		"wish_confirm":
			dur = 0.520
		"dive_splash":
			dur = 0.240
		"wood_tap":
			dur = 0.084
		"cottage_fanfare":
			dur = 0.780
		"inauguration_chord":
			dur = 0.920
		"step_grass", "step_snow":
			dur = 0.074
		"step_sand":
			dur = 0.086
		"step_wood", "step_stone":
			dur = 0.062
		"tool_whoosh":
			dur = 0.145
		"reel_splash":
			dur = 0.240
		"fish_nibble":
			dur = 0.085
		"fish_bite":
			dur = 0.285
		"campfire_crackle":
			dur = 0.092
		"door_step":
			dur = 0.088
	var n: int = int(float(SAMPLE_RATE) * dur)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var lp: float = 0.0
	var lp2: float = 0.0
	var ph: float = 0.0
	for i in range(n):
		var t: float = float(i) * inv_sr
		var wn: float = _noise_at(i)
		var atk: float = minf(1.0, t / 0.0055)
		var rel: float = clampf((dur - t) / 0.010, 0.0, 1.0)
		var s: float = 0.0
		match kind:
			"lamp_on":
				var t2: float = maxf(0.0, t - 0.024)
				s = sin(TAU * 620.0 * t) * exp(-t * 140.0) * 0.24
				if t >= 0.024:
					s += sin(TAU * 840.0 * t2) * minf(1.0, t2 / 0.003) * exp(-t2 * 130.0) * 0.27
			"lamp_off":
				var t2_o: float = maxf(0.0, t - 0.024)
				s = sin(TAU * 700.0 * t) * exp(-t * 140.0) * 0.24
				if t >= 0.024:
					s += sin(TAU * 480.0 * t2_o) * minf(1.0, t2_o / 0.003) * exp(-t2_o * 130.0) * 0.26
			"curtain_open", "curtain_close":
				var alpha: float = 0.11 if kind == "curtain_open" else 0.082
				lp = lp + alpha * (wn - lp)
				lp2 = lp2 + alpha * (lp - lp2)
				var env_c: float = sin(clampf(t / dur, 0.0, 1.0) * PI) * exp(-t * 6.2)
				s = lp2 * env_c * 2.15
			"hearth_on":
				lp = lp + 0.055 * (wn - lp)
				var pop1: float = sin(TAU * 185.0 * t) * exp(-t * 40.0) * 0.32
				var t_p2: float = maxf(0.0, t - 0.065)
				var pop2: float = (sin(TAU * 330.0 * t_p2) * minf(1.0, t_p2 / 0.004) * exp(-t_p2 * 68.0) * 0.22) if t >= 0.065 else 0.0
				s = pop1 + pop2 + lp * exp(-t * 8.0) * 0.26
			"furniture_pop":
				var f_p: float = lerpf(210.0, 320.0, clampf(t / dur, 0.0, 1.0))
				ph += TAU * f_p * inv_sr
				s = (sin(ph) * 0.85 + sin(ph * 2.0) * 0.10) * exp(-t * 46.0) * 0.30
			"tree_rustle":
				lp = lp + 0.14 * (wn - lp)
				lp2 = lp2 + 0.14 * (lp - lp2)
				var burst1: float = exp(-pow((t - 0.038) / 0.034, 2.0))
				var burst2: float = exp(-pow((t - 0.112) / 0.040, 2.0)) * 0.76
				s = lp2 * (burst1 + burst2) * 2.0
			"apple_drop":
				s = sin(TAU * 290.0 * t) * exp(-t * 46.0) * 0.30
				if t >= 0.095:
					var tb: float = t - 0.095
					s += sin(TAU * 385.0 * tb) * minf(1.0, tb / 0.004) * exp(-tb * 56.0) * 0.24
			"water_plop":
				var u_w: float = clampf(t / 0.108, 0.0, 1.0)
				var f_w: float = 285.0 + 340.0 * u_w * u_w
				ph += TAU * f_w * inv_sr
				var env_w: float = sin(clampf(t / dur, 0.0, 1.0) * PI) * exp(-t * 17.5)
				s = sin(ph) * env_w * 0.33
			"crop_pluck":
				var u_cp: float = clampf(t / 0.070, 0.0, 1.0)
				var f_cp: float = lerpf(250.0, 490.0, u_cp)
				ph += TAU * f_cp * inv_sr
				s = (sin(ph) * 0.85 + sin(ph * 2.0) * 0.12) * exp(-t * 36.0) * 0.28
			"water_pour":
				lp = lp + 0.12 * (wn - lp)
				lp2 = lp2 + 0.12 * (lp - lp2)
				var f_pr: float = 365.0 + 48.0 * sin(TAU * 11.0 * t)
				ph += TAU * f_pr * inv_sr
				var ripple_mod: float = 0.78 + 0.22 * sin(TAU * 16.5 * t)
				s = (lp2 * 2.9 + sin(ph) * 0.075) * ripple_mod * sin(clampf(t / dur, 0.0, 1.0) * PI) * 0.34
			"cook_chime":
				var fn: float = 440.00 if t < 0.095 else (554.37 if t < 0.190 else 659.25)
				var lt: float = t if t < 0.095 else ((t - 0.095) if t < 0.190 else (t - 0.190))
				var env_ch: float = minf(1.0, lt / 0.0055) * exp(-lt * 18.5)
				s = (sin(TAU * fn * lt) * 0.84 + sin(TAU * fn * 2.0 * lt) * 0.11) * env_ch * 0.25
			"wood_tap":
				lp = lp + 0.18 * (wn - lp)
				var knock: float = sin(TAU * 230.0 * t) * exp(-t * 66.0) * 0.38
				var body: float = sin(TAU * 395.0 * t) * exp(-t * 92.0) * 0.20
				s = knock + body + lp * exp(-t * 105.0) * 0.14
			"cottage_fanfare":
				var freqs: Array[float] = [261.63, 329.63, 392.00, 493.88, 587.33]
				var starts: Array[float] = [0.00, 0.095, 0.190, 0.285, 0.390]
				var acc: float = 0.0
				for ni in range(freqs.size()):
					var nt_l: float = t - starts[ni]
					if nt_l >= 0.0:
						var f_v: float = freqs[ni]
						var n_env: float = minf(1.0, nt_l / 0.008) * exp(-nt_l * (4.2 if ni == 4 else 5.6))
						acc += (sin(TAU * f_v * nt_l) * 0.74 + sin(TAU * f_v * 2.0 * nt_l) * 0.16 + sin(TAU * f_v * 3.0 * nt_l) * 0.04) * n_env
				s = acc * 0.19
			"inauguration_chord":
				var i_freqs: Array[float] = [261.63, 329.63, 392.00, 493.88, 523.25, 659.25]
				var i_starts: Array[float] = [0.00, 0.045, 0.090, 0.135, 0.220, 0.265]
				var i_acc: float = 0.0
				for ii in range(i_freqs.size()):
					var it_l: float = t - i_starts[ii]
					if it_l >= 0.0:
						var fi: float = i_freqs[ii]
						var ie: float = minf(1.0, it_l / 0.009) * exp(-it_l * (3.2 if ii >= 4 else 4.6))
						i_acc += (sin(TAU * fi * it_l) * 0.72 + sin(TAU * fi * 2.0 * it_l) * 0.18 + sin(TAU * fi * 3.0 * it_l) * 0.05) * ie
				s = i_acc * 0.17
			"step_grass":
				lp = lp + 0.11 * (wn - lp)
				lp2 = lp2 + 0.11 * (lp - lp2)
				s = lp2 * sin(clampf(t / dur, 0.0, 1.0) * PI) * exp(-t * 25.0) * 2.1
			"step_snow":
				lp = lp + 0.17 * (wn - lp)
				lp2 = lp2 + 0.18 * (lp - lp2)
				var crunch: float = lp2 * (0.76 + 0.24 * sin(TAU * 38.0 * t))
				s = crunch * sin(clampf(t / dur, 0.0, 1.0) * PI) * exp(-t * 22.0) * 1.35
			"step_wood":
				lp = lp + 0.085 * (wn - lp)
				s = (sin(TAU * 162.0 * t) * exp(-t * 76.0) * 0.30 + lp * exp(-t * 92.0) * 0.12)
			"step_stone":
				lp = lp + 0.14 * (wn - lp)
				s = (sin(TAU * 275.0 * t) * exp(-t * 94.0) * 0.21 + lp * exp(-t * 112.0) * 0.15)
			"step_sand":
				lp = lp + 0.13 * (wn - lp)
				lp2 = lp2 + 0.16 * (lp - lp2)
				var grain: float = 0.80 + 0.20 * sin(TAU * 48.0 * t)
				s = lp2 * grain * sin(clampf(t / dur, 0.0, 1.0) * PI) * exp(-t * 14.5) * 2.25
			"tool_whoosh":
				var u_tw: float = clampf(t / dur, 0.0, 1.0)
				var arch_tw: float = sin(u_tw * PI)
				var a_tw: float = lerpf(0.07, 0.24, arch_tw)
				lp = lp + a_tw * (wn - lp)
				lp2 = lp2 + (a_tw * 0.85) * (lp - lp2)
				var f_tw: float = lerpf(185.0, 390.0, u_tw)
				ph += TAU * f_tw * inv_sr
				var env_tw: float = pow(arch_tw, 1.35) * exp(-t * 4.5)
				s = (lp2 * 2.45 + sin(ph) * 0.08) * env_tw * 0.40
			"reel_splash":
				lp = lp + 0.16 * (wn - lp)
				lp2 = lp2 + 0.16 * (lp - lp2)
				var u_rs: float = clampf(t / dur, 0.0, 1.0)
				var f_rs: float = 320.0 + 420.0 * sin(u_rs * PI * 0.65)
				ph += TAU * f_rs * inv_sr
				s = (lp2 * 2.5 + sin(ph) * 0.16) * sin(u_rs * PI) * exp(-t * 7.5) * 0.38
			"fish_nibble":
				var u_fn: float = clampf(t / dur, 0.0, 1.0)
				var f_fn: float = lerpf(265.0, 425.0, u_fn * u_fn)
				ph += TAU * f_fn * inv_sr
				s = sin(ph) * sin(u_fn * PI) * exp(-t * 24.0) * 0.33
			"fish_bite":
				lp = lp + 0.22 * (wn - lp)
				lp2 = lp2 + 0.22 * (lp - lp2)
				var f_drop: float = lerpf(500.0, 150.0, minf(1.0, t / 0.095))
				ph += TAU * f_drop * inv_sr
				var plunk: float = sin(ph) * exp(-t * 16.0) * 0.45
				var splash_env: float = exp(-pow((t - 0.055) / 0.068, 2.0))
				s = plunk + lp2 * splash_env * 2.0 * 0.36
			"campfire_crackle":
				# Soft warm cedar-charcoal ember micro-shift (zero sharp high-frequency snap)
				lp = lp + 0.13 * (wn - lp)
				lp2 = lp2 + 0.15 * (lp - lp2)
				var pop_env: float = exp(-pow((t - 0.020) / 0.014, 2.0)) + 0.48 * exp(-pow((t - 0.058) / 0.013, 2.0))
				s = (lp2 * 1.45 + sin(TAU * 310.0 * t) * exp(-t * 82.0) * 0.12) * pop_env * 0.26
			"door_step":
				lp = lp + 0.14 * (wn - lp)
				s = (sin(TAU * 160.0 * t) * exp(-t * 62.0) * 0.34 + lp * exp(-t * 102.0) * 0.13)
			"meteor_chime":
				# Warm felt-celesta starlight double-grace note (A5 880 Hz -> E6 1318.5 Hz, zero 4kHz piercing harmonic)
				var e1: float = minf(1.0, t / 0.008) * exp(-t * 5.0)
				var m1: float = (sin(TAU * 880.0 * t) * 0.80 + sin(TAU * 1760.0 * t) * 0.14) * e1
				var m2: float = 0.0
				if t >= 0.060:
					var t2: float = t - 0.060
					var e2: float = minf(1.0, t2 / 0.008) * exp(-t2 * 5.4)
					m2 = (sin(TAU * 1318.5 * t2) * 0.78 + sin(TAU * 2637.0 * t2) * 0.10) * e2
				s = (m1 + m2) * 0.21
			"wish_confirm":
				var w_freqs: Array[float] = [523.25, 659.25, 783.99, 1046.50]
				var w_starts: Array[float] = [0.00, 0.075, 0.150, 0.225]
				var w_acc: float = 0.0
				for wi in range(w_freqs.size()):
					var wt: float = t - w_starts[wi]
					if wt >= 0.0:
						var we: float = minf(1.0, wt / 0.0065) * exp(-wt * 6.4)
						w_acc += (sin(TAU * w_freqs[wi] * wt) * 0.78 + sin(TAU * w_freqs[wi] * 2.0 * wt) * 0.14) * we
				s = w_acc * 0.20
			"dive_splash":
				lp = lp + 0.15 * (wn - lp)
				lp2 = lp2 + 0.14 * (lp - lp2)
				var f_dv: float = lerpf(350.0, 112.0, minf(1.0, t / 0.14))
				ph += TAU * f_dv * inv_sr
				s = (sin(ph) * exp(-t * 14.0) * 0.40 + lp2 * sin(clampf(t / dur, 0.0, 1.0) * PI) * 2.25 * 0.33)
		buf[i] = clampf(s * atk * rel, -0.9, 0.9)
	return _pack_pcm(buf)


static func play_acoustic_guitar_note(
	freq_hz: float,
	dur_sec: float,
	is_bass_thumb: bool,
	ctx: Node,
	vol_offset_db: float = 0.0
) -> void:
	## Procedural warm spruce-body acoustic guitar pluck for Saturday evening plaza concerts & indoor record players!
	if ctx == null or not ctx.is_inside_tree() or not UI._is_audio_enabled(ctx):
		return
	var f_clamped := clampf(freq_hz, 82.0, 1320.0)
	var d_clamped := clampf(dur_sec, 0.14, 1.15)
	var cache_key := "guitar_%d_%d_%s" % [int(roundf(f_clamped)), int(roundf(d_clamped * 100.0)), "b" if is_bass_thumb else "m"]
	UI.ensure_audio_buses()
	if not _wav_cache.has(cache_key):
		var n := int(float(SAMPLE_RATE) * d_clamped)
		var inv_sr := 1.0 / float(SAMPLE_RATE)
		var buf := PackedFloat32Array()
		buf.resize(n)
		var ph := 0.0
		var decay := 4.4 if is_bass_thumb else 5.8
		for i in range(n):
			var t := float(i) * inv_sr
			var atk := minf(1.0, t / 0.0055)
			var rel := clampf((d_clamped - t) / 0.028, 0.0, 1.0)
			var env := exp(-t * decay)
			var bright_env := exp(-t * 16.0)
			ph += TAU * f_clamped * inv_sr
			var body := sin(ph) * 0.74 + sin(ph * 2.0) * (0.19 if is_bass_thumb else 0.25) * exp(-t * 2.4)
			var pluck := (sin(ph * 3.0) * 0.09 + sin(ph * 4.0) * 0.04) * bright_env
			var amp := 0.23 if is_bass_thumb else 0.26
			buf[i] = clampf((body + pluck) * env * atk * rel * amp, -0.88, 0.88)
		_wav_cache[cache_key] = _pack_pcm(buf)
	var pl: AudioStreamPlayer = _acquire_player(ctx.get_tree().root)
	if pl == null:
		return
	pl.bus = "SFX"
	pl.stream = _wav_cache[cache_key]
	pl.pitch_scale = 1.0
	pl.volume_db = (-8.0 if is_bass_thumb else -6.5) + vol_offset_db
	pl.play()


static func play_gyroid_percussion(timbre: String, hz: float, ctx: Node, vol_offset_db: float = 0.0) -> void:
	## M7 Procedural Musical Gyroid Ensemble Synthesizer (9 distinct warm pixel timbres).
	if ctx == null or not ctx.is_inside_tree() or not UI._is_audio_enabled(ctx):
		return
	var clean_t := timbre.strip_edges().to_lower()
	var f0 := clampf(hz, 70.0, 1800.0)
	var key := "gyr_%s_%d" % [clean_t, int(roundf(f0))]
	UI.ensure_audio_buses()
	if not _wav_cache.has(key):
		var dur := 0.16
		match clean_t:
			"bass_drum": dur = 0.22
			"brass_bell": dur = 0.34
			"ocarina_hoot", "siphon_coo": dur = 0.26
			"spring_boing": dur = 0.28
			"shaker": dur = 0.09
			"woodblock": dur = 0.11
			"marimba": dur = 0.22
		var n := int(float(SAMPLE_RATE) * dur)
		var inv_sr := 1.0 / float(SAMPLE_RATE)
		var buf := PackedFloat32Array()
		buf.resize(n)
		var ph := 0.0
		var lp := 0.0
		for i in range(n):
			var t := float(i) * inv_sr
			var wn := _noise_at(i + int(f0))
			var atk := minf(1.0, t / 0.005)
			var rel := clampf((dur - t) / 0.016, 0.0, 1.0)
			var s := 0.0
			match clean_t:
				"bubble_pop":
					var fb := lerpf(f0 * 0.72, f0 * 1.44, clampf(t / 0.095, 0.0, 1.0))
					ph += TAU * fb * inv_sr
					s = sin(ph) * exp(-t * 24.0) * 0.34
				"woodblock":
					s = (sin(TAU * f0 * t) * 0.72 + sin(TAU * f0 * 2.42 * t) * 0.24) * exp(-t * 48.0) * 0.35
				"marimba":
					s = (sin(TAU * f0 * t) * 0.82 + sin(TAU * f0 * 4.0 * t) * 0.13 * exp(-t * 18.0)) * exp(-t * 14.0) * 0.32
				"shaker":
					lp = lp + 0.28 * (wn - lp)
					s = (wn - lp) * sin(clampf(t / dur, 0.0, 1.0) * PI) * 0.28
				"bass_drum":
					var fd := lerpf(f0 * 1.50, f0 * 0.58, clampf(t / 0.12, 0.0, 1.0))
					ph += TAU * fd * inv_sr
					s = sin(ph) * exp(-t * 14.5) * 0.42
				"ocarina_hoot":
					var vib := 1.0 + sin(TAU * 5.6 * t) * 0.016
					ph += TAU * f0 * vib * inv_sr
					s = (sin(ph) * 0.84 + sin(ph * 2.0) * 0.09) * sin(clampf(t / dur, 0.0, 1.0) * PI) * 0.28
				"brass_bell":
					s = (sin(TAU * f0 * t) * 0.68 + sin(TAU * f0 * 2.756 * t) * 0.22 + sin(TAU * f0 * 5.4 * t) * 0.07) * exp(-t * 8.8) * 0.24
				"spring_boing":
					var fs := f0 * (1.0 + 0.32 * sin(TAU * 17.5 * t) * exp(-t * 6.2))
					ph += TAU * fs * inv_sr
					s = (sin(ph) * 0.80 + sin(ph * 2.0) * 0.15) * exp(-t * 8.2) * 0.32
				"siphon_coo":
					var fc := lerpf(f0 * 0.92, f0 * 1.06, sin(clampf(t / dur, 0.0, 1.0) * PI))
					ph += TAU * fc * inv_sr
					lp = lp + 0.12 * (wn - lp)
					s = (sin(ph) * 0.74 + lp * 0.26) * sin(clampf(t / dur, 0.0, 1.0) * PI) * 0.28
				_:
					s = sin(TAU * f0 * t) * exp(-t * 20.0) * 0.28
			buf[i] = clampf(s * atk * rel, -0.88, 0.88)
		_wav_cache[key] = _pack_pcm(buf)
	var pl: AudioStreamPlayer = _acquire_player(ctx.get_tree().root)
	if pl == null:
		return
	pl.bus = "SFX"
	pl.stream = _wav_cache[key]
	pl.pitch_scale = 1.0
	pl.volume_db = -9.0 + vol_offset_db
	pl.play()
