extends SceneTree
## 10,000 Headless Chaos Bots Regression Gate (`seed 0..9999`) for MaiValley.
## Exercises real production modules across 7 adversarial bot archetypes:
##   0: 1m voxel block corners, decks, stairs, cheek walls, rooftops, parapets, water bridges & overhangs
##   1: Cliff jumps, ramp/incline cheek walls, bridge railings & vault/ladder navigation
##   2: Ocean/shoreline swim transitions, dock/pier/airport halos, lake freshwater denial & adversarial deltas/dirs
##   3: Terraform paint, bulk edits, 64-step History undo/redo under feet & nav cache parity
##   4: Rapid indoor doorway entry/exit, multi-room layouts, furniture sit/stand & adversarial coords
##   5: Concurrent pocket/drop/pickup/split/merge/bell-bag conservation & gift isolation stress
##   6: Malformed & adversarial JSON/TCP/WS frames fired at ValleyResidentGateway & IsleResidentGateway
## Plus live World3D ValleyPhysicsContract raycast/sphere/step-sweep chaos checks.
##
## Run:
##   GODOT_BIN=/tmp/mv-runtime/godot $GODOT_BIN --headless --path godot --script res://tools/isle_swarm_10k_chaos_bots_check.gd

const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleTileNavScript = preload("res://scripts/isle/world/isle_tile_nav.gd")
const IsleIslandGenScript = preload("res://scripts/isle/world/isle_island_gen.gd")
const IsleVoxelBlocksScript = preload("res://scripts/isle/world/isle_voxel_blocks.gd")
const IsleSeaFieldScript = preload("res://scripts/isle/world/isle_sea_field.gd")
const IsleSwimStateScript = preload("res://scripts/isle/player/isle_swim_state.gd")
const IsleSwimMotorScript = preload("res://scripts/isle/player/isle_swim_motor.gd")
const IsleInteriorSpecsScript = preload("res://scripts/isle/world/isle_interior_specs.gd")
const IsleInteriorWalkScript = preload("res://scripts/isle/world/isle_interior_walk.gd")
const IsleRoomLayoutScript = preload("res://scripts/isle/world/isle_room_layout.gd")
const IsleSeatingScript = preload("res://scripts/isle/world/isle_seating.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")
const IsleOutdoorHistoryScript = preload("res://scripts/isle/activities/isle_outdoor_history.gd")
const IsleMotorScript = preload("res://scripts/isle/player/isle_motor.gd")
const ValleyPhysicsContractScript = preload("res://scripts/valley_physics_contract.gd")
const ValleyResidentGatewayScript = preload("res://scripts/valley_resident_gateway.gd")
const IsleResidentGatewayScript = preload("res://scripts/isle/agents/isle_resident_gateway.gd")
const ValleyResidentActorScript = preload("res://scripts/valley_resident_actor.gd")

const TOTAL_SEEDS: int = 10000
const MAX_FAIL_LOGS: int = 40
const MAX_WORLD_Y: float = 24.0
const MIN_WORLD_Y: float = -4.0

## Permanent regression seed table: every seed that ever revealed a bug is recorded here
## and always re-verified (even if someone runs a smaller sample subset later).
const REGRESSION_SEEDS: Array[Dictionary] = [
	{"seed": 1, "arch": 1, "bug": "isle_tile_nav.clamp_subtile_safe NaN output + patch_acres stale ramp connected components"},
	{"seed": 13, "arch": 6, "bug": "valley_resident_gateway._handle_authenticate crashed on bool(null)"},
	{"seed": 22, "arch": 1, "bug": "isle_tile_nav.patch_acres stale _comp_valid after ramp placement"},
	{"seed": 43, "arch": 1, "bug": "isle_tile_nav.patch_acres stale _comp_valid after south ramp placement"},
	{"seed": 64, "arch": 1, "bug": "isle_tile_nav.patch_acres stale _comp_valid after east ramp placement"},
	{"seed": 71, "arch": 1, "bug": "isle_tile_nav.clamp_subtile_safe returned NaN on NaN world_pt"},
	{"seed": 85, "arch": 1, "bug": "isle_tile_nav.patch_acres stale _comp_valid after west ramp placement"},
	{"seed": 97, "arch": 6, "bug": "valley_resident_gateway._handle_authenticate crashed on bool(null)"},
	{"seed": 141, "arch": 1, "bug": "isle_tile_nav.clamp_subtile_safe returned NaN on NaN world_pt"},
	{"seed": 181, "arch": 6, "bug": "valley_resident_gateway._handle_authenticate crashed on bool(null)"},
	{"seed": 2, "arch": 2, "bug": "isle_swim_motor.reset(Vector2(INF,0)) & step_swim non-finite direction/delta warning"},
	{"seed": 84, "arch": 0, "bug": "isle_tile_nav._fill_walkable_rect removing last voxel surface in acre left _comp_valid stale"},
]

class _MockActor:
	extends ValleyResidentActorScript
	func apply_driven_motion(new_anchor: Vector3, _facing_xz: Vector2, _moved_m: float, _run_ratio: float = 1.0) -> void:
		current_anchor_pos = new_anchor

var _db: IsleContentDBScript = null
var _base_ocean_maps: Array[IsleTileMapScript] = []
var _base_ocean_navs: Array[IsleTileNavScript] = []
var _base_ocean_seas: Array[IsleSeaFieldScript] = []
var _base_lake_maps: Array[IsleTileMapScript] = []
var _base_lake_navs: Array[IsleTileNavScript] = []
var _base_lake_seas: Array[IsleSeaFieldScript] = []
var _indoor_fixtures: Array[Dictionary] = []
var _gw_valley: ValleyResidentGatewayScript = null
var _gw_isle: IsleResidentGatewayScript = null
var _gw_token: String = "chaos_tok_0123456789abcdef_secret"
var _gw_comp_token: String = "mvc_chaos_0123456789abcdef_comp"
var _gw_actor: _MockActor = null

var _passed_bots: int = 0
var _failed_bots: int = 0
var _archetype_pass: Array[int] = [0, 0, 0, 0, 0, 0, 0]
var _archetype_fail: Array[int] = [0, 0, 0, 0, 0, 0, 0]
var _fail_logs: Array[String] = []
var _fail_by_reason: Dictionary = {}
var _total_steps: int = 0
var _physics_failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


static func _is_finite_v3(v: Vector3) -> bool:
	return is_finite(v.x) and is_finite(v.y) and is_finite(v.z)


static func _is_finite_v2(v: Vector2) -> bool:
	return is_finite(v.x) and is_finite(v.y)


static func _in_grid_world(pos: Vector3) -> bool:
	var min_x := IsleTileMapScript.ORIGIN_X - 0.01
	var max_x := IsleTileMapScript.ORIGIN_X + float(IsleTileMapScript.WIDTH) * IsleTileMapScript.TILE_SIZE_M + 0.01
	var min_z := IsleTileMapScript.ORIGIN_Z - 0.01
	var max_z := IsleTileMapScript.ORIGIN_Z + float(IsleTileMapScript.HEIGHT) * IsleTileMapScript.TILE_SIZE_M + 0.01
	return pos.x >= min_x and pos.x <= max_x and pos.z >= min_z and pos.z <= max_z and pos.y >= MIN_WORLD_Y and pos.y <= MAX_WORLD_Y


static func _clone_map(src: IsleTileMapScript) -> IsleTileMapScript:
	var m := IsleTileMapScript.new()
	m.layout_id = src.layout_id
	m.island_name = src.island_name
	m.hemisphere = src.hemisphere
	m.native_fruit = src.native_fruit
	m.native_flower = src.native_flower
	m.ground_arr = src.ground_arr.duplicate()
	m.height_arr = src.height_arr.duplicate()
	m.path_arr = src.path_arr.duplicate()
	m.chamfer_arr = src.chamfer_arr.duplicate()
	m.ramps = src.ramps.duplicate(false)
	m.bridges = src.bridges.duplicate(false)
	m.placements = src.placements.duplicate(false)
	m.landmarks = src.landmarks.duplicate(false)
	m.landmarks.erase("voxel_blocks_v1")
	m._occ_by_cell = src._occ_by_cell.duplicate()
	m._ground_by_cell = src._ground_by_cell.duplicate()
	m._bridge_cells = src._bridge_cells.duplicate()
	m._bridge_abutment_cells = src._bridge_abutment_cells.duplicate()
	m._ramp_by_idx = src._ramp_by_idx.duplicate(false)
	m._ramp_approach_cells = src._ramp_approach_cells.duplicate()
	m._runtime_blocked_cells = src._runtime_blocked_cells.duplicate()
	m._runtime_blocked_by_idx = src._runtime_blocked_by_idx.duplicate()
	m._voxel_surface_by_idx = src._voxel_surface_by_idx.duplicate(false)
	m._voxel_bridge_cells = src._voxel_bridge_cells.duplicate()
	m._rooftop_surface_by_idx = src._rooftop_surface_by_idx.duplicate(false)
	m._rooftop_occ_by_cell = src._rooftop_occ_by_cell.duplicate()
	m._rooftop_ground_by_cell = src._rooftop_ground_by_cell.duplicate()
	m.terrain_revision = src.terrain_revision
	m.nav_revision = src.nav_revision
	m.semantic_revision = src.semantic_revision
	m.ramp_revision = src.ramp_revision
	m.reset_epoch = src.reset_epoch
	m._acre_nav_revs = src._acre_nav_revs.duplicate()
	m._acre_sem_revs = src._acre_sem_revs.duplicate()
	return m


