extends RefCounted
const Snapshot = preload("res://scripts/isle/social/isle_home_snapshot.gd")
const Scene = preload("res://scripts/isle/social/isle_guest_scene.gd")
const Ops = preload("res://scripts/isle/social/isle_home_ops.gd")
const Cabin = preload("res://scripts/isle/facilities/isle_cabin.gd")
const HOST := "HOST_HOME"
const VISIT := "VISIT_HOME"
var k: Node
var mode := ""
var ready := false
var host_fp := ""
var host_online := false
var tier := "default"
var tiers := {}
var people := {}
var facts := {}
var active_tables_by_zone := {}
var scene := Scene.new()
var ops := Ops.new()
var manifest_hash := ""
var npc_card := {}
var public_boxes := {}
var _cache := {}
# Only the last verified root is retained. Scene patches must never mutate these sections.
var _decoded := {}
var _patterns := {}
var _blueprints := {}
var _waiting := {}
var _download := ""
var _patches: Array[Dictionary] = []
var _sold_units := {}
var _epoch := 0
var _uploading := false
var upload_label := ""
var _pending_publish := {}
var _publish_after := 0
var _publish_delay := 1000
var _dirty := false
var _checked_revision := -1
var _host_snapshot := {}
var _elapsed := 0.0
var _retry := 0.0
var _deadline := 0
var _closing := false
var _npc_state := {}
var plaques := {}
var _warm := {}
var _recovering := ""
var _recover_after := 0
var _room_retry := {}
var _last_recovery := ""
var _recover_until := 0
var _recovered := false
var _gift_retry := false
var _sync_after := 0
var _pre_visit_controlled_cid := ""
var _pre_visit_view_cid := ""
var _captured_departure_prep := false


func setup(kernel: Node) -> void:
	k = kernel
	ops.visit = weakref(self)


func bind_network(net: Node) -> void:
	net.home_message.connect(message)
	net.server_error.connect(func(msg):
		if mode == HOST and msg.get("action") == "home_snapshot" and not _pending_publish.is_empty() and msg.get("snapshot_manifest_hash",_pending_publish.hash) == _pending_publish.hash:
			_defer_publish(int(msg.get("retry_after_ms",0)))
		if mode != "" and msg.get("code") == "rate_limited" and msg.get("action") in ["move","state"]:
			_sync_after = Time.get_ticks_msec() + maxi(300,int(msg.get("retry_after_ms",0))))
	net.welcome_received.connect(welcome)
	net.peer_joined.connect(joined)
	net.peer_resumed.connect(joined)
	net.peer_grace.connect(func(fp, _until):
		if mode == VISIT and fp == host_fp:
			host_online = false
			toast("主人暂时离线，等候重连"))
	net.blob_ready.connect(_blob)
	net.blob_failed.connect(func(h, _why):
		if _waiting.has(h):
			finish("家园数据缺失，已取消访问"))
	net.state_changed.connect(func(st, _label):
		if st == "offline" and mode != "" and not _closing:
			finish("连接中断，已结束串门"))
	net.peer_left.connect(func(fp, _f, _d):
		tiers.erase(fp))


func toast(label: String) -> void:
	if k.ui_root != null:
		k.ui_root.show_toast(label)


