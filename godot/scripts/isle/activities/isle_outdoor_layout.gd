extends RefCounted

const Room = preload("res://scripts/isle/world/isle_room_layout.gd")
const Pockets = preload("res://scripts/isle/player/isle_pockets.gd")
const Habitats = preload("res://scripts/isle/activities/isle_habitats.gd")

static func children(tm, pid: String) -> Array:
	var out := []
	if pid.is_empty():
		return out
	for id in tm.surface_children.get(pid, []):
		out.append(tm.placements[id])
	return out

static func locked(p: Dictionary) -> bool:
	return bool(p.get("meta", {}).get("locked", false))

static func source(pk, home, index: int) -> Dictionary:
	if index < 0:
		return {}
	if index < pk.slots.size():
		return pk.get_slot(index)
	var i: int = index - pk.slots.size()
	return home.storage_items[i] if home != null and i < home.storage_items.size() else {}

static func consume(pk, home, index: int) -> Dictionary:
	if index < pk.slots.size():
		return pk.remove_slot(index, 1)
	var i: int = index - pk.slots.size()
	var sd: Dictionary = home.storage_items[i]
	if int(sd.get("qty", 1)) <= 1:
		home.edit_storage().remove_at(i)
	else:
		home.edit_storage()[i].qty -= 1
	return {"ok": true}

static func clear_surface(md: Dictionary) -> void:
	for key in ["host_pid", "local_offset", "surface_slot"]:
		md.erase(key)

static func position(tm, host: Dictionary, md: Dictionary) -> Vector3:
	var o: Array = md.local_offset
	var hp_id := String(md.get("host_pid", ""))
	if tm != null and tm.is_voxel_surface_host(hp_id):
		var vc: Vector2i = tm.parse_voxel_surface_host(hp_id)
		if vc.x >= 0:
			var xz: Vector2 = tm.cell_center_xz(vc.x, vc.y)
			var by: float = tm.tier_y(tm.get_height(vc.x, vc.y))
			return Vector3(xz.x + float(o[0]), by + float(o[1]), xz.y + float(o[2]))
	var center: Vector3 = tm.cell_center_world(host.cx, host.cz) + Vector3(host.w - 1, 0, host.h - 1)
	return center + Vector3(o[0], o[1], o[2]).rotated(Vector3.UP, deg_to_rad(host.get("rot", 0)))

static func blocks(iid: String, def: Dictionary, meta: Dictionary) -> bool:
	if iid.begins_with("fence_gate_"):
		return meta.get("gate_mode", "auto") == "bolted"
	var tags: Array = def.get("tags", [])
	return def.get("place") != "rug" and not ("rug" in tags or "mat" in tags or "arch" in tags or iid in ["furn_south_wood_gazebo", "furn_wisteria_pergola"])

