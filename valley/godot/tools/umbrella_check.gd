extends SceneTree
## 3D Voxel Umbrella & Character Hand-Rig Verification Gate:
## Verifies true 3D voxel mesh craft, 1:1 palm-grip locking to VoxelActorRig across facings & camera yaws,
## generous canopy headroom above tall hats/ahoge, zero head/face shaft penetration, 4 distinct canopy palettes,
## clean socket determinant on prop switch/unequip, and true live Isle rain auto-open, indoor shelter fold,
## outdoor re-open, and clear-weather auto-fold behavior.

const IsleKernelScript = preload("res://scripts/isle/core/isle_kernel.gd")
const IsleWeatherScript = preload("res://scripts/isle/world/isle_weather.gd")
const IsleOnboardingScript = preload("res://scripts/isle/facilities/isle_onboarding.gd")

var failures := 0
var checks := 0


func _initialize() -> void:
	call_deferred("_run")


func _wait_frames(n: int = 6) -> void:
	for _i in range(n):
		await physics_frame
		await process_frame


func expect(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)
		printerr("  [FAIL] %s" % label)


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


func _run() -> void:
	var CatalogScript = load("res://scripts/valley_catalog.gd")
	var ActorScript = load("res://scripts/valley_resident_actor.gd")
	var RegScript = load("res://scripts/valley_character_registry.gd")

	var cat = CatalogScript.new()
	cat.load_all()
	var reg = RegScript.get_shared()

	var stage := Node3D.new()
	root.add_child(stage)

	var actor_ids := ["clover", "whale", "asya", "marina"]
	var actors: Array = []
	for i in range(actor_ids.size()):
		var act = ActorScript.new()
		stage.add_child(act)
		var rec: Dictionary = reg.get_character_record(actor_ids[i], true)
		act.setup_resident_from_record(rec, Vector3(-7.5 + 5.0 * float(i), 0.0, 5.0), {}, -28.5, 0.0, false)
		actors.append(act)

	expect(actors.size() == 4, "four builtin voxel residents")
	var fabrics := {}
	var facings := [
		Vector2(0.0, 1.0),
		Vector2(0.707, 0.707),
		Vector2(1.0, 0.0),
		Vector2(0.0, -1.0),
		Vector2(-1.0, 0.0),
		Vector2(-0.707, 0.707),
	]

	for i in range(actors.size()):
		var a = actors[i]
		for id in ["umbrella", "rain_umbrella"]:
			for hand in [-1, 1]:
				var eq_res: Dictionary = a.equip_handheld_prop(cat, id, hand)
				expect(bool(eq_res.get("ok", false)), "equip " + id + " " + a.char_id)
				expect(a.equipped_prop_node.has_meta("voxel_tool_3d"), "true 3D voxel umbrella meta " + a.char_id)
				var canopy: MeshInstance3D = a.equipped_prop_node.get_child(0) as MeshInstance3D
				var aabb: AABB = canopy.get_aabb()
				expect(aabb.size.x > 2.65 and aabb.size.x < 3.05, "plump voxel canopy width " + a.char_id + " got " + str(aabb.size.x))
				expect(aabb.position.y < -0.20, "curved J-hook extends below palm grip " + a.char_id)
				expect(aabb.end.y > 2.80, "straight shaft & brass finial height " + a.char_id)

				var buffers: Array = canopy.mesh.surface_get_arrays(0)
				var cols: PackedColorArray = buffers[Mesh.ARRAY_COLOR]
				fabrics[a.char_id] = hash(cols)

				for f_dir in facings:
					a.apply_driven_motion(a.current_anchor_pos, f_dir, 0.0, 0.0)
					for yaw in [-18.0, 0.0, 18.0]:
						a.sync_to_camera(-28.5, yaw)
						a._sync_voxel_rig(0.0, true)
						var hand_grip_ws: Vector3 = a.global_transform * a.voxel_rig.get_hand_grip_transform(hand).origin
						var socket_ws: Vector3 = a.prop_socket.global_position
						expect(socket_ws.distance_to(hand_grip_ws) < 0.09, "grip locked to 3D voxel fist " + a.char_id)

						# Verify canopy apex clears head/beret/tall ahoge & shaft stays outside head core!
						var hub_ws: Vector3 = a.prop_socket.global_transform * Vector3(0.0, 44.5 * 0.0625, 0.0)
						var head_top_ws_y: float = a.global_position.y + a.voxel_rig.get_head_top_m()
						expect(hub_ws.y > head_top_ws_y + 0.45, "canopy dome clears head/hat/ahoge " + a.char_id)

						var cheek_sample_ws: Vector3 = a.prop_socket.global_transform * Vector3(0.0, 12.0 * 0.0625, 0.0)
						var cheek_rig_local: Vector3 = a.voxel_rig.global_transform.affine_inverse() * cheek_sample_ws
						var radial_xz := Vector2(cheek_rig_local.x, cheek_rig_local.z).length()
						expect(radial_xz > 0.50, "shaft clears 3D voxel head box " + a.char_id + " r=" + str(radial_xz))

		a.equip_handheld_prop(cat, "watering_can")
		expect(a.prop_socket.basis.determinant() > 0.99, "orthonormal right-handed socket on prop switch")
		a.unequip_handheld_prop()
		expect(a.prop_socket.transform == Transform3D.IDENTITY, "reset socket on unequip")

	var colors := {}
	for value in fabrics.values():
		colors[value] = true
	expect(colors.size() == 4, "four distinct canopy palettes")

	stage.free()
	await _wait_frames(2)

	# Verify live Isle rain auto-open, sheltered indoor fold & re-open, and dry clear-weather auto-fold
	var tmp_root := OS.get_user_data_dir().path_join("tmp_umbrella_check_%d_%d" % [int(Time.get_unix_time_from_system()), Time.get_ticks_usec()])
	DirAccess.make_dir_recursive_absolute(tmp_root)
	var k := IsleKernelScript.new()
	root.add_child(k)
	var base_utc := 1781488800 # 2026-06-15 (northern hemisphere summer)
	var bres: Dictionary = k.boot(
		null,
		PackedStringArray(["--isle", "--isle-slot=umb_live", "--isle-seed=20260501", "--isle-sim-utc=%d" % base_utc, "--no-resident-gateway"]),
		tmp_root
	)
	expect(bool(bres.get("ok", false)), "live Isle kernel boots cleanly for rain umbrella gate: %s" % str(bres))
	if bool(bres.get("ok", false)):
		k.world_props.catalog = cat
		k.interior_stage.catalog = cat
		k.ui_root.onboarding_ui.chosen_lake = true
		k._on_checkin_completed("小满", "clover", "north", 1)
		k.ui_root.dialogue.close_dialogue()
		if k.villagers.cabin_pending:
			k._do_place_partner_cabin(k.tile_map.get_plaza_cabin_cell(), false)
		var base_c: Vector2i = k.get_player_cell()
		var pitched := false
		for r in range(1, 32):
			for dx in range(-r, r + 1):
				var cand := base_c + Vector2i(dx, -r)
				if IsleOnboardingScript.can_pitch_tent_at(k.tile_map, cand.x, cand.y):
					k._do_pitch_tent(cand)
					pitched = (k.onboarding.player_tent_cell == cand)
					break
			if pitched:
				break
		expect(pitched, "live Isle player tent pitched cleanly for sheltered indoor transition")

		# Find deterministic summer daytime (12:00 local) rain and dry timestamps
		var dt0: Dictionary = k.clock.get_datetime()
		var noon_base := base_utc + (12 - int(dt0.get("hour", 12))) * 3600
		var rain_utc := -1
		var dry_utc := -1
		for d_off in range(0, 40):
			var cand_utc := noon_base + d_off * 86400
			k.clock.sim_now_utc_override = cand_utc
			var dk_c: int = k.clock.get_current_day_key()
			var w_info: Dictionary = IsleWeatherScript.day(k.session.world_seed, dk_c, k.clock.hemisphere)
			if String(w_info.get("precipitation", "")) == "rain" and k.is_currently_raining():
				if rain_utc < 0:
					rain_utc = cand_utc
			elif not k.is_currently_raining() and String(w_info.get("precipitation", "")) == "":
				if dry_utc < 0:
					dry_utc = cand_utc
			if rain_utc >= 0 and dry_utc >= 0:
				break
		expect(rain_utc >= 0 and dry_utc >= 0, "found deterministic live Isle summer daytime rain and dry timestamps")

		k.hero_life.player_hold = 0.0
		k.pockets.unequip()
		var partner: ValleyResidentActor = k.world_props.get_npc_actor("starter_uchi")
		expect(partner != null and is_instance_valid(partner), "live Isle autonomous partner actor spawned")
		if partner != null and is_instance_valid(partner):
			var po := k.tile_map.get_plaza_origin()
			var p_stand := k.tile_map.cell_center_world(po.x + 3, po.y + 4)
			partner.end_driven_control()
			partner.current_anchor_pos = p_stand
			partner.position = p_stand
			partner.visible = true
			k.autonomy.tick(0.05, k.villagers, k.world_props, k.tile_map, 17, k.clock.get_current_day_key(), k.session.world_seed, k.tile_nav, k.player_actor, k.db, cat)
			var p_plan: Dictionary = k.autonomy.plans.get("starter_uchi", {}) as Dictionary
			p_plan["mode"] = "idle"
			p_plan["weather_prop"] = ""
			k.autonomy.plans["starter_uchi"] = p_plan
		else:
			expect(false, "cannot prepare outdoor partner because partner actor was null")

		# 1. Live Isle Rain State -> Hero & Autonomous Outdoor Partner Auto-Equip 3D Voxel Umbrella
		if rain_utc >= 0:
			k.clock.sim_now_utc_override = rain_utc
			k._apply_season_visuals()
			k._sync_isle_atmosphere(true)
			k._sync_player_handheld_prop()
			k.autonomy.sync_weather_and_time_props(true, 12.0, cat, k.world_props, k.villagers)
			expect(k.is_currently_raining(), "live Isle reports raining on rain day")
			expect(k._resolve_live_weather_id(k.clock.get_season_id()) == "summer_rain", "live Isle weather resolves to summer_rain")
			expect(k.ui_root != null and k.ui_root.hud != null and k.ui_root.hud.is_raining, "HUD reflects live Isle rain state")
			expect(k.player_actor.equipped_prop_id == "umbrella", "hero auto-equips umbrella in live Isle rain (got: %s)" % k.player_actor.equipped_prop_id)
			expect(k.player_actor.equipped_prop_node != null and k.player_actor.equipped_prop_node.has_meta("voxel_tool_3d"), "hero rain umbrella attaches true 3D voxel node")
			expect(bool(k.player_actor.get_meta("auto_rain_umbrella", false)), "hero umbrella carries auto_rain_umbrella metadata")
			if k.player_actor.equipped_prop_node != null and k.player_actor.equipped_prop_node.get_child_count() > 0:
				var hero_canopy := k.player_actor.equipped_prop_node.get_child(0) as MeshInstance3D
				expect(hero_canopy != null and hero_canopy.get_aabb().size.x > 2.65, "hero live rain umbrella has full 3D voxel canopy")
			else:
				expect(false, "hero live rain umbrella missing 3D canopy MeshInstance3D")
			if partner != null and is_instance_valid(partner):
				expect(partner.equipped_prop_id == "umbrella", "outdoor partner auto-equips umbrella in live Isle rain (got: %s)" % partner.equipped_prop_id)
				expect(partner.equipped_prop_node != null and partner.equipped_prop_node.has_meta("voxel_tool_3d"), "partner rain umbrella attaches true 3D voxel node")
				expect(bool(partner.get_meta("auto_rain_umbrella", false)), "partner umbrella carries auto_rain_umbrella metadata")
			else:
				expect(false, "skipped partner rain umbrella assertions because partner was null")

			# 2. Sheltered (Indoor) Transition During Rain -> Umbrella Folds Cleanly & Re-Opens Outdoors
			var ent_in: Dictionary = k.enter_player_home("main")
			expect(bool(ent_in.get("ok", false)) and k.interior_stage.is_active, "enter player home during rain for sheltered transition: %s" % str(ent_in))
			k._sync_isle_atmosphere(true)
			k._sync_player_handheld_prop()
			expect(k.player_actor.equipped_prop_id.is_empty(), "hero folds umbrella when sheltered indoors during rain (got: %s)" % k.player_actor.equipped_prop_id)
			expect(k.player_actor.prop_socket.transform == Transform3D.IDENTITY, "prop_socket resets to IDENTITY when sheltered indoors")

			var ex_in: Dictionary = k.exit_interior()
			expect(bool(ex_in.get("ok", false)) and not k.interior_stage.is_active, "exit player home back into live Isle rain: %s" % str(ex_in))
			k._sync_isle_atmosphere(true)
			k._sync_player_handheld_prop()
			expect(k.player_actor.equipped_prop_id == "umbrella", "hero re-opens umbrella upon stepping back out into rain (got: %s)" % k.player_actor.equipped_prop_id)
		else:
			expect(false, "skipped live Isle rain and shelter assertions because rain_utc < 0")

		# 3. Dry Clear-Weather Transition -> Hero & Partner Auto-Fold Umbrella Cleanly
		if dry_utc >= 0:
			k.clock.sim_now_utc_override = dry_utc
			k._apply_season_visuals()
			k._sync_isle_atmosphere(true)
			k._sync_player_handheld_prop()
			k.autonomy.sync_weather_and_time_props(false, 12.0, cat, k.world_props, k.villagers)
			expect(not k.is_currently_raining(), "live Isle reports dry on clear day")
			expect(k.ui_root != null and k.ui_root.hud != null and not k.ui_root.hud.is_raining, "HUD clears rain state on dry day")
			expect(k.player_actor.equipped_prop_id != "umbrella" and k.player_actor.equipped_prop_id.is_empty(), "hero auto-folds umbrella when weather clears (got: %s)" % k.player_actor.equipped_prop_id)
			expect(k.player_actor.prop_socket.transform == Transform3D.IDENTITY, "hero prop_socket resets to IDENTITY on clear weather fold")
			if partner != null and is_instance_valid(partner):
				expect(partner.equipped_prop_id != "umbrella", "outdoor partner auto-folds umbrella when weather clears (got: %s)" % partner.equipped_prop_id)
			else:
				expect(false, "skipped partner dry weather fold assertion because partner was null")
		else:
			expect(false, "skipped live Isle dry weather assertions because dry_utc < 0")
	else:
		expect(false, "skipped live Isle rain umbrella assertions because IsleKernel boot failed")

	if k != null and is_instance_valid(k):
		k.shutdown_kernel()
		root.remove_child(k)
		k.free()
	_rm_tree(tmp_root)
	await _wait_frames(1)

	print("UMBRELLA ", checks, " checks, ", failures, " failures")
	quit(1 if failures > 0 else 0)
