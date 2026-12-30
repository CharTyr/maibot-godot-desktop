extends SceneTree
## Headless E2E Verification Suite for the Full-Screen 3D Voxel Woodcraft Studio:
##   1. 5 Carpenter Shapes & Greedy Merging + All 6 Official Starter Blueprints -> S0-S7 Validator parity
##   2. 4 Functional Soul Voxels: multi-seat bench sockets, multi-tier surface_planes, OmniLight3D spawn, pocket hybrid flower tinting
##   3. Pure-Math 3D Amanatides & Woo DDA Raycaster + Studio Tools (Symmetry rot-mirror, Beam, Coplanar Extrude/Cut, Flood Paint, Nudge, 8<->12 Resize, RLE)
##   4. Sketchbook Persistence in IsleUgcRegistry (save / overwrite / delete / to_dict -> from_dict round-trip)
##   5. Full UI Layout Gate across 540x360, 660x414, 800x450, 1320x828 + IsleUiRoot workbench modal transitions & indoor surface/wall placement.

const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleDiyScript = preload("res://scripts/isle/activities/isle_diy.gd")
const IsleOnboardingScript = preload("res://scripts/isle/facilities/isle_onboarding.gd")
const IsleUgcRegistryScript = preload("res://scripts/isle/agents/isle_ugc_registry.gd")
const IsleCustomWoodcraftScript = preload("res://scripts/isle/activities/isle_custom_woodcraft.gd")
const IsleWoodcraftStudioModalScript = preload("res://scripts/isle/ui/isle_woodcraft_studio_modal.gd")
const IsleUiRootScript = preload("res://scripts/isle/ui/isle_ui_root.gd")
const IsleRoomLayoutScript = preload("res://scripts/isle/world/isle_room_layout.gd")
const IsleInteriorSpecsScript = preload("res://scripts/isle/world/isle_interior_specs.gd")
const IsleItemModelForgeScript = preload("res://scripts/isle/world/isle_item_model_forge.gd")

var _fails: int = 0
var _checks: int = 0


func _assert(cond: bool, label: String) -> void:
	_checks += 1
	if not cond:
		_fails += 1
		printerr("  [FAIL] ", label)
	else:
		print("  [OK] ", label)


func _push_ui_click(ui_root: Variant, local_pt: Vector2) -> void:
	## Real pointer dispatch through the UI SubViewport so modal _gui_input / keycap state runs for real.
	var vp: SubViewport = ui_root.ui_sub_viewport
	var mm := InputEventMouseMotion.new()
	mm.position = local_pt
	mm.global_position = local_pt
	vp.push_input(mm, true)
	for down in [true, false]:
		var mb := InputEventMouseButton.new()
		mb.position = local_pt
		mb.global_position = local_pt
		mb.button_index = MOUSE_BUTTON_LEFT
		mb.pressed = down
		vp.push_input(mb, true)


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	print("=== Mai Valley 3D Voxel Woodcraft Studio E2E Verification ===")
	var db := IsleContentDBScript.new()
	db.load_all()
	var catalog := ValleyCatalog.new()
	catalog.load_all()
	var pockets := IslePocketsScript.new()
	pockets.setup(db)
	var diy := IsleDiyScript.new()
	diy.setup(db)
	var onboarding := IsleOnboardingScript.new()
	onboarding.player_name = "茶茶"
	var reg := IsleUgcRegistryScript.new()
	reg.setup(db, catalog, null, "woodcraft_test", true)

	_test_starter_blueprints_and_functional_voxels(db, catalog, pockets, reg)
	_test_3d_dda_raycaster_and_sculpt_tools()
	_test_sketchbook_persistence(db, catalog)
	_test_ui_resolutions_and_workbench_flow(db, catalog, pockets, diy, onboarding, reg)

	if _fails > 0:
		printerr("WOODCRAFT_STUDIO_CHECK_FAIL checks=%d fails=%d" % [_checks, _fails])
		quit(1)
		return
	print("WOODCRAFT_STUDIO_CHECK_PASS checks=%d" % _checks)
	quit(0)


