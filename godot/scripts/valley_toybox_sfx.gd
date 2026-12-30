extends RefCounted
class_name ValleyToyboxSfx
## Mai Valley · Recorded footsteps, toybox foley and felt-kalimba synth
## Uses phase-integrated oscillators, smooth cosine/exponential envelopes (zero digital pops),
## mellow Nintendo-style wooden/felt voicing, camera-focus 3D distance attenuation,
## and per-kind cooldown throttling routed through the SFX velvet LPF & compressor bus.

const UI = preload("res://scripts/valley_pocket_ui_theme.gd")

const INTERACTION_SOUNDS := {
	"tree_rustle": preload("res://assets/interactions/tree_rustle.wav"),
	"apple_drop": preload("res://assets/interactions/apple_drop.wav"),
	"crop_pluck": preload("res://assets/interactions/crop_pluck.wav"),
	"water_pour": preload("res://assets/interactions/water_pour.wav"),
	"tool_whoosh": preload("res://assets/interactions/tool_whoosh.wav"),
	"campfire_crackle": preload("res://assets/interactions/campfire_crackle.wav"),
	"bait_scatter": preload("res://assets/interactions/bait_scatter.wav"),
	"rod_cast": preload("res://assets/interactions/rod_cast.wav"),
	"water_plop": preload("res://assets/interactions/water_plop.wav"),
	"fish_notice": preload("res://assets/interactions/fish_notice.wav"),
	"fish_nibble": preload("res://assets/interactions/fish_nibble.wav"),
	"fish_bite": preload("res://assets/interactions/fish_bite.wav"),
	"fish_escape": preload("res://assets/interactions/fish_escape.wav"),
	"reel_splash": preload("res://assets/interactions/reel_splash.wav"),
	"dive_splash": preload("res://assets/interactions/dive_splash.wav"),
	"lamp_on": preload("res://assets/interactions/lamp_on.wav"),
	"lamp_off": preload("res://assets/interactions/lamp_off.wav"),
	"curtain_open": preload("res://assets/interactions/curtain_open.wav"),
	"curtain_close": preload("res://assets/interactions/curtain_close.wav"),
	"hearth_on": preload("res://assets/interactions/hearth_on.wav"),
	"furniture_pop": preload("res://assets/interactions/furniture_pop.wav"),
	"door_step": preload("res://assets/interactions/door_step.wav"),
	"wood_tap": preload("res://assets/interactions/wood_tap.wav"),
}

const SAMPLE_RATE: int = 44100
const FSTEP_MAGIC_B0: int = 0x4D # 'M'
const FSTEP_MAGIC_B1: int = 0x56 # 'V'
const FSTEP_MAGIC_B2: int = 0x46 # 'F'
const FSTEP_MAGIC_B3: int = 0x53 # 'S'
const FSTEP_VERSION: int = 1
const FSTEP_FLAG_PLANAR_BYTES: int = 1
const FSTEP_HEADER_BYTES: int = 20
const FSTEP_INDEX_ENTRY_BYTES: int = 8
const FOOTSTEP_CACHE_MAX_TAKES: int = 112 # ~2.0 MiB ceiling for decoded footstep PCM16 takes

# Mono PCM16, equal-length takes within each bank, stored losslessly as per-take
# 16-bit delta + Zstd MVFS v1 containers (.fstep) and lazily decoded per take.
const FOOTSTEP_BANKS := {
	"grass": "res://assets/footsteps/grass.fstep",
	"dirt": "res://assets/footsteps/dirt.fstep",
	"sand": "res://assets/footsteps/sand.fstep",
	"wet_sand": "res://assets/footsteps/wet_sand.fstep",
	"stone": "res://assets/footsteps/stone.fstep",
	"brick": "res://assets/footsteps/brick.fstep",
	"wood": "res://assets/footsteps/wood.fstep",
	"dock_wood": "res://assets/footsteps/dock_wood.fstep",
	"rug": "res://assets/footsteps/rug.fstep",
	"mat": "res://assets/footsteps/mat.fstep",
	"tile": "res://assets/footsteps/tile.fstep",
	"snow": "res://assets/footsteps/snow.fstep",
	"swim": "res://assets/footsteps/swim.fstep",
}
const WATER_FILM: String = "res://assets/footsteps/water_film.fstep"
const FOLIAGE: String = "res://assets/footsteps/foliage.fstep"
const OVERLAY_BANKS := {
	"water_film": WATER_FILM,
	"foliage": FOLIAGE,
}
const SURFACE_TAKES := 16
const OVERLAY_TAKES := 8
const GAIT_START := {"walk": 0, "run": 8, "sneak": 12}
const RUN_THRESHOLD := 0.65 # IsleMotor caps walking at 0.48 and island autonomy at 0.44.
static var _next_step_pair: Dictionary = {}


class _FootstepPrewarmMailbox extends RefCounted:
	var mutex: Mutex = Mutex.new()
	var ready_pcm: Dictionary = {} # cache_key -> PackedByteArray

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
const PENTATONIC_SEMITONES: Array[int] = [0, 2, 4, 7, 9, 12, 14, 16]
const GYROID_OUTDOOR_NEAR_M: float = 3.5
const GYROID_OUTDOOR_FAR_M: float = 14.0
const RAINDROP_CHIME_ROOT_HZ: float = 523.25
const RAINDROP_CHIME_BASE_DB: float = -14.0
const PENTATONIC_PIANO_ROOT_HZ: float = 261.63

const _POOL_SIZE_SFX: int = 14
const _POOL_SIZE_FOOTSTEP: int = 12
const _GUITAR_ROOT_BASS_HZ: float = 164.81 # E3 canonical root
const _GUITAR_ROOT_MELODY_HZ: float = 329.63 # E4 canonical root
const _GYROID_ROOT_HZ := {
	"bubble_pop": 330.0,
	"woodblock": 440.0,
	"marimba": 330.0,
	"shaker": 440.0,
	"bass_drum": 110.0,
	"ocarina_hoot": 392.0,
	"brass_bell": 440.0,
	"spring_boing": 261.63,
	"siphon_coo": 330.0,
}

static var _wav_cache: Dictionary = {}
static var _fstep_index_cache: Dictionary = {} # path -> Dictionary header/index table
static var _footstep_wav_lru: Array[String] = [] # bounded LRU of footstep keys in _wav_cache
static var _prewarm_mailbox: _FootstepPrewarmMailbox = null
static var _prewarm_tasks: Dictionary = {} # path -> WorkerThreadPool task id (Desktop only)
static var force_web_single_thread_for_test: bool = false
static var _players: Array[AudioStreamPlayer] = []
static var _footstep_players: Array[AudioStreamPlayer] = []
static var _ring_idx: int = 0
static var _footstep_ring_idx: int = 0
static var _footstep_variant_seq: int = 0
static var _melody_step: int = 0
static var _last_play_ms: Dictionary = {}
static var _step_cooldown_epoch: int = 1
static var _last_chirp_ms_by_id: Dictionary = {}
static var _cached_host_ref: WeakRef = null
static var _last_footstep_event: Dictionary = {}
static var _last_gyroid_event: Dictionary = {}


static func _resolve_host_node(ctx: Node) -> Node:
	if _cached_host_ref != null:
		var cached: Variant = _cached_host_ref.get_ref()
		if cached is Node and is_instance_valid(cached) and (cached as Node).is_inside_tree():
			return cached as Node
	if ctx == null or not ctx.is_inside_tree():
		return null
	var root_vp: Window = ctx.get_tree().root
	if root_vp == null:
		return null
	for ch in root_vp.get_children():
		if ch.get("isle_kernel") != null or ch.get("cam_target_pos") is Vector3 or ch.get("world_session") != null:
			_cached_host_ref = weakref(ch)
			return ch
	return null