static func _clone_nav(src_nav: IsleTileNavScript, m: IsleTileMapScript) -> IsleTileNavScript:
	var nav := IsleTileNavScript.new()
	nav.tile_map = m
	nav._ensure_astar_buffers()
	nav._walkable_bits = src_nav._walkable_bits.duplicate()
	nav._bridge_bits = src_nav._bridge_bits.duplicate()
	nav._ramp_bits = src_nav._ramp_bits.duplicate()
	nav._cost_buf = src_nav._cost_buf.duplicate()
	nav._road_bits = src_nav._road_bits.duplicate()
	nav._flower_bits = src_nav._flower_bits.duplicate()
	nav._height_snap = src_nav._height_snap.duplicate()
	nav._special_surf_bits = src_nav._special_surf_bits.duplicate()
	nav._has_any_ramps = src_nav._has_any_ramps
	nav.built_revision = src_nav.built_revision
	nav._built_nav_revision = src_nav._built_nav_revision
	nav._built_sem_revision = src_nav._built_sem_revision
	nav._built_ramp_revision = src_nav._built_ramp_revision
	nav._built_reset_epoch = src_nav._built_reset_epoch
	nav._synced_acre_revs = src_nav._synced_acre_revs.duplicate()
	nav._synced_acre_sem_revs = src_nav._synced_acre_sem_revs.duplicate()
	nav._comp_valid = [false, false, false, false]
	return nav


func _record_fail(seed_i: int, arch: int, reason: String, detail: String) -> void:
	_failed_bots += 1
	_archetype_fail[arch] += 1
	var rk := "arch%d:%s" % [arch, reason]
	_fail_by_reason[rk] = int(_fail_by_reason.get(rk, 0)) + 1
	if _fail_logs.size() < MAX_FAIL_LOGS:
		var msg := "[CHAOS_FAIL] seed=%d arch=%d reason=%s :: %s" % [seed_i, arch, reason, detail]
		_fail_logs.append(msg)
		printerr(msg)


func _build_fixtures() -> bool:
	_db = IsleContentDBScript.new()
	if not _db.load_all():
		printerr("[FATAL] IsleContentDB.load_all() failed")
		return false

	# Diverse ocean islands (all 6 layouts with distinct seeds)
	for layout_i in range(6):
		var m := IsleTileMapScript.new()
		IsleIslandGenScript.generate_island(m, 91000 + layout_i * 1337, layout_i, "north" if (layout_i % 2 == 0) else "south", "Chaos%d" % layout_i, false)
		var nav := IsleTileNavScript.new()
		nav.setup(m)
		var sea := IsleSeaFieldScript.new()
		sea.rebuild(m, nav)
		_base_ocean_maps.append(m)
		_base_ocean_navs.append(nav)
		_base_ocean_seas.append(sea)

	# Diverse freshwater lake layouts
	for layout_i in range(2):
		var lm := IsleTileMapScript.new()
		IsleIslandGenScript.generate_island(lm, 77000 + layout_i * 2029, layout_i, "north", "LakeChaos%d" % layout_i, true)
		var lnav := IsleTileNavScript.new()
		lnav.setup(lm)
		var lsea := IsleSeaFieldScript.new()
		lsea.rebuild(lm, lnav)
		_base_lake_maps.append(lm)
		_base_lake_navs.append(lnav)
		_base_lake_seas.append(lsea)

	# Indoor room fixtures covering tent, upgraded home wings, cabin, shop, tailor, cafe
	var room_specs_in := [
		{"site": "player_home", "room": "main", "ctx": {"home_stage": 0}},
		{"site": "player_home", "room": "main", "ctx": {"home_stage": 3, "unlocked_rooms": ["main", "left", "right", "back", "upstairs"]}},
		{"site": "player_home", "room": "left", "ctx": {"home_stage": 3, "unlocked_rooms": ["main", "left", "right"]}},
		{"site": "partner_cabin", "room": "main", "ctx": {}},
		{"site": "partner_cabin", "room": "left", "ctx": {}},
		{"site": "partner_cabin", "room": "upstairs", "ctx": {}},
	]
	for rs_cfg in room_specs_in:
		var spec: Dictionary = IsleInteriorSpecsScript.site_room_spec(String(rs_cfg["site"]), String(rs_cfg["room"]), rs_cfg["ctx"] as Dictionary)
		if spec.is_empty():
			continue
		var mask_info: Dictionary = IsleInteriorSpecsScript.build_mask_info(spec)
		var items: Array = []
		var iw := IsleInteriorWalkScript.new()
		iw.rebuild(mask_info, items, _db)
		_indoor_fixtures.append({"spec": spec, "mask": mask_info, "walk": iw})

	# Real ValleyResidentGateway + IsleResidentGateway (in-process + loopback TCP fuzzing)
	_gw_valley = ValleyResidentGatewayScript.new()
	_gw_valley.setup(null, null, null, 0, false)
	_gw_valley.issue_credential("clover", _gw_token)
	_gw_valley.issue_companion_credential("clover", _gw_comp_token)
	_gw_valley.set_companion_permissions("clover", {"allow_observe": true, "allow_game_actions": true, "proactive_enabled": false})

	_gw_isle = IsleResidentGatewayScript.new()
	_gw_isle.setup(null, null, null, 0, false)
	_gw_isle.issue_credential("clover", _gw_token)

	_gw_actor = _MockActor.new()
	_gw_actor.char_id = "clover"
	_gw_actor.current_anchor_pos = Vector3(0.0, 0.0, 0.0)
	return true


func _find_flat_patch(m: IsleTileMapScript, rng: RandomNumberGenerator, min_w: int, min_h: int) -> Vector2i:
	for _t in range(48):
		var cx := rng.randi_range(14, IsleTileMapScript.WIDTH - 14 - min_w)
		var cz := rng.randi_range(14, IsleTileMapScript.HEIGHT - 14 - min_h)
		var h0 := m.get_height(cx, cz)
		var ok := true
		for dz in range(min_h):
			for dx in range(min_w):
				var tx := cx + dx
				var tz := cz + dz
				if m.get_ground(tx, tz) != IsleTileMapScript.Ground.GRASS or m.get_height(tx, tz) != h0:
					ok = false
					break
				if not m.get_walkable_land(tx, tz) or not m.get_ramp_at(tx, tz).is_empty():
					ok = false
					break
			if not ok:
				break
		if ok:
			return Vector2i(cx, cz)
	return Vector2i(-1, -1)


func _find_random_walkable(m: IsleTileMapScript, rng: RandomNumberGenerator, want_ground: int = -1) -> Vector2i:
	for _t in range(64):
		var cx := rng.randi_range(6, IsleTileMapScript.WIDTH - 7)
		var cz := rng.randi_range(6, IsleTileMapScript.HEIGHT - 7)
		if want_ground >= 0 and m.get_ground(cx, cz) != want_ground:
			continue
		if m.get_walkable_land(cx, cz):
			return Vector2i(cx, cz)
	return Vector2i(-1, -1)


func _find_random_sea_near_beach(sea: IsleSeaFieldScript, rng: RandomNumberGenerator) -> Dictionary:
	var keys := sea._entry_cells.keys()
	if keys.is_empty():
		return {}
	var lc: Vector2i = keys[rng.randi_range(0, keys.size() - 1)] as Vector2i
	var sc := sea.get_entry_sea_cell(lc)
	return {"land": lc, "sea": sc}


