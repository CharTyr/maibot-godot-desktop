extends RefCounted
## Match the block selected by the item forge. Socket offsets are in model space.
const Forge = preload("res://scripts/isle/world/isle_item_model_forge.gd")
const IsleWorldPropsScript = preload("res://scripts/isle/world/isle_world_props.gd")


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
	var sockets: Array = block.get("sockets", [])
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
		if i == preferred_slot:
			break
	var anchor := origin + offset.rotated(Vector3.UP, deg_to_rad(rot))
	var depth := front - offset.z
	return {
		"slot": index, "anchor_pos": anchor, "socket_uid": "%s:%d" % [uid, index], "facing_deg": facing,
		"stand_front_pos": origin + Vector3(offset.x, 0, front + 0.6).rotated(Vector3.UP, deg_to_rad(rot)),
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
	scale *= maxf(0.25, extra_scale)

	var local := (hint - origin).rotated(Vector3.UP, -deg_to_rad(rot))
	var front := float(block.get("aabb", {}).get("max", [0, 0, 0.5])[2]) * scale
	var offset := Vector3(0, 0.5, 0)
	var facing := rot
	var index := 0
	var nearest := INF
	var sockets: Array = block.get("sockets", [])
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
			offset.z = front - 0.58
		if i == preferred_slot:
			break
	if nearest == INF:
		var fb_sc := maxf(0.25, extra_scale)
		match iid:
			"furn_stone_stool":
				offset.y = 0.62 * fb_sc
				front = 0.42 * fb_sc
			"furn_crescent_chair":
				offset = Vector3(-0.10, 0.60, 0.12) * fb_sc
				front = 0.47 * fb_sc
			"furn_driftwood_bench":
				offset = Vector3(0.0, 0.48, 0.04) * fb_sc
				front = 0.36 * fb_sc
	var anchor := origin + offset.rotated(Vector3.UP, deg_to_rad(rot))
	var depth := front - offset.z
	return {
		"slot": index, "anchor_pos": anchor, "socket_uid": "%s:%d" % [uid, index], "facing_deg": facing,
		"stand_front_pos": origin + Vector3(offset.x, 0, front + 0.6).rotated(Vector3.UP, deg_to_rad(rot)),
		"torso_z_bias": clampf(depth * 0.38, 0.08, 0.24),
		"leg_z_advance": depth + 0.24,
	}
