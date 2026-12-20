extends Node3D
## Transient environment. U and RPC pin the current scene. No simulated state in saves.
const Fauna = preload("res://scripts/valley_fauna.gd")
const WeatherModel = preload("res://scripts/valley_weather_model.gd")
const RAIN = "summer_rain"
const AUTUMN = "falling_leaves"
const CLEAR = "clear_pollen"
const SNOW = "soft_snow"
const PERIOD = 360.0
const WATER_TRIM_DB := -8.0
const LOOPS = ["canopy", "brook", "rain", "roof"]
const CALL_COUNTS = {"songbirds": 8, "crickets": 4, "frogs": 3, "leaves": 3, "ripples": 3}
const CALL_GAINS = {"songbirds": 0.048, "crickets": 0.042, "frogs": 0.046, "leaves": 0.048, "ripples": 0.044}
const UITheme = preload("res://scripts/valley_pocket_ui_theme.gd")
const SKY_CLEAR_FLOOR := Color(0.05, 0.04, 0.04, 1.0)

var game
var scene
var fauna = Fauna.new()
var weather_model = WeatherModel.new()
var deterministic_model_enabled := false
var current_season := "summer"
var current_phenomenon := ""
var current_phenomenon_label := ""
var last_weather_sample: Dictionary = {}
var players := {}
var audio_rng := RandomNumberGenerator.new()
var gust := 0.0
var gust_target := 0.0
var gust_wait := 0.0
var call_player := AudioStreamPlayer.new()
var room_player := AudioStreamPlayer.new()
var pink_bed_player := AudioStreamPlayer.new()
var ocean_player := AudioStreamPlayer.new()
var cicada_player := AudioStreamPlayer.new()
var _call_fading_out := false
var outdoor_rain_held := false
var call_bank := {}
var call_bags := {}
var last_calls := {}
var call_kind := ""
var call_wait := 0.0
var muted := false
var playback := true
var dirty := false
var automatic := false
var preview := false
var base_weather := CLEAR
var phase := 0.0
var rain := 0.0
var wet := 0.0
var cover := 0.0
var wind := 0.0
var roof := 0.0
var roof_hold := 0.0
var clock := 0.0
var water := PackedVector3Array()
var falls := PackedVector3Array()
var coast := PackedVector3Array()
var timer := 0.0
var water_gain := 0.0
var coast_gain := 0.0
var _isle_is_lake := false
var notice: Label
var remaining := 0.0

var _manual_smooth_active := false
var _auto_blend_t := 1.0
var _blend_from_rain := 0.0
var _blend_from_wet := 0.0
var _blend_from_cover := 0.0
var _blend_from_wind := 0.0
var _last_rebuilt_weather := ""
var _last_rebuilt_biome := ""
var _last_applied_night_mult := -1.0
var _last_applied_always_mult := -1.0
var _last_atmo_sync_sig: String = ""
var _isle_climate_active: bool = false
var _isle_weather_id: String = CLEAR
var _isle_season_id: String = "summer"
var _isle_is_indoor: bool = false
var _isle_solar_h: float = 12.0


func _exit_tree() -> void:
	call_player.stop()
	if is_instance_valid(room_player):
		room_player.stop()
	if is_instance_valid(pink_bed_player):
		pink_bed_player.stop()
	if is_instance_valid(ocean_player):
		ocean_player.stop()
	if is_instance_valid(cicada_player):
		cicada_player.stop()
	for p_v in players.values():
		if is_instance_valid(p_v):
			(p_v as AudioStreamPlayer).stop()


static func _build_velvet_pink_loop(warm_brown: bool, seed_val: int) -> AudioStreamWAV:
	## Seamless 4.0s stereo Paul-Kellet pink/brown white-noise bed with smooth loop crossfade
	var sr: int = 22050
	var dur: float = 4.0
	var n: int = int(float(sr) * dur)
	var xfade: int = int(float(sr) * 0.40)
	var total_n: int = n + xfade
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	var ch_l := PackedFloat32Array()
	var ch_r := PackedFloat32Array()
	ch_l.resize(total_n)
	ch_r.resize(total_n)
	for ci in range(2):
		var b0 := 0.0; var b1 := 0.0; var b2 := 0.0; var b3 := 0.0; var b4 := 0.0; var b5 := 0.0; var b6 := 0.0
		var lp := 0.0
		var alpha: float = 0.085 if warm_brown else 0.24
		var buf: PackedFloat32Array = ch_l if ci == 0 else ch_r
		for i in range(total_n):
			var white: float = rng.randf_range(-1.0, 1.0)
			b0 = 0.99886 * b0 + white * 0.0555179
			b1 = 0.99332 * b1 + white * 0.0750759
			b2 = 0.96900 * b2 + white * 0.1538520
			b3 = 0.86650 * b3 + white * 0.3104856
			b4 = 0.55000 * b4 + white * 0.5329522
			b5 = -0.7616 * b5 - white * 0.0168980
			var pink: float = (b0 + b1 + b2 + b3 + b4 + b5 + b6 + white * 0.5362) * 0.075
			b6 = white * 0.115926
			lp = lp + alpha * (pink - lp)
			buf[i] = lp * (1.25 if warm_brown else 0.95)
	var pcm := PackedByteArray()
	pcm.resize(n * 4)
	for i in range(n):
		var sl: float = ch_l[i]
		var sr_s: float = ch_r[i]
		if i < xfade:
			var u: float = float(i) / float(xfade)
			var w_in: float = sin(u * PI * 0.5)
			var w_out: float = cos(u * PI * 0.5)
			sl = sl * w_in + ch_l[n + i] * w_out
			sr_s = sr_s * w_in + ch_r[n + i] * w_out
		# Gentle stereo coherence (72% mid, 28% side) for soothing wide-headspace feel
		var mid: float = (sl + sr_s) * 0.5
		var side: float = (sl - sr_s) * 0.28
		var fl: float = clampf(mid + side, -0.85, 0.85)
		var fr: float = clampf(mid - side, -0.85, 0.85)
		var ql: int = clampi(int(roundf(fl * 32767.0)), -32767, 32767) & 0xFFFF
		var qr: int = clampi(int(roundf(fr * 32767.0)), -32767, 32767) & 0xFFFF
		pcm[i * 4] = ql & 0xFF
		pcm[i * 4 + 1] = (ql >> 8) & 0xFF
		pcm[i * 4 + 2] = qr & 0xFF
		pcm[i * 4 + 3] = (qr >> 8) & 0xFF
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = sr
	wav.stereo = true
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = n
	wav.data = pcm
	return wav


static func _build_ocean_surf_loop(seed_val: int) -> AudioStreamWAV:
	## Seamless 6.0s stereo ocean surf wash: gentle low-passed breaking swell + silky receding foam.
	var sr: int = 22050
	var dur: float = 6.0
	var n: int = int(float(sr) * dur)
	var xfade: int = int(float(sr) * 0.50)
	var total_n: int = n + xfade
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	var ch_l := PackedFloat32Array()
	var ch_r := PackedFloat32Array()
	ch_l.resize(total_n)
	ch_r.resize(total_n)
	for ci in range(2):
		var b0 := 0.0; var b1 := 0.0; var b2 := 0.0
		var lp_deep := 0.0
		var lp_foam := 0.0
		var buf: PackedFloat32Array = ch_l if ci == 0 else ch_r
		var ph_off := 0.35 * float(ci)
		for i in range(total_n):
			var t := float(i) / float(sr)
			var w := rng.randf_range(-1.0, 1.0)
			b0 = 0.997 * b0 + w * 0.06
			b1 = 0.985 * b1 + w * 0.10
			b2 = 0.945 * b2 + w * 0.18
			var pink := (b0 + b1 + b2 + w * 0.22) * 0.24
			# Two overlapping wave swells per 6s cycle (loop-aligned integer frequencies 1/6 & 2/6 Hz)
			var swell := 0.52 + 0.48 * sin(TAU * (t / dur) + ph_off)
			var crest := pow(maxf(0.0, sin(TAU * (t / dur) - 0.55 + ph_off)), 2.2)
			lp_deep = lp_deep + 0.045 * (pink - lp_deep)
			lp_foam = lp_foam + (0.14 + 0.16 * crest) * (pink - lp_foam)
			buf[i] = (lp_deep * (0.68 + 0.55 * swell) + lp_foam * (0.20 + 0.65 * crest)) * 0.95
	var pcm := PackedByteArray()
	pcm.resize(n * 4)
	for i in range(n):
		var sl: float = ch_l[i]
		var sr_s: float = ch_r[i]
		if i < xfade:
			var u: float = float(i) / float(xfade)
			var w_in: float = sin(u * PI * 0.5)
			var w_out: float = cos(u * PI * 0.5)
			sl = sl * w_in + ch_l[n + i] * w_out
			sr_s = sr_s * w_in + ch_r[n + i] * w_out
		var mid: float = (sl + sr_s) * 0.5
		var side: float = (sl - sr_s) * 0.36
		var fl: float = clampf(mid + side, -0.85, 0.85)
		var fr: float = clampf(mid - side, -0.85, 0.85)
		var ql: int = clampi(int(roundf(fl * 32767.0)), -32767, 32767) & 0xFFFF
		var qr: int = clampi(int(roundf(fr * 32767.0)), -32767, 32767) & 0xFFFF
		pcm[i * 4] = ql & 0xFF
		pcm[i * 4 + 1] = (ql >> 8) & 0xFF
		pcm[i * 4 + 2] = qr & 0xFF
		pcm[i * 4 + 3] = (qr >> 8) & 0xFF
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = sr
	wav.stereo = true
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = n
	wav.data = pcm
	return wav


