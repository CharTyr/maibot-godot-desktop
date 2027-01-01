extends SceneTree
## Regression suite: verifies ALL island creature systems avoid clipping through
## dock boats / seaplanes / gangplanks / piers / jetties, outdoor furniture,
## buildings, and 1m voxel walls across Island, Lake, and Harbor maps.

const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleIslandGenScript = preload("res://scripts/isle/world/isle_island_gen.gd")
const IsleHarborGenScript = preload("res://scripts/isle/world/isle_harbor_gen.gd")
const IsleSeaFieldScript = preload("res://scripts/isle/world/isle_sea_field.gd")
const IsleVoxelBlocksScript = preload("res://scripts/isle/world/isle_voxel_blocks.gd")
const IsleFishingScript = preload("res://scripts/isle/activities/isle_fishing.gd")
const IsleBugsScript = preload("res://scripts/isle/activities/isle_bugs.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const FlockScript = preload("res://scripts/isle/pasture/flock.gd")
const HerdScript = preload("res://scripts/isle/pasture/herd.gd")
const RanchScript = preload("res://scripts/isle/pasture/ranch.gd")
const PelicanScript = preload("res://scripts/isle/pasture/pelican_encounter.gd")
const ValleyFaunaScript = preload("res://scripts/valley_fauna.gd")

var _pass: int = 0
var _fail: int = 0


func _assert(cond: bool, msg: String) -> void:
	if cond:
		_pass += 1
	else:
		_fail += 1
		printerr("  [FAIL] %s" % msg)


func _init() -> void:
	call_deferred("_run")


class MockActor:
	var current_anchor_pos: Vector3 = Vector3(-300.0, 0.0, -300.0)
	func is_seated_or_seating() -> bool:
		return false


class MockKernel:
	var tile_map: IsleTileMapScript
	var player_actor := MockActor.new()
	var camera_rig := {"locked_target_pos": Vector3.ZERO}
	var session := {"world_seed": 20260707}
	var clock: Variant = null
	func get_live_weather_sample() -> Dictionary:
		return {}


class MockClock:
	func get_current_day_key() -> int:
		return 10


func _run() -> void:
	print("=== MaiValley Creature Obstacle Avoidance Verification ===")
	var db := IsleContentDBScript.new()
	db.load_all()

	# ------------------------------------------------------------------
	# 1. Lake District: Ferry Boat, Gangplank, Jetty, Furniture & Voxels
	# ------------------------------------------------------------------
	var lake_tm := IsleTileMapScript.new()
	IsleIslandGenScript.generate_island(lake_tm, 20260707, 0, "north", "松岚湖", true)
	var at_l := lake_tm.get_airport_tile()
	var wp_l := lake_tm.airport_base_world()
	var ferry_world := Vector3(wp_l.x + 4.95, IsleTileMapScript.WATER_SURFACE_Y, wp_l.z + 4.65)
	var gangplank_world := Vector3(wp_l.x + 2.94, IsleTileMapScript.WATER_SURFACE_Y, wp_l.z + 4.55)
	var ferry_cell := IsleTileMapScript.world_to_cell(ferry_world.x, ferry_world.z)
	var gangplank_cell := IsleTileMapScript.world_to_cell(gangplank_world.x, gangplank_world.z)

	_assert(lake_tm.is_water_obstacle_world(ferry_world.x, ferry_world.z, 0.25), "Lake Ferry Boat world center is a water obstacle")
	_assert(lake_tm.is_water_obstacle_cell(ferry_cell.x, ferry_cell.y), "Lake Ferry Boat cell is a water obstacle")
	_assert(lake_tm.is_water_obstacle_world(gangplank_world.x, gangplank_world.z, 0.25), "Lake dock gangplank is a water obstacle")
	_assert(lake_tm.is_water_obstacle_cell(gangplank_cell.x, gangplank_cell.y), "Lake dock gangplank cell is a water obstacle")

	# Fish cannot spawn or swim inside the Lake Ferry Boat or gangplank, while open water west/east remains fishable
	_assert(IsleFishingScript.detect_water_habitat(lake_tm, ferry_cell).is_empty(), "Fish habitat empty inside Lake Ferry Boat")
	_assert(IsleFishingScript.detect_water_habitat(lake_tm, gangplank_cell).is_empty(), "Fish habitat empty under Lake gangplank")
	var open_west_l := Vector2i(at_l.x - 3, at_l.y + 2)
	var open_east_l := Vector2i(at_l.x + 5, at_l.y + 2)
	if lake_tm.get_ground(open_west_l.x, open_west_l.y) == IsleTileMapScript.Ground.SEA:
		_assert(not IsleFishingScript.detect_water_habitat(lake_tm, open_west_l).is_empty(), "Open lake water west of pier stays fishable")
	if lake_tm.get_ground(open_east_l.x, open_east_l.y) == IsleTileMapScript.Ground.SEA:
		_assert(not IsleFishingScript.detect_water_habitat(lake_tm, open_east_l).is_empty(), "Open lake water east of ferry stays fishable")

	# Direct fish swim segment cutting across the ferry boat is blocked; BFS routes around it cleanly
	var boat_north := Vector3(ferry_world.x, IsleTileMapScript.WATER_SURFACE_Y, wp_l.z + 0.5)
	var boat_south := Vector3(ferry_world.x, IsleTileMapScript.WATER_SURFACE_Y, wp_l.z + 10.5)
	_assert(not IsleFishingScript._water_path_clear(lake_tm, boat_north, boat_south), "Direct fish path through Lake Ferry Boat is blocked")
	var fish_eng := IsleFishingScript.new()
	for i in range(15):
		fish_eng.active_shadows.clear()
		fish_eng.refresh_nearby_shadows(Vector2i(at_l.x + 2, at_l.y + 1), lake_tm, db, "north", 7, 12, false, 1000 + i)
		for sh_v in fish_eng.active_shadows.values():
			var sh := sh_v as Dictionary
			var sp: Vector3 = sh["world_pos"] as Vector3
			_assert(not lake_tm.is_water_obstacle_world(sp.x, sp.z, 0.20), "Spawned lake fish shadow avoids dock boat/pier/jetty")

	# Lake Jetty blocks jetty deck itself while keeping adjacent 2m water fishable
	var lj_v: Variant = lake_tm.landmarks.get("lake_jetty_tile", null)
	if lj_v is Array and (lj_v as Array).size() >= 2:
		var jx := int((lj_v as Array)[0])
		var jz := int((lj_v as Array)[1])
		_assert(lake_tm.is_water_obstacle_cell(jx, jz + 1), "Lake jetty deck water cell is blocked")
		if lake_tm.get_ground(jx + 1, jz + 1) == IsleTileMapScript.Ground.SEA:
			_assert(not lake_tm.is_water_obstacle_cell(jx + 1, jz + 1), "Water 1 tile beside lake jetty stays open for fishing")

	# ------------------------------------------------------------------
	# 2. Island Seaplane, Fishing Pier & Sea Field (Diving + Otter)
	# ------------------------------------------------------------------
	var isle_tm := IsleTileMapScript.new()
	IsleIslandGenScript.generate_island(isle_tm, 20260708, 0, "north", "测试岛", false)
	var wp_i := isle_tm.airport_base_world()
	var plane_world := Vector3(wp_i.x - 0.85, IsleTileMapScript.WATER_SURFACE_Y, wp_i.z + 8.95)
	var plane_cell := IsleTileMapScript.world_to_cell(plane_world.x, plane_world.z)
	_assert(isle_tm.is_water_obstacle_world(plane_world.x, plane_world.z, 0.25), "Island Seaplane world center is a water obstacle")
	_assert(isle_tm.is_water_obstacle_cell(plane_cell.x, plane_cell.y), "Island Seaplane cell is a water obstacle")
	_assert(IsleFishingScript.detect_water_habitat(isle_tm, plane_cell).is_empty(), "Fish habitat empty inside Seaplane")

	var sea_field := IsleSeaFieldScript.new()
	sea_field.rebuild(isle_tm)
	_assert(not sea_field.is_swimmable(plane_cell.x, plane_cell.y), "SeaField excludes Seaplane cell")
	var buoy_i := IsleTileMapScript.world_to_cell(wp_i.x + 16.6, wp_i.z + 8.85)
	if isle_tm.get_ground(buoy_i.x, buoy_i.y) == IsleTileMapScript.Ground.SEA:
		_assert(not sea_field.is_swimmable(buoy_i.x, buoy_i.y), "SeaField excludes offshore channel buoy")

	# Fishing pier keeps adjacent N/S sea tiles open with habitat == "pier"
	var pt_v: Variant = isle_tm.landmarks.get("pier_tile", null)
	if pt_v is Array and (pt_v as Array).size() >= 2:
		var px := int((pt_v as Array)[0])
		var pz := int((pt_v as Array)[1])
		var pier_adj := Vector2i(px, pz + 1)
		if isle_tm.get_ground(pier_adj.x, pier_adj.y) == IsleTileMapScript.Ground.SEA:
			_assert(IsleFishingScript.detect_water_habitat(isle_tm, pier_adj) == "pier", "Water beside fishing pier stays pier-fishable")

	# ------------------------------------------------------------------
	# 3. Public Harbor: Twin Berths (West Seaplane + East Ferry)
	# ------------------------------------------------------------------
	var hb_res: Dictionary = IsleHarborGenScript.generate_harbor_map(db)
	var hb_tm: IsleTileMapScript = hb_res["tile_map"] as IsleTileMapScript
	var wp_h := hb_tm.airport_base_world()
	var hb_plane := Vector3(wp_h.x - 7.45, IsleTileMapScript.WATER_SURFACE_Y, wp_h.z + 9.15)
	var hb_ferry := Vector3(wp_h.x + 7.65, IsleTileMapScript.WATER_SURFACE_Y, wp_h.z + 8.95)
	_assert(hb_tm.is_water_obstacle_world(hb_plane.x, hb_plane.z, 0.25), "Harbor West Seaplane is a water obstacle")
	_assert(hb_tm.is_water_obstacle_world(hb_ferry.x, hb_ferry.z, 0.25), "Harbor East Ferry is a water obstacle")
	_assert(IsleFishingScript.detect_water_habitat(hb_tm, IsleTileMapScript.world_to_cell(hb_plane.x, hb_plane.z)).is_empty(), "Harbor West Seaplane excluded from fishing")
	_assert(IsleFishingScript.detect_water_habitat(hb_tm, IsleTileMapScript.world_to_cell(hb_ferry.x, hb_ferry.z)).is_empty(), "Harbor East Ferry excluded from fishing")
	# Regression for P0: Harbor pier_tile=[56,79] must NOT create a ghost E-W pier box over open bay water!
	var hb_pt_v: Variant = hb_tm.landmarks.get("pier_tile", null)
	if hb_pt_v is Array and (hb_pt_v as Array).size() >= 2:
		var hpx := int((hb_pt_v as Array)[0])
		var hpz := int((hb_pt_v as Array)[1])
		# (hpx, hpz + 1) is open bay water immediately south of the central pier head (z=+8.0m, between both moored craft!)
		var hb_south_c := Vector2i(hpx, hpz + 1)
		_assert(hb_tm.get_ground(hb_south_c.x, hb_south_c.y) == IsleTileMapScript.Ground.SEA, "Harbor south pier-head cell is SEA")
		_assert(not hb_tm.is_water_obstacle_cell(hb_south_c.x, hb_south_c.y), "Harbor south pier-head water has no ghost obstacle")
		_assert(not IsleFishingScript.detect_water_habitat(hb_tm, hb_south_c).is_empty(), "Harbor south pier-head water stays fishable")
		# (hpx + 6, hpz) is open bay water just east of the East Berth finger (x=+12.0m, z=+6.0m)
		var hb_east_c := Vector2i(hpx + 6, hpz)
		_assert(not hb_tm.is_water_obstacle_cell(hb_east_c.x, hb_east_c.y), "Harbor open bay water east of berth finger has no ghost E-W pier obstacle")
		_assert(not IsleFishingScript.detect_water_habitat(hb_tm, hb_east_c).is_empty(), "Harbor open bay water east of berth finger stays fishable")
	# Regression for P1: cast_rod_for with exact_bobber_world inside boat must NOT place bobber inside boat!
	var mock_pk := preload("res://scripts/isle/player/isle_pockets.gd").new()
	mock_pk.add_item("tool_fishing_rod", 1)
	mock_pk.equipped_slot = 0
	var cast_r: Dictionary = fish_eng.cast_rod_for(
		"clover", Vector2i(at_l.x + 1, at_l.y + 2), Vector2i.LEFT, lake_tm, mock_pk, db,
		"north", 7, 12, false, 1234, Vector2i(-1, -1), ferry_world
	)
	if bool(cast_r.get("ok", false)):
		var bp_arr: Array = cast_r.get("bobber_pos", [0.0, 0.0, 0.0]) as Array
		_assert(not lake_tm.is_water_obstacle_world(float(bp_arr[0]), float(bp_arr[2]), 0.20), "cast_rod_for fallback never places bobber inside Lake Ferry Boat")
	fish_eng.cancel_cast_for("clover")

	# ------------------------------------------------------------------
	# 4. Outdoor Furniture, Voxel Walls & Bugs (Spawn + Tarantula + Airborne)
	# ------------------------------------------------------------------
	var open_c := Vector2i(-1, -1)
	for cz in range(28, 72):
		for cx in range(24, 88):
			var ok_patch := true
			for dz in range(-2, 3):
				for dx in range(-2, 3):
					if lake_tm.get_ground(cx + dx, cz + dz) != IsleTileMapScript.Ground.GRASS \
						or not lake_tm.get_walkable_land(cx + dx, cz + dz) \
						or not lake_tm.get_any_placement_at(cx + dx, cz + dz).is_empty() \
						or lake_tm.get_height(cx + dx, cz + dz) != lake_tm.get_height(cx, cz):
						ok_patch = false
						break
				if not ok_patch:
					break
			if ok_patch:
				open_c = Vector2i(cx, cz)
				break
		if open_c.x >= 0:
			break
	_assert(open_c.x >= 0, "Found 5x5 open grass patch for furniture/voxel obstacle tests")

	# Place a 2x1 blocking outdoor bench/table right at open_c
	var furn_pid := "pf_test_bench_obs"
	lake_tm.add_placement({
		"id": furn_pid, "kind": "furniture", "item_id": "furn_garden_bench",
		"cx": open_c.x, "cz": open_c.y, "w": 2, "h": 1, "rot": 0, "blocking": true, "meta": {},
	})
	var furn_ctr := (lake_tm.cell_center_world(open_c.x, open_c.y) + lake_tm.cell_center_world(open_c.x + 1, open_c.y)) * 0.5
	_assert(lake_tm.is_creature_obstacle_world(furn_ctr + Vector3(0.0, 0.5, 0.0), 0.25), "Placed outdoor furniture registers as creature obstacle")

	# Place a 1m voxel wall (vy=0..2) at open_c + (-2, 0)
	var vox_cell := Vector2i(open_c.x - 2, open_c.y)
	for vy in range(3):
		IsleVoxelBlocksScript.set_block(lake_tm, vox_cell.x * 2, vy, vox_cell.y * 2, IsleVoxelBlocksScript.pack_block(1, 0, 0))
	lake_tm.sync_voxel_cell(vox_cell.x, vox_cell.y)
	var vox_base_y := lake_tm.tier_y(lake_tm.get_height(vox_cell.x, vox_cell.y))
	var vox_w := Vector3(IsleTileMapScript.ORIGIN_X + float(vox_cell.x * 2) + 0.5, vox_base_y + 1.2, IsleTileMapScript.ORIGIN_Z + float(vox_cell.y * 2) + 0.5)
	_assert(lake_tm.is_creature_obstacle_world(vox_w, 0.25), "1m voxel wall registers as creature obstacle")

	# Regression for P1: Voxel canopy (vy=3 over walkable vy=0 deck) keeps air gap at vy=1.5 open, AND bolted 2m door blocks upper half!
	var canopy_cell := Vector2i(open_c.x + 2, open_c.y + 1)
	var can_by := lake_tm.tier_y(lake_tm.get_height(canopy_cell.x, canopy_cell.y))
	# Build a full 2x2 walkable deck at vy=0 plus an overhead canopy at vy=3 on subcell (0,0)
	for csz in range(2):
		for csx in range(2):
			IsleVoxelBlocksScript.set_block(lake_tm, canopy_cell.x * 2 + csx, 0, canopy_cell.y * 2 + csz, IsleVoxelBlocksScript.pack_block(1, 1, 0))
	IsleVoxelBlocksScript.set_block(lake_tm, canopy_cell.x * 2, 3, canopy_cell.y * 2, IsleVoxelBlocksScript.pack_block(1, 0, 0))
	lake_tm.sync_voxel_cell(canopy_cell.x, canopy_cell.y)
	var deck_walk_p := Vector3(IsleTileMapScript.ORIGIN_X + float(canopy_cell.x * 2) + 0.5, can_by + 0.55, IsleTileMapScript.ORIGIN_Z + float(canopy_cell.y * 2) + 0.5)
	var under_canopy_p := Vector3(deck_walk_p.x, can_by + 1.60, deck_walk_p.z)
	var in_canopy_p := Vector3(deck_walk_p.x, can_by + 3.50, deck_walk_p.z)
	_assert(not lake_tm.is_creature_obstacle_world(deck_walk_p, 0.20), "Walkable voxel deck surface does not reject ground creatures standing on it")
	_assert(not lake_tm.is_creature_obstacle_world(under_canopy_p, 0.20), "Air gap beneath vy=3 voxel canopy remains open")
	_assert(lake_tm.is_creature_obstacle_world(in_canopy_p, 0.20), "Overhead vy=3 voxel canopy itself blocks flying creatures")

	# Bolted 2m SHAPE_DOOR (sh=6) blocks both lower (0.5m) & upper (1.5m) layers
	var door_cell := Vector2i(open_c.x - 2, open_c.y + 2)
	var door_by := lake_tm.tier_y(lake_tm.get_height(door_cell.x, door_cell.y))
	IsleVoxelBlocksScript.set_block(lake_tm, door_cell.x * 2, 0, door_cell.y * 2, IsleVoxelBlocksScript.pack_block(1, 6, 0))
	IsleVoxelBlocksScript.set_block_meta(lake_tm, Vector3i(door_cell.x * 2, 0, door_cell.y * 2), {"bolted": true})
	lake_tm.sync_voxel_cell(door_cell.x, door_cell.y)
	var door_hi_p := Vector3(IsleTileMapScript.ORIGIN_X + float(door_cell.x * 2) + 0.5, door_by + 1.50, IsleTileMapScript.ORIGIN_Z + float(door_cell.y * 2) + 0.5)
	_assert(lake_tm.is_creature_obstacle_world(door_hi_p, 0.20), "Bolted 2m voxel door blocks upper 1..2m layer")

	# Regression for P1: Gazebo south open porch stays walkable while north wall & overhead roof block
	var gaz_cell := Vector2i(open_c.x - 1, open_c.y - 2)
	lake_tm.add_placement({"id": "pf_test_gazebo", "kind": "furniture", "item_id": "furn_south_wood_gazebo", "cx": gaz_cell.x, "cz": gaz_cell.y, "w": 2, "h": 2, "rot": 0, "blocking": false, "meta": {}})
	var gaz_north_p := lake_tm.cell_center_world(gaz_cell.x, gaz_cell.y) + Vector3(0.0, 0.5, 0.0)
	var gaz_south_p := lake_tm.cell_center_world(gaz_cell.x, gaz_cell.y + 1) + Vector3(0.0, 0.5, 0.0)
	var gaz_roof_p := lake_tm.cell_center_world(gaz_cell.x, gaz_cell.y + 1) + Vector3(0.0, 2.8, 0.0)
	_assert(lake_tm.is_creature_obstacle_world(gaz_north_p, 0.20), "Gazebo solid north row blocks ground creatures")
	_assert(not lake_tm.is_creature_obstacle_world(gaz_south_p, 0.20), "Gazebo walkable south porch stays open at ground level")
	_assert(lake_tm.is_creature_obstacle_world(gaz_roof_p, 0.20), "Gazebo overhead roof blocks airborne creatures")

	# Regression for P1: Stump/rock bugs must NOT freeze on their own blocking host cell!
	var rock_cell := Vector2i(open_c.x + 2, open_c.y - 1)
	lake_tm.add_placement({"id": "pf_test_rock_bug", "kind": "rock", "item_id": "rock_natural", "cx": rock_cell.x, "cz": rock_cell.y, "w": 1, "h": 1, "rot": 0, "blocking": true, "meta": {}})
	var rock_bug_eng := IsleBugsScript.new()
	var snail_rec := rock_bug_eng.spawn_bug_at("bug_snail", rock_cell, lake_tm, db, 0.2)
	var snail_start: Vector3 = snail_rec["world_pos"] as Vector3
	var snail_moved := false
	for _sr in range(80):
		rock_bug_eng.tick_bugs(float(_sr) * 0.15, 0.15, Vector3.INF, false, false, false, false, lake_tm)
		var swp: Vector3 = (rock_bug_eng.active_bugs[snail_rec["uid"]] as Dictionary)["world_pos"] as Vector3
		if swp.distance_to(snail_start) > 0.03:
			snail_moved = true
			break
	_assert(snail_moved, "Rock/stump snail crawls normally on its host cell without freezing")

	# Bug engine: spawn around furniture & dock -> zero spawns inside furniture or boat
	var bug_eng := IsleBugsScript.new()
	for s_i in range(25):
		bug_eng.active_bugs.clear()
		bug_eng.refresh_nearby_bugs(open_c, lake_tm, db, "north", 7, 21, false, 2000 + s_i)
		for bv in bug_eng.active_bugs.values():
			var bd := bv as Dictionary
			var bc: Vector2i = bd["cell"] as Vector2i
			var bhab := String(bd.get("habitat", ""))
			if bhab in ["ground", "flying"]:
				_assert(bc != open_c and bc != Vector2i(open_c.x + 1, open_c.y), "Ground/flying bug never spawns inside outdoor furniture")
			elif bhab == "water_surface":
				_assert(not lake_tm.is_water_obstacle_cell(bc.x, bc.y), "Water-surface bug never spawns inside boat/pier")

	# Chasing tarantula must NOT walk straight through the outdoor furniture
	bug_eng.active_bugs.clear()
	var tar_start_c := Vector2i(open_c.x, open_c.y + 2)
	var tar_rec := bug_eng.spawn_bug_at("bug_tarantula", tar_start_c, lake_tm, db, 0.0)
	tar_rec["ai_state"] = "chasing"
	var player_north_of_furn := lake_tm.cell_center_world(open_c.x, open_c.y - 2)
	var tar_clipped := false
	for _step in range(80):
		bug_eng.tick_bugs(float(_step) * 0.05, 0.05, player_north_of_furn, false, false, false, false, lake_tm)
		if not bug_eng.active_bugs.has(tar_rec["uid"]):
			break
		var twp: Vector3 = (bug_eng.active_bugs[tar_rec["uid"]] as Dictionary)["world_pos"] as Vector3
		if lake_tm.is_creature_obstacle_world(twp, 0.10):
			tar_clipped = true
			break
	_assert(not tar_clipped, "Chasing tarantula never clips through outdoor furniture")

	# Butterfly & firefly flying right beside the ferry boat & furniture stay clear of obstacles
	bug_eng.active_bugs.clear()
	var bf_rec := bug_eng.spawn_bug_at("bug_common_butterfly", Vector2i(open_c.x, open_c.y + 1), lake_tm, db, 0.0)
	var bf_clipped := false
	for _step in range(120):
		bug_eng.tick_bugs(float(_step) * 0.10, 0.10, Vector3.INF, false, false, false, false, lake_tm)
		var bwp: Vector3 = (bug_eng.active_bugs[bf_rec["uid"]] as Dictionary)["world_pos"] as Vector3
		if lake_tm.is_creature_obstacle_world(bwp, 0.10):
			bf_clipped = true
			break
	_assert(not bf_clipped, "Butterfly flying near outdoor furniture resolves clear of furniture")

	# ------------------------------------------------------------------
	# 5. Wild Birds (Flock) & Pelican Encounter Avoidance
	# ------------------------------------------------------------------
	var flock := FlockScript.new()
	var mk := MockKernel.new()
	mk.tile_map = lake_tm
	mk.clock = MockClock.new()
	flock.k = mk
	var r_data := RanchScript.new().data
	var dock_sites: Array = flock.choose_sites(ferry_world, lake_tm, r_data)
	var bad_dock_site := false
	for site_v in dock_sites:
		var site := site_v as Array
		var sp: Vector3 = site[1] as Vector3
		var feat := String(site[5])
		if feat in ["water", "shore"] and lake_tm.is_water_obstacle_world(sp.x, sp.z, 0.45):
			bad_dock_site = true
		if feat == "ground" and lake_tm.is_creature_obstacle_world(sp, 0.35):
			bad_dock_site = true
	_assert(not bad_dock_site, "Flock choose_sites near Lake Ferry Dock excludes boat, gangplank, pier & furniture")

	var furn_sites: Array = flock.choose_sites(furn_ctr, lake_tm, r_data)
	var bad_furn_site := false
	for fs_v in furn_sites:
		var fs := fs_v as Array
		if String(fs[5]) == "ground" and lake_tm.is_creature_obstacle_world(fs[1] as Vector3, 0.35):
			bad_furn_site = true
	_assert(not bad_furn_site, "Flock choose_sites excludes outdoor furniture & voxel walls")

	# Pelican encounter blocked when path crosses ferry boat or pier
	var pier_hero := lake_tm.cell_center_world(at_l.x + 1, at_l.y + 2)
	var east_water_pel := Vector3(wp_l.x + 6.8, IsleTileMapScript.WATER_SURFACE_Y, wp_l.z + 4.65)
	_assert(not PelicanScript.shore_clear(lake_tm, east_water_pel, pier_hero), "Pelican encounter rejects route crossing Lake Ferry Boat & pier")

	# Regression for P1: Eave bird launch does not snap sideways against its own host house
	var eave_house_pid := "pf_test_eave_house"
	var eh_c := Vector2i(open_c.x - 2, open_c.y - 2)
	lake_tm.add_placement({"id": eave_house_pid, "kind": "villager_house", "item_id": "villager_house", "cx": eh_c.x, "cz": eh_c.y, "w": 3, "h": 3, "rot": 0, "blocking": true, "meta": {"floors": 1}})
	var eave_pt := lake_tm.cell_center_world(eh_c.x + 1, eh_c.y + 2) + Vector3(0.0, 4.45, 0.0)
	var eave_launch := eave_pt + Vector3(0.4, 0.25, -0.15)
	var eave_resolved := lake_tm.resolve_creature_world_pos(eave_launch, 0.42, true, false, eave_house_pid)
	_assert(eave_resolved.distance_to(eave_launch) < 0.05, "Eave bird launch ignoring host house has zero sideways snap")

	# ------------------------------------------------------------------
	# 6. Pasture Herd (Ducks never enter boat/pier/voxel bridge water; livestock off pier)
	# ------------------------------------------------------------------
	var herd := HerdScript.new()
	herd.k = mk
	var shore_coop := Vector2i(-1, -1)
	var shore_ramp_c := Vector2i(-1, -1)
	for cz in range(at_l.y - 12, at_l.y + 2):
		for cx in range(at_l.x + 2, at_l.x + 16):
			if not lake_tm.can_place_footprint(cx, cz, 3, 2, false, false):
				continue
			var dc := Vector2i(cx + 1, cz + 2)
			if not lake_tm.get_walkable_land(dc.x, dc.y):
				continue
			# Run a quick land yard BFS first so we place farm_ramp on a cell guaranteed connected to door!
			var probe_y: Dictionary = herd.make_yard({"range": 14, "bounds": []}, {"cx": cx, "cz": cz, "w": 3, "h": 2, "rot": 0})
			var found_r := Vector2i(-1, -1)
			for pc_v in (probe_y["cells"] as Dictionary).keys():
				var rc := pc_v as Vector2i
				if rc == dc or not lake_tm.get_any_placement_at(rc.x, rc.y).is_empty():
					continue
				for d4 in [Vector2i.DOWN, Vector2i.RIGHT, Vector2i.LEFT, Vector2i.UP]:
					var wc: Vector2i = rc + d4
					if lake_tm.in_bounds(wc.x, wc.y) and lake_tm.is_water_cell(wc.x, wc.y) and not lake_tm.is_water_obstacle_cell(wc.x, wc.y) and lake_tm.get_height(wc.x, wc.y) == lake_tm.get_height(rc.x, rc.y):
						found_r = rc
						break
				if found_r.x >= 0:
					break
			if found_r.x >= 0:
				shore_coop = Vector2i(cx, cz)
				shore_ramp_c = found_r
				break
		if shore_coop.x >= 0:
			break
	_assert(shore_coop.x >= 0 and shore_ramp_c.x >= 0, "Found shoreline coop + water-connected ramp site near lake dock")
	if shore_coop.x >= 0:
		var coop_p := {"id": "pf_test_shore_coop", "kind": "furniture", "item_id": "farm_coop", "cx": shore_coop.x, "cz": shore_coop.y, "w": 3, "h": 2, "rot": 0, "blocking": true, "meta": {}}
		lake_tm.add_placement(coop_p)
		lake_tm.add_placement({"id": "pf_test_ramp_shore", "kind": "furniture", "item_id": "farm_ramp", "cx": shore_ramp_c.x, "cz": shore_ramp_c.y, "w": 1, "h": 1, "rot": 0, "blocking": false, "meta": {}})
		var yard: Dictionary = herd.make_yard({"range": 14, "bounds": []}, coop_p)
		_assert((yard["water"] as Dictionary).size() > 0, "Duck pasture yard reaches real open lake water (no empty-dict fake green)")
		_assert(not (yard["water"] as Dictionary).has(ferry_cell), "Duck pasture yard water excludes Lake Ferry Boat cell")
		_assert(not (yard["water"] as Dictionary).has(gangplank_cell), "Duck pasture yard water excludes gangplank cell")
		var any_dock_land := false
		for yc_v in (yard["cells"] as Dictionary).keys():
			var yc := yc_v as Vector2i
			if lake_tm.get_ground(yc.x, yc.y) == IsleTileMapScript.Ground.AIRPORT_DOCK:
				any_dock_land = true
		_assert(not any_dock_land, "Pasture yard excludes AIRPORT_DOCK pier cells")

	# ------------------------------------------------------------------
	# 7. Performance micro-benchmark: 1,000 obstacle resolves in voxel-populated acre
	# ------------------------------------------------------------------
	var t0_us := Time.get_ticks_usec()
	for _bi in range(1000):
		var _res_b := lake_tm.resolve_creature_world_pos(vox_w + Vector3(0.4, 0.0, 0.4), 0.30, true, false)
	var bench_ms := float(Time.get_ticks_usec() - t0_us) / 1000.0
	_assert(bench_ms < 25.0, "1,000 resolve_creature_world_pos calls in voxel acre complete fast (%.2f ms < 25ms)" % bench_ms)

	# ------------------------------------------------------------------
	# 7. Ambient ValleyFauna avoids dock boat, furniture & voxel wall in real time
	# ------------------------------------------------------------------
	var fauna := ValleyFaunaScript.new()
	root.add_child(fauna)
	fauna.set_environment_obstacles(lake_tm, [])
	var test_fl := PackedVector3Array([lake_tm.cell_center_world(open_c.x, open_c.y + 1) + Vector3(0.0, 0.4, 0.0)])
	var test_rv := PackedVector3Array([ferry_world, Vector3(wp_l.x + 8.5, IsleTileMapScript.WATER_SURFACE_Y, wp_l.z + 4.65)])
	var test_rd := PackedVector3Array([lake_tm.cell_center_world(open_c.x - 1, open_c.y)])
	fauna.populate(test_fl, PackedVector3Array(), test_rd, test_rv, true)
	_assert(fauna.pools.size() == 1, "ValleyFauna.populate filtered out water anchor inside Lake Ferry Boat")
	var fauna_clipped := false
	for ti in range(90):
		fauna.animate(float(ti) * 0.12, 0.25, 0.0, 0.1, false)
		for grp in [fauna.butterflies, fauna.skimmers]:
			for parts in grp:
				if (parts[0] as Node3D).visible:
					var fp_w: Vector3 = (parts[0] as Node3D).position
					if lake_tm.is_creature_obstacle_world(fp_w, 0.12):
						fauna_clipped = true
						break
		if fauna_clipped:
			break
	_assert(not fauna_clipped, "ValleyFauna butterflies & skimmers stay clear of dock boat, furniture & voxel wall")
	fauna.queue_free()

	await process_frame
	print("CREATURE_OBSTACLE_AVOIDANCE pass=%d fail=%d" % [_pass, _fail])
	quit(1 if _fail > 0 else 0)
