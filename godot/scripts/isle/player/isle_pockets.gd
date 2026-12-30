extends RefCounted
class_name IslePockets
## ACNH 20 -> 30 -> 40 stackable player pockets with atomic capacity simulation,
## durability tracking, Bell bag splitting/opening, sorting, and equipped slot binding.

const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleWalletScript = preload("res://scripts/isle/player/isle_wallet.gd")
const IsleFoodEcologyScript = preload("res://scripts/isle/activities/isle_food_ecology.gd")

const VALID_CAPACITIES := [20, 30, 40]

var db: IsleContentDBScript
var capacity: int = 20
# Non-persistent. Replacing the array, reloading or rolling back also invalidates views.
var stock_revision := 0
var slots: Array = []:
	set(value):
		slots = value
		stock_revision += 1
var equipped_slot: int = -1:
	set(value):
		if value != equipped_slot:
			equipped_slot = value
			stock_revision += 1
var _import_errors: Array[String] = []


# Array and nested Dictionary writes bypass the setter. Use this at the point
# of mutation, without retaining the returned array across operations.
func edit_slots() -> Array:
	stock_revision += 1
	return slots


func reset_fresh(_seed: int = 0) -> void:
	setup(db, 20)


func setup(p_db: IsleContentDBScript, p_capacity: int = 20) -> void:
	db = p_db
	capacity = p_capacity if VALID_CAPACITIES.has(p_capacity) else 20
	edit_slots().clear()
	for _i in range(capacity):
		slots.append({})
	equipped_slot = -1
	_import_errors.clear()


func _stack_limit(item_id: String) -> int:
	if db != null:
		return db.get_stack_limit(item_id)
	return 1


func _default_durability(item_id: String) -> int:
	if db != null:
		return db.get_durability_max(item_id)
	return 0


static func is_harbor_gift_meta(meta: Variant) -> bool:
	if not (meta is Dictionary):
		return false
	var md := meta as Dictionary
	if bool(md.get("harbor_gift", false)):
		return true
	if md.has("sell_price_override"):
		var spo: Variant = md["sell_price_override"]
		if (spo is int or spo is float) and is_finite(float(spo)) and int(spo) == 0:
			return true
	return false


static func is_harbor_gift_slot(sd: Dictionary) -> bool:
	if sd.is_empty():
		return false
	return is_harbor_gift_meta(sd.get("meta", {}))


static func extract_preserved_harbor_gift_meta(meta: Variant) -> Dictionary:
	if not (meta is Dictionary):
		return {}
	var md := meta as Dictionary
	if not is_harbor_gift_meta(md):
		return {}
	var out: Dictionary = {}
	for k in ["harbor_gift", "gift_from_fp", "gift_from_name", "gift_from_home", "sell_price_override"]:
		if md.has(k):
			out[k] = md[k]
	out["harbor_gift"] = true
	out["sell_price_override"] = 0
	return out


static func harbor_gift_metas_stack_compatible(meta_a: Variant, meta_b: Variant) -> bool:
	var a_gift := is_harbor_gift_meta(meta_a)
	var b_gift := is_harbor_gift_meta(meta_b)
	if a_gift != b_gift:
		return false
	if not a_gift:
		return true
	var da := (meta_a as Dictionary) if (meta_a is Dictionary) else {}
	var db_m := (meta_b as Dictionary) if (meta_b is Dictionary) else {}
	return String(da.get("gift_from_fp", "")) == String(db_m.get("gift_from_fp", "")) \
		and String(da.get("gift_from_name", "")) == String(db_m.get("gift_from_name", "")) \
		and String(da.get("gift_from_home", "")) == String(db_m.get("gift_from_home", ""))


static func is_valid_depositor_cid(raw: Variant) -> bool:
	if not (raw is String):
		return false
	var s := String(raw).strip_edges().to_lower()
	if s.is_empty() or s.length() > 64:
		return false
	for i in range(s.length()):
		var cp := s.unicode_at(i)
		var is_lower := cp >= 0x61 and cp <= 0x7A
		var is_digit := cp >= 0x30 and cp <= 0x39
		if not (is_lower or is_digit or cp == 0x5F or cp == 0x2D):
			return false
	return true


static func strip_depositor_meta(meta: Dictionary) -> Dictionary:
	if meta.is_empty():
		return {}
	if not meta.has("deposited_by"):
		return meta.duplicate(true)
	var clean := meta.duplicate(true)
	clean.erase("deposited_by")
	return clean


static func normalize_item_meta(item_id: String, meta: Dictionary) -> Dictionary:
	if meta.is_empty():
		return {}
	var clean := meta.duplicate(true)
	# Legacy ground weeds carried map-only growth "stage" metadata that prevented stacking.
	if item_id == "weed_clump":
		clean.erase("stage")
	if clean.has("deposited_by"):
		var raw_dep: Variant = clean["deposited_by"]
		var dep_s := String(raw_dep).strip_edges().to_lower() if (raw_dep is String) else ""
		if is_valid_depositor_cid(dep_s):
			clean["deposited_by"] = dep_s
		else:
			clean.erase("deposited_by")
	return clean


