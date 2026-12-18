extends RefCounted
class_name IsleIslandGen
## Procedural 112x96 ACNH island generator producing 4 distinct candidate islands
## with ocean border, sandy beaches, rocky northern shores, secret beach, airport dock,
## central plaza, 2 river mouths, freshwater pond, 2F/3F cliffs with waterfalls,
## initial natural incline, 6 mineral rocks, and starter fruit/hardwood/cedar trees.

const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleRngScript = preload("res://scripts/isle/core/isle_rng.gd")

const LAYOUT_NAMES := [
	"双南河口 · 晴风经典岛",
	"南东曲水 · 暖湾半岛",
	"南西双崖 · 叠瀑林岛",
	"月牙环心 · 星洲海岛",
]

const FRUITS := ["apple", "orange", "peach", "pear", "cherry"]
const FLOWERS := ["cosmos", "tulip", "rose", "lily", "hyacinth", "pansy", "mum", "windflower"]


static func generate_island(tile_map: IsleTileMapScript, world_seed: int, layout_idx: int = 0, hemisphere: String = "north", island_name: String = "晴风岛") -> Dictionary:
	tile_map.clear()
	var clean_layout: int = posmod(layout_idx, 4)
	var rng: RandomNumberGenerator = IsleRngScript.stream(world_seed, "island_gen", clean_layout)
	tile_map.layout_id = clean_layout
	tile_map.island_name = island_name
	tile_map.hemisphere = hemisphere if (hemisphere in ["north", "south"]) else "north"
	tile_map.native_fruit = FRUITS[rng.randi_range(0, FRUITS.size() - 1)]
	tile_map.native_flower = FLOWERS[rng.randi_range(0, FLOWERS.size() - 1)]

	var W: int = IsleTileMapScript.WIDTH  # 112
	var H: int = IsleTileMapScript.HEIGHT # 96

	# 1. Base ocean -> sandy beach rim -> main L1 grass body (x: 10..101, z: 10..85)
	for cz in range(H):
		for cx in range(W):
			# Gentle organic coastline modulation
			var coast_jitter_w := int(round(sin(float(cz) * 0.14 + float(clean_layout) * 1.3) * 1.8))
			var coast_jitter_e := int(round(cos(float(cz) * 0.13 + float(clean_layout) * 0.9) * 1.8))
			var coast_jitter_s := int(round(sin(float(cx) * 0.11 + float(clean_layout) * 2.1) * 1.4))
			var coast_jitter_n := int(round(cos(float(cx) * 0.12 + float(clean_layout) * 1.7) * 1.5))

			var x_min_beach := 7 + coast_jitter_w
			var x_max_beach := W - 8 + coast_jitter_e
			var z_min_beach := 8 + coast_jitter_n
			var z_max_beach := H - 8 + coast_jitter_s

			if cx < x_min_beach or cx > x_max_beach or cz < z_min_beach or cz > z_max_beach:
				tile_map.set_ground(cx, cz, IsleTileMapScript.Ground.SEA)
				tile_map.set_height(cx, cz, 0)
				continue

			var grass_x0 := x_min_beach + 5
			var grass_x1 := x_max_beach - 5
			var grass_z0 := z_min_beach + 4
			var grass_z1 := z_max_beach - 5

			if cx >= grass_x0 and cx <= grass_x1 and cz >= grass_z0 and cz <= grass_z1:
				tile_map.set_ground(cx, cz, IsleTileMapScript.Ground.GRASS)
				tile_map.set_height(cx, cz, 1)
			else:
				# Northern coast features rocky shore outcroppings + secluded secret beach
				if cz < grass_z0:
					if cx >= 48 and cx <= 58 and cz >= z_min_beach + 1:
						tile_map.set_ground(cx, cz, IsleTileMapScript.Ground.BEACH)
					else:
						tile_map.set_ground(cx, cz, IsleTileMapScript.Ground.ROCK_SHORE)
				else:
					tile_map.set_ground(cx, cz, IsleTileMapScript.Ground.BEACH)
				tile_map.set_height(cx, cz, 0)

	# 2. Carve L2 & L3 northern cliffs depending on candidate layout
	_carve_cliffs(tile_map, clean_layout)

	# 3. Carve winding rivers with 2 river mouths + waterfalls + freshwater pond
	var mouths: Array = _carve_rivers_and_pond(tile_map, clean_layout)

	# 4. Stamp central Resident Services Plaza (6x5 brick tiles on flat L1)
	var plaza_cx: int = 53 if (clean_layout % 2 == 0) else 50
	var plaza_cz: int = 58 if (clean_layout != 3) else 54
	for dz in range(5):
		for dx in range(6):
			var tx := plaza_cx + dx
			var tz := plaza_cz + dz
			tile_map.set_ground(tx, tz, IsleTileMapScript.Ground.PLAZA)
			tile_map.set_height(tx, tz, 1)
			tile_map.set_path(tx, tz, IsleTileMapScript.PathKind.TERRACOTTA)

	# 5. Stamp Dodo Airlines Southern Airport Dock + Pier
	var airport_cx: int = 55
	var airport_cz: int = H - 10
	for dz in range(4):
		for dx in range(-2, 3):
			var tx := airport_cx + dx
			var tz := airport_cz + dz
			if IsleTileMapScript.in_bounds(tx, tz):
				tile_map.set_ground(tx, tz, IsleTileMapScript.Ground.AIRPORT_DOCK)
				tile_map.set_height(tx, tz, 0)
				tile_map.set_path(tx, tz, IsleTileMapScript.PathKind.WOOD)

	# Clear welcoming walkway from airport beach up to plaza
	for tz in range(plaza_cz + 5, airport_cz):
		for dx in range(0, 2):
			var tx := airport_cx + dx - 1
			if tile_map.get_ground(tx, tz) == IsleTileMapScript.Ground.GRASS:
				tile_map.set_path(tx, tz, IsleTileMapScript.PathKind.DIRT)

	# Wooden Ocean Pier on East or West beach
	var pier_east: bool = (clean_layout % 2 == 0)
	var pier_cz: int = 66
	var pier_cx: int = (W - 10) if pier_east else 8
	for dx in range(5):
		var tx := (pier_cx + dx) if pier_east else (pier_cx - dx)
		if IsleTileMapScript.in_bounds(tx, pier_cz):
			tile_map.set_ground(tx, pier_cz, IsleTileMapScript.Ground.AIRPORT_DOCK)
			tile_map.set_height(tx, pier_cz, 0)
			tile_map.set_path(tx, pier_cz, IsleTileMapScript.PathKind.WOOD)

	# 6. Place 1 natural initial stone incline connecting L1 -> L2 near the central cliff
	var ramp_placed := false
	for scan_x in range(44, 72):
		for scan_z in range(28, 48):
			if tile_map.get_height(scan_x, scan_z) == 1 and tile_map.get_height(scan_x, scan_z - 1) == 2:
				if not tile_map.is_water_cell(scan_x, scan_z) and not tile_map.is_water_cell(scan_x, scan_z - 1):
					if not tile_map.is_water_cell(scan_x, scan_z + 1) and tile_map.get_height(scan_x, scan_z + 1) == 1:
						tile_map.set_ramp(scan_x, scan_z, "north", "natural_dirt_ramp")
						ramp_placed = true
						break
		if ramp_placed:
			break

	# 7. Place 1 starter wooden log bridge over a river crossing near plaza so initial island is fun to explore
	_place_starter_bridge(tile_map, plaza_cx, plaza_cz)

	# 8. Populate 6 natural mineral rocks + starter trees (native fruit, hardwood, cedar) + wildflowers + weeds
	_populate_starter_nature(tile_map, rng, plaza_cx, plaza_cz)

	var spawn_tile := Vector2i(plaza_cx + 2, plaza_cz + 5)
	tile_map.landmarks = {
		"layout_name": LAYOUT_NAMES[clean_layout],
		"plaza_origin": [plaza_cx, plaza_cz],
		"plaza_size": [6, 5],
		"airport_tile": [airport_cx, airport_cz],
		"pier_tile": [pier_cx, pier_cz],
		"pier_side": "east" if pier_east else "west",
		"secret_beach_tile": [53, 10],
		"river_mouths": mouths,
		"spawn_tile": [spawn_tile.x, spawn_tile.y],
	}
	tile_map.terrain_revision += 1
	return tile_map.landmarks


