extends RefCounted
## Validate a full batch against a scratch map. Only commit_op callers apply
## the resulting inventory debits and placement delta to the live island.

const Yard = preload("res://scripts/isle/world/isle_personal_yard.gd")
const Map = Yard.Map
const Nav = preload("res://scripts/isle/world/isle_tile_nav.gd")
const Life = preload("res://scripts/isle/social/isle_daily_life.gd")
const Layout = preload("res://scripts/isle/world/isle_room_layout.gd")
const Specs = preload("res://scripts/isle/world/isle_interior_specs.gd")
const Farming = preload("res://scripts/isle/activities/isle_farming.gd")
const HouseBlueprint = preload("res://scripts/isle/facilities/isle_house_blueprint.gd")
const OWNERS := {"clover": "hero", "starter_uchi": "partner"}
## Persisted undo buffer for a discarded yard draft (kept in tile_map.landmarks, i.e. inside the save).
const DISMISSED_LANDMARK := "yard_drafts_dismissed"
## A buffer older than this is treated as gone, so an abandoned draft never resurfaces weeks later.
const DISMISSED_MAX_AGE_SEC := 86400


static func fail(reason: String) -> Dictionary:
	return {"ok": false, "reason": reason}


static func busy(k) -> bool:
	return k.terraforming.helmet_on or k.is_building_place_mode() or (k.ui_root != null and k.ui_root.is_modal_open("outdoor_decor_ui"))


static func locked(p: Dictionary) -> bool:
	return p.get("locked", false) or Life.protected(p)


static func observe(tm: Map, homes_store: Variant = null) -> Dictionary:
	var yards := Yard.derive(tm, homes_store)
	var out := {}
	for who in yards:
		var y: Dictionary = yards[who]
		var r: Rect2i = y.bounds
		var data := {"bounds": [r.position.x, r.position.y, r.size.x, r.size.y], "cells_count": y.cells.size(), "items": []}
		for p in tm.placements.values():
			if Yard.contains(y.cells, Yard.rect(p)):
				var row := {"uid": p.id, "kind": p.kind, "item": p.get("item_id", ""), "cx": p.cx, "cz": p.cz, "rot": p.get("rot", 0), "locked": locked(p)}
				for key in ["host_pid", "surface_slot"]:
					if p.get("meta", {}).has(key):
						row[key] = p.meta[key]
				data.items.append(row)
		var draft: Dictionary = tm.landmarks.get("yard_drafts", {}).get(who, {})
		if not draft.is_empty():
			data.draft = draft.duplicate(true)
		out[who] = data
	return out


static func inventory(k, cid: String, source: String) -> Array:
	if cid == "clover":
		return k.home.storage_items if source == "storage" else k.pockets.slots
	if source == "pocket":
		var pk: Variant = k.call("get_resident_pockets", cid) if k.has_method("get_resident_pockets") else null
		if pk != null:
			return pk.slots
		return k.villagers.roster[cid].inventory
	var stock: Dictionary = k.villagers.cabin.warehouse
	return stock.keys().map(func(uid): return {"id": stock[uid], "uid": uid, "qty": 1})


static func reserve(k, cid: String, op: Dictionary, debits: Dictionary) -> Dictionary:
	var src = op.get("source", "pocket")
	if src not in ["pocket", "storage"] or not k.resident_gateway._is_int_like(op.get("slot")):
		return fail("invalid_source")
	var slots := inventory(k, cid, src)
	var i := int(op.slot)
	if i < 0 or i >= slots.size() or not slots[i] is Dictionary or slots[i].is_empty():
		return fail("item_changed")
	var it: Dictionary = slots[i]
	var pk_r: Variant = null
	if src == "pocket":
		pk_r = k.call("get_resident_pockets", cid) if k.has_method("get_resident_pockets") else (k.pockets if cid == "clover" else null)
	if locked(it) or (pk_r != null and pk_r.is_slot_protected(i)):
		return fail("item_locked")
	var req_it: Variant = op.get("item")
	var id_match: bool = (req_it is String and String(req_it) == String(it.get("id", "")))
	var dict_match: bool = false
	if req_it is Dictionary:
		var req_d := req_it as Dictionary
		dict_match = (req_d == it or JSON.parse_string(JSON.stringify(req_d)) == JSON.parse_string(JSON.stringify(it)))
	if not id_match and not dict_match:
		return fail("item_changed")
	var key := "%s:%d" % [src, i]
	var n := int(debits.get(key, {}).get("qty", 0)) + 1
	if n > int(it.get("qty", 1)):
		return fail("item_changed")
	debits[key] = {"source": src, "slot": i, "qty": n, "item": it.duplicate(true)}
	return {"ok": true, "item": it}


