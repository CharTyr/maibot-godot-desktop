extends RefCounted
## One geometry contract for preview, transaction revalidation and v8 migration.

const Map = preload("res://scripts/isle/world/isle_tile_map.gd")
const Layout = preload("res://scripts/isle/activities/isle_outdoor_layout.gd")
const G = Map.Ground
const DIRS := ["north", "east", "south", "west"]
const STEPS := [Vector2i.UP, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT]
const KINDS := ["bridge_furniture", "incline_furniture"]
const MAX_BRIDGES := 16
const MAX_INCLINES := 16
const BUSY := "有人正在通行，请稍后再试"


static func _fail(reason: String) -> Dictionary:
	return {"ok": false, "reason": reason, "label": reason}


static func _entry(pid: String, iid: String, style: String, c: Vector2i, dir: String, span: int, width := 2) -> Dictionary:
	var bridge: bool = span > 0
	var horizontal := dir in ["east", "west"]
	var length := maxi(1, span)
	var meta := {"dir": dir, "style": style, "locked": false}
	if bridge:
		meta.merge({"bridge_id": pid, "span": span})
	else:
		var cells := []
		for i in width:
			cells.append([c.x if horizontal else c.x + i, c.y + i if horizontal else c.y])
		meta.merge({"incline_id": pid, "cells": cells})
	return {"id": pid, "kind": KINDS[0 if bridge else 1], "item_id": iid, "def_id": iid,
		"cx": c.x, "cz": c.y, "w": length if horizontal else width, "h": width if horizontal else length,
		"rot": (0 if horizontal else 90) if bridge else DIRS.find(dir) * 90, "blocking": false, "meta": meta}


static func _protected(m: Map, c: Vector2i) -> bool:
	if not Rect2i(6, 6, Map.WIDTH - 12, Map.HEIGHT - 12).has_point(c) or m.is_gatehouse_cell(c.x, c.y):
		return true
	var air: Array = m.landmarks.get("airport_tile", [])
	if air.size() >= 2 and absi(c.x - int(air[0])) <= 3 and c.y >= int(air[1]) - 1:
		return true
	var beach: Array = m.landmarks.get("secret_beach_tile", [])
	if beach.size() >= 2 and absi(c.x - int(beach[0])) <= 1 and c.y <= int(beach[1]) + 1:
		return true
	for x in range(c.x - 1, c.x + 2):
		for z in range(c.y - 1, c.y + 2):
			if m.get_ground(x, z) == G.AIRPORT_DOCK:
				return true
	return false


static func _validate(m: Map, e: Dictionary, ignore: String) -> String:
	var a := Vector2i(e.cx, e.cz)
	var d: Vector2i = STEPS[DIRS.find(e.meta.dir)]
	var side := Vector2i(absi(d.y), absi(d.x))
	var span := int(e.meta.get("span", 0))
	var lv := m.get_height(a.x - d.x, a.y - d.y)
	var sea := false
	var sea_banks := true
	for i in range(-1, maxi(1, span) + 1):
		for j in 2:
			var c := a + i * d + j * side
			if not m.in_bounds(c.x, c.y) or m.is_gatehouse_cell(c.x, c.y) or m.is_boundary_ridge(c.x, c.y):
				return "超出可施工区域"
			var g := m.get_ground(c.x, c.y)
			var occ := m.get_any_placement_at(c.x, c.y)
			var own: bool = not ignore.is_empty() and occ.get("id") == ignore
			if m.has_any_voxel_block_in_cell(c.x, c.y):
				return "此处已有砌筑方块，请先拆除"
			if not own and (m.is_bridge_cell(c.x, c.y) or not m.get_ramp_at(c.x, c.y).is_empty() or m.is_runtime_blocked_cell(c.x, c.y)):
				return "与已有桥坡或障碍重叠"
			if g == G.AIRPORT_DOCK or m.is_building_doorway_or_apron_cell(c.x, c.y):
				return "不能占用门前或码头"
			if i >= 0 and i < span:
				if g not in [G.RIVER, G.POND, G.SEA] or (not own and not occ.is_empty()):
					return "需要两格宽无遮挡水面"
				if _protected(m, c):
					return "不能封堵航道或外海"
				sea = sea or g == G.SEA
			else:
				var expected := lv + (1 if span == 0 and i == 1 else 0)
				if not m.get_walkable_land(c.x, c.y) or m.is_water_cell(c.x, c.y) or m.get_height(c.x, c.y) != expected:
					return "需两岸同高平整陆地" if span else "需要两格宽的一层崖边"
				if expected == 0 and g not in [G.BEACH, G.ROCK_SHORE]:
					return "低岸须为沙滩或岩岸"
				if span == 0 and i == 0 and not own and not occ.is_empty():
					return "坡面已被占用"
				sea_banks = sea_banks and (lv == 0 or (lv == 1 and g == G.GRASS))
	if sea and not sea_banks:
		return "海峡两岸须同为低滩或一层草地"
	return ""


