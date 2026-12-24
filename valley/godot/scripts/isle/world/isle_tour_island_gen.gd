extends RefCounted
class_name IsleTourIslandGen
## Procedural Home-Grade ACNH Mystery Island Tour generator.
## Builds a completely standalone ephemeral IsleTileMap (NEVER touches main island!)
## across 6 rich archetypes: sister_fruit, bamboo_grove, money_rock_isle,
## tarantula_atoll, coastal_reef_isle, pine_mist_lake_isle.
##
## Features:
## - Independent 50/50 deterministic "island" (海岛) vs "lake" (湖区) biome roll
##   (coastal_reef_isle is strictly "island"; pine_mist_lake_isle is strictly "lake")
## - Organic curved coastlines/lakeshores with bays, coves & headlands (zero rectangular box!)
## - Multi-tier L2 & L3 scenic plateaus (guaranteed ±1 hoppable cliff steps!)
## - Winding meandering rivers, cliff waterfalls, freshwater ponds & rustic bridges
## - Guaranteed dry dock staging (spawn_cell, partner_cell, campfire, functional DIY workbench)
## - Clean open-water dock apron supporting BOTH Seaplane & Grand Lake Ferry Boat

const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleRngScript = preload("res://scripts/isle/core/isle_rng.gd")

const FLOWERS := ["cosmos", "tulip", "rose", "lily", "hyacinth", "pansy", "mum", "windflower"]
const ALL_FRUITS := ["fruit_apple", "fruit_orange", "fruit_peach", "fruit_pear", "fruit_cherry"]
const REEF_SHELLS := ["shell_conch", "shell_coral", "shell_sand_dollar", "shell_cowrie", "shell_venus_comb", "shell_giant_clam"]
const LAKE_FORAGE := [
	"forage_pine_mushroom", "forage_chanterelle", "forage_moss_cap",
	"forage_wild_berry", "forage_pinecone", "forage_acorn",
	"forage_driftwood", "forage_river_pebble",
]
const BOTTLE_RECIPES := ["diy_stone_table", "diy_wooden_stool", "diy_log_bench", "diy_campfire_pot", "diy_garden_lantern"]
const DAILY_PHENOMENA: Array[String] = ["rain", "meteor", "rare_flora", "fog"]
const RARE_FLORA_COLORS: Array[String] = ["pink", "blue", "purple", "orange"]
const PHENOMENON_DEFS: Dictionary = {
	"none": {
		"id": "none",
		"label_zh": "晴朗常规",
		"desc_zh": "风和日丽，适合自由采集、垂钓与寻宝。",
		"icon": "sun",
		"weather_override": "",
		"flower_boost": false,
		"meteor_shower": false,
		"fog_mix": 0.0,
	},
	"rain": {
		"id": "rain",
		"label_zh": "细雨丰润",
		"desc_zh": "细雨轻洒秘境，雨栖昆虫与大型鱼影格外活跃。",
		"icon": "rain",
		"weather_override": "rain",
		"flower_boost": false,
		"meteor_shower": false,
		"fog_mix": 0.22,
	},
	"meteor": {
		"id": "meteor",
		"label_zh": "星雨秘夜",
		"desc_zh": "澄澈星幕不时掠过流星，沿岸易遇星屑与夜行虫。",
		"icon": "meteor",
		"weather_override": "meteor",
		"flower_boost": false,
		"meteor_shower": true,
		"fog_mix": 0.0,
	},
	"rare_flora": {
		"id": "rare_flora",
		"label_zh": "珍稀花簇",
		"desc_zh": "山谷盛放罕见花色群落，喜花蝴蝶成群翩跹。",
		"icon": "sakura",
		"weather_override": "",
		"flower_boost": true,
		"meteor_shower": false,
		"fog_mix": 0.0,
	},
	"fog": {
		"id": "fog",
		"label_zh": "晨岚轻雾",
		"desc_zh": "轻岚浮于林岸水面，冷水性鱼类与林间菌菇更丰茂。",
		"icon": "water",
		"weather_override": "fog",
		"flower_boost": false,
		"meteor_shower": false,
		"fog_mix": 0.68,
	},
}


static func normalize_phenomenon(phenomenon: String) -> String:
	var p := phenomenon.strip_edges().to_lower()
	return p if PHENOMENON_DEFS.has(p) else "none"


static func get_phenomenon_def(phenomenon: String) -> Dictionary:
	var p := normalize_phenomenon(phenomenon)
	return (PHENOMENON_DEFS[p] as Dictionary).duplicate(true)


static func archetype_display_name(aid: String, is_lake_tour: bool = false) -> String:
	return _archetype_name(aid, is_lake_tour)


static func resolve_tour_biome(archetype_id: String, tour_seed: int, tour_seq: int = 1, force_biome: String = "") -> String:
	## Deterministic Mystery Island biome selector, independent of Home biome.
	if archetype_id == "coastal_reef_isle":
		return "island"
	if archetype_id == "pine_mist_lake_isle" or archetype_id == "alpine_lake_isle":
		return "lake"
	var fb := force_biome.strip_edges().to_lower()
	if fb == "island" or fb == "lake":
		return fb
	var brng := IsleRngScript.for_stream(tour_seed, "mystery_tour_biome_%s" % archetype_id, maxi(1, tour_seq) * 53 + 17)
	return "lake" if brng.randi_range(0, 1) == 1 else "island"


