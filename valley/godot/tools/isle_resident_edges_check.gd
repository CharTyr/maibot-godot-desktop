extends "res://tools/isle_agent_handoff_check.gd"
## Exercise the state after operations have completed, including disconnected residents.


const Lines = preload("res://scripts/isle/social/isle_manager_lines.gd")


func _handoff() -> void:
	await _check_greeting()
	var hero := login("clover", 1)
	var life := k.hero_life
	var gw := k.resident_gateway
	_place("main", "camp_cot", 5, 4)
	var route := submit(hero, "start_activity", {"kind": "decorate"}, "home")
	await physics_frame
	await physics_frame
	_frames(900, "decorate")
	check(route.ok and life.activity == "decorate", "arrive home")
	if life.activity != "decorate":
		return
	var scene: Dictionary = gw._handle_observe("clover").isle.scene
	var uid := ""
	for item in scene.furniture:
		if item.id == "camp_cot":
			uid = item.uid
	var lamp := {}
	for item in scene.inventory:
		if item.item.id == "camp_lantern":
			lamp = item
	var place := {"kind": "place", "room": "main", "slot": lamp.slot, "item": lamp.item, "x2": -7, "z2": 2}
	var lamp_uid := ""
	var placed := submit(hero, "decorate", place, "place")
	check(placed.ok, "place lamp", placed)
	if placed.ok:
		var light := {"uid": placed.placed.uid, "room": "main", "on": false}
		k.session.read_only = true
		k._handle_indoor_furniture_interact({"sub": "toggle_light", "uid": light.uid})
		k.session.read_only = false
		check(k.home.get_lamp_state("main", light.uid) and k.interior_stage.is_furniture_light_on(light.uid), "rejected player toggle preserves lamp and room")
		var off := submit(hero, "set_light", light, "lamp_off")
		check(off.ok and not k.interior_stage.is_furniture_light_on(light.uid), "lamp off")
		var moved := submit(hero, "decorate", {"kind": "move", "room": "main", "uid": light.uid, "x2": -6, "z2": 2}, "move_lamp")
		check(moved.ok and not k.interior_stage.is_furniture_light_on(light.uid), "moving lamp keeps it off", moved)
		var stored := submit(hero, "decorate", {"kind": "stow", "room": "main", "uid": light.uid}, "stow")
		check(stored.ok and not k.home.rooms.main.get("lamp_states", {}).has(light.uid), "stowing removes old lamp reference", stored)
		for item in gw._handle_observe("clover").isle.scene.layout.storage:
			if item.item.id == "camp_lantern":
				var restored := submit(hero, "decorate", place.merged({"source": "storage", "slot": item.slot, "item": item.item}, true), "restore")
				if restored.ok:
					lamp_uid = restored.placed.uid
					check(not k.interior_stage.is_furniture_light_on(lamp_uid), "stored lamp remembers off state")
		check(not lamp_uid.is_empty(), "withdraw exact stored lamp")
		var again := submit(hero, "decorate", {"kind": "stow", "room": "main", "uid": light.uid}, "stow")
		check(again.get("replayed", false) and k.home.storage_items.is_empty(), "replaying stow cannot remove the restored lamp")
		check(not submit(hero, "set_light", light.merged({"on": true}, true), "stale_light").ok, "old light handle cannot affect new placement")
	_check_table(hero)
	_check_hearth()
	k.villagers.life.energy = 35.0
	var sleep_route := submit(hero, "start_activity", {"kind": "sleep", "uid": uid, "action_id": route.action_id}, "bed")
	_frames(450)
	check(sleep_route.ok and k.villagers.life.mode == "sleep", "sleep on designated bed", sleep_route)
	gw.revoke_resident("clover")
	check(life.local(k), "resident returned to local control")
	life._show_rest(k)
	var bubble := k.player_actor.active_bubble_info
	check(bubble.get("emote") == "sleep" and bubble.get("full_text") == "", "rest uses a moon without speech", bubble)
	k.villagers.life.energy = 99.99
	_frames(1200)
	check(k.villagers.life.mode == "awake" and not k._indoor_seated, "wakes normally after disconnect")
	_frames(2400)
	check(not k.interior_stage.is_active and not life.busy(k), "local resident can resume the day after waking", life.status())
	check(k.session.validate_all_modules().is_empty(), "valid world")
	var old := k.home.to_dict()
	old.rooms.main.lamp_states["rf_retired"] = false
	var migrated = k.home.get_script().new()
	migrated.from_dict(old)
	check(not migrated.rooms.main.lamp_states.has("rf_retired") and not migrated.get_lamp_state("main", lamp_uid), "load discards only retired switches")
	await _reload_sleep(uid, lamp_uid)
	_check_cafe()


