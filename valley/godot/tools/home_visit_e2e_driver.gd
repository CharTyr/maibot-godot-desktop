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
			items.append({"id":"furn_wooden_table","uid":"visit_table","x2":-3,"z2":0,"rot":0,"variant":"","meta":{}})
			items.append({"id":"furn_desk_lamp","uid":"visit_lamp","x2":-2,"z2":1,"rot":0,"variant":"","meta":{"locked":true}})
			items.append({"id":"furn_ceramic_vase","uid":"visit_sibling","x2":-3,"z2":0,"rot":0,"variant":"","meta":{}})
			furniture_before = items.duplicate(true)
			var gift_cell: Vector2i = k._find_nearest_walkable_dry_cell(k.tile_map, k.tile_map.get_airport_tile() + Vector2i(2, -4))
			k.tile_map.add_placement({"id":"visit_gift_chair","kind":"furniture","item_id":"furn_wooden_chair","cx":gift_cell.x,"cz":gift_cell.y,"w":1,"h":1,"rot":0,"blocking":true,"meta":{"harbor_gift":true,"sell_price_override":0}})
			return {"ok":k.home.surface_indices(items,items.size()-3,k.db).has(items.size()-2),"gift_cell":[gift_cell.x,gift_cell.y]}
		"home_locked_group":
			await create_timer(0.45).timeout
			for pair in [["visit_table", "move"], ["visit_table", "rotate"], ["visit_table", "stow"], ["visit_sibling", "stow"]]:
				var target_pid: String = pair[0]
				var action: String = pair[1]
				var id := "locked_%s_%s" % [target_pid, action]
				net.send_home({"t":"home_op_req","op":action,"zone":"home:main","req_id":id,"args":{"pid":target_pid,"cx":0,"cz":0}})
				var denied := await _wait_until(func(): return replies.any(func(r): return r.get("req_id") == id and r.code in ["occupied","protected"]),4)
				if not denied:
					return {"ok":false,"target":target_pid,"action":action,"acks":replies,"errors":_server_errors_log}
			await create_timer(1.25).timeout
			var pl_id := "locked_place_on_table"
			net.send_home({"t":"home_op_req","op":"place","zone":"home:main","req_id":pl_id,"args":{"item_id":"furn_desk_lamp","cx":-0.5,"cz":0.5,"rot":0}})
			var pl_denied := await _wait_until(func(): return replies.any(func(r): return r.get("req_id") == pl_id and not bool(r.get("ok", true)) and r.get("code", "") in ["occupied", "protected"]),4)
			if not pl_denied:
				return {"ok":false,"action":"place_on_locked_table","acks":replies,"errors":_server_errors_log}
			return {"ok":true}
		"home_crosszone_table_guard_e2e":
			# Guest A exited home:main -> outdoors after Guest B opened tabletop on visit_game (sitting on visit_game_desk)
			var desk_cx := int(cmd.desk_cx)
			var desk_cz := int(cmd.desk_cz)
			var empty_cx := int(cmd.empty_cx)
			var empty_cz := int(cmd.empty_cz)
			var move_pid := String(cmd.move_pid)
			var table_synced := await _wait_until(func(): return not k._find_harbor_table_for_furn("visit_game").is_empty(), 8)
			if not table_synced:
				return {"ok":false,"reason":"table_list_not_synced_on_zone_switch","tables":k._harbor_tables_by_id}
			var stand_c: Vector2i = k._find_nearest_walkable_dry_cell(k.tile_map, Vector2i(desk_cx, desk_cz + 2))
			k.teleport_player_to_cell(stand_c)
			k._sync_harbor_local_move()
			await create_timer(0.35).timeout
			var l_slot := _find_pocket_slot(k, "furn_desk_lamp")
			if l_slot < 0:
				return {"ok":false,"reason":"missing_lamp"}
			k._on_pocket_action("place_3d", l_slot, {})
			var odu = k.ui_root.outdoor_decor_ui
			if not odu.is_open:
				return {"ok":false,"reason":"lamp_preview_not_open"}
			odu._cand_cell = Vector2i(empty_cx, empty_cz)
			odu._rot_deg = 0
			odu._revalidate()
			var prev_ok: bool = odu._cand_ok
			var prev_reason: String = odu._cand_reason
			await create_timer(0.1).timeout
			odu.close_mode()
			await create_timer(0.1).timeout
			if prev_ok or prev_reason != "surface_locked":
				return {"ok":false,"reason":"preview_did_not_block_active_table","prev_ok":prev_ok,"prev_reason":prev_reason,"tables":k._harbor_tables_by_id}
			await create_timer(1.25).timeout
			var place_req_id := "cz_place_active_tbl"
			net.send_home({"t":"home_op_req","op":"place","zone":"outdoors","req_id":place_req_id,"args":{"item_id":"furn_desk_lamp","cx":empty_cx,"cz":empty_cz,"rot":0}})
			var place_denied := await _wait_until(func(): return replies.any(func(r): return r.get("req_id") == place_req_id and not bool(r.get("ok", true)) and r.get("code", "") == "occupied"), 5)
			if not place_denied:
				return {"ok":false,"reason":"raw_place_not_occupied","acks":replies}
			await create_timer(1.25).timeout
			var move_req_id := "cz_move_active_tbl"
			net.send_home({"t":"home_op_req","op":"move","zone":"outdoors","req_id":move_req_id,"args":{"pid":move_pid,"cx":empty_cx,"cz":empty_cz,"rot":0}})
			var move_denied := await _wait_until(func(): return replies.any(func(r): return r.get("req_id") == move_req_id and not bool(r.get("ok", true)) and r.get("code", "") == "occupied"), 5)
			if not move_denied:
				return {"ok":false,"reason":"raw_move_not_occupied","acks":replies}
			return {"ok":true,"prev_reason":prev_reason}
		"home_check_desk_children":
			var ch: Array = k.tile_map.surface_children.get("visit_game_desk", [])
			return {"ok":ch.size() == 1 and String(ch[0]) == "visit_game","children":ch}
		"home_host_local_inuse_guard_e2e":
			# Host in HOST_HOME attempts local move/stow on active outdoor tabletop parent table -> MUST be blocked!
			var before_tbl: Dictionary = k.tile_map.placements.get("visit_game_desk", {}).duplicate(true)
			var bx := int(before_tbl.get("cx", -1))
			var bz := int(before_tbl.get("cz", -1))
			k._on_outdoor_move_committed("visit_game_desk", Vector2i(bx + 1, bz), 90)
			k._on_outdoor_stow_committed("visit_game_desk")
			var after_tbl: Dictionary = k.tile_map.placements.get("visit_game_desk", {})
			var ok_tbl: bool = not after_tbl.is_empty() and int(after_tbl.get("cx", -1)) == bx and int(after_tbl.get("cz", -1)) == bz and int(after_tbl.get("rot", -1)) == int(before_tbl.get("rot", 0)) and k.tile_map.placements.has("visit_game")
			return {"ok":ok_tbl,"before":before_tbl,"after":after_tbl,"active_by_zone":visit.active_tables_by_zone}
		"home_seed_indoor_box":
			var box_in: Dictionary = IsleTabletopStarterScript.load_tidebridge_full_box()
			box_in.box_id = "box_visit_indoor"
			box_in.license = "play_only"
			box_in.erase("lineage")
			var saved_in: Dictionary = k.ugc_registry.register_tabletop_box(box_in, k.harbor_identity.fp_id, "host")
			if not saved_in.ok:
				return saved_in
			var iid_in: String = k.ugc_registry.ensure_tabletop_box_runtime_item(box_in.box_id)
			k.home.rooms.main.items.append({"id":iid_in,"uid":"visit_indoor_box","x2":2,"z2":0,"rot":0,"variant":"","meta":{"tabletop_box_id":box_in.box_id}})
			return {"ok":true,"id":box_in.box_id,"iid":iid_in}
		"home_play_indoor_box":
			var acts_in: Array[Dictionary] = []
			var it_in: Dictionary = k.home.find_room_item("main", "visit_indoor_box")
			if it_in.is_empty():
				return {"ok":false,"reason":"missing_indoor_box"}
			k._append_tabletop_box_context_actions(acts_in, it_in.meta.tabletop_box_id, it_in.uid, Vector3.ZERO, Vector3.ZERO)
			if acts_in.is_empty() or acts_in[0].kind != "home_table_open":
				return {"ok":false,"actions":acts_in}
			var cnt_in := _table_view_log.size()
			k._execute_world_action(acts_in[0])
			var opened_in := await _wait_until(func(): return _table_view_log.size() > cnt_in and not k._harbor_active_table_box.is_empty(), 8)
			return {"ok":opened_in,"table_id":k._harbor_active_table_id,"errors":_server_errors_log}
		"home_reverse_host_guard_e2e":
			# Guest A in home:main tries to place 4x3 wooden table at x2=1,z2=-1 (cx=0.5, cz=-0.5) covering 2x2 active visit_indoor_box at (2,0)
			await create_timer(1.25).timeout
			var tbl_s := _find_pocket_slot(k, "furn_wooden_table")
			if tbl_s < 0:
				return {"ok":false,"reason":"missing_wooden_table"}
			var req_r: Dictionary = visit.ops.request("place", {"cx":0.5,"cz":-0.5,"rot":0,"slot":tbl_s})
			if not req_r.ok:
				return {"ok":false,"reason":"request_failed","res":req_r}
			var req_id := String(req_r.id)
			var denied := await _wait_until(func(): return replies.any(func(r): return r.get("req_id") == req_id and not bool(r.get("ok", true)) and r.get("code", "") in ["occupied", "protected"]), 6)
			if not denied:
				return {"ok":false,"reason":"reverse_host_not_denied","req_id":req_id,"acks":replies}
			return {"ok":true,"req_id":req_id}
		"home_host_has_active_indoor_table":
			var synced := await _wait_until(func(): return k.is_furniture_active_tabletop("visit_indoor_box", "home:main"), 8)
			return {"ok":synced,"active_by_zone":visit.active_tables_by_zone}
		"home_outdoor_codecor_e2e":
			# 1. Verify host's outdoor harbor-gift chair cannot be stowed by full-tier guest
			if not k.tile_map.placements.has("visit_gift_chair"):
				return {"ok":false,"reason":"missing_gift_chair"}
			var gp_gift: Dictionary = k.tile_map.placements["visit_gift_chair"]
			var stand_gift: Vector2i = k._find_nearest_walkable_dry_cell(k.tile_map, Vector2i(int(gp_gift.cx), int(gp_gift.cz)))
			k.teleport_player_to_cell(stand_gift)
			k._sync_harbor_local_move()
			await create_timer(1.25).timeout
			var gift_id := "gift_stow_e2e"
			net.send_home({"t":"home_op_req","op":"stow","zone":"outdoors","req_id":gift_id,"args":{"pid":"visit_gift_chair"}})
			var gift_denied := await _wait_until(func(): return replies.any(func(r): return r.get("req_id") == gift_id and not bool(r.get("ok", true))),4)
			if not gift_denied:
				return {"ok":false,"reason":"gift_stow_not_denied","acks":replies}
			# 2. Place, move, and verify a soft stool outdoors via IsleOutdoorDecorUi while write_fence stays true!
			var spot := Vector2i(-1, -1)
			var move_spot := Vector2i(-1, -1)
			for cz in range(20, 74):
				for cx in range(20, 90):
					if k.tile_map.can_place_footprint(cx, cz, 1, 1, true, false, "", true) and k.tile_map.can_place_footprint(cx + 1, cz, 1, 1, true, false, "", true) and k.tile_map.can_place_footprint(cx, cz + 1, 1, 1, true, false, "", true) and k.tile_map.get_height(cx, cz) == k.tile_map.get_height(cx + 1, cz) and k.tile_map.get_height(cx, cz) == k.tile_map.get_height(cx, cz + 1):
						spot = Vector2i(cx + 1, cz)
						move_spot = Vector2i(cx, cz + 1)
						k.teleport_player_to_cell(Vector2i(cx, cz))
						break
				if spot.x >= 0:
					break
			if spot.x < 0:
				return {"ok":false,"reason":"no_codecor_spot"}
			k._sync_harbor_local_move()
			await create_timer(1.25).timeout
			var s_slot := _find_pocket_slot(k, "furn_camp_stool")
			if s_slot < 0:
				return {"ok":false,"reason":"missing_stool"}
			var before_pids: Array = k.tile_map.placements.keys()
			k._on_pocket_action("place_3d", s_slot, {})
			var odu = k.ui_root.outdoor_decor_ui
			if not odu.is_open or odu._mode != "place" or not k.tile_map.write_fence or not original.write_fence:
				return {"ok":false,"reason":"place_ui_failed","open":odu.is_open,"mode":odu._mode,"wf":k.tile_map.write_fence}
			odu._cand_cell = spot
			odu._rot_deg = 0
			odu._try_commit()
			var placed_ok := await _wait_until(func(): return k.tile_map.placements.size() > before_pids.size() and k.nook_miles.home_pending.is_empty(), 8)
			if not placed_ok:
				return {"ok":false,"reason":"place_not_patched","acks":replies,"pending":k.nook_miles.home_pending.keys()}
			var new_pid := ""
			for pid_k in k.tile_map.placements.keys():
				if not before_pids.has(pid_k):
					new_pid = String(pid_k)
					break
			odu.close_mode()
			await create_timer(1.25).timeout
			k._execute_world_action({"kind": "outdoor_decor_edit", "pid": new_pid, "immediate": true})
			if not odu.is_open or odu._mode != "edit" or odu._edit_pid != new_pid:
				return {"ok":false,"reason":"edit_ui_failed","pid":new_pid}
			odu._cand_cell = move_spot
			odu._rot_deg = 90
			odu._try_commit()
			var moved_ok := await _wait_until(func():
				var pe: Dictionary = k.tile_map.placements.get(new_pid, {})
				return int(pe.get("cx", -1)) == move_spot.x and int(pe.get("cz", -1)) == move_spot.y and int(pe.get("rot", -1)) == 90
			, 8)
			odu.close_mode()
			if not moved_ok:
				return {"ok":false,"reason":"move_not_patched","entry":k.tile_map.placements.get(new_pid, {}),"acks":replies}
			return {"ok":k.tile_map.write_fence and original.write_fence,"pid":new_pid,"cx":move_spot.x,"cz":move_spot.y}
		"home_check_group":
			return {"ok":not furniture_before.is_empty() and furniture_before == k.home.rooms.main.items,"before":furniture_before,"after":k.home.rooms.main.items}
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
			var desk_c := Vector2i(12, 12)
			var found_desk := false
			for cz in range(20, 74):
				for cx in range(20, 88):
					if k.tile_map.can_place_footprint(cx, cz, 2, 2, true, false, "", true) and k.tile_map.get_walkable_land(cx, cz + 2):
						var h0: int = k.tile_map.get_height(cx, cz)
						if k.tile_map.get_height(cx + 1, cz) == h0 and k.tile_map.get_height(cx, cz + 1) == h0 and k.tile_map.get_height(cx + 1, cz + 1) == h0:
							desk_c = Vector2i(cx, cz)
							found_desk = true
							break
				if found_desk:
					break
			var desk_placed: bool = k.tile_map.add_placement({"id":"visit_game_desk","kind":"furniture","item_id":"furn_wooden_table",
				"cx":desk_c.x,"cz":desk_c.y,"w":2,"h":2,"rot":0,"blocking":true,"meta":{}})
			var snap_md: Dictionary = k.trees.Layout.snap(k.tile_map, k.db, k.world_props.catalog, "furn_desk_lamp", desk_c)
			if snap_md.is_empty():
				snap_md = {"host_pid":"visit_game_desk","surface_slot":0,"local_offset":[-0.425, 0.72, -0.345]}
			snap_md["tabletop_box_id"] = box.box_id
			var placed: bool = desk_placed and k.tile_map.add_placement({"id":"visit_game","kind":"furniture","item_id":item,
				"cx":desk_c.x,"cz":desk_c.y,"w":1,"h":1,"rot":0,"blocking":false,"meta":snap_md})
			return {"ok":placed,"source":k.ugc_registry.tabletop_boxes[box.box_id].manifest_hash,"desk_cx":desk_c.x,"desk_cz":desk_c.y,"empty_cx":desk_c.x + 1,"empty_cz":desk_c.y}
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
				k.pockets.add_item("furn_camp_stool",1)
				k.pockets.add_item("furn_desk_lamp",1)
				k.pockets.add_item("furn_wooden_table",1)
				return k.harbor_identity.ensure_identity())
		"home_open","home_join":
			var start: Dictionary = visit.start(op == "home_open",cmd.get("code",""),true)
			var ok := await _wait_until(func(): return visit.ready or visit.mode == "",30)
			return {"ok":ok and visit.ready,"start":start,"fp":k.harbor_identity.fp_id,"code":net.current_passcode,"hash":visit.manifest_hash,"offline":net.offline_reason,"errors":_server_errors_log,"failed":_blob_failed_log}
		"home_state":
			return {"ok":true,"zone":k.multiplayer_zone(),"tier":visit.tier,"peers":_summarize_peers(k),"receipts":replies,"notes":visit.visible_notes(),"pending":k.nook_miles.home_pending.size(),"money":k.wallet.pocket_bells+k.wallet.abd_bells,"mode":visit.mode,"fenced":original.write_fence,"temporary":k.session.is_ephemeral_scene,"restored":original==k.tile_map,"name":k.tile_map.island_name,"pockets":_summarize_pockets(k),"stock":k.villagers.cabin.stock,"manifest":visit.manifest_hash,"fruit":k.tile_map.placements.get(cmd.get("pid",""),{}).get("fruit_count",-1),"placement":k.tile_map.placements.get(cmd.get("pid",""),{}),"errors":_server_errors_log,"escrow":k.nook_miles.harbor_escrow.size(),"drops":k.harbor_shared_items.get_ground_drops_copy(),"recover":visit._recovering,"resumed":net.last_resumed,"connected":net.is_connected_online()}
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
