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
	"vault_pole",
	"wand",
]

const RETIRED_TOOL_IDS: Array[String] = [
	"tool_slingshot",
	"tool_golden_slingshot",
	"tool_ladder",
]

var ring_slots: Array[String] = [] # 8 entries: item_id or ""
var _import_errors: Array[String] = []


func _init() -> void:
	reset_fresh(0)


func reset_fresh(_seed: int = 0) -> void:
	ring_slots.clear()
	for _i in range(RING_SIZE):
		ring_slots.append("")
	_import_errors.clear()


static func _tool_tier_rank(def: Dictionary) -> int:
	var tier := String(def.get("tier", "flimsy"))
	match tier:
		"golden": return 4
		"iron": return 3
		"standard", "stone": return 2
		_: return 1


func auto_fill_from_pockets(pockets: IslePocketsScript, db: IsleContentDBScript) -> void:
	## Populates ring slots with the best owned tool of each canonical ACNH kind,
	## automatically upgrading existing slots when a strictly higher tier is obtained!
	if pockets == null or db == null:
		return
	var present_kinds: Dictionary = {}
	var bound_ids: Dictionary = {}
	# 1. Upgrade already-bound owned tools in-place when pockets contain a strictly higher-rank tier of the same kind.
	for i in range(RING_SIZE):
		var iid := ring_slots[i]
		if iid.is_empty() or pockets.count_item(iid) <= 0:
			continue
		var def := db.get_item(iid)
		var k := String(def.get("tool_kind", ""))
		if not k.is_empty():
			var best_id := _find_best_owned_id_for_kind(pockets, db, k)
			if not best_id.is_empty() and best_id != iid and not bound_ids.has(best_id):
				var cur_rank := _tool_tier_rank(def)
				var best_rank := _tool_tier_rank(db.get_item(best_id))
				if best_rank > cur_rank:
					ring_slots[i] = best_id
					iid = best_id
			present_kinds[k] = true
		bound_ids[iid] = true
	# 2. Fill missing canonical tool kinds (including wand).
	for want_k in DEFAULT_KIND_ORDER:
		if present_kinds.has(want_k):
			continue
		var best_id := _find_best_owned_id_for_kind(pockets, db, want_k)
		if best_id.is_empty() or bound_ids.has(best_id):
			continue
		var empty_i := _find_empty_or_missing_ring_slot(pockets)
		if empty_i >= 0:
			ring_slots[empty_i] = best_id
			present_kinds[want_k] = true
			bound_ids[best_id] = true
	# 3. Fill any remaining free ring slots with other owned tools (e.g. seasonal tools).
	for s in pockets.slots:
		var sd := s as Dictionary
		if sd.is_empty():
			continue
		var iid := String(sd.get("id", ""))
		if iid.is_empty() or bound_ids.has(iid) or RETIRED_TOOL_IDS.has(iid):
			continue
		var def := db.get_item(iid)
		if String(def.get("category", "")) != "tool":
			continue
		var empty_i := _find_empty_or_missing_ring_slot(pockets)
		if empty_i < 0:
			break
		ring_slots[empty_i] = iid
		bound_ids[iid] = true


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
		var rank := _tool_tier_rank(def)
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
	if RETIRED_TOOL_IDS.has(item_id):
		return false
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


static func consume_equipped_durability(pockets: IslePocketsScript, db: IsleContentDBScript, _nook_miles: IsleNookMilesScript = null) -> Dictionary:
	## MaiValley Cozy Policy: ALL tools have NO durability and NEVER break!
	if pockets == null or db == null:
		return {"ok": false, "broke": false}
	var idx := pockets.equipped_slot
	if idx < 0 or idx >= pockets.slots.size():
		return {"ok": false, "broke": false}
	var sd := pockets.slots[idx] as Dictionary
	if sd.is_empty():
		return {"ok": false, "broke": false}
	var iid := String(sd.get("id", ""))
	return {"ok": true, "broke": false, "item_id": iid, "remaining": 0, "unbreakable": true}


func to_dict() -> Dictionary:
	return {"_v": 1, "ring_slots": ring_slots.duplicate()}


func from_dict(d: Dictionary) -> void:
	reset_fresh(0)
	if d.is_empty():
		return
	if not d.has("ring_slots"):
		return
	var arr_v: Variant = d["ring_slots"]
	if not (arr_v is Array):
		_import_errors.append("invalid_tool_ring_type")
		return
	var arr := arr_v as Array
	if arr.size() > RING_SIZE:
		_import_errors.append("invalid_tool_ring_size")
	for i in range(mini(RING_SIZE, arr.size())):
		var rv: Variant = arr[i]
		if not (rv is String):
			_import_errors.append("invalid_tool_ring_entry_%d" % i)
			ring_slots[i] = ""
			continue
		var rid := String(rv)
		ring_slots[i] = "" if RETIRED_TOOL_IDS.has(rid) else rid


func validate_state() -> Array[String]:
	var errs: Array[String] = _import_errors.duplicate()
	if ring_slots.size() != RING_SIZE:
		errs.append("invalid_tool_ring_size")
	return errs
