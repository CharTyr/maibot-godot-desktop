extends RefCounted
class_name ValleyToyboxSfx
## Mai Valley · Recorded footsteps, toybox foley and felt-kalimba synth
## Uses phase-integrated oscillators, smooth cosine/exponential envelopes (zero digital pops),
## mellow Nintendo-style wooden/felt voicing, camera-focus 3D distance attenuation,
## and per-kind cooldown throttling routed through the SFX velvet LPF & compressor bus.

const UI = preload("res://scripts/valley_pocket_ui_theme.gd")

const INTERACTION_SOUNDS := {
	"tree_rustle": "res://assets/interactions/tree_rustle.wav",
	"apple_drop": "res://assets/interactions/apple_drop.wav",
	"crop_pluck": "res://assets/interactions/crop_pluck.wav",
	"water_pour": "res://assets/interactions/water_pour.wav",
	"tool_whoosh": "res://assets/interactions/tool_whoosh.wav",
	"campfire_crackle": "res://assets/interactions/campfire_crackle.wav",
	"bait_scatter": "res://assets/interactions/bait_scatter.wav",
	"rod_cast": "res://assets/interactions/rod_cast.wav",
	"water_plop": "res://assets/interactions/water_plop.wav",
	"fish_notice": "res://assets/interactions/fish_notice.wav",
	"fish_nibble": "res://assets/interactions/fish_nibble.wav",
	"fish_bite": "res://assets/interactions/fish_bite.wav",
	"fish_escape": "res://assets/interactions/fish_escape.wav",
	"reel_splash": "res://assets/interactions/reel_splash.wav",
	"dive_splash": "res://assets/interactions/dive_splash.wav",
	"lamp_on": "res://assets/interactions/lamp_on.wav",
	"lamp_off": "res://assets/interactions/lamp_off.wav",
	"curtain_open": "res://assets/interactions/curtain_open.wav",
	"curtain_close": "res://assets/interactions/curtain_close.wav",
	"hearth_on": "res://assets/interactions/hearth_on.wav",
	"furniture_pop": "res://assets/interactions/furniture_pop.wav",
	"door_step": "res://assets/interactions/door_step.wav",
	"wood_tap": "res://assets/interactions/wood_tap.wav",
}
static var _interaction_wav_cache: Dictionary = {}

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

# ==============================================================================
# 5-Tier Audio Priority Engine & Geometric/Zone Sound Occlusion (Variant 4)
# ==============================================================================
const PRIORITY_P0_CRITICAL: int = 0   # Player action / fish bite / fanfare / error (never dropped)
const PRIORITY_P1_DISCOVERY: int = 1  # Diegetic discovery cues / chimes / nibble / interaction
const PRIORITY_P2_FOLEY: int = 2      # Footsteps / tools / pours / splashes
const PRIORITY_P3_MUSIC: int = 3      # MIDI / vinyl / instruments (ducked smoothly by P0/P1)
const PRIORITY_P4_AMBIENT: int = 4    # Rustles / chirps / crowd explosions (aggressively coalesced & stolen)

const TIER_COUNT: int = 5
const TIER_VOICE_BUDGET: Array[int] = [6, 5, 5, 4, 3]
const TIER_COALESCE_MS: Array[int] = [0, 14, 24, 10, 42]
const TIER_JITTER_SPREAD: Array[float] = [0.008, 0.022, 0.048, 0.006, 0.068]
const TIER_BUS_NAMES: Array[String] = ["SFX_P0_Crit", "SFX_P1_Cue", "SFX_P2_Foley", "Music", "SFX_P4_Amb"]
const TIER_DEFAULT_CUTOFF_HZ: Array[float] = [9600.0, 7400.0, 5600.0, 7600.0, 5200.0]

const OCCL_MIN_CUTOFF_HZ: float = 420.0
const OCCL_OPEN_AIR_CUTOFF_HZ: float = 8200.0
const OCCL_CABIN_CLOSED_CUTOFF_HZ: float = 950.0
const OCCL_CABIN_CLOSED_DB: float = -16.5
const OCCL_WINDOW_OPEN_CUTOFF_HZ: float = 2850.0
const OCCL_WINDOW_OPEN_DB: float = -9.0
const OCCL_DOOR_OPEN_CUTOFF_HZ: float = 4100.0
const OCCL_DOOR_OPEN_DB: float = -3.5
const OCCL_TENT_CLOSED_CUTOFF_HZ: float = 2450.0
const OCCL_TENT_CLOSED_DB: float = -6.5
const OCCL_WALL_LAYER_DB: float = -4.2
const OCCL_CLIFF_LAYER_DB: float = -3.6
const OCCL_HARD_FLOOR_DB: float = -28.0
const SOFT_CEILING_DBFS: float = -1.0
const GOLDEN_RATIO: float = 0.61803398875

# Priority sidechain ducking targets (dB) when higher tier is active
const DUCK_FROM_P0_DB: Array[float] = [0.0, -2.0, -4.5, -6.5, -8.0]
const DUCK_FROM_P1_DB: Array[float] = [0.0, 0.0, -1.5, -3.5, -4.0]
const DUCK_ATTACK_RATE: float = 55.0   # ~18ms crisp attack
const DUCK_RELEASE_RATE: float = 3.2   # ~310ms warm musical release

