extends RefCounted
const Snapshot = preload("res://scripts/isle/social/isle_home_snapshot.gd")
const Pockets = preload("res://scripts/isle/player/isle_pockets.gd")
const Trees = preload("res://scripts/isle/activities/isle_trees.gd")
const Shop = preload("res://scripts/isle/facilities/isle_shop.gd")
const CabinUi = preload("res://scripts/isle/ui/isle_cabin_ui.gd")
const Save = preload("res://scripts/isle/core/isle_save.gd")
const RoomLayout = preload("res://scripts/isle/world/isle_room_layout.gd")
const DEFAULT := ["water","toggle","bulletin_post","bulletin_delete"]
const ASSIST := ["shake_tree","harvest","chop_wood","hit_rock"]
const DECOR := ["place","move","rotate","stow"]
const TOOLS := {"water":"watering_can","hit_rock":"shovel","chop_wood":"axe"}
var visit: WeakRef
var _web_outbox := {}
var _retry_save_at := 0
var _req_active_table_uids := {}
var v:
	get: return visit.get_ref()
var k:
	get: return v.k


static func allowed(op: String, zone: String, tier: String) -> bool:
	if op in DECOR:
		return tier == "full" and (zone == "outdoors" or zone.begins_with("home:"))
	return zone == "outdoors" and (op in DEFAULT or (op in ASSIST and tier in ["assist","full"]) or (op == "move_flower" and tier == "full"))


func cabin_occupied() -> bool:
	for zone in ["main","clothes","left","right","upstairs"]:
		if k.harbor_peers.get_zone_peer_count("cabin:"+zone) > 0:
			return true
	return false


func store_open() -> bool:
	return Shop.is_store_open(int(k.clock.get_datetime().hour),k.town_hall)


func intercept(kind: String, act: Dictionary) -> bool:
	var op := String({"tree":"shake_tree","chop_tree":"chop_wood","hit_rock":"hit_rock","water_cell":"water","harvest_crop":"harvest","outdoor_toggle_light":"toggle","outdoor_pickup_furniture":"stow","home_move_flower":"move_flower"}.get(kind,""))
	if op != "":
		var cell: Vector2i = act.get("cell",k.get_player_cell())
		var pid: String = act.get("pid","")
		if pid == "":
			pid = k.tile_map.get_ground_placement_at(cell.x,cell.y).get("id","")
		if op == "move_flower":
			cell = k.get_player_cell()
		if op == "stow" and not can_guest_take_back_outdoor(pid):
			v.toast("只能收回自己摆的家具")
			return true
		request(op,{"pid":pid,"cx":cell.x,"cz":cell.y})
		return true
	if kind == "home_hub":
		k.enter_player_home()
		return true
	if kind == "shop":
		CabinUi.enter(k)
		return true
	if kind in ["fell_tree","break_rock","chop_stump","shop_catalog","cabin_catalog","cabin_ledger","partner_shop_menu","mailbox","open_fridge","open_home_storage","storage","open_storage","open_flag_editor","nook_stop","dig","pluck_flower","pickup","diy_workbench","open_cooking_station","enter_tailor_shop","enter_shop_t2","visit_villager_house","sleep_tent","toggle_window_curtain","open_wardrobe"]:
		v.toast("做客期间不能进行这项操作")
		return true
	return false


func _local():
	return v.scene.original.get("session",k.session)


func _room() -> String:
	return (k.harbor_net.active_base_url + "|" + k.harbor_net.current_room_id + "|" + k.harbor_identity.fp_id).sha256_text()


func _send_durable(frame: Dictionary) -> void:
	var local = _local()
	if local == null or local.commit_unknown_locked:
		return
	if not OS.has_feature("web"):
		k.harbor_net.send_home(frame)
		return
	# MEMFS rename is not a durable commit. Keep the first ticket on retransmit.
	var key := [_room(),frame.t,frame.get("guest_fp",""),frame.get("tx_id",""),frame.get("req_id","")]
	if not _web_outbox.has(key):
		var ticket = JavaScriptBridge.eval("window._mvSaveSerial",true)
		if ticket == null or local.volatile_mode:
			return
		_web_outbox[key] = {"session":local.get_instance_id(),"gen":local.save_generation,"serial":int(ticket),"frame":frame.duplicate(true)}
	flush_durable()


func flush_durable() -> void:
	if _web_outbox.is_empty():
		return
	var local = _local()
	var scope := _room()
	var win := JavaScriptBridge.get_interface("window")
	if win == null or win._mvDurableSerial == null:
		return
	if win._mvSaveFailed and Time.get_ticks_msec() >= _retry_save_at:
		_retry_save_at = Time.get_ticks_msec() + 3000
		Save.sync_web_idbfs("home_retry")
	for key in _web_outbox.keys():
		var rec: Dictionary = _web_outbox[key]
		var frame: Dictionary = rec.frame
		if scope != key[0] or local == null or local.get_instance_id() != rec.session or local.save_generation < rec.gen:
			_web_outbox.erase(key)
			continue
		if frame.t in ["shop_buy_req","home_op_req"] and not k.nook_miles.home_pending.has(frame.get("tx_id",frame.get("req_id"))):
			_web_outbox.erase(key)
			continue
		if not local.commit_unknown_locked and int(win._mvDurableSerial) >= rec.serial and k.harbor_net.send_home(frame):
			_web_outbox.erase(key)


func awaiting_storage() -> bool:
	return not _web_outbox.is_empty()


static func _receipt_key(scope: String, fp: String, key: String, id: String) -> String:
	return (scope+"|"+fp+"|"+key+"|"+id).sha256_text()


func release_room(scope: String) -> void:
	var ledger: Dictionary = k.nook_miles.home_receipts
	for key in ledger.keys():
		var row: Dictionary = ledger[key]
		# Old v8 entries lack a scope field. Only remove a provable hash match.
		var field := "tx_id" if row.has("tx_id") else "req_id"
		if row.get("scope") == scope or (not row.has("scope") and row.has(field) and key == _receipt_key(scope,row.get("guest_fp",""),field,row[field])):
			ledger.erase(key)


func _acting_traveler_cid() -> String:
	if k != null and k.has_method("is_visiting_home") and bool(k.call("is_visiting_home")) and k.has_method("get_traveler_cid"):
		var tr := String(k.call("get_traveler_cid")).strip_edges().to_lower()
		if not tr.is_empty():
			return tr
	if k != null and k.has_method("is_playable_resident"):
		var ctl := String(k.get("controlled_cid")).strip_edges().to_lower()
		if bool(k.call("is_playable_resident", ctl)):
			return ctl
	return "clover"


