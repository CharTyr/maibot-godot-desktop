extends "res://tools/isle_home_routine_check.gd"
## End-to-End Verification of Nintendo & Tomodachi Life ("人森") Offline Resident Micro-Theatre & Co-Living Chemistry:
##   1. All 23 3D voxel micro-life & Tomodachi Life choreographies, floor-roll hat clearance (>0.01m), seated leg-dangle, cup-to-mouth lift, and clean zero-drift rest
##   2. Smooth 3D curiosity head-gaze tracking & clean zero-angle snap on release
##   3. Offline Hero weather/night auto-poise (rain umbrella, starlight lantern) + instant player/indoor preemption
##   4. Multi-room home discovery, domestic hobby vignettes + Tomodachi Life rug floor-rolling & window-peeking
##   5. Read-only personality temperament derivation (zero profile mutations), sleep dream thought-clouds, dish_* food_bliss_spin, fourth-wall close-up camera reaction
##   6. Two-resident co-living chemistry: per-socket plaza bench duet, mutual proximity wave, daytime porch tea breather,
##      indoor shopkeeper micro-life, evening Partner house-call visit, and 2-person RPS duel & synchronized happy dance

const ToolMotion = preload("res://scripts/isle/world/isle_voxel_tool_motion.gd")
const Seating = preload("res://scripts/isle/world/isle_seating.gd")
const Quirks = preload("res://scripts/isle/agents/isle_personality_quirks.gd")


func _run() -> void:
	path = OS.get_user_data_dir().path_join("nintendo_autonomy_%d" % Time.get_ticks_usec())
	_open()
	k.player_controller.set_process(false)
	catalog.load_all()
	k.world_props.catalog = catalog
	k.interior_stage.catalog = catalog
	k.ui_root.onboarding_ui.chosen_lake = true
	k._on_checkin_completed("小满", "clover", "north", 1)
	k.ui_root.dialogue.close_dialogue()
	if k.villagers.cabin_pending:
		k._do_place_partner_cabin(k.tile_map.get_plaza_cabin_cell(), false)
	_pitch_near_spawn()
	k._manage_cabin()
	await physics_frame
	await physics_frame

	_verify_micro_choreographies_and_curiosity_gaze()
	_verify_weather_night_props_and_preemption()
	await _verify_multi_room_discovery_and_hobby_vignettes()
	_verify_two_resident_bench_duet_and_social_chemistry()
	await _verify_tomodachi_dream_life_expansion()
	await _verify_phase4_grounded_autonomy_optimizations()

	if k != null and is_instance_valid(k):
		k.shutdown_kernel()
		root.remove_child(k)
		k.free()
	_rm_tree(path)
	await process_frame
	print("[SUMMARY] nintendo_autonomy passed=%d failed=%d" % [passed, failed])
	quit(1 if failed else 0)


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


func _min_rig_surface_local_y(actor: ValleyResidentActor) -> float:
	var rig: VoxelActorRig = actor.voxel_rig
	var min_y := INF
	for item_v in rig.surfaces:
		var mi := item_v as MeshInstance3D
		if mi == null or not is_instance_valid(mi) or not mi.visible or mi.mesh == null:
			continue
		var xf := Transform3D.IDENTITY
		var cur: Node3D = mi
		while cur != null and cur != actor:
			xf = cur.transform * xf
			cur = cur.get_parent() as Node3D
		var bb := mi.mesh.get_aabb()
		for ix in [0.0, 1.0]:
			for iy in [0.0, 1.0]:
				for iz in [0.0, 1.0]:
					var p_loc := xf * Vector3(bb.position.x + bb.size.x * ix, bb.position.y + bb.size.y * iy, bb.position.z + bb.size.z * iz)
					min_y = minf(min_y, p_loc.y)
	return min_y


func _verify_micro_choreographies_and_curiosity_gaze() -> void:
	var actor: ValleyResidentActor = k.player_actor
	var rig: VoxelActorRig = actor.voxel_rig
	check(actor != null and rig != null, "player voxel_rig ready")
	if actor == null or rig == null:
		return

	var choreo_kinds: Array[String] = [
		"stretch_yawn", "sip_drink", "turn_page", "swing_legs", "doze_nod",
		"hum_sway", "warm_hands", "admire_mirror", "sketch_paint",
		"play_instrument", "sky_gaze_wish",
		"floor_roll", "floor_sit_relax", "fourth_wall_wave", "camera_shy_blush",
		"chin_think_eureka", "food_bliss_spin", "cute_sneeze_hiccup", "window_peek",
		"rps_throw", "rps_win", "rps_lose", "sync_happy_dance",
	]
	for ck in choreo_kinds:
		check(ToolMotion.normalize_kind(ck) == ck, "normalize_kind " + ck)
		var pose := ToolMotion.eval_rig_pose(ck, 0.42, 1, false, true)
		check(not pose.is_empty(), "non-empty rig pose for " + ck)

	# Verify Tomodachi Life floor_roll keeps hats/hair cleanly above ground (y >= 0.0) across roll extremes & returns to exact rest!
	actor.unequip_handheld_prop()
	check(actor.play_tool_action("floor_roll"), "trigger floor_roll")
	var min_roll_y := INF
	var max_abs_pelvis_x := 0.0
	for sample_u in [0.22, 0.35, 0.50, 0.65, 0.78]:
		actor._tool_action_t = actor._tool_action_dur * float(sample_u)
		actor._sync_voxel_rig(0.016, true)
		min_roll_y = minf(min_roll_y, _min_rig_surface_local_y(actor))
		max_abs_pelvis_x = maxf(max_abs_pelvis_x, absf(rig.root_pelvis.position.x))
	check(min_roll_y > 0.005, "floor_roll keeps all hair/hat voxel meshes cleanly above floor y=0", min_roll_y)
	check(max_abs_pelvis_x > 0.18, "floor_roll translates body laterally across rug without sliding", max_abs_pelvis_x)
	actor._tick_tool_action_and_fx(actor._tool_action_dur + 0.05)
	actor._sync_voxel_rig(0.016, true)
	check(is_zero_approx(rig.root_pelvis.position.x) and rig.root_pelvis.rotation_degrees.is_zero_approx(),
		"floor_roll restores exact upright zero-offset pelvis on finish", [rig.root_pelvis.position, rig.root_pelvis.rotation_degrees])

	# 3D Curiosity Head-Gaze: smooth yaw & pitch toward target, then exact 0.0 snap on clear
	actor.clear_curiosity_gaze()
	actor._sync_voxel_rig(0.016, true)
	var gaze_target := actor.current_anchor_pos + Vector3(1.6, 1.4, 1.5)
	actor.look_at_curiosity(gaze_target, 2.5, true)
	check(actor.has_curiosity_gaze(), "curiosity gaze active")
	for _i in 18:
		actor._process(1.0 / 30.0)
	check(absf(rig._game_gaze_yaw) > 8.0, "curiosity gaze rotates head yaw", rig._game_gaze_yaw)
	actor.clear_curiosity_gaze()
	for _i in 30:
		actor._process(1.0 / 30.0)
	check(not actor.has_curiosity_gaze() and is_zero_approx(rig._game_gaze_yaw) and is_zero_approx(rig._game_gaze_pitch),
		"curiosity gaze returns cleanly to exact 0.0 rest", [rig._game_gaze_yaw, rig._game_gaze_pitch])

	# Day-1 movable plaza_bench ("furn_garden_bench", 2 cushions) & plaza_campfire ("furn_campfire")
	check(k.tile_map.placements.has("plaza_bench") and k.tile_map.placements.has("plaza_campfire"),
		"Day-1 plaza has movable 2-seat bench and campfire")
	var pb_entry: Dictionary = k.tile_map.placements["plaza_bench"] as Dictionary
	var seat0: Dictionary = Seating.outdoor(k.db, catalog, k.tile_map, pb_entry, actor.current_anchor_pos)
	k._take_seat(seat0, false, true)
	k.hero_life.micro_prop = "tea_cup"
	k._sync_player_handheld_prop()
	check(actor.equipped_prop_id == "tea_cup", "seated hero holds warm tea_cup")
	actor._sync_voxel_rig(0.016, true)
	var rest_cup_y := actor.prop_socket.global_position.y
	check(actor.play_tool_action("sip_drink"), "trigger seated sip_drink")
	actor._tool_action_t = actor._tool_action_dur * 0.45
	actor._sync_voxel_rig(0.016, true)
	var sip_cup_y := actor.prop_socket.global_position.y
	check(actor.equipped_prop_node != null and actor.equipped_prop_node.visible and sip_cup_y > rest_cup_y + 0.05,
		"sip_drink keeps tea_cup visible and lifts toward mouth", [rest_cup_y, sip_cup_y])
	actor._tick_tool_action_and_fx(actor._tool_action_dur + 0.05)

	check(actor.play_tool_action("swing_legs"), "trigger seated swing_legs")
	actor._tool_action_t = actor._tool_action_dur * 0.35
	actor._sync_voxel_rig(0.016, true)
	var l_leg_x: float = (rig.joints["左腿"] as Node3D).rotation_degrees.x
	var r_leg_x: float = (rig.joints["右腿"] as Node3D).rotation_degrees.x
	check(absf(l_leg_x - r_leg_x) > 12.0, "swing_legs alternates chibi leg dangle angles", [l_leg_x, r_leg_x])
	actor._tick_tool_action_and_fx(actor._tool_action_dur + 0.05)

	k.hero_life.micro_prop = ""
	k._stand_up_if_seated(true)
	actor.unequip_handheld_prop()
	check(actor.prop_socket.transform == Transform3D.IDENTITY, "prop_socket resets to exact IDENTITY on unequip")