static var _occlusion_buses_ready: bool = false
static var _tier_lpf_fx: Dictionary = {} # bus_name -> AudioEffectLowPassFilter
static var _tier_target_cutoff_hz: Dictionary = {} # bus_name -> float
static var _tier_target_db: Dictionary = {} # bus_name -> float
static var _tier_duck_db: Array[float] = [0.0, 0.0, 0.0, 0.0, 0.0]
static var _tier_target_duck_db: Array[float] = [0.0, 0.0, 0.0, 0.0, 0.0]
static var _tier_external_active: Array[int] = [0, 0, 0, 0, 0]
static var _tier_voices: Array[Dictionary] = [] # active priority voice records
static var _coalesce_buckets: Dictionary = {} # "tier:kind" -> {ms, count, voice_idx}
static var _kind_seq: Dictionary = {} # kind -> int (golden-ratio jitter cursor)
static var _kind_last_ms: Dictionary = {} # kind -> int (comb-filter spacing)
static var _voice_seq: int = 0
static var _last_occlusion_event: Dictionary = {}
static var _acoustic_zone_state: Dictionary = {
	"listener_indoor": false,
	"door_open_ratio": 0.0,
	"open_window_ratio": 0.0,
	"is_tent": false,
	"roof_overhead": false,
	"wall_layers": 0,
	"cliff_layers": 0,
	"obstacle_boxes": [],
}
static var _priority_stats: Dictionary = {
	"submitted_total": 0,
	"played_total": 0,
	"coalesced_total": 0,
	"stolen_total": 0,
	"dropped_total": 0,
	"p0_dropped": 0,
	"clip_events": 0,
	"peak_combined_db": -96.0,
	"played_by_tier": [0, 0, 0, 0, 0],
	"coalesced_by_tier": [0, 0, 0, 0, 0],
	"stolen_by_tier": [0, 0, 0, 0, 0],
	"dropped_by_tier": [0, 0, 0, 0, 0],
	"max_concurrent_voices": 0,
}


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
			var view_id := ""
			if ik.has_method("get_view_cid"):
				view_id = String(ik.call("get_view_cid")).strip_edges().to_lower()
			if view_id.is_empty() and ik.get("controlled_cid") != null:
				view_id = String(ik.get("controlled_cid")).strip_edges().to_lower()
			if not view_id.is_empty() and view_id != "clover":
				var in_npcs: Variant = (in_st as Node).get("_indoor_npc_actors")
				if in_npcs is Dictionary and (in_npcs as Dictionary).has(view_id):
					var npc_in: Variant = (in_npcs as Dictionary)[view_id]
					if npc_in != null and is_instance_valid(npc_in) and npc_in.get("current_anchor_pos") is Vector3:
						return npc_in.get("current_anchor_pos") as Vector3
				if ik.has_method("get_resident_actor"):
					var r_act: Variant = ik.call("get_resident_actor", view_id)
					if r_act != null and is_instance_valid(r_act) and (in_st as Node).is_ancestor_of(r_act as Node) and r_act.get("current_anchor_pos") is Vector3:
						return r_act.get("current_anchor_pos") as Vector3
				return Vector3.ZERO
			var pa_in: Variant = ik.get("player_actor")
			if pa_in != null and is_instance_valid(pa_in) and pa_in.get("current_anchor_pos") is Vector3:
				var pa_pos := pa_in.get("current_anchor_pos") as Vector3
				# Guard against outdoor coordinates when viewing an active interior stage (rooms span <= 26x20m around origin).
				if absf(pa_pos.x) <= 18.0 and absf(pa_pos.z) <= 18.0:
					return pa_pos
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


static func classify_sfx_priority(kind: String) -> int:
	## Deterministic 5-tier classification: P0 critical > P1 discovery > P2 foley > P3 music > P4 ambient/crowd.
	var k := kind.strip_edges().to_lower()
	if k in ["fish_bite", "wish_confirm", "cottage_fanfare", "inauguration_chord", "error", "door_step", "tool_whoosh", "rod_cast", "reel_splash", "critical", "player_action"]:
		return PRIORITY_P0_CRITICAL
	if k in ["fish_notice", "fish_nibble", "fish_escape", "cook_chime", "meteor_chime", "harbor_midnight_bell", "apple_drop", "crop_pluck", "lamp_on", "lamp_off", "curtain_open", "curtain_close", "hearth_on", "furniture_pop", "discovery_cue", "aroma_chime", "curiosity_cue"]:
		return PRIORITY_P1_DISCOVERY
	if k.begins_with("step_") or k in ["footstep", "wood_tap", "water_pour", "bait_scatter", "water_plop", "dive_splash", "cursor", "tool_switch"]:
		return PRIORITY_P2_FOLEY
	if k.begins_with("inst") or k.begins_with("gyroid") or k.begins_with("guitar") or k.begins_with("pentatonic") or k in ["raindrop_chime", "vinyl", "midi_note"]:
		return PRIORITY_P3_MUSIC
	return PRIORITY_P4_AMBIENT


static func ensure_occlusion_buses() -> void:
	## Creates 4 dedicated priority/occlusion sub-buses routed cleanly into "SFX"
	## (leaving existing SFX / Ambience / Music bus contracts 100% intact).
	UI.ensure_audio_buses()
	if _occlusion_buses_ready:
		return
	_occlusion_buses_ready = true
	var specs: Array[Array] = [
		["SFX_P0_Crit", "SFX", TIER_DEFAULT_CUTOFF_HZ[PRIORITY_P0_CRITICAL]],
		["SFX_P1_Cue", "SFX", TIER_DEFAULT_CUTOFF_HZ[PRIORITY_P1_DISCOVERY]],
		["SFX_P2_Foley", "SFX", TIER_DEFAULT_CUTOFF_HZ[PRIORITY_P2_FOLEY]],
		["SFX_P4_Amb", "SFX", TIER_DEFAULT_CUTOFF_HZ[PRIORITY_P4_AMBIENT]],
	]
	for sp in specs:
		var bname := String(sp[0])
		var send_to := String(sp[1])
		var init_hz := float(sp[2])
		var idx: int = AudioServer.get_bus_index(bname)
		if idx < 0:
			AudioServer.add_bus()
			idx = AudioServer.bus_count - 1
			AudioServer.set_bus_name(idx, bname)
			AudioServer.set_bus_send(idx, send_to)
		var lpf: AudioEffectLowPassFilter = null
		for ei in range(AudioServer.get_bus_effect_count(idx)):
			var fx := AudioServer.get_bus_effect(idx, ei)
			if fx is AudioEffectLowPassFilter:
				lpf = fx as AudioEffectLowPassFilter
				break
		if lpf == null:
			lpf = AudioEffectLowPassFilter.new()
			lpf.cutoff_hz = init_hz
			lpf.resonance = 0.20
			lpf.db = AudioEffectFilter.FILTER_12DB
			AudioServer.add_bus_effect(idx, lpf)
		_tier_lpf_fx[bname] = lpf
		_tier_target_cutoff_hz[bname] = init_hz
		_tier_target_db[bname] = 0.0
	var mus_idx: int = AudioServer.get_bus_index("Music")
	if mus_idx >= 0 and not _tier_lpf_fx.has("Music"):
		for ei in range(AudioServer.get_bus_effect_count(mus_idx)):
			var mfx := AudioServer.get_bus_effect(mus_idx, ei)
			if mfx is AudioEffectLowPassFilter:
				_tier_lpf_fx["Music"] = mfx as AudioEffectLowPassFilter
				_tier_target_cutoff_hz["Music"] = TIER_DEFAULT_CUTOFF_HZ[PRIORITY_P3_MUSIC]
				break