func start(host: bool, code := "", manual := false, explicit_cid: String = "") -> Dictionary:
	if not manual:
		return {"ok":false,"reason":"manual_player_ui_only"}
	var depart_cid := "clover"
	if not host:
		var clean_exp := explicit_cid.strip_edges().to_lower()
		if not clean_exp.is_empty():
			if not k.is_playable_resident(clean_exp):
				return {"ok":false,"reason":"unknown_resident"}
			depart_cid = clean_exp
		else:
			var cur_ctl := String(k.get("controlled_cid")).strip_edges().to_lower()
			depart_cid = cur_ctl if k.is_playable_resident(cur_ctl) else "clover"
	var stage_busy: bool = k.is_interior_active()
	var depart_swim: bool = bool(k.is_resident_swimming(depart_cid)) if (not host and k.has_method("is_resident_swimming")) else bool(k.swim_state.is_in_water())
	if _recovering != "" or mode != "" or k.harbor_net.net_state != k._harbor_net_script().STATE_OFFLINE or k.is_away_from_main_island() or k.onboarding.phase != "active" or k.onboarding.tent_pending or k.villagers.cabin_pending or stage_busy:
		return {"ok":false,"reason":"home_unavailable"}
	if depart_swim:
		return {"ok":false,"reason":"home_unavailable" if (host or depart_cid == "clover") else "player_swimming"}
	if not host:
		if k.has_method("_is_resident_resting") and bool(k.call("_is_resident_resting", depart_cid)):
			return {"ok":false,"reason":"resident_sleeping"}
		if k.fishing != null and k.fishing.has_method("is_resident_casting") and bool(k.fishing.call("is_resident_casting", depart_cid)):
			return {"ok":false,"reason":"resident_fishing"}
	var pass_ok: bool = k._harbor_excursion_script().is_harbor_pass_unlocked(k.nook_stop,k.pockets,k.home)
	if not pass_ok and not host:
		pass_ok = k._harbor_excursion_script().is_harbor_pass_unlocked(k.nook_stop, k.get_resident_pockets(depart_cid), k.get_resident_home(depart_cid))
	if not pass_ok:
		return {"ok":false,"reason":"harbor_pass_required"}
	code = code.strip_edges().to_upper()
	if not host and (code.length() < 6 or code.length() > 8):
		return {"ok":false,"reason":"invalid_passcode"}
	for letter in code:
		if letter not in "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789":
			return {"ok":false,"reason":"invalid_passcode"}
	if k.harbor_net.resolve_server_base_url().is_empty():
		return {"ok":false,"reason":"no_server_configured"}
	var prep: Dictionary = k.session.commit_op("player","home_prepare",func():
		k.terraforming.force_helmet_off()
		return k.harbor_identity.ensure_identity())
	if not prep.ok:
		return prep
	k._deactivate_terraforming_helmet()
	k._stand_up_if_seated(true, "clover" if host else depart_cid)
	if k.ui_root != null:
		k.ui_root.close_all_modals()
	if not host:
		_pre_visit_controlled_cid = String(k.get("controlled_cid")).strip_edges().to_lower()
		_pre_visit_view_cid = String(k.get("view_cid")).strip_edges().to_lower()
		_captured_departure_prep = true
		if depart_cid == "clover" and k.hero_life != null:
			k.hero_life.interrupt(k,false)
		if k.has_method("_prepare_resident_for_island_departure"):
			k.call("_prepare_resident_for_island_departure", depart_cid)
		if k.has_method("_capture_stay_behind_positions"):
			k.call("_capture_stay_behind_positions")
		k.traveling_cid = depart_cid
		k.controlled_cid = depart_cid
		k.view_cid = depart_cid
		if depart_cid != "clover" and k.player_actor != null:
			k.bake_resident_appearance_onto_actor(k.player_actor, depart_cid)
			k._sync_player_handheld_prop()
	elif k.hero_life != null:
		_pre_visit_controlled_cid = ""
		_pre_visit_view_cid = ""
		_captured_departure_prep = false
		k.hero_life.interrupt(k,false)
	mode = HOST if host else VISIT
	k.session.hosting_home = host
	_epoch += 1
	_deadline = Time.get_ticks_msec() + 45000
	k._start_harbor_multiplayer_session()
	if host:
		host_fp = k.harbor_identity.fp_id
		_publish(true)
	else:
		k.harbor_net.connect_harbor(k._build_harbor_self_profile(),"home",0,code)
	return {"ok":mode != "","reason":"connecting" if mode != "" else "connection_failed","traveling_cid":("" if host else depart_cid)}


func _defer_publish(wait_ms := 0) -> void:
	_pending_publish.clear()
	_dirty = true
	_publish_after = Time.get_ticks_msec() + maxi(wait_ms,_publish_delay)
	_publish_delay = mini(30000,2*_publish_delay)


func _confirm_publish(hash_id: String, reconnect: bool) -> void:
	# A successful WebSocket send is not a commit. Only RoomDO knows the late-join root.
	if _pending_publish.get("hash") == hash_id:
		public_boxes = _pending_publish.boxes
		npc_card = _pending_publish.npc
	elif hash_id != manifest_hash:
		public_boxes = {}
		npc_card = {}
		_dirty = true
	if reconnect or _pending_publish.get("hash") == hash_id:
		_pending_publish.clear()
		_publish_after = 0
		_publish_delay = 1000
	manifest_hash = hash_id
	_sync_table_rules()