func _verify_weather_night_props_and_preemption() -> void:
	var saved_utc: int = k.clock.sim_now_utc_override
	k.hero_life.player_hold = 0.0
	k.pockets.unequip()

	var rain_utc := -1
	var dry_night_utc := -1
	for d_off in range(0, 24):
		var probe_noon := saved_utc + d_off * 86400
		k.clock.sim_now_utc_override = probe_noon
		if k.is_currently_raining() and rain_utc < 0:
			rain_utc = probe_noon
		if not k.is_currently_raining() and dry_night_utc < 0:
			var dt_p: Dictionary = k.clock.get_datetime()
			var to_21h := ((21 - int(dt_p.get("hour", 10))) * 3600)
			k.clock.sim_now_utc_override = probe_noon + to_21h
			if not k.is_currently_raining():
				dry_night_utc = probe_noon + to_21h
		if rain_utc >= 0 and dry_night_utc >= 0:
			break

	check(rain_utc >= 0 and dry_night_utc >= 0, "found deterministic rain and clear-night timestamps")
	if rain_utc >= 0:
		k.clock.sim_now_utc_override = rain_utc
		k._sync_player_handheld_prop()
		check(k.player_actor.equipped_prop_id == "umbrella", "offline Clover auto-opens umbrella in rain", k.player_actor.equipped_prop_id)
	else:
		check(false, "skipped rain umbrella assertion: rain_utc < 0")

	if dry_night_utc >= 0:
		k.clock.sim_now_utc_override = dry_night_utc
		k._sync_player_handheld_prop()
		check(k.player_actor.equipped_prop_id == "hand_lantern", "offline Clover auto-holds brass hand_lantern on clear night", k.player_actor.equipped_prop_id)
		k.hero_life.interrupt(k, true)
		check(k.player_actor.equipped_prop_id.is_empty(), "player takeover immediately clears ambient night lantern")
		k.hero_life.player_hold = 0.0
	else:
		check(false, "skipped dry night lantern assertions: dry_night_utc < 0")

	k.clock.sim_now_utc_override = saved_utc
	k._sync_player_handheld_prop()


func _verify_multi_room_discovery_and_hobby_vignettes() -> void:
	for stage in range(1, 4):
		if stage == 1:
			check(k.home.loan_balance == 0, "tent starts debt-free before stage 1 upgrade")
		else:
			check(k.home.loan_balance > 0, "house carries expected upgrade loan before stage %d" % stage)
			k.wallet.abd_bells += k.home.loan_balance
			check(k.home.pay_loan(k.home.loan_balance, k.wallet, true, k.nook_miles).ok, "pay house loan stage %d" % stage)
		check(k.home.request_house_upgrade(k.onboarding, true, k.tile_map).ok, "upgrade house stage %d" % stage)

	# Place bookshelf & plush sofa in secondary room 'back' (main room intentionally empty!)
	_place("back", "furn_plush_sofa", 1, 2)
	_place("back", "furn_bookshelf", 5, 2)
	var opts := k.hero_life.routine.options(k, k.hero_life.targets(k))
	var read_opt := {}
	var sit_opt := {}
	for o in opts:
		if o.kind == "read":
			read_opt = o
		elif o.kind == "sit":
			sit_opt = o
	check(not read_opt.is_empty() and String(read_opt.get("room", "")) == "back", "multi-room routine discovers bookshelf in back room", read_opt)
	check(not sit_opt.is_empty() and String(sit_opt.get("room", "")) == "back", "multi-room routine discovers sofa in back room", sit_opt)

	# Verify domestic hobby vignette classification across instruments, jukebox, easel, and vanity mirror
	_place("main", "furn_piano_upright", 2, 2)
	_place("main", "furn_record_player", 6, 2)
	check(k.hero_life.classify_vignette_item(k, "furn_piano_upright") == "instrument", "classify upright piano as instrument vignette")
	check(k.hero_life.classify_vignette_item(k, "furn_record_player") == "jukebox", "classify record player as jukebox vignette")
	check(k.hero_life.classify_vignette_item(k, "furn_artist_easel_canvas") == "easel", "classify artist easel as easel vignette")
	check(k.hero_life.classify_vignette_item(k, "furn_vanity_mirror_desk") == "mirror", "classify vanity mirror desk as mirror vignette")

	check(k.enter_player_home("main").ok, "enter player home main room")
	await physics_frame
	var spots := k.hero_life._collect_tomodachi_room_spots(k, k.hero_life._rng_micro(k))
	var spot_kinds := spots.map(func(s): return String(s.get("vignette_kind", "")))
	check(("rug_roll" in spot_kinds or "floor_sit" in spot_kinds) and "window_peek" in spot_kinds,
		"Tomodachi Life spatial room scanner discovers open-floor roll/sit and window_peek spots", spot_kinds)

	var serial_before: int = k.villagers.life.serial
	check(k.hero_life._try_start_room_vignette(k, true), "start indoor domestic or spatial vignette")
	_frames(180, "vignette")
	check(k.hero_life.activity == "vignette", "Clover arrives and performs indoor vignette", k.hero_life.activity)
	check(k.player_actor.active_bubble_info.get("full_text", "") == "" and not String(k.player_actor.active_bubble_info.get("emote", "")).is_empty(),
		"vignette emits symbol-only bubble", k.player_actor.active_bubble_info)
	check(k.villagers.life.serial == serial_before, "micro-vignette never pollutes persistent daily journal")
	k.hero_life.interrupt(k, true)
	k.hero_life.player_hold = 0.0
	check(k.hero_life.activity.is_empty() and k.player_actor.equipped_prop_id.is_empty(), "player interrupt cleanly ends vignette")
	k.exit_interior()


