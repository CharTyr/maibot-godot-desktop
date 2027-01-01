extends "res://tools/home_visit_fixture.gd"


func check(k: IsleKernel) -> void:
	for tier in ["default","assist","full"]:
		for op in ["break_rock","fell_tree","terraform","relocate_home","claim_mail","storage"]:
			_assert(not Ops.allowed(op,"outdoors",tier),op)
	_assert(Ops.allowed("water","outdoors","default") and not Ops.allowed("water","home:main","full"),"zone")
	_assert(Ops.allowed("harvest","outdoors","assist") and not Ops.allowed("harvest","outdoors","default"),"assist")
	_assert(Ops.allowed("move","home:left","full") and not Ops.allowed("move","home:left","assist"),"full")
	for i in 130:
		k.nook_miles.remember_guest("hb_%016x" % i,"assist")
	_assert(k.nook_miles.trusted_guest_tiers.size() == 128 and not k.nook_miles.trusted_guest_tiers.has("hb_0000000000000000"),"LRU")
	k.nook_miles.remember_guest(GUEST,"full")
	k.nook_miles.remember_guest(GUEST,"default")
	_assert(not k.nook_miles.trusted_guest_tiers.has(GUEST),"forget")
	host(k,"full")
	var items: Array = k.home.rooms.main.items
	items.append({"id":"furn_wooden_table","uid":"desk","x2":-3,"z2":0,"rot":0,"meta":{}})
	items.append({"id":"furn_desk_lamp","uid":"lamp","x2":-2,"z2":1,"rot":0,"meta":{}})
	for guard in ["locked","protected","keepsake","occupied","active_table"]:
		items.back().meta = {guard:true}
		if guard == "active_table":
			k._harbor_tables_by_id.test = {"furn_uid":"lamp"}
		var before := items.duplicate(true)
		for action in ["move","rotate","stow"]:
			var res: Dictionary = k.home_visit.ops._indoor({"zone":"home:main","cx":-1,"cz":0,"op":action,"args":{"pid":"desk","cx":0,"cz":0}})
			_assert(res.get("reason") == "protected" and items == before,guard+" blocks group "+action,res)
		k._harbor_tables_by_id.clear()
	items.pop_back()
	items.pop_back()
	var p: Dictionary = k.tile_map.placements.plaza_bench
	p.meta = {"locked":true}
	var msg := {"t":"home_op_req","op":"stow","zone":"outdoors","guest_fp":GUEST,"req_id":"locked","cx":p.cx,"cz":p.cz,"args":{"pid":p.id}}
	_assert(not k.home_visit.ops.authorize(msg).ok and k.tile_map.placements.has(p.id),"host rechecks lock")
	msg.req_id = "far"
	p.meta = {}
	msg.cx = 0
	_assert(not k.home_visit.ops.authorize(msg).ok,"host rechecks distance")
	var tree: Dictionary = {}
	for candidate in k.tile_map.placements.values():
		if k.trees.is_tree_kind(candidate.kind) and int(candidate.get("growth_stage",4)) == 4 and not k.trees.is_fruit_tree(candidate):
			if k.trees.find_free_drop_cells(candidate.cx,candidate.cz,1).size() > 0:
				tree = candidate
				break
	_assert(not tree.is_empty(),"tree fixture")
	if tree.is_empty():
		return
	msg.op = "chop_wood"
	msg.args.pid = tree.id
	msg.cx = tree.cx
	msg.cz = tree.cz
	for op in ["water","hit_rock","chop_wood"]:
		for held in ["","fishing_rod"]:
			k.harbor_peers.add_or_update_peer({"fp_id":GUEST,"zone":"outdoors","held_tool":held})
			msg.req_id = op + "_bad_" + held
			msg.op = op
			msg.held_tool = "camp_axe_iron"
			_assert(k.home_visit.ops.authorize(msg).get("code") == "need_tool","host rejects missing or mismatched tool "+op)
		var prop: String = {"water":"watering_can_golden","hit_rock":"shovel","chop_wood":"camp_axe_iron"}[op]
		msg.held_tool = prop
		_assert(not k.home_visit.ops._held_item(msg,{"held_tool":prop},false).is_empty(),"verified held prop "+op)
	var tree_kind_before := String((k.tile_map.placements[tree.id] as Dictionary).get("kind", ""))
	k.harbor_peers.add_or_update_peer({"fp_id":GUEST,"zone":"outdoors","held_tool":"camp_axe_iron"})
	for i in 4:
		msg.req_id = "wood%d" % i
		var ack: Dictionary = k.home_visit.ops.authorize(msg)
		if i < 3:
			_assert(bool(ack.get("ok", false)), "iron axe chop %d succeeds" % i, ack)
		else:
			_assert(not bool(ack.get("ok", false)), "iron axe 4th chop rejected", ack)
		_assert(not bool(ack.get("felled", false)), "iron axe chop %d never reports felled" % i, ack)
		_assert(k.tile_map.placements.has(tree.id), "tree still exists after chop %d" % i, ack)
	var tree_kind_after := String((k.tile_map.placements[tree.id] as Dictionary).get("kind", ""))
	_assert(tree_kind_after != "stump" and tree_kind_after == tree_kind_before, "4 iron axe chops never fell host tree", tree_kind_after)

	# P1-2 & P1-3: Harbor gift & bidirectional surface group protection (indoor + outdoor)
	_check_harbor_gift_and_surface_group_protection(k)

	# Guest furniture ownership: host deletes/moves anything, a guest only takes back its own.
	_check_guest_furniture_ownership(k)

	# Reset host mode before VISIT_HOME outdoor co-decor UI & diving regressions
	k.home_visit.mode = ""
	k.home_visit.ready = false
	k.session.hosting_home = false
	k.home_visit.facts.clear()
	_check_visit_home_outdoor_co_decor_ui(k)
	_check_visit_home_diving(k)


func _count_owned(k: IsleKernel, iid: String) -> int:
	var n: int = k.pockets.count_item(iid)
	for it_v in k.home.storage_items:
		var it := it_v as Dictionary
		if String(it.get("id", "")) == iid:
			n += maxi(1, int(it.get("qty", 1)))
	return n


func _check_guest_furniture_ownership(k: IsleKernel) -> void:
	## Ownership rule under test:
	##   - the host may delete (stow) or move ANY furniture, including a guest's;
	##   - a guest may only take back what that same guest placed, and the item returns to the
	##     GUEST's pocket, never to the host's inventory;
	##   - a guest can never stow host-owned furniture.
	host(k, "full", "outdoors")
	var tm := k.tile_map
	var patch := _find_open_grass_patch(tm, 6, 3)
	_assert(patch.x >= 0, "found open grass patch for guest ownership check")
	if patch.x < 0:
		return
	var chair := "furn_wooden_chair"
	var other_fp := "hb_fedcba9876543210"
	k.home_visit.tiers[other_fp] = "full"
	# Pick cells that are free, flat and clear of the host player and NPCs:
	# cells[0] is the standing cell for the visiting guest(s), cells[1..3] are nearby target cells.
	var cells: Array[Vector2i] = []
	var npc_cells: Array = k.world_props.get_occupied_npc_cells() if k.world_props != null else []
	var player_cell := k.get_player_cell()
	for dz in range(3):
		for dx in range(6):
			var c := patch + Vector2i(dx, dz)
			if c == player_cell or npc_cells.has(c):
				continue
			if not tm.can_place_footprint(c.x, c.y, 1, 1, true, false, "", true):
				continue
			cells.append(c)
	_assert(cells.size() >= 4, "found four free cells for guest ownership check", cells.size())
	if cells.size() < 4:
		k.home_visit.tiers.erase(other_fp)
		return
	var stand_c := cells[0]
	k.harbor_peers.add_or_update_peer({"fp_id": GUEST, "zone": "outdoors", "cx": stand_c.x, "cz": stand_c.y})
	k.harbor_peers.add_or_update_peer({"fp_id": other_fp, "zone": "outdoors", "cx": stand_c.x, "cz": stand_c.y})
	var host_before := _count_owned(k, chair)

	# 1. Guest placement is stamped with guest provenance + that guest's fingerprint.
	var c1 := cells[1]
	var place1: Dictionary = k.home_visit.ops.authorize({"t": "home_op_req", "op": "place", "zone": "outdoors", "guest_fp": GUEST, "req_id": "own_place_1", "cx": stand_c.x, "cz": stand_c.y, "args": {"item_id": chair, "cx": c1.x, "cz": c1.y, "rot": 0}})
	var pid1 := String((place1.get("patch", {}) as Dictionary).get("pid", ""))
	var meta1: Dictionary = {}
	if tm.placements.has(pid1):
		var mv1: Variant = (tm.placements[pid1] as Dictionary).get("meta", {})
		if mv1 is Dictionary:
			meta1 = mv1
	_assert(bool(place1.get("ok", false)) and not pid1.is_empty() and String(meta1.get("placed_by", "")) == "guest" and String(meta1.get("placed_by_fp", "")) == GUEST,
		"guest placement records guest provenance and fingerprint", [place1, meta1])
	if pid1.is_empty():
		k.home_visit.tiers.erase(other_fp)
		k.harbor_peers.remove_peer(other_fp)
		return

	# 2. The same guest takes it back: placement leaves the host map, host inventory untouched.
	var stow1: Dictionary = k.home_visit.ops.authorize({"t": "home_op_req", "op": "stow", "zone": "outdoors", "guest_fp": GUEST, "req_id": "own_stow_1", "cx": stand_c.x, "cz": stand_c.y, "args": {"pid": pid1}})
	var goods1: Array = stow1.get("items", [])
	_assert(bool(stow1.get("ok", false)) and not tm.placements.has(pid1) and goods1.size() == 1 and String((goods1[0] as Dictionary).get("id", "")) == chair and _count_owned(k, chair) == host_before,
		"guest take-back returns the item to the guest and never credits the host", [stow1, _count_owned(k, chair), host_before])

	# 3. A different guest cannot take back the first guest's furniture.
	var c2 := cells[2]
	var place2: Dictionary = k.home_visit.ops.authorize({"t": "home_op_req", "op": "place", "zone": "outdoors", "guest_fp": GUEST, "req_id": "own_place_2", "cx": stand_c.x, "cz": stand_c.y, "args": {"item_id": chair, "cx": c2.x, "cz": c2.y, "rot": 0}})
	var pid2 := String((place2.get("patch", {}) as Dictionary).get("pid", ""))
	var stow_other: Dictionary = k.home_visit.ops.authorize({"t": "home_op_req", "op": "stow", "zone": "outdoors", "guest_fp": other_fp, "req_id": "own_stow_other", "cx": stand_c.x, "cz": stand_c.y, "args": {"pid": pid2}})
	_assert(bool(place2.get("ok", false)) and not pid2.is_empty() and not bool(stow_other.get("ok", false)) and String(stow_other.get("code", "")) == "not_yours" and tm.placements.has(pid2) and _count_owned(k, chair) == host_before,
		"another guest cannot take back furniture it did not place", [place2, stow_other])

	# 4. The host may still delete guest furniture, and it lands in the host's own inventory.
	var host_stow: Dictionary = k.trees.pickup_placed_furniture(pid2, tm, k.pockets, k.db, k.home) if not pid2.is_empty() else {"ok": false}
	_assert(bool(host_stow.get("ok", false)) and not tm.placements.has(pid2) and _count_owned(k, chair) == host_before + 1,
		"host can delete guest furniture into the host inventory", [host_stow, _count_owned(k, chair), host_before])

	# 5. A guest can never stow host-owned furniture.
	var c3 := cells[3]
	var host_pid := "own_host_chair"
	tm.add_placement({"id": host_pid, "kind": "furniture", "item_id": chair, "cx": c3.x, "cz": c3.y, "w": 1, "h": 1, "rot": 0, "blocking": true, "meta": {}})
	var stow_host: Dictionary = k.home_visit.ops.authorize({"t": "home_op_req", "op": "stow", "zone": "outdoors", "guest_fp": GUEST, "req_id": "own_stow_host", "cx": stand_c.x, "cz": stand_c.y, "args": {"pid": host_pid}})
	_assert(not bool(stow_host.get("ok", false)) and String(stow_host.get("code", "")) == "not_yours" and tm.placements.has(host_pid) and _count_owned(k, chair) == host_before + 1,
		"guest cannot stow host-owned furniture", [stow_host, _count_owned(k, chair)])
	tm.remove_placement(host_pid)

	# 6. Indoor guest ownership: stamp on place, reject other guest / host item / mixed surface group, allow own take-back.
	host(k, "full", "home:main")
	k.home_visit.tiers[other_fp] = "full"
	k.harbor_peers.add_or_update_peer({"fp_id": GUEST, "zone": "home:main", "cx": 0, "cz": 0})
	k.harbor_peers.add_or_update_peer({"fp_id": other_fp, "zone": "home:main", "cx": 0, "cz": 0})
	var in_items: Array = k.home.rooms.main.items
	var saved_in_items := in_items.duplicate(true)
	in_items.clear()
	var host_in_before := _count_owned(k, chair)
	var in_pl: Dictionary = k.home_visit.ops.authorize({"t": "home_op_req", "op": "place", "zone": "home:main", "guest_fp": GUEST, "req_id": "own_in_place_1", "cx": 0.0, "cz": 0.0, "args": {"item_id": chair, "cx": 1.0, "cz": 1.0, "rot": 0}})
	var cur_in_items: Array = k.home.rooms.main.items
	var in_uid := String(cur_in_items[0].get("uid", "")) if cur_in_items.size() == 1 else ""
	var in_meta: Dictionary = (cur_in_items[0].get("meta", {}) as Dictionary) if (cur_in_items.size() == 1 and cur_in_items[0].get("meta") is Dictionary) else {}
	_assert(bool(in_pl.get("ok", false)) and not in_uid.is_empty() and String(in_meta.get("placed_by", "")) == "guest" and String(in_meta.get("placed_by_fp", "")) == GUEST,
		"indoor guest placement records guest provenance and fingerprint", [in_pl, in_meta])
	var in_stow_other: Dictionary = k.home_visit.ops.authorize({"t": "home_op_req", "op": "stow", "zone": "home:main", "guest_fp": other_fp, "req_id": "own_in_stow_other", "cx": 0.0, "cz": 0.0, "args": {"pid": in_uid}})
	_assert(not bool(in_stow_other.get("ok", false)) and String(in_stow_other.get("code", "")) == "not_yours" and k.home.rooms.main.items.size() == 1,
		"another guest cannot take back indoor furniture it did not place", in_stow_other)
	k.home.rooms.main.items.append({"id": chair, "uid": "own_host_in_chair", "x2": -2, "z2": 2, "rot": 0, "meta": {}})
	var in_stow_host: Dictionary = k.home_visit.ops.authorize({"t": "home_op_req", "op": "stow", "zone": "home:main", "guest_fp": GUEST, "req_id": "own_in_stow_host", "cx": 0.0, "cz": 0.0, "args": {"pid": "own_host_in_chair"}})
	_assert(not bool(in_stow_host.get("ok", false)) and String(in_stow_host.get("code", "")) == "not_yours" and k.home.rooms.main.items.size() == 2,
		"guest cannot take back host-owned indoor furniture", in_stow_host)
	k.home.rooms.main.items.append({"id": "furn_wooden_table", "uid": "own_guest_tbl", "x2": -4, "z2": -4, "rot": 0, "meta": {"placed_by": "guest", "placed_by_fp": GUEST}})
	k.home.rooms.main.items.append({"id": "furn_desk_lamp", "uid": "own_host_lamp_on_guest_tbl", "x2": -3, "z2": -3, "rot": 0, "meta": {}})
	var in_stow_mixed: Dictionary = k.home_visit.ops.authorize({"t": "home_op_req", "op": "stow", "zone": "home:main", "guest_fp": GUEST, "req_id": "own_in_stow_mixed", "cx": -1.5, "cz": -1.5, "args": {"pid": "own_guest_tbl"}})
	_assert(not bool(in_stow_mixed.get("ok", false)) and String(in_stow_mixed.get("code", "")) == "not_yours",
		"guest cannot take back own table while a host item rests on it", in_stow_mixed)
	var in_stow_self: Dictionary = k.home_visit.ops.authorize({"t": "home_op_req", "op": "stow", "zone": "home:main", "guest_fp": GUEST, "req_id": "own_in_stow_self", "cx": 0.0, "cz": 0.0, "args": {"pid": in_uid}})
	var in_goods: Array = in_stow_self.get("items", [])
	_assert(bool(in_stow_self.get("ok", false)) and in_goods.size() == 1 and String((in_goods[0] as Dictionary).get("id", "")) == chair and _count_owned(k, chair) == host_in_before,
		"indoor guest take-back returns item in ACK without crediting host", [in_stow_self, _count_owned(k, chair), host_in_before])
	k.home.rooms.main.items = saved_in_items
	k.home_visit.tiers.erase(other_fp)
	k.harbor_peers.remove_peer(other_fp)


