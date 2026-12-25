extends SceneTree
## Public Harbor ("海港") Phase 5 Comprehensive Headless Verification Suite:
##   1. Phase 5 Harbor Map & 4 Architectural Landmarks (`harbor_cafe`, `harbor_port_arch`,
##      `harbor_hill_pavilion`, `harbor_grand_lighthouse`), 15 NO_PLACE_RECTS, A* pathing straight
##      through the South Pier arch (cx in 55..57) and under the NE hill pavilion, + 3D meshes/lights.
##   2. Outdoor "潮音咖啡馆" Presence Awareness: 0 occupants hidden -> 1 & 3 simulated "cafe" peers
##      light warm window glow + display "屋内 1 人" / "屋内 3 人".
##   3. Spacious 19.2m x 12.0m Harbor "潮音咖啡馆" Interior: 14 reachable fixed seats across 3 zones,
##      3-wall interactive curtains & Harbor weather lighting, barista "焙豆", "cafe:<uid>:<slot>"
##      co-sitting & seat_occupied rejection, indoor peer rendering & ray-pick, and P0-safe exit
##      without freeing any IsleHarborPeers ValleyResidentActor.
##   4. Strict indoor no-place / no-drop enforcement (IslePocketModal + IsleHarborSharedItems).
##   5. Local-wallet 200 G dine-in & Harbor Day-1 300 G takeout (with home cafe.is_open == false,
##      IsleCafe.validate_state == 0 errs), all 8 3D handheld coffee cups + held_tool sync, 3 sips,
##      3/day cap, and 0 G resale via convert_to_claimed_gift.
##   6. External Agent ("clover") Harbor cafe workflow: start_activity(cafe), sit, takeout, say,
##      eat_meal sip, observe & IsleMaiBotContext, and walk(destination="plaza") exit.

const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleTileNavScript = preload("res://scripts/isle/world/isle_tile_nav.gd")
const IsleHarborGenScript = preload("res://scripts/isle/world/isle_harbor_gen.gd")
const IsleHarborPeersScript = preload("res://scripts/isle/social/isle_harbor_peers.gd")
const IsleHarborSharedItemsScript = preload("res://scripts/isle/social/isle_harbor_shared_items.gd")
const IsleItemModelForgeScript = preload("res://scripts/isle/world/isle_item_model_forge.gd")
const IsleAgentNavScript = preload("res://scripts/isle/agents/isle_agent_navigation.gd")
const IsleMaiBotContextScript = preload("res://scripts/isle/agents/isle_maibot_context.gd")
const IsleShopScript = preload("res://scripts/isle/facilities/isle_shop.gd")
const IsleKernelScript = preload("res://scripts/isle/core/isle_kernel.gd")
const ValleyPropForgeScript = preload("res://scripts/valley_prop_forge.gd")
const ValleyCatalogScript = preload("res://scripts/valley_catalog.gd")

var _pass: int = 0
var _fail: int = 0
var _failures: Array[String] = []


func _assert(cond: bool, label: String, detail: Variant = "") -> void:
	if cond:
		_pass += 1
	else:
		_fail += 1
		var msg := "%s (%s)" % [label, str(detail)] if not str(detail).is_empty() else label
		_failures.append(msg)
		printerr("  [FAIL] %s" % msg)


func _initialize() -> void:
	call_deferred("_run_all")


func _make_mock_game(cat: ValleyCatalog) -> Node:
	var host := Node.new()
	host.name = "MockHarborP5Host"
	host.set_script(_create_mock_host_script())
	host.set("catalog", cat)
	return host


func _create_mock_host_script() -> GDScript:
	var gs := GDScript.new()
	gs.source_code = """extends Node
var catalog: ValleyCatalog = null
var isle_kernel: Node = null
var performance_tier: String = "standard"
var cam_pitch_deg: float = -28.5
var cam_yaw_deg: float = 0.0
var cam_base_yaw_deg: float = 0.0
var pixel_cam: Camera3D = null
func set_solar_hour(_h: float) -> void:
	pass
func apply_visual_render_hour(_h: float) -> void:
	pass
func set_performance_tier(_m: String) -> void:
	pass
"""
	gs.reload()
	return gs