func _publish(opening: bool) -> void:
	if _uploading or mode != HOST or ops.awaiting_storage() or not _pending_publish.is_empty() or Time.get_ticks_msec() < _publish_after:
		return
	_dirty = false
	_checked_revision = k.session.world_revision
	var packet := Snapshot.update_packet(k,_host_snapshot)
	if packet.is_empty():
		finish("家园数据无法安全打包")
		return
	# After a lost echo even a local revert must reassert the old root.
	if not opening and packet.hash == manifest_hash and _publish_after == 0:
		if npc_card.is_empty():
			npc_card = packet.assets.people.starter_uchi
			public_boxes = packet.assets.boxes
			_sync_table_rules()
		return
	_uploading = true
	var stamp := _epoch
	var deadline := _deadline if opening else Time.get_ticks_msec() + 45000
	k.harbor_net.upload_snapshot(packet.blobs,deadline,func(res):
		if stamp != _epoch or mode != HOST:
			return
		_uploading = false
		_update_upload_label("")
		if not res.ok:
			if res.reason == "missing_snapshot_api":
				finish("海港缺少分片查询接口，请更新服务后再开门")
			elif opening:
				if res.reason == "quota_deadline":
					finish("上传配额需等待更久，请稍后开门")
				else:
					finish("公开快照上传失败，未开门")
			else:
				_defer_publish()
			return
		_pending_publish = {"hash":packet.hash,"boxes":packet.assets.boxes,"npc":packet.assets.people.starter_uchi,"until":Time.get_ticks_msec()+6000}
		if opening:
			var profile: Dictionary = k._build_harbor_self_profile()
			profile.snapshot_manifest_hash = packet.hash
			k.harbor_net.connect_harbor(profile,"host_open")
		elif not k.harbor_net.send_home({"t":"home_snapshot","snapshot_manifest_hash":packet.hash}):
			_defer_publish())


func _sync_table_rules() -> void:
	for box in public_boxes:
		var info: Dictionary = public_boxes[box]
		if info.get("license") != "play_only":
			continue
		var bundle: Dictionary = k.ugc_registry.get_tabletop_box_bundle_set(box)
		if not bundle.get("ok",false) or not k.harbor_net.send_home({
			"t":"home_table_rules","manifest_hash":info.manifest_hash,"manifest":bundle.manifest}):
			finish("桌游规则同步失败")
			return


func welcome(msg: Dictionary) -> void:
	if _recovering != "" and msg.get("recover_only",false):
		if msg.get("room_id") != _recovering or k.harbor_net.current_room_id != _recovering:
			return
		_settle(msg)
		var gifts_confirmed := _confirm_gift_inbox(msg)
		_gift_retry = not gifts_confirmed
		_recovered = gifts_confirmed and (msg.get("host_fp") != k.harbor_identity.fp_id or msg.get("host_finalized",false))
		_recover_until = Time.get_ticks_msec() + 1800
		return
	if mode == "":
		return
	if msg.get("room_kind") != "homestead" or (mode == HOST and msg.get("host_fp") != host_fp):
		finish("家园身份不匹配")
		return
	host_fp = msg.host_fp
	var room: String = k.harbor_net.current_room_id
	if not k.nook_miles.home_recovery.has(room):
		var marked: Dictionary = ops._local().commit_op("system","home_reconciliation_route",func():
			k.nook_miles.home_recovery[room] = k.harbor_net.active_base_url.sha256_text()
			return {"ok":true})
		if not marked.ok:
			finish("无法记录对账信息，已安全退出")
			return
	host_online = msg.get("host_online",true)
	tier = msg.get("tier","default")
	active_tables_by_zone = (msg.get("home_active_tables", {}) as Dictionary).duplicate(true) if (msg.get("home_active_tables") is Dictionary) else {}
	if k.has_method("_sync_all_home_runtime_occupied_uids"):
		k.call("_sync_all_home_runtime_occupied_uids")
	for peer in msg.get("peers",[]):
		joined(peer)
	for ack in msg.get("home_receipts",[]):
		ops.receive(ack)
	if mode == HOST:
		_confirm_publish(msg.snapshot_manifest_hash,true)
		if mode != HOST:
			return
		ready = true
		_dirty = true
		_npc_state.clear()
		toast("已开门 · 暗号 " + k.harbor_net.current_passcode)
	else:
		k.harbor_peers.max_remote_peers = 9
		if msg.get("npc") is Dictionary:
			_npc_state = msg.npc
		_load(msg.get("snapshot_manifest_hash",""),msg.get("sold_units",[]))
		if tier == "default":
			_eject_private()
	ops.retry_pending()


func joined(peer: Dictionary) -> void:
	if mode == "":
		return
	var fp := String(peer.get("fp_id",""))
	if fp == "" or fp == k.harbor_identity.fp_id:
		return
	people[fp] = peer.get("name","旅人")
	if mode == HOST:
		_npc_state.clear()
		if k.harbor_identity.is_blocked(fp):
			k.harbor_net.send_home({"t":"home_block","target_fp":fp,"blocked":true})
		var remembered: String = k.nook_miles.trusted_guest_tiers.get(fp,"default")
		if remembered != "default":
			set_tier(fp,remembered)
	elif fp == host_fp:
		host_online = true


func set_tier(fp: String, value: String) -> bool:
	if mode != HOST or not k.harbor_peers.has_peer(fp) or value not in ["default","assist","full","kick"]:
		return false
	if value == "kick":
		return k.harbor_net.send_home({"t":"kick_peer","target_fp":fp})
	return k.harbor_net.send_home({"t":"set_guest_tier","target_fp":fp,"tier":value})