func _test_starter_blueprints_and_functional_voxels(
	db: IsleContentDBScript,
	catalog: ValleyCatalog,
	pockets: IslePocketsScript,
	reg: IsleUgcRegistryScript
) -> void:
	print("-- 1. Starter Blueprints, 5 Shapes & Functional Soul Voxels --")
	var results_by_id: Dictionary = {}
	for sb in IsleCustomWoodcraftScript.STARTER_BLUEPRINTS:
		var pid := String(sb["id"])
		var spec := IsleCustomWoodcraftScript.make_starter_blueprint(pid)
		var dim_v := int(spec["dim"])
		var mount_s := String(spec["mount_mode"])
		var grid: PackedInt32Array = spec["grid"] as PackedInt32Array
		var flw := "flower_rose_blue" if pid == "bench_pergola" and db.items.has("flower_rose_blue") else ""
		var res := IsleCustomWoodcraftScript.compile_voxel_studio(
			catalog, grid, dim_v, mount_s, String(spec["name"]), "茶茶", flw, db
		)
		_assert(bool(res.get("ok", false)), "Starter '%s' compiles cleanly" % pid)
		var filled := int(res.get("filled_count", 0))
		var prims := int(res.get("prim_count", 0))
		_assert(prims > 0 and prims < filled, "Starter '%s' greedy merges (%d voxels -> %d prims)" % [pid, filled, prims])
		results_by_id[pid] = res

	# Verify ergonomic chair seat socket
	var chair_r: Dictionary = results_by_id["chair_ergo"] as Dictionary
	var chair_tags: Array = chair_r["tags"] as Array
	var chair_bp: Dictionary = chair_r["bp"] as Dictionary
	_assert(chair_tags.has("seat") and (chair_bp.get("sockets", []) as Array).size() == 1, "chair_ergo generates 1 real seat socket")

	# Verify 2-tier arched curio shelf surface_planes & indoor surface hosting
	var shelf_r: Dictionary = results_by_id["shelf_arch"] as Dictionary
	var shelf_tags: Array = shelf_r["tags"] as Array
	var shelf_bp: Dictionary = shelf_r["bp"] as Dictionary
	var shelf_planes: Array = shelf_bp.get("surface_planes", []) as Array
	_assert(shelf_tags.has("table") and shelf_planes.size() >= 2, "shelf_arch generates multi-tier surface_planes (%d tiers)" % shelf_planes.size())

	# Verify pergola bench: 2-person seating + twin lights + living flora!
	var bench_r: Dictionary = results_by_id["bench_pergola"] as Dictionary
	var bench_tags: Array = bench_r["tags"] as Array
	var bench_bp: Dictionary = bench_r["bp"] as Dictionary
	var bench_seats: Array = bench_bp.get("sockets", []) as Array
	_assert(bench_tags.has("seat") and bench_seats.size() >= 2, "bench_pergola wide cushion spawns 2 side-by-side seat sockets")
	_assert(bench_tags.has("light") and bench_tags.has("plant"), "bench_pergola combines seat + light + plant tags")

	# Register & forge 3D Node3D via IsleItemModelForge -> verify real OmniLight3D grandchildren & indoor placement!
	var reg_b := reg.register_validated_creation(bench_r, "clover", 1, true)
	_assert(bool(reg_b.get("ok", false)) and reg.publish_runtime_item(String(bench_r["item_id"])), "bench_pergola registers & publishes to runtime catalog")
	var bench_node: Node3D = IsleItemModelForgeScript.build_item_model(String(bench_r["item_id"]), db, catalog)
	_assert(bench_node != null, "IsleItemModelForge builds bench_pergola 3D mesh")
	if bench_node != null:
		var omnis: Array[Node] = bench_node.find_children("*", "OmniLight3D", true, false)
		_assert(omnis.size() >= 1, "Forged bench_pergola spawns %d OmniLight3D night light node(s)" % omnis.size())
		bench_node.free()
	else:
		_assert(false, "Skipped bench_pergola OmniLight3D assertion because bench_node was null")

	# Register shelf_arch & wall_curio and verify indoor IsleRoomLayout table-host & wall mounting contracts!
	var shelf_id := String(shelf_r["item_id"])
	var wall_r: Dictionary = results_by_id["wall_curio"] as Dictionary
	var wall_id := String(wall_r["item_id"])
	var reg_s := reg.register_validated_creation(shelf_r, "clover", 1, true)
	var reg_w := reg.register_validated_creation(wall_r, "clover", 1, true)
	_assert(bool(reg_s.get("ok", false)) and bool(reg_w.get("ok", false)), "shelf_arch & wall_curio register in IsleUgcRegistry")
	reg.publish_runtime_item(shelf_id)
	reg.publish_runtime_item(wall_id)
	_assert(String(wall_r["place"]) == "wall" and not bool((wall_r["bp"] as Dictionary).get("rotatable", true)), "wall_curio enforces place=wall & rotatable=false")
	_assert(IsleRoomLayoutScript.item_is_table_host(shelf_id, db), "IsleRoomLayout recognizes shelf_arch as indoor surface host")
	var surf_y := IsleRoomLayoutScript.get_table_surface_y(shelf_id, db, catalog)
	_assert(surf_y >= 0.35 and surf_y <= 1.65, "IsleRoomLayout resolves shelf_arch surface_y = %.2fm" % surf_y)

	var room_spec: Dictionary = IsleInteriorSpecsScript.site_room_spec("player_home", "main", {"home_stage": 2})
	var mask_info: Dictionary = IsleInteriorSpecsScript.build_mask_info(room_spec)
	var placed: Array = []
	var chk_shelf: Dictionary = IsleRoomLayoutScript.can_place(placed, mask_info, shelf_id, -2, -2, 0, db)
	_assert(bool(chk_shelf.get("ok", false)), "shelf_arch passes IsleRoomLayout.can_place on indoor floor")
	placed.append({"uid": "p_shelf", "id": shelf_id, "x2": -2, "z2": -2, "rot": 0})

	var cup_id := ""
	for cand_k in db.items.keys():
		var idef := db.get_item(String(cand_k))
		var fp_c: Array = idef.get("fp", [2, 2]) as Array
		if String(idef.get("place", "")) == "surface" and int(fp_c[0]) <= 2 and int(fp_c[1]) <= 2:
			cup_id = String(cand_k)
			break
	_assert(not cup_id.is_empty(), "ContentDB has a <=2x2 indoor surface item for custom shelf hosting check")
	if not cup_id.is_empty():
		var chk_cup: Dictionary = IsleRoomLayoutScript.can_place(placed, mask_info, cup_id, -2, -2, 0, db)
		_assert(bool(chk_cup.get("ok", false)), "Custom 台面格 shelf physically hosts indoor surface item (%s) in IsleRoomLayout" % cup_id)
	else:
		_assert(false, "Skipped indoor surface-hosting assertion because no <=2x2 surface item was found")

	var min_wz := int(mask_info.get("oz", -6))
	var wall_spot: Dictionary = IsleRoomLayoutScript.find_spiral_free_spot(placed, mask_info, wall_id, -3, min_wz + 1, 0, db)
	_assert(bool(wall_spot.get("ok", false)), "Custom 壁挂 woodcraft mounts cleanly on indoor wall (x2=%s, z2=%s)" % [str(wall_spot.get("x2", 0)), str(wall_spot.get("z2", 0))])