static func in_transit(e: Dictionary, residents: Array) -> bool:
	var area := Rect2i(e.cx, e.cz, e.w, e.h)
	if e.kind == KINDS[1]:
		var d: Vector2i = STEPS[DIRS.find(e.meta.dir)]
		area = area.merge(Rect2i(area.position + d, area.size)).merge(Rect2i(area.position - d, area.size))
	for cell in residents:
		if area.has_point(cell):
			return true
	return false


static func preview(m: Map, db, iid: String, cell: Vector2i, rot: int, pid := "", auto := false, residents := []) -> Dictionary:
	var item: Dictionary = db.get_item(iid)
	if m.is_harbor_bay() or not item.has("infra_kind") or not m.in_bounds(cell.x, cell.y):
		return _fail("此处不能建设桥坡")
	if not pid.is_empty() and m.placements.has(pid) and m.placements[pid].get("meta", {}).get("locked", false):
		return _fail("已锁定")
	if not pid.is_empty() and m.placements.has(pid) and in_transit(m.placements[pid], residents):
		return _fail(BUSY)
	var bridge: bool = item.infra_kind == "bridge"
	if pid.is_empty():
		if bridge and m.bridges.size() >= MAX_BRIDGES:
			return _fail("桥梁已达 16 座")
		if not bridge and m.ramps.size() >= MAX_INCLINES:
			var groups := {}
			for ramp in m.ramps.values():
				var owner := m.get_ground_placement_at(ramp.cx, ramp.cz)
				groups[owner.get("id", Vector2i(ramp.cx, ramp.cz))] = true
			if groups.size() >= MAX_INCLINES:
				return _fail("坡道已达 16 条")
	var reason := "水面跨度需在 2–5 格内" if bridge else "需要两格宽的一层崖边"
	var idx := posmod(rot / 90, 4)
	if bridge:
		idx = 1 if idx % 2 == 0 else 2
	for turn in (4 if auto and not bridge else 1):
		var axis := (idx + turn) % 4
		var d: Vector2i = STEPS[axis]
		var side := Vector2i(absi(d.y), absi(d.x))
		for j in 2:
			var a := cell - side * j
			var span := 0
			if bridge:
				if not m.is_water_cell(a.x, a.y) and m.is_water_cell(a.x + d.x, a.y + d.y):
					a += d
				for n in 5:
					if not m.is_water_cell(a.x - d.x, a.y - d.y):
						break
					a -= d
				while span < 6 and m.is_water_cell(a.x + d.x * span, a.y + d.y * span):
					span += 1
				if span < 2 or span > 5:
					continue
			elif auto and m.get_height(a.x - d.x, a.y - d.y) == m.get_height(a.x, a.y) - 1:
				a -= d
			var e := _entry(pid, iid, item.style, a, DIRS[axis], span)
			var err := _validate(m, e, pid)
			if err.is_empty():
				return {"ok": true, "entry": e, "label": "%d 格桥" % span if bridge else "坡道"}
			if j == 0 and turn == 0:
				reason = err
	return _fail(reason)


static func _write(m: Map, e: Dictionary) -> bool:
	if not m.add_placement(e):
		return false
	if e.kind == KINDS[0]:
		if not m.add_bridge(e.id, e.cx, e.cz, e.meta.dir, e.meta.span, e.meta.style):
			m.remove_placement(e.id)
			return false
	else:
		for c in e.meta.cells:
			m.set_ramp(c[0], c[1], e.meta.dir, e.meta.style)
	return true


static func _erase(m: Map, e: Dictionary) -> void:
	m.remove_placement(e.id)
	if e.kind == KINDS[0]:
		m.remove_bridge(e.id)
	else:
		for c in e.meta.cells:
			m.erase_ramp(c[0], c[1])


