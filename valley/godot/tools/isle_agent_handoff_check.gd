extends "res://tools/isle_home_routine_check.gd"
## Deterministic route checks. The full game loop for MCP tests is in isle_agent_live.gd.


func _run() -> void:
	path = OS.get_user_data_dir().path_join("agent_%d" % Time.get_ticks_usec())
	_open()
	k.player_controller.set_process(false)
	catalog.load_all()
	k.interior_stage.catalog = catalog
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
	k.wallet.credit_bells(3000)
	k.teleport_player_to_cell(k._get_initial_spawn_cell())
	await physics_frame
	await physics_frame
	await _handoff()
	k.queue_free()
	await process_frame
	print("[SUMMARY] agent handoff passed=%d failed=%d" % [passed, failed])
	quit(1 if failed else 0)


func _handoff() -> void:
	var life := k.hero_life
	var gw := k.resident_gateway
	var local_scene: Dictionary = gw._handle_observe("clover").isle.scene
	check(local_scene.home.size() == 2 and local_scene.body.energy == "精力充足", "real home and needs")
	var manager := login("starter_uchi", 2)
	check(gw._execute_method(manager, "self.look", {}).get("reason") == "invalid_lease", "capture requires active lease")
	var cross := {"lease_id": manager.lease_id, "char_id": "clover"}
	check(gw._execute_method(manager, "self.look", cross).get("reason") == "forbidden_cross_resident_access", "camera bound to resident")
	check(gw._execute_method(manager, "self.look", {"lease_id": manager.lease_id}).get("reason") == "render_unavailable", "no image without renderer")
	var other: Dictionary = gw._handle_observe("starter_uchi").isle.scene
	check(not other.has("inventory") and not other.has("body") and not other.has("home"), "manager privacy")
	check(not submit(manager, "start_activity", {"kind": "read"}, "wrong").ok, "role boundary")
	for option in life.routine.options(k, life.targets(k)):
		if option.kind == "read":
			check(life.start(k, option), "local chooses reading")
			break
	_frames(600, "take_book")
	var id: String = life.plan.action_id
	var hero := login("clover", 1)
	check(life.activity == "take_book" and life.plan.action_id == id, "lease preserves local route")
	_frames(300, "read")
	_frames(25)
	check(k._indoor_seated and life.activity == "read", "seated")
	check(not submit(hero, "cancel_activity", {"action_id": "old"}, "late").ok, "stale cancellation")
	check(not submit(hero, "start_activity", {"kind": "sit", "action_id": id, "uid": "gone"}, "gone").ok and life.plan.action_id == id, "invalid replacement preserves plan")
	var params := {"kind": "sit", "action_id": id}
	var sit := submit(hero, "start_activity", params, "change")
	check(sit.ok and submit(hero, "start_activity", params, "change").get("replayed", false), "replace once", sit)
	_frames(200, "sit")
	check(life.activity == "sit" and life.book_source.is_empty() and life.outcomes.front().state == "interrupted", "switch while seated", life.status())
	life.interrupt(k, true)
	check(life.plan.is_empty() and not submit(hero, "start_activity", {"kind": "read"}, "held").ok, "player priority")
	_frames(40)
	var uid := ""
	for item in k.interior_stage.get_room_items():
		if item.id == "furn_bookshelf":
			uid = item.uid
	k._handle_indoor_furniture_interact({"sub": "read", "uid": uid})
	_frames(360, "read")
	check(life.activity == "read" and k._indoor_seated, "player bookshelf uses shared route")
	check(submit(hero, "finish_activity", {"action_id": life.plan.action_id}, "finish").ok, "finish")
	_frames(360)
	check(life.plan.is_empty() and life.outcomes.front().state == "done" and k.player_actor.equipped_prop_id != "book", "book returned")
	_frames(24)
	check(k.pockets.add_item("shoes_canvas", 1, -1, "", {"dye":4}).ok, "dyed shoes")
	for entry in gw._handle_observe("clover").isle.scene.inventory:
		if entry.item.id == "shoes_canvas":
			var worn := submit(hero, "wear", {"slot":entry.slot, "item":entry.item}, "shoes")
			check(worn.ok and k.closet.equipped_variant.shoes == 4 and k.closet.equipped.shoes == "shoes_canvas", "retain dye", worn)
	check(not submit(hero, "wear", {"part":"hat", "garment_id":"shoes_canvas"}, "mismatch").ok, "reject incompatible slot")
	var hero_closet_before := k.closet.to_dict()
	var mgr_wear := submit(manager, "wear", {"part": "hat", "garment_id": ""}, "mgr_self_wear")
	check(mgr_wear.ok and k.closet.to_dict() == hero_closet_before, "manager dresses self without touching hero closet", mgr_wear)
	check(not submit(manager, "wear", {"slot": 0, "item": {"id": "shoes_canvas", "qty": 1, "variant": "", "meta": {"dye": 4}}}, "mgr_other_pocket").ok, "cannot dress from another resident's pocket")
	_check_stock_reply()
	await _decorate_rooms(hero)
	var edge := submit(hero, "walk", {"destination": "shore"}, "coast")
	check(edge.ok and edge.has("destination_cell"), "semantic shore", edge)
	await physics_frame
	await physics_frame
	_frames(600)
	check(life.outcomes.front().get("cell") == edge.get("destination_cell") and life.outcomes.front().state == "done", "walk ends at shore", life.status())
	if edge.has("water"):
		var water := submit(hero, "walk", {"cx": edge.water[0], "cz": edge.water[1]}, "water")
		check(water.get("terrain") == "lake", "explain unwalkable water", water)
	var trip := submit(hero, "start_activity", {"kind": "shop"}, "browse")
	# Cross the initial acre window. Newly built ground enters the physics world next tick.
	await physics_frame
	await physics_frame
	_frames(900, "shop")
	var shop_scene: Dictionary = gw._handle_observe("clover").isle.scene
	check(trip.ok and shop_scene.site == k.Cabin.SITE and life.activity == "shop", "visit showroom", [trip, life.status(), k.player_actor.position, shop_scene.site])
	var bought := false
	for item in shop_scene.furniture:
		if "buy_display" in item.actions and item.price <= k.wallet.pocket_bells:
			var decision := submit(hero, "buy_display", {"item_id": item.id, "stock_id": item.stock_id}, "purchase")
			bought = decision.ok and not k.villagers.cabin.stock.has(item.id)
			break
	check(bought, "buy a real display while browsing")
	var rod := {"item_id": "tool_flimsy_rod", "stock_id": k.villagers.cabin.stock.tool_flimsy_rod}
	check(submit(hero, "buy_display", rod, "wrong_room").get("required_room") == "right", "no cross-room buying")
	for room in ["right", "clothes", "left", "upstairs", "main"]:
		trip = submit(hero, "start_activity", {"kind": "shop", "room": room, "action_id": trip.get("action_id", "")}, "browse_" + room)
		_frames(900, "shop")
		check(trip.ok and life.activity == "shop" and k.interior_stage.room_id == room, "browse " + room, [trip, life.status()])
	var wrong := submit(hero, "start_activity", {"kind":"decorate","action_id":"old"}, "late_move")
	check(wrong.get("reason") == "activity_changed" and life.plan.get("action_id") == trip.action_id, "stale command cannot send resident home")
	var go := {"kind":"decorate", "room":"back", "action_id":trip.action_id}
	var back := submit(hero, "start_activity", go, "shop_to_bedroom")
	check(back.ok and submit(hero, "start_activity", go, "shop_to_bedroom").get("replayed", false), "one route from shop", back)
	await physics_frame
	await physics_frame
	_frames(1800, "decorate")
	check(life.activity == "decorate" and k.interior_stage.room_id == "back" and k.interior_stage.site_id == "home:player", "shop to back room via both doors", life.status())
	if not back.ok or life.activity != "decorate":
		return
	var lamp_uid := ""
	var cot_uid := ""
	for item in gw._handle_observe("clover").isle.scene.furniture:
		if item.id == "camp_cot" and "rest" in item.actions and "sleep" in item.actions:
			cot_uid = item.uid
		if item.id == "camp_lantern" and not item.get("is_on", true):
			lamp_uid = item.uid
	check(not lamp_uid.is_empty() and not cot_uid.is_empty(), "bed available and lamp stays off after re-entry")
	check(not submit(hero, "start_activity", {"kind":"rest","uid":lamp_uid,"action_id":back.action_id}, "nonbed").ok and life.activity == "decorate", "reject unsuitable bed before ending decoration")
	k.villagers.life.energy = 40.0
	var nap := submit(hero, "start_activity", {"kind":"rest","uid":cot_uid,"action_id":back.action_id}, "nap")
	_frames(360)
	check(nap.ok and k._indoor_seated and k.villagers.life.mode == "rest" and k.villagers.life.bed.get("uid") == cot_uid and life.plan.is_empty(), "walk to cot and rest", [nap, life.status()])
	gw._agent_queues["clover"] = [{"verb": "walk"}]
	var cancel_rest = gw._execute_method(hero, "action.cancel", {"lease_id":hero.lease_id})
	check(cancel_rest.ok and cancel_rest.cleared_queue_count == 1 and k.villagers.life.mode == "rest", "cancel clears queue without interrupting rest", cancel_rest)
	gw._agent_queue_paused["clover"] = true
	var wake_step := {"verb":"set_rest", "args":{"mode":"awake"}, "request_id":"wake", "epoch":gw.get_world_epoch(), "lease_id":hero.lease_id, "queue_mode":"append"}
	var wake_queued = gw._handle_action_submit(hero, "clover", wake_step, Time.get_ticks_msec())
	var wake_resume = gw._execute_method(hero, "action.resume", {"lease_id":hero.lease_id})
	var awake: Dictionary = wake_resume.get("dispatched", {})
	check(wake_queued.ok and wake_resume.ok and awake.get("ok", false), "queued wake can dispatch while resting", wake_resume)
	_frames(30)
	check(awake.get("ok", false) and k.villagers.life.mode == "awake" and not k._indoor_seated, "get up from bed", awake)
	var shopping := submit(hero, "start_activity", {"kind":"shop","room":"clothes"}, "to_clothes")
	_frames(1800, "shop")
	check(shopping.ok and life.activity == "shop" and k.interior_stage.room_id == "clothes", "bedroom to clothing room", life.status())
	var queue_args := {"request_id":"queue_test", "verb":"walk", "args":{"pid":k.tile_map.placements.keys()[0]}, "queue_mode":"append","epoch":gw.get_world_epoch(),"lease_id":hero.lease_id}
	var queued = gw._handle_action_submit(hero, "clover", queue_args, Time.get_ticks_msec())
	var resumed = gw._execute_method(hero, "action.resume", {"lease_id":hero.lease_id})
	check(queued.ok and resumed.ok and resumed.queue_len == 1 and resumed.dispatched.is_empty(), "busy resume preserves walk", resumed)
	var cancelled = gw._execute_method(hero, "action.cancel", {"lease_id":hero.lease_id})
	check(cancelled.ok and cancelled.cancelled and cancelled.cleared_queue_count == 1 and life.plan.is_empty(), "cancel stops shopping and clears queue", cancelled)
	_frames(30)
	var home: Array = gw._handle_observe("clover").isle.scene.get("home", [])
	check(home.any(func(item): return item.uid == cot_uid and item.room == "back") and home.any(func(item): return item.uid == lamp_uid and not item.is_on), "outdoor home includes bed and lamp in back room", home)
	check(home.any(func(item): return item.id == "furn_potted_plant" and item.actions.is_empty()), "decorative objects stay visible outdoors", home)
	k.villagers.life.energy = 5.0
	var bedtime := submit(hero, "start_activity", {"kind":"sleep", "room":"back", "uid":cot_uid}, "sleep_in_back")
	await physics_frame
	await physics_frame
	_frames(600)
	check(bedtime.ok and k.villagers.life.mode == "sleep" and k.villagers.life.bed.get("uid") == cot_uid and k._indoor_seated, "return from outdoors to specific bedroom", life.status())
	check(submit(hero, "set_rest", {"mode":"awake"}, "wake_sleep").ok and k.villagers.life.bed.is_empty(), "wake clears bed identity")
	_frames(30)
	var departure := submit(hero, "start_activity", {"kind":"shop"}, "interrupted_departure")
	life.interrupt(k, true)
	_frames(180)
	check(departure.ok and life.plan.is_empty() and k.interior_stage.site_id == "home:player" and k.interior_stage.room_id == "back", "player interrupts before departure")
	check(k.session.validate_all_modules().is_empty(), "valid after rest and light changes")


