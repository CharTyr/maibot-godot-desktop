extends "res://tools/home_visit_fixture.gd"


func check(k: IsleKernel) -> void:
	for tier in ["default","assist","full"]:
		for op in ["break_rock","fell_tree","terraform","relocate_home","claim_mail","storage"]:
			_assert(not Ops.allowed(op,"outdoors",tier),op)
	_assert(Ops.allowed("water","outdoors","default") and not Ops.allowed("water","home:main","full"),"zone")
	_assert(Ops.allowed("harvest","outdoors","assist") and not Ops.allowed("harvest","outdoors","default"),"assist")
	_assert(Ops.allowed("move","home:left","full") and not Ops.allowed("move","home:left","assist"),"full")
	for i in 130:
		k.nook_miles.remember_guest("hb_%016x" % i,"assist")
	_assert(k.nook_miles.trusted_guest_tiers.size() == 128 and not k.nook_miles.trusted_guest_tiers.has("hb_0000000000000000"),"LRU")
	k.nook_miles.remember_guest(GUEST,"full")
	k.nook_miles.remember_guest(GUEST,"default")
	_assert(not k.nook_miles.trusted_guest_tiers.has(GUEST),"forget")
	host(k,"full")
	var items: Array = k.home.rooms.main.items
	items.append({"id":"furn_wooden_table","uid":"desk","x2":-3,"z2":0,"rot":0,"meta":{}})
	items.append({"id":"furn_desk_lamp","uid":"lamp","x2":-2,"z2":1,"rot":0,"meta":{}})
	for guard in ["locked","protected","keepsake","occupied","active_table"]:
		items.back().meta = {guard:true}
		if guard == "active_table":
			k._harbor_tables_by_id.test = {"furn_uid":"lamp"}
		var before := items.duplicate(true)
		for action in ["move","rotate","stow"]:
			var res := k.home_visit.ops._indoor({"zone":"home:main","cx":-1,"cz":0,"op":action,"args":{"pid":"desk","cx":0,"cz":0}})
			_assert(res.get("reason") == "protected" and items == before,guard+" blocks group "+action,res)
		k._harbor_tables_by_id.clear()
	items.pop_back()
	items.pop_back()
	var p: Dictionary = k.tile_map.placements.plaza_bench
	p.meta = {"locked":true}
	var msg := {"t":"home_op_req","op":"stow","zone":"outdoors","guest_fp":GUEST,"req_id":"locked","cx":p.cx,"cz":p.cz,"args":{"pid":p.id}}
	_assert(not k.home_visit.ops.authorize(msg).ok and k.tile_map.placements.has(p.id),"host rechecks lock")
	msg.req_id = "far"
	p.meta = {}
	msg.cx = 0
	_assert(not k.home_visit.ops.authorize(msg).ok,"host rechecks distance")
	var tree: Dictionary = {}
	for candidate in k.tile_map.placements.values():
		if k.trees.is_tree_kind(candidate.kind) and int(candidate.get("growth_stage",4)) == 4 and not k.trees.is_fruit_tree(candidate):
			if k.trees.find_free_drop_cells(candidate.cx,candidate.cz,1).size() > 0:
				tree = candidate
				break
	_assert(not tree.is_empty(),"tree fixture")
	if tree.is_empty():
		return
	msg.op = "chop_wood"
	msg.args.pid = tree.id
	msg.cx = tree.cx
	msg.cz = tree.cz
	for op in ["water","hit_rock","chop_wood"]:
		for held in ["","fishing_rod"]:
			k.harbor_peers.add_or_update_peer({"fp_id":GUEST,"zone":"outdoors","held_tool":held})
			msg.req_id = op + "_bad_" + held
			msg.op = op
			msg.held_tool = "camp_axe_iron"
			_assert(k.home_visit.ops.authorize(msg).get("code") == "need_tool","host rejects missing or mismatched tool "+op)
		var prop: String = {"water":"watering_can_golden","hit_rock":"shovel","chop_wood":"camp_axe_iron"}[op]
		msg.held_tool = prop
		_assert(not k.home_visit.ops._held_item(msg,{"held_tool":prop},false).is_empty(),"verified held prop "+op)
	var tree_kind_before := String((k.tile_map.placements[tree.id] as Dictionary).get("kind", ""))
	k.harbor_peers.add_or_update_peer({"fp_id":GUEST,"zone":"outdoors","held_tool":"camp_axe_iron"})
	for i in 4:
		msg.req_id = "wood%d" % i
		var ack := k.home_visit.ops.authorize(msg)
		if i < 3:
			_assert(bool(ack.get("ok", false)), "iron axe chop %d succeeds" % i, ack)
		else:
			_assert(not bool(ack.get("ok", false)), "iron axe 4th chop rejected", ack)
		_assert(not bool(ack.get("felled", false)), "iron axe chop %d never reports felled" % i, ack)
		_assert(k.tile_map.placements.has(tree.id), "tree still exists after chop %d" % i, ack)
	var tree_kind_after := String((k.tile_map.placements[tree.id] as Dictionary).get("kind", ""))
	_assert(tree_kind_after != "stump" and tree_kind_after == tree_kind_before, "4 iron axe chops never fell host tree", tree_kind_after)

	# Reset host mode before VISIT_HOME island vs lake diving regression
	k.home_visit.mode = ""
	k.home_visit.ready = false
	k.session.hosting_home = false
	k.home_visit.facts.clear()
	_check_visit_home_diving(k)


