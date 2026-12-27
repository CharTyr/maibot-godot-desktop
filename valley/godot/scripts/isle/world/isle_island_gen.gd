extends RefCounted
class_name IsleIslandGen
## Procedural 112x96 ACNH island generator producing 6 distinct candidate islands
## with ocean border, sandy beaches, rocky northern shores, secret beach, airport dock,
## central plaza, 2 river mouths, freshwater pond, 2F/3F cliffs with waterfalls,
## initial natural incline, 6 mineral rocks, and starter fruit/hardwood/cedar trees.

const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleRngScript = preload("res://scripts/isle/core/isle_rng.gd")

const Budget = preload("res://scripts/isle/world/isle_generation_budget.gd")
const Landform = preload("res://scripts/isle/world/isle_landform.gd")
const LAYOUT_NAMES := [
	"双南河口 · 经典地形",
	"南东曲水 · 暖湾半岛",
	"南西双崖 · 叠瀑林岛",
	"月牙环心 · 星洲海岛",
	"珊瑚群礁 · 散落星屿",
	"双湾长堤 · 潟湖沙洲",
]

const FRUITS := ["apple", "orange", "peach", "pear", "cherry"]
const FLOWERS := ["cosmos", "tulip", "rose", "lily", "hyacinth", "pansy", "mum", "windflower"]


const LAKE_NAMES := ["松岚湖", "双溪湖", "枫林湖", "月湾湖", "千岛松汀", "叠翠半岛"]


static func generate_island(tile_map: IsleTileMapScript, world_seed: int, layout_idx: int = 0, hemisphere: String = "north", island_name: String = "MaiValley", lake: bool = false, gen_params: Dictionary = {}) -> Dictionary:
	# With no budget every phase finishes inline, including migrations and scripted check-in.
	generate_into(tile_map, world_seed, layout_idx, hemisphere, island_name, lake, gen_params, null)
	return tile_map.landmarks


static func generate_into(tile_map: IsleTileMapScript, world_seed: int, layout_idx: int, hemisphere: String, island_name: String, lake: bool, gen_params: Dictionary, budget: Budget) -> void:
	tile_map.clear()
	var clean_layout := layout_idx if layout_idx in range(6) else 0
	var params := Landform.normalize(gen_params, lake, clean_layout)
	var custom: bool = clean_layout >= 4 or params.land_scale != "medium" or params.relief != "balanced" or params.water_density != "balanced"
	var rng: RandomNumberGenerator = IsleRngScript.stream(world_seed, "island_gen", clean_layout)
	tile_map.layout_id = clean_layout
	tile_map.island_name = island_name
	tile_map.hemisphere = hemisphere if (hemisphere in ["north", "south"]) else "north"
	tile_map.native_fruit = FRUITS[rng.randi_range(0, FRUITS.size() - 1)]
	tile_map.native_flower = FLOWERS[rng.randi_range(0, FLOWERS.size() - 1)]

	tile_map.begin_bulk_edit()
	await _populate_map(tile_map, clean_layout, params, custom, lake, rng, budget)
	tile_map.end_bulk_edit()


static func _populate_map(tile_map: IsleTileMapScript, clean_layout: int, params: Dictionary, custom: bool, lake: bool, rng: RandomNumberGenerator, budget: Budget) -> void:
	var plaza_cx := 53 if clean_layout % 2 == 0 else 50
	var plaza_cz := (56 if lake else 58) - (4 if clean_layout == 3 else 0)
	# Custom landforms overwrite every ground, height and path cell, including both piers.
	# Only the plaza and region metadata feed shape(). No random draws precede nature.
	if custom:
		if lake:
			_lake_landmarks(tile_map, clean_layout, plaza_cx, plaza_cz, 0, 0, [])
		else:
			_island_landmarks(tile_map, clean_layout, plaza_cx, plaza_cz, [])
		await Landform.shape(tile_map, params, budget)
		if budget != null and not await budget.checkpoint():
			return
		await _smooth_cliff_tiers(tile_map, lake, budget)
		if budget != null and not await budget.checkpoint():
			return
		await Landform.streams(tile_map, params, budget)
		if budget != null and not await budget.checkpoint():
			return
		tile_map.landmarks["river_mouths"] = _detect_river_mouths(tile_map, [])
	elif lake:
		await _generate_lake_district(tile_map, clean_layout, plaza_cx, plaza_cz, budget)
	else:
		await _generate_island_terrain(tile_map, clean_layout, plaza_cx, plaza_cz, budget)
	if budget != null and not await budget.checkpoint():
		return
	tile_map.landmarks["gen_params"] = params
	if lake:
		await _place_lake_infrastructure(tile_map, plaza_cx, plaza_cz, budget)
		if budget != null and not await budget.checkpoint():
			return
	await _populate_starter_nature(tile_map, rng, plaza_cx, plaza_cz, lake, budget)
	if budget != null and not await budget.checkpoint():
		return
	await Landform.ensure_starters(tile_map, budget)


static func _generate_island_terrain(tile_map: IsleTileMapScript, clean_layout: int, plaza_cx: int, plaza_cz: int, budget: Budget) -> void:
	var W := IsleTileMapScript.WIDTH
	var H := IsleTileMapScript.HEIGHT
	# 1. Base ocean -> spacious organic sandy beaches -> main L1 grass body
	for cz in range(H):
		if budget != null and not await budget.checkpoint():
			return
		for cx in range(W):
			# Gentle organic coastline modulation (keeps airport dock waterline at z~87 so seaplane floats cleanly!)
			var coast_jitter_w := int(round(sin(float(cz) * 0.14 + float(clean_layout) * 1.3) * 1.8))
			var coast_jitter_e := int(round(cos(float(cz) * 0.13 + float(clean_layout) * 0.9) * 1.8))
			var raw_s_jit := sin(float(cx) * 0.11 + float(clean_layout) * 2.1) * 1.4
			var dock_pin := exp(-pow((float(cx) - 55.0) / 5.5, 2.0))
			var mouth_pin := maxf(exp(-pow((float(cx) - 34.0) / 4.5, 2.0)), exp(-pow((float(cx) - 78.0) / 4.5, 2.0)))
			var coast_jitter_s := int(round(lerpf(raw_s_jit, -1.0, maxf(dock_pin, mouth_pin * 0.85))))
			var coast_jitter_n := int(round(cos(float(cx) * 0.12 + float(clean_layout) * 1.7) * 1.5))

			var x_min_beach := 7 + coast_jitter_w
			var x_max_beach := W - 8 + coast_jitter_e
			var z_min_beach := 8 + coast_jitter_n
			var z_max_beach := H - 8 + coast_jitter_s

			if cx < x_min_beach or cx > x_max_beach or cz < z_min_beach or cz > z_max_beach:
				tile_map.set_ground(cx, cz, IsleTileMapScript.Ground.SEA)
				tile_map.set_height(cx, cz, 0)
				continue

			# Broad ACNH-grade beaches: ~8-10 tiles on East/West, ~9-12 tiles on South (7-10 full dry walkable tiles
			# after subtracting the ~1.4-tile sloped surf foreshore!), with sweeping organic sandy coves & bays!
			var west_bay := int(round((0.5 + 0.5 * sin(float(cz) * 0.11 + float(clean_layout) * 1.5)) * 2.2))
			var east_bay := int(round((0.5 + 0.5 * cos(float(cz) * 0.10 + float(clean_layout) * 1.1)) * 2.2))
			var south_bay_raw := (0.5 + 0.5 * sin(float(cx) * 0.085 + float(clean_layout) * 1.8)) * 2.8
			var south_bay := int(round(lerpf(south_bay_raw, 0.0, maxf(dock_pin * 0.85, mouth_pin * 0.90))))
			var secret_cove := (cx >= 44 and cx <= 62)

			var grass_x0 := x_min_beach + 8 + west_bay
			var grass_x1 := x_max_beach - 8 - east_bay
			var grass_z0 := z_min_beach + (7 if secret_cove else 4)
			var grass_z1 := z_max_beach - 9 - south_bay

			if cx >= grass_x0 and cx <= grass_x1 and cz >= grass_z0 and cz <= grass_z1:
				tile_map.set_ground(cx, cz, IsleTileMapScript.Ground.GRASS)
				tile_map.set_height(cx, cz, 1)
			else:
				# Northern coast features rocky shore outcroppings + generous secluded secret beach cove opening directly to sea
				if cz < grass_z0:
					if secret_cove:
						tile_map.set_ground(cx, cz, IsleTileMapScript.Ground.BEACH)
					else:
						tile_map.set_ground(cx, cz, IsleTileMapScript.Ground.ROCK_SHORE)
				else:
					tile_map.set_ground(cx, cz, IsleTileMapScript.Ground.BEACH)
				tile_map.set_height(cx, cz, 0)

	# 2. Carve L2 & L3 northern cliffs depending on candidate layout, then pre-smooth sheer drops BEFORE rivers!
	_carve_cliffs(tile_map, clean_layout)
	await _smooth_cliff_tiers(tile_map, false, budget)
	if budget != null and not await budget.checkpoint():
		return

	# 3. Carve winding rivers with 2 river mouths + waterfalls + freshwater pond
	var mouths: Array = _carve_rivers_and_pond(tile_map, clean_layout)

	# 4. Stamp central Resident Services Plaza (6x5 brick tiles on flat L1)
	for dz in range(5):
		for dx in range(6):
			var tx := plaza_cx + dx
			var tz := plaza_cz + dz
			tile_map.set_ground(tx, tz, IsleTileMapScript.Ground.PLAZA)
			tile_map.set_height(tx, tz, 1)
			tile_map.set_path(tx, tz, IsleTileMapScript.PathKind.TERRACOTTA)

	# 5. Stamp Southern Seaplane Pier (3 tiles wide = 4.2m, flush with 3D timber boardwalk!)
	var airport_cx: int = 55
	var airport_cz: int = H - 10
	for dz in range(4):
		for dx in range(-1, 2):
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

	_island_landmarks(tile_map, clean_layout, plaza_cx, plaza_cz, mouths)