static func set_acoustic_zone_state(state: Dictionary) -> void:
	for k in state.keys():
		_acoustic_zone_state[k] = state[k]


static func get_acoustic_zone_state() -> Dictionary:
	return _acoustic_zone_state.duplicate(true)


static func get_last_occlusion_event() -> Dictionary:
	return _last_occlusion_event.duplicate(true)


static func _point_in_obstructed_box(p: Vector3, box: Dictionary) -> bool:
	var min_y: float = float(box.get("min_y", -0.5))
	var top_y: float = float(box.get("top_y", 6.0))
	var raw_c: Variant = box.get("center", Vector2.ZERO)
	var c := Vector2.ZERO
	var he_v: Variant = box.get("half_extents", null)
	if raw_c is Vector3:
		var c3 := raw_c as Vector3
		c = Vector2(c3.x, c3.z)
		if not box.has("min_y") and he_v is Vector3:
			min_y = c3.y - (he_v as Vector3).y
			top_y = c3.y + (he_v as Vector3).y
	elif raw_c is Vector2:
		c = raw_c as Vector2
	if p.y < min_y or p.y > top_y:
		return false
	var raw_ax: Variant = box.get("axis", Vector2(1.0, 0.0))
	var ax: Vector2 = (raw_ax as Vector2) if raw_ax is Vector2 else Vector2(1.0, 0.0)
	var def_hw: float = (he_v as Vector3).x if he_v is Vector3 else 1.0
	var def_hd: float = (he_v as Vector3).z if he_v is Vector3 else 1.0
	var hw: float = maxf(0.25, float(box.get("hw", def_hw)))
	var hd: float = maxf(0.25, float(box.get("hd", def_hd)))
	var az := Vector2(-ax.y, ax.x)
	var d := Vector2(p.x - c.x, p.z - c.y)
	var lx := absf(d.dot(ax))
	var lz := absf(d.dot(az))
	return lx <= hw and lz <= hd


static func _raymarch_voxel_and_box_obstructions(
	src_pos: Vector3,
	lst_pos: Vector3,
	zone_ctx: Dictionary
) -> Vector2i:
	## Returns Vector2i(wall_layers, cliff_layers) by ray-marching <= 0.5m steps
	## against building OBBs, 1m voxel blocks, and tile_map cliff elevations.
	var dist_3d := src_pos.distance_to(lst_pos)
	if dist_3d < 0.75:
		return Vector2i.ZERO
	var boxes: Array = zone_ctx.get("obstacle_boxes", _acoustic_zone_state.get("obstacle_boxes", [])) as Array
	var tile_map: Variant = zone_ctx.get("tile_map", null)
	var has_geom := (not boxes.is_empty()) or (tile_map != null)
	if not has_geom:
		return Vector2i.ZERO
	var steps := clampi(int(ceilf(dist_3d / 0.5)), 2, 48)
	var wall_hits: int = 0
	var cliff_hits: int = 0
	var prev_in_wall: bool = false
	var prev_in_cliff: bool = false
	var seen_cells: Dictionary = {}
	for i in range(1, steps):
		var u := float(i) / float(steps)
		var sp := lst_pos.lerp(src_pos, u)
		var in_wall := false
		for bv in boxes:
			if bv is Dictionary and _point_in_obstructed_box(sp, bv as Dictionary):
				in_wall = true
				break
		var in_cliff := false
		if tile_map != null and tile_map.has_method("world_to_cell"):
			var cell: Vector2i = tile_map.call("world_to_cell", sp.x, sp.z) as Vector2i
			if not seen_cells.has(cell):
				seen_cells[cell] = true
				if tile_map.has_method("in_bounds") and bool(tile_map.call("in_bounds", cell.x, cell.y)):
					if tile_map.has_method("has_any_voxel_block_in_cell") and bool(tile_map.call("has_any_voxel_block_in_cell", cell.x, cell.y)):
						in_wall = true
					if tile_map.has_method("world_surface_y"):
						var surf_y := float(tile_map.call("world_surface_y", sp.x, sp.z))
						if surf_y > sp.y + 0.85:
							in_cliff = true
		if in_wall and not prev_in_wall:
			wall_hits += 1
		if in_cliff and not prev_in_cliff:
			cliff_hits += 1
		prev_in_wall = in_wall
		prev_in_cliff = in_cliff
	return Vector2i(mini(wall_hits, 6), mini(cliff_hits, 6))