static func debit(k, cid: String, debits: Dictionary) -> bool:
	# Compact arrays must be debited from the end, independent of draft order.
	var rows := debits.values()
	rows.sort_custom(func(a, b): return a.slot > b.slot)
	for d in rows:
		if d.source == "pocket":
			var pk_d: Variant = k.call("get_resident_pockets", cid) if k.has_method("get_resident_pockets") else (k.pockets if cid == "clover" else null)
			if pk_d != null:
				if not pk_d.remove_slot(d.slot, d.qty).ok:
					return false
				continue
		if cid == "starter_uchi" and d.source == "storage":
			if not k.villagers.cabin.warehouse.erase(d.item.uid):
				return false
		else:
			var slots: Array = k.home.edit_storage() if cid == "clover" else inventory(k, cid, d.source)
			var left := int(d.item.get("qty", 1)) - int(d.qty)
			if left == 0:
				slots.remove_at(d.slot)
			else:
				slots[d.slot].qty = left
	return true


static func give_back(k, cid: String, it: Dictionary) -> bool:
	if cid == "starter_uchi":
		return k.villagers.add_item_to_villager_inventory(cid, it.id, false, it.variant, it.meta).ok
	if k.pockets.can_add(it.id, 1, it.variant, it.meta):
		return k.pockets.add_item(it.id, 1, -1, it.variant, it.meta).ok
	if k.home.get_storage_used_count() >= k.home.get_storage_capacity():
		return false
	k.home.edit_storage().append(it)
	return true


static func decor(k, iid: String) -> bool:
	var d: Dictionary = k.db.get_item(iid)
	return d.get("category") in ["furniture", "fence"] and not d.has("infra_kind") and not iid.begins_with("furn_bridge_") and not iid.begins_with("furn_incline_")


static func actor_overlap(k, area: Rect2i) -> bool:
	if not k.is_interior_active() and area.has_point(k.get_player_cell()):
		return true
	if k.world_props != null:
		for c in k.world_props.get_occupied_npc_cells():
			if area.has_point(c):
				return true
	if k.has_method("is_home_multiplayer") and bool(k.call("is_home_multiplayer")) and k.harbor_peers != null:
		for peer in k.harbor_peers._peers.values():
			if String(peer.get("zone", "outdoors")) == "outdoors":
				if area.has_point(Vector2i(roundi(float(peer.get("cx", -999))), roundi(float(peer.get("cz", -999))))):
					return true
	return false


static func _host_home_mp(k) -> bool:
	return k.has_method("is_home_multiplayer") and bool(k.call("is_home_multiplayer")) and k.home_visit != null and k.home_visit.ops != null


static func attach(k, tm: Map, cells: Dictionary, p: Dictionary, op: Dictionary) -> Dictionary:
	var host: Dictionary = tm.placements.get(op.host_pid, {})
	if host.is_empty() or not Yard.contains(cells, Yard.rect(host)) or Yard.cell(host) != Yard.cell(p):
		return fail("outside_personal_yard")
	if locked(host):
		return fail("item_locked")
	var cat = k.game.catalog if k.game != null else null
	var fp := Yard.Trees.compute_outdoor_tile_footprint(host.item_id, k.db, 0)
	var cols := mini(2, fp.x)
	var rows := mini(2, fp.y)
	if not k.resident_gateway._is_int_like(op.get("surface_slot", 0)):
		return fail("invalid_surface_slot")
	var slot := int(op.get("surface_slot", 0))
	if slot < 0 or slot >= cols * rows:
		return fail("invalid_surface_slot")
	for sub in Yard.children(tm, host.id):
		if int(sub.meta.surface_slot) == slot:
			return fail("item_locked" if locked(sub) else "surface_occupied")
	var snap := Yard.Trees.Layout.snap(tm, k.db, cat, p.item_id, Yard.cell(host), p.id, slot)
	if snap.get("host_pid") != host.id:
		return fail("invalid_host")
	p.meta.merge(snap, true)
	p.blocking = false
	p.w = 1
	p.h = 1
	return {"ok": true}