func can_enter(site: String, room: String) -> bool:
	if mode != VISIT:
		return true
	if site == Cabin.SITE and room in ["main","left","right","clothes"]:
		return true
	if site == "cafe_shop":
		return k.cafe.is_open
	if tier in ["assist","full"] and ((site == "home:player" and room in k.home.get_unlocked_rooms()) or (site == Cabin.SITE and room == "upstairs")):
		return true
	toast("主人尚未开放这个房间")
	return false


func _eject_private() -> void:
	var z: String = k.multiplayer_zone()
	if z.begins_with("home:") or z == "cabin:upstairs":
		k._stand_up_if_seated(true)
		k.ui_root.close_all_modals()
		k.exit_interior()
		k._sync_harbor_local_move()


func _load(hash_id: String, sold: Array) -> void:
	for unit in sold:
		_sold_units[unit] = true
	if hash_id == manifest_hash and ready and _download.is_empty():
		_filter_sold(k.villagers.cabin.stock)
		return
	_download = hash_id
	_patches.clear()
	_waiting.clear()
	_cache.clear()
	_deadline = Time.get_ticks_msec() + 45000
	_need([hash_id])


func _filter_sold(stock: Dictionary) -> void:
	for id in stock.keys():
		if _sold_units.has(stock[id]):
			stock.erase(id)


func _need(hashes: Array) -> bool:
	for hash_id in hashes:
		if not hash_id is String or not k._harbor_net_script().is_valid_sha256_hex(hash_id):
			finish("快照索引无效")
			return false
		if not _cache.has(hash_id) and not _waiting.has(hash_id):
			_waiting[hash_id] = true
			k.harbor_net.fetch_blob(hash_id)
	return _waiting.is_empty()


func _blob(h: String, obj: Dictionary) -> void:
	if mode != VISIT or not _waiting.erase(h):
		return
	_cache[h] = obj
	if not _waiting.is_empty():
		return
	var root: Dictionary = _cache[_download]
	var sections := []
	for field in Snapshot.SECTIONS:
		if _decoded.is_empty() or _decoded.manifest[field] != root.get(field):
			sections.append(root.get(field,""))
	if not _need(sections):
		return
	var parts := []
	for section in sections:
		var list = _cache[section].get("parts")
		if not list is Array or list.size() > 360:
			finish("快照分片无效")
			return
		parts.append_array(list)
	if not _need(parts):
		return
	var decoded := Snapshot.decode(root,_cache,_decoded)
	if decoded.is_empty() or decoded.assets.blueprints.size() > 256 or decoded.assets.patterns.size() > 256:
		finish("快照校验失败")
		return
	if _decoded.is_empty() or _decoded.manifest.assets != root.assets:
		if not _need(decoded.assets.blueprints.values() + decoded.assets.patterns.values()):
			return
		_patterns = Snapshot.resolve_patterns(decoded.assets.patterns,_cache)
		if _patterns.size() != decoded.assets.patterns.size():
			finish("图案校验失败")
			return
		_blueprints.clear()
		for iid in decoded.assets.blueprints:
			var hash_id: String = decoded.assets.blueprints[iid]
			var validated: Dictionary = k.harbor_shared_items.validate_and_register_remote_blueprint(hash_id,_cache[hash_id])
			if not validated.ok:
				finish("木雕校验失败")
				return
			_blueprints[iid] = validated.item_id
	var data := decoded.duplicate()
	data.assets = decoded.assets.duplicate()
	data.assets.patterns = _patterns
	data.interiors_and_shop_chunk = decoded.interiors_and_shop_chunk.duplicate(true)
	if not _blueprints.is_empty():
		data.terrain_chunk = decoded.terrain_chunk.duplicate()
		data.outdoor_world_chunk = decoded.outdoor_world_chunk.duplicate(true)
		data.terrain_chunk.placements = data.outdoor_world_chunk
		for room in data.interiors_and_shop_chunk.home.rooms.values():
			for entry in room.items:
				if _blueprints.has(entry.id):
					entry.id = _blueprints[entry.id]
		for p in data.outdoor_world_chunk.values():
			if _blueprints.has(p.get("item_id")):
				p.item_id = _blueprints[p.item_id]
	_filter_sold(data.interiors_and_shop_chunk.cabin.stock)
	if not scene.install(k,data):
		finish("无法载入家园")
		return
	_decoded = decoded
	manifest_hash = _download
	_download = ""
	_cache.clear()
	if scene.needs_bind:
		Scene.bind_scene(k,true,not ready)
	npc_card = data.assets.people.starter_uchi
	public_boxes = data.assets.boxes
	if not ready:
		toast("抵达 " + k.tile_map.island_name)
	ready = true
	for patch in _patches:
		ops.patch(patch)
	_patches.clear()
	k._sync_harbor_local_move()
	if not _npc_state.is_empty():
		_apply_npc(_npc_state)