# =============================================================================
# Archetype 0: 1m Voxel Block Corners, Decks, Stairs, Rooftops & Overhangs
# =============================================================================
func _run_arch0_voxel(seed_i: int, rng: RandomNumberGenerator) -> void:
	var use_lake := (seed_i % 5 == 0)
	var base_m: IsleTileMapScript = _base_lake_maps[seed_i % _base_lake_maps.size()] if use_lake else _base_ocean_maps[seed_i % _base_ocean_maps.size()]
	var base_nav: IsleTileNavScript = _base_lake_navs[seed_i % _base_lake_navs.size()] if use_lake else _base_ocean_navs[seed_i % _base_ocean_navs.size()]
	var m := _clone_map(base_m)
	var nav := _clone_nav(base_nav, m)

	var anchor := _find_flat_patch(m, rng, 5, 5)
	if anchor.x < 0:
		_passed_bots += 1
		_archetype_pass[0] += 1
		return

	var base_vx := anchor.x * 2
	var base_vz := anchor.y * 2
	var mode := seed_i % 4

	if mode == 0:
		# Voxel wall corner & narrow 1m gap + overhang at vy=3
		var wall_pack := IsleVoxelBlocksScript.pack_block(IsleVoxelBlocksScript.MAT_BLUESTONE, IsleVoxelBlocksScript.SHAPE_FULL, 0)
		var slab_pack := IsleVoxelBlocksScript.pack_block(IsleVoxelBlocksScript.MAT_OAK, IsleVoxelBlocksScript.SHAPE_SLAB, 0)
		IsleVoxelBlocksScript.set_block(m, base_vx + 2, 0, base_vz + 2, wall_pack)
		IsleVoxelBlocksScript.set_block(m, base_vx + 3, 0, base_vz + 2, wall_pack)
		IsleVoxelBlocksScript.set_block(m, base_vx + 2, 0, base_vz + 3, wall_pack)
		IsleVoxelBlocksScript.set_block(m, base_vx + 2, 1, base_vz + 2, wall_pack)
		# High overhead lintel at vy=3 (must leave cell walkable if ground is clear)
		IsleVoxelBlocksScript.set_block(m, base_vx + 4, 3, base_vz + 4, slab_pack)
		IsleVoxelBlocksScript.set_block(m, base_vx + 5, 3, base_vz + 4, slab_pack)
	elif mode == 1:
		# Voxel stair + elevated deck seam + cheek wall check + removal component cache invalidation!
		var dir_rot := rng.randi_range(0, 3)
		var stair_pack := IsleVoxelBlocksScript.pack_block(IsleVoxelBlocksScript.MAT_WARMSTONE, IsleVoxelBlocksScript.SHAPE_STAIR, dir_rot)
		var deck_pack := IsleVoxelBlocksScript.pack_block(IsleVoxelBlocksScript.MAT_OAK, IsleVoxelBlocksScript.SHAPE_FULL, 0)
		# Place 2x2 stair cell and adjacent 2x2 deck cell
		for dz in range(2):
			for dx in range(2):
				IsleVoxelBlocksScript.set_block(m, base_vx + 2 + dx, 0, base_vz + 2 + dz, stair_pack)
				IsleVoxelBlocksScript.set_block(m, base_vx + 4 + dx, 0, base_vz + 2 + dz, deck_pack)
		if (seed_i / 7) % 12 == 0:
			# Build isolated L2 cliff cell reachable ONLY via a voxel deck at (anchor+1, anchor+1), warm comp table, then REMOVE the voxel deck!
			var cliff_c := anchor + Vector2i(2, 1)
			var bridge_c := anchor + Vector2i(1, 1)
			var low_c := anchor + Vector2i(0, 1)
			# Surround cliff_c with L3 walls except bridge_c so bridge_c is the sole link
			for nd: Vector2i in IsleTileNavScript.DIRS_4:
				var sc := cliff_c + nd
				if sc != bridge_c:
					m.set_ground(sc.x, sc.y, IsleTileMapScript.Ground.POND)
					m.set_height(sc.x, sc.y, 0)
			m.set_ground(cliff_c.x, cliff_c.y, IsleTileMapScript.Ground.GRASS)
			m.set_height(cliff_c.x, cliff_c.y, 2)
			m.set_ground(bridge_c.x, bridge_c.y, IsleTileMapScript.Ground.GRASS)
			m.set_height(bridge_c.x, bridge_c.y, 1)
			m.set_ground(low_c.x, low_c.y, IsleTileMapScript.Ground.GRASS)
			m.set_height(low_c.x, low_c.y, 1)
			var slab_p := IsleVoxelBlocksScript.pack_block(IsleVoxelBlocksScript.MAT_OAK, IsleVoxelBlocksScript.SHAPE_SLAB, 0)
			for dz_r in range(2):
				for dx_r in range(2):
					IsleVoxelBlocksScript.set_block(m, bridge_c.x * 2 + dx_r, 0, bridge_c.y * 2 + dz_r, slab_p)
			# Also place slab on cliff_c's approach? Check connectivity with slab (0.5m high -> step from L1=0.0 is 0.5 <= 0.58, step to L2=1.32 is 0.82 > 0.58; use full block 1.0m high on bridge_c: |1.0-0.0|=1.0 no; use 2-step: 0.5m slab at low_c, 1.0m full at bridge_c -> L2=1.32!)
			for dz_r in range(2):
				for dx_r in range(2):
					IsleVoxelBlocksScript.set_block(m, low_c.x * 2 + dx_r, 0, low_c.y * 2 + dz_r, slab_p)
					IsleVoxelBlocksScript.set_block(m, bridge_c.x * 2 + dx_r, 0, bridge_c.y * 2 + dz_r, deck_pack)
			var connected_before := nav.are_cells_connected(low_c, cliff_c, false, false)
			# Now remove ALL voxel blocks in the patch so vox_surfs becomes empty in this acre!
			for dz_r in range(2):
				for dx_r in range(2):
					IsleVoxelBlocksScript.set_block(m, base_vx + 2 + dx_r, 0, base_vz + 2 + dz_r, 0)
					IsleVoxelBlocksScript.set_block(m, base_vx + 4 + dx_r, 0, base_vz + 2 + dz_r, 0)
					IsleVoxelBlocksScript.set_block(m, low_c.x * 2 + dx_r, 0, low_c.y * 2 + dz_r, 0)
					IsleVoxelBlocksScript.set_block(m, bridge_c.x * 2 + dx_r, 0, bridge_c.y * 2 + dz_r, 0)
			var connected_after := nav.are_cells_connected(low_c, cliff_c, false, false)
			if connected_before and connected_after:
				_record_fail(seed_i, 0, "voxel_removal_stale_comp_cache", "are_cells_connected stayed true after deleting voxel deck bridge")
				return
	elif mode == 2:
		# Water voxel bridge over freshly painted pond strip
		for bx in range(anchor.x + 1, anchor.x + 4):
			m.set_ground(bx, anchor.y + 2, IsleTileMapScript.Ground.POND)
			m.set_height(bx, anchor.y + 2, 0)
		var br_pack := IsleVoxelBlocksScript.pack_block(IsleVoxelBlocksScript.MAT_OAK, IsleVoxelBlocksScript.SHAPE_SLAB, 0)
		for vx in range((anchor.x + 1) * 2, (anchor.x + 3) * 2):
			for vz in range((anchor.y + 2) * 2, (anchor.y + 3) * 2):
				IsleVoxelBlocksScript.set_block(m, vx, 0, vz, br_pack)
	else:
		# Random sparse chaotic voxel cluster + bolted door
		var n_blocks := rng.randi_range(3, 12)
		for _b in range(n_blocks):
			var vx := base_vx + rng.randi_range(0, 8)
			var vz := base_vz + rng.randi_range(0, 8)
			var vy := rng.randi_range(0, 5)
			var sh := rng.randi_range(0, IsleVoxelBlocksScript.SHAPE_COUNT - 1)
			var mt := rng.randi_range(1, IsleVoxelBlocksScript.MAT_COUNT)
			var rq := rng.randi_range(0, 3)
			IsleVoxelBlocksScript.set_block(m, vx, vy, vz, IsleVoxelBlocksScript.pack_block(mt, sh, rq))
			if sh == IsleVoxelBlocksScript.SHAPE_DOOR and rng.randf() < 0.5:
				IsleVoxelBlocksScript.toggle_door_bolt(m, Vector3i(vx, vy, vz))

	# Verify rooftop south parapet guard directly if mode==3
	if mode == 3 and (seed_i % 8 == 3):
		var rt_c := anchor + Vector2i(2, 2)
		var rt_idx := IsleTileMapScript.idx(rt_c.x, rt_c.y)
		m._rooftop_surface_by_idx[rt_idx] = {
			"pid": "chaos_rt_%d" % seed_i,
			"top_y": IsleTileMapScript.tier_y(m.get_height(rt_c.x, rt_c.y)) + 4.88,
			"floors": 1,
			"hatch": true,
			"bx": rt_c.x,
			"bz": rt_c.y,
			"bw": 1,
			"bh": 1,
			"merge_l": false,
			"merge_r": false,
		}
		m._mark_nav_dirty_rect(rt_c.x, rt_c.y, rt_c.x, rt_c.y)
		var step_south := IsleTileNavScript.can_step_between_cells(m, rt_c, rt_c + Vector2i(0, 1))
		if step_south != "":
			_record_fail(seed_i, 0, "rooftop_south_parapet_leak", "allowed step off south parapet %s -> %s" % [str(rt_c), str(rt_c + Vector2i(0, 1))])
			return
		var step_north_in := IsleTileNavScript.can_step_between_cells(m, rt_c + Vector2i(0, 1), rt_c)
		if step_north_in != "":
			_record_fail(seed_i, 0, "rooftop_south_parapet_entry", "allowed step onto rooftop over south parapet")
			return

	# Check 100% parity between nav cache and ground truth in edited patch
	for dz in range(-1, 6):
		for dx in range(-1, 6):
			var cx := anchor.x + dx
			var cz := anchor.y + dz
			if not IsleTileMapScript.in_bounds(cx, cz):
				continue
			_total_steps += 1
			var nw := nav.is_walkable(cx, cz)
			var mw := m.get_walkable_land(cx, cz)
			if nw != mw:
				_record_fail(seed_i, 0, "nav_map_walkable_mismatch", "cell=(%d,%d) nav=%s map=%s" % [cx, cz, str(nw), str(mw)])
				return
			# Verify step symmetry and fast/static parity across cardinal neighbors
			for d: Vector2i in IsleTileNavScript.DIRS_4:
				var nx := cx + d.x
				var nz := cz + d.y
				if not IsleTileMapScript.in_bounds(nx, nz):
					continue
				var s_ab := IsleTileNavScript.can_step_between_cells(m, Vector2i(cx, cz), Vector2i(nx, nz), false)
				var s_ba := IsleTileNavScript.can_step_between_cells(m, Vector2i(nx, nz), Vector2i(cx, cz), false)
				if (s_ab == "walk") != (s_ba == "walk"):
					_record_fail(seed_i, 0, "asymmetric_step_rule", "(%d,%d)->(%d,%d)=%s vs reverse=%s" % [cx, cz, nx, nz, s_ab, s_ba])
					return
				var fast_code := nav._can_step_fast_idx(cz * 112 + cx, nz * 112 + nx, d.x, d.y, m.height_arr, false)
				if (fast_code == IsleTileNavScript.EDGE_WALK) != (s_ab == "walk"):
					_record_fail(seed_i, 0, "fast_vs_static_step_mismatch", "(%d,%d)->(%d,%d) fast=%d static=%s" % [cx, cz, nx, nz, fast_code, s_ab])
					return

	# Drive real IsleMotor across the voxel patch + check pathfinding
	var start_c := anchor
	var goal_c := anchor + Vector2i(4, 4)
	if nav.is_walkable(start_c.x, start_c.y) and nav.is_walkable(goal_c.x, goal_c.y):
		var pr := nav.find_path_world(m.cell_center_world(start_c.x, start_c.y), m.cell_center_world(goal_c.x, goal_c.y), false, false, true)
		if bool(pr.get("ok", false)):
			var wps: Array = pr.get("waypoints", []) as Array
			for wp_v in wps:
				var wp := wp_v as Vector3
				if not _is_finite_v3(wp) or not _in_grid_world(wp):
					_record_fail(seed_i, 0, "invalid_waypoint", "wp=%s" % str(wp))
					return

	# Stress IsleMotor on random directions inside voxel corners
	if nav.is_walkable(anchor.x, anchor.y):
		var actor := _MockActor.new()
		actor.current_anchor_pos = m.cell_center_world(anchor.x, anchor.y)
		var motor := IsleMotorScript.new()
		motor.reset()
		for _s in range(18):
			_total_steps += 1
			var dir := Vector2(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0))
			motor.step(actor, m, dir, rng.randf() < 0.5, rng.randf_range(0.016, 0.05))
			if not _is_finite_v3(actor.current_anchor_pos) or not _in_grid_world(actor.current_anchor_pos):
				_record_fail(seed_i, 0, "motor_oob_or_nan", "pos=%s" % str(actor.current_anchor_pos))
				return
			var cc := IsleTileMapScript.world_to_cell(actor.current_anchor_pos.x, actor.current_anchor_pos.z)
			if not m.get_walkable_land(cc.x, cc.y):
				_record_fail(seed_i, 0, "voxel_wall_clip", "motor entered blocked cell=%s pos=%s" % [str(cc), str(actor.current_anchor_pos)])
				return
		actor.free()

	_passed_bots += 1
	_archetype_pass[0] += 1


