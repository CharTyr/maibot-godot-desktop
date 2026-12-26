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


func available(id: String) -> int:
	var total := 0
	for i in pockets.slots.size():
		var entry := pockets.peek_slot(i)
		if i != pockets.equipped_slot and _usable(entry, id):
			total += int(entry.qty)
	for entry in home.storage_items:
		if _usable(entry, id):
			total += int(entry.qty)
	return total


func consume_build_materials(costs: Dictionary, returns: Array = []) -> Dictionary:
	for id: String in costs:
		if costs[id] <= 0:
			continue
		var missing := int(costs[id]) - available(id)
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
			slot.qty -= take
			if slot.qty == 0:
				home.storage_items.remove_at(i)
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
			pockets.slots.assign(bag_backup)
			home.storage_items.assign(storage_backup)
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
	for slot in home.storage_items:
		if not slot.get("locked", false) and slot.get("id") == id and slot.get("variant", "") == variant and slot.get("meta", {}) == meta and pockets.db.get_stack_limit(id) > 1:
			slot.qty += qty
			return true
	if home.storage_items.size() >= home.get_storage_capacity():
		return false
	home.storage_items.append({"id": id, "qty": qty, "variant": variant, "meta": meta.duplicate(true), "durability": durability})
	return true