static func _build_summer_cicada_loop(seed_val: int) -> AudioStreamWAV:
	## Seamless 4.0s gentle summer cicada shimmer (soft warm band-limited chorus, zero harsh buzz).
	var sr: int = 22050
	var dur: float = 4.0
	var n: int = int(float(sr) * dur)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	var pcm := PackedByteArray()
	pcm.resize(n * 4)
	var lp_l := 0.0
	var hp_l := 0.0
	var lp_r := 0.0
	var hp_r := 0.0
	for i in range(n):
		var t := float(i) / float(sr)
		# Gentle breathing chorus wave aligned to 4s loop (0.25 Hz & 0.5 Hz) + rapid insect wing pulse (~16 Hz)
		var env_l := (0.55 + 0.45 * sin(TAU * (t / dur))) * (0.76 + 0.24 * sin(TAU * 16.0 * t))
		var env_r := (0.55 + 0.45 * sin(TAU * (t / dur) + 1.4)) * (0.76 + 0.24 * sin(TAU * 15.5 * t + 0.6))
		var carrier_l := sin(TAU * 3650.0 * t) * 0.35 + sin(TAU * 4280.0 * t) * 0.28 + rng.randf_range(-0.35, 0.35)
		var carrier_r := sin(TAU * 3820.0 * t) * 0.35 + sin(TAU * 4410.0 * t) * 0.26 + rng.randf_range(-0.35, 0.35)
		lp_l += 0.42 * (carrier_l - lp_l)
		hp_l += 0.18 * (lp_l - hp_l)
		var bp_l := (lp_l - hp_l) * env_l * 0.42
		lp_r += 0.42 * (carrier_r - lp_r)
		hp_r += 0.18 * (lp_r - hp_r)
		var bp_r := (lp_r - hp_r) * env_r * 0.42
		var ql: int = clampi(int(roundf(clampf(bp_l, -0.75, 0.75) * 32767.0)), -32767, 32767) & 0xFFFF
		var qr: int = clampi(int(roundf(clampf(bp_r, -0.75, 0.75) * 32767.0)), -32767, 32767) & 0xFFFF
		pcm[i * 4] = ql & 0xFF
		pcm[i * 4 + 1] = (ql >> 8) & 0xFF
		pcm[i * 4 + 2] = qr & 0xFF
		pcm[i * 4 + 3] = (qr >> 8) & 0xFF
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = sr
	wav.stereo = true
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = n
	wav.data = pcm
	return wav


func setup(owner_game) -> void:
	game = owner_game
	scene = game.scene_loader
	add_child(fauna)
	# A renderer without audio output has no mixer to drain looping voices
	# during shutdown. MovieWriter supplies its own mix even in Dummy mode.
	var silent := DisplayServer.get_name() == "headless"
	if AudioServer.has_method("get_driver_name"):
		silent = silent or str(AudioServer.call("get_driver_name")) == "Dummy"
	var cmd_args := OS.get_cmdline_args()
	var ad_idx := cmd_args.find("--audio-driver")
	if ad_idx >= 0 and ad_idx + 1 < cmd_args.size() and cmd_args[ad_idx + 1] == "Dummy":
		silent = true
	playback = not silent or not Engine.get_write_movie_path().is_empty()
	UITheme.ensure_audio_buses()
	for key in LOOPS:
		var player := AudioStreamPlayer.new()
		player.name = "Ambient_" + key
		player.bus = "Ambience"
		var stream := load("res://assets/ambience/%s.ogg" % key) as AudioStreamOggVorbis
		stream.loop = true
		player.stream = stream
		player.volume_db = -70.0
		add_child(player)
		players[key] = player
		if playback:
			player.pitch_scale = audio_rng.randf_range(0.97, 1.03)
			player.play(audio_rng.randf_range(0.0, stream.get_length()))
	call_player.name = "Ambient_Call"
	call_player.bus = "Ambience"
	add_child(call_player)

	# Separate soft white-noise beds (intentionally outside `players` dict so nature_check loop/canopy invariants stay intact)
	room_player.name = "Ambient_RoomTone"
	room_player.bus = "Ambience"
	room_player.volume_db = -100.0
	add_child(room_player)
	if playback:
		room_player.stream = _build_velvet_pink_loop(true, 9101)
		room_player.play(audio_rng.randf_range(0.0, 3.8))

	pink_bed_player.name = "Ambient_PinkBreeze"
	pink_bed_player.bus = "Ambience"
	pink_bed_player.volume_db = -100.0
	add_child(pink_bed_player)
	if playback:
		pink_bed_player.stream = _build_velvet_pink_loop(false, 9102)
		pink_bed_player.play(audio_rng.randf_range(0.0, 3.8))

	ocean_player.name = "Ambient_OceanSurf"
	ocean_player.bus = "Ambience"
	ocean_player.volume_db = -100.0
	add_child(ocean_player)
	if playback:
		ocean_player.stream = _build_ocean_surf_loop(9103)
		ocean_player.play(audio_rng.randf_range(0.0, 5.5))

	cicada_player.name = "Ambient_SummerCicadas"
	cicada_player.bus = "Ambience"
	cicada_player.volume_db = -100.0
	add_child(cicada_player)
	if playback:
		cicada_player.stream = _build_summer_cicada_loop(9104)
		cicada_player.play(audio_rng.randf_range(0.0, 3.5))
	for kind in CALL_COUNTS:
		var clips: Array[AudioStreamOggVorbis] = []
		for i in CALL_COUNTS[kind]:
			var suffix := "" if i == 0 else "_" + str(i + 1)
			clips.append(load("res://assets/ambience/%s%s.ogg" % [kind, suffix]))
		call_bank[kind] = clips
	notice = Label.new()
	notice.position = Vector2(20, 68)
	notice.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	var px_font: FontFile = load("res://assets/fonts/fusion-pixel-12px-zh_hans.ttf")
	if px_font != null:
		px_font.antialiasing = TextServer.FONT_ANTIALIASING_NONE
		px_font.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_DISABLED
		px_font.hinting = TextServer.HINTING_NONE
		px_font.oversampling = 2.0
		var notice_font := FontVariation.new()
		notice_font.base_font = px_font
		notice_font.variation_embolden = 0.28
		notice_font.spacing_glyph = 1
		notice.add_theme_font_override("font", notice_font)
		notice.add_theme_font_size_override("font_size", 12)
	notice.add_theme_color_override("font_color", Color("#FAF4E6"))
	notice.add_theme_constant_override("outline_size", 4)
	notice.add_theme_color_override("font_outline_color", Color("#422A2D"))
	notice.mouse_filter = Control.MOUSE_FILTER_IGNORE
	game.add_child(notice)


func _is_indoor_now() -> bool:
	if _isle_climate_active:
		return _isle_is_indoor
	return scene != null and scene.is_indoor_scene


func _weather_now() -> String:
	if _isle_climate_active:
		return _isle_weather_id
	return scene.scene_weather if scene != null else CLEAR


func temperate() -> bool:
	if _isle_climate_active:
		return not _isle_is_indoor
	return not scene.is_indoor_scene and scene.outdoor_biome != "arid_sandstone"