static func generate_tour_island(
	archetype_id: String,
	tour_seed: int,
	native_fruit: String,
	recruit_vid: String = "",
	tour_seq: int = 1,
	force_biome: String = "",
	phenomenon: String = ""
) -> Dictionary:
	var tm := IsleTileMapScript.new()
	tm.clear()
	tm.begin_bulk_edit()

	var biome := resolve_tour_biome(archetype_id, tour_seed, tour_seq, force_biome)
	var is_lake_tour := (biome == "lake")
	var phen := normalize_phenomenon(phenomenon)
	var phen_def := get_phenomenon_def(phen)
	tm.island_name = _archetype_name(archetype_id, is_lake_tour)

	var rng := IsleRngScript.for_stream(tour_seed, "mystery_tour_%s" % archetype_id, maxi(1, tour_seq))
	var flower_species: String = FLOWERS[rng.randi_range(0, FLOWERS.size() - 1)]
	tm.native_flower = flower_species

	var norm_native := native_fruit if native_fruit.begins_with("fruit_") else ("fruit_" + native_fruit)
	var sisters: Array[String] = []
	for fr in ALL_FRUITS:
		if fr != norm_native:
			sisters.append(fr)
	var tour_fruit: String = sisters[rng.randi_range(0, sisters.size() - 1)]
	tm.native_fruit = tour_fruit.trim_prefix("fruit_")

	# Island center & south dock anchor inside standard 112x96 grid (~58x48 organic landmass)
	var mid_x := 56.0
	var mid_z := 48.0
	var dock_c := Vector2i(56, 70)

	# Organic shape harmonics (seeded per trip for distinct silhouettes every tour!)
	var ph1 := rng.randf_range(0.0, TAU)
	var ph2 := rng.randf_range(0.0, TAU)
	var ph3 := rng.randf_range(0.0, TAU)
	var ph4 := rng.randf_range(0.0, TAU)
	var rx_base := 28.5 if archetype_id != "coastal_reef_isle" else 29.5
	var rz_base := 23.0 if archetype_id != "coastal_reef_isle" else 23.5
	var cove_side := -1.0 if (rng.randi_range(0, 1) == 0) else 1.0

	# 1. Sculpt organic curved coastline / lakeshore with natural bays, peninsulas & coves
	for cz in range(18, 78):
		for cx in range(20, 93):
			var dx := float(cx) - mid_x
			var dz := float(cz) - mid_z
			var ang := atan2(dz, dx)

			# Polar harmonic organic boundary modulation (smooth bays, promontories & coves)
			var harmonic := 1.0 \
				+ 0.085 * cos(2.0 * ang + ph1) \
				+ 0.068 * sin(3.0 * ang + ph2) \
				+ 0.045 * cos(4.0 * ang + ph3) \
				+ 0.032 * sin(5.0 * ang + ph4)
			var rx := rx_base * harmonic
			var rz := rz_base * harmonic
			var u := absf(dx) / maxf(rx, 8.0)
			var v := absf(dz) / maxf(rz, 8.0)
			# Rounded organic superellipse SDF (value <= 1.0 is land)
			var sdf := pow(pow(u, 2.35) + pow(v, 2.35), 1.0 / 2.35)

			# Smoothly shape the southern dock landing bay so the pier joins dry shore cleanly
			# while open water hugs both flanks of the pier (crucial for Seaplane & Lake Ferry Boat!).
			var dock_x_blend := exp(-pow((float(cx) - float(dock_c.x)) / 7.5, 2.0))
			if cz >= 62:
				var target_shore_z := 69.5 + sin(float(cx) * 0.22 + ph2) * 1.15
				var eff_shore_z := lerpf(target_shore_z, 69.8, dock_x_blend * 0.92)
				if float(cz) > eff_shore_z:
					if dock_x_blend > 0.16 or cz >= 71:
						sdf = maxf(sdf, 1.08)
				elif dock_x_blend > 0.28 and cz >= 64 and cz <= 69:
					sdf = minf(sdf, 0.86 + clampf((float(cz) - 65.5) * 0.032, 0.0, 0.13))

			if sdf > 1.0:
				tm.set_ground(cx, cz, IsleTileMapScript.Ground.SEA)
				tm.set_height(cx, cz, 0)
				continue

			# Perimeter shore band width (wider golden sand on island / coastal reef; mossy rock shore on lake!)
			var shore_wave := 0.025 * sin(ang * 4.0 + ph1)
			var shore_band := 0.145 if is_lake_tour else (0.245 if archetype_id == "coastal_reef_isle" else 0.175)
			if cz >= 67 and absi(cx - dock_c.x) <= 5:
				shore_band = maxf(shore_band, 0.18)

			if sdf > (1.0 - shore_band + shore_wave) or (cz >= 68 and absi(cx - dock_c.x) <= 5):
				if is_lake_tour:
					# Mossy rock bank alternating organically with grassy lakeside slopes (zero tropical sand!)
					var bank_n := sin(float(cx) * 0.29 + float(cz) * 0.21 + ph3)
					if sdf > 0.93 or bank_n > -0.25 or (cz >= 68 and absi(cx - dock_c.x) <= 5):
						tm.set_ground(cx, cz, IsleTileMapScript.Ground.ROCK_SHORE)
						tm.set_height(cx, cz, 0)
					else:
						tm.set_ground(cx, cz, IsleTileMapScript.Ground.GRASS)
						tm.set_height(cx, cz, 1)
				else:
					# Island biome: sandy beaches + northern rocky headlands (matching Home Island craft!)
					var is_north_headland := (cz <= 31 and absi(cx - 56) > 8 and sin(float(cx) * 0.26 + ph2) > -0.15)
					tm.set_ground(cx, cz, IsleTileMapScript.Ground.ROCK_SHORE if is_north_headland else IsleTileMapScript.Ground.BEACH)
					tm.set_height(cx, cz, 0)
			else:
				tm.set_ground(cx, cz, IsleTileMapScript.Ground.GRASS)
				tm.set_height(cx, cz, 1)

	# 2. Archetype-specific organic multi-tier cliffs (L2 & L3), rivers, waterfalls, ponds & reefs
	_sculpt_archetype_terrain(tm, archetype_id, is_lake_tour, cove_side, ph1, ph2, rng)

	# 3. Guarantee smooth ±1 cliff steps everywhere (no sheer L1->L3 drop-offs blocking exploration!)
	_smooth_cliff_tiers(tm)

	# 4. Carve clean south dock landing & open-water berth apron (supports BOTH Seaplane & Lake Ferry Boat!)
	_stamp_south_dock_and_apron(tm, dock_c, is_lake_tour)

	# 5. Place 1 rustic wooden bridge over a main lower river crossing on non-moat archetypes
	if archetype_id != "money_rock_isle":
		_place_tour_bridge(tm, dock_c)

	# 6. Define guaranteed clear dry staging cells around south dock & camp
	var spawn_cell := Vector2i(dock_c.x, dock_c.y - 2)      # (56, 68) right at pier landing!
	var partner_cell := Vector2i(dock_c.x - 2, dock_c.y - 2) # (54, 68) dry ground right beside dock!
	var camp_origin := Vector2i(dock_c.x - 2, dock_c.y - 7)  # (54, 63) -> campfire at (56, 65)
	var camp_fire_cell := Vector2i(camp_origin.x + 2, camp_origin.y + 2) # (56, 65)
	var diy_cell := Vector2i(dock_c.x + 3, dock_c.y - 5)     # (59, 65) dry land beside camp!

	# Ensure staging apron cells are strictly dry & level
	for sz in range(dock_c.y - 6, dock_c.y):
		for sx in range(dock_c.x - 4, dock_c.x + 5):
			if tm.is_water_cell(sx, sz):
				var is_shore_row := (sz >= dock_c.y - 2)
				tm.set_ground(sx, sz, (IsleTileMapScript.Ground.ROCK_SHORE if is_lake_tour else IsleTileMapScript.Ground.BEACH) if is_shore_row else IsleTileMapScript.Ground.GRASS)
				tm.set_height(sx, sz, 0 if is_shore_row else 1)
			elif tm.get_height(sx, sz) > 1:
				tm.set_height(sx, sz, 1)

	# Functional DIY Workbench right beside the dockside camp (uses BOTH item_id & def_id!)
	tm.add_placement({
		"id": "tour_diy_bench_%d" % tour_seq,
		"kind": "furniture",
		"item_id": "furn_diy_workbench",
		"def_id": "furn_diy_workbench",
		"cx": diy_cell.x,
		"cz": diy_cell.y,
		"w": 1,
		"h": 1,
		"rot": 0,
		"blocking": true,
	})

	# Ocean tour dockside loaner wetsuit/snorkel rack (W0-7 / G7 — NEVER placed on freshwater Lake tours!)
	var snorkel_rack_cell := Vector2i(-1, -1)
	if not is_lake_tour:
		snorkel_rack_cell = Vector2i(dock_c.x + 2, dock_c.y - 2) # (58, 68) dry beach east of dock landing!
		tm.add_placement({
			"id": "tour_snorkel_rack_%d" % tour_seq,
			"kind": "furniture",
			"item_id": "tour_snorkel_rack",
			"def_id": "tour_snorkel_rack",
			"cx": snorkel_rack_cell.x,
			"cz": snorkel_rack_cell.y,
			"w": 1,
			"h": 1,
			"rot": 0,
			"blocking": true,
			"meta": {"loaner_wetsuit_rack": true, "tour_only": true},
		})

	# Keep reserved staging cells (spawn, partner, snorkel_rack, campfire, diy, money_rock_isle M4 drop test cell (56,60)/(56,59)) clear!
	var reserved: Dictionary = {}
	for rz in range(dock_c.y - 6, dock_c.y + 4):
		for rx in range(dock_c.x - 4, dock_c.x + 5):
			reserved[Vector2i(rx, rz)] = true
	if archetype_id == "money_rock_isle":
		for mcz in range(58, 63):
			for mcx in range(54, 59):
				reserved[Vector2i(mcx, mcz)] = true

	# Compute BFS reachable dry grass cells from spawn_cell so recruit_cell is ALWAYS reachable!
	var reachable := _collect_reachable_cells(tm, spawn_cell)
	var recruit_cell := _pick_recruit_cell(tm, archetype_id, spawn_cell, camp_fire_cell, reachable, reserved)
	for rdz in range(-1, 2):
		for rdx in range(-1, 2):
			reserved[recruit_cell + Vector2i(rdx, rdz)] = true

	# 7. Populate rich Home-grade ecology matching the rolled biome & active phenomenon!
	var rock_ids := _place_rocks(tm, archetype_id, tour_seq, reserved, rng)
	_place_trees(tm, archetype_id, is_lake_tour, tour_fruit, norm_native, tour_seq, reserved, rng)
	_place_biome_shore_and_forage(tm, archetype_id, is_lake_tour, tour_seq, dock_c, reserved, rng, phen)
	_place_flowers_and_weeds(tm, flower_species, is_lake_tour, tour_seq, reserved, rng, phen)
	_place_message_bottle(tm, is_lake_tour, tour_seq, dock_c, reserved, rng)

	var lm: Dictionary = {
		"region": biome,
		"biome": biome,
		"tour_archetype": archetype_id,
		"phenomenon": phen,
		"allow_tour_swim": not is_lake_tour,
		"airport_tile": [dock_c.x, dock_c.y],
		"spawn_tile": [spawn_cell.x, spawn_cell.y],
		"partner_cell": [partner_cell.x, partner_cell.y],
		"tour_crate_cell": [partner_cell.x, partner_cell.y],
		"plaza_origin": [camp_origin.x, camp_origin.y],
		"recruit_cell": [recruit_cell.x, recruit_cell.y],
		"recruit_vid": recruit_vid,
	}
	if snorkel_rack_cell.x >= 0:
		lm["snorkel_rack_cell"] = [snorkel_rack_cell.x, snorkel_rack_cell.y]
	tm.landmarks = lm
	tm.end_bulk_edit()
	return {
		"tile_map": tm,
		"archetype_id": archetype_id,
		"biome": biome,
		"is_lake": is_lake_tour,
		"allow_tour_swim": not is_lake_tour,
		"phenomenon": phen,
		"phenomenon_info": phen_def,
		"name": tm.island_name,
		"tour_fruit": tour_fruit,
		"rock_ids": rock_ids,
		"spawn_cell": spawn_cell,
		"partner_cell": partner_cell,
		"tour_crate_cell": partner_cell,
		"snorkel_rack_cell": snorkel_rack_cell,
		"recruit_cell": recruit_cell,
		"recruit_vid": recruit_vid,
	}