func _reload_sleep(bed: String, lamp: String) -> void:
	var hero := login("clover", 3)
	k.villagers.life.energy = 10.0
	var route := submit(hero, "start_activity", {"kind": "sleep", "uid": bed}, "bed_again")
	await physics_frame
	await physics_frame
	_frames(600)
	check(route.ok and k.villagers.life.mode == "sleep", "sleep before reload", route)
	k.queue_free()
	await process_frame
	now += 20
	_open()
	k.player_controller.set_process(false)
	k.interior_stage.catalog = catalog
	k.hero_life.resume(k)
	check(k.villagers.life.bed.get("uid") == bed and k._indoor_seated, "same bed on reload")
	check(not lamp.is_empty() and not k.home.get_lamp_state("main", lamp) and not k.interior_stage.is_furniture_light_on(lamp), "light state persisted after reload")
	var online := login("clover", 4)
	check(submit(online, "set_rest", {"mode": "awake"}, "awake_reload").ok, "connected agent wakes after reload")
	_frames(150)
	check(k.interior_stage.is_active and not k._indoor_seated, "agent stays in bedroom after reconnect and wake")
	k.hero_life.interrupt(k, true)
	k.resident_gateway.revoke_resident("clover")
	_frames(180)
	check(k.interior_stage.is_active, "player takeover cancels automatic departure")


func _check_table(hero: Dictionary) -> void:
	k.pockets.add_item("furn_wooden_table", 1)
	k.pockets.add_item("furn_desk_lamp", 1, -1, "", {"locked": true})
	var table := ""
	var desk_lamp := ""
	for id in ["furn_wooden_table", "furn_desk_lamp"]:
		for i in k.pockets.capacity:
			if k.pockets.get_slot(i).get("id") != id:
				continue
			var res := k.home.apply_interior_op({"kind": "place", "room_id": "main", "x2": -11, "z2": -8, "source_idx": i}, k.pockets, k.db)
			check(res.ok, "place " + id, res)
			if not res.ok:
				return
			if table.is_empty():
				table = res.placed.uid
			else:
				desk_lamp = res.placed.uid
				check(res.host_uid == table, "protected light on table")
			break
	k.interior_stage.reconcile(false)
	var before := k.home.to_dict()
	var move := submit(hero, "decorate", {"kind": "move", "room": "main", "uid": table, "x2": -10, "z2": -8}, "carry")
	check(move.get("reason") == "protected_surface" and before == k.home.to_dict(), "no indirect move of locked light", move)
	var stow := submit(hero, "decorate", {"kind": "stow", "room": "main", "uid": table}, "box")
	check(stow.get("reason") == "protected_surface" and before == k.home.to_dict(), "no indirect stow of locked light", stow)

	# The player may pack the table, retaining the lock and switch on the lamp.
	k.home.set_lamp_state("main", desk_lamp, false)
	var op := {"kind": "stow", "room_id": "main", "uid": table, "prefer_pocket": true}
	var packed := k.home.apply_interior_op(op, k.pockets, k.db)
	check(packed.ok and not k.home.rooms.main.lamp_states.has(desk_lamp), "player can pack table and remove switch", packed)
	var meta := {}
	for item in k.pockets.slots:
		if item.get("id") == "furn_desk_lamp":
			meta = item.meta
	check(meta.get("locked", false) and meta.get("lamp_on") == false, "pocket keeps lock and switch together", meta)
	k.interior_stage.reconcile(false)


