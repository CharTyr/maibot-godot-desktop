extends Node3D
## Transient environment, circadian white-noise mixer & spatial soundscape director.
## U and RPC pin the current scene. No simulated state in saves.
const Fauna = preload("res://scripts/valley_fauna.gd")
const WeatherModel = preload("res://scripts/valley_weather_model.gd")
const RAIN = "summer_rain"
const AUTUMN = "falling_leaves"
const CLEAR = "clear_pollen"
const SNOW = "soft_snow"
const PERIOD = 360.0
const WATER_TRIM_DB := -8.0
const LOOPS = ["canopy", "brook", "rain", "roof"]
const CALL_COUNTS = {"songbirds": 8, "crickets": 4, "frogs": 3, "leaves": 3, "ripples": 3, "owl": 3}
const CALL_GAINS = {"songbirds": 0.038, "crickets": 0.034, "frogs": 0.038, "leaves": 0.036, "ripples": 0.036, "owl": 0.033}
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
var gust_wait := 6.0
var gust_duration := 0.0
var gust_strength := 0.0

var call_player := AudioStreamPlayer.new()
var room_player := AudioStreamPlayer.new()
var pink_bed_player := AudioStreamPlayer.new()
var ocean_player := AudioStreamPlayer.new()
var lake_lap_player := AudioStreamPlayer.new()
var waterfall_player := AudioStreamPlayer.new()
var hearth_player := AudioStreamPlayer.new()
var cicada_player := AudioStreamPlayer.new()
var _extra_streams_loaded := false
var _lazy_stream_specs: Dictionary = {} # AudioStreamPlayer -> [stem, pitch_lo, pitch_hi]

var _call_fading_out := false
var outdoor_rain_held := false
var call_bank := {} # kind -> {clip index -> AudioStreamOggVorbis}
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
var lake_shore := PackedVector3Array()
var perches_anchors := PackedVector3Array()
var bank_anchors := PackedVector3Array()

var timer := 0.0
var water_gain := 0.0
var waterfall_gain := 0.0
var coast_gain := 0.0
var lake_gain := 0.0
var hearth_gain := 0.0
var water_pan := 0.0
var coast_pan := 0.0
var call_pan := 0.0

var _isle_is_lake := false
var _indoor_open_window_ratio := 0.0
var _indoor_lit_hearth := false
var _indoor_is_tent := false
var _study_modal_open := false
var _outdoor_campfire_prox := 0.0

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
const BIOME_BG_HEX := {
	"meadow_summer": "#588243",
	"autumn_ochre": "#A67E3E",
	"misty_coast": "#528379",
	"arid_sandstone": "#B8925E",
}
var _last_atmo_sync_sig: int = 0
var _has_atmo_sync_sig: bool = false
var _last_acoustic_profile_sig: int = -1
var _isle_climate_active: bool = false
var _isle_weather_id: String = CLEAR
var _isle_season_id: String = "summer"
var _isle_is_indoor: bool = false
var _isle_solar_h: float = 12.0
var _last_isle_air_intensity: float = -1.0
var _last_isle_rip_intensity: float = -1.0
var _cached_ws: Variant = null
var _cached_kernel: Variant = null
var _cached_actor: Variant = null
var _cached_ctrl: Variant = null
var _cached_ctrl_has_is_running: bool = false
var _fauna_player_pos: Vector3 = Vector3.INF
var _fauna_player_running: bool = false
const ToyboxSfx = preload("res://scripts/valley_toybox_sfx.gd")
var _indoor_door_open_ratio := 0.0
var _occlusion_wall_layers: int = 0
var _occlusion_cliff_layers: int = 0
var _cached_building_boxes: Array[Dictionary] = []
var _last_zone_occlusion: Dictionary = {}


func _exit_tree() -> void:
	call_player.stop()
	for extra_p in [room_player, pink_bed_player, ocean_player, lake_lap_player, waterfall_player, hearth_player, cicada_player]:
		if is_instance_valid(extra_p):
			(extra_p as AudioStreamPlayer).stop()
	for p_v in players.values():
		if is_instance_valid(p_v):
			(p_v as AudioStreamPlayer).stop()
	if is_instance_valid(notice):
		notice.queue_free()
		notice = null


static func _load_looping_ogg(asset_stem: String) -> AudioStreamOggVorbis:
	var path := "res://assets/ambience/%s.ogg" % asset_stem
	if not ResourceLoader.exists(path):
		return null
	var st := load(path) as AudioStreamOggVorbis
	if st != null:
		st.loop = true
	return st


func _ensure_player_stream_loaded(pl: AudioStreamPlayer) -> void:
	if pl == null or pl.stream != null:
		return
	var spec: Variant = _lazy_stream_specs.get(pl, null)
	if not (spec is Array):
		return
	var arr := spec as Array
	var st := _load_looping_ogg(String(arr[0]))
	if st != null:
		pl.stream = st
		pl.pitch_scale = audio_rng.randf_range(float(arr[1]), float(arr[2]))