func _test_3d_dda_raycaster_and_sculpt_tools() -> void:
	print("-- 2. 3D Amanatides & Woo DDA Raycaster & Studio Sculpt Tools --")
	var d := 8
	var g := IsleCustomWoodcraftScript.make_empty_grid(d)
	var cm := IsleCustomWoodcraftScript.studio_cell_m(d)

	# 1. Empty floor raycast straight down into cell (3, 0, 4)
	var target_floor := IsleCustomWoodcraftScript.studio_cell_center(Vector3i(3, 0, 4), d)
	var hit_f := IsleCustomWoodcraftScript.raycast_voxel_grid(g, d, "ground", target_floor + Vector3(0.0, 2.0, 0.0), Vector3(0.0, -1.0, 0.0))
	_assert(bool(hit_f.get("hit", false)) and String(hit_f.get("kind", "")) == "floor" and (hit_f["place_cell"] as Vector3i) == Vector3i(3, 0, 4), "3D DDA raycast hits exact empty floor cell (3,0,4)")

	# 2. Place a left quarter-arch with X-symmetry ON -> verify right mirror gets auto-flipped right quarter-arch!
	IsleCustomWoodcraftScript.apply_line_stroke(g, d, "ground", Vector3i(2, 0, 4), Vector3i(2, 0, 4), IsleCustomWoodcraftScript.MAT_OAK, IsleCustomWoodcraftScript.SHAPE_ARCH, 0, 1)
	var v_left := g[IsleCustomWoodcraftScript.vox_idx_dim(2, 0, 4, d)]
	var v_right := g[IsleCustomWoodcraftScript.vox_idx_dim(5, 0, 4, d)]
	_assert(IsleCustomWoodcraftScript.unpack_shape(v_left) == IsleCustomWoodcraftScript.SHAPE_ARCH and IsleCustomWoodcraftScript.unpack_rot(v_left) == 0, "Left arch placed with rot_q=0")
	_assert(IsleCustomWoodcraftScript.unpack_shape(v_right) == IsleCustomWoodcraftScript.SHAPE_ARCH and IsleCustomWoodcraftScript.unpack_rot(v_right) == 1, "X-Symmetry auto-mirrors directional arch rot_q 0 -> 1")

	# 3. Raycast from +Z front against cell (2, 0, 4) -> verify +Z face normal (0, 0, 1) and place_cell (2, 0, 5)
	var c_204 := IsleCustomWoodcraftScript.studio_cell_center(Vector3i(2, 0, 4), d)
	var hit_front := IsleCustomWoodcraftScript.raycast_voxel_grid(g, d, "ground", c_204 + Vector3(0.0, 0.0, cm * 3.0), Vector3(0.0, 0.0, -1.0))
	_assert(
		bool(hit_front.get("hit", false))
		and String(hit_front.get("kind", "")) == "voxel"
		and (hit_front["voxel"] as Vector3i) == Vector3i(2, 0, 4)
		and (hit_front["normal"] as Vector3i) == Vector3i(0, 0, 1)
		and (hit_front["place_cell"] as Vector3i) == Vector3i(2, 0, 5),
		"3D DDA raycast identifies exact +Z front face normal & adjacent place_cell"
	)

	# 4. Coplanar Silhouette Extrude (推拉): draw a 2x2 vertical silhouette at z=2 and extrude +1 layer toward +Z!
	var g2 := IsleCustomWoodcraftScript.make_empty_grid(d)
	for x in [3, 4]:
		for y in [0, 1]:
			g2[IsleCustomWoodcraftScript.vox_idx_dim(x, y, 2, d)] = IsleCustomWoodcraftScript.pack_voxel(IsleCustomWoodcraftScript.MAT_CEDAR, IsleCustomWoodcraftScript.SHAPE_WEDGE, 1)
	var n_pulled := IsleCustomWoodcraftScript.apply_pullblox_extrude(g2, d, "ground", Vector3i(3, 0, 2), Vector3i(0, 0, 1), false, 0)
	_assert(n_pulled == 4 and IsleCustomWoodcraftScript.count_filled_cells(g2) == 8, "Coplanar silhouette extrude pulls entire 2x2 profile +1 cell deep")

	# 5. Flood-Fill Paint Bucket preserves shape & rotation while changing material
	var n_painted := IsleCustomWoodcraftScript.apply_flood_paint(g2, d, "ground", Vector3i(3, 0, 3), IsleCustomWoodcraftScript.MAT_NAVY)
	var sample_p := g2[IsleCustomWoodcraftScript.vox_idx_dim(4, 1, 3, d)]
	_assert(
		n_painted == 8
		and IsleCustomWoodcraftScript.unpack_mat(sample_p) == IsleCustomWoodcraftScript.MAT_NAVY
		and IsleCustomWoodcraftScript.unpack_shape(sample_p) == IsleCustomWoodcraftScript.SHAPE_WEDGE
		and IsleCustomWoodcraftScript.unpack_rot(sample_p) == 1,
		"3D flood-fill paint bucket recolors connected component while preserving wedge shape & rot_q"
	)

	# 6. Lossless 6-way nudge & edge protection + 8<->12 resize + RLE round-trip
	var nudged := IsleCustomWoodcraftScript.nudge_grid_lossless(g2, d, "ground", Vector3i(0, 1, 0))
	_assert(bool(nudged.get("ok", false)), "Lossless +Y whole-model nudge succeeds")
	var g_nudged: PackedInt32Array = nudged["grid"] as PackedInt32Array
	_assert(g_nudged[IsleCustomWoodcraftScript.vox_idx_dim(3, 0, 2, d)] == 0 and g_nudged[IsleCustomWoodcraftScript.vox_idx_dim(3, 2, 2, d)] > 0, "Nudge shifts occupied voxels up by 1 cell")

	var g12 := IsleCustomWoodcraftScript.resize_grid_preserving_center(g_nudged, 8, 12, "ground")
	_assert(g12.size() == 1728 and IsleCustomWoodcraftScript.count_filled_cells(g12) == 8, "8->12 grid scale toggle preserves all 8 blocks centered")

	var rle := IsleCustomWoodcraftScript.encode_grid_rle(g12)
	var g12_back := IsleCustomWoodcraftScript.decode_grid_rle(rle, 12)
	_assert(rle.length() < 180 and g12_back == g12, "Compact RLE codec round-trips 12x12x12 grid bit-identically (%d chars)" % rle.length())


