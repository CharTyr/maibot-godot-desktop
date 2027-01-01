extends SceneTree

const Art = preload("res://scripts/isle/world/isle_landscape.gd")
const History = preload("res://scripts/isle/activities/isle_outdoor_history.gd")
const Layout = preload("res://scripts/isle/activities/isle_outdoor_layout.gd")
const Wood = preload("res://scripts/isle/activities/isle_custom_woodcraft.gd")
const Board = preload("res://scripts/isle/ui/isle_outdoor_decor_ui.gd")
var db := IsleContentDB.new()
var tm := IsleTileMap.new()
var bag := IslePockets.new()
var home := IsleHome.new()
var trees := IsleTrees.new()
var wallet := IsleWallet.new()
var energy := IsleStamina.new()
var dig := IsleRocksAndDig.new()
var catalog := ValleyCatalog.new()
var passed := 0
var failed := 0

func _initialize() -> void:
	call_deferred("_run")

func check(ok: bool, label: String) -> void:
	if not ok:
		failed += 1
		push_error(label)
	else:
		passed += 1
		print("[PASS] ", label)

func _run() -> void:
	check(db.load_all(), "catalog")
	catalog.load_all()
	tm.ground_arr.fill(IsleTileMap.Ground.GRASS)
	tm.height_arr.fill(1)
	bag.setup(db, 20)
	trees.setup(db, tm, bag, wallet, energy, null)
	var diy := IsleDiy.new()
	diy.setup(db)
	diy.reset_fresh()
	var stop := IsleNookStop.new()
	wallet.add_miles(2000)
	var learned := stop.redeem_miles_offer("homestead_landscape_recipe_book", wallet, bag, diy, null, null, null, db)
	check(learned.ok and wallet.miles == 0 and diy.is_learned("diy_fence_gate_iron") and diy.is_learned("diy_bamboo_water_spout"), "recipe pack grants advanced designs")
	_tables()
	_fences()
	_landscape()
	_garden()
	print("OUTDOOR_C pass=", passed, " fail=", failed)
	quit(0 if failed == 0 else 1)

func _press_key(ui: Board, key: Key) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = key
		event.pressed = pressed
		Input.parse_input_event(event)
		Input.flush_buffered_events()
		if pressed:
			ui._process(0.05)

func _check_workbench_pan(ui: Board, rig: IsleCameraRig) -> void:
	var cell := ui._cand_cell
	var directions := {KEY_W: Vector3.FORWARD, KEY_A: Vector3.LEFT, KEY_S: Vector3.BACK, KEY_D: Vector3.RIGHT}
	for key in directions:
		var before := rig.desired_target_pos
		_press_key(ui, key)
		var delta := rig.desired_target_pos - before
		check(delta.dot(directions[key]) > 0.0 and ui._cand_cell == cell,
			"%s pans the camera without moving the item in %s mode" % [OS.get_keycode_string(key), ui._mode])

