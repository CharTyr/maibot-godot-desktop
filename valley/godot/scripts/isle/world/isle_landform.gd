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


static func shape(tm: Map, p: Dictionary, budget: Budget, plan: LakePlan) -> void:
	if tm.is_lake():
		await _shape_lake(tm, p, budget, plan)
		return
	await _shape_island(tm, p, budget)


static func _shape_island(tm: Map, p: Dictionary, budget: Budget) -> void:
	var layout := tm.layout_id
	var density := WATER.find(p.water_density)
	var channel := density + 2
	var split: bool = layout == 4 or p.land_scale in ["mini", "small"]
	var hill := RELIEF.find(p.relief)
	var scores := PackedFloat32Array()
	var inner := Rect2i(6, 6, 100, 84)
	var west := 38 - layout % 3
	var east := 70 + layout % 3
	# Keep a straight crossing at each marked landing. Away from
	# those points the channels follow the outer headlands.
	var north_cut := PackedInt32Array()
	for x in Map.WIDTH:
		north_cut.append(40 + roundi(2.4 * sin((x - 54) * 0.21) * sin((x - 54) * 0.09 + layout)))
	for z in range(6, 90):
		if budget != null and not await budget.checkpoint():
			return
		var dz := (z - 49.0) / 41.0
		var bend := sin(z * 0.16 + layout) * 0.065
		var drift := sin((z - 52) * 0.13)
		var west_cut := west + roundi(2.6 * drift * cos(z * 0.11 + layout))
		var east_cut := east + roundi(2.6 * drift * sin(z * 0.12 + layout))
		for x in range(6, 106):
			var dx := (x - 55.0) / 49.0
			var score := (dx + bend) * (dx + bend) + dz * dz
			score += 0.036 * sin(x * 0.21 + layout * 2.0) + 0.025 * cos(z * 0.31 + x * 0.12)
			# The area quantile below compensates for each inlet by growing
			# the opposite shore. Keep the central crossing corridor intact.
			match layout:
				0: # Broad twin estuaries around a central spit.
					score += 0.16 * maxf(dz, 0.0) * cos((x - 35) * 0.16)
				1: # A hooked eastern headland above a sheltered bay.
					score += 0.35 * maxf(dx, 0.0) * cos((z - 57) * 0.14)
				2: # Two western promontories and a long eastern ridge.
					score += 0.46 * maxf(-dx, 0.0) * cos((z - 44) * 0.18) + 0.24 * dx * dz
				3: # A deep northern bite between two arms.
					score += 0.76 * maxf(-dz, 0.0) * exp(-dx * dx * 12.0)
				4: # Scalloped reef islands.
					score += 0.15 * sin(x * 0.24) * cos(z * 0.22) * minf(1.0, score * 3.0)
				5: # Lagoon behind a broad southern sandbar.
					score += 0.44 * absf(dx) * cos((z - 37) * 0.16)
					if Vector2((x - 55.0) / 10.0, (z - 29.0 + 1.2 * sin(x * 0.32)) / 5.0).length_squared() < 1.0:
						score = 9.0
			if split and ((x >= west_cut and x < west_cut + channel) or (x >= east_cut and x < east_cut + channel) or (x >= west_cut and x < east_cut and z >= north_cut[x] and z < north_cut[x] + channel)):
				score = 9.0
			scores.append(score)
	var sorted := scores.duplicate()
	sorted.sort()
	# Larger footprints lose more dry ground to the longer rivers and coves.
	var reserve := int({"mini": 40, "small": 92, "medium": 156, "large": 225}[p.land_scale])
	var cutoff := sorted[int(float(AREA[p.land_scale]) * scores.size()) + reserve + density * 50]
	for z in range(Map.HEIGHT):
		if budget != null and not await budget.checkpoint():
			return
		for x in range(Map.WIDTH):
			var c := Vector2i(x, z)
			var land := inner.has_point(c) and scores[(z - 6) * 100 + x - 6] <= cutoff
			var wave := roundi(2.4 * sin(x * 0.18 + layout))
			var h := 1
			if z <= 29 + hill * 4 + wave and (hill > 0 or absi(x - 53) < 7):
				h = 2
				if hill > 0 and z <= 13 + hill * 7 + wave:
					h = 3
			tm.set_ground(x, z, G.GRASS if land else G.SEA)
			tm.set_height(x, z, h if land else 0)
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
					tm.set_ground(x, z, G.ROCK_SHORE if z < 22 else G.BEACH)
					tm.set_height(x, z, 0)
					break
	var po := tm.get_plaza_origin()
	for z in range(po.y - 6, 86):
		var half_w := 11 if z <= po.y + 10 else maxi(3, 11 - (z - po.y - 10))
		for x in range(55 - half_w, 56 + half_w):
			var plaza := Rect2i(po, Vector2i(6, 5)).has_point(Vector2i(x, z))
			var shore := z >= 84
			tm.set_ground(x, z, G.PLAZA if plaza else (G.BEACH if shore else G.GRASS))
			tm.set_height(x, z, 0 if shore else 1)
			if plaza:
				tm.set_path(x, z, Map.PathKind.TERRACOTTA)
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
		var bank := 46 + roundi(cos((z - 52) * 0.64))
		for x in range(bank - 1, bank + 3):
			tm.set_height(x, z, 1)
			tm.set_ground(x, z, G.RIVER if x == bank or x == bank + 1 else G.GRASS)
	for i in range(density + 1):
		var center := Vector2i(62 + i % 2 * 3, 46 + i * 6)
		for z in range(center.y - 1, center.y + 2):
			for x in range(center.x - 2, center.x + 3):
				if (x - center.x) ** 2 + 2 * (z - center.y) ** 2 <= 4 and tm.get_ground(x, z) == G.GRASS and not Rect2i(58, po.y + 7, 3, 3).has_point(Vector2i(x, z)):
					tm.set_ground(x, z, G.POND)
	if density > 0:
		for x in range(43, 48):
			if tm.get_ground(x, 49) == G.GRASS:
				tm.set_ground(x, 49, G.RIVER)
	_stamp_island_pier(tm)


# The inlet depths differ on the two sides of the seaplane landing.
const ISLAND_COVES := [Vector2i(8, 6), Vector2i(5, 13), Vector2i(12, 4),
	Vector2i(6, 15), Vector2i(11, 9), Vector2i(13, 13)]


static func shape_arrival_coast(tm: Map) -> void:
	var po := tm.get_plaza_origin()
	var dock := tm.get_airport_tile()
	var depths: Vector2i = ISLAND_COVES[tm.layout_id]
	var turn := 1 if depths.x > depths.y else -1
	# Taper the two sandy coves into the existing coast before the river mouths.
	for dx in range(-13, 14):
		var x := dock.x + dx
		var side_depth := depths.x if dx < 0 else depths.y
		var t := clampf((absf(dx) - 3.0) / 10.0, 0.0, 1.0)
		var inlet := sin(t * PI)
		var shore := dock.y - 1 - roundi(side_depth * inlet * inlet)
		# Keep dry shoulders on the spit for the two coconut palms.
		if absi(dx) <= 5:
			shore = maxi(shore, dock.y - 1 - maxi(0, absi(dx) - 3))
		var sand := 4 + roundi(1.3 * cos((0.0 if dx in [-1, 0] else float(dx)) * 0.6 + tm.layout_id))
		for z in range(po.y + 11, 90):
			var g := tm.get_ground(x, z)
			if g == G.AIRPORT_DOCK or g == G.RIVER or g == G.POND:
				continue
			if absi(dx) > 5 and g == G.SEA:
				continue
			if z > shore:
				tm.set_ground(x, z, G.SEA)
				tm.set_height(x, z, 0)
			elif z > shore - sand or (absi(dx) >= 3 and z >= dock.y - 4):
				tm.set_ground(x, z, G.BEACH)
				tm.set_height(x, z, 0)
			elif absi(dx) <= 5:
				tm.set_ground(x, z, G.GRASS)
				tm.set_height(x, z, 1)
	# Curve inland around the deeper cove, then straighten back onto the dock centerline before the sand.
	var start_z := po.y + 11
	var grass_end_z := start_z
	for z in range(start_z, dock.y):
		if tm.get_ground(dock.x - 1, z) == G.GRASS and tm.get_ground(dock.x, z) == G.GRASS:
			grass_end_z = z
		else:
			break
	var bend_end := maxi(start_z + 2, grass_end_z - 1)
	var prev := dock.x - 1
	for z in range(start_z, dock.y):
		var left := dock.x - 1
		if z < bend_end:
			var t := float(z - start_z + 1) / float(bend_end - start_z + 1)
			left += turn * roundi(2.0 * sin(PI * t))
		for x in range(dock.x - 4, dock.x + 5):
			var on_trail := z <= grass_end_z and x >= mini(prev, left) and x <= maxi(prev, left) + 1
			tm.set_path(x, z, Map.PathKind.DIRT if on_trail and tm.get_ground(x, z) == G.GRASS else Map.PathKind.NONE)
		prev = left


static func _lake_border_tips(layout: int) -> Vector2i:
	## Southern shoreline rows where the outer W/E alpine mountain headlands step smoothly into the lake.
	match layout:
		0: return Vector2i(83, 83)
		1: return Vector2i(84, 84)
		2: return Vector2i(84, 82)
		3: return Vector2i(82, 82)
		4: return Vector2i(82, 82)
		_: return Vector2i(83, 83)


static func _lake_border_cell(x: int, z: int, sz_w: int, sz_e: int) -> Vector2i:
	## Returns Vector2i(ground, height) for any outer border cell (x < 6, x >= 106, z < 6, or z >= 90).
	if z >= 90:
		return Vector2i(G.SEA, 0)
	if z < 6:
		return Vector2i(G.GRASS, 3)
	var sz := sz_w if x < 6 else sz_e
	if z <= sz - 4:
		return Vector2i(G.GRASS, 3)
	if z == sz - 3:
		return Vector2i(G.GRASS, 2)
	if z == sz - 2:
		return Vector2i(G.GRASS, 1)
	if z <= sz:
		return Vector2i(G.ROCK_SHORE, 0)
	return Vector2i(G.SEA, 0)