func ensure_extra_streams_loaded() -> void:
	## 显式加载额外的环境音和猫头鹰鸣叫，供声学检查使用。
	if _extra_streams_loaded:
		return
	_extra_streams_loaded = true
	var bed_defs: Array[Array] = [
		[room_player, "room_tone", 0.98, 1.02],
		[pink_bed_player, "breeze_velvet", 0.96, 1.03],
		[ocean_player, "ocean_surf", 0.97, 1.03],
		[lake_lap_player, "lake_lap", 0.97, 1.03],
		[waterfall_player, "waterfall_mist", 0.97, 1.03],
		[hearth_player, "hearth_ember", 0.96, 1.04],
		[cicada_player, "cicadas_distant", 0.97, 1.02],
	]
	for bd in bed_defs:
		var pl := bd[0] as AudioStreamPlayer
		if pl != null:
			if pl.stream == null:
				var st := _load_looping_ogg(String(bd[1]))
				if st != null:
					pl.stream = st
					pl.pitch_scale = audio_rng.randf_range(float(bd[2]), float(bd[3]))
			if playback and pl.stream != null and pl.is_inside_tree() and not pl.playing:
				pl.play(audio_rng.randf_range(0.0, maxf(0.1, pl.stream.get_length() - 0.2)))
				if pl.volume_db <= -99.0:
					pl.stream_paused = true
	_ensure_call_bank("owl")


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
	var lazy_base_loops := OS.has_feature("web")
	for key in LOOPS:
		var player := AudioStreamPlayer.new()
		# Web 的 Sample 模式会在首次播放时解码整段长循环，阻塞相机移动。
		player.playback_type = AudioServer.PLAYBACK_TYPE_STREAM
		player.name = "Ambient_" + key
		player.bus = "AmbienceWater" if key == "brook" else "Ambience"
		player.volume_db = -100.0
		add_child(player)
		players[key] = player
		_lazy_stream_specs[player] = [key, 0.97, 1.03]
		if not lazy_base_loops:
			var stream := load("res://assets/ambience/%s.ogg" % key) as AudioStreamOggVorbis
			stream.loop = true
			player.stream = stream
			if playback:
				player.pitch_scale = audio_rng.randf_range(0.97, 1.03)
				player.play(audio_rng.randf_range(0.0, stream.get_length()))
				player.stream_paused = true

	call_player.playback_type = AudioServer.PLAYBACK_TYPE_STREAM
	call_player.name = "Ambient_Call"
	call_player.bus = "AmbienceCall"
	add_child(call_player)

	# Separate prime-length Vorbis white-noise beds (outside `players` dict so nature_check invariants stay intact).
	# Loaded individually on first audible gain in _gain_player() instead of blocking boot.
	var extra_specs: Array[Array] = [
		[room_player, "Ambient_RoomTone", "Ambience", "room_tone", 0.98, 1.02],
		[pink_bed_player, "Ambient_PinkBreeze", "Ambience", "breeze_velvet", 0.96, 1.03],
		[ocean_player, "Ambient_OceanSurf", "AmbienceCoast", "ocean_surf", 0.97, 1.03],
		[lake_lap_player, "Ambient_LakeLap", "AmbienceCoast", "lake_lap", 0.97, 1.03],
		[waterfall_player, "Ambient_WaterfallMist", "AmbienceWater", "waterfall_mist", 0.97, 1.03],
		[hearth_player, "Ambient_HearthEmber", "Ambience", "hearth_ember", 0.96, 1.04],
		[cicada_player, "Ambient_SummerCicadas", "Ambience", "cicadas_distant", 0.97, 1.02],
	]
	for es in extra_specs:
		var ep := es[0] as AudioStreamPlayer
		ep.playback_type = AudioServer.PLAYBACK_TYPE_STREAM
		ep.name = String(es[1])
		ep.bus = String(es[2])
		ep.volume_db = -100.0
		add_child(ep)
		_lazy_stream_specs[ep] = [String(es[3]), float(es[4]), float(es[5])]

	notice = Label.new()
	notice.position = Vector2(20, 68)
	notice.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	notice.visible = false
	var shared_px_font: Font = UITheme.get_pixel_font()
	if shared_px_font != null:
		notice.add_theme_font_override("font", shared_px_font)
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


func _silence_track(track: AudioStreamPlayer) -> void:
	if track == null or not is_instance_valid(track):
		return
	track.volume_db = -100.0
	if track.playing and not track.stream_paused:
		track.stream_paused = true


func _apply_acoustic_profile_if_dirty(is_in: bool, open_ratio: float, is_tent: bool, is_snow: bool, study_open: bool, immediate: bool) -> void:
	var sig: int = (1 if is_in else 0) \
		| ((1 if is_tent else 0) << 1) \
		| ((1 if is_snow else 0) << 2) \
		| ((1 if study_open else 0) << 3) \
		| (int(roundf(open_ratio * 100.0)) << 4)
	if not immediate and sig == _last_acoustic_profile_sig:
		return
	_last_acoustic_profile_sig = sig
	UITheme.set_ambience_acoustic_profile(is_in, open_ratio, is_tent, is_snow, study_open, immediate)


func compute_zone_occlusion_profile(
	is_in: bool,
	door_open_ratio: float = 0.0,
	open_window_ratio: float = 0.0,
	is_tent: bool = false,
	is_snow: bool = false,
	study_open: bool = false,
	wall_layers: int = 0,
	cliff_layers: int = 0
) -> Dictionary:
	## Unified geometric + zone LPF/dB occlusion profile shared by Ambience and SFX buses.
	var occl := ToyboxSfx.compute_sound_occlusion(Vector3.INF, Vector3.INF, {
		"listener_indoor": is_in,
		"source_indoor": false,
		"door_open_ratio": door_open_ratio,
		"open_window_ratio": open_window_ratio,
		"is_tent": is_tent,
		"wall_layers": wall_layers,
		"cliff_layers": cliff_layers,
	})
	var target_hz := 5800.0
	var target_wet := 0.13
	if is_in:
		if is_tent:
			target_hz = lerpf(2750.0, 4200.0, clampf(door_open_ratio, 0.0, 1.0))
			target_wet = 0.10
		else:
			var win_hz := lerpf(2150.0, 3450.0, clampf(open_window_ratio, 0.0, 1.0))
			target_hz = lerpf(win_hz, 4350.0, clampf(door_open_ratio, 0.0, 1.0))
			target_wet = lerpf(0.16, 0.12, maxf(clampf(open_window_ratio, 0.0, 1.0), clampf(door_open_ratio, 0.0, 1.0)))
	elif is_snow:
		target_hz = 4200.0
		target_wet = 0.10
	elif study_open:
		target_hz = 4500.0
		target_wet = 0.12
	if wall_layers > 0:
		target_hz *= pow(0.68, float(wall_layers))
	if cliff_layers > 0:
		target_hz *= pow(0.74, float(cliff_layers))
	target_hz = clampf(target_hz, ToyboxSfx.OCCL_MIN_CUTOFF_HZ, 5800.0)
	_last_zone_occlusion = {
		"cutoff_hz": target_hz,
		"sfx_cutoff_hz": float(occl["cutoff_hz"]),
		"atten_db": float(occl["atten_db"]),
		"reverb_wet": target_wet,
		"door_open_ratio": clampf(door_open_ratio, 0.0, 1.0),
		"open_window_ratio": clampf(open_window_ratio, 0.0, 1.0),
		"wall_layers": wall_layers,
		"cliff_layers": cliff_layers,
	}
	return _last_zone_occlusion.duplicate(true)


func sync_isle_indoor_acoustics(
	p_open_window_ratio: float,
	p_lit_hearth: bool,
	p_is_tent: bool = false,
	p_study_modal: bool = false,
	p_door_open_ratio: float = 0.0,
	p_wall_layers: int = 0,
	p_cliff_layers: int = 0
) -> void:
	_indoor_open_window_ratio = clampf(p_open_window_ratio, 0.0, 1.0)
	_indoor_door_open_ratio = clampf(p_door_open_ratio, 0.0, 1.0)
	_occlusion_wall_layers = maxi(0, p_wall_layers)
	_occlusion_cliff_layers = maxi(0, p_cliff_layers)
	_indoor_lit_hearth = p_lit_hearth
	_indoor_is_tent = p_is_tent
	_study_modal_open = p_study_modal
	ToyboxSfx.set_acoustic_zone_state({
		"listener_indoor": _is_indoor_now(),
		"door_open_ratio": _indoor_door_open_ratio,
		"open_window_ratio": _indoor_open_window_ratio,
		"is_tent": _indoor_is_tent,
		"wall_layers": _occlusion_wall_layers,
		"cliff_layers": _occlusion_cliff_layers,
		"obstacle_boxes": _cached_building_boxes,
	})
	var prof := compute_zone_occlusion_profile(
		_is_indoor_now(),
		_indoor_door_open_ratio,
		_indoor_open_window_ratio,
		_indoor_is_tent,
		_weather_now() == SNOW,
		_study_modal_open,
		_occlusion_wall_layers,
		_occlusion_cliff_layers
	)
	_apply_acoustic_profile_if_dirty(
		_is_indoor_now(),
		_indoor_open_window_ratio,
		_indoor_is_tent,
		_weather_now() == SNOW,
		_study_modal_open,
		false
	)
	if UITheme._ambience_lpf_fx != null and (_indoor_door_open_ratio > 0.001 or _occlusion_wall_layers > 0 or _occlusion_cliff_layers > 0):
		UITheme._ambience_target_cutoff_hz = float(prof["cutoff_hz"])