func partner_actor():
	if k.is_interior_active() and k._interior_stage._indoor_npc_actors.has("starter_uchi"):
		return k._interior_stage._indoor_npc_actors.starter_uchi
	return k.world_props.get_npc_actor("starter_uchi") if k.world_props != null else null


func _sync_npc() -> void:
	var actor = partner_actor()
	var indoor: bool = k.is_interior_active() and k._interior_stage._indoor_npc_actors.has("starter_uchi")
	var zone: String = k.multiplayer_zone() if indoor else "outdoors"
	if not indoor and k.autonomy != null and k.autonomy.is_partner_in_cabin("starter_uchi"):
		zone = "cabin:main"
	var pos := Vector2(0,1)
	if actor != null and (indoor or zone == "outdoors"):
		var wp: Vector3 = actor.current_anchor_pos
		pos = k._harbor_peers_script().world_to_grid(wp) if not indoor else Vector2(wp.x,wp.z)
	elif zone == "outdoors":
		return
	var move := {"t":"peer_npc_move","zone":zone,"cx":pos.x,"cz":pos.y,"tx":pos.x,"tz":pos.y,"waypoints":[[pos.x,pos.y]]}
	var state := npc_card.duplicate()
	state.merge({"t":"peer_npc_state","zone":zone,"cx":pos.x,"cz":pos.y,"held_tool":actor.equipped_prop_id if actor != null else "","seat_uid":actor.occupied_socket_uid if actor != null else "","bubble":""})
	if zone != "outdoors" and not state.seat_uid.is_empty():
		state.seat_uid = zone + ":" + state.seat_uid
	if actor != null:
		state.bubble = String(actor.active_bubble_info.get("text","")).left(100)
	if state != _npc_state:
		k.harbor_net.send_home(move)
		k.harbor_net.send_home(state)
		_npc_state = state


func _apply_npc(msg: Dictionary) -> void:
	_npc_state.merge(msg,true)
	if not ready:
		return
	var p := npc_card.duplicate()
	p.merge(_npc_state,true)
	p.fp_id = "starter_uchi"
	if not k.harbor_peers.has_peer(p.fp_id):
		k.harbor_peers.add_or_update_peer(p)
	if msg.get("t") == "peer_npc_move":
		k.harbor_peers.apply_peer_move(p)
	else:
		k.harbor_peers.apply_peer_state(p)
	if not String(msg.get("bubble","")).is_empty() and p.get("zone") == k.multiplayer_zone():
		k.harbor_peers.apply_peer_chat({"from_fp":p.fp_id,"text":msg.bubble})


func message(msg: Dictionary) -> void:
	if mode == "" and k.harbor_net.current_room_id.begins_with("home-"):
		if msg.t in ["shop_buy_ack","home_op_ack"]:
			ops.receive(msg)
		elif msg.t == "home_closed":
			_settle(msg)
		elif _recovering != "" and msg.get("recovery",false) and msg.t in ["home_op_req","shop_buy_req"]:
			ops.authorize(msg)
		return
	if mode == "":
		return
	match msg.t:
		"home_closed","kicked":
			_settle(msg)
			finish("本次串门已结束")
		"guest_tier":
			if mode == HOST:
				tiers[msg.target_fp] = msg.tier
				k.session.commit_op("player","remember_guest",func():
					k.nook_miles.remember_guest(msg.target_fp,msg.tier)
					return {"ok":true})
			elif msg.target_fp == k.harbor_identity.fp_id:
				tier = msg.tier
				if tier != "full" and k.ui_root != null:
					if k.ui_root.is_modal_open("outdoor_decor_ui"):
						k.ui_root.outdoor_decor_ui.close_mode()
					if k.ui_root.is_modal_open("decor_ui"):
						k.ui_root.decor_ui.close_mode()
				if tier == "default":
					_eject_private()
		"peer_npc_left":
			_npc_state.clear()
			k.harbor_peers.remove_peer("starter_uchi")
		"peer_npc_move","peer_npc_state":
			if mode == VISIT:
				_apply_npc(msg)
		"home_snapshot":
			if mode == VISIT:
				_load(msg.snapshot_manifest_hash,msg.get("sold_units",[]))
			elif mode == HOST:
				_confirm_publish(msg.snapshot_manifest_hash,false)
		"home_op_req","shop_buy_req":
			if mode == HOST:
				ops.authorize(msg)
		"home_op_ack","shop_buy_ack":
			ops.receive(msg)
		"home_active_tables":
			if mode == HOST and msg.get("tables_by_zone") is Dictionary:
				active_tables_by_zone = (msg["tables_by_zone"] as Dictionary).duplicate(true)
				if k.has_method("_sync_all_home_runtime_occupied_uids"):
					k.call("_sync_all_home_runtime_occupied_uids")
				if k.ui_root != null:
					if k.ui_root.is_modal_open("outdoor_decor_ui"):
						k.ui_root.outdoor_decor_ui.refresh()
					if k.ui_root.is_modal_open("decor_ui"):
						k.ui_root.decor_ui.refresh()
		"home_world_patch":
			if mode == VISIT and msg.patch.get("sold_out",false):
				_sold_units[msg.patch.unit_id] = true
			if mode == VISIT and _download != "":
				_patches.append(msg.patch)
			if mode == VISIT and ready:
				ops.patch(msg.patch)