static func _lake_channel_centers(x: int, z: int, layout: int) -> Vector3:
	## Curved organic lake channels for archipelago / 千岛松汀 layouts (never ruler-straight).
	var fx := float(x)
	var fz := float(z)
	var phase := float(layout) * 1.15
	# Pin exact crossing centers at (39.5, 52), (69.5, 52), and (54, 40.5) so vault straits align cleanly.
	var cw := 39.5 + sin((fz - 52.0) * 0.13) * 2.6 + cos((fz - 52.0) * 0.06 + phase) * 1.1 - cos(phase) * 1.1
	var ce := 69.5 - sin((fz - 52.0) * 0.13) * 2.6 + sin((fz - 52.0) * 0.06 + phase) * 1.1 - sin(phase) * 1.1
	var cn := 40.5 + sin((fx - 54.0) * 0.14) * 2.0 + cos((fx - 54.0) * 0.07 + phase) * 0.9 - cos(phase) * 0.9
	return Vector3(cw, ce, cn)


static func _is_lake_seam_apron(x: int, z: int, sz_w: int, sz_e: int) -> bool:
	## Minimum inner rim anchoring the playable basin smoothly to the W/N/E L3 mountain border (zero moat, zero sheer cliff).
	if z <= 7:
		return true
	if x <= 7 and z <= sz_w - 4:
		return true
	if x >= 104 and z <= sz_e - 4:
		return true
	if (x == 6 and z == sz_w - 3) or (x == 105 and z == sz_e - 3):
		return true
	return false


const LEGACY_PENINSULA_LAYOUT := 3
const LEGACY_VALLEY_MEADOW := Rect2i(49, 39, 10, 10)
const LEGACY_PENINSULA_PROFILE := [18, 3, -11, -3, 14, 29, 26, -9, -14, 4, 17]

# South-facing shoreline samples from west to east, ten tiles apart. The
# village sits on the inside of the arc, between the two creek corridors.
const LAKE_PROFILES := [
	[81, 75, 62, 54, 46, 44, 54, 62, 66, 70, 80], # 松岚湖
	[80, 64, 66, 55, 51, 49, 52, 54, 62, 75, 81], # 双溪湖
	[81, 75, 71, 57, 52, 51, 54, 49, 54, 67, 80], # 枫林湖
	[80, 76, 64, 51, 45, 43, 45, 53, 68, 78, 80], # 月湾湖 (unused; layout 3 uses peninsula preset)
	[], # 千岛松汀
	[79, 68, 54, 45, 59, 56, 62, 48, 52, 68, 80], # 叠翠半岛
]


class LakePlan:
	# Transient geometry shared by terrain, trails and scatter. Saves keep the
	# resulting tiles and landmarks, never a second copy of the building rules.
	var split: bool
	var peninsula: bool
	var shore := PackedInt32Array()
	var plaza: Vector2i
	var dock: Vector2i
	var meadow: Rect2i
	var yards: Array[Rect2i] = []
	var street: Rect2i
	var channel: int
	var spur: Vector2i

	func in_clearing(c: Vector2i) -> bool:
		return meadow.has_point(c) or yards[0].has_point(c) or yards[1].has_point(c)

	func lowest_bank(x: int, width: int) -> int:
		var bank := 90
		for i in range(x, x + width):
			bank = mini(bank, shore[i])
		return bank


static func _legacy_peninsula_profile(x: int) -> float:
	var section := (x - 6) / 10
	var t := float((x - 6) % 10) * 0.1
	return lerpf(LEGACY_PENINSULA_PROFILE[section], LEGACY_PENINSULA_PROFILE[section + 1], smoothstep(0.0, 1.0, t))


static func _shore_sample(profile: Array, x: int) -> float:
	# A smooth tangent through each sample keeps headlands round without
	# flattening a run of shore at every control point.
	var k := (x - 6) / 10
	var t := float((x - 6) % 10) / 10.0
	return cubic_interpolate(profile[k], profile[k + 1], profile[maxi(0, k - 1)], profile[mini(10, k + 2)], t)


static func lake_plan(p: Dictionary, phase: float) -> LakePlan:
	var plan := LakePlan.new()
	var layout := int(p.layout_idx)
	var density := WATER.find(p.water_density)
	plan.channel = 2 + density
	plan.split = layout == 4 or p.land_scale in ["mini", "small"]
	plan.peninsula = layout == LEGACY_PENINSULA_LAYOUT
	if plan.peninsula:
		plan.plaza = Vector2i(50, 52)
		plan.dock = Vector2i(55, 86)
		plan.yards = [Rect2i(50, 59, 3, 4), Rect2i(58, 59, 3, 4)]
		plan.meadow = Rect2i(50, 45, 8, 5) if plan.split else LEGACY_VALLEY_MEADOW
		plan.street = Rect2i(52, 57, 7, 29)
		plan.spur = Vector2i(32, 53) if plan.split else Vector2i(67, 69)
		return plan
	var center := 55 if plan.split else int([51, 56, 45, 56, 55, 54][layout])
	var side := 1 if (layout in [0, 4] or (layout == 2 and not plan.split)) else -1
	var half := 12 if plan.split else 18
	var dock_x := center + side * (9 if plan.split else 14)
	plan.shore.resize(Map.WIDTH)
	var island_bank := float({"mini": 62, "small": 65, "medium": 69, "large": 74}[p.land_scale])
	var profile := PackedFloat32Array()
	var total := 0.0
	for x in range(6, 106):
		var z: float
		if plan.split:
			var u := float(x - center) / 12.0
			match layout:
				0: # 松岚湖: opens west, sweeps south toward the eastern pine cape.
					z = island_bank + 2.6 * u + 2.4 * u * u
				1: # 双溪湖: balanced twin-wing bay.
					z = island_bank + 3.4 * u * u - 1.0 * cos(clampf(u, -1.0, 1.0) * PI)
				2: # 枫林湖: mirror of 松岚湖, sweeps south toward the western maple cape.
					z = island_bank - 2.6 * u + 2.4 * u * u
				4: # 千岛松汀: compact convex pine islet shore.
					z = island_bank + 1.5 - 1.4 * u * u + 1.2 * u
				_: # 叠翠半岛: recessed amphitheater cove framed by flanking headlands.
					z = island_bank + 5.8 * u * u - 0.8 * u
		else:
			z = _shore_sample(LAKE_PROFILES[layout], x)
		# Broad variations for the walk, smaller folds at the wooded tips.
		var wild := smoothstep(12.0, 30.0, absf(x - center))
		z += sin(x * 0.22 + phase) * 1.15 + wild * (1.6 * sin(x * 0.43 + layout) + 0.8 * cos(x * 0.72 + phase))
		profile.append(z)
		total += z - 5.0
	# Offset the whole bay to compensate for the streams without changing its curvature.
	var target := 8400.0 * float(AREA[p.land_scale]) + 140.0 + 90.0 * density + (45.0 if layout == 1 else 0.0)
	var shift := 0.0 if plan.split else (target - total) / 100.0
	for x in range(6, 106):
		var z := roundi(profile[x - 6] + shift)
		if plan.split and absi(x - center) <= half + 1:
			z = maxi(z, 60)
		plan.shore[x] = mini(z, 87 - roundi(1.5 * (1.0 + sin(x * 0.31 + phase))))
	# Two-tile trail follows a continuous edge. Ease into a level ferry landing.
	var landing := mini(plan.shore[dock_x], 84)
	for dir: int in [-1, 1]:
		var last := landing
		for i in range(half + absi(center - dock_x) + 2):
			var x := dock_x + i * dir
			if absi(x - center) > half + 1:
				break
			last = landing if i <= 3 else clampi(plan.shore[x], last - 1, last + 1)
			plan.shore[x] = last
	plan.dock = Vector2i(dock_x, landing + 1)
	var ridge_x := int([16, 87, 23, 87, 32, 23][layout])
	var split_spurs := [Vector2i(86, 62), Vector2i(55, 22), Vector2i(24, 60), Vector2i(32, 53), Vector2i(20, 27), Vector2i(22, 56)]
	plan.spur = split_spurs[layout] if plan.split else Vector2i(ridge_x, mini(65, plan.shore[ridge_x] - 5))
	# Leave the two-tile plaza buffer and the wider south-facing house apron free.
	var px := center + (-1 if side < 0 else -5)
	if not plan.split:
		px = center + (2 if side < 0 else -7)
	plan.plaza = Vector2i(px, plan.lowest_bank(px, 6) - 9)
	var width := 5 if plan.split else 8
	var depth := 6 if plan.split else 8
	var west := center - half if side > 0 else px - width - 2
	var east := px + 9 if side > 0 else center + half - width + 1
	for x: int in [west, east]:
		var top := plan.lowest_bank(x, width) - depth - 3
		plan.yards.append(Rect2i(x, top, width, depth))
	var back := mini(plan.plaza.y, mini(plan.yards[0].position.y, plan.yards[1].position.y))
	if plan.split:
		plan.meadow = Rect2i(49, 45, 12, mini(10, back - 46))
	else:
		plan.meadow = Rect2i(center - 8, back - 13, 16, 12)
	plan.street = Rect2i(center - half, back - 1, 2 * half + 1, 90 - back)
	return plan


static func _shape_lake(tm: Map, p: Dictionary, budget: Budget, plan: LakePlan) -> void:
	if plan.peninsula:
		await _shape_lake_peninsula(tm, p, budget, plan)
		return
	var layout := tm.layout_id
	var hill := RELIEF.find(p.relief)
	var tips := _lake_border_tips(layout)
	var compact: bool = p.land_scale in ["mini", "small"]
	var scores := PackedFloat32Array()
	var cutoff := 0.0
	if plan.split:
		scores = await _islet_scores(p, plan, tips, budget)
		if budget != null and budget.cancelled:
			return
		var sorted := scores.duplicate()
		sorted.sort()
		var streams := 25 if p.land_scale == "mini" else (85 if compact else 160)
		cutoff = sorted[int(float(AREA[p.land_scale]) * scores.size()) + streams]
	for z in Map.HEIGHT:
		if budget != null and not await budget.checkpoint():
			return
		for x in Map.WIDTH:
			if x < 6 or x >= 106 or z < 6 or z >= 90:
				var bc := _lake_border_cell(x, z, tips.x, tips.y)
				tm.set_ground(x, z, bc.x)
				tm.set_height(x, z, bc.y)
				continue
			var land := z <= plan.shore[x] or _is_lake_seam_apron(x, z, tips.x, tips.y)
			if plan.split:
				land = scores[(z - 6) * 100 + x - 6] <= cutoff
			if not land:
				tm.set_ground(x, z, G.SEA)
				continue
			tm.set_ground(x, z, G.GRASS)
			tm.set_height(x, z, _lake_elevation(x, z, layout, hill, compact, tips, plan))

	for z in range(6, 90):
		if budget != null and not await budget.checkpoint():
			return
		for x in range(6, 106):
			if tm.get_ground(x, z) != G.GRASS or _is_lake_seam_apron(x, z, tips.x, tips.y):
				continue
			# A side channel can touch the back garden on a narrow islet.
			if plan.in_clearing(Vector2i(x, z)) or (plan.split and x in [54, 55] and z in [39, 40 + plan.channel]):
				continue
			for d: Vector2i in DIRS:
				if tm.get_ground(x + d.x, z + d.y) != G.SEA:
					continue
				var rock := sin(x * 0.26 + z * 0.14 + layout * 1.9) + 0.55 * cos(x * 0.11 - z * 0.09) > -0.2
				tm.set_ground(x, z, G.ROCK_SHORE if rock else G.GRASS)
				tm.set_height(x, z, 0 if rock else 1)
				break
	_stamp_waterfront(tm, plan)