static func _is_explicitly_muted(ctx: Node) -> bool:
	if UI.sfx_muted:
		return true
	var host := _resolve_host_node(ctx)
	if host != null:
		var ws: Variant = host.get("world_session")
		if ws != null and ws.get("settings") is Dictionary and bool((ws.get("settings") as Dictionary).get("sfx_muted", false)):
			return true
	return false


static func resolve_listener_world_pos(ctx: Node) -> Vector3:
	## Resolves the active companion camera focus position so off-screen autonomous foley
	## attenuates naturally with distance instead of playing unattenuated in the user's ear.
	var ch := _resolve_host_node(ctx)
	if ch == null:
		return Vector3.INF
	var ik: Variant = ch.get("isle_kernel")
	if ik != null and is_instance_valid(ik) and bool(ch.get("isle_mode_active")):
		var in_st: Variant = ik.get("_interior_stage")
		if in_st != null and is_instance_valid(in_st) and bool(in_st.get("is_active")):
			var pa_in: Variant = ik.get("player_actor")
			if pa_in != null and is_instance_valid(pa_in) and pa_in.get("current_anchor_pos") is Vector3:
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
	if ctx == null or not ctx.is_inside_tree() or _is_explicitly_muted(ctx) or not UI._is_audio_enabled(ctx):
		return
	var wav: AudioStreamWAV = _wav_cache.get(kind, null) as AudioStreamWAV
	if wav == null:
		wav = _build_toybox_wav(kind)
		if wav == null:
			return
		_wav_cache[kind] = wav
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
	var pl: AudioStreamPlayer = _acquire_player(ctx.get_tree().root)
	if pl == null:
		return
	pl.bus = "SFX"
	pl.stream = wav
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
	var ch := _resolve_host_node(ctx)
	if ch != null:
		if ch.get("cam_yaw_deg") is float:
			yaw_deg = float(ch.get("cam_yaw_deg"))
		else:
			var ik: Variant = ch.get("isle_kernel")
			if ik != null and is_instance_valid(ik) and ik.get("camera_rig") != null:
				var cr: Variant = ik.get("camera_rig")
				if cr.get("current_yaw_offset_deg") is float:
					yaw_deg = float(cr.get("current_yaw_offset_deg"))
	var yaw_r := deg_to_rad(yaw_deg)
	var right_xz := Vector2(cos(yaw_r), -sin(yaw_r))
	return Vector2(world_pos.x - listener.x, world_pos.z - listener.z).dot(right_xz)


static func play_footstep(surface: String, ctx: Node) -> void:
	play_footstep_at(surface, Vector3.INF, ctx)


static func _is_web_single_thread() -> bool:
	return OS.has_feature("web") or force_web_single_thread_for_test


static func _parse_fstep_header_from_file(fa: FileAccess, path: String) -> Dictionary:
	if fa == null:
		return {}
	var file_len: int = fa.get_length()
	if file_len < FSTEP_HEADER_BYTES:
		push_error("ValleyToyboxSfx: truncated .fstep header in %s (%d B)" % [path, file_len])
		return {}
	fa.seek(0)
	var hdr: PackedByteArray = fa.get_buffer(FSTEP_HEADER_BYTES)
	if hdr.size() != FSTEP_HEADER_BYTES:
		return {}
	if hdr[0] != FSTEP_MAGIC_B0 or hdr[1] != FSTEP_MAGIC_B1 or hdr[2] != FSTEP_MAGIC_B2 or hdr[3] != FSTEP_MAGIC_B3:
		push_error("ValleyToyboxSfx: invalid .fstep magic in %s" % path)
		return {}
	var version: int = hdr.decode_u16(4)
	var flags: int = hdr.decode_u16(6)
	var sample_rate: int = hdr.decode_u32(8)
	var take_count: int = hdr.decode_u16(12)
	var reserved: int = hdr.decode_u16(14)
	var take_pcm_bytes: int = hdr.decode_u32(16)
	if version != FSTEP_VERSION or (flags & ~FSTEP_FLAG_PLANAR_BYTES) != 0 or reserved != 0:
		push_error("ValleyToyboxSfx: unsupported .fstep header in %s (v=%d flags=%d)" % [path, version, flags])
		return {}
	if sample_rate <= 0 or take_count <= 0 or take_count > 256 or take_pcm_bytes <= 0 or (take_pcm_bytes & 1) != 0:
		push_error("ValleyToyboxSfx: invalid .fstep metadata in %s" % path)
		return {}
	var table_bytes: int = take_count * FSTEP_INDEX_ENTRY_BYTES
	var table_end: int = FSTEP_HEADER_BYTES + table_bytes
	if file_len < table_end:
		push_error("ValleyToyboxSfx: truncated .fstep index table in %s" % path)
		return {}
	var tbl: PackedByteArray = fa.get_buffer(table_bytes)
	if tbl.size() != table_bytes:
		return {}
	var offsets := PackedInt32Array()
	var sizes := PackedInt32Array()
	offsets.resize(take_count)
	sizes.resize(take_count)
	for t in range(take_count):
		var off: int = tbl.decode_u32(t * FSTEP_INDEX_ENTRY_BYTES)
		var comp_sz: int = tbl.decode_u32(t * FSTEP_INDEX_ENTRY_BYTES + 4)
		if off < table_end or comp_sz <= 0 or off + comp_sz > file_len:
			push_error("ValleyToyboxSfx: corrupt .fstep index entry %d in %s" % [t, path])
			return {}
		offsets[t] = off
		sizes[t] = comp_sz
	return {
		"version": version,
		"flags": flags,
		"sample_rate": sample_rate,
		"take_count": take_count,
		"take_pcm_bytes": take_pcm_bytes,
		"offsets": offsets,
		"sizes": sizes,
	}


static func get_fstep_header(path: String) -> Dictionary:
	if _fstep_index_cache.has(path):
		return _fstep_index_cache[path] as Dictionary
	var fa := FileAccess.open(path, FileAccess.READ)
	if fa == null:
		push_error("ValleyToyboxSfx: unable to open .fstep file %s" % path)
		return {}
	var info := _parse_fstep_header_from_file(fa, path)
	fa.close()
	if not info.is_empty():
		_fstep_index_cache[path] = info
	return info


static func _decode_delta16_planar(buf: PackedByteArray) -> PackedByteArray:
	var n_bytes: int = buf.size()
	if n_bytes <= 0 or (n_bytes & 1) != 0:
		return PackedByteArray()
	var n_samples: int = n_bytes >> 1
	var total_w: int = (n_samples + 3) >> 2
	var pad_n: int = total_w << 2
	var lo_b: PackedByteArray = buf.slice(0, n_samples)
	var hi_b: PackedByteArray = buf.slice(n_samples, n_bytes)
	if pad_n > n_samples:
		lo_b.resize(pad_n)
		hi_b.resize(pad_n)
	var lo32: PackedInt32Array = lo_b.to_int32_array()
	var hi32: PackedInt32Array = hi_b.to_int32_array()
	var out64 := PackedInt64Array()
	out64.resize(total_w)
	var acc: int = 0
	var j: int = 0
	while j < total_w:
		var lw: int = lo32[j]
		var hw: int = hi32[j]
		var s0: int = (acc + (lw & 0xFF) + ((hw & 0xFF) << 8)) & 0xFFFF
		var s1: int = (s0 + ((lw >> 8) & 0xFF) + (hw & 0xFF00)) & 0xFFFF
		var s2: int = (s1 + ((lw >> 16) & 0xFF) + ((hw >> 8) & 0xFF00)) & 0xFFFF
		var s3: int = (s2 + ((lw >> 24) & 0xFF) + ((hw >> 16) & 0xFF00)) & 0xFFFF
		out64[j] = s0 | (s1 << 16) | (s2 << 32) | (s3 << 48)
		acc = s3
		j += 1
	var out: PackedByteArray = out64.to_byte_array()
	if out.size() != n_bytes:
		out.resize(n_bytes)
	return out


