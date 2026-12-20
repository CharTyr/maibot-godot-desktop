extends RefCounted
## One non-destructive strike per decision. The caller owns the world transaction.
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


static func tool_slot(k: Node, task: String) -> int:
	for i in k.pockets.capacity:
		var item: Dictionary = k.pockets.slots[i]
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
static func local_need(k: Node, task: String) -> bool:
	var missing := tool_slot(k, task) < 0
	var need_tool_id := SHOVEL if task == "hit_rock" else AXE
	if k.pockets.count_free_slots() < 3 + 1 + int(missing):
		return false
	if missing and (not k.villagers.cabin.stock.has(need_tool_id) or House.funds(k) < House.CASH_BUFFER + int(k.db.get_item(need_tool_id).buy_price)):
		return false
	var ren = k.home.renovation
	var ids := WOOD if task == "chop_tree" else MINERALS
	var total := 0
	var counts := {}
	for id in ids:
		counts[id] = int(ren.owned_building_materials.get(id, 0))
	for items in [k.pockets.slots, k.home.storage_items]:
		for item in items:
			if item.get("id") in ids and not House.Life.protected(item):
				counts[item.id] += int(item.qty)
	for id in ids:
		if ren.is_preparing():
			var required := int(ren.active_project.required_materials.get(id, 0))
			var supplied := int(ren.active_project.reserve_materials.get(id, 0)) + int(ren.get_pending_procurement_qty(id))
			if required > supplied + counts[id]:
				return true
		total += counts[id]
	return not ren.is_preparing() and total < 3


static func strike(k: Node, p: Dictionary, task: String, automatic: bool) -> Dictionary:
	if task != task_for(k, p):
		return {"ok": false, "reason": "target_changed"}
	var mining := task == "hit_rock"
	if mining and k.stamina.current > 0:
		return {"ok": false, "reason": "would_smash_rock"}
	if remaining(k, p.id, task) == 0:
		return {"ok": false, "reason": "rock_exhausted" if mining else "tree_wood_exhausted"}
	if automatic and (not k.hero_life.local(k) or not local_need(k, task) or (mining and remaining(k, p.id, task) < 8)):
		return {"ok": false, "reason": "plan_changed"}
	if k.trees.find_free_drop_cells(p.cx, p.cz, 1).is_empty():
		return {"ok": false, "reason": "surrounding_blocked"}
	var slot := tool_slot(k, task)
	var cost := 0
	if slot < 0 and automatic:
		var buy_tool_id := SHOVEL if mining else AXE
		var purchase: Dictionary = k.villagers.cabin.buy(k, buy_tool_id, k.villagers.cabin.stock.get(buy_tool_id, ""))
		if not purchase.ok:
			return purchase
		cost = purchase.price
		slot = tool_slot(k, task)
	if slot < 0:
		return {"ok": false, "reason": "need_shovel" if mining else "need_non_felling_axe"}
	var prev: int = k.pockets.equipped_slot
	if not k.pockets.equip_slot(slot):
		return {"ok": false, "reason": "tool_changed"}
	var hit: Dictionary
	if mining:
		hit = k.rocks_dig.hit_rock(p.id, k.tile_map, k.pockets, k.stamina, k.trees, k.wallet, k.db, k.nook_miles, Time.get_ticks_msec(), k.session.world_seed)
	else:
		hit = k.rocks_dig.chop_tree(p.id, k.tile_map, k.pockets, k.trees, k.db, k.nook_miles, k.session.world_seed)
	k.pockets.equip_slot(prev)
	if not hit.ok:
		return hit
	if hit.get("expired", false):
		return {"ok": false, "reason": "rock_exhausted"}
	var id: String = hit.item_id if mining else hit.wood_id
	var drop: Vector2i = hit.drop_cell
	if id.is_empty() or drop.x < 0:
		return {"ok": false, "reason": "drop_failed"}
	var picked: Dictionary = k.trees.pickup_at(drop.x, drop.y)
	if not picked.ok:
		return picked
	if picked.item_id != id or picked.qty != 1:
		return {"ok": false, "reason": "drop_changed"}
	var verb := "敲得" if mining else "采得"
	var details := {"pid": p.id, "item_id": id, "qty": 1, "tool": k.pockets.get_slot(slot).id}
	k.villagers.life.record(k, task, "%s%s ×1" % [verb, k.db.get_item_name(id)], details)
	k.villagers.life.effort(3)
	return {"ok": true, "task": task, "pid": p.id, "item_id": id, "qty": 1, "kept": 1,
		"remaining": remaining(k, p.id, task), "spent": cost, "verb": verb}
