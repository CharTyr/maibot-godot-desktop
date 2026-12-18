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
var slots: Array = [] # Array of Dictionaries: {} or {id, qty, durability, variant, meta}
var equipped_slot: int = -1


func setup(p_db: IsleContentDBScript, p_capacity: int = 20) -> void:
	db = p_db
	capacity = p_capacity if VALID_CAPACITIES.has(p_capacity) else 20
	slots.clear()
	for _i in range(capacity):
		slots.append({})
	equipped_slot = -1


func _stack_limit(item_id: String) -> int:
	if db != null:
		return db.get_stack_limit(item_id)
	return 1


func _default_durability(item_id: String) -> int:
	if db != null:
		return db.get_durability_max(item_id)
	return 0


func _stack_compatible(slot: Dictionary, item_id: String, variant: String, meta: Dictionary) -> bool:
	if slot.is_empty():
		return false
	if String(slot.get("id", "")) != item_id:
		return false
	if _stack_limit(item_id) <= 1:
		return false
	if String(slot.get("variant", "")) != variant:
		return false
	var sm: Dictionary = slot.get("meta", {}) as Dictionary if (slot.get("meta") is Dictionary) else {}
	if sm == meta:
		return true
	return IsleFoodEcologyScript.can_merge_fresh_meta(item_id, sm, meta, db)


func count_used_slots() -> int:
	var n := 0
	for s in slots:
		if s is Dictionary and not (s as Dictionary).is_empty():
			n += 1
	return n


func count_free_slots() -> int:
	return capacity - count_used_slots()


func count_item(item_id: String) -> int:
	var total := 0
	for s in slots:
		if s is Dictionary and String((s as Dictionary).get("id", "")) == item_id:
			total += int((s as Dictionary).get("qty", 0))
	return total


func get_slot(idx: int) -> Dictionary:
	if idx < 0 or idx >= slots.size():
		return {}
	return (slots[idx] as Dictionary).duplicate(true)


func get_equipped_item() -> Dictionary:
	if equipped_slot < 0 or equipped_slot >= slots.size():
		return {}
	return get_slot(equipped_slot)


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
	if db != null and db.get_item_category(iid) != "tool":
		return false
	equipped_slot = idx
	return true


func find_first_tool_slot(preferred_id: String = "") -> int:
	if not preferred_id.is_empty():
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


func can_add(item_id: String, qty: int = 1, variant: String = "", meta: Dictionary = {}) -> bool:
	if qty <= 0:
		return false
	if db != null and not db.has_item(item_id):
		return false
	var lim := _stack_limit(item_id)
	var rem := qty
	if lim > 1:
		for s in slots:
			var sd := s as Dictionary
			if _stack_compatible(sd, item_id, variant, meta):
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
	if not can_add(item_id, qty, variant, meta):
		return {"ok": false, "reason": "pocket_full", "added": 0, "overflow": qty}

	var lim := _stack_limit(item_id)
	var dur := durability if durability >= 0 else _default_durability(item_id)
	var rem := qty
	var touched: Array[int] = []

	if lim > 1:
		for i in range(slots.size()):
			var sd := slots[i] as Dictionary
			if _stack_compatible(sd, item_id, variant, meta):
				var cur := int(sd.get("qty", 0))
				var add_here := mini(rem, lim - cur)
				if add_here > 0:
					var sp_m := IsleFoodEcologyScript.pop_fifo_fresh_meta(item_id, meta, rem, add_here, db)
					var dst_m: Dictionary = sd.get("meta", {}) as Dictionary if (sd.get("meta") is Dictionary) else {}
					sd["meta"] = IsleFoodEcologyScript.merge_fresh_meta(item_id, dst_m, cur, sp_m["taken_meta"] as Dictionary, add_here, db)
					meta = sp_m["remain_meta"] as Dictionary
					sd["qty"] = cur + add_here
					slots[i] = sd
					touched.append(i)
					rem -= add_here
					if rem <= 0:
						break

	while rem > 0:
		var empty_idx := -1
		for i in range(slots.size()):
			if (slots[i] as Dictionary).is_empty():
				empty_idx = i
				break
		if empty_idx < 0:
			break
		var add_here := mini(rem, lim)
		var sp_e := IsleFoodEcologyScript.pop_fifo_fresh_meta(item_id, meta, rem, add_here, db)
		meta = sp_e["remain_meta"] as Dictionary
		slots[empty_idx] = {
			"id": item_id,
			"qty": add_here,
			"durability": dur,
			"variant": variant,
			"meta": (sp_e["taken_meta"] as Dictionary).duplicate(true),
		}
		touched.append(empty_idx)
		rem -= add_here

	return {"ok": rem == 0, "added": qty - rem, "overflow": rem, "touched_slots": touched}