static func _decode_delta16_interleaved(buf: PackedByteArray) -> PackedByteArray:
	var n_bytes: int = buf.size()
	if n_bytes <= 0 or (n_bytes & 1) != 0:
		return PackedByteArray()
	var pad: int = (8 - (n_bytes & 7)) & 7
	var work: PackedByteArray = buf
	if pad > 0:
		work = buf.duplicate()
		work.resize(n_bytes + pad)
	var i64: PackedInt64Array = work.to_int64_array()
	var n64: int = i64.size()
	var acc: int = 0
	var j: int = 0
	while j < n64:
		var w: int = i64[j]
		var s0: int = (acc + (w & 0xFFFF)) & 0xFFFF
		var s1: int = (s0 + ((w >> 16) & 0xFFFF)) & 0xFFFF
		var s2: int = (s1 + ((w >> 32) & 0xFFFF)) & 0xFFFF
		var s3: int = (s2 + ((w >> 48) & 0xFFFF)) & 0xFFFF
		i64[j] = s0 | (s1 << 16) | (s2 << 32) | (s3 << 48)
		acc = s3
		j += 1
	var out: PackedByteArray = i64.to_byte_array()
	if pad > 0:
		out.resize(n_bytes)
	return out


static func _decode_fstep_take_from_open_file(fa: FileAccess, info: Dictionary, take: int) -> PackedByteArray:
	var take_count: int = int(info.get("take_count", 0))
	if take < 0 or take >= take_count:
		return PackedByteArray()
	var offsets: PackedInt32Array = info["offsets"]
	var sizes: PackedInt32Array = info["sizes"]
	var take_pcm_bytes: int = int(info["take_pcm_bytes"])
	var flags: int = int(info["flags"])
	fa.seek(offsets[take])
	var comp: PackedByteArray = fa.get_buffer(sizes[take])
	if comp.size() != sizes[take]:
		return PackedByteArray()
	var delta: PackedByteArray = comp.decompress(take_pcm_bytes, FileAccess.COMPRESSION_ZSTD)
	if delta.size() != take_pcm_bytes:
		push_error("ValleyToyboxSfx: Zstd decompress failed (got %d, expected %d)" % [delta.size(), take_pcm_bytes])
		return PackedByteArray()
	if (flags & FSTEP_FLAG_PLANAR_BYTES) != 0:
		return _decode_delta16_planar(delta)
	return _decode_delta16_interleaved(delta)


static func decode_fstep_take_pcm(path: String, take: int) -> PackedByteArray:
	var fa := FileAccess.open(path, FileAccess.READ)
	if fa == null:
		push_error("ValleyToyboxSfx: unable to open .fstep file %s" % path)
		return PackedByteArray()
	var info: Dictionary = _fstep_index_cache.get(path, {}) as Dictionary
	if info.is_empty():
		info = _parse_fstep_header_from_file(fa, path)
		if info.is_empty():
			fa.close()
			return PackedByteArray()
		_fstep_index_cache[path] = info
	var pcm := _decode_fstep_take_from_open_file(fa, info, take)
	fa.close()
	return pcm


static func decode_fstep_all_pcm(path: String) -> PackedByteArray:
	var fa := FileAccess.open(path, FileAccess.READ)
	if fa == null:
		push_error("ValleyToyboxSfx: unable to open .fstep file %s" % path)
		return PackedByteArray()
	var info: Dictionary = _fstep_index_cache.get(path, {}) as Dictionary
	if info.is_empty():
		info = _parse_fstep_header_from_file(fa, path)
		if info.is_empty():
			fa.close()
			return PackedByteArray()
		_fstep_index_cache[path] = info
	var take_count: int = int(info["take_count"])
	var full_pcm := PackedByteArray()
	for t in range(take_count):
		var take_pcm := _decode_fstep_take_from_open_file(fa, info, t)
		if take_pcm.is_empty():
			fa.close()
			return PackedByteArray()
		full_pcm.append_array(take_pcm)
	fa.close()
	return full_pcm


static func get_footstep_bank_path(surface: String) -> String:
	return String(FOOTSTEP_BANKS.get(surface, ""))


static func get_overlay_path(kind: String) -> String:
	match kind:
		"water_film", "wet", WATER_FILM:
			return WATER_FILM
		"foliage", "fol", FOLIAGE:
			return FOLIAGE
		_:
			return ""


static func get_footstep_bank_pcm(surface: String) -> PackedByteArray:
	var path := get_footstep_bank_path(surface)
	if path.is_empty():
		return PackedByteArray()
	return decode_fstep_all_pcm(path)


static func get_footstep_bank_stream(surface: String) -> AudioStreamWAV:
	var path := get_footstep_bank_path(surface)
	if path.is_empty():
		return null
	var info := get_fstep_header(path)
	if info.is_empty():
		return null
	var pcm := decode_fstep_all_pcm(path)
	if pcm.is_empty():
		return null
	return _pcm_stream(pcm, int(info.get("sample_rate", SAMPLE_RATE)))


static func get_overlay_pcm(kind: String) -> PackedByteArray:
	var path := get_overlay_path(kind)
	if path.is_empty():
		return PackedByteArray()
	return decode_fstep_all_pcm(path)


static func get_overlay_stream(kind: String) -> AudioStreamWAV:
	var path := get_overlay_path(kind)
	if path.is_empty():
		return null
	var info := get_fstep_header(path)
	if info.is_empty():
		return null
	var pcm := decode_fstep_all_pcm(path)
	if pcm.is_empty():
		return null
	return _pcm_stream(pcm, int(info.get("sample_rate", SAMPLE_RATE)))


static func _cache_footstep_wav(cache_key: String, wav: AudioStreamWAV) -> void:
	if wav == null:
		return
	var existed := _wav_cache.has(cache_key)
	_wav_cache[cache_key] = wav
	if existed:
		var idx := _footstep_wav_lru.find(cache_key)
		if idx >= 0:
			_footstep_wav_lru.remove_at(idx)
	_footstep_wav_lru.append(cache_key)
	while _footstep_wav_lru.size() > FOOTSTEP_CACHE_MAX_TAKES:
		var evict_key: String = _footstep_wav_lru.pop_front()
		_wav_cache.erase(evict_key)


static func _drain_desktop_prewarm() -> void:
	if _prewarm_tasks.is_empty() and _prewarm_mailbox == null:
		return
	if not _prewarm_tasks.is_empty():
		var done_paths: Array[String] = []
		for p_key in _prewarm_tasks.keys():
			var tid: int = int(_prewarm_tasks[p_key])
			if WorkerThreadPool.is_task_completed(tid):
				WorkerThreadPool.wait_for_task_completion(tid)
				done_paths.append(String(p_key))
		for dp in done_paths:
			_prewarm_tasks.erase(dp)
	if _prewarm_mailbox == null:
		return
	var staged: Dictionary = {}
	_prewarm_mailbox.mutex.lock()
	if not _prewarm_mailbox.ready_pcm.is_empty():
		staged = _prewarm_mailbox.ready_pcm
		_prewarm_mailbox.ready_pcm = {}
	_prewarm_mailbox.mutex.unlock()
	for k in staged.keys():
		var ckey := String(k)
		if not _wav_cache.has(ckey):
			var pcm_buf: PackedByteArray = staged[k]
			if not pcm_buf.is_empty():
				_cache_footstep_wav(ckey, _pcm_stream(pcm_buf))