static func _sculpt_archetype_terrain(
	tm: IsleTileMapScript,
	archetype_id: String,
	is_lake_tour: bool,
	cove_side: float,
	ph1: float,
	ph2: float,
	rng: IsleRngScript.StreamHandle
) -> void:
	match archetype_id:
		"pine_mist_lake_isle", "alpine_lake_isle":
			# Dramatic alpine northern horseshoe L2 plateau + twin L3 scenic pine peaks
			_raise_organic_plateau(tm, Vector2(56.0, 34.0), 18.0, 8.5, 2, ph1)
			_raise_organic_plateau(tm, Vector2(44.0, 31.0), 7.5, 4.5, 3, ph2)
			_raise_organic_plateau(tm, Vector2(68.0, 32.0), 7.2, 4.2, 3, ph1 + 1.2)
			_smooth_cliff_tiers(tm)
			# High alpine tarn on L2 cascading down waterfall into meandering brook & woodland pond!
			_carve_pond(tm, Vector2i(56, 33), 4.0, 2.8, 2)
			var mouth_x := 72.0 if cove_side > 0.0 else 40.0
			_carve_river_segment(tm, Vector2(56.0, 35.0), Vector2(56.0 + cove_side * 6.0, 48.0), 1.10, ph2)
			_carve_river_segment(tm, Vector2(56.0 + cove_side * 6.0, 48.0), Vector2(mouth_x, 70.0), 1.18, ph1)
			_carve_pond(tm, Vector2i(43 if cove_side > 0.0 else 69, 53), 4.4, 3.2, 1)

		"coastal_reef_isle":
			# Stepped tropical headland bluff (L2 + scenic L3 crown) on opposite flank from reef lagoon
			var bluff_x := 43.0 if cove_side > 0.0 else 69.0
			_raise_organic_plateau(tm, Vector2(bluff_x, 38.0), 14.5, 9.5, 2, ph1)
			_raise_organic_plateau(tm, Vector2(bluff_x, 37.5), 7.4, 4.8, 3, ph2)
			_smooth_cliff_tiers(tm)
			# Waterfall stream tumbling from headland into the warm tropical lagoon
			var reef_cx := 67.0 if cove_side > 0.0 else 45.0
			_carve_river_segment(tm, Vector2(bluff_x + cove_side * 4.0, 34.0), Vector2(56.0, 47.0), 1.08, ph1)
			_carve_river_segment(tm, Vector2(56.0, 47.0), Vector2(reef_cx, 54.0), 1.12, ph2)
			# Swimmable turquoise coral reef lagoon opening cleanly into the sea!
			for cz in range(44, 65):
				for cx in range(30, 82):
					var d_cov := Vector2((float(cx) - reef_cx) / 7.8, (float(cz) - 55.0) / 6.8).length()
					var channel_open := (cove_side > 0.0 and cx >= int(reef_cx) - 2 and cz >= 54 and cz <= 61) \
						or (cove_side < 0.0 and cx <= int(reef_cx) + 2 and cz >= 54 and cz <= 61)
					if d_cov < 1.0 or channel_open:
						if abs(cx - 56) > 5 or cz < 62:
							tm.set_ground(cx, cz, IsleTileMapScript.Ground.SEA)
							tm.set_height(cx, cz, 0)
			# Soften reef lagoon rim with bright golden beach sand
			for cz in range(42, 66):
				for cx in range(28, 84):
					if tm.get_ground(cx, cz) == IsleTileMapScript.Ground.GRASS and tm.get_height(cx, cz) == 1:
						var adj_sea := false
						for d4: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(2, 0), Vector2i(-2, 0), Vector2i(0, 2), Vector2i(0, -2)]:
							if tm.in_bounds(cx + d4.x, cz + d4.y) and tm.get_ground(cx + d4.x, cz + d4.y) == IsleTileMapScript.Ground.SEA:
								adj_sea = true; break
						if adj_sea:
							tm.set_ground(cx, cz, IsleTileMapScript.Ground.BEACH)
							tm.set_height(cx, cz, 0)

		"money_rock_isle":
			# Scenic northern L2/L3 twin bluffs feeding a graceful waterfall into the iconic treasure ring moat!
			_raise_organic_plateau(tm, Vector2(56.0, 31.0), 18.5, 6.2, 2, ph1)
			_raise_organic_plateau(tm, Vector2(46.0, 29.0), 6.5, 3.2, 3, ph2)
			_raise_organic_plateau(tm, Vector2(66.0, 29.0), 6.5, 3.2, 3, ph1 + 1.0)
			_smooth_cliff_tiers(tm)
			# Northern waterfall cascade feeding directly into the ring moat
			_carve_river_segment(tm, Vector2(56.0, 29.0), Vector2(56.0, 41.0), 1.05, ph2)
			# Curved organic treasure ring moat around central islet (50..62, 42..54) — cleanly 2 tiles wide (vaultable!)
			# Keeps (56, 60) & (56, 59) strictly clear dry grass south of the moat for M4 contract!
			for cz in range(38, 59):
				for cx in range(45, 68):
					var dx := (float(cx) - 56.0) / 8.2
					var dz := (float(cz) - 48.0) / 7.4
					var ang := atan2(dz, dx)
					var wobble := 1.0 + 0.06 * sin(ang * 3.0 + ph1)
					var d := Vector2(dx, dz).length() / wobble
					if d >= 0.78 and d <= 1.08:
						if tm.get_ground(cx, cz) == IsleTileMapScript.Ground.GRASS:
							tm.set_ground(cx, cz, IsleTileMapScript.Ground.RIVER)
							tm.set_height(cx, cz, 1)
			# Guarantee central treasure islet (52..60, 44..52) is flat dry L1 grass for all 5 money rocks!
			for cz in range(44, 53):
				for cx in range(52, 61):
					tm.set_ground(cx, cz, IsleTileMapScript.Ground.GRASS)
					tm.set_height(cx, cz, 1)
			# Add a scenic side pond on the outer meadow
			_carve_pond(tm, Vector2i(37 if cove_side > 0.0 else 75, 52), 3.6, 2.8, 1)

		"tarantula_atoll":
			# Northern crescent L2 overlook + small waterfall + curved stream loop with natural walkable fords!
			_raise_organic_plateau(tm, Vector2(56.0, 34.0), 18.5, 7.8, 2, ph1)
			_raise_organic_plateau(tm, Vector2(56.0 + cove_side * 5.0, 34.0), 7.6, 4.4, 3, ph2)
			_smooth_cliff_tiers(tm)
			_carve_river_segment(tm, Vector2(56.0 + cove_side * 4.0, 31.0), Vector2(56.0, 41.0), 1.02, ph1)
			for cz in range(39, 59):
				for cx in range(43, 70):
					var dx := (float(cx) - 56.0) / 11.2
					var dz := (float(cz) - 48.5) / 8.2
					var ang := atan2(dz, dx)
					var r := Vector2(dx, dz).length() / (1.0 + 0.05 * cos(ang * 4.0 + ph2))
					if r >= 0.88 and r <= 1.04:
						# Leave generous 3-tile natural land fords on south & one flank so walking in is smooth!
						var is_south_ford := (cz >= 55 and absi(cx - 56) <= 2)
						var is_side_ford := (absi(cz - 49) <= 1 and ((cove_side > 0.0 and cx > 62) or (cove_side < 0.0 and cx < 50)))
						if not is_south_ford and not is_side_ford and tm.get_ground(cx, cz) == IsleTileMapScript.Ground.GRASS:
							tm.set_ground(cx, cz, IsleTileMapScript.Ground.RIVER)
							tm.set_height(cx, cz, 1)
			_carve_pond(tm, Vector2i(74 if cove_side > 0.0 else 38, 42), 3.5, 2.6, 1)

		"bamboo_grove":
			# Stepped misty terraced bamboo amphitheater (NW/N L2 ridge + L3 crest) + serene brook & lotus pond
			_raise_organic_plateau(tm, Vector2(50.0 if cove_side > 0.0 else 62.0, 34.0), 17.0, 8.2, 2, ph1)
			_raise_organic_plateau(tm, Vector2(44.0 if cove_side > 0.0 else 68.0, 31.0), 7.2, 4.2, 3, ph2)
			_smooth_cliff_tiers(tm)
			var src_x := 46.0 if cove_side > 0.0 else 66.0
			var out_x := 76.0 if cove_side > 0.0 else 36.0
			_carve_river_segment(tm, Vector2(src_x, 31.0), Vector2(56.0, 44.0), 1.08, ph2)
			_carve_river_segment(tm, Vector2(56.0, 44.0), Vector2(out_x, 54.0), 1.15, ph1)
			_carve_pond(tm, Vector2i(40 if cove_side > 0.0 else 72, 56), 4.2, 3.2, 1)

		_: # "sister_fruit" — Classic lush tiered orchard island with twin waterfall creek & meadow pond!
			_raise_organic_plateau(tm, Vector2(56.0, 35.5), 20.0, 9.0, 2, ph1)
			var peak_x := 44.0 if cove_side > 0.0 else 68.0
			_raise_organic_plateau(tm, Vector2(peak_x, 35.5), 8.2, 4.8, 3, ph2)
			_smooth_cliff_tiers(tm)
			# Winding creek tumbling from northern L2 cliff down a waterfall and curving out to east or west shore
			var head_x := 56.0 - cove_side * 6.0
			var mid_rx := 56.0 + cove_side * 3.0
			var mouth_x2 := 83.0 if cove_side > 0.0 else 29.0
			var mouth_z2 := 54.0 + float(rng.randi_range(-3, 3))
			_carve_river_segment(tm, Vector2(head_x, 32.0), Vector2(mid_rx, 49.0), 1.10, ph1)
			_carve_river_segment(tm, Vector2(mid_rx, 49.0), Vector2(mouth_x2, mouth_z2), 1.18, ph2)
			# Tranquil orchard pond on the opposite meadow flank
			_carve_pond(tm, Vector2i(39 if cove_side > 0.0 else 73, 55), 4.0, 3.0, 1)

	# Lake-rolled general archetypes get a charming secondary mossy tarn if space allows
	if is_lake_tour and archetype_id in ["sister_fruit", "bamboo_grove"]:
		var extra_px := 70 if cove_side > 0.0 else 42
		_carve_pond(tm, Vector2i(extra_px, 34), 3.0, 2.2, 2)


