extends SceneTree

const Gen = preload("res://scripts/isle/world/isle_island_gen.gd")
const Budget = preload("res://scripts/isle/world/isle_generation_budget.gd")
const Map = preload("res://scripts/isle/world/isle_tile_map.gd")
const Nav = preload("res://scripts/isle/world/isle_tile_nav.gd")
const TF = preload("res://scripts/isle/activities/isle_terraforming.gd")
const Kernel = preload("res://scripts/isle/core/isle_kernel.gd")
const Ledger = preload("res://scripts/isle/activities/isle_build_materials.gd")
const Dig = preload("res://scripts/isle/activities/isle_rocks_and_dig.gd")
const Onboarding = preload("res://scripts/isle/facilities/isle_onboarding.gd")
const Villagers = preload("res://scripts/isle/social/isle_villagers.gd")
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
	for sample in [[20261228, 0, "flat", "sparse"], [20261228, 4, "flat", "sparse"], [20261228, 3, "alpine", "abundant"]]:
		var island := Map.new()
		Gen.generate_island(island, sample[0], sample[1], "north", "Test", false, {"land_scale": "mini", "relief": sample[2], "water_density": sample[3]})
		var island_nav := Nav.new()
		island_nav.setup(island)
		_check_island_access(island, island_nav, str(sample))
	# These seeds used to seal narrow hillside approaches with trees or ramps.
	for sample in [[4, 3, "small", "sparse"], [18, 1, "medium", "abundant"]]:
		var lake_map := Map.new()
		Gen.generate_island(lake_map, sample[0], sample[1], "north", "Test", true, {"land_scale": sample[2], "relief": "alpine", "water_density": sample[3]})
		var lake_nav := Nav.new()
		lake_nav.setup(lake_map)
		_check_lake_access(lake_map, lake_nav, str(sample))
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
				var custom: bool = lake or not (scale_name == "medium" and layout < 4 and params.relief == "balanced" and params.water_density == "balanced")
				if custom:
					check(area >= limits[0] * 8400 and area <= limits[1] * 8400, "area " + label)
				if lake:
					check(not tm.bridges.is_empty() and not tm.ramps.is_empty(), "lake infrastructure " + label)
					_check_lake_access(tm, nav, label)
					_check_lake_ring_mountains(tm, label)
					if layout == 3:
						_check_lake_peninsula(tm, nav, label)
					else:
						_check_lake_waterfront(tm, nav, label)
				var rocks := 0
				var native := 0
				var starts := {"tree_branch": 0, "stone": 0, "weed": 0}
				if not lake:
					_check_island_access(tm, nav, label)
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
						check(nav.are_cells_connected(start, c, true, not lake), "pole access %s %s" % [c, label])
				check(counts.get("rock", 0) == 6 and counts.get("fruit_tree", 0) >= 14 and counts.get("cedar_tree", 0) + counts.get("hardwood_tree", 0) >= 24, "resources " + label)
	_check_lake_mini_distinctness()
	_check_vault()
	await _check_construction()
	print("ISLE_ARCHIPELAGO_RECLAMATION failures: ", failures)
	quit(1 if failures else 0)


func _check_lake_mini_distinctness() -> void:
	for cfg: Array in [["mini", 800, 0.72], ["small", 1000, 0.78]]:
		var scale_name: String = cfg[0]
		var min_hamming: int = cfg[1]
		var max_iou: float = cfg[2]
		var masks: Array[PackedByteArray] = []
		for layout in 6:
			var tm := Map.new()
			Gen.generate_island(tm, 20261217, layout, "north", "Test", true, {"land_scale": scale_name, "relief": "balanced", "water_density": "balanced"})
			var m := PackedByteArray()
			m.resize(8400)
			var idx := 0
			for z in range(6, 90):
				for x in range(6, 106):
					m[idx] = 0 if tm.is_water_cell(x, z) else 1
					idx += 1
			masks.append(m)
		for i in range(6):
			for j in range(i + 1, 6):
				var diff := 0
				var inter := 0
				var uni := 0
				var mi := masks[i]
				var mj := masks[j]
				for k in 8400:
					var a := mi[k]
					var b := mj[k]
					if a != b:
						diff += 1
					if a == 1 and b == 1:
						inter += 1
					if a == 1 or b == 1:
						uni += 1
				var iou := float(inter) / float(maxi(1, uni))
				check(diff >= min_hamming and iou <= max_iou, "lake %s layout %d vs %d distinct (hamming=%d iou=%.3f)" % [scale_name, i, j, diff, iou])


