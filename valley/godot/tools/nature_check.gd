extends SceneTree
## Live Nature Acoustics & Weather Loop Verification (ValleyNature standalone host, zero Legacy V2 deps).

const ValleyNatureScript = preload("res://scripts/valley_nature.gd")

var failed := 0
var total := 0


class NatureSceneStub extends Node3D:
	var outdoor_biome: String = "meadow_summer"
	var transient_weather_base: String = ""
	var scene_weather: String = "clear_pollen"
	var is_indoor_scene: bool = false
	var room_spec: Dictionary = {}
	var last_time_preset: int = 0
	var current_scene_path: String = ""
	var outdoor_buildings: Array[Dictionary] = []
	var spawned_records: Array[Dictionary] = []
	var night_point_lights: Array[Dictionary] = []
	var always_point_lights: Array[Dictionary] = []
	var day_window_lights: Array[OmniLight3D] = []
	var resident_actors: Array = []

	func _enforce_light_visibility_and_cluster_budget() -> void:
		pass


class NatureTestHost extends Node3D:
	var catalog: ValleyCatalog = null
	var scene_loader: NatureSceneStub = null
	var weather_system: ValleyWeatherSystem = null
	var nature: Node3D = null
	var world_env: WorldEnvironment = null
	var sun_light: DirectionalLight3D = null
	var workbench = null
	var terrain_grid = null
	var flora_scatter = null
	var mat_ground_shared: ShaderMaterial = null
	var upscaler_mat: ShaderMaterial = null
	var isle_mode_active: bool = false
	var solar_hour: float = 10.5
	var cam_target_pos: Vector3 = Vector3.ZERO
	var cam_pitch_deg: float = -28.5
	var cam_yaw_deg: float = 0.0

	func setup_host() -> void:
		catalog = ValleyCatalog.new()
		catalog.load_all()
		sun_light = DirectionalLight3D.new()
		add_child(sun_light)
		scene_loader = NatureSceneStub.new()
		add_child(scene_loader)
		weather_system = ValleyWeatherSystem.new()
		weather_system.setup()
		add_child(weather_system)
		nature = ValleyNatureScript.new()
		add_child(nature)
		nature.setup(self)

	func set_solar_hour(h: float) -> void:
		solar_hour = fposmod(h, 24.0)

	func get_effective_render_hour() -> float:
		return solar_hour

	func _sync_weather_and_lighting() -> void:
		if weather_system != null and scene_loader != null:
			weather_system.configure_weather(scene_loader.scene_weather, scene_loader.is_indoor_scene, scene_loader.outdoor_biome)
		if catalog != null and scene_loader != null:
			catalog.apply_continuous_lighting_state(0.0, 0.0, scene_loader.is_indoor_scene, scene_loader.scene_weather, scene_loader.outdoor_biome)


func _initialize() -> void:
	call_deferred("run")


func check(ok: bool, what: String) -> void:
	total += 1
	if not ok:
		failed += 1
		push_error(what)


func check_brook(stream: AudioStream) -> void:
	var decoder := stream.instantiate_playback()
	decoder.start()
	var energy := 0.0
	var changes := 0.0
	var previous := Vector2.ZERO
	var frames := 0
	for i in 96:
		var pcm := decoder.mix_audio(1.0, 4096)
		for frame in pcm:
			energy += frame.length_squared()
			changes += (frame - previous).length_squared()
			previous = frame
		frames += pcm.size()
	decoder.stop()
	var rms := sqrt(energy / maxf(1.0, 2.0 * frames))
	check(stream.get_length() >= 30.0 and rms > 0.035 and rms < 0.075, "quiet audible brook")
	var brightness := sqrt(changes / maxf(energy, 1e-8)) * AudioServer.get_mix_rate() / 44100.0
	check(brightness < 0.18, "soft brook treble")


