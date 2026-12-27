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
	if tm.is_lake():
		await _shape_lake(tm, p, budget)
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
	for z in range(6, 90):
		if budget != null and not await budget.checkpoint():
			return
		for x in range(6, 106):
			var dx := (x - 55.0) / 49.0
			var dz := (z - 49.0) / 41.0
			var bend := sin(z * 0.16 + layout) * 0.065
			var score := (dx + bend) * (dx + bend) + dz * dz
			score += 0.036 * sin(x * 0.21 + layout * 2.0) + 0.025 * cos(z * 0.31 + x * 0.12)
			if layout == 5 and Vector2((x - 55.0) / 10.0, (z - 30.0) / 5.0).length_squared() < 1.0:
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
	_stamp_island_pier(tm)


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


static func _shape_lake(tm: Map, p: Dictionary, budget: Budget) -> void:
	## True 3-sided ring-mountain (环山) Lake District generator for custom gen_params and layouts 4–5.
	## - W/N/E borders seamlessly step L3 -> L2 -> L1 into the basin (zero moat, zero sheer border drops).
	## - Southern lake expands northward organically as land_scale shrinks (large -> medium -> small -> mini).
	## - All 6 archetypes retain distinct headlands, bays, fjords, highlands, and pine lake islands.
	var W := Map.WIDTH
	var H := Map.HEIGHT
	var layout := tm.layout_id
	var scale_name := String(p.land_scale)
	var density := WATER.find(p.water_density)
	var channel := density + 2
	var split: bool = layout == 4 or scale_name in ["mini", "small"]
	var hill := RELIEF.find(p.relief)
	var tips := _lake_border_tips(layout)
	var sz_w := tips.x
	var sz_e := tips.y
	var po := tm.get_plaza_origin()
	var compact_scale := scale_name in ["mini", "small"]
	var scores := PackedFloat32Array()
	scores.resize(8400)

	# Crossing bank/strait bounds when archipelago split is active (channel in {2, 3, 4}).
	var w_strait_x0 := 39
	var w_strait_x1 := w_strait_x0 + channel - 1 # max 42 (east bank 43, west bank 38)
	var e_strait_x0 := 69
	var e_strait_x1 := e_strait_x0 + channel - 1 # max 72 (west bank 68, east bank 73)
	var n_strait_z0 := 40
	var n_strait_z1 := n_strait_z0 + channel - 1 # max 43 (north bank 39, south bank 44)

	# 1. Build continuous organic Lake Basin score field over inner [6..105] x [6..89].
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

			# Hard mandatory land pins: seamless W/N/E mountain seam apron + core ferry/plaza/lawn peninsula + ramp shelf.
			var in_plaza_core := (z >= po.y - 2 and z <= po.y + 10 and x >= 49 and x <= 61)
			var in_approach_core := (z > po.y + 10 and z <= 85 and absi(x - 55) <= maxi(3, 6 - int((z - po.y - 10) * 0.16)))
			var in_ramp_core := (z >= 27 and z <= 34 and x >= 50 and x <= 57) if split else (z >= 14 and z <= 27 and x >= 49 and x <= 58)
			if _is_lake_seam_apron(x, z, sz_w, sz_e) or in_plaza_core or in_approach_core or in_ramp_core:
				scores[idx_s] = -100.0
				continue

			# Hard mandatory open water pins: ferry dock flanking channels + southern lake edge z >= 88.
			if z >= 88 or (z >= 86 and absi(x - 55) <= 3):
				scores[idx_s] = 100.0
				continue

			# Base horseshoe ring-mountain amphitheater opening to the south lake (with organic craggy fjord capes!).
			var cape_w := 1.0 + 0.35 * sin(fz * 0.17 + float(layout) * 1.3) + 0.20 * cos(fz * 0.29)
			var cape_e := 1.0 + 0.35 * cos(fz * 0.16 + float(layout) * 1.1) + 0.20 * sin(fz * 0.27)
			var ring_w := (0.72 if compact_scale else 0.98) * exp(-d_w / ((7.5 if compact_scale else 14.5) * cape_w)) * arm_w
			var ring_e := (0.72 if compact_scale else 0.98) * exp(-d_e / ((7.5 if compact_scale else 14.5) * cape_e)) * arm_e
			var ring_n := (0.90 if compact_scale else 1.24) * exp(-d_n / (10.5 if compact_scale else 18.5))
			var score := nz * 1.48 - ring_n - ring_w - ring_e
			score += 0.085 * sin(fx * 0.14 + float(layout) * 1.7 + sin(fz * 0.085) * 1.3)
			score += 0.065 * cos(fz * 0.16 - fx * 0.075 + float(layout) * 2.3)
			score += 0.040 * sin(fx * 0.28 + fz * 0.22 + float(layout) * 0.9)

			# Central ferry peninsula gently cradling plaza, lawns & lakeside approach (rounded headland, never a sharp spear).
			var penin_w := 11.8 if compact_scale else 14.5
			score -= (0.95 if compact_scale else 0.62) * exp(-pow((fx - 55.0) / penin_w, 2.0) - pow((fz - 59.0) / 16.5, 2.0))
			score -= 0.42 * exp(-pow((fx - 55.0) / 7.5, 2.0) - pow((fz - 79.0) / 8.5, 2.0))

			# Layout-specific Lake District geography (all 6 archetypes unmistakably distinct).
			match layout:
				0: # 松岚湖: Twin forested pine headlands (x~29, x~83) embracing a tranquil central bay
					var s_w := clampf((84.0 - fz) / 22.0, 0.0, 1.0)
					score -= 0.48 * exp(-pow((fx - 29.0) / 11.5, 2.0)) * s_w
					score -= 0.48 * exp(-pow((fx - 83.0) / 11.5, 2.0)) * s_w
					score += 0.34 * exp(-pow((fx - 56.0) / 18.0, 2.0)) * clampf((fz - 56.0) / 24.0, 0.0, 1.0)
				1: # 双溪湖: Broad serene central delta flanked by twin gentle creek-mouth indentations
					score += 0.44 * exp(-pow((fx - 31.0) / 8.5, 2.0)) * clampf((fz - 48.0) / 26.0, 0.0, 1.0)
					score += 0.44 * exp(-pow((fx - 81.0) / 8.5, 2.0)) * clampf((fz - 48.0) / 26.0, 0.0, 1.0)
					score -= 0.30 * exp(-pow((fx - 56.0) / 17.0, 2.0)) * clampf((82.0 - fz) / 24.0, 0.0, 1.0)
				2: # 枫林湖: Bold western alpine headland bluff paired with a wide sheltered eastern maple cove
					score -= 0.54 * exp(-pow((fx - 31.0) / 14.5, 2.0)) * clampf((84.0 - fz) / 22.0, 0.0, 1.0)
					score += 0.58 * exp(-pow((fx - 79.0) / 14.5, 2.0)) * clampf((fz - 42.0) / 30.0, 0.0, 1.0)
				3: # 月湾湖: Deep twin crescent lake bays sweeping northward on both sides of the central peninsula
					score += 0.78 * exp(-pow((fx - 32.0) / 11.5, 2.0) - pow((fz - 70.0) / 18.0, 2.0))
					score += 0.78 * exp(-pow((fx - 80.0) / 11.5, 2.0) - pow((fz - 70.0) / 18.0, 2.0))
					score -= 0.34 * exp(-pow((fx - 55.0) / 11.0, 2.0)) * clampf((84.0 - fz) / 24.0, 0.0, 1.0)
				4: # 千岛松汀: Broad inland emerald lake cradling 4 organic pine-forested lake islands & shoals
					score += 0.92 * exp(-pow((fx - 55.5) / 36.0, 2.0) - pow((fz - 54.0) / 27.0, 2.0))
					# Sculpt 4 plump organic rounded pine islets floating inside the mountain-ringed lake
					score -= 1.35 * exp(-pow((fx - 30.5) / 9.5, 2.0) - pow((fz - 52.5) / 11.5, 2.0))
					score -= 1.35 * exp(-pow((fx - 80.5) / 9.5, 2.0) - pow((fz - 52.5) / 11.5, 2.0))
					score -= 1.25 * exp(-pow((fx - 55.0) / 12.0, 2.0) - pow((fz - 32.0) / 8.5, 2.0))
					score -= 1.15 * exp(-pow((fx - 55.0) / 12.5, 2.0) - pow((fz - 59.0) / 14.0, 2.0))
				_: # 叠翠半岛: Deep curved western & eastern fjords framing a lush terraced central peninsula (三面环湖水)
					var fjord_w := exp(-pow((fx - (29.0 + sin(fz * 0.08) * 3.0)) / 9.5, 2.0)) * clampf((fz - 24.0) / 22.0, 0.0, 1.0)
					var fjord_e := exp(-pow((fx - (82.0 - sin(fz * 0.08) * 3.0)) / 9.5, 2.0)) * clampf((fz - 24.0) / 22.0, 0.0, 1.0)
					score += 1.35 * fjord_w + 1.35 * fjord_e
					score -= 0.65 * exp(-pow((fx - 55.5) / 12.5, 2.0)) * clampf((84.0 - fz) / 22.0, 0.0, 1.0)

			# Archipelago lake-island topology for 千岛松汀 (layout 4) and mini/small scales.
			if split:
				# Plump organic pine islands around (33, 52), (77, 52), (54, 36) + central peninsula so banks meet naturally (zero 1-tile sticks!).
				var west_islet := Vector2((fx - 32.5) / 7.8, (fz - 52.0) / 9.2).length_squared()
				var east_islet := Vector2((fx - 78.5) / 7.8, (fz - 52.0) / 9.2).length_squared()
				var north_islet := Vector2((fx - 54.5) / 9.5, (fz - 33.5) / 6.8).length_squared()
				var center_island := Vector2((fx - 55.0) / 12.5, (fz - 56.5) / 11.5).length_squared()
				score -= 1.55 * exp(-west_islet) + 1.55 * exp(-east_islet) + 1.45 * exp(-north_islet) + 1.35 * exp(-center_island)

				# Pin ONLY compact rounded islet cores & natural rounded crossing headlands (never thin 1-tile lines!).
				var w_core := Vector2((fx - 34.5) / 4.2, (fz - 52.0) / 3.8).length_squared() <= 1.0 and x < w_strait_x0
				var e_core := Vector2((fx - 76.5) / 4.2, (fz - 52.0) / 3.8).length_squared() <= 1.0 and x > e_strait_x1
				var n_core := Vector2((fx - 54.5) / 4.8, (fz - 34.5) / 4.8).length_squared() <= 1.0 and z < n_strait_z0
				var c_w_head := Vector2((fx - 46.0) / 3.5, (fz - 53.0) / 4.5).length_squared() <= 1.0 and x > w_strait_x1
				var c_e_head := Vector2((fx - 65.0) / 3.5, (fz - 53.0) / 4.5).length_squared() <= 1.0 and x < e_strait_x0
				var c_n_head := Vector2((fx - 54.5) / 4.5, (fz - 48.0) / 4.5).length_squared() <= 1.0 and z > n_strait_z1
				if w_core or e_core or n_core or c_w_head or c_e_head or c_n_head:
					scores[idx_s] = -80.0
					continue

				# Pin the exact 2..4 tile straits at the 3 natural narrows.
				var in_w_strait := (z >= 50 and z <= 54 and x >= w_strait_x0 and x <= w_strait_x1)
				var in_e_strait := (z >= 50 and z <= 54 and x >= e_strait_x0 and x <= e_strait_x1)
				var in_n_strait := (x >= 52 and x <= 56 and z >= n_strait_z0 and z <= n_strait_z1)
				if in_w_strait or in_e_strait or in_n_strait:
					scores[idx_s] = 90.0
					continue

				# Organic meandering lake channels widening into coves away from the 3 crossing narrows (stopping well inside the mountain ring).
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

	# 2. Quantile threshold compensating for streams & woodland tarns carved afterward (scaled by land_scale).
	var sorted := scores.duplicate()
	sorted.sort()
	var pad_scale := 0.20 if scale_name == "mini" else (0.50 if scale_name == "small" else (0.85 if scale_name == "medium" else 1.0))
	var stream_pad := roundi(float(105 + density * 90 + (35 if layout == 1 else 0)) * pad_scale)
	var cut_idx := clampi(int(float(AREA[scale_name]) * float(scores.size())) + stream_pad, 0, scores.size() - 1)
	var cutoff := sorted[cut_idx]

	# 3. Assign ground & 3-sided stepped ring-mountain (环山) elevations across full 112x96 grid.
	for z in range(H):
		if budget != null and not await budget.checkpoint():
			return
		for x in range(W):
			tm.set_path(x, z, Map.PathKind.NONE)
			# Outer 6-tile frame: smooth W/N/E alpine mountain border stepping cleanly down into the south lake.
			if x < 6 or x >= W - 6 or z < 6 or z >= 90:
				var bc := _lake_border_cell(x, z, sz_w, sz_e)
				tm.set_ground(x, z, bc.x)
				tm.set_height(x, z, bc.y)
				continue

			var land := scores[(z - 6) * 100 + (x - 6)] <= cutoff
			if not land:
				tm.set_ground(x, z, G.SEA)
				tm.set_height(x, z, 0)
				continue

			var h := _lake_elevation(x, z, layout, hill, compact_scale, split, sz_w, sz_e, po)
			tm.set_ground(x, z, G.GRASS)
			tm.set_height(x, z, h)

	# 4. Mossy rocky shoreline along lake edges (strictly keeping the 2-tile outer mountain seam & vault landings safe).
	for z in range(6, 90):
		if budget != null and not await budget.checkpoint():
			return
		for x in range(6, 106):
			if tm.get_ground(x, z) != G.GRASS:
				continue
			if _is_lake_seam_apron(x, z, sz_w, sz_e):
				continue
			var touches_sea := false
			for d: Vector2i in DIRS:
				if tm.get_ground(x + d.x, z + d.y) == G.SEA:
					touches_sea = true
					break
			if not touches_sea:
				continue
			# Natural lakefront rhythm: mossy stone banks alternating softly with grassy lakeside edges (always ROCK_SHORE on narrow crossings & ferry landing).
			var bank_n := sin(float(x) * 0.26 + float(z) * 0.14 + float(layout) * 1.9) + cos(float(x) * 0.11 - float(z) * 0.09) * 0.55
			var near_ferry := absi(x - 55) <= 6 and z >= 82
			var on_crossing := split and ((z == 52 and ((x >= 36 and x <= 45) or (x >= 66 and x <= 75))) or (x == 54 and z >= 38 and z <= 46))
			if near_ferry or on_crossing or bank_n > -0.20:
				tm.set_ground(x, z, G.ROCK_SHORE)
				tm.set_height(x, z, 0)
			else:
				tm.set_height(x, z, 1)

	# 5. Stamp central Lakeside Town Plaza, two guaranteed L1 lawns, and welcoming path to ferry dock.
	for z in range(po.y - 2, 86):
		var half_w := 6 if z <= po.y + 10 else maxi(3, 6 - int((z - po.y - 10) * 0.16))
		for x in range(55 - half_w, 56 + half_w):
			var in_plaza := Rect2i(po, Vector2i(6, 5)).has_point(Vector2i(x, z))
			var in_lawns := Rect2i(50, po.y + 7, 3, 3).has_point(Vector2i(x, z)) or Rect2i(58, po.y + 7, 3, 3).has_point(Vector2i(x, z))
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
				if x in [54, 55] and z >= po.y + 5:
					tm.set_path(x, z, Map.PathKind.DIRT)

	# 6. Stamp Lakeside Ferry Pier at (55, 86..89) with open water channel flanking it.
	for x in range(52, 59):
		for z in range(86, 90):
			var dock := absi(x - 55) <= 1
			tm.set_ground(x, z, G.AIRPORT_DOCK if dock else G.SEA)
			tm.set_height(x, z, 0)
			if dock:
				tm.set_path(x, z, Map.PathKind.WOOD)

	# 7. Guarantee clean vault landings on split crossing targets (height <= 1, walkable land).
	if split:
		for c: Vector2i in [Vector2i(33, 52), Vector2i(77, 52), Vector2i(54, 36)]:
			if tm.get_ground(c.x, c.y) != G.GRASS:
				tm.set_ground(c.x, c.y, G.GRASS)
			tm.set_height(c.x, c.y, 1)
		for x in range(33, 49):
			if x < w_strait_x0 or x > w_strait_x1:
				if tm.get_ground(x, 52) == G.GRASS and tm.get_height(x, 52) > 1:
					tm.set_height(x, 52, 1)
		for x in range(61, 78):
			if x < e_strait_x0 or x > e_strait_x1:
				if tm.get_ground(x, 52) == G.GRASS and tm.get_height(x, 52) > 1:
					tm.set_height(x, 52, 1)
		for z in range(35, po.y + 1):
			if z < n_strait_z0 or z > n_strait_z1:
				if tm.get_ground(54, z) == G.GRASS and tm.get_height(54, z) > 1:
					tm.set_height(54, z, 1)