func apply_isle_climate(weather_id: String, season_id: String, is_indoor: bool, solar_h: float = 12.0) -> void:
	## Direct Isle climate bridge: drives mv_climate, wind gusts, rain/roof beds, pink breeze bed,
	## wildlife call bank, and 2D pixel fauna + fireflies without relying on legacy scene_loader paths!
	var clean_w := weather_id.strip_edges().to_lower()
	if clean_w.is_empty():
		clean_w = CLEAR
	var clean_s := season_id.strip_edges().to_lower()
	if clean_s.is_empty():
		clean_s = "summer"
	var was_active := _isle_climate_active
	var prev_indoor := _isle_is_indoor
	_isle_climate_active = true
	_isle_weather_id = clean_w
	_isle_season_id = clean_s
	_isle_solar_h = clampf(solar_h, 0.0, 24.0)
	current_season = clean_s
	base_weather = clean_w
	automatic = false
	preview = false
	_manual_smooth_active = false

	if (not was_active) or (is_indoor != prev_indoor):
		_isle_is_indoor = is_indoor
		UITheme.set_ambience_indoor_filter(is_indoor)
		if is_indoor:
			_reset_call()
			for key in LOOPS:
				if key != "roof" and players.has(key):
					(players[key] as AudioStreamPlayer).volume_db = -100.0
			var rain_src := maxf(rain, 1.0 if clean_w == RAIN else 0.0)
			if rain_src > 0.01:
				outdoor_rain_held = true
				roof = maxf(roof, rain_src)
				roof_hold = 0.0
			else:
				outdoor_rain_held = false
				roof_hold = 0.0
		else:
			outdoor_rain_held = (clean_w == RAIN)
			roof = 0.0
			roof_hold = 0.0
			if players.has("roof"):
				(players["roof"] as AudioStreamPlayer).volume_db = -100.0
			if clean_w != RAIN and players.has("rain"):
				(players["rain"] as AudioStreamPlayer).volume_db = -100.0
	else:
		_isle_is_indoor = is_indoor
		if is_indoor:
			outdoor_rain_held = (clean_w == RAIN)
			if outdoor_rain_held:
				roof = maxf(roof, 1.0)
		else:
			outdoor_rain_held = (clean_w == RAIN)

	if is_indoor:
		rain = 0.0
		cover = 0.0
		wind = 0.0
	elif clean_w == RAIN:
		rain = 1.0
		wet = 1.0
		cover = 0.55
		wind = 0.68
	elif clean_w == AUTUMN:
		rain = 0.0
		cover = 0.14
		wind = 0.36
	elif clean_w == SNOW:
		rain = 0.0
		wet = 0.0
		cover = 0.28
		wind = 0.22
	else:
		rain = 0.0
		cover = 0.0
		wind = 0.14
		# Preserve gradual post-rain wetness decay & gentle early-morning dew sparkle
		var dew_floor := 0.26 if (clean_s != "winter" and _isle_solar_h >= 5.5 and _isle_solar_h <= 8.25) else 0.0
		wet = maxf(wet, dew_floor)

	var night := _night()
	var dusk := _dusk(night)
	var daylight := 0.0 if is_indoor else (1.0 - night)
	RenderingServer.global_shader_parameter_set("mv_climate", Vector4(roof if is_indoor else cover, wind, daylight, clock))
	if game != null and game.get("weather_system") != null:
		var ws = game.get("weather_system")
		if not is_indoor:
			var air := 1.0 - 0.84 * night if clean_w == CLEAR else (rain if clean_w == RAIN else 1.0)
			if ws.air_mat != null:
				ws.air_mat.set_shader_parameter("intensity", air)
			if ws.has_method("apply_time_of_day_tint"):
				ws.call("apply_time_of_day_tint", night, dusk)
		if ws.ripple_mat != null:
			ws.ripple_mat.set_shader_parameter("intensity", 0.0 if is_indoor else rain)


static func _coerce_vec3_array(raw: Variant) -> PackedVector3Array:
	if raw is PackedVector3Array:
		return (raw as PackedVector3Array).duplicate()
	var out := PackedVector3Array()
	if raw is Array:
		for item in (raw as Array):
			if item is Vector3:
				out.append(item as Vector3)
	return out


func sync_isle_spatial_anchors(anchors: Dictionary) -> void:
	## Receives {blossoms, perches, bank, water, falls, buildings} from IsleWorldProps.collect_fauna_and_water_anchors()
	## to drive proximity brook/waterfall audio, frogs/ripples call banks, building OBB avoidance, and 2D fauna/fireflies!
	dirty = false
	timer = 0.0
	water = _coerce_vec3_array(anchors.get("water", PackedVector3Array()))
	falls = _coerce_vec3_array(anchors.get("falls", PackedVector3Array()))
	coast = _coerce_vec3_array(anchors.get("coast", PackedVector3Array()))
	_isle_is_lake = bool(anchors.get("is_lake", false))
	var blossoms := _coerce_vec3_array(anchors.get("blossoms", PackedVector3Array()))
	var perches := _coerce_vec3_array(anchors.get("perches", PackedVector3Array()))
	var bank := _coerce_vec3_array(anchors.get("bank", PackedVector3Array()))

	var bldg_boxes: Array[Dictionary] = []
	var raw_b: Variant = anchors.get("buildings", [])
	if raw_b is Array:
		for bv in (raw_b as Array):
			if bv is Dictionary:
				bldg_boxes.append(bv as Dictionary)
			elif bv is Vector4:
				var v4 := bv as Vector4
				bldg_boxes.append({
					"center": Vector2(v4.x, v4.y),
					"axis": Vector2(1.0, 0.0),
					"hw": v4.z + 0.45,
					"hd": v4.w + 0.45,
					"min_y": -0.30,
					"top_y": 6.5,
				})
	var nav_grid: Variant = anchors.get("tile_map", anchors.get("terrain_grid", null))
	if nav_grid == null and game != null:
		nav_grid = game.get("terrain_grid")
	fauna.set_environment_obstacles(nav_grid, bldg_boxes)
	if game != null and game.get("catalog") != null:
		fauna.set_catalog(game.get("catalog") as ValleyCatalog)
	fauna.populate(blossoms, perches, bank, water, _isle_is_lake)


func set_deterministic_model_enabled(enabled: bool) -> void:
	deterministic_model_enabled = enabled
	if deterministic_model_enabled:
		automatic = false
		preview = false
		_manual_smooth_active = false
		_auto_blend_t = 1.0


func animating_sky() -> bool:
	return (not deterministic_model_enabled) and automatic and temperate() and scene.scene_weather in [CLEAR, AUTUMN, RAIN]


func _target_weights_for_weather(w_id: String, indoor_flag: bool) -> Vector4:
	if indoor_flag:
		return Vector4.ZERO
	var tr := 1.0 if w_id == RAIN else 0.0
	var tw := tr
	var tc := tr * 0.35
	var tu := 0.68 if w_id == RAIN else 0.0
	return Vector4(tr, tw, tc, tu)


func pin_weather(snap_immediate: bool = false) -> void:
	var prev_r := rain
	var prev_w := wet
	var prev_c := cover
	var prev_u := wind
	if scene != null and not scene.transient_weather_base.is_empty():
		base_weather = scene.scene_weather
		scene.transient_weather_base = ""
	elif scene != null and not scene.scene_weather.is_empty():
		base_weather = scene.scene_weather
	automatic = false
	preview = false
	phase = 0.0
	_auto_blend_t = 1.0
	if snap_immediate or scene == null:
		_manual_smooth_active = false
		if scene != null:
			var tw4 := _target_weights_for_weather(scene.scene_weather, scene.is_indoor_scene)
			rain = tw4.x
			wet = tw4.y
			cover = tw4.z
			wind = tw4.w
	else:
		_manual_smooth_active = true
		rain = prev_r
		wet = prev_w
		cover = prev_c
		wind = prev_u
	if game != null and game.weather_system != null:
		game.weather_system.air_mat.set_shader_parameter("intensity", 1.0)
		game.weather_system.ripple_mat.set_shader_parameter("intensity", rain if _manual_smooth_active else 1.0)


func set_outdoor_rain_active(active: bool) -> void:
	outdoor_rain_held = active
	if active:
		roof = maxf(roof, 1.0)
	else:
		roof_hold = 0.0


func on_scene() -> void:
	if game == null or not bool(game.get("isle_mode_active")):
		_isle_climate_active = false
	_reset_call()
	UITheme.set_ambience_indoor_filter(scene != null and scene.is_indoor_scene)
	if scene.is_indoor_scene:
		for key in LOOPS:
			if key != "roof":
				players[key].volume_db = -100.0
		roof = maxf(roof, rain)
		if rain > 0.01:
			outdoor_rain_held = true
			roof_hold = 0.0
		else:
			outdoor_rain_held = false
			roof = 0.0
			roof_hold = 0.0
			players["roof"].volume_db = -100.0
	else:
		outdoor_rain_held = (scene.scene_weather == RAIN)
		roof = 0.0
		roof_hold = 0.0
		players["roof"].volume_db = -100.0
		if scene.scene_weather != RAIN:
			players["rain"].volume_db = -100.0
	pin_weather(true)
	base_weather = scene.scene_weather
	var is_natural_outdoor: bool = scene.current_scene_path.begins_with("res://scenes_data/") or scene.current_scene_path.begins_with("res://starter_world/")
	automatic = (not deterministic_model_enabled) and temperate() and is_natural_outdoor and base_weather in [CLEAR, AUTUMN]
	_auto_blend_t = 1.0
	_last_applied_night_mult = -1.0
	_last_applied_always_mult = -1.0
	_rebuild()
	advance(0.0)