func _find_open_grass_patch(tm: IsleTileMapScript, w: int, h: int) -> Vector2i:
	for cz in range(18, 78):
		for cx in range(18, 92):
			var ok := true
			for dz in range(h):
				for dx in range(w):
					var tx := cx + dx
					var tz := cz + dz
					if not tm.can_place_footprint(tx, tz, 1, 1, true, false, "", true):
						ok = false
						break
					if tm.get_height(tx, tz) != tm.get_height(cx, cz):
						ok = false
						break
				if not ok:
					break
			if ok:
				return Vector2i(cx, cz)
	return Vector2i(-1, -1)


func _check_harbor_gift_and_surface_group_protection(k: IsleKernel) -> void:
	host(k, "full", "home:main")
	var items: Array = k.home.rooms.main.items
	var saved_items := items.duplicate(true)
	items.clear()
	var gift_meta := {"harbor_gift": true, "gift_from_fp": GUEST, "sell_price_override": 0}
	items.append({"id": "furn_wooden_table", "uid": "desk_lock", "x2": -6, "z2": -4, "rot": 0, "meta": {"locked": true}})
	items.append({"id": "furn_desk_lamp", "uid": "lamp_on_locked", "x2": -5, "z2": -3, "rot": 0, "meta": {}})
	items.append({"id": "furn_wooden_table", "uid": "desk_dine", "x2": 2, "z2": -4, "rot": 0, "meta": {}})
	items.append({"id": "furn_tea_set", "uid": "dish_active", "x2": 2, "z2": -4, "rot": 0, "meta": {"dining_active": true}})
	items.append({"id": "furn_desk_lamp", "uid": "lamp_on_dine", "x2": 4, "z2": -3, "rot": 0, "meta": {}})
	items.append({"id": "furn_wooden_table", "uid": "desk_gift", "x2": -6, "z2": 1, "rot": 0, "meta": gift_meta.duplicate(true)})
	items.append({"id": "furn_desk_lamp", "uid": "lamp_on_gift", "x2": -5, "z2": 2, "rot": 0, "meta": {}})
	items.append({"id": "furn_wooden_table", "uid": "desk_free", "x2": 2, "z2": 1, "rot": 0, "meta": {}})
	items.append({"id": "furn_desk_lamp", "uid": "lamp_free", "x2": 3, "z2": 2, "rot": 0, "meta": {}})
	items.append({"id": "furn_wooden_chair", "uid": "chair_gift", "x2": -1, "z2": 1, "rot": 0, "meta": gift_meta.duplicate(true)})
	var before_in := items.duplicate(true)

	# 1. Indoor harbor gift furniture & children on locked/dining_active/gift tables reject move/rotate/stow
	for target_uid in ["chair_gift", "desk_gift", "lamp_on_locked", "lamp_on_dine", "lamp_on_gift"]:
		var item_d := k.home.find_room_item("main", target_uid)
		var rx := float(item_d.x2) * 0.5
		var rz := float(item_d.z2) * 0.5
		for action in ["move", "rotate", "stow"]:
			var res: Dictionary = k.home_visit.ops._indoor({"zone": "home:main", "cx": rx, "cz": rz, "op": action, "args": {"pid": target_uid, "cx": rx, "cz": rz + 0.5, "rot": 0}})
			_assert(not bool(res.get("ok", false)) and String(res.get("reason", "")) == "protected" and items == before_in, "indoor %s rejects %s" % [target_uid, action], res)

	# 2. Indoor place onto locked / dining_active / gift table rejected with zero state change
	for dest in [
		{"name": "desk_lock", "x2": -4, "z2": -3},
		{"name": "desk_dine", "x2": 5, "z2": -3},
		{"name": "desk_gift", "x2": -4, "z2": 2},
	]:
		var px := float(dest.x2) * 0.5
		var pz := float(dest.z2) * 0.5
		var pr: Dictionary = k.home_visit.ops._indoor({"zone": "home:main", "cx": px, "cz": pz, "op": "place", "args": {"item_id": "furn_ceramic_vase", "cx": px, "cz": pz, "rot": 0}})
		_assert(not bool(pr.get("ok", false)) and String(pr.get("reason", "")) == "protected" and items == before_in, "indoor place onto %s rejected" % dest.name, pr)

	# 3. Indoor move of unlocked child lamp_free onto locked / dining_active / gift table rejected
	for dest in [
		{"name": "desk_lock", "x2": -4, "z2": -3},
		{"name": "desk_dine", "x2": 5, "z2": -3},
		{"name": "desk_gift", "x2": -4, "z2": 2},
	]:
		var px := float(dest.x2) * 0.5
		var pz := float(dest.z2) * 0.5
		var mr: Dictionary = k.home_visit.ops._indoor({"zone": "home:main", "cx": 1.5, "cz": 1.0, "op": "move", "args": {"pid": "lamp_free", "cx": px, "cz": pz, "rot": 0}})
		_assert(not bool(mr.get("ok", false)) and items == before_in, "indoor move lamp_free onto %s rejected" % dest.name, mr)

	# 4. Positive control: placing unlocked vase onto unlocked desk_free succeeds
	var ok_pl: Dictionary = k.home_visit.ops._indoor({"zone": "home:main", "cx": 2.0, "cz": 1.0, "op": "place", "args": {"item_id": "furn_ceramic_vase", "cx": 2.0, "cz": 1.0, "rot": 0}})
	_assert(bool(ok_pl.get("ok", false)), "indoor place onto unlocked desk_free succeeds", ok_pl)
	items.assign(saved_items)

	# 5. Outdoor harbor gift & multi-cell table group checks (upward, sibling, non-anchor destination)
	host(k, "full", "outdoors")
	var patch := _find_open_grass_patch(k.tile_map, 9, 5)
	_assert(patch.x >= 0, "found open outdoor grass patch for gift/surface group checks")
	if patch.x < 0:
		return
	var bx := patch.x
	var bz := patch.y
	var created_pids: Array[String] = []
	var add_p := func(entry: Dictionary) -> void:
		k.tile_map.placements[String(entry.id)] = entry
		created_pids.append(String(entry.id))
	add_p.call({"id": "out_gift_chair", "kind": "furniture", "item_id": "furn_wooden_chair", "cx": bx, "cz": bz, "w": 1, "h": 1, "rot": 0, "blocking": true, "meta": gift_meta.duplicate(true)})
	add_p.call({"id": "out_tbl_locked", "kind": "furniture", "item_id": "furn_dining_table", "cx": bx + 2, "cz": bz, "w": 3, "h": 2, "rot": 0, "blocking": true, "meta": {"locked": true}})
	add_p.call({"id": "out_lamp_locked", "kind": "furniture", "item_id": "furn_desk_lamp", "cx": bx + 2, "cz": bz, "w": 1, "h": 1, "rot": 0, "blocking": false, "meta": {"host_pid": "out_tbl_locked", "surface_slot": 0, "local_offset": [-0.425, 1.56, -0.345]}})
	add_p.call({"id": "out_tbl_gift_child", "kind": "furniture", "item_id": "furn_dining_table", "cx": bx + 2, "cz": bz + 2, "w": 3, "h": 2, "rot": 0, "blocking": true, "meta": {}})
	add_p.call({"id": "out_lamp_gift", "kind": "furniture", "item_id": "furn_desk_lamp", "cx": bx + 2, "cz": bz + 2, "w": 1, "h": 1, "rot": 0, "blocking": false, "meta": {"host_pid": "out_tbl_gift_child", "surface_slot": 0, "local_offset": [-0.425, 1.56, -0.345], "harbor_gift": true, "sell_price_override": 0}})
	add_p.call({"id": "out_lamp_sibling", "kind": "furniture", "item_id": "furn_desk_lamp", "cx": bx + 2, "cz": bz + 2, "w": 1, "h": 1, "rot": 0, "blocking": false, "meta": {"host_pid": "out_tbl_gift_child", "surface_slot": 1, "local_offset": [0.425, 1.56, -0.345]}})
	add_p.call({"id": "out_tbl_free", "kind": "furniture", "item_id": "furn_wooden_table", "cx": bx + 6, "cz": bz, "w": 2, "h": 2, "rot": 0, "blocking": true, "meta": {}})
	add_p.call({"id": "out_lamp_free", "kind": "furniture", "item_id": "furn_desk_lamp", "cx": bx + 6, "cz": bz, "w": 1, "h": 1, "rot": 0, "blocking": false, "meta": {"host_pid": "out_tbl_free", "surface_slot": 0, "local_offset": [0.0, 1.07, 0.0]}})
	k.tile_map.rebuild_placement_indices()

	for target_pid in ["out_gift_chair", "out_lamp_locked", "out_lamp_gift", "out_lamp_sibling"]:
		var tp: Dictionary = k.tile_map.placements[target_pid]
		for action in ["move", "rotate", "stow"]:
			var req_id := "og_%s_%s" % [target_pid, action]
			var out_ack: Dictionary = k.home_visit.ops.authorize({"t": "home_op_req", "op": action, "zone": "outdoors", "guest_fp": GUEST, "req_id": req_id, "cx": tp.cx, "cz": tp.cz, "args": {"pid": target_pid, "cx": bx, "cz": bz + 4, "rot": 1}})
			_assert(not bool(out_ack.get("ok", false)) and k.tile_map.placements.has(target_pid), "outdoor %s rejects %s" % [target_pid, action], out_ack)

	# Outdoor place onto NON-ANCHOR cells of multi-cell locked table and table with gift child -> rejected!
	for dest in [
		{"name": "out_tbl_locked_non_anchor", "cx": bx + 4, "cz": bz + 1},
		{"name": "out_tbl_gift_child_non_anchor", "cx": bx + 4, "cz": bz + 3},
	]:
		var pl_ack: Dictionary = k.home_visit.ops.authorize({"t": "home_op_req", "op": "place", "zone": "outdoors", "guest_fp": GUEST, "req_id": "pl_" + dest.name, "cx": dest.cx, "cz": dest.cz, "args": {"item_id": "furn_ceramic_vase", "cx": dest.cx, "cz": dest.cz, "rot": 0}})
		_assert(not bool(pl_ack.get("ok", false)) and String(pl_ack.get("code", "")) == "surface_locked", "outdoor place onto %s rejected" % dest.name, pl_ack)
		var mv_ack: Dictionary = k.home_visit.ops.authorize({"t": "home_op_req", "op": "move", "zone": "outdoors", "guest_fp": GUEST, "req_id": "mv_" + dest.name, "cx": bx + 5, "cz": bz + 1, "args": {"pid": "out_lamp_free", "cx": dest.cx, "cz": dest.cz, "rot": 0}})
		_assert(not bool(mv_ack.get("ok", false)), "outdoor move lamp_free onto %s rejected" % dest.name, mv_ack)

	for pid_c in created_pids:
		k.tile_map.placements.erase(pid_c)
	k.tile_map.rebuild_placement_indices()