static func _shape_lake_peninsula(tm: Map, p: Dictionary, budget: Budget, plan: LakePlan) -> void:
	## Preserved south-jutting peninsula & pine-spur Lake District preset (layout 3: 月湾湖).
	var W := Map.WIDTH
	var H := Map.HEIGHT
	var layout := tm.layout_id
	var scale_name := String(p.land_scale)
	var density := WATER.find(p.water_density)
	var channel := plan.channel
	var split := plan.split
	var hill := RELIEF.find(p.relief)
	var tips := _lake_border_tips(layout)
	var sz_w := tips.x
	var sz_e := tips.y
	var po := plan.plaza
	var compact_scale := scale_name in ["mini", "small"]
	var scores := PackedFloat32Array()
	scores.resize(8400)

	var w_strait_x0 := 39
	var w_strait_x1 := w_strait_x0 + channel - 1
	var e_strait_x0 := 69
	var e_strait_x1 := e_strait_x0 + channel - 1
	var n_strait_z0 := 40
	var n_strait_z1 := n_strait_z0 + channel - 1

	var profile := PackedFloat32Array()
	if not split:
		for x in range(6, 106):
			profile.append(_legacy_peninsula_profile(x))

	for z in range(6, 90):
		if budget != null and not await budget.checkpoint():
			return
		var fz := float(z)
		var nz := (fz - 6.0) / 84.0
		var d_n := fz - 6.0
		var arm_w := clampf((float(sz_w - 3) - fz) / 11.0, 0.0, 1.0)
		var arm_e := clampf((float(sz_e - 3) - fz) / 11.0, 0.0, 1.0)
		var row_off := (z - 6) * 100
		for x in range(6, 106):
			var fx := float(x)
			var d_w := fx - 6.0
			var d_e := 105.0 - fx
			var idx_s := row_off + (x - 6)

			var in_plaza_core := (z >= po.y - 2 and z <= po.y + 10 and x >= 49 and x <= 61)
			var in_approach_core := (z > po.y + 10 and z <= 85 and absi(x - 55) <= maxi(3, 6 - int((z - po.y - 10) * 0.16)))
			if z >= po.y + 7 and z <= 82 and not split:
				# Buildable strip at the foot of the wooded eastern headland.
				var offset := x - 55
				if offset >= -6 and offset <= 17 and z <= 83 - roundi(0.029 * offset * offset):
					scores[idx_s] = -100.0
					continue
			var in_ramp_core := (z >= 27 and z <= 34 and x >= 50 and x <= 57) if split else (z >= 14 and z <= 27 and x >= 49 and x <= 58)
			if _is_lake_seam_apron(x, z, sz_w, sz_e) or in_plaza_core or in_approach_core or in_ramp_core:
				scores[idx_s] = -100.0
				continue

			if z >= 88 or (z >= 86 and absi(x - 55) <= 3):
				scores[idx_s] = 100.0
				continue

			if not split:
				var bend := 1.8 * sin(fx * 0.25 + fz * 0.14 + layout) + 1.1 * cos(fx * 0.44 - fz * 0.21)
				var shoulder := 3.2 * sin(fx * 0.12 - fz * 0.13 + layout)
				scores[idx_s] = (fz - profile[x - 6] + bend + shoulder) / 84.0
				continue

			var cape_w := 1.0 + 0.35 * sin(fz * 0.17 + float(layout) * 1.3) + 0.20 * cos(fz * 0.29)
			var cape_e := 1.0 + 0.35 * cos(fz * 0.16 + float(layout) * 1.1) + 0.20 * sin(fz * 0.27)
			var ring_w := (0.72 if compact_scale else 0.98) * exp(-d_w / ((7.5 if compact_scale else 14.5) * cape_w)) * arm_w
			var ring_e := (0.72 if compact_scale else 0.98) * exp(-d_e / ((7.5 if compact_scale else 14.5) * cape_e)) * arm_e
			var ring_n := (0.90 if compact_scale else 1.24) * exp(-d_n / (10.5 if compact_scale else 18.5))
			var score := nz * 1.48 - ring_n - ring_w - ring_e
			score += 0.085 * sin(fx * 0.14 + float(layout) * 1.7 + sin(fz * 0.085) * 1.3)
			score += 0.065 * cos(fz * 0.16 - fx * 0.075 + float(layout) * 2.3)
			score += 0.040 * sin(fx * 0.28 + fz * 0.22 + float(layout) * 0.9)

			var penin_w := 11.8 if compact_scale else 14.5
			score -= (0.95 if compact_scale else 0.62) * exp(-pow((fx - 55.0) / penin_w, 2.0) - pow((fz - 59.0) / 16.5, 2.0))
			score -= 0.42 * exp(-pow((fx - 55.0) / 7.5, 2.0) - pow((fz - 79.0) / 8.5, 2.0))
			score += 0.78 * exp(-pow((fx - 32.0) / 11.5, 2.0) - pow((fz - 70.0) / 18.0, 2.0))
			score += 0.78 * exp(-pow((fx - 80.0) / 11.5, 2.0) - pow((fz - 70.0) / 18.0, 2.0))
			score -= 0.34 * exp(-pow((fx - 55.0) / 11.0, 2.0)) * clampf((84.0 - fz) / 24.0, 0.0, 1.0)

			var west_islet := Vector2((fx - 32.5) / 7.8, (fz - 52.0) / 9.2).length_squared()
			var east_islet := Vector2((fx - 78.5) / 7.8, (fz - 52.0) / 9.2).length_squared()
			var north_islet := Vector2((fx - 54.5) / 9.5, (fz - 33.5) / 6.8).length_squared()
			var center_island := Vector2((fx - 55.0) / 12.5, (fz - 56.5) / 11.5).length_squared()
			score -= 1.55 * exp(-west_islet) + 1.55 * exp(-east_islet) + 1.45 * exp(-north_islet) + 1.35 * exp(-center_island)

			var w_core := Vector2((fx - 34.5) / 4.2, (fz - 52.0) / 3.8).length_squared() <= 1.0 and x < w_strait_x0
			var e_core := Vector2((fx - 76.5) / 4.2, (fz - 52.0) / 3.8).length_squared() <= 1.0 and x > e_strait_x1
			var n_core := Vector2((fx - 54.5) / 4.8, (fz - 34.5) / 4.8).length_squared() <= 1.0 and z < n_strait_z0
			var c_w_head := Vector2((fx - 46.0) / 3.5, (fz - 53.0) / 4.5).length_squared() <= 1.0 and x > w_strait_x1
			var c_e_head := Vector2((fx - 65.0) / 3.5, (fz - 53.0) / 4.5).length_squared() <= 1.0 and x < e_strait_x0
			var c_n_head := Vector2((fx - 54.5) / 4.5, (fz - 48.0) / 4.5).length_squared() <= 1.0 and z > n_strait_z1
			if w_core or e_core or n_core or c_w_head or c_e_head or c_n_head:
				scores[idx_s] = -80.0
				continue

			var in_w_strait := (z >= 50 and z <= 54 and x >= w_strait_x0 and x <= w_strait_x1)
			var in_e_strait := (z >= 50 and z <= 54 and x >= e_strait_x0 and x <= e_strait_x1)
			var in_n_strait := (x >= 52 and x <= 56 and z >= n_strait_z0 and z <= n_strait_z1)
			if in_w_strait or in_e_strait or in_n_strait:
				scores[idx_s] = 90.0
				continue

			var ch := _lake_channel_centers(x, z, layout)
			var widen_w := 1.0 + 0.65 * clampf(absf(fz - 52.0) / 18.0, 0.0, 1.0)
			var widen_n := 1.0 + 0.55 * clampf(absf(fx - 54.0) / 14.0, 0.0, 1.0)
			var half_ch_w := float(channel) * 0.5 * widen_w + 0.15
			var half_ch_n := float(channel) * 0.5 * widen_n + 0.15
			var in_w_ch := (z >= 26 and z <= 84 and absf(fx - ch.x) <= half_ch_w)
			var in_e_ch := (z >= 26 and z <= 84 and absf(fx - ch.y) <= half_ch_w)
			var in_n_ch := (x >= int(ch.x) - 1 and x <= int(ch.y) + 1 and absf(fz - ch.z) <= half_ch_n)
			if in_w_ch or in_e_ch or in_n_ch:
				score = maxf(score, 6.0)
			scores[idx_s] = score

	var sorted := scores.duplicate()
	sorted.sort()
	var pad_scale := 0.20 if scale_name == "mini" else (0.50 if scale_name == "small" else (0.85 if scale_name == "medium" else 1.0))
	var stream_pad := roundi(float(105 + density * 90) * pad_scale)
	var cut_idx := clampi(int(float(AREA[scale_name]) * float(scores.size())) + stream_pad, 0, scores.size() - 1)
	var cutoff := sorted[cut_idx]

	for z in range(H):
		if budget != null and not await budget.checkpoint():
			return
		for x in range(W):
			tm.set_path(x, z, Map.PathKind.NONE)
			if x < 6 or x >= W - 6 or z < 6 or z >= 90:
				var bc := _lake_border_cell(x, z, sz_w, sz_e)
				tm.set_ground(x, z, bc.x)
				tm.set_height(x, z, bc.y)
				continue
			if scores[(z - 6) * 100 + (x - 6)] > cutoff:
				tm.set_ground(x, z, G.SEA)
				tm.set_height(x, z, 0)
				continue
			tm.set_ground(x, z, G.GRASS)
			tm.set_height(x, z, _lake_peninsula_elevation(x, z, layout, hill, compact_scale, split, sz_w, sz_e, po))

	for z in range(6, 90):
		if budget != null and not await budget.checkpoint():
			return
		for x in range(6, 106):
			if tm.get_ground(x, z) != G.GRASS or _is_lake_seam_apron(x, z, sz_w, sz_e):
				continue
			if split and x in [54, 55] and z in [39, 40 + channel]:
				continue
			var touches_sea := false
			for d: Vector2i in DIRS:
				if tm.get_ground(x + d.x, z + d.y) == G.SEA:
					touches_sea = true
					break
			if not touches_sea:
				continue
			var bank_n := sin(float(x) * 0.26 + float(z) * 0.14 + float(layout) * 1.9) + cos(float(x) * 0.11 - float(z) * 0.09) * 0.55
			var near_ferry := absi(x - 55) <= 6 and z >= 82
			var on_crossing := split and ((z == 52 and ((x >= 36 and x <= 45) or (x >= 66 and x <= 75))) or (x == 54 and z >= 38 and z <= 46))
			if near_ferry or on_crossing or bank_n > -0.20:
				tm.set_ground(x, z, G.ROCK_SHORE)
				tm.set_height(x, z, 0)
			else:
				tm.set_height(x, z, 1)

	for z in range(po.y - 2, 86):
		var bend := 0
		if not split and z > po.y + 10 and z < 82:
			var t := float(z - po.y - 10) / float(82 - (po.y + 10))
			bend = -roundi(1.8 * sin(PI * t))
		var half_w := 6 if z <= po.y + 10 else maxi(3, 6 - int((z - po.y - 10) * 0.16))
		for x in range(55 - half_w, 56 + half_w):
			var in_plaza := Rect2i(po, Vector2i(6, 5)).has_point(Vector2i(x, z))
			var in_lawns := plan.yards[0].has_point(Vector2i(x, z)) or plan.yards[1].has_point(Vector2i(x, z))
			var shore := z >= 84
			if in_plaza:
				tm.set_ground(x, z, G.PLAZA)
				tm.set_height(x, z, 1)
				tm.set_path(x, z, Map.PathKind.STONE)
			elif in_lawns:
				tm.set_ground(x, z, G.GRASS)
				tm.set_height(x, z, 1)
				tm.set_path(x, z, Map.PathKind.NONE)
			elif shore:
				tm.set_ground(x, z, G.ROCK_SHORE)
				tm.set_height(x, z, 0)
				if x in [54, 55]:
					tm.set_path(x, z, Map.PathKind.STONE)
			else:
				tm.set_ground(x, z, G.GRASS)
				tm.set_height(x, z, 1)
				if x - bend in [54, 55] and z >= po.y + 5:
					tm.set_path(x, z, Map.PathKind.DIRT)

	for x in range(52, 59):
		for z in range(86, 90):
			var dock := absi(x - 55) <= 1
			tm.set_ground(x, z, G.AIRPORT_DOCK if dock else G.SEA)
			tm.set_height(x, z, 0)
			if dock:
				tm.set_path(x, z, Map.PathKind.WOOD)

	if split:
		for c: Vector2i in [Vector2i(33, 52), Vector2i(77, 52), Vector2i(54, 36)]:
			if tm.get_ground(c.x, c.y) != G.GRASS:
				tm.set_ground(c.x, c.y, G.GRASS)
			tm.set_height(c.x, c.y, 1)
		for x in range(33, 49):
			if (x < w_strait_x0 or x > w_strait_x1) and tm.get_ground(x, 52) == G.GRASS and tm.get_height(x, 52) > 1:
				tm.set_height(x, 52, 1)
		for x in range(61, 78):
			if (x < e_strait_x0 or x > e_strait_x1) and tm.get_ground(x, 52) == G.GRASS and tm.get_height(x, 52) > 1:
				tm.set_height(x, 52, 1)
		for z in range(35, po.y + 1):
			if (z < n_strait_z0 or z > n_strait_z1) and tm.get_ground(54, z) == G.GRASS and tm.get_height(54, z) > 1:
				tm.set_height(54, z, 1)


