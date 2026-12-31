extends RefCounted
## Keep only changed placements and changed inventory slices. A stale slice
## invalidates replay instead of overwriting a later autonomous transaction.

const Infra = preload("res://scripts/isle/facilities/isle_infrastructure.gd")

static func _pins_by_id(comm: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	var arr_v: Variant = comm.get("sold_out_pins", null)
	if arr_v is Array:
		for pv in (arr_v as Array):
			if pv is Dictionary:
				var pid_s := String((pv as Dictionary).get("pin_id", "")).strip_edges()
				if not pid_s.is_empty():
					out[pid_s] = (pv as Dictionary).duplicate(true)
	return out

static func _children_by_host(placements: Dictionary) -> Dictionary:
	## host pid -> {child pid: item_id} for every tabletop child in a placements snapshot.
	var out: Dictionary = {}
	for cpid in placements:
		var c: Variant = placements[cpid]
		if not (c is Dictionary) or not ((c as Dictionary).get("meta") is Dictionary):
			continue
		var hp := String(((c as Dictionary)["meta"] as Dictionary).get("host_pid", ""))
		if hp.is_empty():
			continue
		if not out.has(hp):
			out[hp] = {}
		(out[hp] as Dictionary)[String(cpid)] = String((c as Dictionary).get("item_id", (c as Dictionary).get("def_id", "")))
	return out


static func capture(tm, pk, home) -> Dictionary:
	var comm_snap: Dictionary = {}
	if tm != null and tm.get("landmarks") is Dictionary and (tm.landmarks as Dictionary).get("commerce_v1") is Dictionary:
		comm_snap = ((tm.landmarks as Dictionary)["commerce_v1"] as Dictionary).duplicate(true)
	return {"map": tm.placements.duplicate(true), "bag": pk.slots.duplicate(true),
		"store": home.storage_items.duplicate(true) if home != null else [],
		"overflow": home.migration_overflow.duplicate(true) if home != null else [],
		"pins": _pins_by_id(comm_snap)}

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
	var pins_a: Dictionary = before.get("pins", {}) as Dictionary if (before.get("pins") is Dictionary) else {}
	var pins_b: Dictionary = after.get("pins", {}) as Dictionary if (after.get("pins") is Dictionary) else {}
	var pin_diffs: Dictionary = {}
	for k_pa in pins_a.keys():
		if pins_a[k_pa] != pins_b.get(k_pa, {}):
			pin_diffs[k_pa] = [(pins_a[k_pa] as Dictionary).duplicate(true), (pins_b.get(k_pa, {}) as Dictionary).duplicate(true)]
	for k_pb in pins_b.keys():
		if not pins_a.has(k_pb):
			pin_diffs[k_pb] = [{}, (pins_b[k_pb] as Dictionary).duplicate(true)]
	if not pin_diffs.is_empty():
		rec["pin_diffs"] = pin_diffs
	# Tabletop child sets of every touched placement, so replay refuses to move/stow a host whose
	# surface changed meanwhile (resident restock, tourist purchase) instead of orphaning goods.
	var kids_a := _children_by_host(before.map)
	var kids_b := _children_by_host(after.map)
	var hosts: Dictionary = {}
	for pid in rec.map:
		hosts[pid] = [(kids_a.get(pid, {}) as Dictionary).duplicate(), (kids_b.get(pid, {}) as Dictionary).duplicate()]
	rec["hosts"] = hosts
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
	if rec.has("pin_diffs") and tm.get("landmarks") is Dictionary:
		var live_comm: Dictionary = (tm.landmarks as Dictionary).get("commerce_v1", {}) as Dictionary if ((tm.landmarks as Dictionary).get("commerce_v1") is Dictionary) else {}
		var live_pins := _pins_by_id(live_comm)
		var pdiffs_chk: Dictionary = rec["pin_diffs"] as Dictionary
		for pin_k in pdiffs_chk.keys():
			var ppair: Array = pdiffs_chk[pin_k] as Array
			var expect_p: Dictionary = ppair[src] as Dictionary
			if live_pins.get(pin_k, {}) != expect_p:
				return denied
	if rec.has("hosts") and rec["hosts"] is Dictionary:
		var live_kids := _children_by_host(tm.placements)
		var hosts_chk: Dictionary = rec["hosts"] as Dictionary
		for hpid in hosts_chk:
			var expect_kids: Dictionary = (hosts_chk[hpid] as Array)[src] as Dictionary
			if (live_kids.get(hpid, {}) as Dictionary) != expect_kids:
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
	if rec.has("pin_diffs") and tm.get("landmarks") is Dictionary:
		var lms := tm.landmarks as Dictionary
		var cur_comm: Dictionary = (lms.get("commerce_v1", {}) as Dictionary).duplicate(true) if (lms.get("commerce_v1") is Dictionary) else {}
		var cur_list: Array = (cur_comm.get("sold_out_pins", []) as Array).duplicate(true) if (cur_comm.get("sold_out_pins") is Array) else []
		var pdiffs_ap: Dictionary = rec["pin_diffs"] as Dictionary
		for pin_k2 in pdiffs_ap.keys():
			var ppair2: Array = pdiffs_ap[pin_k2] as Array
			var target_p: Dictionary = (ppair2[dst] as Dictionary).duplicate(true)
			for i_p in range(cur_list.size() - 1, -1, -1):
				if cur_list[i_p] is Dictionary and String((cur_list[i_p] as Dictionary).get("pin_id", "")) == String(pin_k2):
					cur_list.remove_at(i_p)
			if not target_p.is_empty():
				cur_list.append(target_p)
		if cur_list.is_empty():
			cur_comm.erase("sold_out_pins")
		else:
			cur_comm["sold_out_pins"] = cur_list
		var lp_d: Variant = cur_comm.get("last_prices", null)
		if not (lp_d is Dictionary) or (lp_d as Dictionary).is_empty():
			cur_comm.erase("last_prices")
		if cur_comm.is_empty():
			lms.erase("commerce_v1")
		else:
			lms["commerce_v1"] = cur_comm
	var result := {"ok": true, "touched_acres": acres}
	if infrastructure:
		result.dirty_acres = acres
	return result