static func _island_landmarks(tile_map: IsleTileMapScript, clean_layout: int, plaza_cx: int, plaza_cz: int, mouths: Array) -> void:
	var pier_east := clean_layout % 2 == 0
	var spawn_tile := Vector2i(plaza_cx + 2, plaza_cz + 5)
	tile_map.landmarks = {
		"layout_name": LAYOUT_NAMES[clean_layout],
		"plaza_origin": [plaza_cx, plaza_cz],
		"plaza_size": [6, 5],
		"airport_tile": [55, IsleTileMapScript.HEIGHT - 10],
		"pier_tile": [IsleTileMapScript.WIDTH - 10 if pier_east else 8, 66],
		"pier_side": "east" if pier_east else "west",
		"secret_beach_tile": [53, 10],
		"river_mouths": mouths,
		"spawn_tile": [spawn_tile.x, spawn_tile.y],
	}


static func _lake_shore_z(cx: int, clean_layout: int) -> int:
	## Computes organic southern lake shoreline Z for each of the 4 distinct Lake District archetypes.
	var fx := float(cx)
	var base_z := 84.0
	match clean_layout:
		0: # 松岚湖: Twin rocky pine headlands (x~28, x~82) embracing a calm central bay
			var headland_w := exp(-pow((fx - 29.0) / 8.5, 2.0)) * 3.4
			var headland_e := exp(-pow((fx - 83.0) / 8.5, 2.0)) * 3.2
			var mid_cove := -exp(-pow((fx - 56.0) / 14.0, 2.0)) * 1.4
			base_z = 83.5 + headland_w + headland_e + mid_cove + sin(fx * 0.17) * 1.1
		1: # 双溪湖: Broad serene delta lakefront with gentle creek-mouth indentations
			var mouth_w := -exp(-pow((fx - 32.0) / 6.0, 2.0)) * 2.2
			var mouth_e := -exp(-pow((fx - 80.0) / 6.0, 2.0)) * 2.2
			base_z = 84.5 + mouth_w + mouth_e + cos(fx * 0.14 + 0.8) * 1.3
		2: # 枫林湖: Undulating alpine valley bay with dramatic western bluff & eastern cove
			var bluff_w := exp(-pow((fx - 34.0) / 11.0, 2.0)) * 2.8
			var cove_e := -exp(-pow((fx - 76.0) / 10.5, 2.0)) * 2.8
			base_z = 84.0 + bluff_w + cove_e + sin(fx * 0.19 + 1.5) * 1.2
		_: # 月湾湖: Deep crescent inland bays wrapping northward on BOTH flanks of the boathouse peninsula!
			var bay_w := -exp(-pow((fx - 33.0) / 10.5, 2.0)) * 9.5
			var bay_e := -exp(-pow((fx - 79.0) / 10.5, 2.0)) * 8.8
			var penin := exp(-pow((fx - 55.0) / 7.2, 2.0)) * 2.2
			base_z = 83.0 + bay_w + bay_e + penin + sin(fx * 0.15) * 0.9
	# Keep central boathouse landing zone (x=49..61) cleanly aligned with airport_cz=86
	var dock_blend := exp(-pow((fx - 55.0) / 6.0, 2.0))
	var z_out := lerpf(base_z, 85.0, dock_blend * 0.88)
	return clampi(int(round(z_out)), 73, 87)


static func _generate_lake_district(tile_map: IsleTileMapScript, clean_layout: int, plaza_cx: int, plaza_cz: int, budget: Budget) -> void:
	## Dedicated Lake District generator (v2):
	## - Three organic stepped pine-mountain ridges (W/N/E, strictly L3 on borders)
	## - Four unmistakable southern lake bays (mossy ROCK_SHORE + grassy waterfronts, zero tropical sand strip)
	## - Distinct alpine creeks, waterfalls, woodland tarns, scenic cedar fishing jetty & mossy forest stumps.
	var W: int = IsleTileMapScript.WIDTH  # 112
	var H: int = IsleTileMapScript.HEIGHT # 96

	# 1. Base lake expanse + organic shoreline + stepped W/N/E mountain valley ridges
	var shoreline := PackedInt32Array()
	for cx in W:
		shoreline.append(_lake_shore_z(cx, clean_layout))
	for cz in range(H):
		if budget != null and not await budget.checkpoint():
			return
		for cx in range(W):
			var sz := shoreline[cx]
			# Ensure southern lake open water (and contract cells (50,93)/(50,94)) always stay calm Ground.SEA
			if cz > sz or cz >= 89:
				tile_map.set_ground(cx, cz, IsleTileMapScript.Ground.SEA)
				tile_map.set_height(cx, cz, 0)
				continue

			var edge := mini(cz, mini(cx, W - 1 - cx))
			var ridge_spur := int(round(sin(float(cx) * 0.15 + float(cz) * 0.17 + float(clean_layout) * 1.4) * 2.3 + cos(float(cx) * 0.08 - float(cz) * 0.11) * 1.4))
			var l3_lim := maxi(7, 10 + ridge_spur)
			var l2_lim := l3_lim + 5 + int(round(sin(float(cx) * 0.11 - float(cz) * 0.13 + float(clean_layout)) * 1.5))

			if edge < l3_lim and cz < sz - 2:
				tile_map.set_ground(cx, cz, IsleTileMapScript.Ground.GRASS)
				tile_map.set_height(cx, cz, 3)
			elif edge < l2_lim and cz < sz - 1:
				tile_map.set_ground(cx, cz, IsleTileMapScript.Ground.GRASS)
				tile_map.set_height(cx, cz, 2)
			elif cz >= sz - 1:
				# Mossy pebble/stone bank alternating naturally with grassy lakeside slopes (zero tropical beach!)
				var bank_n := sin(float(cx) * 0.27 + float(clean_layout) * 1.9) + cos(float(cx) * 0.11) * 0.6
				var near_boathouse := absi(cx - 55) <= 6
				if near_boathouse or bank_n > -0.25 or cz == sz:
					tile_map.set_ground(cx, cz, IsleTileMapScript.Ground.ROCK_SHORE)
					tile_map.set_height(cx, cz, 0)
				else:
					tile_map.set_ground(cx, cz, IsleTileMapScript.Ground.GRASS)
					tile_map.set_height(cx, cz, 1)
			else:
				tile_map.set_ground(cx, cz, IsleTileMapScript.Ground.GRASS)
				tile_map.set_height(cx, cz, 1)

	# Guarantee outer boundary shoulders cleanly meet the southern lake with mossy rocky cliffs
	for cx in range(W):
		var edge_x := mini(cx, W - 1 - cx)
		if edge_x < 12:
			var sz_e := _lake_shore_z(cx, clean_layout)
			for cz in range(maxi(0, sz_e - 3), mini(H, sz_e + 1)):
				if tile_map.get_ground(cx, cz) != IsleTileMapScript.Ground.SEA:
					tile_map.set_ground(cx, cz, IsleTileMapScript.Ground.ROCK_SHORE if cz >= sz_e - 1 else IsleTileMapScript.Ground.GRASS)
					tile_map.set_height(cx, cz, 0 if cz >= sz_e - 1 else (2 if edge_x < 9 else 1))

	# 2. Layout-specific inner alpine plateaus & terraces, smoothed before water carving
	_carve_lake_terraces(tile_map, clean_layout)
	await _smooth_cliff_tiers(tile_map, true, budget)
	if budget != null and not await budget.checkpoint():
		return

	# 3. Layout-specific mountain creeks, waterfalls & woodland tarns
	var mouths: Array = _carve_lake_waters(tile_map, clean_layout)

	# 4. Stamp central Lakeside Town Plaza (6x5 tiles on flat L1)
	for dz in range(5):
		for dx in range(6):
			var tx := plaza_cx + dx
			var tz := plaza_cz + dz
			tile_map.set_ground(tx, tz, IsleTileMapScript.Ground.PLAZA)
			tile_map.set_height(tx, tz, 1)
			tile_map.set_path(tx, tz, IsleTileMapScript.PathKind.STONE)

	# 5. Stamp Lakeside Ferry Pier at (55, 86) — 3 tiles wide (4.2m) flush with cedar boardwalk!
	var airport_cx: int = 55
	var airport_cz: int = H - 10 # 86
	# Organic tapered pebble landing apron meeting the forest path cleanly (no boxy boathouse slab!)
	for tz in range(82, airport_cz):
		var half_w := 3 if tz >= 84 else 2
		for tx in range(airport_cx - half_w, airport_cx + half_w + 1):
			if IsleTileMapScript.in_bounds(tx, tz):
				if tz >= 84:
					tile_map.set_ground(tx, tz, IsleTileMapScript.Ground.ROCK_SHORE)
					tile_map.set_height(tx, tz, 0)
				else:
					tile_map.set_ground(tx, tz, IsleTileMapScript.Ground.GRASS)
					tile_map.set_height(tx, tz, 1)
	for dz in range(4):
		for dx in range(-1, 2):
			var tx := airport_cx + dx
			var tz := airport_cz + dz
			if IsleTileMapScript.in_bounds(tx, tz):
				tile_map.set_ground(tx, tz, IsleTileMapScript.Ground.AIRPORT_DOCK)
				tile_map.set_height(tx, tz, 0)
				tile_map.set_path(tx, tz, IsleTileMapScript.PathKind.WOOD)

	# Welcoming forest dirt/stone trail smoothly reaching the lakeside pier threshold
	for tz in range(plaza_cz + 5, airport_cz):
		for dx in range(0, 2):
			var tx := airport_cx + dx - 1
			var tg_p := tile_map.get_ground(tx, tz)
			if tg_p == IsleTileMapScript.Ground.GRASS:
				tile_map.set_path(tx, tz, IsleTileMapScript.PathKind.DIRT)
			elif tg_p == IsleTileMapScript.Ground.ROCK_SHORE and tz >= 84:
				tile_map.set_path(tx, tz, IsleTileMapScript.PathKind.STONE)

	# Scenic Lakeside Cedar Fishing Jetty jutting into the calm bay (pick column clear of river mouths!)
	var jetty_candidates: Array[int] = [75, 81, 67, 37]
	if clean_layout % 2 != 0:
		jetty_candidates = [37, 41, 67, 75]
	var jetty_cx: int = jetty_candidates[0]
	var jetty_sz: int = _lake_shore_z(jetty_cx, clean_layout)
	for cand_x in jetty_candidates:
		var c_sz := _lake_shore_z(cand_x, clean_layout)
		if not tile_map.get_walkable_land(cand_x, c_sz) or not tile_map.get_walkable_land(cand_x, c_sz - 1):
			continue
		var has_river_conflict := false
		for fz in range(maxi(0, c_sz - 1), mini(H, c_sz + 2)):
			for fx in range(maxi(0, cand_x - 2), mini(W, cand_x + 3)):
				if tile_map.is_freshwater_cell(fx, fz):
					has_river_conflict = true
					break
			if has_river_conflict:
				break
		if not has_river_conflict:
			jetty_cx = cand_x
			jetty_sz = c_sz
			break
	var jetty_cz: int = jetty_sz + 1
	for dz in range(3):
		var tz := jetty_cz + dz
		if IsleTileMapScript.in_bounds(jetty_cx, tz) and tz < 89:
			tile_map.set_ground(jetty_cx, tz, IsleTileMapScript.Ground.AIRPORT_DOCK)
			tile_map.set_height(jetty_cx, tz, 0)
			tile_map.set_path(jetty_cx, tz, IsleTileMapScript.PathKind.WOOD)

	_lake_landmarks(tile_map, clean_layout, plaza_cx, plaza_cz, jetty_cx, jetty_cz, mouths)


