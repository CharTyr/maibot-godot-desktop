extends SceneTree
## Public Harbor ("海港") Phase 5 Comprehensive Headless Verification Suite:
##   1. Phase 5 Harbor Map & 4 Architectural Landmarks (`harbor_cafe`, `harbor_port_arch`,
##      `harbor_hill_pavilion`, `harbor_grand_lighthouse`), 15 NO_PLACE_RECTS, A* pathing straight
##      through the South Pier arch (cx in 55..57) and under the NE hill pavilion, + 3D meshes/lights.
##   2. Outdoor "潮音咖啡馆" Presence Awareness: 0 occupants hidden -> 1 & 3 simulated "cafe" peers
##      light warm window glow + display "屋内 1 人" / "屋内 3 人".
##   3. Spacious 26.0m x 20.0m Harbor "潮音咖啡馆" Interior: 28 reachable fixed seats across 4 areas,
##      single-screen shop_framing, 3-wall interactive curtains & Harbor weather lighting, barista "焙豆",
##      "cafe:<uid>:<slot>" co-sitting & seat_occupied rejection, indoor peer rendering & ray-pick, and P0-safe exit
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
const SeatingScript = preload("res://scripts/isle/world/isle_seating.gd")
const VoxelBridgeScript = preload("res://scripts/voxel_character/voxel_recipe_bridge.gd")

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
			await _section_7_review_fix_regressions(k)
			await _section_8_rework_review_regressions(k, cat)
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

	_assert(IsleHarborGenScript.NO_PLACE_RECTS.size() == 16, "NO_PLACE_RECTS has 16 entries (incl. Phase 6 harbor_photo_stage)", IsleHarborGenScript.NO_PLACE_RECTS.size())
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
	_assert(bmeta.size() == 5, "landmarks.harbor_buildings records all 5 Harbor landmarks (incl. Phase 6 harbor_clock_tower)", bmeta.size())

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

	# Critical: NE Hill Pavilion (面南敞亭) north half (cx=68..72, cz=28..30) is STRICTLY BLOCKED,
	# while south-eave verandah (70,31) & all south-facing seating (cz=31..33) remain walkable/reachable!
	var north_blocked := true
	for ncz in range(28, 31):
		for ncx in range(68, 73):
			if nav.is_walkable(ncx, ncz):
				north_blocked = false
	_assert(north_blocked, "harbor_hill_pavilion northern covered backdrop (cx=68..72, cz=28..30) strictly non-walkable")
	var pav_path: Dictionary = nav.find_path_cells(Vector2i(56, 60), Vector2i(70, 31))
	_assert(bool(pav_path.get("ok", false)), "A* path reaches harbor_hill_pavilion south-eave aisle (70,31)", pav_path)
	_assert(nav.is_walkable(70, 31) and nav.is_walkable(69, 32) and nav.is_walkable(71, 32), "harbor_hill_pavilion south eave & forecourt walkable")
	_assert(hm.placements.has("hb_ne_tea_bench") and hm.placements.has("hb_ne_tea_bench_e") and hm.placements.has("hb_ne_stool_w") and hm.placements.has("hb_ne_stool_e") and hm.placements.has("hb_ne_stone_table"), "south-facing NE pavilion benches (cz=31) & front stone stools/table (cz=33) present")
	_assert(int((hm.placements["hb_ne_tea_bench"] as Dictionary).get("cz", -1)) == 31 and int((hm.placements["hb_ne_tea_bench"] as Dictionary).get("rot", -1)) == 0, "hb_ne_tea_bench sits on south eave row cz=31 facing South (rot=0)")
	_assert(int((hm.placements["hb_ne_tea_bench_e"] as Dictionary).get("cz", -1)) == 31 and int((hm.placements["hb_ne_tea_bench_e"] as Dictionary).get("rot", -1)) == 0, "hb_ne_tea_bench_e sits on south eave row cz=31 facing South (rot=0)")
	# [P1-1] Uniform L2 terrace elevation across entire NE Hill Pavilion terrace (cx=67..72, cz=28..34)
	var pav_l2_bad: Array[String] = []
	for pcz in range(28, 35):
		for pcx in range(67, 73):
			if hm.get_height(pcx, pcz) != 2:
				pav_l2_bad.append("(%d,%d)=h%d" % [pcx, pcz, hm.get_height(pcx, pcz)])
	_assert(pav_l2_bad.is_empty(), "[P1-1] NE pavilion terrace (cx=67..72, cz=28..34) uniformly L2 (h=2)", pav_l2_bad)
	_assert(hm.placements.has("hb_ne_bush_2") and hm.get_ground(74, 30) == IsleTileMapScript.Ground.GRASS and hm.get_height(74, 30) >= 1, "[P1-1] hb_ne_bush_2 at (74,30) sits cleanly on valid grass")
	# Open-air cafe patio south of awning (cz=54) with clear central doorway approach (cx=55..57)!
	for pat_id in ["hb_cafe_patio_chair_wl", "hb_cafe_patio_table_w", "hb_cafe_patio_chair_wr", "hb_cafe_patio_chair_el", "hb_cafe_patio_table_e", "hb_cafe_patio_chair_er"]:
		_assert(hm.placements.has(pat_id) and int((hm.placements[pat_id] as Dictionary).get("cz", -1)) == 54, "open-air cafe patio prop %s sits south of awning at cz=54" % pat_id)
	_assert(nav.is_walkable(55, 53) and nav.is_walkable(56, 53) and nav.is_walkable(56, 54) and nav.is_walkable(56, 55), "cafe front doorway corridor remains 100% open & walkable")
	# Shallow 1-tile port arch wings on cz=69
	_assert(int((hm.placements["harbor_port_arch_wing_w"] as Dictionary).get("h", 0)) == 1 and int((hm.placements["harbor_port_arch_wing_e"] as Dictionary).get("h", 0)) == 1, "port arch wings use slim 1-tile depth on cz=69")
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
				_assert(bodies.size() >= 5, "harbor_hill_pavilion has corner post + PavilionBackdropSolid colliders", bodies.size())
				_assert(node.find_child("PavilionBackdropSolid", true, false) != null, "harbor_hill_pavilion has solid 3D north backdrop collider")
				_assert(float(node.get_meta("pavilion_roof_depth_m", 99.0)) <= 4.2 and float(node.get_meta("pavilion_south_eave_local_z", 99.0)) < 0.0, "harbor_hill_pavilion roof is shallow (<=4.2m) & shifted north of cz=31 seating", [node.get_meta("pavilion_roof_depth_m"), node.get_meta("pavilion_south_eave_local_z")])
			if bid == "harbor_port_arch":
				var ad_m := float(node.get_meta("arch_depth_m", 99.0))
				_assert(ad_m > 1.1 and ad_m <= 1.5, "harbor_port_arch depth_m <= 1.5m (got %.2fm)" % ad_m, ad_m)
			if bid == "harbor_cafe":
				_assert(node.find_child("CafeBistroSolid", true, false) == null, "harbor_cafe removes parasol bistro set under eave (uses real forecourt seats)")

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

	# Verify outdoor peer stays separate from cafe count AND receives voxel_occlusion.gdshader ONLY when on-screen awake outdoors!
	k.teleport_player_to_cell(Vector2i(56, 60))
	k.harbor_peers.add_or_update_peer({
		"fp_id": "9999888877776666",
		"name": "港湾漫步者",
		"home": "礁石港",
		"zone": "outdoors",
		"cx": 56.0,
		"cz": 61.0,
	})
	# Far off-screen peer (cz=20, >40 tiles away) MUST sleep and keep occlusion overlay OFF!
	k.harbor_peers.add_or_update_peer({
		"fp_id": "7777666655554444",
		"name": "远山旅人",
		"home": "松岭",
		"zone": "outdoors",
		"cx": 20.0,
		"cz": 20.0,
	})
	k.harbor_peers.update_visibility_sleep()
	var near_act: ValleyResidentActor = (k.harbor_peers._peers["9999888877776666"] as Dictionary)["actor"] as ValleyResidentActor
	var far_act: ValleyResidentActor = (k.harbor_peers._peers["7777666655554444"] as Dictionary)["actor"] as ValleyResidentActor
	var cafe_p_act: ValleyResidentActor = (k.harbor_peers._peers["aaaa1111bbbb2222"] as Dictionary)["actor"] as ValleyResidentActor
	_assert(not k.harbor_peers.is_peer_sleeping("9999888877776666") and near_act.voxel_rig != null and bool(near_act.voxel_rig.get("_occlusion_enabled")), "on-screen awake outdoor peer enables voxel_occlusion.gdshader silhouette")
	_assert(k.harbor_peers.is_peer_sleeping("7777666655554444") and far_act.voxel_rig != null and not bool(far_act.voxel_rig.get("_occlusion_enabled")), "off-screen sleeping outdoor peer disables occlusion overlay (0 extra draw passes)")
	_assert(cafe_p_act.voxel_rig != null and not bool(cafe_p_act.voxel_rig.get("_occlusion_enabled")), "different-zone indoor peer keeps occlusion overlay OFF")
	_assert(k.harbor_peers.get_occlusion_enabled_peer_count() == 1, "exactly 1 on-screen outdoor peer has occlusion enabled", k.harbor_peers.get_occlusion_enabled_peer_count())
	k.harbor_peers.remove_peer("7777666655554444")
	_assert(k.get_harbor_cafe_occupant_count() == 3, "outdoor peer does not inflate cafe occupant count")


