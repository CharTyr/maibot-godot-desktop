extends RefCounted
## Yard membership is derived, never serialized. Capture before replacing the
## building and finish inside the same commit_op, after the new house is legal.

const Map = preload("res://scripts/isle/world/isle_tile_map.gd")
const Trees = preload("res://scripts/isle/activities/isle_trees.gd")
const COLORS := {"hero": Color("#F08A5D"), "partner": Color("#5F8EA8")}


static func cell(p: Dictionary) -> Vector2i:
	return Vector2i(int(p.cx), int(p.cz))


static func rect(p: Dictionary) -> Rect2i:
	return Rect2i(cell(p), Vector2i(int(p.get("w", 1)), int(p.get("h", 1))))


static func contains(cells: Dictionary, area: Rect2i) -> bool:
	for x in range(area.position.x, area.end.x):
		for z in range(area.position.y, area.end.y):
			if not cells.has(Vector2i(x, z)):
				return false
	return true


static func derive(tm: Map) -> Dictionary:
	var yards := {}
	for who in COLORS:
		yards[who] = {"cells": {}, "bounds": Rect2i(), "house": {}, "door": Vector2i.ZERO}
	for p in tm.placements.values():
		var who := ""
		if p.get("kind") in ["player_house", "player_tent"]:
			who = "hero"
		elif p.id == "vhouse_starter_uchi" and not p.get("on_plaza", false) and rect(p).size == Vector2i(3, 3):
			who = "partner"
		else:
			continue
		var fp := rect(p)
		var door := Vector2i(fp.get_center().x, fp.end.y)
		var area := fp.grow_individual(2, 1, 2, 3 if who == "hero" else 2)
		var cells := {}
		var lv := tm.get_height(int(p.cx), int(p.cz))
		for x in range(area.position.x, area.end.x):
			for z in range(area.position.y, area.end.y):
				var c := Vector2i(x, z)
				if not Map.in_bounds(x, z) or fp.has_point(c) or tm.is_boundary_ridge(x, z) or tm.is_gatehouse_cell(x, z):
					continue
				if tm.is_building_terraform_locked_cell(x, z, true, p.id) or tm.is_plaza_landmark_cell(x, z):
					continue
				var g := tm.get_ground(x, z)
				if g not in [Map.Ground.GRASS, Map.Ground.BEACH, Map.Ground.ROCK_SHORE]:
					continue
				if tm.get_height(x, z) == lv or (lv == 1 and c == door and tm.get_height(x, z) == 0 and g != Map.Ground.GRASS):
					cells[c] = true
		yards[who] = {"cells": cells, "bounds": area, "house": p, "door": door}
	for c in yards.partner.cells.keys():
		if yards.hero.cells.has(c):
			var a: Vector2i = (c - yards.hero.door).abs()
			var b: Vector2i = (c - yards.partner.door).abs()
			yards["partner" if a.x + a.y <= b.x + b.y else "hero"].cells.erase(c)
	return yards


static func children(tm: Map, pid: String) -> Array:
	return Trees.Layout.children(tm, pid)


static func capture(tm: Map, who: String, enabled := true) -> Dictionary:
	if not enabled:
		return {}
	var yard: Dictionary = derive(tm)[who]
	if yard.cells.is_empty():
		return {}
	var groups := []
	for p in tm.placements.values():
		var md: Dictionary = p.get("meta", {})
		if md.has("host_pid") or not contains(yard.cells, rect(p)):
			continue
		var planted: bool = p.get("player_planted", md.get("player_planted", false))
		if p.kind in ["furniture", "fence", "crop", "shrub", "flower_pot"] or (p.kind == "flower" and (planted or p.id.begins_with("flw_") or p.id.begins_with("lily_p_"))) or (planted and Trees.is_tree_kind(p.kind)):
			groups.append([p] + children(tm, p.id))
	return {"origin": cell(yard.house), "who": who, "groups": groups.duplicate(true)}


static func inventory_item(p: Dictionary) -> Dictionary:
	var md: Dictionary = p.get("meta", {}).duplicate(true)
	for key in ["host_pid", "surface_slot", "local_offset"]:
		md.erase(key)
	var iid: String = p.get("item_id", "")
	if p.kind == "shrub":
		md.growth_stage = p.get("growth_stage", 4)
	if Trees.is_tree_kind(p.kind):
		iid = "potted_tree"
		md.tree_kind = p.kind
		for key in ["subtype", "fruit_id", "fruit_count", "fruit_regrow_day", "growth_stage"]:
			if p.has(key):
				md[key] = p[key]
	return {"id": iid, "qty": 1, "variant": p.get("variant", ""), "durability": 0, "meta": md}


static func finish(tm: Map, home, snapshot: Dictionary, villagers = null) -> Dictionary:
	if snapshot.is_empty() or tm.write_fence:
		return {}
	var who: String = snapshot.who
	var yard: Dictionary = derive(tm)[who]
	var house: Dictionary = tm.placements.get("vhouse_starter_uchi", {}) if who == "partner" else yard.house
	if house.is_empty() or cell(house) == snapshot.origin:
		return {}
	var delta: Vector2i = cell(house) - snapshot.origin
	var moved := 0
	var stored := 0
	for group in snapshot.groups:
		for p in group:
			tm.remove_placement(p.id)
	for group in snapshot.groups:
		var placed := true
		for original in group:
			var p: Dictionary = original.duplicate(true)
			p.cx = int(p.cx) + delta.x
			p.cz = int(p.cz) + delta.y
			if not contains(yard.cells, rect(p)):
				placed = false
			elif not p.get("meta", {}).has("host_pid"):
				placed = tm.can_place_footprint(p.cx, p.cz, p.w, p.h, p.kind in ["furniture", "fence"])
				for x in range(p.cx, p.cx + p.w):
					for z in range(p.cz, p.cz + p.h):
						if tm.is_bridge_or_abutment_cell(x, z) or tm.is_ramp_or_approach_cell(x, z):
							placed = false
			if not placed or not tm.add_placement(p):
				placed = false
				break
		if placed:
			moved += group.size()
			continue
		for p in group:
			tm.remove_placement(p.id)
			var it := inventory_item(p)
			it.meta.yard_origin = {"rot": p.get("rot", 0), "uid": p.id, "kind": p.kind}
			for key in ["host_pid", "surface_slot", "local_offset"]:
				if p.get("meta", {}).has(key):
					it.meta.yard_origin[key] = p.meta[key]
			stored += 1
			if who == "hero":
				it.merge({"from_room": "yard:hero", "reason": "yard_conflict"})
				home.renovation.temp_escrow_items.append(it)
			elif villagers != null and it.meta.get("yard_owner", p.get("owner", "")) == "starter_uchi" and villagers.add_item_to_villager_inventory("starter_uchi", it.id, false, it.variant, it.meta).ok:
				continue
			elif home.get_storage_used_count() < home.get_storage_capacity():
				home.edit_storage().append(it)
			else:
				home.migration_overflow.append(it)
	return {"moved": moved, "stored": stored, "message": "已随屋迁入 %d 件庭院陈设（%d 件因地形限制已收入暂存箱）" % [moved, stored]}