static func _lake_peninsula_elevation(x: int, z: int, layout: int, hill: int, compact_scale: bool, split: bool, sz_w: int, sz_e: int, po: Vector2i) -> int:
	var W := Map.WIDTH
	var fx := float(x)
	var fz := float(z)
	var edge := mini(z, mini(x, W - 1 - x))
	var sz_side := sz_w if x < W / 2 else sz_e
	var on_l3_wall := (z == 6) or (x == 6 and z <= sz_w - 4) or (x == W - 7 and z <= sz_e - 4)
	if on_l3_wall:
		if hill >= 1 and z < sz_side - 6:
			var spur0 := sin(fx * 0.16 + fz * 0.17 + float(layout) * 1.3) + cos(fx * 0.09 - fz * 0.11) * 0.7
			if spur0 > (0.15 if compact_scale else -0.35):
				return 3
		return 2
	if (z == 7) or (x == 7 and z <= sz_w - 4) or (x == W - 8 and z <= sz_e - 4):
		if hill == 0:
			return 1
		var spur1 := sin(fx * 0.15 + fz * 0.17 + float(layout) * 1.4) + cos(fx * 0.08 - fz * 0.11) * 0.65
		if hill == 2 and z < sz_side - 7 and spur1 > -0.25:
			return 3
		return 2 if z < sz_side - 5 else 1

	if z >= po.y - 3 and z <= po.y + 10 and x >= mini(po.x - 4, 49) and x <= maxi(po.x + 10, 61):
		return 1
	if not split and LEGACY_VALLEY_MEADOW.has_point(Vector2i(x, z)):
		return 1
	if z >= 84 or (z > po.y + 10 and absi(x - 55) <= 3):
		return 1

	var spur := sin(fx * 0.15 + fz * 0.17 + float(layout) * 1.4) * 2.2 + cos(fx * 0.08 - fz * 0.11 + float(layout) * 0.5) * 1.35
	var step_n := sin(fx * 0.11 - fz * 0.13 + float(layout)) * 1.4
	var l3_base := 6.0 if hill == 0 else ((7.8 if compact_scale else 9.8) if hill == 1 else (9.8 if compact_scale else 12.8))
	var l2_base := (7.5 if compact_scale else 8.8) if hill == 0 else ((11.5 if compact_scale else 15.2) if hill == 1 else (15.0 if compact_scale else 20.5))
	var l3_lim := roundi(l3_base + spur * (0.45 if hill == 0 else (0.75 if compact_scale else 1.0)))
	var l2_lim := roundi(l2_base + spur * (0.45 if hill == 0 else (0.75 if compact_scale else 1.0)) + step_n * (0.4 if hill == 0 else 1.0))

	var h := 1
	if edge < l3_lim and z < sz_side - 6 and hill > 0:
		h = 3
	elif edge < l2_lim and z < sz_side - 5:
		h = 2

	if hill > 0 and z >= 34:
		var across := 110.0 - fx
		var ridge_x := (43.0 if not split else 32.0) + 2.1 * sin(fz * 0.16 + layout)
		var ridge_z := 69.0 if not split else 53.0
		var width := (8.5 if not split else 4.6) + (hill - 1) * 1.5
		var dist := Vector2((across - ridge_x) / width, (fz - ridge_z) / (11.0 if not split else 6.8)).length_squared()
		if dist < 1.0:
			h = maxi(h, 3 if dist < 0.39 else 2)
		var shelf_edge := 82.0 + 2.5 * sin(fz * 0.19 + layout) - (hill - 1) * 3.0
		if not split and across > shelf_edge and z < 55 + roundi(3.0 * sin(fx * 0.17)):
			h = maxi(h, 2)

	if split:
		var ramp_knoll_r := Vector2((fx - 54.5) / (7.0 if hill == 0 else 9.5), (fz - 28.0) / (3.8 if hill == 0 else 4.8)).length()
		if ramp_knoll_r <= 1.0 and z <= 31:
			h = maxi(h, 2)
	else:
		var spur_depth := 25.0 - absf(fx - 54.0) * 0.55 + sin(fx * 0.22 + float(layout)) * 1.4
		if z <= roundi(spur_depth) and x >= 40 and x <= 68:
			h = maxi(h, 2)

	if hill >= 1 and z >= 12 and z <= 44 and x >= 12 and x <= 99 and not (compact_scale and z > 33):
		var boost := 4 if hill == 2 else 0
		var contour_x := x + roundi(step_n + sin(fz * 0.42 + layout))
		var contour_z := z + roundi(1.9 * sin(fx * 0.24 + layout) + 0.95 * cos(fx * 0.46 + fz * 0.11))
		var dc := Vector2((contour_x - 56.0) * 0.68, contour_z - 22.0).length()
		if dc < 10.5 + float(boost) * 0.6 and contour_z <= 21 + boost:
			h = maxi(h, 3)
		elif dc < 20.0 + float(boost) or z <= 25 + boost:
			h = maxi(h, 2)
	return h


static func _has_lake_bridge_crossing(tm: Map, po: Vector2i, budget: Budget) -> bool:
	for span: int in [4, 5]:
		for cz in range(maxi(18, po.y - 14), mini(Map.HEIGHT - 14, po.y + 22)):
			if budget != null and not await budget.checkpoint():
				return false
			for cx in range(16, Map.WIDTH - 16 - span):
				if not _is_l1_freshwater(tm, cx + 1, cz):
					continue
				if not (_is_l1_bank(tm, cx, cz) and _is_l1_bank(tm, cx, cz + 1)):
					continue
				var ex := cx + span - 1
				if not (_is_l1_bank(tm, ex, cz) and _is_l1_bank(tm, ex, cz + 1)):
					continue
				var ok := true
				for wi in range(1, span - 1):
					if not (_is_l1_freshwater(tm, cx + wi, cz) and _is_l1_freshwater(tm, cx + wi, cz + 1)):
						ok = false
						break
				if ok:
					return true
	return false


static func _is_l1_bank(tm: Map, cx: int, cz: int) -> bool:
	if not Map.in_bounds(cx, cz):
		return false
	if tm.is_boundary_ridge(cx, cz) or tm.is_gatehouse_cell(cx, cz) or tm.is_plaza_landmark_cell(cx, cz) or tm.is_plaza_curb_clearance_cell(cx, cz):
		return false
	return tm.get_ground(cx, cz) == G.GRASS and tm.get_height(cx, cz) == 1


static func _is_l1_freshwater(tm: Map, cx: int, cz: int) -> bool:
	if not Map.in_bounds(cx, cz) or tm.is_boundary_ridge(cx, cz):
		return false
	var g := tm.get_ground(cx, cz)
	return (g == G.RIVER or g == G.POND) and tm.get_height(cx, cz) == 1