func shortcut(key: int) -> void:
	var msg := ""
	if key == KEY_F7:
		muted = not muted
		msg = "环境音 关" if muted else "环境音 开"
	elif deterministic_model_enabled:
		msg = ""
	elif not temperate() or scene.scene_weather == SNOW:
		msg = ""
	elif key == KEY_U and automatic:
		var hold_r := rain
		var hold_w := wet
		var hold_c := cover
		var hold_u := wind
		pin_weather(false)
		game._sync_weather_and_lighting()
		rain = hold_r
		wet = hold_w
		cover = hold_c
		wind = hold_u
		_manual_smooth_active = true
		_sync_continuous_weather_visuals(_night())
		msg = ""
	else:
		var hold_r2 := rain
		var hold_w2 := wet
		var hold_c2 := cover
		var hold_u2 := wind
		if scene.scene_weather != RAIN:
			base_weather = scene.scene_weather
		elif base_weather not in [CLEAR, AUTUMN]:
			base_weather = AUTUMN if scene.outdoor_biome == "autumn_ochre" else CLEAR
		automatic = true
		_manual_smooth_active = false
		preview = key == KEY_F6
		phase = 0.59 if scene.scene_weather == RAIN else (0.34 if preview else 0.0)
		if preview:
			_auto_blend_t = 1.0
		else:
			_blend_from_rain = hold_r2
			_blend_from_wet = hold_w2
			_blend_from_cover = hold_c2
			_blend_from_wind = hold_u2
			_auto_blend_t = 0.0
		game._sync_weather_and_lighting()
		if not preview:
			rain = hold_r2
			wet = hold_w2
			cover = hold_c2
			wind = hold_u2
			_sync_continuous_weather_visuals(_night())
		msg = ""
	notice.text = msg
	remaining = 1.4 if not msg.is_empty() else 0.0


func _process(delta: float) -> void:
	if game == null:
		return
	var dt := minf(delta, 0.1)
	if dirty:
		if _isle_climate_active:
			dirty = false
		else:
			_rebuild()
	remaining = maxf(0.0, remaining - dt)
	notice.modulate.a = smoothstep(0.0, 0.4, remaining)
	clock = fmod(clock + dt, 4096.0)
	advance(dt)
	_mix(dt)


func advance(dt: float) -> void:
	if _isle_climate_active:
		if _isle_is_indoor:
			if outdoor_rain_held:
				roof = move_toward(roof, 1.0, dt / 3.0)
			else:
				roof = move_toward(roof, 0.0, dt / 12.0)
		else:
			if _isle_weather_id == RAIN:
				wet = move_toward(wet, 1.0, dt / 8.0)
			elif _isle_weather_id == SNOW:
				wet = move_toward(wet, 0.0, dt / 12.0)
			else:
				# Gradual ~45s post-rain drying curve + morning dew unlocks wet ground sheen, sun glint & post-rain frog chorus!
				var dew_floor := 0.26 if (_isle_season_id != "winter" and _isle_solar_h >= 5.5 and _isle_solar_h <= 8.25) else 0.0
				wet = move_toward(wet, dew_floor, dt / 45.0)
		var night_i := _night()
		var daylight_i := 0.0 if _isle_is_indoor else (1.0 - night_i)
		RenderingServer.global_shader_parameter_set("mv_climate", Vector4(roof if _isle_is_indoor else cover, wind, daylight_i, clock))
		if game != null and game.get("weather_system") != null:
			var ws_i = game.get("weather_system")
			if not _isle_is_indoor:
				var air_i := 1.0 - 0.84 * night_i if _isle_weather_id == CLEAR else (rain if _isle_weather_id == RAIN else 1.0)
				if ws_i.air_mat != null:
					ws_i.air_mat.set_shader_parameter("intensity", air_i)
			if ws_i.ripple_mat != null:
				ws_i.ripple_mat.set_shader_parameter("intensity", 0.0 if _isle_is_indoor else rain)
		var wb_open_i: bool = game != null and game.get("workbench") != null and bool(game.workbench.is_open)
		fauna.visible = (not _isle_is_indoor) and _isle_weather_id != SNOW and not wb_open_i
		if fauna.visible:
			var p_st := _resolve_fauna_player_state()
			fauna.animate(clock, night_i, rain, wind, _isle_season_id == "winter", p_st["pos"] as Vector3, bool(p_st["running"]))
		return
	if dirty or ((scene.scene_weather == SNOW) != (_last_rebuilt_weather == SNOW)) or (scene.outdoor_biome != _last_rebuilt_biome):
		_last_atmo_sync_sig = ""
		_rebuild()
	if scene.is_indoor_scene:
		if deterministic_model_enabled and not last_weather_sample.is_empty():
			var ext_rain: float = float(last_weather_sample.get("rain", 0.0))
			outdoor_rain_held = ext_rain > 0.01
			if outdoor_rain_held:
				roof = move_toward(roof, ext_rain, dt / 3.0)
		if not outdoor_rain_held:
			roof = move_toward(roof, 0.0, dt / 12.0)
	if deterministic_model_enabled:
		automatic = false
		preview = false
		_manual_smooth_active = false
	elif automatic and not animating_sky():
		pin_weather(false)
		game._sync_weather_and_lighting()
	if deterministic_model_enabled:
		if scene.is_indoor_scene:
			rain = 0.0
			wet = 0.0
			cover = 0.0
			wind = 0.0
	elif automatic:
		if game.workbench == null or not game.workbench.is_open:
			phase += dt / (42.0 if preview else PERIOD)
		if phase >= 1.0:
			phase = fmod(phase, 1.0)
			preview = false
		var curve_cover := smoothstep(0.36, 0.51, phase) * (1.0 - smoothstep(0.71, 0.92, phase))
		var curve_wind := smoothstep(0.42, 0.51, phase) * (1.0 - smoothstep(0.59, 0.78, phase))
		var curve_rain := smoothstep(0.51, 0.56, phase) * (1.0 - smoothstep(0.66, 0.73, phase))
		var curve_wet := smoothstep(0.51, 0.60, phase) * (1.0 - smoothstep(0.73, 0.95, phase))
		if _auto_blend_t < 1.0:
			_auto_blend_t = 1.0 if dt >= 2.0 else move_toward(_auto_blend_t, 1.0, dt / 1.15)
			var s_t := smoothstep(0.0, 1.0, _auto_blend_t)
			cover = lerpf(_blend_from_cover, curve_cover, s_t)
			wind = lerpf(_blend_from_wind, curve_wind, s_t)
			rain = lerpf(_blend_from_rain, curve_rain, s_t)
			wet = lerpf(_blend_from_wet, curve_wet, s_t)
		else:
			cover = curve_cover
			wind = curve_wind
			rain = curve_rain
			wet = curve_wet
		var wanted := RAIN if curve_rain > 0.0 else base_weather
		if wanted != scene.scene_weather:
			scene.transient_weather_base = base_weather if wanted == RAIN else ""
			scene.scene_weather = wanted
			var keep_r := rain
			var keep_w := wet
			var keep_c := cover
			var keep_u := wind
			game._sync_weather_and_lighting()
			rain = keep_r
			wet = keep_w
			cover = keep_c
			wind = keep_u
			if game.rpc_daemon != null:
				game.rpc_daemon.broadcast_event("environment_changed", {
				"weather": wanted,
				"biome": scene.outdoor_biome,
				"solar_hour": game.solar_hour,
					"time_preset": scene.last_time_preset
				})
	else:
		var tw4 := _target_weights_for_weather(scene.scene_weather, scene.is_indoor_scene)
		if _manual_smooth_active and not scene.is_indoor_scene and dt < 2.0:
			var rate := dt * 1.35
			rain = move_toward(rain, tw4.x, rate)
			wet = move_toward(wet, tw4.y, dt * 0.95)
			cover = move_toward(cover, tw4.z, rate)
			wind = move_toward(wind, tw4.w, rate)
			if is_equal_approx(rain, tw4.x) and is_equal_approx(wet, tw4.y) and is_equal_approx(cover, tw4.z) and is_equal_approx(wind, tw4.w):
				_manual_smooth_active = false
		else:
			_manual_smooth_active = false
			rain = tw4.x
			wet = tw4.y
			cover = tw4.z
			wind = tw4.w

	var saved_r := rain
	var saved_w := wet
	var saved_c := cover
	var saved_u := wind
	var night := _night()
	var daylight := 0.0 if scene.is_indoor_scene else 1.0 - night
	var air := 0.0 if scene.is_indoor_scene else 1.0
	if scene.scene_weather == CLEAR and not scene.is_indoor_scene:
		air = 1.0 - 0.84 * night
	elif scene.scene_weather == RAIN and not scene.is_indoor_scene:
		air = saved_r
	RenderingServer.global_shader_parameter_set("mv_climate", Vector4(roof if scene.is_indoor_scene else saved_c, saved_u, daylight, clock))
	var cur_rh: float = _render_hour()
	var q_pack: int = (1 if scene.is_indoor_scene else 0) 		^ (int(round(cur_rh * 250.0)) * 31) 		^ (int(round(saved_r * 500.0)) * 997) 		^ (int(round(saved_w * 500.0)) * 8191) 		^ (int(round(saved_c * 500.0)) * 65521) 		^ (int(round(saved_u * 250.0)) * 262139) 		^ (int(round(air * 333.0)) * 1048573) 		^ scene.outdoor_biome.hash() 		^ (scene.scene_weather.hash() * 7)
	var atmo_sig: String = str(q_pack)
	if atmo_sig != _last_atmo_sync_sig:
		_last_atmo_sync_sig = atmo_sig
		game.weather_system.air_mat.set_shader_parameter("intensity", air)
		game.weather_system.ripple_mat.set_shader_parameter("intensity", saved_r)
		if game.has_method("sync_atmosphere_uniforms"):
			game.sync_atmosphere_uniforms()
		if (not automatic and _manual_smooth_active) or deterministic_model_enabled:
			rain = saved_r
			wet = saved_w
			cover = saved_c
			wind = saved_u
		_sync_continuous_weather_visuals(night)
	fauna.visible = temperate() and scene.scene_weather != SNOW and (game.workbench == null or not game.workbench.is_open)
	if fauna.visible:
		var winter_now: bool = deterministic_model_enabled and current_season == "winter"
		var p_st := _resolve_fauna_player_state()
		fauna.animate(clock, night, rain, wind, winter_now, p_st["pos"] as Vector3, bool(p_st["running"]))