func request(op: String, args: Dictionary) -> Dictionary:
	var zone: String = k.multiplayer_zone()
	if not allowed(op,zone,"full" if v.mode == v.HOST else v.tier):
		v.toast("主人尚未授予这项权限")
		return {"ok":false,"reason":"forbidden"}
	var actor_cid := _acting_traveler_cid()
	var tool_ok: bool = bool(k.call("_is_tool_equipped_for", actor_cid, TOOLS[op])) if (TOOLS.has(op) and k.has_method("_is_tool_equipped_for")) else (not TOOLS.has(op) or k._is_tool_equipped(TOOLS[op]))
	if TOOLS.has(op) and not tool_ok:
		v.toast("请先手持对应工具")
		return {"ok":false,"reason":"need_tool"}
	var id := Crypto.new().generate_random_bytes(16).hex_encode()
	var slot := int(args.get("slot",-1))
	args.erase("slot")
	if op == "place":
		var act_pk: Variant = k.call("get_resident_pockets", actor_cid) if k.has_method("get_resident_pockets") else k.pockets
		if act_pk == null:
			act_pk = k.pockets
		var item: Dictionary = act_pk.get_slot(slot)
		if item.is_empty() or act_pk.is_slot_protected(slot) or Pockets.is_harbor_gift_slot(item) or not item.get("meta",{}).is_empty() or not String(item.get("variant","")).is_empty() or not _soft(item.id):
			return {"ok":false,"reason":"protected_item"}
		args.item_id = item.id
	if op in ["place","move","rotate"]:
		var dim_iid := String(args.get("item_id",""))
		var dim_rot_q := posmod(int(args.get("rot",0)), 4)
		if op != "place":
			var dim_pid := String(args.get("pid",""))
			if zone == "outdoors" and k.tile_map != null and k.tile_map.placements.has(dim_pid):
				var dp: Dictionary = k.tile_map.placements[dim_pid]
				dim_iid = String(dp.get("item_id",""))
				if op == "rotate":
					dim_rot_q = posmod(roundi(float(dp.get("rot",0)) / 90.0) + 1, 4)
			elif zone.begins_with("home:") and k.home != null:
				var drid := zone.trim_prefix("home:")
				var dp_in: Dictionary = k.home.find_room_item(drid, dim_pid)
				if not dp_in.is_empty():
					dim_iid = String(dp_in.get("id",""))
					if op == "rotate":
						dim_rot_q = posmod(roundi(float(dp_in.get("rot",0)) / 90.0) + 1, 4)
		if not dim_iid.is_empty() and k.db != null and k.db.has_item(dim_iid):
			var fp_dim: Vector2i = Trees.compute_outdoor_tile_footprint(dim_iid, k.db, dim_rot_q * 90) if zone == "outdoors" else RoomLayout.get_item_footprint(dim_iid, k.db, dim_rot_q * 90)
			args.w = clampi(fp_dim.x, 1, 24)
			args.h = clampi(fp_dim.y, 1, 24)
	return _queue(id,{"t":"home_op_req","req_id":id,"op":op,"zone":zone,"args":args},slot if op == "place" else -1,"",actor_cid)


func buy(iid: String, uid: String) -> Dictionary:
	var zone: String = k.multiplayer_zone()
	var c = k.villagers.cabin
	if not store_open() or zone not in ["cabin:left","cabin:right"] or zone != "cabin:"+c.sales_room(iid) or c.stock.get(iid) != uid:
		return {"ok":false,"reason":"stock_changed_or_closed"}
	var actor_cid := _acting_traveler_cid()
	var act_pk: Variant = k.call("get_resident_pockets", actor_cid) if k.has_method("get_resident_pockets") else k.pockets
	if act_pk == null:
		act_pk = k.pockets
	var price := int(k.db.get_item(iid).get("buy_price",0))
	if price <= 0 or not act_pk.can_add(iid,1,"",{"stock_id":uid}):
		return {"ok":false,"reason":"pocket_full"}
	var tx := Crypto.new().generate_random_bytes(16).hex_encode()
	return _queue(tx,{"t":"shop_buy_req","tx_id":tx,"unit_id":uid,"price_g":price,"zone":zone},-1,iid,actor_cid)


func _queue(id: String, wire: Dictionary, slot := -1, expected := "", explicit_cid: String = "") -> Dictionary:
	if not v.ready or not v.host_online or not k.harbor_net.is_connected_online():
		v.toast("等待主人恢复连接")
		return {"ok":false,"reason":"host_offline"}
	var pending: Dictionary = k.nook_miles.home_pending
	if pending.size() >= 24:
		return {"ok":false,"reason":"pending_limit"}
	var actor_cid := explicit_cid.strip_edges().to_lower()
	if actor_cid.is_empty():
		actor_cid = _acting_traveler_cid()
	var act_pk: Variant = k.call("get_resident_pockets", actor_cid) if k.has_method("get_resident_pockets") else k.pockets
	if act_pk == null:
		act_pk = k.pockets
	var act_wl: Variant = k.call("get_resident_wallet", actor_cid) if k.has_method("get_resident_wallet") else k.wallet
	if act_wl == null:
		act_wl = k.wallet
	var commit_actor := "player" if actor_cid == "clover" else actor_cid
	var res: Dictionary = _local().commit_op(commit_actor,"home_reserve",func():
		var entry := {"room":_room(),"room_id":k.harbor_net.current_room_id,"wire":wire,"expected":expected,"owner_cid":actor_cid}
		if wire.has("price_g") and not act_wl.spend_any(wire.price_g):
			return {"ok":false,"reason":"insufficient_funds"}
		if slot >= 0:
			entry.item = act_pk.get_slot(slot).duplicate(true)
			entry.item.qty = 1
			var removed: Dictionary = act_pk.remove_slot(slot,1)
			if not removed.ok:
				return removed
		pending[id] = entry
		return {"ok":true,"pending":true,"id":id,"owner_cid":actor_cid})
	if res.ok:
		_send_durable(wire)
	return res


func retry_pending() -> void:
	if not v.host_online:
		return
	for entry in k.nook_miles.home_pending.values():
		if entry.get("room") == _room():
			_send_durable(entry.wire)