func _verify_two_resident_bench_duet_and_social_chemistry() -> void:
	var partner: ValleyResidentActor = k.world_props.get_npc_actor("starter_uchi")
	check(partner != null and is_instance_valid(partner), "partner actor spawned")
	if partner == null:
		return

	# 1. Daytime cabin duty + live >=95s porch sunshine tea-break breather
	k.autonomy.place_partner_in_cabin("starter_uchi", k.villagers, k.tile_map, k.world_props, k.clock.get_current_day_key(), 10)
	check(k.autonomy.is_partner_in_cabin("starter_uchi"), "partner initially on duty inside cabin")
	for _step in 400:
		k.autonomy.tick(0.25, k.villagers, k.world_props, k.tile_map, 10, k.clock.get_current_day_key(), k.session.world_seed, k.tile_nav, k.player_actor, k.db, catalog)
		partner._process(0.25)
	check(not k.autonomy.is_partner_in_cabin("starter_uchi") and partner.visible, "partner steps onto porch for daytime sunshine breather after >=95s")

	# 2. Per-cushion 2-person co-sitting & side-by-side duet on Day-1 plaza_bench ("furn_garden_bench")
	var pb_uid := "plaza_bench"
	var pb_entry: Dictionary = k.tile_map.placements[pb_uid] as Dictionary
	var pb_center: Vector3 = k.tile_map.cell_center_world(int(pb_entry.cx), int(pb_entry.cz))
	var hero_seat: Dictionary = k.autonomy.resolve_free_outdoor_seat(k.db, catalog, k.tile_map, pb_entry, pb_center + Vector3(-0.8, 0.0, 0.0), "clover")
	check(not hero_seat.is_empty(), "resolve first free cushion on plaza_bench")
	k._take_seat(hero_seat, false, true)
	check(k.autonomy.has_co_sitter_on_furniture(pb_uid, "starter_uchi"), "autonomy detects Clover seated on plaza_bench")

	var partner_seat: Dictionary = k.autonomy.resolve_free_outdoor_seat(k.db, catalog, k.tile_map, pb_entry, pb_center + Vector3(-0.8, 0.0, 0.0), "starter_uchi")
	check(not partner_seat.is_empty() and partner_seat.get("socket_uid") != hero_seat.get("socket_uid"),
		"partner resolves adjacent distinct cushion on plaza_bench", [hero_seat.get("socket_uid"), partner_seat.get("socket_uid")])
	var p_sock := String(partner_seat.get("socket_uid", ""))
	k.autonomy._occupied_seats[p_sock] = "starter_uchi"
	k.autonomy._villager_seat["starter_uchi"] = p_sock
	partner.sit_at_socket(partner_seat, true)
	partner.equip_handheld_prop(catalog, "tea_cup")
	var p_plan: Dictionary = k.autonomy.plans.get("starter_uchi", {}) as Dictionary
	p_plan["day_key"] = k.clock.get_current_day_key()
	p_plan["slot_hour"] = 17
	p_plan["mode"] = "seated"
	p_plan["seat_pid"] = pb_uid
	p_plan["seat_socket_uid"] = p_sock
	p_plan["seat"] = partner_seat
	p_plan["seat_prop"] = "tea_cup"
	p_plan["seat_timer"] = 25.0
	p_plan["seat_micro_cd"] = 0.05
	k.autonomy.plans["starter_uchi"] = p_plan

	k.autonomy.tick(0.10, k.villagers, k.world_props, k.tile_map, 17, k.clock.get_current_day_key(), k.session.world_seed, k.tile_nav, k.player_actor, k.db, catalog)
	check(partner.has_curiosity_gaze() and k.player_actor.has_curiosity_gaze(), "side-by-side bench duet triggers mutual 3D head-gaze")
	check(partner.active_bubble_info.get("full_text", "") == "", "bench duet strictly symbol-only (zero preset dialogue)")

	k.autonomy.evict_seat(pb_uid, k.world_props, k.tile_map)
	k._stand_up_if_seated(true)
	check(not k.autonomy.is_furniture_occupied(pb_uid), "evict_seat & stand_up release all sockets on plaza_bench")

	# 3. Mutual proximity wave: partner waves -> offline Clover waves back ~0.35s later with symbol-only bubble!
	var po := k.tile_map.get_plaza_origin()
	k.teleport_player_to_cell(Vector2i(po.x + 2, po.y + 4))
	check(k.hero_life._nearest_outdoor_campfire_pos(k, 10.0).is_finite(), "Clover detects Day-1 movable plaza_campfire nearby")
	var partner_stand := k.tile_map.cell_center_world(po.x + 3, po.y + 4)
	partner.end_driven_control()
	partner.current_anchor_pos = partner_stand
	partner.position = partner_stand
	partner.visible = true
	p_plan = k.autonomy.plans.get("starter_uchi", {}) as Dictionary
	p_plan["mode"] = "idle"
	p_plan["waypoint_timer"] = 8.0
	k.autonomy.plans["starter_uchi"] = p_plan
	k.autonomy._greet_cds.erase("starter_uchi")
	k.autonomy.on_duo_game_player = Callable()
	k.player_actor.clear_pixel_bubble()
	k.autonomy.on_greet_player = func(_cid: String, p_pos: Vector3) -> void:
		k.hero_life.notify_partner_wave(k, p_pos)
	k.autonomy.tick(0.10, k.villagers, k.world_props, k.tile_map, 17, k.clock.get_current_day_key(), k.session.world_seed, k.tile_nav, k.player_actor, k.db, catalog)
	check(not partner.active_bubble_info.is_empty() and partner.active_bubble_info.get("full_text", "") == "", "partner greets Clover with symbol bubble")
	check(k.hero_life._pending_wave_rem > 0.0, "Clover schedules natural 0.34s reciprocal wave")
	for _f in 15:
		k.hero_life.tick(k, 0.03)
		k.player_actor._process(0.03)
	check(not k.player_actor.active_bubble_info.is_empty() and k.player_actor.active_bubble_info.get("full_text", "") == "",
		"offline Clover reciprocates partner greeting with symbol-only wave", k.player_actor.active_bubble_info)

	# 4. Indoor Partner Cabin single-presence anti-clone + shopkeeper micro-life
	var saved_u := k.clock.sim_now_utc_override
	var dt_now: Dictionary = k.clock.get_datetime()
	k.clock.sim_now_utc_override = saved_u + (10 - int(dt_now.get("hour", 10))) * 3600
	# Partner is currently visibly outdoors on plaza -> entering Cabin MUST NOT teleport or clone her indoors!
	CabinUi.enter(k)
	k._sync_cabin_indoor_partner()
	check(not k.interior_stage._indoor_npc_actors.has("starter_uchi") and not k.autonomy.is_partner_in_cabin("starter_uchi"),
		"entering cabin while partner is visibly outdoors never teleports or clones her inside")
	# Once partner is actually inside cabin on daytime duty -> spawns in 1F lobby (and NOT upstairs)
	k.autonomy.place_partner_in_cabin("starter_uchi", k.villagers, k.tile_map, k.world_props, k.clock.get_current_day_key(), 10)
	k._sync_cabin_indoor_partner()
	var indoor_partner: ValleyResidentActor = k.interior_stage._indoor_npc_actors.get("starter_uchi", null) as ValleyResidentActor
	check(indoor_partner != null and indoor_partner.symbol_only_reactions, "indoor shopkeeper spawned with symbol_only_reactions")
	if indoor_partner != null:
		k.player_actor.current_anchor_pos = indoor_partner.current_anchor_pos + Vector3(0.0, 0.0, 2.1)
		k.player_actor.position = k.player_actor.current_anchor_pos
		k._tick_cabin_indoor_partner_micro_life(0.10)
		check(indoor_partner.has_curiosity_gaze() and indoor_partner.active_bubble_info.get("full_text", "") == "",
			"indoor shopkeeper tracks Clover with 3D gaze and welcomes with symbol bubble")
	else:
		check(false, "skipped indoor shopkeeper micro-life assertions because indoor_partner was null")
	k.exit_interior()
	k.clock.sim_now_utc_override = saved_u