func _resolve_fauna_player_state() -> Dictionary:
	var pos := Vector3.INF
	var running := false
	if game != null:
		var k: Variant = game.get("isle_kernel")
		if k != null and is_instance_valid(k):
			var pa: Variant = k.get("player_actor")
			if pa != null and is_instance_valid(pa):
				pos = pa.get("current_anchor_pos") as Vector3
			var pc: Variant = k.get("player_controller")
			if pc != null and is_instance_valid(pc) and pc.has_method("is_running"):
				running = bool(pc.call("is_running"))
	return {"pos": pos, "running": running}


func _render_hour() -> float:
	if _isle_climate_active:
		return _isle_solar_h
	if game == null:
		return 10.5
	if game.has_method("get_effective_render_hour"):
		return float(game.call("get_effective_render_hour"))
	return float(game.solar_hour)


func sample_deterministic_weather(
	day_key: int,
	second_of_day: int,
	hemisphere: String = "north",
	weather_seed: int = 20260401,
	month: int = 6
) -> Dictionary:
	return weather_model.weather_at(day_key, second_of_day, hemisphere, weather_seed, month)


func apply_deterministic_weather(
	day_key: int,
	second_of_day: int,
	hemisphere: String = "north",
	weather_seed: int = 20260401,
	month: int = 6,
	suppress_phenomena: bool = false
) -> Dictionary:
	var sample: Dictionary = weather_model.weather_at(day_key, second_of_day, hemisphere, weather_seed, month)
	last_weather_sample = sample
	current_season = String(sample.get("season", "summer"))
	if suppress_phenomena:
		current_phenomenon = ""
		current_phenomenon_label = ""
	else:
		current_phenomenon = String(sample.get("phenomenon", ""))
		current_phenomenon_label = String(sample.get("phenomenon_label", ""))
	if scene != null and not scene.is_indoor_scene and temperate():
		var target_w: String = String(sample.get("weather_id", CLEAR))
		rain = float(sample.get("rain", 0.0))
		wet = float(sample.get("wet", 0.0))
		cover = float(sample.get("cover", 0.0))
		wind = float(sample.get("wind", 0.0))
		if target_w != scene.scene_weather:
			scene.scene_weather = target_w
			if game != null and game.has_method("_sync_weather_and_lighting"):
				var keep_r := rain
				var keep_w := wet
				var keep_c := cover
				var keep_u := wind
				game._sync_weather_and_lighting()
				rain = keep_r
				wet = keep_w
				cover = keep_c
				wind = keep_u
		_sync_continuous_weather_visuals(_night())
	return sample


func _dusk(night_w: float) -> float:
	var h: float = _render_hour()
	var dusk_aft := smoothstep(15.35, 17.45, h) * (1.0 - smoothstep(18.45, 19.75, h))
	var dawn_morn := smoothstep(5.35, 6.35, h) * (1.0 - smoothstep(6.75, 8.10, h)) * 0.78
	return clampf(maxf(dusk_aft, dawn_morn) * (1.0 - night_w * 0.88), 0.0, 1.0)


static func _clamp_sky_floor(c: Color) -> Color:
	return Color(
		maxf(c.r, SKY_CLEAR_FLOOR.r),
		maxf(c.g, SKY_CLEAR_FLOOR.g),
		maxf(c.b, SKY_CLEAR_FLOOR.b),
		1.0
	)


