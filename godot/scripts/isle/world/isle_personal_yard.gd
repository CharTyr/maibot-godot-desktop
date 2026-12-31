extends RefCounted
## Yard membership is derived, never serialized. Capture before replacing the
## building and finish inside the same commit_op, after the new house is legal.

const Map = preload("res://scripts/isle/world/isle_tile_map.gd")
const Trees = preload("res://scripts/isle/activities/isle_trees.gd")
const COLORS := {"hero": Color("#F08A5D"), "partner": Color("#5F8EA8")}
const EXTRA_HOME_COLORS: Array[Color] = [
	Color("#7DA87B"),
	Color("#B982A8"),
	Color("#D4A359"),
	Color("#6EA5A0"),
	Color("#C97B7B"),
	Color("#8991C6"),
]


static func color_for(who: String) -> Color:
	var key := _resolve_yard_key(who)
	if COLORS.has(key):
		return COLORS[key] as Color
	var h := 0
	for i in range(key.length()):
		h = (h * 31 + key.unicode_at(i)) & 0x7FFFFFFF
	return EXTRA_HOME_COLORS[h % EXTRA_HOME_COLORS.size()]


static func _resolve_yard_key(who: String) -> String:
	var key := who.strip_edges()
	if key == "home_clover":
		return "hero"
	if key == "home_partner_cabin":
		return "partner"
	return key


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


static func _owner_priority_beats(a: String, b: String) -> bool:
	var ra := 0 if a == "hero" else (1 if a == "partner" else 2)
	var rb := 0 if b == "hero" else (1 if b == "partner" else 2)
	if ra != rb:
		return ra < rb
	return a < b


static func derive(tm: Map, homes_store: Variant = null) -> Dictionary:
	var yards := {}
	for who in COLORS:
		yards[who] = {"cells": {}, "bounds": Rect2i(), "house": {}, "door": Vector2i.ZERO}
	if tm == null:
		return yards
	for p in tm.placements.values():
		if not (p is Dictionary):
			continue
		var who := ""
		var pkind := String(p.get("kind", ""))
		if pkind in ["player_house", "player_tent"]:
			var hid := String(p.get("home_id", "")).strip_edges()
			if hid.is_empty() and homes_store != null and homes_store.has_method("find_home_id_by_placement"):
				hid = String(homes_store.call("find_home_id_by_placement", String(p.get("id", "")))).strip_edges()
			who = "hero" if (hid.is_empty() or hid == "home_clover") else hid
		elif String(p.get("id", "")) == "vhouse_starter_uchi" and not bool(p.get("on_plaza", false)) and rect(p).size == Vector2i(3, 3):
			who = "partner"
		else:
			continue
		var fp := rect(p)
		var door := Vector2i(fp.get_center().x, fp.end.y)
		var area := fp.grow_individual(2, 1, 2, 2 if who == "partner" else 3)
		var cells := {}
		var lv := tm.get_height(int(p.cx), int(p.cz))
		for x in range(area.position.x, area.end.x):
			for z in range(area.position.y, area.end.y):
				var c := Vector2i(x, z)
				if not Map.in_bounds(x, z) or fp.has_point(c) or tm.is_boundary_ridge(x, z) or tm.is_gatehouse_cell(x, z):
					continue
				if tm.is_building_terraform_locked_cell(x, z, true, String(p.get("id", ""))) or tm.is_plaza_landmark_cell(x, z):
					continue
				var g := tm.get_ground(x, z)
				if g not in [Map.Ground.GRASS, Map.Ground.BEACH, Map.Ground.ROCK_SHORE]:
					continue
				if tm.get_height(x, z) == lv or (lv == 1 and c == door and tm.get_height(x, z) == 0 and g != Map.Ground.GRASS):
					cells[c] = true
		yards[who] = {"cells": cells, "bounds": area, "house": p, "door": door}

	# Multi-home overlap partition: nearest Manhattan distance to each house door wins;
	# ties resolve deterministically by hero > partner > lexicographical home_id.
	var winners: Dictionary = {} # Vector2i -> {"who": String, "dist": int}
	for who_k in yards.keys():
		var who := String(who_k)
		var y: Dictionary = yards[who] as Dictionary
		var y_cells: Dictionary = y.cells
		if y_cells.is_empty():
			continue
		var y_door: Vector2i = y.door
		for c_v in y_cells.keys():
			var c: Vector2i = c_v as Vector2i
			var d_vec: Vector2i = (c - y_door).abs()
			var dist := d_vec.x + d_vec.y
			if not winners.has(c):
				winners[c] = {"who": who, "dist": dist}
			else:
				var cur_w: Dictionary = winners[c] as Dictionary
				var cur_dist := int(cur_w["dist"])
				var cur_who := String(cur_w["who"])
				if dist < cur_dist or (dist == cur_dist and _owner_priority_beats(who, cur_who)):
					winners[c] = {"who": who, "dist": dist}
	for who_k in yards.keys():
		var who := String(who_k)
		var y: Dictionary = yards[who] as Dictionary
		var y_cells: Dictionary = y.cells
		if y_cells.is_empty():
			continue
		for c_v in y_cells.keys():
			var c: Vector2i = c_v as Vector2i
			if winners.has(c) and String((winners[c] as Dictionary)["who"]) != who:
				y_cells.erase(c)
	return yards