func _check_visit_home_outdoor_co_decor_ui(k: IsleKernel) -> void:
	var orig_map := k.tile_map
	var patch := _find_open_grass_patch(orig_map, 8, 5)
	_assert(patch.x >= 0, "found open grass patch for outdoor co-decor UI check")
	if patch.x < 0:
		return
	var bx := patch.x
	var bz := patch.y
	var gift_meta := {"harbor_gift": true, "gift_from_fp": GUEST, "sell_price_override": 0}
	var seeded := ["co_chair", "co_gift_chair", "co_locked_tbl"]
	orig_map.placements["co_chair"] = {"id": "co_chair", "kind": "furniture", "item_id": "furn_wooden_chair", "cx": bx + 1, "cz": bz + 1, "w": 1, "h": 1, "rot": 0, "blocking": true, "meta": {}}
	orig_map.placements["co_gift_chair"] = {"id": "co_gift_chair", "kind": "furniture", "item_id": "furn_wooden_chair", "cx": bx + 3, "cz": bz + 1, "w": 1, "h": 1, "rot": 0, "blocking": true, "meta": gift_meta}
	orig_map.placements["co_locked_tbl"] = {"id": "co_locked_tbl", "kind": "furniture", "item_id": "furn_wooden_table", "cx": bx + 5, "cz": bz + 1, "w": 2, "h": 2, "rot": 0, "blocking": true, "meta": {"locked": true}}
	orig_map.rebuild_placement_indices()
	var pkt := Snapshot.pack(k)
	var view := Snapshot.decode(pkt.manifest, pkt.blobs)
	for spid in seeded:
		orig_map.placements.erase(spid)
	orig_map.rebuild_placement_indices()
	_assert(not view.is_empty(), "co-decor UI snapshot decoded")
	if view.is_empty():
		return

	k.home_visit.mode = "VISIT_HOME"
	k.home_visit.ready = true
	k.home_visit.host_online = true
	k.home_visit.tier = "full"
	k.home_visit.host_fp = "hb_host_codecor01"
	var orig_net := k.harbor_net
	var mock_net := _OnlineNetProbe.new()
	mock_net.current_room_id = "home-CODECOR"
	mock_net.record_sent_for_test = true
	k._harbor_net = mock_net
	_assert(k.home_visit.scene.install(k, view), "install guest view for co-decor UI")
	Guest.bind_scene(k, true, false)
	k.teleport_player_to_cell(Vector2i(bx, bz + 1))
	_assert(k.tile_map.write_fence and orig_map.write_fence, "both temp and main maps remain write_fenced during VISIT_HOME")

	# 1. Ownership: a guest may move unlocked soft furniture but only take back what that guest placed.
	var ok_acts := k._build_outdoor_placement_actions(k.tile_map, k.tile_map.placements["co_chair"], Vector2i(bx + 1, bz + 1), false, Vector3.ZERO, true)
	var ok_kinds := ok_acts.map(func(a): return String(a.get("kind", "")))
	_assert(ok_kinds.has("outdoor_decor_edit") and not ok_kinds.has("outdoor_pickup_furniture"), "full-tier guest menu offers move but no take-back on host-owned chair", ok_kinds)
	k.tile_map.placements["co_chair"].meta = {"placed_by": "guest"}
	var own_acts := k._build_outdoor_placement_actions(k.tile_map, k.tile_map.placements["co_chair"], Vector2i(bx + 1, bz + 1), false, Vector3.ZERO, true)
	var own_kinds := own_acts.map(func(a): return String(a.get("kind", "")))
	k.tile_map.placements["co_chair"].meta = {}
	_assert(own_kinds.has("outdoor_decor_edit") and own_kinds.has("outdoor_pickup_furniture"), "full-tier guest menu offers take-back on the chair that guest placed", own_kinds)
	for blocked_pid in ["co_gift_chair", "co_locked_tbl"]:
		var bp_d: Dictionary = k.tile_map.placements[blocked_pid]
		var blk_acts := k._build_outdoor_placement_actions(k.tile_map, bp_d, Vector2i(bp_d.cx, bp_d.cz), false, Vector3.ZERO, true)
		var blk_kinds := blk_acts.map(func(a): return String(a.get("kind", "")))
		_assert(not blk_kinds.has("outdoor_decor_edit") and not blk_kinds.has("outdoor_pickup_furniture"), "protected %s hides guest move & stow" % blocked_pid, blk_kinds)

	# 2. Clicking outdoor_decor_edit opens IsleOutdoorDecorUi and previews cleanly despite write_fence == true
	var temp_before_sig := JSON.stringify(k.tile_map.placements)
	k._execute_world_action({"kind": "outdoor_decor_edit", "pid": "co_chair", "immediate": true})
	var odu = k.ui_root.outdoor_decor_ui
	_assert(odu.is_open and odu._mode == "edit" and odu._edit_pid == "co_chair", "full-tier outdoor_decor_edit opens IsleOutdoorDecorUi in edit mode", [odu.is_open, odu._mode, odu._edit_pid])
	var near_val: Dictionary = odu._validate_cell(Vector2i(bx + 1, bz + 2), 0)
	_assert(bool(near_val.get("ok", false)), "guest co-decor _validate_cell allows nearby cell with write_fence intact", near_val)
	var far_val: Dictionary = odu._validate_cell(Vector2i(bx + 6, bz + 4), 0)
	_assert(not bool(far_val.get("ok", false)) and String(far_val.get("reason", "")) == "too_far", "guest co-decor _validate_cell enforces <= 3.5 tile range", far_val)

	# 3. Committing move routes via home_visit.ops.request("move"), restores hidden edit prop, and never writes temp map locally
	odu._cand_cell = Vector2i(bx + 1, bz + 2)
	odu._rot_deg = 90
	k.harbor_net.sent_frames_log.clear()
	odu._try_commit()
	var move_sent: Array = k.harbor_net.sent_frames_log.filter(func(f): return f.get("t") == "home_op_req" and f.get("op") == "move")
	_assert(move_sent.size() == 1 and move_sent[0].zone == "outdoors" and move_sent[0].args.pid == "co_chair" and int(move_sent[0].args.cx) == bx + 1 and int(move_sent[0].args.cz) == bz + 2 and int(move_sent[0].args.rot) == 1, "outdoor move sent home_op_req to host", move_sent)
	_assert(String(k.world_props.hidden_edit_pid) == "", "outdoor move restores hidden edit prop immediately", k.world_props.hidden_edit_pid)
	_assert(JSON.stringify(k.tile_map.placements) == temp_before_sig and k.tile_map.write_fence and orig_map.write_fence, "outdoor move does not mutate temp map locally and keeps write_fence intact")
	odu.close_mode()

	# 4. Pocket place_3d: blocks harbor gift, opens outdoor_decor_ui for eligible soft lamp, blocks locked table snap, commits place with escrow + refund
	k.pockets.slots.fill({})
	k.pockets.equipped_slot = -1
	k.pockets.add_item("furn_desk_lamp", 1)
	k.pockets.add_item("furn_camp_stool", 1, -1, "", gift_meta)
	var lamp_slot := 0
	var gift_slot := 1
	k._on_pocket_action("place_3d", gift_slot, {})
	_assert(not odu.is_open, "pocket place_3d rejects harbor-gift furniture in VISIT_HOME")
	k._on_pocket_action("place_3d", lamp_slot, {})
	_assert(odu.is_open and odu._mode == "place" and odu._item_id == "furn_desk_lamp", "pocket place_3d opens outdoor_decor_ui for eligible soft furniture")
	var snap_locked_val: Dictionary = odu._validate_cell(Vector2i(bx + 5, bz + 1), 0)
	_assert(not bool(snap_locked_val.get("ok", false)), "guest co-decor preview rejects snapping onto locked/far table", snap_locked_val)
	# Move closer to co_locked_tbl so distance <= 3.5 and verify explicit surface_locked check!
	k.teleport_player_to_cell(Vector2i(bx + 4, bz + 1))
	var snap_locked_near: Dictionary = odu._validate_cell(Vector2i(bx + 5, bz + 1), 0)
	_assert(not bool(snap_locked_near.get("ok", false)) and String(snap_locked_near.get("reason", "")) == "surface_locked", "guest co-decor preview blocks snapping onto locked carrying table", snap_locked_near)
	k.teleport_player_to_cell(Vector2i(bx, bz + 1))
	odu._cand_cell = Vector2i(bx, bz + 2)
	odu._rot_deg = 0
	k.harbor_net.sent_frames_log.clear()
	k.nook_miles.home_pending.clear()
	odu._try_commit()
	var place_sent: Array = k.harbor_net.sent_frames_log.filter(func(f): return f.get("t") == "home_op_req" and f.get("op") == "place")
	_assert(place_sent.size() == 1 and place_sent[0].zone == "outdoors" and place_sent[0].args.item_id == "furn_desk_lamp", "outdoor place sent home_op_req to host", place_sent)
	_assert(k.pockets.count_item("furn_desk_lamp") == 0 and k.nook_miles.home_pending.size() == 1, "outdoor place pre-deducted 1 pocket item into home_pending")
	_assert(JSON.stringify(k.tile_map.placements) == temp_before_sig and k.tile_map.write_fence and orig_map.write_fence, "outdoor place never mutates temp map locally")
	# Simulate host rejection ACK -> refunds pre-deducted pocket item!
	var pl_req_id := String(place_sent[0].req_id)
	k.home_visit.ops.receive({"t": "home_op_ack", "guest_fp": k.harbor_identity.fp_id, "req_id": pl_req_id, "ok": false, "code": "surface_locked"})
	_assert(k.pockets.count_item("furn_desk_lamp") == 1 and k.nook_miles.home_pending.is_empty(), "outdoor place rejection refunds pre-deducted pocket item")
	odu.close_mode()

	# Clean exit from co-decor UI test
	k._harbor_net = orig_net
	mock_net.free()
	k.home_visit.scene.restore(k)
	k.home_visit.mode = ""
	k.home_visit.ready = false
	k.home_visit.host_online = false
	k.home_visit.tier = "default"
	k.home_visit.host_fp = ""
	Guest.bind_scene(k, false, true)
	_assert(not orig_map.write_fence, "main map write_fence released after co-decor UI check")


func _find_sea_spawn_serial(k: IsleKernel, dk: int, hr: int, m_now: int, want_item: String = "", forbid_pearl: bool = false) -> int:
	for ser in range(64):
		var spec := k.diving.derive_spawn_spec(k.session.world_seed, dk, hr, ser, k.db, k.clock.hemisphere, m_now)
		if spec.is_empty():
			continue
		if not want_item.is_empty() and String(spec.get("item_id", "")) != want_item:
			continue
		if forbid_pearl and bool(spec.get("is_pearl", false)):
			continue
		return ser
	return -1