func _boot_ready_kernel(slot_name: String, save_dir: String, cat: ValleyCatalog) -> IsleKernel:
	var host := _make_mock_game(cat)
	root.add_child(host)
	var k := IsleKernelScript.new()
	host.set("isle_kernel", k)
	k.set_meta("_test_host", host)
	root.add_child(k)
	var args := PackedStringArray(["--isle-slot=%s" % slot_name, "--isle-seed=20260909", "--no-resident-gateway"])
	var boot := k.boot(host, args, save_dir)
	_assert(bool(boot.get("ok", false)), "boot kernel ok", boot)
	if not bool(boot.get("ok", false)):
		return null
	if k.onboarding.phase == "checkin":
		k._on_checkin_completed("青芽", "clover", "north", 1)
		if k.ui_root != null and k.ui_root.dialogue != null:
			k.ui_root.dialogue.close_dialogue()
		k._do_place_partner_cabin(k.tile_map.get_plaza_cabin_cell(), false)
		var tent_site := Vector2i(k.tile_map.get_plaza_origin().x - 5, k.tile_map.get_plaza_origin().y + 1)
		for tz in range(36, 56):
			var found_t := false
			for tx in range(38, 70):
				if k.onboarding.can_pitch_tent_at(k.tile_map, tx, tz):
					tent_site = Vector2i(tx, tz)
					found_t = true
					break
			if found_t:
				break
		k._do_pitch_tent(tent_site)
		k.session.commit_op("test", "setup_p5_harbor_items", func() -> Dictionary:
			k.wallet.add_miles(3000)
			k.wallet.credit_bells(5000, true)
			k.pockets.add_item("furn_camp_stool", 1)
			k.pockets.add_item("fruit_apple", 2)
			return {"ok": true}
		)
		k._on_stop_redeem_miles("harbor_pass")
	return k


func _free_kernel(k: IsleKernel) -> void:
	if k == null or not is_instance_valid(k):
		return
	var host: Node = k.get_meta("_test_host", null) as Node
	k.shutdown_kernel()
	if k.get_parent() != null:
		k.get_parent().remove_child(k)
	k.free()
	if host != null and is_instance_valid(host):
		if host.get_parent() != null:
			host.get_parent().remove_child(host)
		host.free()


func _run_all() -> void:
	print("=== MaiValley Harbor Phase 5 Buildings & Cafe Headless Verification ===")
	var cat: ValleyCatalog = ValleyCatalogScript.new()
	cat.load_all()

	_section_1_map_and_landmarks(cat)
	var save_dir := "user://harbor_p5_check_%d" % Time.get_ticks_usec()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(save_dir))
	var k := _boot_ready_kernel("p5_main", save_dir, cat)
	if k != null:
		var dep := k.depart_to_harbor(true)
		_assert(bool(dep.get("ok", false)) and k.is_on_harbor(), "depart_to_harbor succeeded", dep)
		if k.is_on_harbor():
			k.harbor_net.record_sent_for_test = true
			_section_2_outdoor_props_and_occupancy(k)
			_section_3_cafe_interior_and_sync(k)
			_section_4_indoor_no_place_redline(k)
			_section_5_coffee_econ_and_3d_cups(k, cat)
			_section_6_external_agent_and_maibot(k)
		_free_kernel(k)

	print("=== Phase 5 Summary: %d PASSED, %d FAILED ===" % [_pass, _fail])
	if _fail > 0:
		for f in _failures:
			printerr("  FAILURE: %s" % f)
		quit(1)
		return
	quit(0)


func _section_1_map_and_landmarks(_cat: ValleyCatalog) -> void:
	print("[1/6] Harbor Phase 5 map, 15 NO_PLACE_RECTS, & A* walkability...")
	var gen_r: Dictionary = IsleHarborGenScript.generate_harbor_map()
	var hm: IsleTileMap = gen_r.get("tile_map") as IsleTileMap
	var nav: IsleTileNav = IsleTileNavScript.new()
	nav.setup(hm)

	_assert(IsleHarborGenScript.NO_PLACE_RECTS.size() == 15, "NO_PLACE_RECTS has 15 entries", IsleHarborGenScript.NO_PLACE_RECTS.size())
	var expected_rects := {
		"harbor_cafe_plaza": [51, 48, 61, 55],
		"harbor_port_arch": [51, 67, 61, 71],
		"harbor_hill_pavilion": [68, 28, 73, 33],
		"harbor_grand_lighthouse": [75, 55, 78, 58],
	}
	for tag_k in expected_rects.keys():
		var found := false
		for r in IsleHarborGenScript.NO_PLACE_RECTS:
			if String(r.get("tag", "")) == tag_k:
				var e: Array = expected_rects[tag_k]
				found = (int(r["x0"]) == e[0] and int(r["z0"]) == e[1] and int(r["x1"]) == e[2] and int(r["z1"]) == e[3])
				break
		_assert(found, "NO_PLACE_RECTS matches P5-A 1:1 for %s" % tag_k)

	for bid in ["harbor_cafe", "harbor_port_arch", "harbor_hill_pavilion", "harbor_grand_lighthouse"]:
		_assert(hm.placements.has(bid), "placement exists: %s" % bid)
	var bmeta: Array = hm.landmarks.get("harbor_buildings", []) as Array
	_assert(bmeta.size() == 4, "landmarks.harbor_buildings records all 4 Phase 5 landmarks", bmeta.size())

	# Critical: A* path straight through South Pier arch (56,73)->(56,60) stays on cx in [55..57]!
	var arch_path: Dictionary = nav.find_path_cells(Vector2i(56, 73), Vector2i(56, 60))
	_assert(bool(arch_path.get("ok", false)), "A* path through harbor_port_arch succeeds", arch_path)
	var cells: Array = arch_path.get("cells", []) as Array
	var stayed_in_arch := not cells.is_empty()
	var crossed_arch_z := false
	for cv in cells:
		var c := cv as Vector2i
		if c.y >= 67 and c.y <= 71:
			crossed_arch_z = true
			if c.x < 55 or c.x > 57:
				stayed_in_arch = false
	_assert(crossed_arch_z and stayed_in_arch, "A* path walks straight through port arch cx in [55..57] without detour")

	# Critical: NE Hill Pavilion interior (68..72, 30..32) & tea seats remain walkable and reachable!
	var pav_path: Dictionary = nav.find_path_cells(Vector2i(56, 60), Vector2i(70, 31))
	_assert(bool(pav_path.get("ok", false)), "A* path reaches under harbor_hill_pavilion (70,31)", pav_path)
	_assert(nav.is_walkable(70, 31) and nav.is_walkable(69, 31), "harbor_hill_pavilion interior floor is walkable")
	_assert(hm.placements.has("hb_ne_tea_bench") and hm.placements.has("hb_ne_stool_w") and hm.placements.has("hb_ne_stool_e"), "sheltered NE tea seats preserved under pavilion")
	_assert(hm.placements.has("hb_east_bench") and nav.is_walkable(75, 58), "east headland bench clear beside grand lighthouse")


