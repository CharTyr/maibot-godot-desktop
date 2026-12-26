extends "res://tools/home_visit_fixture.gd"


func check(k: IsleKernel) -> void:
	for i in 35:
		k.mailbox.append_note({"note_id":str(i),"text":"\n\t"+"花".repeat(125),"author_fp":GUEST})
	_assert(k.mailbox.bulletin_notes.size() == 32 and k.mailbox.bulletin_notes.front().note_id == "3","bounded notes")
	_assert(k.mailbox.bulletin_notes.back().text == "花".repeat(120),"clean Unicode")
	k.harbor_identity.set_blocked(GUEST,true)
	_assert(k.home_visit.visible_notes().is_empty(),"block filtering")
	k.harbor_identity.set_blocked(GUEST,false)
	k.ui_root.open_bulletin()
	_assert(k.ui_root.mailbox_modal._active_tab == 2,"not inbox")
	k.ui_root.mailbox_modal._switch_tab(0)
	_assert(k.ui_root.mailbox_modal._active_tab != 0,"no inbox shortcut")
	k.ui_root.close_all_modals()
	var c := k.villagers.cabin
	var id := ""
	for iid in c.stock:
		if c.sales_room(iid) in ["left","right"]:
			id = iid
			break
	_assert(id != "","stock fixture")
	if id == "":
		return
	var zone := "cabin:"+c.sales_room(id)
	host(k,"default",zone)
	var req := {"t":"shop_buy_req","guest_fp":GUEST,"zone":zone,"tx_id":"first","unit_id":c.stock[id],"price_g":int(k.db.get_item(id).buy_price),"item_id":id}
	var first := k.home_visit.ops.authorize(req)
	_assert(first.ok and not c.stock.has(id),"atomic shelf",first)
	req.recovery = true
	var terminal := first.duplicate(true)
	terminal.erase("patch")
	_assert(k.home_visit.ops.authorize(req) == terminal,"recovery replays terminal without layout")
	var scope := k.home_visit.ops._room()
	var room: String = k.harbor_net.current_room_id
	var board: Dictionary = k.tile_map.placements.plaza_bulletin
	k.harbor_peers.add_or_update_peer({"fp_id":GUEST,"zone":"outdoors","cx":board.cx,"cz":board.cz})
	for name in [room,"home-NEXT123"]:
		k.harbor_net.current_room_id = name
		for n in 40:
			var note := {"text":"visitor","author_fp":GUEST,"note_id":"%s_%d"%[name,n]}
			var result := k.home_visit.ops.authorize({"t":"home_op_req","guest_fp":GUEST,"zone":"outdoors",
				"req_id":str(n),"op":"bulletin_post","args":{"note":note},"cx":board.cx,"cz":board.cz})
			_assert(result.ok and result.has("patch"),"committed note and emitted patch",result)
	k.harbor_net.current_room_id = room
	k.nook_miles.from_dict(k.nook_miles.to_dict().duplicate(true))
	var ledger := k.nook_miles.home_receipts
	_assert(ledger.size() == 81 and not JSON.stringify(ledger).contains('"patch"'),"only compact terminal data survives reload")
	_assert(k.home_visit.ops.authorize(req) == terminal,"unresolved receipt survives many operations and reload")
	ledger[(scope+"|"+GUEST+"|tx_id|first").sha256_text()] = first
	k.home_visit.ops.release_room(scope)
	_assert(ledger.size() == 40 and ledger.values().all(func(row): return row.scope != scope),"release only finalized room")
	k.harbor_peers.add_or_update_peer({"fp_id":GUEST,"zone":zone,"cx":0,"cz":0})
	req.tx_id = "second"
	_assert(not k.home_visit.ops.authorize(req).ok,"unknown recovery denied")
	req.recovery = false
	_assert(not k.home_visit.ops.authorize(req).ok,"one winner")
	var wire := {"t":"shop_buy_req","tx_id":"delayed","price_g":500,"unit_id":"cabin_77"}
	var entry := {"room":k.home_visit.ops._room(),"room_id":k.harbor_net.current_room_id,"wire":wire,"expected":"furn_camp_stool"}
	k.nook_miles.home_pending.delayed = entry
	var saved: Dictionary = k.nook_miles.to_dict()
	k.nook_miles.from_dict(saved)
	_assert(k.nook_miles.home_pending.has("delayed"),"reservation survives reload")
	var balance := k.wallet.pocket_bells + k.wallet.abd_bells
	k.home_visit._settle({"home_pending_ids":["delayed"],"home_receipts":[]})
	k.home_visit._settle({"home_pending_ids":[],"home_receipts":[]})
	_assert(k.nook_miles.home_pending.has("delayed") and k.wallet.pocket_bells + k.wallet.abd_bells == balance,"ambiguous outcome is not a refund")
	for i in k.pockets.capacity:
		if k.pockets.count_free_slots() == 0:
			break
		k.pockets.add_item("furn_camp_stool",1)
	var before := k.home.storage_items.size() + k.home.migration_overflow.size()
	var ack := {"t":"shop_buy_ack","guest_fp":k.harbor_identity.fp_id,"tx_id":"delayed","unit_id":"cabin_77","price_g":500,"ok":true,"item":{"id":"furn_camp_stool","qty":1}}
	k.home_visit.ops.receive(ack)
	k.home_visit.ops.receive(ack)
	_assert(not k.nook_miles.home_pending.has("delayed") and k.home.storage_items.size()+k.home.migration_overflow.size() == before+1,"full pocket and duplicate approval")
