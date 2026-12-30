extends RefCounted
## One non-destructive strike per decision. The caller owns the world transaction.
const Quirks = preload("res://scripts/isle/agents/isle_personality_quirks.gd")
const House = preload("res://scripts/isle/agents/isle_housekeeping.gd")
const Trees = preload("res://scripts/isle/activities/isle_trees.gd")
const AXE := "tool_flimsy_axe"
const SHOVEL := "tool_flimsy_shovel"
const TASKS := ["chop_tree", "hit_rock"]
const WOOD := ["wood_normal", "wood_soft", "wood_hard"]
const MINERALS := ["stone", "clay", "iron_nugget", "gold_nugget"]


static func task_for(k: Node, p: Dictionary) -> String:
	if Trees.is_tree_kind(p.kind):
		return "chop_tree"
	if p.kind == "rock" and p.id != k.rocks_dig.money_rock_id and not p.get("money_rock", false):
		return "hit_rock"
	return ""


static func remaining(k: Node, pid: String, task: String) -> int:
	if task == "chop_tree":
		return maxi(0, 3 - int(k.rocks_dig.tree_chops_today.get(pid, 0)))
	return k.rocks_dig.remaining_rock_hits(pid)


static func _resident_pockets(k: Node, cid: String = "clover") -> Variant:
	var key := cid.strip_edges().to_lower()
	if key.is_empty():
		key = "clover"
	if k.has_method("get_resident_pockets"):
		return k.call("get_resident_pockets", key)
	return k.pockets if key == "clover" else null


static func _resident_wallet(k: Node, cid: String = "clover") -> Variant:
	var key := cid.strip_edges().to_lower()
	if key.is_empty():
		key = "clover"
	if k.has_method("get_resident_wallet"):
		return k.call("get_resident_wallet", key)
	return k.wallet if key == "clover" else null


static func _resident_stamina(k: Node, cid: String = "clover") -> Variant:
	var key := cid.strip_edges().to_lower()
	if key.is_empty():
		key = "clover"
	if k.has_method("get_resident_stamina"):
		return k.call("get_resident_stamina", key)
	return k.stamina if key == "clover" else null


static func _resident_body(k: Node, cid: String = "clover") -> Variant:
	var key := cid.strip_edges().to_lower()
	if key.is_empty():
		key = "clover"
	if k.has_method("get_resident_body"):
		return k.call("get_resident_body", key)
	return null


static func tool_slot(k: Node, task: String, cid: String = "clover") -> int:
	var pk: Variant = _resident_pockets(k, cid)
	if pk == null:
		return -1
	for i in pk.capacity:
		var item: Dictionary = pk.slots[i]
		if item.is_empty() or House.Life.protected(item):
			continue
		var data: Dictionary = k.db.get_item(item.id)
		var kind: String = data.get("tool_kind", "")
		if kind == "axe" and task == "chop_tree" and not data.get("tags", []).has("felling"):
			return i
		if kind == "shovel" and task == "hit_rock":
			return i
	return -1


# Keep a few supplies for everyday use, or gather towards an approved shortfall.
# No local deposits, orders, loans or construction.
static func local_need(k: Node, task: String, cid: String = "clover") -> bool:
	var key := cid.strip_edges().to_lower()
	if key.is_empty():
		key = "clover"
	var pk: Variant = _resident_pockets(k, key)
	var wl: Variant = _resident_wallet(k, key)
	if pk == null or wl == null:
		return false
	var missing := tool_slot(k, task, key) < 0
	var need_tool_id := SHOVEL if task == "hit_rock" else AXE
	if pk.count_free_slots() < 3 + 1 + int(missing):
		return false
	var avail_funds: int = int(wl.pocket_bells) + int(wl.abd_bells)
	if missing and (not k.villagers.cabin.stock.has(need_tool_id) or avail_funds < House.CASH_BUFFER + int(k.db.get_item(need_tool_id).buy_price)):
		return false
	# A hobby never triggers a tool purchase just to bypass a full material reserve.
	if not missing and Quirks.enjoys(Quirks.settings(k.villagers, key), task):
		return true
	var res_home: Variant = k.call("get_resident_home", key) if k.has_method("get_resident_home") else (k.home if key == "clover" else null)
	var ren: Variant = res_home.renovation if (res_home != null and res_home.get("renovation") != null) else (k.home.renovation if k.home != null else null)
	var ids := WOOD if task == "chop_tree" else MINERALS
	var total := 0
	var counts := {}
	for id in ids:
		counts[id] = int(ren.owned_building_materials.get(id, 0)) if (res_home != null and ren != null) else 0
	var sources := [pk.slots]
	if res_home != null:
		sources.append(res_home.storage_items)
	for items in sources:
		for item in items:
			if item.get("id") in ids and not House.Life.protected(item):
				counts[item.id] += int(item.qty)
	for id in ids:
		if res_home != null and ren != null and ren.is_preparing():
			var required := int(ren.active_project.required_materials.get(id, 0))
			var supplied := int(ren.active_project.reserve_materials.get(id, 0)) + int(ren.get_pending_procurement_qty(id))
			if required > supplied + counts[id]:
				return true
		total += counts[id]
	return (res_home == null or ren == null or not ren.is_preparing()) and total < 3