func _stack_compatible(slot: Dictionary, item_id: String, variant: String, meta: Dictionary) -> bool:
	if slot.is_empty():
		return false
	if String(slot.get("id", "")) != item_id:
		return false
	if _stack_limit(item_id) <= 1:
		return false
	if String(slot.get("variant", "")) != variant:
		return false
	var sm_raw: Dictionary = slot.get("meta", {}) as Dictionary if (slot.get("meta") is Dictionary) else {}
	var sm := normalize_item_meta(item_id, sm_raw)
	var nm := normalize_item_meta(item_id, meta)
	# Strict Harbor gift isolation BEFORE freshness merge to prevent 0 G stack laundering!
	if not harbor_gift_metas_stack_compatible(sm, nm):
		return false
	if sm == nm:
		return true
	return IsleFoodEcologyScript.can_merge_fresh_meta(item_id, sm, nm, db)


func count_used_slots() -> int:
	var n := 0
	for s in slots:
		if s is Dictionary and not (s as Dictionary).is_empty():
			n += 1
	return n


func count_free_slots() -> int:
	return capacity - count_used_slots()


static func is_slot_dict_locked(sd: Dictionary) -> bool:
	if sd.is_empty():
		return false
	var m: Variant = sd.get("meta", {})
	if not (m is Dictionary):
		return false
	var md := m as Dictionary
	return bool(md.get("locked", false)) or bool(md.get("protected", false)) or bool(md.get("keepsake", false))


func is_slot_locked(idx: int) -> bool:
	if idx < 0 or idx >= slots.size():
		return false
	var s: Variant = slots[idx]
	return (s is Dictionary) and is_slot_dict_locked(s as Dictionary)


func is_slot_protected(idx: int, include_equipped: bool = true) -> bool:
	if idx < 0 or idx >= slots.size():
		return false
	if include_equipped and idx == equipped_slot:
		return true
	return is_slot_locked(idx)


func get_locked_slot_set() -> Dictionary:
	var out: Dictionary = {}
	for i in range(slots.size()):
		if is_slot_locked(i):
			out[i] = true
	return out


func get_protected_slot_set(include_equipped: bool = true) -> Dictionary:
	var out := get_locked_slot_set()
	if include_equipped and equipped_slot >= 0 and equipped_slot < slots.size():
		out[equipped_slot] = true
	return out


func count_item(item_id: String, excluded: Dictionary = {}) -> int:
	var total := 0
	for i in range(slots.size()):
		if not excluded.is_empty() and excluded.has(i):
			continue
		var s: Variant = slots[i]
		if s is Dictionary and String((s as Dictionary).get("id", "")) == item_id:
			total += int((s as Dictionary).get("qty", 0))
	return total


func peek_slot(idx: int) -> Dictionary:
	## Read-only direct slot reference (zero-alloc for UI/simulation reads; returns {} if OOB).
	if idx < 0 or idx >= slots.size():
		return {}
	return slots[idx] as Dictionary


func count_unlocked_item(item_id: String, include_equipped: bool = false) -> int:
	return count_item(item_id, get_protected_slot_set(include_equipped))


func get_slot(idx: int) -> Dictionary:
	if idx < 0 or idx >= slots.size():
		return {}
	return (slots[idx] as Dictionary).duplicate(true)


func get_equipped_item() -> Dictionary:
	if equipped_slot < 0 or equipped_slot >= slots.size():
		return {}
	return get_slot(equipped_slot)


static func is_equippable_item(iid: String, p_db: IsleContentDBScript) -> bool:
	if iid == "cafe_takeout_coffee":
		return true
	if p_db == null:
		return true
	return p_db.get_item_category(iid) == "tool"


func equip_slot(idx: int) -> bool:
	if idx == -1:
		equipped_slot = -1
		return true
	if idx < 0 or idx >= slots.size():
		return false
	var s := slots[idx] as Dictionary
	if s.is_empty():
		return false
	var iid := String(s.get("id", ""))
	if not is_equippable_item(iid, db):
		return false
	equipped_slot = idx
	return true


func find_first_tool_slot(preferred_id: String = "") -> int:
	if not preferred_id.is_empty():
		if db == null or db.get_item_category(preferred_id) == "tool":
			for i in range(slots.size()):
				var s := slots[i] as Dictionary
				if not s.is_empty() and String(s.get("id", "")) == preferred_id:
					return i
	for i in range(slots.size()):
		var s := slots[i] as Dictionary
		if not s.is_empty() and db != null and db.get_item_category(String(s.get("id", ""))) == "tool":
			return i
	return -1


func unequip() -> void:
	equipped_slot = -1


func upgrade_capacity(new_cap: int) -> bool:
	if not VALID_CAPACITIES.has(new_cap) or new_cap <= capacity:
		return false
	while slots.size() < new_cap:
		slots.append({})
	capacity = new_cap
	return true