static func snap(tm, db, catalog, iid: String, cell: Vector2i, ignore := "", preferred_slot := -1) -> Dictionary:
	if db == null or db.get_item(iid).get("place") != "surface":
		return {}
	var host: Dictionary = tm.get_rooftop_placement_at(cell.x, cell.y) if tm.has_rooftop_surface(cell.x, cell.y) else tm.get_any_placement_at(cell.x, cell.y)
	if host.is_empty():
		# Fallback to 1m voxel block/pillar tabletop slots (`vox_surf_cx_cz`) when no furniture host occupies the cell.
		var vslots: Array[Dictionary] = tm.get_voxel_surface_slots(cell.x, cell.y)
		if vslots.is_empty():
			return {}
		var vhost_id: String = tm.voxel_surface_host_id(cell.x, cell.y)
		var vbusy := {}
		for vp in children(tm, vhost_id):
			if vp.id != ignore:
				vbusy[int(vp.meta.surface_slot)] = true
		for sl in vslots:
			var si := int(sl.get("slot", -1))
			if si < 0 or vbusy.has(si) or (preferred_slot >= 0 and preferred_slot != si):
				continue
			return {
				"host_pid": vhost_id,
				"surface_slot": si,
				"local_offset": (sl.get("local_offset", [0.0, 1.0, 0.0]) as Array).duplicate(),
			}
		return {}
	if host.get("kind") != "furniture" or host.id == ignore or host.get("meta", {}).has("host_pid"):
		return {}
	var def: Dictionary = db.get_item(host.item_id)
	var bid := String(def.get("block_id", ""))
	var block: Dictionary = catalog.get_block(bid) if catalog != null and catalog.has_block(bid) else {}
	if def.get("place", "floor") != "floor" or not (Room.item_is_table_host(host.item_id, db) or def.has("surface_y") or not block.get("surface_planes", []).is_empty() or host.item_id in ["furn_potting_bench", "furn_picnic_table"]):
		return {}
	var busy := {}
	for p in children(tm, host.id):
		if p.id != ignore:
			busy[int(p.meta.surface_slot)] = true
	var fp: Array = def.get("fp", [2, 2])
	var nx := 2 if int(fp[0]) > 2 else 1
	var nz := 2 if int(fp[1]) > 2 else 1
	var y := 1.0 if host.item_id == "furn_open_market_stall" else Room.get_table_surface_y(host.item_id, db, catalog) * 1.18
	var best := {}
	var dist := INF
	for i in range(nx * nz):
		if busy.has(i) or (preferred_slot >= 0 and preferred_slot != i):
			continue
		var x := (i % nx - (nx - 1) * 0.5) * (1.6 if host.item_id == "furn_open_market_stall" else 0.85)
		var z := (floori(float(i) / nx) - (nz - 1) * 0.5) * 0.69
		var md := {"host_pid": host.id, "surface_slot": i, "local_offset": [x, y, z]}
		var d := position(tm, host, md).distance_squared_to(tm.cell_center_world(cell.x, cell.y))
		if d < dist:
			best = md
			dist = d
	return best

static func stow(tm, pk, home, db, entry: Dictionary) -> Dictionary:
	var group := children(tm, entry.id)
	group.append(entry)
	var bag: Array = pk.slots.duplicate(true)
	var store: Array = home.storage_items.duplicate(true) if home != null else []
	for p in group:
		var md: Dictionary = p.get("meta", {}).duplicate(true)
		var variant := String(p.get("variant", ""))
		clear_surface(md)
		md.erase("sale")
		md.erase("stall")
		md.erase("for_sale")
		md.erase("sale_price")
		var reason := ""
		if locked(p):
			reason = "请先解锁物件"
		elif Habitats.is_enclosure_item(p.item_id, db) and Habitats.is_habitat_non_empty(md):
			reason = "请先清空生态缸"
		elif pk.can_add(p.item_id, 1, variant, md):
			if not pk.add_item(p.item_id, 1, -1, variant, md).ok:
				reason = "无法收回"
		elif home != null and home.get_storage_used_count() + home.calc_storage_slots_needed(p.item_id, 1, variant, md, db) <= home.get_storage_capacity():
			home._append_or_merge_storage(p.item_id, 1, -1, variant, md, db)
		else:
			reason = "口袋或仓库已满"
		if not reason.is_empty():
			pk.edit_slots().assign(bag)
			if home != null:
				home.edit_storage().assign(store)
			return {"ok": false, "reason": "stow_denied", "label": reason}
	for p in group:
		tm.remove_placement(p.id)
	var comm_sc := load("res://scripts/isle/facilities/isle_player_commerce.gd") as Script
	if comm_sc != null and tm != null:
		for p_v in group:
			if p_v is Dictionary:
				var pd := p_v as Dictionary
				var pmd: Dictionary = pd.get("meta", {}) as Dictionary if (pd.get("meta") is Dictionary) else {}
				comm_sc.call("clear_pins_at_outdoor_spot", tm, int(pd.get("cx", 0)), int(pd.get("cz", 0)), String(pmd.get("host_pid", "")), int(pmd.get("surface_slot", -1)))
				comm_sc.call("clear_pins_for_outdoor_host", tm, String(pd.get("id", "")))
	return {"ok": true}
