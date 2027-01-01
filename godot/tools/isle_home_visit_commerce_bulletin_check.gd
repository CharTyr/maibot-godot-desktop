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
	var first: Dictionary = k.home_visit.ops.authorize(req)
	_assert(first.ok and not c.stock.has(id),"atomic shelf",first)
	req.recovery = true
	var terminal: Dictionary = first.duplicate(true)
	terminal.erase("patch")
	_assert(k.home_visit.ops.authorize(req) == terminal,"recovery replays terminal without layout")
	var scope: String = String(k.home_visit.ops._room())
	var room: String = k.harbor_net.current_room_id
	var board: Dictionary = k.tile_map.placements.plaza_bulletin
	k.harbor_peers.add_or_update_peer({"fp_id":GUEST,"zone":"outdoors","cx":board.cx,"cz":board.cz})
	for name in [room,"home-NEXT123"]:
		k.harbor_net.current_room_id = name
		for n in 40:
			var note := {"text":"visitor","author_fp":GUEST,"note_id":"%s_%d"%[name,n]}
			var result: Dictionary = k.home_visit.ops.authorize({"t":"home_op_req","guest_fp":GUEST,"zone":"outdoors",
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
	_check_visitor_cabin_facts_and_ledger_isolation(k)


func _check_visitor_cabin_facts_and_ledger_isolation(k: IsleKernel) -> void:
	# Reset host mode, seed pocket & bells, pack clean host snapshot
	k.home_visit.mode = ""
	k.home_visit.ready = false
	k.session.hosting_home = false
	k.harbor_net.current_room_id = ""
	k.pockets.slots.fill({})
	k.pockets.equipped_slot = -1
	k.pockets.add_item("fruit_apple", 2)
	k.wallet.credit_bells(20000, true)
	var host_cabin := k.villagers.cabin
	if not host_cabin.known.has("furn_wooden_chair"):
		host_cabin.known.append("furn_wooden_chair")
	var packet := Snapshot.pack(k)
	var view := Snapshot.decode(packet.manifest, packet.blobs)
	_assert(not view.is_empty(), "cabin visitor test snapshot decoded")
	if view.is_empty():
		return

	# Enter VISIT_HOME and host's Partner Cabin front lobby (cabin:main)
	k.home_visit.mode = "VISIT_HOME"
	k.home_visit.ready = true
	k.home_visit.facts.clear()
	k.harbor_net.current_room_id = "home-CABIN1"
	_assert(k.home_visit.scene.install(k, view), "visit scene installed for cabin checks")
	Guest.bind_scene(k, true, true)
	var cat := ValleyCatalogScript.new()
	cat.load_all()
	k.interior_stage.catalog = cat
	k.CabinUi.enter(k)
	_assert(k.interior_stage.is_active and k.multiplayer_zone() == "cabin:main", "visitor entered cabin:main")

	# Counter click & partner menu isolation: visitor sees only cabin_sell, never catalog/ledger/shop_menu
	var counter_ent: Dictionary = k.interior_stage.get_furniture_entry("counter")
	var counter_acts := k._build_indoor_furniture_actions(counter_ent, counter_ent.get("world_pos", Vector3.ZERO) as Vector3, true)
	_assert(counter_acts.size() == 1 and String(counter_acts[0].get("kind", "")) == "cabin_sell", "visitor cabin:main counter offers cabin_sell only", counter_acts)
	var npc_acts := k._build_indoor_npc_actions({"npc_id": "starter_uchi", "pos": Vector3.ZERO}, true)
	_assert(npc_acts.size() == 1 and String(npc_acts[0].get("kind", "")) == "cabin_sell", "visitor cabin:main partner actions hide partner_shop_menu", npc_acts)
	k.CabinUi.open_ledger(k)
	_assert(not (k.ui_root.has_modal_built("cabin_ledger_modal") and k.ui_root.cabin_ledger_modal.is_open), "visitor CabinUi.open_ledger blocked")
	k.CabinUi.list_items(k, false)
	_assert(not (k.ui_root.has_modal_built("cabin_ledger_modal") and k.ui_root.cabin_ledger_modal.is_open), "visitor CabinUi.list_items(catalog) blocked")
	k._open_partner_shop_menu()
	_assert(not k.ui_root.dialogue.is_open, "visitor _open_partner_shop_menu blocked")

	# Visitor opens sell ledger: only "sell" tab visible; catalog & ledger hidden and data stripped
	k.CabinUi.list_items(k, true)
	var ledger: IsleCabinLedgerModal = k.ui_root.cabin_ledger_modal
	_assert(ledger != null and ledger.is_open and ledger.active_tab == "sell", "visitor sell ledger opens on sell tab")
	_assert(ledger.get_visible_tab_ids() == ["sell"] and ledger._tab_rects.size() == 1, "visitor ledger hides catalog & ledger tabs", ledger.get_visible_tab_ids())
	_assert(ledger.catalog_entries.is_empty() and ledger.ledger_entries.is_empty() and ledger.ledger_stored_count == 0, "visitor ledger exposes zero host warehouse/catalog data")
	for vp in [Vector2(660, 414), Vector2(540, 360), Vector2(440, 276)]:
		ledger.size = vp
		ledger._layout_dirty = true
		ledger._compute_layout()
		var bounds := Rect2(Vector2.ZERO, vp)
		var pr: Rect2 = ledger._panel_rect
		var fits := bounds.encloses(pr) and pr.encloses(ledger._close_rect) and pr.encloses(ledger._body_rect) and pr.encloses(ledger._cta_rect) and ledger._tab_rects.size() == 1 and pr.encloses(ledger._tab_rects[0])
		if ledger._aux_btn_rect.has_area():
			fits = fits and pr.encloses(ledger._aux_btn_rect) and not ledger._aux_btn_rect.intersects(ledger._cta_rect)
		_assert(fits, "visitor single-tab ledger layout fits cleanly at %dx%d" % [int(vp.x), int(vp.y)], [pr, ledger._tab_rects, ledger._cta_rect])
	ledger.close_modal()

	# 1. Selling in cabin:main records home_visit.facts["购物"] = true and does NOT pollute temp k.villagers.life
	var apple_slot := 0
	var apple_item: Dictionary = k.pockets.get_slot(apple_slot)
	var sell_r: Dictionary = k.session.commit_op("player", "cabin_trade", func() -> Dictionary:
		return k.Cabin.sell(k, apple_slot, apple_item, false)
	)
	_assert(bool(sell_r.get("ok", false)) and int(sell_r.get("price", 0)) > 0, "visitor sell_pocket succeeds in cabin:main", sell_r)
	_assert(bool(k.home_visit.facts.get("购物", false)), "visitor sell_pocket marks home_visit.facts['购物']")
	_assert(k.villagers.life.entries.is_empty(), "visitor sell_pocket does not pollute temp k.villagers.life", k.villagers.life.entries)

	# 1b. P2-7 rollback guard: forced commit_op rollback MUST NOT leak home_visit.facts["购物"] for any of the 4 trade paths!
	var orig_session := k.home_visit.scene.original.session as IsleSession
	var fail_guard := _FailValidator.new()
	orig_session.register_module("_test_fail_guard", fail_guard)
	k.pockets.add_item("fruit_apple", 2)
	var rb_slot := -1
	for si in range(k.pockets.slots.size()):
		if String(k.pockets.get_slot(si).get("id", "")) == "fruit_apple":
			rb_slot = si
			break
	_assert(rb_slot >= 0, "seeded apple for rollback test")
	var rb_item := k.pockets.get_slot(rb_slot)
	var rb_bells_before := k.wallet.pocket_bells + k.wallet.abd_bells
	var rb_qty_before := k.pockets.count_item("fruit_apple")

	# Single sell via CabinUi.trade under forced rollback
	k.home_visit.facts.clear()
	k.CabinUi.trade(k, {"slot": rb_slot, "item": rb_item, "id": "fruit_apple", "price": k.Cabin.sell_quote(k, rb_item)})
	_assert(not k.home_visit.facts.has("购物"), "single sell rollback never leaks facts['购物']", k.home_visit.facts)
	_assert(k.wallet.pocket_bells + k.wallet.abd_bells == rb_bells_before and k.pockets.count_item("fruit_apple") == rb_qty_before, "single sell rolled back bells and pockets")

	# Batch sell via CabinUi.sell_batch under forced rollback
	k.home_visit.facts.clear()
	k.CabinUi.sell_batch(k, [{"slot": rb_slot, "item": rb_item, "qty": 1}])
	_assert(not k.home_visit.facts.has("购物"), "batch sell rollback never leaks facts['购物']", k.home_visit.facts)
	_assert(k.wallet.pocket_bells + k.wallet.abd_bells == rb_bells_before and k.pockets.count_item("fruit_apple") == rb_qty_before, "batch sell rolled back bells and pockets")

	# 2. Switch to cabin:clothes; test rollback on mannequin buy & fitting room checkout, then verify committed writes!
	k.interior_stage.switch_room("clothes")
	_assert(k.multiplayer_zone() == "cabin:clothes", "visitor switched to cabin:clothes")
	var vc := k.villagers.cabin
	var g1 := ""
	var d1 := 0
	var g2 := ""
	var d2 := 0
	for gid_v in vc.rooms.clothes:
		var gid := String(gid_v)
		if not vc.stock.has(gid):
			continue
		for dv in k.Cabin.legal_dyes_for_item(k.db, gid):
			if not k.closet.owns(gid, dv):
				if g1.is_empty():
					g1 = gid
					d1 = dv
				elif gid != g1 and g2.is_empty():
					g2 = gid
					d2 = dv
				break
		if not g1.is_empty() and not g2.is_empty():
			break
	_assert(not g1.is_empty() and not g2.is_empty(), "found two unowned garments in visited cabin:clothes")

	# Mannequin buy via CabinUi.trade under forced rollback
	k.home_visit.facts.clear()
	k.CabinUi.trade(k, {"id": g1, "uid": String(vc.stock[g1]), "dye": d1, "wear_now": false})
	_assert(not k.home_visit.facts.has("购物"), "mannequin buy rollback never leaks facts['购物']", k.home_visit.facts)
	_assert(not k.closet.owns(g1, d1) and k.wallet.pocket_bells + k.wallet.abd_bells == rb_bells_before, "mannequin buy rolled back closet and bells")

	# Fitting room checkout via CabinUi.checkout_fitting_room under forced rollback
	k.home_visit.facts.clear()
	var rb_fit: Dictionary = k.CabinUi.checkout_fitting_room(k, [{"id": g2, "dye": d2}], {}, {}, false)
	_assert(not bool(rb_fit.get("ok", false)) and String(rb_fit.get("status", "")) == "rolled_back", "fitting room checkout rolled back under guard", rb_fit)
	_assert(not k.home_visit.facts.has("购物"), "fitting room rollback never leaks facts['购物']", k.home_visit.facts)
	_assert(not k.closet.owns(g2, d2) and k.wallet.pocket_bells + k.wallet.abd_bells == rb_bells_before, "fitting room rolled back closet and bells")

	# Disarm forced rollback and verify committed mannequin buy, fitting room checkout, and batch sell mark facts["购物"]!
	fail_guard.should_fail = false
	orig_session._modules.erase("_test_fail_guard")
	orig_session._module_order.erase("_test_fail_guard")

	k.home_visit.facts.clear()
	k.CabinUi.trade(k, {"id": g1, "uid": String(vc.stock[g1]), "dye": d1, "wear_now": false})
	_assert(k.closet.owns(g1, d1), "visitor buys mannequin garment into own closet via CabinUi.trade")
	_assert(bool(k.home_visit.facts.get("购物", false)), "committed mannequin buy marks home_visit.facts['购物']")
	_assert(k.villagers.life.entries.is_empty(), "visitor mannequin buy does not pollute temp k.villagers.life", k.villagers.life.entries)

	k.home_visit.facts.clear()
	var buy_g2: Dictionary = k.CabinUi.checkout_fitting_room(k, [{"id": g2, "dye": d2}], {}, {}, false)
	_assert(bool(buy_g2.get("ok", false)) and k.closet.owns(g2, d2), "visitor fitting room checkout grants garment into own closet", buy_g2)
	_assert(bool(k.home_visit.facts.get("购物", false)), "committed fitting room checkout marks home_visit.facts['购物']")
	_assert(k.villagers.life.entries.is_empty(), "visitor fitting room checkout does not pollute temp k.villagers.life", k.villagers.life.entries)

	k.interior_stage.switch_room("main")
	k.home_visit.facts.clear()
	k.CabinUi.sell_batch(k, [{"slot": rb_slot, "item": k.pockets.get_slot(rb_slot), "qty": 1}])
	_assert(bool(k.home_visit.facts.get("购物", false)), "committed batch sell marks home_visit.facts['购物']")

	# Restore home scene and verify host still sees all 3 tabs on home island
	k.exit_interior()
	k.home_visit.scene.restore(k)
	k.home_visit.mode = ""
	k.home_visit.ready = false
	Guest.bind_scene(k, false, true)
	k.CabinUi.list_items(k, true)
	_assert(ledger.is_open and ledger.get_visible_tab_ids() == ["sell", "catalog", "ledger"] and ledger._tab_rects.size() == 3, "host home island ledger retains all 3 tabs", ledger.get_visible_tab_ids())
	ledger.close_modal()


class _FailValidator extends RefCounted:
	var should_fail := true
	func export_state() -> Dictionary:
		return {}
	func import_state(_d: Dictionary) -> void:
		pass
	func validate_state() -> Array[String]:
		var errs: Array[String] = []
		if should_fail:
			errs.append("forced_test_rollback")
		return errs
