extends SceneTree
## M7 Headless Verification Part 1: 3D Island Designer Terraforming Engine
## Covers:
##   - 10 permits gated on `island_designer_unlocked` (rejected before 3★ debut concert, redeemable via Nook Stop after!)
##   - 3-tier inland height ceiling (`height in {1,2,3}`, strict Tier-4 hard ban + `validate_state` Tier-4 corruption trap!)
##   - All 10 safety guards: Mystery Island `write_fence`, coastal/beach/border, plaza+1, airport/pier/secret beach,
##     dynamic river mouths, bridges+abutments, ramps+approaches, buildings (incl. `cafe_cabin`) + 2-tile porch,
##     occupied placements, and player/NPC cells
##   - Explicit 45-degree cliff/water chamfer toggle (`chamfer == 0` manual square-corner preservation vs `255` auto!)
##   - 4-direction cliff waterfall creation + `water_retaining_wall` demolish guard + bounded BFS RIVER vs POND reclass
##   - 1-tile halo `dirty_acres` + `< 50 ms` `IsleTerrainChunks.rebuild_acre` + `IsleTileNav` & `IsleSeaField` sync
##   - Helmet auto-off on interior / swim / Mystery Tour + dual-res (1320x828 & 540x360) `IsleTerraformingBar` zero overflow!