func _plan_add(item_id: String, qty: int, durability: int, variant: String, norm_meta: Dictionary) -> Dictionary:
	## Pure side-effect-free simulation of adding `qty` units, accurately modeling FIFO `fresh_u` tier shifts!
	if qty <= 0:
		return {"ok": false, "reason": "invalid_qty", "added": 0, "overflow": qty, "writes": []}
	if db != null and not db.has_item(item_id):
		return {"ok": false, "reason": "unknown_item", "added": 0, "overflow": qty, "writes": []}
	var lim := _stack_limit(item_id)
	var dur := durability if durability >= 0 else _default_durability(item_id)
	var rem := qty
	var cur_meta := norm_meta.duplicate(true)
	var writes: Array[Dictionary] = []
	var used_empty: Dictionary = {}

	if lim > 1:
		for i in range(slots.size()):
			var sd := slots[i] as Dictionary
			if _stack_compatible(sd, item_id, variant, cur_meta):
				var cur := int(sd.get("qty", 0))
				var add_here := mini(rem, lim - cur)
				if add_here > 0:
					var sp_m := IsleFoodEcologyScript.pop_fifo_fresh_meta(item_id, cur_meta, rem, add_here, db)
					var dst_m: Dictionary = sd.get("meta", {}) as Dictionary if (sd.get("meta") is Dictionary) else {}
					var merged_m := IsleFoodEcologyScript.merge_fresh_meta(item_id, dst_m, cur, sp_m["taken_meta"] as Dictionary, add_here, db)
					cur_meta = sp_m["remain_meta"] as Dictionary
					var updated := sd.duplicate(true)
					updated["meta"] = merged_m
					updated["qty"] = cur + add_here
					writes.append({"slot": i, "entry": updated})
					rem -= add_here
					if rem <= 0:
						break

	while rem > 0:
		var empty_idx := -1
		for i in range(slots.size()):
			if (slots[i] as Dictionary).is_empty() and not used_empty.has(i):
				empty_idx = i
				break
		if empty_idx < 0:
			break
		used_empty[empty_idx] = true
		var add_here := mini(rem, lim)
		var sp_e := IsleFoodEcologyScript.pop_fifo_fresh_meta(item_id, cur_meta, rem, add_here, db)
		cur_meta = sp_e["remain_meta"] as Dictionary
		writes.append({
			"slot": empty_idx,
			"entry": {
				"id": item_id,
				"qty": add_here,
				"durability": dur,
				"variant": variant,
				"meta": (sp_e["taken_meta"] as Dictionary).duplicate(true),
			},
		})
		rem -= add_here

	return {
		"ok": rem == 0,
		"reason": "" if rem == 0 else "pocket_full",
		"added": qty - rem,
		"overflow": rem,
		"writes": writes,
	}


func can_add(item_id: String, qty: int = 1, variant: String = "", meta: Dictionary = {}) -> bool:
	if qty <= 0:
		return false
	if db != null and not db.has_item(item_id):
		return false
	var lim := _stack_limit(item_id)
	if lim <= 1:
		return qty <= count_free_slots()
	var norm_meta := normalize_item_meta(item_id, meta)
	if norm_meta.has("fresh_u") or IsleFoodEcologyScript.is_perishable(item_id, db):
		return bool(_plan_add(item_id, qty, -1, variant, norm_meta).get("ok", false))
	var rem := qty
	for s in slots:
		var sd := s as Dictionary
		if _stack_compatible(sd, item_id, variant, norm_meta):
			var room := maxi(0, lim - int(sd.get("qty", 0)))
			rem -= mini(rem, room)
			if rem <= 0:
				return true
	var empty_n := count_free_slots()
	var needed_slots := int(ceil(float(rem) / float(lim)))
	return needed_slots <= empty_n


func add_item(item_id: String, qty: int = 1, durability: int = -1, variant: String = "", meta: Dictionary = {}) -> Dictionary:
	if qty <= 0:
		return {"ok": false, "reason": "invalid_qty", "added": 0, "overflow": qty}
	if db != null and not db.has_item(item_id):
		return {"ok": false, "reason": "unknown_item", "added": 0, "overflow": qty}
	var norm_meta := normalize_item_meta(item_id, meta)
	var plan := _plan_add(item_id, qty, durability, variant, norm_meta)
	if not bool(plan.get("ok", false)):
		return {"ok": false, "reason": String(plan.get("reason", "pocket_full")), "added": 0, "overflow": qty}

	var touched: Array[int] = []
	for w_v in (plan["writes"] as Array):
		var wd := w_v as Dictionary
		var si := int(wd["slot"])
		edit_slots()[si] = wd["entry"] as Dictionary
		touched.append(si)

	return {"ok": true, "added": qty, "overflow": 0, "touched_slots": touched}