func emit_curiosity_sound_cue(world_pos: Vector3, kind: String = "curiosity_cue", ctx: Node = null) -> Dictionary:
	## Non-intrusive P1 spatial sound attraction cue with full occlusion & priority handling.
	var use_ctx: Node = ctx if ctx != null else self
	var zone_ctx := {
		"listener_indoor": _is_indoor_now(),
		"source_indoor": false,
		"door_open_ratio": _indoor_door_open_ratio,
		"open_window_ratio": _indoor_open_window_ratio,
		"is_tent": _indoor_is_tent,
		"wall_layers": _occlusion_wall_layers,
		"cliff_layers": _occlusion_cliff_layers,
		"obstacle_boxes": _cached_building_boxes,
	}
	return ToyboxSfx.submit_prioritized_sfx(
		kind,
		ToyboxSfx.PRIORITY_P1_DISCOVERY,
		use_ctx,
		world_pos,
		-3.5,
		-1.0,
		zone_ctx
	)


func _poll_live_isle_acoustic_context() -> void:
	if not _isle_climate_active or game == null:
		_indoor_open_window_ratio = 0.0
		_indoor_door_open_ratio = 0.0
		_occlusion_wall_layers = 0
		_occlusion_cliff_layers = 0
		_indoor_lit_hearth = false
		_indoor_is_tent = false
		_study_modal_open = false
		_outdoor_campfire_prox = 0.0
		return
	var ik: Variant = game.get("isle_kernel")
	if ik == null or not is_instance_valid(ik):
		return
	var in_st: Variant = ik.get("_interior_stage")
	if _isle_is_indoor:
		if in_st != null and is_instance_valid(in_st) and bool(in_st.get("is_active")):
			_indoor_open_window_ratio = float(in_st.call("get_open_window_ratio")) if in_st.has_method("get_open_window_ratio") else (1.0 if bool(in_st.call("has_open_window")) else 0.0)
			_indoor_door_open_ratio = float(in_st.call("get_open_door_ratio")) if in_st.has_method("get_open_door_ratio") else (1.0 if (in_st.get("door_open") is bool and bool(in_st.get("door_open"))) else 0.0)
			_indoor_lit_hearth = bool(in_st.call("has_lit_hearth")) if in_st.has_method("has_lit_hearth") else false
			_indoor_is_tent = bool(in_st.call("is_camp_tent")) if in_st.has_method("is_camp_tent") else false
		_outdoor_campfire_prox = 0.0
	else:
		_indoor_open_window_ratio = 0.0
		_indoor_door_open_ratio = 0.0
		_indoor_lit_hearth = false
		_indoor_is_tent = false
		var wp_mod: Variant = ik.get("world_props")
		if wp_mod != null and is_instance_valid(wp_mod) and wp_mod.has_method("get_nearest_lit_campfire_distance"):
			var d_cf := float(wp_mod.call("get_nearest_lit_campfire_distance", _listener_world_pos()))
			_outdoor_campfire_prox = 1.0 - smoothstep(2.0, 13.5, d_cf) if d_cf < 13.5 else 0.0
		else:
			_outdoor_campfire_prox = 0.0
	var ui_r: Variant = ik.get("ui_root")
	var book_open := false
	if ui_r != null and is_instance_valid(ui_r) and ui_r.has_method("is_modal_open"):
		for m_id in ["passport_modal", "daily_book", "critterpedia_modal", "mailbox_modal", "photo_album_modal"]:
			if bool(ui_r.call("is_modal_open", m_id)):
				book_open = true
				break
	_study_modal_open = book_open
	ToyboxSfx.set_acoustic_zone_state({
		"listener_indoor": _isle_is_indoor,
		"door_open_ratio": _indoor_door_open_ratio,
		"open_window_ratio": _indoor_open_window_ratio,
		"is_tent": _indoor_is_tent,
		"wall_layers": _occlusion_wall_layers,
		"cliff_layers": _occlusion_cliff_layers,
		"obstacle_boxes": _cached_building_boxes,
	})