func _section_2_outdoor_props_and_occupancy(k: IsleKernel) -> void:
	print("[2/6] 3D landmark meshes/lights & outdoor cafe occupancy presence...")
	var wp := k.world_props
	_assert(wp != null, "world_props active on Harbor")
	# Stream camera acre to each of the 4 Phase 5 landmarks and verify 3D meshes, colliders, & warm lights
	var landmark_checks := [
		["harbor_port_arch", 56, 69],
		["harbor_hill_pavilion", 70, 31],
		["harbor_grand_lighthouse", 76, 56],
		["harbor_cafe", 56, 52],
	]
	for lc in landmark_checks:
		var bid := String(lc[0])
		var ac := IsleTileMapScript.cell_to_acre(int(lc[1]), int(lc[2]))
		wp.set_camera_view_acre(ac, 1, true)
		var node: Node3D = wp._prop_nodes.get(bid, null) as Node3D
		_assert(node != null and is_instance_valid(node), "3D node spawned for %s" % bid)
		if node != null:
			var meshes := node.find_children("*", "MeshInstance3D", true, false)
			var bodies := node.find_children("*", "StaticBody3D", true, false)
			var lights := node.find_children("*", "OmniLight3D", true, false)
			_assert(meshes.size() >= 1, "%s has 3D meshes (%d)" % [bid, meshes.size()])
			_assert(bodies.size() >= 1, "%s has physics collider(s) (%d)" % [bid, bodies.size()])
			_assert(lights.size() >= 1, "%s has warm OmniLight3D(s) (%d)" % [bid, lights.size()])
			if bid == "harbor_hill_pavilion":
				_assert(bodies.size() >= 4, "harbor_hill_pavilion uses slim corner post colliders (no solid box)", bodies.size())

	# Outdoor cafe occupancy awareness: 0 -> hidden, 1 -> "屋内 1 人", 3 -> "屋内 3 人"
	k.harbor_excursion.sim_utc_override = 1782360000 # 2026-06-25 12:00 UTC+8 (midday!)
	k._sync_harbor_cafe_outdoor_presence()
	var st0: Dictionary = wp.get_harbor_cafe_occupancy_state()
	_assert(int(st0.get("count", -1)) == 0 and not bool(st0.get("plaque_visible", true)), "0 cafe occupants hides outdoor plaque", st0)

	# Simulate 1 peer inside cafe
	k.harbor_peers.add_or_update_peer({
		"fp_id": "aaaa1111bbbb2222",
		"name": "海风旅人",
		"home": "晴屿",
		"zone": "cafe",
		"cx": -2.5,
		"cz": -1.0,
		"seat_uid": "cafe:cf_stool1:0",
	})
	var st1: Dictionary = wp.get_harbor_cafe_occupancy_state()
	_assert(int(st1.get("count", -1)) == 1, "1 cafe peer counted", st1)
	_assert(bool(st1.get("plaque_visible", false)) and String(st1.get("label_text", "")) == "屋内 1 人", "plaque shows '屋内 1 人'", st1)
	_assert(int(st1.get("lit_window_lights", 0)) >= 1 and int(st1.get("lit_window_panes", 0)) >= 1, "warm window glow active during daytime when occupied", st1)

	# Add 2 more peers inside cafe -> 3 total
	k.harbor_peers.add_or_update_peer({
		"fp_id": "cccc3333dddd4444",
		"name": "汐羽",
		"home": "云湾",
		"zone": "cafe",
		"cx": 7.0,
		"cz": 1.75,
		"seat_uid": "cafe:cf_east_sofa:0",
	})
	k.harbor_peers.add_or_update_peer({
		"fp_id": "eeee5555ffff6666",
		"name": "松涛",
		"home": "松湖",
		"zone": "cafe",
		"cx": -6.75,
		"cz": 0.25,
	})
	var st3: Dictionary = wp.get_harbor_cafe_occupancy_state()
	_assert(int(st3.get("count", -1)) == 3 and String(st3.get("label_text", "")) == "屋内 3 人", "plaque updates to '屋内 3 人'", st3)

	# Verify outdoor peer stays separate from cafe count
	k.harbor_peers.add_or_update_peer({
		"fp_id": "9999888877776666",
		"name": "港湾漫步者",
		"home": "礁石港",
		"zone": "outdoors",
		"cx": 56.0,
		"cz": 61.0,
	})
	_assert(k.get_harbor_cafe_occupant_count() == 3, "outdoor peer does not inflate cafe occupant count")


