extends RefCounted
class_name IsleRoomLayout
## Pure static 0.5m-cell indoor layout math & unified placement validator shared by
## IsleHome (M3), IsleVillagers (M4), and IsleInteriorDecorUI (preview == commit truth!).

const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")

const CELL_M: float = 0.5


static func get_item_footprint(item_id: String, db: IsleContentDBScript, rot_deg: int = 0) -> Vector2i:
	var w2 := 2
	var d2 := 2
	if db != null and db.has_item(item_id):
		var def := db.get_item(item_id)
		var fp: Variant = def.get("fp", null)
		if fp is Array and (fp as Array).size() >= 2:
			w2 = clampi(int((fp as Array)[0]), 1, 10)
			d2 = clampi(int((fp as Array)[1]), 1, 10)
		else:
			var cat := String(def.get("category", ""))
			if cat in ["fish", "bug", "fossil"]:
				w2 = 2; d2 = 2
	var norm_rot := posmod(rot_deg, 360)
	if norm_rot == 90 or norm_rot == 270:
		return Vector2i(d2, w2)
	return Vector2i(w2, d2)


static func get_item_place_layer(item_id: String, db: IsleContentDBScript) -> String:
	## Returns "floor" | "rug" | "wall" | "surface"
	if db != null and db.has_item(item_id):
		var def := db.get_item(item_id)
		var pl := String(def.get("place", "")).strip_edges().to_lower()
		if pl in ["floor", "rug", "wall", "surface"]:
			return pl
		var tags: Array = def.get("tags", []) as Array
		if tags.has("rug"):
			return "rug"
		if tags.has("wall"):
			return "wall"
	return "floor"


static func item_is_table_host(item_id: String, db: IsleContentDBScript) -> bool:
	if db == null or not db.has_item(item_id):
		return false
	var tags: Array = db.get_item(item_id).get("tags", []) as Array
	return tags.has("table") or item_id in ["furn_wooden_table", "furn_dining_table", "furn_stone_table", "furn_diy_workbench"]


static func cell_to_world_center(x2: int, z2: int, fp_rot: Vector2i) -> Vector3:
	return Vector3(
		(float(x2) + float(fp_rot.x) * 0.5) * CELL_M,
		0.0,
		(float(z2) + float(fp_rot.y) * 0.5) * CELL_M
	)


static func world_to_min_cell(wx: float, wz: float, fp_rot: Vector2i) -> Vector2i:
	var cx2 := int(roundf(wx / CELL_M - float(fp_rot.x) * 0.5))
	var cz2 := int(roundf(wz / CELL_M - float(fp_rot.y) * 0.5))
	return Vector2i(cx2, cz2)


static func world_to_cell2(wx: float, wz: float) -> Vector2i:
	return Vector2i(int(floor(wx / CELL_M)), int(floor(wz / CELL_M)))


static func _mask_at(mask: PackedByteArray, w: int, h: int, ox: int, oz: int, x2: int, z2: int) -> int:
	var ix := x2 - ox
	var iz := z2 - oz
	if ix < 0 or iz < 0 or ix >= w or iz >= h:
		return 0
	return int(mask[iz * w + ix])


