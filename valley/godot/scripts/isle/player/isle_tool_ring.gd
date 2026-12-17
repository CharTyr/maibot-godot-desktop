extends RefCounted
class_name IsleToolRing
## ACNH 8-slot Favorites Tool Ring + exact effective-action tool durability engine.
## Stores preferred item_ids per ring slot so sorting or replacing tools keeps bindings valid.

const IslePocketsScript = preload("res://scripts/isle/player/isle_pockets.gd")
const IsleContentDBScript = preload("res://scripts/isle/core/isle_content_db.gd")
const IsleNookMilesScript = preload("res://scripts/isle/meta/isle_nook_miles.gd")

const RING_SIZE: int = 8

const DEFAULT_KIND_ORDER: Array[String] = [
	"rod",
	"net",
	"axe",
	"shovel",
	"watering_can",
	"slingshot",
	"vault_pole",
	"ladder",
]

var ring_slots: Array[String] = [] # 8 entries: item_id or ""


func _init() -> void:
	reset_fresh(0)


func reset_fresh(_seed: int = 0) -> void:
	ring_slots.clear()
	for _i in range(RING_SIZE):
		ring_slots.append("")


func auto_fill_from_pockets(pockets: IslePocketsScript, db: IsleContentDBScript) -> void:
	## Populates empty ring slots with the best owned tool of each canonical ACNH kind.
	if pockets == null or db == null:
		return
	var present_kinds: Dictionary = {}
	for iid in ring_slots:
		if not iid.is_empty() and pockets.count_item(iid) > 0:
			var k := String(db.get_item(iid).get("tool_kind", ""))
			if not k.is_empty():
				present_kinds[k] = true
	for want_k in DEFAULT_KIND_ORDER:
		if present_kinds.has(want_k):
			continue
		var best_id := _find_best_owned_id_for_kind(pockets, db, want_k)
		if best_id.is_empty():
			continue
		var empty_i := _find_empty_or_missing_ring_slot(pockets)
		if empty_i >= 0:
			ring_slots[empty_i] = best_id
			present_kinds[want_k] = true


func _find_best_owned_id_for_kind(pockets: IslePocketsScript, db: IsleContentDBScript, kind: String) -> String:
	var best_id := ""
	var best_rank := -1
	for s in pockets.slots:
		var sd := s as Dictionary
		if sd.is_empty():
			continue
		var iid := String(sd.get("id", ""))
		var def := db.get_item(iid)
		if String(def.get("tool_kind", "")) != kind:
			continue
		var tier := String(def.get("tier", "flimsy"))
		var rank := 3 if tier == "golden" else (2 if tier in ["standard", "iron", "stone"] else 1)
		if rank > best_rank:
			best_rank = rank
			best_id = iid
	return best_id


func _find_empty_or_missing_ring_slot(pockets: IslePocketsScript) -> int:
	for i in range(RING_SIZE):
		if ring_slots[i].is_empty():
			return i
	for i in range(RING_SIZE):
		if pockets.count_item(ring_slots[i]) <= 0:
			return i
	return -1


func bind_ring_slot(ring_idx: int, item_id: String, db: IsleContentDBScript) -> bool:
	if ring_idx < 0 or ring_idx >= RING_SIZE:
		return false
	if item_id.is_empty():
		ring_slots[ring_idx] = ""
		return true
	if db != null and String(db.get_item(item_id).get("category", "")) != "tool":
		return false
	# Remove duplicate binding on another slot so each tool appears once
	for i in range(RING_SIZE):
		if i != ring_idx and ring_slots[i] == item_id:
			ring_slots[i] = ""
	ring_slots[ring_idx] = item_id
	return true


func resolve_pocket_slot_for_ring(ring_idx: int, pockets: IslePocketsScript) -> int:
	if ring_idx < 0 or ring_idx >= RING_SIZE or pockets == null:
		return -1
	var target_id := ring_slots[ring_idx]
	if target_id.is_empty():
		return -1
	# Prefer currently equipped slot if it matches
	if pockets.equipped_slot >= 0 and pockets.equipped_slot < pockets.slots.size():
		var eq := pockets.slots[pockets.equipped_slot] as Dictionary
		if String(eq.get("id", "")) == target_id:
			return pockets.equipped_slot
	for i in range(pockets.slots.size()):
		var sd := pockets.slots[i] as Dictionary
		if String(sd.get("id", "")) == target_id:
			return i
	return -1


