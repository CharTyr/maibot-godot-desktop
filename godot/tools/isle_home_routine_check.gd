extends "res://tools/isle_daily_life_check.gd"
## Persistent isolated slot. Drive movement, poses and planning on the same clock.
var catalog := ValleyCatalog.new()


func _run() -> void:
	path = OS.get_user_data_dir().path_join("home_chain_%d" % Time.get_ticks_usec())
	_open()
	k.player_controller.set_process(false)
	catalog.load_all()
	k.interior_stage.catalog = catalog
	k.ui_root.onboarding_ui.chosen_lake = true
	k._on_checkin_completed("小满", "clover", "north", 1)
	k.ui_root.dialogue.close_dialogue()
	_pitch_near_spawn()
	for stage in range(1, 4):
		if k.home.loan_balance > 0:
			k.wallet.abd_bells += k.home.loan_balance
			check(k.home.pay_loan(k.home.loan_balance, k.wallet, true, k.nook_miles).ok, "pay loan")
		check(k.home.request_house_upgrade(k.onboarding, true, k.tile_map).ok, "upgrade to %d" % stage)
	_place("main", "furn_plush_sofa", 1, 2)
	_place("main", "furn_bookshelf", 6, 2)
	_place("back", "camp_cot", 1, 2)
	_place("back", "camp_cot", 5, 2)
	check(k.session.validate_all_modules().is_empty(), "valid furnished house", k.session.validate_all_modules())
	k.teleport_player_to_cell(k._get_initial_spawn_cell())
	await physics_frame
	await physics_frame
	_check_reading()
	_check_bedroom()
	var location := k.villagers.life.bed.duplicate()
	var position := k.player_actor.current_anchor_pos
	k.queue_free()
	await process_frame
	now += 15
	_open()
	check(k.villagers.life.mode == "sleep" and k.villagers.life.bed == location and k.interior_stage.room_id == "back", "restore bedroom from disk", k.villagers.life.bed)
	# Headless boot has no scene loader. Resolve again with the split cushion asset.
	k.interior_stage.catalog = catalog
	k.hero_life.resume(k)
	check(k.player_actor.get_meta("resting_on_bed", false), "restore bed pose on load")
	check(k.player_actor.current_anchor_pos.is_equal_approx(position), "same bed and side after reload", k.player_actor.current_anchor_pos)
	check(k.hero_life.request_rest(k, "awake").ok and k.villagers.life.bed.is_empty(), "wake clears bed")
	check(not k.player_actor.get_meta("resting_on_bed", false), "release bed pose on wake")
	_frames(20)
	check(k.player_actor.position.distance_to(position) < 2.0 and is_zero_approx(k.player_actor.position.y), "wake beside the bed")
	var legacy := k.villagers.life.to_dict()
	legacy.erase("bed")
	check(Life.new().restore(legacy), "older save without bed identity")
	legacy.bed = location
	check(not Life.new().restore(legacy), "reject stale occupied bed while awake")
	k.queue_free()
	await process_frame
	print("[SUMMARY] home routines passed=%d failed=%d" % [passed, failed])
	quit(1 if failed else 0)


func _place(room: String, id: String, x: int, z: int) -> void:
	if k.pockets.count_item(id) == 0:
		k.pockets.add_item(id, 1)
	for i in k.pockets.capacity:
		if k.pockets.get_slot(i).get("id") == id:
			var res := k.home.place_furniture_in_room(room, i, x, z, k.pockets, k.db)
			check(res.ok, "place " + id, res)
			return
	check(false, "missing " + id)


func _frames(count: int, until := "") -> void:
	for frame in count:
		k.hero_life.tick(k, 1.0 / 30)
		k.player_controller._process(1.0 / 30)
		k.player_actor._process(1.0 / 30)
		if not until.is_empty() and k.hero_life.activity == until:
			return


func _check_reading() -> void:
	var life := k.hero_life
	var selection := {}
	for option in life.routine.options(k, life.targets(k)):
		if option.kind == "read":
			selection = option
	check(not selection.is_empty() and life.start(k, selection), "start reading route")
	_frames(600, "take_book")
	var shelf := k.player_actor.position
	check(life.activity == "take_book" and k.player_actor.equipped_prop_id == "book", "take book at shelf")
	_frames(300, "read")
	check(life.activity == "read" and k.player_actor.get_state_name() == "hopping_to_seat", "carry book to sofa")
	_frames(18)
	check(k.player_actor.get_state_name() == "sitting" and k.player_actor.position.distance_to(shelf) > 2.0 and k.player_actor.equipped_prop_id == "book", "seated reading")
	life.remaining = 0
	_frames(1)
	check(k.player_actor.is_getting_up() and life.walking, "return path waits for landing")
	_frames(300, "put_book")
	check(life.activity == "put_book" and k.player_actor.position.distance_to(shelf) < 0.5, "return to source shelf")
	_frames(24)
	check(life.book_source.is_empty() and k.player_actor.equipped_prop_id.is_empty(), "book cleared")
	check(k.villagers.life.entries.filter(func(e): return e.kind == "read").size() == 1, "one journal fact")
	check(life.start(k, selection), "next reading route")
	_frames(600, "take_book")
	_frames(28)
	check(life.walking and not life.book_source.is_empty(), "travelling between furniture")
	life.interrupt(k, true)
	_frames(40)
	check(not life.walking and life.book_source.is_empty() and k.player_actor.equipped_prop_id.is_empty() and not k._indoor_seated, "player cancels book in transit")
	k.exit_interior()


func _check_bedroom() -> void:
	k.villagers.life.energy = 30
	k.hero_life._go_home(k, "sleep")
	_frames(420)
	check(k.interior_stage.room_id == "back" and k.villagers.life.mode == "sleep" and k._indoor_seated, "walk through bedroom door to bed", k.interior_stage.room_id)
	k.hero_life.interrupt(k, true)
	_frames(35)
	var item: Dictionary = k.home.rooms.back.items.back()
	var entry = k.interior_stage.get_furniture_entry(item.uid)
	if not entry.has("world_pos"):
		check(false, "second bed present")
		return
	var point: Vector3 = entry.world_pos + Vector3.RIGHT * 0.82
	k.villagers.life.energy = 15.0
	for action in k.resolve_world_actions({"ok": true, "pos": point, "indoor": true}):
		if action.get("mode") == "sleep":
			k._dispatch_rimworld_action(action)
			break
	_frames(150)
	check(k.villagers.life.bed == {"home_id": "home_clover", "room": "back", "uid": item.uid, "slot": 1}, "choose second bed right cushion", k.villagers.life.bed)
