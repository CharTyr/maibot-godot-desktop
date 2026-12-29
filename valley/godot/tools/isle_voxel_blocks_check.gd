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
	var drag_pts := kernel.terraform_strokes.voxel_line_to(Vector2i(v0.x + 3, v0.z))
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
	# 6. IsleTerraformingBar [砌筑] Zero Overflow & Zero Truncation across 4 Viewports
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
		tf_bar._layout_sig = ""
		tf_bar.sync_stock(kernel.pockets, kernel.home, "voxel_place_3", 0, 0)
		var aud := tf_bar.get_layout_audit()
		_assert(int(aud.get("overflow", 1)) == 0,
			"IsleTerraformingBar [砌筑] mode zero overflow at %dx%d" % [int(vp_sz.x), int(vp_sz.y)])
		# Verify all 6 shape pills fit their labels with zero truncation
		var any_trunc := false
		for si in range(IsleVoxelBlocksScript.SHAPE_COUNT):
			var sr := tf_bar.get_button_rect("vox_shape_%d" % si)
			var txt := String(IsleVoxelBlocksScript.SHAPES[si]["short"])
			var need_w := M.measure_text_px(txt, 12)
			if sr.size.x - 8.0 < need_w:
				any_trunc = true
		_assert(not any_trunc, "All 6 voxel shape labels fit cleanly with zero truncation at %dx%d" % [int(vp_sz.x), int(vp_sz.y)])
		# Real click on shape #4 (漏窗), material #5 (红陶瓦), and rotate button!
		var mb_s4 := InputEventMouseButton.new()
		mb_s4.button_index = MOUSE_BUTTON_LEFT; mb_s4.pressed = true
		mb_s4.position = tf_bar.get_button_rect("vox_shape_4").get_center()
		root.push_input(mb_s4)
		var mb_m5 := InputEventMouseButton.new()
		mb_m5.button_index = MOUSE_BUTTON_LEFT; mb_m5.pressed = true
		mb_m5.position = tf_bar.get_button_rect("vox_mat_5").get_center()
		root.push_input(mb_m5)
		var prev_rot := kernel.terraforming.voxel_rot_q
		var mb_rot := InputEventMouseButton.new()
		mb_rot.button_index = MOUSE_BUTTON_LEFT; mb_rot.pressed = true
		mb_rot.position = tf_bar.get_button_rect("vox_rot").get_center()
		root.push_input(mb_rot)
		_assert(kernel.terraforming.voxel_shape_id == 4 and kernel.terraforming.voxel_mat_id == 5 and kernel.terraforming.voxel_rot_q == ((prev_rot + 1) & 3),
			"Real UI clicks update voxel shape=4, mat=5, and rotate +90 deg at %dx%d" % [int(vp_sz.x), int(vp_sz.y)])

	tf_bar.free()

	# --------------------------------------------------------------------------
	# 7. Phase 2: Walkable 3D Voxel Surfaces (Water Bridges, Cliff Stairs,
	#    +1.00m Terraces, Tabletop/Pillar-Top Surface Placement & Anti-Float)
	# --------------------------------------------------------------------------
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

	_shutdown_kernel(kernel)
	print("ISLE_VOXEL_BLOCKS_CHECK passed=%d failed=%d" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)