func _check_visit_home_diving(k: IsleKernel) -> void:
	var orig_map := k.tile_map
	var orig_clock := k.clock
	var orig_terrain_rev := orig_map.terrain_revision
	var orig_placements_sig := JSON.stringify(orig_map.placements)

	# P1-1 setup: guest home clock is 04:40 (day_key = D), guest already caught a creature today!
	var base_utc := 1800000000
	orig_clock.sim_now_utc_override = base_utc
	orig_clock.timezone_offset_sec = 0
	var loc_0440 := int(floor(float(base_utc) / 86400.0)) * 86400 + 4 * 3600 + 40 * 60
	orig_clock.fixed_offset_sec = loc_0440 - base_utc
	var personal_dk := orig_clock.get_current_day_key()
	orig_clock.last_day_key = personal_dk
	orig_clock.high_water_day_key = personal_dk
	var personal_date_str := orig_clock.get_date_key_string(personal_dk)
	k.diving.reset_fresh()
	k.diving.day_key = personal_dk
	var home_caught_id := "%d:4:0" % personal_dk
	k.diving.caught.append(home_caught_id)
	k.critterpedia.reset_fresh()

	# Host snapshot is +1h timezone ahead -> 05:40 (spawn_dk = personal_dk + 1)!
	var island_packet := Snapshot.pack(k)
	var island_view := Snapshot.decode(island_packet.manifest, island_packet.blobs)
	_assert(not island_view.is_empty(), "diving island snapshot decoded")
	if island_view.is_empty():
		return
	island_view.interiors_and_shop_chunk.timezone_offset_sec = orig_clock.timezone_offset_sec + 3600
	island_view.interiors_and_shop_chunk.fixed_offset_sec = orig_clock.fixed_offset_sec

	# 1. Island VISIT_HOME diving (cross-timezone P1-1 + rollover P2-5 + otter P2-6 + full-pocket toast P3-8)
	k.home_visit.mode = "VISIT_HOME"
	k.home_visit.ready = true
	k.home_visit.host_fp = "hb_host_tz_ocean1"
	k.home_visit.facts.clear()
	k.harbor_net.current_room_id = "home-DIVEISL"
	_assert(k.home_visit.scene.install(k, island_view), "visit island scene installed for diving")
	k.clock.sim_now_utc_override = base_utc
	k.clock.high_water_day_key = k.clock.get_current_day_key()
	Guest.bind_scene(k, true, true)
	var host_dk := k.clock.get_current_day_key()
	_assert(host_dk == personal_dk + 1, "host timezone is 1 game-day ahead of guest personal clock", [personal_dk, host_dk])
	_assert(not k.tile_map.is_lake() and k.sea_field != null and not k.sea_field._entry_cells.is_empty(), "visited island sea_field built")
	var host_placements_sig := JSON.stringify(k.tile_map.placements)
	var entry_c: Vector2i = k.sea_field._entry_cells.keys()[0] as Vector2i
	var adj_sea: Vector2i = k.sea_field.get_entry_sea_cell(entry_c)
	k.teleport_player_to_cell(entry_c)

	# (a) Without wetsuit: rejected with non-tour wetsuit toast
	if k.closet.is_wearing_wetsuit():
		k.closet.equip_garment_smart("outfit", "canvas_tee", 0)
	k.ui_root.clear_toast()
	var no_ws := k.enter_water(adj_sea)
	_assert(not bool(no_ws.get("ok", false)) and String(no_ws.get("reason", "")) == "need_wetsuit", "visit island enter_water without wetsuit rejected", no_ws)
	_assert(k.ui_root.hud._toast_text == "请先穿上潜水服再下海潜水哦", "visit island wetsuit toast is not mystery-tour rack copy", k.ui_root.hud._toast_text)

	# (b) With wetsuit: _tick_m5_outdoor_runtime refreshes diving spawns and updates water dive_bubble_count
	k.closet.grant_garment("wetsuit_stripe", 0)
	var wear_r := k.closet.equip_garment_smart("outfit", "wetsuit_stripe", 0)
	_assert(bool(wear_r.get("ok", false)) and k.closet.is_wearing_wetsuit(), "guest equips wetsuit on visited island", wear_r)
	k.diving.active_spawns.clear()
	k._m5_effect_acc = 1.6
	k._tick_m5_outdoor_runtime(0.05, entry_c, k.clock.get_datetime(), k.is_away_from_main_island())
	_assert(k.diving.active_spawns.size() > 0, "visit island _tick_m5_outdoor_runtime spawns sea shadows", k.diving.active_spawns.size())
	var bubble_cnt := int(k.terrain_chunks.mat_water.get_shader_parameter("dive_bubble_count")) if (k.terrain_chunks != null and k.terrain_chunks.mat_water != null) else -1
	_assert(bubble_cnt > 0, "visit island water shader dive_bubble_count > 0", bubble_cnt)

	# (c) P1-1 Cross-timezone catch: preserves guest day_key == personal_dk, keeps home catch intact, uses visit-scoped key & guest date!
	var dt_host := k.clock.get_datetime()
	var hr_host := int(dt_host.get("hour", 5))
	var m_host := int(dt_host.get("month", 6))
	var target_sid := ""
	for sid_k in k.diving.active_spawns.keys():
		var sd := k.diving.active_spawns[sid_k] as Dictionary
		if not bool(sd.get("is_pearl", false)):
			target_sid = String(sid_k)
			break
	if target_sid.is_empty():
		var ser0 := _find_sea_spawn_serial(k, host_dk, hr_host, m_host, "", true)
		_assert(ser0 >= 0, "derived non-pearl spawn on host clock")
		var spec0 := k.diving.derive_spawn_spec(k.session.world_seed, host_dk, hr_host, ser0, k.db, k.clock.hemisphere, m_host)
		target_sid = "%d:%d:%d" % [host_dk, hr_host, ser0]
		var sw0 := k.tile_map.cell_center_world(adj_sea.x, adj_sea.y)
		sw0.y = IsleTileMapScript.WATER_SURFACE_Y
		k.diving.active_spawns[target_sid] = {"spawn_id": target_sid, "is_pearl": false, "item_id": String(spec0["item_id"]), "shadow": int(spec0["shadow"]), "speed": 0, "bubble": String(spec0["bubble"]), "cell": adj_sea, "world_pos": sw0, "vel_xz": Vector2.ZERO, "phase": 0.0}
	var enter_ok := k.enter_water(adj_sea)
	_assert(bool(enter_ok.get("ok", false)), "visit island enter_water succeeds with wetsuit", enter_ok)
	k.swim_state.tick(1.0)
	var target_wp: Vector3 = (k.diving.active_spawns[target_sid] as Dictionary)["world_pos"] as Vector3
	k.player_actor.current_anchor_pos = target_wp
	_assert(bool(k.start_dive().get("ok", false)), "visit island start_dive succeeds")
	var catch_r := k.resolve_dive_catch_op()
	_assert(bool(catch_r.get("ok", false)) and not bool(catch_r.get("is_pearl", false)), "P1-1 cross-timezone dive catch succeeds", catch_r)
	var caught_id := String(catch_r.get("item_id", ""))
	_assert(k.diving.day_key == personal_dk, "P1-1 cross-timezone catch keeps guest diving.day_key == personal_dk", [k.diving.day_key, personal_dk, host_dk])
	_assert(k.diving.caught.has(home_caught_id), "P1-1 cross-timezone catch never clears guest home caught list", k.diving.caught)
	var expected_scoped := "visit:hb_host_tz_ocean1:%s" % target_sid
	_assert(k.diving.caught.has(expected_scoped), "P1-1 visit catch uses host-scoped anti-replay key", k.diving.caught)
	_assert(k.critterpedia.has_caught(caught_id) and String((k.critterpedia.entries[caught_id] as Dictionary).get("first_date", "")) == personal_date_str, "P1-1 critterpedia date uses guest personal clock", [k.critterpedia.entries.get(caught_id, {}), personal_date_str])
	_assert(bool(k.home_visit.facts.get("潜海", false)), "visit island dive catch sets home_visit.facts['潜海']")
	_assert(JSON.stringify(k.tile_map.placements) == host_placements_sig, "visit island dive catch leaves host map untouched")
	_assert(orig_map.terrain_revision == orig_terrain_rev and JSON.stringify(orig_map.placements) == orig_placements_sig, "visit island dive catch leaves guest home terrain untouched")

	# (d) P3-8 Full pocket dive catch rollback shows toast and keeps shadow active!
	k.swim_state.tick(1.5) # return to surface
	var saved_pockets: Array = k.pockets.slots.duplicate(true)
	for pi in range(k.pockets.slots.size()):
		if (k.pockets.slots[pi] as Dictionary).is_empty():
			k.pockets.slots[pi] = {"id": "furn_camp_stool", "qty": 1, "variant": "", "meta": {}}
	var fp_ser := _find_sea_spawn_serial(k, host_dk, hr_host, m_host, "", true)
	if fp_ser >= 0:
		var fp_sid := "%d:%d:%d" % [host_dk, hr_host, fp_ser]
		if k.diving.caught.has("visit:hb_host_tz_ocean1:%s" % fp_sid):
			for alt_s in range(64):
				var alt_sid := "%d:%d:%d" % [host_dk, hr_host, alt_s]
				if not k.diving.caught.has("visit:hb_host_tz_ocean1:%s" % alt_sid):
					fp_ser = alt_s
					fp_sid = alt_sid
					break
		var fp_spec := k.diving.derive_spawn_spec(k.session.world_seed, host_dk, hr_host, fp_ser, k.db, k.clock.hemisphere, m_host)
		var fp_wp := k.tile_map.cell_center_world(adj_sea.x, adj_sea.y)
		fp_wp.y = IsleTileMapScript.WATER_SURFACE_Y
		k.diving.active_spawns[fp_sid] = {"spawn_id": fp_sid, "is_pearl": bool(fp_spec["is_pearl"]), "item_id": String(fp_spec["item_id"]), "shadow": int(fp_spec["shadow"]), "speed": 0, "bubble": String(fp_spec["bubble"]), "cell": adj_sea, "world_pos": fp_wp, "vel_xz": Vector2.ZERO, "phase": 0.0}
		k.player_actor.current_anchor_pos = fp_wp
		k.ui_root.clear_toast()
		_assert(bool(k.start_dive().get("ok", false)), "P3-8 start_dive for full-pocket check")
		k._tick_m5_outdoor_runtime(1.25, adj_sea, k.clock.get_datetime(), k.is_away_from_main_island())
		_assert(k.ui_root.hud._toast_text == "随身口袋已满，先腾出空位再来捕捞吧", "P3-8 full pocket dive catch shows toast", k.ui_root.hud._toast_text)
		_assert(k.diving.active_spawns.has(fp_sid), "P3-8 full pocket dive preserves shadow for retry")
	k.pockets.slots.assign(saved_pockets)

	# (e) P2-5 Host clock crosses 05:00 during visit (04:59 -> 05:01): ephemeral hw_dk advances, stale spawns purged, new shadows catch cleanly!
	var orig_hw_before := orig_clock.high_water_day_key
	var loc_0459 := (host_dk + 1) * 86400 + 4 * 3600 + 59 * 60
	k.clock.fixed_offset_sec = loc_0459 - base_utc - k.clock.timezone_offset_sec
	var pre_roll_dk := k.clock.get_current_day_key()
	k.clock.high_water_day_key = pre_roll_dk
	k.diving.active_spawns.clear()
	k._m5_effect_acc = 1.6
	k._tick_m5_outdoor_runtime(0.05, adj_sea, k.clock.get_datetime(), k.is_away_from_main_island())
	_assert(k.diving.active_spawns.size() > 0, "P2-5 spawns active at 04:59 before host rollover")
	var stale_sid := String(k.diving.active_spawns.keys()[0])
	# Advance ONLY host ephemeral clock across 05:00 to 05:01 (+120s)!
	k.clock.fixed_offset_sec += 120
	var post_roll_dk := k.clock.get_current_day_key()
	_assert(post_roll_dk == pre_roll_dk + 1 and k.clock.high_water_day_key == pre_roll_dk, "P2-5 host clock crossed 05:00 while ephemeral hw_dk lagged")
	k._m5_effect_acc = 1.6
	k._tick_m5_outdoor_runtime(0.05, adj_sea, k.clock.get_datetime(), k.is_away_from_main_island())
	_assert(k.clock.high_water_day_key == post_roll_dk, "P2-5 ephemeral host hw_dk synced to post_roll_dk", [k.clock.high_water_day_key, post_roll_dk])
	_assert(orig_clock.high_water_day_key == orig_hw_before, "P2-5 guest original clock untouched by host rollover", [orig_clock.high_water_day_key, orig_hw_before])
	_assert(not k.diving.active_spawns.has(stale_sid) and k.diving.active_spawns.size() > 0, "P2-5 stale spawns purged and new-day shadows spawned", k.diving.active_spawns.keys())
	var fresh_sid := String(k.diving.active_spawns.keys()[0])
	_assert(fresh_sid.begins_with("%d:" % post_roll_dk), "P2-5 new shadow carries new host day_key", fresh_sid)
	k.player_actor.current_anchor_pos = (k.diving.active_spawns[fresh_sid] as Dictionary)["world_pos"] as Vector3
	_assert(bool(k.start_dive().get("ok", false)), "P2-5 start_dive on post-rollover shadow")
	var fresh_catch := k.resolve_dive_catch_op()
	_assert(bool(fresh_catch.get("ok", false)), "P2-5 post-05:00 shadow catches cleanly without stale_spawn_day", fresh_catch)
	_assert(k.diving.day_key == personal_dk, "P2-5 post-rollover catch still preserves guest personal_dk")
	k.swim_state.tick(1.5)

	# (f) P2-6 Scallop summons otter on host island, otter_trade commits to guest personal save, and return resets/restores cleanly!
	var dt_post := k.clock.get_datetime()
	var sc_hr := int(dt_post.get("hour", 5))
	var sc_m := int(dt_post.get("month", 6))
	var sc_ser := -1
	var sc_dk := post_roll_dk
	for try_off in range(48):
		var cand_dk := post_roll_dk + (try_off / 24)
		var cand_hr := (sc_hr + try_off) % 24
		var found_s := _find_sea_spawn_serial(k, cand_dk, cand_hr, sc_m, "sea_scallop")
		if found_s >= 0:
			sc_dk = cand_dk
			sc_hr = cand_hr
			sc_ser = found_s
			break
	_assert(sc_ser >= 0, "P2-6 located deterministic sea_scallop spawn")
	if sc_ser >= 0:
		var loc_sc := sc_dk * 86400 + sc_hr * 3600 + (86400 if sc_hr < 5 else 0) + 120
		k.clock.fixed_offset_sec = loc_sc - base_utc - k.clock.timezone_offset_sec
		k.clock.high_water_day_key = k.clock.get_current_day_key()
		var sc_sid := "%d:%d:%d" % [sc_dk, sc_hr, sc_ser]
		var sc_wp := k.tile_map.cell_center_world(adj_sea.x, adj_sea.y)
		sc_wp.y = IsleTileMapScript.WATER_SURFACE_Y
		k.diving.active_spawns[sc_sid] = {"spawn_id": sc_sid, "is_pearl": false, "item_id": "sea_scallop", "shadow": 3, "speed": 1, "bubble": "pulse", "cell": adj_sea, "world_pos": sc_wp, "vel_xz": Vector2.ZERO, "phase": 0.0}
		k.player_actor.current_anchor_pos = sc_wp
		_assert(bool(k.start_dive().get("ok", false)), "P2-6 start_dive for sea_scallop")
		var sc_catch := k.resolve_dive_catch_op()
		_assert(bool(sc_catch.get("ok", false)) and bool(sc_catch.get("summoned_otter", false)), "P2-6 sea_scallop summons otter on host island", sc_catch)
		_assert(k.diving.otter_spawn_dk == personal_dk and k.diving.otter_visible, "P2-6 otter_spawn_dk uses personal_dk and becomes visible", [k.diving.otter_spawn_dk, personal_dk, k.diving.otter_visible])
		var ot_res := k.trade_with_otter()
		_assert(bool(ot_res.get("ok", false)), "P2-6 otter_trade succeeds during VISIT_HOME (not ephemeral_scene_read_only)", ot_res)
		_assert(k.diving.otter_traded_dk == personal_dk and not k.diving.otter_visible, "P2-6 otter_trade persists personal_dk and hides otter", [k.diving.otter_traded_dk, personal_dk])

		# Now simulate leaving WITHOUT trading: plant foreign otter coordinates and return via home_visit.finish()!
		k.diving.otter_traded_dk = -1
		k.diving.otter_spawn_dk = personal_dk
		k.diving.otter_visible = true
		k.diving.otter_active_pos = Vector3(999.0, IsleTileMapScript.WATER_SURFACE_Y, 999.0)
	k.home_visit.finish("潜海返航")
	_assert(k.critterpedia.has_caught(caught_id), "guest critterpedia preserves visited dive catch after restore")
	_assert(k.diving.otter_visible and k.diving.otter_active_pos.x < 900.0 and k.sea_field.is_swimmable_world(k.diving.otter_active_pos.x, k.diving.otter_active_pos.z), "P2-6 returning to ocean home restores pending otter in valid home sea_field", k.diving.otter_active_pos)

	# Also test returning to a LAKE home island with untraded pending otter -> must stay hidden!
	var lake_gen := preload("res://scripts/isle/world/isle_island_gen.gd")
	var lake_home_tm := IsleTileMapScript.new()
	lake_gen.generate_island(lake_home_tm, 20260911, 0, "north", "湖畔主岛", true)
	var saved_home_tm := k.tile_map
	k.tile_map = lake_home_tm
	k.tile_nav.setup(lake_home_tm)
	k.home_visit.mode = "VISIT_HOME"
	k.home_visit.ready = true
	k.harbor_net.current_room_id = "home-LAKERET"
	_assert(k.home_visit.scene.install(k, island_view), "install ocean host view from lake home")
	Guest.bind_scene(k, true, true)
	k.diving.otter_traded_dk = -1
	k.diving.otter_spawn_dk = personal_dk
	k.diving.otter_visible = true
	k.diving.otter_active_pos = Vector3(888.0, IsleTileMapScript.WATER_SURFACE_Y, 888.0)
	k.home_visit.finish("湖岛返航")
	_assert(k.tile_map.is_lake() and not k.diving.otter_visible and k.diving.otter_active_pos == Vector3.ZERO, "P2-6 returning to lake home clears foreign otter and keeps it hidden", [k.diving.otter_visible, k.diving.otter_active_pos])
	k.tile_map = saved_home_tm
	k.tile_nav.setup(saved_home_tm)
	Guest.bind_scene(k, false, true)
	orig_clock.sim_now_utc_override = -1

	# 2. Lake VISIT_HOME forbids entering water and spawns zero deep-sea bubbles
	var lake_tm := IsleTileMapScript.new()
	lake_gen.generate_island(lake_tm, 20260909, 0, "north", "湖畔家", true)
	var lake_t: Dictionary = Snapshot._terrain(lake_tm)
	for gkey in ["ground", "height", "path", "chamfer"]:
		lake_t[gkey + "_b64"] = Marshalls.raw_to_base64(lake_t[gkey] as PackedByteArray)
	lake_t.placements = {}
	var lake_view: Dictionary = island_view.duplicate(true)
	lake_view.terrain_chunk = lake_t
	lake_view.outdoor_world_chunk = {}
	lake_view.manifest.terrain_chunk = "lake_test_terrain_hash"
	k.home_visit.mode = "VISIT_HOME"
	k.home_visit.ready = true
	k.harbor_net.current_room_id = "home-DIVELK"
	_assert(k.home_visit.scene.install(k, lake_view), "visit lake scene installed")
	Guest.bind_scene(k, true, true)
	_assert(k.tile_map.is_lake(), "visited lake map is_lake == true")
	k.diving.active_spawns.clear()
	k._m5_effect_acc = 1.6
	k._tick_m5_outdoor_runtime(0.05, k.get_player_cell(), k.clock.get_datetime(), k.is_away_from_main_island())
	_assert(k.diving.active_spawns.is_empty(), "visit lake spawns zero sea creatures", k.diving.active_spawns.size())
	var lake_bubbles := int(k.terrain_chunks.mat_water.get_shader_parameter("dive_bubble_count")) if (k.terrain_chunks != null and k.terrain_chunks.mat_water != null) else -1
	_assert(lake_bubbles == 0, "visit lake water shader dive_bubble_count == 0", lake_bubbles)
	var lake_enter := k.enter_water()
	_assert(not bool(lake_enter.get("ok", false)), "visit lake enter_water forbidden even with wetsuit", lake_enter)
	k.swim_state.reset_on_tour_return()
	k._clear_outdoor_critter_runtime()
	k.home_visit.scene.restore(k)
	k.home_visit.mode = ""
	k.home_visit.ready = false
	Guest.bind_scene(k, false, true)
	_check_r2_pre_install_rollover_and_headless_preview(k)