static func plan(k, cid: String, ops: Array, draft := false) -> Dictionary:
	if not OWNERS.has(cid) or ops.is_empty() or ops.size() > 24:
		return fail("invalid_params")
	var live: Map = k.tile_map
	if live.write_fence or live.is_harbor_bay() or k.is_away_from_main_island():
		return fail("read_only_session")
	var who: String = OWNERS[cid]
	var yards := Yard.derive(live, k.get("homes"))
	var cells: Dictionary = yards[who].cells
	var tm := Map.new()
	tm.import_state(live.export_state())
	var changes := {"ok": true, "remove": [], "add": [], "debits": {}, "stow": [], "uid": ""}
	var groups := {}
	# Vacate all moving groups first so two furniture pieces can swap places.
	for op in ops:
		if not op is Dictionary or op.get("room", "yard:" + who) != "yard:" + who:
			return fail("outside_personal_yard")
		if op.get("kind") not in ["place", "move", "stow", "plant"] or (draft and op.kind not in ["place", "move"]):
			return fail("invalid_params")
		if op.kind not in ["move", "stow"]:
			continue
		var p: Dictionary = live.placements.get(op.get("uid"), {})
		if p.is_empty() or not Yard.contains(cells, Yard.rect(p)):
			return fail("outside_personal_yard")
		if p.kind not in ["furniture", "fence"] or not decor(k, p.item_id):
			return fail("not_furniture")
		var host: Dictionary = live.placements.get(p.get("meta", {}).get("host_pid", ""), {})
		if locked(host) or locked(p):
			return fail("item_locked")
		if _host_home_mp(k) and k.home_visit.ops.is_outdoor_group_in_use_for_host(live, p.id):
			return fail("occupied")
		if actor_overlap(k, Yard.rect(p)):
			return fail("occupied")
		groups[p.id] = [p] + Yard.children(live, p.id)
		for member in groups[p.id]:
			if locked(member):
				return fail("item_locked")
			if actor_overlap(k, Yard.rect(member)):
				return fail("occupied")
			if not Yard.contains(cells, Yard.rect(member)) or tm.remove_placement(member.id).is_empty():
				return fail("invalid_group")
			changes.remove.append(member.id)
			if op.kind == "stow":
				changes.stow.append(Yard.inventory_item(member))
	for op in ops:
		if op.kind == "stow":
			changes.uid = op.uid
			continue
		for key in ["cx", "cz", "rot"]:
			if not k.resident_gateway._is_int_like(op.get(key, 0 if key == "rot" else null)) or absf(op.get(key, 0)) > 360:
				return fail("invalid_params")
		var c := Vector2i(int(op.cx), int(op.cz))
		var rot := int(op.get("rot", 0))
		if rot not in Yard.Trees.VALID_FURN_ROTS:
			return fail("invalid_rot")
		if not cells.has(c):
			return fail("outside_personal_yard")
		var it: Dictionary
		var group: Array = []
		if op.kind == "move":
			group = groups[op.uid]
			it = Yard.inventory_item(group[0])
		else:
			var src := reserve(k, cid, op, changes.debits)
			if not src.ok:
				return src
			it = src.item
		if op.kind == "plant":
			if actor_overlap(k, Rect2i(c, Vector2i.ONE)):
				return fail("overlaps_player")
			if _host_home_mp(k) and k.home_visit.ops.is_outdoor_rect_in_use_for_host(live, c, Vector2i.ONE, ""):
				return fail("occupied")
			changes.plant = {"item": it, "cell": c}
			continue
		if not decor(k, it.id):
			return fail("not_furniture")
		var def: Dictionary = k.db.get_item(it.id)
		var fp := Yard.Trees.compute_outdoor_tile_footprint(it.id, k.db, rot)
		var uid: String = op.uid if not group.is_empty() else "yard_%d_%d" % [k.session.world_revision, changes.add.size()]
		var p: Dictionary = group[0].duplicate(true) if not group.is_empty() else {"id": uid, "item_id": it.id, "variant": it.get("variant", ""), "kind": "fence" if def.category == "fence" else "furniture"}
		p.merge({"cx": c.x, "cz": c.y, "rot": rot, "w": fp.x, "h": fp.y, "meta": it.get("meta", {}).duplicate(true)}, true)
		if group.is_empty():
			p.meta.yard_owner = cid
			p.meta.placed_by = "player" if cid == "clover" else ("partner" if cid == "starter_uchi" else ("resident:" + cid))
		p.blocking = Yard.Trees.Layout.blocks(it.id, def, p.meta)
		if op.has("host_pid") and (not op.host_pid is String or op.host_pid.is_empty()):
			return fail("invalid_host")
		if op.has("host_pid"):
			if _host_home_mp(k) and k.home_visit.ops.is_outdoor_group_in_use_for_host(live, String(op.host_pid)):
				return fail("occupied")
			var attached := attach(k, tm, cells, p, op)
			if not attached.ok:
				return attached
		else:
			if not Yard.contains(cells, Yard.rect(p)):
				return fail("outside_personal_yard")
			if _host_home_mp(k) and k.home_visit.ops.is_outdoor_rect_in_use_for_host(live, c, fp, "" if group.is_empty() else String(op.uid)):
				return fail("occupied")
			var owner_house: Dictionary = yards[who].house
			var has_shared_street_guard := false
			var owner_h_rect := Rect2i()
			if bool(p.blocking) and not owner_house.is_empty():
				owner_h_rect = Yard.rect(owner_house)
				var owner_adj := HouseBlueprint.compute_building_adjacency(
					live,
					String(owner_house.get("id", "")),
					owner_h_rect.position.x,
					owner_h_rect.position.y,
					owner_h_rect.size.x,
					owner_h_rect.size.y,
					{},
					k.get("homes")
				)
				has_shared_street_guard = bool(owner_adj.get("close_left", false)) or bool(owner_adj.get("close_right", false))
			for x in range(c.x, c.x + fp.x):
				for z in range(c.y, c.y + fp.y):
					if tm.is_building_doorway_or_apron_cell(x, z):
						return fail("blocks_doorway")
					if has_shared_street_guard and z >= owner_h_rect.end.y + 1 and live.get_path(x, z) in HouseBlueprint.CRAFTED_STREET_PATHS:
						return fail("blocks_shared_street")
					if locked(tm.get_any_placement_at(x, z)):
						return fail("item_locked")
					if live.is_runtime_blocked_cell(x, z) or tm.is_bridge_or_abutment_cell(x, z) or tm.is_ramp_or_approach_cell(x, z):
						return fail("blocked")
			if actor_overlap(k, Yard.rect(p)):
				return fail("overlaps_player")
			if not tm.can_place_footprint(c.x, c.y, fp.x, fp.y, true):
				return fail("blocked")
		if not tm.add_placement(p):
			return fail("blocked")
		changes.uid = uid
		changes.add.append(p)
		for sub in group.slice(1):
			var child: Dictionary = sub.duplicate(true)
			child.cx = c.x
			child.cz = c.y
			child.rot = posmod(int(child.get("rot", 0)) + rot - int(group[0].get("rot", 0)), 360)
			if not tm.add_placement(child):
				return fail("blocked")
			changes.add.append(child)
	if not changes.add.is_empty():
		for runtime_key in live._runtime_blocked_cells:
			tm.set_runtime_blocked_cell(runtime_key, live._runtime_blocked_cells[runtime_key])
		var nav := Nav.new()
		nav.setup(tm)
		var plaza := tm.get_plaza_origin()
		for resident in yards:
			var y: Dictionary = yards[resident]
			if y.house.is_empty():
				continue
			var h: Dictionary = y.house
			var door: Vector3 = k._find_building_front_door_pos(tm, h.cx, h.cz, h.w, h.h)
			var start := Map.world_to_cell(door.x, door.z)
			var connected := false
			for x in range(plaza.x, plaza.x + 6):
				if nav.are_cells_connected(start, Vector2i(x, plaza.y + 4)):
					connected = true
					break
			if not connected and (resident == who or k.tile_nav.are_cells_connected(start, plaza + Vector2i(2, 4))):
				return fail("blocks_doorway")
	return changes