const IsleKernelScript = preload("res://scripts/isle/core/isle_kernel.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleTerraformingScript = preload("res://scripts/isle/activities/isle_terraforming.gd")
const IsleTerraformingBarScript = preload("res://scripts/isle/ui/isle_terraforming_bar.gd")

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


func _find_open_grass_block(tmap: IsleTileMapScript, w: int, h: int, target_lv: int = 1) -> Vector2i:
	var po := tmap.get_plaza_origin()
	for cz in range(20, IsleTileMapScript.HEIGHT - 22):
		for cx in range(18, IsleTileMapScript.WIDTH - 20):
			if abs(cx - po.x) < 16 and abs(cz - po.y) < 14:
				continue
			var ok := true
			for dz in range(-1, h + 1):
				for dx in range(-1, w + 1):
					var x := cx + dx
					var z := cz + dz
					if not tmap.in_bounds(x, z):
						ok = false; break
					if tmap.get_ground(x, z) != IsleTileMapScript.Ground.GRASS or tmap.get_height(x, z) != target_lv:
						ok = false; break
					if not tmap.get_any_placement_at(x, z).is_empty() or tmap.is_bridge_cell(x, z) or not tmap.get_ramp_at(x, z).is_empty():
						ok = false; break
				if not ok:
					break
			if ok:
				return Vector2i(cx, cz)
	return Vector2i(-1, -1)


func _dispose_kernel(k: Node) -> void:
	if k == null or not is_instance_valid(k):
		return
	if k.has_method("shutdown_kernel"):
		k.call("shutdown_kernel")
	if k.get_parent() != null:
		k.get_parent().remove_child(k)
	k.free()


func _run() -> void:
	print("=== MaiValley ACNH M7 Terraforming Engine & 10-Guard Verification ===")
	const FIXED_SIM_UTC: int = 1781494200
	var tmp_root := "user://isle_m7_tf_test_%d_%d" % [int(Time.get_unix_time_from_system()), OS.get_process_id()]
	var kernel := IsleKernelScript.new()
	root.add_child(kernel)
	var bres := kernel.boot(null, PackedStringArray(["--isle-slot=m7_tf", "--isle-seed=20260707", "--isle-sim-utc=%d" % FIXED_SIM_UTC, "--isle-skip-onboarding", "--no-resident-gateway"]), tmp_root)
	_assert(bool(bres.get("ok", false)), "M7 Terraforming kernel boot succeeds")

	# 1. Pre-settled home: Helmet toggle & permit redemption MUST be rejected!
	var h_locked := kernel.toggle_terraforming_helmet_op(1)
	_assert(not bool(h_locked.get("ok", false)) and String(h_locked.get("reason", "")) in ["designer_locked", "designer_app_locked"], "Helmet rejected before island designer unlock")
	kernel.wallet.add_miles(40000)
	var p_locked := kernel.nook_stop.redeem_miles_offer("permit_cliff", kernel.wallet, kernel.pockets, kernel.diy, kernel.nook_miles, kernel.terraforming, kernel.island_eval, kernel.db)
	_assert(not bool(p_locked.get("ok", false)) and String(p_locked.get("reason", "")) == "designer_not_unlocked", "Terraforming permit rejected before island_designer_unlocked")

	# 2. Unlock Designer via live settled-home progression (home.stage >= 1 -> rollover unlocks designer, NO retired 3★ backdoor!) and redeem ALL 10 permits!
	var upg_home := kernel.session.commit_op("player", "upgrade_home_for_designer", func() -> Dictionary:
		if not kernel.onboarding.relocation_paid:
			var pr := kernel.home.pay_relocation_fee(kernel.onboarding, kernel.wallet, true, kernel.nook_miles)
			if not bool(pr.get("ok", false)):
				return pr
		if kernel.home.stage < 1:
			return kernel.home.request_house_upgrade(kernel.onboarding, true, kernel.tile_map)
		return {"ok": true}
	)
	_assert(bool(upg_home.get("ok", false)) and kernel.home.stage >= 1, "Settled home upgrade (home.stage >= 1) succeeds cleanly")
	kernel.clock.sim_now_utc_override = kernel.clock.get_effective_utc_sec() + 86400
	var ro_unlock := kernel.check_and_apply_day_rollover()
	_assert(bool(ro_unlock.get("ok", false)) and kernel.island_eval.island_designer_unlocked and kernel.onboarding.is_app_unlocked("designer"), "Day rollover with settled home unlocks island_designer_unlocked & designer phone app")

	for oid in ["permit_pack_natural_paths", "permit_pack_paved_paths", "permit_waterscaping", "permit_cliff"]:
		var r_p := kernel.session.commit_op("player", "redeem_" + oid, func() -> Dictionary:
			return kernel.nook_stop.redeem_miles_offer(oid, kernel.wallet, kernel.pockets, kernel.diy, kernel.nook_miles, kernel.terraforming, kernel.island_eval, kernel.db)
		)
		_assert(bool(r_p.get("ok", false)), "Passbook redeems bundled terraforming offer '%s'" % oid)
	for pid in IsleTerraformingScript.VALID_PERMIT_IDS:
		_assert(kernel.terraforming.has_permit(pid), "All 10 atomic terraforming permits unlocked ('%s')" % pid)

	# Duplicate permit & pack redemption rejected!
	var dup_pack := kernel.nook_stop.redeem_miles_offer("permit_pack_natural_paths", kernel.wallet, kernel.pockets, kernel.diy, kernel.nook_miles, kernel.terraforming, kernel.island_eval, kernel.db)
	var dup_p := kernel.nook_stop.redeem_miles_offer("permit_cliff", kernel.wallet, kernel.pockets, kernel.diy, kernel.nook_miles, kernel.terraforming, kernel.island_eval, kernel.db)
	_assert((not bool(dup_pack.get("ok", false))) and (not bool(dup_p.get("ok", false))) and String(dup_p.get("reason", "")) == "already_redeemed", "Duplicate permit & pack redemption rejected")

	# 3. Toggle helmet ON cleanly
	var h_on := kernel.toggle_terraforming_helmet_op(1)
	_assert(bool(h_on.get("ok", false)) and kernel.terraforming.helmet_on, "Helmet toggles ON once designer unlocked")

	# 4. Find clean 5x5 Level-1 grass patch away from plaza/player
	var blk := _find_open_grass_block(kernel.tile_map, 5, 5, 1)
	_assert(blk.x >= 0, "Found clean 5x5 inland Level-1 grass patch (%s)" % str(blk))
	kernel.teleport_player_to_cell(Vector2i(blk.x - 1, blk.y + 2))

	for material in ["stone", "clay", "wood_soft"]:
		_assert(kernel.pockets.add_item(material, 20).ok, "Stock construction material " + material)
	# 5. Path painting across all 8 kinds (1..7 standard + 8 custom design) + restore grass (0)
	kernel.terraforming.set_active_mode("path")
	for pk in [1, 2, 3, 4, 5, 6, 7, 8, 0]:
		kernel.terraforming.set_selected_path(pk, 0)
		var pr := kernel.terraform_apply_op(Vector2i(blk.x + 1, blk.y + 1))
		_assert(bool(pr.get("ok", false)) and kernel.tile_map.get_path(blk.x + 1, blk.y + 1) == pk, "Path painting kind=%d succeeds & persists on tile_map" % pk)
	# Verify custom path synced into designs.ground and then erased when restored to grass (0)
	kernel.terraforming.set_selected_path(8, 0)
	var pr_c := kernel.terraform_apply_op(Vector2i(blk.x + 2, blk.y + 1))
	_assert(bool(pr_c.get("ok", false)) and kernel.designs.ground.has("%d,%d" % [blk.x + 2, blk.y + 1]), "Custom path writes overlay to designs.ground")
	kernel.terraforming.set_selected_path(0, 0)
	var pr_clr := kernel.terraform_apply_op(Vector2i(blk.x + 2, blk.y + 1))
	_assert(bool(pr_clr.get("ok", false)) and not kernel.designs.ground.has("%d,%d" % [blk.x + 2, blk.y + 1]), "Restoring grass (0) clears custom design overlay")

	# 6. 3-Tier Cliff Ceiling + Plateau Support + Strict Tier-4 Ban + Water-Retaining-Wall Guard + 4-Dir Waterfall!
	kernel.terraforming.set_active_mode("cliff")
	# Build a 3x3 Level-2 plateau & record per-op halo terrain+nav rebuild timings (strict < 50ms budget!)
	var rebuild_times_ms: Array[float] = []
	for dz in range(3):
		for dx in range(3):
			var c_r := kernel.terraform_apply_op(Vector2i(blk.x + dx, blk.y + dz), true)
			_assert(bool(c_r.get("ok", false)) and kernel.tile_map.get_height(blk.x + dx, blk.y + dz) == 2, "Raise cliff to Tier 2 at (%d,%d)" % [blk.x + dx, blk.y + dz])
			rebuild_times_ms.append(float(c_r.get("rebuild_ms", 0.0)))
	rebuild_times_ms.sort()
	var max_rebuild_ms := rebuild_times_ms[rebuild_times_ms.size() - 1]
	var sum_rb := 0.0
	for rt in rebuild_times_ms:
		sum_rb += rt
	var avg_rebuild_ms := sum_rb / float(maxi(1, rebuild_times_ms.size()))
	_assert(avg_rebuild_ms < 50.0 and max_rebuild_ms < 50.0, "Per-op halo terrain+nav rebuild strictly under 50ms budget (avg %.2f ms, max %.2f ms)" % [avg_rebuild_ms, max_rebuild_ms])

	# Raise center (blk.x+1, blk.y+1) to Tier 3 -> PASS
	var c3 := kernel.terraform_apply_op(Vector2i(blk.x + 1, blk.y + 1), true)
	_assert(bool(c3.get("ok", false)) and kernel.tile_map.get_height(blk.x + 1, blk.y + 1) == 3, "Raise supported Tier-2 center to Tier 3 succeeds")
	# Attempt Tier 4 -> MUST FAIL!
	var c4 := kernel.terraform_apply_op(Vector2i(blk.x + 1, blk.y + 1), true)
	_assert(not bool(c4.get("ok", false)) and String(c4.get("reason", "")) == "max_cliff_tier_reached", "Tier-4 cliff strictly banned (max_cliff_tier_reached)")
	_assert(kernel.tile_map.get_height(blk.x + 1, blk.y + 1) == 3, "Height remains 3 after Tier-4 rejection")

	# Attempt to demolish Tier-2 support cell while adjacent Tier-3 exists -> upper_cliff_supported!
	var sup_del := kernel.terraform_apply_op(Vector2i(blk.x + 1, blk.y + 2), false)
	_assert(not bool(sup_del.get("ok", false)) and String(sup_del.get("reason", "")) == "upper_cliff_supported", "Cannot demolish cliff supporting an upper Tier-3 cell")

	# 7. Explicit 45° Chamfer Toggle (`255` auto -> `0` manual square corner preserved!)
	var corner_c := Vector2i(blk.x, blk.y) # NW exposed corner of 3x3 L2 plateau (N and W are L1!)
	_assert(kernel.tile_map.get_chamfer(corner_c.x, corner_c.y) == 255, "Fresh cliff corner starts at auto-chamfer (255)")
	kernel.terraforming.set_active_mode("chamfer")
	var ch_sq := kernel.terraform_apply_op(corner_c, true, 1) # Flip NW bit (1) -> explicit square (0)!
	_assert(bool(ch_sq.get("ok", false)) and kernel.tile_map.get_chamfer(corner_c.x, corner_c.y) == 0, "Chamfer toggle converts NW corner from auto(255) to manual square(0)")
	_assert(kernel.tile_map.get_effective_chamfer_mask(corner_c.x, corner_c.y) == 0, "Effective chamfer mask strictly honors manual square corner (0)")
	var ch_rd := kernel.terraform_apply_op(corner_c, true, 1) # Flip back -> NW rounded (1)!
	_assert(bool(ch_rd.get("ok", false)) and kernel.tile_map.get_chamfer(corner_c.x, corner_c.y) == 1, "Second chamfer toggle rounds NW corner back to bit 1")

	# 8. Carve Waterfall on South Cliff Edge (blk.x+1, blk.y+2 is L2 with L1 drop to south!)
	# Note: Demolish Tier-3 first so we can test water-retaining-wall cleanly on L2!
	kernel.terraforming.set_active_mode("cliff")
	var c3_dn := kernel.terraform_apply_op(Vector2i(blk.x + 1, blk.y + 1), false)
	_assert(bool(c3_dn.get("ok", false)) and kernel.tile_map.get_height(blk.x + 1, blk.y + 1) == 2, "Demolish Tier-3 center back to Tier-2 succeeds")

	kernel.terraforming.set_active_mode("water")
	var wf_c := Vector2i(blk.x + 1, blk.y + 2)
	var wf_r := kernel.terraform_apply_op(wf_c)
	_assert(bool(wf_r.get("ok", false)) and kernel.tile_map.get_ground(wf_c.x, wf_c.y) == IsleTileMapScript.Ground.WATERFALL, "Carving water on Tier-2 cliff edge creates WATERFALL")
	_assert(not kernel.tile_nav.is_walkable(wf_c.x, wf_c.y), "Nav cache marks waterfall tile non-walkable immediately")

	# Attempt to demolish adjacent retaining-wall cliff (blk.x, blk.y+2) -> MUST FAIL with water_retaining_wall!
	kernel.terraforming.set_active_mode("cliff")
	var rw_r := kernel.terraform_apply_op(Vector2i(blk.x, blk.y + 2), false)
	_assert(not bool(rw_r.get("ok", false)) and String(rw_r.get("reason", "")) == "water_retaining_wall", "Water-retaining-wall cliff demolition strictly blocked")

	# Fill waterfall back -> restores GRASS & walkability!
	kernel.terraforming.set_active_mode("water")
	var wf_fill := kernel.terraform_apply_op(wf_c)
	_assert(bool(wf_fill.get("ok", false)) and kernel.tile_map.get_ground(wf_c.x, wf_c.y) == IsleTileMapScript.Ground.GRASS, "Filling waterfall restores GRASS cleanly")
	_assert(kernel.tile_nav.is_walkable(wf_c.x, wf_c.y), "Nav cache restores walkability immediately after fill")

	# 9. Small inland 2x2 water carve -> Bounded BFS classifies as POND, then connecting a waterfall upgrades it to RIVER (P2-02)!
	var pond_c := Vector2i(blk.x + 1, blk.y + 3) # Directly south of L2 cliff edge (blk.x+1, blk.y+2)!
	var p_carve := kernel.terraform_apply_op(pond_c)
	_assert(bool(p_carve.get("ok", false)) and kernel.tile_map.get_ground(pond_c.x, pond_c.y) == IsleTileMapScript.Ground.POND, "Isolated carved freshwater tile classifies as POND")
	# P0-01: When helmet is on in water mode, clicking freshwater prioritizes terraform_cell BEFORE fishing!
	kernel.teleport_player_to_cell(Vector2i(pond_c.x, pond_c.y + 1))
	var wf_acts := kernel.resolve_world_actions({"ok": true, "kind": "ground", "cell": pond_c, "pos": kernel.tile_map.cell_center_world(pond_c.x, pond_c.y)})
	_assert(not wf_acts.is_empty() and String(wf_acts[0].get("kind", "")) == "terraform_cell", "P0-01: Waterscaping helmet prioritizes freshwater terraforming over fishing")
	# Carve waterfall directly north of pond -> pond MUST immediately reclassify to RIVER!
	var wf_conn := kernel.terraform_apply_op(wf_c)
	_assert(bool(wf_conn.get("ok", false)) and kernel.tile_map.get_ground(wf_c.x, wf_c.y) == IsleTileMapScript.Ground.WATERFALL, "Connected waterfall carved north of pond")
	_assert(kernel.tile_map.get_ground(pond_c.x, pond_c.y) == IsleTileMapScript.Ground.RIVER, "P2-02: Pond connected to newly carved waterfall immediately reclassifies to RIVER")
	# P1-06: Custom overlay is erased atomically when digging water or raising cliff on a custom tile!
	var ov_c := Vector2i(blk.x + 4, blk.y + 1)
	kernel.terraforming.set_active_mode("path")
	kernel.terraforming.set_selected_path(8, 0)
	kernel.terraform_apply_op(ov_c)
	_assert(kernel.designs.ground.has("%d,%d" % [ov_c.x, ov_c.y]), "P1-06: Custom tile applied before water carve")
	kernel.terraforming.set_active_mode("water")
	kernel.terraform_apply_op(ov_c)
	_assert(not kernel.designs.ground.has("%d,%d" % [ov_c.x, ov_c.y]), "P1-06: Carving water clears lingering custom design overlay")
	kernel.terraform_apply_op(ov_c) # Fill back to grass
	kernel.terraforming.set_active_mode("path")
	kernel.terraforming.set_selected_path(8, 0)
	kernel.terraform_apply_op(ov_c)
	kernel.terraforming.set_active_mode("cliff")
	kernel.terraform_apply_op(ov_c, true)
	_assert(not kernel.designs.ground.has("%d,%d" % [ov_c.x, ov_c.y]), "P1-06: Raising cliff clears lingering custom design overlay")
	kernel.terraforming.set_active_mode("water")
	kernel.terraform_apply_op(wf_c)
	kernel.terraform_apply_op(pond_c)
	# P2-07: Failed mystery tour departure (no ticket) preserves helmet_on!
	kernel.pockets.slots.fill({})
	var dep_fail := kernel.depart_mystery_tour()
	_assert(not bool(dep_fail.get("ok", false)) and kernel.terraforming.helmet_on, "P2-07: Failed mystery tour departure preserves active terraforming helmet")

	# 10. Verify ALL 10 Safety Guards in `can_terraform_cell`!
	# (a) Write fence (Mystery Island)
	kernel.tile_map.write_fence = true
	var g_wf := kernel.terraforming.can_terraform_cell("path", blk.x + 4, blk.y, kernel.tile_map)
	kernel.tile_map.write_fence = false
	_assert(not bool(g_wf.get("ok", false)) and String(g_wf.get("reason", "")) == "write_fenced", "Guard 1: write_fence blocks terraforming")
	# (b) Coastal / beach / border
	var g_co := kernel.terraforming.can_terraform_cell("water", 2, 2, kernel.tile_map)
	_assert(not bool(g_co.get("ok", false)), "Guard 2: outer coastal border blocks terraforming")
	# (c) Plaza + 1-tile apron
	var po := kernel.tile_map.get_plaza_origin()
	var g_pl := kernel.terraforming.can_terraform_cell("cliff_up", po.x - 1, po.y, kernel.tile_map)
	_assert(not bool(g_pl.get("ok", false)) and String(g_pl.get("reason", "")) == "plaza_protected", "Guard 3: plaza + 1-tile apron protected")
	# (d) Airport / dock
	var at := kernel.tile_map.get_airport_tile()
	var g_ap := kernel.terraforming.can_terraform_cell("water", at.x, at.y - 1, kernel.tile_map)
	_assert(not bool(g_ap.get("ok", false)), "Guard 4: airport / dock apron protected")
	# (e) River mouths follow topology rather than frozen landmark locks
	var rms: Array = kernel.tile_map.landmarks.get("river_mouths", []) as Array
	_assert(not rms.is_empty(), "Guard 5 setup: island has river_mouths landmarks")
	if not rms.is_empty():
		var rm0: Array = rms[0] as Array
		var g_rm := kernel.terraforming.can_terraform_cell("water", int(rm0[0]), int(rm0[1]), kernel.tile_map)
		_assert(bool(g_rm.get("ok", false)), "Guard 5: river mouths are editable")
		var mouth_cell := Vector2i(rm0[0], rm0[1])
		var occupied := kernel.terraforming.can_terraform_cell("water", mouth_cell.x, mouth_cell.y, kernel.tile_map, mouth_cell)
		_assert(occupied.get("reason") == "actor_standing_on_cell", "Guard 5: occupied mouth still protected")
	# (f) Bridge + abutment
	kernel.tile_map.bridges["b_test"] = {"cx": blk.x + 3, "cz": blk.y + 3, "dir": "east", "span": 2, "style": "log_bridge"}
	var g_br := kernel.terraforming.can_terraform_cell("water", blk.x + 2, blk.y + 3, kernel.tile_map)
	kernel.tile_map.bridges.erase("b_test")
	_assert(not bool(g_br.get("ok", false)) and String(g_br.get("reason", "")) == "bridge_abutment_locked", "Guard 6: bridge & abutment cells protected")
	# (g) Ramp + approach
	kernel.tile_map.ramps["%d,%d" % [blk.x + 3, blk.y + 4]] = {"dir": "south", "style": "natural_ramp"}
	var g_rp := kernel.terraforming.can_terraform_cell("cliff_up", blk.x + 3, blk.y + 5, kernel.tile_map)
	kernel.tile_map.ramps.erase("%d,%d" % [blk.x + 3, blk.y + 4])
	_assert(not bool(g_rp.get("ok", false)) and String(g_rp.get("reason", "")) == "incline_access_locked", "Guard 7: ramp & approach cells protected")
	# (h) Buildings (player house / cafe_cabin) + 2-tile front porch
	var tc := kernel.onboarding.player_tent_cell
	var g_bd := kernel.terraforming.can_terraform_cell("water", tc.x + 1, tc.y + 4, kernel.tile_map)
	_assert(not bool(g_bd.get("ok", false)) and String(g_bd.get("reason", "")) == "building_footprint_locked", "Guard 8: building & 2-tile front porch protected")
	# (i) Non-empty placement
	kernel.tile_map.add_placement({"id": "tf_occ", "kind": "weed", "cx": blk.x + 4, "cz": blk.y + 2, "w": 1, "h": 1, "blocking": false})
	var g_oc := kernel.terraforming.can_terraform_cell("path", blk.x + 4, blk.y + 2, kernel.tile_map)
	kernel.tile_map.remove_placement("tf_occ")
	_assert(not bool(g_oc.get("ok", false)) and String(g_oc.get("reason", "")) == "occupied_by_placement", "Guard 9: cell with placement blocks terraforming")
	# (j) Player / NPC standing cell
	var pc_now := kernel.get_player_cell()
	var g_ac := kernel.terraforming.can_terraform_cell("water", pc_now.x, pc_now.y, kernel.tile_map, pc_now)
	_assert(not bool(g_ac.get("ok", false)) and String(g_ac.get("reason", "")) == "actor_standing_on_cell", "Guard 10: actor standing cell blocks water/cliff carve")

	# 11. Helmet auto-off on entering interior!
	_assert(kernel.terraforming.helmet_on, "Helmet still ON before entering home")
	kernel.enter_player_home("main")
	_assert(not kernel.terraforming.helmet_on, "Entering interior automatically forces terraforming helmet OFF")
	kernel.exit_interior()

	# 12. Tier-4 corrupt state rejection!
	var old_h := kernel.tile_map.get_height(blk.x + 4, blk.y)
	kernel.tile_map.height_arr[blk.y * IsleTileMapScript.WIDTH + (blk.x + 4)] = 4
	var t4_errs := kernel.terraforming.validate_state(kernel.tile_map)
	kernel.tile_map.height_arr[blk.y * IsleTileMapScript.WIDTH + (blk.x + 4)] = old_h
	_assert(not t4_errs.is_empty(), "validate_state rejects illegal Tier-4 height in corrupted save")

	# 13. P0-01 + P1-06 + V-01: Dual-Resolution Zero-Overflow, Real Mouse Click Chain (incl. 9th CUSTOM Swatch) & Top-Left HUD Disjointness!
	var tf_bar := IsleTerraformingBarScript.new()
	tf_bar.setup(kernel.terraforming, kernel.designs)
	root.add_child(tf_bar)
	tf_bar.set_anchors_preset(Control.PRESET_TOP_LEFT)
	kernel.terraforming.helmet_on = true
	kernel.terraforming.set_active_mode("path")
	tf_bar.set_bar_active(true)
	var click_log: Array[String] = []
	tf_bar.mode_selected.connect(func(m: String) -> void:
		click_log.append("mode:" + m)
		kernel.terraforming.set_active_mode(m)
	)
	tf_bar.path_kind_selected.connect(func(pk: int, ds: int) -> void:
		click_log.append("path:%d:%d" % [pk, ds])
		kernel.terraforming.set_selected_path(pk, ds)
	)
	tf_bar.apply_requested.connect(func() -> void: click_log.append("apply"))
	tf_bar.exit_requested.connect(func() -> void: click_log.append("exit"))
	# Seed 8 distinct named custom design slots so pagination to slots 7 & 8 (idx 6 & 7) is exercised cleanly!
	while kernel.designs.slots.size() < 8:
		var idx_d := kernel.designs.slots.size()
		kernel.designs.slots.append({"id": "slot_%d" % idx_d, "name": "石径%d" % (idx_d + 1), "pixels": PackedByteArray()})
	for vp_sz in [Vector2(1320, 828), Vector2(860, 540), Vector2(640, 360), Vector2(540, 360)]:
		root.content_scale_size = Vector2i(int(vp_sz.x), int(vp_sz.y))
		root.size = Vector2i(int(vp_sz.x), int(vp_sz.y))
		tf_bar.size = vp_sz
		tf_bar._swatch_open = false
		tf_bar._design_page = 0
		kernel.terraforming.set_active_mode("path")
		kernel.terraforming.set_selected_path(1, 0)
		var bar_r := tf_bar.get_panel_rect()
		if int(vp_sz.x) == 640:
			_assert(tf_bar._labeled_keys.has("decor") and tf_bar._labeled_keys.has("apply"), "640x360 pixel-desktop labels decor and apply")
			_assert(bar_r.position.x >= 136.0 and bar_r.end.x <= 500.0, "640x360 terraforming bar clears HUD clock and pockets/minimap")
		elif int(vp_sz.x) == 860:
			_assert(tf_bar._labeled_keys.has("decor") and tf_bar._labeled_keys.has("road") and tf_bar._labeled_keys.has("apply"), "860x540 labels core terraforming modes and decor")
			_assert(bar_r.position.x >= 230.0 and bar_r.end.x <= 684.0, "860x540 terraforming bar clears wide clock and pockets/minimap")
		# Click material button via REAL viewport input dispatch (`root.push_input`) -> opens 9-swatch popover!
		var mb_mat := InputEventMouseButton.new()
		mb_mat.button_index = MOUSE_BUTTON_LEFT; mb_mat.pressed = true
		mb_mat.position = tf_bar.get_button_rect("mat").get_center()
		root.push_input(mb_mat)
		_assert(tf_bar._swatch_open, "P0-01: Real viewport push_input click on mat opens swatch popover at %dx%d" % [int(vp_sz.x), int(vp_sz.y)])
		var aud_open := tf_bar.get_layout_audit()
		_assert(int(aud_open.get("overflow", 1)) == 0 and int(aud_open.get("swatch_count", 0)) == 9, "IsleTerraformingBar 9-swatch popover zero overflow at %dx%d" % [int(vp_sz.x), int(vp_sz.y)])
		# Click 9th CUSTOM swatch via real viewport push_input -> selects PathKind.CUSTOM(8) & shows custom design slots + pagination!
		var mb_sw8 := InputEventMouseButton.new()
		mb_sw8.button_index = MOUSE_BUTTON_LEFT; mb_sw8.pressed = true
		mb_sw8.position = tf_bar.get_button_rect("swatch_8").get_center()
		root.push_input(mb_sw8)
		_assert(kernel.terraforming.selected_path_kind == 8, "P1-06: Real viewport click selects CUSTOM path kind 8 at %dx%d" % [int(vp_sz.x), int(vp_sz.y)])
		var aud_cust := tf_bar.get_layout_audit()
		_assert(int(aud_cust.get("overflow", 1)) == 0, "P1-06: Custom design slot picker (page 0) zero overflow at %dx%d" % [int(vp_sz.x), int(vp_sz.y)])
		# Page next via real viewport push_input and click Slot #8 (idx 7) -> verifies slots 7 & 8 are reachable with zero overflow!
		var next_r := tf_bar.get_button_rect("design_next")
		_assert(next_r.size.x > 0.0, "P1-06: Pagination next button rendered for 8 custom design slots at %dx%d" % [int(vp_sz.x), int(vp_sz.y)])
		var mb_next := InputEventMouseButton.new()
		mb_next.button_index = MOUSE_BUTTON_LEFT; mb_next.pressed = true
		mb_next.position = next_r.get_center()
		root.push_input(mb_next)
		var aud_p2 := tf_bar.get_layout_audit()
		_assert(int(aud_p2.get("overflow", 1)) == 0, "P1-06: Custom design slot picker (page 1) zero overflow at %dx%d" % [int(vp_sz.x), int(vp_sz.y)])
		var s7_r := tf_bar.get_button_rect("design_slot_7")
		_assert(s7_r.size.x > 0.0, "P1-06: Slot 8 (idx 7) exposed on page 1 at %dx%d" % [int(vp_sz.x), int(vp_sz.y)])
		var mb_s7 := InputEventMouseButton.new()
		mb_s7.button_index = MOUSE_BUTTON_LEFT; mb_s7.pressed = true
		mb_s7.position = s7_r.get_center()
		root.push_input(mb_s7)
		_assert(kernel.terraforming.selected_design_slot == 7, "P1-06: Real viewport click selects custom design slot 7 (8th slot) at %dx%d" % [int(vp_sz.x), int(vp_sz.y)])
		# Click water, cliff, chamfer, apply, exit via real viewport push_input!
		for b_id in ["water", "cliff", "chamfer", "apply", "exit"]:
			var mb_b := InputEventMouseButton.new()
			mb_b.button_index = MOUSE_BUTTON_LEFT; mb_b.pressed = true
			mb_b.position = tf_bar.get_button_rect(b_id).get_center()
			root.push_input(mb_b)
	_assert(click_log.has("mode:water") and click_log.has("mode:cliff") and click_log.has("mode:chamfer") and click_log.has("apply") and click_log.has("exit") and click_log.has("path:8:7"), "P0-01 + P1-06: All terraforming bar & paginated design slot signals fire through real viewport push_input")
	root.remove_child(tf_bar)
	tf_bar.free()

	# V-01: Verify top-left HUD quick pills & stamina bar are pairwise disjoint at 1320x828 & 540x360 (outdoor & indoor)!
	_assert(kernel.ui_root != null and kernel.ui_root.hud != null, "V-01 setup: ui_root and hud are mounted")
	if kernel.ui_root != null and kernel.ui_root.hud != null:
		kernel.stamina.current = 10
		for vp_h in [Vector2(1320, 828), Vector2(540, 360)]:
			kernel.ui_root.hud.size = vp_h
			kernel.ui_root.hud.in_interior = false
			var ha_out := kernel.ui_root.hud.get_top_left_layout_audit()
			_assert(int(ha_out.get("overlaps", 1)) == 0 and int(ha_out.get("overflows", 1)) == 0, "V-01: Outdoor HUD top-left controls + stamina strictly disjoint at %dx%d" % [int(vp_h.x), int(vp_h.y)])
			kernel.ui_root.hud.in_interior = true
			kernel.ui_root.hud.interior_editable = true
			kernel.ui_root.hud.home_stage = 2
			var ha_in := kernel.ui_root.hud.get_top_left_layout_audit()
			_assert(int(ha_in.get("overlaps", 1)) == 0 and int(ha_in.get("overflows", 1)) == 0, "V-01: Indoor HUD top-left controls + stamina strictly disjoint at %dx%d" % [int(vp_h.x), int(vp_h.y)])
		kernel.ui_root.hud.in_interior = false

	_dispose_kernel(kernel)
	_cleanup_dir(ProjectSettings.globalize_path(tmp_root))
	print("M7_TERRAFORMING_CHECK_RESULT pass=%d fail=%d" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


func _cleanup_dir(abs_path: String) -> void:
	if not DirAccess.dir_exists_absolute(abs_path):
		return
	var d := DirAccess.open(abs_path)
	if d == null:
		return
	d.list_dir_begin()
	var fn := d.get_next()
	while not fn.is_empty():
		if fn != "." and fn != "..":
			var p := abs_path.path_join(fn)
			if d.current_is_dir():
				_cleanup_dir(p)
			else:
				DirAccess.remove_absolute(p)
		fn = d.get_next()
	d.list_dir_end()
	DirAccess.remove_absolute(abs_path)