func equip_from_ring(ring_idx: int, pockets: IslePocketsScript) -> Dictionary:
	var pslot := resolve_pocket_slot_for_ring(ring_idx, pockets)
	if pslot < 0:
		return {"ok": false, "reason": "tool_not_in_pockets"}
	if pockets.equipped_slot == pslot:
		pockets.unequip()
		return {"ok": true, "unequipped": true, "slot": -1}
	pockets.equip_slot(pslot)
	return {"ok": true, "unequipped": false, "slot": pslot, "item_id": ring_slots[ring_idx]}


func cycle_tool(pockets: IslePocketsScript, dir: int = 1) -> Dictionary:
	if pockets == null:
		return {"ok": false, "reason": "no_pockets"}
	var valid_indices: Array[int] = []
	for i in range(RING_SIZE):
		if resolve_pocket_slot_for_ring(i, pockets) >= 0:
			valid_indices.append(i)
	if valid_indices.is_empty():
		return {"ok": false, "reason": "no_tools"}
	var cur_id := String(pockets.get_equipped_item().get("id", ""))
	var cur_pos := -1
	for k in range(valid_indices.size()):
		if ring_slots[valid_indices[k]] == cur_id:
			cur_pos = k
			break
	var next_pos := posmod(cur_pos + (1 if dir >= 0 else -1), valid_indices.size()) if cur_pos >= 0 else 0
	return equip_from_ring(valid_indices[next_pos], pockets)


static func get_equipped_tool_info(pockets: IslePocketsScript, db: IsleContentDBScript) -> Dictionary:
	if pockets == null or db == null:
		return {}
	var eq := pockets.get_equipped_item()
	if eq.is_empty():
		return {}
	var iid := String(eq.get("id", ""))
	var def := db.get_item(iid)
	if String(def.get("category", "")) != "tool":
		return {}
	return {
		"slot": pockets.equipped_slot,
		"item_id": iid,
		"tool_kind": String(def.get("tool_kind", "")),
		"tier": String(def.get("tier", "flimsy")),
		"durability": int(eq.get("durability", 0)),
		"durability_max": int(def.get("durability_max", 0)),
		"felling": (def.get("tags", []) as Array).has("felling"),
	}


static func consume_equipped_durability(pockets: IslePocketsScript, db: IsleContentDBScript, nook_miles: IsleNookMilesScript = null) -> Dictionary:
	## Decrements durability by 1 ONLY on effective ACNH actions; unbreakable tools (durability_max == 0) never break!
	if pockets == null or db == null:
		return {"ok": false, "broke": false}
	var idx := pockets.equipped_slot
	if idx < 0 or idx >= pockets.slots.size():
		return {"ok": false, "broke": false}
	var sd := pockets.slots[idx] as Dictionary
	if sd.is_empty():
		return {"ok": false, "broke": false}
	var iid := String(sd.get("id", ""))
	var dmax := db.get_durability_max(iid)
	if dmax <= 0:
		return {"ok": true, "broke": false, "item_id": iid, "remaining": 0, "unbreakable": true}
	var cur := int(sd.get("durability", dmax))
	cur -= 1
	if cur <= 0:
		pockets.remove_slot(idx, 1)
		if nook_miles != null:
			nook_miles.record_stat("tools_broken", 1)
		return {"ok": true, "broke": true, "item_id": iid, "remaining": 0}
	sd["durability"] = cur
	pockets.slots[idx] = sd
	return {"ok": true, "broke": false, "item_id": iid, "remaining": cur}


func to_dict() -> Dictionary:
	return {"_v": 1, "ring_slots": ring_slots.duplicate()}


func from_dict(d: Dictionary) -> void:
	reset_fresh(0)
	var arr := d.get("ring_slots", []) as Array
	for i in range(mini(RING_SIZE, arr.size())):
		ring_slots[i] = String(arr[i])


func validate_state() -> Array[String]:
	var errs: Array[String] = []
	if ring_slots.size() != RING_SIZE:
		errs.append("invalid_tool_ring_size")
	return errs
