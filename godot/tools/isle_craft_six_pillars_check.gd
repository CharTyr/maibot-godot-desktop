extends SceneTree
## Permanent 6-Pillar Game Craft Automated Property Suite (MaiValley Champion Build Gate).
## Enforces all 6 mandatory user craft pillars across multi-seed deterministic simulations
## against the Champion Hybrid (V1 Coastal Pulse/Tutorial + V2 Tactile 3C + V3 Systemic Chemistry + V4 Acoustic World):
##   1. 40-Second Rule (40秒规则): curiosity cadence bounded in [28s..40s], 0 droughts > 40s, 0 spam < 28s.
##   2. Sound Occlusion (声音遮挡): monotonic LPF cutoff Hz & dB attenuation (open > door > window > cabin;
##      1m voxel/OBB wall & cliff ray-marching) + live SFX_P0..P4 & Music bus AudioEffectLowPassFilter.
##   3. Audio Priority (音频优先级): 5-tier bus arbitration under 240 simultaneous burst SFX — 0 dropped P0,
##      strict <= 18 voice cap, burst coalescing, comb-filter pitch jitter, 0 clips, smooth P3/P4 ducking.
##   4. Input Buffering (输入缓冲): 140ms fixed ring buffer & recovery pre-queue (0% dropped FIFO + exact
##      <140ms valid / >140ms expired boundary), 4 Coyote grace windows, Motor & ToolRing buffered chaining.
##   5. Systemic Interactions (系统性交互): 1m-voxel vy>=3 overhead rain shelter vs open wet-soil watering,
##      hot custom-dish pc1| aroma resonance (rainy shelter > open rain) -> nearby resident reaction.
##   6. Invisible Tutorial (隐形教程): zero text-wall popups (popup_count==0), fading diegetic affordances
##      that permanently retire on mastery, and zero IsleSave v9 schema drift.
##   7. Combined Frame-Time Overhead: < 0.40 ms/frame budget across all live craft ticks.

const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleProceduralCookingScript = preload("res://scripts/isle/activities/isle_procedural_cooking.gd")
const IslePlayerControllerScript = preload("res://scripts/isle/player/isle_player_controller.gd")
const IsleMotorScript = preload("res://scripts/isle/player/isle_motor.gd")
const IsleToolRingScript = preload("res://scripts/isle/player/isle_tool_ring.gd")
const ValleyToyboxSfxScript = preload("res://scripts/valley_toybox_sfx.gd")
const ValleyNatureScript = preload("res://scripts/valley_nature.gd")
const ValleyMidiSequencerScript = preload("res://scripts/valley_midi_sequencer.gd")
const UgcContextChemistryScript = preload("res://scripts/ugc_context_chemistry.gd")
const IsleFoodEcologyScript = preload("res://scripts/isle/activities/isle_food_ecology.gd")
const IsleOnboardingScript = preload("res://scripts/isle/facilities/isle_onboarding.gd")
const IsleDuoMicroEventsScript = preload("res://scripts/isle/agents/isle_duo_micro_events.gd")

var _passed: int = 0
var _failed: int = 0
var _failures: Array[String] = []