func _settle(msg: Dictionary) -> void:
	k.harbor_shared_items.reconcile_against_bye_ack(msg)
	for gift in msg.get("gift_receipts",[]):
		k.harbor_shared_items.on_drop_claimed(gift)
	# Absence from the undelivered inbox cannot prove a reservation never landed.
	for ack in msg.get("home_receipts",[]):
		ops.receive(ack)


func _confirm_gift_inbox(msg: Dictionary) -> bool:
	var room: String = k.harbor_net.gift_room_key()
	if room.is_empty() or not msg.get("gift_inbox_complete",false) or not msg.get("gift_receipts") is Array:
		return false
	var outstanding := {}
	for receipt in msg.gift_receipts:
		outstanding[receipt.drop_uid] = true
	var miles = k.nook_miles
	if not miles.gift_reservations.values().has(room) and not miles.unsettled_deliveries.values().has(room):
		return outstanding.is_empty()
	var result: Dictionary = k.session.commit_op("system","home_gift_inbox",func():
		for records in [miles.gift_reservations,miles.unsettled_deliveries]:
			for uid in records.keys():
				if records[uid] == room and not outstanding.has(uid) and not miles.pending_tabletop_gifts.has(uid):
					records.erase(uid)
		return {"ok":true})
	# Only a subsequent authenticated inbox proves that the receipt ACK arrived.
	return result.ok and outstanding.is_empty()


func _reconcile_idle() -> void:
	var now := Time.get_ticks_msec()
	if k.is_on_harbor() or k.session == null or k.session.read_only or k._startup_select_mode:
		return
	var routes: Dictionary = k.nook_miles.home_recovery
	if _recovering.is_empty() and routes.is_empty():
		return
	var net = k.harbor_net
	if _recovering != "":
		if now < _recover_until:
			return
		var keep: bool = not _recovered or k.session.commit_unknown_locked or ops.awaiting_storage() or net.current_room_id != _recovering
		for entry in k.nook_miles.home_pending.values():
			keep = keep or entry.get("room_id") == _recovering
		for drop in k.nook_miles.harbor_escrow:
			keep = keep or drop.get("gift_room") == net.gift_room_key()
		for records in [k.nook_miles.gift_reservations,k.nook_miles.unsettled_deliveries]:
			keep = keep or records.values().has(net.gift_room_key())
		if not keep:
			var saved: Dictionary = k.session.commit_op("system","home_recovered",func():
				ops.release_room(ops._room())
				routes.erase(_recovering)
				return {"ok":true})
			keep = not saved.ok
		if keep:
			_room_retry[_recovering] = now + (2500 if _gift_retry else 30000)
		else:
			_room_retry.erase(_recovering)
		net.leave_room_gracefully()
		_recovering = ""
		_recover_after = now + 500
		return
	if now < _recover_after or routes.is_empty() or net.net_state != k._harbor_net_script().STATE_OFFLINE:
		return
	_recover_after = now + 1000
	var rooms := routes.keys()
	var first := rooms.find(_last_recovery) + 1
	var server: String = net.resolve_server_base_url().sha256_text()
	for i in rooms.size():
		var room: String = rooms[(first+i) % rooms.size()]
		if routes[room] != server or now < _room_retry.get(room,0):
			continue
		_last_recovery = room
		_room_retry[room] = now + 30000
		var probes := []
		for entry in k.nook_miles.home_pending.values():
			if entry.get("room_id") == room:
				var wire: Dictionary = entry.wire
				probes.append({"tx_id":wire.tx_id} if wire.has("tx_id") else {"req_id":wire.req_id})
		var gift_room: String = (net.resolve_server_base_url()+"|"+room).sha256_text()
		for drop in k.nook_miles.harbor_escrow:
			if drop.get("gift_room") == gift_room and probes.size() < 48:
				probes.append({"client_drop_id":drop.client_drop_id})
		if net.recover_home(room,probes):
			_recovering = room
			_recover_until = now + 9500
			_gift_retry = false
			_recovered = false
			return


