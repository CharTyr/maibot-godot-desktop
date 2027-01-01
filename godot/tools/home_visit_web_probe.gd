extends Node
## Test-only Web entry point. Use the real save, wallet, shelf and transaction handlers.

class Capture extends IsleHarborNetClient:
	func is_connected_online() -> bool:
		return true

	func send_home(frame: Dictionary) -> bool:
		sent_frames_log.append(frame.duplicate(true))
		return true


var k := IsleKernel.new()
var net := Capture.new()
var guest := "hb_1234567890abcdef"
var win


func _ready() -> void:
	win = JavaScriptBridge.get_interface("window")
	add_child(k)
	var boot := k.boot(null, PackedStringArray(["--isle-slot=slot_1","--isle-seed=973","--no-startup-save-select","--no-resident-gateway"]), "user://web_visit_qa")
	if not boot.ok:
		win.probeError = str(boot)
		return
	k.process_mode = Node.PROCESS_MODE_DISABLED
	if k.onboarding.phase == "checkin":
		k._on_checkin_completed("晴天","clover","north",1)
		k._do_place_partner_cabin(k.tile_map.get_plaza_cabin_cell(),false)
	if not k.villagers.manager_only:
		win.probeError = "fixture must persist cabin"
		return
	if not k.harbor_identity.has_identity():
		k.session.commit_op("test","seed",func():
			k.wallet.credit_bells(50000,true)
			return k.harbor_identity.ensure_identity())
	add_child(net)
	net.current_room_id = "home-TEST123"
	net.active_base_url = "http://127.0.0.1"
	k.harbor_net = net
	net.gift_receipts_enabled = true
	k.harbor_shared_items.net_client = net
	k.home_visit.mode = "HOST_HOME"
	k.home_visit.host_fp = k.harbor_identity.fp_id
	k.home_visit.host_online = true
	k.home_visit.ready = true
	k.clock.fixed_offset_sec += (12-int(k.clock.get_datetime().hour))*3600
	win.probeCommand = ""
	_report()


func _report() -> void:
	var stock: Dictionary = k.villagers.cabin.stock
	win.probeState = JSON.stringify({"money":k.wallet.pocket_bells+k.wallet.abd_bells,
		"escrow":k.nook_miles.harbor_escrow.map(func(e):return e.client_drop_id),
		"reserved":k.nook_miles.gift_reservations.keys(),"apples":k.pockets.count_item("fruit_apple"),
		"pending":k.nook_miles.home_pending.keys(),"items":k.pockets.count_item("furn_camp_stool"),
		"ledger":k.nook_miles.home_receipts.size(),"stock":stock.size(),"units":stock.values(),"generation":k.session.save_generation,
		"frames":net.sent_frames_log.map(func(m): return m.t),"room":net.current_room_id})


func _process(_delta: float) -> void:
	if win == null or win.probeCommand == null:
		return
	var cmd := String(win.probeCommand)
	var ops: Variant = k.home_visit.ops
	match cmd:
		"gifts":
			net.record_sent_for_test = true
			var cell: Vector2i = k._find_nearest_walkable_dry_cell(k.tile_map,k.tile_map.get_airport_tile()+Vector2i(0,-3))
			k.pockets.add_item("fruit_apple",1)
			var slot := k.pockets.slots.find_custom(func(x): return x.get("id") == "fruit_apple")
			var gifts := k.harbor_shared_items
			var drop: Dictionary = gifts.drop_gift_from_pocket(slot,cell,Vector2i.DOWN)
			gifts._ground_drops["d_web"] = {"gx":cell.x,"gz":cell.y,"owner_fp":guest,"item":{"meta":{"tabletop_box_ref":{}}}}
			var claim: Dictionary = gifts.claim_ground_drop("d_web",cell)
			if not drop.ok or not claim.ok:
				win.probeError = str([drop,claim])
		"recover_gifts":
			var msg := {"gift_inbox_complete":true,"gift_receipts":[],"returned_drop_ids":k.nook_miles.harbor_escrow.map(func(e):return e.client_drop_id)}
			k.home_visit._settle(msg)
			k.home_visit._confirm_gift_inbox(msg)
		"reserve":
			ops._queue("order",{"t":"shop_buy_req","tx_id":"order","price_g":500,"unit_id":"display","zone":"cabin:left"},-1,"furn_camp_stool")
		"retry":
			ops.retry_pending()
		"settle":
			ops.receive({"t":"shop_buy_ack","guest_fp":k.harbor_identity.fp_id,"tx_id":"order","ok":true,
				"price_g":500,"unit_id":"display","item":{"id":"furn_camp_stool","qty":1}})
		"host","replay":
			var cabin := k.villagers.cabin
			for iid in cabin.stock:
				if cabin.sales_room(iid) not in ["left","right"]:
					continue
				var zone := "cabin:"+cabin.sales_room(iid)
				k.harbor_peers.add_or_update_peer({"fp_id":guest,"zone":zone,"cx":0,"cz":0})
				ops.authorize({"t":"shop_buy_req","guest_fp":guest,"tx_id":"host_order","zone":zone,
					"unit_id":cabin.stock[iid],"price_g":int(k.db.get_item(iid).buy_price),"item_id":iid,"recovery":cmd=="replay"})
				break
		"switch":
			net.current_room_id = "home-ANOTHER"
	ops.flush_durable()
	_report()
	win.probeCommand = ""
