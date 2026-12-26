extends SceneTree
## G11 Creative Co-Creation Headless Verification Suite (`isle_creative_cocreation_check.gd`):
##   - `IsleCustomWoodcraft`:
##     * W0-2 fail-closed S0-S7 (zero bypass on >1500 tris, forbidden outline ramp, out-of-bounds)
##     * `analyze_sketch_telemetry` (objective seat/table clearance, extents, prim budget, material_cost — 0 aesthetic score)
##     * `revise_sketch` OCC `rev`, max 2 children/parent, non-destructive, `critique_notes <= 8` FIFO
##     * `craft_sketch_item` workbench proximity & real material enforcement
##     * 4 glaze ramps (`wood_drift`, `wall_blush`, `wall_lavender`, `fabric_teal`) lock/unlock parity
##   - `IsleHouseRenovation` & `IsleHouseRenovationModal` & `IsleInteriorDecorUi`:
##     * W0-9 `"harbor"` / `"botanical"` `STYLE_SWATCH` parity
##     * `critique_pins <= 8` advisory-only (Partner cannot approve/spend)
##     * `room_drafts` zero-mutation preview, discard & player-only accept
##   - `IsleNookStop` & `IsleDesigns`:
##     * 4 new `MILES_CATALOG` unlocks (`1500` / `1200` / `2000` / `1000`)
##     * `diy_gallery_plinth` yields `0G` placeable `furn_gallery_plinth` without `"unsellable"`
##     * `sketchbook_expand` 24 -> 48 & `pattern_pro_slots` 10 -> 20 & save/sync roundtrip.