func _sync_continuous_weather_visuals(night_w: float) -> void:
	if game == null or scene == null:
		return
	var is_in: bool = scene.is_indoor_scene
	var dusk_w: float = _dusk(night_w)
	var b_id: String = scene.outdoor_biome
	var w_id: String = scene.scene_weather

	if game.weather_system != null:
		game.weather_system.apply_time_of_day_tint(night_w, dusk_w)

	# 1) Sync Environment.background_color continuously across solar hours & weather (with >= Color(0.05, 0.04, 0.04) floor)
	if game.world_env != null and game.world_env.environment != null:
		if is_in:
			var in_bg := Color("#1B1513").lerp(Color("#191312"), dusk_w).lerp(Color("#120F12"), night_w)
			game.world_env.environment.background_color = _clamp_sky_floor(in_bg)
		else:
			var bp_d: Dictionary = (load("res://scripts/meadow_flora_scatter.gd")).get_biome_by_id(b_id)
			var day_bg := Color(String(bp_d.get("bg", "#88B06A")))
			var rain_bg := day_bg.darkened(0.18).lerp(Color("#4E6878"), 0.32)
			var overcast_bg_w := clampf(maxf(cover * 0.82, rain), 0.0, 1.0)
			var cur_bg := day_bg.lerp(rain_bg, overcast_bg_w)
			var dusk_bg := cur_bg.darkened(0.16).lerp(Color("#5C475E"), 0.34)
			var night_bg := cur_bg.darkened(0.62).lerp(Color("#1C2238"), 0.58)
			cur_bg = cur_bg.lerp(dusk_bg, dusk_w).lerp(night_bg, night_w)
			game.world_env.environment.background_color = _clamp_sky_floor(cur_bg)

	if is_in:
		return

	# 2) Drive wet specular, overcast light dimming, and daytime rain window/streetlamp warm glow
	#    continuously from live smoothed (rain, wet, cover, wind) instead of discrete preset jumps!
	var is_arid: bool = b_id == "arid_sandstone"
	var overcast_w: float = clampf(maxf(cover * 0.82, rain), 0.0, 1.0)
	var warm_glow_w: float = clampf(maxf(rain, cover * 0.65), 0.0, 1.0)
	var wind_w: float = clampf(maxf(wind / 0.68, rain), 0.0, 1.0)

	if game.sun_light != null and game.world_env != null and game.world_env.environment != null:
		var clear_sun_c := Color("#FFF0DC") if is_arid else Color("#FFF4EA")
		var day_sun_c := clear_sun_c.lerp(Color("#C9DCF0"), overcast_w)
		game.sun_light.light_color = day_sun_c.lerp(Color("#FFB457"), dusk_w).lerp(Color("#86A4D4"), night_w)
		var base_day_e := 1.08 if is_arid else 1.04
		var day_sun_e := lerpf(base_day_e, 0.74, overcast_w)
		var tw_dip: float = float(game._eval_twilight_energy_dip(_render_hour())) if game.has_method("_eval_twilight_energy_dip") else 1.0
		game.sun_light.light_energy = lerpf(lerpf(day_sun_e, 0.92, dusk_w), 0.40, night_w) * tw_dip

		var clear_amb_c := Color("#7D768E") if is_arid else Color("#6C7A91")
		var day_amb_c := clear_amb_c.lerp(Color("#657A92"), overcast_w)
		var dusk_amb_c := Color("#65587E") if is_arid else Color("#5F5980")
		game.world_env.environment.ambient_light_color = day_amb_c.lerp(dusk_amb_c, dusk_w).lerp(Color("#373B60"), night_w)
		var day_amb_e := lerpf(0.54 if is_arid else 0.50, 0.60, overcast_w)
		game.world_env.environment.ambient_light_energy = lerpf(lerpf(day_amb_e, 0.52, dusk_w), 0.55, night_w)

	var g_bias := lerpf(lerpf(0.30 * overcast_w, 0.40, dusk_w), 1.02, night_w)
	var g_day_tint := Color(1.0, 1.0, 1.0).lerp(Color(0.85, 0.92, 0.99), overcast_w)
	var g_tint := g_day_tint.lerp(Color(1.03, 0.89, 0.80), dusk_w).lerp(Color(0.54, 0.65, 0.88), night_w)
	var sun_up := clampf(1.0 - night_w * 1.18, 0.0, 1.0)
	var sun_break := clampf(1.0 - cover * 0.76 - rain * 0.38, 0.06, 1.0)

	if game.mat_ground_shared != null:
		game.mat_ground_shared.set_shader_parameter("rain_amount", wet)
		game.mat_ground_shared.set_shader_parameter("precip_amount", rain)
		game.mat_ground_shared.set_shader_parameter("sun_glint_strength", sun_up * sun_break)
		game.mat_ground_shared.set_shader_parameter("dusk_mix", dusk_w)
		game.mat_ground_shared.set_shader_parameter("time_shade_bias", g_bias)
		game.mat_ground_shared.set_shader_parameter("night_tint", g_tint)

	if game.terrain_grid != null:
		game.terrain_grid.apply_time_of_day(g_bias, g_tint, rain)

	if game.flora_scatter != null:
		var w_mult := 1.0 + wind * 0.50 + rain * 0.18 + (0.20 if w_id == AUTUMN else 0.0)
		game.flora_scatter.set_precipitation(rain)
		game.flora_scatter.apply_time_of_day(g_bias, g_tint, w_mult)

	if game.upscaler_mat != null:
		game.upscaler_mat.set_shader_parameter("rain_mix", rain)
		var beam_s := lerpf(0.25, 0.38, dusk_w) * (1.0 - night_w) * (1.0 - clampf(maxf(cover, rain), 0.0, 1.0))
		game.upscaler_mat.set_shader_parameter("sunbeam_strength", beam_s)
	if game.catalog != null and game.catalog.outline_post_mat != null:
		game.catalog.outline_post_mat.set_shader_parameter("rain_mix", rain)
		game.catalog.outline_post_mat.set_shader_parameter("dusk_mix", dusk_w)
		game.catalog.outline_post_mat.set_shader_parameter("night_mix", night_w)

	# Smoothly drive pooled toon materials (overcast shade bias, foliage wind, and warm daytime rain windows)
	if game.catalog != null:
		var toon_day_tint := Color(1.0, 1.0, 1.0).lerp(Color(0.86, 0.92, 0.99), overcast_w)
		var toon_dusk_tint := Color(1.04, 0.89, 0.80)
		var toon_night_c := Color(0.58, 0.66, 0.88)
		var toon_cur_tint := toon_day_tint.lerp(toon_dusk_tint, dusk_w).lerp(toon_night_c, night_w)
		var toon_day_bias := 0.28 * overcast_w
		var toon_cur_bias := lerpf(lerpf(toon_day_bias, 0.40, dusk_w), 1.05, night_w)
		var autumn_boost := 1.0 if w_id == AUTUMN else 0.0
		var fol_ws := lerpf(lerpf(1.60, 1.95, autumn_boost), 2.45, wind_w)
		var fol_wa := lerpf(lerpf(0.035, 0.045, autumn_boost), 0.058, wind_w)

		var gh_em := lerpf(lerpf(lerpf(0.05, 0.14, warm_glow_w), 0.20, dusk_w), 0.24, night_w)
		var gh_bias := lerpf(lerpf(toon_day_bias, 0.40, dusk_w), 0.85, night_w)
		var warm_day_e := lerpf(0.16, 0.98, warm_glow_w)
		var warm_em := lerpf(lerpf(warm_day_e, 1.45, dusk_w), 1.38, night_w)
		var warm_t := Color(1.0, 1.0, 1.0).lerp(Color(1.0, 0.96, 0.88), warm_glow_w).lerp(Color(1.0, 0.95, 0.88), dusk_w).lerp(Color(1.0, 0.96, 0.90), night_w)
		var warm_bias := lerpf(lerpf(0.08 * warm_glow_w, 0.15, dusk_w), 0.15, night_w)

		for info in game.catalog._mat_entries:
			var slot_kind: String = info["slot_kind"]
			var glass_mode: String = info["glass_mode"]
			var mat: ShaderMaterial = info["mat"]
			if mat == null:
				continue
			if slot_kind == "foliage":
				mat.set_shader_parameter("wind_sway", true)
				mat.set_shader_parameter("wind_speed", fol_ws)
				mat.set_shader_parameter("wind_amp", fol_wa)
			if slot_kind == "glass":
				if glass_mode == "greenhouse":
					mat.set_shader_parameter("time_of_day_shade_bias", gh_bias)
					mat.set_shader_parameter("night_tint", toon_cur_tint)
					mat.set_shader_parameter("emissive_strength", gh_em)
				elif glass_mode != "sky":
					mat.set_shader_parameter("time_of_day_shade_bias", warm_bias)
					mat.set_shader_parameter("night_tint", warm_t)
					mat.set_shader_parameter("emissive_strength", warm_em)
			else:
				mat.set_shader_parameter("time_of_day_shade_bias", toon_cur_bias)
				mat.set_shader_parameter("night_tint", toon_cur_tint)

	# Smoothly drive streetlamp / lantern OmniLight3Ds from warm_glow_w without discrete pop
	var night_mult := lerpf(lerpf(0.44 * warm_glow_w, 0.74, dusk_w), 1.0, night_w)
	var always_mult := lerpf(lerpf(lerpf(0.62, 0.80, warm_glow_w), 0.88, dusk_w), 1.0, night_w)
	if absf(night_mult - _last_applied_night_mult) > 0.002 or absf(always_mult - _last_applied_always_mult) > 0.002:
		_last_applied_night_mult = night_mult
		_last_applied_always_mult = always_mult
		for item in scene.night_point_lights:
			var l_node: OmniLight3D = item["light"]
			if is_instance_valid(l_node):
				var rec_n: Dictionary = item.get("rec", {})
				var pm_n: float = float(rec_n.get("power_mult", 1.0))
				var env_n: float = maxf(night_mult, 0.78) if (bool(rec_n.get("force_day_lit", false)) and pm_n > 0.01) else night_mult
				l_node.light_energy = float(item["base_energy"]) * env_n * pm_n
		for item in scene.always_point_lights:
			var a_node: OmniLight3D = item["light"]
			if is_instance_valid(a_node):
				var rec_a: Dictionary = item.get("rec", {})
				var pm_a: float = float(rec_a.get("power_mult", 1.0))
				a_node.light_energy = float(item["base_energy"]) * always_mult * pm_a
		scene._enforce_light_visibility_and_cluster_budget()


func _night() -> float:
	var h: float = _render_hour()
	return maxf(1.0 - smoothstep(5.05, 6.65, h), smoothstep(18.25, 20.10, h))