func _check_r2_pre_install_rollover_and_headless_preview(k: IsleKernel) -> void:
	# R2-2: Crossing 05:00 while connecting to VISIT_HOME (ready=false, scene.original empty -> k.clock is STILL main-island clock!)
	# MUST NOT bump k.clock.high_water_day_key; canceling via finish() MUST run main-island rollover (days_processed=1, diving reset).
	var t_0459 := int(Time.get_unix_time_from_datetime_dict({"year": 2026, "month": 12, "day": 27, "hour": 4, "minute": 59, "second": 0}))
	var t_0501 := t_0459 + 120
	k.clock.timezone_offset_sec = 0
	k.clock.fixed_offset_sec = 0
	k.clock.sim_now_utc_override = t_0459
	var dk_before: int = k.clock.get_current_day_key()
	k.clock.high_water_day_key = dk_before
	k.diving.day_key = dk_before
	k.diving.caught = ["%d:4:7" % dk_before]

	k.home_visit.mode = "VISIT_HOME"
	k.home_visit.ready = false
	k.home_visit.scene.original.clear()
	k.clock.sim_now_utc_override = t_0501
	var dk_after: int = k.clock.get_current_day_key()
	_assert(dk_after == dk_before + 1, "R2-2 clock crossed 05:00 by +1 day", [dk_before, dk_after])
	k._tick_m5_outdoor_runtime(0.05, k.get_player_cell(), k.clock.get_datetime(), k.is_away_from_main_island())
	var def_r: Dictionary = k.check_and_apply_day_rollover()
	_assert(bool(def_r.get("deferred_on_visit", false)), "R2-2 rollover deferred during connecting", def_r)
	_assert(k.clock.high_water_day_key == dk_before, "R2-2 connecting tick MUST NOT advance real home clock high_water_day_key", [k.clock.high_water_day_key, dk_before])
	_assert(k.diving.day_key == dk_before and k.diving.caught.size() == 1, "R2-2 diving daily state untouched before cancel", [k.diving.day_key, k.diving.caught])

	# Cancel/fail connection before scene.install -> finish() must run main-island rollover!
	k.home_visit.finish("连接取消")
	_assert(k.home_visit.mode == "", "R2-2 finish cleared VISIT_HOME mode")
	_assert(k.clock.high_water_day_key == dk_after, "R2-2 cancel finish applied main-island rollover to next day", [k.clock.high_water_day_key, dk_after])
	_assert(k.diving.day_key == dk_after and k.diving.caught.is_empty(), "R2-2 rollover reset diving.day_key and cleared caught", [k.diving.day_key, k.diving.caught])
	k.clock.sim_now_utc_override = -1

	# R2-3: Opening and closing IsleOutdoorDecorUi preview for furn_desk_lamp detaches ghost materials cleanly (0 errors)
	k.pockets.add_item("furn_desk_lamp", 1)
	var lamp_slot := -1
	for si in k.pockets.slots.size():
		if String(k.pockets.get_slot(si).get("id", "")) == "furn_desk_lamp":
			lamp_slot = si
			break
	_assert(lamp_slot >= 0, "R2-3 lamp pocket slot seeded")
	if lamp_slot >= 0 and k.ui_root != null:
		k.ui_root.open_outdoor_decor_place(lamp_slot, "furn_desk_lamp", "")
		var odu = k.ui_root.outdoor_decor_ui
		_assert(odu.is_open and odu._ghost_node != null, "R2-3 outdoor decor preview opened for furn_desk_lamp")
		odu.close_mode()
		_assert(not odu.is_open and odu._ghost_node == null and odu._ghost_mats.is_empty(), "R2-3 outdoor decor close_mode detached ghost cleanly")
		k.pockets.remove_slot(lamp_slot, 1)
	_check_r3_rect_host_and_indoor_decor_ux(k)