const ValleyCatalogScript = preload("res://scripts/valley_catalog.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleClockScript = preload("res://scripts/isle/world/isle_clock.gd")
const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleIslandGenScript = preload("res://scripts/isle/world/isle_island_gen.gd")
const IsleOnboardingScript = preload("res://scripts/isle/facilities/isle_onboarding.gd")
const IsleHomeScript = preload("res://scripts/isle/facilities/isle_home.gd")
const IsleHouseRenovationScript = preload("res://scripts/isle/facilities/isle_house_renovation.gd")
const IsleHouseRenovationModalScript = preload("res://scripts/isle/ui/isle_house_renovation_modal.gd")
const IsleInteriorDecorUiScript = preload("res://scripts/isle/ui/isle_interior_decor_ui.gd")
const IsleInteriorStageScript = preload("res://scripts/isle/world/isle_interior_stage.gd")
const IsleUgcRegistryScript = preload("res://scripts/isle/agents/isle_ugc_registry.gd")
const IsleUgcValidatorScript = preload("res://scripts/isle/agents/isle_ugc_validator.gd")
const IsleCustomWoodcraftScript = preload("res://scripts/isle/activities/isle_custom_woodcraft.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")
const IsleDiyScript = preload("res://scripts/isle/activities/isle_diy.gd")
const IsleDesignsScript = preload("res://scripts/isle/activities/isle_designs.gd")
const IsleNookStopScript = preload("res://scripts/isle/facilities/isle_nook_stop.gd")
const IsleNookMilesScript = preload("res://scripts/isle/meta/isle_nook_miles.gd")

var _pass: int = 0
var _fail: int = 0
var _failures: Array[String] = []
var _sections_done: int = 0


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


func _run_all() -> void:
	print("=== MaiValley G11 Creative Co-Creation, Woodcraft, Renovation Drafts & Atelier Unlocks Check ===")
	var catalog := ValleyCatalogScript.new()
	catalog.load_all()
	var db := IsleContentDBScript.new()
	db.load_all()
	_assert(not db.items.is_empty() and catalog.blocks.size() > 0, "0.1 ContentDB & ValleyCatalog load cleanly")

	_test_woodcraft_w02_telemetry_revise_craft_and_glazes(catalog, db)
	_test_renovation_w09_critique_pins_and_room_drafts(db)
	_test_nook_stop_4_unlocks_and_atelier_expansions(catalog, db)

	_assert(_sections_done == 3, "9.1 All test sections completed without runtime abort", _sections_done)

	if _fail > 0:
		printerr("ISLE_CREATIVE_COCREATION_CHECK_FAIL pass=%d fail=%d" % [_pass, _fail])
		for f_msg in _failures:
			printerr("  -> %s" % f_msg)
		quit(1)
		return
	print("ISLE_CREATIVE_COCREATION_CHECK_PASS pass=%d fail=0" % _pass)
	quit(0)


func _test_woodcraft_w02_telemetry_revise_craft_and_glazes(catalog: ValleyCatalogScript, db: IsleContentDBScript) -> void:
	print("-- 1. G11 IsleCustomWoodcraft W0-2 Fail-Closed, Telemetry, Revise OCC, Craft & 4 Glaze Ramps --")

	# 1.1 W0-2 fail-closed S0-S7 (zero bypass)
	var over_prims: Array = [{
		"kind": "repeat_linear",
		"count": 18,
		"step": [0.0, 0.05, 0.0],
		"items": [{
			"kind": "arch",
			"pos": [0.0, 0.05, 0.0],
			"span": 0.56,
			"rise": 0.28,
			"depth": 0.14,
			"radial_t": 0.10,
			"segments": 16,
			"ramp": "wood_oak",
		}],
	}]
	var wc_over := IsleCustomWoodcraftScript._finalize_ugc_payload(
		catalog, "vox", "超预算木拱", "麦麦", "ground", "floor",
		false, 0.0, over_prims, [], [], [], PackedStringArray([]), "#C8965E", {"wood_normal": 2}
	)
	_assert(not bool(wc_over.get("ok", true)), "1.1 W0-2 _finalize_ugc_payload fails closed on >1500 tris (no bypass)", wc_over)

	var wc_outline := IsleCustomWoodcraftScript._finalize_ugc_payload(
		catalog, "vox", "描边块", "麦麦", "ground", "floor",
		false, 0.0, [{"kind": "box", "pos": [0.0, 0.3, 0.0], "size": [0.4, 0.6, 0.4], "ramp": "outline"}],
		[], [], [], PackedStringArray([]), "#C8965E", {"wood_normal": 2}
	)
	_assert(not bool(wc_outline.get("ok", true)), "1.2 W0-2 _finalize_ugc_payload fails closed on forbidden outline ramp", wc_outline)

	var val_oob := IsleUgcValidatorScript.validate(catalog, {
		"name": "越界块",
		"place": "floor",
		"fp": [2, 2],
		"tags": [],
		"blueprint": {"primitives": [{"kind": "box", "pos": [4.0, 0.4, 0.0], "size": [0.4, 0.8, 0.4], "ramp": "wood_oak"}]},
	})
	_assert(not bool(val_oob.get("ok", true)) and String(val_oob.get("reason", "")) == "ugc_out_of_bounds", "1.3 W0-2 S0-S7 rejects out-of-bounds geometry fail-closed", val_oob)

	# 1.2 analyze_sketch_telemetry: objective geometry metrics ONLY (NO aesthetic score)
	var chair_bp := IsleCustomWoodcraftScript.make_starter_blueprint("chair_ergo")
	var tel_chair := IsleCustomWoodcraftScript.analyze_sketch_telemetry(chair_bp, db)
	_assert(bool(tel_chair.get("ok", false)) and int(tel_chair.get("seat_sockets", 0)) >= 1 and bool(tel_chair.get("seat_clearance_ok", false)), "1.4 analyze_sketch_telemetry reports valid seat socket & headroom clearance on chair_ergo", tel_chair)
	for forbidden_k in ["aesthetic_score", "beauty_score", "style_score", "score", "rating", "grade"]:
		_assert(not tel_chair.has(forbidden_k), "1.5 analyze_sketch_telemetry contains ZERO subjective key '%s'" % forbidden_k)

	var desk_bp := IsleCustomWoodcraftScript.make_starter_blueprint("desk_lamp")
	var tel_desk := IsleCustomWoodcraftScript.analyze_sketch_telemetry(desk_bp, db)
	_assert(bool(tel_desk.get("ok", false)) and int(tel_desk.get("surface_planes", 0)) >= 1 and int(tel_desk.get("light_clusters", 0)) >= 1, "1.6 analyze_sketch_telemetry detects tabletop surface_planes & lights on desk_lamp", tel_desk)
	var clean_tbl_g := IsleCustomWoodcraftScript.make_empty_grid(8)
	for lx in [1, 6]:
		for lz in [1, 6]:
			for ly in range(3):
				clean_tbl_g[IsleCustomWoodcraftScript.vox_idx_dim(lx, ly, lz, 8)] = IsleCustomWoodcraftScript.pack_voxel(IsleCustomWoodcraftScript.MAT_WALNUT, IsleCustomWoodcraftScript.SHAPE_CYL)
	for tx in range(1, 7):
		for tz in range(1, 7):
			clean_tbl_g[IsleCustomWoodcraftScript.vox_idx_dim(tx, 3, tz, 8)] = IsleCustomWoodcraftScript.pack_voxel(IsleCustomWoodcraftScript.MAT_FUNC_TABLE, IsleCustomWoodcraftScript.SHAPE_BOX)
	var tel_open_tbl := IsleCustomWoodcraftScript.analyze_sketch_telemetry({"dim": 8, "mount_mode": "ground", "grid": clean_tbl_g}, db)
	_assert(bool(tel_open_tbl.get("ok", false)) and int(tel_open_tbl.get("surface_planes", 0)) >= 1 and bool(tel_open_tbl.get("table_clearance_ok", false)), "1.6b analyze_sketch_telemetry reports table_clearance_ok=true on unobstructed tabletop", tel_open_tbl)

	# Obstructing seat headroom flips seat_clearance_ok -> false
	var blocked_g: PackedInt32Array = (chair_bp["grid"] as PackedInt32Array).duplicate()
	blocked_g[IsleCustomWoodcraftScript.vox_idx_dim(3, 5, 3, 8)] = IsleCustomWoodcraftScript.pack_voxel(IsleCustomWoodcraftScript.MAT_OAK, IsleCustomWoodcraftScript.SHAPE_BOX)
	var tel_blk := IsleCustomWoodcraftScript.analyze_sketch_telemetry({"dim": 8, "mount_mode": "ground", "grid": blocked_g}, db)
	_assert(int(tel_blk.get("blocked_seat_cells", 0)) > 0 and not bool(tel_blk.get("seat_clearance_ok", true)), "1.7 analyze_sketch_telemetry objectively detects blocked seat headroom", tel_blk)

	# 1.3 revise_sketch: OCC rev, non-destructive, max 2 children/parent, critique_notes <= 8
	var ugc := IsleUgcRegistryScript.new()
	ugc.setup(db, catalog, null, "wc_slot", true)
	ugc.reset_fresh(2026)

	var parent_rle := IsleCustomWoodcraftScript.encode_grid_rle(chair_bp["grid"] as PackedInt32Array)
	var save_p := ugc.save_woodcraft_sketch({
		"id": "sk_parent_chair",
		"name": "共创橡木椅",
		"dim": 8,
		"mount_mode": "ground",
		"rle": parent_rle,
		"updated_day": 5,
		"author": "player",
		"co_authors": ["玩家"],
		"status": "critique_requested",
	})
	_assert(bool(save_p.get("ok", false)) and int(save_p.get("rev", 0)) == 1, "1.8 Saved parent woodcraft sketch with rev=1", save_p)

	# Stale expected_rev rejected cleanly
	var stale_rev := IsleCustomWoodcraftScript.revise_sketch("sk_parent_chair", {"expected_rev": 99, "note": "过期版本"}, "starter_uchi", ugc, catalog, 5, db, "搭档", false)
	_assert(not bool(stale_rev.get("ok", true)) and String(stale_rev.get("reason", "")) == "sketch_changed", "1.9 revise_sketch rejects stale expected_rev with sketch_changed", stale_rev)

	var stale_note := ugc.add_sketch_critique_note("sk_parent_chair", "starter_uchi", "过期批注", 99, 5)
	_assert(not bool(stale_note.get("ok", true)) and String(stale_note.get("reason", "")) == "sketch_changed", "1.10 add_sketch_critique_note rejects stale expected_rev with sketch_changed", stale_note)

	# Valid child revisions #1 and #2 succeed; #3 rejected with parent_revision_limit_reached
	var rev1 := IsleCustomWoodcraftScript.revise_sketch(
		"sk_parent_chair",
		{"expected_rev": 1, "set_voxels": [{"x": 1, "y": 4, "z": 2, "mat_id": IsleCustomWoodcraftScript.MAT_OAK, "shape_id": IsleCustomWoodcraftScript.SHAPE_BOX}], "note": "加宽左侧扶手"},
		"starter_uchi", ugc, catalog, 5, db, "搭档", false
	)
	var rev2 := IsleCustomWoodcraftScript.revise_sketch(
		"sk_parent_chair",
		{"expected_rev": 1, "set_voxels": [{"x": 6, "y": 4, "z": 2, "mat_id": IsleCustomWoodcraftScript.MAT_OAK, "shape_id": IsleCustomWoodcraftScript.SHAPE_BOX}], "note": "加宽右侧扶手"},
		"clover", ugc, catalog, 5, db, "麦麦", false
	)
	var rev3 := IsleCustomWoodcraftScript.revise_sketch(
		"sk_parent_chair",
		{"expected_rev": 1, "set_voxels": [{"x": 1, "y": 5, "z": 2, "mat_id": IsleCustomWoodcraftScript.MAT_WALNUT, "shape_id": IsleCustomWoodcraftScript.SHAPE_BOX}], "note": "第三份提案"},
		"clover", ugc, catalog, 5, db, "麦麦", false
	)
	_assert(bool(rev1.get("ok", false)) and bool(rev2.get("ok", false)) and ugc.count_child_revisions("sk_parent_chair") == 2, "1.11 revise_sketch creates up to 2 non-destructive child revisions", [rev1, rev2])
	_assert(not bool(rev3.get("ok", true)) and String(rev3.get("reason", "")) == "parent_revision_limit_reached", "1.12 3rd child revision rejected with parent_revision_limit_reached", rev3)
	_assert(String(ugc.get_woodcraft_sketch("sk_parent_chair").get("rle", "")) == parent_rle and ugc.defs.is_empty(), "1.13 revise_sketch never mutates parent sketch and never auto-crafts")

	# Critique notes FIFO cap <= 8
	for ni in range(10):
		var cur_r := int(ugc.get_woodcraft_sketch("sk_parent_chair").get("rev", 1))
		var nr := ugc.add_sketch_critique_note("sk_parent_chair", "starter_uchi", "结构批注 #%d" % (ni + 1), cur_r, 5, "silhouette", "chair")
		_assert(bool(nr.get("ok", false)), "1.14.%d Added sketch critique note %d" % [ni, ni + 1], nr)
	var notes_after: Array = ugc.get_woodcraft_sketch("sk_parent_chair").get("critique_notes", []) as Array
	_assert(notes_after.size() == 8 and String((notes_after[0] as Dictionary).get("text", "")) == "结构批注 #3", "1.15 sketch critique_notes enforces FIFO cap <= 8", notes_after.size())

	# 1.4 4 glaze ramps (wood_drift, wall_blush, wall_lavender, fabric_teal) lock/unlock enforcement
	var expected_ramps: PackedStringArray = PackedStringArray(["wood_drift", "wall_blush", "wall_lavender", "fabric_teal"])
	_assert(IsleCustomWoodcraftScript.GLAZE_PACK_RAMPS == expected_ramps, "1.16 GLAZE_PACK_RAMPS defines exact 4 ramps", IsleCustomWoodcraftScript.GLAZE_PACK_RAMPS)
	var base_materials := IsleCustomWoodcraftScript.get_available_materials(false)
	_assert(base_materials.size() == 15 and base_materials.any(func(m): return m.get("func_kind") == "sign_canvas") and IsleCustomWoodcraftScript.get_available_materials(true).size() == 19, "1.17 sign canvas is available before the four glazes unlock")

	# Adopt child rev1 into parent so we free a child slot to test glaze lock/unlock in revise_sketch
	var adopt_r := ugc.adopt_sketch_revision(String(rev1["sketch_id"]), "玩家", 5)
	_assert(bool(adopt_r.get("ok", false)), "1.18 Adopted child revision into parent sketch cleanly", adopt_r)

	var glaze_locked := IsleCustomWoodcraftScript.revise_sketch(
		"sk_parent_chair",
		{"set_voxels": [{"x": 2, "y": 4, "z": 1, "mat_id": IsleCustomWoodcraftScript.MAT_GLAZE_DRIFT, "shape_id": IsleCustomWoodcraftScript.SHAPE_BOX}]},
		"clover", ugc, catalog, 5, db, "麦麦", false
	)
	_assert(not bool(glaze_locked.get("ok", true)) and String(glaze_locked.get("reason", "")) == "glaze_pack_locked", "1.19 Glaze material rejected when glaze_unlocked=false", glaze_locked)

	var glaze_ok := IsleCustomWoodcraftScript.revise_sketch(
		"sk_parent_chair",
		{"set_voxels": [
			{"x": 2, "y": 4, "z": 1, "mat_id": IsleCustomWoodcraftScript.MAT_GLAZE_DRIFT, "shape_id": IsleCustomWoodcraftScript.SHAPE_BOX},
			{"x": 3, "y": 4, "z": 1, "mat_id": IsleCustomWoodcraftScript.MAT_GLAZE_BLUSH, "shape_id": IsleCustomWoodcraftScript.SHAPE_BOX},
			{"x": 4, "y": 4, "z": 1, "mat_id": IsleCustomWoodcraftScript.MAT_GLAZE_LAVENDER, "shape_id": IsleCustomWoodcraftScript.SHAPE_BOX},
			{"x": 5, "y": 4, "z": 1, "mat_id": IsleCustomWoodcraftScript.MAT_GLAZE_TEAL, "shape_id": IsleCustomWoodcraftScript.SHAPE_BOX},
		]},
		"clover", ugc, catalog, 5, db, "麦麦", true
	)
	_assert(bool(glaze_ok.get("ok", false)) and bool((glaze_ok.get("telemetry", {}) as Dictionary).get("uses_glaze_pack", false)), "1.20 All 4 glaze ramps compile & pass S0-S7 cleanly when glaze_unlocked=true", glaze_ok)

	# 1.5 craft_sketch_item enforces workbench proximity & real materials
	var pockets := IslePocketsScript.new()
	pockets.setup(db, 20)
	var no_wb := IsleCustomWoodcraftScript.craft_sketch_item("sk_parent_chair", ugc, catalog, pockets, db, false, "workbench", "clover", "麦麦", 5)
	var stove_bad := IsleCustomWoodcraftScript.craft_sketch_item("sk_parent_chair", ugc, catalog, pockets, db, true, "stove", "clover", "麦麦", 5)
	var no_mat := IsleCustomWoodcraftScript.craft_sketch_item("sk_parent_chair", ugc, catalog, pockets, db, true, "workbench", "clover", "麦麦", 5)
	_assert(not bool(no_wb.get("ok", true)) and String(no_wb.get("reason", "")) == "wrong_station", "1.21 craft_sketch_item rejects when not at workbench", no_wb)
	_assert(not bool(stove_bad.get("ok", true)) and String(stove_bad.get("reason", "")) == "wrong_station", "1.22 craft_sketch_item rejects kitchen stove station", stove_bad)
	_assert(not bool(no_mat.get("ok", true)), "1.23 craft_sketch_item rejects when required pocket materials are missing", no_mat)

	var parent_tel := IsleCustomWoodcraftScript.analyze_sketch_telemetry(ugc.get_woodcraft_sketch("sk_parent_chair"), db)
	var req_cost: Dictionary = parent_tel.get("material_cost", {}) as Dictionary
	for mk in req_cost.keys():
		pockets.add_item(String(mk), int(req_cost[mk]))
	var craft_ok := IsleCustomWoodcraftScript.craft_sketch_item("sk_parent_chair", ugc, catalog, pockets, db, true, "workbench", "clover", "麦麦", 5)
	_assert(bool(craft_ok.get("ok", false)) and String(craft_ok.get("item_id", "")).begins_with("ugc_"), "1.24 craft_sketch_item succeeds at workbench with exact materials", craft_ok)
	for mk in req_cost.keys():
		_assert(pockets.count_item(String(mk)) == 0, "1.25 Crafting consumed exact real material '%s'" % String(mk), pockets.count_item(String(mk)))
	var crafted_iid := String(craft_ok.get("item_id", ""))
	_assert(pockets.count_item(crafted_iid) == 1 and int(db.get_item(crafted_iid).get("sell_price", -1)) == 0 and not db.item_has_tag(crafted_iid, "unsellable"), "1.26 Crafted UGC item in pockets has sell_price==0 & NO 'unsellable' tag")
	_sections_done += 1


func _test_renovation_w09_critique_pins_and_room_drafts(db: IsleContentDBScript) -> void:
	print("-- 2. G11 IsleHouseRenovation W0-9 Swatches, Advisory critique_pins <= 8 & Zero-Mutation room_drafts --")

	# 2.1 W0-9 "harbor" & "botanical" STYLE_SWATCH parity
	_assert(IsleHouseRenovationModalScript.has_all_style_swatches(), "2.1 W0-9 IsleHouseRenovationModal.has_all_style_swatches() is true")
	_assert(IsleHouseRenovationModalScript.STYLE_SWATCH.has("harbor") and IsleHouseRenovationModalScript.STYLE_SWATCH.has("botanical"), "2.2 W0-9 STYLE_SWATCH includes both 'harbor' and 'botanical'")

	# 2.2 Setup renovation + home + map for draft & critique_pins checks
	var tm := IsleTileMapScript.new()
	IsleIslandGenScript.generate_island(tm, 20261115, 0, "north", "RenoG11", false)
	var home := IsleHomeScript.new()
	home.reset_fresh(2026)
	home.stage = 1
	var onb := IsleOnboardingScript.new()
	onb.tent_pending = false
	var po := tm.get_plaza_origin()
	onb.player_tent_cell = Vector2i(po.x + 8, po.y + 4)
	tm.add_placement({"id": "player_house", "kind": "player_house", "cx": onb.player_tent_cell.x, "cz": onb.player_tent_cell.y, "w": 5, "h": 4, "blocking": true})
	var clock := IsleClockScript.new()
	clock.initialize_fresh("north", 1781524800)

	var reno := IsleHouseRenovationScript.new()
	reno.reset_fresh(1, "terracotta")
	home.renovation = reno

	var target_bp: Dictionary = reno.current_blueprint.duplicate(true)
	var ext_d: Dictionary = (target_bp.get("exterior", {}) as Dictionary).duplicate(true)
	ext_d["style_family"] = "botanical"
	target_bp["exterior"] = ext_d

	var dr_r := reno.save_draft("clover", "", "花房外立面草案", "尝试植物温室风格", target_bp, home, tm, onb, db, clock)
	_assert(bool(dr_r.get("ok", false)), "2.3 Saved renovation exterior draft cleanly", dr_r)
	var draft_id := String((dr_r.get("draft", {}) as Dictionary).get("id", ""))

	# Post 10 Partner critique pins -> FIFO cap <= 8; Partner CANNOT approve (advisory-only!)
	for pi in range(10):
		var pin_r := reno.add_draft_critique_pin("starter_uchi", draft_id, "roof", "屋檐采光建议 #%d" % (pi + 1), ["door_oak"], clock)
		_assert(bool(pin_r.get("ok", false)), "2.4.%d Partner posted advisory critique pin %d" % [pi, pi + 1], pin_r)
	var pins := reno.get_draft_critique_pins(draft_id)
	_assert(pins.size() == 8 and String(pins[0].get("note", "")) == "屋檐采光建议 #3", "2.5 critique_pins strictly FIFO-capped at <= 8", pins.size())

	var partner_approve := reno.review_draft("starter_uchi", draft_id, "approved", "尝试越权批准", clock)
	_assert(not bool(partner_approve.get("ok", true)) and String(partner_approve.get("reason", "")) == "player_only", "2.6 Partner review_draft(approved) rejected with player_only (strictly advisory-only)", partner_approve)

	# 2.3 room_drafts zero-mutation preview, discard & player-only accept
	var pockets := IslePocketsScript.new()
	pockets.setup(db, 20)
	pockets.add_item("furn_wooden_chair", 1)
	home.rooms["main"]["items"] = []
	var placed_ch := home.apply_interior_op({"kind": "place", "room_id": "main", "source": "pocket", "source_idx": 0, "x2": -2, "z2": -2, "rot": 0}, pockets, db)
	var ch_uid := String((placed_ch.get("placed", {}) as Dictionary).get("uid", ""))
	_assert(bool(placed_ch.get("ok", false)) and not ch_uid.is_empty(), "2.7 Placed chair in main room for room_drafts test")

	var live_before: String = JSON.stringify(home.rooms["main"]["items"])
	var rd1 := reno.add_room_draft("clover", "main", "靠窗摆位", "把木椅移到东侧", [{"kind": "move", "uid": ch_uid, "x2": 2, "z2": -2, "rot": 90}], home, db, {}, clock)
	var rd2 := reno.add_room_draft("clover", "main", "南角摆位", "把木椅移到南侧", [{"kind": "move", "uid": ch_uid, "x2": 2, "z2": 2, "rot": 180}], home, db, {}, clock)
	_assert(bool(rd1.get("ok", false)) and bool(rd2.get("ok", false)), "2.8 Saved 2 room_drafts cleanly", [rd1, rd2])
	var rd1_id := String((rd1.get("room_draft", {}) as Dictionary).get("id", ""))
	var rd2_id := String((rd2.get("room_draft", {}) as Dictionary).get("id", ""))
	_assert(JSON.stringify(home.rooms["main"]["items"]) == live_before, "2.9 Adding room_drafts performs ZERO mutation on live home.rooms")

	# Preview inside IsleInteriorDecorUi -> still zero mutation!
	var stage_stub := IsleInteriorStageScript.new()
	root.add_child(stage_stub)
	stage_stub.room_id = "main"
	var decor_ui := IsleInteriorDecorUiScript.new()
	decor_ui.db = db
	decor_ui.home = home
	decor_ui.pockets = pockets
	decor_ui.stage = stage_stub
	decor_ui.set_room_drafts_override(reno.list_room_drafts("main", true))
	var avail_ds := decor_ui.get_available_room_drafts("main")
	var prev_ok := decor_ui.preview_room_draft(rd1_id)
	_assert(avail_ds.size() == 2 and prev_ok and decor_ui.is_previewing_room_draft() and JSON.stringify(home.rooms["main"]["items"]) == live_before, "2.10 IsleInteriorDecorUi previews room_draft with ZERO mutation to live home.rooms", [avail_ds.size(), prev_ok])
	decor_ui.clear_room_draft_preview()
	decor_ui.free()
	stage_stub.free()

	# Non-player cannot accept; player discard leaves live rooms untouched
	var clover_acc := reno.accept_room_draft("clover", rd1_id, home, pockets, db, clock)
	_assert(not bool(clover_acc.get("ok", true)) and String(clover_acc.get("reason", "")) == "player_only", "2.11 accept_room_draft rejects non-player actor with player_only", clover_acc)
	var disc_r := reno.discard_room_draft("player", rd1_id)
	_assert(bool(disc_r.get("ok", false)) and JSON.stringify(home.rooms["main"]["items"]) == live_before and reno.get_room_draft(rd1_id).is_empty(), "2.12 discard_room_draft deletes draft cleanly with ZERO mutation to live rooms", disc_r)

	# Player accept applies staged move to live home.rooms cleanly
	var acc_r := reno.accept_room_draft("player", rd2_id, home, pockets, db, clock)
	var moved_ch := home.find_room_item("main", ch_uid)
	_assert(bool(acc_r.get("ok", false)) and int(acc_r.get("applied_ops", 0)) == 1 and int(moved_ch.get("x2", -99)) == 2 and int(moved_ch.get("z2", -99)) == 2, "2.13 Player accept_room_draft applies staged move to live home.rooms", [acc_r, moved_ch])
	_sections_done += 1


func _test_nook_stop_4_unlocks_and_atelier_expansions(catalog: ValleyCatalogScript, db: IsleContentDBScript) -> void:
	print("-- 3. G11 IsleNookStop 4 New MILES_CATALOG Unlocks (1500/1200/2000/1000) & Atelier Caps --")
	var expected_costs := {
		"sketchbook_expand": 1500,
		"woodcraft_glaze_pack": 1200,
		"pattern_pro_slots": 2000,
		"diy_gallery_plinth": 1000,
	}
	var found_costs: Dictionary = {}
	for offer in IsleNookStopScript.MILES_CATALOG:
		var oid := String(offer.get("id", ""))
		if expected_costs.has(oid):
			found_costs[oid] = int(offer.get("cost", -1))
	for oid in expected_costs.keys():
		_assert(int(found_costs.get(oid, -1)) == int(expected_costs[oid]), "3.1 MILES_CATALOG offer '%s' has exact cost %d" % [oid, expected_costs[oid]], found_costs)

	var ns := IsleNookStopScript.new()
	ns.reset_fresh(2026)
	var wallet := IsleWalletScript.new()
	wallet.reset_fresh()
	wallet.add_miles(10000)
	var pockets := IslePocketsScript.new()
	pockets.setup(db, 20)
	var diy := IsleDiyScript.new()
	diy.setup(db)
	var nook_miles := IsleNookMilesScript.new()
	nook_miles.reset_fresh()
	var ugc := IsleUgcRegistryScript.new()
	ugc.setup(db, catalog, null, "ns_slot", true)
	ugc.reset_fresh(2026)
	var designs := IsleDesignsScript.new()
	designs.reset_fresh()

	_assert(ugc.get_sketch_cap() == 24 and designs.get_max_p32_slots() == 10 and not ns.has_woodcraft_glaze_pack(), "3.2 Baseline atelier caps are 24 sketches, 10 p32 slots, glaze locked")

	var r_sk := ns.redeem_miles_offer("sketchbook_expand", wallet, pockets, diy, nook_miles, null, null, db, false, null, ugc, designs)
	var r_gl := ns.redeem_miles_offer("woodcraft_glaze_pack", wallet, pockets, diy, nook_miles, null, null, db, false, null, ugc, designs)
	var r_p32 := ns.redeem_miles_offer("pattern_pro_slots", wallet, pockets, diy, nook_miles, null, null, db, false, null, ugc, designs)
	var r_pl := ns.redeem_miles_offer("diy_gallery_plinth", wallet, pockets, diy, nook_miles, null, null, db, false, null, ugc, designs)

	_assert(bool(r_sk.get("ok", false)) and ugc.get_sketch_cap() == 48, "3.3 sketchbook_expand (1500) expands sketch_cap 24 -> 48", [r_sk, ugc.get_sketch_cap()])
	_assert(bool(r_gl.get("ok", false)) and ns.has_woodcraft_glaze_pack(), "3.4 woodcraft_glaze_pack (1200) unlocks 4 glaze ramps", r_gl)
	_assert(bool(r_p32.get("ok", false)) and designs.get_max_p32_slots() == 20, "3.5 pattern_pro_slots (2000) expands max_p32_slots 10 -> 20", [r_p32, designs.get_max_p32_slots()])
	_assert(bool(r_pl.get("ok", false)) and pockets.count_item("furn_gallery_plinth") == 1, "3.6 diy_gallery_plinth (1000) grants furn_gallery_plinth into pockets", r_pl)
	_assert(wallet.miles == 10000 - (1500 + 1200 + 2000 + 1000), "3.7 Total miles deducted equals exact 5700 印记", wallet.miles)

	# Gallery plinth item contract: sell_price == 0, NO "unsellable", placeable in IsleHome
	var plinth_def := db.get_item("furn_gallery_plinth")
	var home := IsleHomeScript.new()
	home.reset_fresh(2026)
	home.stage = 1
	home.rooms["main"]["items"] = []
	_assert(int(plinth_def.get("sell_price", -1)) == 0 and not db.item_has_tag("furn_gallery_plinth", "unsellable") and home._is_decoratable_item("furn_gallery_plinth", db), "3.8 furn_gallery_plinth has sell_price==0, NO 'unsellable' tag, and is decoratable", plinth_def)
	var pl_slot := -1
	for pi in range(pockets.slots.size()):
		if String((pockets.slots[pi] as Dictionary).get("id", "")) == "furn_gallery_plinth":
			pl_slot = pi
			break
	var place_plinth := home.apply_interior_op({"kind": "place", "room_id": "main", "source": "pocket", "source_idx": pl_slot, "x2": 0, "z2": 0, "rot": 0}, pockets, db)
	_assert(bool(place_plinth.get("ok", false)), "3.9 furn_gallery_plinth places inside IsleHome cleanly", place_plinth)

	# Re-redeem blocked & save/sync roundtrip preserves unlocks
	var dup_sk := ns.redeem_miles_offer("sketchbook_expand", wallet, pockets, diy, nook_miles, null, null, db, false, null, ugc, designs)
	_assert(not bool(dup_sk.get("ok", true)) and String(dup_sk.get("reason", "")) == "already_redeemed", "3.10 Once-only unlock cannot be redeemed twice", dup_sk)

	var ns_snap := ns.to_dict()
	var ns2 := IsleNookStopScript.new()
	ns2.from_dict(ns_snap)
	var ugc_sync := IsleUgcRegistryScript.new()
	ugc_sync.setup(db, catalog, null, "ns_sync", true)
	ugc_sync.reset_fresh(2026)
	var des_sync := IsleDesignsScript.new()
	des_sync.reset_fresh()
	ns2.sync_atelier_unlocks(ugc_sync, des_sync)
	_assert(ns2.has_woodcraft_glaze_pack() and ugc_sync.get_sketch_cap() == 48 and des_sync.get_max_p32_slots() == 20, "3.11 NookStop roundtrip + sync_atelier_unlocks restores glaze, 48 sketches & 20 p32 slots")
	_sections_done += 1