func _occupancy() -> void:
	if k.world_props == null or k.ui_root == null:
		return
	var counts := {}
	for peer in k.harbor_peers._peers.values():
		var key: String = String(peer.zone).get_slice(":",0)
		if key != "outdoors":
			counts[key] = counts.get(key,0) + 1
	if mode == HOST and k.autonomy != null and k.autonomy.is_partner_in_cabin("starter_uchi"):
		counts.cabin = counts.get("cabin",0) + 1
	for key in plaques.keys():
		if not counts.has(key):
			_remove_plaque(key)
	for key in counts:
		if not plaques.has(key):
			for building in k.tile_map.placements.values():
				var kind: String = building.kind
				var family := String({"player_house":"home","player_tent":"home","villager_house":"cabin","villager_tent":"cabin","cafe_cabin":"cafe_shop"}.get(kind,""))
				if family != key:
					continue
				var anchor: Vector3 = k.tile_map.cell_center_world(int(building.cx)+int(building.w)/2,int(building.cz)+int(building.h)-1)
				plaques[key] = {"anchor_world":anchor+Vector3.UP*3.3,"has_anchor":true}
				var lamp := OmniLight3D.new()
				lamp.light_color = Color("#FFC37B")
				lamp.light_energy = 1.35
				lamp.omni_range = 3.1
				k.world_props.add_child(lamp)
				lamp.position = anchor + Vector3(0,1.8,0.7)
				_warm[key] = lamp
				break
		if plaques.has(key):
			if plaques[key].get("count",0) != counts[key] and k.ui_root.world_bubble_overlay != null:
				k.ui_root.world_bubble_overlay.notify_actors_changed()
			plaques[key].count = counts[key]
			plaques[key].text = "屋内 %d 人" % counts[key]


func _remove_plaque(key: String) -> void:
	if is_instance_valid(_warm.get(key)):
		_warm[key].queue_free()
	_warm.erase(key)
	plaques.erase(key)


func sync_zone() -> void:
	var pose: Dictionary = k._build_harbor_live_pose_ctx()
	pose.seat_uid = k._harbor_active_seat_uid
	k.harbor_net.send_state(pose)


func _update_upload_label(label: String) -> void:
	if upload_label != label:
		upload_label = label
		k._sync_harbor_overlay_route()


func tick(delta: float) -> void:
	ops.flush_durable()
	if mode == "":
		_reconcile_idle()
		return
	if _uploading:
		_update_upload_label(k.harbor_net.snapshot_upload_progress())
	if (not ready or _download != "") and Time.get_ticks_msec() >= _deadline:
		finish("连接超时，已结束串门")
		return
	if not ready or not k.harbor_net.is_connected_online():
		return
	if mode == HOST and not _pending_publish.is_empty() and Time.get_ticks_msec() >= _pending_publish.until:
		_defer_publish()
	if _sync_after > 0 and Time.get_ticks_msec() >= _sync_after:
		_sync_after = 0
		sync_zone()
	_elapsed += delta
	_retry += delta
	if _elapsed >= 0.25:
		_elapsed = 0
		_occupancy()
		if mode == HOST:
			_sync_npc()
	if _retry >= 2.0:
		_retry = 0
		ops.retry_pending()
		if mode == HOST and (_dirty or _checked_revision != k.session.world_revision):
			_publish(false)


