extends SceneTree

const Gen = preload("res://scripts/isle/world/isle_island_gen.gd")
const Budget = preload("res://scripts/isle/world/isle_generation_budget.gd")
const Map = preload("res://scripts/isle/world/isle_tile_map.gd")
const Nav = preload("res://scripts/isle/world/isle_tile_nav.gd")
const TF = preload("res://scripts/isle/activities/isle_terraforming.gd")
const Kernel = preload("res://scripts/isle/core/isle_kernel.gd")
const Ledger = preload("res://scripts/isle/activities/isle_build_materials.gd")
const Dig = preload("res://scripts/isle/activities/isle_rocks_and_dig.gd")
const G = Map.Ground
var failures := 0


func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)


func _init() -> void:
	_run.call_deferred()


func _check_generation_slices() -> void:
	for lake: bool in [false, true]:
		for i in 6:
			var expected := Map.new()
			var candidate := Map.new()
			var budget := Budget.new()
			Gen.generate_island(expected, 20261217, i, "south", "Test", lake)
			Gen.generate_into(candidate, 20261217, i, "south", "Test", lake, {}, budget)
			check(budget.resumed.has_connections() and candidate.placements.is_empty(), "first terrain checkpoint")
			var steps := 0
			while budget.resumed.has_connections() and steps < 4096:
				budget.advance(0)
				steps += 1
			check(steps > Map.HEIGHT and not budget.resumed.has_connections(), "bounded generation " + str(steps))
			check(candidate.export_state() == expected.export_state(), "full state after row-by-row generation " + str(expected.landmarks.gen_params))
			var abandoned := Budget.new()
			Gen.generate_into(candidate, 973, i, "north", "Test", lake, {}, abandoned)
			for tick in 32:
				abandoned.advance(0)
			abandoned.cancel()
			check(candidate._bulk_edit_depth == 0 and not abandoned.resumed.has_connections() and candidate.placements.is_empty(), "cancelled generation released")


func _run() -> void:
	_check_generation_slices()
	for lake in [false, true]:
		for scale_name in ["mini", "small", "medium", "large"]:
			for sample in range(54 if "--matrix" in OS.get_cmdline_user_args() else 6):
				var layout := sample % 6
				var tm := Map.new()
				var params := {"land_scale": scale_name, "relief": ["flat", "balanced", "alpine"][(layout + sample / 6) % 3], "water_density": ["abundant", "balanced", "sparse"][(layout + sample / 18) % 3]}
				Gen.generate_island(tm, 973, layout, "north", "Test", lake, params)
				var nav := Nav.new()
				nav.setup(tm)
				var start := tm.get_airport_tile()
				var po := tm.get_plaza_origin()
				var label := str(tm.landmarks.gen_params)
				check(tm.validate_state().is_empty() and tm.layout_id == layout, "map validation " + label)
				check(nav.are_cells_connected(start, po + Vector2i(2, 4)), "arrival " + label)
				var area := 0
				for z in range(6, 90):
					for x in range(6, 106):
						if not tm.is_water_cell(x, z):
							area += 1
				var limits: Array = {"mini": [0.24, 0.30], "small": [0.38, 0.45], "medium": [0.56, 0.64], "large": [0.72, 0.78]}[scale_name]
				if not (scale_name == "medium" and layout < 4 and params.relief == "balanced" and params.water_density == "balanced"):
					check(area >= limits[0] * 8400 and area <= limits[1] * 8400, "area " + label)
				if lake:
					check(not tm.bridges.is_empty() and not tm.ramps.is_empty(), "lake infrastructure " + label)
				var rocks := 0
				var native := 0
				var starts := {"tree_branch": 0, "stone": 0, "weed": 0}
				for x in [50, 58]:
					for dx in range(3):
						for dz in range(3):
							var c := Vector2i(x + dx, po.y + 7 + dz)
							check(tm.get_ground(c.x, c.y) == G.GRASS and tm.get_height(c.x, c.y) == 1 and tm.get_any_placement_at(c.x, c.y).is_empty() and nav.are_cells_connected(start, c), "lawn %s %s" % [c, label])
				var counts := {}
				for entry: Dictionary in tm.placements.values():
					var k := String(entry.kind)
					counts[k] = counts.get(k, 0) + 1
					for item: String in starts:
						if String(entry.id).begins_with("starter_" + item + "_"):
							starts[item] += 1
					if k in ["rock", "fruit_tree"]:
						var c := Vector2i(entry.cx, entry.cz)
						for d: Vector2i in TF.DIRS_4:
							if nav.are_cells_connected(start, c + d):
								if k == "rock":
									rocks += 1
								elif entry.def_id == "tree_" + tm.native_fruit:
									native += 1
								break
				check(rocks >= 2 and native >= 5, "mainland resources " + label)
				check(starts.tree_branch == 6 and starts.stone == 5 and starts.weed == 4, "starter scatter %s %s" % [starts, label])
				if layout == 4 or scale_name in ["mini", "small"]:
					for c: Vector2i in [Vector2i(33, 52), Vector2i(77, 52), Vector2i(54, 36)]:
						check(nav.are_cells_connected(start, c, true, true), "pole access %s %s" % [c, label])
				check(counts.get("rock", 0) == 6 and counts.get("fruit_tree", 0) >= 14 and counts.get("cedar_tree", 0) + counts.get("hardwood_tree", 0) >= 24, "resources " + label)
	_check_vault()
	_check_construction()
	print("ISLE_ARCHIPELAGO_RECLAMATION failures: ", failures)
	quit(1 if failures else 0)


