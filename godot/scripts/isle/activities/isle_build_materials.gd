extends RefCounted
class_name IsleBuildMaterials
## Signed quantities: positive consumes, negative returns. Receipts are session-only.
const Pockets = preload("res://scripts/isle/player/isle_pockets.gd")
const Home = preload("res://scripts/isle/facilities/isle_home.gd")

var pockets: Pockets
var home: Home


func _init(bag: Pockets, house: Home) -> void:
	pockets = bag
	home = house


static func _usable(entry: Dictionary, id: String) -> bool:
	# A later erase has no receipt, so only fully recyclable stock can fund construction.
	var meta: Dictionary = entry.get("meta", {})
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


func available(id: String) -> int:
	var cost := {id: 1}
	return count_available(pockets.slots, cost, pockets.equipped_slot)[id] + count_available(home.storage_items, cost)[id]


func consume_build_materials(costs: Dictionary, returns: Array = []) -> Dictionary:
	# Recheck both sources at payment time, independently of the toolbar.
	var bag := count_available(pockets.slots, costs, pockets.equipped_slot)
	var store := count_available(home.storage_items, costs)
	for id: String in bag:
		var missing := int(costs[id]) - int(bag[id]) - int(store[id])
		if missing > 0:
			return {"ok": false, "reason": "missing_material", "item": id, "missing": missing}
	var receipt := []
	var bag_backup := pockets.slots.duplicate(true) if not returns.is_empty() or _has_refund(costs) else []
	var storage_backup := home.storage_items.duplicate(true) if not bag_backup.is_empty() else []
	for id: String in costs:
		var left := int(costs[id])
		if left <= 0:
			continue
		for i in range(pockets.slots.size()):
			var slot := pockets.peek_slot(i)
			if i == pockets.equipped_slot or not _usable(slot, id):
				continue
			var take := mini(left, int(slot.qty))
			receipt.append({"storage": false, "entry": pockets.remove_slot(i, take).removed})
			left -= take
			if left == 0:
				break
		for i in range(home.storage_items.size() - 1, -1, -1):
			if left == 0:
				break
			var slot := home.storage_items[i]
			if not _usable(slot, id):
				continue
			var take := mini(left, int(slot.qty))
			var part := slot.duplicate(true)
			part.qty = take
			receipt.append({"storage": true, "entry": part})
			var entries := home.edit_storage()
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
			if not _give(source.entry, take, source.storage):
				break
			left -= take
		if left > 0 and (not returns.is_empty() or not _give({"id": id}, left, false)):
			pockets.edit_slots().assign(bag_backup)
			home.edit_storage().assign(storage_backup)
			return {"ok": false, "reason": "storage_full"}
	return {"ok": true, "receipt": receipt}


func _has_refund(costs: Dictionary) -> bool:
	for amount in costs.values():
		if amount < 0:
			return true
	return false


func _give(entry: Dictionary, qty: int, storage: bool) -> bool:
	var id := String(entry.id)
	var variant := String(entry.get("variant", ""))
	var meta: Dictionary = entry.get("meta", {})
	var durability := int(entry.get("durability", 0))
	if not storage and pockets.can_add(id, qty, variant, meta) and pockets.add_item(id, qty, durability, variant, meta).ok:
		return true
	for i in home.storage_items.size():
		var slot := home.storage_items[i]
		if not slot.get("locked", false) and slot.get("id") == id and slot.get("variant", "") == variant and slot.get("meta", {}) == meta and pockets.db.get_stack_limit(id) > 1:
			home.edit_storage()[i].qty += qty
			return true
	if home.storage_items.size() >= home.get_storage_capacity():
		if storage and pockets.can_add(id, qty, variant, meta) and pockets.add_item(id, qty, durability, variant, meta).ok:
			return true
		return false
	home.edit_storage().append({"id": id, "qty": qty, "variant": variant, "meta": meta.duplicate(true), "durability": durability})
	return true