func _mix(dt: float) -> void:
	timer -= dt
	if timer <= 0.0:
		timer = 0.24
		var water_mult := 0.44 if _isle_is_lake else 0.36
		water_gain = db_to_linear(WATER_TRIM_DB) * maxf(_proximity(water) * water_mult, _proximity(falls) * 0.67)
		coast_gain = 0.0 if _isle_is_lake else (db_to_linear(-7.0) * _proximity_range(coast, 4.0, 26.0))
	var is_in := _is_indoor_now()
	var w_now := _weather_now()
	var outdoors := 0.0 if is_in else 1.0
	var is_snow_out: bool = (not is_in) and w_now == SNOW
	gust_wait -= dt
	if gust_wait <= 0.0:
		gust_wait = audio_rng.randf_range(8.0, 20.0)
		gust_target = audio_rng.randf()
	gust = lerpf(gust, gust_target, 1.0 - exp(-dt * 0.24))
	# Tame canopy harshness and blend silky pink/brown white-noise air underneath
	var canopy_mul: float = 0.42 if is_snow_out else 1.0
	_gain("canopy", (0.056 + gust * 0.030 + wind * 0.068) * canopy_mul * outdoors, dt)
	_gain("brook", water_gain * outdoors, dt)
	var eff_rain := 0.0 if (is_in or rain < 0.01) else rain * 0.19
	var eff_roof := 0.0 if (not is_in or roof < 0.01) else roof * 0.20
	_gain("rain", eff_rain, dt, rain < 0.01 or is_in)
	_gain("roof", eff_roof, dt, roof < 0.01 or not is_in)

	# Warm cozy cabin room tone indoors (never -100 dB vacuum!) + silky outdoor breeze/rain/snow pink bed
	var room_target: float = (0.044 + roof * 0.018) if is_in else 0.0
	_gain_player(room_player, room_target, dt, false)
	var pink_target: float = 0.0
	if not is_in:
		if is_snow_out:
			pink_bed_player.pitch_scale = 0.78
			pink_target = 0.054 + gust * 0.016
		elif rain >= 0.01:
			pink_bed_player.pitch_scale = 1.04
			pink_target = 0.042 + rain * 0.068
		else:
			pink_bed_player.pitch_scale = 0.94
			pink_target = 0.038 + gust * 0.016 + wind * 0.030
	_gain_player(pink_bed_player, pink_target, dt, is_in)
	# Coastal surf wash (silent inland and on lake maps with zero Ground.SEA tiles!)
	var ocean_target: float = coast_gain * (0.32 + 0.10 * sin(clock * 0.72) + wind * 0.16) * outdoors
	_gain_player(ocean_player, ocean_target, dt, is_in)
	# Gentle summer daytime cicada shimmer (dry warm hours 09:30–17:45 only)
	var cicada_h := _render_hour()
	var cicada_w := smoothstep(9.5, 11.0, cicada_h) * (1.0 - smoothstep(16.0, 17.8, cicada_h))
	var cicada_target: float = (0.022 * cicada_w * (1.0 - rain)) if ((not is_in) and current_season == "summer" and w_now != SNOW and rain < 0.25) else 0.0
	_gain_player(cicada_player, cicada_target, dt, is_in or rain >= 0.25)
	_mix_calls(dt)

func _reset_call() -> void:
	_call_fading_out = false
	call_player.stop()
	call_kind = ""
	call_wait = audio_rng.randf_range(6.5, 13.0)

func _mix_calls(dt: float) -> void:
	# One foreground voice leaves gaps between phrases even in a busy habitat.
	var w_now := _weather_now()
	if muted or not temperate() or w_now == "soft_snow" or rain >= 0.5:
		if not call_kind.is_empty() or call_player.playing: _reset_call()
		return
	if _call_fading_out:
		if not call_player.playing:
			_call_fading_out = false
			call_kind = ""
		else:
			var cur_lin: float = db_to_linear(call_player.volume_db)
			var next_lin: float = move_toward(cur_lin, 0.0, dt * 0.14)
			if next_lin <= 0.0005:
				call_player.stop()
				_call_fading_out = false
				call_kind = ""
			else:
				call_player.volume_db = linear_to_db(next_lin)
		return
	var night := _night() >= 0.5
	var bank := smoothstep(0.025, 0.14, water_gain)
	if (call_kind == "songbirds" and night) or (call_kind in ["crickets", "frogs"] and not night) \
			or (call_kind in ["frogs", "ripples"] and bank == 0.0):
		if playback and call_player.playing:
			_call_fading_out = true
			return
		_reset_call()
	call_wait -= dt
	if call_wait > 0.0 or call_player.playing: return
	var primary := "crickets" if night else "songbirds"
	var choices := [primary, primary, primary, "leaves"]
	if w_now == AUTUMN: choices.append("leaves")
	if bank > 0.0:
		choices.append("ripples")
		if night: choices.append("frogs")
	var kind: String = choices[audio_rng.randi_range(0, choices.size() - 1)]
	if kind == call_kind and kind != primary: kind = primary
	call_kind = kind
	call_player.stream = _next_phrase(kind)
	call_player.pitch_scale = audio_rng.randf_range(0.92, 1.07)
	var gain: float = CALL_GAINS[kind] * audio_rng.randf_range(0.62, 0.96) * (1.0 - rain)
	if kind in ["frogs", "ripples"]: gain *= bank
	call_player.volume_db = linear_to_db(maxf(gain, 0.00001))
	if playback: call_player.play()
	var cur_h: float = _render_hour()
	var dawn: bool = cur_h >= 6.0 and cur_h < 9.0
	call_wait = audio_rng.randf_range(9.5, 16.0) if dawn else audio_rng.randf_range(11.0, 17.6)

func _listener_world_pos() -> Vector3:
	if _isle_climate_active and game != null:
		var ik: Variant = game.get("isle_kernel")
		if ik != null:
			var pa: Variant = ik.get("player_actor")
			if pa is Node3D and is_instance_valid(pa):
				return (pa as Node3D).global_position
	if game != null and game.get("cam_target_pos") is Vector3:
		return game.cam_target_pos
	return Vector3.ZERO

func _proximity(points: PackedVector3Array) -> float:
	return _proximity_range(points, 2.5, 15.0)


func _proximity_range(points: PackedVector3Array, near_m: float, far_m: float) -> float:
	if points.is_empty():
		return 0.0
	var listener := _listener_world_pos()
	var d := 1000000.0
	for pos in points:
		d = minf(d, pos.distance_squared_to(listener))
	return 1.0 - smoothstep(near_m, far_m, sqrt(d))


func _gain(key: String, gain: float, dt: float, fast_fade: bool = false) -> void:
	_gain_player(players[key], gain, dt, fast_fade)


func _gain_player(track: AudioStreamPlayer, gain: float, dt: float, fast_fade: bool = false) -> void:
	if track == null or not is_instance_valid(track):
		return
	var target: float = 0.0 if muted else gain
	if target <= 0.0001 and track.volume_db <= -99.0:
		return
	var current: float = 0.0 if track.volume_db <= -99.0 else db_to_linear(track.volume_db)
	if target <= 0.0001 and current < 0.0008:
		track.volume_db = -100.0
		return
	if absf(current - target) < 0.0003:
		return
	var speed: float = 16.0 if (muted or fast_fade) else 2.4
	var value: float = lerpf(current, target, 1.0 - exp(-dt * speed))
	if target <= 0.0001 and value < 0.0006:
		track.volume_db = -100.0
		return
	track.volume_db = linear_to_db(maxf(0.00001, value))


func _next_phrase(kind: String) -> AudioStreamOggVorbis:
	# Exhaust each bank before reusing clips. Preserve history across scene changes.
	var bag: Array = call_bags.get(kind, [])
	if bag.is_empty():
		bag = call_bank[kind].duplicate()
		call_bags[kind] = bag
	var index := audio_rng.randi_range(0, bag.size() - 1)
	if bag[index] == last_calls.get(kind):
		index = (index + 1) % bag.size()
	var clip: AudioStreamOggVorbis = bag.pop_at(index)
	last_calls[kind] = clip
	return clip


func _collect_building_obstacle_boxes() -> Array[Dictionary]:
	var boxes: Array[Dictionary] = []
	if scene == null or scene.is_indoor_scene:
		return boxes
	var eave_pad := 0.45
	for b_spec in scene.outdoor_buildings:
		var bp: Array = b_spec.get("pos", [0.0, 0.0, 0.0])
		var by: float = float(bp[1])
		var center_xz := Vector2(float(bp[0]), float(bp[2]))
		var hw: float = float(b_spec.get("width_m", 4.0)) * 0.5 + eave_pad
		var hd: float = float(b_spec.get("depth_m", 3.0)) * 0.5 + eave_pad
		var floors: int = clampi(int(b_spec.get("floors", 1)), 1, 2)
		var floor_h: float = float(b_spec.get("floor_height_m", 3.35))
		var plinth_h: float = float(b_spec.get("plinth_height_m", 0.68))
		var roof_h: float = float(b_spec.get("roof_height_m", 1.88))
		var top_y: float = by + plinth_h + float(floors) * floor_h + roof_h
		var b_axis := Vector2.RIGHT.rotated(-deg_to_rad(float(b_spec.get("rot_y", 0.0))))
		boxes.append({
			"center": center_xz,
			"axis": b_axis,
			"hw": hw,
			"hd": hd,
			"min_y": by - 0.30,
			"top_y": top_y
		})
		var w_lay: Dictionary = OutdoorBuildingBuilder.compute_wing_layout(b_spec)
		if bool(w_lay.get("active", false)):
			var w_center: Vector2 = center_xz + b_axis * float(w_lay["cx"]) + b_axis.orthogonal() * float(w_lay["cz"])
			var w_floors: int = int(w_lay.get("floors", 1))
			var w_top_y: float = by + plinth_h + float(w_floors) * floor_h + roof_h * 0.85
			boxes.append({
				"center": w_center,
				"axis": b_axis,
				"hw": float(w_lay["width_m"]) * 0.5 + eave_pad,
				"hd": float(w_lay["depth_m"]) * 0.5 + eave_pad,
				"min_y": by - 0.30,
				"top_y": w_top_y
			})
	return boxes


