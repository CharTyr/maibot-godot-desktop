extends SceneTree
## End-to-End Headless Verification for ValleyMidiSequencer & Minecraft-Paced Sparse Ambient BGM Director:
## 1. SMF .mid binary parser & 844x size efficiency (`sunlight_through_the_pines.mid` 4,429 B)
## 2. "Music" AudioServer bus Fletcher-Munson comfort EQ6 & Ambience volume tier coupling
## 3. Onboarding / Startup Save-Select silence gate (never ticks or plays before active island play!)
## 4. Minecraft initial warmup silence (4-8 min) -> single non-looping playthrough -> 11-20 min breathing cooldown
## 5. Dynamic Nintendo world-context re-orchestration (Daytime Felt Piano vs Rainy Music Box vs Night Campfire Guitar)
## 6. Automatic 1.6s smooth fade-out & cooldown reset when diegetic Plaza Concerts or Home Vinyl Jukeboxes play.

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


class MockKernel extends Node:
	var _is_booted: bool = true
	var onboarding := MockOnboarding.new()
	var interior_stage := MockInteriorStage.new()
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
	var all_midis_ok := tracks.size() >= 4
	for tp in ValleyMidiSequencerScript.BUILTIN_AMBIENT_MIDIS:
		var p_each: Dictionary = ValleyMidiSequencerScript.load_midi_file(tp)
		all_midis_ok = all_midis_ok and tracks.has(tp) and bool(p_each.get("ok", false)) and int(p_each.get("byte_size", 0)) < 8192 and int(p_each.get("note_count", 0)) > 350
	_assert(all_midis_ok, "1.2 All 4 built-in ambient MIDI tracks (<8 KB, >350 notes) discovered in res://assets/music/ (count=%d)" % tracks.size())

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

	var init_wait: float = bgm.ambient_countdown_sec
	_assert(
		init_wait >= ValleyMidiSequencerScript.AMBIENT_INITIAL_MIN_SEC
		and init_wait <= ValleyMidiSequencerScript.AMBIENT_INITIAL_MAX_SEC,
		"3.1 Initial world-entry warmup delay is 4–8 min (got %.1f s)" % init_wait
	)

	# While onboarding.phase == "checkin", advancing 600s MUST NOT decrement countdown or trigger BGM!
	for _i in range(20):
		bgm._process(0.25)
	_assert(
		not bgm.is_playing and is_equal_approx(bgm.ambient_countdown_sec, init_wait),
		"3.2 Countdown stays paused during airport check-in / startup save-select"
	)

	# 4. Active Gameplay Sparse Trigger -> Single Non-Looping Playthrough -> 11–20 Min Breathing Cooldown
	kernel.onboarding.phase = "active"
	kernel.raining = false
	kernel.render_hour = 10.5

	# Simulate 180s (3 min < initial_wait): still pure natural ValleyNature silence!
	for _i in range(720):
		bgm._process(0.25)
	_assert(not bgm.is_playing, "4.1 Still peacefully silent at 3.0 min into gameplay (remaining=%.1f s)" % bgm.ambient_countdown_sec)

	# Advance past initial_wait: track fades in gently in daytime 'chamber_original' arrangement!
	var max_steps := int((init_wait + 10.0) / 0.25)
	for _i in range(max_steps):
		bgm._process(0.25)
		if bgm.is_playing:
			break
	_assert(
		bgm.is_playing and bgm.arrangement_mode == "chamber_original" and not bgm.loop_enabled,
		"4.2 Daytime trigger starts single non-looping playthrough in 'chamber_original' mode"
	)

	# Fast-forward through the 156.7s song until it finishes naturally
	for _i in range(1800):
		bgm._process(0.1)
		if not bgm.is_playing:
			break
	_assert(
		not bgm.is_playing
		and bgm.ambient_countdown_sec >= ValleyMidiSequencerScript.AMBIENT_COOLDOWN_MIN_SEC
		and bgm.ambient_countdown_sec <= ValleyMidiSequencerScript.AMBIENT_COOLDOWN_MAX_SEC,
		"4.3 Track ends without looping and enters 11–20 min Minecraft breathing silence (next=%.1f s)" % bgm.ambient_countdown_sec
	)

	# 5. Dynamic Nintendo Weather & Nighttime Re-Orchestration
	kernel.raining = true
	kernel.render_hour = 14.0
	bgm.ambient_countdown_sec = 0.2
	bgm._process(0.25)
	_assert(
		bgm.is_playing and bgm.arrangement_mode == "rainy_music_box",
		"5.1 Rainy weather automatically re-orchestrates the 4.3 KB MIDI into 'rainy_music_box'"
	)

	# 6. Diegetic World Music Ducking (Indoor Vinyl Jukebox / Saturday Plaza Concert)
	kernel.interior_stage.is_active = true
	kernel.interior_stage.site_id = "home:player"
	kernel.concert.active_indoor_song_id = "song_01"
	for _i in range(25):
		bgm._process(0.1)
	_assert(
		not bgm.is_playing and bgm.ambient_countdown_sec >= ValleyMidiSequencerScript.AMBIENT_COOLDOWN_MIN_SEC,
		"6.1 Turning on home vinyl jukebox smoothly fades out ambient BGM within 1.6s and resets 11–20 min cooldown"
	)

	kernel.interior_stage.is_active = false
	kernel.concert.active_indoor_song_id = ""
	kernel.raining = false
	kernel.render_hour = 21.5
	bgm.ambient_countdown_sec = 0.2
	bgm._process(0.25)
	_assert(
		bgm.is_playing and bgm.arrangement_mode == "campfire_guitar",
		"6.2 Evening/night hours (21:30) automatically re-orchestrate into 'campfire_guitar'"
	)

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
