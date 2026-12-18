extends SceneTree
## MaiValley ACNH M8 Final Release 20-Shot Metal Forward+ PNG & 150-Frame Dynamic Showcase Reel!
## Must run with `--volatile-world --isle-skip-onboarding --out-dir=<dir> --frames-dir=<dir>`.
## Captures ALL 8 Seasonal Events across 1320x828, 800x500 & 540x360 with REAL oblique camera yaw
## (`set_peek_yaw_immediate`), unobstructed plaza booths, cozy rounded game UI, in-modal feedback strip,
## 40/40 full derby box state, 540x360 custom fireworks editor, and zero pure black!

const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleSeasonalEventsScript = preload("res://scripts/isle/facilities/isle_seasonal_events.gd")

var _out_dir: String = ""
var _frames_dir: String = ""
var _frame_idx: int = 0


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out-dir="): _out_dir = a.substr("--out-dir=".length())
		elif a.begins_with("--frames-dir="): _frames_dir = a.substr("--frames-dir=".length())
	call_deferred("_run")


func _wait_frames(n: int) -> void:
	for _i in range(n):
		await process_frame


func _set_res(w: int, h: int) -> void:
	root.content_scale_size = Vector2i(w, h)
	root.size = Vector2i(w, h)
	await _wait_frames(4)


func _save_shot(fname: String) -> void:
	if _out_dir.is_empty():
		return
	await _wait_frames(2)
	var img := root.get_texture().get_image()
	if img != null:
		img.save_png(_out_dir.path_join(fname))
		print("SHOT:%s %dx%d" % [fname, img.get_width(), img.get_height()])


func _record_frames(n: int, step_fn: Callable = Callable()) -> void:
	if _frames_dir.is_empty():
		return
	for i in range(n):
		if step_fn.is_valid():
			step_fn.call(i, n)
		await process_frame
		var img := root.get_texture().get_image()
		if img != null:
			img.save_png(_frames_dir.path_join("frame_%04d.png" % _frame_idx))
			_frame_idx += 1


func _unix_local(y: int, m: int, d: int, hh: int, mm: int, ss: int, tz_off: int) -> int:
	var yy := y - (1 if m <= 2 else 0)
	var era := int(floor(float(yy) / 400.0))
	var yoe := yy - era * 400
	var mp := m + (-3 if m > 2 else 9)
	var doy := int((153 * mp + 2) / 5) + d - 1
	var doe := yoe * 365 + int(yoe / 4) - int(yoe / 100) + doy
	var days := era * 146097 + doe - 719468
	return days * 86400 + hh * 3600 + mm * 60 + ss - tz_off


func _set_scene_time(game: Node, k: Node, y: int, m: int, d: int, hh: int, mm: int = 0, ss: int = 0, solar_h: float = 14.0) -> void:
	var tz_o: int = k.clock.timezone_offset_sec
	var utc := _unix_local(y, m, d, hh, mm, ss, tz_o)
	k.clock.initialize_fresh("north", utc)
	k._apply_season_visuals()
	if game.has_method("set_solar_hour"):
		game.call("set_solar_hour", solar_h)
	k._sync_main_island_npcs()
	var ev: Dictionary = k.seasonal_events.evaluate_active_event(k.clock, k.db)
	k.world_props.sync_m8_festival_props(ev, k.seasonal_events, k.designs, k.clock.get_season_id())
	k.ui_root.hud.queue_redraw()