static func _lake_landmarks(tile_map: IsleTileMapScript, clean_layout: int, plaza_cx: int, plaza_cz: int, jetty_cx: int, jetty_cz: int, mouths: Array) -> void:
	var spawn_tile := Vector2i(plaza_cx + 2, plaza_cz + 5)
	tile_map.landmarks = {
		"region": "lake",
		"lake_gen_v2": true,
		"layout_name": LAKE_NAMES[clean_layout],
		"plaza_origin": [plaza_cx, plaza_cz],
		"plaza_size": [6, 5],
		"airport_tile": [55, IsleTileMapScript.HEIGHT - 10],
		"lake_jetty_tile": [jetty_cx, jetty_cz],
		"river_mouths": mouths,
		"spawn_tile": [spawn_tile.x, spawn_tile.y],
	}


static func _place_lake_infrastructure(tile_map: IsleTileMapScript, plaza_cx: int, plaza_cz: int, budget: Budget) -> void:
	# 6. Place 1 natural mountain trail ramp connecting L1 -> L2
	var ramp_placed := false
	for scan_x in range(42, 74):
		for scan_z in range(24, 48):
			if tile_map.get_height(scan_x, scan_z) == 1 and tile_map.get_height(scan_x, scan_z - 1) == 2:
				if not tile_map.is_water_cell(scan_x, scan_z) and not tile_map.is_water_cell(scan_x, scan_z - 1):
					if not tile_map.is_water_cell(scan_x, scan_z + 1) and tile_map.get_height(scan_x, scan_z + 1) == 1:
						tile_map.set_ramp(scan_x, scan_z, "north", "natural_ramp")
						ramp_placed = true
						break
		if ramp_placed:
			break

	# 7. Place starter log bridge over a lake inflow creek near plaza
	await _place_starter_bridge(tile_map, plaza_cx, plaza_cz, budget)


static func _carve_lake_terraces(tile_map: IsleTileMapScript, layout_idx: int) -> void:
	for cz in range(14, 48):
		for cx in range(16, 96):
			if tile_map.get_ground(cx, cz) != IsleTileMapScript.Ground.GRASS:
				continue
			var cur_h := tile_map.get_height(cx, cz)
			var raise_l2 := false
			var raise_l3 := false
			match layout_idx:
				0: # 松岚湖: Broad NE & NW forested amphitheater hills overlooking the pine bay
					if cz <= 36 - int(abs(cx - 56) * 0.12):
						raise_l2 = true
					if cz <= 22 and (cx <= 44 or cx >= 68):
						raise_l3 = true
				1: # 双溪湖: Twin flanking highland ridges framing a wide central valley
					if cz <= 40 and (cx <= 40 or cx >= 72):
						raise_l2 = true
					elif cz <= 28:
						raise_l2 = true
					if cz <= 24 and (cx <= 34 or cx >= 78):
						raise_l3 = true
				2: # 枫林湖: Central terraced maple plateau (L2) for the alpine tarn + high L3 wings
					if cz <= 38 and cx >= 24 and cx <= 88:
						raise_l2 = true
					if cz <= 23 and (cx <= 42 or cx >= 70):
						raise_l3 = true
				_: # 月湾湖: Steep northern lookout crescent cradling the inland crescent bay
					var dist_c := Vector2(float(cx - 56) * 0.68, float(cz - 22)).length()
					if dist_c < 22.0 or cz <= 27:
						raise_l2 = true
					if dist_c < 11.0 and cz <= 22:
						raise_l3 = true
			if raise_l3 and cur_h < 3:
				tile_map.set_height(cx, cz, 3)
			elif raise_l2 and cur_h < 2:
				tile_map.set_height(cx, cz, 2)


static func _carve_lake_waters(tile_map: IsleTileMapScript, layout_idx: int) -> Array:
	var mouths: Array = []
	match layout_idx:
		0: # 松岚湖: Eastern alpine creek entering east cove + secluded woodland tarn in west glade
			_carve_river_segment(tile_map, Vector2(78, 22), Vector2(76, 48), 1.15)
			_carve_river_segment(tile_map, Vector2(76, 48), Vector2(82, 87), 1.25)
			mouths = [[82, 86]]
			for dz in range(-3, 4):
				for dx in range(-4, 5):
					if (float(dx * dx) / 14.0 + float(dz * dz) / 7.5) <= 1.0:
						var tx := 29 + dx
						var tz := 62 + dz
						if tile_map.get_ground(tx, tz) == IsleTileMapScript.Ground.GRASS and tile_map.get_height(tx, tz) == 1:
							tile_map.set_ground(tx, tz, IsleTileMapScript.Ground.POND)
		1: # 双溪湖: Twin winding mountain streams + central cross-brook framing a lush forest delta
			_carve_river_segment(tile_map, Vector2(31, 20), Vector2(34, 48), 1.15)
			_carve_river_segment(tile_map, Vector2(34, 48), Vector2(32, 86), 1.25)
			_carve_river_segment(tile_map, Vector2(81, 20), Vector2(78, 48), 1.15)
			_carve_river_segment(tile_map, Vector2(78, 48), Vector2(80, 86), 1.25)
			_carve_river_segment(tile_map, Vector2(34, 45), Vector2(78, 45), 1.10)
			mouths = [[32, 85], [80, 85]]
		2: # 枫林湖: High L2 alpine tarn cascading via waterfall down the central cliff into east lake cove
			for dz in range(-3, 4):
				for dx in range(-5, 6):
					if (float(dx * dx) / 22.0 + float(dz * dz) / 8.5) <= 1.0:
						var tx := 56 + dx
						var tz := 28 + dz
						if tile_map.get_ground(tx, tz) == IsleTileMapScript.Ground.GRASS and tile_map.get_height(tx, tz) == 2:
							tile_map.set_ground(tx, tz, IsleTileMapScript.Ground.POND)
			_carve_river_segment(tile_map, Vector2(56, 31), Vector2(68, 46), 1.15)
			_carve_river_segment(tile_map, Vector2(68, 46), Vector2(74, 85), 1.25)
			mouths = [[74, 84]]
		_: # 月湾湖: Western mountain brook pouring into the deep western crescent bay + eastern woodland spring
			_carve_river_segment(tile_map, Vector2(36, 22), Vector2(34, 48), 1.15)
			_carve_river_segment(tile_map, Vector2(34, 48), Vector2(33, 76), 1.25)
			mouths = [[33, 75]]
			for dz in range(-2, 3):
				for dx in range(-4, 5):
					if (float(dx * dx) / 13.0 + float(dz * dz) / 5.5) <= 1.0:
						var tx := 78 + dx
						var tz := 54 + dz
						if tile_map.get_ground(tx, tz) == IsleTileMapScript.Ground.GRASS and tile_map.get_height(tx, tz) == 1:
							tile_map.set_ground(tx, tz, IsleTileMapScript.Ground.POND)
	return _detect_river_mouths(tile_map, mouths)


