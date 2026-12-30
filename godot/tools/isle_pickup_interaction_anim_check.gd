extends "res://tools/isle_home_routine_check.gd"
## End-to-end verification of 3D Voxel Character Item Pickup & World/Indoor Interaction Animations:
##   1. Kinematics & neck-coupled head bow on VoxelActorRig across all 11 bare-hand actions
##   2. Smart free-hand routing when holding an umbrella or handheld tool (zero ground clipping)
##   3. Two-handed pocket-tuck & clean untuck restoration
##   4. 3D miniature item transfer arcs (pickup -> chest, drop -> tile, eat -> mouth nibbles)
##   5. Live gameplay triggers across outdoor world, cutaway interiors, Partner Cabin & Resident Agent

const ToolMotion = preload("res://scripts/isle/world/isle_voxel_tool_motion.gd")


func _run() -> void:
	path = OS.get_user_data_dir().path_join("pickup_anim_%d" % Time.get_ticks_usec())
	_open()
	k.player_controller.set_process(false)
	catalog.load_all()
	k.world_props.catalog = catalog
	k.interior_stage.catalog = catalog
	k.ui_root.onboarding_ui.chosen_lake = true
	k._on_checkin_completed("小满", "clover", "north", 1)
	k.ui_root.dialogue.close_dialogue()
	_pitch_near_spawn()
	k._manage_cabin()
	await physics_frame
	await physics_frame

	_verify_rig_choreography_and_hand_modes()
	_verify_item_transfer_arcs()
	_verify_outdoor_and_indoor_gameplay_triggers()

	if k != null and is_instance_valid(k):
		k.shutdown_kernel()
		root.remove_child(k)
		k.free()
	_rm_tree(path)
	await process_frame
	print("[SUMMARY] pickup_interaction_anim passed=%d failed=%d" % [passed, failed])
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