static func compute_sound_occlusion(
	source_pos: Vector3,
	listener_pos: Vector3,
	zone_ctx: Dictionary = {}
) -> Dictionary:
	## Computes physically grounded geometric + zone sound occlusion:
	## - Indoor/outdoor doorway & window portal interpolation (wood cabin vs canvas tent)
	## - 1m voxel wall / building OBB / cliff obstruction ray-march
	## - Smooth exponential LPF cutoff Hz & dB attenuation + stereo lateral pan
	var listener_in: bool = bool(zone_ctx.get("listener_indoor", _acoustic_zone_state.get("listener_indoor", false)))
	var source_in: bool = bool(zone_ctx.get("source_indoor", listener_in))
	var door_open: float = clampf(float(zone_ctx.get("door_open_ratio", _acoustic_zone_state.get("door_open_ratio", 0.0))), 0.0, 1.0)
	var win_open: float = clampf(float(zone_ctx.get("open_window_ratio", _acoustic_zone_state.get("open_window_ratio", 0.0))), 0.0, 1.0)
	var is_tent: bool = bool(zone_ctx.get("is_tent", _acoustic_zone_state.get("is_tent", false)))
	var roof_over: bool = bool(zone_ctx.get("roof_overhead", _acoustic_zone_state.get("roof_overhead", false)))

	var wall_layers: int = maxi(0, int(zone_ctx.get("wall_layers", _acoustic_zone_state.get("wall_layers", 0))))
	var cliff_layers: int = maxi(0, int(zone_ctx.get("cliff_layers", _acoustic_zone_state.get("cliff_layers", 0))))
	if source_pos.is_finite() and listener_pos.is_finite():
		var march := _raymarch_voxel_and_box_obstructions(source_pos, listener_pos, zone_ctx)
		wall_layers = maxi(wall_layers, march.x)
		cliff_layers = maxi(cliff_layers, march.y)

	var cutoff_hz: float = OCCL_OPEN_AIR_CUTOFF_HZ
	var atten_db: float = 0.0
	var zone_mismatch: bool = (source_in != listener_in)

	if zone_mismatch:
		if is_tent:
			cutoff_hz = lerpf(OCCL_TENT_CLOSED_CUTOFF_HZ, 4300.0, maxf(door_open, win_open * 0.6))
			atten_db += lerpf(OCCL_TENT_CLOSED_DB, -2.0, maxf(door_open, win_open * 0.6))
		else:
			# Window contributes partial acoustic opening; doorway opens nearly full portal.
			var win_hz := lerpf(OCCL_CABIN_CLOSED_CUTOFF_HZ, OCCL_WINDOW_OPEN_CUTOFF_HZ, win_open)
			var win_db := lerpf(OCCL_CABIN_CLOSED_DB, OCCL_WINDOW_OPEN_DB, win_open)
			cutoff_hz = lerpf(win_hz, OCCL_DOOR_OPEN_CUTOFF_HZ, door_open)
			atten_db += lerpf(win_db, OCCL_DOOR_OPEN_DB, door_open)
	elif roof_over:
		# Under an outdoor roof/eave: soft cozy damping without full wall muffle.
		cutoff_hz = minf(cutoff_hz, 5200.0)
		atten_db += -1.5

	if wall_layers > 0:
		cutoff_hz *= pow(0.60, float(wall_layers))
		atten_db += OCCL_WALL_LAYER_DB * float(wall_layers)
	if cliff_layers > 0:
		cutoff_hz *= pow(0.66, float(cliff_layers))
		atten_db += OCCL_CLIFF_LAYER_DB * float(cliff_layers)

	cutoff_hz = clampf(cutoff_hz, OCCL_MIN_CUTOFF_HZ, OCCL_OPEN_AIR_CUTOFF_HZ)
	atten_db = clampf(atten_db, OCCL_HARD_FLOOR_DB, 0.0)
	var occl_factor := clampf((OCCL_OPEN_AIR_CUTOFF_HZ - cutoff_hz) / (OCCL_OPEN_AIR_CUTOFF_HZ - OCCL_MIN_CUTOFF_HZ), 0.0, 1.0)
	var pan := 0.0
	if source_pos.is_finite() and listener_pos.is_finite():
		var dx := source_pos.x - listener_pos.x
		var dz := source_pos.z - listener_pos.z
		var dist := maxf(1.0, sqrt(dx * dx + dz * dz))
		pan = clampf((dx / dist) * 0.85, -0.85, 0.85)
	var result := {
		"cutoff_hz": cutoff_hz,
		"atten_db": atten_db,
		"occlusion": occl_factor,
		"pan": pan,
		"wall_layers": wall_layers,
		"cliff_layers": cliff_layers,
		"zone_mismatch": zone_mismatch,
		"door_open_ratio": door_open,
		"open_window_ratio": win_open,
		"is_tent": is_tent,
	}
	_last_occlusion_event = result
	return result


static func apply_bus_occlusion_state(cutoff_hz: float, atten_db: float, tier: int, immediate: bool = false) -> void:
	ensure_occlusion_buses()
	var t := clampi(tier, 0, TIER_COUNT - 1)
	var bname := TIER_BUS_NAMES[t]
	var max_hz := TIER_DEFAULT_CUTOFF_HZ[t]
	var target_hz := clampf(cutoff_hz, OCCL_MIN_CUTOFF_HZ, max_hz)
	# Keep P0 critical actions readable even through doors while still feeling spatially placed.
	if t == PRIORITY_P0_CRITICAL:
		target_hz = maxf(target_hz, 2600.0)
	_tier_target_cutoff_hz[bname] = target_hz
	_tier_target_db[bname] = clampf(atten_db, OCCL_HARD_FLOOR_DB, 0.0)
	if immediate and _tier_lpf_fx.has(bname):
		(_tier_lpf_fx[bname] as AudioEffectLowPassFilter).cutoff_hz = target_hz


static func _compute_comb_filter_pitch(kind: String, tier: int, pitch_jitter: float, now_ms: int) -> float:
	var seq: int = int(_kind_seq.get(kind, 0)) + 1
	_kind_seq[kind] = seq
	var last_ms: int = int(_kind_last_ms.get(kind, -9999))
	_kind_last_ms[kind] = now_ms
	var base_spread: float = maxf(pitch_jitter, TIER_JITTER_SPREAD[clampi(tier, 0, TIER_COUNT - 1)])
	# Boost de-phasing spread slightly when the same sound fires rapidly (prevents comb filtering)
	var dt_ms := maxi(0, now_ms - last_ms)
	if dt_ms < 180:
		base_spread *= 1.35
	var frac := fposmod(float(seq) * GOLDEN_RATIO, 1.0)
	return clampf(1.0 + (frac * 2.0 - 1.0) * base_spread, 0.65, 1.65)


