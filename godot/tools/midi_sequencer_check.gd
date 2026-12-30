extends SceneTree
## Ambient music timing, track rotation, audio priority, and vinyl playback.

const ValleyMidiSequencerScript = preload("res://scripts/valley_midi_sequencer.gd")
const ValleyPocketUiThemeScript = preload("res://scripts/valley_pocket_ui_theme.gd")

var _pass: int = 0
var _fail: int = 0


class MockOnboarding extends RefCounted:
	var phase: String = "checkin"


class MockInteriorStage extends RefCounted:
	var is_active: bool = false
	var site_id: String = "home:player"


class MockConcert extends RefCounted:
	var active_indoor_song_id: String = ""


class MockUi extends RefCounted:
	var blocked := false
	var _room_wipe_active := false
	var town_hall_modal := {"_tune_playing": false}

	func is_input_blocked() -> bool:
		return blocked

	func is_modal_open(key: String) -> bool:
		return key == "town_hall_modal" and town_hall_modal._tune_playing


class MockKernel extends Node:
	var ui_root := MockUi.new()
	var _startup_select_mode := false
	var _fish_charge_active := false
	var fishing := {"cast_state": "idle"}
	var _is_booted: bool = true
	var onboarding := MockOnboarding.new()
	var _interior_stage := MockInteriorStage.new()
	var interior_stage: MockInteriorStage:
		get:
			return _interior_stage
	var concert := MockConcert.new()
	var _live_song_steps_left: int = 0
	var raining: bool = false
	var render_hour: float = 11.0

	func is_currently_raining() -> bool:
		return raining

	func _get_effective_isle_render_hour() -> float:
		return render_hour


class MockGameHost extends Node:
	var isle_mode_active: bool = true
	var isle_kernel: MockKernel = null
	var nature: Dictionary = {"muted": false, "rain": 0.0}


func _assert(cond: bool, msg: String) -> void:
	if cond:
		_pass += 1
		print("[PASS] ", msg)
	else:
		_fail += 1
		push_error("[FAIL] " + msg)


func _initialize() -> void:
	call_deferred("_run")


func _advance(bgm: ValleyMidiSequencerScript, seconds: float) -> void:
	for _i in range(roundi(seconds * 10.0)):
		bgm._process(0.1)


