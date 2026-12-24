extends "res://tools/isle_home_routine_check.gd"
## Temporary real game loop for the unpacked agent package. Never use a real save.


func _run() -> void:
	var ready := OS.get_environment("MV_TEST_READY")
	if ready.is_empty() or "--volatile-world" not in OS.get_cmdline_user_args():
		quit(2)
		return
	var game := (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(game)
	for i in 18:
		await process_frame
	k = game.get("isle_kernel")
	if k == null or not k.session.volatile_mode:
		quit(2)
		return
	k.ui_root.onboarding_ui.chosen_lake = true
	k._on_checkin_completed("小满", "clover", "north", 1)
	k.ui_root.dialogue.close_dialogue()
	if k.villagers.cabin_pending:
		k._do_place_partner_cabin(k.tile_map.get_plaza_cabin_cell(), false)
	_pitch_near_spawn()
	check(k.home.request_house_upgrade(k.onboarding, true, k.tile_map).ok, "upgrade")
	_place("main", "furn_plush_sofa", 1, 2)
	_place("main", "furn_bookshelf", 6, 2)
	k.pockets.add_item("fruit_apple", 2)
	k.wallet.credit_bells(3800)
	k.teleport_player_to_cell(k._get_initial_spawn_cell())
	# A detached player camera must not leave the resident looking into unloaded terrain.
	k.camera_rig.set_follow_actor(false)
	for i in 20:
		await process_frame
	k.ui_root.close_all_modals()
	var gw := k.resident_gateway
	var test_port := int(OS.get_environment("MV_TEST_PORT"))
	if test_port > 0 and gw.tcp_disabled_by_flag:
		gw.tcp_disabled_by_flag = false
	check(gw.start_listening_from_kernel(test_port), "loopback")
	var f := FileAccess.open(ready, FileAccess.WRITE)
	f.store_string(JSON.stringify({"port": gw.active_port, "clover": gw.issue_credential("clover").token,
		"starter_uchi": gw.issue_credential("starter_uchi").token}))
	f.close()
	var start := Time.get_ticks_msec()
	var base: int = k.clock.sim_now_utc_override
	var marker := ready + ".reading"
	var signalled := false
	while not FileAccess.file_exists(ready + ".stop") and Time.get_ticks_msec() - start < 600000:
		await process_frame
		if base >= 0:
			k.clock.sim_now_utc_override = base + int((Time.get_ticks_msec() - start) / 1000.0)
		if not signalled and k.hero_life.activity == "read" and k.hero_life.local(k):
			var file := FileAccess.open(marker, FileAccess.WRITE)
			file.store_string("{}")
			file.close()
			signalled = true
	gw.stop_listening()
	if k != null and is_instance_valid(k):
		k.shutdown_kernel()
		if k.nook_miles != null and k.nook_miles.has_method("bind_session"):
			k.nook_miles.call("bind_session", null)
		if k.ugc_registry != null:
			k.ugc_registry.catalog = null
		if k.session != null:
			k.session._modules.clear()
			k.session._ephemeral_modules.clear()
	k = null
	if is_instance_valid(game):
		if game.get_parent() != null:
			game.get_parent().remove_child(game)
		game.free()
	game = null
	catalog = null
	await process_frame
	quit(1 if failed else 0)