func _section_3_cafe_interior_and_sync(k: IsleKernel) -> void:
	print("[3/6] Harbor cafe 19.2x12m interior, 14 seats, co-sitting, peer ray-pick & safe exit...")
	_assert(not k.cafe.is_open, "home island cafe starts closed (is_open == false)")
	k.harbor_net.sent_frames_log.clear()

	# Verify outdoor click on harbor_cafe resolves enter_cafe_shop
	var cf_hit := {"ok": true, "pos": k._active_outdoor_map().cell_center_world(56, 53), "cell": Vector2i(56, 53)}
	var cf_acts := k.resolve_world_actions(cf_hit, false)
	var has_enter_act := false
	for a in cf_acts:
		if String(a.get("kind", "")) == "enter_cafe_shop":
			has_enter_act = true
	_assert(has_enter_act, "clicking Harbor north plaza cafe resolves enter_cafe_shop", cf_acts)

	var ent := k.enter_cafe_shop()
	_assert(bool(ent.get("ok", false)) and k.is_in_harbor_cafe(), "enter_cafe_shop succeeds on Harbor even with home cafe closed", ent)
	var spec := k.interior_stage.current_spec
	_assert(absf(float(spec.get("width_m", 0.0)) - 19.2) < 0.05 and absf(float(spec.get("depth_m", 0.0)) - 12.0) < 0.05, "Harbor cafe interior is 19.2m x 12.0m", spec)
	_assert(String(spec.get("title_zh", "")) == "潮音咖啡馆" and not bool(spec.get("editable", true)), "title is 潮音咖啡馆 and editable == false")
	var wins: Array = spec.get("windows", []) as Array
	var wall_set := {}
	for wv in wins:
		wall_set[String((wv as Dictionary).get("wall", ""))] = true
	_assert(wall_set.has("back") and wall_set.has("left") and wall_set.has("right") and wins.size() == 6, "3-wall interactive windows present (6 total)", wall_set)
	var cur_tog := k.interior_stage.toggle_window_curtain(0)
	_assert(bool(cur_tog.get("ok", false)) and bool(cur_tog.get("closed", false)), "curtain toggle works inside Harbor cafe")
	k.interior_stage.toggle_window_curtain(0)

	# Verify Barista Beidou spawned and NO home cameo villagers
	_assert(k.interior_stage._indoor_npc_actors.has("barista_beidou"), "barista_beidou spawned indoors")
	_assert(k.interior_stage._indoor_npc_actors.size() == 1, "only barista_beidou spawned as NPC in Harbor cafe (no home cameos)", k.interior_stage._indoor_npc_actors.keys())

	# Verify enter sent zone="cafe" move frame
	var sent_cafe_zone := false
	for fr in k.harbor_net.sent_frames_log:
		if String(fr.get("t", "")) == "move" and String(fr.get("zone", "")) == "cafe":
			sent_cafe_zone = true
			break
	_assert(sent_cafe_zone, "entering cafe sent wire move with zone='cafe'")

	# Verify ALL 14 fixed seats across 3 clusters are reachable and West vs East > 7.2m!
	var seat_slots := 0
	var reachable_slots := 0
	var west_xs: Array[float] = []
	var east_xs: Array[float] = []
	var spawn_p := k.player_actor.current_anchor_pos
	for it_v in k.interior_stage.get_room_items():
		var it := it_v as Dictionary
		var uid := String(it.get("uid", ""))
		var iid := String(it.get("id", ""))
		if not k.db.item_has_tag(iid, "seat"):
			continue
		var fent := k.interior_stage.get_furniture_entry(uid)
		var seen_sl := {}
		for sl_i in range(4):
			var sd := k._indoor_seat(fent, fent.get("world_pos", Vector3.ZERO), sl_i)
			if sd.is_empty():
				continue
			var actual_sl := int(sd.get("slot", 0))
			if seen_sl.has(actual_sl):
				continue
			seen_sl[actual_sl] = true
			seat_slots += 1
			var ap: Vector3 = sd["anchor_pos"] as Vector3
			if uid.begins_with("cf_west_"):
				west_xs.append(ap.x)
			elif uid.begins_with("cf_east_"):
				east_xs.append(ap.x)
			var approach := k._seat_approach(fent, ap)
			var pr := k.interior_stage.walk.find_path_world(spawn_p, approach)
			if bool(pr.get("ok", false)):
				reachable_slots += 1
	_assert(seat_slots == 14, "Harbor cafe has exactly 14 fixed seats (4 bar + 6 west + 4 east)", seat_slots)
	_assert(reachable_slots == 14, "ALL 14 cafe seats are walkable/reachable from spawn", "%d/14" % reachable_slots)
	var max_west := -99.0
	for wx in west_xs:
		max_west = maxf(max_west, wx)
	var min_east := 99.0
	for ex in east_xs:
		min_east = minf(min_east, ex)
	_assert(min_east - max_west > 7.2, "West bistro & East hearth clusters separated by > 7.2m earshot", min_east - max_west)

	# Verify indoor peers mounted under indoor_peers_root & outdoor peer hidden/sleeping
	_assert(k.harbor_peers.indoor_peers_root != null and is_instance_valid(k.harbor_peers.indoor_peers_root), "indoor_peers_root mounted under interior_stage")
	var p1_act: ValleyResidentActor = (k.harbor_peers._peers["aaaa1111bbbb2222"] as Dictionary)["actor"] as ValleyResidentActor
	var p_out_act: ValleyResidentActor = (k.harbor_peers._peers["9999888877776666"] as Dictionary)["actor"] as ValleyResidentActor
	_assert(p1_act.get_parent() == k.harbor_peers.indoor_peers_root and p1_act.visible, "cafe peer mounted & visible indoors")
	_assert(not p_out_act.visible and k.harbor_peers.is_peer_sleeping("9999888877776666"), "outdoor peer hidden & sleeping while local hero is in cafe")
	_assert(k.get_harbor_cafe_occupant_count() == 4, "cafe occupant count includes 3 remote peers + local hero (4)")

	# Verify clicking indoor peer resolves passport card
	var p3_pos: Vector3 = (k.harbor_peers._peers["eeee5555ffff6666"] as Dictionary)["world_pos"] as Vector3
	var in_peer_acts := k.resolve_world_actions({"ok": true, "indoor": true, "pos": p3_pos}, false)
	_assert(not in_peer_acts.is_empty() and String(in_peer_acts[0].get("kind", "")) == "harbor_peer_card", "clicking indoor cafe peer opens passport card", in_peer_acts)

	# Verify co-sitting on 2-seat cf_east_sofa (peer holds slot 0 -> local hero claims slot 1!)
	k.harbor_net.sent_frames_log.clear()
	var sofa_ent := k.interior_stage.get_furniture_entry("cf_east_sofa")
	k._handle_indoor_furniture_interact({"uid": "cf_east_sofa", "sub": "sit", "item_id": "furn_plush_sofa", "seat_hint": sofa_ent["world_pos"]})
	_assert(k._indoor_seated and k._harbor_active_seat_uid == "cafe:cf_east_sofa:1", "local hero co-sits on free slot 1 of cf_east_sofa", k._harbor_active_seat_uid)
	var sent_seat_frame := false
	for fr2 in k.harbor_net.sent_frames_log:
		if String(fr2.get("t", "")) == "state" and String(fr2.get("seat_uid", "")) == "cafe:cf_east_sofa:1" and String(fr2.get("zone", "")) == "cafe":
			sent_seat_frame = true
	_assert(sent_seat_frame, "sitting indoors sends state with zone='cafe' and seat_uid='cafe:cf_east_sofa:1'")

	# Verify seat_occupied rejection stands local hero back up cleanly
	k._on_harbor_seat_rejected()
	_assert(not k._indoor_seated and k._harbor_active_seat_uid.is_empty(), "seat_occupied rejection stands local hero up cleanly")

	# Verify P0-SAFE EXIT: exiting interior MUST NOT free any peer actor!
	var tracked_actors: Array[ValleyResidentActor] = k.harbor_peers.get_all_peer_actors()
	_assert(tracked_actors.size() == 4, "tracking all 4 remote peer actors before exit")
	k.harbor_net.sent_frames_log.clear()
	var ex_r := k.exit_interior()
	_assert(bool(ex_r.get("ok", false)) and not k.is_in_harbor_cafe(), "exit_interior returns cleanly to North Plaza", ex_r)
	var all_valid := true
	for ta in tracked_actors:
		if not is_instance_valid(ta):
			all_valid = false
	_assert(all_valid, "ZERO IsleHarborPeers actors freed during interior_stage.exit()!")
	var sent_out_zone := false
	for fr3 in k.harbor_net.sent_frames_log:
		if String(fr3.get("t", "")) == "move" and String(fr3.get("zone", "")) == "outdoors":
			sent_out_zone = true
	_assert(sent_out_zone, "exiting cafe sends wire move with zone='outdoors'")
	_assert(k.get_harbor_cafe_occupant_count() == 3, "after exit, 3 remote cafe peers keep outdoor occupancy at 3")
	var st_after: Dictionary = k.world_props.get_harbor_cafe_occupancy_state()
	_assert(bool(st_after.get("plaque_visible", false)) and String(st_after.get("label_text", "")) == "屋内 3 人", "outdoor plaque still shows '屋内 3 人' after local exit", st_after)


