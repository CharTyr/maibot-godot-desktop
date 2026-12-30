extends RefCounted
## Keep only changed placements and changed inventory slices. A stale slice
## invalidates replay instead of overwriting a later autonomous transaction.

const Infra = preload("res://scripts/isle/facilities/isle_infrastructure.gd")

static func capture(tm, pk, home) -> Dictionary:
	return {"map": tm.placements.duplicate(), "bag": pk.slots.duplicate(true),
		"store": home.storage_items.duplicate(true) if home != null else [],
		"overflow": home.migration_overflow.duplicate(true) if home != null else []}

static func delta(before: Dictionary, after: Dictionary) -> Dictionary:
	var rec := {"map": {}, "slices": {}}
	for pid in before.map:
		if before.map[pid] != after.map.get(pid):
			rec.map[pid] = [before.map[pid].duplicate(true), after.map.get(pid, {}).duplicate(true)]
	for pid in after.map:
		if not before.map.has(pid):
			rec.map[pid] = [{}, after.map[pid].duplicate(true)]
	for key in ["bag", "store", "overflow"]:
		var a: Array = before[key]
		var b: Array = after[key]
		if a == b:
			continue
		var start := 0
		var end := 0
		var n := mini(a.size(), b.size())
		while start < n and a[start] == b[start]:
			start += 1
		while end < n - start and a[-end - 1] == b[-end - 1]:
			end += 1
		rec.slices[key] = [a.slice(start, a.size() - end), b.slice(start, b.size() - end), start, a.size(), b.size()]
	return rec

static func _inventory(key: String, pk, home, edit := false) -> Array:
	if key == "bag":
		return pk.edit_slots() if edit else pk.slots
	if key == "store":
		return home.edit_storage() if edit else home.storage_items
	return home.migration_overflow

static func _remove(tm, pid: String) -> void:
	var p: Dictionary = tm.placements.get(pid, {})
	if p.get("kind") in Infra.KINDS:
		Infra._erase(tm, p)
	else:
		tm.remove_placement(pid)

static func _add(tm, p: Dictionary) -> bool:
	return Infra._write(tm, p) if p.get("kind") in Infra.KINDS else tm.add_placement(p)

static func replay(rec: Dictionary, redo: bool, tm, pk, home, occupied: Array, autonomy) -> Dictionary:
	var src := 0 if redo else 1
	var dst := 1 - src
	var denied := {"ok": false, "reason": "history_conflict", "label": "物件、库存或占用已变化"}
	if tm.write_fence or tm.is_harbor_bay():
		return denied
	for key in rec.slices:
		var arr := _inventory(key, pk, home)
		var s: Array = rec.slices[key]
		if arr.size() != s[3 + src] or arr.slice(s[2], s[2] + s[src].size()) != s[src]:
			return denied
	var acres := []
	var infrastructure := false
	for pid in rec.map:
		var pair: Array = rec.map[pid]
		if tm.placements.get(pid, {}) != pair[src] or (autonomy != null and autonomy.is_furniture_occupied(pid)):
			return denied
		for p in pair:
			if p.is_empty():
				continue
			if p.get("kind") in Infra.KINDS:
				infrastructure = true
				if Infra.in_transit(p, occupied):
					return {"ok": false, "reason": "in_transit", "label": Infra.BUSY}
			for dx in range(p.get("w", 1)):
				for dz in range(p.get("h", 1)):
					var c := Vector2i(p.cx + dx, p.cz + dz)
					if p.get("blocking", false) and c in occupied:
						return denied
					var ac := IsleTileMap.cell_to_acre(c.x, c.y)
					if not acres.has(ac):
						acres.append(ac)
	var added := []
	for pid in rec.map:
		_remove(tm, pid)
	for child in [false, true]:
		for pid in rec.map:
			var p: Dictionary = rec.map[pid][dst]
			if p.is_empty() or p.get("meta", {}).has("host_pid") != child:
				continue
			if not _add(tm, p):
				for id in added:
					_remove(tm, id)
				for linked in [false, true]:
					for id in rec.map:
						var prev: Dictionary = rec.map[id][src]
						if not prev.is_empty() and prev.get("meta", {}).has("host_pid") == linked:
							_add(tm, prev)
				return denied
			added.append(pid)
	for key in rec.slices:
		var arr := _inventory(key, pk, home, true)
		var s: Array = rec.slices[key]
		arr.assign(arr.slice(0, s[2]) + s[dst].duplicate(true) + arr.slice(s[2] + s[src].size()))
	var result := {"ok": true, "touched_acres": acres}
	if infrastructure:
		result.dirty_acres = acres
	return result