static func _carve_cliffs(tile_map: IsleTileMapScript, layout_idx: int) -> void:
	for cz in range(14, 46):
		for cx in range(16, 96):
			if tile_map.get_ground(cx, cz) != IsleTileMapScript.Ground.GRASS:
				continue
			var raise_l2 := false
			var raise_l3 := false
			match layout_idx:
				0: # Broad northern crescent L2 + twin L3 peaks
					var edge_z := 38 - int(abs(cx - 56) * 0.14)
					if cz <= edge_z:
						raise_l2 = true
					if cz <= 24 and ((cx >= 24 and cx <= 42) or (cx >= 68 and cx <= 86)):
						raise_l3 = true
				1: # North-West broad plateau + Eastern high ridge
					if (cz <= 36 and cx <= 68) or (cz <= 44 and cx >= 74):
						raise_l2 = true
					if cz <= 25 and cx >= 22 and cx <= 46:
						raise_l3 = true
				2: # Split twin cliffs with deep valley pass in middle
					if cz <= 40 and (cx <= 48 or cx >= 62):
						raise_l2 = true
					if cz <= 26 and ((cx >= 20 and cx <= 38) or (cx >= 72 and cx <= 90)):
						raise_l3 = true
				_: # Crescent northern lookout peak
					var dist_c := Vector2(float(cx - 56) * 0.72, float(cz - 24)).length()
					if dist_c < 22.0 or cz <= 28:
						raise_l2 = true
					if dist_c < 11.5 and cz <= 26:
						raise_l3 = true
			if raise_l3:
				tile_map.set_height(cx, cz, 3)
			elif raise_l2:
				tile_map.set_height(cx, cz, 2)


