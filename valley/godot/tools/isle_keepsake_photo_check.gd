extends SceneTree
## G1 / G2 / G4 Headless Verification Suite (`isle_keepsake_photo_check.gd`):
##   - G1 IsleCompanionMoment: trigger/cooldown, zero-ownership `help_place`, `mark_keepsake`,
##     graceful offline & solo dining fallback, offline Partner off-duty (07:00-08:00 / 20:00-22:00 / visiting)
##     vs duty-hour (12:00) decline, occupied dining table/seat move & stow rejection (`"occupied"`),
##     IsleDailyLife participants strictly in [HERO, MANAGER] & `villagers.documents` untouched.
##   - G2 Co-Focus: IsleNookMiles `focus_co_presence` to_dict/from_dict roundtrip (and legacy default),
##     IslePersonalityQuirks.pick_co_focus_style across all 4 temperaments, IsleDailyBook.ICONS
##     (`focus`/`dine`/`photo`/`keepsake`).
##   - G4 Keepsake Frames & Partner Gift Display: IslePhotoFrameTextureCache dark PNG downscale to 128x80
##     clamped >= (35,25,24) (`pure_black_px == 0`), LRU <= 12, cream fallback on missing/guest/traversal paths,
##     `furn_keepsake_photo_frame` & `furn_keepsake_wall_frame` sell_price == 0 & placeable/storable (NO `"unsellable"`),
##     IsleVillagers.get_partner_gift_display_items <= 2 Clover-gifted items without mutating `manager_recipe`.

const IsleKernelScript = preload("res://scripts/isle/core/isle_kernel.gd")
const IsleCompanionMomentScript = preload("res://scripts/isle/agents/isle_companion_moment.gd")
const IsleNookMilesScript = preload("res://scripts/isle/meta/isle_nook_miles.gd")
const IslePersonalityQuirksScript = preload("res://scripts/isle/agents/isle_personality_quirks.gd")
const IsleDailyBookScript = preload("res://scripts/isle/ui/isle_daily_book.gd")
const IslePhotoFrameTextureCacheScript = preload("res://scripts/isle/ui/isle_photo_frame_texture_cache.gd")
const IslePhotoAlbumModalScript = preload("res://scripts/isle/ui/isle_photo_album_modal.gd")
const IsleItemModelForgeScript = preload("res://scripts/isle/world/isle_item_model_forge.gd")
const IsleFoodEcologyScript = preload("res://scripts/isle/activities/isle_food_ecology.gd")

var _pass: int = 0
var _fail: int = 0
var _failures: Array[String] = []
var _tmp_dirs: Array[String] = []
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
	var p := "/tmp/mv_kp_check_%s_%s" % [tag, stamp]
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


func _cleanup_tmp() -> void:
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


func _initialize() -> void:
	call_deferred("_run_all")