func remove_slot(idx: int, qty: int = 1) -> Dictionary:
	if idx < 0 or idx >= slots.size() or qty <= 0:
		return {"ok": false, "reason": "invalid_slot"}
	var sd := slots[idx] as Dictionary
	if sd.is_empty():
		return {"ok": false, "reason": "empty_slot"}
	var cur := int(sd.get("qty", 0))
	if cur < qty:
		return {"ok": false, "reason": "insufficient_qty"}
	stock_revision += 1
	var removed := sd.duplicate(true)
	removed["qty"] = qty
	var rm_iid := String(sd.get("id", ""))
	var rm_meta: Dictionary = sd.get("meta", {}) as Dictionary if (sd.get("meta") is Dictionary) else {}
	if cur == qty:
		slots[idx] = {}
		if equipped_slot == idx:
			equipped_slot = -1
	else:
		var sp_r := IsleFoodEcologyScript.pop_fifo_fresh_meta(rm_iid, rm_meta, cur, qty, db)
		removed["meta"] = (sp_r["taken_meta"] as Dictionary).duplicate(true)
		sd["meta"] = (sp_r["remain_meta"] as Dictionary).duplicate(true)
		sd["qty"] = cur - qty
		slots[idx] = sd
	return {"ok": true, "removed": removed}


func has_items(req_map: Dictionary, excluded: Dictionary = {}) -> bool:
	for k in req_map.keys():
		var need := int(req_map[k])
		if need > 0 and count_item(String(k), excluded) < need:
			return false
	return true


func can_replace_items(consume_map: Dictionary, produce_list: Array, excluded := {}, protect_locked: bool = true) -> bool:
	## Atomic capacity simulation: checks ingredient consumption BEFORE placing outputs.
	## Zero-alloc O(capacity) fast path when free slots cover worst-case output slots!
	var eff_excluded: Dictionary = {}
	if excluded is Dictionary:
		for k_ex in (excluded as Dictionary).keys():
			eff_excluded[int(k_ex)] = true
	if protect_locked:
		for li in get_locked_slot_set().keys():
			eff_excluded[int(li)] = true
	var avail_by_id: Dictionary = {}
	var free_cnt := 0
	for i in range(slots.size()):
		var sd := slots[i] as Dictionary
		if sd.is_empty():
			free_cnt += 1
			continue
		if eff_excluded.has(i):
			continue
		var iid := String(sd.get("id", ""))
		if consume_map.has(iid):
			avail_by_id[iid] = int(avail_by_id.get(iid, 0)) + int(sd.get("qty", 0))
	for k in consume_map.keys():
		var need := int(consume_map[k])
		if need > 0 and int(avail_by_id.get(String(k), 0)) < need:
			return false
	var worst_out_slots := 0
	for p_v in produce_list:
		var pd := p_v as Dictionary
		var pid := String(pd.get("id", ""))
		var pqty := int(pd.get("qty", 1))
		if pqty <= 0 or (db != null and not db.has_item(pid)):
			return false
		var plim := maxi(1, _stack_limit(pid))
		worst_out_slots += int(ceil(float(pqty) / float(plim)))
	if free_cnt >= worst_out_slots:
		return true

	# Tight-pocket exact simulation (copies only slots touched by consumption or compatible outputs!)
	var sim_slots: Array = slots.duplicate() # shallow array of slot Dict references; copy-on-write per touched slot!
	for k in consume_map.keys():
		var item_id := String(k)
		var rem := int(consume_map[k])
		if rem <= 0:
			continue
		for i in range(sim_slots.size() - 1, -1, -1):
			if eff_excluded.has(i):
				continue
			var sd := sim_slots[i] as Dictionary
			if String(sd.get("id", "")) == item_id:
				var cur := int(sd.get("qty", 0))
				var take := mini(cur, rem)
				if cur == take:
					sim_slots[i] = {}
				else:
					var sd_c := sd.duplicate(true)
					var c_meta: Dictionary = sd_c.get("meta", {}) as Dictionary if (sd_c.get("meta") is Dictionary) else {}
					var sp_c := IsleFoodEcologyScript.pop_fifo_fresh_meta(item_id, c_meta, cur, take, db)
					sd_c["meta"] = (sp_c["remain_meta"] as Dictionary).duplicate(true)
					sd_c["qty"] = cur - take
					sim_slots[i] = sd_c
				rem -= take
				if rem <= 0:
					break
	for p_v in produce_list:
		var pd := p_v as Dictionary
		var pid := String(pd.get("id", ""))
		var rem_p := int(pd.get("qty", 1))
		var pvar := String(pd.get("variant", ""))
		var pm_v: Variant = pd.get("meta", {})
		var pmeta := normalize_item_meta(pid, (pm_v as Dictionary) if (pm_v is Dictionary) else {})
		var plim := _stack_limit(pid)
		if plim > 1:
			for i in range(sim_slots.size()):
				var sd := sim_slots[i] as Dictionary
				if _stack_compatible(sd, pid, pvar, pmeta):
					var cur := int(sd.get("qty", 0))
					var add_here := mini(rem_p, plim - cur)
					if add_here > 0:
						var sd_c := sd.duplicate(true)
						var sp_m := IsleFoodEcologyScript.pop_fifo_fresh_meta(pid, pmeta, rem_p, add_here, db)
						var dst_m: Dictionary = sd_c.get("meta", {}) as Dictionary if (sd_c.get("meta") is Dictionary) else {}
						sd_c["meta"] = IsleFoodEcologyScript.merge_fresh_meta(pid, dst_m, cur, sp_m["taken_meta"] as Dictionary, add_here, db)
						pmeta = sp_m["remain_meta"] as Dictionary
						sd_c["qty"] = cur + add_here
						sim_slots[i] = sd_c
						rem_p -= add_here
						if rem_p <= 0:
							break
		while rem_p > 0:
			var empty_i := -1
			for i in range(sim_slots.size()):
				if (sim_slots[i] as Dictionary).is_empty():
					empty_i = i
					break
			if empty_i < 0:
				return false
			var add_here := mini(rem_p, plim)
			var sp_e := IsleFoodEcologyScript.pop_fifo_fresh_meta(pid, pmeta, rem_p, add_here, db)
			pmeta = sp_e["remain_meta"] as Dictionary
			sim_slots[empty_i] = {
				"id": pid,
				"qty": add_here,
				"durability": int(pd.get("durability", -1)),
				"variant": pvar,
				"meta": (sp_e["taken_meta"] as Dictionary).duplicate(true),
			}
			rem_p -= add_here
	return true