func _test_sketchbook_persistence(db: IsleContentDBScript, catalog: ValleyCatalog) -> void:
	print("-- 3. Persistent Blueprint Sketchbook Round-Trip --")
	var reg_a := IsleUgcRegistryScript.new()
	reg_a.setup(db, catalog, null, "sk_test", true)
	var sb := IsleCustomWoodcraftScript.make_starter_blueprint("desk_lamp")
	var rle := IsleCustomWoodcraftScript.encode_grid_rle(sb["grid"] as PackedInt32Array)
	var sv_res := reg_a.save_woodcraft_sketch({
		"name": "我的胡桃书桌",
		"dim": 12,
		"mount_mode": "ground",
		"rle": rle,
		"flower_id": "",
		"updated_day": 5,
	})
	_assert(bool(sv_res.get("ok", false)), "save_woodcraft_sketch stores player blueprint")
	var sid := String(sv_res.get("id", ""))
	var saved_dict := reg_a.to_dict()

	var reg_b := IsleUgcRegistryScript.new()
	reg_b.setup(db, catalog, null, "sk_test", true)
	reg_b.from_dict(saved_dict)
	var loaded_list := reg_b.list_woodcraft_sketches()
	_assert(loaded_list.size() == 1 and String(loaded_list[0]["name"]) == "我的胡桃书桌" and String(loaded_list[0]["rle"]) == rle, "IsleUgcRegistry to_dict -> from_dict restores sketchbook RLE intact")
	_assert(reg_b.delete_woodcraft_sketch(sid) and reg_b.list_woodcraft_sketches().is_empty(), "delete_woodcraft_sketch removes blueprint cleanly")