static func plant(k, entry: Dictionary) -> Dictionary:
	var c: Vector2i = entry.cell
	var it: Dictionary = entry.item
	var tm: Map = k.tile_map
	if locked(tm.get_any_placement_at(c.x, c.y)):
		return fail("item_locked")
	if tm.is_building_doorway_or_apron_cell(c.x, c.y):
		return fail("blocks_doorway")
	if not tm.can_place_footprint(c.x, c.y, 1, 1) or tm.get_path(c.x, c.y) not in [Map.PathKind.NONE, Map.PathKind.DARK_DIRT]:
		return fail("blocked")
	var day := int(k.clock.get_current_day_key())
	if not Farming.crop_type_for_plantable_item(it.id, k.db).is_empty():
		return k.farming.plant_crop_at(it.id, c, tm, k.db, k.session.world_seed, day, k.is_currently_raining_liquid())
	if it.id.begins_with("shrub_") and k.db.has_item(it.id):
		var pid := "shrub_%d_%d_%d" % [day, c.x, c.y]
		if actor_overlap(k, Rect2i(c, Vector2i.ONE)):
			return fail("overlaps_player")
		var stage := clampi(int(it.get("meta", {}).get("growth_stage", 1)), 1, 4)
		if tm.add_placement({"id": pid, "kind": "shrub", "cx": c.x, "cz": c.y, "item_id": it.id, "blocking": true, "player_planted": true, "growth_stage": stage}):
			return {"ok": true, "placement_id": pid}
		return fail("blocked")
	if not (it.id.begins_with("seed_") or it.id.begins_with("flower_")):
		return fail("not_plantable")
	return k.flora_genetics.plant_flower_from_item(it.id, c, tm, k.db, day, it.get("meta", {}))