func _check_island_access(tm: Map, nav: Nav, label: String) -> void:
	var dock := tm.get_airport_tile()
	var secret: Array = tm.landmarks.secret_beach_tile
	check(tm.get_ground(secret[0], secret[1]) == G.BEACH, "secret beach follows the inlet " + label)
	var palms := [false, false]
	for p: Dictionary in tm.placements.values():
		if p.kind == "palm_tree" and absi(p.cx - dock.x) <= 6 and absi(p.cz - dock.y) <= 6:
			palms[int(p.cx > dock.x)] = true
			check(tm.get_ground(p.cx, p.cz) == G.BEACH and not tm.is_gatehouse_cell(p.cx, p.cz), "palm on dry sand " + label)
	check(palms[0] and palms[1], "palms frame the island arrival " + label)
	var bent := false
	var last_dirt_z := -1
	for z in range(tm.get_plaza_origin().y + 11, dock.y):
		for x in range(dock.x - 4, dock.x + 5):
			if tm.get_path(x, z) == Map.PathKind.DIRT:
				last_dirt_z = maxi(last_dirt_z, z)
				bent = bent or x < dock.x - 1 or x > dock.x
				check(tm.get_ground(x, z) == G.GRASS and nav.are_cells_connected(dock, Vector2i(x, z)), "open beach path " + label)
	check(bent, "arrival path curves around the inlet " + label)
	check(last_dirt_z >= tm.get_plaza_origin().y + 12, "arrival path reaches beach transition " + label)
	if last_dirt_z >= 0:
		var south_cols: Array[int] = []
		for x in range(dock.x - 4, dock.x + 5):
			if tm.get_path(x, last_dirt_z) == Map.PathKind.DIRT:
				south_cols.append(x)
		check(south_cols == [dock.x - 1, dock.x], "arrival dirt south end aligns with dock axis %s got=%s" % [label, str(south_cols)])
		check(tm.get_ground(dock.x - 1, last_dirt_z + 1) == G.BEACH and tm.get_ground(dock.x, last_dirt_z + 1) == G.BEACH, "arrival dirt meets beach cleanly on both columns " + label)
	var pier: Array = tm.landmarks.pier_tile
	check(nav.are_cells_connected(dock, Vector2i(pier[0], pier[1]), true, true), "reach fishing pier " + label)
	for x in [50, 58]:
		var z := tm.get_plaza_origin().y + 7
		check(Onboarding.can_pitch_tent_at(tm, x, z) and Villagers.can_place_partner_cabin_at(tm, x, z).ok, "open island doorstep " + label)
	for p: Dictionary in tm.placements.values():
		if p.id.begins_with("starter_"):
			check(nav.are_cells_connected(dock, Vector2i(p.cx, p.cz)), "walk to %s %s" % [p.id, label])


func _check_lake_access(tm: Map, nav: Nav, label: String) -> void:
	var dock := tm.get_airport_tile()
	for r: Dictionary in tm.ramps.values():
		var c := Vector2i(r.cx, r.cz)
		check(nav.are_cells_connected(dock, c), "walk to natural ramp %s %s" % [c, label])
	for b: Dictionary in tm.bridges.values():
		check(nav.are_cells_connected(dock, Vector2i(b.cx, b.cz)), "walk to starter bridge " + label)
	var forage := {}
	for e: Dictionary in tm.placements.values():
		if e.kind != "lake_forage":
			continue
		var c := Vector2i(e.cx, e.cz)
		var shore: bool = e.item_id in ["forage_river_pebble", "forage_driftwood"]
		check(tm.get_ground(c.x, c.y) == (G.ROCK_SHORE if shore else G.GRASS) and tm.get_path(c.x, c.y) == Map.PathKind.NONE, "forage habitat %s %s" % [c, label])
		check(nav.are_cells_connected(dock, c), "walk to %s %s %s" % [e.item_id, c, label])
		forage[e.item_id] = true
	check(forage.size() == 8 and forage.has("forage_river_pebble") and forage.has("forage_driftwood"), "eight starter forage types " + label)