func consume_items(req_map: Dictionary, excluded := {}, protect_locked: bool = true) -> Dictionary:
	var eff_excluded: Dictionary = {}
	if excluded is Dictionary:
		for k_ex in (excluded as Dictionary).keys():
			eff_excluded[int(k_ex)] = true
	if protect_locked:
		for li in get_locked_slot_set().keys():
			eff_excluded[int(li)] = true
	if not has_items(req_map, eff_excluded):
		if protect_locked and has_items(req_map, excluded if excluded is Dictionary else {}):
			return {"ok": false, "reason": "materials_locked"}
		return {"ok": false, "reason": "insufficient_materials"}
	for k in req_map.keys():
		var item_id := String(k)
		var rem := int(req_map[k])
		if rem <= 0:
			continue
		for i in range(slots.size() - 1, -1, -1):
			if eff_excluded.has(i):
				continue
			var sd := slots[i] as Dictionary
			if String(sd.get("id", "")) == item_id:
				var cur := int(sd.get("qty", 0))
				var take := mini(cur, rem)
				stock_revision += 1
				if cur == take:
					slots[i] = {}
					if equipped_slot == i:
						equipped_slot = -1
				else:
					var c_meta: Dictionary = sd.get("meta", {}) as Dictionary if (sd.get("meta") is Dictionary) else {}
					var sp_c := IsleFoodEcologyScript.pop_fifo_fresh_meta(item_id, c_meta, cur, take, db)
					sd["meta"] = (sp_c["remain_meta"] as Dictionary).duplicate(true)
					sd["qty"] = cur - take
					slots[i] = sd
				rem -= take
				if rem <= 0:
					break
	return {"ok": true}


func can_merge_slots(from_idx: int, to_idx: int) -> bool:
	if from_idx < 0 or to_idx < 0 or from_idx >= slots.size() or to_idx >= slots.size() or from_idx == to_idx:
		return false
	var sa := slots[from_idx] as Dictionary
	var sb := slots[to_idx] as Dictionary
	if sa.is_empty() or sb.is_empty():
		return false
	var aid := String(sa.get("id", ""))
	var lim := _stack_limit(aid)
	if lim <= 1:
		return false
	var ma: Dictionary = sa.get("meta", {}) as Dictionary if (sa.get("meta") is Dictionary) else {}
	if not _stack_compatible(sb, aid, String(sa.get("variant", "")), ma):
		return false
	return int(sb.get("qty", 0)) < lim


func move_or_merge_slot(from_idx: int, to_idx: int) -> Dictionary:
	## Drag/drop pocket reorganization:
	## - Empty target -> moves stack cleanly.
	## - Same stackable item with room -> merges (fills up to stack_limit, remainder stays in source).
	## - Other item or already-full stack -> swaps positions.
	if from_idx < 0 or to_idx < 0 or from_idx >= slots.size() or to_idx >= slots.size() or from_idx == to_idx:
		return {"ok": false, "reason": "invalid_slot"}
	var sa := slots[from_idx] as Dictionary
	var sb := slots[to_idx] as Dictionary
	if sa.is_empty():
		return {"ok": false, "reason": "empty_slot"}
	stock_revision += 1
	if sb.is_empty():
		slots[to_idx] = sa
		slots[from_idx] = {}
		if equipped_slot == from_idx:
			equipped_slot = to_idx
		return {"ok": true, "mode": "move", "from": from_idx, "to": to_idx, "moved": int(sa.get("qty", 1))}
	var aid := String(sa.get("id", ""))
	var lim := _stack_limit(aid)
	var ma_raw: Dictionary = sa.get("meta", {}) as Dictionary if (sa.get("meta") is Dictionary) else {}
	var ma := normalize_item_meta(aid, ma_raw)
	if lim > 1 and _stack_compatible(sb, aid, String(sa.get("variant", "")), ma):
		var qa := int(sa.get("qty", 0))
		var qb := int(sb.get("qty", 0))
		var move := mini(qa, lim - qb)
		if move > 0:
			var mb_raw: Dictionary = sb.get("meta", {}) as Dictionary if (sb.get("meta") is Dictionary) else {}
			var mb := normalize_item_meta(aid, mb_raw)
			var sp_sw := IsleFoodEcologyScript.pop_fifo_fresh_meta(aid, ma, qa, move, db)
			sb["meta"] = IsleFoodEcologyScript.merge_fresh_meta(aid, mb, qb, sp_sw["taken_meta"] as Dictionary, move, db)
			sb["qty"] = qb + move
			slots[to_idx] = sb
			if qa == move:
				slots[from_idx] = {}
				if equipped_slot == from_idx:
					equipped_slot = to_idx
				return {"ok": true, "mode": "merge", "from": from_idx, "to": to_idx, "moved": move}
			else:
				sa["meta"] = (sp_sw["remain_meta"] as Dictionary).duplicate(true)
				sa["qty"] = qa - move
				slots[from_idx] = sa
				return {"ok": true, "mode": "partial_merge", "from": from_idx, "to": to_idx, "moved": move}
	slots[from_idx] = sb
	slots[to_idx] = sa
	if equipped_slot == from_idx:
		equipped_slot = to_idx
	elif equipped_slot == to_idx:
		equipped_slot = from_idx
	return {"ok": true, "mode": "swap", "from": from_idx, "to": to_idx}