static func _lake_elevation(x: int, z: int, layout: int, hill: int, compact_scale: bool, split: bool, sz_w: int, sz_e: int, po: Vector2i) -> int:
	## Computes 3-sided ring-mountain (环山) stepped elevation (1..3) with organic alpine spurs & layout terraces.
	var W := Map.WIDTH
	var fx := float(x)
	var fz := float(z)
	var edge_n := z
	var edge_w := x
	var edge_e := W - 1 - x
	var edge := mini(edge_n, mini(edge_w, edge_e))
	var sz_side := sz_w if x < W / 2 else sz_e

	# Guarantee smooth L3(border) -> L2(edge==6) -> L1(edge==7) transition with zero sheer cliff drops!
	var on_l3_wall := (z == 6) or (x == 6 and z <= sz_w - 4) or (x == W - 7 and z <= sz_e - 4)
	if on_l3_wall:
		# Allow organic L3 spurs to spill onto edge==6 in balanced/alpine modes, otherwise cleanly L2.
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
		if z < sz_side - 5:
			return 2
		return 1

	# Keep plaza basin, lawns, and ferry approach cleanly on L1.
	if z >= po.y - 3 and x >= po.x - 4 and x <= po.x + 10:
		return 1
	if z >= sz_side - 4:
		return 1

	# Organic mountain-ring spurs wrapping West, North, and East.
	var spur := sin(fx * 0.15 + fz * 0.17 + float(layout) * 1.4) * 2.2 + cos(fx * 0.08 - fz * 0.11 + float(layout) * 0.5) * 1.35
	var step_n := sin(fx * 0.11 - fz * 0.13 + float(layout)) * 1.4
	var l3_base := 6.0
	var l2_base := 8.5
	if hill == 0: # flat: crisp, restrained 3-sided mountain framing + broad buildable L1 interior
		l3_base = 6.0
		l2_base = 7.5 if compact_scale else 8.8
	elif hill == 1: # balanced: lush classic stepped 环山 amphitheater
		l3_base = 7.8 if compact_scale else 9.8
		l2_base = 11.5 if compact_scale else 15.2
	else: # alpine: grand towering highland ridges & dramatic cascades
		l3_base = 9.8 if compact_scale else 12.8
		l2_base = 15.0 if compact_scale else 20.5

	var l3_lim := roundi(l3_base + spur * (0.45 if hill == 0 else (0.75 if compact_scale else 1.0)))
	var l2_lim := roundi(l2_base + spur * (0.45 if hill == 0 else (0.75 if compact_scale else 1.0)) + step_n * (0.4 if hill == 0 else 1.0))

	var h := 1
	if edge < l3_lim and z < sz_side - 6 and hill > 0:
		h = 3
	elif edge < l2_lim and z < sz_side - 5:
		h = 2

	# Guaranteed scenic northern highland spur/terrace so the starter L1->L2 ramp ALWAYS lands naturally (even on flat/mini).
	if split:
		var ramp_knoll_r := Vector2((fx - 54.5) / (7.0 if hill == 0 else 9.5), (fz - 28.0) / (3.8 if hill == 0 else 4.8)).length()
		if ramp_knoll_r <= 1.0 and z <= 31:
			h = maxi(h, 2)
	else:
		# Connected organically to the northern mountain foothill (zero floating detached bump in flat mode!).
		var spur_depth := 25.0 - absf(fx - 54.0) * 0.55 + sin(fx * 0.22 + float(layout)) * 1.4
		if z <= roundi(spur_depth) and x >= 40 and x <= 68:
			h = maxi(h, 2)

	# Layout-specific inner alpine terraces (scaled gracefully by relief).
	if hill >= 1 and z >= 12 and z <= 44 and x >= 12 and x <= 99:
		var boost := 4 if hill == 2 else 0
		var r_l2 := false
		var r_l3 := false
		match layout:
			0: # 松岚湖: Broad NE & NW forested amphitheater hills overlooking the central bay
				if z <= 32 + boost - int(absf(fx - 56.0) * 0.14):
					r_l2 = true
				if z <= 20 + boost and (x <= 44 or x >= 68):
					r_l3 = true
			1: # 双溪湖: Twin flanking highland ridges framing a wide central valley
				if z <= 36 + boost and (x <= 40 or x >= 72):
					r_l2 = true
				elif z <= 26 + boost:
					r_l2 = true
				if z <= 22 + boost and (x <= 35 or x >= 77):
					r_l3 = true
			2: # 枫林湖: Central terraced maple plateau (L2) for the alpine tarn + high L3 wings
				if z <= 35 + boost and x >= 22 and x <= 90:
					r_l2 = true
				if z <= 21 + boost and (x <= 42 or x >= 70):
					r_l3 = true
			3: # 月湾湖: Steep northern lookout crescent cradling the twin crescent bays
				var dc := Vector2((fx - 56.0) * 0.68, fz - 22.0).length()
				if dc < 20.0 + float(boost) or z <= 25 + boost:
					r_l2 = true
				if dc < 10.5 + float(boost) * 0.6 and z <= 21 + boost:
					r_l3 = true
			4: # 千岛松汀: Stepped northern amphitheater + gentle alpine knoll on the northern island
				if z <= 24 + boost:
					r_l2 = true
				if Vector2((fx - 55.0) / 10.5, (fz - 28.0) / 4.5).length() <= 1.0:
					r_l2 = true
				if z <= 17 + boost and (x <= 40 or x >= 72):
					r_l3 = true
			_: # 叠翠半岛: Three-tier cascading northern ridge stepping down onto the central peninsula
				if z <= 34 + boost and x >= 38 and x <= 74:
					r_l2 = true
				if z <= 26 + boost:
					r_l2 = true
				if z <= 21 + boost and x >= 42 and x <= 70:
					r_l3 = true
		if compact_scale:
			# Keep compact lake islands & straits airy while preserving the northern mountain silhouette.
			if z > 33:
				r_l2 = false
				r_l3 = false
		if r_l3:
			h = maxi(h, 3)
		elif r_l2:
			h = maxi(h, 2)

	return h