static func can_place(
	layout: Array,
	mask_info: Dictionary,
	item_id: String,
	x2: int,
	z2: int,
	rot_deg: int,
	db: IsleContentDBScript,
	ignore_uid: String = "",
	player_cell2: Vector2i = Vector2i(99999, 99999)
) -> Dictionary:
	## Unified single-source-of-truth placement validator (used by BOTH 3D ghost preview AND atomic commit!).
	var norm_rot := posmod(rot_deg, 360)
	if not (norm_rot in [0, 90, 180, 270]):
		return {"ok": false, "reason": "invalid_rot", "label": "旋转角度无效"}

	var mw: int = int(mask_info.get("w", 0))
	var mh: int = int(mask_info.get("h", 0))
	var ox: int = int(mask_info.get("ox", 0))
	var oz: int = int(mask_info.get("oz", 0))
	var place_mask: PackedByteArray = mask_info.get("placeable_mask", PackedByteArray()) as PackedByteArray
	var walk_mask: PackedByteArray = mask_info.get("walkable_mask", PackedByteArray()) as PackedByteArray
	var wall_mask: PackedByteArray = mask_info.get("wall_mask", PackedByteArray()) as PackedByteArray
	if mw <= 0 or mh <= 0 or place_mask.size() != mw * mh:
		return {"ok": false, "reason": "invalid_room_mask", "label": "房间范围无效"}

	var fp := get_item_footprint(item_id, db, norm_rot)
	var layer := get_item_place_layer(item_id, db)

	# 1. Room bounds & door-corridor mask check
	var on_wall := false
	for dz in range(fp.y):
		for dx in range(fp.x):
			var cx := x2 + dx
			var cz := z2 + dz
			if layer == "wall":
				if _mask_at(wall_mask, mw, mh, ox, oz, cx, cz) == 1:
					on_wall = true
				elif _mask_at(place_mask, mw, mh, ox, oz, cx, cz) == 0:
					return {"ok": false, "reason": "wall_required", "label": "需贴墙摆放"}
			else:
				var pm := _mask_at(place_mask, mw, mh, ox, oz, cx, cz)
				if pm == 0:
					var wm := _mask_at(walk_mask, mw, mh, ox, oz, cx, cz)
					if wm == 1:
						return {"ok": false, "reason": "blocks_doorway", "label": "挡住出入口"}
					return {"ok": false, "reason": "outside_room", "label": "超出房间边界"}
	if layer == "wall" and not on_wall:
		return {"ok": false, "reason": "wall_required", "label": "需贴墙摆放"}

	# 2. Int-AABB overlap check (layer-aware: rugs live below floor; surface items stack cleanly on tables!)
	var cand_rect := Rect2i(x2, z2, fp.x, fp.y)
	var mounted_on_host_uid := ""
	var surface_y := 0.0

	for ex_v in layout:
		var ex := ex_v as Dictionary
		var euid := String(ex.get("uid", ""))
		if not ignore_uid.is_empty() and euid == ignore_uid:
			continue
		var eid := String(ex.get("id", ""))
		var erot := int(ex.get("rot", 0))
		var efp := get_item_footprint(eid, db, erot)
		var ex2 := int(ex.get("x2", 0))
		var ez2 := int(ex.get("z2", 0))
		var ex_rect := Rect2i(ex2, ez2, efp.x, efp.y)
		if not cand_rect.intersects(ex_rect):
			continue
		var elayer := get_item_place_layer(eid, db)
		if layer == "rug":
			if elayer == "rug":
				return {"ok": false, "reason": "overlap", "label": "此处已有地毯"}
			continue
		if elayer == "rug":
			continue
		if layer == "wall":
			if elayer == "wall":
				return {"ok": false, "reason": "overlap", "label": "墙面已有挂饰"}
			continue
		if elayer == "wall":
			continue
		if layer == "surface" and elayer == "floor" and item_is_table_host(eid, db):
			mounted_on_host_uid = euid
			surface_y = 0.86
			continue
		if layer == "floor" and elayer == "surface" and item_is_table_host(item_id, db):
			continue
		return {"ok": false, "reason": "overlap", "label": "此处已有家具"}

	# 3. Actor capsule check (floor blocking items shouldn't drop directly onto the player!)
	if layer == "floor" and mounted_on_host_uid.is_empty():
		var pr := Rect2i(player_cell2.x, player_cell2.y, 1, 1)
		if cand_rect.intersects(pr):
			return {"ok": false, "reason": "overlaps_player", "label": "不能压在角色位置"}

	# 4. Flood-fill connectivity check: ensure front exit stays reachable from every room link!
	if layer == "floor" and not _check_door_connectivity(layout, mask_info, cand_rect, ignore_uid, db):
		return {"ok": false, "reason": "blocks_passage", "label": "挡住了通道"}

	return {
		"ok": true,
		"fp": fp,
		"layer": layer,
		"host_uid": mounted_on_host_uid,
		"surface_y": surface_y,
	}