func apply_isle_climate(weather_id: String, season_id: String, is_indoor: bool, solar_h: float = 12.0) -> void:
	## Direct Isle climate bridge: drives mv_climate, wind gusts, rain/roof beds, cutaway window trickle,
	## biome shoreline/waterfall/hearth beds, wildlife call bank, and 2D pixel fauna + fireflies!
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
		_poll_live_isle_acoustic_context()
		_apply_acoustic_profile_if_dirty(
			is_indoor,
			_indoor_open_window_ratio,
			_indoor_is_tent,
			clean_w == SNOW,
			_study_modal_open,
			not was_active
		)
		if is_indoor:
			_reset_call()
			for key in LOOPS:
				if key != "roof" and players.has(key):
					_silence_track(players[key] as AudioStreamPlayer)
			for ep_in in [ocean_player, lake_lap_player, waterfall_player, cicada_player]:
				_silence_track(ep_in as AudioStreamPlayer)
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
				_silence_track(players["roof"] as AudioStreamPlayer)
			if clean_w != RAIN and players.has("rain"):
				_silence_track(players["rain"] as AudioStreamPlayer)
	else:
		_isle_is_indoor = is_indoor
		_poll_live_isle_acoustic_context()
		_apply_acoustic_profile_if_dirty(
			is_indoor,
			_indoor_open_window_ratio,
			_indoor_is_tent,
			clean_w == SNOW,
			_study_modal_open,
			false
		)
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
	## Receives {blossoms, perches, bank, water, falls, coast, lake_shore, buildings}
	## from IsleWorldProps.collect_fauna_and_water_anchors() to drive spatial brook, waterfall mist,
	## ocean surf, alpine lake shore lap, directional wildlife calls, and 2D fauna/fireflies!
	dirty = false
	timer = 0.0
	water = _coerce_vec3_array(anchors.get("water", PackedVector3Array()))
	falls = _coerce_vec3_array(anchors.get("falls", PackedVector3Array()))
	coast = _coerce_vec3_array(anchors.get("coast", PackedVector3Array()))
	lake_shore = _coerce_vec3_array(anchors.get("lake_shore", PackedVector3Array()))
	_isle_is_lake = bool(anchors.get("is_lake", false))
	var blossoms := _coerce_vec3_array(anchors.get("blossoms", PackedVector3Array()))
	var perches := _coerce_vec3_array(anchors.get("perches", PackedVector3Array()))
	var bank := _coerce_vec3_array(anchors.get("bank", PackedVector3Array()))
	perches_anchors = perches
	bank_anchors = bank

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
	_cached_building_boxes = bldg_boxes.duplicate(true)
	ToyboxSfx.set_acoustic_zone_state({"obstacle_boxes": _cached_building_boxes})
	fauna.set_environment_obstacles(nav_grid, bldg_boxes)
	if game != null and game.get("catalog") != null:
		fauna.set_catalog(game.get("catalog") as ValleyCatalog)
	var fauna_water := water.duplicate()
	if _isle_is_lake and not lake_shore.is_empty():
		for lw in lake_shore:
			if fauna_water.size() >= 128:
				break
			fauna_water.append(lw)
	fauna.populate(blossoms, perches, bank, fauna_water, _isle_is_lake)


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
		if game.weather_system.air_mat != null:
			game.weather_system.air_mat.set_shader_parameter("intensity", 1.0)
		if game.weather_system.ripple_mat != null:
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
			if key != "roof" and players.has(key):
				_silence_track(players[key] as AudioStreamPlayer)
		roof = maxf(roof, rain)
		if rain > 0.01:
			outdoor_rain_held = true
			roof_hold = 0.0
		else:
			outdoor_rain_held = false
			roof = 0.0
			roof_hold = 0.0
			if players.has("roof"):
				_silence_track(players["roof"] as AudioStreamPlayer)
	else:
		outdoor_rain_held = (scene.scene_weather == RAIN)
		roof = 0.0
		roof_hold = 0.0
		if players.has("roof"):
			_silence_track(players["roof"] as AudioStreamPlayer)
		if scene.scene_weather != RAIN and players.has("rain"):
			_silence_track(players["rain"] as AudioStreamPlayer)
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
	if is_instance_valid(notice):
		notice.text = msg
		remaining = 1.4 if not msg.is_empty() else 0.0
		notice.visible = remaining > 0.0


func _process(delta: float) -> void:
	if game == null:
		return
	var dt := minf(delta, 0.1)
	if dirty:
		if _isle_climate_active:
			dirty = false
		else:
			_rebuild()
	if remaining > 0.0:
		remaining = maxf(0.0, remaining - dt)
		if is_instance_valid(notice):
			notice.modulate.a = smoothstep(0.0, 0.4, remaining)
			notice.visible = remaining > 0.0
	clock = fmod(clock + dt, 4096.0)
	advance(dt)
	_mix(dt)
	UITheme.tick_audio_bus_smoothing(dt)
	ToyboxSfx.tick_acoustic_engine(dt)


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
				var dew_floor := 0.26 if (_isle_season_id != "winter" and _isle_solar_h >= 5.5 and _isle_solar_h <= 8.25) else 0.0
				wet = move_toward(wet, dew_floor, dt / 45.0)
		var night_i := _night()
		var daylight_i := 0.0 if _isle_is_indoor else (1.0 - night_i)
		RenderingServer.global_shader_parameter_set("mv_climate", Vector4(roof if _isle_is_indoor else cover, wind, daylight_i, clock))
		if _cached_ws == null or not is_instance_valid(_cached_ws):
			if game != null:
				var ws_v: Variant = game.get("weather_system")
				if ws_v is Node:
					_cached_ws = ws_v
		if _cached_ws != null:
			if not _isle_is_indoor:
				var air_i := 1.0 - 0.84 * night_i if _isle_weather_id == CLEAR else (rain if _isle_weather_id == RAIN else 1.0)
				if absf(air_i - _last_isle_air_intensity) > 0.001 and _cached_ws.air_mat != null:
					_last_isle_air_intensity = air_i
					_cached_ws.air_mat.set_shader_parameter("intensity", air_i)
			var rip_i := 0.0 if _isle_is_indoor else rain
			if absf(rip_i - _last_isle_rip_intensity) > 0.001 and _cached_ws.ripple_mat != null:
				_last_isle_rip_intensity = rip_i
				_cached_ws.ripple_mat.set_shader_parameter("intensity", rip_i)
		var wb_open_i: bool = game != null and game.get("workbench") != null and bool(game.workbench.is_open)
		fauna.visible = (not _isle_is_indoor) and _isle_weather_id != SNOW and not wb_open_i
		if fauna.visible:
			_refresh_fauna_player_state()
			fauna.animate(clock, night_i, rain, wind, _isle_season_id == "winter", _fauna_player_pos, _fauna_player_running)
		return
	if dirty or ((scene.scene_weather == SNOW) != (_last_rebuilt_weather == SNOW)) or (scene.outdoor_biome != _last_rebuilt_biome):
		_has_atmo_sync_sig = false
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
	var q_pack: int = (1 if scene.is_indoor_scene else 0) \
		^ (int(round(cur_rh * 250.0)) * 31) \
		^ (int(round(saved_r * 500.0)) * 997) \
		^ (int(round(saved_w * 500.0)) * 8191) \
		^ (int(round(saved_c * 500.0)) * 65521) \
		^ (int(round(saved_u * 250.0)) * 262139) \
		^ (int(round(air * 333.0)) * 1048573) \
		^ scene.outdoor_biome.hash() \
		^ (scene.scene_weather.hash() * 7)
	if (not _has_atmo_sync_sig) or q_pack != _last_atmo_sync_sig:
		_has_atmo_sync_sig = true
		_last_atmo_sync_sig = q_pack
		if game.weather_system != null:
			if game.weather_system.air_mat != null:
				game.weather_system.air_mat.set_shader_parameter("intensity", air)
			if game.weather_system.ripple_mat != null:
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
		_refresh_fauna_player_state()
		fauna.animate(clock, night, rain, wind, winter_now, _fauna_player_pos, _fauna_player_running)


func _refresh_fauna_player_state() -> void:
	_fauna_player_pos = Vector3.INF
	_fauna_player_running = false
	if game == null:
		return
	if _cached_kernel == null or not is_instance_valid(_cached_kernel):
		var kv: Variant = game.get("isle_kernel")
		_cached_kernel = kv if (kv is Node) else null
		_cached_actor = null
		_cached_ctrl = null
		_cached_ctrl_has_is_running = false
	if _cached_kernel == null:
		return
	if _cached_actor == null or not is_instance_valid(_cached_actor):
		var pav: Variant = _cached_kernel.get("player_actor")
		_cached_actor = pav if (pav is Node) else null
	if _cached_actor != null:
		var pa_pos: Variant = _cached_actor.current_anchor_pos
		if pa_pos is Vector3:
			_fauna_player_pos = pa_pos as Vector3
	if _cached_ctrl == null or not is_instance_valid(_cached_ctrl):
		var pcv: Variant = _cached_kernel.get("player_controller")
		_cached_ctrl = pcv if (pcv is Node) else null
		_cached_ctrl_has_is_running = _cached_ctrl != null and _cached_ctrl.has_method("is_running")
	if _cached_ctrl != null and _cached_ctrl_has_is_running:
		_fauna_player_running = bool(_cached_ctrl.is_running())