func _verify_tomodachi_dream_life_expansion() -> void:
	# 1. Read-Only Personality Temperament Derivation (zero writes to villagers.document!)
	var doc_before: Dictionary = k.villagers.document("clover")
	check(Quirks.resolve_temperament(k.villagers, "clover") == "dreamy", "blank Clover profile defaults to dreamy temperament")
	check(Quirks.resolve_temperament(k.villagers, "starter_uchi") in ["cool", "thinker", "lively"], "Partner resolves valid temperament")
	check(k.villagers.document("clover") == doc_before, "Quirks never mutates villagers.document")

	# Player edits OC profile -> temperament adapts live without writing back!
	check(k.villagers.write_document("clover", "## 性格与喜好\n充满元气与阳光的活泼冒险少女\n", int(doc_before.get("revision", 0))).ok, "simulate player editing OC profile")
	var rev_after_player: int = int(k.villagers.document("clover").get("revision", 0))
	check(Quirks.resolve_temperament(k.villagers, "clover") == "lively", "Quirks adapts to player-authored lively OC profile")
	check(int(k.villagers.document("clover").get("revision", 0)) == rev_after_player, "autonomy read leaves document revision untouched")
	# Restore dreamy profile for shy camera blush check
	check(k.villagers.write_document("clover", "## 性格与喜好\n温柔安静喜欢发呆喝茶的慢热少女\n", rev_after_player).ok, "set dreamy OC profile")

	# 2. Fourth-Wall Close-Up Camera Awareness (zoom in pixel_scale_step >= 4 -> look into lens & react!)
	k.hero_life.player_hold = 0.0
	k.hero_life._cam_react_cd = 0.0
	k.hero_life._cam_watch_s = 0.0
	k.player_actor._tick_tool_action_and_fx(5.0)
	var prev_step: int = k.camera_rig.pixel_scale_step
	k.camera_rig.snap_immediate(k.player_actor.current_anchor_pos)
	k.camera_rig.pixel_scale_step = 5
	k.camera_rig._sync_zoom_scale_from_step()
	check(k.hero_life.is_camera_watching_closely(k, k.player_actor.current_anchor_pos), "camera close-up focus detected at pixel_scale_step=5")
	for _i in 30:
		k.hero_life.tick(k, 0.10)
	check(k.player_actor.get_tool_action_kind() in ["camera_shy_blush", "fourth_wall_wave"],
		"close-up camera linger triggers fourth-wall reaction", k.player_actor.get_tool_action_kind())
	check(k.player_actor.active_bubble_info.get("full_text", "") == "", "fourth-wall reaction strictly symbol-only")
	k.camera_rig.pixel_scale_step = prev_step
	k.camera_rig._sync_zoom_scale_from_step()
	k.player_actor._tick_tool_action_and_fx(3.0)

	# 3. "Super All-Time Favorite" Cooked Dish Gourmet Bliss Spin (dish_* -> food_bliss_spin + heart!)
	var dish_id := ""
	for cand_d in ["dish_fruit_tart", "dish_tomato_pasta", "dish_sugarcane_pancakes", "dish_pumpkin_pie", "dish_veggie_curry"]:
		if k.db.has_item(cand_d) and k.db.get_edible_stamina(cand_d) > 0:
			dish_id = cand_d
			break
	check(not dish_id.is_empty(), "found cooked dish in content DB", dish_id)
	if not dish_id.is_empty():
		k.pockets.add_item(dish_id, 1)
		k.villagers.life.fullness = 20.0
		check(k.hero_life._meal(k), "offline Clover eats cooked dish")
		check(k.player_actor.get_tool_action_kind() == "food_bliss_spin" and k.player_actor.active_bubble_info.get("emote", "") == "heart",
			"cooked dish triggers Tomodachi Life food_bliss_spin + heart bubble", [k.player_actor.get_tool_action_kind(), k.player_actor.active_bubble_info])
		k.player_actor._tick_tool_action_and_fx(3.0)
	else:
		check(false, "skipped cooked dish gourmet bliss spin assertions because no dish_id was found")

	# 4. Sleep Dream Thought-Clouds (alternating Zzz and stepped wish:* dream clouds while resting!)
	check(k.hero_life.request_rest(k, "rest", true).ok, "enter offline rest state")
	check(k.player_actor.active_bubble_info.get("emote", "") == "sleep", "rest opens with sleep Zzz bubble")
	k.hero_life.rest_bubble = 0.05
	k.hero_life.tick(k, 0.10)
	var dream_em := String(k.player_actor.active_bubble_info.get("emote", ""))
	check(dream_em.begins_with("wish:") and k.player_actor.active_bubble_info.get("kind", "") == "wish" and k.player_actor.active_bubble_info.get("full_text", "") == "",
		"sleeping resident floats stepped Tomodachi Life dream cloud", k.player_actor.active_bubble_info)
	check(k.hero_life.request_rest(k, "awake", true).ok, "wake cleanly from dream rest")
	k.player_actor._tick_tool_action_and_fx(3.0)

	# 5. Evening Partner House-Call Visit in home:player + 2-Resident RPS Duel & Synchronized Happy Dance!
	var saved_u2 := k.clock.sim_now_utc_override
	var dt2: Dictionary = k.clock.get_datetime()
	k.clock.sim_now_utc_override = saved_u2 + (21 - int(dt2.get("hour", 12))) * 3600
	check(k.enter_player_home("main").ok, "enter player home at 21:00 off-duty evening")
	await physics_frame
	var home_guest: ValleyResidentActor = k.interior_stage._indoor_npc_actors.get("starter_uchi", null) as ValleyResidentActor
	check(home_guest != null and is_instance_valid(home_guest) and home_guest.symbol_only_reactions,
		"off-duty Partner pays evening house-call visit to Clover's living room with symbol_only_reactions")
	if home_guest != null:
		for _step in 10:
			k._tick_home_visiting_partner_micro_life(0.10)
			k.hero_life.tick(k, 0.10)
		check(bool(home_guest.get_meta("_visit_greet_done", false)) and home_guest.active_bubble_info.get("full_text", "") == "",
			"visiting Partner greets Clover at foyer with symbol-only heart bubble")

		# Trigger 2-Resident Rock-Paper-Scissors Duel -> throw -> winner hops & loser slumps!
		k.player_actor._tick_tool_action_and_fx(3.0)
		home_guest._tick_tool_action_and_fx(3.0)
		check(k.hero_life.notify_partner_duo_game(k, "rps", home_guest.current_anchor_pos, true), "start 2-resident RPS duel")
		home_guest.play_tool_action("rps_throw", k.player_actor.current_anchor_pos)
		home_guest.set_meta("_visit_rps_rem", 1.16)
		home_guest.set_meta("_visit_rps_won", false)
		check(k.player_actor.get_tool_action_kind() == "rps_throw" and home_guest.get_tool_action_kind() == "rps_throw",
			"both residents perform synchronized 3-beat rps_throw")
		for _r in 14:
			k.player_actor._process(0.10)
			home_guest._process(0.10)
			k.hero_life.tick(k, 0.10)
			k._tick_home_visiting_partner_micro_life(0.10)
		check(k.player_actor.get_tool_action_kind() == "rps_win" and home_guest.get_tool_action_kind() == "rps_lose",
			"RPS duel resolves into rps_win cheer vs rps_lose slump", [k.player_actor.get_tool_action_kind(), home_guest.get_tool_action_kind()])

		# Trigger 2-Resident Synchronized Happy Dance!
		k.player_actor._tick_tool_action_and_fx(3.0)
		home_guest._tick_tool_action_and_fx(3.0)
		check(k.hero_life.notify_partner_duo_game(k, "sync_dance", home_guest.current_anchor_pos, true), "start 2-resident synchronized happy dance")
		home_guest.play_tool_action("sync_happy_dance")
		check(k.player_actor.get_tool_action_kind() == "sync_happy_dance" and home_guest.get_tool_action_kind() == "sync_happy_dance",
			"both residents dance sync_happy_dance together")

		# Verify decor_mode immediately clears visiting Partner so furniture placement is never obstructed
		k.interior_stage.decor_mode = true
		k._tick_home_visiting_partner_micro_life(0.05)
		check(not k.interior_stage._indoor_npc_actors.has("starter_uchi"), "entering decor_mode cleanly clears visiting Partner")
		k.interior_stage.decor_mode = false
	else:
		check(false, "skipped evening Partner house-call & duo-game assertions because home_guest was null")

	k.exit_interior()
	k.clock.sim_now_utc_override = saved_u2


