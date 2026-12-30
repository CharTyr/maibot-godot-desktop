extends SceneTree
## End-to-End Psychoacoustic, Spatial & Cutaway Verification for Mai Valley's Nintendo Ambient Soundscape:
## 1. Mastering bus graph (EQ6 3.2kHz Fletcher-Munson dip, LPF glide, Reverb, Compressor, spatial sub-panners)
## 2. Decoded PCM audit across all 11 prime-length Vorbis white-noise beds & re-voiced wildlife calls
## 3. Free-roaming companion camera spatial listening & gentle stereo panning (Ocean surf vs Waterfall vs Inland)
## 4. Lake District (`湖区卷`) alpine cedar-dock water lapping vs Ocean Island (`海岛卷`) polyrhythmic surf
## 5. Cutaway indoor sanctuary: open-curtain outdoor rain/breeze trickle vs closed-curtain cocoon + lit hearth purr
## 6. Post-rain petrichor frog chorus & late-night distant woodland owl
## 7. Focus-out "Put-Aside White Noise" background companion ducking & 3D off-screen foley silence.

const IsleKernelScript = preload("res://scripts/isle/core/isle_kernel.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleIslandGenScript = preload("res://scripts/isle/world/isle_island_gen.gd")
const ValleyNatureScript = preload("res://scripts/valley_nature.gd")
const ValleyPocketUiThemeScript = preload("res://scripts/valley_pocket_ui_theme.gd")
const ValleyToyboxSfxScript = preload("res://scripts/valley_toybox_sfx.gd")

const EXPECTED_FSTEP_BANKS := {
	"grass": {"takes": 16, "pcm_bytes": 324576, "take_bytes": 20286, "sha256": "cad527b9d59c7ca2a70fbbdb82ea405a6ebceaf1e72f73af50ba8ce020411029"},
	"dirt": {"takes": 16, "pcm_bytes": 282240, "take_bytes": 17640, "sha256": "f58f2002241da582a58e33de6112a8430e15ffe2f354418a701f9b8ffc5b4bfb"},
	"sand": {"takes": 16, "pcm_bytes": 366912, "take_bytes": 22932, "sha256": "f0b5553b387b2c20f04ad5243c6e1e5bf600983b07dd8e81f2983d9da8386eb1"},
	"wet_sand": {"takes": 16, "pcm_bytes": 352800, "take_bytes": 22050, "sha256": "ec2dca318476999c1ba79cdbfe5f39dfee6b5e52388c5c28d18b22ceff9a0aae"},
	"stone": {"takes": 16, "pcm_bytes": 268128, "take_bytes": 16758, "sha256": "c3efe926566086926e56b64860631b7c294a2ed5a74d9d0f436c9a0b6d77e4ff"},
	"brick": {"takes": 16, "pcm_bytes": 268128, "take_bytes": 16758, "sha256": "d90897319ab0f70e16962738f566aa618c7ac005f3f09579fb12074c2ad8303f"},
	"wood": {"takes": 16, "pcm_bytes": 239904, "take_bytes": 14994, "sha256": "53eb4a3cb31392c6fdcdb9b9e1d469fa79d8e495abd2277e8ab8ae1b483cd27a"},
	"dock_wood": {"takes": 16, "pcm_bytes": 282240, "take_bytes": 17640, "sha256": "c35a113cad7e76b6a57cb97f99a3866f93bd846b2f63e8b4a7db9e7d017ca915"},
	"rug": {"takes": 16, "pcm_bytes": 268128, "take_bytes": 16758, "sha256": "cb829cddd6421843a3e3e7bd8e564be58df53e59b78a812b608cdecf12c5fa65"},
	"mat": {"takes": 16, "pcm_bytes": 282240, "take_bytes": 17640, "sha256": "730947808975dd1b67bce01ac37482c97b9f995ea52b38a7fb974cfabbe78894"},
	"tile": {"takes": 16, "pcm_bytes": 268128, "take_bytes": 16758, "sha256": "be6a0fd9038d8833b6f1fb1557c4b5e21dfe65fef6ee4817f8b98e131d27fd9e"},
	"snow": {"takes": 16, "pcm_bytes": 366912, "take_bytes": 22932, "sha256": "7063d4e1bacafb4f1a9f7b77b696f1d82715d070678161d15442a089daffea2b"},
	"swim": {"takes": 16, "pcm_bytes": 578592, "take_bytes": 36162, "sha256": "a16084fab2cfa7213078d83bfe611c8c84950ae5648ca010bc4c89513187a45c"},
	"water_film": {"takes": 8, "pcm_bytes": 112896, "take_bytes": 14112, "sha256": "d3699b963ff966d37431535f9a51cf2ad2bfd75b84d8b7ee22edd906bf5b717a"},
	"foliage": {"takes": 8, "pcm_bytes": 119952, "take_bytes": 14994, "sha256": "2c229c1f93db9c84212b87da1046439e959a5648be8d1ef1e3544b9e2a542ac9"},
}

var _pass: int = 0
var _fail: int = 0
var _tmp_root: String = ""


class SoundscapeTestHost extends Control:
	var catalog: ValleyCatalog = null
	var scene_loader: ValleySceneLoader = null
	var weather_system: ValleyWeatherSystem = null
	var nature: Node3D = null
	var sub_viewport: SubViewport = null
	var pixel_cam: Camera3D = null
	var sun_light: DirectionalLight3D = null
	var world_env: WorldEnvironment = null
	var isle_kernel: Node = null
	var isle_mode_active: bool = true
	var cam_pitch_deg: float = -28.5
	var cam_yaw_deg: float = 0.0
	var cam_base_yaw_deg: float = 0.0
	var cam_desired_target_pos: Vector3 = Vector3.ZERO
	var cam_target_pos: Vector3 = Vector3.ZERO
	var solar_hour: float = 11.0
	var last_visual_render_hour: float = 11.0
	var perf_tier: String = "quality"

	func setup_host() -> void:
		size = Vector2(1320.0, 828.0)
		catalog = ValleyCatalog.new()
		catalog.load_all()
		sub_viewport = SubViewport.new()
		sub_viewport.size = Vector2i(330, 207)
		sub_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
		add_child(sub_viewport)
		pixel_cam = Camera3D.new()
		pixel_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
		pixel_cam.size = 16.0
		pixel_cam.position = Vector3(0.0, 14.0, 24.0)
		pixel_cam.rotation_degrees = Vector3(cam_pitch_deg, cam_yaw_deg, 0.0)
		pixel_cam.current = true
		sub_viewport.add_child(pixel_cam)
		sun_light = DirectionalLight3D.new()
		sub_viewport.add_child(sun_light)
		world_env = WorldEnvironment.new()
		sub_viewport.add_child(world_env)
		scene_loader = ValleySceneLoader.new()
		scene_loader.setup(catalog)
		sub_viewport.add_child(scene_loader)
		weather_system = ValleyWeatherSystem.new()
		weather_system.setup()
		sub_viewport.add_child(weather_system)
		nature = ValleyNatureScript.new()
		sub_viewport.add_child(nature)
		nature.setup(self)

	func set_solar_hour(h: float) -> void:
		solar_hour = h
		last_visual_render_hour = h

	func apply_visual_render_hour(h: float) -> void:
		last_visual_render_hour = h

	func get_effective_render_hour() -> float:
		return last_visual_render_hour


func _assert(cond: bool, label: String) -> void:
	if cond:
		_pass += 1
		print("[PASS] ", label)
	else:
		_fail += 1
		push_error("[FAIL] " + label)


func _rm_rf(dir_path: String) -> void:
	if dir_path.is_empty() or not DirAccess.dir_exists_absolute(dir_path):
		return
	var da := DirAccess.open(dir_path)
	if da != null:
		da.list_dir_begin()
		var entry := da.get_next()
		while not entry.is_empty():
			if entry != "." and entry != "..":
				var full := dir_path.path_join(entry)
				if da.current_is_dir():
					_rm_rf(full)
				else:
					DirAccess.remove_absolute(full)
			entry = da.get_next()
		da.list_dir_end()
	DirAccess.remove_absolute(dir_path)


func _check_interactions() -> void:
	var seen := {}
	for is_ui in [false, true]:
		var bank := ValleyPocketUiThemeScript.UI_SOUNDS if is_ui else ValleyToyboxSfxScript.INTERACTION_SOUNDS
		for kind in bank:
			var wav := ValleyPocketUiThemeScript._build_sfx_wav(kind) if is_ui else ValleyToyboxSfxScript._build_toybox_wav(kind)
			var valid := wav != null and wav.format == AudioStreamWAV.FORMAT_16_BITS and not wav.stereo \
				and wav.mix_rate == 44100 and wav.loop_mode == AudioStreamWAV.LOOP_DISABLED
			if valid:
				var pcm := wav.data
				var peak := 0
				for offset in range(0, pcm.size(), 2):
					peak = maxi(peak, absi(pcm.decode_s16(offset)))
				var fingerprint := hash(pcm)
				valid = peak > 500 and peak < 30000 and not seen.has(fingerprint) \
					and absi(pcm.decode_s16(0)) < 40 and absi(pcm.decode_s16(pcm.size() - 2)) < 40
				seen[fingerprint] = true
			_assert(valid, "%s has distinct audible PCM, headroom and quiet edges" % kind)
	for kind in ["bait_scatter", "rod_cast", "water_plop", "fish_notice", "fish_nibble", "fish_bite", "fish_escape", "reel_splash"]:
		_assert(ValleyToyboxSfxScript.INTERACTION_SOUNDS.has(kind), "Fishing cue present: " + kind)
	for kind in ["cursor", "pocket_open", "hover"]:
		_assert(ValleyPocketUiThemeScript.UI_SOUNDS.has(kind), "UI cue present: " + kind)


func _sha256_hex(data: PackedByteArray) -> String:
	var hc := HashingContext.new()
	hc.start(HashingContext.HASH_SHA256)
	hc.update(data)
	return hc.finish().hex_encode()


func _check_fstep_bitexact_and_latency() -> void:
	# 1. Bit-exact SHA-256 verification across all 15 .fstep banks (13 surfaces + 2 overlays)
	var all_sha_ok := true
	var verified_count := 0
	for bank_name in EXPECTED_FSTEP_BANKS:
		var spec: Dictionary = EXPECTED_FSTEP_BANKS[bank_name]
		var is_overlay: bool = bank_name == "water_film" or bank_name == "foliage"
		var path: String = ValleyToyboxSfxScript.get_overlay_path(bank_name) if is_overlay else ValleyToyboxSfxScript.get_footstep_bank_path(bank_name)
		var hdr: Dictionary = ValleyToyboxSfxScript.get_fstep_header(path)
		var pcm: PackedByteArray = ValleyToyboxSfxScript.get_overlay_pcm(bank_name) if is_overlay else ValleyToyboxSfxScript.get_footstep_bank_pcm(bank_name)
		var got_sha := _sha256_hex(pcm)
		var ok := not hdr.is_empty() \
			and int(hdr.get("sample_rate", 0)) == ValleyToyboxSfxScript.SAMPLE_RATE \
			and int(hdr.get("take_count", 0)) == int(spec["takes"]) \
			and int(hdr.get("take_pcm_bytes", 0)) == int(spec["take_bytes"]) \
			and pcm.size() == int(spec["pcm_bytes"]) \
			and got_sha == String(spec["sha256"])
		if not ok:
			all_sha_ok = false
			push_error("FSTEP bit-exact mismatch on %s (size=%d/%d sha=%s/%s)" % [
				bank_name, pcm.size(), int(spec["pcm_bytes"]), got_sha, String(spec["sha256"])
			])
		else:
			verified_count += 1
	_assert(
		all_sha_ok and verified_count == 15,
		"8.2b All 15 .fstep banks decode bit-exact via Godot Zstd (SHA-256 15/15 match)"
	)

	# 2. Cold first-step vs hot cached latency gate (single-threaded Web mode, zero WorkerThreadPool)
	ValleyToyboxSfxScript.force_web_single_thread_for_test = true
	ValleyToyboxSfxScript.clear_footstep_cache()
	var probe_surfaces: Array[String] = ["grass", "dirt", "wood", "brick", "snow", "swim"]
	var max_cold_ms := 0.0
	var max_hot_ms := 0.0
	var cold_parts: Array[String] = []
	var hot_parts: Array[String] = []
	for ps in probe_surfaces:
		var t_cold_0 := Time.get_ticks_usec()
		var wav_cold: AudioStreamWAV = ValleyToyboxSfxScript._get_or_build_base_footstep_wav(ps, 0)
		var cold_ms := float(Time.get_ticks_usec() - t_cold_0) / 1000.0
		var t_hot_0 := Time.get_ticks_usec()
		var wav_hot: AudioStreamWAV = ValleyToyboxSfxScript._get_or_build_base_footstep_wav(ps, 0)
		var hot_ms := float(Time.get_ticks_usec() - t_hot_0) / 1000.0
		max_cold_ms = maxf(max_cold_ms, cold_ms)
		max_hot_ms = maxf(max_hot_ms, hot_ms)
		cold_parts.append("%s=%.3fms" % [ps, cold_ms])
		hot_parts.append("%s=%.4fms" % [ps, hot_ms])
		_assert(
			wav_cold != null and wav_hot == wav_cold and not wav_cold.data.is_empty(),
			"8.2c Lazy take decode & cache hit valid for '%s' (cold=%.3fms hot=%.4fms)" % [ps, cold_ms, hot_ms]
		)
	var t_ov_0 := Time.get_ticks_usec()
	var wav_wet: AudioStreamWAV = ValleyToyboxSfxScript._get_or_build_overlay_wav("wet", ValleyToyboxSfxScript.WATER_FILM, 0)
	var ov_cold_ms := float(Time.get_ticks_usec() - t_ov_0) / 1000.0
	max_cold_ms = maxf(max_cold_ms, ov_cold_ms)
	print("[FSTEP_LATENCY] cold: %s, water_film=%.3fms | hot: %s" % [
		", ".join(cold_parts), ov_cold_ms, ", ".join(hot_parts)
	])
	_assert(
		wav_wet != null and max_cold_ms < 3.0 and max_hot_ms < 0.1 and ValleyToyboxSfxScript._prewarm_tasks.is_empty(),
		"8.2d Cold first-step latency < 3.0ms (max=%.3fms), hot cache < 0.1ms (max=%.4fms), Web zero WorkerThreadPool" % [
			max_cold_ms, max_hot_ms
		]
	)
	ValleyToyboxSfxScript.force_web_single_thread_for_test = false


func _check_step_bank(surface: String) -> void:
	var bank: AudioStreamWAV = ValleyToyboxSfxScript.get_footstep_bank_stream(surface)
	var valid := bank != null and bank.format == AudioStreamWAV.FORMAT_16_BITS and not bank.stereo \
		and bank.mix_rate == ValleyToyboxSfxScript.SAMPLE_RATE and bank.data.size() % 32 == 0
	var takes := {}
	var min_tail := 1.0
	for i in 16:
		var gait := "walk" if i < 8 else ("run" if i < 12 else "sneak")
		ValleyToyboxSfxScript.play_footstep_at(
			surface, Vector3.INF, null, i % 2 == 1, 0.48 if i < 8 else 1.0, i >= 12, false, false, false, true)
		var event := ValleyToyboxSfxScript.get_last_footstep_event()
		var wav: AudioStreamWAV = ValleyToyboxSfxScript._wav_cache[event.cache_key]
		var pcm := wav.data
		var take: int = event.take
		valid = valid and event.gait == gait and take % 2 == i % 2
		match gait:
			"walk": valid = valid and take >= 0 and take < 8
			"run": valid = valid and take >= 8 and take < 12
			"sneak": valid = valid and take >= 12 and take < 16
		takes[hash(pcm)] = true
		var total := 0.0
		var tail := 0.0
		var peak := 0
		var contact_end := roundi(wav.mix_rate * 0.040)
		for frame in range(pcm.size() >> 1):
			var sample := pcm.decode_s16(frame * 2)
			peak = maxi(peak, absi(sample))
			total += sample * sample
			if frame >= contact_end:
				tail += sample * sample
		var rms := sqrt(total / maxf(1.0, pcm.size() * 0.5)) / 32768.0
		valid = valid and rms > 0.03 and rms < 0.10 and peak < 26000
		valid = valid and absi(pcm.decode_s16(0)) <= 1 and absi(pcm.decode_s16(pcm.size() - 2)) <= 1
		if i < 8:
			min_tail = minf(min_tail, tail / maxf(total, 1.0))
	_assert(valid and takes.size() == 16,
		"%s: 8 walk, 4 run, 4 sneak, distinct PCM, clean edges and headroom" % surface)
	if surface in ["wood", "dock_wood"]:
		_assert(min_tail >= 0.08, "%s: minimum walking energy after 40 ms = %.1f%%" % [surface, min_tail * 100.0])


func _check_step_layers() -> void:
	var valid := true
	for layer_kind in ["water_film", "foliage"]:
		var layer: AudioStreamWAV = ValleyToyboxSfxScript.get_overlay_stream(layer_kind)
		valid = valid and layer != null and layer.format == AudioStreamWAV.FORMAT_16_BITS and not layer.stereo \
			and layer.mix_rate == ValleyToyboxSfxScript.SAMPLE_RATE and layer.data.size() % 16 == 0
	var mixes := {}
	for flags in 4:
		for i in 8:
			ValleyToyboxSfxScript.play_footstep_at(
				"grass", Vector3.INF, null, i % 2 == 1, 0.45, false, flags & 1 != 0, flags & 2 != 0, false, true)
			var event := ValleyToyboxSfxScript.get_last_footstep_event()
			var wav: AudioStreamWAV = ValleyToyboxSfxScript._wav_cache[event.cache_key]
			mixes[hash(wav.data)] = true
	_assert(valid and mixes.size() == 32, "Grass has distinct dry, wet, foliage and combined recordings")


func _decode_stream_metrics(stream: AudioStream, max_blocks: int = 80) -> Dictionary:
	if stream == null:
		return {"ok": false}
	var pb := stream.instantiate_playback()
	pb.start()
	var energy := 0.0
	var changes := 0.0
	var peak := 0.0
	var prev := Vector2.ZERO
	var frames := 0
	for _i in range(max_blocks):
		var pcm := pb.mix_audio(1.0, 4096)
		if pcm.is_empty():
			break
		for f in pcm:
			energy += f.length_squared()
			changes += (f - prev).length_squared()
			peak = maxf(peak, maxf(absf(f.x), absf(f.y)))
			prev = f
		frames += pcm.size()
	pb.stop()
	var rms := sqrt(energy / maxf(1.0, 2.0 * float(frames)))
	var crest_db := linear_to_db((peak + 1e-9) / (rms + 1e-9))
	var brightness := sqrt(changes / maxf(energy, 1e-8)) * AudioServer.get_mix_rate() / 44100.0
	return {
		"ok": frames > 0,
		"frames": frames,
		"rms": rms,
		"peak": peak,
		"crest_db": crest_db,
		"brightness": brightness,
		"length": stream.get_length(),
	}


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var base_tmp := OS.get_environment("TMPDIR")
	if base_tmp.is_empty():
		base_tmp = "/tmp"
	_tmp_root = base_tmp.trim_suffix("/").path_join("maivalley_ambience_check_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	DirAccess.make_dir_recursive_absolute(_tmp_root)

	var host := SoundscapeTestHost.new()
	root.add_child(host)
	host.setup_host()
	var nat = host.nature
	var owl: AudioStreamOggVorbis = nat._next_phrase("owl")
	_assert(owl != null and not owl.loop and nat.call_bank["owl"].size() == 1,
		"First nocturnal call loads just the chosen owl phrase")
	var silent_beds := 0
	for bed: AudioStreamPlayer in nat._lazy_stream_specs:
		if bed.stream == null:
			silent_beds += 1
	_assert(silent_beds == 7, "Owl calls leave all 7 unrelated ambience beds unloaded")
	_assert(nat.call_player.bus == "AmbienceCall" and nat.call_player.playback_type == AudioServer.PLAYBACK_TYPE_STREAM,
		"Wildlife calls stream through the spatial ambience bus")
	nat.ensure_extra_streams_loaded()

	# 1. Mastering Bus Graph & Fletcher-Munson Comfort Curve
	ValleyPocketUiThemeScript.ensure_audio_buses()
	var amb_idx := AudioServer.get_bus_index("Ambience")
	var sfx_idx := AudioServer.get_bus_index("SFX")
	var water_idx := AudioServer.get_bus_index("AmbienceWater")
	var coast_idx := AudioServer.get_bus_index("AmbienceCoast")
	var call_idx := AudioServer.get_bus_index("AmbienceCall")
	_assert(amb_idx >= 0 and sfx_idx >= 0, "1.1 Ambience & SFX master buses registered")
	_assert(water_idx >= 0 and coast_idx >= 0 and call_idx >= 0, "1.2 Spatial sub-buses AmbienceWater/Coast/Call registered")
	_assert(
		AudioServer.get_bus_send(water_idx) == "Ambience"
		and AudioServer.get_bus_send(coast_idx) == "Ambience"
		and AudioServer.get_bus_send(call_idx) == "Ambience",
		"1.3 All spatial sub-buses route cleanly through master Ambience bus"
	)
	_assert(
		ValleyPocketUiThemeScript._ambience_eq_fx != null
		and ValleyPocketUiThemeScript._ambience_eq_fx.get_band_gain_db(4) <= -2.0
		and ValleyPocketUiThemeScript._ambience_eq_fx.get_band_gain_db(0) <= -4.0,
		"1.4 Ambience EQ6 enforces 3.2kHz Fletcher-Munson comfort dip & 32Hz sub-rumble cut"
	)
	_assert(
		ValleyPocketUiThemeScript._ambience_comp_fx != null
		and ValleyPocketUiThemeScript._sfx_comp_fx != null,
		"1.5 Velvet glue compressors active on both Ambience & SFX buses"
	)

	# 2. Psychoacoustic Audit of All 11 Prime-Length Vorbis White-Noise Beds & Wildlife Calls
	var bed_expectations := {
		"canopy": [42.0, 0.18, nat.players["canopy"].stream],
		"brook": [36.0, 0.18, nat.players["brook"].stream],
		"rain": [30.0, 0.18, nat.players["rain"].stream],
		"roof": [28.0, 0.14, nat.players["roof"].stream],
		"room_tone": [22.0, 0.10, nat.room_player.stream],
		"breeze_velvet": [40.0, 0.14, nat.pink_bed_player.stream],
		"ocean_surf": [46.0, 0.16, nat.ocean_player.stream],
		"lake_lap": [33.0, 0.15, nat.lake_lap_player.stream],
		"waterfall_mist": [18.5, 0.18, nat.waterfall_player.stream],
		"hearth_ember": [25.0, 0.12, nat.hearth_player.stream],
		"cicadas_distant": [32.0, 0.32, nat.cicada_player.stream],
	}
	var streamed_beds := 0
	for bed: AudioStreamPlayer in nat._lazy_stream_specs:
		if bed.playback_type == AudioServer.PLAYBACK_TYPE_STREAM:
			streamed_beds += 1
	_assert(streamed_beds == bed_expectations.size(), "All 11 ambience beds stream without a full first-play decode on Web")
	for b_name in bed_expectations.keys():
		var spec: Array = bed_expectations[b_name]
		var min_dur := float(spec[0])
		var max_bright := float(spec[1])
		var st := spec[2] as AudioStreamOggVorbis
		var m := _decode_stream_metrics(st, 64)
		_assert(
			st != null and st.loop and float(m.get("length", 0.0)) >= min_dur,
			"2.1 Bed '%s' loops seamlessly with prime/coprime length >= %.1fs (got %.2fs)" % [b_name, min_dur, float(m.get("length", 0.0))]
		)
		_assert(
			bool(m.get("ok", false))
			and float(m.get("rms", 0.0)) > 0.025
			and float(m.get("rms", 0.0)) < 0.130
			and float(m.get("crest_db", 99.0)) < 15.5
			and float(m.get("brightness", 99.0)) < max_bright,
			"2.2 Bed '%s' meets velvet white-noise comfort envelope (rms=%.3f crest=%.1fdB bright=%.3f)" % [
				b_name, float(m.get("rms", 0.0)), float(m.get("crest_db", 0.0)), float(m.get("brightness", 0.0))
			]
		)

	var c2_st := load("res://assets/ambience/crickets_2.ogg") as AudioStreamOggVorbis
	var c2_m := _decode_stream_metrics(c2_st, 24)
	_assert(
		c2_st != null and not c2_st.loop and float(c2_m.get("brightness", 99.0)) < 0.42,
		"2.3 Bell-cricket 'crickets_2' re-voiced out of 3.6kHz alarm zone (bright=%.3f < 0.42)" % float(c2_m.get("brightness", 99.0))
	)
	_assert(nat.call_bank["owl"].size() == 3 and nat.call_bank["owl"].values().has(owl), "2.4 Distant nocturnal owl bank loaded with 3 non-looping phrases")

	_check_interactions()
	for kind in ValleyNatureScript.CALL_COUNTS:
		var clips: Array = nat._ensure_call_bank(kind)
		var valid_bank: bool = clips.size() == ValleyNatureScript.CALL_COUNTS[kind]
		for clip in clips:
			valid_bank = valid_bank and not clip.loop and clip.get_length() > 0.3
		_assert(valid_bank, "Complete non-looping ambience bank: " + kind)

	# 3. Boot IsleKernel on Ocean Island & Verify Free-Roaming Camera Spatial Listening
	var kernel := IsleKernelScript.new()
	host.add_child(kernel)
	host.isle_kernel = kernel
	var boot_res: Dictionary = kernel.boot(
		host,
		PackedStringArray(["--isle", "--isle-slot=amb_chk", "--isle-layout=island", "--isle-seed=20260518", "--isle-skip-onboarding", "--isle-sim-utc=1779075000", "--no-resident-gateway"]),
		_tmp_root
	)
	_assert(bool(boot_res.get("ok", false)), "3.1 IsleKernel booted on Ocean Island")
	await process_frame
	await process_frame

	# Live 3D Starter Tent vs Upgraded Timber Cottage + Real ValleyCurtains toggle check
	var ent_tent: Dictionary = kernel.enter_player_home("main")
	_assert(bool(ent_tent.get("ok", false)) and kernel.interior_stage.is_camp_tent(), "6.4 Starter camp tent detected cleanly for canvas acoustic profile")
	nat.timer = 0.0
	nat._mix(2.5)
	_assert(is_equal_approx(ValleyPocketUiThemeScript._ambience_target_cutoff_hz, 2750.0), "6.5 Starter camp tent selects warm 2750 Hz canvas acoustic cutoff")
	kernel.exit_interior()

	var upg_res: Dictionary = kernel.session.commit_op("player", "upgrade_cottage_audio_test", func() -> Dictionary:
		kernel.wallet.add_miles(10000)
		var bells_need := maxi(0, 120000 - (kernel.wallet.pocket_bells + kernel.wallet.abd_bells))
		if bells_need > 0:
			kernel.wallet.credit_bells(bells_need, false)
		if not kernel.onboarding.relocation_paid:
			var pr: Dictionary = kernel.home.pay_relocation_fee(kernel.onboarding, kernel.wallet, true, kernel.nook_miles)
			if not bool(pr.get("ok", false)):
				return pr
		if kernel.home.stage < 1:
			return kernel.home.request_house_upgrade(kernel.onboarding, true, kernel.tile_map)
		return {"ok": true}
	)
	_assert(bool(upg_res.get("ok", false)) and kernel.home.stage >= 1, "6.6 Upgraded player home to timber cottage stage >= 1")
	var ent_home: Dictionary = kernel.enter_player_home("main")
	_assert(bool(ent_home.get("ok", false)) and kernel.interior_stage.is_active and kernel.interior_stage._window_records.size() > 0, "6.7 Entered live 3D timber cottage with mounted windows")
	var init_ratio = kernel.interior_stage.get_open_window_ratio()
	for wi in range(kernel.interior_stage._window_records.size()):
		if not kernel.interior_stage._is_window_closed(wi):
			var before := kernel.session.world_revision
			kernel._on_toggle_window_curtain(wi)
			_assert(kernel.session.world_revision == before + 1 and kernel.home.is_window_curtain_closed("main", wi), "Each curtain closes in exactly one transaction")
	nat.timer = 0.0
	nat._mix(3.5)
	_assert(
		init_ratio > 0.0 and is_equal_approx(kernel.interior_stage.get_open_window_ratio(), 0.0) and is_equal_approx(float(nat.get_status_snapshot().get("open_window_ratio", 1.0)), 0.0),
		"6.8 Closing all 3D room curtains syncs live open_window_ratio 1.0 -> 0.0 into ValleyNature"
	)
	kernel.exit_interior()

	# Ensure Ocean Island topology for coastal surf test
	if kernel.tile_map.is_lake():
		IsleIslandGenScript.generate_island(kernel.tile_map, 20260518, 0, "north", "MaiValley", false)
	_assert(not kernel.tile_map.is_lake(), "3.2 Active map is Ocean Island (!is_lake)")

	# Keep Clover far inland at island center while panning free-roaming camera to the South Beach!
	var center_pos := kernel.tile_map.cell_center_world(56, 48)
	kernel.player_actor.current_anchor_pos = center_pos
	kernel.player_actor.global_position = center_pos

	# Find an actual southern beach shoreline cell
	var south_coast_cell := Vector2i(56, 86)
	for cz in range(IsleTileMapScript.HEIGHT - 2, 55, -1):
		if kernel.tile_map.get_ground(56, cz) != IsleTileMapScript.Ground.SEA and kernel.tile_map.get_ground(56, mini(IsleTileMapScript.HEIGHT - 1, cz + 1)) == IsleTileMapScript.Ground.SEA:
			south_coast_cell = Vector2i(56, cz)
			break
	var beach_world := kernel.tile_map.cell_center_world(south_coast_cell.x, south_coast_cell.y)
	kernel.camera_rig.indoor_mode = false
	kernel.camera_rig.locked_target_pos = beach_world
	kernel._refresh_fauna_and_water_anchors(IsleTileMapScript.cell_to_acre(south_coast_cell.x, south_coast_cell.y))
	nat.apply_isle_climate("clear_pollen", "summer", false, 14.0)
	nat.timer = 0.0
	nat._mix(4.0)
	_assert(nat.coast.size() > 8, "3.3 True shoreline detector populates southern beach surf anchors (count=%d)" % nat.coast.size())
	_assert(
		nat.coast_gain > 0.05 and nat.ocean_player.volume_db > -42.0 and nat.lake_lap_player.volume_db < -85.0,
		"3.4 Free-roaming camera at South Beach hears Ocean Surf (%.1f dB) even while Clover stands inland" % nat.ocean_player.volume_db
	)
	_assert(
		nat.cicada_player.volume_db > -55.0 and nat.cicada_player.volume_db < -30.0,
		"3.5 Summer afternoon distant cicada shimmer sits gently at whisper-level (%.1f dB)" % nat.cicada_player.volume_db
	)

	# Verify stereo soft-panning when camera sits west vs east of a waterfall/water anchor
	nat.falls = PackedVector3Array([beach_world + Vector3(7.0, 0.0, 0.0)])
	nat.timer = 0.0
	nat._mix(3.0)
	var pan_right: float = nat.water_pan
	nat.falls = PackedVector3Array([beach_world + Vector3(-7.0, 0.0, 0.0)])
	nat.timer = 0.0
	nat._mix(3.0)
	var pan_left: float = nat.water_pan
	_assert(
		pan_right > 0.03 and pan_left < -0.03 and absf(pan_right) <= 0.23 and absf(pan_left) <= 0.23,
		"3.6 Spatial water panner tracks left/right horizon softly without hard-ear fatigue (L=%.3f R=%.3f)" % [pan_left, pan_right]
	)
	_assert(nat.waterfall_player.volume_db > -46.0, "3.7 Clifftop waterfall mist cushion active near waterfall (%.1f dB)" % nat.waterfall_player.volume_db)

	# 4. Lake District (`湖区卷`) Signature Shore Lapping
	IsleIslandGenScript.generate_island(kernel.tile_map, 20260518, 0, "north", "MaiValley", true)
	_assert(kernel.tile_map.is_lake(), "4.1 Switched terrain topology to Lake District (is_lake)")
	var lake_edge_cell := Vector2i(56, 80)
	var found_lake_edge := false
	for cz_l in range(10, IsleTileMapScript.HEIGHT - 4):
		for cx_l in range(10, IsleTileMapScript.WIDTH - 4):
			if kernel.tile_map.get_ground(cx_l, cz_l) != IsleTileMapScript.Ground.SEA:
				if kernel.tile_map.get_ground(cx_l, cz_l + 1) == IsleTileMapScript.Ground.SEA or kernel.tile_map.get_ground(cx_l + 1, cz_l) == IsleTileMapScript.Ground.SEA:
					lake_edge_cell = Vector2i(cx_l, cz_l)
					found_lake_edge = true
					break
		if found_lake_edge:
			break
	var lake_pos := kernel.tile_map.cell_center_world(lake_edge_cell.x, lake_edge_cell.y)
	kernel.camera_rig.locked_target_pos = lake_pos
	kernel._refresh_fauna_and_water_anchors(IsleTileMapScript.cell_to_acre(lake_edge_cell.x, lake_edge_cell.y))
	nat.timer = 0.0
	nat._mix(4.5)
	_assert(
		nat.lake_shore.size() > 4 and nat.lake_lap_player.volume_db > -46.0 and nat.ocean_player.volume_db < -85.0,
		"4.2 Lake District plays tranquil alpine lake lapping (%.1f dB) with zero ocean surf" % nat.lake_lap_player.volume_db
	)

	# 5. Post-Rain Petrichor Frog Chorus & Deep-Night Woodland Owl
	var prev_pb: bool = nat.playback
	nat.playback = false
	nat.apply_isle_climate("clear_pollen", "summer", false, 15.0)
	nat.wet = 0.68
	nat.rain = 0.0
	nat._reset_call()
	var post_rain_heard := {}
	for _i in range(45):
		nat._mix(17.0)
		post_rain_heard[nat.call_kind] = true
	_assert(post_rain_heard.has("frogs"), "5.1 Post-rain wet banks unlock daytime petrichor frog chorus")

	nat.apply_isle_climate("clear_pollen", "autumn", false, 23.2)
	nat.wet = 0.0
	nat._reset_call()
	var night_heard := {}
	for _i in range(80):
		nat._mix(20.0)
		night_heard[nat.call_kind] = true
	_assert(
		night_heard.has("crickets") and night_heard.has("owl"),
		"5.2 Deep clear night weaves warm bell-crickets and rare distant woodland owl hoots"
	)
	nat.apply_isle_climate("clear_pollen", "summer", false, 12.0)
	nat._mix(4.0)
	var calm := true
	for tick in 120:
		nat._mix(0.25)
		calm = calm and nat.pink_bed_player.volume_db < -85.0 and nat.players["canopy"].volume_db < -85.0
	_assert(calm, "Clear weather leaves both wind tracks silent")
	nat.apply_isle_climate("soft_snow", "winter", false, 23.0)
	var snow_peak := -100.0
	var quiet_after := 0
	for tick in 80:
		nat._mix(0.25)
		snow_peak = maxf(snow_peak, nat.pink_bed_player.volume_db)
		if snow_peak > -65.0 and nat.pink_bed_player.volume_db < -85.0 and nat.players["canopy"].volume_db < -85.0:
			quiet_after += 1
	_assert(snow_peak > -65.0 and snow_peak < -45.0 and quiet_after >= 12, "Snow night has a soft gust followed by quiet")
	nat.playback = prev_pb

	# 6. Nintendo Cutaway Indoor Sanctuary: Open vs Closed Window Curtains & Lit Hearth Purr
	nat.apply_isle_climate("summer_rain", "summer", false, 16.0)
	nat._mix(2.0)
	nat.sync_isle_indoor_acoustics(1.0, false, false, false)
	nat.apply_isle_climate("summer_rain", "summer", true, 16.0)
	nat.roof = 1.0
	nat._mix(4.0)
	ValleyPocketUiThemeScript.tick_audio_bus_smoothing(3.0)
	var open_win_rain_db: float = nat.players["rain"].volume_db
	var open_win_lpf: float = ValleyPocketUiThemeScript._ambience_lpf_fx.cutoff_hz
	_assert(
		nat.players["roof"].volume_db > -28.0
		and nat.room_player.volume_db > -38.0
		and open_win_rain_db > -48.0
		and open_win_lpf > 3100.0,
		"6.1 Rainy room with OPEN curtains blends wooden roof patter + gentle window rain veil (rain=%.1f dB, LPF=%.0f Hz)" % [open_win_rain_db, open_win_lpf]
	)

	# Close curtains + light the fireplace!
	nat.sync_isle_indoor_acoustics(0.0, true, false, false)
	nat._mix(4.0)
	ValleyPocketUiThemeScript.tick_audio_bus_smoothing(3.0)
	var closed_win_rain_db: float = nat.players["rain"].volume_db
	var closed_win_lpf: float = ValleyPocketUiThemeScript._ambience_lpf_fx.cutoff_hz
	_assert(
		closed_win_rain_db < -85.0
		and nat.players["canopy"].volume_db < -85.0
		and closed_win_lpf < 2350.0
		and nat.players["roof"].volume_db > -28.0,
		"6.2 Closing curtains seals out window rain/wind (%.1f dB) & lowers cabin LPF to %.0f Hz while roof patter stays cozy" % [closed_win_rain_db, closed_win_lpf]
	)
	_assert(
		nat.hearth_player.volume_db > -34.0,
		"6.3 Lighting indoor hearth blends continuous warm ember convection purr (%.1f dB)" % nat.hearth_player.volume_db
	)



	# 7. "Put-Aside White Noise" Background Companion Mode & 3D Off-Screen Foley Attenuation
	ValleyPocketUiThemeScript.apply_bus_volume_levels("medium", "medium")
	ValleyPocketUiThemeScript.set_background_companion_mode(false, true)
	var amb_db_fg := AudioServer.get_bus_volume_db(amb_idx)
	var sfx_db_fg := AudioServer.get_bus_volume_db(sfx_idx)
	var sfx_hz_fg := ValleyPocketUiThemeScript._sfx_lpf_fx.cutoff_hz

	ValleyPocketUiThemeScript.set_background_companion_mode(true, false)
	for _i in range(30):
		ValleyPocketUiThemeScript.tick_audio_bus_smoothing(0.1)
	var amb_db_bg := AudioServer.get_bus_volume_db(amb_idx)
	var sfx_db_bg := AudioServer.get_bus_volume_db(sfx_idx)
	var sfx_hz_bg := ValleyPocketUiThemeScript._sfx_lpf_fx.cutoff_hz
	_assert(
		is_equal_approx(amb_db_fg, amb_db_bg)
		and (sfx_db_fg - sfx_db_bg) > 7.0
		and sfx_hz_bg < 2650.0 and sfx_hz_fg > 5000.0,
		"7.1 Unfocused background mode keeps Ambience 100%% intact while softening SFX by %.1f dB @ %.0f Hz" % [sfx_db_fg - sfx_db_bg, sfx_hz_bg]
	)
	ValleyPocketUiThemeScript.set_background_companion_mode(false, true)

	kernel.camera_rig.indoor_mode = false
	kernel.camera_rig.locked_target_pos = Vector3(10.0, 0.0, 10.0)
	var att_near := ValleyToyboxSfxScript.compute_spatial_atten_db(Vector3(12.0, 0.0, 10.0), host)
	var att_mid := ValleyToyboxSfxScript.compute_spatial_atten_db(Vector3(23.0, 0.0, 10.0), host)
	var att_far := ValleyToyboxSfxScript.compute_spatial_atten_db(Vector3(45.0, 0.0, 10.0), host)
	_assert(
		is_equal_approx(att_near, 0.0) and att_mid < -5.0 and att_mid > -20.0 and att_far <= -900.0,
		"7.2 Off-screen resident foley & footsteps attenuate smoothly with distance and silence >22m (near=%.1f mid=%.1f far=%.1f)" % [att_near, att_mid, att_far]
	)

	# 8. Nintendo Surface-Aware Footstep Synthesis, Material Transitions & Zero-Drop Stride Cadence
	var step_l_idx := AudioServer.get_bus_index("SFXStepL")
	var step_r_idx := AudioServer.get_bus_index("SFXStepR")
	_assert(
		step_l_idx >= 0 and step_r_idx >= 0
		and AudioServer.get_bus_send(step_l_idx) == "SFX"
		and AudioServer.get_bus_send(step_r_idx) == "SFX",
		"8.1 Stereo footstep sub-buses SFXStepL/SFXStepR route through SFX bus"
	)

	var surf_metrics: Dictionary = {}
	var all_surfs_ok := true
	for s_name in ValleyToyboxSfxScript.FOOTSTEP_BANKS:
		var wav_s: AudioStreamWAV = ValleyToyboxSfxScript._build_footstep_wav(s_name, 0, false, false)
		var m_s := _decode_stream_metrics(wav_s, 4)
		surf_metrics[s_name] = m_s
		if not bool(m_s["ok"]) or float(m_s["peak"]) < 0.32 or float(m_s["rms"]) < 0.030 or float(m_s["brightness"]) > 0.25:
			all_surfs_ok = false
			printerr("Footstep surface envelope out of range: ", s_name, " -> ", m_s)
	_assert(all_surfs_ok and surf_metrics.size() == 13, "8.2 All 13 footstep surfaces meet amplitude and brightness limits (bright <= 0.25)")
	# The wooden board resonance has more low-frequency energy than the rug brush.
	_assert(
		float(surf_metrics["wood"]["brightness"]) < float(surf_metrics["rug"]["brightness"])
		and float(surf_metrics["rug"]["brightness"]) < float(surf_metrics["brick"]["brightness"]),
		"8.3 Material timbres separate cleanly (wood bright=%.3f < rug=%.3f < brick=%.3f)" % [
			float(surf_metrics["wood"]["brightness"]),
			float(surf_metrics["rug"]["brightness"]),
			float(surf_metrics["brick"]["brightness"]),
		]
	)

	_check_fstep_bitexact_and_latency()

	for surface in ValleyToyboxSfxScript.FOOTSTEP_BANKS:
		_check_step_bank(surface)
	_check_step_layers()
	_assert(
		ValleyToyboxSfxScript.get_footstep_cache_count() <= ValleyToyboxSfxScript.FOOTSTEP_CACHE_MAX_TAKES,
		"8.2e Bounded footstep PCM cache respects max take cap (%d <= %d)" % [
			ValleyToyboxSfxScript.get_footstep_cache_count(),
			ValleyToyboxSfxScript.FOOTSTEP_CACHE_MAX_TAKES,
		]
	)

	# Restore Ocean Island topology (Section 4 switched tile_map to Lake District) & summer clear day
	if kernel.interior_stage.is_active:
		kernel.exit_interior()
	IsleIslandGenScript.generate_island(kernel.tile_map, 20260518, 0, "north", "MaiValley", false)
	kernel.clock.fixed_offset_sec = 0
	kernel.clock.sim_now_utc_override = int(Time.get_unix_time_from_datetime_dict({"year": 2026, "month": 7, "day": 15, "hour": 10, "minute": 0, "second": 0}))
	host.scene_loader.scene_weather = "clear_pollen"
	host.weather_system.configure_weather("clear_pollen", false, "meadow_summer")
	for _d_clr in range(30):
		if not kernel.is_currently_raining():
			break
		kernel.clock.sim_now_utc_override += 86400

	var pa := kernel.player_actor
	var tm := kernel.tile_map
	var grass_c := Vector2i(56, 48)
	var dry_beach_c := Vector2i(-1, -1)
	var wet_beach_c := Vector2i(-1, -1)
	var plaza_c := tm.get_plaza_origin() + Vector2i(2, 2)
	var dock_c := Vector2i(-1, -1)
	for cz in range(4, tm.HEIGHT - 2):
		for cx in range(4, tm.WIDTH - 4):
			var g := tm.get_ground(cx, cz)
			if g == 3 and tm.get_path(cx, cz) == 0 and tm.get_ground_placement_at(cx, cz).is_empty() and not tm.is_bridge_cell(cx, cz) and tm.get_ramp_at(cx, cz).is_empty():
				grass_c = Vector2i(cx, cz)
			elif g == 8 and dock_c.x < 0:
				dock_c = Vector2i(cx, cz)
			elif g == 1:
				var adj_sea := false
				for d4 in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					if tm.in_bounds(cx + d4.x, cz + d4.y) and (tm.get_ground(cx + d4.x, cz + d4.y) in [0, 4, 5]):
						adj_sea = true
				if adj_sea and wet_beach_c.x < 0:
					wet_beach_c = Vector2i(cx, cz)
				elif not adj_sea and dry_beach_c.x < 0:
					dry_beach_c = Vector2i(cx, cz)

	var grass_w := tm.cell_center_world(grass_c.x, grass_c.y)
	_assert(String(pa.resolve_footstep_context_at(grass_w).get("surface", "")) == "grass", "8.4 Summer bare meadow tile resolves to 'grass'")

	# Winter snow on bare grass
	var saved_summer_utc := kernel.clock.sim_now_utc_override
	kernel.clock.sim_now_utc_override = int(Time.get_unix_time_from_datetime_dict({"year": 2026, "month": 1, "day": 15, "hour": 10, "minute": 0, "second": 0}))
	_assert(String(pa.resolve_footstep_context_at(grass_w).get("surface", "")) == "snow", "8.5 Winter bare meadow tile resolves to 'snow'")
	kernel.clock.sim_now_utc_override = saved_summer_utc

	# Constructed paths: DIRT (1), STONE (4), BRICK (5), WOOD (6), CUSTOM (8)
	tm.set_path(grass_c.x, grass_c.y, 1)
	_assert(String(pa.resolve_footstep_context_at(grass_w).get("surface", "")) == "dirt", "8.6 Dirt garden path resolves to 'dirt'")
	tm.set_path(grass_c.x, grass_c.y, 4)
	_assert(String(pa.resolve_footstep_context_at(grass_w).get("surface", "")) == "stone", "8.7 Flagstone path resolves to 'stone'")
	tm.set_path(grass_c.x, grass_c.y, 5)
	_assert(String(pa.resolve_footstep_context_at(grass_w).get("surface", "")) == "brick", "8.8 Brick path resolves to 'brick'")
	tm.set_path(grass_c.x, grass_c.y, 6)
	_assert(String(pa.resolve_footstep_context_at(grass_w).get("surface", "")) == "wood", "8.9 Garden wood plank path resolves to 'wood'")
	tm.set_path(grass_c.x, grass_c.y, 8)
	_assert(String(pa.resolve_footstep_context_at(grass_w).get("surface", "")) == "tile", "8.10 Custom pattern tile path resolves to 'tile'")
	tm.set_path(grass_c.x, grass_c.y, 0)

	# Plaza brick & Harbor Pier dock_wood
	var plaza_w := tm.cell_center_world(plaza_c.x, plaza_c.y)
	_assert(String(pa.resolve_footstep_context_at(plaza_w).get("surface", "")) == "brick", "8.11 Town Plaza herringbone paving resolves to 'brick'")
	_assert(
		dock_c.x >= 0 and String(pa.resolve_footstep_context_at(tm.cell_center_world(dock_c.x, dock_c.y)).get("surface", "")) == "dock_wood",
		"8.12 Harbor pier / airport deck resolves to hollow 'dock_wood'"
	)

	# Dry beach sand vs wet shoreline swash sand
	var dry_bw := tm.cell_center_world(dry_beach_c.x, dry_beach_c.y)
	var wet_bw := tm.cell_center_world(wet_beach_c.x, wet_beach_c.y)
	_assert(
		dry_beach_c.x >= 0 and wet_beach_c.x >= 0
		and String(pa.resolve_footstep_context_at(dry_bw).get("surface", "")) == "sand"
		and String(pa.resolve_footstep_context_at(wet_bw).get("surface", "")) == "wet_sand",
		"8.13 Beach separates dry inland 'sand' from shoreline swash 'wet_sand'"
	)

	# Bridges & Ramps by construction style
	tm.add_bridge("test_log_br", 20, 20, "east", 3, "log_bridge")
	var br_w := tm.cell_center_world(21, 20)
	_assert(String(pa.resolve_footstep_context_at(br_w).get("surface", "")) == "dock_wood", "8.14 Wooden log bridge resolves to 'dock_wood'")
	tm.remove_bridge("test_log_br")
	tm.add_bridge("test_stone_br", 20, 20, "east", 3, "stone_bridge")
	_assert(String(pa.resolve_footstep_context_at(br_w).get("surface", "")) == "stone", "8.15 Stone arch bridge resolves to 'stone'")
	tm.remove_bridge("test_stone_br")

	tm.set_ramp(grass_c.x, grass_c.y, "south", "natural_ramp")
	_assert(String(pa.resolve_footstep_context_at(grass_w).get("surface", "")) == "dirt", "8.16 Natural rammed-earth ramp resolves to 'dirt'")
	tm.set_ramp(grass_c.x, grass_c.y, "south", "brick_staircase")
	_assert(String(pa.resolve_footstep_context_at(grass_w).get("surface", "")) == "brick", "8.17 Brick staircase incline resolves to 'brick'")
	tm.erase_ramp(grass_c.x, grass_c.y)

	# Flowerbed foliage layer & Rainy-day wet water-film layer
	tm.add_placement({"id": "test_flw_step", "def_id": "flower_cosmos_red", "kind": "flower", "cx": grass_c.x, "cz": grass_c.y, "w": 1, "h": 1, "blocking": false})
	host.scene_loader.scene_weather = "summer_rain"
	var rain_flw_ctx := pa.resolve_footstep_context_at(grass_w)
	_assert(
		String(rain_flw_ctx.get("surface", "")) == "grass"
		and bool(rain_flw_ctx.get("wet", false))
		and bool(rain_flw_ctx.get("foliage", false)),
		"8.18 Rainy flowerbed combines 'grass' + wet water-film + foliage leaf brush"
	)
	tm.remove_placement("test_flw_step")
	host.scene_loader.scene_weather = "clear_pollen" 

	# Ocean swimming -> 'swim' (never dry grass!)
	var sea_ctx := pa.resolve_footstep_context_at(Vector3(-108.0, -0.22, -92.0))
	_assert(String(sea_ctx.get("surface", "")) == "swim", "8.19 Open ocean water surface resolves to 'swim' strokes")

	# Animation speed reaches 1.0 at both cruising speeds. Sound follows the actual stroke.
	kernel.swim_state.begin_enter(Vector2i(2, 2))
	kernel.swim_state.tick(1.0)
	var stroke_gaits := []
	var saved_pos := pa.current_anchor_pos
	pa.current_anchor_pos = kernel.camera_rig.locked_target_pos
	for stroke in 3:
		kernel.swim_motor.is_fast_stroke = stroke == 1
		if stroke == 2:
			kernel.swim_state.begin_dive()
		ValleyToyboxSfxScript._last_play_ms.clear()
		pa._emit_surface_footstep(pa.resolve_footstep_context_at(grass_w), false, 1.0, false, false)
		var ev := ValleyToyboxSfxScript.get_last_footstep_event()
		stroke_gaits.append(ev.gait if ev.surface == "swim" else ev.surface)
	pa.current_anchor_pos = saved_pos
	kernel.swim_state.force_land()
	_assert(stroke_gaits == ["walk", "run", "sneak"], "Swim, fast stroke and dive select different recordings")

	# Cutaway Interiors: Camp Tent ('mat') -> Timber Floor ('wood') -> Woven Rug ('rug') -> Bakery Floor Zone ('tile')
	var saved_stage := kernel.home.stage
	kernel.home.stage = 0
	kernel.enter_player_home("main")
	_assert(
		kernel.interior_stage.is_camp_tent()
		and String(pa.resolve_footstep_context_at(Vector3.ZERO).get("surface", "")) == "mat",
		"8.20 Starter camp tent woven rush floor resolves to 'mat'"
	)
	kernel.exit_interior()

	kernel.home.stage = maxi(saved_stage, 1)
	var main_room_d: Dictionary = kernel.home.rooms["main"] as Dictionary
	(main_room_d["items"] as Array).append({"uid": "test_rug_step", "id": "furn_rug_woven", "x2": -3, "z2": -2, "rot": 0})
	kernel.enter_player_home("main")
	var on_rug_s := String(pa.resolve_footstep_context_at(Vector3(0.0, 0.0, 0.0)).get("surface", ""))
	var off_rug_s := String(pa.resolve_footstep_context_at(Vector3(4.5, 0.0, 3.0)).get("surface", ""))
	_assert(
		on_rug_s == "rug" and off_rug_s == "wood",
		"8.21 Indoor room transitions cleanly between placed 'rug' (%s) and bare 'wood' (%s)" % [on_rug_s, off_rug_s]
	)
	kernel.interior_stage.current_spec["floor_zones"] = [{"theme": "terracotta_bakery", "rect": [3.5, 2.0, 3.0, 3.0]}]
	var zone_tile_s := String(pa.resolve_footstep_context_at(Vector3(4.5, 0.0, 3.0)).get("surface", ""))
	_assert(zone_tile_s == "tile", "8.22 Terracotta/slate indoor floor zone resolves to 'tile'")
	kernel.exit_interior()

	# Zero-drop sprint cadence & Left/Right alternation at 5.4 m/s (187 ms/step < old 310 ms bug!)
	kernel.camera_rig.indoor_mode = false
	kernel.camera_rig.locked_target_pos = plaza_w
	pa.apply_driven_motion(plaza_w, Vector2(1.0, 0.0), 0.0, 0.0)
	pa._footstep_phase_rad = PI * 0.56
	var before_cnt := pa.footstep_emit_count
	var lr_seq: Array[bool] = []
	var cur_p := plaza_w
	for _frame_i in range(68): # ~1.13s at 60 FPS * 5.4 m/s = 6.12 m -> expects 6 steps with zero drops!
		var step_d := 5.4 / 60.0
		cur_p += Vector3(step_d, 0.0, 0.0)
		var prev_c := pa.footstep_emit_count
		pa.apply_driven_motion(cur_p, Vector2(1.0, 0.0), step_d, 1.0)
		if pa.footstep_emit_count > prev_c:
			lr_seq.append(pa.last_footstep_right_foot)
	var sprint_steps := pa.footstep_emit_count - before_cnt
	var strict_alt := lr_seq.size() == 6
	for li in range(1, lr_seq.size()):
		if lr_seq[li] == lr_seq[li - 1]:
			strict_alt = false
	_assert(
		sprint_steps == 6 and strict_alt,
		"8.23 5.4 m/s sprint over 6.1m emits all %d footsteps with strict Left/Right alternation" % sprint_steps
	)

	# Sneak vs Run dynamic volume & Camera-relative Left/Right stereo bus routing
	ValleyToyboxSfxScript.play_footstep_at("brick", plaza_w + Vector3(-3.0, 0.0, 0.0), pa, false, 0.20, true, false, false, false, true)
	var sneak_ev := ValleyToyboxSfxScript.get_last_footstep_event()
	ValleyToyboxSfxScript.play_footstep_at("brick", plaza_w + Vector3(3.0, 0.0, 0.0), pa, true, 1.0, false, false, false, false, true)
	var run_ev := ValleyToyboxSfxScript.get_last_footstep_event()
	_assert(
		float(run_ev.get("volume_db", -99.0)) - float(sneak_ev.get("volume_db", 0.0)) > 6.5
		and String(sneak_ev.get("bus", "")) == "SFXStepL"
		and String(run_ev.get("bus", "")) == "SFXStepR",
		"8.24 Sneak vs Run dynamics (%.1f dB vs %.1f dB) & L/R spatial buses (%s / %s)" % [
			float(sneak_ev.get("volume_db", 0.0)),
			float(run_ev.get("volume_db", 0.0)),
			String(sneak_ev.get("bus", "")),
			String(run_ev.get("bus", "")),
		]
	)

	# Multi-resident independence: Clover & Partner stepping in the exact same millisecond never block each other!
	var dummy_partner := Node.new()
	host.add_child(dummy_partner)
	ValleyToyboxSfxScript._last_play_ms.clear()
	ValleyToyboxSfxScript.play_footstep_at("grass", plaza_w, pa, false, 0.45)
	var ev_clover := ValleyToyboxSfxScript.get_last_footstep_event()
	ValleyToyboxSfxScript.play_footstep_at("dock_wood", plaza_w, dummy_partner, true, 0.45)
	var ev_partner := ValleyToyboxSfxScript.get_last_footstep_event()
	_assert(
		String(ev_clover.get("surface", "")) == "grass" and String(ev_partner.get("surface", "")) == "dock_wood",
		"8.25 Concurrent Clover & Partner footsteps play independently without global cooldown collision"
	)
	dummy_partner.queue_free()

	kernel.shutdown_kernel()
	host.queue_free()
	await process_frame
	_rm_rf(_tmp_root)
	print("ISLE_AMBIENT_SOUNDSCAPE_CHECK pass=%d fail=%d" % [_pass, _fail])
	quit(1 if _fail > 0 else 0)
