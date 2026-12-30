extends RefCounted
class_name IsleBuildMaterials
## Signed quantities: positive consumes, negative returns. Receipts are session-only.
## Supports either a single IsleHome or an Array of shared IsleHome instances (Phase 2B),
## drawing from current resident pockets first and then across shared homestead storages in order.
const Pockets = preload("res://scripts/isle/player/isle_pockets.gd")
const Home = preload("res://scripts/isle/facilities/isle_home.gd")
const HomesteadStorage = preload("res://scripts/isle/facilities/isle_homestead_storage.gd")

var pockets: Pockets
var home: Home
var homes: Array = []


func _init(bag: Pockets, house_or_homes: Variant = null) -> void:
	pockets = bag
	homes = HomesteadStorage.normalize_homes_arg(house_or_homes)
	home = (homes[0] as Home) if not homes.is_empty() else null


static func _usable(entry: Dictionary, id: String) -> bool:
	# A later erase has no receipt, so only fully recyclable stock can fund construction.
	var meta: Dictionary = entry.get("meta", {}) if (entry.get("meta") is Dictionary) else {}
	return entry.get("id") == id and not Pockets.is_slot_dict_locked(entry) and not entry.get("locked", false) and not meta.get("harbor_gift", false) and meta.get("sell_price_override", -1) != 0


static func count_available(items: Array, costs: Dictionary, equipped := -1) -> Dictionary:
	var totals := {}
	for id: String in costs:
		if costs[id] > 0:
			totals[id] = 0
	if totals.is_empty():
		return totals
	for i in items.size():
		var entry: Dictionary = items[i]
		var id: String = entry.get("id", "")
		if i != equipped and totals.has(id) and _usable(entry, id):
			totals[id] += int(entry.qty)
	return totals


static func count_available_homes(house_or_homes: Variant, costs: Dictionary) -> Dictionary:
	var totals := {}
	for id: String in costs:
		if costs[id] > 0:
			totals[id] = 0
	if totals.is_empty():
		return totals
	for h_v in HomesteadStorage.normalize_homes_arg(house_or_homes):
		var h := h_v as Home
		if h == null:
			continue
		var part := count_available(h.storage_items, costs)
		for id: String in totals:
			totals[id] = int(totals[id]) + int(part.get(id, 0))
	return totals


func available(id: String) -> int:
	var cost := {id: 1}
	var bag_n := int(count_available(pockets.slots, cost, pockets.equipped_slot).get(id, 0)) if pockets != null else 0
	var store_n := int(count_available_homes(homes, cost).get(id, 0))
	return bag_n + store_n


func consume_build_materials(costs: Dictionary, returns: Array = []) -> Dictionary:
	# Recheck pockets and all shared storages at payment time, independently of the toolbar.
	var bag := count_available(pockets.slots, costs, pockets.equipped_slot) if pockets != null else {}
	var store := count_available_homes(homes, costs)
	for id: String in bag:
		var missing := int(costs[id]) - int(bag[id]) - int(store.get(id, 0))
		if missing > 0:
			return {"ok": false, "reason": "missing_material", "item": id, "missing": missing}
	var receipt := []
	var need_backup := (not returns.is_empty()) or _has_refund(costs)
	var bag_backup := pockets.slots.duplicate(true) if (need_backup and pockets != null) else []
	var storage_backups: Array = []
	if need_backup:
		for h_v in homes:
			var h_b := h_v as Home
			storage_backups.append(h_b.storage_items.duplicate(true) if h_b != null else [])

	for id: String in costs:
		var left := int(costs[id])
		if left <= 0:
			continue
		if pockets != null:
			for i in range(pockets.slots.size()):
				var slot := pockets.peek_slot(i)
				if i == pockets.equipped_slot or not _usable(slot, id):
					continue
				var take := mini(left, int(slot.qty))
				receipt.append({"storage": false, "entry": pockets.remove_slot(i, take).removed})
				left -= take
				if left == 0:
					break
		for h_v in homes:
			if left == 0:
				break
			var h_c := h_v as Home
			if h_c == null:
				continue
			for i in range(h_c.storage_items.size() - 1, -1, -1):
				if left == 0:
					break
				var slot := h_c.storage_items[i]
				if not _usable(slot, id):
					continue
				var take := mini(left, int(slot.qty))
				var part := slot.duplicate(true)
				part.qty = take
				receipt.append({"storage": true, "home_id": h_c.bound_home_id, "entry": part})
				var entries := h_c.edit_storage()
				slot.qty -= take
				if slot.qty == 0:
					entries.remove_at(i)
				left -= take

	for id: String in costs:
		var left := -int(costs[id])
		if left <= 0:
			continue
		for source: Dictionary in returns:
			if source.entry.id != id or left <= 0:
				continue
			var take := mini(left, int(source.entry.qty))
			if not _give(source.entry, take, bool(source.get("storage", false)), String(source.get("home_id", ""))):
				break
			left -= take
		if left > 0 and (not returns.is_empty() or not _give({"id": id}, left, false, "")):
			if pockets != null:
				pockets.edit_slots().assign(bag_backup)
			for hi in range(homes.size()):
				var h_r := homes[hi] as Home
				if h_r != null and hi < storage_backups.size():
					h_r.edit_storage().assign(storage_backups[hi] as Array)
			return {"ok": false, "reason": "storage_full"}
	return {"ok": true, "receipt": receipt}


func _has_refund(costs: Dictionary) -> bool:
	for amount in costs.values():
		if amount < 0:
			return true
	return false


func _ordered_refund_homes(preferred_home_id: String) -> Array:
	var dests := HomesteadStorage._eligible_storage_deposit_homes(homes)
	if dests.is_empty():
		dests = homes.duplicate()
	if preferred_home_id.is_empty():
		return dests
	var ordered: Array = []
	for h_v in dests:
		var h := h_v as Home
		if h != null and h.bound_home_id == preferred_home_id:
			ordered.append(h)
	for h_v in dests:
		if not ordered.has(h_v):
			ordered.append(h_v)
	return ordered


func _give(entry: Dictionary, qty: int, storage: bool, preferred_home_id: String = "") -> bool:
	var id := String(entry.id)
	var variant := String(entry.get("variant", ""))
	var raw_meta: Dictionary = entry.get("meta", {}) if (entry.get("meta") is Dictionary) else {}
	var pocket_meta := Pockets.strip_depositor_meta(raw_meta)
	var durability := int(entry.get("durability", 0))
	if not storage and pockets != null and pockets.can_add(id, qty, variant, pocket_meta) and pockets.add_item(id, qty, durability, variant, pocket_meta).ok:
		return true
	var ordered_homes := _ordered_refund_homes(preferred_home_id)
	for h_v in ordered_homes:
		var h_m := h_v as Home
		if h_m == null:
			continue
		for i in h_m.storage_items.size():
			var slot := h_m.storage_items[i]
			if not slot.get("locked", false) and slot.get("id") == id and slot.get("variant", "") == variant and slot.get("meta", {}) == raw_meta and pockets != null and pockets.db.get_stack_limit(id) > 1:
				h_m.edit_storage()[i].qty += qty
				return true
	for h_v in ordered_homes:
		var h_a := h_v as Home
		if h_a == null:
			continue
		if h_a.storage_items.size() < h_a.get_storage_capacity():
			h_a.edit_storage().append({"id": id, "qty": qty, "variant": variant, "meta": raw_meta.duplicate(true), "durability": durability})
			return true
	if storage and pockets != null and pockets.can_add(id, qty, variant, pocket_meta) and pockets.add_item(id, qty, durability, variant, pocket_meta).ok:
		return true
	return false