func _section_3_cafe_interior_and_sync(k: IsleKernel) -> void:
	print("[3/6] Harbor cafe 26.0x20.0m interior, 28 seats, single-screen framing, co-sitting & safe exit...")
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
	_assert(absf(float(spec.get("width_m", 0.0)) - 26.0) < 0.05 and absf(float(spec.get("depth_m", 0.0)) - 20.0) < 0.05, "Harbor cafe interior is 26.0m x 20.0m", spec)
	_assert(String(spec.get("title_zh", "")) == "潮音咖啡馆" and not bool(spec.get("editable", true)), "title is 潮音咖啡馆 and editable == false")
	_assert(k.camera_rig != null and bool(k.camera_rig.shop_framing), "26x20m Harbor cafe enables single-screen shop_framing")
	_assert(k.harbor_peers.get_occlusion_enabled_peer_count() == 0, "ALL remote peers disable occlusion overlay when local hero enters cafe", k.harbor_peers.get_occlusion_enabled_peer_count())
	var wins: Array = spec.get("windows", []) as Array
	var wall_set := {}
	for wv in wins:
		wall_set[String((wv as Dictionary).get("wall", ""))] = true
	_assert(wall_set.has("back") and wall_set.has("left") and wall_set.has("right") and wins.size() == 10, "3-wall interactive windows present (10 total: 4 back + 3 left + 3 right)", [wall_set, wins.size()])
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

	# Verify ALL 28 fixed seats across 4 areas (6 bar + 8 communal + 8 west + 6 east) are reachable and West vs East > 7.2m!
	var seat_slots := 0
	var reachable_slots := 0
	var unreachable_uids: Array[String] = []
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
			else:
				unreachable_uids.append("%s:%d" % [uid, actual_sl])
	_assert(seat_slots == 28, "Harbor cafe has exactly 28 fixed seats (6 bar + 8 communal + 8 west + 6 east)", seat_slots)
	_assert(reachable_slots == 28, "ALL 28 cafe seats are walkable/reachable from spawn", "%d/28 unreachable=%s" % [reachable_slots, str(unreachable_uids)])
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
	_assert((hobs.get("cafe_seats", []) as Array).size() == 28, "observe.isle.harbor.cafe_seats lists all 28 seats", (hobs.get("cafe_seats", []) as Array).size())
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