func _test_ui_resolutions_and_workbench_flow(
	db: IsleContentDBScript,
	catalog: ValleyCatalog,
	pockets: IslePocketsScript,
	diy: IsleDiyScript,
	onboarding: IsleOnboardingScript,
	reg: IsleUgcRegistryScript
) -> void:
	print("-- 4. Multi-Resolution Zero-Overflow Audit & Workbench UI Flow --")
	var studio := IsleWoodcraftStudioModalScript.new()
	root.add_child(studio)
	studio.setup(db, pockets, onboarding, reg, catalog)
	studio.open_modal(true, "workbench")

	for vp_sz: Vector2 in [Vector2(540, 360), Vector2(660, 414), Vector2(800, 450), Vector2(1320, 828)]:
		studio.size = vp_sz
		studio._sketchbook_open = false
		var audit_closed := studio.get_layout_audit()
		_assert(
			int(audit_closed["overflow"]) == 0 and int(audit_closed["internal_overlaps"]) == 0,
			"IsleWoodcraftStudioModal %dx%d zero overflow & zero overlap (stage=%.0fx%.0f)" % [int(vp_sz.x), int(vp_sz.y), (audit_closed["stage_rect"] as Rect2).size.x, (audit_closed["stage_rect"] as Rect2).size.y]
		)
		studio._sketchbook_open = true
		var audit_open := studio.get_layout_audit()
		var vp_rect := Rect2(Vector2.ZERO, vp_sz)
		var dr_ok := studio._drawer_rect.has_area() and vp_rect.grow(0.5).encloses(studio._drawer_rect)
		_assert(int(audit_open["overflow"]) == 0 and dr_ok, "IsleWoodcraftStudioModal %dx%d with Sketchbook drawer open zero overflow and drawer fits viewport" % [int(vp_sz.x), int(vp_sz.y)])
	studio._sketchbook_open = false

	# Test analytical stage ray projection hitting the loaded starter chair in headless mode!
	studio.size = Vector2(660, 414)
	studio._compute_layout()
	studio._update_camera_transform()
	var center_cell_w := IsleCustomWoodcraftScript.studio_cell_center(Vector3i(3, 3, 3), studio._dim)
	var screen_pt := studio.project_world_to_stage(center_cell_w)
	var ray_d := studio.project_stage_ray(screen_pt)
	var stage_hit := IsleCustomWoodcraftScript.raycast_voxel_grid(studio._grid, studio._dim, studio._mount_mode, ray_d["origin"] as Vector3, ray_d["dir"] as Vector3)
	_assert(bool(stage_hit.get("hit", false)) and String(stage_hit.get("kind", "")) == "voxel", "Stage 2D->3D orthographic ray projection hits starter chair voxel accurately")

	# Test Undo / Redo inside modal after button clear
	var before_cnt := IsleCustomWoodcraftScript.count_filled_cells(studio._grid)
	studio._handle_button_click("clear")
	_assert(IsleCustomWoodcraftScript.count_filled_cells(studio._grid) == 0, "Studio Clear button empties grid")
	studio._handle_button_click("undo")
	_assert(IsleCustomWoodcraftScript.count_filled_cells(studio._grid) == before_cnt, "Studio Undo restores all %d voxels" % before_cnt)
	studio._handle_button_click("redo")
	_assert(IsleCustomWoodcraftScript.count_filled_cells(studio._grid) == 0, "Studio Redo re-applies clear")
	studio._handle_button_click("undo")

	var encoded := IsleCustomWoodcraftScript.encode_grid_rle(studio._grid)
	var a := reg.save_woodcraft_sketch({"name": "甲", "dim": studio._dim, "rle": encoded})
	var b := reg.save_woodcraft_sketch({"name": "乙", "dim": studio._dim, "rle": encoded})
	studio._load_saved_sketch(reg.get_woodcraft_sketch(a.id))
	studio._selected_saved_sketch_id = b.id
	studio._load_saved_sketch(reg.get_woodcraft_sketch(b.id))
	studio._do_undo()
	_assert(studio._active_sketch_id == a.id and studio._selected_saved_sketch_id == a.id and studio._custom_name_text == "甲", "Undo restores sketch identity and overwrite target")
	reg.delete_woodcraft_sketch(b.id)
	studio._do_redo()
	_assert(studio._active_sketch_id.is_empty() and studio._selected_saved_sketch_id.is_empty(), "Redo cannot overwrite a deleted sketch")
	studio._load_saved_sketch(reg.get_woodcraft_sketch(a.id))
	studio._push_undo()
	var copied := reg.save_woodcraft_sketch({"name": "副本", "dim": studio._dim, "rle": encoded})
	studio.notify_sketch_save_result(copied)
	studio._do_undo()
	_assert(studio._selected_saved_sketch_id == copied.id, "Save as isolates prior overwrite targets")
	studio._do_undo()
	_assert(studio._selected_saved_sketch_id.is_empty(), "Previous canvas survives Save As without an unsafe overwrite target")
	studio.free()

	# Test IsleUiRoot seamless transition: open_diy -> click [自由木雕] -> woodcraft_studio_modal opens -> back_to_recipes -> diy_modal opens!
	var ui_root := IsleUiRootScript.new()
	root.add_child(ui_root)
	ui_root._ctx["db"] = db
	ui_root._ctx["pockets"] = pockets
	ui_root._ctx["diy"] = diy
	ui_root._ctx["onboarding"] = onboarding
	ui_root._ctx["ugc_registry"] = reg
	ui_root._ctx["catalog"] = catalog

	ui_root._sync_viewport_sizes()
	ui_root.open_diy(true)
	_assert(ui_root.is_modal_open("diy_modal"), "IsleUiRoot.open_diy opens recipe book")
	# Regression: every workbench button must respond to real mouse input (KeycapState hover/press API).
	_push_ui_click(ui_root, (ui_root.diy_modal._tab_rects[2] as Rect2).get_center())
	_assert(String(ui_root.diy_modal._cat_filter) == "housewares", "Real mouse click on DIY category tab switches filter to housewares")
	_push_ui_click(ui_root, ui_root.diy_modal._studio_btn_rect.get_center())
	_assert(ui_root.is_modal_open("woodcraft_studio_modal") and not ui_root.is_modal_open("diy_modal"), "Real mouse click on [自由木雕] opens full-screen studio")
	_push_ui_click(ui_root, (ui_root.woodcraft_studio_modal._tool_btn_rects[1]["rect"] as Rect2).get_center())
	_assert(String(ui_root.woodcraft_studio_modal._tool_id) == "carve", "Real mouse click on studio tool button selects 削凿")
	_push_ui_click(ui_root, ui_root.woodcraft_studio_modal._back_recipes_rect.get_center())
	_assert(ui_root.is_modal_open("diy_modal") and not ui_root.is_modal_open("woodcraft_studio_modal"), "Real mouse click on [看配方] returns to recipe book")
	ui_root.diy_modal.open_woodcraft_studio_requested.emit(true, "workbench")
	_assert(ui_root.is_modal_open("woodcraft_studio_modal") and not ui_root.is_modal_open("diy_modal"), "Clicking [自由木雕] transitions smoothly into full-screen IsleWoodcraftStudioModal")
	ui_root.woodcraft_studio_modal.back_to_recipes_requested.emit()
	_assert(ui_root.is_modal_open("diy_modal") and not ui_root.is_modal_open("woodcraft_studio_modal"), "Clicking [看配方] returns smoothly to IsleDiyModal")
	ui_root.open_diy(true, "custom", "workbench")
	_assert(ui_root.is_modal_open("woodcraft_studio_modal"), "open_diy(true, 'custom') routes directly to full-screen woodcraft studio")

	ui_root.free()