static func _raise_organic_plateau(tm: IsleTileMapScript, center: Vector2, rx: float, rz: float, target_h: int, phase: float) -> void:
	var x0 := maxi(22, int(floor(center.x - rx * 1.25)))
	var x1 := mini(90, int(ceil(center.x + rx * 1.25)))
	var z0 := maxi(22, int(floor(center.y - rz * 1.25)))
	var z1 := mini(62, int(ceil(center.y + rz * 1.25)))
	for cz in range(z0, z1 + 1):
		for cx in range(x0, x1 + 1):
			if tm.get_ground(cx, cz) != IsleTileMapScript.Ground.GRASS:
				continue
			# Never push cliffs directly against water/beach edges — leave a 2-tile walkable coastal ring!
			var near_coast := false
			for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(2, 0), Vector2i(-2, 0), Vector2i(0, 2), Vector2i(0, -2)]:
				if not tm.in_bounds(cx + d.x, cz + d.y) or tm.get_ground(cx + d.x, cz + d.y) != IsleTileMapScript.Ground.GRASS:
					near_coast = true; break
			if near_coast:
				continue
			var dx := float(cx) - center.x
			var dz := float(cz) - center.y
			var ang := atan2(dz, dx)
			var mod := 1.0 + 0.14 * sin(2.0 * ang + phase) + 0.08 * cos(3.0 * ang - phase * 0.7)
			var d := Vector2(dx / maxf(rx * mod, 2.0), dz / maxf(rz * mod, 2.0)).length()
			if d <= 1.0 and tm.get_height(cx, cz) < target_h:
				tm.set_height(cx, cz, target_h)