func _check_lake_waterfront(tm: Map, nav: Nav, label: String) -> void:
	var p: Dictionary = tm.landmarks.gen_params
	var dock := tm.get_airport_tile()
	var po := tm.get_plaza_origin()
	var split: bool = tm.layout_id == 4 or p.land_scale in ["mini", "small"]
	# Read the edge from the finished map, including the dock cutouts. Do not
	# replay the seed or assume the bay center when checking the two lots.
	var left := Map.WIDTH
	var right := -1
	var banks := {}
	for x in range(6, 106):
		var z := 89
		while z > 0 and tm.get_ground(x, z) in [G.SEA, G.AIRPORT_DOCK]:
			z -= 1
		banks[x] = z
		if tm.get_path(x, z - 2) == Map.PathKind.DIRT:
			left = mini(x, left)
			right = maxi(x, right)
	check(absi(po.x + 2 - dock.x) >= 10 and tm.is_gatehouse_cell(dock.x, dock.y - 2), "offset ferry and approach " + label)
	for x in range(dock.x - 3, dock.x + 4):
		for z in range(dock.y, Map.HEIGHT):
			check(tm.get_ground(x, z) == (G.AIRPORT_DOCK if absi(x - dock.x) <= 1 and z < dock.y + 4 else G.SEA), "ferry lane " + label)
	check(right - left >= (24 if split else 36), "long waterfront walk " + label)
	if right < left:
		return
	for x in range(left, right + 1):
		for row in [banks[x] - 2, banks[x] - 3]:
			check(tm.get_path(x, row) == Map.PathKind.DIRT and nav.are_cells_connected(dock, Vector2i(x, row)), "waterfront walk %d,%d " % [x, row] + label)
	if tm.layout_id == 0 and not split:
		check(mini(banks[16], banks[96]) >= banks[56] + 15, "crescent bay " + label)
	var width := 5 if split else 8
	var depth := 6 if split else 8
	var back := po.y
	for x: int in [left if dock.x > po.x else po.x - width - 2, po.x + 9 if dock.x > po.x else right - width + 1]:
		var bank := 90
		for dx in width:
			bank = mini(bank, banks[x + dx])
		var z := bank - depth - 3
		back = mini(back, z)
		check(tm.can_place_footprint(x, z, width, depth) and tm.get_height(x, z) == 1 and nav.are_cells_connected(dock, Vector2i(x, z)), "clear waterfront yard %d,%d " % [x, z] + label)
		for origin: int in [x, x + width - 3]:
			check(Onboarding.can_pitch_tent_at(tm, origin, z + 2) and Villagers.can_place_partner_cabin_at(tm, origin, z + 2).ok, "tent and cabin sites " + label)
	var jt: Array = tm.landmarks.get("lake_jetty_tile", [-1, -1])
	check(nav.are_cells_connected(dock, Vector2i(jt[0], jt[1])), "walk to fishing jetty " + label)
	var meadow := Rect2i((left + right) / 2 - 8, back - 13, 16, 12)
	if split:
		meadow = Rect2i(49, 45, 12, 5)
		check(nav.are_cells_connected(dock, Vector2i(54, 36)), "north island on foot " + label)
	var m := meadow.position
	check(tm.can_place_footprint(m.x, m.y, meadow.size.x, meadow.size.y) and tm.get_height(m.x, m.y) == 1 and nav.are_cells_connected(dock, m), "open valley meadow " + label)
	if split:
		return
	check(not tm.landmarks.river_mouths.is_empty(), "creek reaches lake " + label)
	if tm.layout_id == 0 and p.water_density != "sparse":
		check(tm.landmarks.river_mouths.size() >= 2, "two pine lake coves " + label)
	if p.relief != "flat":
		var pines := 0
		for entry: Dictionary in tm.placements.values():
			if entry.kind == "cedar_tree" and entry.cz > po.y and tm.get_height(entry.cx, entry.cz) >= 2:
				pines += 1
		check(pines >= 5, "wooded lakeside spur " + label)


