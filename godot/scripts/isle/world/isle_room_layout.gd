extends RefCounted
class_name IsleRoomLayout
## Pure static 0.5m-cell indoor layout math & unified placement validator shared by
## IsleHome (M3), IsleVillagers (M4), and IsleInteriorDecorUI (preview == commit truth!).

const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")

const CELL_M: float = 0.5
const WALL_BAND_M: float = 1.0
const WALL_INSET_M: float = 0.14
const WALL_MOUNT_Y: float = 1.65


static func is_in_wall_band(wx: float, wz: float, hx: float, hz: float) -> bool:
	return wz <= -hz + WALL_BAND_M or wx <= -hx + WALL_BAND_M or wx >= hx - WALL_BAND_M


static func resolve_footprint_wall(x2: int, z2: int, fp_rot: Vector2i, spec: Dictionary, rot_deg: int = 0) -> String:
	## Unified full-footprint wall resolver shared by placement validation, legacy migration, and 3D rendering!
	## Matches wall_mask exactly: ANY cell of (x2, z2, fp_rot) inside the 1.0m back/left/right wall band qualifies.
	var hx := float(spec.get("width_m", 9.6)) * 0.5
	var hz := float(spec.get("depth_m", 7.2)) * 0.5
	var min_cx_w := (float(x2) + 0.5) * CELL_M
	var max_cx_w := (float(x2 + maxi(1, fp_rot.x) - 1) + 0.5) * CELL_M
	var min_cz_w := (float(z2) + 0.5) * CELL_M
	var d_back := min_cz_w - (-hz)
	var d_left := min_cx_w - (-hx)
	var d_right := hx - max_cx_w
	var ok_back := d_back <= WALL_BAND_M + 0.001
	var ok_left := d_left <= WALL_BAND_M + 0.001
	var ok_right := d_right <= WALL_BAND_M + 0.001
	if not ok_back and not ok_left and not ok_right:
		return ""
	var norm_rot := posmod(rot_deg, 360)
	if norm_rot == 90 and ok_left:
		return "left"
	if norm_rot == 270 and ok_right:
		return "right"
	if norm_rot == 0 and ok_back:
		return "back"
	var best_d := INF
	var best_wall := ""
	if ok_back and d_back < best_d:
		best_d = d_back; best_wall = "back"
	if ok_left and d_left < best_d:
		best_d = d_left; best_wall = "left"
	if ok_right and d_right < best_d:
		best_d = d_right; best_wall = "right"
	return best_wall


static func wall_yaw_deg_for_side(wall_side: String) -> int:
	match wall_side.strip_edges().to_lower():
		"left": return 90
		"right": return 270
		_: return 0


static func compute_wall_world_pos(x2: int, z2: int, fp_rot: Vector2i, spec: Dictionary, rot_deg: int = 0) -> Vector3:
	## Single source of truth for indoor wall-decor world placement (guaranteed flush for ANY footprint accepted by wall_mask!).
	var pos := cell_to_world_center(x2, z2, fp_rot)
	pos.y = WALL_MOUNT_Y
	var hx := float(spec.get("width_m", 9.6)) * 0.5
	var hz := float(spec.get("depth_m", 7.2)) * 0.5
	var wall_side := resolve_footprint_wall(x2, z2, fp_rot, spec, rot_deg)
	if wall_side == "back":
		pos.z = -hz + WALL_INSET_M
	elif wall_side == "left":
		pos.x = -hx + WALL_INSET_M
	elif wall_side == "right":
		pos.x = hx - WALL_INSET_M
	return pos


static func is_wall_item_anchored(x2: int, z2: int, fp_rot: Vector2i, mask_info: Dictionary) -> bool:
	var mw: int = int(mask_info.get("w", 0))
	var mh: int = int(mask_info.get("h", 0))
	var ox: int = int(mask_info.get("ox", 0))
	var oz: int = int(mask_info.get("oz", 0))
	var wall_mask: PackedByteArray = mask_info.get("wall_mask", PackedByteArray()) as PackedByteArray
	if mw <= 0 or mh <= 0 or wall_mask.size() != mw * mh:
		return false
	for dz in range(fp_rot.y):
		for dx in range(fp_rot.x):
			if _mask_at(wall_mask, mw, mh, ox, oz, x2 + dx, z2 + dz) == 1:
				return true
	return false