static func _carve_river_segment(tile_map: IsleTileMapScript, p0: Vector2, p1: Vector2, half_w: float = 1.15) -> void:
	var steps := maxi(14, int(p0.distance_to(p1) * 3.0))
	var seg_dir := (p1 - p0).normalized()
	var perp := Vector2(-seg_dir.y, seg_dir.x)
	var meander_amp := minf(2.6, p0.distance_to(p1) * 0.10)
	for i in range(steps + 1):
		var t := float(i) / float(steps)
		# Gentle organic S-bend meander so rivers curve like real ACNH islands instead of rigid straight lines
		var bend := sin(t * PI * 2.0) * meander_amp * sin(t * PI)
		var pt := p0.lerp(p1, t) + perp * bend
		var cx0 := int(round(pt.x))
		var cz0 := int(round(pt.y))
		var r_i := int(ceil(half_w))
		for dz in range(-r_i, r_i + 1):
			for dx in range(-r_i, r_i + 1):
				if Vector2(dx, dz).length() <= half_w:
					var tx := cx0 + dx
					var tz := cz0 + dz
					if IsleTileMapScript.in_bounds(tx, tz) and tile_map.get_ground(tx, tz) != IsleTileMapScript.Ground.SEA:
						var lv := tile_map.get_height(tx, tz)
						var is_edge_drop := (
							tile_map.get_height(tx, tz + 1) < lv
							or tile_map.get_height(tx + 1, tz) < lv
							or tile_map.get_height(tx - 1, tz) < lv
						)
						tile_map.set_ground(tx, tz, IsleTileMapScript.Ground.WATERFALL if is_edge_drop else IsleTileMapScript.Ground.RIVER)