func receive(ack: Dictionary) -> void:
	if ack.get("guest_fp") != k.harbor_identity.fp_id:
		return
	var key := "tx_id" if ack.t == "shop_buy_ack" else "req_id"
	var id := String(ack.get(key,""))
	var entry: Dictionary = k.nook_miles.home_pending.get(id,{})
	if not entry.is_empty():
		if entry.room != _room() or not entry.wire.has(key):
			return
		var owner_cid := String(entry.get("owner_cid", "clover")).strip_edges().to_lower()
		if owner_cid.is_empty() or (k.has_method("is_playable_resident") and not bool(k.call("is_playable_resident", owner_cid))):
			owner_cid = "clover"
		var dst_wl: Variant = k.call("get_resident_wallet", owner_cid) if k.has_method("get_resident_wallet") else k.wallet
		if dst_wl == null:
			dst_wl = k.wallet
		var commit_actor := "player" if owner_cid == "clover" else owner_cid
		var result: Dictionary = _local().commit_op(commit_actor,"home_settle",func():
			if ack.ok:
				var goods: Array = ack.get("items",[])
				if key == "tx_id":
					var ack_item: Variant = ack.get("item", {})
					if not (ack_item is Dictionary) or (ack_item as Dictionary).get("id") != entry.expected or ack.get("unit_id") != entry.wire.unit_id or int(ack.get("price_g",0)) != int(entry.wire.price_g):
						return {"ok":false,"reason":"receipt_mismatch"}
					goods = [{"id":entry.expected,"qty":1}]
				if goods.size() > 6:
					return {"ok":false,"reason":"invalid_items"}
				for item in goods:
					if not item is Dictionary or not k.db.has_item(item.get("id","")) or int(item.get("qty",0)) not in range(1,5):
						return {"ok":false,"reason":"invalid_item"}
					var md := {}
					if key == "tx_id":
						md.stock_id = entry.wire.unit_id
					elif entry.wire.op == "stow":
						# Guest take-back: only the plain furniture a guest is allowed to place.
						if not _soft(item.id):
							return {"ok":false,"reason":"unexpected_item"}
					elif not _valid_yield(entry.wire.op,item.id):
						return {"ok":false,"reason":"unexpected_item"}
					var delivered: Dictionary = k.harbor_shared_items._deliver_snapshot_to_pockets_or_storage({"id":item.id,"qty":int(item.qty),"meta":md}, owner_cid)
					if not delivered.ok:
						return delivered
			elif key == "tx_id":
				var refund_amt := int(entry.wire.price_g)
				var refund: Dictionary = dst_wl.credit_bells(refund_amt, false)
				if not bool(refund.get("ok", false)):
					return refund
			elif entry.has("item"):
				var restored: Dictionary = k.harbor_shared_items._deliver_snapshot_to_pockets_or_storage(entry.item, owner_cid)
				if not restored.ok:
					return restored
			k.nook_miles.home_pending.erase(id)
			return {"ok":true,"owner_cid":owner_cid})
		if not result.ok:
			push_warning("Home receipt remains pending: %s" % result.get("reason","commit_failed"))
			return
		if ack.ok:
			v.facts["购物" if key == "tx_id" else ("留言" if entry.wire.op.begins_with("bulletin") else "互动")] = true
		v.toast("已完成" if ack.ok else "未成交，已退还预扣物品或款项" if key == "tx_id" or entry.has("item") else "主人未批准该操作")
		if k.ui_root != null:
			if key == "req_id" and k.ui_root.is_modal_open("decor_ui") and k.ui_root.decor_ui != null and k.ui_root.decor_ui.has_method("notify_guest_home_op_ack"):
				k.ui_root.decor_ui.call("notify_guest_home_op_ack", ack)
			k.ui_root.refresh_all_views()
	var confirm := {"t":"home_receipt_ack"}
	confirm[key] = id
	_send_durable(confirm)


static func _valid_yield(op: String, id: String) -> bool:
	match op:
		"harvest": return id.begins_with("crop_")
		"shake_tree": return id.begins_with("fruit_")
		"chop_wood": return id in ["wood_soft","wood_hard","wood_normal"]
		"hit_rock": return id in ["stone","gold_nugget","iron_nugget","clay"]
	return false


func authorize(req: Dictionary) -> Dictionary:
	if k.session.commit_unknown_locked:
		return {"ok":false,"reason":"commit_unknown"}
	var shop: bool = req.t == "shop_buy_req"
	var key := "tx_id" if shop else "req_id"
	var fp := String(req.guest_fp)
	var id := String(req[key])
	var ledger_key := _receipt_key(_room(),fp,key,id)
	var ledger: Dictionary = k.nook_miles.home_receipts
	var ack := {"t":"shop_buy_ack" if shop else "home_op_ack","guest_fp":fp,"ok":false}
	ack[key] = id
	if ledger.has(ledger_key):
		ack = ledger[ledger_key].get("ack",ledger[ledger_key])
	elif req.get("recovery",false):
		ack.code = "not_committed"
	else:
		var peer: Dictionary = k.harbor_peers.get_peer_state(fp) if fp != v.host_fp else k._build_harbor_live_pose_ctx()
		var level: String = "full" if fp == v.host_fp else v.tiers.get(fp,"default")
		var tool := _held_item(req, peer, fp == v.host_fp)
		if peer.is_empty() or peer.get("in_grace",false) or peer.zone != req.zone or k.harbor_identity.is_blocked(fp) or (not shop and not allowed(req.op,req.zone,level)):
			ack.code = "forbidden"
		elif not shop and TOOLS.has(req.op) and tool.is_empty():
			ack.code = "need_tool"
		else:
			var result: Dictionary = k.session.commit_op(fp,"home_authorize",func():
				var change := _sell_unit(req) if shop else _apply(req, tool)
				if not change.ok:
					return change
				ack.merge(change,true)
				var terminal := ack.duplicate(true)
				terminal.erase("patch")
				ledger[ledger_key] = {"scope":_room(),"ack":terminal}
				return {"ok":true})
			if result.get("status") == "commit_unknown":
				return result
			if not result.ok:
				ack = {"t":ack.t,"guest_fp":fp,"ok":false,"code":result.get("reason","rejected")}
				ack[key] = id
			else:
				v._dirty = true
				if ack.has("patch") and ack.patch.has("light"):
					_apply_light(ack.patch.light)
				if req.get("op") == "bulletin_post":
					v.facts["收到留言"] = true
				_refresh(ack.get("patch",{}))
	_send_durable(ack)
	return ack