static func streams(tm: Map, p: Dictionary, budget: Budget = null) -> void:
	if tm.is_lake():
		await _lake_streams(tm, p, budget)
		return
	# Island stream routing: downhill from northern spring to first shore.
	var density := WATER.find(p.water_density)
	for i in range(density + 1):
		if budget != null and not await budget.checkpoint():
			return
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
	var hit_sea := false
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
				hit_sea = true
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
		if hit_sea:
			break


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


static func _has_lake_bridge_crossing(tm: Map, po: Vector2i, budget: Budget = null) -> bool:
	## Mirrors IsleIslandGen._place_starter_bridge scan so every Lake map is guaranteed a scenic bridge site.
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


static func _lake_streams(tm: Map, p: Dictionary, budget: Budget = null) -> void:
	var layout := tm.layout_id
	var density := WATER.find(p.water_density)
	var scale_name := String(p.land_scale)
	var split: bool = layout == 4 or scale_name in ["mini", "small"]
	var po := tm.get_plaza_origin()
	var tips := _lake_border_tips(layout)
	var protected: Array[Rect2i] = [
		Rect2i(po.x - 1, po.y - 1, 8, 7),
		Rect2i(50, po.y + 7, 3, 3),
		Rect2i(58, po.y + 7, 3, 3),
		Rect2i(52, po.y + 4, 7, 86 - po.y),
		Rect2i(50, 29, 8, 5), # Keep northern starter ramp corridor crisp and dry!
	]
	if split:
		protected.append(Rect2i(32, 51, 13, 3))
		protected.append(Rect2i(66, 51, 13, 3))
		protected.append(Rect2i(53, 35, 3, 13))

	var hw := 1.05 if density == 0 else (1.15 if density == 1 else 1.25)
	if budget != null and not await budget.checkpoint():
		return
	match layout:
		0: # 松岚湖: Eastern alpine creek entering east cove + secluded woodland tarn in west glade
			_carve_lake_creek(tm, Vector2(76, 17), Vector2(74, 48), hw, protected, tips)
			if budget != null and not await budget.checkpoint():
				return
			_carve_lake_creek(tm, Vector2(74, 48), Vector2(80, 84), hw + 0.08, protected, tips)
			if density >= 1:
				if budget != null and not await budget.checkpoint():
					return
				_carve_lake_tarn(tm, 29, 59, 4.0, 2.8, 1, protected, tips)
			if density >= 2:
				if budget != null and not await budget.checkpoint():
					return
				_carve_lake_creek(tm, Vector2(30, 18), Vector2(32, 52), hw, protected, tips)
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
				_carve_lake_creek(tm, Vector2(34, 46), Vector2(78, 46), 1.05, protected, tips)
				if budget != null and not await budget.checkpoint():
					return
				_carve_lake_tarn(tm, 67, 66, 3.4, 2.4, 1, protected, tips)
		2: # 枫林湖: High alpine tarn cascading down the central cliff into the eastern lake cove
			_carve_lake_tarn(tm, 60, 26, 4.6, 2.8, 0, protected, tips)
			if budget != null and not await budget.checkpoint():
				return
			_carve_lake_creek(tm, Vector2(60, 28), Vector2(68, 48), hw, protected, tips)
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
				_carve_lake_creek(tm, Vector2(34, 18), Vector2(36, 62), hw, protected, tips)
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
			_carve_lake_creek(tm, Vector2(62, 16), Vector2(64, 46), hw, protected, tips)
			if budget != null and not await budget.checkpoint():
				return
			_carve_lake_creek(tm, Vector2(64, 46), Vector2(66, 76), hw + 0.05, protected, tips)
			if density >= 1:
				if budget != null and not await budget.checkpoint():
					return
				_carve_lake_creek(tm, Vector2(45, 18), Vector2(44, 48), hw, protected, tips)
			if density >= 2:
				if budget != null and not await budget.checkpoint():
					return
				_carve_lake_tarn(tm, 56, 23, 3.5, 2.2, 0, protected, tips)

	# Guarantee every Lake map (including compact mini/archipelago scales) has a genuine scenic L1 creek crossing for the starter bridge.
	var has_bridge := await _has_lake_bridge_crossing(tm, po, budget)
	if budget != null and budget.cancelled:
		return
	if not has_bridge:
		if budget != null and not await budget.checkpoint():
			return
		# Pick the side of the central plaza island with open grass and carve a short scenic outlet brook into the lake!
		var bx := 62 if (layout in [0, 2, 5]) else 46
		if po.x <= 50 and bx == 46:
			bx = 62
		var start_z := po.y + 1
		var end_z := mini(74, po.y + 14)
		for z in range(start_z, end_z + 1):
			var reach_sea := false
			for dx in range(-1, 3):
				var tx := bx + dx
				var c := Vector2i(tx, z)
				var blocked := false
				for pr in protected:
					if pr.has_point(c):
						blocked = true
						break
				if blocked:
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
		# If a narrow mini island shoreline started closer than 4 rows, gently ensure the 4x3 creek mouth banks stay dry L1 grass.
		var has_bridge_after := await _has_lake_bridge_crossing(tm, po, budget)
		if budget != null and budget.cancelled:
			return
		if not has_bridge_after:
			for z in range(po.y + 1, po.y + 5):
				for dx in range(-1, 3):
					var tx := bx + dx
					if tm.get_ground(tx, z) == G.PLAZA:
						continue
					tm.set_ground(tx, z, G.RIVER if dx in [0, 1] else G.GRASS)
					tm.set_height(tx, z, 1)

	await _stamp_lake_jetty(tm, budget)