static func _estimate_combined_db(extra_db: float = -999.0) -> float:
	var sum_lin_sq := 0.0
	for v in _tier_voices:
		var t_i := clampi(int(v.get("tier", PRIORITY_P4_AMBIENT)), 0, TIER_COUNT - 1)
		var v_db := float(v.get("final_db", -24.0)) + _tier_duck_db[t_i]
		var lin := db_to_linear(v_db)
		sum_lin_sq += lin * lin
	if extra_db > -200.0:
		var e_lin := db_to_linear(extra_db)
		sum_lin_sq += e_lin * e_lin
	if sum_lin_sq <= 1e-10:
		return -96.0
	return linear_to_db(sqrt(sum_lin_sq))


static func _count_voices_in_tier(tier: int) -> int:
	var n := 0
	for v in _tier_voices:
		if int(v.get("tier", -1)) == tier:
			n += 1
	return n + _tier_external_active[clampi(tier, 0, TIER_COUNT - 1)]


static func _find_steal_victim_index(requesting_tier: int) -> int:
	## Steals lowest-priority (highest tier number) oldest/quietest voice strictly below requesting_tier.
	## P0 can also steal oldest same-tier P0 only as a last resort so P0 is NEVER dropped!
	var best_idx := -1
	var best_tier := -1
	var best_score := -1e9
	for i in range(_tier_voices.size()):
		var v := _tier_voices[i]
		var vt := int(v.get("tier", PRIORITY_P4_AMBIENT))
		if vt < requesting_tier:
			continue
		if vt == requesting_tier and requesting_tier != PRIORITY_P0_CRITICAL:
			continue
		var age_ms := float(int(v.get("expire_ms", 0)) - int(v.get("start_ms", 0)))
		var quiet_score := -float(v.get("final_db", -12.0))
		var sc := float(vt) * 1000.0 + quiet_score * 5.0 - float(int(v.get("seq", 0))) * 0.01 + age_ms * 0.001
		if vt > best_tier or (vt == best_tier and sc > best_score):
			best_tier = vt
			best_score = sc
			best_idx = i
	return best_idx


static func _recompute_duck_targets() -> void:
	var has_p0 := _count_voices_in_tier(PRIORITY_P0_CRITICAL) > 0
	var has_p1 := _count_voices_in_tier(PRIORITY_P1_DISCOVERY) > 0
	for t in range(TIER_COUNT):
		var target := 0.0
		if has_p0:
			target = minf(target, DUCK_FROM_P0_DB[t])
		if has_p1:
			target = minf(target, DUCK_FROM_P1_DB[t])
		_tier_target_duck_db[t] = target