func _check_r3_rect_host_and_indoor_decor_ux(k: IsleKernel) -> void:
	# Prepare a real 2x2 tabletop box runtime item
	var Starter := preload("res://scripts/isle/tabletop/isle_tabletop_starter.gd")
	k.harbor_identity.ensure_identity()
	var box: Dictionary = Starter.load_tidebridge_full_box()
	box.box_id = "box_r3_check"
	box.erase("lineage")
	box.author_fp = k.harbor_identity.fp_id
	var reg_r: Dictionary = k.ugc_registry.register_tabletop_box(box, k.harbor_identity.fp_id, "host")
	_assert(bool(reg_r.get("ok", false)), "R3 register tabletop box", reg_r)
	var box_iid: String = k.ugc_registry.ensure_tabletop_box_runtime_item(box.box_id)

	# --- P1-1: Host outdoors, active indoor 2x2 floor tabletop box; reverse-host 4x3 table place/move/rotate MUST reject ---
	host(k, "full")
	k._harbor_tables_by_id.clear()
	k.home_visit.active_tables_by_zone.clear()
	var main_items: Array = k.home.rooms.main.items
	var orig_main_n := main_items.size()
	main_items.append({"id": box_iid, "uid": "r3_floor_box", "x2": 0, "z2": 0, "rot": 0, "variant": "", "meta": {"tabletop_box_id": box.box_id}})
	main_items.append({"id": "furn_wooden_table", "uid": "r3_side_tbl", "x2": -5, "z2": -3, "rot": 0, "variant": "", "meta": {}})
	main_items.append({"id": "furn_wooden_table", "uid": "r3_rot_tbl", "x2": -2, "z2": -3, "rot": 0, "variant": "", "meta": {}})
	var before_r3 := main_items.duplicate(true)

	# 1a. Via active_table_uids attached by RoomDO on forwarded req (even while host has zero local indoor table cache!)
	k.harbor_peers.add_or_update_peer({"fp_id": GUEST, "zone": "home:main", "cx": 0.0, "cz": 0.0})
	var r3_place: Dictionary = k.home_visit.ops.authorize({
		"t": "home_op_req", "req_id": "r3_rev_place", "op": "place", "zone": "home:main",
		"guest_fp": GUEST, "cx": 0.0, "cz": 0.0, "active_table_uids": ["r3_floor_box"],
		"args": {"item_id": "furn_wooden_table", "cx": -0.5, "cz": -0.5, "rot": 0},
	})
	_assert(not bool(r3_place.get("ok", true)) and main_items == before_r3, "P1-1 host rejects reverse-host place via req.active_table_uids", r3_place)

	var r3_move: Dictionary = k.home_visit.ops.authorize({
		"t": "home_op_req", "req_id": "r3_rev_move", "op": "move", "zone": "home:main",
		"guest_fp": GUEST, "cx": -2.0, "cz": -1.0, "active_table_uids": ["r3_floor_box"],
		"args": {"pid": "r3_side_tbl", "cx": -0.5, "cz": -0.5, "rot": 0},
	})
	_assert(not bool(r3_move.get("ok", true)) and main_items == before_r3, "P1-1 host rejects reverse-host move via req.active_table_uids", r3_move)

	# 1b. Via home_active_tables push to host (even without active_table_uids on req)
	k.home_visit.message({"t": "home_active_tables", "tables_by_zone": {"home:main": ["r3_floor_box"]}})
	_assert(k.is_furniture_active_tabletop("r3_floor_box", "home:main"), "P1-1 host tracks cross-zone active_tables_by_zone")
	var r3_rot: Dictionary = k.home_visit.ops.authorize({
		"t": "home_op_req", "req_id": "r3_rev_rot", "op": "rotate", "zone": "home:main",
		"guest_fp": GUEST, "cx": -1.0, "cz": -1.0,
		"args": {"pid": "r3_rot_tbl"},
	})
	_assert(not bool(r3_rot.get("ok", true)) and main_items == before_r3, "P1-1 host rejects reverse-host rotate via home_active_tables", r3_rot)

	# --- P1-2: HOST_HOME local decor (outdoors & indoors) MUST block in-use parent table & remote seated bench ---
	# 2a. Indoors host local _on_interior_op
	main_items.append({"id": "furn_wooden_table", "uid": "r3_host_in_tbl", "x2": 3, "z2": 2, "rot": 0, "variant": "", "meta": {}})
	main_items.append({"id": box_iid, "uid": "r3_host_in_box", "x2": 3, "z2": 2, "rot": 0, "variant": "", "meta": {"tabletop_box_id": box.box_id}})
	main_items.append({"id": "furn_wooden_chair", "uid": "r3_host_in_chair", "x2": -5, "z2": 2, "rot": 0, "variant": "", "meta": {}})
	k.home_visit.message({"t": "home_active_tables", "tables_by_zone": {"home:main": ["r3_floor_box", "r3_host_in_box"], "outdoors": ["r3_out_box"]}})
	k.harbor_peers.add_or_update_peer({"fp_id": GUEST, "zone": "home:main", "cx": -2.5, "cz": 1.0, "seat_uid": "home:main:r3_host_in_chair:0"})
	var before_host_in := main_items.duplicate(true)
	k._on_interior_op({"kind": "move", "room_id": "main", "uid": "r3_host_in_tbl", "x2": 2, "z2": 2, "rot": 0})
	k._on_interior_op({"kind": "move", "room_id": "main", "uid": "r3_host_in_tbl", "x2": 3, "z2": 2, "rot": 90})
	k._on_interior_op({"kind": "stow", "room_id": "main", "uid": "r3_host_in_tbl"})
	k._on_interior_op({"kind": "move", "room_id": "main", "uid": "r3_host_in_chair", "x2": -4, "z2": 2, "rot": 0})
	k._on_interior_op({"kind": "stow", "room_id": "main", "uid": "r3_host_in_chair"})
	var tbl_slot := -1
	k.pockets.add_item("furn_wooden_table", 1)
	for si in k.pockets.slots.size():
		if String(k.pockets.get_slot(si).get("id", "")) == "furn_wooden_table":
			tbl_slot = si
			break
	if tbl_slot >= 0:
		k._on_interior_op({"kind": "place", "room_id": "main", "source": "pocket", "source_idx": tbl_slot, "x2": -1, "z2": -1, "rot": 0})
	_assert(main_items == before_host_in, "P1-2 HOST_HOME local indoor move/rotate/stow/reverse-place all blocked on active tabletop & seated chair", [main_items.size(), before_host_in.size()])

	# 2b. Outdoors host local decor (parent table carrying active tabletop box + remote seated bench)
	var spot_o := Vector2i(-1, -1)
	var bench_o := Vector2i(-1, -1)
	var move_o := Vector2i(-1, -1)
	for cz in range(20, 74):
		for cx in range(20, 86):
			if k.tile_map.can_place_footprint(cx, cz, 2, 2, true, false, "", true) and k.tile_map.can_place_footprint(cx + 3, cz, 2, 1, true, false, "", true) and k.tile_map.can_place_footprint(cx, cz + 3, 2, 2, true, false, "", true):
				var h0: int = k.tile_map.get_height(cx, cz)
				if k.tile_map.get_height(cx + 1, cz) == h0 and k.tile_map.get_height(cx, cz + 1) == h0 and k.tile_map.get_height(cx + 1, cz + 1) == h0 and k.tile_map.get_height(cx + 3, cz) == h0 and k.tile_map.get_height(cx + 4, cz) == h0:
					spot_o = Vector2i(cx, cz)
					bench_o = Vector2i(cx + 3, cz)
					move_o = Vector2i(cx, cz + 3)
					break
		if spot_o.x >= 0:
			break
	_assert(spot_o.x >= 0, "P1-2 found outdoor host test spots")
	if spot_o.x >= 0:
		_assert(k.tile_map.add_placement({"id": "r3_out_tbl", "kind": "furniture", "item_id": "furn_wooden_table", "cx": spot_o.x, "cz": spot_o.y, "w": 2, "h": 2, "rot": 0, "blocking": true, "meta": {}}), "P1-2 seed r3_out_tbl")
		_assert(k.tile_map.add_placement({"id": "r3_out_box", "kind": "furniture", "item_id": box_iid, "cx": spot_o.x, "cz": spot_o.y, "w": 1, "h": 1, "rot": 0, "blocking": false, "meta": {"host_pid": "r3_out_tbl", "surface_slot": 0, "local_offset": [-0.425, 0.72, -0.345], "tabletop_box_id": box.box_id}}), "P1-2 seed r3_out_box")
		_assert(k.tile_map.add_placement({"id": "r3_out_bench", "kind": "furniture", "item_id": "furn_garden_bench", "cx": bench_o.x, "cz": bench_o.y, "w": 2, "h": 1, "rot": 0, "blocking": true, "meta": {}}), "P1-2 seed r3_out_bench")
		k.harbor_peers.add_or_update_peer({"fp_id": GUEST, "zone": "outdoors", "cx": float(bench_o.x), "cz": float(bench_o.y), "seat_uid": "r3_out_bench:0"})
		var acts_tbl: Array[Dictionary] = k._build_outdoor_placement_actions(k.tile_map, k.tile_map.placements["r3_out_tbl"], spot_o, false, Vector3.ZERO, true)
		var acts_bnc: Array[Dictionary] = k._build_outdoor_placement_actions(k.tile_map, k.tile_map.placements["r3_out_bench"], bench_o, false, Vector3.ZERO, true)
		_assert(not acts_tbl.any(func(a): return a.get("kind") in ["outdoor_decor_edit", "outdoor_pickup_furniture"]), "P1-2 host outdoor menu hides move/stow on active tabletop parent table", acts_tbl)
		_assert(not acts_bnc.any(func(a): return a.get("kind") in ["outdoor_decor_edit", "outdoor_pickup_furniture"]), "P1-2 host outdoor menu hides move/stow on peer-seated bench", acts_bnc)
		k._on_outdoor_move_committed("r3_out_tbl", move_o, 90)
		k._on_outdoor_stow_committed("r3_out_tbl")
		k._on_outdoor_move_committed("r3_out_bench", move_o, 0)
		k._on_outdoor_stow_committed("r3_out_bench")
		_assert(k.tile_map.placements.has("r3_out_tbl") and int(k.tile_map.placements["r3_out_tbl"].cx) == spot_o.x and int(k.tile_map.placements["r3_out_tbl"].rot) == 0, "P1-2 host outdoor move/rotate/stow blocked on active tabletop parent table")
		_assert(k.tile_map.placements.has("r3_out_box"), "P1-2 active tabletop child box preserved")
		_assert(k.tile_map.placements.has("r3_out_bench") and int(k.tile_map.placements["r3_out_bench"].cx) == bench_o.x, "P1-2 host outdoor move/stow blocked on remote-seated bench")
		# Outdoor UI preview on host also blocks placing lamp onto active tabletop table
		k.pockets.add_item("furn_desk_lamp", 1)
		var l_s := -1
		for si in k.pockets.slots.size():
			if String(k.pockets.get_slot(si).get("id", "")) == "furn_desk_lamp":
				l_s = si
				break
		if l_s >= 0 and k.ui_root != null:
			k.ui_root.open_outdoor_decor_place(l_s, "furn_desk_lamp", "")
			var odu_h = k.ui_root.outdoor_decor_ui
			var v_host: Dictionary = odu_h._validate_cell(Vector2i(spot_o.x + 1, spot_o.y), 0)
			_assert(not bool(v_host.get("ok", true)) and String(v_host.get("reason", "")) == "occupied", "P1-2 host outdoor preview blocks placing lamp onto active tabletop table", v_host)
			odu_h.close_mode()
			k.pockets.remove_slot(l_s, 1)
		k.tile_map.remove_placement("r3_out_box")
		k.tile_map.remove_placement("r3_out_tbl")
		k.tile_map.remove_placement("r3_out_bench")
	if tbl_slot >= 0:
		k.pockets.remove_slot(tbl_slot, 1)
	while main_items.size() > orig_main_n:
		main_items.pop_back()
	k.home_visit.active_tables_by_zone.clear()
	k.harbor_peers.clear_all_peers()
	k.home_visit.mode = ""
	k.home_visit.ready = false
	k.session.hosting_home = false

	# --- P2-1 & P2-2: Guest IsleInteriorDecorUi 90° rotation step & async req_id ACK lifecycle ---
	var visit_pkt := Snapshot.pack(k)
	var visit_view := Snapshot.decode(visit_pkt.manifest, visit_pkt.blobs)
	var saved_net := k.harbor_net
	var net_probe := _OnlineNetProbe.new()
	net_probe.current_room_id = "home-INDEC90"
	k.harbor_net = net_probe
	k.home_visit.mode = "VISIT_HOME"
	k.home_visit.ready = true
	k.home_visit.host_online = true
	k.home_visit.host_fp = "hb_host_indec_0001"
	k.home_visit.tier = "full"
	_assert(k.home_visit.scene.install(k, visit_view), "P2-1/2 install guest visit scene for indoor decor")
	k.home.rooms.main.items = [
		{"id": "furn_camp_stool", "uid": "r3_guest_mv_stool", "x2": -4, "z2": -4, "rot": 45, "variant": "", "meta": {"placed_by": "guest"}},
	]
	Guest.bind_scene(k, true, false)
	k.pockets.slots.fill({})
	k.pockets.equipped_slot = -1
	k.pockets.add_item("furn_camp_stool", 1)
	k.pockets.add_item("furn_desk_lamp", 1)
	var ent_in := k.enter_player_home("main")
	_assert(bool(ent_in.get("ok", false)), "P2-1/2 guest enters home:main", ent_in)
	k.ui_root.open_decor_mode()
	var dui = k.ui_root.decor_ui
	_assert(dui.is_open and dui.kernel == k and dui._is_guest_co_decor(), "P2-1/2 guest decor_ui open in guest_co_decor mode")
	_assert(dui.select_shelf_item_for_test("furn_camp_stool", 2, -2, 0), "P2-1/2 guest selects pocket stool")
	# P2-1: 45-degree requests MUST snap strictly to 90-degree increments (0 -> 90 -> 180 -> 270 -> 0)
	var rots: Array[int] = []
	for _ri in 4:
		dui._rotate_candidate(45)
		rots.append(dui._cand_rot)
	_assert(rots == [90, 180, 270, 0], "P2-1 guest indoor rotate steps strictly by 90 deg", rots)
	dui._rotate_candidate(-45)
	_assert(dui._cand_rot == 270, "P2-1 guest indoor reverse rotate steps by -90 deg", dui._cand_rot)
	dui._rotate_candidate(45)
	_assert(dui._cand_rot == 0, "P2-1 guest indoor back to 0 deg", dui._cand_rot)

	# P2-2: Async place must NOT falsely fail synchronously; freezes selection switch while pending & guards stale ACKs by gen!
	dui._cand_x2 = 2
	dui._cand_z2 = -2
	dui._shake_t = 0.0
	dui._commit_place_or_move()
	var req_id_1: String = dui._guest_pending_req_id
	_assert(not req_id_1.is_empty() and is_equal_approx(dui._shake_t, 0.0) and dui._mode == "new", "P2-2 async indoor place waits for ACK without premature failure shake", [req_id_1, dui._shake_t, dui._mode, dui._cand_check])
	_assert(k.nook_miles.home_pending.has(req_id_1), "P2-2 home_pending tracks indoor place req_id")
	# Round-4 P2-2: While req_id_1 is in-flight, switching shelf/room item or rotating MUST be frozen!
	_assert(not dui.select_shelf_item_for_test("furn_desk_lamp", -2, -2, 0), "R4 P2-2 pending op freezes select_shelf_item_for_test switch")
	dui._begin_move_existing("r3_guest_mv_stool")
	dui._rotate_candidate(90)
	_assert(dui._mode == "new" and dui._active_item_id == "furn_camp_stool" and dui._cand_rot == 0, "R4 P2-2 pending op freezes room pick and rotation", [dui._mode, dui._active_item_id, dui._cand_rot])
	# Simulate rejected ACK -> clears pending req_id & triggers real rejection shake!
	k.home_visit.ops.receive({"t": "home_op_ack", "req_id": req_id_1, "guest_fp": k.harbor_identity.fp_id, "ok": false, "code": "occupied"})
	_assert(dui._guest_pending_req_id.is_empty() and dui._shake_t > 0.0, "P2-2 rejected ACK clears pending req_id and shows rejection shake", [dui._guest_pending_req_id, dui._shake_t])
	# Re-commit place & test generation mismatch guard: a late ACK whose gen != current selection gen MUST NOT clear B's ghost or shake B!
	dui._shake_t = 0.0
	dui._rebuild_shelf_entries()
	_assert(dui.select_shelf_item_for_test("furn_camp_stool", 2, -2, 90), "P2-2 re-select refunded stool")
	dui._commit_place_or_move()
	var req_id_2: String = dui._guest_pending_req_id
	_assert(not req_id_2.is_empty() and is_equal_approx(dui._shake_t, 0.0), "P2-2 second async indoor place queued cleanly")
	# Simulate stale ACK after selection advanced to a new generation (lamp B selected)
	var saved_pending_req := req_id_2
	var saved_pending_gen: int = dui._guest_pending_gen
	dui._clear_guest_pending_op()
	_assert(dui.select_shelf_item_for_test("furn_desk_lamp", -2, -2, 0), "R4 P2-2 select lamp B on next generation")
	var lamp_b_gen: int = dui._guest_selection_gen
	_assert(lamp_b_gen > saved_pending_gen, "R4 P2-2 selection generation incremented for lamp B")
	dui._guest_pending_req_id = saved_pending_req
	dui._guest_pending_kind = "place"
	dui._guest_pending_gen = saved_pending_gen
	dui._shake_t = 0.0
	dui.notify_guest_home_op_ack({"t": "home_op_ack", "req_id": saved_pending_req, "ok": true})
	_assert(dui._mode == "new" and dui._active_item_id == "furn_desk_lamp" and dui._ghost_node != null and is_equal_approx(dui._shake_t, 0.0), "R4 P2-2 stale ok:true ACK MUST NOT clear lamp B ghost", [dui._mode, dui._active_item_id, dui._ghost_node])
	dui._guest_pending_req_id = "stale_err_req"
	dui._guest_pending_kind = "place"
	dui._guest_pending_gen = saved_pending_gen
	dui.notify_guest_home_op_ack({"t": "home_op_ack", "req_id": "stale_err_req", "ok": false})
	_assert(is_equal_approx(dui._shake_t, 0.0) and dui._active_item_id == "furn_desk_lamp", "R4 P2-2 stale ok:false ACK MUST NOT shake lamp B", [dui._shake_t, dui._active_item_id])
	# Settle req_id_2 normally in home_pending
	k.home_visit.ops.receive({"t": "home_op_ack", "req_id": req_id_2, "guest_fp": k.harbor_identity.fp_id, "ok": true})
	# Now test matching-gen ok:true ACK clears selection & ghost cleanly
	_assert(dui.select_shelf_item_for_test("furn_desk_lamp", -2, -2, 0), "P2-2 select lamp B for matching ACK")
	dui._commit_place_or_move()
	var req_id_3: String = dui._guest_pending_req_id
	_assert(not req_id_3.is_empty(), "P2-2 lamp B async place queued")
	k.home_visit.ops.receive({"t": "home_op_ack", "req_id": req_id_3, "guest_fp": k.harbor_identity.fp_id, "ok": true})
	_assert(dui._guest_pending_req_id.is_empty() and dui._mode == "none" and dui._ghost_node == null, "P2-2 ok:true ACK clears selection and ghost cleanly", [dui._guest_pending_req_id, dui._mode, dui._ghost_node])

	# Also test guest move (initial 45° snaps to 90°!) & stow async lifecycle (including pocket delivery!)
	var guest_stools_before_stow := k.pockets.count_item("furn_camp_stool")
	dui._begin_move_existing("r3_guest_mv_stool")
	_assert(dui._mode == "move" and dui._cand_rot % 90 == 0, "P2-1 existing 45° item aligned to 90° multiple on guest select", [dui._mode, dui._cand_rot])
	dui._shake_t = 0.0
	dui._commit_stow()
	var req_id_stow: String = dui._guest_pending_req_id
	_assert(not req_id_stow.is_empty() and is_equal_approx(dui._shake_t, 0.0), "P2-2 async indoor stow waits for ACK without premature failure")
	k.home_visit.ops.receive({"t": "home_op_ack", "req_id": req_id_stow, "guest_fp": k.harbor_identity.fp_id, "ok": true, "items": [{"id": "furn_camp_stool", "qty": 1}]})
	_assert(dui._guest_pending_req_id.is_empty() and dui._mode == "none" and k.pockets.count_item("furn_camp_stool") == guest_stools_before_stow + 1, "P2-2 ok:true stow ACK clears selection and returns furniture to guest pocket", [k.pockets.count_item("furn_camp_stool"), guest_stools_before_stow])

	# R4 P3-1: Indoor context menu stow visibility for guest tiers (assist hides decor & stow; full hides locked/in-use/host-owned, allows guest-placed free)
	k.home.rooms.main.items.append({"id": "furn_wooden_chair", "uid": "r4_vis_locked_ch", "x2": 2, "z2": 0, "rot": 0, "variant": "", "meta": {"locked": true}})
	k.home.rooms.main.items.append({"id": "furn_camp_stool", "uid": "r4_vis_host_stool", "x2": 0, "z2": 2, "rot": 0, "variant": "", "meta": {}})
	k.home_visit.tier = "assist"
	_assert(not k._can_show_indoor_stow_action("main", "r3_guest_mv_stool"), "R4 P3-1 assist guest hides indoor stow action")
	k.home_visit.tier = "full"
	_assert(not k._can_show_indoor_stow_action("main", "r4_vis_locked_ch"), "R4 P3-1 full guest hides indoor stow on locked furniture")
	_assert(not k._can_show_indoor_stow_action("main", "r4_vis_host_stool"), "R4 P3-1 full guest hides indoor stow on host-owned furniture")
	_assert(k._can_show_indoor_stow_action("main", "r3_guest_mv_stool"), "R4 P3-1 full guest shows indoor stow on free soft furniture")
	dui._begin_move_existing("r4_vis_host_stool")
	_assert(dui._mode == "move", "R4 P3-1 full guest can still select and move host-owned soft furniture", dui._mode)

	dui.close_mode()
	k.home_visit.finish("室内装修测试结束")
	k.harbor_net = saved_net
	net_probe.free()
	k.nook_miles.home_pending.clear()
	k.nook_miles.home_receipts.clear()
	k.nook_miles.home_recovery.clear()

	_check_r4_bypasses_and_ux(k, box_iid, box.box_id)