static func _smooth_cliff_tiers(tile_map: IsleTileMapScript, preserve_lake_border: bool, budget: Budget) -> void:
	# Demoting h to h-1 never creates a new neighbor below h-1 within that pass.
	# Revisit tier 3 once after tier 2 has changed.
	var w := IsleTileMapScript.WIDTH
	var margin := 6 if preserve_lake_border else 1
	var heights := tile_map.height_arr
	for tier: int in [3, 2, 3]:
		for z in range(margin, IsleTileMapScript.HEIGHT - 1):
			if budget != null and not await budget.checkpoint():
				return
			for x in range(margin, w - margin):
				var i := z * w + x
				if heights[i] != tier:
					continue
				if heights[i + 1] < tier - 1 or heights[i - 1] < tier - 1 or heights[i + w] < tier - 1 or heights[i - w] < tier - 1:
					tile_map.set_height(x, z, tier - 1)


static func _detect_river_mouths(tile_map: IsleTileMapScript, fallback_mouths: Array) -> Array:
	## Dynamically detects genuine Ground.RIVER cells cardinally touching Ground.SEA and clusters each mouth.
	var W: int = IsleTileMapScript.WIDTH
	var H: int = IsleTileMapScript.HEIGHT
	var mouth_cells: Dictionary = {}
	var ground := tile_map.ground_arr
	for cz in range(1, H - 1):
		for cx in range(1, W - 1):
			var i := cz * W + cx
			if ground[i] != IsleTileMapScript.Ground.RIVER and ground[i] != IsleTileMapScript.Ground.WATERFALL:
				continue
			if ground[i + 1] == IsleTileMapScript.Ground.SEA or ground[i - 1] == IsleTileMapScript.Ground.SEA \
				or ground[i + W] == IsleTileMapScript.Ground.SEA or ground[i - W] == IsleTileMapScript.Ground.SEA:
				mouth_cells[Vector2i(cx, cz)] = true
	if mouth_cells.is_empty():
		return fallback_mouths
	var visited: Dictionary = {}
	var out: Array = []
	var keys: Array = mouth_cells.keys()
	keys.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.x < b.x if a.x != b.x else a.y < b.y)
	for seed_v in keys:
		var seed_c := seed_v as Vector2i
		if visited.has(seed_c):
			continue
		var cluster: Array[Vector2i] = []
		var q: Array[Vector2i] = [seed_c]
		visited[seed_c] = true
		var head := 0
		while head < q.size():
			var cur := q[head]
			head += 1
			cluster.append(cur)
			for dz in range(-2, 3):
				for dx in range(-2, 3):
					var nb := Vector2i(cur.x + dx, cur.y + dz)
					if mouth_cells.has(nb) and not visited.has(nb):
						visited[nb] = true
						q.append(nb)
		var sum_x := 0.0
		var sum_z := 0.0
		for mc in cluster:
			sum_x += float(mc.x)
			sum_z += float(mc.y)
		var avg_x := sum_x / float(cluster.size())
		var avg_z := sum_z / float(cluster.size())
		var best_c := cluster[0]
		var best_d := 1e9
		for mc in cluster:
			var d := Vector2(float(mc.x) - avg_x, float(mc.y) - avg_z).length_squared()
			if d < best_d:
				best_d = d
				best_c = mc
		out.append([best_c.x, best_c.y])
	return out if not out.is_empty() else fallback_mouths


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
	var brush: Array[Vector2i] = []
	var radius := ceili(half_w)
	for dz in range(-radius, radius + 1):
		for dx in range(-radius, radius + 1):
			if Vector2(dx, dz).length() <= half_w:
				brush.append(Vector2i(dx, dz))
	var prev := Vector2i(-1, -1)
	for i in range(steps + 1):
		var t := float(i) / float(steps)
		# Gentle organic S-bend meander so rivers curve like real ACNH islands instead of rigid straight lines
		var bend := sin(t * PI * 2.0) * meander_amp * sin(t * PI)
		var pt := p0.lerp(p1, t) + perp * bend
		var center := Vector2i(roundi(pt.x), roundi(pt.y))
		if center == prev:
			continue
		prev = center
		for d in brush:
			var tx := center.x + d.x
			var tz := center.y + d.y
			if IsleTileMapScript.in_bounds(tx, tz) and tile_map.get_ground(tx, tz) != IsleTileMapScript.Ground.SEA:
				var lv := tile_map.get_height(tx, tz)
				var is_edge_drop := lv >= 2 and (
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
			_carve_river_segment(tile_map, Vector2(36, 52), Vector2(4, 54), 1.25)
			mouths = [[78, 87], [6, 54]]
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
	return _detect_river_mouths(tile_map, mouths)


static func _is_starter_bridge_bank(tile_map: IsleTileMapScript, cx: int, cz: int) -> bool:
	if not IsleTileMapScript.in_bounds(cx, cz):
		return false
	if tile_map.is_boundary_ridge(cx, cz) or tile_map.is_gatehouse_cell(cx, cz) or tile_map.is_plaza_landmark_cell(cx, cz) or tile_map.is_plaza_curb_clearance_cell(cx, cz):
		return false
	if tile_map.is_bridge_cell(cx, cz) or not tile_map.get_ramp_at(cx, cz).is_empty():
		return false
	return tile_map.get_ground(cx, cz) == IsleTileMapScript.Ground.GRASS and tile_map.get_height(cx, cz) == 1


static func _is_starter_bridge_water(tile_map: IsleTileMapScript, cx: int, cz: int) -> bool:
	if not IsleTileMapScript.in_bounds(cx, cz) or tile_map.is_boundary_ridge(cx, cz):
		return false
	var g := tile_map.get_ground(cx, cz)
	return (g == IsleTileMapScript.Ground.RIVER or g == IsleTileMapScript.Ground.POND) and tile_map.get_height(cx, cz) == 1


static func _place_starter_bridge(tile_map: IsleTileMapScript, plaza_cx: int, plaza_cz: int, budget: Budget) -> void:
	## Finds the closest clean 2- or 3-tile freshwater crossing (span 4 or 5) near the plaza,
	## validating both bank rows and supporting vertical "south" crossings as fallback!
	var target := Vector2(float(plaza_cx + 3), float(plaza_cz + 2))
	var best_found := false
	var best_dir := "east"
	var best_span := 4
	var best_cx := 0
	var best_cz := 0
	var best_dist := 1e9

	# 1. Horizontal ("east") crossings for span in [4, 5] (2 or 3 water tiles between L1 grass banks)
	for span: int in [4, 5]:
		for cz in range(maxi(18, plaza_cz - 14), mini(IsleTileMapScript.HEIGHT - 14, plaza_cz + 22)):
			if budget != null and not await budget.checkpoint():
				return
			for cx in range(16, IsleTileMapScript.WIDTH - 16 - span):
				if not _is_starter_bridge_water(tile_map, cx + 1, cz):
					continue
				if not (_is_starter_bridge_bank(tile_map, cx, cz) and _is_starter_bridge_bank(tile_map, cx, cz + 1)):
					continue
				var ex := cx + span - 1
				if not (_is_starter_bridge_bank(tile_map, ex, cz) and _is_starter_bridge_bank(tile_map, ex, cz + 1)):
					continue
				var water_ok := true
				for wi in range(1, span - 1):
					if not (_is_starter_bridge_water(tile_map, cx + wi, cz) and _is_starter_bridge_water(tile_map, cx + wi, cz + 1)):
						water_ok = false
						break
				if not water_ok:
					continue
				var d := Vector2(float(cx) + float(span) * 0.5, float(cz) + 0.5).distance_to(target)
				if d < best_dist:
					best_dist = d
					best_found = true
					best_dir = "east"
					best_span = span - 2
					best_cx = cx + 1
					best_cz = cz
	if best_found:
		tile_map.add_bridge("bridge_starter_01", best_cx, best_cz, best_dir, best_span, "log_bridge")
		return

	# 2. Vertical ("south") crossings as fallback for E-W flowing creeks
	for span: int in [4, 5]:
		for cz in range(maxi(18, plaza_cz - 18), mini(IsleTileMapScript.HEIGHT - 14 - span, plaza_cz + 20)):
			if budget != null and not await budget.checkpoint():
				return
			for cx in range(16, IsleTileMapScript.WIDTH - 18):
				if not _is_starter_bridge_water(tile_map, cx, cz + 1):
					continue
				if not (_is_starter_bridge_bank(tile_map, cx, cz) and _is_starter_bridge_bank(tile_map, cx + 1, cz)):
					continue
				var ez := cz + span - 1
				if not (_is_starter_bridge_bank(tile_map, cx, ez) and _is_starter_bridge_bank(tile_map, cx + 1, ez)):
					continue
				var water_ok := true
				for wi in range(1, span - 1):
					if not (_is_starter_bridge_water(tile_map, cx, cz + wi) and _is_starter_bridge_water(tile_map, cx + 1, cz + wi)):
						water_ok = false
						break
				if not water_ok:
					continue
				var d := Vector2(float(cx) + 0.5, float(cz) + float(span) * 0.5).distance_to(target)
				if d < best_dist:
					best_dist = d
					best_found = true
					best_dir = "south"
					best_span = span - 2
					best_cx = cx
					best_cz = cz + 1
	if best_found:
		tile_map.add_bridge("bridge_starter_01", best_cx, best_cz, best_dir, best_span, "log_bridge")


static func _populate_starter_nature(tile_map: IsleTileMapScript, rng: RandomNumberGenerator, plaza_cx: int, plaza_cz: int, lake: bool, budget: Budget) -> void:
	# 1. Place 6 natural mineral rocks spread cleanly across L1/L2 grass
	var rocks_placed := 0
	var attempts := 0
	while rocks_placed < 6 and attempts < 400:
		if budget != null and attempts % 16 == 0 and not await budget.checkpoint():
			return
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

	# 2. Place lush starter trees (layered pine-heavy alpine woods in Lake District vs balanced orchard on Island)
	var tree_seq := 0
	var tree_specs := [
		{"kind": "fruit_tree", "def_id": "tree_" + tile_map.native_fruit, "count": 34 if lake else 38, "z_min": 42, "z_max": 78},
		{"kind": "hardwood_tree", "def_id": "tree_hardwood", "count": 56 if lake else 36, "z_min": 28 if lake else 36, "z_max": 79},
		{"kind": "cedar_tree", "def_id": "tree_cedar", "count": 96 if lake else 26, "z_min": 10 if lake else 14, "z_max": 76 if lake else 42},
	]
	for spec in tree_specs:
		var placed := 0
		var tries := 0
		var want_cnt := int(spec["count"])
		while placed < want_cnt and tries < (1200 if lake else 900):
			if budget != null and tries % 16 == 0 and not await budget.checkpoint():
				return
			tries += 1
			var cx := rng.randi_range(10 if lake else 14, 100 if lake else 96)
			var cz := rng.randi_range(int(spec["z_min"]), int(spec["z_max"]))
			# Keep generous clear lawn around the 6x5 Plaza (no trees blocking Plaza view, Cabin or starter lawn!)
			if cx >= plaza_cx - 6 and cx <= plaza_cx + 11 and cz >= plaza_cz - 5 and cz <= plaza_cz + 10:
				continue
			if lake and abs(cx - 55) <= 6 and cz >= 78:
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

	# 2b. Lake District natural mossy tree stumps (anchor stump beetles & woodland mushroom foraging!)
	if lake:
		var stumps_placed := 0
		var st_tries := 0
		while stumps_placed < 7 and st_tries < 360:
			if budget != null and st_tries % 16 == 0 and not await budget.checkpoint():
				return
			st_tries += 1
			var sx := rng.randi_range(16, 94)
			var sz := rng.randi_range(24, 78)
			if sx >= plaza_cx - 6 and sx <= plaza_cx + 11 and sz >= plaza_cz - 5 and sz <= plaza_cz + 10:
				continue
			if abs(sx - 55) <= 6 and sz >= 78:
				continue
			if tile_map.get_ground(sx, sz) != IsleTileMapScript.Ground.GRASS:
				continue
			if not tile_map.can_place_footprint(sx - 1, sz - 1, 3, 3, false, false):
				continue
			stumps_placed += 1
			tile_map.add_placement({
				"id": "lake_stump_%02d" % stumps_placed,
				"def_id": "mossy_stump",
				"kind": "stump",
				"cx": sx,
				"cz": sz,
				"w": 1,
				"h": 1,
				"rot": 0,
				"blocking": true,
				"mossy": true,
			})
	else:
		# 2c. Ocean Island coastal beach coconut palms (defines unmistakable tropical beach silhouette vs Lake District!)
		var dock_c := tile_map.get_airport_tile()
		var palms_placed := 0
		var palm_tries := 0
		var palm_spots: Array[Vector2i] = []
		while palms_placed < 18 and palm_tries < 720:
			if budget != null and palm_tries % 16 == 0 and not await budget.checkpoint():
				return
			palm_tries += 1
			var px := rng.randi_range(8, 103)
			var pz := rng.randi_range(11, 87)
			if tile_map.get_ground(px, pz) != IsleTileMapScript.Ground.BEACH:
				continue
			if absi(px - dock_c.x) <= 7 and absi(pz - dock_c.y) <= 7:
				continue
			if tile_map.is_cell_blocked_by_placement(px, pz) or tile_map.is_gatehouse_cell(px, pz):
				continue
			# Keep palms nicely spaced (>= 6 tiles apart) and strictly on dry upper beach sand (not water edge)
			var clear_beach := true
			for d4: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				if tile_map.in_bounds(px + d4.x, pz + d4.y) and tile_map.is_water_cell(px + d4.x, pz + d4.y):
					clear_beach = false
					break
			if not clear_beach:
				continue
			for p_prev in palm_spots:
				if absi(p_prev.x - px) + absi(p_prev.y - pz) < 6:
					clear_beach = false
					break
			if not clear_beach:
				continue
			palms_placed += 1
			palm_spots.append(Vector2i(px, pz))
			tile_map.add_placement({
				"id": "island_palm_%02d" % palms_placed,
				"def_id": "tree_coconut",
				"kind": "palm_tree",
				"fruit_id": "fruit_coconut",
				"fruit_count": 3,
				"cx": px,
				"cz": pz,
				"w": 1,
				"h": 1,
				"rot": 0,
				"blocking": true,
				"meta": {
					"fruit_kind": "fruit_coconut",
					"fruit_count": 3,
					"chops_today": 0,
					"shaken_today": false,
					"growth_stage": 4,
				},
			})
	if lake:
		# Day-1 Lake District starter foraging scatter so lakeside woods feel alive from arrival!
		var starter_forage_ids := [
			"forage_pine_mushroom", "forage_chanterelle", "forage_moss_cap",
			"forage_pinecone", "forage_acorn", "forage_wild_berry",
			"forage_river_pebble", "forage_driftwood",
		]
		var forage_placed := 0
		var f_tries := 0
		while forage_placed < starter_forage_ids.size() and f_tries < 360:
			if budget != null and f_tries % 16 == 0 and not await budget.checkpoint():
				return
			f_tries += 1
			var iid_f: String = starter_forage_ids[forage_placed]
			var is_shore_f := iid_f in ["forage_river_pebble", "forage_driftwood"]
			var fx := rng.randi_range(16, 94)
			var fz := rng.randi_range(76, 86) if is_shore_f else rng.randi_range(24, 78)
			if abs(fx - (plaza_cx + 3)) < 5 and abs(fz - (plaza_cz + 2)) < 5:
				continue
			if tile_map.is_gatehouse_cell(fx, fz) or tile_map.get_path(fx, fz) != IsleTileMapScript.PathKind.NONE:
				continue
			var fg := tile_map.get_ground(fx, fz)
			if is_shore_f:
				if fg != IsleTileMapScript.Ground.ROCK_SHORE:
					continue
			else:
				if fg != IsleTileMapScript.Ground.GRASS:
					continue
			if not tile_map.get_any_placement_at(fx, fz).is_empty():
				continue
			forage_placed += 1
			tile_map.add_placement({
				"id": "lake_forage_init_%02d" % forage_placed,
				"kind": "lake_forage",
				"item_id": iid_f,
				"qty": 1,
				"cx": fx,
				"cz": fz,
				"w": 1,
				"h": 1,
				"blocking": false,
			})

	# 3. Place 36 non-blocking starter weeds & 48 native wildflowers on open grass
	for wi in range(36):
		var cx := rng.randi_range(14, 96)
		var cz := rng.randi_range(16, 80)
		if tile_map.get_ground(cx, cz) == IsleTileMapScript.Ground.GRASS \
			and tile_map.get_path(cx, cz) == IsleTileMapScript.PathKind.NONE \
			and not tile_map.is_boundary_ridge(cx, cz) \
			and not tile_map.is_gatehouse_cell(cx, cz) \
			and not tile_map.is_plaza_curb_clearance_cell(cx, cz) \
			and tile_map.get_any_placement_at(cx, cz).is_empty():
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
		if tile_map.get_ground(cx, cz) == IsleTileMapScript.Ground.GRASS \
			and tile_map.get_path(cx, cz) == IsleTileMapScript.PathKind.NONE \
			and not tile_map.is_boundary_ridge(cx, cz) \
			and not tile_map.is_gatehouse_cell(cx, cz) \
			and not tile_map.is_plaza_curb_clearance_cell(cx, cz) \
			and tile_map.get_any_placement_at(cx, cz).is_empty():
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

	# 4. Guaranteed Day-1 starter gatherables right around the Plaza (branches, pickable stones & weeds)
	# so new players can craft starter tools immediately without hunting across the whole map!
	var p_mid_x := plaza_cx + 3
	var p_mid_z := plaza_cz + 2
	var plaza_ring: Array[Vector2i] = []
	for dz in range(-9, 10):
		for dx in range(-9, 10):
			var tx := p_mid_x + dx
			var tz := p_mid_z + dz
			if not IsleTileMapScript.in_bounds(tx, tz):
				continue
			if tx >= plaza_cx - 1 and tx <= plaza_cx + 6 and tz >= plaza_cz - 1 and tz <= plaza_cz + 5:
				continue
			var d_man := absi(dx) + absi(dz)
			if d_man < 5 or d_man > 12:
				continue
			if tile_map.get_ground(tx, tz) != IsleTileMapScript.Ground.GRASS:
				continue
			if tile_map.get_height(tx, tz) != 1:
				continue
			if tile_map.get_path(tx, tz) != IsleTileMapScript.PathKind.NONE or tile_map.is_gatehouse_cell(tx, tz):
				continue
			if not tile_map.get_any_placement_at(tx, tz).is_empty():
				continue
			plaza_ring.append(Vector2i(tx, tz))
	# Deterministic shuffle using generator rng
	for si in range(plaza_ring.size() - 1, 0, -1):
		var sj := rng.randi_range(0, si)
		var tmp := plaza_ring[si]
		plaza_ring[si] = plaza_ring[sj]
		plaza_ring[sj] = tmp
	var starter_seq := 0
	var used_starter: Array[Vector2i] = []
	var spawn_starter := func(kind_s: String, item_s: String, target_n: int) -> void:
		var got := 0
		for cand in plaza_ring:
			if got >= target_n:
				break
			var too_close := false
			for u in used_starter:
				if absi(u.x - cand.x) + absi(u.y - cand.y) < 2:
					too_close = true
					break
			if too_close or tile_map.is_bridge_cell(cand.x, cand.y) or not tile_map.get_ramp_at(cand.x, cand.y).is_empty() or not tile_map.get_any_placement_at(cand.x, cand.y).is_empty():
				continue
			used_starter.append(cand)
			starter_seq += 1
			got += 1
			if kind_s == "weed":
				tile_map.add_placement({
					"id": "starter_weed_%02d" % starter_seq,
					"def_id": "clump_of_weeds",
					"kind": "weed",
					"cx": cand.x,
					"cz": cand.y,
					"w": 1,
					"h": 1,
					"rot": 0,
					"blocking": false,
					"meta": {"stage": 1},
				})
			else:
				tile_map.add_placement({
					"id": "starter_%s_%02d" % [item_s, starter_seq],
					"kind": "ground_item",
					"item_id": item_s,
					"qty": 1,
					"cx": cand.x,
					"cz": cand.y,
					"w": 1,
					"h": 1,
					"blocking": false,
				})
	spawn_starter.call("ground_item", "tree_branch", 6)
	spawn_starter.call("ground_item", "stone", 5)
	spawn_starter.call("weed", "clump_of_weeds", 4)

	# 4b. Scatter 3 extra loose pickable stones right beside natural mineral boulders
	var rock_stone_seq := 0
	for pv_r in tile_map.placements.values():
		if rock_stone_seq >= 3:
			break
		if not (pv_r is Dictionary) or String((pv_r as Dictionary).get("kind", "")) != "rock":
			continue
		var rx := int((pv_r as Dictionary).get("cx", 0))
		var rz := int((pv_r as Dictionary).get("cz", 0))
		for off_r: Vector2i in [Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, 0), Vector2i(0, 1)]:
			var sx: int = rx + off_r.x
			var sz: int = rz + off_r.y
			if IsleTileMapScript.in_bounds(sx, sz) and tile_map.get_walkable_land(sx, sz) and tile_map.get_any_placement_at(sx, sz).is_empty():
				rock_stone_seq += 1
				tile_map.add_placement({
					"id": "rock_stone_%02d" % rock_stone_seq,
					"kind": "ground_item",
					"item_id": "stone",
					"qty": 1,
					"cx": sx,
					"cz": sz,
					"w": 1,
					"h": 1,
					"blocking": false,
				})
				break