func _check_stock_reply() -> void:
	var cabin := k.villagers.cabin
	var previous := cabin.last_shown.duplicate()
	cabin.last_shown["canvas_dress"] = k.clock.high_water_day_key
	var question := "今天有新款裙子吗？"
	var name := k.db.get_item_name("canvas_dress")
	check(name in k.hero_life.Living._answer(k, question), "offer a real arrival")
	var id: String = cabin.stock["canvas_dress"]
	cabin.stock.erase("canvas_dress")
	check(name not in k.hero_life.Living._answer(k, question), "do not advertise sold stock")
	cabin.stock["canvas_dress"] = id
	cabin.last_shown = previous


func _decorate_rooms(hero: Dictionary) -> void:
	var life := k.hero_life
	check(not submit(hero, "start_activity", {"kind":"decorate", "room":"back"}, "locked").ok, "locked room")
	for stage in [2, 3]:
		k.wallet.abd_bells += k.home.loan_balance
		check(k.home.pay_loan(k.home.loan_balance, k.wallet, true, k.nook_miles).ok, "pay before expansion")
		check(k.home.request_house_upgrade(k.onboarding, true, k.tile_map).ok, "expand home")
	var task := submit(hero, "start_activity", {"kind":"decorate", "room":"back"}, "decor")
	await physics_frame
	await physics_frame
	_frames(900, "decorate")
	check(task.ok and life.activity == "decorate" and k.interior_stage.room_id == "back", "walk to back room", life.status())
	var args := {"room":"back", "kind":"place", "x2":-4, "z2":-3}
	for i in k.pockets.capacity:
		var item: Dictionary = k.pockets.get_slot(i)
		if item.get("id") == "camp_lantern":
			args.slot = i
			args.item = item.duplicate(true)
			break
	check(not submit(hero, "decorate", args.merged({"room":"main"}, true), "cross").ok, "reject remote edits")
	var lamp := submit(hero, "decorate", args, "place")
	check(lamp.ok, "place in back room", lamp)
	if lamp.ok:
		check(not submit(hero, "decorate", args, "stale").ok, "stale item")
		var uid: String = lamp.placed.uid
		var stow := {"kind":"stow", "room":"back", "uid":uid}
		check(submit(hero, "decorate", stow, "remove").ok, "stow lamp")
		var layout: Dictionary = k.resident_gateway._handle_observe("clover").isle.scene.layout
		var restored := false
		for entry in layout.storage:
			if entry.item.id == "camp_lantern":
				args.slot = entry.slot
				args.item = entry.item
				args.source = "storage"
				restored = submit(hero, "decorate", args, "restore").ok
				break
		check(restored, "return stored lamp to room", layout.storage)
		var things: Array = k.resident_gateway._handle_observe("clover").isle.scene.furniture
		var lamp_now: Dictionary = things.front()
		var light := {"room":"back", "uid":lamp_now.uid, "on":false}
		check(lamp_now.get("is_on", false) and "set_light" in lamp_now.actions, "lamp advertises switch")
		check(not submit(hero, "set_light", light.merged({"room":"main"}, true), "wronglight").ok, "reject light in wrong room")
		var off := submit(hero, "set_light", light, "off")
		check(off.ok and off.changed and not k.home.get_lamp_state("back", lamp_now.uid) and not k.interior_stage.is_furniture_light_on(lamp_now.uid), "lamp switches in scene and save", off)
		check(submit(hero, "set_light", light, "off").get("replayed", false) and not submit(hero, "set_light", light, "offagain").get("changed", true), "retries cannot reverse the switch")
	_place("back", "camp_cot", 5, 2)
	_place("back", "furn_potted_plant", 1, 5)
	k.interior_stage.reconcile(false)
	check(k.session.validate_all_modules().is_empty(), "valid after decor")
	var next := submit(hero, "start_activity", {"kind":"decorate","room":"main","action_id":task.get("action_id","")}, "decor_main")
	_frames(600, "decorate")
	check(next.ok and life.activity == "decorate" and k.interior_stage.room_id == "main", "return via door", life.status())
	check(submit(hero, "finish_activity", {"action_id":next.get("action_id","")}, "end_decor").ok, "finish decorating")
	_frames(24)