func _sell_unit(req: Dictionary) -> Dictionary:
	if not k.villagers.manager_only:
		return {"ok":false,"reason":"shop_unavailable"}
	var c = k.villagers.cabin
	var id := String(req.get("item_id",""))
	if not store_open() or req.zone not in ["cabin:left","cabin:right"] or req.zone != "cabin:"+c.sales_room(id) or c.stock.get(id) != req.unit_id or int(k.db.get_item(id).get("buy_price",0)) != int(req.price_g) or int(req.price_g) <= 0:
		return {"ok":false,"reason":"stock_changed"}
	c.stock.erase(id)
	if not c.known.has(id):
		c.known.append(id)
	if not c.pending_sales.has(id):
		c.pending_sales.append(id)
	return {"ok":true,"item":{"id":id,"qty":1},"patch":{"unit_id":req.unit_id,"sold_out":true}}


func _near(req: Dictionary, x: float, z: float) -> bool:
	return Vector2(req.cx,req.cz).distance_to(Vector2(x,z)) <= 3.5


func _blocked(pid: String, p: Dictionary, zone: String = "") -> bool:
	var md: Dictionary = p.get("meta",{}) if p.get("meta") is Dictionary else {}
	if md.get("locked",false) or md.get("protected",false) or md.get("keepsake",false) or Pockets.is_harbor_gift_meta(md):
		return true
	if int(md.get("served_portions",0)) > 0 or md.get("occupied",false) or md.get("dining_active",false) or not String(md.get("occupied_by","")).strip_edges().is_empty():
		return true
	if _req_active_table_uids.has(pid) or k.is_furniture_active_tabletop(pid, zone):
		return true
	if k.autonomy != null and k.autonomy.is_furniture_occupied(pid):
		return true
	if k._indoor_seat_uid == pid or (k.player_actor != null and (":"+pid+":") in (":"+k.player_actor.occupied_socket_uid+":")):
		return true
	for peer in k.harbor_peers._peers.values():
		if (zone.is_empty() or String(peer.get("zone","")) == zone) and (":"+pid+":") in (":"+String(peer.seat_uid)+":"):
			return true
	return false


func _member_in_use_for_host(uid: String, zone: String) -> bool:
	if uid.is_empty():
		return false
	if _req_active_table_uids.has(uid) or k.is_furniture_active_tabletop(uid, zone):
		return true
	if k.harbor_peers != null:
		for peer in k.harbor_peers._peers.values():
			if (zone.is_empty() or String(peer.get("zone","")) == zone) and (":"+uid+":") in (":"+String(peer.get("seat_uid",""))+":"):
				return true
	return false


func is_outdoor_group_in_use_for_host(tm, pid: String) -> bool:
	for member_id in _outdoor_group_ids(tm, pid):
		if _member_in_use_for_host(member_id, "outdoors"):
			return true
	return false


func is_outdoor_rect_in_use_for_host(tm, cell: Vector2i, fp: Vector2i, ignore_pid: String = "") -> bool:
	if tm == null:
		return false
	var w_c := maxi(1, fp.x)
	var h_c := maxi(1, fp.y)
	for dz in range(h_c):
		for dx in range(w_c):
			var tx := cell.x + dx
			var tz := cell.y + dz
			if not tm.in_bounds(tx, tz):
				continue
			var occ: Dictionary = tm.get_any_placement_at(tx, tz)
			if not occ.is_empty():
				var opid := String(occ.get("id", ""))
				if (ignore_pid.is_empty() or opid != ignore_pid) and is_outdoor_group_in_use_for_host(tm, opid):
					return true
	return false


func is_indoor_group_in_use_for_host(rid: String, items: Array, idx: int) -> bool:
	var zone := "home:" + rid
	for gi in _indoor_group_indices(items, idx):
		var member: Dictionary = items[gi]
		if _member_in_use_for_host(String(member.get("uid", "")), zone):
			return true
	return false


func is_indoor_rect_in_use_for_host(rid: String, items: Array, iid: String, x2: int, z2: int, rot: int, ignore_uid: String = "") -> bool:
	if iid.is_empty() or k.db == null:
		return false
	var cand_rect := Rect2i(Vector2i(x2, z2), RoomLayout.get_item_footprint(iid, k.db, posmod(rot, 360)))
	for j in items.size():
		var ex: Dictionary = items[j]
		var euid := String(ex.get("uid", ""))
		if not ignore_uid.is_empty() and euid == ignore_uid:
			continue
		var ex_rect := Rect2i(Vector2i(int(ex.get("x2", 0)), int(ex.get("z2", 0))), RoomLayout.get_item_footprint(String(ex.get("id", "")), k.db, int(ex.get("rot", 0))))
		if cand_rect.intersects(ex_rect) and is_indoor_group_in_use_for_host(rid, items, j):
			return true
	return false


func _outdoor_group_ids(tm, pid: String) -> Array[String]:
	var out: Array[String] = []
	if tm == null or pid.is_empty() or not tm.placements.has(pid):
		return out
	var root := pid
	var seen := {root: true}
	while true:
		var cur: Dictionary = tm.placements.get(root, {})
		var md: Dictionary = cur.get("meta", {}) if cur.get("meta") is Dictionary else {}
		var parent_id := String(md.get("host_pid", ""))
		if parent_id.is_empty() or not tm.placements.has(parent_id) or seen.has(parent_id):
			break
		root = parent_id
		seen[root] = true
	var queue: Array[String] = [root]
	var visited := {root: true}
	while not queue.is_empty():
		var cur_id: String = queue.pop_front()
		out.append(cur_id)
		for cid_v in tm.surface_children.get(cur_id, []):
			var cid := String(cid_v)
			if tm.placements.has(cid) and not visited.has(cid):
				visited[cid] = true
				queue.append(cid)
	return out


func _outdoor_group_blocked(tm, pid: String) -> bool:
	for member_id in _outdoor_group_ids(tm, pid):
		if _blocked(member_id, tm.placements[member_id], "outdoors"):
			return true
	return false