static func submit_prioritized_sfx(
	kind: String,
	priority: int = -1,
	ctx: Node = null,
	world_pos: Vector3 = Vector3.INF,
	vol_offset_db: float = 0.0,
	pitch_override: float = -1.0,
	zone_ctx: Dictionary = {},
	now_ms_override: int = -1,
	duration_ms: int = 240
) -> Dictionary:
	## 5-Tier Audio Priority Arbiter:
	## - Burst coalescing with equal-power sqrt gain cap
	## - Golden-ratio comb-filter pitch jitter
	## - Geometric + zone LPF/dB sound occlusion
	## - Strict voice-stealing guaranteeing 0 dropped P0 critical SFX
	## - Smooth sidechain ducking + soft-ceiling anti-clip limiter
	var tier := clampi(priority if priority >= 0 else classify_sfx_priority(kind), 0, TIER_COUNT - 1)
	var now_ms := now_ms_override if now_ms_override >= 0 else Time.get_ticks_msec()
	_prune_expired_voices(now_ms)
	_priority_stats["submitted_total"] = int(_priority_stats["submitted_total"]) + 1

	var spatial_db := 0.0
	var listener_pos := Vector3.INF
	if ctx != null and ctx.is_inside_tree():
		spatial_db = compute_spatial_atten_db(world_pos, ctx)
		if spatial_db <= -900.0 and tier != PRIORITY_P0_CRITICAL:
			_priority_stats["dropped_total"] = int(_priority_stats["dropped_total"]) + 1
			var d_arr := _priority_stats["dropped_by_tier"] as Array
			d_arr[tier] = int(d_arr[tier]) + 1
			return {"accepted": false, "coalesced": false, "stolen": false, "dropped": true, "reason": "spatial_cull", "tier": tier, "clipped": false}
		listener_pos = resolve_listener_world_pos(ctx)
	elif zone_ctx.has("listener_pos") and zone_ctx["listener_pos"] is Vector3:
		listener_pos = zone_ctx["listener_pos"] as Vector3

	var occl := compute_sound_occlusion(world_pos, listener_pos, zone_ctx)
	var occl_db := float(occl["atten_db"])
	# P0 player feedback retains high clarity even near doors/walls (capped at -4.5 dB).
	if tier == PRIORITY_P0_CRITICAL:
		occl_db = maxf(occl_db * 0.35, -4.5)
	var cutoff_hz := float(occl["cutoff_hz"])
	var bus_name := TIER_BUS_NAMES[tier]

	# 1. Burst Coalescing (never coalesce P0 critical SFX!)
	var coal_win := TIER_COALESCE_MS[tier]
	var bucket_key := "%d:%s" % [tier, kind]
	if coal_win > 0 and _coalesce_buckets.has(bucket_key):
		var bk := _coalesce_buckets[bucket_key] as Dictionary
		if now_ms - int(bk.get("ms", -9999)) < coal_win:
			var new_cnt := int(bk.get("count", 1)) + 1
			bk["count"] = new_cnt
			_priority_stats["coalesced_total"] = int(_priority_stats["coalesced_total"]) + 1
			var c_arr := _priority_stats["coalesced_by_tier"] as Array
			c_arr[tier] = int(c_arr[tier]) + 1
			# Equal-power sqrt headroom bump, strictly clamped below clipping ceiling.
			var vidx := int(bk.get("voice_idx", -1))
			if vidx >= 0 and vidx < _tier_voices.size():
				var cur_v := _tier_voices[vidx]
				var bump_db := minf(3.0, log(float(new_cnt)) / log(10.0) * 3.5)
				cur_v["final_db"] = minf(SOFT_CEILING_DBFS - 2.0, float(cur_v.get("base_db", -12.0)) + bump_db)
			return {
				"accepted": false,
				"coalesced": true,
				"stolen": false,
				"dropped": false,
				"reason": "coalesced_burst",
				"tier": tier,
				"bus": bus_name,
				"cutoff_hz": cutoff_hz,
				"occlusion_db": occl_db,
				"spatial_db": spatial_db,
				"pitch_scale": 1.0,
				"clipped": false,
			}

	# 2. Voice Budget & Priority Stealing
	var tier_cap := TIER_VOICE_BUDGET[tier]
	var max_total_pool := 18
	var stolen := false
	if _count_voices_in_tier(tier) >= tier_cap or _tier_voices.size() >= max_total_pool:
		var victim_idx := _find_steal_victim_index(tier)
		if victim_idx < 0:
			if tier == PRIORITY_P0_CRITICAL and not _tier_voices.is_empty():
				victim_idx = 0
			else:
				_priority_stats["dropped_total"] = int(_priority_stats["dropped_total"]) + 1
				var d_arr2 := _priority_stats["dropped_by_tier"] as Array
				d_arr2[tier] = int(d_arr2[tier]) + 1
				if tier == PRIORITY_P0_CRITICAL:
					_priority_stats["p0_dropped"] = int(_priority_stats["p0_dropped"]) + 1
				return {"accepted": false, "coalesced": false, "stolen": false, "dropped": true, "reason": "voice_budget_full", "tier": tier, "clipped": false}
		var victim := _tier_voices[victim_idx]
		var vt := clampi(int(victim.get("tier", PRIORITY_P4_AMBIENT)), 0, TIER_COUNT - 1)
		_tier_voices.remove_at(victim_idx)
		_priority_stats["stolen_total"] = int(_priority_stats["stolen_total"]) + 1
		var s_arr := _priority_stats["stolen_by_tier"] as Array
		s_arr[vt] = int(s_arr[vt]) + 1
		stolen = true

	# 3. Comb-Filter Pitch Jitter + Smooth Sidechain Headroom + Anti-Clip Limiter
	var pitch_scale := clampf(pitch_override, 0.5, 2.2) if pitch_override > 0.05 else _compute_comb_filter_pitch(kind, tier, 0.0, now_ms)
	var base_db := -11.5 + vol_offset_db + spatial_db + occl_db
	var final_db := base_db + _tier_duck_db[tier]
	var combined_db := _estimate_combined_db(final_db)
	var clipped := false
	if combined_db > SOFT_CEILING_DBFS:
		# Soft ceiling trim prevents digital clipping under 200+ simultaneous bursts!
		var trim := combined_db - SOFT_CEILING_DBFS
		final_db -= trim
		combined_db = _estimate_combined_db(final_db)
		if combined_db > SOFT_CEILING_DBFS + 0.05:
			clipped = true
			_priority_stats["clip_events"] = int(_priority_stats["clip_events"]) + 1
	_priority_stats["peak_combined_db"] = maxf(float(_priority_stats["peak_combined_db"]), combined_db)

	_voice_seq += 1
	var vrec := {
		"seq": _voice_seq,
		"kind": kind,
		"tier": tier,
		"bus": bus_name,
		"start_ms": now_ms,
		"expire_ms": now_ms + maxi(40, duration_ms),
		"base_db": base_db,
		"final_db": final_db,
		"cutoff_hz": cutoff_hz,
		"pitch_scale": pitch_scale,
	}
	_tier_voices.append(vrec)
	if coal_win > 0:
		_coalesce_buckets[bucket_key] = {"ms": now_ms, "count": 1, "seq": _voice_seq}
	_priority_stats["played_total"] = int(_priority_stats["played_total"]) + 1
	var p_arr := _priority_stats["played_by_tier"] as Array
	p_arr[tier] = int(p_arr[tier]) + 1
	_priority_stats["max_concurrent_voices"] = maxi(int(_priority_stats["max_concurrent_voices"]), _tier_voices.size())

	_recompute_duck_targets()
	apply_bus_occlusion_state(cutoff_hz, occl_db, tier, false)

	# 4. Live AudioStreamPlayer playback when inside a valid SceneTree
	if ctx != null and ctx.is_inside_tree() and not _is_explicitly_muted(ctx) and UI._is_audio_enabled(ctx):
		var wav: AudioStreamWAV = _wav_cache.get(kind, null) as AudioStreamWAV
		if wav == null:
			wav = _build_toybox_wav(kind)
			if wav != null:
				_wav_cache[kind] = wav
		if wav != null:
			var pl: AudioStreamPlayer = _acquire_player(ctx.get_tree().root)
			if pl != null:
				pl.bus = bus_name if AudioServer.get_bus_index(bus_name) >= 0 else "SFX"
				pl.stream = wav
				pl.pitch_scale = pitch_scale
				pl.volume_db = final_db
				pl.play()

	return {
		"accepted": true,
		"coalesced": false,
		"stolen": stolen,
		"dropped": false,
		"reason": "played",
		"tier": tier,
		"bus": bus_name,
		"cutoff_hz": cutoff_hz,
		"occlusion_db": occl_db,
		"spatial_db": spatial_db,
		"pitch_scale": pitch_scale,
		"final_db": final_db,
		"combined_db": combined_db,
		"voice_slot": _tier_voices.size() - 1,
		"clipped": clipped,
	}


