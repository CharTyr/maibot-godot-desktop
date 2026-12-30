extends SceneTree
## M6 Headless Verification Part 2 (Hardened v3):
## - P1-04 Non-Saturday (Wednesday) Debut Full Live Lifecycle (64-step playback keeps Xian & stage alive, settles atomically ONLY at end!)
## - P1-05 Same-Day Clock Rollback Guard (Sat 22:00 observed -> rolled back to Sat 19:00 STILL rejected everywhere including Gateway!)
## - P2-03 Mystery Island Departure stops live concert & Return in same window rebuilds stage cleanly
## - P2-04 Selected Vinyl Priority Registration, Duplicate Rejection, Unknown Song Rejection & Home-Only Jukebox Playback
## - Complete Retirement of HHA Home Grading (zero Sunday spam, zero 'hha' UI tab, backward-compat save shell validation kept)
## - P1-06 Corrupt Jukebox / Skipped-Tier Trophy / Designer-App-Mismatch Validation Rejection
## - Dual-Res (1320x828 & 540x360) Zero-Overflow UI Gate for 3-Tab `IsleHomeModal` (NO 'hha' tab).

const IsleKernelScript = preload("res://scripts/isle/core/isle_kernel.gd")
const IsleClockScript = preload("res://scripts/isle/world/isle_clock.gd")
const IsleHomeScript = preload("res://scripts/isle/facilities/isle_home.gd")
const IsleHomeEvalScript = preload("res://scripts/isle/meta/isle_home_eval.gd")
const IsleConcertScript = preload("res://scripts/isle/facilities/isle_concert.gd")
const IsleRoomLayoutScript = preload("res://scripts/isle/world/isle_room_layout.gd")
const IsleHomeModalScript = preload("res://scripts/isle/ui/isle_home_modal.gd")

var _pass: int = 0
var _fail: int = 0
var _tmp_root: String = ""