func _resolve_fauna_player_state() -> Dictionary:
	_refresh_fauna_player_state()
	return {"pos": _fauna_player_pos, "running": _fauna_player_running}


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


func _get_biome_bg_hex(b_id: String) -> String:
	return String(BIOME_BG_HEX.get(b_id, "#588243"))


func _sync_continuous_weather_visuals(night_w: float) -> void:
	if game == null or scene == null:
		return
	var is_in: bool = scene.is_indoor_scene
	var h_cur: float = _render_hour()
	var dusk_afternoon: float = smoothstep(15.35, 17.45, h_cur) * (1.0 - smoothstep(18.45, 19.75, h_cur))
	var dawn_morning: float = smoothstep(5.15, 6.25, h_cur) * (1.0 - smoothstep(7.05, 8.55, h_cur))
	var dawn_w: float = clampf(dawn_morning * (1.0 - night_w * 0.80), 0.0, 1.0)
	var eve_w: float = clampf(dusk_afternoon * (1.0 - night_w * 0.88), 0.0, 1.0)
	var dusk_w: float = clampf(maxf(dusk_afternoon, dawn_morning * 0.62) * (1.0 - night_w * 0.88), 0.0, 1.0)
	var b_id: String = scene.outdoor_biome
	var w_id: String = scene.scene_weather

	if game.weather_system != null:
		game.weather_system.apply_time_of_day_tint(night_w, dusk_w)

	if game.world_env != null and game.world_env.environment != null:
		if is_in:
			var in_bg := Color("#1B1513").lerp(Color("#191312"), dusk_w).lerp(Color("#120F12"), night_w)
			game.world_env.environment.background_color = _clamp_sky_floor(in_bg)
		else:
			var day_bg := Color(_get_biome_bg_hex(b_id))
			var rain_bg := day_bg.darkened(0.18).lerp(Color("#4E6878"), 0.32)
			var overcast_bg_w := clampf(maxf(cover * 0.82, rain), 0.0, 1.0)
			var cur_bg := day_bg.lerp(rain_bg, overcast_bg_w)
			var dusk_bg := cur_bg.darkened(0.16).lerp(Color("#5C475E"), 0.34)
			var night_bg := cur_bg.darkened(0.62).lerp(Color("#1C2238"), 0.58)
			cur_bg = cur_bg.lerp(dusk_bg, dusk_w).lerp(night_bg, night_w)
			game.world_env.environment.background_color = _clamp_sky_floor(cur_bg)

	if is_in:
		return

	var is_arid: bool = b_id == "arid_sandstone"
	var overcast_w: float = clampf(maxf(cover * 0.82, rain), 0.0, 1.0)
	var warm_glow_w: float = clampf(maxf(rain, cover * 0.65), 0.0, 1.0)
	var wind_w: float = clampf(maxf(wind / 0.68, rain), 0.0, 1.0)

	if game.sun_light != null and game.world_env != null and game.world_env.environment != null:
		var clear_sun_c := Color("#FFF0DC") if is_arid else Color("#FFF4EA")
		var day_sun_c := clear_sun_c.lerp(Color("#C9DCF0"), overcast_w)
		# Preserve pink morning dawn (#FFD2B3) separately from amber evening dusk (#FFB457).
		game.sun_light.light_color = day_sun_c.lerp(Color("#FFD2B3"), dawn_w).lerp(Color("#FFB457"), eve_w).lerp(Color("#86A4D4"), night_w)
		var base_day_e := 1.08 if is_arid else 1.04
		var day_sun_e := lerpf(base_day_e, 0.74, overcast_w)
		var tw_dip: float = float(game._eval_twilight_energy_dip(h_cur)) if game.has_method("_eval_twilight_energy_dip") else 1.0
		game.sun_light.light_energy = lerpf(lerpf(lerpf(day_sun_e, 0.94, dawn_w), 0.92, eve_w), 0.40, night_w) * tw_dip

		var clear_amb_c := Color("#7D768E") if is_arid else Color("#6C7A91")
		var day_amb_c := clear_amb_c.lerp(Color("#657A92"), overcast_w)
		var dusk_amb_c := Color("#65587E") if is_arid else Color("#5F5980")
		game.world_env.environment.ambient_light_color = day_amb_c.lerp(Color("#7D7896"), dawn_w).lerp(dusk_amb_c, eve_w).lerp(Color("#373B60"), night_w)
		var day_amb_e := lerpf(0.54 if is_arid else 0.50, 0.60, overcast_w)
		game.set_world_ambient_energy(lerpf(lerpf(day_amb_e, 0.52, dusk_w), 0.55, night_w))

	var g_bias := lerpf(lerpf(0.30 * overcast_w, 0.40, dusk_w), 1.02, night_w)
	var g_day_tint := Color(1.0, 1.0, 1.0).lerp(Color(0.85, 0.92, 0.99), overcast_w)
	var g_tint := g_day_tint.lerp(Color(1.03, 0.94, 0.91), dawn_w).lerp(Color(1.03, 0.89, 0.80), eve_w).lerp(Color(0.54, 0.65, 0.88), night_w)
	var sun_up := clampf(1.0 - night_w * 1.18, 0.0, 1.0)
	var sun_break := clampf(1.0 - cover * 0.76 - rain * 0.38, 0.06, 1.0)

	if game.mat_ground_shared != null:
		game.mat_ground_shared.set_shader_parameter("rain_amount", wet)
		game.mat_ground_shared.set_shader_parameter("precip_amount", rain)
		game.mat_ground_shared.set_shader_parameter("sun_glint_strength", sun_up * sun_break)
		game.mat_ground_shared.set_shader_parameter("dusk_mix", dusk_w)
		game.mat_ground_shared.set_shader_parameter("dawn_mix", dawn_w)
		game.mat_ground_shared.set_shader_parameter("time_shade_bias", g_bias)
		game.mat_ground_shared.set_shader_parameter("night_tint", g_tint)

	if game.terrain_grid != null:
		game.terrain_grid.apply_time_of_day(g_bias, g_tint, rain)

	if game.flora_scatter != null:
		var w_mult := 1.0 + wind * 0.50 + rain * 0.18 + (0.20 if w_id == AUTUMN else 0.0)
		game.flora_scatter.set_precipitation(rain)
		game.flora_scatter.apply_time_of_day(g_bias, g_tint, w_mult)

	if game.catalog != null and game.catalog.outline_post_mat != null:
		var beam_s := lerpf(0.25, 0.38, dusk_w) * (1.0 - night_w) * (1.0 - clampf(maxf(cover, rain), 0.0, 1.0))
		game.catalog.outline_post_mat.set_shader_parameter("sunbeam_strength", beam_s)
		game.catalog.outline_post_mat.set_shader_parameter("rain_mix", rain)
		game.catalog.outline_post_mat.set_shader_parameter("dusk_mix", dusk_w)
		game.catalog.outline_post_mat.set_shader_parameter("night_mix", night_w)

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
				mat.set_shader_parameter("wind_sway", not OS.has_feature("android"))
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