const _MIGRATE_BUILDING_KINDS := [
	"player_tent",
	"player_house",
	"villager_house",
	"villager_tent",
	"villager_plot",
	"housing_plot",
	"campsite",
	"shop_t1",
	"shop_t2",
	"tailor_site",
	"tailor_shop",
	"cafe_cabin",
]

const _MIGRATE_USER_ITEM_KINDS := [
	"furniture",
	"fence",
	"crop",
	"money_tree",
	"money_tree_sapling",
	"star_shard",
	"gyroid_spot",
	"gyroid_buried_fragment",
	"message_bottle",
]

const _MIGRATE_WILD_CLEARABLE_KINDS := [
	"hardwood_tree",
	"cedar_tree",
	"fruit_tree",
	"palm_tree",
	"weed",
	"rock",
	"stump",
	"lake_forage",
	"flower",
	"shell",
	"ground_item",
]


static func _can_place_migrated_rect(
	tile_map: IsleTileMapScript,
	x0: int,
	z0: int,
	w: int,
	h: int,
	need_entrance: bool,
	protected_ids: Dictionary,
	allow_level2: bool
) -> bool:
	var pad_n := 1 if need_entrance else 0
	var pad_s := 2 if need_entrance else 0
	if not tile_map.in_bounds(x0 - pad_n, z0 - pad_n) or not tile_map.in_bounds(x0 + w - 1 + pad_n, z0 + h - 1 + pad_s):
		return false
	var ref_lv := tile_map.get_height(x0, z0)
	if ref_lv != 1 and (not allow_level2 or ref_lv != 2):
		return false
	for dz in range(h):
		for dx in range(w):
			var tx := x0 + dx
			var tz := z0 + dz
			if tile_map.get_ground(tx, tz) != IsleTileMapScript.Ground.GRASS:
				return false
			if tile_map.get_height(tx, tz) != ref_lv:
				return false
			if tile_map.is_boundary_ridge(tx, tz) or tile_map.is_plaza_landmark_cell(tx, tz) or tile_map.is_plaza_curb_clearance_cell(tx, tz):
				return false
			if tile_map.is_building_doorway_or_apron_cell(tx, tz):
				return false
			if tile_map.is_bridge_cell(tx, tz) or not tile_map.get_ramp_at(tx, tz).is_empty() or tile_map.is_gatehouse_cell(tx, tz):
				return false
			var occ := tile_map.get_any_placement_at(tx, tz)
			if not occ.is_empty():
				var oid := String(occ.get("id", ""))
				var okind := String(occ.get("kind", ""))
				if protected_ids.has(oid) or not (okind in _MIGRATE_WILD_CLEARABLE_KINDS):
					return false
	if need_entrance:
		for dx in range(-1, w + 1):
			var ex := x0 + dx
			var ez := z0 + h
			if not tile_map.in_bounds(ex, ez):
				return false
			if dx >= 0 and dx < w:
				if tile_map.get_ground(ex, ez) != IsleTileMapScript.Ground.GRASS or tile_map.get_height(ex, ez) != ref_lv:
					return false
				if tile_map.is_boundary_ridge(ex, ez) or tile_map.is_plaza_landmark_cell(ex, ez) or tile_map.is_plaza_curb_clearance_cell(ex, ez):
					return false
				if tile_map.is_building_doorway_or_apron_cell(ex, ez):
					return false
				if tile_map.is_bridge_cell(ex, ez) or not tile_map.get_ramp_at(ex, ez).is_empty() or tile_map.is_gatehouse_cell(ex, ez):
					return false
				var eocc := tile_map.get_any_placement_at(ex, ez)
				if not eocc.is_empty():
					var eoid := String(eocc.get("id", ""))
					var eok := String(eocc.get("kind", ""))
					if protected_ids.has(eoid) or (bool(eocc.get("blocking", false)) and not (eok in _MIGRATE_WILD_CLEARABLE_KINDS)):
						return false
	return true


