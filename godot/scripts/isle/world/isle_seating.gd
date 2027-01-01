extends RefCounted
## Match the block selected by the item forge. Socket offsets are in model space.
const Forge = preload("res://scripts/isle/world/isle_item_model_forge.gd")
const IsleWorldPropsScript = preload("res://scripts/isle/world/isle_world_props.gd")


static func effective_sockets(bid: String, iid: String, raw_sockets: Array) -> Array:
	if iid in ["furn_south_wood_gazebo", "furn_plaza_stone_fountain"]:
		var z := 0.6 if iid == "furn_south_wood_gazebo" else 1.32
		return [{"type": "seat", "offset": [-0.8, 0.55, z]}, {"type": "seat", "offset": [0.8, 0.55, z]}]
	if bid == "prop_garden_bench" or iid == "furn_garden_bench":
		return [
			{"type": "seat", "offset": [-0.64, 0.777, 0.075], "facing_deg": 0.0},
			{"type": "seat", "offset": [0.64, 0.777, 0.075], "facing_deg": 0.0},
		]
	if iid == "furn_driftwood_bench":
		return [
			{"type": "seat", "offset": [-0.44, 0.48, 0.04], "facing_deg": 0.0},
			{"type": "seat", "offset": [0.44, 0.48, 0.04], "facing_deg": 0.0},
		]
	if iid == "farm_bench":
		return [
			{"type": "seat", "offset": [-0.64, 0.708, 0.04], "facing_deg": 0.0},
			{"type": "seat", "offset": [0.64, 0.708, 0.04], "facing_deg": 0.0},
		]
	return raw_sockets


static func outdoor(db, catalog: ValleyCatalog, map, placement: Dictionary, hint: Vector3) -> Dictionary:
	var center: Vector3 = map.cell_center_world(placement.cx, placement.cz)
	center += Vector3(placement.get("w", 1) - 1, 0, placement.get("h", 1) - 1) * map.TILE_SIZE_M * 0.5
	center.y = map.world_surface_y(center.x, center.z)
	return resolve(db, catalog, placement.item_id, placement.id, center, placement.get("rot", 0), hint, -1, IsleWorldPropsScript.WORLD_OUTDOOR_FURN_SCALE)


static func resolve_block(catalog: ValleyCatalog, bid: String, uid: String, origin: Vector3, rot: float, hint: Vector3, preferred_slot := -1, extra_scale: float = 1.0) -> Dictionary:
	var block: Dictionary = catalog.get_block(bid) if (catalog != null and not bid.is_empty() and catalog.has_block(bid)) else {}
	var scale := maxf(0.25, extra_scale)
	var local := (hint - origin).rotated(Vector3.UP, -deg_to_rad(rot))
	var front := float(block.get("aabb", {}).get("max", [0, 0, 0.5])[2]) * scale
	var offset := Vector3(0.0, 0.55 * scale, 0.06 * scale)
	var facing := rot
	var index := 0
	var nearest := INF
	var sockets: Array = effective_sockets(bid, "", block.get("sockets", []))
	for i in sockets.size():
		var socket: Dictionary = sockets[i]
		if socket.get("type") not in ["seat", "sleep"]:
			continue
		var xyz: Array = socket.offset
		var pos := Vector3(xyz[0], xyz[1], xyz[2]) * scale
		var dist := Vector2(local.x - pos.x, local.z - pos.z).length_squared()
		if i != preferred_slot and dist >= nearest:
			continue
		nearest = dist
		offset = pos
		facing = rot + float(socket.get("facing_deg", 0))
		index = i
		if socket.get("type") == "sleep":
			offset.z = front - 0.58 * scale
		if i == preferred_slot:
			break
	var anchor := origin + offset.rotated(Vector3.UP, deg_to_rad(rot))
	var depth := front - offset.z
	var front_dir := Vector3(0.0, 0.0, 1.0).rotated(Vector3.UP, deg_to_rad(facing))
	return {
		"slot": index, "anchor_pos": anchor, "socket_uid": "%s:%d" % [uid, index], "facing_deg": facing,
		"origin": origin, "front_reach": maxf(0.45, front + 0.55),
		"stand_front_pos": Vector3(anchor.x, origin.y, anchor.z) + front_dir * maxf(0.55, depth + 0.55),
		"torso_z_bias": clampf(depth * 0.38, 0.08, 0.24),
		"leg_z_advance": depth + 0.24,
	}