static func _seg_dist(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var t := clampf((p - a).dot(ab) / maxf(0.001, ab.length_squared()), 0.0, 1.0)
	return p.distance_to(a + ab * t)


static func _islet_scores(p: Dictionary, plan: LakePlan, tips: Vector2i, budget: Budget) -> PackedFloat32Array:
	# Keep only the true functional village footprints, north bridge and pole narrows pinned,
	# while curving the main island corners, channels and surrounding landforms organically per layout.
	var scores := PackedFloat32Array()
	scores.resize(8400)
	var layout := int(p.layout_idx)
	var width := plan.channel
	var plaza_box := Rect2i(plan.plaza, Vector2i(6, 5)).grow(1)
	var dock := plan.dock
	for z in range(6, 90):
		if budget != null and not await budget.checkpoint():
			return scores
		var fz := float(z)
		var south_flare := smoothstep(53.0, 63.0, fz)
		var north_curve := smoothstep(51.0, 42.0, fz)
		for x in range(6, 106):
			var idx := (z - 6) * 100 + x - 6
			if _is_lake_seam_apron(x, z, tips.x, tips.y):
				scores[idx] = -100.0
				continue
			if z >= 85 or (absi(x - dock.x) <= 3 and z >= dock.y):
				scores[idx] = 90.0
				continue
			# Keep open panoramic lakefront straight south of the village street & fishing jetty.
			if x >= 43 and x <= 67 and z > plan.shore[x]:
				scores[idx] = 90.0
				continue
			var fx := float(x)
			var c := Vector2i(x, z)
			var in_waterfront := x >= 43 and x <= 67 and z >= plan.shore[x] - 3 and z <= plan.shore[x]
			var in_plaza_walk := x in [plan.plaza.x + 2, plan.plaza.x + 3] and z >= plan.plaza.y + 4 and z <= plan.shore[x]
			var in_dock_pad := absi(x - dock.x) <= 2 and z >= dock.y - 4 and z < dock.y
			var in_spine := (x >= 49 and x <= 60 and z >= 45 and z <= plan.shore[x]) or (x >= 47 and x <= 63 and z >= 53 and z <= plan.shore[x])
			var on_bridge_south := x >= 53 and x <= 56 and z >= 40 + width and z <= 45
			var in_village_core := plan.in_clearing(c) or plaza_box.has_point(c) or in_plaza_walk or in_waterfront or in_dock_pad or in_spine or on_bridge_south
			if in_village_core:
				scores[idx] = -90.0
				continue
			# Organic curving channels pinned strictly at the 3 crossings, flaring around village corners elsewhere.
			var ch := _lake_channel_centers(x, z, layout)
			var w_lean := (-3.8 * south_flare + (1.6 if layout in [0, 4] else -1.8) * north_curve)
			var e_lean := (3.8 * south_flare + (-1.6 if layout in [2, 4] else 1.8) * north_curve)
			var west := roundi(ch.x - 0.5 + w_lean)
			var east := roundi(ch.y - 0.5 + e_lean)
			# Curve the north channel gently down around the NW/NE shoulders away from meadow (49..60).
			var nw_dip := smoothstep(49.0, 42.0, fx) * (5.2 if layout in [0, 1, 5] else 4.2)
			var ne_dip := smoothstep(60.0, 67.0, fx) * (5.2 if layout in [1, 2, 5] else 4.2)
			var north := roundi(ch.z - 0.5 + nw_dip + ne_dip)
			if z >= 51 and z <= 53:
				west = 39
				east = 69
			if absi(x - 54) <= 2:
				north = 40
			elif x >= 48 and x <= 61:
				north = mini(north, 40)
			var ch_top := 20 if layout == 1 else (28 if layout == 5 else 26)
			var in_w_ch := z >= ch_top and x >= west and x < west + width
			var in_e_ch := z >= ch_top and x >= east and x < east + width
			var in_n_ch := x >= west and x <= east + width - 1 and z >= north and z < north + width
			if in_w_ch or in_e_ch or in_n_ch:
				scores[idx] = 90.0
				continue
			# Compact rounded landing pads for the north ramp knoll and flanking vault crossings.
			var on_north_pad := (x >= 53 and x <= 55 and z >= 31 and z < 40) or (x >= 52 and x <= 56 and z >= 33 and z <= 38)
			var on_west_pad := (z == 52 and ((x >= 32 and x < 39) or (x >= 39 + width and x <= 47))) or (absi(z - 52) == 1 and ((x >= 33 and x <= 37) or (x >= 40 + width and x <= 46)))
			var on_east_pad := (z == 52 and ((x >= 63 and x < 69) or (x >= 69 + width and x <= 78))) or (absi(z - 52) == 1 and ((x >= 64 and x <= 67) or (x >= 70 + width and x <= 77)))
			if on_north_pad or on_west_pad or on_east_pad:
				scores[idx] = -85.0
				continue
			var fold := 1.65 * sin(fx * 0.19 + fz * 0.14 + layout * 1.7) + 1.0 * cos(fx * 0.31 - fz * 0.24 + layout * 0.9)
			# Soft organic main-island silhouette rounding the village corners uniquely per layout
			# (scaled so mini & small both render silky curved shores with ample mainland resource room).
			var pt := Vector2(fx, fz)
			var hub := 40.0
			if x >= 38 and x <= 72 and z >= 42 and z <= 70:
				var sw_lim := plan.shore[43] - maxi(0, 43 - x) * 2
				var se_lim := plan.shore[67] - maxi(0, x - 67) * 2
				var edge_lim := sw_lim if x < 43 else (se_lim if x > 67 else plan.shore[x])
				if z <= edge_lim:
					match layout:
						0: # 松岚湖: tapered NW shoulder, fuller rounded SE headland toward east cape.
							hub = Vector2((fx - 56.0) / 14.5, (fz - 56.0 + (fx - 55.0) * 0.16) / 10.8).length() * 6.2
						1: # 双溪湖: rounded organic heart/leaf echoing the twin valleys.
							hub = Vector2((fx - 55.0) / 14.2, (fz - 55.8) / 10.6).length() * 6.2 + 1.4 * exp(-pow((absf(fx - 55.0) - 9.5) / 3.8, 2.0)) * clampf((53.0 - fz) / 8.0, 0.0, 1.0)
						2: # 枫林湖: fuller rounded SW headland toward west maple cape, tapered NE shoulder.
							hub = Vector2((fx - 54.0) / 14.5, (fz - 56.0 - (fx - 55.0) * 0.16) / 10.8).length() * 6.2
						4: # 千岛松汀: organic asymmetric curved lagoon isle (plump SW lobe + curving E hook).
							hub = minf(_seg_dist(pt, Vector2(47.0, 56.2), Vector2(56.2, 52.8)) / 8.0, _seg_dist(pt, Vector2(56.2, 52.8), Vector2(64.5, 57.2)) / 7.4) * 6.4
						_: # 叠翠半岛: broad rounded crescent isle cradling the sheltered amphitheater bay.
							hub = Vector2((fx - 55.0) / 15.0, (fz - 56.5 - 0.016 * pow(fx - 55.0, 2.0)) / 10.2).length() * 6.2
			var s := 30.0
			match layout:
				0: # 松岚湖: wide open western bay, long eastern pine cape sweeping south, broad NW forest shelf.
					var east_cape := Vector2((fx - 89.0) / 14.5, (fz - 56.0) / 22.0).length() * 11.0
					var east_tip := Vector2((fx - 85.5) / 10.5, (fz - 72.5) / 9.5).length() * 11.2
					var east_rim := (105.0 - fx) * 1.12 + maxf(0.0, 38.0 - fz) * 0.9 + maxf(0.0, fz - 76.0) * 1.8
					var nw_forest := Vector2((fx - 39.0) / 23.0, (fz - 22.0) / 14.0).length() * 10.8
					var north_rim := (fz - 6.0) * 1.05 + maxf(0.0, fx - 64.0) * 0.34
					var north_knoll := Vector2((fx - 52.5) / 7.2, (fz - 32.5) / 5.4).length() * 9.8 + 0.6
					var west_step := _seg_dist(pt, Vector2(31.5, 54.0), Vector2(36.0, 50.5)) / 4.2 * 9.6 + 1.0
					var west_thin := (fx - 6.0) * 3.0 + fz * 0.14
					s = minf(minf(minf(east_cape, east_tip), east_rim), minf(minf(nw_forest, minf(north_rim, north_knoll)), minf(west_step, west_thin)))
					if fx < 38.0 and fz > 36.0:
						s += 5.5 * clampf((fz - 36.0) / 12.0, 0.0, 1.0) * clampf((Vector2((fx - 34.0) / 8.0, (fz - 52.0) / 7.5).length() - 0.85), 0.0, 1.0)
				1: # 双溪湖: twin symmetric northern creek valleys & diagonal SW/SE swallow-wing islets.
					var valley_cut := 13.5 * exp(-pow((fx - 31.5) / 7.2, 2.0)) * clampf((fz - 13.0) / 13.0, 0.0, 1.0)
					valley_cut += 13.5 * exp(-pow((fx - 79.5) / 7.2, 2.0)) * clampf((fz - 13.0) / 13.0, 0.0, 1.0)
					var n_tongue := Vector2((fx - 55.0) / 12.5, (fz - 25.0) / 15.0).length() * 10.0
					var nw_spur := Vector2((fx - 13.5) / 10.0, (fz - 21.0) / 13.5).length() * 11.2
					var ne_spur := Vector2((fx - 97.5) / 10.0, (fz - 21.0) / 13.5).length() * 11.2
					var wx := fx - 28.5
					var wz := fz - 56.5
					var west_wing := Vector2((wx - wz) * 0.707 / 15.8, (wx + wz) * 0.707 / 6.2).length() * 9.8
					var ex := fx - 82.5
					var ez := fz - 56.5
					var east_wing := Vector2((ex + ez) * 0.707 / 15.8, (ex - ez) * 0.707 / 6.2).length() * 9.8
					var rim_thin := minf((fz - 6.0) * 1.45, minf(fx - 6.0, 105.0 - fx) * 2.5 + fz * 0.16)
					s = minf(minf(n_tongue, minf(nw_spur, ne_spur)), minf(minf(west_wing, east_wing), rim_thin)) + valley_cut
				2: # 枫林湖: long curved western maple cape, recessed open east bay & detached eastern wooded isle.
					var west_cape := Vector2((fx - 22.0) / 14.5, (fz - 56.0) / 22.0).length() * 11.0
					var west_hook := Vector2((fx - 26.0) / 11.0, (fz - 73.0) / 9.5).length() * 11.2
					var west_rim := (fx - 6.0) * 1.12 + maxf(0.0, 38.0 - fz) * 0.9 + maxf(0.0, fz - 76.0) * 1.8
					var ne_forest := Vector2((fx - 69.0) / 21.0, (fz - 21.0) / 13.0).length() * 10.8
					var north_rim := (fz - 6.0) * 1.05 + maxf(0.0, 48.0 - fx) * 0.34
					var north_knoll2 := Vector2((fx - 56.5) / 7.2, (fz - 32.5) / 5.4).length() * 9.8 + 0.6
					var east_isle := Vector2((fx - 79.5) / 8.2, (fz - 50.0) / 8.8).length() * 10.8
					var east_thin := (105.0 - fx) * 3.0 + fz * 0.14
					s = minf(minf(minf(west_cape, west_hook), west_rim), minf(minf(ne_forest, minf(north_rim, north_knoll2)), minf(east_isle, east_thin)))
					if fx > 72.0 and fz > 36.0:
						s += 5.5 * clampf((fz - 36.0) / 12.0, 0.0, 1.0) * clampf((Vector2((fx - 79.5) / 10.5, (fz - 50.0) / 11.0).length() - 0.85), 0.0, 1.0)
				4: # 千岛松汀: asymmetric natural archipelago — sweeping SW crescent isle, forked E twin-cape isle,
					# broad NW-shifted north pine bench, plus 4 varied companion shoals/spits (zero polka-dot symmetry).
					var d_west_arc := minf(
						minf(_seg_dist(pt, Vector2(23.5, 36.0), Vector2(32.0, 51.0)) / 5.7, _seg_dist(pt, Vector2(32.0, 51.0), Vector2(18.5, 68.0)) / 5.9),
						_seg_dist(pt, Vector2(18.5, 68.0), Vector2(13.0, 75.0)) / 3.9
					)
					var d_east_fork := minf(
						_seg_dist(pt, Vector2(77.5, 52.0), Vector2(86.5, 48.0)) / 5.4,
						minf(_seg_dist(pt, Vector2(86.5, 48.0), Vector2(94.5, 30.5)) / 5.7, _seg_dist(pt, Vector2(86.5, 48.0), Vector2(92.0, 67.5)) / 5.3)
					)
					var d_north_bench := minf(
						_seg_dist(pt, Vector2(44.5, 27.5), Vector2(58.0, 31.5)) / 6.7,
						_seg_dist(pt, Vector2(44.5, 27.5), Vector2(32.5, 21.5)) / 4.3
					)
					var d_sw_reef := _seg_dist(pt, Vector2(29.5, 76.5), Vector2(35.5, 74.5)) / 3.2
					var d_se_reef := _seg_dist(pt, Vector2(77.5, 75.0), Vector2(82.5, 78.5)) / 3.1
					var d_ne_reef := _seg_dist(pt, Vector2(73.0, 18.5), Vector2(79.0, 21.5)) / 3.6
					var d_nw_reef := _seg_dist(pt, Vector2(14.5, 21.0), Vector2(19.0, 24.5)) / 3.4
					var bodies := [
						[d_west_arc, 0.0],
						[d_east_fork, 0.1],
						[d_north_bench, 0.0],
						[d_sw_reef, 1.3],
						[d_se_reef, 1.4],
						[d_ne_reef, 1.0],
						[d_nw_reef, 1.3],
					]
					var d1 := 99.0
					var d2 := 99.0
					var best_s := 99.0
					for b_rec: Array in bodies:
						var nd: float = b_rec[0]
						var cs := nd * 9.5 + float(b_rec[1])
						if nd < d1:
							d2 = d1
							d1 = nd
						elif nd < d2:
							d2 = nd
						if cs < best_s:
							best_s = cs
					var strait_ridge := 5.6 * exp(-pow((d2 - d1) / 0.24, 2.0))
					var rim_arch := minf(fz - 6.0, minf(fx - 6.0, 105.0 - fx)) * 3.2 + 8.5
					s = minf(best_s + strait_ridge, rim_arch)
				_: # 叠翠半岛: thick layered northern massif & twin terraced headlands embracing a clear south bay.
					var north_massif := (fz - 6.0) * 0.72
					var north_bastion := Vector2((fx - 55.0) / 28.0, (fz - 24.5) / 14.5).length() * 9.4
					var west_arm := Vector2((fx - 22.0) / 18.5, (fz - 46.5) / 26.5).length() * 9.6
					var west_wall := (fx - 6.0) * 0.86 + maxf(0.0, fz - 66.0) * 2.3
					var east_arm := Vector2((fx - 89.0) / 18.5, (fz - 46.5) / 26.5).length() * 9.6
					var east_wall := (105.0 - fx) * 0.86 + maxf(0.0, fz - 66.0) * 2.3
					s = minf(minf(north_massif, north_bastion), minf(minf(west_arm, west_wall), minf(east_arm, east_wall))) + maxf(0.0, fz - 67.0) * 2.1
			scores[idx] = minf(s, hub) + fold
	return scores


static func _stamp_waterfront(tm: Map, plan: LakePlan) -> void:
	var po := plan.plaza
	for x in range(po.x, po.x + 6):
		for z in range(po.y, po.y + 5):
			tm.set_ground(x, z, G.PLAZA)
			tm.set_path(x, z, Map.PathKind.STONE)
	# A two-wide walk between the houses and the water. Its inside edge
	# opens into the plaza, its outside edge meets the ferry on the bend.
	var dock := plan.dock
	for x in range(plan.street.position.x, plan.street.end.x):
		var start := po.y + 5 if x in [po.x + 2, po.x + 3] else plan.shore[x] - 3
		for z in range(start, plan.shore[x] - 1):
			tm.set_path(x, z, Map.PathKind.DIRT)
	for x in range(dock.x - 2, dock.x + 3):
		for z in range(dock.y - 2, dock.y):
			tm.set_ground(x, z, G.ROCK_SHORE)
			tm.set_height(x, z, 0)
			if x in [dock.x - 1, dock.x]:
				tm.set_path(x, z, Map.PathKind.STONE)
	for x in range(dock.x - 1, dock.x + 2):
		for z in range(dock.y, dock.y + 4):
			tm.set_ground(x, z, G.AIRPORT_DOCK)
			tm.set_path(x, z, Map.PathKind.WOOD)


static func _lake_elevation(x: int, z: int, layout: int, hill: int, compact: bool, tips: Vector2i, plan: LakePlan) -> int:
	var edge := mini(x, 111 - x)
	var tip := tips.x if x < 56 else tips.y
	if z >= tip - 3:
		return 2 if edge == 6 and z == tip - 3 else 1
	if edge == 6 or z == 6:
		return 2 if hill == 0 or z >= tip - 6 else 3
	var c := Vector2i(x, z)
	if plan.street.has_point(c) or plan.meadow.has_point(c):
		return 1
	if plan.split:
		if (z == 52 and x >= 32 and x <= 78) or (x >= 51 and x <= 57 and z >= 35):
			return 1
		if (not compact and absi(x - 54) <= 6 and z >= 16 and z <= 28) or Vector2((x - 54.0) / 9.0, (z - 28.0) / 5.0).length_squared() <= 1.0:
			return 2
	# Long folded ridges with broad, continuous benches. A low saddle
	# above the village connects its back gardens to the valley floor.
	var fold := 1.8 * sin(0.17 * x + 0.1 * z + layout) + 1.1 * cos(0.29 * x - 0.18 * z)
	var wall := float(edge) + 2.3 * sin(0.18 * z + layout) + fold * 0.6
	var north := float(z) + fold
	var center := plan.street.get_center().x
	var saddle := absf(x - center + 2.0 * sin(z * 0.23 + layout))
	var depth := 10.0 if hill == 0 else (22.0 if hill == 1 else 28.0)
	if compact:
		depth *= 0.66
	elif not plan.split:
		depth += 5.0 * sin(x * 0.105 + layout) + 2.0 * sin(x * 0.25)
		depth = minf(depth, plan.meadow.position.y - 2.0 + maxf(0.0, saddle - 8.0) * 0.8)
	var h := 1
	if north < depth or wall < 8.0 + hill * (4.0 if compact else 6.0):
		h = 2
	if hill > 0 and (north < depth - 9.0 or wall < 6.0 + 3.5 * hill):
		h = 3
	if hill > 0:
		# The spurs run along the outside of the bay, stepping down before the water.
		var axis := plan.spur.x
		var end := plan.spur.y
		var width := (6.5 if layout in [0, 2, 5] else 5.0) if plan.split else 9.0 + hill
		var dist := Vector2((x - axis + fold) / width, (z - end) / ((8.5 if layout in [0, 2, 5] else 6.0) if plan.split else 15.0)).length_squared()
		if dist < 1.0:
			h = maxi(h, 3 if dist < 0.37 else 2)
		if plan.split and layout == 5:
			# 叠翠半岛: symmetric terraced eastern shoulder + thicker layered north amphitheater.
			var east_dist := Vector2((x - 89.0 + fold) / 6.8, (z - 56.0) / 9.0).length_squared()
			if east_dist < 1.0:
				h = maxi(h, 3 if east_dist < 0.37 else 2)
			if north < depth + 4.5:
				h = maxi(h, 3 if north < depth - 4.5 else 2)
		if not plan.split:
			# Bring the pine woods down behind each garden, leaving the
			# saddle and the two valleys beside the village open for water.
			var toe := plan.street.position.y - 2.5 + 0.65 * fold
			var rise := Vector2((saddle - 14.0) / 5.4, (z - toe) / 6.6).length_squared()
			if rise < 1.0:
				h = maxi(h, 3 if rise < 0.33 else 2)
			# Keep the outlet of the woodland pond below the pine bluff.
			if layout == 0 and x >= 21 and x <= 29 and z >= 34:
				h = 1
	return h


static func streams(tm: Map, p: Dictionary, budget: Budget, plan: LakePlan) -> void:
	if tm.is_lake():
		await _lake_streams(tm, p, budget, plan)
		return
	# Island stream routing: downhill from northern spring to first shore.
	var density := WATER.find(p.water_density)
	for i in range(density + 1):
		if budget != null and not await budget.checkpoint():
			return
		var center := 59 if i == 0 else (29 if i == 1 else 81)
		var prev := center
		var started := false
		for z in range(17, 84):
			var x := center + roundi(2.2 * sin(z * 0.21 + tm.layout_id + i) + sin(z * 0.39 + i))
			if tm.get_ground(x, z) == G.SEA:
				if started:
					break
				continue
			if tm.get_ground(x, z) == G.AIRPORT_DOCK or (i == 0 and z >= 48):
				break
			var h := tm.get_height(x, z)
			if not started and h < 1:
				continue
			# Fill the inside corner so a bend never leaves two diagonal water tiles.
			if started and x != prev and tm.get_ground(prev, z) in [G.GRASS, G.BEACH, G.ROCK_SHORE]:
				tm.set_ground(prev, z, G.RIVER)
				tm.set_height(prev, z, maxi(1, tm.get_height(prev, z)))
			prev = x
			started = true
			var falls := h > 1 and tm.get_height(x, z + 1) < h
			tm.set_ground(x, z, G.WATERFALL if falls else G.RIVER)
			tm.set_height(x, z, maxi(h, 1))
			if falls:
				tm.set_chamfer(x, z, 0)


static func _carve_lake_creek(tm: Map, p0: Vector2, p1: Vector2, half_w: float, protected: Array[Rect2i], tips: Vector2i) -> void:
	## Carves a natural S-meandering alpine creek with waterfalls on cliff edges, respecting protected zones & mountain seam.
	var steps := maxi(16, int(p0.distance_to(p1) * 3.0))
	var seg_dir := (p1 - p0).normalized()
	var perp := Vector2(-seg_dir.y, seg_dir.x)
	var meander_amp := minf(2.4, p0.distance_to(p1) * 0.09)
	var brush: Array[Vector2i] = []
	var radius := ceili(half_w)
	for dz in range(-radius, radius + 1):
		for dx in range(-radius, radius + 1):
			if Vector2(dx, dz).length() <= half_w:
				brush.append(Vector2i(dx, dz))
	var prev := Vector2i(-1, -1)
	for i in range(steps + 1):
		var t := float(i) / float(steps)
		var bend := sin(t * PI * 2.0) * meander_amp * sin(t * PI)
		var pt := p0.lerp(p1, t) + perp * bend
		var center := Vector2i(roundi(pt.x), roundi(pt.y))
		if center == prev:
			continue
		prev = center
		if not Map.in_bounds(center.x, center.y):
			continue
		if tm.get_ground(center.x, center.y) == G.SEA:
			if i > 4:
				break
			continue
		for d in brush:
			var tx := center.x + d.x
			var tz := center.y + d.y
			if not Map.in_bounds(tx, tz) or tx < 9 or tx > Map.WIDTH - 10 or tz < 9 or tz > 87:
				continue
			if _is_lake_seam_apron(tx, tz, tips.x, tips.y):
				continue
			var g := tm.get_ground(tx, tz)
			if g == G.SEA or g == G.PLAZA or g == G.AIRPORT_DOCK:
				continue
			var c := Vector2i(tx, tz)
			var blocked := false
			for pr in protected:
				if pr.has_point(c):
					blocked = true
					break
			if blocked:
				continue
			var lv := tm.get_height(tx, tz)
			if lv < 1:
				tm.set_ground(tx, tz, G.RIVER)
				tm.set_height(tx, tz, 1)
				continue
			var is_drop := lv >= 2 and (
				tm.get_height(tx, tz + 1) < lv
				or tm.get_height(tx, tz - 1) < lv
				or tm.get_height(tx + 1, tz) < lv
				or tm.get_height(tx - 1, tz) < lv
			)
			tm.set_ground(tx, tz, G.WATERFALL if is_drop else G.RIVER)
			if is_drop:
				tm.set_chamfer(tx, tz, 0)


static func _carve_lake_tarn(tm: Map, cx: int, cz: int, rx: float, rz: float, target_h: int, protected: Array[Rect2i], tips: Vector2i) -> void:
	## Carves an organic elliptical woodland/alpine tarn on a single uniform grass tier,
	## keeping a full 1-tile retaining bank away from SEA & cliff drops and rejecting < 6-cell specks.
	if not Map.in_bounds(cx, cz):
		return
	var use_h := target_h if target_h > 0 else tm.get_height(cx, cz)
	if use_h < 1:
		return
	var rxi := ceili(rx)
	var rzi := ceili(rz)
	var eligible := {}
	for dz in range(-rzi, rzi + 1):
		for dx in range(-rxi, rxi + 1):
			var nx := float(dx) / rx
			var nz := float(dz) / rz
			if nx * nx + nz * nz > 1.0:
				continue
			var tx := cx + dx
			var tz := cz + dz
			if not Map.in_bounds(tx, tz) or tx < 10 or tx > Map.WIDTH - 11 or tz < 10 or tz > 84:
				continue
			if _is_lake_seam_apron(tx, tz, tips.x, tips.y):
				continue
			if tm.get_ground(tx, tz) != G.GRASS or tm.get_height(tx, tz) != use_h:
				continue
			var c := Vector2i(tx, tz)
			var blocked := false
			for pr in protected:
				if pr.has_point(c):
					blocked = true
					break
			if blocked:
				continue
			var bank_ok := true
			for d: Vector2i in DIRS:
				var nb_x := tx + d.x
				var nb_z := tz + d.y
				if not Map.in_bounds(nb_x, nb_z) or tm.get_ground(nb_x, nb_z) == G.SEA or tm.get_height(nb_x, nb_z) < use_h:
					bank_ok = false
					break
			if bank_ok:
				eligible[c] = true
	if eligible.size() < 6:
		return
	var seen := {}
	for start_v in eligible.keys():
		var start_c: Vector2i = start_v as Vector2i
		if seen.has(start_c):
			continue
		var comp: Array[Vector2i] = [start_c]
		seen[start_c] = true
		var head := 0
		while head < comp.size():
			var cur := comp[head]
			head += 1
			for d: Vector2i in DIRS:
				var nb := cur + d
				if eligible.has(nb) and not seen.has(nb):
					seen[nb] = true
					comp.append(nb)
		if comp.size() >= 6:
			for p_c in comp:
				tm.set_ground(p_c.x, p_c.y, G.POND)


static func _lake_streams(tm: Map, p: Dictionary, budget: Budget, plan: LakePlan) -> void:
	var layout := tm.layout_id
	var density := WATER.find(p.water_density)
	var tips := _lake_border_tips(layout)
	var protected: Array[Rect2i] = [plan.street.grow(1)]
	if plan.peninsula:
		var po := plan.plaza
		protected = [
			Rect2i(po.x - 1, po.y - 1, 8, 7),
			plan.yards[0],
			plan.yards[1],
			Rect2i(52, po.y + 4, 7, 86 - po.y),
			Rect2i(50, 29, 8, 5),
		]
	if plan.split:
		protected.append(Rect2i(32, 51, 13, 3))
		protected.append(Rect2i(66, 51, 13, 3))
		protected.append(Rect2i(51, 28, 7, 21))
		if plan.meadow.has_area():
			protected.append(plan.meadow)
	else:
		protected.append(plan.meadow.grow(1))

	var hw := 1.05 if density == 0 else (1.15 if density == 1 else 1.25)
	if budget != null and not await budget.checkpoint():
		return
	match layout:
		0: # 松岚湖: mountain tarn and western woodland pond drain into separate coves.
			_carve_lake_creek(tm, Vector2(69, 26), Vector2(73, 48), hw, protected, tips)
			_carve_lake_tarn(tm, 67, 24, 5.0, 3.2, 0, protected, tips)
			if budget != null and not await budget.checkpoint():
				return
			_carve_lake_creek(tm, Vector2(73, 48), Vector2(75, 87), hw + 0.08, protected, tips)
			if density >= 1:
				if budget != null and not await budget.checkpoint():
					return
				_carve_lake_creek(tm, Vector2(27, 39), Vector2(24, 84), hw, protected, tips)
				_carve_lake_tarn(tm, 27, 37, 4.5, 3.5, 1, protected, tips)
			if density >= 2:
				if budget != null and not await budget.checkpoint():
					return
				_carve_lake_creek(tm, Vector2(30, 18), Vector2(27, 34), hw, protected, tips)
				if budget != null and not await budget.checkpoint():
					return
				_carve_lake_tarn(tm, 79, 36, 3.2, 2.2, 0, protected, tips)
		1: # 双溪湖: Twin winding mountain streams + optional central cross-brook
			_carve_lake_creek(tm, Vector2(31, 17), Vector2(34, 48), hw, protected, tips)
			if budget != null and not await budget.checkpoint():
				return
			_carve_lake_creek(tm, Vector2(34, 48), Vector2(32, 83), hw + 0.08, protected, tips)
			if density >= 1:
				if budget != null and not await budget.checkpoint():
					return
				_carve_lake_creek(tm, Vector2(81, 17), Vector2(78, 48), hw, protected, tips)
				if budget != null and not await budget.checkpoint():
					return
				_carve_lake_creek(tm, Vector2(78, 48), Vector2(80, 83), hw + 0.08, protected, tips)
			if density >= 2:
				if budget != null and not await budget.checkpoint():
					return
				if plan.split:
					_carve_lake_tarn(tm, 24, 44, 3.1, 2.4, 1, protected, tips)
				else:
					# Tributaries drain outwards, leaving the meadow open to the plaza.
					_carve_lake_creek(tm, Vector2(41, 24), Vector2(34, 35), hw, protected, tips)
					_carve_lake_creek(tm, Vector2(70, 26), Vector2(78, 35), hw, protected, tips)
				if budget != null and not await budget.checkpoint():
					return
				_carve_lake_tarn(tm, 67, 66, 3.4, 2.4, 1, protected, tips)
		2: # 枫林湖: High alpine tarn cascading down the central cliff into the eastern lake cove
			_carve_lake_creek(tm, Vector2(63, 26), Vector2(68, 48), hw, protected, tips)
			if budget != null and not await budget.checkpoint():
				return
			_carve_lake_tarn(tm, 63, 25, 4.6, 2.8, 0, protected, tips)
			if budget != null and not await budget.checkpoint():
				return
			_carve_lake_creek(tm, Vector2(68, 48), Vector2(74, 82), hw + 0.08, protected, tips)
			if density >= 1:
				if budget != null and not await budget.checkpoint():
					return
				_carve_lake_tarn(tm, 28, 60, 3.6, 2.5, 1, protected, tips)
			if density >= 2:
				if budget != null and not await budget.checkpoint():
					return
				_carve_lake_creek(tm, Vector2(23, 18), Vector2(21, 85), hw, protected, tips)
		3: # 月湾湖: Western mountain brook pouring into the deep western crescent bay + eastern woodland spring
			_carve_lake_creek(tm, Vector2(35, 18), Vector2(34, 48), hw, protected, tips)
			if budget != null and not await budget.checkpoint():
				return
			_carve_lake_creek(tm, Vector2(34, 48), Vector2(33, 74), hw + 0.08, protected, tips)
			if density >= 2:
				if budget != null and not await budget.checkpoint():
					return
				_carve_lake_creek(tm, Vector2(76, 18), Vector2(78, 66), hw, protected, tips)
			if density >= 1:
				if budget != null and not await budget.checkpoint():
					return
				_carve_lake_tarn(tm, 86 if density >= 2 else 78, 50, 3.8, 2.5, 1, protected, tips)
			if not plan.split and not await _has_lake_bridge_crossing(tm, plan.plaza, budget):
				if budget != null and budget.cancelled:
					return
				var bx := 46
				var start_z := plan.plaza.y + 1
				var end_z := mini(74, plan.plaza.y + 14)
				for z in range(start_z, end_z + 1):
					var reach_sea := false
					for dx in range(-1, 3):
						var tx := bx + dx
						var c := Vector2i(tx, z)
						if protected.any(func(pr: Rect2i) -> bool: return pr.has_point(c)):
							continue
						if tm.get_ground(tx, z) == G.SEA:
							if z >= start_z + 4 and dx in [0, 1]:
								reach_sea = true
							continue
						if dx in [0, 1]:
							tm.set_ground(tx, z, G.RIVER)
							tm.set_height(tx, z, 1)
						elif tm.get_ground(tx, z) != G.PLAZA:
							tm.set_ground(tx, z, G.GRASS)
							tm.set_height(tx, z, 1)
					if reach_sea:
						break
		4: # 千岛松汀: Northern alpine spring pouring into the lake + scenic pine-island brook
			_carve_lake_creek(tm, Vector2(64, 16), Vector2(64, 44), hw, protected, tips)
			if density >= 1:
				if budget != null and not await budget.checkpoint():
					return
				_carve_lake_creek(tm, Vector2(46, 16), Vector2(46, 44), hw, protected, tips)
				if budget != null and not await budget.checkpoint():
					return
				_carve_lake_tarn(tm, 27, 57, 3.2, 2.2, 1, protected, tips)
			if density >= 2:
				if budget != null and not await budget.checkpoint():
					return
				_carve_lake_tarn(tm, 83, 56, 3.2, 2.2, 1, protected, tips)
		_: # 叠翠半岛: Cascading 3-tier mountain brook running down the spine of the central peninsula
			_carve_lake_creek(tm, Vector2(68, 16), Vector2(76, 39), hw, protected, tips)
			if budget != null and not await budget.checkpoint():
				return
			_carve_lake_creek(tm, Vector2(76, 39), Vector2(78, 87), hw + 0.05, protected, tips)
			if density >= 1:
				if budget != null and not await budget.checkpoint():
					return
				_carve_lake_creek(tm, Vector2(30, 18), Vector2(33, 80), hw, protected, tips)
			if density >= 2:
				if budget != null and not await budget.checkpoint():
					return
				_carve_lake_tarn(tm, 56, 23, 3.5, 2.2, 0, protected, tips)


static func _stamp_lake_jetty(tm: Map, plan: LakePlan, components: PackedInt32Array, mainland: int) -> void:
	if plan.peninsula:
		var po := plan.plaza
		var chosen := Vector2i(-1, -1)
		for cx: int in [37, 44, 65, 74, 81]:
			if absi(cx - 55) <= 5:
				continue
			for sz in range(84, maxi(48, po.y), -1):
				if components[Map.idx(cx, sz)] != mainland or tm.get_height(cx, sz) > 1:
					continue
				if not tm.get_any_placement_at(cx, sz).is_empty():
					continue
				if tm.get_ground(cx, sz + 1) != G.SEA or tm.get_ground(cx, sz + 2) != G.SEA or tm.get_ground(cx, sz + 3) != G.SEA:
					continue
				var river_hit := false
				for fz in range(maxi(0, sz - 1), mini(Map.HEIGHT, sz + 3)):
					for fx in range(maxi(0, cx - 2), mini(Map.WIDTH, cx + 3)):
						if tm.is_freshwater_cell(fx, fz):
							river_hit = true
							break
					if river_hit:
						break
				if river_hit:
					continue
				chosen = Vector2i(cx, sz + 1)
				break
			if chosen.x >= 0:
				break
		if chosen.x < 0:
			for fx: int in [60, 50, 61, 49, 59, 51]:
				for sz in range(85, po.y + 8, -1):
					if components[Map.idx(fx, sz)] == mainland and tm.get_height(fx, sz) <= 1 and tm.get_ground(fx, sz + 1) == G.SEA:
						chosen = Vector2i(fx, sz + 1)
						break
				if chosen.x >= 0:
					break
		if chosen.x >= 0:
			tm.landmarks["lake_jetty_tile"] = [chosen.x, chosen.y]
			for i in range(3):
				var tz := chosen.y + i
				if Map.in_bounds(chosen.x, tz) and tz < 89:
					tm.set_ground(chosen.x, tz, G.AIRPORT_DOCK)
					tm.set_height(chosen.x, tz, 0)
					tm.set_path(chosen.x, tz, Map.PathKind.WOOD)
		return
	# Fish from the other end of the waterfront, within walking distance.
	var side := 1 if plan.dock.x < plan.plaza.x else -1
	var center := plan.street.get_center().x
	for offset in range(plan.street.size.x / 2 - 1, -1, -1):
		var x := center + side * offset
		var z := plan.shore[x]
		if components[Map.idx(x, z)] != mainland or tm.get_height(x, z) > 1:
			continue
		if not tm.get_any_placement_at(x, z).is_empty() or tm.get_ground(x, z + 1) != G.SEA:
			continue
		tm.landmarks["lake_jetty_tile"] = [x, z + 1]
		for dz in range(1, 4):
			tm.set_ground(x, z + dz, G.AIRPORT_DOCK)
			tm.set_path(x, z + dz, Map.PathKind.WOOD)
		return


static func _stamp_island_pier(tm: Map) -> void:
	var step := Vector2i.RIGHT if tm.landmarks.pier_side == "east" else Vector2i.LEFT
	var root := Vector2i(55, 60)
	for x in range(6, 106):
		var tx := x if step.x < 0 else 111 - x
		if tm.get_ground(tx, 60) != G.SEA:
			root.x = tx
			break
	while tm.in_bounds(root.x, root.y) and tm.get_ground(root.x, root.y) != G.SEA and root.y < 86 and root.x > 6 and root.x < 105:
		root += step
	tm.landmarks["pier_tile"] = [root.x, root.y]
	for i in range(5):
		var c := root + step * i
		tm.set_ground(c.x, c.y, G.AIRPORT_DOCK)
		tm.set_height(c.x, c.y, 0)
		tm.set_path(c.x, c.y, Map.PathKind.WOOD)
	var z := 6
	while z < 38 and tm.get_ground(53, z) == G.SEA:
		z += 1
	tm.landmarks.secret_beach_tile = [53, z]
	for x in range(52, 55):
		for y in range(6, z + 2):
			tm.set_ground(x, y, G.SEA if y < z else G.BEACH)
			tm.set_height(x, y, 0)


const NEIGHBOR_RING := [Vector2i.UP, Vector2i(1, -1), Vector2i.RIGHT, Vector2i.ONE,
	Vector2i.DOWN, Vector2i(-1, 1), Vector2i.LEFT, Vector2i(-1, -1)]


static func keeps_passage(tm: Map, c: Vector2i) -> bool:
	# One contiguous arc of walkable neighbors leaves a detour around a trunk
	# or rock. A second arc could be the only way into another valley.
	var level := maxi(1, tm.get_height(c.x, c.y))
	var last := false
	var first := false
	var runs := 0
	for d: Vector2i in NEIGHBOR_RING:
		var n := c + d
		var open := maxi(1, tm.get_height(n.x, n.y)) == level and tm.get_walkable_land(n.x, n.y) and tm.get_ramp_at(n.x, n.y).is_empty()
		if d == Vector2i.UP:
			first = open
		if open and not last:
			runs += 1
		last = open
	if first and last:
		runs -= 1
	return runs <= 1


static func island_yards(po: Vector2i) -> Array[Rect2i]:
	# Include the entrance row south of each 3x3 home.
	return [Rect2i(50, po.y + 7, 3, 4), Rect2i(58, po.y + 7, 3, 4)]


static func ensure_starters(tm: Map, budget: Budget, plan: LakePlan, components: PackedInt32Array) -> void:
	# The two lawns and the approach are kept empty even after the random scatter.
	var po := tm.get_plaza_origin()
	var plots: Array[Rect2i]
	var approach := Rect2i()
	if plan != null:
		plots = plan.yards
		if plan.peninsula:
			approach = Rect2i(54, po.y + 5, 3, 81 - po.y)
	else:
		plots = island_yards(po)
		approach = Rect2i(54, po.y + 5, 3, 81 - po.y)
	var split: bool = tm.layout_id == 4 or tm.landmarks.gen_params.land_scale in ["mini", "small"]
	var crossings := [Rect2i(33, 52, 12, 1), Rect2i(67, 52, 11, 1), Rect2i(54, 36, 1, 12)]
	var minimum := {"rock": 2, "fruit_tree": 5}
	var dock := tm.get_airport_tile()
	var mainland := components[Map.idx(dock.x, dock.y)]
	if plan != null:
		_stamp_lake_jetty(tm, plan, components, mainland)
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
		var remote_starter := plan == null and String(entry.id).begins_with("starter_") and components[Map.idx(c.x, c.y)] != mainland
		if remote_starter or plots[0].has_point(c) or plots[1].has_point(c) or ((landing or approach.has_point(c)) and entry.get("blocking", true)):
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
			if plan != null and (tm.get_path(x, z) != Map.PathKind.NONE or plan.in_clearing(c) or tm.is_gatehouse_cell(x, z)):
				continue
			if tm.get_ground(x, z) == G.GRASS and tm.get_height(x, z) == 1 and tm.get_any_placement_at(x, z).is_empty() and mainland != 0 and components[Map.idx(x, z)] == mainland:
				spots.append(c)
	for entry in relocate:
		var moved := entry.duplicate(true)
		while not spots.is_empty():
			var dest: Vector2i = spots.pop_at(spots.size() / 2)
			if entry.get("blocking", true) and not keeps_passage(tm, dest):
				continue
			moved.cx = dest.x
			moved.cz = dest.y
			var ok := tm.update_placement(entry.id, moved) if tm.placements.has(entry.id) else tm.add_placement(moved)
			if ok:
				break