func _tables() -> void:
	var ui := Board.new()
	root.add_child(ui)
	var ctrl := IslePlayerController.new()
	ui.add_child(ctrl)
	ctrl.input_blocked = true
	ctrl.camera_rig = IsleCameraRig.new()
	ctrl.add_child(ctrl.camera_rig)
	ui.setup(null, catalog, db, tm, null, ctrl, null, null, bag)
	ui.home = home
	home.storage_items.append({"id": "furn_open_market_stall", "qty": 1, "meta": {}})
	home.storage_items.append({"id": "furn_dining_table", "qty": 1, "meta": {"locked": true}})
	bag.add_item("furn_desk_lamp", 2)
	ui.open_workbench()
	check(ui.is_open and Board.SHELF_TABS.size() == 5 and ui._shelf_entries.size() == 2, "workbench excludes locked stock")
	_check_workbench_pan(ui, ctrl.camera_rig)
	ui.commit_place_requested.connect(func(i: int, c: Vector2i, r: int) -> void:
		ui.notify_outdoor_op_result("place", trees.place_furniture_from_pocket(i, Vector2i.ZERO, Vector2i.ZERO, r, c, [], home, catalog))
	)
	var cell := Vector2i(25, 25)
	ui.begin_place_from_pocket(bag.slots.size(), "furn_open_market_stall")
	_check_workbench_pan(ui, ctrl.camera_rig)
	ui._cand_cell = cell
	ui._try_commit()
	var host := tm.get_placement_at(25, 25)
	check(not host.is_empty() and home.storage_items.size() == 1 and ui._undo_stack.size() == 1, "place market from storage via UI")
	if host.is_empty():
		return
	ui.begin_edit_existing(host.id)
	_check_workbench_pan(ui, ctrl.camera_rig)
	var camera_before := ctrl.camera_rig.desired_target_pos
	_press_key(ui, KEY_RIGHT)
	check(ui._cand_cell == cell + Vector2i.RIGHT and ctrl.camera_rig.desired_target_pos == camera_before,
		"right arrow nudges only the selected item")
	_press_key(ui, KEY_ESCAPE)
	for dx in 2:
		var res := trees.place_furniture_from_pocket(dx, Vector2i.ZERO, Vector2i.ZERO, 0, cell + Vector2i(dx, 0), [], home, catalog)
		check(res.ok and res.entry.meta.surface_slot == dx and not res.entry.blocking, "market slot %d" % dx)
	check(Layout.snap(tm, db, catalog, "furn_desk_lamp", cell).is_empty(), "third object rejected")
	var saved := IsleTileMap.new()
	saved.import_state(tm.export_state())
	check(saved.get_placement_at(25, 25).id == host.id and saved.get_ground_placement_at(25, 25).is_empty() and Layout.children(saved, host.id).size() == 2, "reload indices")
	var moved := trees.move_placed_furniture(host.id, Vector2i(28, 26), 90)
	check(moved.ok and Layout.children(tm, host.id).all(func(p): return p.cx == 28 and p.cz == 26 and p.rot == 90), "move and rotate assembly")
	var child: Dictionary = Layout.children(tm, host.id)[0].duplicate(true)
	child.meta.locked = true
	tm.update_placement(child.id, child)
	check(not trees.pickup_placed_furniture(host.id, tm, bag, db, home).ok and Layout.children(tm, host.id).size() == 2, "locked child prevents partial stow")
	child.meta.locked = false
	tm.update_placement(child.id, child)
	for i in bag.capacity:
		bag.add_item("furn_wooden_chair", 1)
	var before := History.capture(tm, bag, home)
	check(trees.pickup_placed_furniture(host.id, tm, bag, db, home).ok and home.storage_items.size() == 4, "full pockets route group to home")
	var rec := History.delta(before, History.capture(tm, bag, home))
	check(History.replay(rec, false, tm, bag, home, [], null).ok and Layout.children(tm, host.id).size() == 2 and home.storage_items.size() == 1, "undo group")
	check(History.replay(rec, true, tm, bag, home, [], null).ok and not tm.placements.has(host.id) and home.storage_items.size() == 4, "redo group")
	ui.close_mode()
	ui.queue_free()
	bag.setup(db, 20)
	bag.add_item("furn_dining_table", 1)
	bag.add_item("furn_tea_set", 1)
	var table := trees.place_furniture_from_pocket(0, Vector2i.ZERO, Vector2i.ZERO, 0, cell)
	var tea := trees.place_furniture_from_pocket(1, Vector2i.ZERO, Vector2i.ZERO, 0, cell, [], home, catalog)
	check(table.ok and tea.ok and tea.entry.meta.host_pid == table.entry.id and tea.entry.meta.local_offset[1] > 0.5, "oak table surface")

func _fences() -> void:
	var nav := IsleTileNav.new()
	var c := Vector2i(36, 37)
	for iid in ["fence_simple_wood", "fence_stone", "fence_hedge_bush", "fence_bamboo_lattice", "fence_harbor_white", "fence_wrought_iron", "fence_moss_stone"]:
		for i in 4:
			var n: Vector2i = c + Art.DIRS[i]
			tm.add_placement({"id": str(i), "cx": n.x, "cz": n.y, "kind": "fence", "item_id": iid})
		check(db.has_item(iid) and Art.connections(tm, c, iid) == 15, iid)
		for i in 4:
			tm.remove_placement(str(i))
		check(Art.connections(tm, c, iid) == 0, "disconnected " + iid)
	for iid in ["fence_gate_wood", "fence_gate_iron"]:
		bag.setup(db, 20)
		bag.add_item(iid, 1)
		var gate := trees.place_furniture_from_pocket(0, Vector2i.ZERO, Vector2i.ZERO, 0, c)
		nav.setup(tm)
		check(gate.ok and nav.is_walkable(c.x, c.y), "automatic " + iid)
		gate.entry.blocking = true
		tm.update_placement(gate.entry.id, gate.entry)
		nav.rebuild_all()
		check(not nav.is_walkable(c.x, c.y), "bolted " + iid)
		tm.remove_placement(gate.entry.id)