static func _maybe_schedule_desktop_prewarm(path: String, key_prefix: String, skip_take: int, allow_headless: bool = false) -> void:
	# Strictly NEVER invoke WorkerThreadPool on Web (single-threaded WASM threads=false).
	if _is_web_single_thread():
		return
	if not allow_headless and DisplayServer.get_name() == "headless":
		return
	if _prewarm_tasks.has(path) or _prewarm_tasks.size() >= 2:
		return
	var info := get_fstep_header(path)
	if info.is_empty():
		return
	var info_copy := info.duplicate(true)
	var missing_takes: PackedInt32Array = PackedInt32Array()
	var take_count: int = int(info_copy["take_count"])
	for t in range(take_count):
		if t == skip_take:
			continue
		var ckey := "%s:%d" % [key_prefix, t]
		if not _wav_cache.has(ckey):
			missing_takes.append(t)
	if missing_takes.is_empty():
		return
	if _prewarm_mailbox == null:
		_prewarm_mailbox = _FootstepPrewarmMailbox.new()
	var mailbox := _prewarm_mailbox
	var tid: int = WorkerThreadPool.add_task(func() -> void:
		var fa := FileAccess.open(path, FileAccess.READ)
		if fa == null:
			return
		var decoded: Dictionary = {}
		for t_idx in missing_takes:
			var pcm := _decode_fstep_take_from_open_file(fa, info_copy, t_idx)
			if not pcm.is_empty():
				decoded["%s:%d" % [key_prefix, t_idx]] = pcm
		fa.close()
		if not decoded.is_empty():
			mailbox.mutex.lock()
			for dk in decoded.keys():
				mailbox.ready_pcm[dk] = decoded[dk]
			mailbox.mutex.unlock()
	)
	_prewarm_tasks[path] = tid


static func prewarm_surface_async(surface: String, allow_headless: bool = false) -> bool:
	if _is_web_single_thread():
		return false
	var path := get_footstep_bank_path(surface)
	if path.is_empty():
		return false
	_drain_desktop_prewarm()
	_maybe_schedule_desktop_prewarm(path, "fstep:%s" % surface, -1, allow_headless)
	return _prewarm_tasks.has(path)


static func flush_footstep_prewarm() -> void:
	if not _prewarm_tasks.is_empty():
		for p_key in _prewarm_tasks.keys():
			var tid: int = int(_prewarm_tasks[p_key])
			WorkerThreadPool.wait_for_task_completion(tid)
		_prewarm_tasks.clear()
	_drain_desktop_prewarm()


static func clear_footstep_cache() -> void:
	flush_footstep_prewarm()
	if _prewarm_mailbox != null:
		_prewarm_mailbox.mutex.lock()
		_prewarm_mailbox.ready_pcm.clear()
		_prewarm_mailbox.mutex.unlock()
	for k in _footstep_wav_lru:
		_wav_cache.erase(k)
	_footstep_wav_lru.clear()
	_fstep_index_cache.clear()


static func get_footstep_cache_count() -> int:
	return _footstep_wav_lru.size()


static func _get_or_build_base_footstep_wav(surface: String, take: int) -> AudioStreamWAV:
	_drain_desktop_prewarm()
	var base_key := "fstep:%s:%d" % [surface, take]
	var wav := _wav_cache.get(base_key, null) as AudioStreamWAV
	if wav != null:
		if _footstep_wav_lru.size() >= FOOTSTEP_CACHE_MAX_TAKES - 8:
			var idx := _footstep_wav_lru.find(base_key)
			if idx >= 0 and idx < _footstep_wav_lru.size() - 1:
				_footstep_wav_lru.remove_at(idx)
				_footstep_wav_lru.append(base_key)
		return wav
	var path := get_footstep_bank_path(surface)
	var pcm := decode_fstep_take_pcm(path, take)
	if pcm.is_empty():
		return null
	wav = _pcm_stream(pcm)
	_cache_footstep_wav(base_key, wav)
	_maybe_schedule_desktop_prewarm(path, "fstep:%s" % surface, take)
	return wav


static func _get_or_build_overlay_wav(overlay_id: String, bank_path: String, take: int) -> AudioStreamWAV:
	_drain_desktop_prewarm()
	var ov_take := take % OVERLAY_TAKES
	var ov_key := "fstep_ov:%s:%d" % [overlay_id, ov_take]
	var wav := _wav_cache.get(ov_key, null) as AudioStreamWAV
	if wav != null:
		return wav
	var pcm := decode_fstep_take_pcm(bank_path, ov_take)
	if pcm.is_empty():
		return null
	wav = _pcm_stream(pcm)
	_cache_footstep_wav(ov_key, wav)
	_maybe_schedule_desktop_prewarm(bank_path, "fstep_ov:%s" % overlay_id, ov_take)
	return wav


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
	# Short-circuit immediately when SFX is explicitly muted (zero spatial work or WAV caching).
	if ctx != null and _is_explicitly_muted(ctx):
		return
	var clean_surf := surface if FOOTSTEP_BANKS.has(surface) else "grass"
	if clean_surf == "swim":
		is_wet = false
		has_foliage = false
	# Tighter 18.0m camera radius for footsteps (11.5m when window is unfocused as background white noise)
	var far_r: float = 11.5 if UI.is_background_companion_mode() else 18.0
	var spatial_db := compute_spatial_atten_db(world_pos, ctx, 4.2, far_r) if (ctx != null and ctx.is_inside_tree()) else 0.0
	if spatial_db <= -900.0:
		return
	# Actor-scoped cooldown metadata (no unbounded per-actor keys in _last_play_ms);
	# a single sentinel key honors _last_play_ms.clear() resets in headless checks.
	if not _last_play_ms.has("__step_epoch__"):
		_step_cooldown_epoch += 1
		_last_play_ms["__step_epoch__"] = _step_cooldown_epoch
	var now_ms: int = Time.get_ticks_msec()
	if ctx != null:
		var prev_ep: int = int(ctx.get_meta("_mv_last_step_epoch", -1))
		var prev_ms: int = int(ctx.get_meta("_mv_last_step_ms", -999)) if prev_ep == _step_cooldown_epoch else -999
		if not ignore_cooldown and not is_landing and (now_ms - prev_ms < 90):
			return
		ctx.set_meta("_mv_last_step_epoch", _step_cooldown_epoch)
		ctx.set_meta("_mv_last_step_ms", now_ms)

	_footstep_variant_seq = (_footstep_variant_seq + 1) & 0x7FFFFFFF
	var gait := "walk"
	if is_landing:
		gait = "run"
	elif is_sneaking:
		gait = "sneak"
	elif run_ratio >= RUN_THRESHOLD:
		gait = "run"

	# Advancing each side independently avoids skipping every other pair on alternating steps.
	var side := int(is_right_foot)
	var cursor_key := "%s:%s:%d" % [clean_surf, gait, side]
	var pair: int = _next_step_pair.get(cursor_key, 0)
	_next_step_pair[cursor_key] = (pair + 1) % (4 if gait == "walk" else 2)
	var take := int(GAIT_START[gait]) + pair * 2 + side
	var cache_key := "fstep:%s:%d:%d:%d" % [clean_surf, take, int(is_wet), int(has_foliage)]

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
		"gait": gait,
		"take": take,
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

	if ctx == null:
		# Headless bank/layer inspection fallback when invoked without a live SceneTree node.
		if not _wav_cache.has(cache_key):
			_cache_footstep_wav(cache_key, _build_footstep_wav(clean_surf, take, is_wet, has_foliage))
		return
	if not ctx.is_inside_tree() or not UI._is_audio_enabled(ctx):
		return

	# Live playback uses dry base takes + paired secondary AudioStreamPlayer overlays for wet/foliage,
	# eliminating 10.6+ MB of pre-mixed PCM permutations and CPU mixing overhead.
	UI.ensure_audio_buses()
	var root_vp: Window = ctx.get_tree().root
	var eff_bus := target_bus if AudioServer.get_bus_index(target_bus) >= 0 else "SFX"
	var pl: AudioStreamPlayer = _acquire_footstep_player(root_vp)
	if pl == null:
		return
	pl.bus = eff_bus
	pl.stream = _get_or_build_base_footstep_wav(clean_surf, take)
	pl.pitch_scale = final_pitch
	pl.volume_db = final_db
	pl.play()

	if is_wet:
		var pl_wet: AudioStreamPlayer = _acquire_footstep_player(root_vp)
		if pl_wet != null:
			pl_wet.bus = eff_bus
			pl_wet.stream = _get_or_build_overlay_wav("wet", WATER_FILM, take)
			pl_wet.pitch_scale = final_pitch
			pl_wet.volume_db = final_db
			pl_wet.play()
	if has_foliage:
		var pl_fol: AudioStreamPlayer = _acquire_footstep_player(root_vp)
		if pl_fol != null:
			pl_fol.bus = eff_bus
			pl_fol.stream = _get_or_build_overlay_wav("fol", FOLIAGE, take)
			pl_fol.pitch_scale = final_pitch
			pl_fol.volume_db = final_db
			pl_fol.play()


