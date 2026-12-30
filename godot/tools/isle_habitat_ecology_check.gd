extends SceneTree
## G3 / G5 Headless Verification Suite (`isle_habitat_ecology_check.gd`):
##   - G3 Music & Gyroids: IsleGyroids 2-tap tuning (`pattern_idx` 0..3, `pitch_semi` in `[-5,-3,0,2,4,7]`, `muted`),
##     Lake `ROCK_SHORE` washup, outdoor 10m jam proximity; ValleyMidiSequencer all 4 `ARRANGEMENT_MODES` &
##     Desktop `.mid` bounds check (`<=512KB`, `<=20k` notes, malformed header); IsleConcert `active_custom_midi_path`
##     strictly runtime-only leaving `VALID_SONG_IDS` `validate_state()` green; IslePentatonicBar quantizes to
##     `root_hz` & stays outside `MODAL_DEFS` (`<=33`).
##   - G5 Living Habitats: IsleHabitats 5 enclosures + cooler/cage + free single-critter auto-wrap;
##     capacity-only cohabitation (zero salinity/predator exclusions); `"sea"` allowed in `IsleHome._is_decoratable_item`
##     & `IsleInteriorDecorUi`; `stow` rejected with `"habitat_not_empty"` while populated; active-runtime decay
##     floors at `activity_pct >= 25`, `cleanliness_pct >= 20` (non-lethal); `IsleSave.CURRENT_VERSION == 8`
##     full disk save/reload roundtrip preserves embedded habitat `meta`.

