extends SceneTree
## M6 Headless Verification Part 2 (Hardened v2):
## - P1-04 Non-Saturday (Wednesday) 3★ Debut Full Live Lifecycle (64-step playback keeps Xian & stage alive, settles atomically ONLY at end!)
## - P1-05 Same-Day Clock Rollback Guard (Sat 22:00 observed -> rolled back to Sat 19:00 STILL rejected everywhere including Gateway!)
## - P2-03 Mystery Island Departure stops live concert & Return in same window rebuilds stage cleanly
## - P2-04 Selected Vinyl Priority Registration, Duplicate Rejection, Unknown Song Rejection & Home-Only Jukebox Playback
## - P1-02 Real Wall-Item HHA Bonus (0/1/3/4 wall items via real `home.apply_interior_op`, NO manual `layer` injection!)
## - 100% REAL Canonical Non-Overlapping Furniture via `home.apply_interior_op` achieving S-Rank >= 150,000
## - Genuine Saturday 04:59 -> Sunday 05:00 `check_and_apply_day_rollover()` HHA Sunday Evaluation & 7-Trophy Ladder
## - P1-06 Corrupt Jukebox / Skipped-Tier Trophy / Designer-App-Mismatch Validation Rejection
## - Dual-Res (1320x828 & 540x360) Zero-Overflow UI Gate for `IsleConcertModal` & `IsleHomeModal` 3rd Tab ("hha").

const IsleKernelScript = preload("res://scripts/isle/core/isle_kernel.gd")
const IsleClockScript = preload("res://scripts/isle/world/isle_clock.gd")
const IsleHomeScript = preload("res://scripts/isle/facilities/isle_home.gd")
const IsleHomeEvalScript = preload("res://scripts/isle/meta/isle_home_eval.gd")
const IsleConcertScript = preload("res://scripts/isle/facilities/isle_concert.gd")
const IsleRoomLayoutScript = preload("res://scripts/isle/world/isle_room_layout.gd")
const IsleConcertModalScript = preload("res://scripts/isle/ui/isle_concert_modal.gd")
const IsleHomeModalScript = preload("res://scripts/isle/ui/isle_home_modal.gd")

var _pass: int = 0
var _fail: int = 0


func _assert(cond: bool, msg: String) -> void:
	if cond:
		_pass += 1
	else:
		_fail += 1
		printerr("  [FAIL] %s" % msg)


func _init() -> void:
	call_deferred("_run")


func _find_next_weekday_dk(start_dk: int, target_wd: int) -> int:
	var dk := start_dk
	for _i in range(14):
		if IsleClockScript.get_game_day_weekday(dk) == target_wd:
			return dk
		dk += 1
	return start_dk


func _set_sim_local_unix(clock: Variant, local_unix: int, sync_hw: bool = false) -> void:
	clock.sim_now_utc_override = local_unix - int(clock.timezone_offset_sec)
	clock.fixed_offset_sec = 0
	if sync_hw:
		var dk: int = clock.get_current_day_key()
		clock.last_day_key = dk
		clock.high_water_day_key = maxi(clock.high_water_day_key, dk)
		var eff: int = clock.get_effective_utc_sec()
		clock.last_observed_utc_sec = eff
		clock.high_water_utc_sec = maxi(clock.high_water_utc_sec, eff)


func _place_real_item(kernel: Node, room_id: String, item_id: String, pref_x2: int = -999, pref_z2: int = -999, rot: int = 0) -> Dictionary:
	## Strictly places a REAL canonical item from pockets using `home.apply_interior_op` (ZERO fake fields, ZERO overlap!).
	var slot: int = -1
	for ei in range(kernel.pockets.slots.size()):
		if kernel.pockets.get_slot(ei).is_empty():
			slot = ei
			break
	if slot < 0:
		kernel.pockets.slots[0] = {}
		slot = 0
	var ar: Dictionary = kernel.pockets.add_item(item_id, 1)
	if not bool(ar.get("ok", false)):
		return {"ok": false, "reason": "pocket_add_failed"}
	slot = -1
	for i in range(kernel.pockets.slots.size()):
		if String(kernel.pockets.get_slot(i).get("id", "")) == item_id:
			slot = i
			break
	if slot < 0:
		return {"ok": false, "reason": "slot_not_found"}

	var mask_info: Dictionary = kernel.home.get_room_mask_info(room_id)
	var r_items: Array = (kernel.home.rooms[room_id] as Dictionary).get("items", []) as Array
	if pref_x2 > -900 and pref_z2 > -900:
		var res_p: Dictionary = kernel.home.apply_interior_op({"kind": "place", "room_id": room_id, "source": "pocket", "source_idx": slot, "x2": pref_x2, "z2": pref_z2, "rot": rot}, kernel.pockets, kernel.db)
		if bool(res_p.get("ok", false)):
			return res_p
		kernel.pockets.remove_slot(slot, 1)
		return res_p

	var ox := int(mask_info["ox"])
	var oz := int(mask_info["oz"])
	var mw := int(mask_info["w"])
	var mh := int(mask_info["h"])
	for z2 in range(oz, oz + mh):
		for x2 in range(ox, ox + mw):
			var chk := IsleRoomLayoutScript.can_place(r_items, mask_info, item_id, x2, z2, rot, kernel.db)
			if bool(chk.get("ok", false)):
				return kernel.home.apply_interior_op({"kind": "place", "room_id": room_id, "source": "pocket", "source_idx": slot, "x2": x2, "z2": z2, "rot": rot}, kernel.pockets, kernel.db)
	kernel.pockets.remove_slot(slot, 1)
	return {"ok": false, "reason": "no_free_space"}