static func reanchor_detached_wall_item(
	it: Dictionary,
	existing_items: Array,
	mask_info: Dictionary,
	spec: Dictionary,
	db: IsleContentDBScript
) -> Dictionary:
	## Re-anchors legacy or pre-expansion floating wall decor onto the expanded room's matching wall while preserving along-wall position.
	var iid := String(it.get("id", ""))
	if get_item_place_layer(iid, db) != "wall":
		return {"ok": true, "changed": false, "x2": int(it.get("x2", 0)), "z2": int(it.get("z2", 0))}
	var x2 := int(it.get("x2", 0))
	var z2 := int(it.get("z2", 0))
	var rot := posmod(int(it.get("rot", 0)), 360)
	var fp := get_item_footprint(iid, db, rot)
	var uid := String(it.get("uid", ""))
	if is_wall_item_anchored(x2, z2, fp, mask_info):
		var cur_chk := can_place(existing_items, mask_info, iid, x2, z2, rot, db, uid)
		if bool(cur_chk.get("ok", false)):
			return {"ok": true, "changed": false, "x2": x2, "z2": z2}

	var mw: int = int(mask_info.get("w", 0))
	var mh: int = int(mask_info.get("h", 0))
	var ox: int = int(mask_info.get("ox", 0))
	var oz: int = int(mask_info.get("oz", 0))
	var wall_mask: PackedByteArray = mask_info.get("wall_mask", PackedByteArray()) as PackedByteArray
	var min_wx := 99999; var max_wx := -99999
	var min_wz := 99999; var max_wz := -99999
	for iz in range(mh):
		for ix in range(mw):
			if int(wall_mask[iz * mw + ix]) == 1:
				min_wx = mini(min_wx, ox + ix)
				max_wx = maxi(max_wx, ox + ix)
				min_wz = mini(min_wz, oz + iz)
				max_wz = maxi(max_wz, oz + iz)
	if min_wx > max_wx or min_wz > max_wz:
		return {"ok": false}

	# Infer original wall from rotation (0 -> back, 90 -> left, 270 -> right), falling back to nearest wall
	var wall_side := "back"
	if rot == 90:
		wall_side = "left"
	elif rot == 270:
		wall_side = "right"
	elif rot != 0:
		var old_p := cell_to_world_center(x2, z2, fp)
		var hx := float(spec.get("width_m", 9.6)) * 0.5
		var hz := float(spec.get("depth_m", 7.2)) * 0.5
		var d_b := absf(old_p.z - (-hz))
		var d_l := absf(old_p.x - (-hx))
		var d_r := absf(hx - old_p.x)
		if d_l < d_b and d_l <= d_r:
			wall_side = "left"
		elif d_r < d_b and d_r < d_l:
			wall_side = "right"

	var base_x2 := clampi(x2, min_wx, max_wx - fp.x + 1)
	var base_z2 := clampi(z2, min_wz, max_wz - fp.y + 1)
	if wall_side == "back":
		base_z2 = min_wz
		for off in range(maxi(mw, mh) + 2):
			for sgn in ([0] if off == 0 else [off, -off]):
				var cx := base_x2 + int(sgn)
				if bool(can_place(existing_items, mask_info, iid, cx, base_z2, rot, db, uid).get("ok", false)):
					return {"ok": true, "changed": true, "x2": cx, "z2": base_z2}
	elif wall_side == "left":
		base_x2 = min_wx
		for off in range(maxi(mw, mh) + 2):
			for sgn in ([0] if off == 0 else [off, -off]):
				var cz := base_z2 + int(sgn)
				if bool(can_place(existing_items, mask_info, iid, base_x2, cz, rot, db, uid).get("ok", false)):
					return {"ok": true, "changed": true, "x2": base_x2, "z2": cz}
	else:
		base_x2 = max_wx - fp.x + 1
		for off in range(maxi(mw, mh) + 2):
			for sgn in ([0] if off == 0 else [off, -off]):
				var cz := base_z2 + int(sgn)
				if bool(can_place(existing_items, mask_info, iid, base_x2, cz, rot, db, uid).get("ok", false)):
					return {"ok": true, "changed": true, "x2": base_x2, "z2": cz}

	var sp := find_spiral_free_spot(existing_items, mask_info, iid, base_x2, base_z2, rot, db)
	if bool(sp.get("ok", false)):
		return {"ok": true, "changed": true, "x2": int(sp["x2"]), "z2": int(sp["z2"])}
	return {"ok": false}