static func children(tm: Map, pid: String) -> Array:
	return Trees.Layout.children(tm, pid)


static func capture(tm: Map, who: String, enabled := true, homes_store: Variant = null) -> Dictionary:
	if not enabled:
		return {}
	var key := _resolve_yard_key(who)
	var yards := derive(tm, homes_store)
	if not yards.has(key):
		return {}
	var yard: Dictionary = yards[key] as Dictionary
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
	return {"origin": cell(yard.house), "who": key, "groups": groups.duplicate(true)}


static func inventory_item(p: Dictionary) -> Dictionary:
	var md: Dictionary = p.get("meta", {}).duplicate(true)
	for key in ["host_pid", "surface_slot", "local_offset", "sale", "stall", "for_sale", "sale_price"]:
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


static func finish(tm: Map, home, snapshot: Dictionary, villagers = null, homes_store: Variant = null) -> Dictionary:
	if snapshot.is_empty() or tm.write_fence:
		return {}
	var who := _resolve_yard_key(String(snapshot.get("who", "")))
	var yards := derive(tm, homes_store)
	if not yards.has(who):
		return {}
	var yard: Dictionary = yards[who] as Dictionary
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
			var comm_yd_mv := load("res://scripts/isle/facilities/isle_player_commerce.gd") as Script
			if comm_yd_mv != null and not group.is_empty() and group[0] is Dictionary:
				var hp0 := group[0] as Dictionary
				comm_yd_mv.call("relocate_pins_for_outdoor_host", tm, String(hp0.get("id", "")), int(hp0.get("cx", 0)) + delta.x, int(hp0.get("cz", 0)) + delta.y, 0, false)
			moved += group.size()
			continue
		var comm_yd_st := load("res://scripts/isle/facilities/isle_player_commerce.gd") as Script
		for p in group:
			tm.remove_placement(p.id)
			if comm_yd_st != null and p is Dictionary:
				var pd_y := p as Dictionary
				var pm_y: Dictionary = pd_y.get("meta", {}) as Dictionary if (pd_y.get("meta") is Dictionary) else {}
				comm_yd_st.call("clear_pins_at_outdoor_spot", tm, int(pd_y.get("cx", 0)), int(pd_y.get("cz", 0)), String(pm_y.get("host_pid", "")), int(pm_y.get("surface_slot", -1)))
				comm_yd_st.call("clear_pins_for_outdoor_host", tm, String(pd_y.get("id", "")))
			var it := inventory_item(p)
			it.meta.yard_origin = {"rot": p.get("rot", 0), "uid": p.id, "kind": p.kind}
			for key in ["host_pid", "surface_slot", "local_offset"]:
				if p.get("meta", {}).has(key):
					it.meta.yard_origin[key] = p.meta[key]
			stored += 1
			if who != "partner" and home != null and home.get("renovation") != null:
				it.merge({"from_room": "yard:%s" % who, "reason": "yard_conflict"})
				home.renovation.temp_escrow_items.append(it)
			elif villagers != null and it.meta.get("yard_owner", p.get("owner", "")) == "starter_uchi" and villagers.add_item_to_villager_inventory("starter_uchi", it.id, false, it.variant, it.meta).ok:
				continue
			elif home != null and home.get_storage_used_count() < home.get_storage_capacity():
				home.edit_storage().append(it)
			elif home != null:
				home.migration_overflow.append(it)
	return {"moved": moved, "stored": stored, "message": "已随屋迁入 %d 件庭院陈设（%d 件因地形限制已收入暂存箱）" % [moved, stored]}