func swap_or_merge_slots(a: int, b: int) -> bool:
	if a < 0 or b < 0 or a >= slots.size() or b >= slots.size() or a == b:
		return false
	var sa := slots[a] as Dictionary
	var sb := slots[b] as Dictionary
	if sa.is_empty() and sb.is_empty():
		return true
	if sa.is_empty():
		edit_slots()[a] = sb
		slots[b] = {}
		if equipped_slot == b:
			equipped_slot = a
		return true
	return bool(move_or_merge_slot(a, b).get("ok", false))


func split_slot(idx: int, split_qty: int = 1, target_slot: int = -1) -> Dictionary:
	if idx < 0 or idx >= slots.size():
		return {"ok": false, "reason": "invalid_slot"}
	var sd := slots[idx] as Dictionary
	var sp_cur := int(sd.get("qty", 0))
	if sd.is_empty() or sp_cur <= 1:
		return {"ok": false, "reason": "cannot_split"}
	var take_q := clampi(split_qty, 1, sp_cur - 1)
	if split_qty < 1 or split_qty >= sp_cur:
		return {"ok": false, "reason": "invalid_split_qty"}
	var sp_iid := String(sd.get("id", ""))
	var sp_var := String(sd.get("variant", ""))
	var sp_meta_raw: Dictionary = sd.get("meta", {}) as Dictionary if (sd.get("meta") is Dictionary) else {}
	var sp_meta := normalize_item_meta(sp_iid, sp_meta_raw)
	var dest_idx := -1
	var merge_into_target := false
	if target_slot != -1:
		if target_slot < 0 or target_slot >= slots.size() or target_slot == idx:
			return {"ok": false, "reason": "invalid_target_slot"}
		var td := slots[target_slot] as Dictionary
		if td.is_empty():
			dest_idx = target_slot
		elif _stack_compatible(td, sp_iid, sp_var, sp_meta) and (int(td.get("qty", 0)) + take_q) <= _stack_limit(sp_iid):
			dest_idx = target_slot
			merge_into_target = true
		else:
			return {"ok": false, "reason": "target_occupied"}
	else:
		for i in range(slots.size()):
			if (slots[i] as Dictionary).is_empty():
				dest_idx = i
				break
		if dest_idx < 0:
			return {"ok": false, "reason": "pocket_full"}
	stock_revision += 1
	var sp_res := IsleFoodEcologyScript.pop_fifo_fresh_meta(sp_iid, sp_meta, sp_cur, take_q, db)
	sd["qty"] = sp_cur - take_q
	sd["meta"] = (sp_res["remain_meta"] as Dictionary).duplicate(true)
	slots[idx] = sd
	if merge_into_target:
		var td2 := slots[dest_idx] as Dictionary
		var t_meta_raw: Dictionary = td2.get("meta", {}) as Dictionary if (td2.get("meta") is Dictionary) else {}
		var t_meta := normalize_item_meta(sp_iid, t_meta_raw)
		var t_qty := int(td2.get("qty", 0))
		td2["meta"] = IsleFoodEcologyScript.merge_fresh_meta(sp_iid, t_meta, t_qty, sp_res["taken_meta"] as Dictionary, take_q, db)
		td2["qty"] = t_qty + take_q
		slots[dest_idx] = td2
	else:
		var split_out := sd.duplicate(true)
		split_out["qty"] = take_q
		split_out["meta"] = (sp_res["taken_meta"] as Dictionary).duplicate(true)
		slots[dest_idx] = split_out
	return {"ok": true, "new_slot": dest_idx, "qty": take_q, "merged": merge_into_target}


func split_one(idx: int) -> Dictionary:
	return split_slot(idx, 1)