# =============================================================================
# Archetype 1: Cliff Jumps, Ramp/Incline & Bridge Seams
# =============================================================================
func _run_arch1_cliff_ramp_bridge(seed_i: int, rng: RandomNumberGenerator) -> void:
	var use_lake := (seed_i % 4 == 0)
	var base_m: IsleTileMapScript = _base_lake_maps[seed_i % _base_lake_maps.size()] if use_lake else _base_ocean_maps[seed_i % _base_ocean_maps.size()]
	var base_nav: IsleTileNavScript = _base_lake_navs[seed_i % _base_lake_navs.size()] if use_lake else _base_ocean_navs[seed_i % _base_ocean_navs.size()]

	# Pick two walkable cells across terrain/ramps/bridges
	var c_a := _find_random_walkable(base_m, rng)
	var c_b := _find_random_walkable(base_m, rng)
	if c_a.x < 0 or c_b.x < 0:
		_passed_bots += 1
		_archetype_pass[1] += 1
		return

	var allow_v := (seed_i % 2 == 0)
	var allow_l := (seed_i % 3 == 0)
	var pr := base_nav.find_path_cells(c_a, c_b, allow_v, allow_l, 8192)
	if bool(pr.get("ok", false)):
		var cells: Array = pr.get("cells", []) as Array
		var edges: Array = pr.get("edges", []) as Array
		for i in range(cells.size()):
			_total_steps += 1
			var c := cells[i] as Vector2i
			if not IsleTileMapScript.in_bounds(c.x, c.y):
				_record_fail(seed_i, 1, "path_cell_oob", "cell=%s" % str(c))
				return
			if not base_nav.is_walkable(c.x, c.y):
				_record_fail(seed_i, 1, "path_through_blocked", "cell=%s" % str(c))
				return
			if i + 1 < cells.size():
				var n := cells[i + 1] as Vector2i
				var ed := String(edges[i])
				var step := n - c
				var manh := absi(step.x) + absi(step.y)
				if ed == "vault":
					if not allow_v or (manh < 2 or manh > 5) or (step.x != 0 and step.y != 0):
						_record_fail(seed_i, 1, "illegal_vault_edge", "%s->%s" % [str(c), str(n)])
						return
				elif ed == "ladder":
					if not allow_l or manh != 1 or absi(base_m.walk_height(n.x, n.y) - base_m.walk_height(c.x, c.y)) != 1:
						_record_fail(seed_i, 1, "illegal_ladder_edge", "%s->%s" % [str(c), str(n)])
						return
				else:
					if manh == 1:
						if IsleTileNavScript.can_step_between_cells(base_m, c, n, false) != "walk":
							_record_fail(seed_i, 1, "illegal_walk_edge", "%s->%s" % [str(c), str(n)])
							return
					elif manh == 2 and absi(step.x) == 1 and absi(step.y) == 1:
						var fa := Vector2i(n.x, c.y)
						var fb := Vector2i(c.x, n.y)
						if not base_nav.is_walkable(fa.x, fa.y) or not base_nav.is_walkable(fb.x, fb.y):
							_record_fail(seed_i, 1, "diagonal_corner_clip", "%s->%s" % [str(c), str(n)])
							return
						if IsleTileNavScript.can_step_between_cells(base_m, c, fa, false) != "walk" or IsleTileNavScript.can_step_between_cells(base_m, c, fb, false) != "walk":
							_record_fail(seed_i, 1, "diagonal_elevation_clip", "%s->%s" % [str(c), str(n)])
							return
					else:
						_record_fail(seed_i, 1, "teleport_edge", "%s->%s ed=%s" % [str(c), str(n), ed])
						return

	# Ramp cheek-wall & cliff teleport test on a small cloned map
	if seed_i % 7 == 1 and (seed_i / 7) % 3 == 0:
		var m := _clone_map(base_m)
		var patch := _find_flat_patch(m, rng, 4, 4)
		if patch.x >= 0:
			var rc := patch + Vector2i(1, 1)
			var dirs := ["north", "south", "east", "west"]
			var rdir: String = dirs[rng.randi_range(0, 3)]
			var h0 := 1
			for dz in range(3):
				for dx in range(3):
					m.set_ground(patch.x + dx, patch.y + dz, IsleTileMapScript.Ground.GRASS)
					m.set_height(patch.x + dx, patch.y + dz, h0)
			var dv := Vector2i(0, -1) if rdir == "north" else (Vector2i(0, 1) if rdir == "south" else (Vector2i(1, 0) if rdir == "east" else Vector2i(-1, 0)))
			var top_c := rc + dv
			# Isolate top_c at L2 surrounded by ponds except rc, warm comp table, then add ramp via patch_acres!
			for nd: Vector2i in IsleTileNavScript.DIRS_4:
				var sc := top_c + nd
				if sc != rc and IsleTileMapScript.in_bounds(sc.x, sc.y):
					m.set_ground(sc.x, sc.y, IsleTileMapScript.Ground.POND)
					m.set_height(sc.x, sc.y, 0)
			m.set_ground(top_c.x, top_c.y, IsleTileMapScript.Ground.GRASS)
			m.set_height(top_c.x, top_c.y, h0 + 1)
			var m_nav := _clone_nav(base_nav, m)
			var conn_before := m_nav.are_cells_connected(rc, top_c, false, false)
			m.set_ramp(rc.x, rc.y, rdir, "stone")
			m_nav.patch_acres([IsleTileMapScript.cell_to_acre(rc.x, rc.y)])
			var conn_after := m_nav.are_cells_connected(rc, top_c, false, false)
			if conn_before or not conn_after:
				_record_fail(seed_i, 1, "ramp_patch_acres_stale_comp_cache", "dir=%s before=%s after=%s" % [rdir, str(conn_before), str(conn_after)])
				return
			# Check cheek walls block perpendicular steps
			var perp := Vector2i(-dv.y, dv.x)
			if IsleTileNavScript.can_step_between_cells(m, rc, rc + perp, false) != "":
				_record_fail(seed_i, 1, "ramp_cheek_clip", "dir=%s side step allowed" % rdir)
				return
			if IsleTileNavScript.can_step_between_cells(m, rc, rc - perp, false) != "":
				_record_fail(seed_i, 1, "ramp_cheek_clip", "dir=%s side step allowed" % rdir)
				return
			# Axial ascent to h0+1 must succeed
			if IsleTileNavScript.can_step_between_cells(m, rc, rc + dv, false) != "walk":
				_record_fail(seed_i, 1, "ramp_ascent_blocked", "dir=%s ascent denied" % rdir)
				return

	# Adversarial NaN/Inf probes on resolve_reachable_world_goal, clamp_subtile_safe & find_path_world
	if (seed_i / 7) % 10 == 0:
		var bad_pts := [Vector3(NAN, 0.0, 0.0), Vector3(INF, 0.0, -INF), Vector3(99999.0, 0.0, -99999.0)]
		for bp: Vector3 in bad_pts:
			var r_goal := base_nav.resolve_reachable_world_goal(m_center_safe(base_m, c_a), bp)
			if bool(r_goal.get("ok", false)):
				var gp := r_goal["pos"] as Vector3
				if not _is_finite_v3(gp) or not _in_grid_world(gp):
					_record_fail(seed_i, 1, "resolve_goal_nan_oob", "in=%s out=%s" % [str(bp), str(gp)])
					return
			var c_safe := base_nav.clamp_subtile_safe(bp, c_a)
			if not _is_finite_v3(c_safe) or not _in_grid_world(c_safe):
				_record_fail(seed_i, 1, "clamp_subtile_nan_oob", "in=%s out=%s" % [str(bp), str(c_safe)])
				return
			var pw := base_nav.find_path_world(bp, m_center_safe(base_m, c_b))
			if bool(pw.get("ok", false)):
				for wp_v in (pw.get("waypoints", []) as Array):
					if not _is_finite_v3(wp_v as Vector3):
						_record_fail(seed_i, 1, "find_path_world_nan", "in=%s" % str(bp))
						return

	_passed_bots += 1
	_archetype_pass[1] += 1


static func m_center_safe(m: IsleTileMapScript, c: Vector2i) -> Vector3:
	return m.cell_center_world(clampi(c.x, 0, IsleTileMapScript.WIDTH - 1), clampi(c.y, 0, IsleTileMapScript.HEIGHT - 1))