static func play_instrument_note(
	block_id: String,
	ctx: Node,
	world_pos: Vector3 = Vector3.INF,
	vol_offset_db: float = 0.0
) -> void:
	if ctx == null or not ctx.is_inside_tree() or _is_explicitly_muted(ctx) or not UI._is_audio_enabled(ctx):
		return
	var spatial_db := compute_spatial_atten_db(world_pos, ctx, 4.5, 21.0)
	if spatial_db <= -900.0:
		return
	var total_offset_db := vol_offset_db + spatial_db
	var now_ms: int = Time.get_ticks_msec()
	var prev_inst_ms: int = int(ctx.get_meta("_mv_last_inst_ms", -999))
	if now_ms - prev_inst_ms < 145:
		return
	ctx.set_meta("_mv_last_inst_ms", now_ms)

	UI.ensure_audio_buses()
	var note_idx: int = MELODY_PHRASES[_melody_step % MELODY_PHRASES.size()]
	_melody_step += 1
	var bid: String = block_id.to_lower()
	if "guitar" in bid or "ukulele" in bid or "harp" in bid or "lute" in bid or "banjo" in bid:
		play_acoustic_guitar_note(PENTATONIC_HZ[note_idx], 0.48, note_idx <= 1, ctx, total_offset_db)
		return
	if "marimba" in bid or "xylophone" in bid or "kalimba" in bid:
		play_gyroid_percussion("marimba", PENTATONIC_HZ[note_idx], ctx, total_offset_db, "SFX")
		return
	if "drum" in bid or "bongo" in bid or "taiko" in bid:
		play_gyroid_percussion("bass_drum" if (note_idx % 2 == 0) else "woodblock", PENTATONIC_HZ[note_idx] * 0.55, ctx, total_offset_db, "SFX")
		return
	if "flute" in bid or "ocarina" in bid or "panpipe" in bid:
		play_gyroid_percussion("ocarina_hoot", PENTATONIC_HZ[note_idx], ctx, total_offset_db, "SFX")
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


static func play_resident_chirp(char_id: String, ctx: Node, world_pos: Vector3 = Vector3.INF) -> void:
	if ctx == null or not ctx.is_inside_tree() or _is_explicitly_muted(ctx) or not UI._is_audio_enabled(ctx):
		return
	var spatial_db := compute_spatial_atten_db(world_pos, ctx, 4.5, 22.0)
	if spatial_db <= -900.0:
		return
	var now_ms: int = Time.get_ticks_msec()
	var cid_l := char_id.strip_edges().to_lower()
	if ctx is Node3D and ctx.get("char_id") != null:
		if now_ms - int(ctx.get_meta("_mv_last_chirp_ms", -999)) < 260:
			return
		ctx.set_meta("_mv_last_chirp_ms", now_ms)
	else:
		if now_ms - int(_last_chirp_ms_by_id.get(cid_l, -999)) < 260:
			return
		if _last_chirp_ms_by_id.size() >= 32 and not _last_chirp_ms_by_id.has(cid_l):
			_last_chirp_ms_by_id.clear()
		_last_chirp_ms_by_id[cid_l] = now_ms

	UI.ensure_audio_buses()
	var h: int = absi(cid_l.hash()) % PENTATONIC_HZ.size()
	var cache_key: String = "chirp:%d" % h
	if not _wav_cache.has(cache_key):
		_wav_cache[cache_key] = _build_chirp_wav(PENTATONIC_HZ[h])
	var pl: AudioStreamPlayer = _acquire_player(ctx.get_tree().root)
	if pl == null:
		return
	pl.bus = "SFX"
	pl.stream = _wav_cache[cache_key]
	pl.pitch_scale = 1.0
	pl.volume_db = -12.5 + spatial_db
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


static func _acquire_from_pool(
	pool: Array[AudioStreamPlayer],
	root_vp: Window,
	target_size: int,
	name_prefix: String,
	default_db: float,
	is_footstep: bool
) -> AudioStreamPlayer:
	if root_vp == null:
		return null
	var i := pool.size() - 1
	while i >= 0:
		var p := pool[i]
		if not is_instance_valid(p):
			pool.remove_at(i)
		i -= 1
	var ready_now := root_vp.is_node_ready()
	while pool.size() < target_size:
		var pl := AudioStreamPlayer.new()
		pl.name = "%s_%d" % [name_prefix, pool.size()]
		pl.bus = "SFX"
		pl.volume_db = default_db
		if ready_now:
			root_vp.add_child(pl)
		if pl.get_parent() == null:
			root_vp.add_child.call_deferred(pl)
		pool.append(pl)
	var n := pool.size()
	if n <= 0:
		return null
	var start_i: int = (_footstep_ring_idx if is_footstep else _ring_idx) % n
	var first_in_tree: AudioStreamPlayer = null
	var first_in_tree_idx: int = -1
	for off in range(n):
		var idx := (start_i + off) % n
		var cand := pool[idx]
		if not cand.is_inside_tree():
			continue
		if first_in_tree == null:
			first_in_tree = cand
			first_in_tree_idx = idx
		if not cand.playing:
			if is_footstep:
				_footstep_ring_idx = (idx + 1) % n
			else:
				_ring_idx = (idx + 1) % n
			return cand
	if first_in_tree == null:
		return null
	if is_footstep:
		_footstep_ring_idx = (first_in_tree_idx + 1) % n
	else:
		_ring_idx = (first_in_tree_idx + 1) % n
	return first_in_tree


static func _acquire_player(root_vp: Window) -> AudioStreamPlayer:
	return _acquire_from_pool(_players, root_vp, _POOL_SIZE_SFX, "ValleyToyboxSfx", -11.5, false)


static func _acquire_footstep_player(root_vp: Window) -> AudioStreamPlayer:
	return _acquire_from_pool(_footstep_players, root_vp, _POOL_SIZE_FOOTSTEP, "ValleyFootstepSfx", -13.2, true)


static func _mix_step_layer(step: PackedByteArray, bank_path: String, take: int) -> void:
	var ov_id := "wet" if bank_path == WATER_FILM else "fol"
	var ov_wav := _get_or_build_overlay_wav(ov_id, bank_path, take)
	if ov_wav == null:
		return
	var layer := ov_wav.data
	for i in range(0, mini(step.size(), layer.size()), 2):
		var mixed := step.decode_s16(i) + layer.decode_s16(i)
		step.encode_s16(i, clampi(mixed, -32767, 32767))


static func _build_footstep_wav(surface: String, take: int, wet: bool, foliage: bool) -> AudioStreamWAV:
	var base_wav := _get_or_build_base_footstep_wav(surface, take)
	if base_wav == null:
		return null
	if not wet and not foliage:
		return base_wav
	var step := base_wav.data.duplicate()
	if wet:
		_mix_step_layer(step, WATER_FILM, take)
	if foliage:
		_mix_step_layer(step, FOLIAGE, take)
	return _pcm_stream(step)


static func _noise_at(i: int) -> float:
	## Stateless deterministic WHITE noise (murmur3 fmix32 integer hash).
	## The old LCG low-16-bit ramp was a 13.52 kHz aliased sawtooth (ZCR 0.6127),
	## which read as motor-like electronic buzz after the velvet LPF!
	var h: int = i & 0xFFFFFFFF
	h ^= h >> 16
	h = int(h * 0x85EBCA6B) & 0xFFFFFFFF
	h ^= h >> 13
	h = int(h * 0xC2B2AE35) & 0xFFFFFFFF
	h ^= h >> 16
	return float(h) / 2147483648.0 - 1.0