func finish(reason := "已结束串门") -> void:
	if _closing or mode == "":
		return
	_closing = true
	for key in plaques.keys():
		_remove_plaque(key)
	_epoch += 1
	var hosted := mode == HOST
	var returning_cid := String(k.call("get_traveler_cid")) if (not hosted and k.has_method("get_traveler_cid")) else "clover"
	var was_ready := ready
	var island: String = k.tile_map.island_name
	if hosted:
		k.harbor_net.send_home({"t":"close_home"})
	if k.ui_root != null:
		k.ui_root.close_all_modals()
	var swapped := not scene.original.is_empty()
	if swapped:
		if k.is_interior_active():
			k.exit_interior()
		k._stand_up_if_seated(true, returning_cid)
		if k.player_controller != null:
			k.player_controller.cancel_click_walk(true)
			k.player_controller.set_swim_context(null,null,null)
		## R3-01: a Home Visit EXIT restores the home scene: hard-stop EVERY resident body first.
		if k.has_method("_cancel_all_resident_executions"):
			k.call("_cancel_all_resident_executions", "home_visit_exit")
		if k.has_method("force_land_all_non_hero_swims"):
			k.call("force_land_all_non_hero_swims")
		k.swim_state.reset_on_tour_return()
		if k.diving != null:
			k.diving.reset_runtime()
		k._clear_outdoor_critter_runtime()
		scene.restore(k)
	mode = ""
	if not hosted:
		k._pending_travel_return_cid = returning_cid
		k.traveling_cid = ""
		if returning_cid != "clover" and k.has_method("_refresh_player_closet_appearance"):
			k._refresh_player_closet_appearance()
	_recover_after = Time.get_ticks_msec() + 3000
	ready = false
	k.session.hosting_home = false
	k._stop_harbor_multiplayer_session()
	if not hosted and swapped:
		Scene.bind_scene(k,false,true)
		k._pending_travel_return_cid = ""
		k.check_and_apply_day_rollover()
		if k.diving != null:
			if k.tile_map != null and not k.tile_map.is_lake() and k.sea_field != null:
				var anchor: Vector3 = k.player_actor.current_anchor_pos if k.player_actor != null else Vector3.ZERO
				k.diving.restore_otter_if_pending(k.clock.get_current_day_key(), k.clock.high_water_day_key, k.sea_field, anchor)
			else:
				k.diving.otter_visible = false
				k.diving.otter_active_pos = Vector3.ZERO
			if k.world_props != null:
				k.world_props.sync_m5_world_effects(k.diving, k.designs)
	elif not hosted:
		if k.has_method("_clear_stay_behind_actors"):
			k.call("_clear_stay_behind_actors")
		var saved_sb: Variant = k.get("_saved_stay_behind_positions")
		if saved_sb is Dictionary:
			(saved_sb as Dictionary).clear()
		k._pending_travel_return_cid = ""
		if _captured_departure_prep:
			var restore_ctl := _pre_visit_controlled_cid if (not _pre_visit_controlled_cid.is_empty() and k.has_method("is_playable_resident") and bool(k.call("is_playable_resident", _pre_visit_controlled_cid))) else "clover"
			var restore_view := _pre_visit_view_cid if (not _pre_visit_view_cid.is_empty() and k.has_method("is_playable_resident") and bool(k.call("is_playable_resident", _pre_visit_view_cid))) else restore_ctl
			k.controlled_cid = restore_ctl
			k.view_cid = restore_view
		if k.player_actor != null and is_instance_valid(k.player_actor):
			var cl_in_early: bool = k.get("indoor_world") != null and bool(k.indoor_world.is_indoors("clover"))
			k.player_actor.visible = not cl_in_early
			if _captured_departure_prep and not cl_in_early and k.get("_saved_main_clover_pos") is Vector3 and (k._saved_main_clover_pos as Vector3).is_finite() and (k._saved_main_clover_pos as Vector3) != Vector3.ZERO:
				k.player_actor.current_anchor_pos = k._saved_main_clover_pos
				k.player_actor.position = k._saved_main_clover_pos
		if returning_cid != "clover":
			k._sync_player_handheld_prop()
		if k.has_method("_rebind_resident_movers"):
			k.call("_rebind_resident_movers", true)
		if k.has_method("_sync_view_target_and_hud"):
			k.call("_sync_view_target_and_hud", true)
		k.check_and_apply_day_rollover()
	_pre_visit_controlled_cid = ""
	_pre_visit_view_cid = ""
	_captured_departure_prep = false
	if was_ready:
		var names := "、".join(people.values())
		var summary := ("开门迎客：" + (names if names != "" else "暂无来客")) if hosted else ("前往" + island + "做客" + ("，见到" + names if names != "" else ""))
		if not facts.is_empty():
			summary += " · " + "、".join(facts.keys())
		k._record_harbor_life_event(summary,{"home_visit":true,"people":people.values(),"facts":facts.duplicate()},"clover" if hosted else returning_cid)
	manifest_hash = ""
	host_fp = ""
	host_online = false
	tier = "default"
	tiers.clear()
	people.clear()
	facts.clear()
	active_tables_by_zone.clear()
	if k.has_method("_sync_all_home_runtime_occupied_uids"):
		k.call("_sync_all_home_runtime_occupied_uids")
	public_boxes = {}
	_sold_units.clear()
	_patches.clear()
	_decoded = {}
	_patterns = {}
	_blueprints.clear()
	_cache.clear()
	_waiting.clear()
	_npc_state.clear()
	_download = ""
	_uploading = false
	upload_label = ""
	_pending_publish.clear()
	_publish_after = 0
	_publish_delay = 1000
	_dirty = false
	_host_snapshot.clear()
	_checked_revision = -1
	_closing = false
	toast(reason)


func visible_notes() -> Array:
	return k.mailbox.bulletin_notes.filter(func(n): return not k.harbor_identity.is_blocked(n.author_fp))


func has_active_table_in_zone(zone: String, furn_uid: String) -> bool:
	if furn_uid.is_empty() or active_tables_by_zone.is_empty():
		return false
	if zone.is_empty():
		for arr_v in active_tables_by_zone.values():
			if arr_v is Array and (arr_v as Array).has(furn_uid):
				return true
		return false
	var z_arr: Variant = active_tables_by_zone.get(zone, [])
	return (z_arr is Array) and (z_arr as Array).has(furn_uid)