static func apply(k, cid: String, ops: Array, draft := false) -> Dictionary:
	var changes := plan(k, cid, ops, draft)
	if not changes.ok:
		return changes
	if changes.has("plant"):
		var planted := plant(k, changes.plant)
		if not planted.ok:
			return planted
		changes.uid = planted.placement_id
	if not debit(k, cid, changes.debits):
		return fail("item_changed")
	for uid in changes.remove:
		if k.tile_map.remove_placement(uid).is_empty():
			return fail("item_changed")
	for it in changes.stow:
		if not give_back(k, cid, it):
			return fail("inventory_full")
	for p in changes.add:
		if not k.tile_map.add_placement(p):
			return fail("blocked")
	k.sync_decor_placed_peak()
	k.villagers.life.record(k, "decorate", "布置了个人庭院", {"count": ops.size()}, [cid])
	return {"ok": true, "uid": changes.uid, "room": "yard:" + OWNERS[cid], "count": ops.size()}


static func refresh(k, cid: String) -> void:
	var yard: Dictionary = Yard.derive(k.tile_map)[OWNERS[cid]]
	k.tile_nav.setup(k.tile_map)
	if k.world_props != null:
		k.world_props.sync_active_props(Map.cell_to_acre(yard.door.x, yard.door.y), 2, true)
	if k.ui_root != null:
		k.ui_root.refresh_all_views()


static func propose(k, cid: String, payload: Dictionary) -> Dictionary:
	if not payload.get("ops") is Array or not payload.get("note", "") is String or payload.get("room", "yard:" + OWNERS[cid]) != "yard:" + OWNERS[cid]:
		return fail("invalid_params")
	var check := plan(k, cid, payload.ops, true)
	if not check.ok:
		return check
	var draft := {"ops": payload.ops.duplicate(true), "note": payload.get("note", "").left(280)}
	if JSON.stringify(draft).length() > 16384:
		return fail("draft_too_large")
	k.tile_map.landmarks.get_or_add("yard_drafts", {})[OWNERS[cid]] = draft
	return {"ok": true, "op": "propose_yard_layout", "draft": draft.duplicate(true)}