func _verify_phase4_grounded_autonomy_optimizations() -> void:
	# 1. Borrowed Fishing Rod Auto-Stow on Catch & Interrupt (preserves rain umbrella / night lantern!)
	var water_spot := Vector2i(-1, -1)
	var shore_spot := Vector2i(-1, -1)
	for z in range(16, k.tile_map.HEIGHT - 16):
		for x in range(16, k.tile_map.WIDTH - 16):
			if k.tile_map.get_ground(x, z) in [k.tile_map.Ground.POND, k.tile_map.Ground.RIVER] and k.tile_nav.is_walkable(x, z - 1) and k.tile_map.get_height(x, z - 1) == k.tile_map.get_height(x, z):
				water_spot = Vector2i(x, z)
				shore_spot = Vector2i(x, z - 1)
				break
		if shore_spot.x >= 0:
			break
	check(shore_spot.x >= 0, "found walkable lake/river bank for borrowed-rod auto-stow check")
	if shore_spot.x >= 0:
		k.teleport_player_to_cell(shore_spot)
		k.fishing.reset_runtime()
		if k.pockets.count_item("tool_flimsy_rod") == 0:
			k.pockets.add_item("tool_flimsy_rod", 1)
		k.pockets.equip_slot(-1)
		k._sync_player_handheld_prop()
		check(k.pockets.equipped_slot == -1, "hands empty before autonomous fishing")

		# Case A: Interrupt / end_cast stows borrowed rod cleanly back to slot -1
		var fish_a := k.fishing.spawn_shadow_at(water_spot, k.tile_map, k.db, "north", 6, 10, false, k.session.world_seed)
		check(not fish_a.is_empty(), "spawned shadow for autonomous interrupt stow check")
		k.hero_life.start_cast(k, water_spot, true)
		check(k.hero_life.angling and String(k.pockets.get_equipped_item().get("id", "")) == "tool_flimsy_rod", "autonomous cast temporarily equips borrowed rod")
		k.hero_life.interrupt(k, false)
		check(k.pockets.equipped_slot == -1 and k.pockets.get_equipped_item().is_empty(),
			"autonomous cast interrupt automatically stows borrowed rod back to empty hand", k.pockets.equipped_slot)

		# Case B: Successful autonomous catch ALSO stows borrowed rod back to slot -1 so night lantern works!
		k.fishing.reset_runtime()
		var fish_b := k.fishing.spawn_shadow_at(water_spot, k.tile_map, k.db, "north", 6, 10, false, k.session.world_seed)
		check(not fish_b.is_empty(), "spawned shadow for autonomous catch stow check")
		k.hero_life.player_hold = 0.0
		k.hero_life.start_cast(k, water_spot, true)
		for _fi in 800:
			k.fishing.tick_cast(0.04, k.tile_map, k.session.world_seed)
			k.hero_life.tick(k, 0.04)
			if not k.hero_life.angling:
				break
		check(not k.hero_life.angling and k.pockets.equipped_slot == -1 and k.pockets.get_equipped_item().is_empty(),
			"autonomous fish catch commits fish and automatically stows borrowed rod", [k.hero_life.angling, k.pockets.equipped_slot])
	else:
		check(false, "skipped borrowed-rod auto-stow assertions because no shore_spot was found")

	# 2. Autonomous local_work Walks Suppress Ghost Click-Ring & Spurious '走不过去' Toast
	var ring_from := k.tile_map.get_plaza_origin() + Vector2i(1, 3)
	var ring_to := k.tile_map.get_plaza_origin() + Vector2i(3, 3)
	if not (k.tile_nav.is_walkable(ring_from.x, ring_from.y) and k.tile_nav.is_walkable(ring_to.x, ring_to.y) and k.tile_nav.are_cells_connected(ring_from, ring_to)):
		var po_r := k.tile_map.get_plaza_origin()
		var open_r: Array[Vector2i] = []
		for rz in range(po_r.y + 2, po_r.y + 7):
			for rx in range(po_r.x, po_r.x + 6):
				if k.tile_nav.is_walkable(rx, rz):
					open_r.append(Vector2i(rx, rz))
		for ca in open_r:
			for cb in open_r:
				if ca.distance_to(cb) >= 2.0 and k.tile_nav.are_cells_connected(ca, cb):
					ring_from = ca
					ring_to = cb
					break
			if ring_from != ring_to and k.tile_nav.is_walkable(ring_from.x, ring_from.y) and k.tile_nav.is_walkable(ring_to.x, ring_to.y) and k.tile_nav.are_cells_connected(ring_from, ring_to):
				break
	k.teleport_player_to_cell(ring_from)
	var ring_dst: Vector3 = k.tile_map.cell_center_world(ring_to.x, ring_to.y)
	k.player_controller.walk_and_interact(ring_dst, ring_dst, {"kind": "ground"})
	check(k.player_controller._dest_ring_node != null and k.player_controller._dest_ring_node.visible,
		"manual player click walk displays destination cursor ring")
	k.player_controller.walk_and_interact(ring_dst, ring_dst, {"kind": "local_work"})
	check(k.player_controller._dest_ring_node == null or not k.player_controller._dest_ring_node.visible,
		"autonomous local_work walk hides player click destination ring")
	k.player_controller.cancel_click_walk()
	k.ui_root.hud.clear_toast()
	k._on_pending_action_aborted({"kind": "local_work"}, "stuck")
	check(k.ui_root.hud._toast_text.is_empty(), "autonomous local_work path abort never flashes spurious '走不过去' toast", k.ui_root.hud._toast_text)

	# 3. Shop Routine Hours Strictly Match Partner 08:00-20:00 Cabin 1F Duty
	var saved_u_shop := k.clock.sim_now_utc_override
	var base_u_shop: int = k.clock.get_effective_utc_sec()
	var dt_shop: Dictionary = k.clock.get_datetime()
	k.hero_life.routine.last_attempt.erase("shop")
	k.hero_life.routine.last_choice = ""
	k.clock.sim_now_utc_override = base_u_shop + (19 - int(dt_shop.get("hour", 12))) * 3600 + 86400 * 2
	var acts_19: Array[String] = []
	for opt_v in k.hero_life.routine.options(k, []):
		acts_19.append(String((opt_v as Dictionary).get("kind", "")))
	k.clock.sim_now_utc_override = base_u_shop + (20 - int(dt_shop.get("hour", 12))) * 3600 + 86400 * 2
	var acts_20: Array[String] = []
	for opt_v in k.hero_life.routine.options(k, []):
		acts_20.append(String((opt_v as Dictionary).get("kind", "")))
	k.clock.sim_now_utc_override = base_u_shop + (7 - int(dt_shop.get("hour", 12))) * 3600 + 86400 * 2
	var acts_07: Array[String] = []
	for opt_v in k.hero_life.routine.options(k, []):
		acts_07.append(String((opt_v as Dictionary).get("kind", "")))
	k.clock.sim_now_utc_override = saved_u_shop
	check("shop" in acts_19, "routine offers shop browse at 19:00 while Partner is on duty", acts_19)
	check(not ("shop" in acts_20) and not ("shop" in acts_07),
		"routine excludes shop browse at 20:00 and 07:00 when Partner is off-duty outdoors", [acts_07, acts_20])

	# 4. Quiet-Time Outdoor Micro-Excursion & DIY Workbench Classification (Zero Journal / Profile Pollution!)
	check(k.hero_life.classify_vignette_item(k, "furn_diy_workbench") == "workbench", "classify furn_diy_workbench as workbench vignette")
	check(k.hero_life.classify_vignette_item(k, "furn_bookshelf") == "bookshelf_browse", "classify furn_bookshelf as bookshelf_browse vignette")
	var plaza_c: Vector2i = k.tile_map.get_plaza_cabin_cell() + Vector2i(1, 5)
	var plaza_w: Vector3 = k.tile_map.cell_center_world(plaza_c.x, plaza_c.y)
	k.teleport_player_to_cell(plaza_c)
	k.hero_life.interrupt(k, false)
	k.hero_life.player_hold = 0.0
	k.hero_life.routine.quiet = 1800.0
	var doc_rev0 := int(k.villagers.document("clover").get("revision", 0))
	var life_cnt0 := k.villagers.life.entries.size()
	var started_exc := k.hero_life.try_start_outdoor_micro_excursion(k)
	check(started_exc and k.player_controller._pending_action.get("kind", "") == "local_work",
		"quiet-time Clover starts real-time outdoor micro-excursion toward nearby island landmark")
	if started_exc:
		var pend_exc: Dictionary = k.player_controller._pending_action.duplicate(true)
		k.player_controller.cancel_click_walk()
		k._on_pending_action_arrived(pend_exc)
		check(k.hero_life.activity == "micro_stroll" and not k.hero_life._stroll_context.is_empty(),
			"arrival enters non-blocking micro_stroll landmark vignette", [k.hero_life.activity, k.hero_life._stroll_context])
		check(not k.hero_life.blocked(k), "micro_stroll stays non-blocking so urgent needs or player input preempt instantly")
		k.hero_life.interrupt(k, true)
		check(k.hero_life.activity.is_empty(), "player input immediately preempts micro_stroll")
	else:
		check(false, "skipped quiet-time micro_stroll excursion arrival assertions because started_exc was false")
	check(int(k.villagers.document("clover").get("revision", 0)) == doc_rev0 and k.villagers.life.entries.size() == life_cnt0,
		"quiet-time micro-excursion never mutates OC profile or spams persistent daily journal")
	k.hero_life.player_hold = 0.0

	# 5. Partner Semantic Outdoor Goal Planner & Zero Fake-Fishing/Fake-Watering Open-Ground Fallback
	for open_act_v in k.autonomy.OPEN_STROLL_ACTIVITIES:
		var oaid := String((open_act_v as Dictionary).get("id", ""))
		check(oaid != "fish_bank" and oaid != "water_garden", "OPEN_STROLL_ACTIVITIES excludes fake " + oaid)
	var sem_rng := RandomNumberGenerator.new()
	sem_rng.seed = 20261220
	var sem_goal: Dictionary = k.autonomy._find_semantic_outdoor_goal(
		"starter_uchi", plaza_w + Vector3(2.0, 0.0, 2.0), k.tile_map, k.tile_nav, k.db, 20, 18.0, sem_rng
	)
	check(not sem_goal.is_empty() and sem_goal.has("cell") and sem_goal.has("face_pos") and sem_goal.has("activity"),
		"Partner semantic outdoor planner resolves grounded landmark/shoreline/companion goal", sem_goal)
	if not sem_goal.is_empty():
		var sc: Vector2i = sem_goal["cell"] as Vector2i
		check(k.tile_nav.is_walkable(sc.x, sc.y), "semantic outdoor goal stand cell is walkable", sc)
	else:
		check(false, "skipped semantic outdoor goal walkability check because sem_goal was empty")

	# 6. Visiting Partner 22:00 Curfew Goodbye Wave & Doorway Departure into Cabin 2F
	var saved_u3 := k.clock.sim_now_utc_override
	var dt3: Dictionary = k.clock.get_datetime()
	k.clock.sim_now_utc_override = saved_u3 + (21 - int(dt3.get("hour", 12))) * 3600
	check(k.enter_player_home("main").ok, "enter player home at 21:00 for curfew departure check")
	await physics_frame
	var curfew_guest: ValleyResidentActor = k.interior_stage._indoor_npc_actors.get("starter_uchi", null) as ValleyResidentActor
	check(curfew_guest != null and is_instance_valid(curfew_guest), "visiting Partner present at 21:00 before curfew")
	if curfew_guest != null:
		curfew_guest.set_meta("_visit_forced", false)
		curfew_guest._tick_tool_action_and_fx(4.0)
		var dt_21: Dictionary = k.clock.get_datetime()
		k.clock.sim_now_utc_override = k.clock.sim_now_utc_override + (22 - int(dt_21.get("hour", 21))) * 3600 + 60
		k._tick_home_visiting_partner_micro_life(0.10)
		check(bool(curfew_guest.get_meta("_visit_departing", false)) and curfew_guest.get_tool_action_kind() == "fourth_wall_wave",
			"at 22:00 curfew visiting Partner waves goodbye before walking out", curfew_guest.get_tool_action_kind())
		for _step_d in 120:
			if not k.interior_stage._indoor_npc_actors.has("starter_uchi"):
				break
			curfew_guest._process(0.10)
			k._tick_home_visiting_partner_micro_life(0.10)
		check(not k.interior_stage._indoor_npc_actors.has("starter_uchi"),
			"visiting Partner walks to doorway and exits living room cleanly at 22:00 curfew")
	else:
		check(false, "skipped 22:00 curfew departure assertions because curfew_guest was null")
	k.exit_interior()
	k.clock.sim_now_utc_override = saved_u3

	# 7. Partner Sit Diary: simulated-clock cooldown, plaza bench label & first-time placed-seat memory!
	k._partner_life_log_cds.clear()
	k._partner_life_last_sig = ""
	k._partner_life_clock_base_utc = -1
	k.autonomy._tick_accum = 10.0
	var pbench_pid := "player_test_bench_%d" % Time.get_ticks_usec()
	k.tile_map.placements[pbench_pid] = {"id": pbench_pid, "kind": "furniture", "item_id": "furn_garden_bench", "cx": 40, "cz": 40, "w": 2, "h": 1, "rot": 0, "blocking": true, "meta": {"placed_by": "player"}}
	var plaza_nm: String = k.autonomy._resolve_seat_display_name("plaza_bench", k.tile_map)
	var player_nm: String = k.autonomy._resolve_seat_display_name(pbench_pid, k.tile_map)
	check(plaza_nm == "广场长椅" and player_nm == "庭院木长椅", "plaza bench and player-placed bench use distinct display names", [plaza_nm, player_nm])
	var diary_before: int = k.villagers.life.entries.size()
	k._record_partner_life_event("starter_uchi", "sit", "在%s上坐了会儿" % plaza_nm, {"seat_pid": "plaza_bench"}, ["starter_uchi"], 180.0)
	check(k.villagers.life.entries.size() == diary_before + 1 and k.villagers.life.entries.back().summary == "在广场长椅上坐了会儿", "plaza bench sit logged")
	k.autonomy._tick_accum += 20.0
	k._record_partner_life_event("starter_uchi", "sit", "在%s上坐了会儿" % player_nm, {"seat_pid": pbench_pid}, ["starter_uchi"], 180.0)
	var first_e: Dictionary = k.villagers.life.entries.back()
	check(k.villagers.life.entries.size() == diary_before + 2 and first_e.summary == "第一次在庭院木长椅上坐了会儿" and bool(first_e.details.get("first_use", false)) and first_e.details.get("seat_pid") == pbench_pid,
		"first sit on player-placed seat bypasses plaza cooldown and logs distinct memory", first_e)
	k.autonomy._tick_accum += 30.0
	k._record_partner_life_event("starter_uchi", "sit", "在%s上坐了会儿" % player_nm, {"seat_pid": pbench_pid}, ["starter_uchi"], 180.0)
	check(k.villagers.life.entries.size() == diary_before + 2, "repeat sit within 180s simulated cooldown is throttled")
	k.autonomy._tick_accum += 190.0
	k._record_partner_life_event("starter_uchi", "sit", "在%s上坐了会儿" % player_nm, {"seat_pid": pbench_pid}, ["starter_uchi"], 180.0)
	var second_e: Dictionary = k.villagers.life.entries.back()
	check(k.villagers.life.entries.size() == diary_before + 3 and second_e.summary == "在庭院木长椅上坐了会儿" and not second_e.details.has("first_use"),
		"simulated-clock cooldown expiry allows normal follow-up sit entry without repeating first-time copy", second_e)

	# 7b. The diary keeps only 160 entries, so the first-time memory must NOT depend on the diary still holding it.
	var kept_entries: Array = k.villagers.life.entries.duplicate(true)
	k.villagers.life.entries.clear()
	k.autonomy._tick_accum += 400.0
	k._record_partner_life_event("starter_uchi", "sit", "在%s上坐了会儿" % player_nm, {"seat_pid": pbench_pid}, ["starter_uchi"], 180.0)
	var window_e: Dictionary = k.villagers.life.entries.back() if not k.villagers.life.entries.is_empty() else {}
	check(k.villagers.life.entries.size() == 1 and window_e.get("summary", "") == "在庭院木长椅上坐了会儿" and not (window_e.get("details", {}) as Dictionary).has("first_use"),
		"first-time memory survives the diary window sliding past the entry", window_e)
	k.villagers.life.entries = kept_entries

	# 7c. Two same-named player seats must not produce two indistinguishable first-time lines.
	var dup_pid := "player_dup_bench_%d" % Time.get_ticks_usec()
	k.tile_map.placements[dup_pid] = {"id": dup_pid, "kind": "furniture", "item_id": "furn_garden_bench", "cx": 60, "cz": 40, "w": 2, "h": 1, "rot": 0, "blocking": true, "meta": {"placed_by": "player"}}
	var phrase_a: String = String(k.autonomy.resolve_seat_label(pbench_pid, k.tile_map).get("phrase", ""))
	var phrase_b: String = String(k.autonomy.resolve_seat_label(dup_pid, k.tile_map).get("phrase", ""))
	check(phrase_a != phrase_b and phrase_a.contains("庭院木长椅") and phrase_b.contains("庭院木长椅"),
		"same-named seats are disambiguated by position", [phrase_a, phrase_b])
	k.autonomy._tick_accum += 400.0
	var dup_before: int = k.villagers.life.entries.size()
	k._record_partner_life_event("starter_uchi", "sit", "在%s上坐了会儿" % phrase_b, {"seat_pid": dup_pid}, ["starter_uchi"], 180.0)
	var dup_e: Dictionary = k.villagers.life.entries.back()
	check(k.villagers.life.entries.size() == dup_before + 1 and dup_e.summary == "第一次在%s上坐了会儿" % phrase_b and bool(dup_e.details.get("first_use", false)),
		"a second same-named player seat earns its own qualified first-time memory", dup_e)
	k.tile_map.placements.erase(dup_pid)

	# 7d. Positive provenance: only seats the player placed may claim a first-time memory.
	for prov_case in [["world", {}], ["guest", {"placed_by": "guest"}], ["partner", {"placed_by": "partner"}]]:
		var prov_pid := "prov_%s_bench_%d" % [String(prov_case[0]), Time.get_ticks_usec()]
		k.tile_map.placements[prov_pid] = {"id": prov_pid, "kind": "furniture", "item_id": "furn_garden_bench", "cx": 46, "cz": 52, "w": 2, "h": 1, "rot": 0, "blocking": true, "meta": (prov_case[1] as Dictionary).duplicate(true)}
		k.autonomy._tick_accum += 400.0
		var prov_before: int = k.villagers.life.entries.size()
		k._record_partner_life_event("starter_uchi", "sit", "在%s上坐了会儿" % player_nm, {"seat_pid": prov_pid}, ["starter_uchi"], 180.0)
		var prov_e: Dictionary = k.villagers.life.entries.back()
		check(k.villagers.life.entries.size() == prov_before + 1 and not String(prov_e.get("summary", "")).begins_with("第一次") and not (prov_e.get("details", {}) as Dictionary).has("first_use"),
			"%s-placed seat never claims a player first-time memory" % String(prov_case[0]), prov_e)
		k.tile_map.placements.erase(prov_pid)

	# 7e. Co-sitting on a player-placed seat counts too, so a later solo sit is not "the first time".
	var cosit_pid := "player_cosit_bench_%d" % Time.get_ticks_usec()
	k.tile_map.placements[cosit_pid] = {"id": cosit_pid, "kind": "furniture", "item_id": "furn_garden_bench", "cx": 48, "cz": 46, "w": 2, "h": 1, "rot": 0, "blocking": true, "meta": {"placed_by": "player"}}
	k.autonomy._tick_accum += 400.0
	var cosit_before: int = k.villagers.life.entries.size()
	k._record_partner_life_event("starter_uchi", "sit", "和{player}一起坐在%s上待了会儿" % player_nm, {"seat_pid": cosit_pid, "co_sit": true}, ["clover", "starter_uchi"], 90.0)
	var cosit_e: Dictionary = k.villagers.life.entries.back()
	check(k.villagers.life.entries.size() == cosit_before + 1 and String(cosit_e.get("summary", "")).begins_with("第一次和") and bool(cosit_e.details.get("first_use", false)),
		"co-sit on a player-placed seat logs the first-time memory", cosit_e)
	k.autonomy._tick_accum += 400.0
	var solo_before: int = k.villagers.life.entries.size()
	k._record_partner_life_event("starter_uchi", "sit", "在%s上坐了会儿" % player_nm, {"seat_pid": cosit_pid}, ["starter_uchi"], 180.0)
	var solo_e: Dictionary = k.villagers.life.entries.back()
	check(k.villagers.life.entries.size() == solo_before + 1 and not String(solo_e.get("summary", "")).begins_with("第一次"),
		"a solo sit after a co-sit on the same seat is not a second first time", solo_e)
	k.tile_map.placements.erase(cosit_pid)

	k.tile_map.placements.erase(pbench_pid)
	k.tile_map.landmarks.erase(k.PARTNER_SEAT_FIRST_USE_LANDMARK)

	# 8. Outdoor Talk Stand Position: lateral separation across smooth grass/beach shoreline & tight spaces!
	var shore_tm := Kernel.IsleTileMapScript.new()
	shore_tm.ground_arr.fill(Kernel.IsleTileMapScript.Ground.GRASS)
	shore_tm.height_arr.fill(1)
	for sx in range(44, 52):
		for sz in range(44, 52):
			if sx < 47:
				shore_tm.set_ground(sx, sz, Kernel.IsleTileMapScript.Ground.BEACH)
				shore_tm.set_height(sx, sz, 0)
			if sx >= 48 and sz <= 48:
				shore_tm.set_ground(sx, sz, Kernel.IsleTileMapScript.Ground.RIVER)
	var shore_nav := Kernel.IsleTileNavScript.new()
	shore_nav.setup(shore_tm)
	var prev_nav = k.tile_nav
	k.tile_nav = shore_nav
	var npc_shore := shore_tm.cell_center_world(47, 47)
	var from_dock := shore_tm.cell_center_world(47, 50)
	var stand_shore: Vector3 = k._find_outdoor_talk_stand_pos(shore_tm, npc_shore, null, from_dock)
	k.tile_nav = prev_nav
	check(absf(stand_shore.x - npc_shore.x) >= 1.15, "outdoor talk stand prefers lateral beach/grass spot over stacking south", [npc_shore, stand_shore])