static func _carve_rivers_and_pond(tile_map: IsleTileMapScript, layout_idx: int) -> Array:
	var mouths: Array = []
	match layout_idx:
		0: # Dual south river mouths (x=34, x=78) meeting at northern cliff headwater
			_carve_river_segment(tile_map, Vector2(36, 22), Vector2(36, 48), 1.15)
			_carve_river_segment(tile_map, Vector2(36, 48), Vector2(34, 88), 1.25)
			_carve_river_segment(tile_map, Vector2(36, 44), Vector2(76, 44), 1.15)
			_carve_river_segment(tile_map, Vector2(76, 22), Vector2(76, 44), 1.15)
			_carve_river_segment(tile_map, Vector2(76, 44), Vector2(78, 88), 1.25)
			mouths = [[34, 87], [78, 87]]
		1: # South-West + East river mouths
			_carve_river_segment(tile_map, Vector2(32, 22), Vector2(34, 52), 1.15)
			_carve_river_segment(tile_map, Vector2(34, 52), Vector2(32, 88), 1.25)
			_carve_river_segment(tile_map, Vector2(34, 50), Vector2(72, 48), 1.15)
			_carve_river_segment(tile_map, Vector2(72, 48), Vector2(104, 50), 1.25)
			mouths = [[32, 87], [103, 50]]
		2: # South-East + West river mouths
			_carve_river_segment(tile_map, Vector2(76, 24), Vector2(74, 52), 1.15)
			_carve_river_segment(tile_map, Vector2(74, 52), Vector2(78, 88), 1.25)
			_carve_river_segment(tile_map, Vector2(74, 50), Vector2(36, 52), 1.15)
			_carve_river_segment(tile_map, Vector2(36, 52), Vector2(8, 54), 1.25)
			mouths = [[78, 87], [9, 54]]
		_: # Heart loop South-West + East
			_carve_river_segment(tile_map, Vector2(56, 22), Vector2(38, 42), 1.15)
			_carve_river_segment(tile_map, Vector2(38, 42), Vector2(36, 88), 1.25)
			_carve_river_segment(tile_map, Vector2(56, 22), Vector2(74, 44), 1.15)
			_carve_river_segment(tile_map, Vector2(74, 44), Vector2(104, 48), 1.25)
			mouths = [[36, 87], [103, 48]]

	# Freshwater Pond on clear L1 grass east or west of plaza
	var pond_cx := 84 if (layout_idx % 2 == 0) else 24
	var pond_cz := 68
	for dz in range(-2, 3):
		for dx in range(-3, 4):
			if (float(dx * dx) / 9.0 + float(dz * dz) / 4.5) <= 1.0:
				var tx := pond_cx + dx
				var tz := pond_cz + dz
				if tile_map.get_ground(tx, tz) == IsleTileMapScript.Ground.GRASS and tile_map.get_height(tx, tz) == 1:
					tile_map.set_ground(tx, tz, IsleTileMapScript.Ground.POND)
	return mouths


static func _place_starter_bridge(tile_map: IsleTileMapScript, plaza_cx: int, plaza_cz: int) -> void:
	# Find a clean horizontal 3-tile river crossing closest to plaza
	for cz in range(plaza_cz - 2, plaza_cz + 14):
		for cx in range(20, 90):
			if tile_map.get_ground(cx, cz) == IsleTileMapScript.Ground.GRASS and tile_map.get_height(cx, cz) == 1:
				var w1 := tile_map.is_freshwater_cell(cx + 1, cz) and tile_map.is_freshwater_cell(cx + 1, cz + 1)
				var w2 := tile_map.is_freshwater_cell(cx + 2, cz) and tile_map.is_freshwater_cell(cx + 2, cz + 1)
				var land_e := tile_map.get_ground(cx + 3, cz) == IsleTileMapScript.Ground.GRASS and tile_map.get_height(cx + 3, cz) == 1
				var land_e2 := tile_map.get_ground(cx + 3, cz + 1) == IsleTileMapScript.Ground.GRASS and tile_map.get_height(cx + 3, cz + 1) == 1
				if w1 and w2 and land_e and land_e2:
					tile_map.add_bridge("bridge_starter_01", cx, cz, "east", 4, "log_bridge")
					return