func _section_4_indoor_no_place_redline(k: IsleKernel) -> void:
	print("[4/6] Strict indoor no-place & no-drop redline...")
	# Outdoors first: pocket modal exposes harbor_place for furn_camp_stool
	var stool_slot := -1
	var apple_slot := -1
	for i in range(k.pockets.slots.size()):
		var sd: Dictionary = k.pockets.slots[i] as Dictionary
		if String(sd.get("id", "")) == "furn_camp_stool":
			stool_slot = i
		elif String(sd.get("id", "")) == "fruit_apple":
			apple_slot = i
	_assert(stool_slot >= 0 and apple_slot >= 0, "test stool & apple present in pockets")

	var pm = k.ui_root.pocket_modal
	pm._open_slot_popover(stool_slot)
	var out_ids: Array[String] = []
	for a in pm._popover_actions:
		out_ids.append(String((a as Dictionary).get("id", "")))
	_assert(out_ids.has("harbor_place") and out_ids.has("harbor_drop"), "outdoors Harbor pocket popover shows harbor_place & harbor_drop", out_ids)

	# Enter Harbor cafe -> pocket modal hides harbor_place & harbor_drop AND shared_items rejects with 0 loss!
	k.enter_cafe_shop()
	_assert(pm.in_harbor_interior, "pocket_modal.in_harbor_interior synced true inside Harbor cafe")
	pm._open_slot_popover(stool_slot)
	var in_ids: Array[String] = []
	for a2 in pm._popover_actions:
		in_ids.append(String((a2 as Dictionary).get("id", "")))
	_assert(not in_ids.has("harbor_place") and not in_ids.has("harbor_drop"), "indoor Harbor cafe pocket popover hides harbor_place & harbor_drop", in_ids)

	var pre_stools := k.pockets.count_item("furn_camp_stool")
	var pre_apples := k.pockets.count_item("fruit_apple")
	var pre_escrow := k.nook_miles.harbor_escrow.size()
	var rp := k.harbor_shared_items.request_place_from_pocket(stool_slot, Vector2i(56, 54), Vector2i(0, 1))
	var rd := k.harbor_shared_items.request_drop_from_pocket(apple_slot, Vector2i(56, 54), Vector2i(0, 1))
	_assert(not bool(rp.get("ok", true)) and String(rp.get("reason", "")) == "indoor_no_place", "request_place_from_pocket rejected indoors with indoor_no_place", rp)
	_assert(not bool(rd.get("ok", true)) and String(rd.get("reason", "")) == "indoor_no_place", "request_drop_from_pocket rejected indoors with indoor_no_place", rd)
	_assert(k.pockets.count_item("furn_camp_stool") == pre_stools and k.pockets.count_item("fruit_apple") == pre_apples, "0 pocket items lost on indoor rejection")
	_assert(k.nook_miles.harbor_escrow.size() == pre_escrow, "0 escrow entries created on indoor rejection")


