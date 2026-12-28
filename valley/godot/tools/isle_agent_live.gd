extends "res://tools/isle_home_routine_check.gd"
## Temporary real game loop for the unpacked agent package. Never use a real save.

const MakerLive = preload("res://scripts/valley_character_maker.gd")


func _run() -> void:
	var ready := OS.get_environment("MV_TEST_READY")
	var persist_slot := OS.get_environment("MV_TEST_PERSIST_SLOT").strip_edges()
	var is_volatile := "--volatile-world" in OS.get_cmdline_user_args()
	if ready.is_empty() or (not is_volatile and persist_slot.is_empty()):
		quit(2)
		return
	var game := (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(game)
	for i in 18:
		await process_frame
	k = game.get("isle_kernel")
	if k == null or (is_volatile and not k.session.volatile_mode):
		quit(2)
		return
	var gw := k.resident_gateway
	var test_port := int(OS.get_environment("MV_TEST_PORT"))
	if test_port > 0 and gw.tcp_disabled_by_flag:
		gw.tcp_disabled_by_flag = false
	var ready_payload: Dictionary = {}
	if not persist_slot.is_empty():
		var is_reopen := (k.onboarding.phase == "active" and k.residents != null and k.residents.list_resident_ids().size() >= 3)
		if not is_reopen:
			k.ui_root.onboarding_ui.chosen_lake = true
			k._on_checkin_completed("小满", "clover", "north", 1)
			k.ui_root.dialogue.close_dialogue()
			if k.villagers.cabin_pending:
				k._do_place_partner_cabin(k.tile_map.get_plaza_cabin_cell(), false)
			_pitch_near_spawn()
			if k.autonomy.is_partner_in_cabin("starter_uchi"):
				k.autonomy.emerge_partner_from_cabin("starter_uchi", k.world_props, 0.0)
			var rec3 := MakerLive.read_recipe(MakerLive.from_seed(303, true))
			var cr3 := k.create_resident("小满三号", rec3, "classic", "home_clover")
			check(bool(cr3.get("ok", false)), "create_resident_live", cr3)
			var cid3 := String(cr3.get("char_id", ""))
			# Spawn 2 walkable ground items near Partner Cabin porch & seed modest wallets for TCP pickup/sell/buy E2E
			var hc_a: Array = k.villagers.roster["starter_uchi"].get("house_cell", [0, 0])
			var cab_origin := Vector2i(int(hc_a[0]) + 1, int(hc_a[1]) + 4)
			var pick_cells: Array[Vector2i] = []
			for rad in range(0, 6):
				for dz in range(-rad, rad + 1):
					for dx in range(-rad, rad + 1):
						var cc := Vector2i(cab_origin.x + dx, cab_origin.y + dz)
						if pick_cells.has(cc) or not k.tile_map.in_bounds(cc.x, cc.y):
							continue
						if not k.tile_map.get_walkable_land(cc.x, cc.y):
							continue
						if not k.tile_map.get_any_placement_at(cc.x, cc.y).is_empty():
							continue
						if not k.trees._can_drop_at(cc.x, cc.y):
							continue
						pick_cells.append(cc)
						if pick_cells.size() >= 2:
							break
					if pick_cells.size() >= 2:
						break
				if pick_cells.size() >= 2:
					break
			var b_pick := pick_cells[0] if pick_cells.size() >= 1 else cab_origin
			var c_pick := pick_cells[1] if pick_cells.size() >= 2 else Vector2i(cab_origin.x + 1, cab_origin.y)
			k.session.commit_op("system", "seed_p3_tcp_e2e", func() -> Dictionary:
				k.trees.spawn_ground_item(b_pick.x, b_pick.y, "shell_conch", 1)
				k.trees.spawn_ground_item(c_pick.x, c_pick.y, "shell_coral", 1)
				k.get_resident_wallet("starter_uchi").credit_bells(2500, false)
				k.get_resident_wallet(cid3).credit_bells(2500, false)
				return {"ok": true}
			)
			var shop_offers: Array = []
			for sk_id in k.villagers.cabin.stock.keys():
				var iid := String(sk_id)
				var pr := int(k.db.get_item(iid).get("buy_price", 0))
				if pr > 0 and pr <= 2200:
					shop_offers.append({"item_id": iid, "stock_id": String(k.villagers.cabin.stock[sk_id]), "price": pr})
				if shop_offers.size() >= 2:
					break
			for i in 12:
				await process_frame
			k.ui_root.close_all_modals()
			check(gw.start_listening_from_kernel(test_port), "loopback")
			var tok_a := String(gw.issue_credential("clover").get("token", ""))
			var tok_b := String(gw.issue_credential("starter_uchi").get("token", ""))
			var tok_c := String(gw.issue_credential(cid3).get("token", ""))
			# Force persist of freshly issued gateway credentials before returning ready
			k.session.commit_op("system", "persist_p3_tokens", func() -> Dictionary:
				return {"ok": true}
			)
			ready_payload = {
				"port": gw.active_port,
				"reopened": false,
				"clover": tok_a,
				"starter_uchi": tok_b,
				"res_id": cid3,
				"res_token": tok_c,
				"residents": k.list_resident_ids(),
				"b_pick": [b_pick.x, b_pick.y],
				"c_pick": [c_pick.x, c_pick.y],
				"shop_offers": shop_offers,
			}
		else:
			if k.autonomy.is_partner_in_cabin("starter_uchi"):
				k.autonomy.emerge_partner_from_cabin("starter_uchi", k.world_props, 0.0)
			for i in 12:
				await process_frame
			k.ui_root.close_all_modals()
			check(gw.start_listening_from_kernel(test_port), "loopback_reopen")
			ready_payload = {
				"port": gw.active_port,
				"reopened": true,
				"residents": k.list_resident_ids(),
			}
	else:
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
		check(gw.start_listening_from_kernel(test_port), "loopback")
		ready_payload = {
			"port": gw.active_port,
			"clover": gw.issue_credential("clover").token,
			"starter_uchi": gw.issue_credential("starter_uchi").token,
		}
	var f := FileAccess.open(ready, FileAccess.WRITE)
	f.store_string(JSON.stringify(ready_payload))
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