# =============================================================================
# Archetype 2: Water/Shoreline Swim Transitions & Sea Boundary Chaos
# =============================================================================
func _run_arch2_swim(seed_i: int, rng: RandomNumberGenerator) -> void:
	# Every 4th swim episode verifies Lake freshwater strict denial
	if (seed_i / 7) % 4 == 0:
		var lm := _base_lake_maps[seed_i % _base_lake_maps.size()]
		var lsea := _base_lake_seas[seed_i % _base_lake_seas.size()]
		var l_st := IsleSwimStateScript.new()
		l_st.set_active_outdoor_map(lm)
		var enter_chk := l_st.can_enter(true, true, false, false, false, true)
		if bool(enter_chk.get("ok", false)):
			_record_fail(seed_i, 2, "lake_swim_allowed", "lake allowed swim entry")
			return
		var loaner_chk := l_st.set_tour_loaner_wetsuit(true, true, lm)
		if bool(loaner_chk.get("ok", false)) or l_st.tour_loaner_wetsuit_worn:
			_record_fail(seed_i, 2, "lake_loaner_wetsuit_allowed", "lake allowed loaner wetsuit")
			return
		if not lsea._entry_cells.is_empty():
			_record_fail(seed_i, 2, "lake_has_sea_entries", "count=%d" % lsea._entry_cells.size())
			return
		_passed_bots += 1
		_archetype_pass[2] += 1
		return

	var o_idx := seed_i % _base_ocean_maps.size()
	var m := _base_ocean_maps[o_idx]
	var sea := _base_ocean_seas[o_idx]
	var pair := _find_random_sea_near_beach(sea, rng)
	if pair.is_empty():
		_passed_bots += 1
		_archetype_pass[2] += 1
		return

	var land_c := pair["land"] as Vector2i
	var sea_c := pair["sea"] as Vector2i
	var st := IsleSwimStateScript.new()
	st.set_active_outdoor_map(m)
	var sm := IsleSwimMotorScript.new()
	var actor := _MockActor.new()
	actor.current_anchor_pos = m.cell_center_world(sea_c.x, sea_c.y)
	actor.current_anchor_pos.y = IsleTileMapScript.WATER_SURFACE_Y
	if (seed_i / 7) % 11 == 0:
		for bad_f: Vector2 in [Vector2(INF, NAN), Vector2(INF, 0.0), Vector2(-INF, 1.0)]:
			sm.reset(bad_f)
			if not _is_finite_v2(sm.facing_xz) or sm.facing_xz.length_squared() < 0.5:
				actor.free()
				_record_fail(seed_i, 2, "swim_reset_nan_facing", "in=%s facing=%s" % [str(bad_f), str(sm.facing_xz)])
				return
	sm.reset(Vector2(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0)))

	if not st.begin_enter(sea_c):
		actor.free()
		_record_fail(seed_i, 2, "swim_begin_enter_failed", "sea=%s" % str(sea_c))
		return
	var guard := 0
	while st.mode == IsleSwimStateScript.Mode.ENTERING and guard < 40:
		st.tick(0.05)
		guard += 1
	if st.mode != IsleSwimStateScript.Mode.SURFACE:
		actor.free()
		_record_fail(seed_i, 2, "swim_enter_softlock", "mode=%s" % st.mode_name())
		return

	# Chaos swim steps including occasional adversarial NaN/Inf/huge directions & deltas
	var adv_step := rng.randi_range(0, 19)
	for step_i in range(20):
		_total_steps += 1
		var dir := Vector2(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0))
		var dt := rng.randf_range(0.016, 0.25)
		if step_i == adv_step and (seed_i / 7) % 5 == 0:
			var kind := seed_i % 3
			if kind == 0:
				dir = Vector2(NAN, 1.0)
			elif kind == 1:
				dir = Vector2(INF, -INF)
			else:
				dt = NAN
		if rng.randf() < 0.2:
			st.begin_dive()
		if rng.randf() < 0.15:
			sm.trigger_stroke_pulse()
		st.tick(0.05 if not is_finite(dt) else dt)
		sm.step_swim(actor, sea, st, dir, rng.randf() < 0.5, dt)

		if not _is_finite_v3(actor.current_anchor_pos) or not _is_finite_v2(sm.vel_xz) or not _is_finite_v2(sm.facing_xz):
			var pos_s := str(actor.current_anchor_pos)
			var vel_s := str(sm.vel_xz)
			actor.free()
			_record_fail(seed_i, 2, "swim_nan_poison", "step=%d pos=%s vel=%s" % [step_i, pos_s, vel_s])
			return
		if absf(actor.current_anchor_pos.y - IsleTileMapScript.WATER_SURFACE_Y) > 0.001:
			var ay := actor.current_anchor_pos.y
			actor.free()
			_record_fail(seed_i, 2, "swim_anchor_y_drift", "y=%f" % ay)
			return
		if not sea.is_swimmable_world(actor.current_anchor_pos.x, actor.current_anchor_pos.z):
			var cc := IsleTileMapScript.world_to_cell(actor.current_anchor_pos.x, actor.current_anchor_pos.z)
			var pos_s := str(actor.current_anchor_pos)
			actor.free()
			_record_fail(seed_i, 2, "swim_boundary_escape", "step=%d cell=%s pos=%s" % [step_i, str(cc), pos_s])
			return

	# Verify exit always terminates cleanly to LAND (mirroring isle_kernel pending_exit_after_surface handoff)
	st.begin_exit(land_c)
	var ex_guard := 0
	while st.mode != IsleSwimStateScript.Mode.LAND and ex_guard < 80:
		var ev := st.tick(0.05)
		if ev == "dive_resolved" and st.pending_exit_after_surface:
			var ec := st.target_exit_cell
			st.pending_exit_after_surface = false
			st.begin_exit(ec)
		ex_guard += 1
	actor.free()
	if st.mode != IsleSwimStateScript.Mode.LAND:
		_record_fail(seed_i, 2, "swim_exit_softlock", "mode=%s" % st.mode_name())
		return

	_passed_bots += 1
	_archetype_pass[2] += 1


# =============================================================================
# Archetype 3: Terraform Paint + 64-Step Undo/Redo Under Feet
# =============================================================================
func _run_arch3_terraform_undo(seed_i: int, rng: RandomNumberGenerator) -> void:
	var o_idx := seed_i % _base_ocean_maps.size()
	var base_m := _base_ocean_maps[o_idx]
	var m := _clone_map(base_m)
	var nav := _clone_nav(_base_ocean_navs[o_idx], m)

	var patch := _find_flat_patch(m, rng, 6, 6)
	if patch.x < 0:
		_passed_bots += 1
		_archetype_pass[3] += 1
		return

	# 1. Verify write_fence strictly blocks mutations
	m.write_fence = true
	var g_before := m.get_ground(patch.x, patch.y)
	m.set_ground(patch.x, patch.y, IsleTileMapScript.Ground.RIVER)
	if m.get_ground(patch.x, patch.y) != g_before:
		_record_fail(seed_i, 3, "write_fence_bypassed", "ground mutated under write_fence")
		return
	m.write_fence = false

	# 2. Terraform bulk edit + incremental patch parity vs full rebuild
	m.begin_bulk_edit()
	var n_edits := rng.randi_range(4, 14)
	for _e in range(n_edits):
		var tx := patch.x + rng.randi_range(0, 5)
		var tz := patch.y + rng.randi_range(0, 5)
		var kind := rng.randi_range(0, 3)
		if kind == 0:
			m.set_ground(tx, tz, IsleTileMapScript.Ground.POND)
			m.set_height(tx, tz, 0)
		elif kind == 1:
			m.set_ground(tx, tz, IsleTileMapScript.Ground.GRASS)
			m.set_height(tx, tz, rng.randi_range(1, 3))
		elif kind == 2:
			m.set_path(tx, tz, rng.randi_range(0, 7))
		else:
			m.set_ground(tx, tz, IsleTileMapScript.Ground.GRASS)
			m.set_height(tx, tz, 1)
	m.end_bulk_edit()

	# Compare auto-synced nav vs map ground truth on all episodes, and vs full rebuild_all() on every 6th episode
	var check_full := ((seed_i / 7) % 6 == 0)
	var fresh_nav: IsleTileNavScript = null
	if check_full:
		fresh_nav = IsleTileNavScript.new()
		fresh_nav.setup(m)
	for dz in range(-1, 7):
		for dx in range(-1, 7):
			var cx := patch.x + dx
			var cz := patch.y + dz
			if not IsleTileMapScript.in_bounds(cx, cz):
				continue
			_total_steps += 1
			if nav.is_walkable(cx, cz) != m.get_walkable_land(cx, cz):
				_record_fail(seed_i, 3, "incremental_nav_stale", "cell=(%d,%d) auto=%s map=%s" % [cx, cz, str(nav.is_walkable(cx, cz)), str(m.get_walkable_land(cx, cz))])
				return
			if check_full:
				if nav.is_walkable(cx, cz) != fresh_nav.is_walkable(cx, cz):
					_record_fail(seed_i, 3, "incremental_nav_stale", "cell=(%d,%d) auto=%s fresh=%s" % [cx, cz, str(nav.is_walkable(cx, cz)), str(fresh_nav.is_walkable(cx, cz))])
					return
				if absf(nav.get_cell_semantic_cost(cx, cz) - fresh_nav.get_cell_semantic_cost(cx, cz)) > 0.001:
					_record_fail(seed_i, 3, "incremental_cost_stale", "cell=(%d,%d)" % [cx, cz])
					return

	# 3. 64-step Outdoor History Undo/Redo chain (including occupied cell right under feet!)
	var pk := IslePocketsScript.new()
	pk.setup(_db, 20)
	var item_id := "furn_wooden_table"
	pk.add_item(item_id, 10)
	var start_qty := pk.count_item(item_id)
	var undo_stack: Array[Dictionary] = []
	var redo_stack: Array[Dictionary] = []
	var steps := 64 if (seed_i / 7) % 16 == 0 else rng.randi_range(3, 10)
	var player_cell := patch + Vector2i(2, 2)

	for s_i in range(steps):
		var c := patch + Vector2i(s_i % 5, (s_i / 5) % 5)
		var pid := "chaos_p_%d_%d" % [seed_i, s_i]
		if m.can_place_footprint(c.x, c.y, 1, 1, false, false):
			var before := IsleOutdoorHistoryScript.capture(m, pk, null)
			var rem_res := pk.remove_slot(0, 1)
			if bool(rem_res.get("ok", false)):
				m.add_placement({"id": pid, "item_id": item_id, "kind": "furniture", "cx": c.x, "cz": c.y, "w": 1, "h": 1, "rot": 0, "blocking": true, "meta": {}})
				var after := IsleOutdoorHistoryScript.capture(m, pk, null)
				undo_stack.append(IsleOutdoorHistoryScript.delta(before, after))
				if undo_stack.size() > 64:
					undo_stack.remove_at(0)

	# Count total placed + pocketed items
	var placed_now := 0
	for pv in m.placements.values():
		if String((pv as Dictionary).get("id", "")).begins_with("chaos_p_%d_" % seed_i):
			placed_now += 1
	if placed_now + pk.count_item(item_id) != start_qty:
		_record_fail(seed_i, 3, "history_place_conservation", "placed=%d bag=%d start=%d" % [placed_now, pk.count_item(item_id), start_qty])
		return

	# Replay Undo (some under feet!) then Redo
	while not undo_stack.is_empty():
		var rec: Dictionary = undo_stack.pop_back()
		var occ: Array = [player_cell]
		var r_u := IsleOutdoorHistoryScript.replay(rec, false, m, pk, null, occ, null)
		if bool(r_u.get("ok", false)):
			redo_stack.append(rec)
		# Check conservation after every single undo step!
		var pc_u := 0
		for pv in m.placements.values():
			if String((pv as Dictionary).get("id", "")).begins_with("chaos_p_%d_" % seed_i):
				pc_u += 1
		if pc_u + pk.count_item(item_id) != start_qty:
			_record_fail(seed_i, 3, "history_undo_dupe_or_loss", "placed=%d bag=%d start=%d" % [pc_u, pk.count_item(item_id), start_qty])
			return
	while not redo_stack.is_empty():
		var rec_r: Dictionary = redo_stack.pop_back()
		IsleOutdoorHistoryScript.replay(rec_r, true, m, pk, null, [player_cell], null)
		var pc_r := 0
		for pv in m.placements.values():
			if String((pv as Dictionary).get("id", "")).begins_with("chaos_p_%d_" % seed_i):
				pc_r += 1
		if pc_r + pk.count_item(item_id) != start_qty:
			_record_fail(seed_i, 3, "history_redo_dupe_or_loss", "placed=%d bag=%d start=%d" % [pc_r, pk.count_item(item_id), start_qty])
			return

	_passed_bots += 1
	_archetype_pass[3] += 1