func _check_visit_home_diving(k: IsleKernel) -> void:
	var orig_map := k.tile_map
	var orig_terrain_rev := orig_map.terrain_revision
	var orig_placements_sig := JSON.stringify(orig_map.placements)
	var island_packet := Snapshot.pack(k)
	var island_view := Snapshot.decode(island_packet.manifest, island_packet.blobs)
	_assert(not island_view.is_empty(), "diving island snapshot decoded")
	if island_view.is_empty():
		return

	# 1. Island VISIT_HOME diving
	k.home_visit.mode = "VISIT_HOME"
	k.home_visit.ready = true
	k.home_visit.facts.clear()
	k.harbor_net.current_room_id = "home-DIVEISL"
	_assert(k.home_visit.scene.install(k, island_view), "visit island scene installed for diving")
	Guest.bind_scene(k, true, true)
	_assert(not k.tile_map.is_lake() and k.sea_field != null and not k.sea_field._entry_cells.is_empty(), "visited island sea_field built")
	var host_placements_sig := JSON.stringify(k.tile_map.placements)
	var entry_c: Vector2i = k.sea_field._entry_cells.keys()[0] as Vector2i
	var adj_sea: Vector2i = k.sea_field.get_entry_sea_cell(entry_c)
	k.teleport_player_to_cell(entry_c)

	# (a) Without wetsuit: rejected with non-tour wetsuit toast
	if k.closet.is_wearing_wetsuit():
		k.closet.equip_garment_smart("outfit", "canvas_tee", 0)
	k.ui_root.clear_toast()
	var no_ws := k.enter_water(adj_sea)
	_assert(not bool(no_ws.get("ok", false)) and String(no_ws.get("reason", "")) == "need_wetsuit", "visit island enter_water without wetsuit rejected", no_ws)
	_assert(k.ui_root.hud._toast_text == "请先穿上潜水服再下海潜水哦", "visit island wetsuit toast is not mystery-tour rack copy", k.ui_root.hud._toast_text)

	# (b) With wetsuit: _tick_m5_outdoor_runtime refreshes diving spawns and updates water dive_bubble_count
	k.closet.grant_garment("wetsuit_stripe", 0)
	var wear_r := k.closet.equip_garment_smart("outfit", "wetsuit_stripe", 0)
	_assert(bool(wear_r.get("ok", false)) and k.closet.is_wearing_wetsuit(), "guest equips wetsuit on visited island", wear_r)
	k.diving.active_spawns.clear()
	k._m5_effect_acc = 1.6
	k._tick_m5_outdoor_runtime(0.05, entry_c, k.clock.get_datetime(), k.is_away_from_main_island())
	_assert(k.diving.active_spawns.size() > 0, "visit island _tick_m5_outdoor_runtime spawns sea shadows", k.diving.active_spawns.size())
	var bubble_cnt := int(k.terrain_chunks.mat_water.get_shader_parameter("dive_bubble_count")) if (k.terrain_chunks != null and k.terrain_chunks.mat_water != null) else -1
	_assert(bubble_cnt > 0, "visit island water shader dive_bubble_count > 0", bubble_cnt)

	# (c) Catch a non-pearl sea creature: persists to guest critterpedia & sets home_visit.facts["潜海"], zero terrain pollution
	var target_sid := ""
	for sid_k in k.diving.active_spawns.keys():
		var sd := k.diving.active_spawns[sid_k] as Dictionary
		if not bool(sd.get("is_pearl", false)):
			target_sid = String(sid_k)
			break
	if target_sid.is_empty():
		var dk := maxi(k.clock.get_current_day_key(), k.clock.high_water_day_key)
		var hr := int(k.clock.get_datetime().get("hour", 12))
		var m_now := int(k.clock.get_datetime().get("month", 6))
		for ser in range(64):
			var spec := k.diving.derive_spawn_spec(k.session.world_seed, dk, hr, ser, k.db, k.clock.hemisphere, m_now)
			if not spec.is_empty() and not bool(spec.get("is_pearl", false)):
				var cand_sid := "%d:%d:%d" % [dk, hr, ser]
				if not k.diving.caught.has(cand_sid):
					var sw := k.tile_map.cell_center_world(adj_sea.x, adj_sea.y)
					sw.y = IsleTileMapScript.WATER_SURFACE_Y
					k.diving.active_spawns[cand_sid] = {"spawn_id": cand_sid, "is_pearl": false, "item_id": String(spec["item_id"]), "shadow": int(spec["shadow"]), "speed": 0, "bubble": String(spec["bubble"]), "cell": adj_sea, "world_pos": sw, "vel_xz": Vector2.ZERO, "phase": 0.0}
					target_sid = cand_sid
					break
	_assert(not target_sid.is_empty(), "selected non-pearl sea spawn on visited island")
	var enter_ok := k.enter_water(adj_sea)
	_assert(bool(enter_ok.get("ok", false)), "visit island enter_water succeeds with wetsuit", enter_ok)
	k.swim_state.tick(1.0)
	var target_wp: Vector3 = (k.diving.active_spawns[target_sid] as Dictionary)["world_pos"] as Vector3
	k.player_actor.current_anchor_pos = target_wp
	var dive_ok := k.start_dive()
	_assert(bool(dive_ok.get("ok", false)), "visit island start_dive succeeds", dive_ok)
	var catch_r := k.resolve_dive_catch_op()
	_assert(bool(catch_r.get("ok", false)) and not bool(catch_r.get("is_pearl", false)), "visit island dive catch succeeds", catch_r)
	var caught_id := String(catch_r.get("item_id", ""))
	_assert(not caught_id.is_empty() and k.critterpedia.has_caught(caught_id), "visit island dive catch recorded in guest critterpedia", caught_id)
	_assert(bool(k.home_visit.facts.get("潜海", false)), "visit island dive catch sets home_visit.facts['潜海']")
	_assert(JSON.stringify(k.tile_map.placements) == host_placements_sig, "visit island dive catch leaves host map untouched")
	_assert(orig_map.terrain_revision == orig_terrain_rev and JSON.stringify(orig_map.placements) == orig_placements_sig, "visit island dive catch leaves guest home terrain untouched")

	# Cleanly exit island VISIT_HOME
	k.swim_state.reset_on_tour_return()
	k._clear_outdoor_critter_runtime()
	k.home_visit.scene.restore(k)
	k.home_visit.mode = ""
	k.home_visit.ready = false
	Guest.bind_scene(k, false, true)
	_assert(k.critterpedia.has_caught(caught_id), "guest critterpedia preserves visited dive catch after restore")

	# 2. Lake VISIT_HOME forbids entering water and spawns zero deep-sea bubbles
	var lake_gen := preload("res://scripts/isle/world/isle_island_gen.gd")
	var lake_tm := IsleTileMapScript.new()
	lake_gen.generate_island(lake_tm, 20260909, 0, "north", "湖畔家", true)
	var lake_t: Dictionary = Snapshot._terrain(lake_tm)
	for gkey in ["ground", "height", "path", "chamfer"]:
		lake_t[gkey + "_b64"] = Marshalls.raw_to_base64(lake_t[gkey] as PackedByteArray)
	lake_t.placements = {}
	var lake_view: Dictionary = island_view.duplicate(true)
	lake_view.terrain_chunk = lake_t
	lake_view.outdoor_world_chunk = {}
	lake_view.manifest.terrain_chunk = "lake_test_terrain_hash"
	k.home_visit.mode = "VISIT_HOME"
	k.home_visit.ready = true
	k.harbor_net.current_room_id = "home-DIVELK"
	_assert(k.home_visit.scene.install(k, lake_view), "visit lake scene installed")
	Guest.bind_scene(k, true, true)
	_assert(k.tile_map.is_lake(), "visited lake map is_lake == true")
	k.diving.active_spawns.clear()
	k._m5_effect_acc = 1.6
	k._tick_m5_outdoor_runtime(0.05, k.get_player_cell(), k.clock.get_datetime(), k.is_away_from_main_island())
	_assert(k.diving.active_spawns.is_empty(), "visit lake spawns zero sea creatures", k.diving.active_spawns.size())
	var lake_bubbles := int(k.terrain_chunks.mat_water.get_shader_parameter("dive_bubble_count")) if (k.terrain_chunks != null and k.terrain_chunks.mat_water != null) else -1
	_assert(lake_bubbles == 0, "visit lake water shader dive_bubble_count == 0", lake_bubbles)
	var lake_enter := k.enter_water()
	_assert(not bool(lake_enter.get("ok", false)), "visit lake enter_water forbidden even with wetsuit", lake_enter)
	k.swim_state.reset_on_tour_return()
	k._clear_outdoor_critter_runtime()
	k.home_visit.scene.restore(k)
	k.home_visit.mode = ""
	k.home_visit.ready = false
	Guest.bind_scene(k, false, true)