static func _pack_pcm(samples: PackedFloat32Array) -> AudioStreamWAV:
	var count: int = samples.size()
	var pcm := PackedByteArray()
	pcm.resize(count * 2)
	for i in range(count):
		var q: int = clampi(int(roundf(samples[i] * 32767.0)), -32767, 32767)
		var u: int = q & 0xFFFF
		pcm[i * 2] = u & 0xFF
		pcm[i * 2 + 1] = (u >> 8) & 0xFF
	return _pcm_stream(pcm)


static func _pcm_stream(pcm: PackedByteArray, mix_rate: int = SAMPLE_RATE) -> AudioStreamWAV:
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = mix_rate
	wav.stereo = false
	wav.data = pcm
	return wav


static func _build_instrument_note_wav(timbre: String, freq: float) -> AudioStreamWAV:
	var dur: float = 0.54 if timbre != "radio" else 0.28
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
			s = (sin(ph) * 0.60 + sin(ph * 1.003) * 0.17 + sin(ph * 2.003) * 0.19 * exp(-t * 4.0) + sin(ph * 3.01) * 0.08 * exp(-t * 15.0)) * env
		elif timbre == "gramophone":
			var f_v: float = freq * (1.0 + 0.0035 * sin(TAU * 4.8 * t))
			ph += TAU * f_v * inv_sr
			var env_g: float = exp(-t * 6.2) * minf(1.0, t / 0.010)
			s = (sin(ph) * 0.72 + sin(ph * 3.0) * 0.10 * exp(-t * 5.0) + sin(ph * 2.0) * 0.09) * env_g
		else:
			ph += TAU * freq * inv_sr
			var env_r: float = exp(-t * 10.8) * minf(1.0, t / 0.007)
			s = (sin(ph) * 0.64 + sin(ph * 2.0) * 0.20 + sin(ph * 3.0) * 0.09) * env_r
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
		var f: float = base_hz * (0.90 + 0.17 * sin(PI * u) + 0.06 * u)
		ph += TAU * f * inv_sr
		var env: float = sin(u * PI) * minf(1.0, t / 0.0065) * exp(-t * 13.5)
		buf[i] = (sin(ph) * 0.69 + sin(ph * 2.0) * (0.23 - 0.14 * u) + sin(ph * 3.0) * 0.06) * env * 0.25
	return _pack_pcm(buf)


static func _build_toybox_wav(kind: String) -> AudioStreamWAV:
	if INTERACTION_SOUNDS.has(kind):
		return INTERACTION_SOUNDS[kind]
	var dur: float = 0.11
	match kind:
		"cook_chime":
			dur = 0.340
		"meteor_chime":
			dur = 0.440
		"wish_confirm":
			dur = 0.520
		"cottage_fanfare":
			dur = 0.780
		"inauguration_chord":
			dur = 0.920
		"harbor_midnight_bell":
			dur = 1.380
		"step_grass", "step_snow":
			dur = 0.074
		"step_sand":
			dur = 0.086
		"step_wood", "step_stone":
			dur = 0.062
		"cursor":
			dur = 0.026
		"error":
			dur = 0.112
		_:
			return null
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
		var rel: float = smoothstep(0.0, minf(0.12, dur * 0.18), dur - t)
		var s: float = 0.0
		match kind:
			"cook_chime":
				var fn: float = 440.00 if t < 0.095 else (554.37 if t < 0.190 else 659.25)
				var lt: float = t if t < 0.095 else ((t - 0.095) if t < 0.190 else (t - 0.190))
				var env_ch: float = minf(1.0, lt / 0.0055) * exp(-lt * 18.5)
				s = (sin(TAU * fn * lt) * 0.75 + sin(TAU * fn * 2.0 * lt) * 0.15 + sin(TAU * fn * 3.98 * lt) * 0.08 * exp(-lt * 36.0)) * env_ch * 0.25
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
				s = acc * 0.16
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
				s = i_acc * 0.135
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
			"meteor_chime":
				# Warm felt-celesta starlight double-grace note (A5 880 Hz -> E6 1318.5 Hz, zero 4kHz piercing harmonic)
				var e1: float = minf(1.0, t / 0.008) * exp(-t * 5.0)
				var m1: float = (sin(TAU * 880.0 * t) * 0.80 + sin(TAU * 1760.0 * t) * 0.14) * e1
				var m2: float = 0.0
				if t >= 0.060:
					var t2: float = t - 0.060
					var e2: float = minf(1.0, t2 / 0.008) * exp(-t2 * 5.4)
					m2 = (sin(TAU * 1318.5 * t2) * 0.78 + sin(TAU * 2637.0 * t2) * 0.10) * e2
				s = (m1 + m2) * 0.16
			"wish_confirm":
				var w_freqs: Array[float] = [523.25, 659.25, 783.99, 1046.50]
				var w_starts: Array[float] = [0.00, 0.075, 0.150, 0.225]
				var w_acc: float = 0.0
				for wi in range(w_freqs.size()):
					var wt: float = t - w_starts[wi]
					if wt >= 0.0:
						var we: float = minf(1.0, wt / 0.0065) * exp(-wt * 6.4)
						w_acc += (sin(TAU * w_freqs[wi] * wt) * 0.78 + sin(TAU * w_freqs[wi] * 2.0 * wt) * 0.14) * we
				s = w_acc * 0.16
			"harbor_midnight_bell":
				# Warm resonant bronze Harbor Clock Tower strike (C4 hum + C5 prime + G5 fifth + C6 nominal)
				var b_atk: float = minf(1.0, t / 0.011)
				var b_hum: float = sin(TAU * 261.63 * t) * exp(-t * 1.95) * 0.44
				var b_prime: float = sin(TAU * 523.25 * t) * exp(-t * 2.85) * 0.34
				var b_fifth: float = sin(TAU * 783.99 * t) * exp(-t * 4.40) * 0.16
				var b_nom: float = sin(TAU * 1051.0 * t) * exp(-t * 6.20) * 0.10
				s = (b_hum + b_prime + b_fifth + b_nom) * b_atk * 0.34
			"cursor":
				var f_cu: float = lerpf(560.0, 440.0, clampf(t / dur, 0.0, 1.0))
				ph += TAU * f_cu * inv_sr
				s = sin(ph) * exp(-t * 140.0) * 0.22
			"error":
				if t < 0.044:
					var e_er1: float = minf(1.0, t / 0.0035) * exp(-t * 62.0)
					s = (sin(TAU * 220.0 * t) * 0.85 + sin(TAU * 330.0 * t) * 0.12) * e_er1 * 0.26
				elif t >= 0.056:
					var t_er2: float = t - 0.056
					var e_er2: float = minf(1.0, t_er2 / 0.0035) * exp(-t_er2 * 58.0)
					s = (sin(TAU * 185.0 * t_er2) * 0.86 + sin(TAU * 277.5 * t_er2) * 0.10) * e_er2 * 0.25
		buf[i] = clampf(s * atk * rel, -0.9, 0.9)
	return _pack_pcm(buf)


