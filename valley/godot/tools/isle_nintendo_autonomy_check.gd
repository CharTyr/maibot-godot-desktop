extends "res://tools/isle_home_routine_check.gd"
## End-to-End Verification of Nintendo-Style Offline Resident Micro-Theatre & Co-Living Chemistry:
##   1. All 11 3D voxel micro-life choreographies, seated leg-dangle, cup-to-mouth lift, and clean zero-drift rest
##   2. Smooth 3D curiosity head-gaze tracking & clean zero-angle snap on release
##   3. Offline Hero weather/night auto-poise (rain umbrella, starlight lantern) + instant player/indoor preemption
##   4. Multi-room home discovery & domestic hobby vignettes (piano, gramophone, easel, mirror, hearth, critter tank)
##   5. Two-resident co-living chemistry: per-socket plaza bench co-sitting duet, mutual proximity wave,
##      daytime porch tea-break breather, indoor shopkeeper micro-life, and strict symbol-only offline speech

const ToolMotion = preload("res://scripts/isle/world/isle_voxel_tool_motion.gd")
const Seating = preload("res://scripts/isle/world/isle_seating.gd")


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

	k.queue_free()
	await process_frame
	print("[SUMMARY] nintendo_autonomy passed=%d failed=%d" % [passed, failed])
	quit(1 if failed else 0)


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
	]
	for ck in choreo_kinds:
		check(ToolMotion.normalize_kind(ck) == ck, "normalize_kind " + ck)
		var pose := ToolMotion.eval_rig_pose(ck, 0.42, 1, false, true)
		check(not pose.is_empty(), "non-empty rig pose for " + ck)

	# 3D Curiosity Head-Gaze: smooth yaw & pitch toward target, then exact 0.0 snap on clear
	actor.unequip_handheld_prop()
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

	if dry_night_utc >= 0:
		k.clock.sim_now_utc_override = dry_night_utc
		k._sync_player_handheld_prop()
		check(k.player_actor.equipped_prop_id == "hand_lantern", "offline Clover auto-holds brass hand_lantern on clear night", k.player_actor.equipped_prop_id)
		k.hero_life.interrupt(k, true)
		check(k.player_actor.equipped_prop_id.is_empty(), "player takeover immediately clears ambient night lantern")
		k.hero_life.player_hold = 0.0

	k.clock.sim_now_utc_override = saved_utc
	k._sync_player_handheld_prop()


func _verify_multi_room_discovery_and_hobby_vignettes() -> void:
	for stage in range(1, 4):
		if k.home.loan_balance > 0:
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
	var serial_before: int = k.villagers.life.serial
	check(k.hero_life._try_start_room_vignette(k, true), "start indoor domestic hobby vignette")
	_frames(180, "vignette")
	check(k.hero_life.activity == "vignette", "Clover arrives at hobby furniture and performs vignette", k.hero_life.activity)
	check(k.player_actor.active_bubble_info.get("full_text", "") == "" and k.player_actor.active_bubble_info.get("emote", "") == "music",
		"vignette emits symbol-only music bubble", k.player_actor.active_bubble_info)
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
	# Seat Clover on left cushion first
	var hero_seat: Dictionary = k.autonomy.resolve_free_outdoor_seat(k.db, catalog, k.tile_map, pb_entry, pb_center + Vector3(-0.8, 0.0, 0.0), "clover")
	check(not hero_seat.is_empty(), "resolve first free cushion on plaza_bench")
	k._take_seat(hero_seat, false, true)
	check(k.autonomy.has_co_sitter_on_furniture(pb_uid, "starter_uchi"), "autonomy detects Clover seated on plaza_bench")

	# Partner resolves the adjacent free cushion on the SAME bench!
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

	# Advance 1 duet beat -> both turn heads toward each other with zero text speech!
	k.autonomy.tick(0.10, k.villagers, k.world_props, k.tile_map, 17, k.clock.get_current_day_key(), k.session.world_seed, k.tile_nav, k.player_actor, k.db, catalog)
	check(partner.has_curiosity_gaze() and k.player_actor.has_curiosity_gaze(), "side-by-side bench duet triggers mutual 3D head-gaze")
	check(partner.active_bubble_info.get("full_text", "") == "", "bench duet strictly symbol-only (zero preset dialogue)")

	# Release both cleanly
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

	# 4. Indoor Partner Cabin shopkeeper micro-life
	var saved_u := k.clock.sim_now_utc_override
	var dt_now: Dictionary = k.clock.get_datetime()
	k.clock.sim_now_utc_override = saved_u + (10 - int(dt_now.get("hour", 10))) * 3600
	CabinUi.enter(k)
	k._sync_cabin_indoor_partner()
	var indoor_partner: ValleyResidentActor = k.interior_stage._indoor_npc_actors.get("starter_uchi", null) as ValleyResidentActor
	check(indoor_partner != null and indoor_partner.symbol_only_reactions, "indoor shopkeeper spawned with symbol_only_reactions")
	if indoor_partner != null:
		k.player_actor.current_anchor_pos = indoor_partner.current_anchor_pos + Vector3(0.0, 0.0, 2.1)
		k.player_actor.position = k.player_actor.current_anchor_pos
		k._tick_cabin_indoor_partner_micro_life(0.10)
		check(indoor_partner.has_curiosity_gaze() and indoor_partner.active_bubble_info.get("full_text", "") == "",
			"indoor shopkeeper tracks Clover with 3D gaze and welcomes with symbol bubble")
	k.exit_interior()
	k.clock.sim_now_utc_override = saved_u