func _check_lake_peninsula(tm: Map, nav: Nav, label: String) -> void:
	var p: Dictionary = tm.landmarks.gen_params
	var dock := tm.get_airport_tile()
	var po := tm.get_plaza_origin()
	var split: bool = p.land_scale in ["mini", "small"]
	check(dock == Vector2i(55, 86) and tm.is_gatehouse_cell(dock.x, dock.y - 2), "peninsula south dock " + label)
	for x in range(dock.x - 3, dock.x + 4):
		for z in range(dock.y, Map.HEIGHT):
			check(tm.get_ground(x, z) == (G.AIRPORT_DOCK if absi(x - dock.x) <= 1 and z < dock.y + 4 else G.SEA), "peninsula ferry lane " + label)
	for x: int in [50, 58]:
		var z := po.y + 7
		check(tm.can_place_footprint(x, z, 3, 3) and tm.get_height(x, z) == 1 and nav.are_cells_connected(dock, Vector2i(x, z)), "peninsula lawn %d,%d " % [x, z] + label)
		check(Onboarding.can_pitch_tent_at(tm, x, z) and Villagers.can_place_partner_cabin_at(tm, x, z).ok, "peninsula tent and cabin %d,%d " % [x, z] + label)
	var jt: Array = tm.landmarks.get("lake_jetty_tile", [-1, -1])
	check(nav.are_cells_connected(dock, Vector2i(jt[0], jt[1])), "peninsula walk to fishing jetty " + label)
	if split:
		check(nav.are_cells_connected(dock, Vector2i(54, 36)), "peninsula north island on foot " + label)
		check(tm.can_place_footprint(50, 45, 8, 5) and tm.get_height(50, 45) == 1 and nav.are_cells_connected(dock, Vector2i(50, 45)), "compact peninsula meadow " + label)
		return
	var open := tm.can_place_footprint(49, 39, 10, 10)
	for z in range(39, 49):
		for x in range(49, 59):
			open = open and tm.get_ground(x, z) == G.GRASS and tm.get_height(x, z) == 1 and tm.get_any_placement_at(x, z).is_empty()
	check(open and nav.are_cells_connected(dock, Vector2i(54, 44)), "peninsula valley meadow " + label)
	check(not tm.landmarks.river_mouths.is_empty(), "peninsula creek reaches lake " + label)
	if p.relief != "flat":
		var pines := 0
		for entry: Dictionary in tm.placements.values():
			if entry.kind == "cedar_tree" and entry.cz >= 60 and absi(entry.cx - 55) < 20 and tm.get_height(entry.cx, entry.cz) >= 2:
				pines += 1
		check(pines >= 5, "peninsula wooded lakeside spur " + label)