static func _check_door_connectivity(
	layout: Array,
	mask_info: Dictionary,
	extra_blocked_rect: Rect2i,
	ignore_uid: String,
	db: IsleContentDBScript
) -> bool:
	var targets: Array = mask_info.get("connectivity_cells", []) as Array
	if targets.size() <= 1:
		return true
	var mw: int = int(mask_info.get("w", 0))
	var mh: int = int(mask_info.get("h", 0))
	var ox: int = int(mask_info.get("ox", 0))
	var oz: int = int(mask_info.get("oz", 0))
	var walk_mask: PackedByteArray = mask_info.get("walkable_mask", PackedByteArray()) as PackedByteArray
	var grid := walk_mask.duplicate()

	# Stamp existing floor items + candidate rect as blocked
	for ex_v in layout:
		var ex := ex_v as Dictionary
		if not ignore_uid.is_empty() and String(ex.get("uid", "")) == ignore_uid:
			continue
		var eid := String(ex.get("id", ""))
		if get_item_place_layer(eid, db) != "floor":
			continue
		var efp := get_item_footprint(eid, db, int(ex.get("rot", 0)))
		var ex2 := int(ex.get("x2", 0))
		var ez2 := int(ex.get("z2", 0))
		for dz in range(efp.y):
			for dx in range(efp.x):
				var ix := ex2 + dx - ox
				var iz := ez2 + dz - oz
				if ix >= 0 and iz >= 0 and ix < mw and iz < mh:
					grid[iz * mw + ix] = 0
	for dz in range(extra_blocked_rect.size.y):
		for dx in range(extra_blocked_rect.size.x):
			var ix := extra_blocked_rect.position.x + dx - ox
			var iz := extra_blocked_rect.position.y + dz - oz
			if ix >= 0 and iz >= 0 and ix < mw and iz < mh:
				grid[iz * mw + ix] = 0

	var start: Vector2i = targets[0] as Vector2i
	var sx := start.x - ox
	var sz := start.y - oz
	if sx < 0 or sz < 0 or sx >= mw or sz >= mh or grid[sz * mw + sx] == 0:
		return false

	var visited := PackedByteArray()
	visited.resize(mw * mh)
	visited.fill(0)
	var q: Array[Vector2i] = [Vector2i(sx, sz)]
	visited[sz * mw + sx] = 1
	var head := 0
	while head < q.size():
		var cur := q[head]
		head += 1
		for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var nx: int = cur.x + d.x
			var nz: int = cur.y + d.y
			if nx >= 0 and nz >= 0 and nx < mw and nz < mh:
				var idx: int = nz * mw + nx
				if visited[idx] == 0 and grid[idx] == 1:
					visited[idx] = 1
					q.append(Vector2i(nx, nz))

	for ti in range(1, targets.size()):
		var tc := targets[ti] as Vector2i
		var tx := tc.x - ox
		var tz := tc.y - oz
		if tx < 0 or tz < 0 or tx >= mw or tz >= mh or visited[tz * mw + tx] == 0:
			return false
	return true


static func find_spiral_free_spot(
	layout: Array,
	mask_info: Dictionary,
	item_id: String,
	pref_x2: int,
	pref_z2: int,
	rot_deg: int,
	db: IsleContentDBScript
) -> Dictionary:
	var best := can_place(layout, mask_info, item_id, pref_x2, pref_z2, rot_deg, db)
	if bool(best.get("ok", false)):
		return {"ok": true, "x2": pref_x2, "z2": pref_z2}
	for r in range(1, 14):
		for dz in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if absi(dx) != r and absi(dz) != r:
					continue
				var cx := pref_x2 + dx
				var cz := pref_z2 + dz
				if bool(can_place(layout, mask_info, item_id, cx, cz, rot_deg, db).get("ok", false)):
					return {"ok": true, "x2": cx, "z2": cz}
	return {"ok": false}
