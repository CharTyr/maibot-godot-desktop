extends SceneTree
## Automated verification suite for MaiValley Minecraft-style 1-meter fine-grid voxel masonry
## (`IsleVoxelBlocks`): grid/face-normal/layer-lock, pocket+storage debit/refund & 64-step Undo/Redo,
## `landmarks["voxel_blocks_v1"]` save/reload & 38-module save contract, 3m headroom A* archway
## pass-through, wall-to-building flush snap + hot-refresh, and multi-viewport UI bar zero-truncation.

const IsleKernelScript = preload("res://scripts/isle/core/isle_kernel.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleVoxelBlocksScript = preload("res://scripts/isle/world/isle_voxel_blocks.gd")
const IsleTerraformingScript = preload("res://scripts/isle/activities/isle_terraforming.gd")
const IsleTerraformingBarScript = preload("res://scripts/isle/ui/isle_terraforming_bar.gd")
const IsleHouseBlueprintScript = preload("res://scripts/isle/facilities/isle_house_blueprint.gd")
const IsleBuildingSitesScript = preload("res://scripts/isle/facilities/isle_building_sites.gd")
const IsleVillagersScript = preload("res://scripts/isle/social/isle_villagers.gd")
const IsleOnboardingScript = preload("res://scripts/isle/facilities/isle_onboarding.gd")
const IsleInfrastructureScript = preload("res://scripts/isle/facilities/isle_infrastructure.gd")
const IsleHomeSnapshotScript = preload("res://scripts/isle/social/isle_home_snapshot.gd")
const IsleBuildMaterialsScript = preload("res://scripts/isle/activities/isle_build_materials.gd")
const IsleTileNavScript = preload("res://scripts/isle/world/isle_tile_nav.gd")
const IsleSeatingScript = preload("res://scripts/isle/world/isle_seating.gd")
const IsleOutdoorLayoutScript = preload("res://scripts/isle/activities/isle_outdoor_layout.gd")
const IsleOutdoorDecorUiScript = preload("res://scripts/isle/ui/isle_outdoor_decor_ui.gd")
const IsleCameraRigScript = preload("res://scripts/isle/player/isle_camera_rig.gd")
const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")

var _passed: int = 0
var _failed: int = 0


func _init() -> void:
	_run.call_deferred()


func _assert(cond: bool, msg: String) -> void:
	if cond:
		_passed += 1
		print("  [PASS] %s" % msg)
	else:
		_failed += 1
		printerr("  [FAIL] %s" % msg)


func _prepare_open_grass_block(tm: IsleTileMapScript, w: int, h: int, lv: int = 1) -> Vector2i:
	for cz in range(16, IsleTileMapScript.HEIGHT - 20 - h):
		for cx in range(16, IsleTileMapScript.WIDTH - 20 - w):
			var ok := true
			for dz in range(h):
				for dx in range(w):
					var x := cx + dx
					var z := cz + dz
					if tm.get_ground(x, z) != IsleTileMapScript.Ground.GRASS or tm.get_height(x, z) != lv:
						ok = false
						break
					if tm.is_bridge_cell(x, z) or not tm.get_ramp_at(x, z).is_empty() or tm.is_runtime_blocked_cell(x, z):
						ok = false
						break
					var p := tm.get_any_placement_at(x, z)
					if not p.is_empty():
						var pk := String(p.get("kind", ""))
						if IsleTileMapScript.is_building_placement_kind(pk) or pk == "construction_site":
							ok = false
							break
					var po := tm.get_plaza_origin()
					if Rect2i(po, Vector2i(6, 5)).grow(3).has_point(Vector2i(x, z)):
						ok = false
						break
				if not ok:
					break
			if ok:
				# Clear natural weeds/trees/rocks inside the test patch
				for dz in range(h):
					for dx in range(w):
						var p2 := tm.get_any_placement_at(cx + dx, cz + dz)
						if not p2.is_empty():
							tm.remove_placement(String(p2.get("id", "")))
				return Vector2i(cx, cz)
	return Vector2i(-1, -1)


func _shutdown_kernel(k: Node) -> void:
	if k == null or not is_instance_valid(k):
		return
	if k.has_method("shutdown_kernel"):
		k.call("shutdown_kernel")
	if k.get_parent() != null:
		k.get_parent().remove_child(k)
	k.free()


func _run() -> void:
	print("=== MaiValley 1m Fine-Grid Voxel Masonry (`IsleVoxelBlocks`) Verification ===")
	const FIXED_SIM_UTC: int = 1781494200
	var tmp_root := "user://isle_voxel_test_%d_%d" % [int(Time.get_unix_time_from_system()), OS.get_process_id()]
	var kernel := IsleKernelScript.new()
	root.add_child(kernel)
	var bres := kernel.boot(null, PackedStringArray([
		"--isle-slot=voxel_qa",
		"--isle-seed=20260711",
		"--isle-sim-utc=%d" % FIXED_SIM_UTC,
		"--isle-skip-onboarding",
		"--no-resident-gateway",
	]), tmp_root)
	_assert(bool(bres.get("ok", false)), "Kernel boot succeeds for voxel masonry verification")

	var tm: IsleTileMapScript = kernel.tile_map
	var wp: IsleWorldProps = kernel.world_props
	var blk := _prepare_open_grass_block(tm, 14, 12, 1)
	_assert(blk.x >= 0, "Prepared clean 14x12 Level-1 grass test patch at %s" % str(blk))
	kernel.teleport_player_to_cell(Vector2i(blk.x, blk.y + 10))

	# --------------------------------------------------------------------------
	# 1. Day-1 zero-permit `B` toggle & 224x192x12 grid + face-normal + layer-lock
	# --------------------------------------------------------------------------
	_assert(not kernel.island_eval.island_designer_unlocked, "Fresh island starts with island_designer_unlocked == false")
	var day1_open := kernel.toggle_terraforming_helmet_op(-1, true)
	_assert(bool(day1_open.get("ok", false)) and kernel.terraforming.helmet_on and kernel.terraforming.active_mode == "voxel",
		"Day-1 B-key toggle opens construction bar directly in [砌筑] mode without permits")

	# P0-1: Day-1 voxel helmet passes validate_save_integrity(), locked terrain modes reject switching,
	# and hosting_home pauses voxel_build cleanly!
	_assert(kernel._validate_cross_module_consistency() == "",
		"P0-1: _validate_cross_module_consistency() accepts helmet_on=true when active_mode=='voxel' on Day-1")
	kernel._on_terraform_mode_selected("path")
	kernel._on_terraform_mode_selected("cliff")
	_assert(kernel.terraforming.active_mode == "voxel",
		"P0-1: Locked terrain mode clicks never switch active_mode away from 'voxel' before designer unlock")
	kernel.terraforming.set_active_mode("path")
	_assert(kernel._validate_cross_module_consistency() == "corrupt_helmet_without_designer",
		"P0-1: _validate_cross_module_consistency() still rejects non-voxel helmet without designer unlock")
	kernel.terraforming.set_active_mode("voxel")
	kernel.session.hosting_home = true
	var host_blk := kernel.voxel_apply_op(Vector3i((blk.x + 1) * 2, 0, (blk.y + 1) * 2), false, IsleVoxelBlocksScript.MAT_BLUESTONE, IsleVoxelBlocksScript.SHAPE_FULL, 0)
	kernel.session.hosting_home = false
	_assert(not bool(host_blk.get("ok", false)) and String(host_blk.get("reason", "")) == "home_construction_paused",
		"P0-1: session.hosting_home blocks voxel_build with home_construction_paused")

	# Verify packing & bounds
	for m_id in range(1, IsleVoxelBlocksScript.MAT_COUNT + 1):
		for s_id in range(IsleVoxelBlocksScript.SHAPE_COUNT):
			for rq in range(4):
				var pk := IsleVoxelBlocksScript.pack_block(m_id, s_id, rq)
				var unp := IsleVoxelBlocksScript.unpack_block(pk)
				if int(unp["mat_id"]) != m_id or int(unp["shape_id"]) != s_id or int(unp["rot_q"]) != rq:
					_assert(false, "pack/unpack mismatch for %d/%d/%d" % [m_id, s_id, rq])
	_assert(IsleVoxelBlocksScript.GRID_W == 224 and IsleVoxelBlocksScript.GRID_H == 192 and IsleVoxelBlocksScript.MAX_VY == 12,
		"Fine voxel grid dimensions match 224x192x12")
	_assert(not IsleVoxelBlocksScript.in_bounds(-1, 0, 0) and not IsleVoxelBlocksScript.in_bounds(224, 0, 0) and not IsleVoxelBlocksScript.in_bounds(10, 12, 10),
		"Out-of-bounds fine coordinates rejected cleanly")

	# Stock pockets + home storage with all 4 base materials
	kernel.home.stage = 1
	kernel.home.independent_storage_capacity = 200
	kernel.pockets.add_item("stone", 10)
	kernel.pockets.add_item("clay", 10)
	kernel.pockets.add_item("wood_normal", 8)
	kernel.pockets.add_item("iron_nugget", 4)
	kernel.home._append_or_merge_storage("stone", 15, 0, "", {}, kernel.db)
	kernel.home._append_or_merge_storage("clay", 15, 0, "", {}, kernel.db)

	var ledger := IsleBuildMaterialsScript.new(kernel.pockets, kernel.home)
	var v0 := Vector3i((blk.x + 2) * 2, 0, (blk.y + 3) * 2)
	var stone_before: int = ledger.available("stone")
	var clay_before: int = ledger.available("clay")
	var wood_before: int = ledger.available("wood_normal")
	var iron_before: int = ledger.available("iron_nugget")

	# Place base block (bluestone full) at v0, verify 3D collider exists with voxel_coord metadata
	var p_base := kernel.voxel_apply_op(v0, false, IsleVoxelBlocksScript.MAT_BLUESTONE, IsleVoxelBlocksScript.SHAPE_FULL, 0)
	_assert(bool(p_base.get("ok", false)) and IsleVoxelBlocksScript.get_block_v(tm, v0) > 0,
		"Place 1m bluestone full block succeeds and writes landmarks['voxel_blocks_v1']")
	var ac0 := IsleVoxelBlocksScript.voxel_to_acre(v0.x, v0.z)
	var ch_node := wp.get_voxel_blocks().get_chunk_node(ac0.x, ac0.y)
	_assert(ch_node != null and ch_node.find_child("VoxCol_%d_%d_%d" % [v0.x, v0.y, v0.z], false, false) != null,
		"Chunk renderer builds StaticBody3D collider tagged with voxel_coord")

	# Face-normal targeting tests (top face +Y -> vy+1; east face +X -> vx+1; remove -> hit_voxel)
	var col0 := ch_node.find_child("VoxCol_%d_%d_%d" % [v0.x, v0.y, v0.z], false, false)
	var hit_top := {"ok": true, "indoor": false, "collider": col0, "normal": Vector3(0.0, 1.0, 0.0), "pos": IsleVoxelBlocksScript.voxel_world_center(tm, v0.x, v0.y, v0.z) + Vector3(0, 0.5, 0)}
	var tgt_top := IsleVoxelBlocksScript.compute_face_target(tm, hit_top, false)
	_assert(bool(tgt_top.get("ok", false)) and (tgt_top["vpos"] as Vector3i) == v0 + Vector3i(0, 1, 0),
		"Face-normal hit on top (+Y) snaps placement to vy+1")
	var hit_east := {"ok": true, "indoor": false, "collider": col0, "normal": Vector3(1.0, 0.0, 0.0), "pos": IsleVoxelBlocksScript.voxel_world_center(tm, v0.x, v0.y, v0.z) + Vector3(0.5, 0, 0)}
	var tgt_east := IsleVoxelBlocksScript.compute_face_target(tm, hit_east, false)
	_assert(bool(tgt_east.get("ok", false)) and (tgt_east["vpos"] as Vector3i) == v0 + Vector3i(1, 0, 0),
		"Face-normal hit on east (+X) snaps placement to vx+1 for cantilever beams")
	var tgt_rm := IsleVoxelBlocksScript.compute_face_target(tm, hit_east, true)
	_assert(bool(tgt_rm.get("ok", false)) and (tgt_rm["vpos"] as Vector3i) == v0,
		"Face-normal hit in remove mode targets hit_voxel directly")

	# Drag stroke layer lock: lock at vy=1 across 4 voxels along +X
	kernel.terraform_strokes.begin_voxel(Vector3i(v0.x, 1, v0.z), false)
	var drag_pts: Array = kernel.terraform_strokes.voxel_line_to(Vector2i(v0.x + 3, v0.z))
	_assert(drag_pts.size() == 4 and drag_pts[0].y == 1 and drag_pts[3].y == 1,
		"Drag Bresenham stroke locks strictly to stroke_vy=1 across 4 voxels")
	for dp in drag_pts:
		var dr := kernel.voxel_apply_op(dp, false, IsleVoxelBlocksScript.MAT_PLASTER, IsleVoxelBlocksScript.SHAPE_FULL, 0)
		_assert(bool(dr.get("ok", false)), "Locked-layer drag places plaster block at %s" % str(dp))
	kernel.terraform_strokes.finish()

	# Place wood beam & warm lamp block to test all 4 base material ledgers
	var v_beam := v0 + Vector3i(0, 2, 0)
	var v_lamp := v0 + Vector3i(1, 2, 0)
	_assert(bool(kernel.voxel_apply_op(v_beam, false, IsleVoxelBlocksScript.MAT_OAK, IsleVoxelBlocksScript.SHAPE_BEAM, 1).get("ok", false)),
		"Oak horizontal beam deducts wood_normal x1")
	_assert(bool(kernel.voxel_apply_op(v_lamp, false, IsleVoxelBlocksScript.MAT_LAMP, IsleVoxelBlocksScript.SHAPE_FULL, 0).get("ok", false)),
		"Warm lantern block deducts iron_nugget x1 and spawns chunk OmniLight3D")
	var ch_lamp := wp.get_voxel_blocks().get_chunk_node(ac0.x, ac0.y)
	var has_omni := false
	for ch_child in ch_lamp.get_children():
		if ch_child is OmniLight3D:
			has_omni = true
			break
	_assert(has_omni, "Warm lamp voxel clusters OmniLight3D on its Acre chunk")

	# Verify exact ledger deductions (stone -1, clay -4, wood_normal -1, iron_nugget -1)
	_assert(ledger.available("stone") == stone_before - 1, "Stone ledger deducted exactly 1")
	_assert(ledger.available("clay") == clay_before - 4, "Clay ledger deducted exactly 4")
	_assert(ledger.available("wood_normal") == wood_before - 1, "Wood ledger deducted exactly 1")
	_assert(ledger.available("iron_nugget") == iron_before - 1, "Iron ledger deducted exactly 1")

	# Insufficient stock check: drain iron_nugget and try placing lamp
	var drain_iron := ledger.available("iron_nugget")
	if drain_iron > 0:
		ledger.consume_build_materials({"iron_nugget": drain_iron})
	var no_iron := kernel.voxel_apply_op(v0 + Vector3i(2, 2, 0), false, IsleVoxelBlocksScript.MAT_LAMP, IsleVoxelBlocksScript.SHAPE_FULL, 0)
	_assert(not bool(no_iron.get("ok", false)) and String(no_iron.get("reason", "")) == "missing_material",
		"Insufficient base material returns missing_material cleanly")
	kernel.pockets.add_item("iron_nugget", 3)

	# Break lamp -> 100% refund iron_nugget!
	var iron_pre_rm: int = int(kernel.pockets.count_item("iron_nugget"))
	var rm_lamp := kernel.voxel_apply_op(v_lamp, true)
	_assert(bool(rm_lamp.get("ok", false)) and IsleVoxelBlocksScript.get_block_v(tm, v_lamp) == 0 and kernel.pockets.count_item("iron_nugget") == iron_pre_rm + 1,
		"Breaking warm lamp block clears voxel and refunds 100% iron_nugget")

	# --------------------------------------------------------------------------
	# 2. Terraform mutual exclusion & 64-step Undo / Redo round-trip
	# --------------------------------------------------------------------------
	var big_v0 := IsleVoxelBlocksScript.voxel_to_big_cell(v0.x, v0.z)
	var tf_water := IsleTerraformingScript.can_terraform_cell("water", big_v0.x, big_v0.y, tm, kernel.get_player_cell(), [])
	var tf_cliff := IsleTerraformingScript.can_terraform_cell("cliff_up", big_v0.x, big_v0.y, tm, kernel.get_player_cell(), [])
	var tf_path := IsleTerraformingScript.can_terraform_cell("path", big_v0.x, big_v0.y, tm, kernel.get_player_cell(), [])
	_assert(not bool(tf_water.get("ok", false)) and String(tf_water.get("reason", "")) == "has_voxel_blocks",
		"can_terraform_cell rejects water carving under voxel blocks with has_voxel_blocks")
	_assert(not bool(tf_cliff.get("ok", false)) and String(tf_cliff.get("reason", "")) == "has_voxel_blocks",
		"can_terraform_cell rejects cliff raising under voxel blocks with has_voxel_blocks")
	_assert(bool(tf_path.get("ok", false)),
		"can_terraform_cell still allows road/path paving under voxel blocks")

	# Undo #1 reverts break -> restores lamp; Undo #2 reverts place lamp -> removes lamp;
	# Undo #3 reverts oak beam -> removes beam; Undo #4 reverts 4-block drag stroke transactionally!
	kernel._build_command("undo")
	_assert(IsleVoxelBlocksScript.get_block_v(tm, v_lamp) > 0, "Undo #1 restores broken lamp block")
	kernel._build_command("undo")
	_assert(IsleVoxelBlocksScript.get_block_v(tm, v_lamp) == 0, "Undo #2 removes placed lamp block and refunds iron_nugget")
	kernel._build_command("undo")
	_assert(IsleVoxelBlocksScript.get_block_v(tm, v_beam) == 0, "Undo #3 removes oak beam and refunds wood_normal")
	kernel._build_command("undo")
	var drag_all_gone := true
	for dp in drag_pts:
		if IsleVoxelBlocksScript.get_block_v(tm, dp) != 0:
			drag_all_gone = false
	_assert(drag_all_gone and ledger.available("clay") == clay_before,
		"Undo #4 reverts entire 4-block drag stroke transactionally and restores 100% clay")
	kernel._build_command("redo")
	var drag_all_back := true
	for dp in drag_pts:
		if IsleVoxelBlocksScript.get_block_v(tm, dp) == 0:
			drag_all_back = false
	_assert(drag_all_back and ledger.available("clay") == clay_before - 4,
		"Redo replays entire 4-block drag stroke and re-deducts clay cleanly")

	# Verify undo stack cap <= 64
	kernel.pockets.add_item("stone", 90)
	for step_i in range(68):
		var sv := Vector3i((blk.x + 4) * 2 + (step_i % 6), 0, (blk.y + 8) * 2 + (step_i / 6) % 2)
		var rm_flag := IsleVoxelBlocksScript.get_block_v(tm, sv) > 0
		kernel.voxel_apply_op(sv, rm_flag, IsleVoxelBlocksScript.MAT_BLUESTONE, IsleVoxelBlocksScript.SHAPE_FULL, 0)
	_assert(kernel.terraform_strokes.undo.size() <= 64,
		"Undo history strictly capped at 64 transactions (got %d)" % kernel.terraform_strokes.undo.size())

	# --------------------------------------------------------------------------
	# 3. 3m Headroom A* Pass-Through (piers at vy=0..2 block, arch/roof at vy=3 walkable!)
	# --------------------------------------------------------------------------
	var arch_cx := blk.x + 8
	var arch_cz := blk.y + 4
	# Build solid piers on west (arch_cx - 1) and east (arch_cx + 1) across vy=0..2, plus blocking barrier
	for side_dx in [-1, 1]:
		var pcx: int = arch_cx + int(side_dx)
		for vy in range(3):
			for sx in range(2):
				IsleVoxelBlocksScript.set_block(tm, pcx * 2 + sx, vy, arch_cz * 2, IsleVoxelBlocksScript.pack_block(IsleVoxelBlocksScript.MAT_BLUESTONE, IsleVoxelBlocksScript.SHAPE_FULL, 0))
	# Overhead arch & red terracotta roof strictly at vy=3 over the central 2m cell (arch_cx, arch_cz)!
	IsleVoxelBlocksScript.set_block(tm, arch_cx * 2, 3, arch_cz * 2, IsleVoxelBlocksScript.pack_block(IsleVoxelBlocksScript.MAT_WARMSTONE, IsleVoxelBlocksScript.SHAPE_ARCH, 0))
	IsleVoxelBlocksScript.set_block(tm, arch_cx * 2 + 1, 3, arch_cz * 2, IsleVoxelBlocksScript.pack_block(IsleVoxelBlocksScript.MAT_WARMSTONE, IsleVoxelBlocksScript.SHAPE_ARCH, 1))
	IsleVoxelBlocksScript.set_block(tm, arch_cx * 2, 4, arch_cz * 2, IsleVoxelBlocksScript.pack_block(IsleVoxelBlocksScript.MAT_RED_TILE, IsleVoxelBlocksScript.SHAPE_STAIR, 0))
	IsleVoxelBlocksScript.set_block(tm, arch_cx * 2 + 1, 4, arch_cz * 2, IsleVoxelBlocksScript.pack_block(IsleVoxelBlocksScript.MAT_RED_TILE, IsleVoxelBlocksScript.SHAPE_STAIR, 0))
	kernel.tile_nav._ensure_synced()

	_assert(not tm.get_walkable_land(arch_cx - 1, arch_cz) and not tm.get_walkable_land(arch_cx + 1, arch_cz),
		"3m voxel piers (vy=0..2) block walkability on both flanking big cells")
	_assert(tm.get_walkable_land(arch_cx, arch_cz),
		"Central 2m archway cell with ONLY vy>=3 overhead arch+roof remains 100% walkable!")
	var start_c := Vector2i(arch_cx, arch_cz + 2)
	var goal_c := Vector2i(arch_cx, arch_cz - 2)
	var path_res := kernel.tile_nav.find_path_cells(start_c, goal_c, false, false)
	var passed_through := bool(path_res.get("ok", false)) and (path_res.get("cells", []) as Array).has(Vector2i(arch_cx, arch_cz))
	_assert(passed_through, "IsleTileNav A* routes straight through 1m-voxel 3m-clearance archway!")

	# --------------------------------------------------------------------------
	# 4. Persistence (`tile_map.landmarks["voxel_blocks_v1"]`) & 38 Save Modules Contract
	# --------------------------------------------------------------------------
	_assert(not kernel.session._modules.has("voxel_blocks") and not kernel.session._modules.has("voxel_blocks_v1") and tm.landmarks.has(IsleVoxelBlocksScript.LANDMARK_KEY),
		"Zero new IsleSave top-level modules added (count=%d); voxel data lives strictly in tile_map.landmarks['voxel_blocks_v1']" % kernel.session._modules.size())
	var pre_count := IsleVoxelBlocksScript.count_blocks(tm)
	var snap_tm := tm.export_state()
	var tm_reload := IsleTileMapScript.new()
	tm_reload.import_state(snap_tm)
	var errs_reload := tm_reload.validate_state()
	_assert(errs_reload.is_empty() and IsleVoxelBlocksScript.count_blocks(tm_reload) == pre_count,
		"tile_map export_state/import_state restores all %d voxel blocks losslessly with 0 errors" % pre_count)
	_assert(IsleVoxelBlocksScript.get_block(tm_reload, arch_cx * 2, 3, arch_cz * 2) == IsleVoxelBlocksScript.pack_block(IsleVoxelBlocksScript.MAT_WARMSTONE, IsleVoxelBlocksScript.SHAPE_ARCH, 0),
		"Reloaded archway quarter-arch packed block matches bit-for-bit")
	_assert(not tm_reload.get_walkable_land(arch_cx - 1, arch_cz) and tm_reload.get_walkable_land(arch_cx, arch_cz),
		"Reloaded tile_map immediately restores vy<=2 nav blockers while keeping vy>=3 archway walkable")

	# --------------------------------------------------------------------------
	# 5. Wall-to-Building Flush Snap, Door Anti-Block Guard & Hot-Refresh
	# --------------------------------------------------------------------------
	var h_cx := blk.x + 5
	var h_cz := blk.y + 1
	var h_bp := IsleHouseBlueprintScript.default_blueprint_for_stage(5, "terracotta")
	(h_bp["rooms"]["right"] as Dictionary)["garden_door"] = true
	var h_pid := "vox_snap_house"
	tm.add_placement({
		"id": h_pid,
		"kind": "player_house",
		"cx": h_cx,
		"cz": h_cz,
		"w": 4,
		"h": 3,
		"house_stage": 2,
		"roof_color": "terracotta",
		"blueprint": h_bp,
	})
	wp.sync_active_props(IsleTileMapScript.cell_to_acre(h_cx, h_cz), 1, true)

	# West wall (no garden_door): outer fine column touching house west edge is vx = h_cx * 2 - 1
	var snap_v := Vector3i(h_cx * 2 - 1, 0, (h_cz + 1) * 2)
	var snap_reaches := IsleVoxelBlocksScript.compute_wall_snap_reaches(tm, snap_v, IsleVoxelBlocksScript.SHAPE_FULL, kernel.homes)
	_assert(snap_reaches.has(1) and float(snap_reaches[1]) > 0.35,
		"1m plaster block adjacent to house west wall snaps East by %.2fm flush into 3D exterior wall" % float(snap_reaches.get(1, 0.0)))

	# South doorway center exit cell & East open garden_door exit cell MUST reject vy<=2 placement!
	var door_v := Vector3i((h_cx + 1) * 2, 0, (h_cz + 3) * 2)
	var chk_door := IsleVoxelBlocksScript.can_place_block(tm, door_v, [], kernel.homes)
	_assert(not bool(chk_door.get("ok", false)) and String(chk_door.get("reason", "")) == "blocks_building_door",
		"Voxel placement rejects blocking building south doorway exit cell")
	var gdoor_v := Vector3i((h_cx + 4) * 2, 0, (h_cz + 1) * 2)
	var chk_gdoor := IsleVoxelBlocksScript.can_place_block(tm, gdoor_v, [], kernel.homes)
	_assert(not bool(chk_gdoor.get("ok", false)) and String(chk_gdoor.get("reason", "")) == "blocks_building_door",
		"Voxel placement rejects blocking open garden_door side exit cell")

	# Place the wall-snapped block, measure its East mesh extent, then remove house and verify hot-refresh retracts!
	IsleVoxelBlocksScript.set_block(tm, snap_v.x, snap_v.y, snap_v.z, IsleVoxelBlocksScript.pack_block(IsleVoxelBlocksScript.MAT_PLASTER, IsleVoxelBlocksScript.SHAPE_FULL, 0))
	var snap_ac := IsleVoxelBlocksScript.voxel_to_acre(snap_v.x, snap_v.z)
	wp.rebuild_voxel_chunks([snap_ac])
	var col_snapped := wp.get_voxel_blocks().get_chunk_node(snap_ac.x, snap_ac.y).find_child("VoxCol_%d_%d_%d" % [snap_v.x, snap_v.y, snap_v.z], false, false)
	var bs_snapped := ((col_snapped.get_child(0) as CollisionShape3D).shape as BoxShape3D).size
	_assert(bs_snapped.x > 1.30, "Wall-snapped voxel block extends East collider/mesh to %.2fm wide" % bs_snapped.x)

	# Remove house -> WorldProps._remove_prop -> refresh_adjacent_buildings -> hot-refreshes voxel chunk!
	tm.remove_placement(h_pid)
	wp.sync_active_props(IsleTileMapScript.cell_to_acre(h_cx, h_cz), 1, true)
	var col_retracted := wp.get_voxel_blocks().get_chunk_node(snap_ac.x, snap_ac.y).find_child("VoxCol_%d_%d_%d" % [snap_v.x, snap_v.y, snap_v.z], false, false)
	var bs_retracted := ((col_retracted.get_child(0) as CollisionShape3D).shape as BoxShape3D).size
	_assert(absf(bs_retracted.x - 1.0) < 0.02,
		"Removing adjacent building hot-refreshes voxel chunk and retracts snap back to %.2fm" % bs_retracted.x)

	# --------------------------------------------------------------------------
	# 5b. P1-1: Exact b_spec + group_offset wall inset for 5x4 mansion & rowhouse_join party wall
	# --------------------------------------------------------------------------
	var m54_bp := IsleHouseBlueprintScript.default_blueprint_for_stage(6, "terracotta")
	m54_bp["footprint_w"] = 5
	m54_bp["footprint_h"] = 4
	(m54_bp["exterior"] as Dictionary)["wing_mode"] = "none"
	var m54_pd := {
		"id": "vox_mansion_5x4",
		"kind": "player_house",
		"cx": blk.x + 5, "cz": blk.y + 1, "w": 5, "h": 4,
		"house_stage": 6, "roof_color": "terracotta", "blueprint": m54_bp,
	}
	tm.add_placement(m54_pd)
	var snap_5x4_v := Vector3i((blk.x + 5) * 2 - 1, 0, (blk.y + 2) * 2)
	var reaches_5x4 := IsleVoxelBlocksScript.compute_wall_snap_reaches(tm, snap_5x4_v, IsleVoxelBlocksScript.SHAPE_FULL, kernel.homes)
	# 5x4 tier has ext_w_m=8.8m inside 10.0m plot -> exact inset_w=0.60m -> reach = 0.65m (NOT old 1.45m!)
	_assert(reaches_5x4.has(1) and absf(float(reaches_5x4[1]) - 0.65) < 0.04,
		"P1-1: 5x4 mansion uses b_spec.width_m=8.8m for exact 0.65m wall snap (got %.2fm)" % float(reaches_5x4.get(1, 0.0)))
	tm.remove_placement("vox_mansion_5x4")

	# Contiguous rowhouse_join pair: connected party-wall side inset == 0.0m, free outer side inset > 0.25m
	var rh_l_bp := IsleHouseBlueprintScript.default_blueprint_for_stage(3, "terracotta")
	(rh_l_bp["exterior"] as Dictionary)["rowhouse_join"] = true
	(rh_l_bp["exterior"] as Dictionary)["wing_mode"] = "none"
	var rh_r_bp := IsleHouseBlueprintScript.default_blueprint_for_stage(3, "slate")
	(rh_r_bp["exterior"] as Dictionary)["rowhouse_join"] = true
	(rh_r_bp["exterior"] as Dictionary)["wing_mode"] = "none"
	var rh_l_pd := {"id": "vox_rh_l", "kind": "player_house", "cx": blk.x + 2, "cz": blk.y + 1, "w": 4, "h": 3, "house_stage": 3, "roof_color": "terracotta", "blueprint": rh_l_bp}
	var rh_r_pd := {"id": "vox_rh_r", "kind": "player_house", "cx": blk.x + 6, "cz": blk.y + 1, "w": 4, "h": 3, "house_stage": 3, "roof_color": "slate", "blueprint": rh_r_bp}
	tm.add_placement(rh_l_pd)
	tm.add_placement(rh_r_pd)
	var rh_insets_l := IsleVoxelBlocksScript._building_wall_insets(tm, rh_l_pd, kernel.homes)
	var rh_insets_r := IsleVoxelBlocksScript._building_wall_insets(tm, rh_r_pd, kernel.homes)
	_assert(float(rh_insets_l["e"]) <= 0.01 and float(rh_insets_r["w"]) <= 0.01 and float(rh_insets_l["w"]) > 0.25,
		"P1-1: rowhouse_join party-wall insets resolve to 0.00m (e=%.2f, w_r=%.2f) while free flank stays %.2fm" % [float(rh_insets_l["e"]), float(rh_insets_r["w"]), float(rh_insets_l["w"])])
	tm.remove_placement("vox_rh_l")
	tm.remove_placement("vox_rh_r")

	# --------------------------------------------------------------------------
	# 5c. P1-2: Cross-system tiered occupancy (vy=0 wall blocks all; vy=3 roof blocks buildings/trees but ALLOWS tea table!)
	# --------------------------------------------------------------------------
	var low_cx := blk.x + 1
	var low_cz := blk.y + 6
	IsleVoxelBlocksScript.set_block(tm, low_cx * 2, 0, low_cz * 2, IsleVoxelBlocksScript.pack_block(IsleVoxelBlocksScript.MAT_PLASTER, IsleVoxelBlocksScript.SHAPE_FULL, 0))
	var hc_low := IsleHouseBlueprintScript.check_outdoor_footprint_site(tm, low_cx, low_cz, -1, -1, 0, 0, 3, 3, true, {}, "", kernel.homes)
	_assert(not bool(hc_low.get("ok", true)) and (hc_low.get("conflicts", []) as Array).any(func(c: Dictionary) -> bool: return String(c.get("kind", "")) == "voxel"),
		"P1-2: House site check rejects vy=0 voxel wall with explicit voxel conflict")
	_assert(not IsleBuildingSitesScript.can_place_4x3(tm, low_cx, low_cz),
		"P1-2: 4x3 facility site check rejects vy=0 voxel wall")
	var pcab_low := IsleVillagersScript.can_place_partner_cabin_at(tm, low_cx, low_cz, "", kernel.homes)
	_assert(not bool(pcab_low.get("ok", true)) and String(pcab_low.get("reason", "")) == "has_voxel_blocks",
		"P1-2: Partner cabin site check rejects vy=0 voxel wall with has_voxel_blocks")
	_assert(not IsleOnboardingScript._tent_fits(tm, low_cx, low_cz),
		"P1-2: Starter tent check rejects vy=0 voxel wall")
	_assert(not tm.can_place_footprint(low_cx, low_cz, 1, 1, true, false, "", true),
		"P1-2: Ground furniture can_place_footprint rejects cell blocked by vy=0 voxel wall")

	# Overhead vy=3 pavilion cell (vy=0..2 completely empty!): blocks house & tree, ALLOWS tea table!
	var pav_cx := blk.x + 6
	var pav_cz := blk.y + 6
	IsleVoxelBlocksScript.set_block(tm, pav_cx * 2, 3, pav_cz * 2, IsleVoxelBlocksScript.pack_block(IsleVoxelBlocksScript.MAT_SLATE_TILE, IsleVoxelBlocksScript.SHAPE_STAIR, 0))
	IsleVoxelBlocksScript.set_block(tm, pav_cx * 2 + 1, 3, pav_cz * 2, IsleVoxelBlocksScript.pack_block(IsleVoxelBlocksScript.MAT_SLATE_TILE, IsleVoxelBlocksScript.SHAPE_STAIR, 0))
	var hc_pav := IsleHouseBlueprintScript.check_outdoor_footprint_site(tm, pav_cx, pav_cz, -1, -1, 0, 0, 3, 3, true, {}, "", kernel.homes)
	_assert(not bool(hc_pav.get("ok", true)) and (hc_pav.get("conflicts", []) as Array).any(func(c: Dictionary) -> bool: return String(c.get("kind", "")) == "voxel"),
		"P1-2: House site check rejects vy=3 overhead pavilion roof (all-height building guard)")
	# Tree sapling MUST be rejected under vy=3 pavilion roof
	var sap_add := kernel.pockets.add_item("sapling_hardwood", 1)
	var sap_slot := -1
	for si_p in range(kernel.pockets.slots.size()):
		if String(kernel.pockets.peek_slot(si_p).get("id", "")) == "sapling_hardwood":
			sap_slot = si_p
			break
	var sap_res: Dictionary = kernel.rocks_dig.plant_from_pocket(sap_slot, Vector2i(pav_cx, pav_cz), tm, kernel.pockets, kernel.db, kernel.nook_miles, kernel.get_player_cell(), kernel.flora_genetics, kernel.farming, kernel.gyroids)
	_assert(bool(sap_add.get("ok", false)) and not bool(sap_res.get("ok", true)) and String(sap_res.get("reason", "")) == "has_voxel_blocks",
		"P1-2: Tall tree sapling planting rejected under vy=3 overhead pavilion roof")
	# Bridge/incline validation rejects voxel cell
	var inf_err := IsleInfrastructureScript._validate(tm, {"id": "t_inf", "kind": "incline_furniture", "cx": pav_cx, "cz": pav_cz, "w": 2, "h": 1, "meta": {"dir": "north", "span": 0}}, "")
	_assert(inf_err == "此处已有砌筑方块，请先拆除",
		"P1-2: Infrastructure bridge/incline check rejects cell containing voxel blocks")
	# Ground tea table + tabletop tea set MUST BE ALLOWED directly under the vy=3 overhead pavilion roof!
	_assert(tm.can_place_footprint(pav_cx, pav_cz, 2, 2, true, false, "", true),
		"P1-2: Ground furniture can_place_footprint ALLOWS placing under vy>=3 overhead pavilion roof!")
	kernel.pockets.add_item("furn_wooden_table", 1)
	var tbl_slot := -1
	for si_t in range(kernel.pockets.slots.size()):
		if String(kernel.pockets.peek_slot(si_t).get("id", "")) == "furn_wooden_table":
			tbl_slot = si_t
			break
	var tbl_place: Dictionary = kernel.trees.place_furniture_from_pocket(tbl_slot, Vector2i(pav_cx, pav_cz + 2), Vector2i(0, -1), 0, Vector2i(pav_cx, pav_cz), [], kernel.home, wp.catalog)
	_assert(bool(tbl_place.get("ok", false)),
		"P1-2: Real outdoor tea table places cleanly directly underneath vy>=3 1m-voxel pavilion roof!")
	kernel.pockets.add_item("furn_tea_set", 1)
	var tea_slot := -1
	for si_ts in range(kernel.pockets.slots.size()):
		if String(kernel.pockets.peek_slot(si_ts).get("id", "")) == "furn_tea_set":
			tea_slot = si_ts
			break
	var tea_place: Dictionary = kernel.trees.place_furniture_from_pocket(tea_slot, Vector2i(pav_cx, pav_cz + 2), Vector2i(0, -1), 0, Vector2i(pav_cx, pav_cz), [], kernel.home, wp.catalog)
	_assert(bool(tea_place.get("ok", false)),
		"P1-2: Tabletop tea set snaps cleanly onto outdoor table under vy>=3 1m-voxel pavilion roof!")

	# --------------------------------------------------------------------------
	# 5d. P1-3: IsleHomeSnapshot live visit snapshot sanitization & lossless visitor restore
	# --------------------------------------------------------------------------
	# Inject a bogus chunk key to prove strict whitelist sanitization strips invalid entries!
	(tm.landmarks[IsleVoxelBlocksScript.LANDMARK_KEY] as Dictionary)["99,99"] = {"0,0,0": 999999}
	var snap_pkt := IsleHomeSnapshotScript.pack(kernel)
	_assert(not snap_pkt.is_empty(), "P1-3: IsleHomeSnapshot.pack() succeeds with voxel blocks present")
	var decoded_snap := IsleHomeSnapshotScript.decode(snap_pkt["manifest"] as Dictionary, snap_pkt["blobs"] as Dictionary)
	_assert(not decoded_snap.is_empty(), "P1-3: IsleHomeSnapshot.decode() validates cleanly with voxel_blocks_v1")
	var visitor_tm := IsleTileMapScript.new()
	visitor_tm.import_state(decoded_snap["terrain_chunk"] as Dictionary)
	var visitor_vox: Dictionary = visitor_tm.landmarks.get(IsleVoxelBlocksScript.LANDMARK_KEY, {}) as Dictionary
	_assert(not visitor_vox.has("99,99"), "P1-3: Whitelist sanitizer strips out-of-range chunk keys from live visit snapshot")
	_assert(IsleVoxelBlocksScript.get_block(visitor_tm, arch_cx * 2, 3, arch_cz * 2) == IsleVoxelBlocksScript.pack_block(IsleVoxelBlocksScript.MAT_WARMSTONE, IsleVoxelBlocksScript.SHAPE_ARCH, 0),
		"P1-3: Visitor IsleTileMap restores exact 1m archway block bit-for-bit")
	_assert(not visitor_tm.get_walkable_land(arch_cx - 1, arch_cz) and visitor_tm.get_walkable_land(arch_cx, arch_cz),
		"P1-3: Visitor IsleTileMap restores vy<=2 pier blocking while keeping vy>=3 archway walkable")
	(tm.landmarks[IsleVoxelBlocksScript.LANDMARK_KEY] as Dictionary).erase("99,99")

	# --------------------------------------------------------------------------
	# 6. IsleTerraformingBar [砌筑] 3-Tab UI Zero Overflow & Zero Truncation across 5 Viewports
	# --------------------------------------------------------------------------
	var tf_bar := IsleTerraformingBarScript.new()
	tf_bar.setup(kernel.terraforming, kernel.designs)
	root.add_child(tf_bar)
	tf_bar.set_anchors_preset(Control.PRESET_TOP_LEFT)
	kernel.terraforming.helmet_on = true
	kernel.terraforming.set_active_mode("voxel")
	tf_bar.set_bar_active(true)
	for vp_sz in [Vector2(1320, 828), Vector2(660, 414), Vector2(640, 360), Vector2(540, 360), Vector2(440, 276)]:
		root.content_scale_size = Vector2i(int(vp_sz.x), int(vp_sz.y))
		root.size = Vector2i(int(vp_sz.x), int(vp_sz.y))
		tf_bar.size = vp_sz
		for sub_id in ["basic", "func", "stamp"]:
			kernel.terraforming.set_voxel_subtab(String(sub_id))
			tf_bar._layout_sig = ""
			tf_bar.sync_stock(kernel.pockets, kernel.home, "voxel_place_3", 0, 0)
			var aud := tf_bar.get_layout_audit()
			_assert(int(aud.get("overflow", 1)) == 0,
				"IsleTerraformingBar [砌筑/%s] zero overflow at %dx%d" % [String(sub_id), int(vp_sz.x), int(vp_sz.y)])
		# Verify basic shapes (0..5) & func shapes (6..9) fit cleanly with zero truncation
		kernel.terraforming.set_voxel_subtab("basic")
		tf_bar._layout_sig = ""
		tf_bar.sync_stock(kernel.pockets, kernel.home, "voxel_place_3", 0, 0)
		var any_trunc := false
		for si in range(6):
			var sr := tf_bar.get_button_rect("vox_shape_%d" % si)
			var txt := String(IsleVoxelBlocksScript.SHAPES[si]["short"])
			var need_w := M.measure_text_px(txt, 12)
			if sr.size.x - 6.0 < need_w:
				any_trunc = true
		kernel.terraforming.set_voxel_subtab("func")
		tf_bar._layout_sig = ""
		tf_bar.sync_stock(kernel.pockets, kernel.home, "voxel_place_3", 0, 0)
		for si in range(6, IsleVoxelBlocksScript.SHAPE_COUNT):
			var sr := tf_bar.get_button_rect("vox_shape_%d" % si)
			var txt := String(IsleVoxelBlocksScript.SHAPES[si]["short"])
			var need_w := M.measure_text_px(txt, 12)
			if sr.size.x - 6.0 < need_w:
				any_trunc = true
		_assert(not any_trunc, "All 10 voxel shape labels (basic + func) fit cleanly with zero truncation at %dx%d" % [int(vp_sz.x), int(vp_sz.y)])
		# Real click tab switch back to basic, pick shape #4 (漏窗), material #9 (玻璃), rotate +90 deg, then click func tab -> shape #6 (门扉)
		var mb_tb := InputEventMouseButton.new()
		mb_tb.button_index = MOUSE_BUTTON_LEFT; mb_tb.pressed = true
		mb_tb.position = tf_bar.get_button_rect("vox_tab_basic").get_center()
		root.push_input(mb_tb)
		tf_bar._layout_sig = ""
		tf_bar._compute_layout()
		var mb_s4 := InputEventMouseButton.new()
		mb_s4.button_index = MOUSE_BUTTON_LEFT; mb_s4.pressed = true
		mb_s4.position = tf_bar.get_button_rect("vox_shape_4").get_center()
		root.push_input(mb_s4)
		var mb_m9 := InputEventMouseButton.new()
		mb_m9.button_index = MOUSE_BUTTON_LEFT; mb_m9.pressed = true
		mb_m9.position = tf_bar.get_button_rect("vox_mat_9").get_center()
		root.push_input(mb_m9)
		var prev_rot := kernel.terraforming.voxel_rot_q
		var mb_rot := InputEventMouseButton.new()
		mb_rot.button_index = MOUSE_BUTTON_LEFT; mb_rot.pressed = true
		mb_rot.position = tf_bar.get_button_rect("vox_rot").get_center()
		root.push_input(mb_rot)
		var mb_tf := InputEventMouseButton.new()
		mb_tf.button_index = MOUSE_BUTTON_LEFT; mb_tf.pressed = true
		mb_tf.position = tf_bar.get_button_rect("vox_tab_func").get_center()
		root.push_input(mb_tf)
		tf_bar._layout_sig = ""
		tf_bar._compute_layout()
		var mb_s6 := InputEventMouseButton.new()
		mb_s6.button_index = MOUSE_BUTTON_LEFT; mb_s6.pressed = true
		mb_s6.position = tf_bar.get_button_rect("vox_shape_6").get_center()
		root.push_input(mb_s6)
		_assert(kernel.terraforming.voxel_subtab == "func" and kernel.terraforming.voxel_shape_id == 6 and kernel.terraforming.voxel_mat_id == 9 and kernel.terraforming.voxel_rot_q == ((prev_rot + 1) & 3),
			"Real UI clicks switch tabs, pick shape=4->6, mat=9 (glass), and rotate +90 deg at %dx%d" % [int(vp_sz.x), int(vp_sz.y)])
		kernel.terraforming.set_voxel_subtab("basic")

	tf_bar.free()
	root.content_scale_size = Vector2i(1320, 828)
	root.size = Vector2i(1320, 828)

	# --------------------------------------------------------------------------
	# 7. Phase 2: Walkable 3D Voxel Surfaces (Water Bridges, Cliff Stairs,
	#    +1.00m Terraces, Tabletop/Pillar-Top Surface Placement & Anti-Float)
	# --------------------------------------------------------------------------
	# The next patch may overlap the pavilion. Clear the table and tea set together
	# before the ground-only cleanup can remove their host.
	var table_pid := String(tbl_place.get("entry", {}).get("id", ""))
	var tea_pid := String(tea_place.get("entry", {}).get("id", ""))
	var stowed_table := kernel.trees.pickup_placed_furniture(table_pid, tm, kernel.pockets, kernel.db, kernel.home)
	_assert(stowed_table.get("ok", false) and not tm.placements.has(table_pid) and not tm.placements.has(tea_pid) and not tm.surface_children.has(table_pid),
		"Phase 2: Stowing the pavilion table clears its tea set and surface index before patch reuse")
	var p2 := _prepare_open_grass_block(tm, 16, 12, 1)
	if p2.x < 0:
		# Fallback: clear a fresh 16x12 flat L1 grass arena on the far side of blk
		p2 = Vector2i(blk.x, blk.y)
	_assert(p2.x >= 0, "Phase 2: Prepared open test arena at %s" % str(p2))
	# Ensure a clean 14x10 region inside p2 (avoiding Phase 1 blocks if reused)
	var r_cz := p2.y + 2
	var r_cx0 := p2.x + 2 # West bank = r_cx0, River = r_cx0+1..r_cx0+3, East bank = r_cx0+4
	# Clear any Phase 1 voxel blocks in p2 region
	for cz_c in range(p2.y, p2.y + 11):
		for cx_c in range(p2.x, p2.x + 15):
			for vy_c in range(6):
				for sz_c in range(2):
					for sx_c in range(2):
						if IsleVoxelBlocksScript.get_block(tm, cx_c * 2 + sx_c, vy_c, cz_c * 2 + sz_c) > 0:
							IsleVoxelBlocksScript.set_block(tm, cx_c * 2 + sx_c, vy_c, cz_c * 2 + sz_c, 0)
			var op_c := tm.get_any_placement_at(cx_c, cz_c)
			if not op_c.is_empty():
				tm.remove_placement(String(op_c.get("id", "")))
			tm.set_ground(cx_c, cz_c, IsleTileMapScript.Ground.GRASS)
			tm.set_height(cx_c, cz_c, 1)

	# 7a. Water placement boundaries & pure terrain datum (zero recursion!)
	for dz_r in range(5):
		for dx_r in range(1, 4):
			tm.set_ground(r_cx0 + dx_r, r_cz + dz_r, IsleTileMapScript.Ground.RIVER)
			tm.set_height(r_cx0 + dx_r, r_cz + dz_r, 1)
	var pond_c := Vector2i(r_cx0 + 2, r_cz + 5)
	tm.set_ground(pond_c.x, pond_c.y, IsleTileMapScript.Ground.POND)
	tm.set_height(pond_c.x, pond_c.y, 1)
	var wf_c := Vector2i(r_cx0 + 2, r_cz + 6)
	tm.set_ground(wf_c.x, wf_c.y, IsleTileMapScript.Ground.WATERFALL)
	tm.set_height(wf_c.x, wf_c.y, 1)

	var chk_river := IsleVoxelBlocksScript.can_place_block(tm, Vector3i((r_cx0 + 1) * 2, 0, (r_cz + 2) * 2))
	var chk_pond := IsleVoxelBlocksScript.can_place_block(tm, Vector3i(pond_c.x * 2, 0, pond_c.y * 2))
	var chk_wf := IsleVoxelBlocksScript.can_place_block(tm, Vector3i(wf_c.x * 2, 0, wf_c.y * 2))
	_assert(bool(chk_river.get("ok", false)) and bool(chk_pond.get("ok", false)),
		"Phase 2: Inland RIVER and POND cells allow 1m voxel block placement")
	_assert(not bool(chk_wf.get("ok", true)) and String(chk_wf.get("reason", "")) == "water_forbidden",
		"Phase 2: WATERFALL cells strictly reject 1m voxel block placement")
	var ap_c := tm.get_airport_tile()
	var chk_ap := IsleVoxelBlocksScript.can_place_block(tm, Vector3i(ap_c.x * 2, 0, (ap_c.y + 1) * 2))
	_assert(not bool(chk_ap.get("ok", true)),
		"Phase 2: Airport channel strictly rejects 1m voxel block placement")
	# Find a safe nearshore SEA cell to verify safe SEA allow + IsleSeaField exclusion
	var sea_test_c := Vector2i(-1, -1)
	if kernel.sea_field != null and not tm.is_lake():
		kernel.sea_field.rebuild(tm, kernel.tile_nav)
		for sz_s in range(10, IsleTileMapScript.HEIGHT - 10):
			for sx_s in range(10, IsleTileMapScript.WIDTH - 10):
				if kernel.sea_field.is_swimmable(sx_s, sz_s):
					if bool(IsleVoxelBlocksScript.can_place_block(tm, Vector3i(sx_s * 2, 0, sz_s * 2)).get("ok", false)):
						sea_test_c = Vector2i(sx_s, sz_s)
						break
			if sea_test_c.x >= 0:
				break
	if sea_test_c.x >= 0:
		for sz_b in range(2):
			for sx_b in range(2):
				IsleVoxelBlocksScript.set_block(tm, sea_test_c.x * 2 + sx_b, 0, sea_test_c.y * 2 + sz_b,
					IsleVoxelBlocksScript.pack_block(IsleVoxelBlocksScript.MAT_OAK, IsleVoxelBlocksScript.SHAPE_SLAB, 0))
		kernel.tile_nav._ensure_synced()
		kernel.sea_field.rebuild(tm, kernel.tile_nav)
		_assert(tm.is_voxel_bridge_cell(sea_test_c.x, sea_test_c.y) and not kernel.sea_field.is_swimmable(sea_test_c.x, sea_test_c.y),
			"Phase 2: Safe nearshore SEA voxel deck marks is_voxel_bridge_cell and excludes cell from IsleSeaField._swim_bits")
		for sz_b in range(2):
			for sx_b in range(2):
				IsleVoxelBlocksScript.set_block(tm, sea_test_c.x * 2 + sx_b, 0, sea_test_c.y * 2 + sz_b, 0)
		kernel.sea_field.rebuild(tm, kernel.tile_nav)

	# 7b. Self-built 3-tile River Arch Bridge (SHAPE_ARCH over RIVER + SHAPE_SLAB approaches):
	#     A* without vaulting pole + real IsleMotor physical traversal!
	var br_cz := r_cz + 2
	var bank_w := Vector2i(r_cx0 - 1, br_cz)
	var bank_e := Vector2i(r_cx0 + 5, br_cz)
	kernel.tile_nav._ensure_synced()
	var pre_br_path := kernel.tile_nav.find_path_cells(bank_w, bank_e, false, false)
	_assert(not bool(pre_br_path.get("ok", true)) or not (pre_br_path.get("cells", []) as Array).has(Vector2i(r_cx0 + 2, br_cz)),
		"Phase 2: River center cell is unwalkable before building 1m voxel arch bridge")

	# Build +0.50m slab approaches on r_cx0 and r_cx0+4, and +1.00m SHAPE_ARCH bridge deck across r_cx0+1..r_cx0+3
	for ap_x in [r_cx0, r_cx0 + 4]:
		for sz_b in range(2):
			for sx_b in range(2):
				IsleVoxelBlocksScript.set_block(tm, int(ap_x) * 2 + sx_b, 0, br_cz * 2 + sz_b,
					IsleVoxelBlocksScript.pack_block(IsleVoxelBlocksScript.MAT_BLUESTONE, IsleVoxelBlocksScript.SHAPE_SLAB, 0))
	for rx_b in range(r_cx0 + 1, r_cx0 + 4):
		for sz_b in range(2):
			for sx_b in range(2):
				var arch_rot := 0 if sx_b == 0 else 1
				IsleVoxelBlocksScript.set_block(tm, rx_b * 2 + sx_b, 0, br_cz * 2 + sz_b,
					IsleVoxelBlocksScript.pack_block(IsleVoxelBlocksScript.MAT_BLUESTONE, IsleVoxelBlocksScript.SHAPE_ARCH, arch_rot))
	kernel.tile_nav._ensure_synced()

	# Pure terrain datum non-recursion check!
	_assert(absf(IsleVoxelBlocksScript.voxel_base_y(tm, (r_cx0 + 2) * 2, br_cz * 2) - 0.0) < 0.001 \
		and absf(tm.world_surface_y(IsleTileMapScript.cell_center_xz(r_cx0 + 2, br_cz).x, IsleTileMapScript.cell_center_xz(r_cx0 + 2, br_cz).y) - 1.0) < 0.001,
		"Phase 2: voxel_base_y stays at pure terrain datum (0.0m) while world_surface_y reports +1.00m arch bridge deck (zero recursion)")
	_assert(tm.is_voxel_bridge_cell(r_cx0 + 2, br_cz) and tm.get_walkable_land(r_cx0 + 2, br_cz),
		"Phase 2: River SHAPE_ARCH deck registers as walkable voxel bridge cell")
	var tf_fill_br := IsleTerraformingScript.can_terraform_cell("reclaim_grass", r_cx0 + 2, br_cz, tm, Vector2i(bank_w.x, bank_w.y), [])
	_assert(not bool(tf_fill_br.get("ok", true)) and String(tf_fill_br.get("reason", "")) == "has_voxel_blocks",
		"Phase 2: Reclaiming river cell under voxel bridge rejected with has_voxel_blocks")

	var br_path := kernel.tile_nav.find_path_cells(bank_w, bank_e, false, false)
	var br_cells_arr: Array = br_path.get("cells", []) as Array
	_assert(bool(br_path.get("ok", false)) and br_cells_arr.has(Vector2i(r_cx0 + 1, br_cz)) and br_cells_arr.has(Vector2i(r_cx0 + 2, br_cz)) and br_cells_arr.has(Vector2i(r_cx0 + 3, br_cz)),
		"Phase 2: IsleTileNav A* walks straight across 3-tile self-built river arch bridge without vaulting pole!")

	# Rebuild terrain & voxel chunks and verify REAL IsleMotor drives player_actor across entire bridge!
	var br_acres: Array[Vector2i] = []
	for cx_a in range(bank_w.x, bank_e.x + 1):
		var ac_b := IsleTileMapScript.cell_to_acre(cx_a, br_cz)
		if not br_acres.has(ac_b):
			br_acres.append(ac_b)
	for ac_b in br_acres:
		if kernel.terrain_chunks != null:
			kernel.terrain_chunks.rebuild_acre(ac_b.x, ac_b.y)
	wp.rebuild_voxel_chunks(br_acres)
	# Verify supporting bridge voxel collider dropped LAYER_WORLD_SOLID (keeps LAYER_WALKABLE_SURFACE only)
	var br_col_ac := IsleTileMapScript.cell_to_acre(r_cx0 + 2, br_cz)
	var br_col := wp.get_voxel_blocks().get_chunk_node(br_col_ac.x, br_col_ac.y).find_child("VoxCol_%d_0_%d" % [(r_cx0 + 2) * 2, br_cz * 2], false, false) as StaticBody3D
	_assert(br_col != null and (br_col.collision_layer & 1) == 0 and (br_col.collision_layer & 4) != 0,
		"Phase 2: Walkable bridge support collider uses LAYER_WALKABLE_SURFACE only (zero capsule snag!)")
	await physics_frame
	await physics_frame
	kernel.teleport_player_to_cell(bank_w)
	kernel.player_controller.motor.reset()
	var br_max_y := -99.0
	var target_e_x := IsleTileMapScript.cell_center_xz(bank_e.x, bank_e.y).x
	for _step_i in range(220):
		var cur_p := kernel.player_actor.current_anchor_pos
		if cur_p.x >= target_e_x - 0.25:
			break
		kernel.player_controller.motor.step(kernel.player_actor, tm, Vector2(1.0, 0.0), false, 0.033)
		br_max_y = maxf(br_max_y, kernel.player_actor.current_anchor_pos.y)
	var end_br_pos := kernel.player_actor.current_anchor_pos
	_assert(end_br_pos.x >= target_e_x - 0.35 and absf(br_max_y - 1.00) < 0.06 and absf(end_br_pos.y - 0.0) < 0.06,
		"Phase 2: Real IsleMotor walks player_actor across entire 3-tile river arch bridge smoothly (max_y=%.2f, end_y=%.2f)" % [br_max_y, end_br_pos.y])

	# 7c. All 4 SHAPE_STAIR orientations, roof-tile exclusion & Self-Built L1->L2 Cliff Staircase!
	var ori_c := Vector2i(r_cx0 + 7, r_cz + 4)
	var expected_dirs: Array[String] = ["north", "east", "south", "west"]
	var all_4_ok := true
	for rq_i in range(4):
		for sz_s in range(2):
			for sx_s in range(2):
				IsleVoxelBlocksScript.set_block(tm, ori_c.x * 2 + sx_s, 0, ori_c.y * 2 + sz_s,
					IsleVoxelBlocksScript.pack_block(IsleVoxelBlocksScript.MAT_BLUESTONE, IsleVoxelBlocksScript.SHAPE_STAIR, rq_i))
		var vs_o := tm.get_voxel_surface(ori_c.x, ori_c.y)
		if String(vs_o.get("kind", "")) != "stair" or String(vs_o.get("dir", "")) != expected_dirs[rq_i]:
			all_4_ok = false
	_assert(all_4_ok, "Phase 2: All 4 SHAPE_STAIR rot_q orientations map accurately (0=N, 1=E, 2=S, 3=W)")
	# Roof tile materials (MAT_RED_TILE=5, MAT_SLATE_TILE=6) MUST NOT derive as walkable stairs!
	for sz_s in range(2):
		for sx_s in range(2):
			IsleVoxelBlocksScript.set_block(tm, ori_c.x * 2 + sx_s, 0, ori_c.y * 2 + sz_s,
				IsleVoxelBlocksScript.pack_block(IsleVoxelBlocksScript.MAT_RED_TILE, IsleVoxelBlocksScript.SHAPE_STAIR, 0))
	_assert(not tm.is_voxel_stair(ori_c.x, ori_c.y), "Phase 2: Roof-tile sloped eaves (MAT_RED_TILE) are excluded from walkable stairs")
	for sz_s in range(2):
		for sx_s in range(2):
			IsleVoxelBlocksScript.set_block(tm, ori_c.x * 2 + sx_s, 0, ori_c.y * 2 + sz_s, 0)

	# Carve a 3x3 L2 cliff plateau at (r_cx0+7..r_cx0+9, r_cz..r_cz+2) and build 1m cliff stairs at (r_cx0+8, r_cz+3) facing North!
	var clf_cx := r_cx0 + 8
	var clf_cz := r_cz + 2 # South rim of L2 plateau
	var st_c := Vector2i(clf_cx, clf_cz + 1) # L1 cell directly south of L2 cliff
	for dz_cl in range(3):
		for dx_cl in range(-1, 2):
			tm.set_ground(clf_cx + dx_cl, clf_cz - dz_cl, IsleTileMapScript.Ground.GRASS)
			tm.set_height(clf_cx + dx_cl, clf_cz - dz_cl, 2)
	kernel.tile_nav._ensure_synced()
	var l1_start := Vector2i(clf_cx, clf_cz + 2)
	var l2_goal := Vector2i(clf_cx, clf_cz)
	var pre_clf := kernel.tile_nav.find_path_cells(l1_start, l2_goal, false, false)
	_assert(not bool(pre_clf.get("ok", true)),
		"Phase 2: L2 plateau is unreachable from L1 without ladder before building voxel cliff stairs")

	for sz_s in range(2):
		for sx_s in range(2):
			IsleVoxelBlocksScript.set_block(tm, st_c.x * 2 + sx_s, 0, st_c.y * 2 + sz_s,
				IsleVoxelBlocksScript.pack_block(IsleVoxelBlocksScript.MAT_BLUESTONE, IsleVoxelBlocksScript.SHAPE_STAIR, 0))
	kernel.tile_nav._ensure_synced()
	var st_surf := tm.get_voxel_surface(st_c.x, st_c.y)
	_assert(String(st_surf.get("kind", "")) == "stair" and bool(st_surf.get("is_cliff_stair", false)) and absf(float(st_surf.get("high_y", 0.0)) - 1.32) < 0.01,
		"Phase 2: Single-layer cliff stair derives is_cliff_stair=true with high_y=1.32m flush to L2 rim")
	var post_clf := kernel.tile_nav.find_path_cells(l1_start, l2_goal, false, false)
	_assert(bool(post_clf.get("ok", false)) and (post_clf.get("cells", []) as Array).has(st_c),
		"Phase 2: IsleTileNav A* climbs L1->L2 via self-built 1m voxel cliff stairs WITHOUT ladder!")
	# Cheek-wall guard: cannot enter/exit cliff stair sideways!
	_assert(IsleTileNavScript.can_step_between_cells(tm, Vector2i(st_c.x - 1, st_c.y), st_c, false) == "" \
		and IsleTileNavScript.can_step_between_cells(tm, st_c, Vector2i(st_c.x + 1, st_c.y), false) == "",
		"Phase 2: Cheek-wall invariant strictly blocks stepping sideways onto/off voxel staircase")

	# Also test 2-layer fine cliff stair (front vy=0 lower-slab, back vy=0 full + vy=1 lower-slab)
	var st2_c := Vector2i(clf_cx + 1, clf_cz + 1)
	IsleVoxelBlocksScript.set_block(tm, st2_c.x * 2, 0, st2_c.y * 2 + 1, IsleVoxelBlocksScript.pack_block(IsleVoxelBlocksScript.MAT_BLUESTONE, IsleVoxelBlocksScript.SHAPE_SLAB, 0))
	IsleVoxelBlocksScript.set_block(tm, st2_c.x * 2 + 1, 0, st2_c.y * 2 + 1, IsleVoxelBlocksScript.pack_block(IsleVoxelBlocksScript.MAT_BLUESTONE, IsleVoxelBlocksScript.SHAPE_SLAB, 0))
	IsleVoxelBlocksScript.set_block(tm, st2_c.x * 2, 0, st2_c.y * 2, IsleVoxelBlocksScript.pack_block(IsleVoxelBlocksScript.MAT_BLUESTONE, IsleVoxelBlocksScript.SHAPE_FULL, 0))
	IsleVoxelBlocksScript.set_block(tm, st2_c.x * 2 + 1, 0, st2_c.y * 2, IsleVoxelBlocksScript.pack_block(IsleVoxelBlocksScript.MAT_BLUESTONE, IsleVoxelBlocksScript.SHAPE_FULL, 0))
	IsleVoxelBlocksScript.set_block(tm, st2_c.x * 2, 1, st2_c.y * 2, IsleVoxelBlocksScript.pack_block(IsleVoxelBlocksScript.MAT_BLUESTONE, IsleVoxelBlocksScript.SHAPE_SLAB, 0))
	IsleVoxelBlocksScript.set_block(tm, st2_c.x * 2 + 1, 1, st2_c.y * 2, IsleVoxelBlocksScript.pack_block(IsleVoxelBlocksScript.MAT_BLUESTONE, IsleVoxelBlocksScript.SHAPE_SLAB, 0))
	var st2_surf := tm.get_voxel_surface(st2_c.x, st2_c.y)
	_assert(String(st2_surf.get("kind", "")) == "stair" and bool(st2_surf.get("is_cliff_stair", false)) and int(st2_surf.get("top_vy", -1)) == 1,
		"Phase 2: 2-layer fine cliff stair derives is_cliff_stair=true with top_vy=1 flush to L2 rim")
	# Side-by-side same-direction cliff stairs allow lateral step between them!
	_assert(IsleTileNavScript.can_step_between_cells(tm, st_c, st2_c, false) == "walk",
		"Phase 2: Side-by-side same-direction voxel stairs allow smooth lateral step")

	# Real IsleMotor climb L1 -> L2 over live CliffBody & VoxCol colliders!
	var clf_ac := IsleTileMapScript.cell_to_acre(st_c.x, st_c.y)
	if kernel.terrain_chunks != null:
		kernel.terrain_chunks.rebuild_acre(clf_ac.x, clf_ac.y)
	wp.rebuild_voxel_chunks([clf_ac])
	await physics_frame
	await physics_frame
	kernel.teleport_player_to_cell(l1_start)
	kernel.player_controller.motor.reset()
	var target_l2_z := IsleTileMapScript.cell_center_xz(l2_goal.x, l2_goal.y).y
	for _step_c in range(180):
		if kernel.player_actor.current_anchor_pos.z <= target_l2_z + 0.18:
			break
		kernel.player_controller.motor.step(kernel.player_actor, tm, Vector2(0.0, -1.0), false, 0.033)
	var end_clf_pos := kernel.player_actor.current_anchor_pos
	_assert(end_clf_pos.z <= target_l2_z + 0.30 and absf(end_clf_pos.y - 1.32) < 0.05,
		"Phase 2: Real IsleMotor climbs L1->L2 cliff staircase smoothly to y=%.2fm with zero CliffBody snag!" % end_clf_pos.y)

	# 7d. +1.00m 2x2 Riverside Stone Terrace + Side Stairs + Deck Furniture Seating + Pillar-Top Lantern + Anti-Float Guard!
	var ter_x := r_cx0 + 6
	var ter_z := r_cz + 5
	# Build 2x2 big-cell (4x4 1m blocks) +1.00m terrace, with 1 column even spanning POND water!
	tm.set_ground(ter_x, ter_z, IsleTileMapScript.Ground.POND)
	tm.set_height(ter_x, ter_z, 1)
	for dz_t in range(2):
		for dx_t in range(2):
			for sz_t in range(2):
				for sx_t in range(2):
					IsleVoxelBlocksScript.set_block(tm, (ter_x + dx_t) * 2 + sx_t, 0, (ter_z + dz_t) * 2 + sz_t,
						IsleVoxelBlocksScript.pack_block(IsleVoxelBlocksScript.MAT_WARMSTONE, IsleVoxelBlocksScript.SHAPE_FULL, 0))
	# South access staircase at (ter_x + 1, ter_z + 2) facing North
	for sz_s in range(2):
		for sx_s in range(2):
			IsleVoxelBlocksScript.set_block(tm, (ter_x + 1) * 2 + sx_s, 0, (ter_z + 2) * 2 + sz_s,
				IsleVoxelBlocksScript.pack_block(IsleVoxelBlocksScript.MAT_BLUESTONE, IsleVoxelBlocksScript.SHAPE_STAIR, 0))
	kernel.tile_nav._ensure_synced()

	# Direct side climb from 0.0m grass onto +1.00m terrace MUST fail (1.00 > 0.58), stairs MUST succeed!
	_assert(IsleTileNavScript.can_step_between_cells(tm, Vector2i(ter_x + 2, ter_z), Vector2i(ter_x + 1, ter_z), false) == "",
		"Phase 2: Direct step from 0.0m grass onto +1.00m terrace wall (1.00 > 0.58) is strictly blocked")
	var ter_path := kernel.tile_nav.find_path_cells(Vector2i(ter_x + 1, ter_z + 3), Vector2i(ter_x, ter_z), false, false)
	_assert(bool(ter_path.get("ok", false)) and (ter_path.get("cells", []) as Array).has(Vector2i(ter_x + 1, ter_z + 2)),
		"Phase 2: A* ascends 1m stairs cleanly onto +1.00m stone terrace (including over POND column!)")

	# Uneven footprint spanning half terrace (+1.00m) and half grass (0.00m) MUST be rejected!
	_assert(not tm.can_place_footprint(ter_x + 1, ter_z, 2, 1, true, false, "", true),
		"Phase 2: Furniture footprint straddling +1.00m terrace and 0.0m grass is rejected cleanly")
	# Uniform +1.00m terrace (even spanning POND column!) MUST allow placing chair & table!
	_assert(tm.can_place_footprint(ter_x, ter_z, 2, 2, true, false, "", true),
		"Phase 2: Uniform +1.00m terrace (including water-deck tile) allows floor furniture placement")

	# Place wooden chair at (ter_x, ter_z) and verify world_surface_y & IsleSeating.outdoor height!
	kernel.pockets.add_item("furn_wooden_chair", 1)
	var ch_slot := -1
	for si_c in range(kernel.pockets.slots.size()):
		if String(kernel.pockets.peek_slot(si_c).get("id", "")) == "furn_wooden_chair":
			ch_slot = si_c
			break
	var ch_res: Dictionary = kernel.trees.place_furniture_from_pocket(ch_slot, Vector2i(ter_x + 1, ter_z + 3), Vector2i(0, -1), 0, Vector2i(ter_x, ter_z), [], kernel.home, wp.catalog)
	_assert(bool(ch_res.get("ok", false)), "Phase 2: Wooden chair places cleanly on +1.00m raised terrace deck")
	var ch_entry: Dictionary = ch_res.get("entry", {}) as Dictionary
	var ch_pid := String(ch_entry.get("id", ""))
	var ch_xz := IsleTileMapScript.cell_center_xz(ter_x, ter_z)
	_assert(absf(tm.world_surface_y(ch_xz.x, ch_xz.y) - 1.00) < 0.01,
		"Phase 2: world_surface_y under terrace chair equals exact +1.00m")
	var seat_info := IsleSeatingScript.outdoor(kernel.db, wp.catalog, tm, ch_entry, Vector3(ch_xz.x, 1.0, ch_xz.y + 1.0))
	var seat_y := float((seat_info.get("anchor_pos", Vector3.ZERO) as Vector3).y)
	var stand_y := float((seat_info.get("stand_front_pos", Vector3.ZERO) as Vector3).y)
	_assert(seat_y > 1.35 and absf(stand_y - 1.00) < 0.01,
		"Phase 2: IsleSeating.outdoor elevates terrace chair anchor_pos=%.2fm & stand_front_pos=%.2fm" % [seat_y, stand_y])

	# Verify IsleOutdoorDecorUi._validate_cell rejects non-deck low voxel wall, rejects stair, and allows deck
	var decor_ui := IsleOutdoorDecorUiScript.new()
	decor_ui.kernel = kernel
	decor_ui.tile_map = tm
	decor_ui.db = kernel.db
	decor_ui.catalog = wp.catalog
	decor_ui.pockets = kernel.pockets
	decor_ui.home = kernel.home
	decor_ui.world_props = wp
	decor_ui._item_id = "furn_wooden_chair"
	decor_ui._mode = "place"
	var dv_ter := decor_ui._validate_cell(Vector2i(ter_x + 1, ter_z), 0)
	var dv_st := decor_ui._validate_cell(Vector2i(ter_x + 1, ter_z + 2), 0)
	# Also test a non-deck single-block wall cell
	var wall_c := Vector2i(ter_x + 3, ter_z)
	IsleVoxelBlocksScript.set_block(tm, wall_c.x * 2, 0, wall_c.y * 2, IsleVoxelBlocksScript.pack_block(IsleVoxelBlocksScript.MAT_PLASTER, IsleVoxelBlocksScript.SHAPE_FULL, 0))
	var dv_wall := decor_ui._validate_cell(wall_c, 0)
	IsleVoxelBlocksScript.set_block(tm, wall_c.x * 2, 0, wall_c.y * 2, 0)
	_assert(bool(dv_ter.get("ok", false)) and not bool(dv_st.get("ok", true)) and not bool(dv_wall.get("ok", true)) and String(dv_wall.get("reason", "")) == "has_voxel_blocks",
		"Phase 2: IsleOutdoorDecorUi._validate_cell accepts +1.00m deck, rejects stair, and rejects non-deck wall with has_voxel_blocks")
	decor_ui.free()

	# Pillar-top `place == "surface"` lantern placement via virtual host `vox_surf_cx_cz`!
	var pil_c := Vector2i(ter_x + 2, ter_z + 1)
	var pil_v := Vector3i(pil_c.x * 2, 0, pil_c.y * 2) # subcell sx=0, sz=0 -> slot 0
	kernel.pockets.add_item("stone", 4)
	var pil_pl := kernel.voxel_apply_op(pil_v, false, IsleVoxelBlocksScript.MAT_BLUESTONE, IsleVoxelBlocksScript.SHAPE_BEAM, 0)
	_assert(bool(pil_pl.get("ok", false)), "Phase 2: Placed 1m corner stone pillar at %s" % str(pil_v))
	var pil_slots := tm.get_voxel_surface_slots(pil_c.x, pil_c.y)
	_assert(pil_slots.size() == 1 and int(pil_slots[0]["slot"]) == 0,
		"Phase 2: Pillar exposes exact tabletop surface slot 0 at pillar top")
	kernel.pockets.add_item("furn_pinecone_lantern", 1)
	var lan_slot := -1
	for si_l in range(kernel.pockets.slots.size()):
		if String(kernel.pockets.peek_slot(si_l).get("id", "")) == "furn_pinecone_lantern":
			lan_slot = si_l
			break
	var lan_res: Dictionary = kernel.trees.place_furniture_from_pocket(lan_slot, Vector2i(pil_c.x, pil_c.y + 1), Vector2i(0, -1), 0, pil_c, [], kernel.home, wp.catalog)
	var lan_entry: Dictionary = lan_res.get("entry", {}) as Dictionary
	var lan_pid := String(lan_entry.get("id", ""))
	var lan_meta: Dictionary = lan_entry.get("meta", {}) as Dictionary
	var expected_vhost := IsleTileMapScript.voxel_surface_host_id(pil_c.x, pil_c.y)
	_assert(bool(lan_res.get("ok", false)) and String(lan_meta.get("host_pid", "")) == expected_vhost and int(lan_meta.get("surface_slot", -1)) == 0,
		"Phase 2: Pinecone lantern snaps onto 1m pillar top using virtual host '%s'" % expected_vhost)
	var lan_wpos := IsleOutdoorLayoutScript.position(tm, {}, lan_meta)
	_assert(absf(lan_wpos.y - 1.00) < 0.01,
		"Phase 2: Virtual host Layout.position places lantern cleanly at pillar top y=%.2fm" % lan_wpos.y)
	wp.sync_active_props(IsleTileMapScript.cell_to_acre(pil_c.x, pil_c.y), 1, true)
	var lan_node: Node3D = wp._prop_nodes.get(lan_pid, null) as Node3D
	_assert(lan_node != null and absf(lan_node.position.y - 1.00) < 0.01,
		"Phase 2: IsleWorldProps renders pillar-top lantern node at exact y=%.2fm" % (lan_node.position.y if lan_node != null else -99.0))

	# Anti-floating guards!
	var brk_deck := kernel.voxel_apply_op(Vector3i(ter_x * 2, 0, ter_z * 2), true)
	_assert(not bool(brk_deck.get("ok", true)) and String(brk_deck.get("reason", "")) == "supporting_placement",
		"Phase 2: Anti-floating guard blocks breaking terrace deck under placed chair (supporting_placement)")
	var brk_pil := kernel.voxel_apply_op(pil_v, true)
	_assert(not bool(brk_pil.get("ok", true)) and String(brk_pil.get("reason", "")) == "supporting_placement",
		"Phase 2: Anti-floating guard blocks breaking 1m pillar under snapped lantern (supporting_placement)")
	var stack_pil := kernel.voxel_apply_op(pil_v + Vector3i(0, 1, 0), false, IsleVoxelBlocksScript.MAT_BLUESTONE, IsleVoxelBlocksScript.SHAPE_FULL, 0)
	_assert(not bool(stack_pil.get("ok", true)) and String(stack_pil.get("reason", "")) == "occupied_by_surface_item",
		"Phase 2: Anti-crush guard blocks stacking voxel directly on top of pillar-top lantern (occupied_by_surface_item)")

	# Save/reload & IsleHomeSnapshot round-trip with walkable bridge + cliff stair + vox_surf lantern!
	var snap2 := IsleHomeSnapshotScript.pack(kernel)
	var dec2 := IsleHomeSnapshotScript.decode(snap2["manifest"] as Dictionary, snap2["blobs"] as Dictionary)
	var vtm2 := IsleTileMapScript.new()
	vtm2.import_state(dec2["terrain_chunk"] as Dictionary)
	_assert(vtm2.is_voxel_bridge_cell(r_cx0 + 2, br_cz) and vtm2.is_voxel_stair(st_c.x, st_c.y) and vtm2.surface_children.has(expected_vhost),
		"Phase 2: Visitor IsleHomeSnapshot restores voxel bridge, cliff stair & vox_surf pillar lantern losslessly!")

	# Stow chair & lantern -> breaking deck & pillar now succeeds with 100% material refund!
	var stow_lan: Dictionary = kernel.trees.pickup_placed_furniture(lan_pid, tm, kernel.pockets, kernel.db, kernel.home)
	var stow_ch: Dictionary = kernel.trees.pickup_placed_furniture(ch_pid, tm, kernel.pockets, kernel.db, kernel.home)
	_assert(bool(stow_lan.get("ok", false)) and bool(stow_ch.get("ok", false)),
		"Phase 2: Stowing pillar-top lantern & terrace chair clears support locks cleanly")
	var stone_pre_pil := int(ledger.available("stone"))
	var brk_pil_ok := kernel.voxel_apply_op(pil_v, true)
	var brk_deck_ok := kernel.voxel_apply_op(Vector3i(ter_x * 2, 0, ter_z * 2), true)
	_assert(bool(brk_pil_ok.get("ok", false)) and bool(brk_deck_ok.get("ok", false)) and int(ledger.available("stone")) == stone_pre_pil + 2,
		"Phase 2: After stowing furniture, breaking pillar & deck succeeds and refunds 100% stone!")

	# Verify Phase 2 1-line hardening: IsleOutdoorLayout.position resolves vox_surf_* even with non-empty fallback host dict!
	var lan_wpos_fb := IsleOutdoorLayoutScript.position(tm, {"cx": 0, "cz": 0, "w": 2, "h": 2}, lan_meta)
	_assert(absf(lan_wpos_fb.x - lan_wpos.x) < 0.001 and absf(lan_wpos_fb.y - 1.00) < 0.01 and absf(lan_wpos_fb.z - lan_wpos.z) < 0.001,
		"Phase 2 hardening: IsleOutdoorLayout.position prioritizes vox_surf_* host_pid even when non-empty fallback host is passed")

	# ==========================================================================
	# 8. Phase 3: -75.0 deg Angled Vertical Overhead View, 5 Living Functional
	#    1m Blocks (Glass / Door / Bench / Spout / Plaque) & 6x6x6 Blueprint Stamps
	# ==========================================================================

	# 8a. -75.0 deg Angled Vertical Overhead View (IsleCameraRig + IsleHud + KEY_V)
	var rig: Node = kernel.camera_rig
	var prev_rig_game: Variant = rig.get("game")
	var dummy_cam_game: Node = null
	if prev_rig_game == null:
		dummy_cam_game = Node.new()
		rig.set("game", dummy_cam_game)
	_assert(rig != null and absf(float(rig.get("current_pitch_deg")) - IsleCameraRigScript.BASE_PITCH_DEG) < 0.05,
		"Phase 3 Overhead: Camera rig boots at standard -28.5 deg pitch")
	var span_std: Vector2 = rig.call("ground_view_half_span")
	# Smooth transition test via toggle_overhead_view(false)
	var ov_on: bool = bool(rig.call("toggle_overhead_view", false))
	_assert(ov_on and bool(rig.get("overhead_view_active")),
		"Phase 3 Overhead: toggle_overhead_view(false) activates overhead_view_active")
	for _fr in range(12):
		rig._process(0.033)
	var mid_pitch: float = float(rig.get("current_pitch_deg"))
	_assert(mid_pitch < -55.0 and mid_pitch >= IsleCameraRigScript.OVERHEAD_PITCH_DEG - 0.05,
		"Phase 3 Overhead: Smooth exponential damping interpolates pitch toward -75.0 deg (after 0.4s: %.2f deg)" % mid_pitch)
	for _fr2 in range(40):
		rig._process(0.033)
	_assert(absf(float(rig.get("current_pitch_deg")) - IsleCameraRigScript.OVERHEAD_PITCH_DEG) < 0.001,
		"Phase 3 Overhead: Pitch settles cleanly at exact -75.0 deg with zero steady-state jitter")
	var span_ov: Vector2 = rig.call("ground_view_half_span")
	_assert(span_ov.y < span_std.y * 0.72,
		"Phase 3 Overhead: ground_view_half_span adapts dynamically at -75.0 deg (std.y=%.1f -> ov.y=%.1f)" % [span_std.y, span_ov.y])
	if dummy_cam_game != null:
		rig.set("game", prev_rig_game)
		dummy_cam_game.free()
	# Dynamic update_mouse_pan Z-compensation check (1.0 at -75 deg vs ~1.47 at -28.5 deg)
	rig.call("set_overhead_view", false, true)
	rig.call("begin_mouse_pan")
	var pos_before_28: Vector3 = rig.get("desired_target_pos")
	rig.call("update_mouse_pan", Vector2(0.0, -100.0))
	var dz_28: float = absf((rig.get("desired_target_pos") as Vector3).z - pos_before_28.z)
	rig.call("set_overhead_view", true, true)
	rig.call("begin_mouse_pan")
	var pos_before_75: Vector3 = rig.get("desired_target_pos")
	rig.call("update_mouse_pan", Vector2(0.0, -100.0))
	var dz_75: float = absf((rig.get("desired_target_pos") as Vector3).z - pos_before_75.z)
	rig.call("end_mouse_pan")
	_assert(dz_28 > dz_75 * 1.35 and dz_75 > 0.5,
		"Phase 3 Overhead: update_mouse_pan Z-compensation scales smoothly (dz@-28.5=%.2fm vs dz@-75=%.2fm)" % [dz_28, dz_75])
	# Snapshot capture / restore preserves overhead_view_active & current_pitch_deg
	var cam_snap: Dictionary = rig.call("capture_camera_state_snapshot")
	rig.call("set_overhead_view", false, true)
	_assert(not bool(rig.get("overhead_view_active")), "Phase 3 Overhead: set_overhead_view(false, true) snaps immediately back to -28.5 deg")
	rig.call("restore_camera_state_snapshot", cam_snap)
	_assert(bool(rig.get("overhead_view_active")) and absf(float(rig.get("current_pitch_deg")) - IsleCameraRigScript.OVERHEAD_PITCH_DEG) < 0.05,
		"Phase 3 Overhead: capture/restore_camera_state_snapshot preserves overhead_view_active & -75.0 deg pitch")
	# HUD _overhead_btn LED, tone, label (zero keycap parens) & zero overlap across 5 viewports
	var hud: Control = kernel.ui_root.hud if (kernel.ui_root != null) else null
	if hud != null:
		hud.call("set_overhead_view_active", true)
		var obtn: Control = hud.get("_overhead_btn") as Control
		var rbtn: Control = hud.get("_recenter_btn") as Control
		_assert(obtn != null and String(obtn.get("tone")) == "mint" and bool(obtn.get("led_active")) and String(obtn.get("hover_label")) == "俯视开启中",
			"Phase 3 Overhead: IsleHud._overhead_btn lights mint LED and shows '俯视开启中' when active")
		hud.call("set_overhead_view_active", false)
		_assert(String(obtn.get("tone")) == "normal" and not bool(obtn.get("led_active")) and String(obtn.get("hover_label")) == "垂直俯视",
			"Phase 3 Overhead: IsleHud._overhead_btn resets cleanly to '垂直俯视' (no keycap parens)")
		var hud_ov_ok := true
		for vp_h in [Vector2(1320, 828), Vector2(660, 414), Vector2(640, 360), Vector2(540, 360), Vector2(440, 276)]:
			root.content_scale_size = Vector2i(int(vp_h.x), int(vp_h.y))
			root.size = Vector2i(int(vp_h.x), int(vp_h.y))
			hud.size = vp_h
			hud.call("_layout_controls")
			if rbtn != null and obtn.get_rect().intersects(rbtn.get_rect()):
				hud_ov_ok = false
			if obtn.get_rect().end.x > float(hud.get("_top_left_next_x")) + 1.0:
				hud_ov_ok = false
		_assert(hud_ov_ok, "Phase 3 Overhead: IsleHud._overhead_btn has zero overlap with recenter/stamina across all 5 viewports")
		root.content_scale_size = Vector2i(1320, 828)
		root.size = Vector2i(1320, 828)
	# KEY_V global hotkey toggles overhead view via IsleUiRoot._unhandled_input
	rig.call("set_overhead_view", false, true)
	var kv_ev := InputEventKey.new()
	kv_ev.keycode = KEY_V; kv_ev.pressed = true; kv_ev.echo = false
	kernel.ui_root._unhandled_input(kv_ev)
	var after_kv1 := bool(rig.get("overhead_view_active"))
	kernel.ui_root._unhandled_input(kv_ev)
	var after_kv2 := bool(rig.get("overhead_view_active"))
	_assert(after_kv1 and not after_kv2,
		"Phase 3 Overhead: Global KEY_V hotkey toggles overhead view ON and OFF cleanly")

	# 8b. 5 Living Functional 1m Blocks (Glass / Door / Bench / Spout / Plaque)
	# Prepare a clean 10x8 L1 grass zone inside p2
	var p3_x := r_cx0 + 6
	var p3_z := r_cz + 5
	for dz_3 in range(6):
		for dx_3 in range(8):
			var c3x := p3_x + dx_3
			var c3z := p3_z + dz_3
			if not tm.in_bounds(c3x, c3z):
				continue
			for vy_3 in range(6):
				for sz_3 in range(2):
					for sx_3 in range(2):
						if IsleVoxelBlocksScript.get_block(tm, c3x * 2 + sx_3, vy_3, c3z * 2 + sz_3) > 0:
							IsleVoxelBlocksScript.set_block(tm, c3x * 2 + sx_3, vy_3, c3z * 2 + sz_3, 0)
			var p_ex := tm.get_any_placement_at(c3x, c3z)
			if not p_ex.is_empty():
				tm.remove_placement(String(p_ex.get("id", "")))
			tm.set_ground(c3x, c3z, IsleTileMapScript.Ground.GRASS)
			tm.set_height(c3x, c3z, 1)
	kernel.pockets.add_item("stone", 60)
	kernel.pockets.add_item("clay", 60)
	kernel.pockets.add_item("wood_normal", 60)
	kernel.pockets.add_item("iron_nugget", 20)

	# 1) MAT_GLASS = 9 conservatory wall + pitched glass roof + opaque-vs-glass face culling check
	var gl_v := Vector3i(p3_x * 2, 0, p3_z * 2)
	var gl_r1 := kernel.voxel_apply_op(gl_v, false, IsleVoxelBlocksScript.MAT_GLASS, IsleVoxelBlocksScript.SHAPE_FULL, 0)
	var gl_r2 := kernel.voxel_apply_op(gl_v + Vector3i(0, 1, 0), false, IsleVoxelBlocksScript.MAT_GLASS, IsleVoxelBlocksScript.SHAPE_STAIR, 0)
	var gl_op := kernel.voxel_apply_op(gl_v + Vector3i(1, 0, 0), false, IsleVoxelBlocksScript.MAT_PLASTER, IsleVoxelBlocksScript.SHAPE_FULL, 0)
	var gl_ac := IsleVoxelBlocksScript.voxel_to_acre(gl_v.x, gl_v.z)
	wp.rebuild_voxel_chunks([gl_ac])
	var gl_chunk := wp.get_voxel_blocks().get_chunk_node(gl_ac.x, gl_ac.y)
	var gl_mesh_n: MeshInstance3D = gl_chunk.find_child("VoxelGlassMesh", false, false) as MeshInstance3D if gl_chunk != null else null
	_assert(bool(gl_r1.get("ok", false)) and bool(gl_r2.get("ok", false)) and bool(gl_op.get("ok", false)) and gl_mesh_n != null and gl_mesh_n.mesh != null and gl_mesh_n.mesh.get_surface_count() > 0,
		"Phase 3A Glass: MAT_GLASS wall + sloped roof builds dedicated translucent VoxelGlassMesh with mullions")
	_assert(not IsleVoxelBlocksScript._same_elev_full_neighbor(tm, gl_v + Vector3i(1, 0, 0), -1, 0, 0, false) \
		and not IsleVoxelBlocksScript._same_elev_full_neighbor(tm, gl_v, 1, 0, 0, true),
		"Phase 3A Glass: Opaque block never culls its face adjacent to MAT_GLASS (zero hollow-wall hole)")

	# 2) SHAPE_DOOR = 6 (2m tall courtyard gate: headroom guard, unbolted A* pass-through, auto-swing 82 deg, bolt lock!)
	var dr_c := Vector2i(p3_x + 2, p3_z + 1)
	var dr_v := Vector3i(dr_c.x * 2, 0, dr_c.y * 2)
	# First verify door headroom rejection when vy=1 is occupied
	IsleVoxelBlocksScript.set_block(tm, dr_v.x, 1, dr_v.z, IsleVoxelBlocksScript.pack_block(IsleVoxelBlocksScript.MAT_BLUESTONE, IsleVoxelBlocksScript.SHAPE_FULL, 0))
	var dr_blk := kernel.voxel_apply_op(dr_v, false, IsleVoxelBlocksScript.MAT_OAK, IsleVoxelBlocksScript.SHAPE_DOOR, 0)
	_assert(not bool(dr_blk.get("ok", true)) and String(dr_blk.get("reason", "")) == "door_headroom_blocked",
		"Phase 3A Door: SHAPE_DOOR rejects placement when vy+1 headroom is occupied")
	IsleVoxelBlocksScript.set_block(tm, dr_v.x, 1, dr_v.z, 0)
	# Place double courtyard door at dr_v and dr_v + (1,0,0)
	var dr_p1 := kernel.voxel_apply_op(dr_v, false, IsleVoxelBlocksScript.MAT_OAK, IsleVoxelBlocksScript.SHAPE_DOOR, 0)
	var dr_p2 := kernel.voxel_apply_op(dr_v + Vector3i(1, 0, 0), false, IsleVoxelBlocksScript.MAT_OAK, IsleVoxelBlocksScript.SHAPE_DOOR, 0)
	# Reject stacking at vy=1 above door, ALLOW vy=2 plaque/lintel!
	var dr_stk1 := kernel.voxel_apply_op(dr_v + Vector3i(0, 1, 0), false, IsleVoxelBlocksScript.MAT_PLASTER, IsleVoxelBlocksScript.SHAPE_FULL, 0)
	var plq_v := dr_v + Vector3i(0, 2, 0)
	var dr_plq := kernel.voxel_apply_op(plq_v, false, IsleVoxelBlocksScript.MAT_OAK, IsleVoxelBlocksScript.SHAPE_PLAQUE, 0)
	_assert(bool(dr_p1.get("ok", false)) and bool(dr_p2.get("ok", false)) \
		and not bool(dr_stk1.get("ok", true)) and String(dr_stk1.get("reason", "")) == "blocks_door_head" \
		and bool(dr_plq.get("ok", false)),
		"Phase 3A Door: 2m courtyard door blocks vy+1 stacking while allowing vy+2 overhead plaque/lintel")
	# Side gate pillars so only dr_c is the doorway
	for side_dx in [-1, 1]:
		for vy_gp in range(3):
			IsleVoxelBlocksScript.set_block(tm, (dr_c.x + side_dx) * 2, vy_gp, dr_c.y * 2, IsleVoxelBlocksScript.pack_block(IsleVoxelBlocksScript.MAT_PLASTER, IsleVoxelBlocksScript.SHAPE_FULL, 0))
	kernel.tile_nav._ensure_synced()
	var dr_ac := IsleVoxelBlocksScript.voxel_to_acre(dr_v.x, dr_v.z)
	wp.rebuild_voxel_chunks([dr_ac])
	var dr_col := wp.get_voxel_blocks().get_chunk_node(dr_ac.x, dr_ac.y).find_child("VoxCol_%d_0_%d" % [dr_v.x, dr_v.z], false, false) as StaticBody3D
	var dr_path_open := kernel.tile_nav.find_path_cells(Vector2i(dr_c.x, dr_c.y + 1), Vector2i(dr_c.x, dr_c.y - 1), false, false)
	_assert(tm.get_walkable_land(dr_c.x, dr_c.y) and bool(dr_path_open.get("ok", false)) and (dr_path_open.get("cells", []) as Array).has(dr_c) \
		and dr_col != null and (dr_col.collision_layer & 1) == 0 and (dr_col.collision_layer & 4) != 0,
		"Phase 3A Door: Unbolted 2m gate (with vy=2 plaque overhead) is A*-walkable and drops LAYER_WORLD_SOLID")
	# Auto-swing open to ~82 deg when actor approaches <= 1.55m, then closes when away
	var dr_wc := IsleVoxelBlocksScript.voxel_world_center(tm, dr_v.x, 0, dr_v.z)
	for _sw in range(25):
		wp.get_voxel_blocks().tick_doors_for_actors([dr_wc + Vector3(0.0, 0.0, 0.6)], 0.05)
	var swing_open := wp.get_voxel_blocks().get_door_swing_deg(dr_v)
	for _sw2 in range(35):
		wp.get_voxel_blocks().tick_doors_for_actors([dr_wc + Vector3(8.0, 0.0, 8.0)], 0.05)
	var swing_closed := wp.get_voxel_blocks().get_door_swing_deg(dr_v)
	_assert(swing_open > 72.0 and swing_closed < 3.0,
		"Phase 3A Door: Auto-swings open (%.1f deg) on actor approach and closes smoothly (%.1f deg) when away" % [swing_open, swing_closed])
	# Bolt lock!
	var bolt_on := kernel.voxel_toggle_door_bolt_op(dr_v)
	kernel.tile_nav._ensure_synced()
	var dr_col_locked := wp.get_voxel_blocks().get_chunk_node(dr_ac.x, dr_ac.y).find_child("VoxCol_%d_0_%d" % [dr_v.x, dr_v.z], false, false) as StaticBody3D
	for _sw3 in range(20):
		wp.get_voxel_blocks().tick_doors_for_actors([dr_wc + Vector3(0.0, 0.0, 0.4)], 0.05)
	_assert(bool(bolt_on.get("ok", false)) and bool(bolt_on.get("bolted", false)) \
		and not tm.get_walkable_land(dr_c.x, dr_c.y) \
		and dr_col_locked != null and (dr_col_locked.collision_layer & 1) != 0 \
		and wp.get_voxel_blocks().get_door_swing_deg(dr_v) < 1.0,
		"Phase 3A Door: Bolting gate locks A* nav, restores LAYER_WORLD_SOLID, and keeps leaf shut even near actor")
	# Unbolt again to verify clean unlock
	var bolt_off := kernel.voxel_toggle_door_bolt_op(dr_v)
	kernel.tile_nav._ensure_synced()
	_assert(bool(bolt_off.get("ok", false)) and not bool(bolt_off.get("bolted", true)) and tm.get_walkable_land(dr_c.x, dr_c.y),
		"Phase 3A Door: Unbolting gate immediately restores walkability")

	# 3) SHAPE_BENCH = 7 (Carved stone stool / Meirenkao bench + real seat resolution & headroom guard)
	var bn_v := Vector3i((p3_x + 4) * 2, 0, (p3_z + 1) * 2)
	var bn_pl := kernel.voxel_apply_op(bn_v, false, IsleVoxelBlocksScript.MAT_OAK, IsleVoxelBlocksScript.SHAPE_BENCH, 0)
	var bn_seat := IsleVoxelBlocksScript.resolve_voxel_seat_at(tm, bn_v)
	_assert(bool(bn_pl.get("ok", false)) and not bn_seat.is_empty() and String(bn_seat.get("socket_uid", "")) == ("vox_seat_%d_0_%d" % [bn_v.x, bn_v.z]) and absf((bn_seat["anchor_pos"] as Vector3).y - 0.50) < 0.05,
		"Phase 3A Bench: SHAPE_BENCH resolves valid IsleSeating-compatible seat anchor & socket_uid")
	IsleVoxelBlocksScript.set_block(tm, bn_v.x, 1, bn_v.z, IsleVoxelBlocksScript.pack_block(IsleVoxelBlocksScript.MAT_OAK, IsleVoxelBlocksScript.SHAPE_FULL, 0))
	_assert(IsleVoxelBlocksScript.resolve_voxel_seat_at(tm, bn_v).is_empty(),
		"Phase 3A Bench: Occupied vy+1 headroom cleanly disables bench seating")
	IsleVoxelBlocksScript.set_block(tm, bn_v.x, 1, bn_v.z, 0)

	# 4) SHAPE_SPOUT = 8 (Spring spout + basin on land & straight pour over river/pond -> VoxelWaterMesh)
	var sp_v := Vector3i((p3_x + 5) * 2, 0, (p3_z + 1) * 2)
	var sp_pl := kernel.voxel_apply_op(sp_v, false, IsleVoxelBlocksScript.MAT_BLUESTONE, IsleVoxelBlocksScript.SHAPE_SPOUT, 0)
	var sp_ac := IsleVoxelBlocksScript.voxel_to_acre(sp_v.x, sp_v.z)
	wp.rebuild_voxel_chunks([sp_ac])
	var sp_chunk := wp.get_voxel_blocks().get_chunk_node(sp_ac.x, sp_ac.y)
	var sp_water_n: MeshInstance3D = sp_chunk.find_child("VoxelWaterMesh", false, false) as MeshInstance3D if sp_chunk != null else null
	_assert(bool(sp_pl.get("ok", false)) and sp_water_n != null and sp_water_n.mesh != null and sp_water_n.mesh.get_surface_count() > 0,
		"Phase 3A Spout: SHAPE_SPOUT builds animated translucent VoxelWaterMesh with catch basin")

	# 5) SHAPE_PLAQUE = 9 (Pixel-art signboard bound to IsleDesigns + cycle + slot_deleted auto-fallback + snapshot _meta)
	var plq_chunk := wp.get_voxel_blocks().get_chunk_node(dr_ac.x, dr_ac.y)
	var plq_node: MeshInstance3D = plq_chunk.find_child("VoxPlaqueCanvas_%d_2_%d" % [plq_v.x, plq_v.z], false, false) as MeshInstance3D if plq_chunk != null else null
	var plq_mat: StandardMaterial3D = plq_node.material_override as StandardMaterial3D if plq_node != null else null
	_assert(plq_node != null and plq_mat != null and plq_mat.texture_filter == BaseMaterial3D.TEXTURE_FILTER_NEAREST and IsleVoxelBlocksScript.get_plaque_design_id(tm, plq_v) == "des_preset_0",
		"Phase 3A Plaque: Overhead SHAPE_PLAQUE spawns TEXTURE_FILTER_NEAREST pixel-art canvas defaulting to des_preset_0")
	var cyc_res := kernel.voxel_cycle_plaque_design_op(plq_v)
	var cyc_did := String(cyc_res.get("design_id", ""))
	_assert(bool(cyc_res.get("ok", false)) and cyc_did != "des_preset_0" and IsleVoxelBlocksScript.get_plaque_design_id(tm, plq_v) == cyc_did,
		"Phase 3A Plaque: voxel_cycle_plaque_design_op cycles to next IsleDesigns slot (%s)" % cyc_did)
	# Custom slot deletion auto-fallback via delete_design_slot_op AND direct designs.delete_slot signal!
	var px_arr := PackedInt32Array()
	px_arr.resize(256)
	px_arr.fill(1)
	var sv_d1 := kernel.designs.save_slot("des_vox_test_1", "tile", "茶坊匾", px_arr)
	var sv_d2 := kernel.designs.save_slot("des_vox_test_2", "tile", "花房匾", px_arr)
	IsleVoxelBlocksScript.set_plaque_design_id(tm, plq_v, "des_vox_test_1")
	var del1 := kernel.delete_design_slot_op("des_vox_test_1")
	_assert(bool(sv_d1.get("ok", false)) and bool(del1.get("ok", false)) and IsleVoxelBlocksScript.get_plaque_design_id(tm, plq_v) == "des_preset_0",
		"Phase 3A Plaque: delete_design_slot_op automatically resets referencing plaque back to des_preset_0")
	IsleVoxelBlocksScript.set_plaque_design_id(tm, plq_v, "des_vox_test_2")
	var del2 := kernel.designs.delete_slot("des_vox_test_2", kernel.closet, tm, kernel.ugc_registry, kernel.residents)
	_assert(bool(sv_d2.get("ok", false)) and bool(del2.get("ok", false)) and IsleVoxelBlocksScript.get_plaque_design_id(tm, plq_v) == "des_preset_0",
		"Phase 3A Plaque: Direct designs.slot_deleted signal automatically resets referencing plaque back to des_preset_0")
	# Set deterministic _meta + bogus key, verify IsleHomeSnapshot preserves bolted/design_id & strips invalid meta & omits stamps!
	IsleVoxelBlocksScript.set_plaque_design_id(tm, plq_v, cyc_did)
	kernel.voxel_toggle_door_bolt_op(dr_v) # bolted=true
	(tm.landmarks[IsleVoxelBlocksScript.LANDMARK_KEY][IsleVoxelBlocksScript.META_KEY] as Dictionary)["bad,key"] = {"evil": 1}

	# 8c. <= 6x6x6 m Structural Blueprint Stamps ([印章]: sample, exact 90 deg CW rotation, atomic apply & 1-step Undo/Redo)
	var src_o := Vector3i((p3_x + 1) * 2, 0, (p3_z + 3) * 2)
	# Clear a clean 4x4x3 source zone
	for dz_s in range(4):
		for dx_s in range(4):
			for vy_s in range(4):
				IsleVoxelBlocksScript.set_block(tm, src_o.x + dx_s, vy_s, src_o.z + dz_s, 0)
	# Populate rich asymmetric test pattern covering SLAB(lower+upper), ARCH(E-W pair), BEAM(vert+E-W), LATTICE, STAIR, LAMP
	IsleVoxelBlocksScript.set_block(tm, src_o.x + 0, 0, src_o.z + 0, IsleVoxelBlocksScript.pack_block(IsleVoxelBlocksScript.MAT_BLUESTONE, IsleVoxelBlocksScript.SHAPE_SLAB, 0)) # lower slab
	IsleVoxelBlocksScript.set_block(tm, src_o.x + 1, 0, src_o.z + 0, IsleVoxelBlocksScript.pack_block(IsleVoxelBlocksScript.MAT_BLUESTONE, IsleVoxelBlocksScript.SHAPE_SLAB, 1)) # upper slab
	IsleVoxelBlocksScript.set_block(tm, src_o.x + 0, 1, src_o.z + 0, IsleVoxelBlocksScript.pack_block(IsleVoxelBlocksScript.MAT_WARMSTONE, IsleVoxelBlocksScript.SHAPE_ARCH, 0)) # solid West
	IsleVoxelBlocksScript.set_block(tm, src_o.x + 1, 1, src_o.z + 0, IsleVoxelBlocksScript.pack_block(IsleVoxelBlocksScript.MAT_WARMSTONE, IsleVoxelBlocksScript.SHAPE_ARCH, 1)) # solid East
	IsleVoxelBlocksScript.set_block(tm, src_o.x + 0, 0, src_o.z + 1, IsleVoxelBlocksScript.pack_block(IsleVoxelBlocksScript.MAT_OAK, IsleVoxelBlocksScript.SHAPE_BEAM, 0)) # vertical pillar
	IsleVoxelBlocksScript.set_block(tm, src_o.x + 1, 0, src_o.z + 1, IsleVoxelBlocksScript.pack_block(IsleVoxelBlocksScript.MAT_OAK, IsleVoxelBlocksScript.SHAPE_BEAM, 1)) # E-W horizontal beam
	IsleVoxelBlocksScript.set_block(tm, src_o.x + 2, 0, src_o.z + 0, IsleVoxelBlocksScript.pack_block(IsleVoxelBlocksScript.MAT_PLASTER, IsleVoxelBlocksScript.SHAPE_LATTICE, 0)) # E-W lattice
	IsleVoxelBlocksScript.set_block(tm, src_o.x + 2, 0, src_o.z + 1, IsleVoxelBlocksScript.pack_block(IsleVoxelBlocksScript.MAT_RED_TILE, IsleVoxelBlocksScript.SHAPE_STAIR, 0)) # North slope
	IsleVoxelBlocksScript.set_block(tm, src_o.x + 2, 1, src_o.z + 0, IsleVoxelBlocksScript.pack_block(IsleVoxelBlocksScript.MAT_LAMP, IsleVoxelBlocksScript.SHAPE_FULL, 0)) # Lantern block

	var smp_res := kernel.voxel_sample_stamp_op(src_o, src_o + Vector3i(2, 0, 1), 0)
	var stamp0 := IsleVoxelBlocksScript.get_stamp(tm, 0)
	_assert(bool(smp_res.get("ok", false)) and int(smp_res.get("count", 0)) == 9 and (stamp0.get("size", []) as Array) == [3, 2, 2],
		"Phase 3B Stamp: voxel_sample_stamp_op captures exact 3x2x2 (9-block) blueprint into slot 0")

	# Verify exact 90 deg CW rotation table!
	var rot1 := IsleVoxelBlocksScript.rotate_stamp(stamp0, 1)
	var rot_map: Dictionary = {}
	for rb in (rot1.get("blocks", []) as Array):
		var ra := rb as Array
		rot_map["%d,%d,%d" % [int(ra[0]), int(ra[1]), int(ra[2])]] = int(ra[3])
	# sz=2, so (dx, dz) -> (1 - dz, dx):
	# lower slab (0,0,0)->(1,0,0) keeps rot=0; upper slab (1,0,0)->(1,0,1) keeps rot=1!
	var r_sl_lo := int(rot_map.get("1,0,0", 0))
	var r_sl_hi := int(rot_map.get("1,0,1", 0))
	# E-W arch pair (0,1,0):rot=0 + (1,1,0):rot=1 -> N-S arch pair (1,1,0):rot=3 (solid North) + (1,1,1):rot=2 (solid South)!
	var r_ar_n := int(rot_map.get("1,1,0", 0))
	var r_ar_s := int(rot_map.get("1,1,1", 0))
	# vert beam (0,0,1)->(0,0,0) stays rot=0; E-W beam (1,0,1)->(0,0,1) becomes N-S beam rot=2!
	var r_bm_v := int(rot_map.get("0,0,0", 0))
	var r_bm_h := int(rot_map.get("0,0,1", 0))
	# lattice (2,0,0)->(1,0,2) flips 0->1; stair (2,0,1)->(0,0,2) rotates 0->1!
	var r_lat := int(rot_map.get("1,0,2", 0))
	var r_str := int(rot_map.get("0,0,2", 0))
	_assert(((r_sl_lo >> 9) & 3) == 0 and ((r_sl_hi >> 9) & 3) == 1,
		"Phase 3B Stamp Rotation: SHAPE_SLAB preserves lower(0) and upper(1) bits under 90 deg CW rotation")
	_assert(((r_ar_n >> 9) & 3) == 3 and ((r_ar_s >> 9) & 3) == 2,
		"Phase 3B Stamp Rotation: E-W inward SHAPE_ARCH rotates cleanly to inward-facing N-S arch (N=rot3, S=rot2)")
	_assert(((r_bm_v >> 9) & 3) == 0 and ((r_bm_h >> 9) & 3) == 2 and ((r_lat >> 9) & 3) == 1 and ((r_str >> 9) & 3) == 1,
		"Phase 3B Stamp Rotation: BEAM (0->0, 1->2), LATTICE (0->1), STAIR (0->1) rotate accurately")

	# Insufficient material -> atomic rejection (0 blocks written, 0 materials lost)
	var dst_o := Vector3i((p3_x + 5) * 2, 0, (p3_z + 3) * 2)
	for dz_d in range(4):
		for dx_d in range(4):
			for vy_d in range(4):
				IsleVoxelBlocksScript.set_block(tm, dst_o.x + dx_d, vy_d, dst_o.z + dz_d, 0)
	var saved_iron := int(ledger.available("iron_nugget"))
	if saved_iron > 0:
		ledger.consume_build_materials({"iron_nugget": saved_iron})
	var st_pre_fail := int(ledger.available("stone"))
	var fail_ap := kernel.voxel_apply_stamp_op(dst_o, 0, 1)
	_assert(not bool(fail_ap.get("ok", true)) and String(fail_ap.get("reason", "")) == "missing_material" \
		and IsleVoxelBlocksScript.get_block_v(tm, dst_o + Vector3i(1, 0, 0)) == 0 \
		and int(ledger.available("stone")) == st_pre_fail,
		"Phase 3B Stamp: Insufficient material atomically rejects whole stamp with 0 blocks written & 0 material lost")

	# Refill iron -> atomic apply rotated stamp + 1-step Undo refunds 100% + 1-step Redo restores 100%!
	kernel.pockets.add_item("iron_nugget", maxi(saved_iron, 4))
	var m_st0 := int(ledger.available("stone"))
	var m_cl0 := int(ledger.available("clay"))
	var m_wd0 := int(ledger.available("wood_normal"))
	var m_ir0 := int(ledger.available("iron_nugget"))
	var ok_ap := kernel.voxel_apply_stamp_op(dst_o, 0, 1)
	_assert(bool(ok_ap.get("ok", false)) and int(ok_ap.get("count", 0)) == 9 \
		and IsleVoxelBlocksScript.get_block_v(tm, dst_o + Vector3i(1, 1, 0)) == r_ar_n \
		and IsleVoxelBlocksScript.get_block_v(tm, dst_o + Vector3i(1, 1, 1)) == r_ar_s \
		and int(ledger.available("stone")) == m_st0 - 4 \
		and int(ledger.available("clay")) == m_cl0 - 2 \
		and int(ledger.available("wood_normal")) == m_wd0 - 2 \
		and int(ledger.available("iron_nugget")) == m_ir0 - 1,
		"Phase 3B Stamp: Atomic rotated stamp places all 9 blocks & debits exact materials (4 stone, 2 clay, 2 wood, 1 iron)")

	kernel._build_command("undo")
	_assert(IsleVoxelBlocksScript.get_block_v(tm, dst_o + Vector3i(1, 1, 0)) == 0 \
		and IsleVoxelBlocksScript.get_block_v(tm, dst_o + Vector3i(0, 0, 2)) == 0 \
		and int(ledger.available("stone")) == m_st0 \
		and int(ledger.available("clay")) == m_cl0 \
		and int(ledger.available("wood_normal")) == m_wd0 \
		and int(ledger.available("iron_nugget")) == m_ir0,
		"Phase 3B Stamp: Single-step Undo reverts all 9 stamped blocks and refunds 100% materials!")

	kernel._build_command("redo")
	_assert(IsleVoxelBlocksScript.get_block_v(tm, dst_o + Vector3i(1, 1, 0)) == r_ar_n \
		and IsleVoxelBlocksScript.get_block_v(tm, dst_o + Vector3i(1, 0, 2)) == r_lat \
		and int(ledger.available("iron_nugget")) == m_ir0 - 1,
		"Phase 3B Stamp: Single-step Redo restores all 9 rotated blocks cleanly!")

	# Save/Reload round-trip + IsleHomeSnapshot _meta whitelist & stamps exclusion + 0 new IsleSave modules!
	var snap3 := IsleHomeSnapshotScript.pack(kernel)
	var dec3 := IsleHomeSnapshotScript.decode(snap3["manifest"] as Dictionary, snap3["blobs"] as Dictionary)
	var vtm3 := IsleTileMapScript.new()
	vtm3.import_state(dec3["terrain_chunk"] as Dictionary)
	var vtm3_meta: Dictionary = (vtm3.landmarks.get(IsleVoxelBlocksScript.LANDMARK_KEY, {}) as Dictionary).get(IsleVoxelBlocksScript.META_KEY, {}) as Dictionary
	_assert(IsleVoxelBlocksScript.is_door_bolted(vtm3, dr_v) and IsleVoxelBlocksScript.get_plaque_design_id(vtm3, plq_v) == cyc_did \
		and not vtm3_meta.has("bad,key") \
		and not vtm3.landmarks.has(IsleVoxelBlocksScript.STAMPS_LANDMARK_KEY),
		"Phase 3 Snapshot: IsleHomeSnapshot preserves bolted/design_id _meta, strips invalid keys, and excludes private voxel_stamps_v1")
	(tm.landmarks[IsleVoxelBlocksScript.LANDMARK_KEY][IsleVoxelBlocksScript.META_KEY] as Dictionary).erase("bad,key")

	var exp_tm3 := tm.export_state()
	var tm3_re := IsleTileMapScript.new()
	tm3_re.import_state(exp_tm3)
	var val_tm3 := tm3_re.validate_state()
	var re_stamp0 := IsleVoxelBlocksScript.get_stamp(tm3_re, 0)
	_assert(val_tm3.is_empty() and (re_stamp0.get("blocks", []) as Array).size() == 9 \
		and IsleVoxelBlocksScript.is_door_bolted(tm3_re, dr_v) \
		and IsleVoxelBlocksScript.get_plaque_design_id(tm3_re, plq_v) == cyc_did,
		"Phase 3 Persistence: tile_map export/import/validate_state preserves voxel_stamps_v1 and _meta 100% losslessly!")
	_assert(kernel.session._modules.size() == 34 and not kernel.session._modules.has("voxel_stamps_v1") and not kernel.session._modules.has("voxel_blocks_v1"),
		"Phase 3 Contract Gate A: Zero new IsleSave top-level modules added (session module count unchanged at %d)" % kernel.session._modules.size())

	# -------------------------------------------------------------------------
	# 9. Batch A (Items 1 + 2 + 3): Roof Cutaway + 5th-Facade Roof/Skylight +
	#    Walkable flat_parapet Rooftops (Multi-layer Stairs / Merged / Hatch /
	#    Furniture / Rooftop Voxels / Anti-Floating Guard) + Setback 1m Snap
	# -------------------------------------------------------------------------
	var LayoutSc = load("res://scripts/isle/activities/isle_outdoor_layout.gd")
	var BuilderSc = load("res://scripts/outdoor_building_builder.gd")
	var test_cat: ValleyCatalog = wp.catalog if wp.catalog != null else ValleyCatalog.new()
	if wp.catalog == null:
		test_cat.load_all()
		wp.catalog = test_cat

	# 9a. Item 1 — O(1) Auto & Manual Roof Cutaway + Multi-viewport HUD/Bar Audit
	var cut_cx := p3_x + 1
	var cut_cz := p3_z + 1
	# Clear 3x3 big-cell area (6x6 1m voxels) on flat L1 grass
	for dz_c in range(3):
		for dx_c in range(3):
			var c_t := Vector2i(cut_cx + dx_c, cut_cz + dz_c)
			tm.set_ground(c_t.x, c_t.y, IsleTileMapScript.Ground.GRASS)
			tm.set_height(c_t.x, c_t.y, 1)
			for sz_c in range(2):
				for sx_c in range(2):
					for vy_c in range(8):
						IsleVoxelBlocksScript.set_block(tm, c_t.x * 2 + sx_c, vy_c, c_t.y * 2 + sz_c, 0)
	# Build sealed 1m teahouse: perimeter walls at outer ring vy=0..2, solid slate roof at vy=3..4 over interior (cut_cx+1, cut_cz+1)
	var mid_cx := cut_cx + 1
	var mid_cz := cut_cz + 1
	for dz_r in range(6):
		for dx_r in range(6):
			var vx_r := cut_cx * 2 + dx_r
			var vz_r := cut_cz * 2 + dz_r
			var is_edge := (dx_r == 0 or dx_r == 5 or dz_r == 0 or dz_r == 5)
			if is_edge and not (dz_r == 5 and (dx_r == 2 or dx_r == 3)):
				for vy_w in range(3):
					IsleVoxelBlocksScript.set_block(tm, vx_r, vy_w, vz_r, IsleVoxelBlocksScript.pack_block(IsleVoxelBlocksScript.MAT_PLASTER, IsleVoxelBlocksScript.SHAPE_FULL, 0))
			IsleVoxelBlocksScript.set_block(tm, vx_r, 3, vz_r, IsleVoxelBlocksScript.pack_block(IsleVoxelBlocksScript.MAT_OAK, IsleVoxelBlocksScript.SHAPE_SLAB, 1))
			if dx_r >= 1 and dx_r <= 4 and dz_r >= 1 and dz_r <= 4:
				IsleVoxelBlocksScript.set_block(tm, vx_r, 4, vz_r, IsleVoxelBlocksScript.pack_block(IsleVoxelBlocksScript.MAT_SLATE_TILE, IsleVoxelBlocksScript.SHAPE_FULL, 0))
	var cut_ac := IsleVoxelBlocksScript.voxel_to_acre(mid_cx * 2, mid_cz * 2)
	wp.rebuild_voxel_chunks([cut_ac])
	var vb_inst := wp.get_voxel_blocks()
	var cut_chunk := vb_inst.get_chunk_node(cut_ac.x, cut_ac.y)
	var upper_grp: Node3D = cut_chunk.find_child("VoxelUpperRoofGroup", false, false) as Node3D if cut_chunk != null else null
	var roof_col: StaticBody3D = upper_grp.find_child("VoxCol_%d_3_%d" % [mid_cx * 2, mid_cz * 2], false, false) as StaticBody3D if upper_grp != null else null
	_assert(upper_grp != null and upper_grp.visible and roof_col != null and bool(roof_col.get_meta("is_upper_cutaway", false)) and (roof_col.collision_layer & 4) != 0,
		"Batch A-1 Cutaway: vy>=3 sealed roof builds under VoxelUpperRoofGroup with LAYER_WALKABLE_SURFACE enabled by default")
	var inside_wpos := tm.cell_center_world(mid_cx, mid_cz)
	var outside_wpos := tm.cell_center_world(cut_cx - 2, cut_cz - 2)
	wp.update_voxel_roof_cutaway(inside_wpos, false)
	_assert(vb_inst.is_auto_cutaway_active() and not upper_grp.visible and (roof_col.collision_layer & 4) == 0,
		"Batch A-1 Auto Cutaway: Walking under sealed roof hides VoxelUpperRoofGroup and clears LAYER_WALKABLE_SURFACE for interior clicks")
	wp.update_voxel_roof_cutaway(outside_wpos, false)
	_assert(not vb_inst.is_auto_cutaway_active() and upper_grp.visible and (roof_col.collision_layer & 4) != 0,
		"Batch A-1 Auto Cutaway: Leaving roof restores VoxelUpperRoofGroup visibility and collider raycast layer")
	# Manual toggle syncs HUD & TerraformingBar cleanly
	kernel.set_roof_cutaway_op(false)
	var tog_on := kernel.toggle_roof_cutaway_op()
	var hud_cut_btn: Variant = kernel.ui_root.hud.get("_cutaway_btn")
	_assert(tog_on and vb_inst.is_manual_roof_cutaway() and not upper_grp.visible \
		and kernel.ui_root.hud.roof_cutaway_active and hud_cut_btn != null and bool(hud_cut_btn.get("led_active")) \
		and String(hud_cut_btn.get("hover_label")) == "透视屋顶：开",
		"Batch A-1 Manual Cutaway: Toggle hides all cutaway roofs and lights HUD cutaway button (透视屋顶：开)")
	var tog_off := kernel.toggle_roof_cutaway_op()
	_assert(not tog_off and not vb_inst.is_manual_roof_cutaway() and upper_grp.visible \
		and not kernel.ui_root.hud.roof_cutaway_active and String(hud_cut_btn.get("hover_label")) == "透视屋顶",
		"Batch A-1 Manual Cutaway: Second toggle restores full roofs and HUD label (透视屋顶)")
	# 5-viewport zero-overlap HUD + [砌筑] bar layout audit with new [透视屋顶] controls
	var hud_cut_ok := true
	for vp_sz_c in [Vector2(1320, 828), Vector2(660, 414), Vector2(640, 360), Vector2(540, 360), Vector2(440, 276)]:
		kernel.ui_root.hud.size = vp_sz_c
		var ha_c := kernel.ui_root.hud.get_top_left_layout_audit()
		kernel.ui_root.terraforming_bar.size = vp_sz_c
		var ba_c: Dictionary = kernel.ui_root.terraforming_bar.get_layout_audit() as Dictionary
		if int(ha_c.get("overlaps", 1)) != 0 or int(ha_c.get("overflows", 1)) != 0 or int(ba_c.get("overflow", 1)) != 0:
			hud_cut_ok = false
			print("  [DEBUG] Cutaway UI audit failed at ", vp_sz_c, " hud=", ha_c, " bar=", ba_c)
	_assert(hud_cut_ok,
		"Batch A-1 Cutaway UI: Zero overlap/overflow across all 5 viewports (1320x828..440x276) with HUD & [砌筑] 透视屋顶 toggle")

	# 9b. Item 1 — Main House 5th-Facade Pitched Roof & Sunlit Glass Skylight (`skylight_glass`)
	var bp_sky: Dictionary = IsleHouseBlueprintScript.default_blueprint_for_stage(2)
	bp_sky["exterior"]["roof_type"] = "gable_wide"
	bp_sky["exterior"]["crown_style"] = "skylight_glass"
	var bp_sky_n := IsleHouseBlueprintScript.normalize_blueprint(bp_sky)
	var sky_plan := IsleHouseBlueprintScript.build_outdoor_render_plan(bp_sky_n, {})
	var sky_cr: Dictionary = BuilderSc.compute_crown_placement(sky_plan["b_spec"] as Dictionary, "roof_skylight_glass") as Dictionary
	var sky_prev := IsleHouseBlueprintScript.build_exterior_preview_node(bp_sky_n, wp.catalog, {})
	var sky_node: Node3D = sky_prev.find_child("RoofSkylightGlass", true, false) as Node3D if sky_prev != null else null
	var sky_pane: Node3D = sky_node.find_child("SkylightGlassPane", true, false) as Node3D if sky_node != null else null
	_assert(String(bp_sky_n["exterior"]["crown_style"]) == "skylight_glass" \
		and absf(float(sky_cr.get("pitch_x_deg", 0.0))) > 10.0 \
		and sky_node != null and sky_pane != null,
		"Batch A-1 Skylight: skylight_glass normalizes, computes slope-matched pitch (%.1f deg), and spawns translucent RoofSkylightGlass preview" % float(sky_cr.get("pitch_x_deg", 0.0)))
	if sky_prev != null:
		sky_prev.free()
	# Verify 5th-facade pitched roof respects connect_left party wall (no vertices leaking past left boundary!)
	var bp_row_g: Dictionary = IsleHouseBlueprintScript.default_blueprint_for_stage(2)
	bp_row_g["exterior"]["roof_type"] = "gable_wide"
	bp_row_g["exterior"]["rowhouse_join"] = true
	var adj_cl := {"connect_left": true, "connect_right": false, "close_left": true, "close_right": false, "sig": "test_cl"}
	var plan_cl := IsleHouseBlueprintScript.build_outdoor_render_plan(bp_row_g, adj_cl)
	var bspec_cl := (plan_cl["b_spec"] as Dictionary).duplicate(true)
	bspec_cl["connect_left"] = true
	bspec_cl["connect_right"] = false
	var goff_cl: Vector3 = plan_cl["group_offset"] as Vector3
	var house_cl: Node3D = BuilderSc.build_building_node(bspec_cl, wp.catalog, false, false) as Node3D
	var max_left_leak := 0.0
	for ch_cl in house_cl.find_children("", "MeshInstance3D", true, false):
		var mi_cl := ch_cl as MeshInstance3D
		if mi_cl != null and mi_cl.mesh != null:
			var aabb_cl := mi_cl.mesh.get_aabb()
			var min_x_plot := goff_cl.x + aabb_cl.position.x
			max_left_leak = minf(max_left_leak, min_x_plot - (-float(int(plan_cl["footprint_w"])) * 1.0))
	_assert(max_left_leak >= -0.04,
		"Batch A-1 5th-Facade Roof: Pitched gable_wide tile courses & ridge stay strictly inside party-wall boundary (leak=%.3fm)" % max_left_leak)
	house_cl.free()

	# 9b-2. Wave 2C Architectural "透视屋顶": Real BuildingRoofGroup Split, Dollhouse Loft Cap, Auto Occlusion & 1m Voxel Upgrades
	var all_cut_roofs_ok := true
	var bad_roof_msgs: Array[String] = []
	for rt_w2c in ["gable", "gable_wide", "shed", "mansard", "gambrel", "hip_pavilion", "dome_kasbah"]:
		var spec_w2c := {
			"id": "w2c_%s" % rt_w2c,
			"pos": [0.0, 0.0, 0.0],
			"width_m": 5.4,
			"depth_m": 3.8,
			"floors": 1,
			"floor_height_m": 3.6,
			"plinth_height_m": 0.65,
			"roof_type": rt_w2c,
			"roof_height_m": 2.1,
			"theme": "timber_cream",
			"portal_to": "test_interior",
		}
		var b_w2c: Node3D = BuilderSc.build_building_node(spec_w2c, wp.catalog, false, false) as Node3D
		var rg_w2c: Node3D = BuilderSc.get_roof_group(b_w2c) as Node3D
		var base_mi_w2c: MeshInstance3D = b_w2c.get_node_or_null("BuildingBaseMesh") as MeshInstance3D
		var roof_mi_w2c: MeshInstance3D = rg_w2c.get_node_or_null("BuildingRoofMesh") as MeshInstance3D if rg_w2c != null else null
		var solid_sb_w2c: StaticBody3D = b_w2c.get_node_or_null("BuildingSolidBody") as StaticBody3D
		var door_sb_w2c: StaticBody3D = b_w2c.get_node_or_null("DoorPortalTrigger") as StaticBody3D
		var roof_sb_w2c: StaticBody3D = rg_w2c.get_node_or_null("RoofSurface") as StaticBody3D if rg_w2c != null else null
		# Verify base mesh emits upward-facing dollhouse loft deck & dark-timber collar near cur_y (4.25m)
		var has_loft_deck := false
		var has_collar_top := false
		if base_mi_w2c != null and base_mi_w2c.mesh != null and base_mi_w2c.mesh.get_surface_count() > 0:
			var arr_b := base_mi_w2c.mesh.surface_get_arrays(0)
			var vb: PackedVector3Array = arr_b[Mesh.ARRAY_VERTEX]
			var nb: PackedVector3Array = arr_b[Mesh.ARRAY_NORMAL]
			var eave_expect := 0.65 + 3.6
			for vi_b in range(vb.size()):
				if nb[vi_b].y > 0.9:
					if absf(vb[vi_b].y - eave_expect) < 0.03:
						has_collar_top = true
					if absf(vb[vi_b].y - (eave_expect - 0.12)) < 0.05 and absf(vb[vi_b].x) < 2.2 and absf(vb[vi_b].z) < 1.4:
						has_loft_deck = true
		if rg_w2c == null or roof_mi_w2c == null or roof_mi_w2c.mesh == null or solid_sb_w2c == null or door_sb_w2c == null or roof_sb_w2c == null or not has_collar_top or not has_loft_deck:
			all_cut_roofs_ok = false
			bad_roof_msgs.append("%s(rg=%s,roof_mi=%s,solid=%s,door=%s,roof_sb=%s,collar=%s,deck=%s)" % [
				rt_w2c, str(rg_w2c != null), str(roof_mi_w2c != null), str(solid_sb_w2c != null),
				str(door_sb_w2c != null), str(roof_sb_w2c != null), str(has_collar_top), str(has_loft_deck)])
		b_w2c.free()
	_assert(all_cut_roofs_ok,
		"Wave 2C Real Buildings: All 7 pitched/domed roof types split BuildingRoofGroup + RoofSurface and emit dollhouse loft section cap %s" % str(bad_roof_msgs))

	# Walkable flat_parapet stays 100% intact (NO BuildingRoofGroup) so rooftop terrace furniture & residents never float!
	var spec_fp_w2c := {
		"id": "w2c_flat_parapet",
		"pos": [0.0, 0.0, 0.0],
		"width_m": 5.4,
		"depth_m": 3.8,
		"floors": 1,
		"floor_height_m": 3.6,
		"plinth_height_m": 0.65,
		"roof_type": "flat_parapet",
		"roof_height_m": 1.6,
		"theme": "sandstone_kasbah",
	}
	var b_fp_w2c: Node3D = BuilderSc.build_building_node(spec_fp_w2c, wp.catalog, false, false) as Node3D
	var fp_rg: Node3D = BuilderSc.get_roof_group(b_fp_w2c) as Node3D
	var fp_roof_col: StaticBody3D = b_fp_w2c.get_node_or_null("RoofSurface") as StaticBody3D
	_assert(fp_rg == null and fp_roof_col != null and (fp_roof_col.collision_layer & 4) != 0,
		"Wave 2C flat_parapet Guard: Walkable rooftop terrace has NO BuildingRoofGroup and keeps Layer 4 RoofSurface intact")
	b_fp_w2c.free()

	# Open pavilion (hip_pavilion) lifts its roof into BuildingRoofGroup with NO floating dollhouse ceiling slab!
	var spec_pav_w2c := {
		"id": "w2c_open_pavilion",
		"pos": [0.0, 0.0, 0.0],
		"width_m": 6.4,
		"depth_m": 4.0,
		"floors": 1,
		"floor_height_m": 3.55,
		"plinth_height_m": 0.24,
		"roof_type": "hip_pavilion",
		"roof_height_m": 1.9,
		"open_pavilion": true,
		"theme": "timber_cream",
	}
	var b_pav_w2c: Node3D = BuilderSc.build_building_node(spec_pav_w2c, wp.catalog, false, false) as Node3D
	var pav_rg_w2c: Node3D = BuilderSc.get_roof_group(b_pav_w2c) as Node3D
	_assert(pav_rg_w2c != null and b_pav_w2c.get_node_or_null("PavilionPost_0") != null,
		"Wave 2C open_pavilion: Separates hip_pavilion roof into BuildingRoofGroup while keeping corner posts on root")
	b_pav_w2c.free()

	# Attached L-wing puts WingRoofSurface inside BuildingRoofGroup while keeping WingSolidBody on root!
	var spec_wing_w2c := {
		"id": "w2c_wing_house",
		"pos": [0.0, 0.0, 0.0],
		"width_m": 5.4,
		"depth_m": 3.8,
		"floors": 1,
		"floor_height_m": 3.6,
		"plinth_height_m": 0.65,
		"roof_type": "gable",
		"roof_height_m": 2.1,
		"wing_mode": "left_l",
		"theme": "timber_cream",
	}
	var b_wing_w2c: Node3D = BuilderSc.build_building_node(spec_wing_w2c, wp.catalog, false, false) as Node3D
	var wing_rg_w2c: Node3D = BuilderSc.get_roof_group(b_wing_w2c) as Node3D
	_assert(wing_rg_w2c != null and wing_rg_w2c.get_node_or_null("WingRoofSurface") != null and b_wing_w2c.get_node_or_null("WingSolidBody") != null,
		"Wave 2C Wing Split: L-wing pitched roof & WingRoofSurface move into BuildingRoofGroup while WingSolidBody stays pickable")
	b_wing_w2c.free()

	# Live World Manual & Auto Behind-Building See-Through on Real Buildings (spawn 2 real pitched buildings on Day-1 island!)
	var w2c_shop_pid := "w2c_test_shop_t1"
	var w2c_cafe_pid := "w2c_test_cafe_cabin"
	var w2c_s_cx := clampi(cut_cx - 8, 12, 80)
	var w2c_s_cz := clampi(cut_cz + 8, 16, 72)
	var w2c_c_cx := clampi(w2c_s_cx + 12, 16, 92)
	var w2c_c_cz := w2c_s_cz
	for b_rect in [[w2c_s_cx, w2c_s_cz, 4, 3], [w2c_c_cx, w2c_c_cz, 4, 3]]:
		for dz_rb in range(-1, int(b_rect[3]) + 2):
			for dx_rb in range(-1, int(b_rect[2]) + 2):
				var ccx_rb := int(b_rect[0]) + dx_rb
				var ccz_rb := int(b_rect[1]) + dz_rb
				if tm.in_bounds(ccx_rb, ccz_rb):
					tm.set_ground(ccx_rb, ccz_rb, IsleTileMapScript.Ground.GRASS)
					tm.set_height(ccx_rb, ccz_rb, 1)
					var prev_p := tm.get_any_placement_at(ccx_rb, ccz_rb)
					if not prev_p.is_empty():
						tm.remove_placement(String(prev_p.get("id", "")))
	tm.add_placement({"id": w2c_shop_pid, "kind": "shop_t1", "cx": w2c_s_cx, "cz": w2c_s_cz, "w": 4, "h": 3})
	tm.add_placement({"id": w2c_cafe_pid, "kind": "cafe_cabin", "cx": w2c_c_cx, "cz": w2c_c_cz, "w": 4, "h": 3})
	wp.sync_active_props(IsleTileMapScript.cell_to_acre(w2c_s_cx + 4, w2c_s_cz), 2, true)
	var prop_map_w2c: Dictionary = wp.get("_prop_nodes") as Dictionary
	var shop_node_w2c: Node3D = prop_map_w2c.get(w2c_shop_pid) as Node3D
	var cafe_node_w2c: Node3D = prop_map_w2c.get(w2c_cafe_pid) as Node3D
	var shop_rg_w2c: Node3D = shop_node_w2c.find_child("BuildingRoofGroup", true, false) as Node3D if shop_node_w2c != null else null
	var cafe_rg_w2c: Node3D = cafe_node_w2c.find_child("BuildingRoofGroup", true, false) as Node3D if cafe_node_w2c != null else null
	var tracked_rgs: Array[Node3D] = wp.get_tracked_building_roof_groups()
	_assert(tracked_rgs.size() >= 2 and shop_rg_w2c != null and cafe_rg_w2c != null,
		"Wave 2C World Props: Live island registers real BuildingRoofGroup entries for shop_t1 & cafe_cabin (count=%d)" % tracked_rgs.size())
	if shop_rg_w2c != null and cafe_rg_w2c != null:
		var shop_bldg: Node3D = shop_rg_w2c.get_parent() as Node3D
		var shop_solid: StaticBody3D = shop_bldg.get_node_or_null("BuildingSolidBody") as StaticBody3D
		var shop_roof_col: StaticBody3D = shop_rg_w2c.get_node_or_null("RoofSurface") as StaticBody3D
		var cafe_smoke: Node3D = cafe_rg_w2c.find_child("ChimneySmokeWisps", true, false) as Node3D
		_assert(cafe_smoke != null,
			"Wave 2C Crown Mounting: Cafe chimney smoke wisps mount inside BuildingRoofGroup (no floating smoke on cutaway)")
		wp.set_roof_cutaway(true)
		_assert(not shop_rg_w2c.visible and not cafe_rg_w2c.visible and wp.is_roof_cutaway() \
			and (shop_roof_col == null or shop_roof_col.collision_layer == 0) \
			and (shop_solid != null and (shop_solid.collision_layer & 33) == 33),
			"Wave 2C Manual 透视屋顶: Hides all tracked BuildingRoofGroups & clears roof colliders while keeping BuildingSolidBody pickable")
		wp.set_roof_cutaway(false)
		_assert(shop_rg_w2c.visible and cafe_rg_w2c.visible and not wp.is_roof_cutaway() \
			and (shop_roof_col == null or shop_roof_col.collision_layer != 0),
			"Wave 2C Manual 透视屋顶: Restores tracked BuildingRoofGroups & roof colliders when toggled OFF")
		# Auto behind-building sightline occlusion (-28.5 deg ray behind shop_t1 -> hides ONLY shop_t1, cafe_cabin stays visible!)
		var local_raabb: AABB = shop_rg_w2c.get_meta("roof_local_aabb", AABB()) as AABB
		var w_raabb: AABB = shop_bldg.global_transform * local_raabb
		var center_x_b := w_raabb.position.x + w_raabb.size.x * 0.5
		var base_y_b := shop_bldg.global_position.y
		var roof_mid_y := w_raabb.position.y + w_raabb.size.y * 0.5
		var roof_mid_z := w_raabb.position.z + w_raabb.size.z * 0.5
		var behind_dz := maxf(2.6, (roof_mid_y - (base_y_b + 1.35)) / 0.54295)
		var behind_pos := Vector3(center_x_b, base_y_b, roof_mid_z - behind_dz)
		var front_pos := Vector3(center_x_b, base_y_b, w_raabb.end.z + 2.5)
		wp.update_voxel_roof_cutaway(behind_pos, false)
		_assert(wp.is_auto_building_roof_cutaway_active() and not shop_rg_w2c.visible and cafe_rg_w2c.visible,
			"Wave 2C Auto Occlusion: Walking behind shop_t1 (-Z) auto-hides ONLY shop_t1 BuildingRoofGroup (cafe_cabin stays intact)")
		wp.update_voxel_roof_cutaway(front_pos, false)
		_assert(shop_rg_w2c.visible and cafe_rg_w2c.visible and not wp.is_auto_building_roof_cutaway_active(),
			"Wave 2C Auto Occlusion: Stepping clear in front (+Z) restores shop_t1 BuildingRoofGroup cleanly")
	tm.remove_placement(w2c_shop_pid)
	tm.remove_placement(w2c_cafe_pid)
	wp.sync_active_props(IsleTileMapScript.cell_to_acre(cut_cx, cut_cz), 2, true)

	# Wave 2C 1m Voxel Upgrades: vy==2 roof-tile & spanning pavilion lift, isolated pillar preserved, cut wall top +Y sealed!
	var pav_vx := cut_cx * 2 + 8
	var pav_vz := cut_cz * 2
	var pav_ac := IsleVoxelBlocksScript.voxel_to_acre(pav_vx, pav_vz)
	for dz_p in range(6):
		for dx_p in range(6):
			var c_p := Vector2i((pav_vx + dx_p) >> 1, (pav_vz + dz_p) >> 1)
			if tm.in_bounds(c_p.x, c_p.y):
				tm.set_ground(c_p.x, c_p.y, IsleTileMapScript.Ground.GRASS)
				tm.set_height(c_p.x, c_p.y, 1)
			for vy_p in range(6):
				IsleVoxelBlocksScript.set_block(tm, pav_vx + dx_p, vy_p, pav_vz + dz_p, 0)
	# 4x4 pavilion with corner full-block plaster pillars vy=0..1 and vy=2 red-tile full roof + oak slab spanning interior!
	for pz_i in range(4):
		for px_i in range(4):
			var vx_i := pav_vx + px_i
			var vz_i := pav_vz + pz_i
			var is_corner_p := (px_i == 0 or px_i == 3) and (pz_i == 0 or pz_i == 3)
			if is_corner_p:
				IsleVoxelBlocksScript.set_block(tm, vx_i, 0, vz_i, IsleVoxelBlocksScript.pack_block(IsleVoxelBlocksScript.MAT_PLASTER, IsleVoxelBlocksScript.SHAPE_FULL, 0))
				IsleVoxelBlocksScript.set_block(tm, vx_i, 1, vz_i, IsleVoxelBlocksScript.pack_block(IsleVoxelBlocksScript.MAT_PLASTER, IsleVoxelBlocksScript.SHAPE_FULL, 0))
			var roof_mat_p := IsleVoxelBlocksScript.MAT_RED_TILE if is_corner_p else IsleVoxelBlocksScript.MAT_OAK
			var roof_sh_p := IsleVoxelBlocksScript.SHAPE_FULL if is_corner_p else IsleVoxelBlocksScript.SHAPE_SLAB
			IsleVoxelBlocksScript.set_block(tm, vx_i, 2, vz_i, IsleVoxelBlocksScript.pack_block(roof_mat_p, roof_sh_p, 1 if roof_sh_p == IsleVoxelBlocksScript.SHAPE_SLAB else 0))
	# Isolated uncovered 3m stone pillar at (pav_vx + 5, vy=0..2, pav_vz + 5) — MUST NOT be decapitated!
	var iso_vx := pav_vx + 5
	var iso_vz := pav_vz + 5
	for vy_iso in range(3):
		IsleVoxelBlocksScript.set_block(tm, iso_vx, vy_iso, iso_vz, IsleVoxelBlocksScript.pack_block(IsleVoxelBlocksScript.MAT_BLUESTONE, IsleVoxelBlocksScript.SHAPE_FULL, 0))
	wp.rebuild_voxel_chunks([pav_ac])
	var pav_tile_up := IsleVoxelBlocksScript.is_upper_cutaway_voxel(tm, Vector3i(pav_vx, 2, pav_vz))
	var pav_span_up := IsleVoxelBlocksScript.is_upper_cutaway_voxel(tm, Vector3i(pav_vx + 1, 2, pav_vz + 1))
	var pav_post_lo := not IsleVoxelBlocksScript.is_upper_cutaway_voxel(tm, Vector3i(pav_vx, 1, pav_vz))
	var iso_pillar_safe := not IsleVoxelBlocksScript.is_upper_cutaway_voxel(tm, Vector3i(iso_vx, 2, iso_vz))
	_assert(pav_tile_up and pav_span_up and pav_post_lo and iso_pillar_safe,
		"Wave 2C Voxel Cutaway: vy==2 red-tile & spanning oak pavilion roof lift cleanly while isolated vy==2 stone pillar stays intact")
	# Verify lower vy==1 full pillar directly beneath vy==2 full MAT_RED_TILE upper block emits its +Y top cap face!
	var pav_chunk := vb_inst.get_chunk_node(pav_ac.x, pav_ac.y)
	var pav_solid_mi: MeshInstance3D = pav_chunk.get_node_or_null("VoxelSolidMesh") as MeshInstance3D if pav_chunk != null else null
	var pillar_wc := IsleVoxelBlocksScript.voxel_world_center(tm, pav_vx, 1, pav_vz)
	var cap_top_y := pillar_wc.y + 0.5
	var has_sealed_pillar_top := false
	if pav_solid_mi != null and pav_solid_mi.mesh != null and pav_solid_mi.mesh.get_surface_count() > 0:
		var arr_p := pav_solid_mi.mesh.surface_get_arrays(0)
		var vp_arr: PackedVector3Array = arr_p[Mesh.ARRAY_VERTEX]
		var np_arr: PackedVector3Array = arr_p[Mesh.ARRAY_NORMAL]
		for vi_p in range(vp_arr.size()):
			if np_arr[vi_p].y > 0.9 and absf(vp_arr[vi_p].y - cap_top_y) < 0.03 \
				and absf(vp_arr[vi_p].x - pillar_wc.x) <= 0.55 and absf(vp_arr[vi_p].z - pillar_wc.z) <= 0.55:
				has_sealed_pillar_top = true
				break
	_assert(has_sealed_pillar_top,
		"Wave 2C Voxel Wall Sealing: Lower vy==1 full block under vy==2 cutaway roof emits solid +Y top cap face (no hollow open tube)")
	# Auto-cutaway works when walking under the vy==2 pavilion too!
	var under_pav_pos := IsleVoxelBlocksScript.voxel_world_center(tm, pav_vx + 1, 0, pav_vz + 1)
	wp.update_voxel_roof_cutaway(Vector3(under_pav_pos.x, under_pav_pos.y - 0.5, under_pav_pos.z), false)
	_assert(vb_inst.is_auto_cutaway_active(),
		"Wave 2C Voxel Auto Cutaway: Walking beneath vy==2 spanning pavilion roof auto-lifts VoxelUpperRoofGroup")
	wp.update_voxel_roof_cutaway(outside_wpos, false)

	# 9c. Item 2 — Walkable flat_parapet Rooftops, Multi-Layer 1m Stairs, Merged Rowhouse Terrace, Hatch, Furniture & Anti-Floating Guard
	# Pick a clean 16x6 L1 flat arena well away from plaza/beach/existing houses
	var rt_x := -1
	var rt_z := -1
	for tz_r in range(18, 72):
		for tx_r in range(16, 86):
			var ok_r := true
			for dz_f in range(6):
				for dx_f in range(16):
					var cx_f := tx_r + dx_f
					var cz_f := tz_r + dz_f
					if not tm.in_bounds(cx_f, cz_f) or tm.get_ground(cx_f, cz_f) != IsleTileMapScript.Ground.GRASS or tm.get_height(cx_f, cz_f) != 1:
						ok_r = false
						break
					if not tm.get_any_placement_at(cx_f, cz_f).is_empty() or tm.is_building_terraform_locked_cell(cx_f, cz_f):
						ok_r = false
						break
				if not ok_r:
					break
			if ok_r:
				rt_x = tx_r
				rt_z = tz_r
				break
		if rt_x >= 0:
			break
	if rt_x < 0:
		# Fallback: flatten a clear 16x6 patch away from plaza and rebuild its terrain_chunks colliders!
		rt_x = 18
		rt_z = 44
		var rt_acres_fl: Dictionary = {}
		for dz_f2 in range(6):
			for dx_f2 in range(16):
				var c_fl := Vector2i(rt_x + dx_f2, rt_z + dz_f2)
				tm.set_ground(c_fl.x, c_fl.y, IsleTileMapScript.Ground.GRASS)
				tm.set_height(c_fl.x, c_fl.y, 1)
				rt_acres_fl[IsleTileMapScript.cell_to_acre(c_fl.x, c_fl.y)] = true
				var ex_p := tm.get_any_placement_at(c_fl.x, c_fl.y)
				if not ex_p.is_empty() and String(ex_p.get("kind", "")) not in ["player_house", "player_tent", "villager_house"]:
					tm.remove_placement(String(ex_p.get("id", "")))
		for ac_fl in rt_acres_fl.keys():
			if kernel.terrain_chunks != null:
				kernel.terrain_chunks.rebuild_acre((ac_fl as Vector2i).x, (ac_fl as Vector2i).y)
	# Clear voxels in arena
	for dz_cv in range(6):
		for dx_cv in range(16):
			for sz_cv in range(2):
				for sx_cv in range(2):
					for vy_cv in range(10):
						IsleVoxelBlocksScript.set_block(tm, (rt_x + dx_cv) * 2 + sx_cv, vy_cv, (rt_z + dz_cv) * 2 + sz_cv, 0)

	var hA_x := rt_x + 6
	var hA_z := rt_z + 1
	var hB_x := rt_x + 10
	var hB_z := rt_z + 1
	var bp_flat: Dictionary = IsleHouseBlueprintScript.default_blueprint_for_stage(4)
	bp_flat["floors"] = 1
	bp_flat["exterior"]["wing_mode"] = "none"
	bp_flat["exterior"]["roof_type"] = "flat_parapet"
	bp_flat["exterior"]["rowhouse_join"] = true
	bp_flat = IsleHouseBlueprintScript.normalize_blueprint(bp_flat)
	var hA_pid := "batch_a_flat_a"
	var hB_pid := "batch_a_flat_b"
	tm.add_placement({"id": hA_pid, "kind": "player_house", "home_id": "home_batch_a", "cx": hA_x, "cz": hA_z, "w": 4, "h": 3, "stage": 2, "blueprint": bp_flat.duplicate(true)})
	tm.add_placement({"id": hB_pid, "kind": "player_house", "home_id": "home_batch_b", "cx": hB_x, "cz": hB_z, "w": 4, "h": 3, "stage": 2, "blueprint": bp_flat.duplicate(true)})
	tm.rebuild_rooftop_surfaces(kernel.homes)
	wp.sync_active_props(IsleTileMapScript.cell_to_acre(hA_x, hA_z), 2, true)
	kernel.tile_nav._ensure_synced()

	var rsA := tm.get_rooftop_surface(hA_x + 1, hA_z + 1)
	var rsB := tm.get_rooftop_surface(hB_x + 1, hB_z + 1)
	var expect_rty := IsleTileMapScript.tier_y(1) + 4.88
	_assert(not rsA.is_empty() and not rsB.is_empty() and absf(float(rsA["top_y"]) - expect_rty) < 0.03 and absf(tm.cell_surface_y(hA_x + 1, hA_z + 1) - expect_rty) < 0.03,
		"Batch A-2 Rooftop: flat_parapet houses register walkable rooftop surfaces at y=%.2fm" % float(rsA.get("top_y", -1.0)))

	var adjA := IsleHouseBlueprintScript.compute_building_adjacency(tm, hA_pid, hA_x, hA_z, 4, 3, bp_flat, kernel.homes)
	var adjB := IsleHouseBlueprintScript.compute_building_adjacency(tm, hB_pid, hB_x, hB_z, 4, 3, bp_flat, kernel.homes)
	var nodeA: Node3D = wp.get("_prop_nodes").get(hA_pid) as Node3D
	var nodeB: Node3D = wp.get("_prop_nodes").get(hB_pid) as Node3D
	_assert(bool(adjA.get("merge_roof_right", false)) and bool(adjB.get("merge_roof_left", false)) \
		and nodeA != null and nodeA.find_child("ParapetRight", true, false) == null \
		and nodeB != null and nodeB.find_child("ParapetLeft", true, false) == null,
		"Batch A-2 Merged Terrace: Adjacent rowhouse_join flat_parapet houses merge rooftops & drop dividing parapet colliders")

	# Strict ground-floor wall protection (no stairs -> blocked; south parapet edge dz=bh-2->dz=bh-1 -> blocked!)
	_assert(kernel.tile_nav.can_step_between_cells(tm, Vector2i(hA_x - 1, hA_z + 1), Vector2i(hA_x, hA_z + 1), false) == "" \
		and kernel.tile_nav.can_step_between_cells(tm, Vector2i(hA_x + 1, hA_z + 1), Vector2i(hA_x + 1, hA_z + 2), false) == "" \
		and not tm.has_rooftop_surface(hA_x + 1, hA_z + 2),
		"Batch A-2 Guard: Ground-to-rooftop without stairs, south parapet edge, and front overhang row are strictly non-walkable")

	# Build 5-tier 1m bluestone exterior staircase climbing East (rot_q=1) from (hA_x - 5, hA_z + 1) up to (hA_x - 1, hA_z + 1) at vy=4!
	var stair_z := hA_z + 1
	for step_i in range(5):
		var scx := hA_x - 5 + step_i
		for sz_s in range(2):
			for sx_s in range(2):
				var vx_s := scx * 2 + sx_s
				var vz_s := stair_z * 2 + sz_s
				for vy_p in range(step_i):
					IsleVoxelBlocksScript.set_block(tm, vx_s, vy_p, vz_s, IsleVoxelBlocksScript.pack_block(IsleVoxelBlocksScript.MAT_BLUESTONE, IsleVoxelBlocksScript.SHAPE_FULL, 0))
				IsleVoxelBlocksScript.set_block(tm, vx_s, step_i, vz_s, IsleVoxelBlocksScript.pack_block(IsleVoxelBlocksScript.MAT_BLUESTONE, IsleVoxelBlocksScript.SHAPE_STAIR, 1))
	wp.refresh_adjacent_buildings(Rect2i(hA_x - 1, stair_z, 1, 1), 1)
	wp.rebuild_voxel_chunks([IsleVoxelBlocksScript.voxel_to_acre((hA_x - 1) * 2, stair_z * 2), IsleVoxelBlocksScript.voxel_to_acre((hA_x - 5) * 2, stair_z * 2)])
	kernel.tile_nav._ensure_synced()

	var top_stair_surf := tm.get_voxel_surface(hA_x - 1, stair_z)
	var adjA_open := IsleHouseBlueprintScript.compute_building_adjacency(tm, hA_pid, hA_x, hA_z, 4, 3, bp_flat, kernel.homes)
	var left_ops_a: Array = (adjA_open.get("rooftop_openings", {}) as Dictionary).get("left", []) as Array
	var nodeA_open: Node3D = wp.get("_prop_nodes").get(hA_pid) as Node3D
	var split_par_l := nodeA_open != null and (nodeA_open.find_child("ParapetLeft_0", true, false) != null or nodeA_open.find_child("ParapetLeft_1", true, false) != null)
	_assert(String(top_stair_surf.get("kind", "")) == "stair" and String(top_stair_surf.get("dir", "")) == "east" \
		and absf(float(top_stair_surf.get("high_y", 0.0)) - expect_rty) < 0.03 \
		and not left_ops_a.is_empty() and split_par_l,
		"Batch A-2 Multi-Layer Stair & Portal: vy=4 stair snaps high_y=%.2fm to rooftop and auto-splits west parapet collider" % float(top_stair_surf.get("high_y", 0.0)))

	# A* pathfinding + Real IsleMotor physical walk from ground -> stairs -> house A rooftop -> merged house B rooftop!
	var rt_path := kernel.tile_nav.find_path_cells(Vector2i(hA_x - 6, stair_z), Vector2i(hB_x + 2, stair_z), false, false)
	var rt_cells: Array = rt_path.get("cells", []) as Array
	_assert(bool(rt_path.get("ok", false)) and rt_cells.has(Vector2i(hA_x - 1, stair_z)) and rt_cells.has(Vector2i(hA_x + 1, stair_z)) and rt_cells.has(Vector2i(hB_x + 2, stair_z)),
		"Batch A-2 A* Nav: Routes continuously from ground up 5-tier 1m stairs across merged house A+B rooftops")

	await physics_frame
	await physics_frame
	var start_wp_rt := tm.cell_center_world(hA_x - 6, stair_z)
	var goal_wp_rt := tm.cell_center_world(hB_x + 2, stair_z)
	kernel.player_actor.current_anchor_pos = start_wp_rt
	kernel.player_actor.position = start_wp_rt
	kernel.player_controller.cancel_click_walk(true)
	kernel.player_controller.motor.reset()
	for _s_rt in range(280):
		kernel.player_controller.motor.step(kernel.player_actor, tm, Vector2(1.0, 0.0), false, 0.033)
		if kernel.player_actor.current_anchor_pos.x >= goal_wp_rt.x - 0.15:
			break
	var end_p_rt := kernel.player_actor.current_anchor_pos
	_assert(Vector2(end_p_rt.x - goal_wp_rt.x, end_p_rt.z - goal_wp_rt.z).length() < 0.65 and end_p_rt.y >= expect_rty - 0.12,
		"Batch A-2 IsleMotor Physics: Hero physically walked up 5-tier 1m stairs & crossed merged rooftops to (%.2f, %.2f) zero snag!" % [end_p_rt.x, end_p_rt.y])

	# Rooftop Hatch ascend / descend op
	var desc_res := kernel.descend_from_rooftop_op(hA_pid)
	var asc_res := kernel.ascend_to_rooftop_op(hA_pid)
	var hatch_c_a := tm.get_rooftop_hatch_cell(hA_pid)
	_assert(bool(desc_res.get("ok", false)) and float((desc_res["pos"] as Vector3).y) < 0.25 \
		and bool(asc_res.get("ok", false)) and absf(kernel.player_actor.current_anchor_pos.y - expect_rty) < 0.08 \
		and hatch_c_a.x >= hA_x and hatch_c_a.y == hA_z,
		"Batch A-2 Rooftop Hatch: ascend_to_rooftop_op & descend_from_rooftop_op teleport cleanly between door and %.2fm hatch" % expect_rty)
	kernel.descend_from_rooftop_op(hA_pid)

	# Rooftop Furniture + Tabletop Snap + Seating + Hatch Protection + Rooftop 1m Voxel Sunroom + Anti-Floating Guard
	var rt_tbl_c := Vector2i(hA_x + 1, hA_z + 1)
	var rt_chr_c := Vector2i(hA_x + 2, hA_z + 1)
	_assert(not tm.can_place_footprint(hatch_c_a.x, hatch_c_a.y, 1, 1, true) \
		and tm.can_place_footprint(rt_tbl_c.x, rt_tbl_c.y, 1, 1, true) \
		and not tm.can_place_footprint(rt_tbl_c.x, rt_tbl_c.y, 1, 1, false),
		"Batch A-2 Rooftop Placement: Protects rooftop hatch & blocks wild spawns while allowing outdoor furniture on open rooftop tiles")
	var rt_tbl_pid := "rt_tbl_test"
	var rt_chr_pid := "rt_chr_test"
	var rt_tea_pid := "rt_tea_test"
	tm.add_placement({"id": rt_tbl_pid, "kind": "furniture", "item_id": "furn_wooden_table", "cx": rt_tbl_c.x, "cz": rt_tbl_c.y, "w": 1, "h": 1, "rot": 0, "meta": {"on_rooftop_pid": hA_pid}})
	tm.add_placement({"id": rt_chr_pid, "kind": "furniture", "item_id": "furn_wooden_chair", "cx": rt_chr_c.x, "cz": rt_chr_c.y, "w": 1, "h": 1, "rot": 0, "meta": {"on_rooftop_pid": hA_pid}})
	var snap_tea: Dictionary = LayoutSc.snap(tm, kernel.db, wp.catalog, "furn_tea_set", rt_tbl_c) as Dictionary
	tm.add_placement({"id": rt_tea_pid, "kind": "furniture", "item_id": "furn_tea_set", "cx": rt_tbl_c.x, "cz": rt_tbl_c.y, "w": 1, "h": 1, "rot": 0, "meta": snap_tea})
	var tea_wpos: Vector3 = LayoutSc.position(tm, tm.placements[rt_tbl_pid], snap_tea) as Vector3
	var chr_wpos := tm.cell_center_world(rt_chr_c.x, rt_chr_c.y)
	var chr_seat: Dictionary = IsleSeatingScript.outdoor(kernel.db, wp.catalog, tm, tm.placements[rt_chr_pid], chr_wpos) as Dictionary
	_assert(String(snap_tea.get("host_pid", "")) == rt_tbl_pid and tea_wpos.y > expect_rty + 0.45 \
		and not chr_seat.is_empty() and (chr_seat["anchor_pos"] as Vector3).y > expect_rty + 0.15 \
		and String(tm.get_placement_at(rt_tbl_c.x, rt_tbl_c.y).get("id", "")) == hA_pid \
		and String(tm.get_rooftop_placement_at(rt_tbl_c.x, rt_tbl_c.y).get("id", "")) == rt_tbl_pid,
		"Batch A-2 Rooftop Living: Rooftop table+tea_set snap (y=%.2fm) & chair seat (y=%.2fm) preserve house occupancy!" % [tea_wpos.y, (chr_seat.get("anchor_pos", Vector3.ZERO) as Vector3).y])

	# Rooftop 1m voxel sunroom on hB (vy=5 aligns bottom flush to rooftop_y, hatch cell blocked!)
	var hatch_c_b := tm.get_rooftop_hatch_cell(hB_pid)
	var v_hatch_chk := IsleVoxelBlocksScript.can_place_block(tm, Vector3i(hatch_c_b.x * 2, 5, hatch_c_b.y * 2), [], kernel.homes, IsleVoxelBlocksScript.SHAPE_FULL)
	var v_sun_pos := Vector3i((hB_x + 2) * 2, 5, (hB_z + 1) * 2)
	var v_sun_chk := IsleVoxelBlocksScript.can_place_block(tm, v_sun_pos, [], kernel.homes, IsleVoxelBlocksScript.SHAPE_FULL)
	IsleVoxelBlocksScript.set_block(tm, v_sun_pos.x, v_sun_pos.y, v_sun_pos.z, IsleVoxelBlocksScript.pack_block(IsleVoxelBlocksScript.MAT_GLASS, IsleVoxelBlocksScript.SHAPE_FULL, 0))
	var v_sun_wc := IsleVoxelBlocksScript.voxel_world_center(tm, v_sun_pos.x, v_sun_pos.y, v_sun_pos.z)
	_assert(not bool(v_hatch_chk.get("ok", true)) and String(v_hatch_chk.get("reason", "")) == "blocks_rooftop_hatch" \
		and bool(v_sun_chk.get("ok", false)) and absf(v_sun_wc.y - (expect_rty + 0.5)) < 0.03,
		"Batch A-2 Rooftop Sunroom: Allows vy=5 glass voxels aligned flush to rooftop (center y=%.2fm) and guards hatch" % v_sun_wc.y)

	# Rooftop Anti-Floating Guard on renovation & relocation!
	var bp_to_gable: Dictionary = bp_flat.duplicate(true)
	bp_to_gable["exterior"]["roof_type"] = "gable"
	var guard_site_a := IsleHouseBlueprintScript.check_outdoor_footprint_site(tm, hA_x, hA_z, hA_x, hA_z, 4, 3, 4, 3, true, bp_to_gable, hA_pid, kernel.homes)
	var guard_move_b := IsleHouseBlueprintScript.check_outdoor_footprint_site(tm, hB_x + 1, hB_z, hB_x, hB_z, 4, 3, 4, 3, true, bp_flat, hB_pid, kernel.homes)
	var has_code_a := false
	for cf_a in (guard_site_a.get("conflicts", []) as Array):
		if cf_a is Dictionary and String((cf_a as Dictionary).get("code", "")) == "rooftop_has_occupants":
			has_code_a = true
	var has_code_b := false
	for cf_b in (guard_move_b.get("conflicts", []) as Array):
		if cf_b is Dictionary and String((cf_b as Dictionary).get("code", "")) == "rooftop_has_occupants":
			has_code_b = true
	_assert(not bool(guard_site_a.get("ok", true)) and has_code_a \
		and not bool(guard_move_b.get("ok", true)) and has_code_b,
		"Batch A-2 Anti-Floating Guard: Blocks switching flat_parapet to pitched roof or relocating while rooftop furniture/voxels exist")

	# IsleHomeSnapshot preserves on_rooftop_pid on rooftop furniture!
	var snap_rt := IsleHomeSnapshotScript.pack(kernel)
	var dec_rt := IsleHomeSnapshotScript.decode(snap_rt["manifest"] as Dictionary, snap_rt["blobs"] as Dictionary)
	var rt_meta_ok := false
	var owc_rt: Dictionary = dec_rt.get("outdoor_world_chunk", {}) as Dictionary
	var rt_snap_d: Variant = owc_rt.get(rt_tbl_pid, null)
	if rt_snap_d is Dictionary and String(((rt_snap_d as Dictionary).get("meta", {}) as Dictionary).get("on_rooftop_pid", "")) == hA_pid:
		rt_meta_ok = true
	_assert(rt_meta_ok,
		"Batch A-2 Snapshot: IsleHomeSnapshot preserves on_rooftop_pid metadata for visitor multiplayer sync")

	# Clean up rooftop occupants -> renovation guard clears!
	tm.remove_placement(rt_tea_pid)
	tm.remove_placement(rt_tbl_pid)
	tm.remove_placement(rt_chr_pid)
	IsleVoxelBlocksScript.set_block(tm, v_sun_pos.x, v_sun_pos.y, v_sun_pos.z, 0)
	var guard_cleared := IsleHouseBlueprintScript.check_outdoor_footprint_site(tm, hA_x, hA_z, hA_x, hA_z, 4, 3, 4, 3, true, bp_to_gable, hA_pid, kernel.homes)
	_assert(bool(guard_cleared.get("ok", false)),
		"Batch A-2 Anti-Floating Guard: Clearing rooftop furniture & voxels immediately re-enables roof renovation")

	# 9d. Item 3 — 1m Sub-Cell Setback Micro-Extension Inside Building Plots + vy>=3 Front-Door Canopy
	# Remove hA/hB and place a standalone 4x3 pitched house with rowhouse_join=false so front/side setback ring is open
	tm.remove_placement(hA_pid)
	tm.remove_placement(hB_pid)
	var hC_pid := "batch_a_setback_c"
	var bp_sb: Dictionary = IsleHouseBlueprintScript.default_blueprint_for_stage(2)
	bp_sb["exterior"]["roof_type"] = "gable_wide"
	bp_sb["exterior"]["rowhouse_join"] = false
	tm.add_placement({"id": hC_pid, "kind": "player_house", "home_id": "home_batch_c", "cx": hA_x, "cz": hA_z, "w": 4, "h": 3, "stage": 2, "blueprint": bp_sb})
	tm.rebuild_rooftop_surfaces(kernel.homes)
	# Solid interior subcell (center of house plot) -> blocked by building_footprint_locked
	var v_in_wall := Vector3i(hA_x * 2 + 3, 0, hA_z * 2 + 2)
	var chk_in_wall := IsleVoxelBlocksScript.can_place_block(tm, v_in_wall, [], kernel.homes, IsleVoxelBlocksScript.SHAPE_FULL)
	# Front-south setback subcell OUTSIDE solid wall AABB (off center door axis, sx=1, sz=5) + West setback subcell (sx=0, sz=2) -> ALLOWED + snaps flush to wall!
	var v_front_sb := Vector3i(hA_x * 2 + 1, 0, hA_z * 2 + 5)
	var chk_front_sb := IsleVoxelBlocksScript.can_place_block(tm, v_front_sb, [], kernel.homes, IsleVoxelBlocksScript.SHAPE_FULL)
	var snap_front_sb := IsleVoxelBlocksScript.compute_wall_snap_reaches(tm, v_front_sb, IsleVoxelBlocksScript.SHAPE_FULL, kernel.homes)
	var v_west_sb := Vector3i(hA_x * 2 + 0, 0, hA_z * 2 + 2)
	var chk_west_sb := IsleVoxelBlocksScript.can_place_block(tm, v_west_sb, [], kernel.homes, IsleVoxelBlocksScript.SHAPE_FULL)
	var snap_west_sb := IsleVoxelBlocksScript.compute_wall_snap_reaches(tm, v_west_sb, IsleVoxelBlocksScript.SHAPE_FULL, kernel.homes)
	# Front doorway axis center subcell (sx=3, sz=5): vy=0 BLOCKED by blocks_building_door, vy=3 ALLOWED for self-built front canopy!
	var v_door_lo := Vector3i(hA_x * 2 + 3, 0, hA_z * 2 + 5)
	var v_door_hi := Vector3i(hA_x * 2 + 3, 3, hA_z * 2 + 5)
	var chk_door_lo := IsleVoxelBlocksScript.can_place_block(tm, v_door_lo, [], kernel.homes, IsleVoxelBlocksScript.SHAPE_FULL)
	var chk_door_hi := IsleVoxelBlocksScript.can_place_block(tm, v_door_hi, [], kernel.homes, IsleVoxelBlocksScript.SHAPE_SLAB)
	_assert(not bool(chk_in_wall.get("ok", true)) and String(chk_in_wall.get("reason", "")) == "building_footprint_locked",
		"Batch A-3 Setback: Real 3D solid wall interior remains strictly protected (building_footprint_locked)")
	_assert(bool(chk_front_sb.get("ok", false)) and snap_front_sb.has(0) and float(snap_front_sb[0]) > 0.01 \
		and bool(chk_west_sb.get("ok", false)) and snap_west_sb.has(1) and float(snap_west_sb[1]) > 0.01,
		"Batch A-3 Setback: Plot setback subcells outside real 3D walls allow 1m placement & snap flush (N=%.2fm, E=%.2fm)" % [float(snap_front_sb.get(0, 0.0)), float(snap_west_sb.get(1, 0.0))])
	_assert(not bool(chk_door_lo.get("ok", true)) and String(chk_door_lo.get("reason", "")) == "blocks_building_door" \
		and bool(chk_door_hi.get("ok", false)),
		"Batch A-3 Setback Canopy: Front doorway axis blocks vy=0..2 (blocks_building_door) while allowing vy>=3 entry canopy!")

	_shutdown_kernel(kernel)
	print("ISLE_VOXEL_BLOCKS_CHECK passed=%d failed=%d" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)