func check_calls(game: NatureTestHost) -> void:
	var n = game.nature
	var hour: float = game.solar_hour
	var camera: Vector3 = game.cam_target_pos
	var playback: bool = n.playback
	n.playback = false
	n.audio_rng.seed = 425
	n._reset_call()
	n.call_bags.clear()
	for kind in ValleyNatureScript.CALL_COUNTS:
		var previous: AudioStream = null
		for cycle in 2:
			var seen := {}
			for i in ValleyNatureScript.CALL_COUNTS[kind]:
				var clip: AudioStreamOggVorbis = n._next_phrase(kind)
				check(not clip.loop and clip != previous and not seen.has(clip), "distinct one-shot " + kind)
				seen[clip] = true
				previous = clip
	for habitat in ["dawn", "night", "inland"]:
		game.set_solar_hour(7.0 if habitat == "dawn" else 21.5)
		game.cam_target_pos = camera + Vector3(100, 0, 100) if habitat == "inland" else n.falls[0]
		var heard := {}
		var gaps := {}
		for i in 60:
			n._mix(18.0)
			heard[n.call_kind] = true
			gaps[roundi(n.call_wait)] = true
		check(gaps.size() >= 4 and gaps.keys().min() >= 5, "irregular spaced calls " + habitat)
		check(heard.has("songbirds") == (habitat == "dawn") and heard.has("crickets") == (habitat != "dawn"), "day/night " + habitat)
		check(heard.has("frogs") == (habitat == "night") and heard.has("ripples") == (habitat != "inland"), "shore " + habitat)
		check(heard.has("leaves") and not n.call_player.playing, "headless " + habitat)
	n.apply_rpc_mode({"ambience_muted": true})
	n._mix(18.0)
	check(n.call_kind.is_empty() and n.players.canopy.volume_db < -72.0, "RPC mutes calls and loops")
	n.apply_rpc_mode({"ambience_muted": false})
	game.cam_target_pos = camera
	game.set_solar_hour(hour)
	n.playback = playback
	n._mix(18.0)
	check(not n.call_kind.is_empty(), "unmute resumes calls")


func run() -> void:
	var game := NatureTestHost.new()
	root.add_child(game)
	game.setup_host()
	var n = game.nature
	var sc = game.scene_loader
	sc.is_indoor_scene = false
	sc.outdoor_biome = "meadow_summer"
	sc.scene_weather = "clear_pollen"
	n.on_scene()
	n.water = PackedVector3Array([Vector3(0.0, 0.0, 0.0)])
	n.falls = PackedVector3Array([Vector3(2.0, 0.0, 0.0)])
	await process_frame

	for key in n.players:
		check(n.players[key].stream.loop and n.players[key].playing == n.playback, "loop " + key)
	check_brook(n.players.brook.stream)
	check_calls(game)

	n.shortcut(KEY_F7)
	n._mix(2.0)
	check(n.players.brook.volume_db < -72.0 and n.call_kind.is_empty() and not n.call_player.playing, "mute")
	n.shortcut(KEY_F7)
	n._mix(2.0)
	check(n.players.brook.volume_db > -50.0, "water in range")
	var old_peak := maxf(n._proximity(n.water) * 0.36, n._proximity(n.falls) * 0.67)
	check(is_equal_approx(linear_to_db(n.water_gain / old_peak), -8.0), "water-only trim")

	# Indoor sheltered roof rain vs outdoor wind/foliage restoration
	n.rain = 1.0
	sc.is_indoor_scene = true
	game._sync_weather_and_lighting()
	n.on_scene()
	var leaves: ShaderMaterial = game.catalog.get_surface_material("foliage", "", {})
	n._mix(3.0)
	check(n.wind == 0.0 and n.players.canopy.volume_db < -80.0, "indoor wind silent")
	check(not leaves.get_shader_parameter("wind_sway") and leaves.get_shader_parameter("wind_amp") == 0.0, "indoor plants still")
	check(n.players.roof.volume_db > -30.0, "sheltered roof rain retained")
	check(n.call_kind.is_empty(), "no wildlife indoors")

	n.set_outdoor_rain_active(false)
	n.advance(20.0)
	check(n.roof == 0.0, "roof rain fades cleanly after outdoor weather clears")

	sc.is_indoor_scene = false
	sc.scene_weather = "clear_pollen"
	game._sync_weather_and_lighting()
	n.on_scene()
	n._mix(3.0)
	check(leaves.get_shader_parameter("wind_sway") and leaves.get_shader_parameter("wind_amp") > 0.0, "foliage wind restored outside")

	print("NATURE ", total, " checks, ", failed, " failures")
	game.queue_free()
	await process_frame
	quit(1 if failed else 0)