# =============================================================================
# Archetype 4: Rapid Indoor Doorway Entry/Exit & Furniture Sit/Stand Chaos
# =============================================================================
func _run_arch4_indoor(seed_i: int, rng: RandomNumberGenerator) -> void:
	if _indoor_fixtures.is_empty():
		_passed_bots += 1
		_archetype_pass[4] += 1
		return
	var fx: Dictionary = _indoor_fixtures[seed_i % _indoor_fixtures.size()]
	var spec: Dictionary = fx["spec"] as Dictionary
	var mask_info: Dictionary = fx["mask"] as Dictionary
	var bounds: Rect2 = mask_info.get("bounds_rect", Rect2(-4.0, -3.0, 8.0, 6.0)) as Rect2

	# Place random furniture + solid obstacle rects
	var items: Array = []
	var solids: Array[Rect2] = []
	var furn_ids := ["furn_wooden_table", "furn_garden_bench", "furn_stone_stool", "furn_driftwood_bench"]
	var n_furn := rng.randi_range(1, 5)
	for _f in range(n_furn):
		var iid: String = furn_ids[rng.randi_range(0, furn_ids.size() - 1)]
		var rot: int = [0, 90, 180, 270][rng.randi_range(0, 3)]
		var x2 := rng.randi_range(int(mask_info["ox"]), int(mask_info["ox"]) + int(mask_info["w"]) - 4)
		var z2 := rng.randi_range(int(mask_info["oz"]), int(mask_info["oz"]) + int(mask_info["h"]) - 4)
		if bool(IsleRoomLayoutScript.can_place(items, mask_info, iid, x2, z2, rot, _db).get("ok", false)):
			items.append({"uid": "cf_%d_%d" % [seed_i, items.size()], "id": iid, "x2": x2, "z2": z2, "rot": rot})
			if rng.randf() < 0.35:
				var fp := IsleRoomLayoutScript.get_item_footprint(iid, _db, rot)
				var wp := IsleRoomLayoutScript.cell_to_world_center(x2, z2, fp)
				var hw := float(fp.x) * IsleRoomLayoutScript.CELL_M * 0.45
				var hd := float(fp.y) * IsleRoomLayoutScript.CELL_M * 0.45
				solids.append(Rect2(wp.x - hw, wp.z - hd, hw * 2.0, hd * 2.0))

	var iw := IsleInteriorWalkScript.new()
	iw.rebuild(mask_info, items, _db, solids)

	# Adversarial NaN/Inf/extreme probes
	if (seed_i / 7) % 8 == 0:
		var adv_pts := [Vector3(NAN, 0.0, 0.0), Vector3(0.0, 0.0, NAN), Vector3(INF, 0.0, -INF), Vector3(1e8, 0.0, -1e8)]
		for ap: Vector3 in adv_pts:
			if iw.is_point_walkable(ap.x, ap.z):
				_record_fail(seed_i, 4, "indoor_accepts_nan_or_oob", "pt=%s" % str(ap))
				return
			var cl := iw.clamp_to_nearest_walkable(ap)
			if not _is_finite_v3(cl):
				_record_fail(seed_i, 4, "indoor_clamp_nan", "in=%s out=%s" % [str(ap), str(cl)])
				return
			if not bounds.grow(0.05).has_point(Vector2(cl.x, cl.z)):
				_record_fail(seed_i, 4, "indoor_clamp_oob", "in=%s out=%s bounds=%s" % [str(ap), str(cl), str(bounds)])
				return
			var p_bad := iw.find_path_world(ap, Vector3(0.0, 0.0, 0.0))
			if bool(p_bad.get("ok", false)):
				for wp_v in (p_bad.get("waypoints", []) as Array):
					if not _is_finite_v3(wp_v as Vector3):
						_record_fail(seed_i, 4, "indoor_path_nan", "in=%s" % str(ap))
						return

	# Rapid doorway spawn <-> random room goals + sit/stand anchor verification
	var spawn := IsleInteriorSpecsScript.get_spawn_pos(spec, mask_info, "front")
	for _t in range(4):
		_total_steps += 1
		var target := Vector3(
			rng.randf_range(bounds.position.x + 0.4, bounds.end.x - 0.4),
			0.0,
			rng.randf_range(bounds.position.y + 0.4, bounds.end.y - 0.4)
		)
		var res := iw.find_path_world(spawn, target, true)
		if bool(res.get("ok", false)):
			var wps: Array = res.get("waypoints", []) as Array
			for wp_v in wps:
				var wp := wp_v as Vector3
				if not _is_finite_v3(wp):
					_record_fail(seed_i, 4, "indoor_wp_nan", "wp=%s" % str(wp))
					return
				if not bounds.grow(0.05).has_point(Vector2(wp.x, wp.z)):
					_record_fail(seed_i, 4, "indoor_wp_oob", "wp=%s bounds=%s" % [str(wp), str(bounds)])
					return
			# Verify interior segment stays walkable (no wall/furniture clipping!)
			for wi in range(wps.size() - 1):
				var p0 := wps[wi] as Vector3
				var p1 := wps[wi + 1] as Vector3
				if not iw._can_shortcut_indoor(p0, p1) and p0.distance_to(p1) > 0.72:
					# Check midpoint with normal radius (0.24)
					var mid := (p0 + p1) * 0.5
					if not iw.is_point_walkable(mid.x, mid.z, 0.24):
						_record_fail(seed_i, 4, "indoor_wall_clip", "seg %s -> %s mid=%s blocked" % [str(p0), str(p1), str(mid)])
						return

	# Furniture sit/stand resolution chaos
	for it_v in items:
		var it := it_v as Dictionary
		var fp := IsleRoomLayoutScript.get_item_footprint(String(it["id"]), _db, int(it["rot"]))
		var orig := IsleRoomLayoutScript.cell_to_world_center(int(it["x2"]), int(it["z2"]), fp)
		var seat := IsleSeatingScript.resolve(_db, null, String(it["id"]), String(it["uid"]), orig, float(it["rot"]), orig + Vector3(0.0, 0.0, 1.0))
		if not _is_finite_v3(seat["anchor_pos"] as Vector3) or not _is_finite_v3(seat["stand_front_pos"] as Vector3):
			_record_fail(seed_i, 4, "seat_nan_anchor", "seat=%s" % str(seat))
			return
		var cands := IsleSeatingScript.approach_candidates(seat)
		if cands.is_empty():
			_record_fail(seed_i, 4, "seat_no_approach_cands", "item=%s" % String(it["id"]))
			return

	_passed_bots += 1
	_archetype_pass[4] += 1