static func _clear_wild_around_migrated(tile_map: IsleTileMapScript, x0: int, z0: int, w: int, h: int, need_entrance: bool, protected_ids: Dictionary) -> void:
	var pad_x := 1 if need_entrance else 0
	var pad_top := 1 if need_entrance else 0
	var pad_bot := 2 if need_entrance else 0
	var rm_ids: Dictionary = {}
	for dz in range(-pad_top, h + pad_bot):
		for dx in range(-pad_x, w + pad_x):
			var tx := x0 + dx
			var tz := z0 + dz
			if not tile_map.in_bounds(tx, tz):
				continue
			for p_v in [tile_map.get_placement_at(tx, tz), tile_map.get_ground_placement_at(tx, tz)]:
				if p_v is Dictionary and not (p_v as Dictionary).is_empty():
					var pd := p_v as Dictionary
					var pid := String(pd.get("id", ""))
					var pk := String(pd.get("kind", ""))
					if not pid.is_empty() and not protected_ids.has(pid) and (pk in _MIGRATE_WILD_CLEARABLE_KINDS):
						rm_ids[pid] = true
	for rpid in rm_ids.keys():
		tile_map.remove_placement(String(rpid))


static func _build_migration_valid_mask(tile_map: IsleTileMapScript, allow_level2: bool) -> PackedByteArray:
	var mask := PackedByteArray()
	mask.resize(IsleTileMapScript.CELL_COUNT)
	mask.fill(0)
	var W: int = IsleTileMapScript.WIDTH
	var H: int = IsleTileMapScript.HEIGHT
	for cz in range(H):
		for cx in range(W):
			if tile_map.get_ground(cx, cz) != IsleTileMapScript.Ground.GRASS:
				continue
			var lv := tile_map.get_height(cx, cz)
			if lv != 1 and (not allow_level2 or lv != 2):
				continue
			if tile_map.is_boundary_ridge(cx, cz) or tile_map.is_plaza_landmark_cell(cx, cz) or tile_map.is_plaza_curb_clearance_cell(cx, cz):
				continue
			if tile_map.is_bridge_cell(cx, cz) or not tile_map.get_ramp_at(cx, cz).is_empty() or tile_map.is_gatehouse_cell(cx, cz):
				continue
			mask[cz * W + cx] = 1
	return mask