func _check_hearth() -> void:
	_place("main", "rug_harvest_hearth", 1, 5)
	_place("main", "furn_harvest_hearth", 1, 6)
	var stage := k.interior_stage
	stage.reconcile(false)
	for item in stage.get_room_items():
		if item.id == "rug_harvest_hearth":
			var node := stage.get_furniture_node(item.uid)
			check(node != null and node.find_child("HearthFlame", true, false) == null and node.find_child("HearthGlow", true, false) == null, "harvest rug has no fire")
		if item.id != "furn_harvest_hearth":
			continue
		var entry := stage.get_furniture_entry(item.uid)
		var options := k.resolve_world_actions({"ok": true, "pos": entry.world_pos})
		var matches := options.filter(func(o): return o.get("sub") == "hearth" and o.uid == item.uid)
		check(matches.size() == 1 and not options.any(func(o): return o.get("sub") == "toggle_light"), "hearth uses fire control", options)
		if matches.is_empty():
			continue
		k._handle_indoor_furniture_interact(matches[0])
		check(not stage.is_furniture_hearth_lit(item.uid) and not k.home.get_hearth_state("main", item.uid), "player can extinguish hearth")
		var stow := k.home.apply_interior_op({"kind": "stow", "room_id": "main", "uid": item.uid, "prefer_pocket": true}, k.pockets, k.db)
		check(stow.ok and not k.home.rooms.main.hearth_states.has(item.uid), "hearth switch removed when packed")
		_place("main", item.id, 1, 6)
		stage.reconcile(false)
		var new_uid := stage.pick_placed_item_uid_at_world(entry.world_pos.x, entry.world_pos.z)
		check(not new_uid.is_empty() and new_uid != item.uid and not stage.is_furniture_hearth_lit(new_uid), "hearth stays extinguished after placement")


func _check_symbol_only(actor: ValleyResidentActor, role: String) -> void:
	# The HUD reads full_text while the world mesh renders the current page.
	for sample in ["短句", "测试".repeat(10)]:
		var info := actor.show_pixel_bubble("happy", sample, 12.0)
		check(info.get("emote") == "happy" and info.get("text") == "" and info.get("full_text") == "" and actor._bubble_pages.is_empty(), role + " blocks direct preset text before pagination")
	actor.clear_pixel_bubble()


