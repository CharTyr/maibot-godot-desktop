extends SceneTree
## Task 4 Regression: Autonomous Real-Book Reading Lifecycle, Arrival Re-checks,
## Light-Touch Continuity, Camera-Away Progression, Explicit Interruption & Offline Catch-Up.
## Run:
##   Godot --headless --audio-driver Dummy --path valley/godot --script res://tools/reading_cycle_check.gd -- --volatile-world

const STARTER_ISLAND := "res://starter_world/01_starter_island.json"
const STARTER_COTTAGE := "res://starter_world/02_starter_cottage.json"
const STARTER_BOOK_ID := "item_book_starter_01"

var checks := 0
var failures := 0
var temp_slots: Array[String] = []


func _initialize() -> void:
	if not OS.get_cmdline_user_args().has("--volatile-world"):
		print("Run with -- --volatile-world")
		quit(1)
		return
	call_deferred("_run")


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
	print("PASS " if ok else "FAIL ", label)


func _frames(n: int = 4) -> void:
	for _i in range(n):
		await process_frame


func _make_temp_slot(tag: String) -> String:
	var s := "reading_t4_%s_%d_%d" % [tag, OS.get_process_id(), Time.get_ticks_usec() % 100000]
	temp_slots.append(s)
	return s


func _cleanup_temp_slots() -> void:
	for s in temp_slots:
		var abs_dir := ProjectSettings.globalize_path("user://worlds/" + s)
		if not DirAccess.dir_exists_absolute(abs_dir):
			continue
		var d := DirAccess.open(abs_dir)
		if d != null:
			d.list_dir_begin()
			var fn := d.get_next()
			while not fn.is_empty():
				if not d.current_is_dir():
					DirAccess.remove_absolute(abs_dir.path_join(fn))
				fn = d.get_next()
			d.list_dir_end()
		DirAccess.remove_absolute(abs_dir)
	temp_slots.clear()


func _spawn_game(slot: String = ""):
	var g = load("res://scenes/main.tscn").instantiate()
	if not slot.is_empty():
		g.startup_world_slot_override = slot
	root.add_child(g)
	return g


func _enter_cottage_with_clover(g) -> ValleyResidentActor:
	g.load_scene_by_path(STARTER_COTTAGE)
	await _frames(8)
	await physics_frame
	g.scene_loader.spawn_or_replace_resident("clover", Vector3(0.0, 0.0, 2.2), g.cam_pitch_deg, g.cam_yaw_deg)
	g.world_session.transfer("clover", STARTER_COTTAGE)
	g.ensure_nav_graph_baked_now()
	g.autonomy_director._rebind_actors()
	await _frames(4)
	return g.rpc_daemon._find_resident("clover")


func _wait_until(pred: Callable, max_frames: int = 900) -> bool:
	for _i in range(max_frames):
		if pred.call():
			return true
		await process_frame
	return false


func _screen_point_for_actor(g, act: ValleyResidentActor) -> Vector2:
	var world_pt := act.global_position + Vector3(0.0, 1.05, 0.0)
	var vp_pt: Vector2 = g.pixel_cam.unproject_position(world_pt)
	return g.sub_vp_to_screen(vp_pt)


func _click_world(g, screen_pos: Vector2) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	ev.position = screen_pos
	ev.global_position = screen_pos
	g._unhandled_input(ev)
	await _frames(3)