static func _smooth_cliff_tiers(tm: IsleTileMapScript) -> void:
	## Ensures |dh| <= 1 across all L3/L2/L1/L0 transitions (zero sheer 2-tier drop-offs!).
	for _pass in range(2):
		var demote3: Array[Vector2i] = []
		for cz in range(20, 74):
			for cx in range(20, 92):
				if tm.get_height(cx, cz) < 3:
					continue
				for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					if tm.get_height(cx + d.x, cz + d.y) <= 1:
						demote3.append(Vector2i(cx, cz))
						break
		for c in demote3:
			tm.set_height(c.x, c.y, 2)
	for _pass2 in range(2):
		var demote2: Array[Vector2i] = []
		for cz in range(20, 74):
			for cx in range(20, 92):
				if tm.get_height(cx, cz) != 2:
					continue
				for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					if tm.get_height(cx + d.x, cz + d.y) == 0:
						demote2.append(Vector2i(cx, cz))
						break
		for c2 in demote2:
			tm.set_height(c2.x, c2.y, 1)
	var demote3b: Array[Vector2i] = []
	for cz in range(20, 74):
		for cx in range(20, 92):
			if tm.get_height(cx, cz) < 3:
				continue
			for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				if tm.get_height(cx + d.x, cz + d.y) <= 1:
					demote3b.append(Vector2i(cx, cz))
					break
	for c3b in demote3b:
		tm.set_height(c3b.x, c3b.y, 2)


static func _carve_river_segment(tm: IsleTileMapScript, p0: Vector2, p1: Vector2, half_w: float = 1.12, phase: float = 0.0) -> void:
	var steps := maxi(14, int(p0.distance_to(p1) * 3.0))
	var seg_dir := (p1 - p0).normalized()
	var perp := Vector2(-seg_dir.y, seg_dir.x)
	var meander_amp := minf(2.4, p0.distance_to(p1) * 0.12)
	for i in range(steps + 1):
		var t := float(i) / float(steps)
		var bend := sin(t * PI * 2.0 + phase * 0.4) * meander_amp * sin(t * PI)
		var pt := p0.lerp(p1, t) + perp * bend
		var cx0 := int(round(pt.x))
		var cz0 := int(round(pt.y))
		var r_i := int(ceil(half_w))
		for dz in range(-r_i, r_i + 1):
			for dx in range(-r_i, r_i + 1):
				if Vector2(dx, dz).length() <= half_w:
					var tx := cx0 + dx
					var tz := cz0 + dz
					if not IsleTileMapScript.in_bounds(tx, tz):
						continue
					# Never cut through south dock staging zone!
					if absi(tx - 56) <= 4 and tz >= 63:
						continue
					if tm.get_ground(tx, tz) != IsleTileMapScript.Ground.SEA:
						var lv := tm.get_height(tx, tz)
						var is_drop := lv >= 2 and (
							tm.get_height(tx, tz + 1) < lv
							or tm.get_height(tx + 1, tz) < lv
							or tm.get_height(tx - 1, tz) < lv
						)
						tm.set_ground(tx, tz, IsleTileMapScript.Ground.WATERFALL if is_drop else IsleTileMapScript.Ground.RIVER)


static func _carve_pond(tm: IsleTileMapScript, center: Vector2i, rx: float, rz: float, req_h: int) -> void:
	for dz in range(-int(ceil(rz)), int(ceil(rz)) + 1):
		for dx in range(-int(ceil(rx)), int(ceil(rx)) + 1):
			if (float(dx * dx) / maxf(rx * rx, 1.0) + float(dz * dz) / maxf(rz * rz, 1.0)) <= 1.0:
				var tx := center.x + dx
				var tz := center.y + dz
				if absi(tx - 56) <= 5 and tz >= 62:
					continue
				if IsleTileMapScript.in_bounds(tx, tz) and tm.get_ground(tx, tz) == IsleTileMapScript.Ground.GRASS and tm.get_height(tx, tz) == req_h:
					# Avoid carving pond cells directly on cliff ledges
					var on_edge := false
					for d4: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
						if tm.get_height(tx + d4.x, tz + d4.y) != req_h:
							on_edge = true; break
					if not on_edge:
						tm.set_ground(tx, tz, IsleTileMapScript.Ground.POND)


static func _stamp_south_dock_and_apron(tm: IsleTileMapScript, dock_c: Vector2i, is_lake_tour: bool) -> void:
	## Stamps a Home-identical 3x4 wooden pier (dx=-1..1, dz=0..3) seamlessly joining dry shore,
	## plus a guaranteed open-water berth apron so BOTH Seaplane (south) & Lake Ferry Boat (east) sit cleanly!
	var shore_ground := IsleTileMapScript.Ground.ROCK_SHORE if is_lake_tour else IsleTileMapScript.Ground.BEACH
	# Clear open water apron around pier flanks & southern craft mooring area
	for cz in range(dock_c.y + 1, dock_c.y + 8):
		for cx in range(dock_c.x - 6, dock_c.x + 10):
			if IsleTileMapScript.in_bounds(cx, cz):
				tm.set_ground(cx, cz, IsleTileMapScript.Ground.SEA)
				tm.set_height(cx, cz, 0)
	# Smooth dry shore threshold directly north of pier (cx in dock_c.x-4..dock_c.x+4, cz in dock_c.y-2..dock_c.y-1)
	for cz in range(dock_c.y - 2, dock_c.y):
		for cx in range(dock_c.x - 4, dock_c.x + 5):
			if IsleTileMapScript.in_bounds(cx, cz):
				tm.set_ground(cx, cz, shore_ground)
				tm.set_height(cx, cz, 0)
	# Stamp 3-wide, 4-long timber pier flush with Home pier dimensions!
	for dz in range(0, 4):
		for dx in range(-1, 2):
			var tx := dock_c.x + dx
			var tz := dock_c.y + dz
			if IsleTileMapScript.in_bounds(tx, tz):
				tm.set_ground(tx, tz, IsleTileMapScript.Ground.AIRPORT_DOCK)
				tm.set_height(tx, tz, 0)
				tm.set_path(tx, tz, IsleTileMapScript.PathKind.WOOD)