func can_guest_place_pocket_slot(slot_idx: int, explicit_cid: String = "") -> bool:
	var actor_cid := explicit_cid.strip_edges().to_lower()
	if actor_cid.is_empty():
		actor_cid = _acting_traveler_cid()
	var act_pk: Variant = k.call("get_resident_pockets", actor_cid) if (k != null and k.has_method("get_resident_pockets")) else (k.pockets if k != null else null)
	if act_pk == null and k != null:
		act_pk = k.pockets
	if v == null or v.mode != v.VISIT or not v.ready or v.tier != "full" or k == null or act_pk == null:
		return false
	if slot_idx < 0 or slot_idx >= act_pk.slots.size():
		return false
	var item: Dictionary = act_pk.get_slot(slot_idx)
	if item.is_empty() or act_pk.is_slot_protected(slot_idx) or Pockets.is_harbor_gift_slot(item):
		return false
	return item.get("meta", {}).is_empty() and String(item.get("variant", "")).is_empty() and _soft(String(item.get("id", "")))


func can_guest_edit_outdoor_placement(pid: String) -> bool:
	if v == null or v.mode != v.VISIT or not v.ready or v.tier != "full" or k == null or k.tile_map == null:
		return false
	if pid.is_empty() or not k.tile_map.placements.has(pid):
		return false
	var p: Dictionary = k.tile_map.placements[pid]
	if String(p.get("kind", "")) != "furniture" or not _soft(String(p.get("item_id", ""))):
		return false
	if not k.tile_map.surface_children.get(pid, []).is_empty():
		return false
	return not _outdoor_group_blocked(k.tile_map, pid)


func can_guest_take_back_outdoor(pid: String) -> bool:
	## Guest-side view of ownership: the wire keeps `placed_by` but never the fingerprint, so the
	## host still decides whose item it is (see _guest_owns).
	if v == null or v.mode != v.VISIT or not v.ready or v.tier != "full" or k == null or k.tile_map == null:
		return false
	if pid.is_empty() or not k.tile_map.placements.has(pid):
		return false
	return _guest_owns(k.tile_map.placements[pid] as Dictionary, "")


func can_guest_take_back_indoor(room_id: String, items: Array, idx: int) -> bool:
	if v == null or v.mode != v.VISIT or not v.ready or v.tier != "full" or k == null or k.home == null:
		return false
	if idx < 0 or idx >= items.size() or not k.home.rooms.has(room_id):
		return false
	return _guest_owns(items[idx] as Dictionary, "")


func _indoor_group_indices(items: Array, idx: int) -> Array[int]:
	var out: Array[int] = []
	if idx < 0 or idx >= items.size():
		return out
	var root_idx := idx
	var seen_up := {root_idx: true}
	while true:
		var cur: Dictionary = items[root_idx]
		var next_parent := -1
		var explicit_host := String(cur.get("host_uid", ""))
		if explicit_host.is_empty() and cur.get("meta") is Dictionary:
			explicit_host = String((cur.get("meta") as Dictionary).get("host_uid", ""))
		if not explicit_host.is_empty():
			next_parent = k.home._find_room_item_index(items, explicit_host)
		if next_parent < 0 and RoomLayout.get_item_place_layer(String(cur.get("id", "")), k.db) == "surface":
			for h_i in items.size():
				if h_i != root_idx and root_idx in k.home.surface_indices(items, h_i, k.db):
					next_parent = h_i
					break
		if next_parent < 0 or seen_up.has(next_parent):
			break
		root_idx = next_parent
		seen_up[root_idx] = true
	var added := {}
	for gi in [root_idx, idx]:
		if not added.has(gi):
			added[gi] = true
			out.append(gi)
	for child_i in k.home.surface_indices(items, root_idx, k.db):
		if not added.has(child_i):
			added[child_i] = true
			out.append(child_i)
	return out


func _indoor_group_blocked(rid: String, items: Array, idx: int, op: Dictionary) -> bool:
	var zone := "home:" + rid
	for gi in _indoor_group_indices(items, idx):
		var member: Dictionary = items[gi]
		if _blocked(String(member.get("uid", "")), member, zone) or k.home.is_room_item_occupied(rid, member, op):
			return true
	return false


func _held_item(req: Dictionary, peer: Dictionary, local: bool) -> String:
	var kind: String = TOOLS.get(req.get("op",""),"")
	if kind.is_empty():
		return ""
	var prop: String = k.player_actor.equipped_prop_id if local else peer.get("held_tool","")
	if prop.is_empty() or prop != req.get("held_tool",""):
		return ""
	for id in k.db.items:
		var item: Dictionary = k.db.items[id]
		if item.get("tool_kind") == kind and item.get("prop_id") == prop:
			return id
	return ""


func _apply(req: Dictionary, tool: String) -> Dictionary:
	_req_active_table_uids.clear()
	for t_uid in req.get("active_table_uids", []):
		var su := String(t_uid)
		if not su.is_empty():
			_req_active_table_uids[su] = true
	var res := _apply_inner(req, tool)
	_req_active_table_uids.clear()
	return res