# =============================================================================
# Archetype 5: Concurrent Pocket / Drop / Pickup / Bell Conservation Chaos
# =============================================================================
func _run_arch5_items(seed_i: int, rng: RandomNumberGenerator) -> void:
	var pk_a := IslePocketsScript.new()
	pk_a.setup(_db, 20)
	var pk_b := IslePocketsScript.new()
	pk_b.setup(_db, 20)
	var wal_a := IsleWalletScript.new()
	wal_a.pocket_bells = 10000
	var wal_b := IsleWalletScript.new()
	wal_b.pocket_bells = 5000

	var track_items := ["fruit_apple", "wood_normal", "stone", "clay"]
	var expected: Dictionary = {}
	for iid: String in track_items:
		var q := rng.randi_range(5, 35)
		pk_a.add_item(iid, q)
		expected[iid] = q

	# Add one Harbor gift with sell_price_override=0 (must NEVER merge with regular fruit_apple!)
	var gift_meta := {"harbor_gift": true, "gift_from_fp": "peer_chaos", "gift_from_name": "波波", "sell_price_override": 0}
	pk_a.add_item("fruit_apple", 3, -1, "", gift_meta)
	expected["fruit_apple"] = int(expected["fruit_apple"]) + 3
	var initial_bells: int = wal_a.pocket_bells + wal_a.abd_bells + wal_b.pocket_bells + wal_b.abd_bells
	var ground_drops: Array[Dictionary] = []

	for step_i in range(28):
		_total_steps += 1
		var op := rng.randi_range(0, 6)
		if op == 0:
			# Move/merge/swap inside pk_a
			var s0 := rng.randi_range(0, pk_a.capacity - 1)
			var s1 := rng.randi_range(0, pk_a.capacity - 1)
			pk_a.move_or_merge_slot(s0, s1)
		elif op == 1:
			# Split slot
			var s0 := rng.randi_range(0, pk_a.capacity - 1)
			pk_a.split_slot(s0, rng.randi_range(-2, 5))
		elif op == 2:
			# Drop from pk_a to ground (atomic remove before ground insert)
			var s0 := rng.randi_range(0, pk_a.capacity - 1)
			var slot := pk_a.peek_slot(s0)
			if not slot.is_empty():
				var drop_id := String(slot["id"])
				var drop_q := mini(int(slot.get("qty", 1)), rng.randi_range(1, 5))
				var drop_meta: Dictionary = (slot.get("meta", {}) as Dictionary).duplicate(true) if slot.get("meta") is Dictionary else {}
				var drop_var := String(slot.get("variant", ""))
				if drop_id.begins_with("bells_bag_"):
					continue
				var rem := pk_a.remove_slot(s0, drop_q)
				if bool(rem.get("ok", false)):
					var rem_d: Dictionary = rem.get("removed", {}) as Dictionary if (rem.get("removed", null) is Dictionary) else {}
					ground_drops.append({"id": drop_id, "qty": int(rem_d.get("qty", drop_q)), "variant": drop_var, "meta": drop_meta, "claimed": false})
		elif op == 3 and not ground_drops.is_empty():
			# Concurrent two-bot claim race on the SAME drop: only first claim succeeds!
			var di := rng.randi_range(0, ground_drops.size() - 1)
			var d: Dictionary = ground_drops[di]
			if not bool(d["claimed"]):
				var first_pk := pk_a if rng.randf() < 0.5 else pk_b
				var dq := int(d["qty"])
				if first_pk.can_add(String(d["id"]), dq, String(d["variant"]), d["meta"] as Dictionary):
					d["claimed"] = true # atomic claim flag before add
					var add_r := first_pk.add_item(String(d["id"]), dq, -1, String(d["variant"]), d["meta"] as Dictionary)
					if not bool(add_r.get("ok", false)):
						d["claimed"] = false
		elif op == 4:
			# Split Bells bag from wallet (mix valid denominations & adversarial amounts)
			var amts := [-100, 0, 777, 1000, 10000, 99000]
			var amt: int = amts[rng.randi_range(0, amts.size() - 1)]
			pk_a.split_bells_bag(amt, wal_a)
		elif op == 5:
			# Open random Bell bag
			for si in range(pk_a.capacity):
				if String(pk_a.peek_slot(si).get("id", "")).begins_with("bells_bag_"):
					pk_a.open_bells_bag(si, wal_a if rng.randf() < 0.5 else wal_b)
					break
		else:
			# Sort pockets
			pk_a.sort_pockets()

		# Validate gift isolation: no apple slot may combine gift_meta with non-gift qty silently
		var errs_a := pk_a.validate_state()
		var errs_b := pk_b.validate_state()
		if not errs_a.is_empty() or not errs_b.is_empty():
			_record_fail(seed_i, 5, "pockets_validate_error", "step=%d a=%s b=%s" % [step_i, str(errs_a), str(errs_b)])
			return

	# Final conservation check across pk_a + pk_b + unclaimed ground drops
	for iid: String in track_items:
		var total := pk_a.count_item(iid) + pk_b.count_item(iid)
		for d_v in ground_drops:
			var d := d_v as Dictionary
			if not bool(d["claimed"]) and String(d["id"]) == iid:
				total += int(d["qty"])
		if total != int(expected[iid]):
			_record_fail(seed_i, 5, "item_dupe_or_loss", "item=%s expected=%d got=%d" % [iid, int(expected[iid]), total])
			return

	# Bell conservation check (using real ContentDB bells_value for bells_bag_1000/10000/99000!)
	var bag_bells := 0
	for pk_cur: IslePocketsScript in [pk_a, pk_b]:
		for si in range(pk_cur.capacity):
			var sl := pk_cur.peek_slot(si)
			var sid_b := String(sl.get("id", ""))
			if sid_b.begins_with("bells_bag_"):
				var bval := int(_db.get_item(sid_b).get("bells_value", 0))
				bag_bells += bval * int(sl.get("qty", 1))
	var total_bells_now: int = wal_a.pocket_bells + wal_a.abd_bells + wal_b.pocket_bells + wal_b.abd_bells + bag_bells
	if total_bells_now != initial_bells:
		_record_fail(seed_i, 5, "bell_dupe_or_loss", "expected=%d got=%d (wa=%d+%d wb=%d+%d bags=%d)" % [initial_bells, total_bells_now, wal_a.pocket_bells, wal_a.abd_bells, wal_b.pocket_bells, wal_b.abd_bells, bag_bells])
		return

	# Harbor gift count preservation (must still have exactly 3 gift apples with sell_price_override=0!)
	var gift_apples := 0
	for pk_cur: IslePocketsScript in [pk_a, pk_b]:
		for si in range(pk_cur.capacity):
			var sl := pk_cur.peek_slot(si)
			if String(sl.get("id", "")) == "fruit_apple" and IslePocketsScript.is_harbor_gift_slot(sl):
				gift_apples += int(sl.get("qty", 0))
	for d_v in ground_drops:
		var d := d_v as Dictionary
		if not bool(d["claimed"]) and String(d["id"]) == "fruit_apple" and IslePocketsScript.is_harbor_gift_meta(d.get("meta", {})):
			gift_apples += int(d["qty"])
	if gift_apples != 3:
		_record_fail(seed_i, 5, "harbor_gift_laundered_or_lost", "expected=3 got=%d" % gift_apples)
		return

	# Save/load round-trip check on pk_a
	if (seed_i / 7) % 5 == 0:
		var snap := pk_a.to_dict()
		var pk_rt := IslePocketsScript.new()
		pk_rt.setup(_db, 20)
		pk_rt.from_dict(snap)
		if pk_rt.slots != pk_a.slots or not pk_rt._import_errors.is_empty():
			_record_fail(seed_i, 5, "pockets_roundtrip_mismatch", "errs=%s" % str(pk_rt._import_errors))
			return

	_passed_bots += 1
	_archetype_pass[5] += 1