func _check_r4_bypasses_and_ux(k: IsleKernel, box_iid: String, box_id: String) -> void:
	const Yard := preload("res://scripts/isle/world/isle_personal_yard.gd")
	const Yards := preload("res://scripts/isle/agents/isle_yard_actions.gd")

	# --- R4 P1-1a & P1-2a & P3-1: Room Draft + Real ResidentGateway Indoor Agent decorate + Indoor Context Menu ---
	var main_items: Array = k.home.rooms.main.items
	var orig_items := main_items.duplicate(true)
	main_items.clear()
	main_items.append({"id": "furn_wooden_table", "uid": "r4_in_tbl", "x2": -4, "z2": -2, "rot": 0, "variant": "", "meta": {}})
	main_items.append({"id": box_iid, "uid": "r4_in_box", "x2": -4, "z2": -2, "rot": 0, "variant": "", "meta": {"tabletop_box_id": box_id}})
	main_items.append({"id": box_iid, "uid": "r4_in_floor_box", "x2": 1, "z2": 0, "rot": 0, "variant": "", "meta": {"tabletop_box_id": box_id}})
	main_items.append({"id": "furn_wooden_chair", "uid": "r4_in_chair_occ", "x2": -4, "z2": 2, "rot": 0, "variant": "", "meta": {}})
	main_items.append({"id": "furn_camp_stool", "uid": "r4_in_stool_free", "x2": 3, "z2": -3, "rot": 0, "variant": "", "meta": {}})

	k.pockets.slots.fill({})
	k.pockets.equipped_slot = -1
	k.pockets.add_item("furn_wooden_table", 1)
	# 1. Create room draft BEFORE guests open tabletops (valid at creation time!) and persist it so failed apply rollback preserves it
	var rd_r: Dictionary = k.session.commit_op("player", "r4_seed_draft", func() -> Dictionary:
		return k.home.renovation.add_room_draft(
			"clover", "main", "R4 冲突方案", "尝试收回并覆盖桌游",
			[
				{"kind": "stow", "uid": "r4_in_tbl"},
				{"kind": "move", "uid": "r4_in_chair_occ", "x2": -3, "z2": 2, "rot": 0},
				{"kind": "place", "item_id": "furn_wooden_table", "source": "pocket", "x2": 0, "z2": -1, "rot": 0},
			],
			k.home, k.db, {}, k.clock, "r4_draft_occ"
		)
	)
	_assert(bool(rd_r.get("ok", false)), "R4 P1-1 room draft created before tabletop opens", rd_r)
	var rd_id := String((rd_r.get("room_draft", {}) as Dictionary).get("id", ""))
	_assert(not rd_id.is_empty(), "R4 P1-1 room draft id assigned", rd_r)

	# 2. Now open HOST_HOME, push cross-zone home_active_tables & remote seated peer!
	host(k, "full")
	k.harbor_peers.add_or_update_peer({"fp_id": GUEST, "zone": "home:main", "cx": -2.0, "cz": 1.0, "seat_uid": "home:main:r4_in_chair_occ:0"})
	k.home_visit.message({"t": "home_active_tables", "tables_by_zone": {"home:main": ["r4_in_box", "r4_in_floor_box"]}})
	_assert(k.home.is_room_item_occupied("main", {"uid": "r4_in_box"}), "R4 P1-1 home_active_tables synced immediately into home._runtime_occupied_uids")
	_assert(k.home.is_room_item_group_occupied("main", main_items, 0, k.db), "R4 P1-1 parent table group reports occupied via tabletop child")

	# 3. P3-1: Host indoor stow menu hides on in-use parent table & remote-seated chair, shows on free stool
	_assert(not k._can_show_indoor_stow_action("main", "r4_in_tbl"), "R4 P3-1 host indoor menu hides stow on active tabletop parent table")
	_assert(not k._can_show_indoor_stow_action("main", "r4_in_chair_occ"), "R4 P3-1 host indoor menu hides stow on remote-seated chair")
	_assert(k._can_show_indoor_stow_action("main", "r4_in_stool_free"), "R4 P3-1 host indoor menu shows stow on free stool")

	# 4. P1-1a: Applying the room draft via _on_room_draft_apply_requested MUST reject all 3 occupied ops & keep draft intact!
	var before_draft := (k.home.rooms.main.items as Array).duplicate(true)
	k._on_room_draft_apply_requested(rd_id, {})
	_assert(k.home.rooms.main.items == before_draft, "R4 P1-1 room draft apply blocked from stowing/moving/reverse-covering active tabletop & seated chair")
	var rd_after_idx: int = k.home.renovation._find_room_draft_idx(rd_id)
	_assert(rd_after_idx >= 0 and String(k.home.renovation.room_drafts[rd_after_idx].get("status", "")) == "draft", "R4 P1-1 blocked room draft stays pending draft (not consumed)", [rd_id, rd_after_idx])
	if rd_after_idx >= 0:
		k.home.renovation.room_drafts.remove_at(rd_after_idx)

	# 5. P1-2a: Real IsleResidentGateway Agent decorate indoors MUST reject moving/stowing active parent table & reverse-covering floor box!
	var ent_h := k.enter_player_home("main")
	_assert(bool(ent_h.get("ok", false)), "R4 P1-2 host enters home:main for gateway check", ent_h)
	k.player_actor.current_anchor_pos = Vector3(1.5, 0.0, 2.5)
	var gw := k.resident_gateway
	var prev_mgr := k.villagers.manager_only
	k.villagers.manager_only = true
	var creds: Dictionary = gw.issue_credential("clover")
	var cd := {"id": 91}
	var auth_r: Dictionary = gw._handle_authenticate(cd, {"char_id": "clover", "token": creds.token, "lease_ttl_ms": 60000}, Time.get_ticks_msec())
	_assert(bool(auth_r.get("ok", false)), "R4 P1-2 gateway authenticates clover", auth_r)
	var gw_in_mv: Dictionary = gw._handle_action_submit(cd, "clover", {"request_id": "r4_in_mv", "verb": "decorate", "args": {"room": "main", "kind": "move", "uid": "r4_in_tbl", "x2": -3, "z2": -2, "rot": 0}, "epoch": gw.get_world_epoch(), "lease_id": cd.lease_id}, Time.get_ticks_msec())
	var gw_in_st: Dictionary = gw._handle_action_submit(cd, "clover", {"request_id": "r4_in_st", "verb": "decorate", "args": {"room": "main", "kind": "stow", "uid": "r4_in_tbl"}, "epoch": gw.get_world_epoch(), "lease_id": cd.lease_id}, Time.get_ticks_msec())
	var gw_in_pl: Dictionary = gw._handle_action_submit(cd, "clover", {"request_id": "r4_in_pl", "verb": "decorate", "args": {"room": "main", "kind": "place", "source": "pocket", "slot": 0, "item": k.pockets.get_slot(0), "x2": 0, "z2": -1, "rot": 0}, "epoch": gw.get_world_epoch(), "lease_id": cd.lease_id}, Time.get_ticks_msec())
	_assert(not bool(gw_in_mv.get("ok", true)) and String(gw_in_mv.get("reason", "")) == "occupied", "R4 P1-2 gateway indoor decorate move blocked on active tabletop parent table", gw_in_mv)
	_assert(not bool(gw_in_st.get("ok", true)) and String(gw_in_st.get("reason", "")) == "occupied", "R4 P1-2 gateway indoor decorate stow blocked on active tabletop parent table", gw_in_st)
	_assert(not bool(gw_in_pl.get("ok", true)) and String(gw_in_pl.get("reason", "")) == "occupied", "R4 P1-2 gateway indoor decorate reverse-host place blocked over floor tabletop box", gw_in_pl)
	_assert(k.home.rooms.main.items == before_draft, "R4 P1-2 indoor room items untouched after blocked gateway ops")
	k.exit_interior()

	# --- R4 P2-1: 45-degree 4x3 table exports bw=4,bh=3 and straightens to 90 deg (3x4) next to active tabletop ---
	var diag_items: Array = k.home.rooms.main.items
	diag_items.clear()
	diag_items.append({"id": "furn_wooden_table", "uid": "r4_diag_tbl", "x2": -5, "z2": -2, "rot": 45, "variant": "", "meta": {}})
	diag_items.append({"id": box_iid, "uid": "r4_adj_box", "x2": 1, "z2": -2, "rot": 0, "variant": "", "meta": {"tabletop_box_id": box_id}})
	k.home_visit.message({"t": "home_active_tables", "tables_by_zone": {"home:main": ["r4_adj_box"]}})
	var diag_pkt := Snapshot.pack(k)
	var diag_view := Snapshot.decode(diag_pkt.manifest, diag_pkt.blobs)
	var diag_snap_it: Dictionary = {}
	for it_v in diag_view.interiors_and_shop_chunk.home.rooms.main.items:
		if String((it_v as Dictionary).get("uid", "")) == "r4_diag_tbl":
			diag_snap_it = it_v as Dictionary
			break
	_assert(int(diag_snap_it.get("w", 0)) == 4 and int(diag_snap_it.get("h", 0)) == 4 and int(diag_snap_it.get("bw", 0)) == 4 and int(diag_snap_it.get("bh", 0)) == 3 and int(diag_snap_it.get("rot", -1)) == 45, "R4 P2-1 snapshot exports w=4,h=4 and base bw=4,bh=3 for 45-deg 4x3 table", diag_snap_it)
	k.harbor_peers.add_or_update_peer({"fp_id": GUEST, "zone": "home:main", "cx": -1.5, "cz": -1.0})
	var str_ok: Dictionary = k.home_visit.ops.authorize({
		"t": "home_op_req", "req_id": "r4_diag_straighten_90", "op": "move", "zone": "home:main",
		"guest_fp": GUEST, "cx": -1.5, "cz": -1.0,
		"args": {"pid": "r4_diag_tbl", "cx": -1.0, "cz": -1.0, "rot": 1, "w": 3, "h": 4},
	})
	_assert(bool(str_ok.get("ok", false)), "R4 P2-1 host allows straightening 45-deg 4x3 table to 90-deg (3x4) next to active tabletop", str_ok)
	var ov_no: Dictionary = k.home_visit.ops.authorize({
		"t": "home_op_req", "req_id": "r4_diag_overlap_0", "op": "move", "zone": "home:main",
		"guest_fp": GUEST, "cx": -1.5, "cz": -1.0,
		"args": {"pid": "r4_diag_tbl", "cx": -1.0, "cz": -1.0, "rot": 0, "w": 4, "h": 3},
	})
	_assert(not bool(ov_no.get("ok", true)), "R4 P2-1 host rejects rotating 4x3 table to 0 deg overlapping adjacent active tabletop", ov_no)

	# --- R4 P1-1b & P1-2b: Yard Draft adopt + Real ResidentGateway outdoor yard:hero Agent decorate ---
	# Place player_tent on a deterministic flat grass meadow north of plaza so hero yard has guaranteed plaza connectivity
	var po_y := k.tile_map.get_plaza_origin()
	var h_y := po_y - Vector2i(6, 11)
	k.session.commit_op("player", "r4_prep_yard", func() -> Dictionary:
		for x in range(h_y.x - 3, h_y.x + 14):
			for z in range(h_y.y - 3, po_y.y):
				var ex_p := k.tile_map.get_any_placement_at(x, z)
				if not ex_p.is_empty() and not IsleTileMapScript.is_building_placement_kind(String(ex_p.get("kind", ""))):
					k.tile_map.remove_placement(String(ex_p.id))
				k.tile_map.set_ground(x, z, IsleTileMapScript.Ground.GRASS)
				k.tile_map.set_height(x, z, 1)
				k.tile_map.set_path(x, z, IsleTileMapScript.PathKind.NONE)
		for pid_h in k.tile_map.placements.keys():
			var hp: Dictionary = k.tile_map.placements[pid_h]
			if String(hp.get("kind", "")) in ["player_tent", "player_house"]:
				k.tile_map.remove_placement(String(pid_h))
				break
		k.tile_map.add_placement({"id": "player_tent", "kind": "player_tent", "cx": h_y.x, "cz": h_y.y, "w": 3, "h": 3, "blocking": true})
		k.onboarding.player_tent_cell = h_y
		k.tile_nav.setup(k.tile_map)
		return {"ok": true}
	)
	var hero_yard: Dictionary = Yard.derive(k.tile_map).hero
	var y_cells: Dictionary = hero_yard.cells
	var y_2x2_candidates: Array[Vector2i] = []
	for cv in y_cells.keys():
		var c := cv as Vector2i
		var r2 := Rect2i(c, Vector2i(2, 2))
		if Yard.contains(y_cells, r2) and k.tile_map.can_place_footprint(c.x, c.y, 2, 2, true, false, "", true):
			var bd := false
			for dx in 2:
				for dz in 2:
					if k.tile_map.is_building_doorway_or_apron_cell(c.x + dx, c.y + dz):
						bd = true
			if not bd:
				y_2x2_candidates.append(c)
	var y_tbl_c := Vector2i(-1, -1)
	var y_dst_c := Vector2i(-1, -1)
	var y_peer_c := Vector2i(-1, -1)
	k.teleport_player_to_cell(po_y + Vector2i(2, 4))
	k.home_visit.active_tables_by_zone.clear()
	for c_src in y_2x2_candidates:
		k.tile_map.add_placement({"id": "_r4_probe_tbl", "kind": "furniture", "item_id": "furn_wooden_table", "cx": c_src.x, "cz": c_src.y, "w": 2, "h": 2, "rot": 0, "blocking": true, "meta": {}})
		for c_dst in y_2x2_candidates:
			if c_dst == c_src:
				continue
			var probe_p: Dictionary = Yards.plan(k, "clover", [{"room": "yard:hero", "kind": "move", "uid": "_r4_probe_tbl", "cx": c_dst.x, "cz": c_dst.y, "rot": 0}], true)
			if bool(probe_p.get("ok", false)):
				y_tbl_c = c_src
				y_dst_c = c_dst
				break
		k.tile_map.remove_placement("_r4_probe_tbl")
		if y_tbl_c.x >= 0:
			break
	for cv in y_cells.keys():
		var c := cv as Vector2i
		if y_tbl_c.x >= 0 and not Rect2i(y_tbl_c, Vector2i(2, 2)).has_point(c) and not k.tile_map.is_building_doorway_or_apron_cell(c.x, c.y) and k.tile_map.can_place_footprint(c.x, c.y, 1, 1, true, false, "", true):
			y_peer_c = c
			break
	_assert(y_tbl_c.x >= 0 and y_dst_c.x >= 0 and y_peer_c.x >= 0, "R4 P1-1/2 located yard:hero test spots", [y_tbl_c, y_dst_c, y_peer_c])
	if y_tbl_c.x >= 0 and y_dst_c.x >= 0 and y_peer_c.x >= 0:
		k.teleport_player_to_cell(k.tile_map.get_plaza_origin() + Vector2i(2, 4))
		k.home_visit.active_tables_by_zone.clear()
		var yards_cls := Yards
		var yp_r: Dictionary = k.session.commit_op("player", "r4_seed_yard", func() -> Dictionary:
			if not k.tile_map.add_placement({"id": "r4_y_tbl", "kind": "furniture", "item_id": "furn_wooden_table", "cx": y_tbl_c.x, "cz": y_tbl_c.y, "w": 2, "h": 2, "rot": 0, "blocking": true, "meta": {}}):
				return {"ok": false, "reason": "seed_tbl_failed"}
			if not k.tile_map.add_placement({"id": "r4_y_box", "kind": "furniture", "item_id": box_iid, "cx": y_tbl_c.x, "cz": y_tbl_c.y, "w": 1, "h": 1, "rot": 0, "blocking": false, "meta": {"host_pid": "r4_y_tbl", "surface_slot": 0, "local_offset": [-0.425, 0.72, -0.345], "tabletop_box_id": box_id}}):
				return {"ok": false, "reason": "seed_box_failed"}
			k.pockets.slots.fill({})
			k.pockets.equipped_slot = -1
			k.pockets.add_item("furn_desk_lamp", 1)
			k.pockets.add_item("furn_wooden_chair", 1)
			return yards_cls.propose(k, "clover", {"room": "yard:hero", "note": "挪动院子餐桌", "ops": [{"room": "yard:hero", "kind": "move", "uid": "r4_y_tbl", "cx": y_dst_c.x, "cz": y_dst_c.y, "rot": 0}]})
		)
		_assert(bool(yp_r.get("ok", false)), "R4 P1-1b yard draft proposed while table idle", yp_r)
		# Activate tabletop on r4_y_box & park remote peer on y_peer_c!
		k.home_visit.message({"t": "home_active_tables", "tables_by_zone": {"outdoors": ["r4_y_box"]}})
		k.harbor_peers.add_or_update_peer({"fp_id": GUEST, "zone": "outdoors", "cx": float(y_peer_c.x), "cz": float(y_peer_c.y), "seat_uid": ""})
		# 1. Adopting yard draft MUST fail with occupied & preserve table + box!
		var yrev_r: Dictionary = Yards.review(k, "clover", yp_r.get("draft", {}), true)
		_assert(not bool(yrev_r.get("ok", true)) and String(yrev_r.get("reason", "")) == "occupied", "R4 P1-1b yard draft adopt blocked when tabletop became active", yrev_r)
		_assert(k.tile_map.placements.has("r4_y_tbl") and int(k.tile_map.placements["r4_y_tbl"].cx) == y_tbl_c.x and k.tile_map.placements.has("r4_y_box"), "R4 P1-1b yard table & box untouched after blocked draft")
		k.tile_map.landmarks.get("yard_drafts", {}).erase("hero")
		# 2. Real gateway Agent decorate on yard:hero MUST block move/stow active table, host_pid place onto active table, and place onto remote peer cell!
		var gw_ymv: Dictionary = gw._handle_action_submit(cd, "clover", {"request_id": "r4_ymv", "verb": "decorate", "args": {"room": "yard:hero", "kind": "move", "uid": "r4_y_tbl", "cx": y_dst_c.x, "cz": y_dst_c.y, "rot": 0}, "epoch": gw.get_world_epoch(), "lease_id": cd.lease_id}, Time.get_ticks_msec())
		var gw_yst: Dictionary = gw._handle_action_submit(cd, "clover", {"request_id": "r4_yst", "verb": "decorate", "args": {"room": "yard:hero", "kind": "stow", "uid": "r4_y_tbl"}, "epoch": gw.get_world_epoch(), "lease_id": cd.lease_id}, Time.get_ticks_msec())
		var gw_yhost: Dictionary = gw._handle_action_submit(cd, "clover", {"request_id": "r4_yhost", "verb": "decorate", "args": {"room": "yard:hero", "kind": "place", "source": "pocket", "slot": 0, "item": "furn_desk_lamp", "cx": y_tbl_c.x, "cz": y_tbl_c.y, "rot": 0, "host_pid": "r4_y_tbl", "surface_slot": 1}, "epoch": gw.get_world_epoch(), "lease_id": cd.lease_id}, Time.get_ticks_msec())
		var gw_ypeer: Dictionary = gw._handle_action_submit(cd, "clover", {"request_id": "r4_ypeer", "verb": "decorate", "args": {"room": "yard:hero", "kind": "place", "source": "pocket", "slot": 1, "item": "furn_wooden_chair", "cx": y_peer_c.x, "cz": y_peer_c.y, "rot": 0}, "epoch": gw.get_world_epoch(), "lease_id": cd.lease_id}, Time.get_ticks_msec())
		_assert(not bool(gw_ymv.get("ok", true)) and String(gw_ymv.get("reason", "")) == "occupied", "R4 P1-2b gateway yard decorate move blocked on active tabletop parent table", gw_ymv)
		_assert(not bool(gw_yst.get("ok", true)) and String(gw_yst.get("reason", "")) == "occupied", "R4 P1-2b gateway yard decorate stow blocked on active tabletop parent table", gw_yst)
		_assert(not bool(gw_yhost.get("ok", true)) and String(gw_yhost.get("reason", "")) == "occupied", "R4 P1-2b gateway yard decorate place onto active tabletop host_pid blocked", gw_yhost)
		_assert(not bool(gw_ypeer.get("ok", true)) and String(gw_ypeer.get("reason", "")) in ["occupied", "overlaps_player"], "R4 P1-2b gateway yard decorate place onto remote peer cell blocked", gw_ypeer)
		k.tile_map.remove_placement("r4_y_box")
		k.tile_map.remove_placement("r4_y_tbl")

	# Clean restore
	k.villagers.manager_only = prev_mgr
	k.autonomy.release("clover", "agent")
	var restore_items: Array = k.home.rooms.main.items
	restore_items.clear()
	for it_o in orig_items:
		restore_items.append(it_o)
	k.home_visit.active_tables_by_zone.clear()
	k._sync_all_home_runtime_occupied_uids()
	k.harbor_peers.clear_all_peers()
	k.home_visit.mode = ""
	k.home_visit.ready = false
	k.session.hosting_home = false


class _OnlineNetProbe extends IsleHarborNetClient:
	func is_connected_online() -> bool:
		return true