func _apply_inner(req: Dictionary, tool: String) -> Dictionary:
	var a: Dictionary = req.args
	var op := String(req.op)
	var tm = k.tile_map
	var pid := String(a.get("pid",""))
	var p: Dictionary = tm.placements.get(pid,{})
	if op.begins_with("bulletin_"):
		return _note(req)
	if req.zone != "outdoors":
		return _indoor(req)
	var target := Vector2i(int(a.get("cx",-1)),int(a.get("cz",-1)))
	var pk := Pockets.new()
	pk.setup(k.db)
	var changes := {"ok":true,"items":[],"patch":{}}
	if op != "place" and (p.is_empty() or _outdoor_group_blocked(tm,pid) or not _near(req,p.cx,p.cz)):
		return {"ok":false,"reason":"invalid_target"}
	if op in ["place","move","move_flower"] and (not _near(req,target.x,target.y) or not tm.in_bounds(target.x,target.y)):
		return {"ok":false,"reason":"too_far"}
	var cell := Vector2i(int(p.get("cx",0)),int(p.get("cz",0)))
	var day: int = k.clock.get_current_day_key()
	var result := {"ok":false}
	match op:
		"water":
			if p.kind == "flower":
				result = k.flora_genetics.water_flower_area(cell,tm,false,req.guest_fp)
			elif p.kind == "crop":
				result = k.farming.water_crop_area(cell,tm,false,req.guest_fp)
		"harvest":
			result = k.farming.harvest_crop_at(cell,tm,pk,null,false,k.is_currently_raining())
			if result.ok:
				changes.items = [{"id":result.produce_id,"qty":result.qty}]
		"shake_tree":
			if Trees.is_fruit_tree(p) and int(p.get("fruit_count",3)) > 0:
				result = k.trees.shake_tree_at(cell.x,cell.y,day,k.session.world_seed)
				if result.get("outcome") != "fruit":
					return {"ok":false,"reason":"no_fruit"}
				for drop in result.spawned:
					tm.remove_placement(drop.id)
				changes.items = [{"id":result.fruit_id,"qty":result.spawned.size()}]
		"chop_wood","hit_rock":
			var rock := op == "hit_rock"
			if rock and (pid == k.rocks_dig.money_rock_id or p.get("money_rock",false)):
				return {"ok":false,"reason":"protected"}
			pk.add_item(tool if rock else "tool_stone_axe",1)
			pk.equip_slot(0)
			if rock:
				result = k.rocks_dig.hit_rock(pid,tm,pk,null,k.trees,null,k.db,null,Time.get_ticks_msec(),k.session.world_seed)
			elif int(k.rocks_dig.tree_chops_today.get(pid,0)) < 3:
				result = k.rocks_dig.chop_tree(pid,tm,pk,k.trees,k.db,null,k.session.world_seed,day)
			if result.ok and not result.get("expired",false):
				var dc: Vector2i = result.drop_cell
				var drop: Dictionary = tm.get_ground_placement_at(dc.x,dc.y)
				if not tm.placements.has(pid) or drop.get("kind") != "ground_item":
					return {"ok":false,"reason":"invalid_drop"}
				tm.remove_placement(drop.id)
				changes.items = [{"id":drop.item_id,"qty":1}]
		"toggle":
			if p.kind == "fence" and String(p.get("item_id","")).begins_with("fence_gate_") and p.get("meta",{}).get("gate_mode","auto") != "bolted":
				p = p.duplicate(true)
				p.meta.gate_mode = "open" if p.meta.get("gate_mode","auto") == "auto" else "auto"
				result.ok = tm.update_placement(pid,p)
			elif p.kind == "furniture" and k.db.item_has_tag(p.item_id,"light"):
				p = p.duplicate(true)
				p.meta = p.get("meta",{})
				p.meta.light_on = not p.meta.get("light_on",true)
				result.ok = tm.update_placement(pid,p)
				changes.patch.light = {"pid":pid,"on":p.meta.light_on}
		"move_flower":
			if p.kind == "flower" and tm.get_walkable_land(target.x,target.y) and tm.get_any_placement_at(target.x,target.y).is_empty():
				var flower := p.duplicate(true)
				flower.cx = target.x
				flower.cz = target.y
				result.ok = tm.update_placement(pid,flower)
		"place","move","rotate","stow":
			var actor := Vector2i(roundi(req.cx),roundi(req.cz))
			var occupied: Array = [k.get_player_cell()]
			for other in k.harbor_peers._peers.values():
				if other.zone == "outdoors":
					occupied.append(Vector2i(roundi(other.cx),roundi(other.cz)))
			if k.world_props != null:
				occupied.append_array(k.world_props.get_occupied_npc_cells())
			var catalog = k.world_props.catalog if k.world_props != null else null
			if op in ["place","move","rotate"]:
				var cand_iid := String(a.get("item_id","")) if op == "place" else String(p.get("item_id",""))
				var dest_cell := cell if op == "rotate" else target
				var cand_rot_deg := posmod(int(p.get("rot",0)) + 90, 360) if op == "rotate" else posmod(int(a.get("rot",0)) * 90, 360)
				var fp_out: Vector2i = Trees.compute_outdoor_tile_footprint(cand_iid, k.db, cand_rot_deg)
				for dz in range(maxi(1, fp_out.y)):
					for dx in range(maxi(1, fp_out.x)):
						var tx := dest_cell.x + dx
						var tz := dest_cell.y + dz
						if not tm.in_bounds(tx, tz):
							continue
						var dest_occ: Dictionary = tm.get_any_placement_at(tx, tz)
						if not dest_occ.is_empty() and (op == "place" or String(dest_occ.get("id","")) != pid) and _outdoor_group_blocked(tm, String(dest_occ.get("id",""))):
							return {"ok":false,"reason":"surface_locked"}
				if op in ["place","move"]:
					var snap_chk: Dictionary = Trees.Layout.snap(tm,k.db,catalog,cand_iid,target,"" if op == "place" else pid)
					if not snap_chk.is_empty() and _outdoor_group_blocked(tm,String(snap_chk.get("host_pid",""))):
						return {"ok":false,"reason":"surface_locked"}
			if op == "place":
				if not _soft(a.get("item_id","")):
					return {"ok":false,"reason":"invalid_item"}
				pk.add_item(a.item_id,1)
				var builder := Trees.new()
				builder.setup(k.db,tm,pk,null,null,null)
				builder.ground_seq = k.trees.ground_seq
				result = builder.place_furniture_from_pocket(0,actor,Vector2i.DOWN,int(a.get("rot",0))*90,target,occupied,null,catalog,"guest",String(req.get("guest_fp","")))
				pid = String(result.get("entry",{}).get("id",""))
				k.trees.ground_seq = builder.ground_seq
			elif p.kind == "furniture" and _soft(p.item_id) and tm.surface_children.get(pid,[]).is_empty():
				if op == "stow":
					# Ownership rule: a guest may only take back what that same guest placed, and the
					# item returns to the GUEST's pocket. Host/world furniture is never stowable by a guest.
					if not _guest_owns(p, req.get("guest_fp","")):
						return {"ok":false,"reason":"not_yours"}
					if Trees.Layout.locked(p):
						return {"ok":false,"reason":"item_locked"}
					var back_iid := String(p.get("item_id",""))
					if tm.remove_placement(pid).is_empty():
						return {"ok":false,"reason":"remove_failed"}
					result = {"ok":true}
					changes.items = [{"id":back_iid,"qty":1}]
				else:
					var rot := int(p.get("rot",0))+90 if op == "rotate" else int(a.get("rot",0))*90
					result = k.trees.move_placed_furniture(pid,cell if op == "rotate" else target,rot,tm,k.db,actor,occupied,catalog)
	if not result.get("ok",false):
		return {"ok":false,"reason":result.get("reason","invalid_target")}
	changes.patch.pid = pid
	changes.patch.placement = Snapshot.placement(tm.placements[pid]) if tm.placements.has(pid) else {}
	if not changes.patch.placement.is_empty():
		var out_piid := String(changes.patch.placement.get("item_id", changes.patch.placement.get("def_id", "")))
		if not out_piid.is_empty() and k.db != null and k.db.has_item(out_piid) and String(changes.patch.placement.get("kind", "")) in ["furniture", "fence"]:
			var base_out_p: Vector2i = Trees.compute_outdoor_tile_footprint(out_piid, k.db, 0)
			changes.patch.placement.bw = base_out_p.x
			changes.patch.placement.bh = base_out_p.y
	return changes