func _check_lake_ring_mountains(tm: Map, label: String) -> void:
	var w := Map.WIDTH
	var h := Map.HEIGHT
	var sheer := 0
	var seam_sea := 0
	var south_ridge_land := 0
	var west_l23 := 0
	var east_l23 := 0
	var north_l23 := 0
	for z in range(h):
		for x in range(w):
			var lv := tm.get_height(x, z)
			var g := tm.get_ground(x, z)
			if x + 1 < w and absi(lv - tm.get_height(x + 1, z)) >= 2:
				sheer += 1
			if z + 1 < h and absi(lv - tm.get_height(x, z + 1)) >= 2:
				sheer += 1
			if mini(z, mini(x, w - 1 - x)) < 6 and tm.is_water_cell(x, z):
				check(not tm.is_boundary_ridge(x, z), "lake border water not ridge %s (%d,%d)" % [label, x, z])
			if z >= 89 and (x < 6 or x >= w - 6) and g != G.SEA:
				south_ridge_land += 1
	for z in range(6, 76):
		if tm.get_ground(6, z) == G.SEA:
			seam_sea += 1
		if tm.get_ground(w - 7, z) == G.SEA:
			seam_sea += 1
		if tm.get_height(6, z) >= 2:
			west_l23 += 1
		if tm.get_height(w - 7, z) >= 2:
			east_l23 += 1
	for x in range(6, w - 6):
		if tm.get_ground(x, 6) == G.SEA:
			seam_sea += 1
		if tm.get_height(x, 6) >= 2:
			north_l23 += 1
	check(south_ridge_land == 0, "lake south border water %d %s" % [south_ridge_land, label])
	check(seam_sea == 0, "lake ring no moat %d %s" % [seam_sea, label])
	check(west_l23 >= 65 and east_l23 >= 65 and north_l23 >= 95, "lake 3-sided mountain ring (%d,%d,%d) %s" % [west_l23, east_l23, north_l23, label])
	check(sheer == 0, "lake zero sheer drops %d %s" % [sheer, label])
	var pond_seen := {}
	var pond_bad := 0
	var wf_bad := 0
	for z in range(h):
		for x in range(w):
			var g := tm.get_ground(x, z)
			var lv := tm.get_height(x, z)
			if g == G.POND:
				for d: Vector2i in TF.DIRS_4:
					if Map.in_bounds(x + d.x, z + d.y) and (tm.get_ground(x + d.x, z + d.y) == G.SEA or tm.get_height(x + d.x, z + d.y) < lv):
						pond_bad += 1
				var sc := Vector2i(x, z)
				if not pond_seen.has(sc):
					var q: Array[Vector2i] = [sc]
					pond_seen[sc] = true
					var qi := 0
					while qi < q.size():
						var cur := q[qi]
						qi += 1
						for d: Vector2i in TF.DIRS_4:
							var nb := cur + d
							if Map.in_bounds(nb.x, nb.y) and not pond_seen.has(nb) and tm.get_ground(nb.x, nb.y) == G.POND:
								pond_seen[nb] = true
								q.append(nb)
					if q.size() < 6:
						pond_bad += 1
			elif g == G.RIVER and lv >= 2:
				for d: Vector2i in TF.DIRS_4:
					if Map.in_bounds(x + d.x, z + d.y) and tm.get_height(x + d.x, z + d.y) < lv:
						wf_bad += 1
			elif g == G.WATERFALL:
				var drops := false
				for d: Vector2i in TF.DIRS_4:
					if Map.in_bounds(x + d.x, z + d.y) and tm.get_height(x + d.x, z + d.y) < lv:
						drops = true
				if lv < 2 or not drops:
					wf_bad += 1
	check(pond_bad == 0 and wf_bad == 0, "lake pond/waterfall topology (%d,%d) %s" % [pond_bad, wf_bad, label])
	if tm.landmarks.has("lake_jetty_tile"):
		var jt: Array = tm.landmarks["lake_jetty_tile"]
		check(not tm.is_water_cell(int(jt[0]), int(jt[1]) - 1), "lake jetty anchored %s" % label)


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
	var journal: Variant = k.terraform_strokes
	journal.begin(Vector2i(9, 10), 1)
	for point: Vector2i in journal.line_to(Vector2i(13, 10)):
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
	await _check_frame_strokes(k)
	k.toggle_terraforming_helmet_op(0)
	check(k.terraform_strokes.undo.is_empty() and k.terraform_strokes.redo.is_empty(), "closing clears history")
	k.shutdown_kernel()
	k.free()


