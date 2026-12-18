extends RefCounted
class_name IsleTourIslandGen
## Procedural ACNH Mystery Island Tour generator.
## Builds a completely standalone ephemeral IsleTileMap (NEVER touches main island!)
## across 4 authentic archetypes: sister_fruit, bamboo_grove, money_rock_isle, tarantula_atoll.

const IsleTileMapScript = preload("res://scripts/isle/world/isle_tile_map.gd")
const IsleRngScript = preload("res://scripts/isle/core/isle_rng.gd")


static func generate_tour_island(archetype_id: String, tour_seed: int, native_fruit: String, recruit_vid: String = "", tour_seq: int = 1) -> Dictionary:
	var tm := IsleTileMapScript.new()
	tm.clear()
	tm.island_name = _archetype_name(archetype_id)
	var rng := IsleRngScript.for_stream(tour_seed, "mystery_tour_%s" % archetype_id, 1)

	# Compact 44x38 scenic islet centered around (56, 48) inside standard 112x96 grid!
	var cx0 := 34
	var cx1 := 78
	var cz0 := 30
	var cz1 := 68

	for cz in range(cz0, cz1 + 1):
		for cx in range(cx0, cx1 + 1):
			var edge_d := mini(mini(cx - cx0, cx1 - cx), mini(cz - cz0, cz1 - cz))
			if edge_d <= 2:
				tm.set_ground(cx, cz, IsleTileMapScript.Ground.BEACH)
				tm.set_height(cx, cz, 0)
			else:
				tm.set_ground(cx, cz, IsleTileMapScript.Ground.GRASS)
				tm.set_height(cx, cz, 1)

	# South seaplane dock at (56, cz1 + 1)
	var dock_c := Vector2i(56, cz1)
	for dz in range(0, 3):
		for dx in range(-1, 2):
			tm.set_ground(dock_c.x + dx, dock_c.y + dz, IsleTileMapScript.Ground.AIRPORT_DOCK)
			tm.set_height(dock_c.x + dx, dock_c.y + dz, 0)

	# Archetype-specific terrain sculpting!
	var is_lake_tour := (archetype_id == "pine_mist_lake_isle")
	if is_lake_tour:
		# Temperate pine-ringed freshwater lake islet with mossy rock shore & deep emerald south bay!
		for cz in range(cz0, cz1 + 1):
			for cx in range(cx0, cx1 + 1):
				var edge_d_lk := mini(mini(cx - cx0, cx1 - cx), mini(cz - cz0, cz1 - cz))
				if edge_d_lk <= 2:
					tm.set_ground(cx, cz, IsleTileMapScript.Ground.ROCK_SHORE)
					tm.set_height(cx, cz, 0)
				else:
					tm.set_ground(cx, cz, IsleTileMapScript.Ground.GRASS)
					tm.set_height(cx, cz, 1)
		# Northern pine ridge terrace (L2) + mountain stream into freshwater tarn
		for cz in range(cz0 + 3, cz0 + 11):
			for cx in range(cx0 + 5, cx1 - 5):
				tm.set_height(cx, cz, 2)
		for cz in range(cz0 + 7, 56):
			var rx_lk := 56 + int(round(sin(float(cz) * 0.22) * 2.0))
			tm.set_ground(rx_lk, cz, IsleTileMapScript.Ground.RIVER)
			tm.set_ground(rx_lk + 1, cz, IsleTileMapScript.Ground.RIVER)
		for cz in range(47, 56):
			for cx in range(47, 55):
				if Vector2(float(cx - 51) / 3.8, float(cz - 51) / 3.5).length() < 1.0:
					tm.set_ground(cx, cz, IsleTileMapScript.Ground.POND)
					tm.set_height(cx, cz, 1)
	elif archetype_id == "coastal_reef_isle":
		# Wide golden tropical beach horseshoe embracing a calm swimmable turquoise reef lagoon!
		for cz in range(cz0, cz1 + 1):
			for cx in range(cx0, cx1 + 1):
				var edge_d2 := mini(mini(cx - cx0, cx1 - cx), mini(cz - cz0, cz1 - cz))
				if edge_d2 <= 5:
					tm.set_ground(cx, cz, IsleTileMapScript.Ground.BEACH)
					tm.set_height(cx, cz, 0)
		# Carve south-eastern coral reef cove opening directly into the ocean!
		for cz in range(44, 58):
			for cx in range(52, 66):
				var d_cov := Vector2(float(cx - 59) / 6.5, float(cz - 51) / 6.0).length()
				if d_cov < 1.0:
					tm.set_ground(cx, cz, IsleTileMapScript.Ground.SEA)
					tm.set_height(cx, cz, 0)
	elif archetype_id == "money_rock_isle":
		# Ring moat around central islet (50..62, 42..54) — vaulting pole jumps right across!
		for cz in range(40, 57):
			for cx in range(48, 65):
				var on_ring := (cx <= 49 or cx >= 63 or cz <= 41 or cz >= 55)
				if on_ring:
					tm.set_ground(cx, cz, IsleTileMapScript.Ground.RIVER)
					tm.set_height(cx, cz, 1)
	elif archetype_id == "tarantula_atoll":
		# Octagonal stream surrounding flat central grass meadow
		for cz in range(41, 56):
			for cx in range(46, 67):
				if cx == 46 or cx == 66 or cz == 41 or cz == 55:
					if absi(cx - 56) > 2 or cz == 41:
						tm.set_ground(cx, cz, IsleTileMapScript.Ground.RIVER)
						tm.set_height(cx, cz, 1)
	elif archetype_id == "sister_fruit":
		# Winding creek + northern L2 terrace
		for cz in range(34, 42):
			for cx in range(42, 70):
				tm.set_height(cx, cz, 2)
		for cx in range(37, 76):
			var rz := 52 + int(round(sin(float(cx) * 0.25) * 1.5))
			tm.set_ground(cx, rz, IsleTileMapScript.Ground.RIVER)
			tm.set_ground(cx, rz + 1, IsleTileMapScript.Ground.RIVER)

	# Place DIY Workbench right near dock so player can craft replacements anytime!
	tm.add_placement({"id": "tour_diy_bench_%d" % tour_seq, "kind": "furniture", "def_id": "furn_diy_workbench", "cx": 53, "cz": cz1 - 4, "w": 1, "h": 1, "blocking": true})

	# Sister fruit selection (guaranteed DIFFERENT from island's native_fruit!)
	var all_fruits := ["fruit_apple", "fruit_orange", "fruit_peach", "fruit_pear", "fruit_cherry"]
	var sisters: Array[String] = []
	for fr in all_fruits:
		if fr != native_fruit:
			sisters.append(fr)
	var tour_fruit := sisters[rng.randi_range(0, sisters.size() - 1)]

	# Spawn trees (fruit trees, cedar, bamboo/hardwood, beach palms!)
	var tree_target := 18
	for ti in range(tree_target):
		var tx := rng.randi_range(cx0 + 4, cx1 - 4)
		var tz := rng.randi_range(cz0 + 4, cz1 - 6)
		if tm.get_ground(tx, tz) != IsleTileMapScript.Ground.GRASS or not tm.get_any_placement_at(tx, tz).is_empty():
			continue
		if Vector2i(tx, tz).distance_to(Vector2i(56, cz1 - 3)) < 4.5:
			continue
		var t_rec := {"id": "ttree_%d_%d" % [tour_seq, ti], "cx": tx, "cz": tz, "w": 1, "h": 1, "blocking": true}
		if archetype_id == "sister_fruit":
			t_rec["kind"] = "fruit_tree"
			t_rec["fruit_id"] = tour_fruit
			t_rec["fruit_count"] = 3
		elif archetype_id == "bamboo_grove":
			t_rec["kind"] = "cedar_tree"
			t_rec["subtype"] = "bamboo"
		elif is_lake_tour:
			t_rec["kind"] = "cedar_tree" if ti % 3 != 0 else "hardwood_tree"
		else:
			t_rec["kind"] = "fruit_tree" if ti % 3 == 0 else "hardwood_tree"
			if t_rec["kind"] == "fruit_tree":
				t_rec["fruit_id"] = native_fruit
				t_rec["fruit_count"] = 3
		tm.add_placement(t_rec)

	# Beach coconut palms (skipped on temperate pine_mist_lake_isle; coastal_reef_isle gets extra lush tropical palms!)
	var palm_cnt := 0 if is_lake_tour else (6 if archetype_id == "coastal_reef_isle" else 4)
	for pi in range(palm_cnt):
		var px := cx0 + 2 if (pi % 2 == 0) else cx1 - 2
		var pz := cz0 + 6 + int(pi / 2) * 11
		if tm.get_ground(px, pz) == IsleTileMapScript.Ground.BEACH and tm.get_any_placement_at(px, pz).is_empty():
			tm.add_placement({"id": "tpalm_%d_%d" % [tour_seq, pi], "kind": "palm_tree", "fruit_id": "fruit_coconut", "fruit_count": 3 if archetype_id == "coastal_reef_isle" else 2, "cx": px, "cz": pz, "w": 1, "h": 1, "blocking": true})

	if is_lake_tour:
		# Spawn mossy forest stumps + 6 lake-exclusive forageables (pine mushrooms, chanterelles, berries, cones, driftwood, jade pebbles)!
		var stump_placed := 0
		for st_try in range(36):
			if stump_placed >= 3:
				break
			var stx := rng.randi_range(cx0 + 5, cx1 - 5)
			var stz := rng.randi_range(cz0 + 5, cz1 - 7)
			if tm.get_ground(stx, stz) == IsleTileMapScript.Ground.GRASS and tm.get_any_placement_at(stx, stz).is_empty():
				tm.add_placement({"id": "t_lake_stump_%d_%d" % [tour_seq, stump_placed], "kind": "stump", "mossy": true, "cx": stx, "cz": stz, "w": 1, "h": 1, "blocking": true})
				stump_placed += 1
		var lake_forage_pool := ["forage_pine_mushroom", "forage_chanterelle", "forage_wild_berry", "forage_pinecone", "forage_driftwood", "forage_river_pebble"]
		var lf_placed := 0
		for lf_try in range(48):
			if lf_placed >= 6:
				break
			var lfx := rng.randi_range(cx0 + 2, cx1 - 2)
			var lfz := rng.randi_range(cz0 + 4, cz1 - 3)
			var lfg := tm.get_ground(lfx, lfz)
			if (lfg == IsleTileMapScript.Ground.GRASS or lfg == IsleTileMapScript.Ground.ROCK_SHORE) and tm.get_any_placement_at(lfx, lfz).is_empty():
				tm.add_placement({"id": "t_lake_forage_%d_%d" % [tour_seq, lf_placed], "kind": "lake_forage", "item_id": lake_forage_pool[lf_placed % lake_forage_pool.size()], "qty": 1, "cx": lfx, "cz": lfz, "w": 1, "h": 1, "blocking": false})
				lf_placed += 1

	if archetype_id == "coastal_reef_isle":
		var reef_shells := ["shell_conch", "shell_coral", "shell_sand_dollar", "shell_cowrie", "shell_venus_comb", "shell_giant_clam"]
		var sh_placed := 0
		for sh_try in range(48):
			if sh_placed >= 6:
				break
			var sx := rng.randi_range(cx0 + 1, cx1 - 1)
			var sz := rng.randi_range(cz0 + 1, cz1 - 2)
			if tm.get_ground(sx, sz) == IsleTileMapScript.Ground.BEACH and tm.get_any_placement_at(sx, sz).is_empty():
				tm.add_placement({"id": "t_reef_shell_%d_%d" % [tour_seq, sh_placed], "kind": "shell", "item_id": reef_shells[sh_placed % reef_shells.size()], "qty": 1, "cx": sx, "cz": sz, "w": 1, "h": 1, "blocking": false})
				sh_placed += 1
		var clam_placed := 0
		for cl_try in range(36):
			if clam_placed >= 3:
				break
			var clx := rng.randi_range(cx0 + 1, cx1 - 1)
			var clz := rng.randi_range(cz0 + 1, cz1 - 2)
			if tm.get_ground(clx, clz) == IsleTileMapScript.Ground.BEACH and tm.get_any_placement_at(clx, clz).is_empty():
				tm.add_placement({"id": "t_reef_clam_%d_%d" % [tour_seq, clam_placed], "kind": "clam_spot", "cx": clx, "cz": clz, "w": 1, "h": 1, "blocking": false})
				clam_placed += 1

	# Rocks (Money Rock Isle places 5 money rocks right on the central islet!)
	var rock_ids: Array[String] = []
	var rock_spots: Array[Vector2i] = []
	if archetype_id == "money_rock_isle":
		rock_spots = [Vector2i(54, 46), Vector2i(58, 46), Vector2i(56, 48), Vector2i(54, 51), Vector2i(58, 51)]
	else:
		for _ri in range(40):
			if rock_spots.size() >= 4: break
			var rx := rng.randi_range(cx0 + 5, cx1 - 5)
			var rz := rng.randi_range(cz0 + 5, cz1 - 7)
			if tm.get_ground(rx, rz) == IsleTileMapScript.Ground.GRASS and tm.get_any_placement_at(rx, rz).is_empty():
				rock_spots.append(Vector2i(rx, rz))
	for ri in range(rock_spots.size()):
		var rc := rock_spots[ri]
		var rpid := "trock_%d_%d" % [tour_seq, ri]
		if tm.add_placement({"id": rpid, "kind": "rock", "cx": rc.x, "cz": rc.y, "w": 1, "h": 1, "blocking": true, "money_rock": archetype_id == "money_rock_isle"}):
			rock_ids.append(rpid)

	# Beach Message Bottle + 1-2 Star-Crack Fossils + Campfire near recruitable villager!
	tm.add_placement({"id": "tour_bottle_%d" % tour_seq, "kind": "message_bottle", "cx": 44, "cz": cz1 - 1, "w": 1, "h": 1, "blocking": false, "recipe_id": "diy_stone_table"})
	tm.add_placement({"id": "tour_fossil_%d_0" % tour_seq, "kind": "fossil_spot", "cx": 62, "cz": cz1 - 7, "w": 1, "h": 1, "blocking": false})
	if archetype_id == "tarantula_atoll":
		tm.add_placement({"id": "tour_fossil_%d_1" % tour_seq, "kind": "fossil_spot", "cx": 50, "cz": cz1 - 9, "w": 1, "h": 1, "blocking": false})

	var recruit_cell := Vector2i(56, 48)
	if archetype_id == "money_rock_isle":
		recruit_cell = Vector2i(56, cz1 - 6)
	tm.landmarks = {
		"region": "lake" if is_lake_tour else "island",
		"airport_tile": [dock_c.x, dock_c.y],
		"spawn_tile": [56, cz1 - 2],
		"plaza_origin": [54, cz1 - 6],
		"recruit_cell": [recruit_cell.x, recruit_cell.y],
		"recruit_vid": recruit_vid,
	}
	return {
		"tile_map": tm,
		"archetype_id": archetype_id,
		"name": tm.island_name,
		"tour_fruit": tour_fruit,
		"rock_ids": rock_ids,
		"spawn_cell": Vector2i(56, cz1 - 2),
		"recruit_cell": recruit_cell,
		"recruit_vid": recruit_vid,
	}


static func _archetype_name(aid: String) -> String:
	match aid:
		"bamboo_grove": return "青翠竹林岛"
		"money_rock_isle": return "金矿环湖岛"
		"tarantula_atoll": return "星夜狼蛛岛"
		"coastal_reef_isle": return "晴海珊瑚湾"
		"pine_mist_lake_isle": return "松岚秘湖洲"
		_: return "姊妹果林岛"