func _landscape() -> void:
	for iid in ["furn_vine_wood_arch", "furn_stone_garden_arch", "furn_south_wood_gazebo", "furn_wisteria_pergola", "furn_plaza_stone_fountain", "furn_moss_stone_well", "furn_bamboo_water_spout", "furn_open_market_stall", "furn_wood_signpost", "furn_cafe_chalkboard_stand"]:
		var model := Art.new()
		model.build(iid, true)
		var shapes := model.find_children("*", "CollisionShape3D", true, false)
		check(not shapes.is_empty() and db.has_item(iid), iid)
		if iid.ends_with("_arch"):
			check(shapes.size() == 3 and shapes[0].position.x < 0 and shapes[1].position.x > 0 and shapes[2].position.y > 2.15 and shapes[0].shape.size.z <= 1.5, "clearance " + iid)
		if iid == "furn_wood_signpost":
			var designs := IsleDesigns.new()
			designs.ensure_presets()
			Art.sign_face(model, iid, {"design_id": designs.slots[0].id}, designs, db.get_item(iid))
			check(model.has_node("SignCanvas"), "pixel sign")
		model.free()
	var grid := Wood.make_empty_grid(16)
	for x in 16:
		for y in 16:
			for z in range(2, 6):
				if x < 2 or x >= 14 or y >= 14:
					grid[Wood.vox_idx_dim(x, y, z, 16)] = Wood.pack_voxel(Wood.MAT_OAK)
	var result := Wood.compile_voxel_studio(catalog, grid, 16, "ground", "木门洞", "麦麦", "", db)
	check(result.ok and "arch" in result.tags and result.fp == [4, 2] and result.triangle_count <= 1500, "wood arch " + str(result.get("reason", "")))
	var registry := IsleUgcRegistry.new()
	var saved := registry.save_woodcraft_sketch({"name": "拱门", "dim": 16, "rle": Wood.encode_grid_rle(grid)})
	registry.from_dict(registry.to_dict())
	check(saved.ok and registry.sketches[0].dim == 16 and Wood.decode_grid_rle(registry.sketches[0].rle, registry.sketches[0].dim) == grid, "arch canvas survives save and reload")
	grid[Wood.vox_idx_dim(8, 0, 3, 16)] = Wood.pack_voxel(Wood.MAT_FUNC_SIGN)
	var blocked := Wood.compile_voxel_studio(catalog, grid, 16, "ground", "木牌", "麦麦", "", db)
	check(blocked.ok and "arch" not in blocked.tags and "sign" in blocked.tags, "blocked sculpture stays solid")

func _garden() -> void:
	bag.setup(db, 20)
	bag.add_item("fruit_apple", 1)
	check(dig.plant_from_pocket(0, Vector2i(20, 20), tm, bag, db).ok, "apple planting")
	var tree := tm.get_placement_at(20, 20).duplicate(true)
	check(tm.placements[tree.id].growth_stage == 1, "sapling starts at stage 1")
	var x := 30
	for iid in ["shrub_camellia", "shrub_azalea", "shrub_hydrangea", "shrub_osmanthus"]:
		bag.add_item(iid, 1)
		check(dig.plant_from_pocket(0, Vector2i(x, 20), tm, bag, db).ok, iid)
		x += 1
	for day in range(2, 5):
		dig.on_day_rollover(tm, 91, day)
		check(tm.placements[tree.id].growth_stage == day and tm.placements[tree.id].fruit_count == (3 if day == 4 else 0), "growth day %d" % day)
	for i in 4:
		check(tm.get_placement_at(30 + i, 20).growth_stage == 4, "mature shrub")
	tm.set_path(20, 22, IsleTileMap.PathKind.DARK_DIRT)
	bag.add_item("start_tomato", 1)
	check(dig.plant_from_pocket(0, Vector2i(20, 22), tm, bag, db, null, Vector2i.ZERO, null, IsleFarming.new()).ok, "dark soil accepts tomatoes")
	var flowers := IsleFlowerGenetics.new()
	flowers.plant_flower_from_item("seed_rose_red", Vector2i(21, 22), tm, db, 1)
	var rose := tm.get_ground_placement_at(21, 22).duplicate(true)
	rose.meta.locked = true
	tm.update_placement(rose.id, rose)
	for day in range(2, 33):
		flowers.on_day_rollover(tm, db, 91, day, true, true, true, true, "spring")
	check(flowers.count_flowers(tm) == 1, "locked flowers cannot clone")
	var garden := IsleTileMap.new()
	for gx in range(8, 11):
		for gz in range(8, 11):
			garden.set_ground(gx, gz, IsleTileMap.Ground.GRASS)
			garden.set_height(gx, gz, 1)
	var spawn := dig.on_day_rollover(garden, 42, 42)
	var rock := garden.get_placement_at(9, 9)
	check(spawn.rocks_respawned == 1 and rock.kind == "rock", "sole valid rock site outside random region")
	bag.setup(db, 20)
	bag.add_item("tool_shovel", 1)
	bag.equip_slot(0)
	trees.setup(db, garden, bag, wallet, energy, null)
	for i in 9:
		dig.hit_rock(rock.id, garden, bag, energy, trees, wallet, db, null, 1000 + i * 400, 42)
	check(garden.placements.has(rock.id) and dig.remaining_rock_hits(rock.id) == 0, "exhausted rock preserved at zero stamina")