const VALID_ROTS: Array[int] = [0, 45, 90, 135, 180, 225, 270, 315]
const CARDINAL_ROTS: Array[int] = [0, 90, 180, 270]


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
			if cat in ["fish", "bug"]:
				w2 = 2; d2 = 2
	var norm_rot := posmod(rot_deg, 360)
	if norm_rot == 90 or norm_rot == 270:
		return Vector2i(d2, w2)
	if norm_rot == 45 or norm_rot == 135 or norm_rot == 225 or norm_rot == 315:
		var diag := maxi(w2, d2)
		return Vector2i(diag, diag)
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
	return tags.has("table") or item_id in [
		"furn_wooden_table", "furn_dining_table", "furn_stone_table",
		"furn_diy_workbench", "furn_harvest_feast_table", "furn_spooky_table",
		"furn_mermaid_vanity",
	]


static func _fallback_block_id_for_table_host(item_id: String) -> String:
	match item_id:
		"furn_wooden_table": return "in_coffee_table_set"
		"furn_dining_table": return "in_dining_table_round"
		"furn_diy_workbench": return "ugc_diy_workbench"
		"furn_harvest_feast_table": return "ugc_long_feast_table"
		"furn_spooky_table": return "in_dining_table_round"
		"furn_mermaid_vanity": return "in_vanity_mirror_desk"
		"furn_kitchen_stove": return "in_stove_castiron"
	return ""


