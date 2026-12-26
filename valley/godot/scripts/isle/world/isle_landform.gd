extends RefCounted
## Quantile coastlines keep the playable area stable even when channels widen.
const Budget = preload("res://scripts/isle/world/isle_generation_budget.gd")
const Map = preload("res://scripts/isle/world/isle_tile_map.gd")
const G = Map.Ground
const AREA := {"mini": 0.27, "small": 0.415, "medium": 0.60, "large": 0.75}
const RELIEF := ["flat", "balanced", "alpine"]
const WATER := ["sparse", "balanced", "abundant"]
const DIRS := [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]


static func normalize(params: Dictionary, lake: bool, layout: int) -> Dictionary:
	return {
		"region": "lake" if lake else "island",
		"layout_idx": layout,
		"land_scale": params.land_scale if AREA.has(params.get("land_scale")) else "medium",
		"relief": params.relief if params.get("relief") in RELIEF else "balanced",
		"water_density": params.water_density if params.get("water_density") in WATER else "balanced",
	}


static func shape(tm: Map, p: Dictionary, budget: Budget) -> void:
	var lake := tm.is_lake()
	var layout := tm.layout_id
	var density := WATER.find(p.water_density)
	var channel := density + 2
	var split: bool = layout == 4 or p.land_scale in ["mini", "small"]
	var hill := RELIEF.find(p.relief)
	var scores := PackedFloat32Array()
	var inner := Rect2i(6, 6, 100, 84)
	var west := 38 - layout % 3
	var east := 70 + layout % 3
	for z in range(6, 90):
		if budget != null and not await budget.checkpoint():
			return
		for x in range(6, 106):
			var dx := (x - 55.0) / 49.0
			var dz := (z - 49.0) / 41.0
			var bend := sin(z * 0.16 + layout) * 0.065
			var score := (dx + bend) * (dx + bend) + dz * dz
			score += 0.036 * sin(x * 0.21 + layout * 2.0) + 0.025 * cos(z * 0.31 + x * 0.12)
			if lake:
				score += dz * 0.19
			if layout == 5:
				# A sheltered lagoon, or two fjords flanking the lake peninsula.
				if lake:
					score += maxf(0.0, 1.0 - absf(absf(dx) - 0.33) * 9.0) * maxf(0.0, dz + 0.4) * 3.0
				elif Vector2((x - 55.0) / 10.0, (z - 30.0) / 5.0).length_squared() < 1.0:
					score = 9.0
			if split and ((x >= west and x < west + channel) or (x >= east and x < east + channel) or (x >= west and x < east and z >= 40 and z < 40 + channel)):
				score = 9.0
			scores.append(score)
	var sorted := scores.duplicate()
	sorted.sort()
	var cutoff := sorted[int(float(AREA[p.land_scale]) * scores.size()) + 62 + density * 23]
	for z in range(Map.HEIGHT):
		if budget != null and not await budget.checkpoint():
			return
		for x in range(Map.WIDTH):
			var c := Vector2i(x, z)
			var ridge := tm.is_boundary_ridge(x, z)
			var land := inner.has_point(c) and scores[(z - 6) * 100 + x - 6] <= cutoff
			var wave := roundi(2.4 * sin(x * 0.18 + layout))
			var h := 1
			if z <= 29 + hill * 4 + wave and (hill > 0 or absi(x - 53) < 7):
				h = 2
				if hill > 0 and z <= 13 + hill * 7 + wave:
					h = 3
			tm.set_ground(x, z, G.GRASS if land or ridge else G.SEA)
			tm.set_height(x, z, 3 if ridge else (h if land else 0))
			tm.set_path(x, z, Map.PathKind.NONE)
	# Dry, low banks on both sides of every crossing.
	for z in range(6, 90):
		if budget != null and not await budget.checkpoint():
			return
		for x in range(6, 106):
			if tm.get_ground(x, z) != G.GRASS:
				continue
			for d: Vector2i in DIRS:
				if tm.get_ground(x + d.x, z + d.y) == G.SEA:
					tm.set_ground(x, z, G.ROCK_SHORE if lake or z < 22 else G.BEACH)
					tm.set_height(x, z, 0)
					break
	var po := tm.get_plaza_origin()
	for z in range(po.y - 6, 86):
		var half_w := 11 if z <= po.y + 10 else maxi(3, 11 - (z - po.y - 10))
		for x in range(55 - half_w, 56 + half_w):
			var plaza := Rect2i(po, Vector2i(6, 5)).has_point(Vector2i(x, z))
			var shore := z >= 84
			tm.set_ground(x, z, G.PLAZA if plaza else ((G.ROCK_SHORE if lake else G.BEACH) if shore else G.GRASS))
			tm.set_height(x, z, 0 if shore else 1)
			if plaza:
				tm.set_path(x, z, Map.PathKind.STONE if lake else Map.PathKind.TERRACOTTA)
			elif x in [54, 55] and z >= po.y + 5 and not shore:
				tm.set_path(x, z, Map.PathKind.DIRT)
	for x in range(52, 59):
		for z in range(86, 90):
			var dock := absi(x - 55) <= 1
			tm.set_ground(x, z, G.AIRPORT_DOCK if dock else G.SEA)
			tm.set_height(x, z, 0)
			if dock:
				tm.set_path(x, z, Map.PathKind.WOOD)
	# Lowland creek with two clear banks for the existing bridge finder.
	for z in range(47, 61):
		for x in range(46, 50):
			tm.set_height(x, z, 1)
			tm.set_ground(x, z, G.RIVER if x in [47, 48] else G.GRASS)
	for i in range(density + 1):
		var center := Vector2i(62 + i % 2 * 3, 46 + i * 6)
		for z in range(center.y - 1, center.y + 2):
			for x in range(center.x - 2, center.x + 3):
				if tm.get_ground(x, z) == G.GRASS and not Rect2i(58, po.y + 7, 3, 3).has_point(Vector2i(x, z)):
					tm.set_ground(x, z, G.POND)
	if density > 0:
		for x in range(43, 48):
			if tm.get_ground(x, 49) == G.GRASS:
				tm.set_ground(x, 49, G.RIVER)
	_stamp_pier(tm)