func _run() -> void:
	# 1. SMF .mid Binary Parse & Compression Gate
	var mid_path := "res://assets/music/sunlight_through_the_pines.mid"
	var parsed: Dictionary = ValleyMidiSequencerScript.load_midi_file(mid_path)
	_assert(
		bool(parsed.get("ok", false))
		and int(parsed.get("byte_size", 0)) < 8192
		and int(parsed.get("note_count", 0)) > 350,
		"1.1 Parsed SMF .mid (%d B, %d notes, %.2f BPM)" % [
			int(parsed.get("byte_size", 0)), int(parsed.get("note_count", 0)), float(parsed.get("bpm", 0.0))
		]
	)
	var tracks := ValleyMidiSequencerScript.discover_ambient_tracks()
	var retired_path := "res://assets/music/starlight_over_quiet_water.mid"
	var all_midis_ok := tracks.size() == 3 and not tracks.has(retired_path)
	for tp in ValleyMidiSequencerScript.BUILTIN_AMBIENT_MIDIS:
		var p_each: Dictionary = ValleyMidiSequencerScript.load_midi_file(tp)
		all_midis_ok = all_midis_ok and tracks.has(tp) and bool(p_each.get("ok", false)) and int(p_each.get("byte_size", 0)) < 8192 and int(p_each.get("note_count", 0)) > 350
	_assert(all_midis_ok, "1.2 All 3 built-in ambient MIDI tracks (<8 KB, >350 notes) discovered in res://assets/music/; retired track absent (count=%d)" % tracks.size())

	# 2. "Music" Mastering Bus & Ambience Volume Coupling
	ValleyPocketUiThemeScript.ensure_audio_buses()
	var mus_idx := AudioServer.get_bus_index("Music")
	_assert(mus_idx >= 0 and AudioServer.get_bus_send(mus_idx) == "Master", "2.1 Dedicated 'Music' bus registered -> Master")
	ValleyPocketUiThemeScript.apply_bus_volume_levels("off", "medium")
	_assert(AudioServer.is_bus_mute(mus_idx), "2.2 Setting Ambience to 'off' mutes 'Music' bus cleanly")
	ValleyPocketUiThemeScript.apply_bus_volume_levels("medium", "medium")
	_assert(not AudioServer.is_bus_mute(mus_idx), "2.3 Restoring Ambience to 'medium' unmutes 'Music' bus")

	# 3. Mount Mock Host + Director & Test Onboarding Gate
	var host := MockGameHost.new()
	var kernel := MockKernel.new()
	host.isle_kernel = kernel
	host.add_child(kernel)
	root.add_child(host)

	var bgm := ValleyMidiSequencerScript.new()
	bgm.allow_headless_director = true
	host.add_child(bgm)
	bgm.setup_ambient_director(host, 20261220)

	var init_wait := bgm.ambient_countdown_sec
	_assert(init_wait >= 90.0 and init_wait <= 180.0, "3.1 First wait is 90–180 s (%.1f s)" % init_wait)
	while bgm._warm_task != -1:
		await process_frame
	bgm.set_process(false)
	_assert(ValleyMidiSequencerScript._swar_cache.size() == 35, "3.2 All instrument zones ready before first playback")
	_advance(bgm, 200.0)
	kernel.onboarding.phase = "active"
	kernel._startup_select_mode = true
	_advance(bgm, 200.0)
	kernel._startup_select_mode = false
	ValleyPocketUiThemeScript.apply_bus_volume_levels("off", "medium")
	_advance(bgm, 200.0)
	ValleyPocketUiThemeScript.apply_bus_volume_levels("medium", "medium")
	_assert(not bgm.is_playing and is_equal_approx(bgm.ambient_countdown_sec, init_wait),
		"3.3 Check-in, save selection and disabled ambience do not consume the first wait")

	kernel.render_hour = 9.0
	_advance(bgm, floorf(init_wait) - 1.0)
	_assert(not bgm.is_playing and bgm.ambient_countdown_sec > 0.0, "4.1 Silence until scheduled entrance")
	kernel.ui_root.blocked = true
	_advance(bgm, 15.0)
	kernel.ui_root.blocked = false
	_advance(bgm, 4.0)
	kernel.fishing.cast_state = "biting"
	_advance(bgm, 5.0)
	kernel.fishing.cast_state = "idle"
	_advance(bgm, 5.9)
	_assert(not bgm.is_playing and bgm.ambient_countdown_sec > 0.0, "4.2 Menus and fish bites postpone entry until six clear seconds")
	_advance(bgm, 0.2)
	_assert(bgm.is_playing and not bgm.loop_enabled and bgm.arrangement_mode == "chamber_original"
		and bgm.last_ambient_track_path.ends_with("harbor_morning_breeze.mid") and bgm._fade_gain_lin < 0.2,
		"4.3 Morning breeze starts quietly and plays once")
	kernel.raining = true
	kernel.ui_root.blocked = true
	_advance(bgm, 7.0)
	_assert(bgm.is_playing and bgm.arrangement_mode == "chamber_original" and is_equal_approx(bgm._fade_gain_lin, 1.0),
		"4.4 Weather changes and opening menus preserve the current performance")
	kernel.ui_root.blocked = false
	_advance(bgm, float(bgm.loaded_song.duration_sec) - bgm.playhead_sec - 2.0)
	_assert(bgm.is_playing and absf(bgm._fade_gain_lin - 0.5) < 0.05, "4.5 The last four seconds taper smoothly")
	_advance(bgm, 2.1)
	_assert(not bgm.is_playing and bgm.ambient_countdown_sec >= 419.8 and bgm.ambient_countdown_sec <= 840.0,
		"4.6 Natural ending schedules 7–14 quiet minutes (%.1f s)" % bgm.ambient_countdown_sec)

	bgm.ambient_countdown_sec = 0.0
	bgm._process(0.1)
	_assert(bgm.is_playing and bgm.arrangement_mode == "rainy_music_box"
		and bgm.last_ambient_track_path.ends_with("raindrops_on_the_eaves.mid"), "5.1 Rain guides the next song and arrangement")
	_advance(bgm, 8.0)
	kernel.interior_stage.is_active = true
	kernel.concert.active_indoor_song_id = "song_01"
	_advance(bgm, 0.8)
	_assert(bgm.is_playing and is_equal_approx(bgm._fade_gain_lin, 0.5), "5.2 Vinyl takes over gradually")
	_advance(bgm, 0.8)
	_assert(not bgm.is_playing and bgm.ambient_countdown_sec >= 90.0 and bgm.ambient_countdown_sec <= 180.0,
		"5.3 An early interruption gets a shorter retry")
	bgm.ambient_countdown_sec = 0.0
	_advance(bgm, 2.0)
	_assert(not bgm.is_playing and bgm.ambient_countdown_sec >= 60.0, "5.4 A due entrance leaves space after a performance")
	kernel.interior_stage.is_active = false
	kernel.concert.active_indoor_song_id = ""
	kernel.raining = false
	kernel.render_hour = 21.5
	_advance(bgm, 60.2)
	_assert(bgm.is_playing and bgm.arrangement_mode == "campfire_guitar"
		and bgm.last_ambient_track_path.ends_with("sunlight_through_the_pines.mid"), "5.5 Night plays the guitar arrangement and finishes the rotation")
	_advance(bgm, 46.0)
	kernel._live_song_steps_left = 32
	_advance(bgm, 1.7)
	_assert(not bgm.is_playing and bgm.ambient_countdown_sec >= 420.0, "5.6 Late concert interruption gives a full cooldown")
	kernel._live_song_steps_left = 0

	var night_track := bgm.last_ambient_track_path
	kernel.render_hour = 13.0
	bgm.ambient_countdown_sec = 0.0
	bgm._process(0.1)
	_assert(bgm.is_playing and bgm.last_ambient_track_path != night_track
		and not bgm.last_ambient_track_path.ends_with("starlight_over_quiet_water.mid"),
		"6.1 A fresh round opens with a different song and never the retired track")
	kernel.ui_root.town_hall_modal._tune_playing = true
	_advance(bgm, 2.0)
	_assert(not bgm.is_playing, "6.2 Island tune preview takes priority")
	kernel.ui_root.town_hall_modal._tune_playing = false
	var previous := bgm.last_ambient_track_path
	bgm.ambient_countdown_sec = 0.0
	bgm._process(0.1)
	_assert(bgm.is_playing and bgm.last_ambient_track_path != previous, "6.3 No back-to-back repeat across rounds")
	host.nature.muted = true
	bgm._process(0.1)
	_assert(not bgm.is_playing and bgm.ambient_countdown_sec >= 90.0, "6.4 Muting stops the song and rearms a quiet entrance")
	host.nature.muted = false
	bgm.ambient_countdown_sec = 0.0
	bgm._process(0.1)
	host.isle_kernel = MockKernel.new()
	host.add_child(host.isle_kernel)
	bgm._process(0.1)
	_assert(not bgm.is_playing and bgm.ambient_countdown_sec >= 90.0 and bgm._played_this_round.is_empty()
		and bgm.last_ambient_track_path.is_empty(),
		"6.5 New save starts quiet with a fresh rotation")

	# Many short sessions at the same hour should favor the local theme without locking it in.
	var openers := {}
	for session_seed in range(1, 101):
		bgm.setup_ambient_director(host, session_seed)
		var opener := bgm._choose_ambient_track(ValleyMidiSequencerScript.BUILTIN_AMBIENT_MIDIS, "day")
		openers[opener] = openers.get(opener, 0) + 1
	var sunny_count: int = openers.get(mid_path, 0)
	_assert(openers.size() == 3 and sunny_count > 50 and sunny_count < 95,
		"6.6 All three openers selected over 100 sunny visits (%d selected the afternoon theme)" % sunny_count)

	# 7. All 12 Vinyl Record 4-Voice SMF .mid Assets & 16-Step Gyroid Pulse Contract
	var all_vinyls_ok := true
	for vi in range(1, 13):
		var sid := "song_%02d" % vi
		var vp := ValleyMidiSequencerScript.get_vinyl_midi_path(sid)
		var vp_doc: Dictionary = ValleyMidiSequencerScript.load_midi_file(vp)
		all_vinyls_ok = all_vinyls_ok and bool(vp_doc.get("ok", false)) and int(vp_doc.get("byte_size", 0)) < 8192 and int(vp_doc.get("note_count", 0)) >= 200
	_assert(all_vinyls_ok, "7.1 All 12 vinyl record .mid files (<8 KB, 4-voice SWAR) parse cleanly")

	var pulse_steps: Array[int] = []
	var pulse_hz: Array[float] = []
	var vseq := ValleyMidiSequencerScript.new()
	vseq.ambient_director_enabled = false
	vseq.loop_enabled = true
	host.add_child(vseq)
	vseq.set_process(false)
	vseq.step_16_pulsed.connect(func(st: int, rhz: float) -> void:
		pulse_steps.append(st)
		pulse_hz.append(rhz)
	)
	var v04 := ValleyMidiSequencerScript.load_midi_file(ValleyMidiSequencerScript.get_vinyl_midi_path("song_04"))
	v04["root_hz"] = 220.0
	vseq.start_loaded_song(v04, "chamber_original", false)
	for _s in range(40):
		vseq.advance_playback(0.05)
	_assert(
		pulse_steps.size() >= 8 and pulse_steps[0] == 0 and pulse_steps[1] == 1 and is_equal_approx(pulse_hz[0], 220.0),
		"7.2 Vinyl jukebox ValleyMidiSequencer emits contiguous step_16_pulsed beats with exact tonic root_hz (pulses=%d)" % pulse_steps.size()
	)
	vseq.stop_playback()

	bgm.stop_playback()
	host.queue_free()
	await process_frame
	print("VALLEY_MIDI_SEQUENCER_CHECK pass=%d fail=%d" % [_pass, _fail])
	quit(1 if _fail > 0 else 0)