func _camera_right_xz() -> Vector2:
	if game != null:
		var cam: Variant = game.get("pixel_cam")
		if cam is Camera3D and is_instance_valid(cam):
			var rx := (cam as Camera3D).global_basis.x
			var v := Vector2(rx.x, rx.z)
			if v.length_squared() > 0.001:
				return v.normalized()
		var yaw_v: Variant = game.get("cam_yaw_deg")
		if yaw_v is float or yaw_v is int:
			var rad := deg_to_rad(float(yaw_v))
			return Vector2(cos(rad), -sin(rad))
	return Vector2.RIGHT


func _compute_anchor_pan(points: PackedVector3Array, max_dist_m: float, max_pan: float) -> float:
	if points.is_empty():
		return 0.0
	var listener := _listener_world_pos()
	var right_xz := _camera_right_xz()
	var max_d2 := max_dist_m * max_dist_m
	var sum_lat := 0.0
	var sum_w := 0.0
	for p in points:
		var dx := p.x - listener.x
		var dz := p.z - listener.z
		var d2 := dx * dx + dz * dz
		if d2 > max_d2:
			continue
		var w := 1.0 / (2.2 + d2)
		var lat := (dx * right_xz.x + dz * right_xz.y) / maxf(3.0, sqrt(d2) + 1.5)
		sum_lat += lat * w
		sum_w += w
	if sum_w <= 0.00001:
		return 0.0
	return clampf((sum_lat / sum_w) * max_pan * 1.45, -max_pan, max_pan)


func _pick_call_spatial_pan(kind: String) -> float:
	var src_pts := perches_anchors
	if kind in ["frogs", "ripples"]:
		if not bank_anchors.is_empty():
			src_pts = bank_anchors
		elif not water.is_empty():
			src_pts = water
		elif not lake_shore.is_empty():
			src_pts = lake_shore
	if src_pts.is_empty():
		return clampf(audio_rng.randf_range(-0.22, 0.22), -0.26, 0.26)
	var listener := _listener_world_pos()
	var right_xz := _camera_right_xz()
	# Pick a random nearby habitat anchor within 28m for organic directional variety
	var nearby: Array[Vector3] = []
	for pt in src_pts:
		if pt.distance_squared_to(listener) <= 784.0:
			nearby.append(pt)
	var chosen: Vector3 = nearby[audio_rng.randi_range(0, nearby.size() - 1)] if not nearby.is_empty() else src_pts[audio_rng.randi_range(0, src_pts.size() - 1)]
	var dx := chosen.x - listener.x
	var dz := chosen.z - listener.z
	var dist := maxf(3.5, sqrt(dx * dx + dz * dz))
	var lat := (dx * right_xz.x + dz * right_xz.y) / dist
	return clampf(lat * 0.26, -0.26, 0.26)


func _proximity_and_pan(points: PackedVector3Array, near_m: float, far_m: float, pan_dist_m: float, max_pan: float, listener: Vector3, right_xz: Vector2) -> Vector2:
	if points.is_empty():
		return Vector2.ZERO
	var min_d2 := 1000000.0
	var max_p2 := pan_dist_m * pan_dist_m
	var sum_lat := 0.0
	var sum_w := 0.0
	for p in points:
		var dx := p.x - listener.x
		var dy := p.y - listener.y
		var dz := p.z - listener.z
		var d2_3d := dx * dx + dy * dy + dz * dz
		if d2_3d < min_d2:
			min_d2 = d2_3d
		var d2_xz := dx * dx + dz * dz
		if d2_xz <= max_p2:
			var w := 1.0 / (2.2 + d2_xz)
			var lat := (dx * right_xz.x + dz * right_xz.y) / maxf(3.0, sqrt(d2_xz) + 1.5)
			sum_lat += lat * w
			sum_w += w
	var prox := 1.0 - smoothstep(near_m, far_m, sqrt(min_d2))
	var pan := clampf((sum_lat / sum_w) * max_pan * 1.45, -max_pan, max_pan) if sum_w > 0.00001 else 0.0
	return Vector2(prox, pan)


func _wind_envelope(dt: float, breeze: float) -> float:
	if breeze <= 0.0:
		gust_wait = 6.0
		gust_duration = 0.0
		return 0.0
	# Positive time counts down the lull, negative time tracks the gust.
	gust_wait -= dt
	if gust_wait > 0.0:
		return 0.0
	if gust_duration == 0.0:
		gust_duration = audio_rng.randf_range(4.0, 8.0)
		gust_strength = audio_rng.randf_range(0.55, 1.0)
	var phase := -gust_wait / gust_duration
	if phase >= 1.0:
		gust_duration = 0.0
		gust_wait = audio_rng.randf_range(9.0, 21.0)
		return 0.0
	return sin(PI * phase) ** 2 * gust_strength * sqrt(breeze)