func _run_all() -> void:
	print("=== MaiValley G1/G2/G4 Keepsake, Companion Moment, Co-Focus & Photo Cache Check ===")

	var save_root := _make_tmp_dir("save")
	var photo_root := _make_tmp_dir("photos")

	# 2026-06-15 12:00:00 UTC (duty hour 12:00 for Partner check; clock uses local sim_utc directly)
	const SIM_UTC_NOON: int = 1781524800
	var k := IsleKernelScript.new()
	root.add_child(k)
	var bres: Dictionary = k.boot(
		null,
		PackedStringArray([
			"--isle-slot=kp_g124",
			"--isle-seed=20261224",
			"--isle-sim-utc=%d" % SIM_UTC_NOON,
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
	k.home.stage = maxi(1, k.home.stage)
	k.home.rooms["main"]["items"] = []

	var docs_before: String = JSON.stringify(k.villagers.documents)

	_test_g1_companion_moment_and_occupied_locks(k)
	_test_g2_cofocus_quirks_and_daily_book(k)
	_test_g4_photo_cache_keepsake_and_partner_gifts(k, photo_root)
	_assert(_sections_done == 3, "9.0 All 3 G1/G2/G4 test sections completed without runtime abort", _sections_done)

	# Verify villagers.documents NEVER mutated by any G1/G2/G4 operation
	var docs_after: String = JSON.stringify(k.villagers.documents)
	_assert(docs_after == docs_before, "9.1 villagers.documents remained 100% untouched across all G1/G2/G4 checks")

	# Verify EVERY IsleDailyLife entry has participants strictly subset of [HERO, MANAGER]
	var allowed_parts := [IsleCompanionMomentScript.HERO, IsleCompanionMomentScript.MANAGER]
	var bad_part_count := 0
	for ent_v in k.villagers.life.entries:
		var ent := ent_v as Dictionary
		var parts: Array = ent.get("participants", []) as Array
		if parts.is_empty():
			bad_part_count += 1
		for pv in parts:
			if not allowed_parts.has(String(pv)):
				bad_part_count += 1
	_assert(bad_part_count == 0, "9.2 All IsleDailyLife entries have participants strictly in [HERO, MANAGER]", bad_part_count)

	# Inject an illegal participant into IsleDailyLife.record -> must be sanitized strictly to [HERO, MANAGER]
	var pre_n: int = k.villagers.life.entries.size()
	k.villagers.life.record(k, "photo", "合照校验", {"test": true}, ["clover", "intruder_npc", "starter_uchi"])
	_assert(k.villagers.life.entries.size() == pre_n + 1, "9.3 IsleDailyLife.record appends entry cleanly")
	var last_parts: Array = (k.villagers.life.entries.back() as Dictionary).get("participants", []) as Array if not k.villagers.life.entries.is_empty() else []
	_assert(last_parts == ["clover", "starter_uchi"], "9.4 IsleDailyLife.record strips non-[HERO,MANAGER] participants", last_parts)

	IslePhotoFrameTextureCacheScript.clear_shared()
	_dispose_kernel(k)
	_cleanup_tmp()

	if _fail > 0:
		printerr("ISLE_KEEPSAKE_PHOTO_CHECK_FAIL pass=%d fail=%d" % [_pass, _fail])
		for f_msg in _failures:
			printerr("  -> %s" % f_msg)
		quit(1)
		return
	print("ISLE_KEEPSAKE_PHOTO_CHECK_PASS pass=%d fail=0" % _pass)
	quit(0)


static func _find_pocket_slot(pockets: Variant, item_id: String) -> int:
	if pockets == null:
		return -1
	for i in range(pockets.slots.size()):
		if String((pockets.slots[i] as Dictionary).get("id", "")) == item_id:
			return i
	return -1


func _test_g1_companion_moment_and_occupied_locks(k: IsleKernelScript) -> void:
	print("-- 1. G1 IsleCompanionMoment & Occupied Seat/Table Locks --")
	var cm := IsleCompanionMomentScript.new()

	# 1.1 Offline Partner schedule checks (07:00-08:00 / 20:00-22:00 / visiting vs 12:00 duty)
	var av_07 := IsleCompanionMomentScript.is_offline_partner_available_for_invite(7, false)
	var av_20 := IsleCompanionMomentScript.is_offline_partner_available_for_invite(20, false)
	var av_21 := IsleCompanionMomentScript.is_offline_partner_available_for_invite(21, false)
	var av_vis := IsleCompanionMomentScript.is_offline_partner_available_for_invite(12, true)
	var av_12 := IsleCompanionMomentScript.is_offline_partner_available_for_invite(12, false)
	var av_23 := IsleCompanionMomentScript.is_offline_partner_available_for_invite(23, false)
	_assert(bool(av_07.get("available", false)) and String(av_07.get("reason", "")) == "off_duty", "1.1 Offline Partner accepts at 07:00 off-duty", av_07)
	_assert(bool(av_20.get("available", false)) and bool(av_21.get("available", false)), "1.2 Offline Partner accepts at 20:00-22:00 off-duty", [av_20, av_21])
	_assert(bool(av_vis.get("available", false)) and String(av_vis.get("reason", "")) == "visiting_home", "1.3 Offline Partner accepts when already visiting home even at 12:00", av_vis)
	_assert(not bool(av_12.get("available", true)) and String(av_12.get("reason", "")) == "cabin_duty" and (av_12.get("symbols", []) as Array) == ["shop", "clock"], "1.4 Offline Partner politely declines at 12:00 duty hour with shop+clock", av_12)
	_assert(not bool(av_23.get("available", true)) and String(av_23.get("reason", "")) == "resting_upstairs", "1.5 Offline Partner politely declines at 23:00 resting hour", av_23)

	# 1.2 Live invite via clock hour: set clock to duty hour (12:00) vs off-duty (20:00)
	var dt_now: Dictionary = k.clock.get_datetime()
	var delta_to_12: int = (12 - int(dt_now["hour"])) * 3600
	k.clock.fixed_offset_sec += delta_to_12
	var inv_duty := cm.request_partner_invite(k, "dine", {"item_id": "dish_kelp_dashi", "site_id": "home:player", "room_id": "main"})
	_assert(bool(inv_duty.get("ok", false)) and not bool(inv_duty.get("pending", true)) and not bool(inv_duty.get("accepted", true)) and String(inv_duty.get("reason", "")) == "cabin_duty", "1.6 Live offline invite declines at 12:00 cabin duty", inv_duty)

	k.clock.fixed_offset_sec += 8 * 3600 # 12:00 -> 20:00
	var inv_off := cm.request_partner_invite(k, "dine", {"item_id": "dish_kelp_dashi", "site_id": "home:player", "room_id": "main"})
	_assert(bool(inv_off.get("ok", false)) and not bool(inv_off.get("pending", true)) and bool(inv_off.get("accepted", false)) and String(inv_off.get("reason", "")) == "off_duty", "1.7 Live offline invite accepts at 20:00 off-duty", inv_off)

	# 1.3 Show-and-Tell trigger, cooldown, zero-ownership `help_place` & `mark_keepsake`
	k.pockets.add_item("furn_wooden_chair", 1)
	k.pockets.add_item("dish_kelp_dashi", 1)
	var chair_slot := _find_pocket_slot(k.pockets, "furn_wooden_chair")
	var dish_ks_slot := _find_pocket_slot(k.pockets, "dish_kelp_dashi")
	_assert(cm.can_trigger_moment(k, "woodcraft"), "1.8 IsleCompanionMoment eligible for woodcraft trigger when awake")
	var trig_r := cm.trigger_show_and_tell(k, "woodcraft", {"item_id": "furn_wooden_chair", "slot_idx": chair_slot})
	_assert(bool(trig_r.get("ok", false)) and cm.is_moment_active(), "1.9 trigger_show_and_tell activates moment", trig_r)
	_assert(cm.cooldown_sec >= IsleCompanionMomentScript.COOLDOWN_MIN_SEC and cm.cooldown_sec <= IsleCompanionMomentScript.COOLDOWN_MAX_SEC, "1.10 Show-and-Tell cooldown set within 12-18 min window", cm.cooldown_sec)
	_assert(not cm.can_trigger_moment(k, "cooking"), "1.11 Second trigger blocked while moment active")

	# Zero-ownership `help_place` keeps Hero slot intact
	var hp_r := cm.perform_moment_action(k, "help_place")
	var hp_req: Dictionary = hp_r.get("request", {}) as Dictionary
	_assert(bool(hp_r.get("ok", false)) and bool(hp_req.get("zero_transfer", false)) and String(hp_req.get("owner", "")) == "clover", "1.12 help_place enforces zero-ownership transfer owned by clover", hp_r)
	_assert(String(k.pockets.get_slot(chair_slot).get("id", "")) == "furn_wooden_chair", "1.13 Hero pocket item unchanged after help_place")
	_assert(not cm.is_moment_active() and not cm.can_trigger_moment(k, "cooking"), "1.14 Cooldown blocks immediate re-trigger after moment ends")

	# Cooldown expiry allows next trigger -> test `mark_keepsake`
	cm.tick(k, IsleCompanionMomentScript.COOLDOWN_MAX_SEC + 5.0)
	_assert(cm.cooldown_sec == 0.0 and cm.can_trigger_moment(k, "cooking"), "1.15 Cooldown reaches 0 after tick and re-enables trigger")
	var trig2 := cm.trigger_show_and_tell(k, "cooking", {"item_id": "dish_kelp_dashi", "slot_idx": dish_ks_slot})
	_assert(bool(trig2.get("ok", false)), "1.16 Second trigger succeeds after cooldown")
	var ks_r := cm.perform_moment_action(k, "mark_keepsake")
	_assert(bool(ks_r.get("ok", false)) and bool(ks_r.get("keepsake", false)), "1.17 mark_keepsake commits cleanly", ks_r)
	var ks_meta: Dictionary = k.pockets.get_slot(dish_ks_slot).get("meta", {}) as Dictionary
	_assert(bool(ks_meta.get("keepsake", false)), "1.18 Pocket dish stamped with meta.keepsake=true", ks_meta)

	# 1.4 Graceful solo dining fallback & shared meal consumption
	var tbl_res: Dictionary = k.home.apply_interior_op({"kind": "place", "room_id": "main", "source": "pocket", "source_idx": chair_slot, "x2": -2, "z2": -2, "rot": 0}, k.pockets, k.db)
	_assert(bool(tbl_res.get("ok", false)), "1.19 Placed chair in main room", tbl_res)
	var chair_uid := String((tbl_res.get("placed", {}) as Dictionary).get("uid", ""))

	k.pockets.add_item("furn_dining_table", 1)
	k.pockets.add_item("dish_kelp_dashi", 1)
	var dt_slot := _find_pocket_slot(k.pockets, "furn_dining_table")
	var dish_tbl_slot := -1
	for pi in range(k.pockets.slots.size()):
		if pi == dish_ks_slot:
			continue
		if String((k.pockets.slots[pi] as Dictionary).get("id", "")) == "dish_kelp_dashi":
			dish_tbl_slot = pi
			break
	var dt_place: Dictionary = k.home.apply_interior_op({"kind": "place", "room_id": "main", "source": "pocket", "source_idx": dt_slot, "x2": 2, "z2": 0, "rot": 0}, k.pockets, k.db)
	_assert(bool(dt_place.get("ok", false)), "1.20 Placed dining table in main room", dt_place)
	var table_uid := String((dt_place.get("placed", {}) as Dictionary).get("uid", ""))

	var dish_place: Dictionary = k.home.apply_interior_op({"kind": "place", "room_id": "main", "source": "pocket", "source_idx": dish_tbl_slot, "x2": 2, "z2": 0, "rot": 0}, k.pockets, k.db)
	_assert(bool(dish_place.get("ok", false)), "1.21 Placed dish_kelp_dashi atop dining table", dish_place)
	var dish_uid := String((dish_place.get("placed", {}) as Dictionary).get("uid", ""))

	var srv_r := cm.serve_dish_on_home_table(k, "main", dish_uid, "clover")
	_assert(bool(srv_r.get("ok", false)) and int(srv_r.get("served_portions", 0)) == 2 and cm.has_active_dining(), "1.22 serve_dish_on_home_table stamps served_portions=2 and starts dining wait window", srv_r)

	# 1.5 Occupied dining table / dish / seat `move` & `stow` MUST be rejected with "occupied"
	k.home.set_runtime_occupied_uid("main", chair_uid, true)
	var mv_seat := k.home.apply_interior_op({"kind": "move", "room_id": "main", "uid": chair_uid, "x2": -4, "z2": -2, "rot": 0}, k.pockets, k.db)
	var st_seat := k.home.apply_interior_op({"kind": "stow", "room_id": "main", "uid": chair_uid}, k.pockets, k.db)
	_assert(not bool(mv_seat.get("ok", true)) and String(mv_seat.get("reason", "")) == "occupied", "1.23 Occupied seat move rejected with reason='occupied'", mv_seat)
	_assert(not bool(st_seat.get("ok", true)) and String(st_seat.get("reason", "")) == "occupied", "1.24 Occupied seat stow rejected with reason='occupied'", st_seat)

	var mv_tbl := k.home.apply_interior_op({"kind": "move", "room_id": "main", "uid": table_uid, "x2": 0, "z2": 2, "rot": 0}, k.pockets, k.db)
	var st_tbl := k.home.apply_interior_op({"kind": "stow", "room_id": "main", "uid": table_uid}, k.pockets, k.db)
	var st_dish := k.home.apply_interior_op({"kind": "stow", "room_id": "main", "uid": dish_uid}, k.pockets, k.db)
	_assert(not bool(mv_tbl.get("ok", true)) and String(mv_tbl.get("reason", "")) == "occupied", "1.25 Dining table hosting served dish rejects move with reason='occupied'", mv_tbl)
	_assert(not bool(st_tbl.get("ok", true)) and String(st_tbl.get("reason", "")) == "occupied", "1.26 Dining table hosting served dish rejects stow with reason='occupied'", st_tbl)
	_assert(not bool(st_dish.get("ok", true)) and String(st_dish.get("reason", "")) == "occupied", "1.27 Served dish rejects stow with reason='occupied'", st_dish)

	# Tick dining wait window past DINING_WAIT_MAX_SEC -> calm solo fallback leaves 1 portion on table!
	var solo_signalled := [false]
	cm.dining_solo_fallback.connect(func(_st: Dictionary) -> void: solo_signalled[0] = true)
	cm.tick(k, IsleCompanionMomentScript.DINING_WAIT_MAX_SEC + 2.0)
	_assert(solo_signalled[0] and not cm.has_active_dining(), "1.28 Solo dining fallback fires gracefully after wait window", solo_signalled[0])
	var dish_after_solo: Dictionary = k.home.find_room_item("main", dish_uid)
	var rem_p := int((dish_after_solo.get("meta", {}) as Dictionary).get("served_portions", -1))
	_assert(rem_p == 1, "1.29 Solo fallback consumes 1 portion and leaves 1 portion on table", dish_after_solo)

	# Consume remaining portion via taste_served_dish -> dish depleted & table unlocked!
	var taste2 := cm.taste_served_dish(k, {"source_kind": "table", "room_id": "main", "dish_uid": dish_uid}, "starter_uchi")
	_assert(bool(taste2.get("ok", false)) and int(taste2.get("remaining_portions", -1)) == 0, "1.30 Second portion consumed cleanly", taste2)
	_assert(k.home.find_room_item("main", dish_uid).is_empty(), "1.31 Depleted dish removed from table")
	k.home.set_runtime_occupied_uid("main", chair_uid, false)
	var st_seat_ok := k.home.apply_interior_op({"kind": "stow", "room_id": "main", "uid": chair_uid}, k.pockets, k.db)
	var st_tbl_ok := k.home.apply_interior_op({"kind": "stow", "room_id": "main", "uid": table_uid}, k.pockets, k.db)
	_assert(bool(st_seat_ok.get("ok", false)) and bool(st_tbl_ok.get("ok", false)), "1.32 Seat and table stow cleanly once unoccupied", [st_seat_ok, st_tbl_ok])
	_sections_done += 1


func _test_g2_cofocus_quirks_and_daily_book(k: IsleKernelScript) -> void:
	print("-- 2. G2 Pomodoro Co-Focus, Personality Quirks & DailyBook Icons --")
	var nm := IsleNookMilesScript.new()
	_assert(nm.focus_co_presence == true, "2.1 IsleNookMiles.focus_co_presence defaults to true")
	_assert(nm.toggle_focus_co_presence() == false and nm.focus_co_presence == false, "2.2 toggle_focus_co_presence flips true -> false")
	nm.focus_active = true
	_assert(not nm.is_co_focus_active(), "2.3 is_co_focus_active is false when focus_co_presence=false")
	nm.set_focus_co_presence(true)
	_assert(nm.is_co_focus_active(), "2.4 is_co_focus_active is true when focus_active and focus_co_presence are true")

	# Suppresses IsleCompanionMoment during active co-focus
	var prev_fa := k.nook_miles.focus_active
	var prev_cp := k.nook_miles.focus_co_presence
	k.nook_miles.focus_active = true
	k.nook_miles.focus_co_presence = true
	var cm_cf := IsleCompanionMomentScript.new()
	_assert(not cm_cf.can_trigger_moment(k, "cooking"), "2.5 CompanionMoment suppressed while Pomodoro co-focus is active")
	k.nook_miles.focus_active = prev_fa
	k.nook_miles.focus_co_presence = prev_cp

	# to_dict / from_dict roundtrip (false preserved) + legacy save default (true)
	nm.set_focus_co_presence(false)
	var snap: Dictionary = nm.to_dict()
	_assert(snap.has("focus_co_presence") and bool(snap["focus_co_presence"]) == false, "2.6 to_dict exports focus_co_presence=false", snap.get("focus_co_presence"))
	var nm2 := IsleNookMilesScript.new()
	nm2.from_dict(snap)
	_assert(nm2.focus_co_presence == false and nm2.validate_state().is_empty(), "2.7 from_dict roundtrips focus_co_presence=false with clean validate_state", nm2.validate_state())
	var legacy_snap: Dictionary = snap.duplicate(true)
	legacy_snap.erase("focus_co_presence")
	var nm_legacy := IsleNookMilesScript.new()
	nm_legacy.from_dict(legacy_snap)
	_assert(nm_legacy.focus_co_presence == true and nm_legacy.validate_state().is_empty(), "2.8 Legacy dict without focus_co_presence defaults to true cleanly")

	# IslePersonalityQuirks.pick_co_focus_style across all 4 temperaments
	var expected_styles := {
		"thinker": "book_desk",
		"lively": "easel_sketch",
		"cool": "coffee_fireside",
		"dreamy": "window_tea",
	}
	for arch in expected_styles.keys():
		var st := IslePersonalityQuirksScript.pick_co_focus_style(String(arch))
		_assert(String(st.get("style_id", "")) == String(expected_styles[arch]) and not (st.get("preferred_vignettes", []) as Array).is_empty(), "2.9 pick_co_focus_style('%s') returns %s" % [arch, expected_styles[arch]], st)
	var clover_style := IslePersonalityQuirksScript.pick_co_focus_style_for(k.villagers, "clover")
	_assert(not String(clover_style.get("style_id", "")).is_empty(), "2.10 pick_co_focus_style_for resolves non-empty style for clover", clover_style)

	# IsleDailyBook.ICONS contains G1/G2/G4 activity icons
	for icon_k in ["focus", "dine", "photo", "keepsake"]:
		_assert(IsleDailyBookScript.ICONS.has(icon_k) and not String(IsleDailyBookScript.ICONS[icon_k]).is_empty(), "2.11 IsleDailyBook.ICONS has '%s'" % icon_k, IsleDailyBookScript.ICONS.get(icon_k, ""))
	_sections_done += 1


func _test_g4_photo_cache_keepsake_and_partner_gifts(k: IsleKernelScript, photo_root: String) -> void:
	print("-- 3. G4 Photo Frame Cache, Keepsake Frame & Partner Gift Display --")
	var cache := IslePhotoFrameTextureCacheScript.new()
	cache.photos_dir_override = photo_root

	# 3.1 Create 14 dark 320x200 PNGs (all RGB=0, A=255) in isolated temp dir
	var raw_dark := PackedByteArray()
	raw_dark.resize(320 * 200 * 4)
	for i in range(0, raw_dark.size(), 4):
		raw_dark[i] = 0
		raw_dark[i + 1] = 0
		raw_dark[i + 2] = 0
		raw_dark[i + 3] = 255
	var dark_img := Image.create_from_data(320, 200, false, Image.FORMAT_RGBA8, raw_dark)
	var paths: Array[String] = []
	for idx in range(14):
		var fn := "dark_photo_%02d.png" % idx
		var full_p := photo_root.path_join(fn)
		var err := dark_img.save_png(full_p)
		_assert(err == OK, "3.1.%d Saved dark test PNG %s" % [idx, fn], err)
		paths.append(full_p)

	# Verify downscale to 128x80 and M1 channel floor >= (35, 25, 24) with pure_black_px == 0
	var tex0 := cache.get_texture(paths[0])
	_assert(tex0 != null and tex0.get_width() == 128 and tex0.get_height() == 80, "3.2 Dark PNG downscaled strictly to 128x80", [tex0.get_width(), tex0.get_height()])
	var out_bytes: PackedByteArray = tex0.get_image().get_data()
	var min_r := 255
	var min_g := 255
	var min_b := 255
	var pure_black_px := 0
	var bi := 0
	while bi < out_bytes.size():
		var r8 := int(out_bytes[bi])
		var g8 := int(out_bytes[bi + 1])
		var b8 := int(out_bytes[bi + 2])
		min_r = mini(min_r, r8)
		min_g = mini(min_g, g8)
		min_b = mini(min_b, b8)
		if r8 == 0 and g8 == 0 and b8 == 0:
			pure_black_px += 1
		bi += 4
	_assert(min_r >= 35 and min_g >= 25 and min_b >= 24 and pure_black_px == 0, "3.3 Downscaled dark PNG clamped >= (35,25,24) with pure_black_px == 0", [min_r, min_g, min_b, pure_black_px])

	# Verify LRU eviction cap <= 12 across 14 distinct photos
	for p_s in paths:
		cache.get_texture(p_s)
	_assert(cache.get_cache_size() <= 12 and cache.get_cache_size() == 12, "3.4 Photo texture cache enforces LRU cap <= 12", cache.get_cache_size())
	_assert(cache.get_vram_estimate_bytes() <= 13 * 128 * 80 * 4, "3.5 Photo texture cache VRAM strictly bounded (< 0.55 MB)", cache.get_vram_estimate_bytes())

	# Missing file, guest://, and traversal paths return warm cream fallback (pure_black_px == 0)
	var fb_missing := cache.get_texture("definitely_missing_polaroid.png")
	var fb_guest := cache.get_texture("guest://remote_photo.png")
	var fb_trav := cache.get_texture("../escape_photo.png")
	_assert(fb_missing == cache.get_fallback_texture() and fb_guest == cache.get_fallback_texture() and fb_trav == cache.get_fallback_texture(), "3.6 Missing / guest:// / traversal paths return warm cream fallback texture")
	var fb_bytes: PackedByteArray = fb_missing.get_image().get_data()
	var fb_black := 0
	var fb_r_sum := 0
	var fi := 0
	while fi < fb_bytes.size():
		if fb_bytes[fi] == 0 and fb_bytes[fi + 1] == 0 and fb_bytes[fi + 2] == 0:
			fb_black += 1
		fb_r_sum += int(fb_bytes[fi])
		fi += 4
	var fb_mean_r := float(fb_r_sum) / float(128 * 80)
	_assert(fb_black == 0 and fb_mean_r > 180.0, "3.7 Cream fallback texture has 0 pure black pixels and warm cream brightness", [fb_black, fb_mean_r])

	# Apply to a real IsleItemModelForge keepsake frame ("PhotoQuad" child)
	var frame_node: Node3D = IsleItemModelForgeScript.build_item_model("furn_keepsake_photo_frame", k.db)
	var applied := cache.apply_to_frame_node(frame_node, {"photo_file": paths[13]})
	var quad := frame_node.find_child("PhotoQuad", true, false) as MeshInstance3D
	_assert(applied and quad != null and quad.material_override is StandardMaterial3D, "3.8 apply_to_frame_node binds StandardMaterial3D onto PhotoQuad child")
	frame_node.free()

	# 3.2 Keepsake frames catalog contract (sell_price == 0, NO "unsellable", placeable & storable)
	for fid in ["furn_keepsake_photo_frame", "furn_keepsake_wall_frame"]:
		var fdef: Dictionary = k.db.get_item(fid)
		_assert(not fdef.is_empty(), "3.9 Catalog defines %s" % fid)
		_assert(int(fdef.get("sell_price", -1)) == 0, "3.10 %s has sell_price == 0" % fid, fdef.get("sell_price"))
		_assert(not k.db.item_has_tag(fid, "unsellable"), "3.11 %s does NOT carry forbidden 'unsellable' tag" % fid, fdef.get("tags"))
		_assert(k.home._is_decoratable_item(fid, k.db), "3.12 %s is decoratable in IsleHome" % fid)

	var built_desk := IslePhotoAlbumModalScript.build_keepsake_frame_item({"photo_file": paths[0], "is_duo_shot": true}, false)
	var built_wall := IslePhotoAlbumModalScript.build_keepsake_frame_item({"photo_file": paths[0], "is_duo_shot": false}, true)
	_assert(String(built_desk.get("item_id", "")) == "furn_keepsake_photo_frame" and int(built_desk.get("price_g", -1)) == 0, "3.13 build_keepsake_frame_item creates 0G tabletop frame", built_desk)
	_assert(String(built_wall.get("item_id", "")) == "furn_keepsake_wall_frame" and int(built_wall.get("price_g", -1)) == 0, "3.14 build_keepsake_frame_item creates 0G wall frame", built_wall)

	# Place & stow keepsake frame inside home cleanly
	k.home.rooms["main"]["items"] = []
	var add_wt := k.pockets.add_item("furn_wooden_table", 1)
	var add_kf := k.pockets.add_item("furn_keepsake_photo_frame", 1, -1, "", built_desk["meta"] as Dictionary)
	var wt_slot := -1
	var kf_slot := -1
	for si in range(k.pockets.slots.size()):
		var sid := String((k.pockets.slots[si] as Dictionary).get("id", ""))
		if sid == "furn_wooden_table" and wt_slot < 0:
			wt_slot = si
		elif sid == "furn_keepsake_photo_frame" and kf_slot < 0:
			kf_slot = si
	var pt_r: Dictionary = k.home.apply_interior_op({"kind": "place", "room_id": "main", "source": "pocket", "source_idx": wt_slot, "x2": -4, "z2": -4, "rot": 0}, k.pockets, k.db)
	var pf_r: Dictionary = k.home.apply_interior_op({"kind": "place", "room_id": "main", "source": "pocket", "source_idx": kf_slot, "x2": -4, "z2": -4, "rot": 0}, k.pockets, k.db)
	var pf_uid := String((pf_r.get("placed", {}) as Dictionary).get("uid", ""))
	_assert(bool(add_wt.get("ok", false)) and bool(add_kf.get("ok", false)) and bool(pt_r.get("ok", false)) and bool(pf_r.get("ok", false)) and not pf_uid.is_empty(), "3.15 Keepsake photo frame places onto tabletop cleanly", [pt_r, pf_r])
	var st_f: Dictionary = k.home.apply_interior_op({"kind": "stow", "room_id": "main", "uid": pf_uid}, k.pockets, k.db)
	_assert(bool(st_f.get("ok", false)), "3.16 Keepsake photo frame stows cleanly", st_f)

	# 3.3 IsleVillagers.get_partner_gift_display_items <= 2 Clover-gifted items without mutating manager_recipe
	var recipe_before: String = JSON.stringify(k.villagers.manager_recipe)
	var sample_gifts: Array[Dictionary] = [
		{"id": "furn_ceramic_vase", "qty": 1, "variant": "", "meta": {"gift_from": "clover"}},
		{"id": "furn_tea_set", "qty": 1, "variant": "", "meta": {"gift_from": "clover"}},
		{"id": "furn_desk_lamp", "qty": 1, "variant": "", "meta": {"gift_from": "clover"}},
		{"id": "furn_floor_lamp", "qty": 1, "variant": "", "meta": {}},
	]
	var pp = k.villagers.get_partner_pockets()
	if pp != null:
		pp.reset_fresh()
		for g_ent in sample_gifts:
			pp.add_item(String(g_ent["id"]), int(g_ent["qty"]), -1, String(g_ent["variant"]), (g_ent["meta"] as Dictionary).duplicate(true))
	else:
		var p_rec: Dictionary = (k.villagers.roster["starter_uchi"] as Dictionary).duplicate(true)
		p_rec["inventory"] = sample_gifts
		k.villagers.roster["starter_uchi"] = p_rec
	var disp_items: Array[Dictionary] = k.villagers.get_partner_gift_display_items(k.db, 5, "starter_uchi")
	_assert(disp_items.size() <= 2 and disp_items.size() == 2, "3.17 get_partner_gift_display_items clamps strictly to <= 2 Clover-gifted items", disp_items.size())
	for di in disp_items:
		var dm: Dictionary = di.get("meta", {}) as Dictionary
		_assert(String(dm.get("gift_from", "")) == "clover", "3.18 Returned partner display gift is Clover-gifted", di)
	var recipe_after: String = JSON.stringify(k.villagers.manager_recipe)
	_assert(recipe_after == recipe_before, "3.19 get_partner_gift_display_items never mutates villagers.manager_recipe")
	cache.clear()
	_sections_done += 1