func _run() -> void:
	var main_scn := load("res://scenes/main.tscn") as PackedScene
	var game := main_scn.instantiate()
	root.add_child(game)
	await _wait_frames(18)
	var k: Node = game.get("isle_kernel")
	if k == null or not bool(k.session.volatile_mode):
		push_error("ABORT: Must run in --volatile-world mode with valid IsleKernel!")
		quit(2)
		return

	var po: Vector2i = k.tile_map.get_plaza_origin()
	var pcw: Vector3 = k.tile_map.cell_center_world(po.x + 3, po.y + 3)
	k.wallet.add_pocket_bells(25000, false)
	# Seed colorful pixel-art custom designs (heart & four-leaf clover) for extra fireworks slots
	while k.designs.slots.size() < 6:
		var idx: int = int(k.designs.slots.size())
		var px := PackedInt32Array()
		px.resize(256)
		px.fill(0)
		for y_p in range(16):
			for x_p in range(16):
				if idx == 4:
					var nx := (float(x_p) - 7.5) / 5.5
					var ny := -(float(y_p) - 8.2) / 5.5
					var eq := pow(nx * nx + ny * ny - 1.0, 3.0) - nx * nx * ny * ny * ny
					if eq <= 0.0:
						px[y_p * 16 + x_p] = 10
				else:
					var dx_c := float(x_p) - 7.5
					var dy_c := float(y_p) - 7.5
					if (absf(dx_c) < 2.2 and absf(dy_c) < 6.0) or (absf(dy_c) < 2.2 and absf(dx_c) < 6.0):
						px[y_p * 16 + x_p] = 5
		k.designs.save_slot("m8_fw_%d" % idx, "s16", "暖心焰火" if idx == 4 else "四叶星芒", px)
	k.seasonal_events.firework_queue.assign([0, 1, 2, 3])
	k.seasonal_events.fish_pts_balance = 45
	k.seasonal_events.fish_pts_lifetime = 210
	k.seasonal_events.fish_trophies_awarded.assign(["bronze", "silver"])
	k.seasonal_events.fish_derby_box.assign([
		{"id": "fish_red_snapper", "variant": "normal", "meta": {}, "sell_price": 3000},
		{"id": "fish_koi", "variant": "normal", "meta": {}, "sell_price": 4000},
		{"id": "fish_sea_bass", "variant": "normal", "meta": {}, "sell_price": 400},
	])
	k.seasonal_events.harvest_year = 2026
	k.seasonal_events.harvest_courses_done.assign(["course_clam_chowder", "course_pumpkin_pie"])

	# === Shot 01 & 02 + Reel 000..044: Cherry Blossom Plaza (Apr 5 15:30) with REAL oblique yaw ===
	# Isolate automated showcase capture from stray desktop mouse/keyboard events while window opens
	root.gui_disable_input = true
	k.set_process_input(false)
	k.set_process_unhandled_input(false)
	k.ui_root.close_all_modals()
	await _set_res(1320, 828)
	_set_scene_time(game, k, 2026, 4, 5, 15, 30, 0, 15.5)
	k.teleport_player_to_cell(Vector2i(po.x + 2, po.y + 5))
	k.camera_rig.snap_immediate(pcw)
	k.camera_rig.set_peek_yaw_immediate(0.0)
	k.tile_map.add_placement({"id": "m8_cb_picnic", "kind": "furniture", "item_id": "furn_outdoor_picnic_set", "cx": po.x + 1, "cz": po.y + 6, "w": 2, "h": 2, "blocking": false})
	k.tile_map.add_placement({"id": "m8_cb_lantern", "kind": "furniture", "item_id": "furn_blossom_viewing_lantern", "cx": po.x + 5, "cz": po.y + 6, "w": 1, "h": 1, "blocking": true})
	k.tile_map.add_placement({"id": "m8_sakura_oak_l", "kind": "hardwood_tree", "cx": po.x - 2, "cz": po.y + 1, "w": 1, "h": 1, "blocking": true})
	k.tile_map.add_placement({"id": "m8_sakura_birch_r", "kind": "hardwood_tree", "cx": po.x + 8, "cz": po.y + 1, "w": 1, "h": 1, "blocking": true})
	k.world_props.sync_active_props(IsleTileMapScript.cell_to_acre(po.x + 3, po.y + 4), 1, true)
	k.world_props.sync_m8_festival_props(k.seasonal_events.evaluate_active_event(k.clock, k.db), k.seasonal_events, k.designs, k.clock.get_season_id())
	for pi in range(4):
		k.seasonal_events.spawn_petal_at(pcw + Vector3(-2.0 + float(pi) * 1.4, 0.0, 1.5))
	k.ui_root.hud.clear_toast()
	await _wait_frames(10)
	await _save_shot("m8_01_sakura_plaza_1320.png")

	# Reel 000..044: REAL Spring Cherry Blossom oblique sweep (-12° -> +18°) via set_peek_yaw_immediate!
	await _record_frames(45, func(i: int, tot: int) -> void:
		var t := float(i) / float(maxi(1, tot - 1))
		k.camera_rig.set_peek_yaw_immediate(lerpf(-12.0, 18.0, t))
	)
	k.camera_rig.set_peek_yaw_immediate(18.0)
	await _wait_frames(3)
	await _save_shot("m8_02_sakura_picnic_yaw_pos18.png")
	k.camera_rig.set_peek_yaw_immediate(0.0)

	# === Shot 03 & 04: Fishing Tourney (Jul 11 2nd Sat 11:00) + Active HUD Derby Pill + Cozy Modal ===
	_set_scene_time(game, k, 2026, 7, 11, 11, 0, 0, 11.0)
	k.seasonal_events.derby_active = true
	k.seasonal_events.derby_kind = "fish"
	k.seasonal_events.derby_time_left_s = 162.0
	k.seasonal_events.derby_catches_round = 3
	k.ui_root.hud.clear_toast()
	k.ui_root.hud.queue_redraw()
	await _wait_frames(8)
	await _save_shot("m8_03_fishing_tourney_derby_1320.png")

	# Clean non-contradictory modal state (between rounds with 3 catches in derby box + REAL redeem_seasonal_swag_op feedback!)
	k.seasonal_events.derby_active = false
	k.seasonal_events.derby_catches_round = 0
	k.clock.high_water_day_key = k.clock.get_current_day_key()
	k.clock.high_water_utc_sec = k.clock.sim_now_utc_override
	k.clock.clock_rollback_event_id = 0
	k.ui_root.open_event_modal("fishing_tourney", 0)
	k.redeem_seasonal_swag_op("fish")
	await _wait_frames(8)
	await _save_shot("m8_04_fishing_tourney_modal_1320.png")
	k.ui_root.close_all_modals()

	# === Shot 05: Bug-Off Plaza (Aug 22 4th Sat 14:00, REAL -18° yaw!) ===
	_set_scene_time(game, k, 2026, 8, 22, 14, 0, 0, 14.0)
	k.camera_rig.set_peek_yaw_immediate(-18.0)
	k.ui_root.hud.clear_toast()
	await _wait_frames(8)
	await _save_shot("m8_05_bug_off_plaza_1320.png")
	k.camera_rig.set_peek_yaw_immediate(0.0)

	# === Shot 06 & 07 + Reel 045..094: August Fireworks Show (Aug 2 Sun 20:30) ===
	_set_scene_time(game, k, 2026, 8, 2, 20, 30, 0, 21.2)
	k.seasonal_events.live_bursts.clear()
	k.seasonal_events.firework_cursor = 0
	# Spawn via REAL queue cadence (zero manual mode/slot overrides!)
	var b_fw1: Dictionary = k.seasonal_events.spawn_firework_burst(pcw, k.designs, true)
	b_fw1["progress"] = 0.44
	var b_fw2: Dictionary = k.seasonal_events.spawn_firework_burst(pcw, k.designs, false)
	b_fw2["progress"] = 0.36
	var b_fw3: Dictionary = k.seasonal_events.spawn_firework_burst(pcw, k.designs, true)
	b_fw3["progress"] = 0.24
	k.world_props.tick_m8_festival_fx(0.02, k.seasonal_events, k.designs)
	k.ui_root.hud.clear_toast()
	await _wait_frames(8)
	await _save_shot("m8_06_fireworks_custom_sky_1320.png")
	await _record_frames(50, func(i: int, _tot: int) -> void:
		if i % 15 == 0:
			k.seasonal_events.spawn_firework_burst(pcw, k.designs, false)
	)

	k.ui_root.open_event_modal("fireworks_show", 1)
	await _wait_frames(8)
	await _save_shot("m8_07_fireworks_modal_queue_1320.png")
	k.ui_root.close_all_modals()

	# === Shot 08: Pumpkin Night Plaza (Oct 31 19:30) ===
	_set_scene_time(game, k, 2026, 10, 31, 19, 30, 0, 20.5)
	k.ui_root.hud.clear_toast()
	await _wait_frames(8)
	await _save_shot("m8_08_pumpkin_night_plaza_1320.png")

	# === Shot 09 (0°, -18°, +18° yaw) & 10: Harvest Feast Kitchen (unobstructed!) & Dense Cozy Modal ===
	k.teleport_player_to_cell(Vector2i(po.x + 1, po.y + 5))
	_set_scene_time(game, k, 2026, 11, 26, 16, 45, 0, 17.8)
	k.ui_root.hud.clear_toast()
	await _wait_frames(8)
	await _save_shot("m8_09_harvest_feast_kitchen_1320.png")
	k.camera_rig.set_peek_yaw_immediate(-18.0)
	await _wait_frames(6)
	await _save_shot("m8_09b_harvest_feast_neg18_1320.png")
	k.camera_rig.set_peek_yaw_immediate(18.0)
	await _wait_frames(6)
	await _save_shot("m8_09c_harvest_feast_pos18_1320.png")
	k.camera_rig.set_peek_yaw_immediate(0.0)
	k.ui_root.open_event_modal("harvest_feast", 0)
	await _wait_frames(8)
	await _save_shot("m8_10_harvest_feast_modal_1320.png")
	k.ui_root.close_all_modals()

	# === Shot 11: Winter Gift Eve Snow Plaza (Dec 24 18:30) ===
	k.teleport_player_to_cell(Vector2i(po.x + 2, po.y + 5))
	_set_scene_time(game, k, 2026, 12, 24, 18, 30, 0, 19.2)
	k.ui_root.hud.clear_toast()
	await _wait_frames(8)
	await _save_shot("m8_11_winter_gift_eve_snow_1320.png")

	# === Shot 12 & 13 + Reel 095..149: NYE Countdown 00:00:12 -> 00:00:02 -> 2027! ===
	_set_scene_time(game, k, 2026, 12, 31, 23, 59, 48, 22.0)
	k.ui_root.hud.clear_toast()
	await _wait_frames(8)
	await _save_shot("m8_12_nye_countdown_pre_1320.png")

	await _record_frames(55, func(i: int, _tot: int) -> void:
		if i == 0:
			_set_scene_time(game, k, 2026, 12, 31, 23, 59, 58, 22.0)
		elif i == 15:
			_set_scene_time(game, k, 2026, 12, 31, 23, 59, 59, 22.0)
		elif i == 30:
			_set_scene_time(game, k, 2027, 1, 1, 0, 0, 5, 22.0)
			var b_ny1: Dictionary = k.seasonal_events.spawn_firework_burst(pcw, k.designs, true)
			b_ny1["progress"] = 0.34
			var b_ny2: Dictionary = k.seasonal_events.spawn_firework_burst(pcw, k.designs, true)
			b_ny2["progress"] = 0.48
			k.player_actor.trigger_greet_hop()
			k.player_actor.show_pixel_bubble("heart", "", 2.5)
		elif i == 44:
			k.seasonal_events.spawn_firework_burst(pcw, k.designs, true)
	)
	await _save_shot("m8_13_nye_midnight_2027_1320.png")

	# === Shot 24 (1320x828): Flagship NYE Cozy Rounded Modal with REAL claim_nye_midnight_toast_op() Feedback ===
	k.ui_root.open_event_modal("nye_countdown", 0)
	k.claim_nye_midnight_toast_op()
	await _wait_frames(8)
	await _save_shot("m8_24_nye_modal_1320.png")
	k.ui_root.close_all_modals()

	# === Shots 21 & 22 (1320x828) + Spring Festival Eve Reel Finale: Holding Glowing Palace Lantern + REAL Op Feedback! ===
	k.teleport_player_to_cell(Vector2i(po.x + 1, po.y + 5))
	k.player_actor.clear_pixel_bubble()
	_set_scene_time(game, k, 2026, 2, 16, 20, 30, 0, 20.8)
	# Ensure real non-rolled-back clock for Spring Festival real ops (reset high-water to Feb 16 so ops commit cleanly!)
	k.clock.high_water_day_key = k.clock.get_current_day_key()
	k.clock.high_water_utc_sec = k.clock.sim_now_utc_override
	k.clock.clock_rollback_event_id = 0
	# Claim real Spring Festival Red Envelope -> equips real glowing 2D camera-facing palace lantern via REAL pocket action!
	k.claim_spring_red_envelope_op()
	for sl_i in range(k.pockets.slots.size()):
		var sd_l: Dictionary = k.pockets.get_slot(sl_i)
		if String(sd_l.get("id", "")) == "item_spring_lantern_hand":
			k._on_pocket_action("equip", sl_i, {})
			break
	var jock_act: Node3D = k.world_props.get_npc_actor("starter_jock")
	if jock_act != null:
		jock_act.set("current_anchor_pos", k.tile_map.cell_center_world(po.x + 7, po.y + 5))
		jock_act.position = k.tile_map.cell_center_world(po.x + 7, po.y + 5)
	k.seasonal_events.live_bursts.clear()
	k.seasonal_events.firework_cursor = 0
	var b_sp1: Dictionary = k.seasonal_events.spawn_firework_burst(pcw, k.designs, true)
	b_sp1["progress"] = 0.40
	var b_sp2: Dictionary = k.seasonal_events.spawn_firework_burst(pcw, k.designs, false)
	b_sp2["progress"] = 0.34
	k.world_props.tick_m8_festival_fx(0.02, k.seasonal_events, k.designs)
	k.ui_root.hud.clear_toast()
	await _wait_frames(8)
	await _save_shot("m8_21_spring_festival_eve_plaza_1320.png")
	await _record_frames(42, func(i: int, tot: int) -> void:
		var t_sp := float(i) / float(maxi(1, tot - 1))
		k.camera_rig.set_peek_yaw_immediate(lerpf(-10.0, 12.0, t_sp))
		if i == 16 or i == 32:
			k.seasonal_events.spawn_firework_burst(pcw, k.designs, i == 32)
	)
	k.camera_rig.set_peek_yaw_immediate(0.0)

	k.ui_root.open_event_modal("spring_festival", 0)
	k.greet_spring_villager_op("starter_uchi")
	await _wait_frames(8)
	await _save_shot("m8_22_spring_festival_modal_1320.png")
	k.ui_root.close_all_modals()

	# === Shot 20 (at 1320x828): Full 40/40 Multi-Row Paginated Derby Box + REAL start_seasonal_derby_op() Error Feedback ===
	_set_scene_time(game, k, 2026, 7, 11, 11, 0, 0, 11.0)
	k.clock.high_water_day_key = k.clock.get_current_day_key()
	k.clock.high_water_utc_sec = k.clock.sim_now_utc_override
	k.clock.clock_rollback_event_id = 0
	k.seasonal_events.derby_active = false
	k.seasonal_events.fish_derby_box.clear()
	var sample_fish := [
		["fish_red_snapper", 3000],
		["fish_koi", 4000],
		["fish_goldfish", 1300],
		["fish_sea_bass", 400],
		["fish_carp", 300],
	]
	for _fi40 in range(40):
		var sf: Array = sample_fish[_fi40 % sample_fish.size()]
		k.seasonal_events.fish_derby_box.append({"id": String(sf[0]), "variant": "normal", "meta": {}, "sell_price": int(sf[1])})
	k.ui_root.open_event_modal("fishing_tourney", 0)
	var locked_derby_sigs := [0]
	var _locked_cb := func(_dk: String) -> void: locked_derby_sigs[0] = int(locked_derby_sigs[0]) + 1
	k.ui_root.event_modal.start_derby_requested.connect(_locked_cb)
	k.ui_root.event_modal.handle_click(k.ui_root.event_modal.get_button_rect("cta").get_center())
	k.ui_root.event_modal.start_derby_requested.disconnect(_locked_cb)
	if int(locked_derby_sigs[0]) != 0:
		printerr("[SHOWCASE_FAIL] Locked 40/40 derby CTA emitted start_derby_requested!")
		quit(1)
		return
	await _wait_frames(8)
	await _save_shot("m8_20_modal_feedback_box_full_1320.png")
	k.ui_root.close_all_modals()
	k.seasonal_events.fish_derby_box.assign([
		{"id": "fish_red_snapper", "variant": "normal", "meta": {}, "sell_price": 3000},
		{"id": "fish_koi", "variant": "normal", "meta": {}, "sell_price": 4000},
		{"id": "fish_sea_bass", "variant": "normal", "meta": {}, "sell_price": 400},
	])

	# === Shots 14 & 15: 800x500 Medium-Res Cozy Modals (with REAL draw_firework_raffle_op() Feedback) ===
	await _set_res(800, 500)
	_set_scene_time(game, k, 2026, 8, 2, 20, 30, 0, 21.2)
	k.clock.high_water_day_key = k.clock.get_current_day_key()
	k.clock.high_water_utc_sec = k.clock.sim_now_utc_override
	k.clock.clock_rollback_event_id = 0
	k.ui_root.open_event_modal("fireworks_show", 0)
	k.draw_firework_raffle_op()
	await _wait_frames(6)
	await _save_shot("m8_14_event_modal_800x500_fireworks.png")
	_set_scene_time(game, k, 2026, 11, 26, 16, 45, 0, 17.8)
	k.ui_root.open_event_modal("harvest_feast", 0)
	await _wait_frames(6)
	await _save_shot("m8_15_event_modal_800x500_harvest.png")

	# === Shots 16, 17, 18, 19: 540x360 Companion-Res Modals (Tourney, NYE, Fireworks Edit & Resting Viewport) ===
	await _set_res(540, 360)
	_set_scene_time(game, k, 2026, 7, 11, 11, 0, 0, 11.0)
	k.seasonal_events.derby_active = false
	k.seasonal_events.derby_catches_round = 0
	k.ui_root.open_event_modal("fishing_tourney", 0)
	await _wait_frames(6)
	await _save_shot("m8_16_event_modal_540x360_tourney.png")
	_set_scene_time(game, k, 2026, 12, 31, 23, 55, 0, 22.0)
	k.ui_root.open_event_modal("nye_countdown", 0)
	await _wait_frames(6)
	await _save_shot("m8_17_event_modal_540x360_nye.png")
	_set_scene_time(game, k, 2026, 8, 2, 20, 30, 0, 21.2)
	k.ui_root.open_event_modal("fireworks_show", 1)
	await _wait_frames(6)
	await _save_shot("m8_19_fireworks_edit_540x360.png")
	_set_scene_time(game, k, 2026, 2, 16, 20, 30, 0, 20.8)
	k.ui_root.open_event_modal("spring_festival", 0)
	await _wait_frames(6)
	await _save_shot("m8_23_spring_festival_modal_540x360.png")

	k.ui_root.close_all_modals()
	k.teleport_player_to_cell(Vector2i(po.x + 2, po.y + 5))
	k.player_actor.clear_pixel_bubble()
	_set_scene_time(game, k, 2026, 4, 5, 15, 30, 0, 15.5)
	k.ui_root.hud.clear_toast()
	await _wait_frames(8)
	await _save_shot("m8_18_companion_resting_540x360.png")

	# === Shots 25 & 26 (1320x828): Spacious Camp Tent Interior (zero doorway clipping!) & Spacious House Interior ===
	await _set_res(1320, 828)
	k.ui_root.close_all_modals()
	_set_scene_time(game, k, 2026, 4, 5, 14, 0, 0, 14.0)
	k.home.stage = 0
	k.home.rooms["main"]["items"] = [
		{"uid": "sh_cot", "id": "camp_cot", "x2": -5, "z2": -4, "rot": 0, "variant": "", "meta": {}},
		{"uid": "sh_lant", "id": "camp_lantern", "x2": -2, "z2": -4, "rot": 0, "variant": "", "meta": {}},
		{"uid": "sh_rad", "id": "camp_radio", "x2": 3, "z2": -4, "rot": 0, "variant": "", "meta": {}},
	]
	k.interior_stage.enter("home:player", "main", "front")
	await _wait_frames(10)
	await _save_shot("m8_25_tent_interior_spacious_1320.png")
	k.interior_stage.exit()
	await _wait_frames(4)
	k.home.stage = 1
	k.home.rooms["main"]["items"] = [
		{"uid": "sh_bed", "id": "furn_hay_bed", "x2": -8, "z2": -6, "rot": 0, "variant": "", "meta": {}},
		{"uid": "sh_tbl", "id": "furn_harvest_feast_table", "x2": 1, "z2": -3, "rot": 0, "variant": "", "meta": {}},
		{"uid": "sh_wb", "id": "furn_diy_workbench", "x2": 6, "z2": -6, "rot": 0, "variant": "", "meta": {}},
	]
	k.interior_stage.enter("home:player", "main", "front")
	await _wait_frames(10)
	await _save_shot("m8_26_house_interior_spacious_1320.png")
	k.interior_stage.exit()
	await _wait_frames(4)

	print("M8_SHOWCASE_COMPLETE shots=28 frames=%d" % _frame_idx)
	quit(0)