func _run() -> void:
	var slot := _make_temp_slot("main")
	var g = _spawn_game(slot)
	await _frames(8)
	await physics_frame
	g.autonomy_director.set_enabled(false)

	var clover: ValleyResidentActor = await _enter_cottage_with_clover(g)
	var life: ValleyAutonomousLifeDirector = g.autonomy_director
	var ledger = g.world_session.item_ledger
	_check(clover != null, "clover placed in starter cottage")

	# =========================================================================
	# 1. Remove ALL accessible books -> resident can still sit/rest, NEVER conjures phantom book
	# =========================================================================
	var saved_items: Dictionary = ledger.export_items()
	ledger.clear()
	ledger.reconcile_live_surface_items(g.scene_loader)
	ledger.reconcile_live_actors(g.scene_loader)
	await _frames(4)

	var no_book_read: Dictionary = life.trigger_autonomous_step_for("clover", "reading", true)
	_check(not bool(no_book_read.get("ok", true)), "reading refused when no accessible book exists")

	# Test both night rest_seat (previously conjured fake book!) and study_craft (desk/bookcase)
	g.set_solar_hour(22.0)
	await _frames(2)
	var night_sit: Dictionary = life.trigger_autonomous_step_for("clover", "rest_seat", true)
	await _frames(6)
	_check(bool(night_sit.get("ok", false)) and clover.is_seated_or_seating(), "without books resident can still sit at night")
	_check(clover.equipped_prop_id != "book" and clover.held_item_id.is_empty(), "night rest_seat never conjures phantom book")

	var study_try: Dictionary = life.trigger_autonomous_step_for("clover", "study_craft", true)
	await _frames(6)
	_check(clover.equipped_prop_id != "book" and clover.held_item_id.is_empty(), "study_craft without real book never conjures phantom book")

	# Also verify private book belonging to ANOTHER resident is NOT accessible
	ledger.import_items(saved_items, true)
	var other_priv: Dictionary = ledger.items[STARTER_BOOK_ID]
	other_priv["owner_scope"] = "private"
	other_priv["owner_id"] = "marina"
	ledger.reconcile_live_surface_items(g.scene_loader)
	await _frames(4)
	var priv_read: Dictionary = life.trigger_autonomous_step_for("clover", "reading", true)
	_check(not bool(priv_read.get("ok", true)), "cannot autonomously take another resident's private book")

	# Restore Clover's starter book on the reading desk
	ledger.import_items(saved_items, true)
	ledger.reconcile_live_surface_items(g.scene_loader)
	ledger.reconcile_live_actors(g.scene_loader)
	g.set_solar_hour(10.5)
	if clover.is_seated_or_seating():
		clover.stand_up_to(Vector3(0.4, 0.0, 2.2), true)
	else:
		clover.stand_up_to(Vector3(0.4, 0.0, 2.2), true)
	await _frames(5)

	# =========================================================================
	# 2. Arrival Re-check: book taken away while walking to fetch it -> abort cleanly, release reservations
	# =========================================================================
	var fetch_start: Dictionary = life.trigger_autonomous_step_for("clover", "reading", false)
	_check(bool(fetch_start.get("ok", false)), "clover starts walking to fetch real book")
	_check(String(g.world_session.activities.get("clover", {}).get("phase", "")) == "fetching_book", "activity phase enters fetching_book")
	# While Clover is walking, remove the book from the desk!
	var desk_blk: Dictionary = g.scene_loader.find_record_by_item_id(STARTER_BOOK_ID)
	_check(not desk_blk.is_empty(), "book block exists before removal")
	ledger.items.erase(STARTER_BOOK_ID)
	ledger.reconcile_live_surface_items(g.scene_loader)
	await _wait_until(func() -> bool:
		return clover.state != ValleyResidentActor.State.WALKING and not g.world_session.activities.has("clover")
	, 600)
	await _frames(4)
	_check(not g.world_session.activities.has("clover"), "book taken in transit aborts reading activity")
	_check(clover.equipped_prop_id != "book" and clover.held_item_id.is_empty(), "aborted fetch leaves zero phantom book")
	_check(clover.reserved_socket_uid().is_empty(), "aborted fetch leaves zero dangling seat reservation")

	# Restore starter book for next test
	ledger.import_items(saved_items, true)
	ledger.reconcile_live_surface_items(g.scene_loader)
	clover.stand_up_to(Vector3(0.2, 0.0, 2.1), true)
	await _frames(5)

	# =========================================================================
	# 3. Arrival Re-check: window-side seat taken in transit -> switches to another free seat!
	# =========================================================================
	# Give Clover the book in hand so she enters seeking_seat toward the window-side chair
	_check(bool(ledger.pickup_item(g.scene_loader, "clover", STARTER_BOOK_ID, true).get("ok", false)), "clover holds starter book")
	var seek_res: Dictionary = life.start_reading_activity("clover", STARTER_BOOK_ID, "autonomous", false)
	_check(bool(seek_res.get("ok", false)), "start reading with held book seeks seat")
	var first_seat_uid: String = String(g.world_session.activities.get("clover", {}).get("seat_uid", ""))
	_check(first_seat_uid.begins_with("cottage_desk_chair:"), "window-side desk chair preferred first (%s)" % first_seat_uid)
	# Spawn Marina directly onto cottage_desk_chair while Clover is walking!
	var desk_chair_rec: Dictionary = g.scene_loader.find_record_by_uid("cottage_desk_chair")
	var chair_seat: Dictionary = g.scene_loader.find_nearest_seat_anchor(desk_chair_rec["node"].global_position, 2.0, false, clover, desk_chair_rec["node"])
	var marina_sp: Dictionary = g.scene_loader.spawn_or_replace_resident("marina", Vector3(2.0, 0.0, 1.0), g.cam_pitch_deg, g.cam_yaw_deg)
	var marina: ValleyResidentActor = g.rpc_daemon._find_resident("marina")
	_check(marina != null and bool(chair_seat.get("found", false)), "spawn marina to occupy window chair in transit")
	marina.sit_at_socket(chair_seat, true)
	g.scene_loader.capability_bus.notify_seat_occupancy(g.scene_loader, marina.occupied_seat_node, true, marina.char_id)
	# Wait for Clover to detect conflict, re-route to alternate seat, and enter reading!
	var reached_alt := await _wait_until(func() -> bool:
		var act_d: Dictionary = g.world_session.activities.get("clover", {})
		return String(act_d.get("phase", "")) == "reading"
	, 900)
	_check(reached_alt, "clover recovers from taken seat and enters reading")
	var alt_seat_uid: String = String(g.world_session.activities.get("clover", {}).get("seat_uid", ""))
	_check(clover.is_seated_or_seating() and alt_seat_uid != first_seat_uid and not alt_seat_uid.is_empty(), "clover sits in alternate free seat (%s)" % alt_seat_uid)
	_check(clover.occupied_socket_uid != marina.occupied_socket_uid, "clover and marina never share same socket")

	# Clean up marina & reset for full natural lifecycle test
	life.interrupt_resident_activity("clover", "test_reset")
	marina.stand_up_to(Vector3(0.6, 0.0, 1.2), true)
	g.scene_loader.resident_actors.erase(marina)
	marina.queue_free()
	g.world_session.remove_resident_everywhere("marina")
	clover.stand_up_to(Vector3(0.4, 0.0, 2.2), true)
	ledger.import_items(saved_items, true)
	ledger.reconcile_live_surface_items(g.scene_loader)
	ledger.reconcile_live_actors(g.scene_loader)
	await _frames(6)

	# =========================================================================
	# 4. Full Reading Cycle: fetch -> window chair -> progress -> light touch -> camera away & back!
	# =========================================================================
	var full_res: Dictionary = life.trigger_autonomous_step_for("clover", "reading", false)
	_check(bool(full_res.get("ok", false)), "clover starts full autonomous reading from desk")
	var entered_read := await _wait_until(func() -> bool:
		return String(g.world_session.activities.get("clover", {}).get("phase", "")) == "reading"
	, 900)
	_check(entered_read, "clover fetches book, walks to window chair, and starts reading")
	var act_rec: Dictionary = g.world_session.activities.get("clover", {})
	_check(String(act_rec.get("item_id", "")) == STARTER_BOOK_ID, "reading activity tracks real starter book item_id")
	_check(String(act_rec.get("seat_uid", "")).begins_with("cottage_desk_chair:"), "clover chose window-side desk chair")
	_check(clover.is_seated_or_seating() and clover.held_item_id == STARTER_BOOK_ID and clover.equipped_prop_id == "book", "clover seated holding real starter book")
	_check(g.scene_loader.find_record_by_item_id(STARTER_BOOK_ID).is_empty(), "book no longer duplicated on desk while held")

	# Advance live reading for 4.0 seconds
	life.advance_activities(4.0)
	await _frames(3)
	var prog_after_live: float = float(ledger.get_item(STARTER_BOOK_ID).get("state", {}).get("reading_progress", 0.0))
	_check(prog_after_live > 0.04, "live reading advances real book progress (%.3f)" % prog_after_live)

	# Light touch mid-read: responds with icon, NEVER interrupts reading or seat!
	var touch_before := clover.light_touch_count
	await _click_world(g, _screen_point_for_actor(g, clover))
	await _frames(4)
	_check(clover.light_touch_count == touch_before + 1, "light touch registers mid-read")
	_check(clover.is_seated_or_seating() and clover.held_item_id == STARTER_BOOK_ID, "light touch keeps seat and book")
	_check(String(g.world_session.activities.get("clover", {}).get("phase", "")) == "reading", "light touch does not interrupt reading")

	# Switch camera OUTSIDE to starter island while Clover continues reading inside!
	_check(g.load_scene_by_path(STARTER_ISLAND), "switch camera outside to starter island")
	await _frames(6)
	_check(g.world_session.activities.has("clover"), "switching camera outside preserves cottage reading activity")
	# Simulate 5.0 seconds passing while player is outside
	life.advance_activities(5.0)
	await _frames(2)
	var prog_while_away: float = float(ledger.get_item(STARTER_BOOK_ID).get("state", {}).get("reading_progress", 0.0))
	_check(prog_while_away > prog_after_live + 0.05, "camera-away simplified progression advances reading (%.3f -> %.3f)" % [prog_after_live, prog_while_away])

	# Switch camera BACK inside cottage -> book, seat posture, and advanced progress reconnect seamlessly!
	_check(g.load_scene_by_path(STARTER_COTTAGE), "switch camera back into cottage")
	await _frames(8)
	await physics_frame
	clover = g.rpc_daemon._find_resident("clover")
	_check(clover != null and clover.is_seated_or_seating(), "returning to cottage restores seated reading posture")
	_check(clover.held_item_id == STARTER_BOOK_ID and clover.equipped_prop_id == "book", "returning to cottage restores real held book")
	_check(String(g.world_session.activities.get("clover", {}).get("phase", "")) == "reading", "returning to cottage resumes live reading phase")
	var prog_on_return: float = float(ledger.get_item(STARTER_BOOK_ID).get("state", {}).get("reading_progress", 0.0))
	_check(absf(prog_on_return - prog_while_away) < 0.001, "returning to cottage preserves camera-away progress")

	# =========================================================================
	# 5. Explicit Interruption -> cleanly ends occupancy, preserves progress, next session resumes!
	# =========================================================================
	g.pocket_hud.set_resident_card_open(true, clover)
	await _frames(4)
	g.pocket_hud._on_resident_seat_pressed()
	await _frames(6)
	g.pocket_hud.set_resident_card_open(false)
	_check(not g.world_session.activities.has("clover"), "explicit stand button interrupts and ends reading activity")
	_check(not clover.is_seated_or_seating(), "explicit stand stands clover up")
	var prog_after_interrupt: float = float(ledger.get_item(STARTER_BOOK_ID).get("state", {}).get("reading_progress", 0.0))
	_check(absf(prog_after_interrupt - prog_on_return) < 0.001, "explicit interrupt preserves achieved progress")

	# Start reading again -> resumes right from prog_after_interrupt and finishes naturally!
	var resume_res: Dictionary = life.start_reading_activity("clover", STARTER_BOOK_ID, "autonomous", false)
	_check(bool(resume_res.get("ok", false)), "can start a new reading session after interruption")
	var resumed_ok := await _wait_until(func() -> bool:
		return String(g.world_session.activities.get("clover", {}).get("phase", "")) == "reading"
	, 600)
	_check(resumed_ok, "resumed reading session enters reading phase")
	var resumed_start_p: float = float(g.world_session.activities.get("clover", {}).get("start_progress", -1.0))
	_check(absf(resumed_start_p - prog_after_interrupt) < 0.001, "resumed session starts from prior saved progress")

	# =========================================================================
	# 6. Natural Completion -> stands up and puts book neatly back on desk, zero duplicates!
	# =========================================================================
	# Fast-forward past target_duration_s to trigger natural putting_away
	life.advance_activities(25.0)
	var finished_ok := await _wait_until(func() -> bool:
		return not g.world_session.activities.has("clover") and clover.state != ValleyResidentActor.State.WALKING
	, 900)
	await _frames(6)
	_check(finished_ok, "clover finishes reading and puts book away")
	var book_after_done: Dictionary = ledger.get_item(STARTER_BOOK_ID)
	var loc_done: Dictionary = book_after_done.get("location", {})
	var prog_done: float = float(book_after_done.get("state", {}).get("reading_progress", 0.0))
	_check(String(loc_done.get("kind", "")) == "world_surface" and String(loc_done.get("scene_path", "")) == STARTER_COTTAGE, "finished book placed cleanly back on cottage surface")
	_check(clover.held_item_id.is_empty() and clover.equipped_prop_id != "book", "hand cleared after putting book back")
	_check(not g.scene_loader.find_record_by_item_id(STARTER_BOOK_ID).is_empty(), "single live book block restored on surface")
	_check(prog_done > prog_after_interrupt + 0.10, "finished book retains accumulated reading progress (%.3f)" % prog_done)

	# =========================================================================
	# 7. Save & Quick Reload mid-read vs. Game-Closed Offline Catch-Up (Section 8 separation)
	# =========================================================================
	var read_again: Dictionary = life.start_reading_activity("clover", STARTER_BOOK_ID, "autonomous", true)
	_check(bool(read_again.get("ok", false)), "start reading again before save")
	await _frames(8)
	_check(String(g.world_session.activities.get("clover", {}).get("phase", "")) == "reading", "reading active prior to save")
	var prog_pre_save: float = float(ledger.get_item(STARTER_BOOK_ID).get("state", {}).get("reading_progress", 0.0))
	_check(bool(g.save_world().get("ok", false)), "save world while clover is reading")
	g.queue_free()
	await _frames(5)

	# Quick reload (< 30s elapsed): must NOT apply offline jump, resumes mid-read seamlessly!
	g = _spawn_game(slot)
	await _frames(10)
	await physics_frame
	g.autonomy_director.set_enabled(false)
	clover = g.rpc_daemon._find_resident("clover")
	ledger = g.world_session.item_ledger
	_check(g.scene_loader.current_scene_path == STARTER_COTTAGE, "quick reload restores starter cottage")
	_check(String(g.world_session.activities.get("clover", {}).get("phase", "")) == "reading", "quick reload resumes active reading phase")
	_check(clover != null and clover.is_seated_or_seating() and clover.held_item_id == STARTER_BOOK_ID, "quick reload restores seated posture and held book")
	var prog_quick_reload: float = float(ledger.get_item(STARTER_BOOK_ID).get("state", {}).get("reading_progress", 0.0))
	_check(absf(prog_quick_reload - prog_pre_save) < 0.001, "quick reload does not run offline catch-up jump")

	# Clock rollback guard (Section 6.1): past timestamp -> zero catch-up, zero error
	var saved_ts: int = g.world_session.last_saved_unix
	var rollback_ev: Array[Dictionary] = g.world_session.apply_offline_catchup(saved_ts - 3600, g.catalog)
	_check(rollback_ev.is_empty(), "system clock rollback freezes offline catch-up safely")

	# Game closed for 2 hours -> Section 8 gentle capped offline catch-up finishes current session neatly!
	var offline_ev: Array[Dictionary] = g.world_session.apply_offline_catchup(saved_ts + 7200, g.catalog)
	_check(offline_ev.size() == 1 and String(offline_ev[0].get("source", "")) == "offline_catchup", "2h offline gap triggers gentle capped offline catch-up")
	var prog_after_offline: float = float(ledger.get_item(STARTER_BOOK_ID).get("state", {}).get("reading_progress", 0.0))
	_check(prog_after_offline > prog_quick_reload and prog_after_offline <= minf(1.0, prog_quick_reload + 0.45), "offline catch-up advances progress gently within cap (%.3f -> %.3f)" % [prog_quick_reload, prog_after_offline])
	_check(not g.world_session.activities.has("clover"), "offline catch-up completes ongoing reading session cleanly")
	var loc_offline: Dictionary = ledger.get_item(STARTER_BOOK_ID).get("location", {})
	_check(String(loc_offline.get("kind", "")) in ["world_surface", "backpack"], "offline catch-up puts book away cleanly (not left dangling in hand)")

	g.queue_free()
	await _frames(4)
	_cleanup_temp_slots()
	print("READING_CYCLE checks=", checks, " failures=", failures)
	quit(1 if failures else 0)