static func _find_migration_site(
	tile_map: IsleTileMapScript,
	orig_cx: int,
	orig_cz: int,
	w: int,
	h: int,
	need_entrance: bool,
	protected_ids: Dictionary,
	mask_l1: PackedByteArray = PackedByteArray(),
	mask_l2: PackedByteArray = PackedByteArray()
) -> Vector2i:
	var anchors: Array[Vector2i] = [Vector2i(orig_cx, orig_cz)]
	var po := tile_map.get_plaza_origin()
	anchors.append(Vector2i(po.x, po.y + 8))
	anchors.append(Vector2i(po.x - 10, po.y))
	anchors.append(Vector2i(po.x + 12, po.y))
	var W: int = IsleTileMapScript.WIDTH
	var H: int = IsleTileMapScript.HEIGHT
	var has_masks := (mask_l1.size() == IsleTileMapScript.CELL_COUNT and mask_l2.size() == IsleTileMapScript.CELL_COUNT)
	for allow_l2 in [false, true]:
		var cur_mask := mask_l2 if allow_l2 else mask_l1
		for ai in range(anchors.size()):
			var base: Vector2i = anchors[ai]
			var max_r := 32 if ai == 0 else 20
			for rad in range(0, max_r + 1):
				for dz in range(-rad, rad + 1):
					var cz := base.y + dz
					if cz < 0 or cz >= H:
						continue
					for dx in range(-rad, rad + 1):
						if rad > 0 and absi(dx) != rad and absi(dz) != rad:
							continue
						var cx := base.x + dx
						if cx < 0 or cx >= W:
							continue
						if has_masks and cur_mask[cz * W + cx] == 0:
							continue
						if _can_place_migrated_rect(tile_map, cx, cz, w, h, need_entrance, protected_ids, allow_l2):
							return Vector2i(cx, cz)
	return Vector2i(-1, -1)