func _mix(dt: float) -> void:
	timer -= dt
	if timer <= 0.0:
		timer = 0.24
		_poll_live_isle_acoustic_context()
		var listener := _listener_world_pos()
		var right_xz := _camera_right_xz()
		var water_mult := 0.44 if _isle_is_lake else 0.36
		var w_pp := _proximity_and_pan(water, 2.5, 15.0, 18.0, 0.22, listener, right_xz)
		var f_pp := _proximity_and_pan(falls, 2.5, 15.0, 18.0, 0.22, listener, right_xz)
		# Keep water_gain formula strictly compatible with nature_check.gd (-8.0 dB trim invariant)
		water_gain = db_to_linear(WATER_TRIM_DB) * maxf(w_pp.x * water_mult, f_pp.x * 0.67)
		waterfall_gain = db_to_linear(-9.5) * _proximity_range(falls, 2.5, 18.0) * 0.62 if _isle_climate_active else 0.0
		if _isle_is_lake:
			coast_gain = 0.0
			var l_pp := _proximity_and_pan(lake_shore, 3.0, 24.0, 28.0, 0.24, listener, right_xz)
			lake_gain = db_to_linear(-7.5) * l_pp.x
			coast_pan = l_pp.y
		else:
			var c_pp := _proximity_and_pan(coast, 3.5, 28.0, 28.0, 0.24, listener, right_xz)
			coast_gain = db_to_linear(-6.5) * c_pp.x
			lake_gain = 0.0
			coast_pan = c_pp.y

		water_pan = f_pp.y if (not falls.is_empty() and f_pp.x > w_pp.x) else w_pp.y
		UITheme.set_ambience_spatial_pans(water_pan, coast_pan)
		if _isle_climate_active:
			_apply_acoustic_profile_if_dirty(
				_isle_is_indoor,
				_indoor_open_window_ratio,
				_indoor_is_tent,
				_weather_now() == SNOW,
				_study_modal_open,
				false
			)

	var is_in := _is_indoor_now()
	var w_now := _weather_now()
	var outdoors := 0.0 if is_in else 1.0
	var is_snow_out: bool = (not is_in) and w_now == SNOW

	# Nintendo Cutaway Window Trickle: opening indoor window curtains lets a soft, hushed
	# veil of outdoor rain, breeze, or distant shoreline drift gently into the study!
	var win_bleed: float = (_indoor_open_window_ratio * 0.18) if (_isle_climate_active and is_in and not _indoor_is_tent) else 0.0
	var tent_bleed: float = 0.24 if (_isle_climate_active and is_in and _indoor_is_tent) else 0.0
	var shelter_bleed: float = maxf(win_bleed, tent_bleed)

	# Clear weather still moves the foliage visually (wind = 0.14).
	# Both audio layers need a silent interval, including between snow gusts.
	var breeze := smoothstep(0.15, 0.40, wind)
	if is_in and shelter_bleed > 0.0:
		breeze = 0.6 if outdoor_rain_held or w_now == AUTUMN else 0.0
	var gust := _wind_envelope(dt, breeze)
	var exposure := outdoors + shelter_bleed
	var wind_level := gust * exposure * (1.0 - 0.40 * _night())
	if is_snow_out:
		wind_level *= 0.55
	var canopy_target := wind_level * 0.055
	_gain("canopy", canopy_target, dt, is_in and win_bleed <= 0.001)

	var brook_target: float = water_gain * (outdoors + win_bleed * 0.85)
	_gain("brook", brook_target, dt, is_in and win_bleed <= 0.001)
	_gain_player(waterfall_player, waterfall_gain * (outdoors + win_bleed * 0.75), dt, is_in and win_bleed <= 0.001)

	var out_rain_amt: float = rain if not is_in else (roof if outdoor_rain_held else 0.0)
	var eff_rain := 0.0
	if not is_in and rain >= 0.01:
		eff_rain = rain * 0.175
	elif is_in and win_bleed > 0.001 and out_rain_amt >= 0.01:
		eff_rain = out_rain_amt * 0.095 * _indoor_open_window_ratio
	var eff_roof := 0.0 if (not is_in or roof < 0.01) else roof * (0.23 if _indoor_is_tent else 0.19)
	_gain("rain", eff_rain, dt, eff_rain <= 0.0005)
	_gain("roof", eff_roof, dt, roof < 0.01 or not is_in)

	# Warm cozy cabin room tone indoors + silky 41s outdoor pink-brown velvet breeze cushion
	var room_target: float = (0.040 + roof * 0.016 + (0.008 if _indoor_lit_hearth else 0.0)) if is_in else 0.0
	_gain_player(room_player, room_target, dt, false)

	var pink_target := wind_level * 0.025
	_gain_player(pink_bed_player, pink_target, dt, is_in and shelter_bleed <= 0.001)

	# Ocean Island 47s polyrhythmic surf wash vs Lake District 34s alpine cedar-dock water lapping
	var surf_breath := 0.36 + 0.07 * sin(clock * 0.31) + wind * 0.15
	var ocean_target: float = coast_gain * surf_breath * (outdoors + win_bleed * 0.80)
	_gain_player(ocean_player, ocean_target, dt, is_in and win_bleed <= 0.001)

	var lake_breath := 0.34 + 0.06 * sin(clock * 0.43 + 0.8) + wind * 0.10
	var lake_target: float = lake_gain * lake_breath * (outdoors + win_bleed * 0.80)
	_gain_player(lake_lap_player, lake_target, dt, is_in and win_bleed <= 0.001)

	# Cozy continuous fireplace / stove / outdoor campfire ember convection warmth on Ambience bus
	hearth_gain = 0.0
	if is_in and _indoor_lit_hearth:
		hearth_gain = 0.054
	elif not is_in and _outdoor_campfire_prox > 0.001:
		hearth_gain = 0.048 * _outdoor_campfire_prox * (1.0 - rain * 0.45)
	_gain_player(hearth_player, hearth_gain, dt, hearth_gain <= 0.0005)

	# Distant air-absorbed 33s summer afternoon woodland shimmer (whisper-gentle 09:30–17:30)
	var cicada_h := _render_hour()
	var cicada_w := smoothstep(9.5, 11.2, cicada_h) * (1.0 - smoothstep(15.8, 17.6, cicada_h))
	var cicada_target: float = (0.015 * cicada_w * (1.0 - rain)) if ((not is_in) and current_season == "summer" and w_now != SNOW and rain < 0.25) else 0.0
	_gain_player(cicada_player, cicada_target, dt, is_in or rain >= 0.25)

	_mix_calls(dt)


func _reset_call() -> void:
	_call_fading_out = false
	call_player.stop()
	call_kind = ""
	call_wait = audio_rng.randf_range(6.5, 13.0)