func remove_slot(idx: int, qty: int = 1) -> Dictionary:
	if idx < 0 or idx >= slots.size() or qty <= 0:
		return {"ok": false, "reason": "invalid_slot"}
	var sd := slots[idx] as Dictionary
	if sd.is_empty():
		return {"ok": false, "reason": "empty_slot"}
	var cur := int(sd.get("qty", 0))
	if cur < qty:
		return {"ok": false, "reason": "insufficient_qty"}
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


func has_items(req_map: Dictionary) -> bool:
	for k in req_map.keys():
		var need := int(req_map[k])
		if need > 0 and count_item(String(k)) < need:
			return false
	return true


func can_replace_items(consume_map: Dictionary, produce_list: Array, excluded := {}) -> bool:
	## Astra P1-2 atomic simulation: simulates ingredient consumption BEFORE placing outputs.
	var sim = get_script().new()
	sim.setup(db, capacity)
	sim.from_dict(to_dict())
	if not sim.consume_items(consume_map, excluded).get("ok", false):
		return false
	for p in produce_list:
		var pd := p as Dictionary
		var r: Dictionary = sim.add_item(
			String(pd.get("id", "")),
			int(pd.get("qty", 1)),
			int(pd.get("durability", -1)),
			String(pd.get("variant", "")),
			pd.get("meta", {}) as Dictionary
		)
		if not bool(r.get("ok", false)):
			return false
	return true


func consume_items(req_map: Dictionary, excluded := {}) -> Dictionary:
	var available := req_map.duplicate()
	for i in excluded:
		var item := get_slot(i)
		if not item.is_empty() and available.has(item.id):
			available[item.id] += item.qty
	if not has_items(available):
		return {"ok": false, "reason": "insufficient_materials"}
	for k in req_map.keys():
		var item_id := String(k)
		var rem := int(req_map[k])
		if rem <= 0:
			continue
		for i in range(slots.size() - 1, -1, -1):
			if excluded.has(i):
				continue
			var sd := slots[i] as Dictionary
			if String(sd.get("id", "")) == item_id:
				var cur := int(sd.get("qty", 0))
				var take := mini(cur, rem)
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


func swap_or_merge_slots(a: int, b: int) -> bool:
	if a < 0 or b < 0 or a >= slots.size() or b >= slots.size() or a == b:
		return false
	var sa := slots[a] as Dictionary
	var sb := slots[b] as Dictionary
	if not sa.is_empty() and not sb.is_empty():
		var aid := String(sa.get("id", ""))
		var lim := _stack_limit(aid)
		if lim > 1 and _stack_compatible(sb, aid, String(sa.get("variant", "")), sa.get("meta", {}) as Dictionary):
			var qa := int(sa.get("qty", 0))
			var qb := int(sb.get("qty", 0))
			var move := mini(qa, lim - qb)
			if move > 0:
				var ma: Dictionary = sa.get("meta", {}) as Dictionary if (sa.get("meta") is Dictionary) else {}
				var mb: Dictionary = sb.get("meta", {}) as Dictionary if (sb.get("meta") is Dictionary) else {}
				var sp_sw := IsleFoodEcologyScript.pop_fifo_fresh_meta(aid, ma, qa, move, db)
				sb["meta"] = IsleFoodEcologyScript.merge_fresh_meta(aid, mb, qb, sp_sw["taken_meta"] as Dictionary, move, db)
				sb["qty"] = qb + move
				slots[b] = sb
				if qa == move:
					slots[a] = {}
					if equipped_slot == a:
						equipped_slot = b
				else:
					sa["meta"] = (sp_sw["remain_meta"] as Dictionary).duplicate(true)
					sa["qty"] = qa - move
					slots[a] = sa
				return true
	slots[a] = sb
	slots[b] = sa
	if equipped_slot == a:
		equipped_slot = b
	elif equipped_slot == b:
		equipped_slot = a
	return true