static func _place_tour_bridge(tm: IsleTileMapScript, dock_c: Vector2i) -> void:
	## Scans for a clean 2-3 tile L1 river crossing (both horizontal "east" AND vertical "south"!)
	## so Bamboo/Coral/Sister Fruit tour islands all receive usable bridges.
	for span: int in [4, 5]:
		for cz in range(38, dock_c.y - 6):
			for cx in range(30, 82 - span):
				if absi(cx - dock_c.x) <= 4 and cz >= dock_c.y - 7:
					continue
				if tm.get_ground(cx, cz) != IsleTileMapScript.Ground.GRASS or tm.get_height(cx, cz) != 1:
					continue
				if tm.get_ground(cx, cz + 1) != IsleTileMapScript.Ground.GRASS or tm.get_height(cx, cz + 1) != 1:
					continue
				var water_ok := true
				for wi in range(1, span - 1):
					var g0 := tm.get_ground(cx + wi, cz)
					var g1 := tm.get_ground(cx + wi, cz + 1)
					if not ((g0 == IsleTileMapScript.Ground.RIVER or g0 == IsleTileMapScript.Ground.POND) and (g1 == IsleTileMapScript.Ground.RIVER or g1 == IsleTileMapScript.Ground.POND)):
						water_ok = false; break
					if tm.get_height(cx + wi, cz) != 1 or tm.get_height(cx + wi, cz + 1) != 1:
						water_ok = false; break
				if not water_ok:
					continue
				var end_x := cx + span - 1
				if tm.get_ground(end_x, cz) == IsleTileMapScript.Ground.GRASS and tm.get_height(end_x, cz) == 1 \
					and tm.get_ground(end_x, cz + 1) == IsleTileMapScript.Ground.GRASS and tm.get_height(end_x, cz + 1) == 1:
					tm.add_bridge("tour_bridge_01", cx, cz, "east", span, "log_bridge")
					return
	# Vertical ("south") scan for E-W flowing rivers (Bamboo Grove, Coastal Reef, Sister Fruit)
	for span: int in [4, 5]:
		for cz in range(36, dock_c.y - 6 - span):
			for cx in range(30, 82):
				if absi(cx - dock_c.x) <= 4 and cz + span >= dock_c.y - 6:
					continue
				if tm.get_ground(cx, cz) != IsleTileMapScript.Ground.GRASS or tm.get_height(cx, cz) != 1:
					continue
				if tm.get_ground(cx + 1, cz) != IsleTileMapScript.Ground.GRASS or tm.get_height(cx + 1, cz) != 1:
					continue
				var water_ok := true
				for wi in range(1, span - 1):
					var g0 := tm.get_ground(cx, cz + wi)
					var g1 := tm.get_ground(cx + 1, cz + wi)
					if not ((g0 == IsleTileMapScript.Ground.RIVER or g0 == IsleTileMapScript.Ground.POND) and (g1 == IsleTileMapScript.Ground.RIVER or g1 == IsleTileMapScript.Ground.POND)):
						water_ok = false; break
					if tm.get_height(cx, cz + wi) != 1 or tm.get_height(cx + 1, cz + wi) != 1:
						water_ok = false; break
				if not water_ok:
					continue
				var end_z := cz + span - 1
				if tm.get_ground(cx, end_z) == IsleTileMapScript.Ground.GRASS and tm.get_height(cx, end_z) == 1 \
					and tm.get_ground(cx + 1, end_z) == IsleTileMapScript.Ground.GRASS and tm.get_height(cx + 1, end_z) == 1:
					tm.add_bridge("tour_bridge_01", cx, cz, "south", span, "log_bridge")
					return


static func _collect_reachable_cells(tm: IsleTileMapScript, start: Vector2i) -> Dictionary:
	var visited: Dictionary = {}
	if not tm.in_bounds(start.x, start.y) or not tm.get_walkable_land(start.x, start.y):
		return visited
	var q: Array[Vector2i] = [start]
	visited[start] = true
	var head := 0
	while head < q.size():
		var cur := q[head]
		head += 1
		var ch := tm.get_height(cur.x, cur.y)
		for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var nxt := cur + d
			if visited.has(nxt) or not tm.in_bounds(nxt.x, nxt.y):
				continue
			if not tm.get_walkable_land(nxt.x, nxt.y):
				continue
			if absi(tm.get_height(nxt.x, nxt.y) - ch) > 1:
				continue
			visited[nxt] = true
			q.append(nxt)
	return visited


static func _pick_recruit_cell(
	tm: IsleTileMapScript,
	archetype_id: String,
	spawn_cell: Vector2i,
	camp_fire_cell: Vector2i,
	reachable: Dictionary,
	reserved: Dictionary
) -> Vector2i:
	var preferred := [
		Vector2i(56, 61) if archetype_id == "money_rock_isle" else Vector2i(56, 52),
		Vector2i(52, 60),
		Vector2i(60, 60),
		Vector2i(48, 56),
		Vector2i(64, 56),
		Vector2i(56, 62),
	]
	for c: Vector2i in preferred:
		if reachable.has(c) and not reserved.has(c) and tm.get_ground(c.x, c.y) == IsleTileMapScript.Ground.GRASS and tm.get_height(c.x, c.y) == 1 and c.distance_to(camp_fire_cell) >= 3.5:
			return c
	# Fallback: nearest reachable L1 grass cell at a cozy distance from dock camp
	var best := spawn_cell + Vector2i(2, -3)
	var best_sc := 1e9
	for ck in reachable.keys():
		var c := ck as Vector2i
		if reserved.has(c) or tm.get_ground(c.x, c.y) != IsleTileMapScript.Ground.GRASS or tm.get_height(c.x, c.y) != 1:
			continue
		var d := c.distance_to(camp_fire_cell)
		if d >= 4.0 and d <= 16.0 and d < best_sc:
			best_sc = d
			best = c
	return best


static func _place_rocks(
	tm: IsleTileMapScript,
	archetype_id: String,
	tour_seq: int,
	reserved: Dictionary,
	rng: IsleRngScript.StreamHandle
) -> Array[String]:
	var rock_ids: Array[String] = []
	var rock_spots: Array[Vector2i] = []
	if archetype_id == "money_rock_isle":
		# 5 guaranteed money rocks cleanly spaced on the central treasure islet!
		rock_spots = [Vector2i(54, 46), Vector2i(58, 46), Vector2i(56, 48), Vector2i(54, 51), Vector2i(58, 51)]
	else:
		var target_n := 5 if archetype_id in ["bamboo_grove", "sister_fruit"] else 4
		for _try in range(180):
			if rock_spots.size() >= target_n:
				break
			var rx := rng.randi_range(29, 83)
			var rz := rng.randi_range(28, 63)
			var rc := Vector2i(rx, rz)
			if reserved.has(rc):
				continue
			if tm.get_ground(rx, rz) != IsleTileMapScript.Ground.GRASS or tm.get_height(rx, rz) < 1:
				continue
			if not tm.can_place_footprint(rx - 1, rz - 1, 3, 3, false, false):
				continue
			var too_close := false
			for prev in rock_spots:
				if prev.distance_to(rc) < 5.0:
					too_close = true; break
			if not too_close:
				rock_spots.append(rc)
	for ri in range(rock_spots.size()):
		var rc := rock_spots[ri]
		var rpid := "trock_%d_%d" % [tour_seq, ri]
		var is_m := (archetype_id == "money_rock_isle")
		if tm.add_placement({
			"id": rpid,
			"def_id": "natural_rock",
			"kind": "rock",
			"cx": rc.x,
			"cz": rc.y,
			"w": 1,
			"h": 1,
			"rot": 0,
			"blocking": true,
			"money_rock": is_m,
			"meta": {"hits_today": 0, "is_money_rock": is_m},
		}):
			rock_ids.append(rpid)
	return rock_ids