static func migrate_legacy_lake_terrain(tile_map: IsleTileMapScript, world_seed: int, refs: Dictionary = {}) -> Dictionary:
	## Atomically upgrades a pre-v2 Lake District save (missing landmarks["lake_gen_v2"]) to the
	## redesigned v2 alpine lake terrain on a staging IsleTileMap before swapping, preserving all
	## buildings, villager plots, partner plaza state, construction sites, doorways & outdoor items.
	if tile_map == null or not tile_map.is_lake():
		return {"ok": true, "upgraded": false}
	if bool(tile_map.landmarks.get("lake_gen_v2", false)):
		return {"ok": true, "upgraded": false}

	var saved_layout := tile_map.layout_id
	var saved_hemi := tile_map.hemisphere
	var saved_name := tile_map.island_name
	var saved_fruit := tile_map.native_fruit
	var saved_flower := tile_map.native_flower
	var orig_landmarks := tile_map.landmarks.duplicate(true)

	var building_recs: Array[Dictionary] = []
	var construction_recs: Array[Dictionary] = []
	var item_recs: Array[Dictionary] = []
	var pkeys: Array[String] = []
	for pk in tile_map.placements.keys():
		pkeys.append(String(pk))
	pkeys.sort()

	for pk_s in pkeys:
		var pv: Variant = tile_map.placements.get(pk_s, null)
		if not (pv is Dictionary):
			continue
		var rec := (pv as Dictionary).duplicate(true)
		var kind := String(rec.get("kind", ""))
		if kind == "construction_site":
			construction_recs.append(rec)
		elif kind in _MIGRATE_BUILDING_KINDS:
			building_recs.append(rec)
		elif kind in _MIGRATE_USER_ITEM_KINDS:
			item_recs.append(rec)
		elif kind == "flower":
			var f_iid := String(rec.get("item_id", ""))
			var f_md: Dictionary = rec.get("meta", {}) as Dictionary if (rec.get("meta") is Dictionary) else {}
			var f_col := String(f_md.get("color", ""))
			if f_iid == "flower_lily_of_valley" or not pk_s.begins_with("flower_") or (f_col in ["blue", "gold", "purple", "black", "pink", "green"]):
				item_recs.append(rec)
		elif kind == "ground_item" and bool(rec.get("player_dropped", false)):
			item_recs.append(rec)

	# Build & validate ENTIRE migrated map on an isolated temp IsleTileMap before mutating live state!
	var tmp_map := IsleTileMapScript.new()
	generate_island(tmp_map, world_seed, saved_layout, saved_hemi, saved_name, true)
	tmp_map.native_fruit = saved_fruit
	tmp_map.native_flower = saved_flower
	# Preserve partner-mode open plaza landmarks across v2 upgrade
	if orig_landmarks.has("open_plaza_center"):
		tmp_map.landmarks["open_plaza_center"] = bool(orig_landmarks["open_plaza_center"])
	if orig_landmarks.has("plaza_props_movable"):
		tmp_map.landmarks["plaza_props_movable"] = bool(orig_landmarks["plaza_props_movable"])

	var mask_l1 := _build_migration_valid_mask(tmp_map, false)
	var mask_l2 := _build_migration_valid_mask(tmp_map, true)

	var protected_ids: Dictionary = {}
	var pending_ref_updates: Array[Dictionary] = []
	var b_migrated := 0
	var i_migrated := 0

	for rec in building_recs:
		var rid := String(rec.get("id", ""))
		var kind := String(rec.get("kind", ""))
		var old_cx := int(rec.get("cx", 50))
		var old_cz := int(rec.get("cz", 54))
		var w := maxi(1, int(rec.get("w", 3)))
		var h := maxi(1, int(rec.get("h", 3)))
		var site := Vector2i(-1, -1)
		var placed_on_plaza := false
		if bool(rec.get("on_plaza", false)) and bool(tmp_map.landmarks.get("open_plaza_center", false)):
			var pc := tmp_map.get_plaza_cabin_cell()
			if tmp_map.can_place_footprint(pc.x, pc.y, w, h, false, false, "", true):
				site = pc
				placed_on_plaza = true
		if site.x < 0:
			if bool(rec.get("on_plaza", false)):
				rec["on_plaza"] = false
			site = _find_migration_site(tmp_map, old_cx, old_cz, w, h, true, protected_ids, mask_l1, mask_l2)
		if site.x < 0:
			return {"ok": false, "reason": "lake_v2_no_site_for_%s" % rid}
		if not placed_on_plaza:
			_clear_wild_around_migrated(tmp_map, site.x, site.y, w, h, true, protected_ids)
		rec["cx"] = site.x
		rec["cz"] = site.y
		if not tmp_map.add_placement(rec):
			return {"ok": false, "reason": "lake_v2_place_failed_%s" % rid}
		protected_ids[rid] = true
		b_migrated += 1

		# Record deferred module coordinate syncs (applied ONLY after atomic swap succeeds!)
		pending_ref_updates.append({
			"kind": kind,
			"site": site,
			"npc_id": String(rec.get("npc_id", "")),
			"plot_id": String(rec.get("plot_id", "")),
		})
		if kind == "shop_t1" or kind == "shop_t2":
			tmp_map.landmarks["shop_cell"] = [site.x, site.y]
		elif kind == "tailor_site" or kind == "tailor_shop":
			tmp_map.landmarks["tailor_cell"] = [site.x, site.y]
		elif kind == "cafe_cabin":
			tmp_map.landmarks["cafe_cell"] = [site.x, site.y]

	# Preserve active construction_site markers atomically (NEVER scatter 1x1 reserve markers onto random grass!)
	var construction_ref: Variant = refs.get("construction", null)
	var pending_construction_update: Dictionary = {}
	if not construction_recs.is_empty():
		var all_orig_fit := true
		for crec in construction_recs:
			var ccx := int(crec.get("cx", -1))
			var ccz := int(crec.get("cz", -1))
			if not tmp_map.in_bounds(ccx, ccz):
				all_orig_fit = false
				break
			var occ_c := tmp_map.get_any_placement_at(ccx, ccz)
			if not occ_c.is_empty():
				var oc_id := String(occ_c.get("id", ""))
				var oc_k := String(occ_c.get("kind", ""))
				if protected_ids.has(oc_id) or not (oc_k in _MIGRATE_WILD_CLEARABLE_KINDS):
					all_orig_fit = false
					break
		var site_geom_ok := all_orig_fit
		if site_geom_ok and construction_ref != null and construction_ref.get("active_project") is Dictionary:
			var ap_chk: Dictionary = construction_ref.get("active_project") as Dictionary
			if not ap_chk.is_empty():
				var pkind := String(ap_chk.get("kind", "bridge"))
				if pkind == "bridge" and construction_ref.has_method("validate_bridge_site"):
					var vbr: Dictionary = construction_ref.call("validate_bridge_site", tmp_map, int(ap_chk.get("cx", 0)), int(ap_chk.get("cz", 0)), String(ap_chk.get("dir", "east")), int(ap_chk.get("span", 3))) as Dictionary
					site_geom_ok = bool(vbr.get("ok", false))
				elif pkind != "bridge" and construction_ref.has_method("validate_incline_site"):
					var vin: Dictionary = construction_ref.call("validate_incline_site", tmp_map, int(ap_chk.get("cx", 0)), int(ap_chk.get("cz", 0)), String(ap_chk.get("dir", "north"))) as Dictionary
					site_geom_ok = bool(vin.get("ok", false))
		if site_geom_ok:
			for crec in construction_recs:
				var cid := String(crec.get("id", ""))
				var ccx := int(crec.get("cx", 0))
				var ccz := int(crec.get("cz", 0))
				_clear_wild_around_migrated(tmp_map, ccx, ccz, 1, 1, false, protected_ids)
				if tmp_map.add_placement(crec):
					protected_ids[cid] = true
		elif construction_ref != null and construction_ref.get("active_project") is Dictionary:
			var ap: Dictionary = (construction_ref.get("active_project") as Dictionary).duplicate(true)
			if not ap.is_empty():
				var pkind := String(ap.get("kind", "bridge"))
				var pstyle := String(ap.get("style", "log_bridge"))
				var proj_id := String(ap.get("id", "proj_migrated"))
				var new_site: Dictionary = {}
				if pkind == "bridge" and construction_ref.has_method("auto_find_bridge_site"):
					new_site = construction_ref.call("auto_find_bridge_site", tmp_map) as Dictionary
				elif pkind != "bridge" and construction_ref.has_method("auto_find_incline_site"):
					new_site = construction_ref.call("auto_find_incline_site", tmp_map) as Dictionary
				if bool(new_site.get("ok", false)):
					var ncx := int(new_site.get("cx", 0))
					var ncz := int(new_site.get("cz", 0))
					var ndir := String(new_site.get("dir", "east"))
					var nspan := int(new_site.get("span", 2))
					var new_cells: Array[Vector2i] = []
					if pkind == "bridge":
						var vbr2: Dictionary = construction_ref.call("validate_bridge_site", tmp_map, ncx, ncz, ndir, nspan) as Dictionary
						if bool(vbr2.get("ok", false)):
							for ac_v in (vbr2.get("anchors", []) as Array):
								new_cells.append(ac_v as Vector2i)
							for sc_v in (vbr2.get("span_cells", []) as Array):
								new_cells.append(sc_v as Vector2i)
					else:
						var vin2: Dictionary = construction_ref.call("validate_incline_site", tmp_map, ncx, ncz, ndir) as Dictionary
						if bool(vin2.get("ok", false)):
							for rc_v in (vin2.get("cells", []) as Array):
								new_cells.append(rc_v as Vector2i)
					if not new_cells.is_empty():
						var new_pids: Array[String] = []
						var site_pid0 := "site_%s" % proj_id
						for ci_n in range(new_cells.size()):
							var nc := new_cells[ci_n]
							_clear_wild_around_migrated(tmp_map, nc.x, nc.y, 1, 1, false, protected_ids)
							var mpid := site_pid0 if ci_n == 0 else ("%s_r%d" % [site_pid0, ci_n])
							var mrec := {
								"id": mpid,
								"kind": "construction_site",
								"project_id": proj_id,
								"project_kind": pkind,
								"style": pstyle,
								"cx": nc.x,
								"cz": nc.y,
								"w": 1,
								"h": 1,
								"blocking": true,
							}
							if ci_n > 0:
								mrec["reserve_marker"] = true
							if tmp_map.add_placement(mrec):
								protected_ids[mpid] = true
								new_pids.append(mpid)
						if new_pids.size() == new_cells.size():
							ap["cx"] = ncx
							ap["cz"] = ncz
							ap["dir"] = ndir
							ap["span"] = nspan
							ap["site_pid"] = site_pid0
							ap["site_pids"] = new_pids
							ap["post_cell"] = [new_cells[0].x, new_cells[0].y]
							pending_construction_update = {"action": "reanchor", "project": ap}
						else:
							for cp_id in new_pids:
								tmp_map.remove_placement(cp_id)
							pending_construction_update = {"action": "cancel", "refund": int(ap.get("donated", 0))}
					else:
						pending_construction_update = {"action": "cancel", "refund": int(ap.get("donated", 0))}
				else:
					pending_construction_update = {"action": "cancel", "refund": int(ap.get("donated", 0))}

	for rec_i in item_recs:
		var iid := String(rec_i.get("id", ""))
		var old_x := int(rec_i.get("cx", 50))
		var old_z := int(rec_i.get("cz", 54))
		var iw := maxi(1, int(rec_i.get("w", 1)))
		var ih := maxi(1, int(rec_i.get("h", 1)))
		var isite := _find_migration_site(tmp_map, old_x, old_z, iw, ih, false, protected_ids, mask_l1, mask_l2)
		if isite.x < 0:
			continue
		_clear_wild_around_migrated(tmp_map, isite.x, isite.y, iw, ih, false, protected_ids)
		rec_i["cx"] = isite.x
		rec_i["cz"] = isite.y
		if tmp_map.add_placement(rec_i):
			protected_ids[iid] = true
			i_migrated += 1

	var tm_errs := tmp_map.validate_state()
	if not tm_errs.is_empty():
		return {"ok": false, "reason": "lake_v2_invalid_state_%s" % tm_errs[0]}

	# Atomic commit: swap staged map state into live tile_map and sync refs ONLY after full validation!
	tile_map.import_state(tmp_map.export_state())

	var onboarding: Variant = refs.get("onboarding", null)
	var villagers: Variant = refs.get("villagers", null)
	var shop: Variant = refs.get("shop", null)
	var tailor: Variant = refs.get("tailor", null)
	var cafe: Variant = refs.get("cafe", null)
	var wallet: Variant = refs.get("wallet", null)
	for upd in pending_ref_updates:
		var u_kind := String(upd["kind"])
		var u_site: Vector2i = upd["site"] as Vector2i
		if (u_kind == "player_tent" or u_kind == "player_house") and onboarding != null:
			onboarding.player_tent_cell = u_site
		elif (u_kind == "villager_house" or u_kind == "villager_tent") and villagers != null:
			var vid := String(upd["npc_id"])
			if not vid.is_empty() and villagers.roster.has(vid):
				var rv: Dictionary = villagers.roster[vid] as Dictionary
				rv["house_cell"] = [u_site.x, u_site.y]
				var pid_v := String(rv.get("plot_id", ""))
				if not pid_v.is_empty() and villagers.plots.has(pid_v):
					var pd_v: Dictionary = villagers.plots[pid_v] as Dictionary
					pd_v["cx"] = u_site.x
					pd_v["cz"] = u_site.y
		elif (u_kind == "housing_plot" or u_kind == "villager_plot") and villagers != null:
			var plot_id := String(upd["plot_id"])
			if not plot_id.is_empty() and villagers.plots.has(plot_id):
				var pd_p: Dictionary = villagers.plots[plot_id] as Dictionary
				pd_p["cx"] = u_site.x
				pd_p["cz"] = u_site.y
		elif u_kind == "campsite" and villagers != null:
			villagers.campsite["cx"] = u_site.x
			villagers.campsite["cz"] = u_site.y
		elif (u_kind == "shop_t1" or u_kind == "shop_t2") and shop != null:
			shop.building_cell = u_site
		elif (u_kind == "tailor_site" or u_kind == "tailor_shop") and tailor != null:
			tailor.site_cell = u_site
		elif u_kind == "cafe_cabin" and cafe != null:
			cafe.building_cell = u_site

	if construction_ref != null and not pending_construction_update.is_empty():
		var act_c := String(pending_construction_update.get("action", ""))
		if act_c == "reanchor":
			construction_ref.active_project = (pending_construction_update["project"] as Dictionary).duplicate(true)
		elif act_c == "cancel":
			var refund := int(pending_construction_update.get("refund", 0))
			if refund > 0 and wallet != null and wallet.has_method("add_abd_bells"):
				wallet.call("add_abd_bells", refund)
			construction_ref.active_project = {}

	return {"ok": true, "upgraded": true, "buildings_migrated": b_migrated, "items_migrated": i_migrated}