func _check_greeting() -> void:
	k.autonomy.emerge_partner_from_cabin("starter_uchi", k.world_props)
	var manager := k.world_props.get_npc_actor("starter_uchi")
	_check_symbol_only(k.player_actor, "hero")
	_check_symbol_only(manager, "manager")
	var choices := k.resolve_world_actions({"ok": true, "pos": manager.current_anchor_pos})
	var kinds := choices.map(func(option): return option.kind)
	check("partner_chat" in kinds and "gift_villager" in kinds and "manager_services" in kinds and "npc" in kinds, "manager actions remain reachable", kinds)
	k._talk_to_npc("starter_uchi")
	check(not k.ui_root.dialogue.is_open, "greeting does not open scripted dialogue")
	var bubble := manager.active_bubble_info
	check(bubble.get("full_text") == "" and not bubble.get("emote", "").is_empty(), "manager greets with just a symbol", bubble)
	check(k.autonomy.get_owner("starter_uchi") != "player", "greeting releases manager")
	if k.ui_root.dialogue.is_open:
		k.ui_root.dialogue.close_dialogue()
	for text in ["你好！", "谢谢", "我换上新买的裙子啦", "你喜欢钓鱼吗？", "我的衣服好看吗？", "明天见，家具我再想想", "今天天气怎么样？", "晚安", "试衣间好大呀", "我知道怎么钓鱼了", "我还有钓竿，准备去钓鱼", "今天在柜台看了好几件家具", "你喜欢新款裙子吗？"]:
		check(k.hero_life.Living._answer(k, text).is_empty(), "no scripted small talk: " + text)
	var cases := {
		"怎么钓鱼？": Lines.FISHING, "衣服可以试穿吗？": Lines.CLOTHES, "买家具要去柜台吗？": Lines.FURNITURE,
		"帽子能试吗？": Lines.CLOTHES, "鱼竿卖多少 G？": Lines.ROD % k.db.get_item("tool_flimsy_rod").buy_price,
		"种子放在哪儿？": Lines.SUPPLIES, "钓竿多少钱？": Lines.ROD % k.db.get_item("tool_flimsy_rod").buy_price,
	}
	for question in cases:
		check(k.hero_life.Living._answer(k, question) == cases[question], "service: " + question)
	var stock := k.villagers.cabin.stock
	var rod: String = stock.tool_flimsy_rod
	stock.erase("tool_flimsy_rod")
	check(k.hero_life.Living._answer(k, "还有钓竿吗？") == Lines.ROD_SOLD, "report sold rod")
	stock.tool_flimsy_rod = rod
	k._open_manager_services()
	check(k.ui_root.dialogue.is_open and k.ui_root.dialogue._full_text == Lines.SERVICES, "service menu retains prompt")
	k.ui_root.dialogue.close_dialogue()
	check(k.player_actor.active_bubble_info.get("full_text") == "", "no player greeting text")
	var owner := login("starter_uchi", 8)
	var origin := k.player_actor.global_position
	k.player_actor.global_position = manager.global_position + Vector3.RIGHT
	var greeting := submit(owner, "talk", {"text": "早呀"}, "hello")
	check(manager.active_bubble_info.get("full_text") == "早呀", "connected manager speaks her own line")
	check(greeting.ok and greeting.has("reply_emote") and not greeting.has("reply"), "offline hero can only react", greeting)
	await create_timer(1.7).timeout
	var reaction := k.player_actor.active_bubble_info
	check(reaction.get("emote") == "happy" and reaction.get("full_text") == "", "hero reaction reaches actor", reaction)
	var second := submit(owner, "talk", {"text": "晚安"}, "goodnight")
	check(second.get("reply_emote") == "sleep", "pending reaction is a symbol", second)
	login("clover", 9)
	k.resident_gateway.revoke_resident("clover")
	k.player_actor.clear_pixel_bubble()
	await create_timer(1.7).timeout
	check(k.player_actor.active_bubble_info.is_empty(), "reconnect and release cancel old response")
	k.resident_gateway.revoke_resident("starter_uchi")
	var online_hero := login("clover", 10)
	var question := "衣服可以试穿吗？"
	var service := submit(online_hero, "talk", {"text": question}, "service")
	check(service.ok and not service.has("reply") and not String(service.get("reply_emote", "")).is_empty() and k.player_actor.active_bubble_info.get("full_text") == question, "connected hero speaks; offline manager stays non-verbal", service)
	await create_timer(1.7).timeout
	check(manager.active_bubble_info.get("full_text") == "" and not String(manager.active_bubble_info.get("emote", "")).is_empty(), "offline manager reacts with silent pixel emote only", manager.active_bubble_info)
	k.resident_gateway.revoke_resident("clover")
	k.player_actor.global_position = origin


func _check_cafe() -> void:
	k.exit_interior()
	var opened := k.cafe.try_open_seaside_cabin(k.tile_map, 3, k.clock.get_current_day_key(), k.mailbox, k.get_player_cell())
	check(opened.ok and k.enter_cafe_shop().ok, "visit cafe for greeting", opened)
	var actor = k.interior_stage._indoor_npc_actors.get("starter_uchi")
	check(is_instance_valid(actor), "manager visiting cafe")
	if is_instance_valid(actor):
		_check_symbol_only(actor, "cafe manager")
		k._on_pending_action_arrived({"kind": "cafe_cameo_chat", "npc_id": "starter_uchi"})
		check(not k.ui_root.dialogue.is_open and actor.active_bubble_info.get("full_text") == "" and actor.active_bubble_info.get("emote") == "coffee", "cafe greeting uses coffee symbol")