func _section_5_coffee_econ_and_3d_cups(k: IsleKernel, cat: ValleyCatalog) -> void:
	print("[5/6] Local-wallet 200G dine-in, Harbor Day-1 300G takeout, 8 3D cups & 0G gift resale...")
	_assert(k.is_in_harbor_cafe(), "still inside Harbor cafe")
	_assert(not k.cafe.is_open and not k.cafe.takeout_unlocked and k.cafe.patron_days == 0, "fresh cafe state on Day 1")

	# 1. Harbor Day-1 300 G Takeout (even with patron_days == 0 and home cafe closed!)
	var bells_before: int = k.wallet.pocket_bells + k.wallet.abd_bells
	k.harbor_net.sent_frames_log.clear()
	var tk1 := k.cafe_order_takeout_op("cafe_oat_latte")
	_assert(bool(tk1.get("ok", false)), "Harbor Day-1 300 G takeout succeeds!", tk1)
	_assert((k.wallet.pocket_bells + k.wallet.abd_bells) == bells_before - 300, "takeout deducted exactly 300 G", k.wallet.pocket_bells + k.wallet.abd_bells)
	_assert(k.cafe.patron_days == 1 and k.cafe.total_cups_served == 1, "Day-1 takeout incremented patron_days -> 1", [k.cafe.patron_days, k.cafe.total_cups_served])
	_assert(not k.cafe.takeout_unlocked, "takeout_unlocked stays false until 3d milestone (invariant preserved)")
	_assert(k.cafe.validate_state(k.tile_map).is_empty(), "IsleCafe.validate_state passes with 0 errors while home cafe.is_open == false", k.cafe.validate_state(k.tile_map))
	_assert(k.player_actor.equipped_prop_id == "cafe_takeout_oat", "Hero auto-equips 3D cafe_takeout_oat cup indoors", k.player_actor.equipped_prop_id)
	var synced_oat := false
	for fr in k.harbor_net.sent_frames_log:
		if String(fr.get("t", "")) == "state" and String(fr.get("held_tool", "")) == "cafe_takeout_oat":
			synced_oat = true
	_assert(synced_oat, "held_tool='cafe_takeout_oat' synced over Harbor net")

	# 2. Local-wallet 200 G Dine-in (+1 stamina & 3D dine-in porcelain cup)
	var bells_pre_dine: int = k.wallet.pocket_bells + k.wallet.abd_bells
	var stam_pre: int = k.stamina.current
	var di := k.cafe_order_dine_in_op("cafe_citrus_brew", "cool")
	_assert(bool(di.get("ok", false)), "200 G dine-in succeeds on Harbor", di)
	_assert((k.wallet.pocket_bells + k.wallet.abd_bells) == bells_pre_dine - 200, "dine-in deducted 200 G")
	_assert(k.stamina.current == mini(10, stam_pre + 1), "dine-in granted +1 stamina")
	_assert(k.player_actor.equipped_prop_id == "cafe_citrus_brew", "dine-in equips 3D cafe_citrus_brew cup", k.player_actor.equipped_prop_id)
	_assert(k.cafe.validate_state(k.tile_map).is_empty(), "IsleCafe.validate_state stays 0 errors after dine-in", k.cafe.validate_state(k.tile_map))

	# 3. Verify all 4 brew variants resolve to 4 distinct takeout prop IDs & ALL 8 cups build 3D nodes!
	var brew_expect := {
		"cafe_blend_tide": "cafe_takeout_tide",
		"cafe_oat_latte": "cafe_takeout_oat",
		"cafe_citrus_brew": "cafe_takeout_citrus",
		"cafe_cane_mocha": "cafe_takeout_mocha",
	}
	for bk in brew_expect.keys():
		var rid := IsleItemModelForgeScript.resolve_handheld_prop_id_for_slot({"id": "cafe_takeout_coffee", "meta": {"brew_id": bk}}, k.db)
		_assert(rid == String(brew_expect[bk]), "slot brew %s -> %s" % [bk, brew_expect[bk]], rid)
	for cup_id in ["cafe_takeout_tide", "cafe_takeout_oat", "cafe_takeout_citrus", "cafe_takeout_mocha", "cafe_blend_tide", "cafe_oat_latte", "cafe_citrus_brew", "cafe_cane_mocha"]:
		var cup_node := ValleyPropForgeScript.build_handheld_prop_node(cat, cup_id)
		_assert(cup_node != null and not cup_node.find_children("*", "MeshInstance3D", true, false).is_empty(), "3D handheld cup builds non-empty mesh: %s" % cup_id)
		if cup_node != null:
			cup_node.free()

	# 4. Daily takeout cap (2nd & 3rd succeed; 4th hits daily_takeout_limit) + 3-sip mechanic + 0G gift resale
	var tk2 := k.cafe_order_takeout_op("cafe_citrus_brew")
	var tk3 := k.cafe_order_takeout_op("cafe_blend_tide")
	var tk4 := k.cafe_order_takeout_op("cafe_cane_mocha")
	_assert(bool(tk2.get("ok", false)) and bool(tk3.get("ok", false)), "2nd & 3rd takeout cups succeed")
	_assert(not bool(tk4.get("ok", true)) and String(tk4.get("reason", "")) == "daily_takeout_limit", "4th takeout hits daily_takeout_limit", tk4)

	# 3 sips on tk1 slot
	var tk1_slot := int(tk1.get("slot_idx", -1))
	_assert(tk1_slot >= 0, "tk1 slot_idx valid")
	var sip1 := k.trees.eat_from_pocket(tk1_slot, true)
	var sip2 := k.trees.eat_from_pocket(tk1_slot, true)
	var sip3 := k.trees.eat_from_pocket(tk1_slot, true)
	_assert(int(sip1.get("sips_left", -1)) == 2 and int(sip2.get("sips_left", -1)) == 1 and int(sip3.get("sips_left", -1)) == 0, "takeout cup has 3 sips (3->2->1->0)", [sip1, sip2, sip3])
	_assert(k.pockets.get_slot(tk1_slot).is_empty(), "takeout cup slot removed after 3rd sip")

	# 0 G resale protection via convert_to_claimed_gift
	var tk2_slot := int(tk2.get("slot_idx", -1))
	var gift_slot := IsleHarborSharedItemsScript.convert_to_claimed_gift(k.pockets.get_slot(tk2_slot), "aaaa1111bbbb2222", "海风旅人", "晴屿")
	var gmeta := gift_slot.get("meta", {}) as Dictionary
	_assert(bool(gmeta.get("harbor_gift", false)) and int(gmeta.get("sell_price_override", -1)) == 0, "convert_to_claimed_gift stamps harbor_gift & sell_price_override=0", gmeta)
	_assert(IsleShopScript.quote_single_unit_sell(gift_slot, k.db, k.tile_map.native_fruit) == 0, "gifted takeout coffee resells for 0 G")

	# Exit cafe holding takeout cup -> verify 3D cup persists outdoors!
	k.pockets.equip_slot(tk2_slot)
	k.exit_interior()
	_assert(k.player_actor.equipped_prop_id == "cafe_takeout_citrus", "holding takeout cup persists after walking outdoors onto Harbor", k.player_actor.equipped_prop_id)