static func strike(k: Node, p: Dictionary, task: String, automatic: bool, cid: String = "clover") -> Dictionary:
	var key := cid.strip_edges().to_lower()
	if key.is_empty():
		key = "clover"
	var pk: Variant = _resident_pockets(k, key)
	var st: Variant = _resident_stamina(k, key)
	var wl: Variant = _resident_wallet(k, key)
	var bd: Variant = _resident_body(k, key)
	if pk == null or wl == null:
		return {"ok": false, "reason": "not_resident"}
	var is_money_rock: bool = (String(p.get("kind", "")) == "rock") and (String(p.get("id", "")) == String(k.rocks_dig.money_rock_id) or bool(p.get("money_rock", false)))
	if task == "hit_rock" and is_money_rock:
		if automatic:
			return {"ok": false, "reason": "money_rock_protected"}
	elif task != task_for(k, p):
		return {"ok": false, "reason": "target_changed"}
	var mining := task == "hit_rock"
	if mining and st != null and st.current > 0:
		return {"ok": false, "reason": "would_smash_rock"}
	if remaining(k, p.id, task) == 0:
		return {"ok": false, "reason": "rock_exhausted" if mining else "tree_wood_exhausted"}
	if automatic and (key != "clover" or not k.hero_life.local(k) or not local_need(k, task, key) or (mining and remaining(k, p.id, task) < 8)):
		return {"ok": false, "reason": "plan_changed"}
	if not is_money_rock and k.trees.find_free_drop_cells(p.cx, p.cz, 1).is_empty():
		return {"ok": false, "reason": "surrounding_blocked"}
	var slot := tool_slot(k, task, key)
	var cost := 0
	if slot < 0 and automatic:
		var buy_tool_id := SHOVEL if mining else AXE
		var purchase: Dictionary = k.villagers.cabin.buy(k, buy_tool_id, k.villagers.cabin.stock.get(buy_tool_id, ""), false, false, key, pk, wl)
		if not purchase.ok:
			return purchase
		cost = purchase.price
		slot = tool_slot(k, task, key)
	if slot < 0:
		return {"ok": false, "reason": "need_shovel" if mining else "need_non_felling_axe"}
	var tool_id := String(pk.get_slot(slot).get("id", ""))
	var prev: int = pk.equipped_slot
	if not pk.equip_slot(slot):
		return {"ok": false, "reason": "tool_changed"}
	var miles: Variant = k.nook_miles if key == "clover" else null
	var hit: Dictionary
	if mining:
		hit = k.rocks_dig.hit_rock(p.id, k.tile_map, pk, st, k.trees, wl, k.db, miles, Time.get_ticks_msec(), k.session.world_seed)
	else:
		hit = k.rocks_dig.chop_tree(p.id, k.tile_map, pk, k.trees, k.db, miles, k.session.world_seed)
	pk.equip_slot(prev)
	if not hit.ok:
		return hit
	if hit.get("expired", false):
		return {"ok": false, "reason": "rock_exhausted"}
	if mining and bool(hit.get("is_money_rock", false)):
		var bells_amt := int(hit.get("bells", 0))
		var drop_m: Vector2i = hit.get("drop_cell", Vector2i(-1, -1)) as Vector2i
		if drop_m.x >= 0:
			var picked_m: Dictionary = k.trees.pickup_at(drop_m.x, drop_m.y, pk, wl, key)
			if not bool(picked_m.get("ok", false)):
				return picked_m
		k.villagers.life.record(k, task, "敲出 %d G" % bells_amt, {"pid": p.id, "bells": bells_amt, "is_money_rock": true, "tool": tool_id}, [key])
		if key == "clover":
			k.villagers.life.effort(3)
		elif bd != null:
			bd.effort(3)
		return {
			"ok": true,
			"actor_cid": key,
			"task": task,
			"pid": p.id,
			"is_money_rock": true,
			"bells": bells_amt,
			"item_id": "bells_bag_1000",
			"qty": 1,
			"kept": 1,
			"remaining": remaining(k, p.id, task),
			"spent": cost,
			"verb": "敲得",
		}
	var id: String = hit.item_id if mining else hit.wood_id
	var drop: Vector2i = hit.drop_cell
	if id.is_empty() or drop.x < 0:
		return {"ok": false, "reason": "drop_failed"}
	var picked: Dictionary = k.trees.pickup_at(drop.x, drop.y, pk, wl, key)
	if not picked.ok:
		return picked
	if picked.item_id != id or picked.qty != 1:
		return {"ok": false, "reason": "drop_changed"}
	var verb := "敲得" if mining else "采得"
	var details := {"pid": p.id, "item_id": id, "qty": 1, "tool": tool_id}
	k.villagers.life.record(k, task, "%s%s ×1" % [verb, k.db.get_item_name(id)], details, [key])
	if key == "clover":
		k.villagers.life.effort(3)
	elif bd != null:
		bd.effort(3)
	return {"ok": true, "actor_cid": key, "task": task, "pid": p.id, "item_id": id, "qty": 1, "kept": 1,
		"remaining": remaining(k, p.id, task), "spent": cost, "verb": verb}