static func _place_trees(
	tm: IsleTileMapScript,
	archetype_id: String,
	is_lake_tour: bool,
	tour_fruit: String,
	norm_native: String,
	tour_seq: int,
	reserved: Dictionary,
	rng: IsleRngScript.StreamHandle
) -> void:
	var target_trees := 28 if is_lake_tour else 24
	if archetype_id == "bamboo_grove":
		target_trees = 28
	var placed := 0
	for _try in range(420):
		if placed >= target_trees:
			break
		var tx := rng.randi_range(27, 85)
		var tz := rng.randi_range(26, 65)
		var tc := Vector2i(tx, tz)
		if reserved.has(tc):
			continue
		if tm.get_ground(tx, tz) != IsleTileMapScript.Ground.GRASS:
			continue
		if not tm.can_place_footprint(tx - 1, tz - 1, 3, 3, false, false):
			continue
		var th := tm.get_height(tx, tz)
		var t_rec := {
			"id": "ttree_%d_%d" % [tour_seq, placed],
			"cx": tx,
			"cz": tz,
			"w": 1,
			"h": 1,
			"rot": 0,
			"blocking": true,
		}
		if archetype_id == "sister_fruit":
			if placed % 4 == 0 and th >= 2:
				t_rec["kind"] = "cedar_tree"
				t_rec["def_id"] = "tree_cedar"
			elif placed % 5 == 0:
				t_rec["kind"] = "hardwood_tree"
				t_rec["def_id"] = "tree_hardwood"
			else:
				t_rec["kind"] = "fruit_tree"
				t_rec["def_id"] = "tree_" + tour_fruit.trim_prefix("fruit_")
				t_rec["fruit_id"] = tour_fruit
				t_rec["fruit_count"] = 3
		elif archetype_id == "bamboo_grove":
			if placed % 5 == 0 and th >= 2:
				t_rec["kind"] = "cedar_tree"
				t_rec["def_id"] = "tree_cedar"
			else:
				t_rec["kind"] = "cedar_tree"
				t_rec["def_id"] = "tree_cedar"
				t_rec["subtype"] = "bamboo"
		elif is_lake_tour:
			if th >= 2 or placed % 3 != 0:
				t_rec["kind"] = "cedar_tree"
				t_rec["def_id"] = "tree_cedar"
			elif placed % 6 == 0:
				t_rec["kind"] = "fruit_tree"
				t_rec["def_id"] = "tree_" + norm_native.trim_prefix("fruit_")
				t_rec["fruit_id"] = norm_native
				t_rec["fruit_count"] = 3
			else:
				t_rec["kind"] = "hardwood_tree"
				t_rec["def_id"] = "tree_hardwood"
		else:
			if th >= 2 and placed % 2 == 0:
				t_rec["kind"] = "cedar_tree"
				t_rec["def_id"] = "tree_cedar"
			elif placed % 3 == 0:
				t_rec["kind"] = "fruit_tree"
				t_rec["def_id"] = "tree_" + norm_native.trim_prefix("fruit_")
				t_rec["fruit_id"] = norm_native
				t_rec["fruit_count"] = 3
			else:
				t_rec["kind"] = "hardwood_tree"
				t_rec["def_id"] = "tree_hardwood"
		if tm.add_placement(t_rec):
			placed += 1


static func _place_biome_shore_and_forage(
	tm: IsleTileMapScript,
	archetype_id: String,
	is_lake_tour: bool,
	tour_seq: int,
	dock_c: Vector2i,
	reserved: Dictionary,
	rng: IsleRngScript.StreamHandle,
	phenomenon: String = "none"
) -> void:
	if is_lake_tour:
		# Mossy woodland stumps + rich freshwater lake forageables (mushrooms, berries, pinecones, driftwood, jade pebbles)!
		var is_alpine_lake := archetype_id in ["pine_mist_lake_isle", "alpine_lake_isle"]
		var stump_n := 5 if is_alpine_lake else 4
		var stumps_placed := 0
		for _st in range(120):
			if stumps_placed >= stump_n:
				break
			var sx := rng.randi_range(29, 83)
			var sz := rng.randi_range(28, 63)
			if reserved.has(Vector2i(sx, sz)):
				continue
			if tm.get_ground(sx, sz) != IsleTileMapScript.Ground.GRASS:
				continue
			if not tm.can_place_footprint(sx - 1, sz - 1, 3, 3, false, false):
				continue
			if tm.add_placement({
				"id": "t_lake_stump_%d_%d" % [tour_seq, stumps_placed],
				"def_id": "mossy_stump",
				"kind": "stump",
				"mossy": true,
				"cx": sx,
				"cz": sz,
				"w": 1,
				"h": 1,
				"rot": 0,
				"blocking": true,
			}):
				stumps_placed += 1

		var lf_target := (8 if is_alpine_lake else 6) + (2 if phenomenon == "fog" else 0)
		var lf_placed := 0
		for _lf in range(160):
			if lf_placed >= lf_target:
				break
			var iid: String = LAKE_FORAGE[lf_placed % LAKE_FORAGE.size()]
			var is_shore_item := iid in ["forage_driftwood", "forage_river_pebble"]
			var lx := rng.randi_range(25, 87)
			var lz := rng.randi_range(25, 69)
			if reserved.has(Vector2i(lx, lz)):
				continue
			var lg := tm.get_ground(lx, lz)
			if is_shore_item and lg != IsleTileMapScript.Ground.ROCK_SHORE:
				continue
			if (not is_shore_item) and lg != IsleTileMapScript.Ground.GRASS:
				continue
			if not tm.get_any_placement_at(lx, lz).is_empty():
				continue
			if tm.add_placement({
				"id": "t_lake_forage_%d_%d" % [tour_seq, lf_placed],
				"kind": "lake_forage",
				"item_id": iid,
				"qty": 1,
				"cx": lx,
				"cz": lz,
				"w": 1,
				"h": 1,
				"blocking": false,
			}):
				lf_placed += 1
	else:
		# Island biome: coastal coconut palms on dry upper sand + beach shells + diggable clam spurts!
		var palm_target := 9 if archetype_id == "coastal_reef_isle" else 6
		var palm_spots: Array[Vector2i] = []
		for _pt in range(240):
			if palm_spots.size() >= palm_target:
				break
			var px := rng.randi_range(24, 88)
			var pz := rng.randi_range(26, 68)
			var pc := Vector2i(px, pz)
			if reserved.has(pc) or (absi(px - dock_c.x) <= 5 and pz >= dock_c.y - 4):
				continue
			if tm.get_ground(px, pz) != IsleTileMapScript.Ground.BEACH:
				continue
			if not tm.get_any_placement_at(px, pz).is_empty():
				continue
			# Keep palms cleanly on dry sand (not directly touching sea water) & well spaced
			var dry_ok := true
			for d4: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				if tm.in_bounds(px + d4.x, pz + d4.y) and tm.is_water_cell(px + d4.x, pz + d4.y):
					dry_ok = false; break
			if not dry_ok:
				continue
			for prev_p in palm_spots:
				if prev_p.distance_to(pc) < 5.2:
					dry_ok = false; break
			if not dry_ok:
				continue
			if tm.add_placement({
				"id": "tpalm_%d_%d" % [tour_seq, palm_spots.size()],
				"def_id": "tree_coconut",
				"kind": "palm_tree",
				"fruit_id": "fruit_coconut",
				"fruit_count": 3 if archetype_id == "coastal_reef_isle" else 2,
				"cx": px,
				"cz": pz,
				"w": 1,
				"h": 1,
				"rot": 0,
				"blocking": true,
			}):
				palm_spots.append(pc)

		var sh_target := 8 if archetype_id == "coastal_reef_isle" else 5
		var sh_placed := 0
		for _sh in range(160):
			if sh_placed >= sh_target:
				break
			var sx := rng.randi_range(24, 88)
			var sz := rng.randi_range(26, 69)
			if reserved.has(Vector2i(sx, sz)):
				continue
			if tm.get_ground(sx, sz) != IsleTileMapScript.Ground.BEACH or not tm.get_any_placement_at(sx, sz).is_empty():
				continue
			if tm.add_placement({
				"id": "t_shell_%d_%d" % [tour_seq, sh_placed],
				"kind": "shell",
				"item_id": REEF_SHELLS[sh_placed % REEF_SHELLS.size()],
				"qty": 1,
				"cx": sx,
				"cz": sz,
				"w": 1,
				"h": 1,
				"blocking": false,
			}):
				sh_placed += 1

		var clam_target := 4 if archetype_id == "coastal_reef_isle" else 2
		var cl_placed := 0
		for _cl in range(120):
			if cl_placed >= clam_target:
				break
			var clx := rng.randi_range(24, 88)
			var clz := rng.randi_range(26, 69)
			if reserved.has(Vector2i(clx, clz)):
				continue
			if tm.get_ground(clx, clz) != IsleTileMapScript.Ground.BEACH or not tm.get_any_placement_at(clx, clz).is_empty():
				continue
			if tm.add_placement({
				"id": "t_clam_%d_%d" % [tour_seq, cl_placed],
				"kind": "clam_spurt",
				"cx": clx,
				"cz": clz,
				"w": 1,
				"h": 1,
				"blocking": false,
			}):
				cl_placed += 1