static func _prune_expired_voices(now_ms: int) -> void:
	var i := _tier_voices.size() - 1
	while i >= 0:
		if int(_tier_voices[i].get("expire_ms", 0)) <= now_ms:
			_tier_voices.remove_at(i)
		i -= 1


static func tick_acoustic_engine(dt: float, now_ms_override: int = -1) -> void:
	## Smoothly advances voice expirations, per-tier sidechain ducking envelopes, and bus LPF cutoffs.
	var cdt := clampf(dt, 0.0, 0.25)
	var now_ms := now_ms_override if now_ms_override >= 0 else Time.get_ticks_msec()
	_prune_expired_voices(now_ms)
	_recompute_duck_targets()
	for t in range(TIER_COUNT):
		var cur_d := _tier_duck_db[t]
		var tgt_d := _tier_target_duck_db[t]
		var rate := DUCK_ATTACK_RATE if tgt_d < cur_d else DUCK_RELEASE_RATE
		_tier_duck_db[t] = lerpf(cur_d, tgt_d, 1.0 - exp(-cdt * rate))
		if absf(_tier_duck_db[t] - tgt_d) < 0.01:
			_tier_duck_db[t] = tgt_d
	if _occlusion_buses_ready:
		var k_lpf := 1.0 - exp(-cdt * 6.5)
		for bname in _tier_lpf_fx.keys():
			var fx := _tier_lpf_fx[bname] as AudioEffectLowPassFilter
			var want_hz := float(_tier_target_cutoff_hz.get(bname, fx.cutoff_hz))
			if absf(fx.cutoff_hz - want_hz) > 1.5:
				fx.cutoff_hz = lerpf(fx.cutoff_hz, want_hz, k_lpf)


static func get_tier_duck_db(tier: int) -> float:
	return _tier_duck_db[clampi(tier, 0, TIER_COUNT - 1)]


static func report_tier_active_voices(tier: int, count: int) -> void:
	_tier_external_active[clampi(tier, 0, TIER_COUNT - 1)] = maxi(0, count)


static func get_audio_priority_telemetry() -> Dictionary:
	var out := _priority_stats.duplicate(true)
	out["active_voices"] = _tier_voices.size()
	out["tier_duck_db"] = _tier_duck_db.duplicate()
	out["tier_target_duck_db"] = _tier_target_duck_db.duplicate()
	out["last_occlusion"] = _last_occlusion_event.duplicate(true)
	return out


static func reset_priority_engine() -> void:
	_tier_voices.clear()
	_coalesce_buckets.clear()
	_kind_seq.clear()
	_kind_last_ms.clear()
	_tier_duck_db = [0.0, 0.0, 0.0, 0.0, 0.0]
	_tier_target_duck_db = [0.0, 0.0, 0.0, 0.0, 0.0]
	_tier_external_active = [0, 0, 0, 0, 0]
	_voice_seq = 0
	_last_occlusion_event = {}
	_priority_stats = {
		"submitted_total": 0,
		"played_total": 0,
		"coalesced_total": 0,
		"stolen_total": 0,
		"dropped_total": 0,
		"p0_dropped": 0,
		"clip_events": 0,
		"peak_combined_db": -96.0,
		"played_by_tier": [0, 0, 0, 0, 0],
		"coalesced_by_tier": [0, 0, 0, 0, 0],
		"stolen_by_tier": [0, 0, 0, 0, 0],
		"dropped_by_tier": [0, 0, 0, 0, 0],
		"max_concurrent_voices": 0,
	}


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
	var tier := classify_sfx_priority(kind)
	var now_ms: int = Time.get_ticks_msec()
	var prev_ms: int = int(_last_play_ms.get(kind, -999))
	var min_gap_ms: int = 0 if tier == PRIORITY_P0_CRITICAL else (45 if pitch_scale_override > 0.0 else 95)
	if now_ms - prev_ms < min_gap_ms:
		return
	_last_play_ms[kind] = now_ms
	var eff_pitch := pitch_scale_override
	if eff_pitch <= 0.05 and pitch_jitter > 0.001:
		eff_pitch = _compute_comb_filter_pitch(kind, tier, pitch_jitter, now_ms)
	submit_prioritized_sfx(kind, tier, ctx, world_pos, vol_offset_db, eff_pitch, {}, now_ms)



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
	var final_db := -13.2 + gait_db + spatial_db + _tier_duck_db[PRIORITY_P2_FOLEY]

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

	ensure_occlusion_buses()
	var occl := compute_sound_occlusion(world_pos, resolve_listener_world_pos(ctx))
	var h: int = absi(cid_l.hash()) % PENTATONIC_HZ.size()
	var cache_key: String = "chirp:%d" % h
	if not _wav_cache.has(cache_key):
		_wav_cache[cache_key] = _build_chirp_wav(PENTATONIC_HZ[h])
	var pl: AudioStreamPlayer = _acquire_player(ctx.get_tree().root)
	if pl == null:
		return
	var chirp_bus := TIER_BUS_NAMES[PRIORITY_P4_AMBIENT]
	apply_bus_occlusion_state(float(occl["cutoff_hz"]), float(occl["atten_db"]), PRIORITY_P4_AMBIENT, false)
	pl.bus = chirp_bus if AudioServer.get_bus_index(chirp_bus) >= 0 else "SFX"
	pl.stream = _wav_cache[cache_key]
	pl.pitch_scale = _compute_comb_filter_pitch("chirp:" + cid_l, PRIORITY_P4_AMBIENT, 0.015, now_ms)
	pl.volume_db = -12.5 + spatial_db + float(occl["atten_db"]) + _tier_duck_db[PRIORITY_P4_AMBIENT]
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
		buf[i] = clampf(s * 0.72 * rel, -0.92, 0.92)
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
		if _interaction_wav_cache.has(kind):
			return _interaction_wav_cache[kind] as AudioStreamWAV
		var wav := load(String(INTERACTION_SOUNDS[kind])) as AudioStreamWAV
		if wav != null:
			_interaction_wav_cache[kind] = wav
		return wav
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