func _verify_rig_choreography_and_hand_modes() -> void:
	var actor: ValleyResidentActor = k.player_actor
	var rig: VoxelActorRig = actor.voxel_rig
	check(actor != null and rig != null, "player voxel_rig active")
	if actor == null or rig == null:
		return

	# 1. Verify all 11 bare-hand pickup & interaction actions normalize and animate cleanly
	var all_actions: Array[String] = [
		"pickup_ground", "pluck_harvest", "pickup_surface", "place_item",
		"drop_item", "shake_tree", "interact_touch", "craft_work",
		"cook_stir", "present_item", "eat_item",
	]
	for ak in all_actions:
		check(ToolMotion.normalize_kind(ak) == ak, "normalize_kind " + ak)
		check(ToolMotion.is_bare_hand_action(ak), "is_bare_hand_action " + ak)
		var p_mid := ToolMotion.eval_rig_pose(ak, 0.36, 0, false, false)
		check(not p_mid.is_empty(), "non-empty rig pose for " + ak)

	# 2. Verify neck-coupled head_pivot follows forward bow during pickup_ground (zero neck detachment!)
	actor.unequip_handheld_prop()
	actor._sync_voxel_rig(0.0, true)
	var rest_head_pos := rig.head_pivot.position
	check(actor.play_tool_action("pickup_ground", actor.current_anchor_pos + Vector3(0.0, 0.0, 0.8)), "trigger pickup_ground")
	actor._tool_action_t = actor._tool_action_dur * 0.32
	actor._sync_voxel_rig(0.016, true)
	var bow_head_pos := rig.head_pivot.position
	var bow_torso_x := rig.torso_pivot.rotation_degrees.x
	check(bow_torso_x > 20.0, "pickup_ground bows torso forward >20 deg", bow_torso_x)
	check(bow_head_pos.z > rest_head_pos.z + 0.04 and bow_head_pos.y < rest_head_pos.y - 0.01,
		"neck-coupled head_pivot moves forward & down with bowed torso", [rest_head_pos, bow_head_pos])
	# Finish action cleanly
	actor._tick_tool_action_and_fx(actor._tool_action_dur + 0.05)
	actor._sync_voxel_rig(0.016, true)
	check(not actor.is_tool_action_active(), "pickup_ground finishes cleanly")

	# 3. Free-hand scoop while holding an umbrella: umbrella stays raised & visible, off-hand reaches down!
	check(bool(actor.equip_handheld_prop(catalog, "umbrella").get("ok", false)), "equip umbrella")
	var hold_k := 0 if actor.prop_hand_side >= 0 else 1
	var hold_side: String = ["右", "左"][hold_k]
	var off_side: String = ["右", "左"][1 - hold_k]
	actor.play_tool_action("pickup_ground", actor.current_anchor_pos + Vector3(0.0, 0.0, 0.8))
	actor._tool_action_t = actor._tool_action_dur * 0.32
	actor._sync_voxel_rig(0.016, true)
	var umb_arm_x := (rig.joints[hold_side + "臂"] as Node3D).rotation_degrees.x
	var free_arm_x := (rig.joints[off_side + "臂"] as Node3D).rotation_degrees.x
	check(actor.prop_socket.visible, "umbrella stays visible during one-hand pickup_ground")
	check(umb_arm_x < -60.0, "umbrella arm compensates bow to keep canopy upright overhead", umb_arm_x)
	check(free_arm_x < -38.0, "free off-hand reaches down-forward to scoop item", free_arm_x)
	actor._tick_tool_action_and_fx(actor._tool_action_dur + 0.05)

	# 4. Free-hand scoop while holding a shovel: shovel arm counter-balances backward, off-hand scoops!
	check(bool(actor.equip_handheld_prop(catalog, "shovel").get("ok", false)), "equip shovel")
	actor.play_tool_action("pickup_ground", actor.current_anchor_pos + Vector3(0.0, 0.0, 0.8))
	actor._tool_action_t = actor._tool_action_dur * 0.32
	actor._sync_voxel_rig(0.016, true)
	var tool_arm_x := (rig.joints[hold_side + "臂"] as Node3D).rotation_degrees.x
	var scoop_arm_x := (rig.joints[off_side + "臂"] as Node3D).rotation_degrees.x
	check(tool_arm_x > 5.0, "shovel arm swings gently backward in counter-balance", tool_arm_x)
	check(scoop_arm_x < -38.0, "free hand scoops item without shovel clipping ground", scoop_arm_x)

	# 5. Two-handed action (shake_tree & pluck_harvest) tucks equipped prop and untucks cleanly at end!
	actor.play_tool_action("shake_tree", actor.current_anchor_pos + Vector3(0.0, 0.0, 0.9))
	actor._tool_action_t = actor._tool_action_dur * 0.45
	actor._sync_voxel_rig(0.016, true)
	check(not actor.prop_socket.visible, "two-hand shake_tree temporarily tucks handheld shovel")
	check(rig.head_pivot.rotation_degrees.x < -8.0, "shake_tree gazes up into tree canopy", rig.head_pivot.rotation_degrees.x)
	actor._tick_tool_action_and_fx(actor._tool_action_dur + 0.05)
	actor._sync_voxel_rig(0.016, true)
	check(actor.prop_socket.visible and actor.prop_socket.scale.is_equal_approx(Vector3.ONE),
		"handheld shovel untucks cleanly after two-hand action completes")
	actor.unequip_handheld_prop()


func _verify_item_transfer_arcs() -> void:
	var actor: ValleyResidentActor = k.player_actor
	var start_w := actor.current_anchor_pos + Vector3(0.0, 0.14, 0.72)
	var ok_arc := actor.play_item_transfer_arc("fruit_apple", start_w, actor.current_anchor_pos, "pickup", {
		"db": k.db,
		"catalog": catalog,
		"delay": 0.12,
		"arc_dur": 0.28,
		"allow_headless_fx": true,
	})
	check(ok_arc and actor._item_transfer_arcs.size() == 1, "spawn 3D pickup arc mesh")
	var arc_node: Node3D = actor._item_transfer_arcs[0]["node"] as Node3D
	var y_start := arc_node.position.y
	# Advance past contact delay into mid-flight parabolic lift
	actor._tick_tool_action_and_fx(0.26)
	check(is_instance_valid(arc_node) and arc_node.position.y > y_start + 0.35,
		"3D picked-up item arcs upward into character chest", [y_start, arc_node.position.y])
	# Complete arc and confirm node cleanup
	actor._tick_tool_action_and_fx(0.30)
	check(actor._item_transfer_arcs.is_empty(), "3D pickup arc frees cleanly after pocket tuck")