func _section_6_external_agent_and_maibot(k: IsleKernel) -> void:
	print("[6/6] External Agent (clover) Harbor cafe access & MaiBot context...")
	var lms := IsleAgentNavScript.landmarks(k)
	for lk in ["plaza", "dock", "harbor_cafe", "harbor_port_arch", "harbor_hill_pavilion", "harbor_grand_lighthouse"]:
		_assert(lms.has(lk), "IsleAgentNavigation.landmarks exposes %s on Harbor" % lk, lms.keys())

	# Advance takeout day key slightly so Agent can test ordering a fresh mocha takeout cup too!
	k.cafe.takeout_count_today = 0

	var gw := k.resident_gateway
	_assert(gw != null, "resident_gateway present")

	# 1. Agent enters Harbor cafe, orders mocha takeout, & sits via start_activity(kind="cafe")
	var act_cf: Dictionary = gw._execute_resident_verb("clover", "start_activity", {
		"kind": "cafe",
		"order": "takeout",
		"brew_id": "cafe_cane_mocha",
		"uid": "any",
	})
	_assert(bool(act_cf.get("ok", false)) and k.is_in_harbor_cafe(), "agent start_activity(cafe) entered Harbor cafe", act_cf)
	_assert(k._indoor_seated and String(k._harbor_active_seat_uid).begins_with("cafe:"), "agent sat in Harbor cafe seat", k._harbor_active_seat_uid)
	_assert(k.player_actor.equipped_prop_id == "cafe_takeout_mocha", "agent holds 3D mocha takeout cup", k.player_actor.equipped_prop_id)

	# 2. Verify observe & IsleMaiBotContext inside Harbor cafe
	var obs: Dictionary = gw._handle_observe("clover")
	var hobs: Dictionary = (obs.get("isle", {}) as Dictionary).get("harbor", {}) as Dictionary
	_assert(String(hobs.get("zone", "")) == "cafe", "observe.isle.harbor.zone == 'cafe'", hobs)
	_assert(int(hobs.get("cafe_occupant_count", 0)) >= 1, "observe.isle.harbor.cafe_occupant_count >= 1", hobs)
	_assert((hobs.get("cafe_seats", []) as Array).size() == 14, "observe.isle.harbor.cafe_seats lists all 14 seats", (hobs.get("cafe_seats", []) as Array).size())
	_assert((hobs.get("cafe_brews", []) as Array).size() == 4, "observe.isle.harbor.cafe_brews lists all 4 brews")
	_assert(IsleMaiBotContextScript._describe_location(k, "clover") == "海港 · 潮音咖啡馆", "MaiBot context describes location as '海港 · 潮音咖啡馆'", IsleMaiBotContextScript._describe_location(k, "clover"))

	# 3. Agent speaks & reacts inside Harbor cafe
	var say_r: Dictionary = gw._execute_resident_verb("clover", "say", {"text": "这杯琥珀摩卡真香呀"})
	_assert(bool(say_r.get("ok", false)), "agent say works inside Harbor cafe", say_r)
	var react_r: Dictionary = gw._execute_resident_verb("clover", "react", {"reaction": "sparkle"})
	_assert(bool(react_r.get("ok", false)), "agent react works inside Harbor cafe", react_r)

	# 4. Agent sips takeout coffee via eat_meal inside Harbor cafe
	var mocha_slot := int((act_cf.get("order", {}) as Dictionary).get("slot_idx", -1))
	var mocha_item := k.pockets.get_slot(mocha_slot)
	var eat_r: Dictionary = gw._execute_resident_verb("clover", "eat_meal", {"slot": mocha_slot, "item": mocha_item})
	_assert(bool(eat_r.get("ok", false)) and int(eat_r.get("sips_left", -1)) == 2, "agent eat_meal sips takeout coffee (3->2) inside Harbor cafe", eat_r)

	# 5. Agent exits cafe back to Harbor plaza via walk(destination="plaza")
	var walk_r: Dictionary = gw._execute_resident_verb("clover", "walk", {"destination": "plaza"})
	_assert(bool(walk_r.get("ok", false)) and not k.is_in_harbor_cafe() and String(walk_r.get("zone", "")) == "outdoors", "agent walk(destination='plaza') exits cafe cleanly to Harbor outdoors", walk_r)