static func get_table_surface_y(item_id: String, db: IsleContentDBScript, catalog: Variant = null) -> float:
	## Resolves the real tabletop surface Y height for a table host from catalog surface_planes / aabb
	## (with clean deterministic per-item fallbacks when running headless without a catalog).
	var def: Dictionary = db.get_item(item_id) if (db != null and db.has_item(item_id)) else {}
	if def.has("surface_y"):
		return clampf(float(def.get("surface_y", 0.86)), 0.35, 1.65)
	var bid := String(def.get("block_id", "")).strip_edges()
	if bid.is_empty():
		bid = _fallback_block_id_for_table_host(item_id)
	if catalog != null and not bid.is_empty() and catalog.has_method("has_block") and bool(catalog.call("has_block", bid)):
		var blk: Dictionary = catalog.call("get_block", bid) as Dictionary
		var planes: Variant = blk.get("surface_planes", null)
		if planes is Array and not (planes as Array).is_empty():
			var best_y := -1.0
			for pv in (planes as Array):
				if pv is Dictionary:
					var pd := pv as Dictionary
					var py := float(pd.get("y", pd.get("top_y", -1.0)))
					if py > best_y:
						best_y = py
			if best_y > 0.15:
				return clampf(best_y, 0.35, 1.65)
		var params: Variant = blk.get("params", null)
		if params is Dictionary and (params as Dictionary).has("height_m"):
			var hm := float((params as Dictionary).get("height_m", 0.0))
			if hm > 0.25:
				return clampf(hm, 0.35, 1.65)
		var aabb_d: Variant = blk.get("aabb", null)
		if aabb_d is Dictionary:
			var top_y := float((aabb_d as Dictionary).get("top_y", 0.0))
			if top_y <= 0.01 and (aabb_d as Dictionary).get("max") is Array and ((aabb_d as Dictionary)["max"] as Array).size() >= 2:
				top_y = float(((aabb_d as Dictionary)["max"] as Array)[1])
			if top_y > 0.25:
				return clampf(top_y, 0.35, 1.65)
	match item_id:
		"furn_wooden_table": return 0.91
		"furn_dining_table", "furn_spooky_table": return 1.33
		"furn_diy_workbench": return 1.04
		"furn_harvest_feast_table": return 1.18
		"furn_mermaid_vanity": return 1.20
		"furn_stone_table": return 0.78
	return 0.86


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
	player_cell2: Vector2i = Vector2i(99999, 99999),
	catalog: Variant = null
) -> Dictionary:
	## Unified single-source-of-truth placement validator (used by BOTH 3D ghost preview AND atomic commit!).
	var norm_rot := posmod(rot_deg, 360)
	var layer := get_item_place_layer(item_id, db)
	var allowed_rots: Array[int] = CARDINAL_ROTS if layer == "wall" else VALID_ROTS
	if not (norm_rot in allowed_rots):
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
			if not ex_rect.encloses(cand_rect):
				return {"ok": false, "reason": "overlap", "label": "桌面放不下"}
			mounted_on_host_uid = euid
			surface_y = get_table_surface_y(eid, db, catalog)
			continue
		if layer == "floor" and elayer == "surface" and item_is_table_host(item_id, db):
			if not cand_rect.encloses(ex_rect):
				return {"ok": false, "reason": "overlap", "label": "桌面放不下"}
			continue
		return {"ok": false, "reason": "overlap", "label": "此处已有家具"}

	# 3. Actor capsule check (floor blocking items, including floor-placed surface items, shouldn't drop onto the player!)
	if (layer == "floor" or layer == "surface") and mounted_on_host_uid.is_empty():
		var pr := Rect2i(player_cell2.x, player_cell2.y, 1, 1)
		if cand_rect.intersects(pr):
			return {"ok": false, "reason": "overlaps_player", "label": "不能压在角色位置"}

	# 4. Flood-fill connectivity check: ensure front exit stays reachable from every room link!
	if (layer == "floor" or (layer == "surface" and mounted_on_host_uid.is_empty())) and not _check_door_connectivity(layout, mask_info, cand_rect, ignore_uid, db):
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

	# Collect table host rects so we can distinguish tabletop-mounted vs floor-placed "surface" items.
	var table_rects: Array[Rect2i] = []
	for ex_v in layout:
		var ex := ex_v as Dictionary
		if not ignore_uid.is_empty() and String(ex.get("uid", "")) == ignore_uid:
			continue
		var eid := String(ex.get("id", ""))
		if get_item_place_layer(eid, db) == "floor" and item_is_table_host(eid, db):
			var tfp := get_item_footprint(eid, db, int(ex.get("rot", 0)))
			table_rects.append(Rect2i(int(ex.get("x2", 0)), int(ex.get("z2", 0)), tfp.x, tfp.y))

	# Stamp existing floor items, unmounted floor-placed surface items, + candidate rect as blocked
	for ex_v in layout:
		var ex := ex_v as Dictionary
		if not ignore_uid.is_empty() and String(ex.get("uid", "")) == ignore_uid:
			continue
		var eid := String(ex.get("id", ""))
		var elayer := get_item_place_layer(eid, db)
		if elayer != "floor" and elayer != "surface":
			continue
		var efp := get_item_footprint(eid, db, int(ex.get("rot", 0)))
		var ex2 := int(ex.get("x2", 0))
		var ez2 := int(ex.get("z2", 0))
		if elayer == "surface":
			var s_rect := Rect2i(ex2, ez2, efp.x, efp.y)
			var is_mounted := false
			for tr in table_rects:
				if tr.encloses(s_rect):
					is_mounted = true
					break
			if is_mounted:
				continue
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