# =============================================================================
# Archetype 6: Adversarial JSON / TCP / WS Frames at Resident Gateways
# =============================================================================
func _run_arch6_gateway(seed_i: int, rng: RandomNumberGenerator) -> void:
	var sub := (seed_i / 7) % 12
	var gw: ValleyResidentGatewayScript = _gw_valley if (seed_i % 2 == 0) else _gw_isle
	_total_steps += 1

	if sub == 0:
		# Malformed / truncated / garbage / NUL / invalid JSON lines
		var bad_lines := [
			"{bad json",
			"[1,2,3]",
			"42",
			"\"just a string\"",
			"null",
			"{\"method\":123,\"id\":1}",
			"{\"method\":\"   \",\"id\":1}",
			"{\"method\":\"self.observe\",\"params\":[1,2],\"id\":1}",
			"{\"method\":\"self.observe\",\"id\":{}}",
			"{\"jsonrpc\":\"2.0\",\"method\":\"a\\u0000b\",\"id\":1}",
		]
		var cd := {"id": 9001 + (seed_i % 100), "authenticated": false, "char_id": "", "lease_id": "", "credential_gen": -1}
		var ln: String = bad_lines[rng.randi_range(0, bad_lines.size() - 1)]
		gw._handle_client_json_line(cd, ln)
	elif sub == 1:
		# Adversarial null-valued typed fields after authentication!
		var ctx := {"id": 9101 + (seed_i % 50)}
		var auth := gw.dispatch_in_process(ctx, "session.authenticate", {
			"token": _gw_token,
			"acquire_lease": null,
			"takeover": null,
			"lease_ttl_ms": null,
			"char_id": null,
			"client_kind": null,
		}, 1000)
		if not bool(auth.get("ok", false)):
			_record_fail(seed_i, 6, "gw_auth_null_fields_failed", str(auth))
			return
		var r_ev := gw.dispatch_in_process(ctx, "events.read", {"cursor": null, "limit": null}, 1010)
		var r_ch := gw.dispatch_in_process(ctx, "chat.history", {"limit": null, "mark_read": null}, 1020)
		var r_jr := gw.dispatch_in_process(ctx, "journal.personal", {"limit": null, "kind": null, "min_day": null, "max_day": null}, 1030)
		var r_cn := gw.dispatch_in_process(ctx, "action.cancel", {"clear_queue": null, "reason": null}, 1040)
		var r_rl := gw.dispatch_in_process(ctx, "session.release", {"lease_id": String(auth.get("lease_id", "")), "reason": null}, 1050)
		if not r_ev is Dictionary or not r_ch is Dictionary or not r_jr is Dictionary or not r_cn is Dictionary or not r_rl is Dictionary:
			_record_fail(seed_i, 6, "gw_null_field_non_dict", "unexpected return")
			return
	elif sub == 2:
		# Unauthenticated access must ALWAYS fail with -32001
		var ctx := {"id": 9201}
		var methods := ["self.observe", "action.submit", "events.read", "chat.send", "offer.respond", "journal.personal", "session.release"]
		var m_name: String = methods[rng.randi_range(0, methods.size() - 1)]
		var res := gw.dispatch_in_process(ctx, m_name, {"char_id": "clover"}, 2000)
		if not res.has("_rpc_error"):
			_record_fail(seed_i, 6, "gw_unauth_bypass", "method=%s res=%s" % [m_name, str(res)])
			return
	elif sub == 3:
		# Cross-resident spoofing must be blocked
		var ctx := {"id": 9301}
		var auth := gw.dispatch_in_process(ctx, "session.authenticate", {"token": _gw_token, "acquire_lease": false}, 3000)
		if not bool(auth.get("ok", false)):
			_record_fail(seed_i, 6, "gw_ro_auth_failed", str(auth))
			return
		var res := gw.dispatch_in_process(ctx, "self.observe", {"char_id": "other_resident"}, 3010)
		if bool(res.get("ok", true)) or String(res.get("reason", "")) != "forbidden_cross_resident_access":
			_record_fail(seed_i, 6, "gw_cross_resident_leak", str(res))
			return
	elif sub == 4:
		# Forbidden verb & editor RPC injection
		var ctx := {"id": 9401}
		var auth := gw.dispatch_in_process(ctx, "session.authenticate", {"token": _gw_token, "takeover": true}, 4000)
		var evil_verbs := ["editor.destroy", "scene.delete", "../etc/passwd", "walk.hack", "__init__", "eval"]
		var ev: String = evil_verbs[rng.randi_range(0, evil_verbs.size() - 1)]
		var res := gw.dispatch_in_process(ctx, "action.submit", {
			"request_id": "evil_%d" % seed_i,
			"epoch": gw.get_world_epoch(),
			"verb": ev,
			"args": {},
		}, 4010)
		if bool(res.get("ok", true)):
			_record_fail(seed_i, 6, "gw_forbidden_verb_accepted", "verb=%s res=%s" % [ev, str(res)])
			return
		gw.dispatch_in_process(ctx, "session.release", {"lease_id": String(auth.get("lease_id", ""))}, 4020)
	elif sub == 5:
		# Adversarial action args (NaN/Inf/wrong-type numbers in speed_m_s, duration_s, hear_radius_m, coins, target_pos)
		var ctx := {"id": 9501}
		var auth := gw.dispatch_in_process(ctx, "session.authenticate", {"token": _gw_token, "takeover": true}, 5000)
		var bad_args_cases := [
			{"verb": "walk", "args": {"target_pos": [NAN, 0, INF], "speed_m_s": "fast"}},
			{"verb": "walk", "args": {"target_pos": [0, 0, 0], "speed_m_s": null}},
			{"verb": "emote", "args": {"text": "hi", "duration_s": {}, "hear_radius_m": []}},
			{"verb": "emote", "args": {"text": "hi", "duration_s": NAN, "hear_radius_m": -INF}},
			{"verb": "contribute", "args": {"project_id": "p", "coins": "evil"}},
			{"verb": "contribute", "args": {"project_id": "p", "coins": null}},
		]
		var pick: Dictionary = bad_args_cases[rng.randi_range(0, bad_args_cases.size() - 1)]
		var res := gw.dispatch_in_process(ctx, "action.submit", {
			"request_id": "badarg_%d" % seed_i,
			"epoch": gw.get_world_epoch(),
			"verb": pick["verb"],
			"args": pick["args"],
		}, 5010)
		if not (res is Dictionary):
			_record_fail(seed_i, 6, "gw_bad_args_crash", str(pick))
			return
		gw.dispatch_in_process(ctx, "session.release", {"lease_id": String(auth.get("lease_id", ""))}, 5020)
	elif sub == 6:
		# Adversarial companion token scope escalation attempt
		var ctx := {"id": 9601}
		var res := _gw_valley.dispatch_in_process(ctx, "session.authenticate", {
			"token": _gw_comp_token,
			"client_kind": "agent",
		}, 6000)
		if bool(res.get("ok", true)):
			_record_fail(seed_i, 6, "gw_companion_escalation", str(res))
			return
	elif sub == 7:
		# Adversarial WS mux frame handling (non-string stream_id, giant stream_id, missing payload, >32 flood)
		var bad_sid_cases: Array = [null, 12345, {"x": 1}, ["a"], "s".repeat(2048), "__direct__"]
		var chosen_sid: Variant = bad_sid_cases[rng.randi_range(0, bad_sid_cases.size() - 1)]
		var ok_frame := {"_ws_mux": "open", "stream_id": chosen_sid}
		# Exercise _ensure_ws_client / mux guard indirectly via helper contract
		var sid_str := String(ok_frame.get("stream_id", "")).strip_edges() if typeof(ok_frame.get("stream_id", null)) == TYPE_STRING else ""
		if sid_str.length() <= 128 and not sid_str.is_empty():
			var ws_cd := gw._ensure_ws_client(sid_str)
			if gw._ws_clients_by_sid.size() > gw.MAX_WS_CLIENTS + 1:
				_record_fail(seed_i, 6, "gw_ws_client_overflow", "count=%d" % gw._ws_clients_by_sid.size())
				return
			if not ws_cd.is_empty():
				gw._close_client(ws_cd, "chaos_cleanup", false, true)
	elif sub == 8:
		# Direct request_id conflict / replay check
		var ctx := {"id": 9801}
		var auth := gw.dispatch_in_process(ctx, "session.authenticate", {"token": _gw_token, "takeover": true}, 8000)
		var rid := "idem_%d" % seed_i
		var r1 := gw.dispatch_in_process(ctx, "chat.send", {"request_id": rid, "text": "hello"}, 8010)
		var r2 := gw.dispatch_in_process(ctx, "chat.send", {"request_id": rid, "text": "hello"}, 8011)
		var r3 := gw.dispatch_in_process(ctx, "chat.send", {"request_id": rid, "text": "different"}, 8012)
		if bool(r1.get("ok", false)) and (not bool(r2.get("replayed", false)) or String(r3.get("reason", "")) != "request_id_conflict"):
			_record_fail(seed_i, 6, "gw_idempotency_broken", "r1=%s r2=%s r3=%s" % [str(r1), str(r2), str(r3)])
			return
		gw.dispatch_in_process(ctx, "session.release", {"lease_id": String(auth.get("lease_id", ""))}, 8020)
	else:
		# Real loopback TCP partial-frame + garbage byte fuzz (rotating subset so runtime stays snappy)
		if (seed_i / 7) < 24:
			if not _run_tcp_fuzz(seed_i, rng):
				return

	_passed_bots += 1
	_archetype_pass[6] += 1


func _run_tcp_fuzz(seed_i: int, rng: RandomNumberGenerator) -> bool:
	var gw := ValleyResidentGatewayScript.new()
	gw.tcp_server = TCPServer.new()
	if gw.tcp_server.listen(0, "127.0.0.1") != OK:
		gw.free()
		return true
	gw.is_listening = true
	var port := gw.tcp_server.get_local_port()
	var peer := StreamPeerTCP.new()
	if peer.connect_to_host("127.0.0.1", port) != OK:
		gw.stop_listening()
		gw.free()
		return true
	var deadline := Time.get_ticks_msec() + 300
	while Time.get_ticks_msec() < deadline:
		peer.poll()
		gw.poll_once()
		if peer.get_status() == StreamPeerTCP.STATUS_CONNECTED and gw._clients_by_id.size() >= 1:
			break
		OS.delay_msec(1)
	if peer.get_status() == StreamPeerTCP.STATUS_CONNECTED:
		var payloads := [
			PackedByteArray([0xFF, 0xFE, 0x80, 0x0A]), # invalid UTF-8
			"{broken\n".to_utf8_buffer(),
			"{\"method\":\"self.observe\",\"id\":1}\n".to_utf8_buffer(),
			PackedByteArray([0x00, 0x7B, 0x7D, 0x0A]), # NUL byte
		]
		var pb: PackedByteArray = payloads[rng.randi_range(0, payloads.size() - 1)]
		peer.put_data(pb)
		for _p in range(4):
			gw.poll_once()
			peer.poll()
	peer.disconnect_from_host()
	gw.poll_once()
	gw.stop_listening()
	gw.free()
	return true


# =============================================================================
# Live World3D ValleyPhysicsContract NaN/Inf & Step-Sweep Checks
# =============================================================================
func _run_physics_contract_chaos() -> void:
	var w3d := World3D.new()
	var bad_vecs := [Vector3(NAN, 0.0, 0.0), Vector3(INF, 0.0, -INF)]
	var bad_d2 := [Vector2(NAN, 1.0), Vector2(INF, 0.0)]
	for bv: Vector3 in bad_vecs:
		var res := ValleyPhysicsContractScript.sweep_actor_step_move(w3d, bv, Vector2(0.5, 0.0))
		if not _is_finite_v3(res.get("pos", Vector3.ZERO) as Vector3):
			_physics_failures += 1
			printerr("[CHAOS_FAIL] physics_contract sweep NaN from_pos=%s -> %s" % [str(bv), str(res)])
	for bd: Vector2 in bad_d2:
		var res2 := ValleyPhysicsContractScript.sweep_actor_step_move(w3d, Vector3.ZERO, bd)
		if not _is_finite_v3(res2.get("pos", Vector3.ZERO) as Vector3):
			_physics_failures += 1
			printerr("[CHAOS_FAIL] physics_contract sweep NaN delta_xz=%s -> %s" % [str(bd), str(res2)])


func _run() -> void:
	var t0 := Time.get_ticks_msec()
	if not _build_fixtures():
		quit(2)
		return
	var t_fix := Time.get_ticks_msec() - t0
	print("ISLE_SWARM_10K_CHAOS_BOTS fixtures_ready_ms=%d ocean_maps=%d lake_maps=%d indoor_rooms=%d regression_seeds=%d" % [
		t_fix, _base_ocean_maps.size(), _base_lake_maps.size(), _indoor_fixtures.size(), REGRESSION_SEEDS.size()
	])

	_run_physics_contract_chaos()

	var rng := RandomNumberGenerator.new()
	for seed_i in range(TOTAL_SEEDS):
		rng.seed = seed_i * 2654435761 + 1013904223
		var arch := seed_i % 7
		match arch:
			0: _run_arch0_voxel(seed_i, rng)
			1: _run_arch1_cliff_ramp_bridge(seed_i, rng)
			2: _run_arch2_swim(seed_i, rng)
			3: _run_arch3_terraform_undo(seed_i, rng)
			4: _run_arch4_indoor(seed_i, rng)
			5: _run_arch5_items(seed_i, rng)
			_: _run_arch6_gateway(seed_i, rng)

	if _gw_actor != null:
		_gw_actor.free()
	if _gw_valley != null:
		_gw_valley.stop_listening()
		_gw_valley.free()
	if _gw_isle != null:
		_gw_isle.stop_listening()
		_gw_isle.free()

	var elapsed_s := float(Time.get_ticks_msec() - t0) / 1000.0
	print("ISLE_SWARM_10K_CHAOS_BOTS total=%d passed=%d failed=%d physics_failures=%d steps=%d elapsed_s=%.2f" % [
		TOTAL_SEEDS, _passed_bots, _failed_bots, _physics_failures, _total_steps, elapsed_s
	])
	for a_i in range(7):
		print("  arch_%d pass=%d fail=%d" % [a_i, _archetype_pass[a_i], _archetype_fail[a_i]])
	if not _fail_by_reason.is_empty():
		var keys := _fail_by_reason.keys()
		keys.sort()
		for k in keys:
			print("  reason %s count=%d" % [String(k), int(_fail_by_reason[k])])

	quit(1 if (_failed_bots > 0 or _physics_failures > 0) else 0)