static func apply(m: Map, db, pockets, home, residents: Array, pid: String, cell: Vector2i, rot: int, slot := -1, stow := false) -> Dictionary:
	if m.write_fence or m.is_harbor_bay():
		return _fail("map_write_fenced")
	var old: Dictionary = m.placements.get(pid, {})
	var placing := pid.is_empty()
	var source: Dictionary
	if placing:
		source = Layout.source(pockets, home, slot)
		if source.is_empty() or pockets.is_slot_protected(slot, true) or Layout.Pockets.is_slot_dict_locked(source) or source.get("locked", false) or stow:
			return _fail("物品不可用")
		pid = "infra_%d" % Time.get_ticks_usec()
		while m.placements.has(pid) or m.bridges.has(pid):
			pid += "_"
	else:
		if old.get("kind") not in KINDS or old.meta.get("locked", false):
			return _fail("不可编辑")
		if in_transit(old, residents):
			return _fail(BUSY)
		source = {"id": old.item_id, "meta": old.meta.get("item_meta", {})}
	var iid := String(source.get("id", ""))
	var meta: Dictionary = source.get("meta", {})
	var e := {}
	if not stow:
		var chk := preview(m, db, iid, cell, rot, "" if placing else pid)
		if not chk.ok:
			return chk
		e = chk.entry
		e.id = pid
		e.meta["bridge_id" if e.kind == KINDS[0] else "incline_id"] = pid
		e.meta.item_meta = meta.duplicate(true)
	if not placing:
		_erase(m, old)
	if stow:
		home.deliver_workbench_item(pockets, db, iid, 1, meta)
	elif not _write(m, e):
		if not placing:
			_write(m, old)
		return _fail("位置已被占用")
	elif placing and not Layout.consume(pockets, home, slot).ok:
		_erase(m, e)
		return _fail("物品不可用")
	var dirty := {}
	for rec in [old, e]:
		if rec.is_empty():
			continue
		for x in range(rec.cx - 1, rec.cx + rec.w + 1):
			for z in range(rec.cz - 1, rec.cz + rec.h + 1):
				if m.in_bounds(x, z):
					dirty[Map.cell_to_acre(x, z)] = true
	return {"ok": true, "entry": e, "pid": pid, "item_id": iid, "dirty_acres": dirty.keys(), "touched_acres": dirty.keys(), "cell": Vector2i(old.cx, old.cz) if stow else cell}


static func backfill(m: Map, db) -> Dictionary:
	if m.write_fence:
		return _fail("map_write_fenced")
	var styles := {}
	for iid in db.items:
		var item: Dictionary = db.items[iid]
		if item.has("infra_kind"):
			styles[item.style] = iid
	for pid in m.bridges.keys():
		if m.placements.has(pid):
			continue
		var b: Dictionary = m.bridges[pid]
		var a := Vector2i(b.cx, b.cz)
		var d := Vector2i.RIGHT if b.dir == "east" else Vector2i.DOWN
		var n := int(b.span)
		if pid == "bridge_starter_01" and n >= 4 and not m.is_water_cell(a.x, a.y):
			a += d
			n -= 2
			m.add_bridge(pid, a.x, a.y, b.dir, n, b.style)
		if not m.add_placement(_entry(pid, styles.get(b.style, "furn_bridge_log"), b.style, a, b.dir, n)):
			return _fail("bridge_backfill_failed")
	var pending := m.ramps.keys()
	pending.sort_custom(func(l, r):
		var a: Dictionary = m.ramps[l]
		var b: Dictionary = m.ramps[r]
		return int(a.cz) * Map.WIDTH + int(a.cx) < int(b.cz) * Map.WIDTH + int(b.cx))
	for key in pending:
		var r: Dictionary = m.ramps[key]
		var a := Vector2i(r.cx, r.cz)
		if m.get_ground_placement_at(a.x, a.y).get("kind") == KINDS[1]:
			continue
		var side := Vector2i.RIGHT if r.dir in ["north", "south"] else Vector2i.DOWN
		var b := a + side
		var next := m.get_ramp_at(b.x, b.y)
		var paired: bool = next.get("dir") == r.dir and next.get("style") == r.style and m.get_any_placement_at(b.x, b.y).is_empty()
		var style := "natural_ramp" if r.style == "natural_dirt_ramp" else String(r.style)
		var e := _entry("incline_%d_%d" % [a.x, a.y], styles.get(style, "furn_incline_natural"), style, a, r.dir, 0, 2 if paired else 1)
		if not _write(m, e):
			return _fail("incline_backfill_failed")
	return {"ok": true}