func _run() -> void:
	print("=== MaiValley ACNH M6 Concert, Jukebox, HHA Feng Shui & 7-Trophy Check (v2) ===")
	var tmp_root := "user://isle_m6_hha_test_%d_%d" % [int(Time.get_unix_time_from_system()), OS.get_process_id()]
	var kernel := IsleKernelScript.new()
	root.add_child(kernel)
	var bres := kernel.boot(null, PackedStringArray(["--isle-skip-onboarding", "--no-resident-gateway", "--isle-slot=m6_h1", "--isle-seed=20260602"]), tmp_root)
	_assert(bool(bres.get("ok", false)), "Kernel boots cleanly for M6 HHA & concert check")
	if not bool(bres.get("ok", false)):
		_finish(kernel)
		return

	# =========================================================================
	# PART A: P1-04 Non-Saturday (Wednesday) Debut Full Live 64-Step Lifecycle!
	# =========================================================================
	var base_dk := kernel.clock.get_current_day_key()
	var wed_dk := _find_next_weekday_dk(base_dk, 3)
	var sat_dk := _find_next_weekday_dk(wed_dk + 1, 6)

	_assert(not kernel.concert.unlocked, "Concert starts locked on 1★ island")
	_assert(not kernel.concert.is_xian_on_plaza(sat_dk, sat_dk, 20), "Xian does NOT appear before 3★ unlock")

	# Move cleanly to Wednesday 14:00 & unlock 3★ debut!
	_set_sim_local_unix(kernel.clock, wed_dk * 86400 + 14 * 3600, true)
	kernel.concert.unlock_from_3star()
	_assert(kernel.concert.unlocked and kernel.concert.debut_pending, "3★ unlocks concert with debut_pending")
	_assert(kernel._get_visitors_today_ids().has("musician_xian"), "P1-04: Xian appears on plaza on Wednesday for 3★ debut")

	# Start live Wednesday debut concert (finish_immediately = false) -> MUST NOT prematurely settle!
	var live_start := kernel.perform_concert_op("title", "song_03", false)
	_assert(bool(live_start.get("ok", false)) and bool(live_start.get("performing", false)), "P1-04: Non-Saturday debut starts live 64-step performance")
	_assert(String(live_start.get("song_id", "")) == "song_01", "P1-04: Debut plays signature theme song_01")
	_assert(not kernel.concert.debut_played and kernel.concert.debut_pending, "P1-04: debut_played remains false while live song is still playing")
	_assert(not kernel.island_eval.island_designer_unlocked and kernel.pockets.count_item("music_song_01") == 0, "P1-04: Vinyl & Designer App NOT granted before final note")
	_assert(kernel._get_visitors_today_ids().has("musician_xian"), "P1-04: Xian remains on plaza during Wednesday debut playback")
	var mid_dup := kernel.perform_concert_op("title", "song_02", false)
	_assert(not bool(mid_dup.get("ok", false)) and String(mid_dup.get("reason", "")) == "concert_already_performing", "P1-04: Rejects overlapping concert request while performing")

	# Tick all 64 steps through real _tick_m6_outdoor_runtime() -> atomically settles on step 64!
	var step_dt := 60.0 / maxf(60.0, kernel._live_song_bpm) * 0.5 + 0.005
	for _st in range(64):
		kernel._tick_m6_outdoor_runtime(step_dt, Vector2i(50, 50), false)
	_assert(kernel._live_song_steps_left == 0 and kernel.concert.debut_played and not kernel.concert.debut_pending, "P1-04: Step 64 automatically settles debut concert")
	_assert(kernel.pockets.count_item("music_song_01") == 1, "P1-04: Debut vinyl music_song_01 delivered upon final note")
	_assert(kernel.island_eval.island_designer_unlocked and kernel.onboarding.is_app_unlocked("designer"), "P1-04: Designer flag & phone app unlocked atomically on final note")
	_assert(kernel._get_visitors_today_ids().has("musician_xian"), "P1-04: Xian remains warmly on plaza for rest of Wednesday debut day")
	_assert(not kernel.concert.is_xian_on_plaza(wed_dk + 1, wed_dk + 1, 20), "Xian departs on Thursday after Wednesday debut day")

	# =========================================================================
	# PART B: Saturday Routine Window, P1-05 Same-Day Rollback & P2-03 Mystery Tour!
	# =========================================================================
	_set_sim_local_unix(kernel.clock, sat_dk * 86400 + 20 * 3600, true)
	_assert(kernel.concert.is_xian_on_plaza(sat_dk, sat_dk, 14), "Xian tuning on plaza Saturday 14:00")
	_assert(not kernel.concert.is_concert_window_open(sat_dk, sat_dk, 14), "Song requests closed before 18:00 on Saturday")
	_assert(kernel.concert.is_concert_window_open(sat_dk, sat_dk, 18), "Song requests open at Saturday 18:00")

	# Same-week Saturday encore -> plays song_05 cleanly, ZERO duplicate vinyl (already got song_01 this week!)
	var encore_r := kernel.perform_concert_op("title", "song_05", true)
	_assert(bool(encore_r.get("ok", false)) and String(encore_r.get("song_id", "")) == "song_05", "Saturday encore plays requested song_05")
	_assert(not bool(encore_r.get("record_granted", true)) and kernel.pockets.count_item("music_song_05") == 0, "Same-week encore grants ZERO extra vinyl")

	# P1-05: Same-day clock rollback! Observe Sat 22:00 -> roll back to Sat 19:00 (SAME day_key!)
	_set_sim_local_unix(kernel.clock, sat_dk * 86400 + 22 * 3600, true)
	kernel.clock.observe_now()
	_set_sim_local_unix(kernel.clock, sat_dk * 86400 + 19 * 3600, false)
	kernel._guard_clock_before_economic_op() # Simulates guard resetting last_observed_utc_sec!
	_assert(kernel.clock.is_clock_rolled_back(), "P1-05: Clock STILL detects same-day rollback after _guard_clock_before_economic_op()")
	var same_day_rb := kernel.perform_concert_op("title", "song_04", true)
	_assert(not bool(same_day_rb.get("ok", false)) and String(same_day_rb.get("reason", "")) == "clock_rolled_back", "P1-05: Same-day rollback Sat 22:00 -> Sat 19:00 strictly rejects concert request")
	var obs_rb_root: Dictionary = kernel.resident_gateway._handle_observe("clover")
	var obs_rb: Dictionary = obs_rb_root.get("isle", {}) as Dictionary
	_assert(not bool(obs_rb.get("concert_tonight", true)) and not (obs_rb.get("visitors_today", []) as Array).has("musician_xian"), "P1-05: Gateway observe hides concert_tonight & musician_xian during same-day rollback")

	# Restore forward to next week Saturday 20:00 + FULL POCKETS -> vinyl delivered safely to Mailbox!
	var next_sat_dk := sat_dk + 7
	_set_sim_local_unix(kernel.clock, next_sat_dk * 86400 + 20 * 3600, true)
	for si in range(kernel.pockets.slots.size()):
		if kernel.pockets.get_slot(si).is_empty():
			kernel.pockets.add_item("furn_desk_lamp", 1)
	_assert(not kernel.pockets.can_add("music_song_02", 1), "Pockets completely full before full-pocket concert test")
	var mail_before := kernel.mailbox.letters.size()
	var full_r := kernel.perform_concert_op("title", "song_02", true)
	_assert(bool(full_r.get("ok", false)) and bool(full_r.get("record_granted", false)) and String(full_r.get("delivered_to", "")) == "mailbox", "Full-pocket concert safely mails vinyl to mailbox")
	_assert(kernel.mailbox.letters.size() == mail_before + 1, "Mailbox received vinyl attachment letter")

	# P1-04: Random/mood concert locks the EXACT played song_id even if day_key advances before finish_live_concert_op()!
	var rand_sat_dk := next_sat_dk + 7
	_set_sim_local_unix(kernel.clock, rand_sat_dk * 86400 + 23 * 3600 + 58 * 60, true)
	var rand_start := kernel.perform_concert_op("mood", "random", false)
	var locked_rand_sid := String(rand_start.get("song_id", ""))
	_assert(bool(rand_start.get("ok", false)) and not locked_rand_sid.is_empty(), "P1-04: Random mood concert locks song_id '%s' before playback" % locked_rand_sid)
	# Advance into next game-day (Sunday 05:05) so a re-roll on cur_dk would produce a DIFFERENT song!
	_set_sim_local_unix(kernel.clock, (rand_sat_dk + 1) * 86400 + 5 * 3600 + 5 * 60, true)
	var rand_end := kernel.finish_live_concert_op()
	_assert(bool(rand_end.get("ok", false)) and String(rand_end.get("song_id", "")) == locked_rand_sid and String(rand_end.get("record_id", "")) == "music_%s" % locked_rand_sid, "P1-04: finish_live_concert_op() settles the EXACT locked random song_id across day rollover")
	# Restore to next_sat_dk+14 (another Saturday 20:00) for P2-03 Mystery Tour check
	next_sat_dk = rand_sat_dk + 7
	_set_sim_local_unix(kernel.clock, next_sat_dk * 86400 + 20 * 3600, true)

	# P2-03: Mystery Island departure during live Saturday concert cancels live playback, clears stage, and return rebuilds stage!
	kernel.pockets.slots[19] = {}
	kernel.pockets.add_item("nook_miles_ticket", 1)
	var live_before_tour := kernel.perform_concert_op("title", "song_06", false)
	_assert(bool(live_before_tour.get("ok", false)) and kernel._live_song_steps_left > 0, "P2-03: Live concert running before Mystery Tour departure")
	var dep_r := kernel.depart_mystery_tour()
	_assert(bool(dep_r.get("ok", false)) and kernel._live_song_steps_left == 0 and kernel._pending_concert_req.is_empty(), "P2-03: Mystery Tour departure immediately halts live concert audio & clears pending request")
	var ret_r := kernel.return_from_mystery_tour()
	_assert(bool(ret_r.get("ok", false)) and not kernel._last_concert_stage_sig.is_empty() and kernel._last_concert_stage_sig.begins_with("true|true|"), "P2-03: Returning during Saturday concert window rebuilds plaza stage cleanly")

	# =========================================================================
	# PART C: P2-04 Selected Vinyl Priority, Duplicate Rejection, Unknown Song & Home-Only Jukebox!
	# =========================================================================
	kernel.pockets.slots.fill({})
	kernel.pockets.add_item("music_song_03", 1) # slot 0
	kernel.pockets.add_item("music_song_04", 1) # slot 1
	var cmod_sel := IsleConcertModalScript.new()
	root.add_child(cmod_sel)
	cmod_sel.setup(kernel.db, kernel.concert, kernel.pockets)
	cmod_sel.open_modal("jukebox")
	cmod_sel._selected_song_id = "song_04"
	var pick_slot := cmod_sel._find_pocket_record_for_register()
	_assert(pick_slot == 1, "P2-04: Selecting second unregistered vinyl (song_04) resolves pocket slot 1 (NOT slot 0!)")
	var reg4 := kernel.register_jukebox_record_op(pick_slot)
	_assert(bool(reg4.get("ok", false)) and kernel.concert.jukebox_tracks.has("song_04") and kernel.pockets.count_item("music_song_03") == 1 and kernel.pockets.count_item("music_song_04") == 0, "P2-04: Registering selected slot consumes song_04 and keeps song_03 untouched")
	cmod_sel.queue_free()

	# Duplicate registration of already-registered song_04 rejected cleanly!
	kernel.pockets.add_item("music_song_04", 1)
	var dup_slot := -1
	for i in range(kernel.pockets.slots.size()):
		if String(kernel.pockets.get_slot(i).get("id", "")) == "music_song_04":
			dup_slot = i
			break
	var reg_dup := kernel.register_jukebox_record_op(dup_slot)
	_assert(not bool(reg_dup.get("ok", false)) and String(reg_dup.get("reason", "")) == "already_registered", "P2-04: Duplicate vinyl registration rejected")
	var play_ok := kernel.play_jukebox_song_op("song_04")
	_assert(bool(play_ok.get("ok", false)) and kernel.concert.active_indoor_song_id == "song_04", "Jukebox plays registered song_04")
	var bad_play := kernel.play_jukebox_song_op("song_12")
	_assert(not bool(bad_play.get("ok", false)) and String(bad_play.get("reason", "")) == "track_not_registered", "Unregistered song rejected by jukebox")

	# P2-04: Jukebox audio stays SILENT when interior_stage.site_id != "home:player" (e.g. tailor_shop / shop_t2)!
	kernel._indoor_jukebox_step = 0
	kernel._indoor_jukebox_acc = 0.0
	if kernel.interior_stage != null:
		kernel.interior_stage.is_active = true
		kernel.interior_stage.site_id = "tailor_shop"
		kernel._tick_indoor_jukebox_audio(1.0)
		_assert(kernel._indoor_jukebox_step == 0, "P2-04: Jukebox stays silent inside tailor_shop")
		kernel.interior_stage.site_id = "home:player"
		kernel._tick_indoor_jukebox_audio(1.0)
		_assert(kernel._indoor_jukebox_step > 0, "P2-04: Jukebox advances cleanly inside home:player")
		kernel.interior_stage.is_active = false

	# P1-06: Unknown song ID & invalid collected_songs (`{"song_99": false}`) rejected by IsleConcert.validate_state()!
	var bad_con := IsleConcertScript.new()
	bad_con.from_dict({"unlocked": true, "jukebox_tracks": ["song_99"], "active_indoor_song_id": "song_99"})
	_assert(not bad_con.validate_state().is_empty(), "P1-06: Unknown jukebox song_99 rejected by IsleConcert.validate_state()")
	var bad_con_cs := IsleConcertScript.new()
	bad_con_cs.from_dict({"unlocked": true, "collected_songs": {"song_99": false}})
	_assert(not bad_con_cs.validate_state().is_empty(), "P1-06: Invalid collected_songs={'song_99': false} NOT silently dropped (rejected by validate_state)")
	var bad_con_eps := IsleConcertScript.new()
	bad_con_eps.from_dict({"unlocked": true, "total_concerts_attended": 2.000001})
	_assert(not bad_con_eps.validate_state().is_empty(), "P1-06: Near-integer float total_concerts_attended=2.000001 strictly rejected by validate_state()")
	# Verify BOTH forward AND reverse cross-module rejection for debut_played <-> designer!
	kernel.onboarding.unlocked_apps.erase("designer")
	_assert(kernel._validate_cross_module_consistency() == "corrupt_concert_phone_designer_mismatch", "P1-06: Cross-module validator rejects debut_played=true with missing designer app")
	kernel.onboarding.unlock_app("designer")
	kernel.concert.debut_played = false
	_assert(kernel._validate_cross_module_consistency() == "corrupt_designer_without_debut", "P1-06: Cross-module validator rejects debut_played=false with island_designer_unlocked=true")
	kernel.island_eval.island_designer_unlocked = false
	_assert(kernel._validate_cross_module_consistency() == "corrupt_phone_designer_without_debut", "P1-06: Cross-module validator rejects debut_played=false with phone designer app unlocked")
	kernel.concert.debut_played = true
	kernel.island_eval.island_designer_unlocked = true

	# Agent Gateway observe exposes exact 4 M6 public keys
	var obs_root: Dictionary = kernel.resident_gateway._handle_observe("clover")
	var obs: Dictionary = obs_root.get("isle", {}) as Dictionary
	for pub_k in ["island_stars", "concert_tonight", "island_designer_unlocked", "hha_last_rank"]:
		_assert(obs.has(pub_k), "ResidentGateway observe contains M6 public key '%s'" % pub_k)
	_assert((obs.get("visitors_today", []) as Array).has("musician_xian"), "Gateway observe visitors_today includes musician_xian")
	_assert(bool(obs.get("island_designer_unlocked", false)) and bool(obs.get("concert_tonight", false)), "Gateway observe reports designer unlocked & concert tonight")

	# =========================================================================
	# PART D: P1-02 Real Wall Bonus + 100% REAL `apply_interior_op` S-Rank >= 150k + Genuine Sunday 04:59->05:00 Rollover!
	# =========================================================================
	var rep_tent := kernel.home_eval.evaluate_home(kernel.home, kernel.db)
	_assert(not bool(rep_tent.get("eligible", true)) and int(rep_tent.get("total_score", -1)) == 0, "Stage 0 tent is not eligible for HHA scoring")

	kernel.home.stage = 7
	kernel.home.loan_balance = 0
	for rid_init in ["main", "back", "left", "right", "upstairs", "basement"]:
		kernel.home.rooms[rid_init] = {"theme": "oak_warm", "floor_pattern": -1, "items": []}
	kernel.pockets.slots.fill({})

	# P1-02: Verify 0, 1, 3, and 4 REAL wall items placed via real `home.apply_interior_op` (ZERO manual `layer` key!)
	var mask_m := kernel.home.get_room_mask_info("main")
	var wall_z2 := int(mask_m["oz"]) + 1
	var wall_base_score := int(kernel.home_eval.evaluate_home(kernel.home, kernel.db)["total_score"])
	var w1 := _place_real_item(kernel, "main", "furn_wall_clock", -6, wall_z2, 0)
	_assert(bool(w1.get("ok", false)) and not (w1.get("placed", {}) as Dictionary).has("layer"), "P1-02: Real apply_interior_op places furn_wall_clock without persisted 'layer' field")
	var rep_w1 := kernel.home_eval.evaluate_home(kernel.home, kernel.db)
	_assert(int((rep_w1["rooms"]["main"] as Dictionary)["wall_pts"]) == 400 and int((rep_w1["rooms"]["main"] as Dictionary)["n_wall"]) == 1 and int((rep_w1["rooms"]["main"] as Dictionary)["n_floor"]) == 0, "P1-02: 1 real wall item awards exact +400 wall_pts (NOT counted as floor!)")
	var w2 := _place_real_item(kernel, "main", "hha_pennant", -2, wall_z2, 0)
	var w3 := _place_real_item(kernel, "main", "hha_plaque_bronze", 2, wall_z2, 0)
	_assert(bool(w2.get("ok", false)) and bool(w3.get("ok", false)), "P1-02: Real apply_interior_op places 2nd & 3rd wall plaques")
	var rep_w3 := kernel.home_eval.evaluate_home(kernel.home, kernel.db)
	_assert(int((rep_w3["rooms"]["main"] as Dictionary)["wall_pts"]) == 1200, "P1-02: 3 real wall items award exact +1,200 wall_pts")
	var w4 := _place_real_item(kernel, "main", "hha_plaque_silver", 5, wall_z2, 0)
	_assert(bool(w4.get("ok", false)), "P1-02: Real apply_interior_op places 4th wall plaque")
	var rep_w4 := kernel.home_eval.evaluate_home(kernel.home, kernel.db)
	_assert(int((rep_w4["rooms"]["main"] as Dictionary)["wall_pts"]) == 1200 and int(rep_w4["total_score"]) > wall_base_score, "P1-02: 4th wall item strictly caps wall_pts at +1,200")
	kernel.home.rooms["main"]["items"] = []

	# Verify exact Feng Shui (East-Red, West-Yellow, South-Green) via REAL `apply_interior_op` in main vs basement!
	# Note: Stage-7 main room has left/right doorways near z2=0, so place East/West items cleanly at z2=-4!
	var main_bands := IsleHomeEvalScript.get_room_feng_shui_bands(7, "main")
	var east_b: Rect2i = main_bands["east"] as Rect2i
	var west_b: Rect2i = main_bands["west"] as Rect2i
	var south_b: Rect2i = main_bands["south"] as Rect2i
	_assert(bool(_place_real_item(kernel, "main", "camp_radio", east_b.position.x, -4, 0).get("ok", false)), "Real place East-Red camp_radio")
	_assert(bool(_place_real_item(kernel, "main", "furn_desk_lamp", west_b.position.x + 1, -4, 0).get("ok", false)), "Real place West-Yellow furn_desk_lamp")
	_assert(bool(_place_real_item(kernel, "main", "furn_ceramic_vase", -4, south_b.position.y + 1, 0).get("ok", false)), "Real place South-Green furn_ceramic_vase")

	var base_bands := IsleHomeEvalScript.get_room_feng_shui_bands(7, "basement")
	var b_east: Rect2i = base_bands["east"] as Rect2i
	var b_west: Rect2i = base_bands["west"] as Rect2i
	var b_south: Rect2i = base_bands["south"] as Rect2i
	_assert(bool(_place_real_item(kernel, "basement", "camp_radio", b_east.position.x, -3, 0).get("ok", false)), "Real place Basement East-Red")
	_assert(bool(_place_real_item(kernel, "basement", "furn_desk_lamp", b_west.position.x + 1, -3, 0).get("ok", false)), "Real place Basement West-Yellow")
	_assert(bool(_place_real_item(kernel, "basement", "furn_ceramic_vase", -4, b_south.position.y + 1, 0).get("ok", false)), "Real place Basement South-Green")

	var rep_fs := kernel.home_eval.evaluate_home(kernel.home, kernel.db)
	var main_r: Dictionary = (rep_fs["rooms"] as Dictionary)["main"] as Dictionary
	var base_r: Dictionary = (rep_fs["rooms"] as Dictionary)["basement"] as Dictionary
	_assert(int(main_r["feng_shui_pts"]) == 1500 and bool(main_r["east_red"]) and bool(main_r["west_yellow"]) and bool(main_r["south_green"]), "Main room awards exact +1,500 Feng Shui for East-Red / West-Yellow / South-Green")
	_assert(int(base_r["feng_shui_pts"]) == 0 and not bool(base_r["east_red"]) and not bool(base_r["west_yellow"]) and not bool(base_r["south_green"]), "Basement STRICTLY receives 0 Feng Shui points")

	# Verify Daily Necessities (+2,500) + Lucky (+777) + Penalties (-500 trash & -300 facing-wall) via REAL items!
	_assert(bool(_place_real_item(kernel, "main", "camp_cot", -4, -6, 0).get("ok", false)), "Real place bed (camp_cot)")
	_assert(bool(_place_real_item(kernel, "main", "furn_wooden_table", -2, -2, 0).get("ok", false)), "Real place table (furn_wooden_table)")
	_assert(bool(_place_real_item(kernel, "main", "furn_wooden_chair", 3, -2, 0).get("ok", false)), "Real place seat (furn_wooden_chair)")
	_assert(bool(_place_real_item(kernel, "main", "furn_wardrobe", 2, -6, 0).get("ok", false)), "Real place wardrobe (furn_wardrobe)")
	_assert(bool(_place_real_item(kernel, "main", "flower_lily_of_valley", 3, 2, 0).get("ok", false)), "Real place Lucky Lily-of-the-Valley")
	var rep_dn := kernel.home_eval.evaluate_home(kernel.home, kernel.db)
	_assert(bool(rep_dn["daily_necessities"]) and int(rep_dn["daily_necessities_pts"]) == 2500, "Daily Necessities awards +2,500 (including 'seat' tag)")
	_assert(int(rep_dn["lucky_pts"]) == 777, "Lily-of-the-Valley indoors awards +777 Lucky bonus")

	# Facing-wall wardrobe (-300) placed via REAL `apply_interior_op` along the north back wall + trash (-500) penalty check!
	var pen_before := int(rep_dn["penalty_pts"])
	var fw_place: Dictionary = {"ok": false, "reason": "no_back_wall_slot"}
	for fx2 in range(int(main_bands["min_x2"]), int(main_bands["max_x2"]) - 2):
		var cand_fw := _place_real_item(kernel, "main", "furn_wardrobe", fx2, int(main_bands["min_z2"]), 180)
		if bool(cand_fw.get("ok", false)):
			fw_place = cand_fw
			break
	_assert(bool(fw_place.get("ok", false)), "Real apply_interior_op places wall-facing wardrobe at back wall (got %s)" % str(fw_place))
	var rep_fw := kernel.home_eval.evaluate_home(kernel.home, kernel.db)
	_assert(int(rep_fw["penalty_pts"]) >= pen_before + 300, "Real wall-facing wardrobe deducts >= 300 pts (got %d)" % int(rep_fw["penalty_pts"]))
	kernel.home.rooms["main"]["items"].append({"uid": "tr_1", "id": "weed_clump", "x2": 1, "z2": 1, "rot": 0})
	var rep_pen := kernel.home_eval.evaluate_home(kernel.home, kernel.db)
	_assert(int(rep_pen["penalty_pts"]) >= int(rep_fw["penalty_pts"]) + 500, "Trash (-500) adds 500 penalty pts (got %d)" % int(rep_pen["penalty_pts"]))

	# Clear and decorate ALL 6 ROOMS using 100% REAL canonical items via REAL `home.apply_interior_op` (ZERO overlap, ZERO fake IDs!)
	var real_showcase_room := [
		# Wall items (3 -> +1,200 wall bonus!)
		"furn_wall_clock", "hha_pennant", "hha_plaque_bronze",
		# Camp series (4 items -> +4,000 series + camp_trio set +800)
		"camp_cot", "camp_lantern", "camp_radio", "furn_camp_stool",
		# Mermaid series (4 items -> +4,000 series)
		"furn_mermaid_bed", "furn_mermaid_vanity", "furn_mermaid_shelf", "furn_mermaid_lamp",
		# Wooden series (4 items -> +4,000 series + wooden_dining set +800)
		"furn_wooden_table", "furn_wooden_chair", "furn_wardrobe", "furn_diy_workbench",
		# Cozy series (6 items -> +6,000 series + tea_table set +800)
		"furn_dining_table", "furn_record_player", "furn_desk_lamp", "furn_tea_set", "furn_picnic_basket", "furn_ceramic_vase",
		# Nautical category (3 items -> +1,500) + Starlight & Lucky!
		"furn_nautical_compass", "furn_ship_bottle", "furn_harbor_lighthouse",
		"furn_crescent_chair", "furn_nova_light", "furn_starry_garland", "flower_lily_of_valley",
	]
	for rid_r in ["main", "back", "left", "right", "upstairs", "basement"]:
		kernel.home.rooms[rid_r] = {"theme": "terracotta_bakery", "floor_pattern": 1, "items": []}
		var placed_ok := 0
		for iid_r in real_showcase_room:
			if bool(_place_real_item(kernel, rid_r, iid_r).get("ok", false)):
				placed_ok += 1
		_assert(placed_ok >= 22, "Real non-overlapping apply_interior_op placed %d/28 items in room '%s'" % [placed_ok, rid_r])

	var rep_s := kernel.home_eval.evaluate_home(kernel.home, kernel.db)
	_assert(int(rep_s["total_score"]) >= 150000 and String(rep_s["rank"]) == "S", "100%% REAL non-overlapping 6-room layout achieves S rank >= 150k (got %d, %s)" % [int(rep_s["total_score"]), String(rep_s["rank"])])

	# GENUINE Saturday 04:59 -> Sunday 05:00 Rollover via `kernel.check_and_apply_day_rollover()`!
	var sun0 := _find_next_weekday_dk(next_sat_dk + 1, 0)
	var sat_0459 := sun0 * 86400 + 4 * 3600 + 59 * 60 # Still Saturday game-day (04:59 before 05:00 rollover!)
	_set_sim_local_unix(kernel.clock, sat_0459, true)
	var mail_pre_sun := kernel.mailbox.letters.size()
	kernel.clock.advance_simulated_seconds(120) # Crosses 05:00 into Sunday!
	var roll_sun := kernel.check_and_apply_day_rollover()
	_assert(bool(roll_sun.get("ok", false)) and roll_sun.has("summary"), "Genuine Saturday 04:59 -> Sunday 05:00 check_and_apply_day_rollover() succeeded")
	_assert(kernel.home_eval.last_rank == "S" and kernel.home_eval.awarded_tiers.size() == 1 and kernel.home_eval.awarded_tiers[0] == "tier_10k", "Genuine Sunday 05:00 rollover evaluated S-Rank and awarded 1st trophy tier_10k")
	_assert(kernel.mailbox.letters.size() >= mail_pre_sun + 1, "Genuine Sunday 05:00 rollover mailed HHA score letter + pennant")

	# Remaining 6 Sundays in Progressive 7-Trophy Ladder (20k -> 150k, NEVER skipping lower trophies!)
	var expected_trophies := ["hha_pennant", "hha_plaque_bronze", "hha_plaque_silver", "hha_plaque_gold", "hha_trophy_bronze", "hha_trophy_silver", "hha_trophy_gold"]
	for wi in range(1, 7):
		var sun_i := sun0 + wi * 7
		var sres := kernel.home_eval.settle_sunday_if_due(sun_i, sun_i, sun_i, kernel.home, kernel.db, kernel.mailbox, "summer")
		_assert(bool(sres.get("settled", false)) and String(sres.get("trophy_id", "")) == expected_trophies[wi], "Sunday #%d awards progressive trophy '%s' (got '%s')" % [wi + 1, expected_trophies[wi], String(sres.get("trophy_id", ""))])
		var dup_s := kernel.home_eval.settle_sunday_if_due(sun_i, sun_i, sun_i, kernel.home, kernel.db, kernel.mailbox, "summer")
		_assert(not bool(dup_s.get("settled", true)), "Same-week repeat Sunday settlement strictly blocked")
	var sun8 := sun0 + 7 * 7
	var s8 := kernel.home_eval.settle_sunday_if_due(sun8, sun8, sun8, kernel.home, kernel.db, kernel.mailbox, "summer")
	_assert(bool(s8.get("settled", false)) and String(s8.get("trophy_id", "")) == "", "8th Sunday sends score letter with no duplicate trophy")
	var s_rb := kernel.home_eval.settle_sunday_if_due(sun8 + 7, sun8, sun8 + 7, kernel.home, kernel.db, kernel.mailbox, "summer")
	_assert(not bool(s_rb.get("settled", true)), "Clock rollback strictly blocks Sunday HHA settlement")

	# P1-06: Corrupt skipped-tier awarded_tiers strictly rejected by IsleHomeEval.validate_state()!
	var bad_hha := IsleHomeEvalScript.new()
	bad_hha.from_dict({"awarded_tiers": ["tier_150k"]})
	_assert(not bad_hha.validate_state().is_empty(), "P1-06: Corrupt skipped-tier awarded_tiers=['tier_150k'] rejected by validate_state()")

	# =========================================================================
	# PART E: Dual-Res (1320x828 & 540x360) Zero-Overflow UI Check for Concert & Home HHA
	# =========================================================================
	var cmod := IsleConcertModalScript.new()
	root.add_child(cmod)
	cmod.setup(kernel.db, kernel.concert, kernel.pockets)
	cmod.set_anchors_preset(Control.PRESET_TOP_LEFT)
	for sz in [Vector2(1320.0, 828.0), Vector2(540.0, 360.0)]:
		cmod.size = sz
		for cmode in ["live_concert", "jukebox"]:
			cmod.open_modal(cmode)
			var pr := cmod.get_panel_rect()
			_assert(pr.position.x >= 0.0 and pr.position.y >= 0.0 and pr.end.x <= sz.x and pr.end.y <= sz.y, "ConcertModal(%s) fits inside %dx%d" % [cmode, int(sz.x), int(sz.y)])
			_assert(cmod._cta_rect.end.x <= pr.end.x and cmod._cta_rect.end.y <= pr.end.y, "ConcertModal(%s) CTA inside panel at %dx%d" % [cmode, int(sz.x), int(sz.y)])
	cmod.queue_free()

	var hmod := IsleHomeModalScript.new()
	root.add_child(hmod)
	hmod.setup(kernel.db, kernel.pockets, kernel.wallet, kernel.home, kernel.onboarding, kernel.thumb_baker)
	hmod.setup_m6(kernel.home_eval)
	hmod.set_anchors_preset(Control.PRESET_TOP_LEFT)
	for sz in [Vector2(1320.0, 828.0), Vector2(540.0, 360.0)]:
		hmod.size = sz
		hmod.open_modal("storage")
		_assert(hmod._tab_rects.size() == 3, "HomeModal renders all 3 tabs")
		_assert(not hmod._filter_rects.is_empty() and hmod._filter_rects[0].position.x > hmod._tab_rects[2].end.x, "HomeModal storage filters clear Tab 3 at %dx%d" % [int(sz.x), int(sz.y)])
		hmod.open_modal("hha")
		var hpr := hmod.get_panel_rect()
		_assert(hpr.position.x >= 0.0 and hpr.position.y >= 0.0 and hpr.end.x <= sz.x and hpr.end.y <= sz.y, "HomeModal(hha) fits inside %dx%d" % [int(sz.x), int(sz.y)])
		_assert(hmod._cta_rect.end.x <= hpr.end.x and hmod._cta_rect.end.y <= hpr.end.y, "HomeModal(hha) CTA inside panel at %dx%d" % [int(sz.x), int(sz.y)])
	hmod.queue_free()

	_finish(kernel)


func _finish(kernel: Node) -> void:
	if kernel != null and is_instance_valid(kernel):
		kernel.queue_free()
	print("M6_HHA_CONCERT_CHECK_RESULT pass=%d fail=%d" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