func _verify_outdoor_and_indoor_gameplay_triggers() -> void:
	var actor: ValleyResidentActor = k.player_actor
	# Find a walkable grass pair (stand_c, test_c) near the tent for controlled outdoor tests
	var pc := Vector2i(-1, -1)
	var test_c := Vector2i(-1, -1)
	var dirs: Array[Vector2i] = [Vector2i(0, 1), Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, -1)]
	var origin_c: Vector2i = k.onboarding.player_tent_cell
	for r in range(2, 18):
		for dz in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var sc := origin_c + Vector2i(dx, dz)
				if not k.tile_map.in_bounds(sc.x, sc.y) or k.tile_map.get_ground(sc.x, sc.y) != Map.Ground.GRASS or not k.tile_map.get_any_placement_at(sc.x, sc.y).is_empty():
					continue
				for d: Vector2i in dirs:
					var cand: Vector2i = sc + d
					if k.tile_map.in_bounds(cand.x, cand.y) and k.tile_map.get_ground(cand.x, cand.y) == Map.Ground.GRASS and k.tile_map.get_height(cand.x, cand.y) == k.tile_map.get_height(sc.x, sc.y) and k.tile_map.get_any_placement_at(cand.x, cand.y).is_empty():
						pc = sc
						test_c = cand
						break
				if test_c.x >= 0:
					break
			if test_c.x >= 0:
				break
		if test_c.x >= 0:
			break
	if pc.x >= 0:
		k.teleport_player_to_cell(pc)
	check(test_c.x >= 0, "found adjacent empty grass tile for pickup tests", pc)
	if test_c.x < 0:
		return

	# 1. Ground item pickup -> pickup_ground + pickup arc
	k.tile_map.add_placement({"id": "test_shell_pk", "kind": "shell", "item_id": "shell_coral", "cx": test_c.x, "cz": test_c.y, "w": 1, "h": 1, "blocking": false})
	actor.last_tool_action_recorded = ""
	actor.last_item_arc_info.clear()
	k._last_context_target = {"kind": "pickup", "cell": test_c}
	k._on_world_interact()
	check(actor.last_tool_action_recorded == "pickup_ground", "shell pickup triggers pickup_ground", actor.last_tool_action_recorded)
	check(String(actor.last_item_arc_info.get("item_id", "")) == "shell_coral" and String(actor.last_item_arc_info.get("mode", "")) == "pickup",
		"shell pickup records shell_coral pickup arc", actor.last_item_arc_info)

	# 2. Weed plucking -> pluck_harvest + pickup arc
	k.tile_map.add_placement({"id": "test_weed_pk", "kind": "weed", "item_id": "weed", "cx": test_c.x, "cz": test_c.y, "w": 1, "h": 1, "blocking": false})
	actor.last_tool_action_recorded = ""
	k._last_context_target = {"kind": "pickup", "cell": test_c}
	k._on_world_interact()
	check(actor.last_tool_action_recorded == "pluck_harvest", "weed plucking triggers two-handed pluck_harvest", actor.last_tool_action_recorded)

	# 3. Mature crop harvest -> pluck_harvest + produce pickup arc
	k.tile_map.add_placement({"id": "test_crop_pk", "kind": "crop", "item_id": "crop_tomato", "cx": test_c.x, "cz": test_c.y, "w": 1, "h": 1, "blocking": false, "meta": {"crop_type": "tomato", "stage": 3, "watered_days": 3}})
	actor.last_tool_action_recorded = ""
	var h_res: Dictionary = k.harvest_crop_op(test_c)
	check(bool(h_res.get("ok", false)) and actor.last_tool_action_recorded == "pluck_harvest",
		"crop harvest triggers pluck_harvest", [h_res, actor.last_tool_action_recorded])
	k.tile_map.remove_placement("test_crop_pk")

	# 4. Pocket drop & eat -> drop_item & eat_item
	k.pockets.add_item("fruit_apple", 2)
	var ap_slot := -1
	for si in range(k.pockets.capacity):
		if String(k.pockets.get_slot(si).get("id", "")) == "fruit_apple":
			ap_slot = si
			break
	check(ap_slot >= 0, "apple in pocket")
	if ap_slot >= 0:
		k.player_controller.motor.facing_xz = Vector2(float(test_c.x - pc.x), float(test_c.y - pc.y))
		actor.last_tool_action_recorded = ""
		k._on_pocket_action("eat", ap_slot, {})
		check(actor.last_tool_action_recorded == "eat_item" and String(actor.last_item_arc_info.get("mode", "")) == "eat",
			"eating apple triggers eat_item + mouth nibble arc", [actor.last_tool_action_recorded, actor.last_item_arc_info])
		actor.last_tool_action_recorded = ""
		k._on_pocket_action("drop", ap_slot, {})
		check(actor.last_tool_action_recorded == "drop_item" and String(actor.last_item_arc_info.get("mode", "")) == "drop",
			"dropping apple triggers drop_item + drop arc", [actor.last_tool_action_recorded, actor.last_item_arc_info])
		var d_gp: Dictionary = k.tile_map.get_ground_placement_at(test_c.x, test_c.y)
		if not d_gp.is_empty():
			k.tile_map.remove_placement(String(d_gp.get("id", "")))
	else:
		check(false, "skipped eat/drop animation assertions because apple slot was missing")

	# 5. Tree shake (player & Resident Agent) -> shake_tree
	var tree_c := Vector2i(-1, -1)
	for pk in k.tile_map.placements.keys():
		var pd := k.tile_map.placements[pk] as Dictionary
		if String(pd.get("kind", "")) in ["hardwood_tree", "cedar_tree", "fruit_tree"]:
			tree_c = Vector2i(int(pd["cx"]), int(pd["cz"]))
			break
	check(tree_c.x >= 0, "found tree for shake_tree animation check")
	if tree_c.x >= 0:
		actor.last_tool_action_recorded = ""
		k._last_context_target = {"kind": "tree", "cell": tree_c}
		k._on_world_interact()
		check(actor.last_tool_action_recorded == "shake_tree", "player tree shake triggers shake_tree", actor.last_tool_action_recorded)

		var partner_lease := login("starter_uchi", 10)
		var partner_actor := k.world_props.get_npc_actor("starter_uchi")
		check(partner_actor != null, "partner actor present for agent shake_tree check")
		if partner_actor != null:
			partner_actor.last_tool_action_recorded = ""
			var ag_sh := submit(partner_lease, "shake_tree", {}, "ag_shake_1")
			check(bool(ag_sh.get("ok", false)) and partner_actor.last_tool_action_recorded == "shake_tree",
				"Resident Agent shake_tree triggers shake_tree on partner actor", [ag_sh, partner_actor.last_tool_action_recorded])
		else:
			check(false, "skipped agent shake_tree assertion because partner_actor was null")
		k.resident_gateway._handle_release(partner_lease, "starter_uchi", {"lease_id": partner_lease.lease_id}, Time.get_ticks_msec())
	else:
		check(false, "skipped player and agent tree shake assertions because no tree was found")

	# 6. Outdoor furniture place & stow -> place_item & pickup_surface
	k.pockets.add_item("camp_lantern", 1)
	var lan_slot := -1
	for si in range(k.pockets.capacity):
		if String(k.pockets.get_slot(si).get("id", "")) == "camp_lantern":
			lan_slot = si
			break
	check(lan_slot >= 0, "camp_lantern in pocket for outdoor place/stow check")
	if lan_slot >= 0:
		actor.last_tool_action_recorded = ""
		k._on_outdoor_place_committed(lan_slot, test_c, 0)
		check(actor.last_tool_action_recorded == "place_item", "outdoor furniture placement triggers place_item", actor.last_tool_action_recorded)
		var pl_f: Dictionary = k.tile_map.get_placement_at(test_c.x, test_c.y)
		check(not pl_f.is_empty(), "outdoor camp_lantern placement exists for stow check")
		if not pl_f.is_empty():
			actor.last_tool_action_recorded = ""
			k._on_outdoor_stow_committed(String(pl_f.get("id", "")))
			check(actor.last_tool_action_recorded == "pickup_surface", "outdoor furniture stow triggers pickup_surface", actor.last_tool_action_recorded)
		else:
			check(false, "skipped outdoor furniture stow assertion because placement was missing")
	else:
		check(false, "skipped outdoor furniture place/stow assertions because camp_lantern slot was missing")

	# 7. Cutaway interior door, lamp toggle & furniture stow -> interact_touch & pickup_surface
	check(k.home.stage == 0, "fresh slot starts at tent stage 0 before house upgrade", k.home.stage)
	if k.home.stage == 0:
		check(k.home.request_house_upgrade(k.onboarding, true, k.tile_map).ok, "upgrade tent to house stage 1")
	else:
		check(false, "unexpected starting home stage before upgrade", k.home.stage)
	actor.last_tool_action_recorded = ""
	check(k.enter_player_home("main").ok, "enter player home")
	check(actor.last_tool_action_recorded == "interact_touch", "entering home plays door interact_touch", actor.last_tool_action_recorded)
	lan_slot = -1
	for si in range(k.pockets.capacity):
		if String(k.pockets.get_slot(si).get("id", "")) == "camp_lantern":
			lan_slot = si
			break
	check(lan_slot >= 0, "camp_lantern returned to pocket for indoor place/toggle/stow check")
	if lan_slot >= 0:
		actor.last_tool_action_recorded = ""
		k._on_interior_op({"kind": "place", "room_id": "main", "source": "pocket", "source_idx": lan_slot, "x2": 0, "z2": 0, "rot": 0})
		check(actor.last_tool_action_recorded == "place_item", "indoor furniture place triggers place_item", actor.last_tool_action_recorded)
		var placed_uid := ""
		for it_v in k.interior_stage.get_room_items():
			if String((it_v as Dictionary).get("id", "")) == "camp_lantern":
				placed_uid = String((it_v as Dictionary).get("uid", ""))
				break
		check(not placed_uid.is_empty(), "placed indoor camp_lantern uid found for lamp toggle and stow")
		if not placed_uid.is_empty():
			actor.last_tool_action_recorded = ""
			k._handle_indoor_furniture_interact({"uid": placed_uid, "sub": "toggle_light"})
			check(actor.last_tool_action_recorded == "interact_touch", "toggling indoor lamp triggers interact_touch", actor.last_tool_action_recorded)
			actor.last_tool_action_recorded = ""
			k._on_interior_op({"kind": "stow", "room_id": "main", "uid": placed_uid})
			check(actor.last_tool_action_recorded == "pickup_surface", "stowing indoor furniture triggers pickup_surface", actor.last_tool_action_recorded)
		else:
			check(false, "skipped indoor lamp toggle/stow assertions because placed_uid was empty")
	else:
		check(false, "skipped indoor furniture animation assertions because camp_lantern slot was missing")
	check(k.exit_interior().ok, "exit player home")

	# 8. Partner Cabin physical display purchase -> pickup_surface + item arc!
	k.wallet.credit_bells(25000)
	CabinUi.enter(k)
	check(k.interior_stage.is_active and k.interior_stage.site_id == k.Cabin.SITE, "entered Partner Cabin")
	check(k.switch_interior_room("left").ok, "entered Partner Cabin furniture showroom")
	var buy_target := {}
	for it_v in k.interior_stage.get_room_items():
		var it := it_v as Dictionary
		var uid_s := String(it.get("uid", ""))
		var iid_s := String(it.get("id", ""))
		if uid_s != "counter" and not bool(it.get("decor", false)) and not it.has("department") and k.villagers.cabin.stock.get(iid_s, "") == uid_s:
			buy_target = {"id": iid_s, "uid": uid_s, "price": int(k.db.get_item(iid_s).get("buy_price", 100))}
			break
	check(not buy_target.is_empty(), "found purchasable Partner Cabin display item for purchase animation check")
	if not buy_target.is_empty():
		actor.last_tool_action_recorded = ""
		CabinUi.trade(k, buy_target)
		check(actor.last_tool_action_recorded == "pickup_surface" and String(actor.last_item_arc_info.get("item_id", "")) == String(buy_target["id"]),
			"buying Partner Cabin display item triggers pickup_surface + item arc", [actor.last_tool_action_recorded, actor.last_item_arc_info])
	else:
		check(false, "skipped Partner Cabin display purchase animation assertion because buy_target was empty")
	check(k.exit_interior().ok, "exit Partner Cabin")