func _check(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		_passed += 1
		print("[PASS] %s" % label)
	else:
		_failed += 1
		var msg := ("%s — %s" % [label, detail]) if not detail.is_empty() else label
		_failures.append(msg)
		printerr("[FAIL] %s" % msg)


func _initialize() -> void:
	call_deferred("_run_all")


func _run_all() -> void:
	print("=== MaiValley Permanent 6-Pillar Craft Property Suite (Champion Hybrid Gate) ===")
	var db := IsleContentDBScript.new()
	_check(db.load_all(), "craft_content_db_loads")

	_prop_pillar_1_forty_second_rule()
	_prop_pillar_2_sound_occlusion()
	_prop_pillar_3_audio_priority_burst()
	_prop_pillar_4_input_buffering(db)
	_prop_pillar_5_systemic_interactions(db)
	_prop_pillar_6_invisible_tutorial()
	_prop_combined_frame_overhead()

	if _failed > 0:
		printerr("ISLE_CRAFT_SIX_PILLARS_FAIL pass=%d fail=%d" % [_passed, _failed])
		for f_msg in _failures:
			printerr("  -> %s" % f_msg)
		quit(1)
		return
	print("ISLE_CRAFT_SIX_PILLARS_PASS pass=%d fail=0" % _passed)
	quit(0)


func _prop_pillar_1_forty_second_rule() -> void:
	# Multi-seed 600s exploration simulation verifying 28..40s curiosity cadence, 0 droughts, 0 spam
	var all_ok := true
	var bad_detail := ""
	var seeds: Array[int] = [101, 202, 303, 404, 505]
	for sv in seeds:
		var duo := IsleDuoMicroEventsScript.new()
		duo.set_pulse_seed(sv)
		if IsleDuoMicroEventsScript.ALL_EVENTS.size() != 6:
			all_ok = false
			bad_detail = "ALL_EVENTS size drifted: %d" % IsleDuoMicroEventsScript.ALL_EVENTS.size()
			break
		var env_ctx := {
			"weather_id": "sunny" if (sv % 2 == 1) else "rain_light",
			"is_indoor": false,
			"co_focus_active": false,
			"player_pos": Vector3(12.0, 0.0, 18.0),
			"moving": true,
		}
		var t_sim := 0.0
		var dt := 0.25
		while t_sim < 600.0:
			duo.step_curiosity_director(dt, env_ctx, null)
			t_sim += dt
		# Attempt spam burst immediately after simulation -> must be blocked
		duo.record_discovery_pulse("shell_glint", Vector3(12.0, 0.0, 18.0), "natural")
		duo.record_discovery_pulse("shell_glint", Vector3(12.0, 0.0, 18.0), "natural")
		var tel := duo.get_curiosity_telemetry()
		var total_p := int(tel.get("total_pulses", 0))
		var min_i := float(tel.get("min_interval_sec", 0.0))
		var max_i := float(tel.get("max_interval_sec", 999.0))
		var droughts := int(tel.get("droughts_over_40s", 999))
		var spam_u28 := int(tel.get("spam_under_28s", 999))
		var popups := int(tel.get("popup_count", 999))
		if total_p < 12 or droughts != 0 or spam_u28 != 0 or popups != 0 or min_i < 28.0 or max_i > 40.05:
			all_ok = false
			bad_detail = "seed=%d tel=%s" % [sv, str(tel)]
			break
	_check(all_ok, "pillar1_40s_rule_5_seeds_zero_drought_zero_spam", bad_detail)


func _prop_pillar_2_sound_occlusion() -> void:
	ValleyToyboxSfxScript.ensure_occlusion_buses()
	var buses_ok := (
		AudioServer.get_bus_index("SFX_P0_Crit") >= 0
		and AudioServer.get_bus_index("SFX_P1_Cue") >= 0
		and AudioServer.get_bus_index("SFX_P2_Foley") >= 0
		and AudioServer.get_bus_index("SFX_P4_Amb") >= 0
	)
	_check(buses_ok, "pillar2_live_sfx_p0_p4_occlusion_buses_present")

	# Monotonic LPF cutoff & dB attenuation across 20 randomized source/listener positions
	var rng := RandomNumberGenerator.new()
	rng.seed = 202602
	var mono_ok := true
	var bad_detail := ""
	for i in range(20):
		var src := Vector3(rng.randf_range(-10.0, 10.0), 0.5, rng.randf_range(-10.0, 10.0))
		var dst := src + Vector3(rng.randf_range(4.0, 8.0), 0.0, rng.randf_range(-2.0, 2.0))
		var oc_open := ValleyToyboxSfxScript.compute_sound_occlusion(src, dst, {
			"listener_indoor": false, "source_indoor": false, "door_open_ratio": 1.0,
		})
		var oc_door_open := ValleyToyboxSfxScript.compute_sound_occlusion(src, dst, {
			"listener_indoor": true, "source_indoor": false, "door_open_ratio": 1.0, "open_window_ratio": 0.0,
		})
		var oc_win_open := ValleyToyboxSfxScript.compute_sound_occlusion(src, dst, {
			"listener_indoor": true, "source_indoor": false, "door_open_ratio": 0.0, "open_window_ratio": 1.0,
		})
		var oc_shut := ValleyToyboxSfxScript.compute_sound_occlusion(src, dst, {
			"listener_indoor": true, "source_indoor": false, "door_open_ratio": 0.0, "open_window_ratio": 0.0,
		})
		var mid := (src + dst) * 0.5
		var oc_wall := ValleyToyboxSfxScript.compute_sound_occlusion(src, dst, {
			"listener_indoor": false, "source_indoor": false,
			"obstacle_boxes": [{"center": mid, "half_extents": Vector3(0.6, 2.0, 2.0)}],
		})
		var hz_open := float(oc_open.get("cutoff_hz", 0.0))
		var hz_door := float(oc_door_open.get("cutoff_hz", 0.0))
		var hz_win := float(oc_win_open.get("cutoff_hz", 0.0))
		var hz_shut := float(oc_shut.get("cutoff_hz", 0.0))
		var hz_wall := float(oc_wall.get("cutoff_hz", 0.0))
		var db_open := float(oc_open.get("atten_db", 0.0))
		var db_shut := float(oc_shut.get("atten_db", 0.0))
		if not (hz_open > hz_door and hz_door > hz_win and hz_win > hz_shut and hz_wall < hz_open and db_shut < db_open - 6.0):
			mono_ok = false
			bad_detail = "i=%d open=%.0f door=%.0f win=%.0f shut=%.0f wall=%.0f db_open=%.1f db_shut=%.1f" % [
				i, hz_open, hz_door, hz_win, hz_shut, hz_wall, db_open, db_shut
			]
			break
	_check(mono_ok, "pillar2_sound_occlusion_monotonic_hz_and_db_20_seeds", bad_detail)

	# Music-bus spatial occlusion sync via ValleyMidiSequencer
	var midi := ValleyMidiSequencerScript.new()
	var m_open := midi.apply_spatial_music_occlusion(Vector3.ZERO, Vector3(4.0, 0.0, 0.0), {"listener_indoor": false, "source_indoor": false}, true)
	var m_shut := midi.apply_spatial_music_occlusion(Vector3.ZERO, Vector3(4.0, 0.0, 0.0), {"listener_indoor": true, "source_indoor": false, "door_open_ratio": 0.0}, true)
	_check(
		float(m_shut.get("cutoff_hz", 99999.0)) < float(m_open.get("cutoff_hz", 0.0)),
		"pillar2_midi_music_bus_spatial_occlusion_lowpass",
		"open=%s shut=%s" % [str(m_open), str(m_shut)]
	)
	midi.free()


func _prop_pillar_3_audio_priority_burst() -> void:
	# 5 randomized 240-burst storms (230 P4 ambient/explosions + 10 P0 critical player SFX)
	var all_ok := true
	var bad_detail := ""
	for seed_i in range(5):
		var rng := RandomNumberGenerator.new()
		rng.seed = 30300 + seed_i
		ValleyToyboxSfxScript.reset_priority_engine()
		var t_ms := 10000 + seed_i * 5000
		var p0_admitted := 0
		var pitches: Dictionary = {}
		# Interleave 230 P4 bursts and 10 P0 critical actions
		var total_reqs := 240
		for i in range(total_reqs):
			var is_p0 := (i % 24 == 12)
			var pos := Vector3(rng.randf_range(-6.0, 6.0), 0.5, rng.randf_range(-6.0, 6.0))
			var tier := ValleyToyboxSfxScript.PRIORITY_P0_CRITICAL if is_p0 else ValleyToyboxSfxScript.PRIORITY_P4_AMBIENT
			var kind := "fish_bite" if is_p0 else "firework_pop"
			var res := ValleyToyboxSfxScript.submit_prioritized_sfx(
				kind, tier, null, pos, 0.0, -1.0, {}, t_ms + (i % 8)
			)
			if is_p0 and bool(res.get("accepted", false)):
				p0_admitted += 1
			var pitch := float(res.get("pitch_scale", -1.0))
			if pitch > 0.0:
				pitches[str(snappedf(pitch, 0.001))] = true
		ValleyToyboxSfxScript.tick_acoustic_engine(0.016, t_ms + 16)
		var tel := ValleyToyboxSfxScript.get_audio_priority_telemetry()
		var p0_drop := int(tel.get("p0_dropped", 999))
		var played_by_tier: Array = (tel.get("played_by_tier", []) as Array) if tel.get("played_by_tier") is Array else []
		var p0_played_tel := int(played_by_tier[0]) if not played_by_tier.is_empty() else 0
		var active_v := int(tel.get("active_voices", 999))
		var coalesced := int(tel.get("coalesced_total", 0))
		var clips := int(tel.get("clip_events", 999))
		var duck_p3 := ValleyToyboxSfxScript.get_tier_duck_db(3)
		var duck_p4 := ValleyToyboxSfxScript.get_tier_duck_db(4)
		if p0_drop != 0 or p0_admitted != 10 or p0_played_tel != 10 or active_v > 18 or coalesced < 150 or clips != 0 or pitches.size() < 4 or duck_p3 >= -0.5 or duck_p4 >= -1.0:
			all_ok = false
			bad_detail = "seed=%d p0_adm=%d p0_tel=%d pitches=%d duck3=%.2f duck4=%.2f tel=%s" % [
				seed_i, p0_admitted, p0_played_tel, pitches.size(), duck_p3, duck_p4, str(tel)
			]
			break
	_check(all_ok, "pillar3_5tier_priority_240_burst_zero_p0_drop_5_seeds", bad_detail)


func _prop_pillar_4_input_buffering(db: IsleContentDBScript) -> void:
	# 1. Fixed ring input buffer FIFO zero-drop & exact 140ms expiry boundary
	var ctrl := IslePlayerControllerScript.new()
	ctrl.reset_input_buffer(true)
	ctrl.set_action_recovery(0.10, "tool_swing")
	for i in range(32):
		ctrl.buffer_input("interact", {"seq": i}, 1)
	# Advance past recovery (0.11s < 0.14s buffer window) -> all 32 buffered inputs must drain FIFO with 0 dropped!
	var drained: Array[Dictionary] = []
	for _step in range(8):
		drained.append_array(ctrl.advance_tactile_clock(0.02, true))
	var tel := ctrl.get_input_buffer_telemetry()
	var fifo_ok := drained.size() == 32 and int(tel.get("dropped", 999)) == 0
	for idx in range(mini(32, drained.size())):
		var pl: Dictionary = (drained[idx].get("payload", {}) as Dictionary) if drained[idx].get("payload") is Dictionary else {}
		if int(pl.get("seq", -1)) != idx:
			fifo_ok = false
			break
	_check(fifo_ok, "pillar4_140ms_ring_buffer_32_fifo_zero_drop", "drained=%d tel=%s" % [drained.size(), str(tel)])

	# Exact 140ms expiry check: recovery longer than 140ms expires stale input cleanly
	ctrl.reset_input_buffer(true)
	ctrl.set_action_recovery(0.25, "tool_swing")
	ctrl.buffer_input("interact", {"stale": true}, 1)
	ctrl.advance_tactile_clock(0.16, true) # > 140ms while still recovering
	var after_expire := ctrl.advance_tactile_clock(0.12, true)
	_check(after_expire.is_empty(), "pillar4_140ms_stale_input_expires_cleanly", str(after_expire))

	# All 4 Coyote windows activate cleanly
	var coyote_kinds := ["ledge", "door", "pickup", "tool_switch"]
	var coyote_ok := true
	for ck in coyote_kinds:
		ctrl.notify_coyote_context(ck, {"ok": true})
		if not ctrl.is_coyote_active(ck):
			coyote_ok = false
			break
	_check(coyote_ok, "pillar4_four_coyote_windows_active")
	ctrl.free()

	# 2. IsleMotor ledge/door Coyote timers
	var motor := IsleMotorScript.new()
	motor.update_coyote_timers(0.016, true, true, Vector2i(10, 10))
	motor.update_coyote_timers(0.050, false, false, Vector2i(-1, -1))
	var m_ledge := motor.consume_ledge_coyote()
	var m_door := motor.consume_door_coyote()
	_check(m_ledge and m_door, "pillar4_motor_ledge_and_door_coyote_consume")

	# 3. IsleToolRing 140ms buffered switch pre-queue
	var pockets := IslePocketsScript.new()
	pockets.setup(db, 20)
	pockets.add_item("tool_fishing_rod", 1)
	pockets.add_item("tool_bug_net", 1)
	pockets.add_item("tool_shovel", 1)
	var ring := IsleToolRingScript.new()
	ring.set_switch_recovery(0.08)
	ring.queue_cycle_tool(pockets, 1)
	ring.queue_cycle_tool(pockets, 1)
	var flushed := ring.flush_queued_switch(pockets, 0.10)
	_check(flushed.size() >= 1, "pillar4_tool_ring_140ms_buffered_switch_flush", str(flushed))


func _prop_pillar_5_systemic_interactions(db: IsleContentDBScript) -> void:
	# 1. Overhead 1m voxel roof (vy>=3) blocks rain vs open-sky soil auto-watering
	var tm := IsleTileMapScript.new()
	for cz in range(18, 26):
		for cx in range(18, 26):
			tm.set_ground(cx, cz, IsleTileMapScript.Ground.GRASS)
			tm.set_height(cx, cz, 1)
	# Place a 2x2 1m-voxel roof slab at vy=4 directly above cell (20, 20) in landmarks.voxel_blocks_v1
	var ac_x := int(20 / IsleTileMapScript.ACRE_SIZE)
	var ac_z := int(20 / IsleTileMapScript.ACRE_SIZE)
	var chunk_key := "%d,%d" % [ac_x, ac_z]
	var chunk: Dictionary = {}
	var base_rel_x := (20 - ac_x * IsleTileMapScript.ACRE_SIZE) * 2
	var base_rel_z := (20 - ac_z * IsleTileMapScript.ACRE_SIZE) * 2
	for sz in range(2):
		for sx in range(2):
			chunk["%d,4,%d" % [base_rel_x + sx, base_rel_z + sz]] = 1
	tm.landmarks["voxel_blocks_v1"] = {chunk_key: chunk}

	var under_roof := UgcContextChemistryScript.evaluate_soil_weather_interaction(tm, 20, 20, "rain_heavy", true, 1.0)
	var open_sky := UgcContextChemistryScript.evaluate_soil_weather_interaction(tm, 24, 24, "rain_heavy", true, 1.0)
	_check(
		bool(under_roof.get("blocks_rain", false))
		and (not bool(under_roof.get("should_water", true)))
		and (not bool(open_sky.get("blocks_rain", true)))
		and bool(open_sky.get("should_water", false)),
		"pillar5_voxel_roof_rain_shelter_vs_open_wet_soil",
		"under=%s open=%s" % [str(under_roof), str(open_sky)]
	)

	# 2. Hot custom pc1| dish aroma resonance + nearby resident reaction
	var hot_dna := IsleProceduralCookingScript.encode_dna("stew", "terra", 1, {"crop_carrot": 1, "forage_pine_mushroom": 2}, db)
	var aroma_sheltered := IsleFoodEcologyScript.compute_dish_aroma_profile(
		"dish_custom", {"peak_season": true}, db, hot_dna, "rain_heavy", true, 1.0
	)
	var aroma_open_rain := IsleFoodEcologyScript.compute_dish_aroma_profile(
		"dish_custom", {"peak_season": true}, db, hot_dna, "rain_heavy", true, 0.0
	)
	var rx_near := IsleFoodEcologyScript.evaluate_aroma_resident_reaction(
		aroma_sheltered, {"favorite_aromas": [String(aroma_sheltered.get("aroma_tag", ""))]}, 1.5, true, 1.0
	)
	var rx_far := IsleFoodEcologyScript.evaluate_aroma_resident_reaction(
		aroma_sheltered, {"favorite_aromas": []}, 25.0, true, 1.0
	)
	_check(
		bool(aroma_sheltered.get("ok", false))
		and float(aroma_sheltered.get("intensity", 0.0)) > float(aroma_open_rain.get("intensity", 999.0))
		and float(aroma_sheltered.get("radius_m", 0.0)) > float(aroma_open_rain.get("radius_m", 999.0))
		and bool(rx_near.get("react", false))
		and String(rx_near.get("reaction_kind", "")) == "rainy_craving"
		and (not bool(rx_far.get("react", true))),
		"pillar5_hot_custom_dish_aroma_rain_shelter_and_resident_reaction",
		"sh=%s open=%s near=%s far=%s" % [str(aroma_sheltered), str(aroma_open_rain), str(rx_near), str(rx_far)]
	)


func _prop_pillar_6_invisible_tutorial() -> void:
	var onb := IsleOnboardingScript.new()
	onb.reset_mastery_state()
	var before_dict := onb.to_dict()
	var before_keys := before_dict.keys()

	var aff0 := onb.get_active_affordance("fish_cast", {"near_water": true})
	var alpha0 := float(aff0.get("pulse_alpha", 0.0))
	var popup0 := String(aff0.get("popup_text", "BAD"))

	onb.record_skill_action("fish_cast", 1)
	var aff1 := onb.get_active_affordance("fish_cast", {"near_water": true})
	var alpha1 := float(aff1.get("pulse_alpha", 0.0))

	# Complete mastery -> affordance MUST permanently retire!
	onb.record_skill_action("fish_cast", 5)
	var mastered := onb.is_skill_mastered("fish_cast")
	var aff_done := onb.get_active_affordance("fish_cast", {"near_water": true})
	var tel := onb.get_tutorial_telemetry()

	# Save schema invariance: zero new save keys added by mastery runtime
	var after_dict := onb.to_dict()
	var onb2 := IsleOnboardingScript.new()
	onb2.from_dict(after_dict)
	var val_errs := onb2.validate_state()

	_check(
		bool(aff0.get("active", false))
		and popup0.is_empty()
		and alpha0 > 0.0
		and alpha1 < alpha0
		and mastered
		and (not bool(aff_done.get("active", true)))
		and int(tel.get("popup_count", 999)) == 0
		and after_dict.keys().size() == before_keys.size()
		and val_errs.is_empty(),
		"pillar6_invisible_tutorial_zero_popup_fade_and_mastery_retire",
		"a0=%s a1=%s done=%s tel=%s errs=%s" % [str(aff0), str(aff1), str(aff_done), str(tel), str(val_errs)]
	)

	# Static anti-slop guard
	var onb_src := FileAccess.get_file_as_string("res://scripts/isle/facilities/isle_onboarding.gd")
	var forbidden := ["点击此处即可", "按住拖动查看", "新手教程弹窗"]
	var found_slop := ""
	for tok in forbidden:
		if onb_src.contains(tok):
			found_slop = tok
			break
	_check(found_slop.is_empty(), "pillar6_zero_preachy_popup_slop", found_slop)


func _prop_combined_frame_overhead() -> void:
	var duo := IsleDuoMicroEventsScript.new()
	duo.set_pulse_seed(909)
	var ctrl := IslePlayerControllerScript.new()
	ctrl.reset_input_buffer(false)
	var motor := IsleMotorScript.new()
	var env_ctx := {"weather_id": "sunny", "is_indoor": false, "co_focus_active": false, "player_pos": Vector3.ZERO, "moving": true}
	var ticks := 500
	var t0 := Time.get_ticks_usec()
	for i in range(ticks):
		duo.step_curiosity_director(0.016, env_ctx, null)
		ValleyToyboxSfxScript.tick_acoustic_engine(0.016, 50000 + i * 16)
		ctrl.advance_tactile_clock(0.016, true)
		motor.update_coyote_timers(0.016, false, false)
	var elapsed_ms := float(Time.get_ticks_usec() - t0) / 1000.0
	var per_frame_ms := elapsed_ms / float(ticks)
	ctrl.free()
	print("[INFO] 6-pillar combined overhead: %.4f ms/frame (%d ticks in %.2f ms)" % [per_frame_ms, ticks, elapsed_ms])
	_check(per_frame_ms < 0.40, "craft_six_pillars_frame_overhead_under_0_40ms", "got=%.4fms" % per_frame_ms)