func _soft(iid: String) -> bool:
	return k.db.get_item_category(iid) == "furniture" and not k.db.get_item(iid).has("infra_kind") and iid not in ["furn_bulletin_board","furn_nook_terminal","furn_island_flagpole"] and not iid.begins_with("ugc_")


func _guest_owns(entry: Dictionary, fp: String) -> bool:
	## True only for furniture this guest placed (explicit marker; a fingerprint when the host knows it).
	var md_v: Variant = entry.get("meta", {})
	var md: Dictionary = md_v as Dictionary if (md_v is Dictionary) else {}
	if String(md.get("placed_by", "")).strip_edges().to_lower() != "guest":
		return false
	var owner_fp := String(md.get("placed_by_fp", "")).strip_edges()
	return owner_fp.is_empty() or fp.is_empty() or owner_fp == fp


func _indoor(req: Dictionary) -> Dictionary:
	var a: Dictionary = req.args
	var rid := String(req.zone).trim_prefix("home:")
	if not k.home.rooms.has(rid):
		return {"ok":false,"reason":"room_locked"}
	var pid := String(a.get("pid",""))
	var p: Dictionary = k.home.find_room_item(rid,pid)
	var pk := Pockets.new()
	pk.setup(k.db)
	if req.op == "place":
		if not _soft(a.get("item_id","")):
			return {"ok":false,"reason":"invalid_item"}
		pk.add_item(a.item_id,1)
	elif p.is_empty() or not _soft(p.id) or not _near(req,p.x2*0.5,p.z2*0.5):
		return {"ok":false,"reason":"invalid_target"}
	var x := float(a.get("cx",0))
	var z := float(a.get("cz",0))
	if req.op in ["move","place"] and not _near(req,x,z):
		return {"ok":false,"reason":"too_far"}
	var op := {"kind":req.op,"room_id":rid,"source":"pocket","source_idx":0,"uid":pid,"x2":roundi(x*2),"z2":roundi(z*2),"rot":int(a.get("rot",0))*90,"occupied_uids":k._sync_runtime_occupied_uids_for_room(rid, "home_clover")}
	var items: Array = k.home.rooms[rid].items
	if req.op != "place":
		var idx: int = k.home._find_room_item_index(items,pid)
		if idx < 0 or _indoor_group_blocked(rid,items,idx,op):
			return {"ok":false,"reason":"protected"}
	if req.op in ["place","move","rotate"]:
		var cand_iid := String(a.get("item_id","")) if req.op == "place" else String(p.get("id",""))
		var ignore_uid := "" if req.op == "place" else pid
		var cand_x2: int = int(p.get("x2",0)) if req.op == "rotate" else int(op.x2)
		var cand_z2: int = int(p.get("z2",0)) if req.op == "rotate" else int(op.z2)
		var cand_rot: int = posmod(int(p.get("rot",0)) + 90, 360) if req.op == "rotate" else posmod(int(op.rot), 360)
		var mask_info: Dictionary = k.home.get_room_mask_info(rid)
		var cand_rect := Rect2i(Vector2i(cand_x2,cand_z2),RoomLayout.get_item_footprint(cand_iid,k.db,cand_rot))
		for j in items.size():
			var ex: Dictionary = items[j]
			if not ignore_uid.is_empty() and String(ex.get("uid","")) == ignore_uid:
				continue
			var ex_rect := Rect2i(Vector2i(int(ex.get("x2",0)),int(ex.get("z2",0))),RoomLayout.get_item_footprint(String(ex.get("id","")),k.db,int(ex.get("rot",0))))
			if cand_rect.intersects(ex_rect) and _indoor_group_blocked(rid,items,j,op):
				return {"ok":false,"reason":"protected"}
		var pre_chk: Dictionary = RoomLayout.can_place(items,mask_info,cand_iid,cand_x2,cand_z2,cand_rot,k.db,ignore_uid)
		if bool(pre_chk.get("ok",false)):
			var dest_host_uid := String(pre_chk.get("host_uid",""))
			if not dest_host_uid.is_empty():
				var dh_idx: int = k.home._find_room_item_index(items,dest_host_uid)
				if dh_idx >= 0 and _indoor_group_blocked(rid,items,dh_idx,op):
					return {"ok":false,"reason":"protected"}
	var res: Dictionary
	var take_back: Array = []
	if req.op == "stow":
		# Ownership rule: a guest may only take back what that same guest placed, and the item
		# returns to the GUEST's pocket. Host furniture is never stowable by a guest.
		var idx_s: int = k.home._find_room_item_index(items,pid)
		if idx_s < 0 or not _guest_owns_group(items, idx_s, req.get("guest_fp","")):
			return {"ok":false,"reason":"not_yours"}
		var before_pk := JSON.stringify(k.pockets.slots)
		var before_st := JSON.stringify(k.home.storage_items)
		op["prefer_pocket"] = true
		res = k.home.apply_interior_op(op, pk, k.db, Vector2i(99999, 99999), k.tile_map)
		if not res.ok:
			return res
		if JSON.stringify(k.pockets.slots) != before_pk or JSON.stringify(k.home.storage_items) != before_st:
			return {"ok":false,"reason":"take_back_unsafe"}
		for s_v in pk.slots:
			var s_d := s_v as Dictionary
			if s_d.is_empty():
				continue
			take_back.append({"id":String(s_d.get("id","")),"qty":1})
		if take_back.is_empty() or take_back.size() > 6:
			return {"ok":false,"reason":"take_back_unsafe"}
	else:
		res = k.home.rotate_room_furniture(rid,pid,k.db,k.tile_map) if req.op == "rotate" else k.home.apply_interior_op(op,pk if req.op == "place" else k.pockets,k.db,Vector2i(99999, 99999),k.tile_map)
		if not res.ok:
			return res
		if req.op == "place":
			_stamp_guest_room_item(k.home.rooms[rid].items, res.get("placed", {}), String(req.get("guest_fp","")))
	var room_items_after: Array = k.home.rooms[rid].items
	var pub_items: Array = room_items_after.map(Snapshot.placement)
	for i in pub_items.size():
		var iid_in := String(room_items_after[i].get("id", ""))
		var fp_in: Vector2i = RoomLayout.get_item_footprint(iid_in, k.db, int(room_items_after[i].get("rot", 0)))
		var base_in: Vector2i = RoomLayout.get_item_footprint(iid_in, k.db, 0)
		pub_items[i].w = fp_in.x
		pub_items[i].h = fp_in.y
		pub_items[i].bw = base_in.x
		pub_items[i].bh = base_in.y
		for child in k.home.surface_indices(room_items_after,i,k.db):
			pub_items[child].host_uid = pub_items[i].uid
	var patch_data := {"room":rid,"items":pub_items}
	if JSON.stringify(patch_data).to_utf8_buffer().size() > 6000:
		patch_data = {"refresh_room":rid}
	var out := {"ok":true,"patch":patch_data}
	if not take_back.is_empty():
		out["items"] = take_back
	return out