func _section_7_review_fix_regressions(k: IsleKernel) -> void:
	print("[7/7] Regression tests for all 10 P5-B code review findings (P0-1 .. P3-10)...")

	# [P0-1] interior_stage.reconcile(true) MUST NOT free HarborIndoorPeersRoot or remote cafe peer actors!
	var p_reconcile_fp := "a1a2b3b4c5c6d7d8"
	k.harbor_peers.add_or_update_peer({
		"fp_id": p_reconcile_fp,
		"name": "重建测试旅人",
		"home": "晴屿",
		"zone": "cafe",
		"cx": -2.5,
		"cz": 1.2,
	})
	var ent_r := k.enter_cafe_shop()
	_assert(bool(ent_r.get("ok", false)) and k.is_in_harbor_cafe(), "[P0-1] entered Harbor cafe for reconcile test", ent_r)
	var peer_act_before: ValleyResidentActor = (k.harbor_peers._peers[p_reconcile_fp] as Dictionary)["actor"] as ValleyResidentActor
	_assert(is_instance_valid(peer_act_before) and peer_act_before.visible, "[P0-1] cafe peer actor valid & visible before reconcile(true)")
	k.interior_stage.reconcile(true)
	await process_frame
	await process_frame
	_assert(is_instance_valid(peer_act_before), "[P0-1] peer_actor stays valid after interior_stage.reconcile(true) + frames")
	_assert(is_instance_valid(k.harbor_peers.indoor_peers_root), "[P0-1] indoor_peers_root stays valid after reconcile(true)")
	if is_instance_valid(peer_act_before) and is_instance_valid(k.harbor_peers.indoor_peers_root):
		_assert(peer_act_before.visible and peer_act_before.get_parent() == k.harbor_peers.indoor_peers_root, "[P0-1] peer_actor remains visible & parented under HarborIndoorPeersRoot after reconcile(true)")

	# [P1-4] Indoor remote peer A* pathfinding uses IsleInteriorWalk.find_path_world (not nonexistent find_path)
	k.harbor_peers.apply_peer_move({
		"fp_id": p_reconcile_fp,
		"zone": "cafe",
		"cx": -5.5,
		"cz": -3.2,
		"tx": 5.5,
		"tz": 2.4,
		"waypoints": [],
	})
	var pd_nav: Dictionary = k.harbor_peers._peers[p_reconcile_fp] as Dictionary
	var computed_wps: Array = pd_nav.get("waypoints", []) as Array
	_assert(computed_wps.size() >= 2, "[P1-4] indoor peer_move without wire waypoints builds A* path via find_path_world", computed_wps.size())

	# [P1-5] Indoor peer_move respects 0.35m stand-up threshold AND explicit seat_uid == ""
	k.harbor_peers.apply_peer_state({
		"fp_id": p_reconcile_fp,
		"zone": "cafe",
		"cx": -2.5,
		"cz": -1.5,
		"seat_uid": "cafe:cf_stool1:0",
	})
	var st_seated := k.harbor_peers.get_peer_state(p_reconcile_fp)
	_assert(String(st_seated.get("seat_uid", "")) == "cafe:cf_stool1:0", "[P1-5] cafe peer seated on cf_stool1:0", st_seated)
	var seat_wp: Vector3 = (k.harbor_peers._peers[p_reconcile_fp] as Dictionary)["world_pos"] as Vector3
	# 0.45m step indoors (> 0.35m, < 0.65m) MUST stand peer up and clear seat_uid!
	k.harbor_peers.apply_peer_move({
		"fp_id": p_reconcile_fp,
		"zone": "cafe",
		"cx": seat_wp.x,
		"cz": seat_wp.z,
		"tx": seat_wp.x + 0.45,
		"tz": seat_wp.z,
	})
	_assert(String(k.harbor_peers.get_peer_state(p_reconcile_fp).get("seat_uid", "x")).is_empty(), "[P1-5] 0.45m indoor step releases cafe seat (> 0.35m)")
	_assert(not peer_act_before.is_seated_or_seating(), "[P1-5] peer actor stands up after 0.45m indoor step")
	# Explicit seat_uid == "" with tiny 0.05m move ALSO releases cafe seat!
	k.harbor_peers.apply_peer_state({
		"fp_id": p_reconcile_fp,
		"zone": "cafe",
		"cx": -2.5,
		"cz": -1.5,
		"seat_uid": "cafe:cf_stool1:0",
	})
	var seat_wp2: Vector3 = (k.harbor_peers._peers[p_reconcile_fp] as Dictionary)["world_pos"] as Vector3
	k.harbor_peers.apply_peer_move({
		"fp_id": p_reconcile_fp,
		"zone": "cafe",
		"cx": seat_wp2.x,
		"cz": seat_wp2.z,
		"tx": seat_wp2.x + 0.05,
		"tz": seat_wp2.z,
		"seat_uid": "",
	})
	_assert(String(k.harbor_peers.get_peer_state(p_reconcile_fp).get("seat_uid", "x")).is_empty() and not peer_act_before.is_seated_or_seating(), "[P1-5] explicit seat_uid='' on peer_move clears seat even for 0.05m step")

	# [P2-6] Client "cafe" coordinate clamps aligned 1:1 to server [-14.5..14.5, -11.5..11.5]
	k.harbor_net.sent_frames_log.clear()
	k.harbor_net.send_move(-16.0, -13.0, 16.0, 13.0, [[-16.0, 13.0], [16.0, -13.0]], "cafe")
	var last_mv: Dictionary = k.harbor_net.sent_frames_log.back() as Dictionary
	_assert(is_equal_approx(float(last_mv.get("cx", 0.0)), -14.5) and is_equal_approx(float(last_mv.get("cz", 0.0)), -11.5), "[P2-6] net_client clamps cafe min coords to [-14.5, -11.5]", last_mv)
	_assert(is_equal_approx(float(last_mv.get("tx", 0.0)), 14.5) and is_equal_approx(float(last_mv.get("tz", 0.0)), 11.5), "[P2-6] net_client clamps cafe max coords to [14.5, 11.5]", last_mv)
	var peer_clamped_wp: Vector3 = k.harbor_peers._zone_coords_to_world("cafe", 16.0, 13.0)
	_assert(peer_clamped_wp.x <= 14.501 and peer_clamped_wp.z <= 11.501, "[P2-6] harbor_peers clamps cafe world pos within [-14.5..14.5, -11.5..11.5]", peer_clamped_wp)

	# [P2-7] _sync_cafe_cameo_npc() NEVER spawns home-island cameos on Harbor even when home cafe.is_open == true
	var prev_cafe_open := k.cafe.is_open
	k.cafe.is_open = true
	k._sync_cafe_cameo_npc()
	var npc_keys_after_sync: Array = k.interior_stage._indoor_npc_actors.keys()
	_assert(npc_keys_after_sync.size() <= 1 and (npc_keys_after_sync.is_empty() or npc_keys_after_sync.has("barista_beidou")), "[P2-7] _sync_cafe_cameo_npc spawns 0 home cameos on Harbor when home cafe.is_open=true", npc_keys_after_sync)
	k.cafe.is_open = prev_cafe_open

	# [P1-2] Reconnect hello sends live cafe zone + welcome reconciles stolen seat & zone mismatch
	# Sub-case 1: Stale _self_profile_ctx overridden by live_profile_provider on _send_hello_handshake()
	k.harbor_net._self_profile_ctx["zone"] = "outdoors"
	k.harbor_net._self_profile_ctx["cx"] = 56.0
	k.harbor_net._self_profile_ctx["cz"] = 73.0
	k.harbor_net.current_room_id = "pub-1"
	k.harbor_net.sent_frames_log.clear()
	k.harbor_net._send_hello_handshake()
	var hello_fr := {}
	for fr_h in k.harbor_net.sent_frames_log:
		if String((fr_h as Dictionary).get("t", "")) == "hello":
			hello_fr = fr_h as Dictionary
	_assert(String(hello_fr.get("zone", "")) == "cafe", "[P1-2] _send_hello_handshake queries live cafe zone instead of stale outdoors", hello_fr)
	_assert(absf(float(hello_fr.get("cx", 99.0))) <= 14.5 and absf(float(hello_fr.get("cz", 99.0))) <= 11.5, "[P1-2] _send_hello_handshake sends live cafe coordinates", hello_fr)

	# Sub-case 2a: Resumed welcome preserving SAME cafe seat MUST NOT emit spurious seat_uid=""!
	var stool2_ent := k.interior_stage.get_furniture_entry("cf_stool2")
	k._handle_indoor_furniture_interact({"uid": "cf_stool2", "sub": "sit", "item_id": "furn_cafe_barstool", "seat_hint": stool2_ent["world_pos"]})
	_assert(k._indoor_seated and k._harbor_active_seat_uid == "cafe:cf_stool2:0", "[P1-2] Hero seated on cf_stool2:0 before welcome", k._harbor_active_seat_uid)
	k.harbor_net.sent_frames_log.clear()
	k._on_harbor_welcome({
		"t": "welcome",
		"room_id": "pub-1",
		"resumed": true,
		"self_state": {"zone": "cafe", "cx": -1.5, "cz": -1.5, "seat_uid": "cafe:cf_stool2:0"},
		"peers": [],
		"placed_furniture": [],
		"ground_drops": [],
	})
	var cleared_seat_on_resume := false
	for fr_r in k.harbor_net.sent_frames_log:
		var frd := fr_r as Dictionary
		if String(frd.get("t", "")) == "state" and frd.has("seat_uid") and String(frd.get("seat_uid", "")).is_empty():
			cleared_seat_on_resume = true
	_assert(not cleared_seat_on_resume and k._indoor_seated and k._harbor_active_seat_uid == "cafe:cf_stool2:0", "[E2E-FIX] resumed welcome preserving same cafe seat does NOT emit seat_uid='' or stand Hero up", k.harbor_net.sent_frames_log)

	# Sub-case 2b: Stolen cafe seat on welcome(resumed=true, self_state={zone:"cafe", seat_uid:""}) stands Hero up indoors
	k._on_harbor_welcome({
		"t": "welcome",
		"room_id": "pub-1",
		"resumed": true,
		"self_state": {"zone": "cafe", "cx": 0.0, "cz": 2.0, "seat_uid": ""},
		"peers": [],
		"placed_furniture": [],
		"ground_drops": [],
	})
	_assert(not k._indoor_seated and k._harbor_active_seat_uid.is_empty() and not k.player_actor.is_seated_or_seating(), "[P1-2] welcome(resumed=true, seat_uid='') stands Hero up from stolen indoor cafe seat")

	# Sub-case 3: Door crossing during reconnect (srv_zone="outdoors" while local_zone="cafe") pushes authoritative cafe zone
	k._handle_indoor_furniture_interact({"uid": "cf_stool2", "sub": "sit", "item_id": "furn_cafe_barstool", "seat_hint": stool2_ent["world_pos"]})
	k.harbor_net.sent_frames_log.clear()
	k._on_harbor_welcome({
		"t": "welcome",
		"room_id": "pub-1",
		"resumed": true,
		"self_state": {"zone": "outdoors", "cx": 56.0, "cz": 55.2, "seat_uid": ""},
		"peers": [],
		"placed_furniture": [],
		"ground_drops": [],
	})
	var pushed_mv_cafe := false
	var pushed_st_cafe := false
	for fr_w in k.harbor_net.sent_frames_log:
		var fwd := fr_w as Dictionary
		if String(fwd.get("t", "")) == "move" and String(fwd.get("zone", "")) == "cafe":
			pushed_mv_cafe = true
		if String(fwd.get("t", "")) == "state" and String(fwd.get("zone", "")) == "cafe" and String(fwd.get("seat_uid", "x")).is_empty():
			pushed_st_cafe = true
	_assert(not k._indoor_seated and pushed_mv_cafe and pushed_st_cafe, "[P1-2] welcome zone mismatch (srv=outdoors, local=cafe) stands Hero up & pushes cafe zone to server", k.harbor_net.sent_frames_log)

	# [P2-8] invalid_seat_zone error stands Hero up cleanly indoors + seated hop never emits drift move!
	k._handle_indoor_furniture_interact({"uid": "cf_stool2", "sub": "sit", "item_id": "furn_cafe_barstool", "seat_hint": stool2_ent["world_pos"]})
	_assert(k._indoor_seated and k._harbor_active_seat_uid == "cafe:cf_stool2:0", "[P2-8] Hero seated indoors before invalid_seat_zone")
	k._harbor_was_moving = true
	k.harbor_net.sent_frames_log.clear()
	k._tick_harbor_local_move_sync(0.30)
	var drift_moves_while_seated := 0
	for fr_sd in k.harbor_net.sent_frames_log:
		if String((fr_sd as Dictionary).get("t", "")) == "move":
			drift_moves_while_seated += 1
	_assert(drift_moves_while_seated == 0, "[E2E-FIX] _tick_harbor_local_move_sync emits 0 move frames while seated/hopping to seat", drift_moves_while_seated)
	k.harbor_shared_items.on_server_error({"t": "error", "code": "invalid_seat_zone", "zone": "outdoors", "seat_uid": "cafe:cf_stool2:0"})
	_assert(not k._indoor_seated and k._harbor_active_seat_uid.is_empty() and not k.player_actor.is_seated_or_seating(), "[P2-8] invalid_seat_zone error stands Hero up indoors cleanly")

	# [P1-3] External Agent start_activity(kind="cafe", order="takeout") persisted IsleSession request_id idempotency across restarts!
	k.cafe.takeout_count_today = 0
	var gw := k.resident_gateway
	var bells_pre_idem: int = k.wallet.pocket_bells + k.wallet.abd_bells
	var r_idem1: Dictionary = gw._dispatch_verb_with_ctx("clover", "start_activity", {
		"kind": "cafe",
		"order": "takeout",
		"brew_id": "cafe_oat_latte",
	}, "req-idem-cafe-1", 1)
	_assert(bool(r_idem1.get("ok", false)), "[P1-3] initial agent start_activity(cafe, takeout) succeeds", r_idem1)
	var bells_after_first: int = k.wallet.pocket_bells + k.wallet.abd_bells
	_assert(bells_after_first == bells_pre_idem - 300, "[P1-3] first order charged exactly 300 G", [bells_pre_idem, bells_after_first])
	# Simulate process restart: wipe in-memory gateway receipts while persisted IsleSession receipts remain!
	gw._resident_receipts.clear()
	var r_idem2: Dictionary = gw._dispatch_verb_with_ctx("clover", "start_activity", {
		"kind": "cafe",
		"order": "takeout",
		"brew_id": "cafe_oat_latte",
	}, "req-idem-cafe-1", 1)
	_assert(bool(r_idem2.get("ok", false)) and bool(r_idem2.get("replayed", false)), "[P1-3] post-restart replay returns ok=true, replayed=true", r_idem2)
	_assert((k.wallet.pocket_bells + k.wallet.abd_bells) == bells_after_first, "[P1-3] post-restart replay did NOT double-charge 300 G", [bells_after_first, k.wallet.pocket_bells + k.wallet.abd_bells])
	var r_idem_conflict: Dictionary = gw._dispatch_verb_with_ctx("clover", "start_activity", {
		"kind": "cafe",
		"order": "takeout",
		"brew_id": "cafe_cane_mocha",
	}, "req-idem-cafe-1", 1)
	_assert(not bool(r_idem_conflict.get("ok", true)) and String(r_idem_conflict.get("reason", "")) == "request_id_conflict", "[P1-3] same request_id with altered payload rejected with request_id_conflict", r_idem_conflict)

	# [P3-9] cafe_order_takeout_op surfaces milestone toast notification & queues thumb_baker on milestone unlock!
	k.cafe.patron_days = 2
	k.cafe.high_water_coffee_day_key = 0
	k.cafe.last_coffee_day_key = 0
	k.cafe.takeout_count_today = 0
	k.cafe.claimed_milestones.clear()
	k.cafe.takeout_unlocked = false
	var tk_ms := k.cafe_order_takeout_op("cafe_blend_tide")
	var ms_arr: Array = tk_ms.get("milestones", []) as Array
	_assert(bool(tk_ms.get("ok", false)) and not ms_arr.is_empty() and k.cafe.takeout_unlocked, "[P3-9] takeout triggers 3-day milestone reward", tk_ms)
	if k.ui_root != null and k.ui_root.hud != null:
		var toast_v: Variant = k.ui_root.hud.get("_toast_text")
		var last_toast := str(toast_v) if toast_v != null else ""
		_assert(last_toast.contains("里程碑"), "[P3-9] takeout milestone updates HUD toast", last_toast)

	# [P1-2] Sub-case 4: Reverse door crossing (srv_zone="cafe" while local_zone="outdoors") pushes outdoors zone
	k.exit_interior()
	k.harbor_net.sent_frames_log.clear()
	k._on_harbor_welcome({
		"t": "welcome",
		"room_id": "pub-1",
		"resumed": true,
		"self_state": {"zone": "cafe", "cx": 0.0, "cz": 4.0, "seat_uid": ""},
		"peers": [],
		"placed_furniture": [],
		"ground_drops": [],
	})
	var pushed_mv_out := false
	var pushed_st_out := false
	for fr_wo in k.harbor_net.sent_frames_log:
		var fwod := fr_wo as Dictionary
		if String(fwod.get("t", "")) == "move" and String(fwod.get("zone", "")) == "outdoors":
			pushed_mv_out = true
		if String(fwod.get("t", "")) == "state" and String(fwod.get("zone", "")) == "outdoors":
			pushed_st_out = true
	_assert(pushed_mv_out and pushed_st_out, "[P1-2] welcome zone mismatch (srv=cafe, local=outdoors) pushes outdoors zone to server", k.harbor_net.sent_frames_log)

	# [P3-10] Pre-action send_move in IsleHarborSharedItems explicitly sends zone="outdoors"
	k.harbor_net.last_sent_zone = "cafe" # Force stale zone
	k.harbor_net.last_sent_cx = 0.0
	k.harbor_net.last_sent_cz = 0.0
	k.harbor_net.sent_frames_log.clear()
	var pre_mv_ok := k.harbor_net.send_move(50.0, 54.0, 50.0, 54.0, [], "outdoors")
	_assert(pre_mv_ok and k.harbor_net.last_sent_zone == "outdoors" and String(k.harbor_net._self_profile_ctx.get("zone", "")) == "outdoors", "[P3-10] explicit outdoors send_move updates both last_sent_zone and _self_profile_ctx")