func _rebuild() -> void:
	dirty = false
	timer = 0.0
	_last_rebuilt_weather = scene.scene_weather if scene != null else ""
	_last_rebuilt_biome = scene.outdoor_biome if scene != null else ""
	water.clear()
	falls.clear()
	var blossoms := PackedVector3Array()
	var perches := PackedVector3Array()
	var bank := PackedVector3Array()
	var trees := PackedVector4Array()
	var paths := PackedVector4Array()
	var lanes := PackedVector4Array()
	var grid = game.terrain_grid
	var bldg_boxes: Array[Dictionary] = _collect_building_obstacle_boxes()
	fauna.set_environment_obstacles(grid, bldg_boxes)
	var allow_pond_fish: bool = temperate() and scene.scene_weather != SNOW
	if temperate():
		for i in mini(1024, scene.spawned_records.size()):
			var data: Dictionary = scene.spawned_records[i]["data"]
			var id := String(data.get("id", ""))
			var xyz: Array = data.get("pos", [0.0, 0.0, 0.0])
			var pos := Vector3(xyz[0], xyz[1], xyz[2])
			if id.begins_with("tree_"):
				var sz: Vector3 = game.catalog.get_block_size_vec(id)
				var perch_pt := pos + Vector3.UP * sz.y
				if fauna.has_perch_clearance(perch_pt, 0.90):
					perches.append(perch_pt)
				trees.append(Vector4(pos.x, pos.z, sz.y * 0.94, sz.x * 0.51))
			elif id in ["env_bush_hydrangea", "env_wildflower_patch", "prop_flowerpots"]:
				blossoms.append(pos + Vector3.UP * game.catalog.get_block_size_vec(id).y)
			elif id == "env_waterside_reeds":
				bank.append(pos)
		if grid != null and grid.is_active:
			for z in grid.rows:
				for x in grid.cols:
					if not grid.is_water(x, z):
						continue
					var here: Vector3 = grid.cell_center_world(x, z)
					water.append(here)
					for step in [Vector2i.RIGHT, Vector2i.DOWN]:
						var n: Vector2i = Vector2i(x, z) + step
						if n.x >= grid.cols or n.y >= grid.rows or not grid.is_water(n.x, n.y):
							continue
						var other: Vector3 = grid.cell_center_world(n.x, n.y)
						if is_equal_approx(here.y, other.y):
							if allow_pond_fish:
								paths.append(Vector4(here.x, here.z, other.x, other.z))
						else:
							falls.append((here + other) * 0.5)
	# Prefer separated lanes near the camera centre, never crossing weirs. Hide pond fish in soft_snow winter freeze.
	if allow_pond_fish:
		var candidates := Array(paths)
		candidates.sort_custom(func(a, b): return Vector2(a.x, a.y).length_squared() < Vector2(b.x, b.y).length_squared())
		for path in candidates:
			var free := true
			for other in lanes:
				if Vector2(path.x + path.z, path.y + path.w).distance_to(Vector2(other.x + other.z, other.y + other.w)) < 7.0:
					free = false
			if free:
				lanes.append(path)
			if lanes.size() == 4:
				break
	if grid != null and grid.mat_water != null:
		grid.mat_water.set_shader_parameter("lane_count", lanes.size())
		grid.mat_water.set_shader_parameter("crown_count", mini(trees.size(), 8))
		lanes.resize(4)
		trees.resize(8)
		grid.mat_water.set_shader_parameter("fish_lanes", lanes)
		grid.mat_water.set_shader_parameter("crowns", trees)
	if game != null and game.get("catalog") != null:
		fauna.set_catalog(game.get("catalog") as ValleyCatalog)
	fauna.populate(blossoms, perches, bank, water, _isle_is_lake)


func get_status_snapshot() -> Dictionary:
	var vis_butterflies := 0
	var vis_skimmers := 0
	var vis_birds := 0
	var vis_fireflies := 0
	if fauna != null and fauna.visible:
		for b in fauna.butterflies:
			if b[0].visible:
				vis_butterflies += 1
		for sk in fauna.skimmers:
			if sk[0].visible:
				vis_skimmers += 1
		for bd in fauna.birds:
			if bd[0].visible:
				vis_birds += 1
		for sp in fauna.sparks:
			if sp.visible:
				vis_fireflies += 1
	var fish_lanes := 0
	if game != null and game.terrain_grid != null and game.terrain_grid.mat_water != null:
		var raw_lanes: Variant = game.terrain_grid.mat_water.get_shader_parameter("lane_count")
		fish_lanes = int(raw_lanes) if raw_lanes != null else 0
	return {
		"ok": true,
		"temperate": temperate() if scene != null else false,
		"deterministic_model_enabled": deterministic_model_enabled,
		"automatic": automatic,
		"preview": preview,
		"base_weather": base_weather,
		"active_weather": _weather_now() if (_isle_climate_active or scene != null) else "",
		"season": current_season,
		"phenomenon": current_phenomenon,
		"phenomenon_label": current_phenomenon_label,
		"phase": snappedf(phase, 0.001),
		"rain": snappedf(rain, 0.001),
		"wet": snappedf(wet, 0.001),
		"cover": snappedf(cover, 0.001),
		"wind": snappedf(wind, 0.001),
		"mist_far": snappedf(float(game.last_mist_far) if game != null and ("last_mist_far" in game) else 0.0, 0.001),
		"mist_basin": snappedf(float(game.last_mist_basin) if game != null and ("last_mist_basin" in game) else 0.0, 0.001),
		"roof_rain": snappedf(roof, 0.001),
		"roof_hold_s": snappedf(roof_hold, 0.01),
		"ambience_muted": muted,
		"water_gain": snappedf(water_gain, 0.001),
		"coast_gain": snappedf(coast_gain, 0.001),
		"water_cells": water.size(),
		"coast_cells": coast.size(),
		"waterfall_cells": falls.size(),
		"fish_lanes": fish_lanes,
		"fauna_visible": fauna.visible if fauna != null else false,
		"fauna": {
			"butterflies": vis_butterflies,
			"dragonflies": vis_skimmers,
			"songbirds": vis_birds,
			"fireflies": vis_fireflies
		}
	}


func apply_rpc_mode(params: Dictionary) -> Dictionary:
	if params.has("phase"):
		var raw_ph: Variant = params["phase"]
		if not (raw_ph is float or raw_ph is int) or not is_finite(float(raw_ph)):
			return {"ok": false, "reason": "non_finite_number"}
	if params.has("ambience_muted"):
		muted = bool(params["ambience_muted"])
	if params.has("preview_shower") and bool(params["preview_shower"]):
		if temperate() and scene.scene_weather != SNOW:
			if scene.scene_weather != RAIN:
				base_weather = scene.scene_weather
			elif base_weather not in [CLEAR, AUTUMN]:
				base_weather = AUTUMN if scene.outdoor_biome == "autumn_ochre" else CLEAR
			automatic = true
			_manual_smooth_active = false
			_auto_blend_t = 1.0
			preview = true
			phase = 0.59 if scene.scene_weather == RAIN else 0.34
			game._sync_weather_and_lighting()
	elif params.has("automatic"):
		var want_auto := bool(params["automatic"])
		if not want_auto:
			pin_weather(true)
			game._sync_weather_and_lighting()
		elif temperate() and scene.scene_weather != SNOW:
			if scene.scene_weather != RAIN:
				base_weather = scene.scene_weather
			elif base_weather not in [CLEAR, AUTUMN]:
				base_weather = AUTUMN if scene.outdoor_biome == "autumn_ochre" else CLEAR
			automatic = true
			_manual_smooth_active = false
			_auto_blend_t = 1.0
			preview = false
			if params.has("phase"):
				phase = fposmod(float(params["phase"]), 1.0)
			game._sync_weather_and_lighting()
	elif params.has("phase") and automatic:
		phase = fposmod(float(params["phase"]), 1.0)
	advance(0.0)
	return get_status_snapshot()