func sort_pockets() -> void:
	# Tag the exact equipped slot instance before sorting so same-ID tools with different durability never swap!
	var merged: Array = []
	for idx_s in range(slots.size()):
		var sd := (slots[idx_s] as Dictionary).duplicate(true)
		if sd.is_empty():
			continue
		if idx_s == equipped_slot:
			sd["__eq_mark"] = true
		var iid := String(sd.get("id", ""))
		var lim := _stack_limit(iid)
		var rem := int(sd.get("qty", 1))
		if lim > 1:
			for m in merged:
				var md := m as Dictionary
				if _stack_compatible(md, iid, String(sd.get("variant", "")), sd.get("meta", {}) as Dictionary):
					var room := maxi(0, lim - int(md.get("qty", 0)))
					var add_here := mini(rem, room)
					if add_here > 0:
						var src_m: Dictionary = sd.get("meta", {}) as Dictionary if (sd.get("meta") is Dictionary) else {}
						var dst_m: Dictionary = md.get("meta", {}) as Dictionary if (md.get("meta") is Dictionary) else {}
						var sp_srt := IsleFoodEcologyScript.pop_fifo_fresh_meta(iid, src_m, rem, add_here, db)
						md["meta"] = IsleFoodEcologyScript.merge_fresh_meta(iid, dst_m, int(md.get("qty", 0)), sp_srt["taken_meta"] as Dictionary, add_here, db)
						sd["meta"] = (sp_srt["remain_meta"] as Dictionary).duplicate(true)
						md["qty"] = int(md.get("qty", 0)) + add_here
						if bool(sd.get("__eq_mark", false)):
							md["__eq_mark"] = true
						rem -= add_here
						if rem <= 0:
							break
		if rem > 0:
			sd["qty"] = rem
			merged.append(sd)

	merged.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ca := db.get_item_category(String(a.get("id", ""))) if db != null else ""
		var cb := db.get_item_category(String(b.get("id", ""))) if db != null else ""
		var oa := _cat_order(ca)
		var ob := _cat_order(cb)
		if oa != ob:
			return oa < ob
		return String(a.get("id", "")) < String(b.get("id", ""))
	)

	edit_slots().clear()
	equipped_slot = -1
	for i in range(capacity):
		if i < merged.size():
			var item_d: Dictionary = merged[i] as Dictionary
			if bool(item_d.get("__eq_mark", false)):
				equipped_slot = i
				item_d.erase("__eq_mark")
			slots.append(item_d)
		else:
			slots.append({})


static func _cat_order(cat: String) -> int:
	match cat:
		"tool": return 0
		"kit": return 1
		"fruit": return 2
		"consumable": return 3
		"material": return 4
		"shell": return 5
		"furniture": return 6
		"bells_bag": return 7
		_: return 8


func split_bells_bag(amount: int, wallet: IsleWalletScript) -> Dictionary:
	var bag_id := ""
	match amount:
		1000: bag_id = "bells_bag_1000"
		10000: bag_id = "bells_bag_10000"
		99000: bag_id = "bells_bag_99000"
		_: return {"ok": false, "reason": "invalid_denomination"}
	if wallet == null or wallet.pocket_bells < amount:
		return {"ok": false, "reason": "insufficient_bells"}
	if not can_add(bag_id, 1):
		return {"ok": false, "reason": "pocket_full"}
	if not wallet.spend_pocket_bells(amount):
		return {"ok": false, "reason": "spend_failed"}
	var res := add_item(bag_id, 1)
	if not bool(res.get("ok", false)):
		wallet.add_pocket_bells(amount, false)
		return res
	return {"ok": true, "bag_id": bag_id, "amount": amount}


func open_bells_bag(idx: int, wallet: IsleWalletScript) -> Dictionary:
	if wallet == null or idx < 0 or idx >= slots.size():
		return {"ok": false, "reason": "invalid_slot"}
	var sd := slots[idx] as Dictionary
	if sd.is_empty():
		return {"ok": false, "reason": "empty_slot"}
	if is_harbor_gift_slot(sd):
		return {"ok": false, "reason": "harbor_gift_not_cashable"}
	var iid := String(sd.get("id", ""))
	var def := db.get_item(iid) if db != null else {}
	var val := int(def.get("bells_value", 0))
	if val <= 0:
		return {"ok": false, "reason": "not_bells_bag"}
	if val > IsleWalletScript.POCKET_BELLS_CAP - wallet.pocket_bells:
		return {"ok": false, "reason": "pocket_bells_full"}
	var rm := remove_slot(idx, 1)
	if not bool(rm.get("ok", false)):
		return rm
	wallet.add_pocket_bells(val, false)
	return {"ok": true, "amount": val}


func deduct_equipped_durability() -> Dictionary:
	## MaiValley Cozy Policy: tools have NO durability and never break!
	if equipped_slot < 0 or equipped_slot >= slots.size():
		return {"ok": false, "broke": false}
	var sd := slots[equipped_slot] as Dictionary
	if sd.is_empty():
		return {"ok": false, "broke": false}
	return {"ok": true, "broke": false, "remaining": 0, "unbreakable": true}


func to_dict() -> Dictionary:
	var out_slots: Array = []
	for s in slots:
		out_slots.append((s as Dictionary).duplicate(true))
	return {
		"capacity": capacity,
		"equipped_slot": equipped_slot,
		"slots": out_slots,
	}


