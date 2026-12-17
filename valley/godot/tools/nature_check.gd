extends SceneTree
var failed := 0
var total := 0
func _initialize(): call_deferred("run")
func check(ok: bool, what: String):
	total += 1
	if not ok:
		failed += 1
		push_error(what)

func check_brook(stream: AudioStream) -> void:
	# Inspect the imported audio. A gain assertion alone misses a louder bake.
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
	# Adjacent-sample differences emphasize high frequencies. Normalize for mixer rate.
	var brightness := sqrt(changes / maxf(energy, 1e-8)) * AudioServer.get_mix_rate() / 44100.0
	check(brightness < 0.18, "soft brook treble")

func check_calls(game) -> void:
	var n = game.nature
	var hour: float = game.solar_hour
	var camera: Vector3 = game.cam_target_pos
	var playback: bool = n.playback
	n.playback = false
	n.audio_rng.seed = 425
	n._reset_call()
	n.call_bags.clear()
	for kind in n.call_bank:
		var previous: AudioStream = null
		for cycle in 2:
			var seen := {}
			for i in n.call_bank[kind].size():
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

func run():
	var game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	game.autonomy_director.set_enabled(false)
	var n = game.nature
	var sc = game.scene_loader
	var grid = game.terrain_grid
	await process_frame
	check(n.automatic and n.water.size()>0 and n.falls.size()>0,"valley water")
	check(n.fauna.petals.size()>0 and n.fauna.crowns.size()>0,"habitats")
	for key in n.players:
		check(n.players[key].stream.loop and n.players[key].playing == n.playback,"loop " + key)
	check_brook(n.players.brook.stream)
	check_calls(game)
	n.shortcut(KEY_F7)
	n._mix(2.0)
	check(n.players.brook.volume_db < -72.0 and n.call_kind.is_empty() and not n.call_player.playing,"mute")
	n.shortcut(KEY_F7)
	n._mix(2.0)
	check(n.players.brook.volume_db > -50.0,"water in range")
	var old_peak := maxf(n._proximity(n.water) * 0.36, n._proximity(n.falls) * 0.67)
	check(is_equal_approx(linear_to_db(n.water_gain / old_peak), -8.0), "water-only trim")
	var camera_before: Vector3 = game.cam_target_pos
	game.cam_target_pos = n.falls[0]
	n._mix(6.0)
	check(absf(n.players.brook.volume_db - (linear_to_db(0.67) - 8.0)) < 0.01, "waterfall player gain")
	game.cam_target_pos = camera_before + Vector3(100, 0, 100)
	n._mix(6.0)
	check(n.players.brook.volume_db < -72.0, "water fades out in distance")
	game.cam_target_pos = camera_before
	n._mix(6.0)
	var before: int = n.fauna.petals.size()
	var flower = sc.spawn_block_from_entry({"id":"env_wildflower_patch","pos":[2.5,0.0,3.0],"rot_y":0.0})
	await process_frame
	check(n.fauna.petals.size()==before+1,"place flower in editor")
	sc.remove_block_node(flower)
	await process_frame
	check(n.fauna.petals.size()==before,"remove flower")
	var light_count: int = sc.night_point_lights.size()
	var porch = sc.spawn_block_from_entry({"id":"porch_awning_2m","pos":[-5.5,0.0,8.0],"rot_y":0.0})
	check(sc.night_point_lights.size()==light_count+1,"porch lighting")
	sc.remove_block_node(porch)
	check(sc.night_point_lights.size()==light_count,"unregister porch light")
	await process_frame
	var original: Dictionary = sc.serialize_scene_dict()
	n.shortcut(KEY_F6)
	n.advance(42.0*0.13)
	check(n.cover>0.5 and n.wind>0.1 and n.rain==0.0,"cloud front")
	n.advance(42.0*0.12)
	check(n.rain==1.0 and sc.scene_weather=="summer_rain","rain onset")
	n._mix(18.0)
	check(n.call_kind.is_empty(), "no calls during downpour")
	check(sc.serialize_scene_dict()==original,"shower must not modify a saved scene")
	game.workbench.set_workbench_open(true)
	n.advance(35.0)
	check(n.rain==1.0,"hold weather in editor")
	game.workbench.set_workbench_open(false)
	n.advance(42.0*0.20)
	check(n.rain==0.0 and n.wet>0.5 and sc.scene_weather=="clear_pollen","drying")
	n.advance(42.0*0.22)
	check(n.wet==0.0 and not n.preview,"dry and return")
	game.set_solar_hour(21.5)
	n.advance(0.0)
	check(n.fauna.sparks.any(func(p):return p.visible) and not n.fauna.birds[0][0].visible,"night insects")
	game.rpc_daemon._execute_method({},"scene.set_environment",{"weather":"summer_rain"})
	n.advance(400.0)
	check(not n.automatic and n.rain==1.0,"manual RPC hold")
	game.load_standalone_scene(1)
	check(not n.fauna.visible and n.roof==1.0 and n.water.is_empty(),"roof")
	var leaves: ShaderMaterial = game.catalog.get_surface_material("foliage", "", {})
	n._mix(3.0)
	check(n.wind == 0.0 and n.players.canopy.volume_db < -80.0, "indoor wind silent")
	check(not leaves.get_shader_parameter("wind_sway") and leaves.get_shader_parameter("wind_amp") == 0.0, "indoor plants still")
	check(not game.weather_system.air_mm_inst.visible and game.weather_system.air_mm_inst.multimesh.instance_count == 0, "no indoor motes")
	check(n.players.roof.volume_db > -30.0, "sheltered roof rain retained")
	check(n.call_kind.is_empty(), "no wildlife indoors")
	n.advance(55.0)
	check(n.roof > 0.5, "roof rain persists while outdoor rain is held")
	n.set_outdoor_rain_active(false)
	n.advance(20.0)
	check(n.roof == 0.0, "roof rain fades cleanly after outdoor weather clears")
	game.load_standalone_scene(4)
	n._mix(3.0)
	check(leaves.get_shader_parameter("wind_sway") and leaves.get_shader_parameter("wind_amp") > 0.0, "foliage wind restored outside")
	check(game.weather_system.air_mm_inst.visible and n.players.canopy.volume_db > -40.0, "outdoor particles and wind restored")
	check(n.roof==0.0 and n.water.is_empty() and grid.mat_water.get_shader_parameter("lane_count")==0,"street")
	game.load_standalone_scene(5)
	n.advance(0.60*360.0)
	n.advance(0.20*360.0)
	check(sc.scene_weather=="falling_leaves","autumn return")
	game._cycle_outdoor_weather()
	check(not n.automatic,"manual key hold")
	game.load_standalone_scene(10)
	check(not n.automatic and not n.fauna.visible,"arid")
	n._mix(18.0)
	check(n.call_kind.is_empty(), "no woodland calls in arid landscape")
	for i in 11:
		game.load_standalone_scene(i)
		n.advance(0.0)
		var active: bool = i in [0,4,5,6,7,9]
		check(n.fauna.visible==active,"scene reset "+str(i+1))
		if active:
			var count: int = grid.mat_water.get_shader_parameter("lane_count")
			var paths: PackedVector4Array = grid.mat_water.get_shader_parameter("fish_lanes")
			for k in count:
				var a: Vector2i = grid.world_to_cell(paths[k].x,paths[k].y)
				var b: Vector2i = grid.world_to_cell(paths[k].z,paths[k].w)
				check(grid.is_water(a.x,a.y) and grid.is_water(b.x,b.y) and grid.get_level(a.x,a.y)==grid.get_level(b.x,b.y) and a.distance_to(b)==1.0,"lane "+str(k))
	print("NATURE ",total," checks, ",failed," failures")
	game.queue_free()
	await process_frame
	quit(1 if failed else 0)