func _check_frame_strokes(k: Kernel) -> void:
	k.process_mode = Node.PROCESS_MODE_DISABLED
	await process_frame
	var tm := k.tile_map
	var chunks := k.terrain_chunks
	var hud := k.ui_root.hud
	var journal: Variant = k.terraform_strokes
	var tf := k.terraforming
	var bag := k.pockets
	var ledger := Ledger.new(bag, k.home)
	for z in range(8, 16):
		for x in range(6, 22):
			tm.set_ground(x, z, G.GRASS)
			tm.set_height(x, z, 1)
			tm.set_path(x, z, 0)
	k.tile_nav.rebuild_all()
	chunks.sync_grid_data_texture()
	chunks.rebuild_acre(0, 0)
	chunks.rebuild_acre(1, 0)
	hud.rebuild_minimap_texture(true)
	bag.slots.fill({})
	bag.add_item("stone", 3)
	k.home.storage_items.assign([{"id":"stone", "qty":5, "variant":"", "meta":{}, "durability":0}])
	tf.set_active_mode("path")
	tf.set_selected_path(Map.PathKind.STONE)
	var uploads := chunks.grid_texture_uploads
	var depths := chunks.water_depth_rebuilds
	var refreshes := k.terraform_refresh_count
	journal.begin(Vector2i(7, 11), 1)
	for point: Vector2i in journal.line_to(Vector2i(14, 11)):
		var res := k.terraform_apply_op(point)
		var left: int = 14 - point.x
		check(res.ok and res.visuals_queued and tm.get_path(point.x, 11) == Map.PathKind.STONE, "path committed %s" % point)
		check(ledger.available("stone") == left and bag.count_item("stone") == maxi(0, left - 5), "path pocket first %s" % point)
		check(k.tile_nav._cost_buf[Map.idx(point.x, 11)] == Nav.COST_PAVED_ROAD, "path navigation immediate %s" % point)
	journal.finish()
	check(k.terraform_refresh_count == refreshes and chunks.grid_texture_uploads == uploads, "multi-cell brush queues visuals")
	await process_frame
	check(k.terraform_refresh_count == refreshes + 1 and k.last_terraform_refresh.rebuilt_acres == 1, "eight roads rebuild one acre")
	check(chunks.grid_texture_uploads == uploads + 1 and chunks.last_grid_patch_pixels == 60 and chunks.water_depth_rebuilds == depths, "eight roads upload one grid, zero depth")
	check(hud.last_minimap_pixels == 8 and journal.undo.back().size() == 8, "eight roads shade eight pixels and make one stroke")
	var road := hud._minimap_img.get_data()
	hud.rebuild_minimap_texture(true)
	check(road == hud._minimap_img.get_data(), "eight roads match full minimap")
	print("ROAD_STROKE ", k.last_terraform_refresh)
	k._build_command("undo")
	check(ledger.available("stone") == 8 and bag.count_item("stone") == 3 and hud._minimap_img.get_data() != road, "road undo restores original stock sources")
	k._build_command("redo")
	check(ledger.available("stone") == 0 and hud._minimap_img.get_data() == road, "road redo returns exact pixels")

	bag.add_item("stone", 3)
	refreshes = k.terraform_refresh_count
	journal.begin(Vector2i(8, 12), 1)
	for point: Vector2i in journal.line_to(Vector2i(12, 12)):
		var res := k.terraform_apply_op(point)
		var paid: bool = point.x <= 10
		check(res.ok == paid and (paid or res.reason == "missing_material"), "shortage result %s" % point)
		check(ledger.available("stone") == maxi(0, 10 - point.x) and tm.get_path(point.x, 12) == (Map.PathKind.STONE if paid else 0), "shortage stock and map %s" % point)
	journal.finish()
	await process_frame
	check(k.terraform_refresh_count == refreshes + 1 and k.last_terraform_refresh.cells == 3 and journal.undo.back().size() == 3, "only three successful cells count after shortage")
	var partial := hud._minimap_img.get_data()
	hud.rebuild_minimap_texture(true)
	check(partial == hud._minimap_img.get_data(), "shortage keeps earlier successful pixels")
	k._build_command("undo")
	check(ledger.available("stone") == 3 and tm.get_path(10, 12) == 0, "short stroke undo")
	k._build_command("redo")
	check(ledger.available("stone") == 0 and hud._minimap_img.get_data() == partial, "short stroke redo")

	tf.set_active_mode("water")
	tf.water_op = "carve_freshwater"
	refreshes = k.terraform_refresh_count
	uploads = chunks.grid_texture_uploads
	depths = chunks.water_depth_rebuilds
	journal.begin(Vector2i(12, 13), 1)
	for point in journal.line_to(Vector2i(19, 13)):
		var res := k.terraform_apply_op(point)
		check(res.ok and tm.is_freshwater_cell(point.x, 13) and k.tile_nav._walkable_bits[Map.idx(point.x, 13)] == 0, "cross-acre water immediate %s" % point)
		var chunk: Dictionary = chunks._chunks[Map.cell_to_acre(point.x, 13)]
		var at := Map.cell_center_xz(point.x, 13)
		check(_covers(chunk.water_body, at) and not _covers(chunk.land_body, at), "row collision before drawing %s" % point)
	journal.finish()
	await process_frame
	check(k.terraform_refresh_count == refreshes + 1 and k.last_terraform_refresh.rebuilt_acres == 2, "cross-acre stroke rebuilds two acres")
	check(chunks.grid_texture_uploads == uploads + 1 and chunks.water_depth_rebuilds == depths + 1, "cross-acre water uploads grid and depth once")
	check(hud.last_minimap_pixels == 8, "cross-acre minimap shades eight cells")
	var grid := chunks._grid_data_img.get_data()
	var depth := chunks._water_depth_img.get_data()
	var water := hud._minimap_img.get_data()
	chunks.sync_grid_data_texture()
	chunks._sync_water_depth_texture()
	hud.rebuild_minimap_texture(true)
	check(grid == chunks._grid_data_img.get_data() and depth == chunks._water_depth_img.get_data() and water == hud._minimap_img.get_data(), "cross-acre grid, depth, minimap match full redraw")
	print("WATER_STROKE ", k.last_terraform_refresh)
	k._build_command("undo")
	check(k.tile_nav.is_walkable(16, 13) and hud._minimap_img.get_data() == partial, "cross-acre undo restores both banks")
	k._build_command("redo")
	check(not k.tile_nav.is_walkable(16, 13) and hud._minimap_img.get_data() == water and chunks._water_depth_img.get_data() == depth, "cross-acre redo restores depth")

	# 当帧出现第二笔输入时，合并绘制但保留两次独立撤销。
	tf.set_active_mode("path")
	tf.set_selected_path(Map.PathKind.DIRT)
	refreshes = k.terraform_refresh_count
	for x in [8, 9]:
		k._update_brush({"ok": true, "cell": Vector2i(x, 14)}, true)
		k._finish_brush()
	await process_frame
	check(k.terraform_refresh_count == refreshes + 1 and k.last_terraform_refresh.cells == 2, "two input events share one visual refresh")
	k._build_command("undo")
	check(tm.get_path(8, 14) == Map.PathKind.DIRT and tm.get_path(9, 14) == 0, "separate brush history in one frame")
	k._update_brush({"ok": true, "cell": Vector2i(10, 14)}, true)
	k._finish_brush()
	uploads = chunks.grid_texture_uploads
	chunks.tile_map = Map.new()
	await process_frame
	check(chunks.grid_texture_uploads == uploads and k.last_terraform_refresh.get("skipped_reason") == "map_changed", "old stroke cannot paint another map")
	chunks.tile_map = tm


func _covers(body: StaticBody3D, at: Vector2) -> bool:
	for collider: CollisionShape3D in body.get_children():
		var box := collider.shape as BoxShape3D
		if collider.position.z == at.y and absf(collider.position.x - at.x) < box.size.x * 0.5:
			return true
	return false