func _read_strict_int(d: Dictionary, key: String, default_val: int, err_label: String = "") -> int:
	if not d.has(key):
		return default_val
	var raw: Variant = d[key]
	if raw is int:
		return int(raw)
	if raw is float:
		var fv := float(raw)
		if is_nan(fv) or is_inf(fv) or fv != floor(fv) or absf(fv) > 9007199254740992.0:
			_import_errors.append("non_integer_%s" % (err_label if not err_label.is_empty() else key))
			return default_val
		return int(fv)
	_import_errors.append("invalid_type_%s" % (err_label if not err_label.is_empty() else key))
	return default_val


func from_dict(d: Dictionary) -> void:
	_import_errors.clear()
	var cap := _read_strict_int(d, "capacity", 20, "capacity")
	if d.has("capacity") and not VALID_CAPACITIES.has(cap):
		_import_errors.append("invalid_pocket_capacity")
	capacity = cap if VALID_CAPACITIES.has(cap) else 20
	edit_slots().clear()
	var src_v: Variant = d.get("slots", [])
	var src: Array = []
	if src_v is Array:
		src = src_v as Array
		if src.size() > capacity:
			_import_errors.append("slots_exceed_capacity")
	else:
		_import_errors.append("invalid_slots_type")
	for i in range(capacity):
		if i < src.size():
			var raw_v: Variant = src[i]
			if not (raw_v is Dictionary):
				_import_errors.append("invalid_slot_entry_%d" % i)
				slots.append({})
				continue
			var raw: Dictionary = raw_v as Dictionary
			if raw.is_empty():
				slots.append({})
				continue
			var iid_v: Variant = raw.get("id", "")
			if not (iid_v is String):
				_import_errors.append("invalid_item_id_type_%d" % i)
				slots.append({})
				continue
			var iid := String(iid_v)
			if iid.is_empty():
				_import_errors.append("empty_item_id_%d" % i)
				slots.append({})
				continue
			if iid in ["tool_slingshot", "tool_golden_slingshot", "tool_ladder"] or (db != null and not db.has_item(iid)):
				# Sanitize unknown/retired catalog items cleanly to empty slots without poisoning save load.
				slots.append({})
				continue
			var lim := _stack_limit(iid)
			var raw_q := _read_strict_int(raw, "qty", 1, "qty_%d" % i)
			if raw_q < 1:
				_import_errors.append("invalid_qty_%d" % i)
			var q := clampi(raw_q, 1, lim)
			var max_d := _default_durability(iid)
			var raw_dur := _read_strict_int(raw, "durability", max_d, "durability_%d" % i)
			if raw_dur < 0:
				_import_errors.append("invalid_durability_%d" % i)
			var dur := clampi(raw_dur, 0, max_d) if max_d > 0 else 0
			var var_v: Variant = raw.get("variant", "")
			if raw.has("variant") and not (var_v is String):
				_import_errors.append("invalid_variant_%d" % i)
			var m_v: Variant = raw.get("meta", {})
			if raw.has("meta") and not (m_v is Dictionary):
				_import_errors.append("invalid_meta_%d" % i)
			var norm_m := normalize_item_meta(iid, (m_v as Dictionary) if m_v is Dictionary else {})
			slots.append({
				"id": iid,
				"qty": q,
				"durability": dur,
				"variant": String(var_v) if (var_v is String) else "",
				"meta": norm_m,
			})
		else:
			slots.append({})
	var raw_eq := _read_strict_int(d, "equipped_slot", -1, "equipped_slot")
	if raw_eq < -1 or raw_eq >= capacity:
		equipped_slot = -1
	elif raw_eq >= 0 and (slots[raw_eq] as Dictionary).is_empty():
		equipped_slot = -1
	elif raw_eq >= 0 and not is_equippable_item(String((slots[raw_eq] as Dictionary).get("id", "")), db):
		equipped_slot = -1
	else:
		equipped_slot = raw_eq


func validate_state() -> Array[String]:
	var errs: Array[String] = _import_errors.duplicate()
	if not VALID_CAPACITIES.has(capacity) or slots.size() != capacity:
		errs.append("invalid_pocket_capacity")
	if equipped_slot < -1 or equipped_slot >= slots.size():
		errs.append("invalid_equipped_slot")
	elif equipped_slot >= 0:
		var eq_sd := slots[equipped_slot] as Dictionary
		if eq_sd.is_empty():
			errs.append("equipped_slot_empty")
		elif not is_equippable_item(String(eq_sd.get("id", "")), db):
			errs.append("equipped_slot_not_tool")
	for i in range(slots.size()):
		var sd := slots[i] as Dictionary
		if sd.is_empty():
			continue
		var iid := String(sd.get("id", ""))
		if db != null and not db.has_item(iid):
			errs.append("unknown_item_%d" % i)
			break
		var q := int(sd.get("qty", 0))
		if q < 1 or q > _stack_limit(iid):
			errs.append("invalid_qty_%d" % i)
			break
	return errs