static func review(k, cid: String, draft: Dictionary, adopt: bool) -> Dictionary:
	if not OWNERS.has(cid):
		return fail("invalid_params")
	var result: Dictionary = k.session.commit_op("player", "review_yard_layout", func() -> Dictionary:
		var drafts: Dictionary = k.tile_map.landmarks.get("yard_drafts", {})
		if draft.is_empty() or drafts.get(OWNERS[cid]) != draft:
			return fail("draft_changed")
		var r := apply(k, cid, draft.ops, true) if adopt else {"ok": true}
		if r.ok:
			drafts.erase(OWNERS[cid])
			# The undo buffer is part of the same transaction as the dismissal, so it commits and
			# rolls back together with it and survives a save/reload (see restore()).
			if adopt:
				var store_v: Variant = k.tile_map.landmarks.get(DISMISSED_LANDMARK, {})
				if store_v is Dictionary:
					(store_v as Dictionary).erase(OWNERS[cid])
			else:
				k.tile_map.landmarks.get_or_add(DISMISSED_LANDMARK, {})[OWNERS[cid]] = {
					"cid": cid,
					"ops": (draft.get("ops", []) as Array).duplicate(true),
					"note": String(draft.get("note", "")).left(280),
					"dismissed_unix": int(Time.get_unix_time_from_system()),
				}
		return r
	)
	if result.ok and adopt:
		refresh(k, cid)
	return result


static func dismissed(k, cid: String) -> Dictionary:
	## Persisted undo buffer for one yard, or {} when there is nothing (or nothing fresh) to undo.
	if not OWNERS.has(cid) or k.tile_map == null:
		return {}
	var store_v: Variant = k.tile_map.landmarks.get(DISMISSED_LANDMARK, {})
	if not (store_v is Dictionary):
		return {}
	var buf_v: Variant = (store_v as Dictionary).get(OWNERS[cid], {})
	if not (buf_v is Dictionary):
		return {}
	var buf := buf_v as Dictionary
	if String(buf.get("cid", "")) != cid or not (buf.get("ops") is Array):
		return {}
	var age := int(Time.get_unix_time_from_system()) - int(buf.get("dismissed_unix", 0))
	if age < 0 or age > DISMISSED_MAX_AGE_SEC:
		return {}
	return buf.duplicate(true)


static func drop_dismissed(k, cid: String) -> Dictionary:
	## Final expiry: the in-session undo window ran out, so the buffer leaves the save too.
	if not OWNERS.has(cid) or k.tile_map == null:
		return fail("invalid_params")
	return k.session.commit_op("player", "drop_yard_draft_undo", func() -> Dictionary:
		var store_v: Variant = k.tile_map.landmarks.get(DISMISSED_LANDMARK, {})
		if store_v is Dictionary:
			(store_v as Dictionary).erase(OWNERS[cid])
		return {"ok": true}
	)


static func restore(k, cid: String) -> Dictionary:
	## Undo for review(..., false): puts a just-discarded draft back, non-destructively.
	## Nothing is debited or placed here; preview()/adopt re-validate the ops as usual.
	## Refuses when the yard already holds a draft, so a newer proposal is never overwritten.
	if not OWNERS.has(cid):
		return fail("invalid_params")
	if k.tile_map == null or k.tile_map.write_fence or k.tile_map.is_harbor_bay() or k.is_away_from_main_island():
		return fail("read_only_session")
	if k.has_method("is_visiting_home") and bool(k.call("is_visiting_home")):
		return fail("read_only_session")
	var buf := dismissed(k, cid)
	if buf.is_empty():
		return fail("nothing_to_undo")
	var restored := {"ops": (buf.get("ops") as Array).duplicate(true), "note": String(buf.get("note", "")).left(280)}
	if JSON.stringify(restored).length() > 16384:
		return fail("draft_too_large")
	return k.session.commit_op("player", "restore_yard_layout", func() -> Dictionary:
		var drafts: Dictionary = k.tile_map.landmarks.get_or_add("yard_drafts", {})
		var store: Dictionary = k.tile_map.landmarks.get_or_add(DISMISSED_LANDMARK, {})
		if drafts.has(OWNERS[cid]):
			return fail("draft_exists")
		drafts[OWNERS[cid]] = restored
		store.erase(OWNERS[cid])
		return {"ok": true, "draft": restored.duplicate(true)}
	)