func split_one(idx: int) -> Dictionary:
	if idx < 0 or idx >= slots.size():
		return {"ok": false, "reason": "invalid_slot"}
	var sd := slots[idx] as Dictionary
	if sd.is_empty() or int(sd.get("qty", 0)) <= 1:
		return {"ok": false, "reason": "cannot_split"}
	var empty_idx := -1
	for i in range(slots.size()):
		if (slots[i] as Dictionary).is_empty():
			empty_idx = i
			break
	if empty_idx < 0:
		return {"ok": false, "reason": "pocket_full"}
	var sp_cur := int(sd.get("qty", 0))
	var sp_iid := String(sd.get("id", ""))
	var sp_meta: Dictionary = sd.get("meta", {}) as Dictionary if (sd.get("meta") is Dictionary) else {}
	var sp_res := IsleFoodEcologyScript.pop_fifo_fresh_meta(sp_iid, sp_meta, sp_cur, 1, db)
	sd["qty"] = sp_cur - 1
	sd["meta"] = (sp_res["remain_meta"] as Dictionary).duplicate(true)
	slots[idx] = sd
	var single := sd.duplicate(true)
	single["qty"] = 1
	single["meta"] = (sp_res["taken_meta"] as Dictionary).duplicate(true)
	slots[empty_idx] = single
	return {"ok": true, "new_slot": empty_idx}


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

	slots.clear()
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
	var iid := String(sd.get("id", ""))
	var def := db.get_item(iid) if db != null else {}
	var val := int(def.get("bells_value", 0))
	if val <= 0:
		return {"ok": false, "reason": "not_bells_bag"}
	if wallet.pocket_bells + val > IsleWalletScript.POCKET_BELLS_CAP:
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


func from_dict(d: Dictionary) -> void:
	var cap := int(d.get("capacity", 20))
	capacity = cap if VALID_CAPACITIES.has(cap) else 20
	slots.clear()
	var src := d.get("slots", []) as Array
	for i in range(capacity):
		if i < src.size() and src[i] is Dictionary and not (src[i] as Dictionary).is_empty():
			var raw: Dictionary = src[i] as Dictionary
			var iid := String(raw.get("id", ""))
			if iid.is_empty() or (db != null and not db.has_item(iid)):
				slots.append({})
				continue
			var lim := _stack_limit(iid)
			var q := clampi(int(raw.get("qty", 1)), 1, lim)
			var max_d := _default_durability(iid)
			var dur := clampi(int(raw.get("durability", max_d)), 0, max_d) if max_d > 0 else 0
			var m_v: Variant = raw.get("meta", {})
			slots.append({
				"id": iid,
				"qty": q,
				"durability": dur,
				"variant": String(raw.get("variant", "")),
				"meta": (m_v as Dictionary).duplicate(true) if m_v is Dictionary else {},
			})
		else:
			slots.append({})
	equipped_slot = int(d.get("equipped_slot", -1))
	if equipped_slot < -1 or equipped_slot >= capacity or (equipped_slot >= 0 and (slots[equipped_slot] as Dictionary).is_empty()):
		equipped_slot = -1
	elif equipped_slot >= 0 and db != null and db.get_item_category(String((slots[equipped_slot] as Dictionary).get("id", ""))) != "tool":
		equipped_slot = -1


func validate_state() -> Array[String]:
	var errs: Array[String] = []
	if not VALID_CAPACITIES.has(capacity) or slots.size() != capacity:
		errs.append("invalid_pocket_capacity")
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