static func _place_flowers_and_weeds(
	tm: IsleTileMapScript,
	species: String,
	is_lake_tour: bool,
	tour_seq: int,
	reserved: Dictionary,
	rng: IsleRngScript.StreamHandle,
	phenomenon: String = "none"
) -> void:
	# Group wildflowers in scenic natural drifts (rare_flora phenomenon blooms rare hybrid hues!)
	var is_rare_flora := (phenomenon == "rare_flora")
	var base_cols: Array = RARE_FLORA_COLORS if is_rare_flora else (["red", "orange", "white"] if species == "windflower" else ["red", "yellow", "white"])
	var flower_cap := 34 if is_rare_flora else 24
	var fl_placed := 0
	var cluster_target := 10 if is_rare_flora else 7
	for ci in range(cluster_target * 4):
		if fl_placed >= flower_cap:
			break
		var cx := rng.randi_range(29, 83)
		var cz := rng.randi_range(28, 63)
		if reserved.has(Vector2i(cx, cz)) or tm.get_ground(cx, cz) != IsleTileMapScript.Ground.GRASS:
			continue
		var c_col: String = String(base_cols[ci % base_cols.size()])
		var offsets := [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 1)]
		for off: Vector2i in offsets:
			if fl_placed >= flower_cap:
				break
			var fx := cx + off.x
			var fz := cz + off.y
			if reserved.has(Vector2i(fx, fz)) or not tm.in_bounds(fx, fz):
				continue
			if tm.get_ground(fx, fz) != IsleTileMapScript.Ground.GRASS or not tm.get_any_placement_at(fx, fz).is_empty():
				continue
			var col_i: String = c_col if (fl_placed % 3 != 2) else String(base_cols[(ci + 1) % base_cols.size()])
			if tm.add_placement({
				"id": "tflower_%d_%d" % [tour_seq, fl_placed],
				"def_id": "flower_%s_%s" % [species, col_i],
				"kind": "flower",
				"cx": fx,
				"cz": fz,
				"w": 1,
				"h": 1,
				"rot": 0,
				"blocking": false,
				"meta": {"species": species, "color": col_i, "watered_today": false, "stage": 3},
			}):
				fl_placed += 1

	var weed_target := 12 if is_lake_tour else 10
	var w_placed := 0
	for _w in range(90):
		if w_placed >= weed_target:
			break
		var wx := rng.randi_range(27, 85)
		var wz := rng.randi_range(26, 64)
		if reserved.has(Vector2i(wx, wz)) or tm.get_ground(wx, wz) != IsleTileMapScript.Ground.GRASS:
			continue
		if not tm.get_any_placement_at(wx, wz).is_empty():
			continue
		if tm.add_placement({
			"id": "tweed_%d_%d" % [tour_seq, w_placed],
			"def_id": "clump_of_weeds",
			"kind": "weed",
			"cx": wx,
			"cz": wz,
			"w": 1,
			"h": 1,
			"rot": 0,
			"blocking": false,
			"meta": {"stage": rng.randi_range(1, 2)},
		}):
			w_placed += 1


static func _place_message_bottle(
	tm: IsleTileMapScript,
	is_lake_tour: bool,
	tour_seq: int,
	dock_c: Vector2i,
	reserved: Dictionary,
	rng: IsleRngScript.StreamHandle
) -> void:
	# Guaranteed shore Message Bottle on dry BEACH (island) or dry ROCK_SHORE (lake)
	var bottle_placed := false
	var want_shore := IsleTileMapScript.Ground.ROCK_SHORE if is_lake_tour else IsleTileMapScript.Ground.BEACH
	var b_recipe: String = BOTTLE_RECIPES[posmod(tour_seq - 1, BOTTLE_RECIPES.size())]
	for _bt in range(180):
		var bx := rng.randi_range(30, 82)
		var bz := rng.randi_range(56, 70)
		if reserved.has(Vector2i(bx, bz)) or (absi(bx - dock_c.x) <= 4 and bz >= dock_c.y - 3):
			continue
		if tm.get_ground(bx, bz) == want_shore and tm.get_walkable_land(bx, bz) and tm.get_any_placement_at(bx, bz).is_empty():
			if tm.add_placement({
				"id": "tour_bottle_%d" % tour_seq,
				"kind": "message_bottle",
				"cx": bx,
				"cz": bz,
				"w": 1,
				"h": 1,
				"blocking": false,
				"recipe_id": b_recipe,
			}):
				bottle_placed = true
				break
	if not bottle_placed:
		# Deterministic guaranteed fallback near south-west shore
		for bx in range(42, 52):
			for bz in range(66, 70):
				if tm.get_walkable_land(bx, bz) and tm.get_any_placement_at(bx, bz).is_empty():
					tm.add_placement({
						"id": "tour_bottle_%d" % tour_seq,
						"kind": "message_bottle",
						"cx": bx,
						"cz": bz,
						"w": 1,
						"h": 1,
						"blocking": false,
						"recipe_id": b_recipe,
					})
					bottle_placed = true
					break
			if bottle_placed:
				break


static func _archetype_name(aid: String, is_lake_tour: bool = false) -> String:
	match aid:
		"bamboo_grove": return "翠竹秘湖洲" if is_lake_tour else "青翠竹林岛"
		"money_rock_isle": return "金矿环湖岛"
		"tarantula_atoll": return "星夜秘湖洲" if is_lake_tour else "星夜狼蛛岛"
		"coastal_reef_isle": return "晴海珊瑚湾"
		"pine_mist_lake_isle": return "松岚秘湖洲"
		"alpine_lake_isle": return "高山秘湖洲"
		_: return "姊妹果林洲" if is_lake_tour else "姊妹果林岛"