static func upstairs(k, op: Dictionary) -> Dictionary:
	if op.get("room") != "upstairs" or op.get("kind") not in ["place", "move", "stow"]:
		return fail("wrong_role")
	var cabin = k.villagers.cabin
	var stage: Variant = k.get("_interior_stage")
	var inside: bool = stage != null and is_instance_valid(stage) and stage.is_active and stage.site_id == cabin.SITE and stage.room_id == "upstairs"
	if inside and (k._indoor_seated or k.player_actor.is_seated_or_seating()):
		return fail("occupied")
	var items: Array = cabin.upstairs_decor
	var idx := items.find_custom(func(p): return p.uid == op.get("uid"))
	var it: Dictionary
	var charges := {}
	if op.kind == "place":
		var src := reserve(k, "starter_uchi", op, charges)
		if not src.ok:
			return src
		it = src.item.duplicate(true)
		it.uid = "loft_%d" % k.session.world_revision
		it.qty = 1
		it.erase("source")
		if not decor(k, it.id):
			return fail("not_furniture")
	else:
		if idx < 0 or locked(items[idx]):
			return fail("item_locked")
		if _host_home_mp(k) and k.home_visit.ops._member_in_use_for_host(String(items[idx].get("uid", "")), "cabin:upstairs"):
			return fail("occupied")
		it = items[idx].duplicate(true)
		if op.kind == "stow":
			if not k.villagers.add_item_to_villager_inventory("starter_uchi", it.id, false, it.get("variant", ""), it.get("meta", {})).ok:
				return fail("inventory_full")
			items.remove_at(idx)
			return {"ok": true, "uid": it.uid}
	for key in ["x2", "z2", "rot"]:
		if not k.resident_gateway._is_int_like(op.get(key, 0 if key == "rot" else null)) or absf(op.get(key, 0)) > 512:
			return fail("invalid_params")
		it[key] = int(op.get(key, 0))
	if it.rot not in Yard.Trees.VALID_FURN_ROTS:
		return fail("invalid_rot")
	if _host_home_mp(k):
		var up_cand := Rect2i(Vector2i(int(it.x2), int(it.z2)), Layout.get_item_footprint(String(it.id), k.db, int(it.rot)))
		for up_ex in cabin.room_items("upstairs"):
			var up_uid := String(up_ex.get("uid", ""))
			if op.kind != "place" and up_uid == String(it.get("uid", "")):
				continue
			var up_r := Rect2i(Vector2i(int(up_ex.get("x2", 0)), int(up_ex.get("z2", 0))), Layout.get_item_footprint(String(up_ex.get("id", "")), k.db, int(up_ex.get("rot", 0))))
			if up_cand.intersects(up_r) and k.home_visit.ops._member_in_use_for_host(up_uid, "cabin:upstairs"):
				return fail("occupied")
	var mask := Specs.build_mask_info(Specs.site_room_spec(cabin.SITE, "upstairs"))
	var pos: Vector3 = k.player_actor.current_anchor_pos
	var check := Layout.can_place(cabin.room_items("upstairs"), mask, it.id, it.x2, it.z2, it.rot, k.db, it.uid, Layout.world_to_cell2(pos.x, pos.z) if inside else Vector2i(99999, 99999))
	if not check.ok:
		return check
	if not debit(k, "starter_uchi", charges):
		return fail("item_changed")
	if op.kind == "place":
		items.append(it)
	else:
		items[idx] = it
	return {"ok": true, "uid": it.uid}