func _mix_calls(dt: float) -> void:
	# One foreground voice leaves generous peaceful gaps between phrases.
	var w_now := _weather_now()
	var is_in := _is_indoor_now()
	var allow_window_calls := _isle_climate_active and is_in and _indoor_open_window_ratio >= 0.25 and roof < 0.45
	if muted or ((not temperate()) and not allow_window_calls) or w_now == "soft_snow" or rain >= 0.5:
		if not call_kind.is_empty() or call_player.playing:
			_reset_call()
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
	var water_presence := maxf(water_gain, lake_gain * 0.85)
	var bank := smoothstep(0.025, 0.14, water_presence)
	var post_rain_fresh := _isle_climate_active and wet > 0.30 and rain < 0.15

	if (call_kind == "songbirds" and night) or (call_kind in ["crickets", "owl"] and not night) \
			or (call_kind == "frogs" and not night and not post_rain_fresh) \
			or (call_kind in ["frogs", "ripples"] and bank == 0.0):
		if playback and call_player.playing:
			_call_fading_out = true
			return
		_reset_call()

	call_wait -= dt
	if call_wait > 0.0 or call_player.playing:
		return

	var cur_h: float = _render_hour()
	var primary := "crickets" if night else "songbirds"
	var choices: Array[String] = [primary, primary, primary, "leaves"]
	if w_now == AUTUMN or current_season == "autumn":
		choices.append("leaves")
	if bank > 0.0:
		choices.append("ripples")
		if night or post_rain_fresh:
			choices.append("frogs")
	var deep_night := _isle_climate_active and night and (cur_h >= 21.0 or cur_h < 4.5) and rain < 0.15 and not perches_anchors.is_empty()
	if deep_night and call_kind != "owl" and (playback or call_bank.has("owl")):
		choices.append("owl")

	var kind: String = choices[audio_rng.randi_range(0, choices.size() - 1)]
	if kind == call_kind and kind != primary:
		kind = primary
	call_kind = kind

	call_player.stream = _next_phrase(kind)
	if kind == "owl":
		call_player.pitch_scale = audio_rng.randf_range(0.94, 1.04)
	else:
		var lo_p := 0.88 if (kind == "leaves" and current_season == "autumn") else 0.93
		var hi_p := 0.99 if (kind == "leaves" and current_season == "autumn") else 1.05
		call_player.pitch_scale = audio_rng.randf_range(lo_p, hi_p)

	var base_g: float = float(CALL_GAINS[kind])
	var gain: float = base_g * audio_rng.randf_range(0.64, 0.94) * (1.0 - rain)
	if kind in ["frogs", "ripples"]:
		gain *= bank
	if allow_window_calls:
		gain *= 0.24 * _indoor_open_window_ratio
	call_pan = 0.0 if allow_window_calls else _pick_call_spatial_pan(kind)
	UITheme.set_ambience_spatial_pans(water_pan, coast_pan, call_pan)

	call_player.volume_db = linear_to_db(maxf(gain, 0.00001))
	if playback:
		call_player.play()

	var dawn: bool = cur_h >= 5.8 and cur_h < 9.0
	if allow_window_calls:
		call_wait = audio_rng.randf_range(16.0, 26.0)
	elif dawn or post_rain_fresh:
		call_wait = audio_rng.randf_range(9.5, 16.0)
	elif night:
		call_wait = audio_rng.randf_range(12.0, 19.5) if _isle_climate_active else audio_rng.randf_range(11.0, 17.6)
	else:
		call_wait = audio_rng.randf_range(11.0, 17.6)


func _listener_world_pos() -> Vector3:
	## Tracks the off-screen companion's free-roaming camera focus (`camera_rig.locked_target_pos`)
	## in Isle mode so panning across rivers, waterfalls, ocean beaches, lake docks, or campfires
	## updates spatial white noise live! Falls back to player_actor when camera_rig is absent.
	if _isle_climate_active and game != null:
		var ik: Variant = game.get("isle_kernel")
		if ik != null and is_instance_valid(ik):
			var cr: Variant = ik.get("camera_rig")
			if cr != null and is_instance_valid(cr) and not bool(cr.get("indoor_mode")):
				var ltp: Variant = cr.get("locked_target_pos")
				if ltp is Vector3 and (ltp as Vector3).is_finite():
					return ltp as Vector3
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
		if track.playing and not track.stream_paused:
			track.stream_paused = true
		return
	var current: float = 0.0 if track.volume_db <= -99.0 else db_to_linear(track.volume_db)
	if target <= 0.0001 and current < 0.0008:
		track.volume_db = -100.0
		if track.playing and not track.stream_paused:
			track.stream_paused = true
		return
	if target > 0.0001:
		if track.stream == null:
			_ensure_player_stream_loaded(track)
		if track.stream_paused:
			track.stream_paused = false
		elif playback and track.stream != null and not track.playing and track.is_inside_tree():
			track.play(audio_rng.randf_range(0.0, maxf(0.1, track.stream.get_length() - 0.2)))
	if absf(current - target) < 0.0003:
		return
	var speed: float = 16.0 if (muted or fast_fade) else 2.2
	var value: float = lerpf(current, target, 1.0 - exp(-dt * speed))
	if target <= 0.0001 and value < 0.0006:
		track.volume_db = -100.0
		if track.playing and not track.stream_paused:
			track.stream_paused = true
		return
	track.volume_db = linear_to_db(maxf(0.00001, value))


func _load_call_clip(kind: String, index: int) -> AudioStreamOggVorbis:
	var bank: Dictionary = call_bank.get_or_add(kind, {})
	if bank.has(index):
		return bank[index]
	var suffix := "" if index == 0 else "_" + str(index + 1)
	var path := "res://assets/ambience/%s%s.ogg" % [kind, suffix]
	var clip := load(path) as AudioStreamOggVorbis
	if clip == null:
		push_error("无法加载环境鸣声 %s" % path)
		return null
	clip.loop = false
	bank[index] = clip
	return clip


func _ensure_call_bank(kind: String) -> Array:
	var clips: Array[AudioStreamOggVorbis] = []
	for index in range(CALL_COUNTS[kind]):
		clips.append(_load_call_clip(kind, index))
	return clips


func _next_phrase(kind: String) -> AudioStreamOggVorbis:
	# 按编号抽取，只加载本次鸣叫。每轮用完所有片段，并避免跨轮连播同一段。
	var bag: Array = call_bags.get(kind, [])
	if bag.is_empty():
		bag = range(CALL_COUNTS[kind])
		call_bags[kind] = bag
	var index := audio_rng.randi_range(0, bag.size() - 1)
	if bag[index] == last_calls.get(kind) and bag.size() > 1:
		index = (index + 1) % bag.size()
	var clip_index: int = bag.pop_at(index)
	last_calls[kind] = clip_index
	return _load_call_clip(kind, clip_index)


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
			var b_z_axis := Vector2(-b_axis.y, b_axis.x)
			var w_center: Vector2 = center_xz + b_axis * float(w_lay["cx"]) + b_z_axis * float(w_lay["cz"])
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
	coast.clear()
	lake_shore.clear()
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
	perches_anchors = perches
	bank_anchors = bank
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
	var tg_snap: Variant = game.get("terrain_grid") if game != null else null
	if tg_snap != null and tg_snap.get("mat_water") != null:
		var raw_lanes: Variant = (tg_snap.get("mat_water") as ShaderMaterial).get_shader_parameter("lane_count")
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
		"waterfall_gain": snappedf(waterfall_gain, 0.001),
		"coast_gain": snappedf(coast_gain, 0.001),
		"lake_gain": snappedf(lake_gain, 0.001),
		"hearth_gain": snappedf(hearth_gain, 0.001),
		"open_window_ratio": snappedf(_indoor_open_window_ratio, 0.001),
		"door_open_ratio": snappedf(_indoor_door_open_ratio, 0.001),
		"occlusion_wall_layers": _occlusion_wall_layers,
		"occlusion_cliff_layers": _occlusion_cliff_layers,
		"zone_occlusion": _last_zone_occlusion.duplicate(true),
		"water_pan": snappedf(water_pan, 0.001),
		"coast_pan": snappedf(coast_pan, 0.001),
		"background_companion_mode": UITheme.is_background_companion_mode(),
		"water_cells": water.size(),
		"coast_cells": coast.size(),
		"lake_shore_cells": lake_shore.size(),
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