static func streams(tm: Map, p: Dictionary) -> void:
	# Route each spring downhill to its first shore. Keep a low crossing beside the spring.
	var density := WATER.find(p.water_density)
	for i in range(density + 1):
		var x := 59 if i == 0 else (31 if i == 1 else 79)
		var started := false
		for z in range(17, 84):
			if tm.get_ground(x, z) == G.SEA:
				if started:
					break
				continue
			if tm.get_ground(x, z) == G.AIRPORT_DOCK or (i == 0 and z >= 48):
				break
			var h := tm.get_height(x, z)
			if not started and h < 1:
				continue
			started = true
			var falls := h > 1 and tm.get_height(x, z + 1) < h
			tm.set_ground(x, z, G.WATERFALL if falls else G.RIVER)
			tm.set_height(x, z, maxi(h, 1))
			if falls:
				tm.set_chamfer(x, z, 0)


static func _stamp_pier(tm: Map) -> void:
	var lake := tm.is_lake()
	var step := Vector2i.DOWN if lake else (Vector2i.RIGHT if tm.landmarks.pier_side == "east" else Vector2i.LEFT)
	var root := Vector2i(61, 66) if lake else Vector2i(55, 60)
	if not lake:
		for x in range(6, 106):
			var tx := x if step.x < 0 else 111 - x
			if tm.get_ground(tx, 60) != G.SEA:
				root.x = tx
				break
	while tm.in_bounds(root.x, root.y) and tm.get_ground(root.x, root.y) != G.SEA and root.y < 86 and root.x > 6 and root.x < 105:
		root += step
	tm.landmarks["lake_jetty_tile" if lake else "pier_tile"] = [root.x, root.y]
	for i in range(3 if lake else 5):
		var c := root + step * i
		tm.set_ground(c.x, c.y, G.AIRPORT_DOCK)
		tm.set_height(c.x, c.y, 0)
		tm.set_path(c.x, c.y, Map.PathKind.WOOD)
	if not lake:
		var z := 6
		while z < 38 and tm.get_ground(53, z) == G.SEA:
			z += 1
		tm.landmarks.secret_beach_tile = [53, z]
		for x in range(52, 55):
			for y in range(6, z + 2):
				tm.set_ground(x, y, G.SEA if y < z else G.BEACH)
				tm.set_height(x, y, 0)


