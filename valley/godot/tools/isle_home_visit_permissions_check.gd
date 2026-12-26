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
			var res := k.home_visit.ops._indoor({"zone":"home:main","cx":-1,"cz":0,"op":action,"args":{"pid":"desk","cx":0,"cz":0}})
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
	k.harbor_peers.add_or_update_peer({"fp_id":GUEST,"zone":"outdoors","held_tool":"camp_axe_iron"})
	for i in 4:
		msg.req_id = "wood%d" % i
		var ack := k.home_visit.ops.authorize(msg)
		_assert(ack.ok == (i < 3) and k.tile_map.placements.has(tree.id),"three chops, never fell",ack)