static func _get_or_build_guitar_root_wav(is_bass_thumb: bool) -> AudioStreamWAV:
	var cache_key := "guitar_root:b" if is_bass_thumb else "guitar_root:m"
	var existing := _wav_cache.get(cache_key, null) as AudioStreamWAV
	if existing != null:
		return existing
	var root_hz: float = _GUITAR_ROOT_BASS_HZ if is_bass_thumb else _GUITAR_ROOT_MELODY_HZ
	var dur: float = 0.72 if is_bass_thumb else 0.62
	var n := int(float(SAMPLE_RATE) * dur)
	var inv_sr := 1.0 / float(SAMPLE_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var ph := 0.0
	var decay := 4.4 if is_bass_thumb else 5.8
	for i in range(n):
		var t := float(i) * inv_sr
		var atk := minf(1.0, t / 0.0055)
		var rel := clampf((dur - t) / 0.028, 0.0, 1.0)
		var env := exp(-t * decay)
		var bright_env := exp(-t * 16.0)
		ph += TAU * root_hz * inv_sr
		var body := sin(ph) * 0.74 + sin(ph * 2.0) * (0.19 if is_bass_thumb else 0.25) * exp(-t * 2.4)
		var pluck := (sin(ph * 3.0) * 0.09 + sin(ph * 4.0) * 0.04) * bright_env
		var amp := 0.23 if is_bass_thumb else 0.26
		buf[i] = clampf((body + pluck) * env * atk * rel * amp, -0.88, 0.88)
	var wav := _pack_pcm(buf)
	_wav_cache[cache_key] = wav
	return wav


static func play_acoustic_guitar_note(
	freq_hz: float,
	_dur_sec: float,
	is_bass_thumb: bool,
	ctx: Node,
	vol_offset_db: float = 0.0
) -> void:
	## Procedural warm spruce-body acoustic guitar pluck for Saturday evening plaza concerts & indoor record players!
	if ctx == null or not ctx.is_inside_tree() or _is_explicitly_muted(ctx) or not UI._is_audio_enabled(ctx):
		return
	var f_clamped := clampf(freq_hz, 82.0, 1320.0)
	var root_hz := _GUITAR_ROOT_BASS_HZ if is_bass_thumb else _GUITAR_ROOT_MELODY_HZ
	UI.ensure_audio_buses()
	var pl: AudioStreamPlayer = _acquire_player(ctx.get_tree().root)
	if pl == null:
		return
	pl.bus = "SFX"
	pl.stream = _get_or_build_guitar_root_wav(is_bass_thumb)
	pl.pitch_scale = clampf(f_clamped / root_hz, 0.25, 4.0)
	pl.volume_db = (-8.0 if is_bass_thumb else -6.5) + vol_offset_db
	pl.play()


static func _get_or_build_gyroid_root_wav(canonical_timbre: String, root_hz: float) -> AudioStreamWAV:
	var key := "gyr_root:%s" % canonical_timbre
	var existing := _wav_cache.get(key, null) as AudioStreamWAV
	if existing != null:
		return existing
	var dur := 0.16
	match canonical_timbre:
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
		var wn := _noise_at(i + int(root_hz))
		var atk := minf(1.0, t / 0.005)
		var rel := clampf((dur - t) / 0.016, 0.0, 1.0)
		var s := 0.0
		match canonical_timbre:
			"bubble_pop":
				var fb := lerpf(root_hz * 0.72, root_hz * 1.44, clampf(t / 0.095, 0.0, 1.0))
				ph += TAU * fb * inv_sr
				s = sin(ph) * exp(-t * 24.0) * 0.34
			"woodblock":
				s = (sin(TAU * root_hz * t) * 0.72 + sin(TAU * root_hz * 2.42 * t) * 0.24) * exp(-t * 48.0) * 0.35
			"marimba":
				s = (sin(TAU * root_hz * t) * 0.82 + sin(TAU * root_hz * 4.0 * t) * 0.13 * exp(-t * 18.0)) * exp(-t * 14.0) * 0.32
			"shaker":
				lp = lp + 0.28 * (wn - lp)
				s = lp * sin(clampf(t / dur, 0.0, 1.0) * PI) * (0.28 + 0.09 * sin(TAU * 32.0 * t))
			"bass_drum":
				var fd := lerpf(root_hz * 1.50, root_hz * 0.58, clampf(t / 0.12, 0.0, 1.0))
				ph += TAU * fd * inv_sr
				s = sin(ph) * exp(-t * 14.5) * 0.42
			"ocarina_hoot":
				var vib := 1.0 + sin(TAU * 5.6 * t) * 0.016
				ph += TAU * root_hz * vib * inv_sr
				s = (sin(ph) * 0.84 + sin(ph * 2.0) * 0.09) * sin(clampf(t / dur, 0.0, 1.0) * PI) * 0.28
			"brass_bell":
				s = (sin(TAU * root_hz * t) * 0.68 + sin(TAU * root_hz * 2.756 * t) * 0.22 + sin(TAU * root_hz * 5.4 * t) * 0.07) * exp(-t * 8.8) * 0.24
			"spring_boing":
				var fs := root_hz * (1.0 + 0.32 * sin(TAU * 17.5 * t) * exp(-t * 6.2))
				ph += TAU * fs * inv_sr
				s = (sin(ph) * 0.80 + sin(ph * 2.0) * 0.15) * exp(-t * 8.2) * 0.32
			"siphon_coo":
				var fc := lerpf(root_hz * 0.92, root_hz * 1.06, sin(clampf(t / dur, 0.0, 1.0) * PI))
				ph += TAU * fc * inv_sr
				lp = lp + 0.12 * (wn - lp)
				s = (sin(ph) * 0.74 + lp * 0.26) * sin(clampf(t / dur, 0.0, 1.0) * PI) * 0.28
			_:
				s = sin(TAU * root_hz * t) * exp(-t * 20.0) * 0.28
		buf[i] = clampf(s * atk * rel, -0.88, 0.88)
	var wav := _pack_pcm(buf)
	_wav_cache[key] = wav
	return wav


static func get_last_gyroid_event() -> Dictionary:
	return _last_gyroid_event.duplicate(true)


static func _resolve_music_or_sfx_bus(bus_name: String) -> String:
	var req := bus_name.strip_edges()
	if not req.is_empty() and AudioServer.get_bus_index(req) >= 0:
		return req
	if AudioServer.get_bus_index("Music") >= 0:
		return "Music"
	return "SFX"


static func _companion_focus_duck_db(target_bus: String) -> float:
	# SFX bus is already ducked -7.5 dB by ValleyPocketUiTheme when window is unfocused;
	# mirror that gentle companion ducking on Music-bus diegetic voices so unfocused windows stay calm.
	if target_bus == "Music" and UI.is_background_companion_mode():
		return -7.5
	return 0.0


static func play_gyroid_percussion(
	timbre: String,
	hz: float,
	ctx: Node,
	vol_offset_db: float = 0.0,
	bus_name: String = "Music",
	world_pos: Vector3 = Vector3.INF
) -> void:
	## M7 Procedural Musical Gyroid Ensemble Synthesizer (9 distinct warm pixel timbres).
	## Routes through "Music" bus by default (inheriting 2800 Hz doorway LPF & companion focus ducking)
	## with outdoor camera-distance attenuation <= 14.0m when world_pos is finite.
	if ctx == null or not ctx.is_inside_tree() or _is_explicitly_muted(ctx) or not UI._is_audio_enabled(ctx):
		return
	var far_m: float = 11.0 if UI.is_background_companion_mode() else GYROID_OUTDOOR_FAR_M
	var spatial_db := compute_spatial_atten_db(world_pos, ctx, GYROID_OUTDOOR_NEAR_M, far_m)
	if spatial_db <= -900.0:
		return
	var clean_t := timbre.strip_edges().to_lower()
	var canonical_t := clean_t if _GYROID_ROOT_HZ.has(clean_t) else "_default"
	var root_hz: float = float(_GYROID_ROOT_HZ.get(canonical_t, 330.0))
	var f0 := clampf(hz, 70.0, 1800.0)
	UI.ensure_audio_buses()
	var pl: AudioStreamPlayer = _acquire_player(ctx.get_tree().root)
	if pl == null:
		return
	var target_bus := _resolve_music_or_sfx_bus(bus_name)
	var final_db := -9.0 + vol_offset_db + spatial_db + _companion_focus_duck_db(target_bus)
	pl.bus = target_bus
	pl.stream = _get_or_build_gyroid_root_wav(canonical_t, root_hz)
	pl.pitch_scale = clampf(f0 / root_hz, 0.75, 1.35) if canonical_t == "shaker" else clampf(f0 / root_hz, 0.25, 4.0)
	pl.volume_db = final_db
	_last_gyroid_event = {
		"timbre": canonical_t,
		"hz": f0,
		"bus": target_bus,
		"volume_db": final_db,
		"spatial_db": spatial_db,
		"world_pos": world_pos,
	}
	pl.play()


static func _get_or_build_raindrop_chime_wav() -> AudioStreamWAV:
	var cache_key := "raindrop_chime_root"
	var existing := _wav_cache.get(cache_key, null) as AudioStreamWAV
	if existing != null:
		return existing
	var dur: float = 0.44
	var n: int = int(float(SAMPLE_RATE) * dur)
	var inv_sr: float = 1.0 / float(SAMPLE_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var f0: float = RAINDROP_CHIME_ROOT_HZ
	for i in range(n):
		var t: float = float(i) * inv_sr
		var rel: float = clampf((dur - t) / 0.032, 0.0, 1.0)
		var env1: float = minf(1.0, t / 0.008) * exp(-t * 9.5)
		var s: float = (sin(TAU * f0 * t) * 0.78 + sin(TAU * f0 * 2.0 * t) * 0.14 * exp(-t * 14.0)) * env1
		if t >= 0.095:
			var t2: float = t - 0.095
			var env2: float = minf(1.0, t2 / 0.010) * exp(-t2 * 10.5)
			s += (sin(TAU * f0 * 1.5 * t2) * 0.76 + sin(TAU * f0 * 3.0 * t2) * 0.08) * env2 * 0.42
		buf[i] = clampf(s * 0.26 * rel, -0.85, 0.85)
	var wav := _pack_pcm(buf)
	_wav_cache[cache_key] = wav
	return wav


static func play_raindrop_chime_echo(
	freq_hz: float = RAINDROP_CHIME_ROOT_HZ,
	ctx: Node = null,
	world_pos: Vector3 = Vector3.INF,
	vol_offset_db: float = 0.0,
	bus_name: String = "Music"
) -> bool:
	## Subtle -14 dB raindrop chime echo helper, strictly active when the window is focused.
	if UI.is_background_companion_mode():
		return false
	if ctx == null or not ctx.is_inside_tree() or _is_explicitly_muted(ctx) or not UI._is_audio_enabled(ctx):
		return false
	var spatial_db := compute_spatial_atten_db(world_pos, ctx, 4.0, GYROID_OUTDOOR_FAR_M)
	if spatial_db <= -900.0:
		return false
	var now_ms: int = Time.get_ticks_msec()
	var prev_ms: int = int(_last_play_ms.get("__raindrop_chime__", -999))
	if now_ms - prev_ms < 220:
		return false
	_last_play_ms["__raindrop_chime__"] = now_ms

	UI.ensure_audio_buses()
	var pl: AudioStreamPlayer = _acquire_player(ctx.get_tree().root)
	if pl == null:
		return false
	var target_bus := _resolve_music_or_sfx_bus(bus_name)
	var target_hz := clampf(freq_hz if (is_finite(freq_hz) and freq_hz > 40.0) else RAINDROP_CHIME_ROOT_HZ, 220.0, 1480.0)
	pl.bus = target_bus
	pl.stream = _get_or_build_raindrop_chime_wav()
	pl.pitch_scale = clampf(target_hz / RAINDROP_CHIME_ROOT_HZ, 0.42, 2.8)
	pl.volume_db = RAINDROP_CHIME_BASE_DB + vol_offset_db + spatial_db
	pl.play()
	return true


static func compute_pentatonic_hz(root_hz: float, semitone_offset: int) -> float:
	## Quantizes a pentatonic semitone offset above root_hz into a warm playable frequency.
	var base := clampf(root_hz if (is_finite(root_hz) and root_hz > 20.0) else PENTATONIC_PIANO_ROOT_HZ, 110.0, 660.0)
	return clampf(base * pow(2.0, float(semitone_offset) / 12.0), 82.0, 1800.0)


static func _get_or_build_pentatonic_piano_root_wav() -> AudioStreamWAV:
	var cache_key := "pentatonic_piano_root"
	var existing := _wav_cache.get(cache_key, null) as AudioStreamWAV
	if existing != null:
		return existing
	var wav := _build_instrument_note_wav("piano", PENTATONIC_PIANO_ROOT_HZ)
	_wav_cache[cache_key] = wav
	return wav


static func play_pentatonic_voice(
	instrument_id: String,
	root_hz: float,
	semitone_offset: int,
	ctx: Node,
	world_pos: Vector3 = Vector3.INF,
	vol_offset_db: float = 0.0,
	bus_name: String = "Music"
) -> float:
	## Plays a quantized pentatonic instrument note from root_hz + semitone_offset.
	## Returns the quantized frequency in Hz (or 0.0 when suppressed/muted).
	var hz := compute_pentatonic_hz(root_hz, semitone_offset)
	if ctx == null or not ctx.is_inside_tree() or _is_explicitly_muted(ctx) or not UI._is_audio_enabled(ctx):
		return 0.0
	var far_m: float = 11.0 if UI.is_background_companion_mode() else GYROID_OUTDOOR_FAR_M
	var spatial_db := compute_spatial_atten_db(world_pos, ctx, 4.0, far_m)
	if spatial_db <= -900.0:
		return 0.0
	UI.ensure_audio_buses()
	var pl: AudioStreamPlayer = _acquire_player(ctx.get_tree().root)
	if pl == null:
		return 0.0

	var target_bus := _resolve_music_or_sfx_bus(bus_name)
	var bid := instrument_id.strip_edges().to_lower()
	var voice_wav: AudioStreamWAV = null
	var voice_root_hz: float = PENTATONIC_PIANO_ROOT_HZ
	var base_db: float = -9.5

	if "guitar" in bid or "ukulele" in bid or "harp" in bid or "lute" in bid or "banjo" in bid:
		var is_bass := hz < 220.0
		voice_wav = _get_or_build_guitar_root_wav(is_bass)
		voice_root_hz = _GUITAR_ROOT_BASS_HZ if is_bass else _GUITAR_ROOT_MELODY_HZ
		base_db = -7.5 if is_bass else -6.8
	elif "marimba" in bid or "xylophone" in bid or "kalimba" in bid or "noteblock" in bid:
		voice_root_hz = float(_GYROID_ROOT_HZ["marimba"])
		voice_wav = _get_or_build_gyroid_root_wav("marimba", voice_root_hz)
		base_db = -8.5
	elif "ocarina" in bid or "flute" in bid or "panpipe" in bid:
		voice_root_hz = float(_GYROID_ROOT_HZ["ocarina_hoot"])
		voice_wav = _get_or_build_gyroid_root_wav("ocarina_hoot", voice_root_hz)
		base_db = -9.0
	elif "bell" in bid or "chime" in bid or "celesta" in bid or "music_box" in bid:
		voice_root_hz = float(_GYROID_ROOT_HZ["brass_bell"])
		voice_wav = _get_or_build_gyroid_root_wav("brass_bell", voice_root_hz)
		base_db = -9.5
	elif "drum" in bid or "bongo" in bid or "taiko" in bid:
		voice_root_hz = float(_GYROID_ROOT_HZ["woodblock"])
		voice_wav = _get_or_build_gyroid_root_wav("woodblock", voice_root_hz)
		base_db = -8.5
	else:
		voice_root_hz = PENTATONIC_PIANO_ROOT_HZ
		voice_wav = _get_or_build_pentatonic_piano_root_wav()
		base_db = -9.5

	pl.bus = target_bus
	pl.stream = voice_wav
	pl.pitch_scale = clampf(hz / maxf(20.0, voice_root_hz), 0.25, 4.0)
	pl.volume_db = base_db + vol_offset_db + spatial_db + _companion_focus_duck_db(target_bus)
	pl.play()
	return hz