static func ensure_starters(tm: Map, budget: Budget) -> void:
	# The two lawns and the approach are kept empty even after the random scatter.
	var po := tm.get_plaza_origin()
	var plots := [Rect2i(50, po.y + 7, 3, 3), Rect2i(58, po.y + 7, 3, 3)]
	var split: bool = tm.layout_id == 4 or tm.landmarks.gen_params.land_scale in ["mini", "small"]
	var crossings := [Rect2i(33, 52, 12, 1), Rect2i(67, 52, 11, 1), Rect2i(54, 36, 1, 12)]
	var approach := Rect2i(54, po.y + 5, 3, 81 - po.y)
	var minimum := {"rock": 2, "fruit_tree": 5}
	var components := await IsleTileNav.walking_components(tm, budget)
	if budget != null and not await budget.checkpoint():
		return
	var dock := tm.get_airport_tile()
	var mainland := components[Map.idx(dock.x, dock.y)]
	var totals := {"rock": 0, "fruit_tree": 0, "timber": 0}
	var relocate: Array[Dictionary] = []
	var remote: Array[Dictionary] = []
	for entry: Dictionary in tm.placements.values():
		var c := Vector2i(entry.cx, entry.cz)
		var k := String(entry.kind)
		if k in ["hardwood_tree", "cedar_tree"]:
			k = "timber"
		if totals.has(k):
			totals[k] += 1
		var landing: bool = split and (crossings[0].has_point(c) or crossings[1].has_point(c) or crossings[2].has_point(c))
		if plots[0].has_point(c) or plots[1].has_point(c) or ((landing or approach.has_point(c)) and entry.get("blocking", true)):
			relocate.append(entry)
		elif minimum.has(k):
			# Count gatherable resources, not arbitrary proximity to the plaza.
			if mainland != 0 and DIRS.any(func(d): return Map.in_bounds(c.x + d.x, c.y + d.y) and components[Map.idx(c.x + d.x, c.y + d.y)] == mainland):
				minimum[k] -= 1
			else:
				remote.append(entry)
	for entry in remote:
		if minimum[entry.kind] > 0:
			relocate.append(entry)
			minimum[entry.kind] -= 1
	for kind: String in totals:
		var count := int({"rock": 6, "fruit_tree": 14, "timber": 24}[kind])
		for i in range(totals[kind], count):
			var fruit := kind == "fruit_tree"
			relocate.append({"id": "reserve_%s_%d" % [kind, i], "kind": "hardwood_tree" if kind == "timber" else kind,
				"def_id": "natural_rock" if kind == "rock" else ("tree_" + tm.native_fruit if fruit else "tree_hardwood"),
				"blocking": true, "meta": {"fruit_kind": tm.native_fruit if fruit else "", "fruit_count": 3 if fruit else 0, "growth_stage": 4}})
	if relocate.is_empty():
		return
	var spots: Array[Vector2i] = []
	var lawn := Rect2i(po.x - 6, po.y - 5, 18, 16)
	for z in range(po.y - 10, po.y + 16):
		if budget != null and not await budget.checkpoint():
			return
		for x in range(po.x - 11, po.x + 17):
			var c := Vector2i(x, z)
			if lawn.has_point(c) or plots[0].grow(1).has_point(c) or plots[1].grow(1).has_point(c) or approach.has_point(c):
				continue
			if split and (crossings[0].has_point(c) or crossings[1].has_point(c) or crossings[2].has_point(c)):
				continue
			if tm.is_bridge_or_abutment_cell(x, z) or tm.is_ramp_or_approach_cell(x, z):
				continue
			if tm.get_ground(x, z) == G.GRASS and tm.get_height(x, z) == 1 and tm.get_any_placement_at(x, z).is_empty() and mainland != 0 and components[Map.idx(x, z)] == mainland:
				spots.append(c)
	for entry in relocate:
		var moved := entry.duplicate(true)
		while not spots.is_empty():
			var dest: Vector2i = spots.pop_at(spots.size() / 2)
			moved.cx = dest.x
			moved.cz = dest.y
			var ok := tm.update_placement(entry.id, moved) if tm.placements.has(entry.id) else tm.add_placement(moved)
			if ok:
				break