static func _rm_tree(abs_dir: String) -> void:
	if abs_dir.is_empty() or not DirAccess.dir_exists_absolute(abs_dir):
		return
	var d := DirAccess.open(abs_dir)
	if d != null:
		d.list_dir_begin()
		var fn := d.get_next()
		while not fn.is_empty():
			if fn != "." and fn != "..":
				var child := abs_dir.path_join(fn)
				if d.current_is_dir():
					_rm_tree(child)
				else:
					DirAccess.remove_absolute(child)
			fn = d.get_next()
		d.list_dir_end()
	DirAccess.remove_absolute(abs_dir)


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
	print("=== MaiValley ACNH M6 Concert, Jukebox & Retired-HHA Compat Check (v3) ===")
	_tmp_root = OS.get_user_data_dir().path_join("isle_m6_hha_test_%d_%d" % [int(Time.get_unix_time_from_system()), Time.get_ticks_usec()])
	DirAccess.make_dir_recursive_absolute(_tmp_root)
	var kernel := IsleKernelScript.new()
	root.add_child(kernel)
	var bres := kernel.boot(null, PackedStringArray(["--isle-skip-onboarding", "--no-resident-gateway", "--isle-slot=m6_h1", "--isle-seed=20260602", "--isle-sim-utc=1781488800"]), _tmp_root)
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
	var reg4 := kernel.register_jukebox_record_op(1)
	_assert(bool(reg4.get("ok", false)) and kernel.concert.jukebox_tracks.has("song_04") and kernel.pockets.count_item("music_song_03") == 1 and kernel.pockets.count_item("music_song_04") == 0, "P2-04: Registering selected slot consumes song_04 and keeps song_03 untouched")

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
	_assert(kernel.interior_stage != null, "P2-04: interior_stage present for jukebox site-isolation check")
	if kernel.interior_stage != null:
		kernel.interior_stage.is_active = true
		kernel.interior_stage.site_id = "tailor_shop"
		kernel._tick_indoor_jukebox_audio(1.0)
		_assert(kernel._indoor_jukebox_step == 0, "P2-04: Jukebox stays silent inside tailor_shop")
		kernel.interior_stage.site_id = "home:player"
		kernel._tick_indoor_jukebox_audio(1.0)
		_assert(kernel._indoor_jukebox_step > 0, "P2-04: Jukebox advances cleanly inside home:player")
		kernel.interior_stage.is_active = false
		kernel._stop_indoor_jukebox_midi()
	else:
		_assert(false, "P2-04: skipped jukebox site-isolation checks because interior_stage was null")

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
	# Designer unlock is now uncoupled from 3★ concert so players can landscape freely once settled!
	kernel.onboarding.unlocked_apps.erase("designer")
	_assert(kernel._validate_cross_module_consistency() == "corrupt_concert_phone_designer_mismatch", "P1-06: Cross-module validator rejects debut_played=true with missing designer app")
	kernel.onboarding.unlock_app("designer")
	kernel.concert.debut_played = false
	_assert(kernel._validate_cross_module_consistency().is_empty(), "Designer app & island_designer_unlocked valid WITHOUT requiring 3★ debut concert")
	kernel.concert.debut_played = true

	# Agent Gateway observe exposes concert_tonight & island_designer_unlocked while OMITTING island_stars & hha_last_rank!
	var obs_root: Dictionary = kernel.resident_gateway._handle_observe("clover")
	var obs: Dictionary = obs_root.get("isle", {}) as Dictionary
	for pub_k in ["concert_tonight", "island_designer_unlocked"]:
		_assert(obs.has(pub_k), "ResidentGateway observe contains key '%s'" % pub_k)
	for retired_k in ["island_stars", "hha_last_rank"]:
		_assert(not obs.has(retired_k), "ResidentGateway observe strictly omits retired rating key '%s'" % retired_k)
	_assert((obs.get("visitors_today", []) as Array).has("musician_xian"), "Gateway observe visitors_today includes musician_xian")
	_assert(bool(obs.get("island_designer_unlocked", false)) and bool(obs.get("concert_tonight", false)), "Gateway observe reports designer unlocked & concert tonight")

	# =========================================================================
	# PART D: Verify Complete Retirement of HHA Home Grading (Zero Sunday Spam, Zero UI Tab, Save Compat Kept!)
	# =========================================================================
	kernel.home.stage = 7
	kernel.home.loan_balance = 0
	for rid_init in ["main", "back", "left", "right", "upstairs", "basement"]:
		kernel.home.rooms[rid_init] = {"theme": "oak_warm", "floor_pattern": -1, "items": []}
	kernel.pockets.slots.fill({})
	var mask_m := kernel.home.get_room_mask_info("main")
	var wall_z2 := int(mask_m["oz"]) + 1
	var w1 := _place_real_item(kernel, "main", "furn_wall_clock", -6, wall_z2, 0)
	_assert(bool(w1.get("ok", false)) and not (w1.get("placed", {}) as Dictionary).has("layer"), "P1-02: Real apply_interior_op places furn_wall_clock cleanly")

	# Genuine Saturday 04:59 -> Sunday 05:00 rollover MUST NOT mail any HHA grading letters!
	var sun0 := _find_next_weekday_dk(next_sat_dk + 1, 0)
	var sat_0459 := sun0 * 86400 + 4 * 3600 + 59 * 60
	_set_sim_local_unix(kernel.clock, sat_0459, true)
	kernel.clock.advance_simulated_seconds(120)
	var roll_sun := kernel.check_and_apply_day_rollover()
	_assert(bool(roll_sun.get("ok", false)) and roll_sun.has("summary"), "Genuine Saturday 04:59 -> Sunday 05:00 rollover succeeded")
	var has_hha_letter := false
	for lv in kernel.mailbox.letters:
		var ld := lv as Dictionary
		if "评鉴" in String(ld.get("sender", "")) or "评鉴" in String(ld.get("subject", "")):
			has_hha_letter = true
	_assert(not has_hha_letter and kernel.home_eval.last_rank == "", "Sunday 05:00 rollover sends ZERO HHA grading letters")

	# Legacy save validation for IsleHomeEval still catches corrupted skipped-tier saves losslessly
	var bad_hha := IsleHomeEvalScript.new()
	bad_hha.from_dict({"awarded_tiers": ["tier_150k"]})
	_assert(not bad_hha.validate_state().is_empty(), "P1-06: Corrupt skipped-tier awarded_tiers=['tier_150k'] rejected by legacy save validator")

	# =========================================================================
	# PART E: Dual-Res (1320x828 & 540x360) Zero-Overflow UI Check for 3-Tab HomeModal (NO 'hha' Tab!)
	# =========================================================================
	var hmod := IsleHomeModalScript.new()
	root.add_child(hmod)
	hmod.setup(kernel.db, kernel.pockets, kernel.wallet, kernel.home, kernel.onboarding, kernel.thumb_baker)
	hmod.setup_m6(kernel.home_eval)
	hmod.set_anchors_preset(Control.PRESET_TOP_LEFT)
	var has_hha_tab := IsleHomeModalScript.TABS.any(func(t: Dictionary) -> bool: return String(t.get("id", "")) == "hha")
	_assert(not has_hha_tab and IsleHomeModalScript.TABS.size() == 3, "HomeModal strictly has 3 tabs (storage, fridge, upgrade) with NO HHA tab")
	for sz in [Vector2(1320.0, 828.0), Vector2(540.0, 360.0)]:
		hmod.size = sz
		hmod.open_modal("storage")
		_assert(hmod._tab_rects.size() == 3, "HomeModal renders exact 3 tabs")
		_assert(not hmod._filter_rects.is_empty() and hmod._filter_rects[0].position.x > hmod._tab_rects[hmod._tab_rects.size() - 1].end.x, "HomeModal storage filters clear last tab at %dx%d" % [int(sz.x), int(sz.y)])
		hmod.open_modal("hha") # Legacy caller safely falls back to storage
		_assert(hmod._tab == "storage", "Legacy open_modal('hha') safely falls back to 'storage'")
		hmod.open_modal("upgrade")
		var hpr := hmod.get_panel_rect()
		_assert(hpr.position.x >= 0.0 and hpr.position.y >= 0.0 and hpr.end.x <= sz.x and hpr.end.y <= sz.y, "HomeModal(upgrade) fits inside %dx%d" % [int(sz.x), int(sz.y)])
		_assert(hmod._cta_rect.end.x <= hpr.end.x and hmod._cta_rect.end.y <= hpr.end.y, "HomeModal(upgrade) CTA inside panel at %dx%d" % [int(sz.x), int(sz.y)])
	root.remove_child(hmod)
	hmod.free()

	_finish(kernel)


func _finish(kernel: Node) -> void:
	if kernel != null and is_instance_valid(kernel):
		if kernel.has_method("shutdown_kernel"):
			kernel.call("shutdown_kernel")
		if kernel.get_parent() != null:
			kernel.get_parent().remove_child(kernel)
		kernel.free()
	_rm_tree(_tmp_root)
	print("M6_HHA_CONCERT_CHECK_RESULT pass=%d fail=%d" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