func _check_vault() -> void:
	var tm := Map.new()
	tm.clear()
	var a := Vector2i(24, 52)
	for width in range(1, 6):
		tm.ground_arr.fill(G.SEA)
		tm.height_arr.fill(0)
		var b := a + Vector2i(width + 1, 0)
		for c: Vector2i in [a, b]:
			tm.set_ground(c.x, c.y, G.GRASS)
			tm.set_height(c.x, c.y, 1)
		var nav := Nav.new()
		nav.setup(tm)
		check(not nav.are_cells_connected(a, b), "no walking on SEA")
		check(nav.are_cells_connected(a, b, true) == (width <= 4), "pole component %d" % width)
		check(nav.find_path_cells(a, b, true).ok == (width <= 4), "pole A* %d" % width)
		check(nav.find_path_to_any_cell(a, [b], true).ok == (width <= 4), "pole multi-goal %d" % width)
		var click := Dig.find_vault_for_water_click(a + Vector2i.RIGHT, tm.cell_center_world(a.x, a.y), tm)
		check(click.get("target_cell", a) == (b if width <= 4 else a), "manual sea crossing %d" % width)
	tm.landmarks.airport_tile = [26, 52]
	check(not tm.is_vault_water(26, 52), "no vault in navigation channel")


func _check_construction() -> void:
	var k := Kernel.new()
	root.add_child(k)
	var boot := k.boot(null, PackedStringArray(["--isle-slot=slot_1", "--isle-seed=973", "--isle-skip-onboarding", "--no-resident-gateway"]), "user://archipelago_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	check(boot.ok, "boot")
	var tm := k.tile_map
	var tf := k.terraforming
	k.island_eval.island_designer_unlocked = true
	k.onboarding.unlock_app("designer")
	for permit in TF.VALID_PERMIT_IDS:
		tf.unlock_permit(permit)
	check(k.toggle_terraforming_helmet_op(1).ok, "open brush")
	var bag := k.pockets
	var ledger := Ledger.new(bag, k.home)
	bag.slots.fill({})
	bag.equipped_slot = -1
	k.home.storage_items.clear()
	bag.add_item("stone", 1)
	k.home.storage_items.append({"id": "clay", "qty": 4, "variant": "", "meta": {"locked": true}, "durability": 0})
	check(not ledger.consume_build_materials({"stone": 1, "clay": 1}).ok and bag.count_item("stone") == 1, "locked stock, atomic refusal")
	k.home.storage_items.append({"id": "clay", "qty": 12, "variant": "", "meta": {}, "durability": 0})
	var c := Vector2i(9, 9)
	for z in range(6, 22):
		for x in range(6, 22):
			tm.set_ground(x, z, G.SEA)
			tm.set_height(x, z, 0)
	k.tile_nav.rebuild_all()
	k.sea_field.rebuild(tm, k.tile_nav)
	k.terrain_chunks.sync_grid_data_texture()
	var idx := Map.idx(c.x, c.y)
	check(k.terrain_chunks._water_depth_bytes[idx] > 0 and k.sea_field.is_swimmable(c.x, c.y), "swim/depth fixture")
	var chunks := k.terrain_chunks
	var depths := chunks.water_depth_rebuilds
	var uploads := chunks.grid_texture_uploads
	var shallow := Vector2i(7, 7)
	tm.set_ground(7, 7, G.POND)
	tm.set_height(7, 7, 1)
	chunks.patch_grid_data_cells([shallow, shallow, Vector2i(8, 7)])
	check(chunks.last_grid_patch_pixels == 30 and chunks.water_depth_rebuilds == depths + 1, "overlapping halos merge and height zero to one refreshes depth")
	check(chunks.grid_texture_uploads == uploads, "raw water height change preserves identical shader bytes")
	tm.set_ground(7, 7, G.SEA)
	tm.set_height(7, 7, 0)
	chunks.sync_grid_data_texture()
	check(chunks.water_depth_rebuilds == depths + 2, "sea restoration refreshes depth")
	tf.set_active_mode("water")
	tm.landmarks.region = "lake"
	tf.water_op = "reclaim_grass"
	check(k.terraform_apply_op(c).ok and k.terrain_chunks._water_depth_bytes[idx] == 0 and tm.get_height(c.x, c.y) == 1, "lake reclamation depth")
	k._build_command("undo")
	check(k.terrain_chunks._water_depth_bytes[idx] > 0 and tm.get_ground(c.x, c.y) == G.SEA, "lake depth undo")
	tm.landmarks.region = "island"
	tf.water_op = "reclaim_shore"
	var shore := k.terraform_apply_op(c)
	check(shore.ok and k.terrain_chunks._water_depth_bytes[idx] == 0 and k.sea_field.is_entry_cell(c) and not k.sea_field.is_swimmable(c.x, c.y), "instant beach depth and entry " + str(shore))
	check(k.tile_nav.is_walkable(c.x, c.y), "patched nav")
	k._build_command("undo")
	check(k.sea_field.is_swimmable(c.x, c.y) and not k.sea_field.is_entry_cell(c) and bag.count_item("stone") == 1, "undo shore")
	tf.water_op = "reclaim_grass"
	check(k.terraform_apply_op(c).ok and ledger.available("clay") == 11 and bag.count_item("stone") == 0, "joint debit")
	k._build_command("undo")
	check(ledger.available("clay") == 12 and bag.count_item("clay") == 0 and bag.count_item("stone") == 1, "source-aware refund")
	k._build_command("redo")
	check(ledger.available("clay") == 11 and ledger.available("stone") == 0, "replay recharges")
	tf.water_op = "carve_sea"
	check(k.terraform_apply_op(c).ok and ledger.available("clay") == 11 and ledger.available("stone") == 0, "dredging gives no free resources")
	tm.set_ground(c.x, c.y, G.GRASS)
	tm.set_height(c.x, c.y, 1)
	tf.water_op = "carve_freshwater"
	check(k.terraform_apply_op(c).ok and [c.x, c.y] in tm.landmarks.river_mouths, "dynamic mouth appears")
	k._build_command("undo")
	check([c.x, c.y] not in tm.landmarks.river_mouths, "dynamic mouth removed")
	for z in range(8, 16):
		for x in range(8, 17):
			tm.set_ground(x, z, G.GRASS)
			tm.set_height(x, z, 1)
	bag.add_item("stone", 10)
	tm.set_height(11, 10, 2)
	tf.set_active_mode("cliff")
	var journal := k.terraform_strokes
	journal.begin(Vector2i(9, 10), 1)
	for point in journal.line_to(Vector2i(13, 10)):
		k.terraform_apply_op(point, true)
	check(journal.line_to(Vector2i(9, 10)).is_empty(), "backtracking does not raise twice")
	journal.finish()
	check(journal.undo.back().size() == 4 and tm.get_height(11, 10) == 2 and ledger.available("stone") == 6, "Bresenham and layer lock")
	k._build_command("undo")
	check(ledger.available("stone") == 10 and ledger.available("clay") == 11 and tm.get_height(13, 10) == 1, "grouped undo")
	k._build_command("redo")
	check(ledger.available("stone") == 6 and ledger.available("clay") == 7, "grouped redo")
	var hud := k.ui_root.hud
	check(hud.last_minimap_pixels == 4, "grouped redo shades only the four successful cells")
	var pixels := hud._minimap_img.get_data()
	hud.rebuild_minimap_texture(true)
	check(hud._minimap_img.get_data() == pixels, "grouped edit minimap matches full redraw")
	tf.set_active_mode("path")
	tf.set_selected_path(Map.PathKind.STONE)
	var nav := k.tile_nav
	for mode in 4:
		nav.are_cells_connected(c, c + Vector2i.RIGHT, bool(mode & 1), bool(mode & 2))
	var initial_cost := nav.get_cell_semantic_cost(c.x, c.y)
	depths = chunks.water_depth_rebuilds
	check(k.terraform_apply_op(c).ok and nav._cost_buf[idx] == Nav.COST_PAVED_ROAD, "road cost updated on commit")
	check(chunks.water_depth_rebuilds == depths, "road does not recompute water depth")
	check(not nav._comp_valid.has(false), "road construction keeps all four connectivity tables")
	check(hud.last_minimap_pixels == 1, "road shades one minimap pixel")
	pixels = hud._minimap_img.get_data()
	hud.rebuild_minimap_texture(true)
	check(hud._minimap_img.get_data() == pixels, "road minimap matches full redraw")
	tf.set_selected_path(0)
	check(k.terraform_apply_op(c).ok and nav._cost_buf[idx] == initial_cost, "clearing path restores cost")
	check(not nav._comp_valid.has(false), "clearing path keeps all four connectivity tables")
	check(ledger.available("stone") == 6, "road recycling")
	tm.set_path(13, 13, Map.PathKind.BRICK)
	var before := tm.get_terrain_revisions()
	tm.set_path(14, 13, Map.PathKind.BRICK)
	hud.rebuild_minimap_texture(false, [Vector2i(14, 13)], before)
	check(hud.last_minimap_pixels == Map.CELL_COUNT, "unseen edits force a full minimap refresh")
	pixels = hud._minimap_img.get_data()
	hud.rebuild_minimap_texture(true)
	check(hud._minimap_img.get_data() == pixels, "minimap retains both edits after skipped revision")
	ledger.consume_build_materials({"stone": 6})
	var gift := {"harbor_gift":true,"sell_price_override":0}
	bag.add_item("stone", 2, -1, "", gift)
	k.home.storage_items.append({"id":"stone","qty":2,"variant":"","durability":0,"meta":{"sell_price_override":0}})
	bag.from_dict(bag.to_dict().duplicate(true))
	k.home.from_dict(k.home.to_dict().duplicate(true), k.db)
	check(ledger.available("stone") == 0, "reloaded gifted pocket and zero-price storage cannot fund roads")
	k._build_command("undo")
	check(tm.get_path(c.x, c.y) == 0 and ledger.available("stone") == 0, "spent refund cannot restore road")
	tf.set_selected_path(Map.PathKind.STONE)
	check(not k.terraform_apply_op(c).ok, "gift-only road refused")
	bag.add_item("stone",1)
	check(k.terraform_apply_op(c).ok and ledger.available("stone") == 0, "only ordinary stone debited")
	tf.set_selected_path(Map.PathKind.BRICK)
	check(k.terraform_apply_op(c).ok and ledger.available("stone") == 1, "cover refunds only original ordinary material")
	k._build_command("undo")
	check(ledger.available("stone") == 0, "undo cover uses ordinary stone")
	k._build_command("redo")
	tf.set_selected_path(0)
	check(k.terraform_apply_op(c).ok and ledger.available("stone") == 1 and bag.count_item("stone") == 3, "erase and redo preserve gifted stock")
	for i in range(65):
		tf.set_selected_path(1 + i % 2)
		check(k.terraform_apply_op(c).ok, "history edit %d" % i)
	check(journal.undo.size() == 64, "64-stroke limit")
	nav.are_cells_connected(c, c + Vector2i.RIGHT)
	tf.set_active_mode("water")
	tf.water_op = "carve_freshwater"
	check(k.terraform_apply_op(c).ok and nav._walkable_bits[idx] == 0 and not nav._comp_valid[0], "water invalidates reachability immediately")
	k.toggle_terraforming_helmet_op(0)
	check(k.terraform_strokes.undo.is_empty() and k.terraform_strokes.redo.is_empty(), "closing clears history")
	k.shutdown_kernel()
	k.free()