static func _get_or_build_pentatonic_gramophone_root_wav() -> AudioStreamWAV:
	var cache_key := "pentatonic_gramophone_root"
	var existing := _wav_cache.get(cache_key, null) as AudioStreamWAV
	if existing != null:
		return existing
	var wav := _build_instrument_note_wav("gramophone", PENTATONIC_PIANO_ROOT_HZ)
	_wav_cache[cache_key] = wav
	return wav


static func _is_pentatonic_audio_allowed(ctx: Node, player_direct: bool) -> bool:
	if ctx == null or not ctx.is_inside_tree():
		return false
	if not player_direct:
		return not _is_explicitly_muted(ctx) and UI._is_audio_enabled(ctx)
	# Direct player-operated keyboard UI: check headless/Dummy initialization first,
	# then allow playback whenever EITHER SFX or Ambience/Music is enabled in Settings!
	var _probe: bool = UI._is_audio_enabled(ctx)
	if UI._sfx_audio_allowed == 0 and not _probe:
		return false
	var sfx_off: bool = UI.sfx_muted or (UI.sfx_volume_level == "off")
	var host := _resolve_host_node(ctx)
	if host != null:
		var ws: Variant = host.get("world_session")
		if ws != null and ws.get("settings") is Dictionary and bool((ws.get("settings") as Dictionary).get("sfx_muted", false)):
			sfx_off = true
	var amb_off: bool = (UI.ambience_volume_level == "off")
	return not (sfx_off and amb_off)


static func play_pentatonic_voice(
	instrument_id: String,
	root_hz: float,
	semitone_offset: int,
	ctx: Node,
	world_pos: Vector3 = Vector3.INF,
	vol_offset_db: float = 0.0,
	bus_name: String = "Music",
	player_direct: bool = false
) -> float:
	## Plays a quantized pentatonic instrument note from root_hz + semitone_offset.
	## Returns the quantized frequency in Hz (or 0.0 when suppressed/muted).
	var hz := compute_pentatonic_hz(root_hz, semitone_offset)
	if not _is_pentatonic_audio_allowed(ctx, player_direct):
		return 0.0
	var spatial_db := 0.0
	if not player_direct:
		var far_m: float = 11.0 if UI.is_background_companion_mode() else GYROID_OUTDOOR_FAR_M
		spatial_db = compute_spatial_atten_db(world_pos, ctx, 4.0, far_m)
		if spatial_db <= -900.0:
			return 0.0
	UI.ensure_audio_buses()
	var pl: AudioStreamPlayer = _acquire_player(ctx.get_tree().root)
	if pl == null:
		return 0.0

	var target_bus := _resolve_music_or_sfx_bus(bus_name)
	if player_direct:
		var t_idx: int = AudioServer.get_bus_index(target_bus)
		var sfx_idx: int = AudioServer.get_bus_index("SFX")
		if (t_idx < 0 or AudioServer.is_bus_mute(t_idx)) and sfx_idx >= 0 and not AudioServer.is_bus_mute(sfx_idx):
			target_bus = "SFX"
	var bid := instrument_id.strip_edges().to_lower()
	var voice_wav: AudioStreamWAV = null
	var voice_root_hz: float = PENTATONIC_PIANO_ROOT_HZ
	var base_db: float = -8.5

	if "guitar" in bid or "ukulele" in bid or "harp" in bid or "lute" in bid or "banjo" in bid:
		var is_bass := hz < 220.0
		voice_wav = _get_or_build_guitar_root_wav(is_bass)
		voice_root_hz = _GUITAR_ROOT_BASS_HZ if is_bass else _GUITAR_ROOT_MELODY_HZ
		base_db = -6.8 if is_bass else -6.0
	elif "marimba" in bid or "xylophone" in bid or "kalimba" in bid or "noteblock" in bid:
		voice_root_hz = float(_GYROID_ROOT_HZ["marimba"])
		voice_wav = _get_or_build_gyroid_root_wav("marimba", voice_root_hz)
		base_db = -7.5
	elif "ocarina" in bid or "flute" in bid or "panpipe" in bid:
		voice_root_hz = float(_GYROID_ROOT_HZ["ocarina_hoot"])
		voice_wav = _get_or_build_gyroid_root_wav("ocarina_hoot", voice_root_hz)
		base_db = -8.0
	elif "bell" in bid or "chime" in bid or "celesta" in bid or "music_box" in bid:
		voice_root_hz = float(_GYROID_ROOT_HZ["brass_bell"])
		voice_wav = _get_or_build_gyroid_root_wav("brass_bell", voice_root_hz)
		base_db = -8.5
	elif "drum" in bid or "bongo" in bid or "taiko" in bid:
		voice_root_hz = float(_GYROID_ROOT_HZ["woodblock"])
		voice_wav = _get_or_build_gyroid_root_wav("woodblock", voice_root_hz)
		base_db = -7.5
	elif "record" in bid or "gramophone" in bid or "phonograph" in bid or "vinyl" in bid:
		voice_root_hz = PENTATONIC_PIANO_ROOT_HZ
		voice_wav = _get_or_build_pentatonic_gramophone_root_wav()
		base_db = -7.8
	else:
		voice_root_hz = PENTATONIC_PIANO_ROOT_HZ
		voice_wav = _get_or_build_pentatonic_piano_root_wav()
		base_db = -8.2

	var direct_boost_db: float = 4.5 if player_direct else 0.0
	var duck_db: float = 0.0 if player_direct else _companion_focus_duck_db(target_bus)
	pl.bus = target_bus
	pl.stream = voice_wav
	pl.pitch_scale = clampf(hz / maxf(20.0, voice_root_hz), 0.25, 4.0)
	pl.volume_db = clampf(base_db + direct_boost_db + vol_offset_db + spatial_db + duck_db, -48.0, -1.5)
	pl.play()
	return hz
