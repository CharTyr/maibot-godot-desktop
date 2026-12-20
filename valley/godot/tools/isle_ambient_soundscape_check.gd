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
	_assert(nat.owl_bank.size() == 3, "2.4 Distant nocturnal owl bank loaded with 3 non-looping phrases")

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

	kernel.wallet.add_miles(10000)
	var upg_res: Dictionary = kernel.session.commit_op("player", "upgrade_cottage_audio_test", func() -> Dictionary:
		kernel.wallet.pocket_bells = maxi(kernel.wallet.pocket_bells, 120000)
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
	var init_ratio := kernel.interior_stage.get_open_window_ratio()
	for wi in range(kernel.interior_stage._window_records.size()):
		if not kernel.interior_stage._is_window_closed(wi):
			kernel._on_toggle_window_curtain(wi)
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

	kernel.shutdown_kernel()
	host.queue_free()
	await process_frame
	_rm_rf(_tmp_root)
	print("ISLE_AMBIENT_SOUNDSCAPE_CHECK pass=%d fail=%d" % [_pass, _fail])
	quit(1 if _fail > 0 else 0)