func _guest_owns_group(items: Array, idx: int, fp: String) -> bool:
	## The stowed item AND everything stacked on it must belong to this guest, so a take-back can
	## never carry a host-placed tabletop item away with the guest's table.
	if not _guest_owns(items[idx] as Dictionary, fp):
		return false
	for ch_idx in k.home.surface_indices(items, idx, k.db):
		if not _guest_owns(items[ch_idx] as Dictionary, fp):
			return false
	return true


func _stamp_guest_room_item(items: Array, placed: Dictionary, fp: String) -> void:
	var uid := String(placed.get("uid", ""))
	if uid.is_empty():
		return
	for it_v in items:
		var it := it_v as Dictionary
		if String(it.get("uid", "")) != uid:
			continue
		var md_v: Variant = it.get("meta", {})
		var md: Dictionary = (md_v as Dictionary).duplicate(true) if (md_v is Dictionary) else {}
		md["placed_by"] = "guest"
		if not fp.is_empty():
			md["placed_by_fp"] = fp
		it["meta"] = md
		return


func _note(req: Dictionary) -> Dictionary:
	var a: Dictionary = req.args
	var board := false
	for p in k.tile_map.placements.values():
		if p.get("item_id") == "furn_bulletin_board" and _near(req,p.cx,p.cz):
			board = true
			break
	if not board:
		return {"ok":false,"reason":"missing_bulletin"}
	if req.op == "bulletin_post":
		var n: Dictionary = a.get("note",{}).duplicate()
		if n.get("author_fp") != req.guest_fp:
			return {"ok":false}
		n.game_date_label = Time.get_date_string_from_unix_time(k.clock.get_local_unix_sec())
		if k.mailbox.append_note(n):
			return {"ok":true,"patch":{"note":k.mailbox.bulletin_notes.back()}}
	else:
		for note in k.mailbox.bulletin_notes:
			if note.note_id == a.get("note_id") and (v.mode == "" or req.guest_fp == v.host_fp or note.author_fp == req.guest_fp):
				k.mailbox.bulletin_notes.erase(note)
				return {"ok":true,"patch":{"note_id":note.note_id}}
	return {"ok":false,"reason":"invalid_note"}


func patch(delta: Dictionary) -> void:
	if delta.has("unit_id"):
		var stock: Dictionary = k.villagers.cabin.stock
		var id = stock.find_key(delta.unit_id)
		if id != null:
			stock.erase(id)
	if delta.has("note"):
		k.mailbox.append_note(delta.note)
	if delta.has("note_id"):
		for note in k.mailbox.bulletin_notes:
			if note.note_id == delta.note_id:
				k.mailbox.bulletin_notes.erase(note)
				break
	if delta.has("room") and k.home.rooms.has(delta.room) and delta.get("items") is Array:
		k.home.rooms[delta.room].items = delta.items
	if delta.has("pid") and delta.get("placement") is Dictionary:
		var tm = k.tile_map
		v.scene.placement_patched = true
		if delta.placement.is_empty():
			tm.placements.erase(delta.pid)
		elif delta.placement.get("id") == delta.pid and tm.in_bounds(int(delta.placement.cx),int(delta.placement.cz)):
			tm.placements[delta.pid] = Snapshot.placement(delta.placement)
		tm.rebuild_placement_indices()
		k.tile_nav.rebuild_all()
	if delta.has("light"):
		_apply_light(delta.light)
	_refresh(delta)


func _apply_light(light: Dictionary) -> void:
	if light.on:
		k._outdoor_light_off_pids.erase(light.pid)
	else:
		k._outdoor_light_off_pids[light.pid] = true


func _refresh(delta: Dictionary) -> void:
	if delta.has("note") or delta.has("note_id"):
		if k.ui_root != null and k.ui_root.is_modal_open("mailbox_modal"):
			k.ui_root.mailbox_modal.refresh_notes()
		return
	if k.is_interior_active():
		k._interior_stage.reconcile()
		if k._interior_stage.site_id == k.Cabin.SITE:
			CabinUi.refresh(k)
		elif k.ui_root != null and k.ui_root.is_modal_open("decor_ui"):
			k.ui_root.decor_ui.refresh()
	elif k.world_props != null:
		var cell: Vector2i = k.get_player_cell()
		k.world_props.sync_active_props(k.tile_map.cell_to_acre(cell.x,cell.y),k._get_stream_radius(),true)
		if k.ui_root != null and k.ui_root.is_modal_open("outdoor_decor_ui"):
			k.ui_root.outdoor_decor_ui.refresh()


func edit_note(op: String, args: Dictionary) -> Dictionary:
	if v.mode != "":
		return request(op,args)
	return k.session.commit_op("player","bulletin",func():
		var auth: Dictionary = k.harbor_identity.ensure_identity()
		if not auth.ok:
			return auth
		var fp: String = k.harbor_identity.fp_id
		if op == "bulletin_post":
			args.note = {"author_fp":fp,"author_home":k.onboarding.island_name,"author_name":k.onboarding.player_name,
				"note_id":Crypto.new().generate_random_bytes(16).hex_encode(),"text":args.text,"utc_ms":int(Time.get_unix_time_from_system()*1000)}
		var cell: Vector2i = k.get_player_cell()
		return _note({"op":op,"args":args,"guest_fp":fp,"cx":cell.x,"cz":cell.y}))