static func resolve(db, catalog: ValleyCatalog, iid: String, uid: String, origin: Vector3, rot: float, hint: Vector3, preferred_slot := -1, extra_scale: float = 1.0) -> Dictionary:
	var block: Dictionary = {}
	var scale := 1.0
	if catalog != null and db != null:
		var bid := String(db.get_item(iid).get("block_id", ""))
		if bid.is_empty() or not catalog.has_block(bid):
			var upgrade: Dictionary = Forge.CURATED_CATALOG_UPGRADES.get(iid, {})
			bid = upgrade.get("bid", "")
			scale = upgrade.get("scale", 1.0)
		if not bid.is_empty() and catalog.has_block(bid):
			block = catalog.get_block(bid)
	if iid not in ["furn_south_wood_gazebo", "furn_plaza_stone_fountain"]:
		scale *= maxf(0.25, extra_scale)

	var local := (hint - origin).rotated(Vector3.UP, -deg_to_rad(rot))
	var front := float(block.get("aabb", {}).get("max", [0, 0, 0.5])[2]) * scale
	var offset := Vector3(0, 0.5, 0)
	var facing := rot
	var index := 0
	var nearest := INF
	var resolved_bid := String(block.get("id", ""))
	var sockets: Array = effective_sockets(resolved_bid, iid, block.get("sockets", []))
	for i in sockets.size():
		var socket: Dictionary = sockets[i]
		if socket.get("type") not in ["seat", "sleep"]:
			continue
		var xyz: Array = socket.offset
		var pos := Vector3(xyz[0], xyz[1], xyz[2]) * scale
		var dist := Vector2(local.x - pos.x, local.z - pos.z).length_squared()
		if i != preferred_slot and dist >= nearest:
			continue
		nearest = dist
		offset = pos
		facing = rot + float(socket.get("facing_deg", 0))
		index = i
		# The sleep socket marks the mattress centre. Sit on the foot end.
		if socket.type == "sleep":
			offset.z = front - 0.58 * scale
		if i == preferred_slot:
			break
	if nearest == INF:
		var fb_sc := maxf(0.25, extra_scale)
		match iid:
			"furn_stone_stool":
				offset.y = 0.62 * fb_sc
				front = 0.42 * fb_sc
			"furn_cafe_barstool":
				offset = Vector3(0.0, 0.72, 0.04) * fb_sc
				front = 0.36 * fb_sc
			"furn_crescent_chair":
				offset = Vector3(-0.10, 0.60, 0.12) * fb_sc
				front = 0.47 * fb_sc
			"furn_driftwood_bench":
				offset = Vector3(0.0, 0.48, 0.04) * fb_sc
				front = 0.36 * fb_sc
			"furn_hay_bed":
				offset = Vector3(0.0, 0.46, 0.31) * fb_sc
				front = 0.89 * fb_sc
	var anchor := origin + offset.rotated(Vector3.UP, deg_to_rad(rot))
	var depth := front - offset.z
	var front_dir := Vector3(0.0, 0.0, 1.0).rotated(Vector3.UP, deg_to_rad(facing))
	return {
		"slot": index, "anchor_pos": anchor, "socket_uid": "%s:%d" % [uid, index], "facing_deg": facing,
		"origin": origin, "front_reach": maxf(0.45, front + 0.55),
		"stand_front_pos": Vector3(anchor.x, origin.y, anchor.z) + front_dir * maxf(0.55, depth + 0.55),
		"torso_z_bias": clampf(depth * 0.38, 0.08, 0.24),
		"leg_z_advance": depth + 0.24,
	}


static func approach_candidates(seat: Dictionary) -> Array[Dictionary]:
	## Generates ordered approach spots along the seat's OPEN front & side arc (never preferring behind the backrest!),
	## working cleanly for cardinal AND 45-degree diagonally rotated chairs/sofas/benches.
	var anchor: Vector3 = seat.get("anchor_pos", seat.get("origin", Vector3.ZERO)) as Vector3
	var origin_y: float = (seat.get("origin", anchor) as Vector3).y
	var fdeg: float = float(seat.get("facing_deg", 0.0))
	var base_r: float = maxf(0.68, float(seat.get("front_reach", 0.92)))
	var out: Array[Dictionary] = []
	var angle_specs := [
		[0.0, 0.0],
		[35.0, 0.12], [-35.0, 0.12],
		[70.0, 0.26], [-70.0, 0.26],
		[100.0, 0.45], [-100.0, 0.45],
		[140.0, 1.60], [-140.0, 1.60],
		[180.0, 2.20],
	]
	for rad_add: float in [0.0, 0.28, 0.58]:
		var dist := base_r + rad_add
		for aspec in angle_specs:
			var ang_deg := fdeg + float(aspec[0])
			var dir := Vector3(sin(deg_to_rad(ang_deg)), 0.0, cos(deg_to_rad(ang_deg)))
			out.append({
				"pos": Vector3(anchor.x + dir.x * dist, origin_y, anchor.z + dir.z * dist),
				"penalty": float(aspec[1]) + rad_add * 0.35,
				"is_back": absf(float(aspec[0])) > 110.0,
			})
	return out