static func _stamp_lake_jetty(tm: Map, budget: Budget = null) -> void:
	## Places the lakeside cedar fishing jetty anchored cleanly onto a real lakeside bank, clear of creeks & ferry channel.
	var layout := tm.layout_id
	var po := tm.get_plaza_origin()
	var candidates: Array[int] = [74, 65, 81, 44, 36]
	if layout % 2 != 0:
		candidates = [37, 44, 65, 74, 81]
	var chosen := Vector2i(-1, -1)
	for cx in candidates:
		if budget != null and not await budget.checkpoint():
			return
		if absi(cx - 55) <= 5:
			continue
		for sz in range(84, maxi(48, po.y), -1):
			var g_bank := tm.get_ground(cx, sz)
			if not (g_bank == G.GRASS or g_bank == G.ROCK_SHORE) or tm.get_height(cx, sz) > 1:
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
		# Guaranteed fallback right off the southeastern shore of the ferry peninsula.
		var fx := 60
		var fz := po.y + 10
		while fz < 85 and tm.get_ground(fx, fz) != G.SEA:
			fz += 1
		chosen = Vector2i(fx, clampi(fz, po.y + 10, 85))
	tm.landmarks["lake_jetty_tile"] = [chosen.x, chosen.y]
	for i in range(3):
		var tz := chosen.y + i
		if Map.in_bounds(chosen.x, tz) and tz < 89:
			tm.set_ground(chosen.x, tz, G.AIRPORT_DOCK)
			tm.set_height(chosen.x, tz, 0)
			tm.set_path(chosen.x, tz, Map.PathKind.WOOD)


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