static func _populate_starter_nature(tile_map: IsleTileMapScript, rng: RandomNumberGenerator, plaza_cx: int, plaza_cz: int) -> void:
	# 1. Place 6 natural mineral rocks spread cleanly across L1/L2 grass
	var rocks_placed := 0
	var attempts := 0
	while rocks_placed < 6 and attempts < 400:
		attempts += 1
		var cx := rng.randi_range(18, 92)
		var cz := rng.randi_range(22, 76)
		if abs(cx - plaza_cx) < 8 and abs(cz - plaza_cz) < 8:
			continue
		if not tile_map.can_place_footprint(cx - 1, cz - 1, 3, 3, false, false):
			continue
		var rid := "rock_%02d" % (rocks_placed + 1)
		tile_map.add_placement({
			"id": rid,
			"def_id": "natural_rock",
			"kind": "rock",
			"cx": cx,
			"cz": cz,
			"w": 1,
			"h": 1,
			"rot": 0,
			"blocking": true,
			"meta": {"hits_today": 0, "is_money_rock": false},
		})
		rocks_placed += 1

	# 2. Place lush ACNH starter trees (38 native fruit trees, 36 hardwood, 26 northern cedar)
	var tree_seq := 0
	var tree_specs := [
		{"kind": "fruit_tree", "def_id": "tree_" + tile_map.native_fruit, "count": 38, "z_min": 42, "z_max": 80},
		{"kind": "hardwood_tree", "def_id": "tree_hardwood", "count": 36, "z_min": 36, "z_max": 80},
		{"kind": "cedar_tree", "def_id": "tree_cedar", "count": 26, "z_min": 14, "z_max": 42},
	]
	for spec in tree_specs:
		var placed := 0
		var tries := 0
		while placed < int(spec["count"]) and tries < 900:
			tries += 1
			var cx := rng.randi_range(14, 96)
			var cz := rng.randi_range(int(spec["z_min"]), int(spec["z_max"]))
			if abs(cx - (plaza_cx + 3)) < 5 and abs(cz - (plaza_cz + 2)) < 5:
				continue
			if not tile_map.can_place_footprint(cx - 1, cz - 1, 3, 3, false, false):
				continue
			tree_seq += 1
			var is_fruit := String(spec["kind"]) == "fruit_tree"
			tile_map.add_placement({
				"id": "tree_%03d" % tree_seq,
				"def_id": String(spec["def_id"]),
				"kind": String(spec["kind"]),
				"cx": cx,
				"cz": cz,
				"w": 1,
				"h": 1,
				"rot": 0,
				"blocking": true,
				"meta": {
					"fruit_kind": tile_map.native_fruit if is_fruit else "",
					"fruit_count": 3 if is_fruit else 0,
					"chops_today": 0,
					"shaken_today": false,
					"growth_stage": 4,
				},
			})
			placed += 1

	# 3. Place 36 non-blocking starter weeds & 48 native wildflowers on open grass
	for wi in range(36):
		var cx := rng.randi_range(14, 96)
		var cz := rng.randi_range(16, 80)
		if tile_map.get_ground(cx, cz) == IsleTileMapScript.Ground.GRASS and tile_map.get_placement_at(cx, cz).is_empty():
			tile_map.add_placement({
				"id": "weed_%03d" % (wi + 1),
				"def_id": "clump_of_weeds",
				"kind": "weed",
				"cx": cx,
				"cz": cz,
				"w": 1,
				"h": 1,
				"rot": 0,
				"blocking": false,
				"meta": {"stage": rng.randi_range(1, 2)},
			})

	for fi in range(48):
		var cx := rng.randi_range(16, 94)
		var cz := rng.randi_range(18, 78)
		if tile_map.get_ground(cx, cz) == IsleTileMapScript.Ground.GRASS and tile_map.get_placement_at(cx, cz).is_empty():
			var base_cols := ["red", "orange", "white"] if tile_map.native_flower == "windflower" else ["red", "yellow", "white"]
			var col_s: String = base_cols[fi % 3]
			tile_map.add_placement({
				"id": "flower_%03d" % (fi + 1),
				"def_id": "flower_%s_%s" % [tile_map.native_flower, col_s],
				"kind": "flower",
				"cx": cx,
				"cz": cz,
				"w": 1,
				"h": 1,
				"rot": 0,
				"blocking": false,
				"meta": {"species": tile_map.native_flower, "color": col_s, "watered_today": false, "stage": 3},
			})