const IsleKernelScript = preload("res://scripts/isle/core/isle_kernel.gd")
const IsleSaveScript = preload("res://scripts/isle/core/isle_save.gd")
const IsleGyroidsScript = preload("res://scripts/isle/activities/isle_gyroids.gd")
const ValleyMidiSequencerScript = preload("res://scripts/valley_midi_sequencer.gd")
const IsleConcertScript = preload("res://scripts/isle/facilities/isle_concert.gd")
const IslePentatonicBarScript = preload("res://scripts/isle/ui/isle_pentatonic_bar.gd")
const IsleUiRootScript = preload("res://scripts/isle/ui/isle_ui_root.gd")
const IsleFishingScript = preload("res://scripts/isle/activities/isle_fishing.gd")
const IsleHabitatsScript = preload("res://scripts/isle/activities/isle_habitats.gd")
const IsleInteriorDecorUiScript = preload("res://scripts/isle/ui/isle_interior_decor_ui.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleIslandGenScript = preload("res://scripts/isle/world/isle_island_gen.gd")

var _pass: int = 0
var _fail: int = 0
var _failures: Array[String] = []
var _tmp_dirs: Array[String] = []
var _cleanup_user_files: Array[String] = []
var _sections_done: int = 0


func _assert(cond: bool, label: String, detail: Variant = "") -> void:
	if cond:
		_pass += 1
	else:
		_fail += 1
		var msg := "%s (%s)" % [label, str(detail)] if not str(detail).is_empty() else label
		_failures.append(msg)
		printerr("  [FAIL] %s" % msg)


func _make_tmp_dir(tag: String) -> String:
	var stamp := "%d_%d_%d" % [int(Time.get_unix_time_from_system()), OS.get_process_id(), int(Time.get_ticks_usec() % 100000)]
	var p := "/tmp/mv_hab_eco_%s_%s" % [tag, stamp]
	DirAccess.make_dir_recursive_absolute(p)
	_tmp_dirs.append(p)
	return p


static func _rm_tree(abs_dir: String) -> void:
	if abs_dir.is_empty() or not DirAccess.dir_exists_absolute(abs_dir):
		return
	var d := DirAccess.open(abs_dir)
	if d != null:
		d.list_dir_begin()
		var fn := d.get_next()
		while not fn.is_empty():
			if fn != "." and fn != "..":
				var child := "%s/%s" % [abs_dir.trim_suffix("/"), fn]
				if d.current_is_dir():
					_rm_tree(child)
				else:
					DirAccess.remove_absolute(child)
			fn = d.get_next()
		d.list_dir_end()
	DirAccess.remove_absolute(abs_dir)


func _cleanup_all() -> void:
	for uf in _cleanup_user_files:
		var abs_p := ProjectSettings.globalize_path(uf)
		if FileAccess.file_exists(abs_p):
			DirAccess.remove_absolute(abs_p)
	_cleanup_user_files.clear()
	for p in _tmp_dirs:
		_rm_tree(p)
	_tmp_dirs.clear()


func _dispose_kernel(k: Node) -> void:
	if k == null or not is_instance_valid(k):
		return
	if k.has_method("shutdown_kernel"):
		k.call("shutdown_kernel")
	if k.get_parent() != null:
		k.get_parent().remove_child(k)
	k.free()


static func _build_smf_bytes(note_count: int) -> PackedByteArray:
	## Builds a valid Standard MIDI Format 0 binary with `note_count` notes (running status for compactness).
	var track := PackedByteArray()
	# Set tempo meta event: FF 51 03 07 A1 20 (120 BPM)
	track.append_array(PackedByteArray([0x00, 0xFF, 0x51, 0x03, 0x07, 0xA1, 0x20]))
	if note_count > 0:
		# First note-on with status byte 0x90
		track.append_array(PackedByteArray([0x00, 0x90, 60, 96]))
		track.append_array(PackedByteArray([0x10, 60, 0]))
		for i in range(1, note_count):
			var pitch := 60 + (i % 12)
			# Running status 0x90: note-on (vel 96) + note-off (vel 0)
			track.append_array(PackedByteArray([0x04, pitch, 96, 0x04, pitch, 0]))
	# End of track: 00 FF 2F 00
	track.append_array(PackedByteArray([0x00, 0xFF, 0x2F, 0x00]))

	var out := PackedByteArray()
	# Header chunk: "MThd", length 6, format 0, 1 track, division 480 (0x01E0)
	out.append_array("MThd".to_ascii_buffer())
	out.append_array(PackedByteArray([0x00, 0x00, 0x00, 0x06, 0x00, 0x00, 0x00, 0x01, 0x01, 0xE0]))
	# Track chunk: "MTrk" + big-endian length + body
	out.append_array("MTrk".to_ascii_buffer())
	var tlen := track.size()
	out.append((tlen >> 24) & 0xFF)
	out.append((tlen >> 16) & 0xFF)
	out.append((tlen >> 8) & 0xFF)
	out.append(tlen & 0xFF)
	out.append_array(track)
	return out


func _initialize() -> void:
	call_deferred("_run_all")


func _run_all() -> void:
	print("=== MaiValley G3 Music/Gyroids & G5 Living Habitats Check ===")
	var save_root := _make_tmp_dir("save")
	const FIXED_UTC: int = 1781524800

	var k := IsleKernelScript.new()
	root.add_child(k)
	var bres: Dictionary = k.boot(
		null,
		PackedStringArray([
			"--isle-slot=hab_g35",
			"--isle-seed=20260808",
			"--isle-sim-utc=%d" % FIXED_UTC,
			"--no-resident-gateway",
		]),
		save_root
	)
	_assert(bool(bres.get("ok", false)), "0.1 Kernel boots cleanly in isolated temp dir", bres)
	k.set_process(false)
	if k.get("player_controller") != null:
		k.player_controller.set_process(false)
	k._on_checkin_completed("小满", "clover", "north", 1)
	if k.ui_root != null and k.ui_root.get("dialogue") != null:
		k.ui_root.dialogue.close_dialogue()
	k.home.rooms["main"]["items"] = []

	_test_g3_gyroids_midi_concert_pentatonic(k)
	_test_g5_habitats_decor_and_v8_roundtrip(k, save_root, FIXED_UTC)
	_assert(_sections_done == 3, "9.1 All 3 G3/G5 test sections completed without runtime abort", _sections_done)

	_dispose_kernel(k)
	_cleanup_all()

	if _fail > 0:
		printerr("ISLE_HABITAT_ECOLOGY_CHECK_FAIL pass=%d fail=%d" % [_pass, _fail])
		for f_msg in _failures:
			printerr("  -> %s" % f_msg)
		quit(1)
		return
	print("ISLE_HABITAT_ECOLOGY_CHECK_PASS pass=%d fail=0" % _pass)
	quit(0)


func _test_g3_gyroids_midi_concert_pentatonic(k: IsleKernelScript) -> void:
	print("-- 1. G3 IsleGyroids 2-Tap Tuning, Lake Washup, MIDI Sequencer, Concert & Pentatonic Bar --")
	var gyr := IsleGyroidsScript.new()

	# 1.1 Gyroid 2-tap tuning: pattern_idx 0..3, pitch_semi in [-5,-3,0,2,4,7], muted
	var meta: Dictionary = {}
	var t0 := gyr.get_gyroid_tuning(meta)
	_assert(int(t0["pattern_idx"]) == 0 and int(t0["pitch_semi"]) == 0 and not bool(t0["muted"]), "1.1 Default gyroid tuning is pattern=0, pitch=0, muted=false", t0)

	# Snap non-pentatonic semitone to valid set [-5, -3, 0, 2, 4, 7]
	var allowed_semis := [-5, -3, 0, 2, 4, 7]
	for probe in [-9, -4, -1, 1, 3, 5, 6, 12]:
		var m_probe := gyr.set_gyroid_tuning({}, 2, probe, false)
		_assert(allowed_semis.has(int(m_probe["pitch_semi"])), "1.2 pitch_semi %d snaps into pentatonic set" % probe, m_probe)

	# Cycle pattern 0 -> 1 -> 2 -> 3 -> 0
	var seen_pats: Array[int] = []
	var cur_m: Dictionary = {}
	for _i in range(4):
		cur_m = gyr.cycle_gyroid_tuning(cur_m, "pattern")
		seen_pats.append(int(cur_m["pattern_idx"]))
	_assert(seen_pats == [1, 2, 3, 0], "1.3 cycle_gyroid_tuning('pattern') visits 0..3 cleanly", seen_pats)

	# Cycle pitch across all 6 pentatonic offsets
	var seen_semis: Array[int] = []
	cur_m = {"pattern_idx": 0, "pitch_semi": -5, "muted": false}
	for _j in range(6):
		seen_semis.append(int(cur_m["pitch_semi"]))
		cur_m = gyr.cycle_gyroid_tuning(cur_m, "pitch")
	_assert(seen_semis == allowed_semis, "1.4 cycle_gyroid_tuning('pitch') visits all 6 pentatonic semitones", seen_semis)

	# Mute toggle suppresses evaluate_music_step; pitch_semi=+7 shifts hz by 2^(7/12)
	var base_items: Array = [{"uid": "g_a", "id": "gyroid_bubbloid", "meta": {"pattern_idx": 0, "pitch_semi": 0, "muted": false}}]
	var hi_items: Array = [{"uid": "g_b", "id": "gyroid_bubbloid", "meta": {"pattern_idx": 0, "pitch_semi": 7, "muted": false}}]
	var muted_items: Array = [{"uid": "g_c", "id": "gyroid_bubbloid", "meta": gyr.cycle_gyroid_tuning({}, "mute")}]
	var base_hz := 0.0
	var hi_hz := 0.0
	var muted_hits := 0
	for st in range(16):
		var r0 := gyr.evaluate_music_step(st, {"root_hz": 261.63}, base_items, k.db, null)
		if not r0.is_empty() and base_hz <= 0.0:
			base_hz = float(r0[0]["hz"])
		var r1 := gyr.evaluate_music_step(st, {"root_hz": 261.63}, hi_items, k.db, null)
		if not r1.is_empty() and hi_hz <= 0.0:
			hi_hz = float(r1[0]["hz"])
		muted_hits += gyr.evaluate_music_step(st, {"root_hz": 261.63}, muted_items, k.db, null).size()
	_assert(base_hz > 0.0 and absf((hi_hz / base_hz) - pow(2.0, 7.0 / 12.0)) < 0.002, "1.5 pitch_semi=+7 shifts gyroid hz by exact fifth", [base_hz, hi_hz])
	_assert(muted_hits == 0, "1.6 Muted gyroid emits 0 pulses across all 16 steps", muted_hits)

	# 1.2 Lake ROCK_SHORE washup
	var lake_tm := IsleTileMapScript.new()
	IsleIslandGenScript.generate_island(lake_tm, 20260909, 0, "north", "LakeTest", true)
	_assert(lake_tm != null and lake_tm.is_lake(), "1.7 Generated Lake tile map cleanly")
	var wash_cells := gyr.get_washup_shore_cells(lake_tm)
	_assert(not wash_cells.is_empty(), "1.8 IsleGyroids.get_washup_shore_cells finds Lake ROCK_SHORE/bank cells", wash_cells.size())
	var rock_shore_cnt := 0
	for wc in wash_cells:
		if lake_tm.get_ground(wc.x, wc.y) == IsleTileMapScript.Ground.ROCK_SHORE:
			rock_shore_cnt += 1
	_assert(rock_shore_cnt > 0, "1.9 Lake washup cells include ROCK_SHORE cells", [rock_shore_cnt, wash_cells.size()])

	# 1.3 ValleyMidiSequencer all 4 ARRANGEMENT_MODES & Desktop .mid bounds
	var modes := ValleyMidiSequencerScript.get_arrangement_modes()
	_assert(modes.size() == 4, "1.10 ValleyMidiSequencer exposes 4 ARRANGEMENT_MODES", modes)
	for m_id in ["chamber_original", "rainy_music_box", "campfire_guitar", "toy_noteblock"]:
		_assert(ValleyMidiSequencerScript.is_valid_arrangement_mode(m_id) and not ValleyMidiSequencerScript.get_arrangement_mode_label(m_id).is_empty(), "1.11 Arrangement mode '%s' valid with label" % m_id)

	var seq := ValleyMidiSequencerScript.new()
	root.add_child(seq)
	var seen_modes: Array[String] = [seq.arrangement_mode]
	for _mi in range(3):
		seq.cycle_arrangement_mode(1)
		seen_modes.append(seq.arrangement_mode)
	_assert(seen_modes.size() == 4 and seen_modes.has("rainy_music_box") and seen_modes.has("campfire_guitar") and seen_modes.has("toy_noteblock"), "1.12 cycle_arrangement_mode visits all 4 arrangement modes", seen_modes)

	# Desktop .mid bounds check (<= 512KB, <= 20k notes, strict header)
	var valid_mid := _build_smf_bytes(8)
	var p_ok := ValleyMidiSequencerScript.parse_custom_smf_bytes(valid_mid)
	_assert(bool(p_ok.get("ok", false)) and int(p_ok.get("note_count", 0)) == 8, "1.13 Valid compact SMF parses cleanly (note_count=8)", p_ok)

	var oversized := PackedByteArray()
	oversized.resize(ValleyMidiSequencerScript.CUSTOM_MIDI_MAX_BYTES + 1)
	oversized.fill(0)
	var p_big := ValleyMidiSequencerScript.parse_custom_smf_bytes(oversized)
	_assert(not bool(p_big.get("ok", true)) and String(p_big.get("reason", "")) == "file_too_large", "1.14 Oversized (>512KB) custom MIDI rejected with file_too_large", p_big)

	var bad_hdr := "NOT_A_MIDI_FILE_HEADER".to_ascii_buffer()
	var p_bad := ValleyMidiSequencerScript.parse_custom_smf_bytes(bad_hdr)
	_assert(not bool(p_bad.get("ok", true)), "1.15 Malformed header custom MIDI rejected", p_bad)

	var too_many_notes := _build_smf_bytes(20005)
	_assert(too_many_notes.size() <= ValleyMidiSequencerScript.CUSTOM_MIDI_MAX_BYTES, "1.16 >20k note test SMF stays under 512KB to isolate note-count cap", too_many_notes.size())
	var p_notes := ValleyMidiSequencerScript.parse_custom_smf_bytes(too_many_notes)
	_assert(not bool(p_notes.get("ok", true)), "1.17 Custom MIDI exceeding 20,000 notes rejected", p_notes)

	# 1.4 IsleConcert runtime-only active_custom_midi_path leaves VALID_SONG_IDS & validate_state() green
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://music"))
	var test_mid_rel := "g3_test_check_%d.mid" % OS.get_process_id()
	var test_mid_user := "user://music/%s" % test_mid_rel
	_cleanup_user_files.append(test_mid_user)
	var mf := FileAccess.open(test_mid_user, FileAccess.WRITE)
	mf.store_buffer(valid_mid)
	mf.close()

	var concert := IsleConcertScript.new()
	concert.jukebox_tracks.append("song_01")
	concert.collected_songs["song_01"] = true
	concert.active_indoor_song_id = "song_01"
	var cm_res := concert.set_active_custom_midi(test_mid_rel)
	_assert(bool(cm_res.get("ok", false)) and concert.active_custom_midi_path == test_mid_user, "1.18 IsleConcert loads Desktop user://music/*.mid into runtime-only active_custom_midi_path", cm_res)
	_assert(concert.active_indoor_song_id == "song_01", "1.19 active_indoor_song_id remains valid canonical song_01 (never overwritten by custom .mid path)")
	_assert(concert.validate_state(k.db).is_empty(), "1.20 IsleConcert.validate_state() stays green with active custom MIDI", concert.validate_state(k.db))

	var c_dict := concert.to_dict()
	_assert(not c_dict.has("active_custom_midi_path"), "1.21 active_custom_midi_path strictly excluded from IsleConcert.to_dict()")
	var concert2 := IsleConcertScript.new()
	concert2.from_dict(c_dict)
	_assert(concert2.active_custom_midi_path.is_empty() and concert2.active_indoor_song_id == "song_01" and concert2.validate_state(k.db).is_empty(), "1.22 IsleConcert roundtrip clears active_custom_midi_path and preserves VALID_SONG_IDS")

	# Path traversal rejected
	var bad_path_res := concert.set_active_custom_midi("../escape.mid")
	_assert(not bool(bad_path_res.get("ok", true)), "1.23 Path traversal rejected by set_active_custom_midi", bad_path_res)

	# 1.5 IslePentatonicBar quantizes to root_hz & stays outside MODAL_DEFS (<= 34)
	_assert(IsleUiRootScript.MODAL_DEFS.size() <= 34, "1.24 IsleUiRoot.MODAL_DEFS.size() <= 34", IsleUiRootScript.MODAL_DEFS.size())
	var penta_in_modals := IsleUiRootScript.MODAL_DEFS.has("pentatonic_bar")
	for mv in IsleUiRootScript.MODAL_DEFS.values():
		if mv is Array and (mv as Array).size() > 0 and String((mv as Array)[0]).find("isle_pentatonic_bar") >= 0:
			penta_in_modals = true
	_assert(not penta_in_modals, "1.25 IslePentatonicBar is strictly outside IsleUiRoot.MODAL_DEFS")

	var bar := IslePentatonicBarScript.new()
	root.add_child(bar)
	var emitted_hz := [0.0]
	var emitted_pos := [Vector3.ZERO]
	bar.note_played.connect(func(hz: float, pos: Vector3) -> void:
		emitted_hz[0] = hz
		emitted_pos[0] = pos
	)
	bar.open_for_instrument("piano", Vector3(3.0, 0.0, 4.0), "", 293.66, seq)
	_assert(absf(bar.get_key_hz(0) - 293.66) < 0.05, "1.26 Pentatonic key 0 matches root_hz (293.66 Hz)", bar.get_key_hz(0))
	_assert(absf(bar.get_key_hz(5) - 293.66 * 2.0) < 0.1, "1.27 Pentatonic key 5 is exact octave (+12 semitones)", bar.get_key_hz(5))
	seq.current_root_hz = 440.0
	var played_hz := bar.play_key(3) # +7 semitones above 440 Hz
	var exp_hz := 440.0 * pow(2.0, 7.0 / 12.0)
	_assert(absf(played_hz - exp_hz) < 0.25 and absf(emitted_hz[0] - exp_hz) < 0.25 and emitted_pos[0] == Vector3(3.0, 0.0, 4.0), "1.28 PentatonicBar quantizes play_key to sequencer root_hz and emits note_played", [played_hz, exp_hz, emitted_hz[0]])

	# 1.6 Regression: PentatonicBar touchscreen input, gramophone timbre & audio mute/spatial guards
	bar.set_anchors_preset(Control.PRESET_TOP_LEFT)
	bar.size = Vector2(660.0, 414.0)
	var kr1 := bar.get_key_rect(1)
	var touch_ev := InputEventScreenTouch.new()
	touch_ev.index = 0
	touch_ev.pressed = true
	touch_ev.position = kr1.position + kr1.size * 0.5
	emitted_hz[0] = 0.0
	bar._input(touch_ev)
	var exp_touch_hz := 440.0 * pow(2.0, 2.0 / 12.0)
	_assert(absf(emitted_hz[0] - exp_touch_hz) < 0.25, "1.28b PentatonicBar handles InputEventScreenTouch on mobile/Web", [emitted_hz[0], exp_touch_hz])

	var sfx_sc: Script = load("res://scripts/valley_toybox_sfx.gd") as Script
	var ui_theme_sc: Script = load("res://scripts/valley_pocket_ui_theme.gd") as Script
	var gramo_wav: AudioStreamWAV = sfx_sc.call("_get_or_build_pentatonic_gramophone_root_wav") as AudioStreamWAV
	var piano_wav: AudioStreamWAV = sfx_sc.call("_get_or_build_pentatonic_piano_root_wav") as AudioStreamWAV
	var max_pcm_s16 := 0
	if gramo_wav != null:
		var gpcm := gramo_wav.data
		for bi in range(0, gpcm.size(), 2):
			max_pcm_s16 = maxi(max_pcm_s16, absi(gpcm.decode_s16(bi)))
	_assert(gramo_wav != null and piano_wav != null and max_pcm_s16 >= 14000, "1.28c Pentatonic piano & gramophone root WAVs have clear audible amplitude (>= 14000/32767)", max_pcm_s16)

	var saved_allowed: int = int(ui_theme_sc.get("_sfx_audio_allowed"))
	var saved_amb_lv: String = String(ui_theme_sc.get("ambience_volume_level"))
	var saved_sfx_lv: String = String(ui_theme_sc.get("sfx_volume_level"))
	var saved_sfx_m: bool = bool(ui_theme_sc.get("sfx_muted"))
	ui_theme_sc.set("_sfx_audio_allowed", 1)
	ui_theme_sc.call("apply_bus_volume_levels", "off", "medium")
	ui_theme_sc.set("sfx_muted", false)
	var allow_amb_off: bool = bool(sfx_sc.call("_is_pentatonic_audio_allowed", bar, true))
	ui_theme_sc.call("apply_bus_volume_levels", "medium", "off")
	ui_theme_sc.set("sfx_muted", true)
	var allow_sfx_off: bool = bool(sfx_sc.call("_is_pentatonic_audio_allowed", bar, true))
	ui_theme_sc.call("apply_bus_volume_levels", "off", "off")
	ui_theme_sc.set("sfx_muted", true)
	var allow_both_off: bool = bool(sfx_sc.call("_is_pentatonic_audio_allowed", bar, true))
	ui_theme_sc.call("apply_bus_volume_levels", saved_amb_lv, saved_sfx_lv)
	ui_theme_sc.set("sfx_muted", saved_sfx_m)
	ui_theme_sc.set("_sfx_audio_allowed", saved_allowed)
	_assert(allow_amb_off and allow_sfx_off and not allow_both_off, "1.28d Direct player PentatonicBar plays unless BOTH Ambience and SFX are turned off", [allow_amb_off, allow_sfx_off, allow_both_off])

	bar.close_bar()
	bar.free()
	seq.free()
	_sections_done += 1


func _test_g5_habitats_decor_and_v8_roundtrip(k: IsleKernelScript, save_root: String, fixed_utc: int) -> void:
	print("-- 2. G5 Living Habitats, Sea Decoratability, Stow Guard, Decay Floors & v8 Save Roundtrip --")

	# 2.1 All 5 enclosures + cooler + cage + free single-critter auto-wrap
	var expected_enclosures := {
		"furn_aquarium_tabletop": ["aquarium", 3],
		"furn_aquarium_panorama": ["aquarium", 6],
		"furn_terrarium_dome": ["terrarium", 3],
		"furn_terrarium_conservatory": ["terrarium", 6],
		"furn_outdoor_koi_basin": ["koi_basin", 4],
		"furn_fish_cooler": ["cooler", 2],
		"furn_artisanal_bug_cage": ["cage", 2],
	}
	for eid in expected_enclosures.keys():
		var spec := IsleHabitatsScript.get_habitat_spec(String(eid), k.db)
		var exp: Array = expected_enclosures[eid] as Array
		_assert(bool(spec.get("is_habitat", false)) and not bool(spec.get("is_auto_wrap", true)) and String(spec.get("habitat_kind", "")) == String(exp[0]) and int(spec.get("habitat_cap", 0)) == int(exp[1]), "2.1 Enclosure spec for %s matches (%s, cap %d)" % [eid, exp[0], exp[1]], spec)

	var wrap_fish := IsleHabitatsScript.get_habitat_spec("fish_sea_bass", k.db)
	var wrap_bug := IsleHabitatsScript.get_habitat_spec("bug_common_butterfly", k.db)
	var wrap_sea := IsleHabitatsScript.get_habitat_spec("sea_scallop", k.db)
	_assert(bool(wrap_fish.get("is_auto_wrap", false)) and int(wrap_fish.get("habitat_cap", 0)) == 1 and String(wrap_fish.get("habitat_kind", "")) == "aquarium", "2.2 Single fish auto-wraps as free cap-1 aquarium", wrap_fish)
	_assert(bool(wrap_bug.get("is_auto_wrap", false)) and int(wrap_bug.get("habitat_cap", 0)) == 1 and String(wrap_bug.get("habitat_kind", "")) == "terrarium", "2.3 Single bug auto-wraps as free cap-1 terrarium", wrap_bug)
	_assert(bool(wrap_sea.get("is_auto_wrap", false)) and int(wrap_sea.get("habitat_cap", 0)) == 1 and String(wrap_sea.get("habitat_kind", "")) == "aquarium", "2.4 Single sea creature auto-wraps as free cap-1 aquarium", wrap_sea)

	# 2.2 Capacity-only cohabitation (freshwater + saltwater shark + sea creature coexist with ZERO salinity/predator errors!)
	var pano_meta := IsleHabitatsScript.init_habitat_meta("furn_aquarium_panorama", {}, k.db)
	var add1 := IsleHabitatsScript.add_occupant(pano_meta, "fish_golden_trout", "normal", {"cm": 42.0}, k.db)
	var add2 := IsleHabitatsScript.add_occupant(pano_meta, "fish_great_white_shark", "normal", {"cm": 450.0}, k.db)
	var add3 := IsleHabitatsScript.add_occupant(pano_meta, "sea_scallop", "classic", {"cm": 15.0}, k.db)
	_assert(bool(add1.get("ok", false)) and bool(add2.get("ok", false)) and bool(add3.get("ok", false)), "2.5 Freshwater trout + saltwater shark + sea scallop cohabit freely (zero salinity/predator rules)", [add1, add2, add3])
	var add_bug_bad := IsleHabitatsScript.add_occupant(pano_meta, "bug_common_butterfly", "", {}, k.db)
	_assert(not bool(add_bug_bad.get("ok", true)) and String(add_bug_bad.get("reason", "")) == "incompatible_critter", "2.6 Bug rejected from aquarium with incompatible_critter", add_bug_bad)

	var top_meta := IsleHabitatsScript.init_habitat_meta("furn_aquarium_tabletop", {}, k.db)
	for fi in range(3):
		var ar := IsleHabitatsScript.add_occupant(top_meta, "fish_sea_bass", "normal", {"idx": fi}, k.db)
		_assert(bool(ar.get("ok", false)), "2.7 Tabletop aquarium accepts occupant %d/3" % (fi + 1), ar)
	var over_cap := IsleHabitatsScript.add_occupant(top_meta, "fish_clownfish", "normal", {}, k.db)
	_assert(not bool(over_cap.get("ok", true)) and String(over_cap.get("reason", "")) == "habitat_full", "2.8 Tabletop aquarium enforces cap=3 with habitat_full", over_cap)

	# 2.3 "sea" allowed in IsleHome._is_decoratable_item & IsleInteriorDecorUi
	_assert(k.home._is_decoratable_item("sea_scallop", k.db) and k.home._is_decoratable_item("sea_grapes", k.db), "2.9 Sea creatures allowed in IsleHome._is_decoratable_item")
	var decor_ui := IsleInteriorDecorUiScript.new()
	decor_ui.db = k.db
	decor_ui.home = k.home
	decor_ui.pockets = k.pockets
	_assert(decor_ui._matches_shelf_filter("sea_scallop") and decor_ui._matches_shelf_filter("sea_wakame_kelp"), "2.10 Sea creatures allowed in IsleInteriorDecorUi._matches_shelf_filter")
	decor_ui.free()

	# 2.4 Active-runtime decay floors at activity_pct >= 25, cleanliness_pct >= 20 (non-lethal)
	var decay_meta := IsleHabitatsScript.init_habitat_meta("furn_terrarium_dome", {}, k.db)
	IsleHabitatsScript.add_occupant(decay_meta, "bug_common_butterfly", "", {}, k.db)
	var partial := IsleHabitatsScript.tick_active_runtime(decay_meta, 30.0)
	_assert(partial.changed and not partial.visible_changed, "Timer-only progress needs no visual update")
	var tick_r := IsleHabitatsScript.tick_active_runtime(decay_meta, 500000.0)
	_assert(tick_r.visible_changed and not IsleHabitatsScript.tick_active_runtime(decay_meta, 30.0).changed, "Decay visibly reaches the floor then stops")
	_assert(bool(tick_r.get("ok", false)) and int(decay_meta["activity_pct"]) == 25 and int(decay_meta["cleanliness_pct"]) == 20, "2.11 Active-runtime decay floors cleanly at activity>=25, cleanliness>=20", decay_meta)
	_assert((decay_meta["occupants"] as Array).size() == 1, "2.12 Non-lethal habitat decay NEVER kills or removes occupants")
	IsleHabitatsScript.feed(decay_meta, 25)
	IsleHabitatsScript.clean(decay_meta, 35)
	_assert(int(decay_meta["activity_pct"]) == 55 and int(decay_meta["cleanliness_pct"]) == 55, "2.13 feed() and clean() restore activity_pct and cleanliness_pct", decay_meta)
	IsleHabitatsScript.set_scape(decay_meta, {"flora": "pond_lotus", "hardscape": "moss_stone", "lighting": "moon_soft"})
	IsleHabitatsScript.toggle_light(decay_meta)
	_assert(not IsleHabitatsScript.is_light_on(decay_meta), "2.14 toggle_light switches habitat lighting off")
	IsleHabitatsScript.toggle_light(decay_meta)
	_assert(IsleHabitatsScript.is_light_on(decay_meta) and String((decay_meta["scape"] as Dictionary)["lighting"]) == "moon_soft", "2.15 Second toggle_light restores prior moon_soft lighting", decay_meta["scape"])

	# 2.5 Home stow rejected with "habitat_not_empty" while populated; succeeds once emptied
	var add_pano := k.pockets.add_item("furn_aquarium_panorama", 1)
	var pano_slot := -1
	for pi in range(k.pockets.slots.size()):
		if String((k.pockets.slots[pi] as Dictionary).get("id", "")) == "furn_aquarium_panorama":
			pano_slot = pi
			break
	var pl_hab: Dictionary = k.home.apply_interior_op({"kind": "place", "room_id": "main", "source": "pocket", "source_idx": pano_slot, "x2": 0, "z2": 0, "rot": 0}, k.pockets, k.db)
	_assert(bool(add_pano.get("ok", false)) and bool(pl_hab.get("ok", false)), "2.16 Placed furn_aquarium_panorama in main room", pl_hab)
	var hab_uid := String((pl_hab.get("placed", {}) as Dictionary).get("uid", ""))
	var placed_item := k.home.find_room_item("main", hab_uid)
	var hmeta: Dictionary = (placed_item.get("meta", {}) as Dictionary).duplicate(true)
	IsleHabitatsScript.add_occupant(hmeta, "fish_golden_trout", "normal", {"cm": 44.5}, k.db)
	IsleHabitatsScript.add_occupant(hmeta, "sea_scallop", "classic", {"cm": 14.0}, k.db)
	IsleHabitatsScript.set_scape(hmeta, {"flora": "sea_wakame_kelp", "hardscape": "coral_arch", "lighting": "warm_amber"})
	hmeta["activity_pct"] = 62
	hmeta["cleanliness_pct"] = 55
	k.home.update_room_item_meta("main", hab_uid, hmeta)
	k._tick_active_habitats(30.0)

	var stow_blocked: Dictionary = k.home.apply_interior_op({"kind": "stow", "room_id": "main", "uid": hab_uid}, k.pockets, k.db)
	_assert(not bool(stow_blocked.get("ok", true)) and String(stow_blocked.get("reason", "")) == "habitat_not_empty", "2.17 Stowing populated habitat rejected with reason='habitat_not_empty'", stow_blocked)

	# 2.6 IsleSave.CURRENT_VERSION == 8 disk save/reload roundtrip preserves embedded habitat meta!
	_assert(IsleSaveScript.CURRENT_VERSION == 9, "2.18 IsleSave.CURRENT_VERSION == 9", IsleSaveScript.CURRENT_VERSION)
	var save_op: Dictionary = k.session.commit_op("player", "habitat_roundtrip_save", func() -> Dictionary: return {"ok": true}, "", {}, false)
	_assert(bool(save_op.get("ok", false)), "2.19 Committed populated habitat to v8 save on disk", save_op)

	# Also test empty stow succeeds on a second habitat in-memory (without overwriting our saved v8 slot)
	k.pockets.add_item("furn_terrarium_dome", 1)
	var dome_slot := -1
	for si in range(k.pockets.slots.size()):
		if String((k.pockets.slots[si] as Dictionary).get("id", "")) == "furn_terrarium_dome":
			dome_slot = si
			break
	var pl_dome: Dictionary = k.home.apply_interior_op({"kind": "place", "room_id": "main", "source": "pocket", "source_idx": dome_slot, "x2": -4, "z2": -4, "rot": 0}, k.pockets, k.db)
	var dome_uid := String((pl_dome.get("placed", {}) as Dictionary).get("uid", ""))
	var st_empty: Dictionary = k.home.apply_interior_op({"kind": "stow", "room_id": "main", "uid": dome_uid}, k.pockets, k.db)
	_assert(bool(pl_dome.get("ok", false)) and bool(st_empty.get("ok", false)), "2.20 Empty habitat stows cleanly", [pl_dome, st_empty])

	# Reload from disk into a brand-new IsleKernel and verify embedded habitat meta survived v8 roundtrip!
	var k2 := IsleKernelScript.new()
	root.add_child(k2)
	var b2: Dictionary = k2.boot(
		null,
		PackedStringArray([
			"--isle-slot=hab_g35",
			"--isle-sim-utc=%d" % (fixed_utc + 86400),
			"--no-resident-gateway",
		]),
		save_root
	)
	_assert(bool(b2.get("ok", false)) and not k2.session.read_only, "2.21 Reloaded v8 save read-write cleanly", b2)
	var reloaded_hab := k2.home.find_room_item("main", hab_uid)
	var rmeta: Dictionary = reloaded_hab.get("meta", {}) as Dictionary
	var roccs: Array = rmeta.get("occupants", []) as Array
	var rscape: Dictionary = rmeta.get("scape", {}) as Dictionary
	_assert(roccs.size() == 2 and String((roccs[0] as Dictionary).get("id", "")) == "fish_golden_trout" and String((roccs[1] as Dictionary).get("id", "")) == "sea_scallop", "2.22 v8 roundtrip preserves habitat occupants intact", roccs)
	_assert(String(rscape.get("flora", "")) == "sea_wakame_kelp" and String(rscape.get("hardscape", "")) == "coral_arch" and int(rmeta.get("activity_pct", 0)) == 62 and int(rmeta.get("cleanliness_pct", 0)) == 55, "2.23 v8 roundtrip preserves habitat scape & activity/cleanliness meters", rmeta)
	_assert(rmeta.get("_act_tick_s") == 30 and rmeta.get("_cln_tick_s") == 30, "Offline day preserves both runtime counters")
	_test_habitat_ticks(k2, hab_uid, rmeta)
	_dispose_kernel(k2)
	_sections_done += 1


func _test_habitat_ticks(k: IsleKernelScript, uid: String, initial: Dictionary) -> void:
	k.set_process(false)
	var full := initial.duplicate(true)
	full.activity_pct = 100
	full.cleanliness_pct = 100
	full.erase("_act_tick_s")
	full.erase("_cln_tick_s")
	_assert(k.home.update_room_item_meta("main", uid, full), "Reset indoor meters")
	var bank := Vector2i(-1, -1)
	for z in IsleTileMapScript.HEIGHT:
		for x in IsleTileMapScript.WIDTH:
			if IsleFishingScript.is_valid_creel_bank_cell(k.tile_map, Vector2i(x, z)):
				bank = Vector2i(x, z)
				break
		if bank.x >= 0:
			break
	_assert(bank.x >= 0 and k.tile_map.add_placement({"id": "tank", "kind": "furniture", "item_id": "furn_aquarium_panorama", "cx": bank.x, "cz": bank.y, "meta": full}), "Place second habitat outdoors")
	var events := {"rollbacks": 0}
	k.session.world_rolled_back.connect(func(): events.rollbacks += 1)
	var start := k.session.world_revision
	paused = true
	k._tick_active_habitats(30.0)
	paused = false
	_assert(k.session.world_revision == start and k.home.find_room_item("main", uid).meta == full, "Paused simulation does not age habitats")
	var durations := []
	for i in 40:
		var before := Time.get_ticks_usec()
		k._tick_active_habitats(30.0)
		durations.append(Time.get_ticks_usec() - before)
		if i == 29:
			_assert(not k.home.find_room_item("main", uid).meta.has("_act_tick_s"), "Exact 900s clears activity remainder")
	durations.sort()
	print("Habitat 40 steps p50_us=%s p95_us=%s rollbacks=%d" % [durations[19], durations[37], events.rollbacks])
	for md in [k.home.find_room_item("main", uid).meta, k.tile_map.placements.tank.meta]:
		_assert(md.activity_pct == 99 and md.cleanliness_pct == 99 and md.get("_act_tick_s") == 300 and not md.has("_cln_tick_s"), "40 active steps accumulate to 99/99 and 300/0", md)
	_assert(k.session.world_revision == start + 40 and events.rollbacks == 0, "Timers commit once per active step")
	k._tick_active_habitats(500000.0)
	var at_floor := k.session.world_revision
	k._tick_active_habitats(30.0)
	_assert(k.session.world_revision == at_floor and events.rollbacks == 0, "Floored meters skip the transaction")
	k.tile_map.remove_placement("tank")
	_assert(IsleFishingScript.place_lake_creel(bank, k.tile_map, k.clock.get_current_day_key(), "creel").ok, "Arm test creel")
	k._tick_lake_creels(1200.0, false)
	var ready := k.session.world_revision
	k._tick_lake_creels(15.0, false)
	_assert(k.tile_map.placements.creel.meta.creel_state == "ready" and k.session.world_revision == ready and events.rollbacks == 0, "Ready creels skip the transaction")
	_sections_done += 1
