extends "res://tools/tabletop_harbor_e2e_driver.gd"

var original
var replies := []
var furniture_before := []


func _execute_op(k: Node, op: String, cmd: Dictionary) -> Dictionary:
	var visit = k.home_visit
	var net = k.harbor_net
	match op:
		"gift_crash":
			var reason := "reserve_tabletop_claim" if cmd.has("uid") else "harbor_drop_escrow"
			k.harbor_shared_items.session.event_bus.transaction_committed.connect(func(name, _revision):
				if name == reason:
					print("GIFT_BARRIER ",reason)
					OS.delay_msec(20000))
			if cmd.has("uid"):
				return k.harbor_shared_items.claim_ground_drop(cmd.uid,k.get_player_cell())
			var slot := _find_pocket_slot(k,IsleUgcRegistryScript.tabletop_box_item_id(cmd.box))
			return k.harbor_shared_items.drop_gift_from_pocket(slot,k.get_player_cell(),Vector2i.DOWN)
		"gift_audit":
			var m = k.nook_miles
			return {"ok":true,"counts":cmd.boxes.map(func(id): return k.pockets.count_item(IsleUgcRegistryScript.tabletop_box_item_id(id))),
				"escrow":m.harbor_escrow.size(),"reserved":m.gift_reservations.size(),"unsettled":m.unsettled_deliveries.size(),
				"routes":m.home_recovery.size(),"errors":_server_errors_log,
				"welcomes":_welcome_log.map(func(x): return x.get("gift_status",{}))}
		"gift_meet":
			var cell: Vector2i = k._find_nearest_walkable_dry_cell(k.tile_map,k.tile_map.get_airport_tile()+Vector2i(0,-3))
			k.teleport_player_to_cell(cell)
			k._sync_harbor_local_move()
			await create_timer(0.35).timeout
			return {"ok":true}
		"gift_reclaim":
			var result: Dictionary = k.harbor_shared_items.claim_ground_drop(cmd.uid,k.get_player_cell())
			var restored := await _wait_until(func(): return k.nook_miles.harbor_escrow.is_empty() and _find_pocket_slot(k,IsleUgcRegistryScript.tabletop_box_item_id(cmd.box)) >= 0,6)
			return {"ok":result.ok and restored}
		"gift_observe":
			var seen := await _wait_until(func(): return _drops_claimed_log.any(func(m): return m.drop_uid == cmd.uid),5)
			return {"ok":seen and not _drops_claimed_log.any(func(m): return m.drop_uid == cmd.uid and (m.has("private_rules") or JSON.stringify(m).contains(cmd.source)))}
		"gift_readonly":
			var meta: Dictionary = k.ugc_registry.get_tabletop_box_meta(cmd.box)
			var view: Dictionary = k.ugc_registry.get_tabletop_box_play_view(cmd.box,k.harbor_identity.fp_id)
			return {"ok":view.ok and not meta.can_edit and meta.license == "play_only" and not view.box.can_copy and not view.box.can_remix and view.box.edit_source_stripped}
		"home_seed_table":
			var items: Array = k.home.rooms.main.items
			items.append({"id":"furn_wooden_table","uid":"visit_table","x2":-3,"z2":0,"rot":0,"meta":{}})
			items.append({"id":"furn_desk_lamp","uid":"visit_lamp","x2":-2,"z2":1,"rot":0,"meta":{"locked":true}})
			furniture_before = items.duplicate(true)
			return {"ok":k.home.surface_indices(items,items.size()-2,k.db).has(items.size()-1)}
		"home_locked_group":
			await create_timer(0.45).timeout
			for action in ["move","rotate","stow"]:
				var id := "locked_" + String(action)
				net.send_home({"t":"home_op_req","op":action,"zone":"home:main","req_id":id,"args":{"pid":"visit_table","cx":0,"cz":0}})
				var denied := await _wait_until(func(): return replies.any(func(r): return r.get("req_id") == id and r.code in ["occupied","protected"]),4)
				if not denied:
					return {"ok":false,"action":action,"acks":replies,"errors":_server_errors_log}
			return {"ok":true}
		"home_check_group":
			return {"ok":not furniture_before.is_empty() and furniture_before == k.home.rooms.main.items}
		"home_drop_publish_echo":
			var old: String = visit.manifest_hash
			net.home_message.disconnect(visit.message)
			k.tile_map.island_name = "晚到岛"
			visit._publish(false)
			var sent := await _wait_until(func(): return not visit._pending_publish.is_empty(),5)
			await create_timer(0.5).timeout
			net.home_message.connect(visit.message)
			if not sent or visit.manifest_hash != old:
				return {"ok":false,"reason":"send_is_not_ack"}
			var confirmed := await _wait_until(func(): return visit.manifest_hash != old and visit._pending_publish.is_empty(),16)
			return {"ok":confirmed,"hash":visit.manifest_hash}
		"home_pause_authority":
			net.home_message.disconnect(visit.message)
			net.home_message.connect(func(m):
				if m.t == "shop_buy_req":
					replies.append(m))
			return {"ok":true}
		"home_forwarded":
			return {"ok":await _wait_until(func(): return replies.any(func(r): return r.get("tx_id") == cmd.id),5)}
		"home_reboot_state":
			var pending: Dictionary = k.nook_miles.home_pending
			return {"ok":true,"pending":pending.keys(),"routes":k.nook_miles.home_recovery.keys(),"money":k.wallet.pocket_bells+k.wallet.abd_bells,"pockets":_summarize_pockets(k),"recovery":visit._recovering,"welcomes":_welcome_log.map(func(w): return w.get("room_id",""))}
		"home_place_box","home_pocket_box":
			var box := IsleTabletopStarterScript.load_tidebridge_full_box()
			box.box_id = "box_visit_private" if op == "home_place_box" else cmd.get("id","box_private_" + _role)
			box.license = "play_only"
			box.erase("lineage")
			var saved: Dictionary = k.ugc_registry.register_tabletop_box(box,k.harbor_identity.fp_id,"host")
			if not saved.ok:
				return saved
			var item: String = k.ugc_registry.ensure_tabletop_box_runtime_item(box.box_id)
			if op == "home_pocket_box":
				var granted: Dictionary = k.grant_tabletop_box_to_pocket(box.box_id)
				return {"ok":granted.ok,"id":box.box_id,"source":k.ugc_registry.tabletop_boxes[box.box_id].manifest_hash}
			var placed: bool = k.tile_map.add_placement({"id":"visit_game","kind":"furniture","item_id":item,
				"cx":12,"cz":12,"w":1,"h":1,"rot":0,"meta":{"tabletop_box_id":box.box_id}})
			return {"ok":placed,"source":k.ugc_registry.tabletop_boxes[box.box_id].manifest_hash}
		"home_spectate":
			var joined: Dictionary = await super._execute_op(k,"send_table_join",{"table_id":cmd.table_id,"role":"spectator"})
			var ready := await _wait_until(func(): return k._harbor_active_table_box.get("box_id") == cmd.box,8)
			return {"ok":joined.ok and ready and not k._harbor_active_table_box.games[0].has("rules"),"errors":_server_errors_log}
		"home_play_box":
			var acts: Array[Dictionary] = []
			var p: Dictionary = k.tile_map.placements.visit_game
			k._append_tabletop_box_context_actions(acts,p.meta.tabletop_box_id,p.id,Vector3.ZERO,Vector3.ZERO)
			if acts.is_empty() or acts[0].kind != "home_table_open":
				return {"ok":false,"actions":acts}
			var count := _table_view_log.size()
			k._execute_world_action(acts[0])
			var opened := await _wait_until(func(): return _table_view_log.size() > count and not k._harbor_active_table_box.is_empty(),8)
			return {"ok":opened,"errors":_server_errors_log,"table_id":k._harbor_active_table_id,
				"public_hash":acts[0].manifest_hash,"rules":k._harbor_active_table_box.get("games",[{}])[0].has("rules")}
		"home_prepare":
			original = k.tile_map
			k.clock.fixed_offset_sec += (12-int(k.clock.get_datetime().hour))*3600
			net.home_message.connect(func(m):
				if m.t in ["shop_buy_ack","home_op_ack","home_closed"]:
					replies.append(m))
			return k.session.commit_op("test","visit_seed",func():
				k.wallet.credit_bells(90000,true)
				k.pockets.add_item("fruit_apple",2)
				return k.harbor_identity.ensure_identity())
		"home_open","home_join":
			var start: Dictionary = visit.start(op == "home_open",cmd.get("code",""),true)
			var ok := await _wait_until(func(): return visit.ready or visit.mode == "",30)
			return {"ok":ok and visit.ready,"start":start,"fp":k.harbor_identity.fp_id,"code":net.current_passcode,"hash":visit.manifest_hash,"offline":net.offline_reason,"errors":_server_errors_log,"failed":_blob_failed_log}
		"home_state":
			return {"ok":true,"zone":k.multiplayer_zone(),"tier":visit.tier,"peers":_summarize_peers(k),"receipts":replies,"notes":visit.visible_notes(),"pending":k.nook_miles.home_pending.size(),"money":k.wallet.pocket_bells+k.wallet.abd_bells,"mode":visit.mode,"fenced":original.write_fence,"temporary":k.session.is_ephemeral_scene,"restored":original==k.tile_map,"name":k.tile_map.island_name,"pockets":_summarize_pockets(k),"stock":k.villagers.cabin.stock,"manifest":visit.manifest_hash,"fruit":k.tile_map.placements.get(cmd.get("pid",""),{}).get("fruit_count",-1),"errors":_server_errors_log,"escrow":k.nook_miles.harbor_escrow.size(),"drops":k.harbor_shared_items.get_ground_drops_copy(),"recover":visit._recovering,"resumed":net.last_resumed,"connected":net.is_connected_online()}
		"home_tier":
			return {"ok":visit.set_tier(cmd.fp,cmd.level)}
		"home_private":
			return k.enter_player_home()
		"home_lost_ack":
			net.home_message.disconnect(visit.message)
			var order: Dictionary = visit.ops.buy(cmd.iid,cmd.uid)
			if not order.ok:
				net.home_message.connect(visit.message)
				return order
			var received := await _wait_until(func(): return replies.any(func(r): return r.get("tx_id") == order.id and r.ok),6)
			if cmd.get("crash",false):
				return {"ok":received and k.nook_miles.home_pending.has(order.id),"id":order.id}
			net.home_message.connect(visit.message)
			if not received:
				return {"ok":false,"reason":"not_approved","acks":replies,"errors":_server_errors_log}
			var reserved: bool = k.nook_miles.home_pending.has(order.id)
			if cmd.get("return_early",false):
				visit.finish()
				return {"ok":reserved,"id":order.id}
			net._ws.close(4001,"ack_loss")
			net._ws.poll()
			var repaired := await _wait_until(func(): return net.last_resumed and net.is_connected_online() and not k.nook_miles.home_pending.has(order.id),15)
			return {"ok":reserved and repaired,"id":order.id,"reserved":reserved,"state":net.net_state,"ws":net._ws.get_ready_state() if net._ws != null else -1,"repaired":repaired,"resumed":net.last_resumed,"connected":net.is_connected_online(),"errors":_server_errors_log,"offline":net.offline_reason,"pending":k.nook_miles.home_pending.keys(),"welcome_count":_welcome_log.size(),"receipts":_welcome_log.back().get("home_receipts",[]),"mode":visit.mode}
		"home_board":
			var board: Dictionary = k.tile_map.placements.plaza_bulletin
			k.teleport_player_to_cell(k._find_nearest_walkable_dry_cell(k.tile_map,Vector2i(board.cx,board.cz+1)))
			k._sync_harbor_local_move()
			await create_timer(0.35).timeout
			return visit.ops.edit_note("bulletin_post",{"text":"来访\t留念"})
		"home_ecology":
			for p in k.tile_map.placements.values():
				if k.trees.is_fruit_tree(p) and int(p.get("growth_stage",4)) == 4 and int(p.get("fruit_count",3)) > 0:
					var cell: Vector2i = k._find_nearest_walkable_dry_cell(k.tile_map,Vector2i(p.cx,p.cz))
					k.teleport_player_to_cell(cell)
					k._sync_harbor_local_move()
					await create_timer(0.35).timeout
					var sent: Dictionary = visit.ops.request("shake_tree",{"pid":p.id,"cx":p.cx,"cz":p.cz})
					if not sent.ok:
						return sent
					var accepted := await _wait_until(func(): return replies.any(func(r): return r.get("req_id") == sent.id and r.ok and r.items.size() > 0),6)
					return {"ok":accepted,"pid":p.id,"acks":replies}
			return {"ok":false,"reason":"no_fruit_fixture"}
		"home_illegal":
			return {"ok":net.send_home({"t":"home_op_req","op":"stow","zone":"outdoors","req_id":"forbidden1","args":{"pid":"plaza_bench"}})}
		"home_shop":
			if k.multiplayer_zone() != "cabin:left":
				if k.interior_stage.is_active:
					k.exit_interior()
				k.CabinUi.enter(k)
				var change: Dictionary = k.interior_stage.switch_room("left")
				if not change.ok:
					return change
			visit.sync_zone()
			await create_timer(0.4).timeout
			var c = k.villagers.cabin
			for id in c.rooms.furniture:
				if c.stock.has(id):
					return {"ok":k.multiplayer_zone() == "cabin:left","iid":id,"uid":c.stock[id],"price":k.db.get_item(id).buy_price}
			return {"ok":false}
		"home_buy":
			return visit.ops.buy(cmd.iid,cmd.uid)
		"home_out":
			if k.interior_stage.is_active:
				k.exit_interior()
			k._sync_harbor_local_move()
			return {"ok":true}
		"home_grace":
			net._ws.close(4001,"test")
			return {"ok":await _wait_until(func(): return net.last_resumed and net.is_connected_online(),15)}
		"home_sell":
			var slot := _find_pocket_slot(k,"fruit_apple")
			if slot < 0:
				return {"ok":false,"reason":"missing_fixture"}
			k.CabinUi.enter(k)
			var item: Dictionary = k.pockets.get_slot(slot)
			var quote: int = k.Cabin.sell_quote(k,item)
			var result: Dictionary = k.session.commit_op("player","cabin_trade",func(): return k.Cabin.sell(k,slot,item,false))
			result.quote = quote
			k.exit_interior()
			return result
		"home_clothes":
			k.CabinUi.enter(k)
			k.interior_stage.switch_room("clothes")
			var c = k.villagers.cabin
			for gid in c.rooms.clothes:
				for dye in c.legal_dyes_for_item(k.db,gid):
					if not k.closet.owns(gid,dye) and c.stock.has(gid):
						var uid: String = c.stock[gid]
						var res: Dictionary = k.session.commit_op("player","cabin_trade",func(): return c.buy_wearable_to_closet(k,gid,uid,dye,false))
						k.exit_interior()
						return {"ok":res.ok and k.closet.owns(gid,dye) and c.stock.get(gid) == uid,"result":res}
			return {"ok":false,"reason":"no_wearable"}
		"home_drop":
			var slot := _find_pocket_slot(k,"fruit_apple")
			return k.harbor_shared_items.drop_gift_from_pocket(slot,k.get_player_cell(),Vector2i.DOWN)
		"home_end":
			visit.finish()
			return {"ok":true}
		"home_finalized":
			var gifts := _find_pocket_slot(k,IsleUgcRegistryScript.tabletop_box_item_id(cmd.box))
			return {"ok":k.nook_miles.home_receipts.is_empty() and gifts >= 0 and k.nook_miles.harbor_escrow.is_empty(),"ledger":k.nook_miles.home_receipts.size(),"slot":gifts}
		"home_idle":
			var idle := await _wait_until(func():
				return visit.mode == "" and visit._recovering == "" and (cmd.get("allow_pending",false) or k.nook_miles.home_recovery.is_empty()) and net.net_state == net.STATE_OFFLINE
			, 35)
			return {"ok":idle,"recovering":visit._recovering,"state":net.net_state,"routes":k.nook_miles.home_recovery.keys()}
	return await super._execute_op(k,op,cmd)