func _section_8_rework_review_regressions(k: IsleKernel, cat: ValleyCatalog) -> void:
	print("[8/8] Regression tests for Harbor Phase 5 Rework review fixes (P1-1, P1-2, P2-1, P3-1)...")
	var hm: IsleTileMap = k._active_outdoor_map()
	var wp := k.world_props
	var pitch_rad := deg_to_rad(28.5)
	var cam_rd := Vector3(0.0, -sin(pitch_rad), -cos(pitch_rad)).normalized()

	# =========================================================================
	# [P1-1] NE Hill Pavilion L2 elevation for ALL furniture, seat anchors & -28.5 deg ray-click resolution
	# =========================================================================
	if k.is_in_harbor_cafe():
		k.exit_interior()
	k.harbor_peers.clear_all_peers()
	k.teleport_player_to_cell(Vector2i(70, 34))
	var pav_acre := IsleTileMapScript.cell_to_acre(70, 31)
	wp.set_camera_view_acre(pav_acre, 1, true)
	await process_frame

	for pcz in range(28, 34):
		for pcx in range(68, 73):
			_assert(hm.get_height(pcx, pcz) == 2, "[P1-1] live harbor_map height(%d,%d) == 2" % [pcx, pcz], hm.get_height(pcx, pcz))

	var pav_furn_ids: Array[String] = [
		"hb_ne_tea_bench",
		"hb_ne_tea_bench_e",
		"hb_ne_stone_table",
		"hb_ne_stool_w",
		"hb_ne_stool_e",
	]
	for pfid in pav_furn_ids:
		var pnode: Node3D = wp._prop_nodes.get(pfid, null) as Node3D
		_assert(pnode != null and is_instance_valid(pnode), "[P1-1] spawned NE pavilion furniture node: %s" % pfid)
		if pnode != null and is_instance_valid(pnode):
			_assert(absf(pnode.global_position.y - IsleTileMapScript.LAYER_HEIGHT_M) < 0.05, "[P1-1] %s sits at L2 elevation y~=1.32m" % pfid, pnode.global_position.y)

	var pav_seat_specs: Array[Array] = [
		["hb_ne_tea_bench", Vector3(-0.6, 0.0, 0.0)],
		["hb_ne_tea_bench", Vector3(0.6, 0.0, 0.0)],
		["hb_ne_tea_bench_e", Vector3(-0.6, 0.0, 0.0)],
		["hb_ne_tea_bench_e", Vector3(0.6, 0.0, 0.0)],
		["hb_ne_stool_w", Vector3.ZERO],
		["hb_ne_stool_e", Vector3.ZERO],
	]
	for ps in pav_seat_specs:
		var spid := String(ps[0])
		var hoff: Vector3 = ps[1] as Vector3
		var pl := hm.placements.get(spid, {}) as Dictionary
		var pnode_s: Node3D = wp._prop_nodes.get(spid, null) as Node3D
		var base_c: Vector3 = pnode_s.global_position if (pnode_s != null and is_instance_valid(pnode_s)) else hm.cell_center_world(int(pl.get("cx", 70)), int(pl.get("cz", 31)))
		var seat_d := SeatingScript.outdoor(k.db, cat, hm, pl, base_c + hoff)
		var anc: Vector3 = seat_d.get("anchor_pos", Vector3.ZERO) as Vector3
		_assert(anc.y > 1.7, "[P1-1] Seating.outdoor(%s) anchor_pos.y > 1.7m" % spid, anc)
		var aim_p := anc + Vector3(0.0, 0.20, 0.0)
		var ro := aim_p - cam_rd * 26.0
		var hit_cell := IsleTileMapScript.world_to_cell(aim_p.x, aim_p.z)
		var acts := k.resolve_world_actions({
			"ok": true,
			"pos": hm.cell_center_world(hit_cell.x, hit_cell.y),
			"cell": hit_cell,
			"ray_origin": ro,
			"ray_dir": cam_rd,
		}, false)
		var got_sit := false
		for a in acts:
			if String(a.get("kind", "")) == "outdoor_sit" and String(a.get("pid", "")) == spid:
				got_sit = true
				break
		_assert(got_sit, "[P1-1] -28.5 deg camera ray resolves outdoor_sit for %s" % spid, acts)

	# =========================================================================
	# [P3-1] PavilionBackdropSolid 3D collider aligned 1:1 with 5x3 (cz=28..30) nav block
	# =========================================================================
	var pav_node: Node3D = wp._prop_nodes.get("harbor_hill_pavilion", null) as Node3D
	var backdrop_body: StaticBody3D = pav_node.find_child("PavilionBackdropSolid", true, false) as StaticBody3D if pav_node != null else null
	_assert(backdrop_body != null and is_instance_valid(backdrop_body), "[P3-1] PavilionBackdropSolid exists")
	if backdrop_body != null:
		var cs: CollisionShape3D = backdrop_body.find_child("*", true, false) as CollisionShape3D
		var bshape: BoxShape3D = cs.shape as BoxShape3D if cs != null else null
		_assert(bshape != null, "[P3-1] PavilionBackdropSolid has BoxShape3D")
		if bshape != null:
			var cz_center := backdrop_body.position.z + cs.position.z
			var z_min := cz_center - bshape.size.z * 0.5
			var z_max := cz_center + bshape.size.z * 0.5
			_assert(bshape.size.x >= 9.8 and bshape.size.x <= 10.2, "[P3-1] PavilionBackdropSolid X width covers cx=68..72 (10.0m)", bshape.size.x)
			_assert(z_min >= -7.01 and z_min <= -6.85 and z_max >= -1.15 and z_max <= -0.99, "[P3-1] PavilionBackdropSolid Z span covers cz=28..30 [-7..-1] 1:1 without encroaching cz=27 or cz=31", [z_min, z_max])

	# =========================================================================
	# [P2-1] Immediate actor_aabb_max occlusion uniform update & seated pose sync on hydration & block toggle
	# =========================================================================
	k.teleport_player_to_cell(Vector2i(56, 60))
	var plaza_acre := IsleTileMapScript.cell_to_acre(56, 60)
	wp.set_camera_view_acre(plaza_acre, 1, true)
	var p2_fp := "d1d2d3d4e5e6f7f8"
	k.harbor_peers.add_or_update_peer({
		"fp_id": p2_fp,
		"name": "高帽旅人",
		"home": "云台岛",
		"zone": "outdoors",
		"cx": 52.5,
		"cz": 57.0,
		"seat_uid": "hb:hb_plaza_bench_w:0",
	})
	k.harbor_peers.update_visibility_sleep()
	var p2_act: ValleyResidentActor = (k.harbor_peers._peers[p2_fp] as Dictionary)["actor"] as ValleyResidentActor
	_assert(p2_act != null and p2_act.voxel_rig != null and bool(p2_act.voxel_rig.get("_occlusion_enabled")), "[P2-1] seated awake outdoor peer has occlusion enabled")
	_assert(p2_act.is_seated_or_seating(), "[P2-1] peer is seated before hydration")
	p2_act._sync_voxel_rig(0.0, true)
	var occ_max_before: Vector3 = p2_act.voxel_rig.solid_occ.get_shader_parameter("actor_aabb_max") as Vector3
	var leg_rot_before: float = absf((p2_act.voxel_rig.joints["右腿"] as Node3D).rotation_degrees.x)
	_assert(leg_rot_before > 45.0, "[P2-1] seated peer right leg flexed (>45 deg) before hydration", leg_rot_before)

	# Hydrate with a tall hat (hat=7, ratio=5) and verify IMMEDIATE solid_occ actor_aabb_max & seated pose update (0 extra frames!)
	var tall_rec := VoxelBridgeScript.default_maimai_recipe()
	var tall_book := VoxelBridgeScript.book_from_recipe(tall_rec)
	tall_book.settings["hat"] = 7
	tall_book.settings["ratio"] = 5
	var tall_dict: Dictionary = tall_book.to_voxel_dict(false)
	var tall_hash := "1234567890abcdef1234567890abcdef1234567890abcdef1234567890abcdef"
	k.harbor_net._blob_cache[tall_hash] = tall_dict.duplicate(true)
	k.harbor_peers.apply_peer_state({"fp_id": p2_fp, "appearance_hash": tall_hash})
	k.harbor_peers.on_blob_ready(tall_hash, tall_dict)
	var hyd_n := k.harbor_peers.step_hydration_budget(k.player_actor.current_anchor_pos)
	_assert(hyd_n == 1, "[P2-1] step_hydration_budget hydrated tall-hat peer immediately", hyd_n)
	var occ_max_after: Vector3 = p2_act.voxel_rig.solid_occ.get_shader_parameter("actor_aabb_max") as Vector3
	var leg_rot_after: float = absf((p2_act.voxel_rig.joints["右腿"] as Node3D).rotation_degrees.x)
	_assert(occ_max_after.y > occ_max_before.y + 0.15, "[P2-1] solid_occ actor_aabb_max.y increased immediately on tall-hat hydration", [occ_max_before, occ_max_after])
	_assert(p2_act.is_seated_or_seating() and leg_rot_after > 45.0, "[P2-1] seated bone pose re-applied immediately after apply_book() hydration", leg_rot_after)

	# Block toggle reverts to plain default book -> immediately updates solid_occ actor_aabb_max AND preserves seated pose!
	k.harbor_peers.apply_block_state(p2_fp, true)
	var occ_max_blocked: Vector3 = p2_act.voxel_rig.solid_occ.get_shader_parameter("actor_aabb_max") as Vector3
	var leg_rot_blocked: float = absf((p2_act.voxel_rig.joints["右腿"] as Node3D).rotation_degrees.x)
	_assert(occ_max_blocked.y < occ_max_after.y - 0.15, "[P2-1] solid_occ actor_aabb_max.y reverted immediately on block toggle", [occ_max_after, occ_max_blocked])
	_assert(p2_act.is_seated_or_seating() and leg_rot_blocked > 45.0, "[P2-1] seated bone pose preserved immediately after block-revert apply_book()", leg_rot_blocked)
	k.harbor_peers.remove_peer(p2_fp)

	# =========================================================================
	# [P1-2] 28/28 Harbor Cafe seats + barista_beidou / cf_counter pass -28.5 deg 1320x828 shop_framing ray-click resolution
	# =========================================================================
	k.harbor_peers.clear_all_peers()
	var ent_cf := k.enter_cafe_shop()
	_assert(bool(ent_cf.get("ok", false)) and k.is_in_harbor_cafe(), "[P1-2] entered Harbor cafe for 28/28 ray-click audit", ent_cf)
	await process_frame
	_assert(k.camera_rig != null and bool(k.camera_rig.shop_framing), "[P1-2] Harbor cafe uses single-screen shop_framing")

	# Real 1320x828 shop_framing (pixel_scale_step=2 -> 41.25m x 25.875m ortho span) at -28.5 deg pitch, yaw=0
	var half_w_1320 := (1320.0 / (2.0 * 16.0)) * 0.5
	var half_h_828 := (828.0 / (2.0 * 16.0)) * 0.5
	var cam_focus := Vector3(0.0, 1.52, 0.15)
	var cam_up_proj := Vector3(0.0, cos(pitch_rad), -sin(pitch_rad)).normalized()

	var total_seats := 0
	var passed_seats := 0
	var failed_seats: Array[String] = []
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
			total_seats += 1
			var ap: Vector3 = sd["anchor_pos"] as Vector3
			var aim := ap + Vector3(0.0, 0.45, 0.0)
			# Verify inside real 1320x828 shop_framing ortho viewport
			var rel_v := aim - cam_focus
			var in_vp := absf(rel_v.x) <= half_w_1320 and absf(rel_v.dot(cam_up_proj)) <= half_h_828
			var ro_s := aim - cam_rd * 32.0
			var t_floor := -ro_s.y / cam_rd.y
			var wp_floor := ro_s + cam_rd * t_floor
			var s_acts := k.resolve_world_actions({
				"ok": true,
				"indoor": true,
				"pos": wp_floor,
				"ray_origin": ro_s,
				"ray_dir": cam_rd,
			}, false)
			var ok_seat := false
			for sa in s_acts:
				if String(sa.get("kind", "")) == "indoor_furniture" and String(sa.get("sub", "")) == "sit" and String(sa.get("uid", "")) == uid:
					ok_seat = true
					break
			if in_vp and ok_seat:
				passed_seats += 1
			else:
				failed_seats.append("%s:%d(vp=%s,acts=%s)" % [uid, actual_sl, str(in_vp), str(s_acts)])
	_assert(total_seats == 28, "[P1-2] enumerated all 28 Harbor cafe seat slots", total_seats)
	_assert(passed_seats == 28, "[P1-2] 28/28 Harbor cafe seats resolve sit action under -28.5 deg 1320x828 camera ray", "%d/28 failed=%s" % [passed_seats, str(failed_seats)])

	# Also verify barista_beidou & cf_counter resolve cafe_barista_order under the same -28.5 deg camera ray!
	var b_act: ValleyResidentActor = k.interior_stage._indoor_npc_actors.get("barista_beidou", null) as ValleyResidentActor
	_assert(b_act != null and is_instance_valid(b_act), "[P1-2] barista_beidou actor exists")
	if b_act != null:
		var b_aim := b_act.current_anchor_pos + Vector3(0.0, 1.15, 0.0)
		var b_ro := b_aim - cam_rd * 32.0
		var b_wp := b_ro + cam_rd * (-b_ro.y / cam_rd.y)
		var b_acts := k.resolve_world_actions({"ok": true, "indoor": true, "pos": b_wp, "ray_origin": b_ro, "ray_dir": cam_rd}, false)
		var b_ok := not b_acts.is_empty() and String(b_acts[0].get("kind", "")) == "cafe_barista_order"
		_assert(b_ok, "[P1-2] -28.5 deg camera ray on barista_beidou resolves cafe_barista_order", b_acts)
	var cnt_ent := k.interior_stage.get_furniture_entry("cf_counter")
	var cnt_pos: Vector3 = cnt_ent.get("world_pos", Vector3.ZERO) as Vector3
	var c_aim := cnt_pos + Vector3(0.0, 0.90, 0.0)
	var c_ro := c_aim - cam_rd * 32.0
	var c_wp := c_ro + cam_rd * (-c_ro.y / cam_rd.y)
	var c_acts := k.resolve_world_actions({"ok": true, "indoor": true, "pos": c_wp, "ray_origin": c_ro, "ray_dir": cam_rd}, false)
	var c_ok := not c_acts.is_empty() and String(c_acts[0].get("kind", "")) == "cafe_barista_order"
	_assert(c_ok, "[P1-2] -28.5 deg camera ray on cf_counter resolves cafe_barista_order", c_acts)
	k.exit_interior()
